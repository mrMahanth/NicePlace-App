import 'package:flutter/material.dart';
import '../services/api_service.dart';
import '../services/catalog_service.dart';
import '../services/listing_draft_service.dart';
import '../utils/auth_guard.dart';
import '../widgets/listing_choice_sheet.dart';
import 'post_property_basic_details_screen.dart';
import 'post_project_details_screen.dart';

class PostPropertyTypeScreen extends StatefulWidget {
  const PostPropertyTypeScreen({super.key});

  @override
  State<PostPropertyTypeScreen> createState() => _PostPropertyTypeScreenState();
}

class _PostPropertyTypeScreenState extends State<PostPropertyTypeScreen> {
  List<Map<String, dynamic>> _categories = [];
  List<Map<String, dynamic>> _types = [];
  bool _isLoading = true;
  String? _loadError;
  bool _opening = false;

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  Future<void> _loadData() async {
    setState(() {
      _isLoading = true;
      _loadError = null;
    });
    try {
      final catalog = await CatalogService.fetch();
      if (!mounted) return;
      setState(() {
        _categories = CatalogService.activeOptions(catalog['categories']);
        _types = CatalogService.activeOptions(catalog['property_types']);
        _isLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loadError = "Could not load property types. Please check your internet connection.";
        _isLoading = false;
      });
    }
  }

  List<Map<String, dynamic>> _typesForCategory(dynamic categoryId) =>
      _types.where((t) => t['category_id'] == categoryId).toList();

  Color _colorFromHex(dynamic hex) {
    try {
      var cleaned = (hex ?? '').toString().replaceAll('#', '');
      if (cleaned.length == 6) cleaned = 'FF$cleaned';
      return Color(int.parse(cleaned, radix: 16));
    } catch (e) {
      return Colors.green;
    }
  }

  // Server kabhi "/media/..." jaisa chhota path deta hai: aage server ka address lagana padta hai
  String _absolute(String url) {
    if (url.startsWith('http')) return url;
    final origin = ApiService.baseUrl.replaceFirst(RegExp(r'/api/?$'), '');
    return '$origin$url';
  }

  Future<void> _onTypeTap(Map<String, dynamic> type) async {
    if (_opening) return;
    final loggedIn = await AuthGuard.ensureLoggedIn(
      context,
      message: "Please login to post a property.",
    );
    if (!loggedIn || !mounted) return;

    setState(() => _opening = true);
    final me = await ListingDraftService.fetchMe();
    if (!mounted) return;
    setState(() => _opening = false);

    final result = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (_) => ListingChoiceSheet(type: type, me: me),
    );
    if (result == null || !mounted) return;

    final id = result['id'] as int;
    if (result['kind'] == 'project') {
      Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => PostProjectDetailsScreen(projectId: id)),
      );
    } else {
      Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => PostPropertyBasicDetailsScreen(propertyId: id)),
      );
    }
  }

  Widget _typeTile(Map<String, dynamic> type) {
    final icon = (type['icon'] ?? '').toString();
    return InkWell(
      onTap: () => _onTypeTap(type),
      borderRadius: BorderRadius.circular(10),
      child: Container(
        decoration: BoxDecoration(
          border: Border.all(color: Colors.grey.shade300),
          borderRadius: BorderRadius.circular(10),
        ),
        padding: const EdgeInsets.all(8),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            icon.isNotEmpty
                ? Image.network(
                    _absolute(icon),
                    height: 40,
                    width: 40,
                    errorBuilder: (_, __, ___) => const Icon(Icons.home_work_outlined, size: 40),
                  )
                : const Icon(Icons.home_work_outlined, size: 40),
            const SizedBox(height: 6),
            Text(
              (type['name'] ?? '').toString(),
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 12),
            ),
          ],
        ),
      ),
    );
  }

  Widget _section(String name, Color color, List<Map<String, dynamic>> types) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: double.infinity,
          margin: const EdgeInsets.only(top: 16, bottom: 8),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.15),
            borderRadius: BorderRadius.circular(8),
            border: Border(left: BorderSide(color: color, width: 4)),
          ),
          child: Text(
            name,
            style: TextStyle(fontWeight: FontWeight.bold, color: color, fontSize: 16),
          ),
        ),
        GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 3,
            childAspectRatio: 0.85,
            crossAxisSpacing: 8,
            mainAxisSpacing: 8,
          ),
          itemCount: types.length,
          itemBuilder: (context, i) => _typeTile(types[i]),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final uncategorized = _types.where((t) => t['category_id'] == null).toList();

    return Scaffold(
      appBar: AppBar(title: const Text("What are you listing?")),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : _loadError != null
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(_loadError!),
                      const SizedBox(height: 12),
                      ElevatedButton(onPressed: _loadData, child: const Text("Try Again")),
                    ],
                  ),
                )
              : Stack(
                  children: [
                    ListView(
                      padding: const EdgeInsets.all(12),
                      children: [
                        for (final cat in _categories)
                          if (_typesForCategory(cat['id']).isNotEmpty)
                            _section(
                              (cat['name'] ?? '').toString(),
                              _colorFromHex(cat['color']),
                              _typesForCategory(cat['id']),
                            ),
                        if (uncategorized.isNotEmpty) _section('Other', Colors.grey, uncategorized),
                      ],
                    ),
                    if (_opening)
                      Container(
                        color: Colors.black26,
                        child: const Center(child: CircularProgressIndicator()),
                      ),
                  ],
                ),
    );
  }
}