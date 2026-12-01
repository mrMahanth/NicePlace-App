import 'dart:convert';
import 'package:http/http.dart' as http;
import 'api_service.dart';

class ProjectPatchService {
  static Future<Map<String, dynamic>> patch(int projectId, Map<String, dynamic> body) async {
    try {
      final response = await ApiService.authorizedRequest((token) {
        return http
            .patch(
              Uri.parse("${ApiService.baseUrl}/projects/$projectId/"),
              headers: {
                "Content-Type": "application/json",
                "Authorization": "Bearer $token",
              },
              body: jsonEncode(body),
            )
            .timeout(const Duration(seconds: 30));
      });
      if (response.statusCode == 200) return {"success": true, "data": jsonDecode(response.body)};
      return {"success": false, "error": response.body};
    } catch (e) {
      return {
        "success": false,
        "error": jsonEncode({"error": "Network problem. Please check your internet and try again."}),
      };
    }
  }

  static Future<void> patchOrThrow(int projectId, Map<String, dynamic> body) async {
    final r = await patch(projectId, body);
    if (r["success"] != true) throw Exception(r["error"]);
  }
}