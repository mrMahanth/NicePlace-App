import 'package:flutter/material.dart';
import '../services/listing_draft_service.dart';
import '../services/listing_patch_service.dart';
import '../services/property_service.dart';
import '../utils/api_error.dart';
import '../utils/autosaver.dart';
import '../utils/listing_issues.dart';
import '../utils/wizard_exit.dart';
import 'post_property_attributes_screen.dart';
import 'post_property_basic_details_screen.dart';
import 'post_property_media_screen.dart';
import 'post_property_pricing_screen.dart';

class PostPropertyDescriptionScreen extends StatefulWidget {
  final int propertyId;

  const PostPropertyDescriptionScreen({super.key, required this.propertyId});

  @override
  State<PostPropertyDescriptionScreen> createState() => _PostPropertyDescriptionScreenState();
}

class _PostPropertyDescriptionScreenState extends State<PostPropertyDescriptionScreen> {
  final TextEditingController _desc = TextEditingController();
  bool _loading = true;
  bool _loadFailed = false;
  bool _saving = false;
  bool _isStaff = false;
  String _status = 'draft';

  late final Autosaver _autosaver = Autosaver(
    save: () => ListingPatchService.patchOrThrow(widget.propertyId, {'description': _desc.text}),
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
      final p = await PropertyService.fetchPropertyRaw(widget.propertyId);
      final me = await ListingDraftService.fetchMe();
      _desc.text = (p['description'] ?? '').toString();
      _status = (p['status'] ?? 'draft').toString();
      _isStaff = me?['is_staff'] == true;
      _autosaver.setEnabled(_status == 'draft');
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

  Future<bool> _saveDescription() async {
    final result = await ListingPatchService.patch(widget.propertyId, {'description': _desc.text.trim()});
    if (result['success'] != true) {
      if (mounted) await ApiError.show(context, ApiError.fromBody(result['error']));
      return false;
    }
    _autosaver.markSaved({'description': _desc.text});
    return true;
  }

  Future<void> _goBack() async {
    if (_saving) return;
    FocusScope.of(context).unfocus();
    if (_status == 'draft') {
      setState(() => _saving = true);
      final ok = await _saveDescription();
      if (!mounted) return;
      setState(() => _saving = false);
      if (!ok) return;
    }
    if (!mounted) return;
    Navigator.pop(context);
  }

  Future<void> _onExitPressed() async {
    if (_saving) return;
    final choice = await WizardExit.askLeave(context, canDelete: _status == 'draft');
    if (choice == null || !mounted) return;
    setState(() => _saving = true);
    bool ok = true;
    if (choice == 'delete') {
      final result = await PropertyService.deleteProperty(widget.propertyId);
      ok = result['success'] == true;
      if (!ok && mounted) await ApiError.show(context, ApiError.fromBody(result['error']));
    } else if (_status == 'draft') {
      ok = await _saveDescription();
    }
    if (!mounted) return;
    setState(() => _saving = false);
    if (ok) WizardExit.toMyProperties(context);
  }

  Future<void> _submit() async {
    FocusScope.of(context).unfocus();
    setState(() => _saving = true);
    if (!await _saveDescription()) {
      if (mounted) setState(() => _saving = false);
      return;
    }
    if (_isStaff) {
      // Admin sirf demo taiyar karta hai: app se review ke liye nahi bhejta
      if (!mounted) return;
      setState(() => _saving = false);
      await ApiError.show(
          context, 'Saved. Admin listings are handed over from Demo listings on the website, not submitted from the app.');
      if (mounted) WizardExit.toMyProperties(context);
      return;
    }
    final result = await ListingPatchService.submitForReview(widget.propertyId);
    if (!mounted) return;
    setState(() => _saving = false);
    if (result['success'] == true) {
      ListingIssues.clear();
      await showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Submitted!'),
          content: const Text(
            'Your property has been submitted for review. It will go live once approved by the admin.',
          ),
          actions: [
            ElevatedButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Done')),
          ],
        ),
      );
      if (mounted) WizardExit.toMyProperties(context);
    } else {
      await _showProblems(result);
    }
  }

  // Backend ne jo fields batayi hain: popup (Cancel / OK). OK dabane par sahi step par, laal highlight ke saath.
  Future<void> _showProblems(Map<String, dynamic> result) async {
    final fields = result['fields'];
    if (fields is! Map || fields.isEmpty) {
      await ApiError.show(context, ApiError.fromBody(result['error']));
      return;
    }
    final keys = fields.keys.map((k) => k.toString()).toList();
    final missing = result['missing'] is List
        ? (result['missing'] as List).map((e) => e.toString()).toList()
        : <String>[];
    final shown = missing.isNotEmpty ? missing : keys.map((k) => k.replaceAll('_', ' ').replaceAll('.', ' ')).toList();
    final step = ListingIssues.firstStep(keys);

    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Please complete these'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('These are needed before you can submit:'),
              const SizedBox(height: 8),
              for (final s in shown) Text('• $s', style: const TextStyle(color: Colors.red)),
              if (step != null)
                const Padding(
                  padding: EdgeInsets.only(top: 12),
                  child: Text('Tap OK to go there.', style: TextStyle(fontSize: 12, color: Colors.black54)),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Cancel')),
          ElevatedButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('OK')),
        ],
      ),
    );
    if (ok != true || step == null || !mounted) return; // Cancel: isi page par raho

    ListingIssues.set(keys, missing);
    final Widget screen = switch (step) {
      'basic' => PostPropertyBasicDetailsScreen(propertyId: widget.propertyId),
      'pricing' => PostPropertyPricingScreen(propertyId: widget.propertyId),
      'attributes' => PostPropertyAttributesScreen(propertyId: widget.propertyId),
      _ => PostPropertyMediaScreen(propertyId: widget.propertyId),
    };
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => screen),
      (route) => route.isFirst,
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return Scaffold(
        appBar: AppBar(title: const Text('Description')),
        body: const Center(child: CircularProgressIndicator()),
      );
    }
    if (_loadFailed) {
      return Scaffold(
        appBar: AppBar(title: const Text('Description')),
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
              const Text('Description'),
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
              tooltip: 'Save & exit',
              onPressed: _saving ? null : _onExitPressed,
            ),
          ],
        ),
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            TextField(
              controller: _desc,
              maxLines: 8,
              decoration: const InputDecoration(
                hintText:
                    "Add any extra details about the property (anything you'd like buyers/tenants to know)",
                border: OutlineInputBorder(),
                alignLabelWithHint: true,
              ),
            ),
            const SizedBox(height: 24),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(onPressed: _saving ? null : _goBack, child: const Text('Back')),
                ),
                const SizedBox(width: 12),
                Expanded(
                  flex: 2,
                  child: ElevatedButton(
                    onPressed: _saving ? null : _submit,
                    style: ElevatedButton.styleFrom(padding: const EdgeInsets.all(14)),
                    child: _saving
                        ? const SizedBox(
                            height: 20, width: 20, child: CircularProgressIndicator(strokeWidth: 2))
                        : Text(_isStaff ? 'Save (admin)' : 'Submit for Review'),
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