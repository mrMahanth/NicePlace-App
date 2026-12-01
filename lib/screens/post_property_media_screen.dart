import 'package:flutter/material.dart';
import '../services/property_service.dart';
import '../utils/api_error.dart';
import '../utils/listing_issues.dart';
import '../utils/wizard_exit.dart';
import '../widgets/media_manager.dart';
import 'post_property_nearby_places_screen.dart';

const _mediaActions = {
  'upload': 'upload_image',
  'remove': 'delete_image',
  'reorder': 'reorder_images',
  'cover': 'set_cover_image',
  'video': 'add_video',
};

class PostPropertyMediaScreen extends StatefulWidget {
  final int propertyId;

  const PostPropertyMediaScreen({super.key, required this.propertyId});

  @override
  State<PostPropertyMediaScreen> createState() => _PostPropertyMediaScreenState();
}

class _PostPropertyMediaScreenState extends State<PostPropertyMediaScreen> {
  List<Map<String, dynamic>> _media = [];
  String _status = 'draft';
  bool _loading = true;
  bool _loadFailed = false;
  bool _busy = false;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    try {
      final p = await PropertyService.fetchPropertyRaw(widget.propertyId);
      if (!mounted) return;
      setState(() {
        _media = (p['media'] as List<dynamic>? ?? [])
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
        _status = (p['status'] ?? 'draft').toString();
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

  bool get _hasPhoto => _media.any((m) => m['media_type'] == 'image');

  Future<void> _goNext() async {
    if (!_hasPhoto) {
      final go = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          content: const Text(
            'At least one photo is required before you submit this listing for review. '
            'You can add it any time before submitting. Continue without a photo?',
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Add photo')),
            ElevatedButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('Continue')),
          ],
        ),
      );
      if (go != true || !mounted) return;
    } else {
      ListingIssues.clearWhere(ListingIssues.isMedia);
    }
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => PostPropertyNearbyPlacesScreen(propertyId: widget.propertyId)),
    );
  }

  Future<void> _onExitPressed() async {
    if (_saving || _busy) return;
    final choice = await WizardExit.askLeave(context, canDelete: _status == 'draft');
    if (choice == null || !mounted) return;
    if (choice == 'delete') {
      setState(() => _saving = true);
      final result = await PropertyService.deleteProperty(widget.propertyId);
      if (!mounted) return;
      setState(() => _saving = false);
      if (result['success'] != true) {
        await ApiError.show(context, ApiError.fromBody(result['error']));
        return;
      }
    }
    if (!mounted) return;
    WizardExit.toMyProperties(context);
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return Scaffold(
        appBar: AppBar(title: const Text('Property Photos')),
        body: const Center(child: CircularProgressIndicator()),
      );
    }
    if (_loadFailed) {
      return Scaffold(
        appBar: AppBar(title: const Text('Property Photos')),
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
                  _refresh();
                },
                child: const Text('Try Again'),
              ),
            ],
          ),
        ),
      );
    }

    final flagged = ListingIssues.has('media') && !_hasPhoto;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop && !_busy) Navigator.pop(context);
      },
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Property Photos'),
          actions: [
            IconButton(
              icon: const Icon(Icons.close),
              tooltip: 'Save & exit',
              onPressed: (_saving || _busy) ? null : _onExitPressed,
            ),
          ],
        ),
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            IssueBanner(match: ListingIssues.isMedia),
            const Text(
              'Photos of the whole property (outside, entrance, common areas). '
              'Hotels and hostels: room photos are added in the Pricing step.',
              style: TextStyle(fontSize: 13, color: Colors.black54),
            ),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                border: Border.all(color: flagged ? Colors.red : Colors.transparent, width: 1.5),
                borderRadius: BorderRadius.circular(8),
              ),
              child: MediaManager(
                basePath: '/properties/${widget.propertyId}',
                actions: _mediaActions,
                media: _media,
                onRefresh: _refresh,
                onError: (m) => ApiError.show(context, m),
                onBusyChange: (b) {
                  if (mounted) setState(() => _busy = b);
                },
                allowVideo: true,
              ),
            ),
            const SizedBox(height: 24),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: _busy ? null : () => Navigator.pop(context),
                    child: const Text('Back'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  flex: 2,
                  child: ElevatedButton(
                    onPressed: _busy ? null : _goNext,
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