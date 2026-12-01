import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import '../data/india_states_districts.dart';
import '../services/catalog_service.dart';
import '../services/location_service.dart';
import '../services/project_patch_service.dart';
import '../services/project_service.dart';
import '../services/property_service.dart';
import '../utils/api_error.dart';
import '../utils/autosaver.dart';
import '../utils/wizard_exit.dart';
import 'post_project_amenities_screen.dart';

num? _numOrNull(String text) {
  final d = double.tryParse(text.trim());
  if (d == null) return null;
  return d == d.truncateToDouble() ? d.toInt() : d;
}

String _fmtNum(dynamic v) {
  if (v == null) return '';
  final d = double.tryParse(v.toString());
  if (d == null) return v.toString();
  return d == d.truncateToDouble() ? d.toInt().toString() : d.toString();
}

const _rentUnits = [
  ['per_day', 'Per Day'],
  ['per_month', 'Per Month'],
  ['per_year', 'Per Year'],
];

class PostProjectDetailsScreen extends StatefulWidget {
  final int projectId;

  const PostProjectDetailsScreen({super.key, required this.projectId});

  @override
  State<PostProjectDetailsScreen> createState() => _PostProjectDetailsScreenState();
}

class _PostProjectDetailsScreenState extends State<PostProjectDetailsScreen> {
  final _name = TextEditingController();
  final _builder = TextEditingController();
  final _totalUnits = TextEditingController();
  final _startingPrice = TextEditingController();
  final _search = TextEditingController();
  final _pincode = TextEditingController();
  final _country = TextEditingController(text: "India");
  final _city = TextEditingController();
  final _locality = TextEditingController();
  late final List<TextEditingController> _watched;
  final FocusNode _localityFocus = FocusNode();
  final FocusNode _nameFocus = FocusNode();
  final FocusNode _priceFocus = FocusNode();

  String? _selectedState;
  String? _selectedDistrict;
  String _listingType = 'rent';
  String _startingPriceUnit = 'per_month';
  String _defaultUnit = 'per_month';
  List<String> _allowedPurposes = ['sale', 'rent'];
  int _unitCount = 1; // pata na ho to "Change" band
  String _status = 'draft';

  final MapController _mapController = MapController();
  final ScrollController _scroll = ScrollController();
  final GlobalKey _bottomKey = GlobalKey();
  static const LatLng _patna = LatLng(25.5941, 85.1376);

  LatLng? _point;
  String? _detected;
  List<LocationResult> _results = [];
  bool _searching = false;
  bool _fetching = false;
  bool _lookingPin = false;
  bool _confirmed = false;
  bool _saving = false;
  bool _loading = true;
  bool _loadFailed = false;
  bool _mismatchNote = false;

  late final Autosaver _autosaver = Autosaver(
    save: () => ProjectPatchService.patchOrThrow(widget.projectId, _payload()),
  );

  @override
  void initState() {
    super.initState();
    _watched = [_name, _builder, _totalUnits, _startingPrice, _pincode, _city, _locality];
    for (final c in _watched) {
      c.addListener(_touch);
    }
    _localityFocus.addListener(() {
      if (!_localityFocus.hasFocus) _autoFetchPincode();
    });
    _load();
  }

  @override
  void dispose() {
    _autosaver.dispose();
    for (final c in [..._watched, _search, _country]) {
      c.dispose();
    }
    _scroll.dispose();
    _localityFocus.dispose();
    _nameFocus.dispose();
    _priceFocus.dispose();
    super.dispose();
  }

  void _touch() {
    if (_loading || _saving) return;
    _autosaver.update(_payload());
  }

