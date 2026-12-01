import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/unit_row.dart';

/// Nayi (abhi server par na gayi) units phone mein bachati hai, taaki app band ho to bhi na jaayein.
class UnitRowStore {
  static String _key(int projectId) => 'project_units_draft_$projectId';

  static Future<void> save(int projectId, List<UnitRow> rows) async {
    final prefs = await SharedPreferences.getInstance();
    if (rows.isEmpty) {
      await prefs.remove(_key(projectId));
    } else {
      await prefs.setString(_key(projectId), jsonEncode(rows.map((r) => r.toStore()).toList()));
    }
  }

  static Future<List<UnitRow>> load(int projectId) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_key(projectId));
      if (raw == null) return [];
      return (jsonDecode(raw) as List<dynamic>)
          .whereType<Map>()
          .map((m) => UnitRow.fromStore(Map<String, dynamic>.from(m)))
          .toList();
    } catch (_) {
      return [];
    }
  }

  static Future<void> clear(int projectId) => save(projectId, []);
}