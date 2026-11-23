import 'dart:convert';
import 'api_service.dart';

/// /api/catalog/ : categories, property_types (purposes, structure, sub_types, booking_types ...)
/// Data Map ki tarah hi rakha hai, taaki admin naye options jode to app ko badalna na pade.
class CatalogService {
  static Map<String, dynamic>? _cache;
  static String? _etag;

  static Future<Map<String, dynamic>> fetch({bool force = false}) async {
    final headers = <String, String>{};
    if (!force && _cache != null && _etag != null) {
      headers['If-None-Match'] = _etag!;
    }
    try {
      final res = await ApiService.getWithRetry(
        Uri.parse('${ApiService.baseUrl}/catalog/'),
        headers: headers,
      );
      if (res.statusCode == 304 && _cache != null) return _cache!;
      if (res.statusCode == 200) {
        _cache = jsonDecode(res.body) as Map<String, dynamic>;
        _etag = res.headers['etag'];
        return _cache!;
      }
    } catch (_) {
      if (_cache != null) return _cache!; // net na ho to purana catalog chalega
      rethrow;
    }
    if (_cache != null) return _cache!;
    throw Exception('Could not load the catalog.');
  }

  /// Sirf active rows, label ke saath, "order" ke hisaab se (website ke activeOptions jaisa)
  static List<Map<String, dynamic>> activeOptions(dynamic list) {
    final rows = (list as List<dynamic>? ?? [])
        .map((e) => Map<String, dynamic>.from(e as Map))
        .where((o) => o['active'] != false)
        .map((o) => {...o, 'label': (o['label'] ?? o['code'] ?? '').toString()})
        .toList();
    rows.sort((a, b) => ((a['order'] ?? 0) as num).compareTo((b['order'] ?? 0) as num));
    return rows;
}
}