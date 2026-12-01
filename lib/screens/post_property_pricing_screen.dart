import 'package:flutter/material.dart';
import '../services/catalog_service.dart';
import '../services/listing_patch_service.dart';
import '../services/property_service.dart';
import '../utils/api_error.dart';
import '../utils/autosaver.dart';
import '../utils/wizard_exit.dart';
import '../utils/listing_issues.dart';
import '../widgets/option_group.dart';
import 'post_property_attributes_screen.dart';
import '../widgets/media_manager.dart';

const _roomMediaActions = {
  'upload': 'upload_room_media',
  'remove': 'delete_room_media',
  'reorder': 'reorder_room_media',
  'cover': 'set_room_cover',
  'video': 'upload_room_media',
};

const _leaseStructures = [
  {'code': 'periodic', 'label': 'Periodic payments'},
  {'code': 'upfront_premium', 'label': 'Upfront premium'},
  {'code': 'premium_periodic', 'label': 'Premium + periodic'},
];
const _leaseFrequencies = [
  {'code': 'monthly', 'label': 'Monthly'},
  {'code': 'quarterly', 'label': 'Quarterly'},
  {'code': 'half_yearly', 'label': 'Half-yearly'},
  {'code': 'yearly', 'label': 'Yearly'},
];

// Server "5000.00" bhejta hai: box mein "5000" dikhao
String _fmt(dynamic v) {
  if (v == null) return '';
  final d = double.tryParse(v.toString());
  if (d == null) return v.toString();
  return d == d.truncateToDouble() ? d.toInt().toString() : d.toString();
}

num? _num(String text) {
  final t = text.trim();
  if (t.isEmpty) return null;
  final d = double.tryParse(t);
  if (d == null) return null;
  return d == d.truncateToDouble() ? d.toInt() : d;
}

const _rateHint = {
  'daily': 'per day',
  'monthly': 'per month',
  'multiple_dates': 'per day',
  'time_slot': 'per hour',
  'single_date': 'per booking',
  'full_day': 'per booking',
  'half_day': 'per booking',
};

String _ymd(DateTime d) =>
    '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

// Ek booking type ka rate box
class _RateBox {
  final TextEditingController amount = TextEditingController();
  final TextEditingController deposit = TextEditingController();
  bool negotiable = false;
  _RateBox(VoidCallback onChange) {
    amount.addListener(onChange);
    deposit.addListener(onChange);
  }
}

// Ek fixed period (jaise semester)
class _Window {
  String start;
  String end;
  bool negotiable;
  final TextEditingController price = TextEditingController();
  _Window({this.start = '', this.end = '', this.negotiable = false, required VoidCallback onChange}) {
    price.addListener(onChange);
  }
}

bool _windowDone(_Window w) => w.start.isNotEmpty && w.end.isNotEmpty && w.price.text.trim().isNotEmpty;

const _presetPlans = ['Room only', 'With breakfast', 'Breakfast + dinner', 'All meals'];
const _roomNameTiles = [
  {'code': 'ac', 'label': 'AC Room'},
  {'code': 'non_ac', 'label': 'Non-AC Room'},
  {'code': 'deluxe', 'label': 'Deluxe'},
  {'code': 'suite', 'label': 'Suite'},
  {'code': 'other', 'label': 'Other'},
];

// Ek plan (Room only / With breakfast / apna plan)
class _Plan {
  final String label;
  final bool preset;
  bool on;
  final TextEditingController custom = TextEditingController();
  final TextEditingController price = TextEditingController();
  _Plan({required this.label, required this.preset, required this.on, required VoidCallback onChange}) {
    if (!preset) custom.text = label;
    custom.addListener(onChange);
    price.addListener(onChange);
  }
  String get text => preset ? label : custom.text.trim();
}

// Ek room (room number)
class _Room {
  int? id;
  bool active;
  final TextEditingController number = TextEditingController();
  _Room({this.id, this.active = true, String numberText = '', required VoidCallback onChange}) {
    number.text = numberText;
    number.addListener(onChange);
  }
}

// Ek room type (AC Room, Deluxe ...)
class _RoomType {
  int? id;
  bool active;
  final TextEditingController name = TextEditingController();
  final TextEditingController maxGuests = TextEditingController();
  final TextEditingController genFirst = TextEditingController();
  final TextEditingController genCount = TextEditingController();
  final List<_Plan> plans;
  final List<_Room> rooms = [];
  _RoomType({this.id, this.active = true, required this.plans, required VoidCallback onChange}) {
    name.addListener(onChange);
    maxGuests.addListener(onChange);
  }
  List<ChangeNotifier> get notifiers => <ChangeNotifier>[
        name,
        maxGuests,
        genFirst,
        genCount,
        for (final p in plans) ...[p.custom, p.price],
        for (final r in rooms) r.number,
      ];
}

class PostPropertyPricingScreen extends StatefulWidget {
  final int propertyId;

  const PostPropertyPricingScreen({super.key, required this.propertyId});

  @override
  State<PostPropertyPricingScreen> createState() => _PostPropertyPricingScreenState();
}

class _PostPropertyPricingScreenState extends State<PostPropertyPricingScreen> {
  // ---- sale
  final _totalPrice = TextEditingController();
  final _ratePerUnit = TextEditingController();
  final _bookingPrice = TextEditingController();
  bool _totalNeg = false, _rateNeg = false, _bookingNeg = false;
  String _rateUnit = 'per_sqft';

  // ---- rent
  final _rentAmount = TextEditingController();
  bool _rentNeg = false;
  String _priceUnit = 'per_month';

  // ---- rent + lease dono mein
  final _securityDeposit = TextEditingController();
  final _maintenance = TextEditingController();
  bool _securityNeg = false, _maintenanceNeg = false;

  // ---- lease
  String _leaseStructure = 'periodic';
  String _leaseFrequency = 'monthly';
  final _premium = TextEditingController();
  final _periodic = TextEditingController();
  final _leaseDuration = TextEditingController();
  final _leaseMin = TextEditingController();
  final _escPercent = TextEditingController();
  final _escInterval = TextEditingController();
  final _otherTerms = TextEditingController();
  bool _premiumNeg = false, _periodicNeg = false, _escEnabled = false;

  late final List<TextEditingController> _controllers;

