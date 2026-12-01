import 'dart:convert';
import 'package:flutter/material.dart';
import '../models/unit_row.dart';
import '../services/api_service.dart';
import '../services/catalog_service.dart';
import '../services/listing_patch_service.dart';
import '../services/project_service.dart';
import '../services/project_units_service.dart';
import '../services/property_service.dart';
import '../services/unit_row_store.dart';
import '../utils/api_error.dart';
import '../utils/wizard_exit.dart';
import '../widgets/option_group.dart';
import 'post_project_media_screen.dart';
import 'post_project_unit_edit_screen.dart';

class PostProjectBulkUnitsScreen extends StatefulWidget {
  final int projectId;

  const PostProjectBulkUnitsScreen({super.key, required this.projectId});

  @override
  State<PostProjectBulkUnitsScreen> createState() => _PostProjectBulkUnitsScreenState();
}

class _PostProjectBulkUnitsScreenState extends State<PostProjectBulkUnitsScreen> {
  String _projectName = '';
  String _purpose = 'rent';
  String _projectUnit = 'per_month';
  List<Map<String, dynamic>> _defs = [];
  Map<int, Set<String>> _disabled = {};
  Map<String, dynamic>? _type;

  List<UnitRow> _existing = [];
  List<UnitRow> _fresh = [];
  List<String> _defaultSub = [];
  List<String> _defaultSuit = [];

  bool _loading = true;
  bool _loadFailed = false;
  bool _busy = false;
  bool _checked = false; // Save dabane ke baad errors dikhane ke liye
  int? _errorIndex; // server ne "Row N" bola
  String _requestId = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  // ------------------------------------------------------------ catalog se
  Map<String, dynamic>? _sub(String key) => _type?[key] is Map ? Map<String, dynamic>.from(_type![key]) : null;

  List<Map<String, dynamic>> get _subTypes {
    final c = _sub('sub_types');
    if (c == null || c['mode'] == 'none') return [];
    return CatalogService.activeOptions(c['options']);
  }

  bool get _subMulti => _sub('sub_types')?['mode'] == 'multi';
  String get _subLabel => (_sub('sub_types')?['label'] ?? 'Type').toString();

  List<Map<String, dynamic>> get _suitable {
    final c = _sub('suitable_for');
    if (c == null || c['show'] == false) return [];
    return CatalogService.activeOptions(c['options']);
  }

  bool get _suitMulti => !(_sub('suitable_for')?['multi'] == false);

