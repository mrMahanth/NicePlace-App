import 'package:flutter/material.dart';
import '../services/project_patch_service.dart';
import '../services/project_service.dart';
import '../utils/api_error.dart';
import '../utils/autosaver.dart';
import '../utils/wizard_exit.dart';

class PostProjectDescriptionScreen extends StatefulWidget {
  final int projectId;

  const PostProjectDescriptionScreen({super.key, required this.projectId});

  @override
  State<PostProjectDescriptionScreen> createState() => _PostProjectDescriptionScreenState();
}

class _PostProjectDescriptionScreenState extends State<PostProjectDescriptionScreen> {
  final TextEditingController _desc = TextEditingController();
  bool _loading = true;
  bool _loadFailed = false;
  bool _saving = false;

  late final Autosaver _autosaver = Autosaver(
    save: () => ProjectPatchService.patchOrThrow(widget.projectId, {'description': _desc.text}),
  );

  @override
  void initState() {
    super.initState();
    _desc.addListener(_touch);
    _load();
  }

  @override
  void dispose() {
    _autosaver.dispose();
    _desc.dispose();
    super.dispose();
  }

  void _touch() {
    if (_loading || _saving) return;
    _autosaver.update({'description': _desc.text});
  }

  Future<void> _load() async {
    _loading = true;
    try {
      final p = await ProjectService.fetchProjectRaw(widget.projectId);
      _desc.text = (p['description'] ?? '').toString();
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
    final r = await ProjectPatchService.patch(widget.projectId, {'description': _desc.text.trim()});
    if (r['success'] != true) {
      if (mounted) await ApiError.show(context, ApiError.fromBody(r['error']));
      return false;
    }
    _autosaver.markSaved({'description': _desc.text});
    return true;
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

  Future<void> _finish() async {
    FocusScope.of(context).unfocus();
    setState(() => _saving = true);
    final ok = await _save();
    if (!mounted) return;
    setState(() => _saving = false);
    if (!ok) return;
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Project saved!'),
        content: const Text(
          'Your project is saved. Units you submitted will go live after admin approval, and the project itself is '
          'also reviewed before it becomes publicly visible.',
        ),
        actions: [ElevatedButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Done'))],
      ),
    );
    if (mounted) WizardExit.toMyProjects(context);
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
      return Scaffold(appBar: AppBar(title: const Text('Project Description')), body: const Center(child: CircularProgressIndicator()));
    }
    if (_loadFailed) {
      return Scaffold(
        appBar: AppBar(title: const Text('Project Description')),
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
              const Text('Project Description'),
              ValueListenableBuilder<String>(
                valueListenable: _autosaver.label,
                builder: (context, text, _) => text.isEmpty
                    ? const SizedBox.shrink()
                    : Text(text, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.normal)),
              ),
            ],
          ),
          actions: [
            IconButton(icon: const Icon(Icons.close), tooltip: 'Save & exit', onPressed: _saving ? null : _onExitPressed),
          ],
        ),
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            TextField(
              controller: _desc,
              maxLines: 8,
              decoration: const InputDecoration(
                hintText: "Add any extra details about the project (amenities, connectivity, possession date, etc.)",
                border: OutlineInputBorder(),
                alignLabelWithHint: true,
              ),
            ),
            const SizedBox(height: 24),
            Row(
              children: [
                Expanded(child: OutlinedButton(onPressed: _saving ? null : _goBack, child: const Text('Back'))),
                const SizedBox(width: 12),
                Expanded(
                  flex: 2,
                  child: ElevatedButton(
                    onPressed: _saving ? null : _finish,
                    style: ElevatedButton.styleFrom(padding: const EdgeInsets.all(14)),
                    child: _saving
                        ? const SizedBox(height: 20, width: 20, child: CircularProgressIndicator(strokeWidth: 2))
                        : const Text('Finish'),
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