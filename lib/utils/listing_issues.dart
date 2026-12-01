import 'package:flutter/material.dart';

/// Submit par backend jo "ye bhara nahi hai" batata hai, wo yahan rakhte hain.
/// Jo step khulta hai, wo isse apni galat fields laal dikhata hai.
class ListingIssues {
  static final Map<String, String> _labels = {};

  static void set(List<String> keys, List<String> labels) {
    _labels.clear();
    for (var i = 0; i < keys.length; i++) {
      _labels[keys[i]] = keys.length == labels.length
          ? labels[i]
          : keys[i].replaceAll('_', ' ').replaceAll('.', ' ');
    }
  }

  static bool get active => _labels.isNotEmpty;
  static bool has(String key) => _labels.containsKey(key);
  static bool hasWhere(bool Function(String key) test) => _labels.keys.any(test);
  static List<String> labelsWhere(bool Function(String key) test) =>
      [for (final e in _labels.entries) if (test(e.key)) e.value];
  static void clearWhere(bool Function(String key) test) => _labels.removeWhere((k, v) => test(k));
  static void clear() => _labels.clear();

  // kaun si key kis wizard step par theek hoti hai
  static bool isBasic(String k) => k == 'title' || k == 'locality';
  static bool isPricing(String k) =>
      k == 'rent_amount' ||
      k == 'total_price' ||
      k == 'fixed_period_windows' ||
      k.startsWith('lease') ||
      k.startsWith('booking_rates') ||
      k.startsWith('room_types');
  static bool isAttribute(String k) => k.startsWith('attributes.');
  static bool isMedia(String k) => k == 'media';

  /// Pehle wala step jahan problem hai: 'basic' | 'pricing' | 'attributes' | 'media' | null
  static String? firstStep(Iterable<String> keys) {
    final list = keys.toList();
    if (list.any(isBasic)) return 'basic';
    if (list.any(isPricing)) return 'pricing';
    if (list.any(isAttribute)) return 'attributes';
    if (list.any(isMedia)) return 'media';
    return null;
  }
}

/// Screen ke upar laal box: "Please fix: ..."
class IssueBanner extends StatelessWidget {
  final bool Function(String key) match;
  const IssueBanner({super.key, required this.match});

  @override
  Widget build(BuildContext context) {
    final items = ListingIssues.labelsWhere(match);
    if (items.isEmpty) return const SizedBox.shrink();
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFFFDECEA),
        border: Border.all(color: Colors.red),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Please fix these before submitting:',
              style: TextStyle(color: Colors.red, fontWeight: FontWeight.bold, fontSize: 13)),
          const SizedBox(height: 4),
          for (final i in items) Text('• $i', style: const TextStyle(color: Colors.red, fontSize: 13)),
        ],
      ),
    );
  }
}