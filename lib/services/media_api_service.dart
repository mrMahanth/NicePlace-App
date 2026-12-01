import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart';
import 'api_service.dart';

/// Photo/video ki generic API calls: property, project aur room, sab ke liye ek hi tarika.
/// basePath jaise '/properties/12', action jaise 'upload_image'.
class MediaApiService {
  static bool _ok(http.Response r) => r.statusCode == 200 || r.statusCode == 201;

  // File ka type hum khud batate hain (kuch phones bina .jpg ke naam ki file deti hain)
  static MediaType _imageType(String path) {
    final lower = path.toLowerCase();
    if (lower.endsWith('.png')) return MediaType('image', 'png');
    if (lower.endsWith('.webp')) return MediaType('image', 'webp');
    if (lower.endsWith('.gif')) return MediaType('image', 'gif');
    return MediaType('image', 'jpeg');
  }

  static String _fileName(String path) {
    final base = path.split(RegExp(r'[\\/]')).last;
    return base.contains('.') ? base : '$base.jpg';
  }

  static Future<Map<String, dynamic>> upload({
    required String basePath,
    required String action,
    required String filePath,
    Map<String, dynamic> extraFields = const {},
  }) async {
    try {
      final response = await ApiService.authorizedRequest((token) async {
        final request = http.MultipartRequest(
          'POST',
          Uri.parse('${ApiService.baseUrl}$basePath/$action/'),
        );
        request.headers['Authorization'] = 'Bearer $token';
        extraFields.forEach((k, v) {
          if (v != null) request.fields[k] = v.toString();
        });
        request.files.add(await http.MultipartFile.fromPath(
          'file',
          filePath,
          filename: _fileName(filePath),
          contentType: _imageType(filePath),
        ));
        final streamed = await request.send().timeout(const Duration(seconds: 120));
        return http.Response.fromStream(streamed);
      });
      if (_ok(response)) return {'success': true};
      return {'success': false, 'error': response.body};
    } catch (e) {
      return _network();
    }
  }

  static Future<Map<String, dynamic>> postJson({
    required String basePath,
    required String action,
    required Map<String, dynamic> body,
  }) async {
    try {
      final response = await ApiService.authorizedRequest((token) {
        return http
            .post(
              Uri.parse('${ApiService.baseUrl}$basePath/$action/'),
              headers: {
                'Content-Type': 'application/json',
                'Authorization': 'Bearer $token',
              },
              body: jsonEncode(body),
            )
            .timeout(const Duration(seconds: 30));
      });
      if (_ok(response)) return {'success': true};
      return {'success': false, 'error': response.body};
    } catch (e) {
      return _network();
    }
  }

  static Map<String, dynamic> _network() => {
        'success': false,
        'error': jsonEncode({'error': 'Network problem. Please check your internet and try again.'}),
      };
}