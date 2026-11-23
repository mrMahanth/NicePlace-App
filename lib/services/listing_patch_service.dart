import 'dart:convert';
import 'package:http/http.dart' as http;
import 'api_service.dart';

/// Draft/listing par chhota PATCH (sirf wahi fields jo bheje).
class ListingPatchService {
  static Future<Map<String, dynamic>> patch(int propertyId, Map<String, dynamic> body) async {
    try {
      final response = await ApiService.authorizedRequest((token) {
        return http
            .patch(
              Uri.parse("${ApiService.baseUrl}/properties/$propertyId/"),
              headers: {
                "Content-Type": "application/json",
                "Authorization": "Bearer $token",
              },
              body: jsonEncode(body),
            )
            .timeout(const Duration(seconds: 30));
      });
      if (response.statusCode == 200) {
        return {"success": true, "data": jsonDecode(response.body)};
      }
      return {"success": false, "error": response.body};
    } catch (e) {
      return {
        "success": false,
        "error": jsonEncode({"error": "Network problem. Please check your internet and try again."}),
      };
    }
  }

  /// Autosaver ke liye: fail hone par error throw karta hai
  static Future<void> patchOrThrow(int propertyId, Map<String, dynamic> body) async {
    final result = await patch(propertyId, body);
    if (result["success"] != true) {
      throw Exception(result["error"]);
    }
  }
}