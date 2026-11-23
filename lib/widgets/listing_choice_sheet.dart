import 'dart:math';
import 'package:flutter/material.dart';
import '../services/catalog_service.dart';
import '../services/listing_draft_service.dart';
import '../utils/api_error.dart';
import 'option_group.dart';

const _listedByOptions = [
  {'code': 'owner', 'label': 'Owner'},
  {'code': 'agent', 'label': 'Agent'},
  {'code': 'builder', 'label': 'Builder'},
];
const _projectPurposes = ['sale', 'rent']; // project ke units sale ya rent hote hain

/// Type chunne ke baad aane wala popup. Success par {'kind': 'property'|'project', 'id': int} lautata hai.
class ListingChoiceSheet extends StatefulWidget {
  final Map<String, dynamic> type;
  final Map<String, dynamic>? me;

  const ListingChoiceSheet({super.key, required this.type, required this.me});

  @override
  State<ListingChoiceSheet> createState() => _ListingChoiceSheetState();
}

class _ListingChoiceSheetState extends State<ListingChoiceSheet> {
  late final String _requestId;

  String _listedBy = 'owner';
  String _structureCode = '';
  List<String> _subTypeCodes = [];
  String _locatedInCode = '';
  String _purpose = '';
  List<String> _suitableForCodes = [];
  List<String> _bookingTypeCodes = [];
  String _agentStatus = '';

  bool _submitting = false;
  String? _error;

  Map<String, dynamic> get _t => widget.type;

  Map<String, dynamic>? _sub(String key) {
    final v = _t[key];
    return v is Map ? Map<String, dynamic>.from(v) : null;
  }

  // ---- catalog se: is type ke liye popup mein kya poochna hai
  List<Map<String, dynamic>> get _structures =>
      CatalogService.activeOptions(_sub('structure')?['options']);

  Map<String, dynamic>? get _chosenStructure {
    for (final o in _structures) {
      if (o['code'] == _structureCode) return o;
    }
    return null;
  }

  bool get _isProject => _chosenStructure?['kind'] == 'project';
  bool get _canBeBuilder => _structures.any((o) => o['kind'] == 'project');

  List<Map<String, dynamic>> get _listedByChoices => _listedByOptions
      .where((o) => o['code'] != 'builder' || _canBeBuilder)
      .map((o) => Map<String, dynamic>.from(o))
      .toList();

  Map<String, dynamic>? get _subTypesCfg => _sub('sub_types');
  List<Map<String, dynamic>> get _subTypes {
    final cfg = _subTypesCfg;
    if (cfg == null || cfg['mode'] == 'none') return [];
    return CatalogService.activeOptions(cfg['options']);
  }

  bool get _subTypeMulti => _subTypesCfg?['mode'] == 'multi';

  List<Map<String, dynamic>> get _locatedIn {
    final li = _sub('structure')?['located_in'];
    if (li is Map && li['show'] == true) return CatalogService.activeOptions(li['options']);
    return [];
  }

  List<Map<String, dynamic>> get _purposes => CatalogService.activeOptions(_t['purposes']);
  List<Map<String, dynamic>> get _shownPurposes => _isProject
      ? _purposes.where((p) => _projectPurposes.contains(p['code'])).toList()
      : _purposes;

  Map<String, dynamic>? get _suitableCfg => _sub('suitable_for');
  List<Map<String, dynamic>> get _suitableFor {
    final cfg = _suitableCfg;
    if (cfg == null || cfg['show'] == false) return [];
    return CatalogService.activeOptions(cfg['options']);
  }

  bool get _suitableMulti => !(_suitableCfg != null && _suitableCfg!['multi'] == false);

  Map<String, dynamic>? get _bookingCfg => _sub('booking_types');
  List<Map<String, dynamic>> get _bookingTypes {
    final cfg = _bookingCfg;
    if (_t['template'] == 'room_based' || cfg == null || cfg['show'] == false) return [];
    return CatalogService.activeOptions(cfg['options']);
  }

  bool get _bookingMulti => !(_bookingCfg != null && _bookingCfg!['multi'] == false);

  bool get _isVerifiedAgent {
    final me = widget.me;
    return me != null &&
        me['registration_verified'] == true &&
        me['registration_role'] == 'agent';
  }