  // ------------------------------------------------------------ load
  Future<void> _load() async {
    _loading = true;
    try {
      final p = await ProjectService.fetchProjectRaw(widget.projectId);
      final catalog = await CatalogService.fetch();
      final res = await ApiService.getWithRetry(
          Uri.parse('${ApiService.baseUrl}/attribute-definitions/?property_type=${p['property_type_pk']}'));
      if (res.statusCode != 200) throw Exception('attributes');
      final units = await PropertyService.fetchUnitsForProject(widget.projectId);

      final purpose = (p['listing_type'] ?? 'rent').toString() == 'sale' ? 'sale' : 'rent';
      final su = (p['starting_price_unit'] ?? '').toString();

      Map<String, dynamic>? type;
      for (final t in (catalog['property_types'] as List<dynamic>? ?? [])) {
        if (t is Map && t['id'] == p['property_type_pk']) type = Map<String, dynamic>.from(t);
      }

      final defs = (jsonDecode(res.body) as List<dynamic>)
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .where((d) =>
              d['attribute_type'] != 'file' &&
              d['scope'] != 'project' &&
              (d['applicable_to'] == 'all' || d['applicable_to'] == purpose))
          .toList();
      defs.sort((a, b) => ((a['display_order'] ?? 0) as num).compareTo((b['display_order'] ?? 0) as num));

      // Project ke common amenities: unit mein wo options band (disabled) dikhte hain
      final byId = {for (final d in defs) d['id'] as int: d};
      final disabled = <int, Set<String>>{};
      for (final av in (p['attribute_values'] as List<dynamic>? ?? [])) {
        if (av is! Map) continue;
        final id = av['attribute_definition'];
        final d = byId[id];
        final value = (av['value'] ?? '').toString();
        if (d == null || value.isEmpty) continue;
        final t = d['attribute_type'];
        if (t == 'checkbox') {
          disabled[id] = value.split(',').map((e) => e.trim()).where((e) => e.isNotEmpty).toSet();
        } else if (t == 'radio' || t == 'dropdown') {
          disabled[id] = {value};
        }
      }

      final saved = await UnitRowStore.load(widget.projectId);
      for (final r in saved) {
        r.purpose = purpose; // project ka purpose hi sahi
      }

      _projectName = (p['name'] ?? '').toString();
      _purpose = purpose;
      _projectUnit = ['per_day', 'per_month', 'per_year'].contains(su) ? su : 'per_month';
      _type = type;
      _defs = defs;
      _disabled = disabled;
      _existing = units.map(UnitRow.fromProperty).toList();
      _fresh = saved;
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

  void _freshChanged() {
    _requestId = '';
    _errorIndex = null;
    UnitRowStore.save(widget.projectId, _fresh);
  }

  String get _defaultPriceUnit => _purpose == 'rent' ? _projectUnit : 'per_sqft';

  List<String> _next(List<String> cur, String code, bool multi) =>
      multi ? (cur.contains(code) ? cur.where((c) => c != code).toList() : [...cur, code]) : [code];

  void _pickDefault(bool isSub, String code) {
    setState(() {
      if (isSub) {
        _defaultSub = _next(_defaultSub, code, _subMulti);
        for (final r in _fresh) {
          r.subTypeCodes = [..._defaultSub];
        }
      } else {
        _defaultSuit = _next(_defaultSuit, code, _suitMulti);
        for (final r in _fresh) {
          r.suitableForCodes = [..._defaultSuit];
        }
      }
      _freshChanged();
    });
  }

  // ------------------------------------------------------------ editor
  Future<UnitRow?> _openEditor(UnitRow row) {
    return Navigator.push<UnitRow>(
      context,
      MaterialPageRoute(
        builder: (_) => PostProjectUnitEditScreen(
          row: row,
          projectName: _projectName,
          defs: _defs,
          disabled: _disabled,
          subTypes: _subTypes,
          subLabel: _subLabel,
          subMulti: _subMulti,
          suitable: _suitable,
          suitMulti: _suitMulti,
        ),
      ),
    );
  }

  Future<void> _addNew([UnitRow? template]) async {
    final row = template ??
        UnitRow(
          purpose: _purpose,
          priceUnit: _defaultPriceUnit,
          subTypeCodes: [..._defaultSub],
          suitableForCodes: [..._defaultSuit],
        );
    if (template != null) {
      if (row.subTypeCodes.isEmpty) row.subTypeCodes = [..._defaultSub];
      if (row.suitableForCodes.isEmpty) row.suitableForCodes = [..._defaultSuit];
    }
    final result = await _openEditor(row);
    if (result == null || !mounted) return;
    setState(() {
      _fresh.add(result);
      _freshChanged();
    });
  }

  Future<void> _editFresh(int index) async {
    final result = await _openEditor(_fresh[index]);
    if (!mounted) return;
    setState(() {
      if (result != null) _fresh[index] = result;
      _freshChanged();
    });
  }

  Future<void> _editExisting(int index) async {
    final row = _existing[index];
    if (row.status == 'under_review') {
      await ApiError.show(
        context,
        'This unit is under review, so it cannot be edited right now. You can change it after the admin decides, '
        'or take it back from review in My Properties.',
      );
      return;
    }
    final result = await _openEditor(row);
    if (result != null && mounted) setState(() => _existing[index] = result);
  }

  void _deleteFresh(int index) {
    setState(() {
      _fresh.removeAt(index);
      _freshChanged();
    });
  }

  Future<void> _deleteExisting(int index) async {
    final row = _existing[index];
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        content: Text('Delete "${row.title}"? This unit will be removed from your project.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Cancel')),
          ElevatedButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('Delete')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _busy = true);
    final result = await PropertyService.deleteProperty(row.existingId!);
    if (!mounted) return;
    setState(() => _busy = false);
    if (result['success'] != true) {
      await ApiError.show(context, ApiError.fromBody(result['error']));
      return;
    }
    setState(() => _existing.removeAt(index));
  }

