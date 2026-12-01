import 'package:flutter/material.dart';
import '../services/project_service.dart';
import '../utils/api_error.dart';
import '../utils/wizard_exit.dart';
import '../widgets/media_manager.dart';
import 'post_project_units_summary_screen.dart';

const _projectMediaActions = {
  'upload': 'upload_project_image',
  'remove': 'delete_project_image',
  'reorder': 'reorder_project_images',
  'cover': 'set_project_cover_image',
  'video': 'add_project_video',
};

class PostProjectMediaScreen extends StatefulWidget {
  final int projectId;

  const PostProjectMediaScreen({super.key, required this.projectId});

  @override
  State<PostProjectMediaScreen> createState() => _PostProjectMediaScreenState();
}

class _PostProjectMediaScreenState extends State<PostProjectMediaScreen> {
  List<Map<String, dynamic>> _media = [];
  String _status = 'draft';
  bool _loading = true;
  bool _loadFailed = false;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    try {
      final p = await ProjectService.fetchProjectRaw(widget.projectId);
      if (!mounted) return;
      setState(() {
        _media = (p['media'] as List<dynamic>? ?? []).whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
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

  Future<void> _onExitPressed() async {
    if (_busy) return;
    final choice = await WizardExit.askLeaveProject(context);
    if (choice != null && mounted) WizardExit.toMyProjects(context);
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return Scaffold(appBar: AppBar(title: const Text('Project Photos & Videos')), body: const Center(child: CircularProgressIndicator()));
    }
    if (_loadFailed) {
      return Scaffold(
        appBar: AppBar(title: const Text('Project Photos & Videos')),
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
                  _refresh();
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
        if (!didPop && !_busy) Navigator.pop(context);
      },
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Project Photos & Videos'),
          actions: [
            IconButton(icon: const Icon(Icons.close), tooltip: 'Save & exit', onPressed: _busy ? null : _onExitPressed),
          ],
        ),
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            const Text(
              'Optional: general photos and videos of the whole project (separate from each unit\'s own photos). '
              'You can finish this later.',
              style: TextStyle(fontSize: 13, color: Colors.black54),
            ),
            if (_status == 'approved')
              const Padding(
                padding: EdgeInsets.only(top: 8),
                child: Text(
                  'This project is live. Adding or removing a photo sends it back for admin approval.',
                  style: TextStyle(fontSize: 12, color: Color(0xFF8A6D00)),
                ),
              ),
            const SizedBox(height: 12),
            MediaManager(
              basePath: '/projects/${widget.projectId}',
              actions: _projectMediaActions,
              media: _media,
              onRefresh: _refresh,
              onError: (m) => ApiError.show(context, m),
              onBusyChange: (b) {
                if (mounted) setState(() => _busy = b);
              },
              allowVideo: true,
            ),
            const SizedBox(height: 24),
            Row(
              children: [
                Expanded(child: OutlinedButton(onPressed: _busy ? null : () => Navigator.pop(context), child: const Text('Back'))),
                const SizedBox(width: 12),
                Expanded(
                  flex: 2,
                  child: ElevatedButton(
                    onPressed: _busy
                        ? null
                        : () => Navigator.push(
                              context,
                              MaterialPageRoute(builder: (_) => PostProjectUnitsSummaryScreen(projectId: widget.projectId)),
                            ),
                    style: ElevatedButton.styleFrom(padding: const EdgeInsets.all(14)),
                    child: const Text('Save & Next'),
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