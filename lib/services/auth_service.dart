import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

Future<void> logoutUser() async {
  final prefs = await SharedPreferences.getInstance();
  final token = prefs.getString('auth_token');

  if (token != null) {
    try {
      await http.post(
        Uri.parse('https://api.dayli.in/api/logout'),
        headers: {
          'Authorization': 'Bearer $token',
          'Accept': 'application/json',
        },
      );
    } catch (e) {
      // ignore API failure, still logout locally
    }
  }

  // clear token
  await prefs.remove('auth_token');
}
