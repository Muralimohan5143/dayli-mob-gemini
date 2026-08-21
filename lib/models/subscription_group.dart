// lib/models/subscription_group.dart

class SubscriptionGroupItem {
  final int id;

  final int productId;
  final int variantId;
  final String productName;

  final double qty;
  final String unit;

  final double? price;
  final double? mrp;
  final double? costPrice;
  final double? discountPercent;
  final double? discountAmount;

  final String? frequency;
  final String? startDate;
  final String? endDate;

  final String? image;
  final String? status;

  final int? latestItemId;
  final int? originalItemId;

  SubscriptionGroupItem({
    required this.id,
    required this.productId,
    required this.variantId,
    required this.productName,
    required this.qty,
    required this.unit,
    this.price,
    this.mrp,
    this.costPrice,
    this.discountPercent,
    this.discountAmount,
    this.frequency,
    this.startDate,
    this.endDate,
    this.image,
    this.status,
    this.latestItemId,
    this.originalItemId,
  });

  static double _toDouble(dynamic v) {
    if (v == null) return 0.0;
    if (v is num) return v.toDouble();
    return double.tryParse('$v') ?? 0.0;
  }

  static int _toInt(dynamic v, {int fallback = 0}) {
    if (v == null) return fallback;
    if (v is int) return v;
    if (v is num) return v.toInt();
    return int.tryParse('$v') ?? fallback;
  }

  factory SubscriptionGroupItem.fromJson(Map<String, dynamic> json) {
    final idVal = json['id'] ?? json['draft_order_item_id'];
    final id = _toInt(idVal, fallback: -1);
    if (id <= 0) {
      throw FormatException('SubscriptionGroupItem.id missing in JSON: $json');
    }

    return SubscriptionGroupItem(
      id: id,

      productId: _toInt(json['product_id'], fallback: 0),
      variantId: _toInt(json['variant_id'], fallback: 0),
      productName: (json['product_name'] ?? json['name'] ?? '').toString(),

      qty: _toDouble(json['qty']),
      unit: (json['unit'] ?? '').toString(),

      price: json['price'] != null ? _toDouble(json['price']) : null,
      mrp: json['mrp'] != null ? _toDouble(json['mrp']) : null,
      costPrice: json['cost_price'] != null
          ? _toDouble(json['cost_price'])
          : null,
      discountPercent: json['discount_percent'] != null
          ? _toDouble(json['discount_percent'])
          : null,
      discountAmount: json['discount_amount'] != null
          ? _toDouble(json['discount_amount'])
          : null,

      frequency: (json['frequency'] ?? json['frequency_type'])?.toString(),
      startDate: json['start_date']?.toString(),
      endDate: json['end_date']?.toString(),

      image: (json['image'] ?? json['image_url'])?.toString(),
      status: json['status']?.toString(),

      latestItemId: json['latest_item_id'] != null
          ? _toInt(json['latest_item_id'])
          : null,
      originalItemId: json['original_item_id'] != null
          ? _toInt(json['original_item_id'])
          : null,
    );
  }

  int get actionId => latestItemId ?? id;

  DateTime? get startDt =>
      startDate == null ? null : DateTime.parse(startDate!);

  DateTime? get endDt => endDate == null ? null : DateTime.parse(endDate!);

  bool isRunningToday() {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);

    final s = startDt == null
        ? null
        : DateTime(startDt!.year, startDt!.month, startDt!.day);

    final e = endDt == null
        ? null
        : DateTime(endDt!.year, endDt!.month, endDt!.day);

    final afterStart = s == null || !today.isBefore(s); // today >= start
    final beforeEnd = e == null || !today.isAfter(e); // today <= end

    return afterStart && beforeEnd;
  }

  bool startsInFuture() {
    if (startDt == null) return false;

    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);

    final s = DateTime(startDt!.year, startDt!.month, startDt!.day);
    return s.isAfter(today);
  }
}

class SubscriptionGroup {
  final String typeName;
  final int productCount;
  final double totalQty;
  final List<SubscriptionGroupItem> items;

  SubscriptionGroup({
    required this.typeName,
    required this.productCount,
    required this.totalQty,
    required this.items,
  });

  static double _toDouble(dynamic v) {
    if (v == null) return 0.0;
    if (v is num) return v.toDouble();
    return double.tryParse('$v') ?? 0.0;
  }

  static int _toInt(dynamic v, {int fallback = 0}) {
    if (v == null) return fallback;
    if (v is int) return v;
    if (v is num) return v.toInt();
    return int.tryParse('$v') ?? fallback;
  }

  factory SubscriptionGroup.fromJson(Map<String, dynamic> json) {
    final List list = json['items'] as List? ?? [];

    return SubscriptionGroup(
      typeName: (json['type_name'] ?? '').toString(),
      productCount: _toInt(json['product_count'], fallback: 0),
      totalQty: _toDouble(json['total_qty']),
      items: list
          .map((e) => SubscriptionGroupItem.fromJson(e as Map<String, dynamic>))
          .toList(),
    );
  }
}
