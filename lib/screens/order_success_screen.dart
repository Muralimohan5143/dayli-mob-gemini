import 'package:flutter/material.dart';

class OrderSuccessScreen extends StatelessWidget {
  final Map<String, dynamic> order;
  final List<dynamic> items;

  const OrderSuccessScreen({
    super.key,
    required this.order,
    required this.items,
  });

  @override
  Widget build(BuildContext context) {
    final orderName =
        order['shopify_name'] ?? order['name'] ?? '#${order['id']}';
    final total = order['total'] ?? order['current_total'] ?? 0;

    return Scaffold(
      backgroundColor: const Color(0xFFFFFBF6),
      appBar: AppBar(
        title: const Text('Order Success'),
        backgroundColor: Colors.white,
        foregroundColor: Colors.black,
      ),
      body: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          children: [
            const Icon(Icons.check_circle, color: Colors.green, size: 80),
            const SizedBox(height: 16),
            const Text(
              'Order placed successfully!',
              style: TextStyle(fontSize: 22, fontWeight: FontWeight.w900),
            ),
            const SizedBox(height: 8),
            Text('Order: $orderName'),
            const SizedBox(height: 8),
            Text(
              'Total ₹$total',
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 20),
            Expanded(
              child: ListView.builder(
                itemCount: items.length,
                itemBuilder: (_, i) {
                  final item = Map<String, dynamic>.from(items[i]);
                  return ListTile(
                    title: Text(item['title'] ?? 'Product'),
                    subtitle: Text('Qty: ${item['quantity']}'),
                    trailing: Text('₹${item['line_total']}'),
                  );
                },
              ),
            ),
            ElevatedButton(
              onPressed: () {
                Navigator.pop(context);
              },
              child: const Text('Back to Dayli'),
            ),
          ],
        ),
      ),
    );
  }
}
