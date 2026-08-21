import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import '../services/shopify_cart_api.dart';
import 'order_success_screen.dart';

class CartScreen extends StatefulWidget {
  const CartScreen({super.key});

  @override
  State<CartScreen> createState() => _CartScreenState();
}

class _CartScreenState extends State<CartScreen> with WidgetsBindingObserver {
  bool _loading = true;
  bool _checkoutLoading = false;
  bool _waitingForShopifyOrder = false;

  List<dynamic> _items = [];
  int _totalQty = 0;
  double _total = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _loadCart();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _checkOrderSuccessAfterReturn();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> _loadCart() async {
    setState(() => _loading = true);

    try {
      final data = await ShopifyCartApi.getCart();

      setState(() {
        _items = data['items'] ?? [];
        _totalQty = data['total_qty'] ?? 0;
        _total = double.tryParse('${data['total'] ?? 0}') ?? 0;
      });
    } catch (e) {
      _error('Cart load failed: $e');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _updateQty(Map<String, dynamic> item, int qty) async {
    try {
      final data = await ShopifyCartApi.updateQty(lineId: item['id'], qty: qty);

      setState(() {
        _items = data['items'] ?? [];
        _totalQty = data['total_qty'] ?? 0;
        _total = double.tryParse('${data['total'] ?? 0}') ?? 0;
      });
    } catch (e) {
      _error('Qty update failed: $e');
    }
  }

  Future<void> _checkout() async {
    setState(() => _checkoutLoading = true);

    try {
      final checkoutUrl = await ShopifyCartApi.checkout();

      _waitingForShopifyOrder = true;

      await launchUrl(
        Uri.parse(checkoutUrl),
        mode: LaunchMode.externalApplication,
      );
    } catch (e) {
      _error('Checkout failed: $e');
    } finally {
      if (mounted) setState(() => _checkoutLoading = false);
    }
  }

  Future<void> _checkOrderSuccessAfterReturn() async {
    if (!_waitingForShopifyOrder) return;

    await Future.delayed(const Duration(seconds: 3));

    for (int i = 0; i < 5; i++) {
      final data = await ShopifyCartApi.latestShopifyOrder();

      if (data['order'] != null) {
        _waitingForShopifyOrder = false;

        await _loadCart();

        if (!mounted) return;

        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => OrderSuccessScreen(
              order: Map<String, dynamic>.from(data['order']),
              items: data['items'] ?? [],
            ),
          ),
        );

        return;
      }

      await Future.delayed(const Duration(seconds: 2));
    }

    await _loadCart();
  }

  void _error(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  String _money(dynamic value) {
    final amount = double.tryParse('$value') ?? 0;
    return amount.toStringAsFixed(0);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFFFFBF6),
      appBar: AppBar(
        title: const Text('Cart'),
        backgroundColor: Colors.white,
        foregroundColor: Colors.black,
        elevation: 0.5,
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _items.isEmpty
          ? const Center(
              child: Text(
                'Cart is empty',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
              ),
            )
          : ListView.builder(
              padding: const EdgeInsets.all(16),
              itemCount: _items.length,
              itemBuilder: (context, index) {
                final item = Map<String, dynamic>.from(_items[index]);
                final qty = int.tryParse('${item['qty']}') ?? 1;

                return Container(
                  margin: const EdgeInsets.only(bottom: 12),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: const Color(0xFFF1D9C7)),
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 56,
                        height: 56,
                        decoration: BoxDecoration(
                          color: const Color(0xFFFFEEE2),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: const Icon(
                          Icons.shopping_bag_rounded,
                          color: Colors.orange,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              item['title'] ?? 'Product',
                              style: const TextStyle(
                                fontWeight: FontWeight.w800,
                                fontSize: 15,
                              ),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              item['variant_title'] ?? '',
                              style: const TextStyle(color: Colors.black54),
                            ),
                            const SizedBox(height: 5),
                            Text(
                              '₹${_money(item['unit_price'])}',
                              style: const TextStyle(
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Container(
                        decoration: BoxDecoration(
                          border: Border.all(color: Colors.orange),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Row(
                          children: [
                            InkWell(
                              onTap: () => _updateQty(item, qty - 1),
                              child: const Padding(
                                padding: EdgeInsets.all(8),
                                child: Icon(Icons.remove, size: 18),
                              ),
                            ),
                            Text(
                              '$qty',
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            InkWell(
                              onTap: () => _updateQty(item, qty + 1),
                              child: const Padding(
                                padding: EdgeInsets.all(8),
                                child: Icon(Icons.add, size: 18),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
      bottomNavigationBar: _items.isEmpty
          ? null
          : Container(
              padding: const EdgeInsets.all(16),
              color: Colors.white,
              child: SafeArea(
                child: ElevatedButton(
                  onPressed: _checkoutLoading ? null : _checkout,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.orange,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 15),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  child: _checkoutLoading
                      ? const SizedBox(
                          width: 22,
                          height: 22,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : Text(
                          'Proceed to Checkout | $_totalQty items | ₹${_total.toStringAsFixed(0)}',
                          style: const TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 15,
                          ),
                        ),
                ),
              ),
            ),
    );
  }
}