  // ------------------------------------------------------------ server se bharna
  Future<void> _load() async {
    _loading = true;
    try {
      final p = await ProjectService.fetchProjectRaw(widget.projectId);
      final catalog = await CatalogService.fetch();
      var unitCount = 1;
      try {
        unitCount = (await PropertyService.fetchUnitsForProject(widget.projectId)).length;
      } catch (_) {}

      Map<String, dynamic>? type;
      for (final t in (catalog['property_types'] as List<dynamic>? ?? [])) {
        if (t is Map && t['id'] == p['property_type_pk']) type = Map<String, dynamic>.from(t);
      }
      final allowed = <String>[
        for (final x in (type?['purposes'] as List<dynamic>? ?? []))
          if (x is Map && (x['code'] == 'sale' || x['code'] == 'rent')) x['code'].toString(),
      ];
      final typeName = (type?['name'] ?? '').toString().toLowerCase();
      _defaultUnit = type?['is_bookable'] == true
          ? 'per_day'
          : (typeName.contains('plot') ? 'per_year' : 'per_month');

      final unit = (p['starting_price_unit'] ?? '').toString();
      _listingType = (p['listing_type'] ?? 'rent').toString();
      _allowedPurposes = allowed.isEmpty ? ['sale', 'rent'] : allowed;
      _unitCount = unitCount;
      _status = (p['approval_status'] ?? 'draft').toString();
      _startingPriceUnit = ['per_day', 'per_month', 'per_year'].contains(unit) ? unit : _defaultUnit;

      _name.text = (p['name'] ?? '').toString();
      _builder.text = (p['builder_name'] ?? '').toString();
      _totalUnits.text = _fmtNum(p['total_units']);
      _startingPrice.text = _fmtNum(p['starting_price']);
      _pincode.text = (p['pincode'] ?? '').toString();
      _country.text = (p['country'] ?? '').toString().isEmpty ? 'India' : p['country'].toString();
      _city.text = (p['city'] ?? '').toString();
      _locality.text = (p['locality'] ?? '').toString();
      final st = (p['state'] ?? '').toString();
      final di = (p['district'] ?? '').toString();
      _selectedState = st.isEmpty ? null : _matchState(st);
      _selectedDistrict = (_selectedState != null && di.isNotEmpty) ? _matchDistrict(_selectedState!, di) : null;
      final lat = p['latitude'];
      final lng = p['longitude'];
      if (lat != null && lng != null) {
        _point = LatLng((lat as num).toDouble(), (lng as num).toDouble());
      }
      // Confirmed tabhi jab map ka point aur locality dono saved hon
      _confirmed = _point != null && _locality.text.trim().isNotEmpty;

      _autosaver.setEnabled(_status != 'approved');
      _autosaver.resetBaseline();
      if (!mounted) return;
      setState(() {
        _loading = false;
        _loadFailed = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _loadFailed = true;
      });
    }
  }

  Map<String, dynamic> _payload() => {
        'name': _name.text.trim(),
        'builder_name': _builder.text.trim(),
        'locality': _locality.text.trim(),
        'city': _city.text.trim(),
        'total_units': int.tryParse(_totalUnits.text.trim()),
        'starting_price': _numOrNull(_startingPrice.text),
        'starting_price_unit': _listingType == 'rent' ? _startingPriceUnit : 'per_sqft',
        if (_confirmed) ...{
          'pincode': _pincode.text.trim(),
          'country': _country.text.trim(),
          'state': _selectedState ?? '',
          'district': _selectedDistrict ?? '',
          'latitude': _point?.latitude,
          'longitude': _point?.longitude,
        },
      };

  // ------------------------------------------------------------ location
  String? _matchState(String raw) {
    final n = raw.trim().toLowerCase();
    if (n.isEmpty) return null;
    for (final k in indiaStatesList) {
      if (k.toLowerCase() == n) return k;
    }
    return null;
  }

  String? _matchDistrict(String state, String raw) {
    final n = raw.trim().toLowerCase();
    final list = indiaStatesDistricts[state];
    if (n.isEmpty || list == null) return null;
    for (final d in list) {
      if (d.toLowerCase() == n) return d;
    }
    return null;
  }

  Future<void> _autoFetchPincode() async {
    if (_pincode.text.trim().isNotEmpty || _confirmed) return;
    if (_selectedState == null || _selectedDistrict == null) return;
    if (_city.text.trim().isEmpty || _locality.text.trim().isEmpty) return;
    try {
      final r = await LocationService.searchAddress(
          "${_locality.text.trim()}, ${_city.text.trim()}, $_selectedDistrict, $_selectedState, India");
      if (r.isNotEmpty && r.first.pincode.isNotEmpty && mounted) {
        setState(() {
          _pincode.text = r.first.pincode;
          _point ??= LatLng(r.first.latitude, r.first.longitude);
        });
      }
    } catch (_) {}
  }