  // ---- booking rates / fixed periods
  final Map<String, _RateBox> _rates = {};
  final List<_Window> _windows = [];

  // ---- hotel / hostel rooms
  final List<_RoomType> _roomTypes = [];
  List<Map<String, dynamic>> _serverRooms = []; // server ke room types (photos ke saath)
  final Set<int> _openRoomPhotos = {};

  Map<String, dynamic>? _catalogType;
  List<String> _bookingCodes = [];
  String _purpose = 'rent';
  String _status = 'draft';
  bool _loading = true;
  bool _loadFailed = false;
  bool _saving = false;
  bool _showChange = false;

  late final Autosaver _autosaver = Autosaver(
    save: () async {
      final payload = _payload();
      if (payload.isEmpty) return;
      final r = await ListingPatchService.patch(widget.propertyId, payload);
      if (r['success'] != true) throw Exception(r['error']);
      _applySaved(r['data']);
    },
  );

  @override
  void initState() {
    super.initState();
    _controllers = [
      _totalPrice, _ratePerUnit, _bookingPrice, _rentAmount, _securityDeposit, _maintenance,
      _premium, _periodic, _leaseDuration, _leaseMin, _escPercent, _escInterval, _otherTerms,
    ];
    for (final c in _controllers) {
      c.addListener(_touch);
    }
    _load();
  }

  @override
  void dispose() {
    _autosaver.dispose();
    for (final c in _controllers) {
      c.dispose();
    }
    for (final r in _rates.values) {
      r.amount.dispose();
      r.deposit.dispose();
    }
    for (final w in _windows) {
      w.price.dispose();
    }
    for (final t in _roomTypes) {
      for (final n in t.notifiers) {
        n.dispose();
      }
    }
    super.dispose();
  }

  void _touch() {
    if (_loading || _saving) return;
    _autosaver.update(_payload());
    if (ListingIssues.active && mounted) setState(() {}); // laal error type karte hi hat jaye
  }

  // Submit ke baad jis zaroori (*) box ko bharna baaki hai, wo laal
  String? _requiredError(String label, TextEditingController c) =>
      ListingIssues.hasWhere(ListingIssues.isPricing) && label.contains('*') && c.text.trim().isEmpty
          ? 'This field is required.'
          : null;

  // ------------------------------------------------------------ booking helpers
  _RateBox _rateFor(String code) => _rates.putIfAbsent(code, () => _RateBox(_touch));

  _Window _newWindow({String start = '', String end = '', bool negotiable = false}) =>
      _Window(start: start, end: end, negotiable: negotiable, onChange: _touch);

