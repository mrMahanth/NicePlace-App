import 'dart:convert';
import 'package:http/http.dart' as http;
import 'api_service.dart';

class ProjectUnitsService {
  /// Saari nayi units ek saath: ya sab banti hain ya koi nahi ("Row 3: ..." error).
  /// Same requestId se dobara bhejne par server wahi units lautata hai (duplicate nahi banti).
  static Future<Map<String, dynamic>> bulkCreate(
    int projectId,
    List<Map<String, dynamic>> units,
    String requestId,
  ) async {
    try {
      final response = await ApiService.authorizedRequest((token) {
        return http
            .post(
              Uri.parse("${ApiService.baseUrl}/projects/$projectId/bulk_create_units/"),
              headers: {
                "Content-Type": "application/json",
                "Authorization": "Bearer $token",
              },
              body: jsonEncode({'client_request_id': requestId, 'units': units}),
            )
            .timeout(const Duration(seconds: 120));
      });
      if (response.statusCode == 200 || response.statusCode == 201) {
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