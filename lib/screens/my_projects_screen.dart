import 'package:flutter/material.dart';
import '../services/project_service.dart';
import '../utils/api_error.dart';
import '../utils/auto_refresh.dart';
import '../utils/number_utils.dart';
import 'post_project_details_screen.dart';
import 'project_units_detail_screen.dart';

class MyProjectsScreen extends StatefulWidget {
  const MyProjectsScreen({super.key});

  @override
  State<MyProjectsScreen> createState() => _MyProjectsScreenState();
}

class _MyProjectsScreenState extends State<MyProjectsScreen> {
  List<Map<String, dynamic>> _projects = [];
  bool _loading = true;
  String? _loadError;
  String _filter = 'all';
  late final AutoRefresher _auto;

  static const _filters = [
    ['all', 'All'],
    ['draft', 'Draft'],
    ['under_review', 'Under Review'],
    ['approved', 'Approved'],
    ['rejected', 'Rejected'],
  ];

  static const _suffix = {
    'per_day': '/day',
    'per_month': '/month',
    'per_year': '/year',
    'per_sqft': '/sq.ft.',
  };

  @override
  void initState() {
    super.initState();
    _auto = AutoRefresher(onRefresh: _silentLoad, seconds: 15);
    _load();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _auto.start(context);
  }

