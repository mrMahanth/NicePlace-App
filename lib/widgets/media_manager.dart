import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:url_launcher/url_launcher.dart';
import '../services/media_api_service.dart';
import '../utils/api_error.dart';

/// Website ke MediaManager jaisa: photos (cover, order, delete) aur YouTube videos.
/// Property, project aur room, teeno ke liye. Photos upload se pehle chhoti (compress) ho jaati hain.
class MediaManager extends StatefulWidget {
  final String basePath; // jaise '/properties/12'
  final Map<String, String> actions; // upload, remove, reorder, cover, video
  final List<Map<String, dynamic>> media;
  final Map<String, dynamic> extraFields;
  final Future<void> Function() onRefresh;
  final ValueChanged<String> onError;
  final ValueChanged<bool>? onBusyChange;
  final bool allowVideo;

  const MediaManager({
    super.key,
    required this.basePath,
    required this.actions,
    required this.media,
    required this.onRefresh,
    required this.onError,
    this.extraFields = const {},
    this.onBusyChange,
    this.allowVideo = false,
  });

  @override
  State<MediaManager> createState() => _MediaManagerState();
}

class _MediaManagerState extends State<MediaManager> {
  final ImagePicker _picker = ImagePicker();
  final TextEditingController _videoController = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    _videoController.dispose();
    super.dispose();
  }

  List<Map<String, dynamic>> get _images {
    final list = widget.media.where((m) => m['media_type'] == 'image').toList();
    list.sort((a, b) {
      final byOrder = ((a['order'] ?? 0) as num).compareTo((b['order'] ?? 0) as num);
      return byOrder != 0 ? byOrder : ((a['id'] ?? 0) as num).compareTo((b['id'] ?? 0) as num);
    });
    return list;
  }

  List<Map<String, dynamic>> get _videos =>
      widget.media.where((m) => m['media_type'] == 'video').toList();

  void _setBusy(bool value) {
    if (!mounted) return;
    setState(() => _busy = value);
    widget.onBusyChange?.call(value);
  }

  void _check(Map<String, dynamic> result) {
    if (result['success'] != true) {
      throw Exception(ApiError.fromBody(result['error']));
    }
  }

  Future<void> _run(Future<void> Function() work) async {
    _setBusy(true);
    try {
      await work();
      await widget.onRefresh();
    } catch (e) {
      widget.onError(e.toString().replaceFirst('Exception: ', ''));
    } finally {
      _setBusy(false);
    }
  }

  Future<void> _addPhotos() async {
    final picked = await _picker.pickMultiImage(imageQuality: 80, maxWidth: 1600);
    if (picked.isEmpty) return;
    await _run(() async {
      for (final f in picked) {
        _check(await MediaApiService.upload(
          basePath: widget.basePath,
          action: widget.actions['upload']!,
          filePath: f.path,
          extraFields: widget.extraFields,
        ));
      }
    });
  }

  Future<void> _remove(int id, bool isVideo) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        content: Text('Delete this ${isVideo ? 'video' : 'photo'}?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Cancel')),
          ElevatedButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('Delete')),
        ],
      ),
    );
    if (ok != true) return;
    await _run(() async {
      _check(await MediaApiService.postJson(
        basePath: widget.basePath,
        action: widget.actions['remove']!,
        body: {'media_id': id},
      ));
    });
  }

  Future<void> _move(int id, int direction) async {
    final ids = _images.map((m) => m['id'] as int).toList();
    final index = ids.indexOf(id);
    final target = index + direction;
    if (index < 0 || target < 0 || target >= ids.length) return;
    final swap = ids[index];
    ids[index] = ids[target];
    ids[target] = swap;
    await _run(() async {
      _check(await MediaApiService.postJson(
        basePath: widget.basePath,
        action: widget.actions['reorder']!,
        body: {'media_ids': ids},
      ));
    });
  }

  Future<void> _makeCover(int id) async {
    await _run(() async {
      _check(await MediaApiService.postJson(
        basePath: widget.basePath,
        action: widget.actions['cover']!,
        body: {'media_id': id},
      ));
    });
  }

  Future<void> _addVideo() async {
    final url = _videoController.text.trim();
    if (url.isEmpty) return;
    await _run(() async {
      _check(await MediaApiService.postJson(
        basePath: widget.basePath,
        action: widget.actions['video']!,
        body: {'video_url': url, ...widget.extraFields},
      ));
      _videoController.clear();
    });
  }

  String? _youtubeThumb(String? url) {
    if (url == null) return null;
    final m = RegExp(r'(?:youtu\.be/|v=|embed/|shorts/)([A-Za-z0-9_-]{11})').firstMatch(url);
    return m == null ? null : 'https://img.youtube.com/vi/${m.group(1)}/hqdefault.jpg';
  }

  Widget _round(Widget child, VoidCallback onTap) => GestureDetector(
        onTap: _busy ? null : onTap,
        child: Container(
          padding: const EdgeInsets.all(3),
          decoration: const BoxDecoration(color: Colors.black54, shape: BoxShape.circle),
          child: child,
        ),
      );

  Widget _imageTile(Map<String, dynamic> m, int index, int total) {
    final id = m['id'] as int;
    final isCover = m['is_cover'] == true;
    return SizedBox(
      width: 104,
      child: Column(
        children: [
          Stack(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: CachedNetworkImage(
                  imageUrl: (m['file'] ?? '').toString(),
                  width: 104,
                  height: 104,
                  fit: BoxFit.cover,
                  errorWidget: (_, __, ___) => Container(
                    width: 104,
                    height: 104,
                    color: Colors.grey.shade300,
                    child: const Icon(Icons.broken_image),
                  ),
                ),
              ),
              if (isCover)
                Positioned(
                  top: 4,
                  left: 4,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                    color: Colors.green.shade700,
                    child: const Text('Cover', style: TextStyle(color: Colors.white, fontSize: 10)),
                  ),
                ),
              Positioned(
                top: 4,
                right: 4,
                child: _round(const Icon(Icons.close, color: Colors.white, size: 14), () => _remove(id, false)),
              ),
            ],
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              IconButton(
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.chevron_left),
                onPressed: _busy || index == 0 ? null : () => _move(id, -1),
              ),
              IconButton(
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.chevron_right),
                onPressed: _busy || index == total - 1 ? null : () => _move(id, 1),
              ),
            ],
          ),
          if (!isCover)
            SizedBox(
              height: 28,
              child: TextButton(
                onPressed: _busy ? null : () => _makeCover(id),
                child: const Text('Make cover', style: TextStyle(fontSize: 11)),
              ),
            ),
        ],
      ),
    );
  }

  Widget _videoTile(Map<String, dynamic> m) {
    final id = m['id'] as int;
    final url = (m['video_url'] ?? '').toString();
    final thumb = _youtubeThumb(url);
    return SizedBox(
      width: 140,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Stack(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: thumb != null
                    ? Image.network(thumb, width: 140, height: 80, fit: BoxFit.cover)
                    : Container(width: 140, height: 80, color: Colors.grey.shade300),
              ),
              Positioned(
                top: 4,
                right: 4,
                child: _round(const Icon(Icons.close, color: Colors.white, size: 14), () => _remove(id, true)),
              ),
            ],
          ),
          TextButton(
            onPressed: () => launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication),
            child: const Text('Open video', style: TextStyle(fontSize: 12)),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final images = _images;
    final videos = _videos;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (images.isNotEmpty)
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              for (var i = 0; i < images.length; i++) _imageTile(images[i], i, images.length),
            ],
          ),
        if (images.isNotEmpty)
          const Padding(
            padding: EdgeInsets.only(top: 4),
            child: Text(
              'Use the arrows to reorder. The cover photo is shown first on listing cards.',
              style: TextStyle(fontSize: 11, color: Colors.black54),
            ),
          ),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          onPressed: _busy ? null : _addPhotos,
          icon: _busy
              ? const SizedBox(height: 16, width: 16, child: CircularProgressIndicator(strokeWidth: 2))
              : const Icon(Icons.add_photo_alternate_outlined),
          label: Text(_busy ? 'Working...' : 'Add photos'),
        ),
        if (widget.allowVideo) ...[
          const SizedBox(height: 12),
          const Text('Add a video (YouTube link, optional)',
              style: TextStyle(fontSize: 13, color: Colors.black54)),
          if (videos.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Wrap(spacing: 10, runSpacing: 10, children: videos.map(_videoTile).toList()),
            ),
          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _videoController,
                  decoration: const InputDecoration(
                    hintText: 'https://youtube.com/...',
                    isDense: true,
                    border: OutlineInputBorder(),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              ElevatedButton(onPressed: _busy ? null : _addVideo, child: const Text('Add')),
            ],
          ),
        ],
      ],
    );
  }
}