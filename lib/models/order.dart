class OrderItemModel {
  final int id;
  final String title;
  final String? variant;
  final int quantity;
  final double unitPrice;
  final double lineTotal;
  final String? imageUrl;
  final String? productUrl;

  OrderItemModel({
    required this.id,
    required this.title,
    this.variant,
    required this.quantity,
    required this.unitPrice,
    required this.lineTotal,
    this.imageUrl,
    this.productUrl,
  });

  factory OrderItemModel.fromJson(Map<String, dynamic> json) {
    return OrderItemModel(
      id: json['id'],
      title: json['title'] ?? '',
      variant: json['variant'],
      quantity: json['quantity'] ?? 0,
      unitPrice: double.tryParse(json['unit_price'].toString()) ?? 0,
      lineTotal: double.tryParse(json['line_total'].toString()) ?? 0,
      imageUrl: json['image_url'],
      productUrl: json['product_url'],
    );
  }
}

class OrderModel {
  final int id;
  final String number;
  final String status;
  final double total;
  final DateTime? createdAt;
  final List<OrderItemModel> items;

  OrderModel({
    required this.id,
    required this.number,
    required this.status,
    required this.total,
    this.createdAt,
    required this.items,
  });

  factory OrderModel.fromJson(Map<String, dynamic> json) {
    // Our API returns: { "order": { ... } }
    final order = json['order'] ?? json;

    return OrderModel(
      id: order['id'],
      number: order['number'] ?? '',
      status: order['status'] ?? '',
      total: double.tryParse(order['total'].toString()) ?? 0,
      createdAt: order['created_at'] != null
          ? DateTime.parse(order['created_at'])
          : null,
      items: (order['items'] as List<dynamic>? ?? [])
          .map((e) => OrderItemModel.fromJson(e as Map<String, dynamic>))
          .toList(),
    );
  }
}
