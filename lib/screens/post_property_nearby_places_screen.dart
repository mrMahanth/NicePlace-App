import 'package:flutter/material.dart';
import '../models/nearby_place_model.dart';
import '../services/property_service.dart';
import '../services/property_type_service.dart';
import '../utils/api_error.dart';
import '../utils/wizard_exit.dart';
import 'post_property_description_screen.dart';

class PostPropertyNearbyPlacesScreen extends StatefulWidget {
  final int propertyId;

  const PostPropertyNearbyPlacesScreen({super.key, required this.propertyId});

  @override
  State<PostPropertyNearbyPlacesScreen> createState() => _PostPropertyNearbyPlacesScreenState();
}

class _PostPropertyNearbyPlacesScreenState extends State<PostPropertyNearbyPlacesScreen> {
  List<NearbyPlaceCategoryModel> _categories = [];
  List<NearbyPlaceModel> _places = [];
  String _status = 'draft';
  bool _loading = true;
  bool _loadFailed = false;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final categories = await PropertyTypeService.fetchNearbyPlaceCategories();
      final p = await PropertyService.fetchPropertyRaw(widget.propertyId);
      if (!mounted) return;
      setState(() {
        _categories = categories;
        _places = (p['nearby_places'] as List<dynamic>? ?? [])
            .map((x) => NearbyPlaceModel.fromJson(x))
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

  Future<void> _showAddDialog(NearbyPlaceCategoryModel category) async {
    final nameController = TextEditingController();
    final distanceController = TextEditingController();
    var unit = 'km';

    final input = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          title: Text('Add ${category.name}'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nameController,
                decoration: InputDecoration(
                  labelText: '${category.name} Name',
                  hintText: 'e.g. AIIMS Patna',
                  border: const OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: distanceController,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      decoration: const InputDecoration(
                        labelText: 'Distance (optional)',
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  DropdownButton<String>(
                    value: unit,
                    items: const [
                      DropdownMenuItem(value: 'km', child: Text('km')),
                      DropdownMenuItem(value: 'm', child: Text('m')),
                    ],
                    onChanged: (v) {
                      if (v != null) setDialogState(() => unit = v);
                    },
                  ),
                ],
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Cancel')),
            ElevatedButton(
              onPressed: () {
                final name = nameController.text.trim();
                if (name.isEmpty) return;
                Navigator.pop(dialogContext, {
                  'name': name,
                  'distance': double.tryParse(distanceController.text.trim()),
                  'unit': unit,
                });
              },
              child: const Text('Add'),
            ),
          ],
        ),
      ),
    );
    if (input == null || !mounted) return;

    setState(() => _busy = true);
    final result = await PropertyService.addNearbyPlace(
      propertyId: widget.propertyId,
      categoryId: category.id,
      name: input['name'] as String,
      distanceValue: input['distance'] as double?,
      distanceUnit: input['unit'] as String,
    );
    if (!mounted) return;
    setState(() => _busy = false);
    if (result['success'] != true) {
      await ApiError.show(context, result['error']?.toString() ?? ApiError.fallback);
      return;
    }
    await _load();
  }

  Future<void> _deletePlace(NearbyPlaceModel place) async {
    setState(() => _busy = true);
    final result = await PropertyService.deleteNearbyPlace(propertyId: widget.propertyId, placeId: place.id);
    if (!mounted) return;
    setState(() => _busy = false);
    if (result['success'] != true) {
      await ApiError.show(context, ApiError.fromBody(result['error']));
      return;
    }
    await _load();
  }

  Future<void> _onExitPressed() async {
    if (_busy) return;
    final choice = await WizardExit.askLeave(context, canDelete: _status == 'draft');
    if (choice == null || !mounted) return;
    if (choice == 'delete') {
      setState(() => _busy = true);
      final result = await PropertyService.deleteProperty(widget.propertyId);
      if (!mounted) return;
      setState(() => _busy = false);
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
        appBar: AppBar(title: const Text('Nearby Places')),
        body: const Center(child: CircularProgressIndicator()),
      );
    }
    if (_loadFailed) {
      return Scaffold(
        appBar: AppBar(title: const Text('Nearby Places')),
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('Could not load nearby places. Please check your internet.'),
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
        if (!didPop && !_busy) Navigator.pop(context);
      },
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Nearby Places'),
          actions: [
            IconButton(
              icon: const Icon(Icons.close),
              tooltip: 'Save & exit',
              onPressed: _busy ? null : _onExitPressed,
            ),
          ],
        ),
        body: Stack(
          children: [
            ListView(
              padding: const EdgeInsets.all(16),
              children: [
                const Text(
                  'Add nearby colleges, hospitals, stations, etc. This step is optional.',
                  style: TextStyle(fontSize: 12, color: Colors.black54),
                ),
                const SizedBox(height: 16),
                if (_categories.isEmpty)
                  const Text('No nearby-place categories set up yet.')
                else
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: _categories
                        .map((category) => InkWell(
                              onTap: _busy ? null : () => _showAddDialog(category),
                              borderRadius: BorderRadius.circular(20),
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                                decoration: BoxDecoration(
                                  border: Border.all(color: Colors.grey.shade400),
                                  borderRadius: BorderRadius.circular(20),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    if (category.iconUrl != null && category.iconUrl!.isNotEmpty)
                                      Image.network(
                                        category.iconUrl!,
                                        width: 20,
                                        height: 20,
                                        errorBuilder: (context, error, stack) =>
                                            const Icon(Icons.place_outlined, size: 20),
                                      )
                                    else
                                      const Icon(Icons.place_outlined, size: 20),
                                    const SizedBox(width: 6),
                                    Text(category.name),
                                    const SizedBox(width: 4),
                                    const Icon(Icons.add, size: 16),
                                  ],
                                ),
                              ),
                            ))
                        .toList(),
                  ),
                const SizedBox(height: 24),
                if (_places.isNotEmpty) ...[
                  const Text('Added:', style: TextStyle(fontWeight: FontWeight.bold)),
                  const SizedBox(height: 8),
                  for (final place in _places)
                    Card(
                      child: ListTile(
                        leading: place.categoryIconUrl != null && place.categoryIconUrl!.isNotEmpty
                            ? Image.network(
                                place.categoryIconUrl!,
                                width: 28,
                                height: 28,
                                errorBuilder: (context, error, stack) => const Icon(Icons.place_outlined),
                              )
                            : const Icon(Icons.place_outlined),
                        title: Text(place.name),
                        subtitle: Text(
                          place.distanceValue != null
                              ? '${place.categoryName} • ${place.distanceValue} ${place.distanceUnit}'
                              : place.categoryName,
                        ),
                        trailing: IconButton(
                          icon: const Icon(Icons.delete_outline, color: Colors.red),
                          onPressed: _busy ? null : () => _deletePlace(place),
                        ),
                      ),
                    ),
                  const SizedBox(height: 16),
                ],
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
                        onPressed: _busy
                            ? null
                            : () => Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                    builder: (_) => PostPropertyDescriptionScreen(propertyId: widget.propertyId),
                                  ),
                                ),
                        style: ElevatedButton.styleFrom(padding: const EdgeInsets.all(14)),
                        child: const Text('Save & Next'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
            if (_busy)
              Container(color: Colors.black12, child: const Center(child: CircularProgressIndicator())),
          ],
        ),
      ),
    );
  }
}