import 'dart:convert';
import 'package:http/http.dart' as http;
import 'api_service.dart';

class ListingDraftService {
  /// Logged-in user ki info (registration_verified, first_name ...). Fail ho to null.
  static Future<Map<String, dynamic>?> fetchMe() async {
    try {
      final response = await ApiService.authorizedRequest((token) {
        return http.get(
          Uri.parse("${ApiService.baseUrl}/auth/me/"),
          headers: {"Authorization": "Bearer $token"},
        );
      });
      if (response.statusCode == 200) {
        return jsonDecode(response.body) as Map<String, dynamic>;
      }
    } catch (_) {}
    return null;
  }

  static Future<Map<String, dynamic>> createProperty(Map<String, dynamic> body) =>
      _post("/properties/", body);

  static Future<Map<String, dynamic>> createProject(Map<String, dynamic> body) =>
      _post("/projects/", body);

  // 201 = naya draft bana, 200 = wahi client_request_id dobara aaya, purana draft mila
  static Future<Map<String, dynamic>> _post(String path, Map<String, dynamic> body) async {
    try {
      final response = await ApiService.authorizedRequest((token) {
        return http
            .post(
              Uri.parse("${ApiService.baseUrl}$path"),
              headers: {
                "Content-Type": "application/json",
                "Authorization": "Bearer $token",
              },
              body: jsonEncode(body),
            )
            .timeout(const Duration(seconds: 30));
      });
      if (response.statusCode == 201 || response.statusCode == 200) {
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
}