import 'dart:convert';
import 'package:flutter/material.dart';

/// Backend ka kaisa bhi error ek padhne layak line mein badalta hai
/// (website ke collectErrors jaisa) aur popup mein OK ke saath dikhata hai.
class ApiError {
  static const String fallback = 'Something went wrong. Please try again.';

  static String fromBody(dynamic body) {
    if (body == null) return fallback;
    dynamic data = body;
    if (body is String) {
      try {
        data = jsonDecode(body);
      } catch (_) {
        return fallback; // HTML / 500 page jaisa kuch aaya
      }
    }
    if (data is Map && data['error'] != null) return data['error'].toString();
    final parts = <String>[];
    void walk(dynamic v, String key) {
      if (v is List) {
        for (final x in v) {
          walk(x, key);
        }
      } else if (v is Map) {
        v.forEach((k, x) => walk(x, k.toString()));
      } else if (v != null && v.toString().isNotEmpty) {
        parts.add(key.isEmpty ? v.toString() : '$key: $v');
      }
    }
    walk(data, '');
    return parts.isEmpty ? fallback : parts.join(' ');
  }

  static Future<void> show(BuildContext context, String message) {
    return showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        content: Text(message),
        actions: [
          ElevatedButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('OK'),
          ),
        ],
      ),
    );
  }
}