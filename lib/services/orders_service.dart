import 'dart:convert';
import 'package:http/http.dart' as http;
import '/screens/tabs/models/order.dart';

class OrdersService {
  final String baseUrl;

  OrdersService({required this.baseUrl});

  Future<List<OrderModel>> fetchMyOrders(String token) async {
    final uri = Uri.parse('$baseUrl/api/my-orders');

    final res = await http.get(
      uri,
      headers: {
        'Accept': 'application/json',
        'Authorization': 'Bearer $token', // your login token
      },
    );

    if (res.statusCode != 200) {
      throw Exception('Failed to load orders: ${res.body}');
    }

    final List<dynamic> data = json.decode(res.body) as List<dynamic>;

    return data.map((e) => OrderModel.fromJson(e as Map<String, dynamic>)).toList();
  }
}