  void _applyLocation(LocationResult result, {LatLng? point}) {
    final st = _matchState(result.state);
    final di = st != null ? _matchDistrict(st, result.district) : null;
    setState(() {
      if (point != null) _point = point;
      _detected = result.displayAddress;
      _country.text = result.country;
      _city.text = result.city;
      _pincode.text = result.pincode; // khaali aaye to purana galat pincode na rahe
      _selectedState = st;
      _selectedDistrict = di;
      _mismatchNote = st == null || di == null;
      _confirmed = false;
    });
    _fillPincodeIfMissing(result, point ?? _point);
  }

  Future<void> _fillPincodeIfMissing(LocationResult result, LatLng? point) async {
    if (result.pincode.isNotEmpty || point == null) return;
    try {
      final found = await LocationService.searchAddress(result.displayAddress);
      for (final r in found) {
        final near = (r.latitude - point.latitude).abs() < 0.03 && (r.longitude - point.longitude).abs() < 0.03;
        if (r.pincode.isNotEmpty && near) {
          if (!mounted) return;
          setState(() => _pincode.text = r.pincode);
          return;
        }
      }
    } catch (_) {}
  }

  void _snack(String m) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

  Future<void> _useCurrentLocation() async {
    setState(() => _fetching = true);
    try {
      final pos = await LocationService.getCurrentPosition();
      final result = await LocationService.reverseGeocode(pos.latitude, pos.longitude);
      final point = LatLng(pos.latitude, pos.longitude);
      _applyLocation(result, point: point);
      _mapController.move(point, 16);
    } catch (e) {
      if (mounted) _snack(e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _fetching = false);
    }
  }

  Future<void> _runSearch() async {
    final q = _search.text.trim();
    if (q.isEmpty) return;
    setState(() => _searching = true);
    try {
      final r = await LocationService.searchAddress(q);
      if (mounted) setState(() => _results = r);
    } catch (_) {
      if (mounted) _snack("Search failed. Please try again.");
    } finally {
      if (mounted) setState(() => _searching = false);
    }
  }

  void _pickResult(LocationResult r) {
    final point = LatLng(r.latitude, r.longitude);
    setState(() {
      _results = [];
      _search.text = r.displayAddress;
    });
    _applyLocation(r, point: point);
    _mapController.move(point, 16);
  }

  Future<void> _onMapTap(LatLng point) async {
    if (_confirmed) return;
    setState(() => _fetching = true);
    try {
      _applyLocation(await LocationService.reverseGeocode(point.latitude, point.longitude), point: point);
    } catch (_) {
      if (mounted) _snack("Could not fetch address. Please try again.");
    } finally {
      if (mounted) setState(() => _fetching = false);
    }
  }

  Future<void> _onPincodeChanged(String value) async {
    if (value.length != 6) return;
    setState(() => _lookingPin = true);
    try {
      final result = await LocationService.lookupPincode(value);
      final st = _matchState(result.state);
      final di = st != null ? _matchDistrict(st, result.district) : null;
      if (!mounted) return;
      setState(() {
        _selectedState = st;
        _selectedDistrict = di;
        _city.text = result.city;
        _country.text = result.country;
        _mismatchNote = st == null || di == null;
      });
      try {
        final found = await LocationService.searchAddress("$value, ${result.city}, ${result.state}, India");
        if (found.isNotEmpty && mounted) {
          final point = LatLng(found.first.latitude, found.first.longitude);
          setState(() => _point = point);
          _mapController.move(point, 14);
        }
      } catch (_) {}
    } catch (e) {
      if (mounted) _snack(e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _lookingPin = false);
    }
  }

  Future<void> _confirmLocation() async {
    if (_selectedState == null || _selectedDistrict == null || _city.text.trim().isEmpty) {
      ApiError.show(context, "State, District and City are required.");
      return;
    }
    if (_locality.text.trim().isEmpty) {
      ApiError.show(context, "Locality / Complete Address is required.");
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() => _confirmed = true);
    await Future.delayed(const Duration(milliseconds: 300));
    if (!mounted) return;
    final ctx = _bottomKey.currentContext;
    if (ctx != null) {
      await Scrollable.ensureVisible(ctx, duration: const Duration(milliseconds: 300), alignment: 1.0);
    }
  }