  @override
  void initState() {
    super.initState();
    // Ek popup = ek id. Same request dobara gayi to server wahi draft lautata hai.
    _requestId = '${DateTime.now().microsecondsSinceEpoch}-${Random().nextInt(1 << 31)}';
    final purposes = _purposes;
    Map<String, dynamic>? firstPurpose;
    for (final p in purposes) {
      if (p['default'] == true) {
        firstPurpose = p;
        break;
      }
    }
    firstPurpose ??= purposes.isNotEmpty ? purposes.first : null;
    _purpose = (firstPurpose?['code'] ?? '').toString();

    final structures = _structures;
    Map<String, dynamic>? firstSingle;
    for (final o in structures) {
      if (o['kind'] == 'single') {
        firstSingle = o;
        break;
      }
    }
    firstSingle ??= structures.length == 1 ? structures.first : null;
    _structureCode = (firstSingle?['code'] ?? '').toString();
  }

  void _pickStructure(String code) {
    setState(() {
      _structureCode = code;
      Map<String, dynamic>? row;
      for (final o in _structures) {
        if (o['code'] == code) row = o;
      }
      // project sirf sale/rent hota hai: purpose kuch aur tha to badal do
      if (row != null && row['kind'] == 'project' && !_projectPurposes.contains(_purpose)) {
        final first = _purposes.where((p) => _projectPurposes.contains(p['code'])).toList();
        _purpose = first.isNotEmpty ? first.first['code'].toString() : '';
      }
    });
  }

  void _pickMulti(List<String> list, String code, bool multi) {
    setState(() {
      if (!multi) {
        list
          ..clear()
          ..add(code);
      } else if (list.contains(code)) {
        list.remove(code);
      } else {
        list.add(code);
      }
    });
  }

  String _validate() {
    if (_listedBy == 'agent' && !_isVerifiedAgent) {
      if (_agentStatus.isEmpty) return 'Please choose: registered agent or not registered.';
      if (_agentStatus == 'registered') {
        return 'Your registration is not verified yet. Apply for the Registered Agent tag in your Profile, or choose Not registered to continue.';
      }
    }
    if (_structures.isNotEmpty &&
        _sub('structure')?['required'] == true &&
        _structureCode.isEmpty) {
      return 'Please choose single property or project.';
    }
    if (_purpose.isEmpty) return 'Please choose what you are here for.';
    if (_isProject) return '';
    if (_subTypes.isNotEmpty && _subTypesCfg?['required'] == true && _subTypeCodes.isEmpty) {
      return 'Please choose: ${_subTypesCfg?['label'] ?? 'type'}.';
    }
    if (_suitableFor.isNotEmpty && _suitableCfg?['required'] == true && _suitableForCodes.isEmpty) {
      return 'Please choose who this is suitable for.';
    }
    if (_bookingTypes.isNotEmpty && _bookingCfg?['required'] == true && _bookingTypeCodes.isEmpty) {
      return 'Please choose at least one booking type.';
    }
    return '';
  }

