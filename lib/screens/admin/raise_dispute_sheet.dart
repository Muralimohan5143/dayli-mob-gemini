// raise_dispute_sheet.dart
import 'dart:convert';
import 'package:flutter/material.dart';

import '/services/my_work_api.dart';
import '/config/api_config.dart';

/// ✅ Refactored:
/// - No auth token (API is public as you said)
/// - Safe handling for orderItem (Map OR model)
/// - Validation + loading state
/// - Controllers disposed
/// - Works with showDialog helper at bottom
class RaiseDisputeSheet extends StatefulWidget {
  final dynamic orderItem;
  final String authToken; // ✅ ADD THIS

  const RaiseDisputeSheet({
    Key? key,
    required this.orderItem,
    required this.authToken,
  }) : super(key: key);

  @override
  State<RaiseDisputeSheet> createState() => _RaiseDisputeSheetState();
}

class _RaiseDisputeSheetState extends State<RaiseDisputeSheet> {
  String? _disputeType; // null means not selected
  bool _loading = false;

  final TextEditingController _qtyC = TextEditingController();
  final TextEditingController _deliveredProductC = TextEditingController();
  final TextEditingController _notesC = TextEditingController();
  final TextEditingController _deliveredQtyC = TextEditingController();

  late double _expectedQty;

  int? _deliveredProductId;
  bool _productsLoading = false;
  // int _expectedQty = 0;
  // late String _initialExpectedQty;

  // delivered product dropdown list
  final List<Map<String, dynamic>> _allProducts = [];

  // ✅ NEW: Multiple delivered items for ONE expected product (saved into disputes.delivered_items JSON)
  final List<_DeliveredItemLine> _deliveredItems = [];

  double get _deliveredItemsTotalQty {
    double s = 0;
    for (final it in _deliveredItems) {
      final q = double.tryParse(it.qtyC.text.trim()) ?? 0;
      s += q;
    }
    return s;
  }

  // ---------- Safe getters for dynamic orderItem ----------
  dynamic _readField(dynamic obj, String key) {
    if (obj == null) return null;

    // Case 1: Map
    if (obj is Map) {
      if (obj.containsKey(key)) return obj[key];
      return null;
    }

    // Case 2: Model with toJson()
    try {
      final json = (obj as dynamic).toJson();
      if (json is Map && json.containsKey(key)) return json[key];
    } catch (_) {}

    // Case 3: Direct properties (for SubscriptionGroupItem etc.)
    try {
      final o = obj as dynamic;
      switch (key) {
        case 'id':
          return o.id;
        case 'productId':
          return o.productId;
        case 'productName':
          return o.productName;
        case 'qty':
          return o.qty;
        case 'subscriptionTypeId':
          return o.subscriptionTypeId;
      }
    } catch (_) {}

    return null;
  }

  int _itemId() {
    final v = _readField(widget.orderItem, 'id');
    if (v is int) return v;
    return int.tryParse('$v') ?? 0;
  }

  int _productId() {
    final v =
        _readField(widget.orderItem, 'productId') ??
        _readField(widget.orderItem, 'product_id');
    if (v is int) return v;
    return int.tryParse('$v') ?? 0;
  }

  String _productName() {
    final v =
        _readField(widget.orderItem, 'productName') ??
        _readField(widget.orderItem, 'product_name') ??
        _readField(widget.orderItem, 'name') ??
        _readField(widget.orderItem, 'title');
    return (v ?? '').toString();
  }

  double _defaultQty() {
    final v =
        _readField(widget.orderItem, 'qty') ??
        _readField(widget.orderItem, 'quantity') ??
        _readField(widget.orderItem, 'productQty');
    if (v is num) return v.toDouble();
    return double.tryParse('$v') ?? 1.0;
  }
  // ------------------------------------------------------

