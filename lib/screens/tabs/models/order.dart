class OrderModel {
  final int id;
  final String number;
  final String status; // 'pending', 'confirmed', 'fulfilled', 'cancelled'
  final double subtotal;
  final double tax;
  final double discount;
  final double total;
  final DateTime createdAt;

  OrderModel({
    required this.id,
    required this.number,
    required this.status,
    required this.subtotal,
    required this.tax,
    required this.discount,
    required this.total,
    required this.createdAt,
  });

  factory OrderModel.fromJson(Map<String, dynamic> json) {
    double _toDouble(dynamic v) {
      if (v == null) return 0;
      if (v is num) return v.toDouble();
      return double.tryParse(v.toString()) ?? 0;
    }

    return OrderModel(
      id: json['id'] as int,
      number: json['number'] ?? '',
      status: json['status'] ?? 'pending',
      subtotal: _toDouble(json['subtotal']),
      tax: _toDouble(json['tax']),
      discount: _toDouble(json['discount']),
      total: _toDouble(json['total']),
      createdAt: DateTime.parse(json['created_at']),
    );
  }
}
