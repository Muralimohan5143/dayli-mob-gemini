import 'dart:convert';
import 'package:http/http.dart' as http;

class HomeFoodApi {
  final String apiBaseUrl;
  final String authToken;

  final http.Client _client;

  HomeFoodApi({
    required this.apiBaseUrl,
    required this.authToken,
    http.Client? client,
  }) : _client = client ?? http.Client();

  Map<String, String> get _headers {
    final h = <String, String>{
      'Accept': 'application/json',
      'Content-Type': 'application/json',
    };

    if (authToken.trim().isNotEmpty) {
      h['Authorization'] = 'Bearer $authToken';
    }

    return h;
  }

  String _u(String path) {
    var base = apiBaseUrl.endsWith('/')
        ? apiBaseUrl.substring(0, apiBaseUrl.length - 1)
        : apiBaseUrl;

    if (!base.endsWith('/api')) {
      base = '$base/api';
    }

    final p = path.startsWith('/') ? path : '/$path';
    return '$base$p';
  }

  Future<List<dynamic>> getTodayMenus() async {
    final uri = Uri.parse(_u('food-menus'));

    final res = await _client.get(uri, headers: _headers);

    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw Exception(
        'Failed to load food menus (${res.statusCode}) ${res.body}',
      );
    }

    final data = jsonDecode(res.body);

    if (data is Map && data['data'] is Map && data['data']['data'] is List) {
      return data['data']['data'] as List;
    }

    if (data is Map && data['data'] is List) {
      return data['data'] as List;
    }

    return [];
  }

  Future<void> uploadMenu({
    required String menuDate,
    required String mealType,
    required String title,
    required String description,
    required double price,
    required bool isVeg,
    required int availableQty,
  }) async {
    final uri = Uri.parse(_u('food-menus'));

    final body = jsonEncode({
      'menu_date': menuDate,
      'meal_type': mealType,
      'title': title,
      'description': description,
      'price': price,
      'is_veg': isVeg,
      'available_qty': availableQty,
    });

    final res = await _client.post(uri, headers: _headers, body: body);

    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw Exception('Upload menu failed (${res.statusCode}) ${res.body}');
    }
  }

  Future<List<dynamic>> getRegimens() async {
    final uri = Uri.parse(_u('food-regimens'));

    final res = await _client.get(uri, headers: _headers);

    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw Exception(
        'Failed to load food regimen (${res.statusCode}) ${res.body}',
      );
    }

    final data = jsonDecode(res.body);

    if (data is Map && data['data'] is List) {
      return data['data'] as List;
    }

    return [];
  }

  Future<void> saveRegimen({
    required String dayOfWeek,
    required String mealType,
    required String preference,
    String? notes,
  }) async {
    final uri = Uri.parse(_u('food-regimens'));

    final body = jsonEncode({
      'day_of_week': dayOfWeek,
      'meal_type': mealType,
      'preference': preference,
      'notes': notes,
      'is_active': true,
    });

    final res = await _client.post(uri, headers: _headers, body: body);

    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw Exception('Save regimen failed (${res.statusCode}) ${res.body}');
    }
  }
}
