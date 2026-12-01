import 'dart:convert';
import 'package:flutter/material.dart';
import '../services/api_service.dart';
import '../services/project_patch_service.dart';
import '../services/project_service.dart';
import '../utils/api_error.dart';
import '../utils/autosaver.dart';
import '../utils/wizard_exit.dart';
import '../widgets/attribute_fields.dart';
import 'post_project_documents_screen.dart';

class PostProjectAmenitiesScreen extends StatefulWidget {
  final int projectId;

  const PostProjectAmenitiesScreen({super.key, required this.projectId});

  @override
  State<PostProjectAmenitiesScreen> createState() => _PostProjectAmenitiesScreenState();
}

class _PostProjectAmenitiesScreenState extends State<PostProjectAmenitiesScreen> {
  bool _loading = true;
  bool _loadFailed = false;
  bool _saving = false;
  AttributeFormController? _form;

  late final Autosaver _autosaver = Autosaver(
    save: () => ProjectPatchService.patchOrThrow(widget.projectId, {'attributes': _form!.values()}),
  );

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _autosaver.dispose();
    _form?.dispose();
    super.dispose();
  }

  void _touch() {
    if (_loading || _saving || _form == null) return;
    _autosaver.update({'attributes': _form!.values()});
  }

  Future<void> _load() async {
    _loading = true;
    try {
      final p = await ProjectService.fetchProjectRaw(widget.projectId);
      final res = await ApiService.getWithRetry(
          Uri.parse('${ApiService.baseUrl}/attribute-definitions/?property_type=${p['property_type_pk']}'));
      if (res.statusCode != 200) throw Exception('attributes');
      // Common amenities: file wali nahi, aur sirf-unit wali nahi
      final defs = (jsonDecode(res.body) as List<dynamic>)
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .where((d) => d['attribute_type'] != 'file') // website jaisa: sab non-file attributes
          .toList();
      defs.sort((a, b) => ((a['display_order'] ?? 0) as num).compareTo((b['display_order'] ?? 0) as num));

      _form?.dispose();
      _form = AttributeFormController(defs: defs, onChanged: _touch);
      _form!.load(p['attribute_values'] as List<dynamic>? ?? []);
      _autosaver.setEnabled(true);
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

  Future<bool> _save() async {
    final values = _form?.values() ?? {};
    final r = await ProjectPatchService.patch(widget.projectId, {'attributes': values});
    if (r['success'] != true) {
      if (mounted) await ApiError.show(context, ApiError.fromBody(r['error']));
      return false;
    }
    _autosaver.markSaved({'attributes': values});
    return true;
  }

  Future<void> _goNext() async {
    FocusScope.of(context).unfocus();
    setState(() => _saving = true);
    final ok = await _save();
    if (!mounted) return;
    setState(() => _saving = false);
    if (!ok) return;
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => PostProjectDocumentsScreen(projectId: widget.projectId)),
    );
  }

  Future<void> _goBack() async {
    if (_saving) return;
    FocusScope.of(context).unfocus();
    setState(() => _saving = true);
    final ok = await _save();
    if (!mounted) return;
    setState(() => _saving = false);
    if (ok) Navigator.pop(context);
  }

  Future<void> _onExitPressed() async {
    if (_saving) return;
    final choice = await WizardExit.askLeaveProject(context);
    if (choice == null || !mounted) return;
    setState(() => _saving = true);
    final ok = await _save();
    if (!mounted) return;
    setState(() => _saving = false);
    if (ok) WizardExit.toMyProjects(context);
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return Scaffold(appBar: AppBar(title: const Text("Common Amenities")), body: const Center(child: CircularProgressIndicator()));
    }
    if (_loadFailed) {
      return Scaffold(
        appBar: AppBar(title: const Text("Common Amenities")),
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text("Could not load amenities. Please check your internet."),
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
    if (!_saving) _autosaver.update({'attributes': _form!.values()});

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop) _goBack();
      },
      child: Scaffold(
        appBar: AppBar(
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text("Common Amenities"),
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
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            const Text(
              "Select the amenities / facilities that are available for ALL units. "
              "You can add special facilities for individual units later.",
              style: TextStyle(fontSize: 12, color: Colors.black54),
            ),
            const SizedBox(height: 16),
            if (_form!.defs.isEmpty)
              const Text("No common amenities for this property type. You can continue.")
            else
              AttributeFields(form: _form!),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(child: OutlinedButton(onPressed: _saving ? null : _goBack, child: const Text("Back"))),
                const SizedBox(width: 12),
                Expanded(
                  flex: 2,
                  child: ElevatedButton(
                    onPressed: _saving ? null : _goNext,
                    style: ElevatedButton.styleFrom(padding: const EdgeInsets.all(14)),
                    child: _saving
                        ? const SizedBox(height: 20, width: 20, child: CircularProgressIndicator(strokeWidth: 2))
                        : const Text("Save & Continue"),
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