import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

class OrderDetailsScreen extends StatefulWidget {
  final int orderId;
  final String? orderNumber;

  // ✅ Added: pass from TabOrdersPage
  final String? apiBaseUrl;
  final String? authToken;

  const OrderDetailsScreen({
    super.key,
    required this.orderId,
    this.orderNumber,
    this.apiBaseUrl,
    this.authToken,
  });

  @override
  State<OrderDetailsScreen> createState() => _OrderDetailsScreenState();
}

class _OrderDetailsScreenState extends State<OrderDetailsScreen> {
  bool _loading = true;
  String? _error;

  Map<String, dynamic>? _order; // backend "order" object
  List<Map<String, dynamic>> _items = const [];

  @override
  void initState() {
    super.initState();
    _fetchOrder();
  }

  Future<void> _fetchOrder() async {
    setState(() {
      _loading = true;
      _error = null;
    });

    final base = widget.apiBaseUrl;
    final token = widget.authToken;

    if (base == null || base.isEmpty || token == null || token.isEmpty) {
      setState(() {
        _loading = false;
        _error = 'Missing apiBaseUrl/authToken. Pass them from TabOrdersPage.';
      });
      return;
    }

    final uri = Uri.parse('$base/orders/${widget.orderId}');

    try {
      final res = await http.get(
        uri,
        headers: {
          'Accept': 'application/json',
          'Authorization': 'Bearer $token',
        },
      );

      if (res.statusCode < 200 || res.statusCode >= 300) {
        setState(() {
          _loading = false;
          _error = 'Failed (${res.statusCode}): ${res.body}';
        });
        return;
      }

      final decoded = jsonDecode(res.body);
      if (decoded is! Map<String, dynamic> ||
          decoded['order'] is! Map<String, dynamic>) {
        setState(() {
          _loading = false;
          _error = 'Unexpected JSON shape. Expected { order: {...} }.';
        });
        return;
      }

      final order = decoded['order'] as Map<String, dynamic>;
      final itemsRaw = (order['items'] is List) ? (order['items'] as List) : [];

      debugPrint('ORDER keys: ${order.keys}');
      debugPrint('ORDER nagar: ${order['nagar']}');
      debugPrint('ORDER address: ${order['address']}');
      debugPrint('ORDER meta: ${order['meta']}');

      setState(() {
        _order = order;
        _items = itemsRaw
            .whereType<Map>()
            .map((e) => e.map((k, v) => MapEntry(k.toString(), v)))
            .toList();
        _loading = false;
      });
    } catch (e) {
      setState(() {
        _loading = false;
        _error = 'Error: $e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final orderNo = (_order?['number'] as String?) ?? widget.orderNumber ?? '#';
    final status = (_order?['status'] as String?) ?? 'pending';

    final total = _asDouble(_order?['total']);
    final currency = (_order?['currency'] as String?) ?? 'INR';

    return Material(
      color: Colors.transparent,
      child: Container(
        color: const Color(0xFFF8F5F0),
        child: Column(
          children: [
            // _buildTopHeader(
            //   context: context,
            //   orderNo: orderNo,
            //   total: total,
            //   currency: currency,
            //   status: status,
            // ),

            // const Divider(height: 1),
            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : (_error != null)
                  ? _buildError()
                  : _buildBody(orderNo: orderNo),
            ),
          ],
        ),
      ),
    );
  }

  // Widget _buildTopHeader({
  //   required BuildContext context,
  //   required String orderNo,
  //   required double total,
  //   required String currency,
  //   required String status,
  // }) {
  //   return Container(
  //     padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
  //     color: Colors.white.withOpacity(0.6),
  //     child: Row(
  //       crossAxisAlignment: CrossAxisAlignment.start,
  //       children: [
  //         IconButton(
  //           onPressed: () => Navigator.of(context).pop(),
  //           icon: const Icon(Icons.arrow_back),
  //         ),
  //         const SizedBox(width: 6),
  //         Expanded(
  //           child: Column(
  //             crossAxisAlignment: CrossAxisAlignment.start,
  //             children: [
  //               Text(
  //                 orderNo,
  //                 style: const TextStyle(
  //                   fontSize: 18,
  //                   fontWeight: FontWeight.w700,
  //                 ),
  //               ),
  //               const SizedBox(height: 4),
  //               Text(
  //                 _formatMoney(total, currency),
  //                 style: const TextStyle(
  //                   fontSize: 16,
  //                   fontWeight: FontWeight.w600,
  //                 ),
  //               ),
  //             ],
  //           ),
  //         ),
  //         _StatusChip(status: status),
  //       ],
  //     ),
  //   );
  // }

  Widget _buildBody({required String orderNo}) {
    final createdAt = (_order?['created_at'] as String?);
    final itemCount = (_order?['item_count'] as num?)?.toInt();
    final payment =
        (_order?['financial_status_label'] as String?) ??
        (_order?['financial_status'] as String?);
    final fulfillment =
        (_order?['fulfillment_status_label'] as String?) ??
        (_order?['fulfillment_status'] as String?);

    final String? nagar =
        (_order?['nagar'] as String?) ??
        (_metaMap(_order?['meta'])?['nagar'] as String?);

    final deliveryMethod = _firstShippingTitle(_order?['shipping_methods']);

    final String? address =
        (_order?['address'] as String?) ??
        (_metaMap(_order?['meta'])?['address'] as String?);

    final String shippingAddress =
        (address != null && address.trim().isNotEmpty)
        ? address.trim()
        : (nagar ?? '-');

    final subtotal = (_order?['subtotal'] as num?)?.toDouble() ?? 0.0;
    final discount = (_order?['discount'] as num?)?.toDouble() ?? 0.0;
    final shipping = (_order?['shipping_price'] as num?)?.toDouble() ?? 0.0;
    final tax = (_order?['tax'] as num?)?.toDouble() ?? 0.0;
    final total = (_order?['total'] as num?)?.toDouble() ?? 0.0;

    final isCancelled =
        (_order?['cancelled'] == true) ||
        ((_order?['status'] as String?) == 'cancelled');

    final cancelledAt = (_order?['cancelled_at'] as String?);
    final cancelReason = (_order?['cancel_reason_label'] as String?);

    // ✅ Order Details Header (NEW)
    Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        boxShadow: const [
          BoxShadow(
            blurRadius: 10,
            offset: Offset(0, 4),
            color: Color(0x14000000),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Order details',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 8),

          Text(
            'Order number: ${orderNo.replaceAll('#', '')}',
            style: const TextStyle(fontSize: 14),
          ),

          const SizedBox(height: 4),

          Text(
            'Placed: ${createdAt ?? '-'}',
            style: TextStyle(fontSize: 13, color: Colors.grey[700]),
          ),
        ],
      ),
    );

    const SizedBox(height: 12);

    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 16),
      children: [
        // ✅ Detailed Order Summary Card (Rows A+B+C)
        _buildSummaryCard(
          createdAt: createdAt,
          itemCount: itemCount,
          payment: payment,
          fulfillment: fulfillment,
          shippingAddress: shippingAddress, // ✅ ADD THIS
          deliveryMethod: deliveryMethod,
          isCancelled: isCancelled,
          cancelledAt: cancelledAt,
          cancelReason: cancelReason,
        ),

        // ✅ Delivery Address (from order metafields)
        if (address != null && address.trim().isNotEmpty) ...[
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(14),
              boxShadow: const [
                BoxShadow(
                  blurRadius: 10,
                  offset: Offset(0, 4),
                  color: Color(0x14000000),
                ),
              ],
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Delivery Address',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 6),
                Text(
                  address,
                  style: TextStyle(fontSize: 13, color: Colors.grey[700]),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
        ],

        // ✅ Bill Details
        _buildBillCard(
          subtotal: subtotal,
          discount: discount,
          shipping: shipping,
          tax: tax,
          total: total,
        ),
        const SizedBox(height: 12),

        const SizedBox(height: 10),

        // Items header
        const Text(
          'Items',
          style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 6),

        // Items list
        ..._items.map(_buildItemRow),
      ],
    );
  }

