import 'dart:convert';
import 'package:http/http.dart' as http;
import '../config/api_config.dart';

class ShopifyCartApi {
  static const int testUserId = 11343;

  static Future<Map<String, dynamic>> addToCart({
    required dynamic item,
    int qty = 1,
  }) async {
    final res = await http.post(
      Uri.parse('$kApiBase/mobile/cart/add'),
      headers: {
        'Accept': 'application/json',
        'Content-Type': 'application/json',
      },
      body: jsonEncode({
        'user_id': testUserId,
        'product_id': item.productId,
        'variant_id': item.variantId,
        'title': item.name,
        'variant_title': item.unit,
        'qty': qty,
        'unit_price': _priceToDouble(item.price),
      }),
    );

    return _decode(res);
  }

  static Future<Map<String, dynamic>> getCart() async {
    final res = await http.get(
      Uri.parse('$kApiBase/mobile/cart?user_id=$testUserId'),
      headers: {'Accept': 'application/json'},
    );

    return _decode(res);
  }

  static Future<Map<String, dynamic>> updateQty({
    required int lineId,
    required int qty,
  }) async {
    final res = await http.post(
      Uri.parse('$kApiBase/mobile/cart/update-qty'),
      headers: {
        'Accept': 'application/json',
        'Content-Type': 'application/json',
      },
      body: jsonEncode({'user_id': testUserId, 'line_id': lineId, 'qty': qty}),
    );

    return _decode(res);
  }

  static Future<String> checkout() async {
    final res = await http.post(
      Uri.parse('$kApiBase/mobile/cart/checkout'),
      headers: {
        'Accept': 'application/json',
        'Content-Type': 'application/json',
      },
      body: jsonEncode({'user_id': testUserId}),
    );

    final data = _decode(res);
    final checkoutUrl = data['checkout_url'];

    if (checkoutUrl == null || checkoutUrl.toString().isEmpty) {
      throw Exception('checkout_url missing');
    }

    return checkoutUrl.toString();
  }

  static Future<Map<String, dynamic>> latestShopifyOrder() async {
    final res = await http.get(
      Uri.parse(
        '$kApiBase/mobile/shopify-cart/latest-order?user_id=$testUserId',
      ),
      headers: {'Accept': 'application/json'},
    );

    return _decode(res);
  }

  static Map<String, dynamic> _decode(http.Response res) {
    final data = jsonDecode(res.body) as Map<String, dynamic>;

    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw Exception(data['message'] ?? res.body);
    }

    return data;
  }

  static double _priceToDouble(String price) {
    return double.tryParse(
          price.replaceAll('₹', '').replaceAll(',', '').trim(),
        ) ??
        0;
  }
}
