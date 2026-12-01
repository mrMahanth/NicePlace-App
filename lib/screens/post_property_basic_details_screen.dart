import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import '../services/location_service.dart';
import '../services/property_service.dart';
import '../data/india_states_districts.dart';
import 'post_property_pricing_screen.dart';
import '../services/listing_patch_service.dart';
import '../utils/api_error.dart';
import '../utils/autosaver.dart';
import '../utils/wizard_exit.dart';
import '../utils/listing_issues.dart';

class PostPropertyBasicDetailsScreen extends StatefulWidget {
  final int propertyId;
  // NAYA: Edit flow ke liye - diya gaya ho to fields isi se pre-fill hote hain,
  // aur isEditMode=true hone par "Save & Continue" ki jagah "Save" + wapas pop hota hai
  // (Edit Menu screen par), agle wizard-step par push karne ki jagah.
  final Map<String, dynamic>? initialData;
  final bool isEditMode;

  const PostPropertyBasicDetailsScreen({
    super.key,
    required this.propertyId,
    this.initialData,
    this.isEditMode = false,
  });

  @override
  State<PostPropertyBasicDetailsScreen> createState() =>
      _PostPropertyBasicDetailsScreenState();
}

class _PostPropertyBasicDetailsScreenState
    extends State<PostPropertyBasicDetailsScreen> {
  final TextEditingController _titleController = TextEditingController();
  final TextEditingController _searchController = TextEditingController();
  final TextEditingController _pincodeController = TextEditingController();
  final TextEditingController _countryController = TextEditingController(text: "India");
  final TextEditingController _cityController = TextEditingController();
  final TextEditingController _localityController = TextEditingController();
  final FocusNode _localityFocusNode = FocusNode();

  String? _selectedState;
  String? _selectedDistrict;

  final MapController _mapController = MapController();
  final ScrollController _scrollController = ScrollController();
  final GlobalKey _bottomSectionKey = GlobalKey();

  static const LatLng _patnaCenter = LatLng(25.5941, 85.1376);

  LatLng? _selectedPoint;
  String? _detectedAddress;

  List<LocationResult> _searchResults = [];

  bool _isSearching = false;
  bool _isFetchingLocation = false;
  bool _isLookingUpPincode = false;
  bool _locationConfirmed = false;
  bool _isSaving = false;
  bool _showStateDistrictMismatchNote = false;

  // ---- Step 2 upgrade ----
  Map<String, dynamic>? _loadedData;
  bool _loading = true;
  bool _loadFailed = false;
  String _status = 'draft';
  late final Autosaver _autosaver = Autosaver(
    save: () => ListingPatchService.patchOrThrow(widget.propertyId, _autosavePayload()),
  );

  @override
  void initState() {
    super.initState();
    _localityFocusNode.addListener(_onLocalityFocusChanged);
    for (final c in [_titleController, _localityController, _cityController, _pincodeController]) {
      c.addListener(_touchAutosave);
    }
    _loadForEdit();
  }

  // NAYA: Edit flow mein pehle se maujood property-data se fields bharte hain.
  void _prefillFromInitialData() {
    final data = _loadedData ?? widget.initialData;
    if (data == null) return;

    _titleController.text = data['title'] ?? '';
    _pincodeController.text = data['pincode'] ?? '';
    _countryController.text = (data['country'] as String?)?.isNotEmpty == true
        ? data['country']
        : 'India';
    _cityController.text = data['city'] ?? '';
    _localityController.text = data['locality'] ?? '';

    final rawState = data['state'] as String?;
    final rawDistrict = data['district'] as String?;
    _selectedState = (rawState != null && rawState.isNotEmpty) ? _matchState(rawState) : null;
    _selectedDistrict = (_selectedState != null && rawDistrict != null && rawDistrict.isNotEmpty)
        ? _matchDistrict(_selectedState!, rawDistrict)
        : null;

    final lat = data['latitude'];
    final lng = data['longitude'];
    if (lat != null && lng != null) {
      _selectedPoint = LatLng(
        (lat as num).toDouble(),
        (lng as num).toDouble(),
      );
    }

    // Edit mein location pehle se maujood hai - isliye seedha "confirmed" state se shuru,
    // user chahe to "Edit" dabakar dobara khol sakta hai.
    // Confirmed tabhi maano jab map ka point aur locality dono saved hon (sirf default city "Patna" kaafi nahi)
    _locationConfirmed = _selectedPoint != null && _localityController.text.trim().isNotEmpty;
  }

  // Server se draft ki saved values laao (initialData na ho to), phir fields bharo
  Future<void> _loadForEdit() async {
    try {
      _loadedData = widget.initialData ?? await PropertyService.fetchPropertyRaw(widget.propertyId);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loadFailed = true;
        _loading = false;
      });
      return;
    }
    if (!mounted) return;
    _prefillFromInitialData();
    _status = (_loadedData?['status'] ?? 'draft').toString();
    // autosave sirf draft par, aur edit-mode mein nahi
    _autosaver.setEnabled(_status == 'draft' && !widget.isEditMode);
    setState(() {
      _loading = false;
      _loadFailed = false;
    });
  }

  Map<String, dynamic> _autosavePayload() => {
        'title': _titleController.text.trim(),
        'locality': _localityController.text.trim(),
        'city': _cityController.text.trim(),
        if (_locationConfirmed) ...{
          'pincode': _pincodeController.text.trim(),
          'country': _countryController.text.trim(),
          'state': _selectedState ?? '',
          'district': _selectedDistrict ?? '',
          'latitude': _selectedPoint?.latitude,
          'longitude': _selectedPoint?.longitude,
        },
      };

  void _touchAutosave() {
    if (_loading) return;
    _autosaver.update(_autosavePayload());
  }

  Future<void> _onExitPressed() async {
    if (_isSaving) return;
    if (widget.isEditMode) {
      Navigator.pop(context);
      return;
    }
    final choice = await WizardExit.askLeave(context, canDelete: _status == 'draft');
    if (choice == null || !mounted) return;
    if (choice == 'delete') {
      await _cancelListing();
    } else {
      await _saveDraftAndExit();
    }
  }

  Future<void> _saveDraftAndExit() async {
    setState(() => _isSaving = true);
    final result = await ListingPatchService.patch(widget.propertyId, _autosavePayload());
    if (!mounted) return;
    setState(() => _isSaving = false);
    if (result['success'] != true) {
      await ApiError.show(context, ApiError.fromBody(result['error']));
      return;
    }
    if (!mounted) return;
    WizardExit.toMyProperties(context);
  }

  Future<void> _cancelListing() async {
    setState(() => _isSaving = true);
    final result = await PropertyService.deleteProperty(widget.propertyId);
    if (!mounted) return;
    setState(() => _isSaving = false);
    if (result['success'] != true) {
      await ApiError.show(context, ApiError.fromBody(result['error']));
      return;
    }
    if (!mounted) return;
    WizardExit.toMyProperties(context);
  }

  void _onLocalityFocusChanged() {
    if (!_localityFocusNode.hasFocus) {
      _autoFetchPincodeIfNeeded();
    }
  }

  Future<void> _autoFetchPincodeIfNeeded() async {
    if (_pincodeController.text.trim().isNotEmpty) return;
    if (_selectedState == null || _selectedDistrict == null) return;
    if (_cityController.text.trim().isEmpty || _localityController.text.trim().isEmpty) return;
    if (_locationConfirmed) return;

    final query =
        "${_localityController.text.trim()}, ${_cityController.text.trim()}, $_selectedDistrict, $_selectedState, India";

    try {
      final results = await LocationService.searchAddress(query);
      if (results.isNotEmpty && results.first.pincode.isNotEmpty) {
        setState(() {
          _pincodeController.text = results.first.pincode;
          _selectedPoint ??= LatLng(results.first.latitude, results.first.longitude);
        });
      }
    } catch (e) {
      // Best-effort convenience - chup-chaap fail hone dete hain
    }
  }

  @override
  void dispose() {
    _autosaver.dispose();
    _titleController.dispose();
    _searchController.dispose();
    _pincodeController.dispose();
    _countryController.dispose();
    _cityController.dispose();
    _localityController.dispose();
    _scrollController.dispose();
    _localityFocusNode.dispose();
    super.dispose();
  }

  String? _matchState(String rawState) {
    final normalized = rawState.trim().toLowerCase();
    if (normalized.isEmpty) return null;
    for (final key in indiaStatesList) {
      if (key.toLowerCase() == normalized) return key;
    }
    return null;
  }

  String? _matchDistrict(String state, String rawDistrict) {
    final normalized = rawDistrict.trim().toLowerCase();
    if (normalized.isEmpty) return null;
    final districts = indiaStatesDistricts[state];
    if (districts == null) return null;
    for (final d in districts) {
      if (d.toLowerCase() == normalized) return d;
    }
    return null;
  }

  void _applyLocationResult(LocationResult result, {LatLng? point}) {
    final matchedState = _matchState(result.state);
    final matchedDistrict =
        matchedState != null ? _matchDistrict(matchedState, result.district) : null;

    setState(() {
      if (point != null) _selectedPoint = point;
      _detectedAddress = result.displayAddress;
      _countryController.text = result.country;
      _cityController.text = result.city;
      _pincodeController.text = result.pincode; // khaali aaye to purana galat pincode na rahe
      _selectedState = matchedState;
      _selectedDistrict = matchedDistrict;
      _showStateDistrictMismatchNote = matchedState == null || matchedDistrict == null;
      _locationConfirmed = false;
    });
    _fillPincodeIfMissing(result, point ?? _selectedPoint);
  }

  // Reverse geocode kabhi pincode nahi deta: us address ko search karke dhundo.
  // Sirf tab maano jab mila hua point tap ki jagah se ~3 km ke andar ho.
  Future<void> _fillPincodeIfMissing(LocationResult result, LatLng? point) async {
    if (result.pincode.isNotEmpty || point == null) return;
    try {
      final found = await LocationService.searchAddress(result.displayAddress);
      for (final r in found) {
        final near = (r.latitude - point.latitude).abs() < 0.03 &&
            (r.longitude - point.longitude).abs() < 0.03;
        if (r.pincode.isNotEmpty && near) {
          if (!mounted) return;
          setState(() => _pincodeController.text = r.pincode);
          return;
        }
      }
    } catch (_) {
      // pincode na mile to user khud type kar sakta hai
    }
  }

  Future<void> _useCurrentLocation() async {
    setState(() => _isFetchingLocation = true);
    try {
      final position = await LocationService.getCurrentPosition();
      final result = await LocationService.reverseGeocode(
        position.latitude,
        position.longitude,
      );
      final point = LatLng(position.latitude, position.longitude);
      _applyLocationResult(result, point: point);
      _mapController.move(point, 16);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))));
      }
    } finally {
      if (mounted) setState(() => _isFetchingLocation = false);
    }
  }

  Future<void> _runSearch() async {
    final query = _searchController.text.trim();
    if (query.isEmpty) return;
    setState(() => _isSearching = true);
    try {
      final results = await LocationService.searchAddress(query);
      setState(() => _searchResults = results);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text("Search failed. Please try again.")),
        );
      }
    } finally {
      if (mounted) setState(() => _isSearching = false);
    }
  }

  void _selectSearchResult(LocationResult result) {
    final point = LatLng(result.latitude, result.longitude);
    setState(() {
      _searchResults = [];
      _searchController.text = result.displayAddress;
    });
    _applyLocationResult(result, point: point);
    _mapController.move(point, 16);
  }

  Future<void> _onMapTapped(LatLng point) async {
    if (_locationConfirmed) return;
    setState(() => _isFetchingLocation = true);
    try {
      final result = await LocationService.reverseGeocode(
        point.latitude,
        point.longitude,
      );
      _applyLocationResult(result, point: point);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text("Could not fetch address. Please try again.")),
        );
      }
    } finally {
      if (mounted) setState(() => _isFetchingLocation = false);
    }
  }

  Future<void> _onPincodeChanged(String value) async {
    if (value.length != 6) return;

    setState(() => _isLookingUpPincode = true);
    try {
      final result = await LocationService.lookupPincode(value);
      final matchedState = _matchState(result.state);
      final matchedDistrict =
          matchedState != null ? _matchDistrict(matchedState, result.district) : null;
      setState(() {
        _selectedState = matchedState;
        _selectedDistrict = matchedDistrict;
        _cityController.text = result.city;
        _countryController.text = result.country;
        _showStateDistrictMismatchNote = matchedState == null || matchedDistrict == null;
      });
      // Pincode ka asli point dhundo aur map wahan le jao
      try {
        final found = await LocationService.searchAddress(
            "$value, ${result.city}, ${result.state}, India");
        if (found.isNotEmpty && mounted) {
          final point = LatLng(found.first.latitude, found.first.longitude);
          setState(() => _selectedPoint = point);
          _mapController.move(point, 14);
        }
      } catch (_) {
        // map na hile to bhi pincode ka baaki kaam ho chuka hai
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))));
      }
    } finally {
      if (mounted) setState(() => _isLookingUpPincode = false);
    }
  }

  Future<void> _confirmLocation() async {
    if (_selectedState == null || _selectedDistrict == null || _cityController.text.trim().isEmpty) {
      ApiError.show(context, "State, District and City are required.");
      return;
    }
    if (_localityController.text.trim().isEmpty) {
      ApiError.show(context, "Locality / Complete Address is required.");
      return;
    }

    FocusScope.of(context).unfocus();

    setState(() => _locationConfirmed = true);

    await Future.delayed(const Duration(milliseconds: 300));

    if (!mounted) return;
    final targetContext = _bottomSectionKey.currentContext;
    if (targetContext != null) {
      await Scrollable.ensureVisible(
        targetContext,
        duration: const Duration(milliseconds: 300),
        alignment: 1.0,
      );
    }
  }

  Future<void> _saveAndContinue() async {
    if (_titleController.text.trim().isEmpty) {
      ApiError.show(context, "Title is required.");
      return;
    }
    if (!_locationConfirmed) {
      ApiError.show(context, "Please enter the location and tap Confirm Location first.");
      return;
    }

    setState(() => _isSaving = true);

    final result = await PropertyService.updateBasicDetails(
      propertyId: widget.propertyId,
      title: _titleController.text.trim(),
      locality: _localityController.text.trim(),
      city: _cityController.text.trim(),
      district: _selectedDistrict ?? '',
      state: _selectedState ?? '',
      country: _countryController.text.trim(),
      pincode: _pincodeController.text.trim(),
      latitude: _selectedPoint?.latitude,
      longitude: _selectedPoint?.longitude,
    );

    setState(() => _isSaving = false);

    if (!mounted) return;

    if (result["success"] == true) {
      ListingIssues.clearWhere(ListingIssues.isBasic);
      if (widget.isEditMode) {
        // Edit flow: agle wizard-step par push nahi karte, seedha Edit Menu par wapas
        Navigator.pop(context, true);
      } else {
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => PostPropertyPricingScreen(propertyId: widget.propertyId),
          ),
        );
      }
    } else {
      ApiError.show(context, ApiError.fromBody(result["error"]));
    }
  }

  Widget _buildField(String label, TextEditingController controller, {bool enabled = true}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: TextField(
        controller: controller,
        enabled: enabled,
        decoration: InputDecoration(
          labelText: label,
          border: const OutlineInputBorder(),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return Scaffold(
        appBar: AppBar(title: const Text("Basic Details")),
        body: const Center(child: CircularProgressIndicator()),
      );
    }
    if (_loadFailed) {
      return Scaffold(
        appBar: AppBar(title: const Text("Basic Details")),
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text("Could not load this listing. Please check your internet."),
              const SizedBox(height: 12),
              ElevatedButton(
                onPressed: () {
                  setState(() {
                    _loading = true;
                    _loadFailed = false;
                  });
                  _loadForEdit();
                },
                child: const Text("Try Again"),
              ),
            ],
          ),
        ),
      );
    }
    _autosaver.update(_autosavePayload()); // dropdown/confirm badalne par bhi autosave chale
    return PopScope(
      canPop: widget.isEditMode,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop) _onExitPressed();
      },
      child: _buildForm(context),
    );
  }

  Widget _buildForm(BuildContext context) {
    final districtOptions =
        _selectedState != null ? (indiaStatesDistricts[_selectedState] ?? []) : <String>[];

    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(widget.isEditMode ? "Edit Basic Details" : "Basic Details"),
            ValueListenableBuilder<String>(
              valueListenable: _autosaver.label,
              builder: (context, text, _) => text.isEmpty
                  ? const SizedBox.shrink()
                  : Text(text, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.normal)),
            ),
          ],
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.close),
            tooltip: "Save & exit",
            onPressed: _isSaving ? null : _onExitPressed,
          ),
        ],
      ),
      body: SingleChildScrollView(
        controller: _scrollController,
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            IssueBanner(match: ListingIssues.isBasic),
            TextField(
              controller: _titleController,
              onChanged: (_) {
                if (ListingIssues.active) setState(() {});
              },
              decoration: InputDecoration(
                labelText: "Title",
                hintText: "e.g. 2BHK Flat near Boring Road",
                border: const OutlineInputBorder(),
                errorText: (ListingIssues.has('title') && _titleController.text.trim().isEmpty)
                    ? 'This field is required.'
                    : null,
              ),
            ),
            const SizedBox(height: 16),
            const Text("Location", style: TextStyle(fontWeight: FontWeight.bold)),
            const Text(
              "Enter Pincode or set location on the map. Locality must be entered manually.",
              style: TextStyle(fontSize: 12, color: Colors.black54),
            ),
            const SizedBox(height: 8),

            TextField(
              controller: _pincodeController,
              enabled: !_locationConfirmed,
              keyboardType: TextInputType.number,
              maxLength: 6,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              onChanged: _onPincodeChanged,
              decoration: InputDecoration(
                labelText: "Pincode",
                border: const OutlineInputBorder(),
                suffixIcon: _isLookingUpPincode
                    ? const Padding(
                        padding: EdgeInsets.all(12),
                        child: SizedBox(
                          height: 16,
                          width: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                      )
                    : null,
              ),
            ),
            const SizedBox(height: 4),

            _buildField("Country", _countryController, enabled: !_locationConfirmed),

            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: DropdownButtonFormField<String>(
                value: _selectedState,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: "State",
                  border: OutlineInputBorder(),
                ),
                items: indiaStatesList
                    .map((s) => DropdownMenuItem(value: s, child: Text(s)))
                    .toList(),
                onChanged: _locationConfirmed
                    ? null
                    : (value) {
                        setState(() {
                          _selectedState = value;
                          _selectedDistrict = null;
                          _showStateDistrictMismatchNote = false;
                        });
                      },
              ),
            ),

            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: DropdownButtonFormField<String>(
                value: _selectedDistrict,
                isExpanded: true,
                decoration: InputDecoration(
                  labelText: _selectedState == null ? "District (select State first)" : "District",
                  border: const OutlineInputBorder(),
                ),
                items: districtOptions
                    .map((d) => DropdownMenuItem(value: d, child: Text(d)))
                    .toList(),
                onChanged: (_selectedState == null || _locationConfirmed)
                    ? null
                    : (value) => setState(() => _selectedDistrict = value),
              ),
            ),

            if (_showStateDistrictMismatchNote)
              const Padding(
                padding: EdgeInsets.only(bottom: 10),
                child: Text(
                  "Could not auto-match State/District exactly — please select them manually above.",
                  style: TextStyle(fontSize: 11, color: Colors.orange),
                ),
              ),

            _buildField("City", _cityController, enabled: !_locationConfirmed),

            const SizedBox(height: 4),
            const Text("Or set location using the map:", style: TextStyle(fontSize: 12)),
            const SizedBox(height: 4),

            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _searchController,
                    enabled: !_locationConfirmed,
                    decoration: const InputDecoration(
                      hintText: "Search address...",
                      border: OutlineInputBorder(),
                    ),
                    onSubmitted: (_) => _runSearch(),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton(
                  onPressed: _locationConfirmed ? null : _runSearch,
                  icon: _isSearching
                      ? const SizedBox(
                          height: 16,
                          width: 16,
                          child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.search),
                ),
              ],
            ),
            if (_searchResults.isNotEmpty)
              Container(
                margin: const EdgeInsets.only(top: 4),
                decoration: BoxDecoration(border: Border.all(color: Colors.grey.shade300)),
                child: Column(
                  children: _searchResults.map((r) {
                    return ListTile(
                      title: Text(r.displayAddress, maxLines: 2, overflow: TextOverflow.ellipsis),
                      onTap: () => _selectSearchResult(r),
                    );
                  }).toList(),
                ),
              ),
            const SizedBox(height: 8),

            OutlinedButton.icon(
              onPressed: _locationConfirmed || _isFetchingLocation ? null : _useCurrentLocation,
              icon: _isFetchingLocation
                  ? const SizedBox(
                      height: 16, width: 16, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.my_location),
              label: const Text("Use Current Location"),
            ),
            const SizedBox(height: 8),

            SizedBox(
              height: 220,
              child: FlutterMap(
                mapController: _mapController,
                options: MapOptions(
                  initialCenter: _selectedPoint ?? _patnaCenter,
                  initialZoom: 13,
                  interactionOptions:
                      InteractionOptions(flags: InteractiveFlag.all & ~InteractiveFlag.rotate),
                  onTap: (tapPosition, point) => _onMapTapped(point),
                ),
                children: [
                  TileLayer(
                    urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                    userAgentPackageName: 'com.niceplace.niceplace_app',
                  ),
                  if (_selectedPoint != null)
                    MarkerLayer(markers: [
                      Marker(
                        point: _selectedPoint!,
                        width: 40,
                        height: 40,
                        alignment: Alignment.topCenter,
                        rotate: true,
                        child: const Icon(Icons.location_pin, color: Colors.red, size: 40),
                      ),
                    ]),
                ],
              ),
            ),
            if (_detectedAddress != null)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  "Detected: $_detectedAddress",
                  style: const TextStyle(color: Colors.black54, fontSize: 11),
                ),
              ),

            const SizedBox(height: 16),

            TextField(
              controller: _localityController,
              focusNode: _localityFocusNode,
              enabled: !_locationConfirmed,
              maxLines: 3,
              onChanged: (_) {
                if (ListingIssues.active) setState(() {});
              },
              decoration: InputDecoration(
                labelText: "Locality / Complete Address",
                hintText: "e.g. Flat No 4B, XYZ Apartment, Boring Road",
                border: const OutlineInputBorder(),
                errorText: (ListingIssues.has('locality') && _localityController.text.trim().isEmpty)
                    ? 'This field is required.'
                    : null,
              ),
            ),

            const SizedBox(height: 12),

            Container(
              key: _bottomSectionKey,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (!_locationConfirmed)
                    ElevatedButton(
                      onPressed: _confirmLocation,
                      child: const Text("Confirm Location"),
                    )
                  else
                    Row(
                      children: [
                        const Expanded(
                          child: Text("✅ Location Confirmed", style: TextStyle(color: Colors.green)),
                        ),
                        TextButton(
                          onPressed: () => setState(() => _locationConfirmed = false),
                          child: const Text("Edit"),
                        ),
                      ],
                    ),
                  const SizedBox(height: 24),
                  ElevatedButton(
                    onPressed: _isSaving ? null : _saveAndContinue,
                    style: ElevatedButton.styleFrom(padding: const EdgeInsets.all(14)),
                    child: _isSaving
                        ? const SizedBox(
                            height: 20, width: 20, child: CircularProgressIndicator(strokeWidth: 2))
                        : Text(widget.isEditMode ? "Save" : "Save & Continue"),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}