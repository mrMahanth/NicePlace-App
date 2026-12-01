import 'package:flutter/material.dart';
import '../services/project_service.dart';
import '../services/property_service.dart';
import '../utils/api_error.dart';
import '../utils/wizard_exit.dart';
import '../widgets/media_manager.dart';
import 'post_project_bulk_units_screen.dart';
import 'post_project_description_screen.dart';

const _unitMediaActions = {
  'upload': 'upload_image',
  'remove': 'delete_image',
  'reorder': 'reorder_images',
  'cover': 'set_cover_image',
  'video': 'add_video',
};

class PostProjectUnitsSummaryScreen extends StatefulWidget {
  final int projectId;

  const PostProjectUnitsSummaryScreen({super.key, required this.projectId});

  @override
  State<PostProjectUnitsSummaryScreen> createState() => _PostProjectUnitsSummaryScreenState();
}

class _PostProjectUnitsSummaryScreenState extends State<PostProjectUnitsSummaryScreen> {
  List<Map<String, dynamic>> _units = [];
  int? _expandedId;
  bool _loading = true;
  bool _loadFailed = false;
  bool _mediaBusy = false;
  bool _submitting = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final units = await PropertyService.fetchUnitsForProject(widget.projectId);
      if (!mounted) return;
      setState(() {
        _units = units;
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

  List<Map<String, dynamic>> _mediaOf(Map<String, dynamic> u) =>
      (u['media'] as List<dynamic>? ?? []).whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();

  int _photoCount(Map<String, dynamic> u) => _mediaOf(u).where((m) => m['media_type'] == 'image').length;

  int get _withoutPhotos => _units.where((u) => _photoCount(u) == 0).length;

  Future<void> _submitAll() async {
    setState(() => _submitting = true);
    final result = await ProjectService.bulkSubmitForReview(widget.projectId);
    if (!mounted) return;
    setState(() => _submitting = false);
    if (result['success'] != true) {
      await ApiError.show(context, result['error'].toString());
      return;
    }
    final data = result['data'] as Map<String, dynamic>;
    final submitted = (data['submitted_ids'] as List<dynamic>? ?? []).length;
    final already = data['already_submitted_count'] ?? 0;
    final skipped = (data['skipped'] as List<dynamic>? ?? []);

    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Submission result'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (submitted > 0)
                Text('✅ $submitted unit(s) submitted for review now.', style: const TextStyle(color: Colors.green)),
              if (already > 0) Text('ℹ️ $already unit(s) were already submitted earlier.'),
              if (submitted == 0 && already == 0 && skipped.isEmpty) const Text('Nothing to submit.'),
              if (skipped.isNotEmpty) ...[
                const SizedBox(height: 10),
                Text('${skipped.length} unit(s) were NOT submitted:',
                    style: const TextStyle(color: Colors.red, fontWeight: FontWeight.bold)),
                for (final s in skipped)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      '• ${(s['title'] ?? 'Unit #${s['id']}')}: missing ${(s['missing'] as List<dynamic>? ?? []).join(', ')}',
                      style: const TextStyle(color: Colors.red),
                    ),
                  ),
              ],
            ],
          ),
        ),
        actions: [ElevatedButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('OK'))],
      ),
    );
    await _load();
  }

  Future<void> _continue() async {
    if (_withoutPhotos > 0) {
      final goOn = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('To finish this project listing'),
          content: Text(
            '$_withoutPhotos unit(s) still have no photos.\n\n'
            '1. Add at least one photo to each unit.\n'
            '2. Units with a photo can be sent for approval.\n\n'
            'Everything is already saved. You can add photos later as well.',
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Add Photos')),
            ElevatedButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('Continue to Description'),
            ),
          ],
        ),
      );
      if (goOn != true || !mounted) return;
    }
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => PostProjectDescriptionScreen(projectId: widget.projectId)),
    );
  }

  Future<void> _onExitPressed() async {
    if (_mediaBusy || _submitting) return;
    final choice = await WizardExit.askLeaveProject(context);
    if (choice != null && mounted) WizardExit.toMyProjects(context);
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return Scaffold(appBar: AppBar(title: const Text('Units Summary')), body: const Center(child: CircularProgressIndicator()));
    }
    if (_loadFailed) {
      return Scaffold(
        appBar: AppBar(title: const Text('Units Summary')),
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('Could not load units. Please check your internet.'),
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

    final busy = _mediaBusy || _submitting;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop && !busy) Navigator.pop(context);
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text('Units (${_units.length})'),
          actions: [
            IconButton(icon: const Icon(Icons.close), tooltip: 'Save & exit', onPressed: busy ? null : _onExitPressed),
          ],
        ),
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            const Text(
              'These units are saved as drafts, nothing is lost. Add photos to each unit now, or come back later from '
              '"My Projects". Before going live, every unit needs admin approval: "Submit All for Review" sends your '
              'ready units (title, price, location and at least one photo) to the admin. Units without a photo are skipped.',
              style: TextStyle(fontSize: 12, color: Colors.black54),
            ),
            const SizedBox(height: 12),
            if (_units.isEmpty) const Padding(padding: EdgeInsets.all(12), child: Text('No units created yet.')),
            for (final unit in _units)
              Container(
                key: ValueKey(unit['id']),
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  border: Border.all(color: _photoCount(unit) == 0 ? Colors.orange : Colors.grey.shade300),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text('${unit['title'] ?? ''}${_photoCount(unit) == 0 ? ' *' : ''}',
                              style: const TextStyle(fontWeight: FontWeight.bold)),
                        ),
                        TextButton(
                          onPressed: busy ? null : () => setState(() => _expandedId = _expandedId == unit['id'] ? null : unit['id'] as int),
                          child: Text(_expandedId == unit['id']
                              ? 'Close'
                              : (_photoCount(unit) > 0 ? 'Manage Photos' : 'Add Photos')),
                        ),
                      ],
                    ),
                    Text(
                      'Status: ${(unit['status'] ?? '').toString().replaceAll('_', ' ')} • ${_photoCount(unit)} photo(s)',
                      style: const TextStyle(fontSize: 12, color: Colors.black54),
                    ),
                    if (_photoCount(unit) == 0)
                      const Text('* Photos are missing. You can upload them later as well.',
                          style: TextStyle(fontSize: 12, color: Colors.orange)),
                    if (_expandedId == unit['id'])
                      Padding(
                        padding: const EdgeInsets.only(top: 10),
                        child: MediaManager(
                          basePath: '/properties/${unit['id']}',
                          actions: _unitMediaActions,
                          media: _mediaOf(unit),
                          onRefresh: _load,
                          onError: (m) => ApiError.show(context, m),
                          onBusyChange: (b) {
                            if (mounted) setState(() => _mediaBusy = b);
                          },
                        ),
                      ),
                  ],
                ),
              ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: busy
                  ? null
                  : () => Navigator.push(
                        context,
                        MaterialPageRoute(builder: (_) => PostProjectBulkUnitsScreen(projectId: widget.projectId)),
                      ).then((_) => _load()),
              icon: const Icon(Icons.add),
              label: const Text('Add More Units'),
            ),
            const SizedBox(height: 8),
            ElevatedButton(
              onPressed: (busy || _units.isEmpty) ? null : _submitAll,
              style: ElevatedButton.styleFrom(padding: const EdgeInsets.all(14)),
              child: _submitting
                  ? const SizedBox(height: 20, width: 20, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Text('Submit All for Review'),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(child: OutlinedButton(onPressed: busy ? null : () => Navigator.pop(context), child: const Text('Back'))),
                const SizedBox(width: 12),
                Expanded(
                  flex: 2,
                  child: ElevatedButton(
                    onPressed: busy ? null : _continue,
                    style: ElevatedButton.styleFrom(padding: const EdgeInsets.all(14)),
                    child: const Text('Continue'),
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