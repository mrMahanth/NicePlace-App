import 'dart:convert';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import '../services/api_service.dart';
import '../services/listing_patch_service.dart';
import '../services/property_service.dart';
import '../utils/api_error.dart';
import '../utils/autosaver.dart';
import '../utils/wizard_exit.dart';
import '../utils/listing_issues.dart';
import 'post_property_media_screen.dart';

class PostPropertyAttributesScreen extends StatefulWidget {
  final int propertyId;

  const PostPropertyAttributesScreen({super.key, required this.propertyId});

  @override
  State<PostPropertyAttributesScreen> createState() => _PostPropertyAttributesScreenState();
}

class _PostPropertyAttributesScreenState extends State<PostPropertyAttributesScreen> {
  bool _loading = true;
  bool _loadFailed = false;
  bool _saving = false;
  String _status = 'draft';
  List<Map<String, dynamic>> _defs = [];

  final Map<int, TextEditingController> _ctrl = {}; // textbox / textarea / number
  final Map<int, String> _choice = {}; // dropdown / radio
  final Map<int, Set<String>> _multi = {}; // checkbox
  final Map<int, String> _unit = {}; // number + unit dropdown
  final Map<int, String> _fileUrl = {}; // file attribute: upload ho chuki file ('' = link nahi)
  final Set<int> _uploading = {};