  // ------------------------------------------------------------ buttons
  Future<void> _changePurpose() async {
    final next = _listingType == 'sale' ? 'rent' : 'sale';
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        content: Text(
            'Change this project to ${next == 'sale' ? 'Sale' : 'Rent'}? The starting price will be cleared, because it means something different.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Cancel')),
          ElevatedButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('Change')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final unit = next == 'rent' ? _defaultUnit : 'per_sqft';
    setState(() => _saving = true);
    final r = await ProjectPatchService.patch(
        widget.projectId, {'listing_type': next, 'starting_price': null, 'starting_price_unit': unit});
    if (!mounted) return;
    if (r['success'] != true) {
      setState(() => _saving = false);
      await ApiError.show(context, ApiError.fromBody(r['error']));
      return;
    }
    setState(() {
      _listingType = next;
      _startingPrice.text = '';
      if (next == 'rent') _startingPriceUnit = _defaultUnit;
      _saving = false;
    });
    _autosaver.resetBaseline();
  }

  Future<void> _saveAndContinue() async {
    FocusScope.of(context).unfocus();
    if (_name.text.trim().isEmpty || _locality.text.trim().isEmpty) {
      await ApiError.show(context, 'Please enter at least the project name and locality.');
      if (!mounted) return;
      (_name.text.trim().isEmpty ? _nameFocus : _localityFocus).requestFocus();
      return;
    }
    final price = _numOrNull(_startingPrice.text);
    if (price == null || price <= 0) {
      await ApiError.show(context, _listingType == 'sale' ? 'Starting Price is required.' : 'Starting Rent is required.');
      if (!mounted) return;
      _priceFocus.requestFocus();
      return;
    }
    if (!_confirmed) {
      await ApiError.show(context, 'Please enter the location and tap Confirm Location first.');
      if (!mounted) return;
      final target = _bottomKey.currentContext;
      if (target != null) {
        Scrollable.ensureVisible(target, duration: const Duration(milliseconds: 300), alignment: 0.5);
      }
      return;
    }
    setState(() => _saving = true);
    final payload = _payload();
    final r = await ProjectPatchService.patch(widget.projectId, payload);
    if (r['success'] != true) {
      if (!mounted) return;
      setState(() => _saving = false);
      await ApiError.show(context, ApiError.fromBody(r['error']));
      return;
    }
    final fin = await ProjectService.finalizeDetails(widget.projectId);
    if (!mounted) return;
    setState(() => _saving = false);
    if (fin['success'] != true) {
      await ApiError.show(context, fin['error']?.toString() ?? ApiError.fallback);
      return;
    }
    _autosaver.markSaved(payload);
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => PostProjectAmenitiesScreen(projectId: widget.projectId)),
    );
  }

  Future<void> _onExitPressed() async {
    if (_saving) return;
    final choice = await WizardExit.askLeaveProject(context);
    if (choice == null || !mounted) return;
    setState(() => _saving = true);
    final r = await ProjectPatchService.patch(widget.projectId, _payload());
    if (!mounted) return;
    setState(() => _saving = false);
    if (r['success'] != true) {
      await ApiError.show(context, ApiError.fromBody(r['error']));
      return;
    }
    if (!mounted) return;
    WizardExit.toMyProjects(context);
  }

  // ------------------------------------------------------------ UI
  Widget _field(String label, TextEditingController c,
          {bool enabled = true, TextInputType? type, FocusNode? focus}) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: TextField(
          controller: c,
          focusNode: focus,
          enabled: enabled,
          keyboardType: type,
          decoration: InputDecoration(labelText: label, border: const OutlineInputBorder()),
        ),
      );

  Widget _priceRow() {
    final rent = _listingType == 'rent';
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          flex: rent ? 5 : 1,
          child: TextField(
            focusNode: _priceFocus,
            controller: _startingPrice,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(
              labelText: rent ? "Starting Rent From *" : "Starting Price From *",
              suffixText: rent ? null : "/Sq.Ft.",
              border: const OutlineInputBorder(),
            ),
          ),
        ),
        if (rent) ...[
          const SizedBox(width: 8),
          Expanded(
            flex: 4,
            child: SizedBox(
              height: 56,
              child: DropdownButtonFormField<String>(
                key: ValueKey('su$_startingPriceUnit'),
                initialValue: _startingPriceUnit,
                isExpanded: true,
                decoration: const InputDecoration(
                  border: OutlineInputBorder(),
                  contentPadding: EdgeInsets.symmetric(horizontal: 12),
                ),
                items: _rentUnits
                    .map((o) => DropdownMenuItem(value: o[0], child: Text(o[1], maxLines: 1)))
                    .toList(),
                onChanged: (v) => setState(() {
                  if (v != null) _startingPriceUnit = v;
                }),
              ),
            ),
          ),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return Scaffold(appBar: AppBar(title: const Text("Project Details")), body: const Center(child: CircularProgressIndicator()));
    }
    if (_loadFailed) {
      return Scaffold(
        appBar: AppBar(title: const Text("Project Details")),
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text("Could not load this project. Please check your internet."),
              const SizedBox(height: 12),
              ElevatedButton(
                onPressed: () {
                  setState(() {
                    _loading = true;
                    _loadFailed = false;
                  });
                  _load();
                },
                child: const Text("Try Again"),
              ),
            ],
          ),
        ),
      );
    }
    if (!_saving) _autosaver.update(_payload());

    final districts = _selectedState != null ? (indiaStatesDistricts[_selectedState] ?? <String>[]) : <String>[];
    final canChange = _unitCount == 0 && _allowedPurposes.contains(_listingType == 'sale' ? 'rent' : 'sale');

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop) _onExitPressed();
      },
      child: Scaffold(
        appBar: AppBar(
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text("Project Details"),
              ValueListenableBuilder<String>(
                valueListenable: _autosaver.label,
                builder: (context, text, _) => text.isEmpty
                    ? const SizedBox.shrink()
                    : Text(text, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.normal)),
              ),
            ],
          ),
          actions: [
            IconButton(icon: const Icon(Icons.close), tooltip: "Save & exit", onPressed: _saving ? null : _onExitPressed),
          ],
        ),
        body: SingleChildScrollView(
          controller: _scroll,
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (_status == 'approved')
                Container(
                  margin: const EdgeInsets.only(bottom: 12),
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(color: const Color(0xFFFFF8E1), borderRadius: BorderRadius.circular(8)),
                  child: const Text(
                    'This project is live. Changing its name, builder, type or address sends it back for admin approval. '
                    'Changes are saved only when you tap Save & Continue.',
                    style: TextStyle(fontSize: 12),
                  ),
                ),
              _field("Project Name *", _name, focus: _nameFocus),
              _field("Builder Name (optional)", _builder),
              Row(
                children: [
                  Expanded(
                    child: Text.rich(TextSpan(text: 'Listing for: ', children: [
                      TextSpan(
                        text: _listingType == 'sale' ? 'Sale' : 'Rent',
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                    ])),
                  ),
                  if (canChange)
                    TextButton(onPressed: _saving ? null : _changePurpose, child: const Text('Change')),
                ],
              ),
              const Text(
                "This applies to the whole project. All units follow it. It can be changed only while the project has no units.",
                style: TextStyle(fontSize: 11, color: Colors.black54),
              ),
              const SizedBox(height: 12),
              _field("Total Units (optional)", _totalUnits, type: TextInputType.number),
              _priceRow(),
              const SizedBox(height: 6),
              const Text(
                "A display-only reference (\"Starting from ₹X\"). Actual prices are set per unit.",
                style: TextStyle(fontSize: 11, color: Colors.black54),
              ),
              const SizedBox(height: 16),
              const Text("Location", style: TextStyle(fontWeight: FontWeight.bold)),
              const Text(
                "Enter Pincode or set location on the map. Locality must be entered manually.",
                style: TextStyle(fontSize: 12, color: Colors.black54),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _pincode,
                enabled: !_confirmed,
                keyboardType: TextInputType.number,
                maxLength: 6,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                onChanged: _onPincodeChanged,
                decoration: InputDecoration(
                  labelText: "Pincode",
                  border: const OutlineInputBorder(),
                  suffixIcon: _lookingPin
                      ? const Padding(
                          padding: EdgeInsets.all(12),
                          child: SizedBox(height: 16, width: 16, child: CircularProgressIndicator(strokeWidth: 2)),
                        )
                      : null,
                ),
              ),
              _field("Country", _country, enabled: !_confirmed),
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: DropdownButtonFormField<String>(
                  key: ValueKey('state_$_selectedState'),
                  initialValue: _selectedState,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: "State", border: OutlineInputBorder()),
                  items: indiaStatesList.map((s) => DropdownMenuItem(value: s, child: Text(s))).toList(),
                  onChanged: _confirmed
                      ? null
                      : (v) => setState(() {
                            _selectedState = v;
                            _selectedDistrict = null;
                            _mismatchNote = false;
                          }),
                ),
              ),
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: DropdownButtonFormField<String>(
                  key: ValueKey('dist_${_selectedState}_$_selectedDistrict'),
                  initialValue: _selectedDistrict,
                  isExpanded: true,
                  decoration: InputDecoration(
                    labelText: _selectedState == null ? "District (select State first)" : "District",
                    border: const OutlineInputBorder(),
                  ),
                  items: districts.map((d) => DropdownMenuItem(value: d, child: Text(d))).toList(),
                  onChanged: (_selectedState == null || _confirmed) ? null : (v) => setState(() => _selectedDistrict = v),
                ),
              ),
              if (_mismatchNote)
                const Padding(
                  padding: EdgeInsets.only(bottom: 10),
                  child: Text(
                    "Could not auto-match State/District exactly. Please select them manually above.",
                    style: TextStyle(fontSize: 11, color: Colors.orange),
                  ),
                ),
              _field("City", _city, enabled: !_confirmed),
              const Text("Or set location using the map:", style: TextStyle(fontSize: 12)),
              const SizedBox(height: 4),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _search,
                      enabled: !_confirmed,
                      decoration: const InputDecoration(hintText: "Search address...", border: OutlineInputBorder()),
                      onSubmitted: (_) => _runSearch(),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton(
                    onPressed: _confirmed ? null : _runSearch,
                    icon: _searching
                        ? const SizedBox(height: 16, width: 16, child: CircularProgressIndicator(strokeWidth: 2))
                        : const Icon(Icons.search),
                  ),
                ],
              ),
              if (_results.isNotEmpty)
                Container(
                  margin: const EdgeInsets.only(top: 4),
                  decoration: BoxDecoration(border: Border.all(color: Colors.grey.shade300)),
                  child: Column(
                    children: _results
                        .map((r) => ListTile(
                              title: Text(r.displayAddress, maxLines: 2, overflow: TextOverflow.ellipsis),
                              onTap: () => _pickResult(r),
                            ))
                        .toList(),
                  ),
                ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: _confirmed || _fetching ? null : _useCurrentLocation,
                icon: _fetching
                    ? const SizedBox(height: 16, width: 16, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.my_location),
                label: const Text("Use Current Location"),
              ),
              const SizedBox(height: 8),
              SizedBox(
                height: 220,
                child: FlutterMap(
                  mapController: _mapController,
                  options: MapOptions(
                    initialCenter: _point ?? _patna,
                    initialZoom: 13,
                    interactionOptions:
                        InteractionOptions(flags: InteractiveFlag.all & ~InteractiveFlag.rotate),
                    onTap: (tapPosition, point) => _onMapTap(point),
                  ),
                  children: [
                    TileLayer(
                      urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                      userAgentPackageName: 'com.niceplace.niceplace_app',
                    ),
                    if (_point != null)
                      MarkerLayer(markers: [
                        Marker(
                          point: _point!,
                          width: 40,
                          height: 40,
                          alignment: Alignment.topCenter,
                          rotate: true,
                          child: const Icon(Icons.location_pin, color: Colors.red, size: 40),
                        ),
                      ]),
                  ],
                ),
              ),
              if (_detected != null)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text("Detected: $_detected", style: const TextStyle(color: Colors.black54, fontSize: 11)),
                ),
              const SizedBox(height: 16),
              TextField(
                controller: _locality,
                focusNode: _localityFocus,
                enabled: !_confirmed,
                maxLines: 3,
                decoration: const InputDecoration(
                  labelText: "Locality / Complete Address *",
                  hintText: "e.g. Near Boring Road Chauraha",
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              Container(
                key: _bottomKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (!_confirmed)
                      ElevatedButton(onPressed: _confirmLocation, child: const Text("Confirm Location"))
                    else
                      Row(
                        children: [
                          const Expanded(child: Text("✅ Location Confirmed", style: TextStyle(color: Colors.green))),
                          TextButton(onPressed: () => setState(() => _confirmed = false), child: const Text("Edit")),
                        ],
                      ),
                    const SizedBox(height: 24),
                    ElevatedButton(
                      onPressed: _saving ? null : _saveAndContinue,
                      style: ElevatedButton.styleFrom(padding: const EdgeInsets.all(14)),
                      child: _saving
                          ? const SizedBox(height: 20, width: 20, child: CircularProgressIndicator(strokeWidth: 2))
                          : const Text("Save & Continue"),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}