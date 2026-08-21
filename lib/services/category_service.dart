import 'dart:convert';
import 'package:http/http.dart' as http;
import '../config/api_config.dart';

class CategoryService {
  static Future<List<dynamic>> loadCategory({
    required String category,
    int zoneId = 1,
  }) async {
    final uri = Uri.parse(
      '$kApiBase/mobile/category?zone_id=$zoneId&category=${Uri.encodeComponent(category)}',
    );

    final res = await http.get(uri, headers: {'Accept': 'application/json'});

    if (res.statusCode != 200) {
      throw Exception('Failed to load category products');
    }

    final data = jsonDecode(res.body);
    return data['products'] ?? [];
  }
}
