import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import '../services/api_service.dart';
import '../services/project_service.dart';
import '../utils/api_error.dart';
import '../utils/wizard_exit.dart';
import 'post_project_nearby_places_screen.dart';

class PostProjectDocumentsScreen extends StatefulWidget {
  final int projectId;

  const PostProjectDocumentsScreen({super.key, required this.projectId});

  @override
  State<PostProjectDocumentsScreen> createState() => _PostProjectDocumentsScreenState();
}

class _PostProjectDocumentsScreenState extends State<PostProjectDocumentsScreen> {
  List<Map<String, dynamic>> _docs = [];
  String _status = 'draft';
  bool _loading = true;
  bool _loadFailed = false;
  bool _busy = false;

  static const _suggested = ["RERA Certificate", "Floor Plan", "NOC", "Builder Approval"];

  @override
  void initState() {
    super.initState();
    _load();
  }

  String _abs(String url) =>
      url.startsWith('http') ? url : '${ApiService.baseUrl.replaceFirst(RegExp(r'/api/?$'), '')}$url';

  Future<void> _load() async {
    try {
      final p = await ProjectService.fetchProjectRaw(widget.projectId);
      if (!mounted) return;
      setState(() {
        _docs = (p['documents'] as List<dynamic>? ?? [])
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
        _status = (p['approval_status'] ?? 'draft').toString();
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

  Future<void> _upload() async {
    final labelController = TextEditingController();
    final label = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text("Document Label"),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: labelController,
              decoration: const InputDecoration(hintText: "e.g. RERA Certificate", border: OutlineInputBorder()),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 6,
              children: _suggested
                  .map((l) => ActionChip(
                        label: Text(l, style: const TextStyle(fontSize: 12)),
                        onPressed: () => labelController.text = l,
                      ))
                  .toList(),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text("Cancel")),
          ElevatedButton(
            onPressed: () => Navigator.pop(dialogContext, labelController.text.trim()),
            child: const Text("Choose File"),
          ),
        ],
      ),
    );
    labelController.dispose();
    if (label == null || !mounted) return;
    if (label.isEmpty) {
      await ApiError.show(context, "Please enter a label for the document.");
      return;
    }
    final file = await FilePicker.pickFile();
    if (file == null || file.path == null || !mounted) return;

    setState(() => _busy = true);
    final r = await ProjectService.uploadDocument(projectId: widget.projectId, label: label, filePath: file.path!);
    if (!mounted) return;
    setState(() => _busy = false);
    if (r["success"] != true) {
      await ApiError.show(context, ApiError.fromBody(r["error"]));
      return;
    }
    await _load();
  }

  Future<void> _delete(Map<String, dynamic> doc) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        content: Text("Delete \"${doc['label']}\"?"),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text("Cancel")),
          ElevatedButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text("Delete")),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _busy = true);
    final r = await ProjectService.deleteDocument(projectId: widget.projectId, documentId: doc['id'] as int);
    if (!mounted) return;
    setState(() => _busy = false);
    if (r["success"] != true) {
      await ApiError.show(context, ApiError.fromBody(r["error"]));
      return;
    }
    await _load();
  }

  Future<void> _onExitPressed() async {
    if (_busy) return;
    final choice = await WizardExit.askLeaveProject(context);
    if (choice != null && mounted) WizardExit.toMyProjects(context);
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return Scaffold(appBar: AppBar(title: const Text("Project Documents")), body: const Center(child: CircularProgressIndicator()));
    }
    if (_loadFailed) {
      return Scaffold(
        appBar: AppBar(title: const Text("Project Documents")),
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text("Could not load documents. Please check your internet."),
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

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop && !_busy) Navigator.pop(context);
      },
      child: Scaffold(
        appBar: AppBar(
          title: const Text("Project Documents"),
          actions: [
            IconButton(icon: const Icon(Icons.close), tooltip: "Save & exit", onPressed: _busy ? null : _onExitPressed),
          ],
        ),
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            const Text(
              "Upload shared documents like RERA Certificate, Floor Plan or NOC. This step is optional. "
              "Documents are visible to buyers on the project page.",
              style: TextStyle(fontSize: 12, color: Colors.black54),
            ),
            if (_status == 'approved')
              const Padding(
                padding: EdgeInsets.only(top: 8),
                child: Text(
                  "This project is live. Adding or removing a document sends it back for admin approval.",
                  style: TextStyle(fontSize: 12, color: Color(0xFF8A6D00)),
                ),
              ),
            const SizedBox(height: 12),
            for (final doc in _docs)
              Card(
                child: ListTile(
                  leading: const Icon(Icons.description_outlined),
                  title: Text((doc['label'] ?? '').toString()),
                  onTap: () => launchUrl(Uri.parse(_abs((doc['file'] ?? '').toString())),
                      mode: LaunchMode.externalApplication),
                  trailing: IconButton(
                    icon: const Icon(Icons.delete_outline, color: Colors.red),
                    onPressed: _busy ? null : () => _delete(doc),
                  ),
                ),
              ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: _busy ? null : _upload,
              icon: _busy
                  ? const SizedBox(height: 16, width: 16, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.upload_file),
              label: Text(_busy ? "Working..." : "Upload Document"),
            ),
            const SizedBox(height: 24),
            Row(
              children: [
                Expanded(child: OutlinedButton(onPressed: _busy ? null : () => Navigator.pop(context), child: const Text("Back"))),
                const SizedBox(width: 12),
                Expanded(
                  flex: 2,
                  child: ElevatedButton(
                    onPressed: _busy
                        ? null
                        : () => Navigator.push(
                              context,
                              MaterialPageRoute(builder: (_) => PostProjectNearbyPlacesScreen(projectId: widget.projectId)),
                            ),
                    style: ElevatedButton.styleFrom(padding: const EdgeInsets.all(14)),
                    child: const Text("Save & Continue"),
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