  @override
  void initState() {
    super.initState();
    // _initialExpectedQty = _qtyC.text;
    _expectedQty = _defaultQty();
    _qtyC.text = _expectedQty.toString();

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _loadProducts();
    });
  }

  int _subscriptionTypeId() {
    final v =
        _readField(widget.orderItem, 'subscriptionTypeId') ??
        _readField(widget.orderItem, 'subscription_type_id');
    if (v is int) return v;
    return int.tryParse('$v') ?? 0;
  }

  Future<void> _loadProducts() async {
    setState(() => _productsLoading = true);

    try {
      final api = MyWorkApi(
        apiBaseUrl: kApiBase,
        authToken: widget.authToken, // ✅ USE PASSED TOKEN
      );
      final list = await api.fetchAllProducts();

      _allProducts.clear();
      for (final e in list) {
        if (e is! Map) continue;

        final id = e['id'] ?? e['product_id'] ?? e['shopify_product_id'];
        final name = e['title'] ?? e['name'] ?? e['product_name'] ?? 'Product';

        final int pid = id is int ? id : int.tryParse('$id') ?? 0;
        if (pid <= 0) continue;

        final variants = (e['variants'] is List)
            ? List<Map<String, dynamic>>.from(e['variants'])
            : <Map<String, dynamic>>[];
        _allProducts.add({
          'id': pid,
          'name': name.toString(),
          'variants': variants,
        });
      }

      print('Products loaded: ${_allProducts.length}');
    } catch (e) {
      print('Load products error: $e');
    } finally {
      if (mounted) setState(() => _productsLoading = false);
    }
  }

  @override
  void dispose() {
    _qtyC.dispose();
    _deliveredQtyC.dispose(); // 👈 ADD THIS
    _deliveredProductC.dispose(); // legacy single controller (kept)
    _notesC.dispose();

    // ✅ NEW: dispose qty controllers for each delivered item row
    for (final it in _deliveredItems) {
      it.qtyC.dispose();
    }

    super.dispose();
  }

  void _showError(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(msg), backgroundColor: Colors.red));
  }

  void _showSuccess(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  // ✅ NEW: Add one delivered item using the existing products list (with search)
  Future<void> _addDeliveredItem() async {
    if (_productsLoading || _allProducts.isEmpty) {
      _showError('Products not loaded');
      return;
    }

    final picked = await _showProductSearchPicker(
      context,
      products: _allProducts,
    );
    if (picked == null) return;

    final int pid = picked['id'] as int;
    final prod = _allProducts.firstWhere(
      (p) => p['id'] == pid,
      orElse: () => {},
    );
    final vars = (prod['variants'] is List)
        ? List<Map<String, dynamic>>.from(prod['variants'])
        : <Map<String, dynamic>>[];

    int? autoVariantId;
    if (vars.length == 1) {
      final vid = vars.first['id'] ?? vars.first['variant_id'];
      autoVariantId = vid is int ? vid : int.tryParse('$vid');
    }

    final String pname = picked['name'].toString();

    // Prevent duplicates: if already added, just focus by increasing qty by 1
    final existingIndex = _deliveredItems.indexWhere((e) => e.productId == pid);
    if (existingIndex >= 0) {
      final it = _deliveredItems[existingIndex];
      final cur = double.tryParse(it.qtyC.text.trim()) ?? 0;
      it.qtyC.text = (cur + 1).toString();
      setState(() {});
      return;
    }

    setState(() {
      _deliveredItems.add(
        _DeliveredItemLine(
          productId: pid,
          variantId: autoVariantId, // ✅ sets variant if only one
          name: pname,
          qty: 1,
        ),
      );
    });
  }

  void _removeDeliveredItem(int index) {
    setState(() {
      final it = _deliveredItems.removeAt(index);
      it.qtyC.dispose();
    });
  }

  Future<void> _submit() async {
    if (_loading) return;

    // 1) Basic validation
    if (_qtyC.text.trim().isEmpty) {
      _showError('Enter quantity');
      return;
    }

    if (_disputeType == 'wrong_product') {
      if (_deliveredItems.isEmpty) {
        _showError('Add at least one delivered item');
        return;
      }

      // Validate each delivered item qty
      for (final it in _deliveredItems) {
        if (it.productId == null) {
          _showError('Delivered item missing product');
          return;
        }
        final q = double.tryParse(it.qtyC.text.trim());
        if (q == null || q <= 0) {
          _showError('Invalid delivered item quantity');
          return;
        }
      }
    }

    // final qty

    final qty = double.tryParse(_qtyC.text.trim());
    if (qty == null || qty <= 0) {
      _showError('Invalid quantity');
      return;
    }

    // ✅ NEW: ensure delivered_items total matches expected_qty for wrong_product
    // if (_disputeType == 'wrong_product') {
    //   final total = _deliveredItemsTotalQty;
    //   // You can relax this rule if needed; currently strict match.
    //   if ((total - qty).abs() > 0.0001) {
    //     _showError('Delivered items total qty must equal expected quantity');
    //     return;
    //   }
    // }

    final itemId = _itemId();
    final productId = _productId();

    if (itemId <= 0) {
      _showError('Invalid order item id');
      return;
    }
    if (productId <= 0) {
      _showError('Invalid product id');
      return;
    }

    setState(() => _loading = true);

    try {
      // 2) Call API (NO AUTH TOKEN)
      final api = MyWorkApi(apiBaseUrl: kApiBase, authToken: widget.authToken);

      final deliveredItems = _disputeType == 'wrong_product'
          ? _deliveredItems.map((it) {
              final q = double.tryParse(it.qtyC.text.trim()) ?? 0;
              return {
                'p_id': it.productId, // not null due to validation above
                'v_id': it.variantId, // can be null
                'qty': q,
              };
            }).toList()
          : null;

      final deliveredQty = _disputeType == 'quantity_mismatch'
          ? double.tryParse(_deliveredQtyC.text.trim())
          : null;

      // OPTIONAL: if you have expected variant id getter, pass it
      // final expectedVariantId = _variantId(); // if you already have this method
      // If you don’t have it, just remove this line + param below.

      await api.raiseDispute(
        subscriptionItemId: itemId,
        expectedProductId: productId,
        // expectedVariantId: expectedVariantId, // ✅ keep only if exists
        expectedQty: qty,
        disputeType: _disputeType!,

        deliveredItems: deliveredItems, // ✅ NEW
        deliveredQty: deliveredQty, // ✅ NEW

        notes: _notesC.text.trim().isEmpty ? null : _notesC.text.trim(),
        disputeDate: DateTime.now().toIso8601String().substring(0, 10),
      );

      if (!mounted) return;

      Navigator.pop(context, true); // return success to caller
      _showSuccess('Dispute raised successfully');
    } catch (e) {
      _showError('Failed to raise dispute: $e');
      debugPrint('raiseDispute error: $e');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  @override
  Widget build(BuildContext context) {
    final bottomPad = MediaQuery.of(context).viewInsets.bottom + 16;
    final shownQty = (_disputeType == 'not_delivered') ? 0.0 : _expectedQty;
    // ✅ shared 2-box decoration
    final boxDeco = BoxDecoration(
      color: const Color(0xFFF7EADF),
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: Colors.black12),
    );

    return Padding(
      padding: EdgeInsets.only(left: 16, right: 16, top: 16, bottom: bottomPad),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Raise Dispute',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 16),

          // ✅ BOX 1: Product + Expected Qty (Expected Qty BELOW product)
          //  final shownQty = (_disputeType == 'not_delivered') ? 0.0 : _expectedQty;
          Container(
            padding: const EdgeInsets.all(14),
            decoration: boxDeco,
            child: TextFormField(
              key: ValueKey('product_${_disputeType}_$shownQty'), // ✅ IMPORTANT
              initialValue:
                  '${_productName()}\nExpected qty: ${shownQty.toStringAsFixed(1)} pcs',
              readOnly: true,
              maxLines: 2,
              decoration: const InputDecoration(
                labelText: 'Product',
                border: OutlineInputBorder(),
              ),
            ),
          ),

          const SizedBox(height: 12),

          // ✅ BOX 2: Issue Type + Delivered Items + Notes (ALL INSIDE ONE BOX)
          Container(
            padding: const EdgeInsets.all(14),
            decoration: boxDeco,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Dispute type
                DropdownButtonFormField<String>(
                  value: _disputeType,
                  items: const [
                    DropdownMenuItem<String>(
                      value: null,
                      child: Text('Choose issue type'),
                    ),
                    DropdownMenuItem(
                      value: 'wrong_product',
                      child: Text('Wrong product delivered'),
                    ),
                    DropdownMenuItem(
                      value: 'quantity_mismatch',
                      child: Text('Quantity mismatch'),
                    ),
                    DropdownMenuItem(
                      value: 'not_delivered',
                      child: Text('Not delivered'),
                    ),
                    DropdownMenuItem(
                      value: 'quality_issue',
                      child: Text('Quality issue'),
                    ),
                  ],
                  onChanged: _loading
                      ? null
                      : (v) {
                          setState(() {
                            _disputeType = v;

                            if (_disputeType == 'not_delivered') {
                              // ✅ force delivered qty = 0
                              _deliveredItems.clear();
                              _deliveredQtyC.text = '0';
                            }
                          });
                        },

                  decoration: const InputDecoration(
                    labelText: 'Issue Type',
                    border: OutlineInputBorder(),
                  ),
                ),

                const SizedBox(height: 12),

                // Delivered Qty (only for quantity_mismatch)
                if (_disputeType == 'quantity_mismatch') ...[
                  TextField(
                    controller: _deliveredQtyC,
                    enabled: !_loading,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'Delivered Qty',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 12),
                ],

                // Delivered items (only for wrong product)
                if (_disputeType == 'wrong_product') ...[
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        'Delivered Items',
                        style: TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),

                  const SizedBox(height: 8),

                  ..._deliveredItems.asMap().entries.map((e) {
                    final i = e.key;
                    final it = e.value;
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Row(
                        children: [
                          Expanded(
                            flex: 6,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 14,
                              ),
                              decoration: BoxDecoration(
                                border: Border.all(color: Colors.black26),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Text(it.name ?? 'Product'),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            flex: 3,
                            child: TextFormField(
                              controller: it.qtyC,
                              enabled: !_loading,
                              keyboardType: TextInputType.number,
                              decoration: const InputDecoration(
                                labelText: 'Qty',
                                border: OutlineInputBorder(),
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          IconButton(
                            onPressed: _loading
                                ? null
                                : () => _removeDeliveredItem(i),
                            icon: const Icon(
                              Icons.close,
                              color: Color.fromARGB(
                                239,
                                238,
                                5,
                                5,
                              ), // ✅ removes red color
                            ),
                            tooltip: 'Remove',
                          ),
                        ],
                      ),
                    );
                  }).toList(),
                  // ✅ Always-visible Add row (even after items exist)
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      border: Border.all(color: Colors.black12),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            _deliveredItems.isEmpty
                                ? 'click to add items'
                                : 'Add another item',
                            style: const TextStyle(color: Colors.black54),
                          ),
                        ),
                        OutlinedButton(
                          onPressed: _loading ? null : _addDeliveredItem,
                          style: OutlinedButton.styleFrom(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 8,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                            side: BorderSide(
                              color: Theme.of(
                                context,
                              ).primaryColor.withOpacity(0.45),
                            ),
                          ),
                          child: const Text(
                            '+Add', // ✅ no space, exactly "+add"
                            style: TextStyle(fontWeight: FontWeight.w600),
                          ),
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(height: 4),

                  // total qty
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      'Total delivered qty: ${_deliveredItemsTotalQty.toStringAsFixed(2)}',
                      style: const TextStyle(color: Colors.black54),
                    ),
                  ),
                  const SizedBox(height: 12),
                ],

                // Notes
                TextField(
                  controller: _notesC,
                  enabled: !_loading,
                  maxLines: 2,
                  decoration: const InputDecoration(
                    labelText: 'Notes (optional)',
                    border: OutlineInputBorder(),
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: 20),

          // Submit (outside both boxes)
          SizedBox(
            width: double.infinity,
            child: ElevatedButton(
              onPressed: _loading ? null : _submit,
              child: _loading
                  ? const SizedBox(
                      height: 18,
                      width: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Text('Submit'),
            ),
          ),
          const SizedBox(height: 8),
        ],
      ),
    );
  }
}