  @override
  void dispose() {
    _auto.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _loadError = null;
    });
    try {
      final p = await ProjectService.fetchMyProjects();
      if (!mounted) return;
      setState(() {
        _projects = p;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loadError = 'Could not load your projects. Please check your internet connection.';
        _loading = false;
      });
    }
  }

  // Approve / reject website par ho to yahan khud badle
  Future<void> _silentLoad() async {
    final p = await ProjectService.fetchMyProjects();
    if (!mounted) return;
    setState(() {
      _projects = p;
      _loadError = null;
      _loading = false;
    });
  }

  List<Map<String, dynamic>> get _shown =>
      _filter == 'all' ? _projects : _projects.where((p) => p['approval_status'] == _filter).toList();

  Color _color(String s) => switch (s) {
        'under_review' => Colors.orange,
        'approved' => Colors.green,
        'rejected' => Colors.red,
        _ => Colors.grey,
      };

  String _label(String s) => switch (s) {
        'under_review' => 'Under Review',
        'approved' => 'Approved',
        'rejected' => 'Rejected',
        _ => 'Draft',
      };

  String _price(Map<String, dynamic> p) {
    final amount = NumberUtils.parseFlexibleDouble(p['starting_price']);
    if (amount == null) return 'Starting price not set';
    return 'Starting ₹${NumberUtils.formatPrice(amount)}${_suffix[p['starting_price_unit']] ?? ''}';
  }

  String? _cover(Map<String, dynamic> p) {
    final images = (p['media'] as List<dynamic>? ?? []).where((m) => m is Map && m['media_type'] == 'image').toList();
    if (images.isEmpty) return null;
    final cover = images.where((m) => m['is_cover'] == true).toList();
    return ((cover.isNotEmpty ? cover.first : images.first) as Map)['file']?.toString();
  }

  Future<void> _edit(Map<String, dynamic> project) async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => PostProjectDetailsScreen(projectId: project['id'] as int)),
    );
    if (mounted) _silentLoad();
  }

  Future<void> _delete(Map<String, dynamic> project) async {
    final name = (project['name'] ?? '').toString();
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete Project'),
        content: Text('Delete "${name.isEmpty ? 'this draft project' : name}"? This cannot be undone.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Cancel')),
          ElevatedButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('Delete')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final r = await ProjectService.deleteProject(project['id'] as int);
    if (!mounted) return;
    if (r['success'] != true) {
      await ApiError.show(context, ApiError.fromBody(r['error']));
      return;
    }
    setState(() => _projects.removeWhere((p) => p['id'] == project['id']));
  }

  Widget _card(Map<String, dynamic> p) {
    final status = (p['approval_status'] ?? 'draft').toString();
    final reason = (p['rejection_reason'] ?? '').toString();
    final name = (p['name'] ?? '').toString();
    final where = [(p['locality'] ?? '').toString(), (p['city'] ?? '').toString()].where((s) => s.isNotEmpty).join(', ');
    final cover = _cover(p);
    final incomplete = p['details_complete'] != true;

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: () => Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => ProjectUnitsDetailScreen(projectId: p['id'] as int, projectName: name)),
        ),
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: cover != null
                    ? Image.network(cover, width: 80, height: 80, fit: BoxFit.cover,
                        errorBuilder: (c, e, s) => Container(width: 80, height: 80, color: Colors.grey.shade300, child: const Icon(Icons.broken_image)))
                    : Container(width: 80, height: 80, color: Colors.grey.shade300, child: const Icon(Icons.apartment_outlined)),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(name.isEmpty ? '(Unnamed project)' : name,
                        style: const TextStyle(fontWeight: FontWeight.bold), maxLines: 1, overflow: TextOverflow.ellipsis),
                    if (where.isNotEmpty)
                      Text(where, style: const TextStyle(fontSize: 12, color: Colors.black54), maxLines: 1, overflow: TextOverflow.ellipsis),
                    const SizedBox(height: 4),
                    Text(_price(p), style: const TextStyle(fontSize: 13)),
                    const SizedBox(height: 4),
                    Wrap(
                      spacing: 6,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                          decoration: BoxDecoration(color: _color(status).withValues(alpha: 0.15), borderRadius: BorderRadius.circular(12)),
                          child: Text(_label(status),
                              style: TextStyle(fontSize: 11, color: _color(status), fontWeight: FontWeight.w600)),
                        ),
                        if (incomplete)
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                            decoration: BoxDecoration(color: Colors.orange.withValues(alpha: 0.15), borderRadius: BorderRadius.circular(12)),
                            child: const Text('Incomplete', style: TextStyle(fontSize: 11, color: Colors.orange, fontWeight: FontWeight.w600)),
                          ),
                      ],
                    ),
                    if (status == 'rejected' && reason.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Text('Rejected: $reason', style: const TextStyle(fontSize: 12, color: Colors.red)),
                      const Text('Fix it with Edit, then Save & Continue to send it again.',
                          style: TextStyle(fontSize: 11, color: Colors.black54)),
                    ],
                    if (status == 'under_review')
                      const Padding(
                        padding: EdgeInsets.only(top: 6),
                        child: Text('Waiting for admin approval.', style: TextStyle(fontSize: 12, color: Colors.black54)),
                      ),
                    Row(
                      children: [
                        TextButton(onPressed: () => _edit(p), child: Text(incomplete ? 'Continue Setup' : 'Edit')),
                        if (status == 'draft')
                          TextButton(
                            onPressed: () => _delete(p),
                            style: TextButton.styleFrom(foregroundColor: Colors.red),
                            child: const Text('Delete'),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('My Projects')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _loadError != null
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(_loadError!),
                      const SizedBox(height: 12),
                      ElevatedButton(onPressed: _load, child: const Text('Try Again')),
                    ],
                  ),
                )
              : RefreshIndicator(
                  onRefresh: _load,
                  child: Column(
                    children: [
                      SizedBox(
                        height: 44,
                        child: ListView(
                          scrollDirection: Axis.horizontal,
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                          children: [
                            for (final f in _filters)
                              Padding(
                                padding: const EdgeInsets.only(right: 8),
                                child: ChoiceChip(
                                  label: Text(f[1]),
                                  selected: _filter == f[0],
                                  onSelected: (_) => setState(() => _filter = f[0]),
                                ),
                              ),
                          ],
                        ),
                      ),
                      Expanded(
                        child: _shown.isEmpty
                            ? ListView(children: const [
                                SizedBox(height: 100),
                                Center(child: Text('No projects found.', style: TextStyle(color: Colors.black54))),
                              ])
                            : ListView(padding: const EdgeInsets.all(12), children: _shown.map(_card).toList()),
                      ),
                    ],
                  ),
                ),
    );
  }
}