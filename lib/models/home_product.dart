class HomeProduct {
  final int productId;
  final int? variantId;
  final String name;
  final String? variant;
  final String imageUrl;
  final double price;
  final String? unit;

  HomeProduct({
    required this.productId,
    this.variantId,
    required this.name,
    this.variant,
    required this.imageUrl,
    required this.price,
    this.unit,
  });

  factory HomeProduct.fromJson(Map<String, dynamic> json) {
    return HomeProduct(
      productId: json['product_id'],
      variantId: json['variant_id'],
      name: json['name'] ?? '',
      variant: json['variant'],
      imageUrl: json['image_url'] ?? '',
      price: (json['price'] ?? 0).toDouble(),
      unit: json['unit'],
    );
  }
}
