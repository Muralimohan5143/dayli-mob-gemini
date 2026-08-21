import 'package:flutter/material.dart';
import 'dart:convert';
import 'package:http/http.dart' as http;

class FoodOrderSummaryScreen extends StatefulWidget {
  final String apiBaseUrl;
  final String authToken;
  final Map<String, dynamic> menuItem;

  const FoodOrderSummaryScreen({
    super.key,
    required this.apiBaseUrl,
    required this.authToken,
    required this.menuItem,
  });

  @override
  State<FoodOrderSummaryScreen> createState() => _FoodOrderSummaryScreenState();
}

class _FoodOrderSummaryScreenState extends State<FoodOrderSummaryScreen> {
  int _qty = 1;
  bool _placingOrder = false;

  double get _price {
    final value = widget.menuItem['price'];
    if (value == null) return 0;
    return double.tryParse(value.toString()) ?? 0;
  }

  double get _total => _price * _qty;

  void _increaseQty() {
    final availableQty =
        int.tryParse(widget.menuItem['available_qty'].toString()) ?? 0;

    if (_qty < availableQty) {
      setState(() => _qty++);
    }
  }

  void _decreaseQty() {
    if (_qty > 1) {
      setState(() => _qty--);
    }
  }

  Future<void> _placeOrder() async {
    setState(() => _placingOrder = true);

    try {
      final response = await http.post(
        Uri.parse('${widget.apiBaseUrl}/home-food/orders'),
        headers: {
          'Accept': 'application/json',
          'Authorization': 'Bearer ${widget.authToken}',
          'Content-Type': 'application/json',
        },
        body: jsonEncode({'food_menu_id': widget.menuItem['id'], 'qty': _qty}),
      );

      final data = jsonDecode(response.body);

      if (!mounted) return;

      if (response.statusCode == 200) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(data['message'] ?? 'Order placed successfully'),
          ),
        );

        Navigator.pop(context);
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(data['message'] ?? 'Failed to place order')),
        );
      }
    } catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Error: $e')));
    }

    if (mounted) {
      setState(() => _placingOrder = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.menuItem;

    return Scaffold(
      backgroundColor: const Color(0xFFFFF8F3),
      appBar: AppBar(
        title: const Text('Order Summary'),
        backgroundColor: const Color(0xFFFFDDBA),
        foregroundColor: const Color(0xFF2D2420),
        elevation: 0,
      ),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                color: const Color(0xFFFFEFE4),
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: const Color(0xFFEAD9CC)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    item['chef']?['name'] ?? '',
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF6B5B52),
                    ),
                  ),

                  const SizedBox(height: 6),

                  Text(
                    (item['meal_type'] ?? '').toString().toUpperCase(),
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF9A5A00),
                    ),
                  ),

                  const SizedBox(height: 14),

                  Text(
                    item['item_name'] ?? '',
                    style: const TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w800,
                      color: Color(0xFF2D2420),
                    ),
                  ),

                  const SizedBox(height: 8),

                  if ((item['description'] ?? '').toString().isNotEmpty)
                    Text(
                      item['description'],
                      style: const TextStyle(
                        fontSize: 14,
                        color: Color(0xFF6B5B52),
                      ),
                    ),

                  const SizedBox(height: 18),

                  Row(
                    children: [
                      const Text(
                        'Price',
                        style: TextStyle(
                          fontSize: 15,
                          color: Color(0xFF6B5B52),
                        ),
                      ),
                      const Spacer(),
                      Text(
                        '₹${_price.toStringAsFixed(2)}',
                        style: const TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFF2D2420),
                        ),
                      ),
                    ],
                  ),

                  const SizedBox(height: 18),

                  Row(
                    children: [
                      const Text(
                        'Quantity',
                        style: TextStyle(
                          fontSize: 15,
                          color: Color(0xFF6B5B52),
                        ),
                      ),
                      const Spacer(),
                      IconButton(
                        onPressed: _decreaseQty,
                        icon: const Icon(Icons.remove_circle_outline),
                      ),
                      Text(
                        '$_qty',
                        style: const TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      IconButton(
                        onPressed: _increaseQty,
                        icon: const Icon(Icons.add_circle_outline),
                      ),
                    ],
                  ),

                  const Divider(height: 30),

                  Row(
                    children: [
                      const Text(
                        'Total',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFF2D2420),
                        ),
                      ),
                      const Spacer(),
                      Text(
                        '₹${_total.toStringAsFixed(2)}',
                        style: const TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.w900,
                          color: Color(0xFF2D2420),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),

            const Spacer(),

            SizedBox(
              width: double.infinity,
              height: 52,
              child: ElevatedButton(
                onPressed: _placingOrder ? null : _placeOrder,
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFFFFA726),
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(18),
                  ),
                ),
                child: _placingOrder
                    ? const SizedBox(
                        height: 22,
                        width: 22,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Text(
                        'Place Order',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