// ✅ NEW: Search + pick one product from list (reuses your existing _allProducts)
Future<Map<String, dynamic>?> _showProductSearchPicker(
  BuildContext context, {
  required List<Map<String, dynamic>> products,
}) {
  return showModalBottomSheet<Map<String, dynamic>>(
    context: context,
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
    ),
    builder: (ctx) {
      final TextEditingController searchC = TextEditingController();
      List<Map<String, dynamic>> filtered = List<Map<String, dynamic>>.from(
        products,
      );

      return StatefulBuilder(
        builder: (ctx2, setSB) {
          void runFilter(String q) {
            final qq = q.trim().toLowerCase();
            setSB(() {
              if (qq.isEmpty) {
                filtered = List<Map<String, dynamic>>.from(products);
              } else {
                filtered = products
                    .where(
                      (p) => p['name'].toString().toLowerCase().contains(qq),
                    )
                    .toList();
              }
            });
          }

          return Padding(
            padding: EdgeInsets.only(
              left: 16,
              right: 16,
              top: 12,
              bottom: MediaQuery.of(ctx2).viewInsets.bottom + 12,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: searchC,
                  autofocus: true,
                  decoration: const InputDecoration(
                    prefixIcon: Icon(Icons.search),
                    hintText: 'Search product...',
                    border: OutlineInputBorder(),
                  ),
                  onChanged: runFilter,
                ),
                const SizedBox(height: 12),
                Flexible(
                  child: ListView.builder(
                    shrinkWrap: true,
                    itemCount: filtered.length,
                    itemBuilder: (_, i) {
                      final p = filtered[i];
                      return ListTile(
                        title: Text(p['name'].toString()),
                        onTap: () => Navigator.pop(ctx2, p),
                      );
                    },
                  ),
                ),
              ],
            ),
          );
        },
      );
    },
  );
}

// ✅ NEW: Represents one delivered item row (product + qty) for disputes.delivered_items JSON
class _DeliveredItemLine {
  int? productId;
  int? variantId;
  String? name;
  final TextEditingController qtyC;

  _DeliveredItemLine({
    this.productId,
    this.variantId,
    this.name,
    double qty = 1,
  }) : qtyC = TextEditingController(text: qty.toString());
}

/// ✅ Helper to open as dialog (same as your style)
Future<bool?> showRaiseDisputeSheet(
  BuildContext context, {
  required dynamic orderItem,
  required String authToken, // ✅ ADD THIS
}) {
  return showDialog<bool>(
    context: context,
    barrierDismissible: true,
    builder: (ctx) {
      return Dialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
        child: SingleChildScrollView(
          child: RaiseDisputeSheet(
            orderItem: orderItem,
            authToken: authToken, // ✅ PASS TOKEN
          ),
        ),
      );
    },
  );
}