  // Controller turant dispose karne se purani widget crash hoti hai: frame ke baad dispose karo
  void _disposeLater(List<ChangeNotifier> items) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      for (final i in items) {
        i.dispose();
      }
    });
  }

  void _clearBooking() {
    final old = <ChangeNotifier>[];
    for (final r in _rates.values) {
      old.addAll([r.amount, r.deposit]);
    }
    for (final w in _windows) {
      old.add(w.price);
    }
    _rates.clear();
    _windows.clear();
    _disposeLater(old);
  }

  bool get _hasFixedType => _bookingOptions.any((o) => o['behavior'] == 'fixed_period');

  // ------------------------------------------------------------ rooms helpers
  // hostel / PG (sirf rent) mahine ke hisaab se, hotel / lodge raat ke hisaab se
  String get _stayUnit {
    final codes = _allowedPurposes.map((p) => p['code']).toList();
    return codes.contains('rent') && !codes.contains('booking') ? 'month' : 'night';
  }

  List<_Plan> _plansFromRates(List<dynamic> rates) {
    final byLabel = <String, Map>{};
    for (final x in rates) {
      if (x is Map) byLabel[(x['label'] ?? '').toString().toLowerCase()] = x;
    }
    final plans = <_Plan>[];
    for (var i = 0; i < _presetPlans.length; i++) {
      final label = _presetPlans[i];
      final found = byLabel[label.toLowerCase()];
      final plan = _Plan(label: label, preset: true, on: i == 0 || found != null, onChange: _touch);
      if (found != null) plan.price.text = _fmt(found['price_per_night']);
      plans.add(plan);
    }
    for (final x in rates) {
      if (x is! Map) continue;
      final label = (x['label'] ?? '').toString();
      if (_presetPlans.any((l) => l.toLowerCase() == label.toLowerCase())) continue;
      final plan = _Plan(label: label, preset: false, on: true, onChange: _touch);
      plan.price.text = _fmt(x['price_per_night']);
      plans.add(plan);
    }
    return plans;
  }

  _Room _newRoom({String number = ''}) => _Room(numberText: number, onChange: _touch);

  _RoomType _newRoomType() => _hookName(_RoomType(plans: _plansFromRates([]), onChange: _touch));

  // Naam badalne par "Kind of room" chips bhi badlen
  _RoomType _hookName(_RoomType t) {
    t.name.addListener(() {
      if (mounted && !_loading) setState(() {});
    });
    return t;
  }

  void _clearRooms() {
    final old = <ChangeNotifier>[];
    for (final t in _roomTypes) {
      old.addAll(t.notifiers);
    }
    _roomTypes.clear();
    _disposeLater(old);
  }

  List<String> _selectedNameTile(String name) {
    final clean = name.trim().toLowerCase();
    if (clean.isEmpty) return [];
    for (final t in _roomNameTiles) {
      if (t['code'] != 'other' && t['label']!.toLowerCase() == clean) return [t['code']!];
    }
    return ['other'];
  }

  // '' = sab theek, warna ek padhne layak message
  String _roomsProblem() {
    final seenNumbers = <String>{};
    final seenNames = <String>{};
    for (final r in _roomTypes) {
      final name = r.name.text.trim();
      if (name.isEmpty) return 'Each room type needs a name.';
      if (!seenNames.add(name.toLowerCase())) return 'Two room types cannot have the same name.';
      if (r.plans[0].price.text.trim().isEmpty) return 'Enter the "Room only" price for $name.';
      if (r.plans.any((p) => p.on && (p.text.isEmpty || p.price.text.trim().isEmpty))) {
        return 'Fill the name and price of every plan you ticked in $name.';
      }
      final labels = r.plans.where((p) => p.on).map((p) => p.text.toLowerCase()).toList();
      if (labels.toSet().length != labels.length) return 'Two plans in $name have the same name.';
      if (r.rooms.isEmpty) return 'Add the rooms (room numbers) of $name.';
      for (final x in r.rooms) {
        final n = x.number.text.trim().toLowerCase();
        if (n.isEmpty) return 'Every room in $name needs a room number.';
        if (!seenNumbers.add(n)) return 'Room number ${x.number.text.trim()} is used twice.';
      }
      if (!r.rooms.any((x) => x.active)) return '$name needs at least one room that is in use.';
    }
    return '';
  }

  // Save ke baad server ki ids yaad rakho, taaki agla save update kare (duplicate na bane)
  void _applySaved(dynamic data) {
    if (_mode != 'rooms' || data is! Map) return;
    final server = data['room_types'];
    if (server is! List) return;
    _serverRooms = _mediaList(server);
    for (final r in _roomTypes) {
      final name = r.name.text.trim();
      Map? s;
      for (final x in server) {
        if (x is Map && x['name'] == name) {
          s = x;
          break;
        }
      }
      if (s == null) continue;
      r.id = s['id'] as int?;
      final srvRooms = (s['rooms'] as List<dynamic>? ?? []);
      for (final room in r.rooms) {
        final number = room.number.text.trim();
        for (final y in srvRooms) {
          if (y is Map && y['room_number'] == number) {
            room.id = y['id'] as int?;
            break;
          }
        }
      }
    }
    if (mounted) setState(() {});
  }

  // "First room number 101, how many 10" -> 101 ... 110 (jo number pehle se hain wo nahi jodte)
  void _generateRooms(_RoomType r) {
    final count = int.tryParse(r.genCount.text.trim()) ?? 0;
    final first = r.genFirst.text.trim();
    if (first.isEmpty || count < 1 || count > 200) {
      ApiError.show(context, 'Enter the first room number and how many rooms (1 to 200).');
      return;
    }
    final m = RegExp(r'^(.*?)(\d+)$').firstMatch(first);
    if (m == null) {
      ApiError.show(context, 'The first room number should end with a number, for example 101 or A-1.');
      return;
    }
    final prefix = m.group(1)!;
    final digits = m.group(2)!;
    final start = int.parse(digits);
    final existing = <String>{
      for (final t in _roomTypes)
        for (final x in t.rooms) x.number.text.trim().toLowerCase(),
    };
    final skipped = <String>[];
    setState(() {
      for (var i = 0; i < count; i++) {
        final number = '$prefix${(start + i).toString().padLeft(digits.length, '0')}';
        if (existing.contains(number.toLowerCase())) {
          skipped.add(number);
        } else {
          r.rooms.add(_newRoom(number: number));
        }
      }
      r.genFirst.clear();
      r.genCount.clear();
    });
    if (skipped.isNotEmpty) {
      ApiError.show(
        context,
        skipped.length == count
            ? 'These room numbers already exist: ${skipped.join(', ')}. No new room was created.'
            : 'These room numbers already exist and were skipped: ${skipped.join(', ')}.',
      );
    }
  }

  // ------------------------------------------------------------ room photos
  List<Map<String, dynamic>> _mediaList(dynamic v) =>
      (v as List<dynamic>? ?? []).whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();

  Map<String, dynamic>? _serverType(int? id) {
    if (id == null) return null;
    for (final r in _serverRooms) {
      if (r['id'] == id) return r;
    }
    return null;
  }

  List<Map<String, dynamic>> _sharedMedia(int? typeId) => _mediaList(_serverType(typeId)?['media']);

  List<Map<String, dynamic>> _roomMediaOf(int? typeId, int? roomId) {
    for (final x in (_serverType(typeId)?['rooms'] as List<dynamic>? ?? [])) {
      if (x is Map && x['id'] == roomId) return _mediaList(x['media']);
    }
    return [];
  }

  Future<void> _refreshRoomMedia() async {
    final p = await PropertyService.fetchPropertyRaw(widget.propertyId);
    if (!mounted) return;
    setState(() => _serverRooms = _mediaList(p['room_types']));
  }

  bool _isDuplicate(_Room x) {
    final n = x.number.text.trim().toLowerCase();
    if (n.isEmpty) return false;
    var count = 0;
    for (final t in _roomTypes) {
      for (final y in t.rooms) {
        if (y.number.text.trim().toLowerCase() == n) count++;
      }
    }
    return count > 1;
  }

  Widget _roomRowV2(_RoomType t, _Room x) {
    final allNumbers = Listenable.merge([
      for (final rt in _roomTypes)
        for (final y in rt.rooms) y.number,
    ]);
    final photosOpen = x.id != null && _openRoomPhotos.contains(x.id);
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: ListenableBuilder(
                  listenable: allNumbers,
                  builder: (context, _) => TextField(
                    controller: x.number,
                    decoration: _smallBox('Room number')
                        .copyWith(errorText: _isDuplicate(x) ? 'Already used' : null),
                  ),
                ),
              ),
              IconButton(
                icon: const Icon(Icons.close, size: 18),
                onPressed: () {
                  setState(() => t.rooms.remove(x));
                  _disposeLater([x.number]);
                },
              ),
            ],
          ),
          Row(
            children: [
              Checkbox(
                value: x.active,
                visualDensity: VisualDensity.compact,
                onChanged: (v) => setState(() => x.active = v ?? true),
              ),
              const Text('In use', style: TextStyle(fontSize: 12)),
              const SizedBox(width: 12),
              if (x.id != null)
                TextButton(
                  onPressed: () => setState(() {
                    if (!_openRoomPhotos.remove(x.id!)) _openRoomPhotos.add(x.id!);
                  }),
                  child: Text(photosOpen ? 'Close photos' : 'Extra photos'),
                ),
            ],
          ),
          if (photosOpen)
            Padding(
              padding: const EdgeInsets.only(left: 8, bottom: 4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Optional extra photos only of Room ${x.number.text.trim()} (for example if it looks different). '
                    'Guests see these first, then the common photos of this room type.',
                    style: const TextStyle(fontSize: 12, color: Colors.black54),
                  ),
                  const SizedBox(height: 6),
                  MediaManager(
                    basePath: '/properties/${widget.propertyId}',
                    actions: _roomMediaActions,
                    media: _roomMediaOf(t.id, x.id),
                    extraFields: {'room_type_id': t.id, 'room_id': x.id},
                    onRefresh: _refreshRoomMedia,
                    onError: (m) => ApiError.show(context, m),
                    allowVideo: true,
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Future<void> _pickDate(_Window w, bool isStart) async {
    final current = DateTime.tryParse(isStart ? w.start : w.end);
    final picked = await showDatePicker(
      context: context,
      initialDate: current ?? DateTime.now(),
      firstDate: DateTime(2020),
      lastDate: DateTime(2100),
    );
    if (picked == null) return;
    setState(() {
      if (isStart) {
        w.start = _ymd(picked);
      } else {
        w.end = _ymd(picked);
      }
    });
  }

  // ------------------------------------------------------------ server se bharna
  Future<void> _load() async {
    _loading = true; // setState nahi: controllers chup-chaap bharte hain
    try {
      final results = await Future.wait<dynamic>([
        PropertyService.fetchPropertyRaw(widget.propertyId),
        CatalogService.fetch(),
      ]);
      final p = results[0] as Map<String, dynamic>;
      final catalog = results[1] as Map<String, dynamic>;

      Map<String, dynamic>? type;
      for (final t in (catalog['property_types'] as List<dynamic>? ?? [])) {
        if (t is Map && t['id'] == p['property_type_pk']) {
          type = Map<String, dynamic>.from(t);
        }
      }
      final lease = (p['lease'] is Map) ? Map<String, dynamic>.from(p['lease']) : <String, dynamic>{};
      final unit = (p['price_unit'] ?? '').toString();

      _catalogType = type;
      _status = (p['status'] ?? 'draft').toString();
      _purpose = (p['purpose'] ?? p['listing_type'] ?? 'rent').toString();
      _bookingCodes = List<String>.from((p['booking_type_codes'] as List<dynamic>? ?? []).map((e) => e.toString()));

      _totalPrice.text = _fmt(p['total_price']);
      _totalNeg = p['total_price_negotiable'] == true;
      _ratePerUnit.text = _fmt(p['rate_per_unit']);
      _rateNeg = p['rate_per_unit_negotiable'] == true;
      _rateUnit = ['per_sqft', 'per_katha'].contains(unit) ? unit : 'per_sqft';
      _bookingPrice.text = _fmt(p['booking_price']);
      _bookingNeg = p['booking_price_negotiable'] == true;

      _rentAmount.text = _fmt(p['rent_amount']);
      _rentNeg = p['rent_negotiable'] == true;
      _priceUnit = ['per_day', 'per_month', 'per_year'].contains(unit) ? unit : 'per_month';

      _securityDeposit.text = _fmt(p['security_deposit']);
      _securityNeg = p['security_deposit_negotiable'] == true;
      _maintenance.text = _fmt(p['maintenance_amount']);
      _maintenanceNeg = p['maintenance_negotiable'] == true;

      _leaseStructure = (lease['structure'] ?? 'periodic').toString();
      _leaseFrequency = (lease['frequency'] ?? '').toString().isEmpty ? 'monthly' : lease['frequency'].toString();
      _premium.text = _fmt(lease['premium_amount']);
      _premiumNeg = lease['premium_negotiable'] == true;
      _periodic.text = _fmt(lease['periodic_amount']);
      _periodicNeg = lease['periodic_negotiable'] == true;
      _leaseDuration.text = _fmt(lease['duration_months']);
      _leaseMin.text = _fmt(lease['min_duration_months']);
      _otherTerms.text = (lease['other_terms'] ?? '').toString();
      _escEnabled = lease['escalation_enabled'] == true;
      _escPercent.text = _fmt(lease['escalation_percent']);
      _escInterval.text = _fmt(lease['escalation_interval_months']);

      _clearBooking();
      for (final r in (p['booking_rates'] as List<dynamic>? ?? [])) {
        if (r is! Map) continue;
        final box = _rateFor((r['booking_type_code'] ?? '').toString());
        box.amount.text = _fmt(r['amount']);
        box.deposit.text = _fmt(r['deposit']);
        box.negotiable = r['negotiable'] == true;
      }
      for (final w in (p['fixed_period_windows'] as List<dynamic>? ?? [])) {
        if (w is! Map) continue;
        final win = _newWindow(
          start: (w['start_date'] ?? '').toString(),
          end: (w['end_date'] ?? '').toString(),
          negotiable: w['negotiable'] == true,
        );
        win.price.text = _fmt(w['total_price']);
        _windows.add(win);
      }

      _serverRooms = _mediaList(p['room_types']);
      _clearRooms();
      for (final r in (p['room_types'] as List<dynamic>? ?? [])) {
        if (r is! Map) continue;
        final t = _hookName(_RoomType(
          id: r['id'] as int?,
          active: r['is_active'] != false,
          plans: _plansFromRates(r['rates'] as List<dynamic>? ?? []),
          onChange: _touch,
        ));
        t.name.text = (r['name'] ?? '').toString();
        t.maxGuests.text = _fmt(r['max_guests']);
        for (final x in (r['rooms'] as List<dynamic>? ?? [])) {
          if (x is! Map) continue;
          t.rooms.add(_Room(
            id: x['id'] as int?,
            active: x['is_active'] != false,
            numberText: (x['room_number'] ?? '').toString(),
            onChange: _touch,
          ));
        }
        _roomTypes.add(t);
      }

      _autosaver.setEnabled(_status == 'draft');
      _autosaver.resetBaseline();
      if (!mounted) return;
      setState(() {
        _loading = false;
        _loadFailed = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _loadFailed = true;
      });
    }
  }

  // ------------------------------------------------------------ is listing ka pricing-mode
  String get _template => (_catalogType?['template'] ?? 'single').toString();

  List<Map<String, dynamic>> get _bookingOptions {
    final bt = _catalogType?['booking_types'];
    if (bt is! Map) return [];
    return (bt['options'] as List<dynamic>? ?? [])
        .whereType<Map>()
        .map((o) => Map<String, dynamic>.from(o))
        .where((o) => _bookingCodes.contains(o['code']))
        .toList();
  }

  // rooms -> room plans; booking types -> booking rates; baaki purpose (sale / rent / lease)
  String get _mode {
    if (_template == 'room_based') return 'rooms';
    if (_bookingOptions.isNotEmpty) return 'booking';
    return _purpose;
  }

  List<Map<String, dynamic>> get _allowedPurposes => CatalogService.activeOptions(_catalogType?['purposes']);

  String get _purposeLabel {
    for (final p in _allowedPurposes) {
      if (p['code'] == _purpose) return p['label'].toString();
    }
    return _purpose;
  }

  bool get _canChange =>
      _status == 'draft' && _allowedPurposes.length > 1 && ['sale', 'rent', 'lease'].contains(_mode);

  // ------------------------------------------------------------ jo server ko bhejna hai
  // DHYAN: yahan kabhi listing_type / purpose nahi bhejte. Purpose sirf "Change" se badalta hai.
  Map<String, dynamic> _payload() {
    switch (_mode) {
      case 'sale':
        return {
          'total_price': _num(_totalPrice.text),
          'total_price_negotiable': _totalNeg,
          'rate_per_unit': _num(_ratePerUnit.text),
          'rate_per_unit_negotiable': _rateNeg,
          'price_unit': _rateUnit,
          'booking_price': _num(_bookingPrice.text),
          'booking_price_negotiable': _bookingNeg,
        };
      case 'rent':
        return {
          'rent_amount': _num(_rentAmount.text),
          'rent_negotiable': _rentNeg,
          'price_unit': _priceUnit,
          'security_deposit': _num(_securityDeposit.text),
          'security_deposit_negotiable': _securityNeg,
          'maintenance_amount': _num(_maintenance.text),
          'maintenance_negotiable': _maintenanceNeg,
        };
      case 'lease':
        final hasPremium = _leaseStructure != 'periodic';
        final hasPeriodic = _leaseStructure != 'upfront_premium';
        return {
          'lease': {
            'structure': _leaseStructure,
            'premium_amount': hasPremium ? _num(_premium.text) : null,
            'premium_negotiable': hasPremium ? _premiumNeg : false,
            'periodic_amount': hasPeriodic ? _num(_periodic.text) : null,
            'periodic_negotiable': hasPeriodic ? _periodicNeg : false,
            'frequency': hasPeriodic ? _leaseFrequency : '',
            'duration_months': _num(_leaseDuration.text),
            'min_duration_months': _num(_leaseMin.text),
            'other_terms': _otherTerms.text,
            'escalation_enabled': _escEnabled,
            'escalation_percent': _escEnabled ? _num(_escPercent.text) : null,
            'escalation_interval_months': _escEnabled ? _num(_escInterval.text) : null,
          },
          'security_deposit': _num(_securityDeposit.text),
          'security_deposit_negotiable': _securityNeg,
          'maintenance_amount': _num(_maintenance.text),
          'maintenance_negotiable': _maintenanceNeg,
        };
      case 'booking':
        final payload = <String, dynamic>{
          'booking_rates': _bookingOptions
              .where((o) =>
                  o['behavior'] != 'fixed_period' &&
                  _rates[o['code']] != null &&
                  _rates[o['code']]!.amount.text.trim().isNotEmpty)
              .map((o) {
            final box = _rates[o['code']]!;
            return {
              'booking_type_code': o['code'],
              'amount': _num(box.amount.text),
              'deposit': _num(box.deposit.text),
              'negotiable': box.negotiable,
            };
          }).toList(),
        };
        if (_hasFixedType) {
          payload['fixed_period_windows'] = _windows
              .where(_windowDone)
              .map((w) => {
                    'start_date': w.start,
                    'end_date': w.end,
                    'total_price': _num(w.price.text),
                    'negotiable': w.negotiable,
                  })
              .toList();
        }
        return payload;
      case 'rooms':
        // Poori room list server par replace hoti hai: isliye tabhi bhejte hain jab har room type poora ho
        if (_roomsProblem().isNotEmpty) return {};
        return {
          'room_types': _roomTypes
              .map((r) => {
                    if (r.id != null) 'id': r.id,
                    'name': r.name.text.trim(),
                    'max_guests': _num(r.maxGuests.text) ?? 1,
                    'is_active': r.active,
                    'rates': r.plans
                        .where((p) => p.on && p.price.text.trim().isNotEmpty)
                        .map((p) => {'label': p.text, 'price_per_night': p.price.text.trim()})
                        .toList(),
                    'rooms': r.rooms
                        .map((x) => {
                              if (x.id != null) 'id': x.id,
                              'room_number': x.number.text.trim(),
                              'is_active': x.active,
                            })
                        .toList(),
                  })
              .toList(),
        };
      default:
        return {};
    }
  }

  String _validate() {
    switch (_mode) {
      case 'sale':
        if (_totalPrice.text.trim().isEmpty) return 'Please enter the total price.';
        break;
      case 'rent':
        if (_rentAmount.text.trim().isEmpty) return 'Please enter the rent amount.';
        break;
      case 'lease':
        if (_leaseStructure != 'periodic' && _premium.text.trim().isEmpty) {
          return 'Please enter the premium amount.';
        }
        if (_leaseStructure != 'upfront_premium' && _periodic.text.trim().isEmpty) {
          return 'Please enter the periodic amount.';
        }
        break;
      case 'booking':
        for (final o in _bookingOptions) {
          if (o['behavior'] == 'fixed_period') {
            if (!_windows.any(_windowDone)) {
              return 'Please add at least one fixed period with dates and a price.';
            }
          } else {
            final box = _rates[o['code']];
            if (box == null || box.amount.text.trim().isEmpty) {
              return 'Please enter the price for ${o['label']}.';
            }
          }
        }
        break;
      case 'rooms':
        if (_roomTypes.isEmpty) return 'Please add at least one room type.';
        final problem = _roomsProblem();
        if (problem.isNotEmpty) return problem;
        break;
    }
    return '';
  }

  // ------------------------------------------------------------ buttons
  Future<void> _goNext() async {
    FocusScope.of(context).unfocus();
    final message = _validate();
    if (message.isNotEmpty) {
      await ApiError.show(context, message);
      return;
    }
    setState(() => _saving = true);
    final payload = _payload();
    Map<String, dynamic> result = {'success': true};
    if (payload.isNotEmpty) {
      result = await ListingPatchService.patch(widget.propertyId, payload);
    }
    if (!mounted) return;
    setState(() => _saving = false);
    if (result['success'] != true) {
      await ApiError.show(context, ApiError.fromBody(result['error']));
      return;
    }
    _autosaver.markSaved(payload);
    _applySaved(result['data']);
    ListingIssues.clearWhere(ListingIssues.isPricing);
    if (!mounted) return;
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => PostPropertyAttributesScreen(propertyId: widget.propertyId)),
    );
  }

  // System Back / Back button: pehle save, phir pichli screen
  Future<void> _goBack() async {
    if (_saving) return;
    FocusScope.of(context).unfocus();
    final payload = _payload();
    if (payload.isNotEmpty && _status == 'draft') {
      setState(() => _saving = true);
      final result = await ListingPatchService.patch(widget.propertyId, payload);
      if (!mounted) return;
      setState(() => _saving = false);
      if (result['success'] != true) {
        await ApiError.show(context, ApiError.fromBody(result['error']));
        return;
      }
      _autosaver.markSaved(payload);
    }
    if (!mounted) return;
    Navigator.pop(context);
  }

  Future<void> _onExitPressed() async {
    if (_saving) return;
    final choice = await WizardExit.askLeave(context, canDelete: _status == 'draft');
    if (choice == null || !mounted) return;
    setState(() => _saving = true);
    Map<String, dynamic> result;
    if (choice == 'delete') {
      result = await PropertyService.deleteProperty(widget.propertyId);
    } else {
      final payload = _payload();
      result = payload.isEmpty || _status != 'draft'
          ? {'success': true}
          : await ListingPatchService.patch(widget.propertyId, payload);
    }
    if (!mounted) return;
    setState(() => _saving = false);
    if (result['success'] != true) {
      await ApiError.show(context, ApiError.fromBody(result['error']));
      return;
    }
    if (!mounted) return;
    WizardExit.toMyProperties(context);
  }

  Future<void> _changePurpose(String code) async {
    if (code == _purpose) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        content: const Text(
          'Change what this listing is for? Prices you already entered stay saved, '
          'but only the fields for the new choice are shown.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Cancel')),
          ElevatedButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('Change')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _saving = true);
    try {
      await _autosaver.flush(_payload()); // jo abhi type kiya wo pehle save
    } catch (_) {}
    final result = await ListingPatchService.patch(widget.propertyId, {'purpose': code});
    if (!mounted) return;
    if (result['success'] != true) {
      setState(() => _saving = false);
      await ApiError.show(context, ApiError.fromBody(result['error']));
      return;
    }
    await _load();
    if (!mounted) return;
    setState(() {
      _saving = false;
      _showChange = false;
    });
  }

  // ------------------------------------------------------------ chhote widgets
  Widget _negotiable(bool value, ValueChanged<bool> onChanged) {
    return Align(
      alignment: Alignment.centerLeft,
      child: InkWell(
        onTap: () => setState(() => onChanged(!value)),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Checkbox(
              value: value,
              visualDensity: VisualDensity.compact,
              onChanged: (v) => setState(() => onChanged(v ?? false)),
            ),
            const Text('Negotiable', style: TextStyle(fontSize: 12)),
          ],
        ),
      ),
    );
  }

  Widget _money(String label, TextEditingController c, {bool? neg, ValueChanged<bool>? onNeg}) {
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(
            controller: c,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(
                labelText: label, border: const OutlineInputBorder(), errorText: _requiredError(label, c)),
          ),
          if (neg != null && onNeg != null) _negotiable(neg, onNeg),
        ],
      ),
    );
  }

  Widget _moneyWithUnit(
    String label,
    TextEditingController c,
    String unit,
    List<List<String>> unitOptions,
    ValueChanged<String> onUnit, {
    required bool neg,
    required ValueChanged<bool> onNeg,
  }) {
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                flex: 5,
                child: TextField(
                  controller: c,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: InputDecoration(
                      labelText: label, border: const OutlineInputBorder(), errorText: _requiredError(label, c)),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                flex: 4,
                // 56 = text field ki apni height, taaki dono barabar dikhein
                child: SizedBox(
                  height: 56,
                  child: DropdownButtonFormField<String>(
                    key: ValueKey(unit),
                    initialValue: unit,
                    isExpanded: true,
                    style: const TextStyle(fontSize: 14, color: Colors.black87),
                    decoration: const InputDecoration(
                      border: OutlineInputBorder(),
                      contentPadding: EdgeInsets.symmetric(horizontal: 12),
                    ),
                    items: unitOptions
                        .map((o) => DropdownMenuItem(
                              value: o[0],
                              child: Text(o[1], maxLines: 1),
                            ))
                        .toList(),
                    onChanged: (v) {
                      if (v != null) setState(() => onUnit(v));
                    },
                  ),
                ),
              ),
            ],
          ),
          _negotiable(neg, onNeg),
        ],
      ),
    );
  }

  Widget _saleBlock() => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _money('Total Price *', _totalPrice, neg: _totalNeg, onNeg: (v) => _totalNeg = v),
          _moneyWithUnit(
            'Rate Per Unit (optional)', _ratePerUnit, _rateUnit,
            const [['per_sqft', 'Per Sq.Ft.'], ['per_katha', 'Per Katha']],
            (v) => _rateUnit = v,
            neg: _rateNeg, onNeg: (v) => _rateNeg = v,
          ),
          _money('Booking Amount (optional)', _bookingPrice, neg: _bookingNeg, onNeg: (v) => _bookingNeg = v),
        ],
      );

  Widget _rentBlock() => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _moneyWithUnit(
            'Rent Amount *', _rentAmount, _priceUnit,
            const [['per_day', 'Per Day'], ['per_month', 'Per Month'], ['per_year', 'Per Year']],
            (v) => _priceUnit = v,
            neg: _rentNeg, onNeg: (v) => _rentNeg = v,
          ),
          _money('Security Deposit (optional)', _securityDeposit,
              neg: _securityNeg, onNeg: (v) => _securityNeg = v),
          _money('Maintenance Charge (optional)', _maintenance,
              neg: _maintenanceNeg, onNeg: (v) => _maintenanceNeg = v),
        ],
      );

  Widget _leaseBlock() {
    final showPremium = _leaseStructure != 'periodic';
    final showPeriodic = _leaseStructure != 'upfront_premium';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        OptionGroup(
          title: 'How is the lease paid?',
          options: _leaseStructures,
          selected: [_leaseStructure],
          onPick: (code) => setState(() => _leaseStructure = code),
        ),
        if (showPremium)
          _money('Premium Amount *', _premium, neg: _premiumNeg, onNeg: (v) => _premiumNeg = v),
        if (showPeriodic) ...[
          _money('Periodic Amount *', _periodic, neg: _periodicNeg, onNeg: (v) => _periodicNeg = v),
          OptionGroup(
            title: 'Paid',
            options: _leaseFrequencies,
            selected: [_leaseFrequency],
            onPick: (code) => setState(() => _leaseFrequency = code),
          ),
        ],
        _money('Lease Duration (months, optional)', _leaseDuration),
        _money('Minimum Duration (months, optional)', _leaseMin),
        _money('Security Deposit (optional)', _securityDeposit,
            neg: _securityNeg, onNeg: (v) => _securityNeg = v),
        _money('Maintenance Charge (optional)', _maintenance,
            neg: _maintenanceNeg, onNeg: (v) => _maintenanceNeg = v),
        CheckboxListTile(
          contentPadding: EdgeInsets.zero,
          controlAffinity: ListTileControlAffinity.leading,
          title: const Text('Rent increases over time (escalation)', style: TextStyle(fontSize: 13)),
          value: _escEnabled,
          onChanged: (v) => setState(() => _escEnabled = v ?? false),
        ),
        if (_escEnabled)
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _escPercent,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(labelText: 'Increase %', border: OutlineInputBorder()),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: TextField(
                  controller: _escInterval,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'Every (months)', border: OutlineInputBorder()),
                ),
              ),
            ],
          ),
        const SizedBox(height: 12),
        TextField(
          controller: _otherTerms,
          maxLines: 3,
          decoration: const InputDecoration(labelText: 'Other terms (optional)', border: OutlineInputBorder()),
        ),
      ],
    );
  }

  Widget _roomsBlock() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: Text(
            'Add each kind of room you have (for example AC Room, Non-AC Room), its price for one $_stayUnit, and your room numbers.',
            style: const TextStyle(fontSize: 12, color: Colors.black54),
          ),
        ),
        for (var i = 0; i < _roomTypes.length; i++)
          KeyedSubtree(key: ObjectKey(_roomTypes[i]), child: _roomTypeCard(_roomTypes[i], i)),
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: OutlinedButton.icon(
            onPressed: () => setState(() => _roomTypes.add(_newRoomType())),
            icon: const Icon(Icons.add),
            label: const Text('Add room type'),
          ),
        ),
      ],
    );
  }

  InputDecoration _smallBox(String hint) => InputDecoration(
        hintText: hint,
        isDense: true,
        border: const OutlineInputBorder(),
        contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
      );

  Widget _roomTypeCard(_RoomType t, int index) {
    return _boxCard([
      Text('Room type ${index + 1}', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
      OptionGroup(
        title: 'Kind of room',
        options: _roomNameTiles,
        selected: _selectedNameTile(t.name.text),
        onPick: (code) {
          String label = '';
          for (final tile in _roomNameTiles) {
            if (tile['code'] == code) label = tile['label']!;
          }
          t.name.text = code == 'other' ? '' : label;
        },
      ),
      const SizedBox(height: 8),
      TextField(
        controller: t.name,
        decoration: const InputDecoration(
          labelText: 'Name of this room type (you can edit it)',
          border: OutlineInputBorder(),
        ),
      ),
      const SizedBox(height: 12),
      TextField(
        controller: t.maxGuests,
        keyboardType: TextInputType.number,
        decoration: const InputDecoration(labelText: 'Max guests per room', border: OutlineInputBorder()),
      ),
      const SizedBox(height: 16),
      Text('Price for one $_stayUnit (Rs., starting from)',
          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
      const Text(
        '"Room only" is always needed. Tick the other plans you offer and write the price of each.',
        style: TextStyle(fontSize: 12, color: Colors.black54),
      ),
      for (var i = 0; i < t.plans.length; i++)
        KeyedSubtree(key: ObjectKey(t.plans[i]), child: _planRow(t, i)),
      TextButton.icon(
        onPressed: () => setState(() => t.plans.add(_Plan(label: '', preset: false, on: true, onChange: _touch))),
        icon: const Icon(Icons.add, size: 18),
        label: const Text('Add another plan (optional)'),
      ),
      const SizedBox(height: 8),
      const Text('Rooms (room numbers)', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
      const SizedBox(height: 6),
      Row(
        children: [
          Expanded(flex: 3, child: TextField(controller: t.genFirst, decoration: _smallBox('First room no. (e.g. 101)'))),
          const SizedBox(width: 8),
          Expanded(
            flex: 2,
            child: TextField(
              controller: t.genCount,
              keyboardType: TextInputType.number,
              decoration: _smallBox('How many'),
            ),
          ),
        ],
      ),
      Align(
        alignment: Alignment.centerLeft,
        child: TextButton(onPressed: () => _generateRooms(t), child: const Text('Create rooms')),
      ),
      for (final x in t.rooms) KeyedSubtree(key: ObjectKey(x), child: _roomRowV2(t, x)),
      TextButton.icon(
        onPressed: () => setState(() => t.rooms.add(_newRoom())),
        icon: const Icon(Icons.add, size: 18),
        label: const Text('Add one room'),
      ),
      const SizedBox(height: 8),
      const Text(
        'Common photos and video for all rooms of this type (guests see these when they choose this room type)',
        style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
      ),
      const SizedBox(height: 6),
      if (t.id != null)
        MediaManager(
          basePath: '/properties/${widget.propertyId}',
          actions: _roomMediaActions,
          media: _sharedMedia(t.id),
          extraFields: {'room_type_id': t.id},
          onRefresh: _refreshRoomMedia,
          onError: (m) => ApiError.show(context, m),
          allowVideo: true,
        )
      else
        const Text(
          'Photos can be added after this room type is saved. Fill the name, the "Room only" price and '
          'at least one room number, then wait for "Saved ✓".',
          style: TextStyle(fontSize: 12, color: Colors.black54),
        ),
      CheckboxListTile(
        contentPadding: EdgeInsets.zero,
        controlAffinity: ListTileControlAffinity.leading,
        title: const Text('Guests can book this room type', style: TextStyle(fontSize: 13)),
        value: t.active,
        onChanged: (v) => setState(() => t.active = v ?? true),
      ),
      OutlinedButton(
        onPressed: () {
          setState(() => _roomTypes.remove(t));
          _disposeLater(t.notifiers);
        },
        child: const Text('Remove this room type'),
      ),
    ]);
  }

  Widget _planRow(_RoomType t, int i) {
    final p = t.plans[i];
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Row(
        children: [
          Checkbox(
            value: p.on,
            visualDensity: VisualDensity.compact,
            onChanged: i == 0 ? null : (v) => setState(() => p.on = v ?? false),
          ),
          Expanded(
            flex: 3,
            child: p.preset
                ? Text(p.label, style: const TextStyle(fontSize: 13))
                : TextField(controller: p.custom, decoration: _smallBox('Plan name')),
          ),
          const SizedBox(width: 6),
          Expanded(
            flex: 2,
            child: TextField(
              controller: p.price,
              enabled: p.on,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: _smallBox('Price'),
            ),
          ),
          if (!p.preset)
            IconButton(
              icon: const Icon(Icons.close, size: 18),
              onPressed: () {
                setState(() => t.plans.remove(p));
                _disposeLater([p.custom, p.price]);
              },
            ),
        ],
      ),
    );
  }

  Widget _boxCard(List<Widget> children) => Container(
        margin: const EdgeInsets.only(top: 12),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          border: Border.all(color: Colors.grey.shade300),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: children),
      );

  Widget _bookingBlock() {
    final children = <Widget>[];
    for (final o in _bookingOptions) {
      if (o['behavior'] == 'fixed_period') continue;
      final code = o['code'].toString();
      final box = _rateFor(code);
      final hint = _rateHint[code];
      children.add(_boxCard([
        Text(
          '${o['label']}${hint != null ? ' ($hint)' : ''}',
          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
        ),
        _money('Price *', box.amount, neg: box.negotiable, onNeg: (v) => box.negotiable = v),
        _money('Deposit (optional)', box.deposit),
      ]));
    }
    if (_hasFixedType) {
      children.add(_boxCard([
        const Text('Fixed periods', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
        const Text('Example: a semester or a month, with one total price.',
            style: TextStyle(fontSize: 12, color: Colors.black54)),
        for (final w in _windows)
          Padding(
            key: ObjectKey(w),
            padding: const EdgeInsets.only(top: 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () => _pickDate(w, true),
                        child: Text(w.start.isEmpty ? 'Start date' : w.start),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () => _pickDate(w, false),
                        child: Text(w.end.isEmpty ? 'End date' : w.end),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: w.price,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(
                    labelText: 'Total price for this period',
                    border: OutlineInputBorder(),
                  ),
                ),
                _negotiable(w.negotiable, (v) => w.negotiable = v),
                TextButton(
                  onPressed: () {
                    setState(() => _windows.remove(w));
                    _disposeLater([w.price]);
                  },
                  child: const Text('Remove period'),
                ),
              ],
            ),
          ),
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: OutlinedButton.icon(
            onPressed: () => setState(() => _windows.add(_newWindow())),
            icon: const Icon(Icons.add),
            label: const Text('Add period'),
          ),
        ),
      ]));
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: children);
  }


  AppBar _appBar() => AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Pricing'),
            ValueListenableBuilder<String>(
              valueListenable: _autosaver.label,
              builder: (context, text, _) => text.isEmpty
                  ? const SizedBox.shrink()
                  : Text(text, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.normal)),
            ),
          ],
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.close),
            tooltip: 'Save & exit',
            onPressed: _saving ? null : _onExitPressed,
          ),
        ],
      );

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return Scaffold(
        appBar: AppBar(title: const Text('Pricing')),
        body: const Center(child: CircularProgressIndicator()),
      );
    }
    if (_loadFailed) {
      return Scaffold(
        appBar: AppBar(title: const Text('Pricing')),
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('Could not load this listing. Please check your internet.'),
              const SizedBox(height: 12),
              ElevatedButton(
                onPressed: () {
                  setState(() {
                    _loading = true;
                    _loadFailed = false;
                  });
                  _load();
                },
                child: const Text('Try Again'),
              ),
            ],
          ),
        ),
      );
    }

    if (!_saving) _autosaver.update(_payload()); // checkbox / dropdown badalne par bhi autosave

    final mode = _mode;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop) _goBack();
      },
      child: Scaffold(
        appBar: _appBar(),
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Row(
              children: [
                Expanded(
                  child: Text.rich(
                    TextSpan(
                      text: 'Listing for: ',
                      children: [
                        TextSpan(
                          text: _purposeLabel,
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                      ],
                    ),
                  ),
                ),
                if (_canChange)
                  TextButton(
                    onPressed: _saving ? null : () => setState(() => _showChange = !_showChange),
                    child: Text(_showChange ? 'Close' : 'Change'),
                  ),
              ],
            ),
            IssueBanner(match: ListingIssues.isPricing),
            if (_showChange && _canChange)
              OptionGroup(
                title: 'Listing for',
                options: _allowedPurposes,
                selected: [_purpose],
                onPick: _changePurpose,
              ),
            if (mode == 'sale') _saleBlock(),
            if (mode == 'rent') _rentBlock(),
            if (mode == 'lease') _leaseBlock(),
            if (mode == 'booking') _bookingBlock(),
            if (mode == 'rooms') _roomsBlock(),
            const SizedBox(height: 24),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: _saving ? null : _goBack,
                    child: const Text('Back'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  flex: 2,
                  child: ElevatedButton(
                    onPressed: _saving ? null : _goNext,
                    style: ElevatedButton.styleFrom(padding: const EdgeInsets.all(14)),
                    child: _saving
                        ? const SizedBox(
                            height: 20, width: 20, child: CircularProgressIndicator(strokeWidth: 2))
                        : const Text('Save & Next'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}