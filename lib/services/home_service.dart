import 'dart:convert';
import 'package:http/http.dart' as http;
import '../config/api_config.dart';

class HomeService {
  static Future<Map<String, dynamic>> loadHome() async {
    final url = '$kApiBase/mobile/home?zone_id=1';

    print('HOME API => $url');

    final res = await http.get(
      Uri.parse(url),
      headers: {'Accept': 'application/json'},
    );

    print('STATUS => ${res.statusCode}');
    // print('BODY => ${res.body}');

    if (res.statusCode != 200) {
      throw Exception('Failed to load home (${res.statusCode})');
    }

    return jsonDecode(res.body) as Map<String, dynamic>;
  }
}