  late final Autosaver _autosaver = Autosaver(
    save: () => ListingPatchService.patchOrThrow(widget.propertyId, {'attributes': _values()}),
  );

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _autosaver.dispose();
    for (final c in _ctrl.values) {
      c.dispose();
    }
    super.dispose();
  }

  void _touch() {
    if (_loading || _saving) return;
    _autosaver.update({'attributes': _values()});
    if (ListingIssues.active && mounted) setState(() {});
  }

  List<String> _options(Map<String, dynamic> d) => (d['options'] ?? '')
      .toString()
      .split(',')
      .map((o) => o.trim())
      .where((o) => o.isNotEmpty)
      .toList();

  String _absolute(String url) {
    if (url.startsWith('http')) return url;
    final origin = ApiService.baseUrl.replaceFirst(RegExp(r'/api/?$'), '');
    return '$origin$url';
  }

  // ------------------------------------------------------------ load
  Future<void> _load() async {
    _loading = true;
    try {
      final p = await PropertyService.fetchPropertyRaw(widget.propertyId);
      final res = await ApiService.getWithRetry(Uri.parse(
          '${ApiService.baseUrl}/attribute-definitions/?property_type=${p['property_type_pk']}'));
      if (res.statusCode != 200) throw Exception('attribute definitions');

      final purpose = (p['purpose'] ?? p['listing_type'] ?? 'rent').toString();
      final all = (jsonDecode(res.body) as List<dynamic>)
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
      // is purpose ke attributes, aur project-level attributes nahi
      final defs = all
          .where((d) =>
              (d['applicable_to'] == 'all' || d['applicable_to'] == purpose) && d['scope'] != 'project')
          .toList();
      defs.sort((a, b) =>
          ((a['display_order'] ?? 0) as num).compareTo((b['display_order'] ?? 0) as num));

      final saved = <int, Map<String, dynamic>>{};
      for (final av in (p['attribute_values'] as List<dynamic>? ?? [])) {
        if (av is Map) saved[av['attribute_definition'] as int] = Map<String, dynamic>.from(av);
      }

      for (final d in defs) {
        final id = d['id'] as int;
        final av = saved[id];
        final raw = (av?['value'] ?? '').toString();
        final type = (d['attribute_type'] ?? 'textbox').toString();
        if (type == 'dropdown' || type == 'radio') {
          if (raw.isNotEmpty) _choice[id] = raw;
        } else if (type == 'checkbox') {
          _multi[id] = raw.split(',').map((e) => e.trim()).where((e) => e.isNotEmpty).toSet();
        } else if (type == 'file') {
          final f = (av?['file'] ?? '').toString();
          if (f.isNotEmpty) _fileUrl[id] = _absolute(f);
        } else {
          final c = _ctrl.putIfAbsent(id, () {
            final x = TextEditingController();
            x.addListener(_touch);
            return x;
          });
          c.text = raw;
          if (type == 'number' && _options(d).isNotEmpty) {
            final u = (av?['unit_value'] ?? '').toString();
            if (u.isNotEmpty) _unit[id] = u;
          }
        }
      }

      _defs = defs;
      _status = (p['status'] ?? 'draft').toString();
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

  // ------------------------------------------------------------ jo server ko bhejna hai
  Map<String, dynamic> _values() {
    final out = <String, dynamic>{};
    for (final d in _defs) {
      final id = d['id'] as int;
      final type = (d['attribute_type'] ?? 'textbox').toString();
      switch (type) {
        case 'dropdown':
        case 'radio':
          final v = _choice[id] ?? '';
          if (v.isNotEmpty) out['$id'] = v;
          break;
        case 'checkbox':
          final s = _multi[id] ?? <String>{};
          if (s.isNotEmpty) out['$id'] = s.join(',');
          break;
        case 'file':
          break; // file alag se upload hoti hai
        case 'number':
          final text = _ctrl[id]?.text.trim() ?? '';
          if (text.isEmpty) break;
          final opts = _options(d);
          out['$id'] = opts.isNotEmpty ? {'value': text, 'unit': _unit[id] ?? opts.first} : text;
          break;
        default:
          final text = _ctrl[id]?.text.trim() ?? '';
          if (text.isNotEmpty) out['$id'] = text;
      }
    }
    return out;
  }

  // ------------------------------------------------------------ buttons
  Future<void> _goNext() async {
    FocusScope.of(context).unfocus();
    setState(() => _saving = true);
    final values = _values();
    final result = await ListingPatchService.patch(widget.propertyId, {'attributes': values});
    if (!mounted) return;
    setState(() => _saving = false);
    if (result['success'] != true) {
      await ApiError.show(context, ApiError.fromBody(result['error']));
      return;
    }
    _autosaver.markSaved({'attributes': values});
    ListingIssues.clearWhere(ListingIssues.isAttribute);
    if (!mounted) return;
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => PostPropertyMediaScreen(propertyId: widget.propertyId)),
    );
  }

  Future<void> _goBack() async {
    if (_saving) return;
    FocusScope.of(context).unfocus();
    if (_status == 'draft') {
      setState(() => _saving = true);
      final values = _values();
      final result = await ListingPatchService.patch(widget.propertyId, {'attributes': values});
      if (!mounted) return;
      setState(() => _saving = false);
      if (result['success'] != true) {
        await ApiError.show(context, ApiError.fromBody(result['error']));
        return;
      }
      _autosaver.markSaved({'attributes': values});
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
    } else if (_status == 'draft') {
      result = await ListingPatchService.patch(widget.propertyId, {'attributes': _values()});
    } else {
      result = {'success': true};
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

  Future<void> _pickFile(Map<String, dynamic> d) async {
    final id = d['id'] as int;
    final file = await FilePicker.pickFile();
    if (file == null || file.path == null) return;
    setState(() => _uploading.add(id));
    final r = await PropertyService.uploadAttributeFile(
      propertyId: widget.propertyId,
      attributeDefinitionId: id,
      filePath: file.path!,
    );
    if (!mounted) return;
    setState(() => _uploading.remove(id));
    if (r['success'] == true) {
      final url = ((r['data'] as Map?)?['url'] ?? '').toString();
      setState(() => _fileUrl[id] = url.isEmpty ? '' : _absolute(url));
    } else {
      await ApiError.show(context, ApiError.fromBody(r['error']));
    }
  }

  // ------------------------------------------------------------ fields
  bool _isEmptyAttr(Map<String, dynamic> d) {
    final id = d['id'] as int;
    if (d['attribute_type'] == 'file') return !_fileUrl.containsKey(id);
    return !_values().containsKey('$id');
  }

  Widget _header(Map<String, dynamic> d) {
    final icon = (d['icon'] ?? '').toString();
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        children: [
          if (icon.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: Image.network(
                _absolute(icon),
                width: 18,
                height: 18,
                fit: BoxFit.cover,
                errorBuilder: (context, error, stack) => const SizedBox.shrink(),
              ),
            ),
          Expanded(
            child: Text(
              '${d['attribute_name'] ?? ''}${d['is_required'] == true ? ' *' : ''}',
              style: TextStyle(
                fontWeight: FontWeight.w500,
                color: ListingIssues.has('attributes.${d['code'] ?? d['id']}') && _isEmptyAttr(d)
                    ? Colors.red
                    : null,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _input(Map<String, dynamic> d) {
    final id = d['id'] as int;
    final type = (d['attribute_type'] ?? 'textbox').toString();
    final opts = _options(d);
    final hint = (d['attribute_name'] ?? '').toString();

    switch (type) {
      case 'textarea':
        return TextField(
          controller: _ctrl[id],
          maxLines: 3,
          decoration: InputDecoration(hintText: hint, border: const OutlineInputBorder()),
        );

      case 'number':
        if (opts.isNotEmpty) {
          final unit = opts.contains(_unit[id]) ? _unit[id]! : opts.first;
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                flex: 3,
                child: TextField(
                  controller: _ctrl[id],
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: InputDecoration(hintText: hint, border: const OutlineInputBorder()),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                flex: 2,
                child: SizedBox(
                  height: 56,
                  child: DropdownButtonFormField<String>(
                    key: ValueKey('u$id$unit'),
                    initialValue: unit,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      border: OutlineInputBorder(),
                      contentPadding: EdgeInsets.symmetric(horizontal: 12),
                    ),
                    items: opts
                        .map((o) => DropdownMenuItem(value: o, child: Text(o, maxLines: 1)))
                        .toList(),
                    onChanged: (v) => setState(() {
                      if (v != null) _unit[id] = v;
                    }),
                  ),
                ),
              ),
            ],
          );
        }
        final label = (d['unit_label'] ?? '').toString();
        return TextField(
          controller: _ctrl[id],
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(
            hintText: hint,
            suffixText: label.isEmpty ? null : label,
            border: const OutlineInputBorder(),
          ),
        );

      case 'dropdown':
        final current = _choice[id];
        return DropdownButtonFormField<String>(
          key: ValueKey('dd$id${current ?? ''}'),
          initialValue: opts.contains(current) ? current : null,
          isExpanded: true,
          hint: const Text('Select'),
          decoration: const InputDecoration(border: OutlineInputBorder()),
          items: opts.map((o) => DropdownMenuItem(value: o, child: Text(o))).toList(),
          onChanged: (v) => setState(() {
            if (v != null) _choice[id] = v;
          }),
        );

      case 'radio':
        return Wrap(
          spacing: 8,
          runSpacing: 4,
          children: opts
              .map((o) => ChoiceChip(
                    label: Text(o),
                    selected: _choice[id] == o,
                    onSelected: (_) => setState(() => _choice[id] = o),
                  ))
              .toList(),
        );

      case 'checkbox':
        final selected = _multi.putIfAbsent(id, () => <String>{});
        return Wrap(
          spacing: 8,
          runSpacing: 4,
          children: opts
              .map((o) => FilterChip(
                    label: Text(o),
                    selected: selected.contains(o),
                    onSelected: (on) => setState(() {
                      if (on) {
                        selected.add(o);
                      } else {
                        selected.remove(o);
                      }
                    }),
                  ))
              .toList(),
        );

      case 'file':
        final uploading = _uploading.contains(id);
        final has = _fileUrl.containsKey(id);
        final url = _fileUrl[id] ?? '';
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (has)
              Row(
                children: [
                  const Text('✓ File uploaded', style: TextStyle(color: Colors.green, fontSize: 13)),
                  if (url.isNotEmpty)
                    TextButton(
                      onPressed: () => launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication),
                      child: const Text('View'),
                    ),
                ],
              ),
            OutlinedButton.icon(
              onPressed: uploading ? null : () => _pickFile(d),
              icon: uploading
                  ? const SizedBox(height: 14, width: 14, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.attach_file),
              label: Text(has ? 'Replace file' : 'Choose file'),
            ),
          ],
        );

      default:
        return TextField(
          controller: _ctrl[id],
          decoration: InputDecoration(hintText: hint, border: const OutlineInputBorder()),
        );
    }
  }

  AppBar _appBar() => AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Property Attributes'),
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
        appBar: AppBar(title: const Text('Property Attributes')),
        body: const Center(child: CircularProgressIndicator()),
      );
    }
    if (_loadFailed) {
      return Scaffold(
        appBar: AppBar(title: const Text('Property Attributes')),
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

    if (!_saving) _autosaver.update({'attributes': _values()}); // chips / dropdown badalne par bhi autosave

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
            IssueBanner(match: ListingIssues.isAttribute),
            if (_defs.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 24),
                child: Text('No extra details to fill for this property type. You can continue.'),
              ),
            for (final d in _defs)
              Padding(
                key: ValueKey(d['id']),
                padding: const EdgeInsets.only(bottom: 18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [_header(d), _input(d)],
                ),
              ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(onPressed: _saving ? null : _goBack, child: const Text('Back')),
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