  Widget _buildSummaryCard({
    required String? createdAt,
    required int? itemCount,
    required String? payment,
    required String? fulfillment,
    required String shippingAddress,
    required String? deliveryMethod,
    required bool isCancelled,
    required String? cancelledAt,
    required String? cancelReason,
  }) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        boxShadow: const [
          BoxShadow(
            blurRadius: 10,
            offset: Offset(0, 4),
            color: Color(0x14000000),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Row A: date/time (left) — (Total is already in top header)
          Row(
            children: [
              const Icon(Icons.event, size: 16),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  createdAt ?? '-',
                  style: const TextStyle(fontSize: 13),
                ),
              ),
            ],
          ),

          const SizedBox(height: 10),

          // Row B: items + payment + fulfillment
          Wrap(
            spacing: 10,
            runSpacing: 8,
            children: [
              _pill('Items', itemCount != null ? '$itemCount' : '-'),
              _pill('Payment', payment ?? '-'),
              _pill('Fulfillment', fulfillment ?? '-'),
            ],
          ),

          const SizedBox(height: 10),

          // Row C: nagar + delivery method
          Wrap(
            spacing: 10,
            runSpacing: 8,
            children: [
              _pill(
                'Shipping Address',
                shippingAddress.isNotEmpty ? shippingAddress : '-',
              ),
              _pill(
                'Delivery',
                (deliveryMethod != null && deliveryMethod.isNotEmpty)
                    ? deliveryMethod
                    : '-',
              ),
            ],
          ),