  // ------------------------------------------------------------ save
  Future<void> _saveAndNext() async {
    setState(() => _checked = true);

    for (var i = 0; i < _existing.length; i++) {
      final problem = _existing[i].problem();
      if (problem != null) {
        await ApiError.show(context, '${_existing[i].title.isEmpty ? 'A unit' : _existing[i].title}: $problem');
        if (mounted) await _editExisting(i);
        return;
      }
    }
    final seen = <String>{};
    for (var i = 0; i < _fresh.length; i++) {
      final problem = _fresh[i].problem();
      if (problem != null) {
        await ApiError.show(context, 'New unit ${i + 1}: $problem');
        if (mounted) await _editFresh(i);
        return;
      }
      if (!seen.add(_fresh[i].unitNumber.trim().toLowerCase())) {
        setState(() => _errorIndex = i);
        await ApiError.show(context, 'Unit number "${_fresh[i].unitNumber.trim()}" is used twice in your new units.');
        return;
      }
    }

    setState(() => _busy = true);

    for (final r in _existing.where((r) => r.dirty)) {
      final res = await ListingPatchService.patch(r.existingId!, {
        'title': r.title.trim(),
        ...r.pricingJson(withPurpose: false),
        'attributes': r.attributes,
      });
      if (!mounted) return;
      if (res['success'] != true) {
        setState(() => _busy = false);
        await ApiError.show(context, '${r.title}: ${ApiError.fromBody(res['error'])}');
        return;
      }
      r.dirty = false;
    }

    if (_fresh.isNotEmpty) {
      _requestId = _requestId.isEmpty ? 'u${DateTime.now().microsecondsSinceEpoch}' : _requestId;
      final res = await ProjectUnitsService.bulkCreate(
        widget.projectId,
        _fresh.map((r) => r.toBulkJson()).toList(),
        _requestId,
      );
      if (!mounted) return;
      if (res['success'] != true) {
        final message = ApiError.fromBody(res['error']);
        final m = RegExp(r'Row (\d+):').firstMatch(message);
        setState(() {
          _busy = false;
          _errorIndex = m == null ? null : int.parse(m.group(1)!) - 1;
        });
        await ApiError.show(context, message);
        return;
      }
      _requestId = '';
      _fresh = [];
      await UnitRowStore.clear(widget.projectId);
    }

    await _load(); // server ki taaza list
    if (!mounted) return;
    setState(() => _busy = false);
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => PostProjectMediaScreen(projectId: widget.projectId)),
    );
  }

  Future<void> _onExitPressed() async {
    if (_busy) return;
    final choice = await WizardExit.askLeaveProject(context);
    if (choice != null && mounted) WizardExit.toMyProjects(context);
  }

  // ------------------------------------------------------------ UI
  Widget _statusChip(String status) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        decoration: BoxDecoration(color: Colors.blue.shade50, borderRadius: BorderRadius.circular(12)),
        child: Text(
          status.isEmpty ? '' : status[0].toUpperCase() + status.substring(1).replaceAll('_', ' '),
          style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600),
        ),
      );

  Widget _card(UnitRow r, {required String name, required bool error, required VoidCallback onEdit, required VoidCallback onCopy, required VoidCallback onDelete}) {
    final problem = _checked ? r.problem() : null;
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        border: Border.all(color: (error || problem != null) ? Colors.red : Colors.grey.shade300, width: (error || problem != null) ? 1.5 : 1),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: Text(name, style: const TextStyle(fontWeight: FontWeight.bold))),
              _statusChip(r.isExisting ? r.status : 'new'),
            ],
          ),
          const SizedBox(height: 4),
          Text(r.priceLabel, style: const TextStyle(fontSize: 13)),
          if (problem != null) Text(problem, style: const TextStyle(color: Colors.red, fontSize: 12)),
          Row(
            children: [
              TextButton(onPressed: _busy ? null : onEdit, child: const Text('Edit')),
              TextButton(onPressed: _busy ? null : onCopy, child: const Text('Duplicate')),
              TextButton(
                onPressed: _busy ? null : onDelete,
                style: TextButton.styleFrom(foregroundColor: Colors.red),
                child: const Text('Delete'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return Scaffold(appBar: AppBar(title: const Text('Units')), body: const Center(child: CircularProgressIndicator()));
    }
    if (_loadFailed) {
      return Scaffold(
        appBar: AppBar(title: const Text('Units')),
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('Could not load this project. Please check your internet.'),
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

    return Scaffold(
      appBar: AppBar(
        title: Text('Units${_projectName.isEmpty ? '' : ' - $_projectName'}'),
        actions: [
          IconButton(icon: const Icon(Icons.close), tooltip: 'Save & exit', onPressed: _busy ? null : _onExitPressed),
        ],
      ),
      body: Stack(
        children: [
          ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Text.rich(TextSpan(text: 'Listing for: ', children: [
                TextSpan(text: _purpose == 'rent' ? 'Rent' : 'Sale', style: const TextStyle(fontWeight: FontWeight.bold)),
              ])),
              const SizedBox(height: 4),
              const Text(
                'Add all the units of this project. New units are saved as drafts when you tap Save & Next. '
                'Units you add here stay on this phone until then.',
                style: TextStyle(fontSize: 12, color: Colors.black54),
              ),
              if (_subTypes.isNotEmpty || _suitable.isNotEmpty)
                Container(
                  margin: const EdgeInsets.only(top: 12),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(border: Border.all(color: Colors.grey.shade300), borderRadius: BorderRadius.circular(8)),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('Default for all new units', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                      const Text(
                        'These are copied to every new unit below. You can still change any unit separately.',
                        style: TextStyle(fontSize: 12, color: Colors.black54),
                      ),
                      if (_subTypes.isNotEmpty)
                        OptionGroup(
                          title: _subLabel,
                          options: _subTypes,
                          selected: _defaultSub,
                          multi: _subMulti,
                          onPick: (c) => _pickDefault(true, c),
                        ),
                      if (_suitable.isNotEmpty)
                        OptionGroup(
                          title: 'Suitable for',
                          options: _suitable,
                          selected: _defaultSuit,
                          multi: _suitMulti,
                          onPick: (c) => _pickDefault(false, c),
                        ),
                    ],
                  ),
                ),
              if (_existing.isNotEmpty) ...[
                const SizedBox(height: 20),
                Text('Existing units (${_existing.length})', style: const TextStyle(fontWeight: FontWeight.bold)),
                const SizedBox(height: 8),
                for (var i = 0; i < _existing.length; i++)
                  _card(
                    _existing[i],
                    name: _existing[i].title,
                    error: false,
                    onEdit: () => _editExisting(i),
                    onCopy: () => _addNew(_existing[i].duplicate()),
                    onDelete: () => _deleteExisting(i),
                  ),
              ],
              const SizedBox(height: 20),
              Text('New units (${_fresh.length})', style: const TextStyle(fontWeight: FontWeight.bold)),
              const SizedBox(height: 8),
              if (_fresh.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 8),
                  child: Text('No new units added yet.', style: TextStyle(color: Colors.black54)),
                ),
              for (var i = 0; i < _fresh.length; i++)
                _card(
                  _fresh[i],
                  name: _fresh[i].unitNumber.trim().isEmpty ? '(Unnamed unit)' : 'Unit ${_fresh[i].unitNumber.trim()}',
                  error: _errorIndex == i,
                  onEdit: () => _editFresh(i),
                  onCopy: () => _addNew(_fresh[i].duplicate()),
                  onDelete: () => _deleteFresh(i),
                ),
              OutlinedButton.icon(
                onPressed: _busy ? null : () => _addNew(),
                icon: const Icon(Icons.add),
                label: const Text('Add Unit'),
              ),
              const SizedBox(height: 24),
              Row(
                children: [
                  Expanded(child: OutlinedButton(onPressed: _busy ? null : () => Navigator.pop(context), child: const Text('Back'))),
                  const SizedBox(width: 12),
                  Expanded(
                    flex: 2,
                    child: ElevatedButton(
                      onPressed: _busy ? null : _saveAndNext,
                      style: ElevatedButton.styleFrom(padding: const EdgeInsets.all(14)),
                      child: const Text('Save & Next'),
                    ),
                  ),
                ],
              ),
            ],
          ),
          if (_busy) Container(color: Colors.black12, child: const Center(child: CircularProgressIndicator())),
        ],
      ),
    );
  }
}