  Future<void> _submit() async {
    final message = _validate();
    if (message.isNotEmpty) {
      setState(() => _error = message);
      return;
    }
    setState(() {
      _submitting = true;
      _error = null;
    });

    Map<String, dynamic> result;
    if (_isProject) {
      result = await ListingDraftService.createProject({
        'property_type_id': _t['id'],
        'structure_code': _structureCode,
        'listed_by': _listedBy,
        'listing_type': _purpose,
        'client_request_id': _requestId,
      });
    } else {
      final body = <String, dynamic>{
        'property_type_id': _t['id'],
        'title': '',
        'price': null,
        'locality': '',
        'purpose': _purpose,
        'listed_by': _listedBy,
        'client_request_id': _requestId,
      };
      if (_structureCode.isNotEmpty) body['structure_code'] = _structureCode;
      if (_subTypes.isNotEmpty) body['sub_type_codes'] = _subTypeCodes;
      if (_locatedIn.isNotEmpty && _locatedInCode.isNotEmpty) {
        body['located_in_code'] = _locatedInCode;
      }
      if (_suitableFor.isNotEmpty) body['suitable_for_codes'] = _suitableForCodes;
      if (_bookingTypes.isNotEmpty) body['booking_type_codes'] = _bookingTypeCodes;
      result = await ListingDraftService.createProperty(body);
    }

    if (!mounted) return;
    if (result['success'] == true) {
      Navigator.pop(context, {
        'kind': _isProject ? 'project' : 'property',
        'id': result['data']['id'],
      });
    } else {
      setState(() {
        _submitting = false;
        _error = ApiError.fromBody(result['error']);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final structures = _structures;
    return Padding(
      padding: EdgeInsets.only(
        left: 20,
        right: 20,
        top: 20,
        bottom: MediaQuery.of(context).viewInsets.bottom + 20,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text((_t['name'] ?? '').toString(),
                style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
            if (structures.isNotEmpty)
              OptionGroup(
                title: 'Is this a single property or part of a project?',
                hint:
                    'Choose the project option if this is one of many units in a society, builder project or complex.',
                options: structures,
                selected: [_structureCode],
                onPick: _pickStructure,
              ),
            OptionGroup(
              title: 'You are:',
              options: _listedByChoices,
              selected: [_listedBy],
              onPick: (code) => setState(() => _listedBy = code),
            ),
            if (_listedBy == 'agent')
              if (_isVerifiedAgent)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    'You are a ${widget.me?['registration_label'] ?? 'Registered Agent'} ✓ '
                    '(${widget.me?['agency_name'] ?? ''}). Your listing will show your firm name and the verified badge.',
                    style: const TextStyle(fontSize: 13),
                  ),
                )
              else ...[
                OptionGroup(
                  title: 'Are you a registered agent?',
                  options: const [
                    {'code': 'registered', 'label': 'Registered'},
                    {'code': 'not_registered', 'label': 'Not registered'},
                  ],
                  selected: [_agentStatus],
                  onPick: (code) => setState(() => _agentStatus = code),
                ),
                if (_agentStatus == 'registered')
                  const Padding(
                    padding: EdgeInsets.only(top: 6),
                    child: Text(
                      'Your registration is not verified yet. Get verified first from your Profile (Tags you can apply for, then Registered Agent). You can continue now as Not registered.',
                      style: TextStyle(fontSize: 13, color: Color(0xFF8A6D00)),
                    ),
                  ),
                if (_agentStatus == 'not_registered')
                  const Padding(
                    padding: EdgeInsets.only(top: 6),
                    child: Text(
                      'Your listing will show you as an Agent, without a verified badge.',
                      style: TextStyle(fontSize: 12, color: Colors.black54),
                    ),
                  ),
              ],
            if (_isProject) ...[
              OptionGroup(
                title: 'You are here for:',
                options: _shownPurposes,
                selected: [_purpose],
                onPick: (code) => setState(() => _purpose = code),
              ),
              const Padding(
                padding: EdgeInsets.only(top: 14),
                child: Text(
                  'You will add the project details and then the units on the next screens.',
                  style: TextStyle(fontSize: 13, color: Colors.black54),
                ),
              ),
            ] else ...[
              if (_subTypes.isNotEmpty)
                OptionGroup(
                  title: (_subTypesCfg?['label'] ?? 'Type').toString(),
                  options: _subTypes,
                  selected: _subTypeCodes,
                  multi: _subTypeMulti,
                  onPick: (code) => _pickMulti(_subTypeCodes, code, _subTypeMulti),
                ),
              if (_locatedIn.isNotEmpty)
                OptionGroup(
                  title: 'Located in',
                  options: _locatedIn,
                  selected: [_locatedInCode],
                  onPick: (code) => setState(() => _locatedInCode = code),
                ),
              OptionGroup(
                title: 'You are here for:',
                options: _shownPurposes,
                selected: [_purpose],
                onPick: (code) => setState(() => _purpose = code),
              ),
              if (_suitableFor.isNotEmpty)
                OptionGroup(
                  title: 'Suitable for:',
                  options: _suitableFor,
                  selected: _suitableForCodes,
                  multi: _suitableMulti,
                  onPick: (code) => _pickMulti(_suitableForCodes, code, _suitableMulti),
                ),
              if (_bookingTypes.isNotEmpty)
                OptionGroup(
                  title: 'Booking type',
                  options: _bookingTypes,
                  selected: _bookingTypeCodes,
                  multi: _bookingMulti,
                  onPick: (code) => _pickMulti(_bookingTypeCodes, code, _bookingMulti),
                ),
            ],
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(_error!, style: const TextStyle(color: Colors.red)),
              ),
            const SizedBox(height: 20),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: _submitting ? null : () => Navigator.pop(context),
                    child: const Text('Cancel'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: ElevatedButton(
                    onPressed: _submitting ? null : _submit,
                    child: _submitting
                        ? const SizedBox(
                            height: 18,
                            width: 18,
                            child: CircularProgressIndicator(strokeWidth: 2))
                        : const Text('Continue'),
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