          // Cancel block (only when cancelled)
          if (isCancelled) ...[
            const SizedBox(height: 12),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: const Color(0xFFFFF0F0),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: const Color(0x33FF0000)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Cancelled',
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      color: Color(0xFFB00020),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'When: ${cancelledAt ?? '-'}',
                    style: const TextStyle(fontSize: 13),
                  ),
                  Text(
                    'Reason: ${cancelReason ?? '-'}',
                    style: const TextStyle(fontSize: 13),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildBillCard({
    required double subtotal,
    required double discount,
    required double shipping,
    required double tax,
    required double total,
  }) {
    Widget row(String label, double value, {bool bold = false}) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          children: [
            Expanded(
              child: Text(
                label,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: bold ? FontWeight.w700 : FontWeight.w500,
                  color: Colors.grey[800],
                ),
              ),
            ),
            Text(
              '₹${value.toStringAsFixed(2)}',
              style: TextStyle(
                fontSize: 13,
                fontWeight: bold ? FontWeight.w800 : FontWeight.w600,
              ),
            ),
          ],
        ),
      );
    }

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        boxShadow: const [
          BoxShadow(
            blurRadius: 10,
            offset: Offset(0, 4),
            color: Color(0x14000000),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Bill Details',
            style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 6),
          row('Subtotal', subtotal),
          row('Discount', discount),
          row('Shipping', shipping),
          row('Tax', tax),
          const Divider(height: 16),
          row('Total', total, bold: true),
        ],
      ),
    );
  }

  Widget _pill(String label, String value) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: const Color(0xFFF3F4F6),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        '$label: $value',
        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
      ),
    );
  }

  Widget _buildItemRow(Map<String, dynamic> item) {
    final title = (item['title'] as String?) ?? '';
    final variant = (item['variant'] as String?) ?? '';
    final qty = (item['quantity'] as num?)?.toInt() ?? 1;
    final unitPrice = _asDouble(item['unit_price']);
    final lineTotal = _asDouble(item['line_total']);
    final imageUrl = (item['image_url'] as String?) ?? '';

    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 0, vertical: 2),
      leading: _image(imageUrl),
      title: Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
      subtitle: Text(variant, style: TextStyle(color: Colors.grey[700])),
      trailing: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Text(
            '₹${lineTotal.toStringAsFixed(2)}',
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 2),
          Text(
            '₹${unitPrice.toStringAsFixed(2)} × $qty',
            style: TextStyle(fontSize: 12, color: Colors.grey[700]),
          ),
        ],
      ),
    );
  }

  Widget _buildError() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              _error ?? 'Error',
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.red),
            ),
            const SizedBox(height: 12),
            ElevatedButton(onPressed: _fetchOrder, child: const Text('Retry')),
          ],
        ),
      ),
    );
  }

  Widget _image(String url) {
    if (url.isEmpty) {
      return Container(
        width: 42,
        height: 42,
        decoration: BoxDecoration(
          color: Colors.grey[300],
          borderRadius: BorderRadius.circular(12),
        ),
        child: const Icon(Icons.shopping_bag_outlined, size: 20),
      );
    }

    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: Image.network(
        url,
        width: 42,
        height: 42,
        fit: BoxFit.cover,
        errorBuilder: (_, __, ___) => Container(
          width: 42,
          height: 42,
          color: Colors.grey[300],
          child: const Icon(Icons.shopping_bag_outlined, size: 20),
        ),
      ),
    );
  }

  double _asDouble(dynamic v) {
    if (v == null) return 0.0;
    if (v is num) return v.toDouble();
    if (v is String) return double.tryParse(v) ?? 0.0;
    return 0.0;
  }

  String _formatMoney(double amount, String currency) {
    // Keep it simple (₹) because your UI uses ₹ already
    return '₹${amount.toStringAsFixed(2)}';
  }

  Map<String, dynamic>? _metaMap(dynamic meta) {
    if (meta == null) return null;
    if (meta is Map<String, dynamic>) return meta;
    if (meta is String) {
      final decoded = jsonDecode(meta);
      if (decoded is Map<String, dynamic>) return decoded;
    }
    return null;
  }

  String? _firstShippingTitle(dynamic shippingMethods) {
    if (shippingMethods == null) return null;

    // backend returns decoded array or null
    if (shippingMethods is List && shippingMethods.isNotEmpty) {
      final first = shippingMethods.first;
      if (first is Map) {
        return (first['title'] as String?) ??
            (first['code'] as String?) ??
            null;
      }
    }

    // if it's a JSON string
    if (shippingMethods is String) {
      try {
        final decoded = jsonDecode(shippingMethods);
        if (decoded is List && decoded.isNotEmpty && decoded.first is Map) {
          final first = decoded.first as Map;
          return (first['title'] as String?) ??
              (first['code'] as String?) ??
              null;
        }
      } catch (_) {}
    }

    return null;
  }
}

class _StatusChip extends StatelessWidget {
  final String status;

  const _StatusChip({required this.status});

  @override
  Widget build(BuildContext context) {
    final s = status.toLowerCase().trim();
    final label = _label(s);
    final color = _color(s);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: color),
        color: color.withOpacity(0.08),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: color,
          fontWeight: FontWeight.w700,
          fontSize: 12,
        ),
      ),
    );
  }

  String _label(String s) {
    switch (s) {
      case 'pending':
        return 'Pending';
      case 'confirmed':
        return 'Confirmed';
      case 'fulfilled':
        return 'Fulfilled';
      case 'cancelled':
        return 'Cancelled';
      default:
        return s.isEmpty ? '-' : s[0].toUpperCase() + s.substring(1);
    }
  }

  Color _color(String s) {
    switch (s) {
      case 'pending':
        return Colors.orange;
      case 'confirmed':
        return Colors.blueGrey;
      case 'fulfilled':
        return Colors.green;
      case 'cancelled':
        return Colors.red;
      default:
        return Colors.grey;
    }
  }
}
