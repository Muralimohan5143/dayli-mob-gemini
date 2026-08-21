part of 'package:dayli/screens/tabs/tab_my_work.dart';

class _TodayOrdersList extends StatefulWidget {
  final Future<List<dynamic>> future;
  final Future<void> Function() onRefresh;
  final MyWorkApi api;
  final int subscriptionTypeId;
  final String deliveryDate; // ✅ ADD THIS

  const _TodayOrdersList({
    required this.future,
    required this.onRefresh,
    required this.api,
    required this.subscriptionTypeId,
    required this.deliveryDate, // ✅ ADD THIS
  });

  @override
  State<_TodayOrdersList> createState() => _TodayOrdersListState();
}

class _TodayOrdersListState extends State<_TodayOrdersList> {
  // ✅ TEMP items (ONLY UI)
  // customerId -> (productId -> qty)
  final Map<int, Map<int, int>> _tempAdds = <int, Map<int, int>>{};

  // customerId -> (productId -> variantId)
  final Map<int, Map<int, int?>> _tempVariant = <int, Map<int, int?>>{};

  // productId -> title/img for display
  final Map<int, String> _tempTitle = {};
  final Map<int, String> _tempImg = {};
  final Map<int, String> _tempUnit = {}; // ✅ ADD: productId -> unit
  final Map<int, int> _tempProductId = {};

  // ✅ qty + saving state must be OUTSIDE ListView.builder
  final Map<String, int> qtyMap = {};
  final Map<String, bool> savingMap = {};

  // ✅ Save Nagar loading
  final Map<String, bool> _nagarSaving = {};

  // ✅ CUSTOMER save/dirty state (customer-wise)
  // customerId -> saved (green)
  final Map<int, bool> _custSaved = {};
  // customerId -> dirty after last save (orange)
  final Map<int, bool> _custDirty = {};
  // customerId -> saving in progress (disable button)
  final Map<int, bool> _custSaving = {};
  // ✅ prevent server-restore from overriding local edits on every rebuild
  bool _didRestoreServerState = false;

  bool _manualOrderSaving = false;
  bool _saveAllSaving = false;

  Widget _topActionButtons({
    required MyWorkApi api,
    required List<Map<String, dynamic>> rows,
  }) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 2, 12, 4),
      child: Row(
        children: [
          OutlinedButton.icon(
            onPressed: _manualOrderSaving ? null : _openAddOrderSheet,
            icon: const Icon(Icons.add),
            label: Text(_manualOrderSaving ? 'Adding...' : 'Add Order'),
            style: OutlinedButton.styleFrom(
              foregroundColor: const Color(0xFF8A4B16),
              side: const BorderSide(color: Color(0xFF8A4B16)),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(22),
              ),
            ),
          ),

          const Spacer(),

          ElevatedButton.icon(
            onPressed: _saveAllSaving
                ? null
                : () => _saveAllOrders(
                    api: api,
                    subscriptionTypeId: widget.subscriptionTypeId,
                    rows: rows,
                  ),
            icon: _saveAllSaving
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  )
                : const Icon(Icons.done_all),
            label: Text(_saveAllSaving ? 'Saving...' : 'Save All'),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFFF9800),
              foregroundColor: Colors.white,
              elevation: 2,
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 11),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(22),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _openAddOrderSheet() async {
    final controller = TextEditingController();
    List<dynamic> customers = [];
    bool loading = false;

    Future<void> search(
      String q,
      void Function(void Function()) setSheetState,
    ) async {
      if (q.trim().length < 2) {
        setSheetState(() => customers = []);
        return;
      }

      setSheetState(() => loading = true);

      final prefs = await SharedPreferences.getInstance();
      final token = prefs.getString('auth_token');

      final uri = Uri.parse(
        '$kApiBase/operator/customers?q=${Uri.encodeQueryComponent(q.trim())}',
      );

      final res = await http.get(
        uri,
        headers: {
          'Accept': 'application/json',
          'Authorization': 'Bearer $token',
        },
      );

      if (res.statusCode == 200) {
        final body = jsonDecode(res.body);
        setSheetState(() => customers = body['data'] ?? []);
      }

      setSheetState(() => loading = false);
    }

    await showDialog(
      context: context,
      barrierDismissible: true,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            return Dialog(
              backgroundColor: const Color(0xFFF8EEE8),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(18),
              ),
              child: Padding(
                padding: EdgeInsets.only(
                  left: 16,
                  right: 16,
                  top: 16,
                  bottom: MediaQuery.of(ctx).viewInsets.bottom + 16,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text(
                      'Add Today Order',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: controller,
                      autofocus: true,
                      decoration: const InputDecoration(
                        hintText: 'Search customer name / phone',
                        prefixIcon: Icon(Icons.search),
                        border: OutlineInputBorder(),
                      ),
                      onChanged: (v) => search(v, setSheetState),
                    ),
                    const SizedBox(height: 12),
                    if (loading) const CircularProgressIndicator(),
                    Flexible(
                      child: ListView.builder(
                        shrinkWrap: true,
                        itemCount: customers.length + 1,
                        itemBuilder: (_, i) {
                          // ✅ Add New Customer row
                          if (i == 0) {
                            return ListTile(
                              leading: const CircleAvatar(
                                child: Icon(Icons.person_add),
                              ),
                              title: const Text(
                                'Add New Customer',
                                style: TextStyle(fontWeight: FontWeight.w700),
                              ),
                              subtitle: Text(
                                controller.text.trim().isEmpty
                                    ? 'Create temporary customer order'
                                    : controller.text.trim(),
                              ),
                              trailing: const Icon(Icons.add_circle_outline),
                              onTap: () async {
                                Navigator.pop(ctx);

                                await _showNewCustomerForm(
                                  initialPhoneOrName: controller.text.trim(),
                                );
                              },
                            );
                          }

                          final c = customers[i - 1];
                          final id = _toInt(c['id']);
                          final name = (c['name'] ?? 'Customer').toString();
                          final phone = (c['phone'] ?? '').toString();

                          return ListTile(
                            title: Text(name),
                            subtitle: Text(phone),
                            trailing: const Icon(Icons.add_circle_outline),
                            onTap: () async {
                              await _showManualOrderForm(ctx, id);
                            },
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  Future<void> _showNewCustomerForm({
    required String initialPhoneOrName,
  }) async {
    final nameCtl = TextEditingController();
    final phoneCtl = TextEditingController();
    final nagarCtl = TextEditingController();
    final addressCtl = TextEditingController();
    final amountCtl = TextEditingController(text: '0');

    if (RegExp(r'^\d+$').hasMatch(initialPhoneOrName)) {
      phoneCtl.text = initialPhoneOrName;
    } else {
      nameCtl.text = initialPhoneOrName;
    }

    final prefs = await SharedPreferences.getInstance();
    final token = prefs.getString('auth_token');

    final uri = Uri.parse(
      '$kApiBase/my-work/manual-today-order-preview'
      '?customer_id=0'
      '&subscription_type_id=${widget.subscriptionTypeId}',
    );

    final res = await http.get(
      uri,
      headers: {'Accept': 'application/json', 'Authorization': 'Bearer $token'},
    );

    if (res.statusCode != 200) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Failed: ${res.body}')));
      return;
    }

    final body = jsonDecode(res.body);
    final products = List<dynamic>.from(body['products'] ?? []);

    final selectedItems = <Map<String, dynamic>>[];

    await showDialog(
      context: context,
      barrierDismissible: true,
      builder: (ctx) {
        String search = '';

        return StatefulBuilder(
          builder: (ctx, setDialogState) {
            final filteredProducts = products
                .where((p) {
                  final title = (p['title'] ?? '').toString().toLowerCase();

                  return search.trim().isEmpty ||
                      title.contains(search.trim().toLowerCase());
                })
                .take(20)
                .toList();

            return Dialog(
              backgroundColor: const Color(0xFFF8EEE8),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(18),
              ),
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  maxWidth: 700,
                  maxHeight: 750,
                ),
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    children: [
                      const Text(
                        'Add New Customer Order',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                        ),
                      ),

                      const SizedBox(height: 16),

                      TextField(
                        controller: nameCtl,
                        decoration: const InputDecoration(
                          labelText: 'Customer Name',
                          border: OutlineInputBorder(),
                        ),
                      ),

                      const SizedBox(height: 12),

                      TextField(
                        controller: phoneCtl,
                        keyboardType: TextInputType.phone,
                        decoration: const InputDecoration(
                          labelText: 'Phone',
                          border: OutlineInputBorder(),
                        ),
                      ),

                      const SizedBox(height: 12),

                      TextField(
                        controller: nagarCtl,
                        decoration: const InputDecoration(
                          labelText: 'Nagar',
                          border: OutlineInputBorder(),
                        ),
                      ),

                      const SizedBox(height: 12),

                      TextField(
                        controller: addressCtl,
                        maxLines: 2,
                        decoration: const InputDecoration(
                          labelText: 'Address',
                          border: OutlineInputBorder(),
                        ),
                      ),

                      const SizedBox(height: 12),

                      TextField(
                        controller: amountCtl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'Paid Amount',
                          border: OutlineInputBorder(),
                        ),
                      ),

                      const SizedBox(height: 16),

                      TextField(
                        decoration: const InputDecoration(
                          hintText: 'Search products',
                          prefixIcon: Icon(Icons.search),
                          border: OutlineInputBorder(),
                        ),
                        onChanged: (v) {
                          setDialogState(() => search = v);
                        },
                      ),

                      const SizedBox(height: 12),

                      Expanded(
                        child: ListView(
                          children: [
                            ...selectedItems.map((item) {
                              return ListTile(
                                title: Text(item['title']),
                                trailing: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    IconButton(
                                      icon: const Icon(Icons.remove),
                                      onPressed: () {
                                        setDialogState(() {
                                          if (item['qty'] > 1) {
                                            item['qty']--;
                                          }
                                        });
                                      },
                                    ),

                                    Text('${item['qty']}'),

                                    IconButton(
                                      icon: const Icon(Icons.add),
                                      onPressed: () {
                                        setDialogState(() {
                                          item['qty']++;
                                        });
                                      },
                                    ),
                                  ],
                                ),
                              );
                            }),

                            const Divider(),

                            ...filteredProducts.map((p) {
                              return ListTile(
                                title: Text(p['title'] ?? 'Item'),
                                trailing: const Icon(Icons.add_circle_outline),
                                onTap: () {
                                  setDialogState(() {
                                    selectedItems.add({
                                      'product_id': _toInt(p['product_id']),
                                      'variant_id': p['variant_id'],
                                      'title': p['title'] ?? 'Item',
                                      'qty': 1,
                                    });

                                    search = '';
                                  });
                                },
                              );
                            }),
                          ],
                        ),
                      ),

                      const SizedBox(height: 12),

                      Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          TextButton(
                            onPressed: () => Navigator.pop(ctx),
                            child: const Text('Cancel'),
                          ),

                          const SizedBox(width: 12),

                          ElevatedButton(
                            onPressed: selectedItems.isEmpty
                                ? null
                                : () async {
                                    Navigator.pop(ctx);

                                    await _saveNewCustomerOrder(
                                      name: nameCtl.text.trim(),
                                      phone: phoneCtl.text.trim(),
                                      nagar: nagarCtl.text.trim(),
                                      address: addressCtl.text.trim(),
                                      paidAmount: amountCtl.text.trim(),
                                      items: selectedItems,
                                    );
                                  },
                            child: const Text('Save'),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }

  Future<void> _showManualOrderForm(BuildContext oldCtx, int customerId) async {
    Navigator.pop(oldCtx);

    final prefs = await SharedPreferences.getInstance();
    final token = prefs.getString('auth_token');

    final uri = Uri.parse(
      '$kApiBase/my-work/manual-today-order-preview'
      '?customer_id=$customerId'
      '&subscription_type_id=${widget.subscriptionTypeId}',
    );

    final res = await http.get(
      uri,
      headers: {'Accept': 'application/json', 'Authorization': 'Bearer $token'},
    );

    if (res.statusCode != 200) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Failed to load customer details')),
      );
      return;
    }

    final body = jsonDecode(res.body);
    final customer = body['customer'] ?? {};
    final existingItems = List<dynamic>.from(body['items'] ?? []);
    final products = List<dynamic>.from(body['products'] ?? []);

    final selectedItems = <Map<String, dynamic>>[];

    for (final item in existingItems) {
      selectedItems.add({
        'product_id': _toInt(item['product_id']),
        'variant_id': item['variant_id'],
        'title': item['title'] ?? 'Item',
        'qty': _toInt(item['qty']) <= 0 ? 1 : _toInt(item['qty']),
      });
    }

    await showDialog(
      context: context,
      barrierDismissible: true,
      builder: (ctx) {
        String search = '';

        return StatefulBuilder(
          builder: (ctx, setDialogState) {
            final filteredProducts = products
                .where((p) {
                  final title = (p['title'] ?? '').toString().toLowerCase();
                  return search.trim().isEmpty ||
                      title.contains(search.trim().toLowerCase());
                })
                .take(20)
                .toList();

            return Dialog(
              backgroundColor: const Color(0xFFF8EEE8),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(18),
              ),
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  maxWidth: 700,
                  maxHeight: 650,
                ),
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Text(
                        'Add Today Order',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 12),

                      Align(
                        alignment: Alignment.centerLeft,
                        child: Text(
                          customer['name']?.toString() ?? 'Customer',
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: Text(customer['phone']?.toString() ?? ''),
                      ),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: Text(
                          '${customer['nagar'] ?? ''} ${customer['address'] ?? ''}'
                              .trim(),
                          style: const TextStyle(color: Colors.black54),
                        ),
                      ),

                      const Divider(height: 24),

                      Expanded(
                        child: ListView(
                          children: [
                            const Text(
                              'Selected Products',
                              style: TextStyle(fontWeight: FontWeight.w700),
                            ),
                            const SizedBox(height: 8),

                            ...selectedItems.map((item) {
                              final index = selectedItems.indexOf(item);
                              return ListTile(
                                dense: true,
                                title: Text(item['title'].toString()),
                                trailing: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    IconButton(
                                      icon: const Icon(Icons.remove),
                                      onPressed: () {
                                        setDialogState(() {
                                          if (item['qty'] > 1) item['qty']--;
                                        });
                                      },
                                    ),
                                    Text('${item['qty']}'),
                                    IconButton(
                                      icon: const Icon(Icons.add),
                                      onPressed: () {
                                        setDialogState(() => item['qty']++);
                                      },
                                    ),
                                    IconButton(
                                      icon: const Icon(Icons.close),
                                      onPressed: () {
                                        setDialogState(() {
                                          selectedItems.removeAt(index);
                                        });
                                      },
                                    ),
                                  ],
                                ),
                              );
                            }),

                            const SizedBox(height: 12),
                            TextField(
                              decoration: const InputDecoration(
                                hintText: 'Search products',
                                prefixIcon: Icon(Icons.search),
                                border: OutlineInputBorder(),
                              ),
                              onChanged: (v) =>
                                  setDialogState(() => search = v),
                            ),

                            if (search.trim().isNotEmpty)
                              ...filteredProducts.map((p) {
                                return ListTile(
                                  title: Text(p['title']?.toString() ?? 'Item'),
                                  trailing: const Icon(
                                    Icons.add_circle_outline,
                                  ),
                                  onTap: () {
                                    setDialogState(() {
                                      selectedItems.add({
                                        'product_id': _toInt(p['product_id']),
                                        'variant_id': p['variant_id'],
                                        'title': p['title'] ?? 'Item',
                                        'qty': 1,
                                      });
                                      search = '';
                                    });
                                  },
                                );
                              }),
                          ],
                        ),
                      ),

                      const SizedBox(height: 12),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          TextButton(
                            onPressed: () => Navigator.pop(ctx),
                            child: const Text('Cancel'),
                          ),
                          const SizedBox(width: 12),
                          ElevatedButton(
                            onPressed: selectedItems.isEmpty
                                ? null
                                : () async {
                                    Navigator.pop(ctx);
                                    await _createManualTodayOrder(
                                      customerId,
                                      customer['name']?.toString() ??
                                          'Customer',
                                      selectedItems,
                                    );
                                  },
                            child: const Text('Save'),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }

  Future<void> _saveNewCustomerOrder({
    required String name,
    required String phone,
    required String nagar,
    required String address,
    required String paidAmount,
    required List<Map<String, dynamic>> items,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final token = prefs.getString('auth_token');

    final uri = Uri.parse('$kApiBase/my-work/manual-new-customer-order');

    final res = await http.post(
      uri,
      headers: {
        'Accept': 'application/json',
        'Content-Type': 'application/json',
        'Authorization': 'Bearer $token',
      },
      body: jsonEncode({
        'name': name,
        'phone': phone,
        'nagar': nagar,
        'address': address,
        'paid_amount': double.tryParse(paidAmount) ?? 0,
        'subscription_type_id': widget.subscriptionTypeId,
        'delivery_date': widget.deliveryDate,
        'items': items
            .map(
              (e) => {
                'product_id': e['product_id'],
                'variant_id': e['variant_id'],
                'qty': e['qty'],
              },
            )
            .toList(),
      }),
    );

    if (res.statusCode == 200 || res.statusCode == 201) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('New customer order created')),
      );

      await widget.onRefresh();
    } else {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(res.body)));
    }
  }

  Future<void> _createManualTodayOrder(
    int customerId,
    String customerName,
    List<Map<String, dynamic>> selectedItems,
  ) async {
    if (customerId <= 0) return;

    setState(() => _manualOrderSaving = true);

    try {
      final prefs = await SharedPreferences.getInstance();
      final token = prefs.getString('auth_token');

      final uri = Uri.parse('$kApiBase/my-work/manual-today-order');

      final res = await http.post(
        uri,
        headers: {
          'Accept': 'application/json',
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $token',
        },
        body: jsonEncode({
          'customer_id': customerId,
          'subscription_type_id': widget.subscriptionTypeId,
          'delivery_date': widget.deliveryDate,
          'reason': 'customer_requested_today',
          'items': selectedItems
              .map(
                (e) => {
                  'product_id': e['product_id'],
                  'variant_id': e['variant_id'],
                  'qty': e['qty'],
                },
              )
              .toList(),
        }),
      );

      if (res.statusCode == 200 || res.statusCode == 201) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Today order added for $customerName')),
        );
        await widget.onRefresh();
      } else {
        String msg = 'Failed to add order';
        try {
          final body = jsonDecode(res.body);
          msg = body['message'] ?? msg;
        } catch (_) {}

        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(msg)));
      }
    } finally {
      if (mounted) setState(() => _manualOrderSaving = false);
    }
  }

  int _toInt(dynamic v) {
    if (v == null) return 0;
    if (v is num) return v.toInt();
    return int.tryParse(v.toString()) ?? 0;
  }

  String _idKey(dynamic o) {
    final orderItemId = o['order_item_id'];
    if (orderItemId != null && orderItemId.toString().isNotEmpty) {
      return 'oi_${orderItemId.toString()}';
    }

    final orderId = o['today_order_id'] ?? o['order_id'];
    final doiId = o['draft_order_item_id'] ?? o['draft_order_id'];
    final productId = o['product_id'] ?? '';
    final variantId = o['variant_id'] ?? '';
    final date = o['actuals_date'] ?? o['delivery_date'] ?? '';

    return '${orderId}_${doiId}_${productId}_${variantId}_${date}';
  }

  // ==========================
  // ✅ DELIVERY UI STATE HELPERS
  // ==========================
  void _markCustomerDirty(int customerId) {
    if (customerId <= 0) return;
    // Once something changes, mark dirty and keep it until a successful save.
    setState(() {
      _custDirty[customerId] = true;
      // ensure key exists
      _custSaved.putIfAbsent(customerId, () => false);
    });
  }

  void _markCustomerSaved(int customerId) {
    if (customerId <= 0) return;
    setState(() {
      _custSaved[customerId] = true;
      _custDirty[customerId] = false;
    });
  }

  bool _isCustomerGreen(int customerId) =>
      (_custSaved[customerId] ?? false) && !(_custDirty[customerId] ?? false);

  Color _customerSaveColor(int customerId) {
    if (_custSaving[customerId] == true) return Colors.blueGrey; // loading
    if (_isCustomerGreen(customerId)) return Colors.green;
    if (_custDirty[customerId] == true) return Colors.orange;
    return Colors.blue; // initial (not saved yet)
  }

  Color _nagarSaveColor({
    required List<dynamic> rows,
    required int headerIndex,
  }) {
    // Derive state from child customers under this header until next header.
    int totalCustomers = 0;
    int greenCustomers = 0;
    int dirtyCustomers = 0;

    for (int i = headerIndex + 1; i < rows.length; i++) {
      final r = rows[i] as dynamic;
      if (r['type'] == 'header') break;
      if (r['type'] != 'customer') continue;

      final custItems = (r['items'] as List<dynamic>);
      if (custItems.isEmpty) continue;
      final first = custItems.first as dynamic;

      final customerId = _toInt(
        first['customer_id'] ??
            first['for_user_id'] ??
            first['user_id'] ??
            first['id'],
      );
      if (customerId <= 0) continue;

      totalCustomers++;
      if (_custDirty[customerId] == true) dirtyCustomers++;
      if (_isCustomerGreen(customerId)) greenCustomers++;
    }

    if (dirtyCustomers > 0) return Colors.orange;
    if (totalCustomers > 0 && greenCustomers == totalCustomers)
      return Colors.green;
    return Colors.blueGrey; // pending (not fully saved)
  }

  int _initialQty(dynamic o) {
    final v = o['qty'];
    if (v is num) return v.round().clamp(0, 9999);
    final n = int.tryParse((v ?? '').toString()) ?? 0;
    return n.clamp(0, 9999);
  }

  Future<Map<String, dynamic>> _createOrderForCustomer({
    required MyWorkApi api,
    required int customerId,
    required int subscriptionTypeId,
    required dynamic first,
    required List<dynamic> items,
  }) async {
    const String defaultTempUnit = 'pcs';

    final List<Map<String, dynamic>> payloadItems = [];

    // 1) EXISTING items (already shown)
    for (final rawItem in items) {
      final o = rawItem as dynamic;
      final idKey = _idKey(o);

      final productId = _toInt(o['product_id']);
      final variantId = _toInt(o['variant_id']); // may be 0
      final qty = qtyMap[idKey] ?? _initialQty(o);

      final title = (o['product_title'] ?? o['title'] ?? 'Item').toString();
      final variantTitle = (o['variant_title'] ?? o['variant'] ?? '')
          .toString();
      final imageUrl = (o['image_url'] ?? o['img_src'] ?? '').toString();

      payloadItems.add({
        "product_id": productId > 0 ? productId : null,
        "variant_id": variantId > 0 ? variantId : null,
        "title": title,
        "variant": variantTitle,
        "image_url": imageUrl,
        "quantity": qty,
        "source": "existing",
        "draft_order_item_id": _toInt(o['draft_order_item_id']), // optional
      });
    }

    // 2) TEMP items (Added Temporary)
    final temp = _tempAdds[customerId] ?? {};
    temp.forEach((pid, qty) {
      final pTitle = _tempTitle[pid] ?? 'Item';
      final pImg = _tempImg[pid] ?? '';
      final pUnit = _tempUnit[pid] ?? defaultTempUnit;
      final vId = _tempVariant[customerId]?[pid];

      payloadItems.add({
        "product_id": _tempProductId[pid] ?? pid,
        "variant_id": (vId != null && vId > 0) ? vId : null,
        "title": pTitle,
        "variant": pUnit,
        "image_url": pImg,
        "quantity": qty,
        "source": "temp",
      });
    });

    final draftOrderId = _toInt(first['draft_order_id']);
    final zoneId = _toInt(first['zone_id']); // if present

    final res = await api.createOrder(
      customerId: customerId,
      subscriptionTypeId: subscriptionTypeId,
      draftOrderId: draftOrderId > 0 ? draftOrderId : null,
      zoneId: zoneId > 0 ? zoneId : null,
      deliveryDate: widget.deliveryDate, // ✅ THIS IS THE FIX
      items: payloadItems,
    );

    // clear temp for this customer after success
    setState(() {
      _tempAdds.remove(customerId);
    });

    return res;
  }

  Future<void> _saveNagar({
    required MyWorkApi api,
    required int subscriptionTypeId,
    required List<dynamic> rows,
    required int headerIndex,
    required String headerTitle,
  }) async {
    if (_nagarSaving[headerTitle] == true) return;

    setState(() => _nagarSaving[headerTitle] = true);

    int created = 0;
    int already = 0;
    int failed = 0;

    try {
      // loop all customers until next header
      for (int i = headerIndex + 1; i < rows.length; i++) {
        final r = rows[i] as dynamic;

        if (r['type'] == 'header') break; // stop at next nagar

        final custItems = (r['items'] as List<dynamic>);
        if (custItems.isEmpty) continue;

        final first = custItems.first as dynamic;

        final customerId = _toInt(
          first['customer_id'] ??
              first['for_user_id'] ??
              first['user_id'] ??
              first['id'],
        );

        if (customerId <= 0) continue;

        // ✅ If already saved (green) and no changes, skip
        if (_isCustomerGreen(customerId)) continue;

        try {
          final res = await _createOrderForCustomer(
            api: api,
            customerId: customerId,
            subscriptionTypeId: subscriptionTypeId,
            first: first,
            items: custItems,
          );

          final st = (res['status'] ?? '').toString();
          if (st == 'already_exists') {
            already++;
          } else {
            created++;
          }

          // ✅ mark customer saved (green) after successful save
          _markCustomerSaved(customerId);
        } catch (_) {
          failed++;
        }
      }

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '$headerTitle: $created created, $already already, $failed failed',
          ),
        ),
      );

      await widget.onRefresh();
    } finally {
      setState(() => _nagarSaving[headerTitle] = false);
    }
  }

  Future<void> _saveAllOrders({
    required MyWorkApi api,
    required int subscriptionTypeId,
    required List<Map<String, dynamic>> rows,
  }) async {
    if (_saveAllSaving) return;

    setState(() => _saveAllSaving = true);

    int created = 0;
    int already = 0;
    int failed = 0;
    int skipped = 0;

    // Safety: same customer repeated ayithe once matrame save cheyyali.
    final processedCustomerIds = <int>{};

    try {
      for (final row in rows) {
        if (row['type'] != 'customer') continue;

        final items = (row['items'] as List<dynamic>? ?? const []);

        if (items.isEmpty) continue;

        final first = items.first as dynamic;

        final customerId = _toInt(
          first['customer_id'] ??
              first['for_user_id'] ??
              first['user_id'] ??
              first['id'],
        );

        if (customerId <= 0) {
          failed++;
          continue;
        }

        if (processedCustomerIds.contains(customerId)) {
          continue;
        }

        processedCustomerIds.add(customerId);

        // Already successfully saved and no new changes.
        if (_isCustomerGreen(customerId)) {
          skipped++;
          continue;
        }

        if (mounted) {
          setState(() => _custSaving[customerId] = true);
        }

        try {
          final res = await _createOrderForCustomer(
            api: api,
            customerId: customerId,
            subscriptionTypeId: subscriptionTypeId,
            first: first,
            items: items,
          );

          final status = (res['status'] ?? '').toString();

          if (status == 'already_exists') {
            already++;
          } else {
            created++;
          }

          if (mounted) {
            setState(() {
              _custSaved[customerId] = true;
              _custDirty[customerId] = false;
            });
          }
        } catch (e) {
          failed++;

          debugPrint('Save All failed for customer $customerId: $e');
        } finally {
          if (mounted) {
            setState(() => _custSaving[customerId] = false);
          }
        }
      }

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Save All: $created created, '
            '$already already, '
            '$skipped skipped, '
            '$failed failed',
          ),
        ),
      );

      // Refresh only once after processing all customers.
      await widget.onRefresh();
    } finally {
      if (mounted) {
        setState(() => _saveAllSaving = false);
      }
    }
  }

  @override
  void didUpdateWidget(covariant _TodayOrdersList oldWidget) {
    super.didUpdateWidget(oldWidget);

    // When date changes, future changes => reset all UI states
    if (oldWidget.future != widget.future) {
      _custSaved.clear();
      _custDirty.clear();
      _custSaving.clear();
      _nagarSaving.clear();
      _didRestoreServerState = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final api = widget.api;
    final onRefresh = widget.onRefresh;
    final future = widget.future;
    return RefreshIndicator(
      onRefresh: () async {
        _didRestoreServerState = false;
        await onRefresh();
      },
      child: FutureBuilder<List<dynamic>>(
        future: future,
        builder: (context, snap) {
          if (snap.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snap.hasError) {
            return ListView(
              children: [
                const SizedBox(height: 80),
                Center(child: Text('Error: ${snap.error}')),
              ],
            );
          }

          final list = snap.data ?? [];
          // ✅ RESTORE saved state after logout/login using server fields
          // ✅ RESTORE saved state after logout/login using server fields (run once per page load)
          // IMPORTANT: do NOT override local dirty edits.
          if (!_didRestoreServerState) {
            _didRestoreServerState = true;

            WidgetsBinding.instance.addPostFrameCallback((_) {
              bool changed = false;

              for (final raw in list) {
                final o = raw as dynamic;

                final int customerId = _toInt(
                  o['customer_id'] ??
                      o['for_user_id'] ??
                      o['user_id'] ??
                      o['id'],
                );

                final String ds = (o['delivery_status'] ?? '')
                    .toString()
                    .toLowerCase();
                final int todayOrderId = _toInt(
                  o['today_order_id'] ?? o['order_id'],
                );

                // ✅ GREEN only when delivered (NOT just because order exists)
                final bool shouldBeGreen = (ds == 'delivered');
                if (customerId > 0 && shouldBeGreen) {
                  // If user has already changed something locally, keep it orange.
                  if (_custDirty[customerId] == true) continue;

                  if ((_custSaved[customerId] ?? false) != true) {
                    _custSaved[customerId] = true;
                    changed = true;
                  }
                  if ((_custDirty[customerId] ?? false) != false) {
                    _custDirty[customerId] = false;
                    changed = true;
                  }
                }
              }

              if (changed && mounted) setState(() {});
            });
          }

          if (list.isEmpty) {
            return ListView(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 2, 12, 4),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: OutlinedButton.icon(
                      onPressed: _manualOrderSaving ? null : _openAddOrderSheet,
                      icon: const Icon(Icons.add),
                      label: Text(
                        _manualOrderSaving ? 'Adding...' : 'Add Order',
                      ),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: const Color(0xFF8A4B16),
                        side: const BorderSide(color: Color(0xFF8A4B16)),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(22),
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 80),
                const Center(child: Text('No milk orders for this date')),
              ],
            );
          }

          // ==========================
          // ✅ GROUP BY ADDRESS → then CUSTOMER
          // ==========================
          String _normAddr(String s) => s
              .toLowerCase()
              .replaceAll(RegExp(r'\s+'), ' ')
              .replaceAll(',', '')
              .trim();

          String _phoneNoPlusForGroup(String phone) {
            return phone.replaceAll('+', '').trim();
          }

          String _cleanAddressForGroup(String address, String phone) {
            var a = address.trim();
            if (phone.isNotEmpty) {
              a = a.replaceAll(phone, '').trim();
            }
            a = a.replaceAll(RegExp(r'\s*,\s*'), ', ');
            a = a.replaceAll(RegExp(r'(^,\s*|\s*,$)'), '').trim();
            return a;
          }

          // 1) Group raw rows by ADDRESS
          final Map<String, List<dynamic>> byAddress = {};

          for (final raw in list) {
            final o = raw as dynamic;

            final phone = _phoneNoPlusForGroup(
              (o['customer_phone'] ?? '').toString(),
            );
            final addressRaw = (o['address'] ?? '').toString();
            final addressClean = _cleanAddressForGroup(addressRaw, phone);

            final displayAddr = addressClean.isNotEmpty
                ? addressClean
                : 'Unknown Address';
            final key = _normAddr(displayAddr);

            byAddress.putIfAbsent(key, () => []).add(o);
          }

          // 2) Build a flat “rows” list: header row + customer rows
          final List<Map<String, dynamic>> rows = [];

          final addressKeys = byAddress.keys.toList()..sort();
          for (final addrKey in addressKeys) {
            final addressItems = byAddress[addrKey]!;
            final firstAddr = addressItems.first as dynamic;

            final phone = _phoneNoPlusForGroup(
              (firstAddr['customer_phone'] ?? '').toString(),
            );
            final addressRaw = (firstAddr['address'] ?? '').toString();
            final addressTitle =
                _cleanAddressForGroup(addressRaw, phone).isNotEmpty
                ? _cleanAddressForGroup(addressRaw, phone)
                : 'Unknown Address';

            // header row
            rows.add({'type': 'header', 'title': addressTitle});

            // inside this address → group by CUSTOMER (same logic you already had)
            final Map<String, List<dynamic>> customerGrouped = {};
            for (final raw2 in addressItems) {
              final o2 = raw2 as dynamic;

              final cid = (o2['customer_id'] ?? '').toString();
              final cphone = (o2['customer_phone'] ?? '').toString();
              final cname = (o2['customer_name'] ?? '').toString();

              final ckey = cid.isNotEmpty
                  ? cid
                  : '${cphone.trim()}|${cname.trim()}';
              customerGrouped.putIfAbsent(ckey, () => []).add(o2);
            }

            final customerGroups = customerGrouped.values.toList();
            for (final custItems in customerGroups) {
              rows.add({'type': 'customer', 'items': custItems});
            }
          }

          return ListView.builder(
            itemCount: rows.length + 1,
            itemBuilder: (_, index) {
              if (index == 0) {
                return _topActionButtons(api: api, rows: rows);
              }

              final row = rows[index - 1];

              // ✅ ADDRESS HEADER ROW
              if (row['type'] == 'header') {
                final title = (row['title'] ?? '').toString();
                final isSaving = _nagarSaving[title] ?? false;

                return Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          title,
                          style: const TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 14,
                          ),
                        ),
                      ),
                      ElevatedButton(
                        onPressed: isSaving
                            ? null
                            : () => _saveNagar(
                                api: api,
                                subscriptionTypeId: widget.subscriptionTypeId,
                                rows: rows,
                                headerIndex: index,
                                headerTitle: title,
                              ),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFFFF9800),
                          foregroundColor: Colors.white,
                          elevation: 2,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(24),
                          ),
                        ),
                        child: isSaving
                            ? const SizedBox(
                                width: 14,
                                height: 14,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Text('Save Nagar'),
                      ),
                    ],
                  ),
                );
              }

              // ✅ CUSTOMER ROW (your existing UI continues below)
              final items = (row['items'] as List<dynamic>);
              // final first = items.first as dynamic;

              final first = items.first as dynamic;
              int _toInt(dynamic v) {
                if (v == null) return 0;
                if (v is num) return v.toInt();
                return int.tryParse(v.toString()) ?? 0;
              }

              // ==========================
              // ✅ HELPERS (kept)
              // ==========================
              String _phoneNoPlus(String phone) {
                return phone.replaceAll('+', '').trim();
              }

              String cleanAddress(String address, String phone) {
                var a = address.trim();
                if (phone.isNotEmpty) {
                  a = a.replaceAll(phone, '').trim();
                }
                a = a.replaceAll(RegExp(r'\s*,\s*'), ', ');
                a = a.replaceAll(RegExp(r'(^,\s*|\s*,$)'), '').trim();
                return a;
              }

              final customer = (first['customer_name'] ?? 'Customer')
                  .toString();
              final phone = (first['customer_phone'] ?? '').toString();
              final phoneClean = _phoneNoPlus(phone);

              // if your API sends nagar separately, you can append it here if you want:
              final address = (first['address'] ?? '').toString();
              final addressClean = cleanAddress(address, phoneClean);

              final addressLine = [
                if (addressClean.isNotEmpty) addressClean,
              ].join(', ');

              final customerId = _toInt(
                first['customer_id'] ??
                    first['for_user_id'] ??
                    first['user_id'] ??
                    first['id'],
              );
              final List<String> pendingDates = (() {
                final raw = first['pending_dates'];

                if (raw is List) {
                  return raw
                      .map((e) => e.toString())
                      .where((s) => s.isNotEmpty)
                      .toList();
                }

                if (raw is String) {
                  // if backend sends "2026-02-07,2026-01-19"
                  return raw
                      .split(',')
                      .map((e) => e.trim())
                      .where((s) => s.isNotEmpty)
                      .toSet()
                      .toList();
                }

                return <String>[];
              })();

              // ✅ ALWAYS use tab’s subscription type
              final subscriptionTypeId = widget.subscriptionTypeId;
              final String defaultTempUnit =
                  'pcs'; // ✅ fallback if backend doesn't send unit

              // ✅ KEEP local maps OUTSIDE builder (important)
              // final Map<String, int> qtyMap = {};
              // final Map<String, bool> savingMap = {};

              int _initialQty(dynamic o) {
                final v = o['qty'];
                if (v is num) return v.round().clamp(0, 9999);
                final n = int.tryParse((v ?? '').toString()) ?? 0;
                return n.clamp(0, 9999);
              }

              String _idKey(dynamic o) {
                final orderItemId = o['order_item_id'];
                if (orderItemId != null && orderItemId.toString().isNotEmpty) {
                  return 'oi_${orderItemId.toString()}';
                }

                final orderId = o['today_order_id'] ?? o['order_id'];
                final doiId = o['draft_order_item_id'] ?? o['draft_order_id'];
                final productId = o['product_id'] ?? '';
                final variantId = o['variant_id'] ?? '';
                final date = o['actuals_date'] ?? o['delivery_date'] ?? '';

                return '${orderId}_${doiId}_${productId}_${variantId}_${date}';
              }

              Future<void> _saveQty(
                dynamic o,
                void Function(VoidCallback fn) setLocalState,
              ) async {
                final idKey = _idKey(o);
                setLocalState(() => savingMap[idKey] = true);

                try {
                  final qtyInt = qtyMap[idKey] ?? _initialQty(o);

                  final itemId =
                      (o['draft_order_item_id'] as num?)?.toInt() ?? 0;

                  await api.updateItemQty(
                    draftOrderItemId: itemId,
                    qty: qtyInt,
                  );
                  ScaffoldMessenger.of(
                    context,
                  ).showSnackBar(const SnackBar(content: Text('Saved')));
                } catch (e) {
                  ScaffoldMessenger.of(
                    context,
                  ).showSnackBar(SnackBar(content: Text('Save failed: $e')));
                } finally {
                  setLocalState(() => savingMap[idKey] = false);
                }
              }

              Future<void> _openAddItemSheet(
                void Function(VoidCallback fn) setLocalState,
              ) async {
                if (customerId <= 0 || subscriptionTypeId <= 0) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text(
                        'Missing customer_id / subscription_type_id',
                      ),
                    ),
                  );
                  return;
                }

                showModalBottomSheet(
                  context: context,
                  isScrollControlled: true,
                  builder: (_) {
                    return SafeArea(
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: FutureBuilder<Map<String, dynamic>>(
                          // ✅ first load: subtypes (and maybe products also, but we will fetch products again by subtype)
                          future: api.fetchAddItemOptions(
                            customerId: customerId,
                            subscriptionTypeId: subscriptionTypeId,
                          ),
                          builder: (context, snap) {
                            if (snap.connectionState ==
                                ConnectionState.waiting) {
                              return const SizedBox(
                                height: 220,
                                child: Center(
                                  child: CircularProgressIndicator(),
                                ),
                              );
                            }
                            if (snap.hasError) {
                              return SizedBox(
                                height: 220,
                                child: Center(
                                  child: Text('Error: ${snap.error}'),
                                ),
                              );
                            }

                            final data = snap.data ?? {};
                            final subTypes = (data['sub_types'] as List?) ?? [];

                            if (subTypes.isEmpty) {
                              return const SizedBox(
                                height: 220,
                                child: Center(child: Text('No subtypes found')),
                              );
                            }

                            // ✅ keep everything in SAME sheet
                            // ✅ keep state OUTSIDE builder (this is the fix)
                            String selectedSlug =
                                ((subTypes.first as dynamic)['slug'] ?? '')
                                    .toString();
                            String selectedName =
                                ((subTypes.first as dynamic)['name'] ??
                                        'Subtype')
                                    .toString();

                            final searchCtrl = TextEditingController();

                            // ✅ 1. declare function FIRST
                            Future<List<dynamic>> _fetchProductsBySlug(
                              String slug,
                            ) async {
                              final data = await api.fetchAddItemOptions(
                                customerId: customerId,
                                subscriptionTypeId: subscriptionTypeId,
                                subtypeSlug: slug,
                              );
                              return (data['products'] as List?) ?? [];
                            }

                            // ✅ 2. THEN use it
                            Future<List<dynamic>> productsFuture =
                                _fetchProductsBySlug(selectedSlug);

                            final Map<int, bool> selectedMap = {};
                            final Map<int, TextEditingController> qtyCtrls = {};
                            final Map<int, bool> addingMap = {};

                            TextEditingController _qtyCtrlFor(int pid) {
                              return qtyCtrls.putIfAbsent(
                                pid,
                                () => TextEditingController(text: '1'),
                              );
                            }

                            int _readQty(int pid) {
                              final v =
                                  int.tryParse(_qtyCtrlFor(pid).text.trim()) ??
                                  1;
                              return v.clamp(1, 9999);
                            }

                            return StatefulBuilder(
                              builder: (context, setSheetState) {
                                TextEditingController _qtyCtrlFor(int pid) {
                                  return qtyCtrls.putIfAbsent(
                                    pid,
                                    () => TextEditingController(text: '1'),
                                  );
                                }

                                int _readQty(int pid) {
                                  final v =
                                      int.tryParse(
                                        _qtyCtrlFor(pid).text.trim(),
                                      ) ??
                                      1;
                                  return v.clamp(1, 9999);
                                }

                                // ✅ ADD THIS HERE (TOP)
                                void _toggle(int pid) {
                                  setSheetState(() {
                                    selectedMap[pid] =
                                        !(selectedMap[pid] ?? false);
                                    if (selectedMap[pid] == true) {
                                      _qtyCtrlFor(
                                        pid,
                                      ); // ensure qty controller exists
                                    }
                                  });
                                }

                                return SizedBox(
                                  height:
                                      MediaQuery.of(context).size.height * 0.8,
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      // ✅ Heading center
                                      const Center(
                                        child: Text(
                                          'Subtypes',
                                          style: TextStyle(
                                            fontSize: 16,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(height: 12),

                                      // ✅ Search box (2nd)
                                      TextField(
                                        controller: searchCtrl,
                                        decoration: InputDecoration(
                                          hintText: 'Search products...',
                                          prefixIcon: const Icon(Icons.search),
                                          border: OutlineInputBorder(
                                            borderRadius: BorderRadius.circular(
                                              10,
                                            ),
                                          ),
                                          isDense: true,
                                        ),
                                        onChanged: (_) => setSheetState(
                                          () {},
                                        ), // ✅ only filter UI
                                      ),

                                      const SizedBox(height: 12),

                                      // ✅ Dropdown (3rd)
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 12,
                                          vertical: 4,
                                        ),
                                        decoration: BoxDecoration(
                                          border: Border.all(
                                            color: Colors.black12,
                                          ),
                                          borderRadius: BorderRadius.circular(
                                            10,
                                          ),
                                        ),
                                        child: DropdownButtonHideUnderline(
                                          child: DropdownButton<String>(
                                            value: selectedSlug,
                                            isExpanded: true,
                                            icon: const Icon(
                                              Icons.keyboard_arrow_down,
                                            ),
                                            items: subTypes.map((s) {
                                              final st = s as dynamic;
                                              final slug = (st['slug'] ?? '')
                                                  .toString();
                                              final name =
                                                  (st['name'] ?? 'Subtype')
                                                      .toString();
                                              return DropdownMenuItem<String>(
                                                value: slug,
                                                child: Text(name),
                                              );
                                            }).toList(),
                                            onChanged: (v) {
                                              if (v == null) return;
                                              final found =
                                                  subTypes.firstWhere(
                                                        (e) =>
                                                            ((e as dynamic)['slug'] ??
                                                                    '')
                                                                .toString() ==
                                                            v,
                                                        orElse: () =>
                                                            subTypes.first,
                                                      )
                                                      as dynamic;

                                              setSheetState(() {
                                                selectedSlug = v;
                                                selectedName =
                                                    (found['name'] ?? 'Subtype')
                                                        .toString();

                                                // ✅ IMPORTANT: CHANGE future here
                                                productsFuture =
                                                    _fetchProductsBySlug(
                                                      selectedSlug,
                                                    );
                                              });
                                            },
                                          ),
                                        ),
                                      ),

                                      const SizedBox(height: 8),
                                      Text(
                                        'Products in: $selectedName',
                                        style: const TextStyle(
                                          fontWeight: FontWeight.w600,
                                          color: Colors.black54,
                                        ),
                                      ),
                                      const SizedBox(height: 8),

                                      // ✅ Products list
                                      Expanded(
                                        child: FutureBuilder<List<dynamic>>(
                                          future: productsFuture,
                                          builder: (context, psnap) {
                                            if (psnap.connectionState ==
                                                ConnectionState.waiting) {
                                              return const Center(
                                                child:
                                                    CircularProgressIndicator(),
                                              );
                                            }

                                            if (psnap.hasError) {
                                              return Center(
                                                child: Text(
                                                  'Error: ${psnap.error}',
                                                ),
                                              );
                                            }

                                            final all = psnap.data ?? [];

                                            // ✅ filter by search text
                                            final q = searchCtrl.text
                                                .trim()
                                                .toLowerCase();
                                            final products = q.isEmpty
                                                ? all
                                                : all.where((p) {
                                                    final t = (p['title'] ?? '')
                                                        .toString()
                                                        .toLowerCase();
                                                    return t.contains(q);
                                                  }).toList();

                                            if (products.isEmpty) {
                                              return const Center(
                                                child: Text(
                                                  'No products found',
                                                ),
                                              );
                                            }

                                            return ListView.builder(
                                              itemCount: products.length,
                                              itemBuilder: (_, i) {
                                                final p =
                                                    products[i] as dynamic;

                                                debugPrint(
                                                  'ADD ITEM API ROW => $p',
                                                );

                                                final productId =
                                                    (p['product_id'] is num)
                                                    ? (p['product_id'] as num)
                                                          .toInt()
                                                    : int.tryParse(
                                                            (p['product_id'] ??
                                                                    '0')
                                                                .toString(),
                                                          ) ??
                                                          0;

                                                final int? variantId =
                                                    (p['variant_id'] is num)
                                                    ? (p['variant_id'] as num)
                                                          .toInt()
                                                    : int.tryParse(
                                                        (p['variant_id'] ?? '')
                                                            .toString(),
                                                      );

                                                final int? defaultVariantId =
                                                    (p['default_variant_id']
                                                        is num)
                                                    ? (p['default_variant_id']
                                                              as num)
                                                          .toInt()
                                                    : int.tryParse(
                                                        (p['default_variant_id'] ??
                                                                '')
                                                            .toString(),
                                                      );

                                                final int? useVariantId =
                                                    variantId ??
                                                    defaultVariantId;

                                                final title =
                                                    (p['title'] ??
                                                            p['variant_title'] ??
                                                            'Product')
                                                        .toString();
                                                final img = (p['img_src'] ?? '')
                                                    .toString();

                                                final unitRaw =
                                                    (p['unit'] ??
                                                            p['unit_title'] ??
                                                            p['uom'] ??
                                                            '')
                                                        .toString();
                                                final unit =
                                                    unitRaw.trim().isEmpty
                                                    ? defaultTempUnit
                                                    : unitRaw.trim();
                                                final rowKey =
                                                    useVariantId ?? productId;

                                                final isSelected =
                                                    selectedMap[rowKey] ??
                                                    false;
                                                final qtyCtrl = _qtyCtrlFor(
                                                  rowKey,
                                                );
                                                final isAdding =
                                                    addingMap[rowKey] ?? false;

                                                return Padding(
                                                  padding:
                                                      const EdgeInsets.symmetric(
                                                        vertical: 6,
                                                      ),
                                                  child: Row(
                                                    children: [
                                                      Checkbox(
                                                        value: isSelected,
                                                        onChanged: (_) =>
                                                            _toggle(rowKey),
                                                      ),

                                                      Expanded(
                                                        child: InkWell(
                                                          onTap: () =>
                                                              _toggle(rowKey),
                                                          child: Row(
                                                            children: [
                                                              ClipRRect(
                                                                borderRadius:
                                                                    BorderRadius.circular(
                                                                      8,
                                                                    ),
                                                                child:
                                                                    img.isEmpty
                                                                    ? Container(
                                                                        width:
                                                                            42,
                                                                        height:
                                                                            42,
                                                                        color: const Color(
                                                                          0xFFEAEAEA,
                                                                        ),
                                                                        child: const Icon(
                                                                          Icons
                                                                              .local_drink,
                                                                          size:
                                                                              18,
                                                                        ),
                                                                      )
                                                                    : Image.network(
                                                                        img,
                                                                        width:
                                                                            42,
                                                                        height:
                                                                            42,
                                                                        fit: BoxFit
                                                                            .cover,
                                                                      ),
                                                              ),
                                                              const SizedBox(
                                                                width: 10,
                                                              ),
                                                              Expanded(
                                                                child: Text(
                                                                  title,
                                                                  maxLines: 2,
                                                                  overflow:
                                                                      TextOverflow
                                                                          .ellipsis,
                                                                ),
                                                              ),
                                                            ],
                                                          ),
                                                        ),
                                                      ),

                                                      const SizedBox(width: 8),

                                                      SizedBox(
                                                        width: 50,
                                                        child: TextField(
                                                          controller: qtyCtrl,
                                                          enabled:
                                                              isSelected &&
                                                              !isAdding,
                                                          keyboardType:
                                                              TextInputType
                                                                  .number,
                                                          textAlign:
                                                              TextAlign.center,
                                                          decoration:
                                                              const InputDecoration(
                                                                isDense: true,
                                                              ),
                                                        ),
                                                      ),

                                                      const SizedBox(width: 8),

                                                      ElevatedButton(
                                                        onPressed:
                                                            (!isSelected ||
                                                                isAdding)
                                                            ? null
                                                            : () async {
                                                                if (productId <=
                                                                    0) {
                                                                  ScaffoldMessenger.of(
                                                                    context,
                                                                  ).showSnackBar(
                                                                    const SnackBar(
                                                                      content: Text(
                                                                        'Invalid product id',
                                                                      ),
                                                                    ),
                                                                  );
                                                                  return;
                                                                }

                                                                final qty =
                                                                    _readQty(
                                                                      rowKey,
                                                                    );

                                                                try {
                                                                  setSheetState(
                                                                    () =>
                                                                        addingMap[rowKey] =
                                                                            true,
                                                                  );

                                                                  // ✅ TEMP ADD ONLY (no backend)
                                                                  setState(() {
                                                                    final m = _tempAdds.putIfAbsent(
                                                                      customerId,
                                                                      () =>
                                                                          <
                                                                            int,
                                                                            int
                                                                          >{}, // ✅ FIX
                                                                    );
                                                                    m[rowKey] =
                                                                        (m[rowKey] ??
                                                                            0) +
                                                                        qty;
                                                                    final vm = _tempVariant.putIfAbsent(
                                                                      customerId,
                                                                      () =>
                                                                          <
                                                                            int,
                                                                            int?
                                                                          >{}, // ✅ FIX
                                                                    );
                                                                    vm[rowKey] =
                                                                        useVariantId; // ✅ store variant id for that product

                                                                    _tempProductId[rowKey] =
                                                                        productId;
                                                                    _tempTitle[rowKey] =
                                                                        title;
                                                                    _tempImg[rowKey] =
                                                                        img;
                                                                    _tempUnit[rowKey] =
                                                                        unit;

                                                                    // ✅ mark customer as changed after save
                                                                    _custDirty[customerId] =
                                                                        true;
                                                                    _custSaved.putIfAbsent(
                                                                      customerId,
                                                                      () =>
                                                                          false,
                                                                    );
                                                                  });

                                                                  // close popup so you can see it in customer card
                                                                  if (context
                                                                      .mounted)
                                                                    Navigator.pop(
                                                                      context,
                                                                    );

                                                                  ScaffoldMessenger.of(
                                                                    context,
                                                                  ).showSnackBar(
                                                                    SnackBar(
                                                                      content: Text(
                                                                        'Added: $title x$qty',
                                                                      ),
                                                                    ),
                                                                  );

                                                                  setSheetState(() {
                                                                    selectedMap[rowKey] =
                                                                        false;
                                                                    qtyCtrl.text =
                                                                        '1';
                                                                  });
                                                                } catch (e) {
                                                                  ScaffoldMessenger.of(
                                                                    context,
                                                                  ).showSnackBar(
                                                                    SnackBar(
                                                                      content: Text(
                                                                        'Add failed: $e',
                                                                      ),
                                                                    ),
                                                                  );
                                                                } finally {
                                                                  setSheetState(
                                                                    () => addingMap[rowKey] =
                                                                        false,
                                                                  );
                                                                }
                                                              },

                                                        child: isAdding
                                                            ? const SizedBox(
                                                                width: 14,
                                                                height: 14,
                                                                child:
                                                                    CircularProgressIndicator(
                                                                      strokeWidth:
                                                                          2,
                                                                    ),
                                                              )
                                                            : const Text('Add'),
                                                      ),
                                                    ],
                                                  ),
                                                );
                                              },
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
                        ),
                      ),
                    );
                  },
                );
              }

              return StatefulBuilder(
                builder: (context, setLocalState) {
                  return Card(
                    margin: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 6,
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          // =======================
                          // 1️⃣ CUSTOMER HEADER ROW
                          // =======================
                          Row(
                            children: [
                              Expanded(
                                flex: 3,
                                child: Text(
                                  customer,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w600,
                                    fontSize: 13,
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),

                              Expanded(
                                flex: 3,
                                child: Text(
                                  phoneClean,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w600,
                                    fontSize: 12,
                                    color: Color.fromARGB(213, 0, 0, 0),
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),

                              // ✅ RIGHT SIDE: Pending dropdown (if exists) else show addressLine
                              if (pendingDates.isNotEmpty)
                                Expanded(
                                  flex: 4,
                                  child: Align(
                                    alignment: Alignment.centerRight,
                                    child: PopupMenuButton<String>(
                                      onSelected: (d) {
                                        debugPrint('Pending date selected: $d');
                                      },
                                      itemBuilder: (context) =>
                                          pendingDates.map((d) {
                                            return PopupMenuItem<String>(
                                              value: d,
                                              child: Text(d),
                                            );
                                          }).toList(),
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 8,
                                          vertical: 4,
                                        ),
                                        decoration: BoxDecoration(
                                          borderRadius: BorderRadius.circular(
                                            12,
                                          ),
                                          border: Border.all(
                                            color: Colors.orange,
                                          ),
                                        ),
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Text(
                                              'Pending (${pendingDates.length})',
                                              style: const TextStyle(
                                                fontSize: 11,
                                              ),
                                            ),
                                            const Icon(
                                              Icons.arrow_drop_down,
                                              size: 16,
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                )
                              else if (addressLine.isNotEmpty)
                                Expanded(
                                  flex: 4,
                                  child: Text(
                                    addressLine,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w600,
                                      fontSize: 12,
                                      color: Color.fromARGB(213, 0, 0, 0),
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                            ],
                          ),

                          const SizedBox(height: 10),
                          const Divider(height: 1),
                          const SizedBox(height: 10),

                          // =======================
                          // 2️⃣ ITEMS LIST (many)
                          // =======================
                          ...items.map((rawItem) {
                            final o = rawItem as dynamic;

                            final productTitle =
                                (o['product_title'] ??
                                        o['product_name'] ??
                                        'Product')
                                    .toString()
                                    .trim();

                            final variantTitle =
                                (o['variant_title'] ??
                                        o['variant_name'] ??
                                        o['variant'] ??
                                        '')
                                    .toString()
                                    .trim();

                            final imageUrl =
                                (o['image_url'] ?? o['img_src'] ?? '')
                                    .toString();

                            final unit = (o['unit'] ?? '').toString();

                            final freq = (o['frequency_type'] ?? '').toString();
                            final status = (o['item_status'] ?? '').toString();

                            final title =
                                variantTitle.isNotEmpty &&
                                    variantTitle.toLowerCase() !=
                                        'default title'
                                ? variantTitle
                                : productTitle;

                            final statusText = status.isEmpty
                                ? ''
                                : (status == 'active' ? 'Active' : status);

                            final idKey = _idKey(o);
                            qtyMap[idKey] ??= _initialQty(o);
                            savingMap[idKey] ??= false;

                            return Padding(
                              padding: const EdgeInsets.only(bottom: 12),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  ClipRRect(
                                    borderRadius: BorderRadius.circular(10),
                                    child: imageUrl.isEmpty
                                        ? Container(
                                            width: 48,
                                            height: 48,
                                            color: const Color(0xFFEAEAEA),
                                            child: const Icon(
                                              Icons.local_drink,
                                              size: 20,
                                            ),
                                          )
                                        : Image.network(
                                            imageUrl,
                                            width: 48,
                                            height: 48,
                                            fit: BoxFit.cover,
                                            errorBuilder: (_, __, ___) =>
                                                Container(
                                                  width: 48,
                                                  height: 48,
                                                  color: const Color(
                                                    0xFFEAEAEA,
                                                  ),
                                                  child: const Icon(
                                                    Icons.local_drink,
                                                    size: 20,
                                                  ),
                                                ),
                                          ),
                                  ),
                                  const SizedBox(width: 16),

                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          title,
                                          style: const TextStyle(
                                            fontWeight: FontWeight.w600,
                                            fontSize: 14,
                                          ),
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                        const SizedBox(height: 6),

                                        // Daily, Active   [- qty pcs +]   Save
                                        Row(
                                          children: [
                                            Expanded(
                                              child: Wrap(
                                                crossAxisAlignment:
                                                    WrapCrossAlignment.center,
                                                spacing: 10,
                                                children: [
                                                  if (freq.isNotEmpty)
                                                    Text(
                                                      _prettyFreq(freq),
                                                      style: const TextStyle(
                                                        fontWeight:
                                                            FontWeight.w500,
                                                        fontSize: 13,
                                                        color: Colors.black54,
                                                      ),
                                                    ),
                                                  if (statusText.isNotEmpty)
                                                    Text(
                                                      statusText,
                                                      style: const TextStyle(
                                                        fontWeight:
                                                            FontWeight.w500,
                                                        fontSize: 13,
                                                        color: Colors.black54,
                                                      ),
                                                    ),
                                                  Row(
                                                    mainAxisSize:
                                                        MainAxisSize.min,
                                                    children: [
                                                      IconButton(
                                                        visualDensity:
                                                            VisualDensity
                                                                .compact,
                                                        padding:
                                                            EdgeInsets.zero,
                                                        constraints:
                                                            const BoxConstraints(
                                                              minWidth: 28,
                                                              minHeight: 28,
                                                            ),
                                                        icon: const Icon(
                                                          Icons.remove,
                                                          size: 18,
                                                        ),
                                                        onPressed: () =>
                                                            setLocalState(() {
                                                              final current =
                                                                  qtyMap[idKey] ??
                                                                  _initialQty(
                                                                    o,
                                                                  );

                                                              if (current > 0) {
                                                                qtyMap[idKey] =
                                                                    current - 1;
                                                                _markCustomerDirty(
                                                                  customerId,
                                                                );
                                                              }
                                                            }),
                                                      ),

                                                      Builder(
                                                        builder: (_) {
                                                          final shownQty =
                                                              qtyMap[idKey] ??
                                                              _initialQty(o);
                                                          return Text(
                                                            '$shownQty $unit',
                                                            style: const TextStyle(
                                                              fontWeight:
                                                                  FontWeight
                                                                      .w700,
                                                              fontSize: 16,
                                                              color:
                                                                  Color.fromARGB(
                                                                    221,
                                                                    0,
                                                                    0,
                                                                    0,
                                                                  ),
                                                            ),
                                                          );
                                                        },
                                                      ),
                                                      IconButton(
                                                        visualDensity:
                                                            VisualDensity
                                                                .compact,
                                                        padding:
                                                            EdgeInsets.zero,
                                                        constraints:
                                                            const BoxConstraints(
                                                              minWidth: 28,
                                                              minHeight: 28,
                                                            ),
                                                        icon: const Icon(
                                                          Icons.add,
                                                          size: 18,
                                                        ),
                                                        onPressed: () =>
                                                            setLocalState(() {
                                                              qtyMap[idKey] =
                                                                  (qtyMap[idKey] ??
                                                                      1) +
                                                                  1;
                                                              _markCustomerDirty(
                                                                customerId,
                                                              );
                                                            }),
                                                      ),
                                                    ],
                                                  ),
                                                ],
                                              ),
                                            ),
                                            const SizedBox(width: 10),
                                            // ElevatedButton(
                                            //   onPressed:
                                            //       (savingMap[idKey] ?? false)
                                            //       ? null
                                            //       : () => _saveQty(
                                            //           o,
                                            //           setLocalState,
                                            //         ),
                                            //   style: ElevatedButton.styleFrom(
                                            //     padding:
                                            //         const EdgeInsets.symmetric(
                                            //           horizontal: 14,
                                            //           vertical: 10,
                                            //         ),
                                            //     minimumSize: const Size(70, 36),
                                            //   ),
                                            //   child: (savingMap[idKey] ?? false)
                                            //       ? const SizedBox(
                                            //           width: 16,
                                            //           height: 16,
                                            //           child:
                                            //               CircularProgressIndicator(
                                            //                 strokeWidth: 2,
                                            //               ),
                                            //         )
                                            //       : const Text('Save'),
                                            // ),
                                          ],
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            );
                          }).toList(),

                          Builder(
                            builder: (context) {
                              final temp = _tempAdds[customerId] ?? {};
                              if (temp.isEmpty) return const SizedBox.shrink();

                              return Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const SizedBox(height: 6),
                                  const Divider(height: 1),
                                  const SizedBox(height: 8),
                                  const Text(
                                    'Added (Temporary)',
                                    style: TextStyle(
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  const SizedBox(height: 8),

                                  ...temp.entries.map((e) {
                                    final pid = e.key;
                                    final qty = e.value;
                                    final title = _tempTitle[pid] ?? 'Product';
                                    final img = _tempImg[pid] ?? '';

                                    return Padding(
                                      padding: const EdgeInsets.only(
                                        bottom: 10,
                                      ),
                                      child: Row(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          ClipRRect(
                                            borderRadius: BorderRadius.circular(
                                              10,
                                            ),
                                            child: img.isEmpty
                                                ? Container(
                                                    width: 48,
                                                    height: 48,
                                                    color: const Color(
                                                      0xFFEAEAEA,
                                                    ),
                                                    child: const Icon(
                                                      Icons.local_drink,
                                                      size: 20,
                                                    ),
                                                  )
                                                : Image.network(
                                                    img,
                                                    width: 48,
                                                    height: 48,
                                                    fit: BoxFit.cover,
                                                  ),
                                          ),
                                          const SizedBox(width: 16),

                                          Expanded(
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              children: [
                                                Text(
                                                  title,
                                                  maxLines: 2,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: const TextStyle(
                                                    fontWeight: FontWeight.w600,
                                                    fontSize: 14,
                                                  ),
                                                ),
                                                const SizedBox(height: 6),

                                                // ✅ controls BELOW (like normal items)
                                                Row(
                                                  mainAxisSize:
                                                      MainAxisSize.min,
                                                  crossAxisAlignment:
                                                      CrossAxisAlignment.center,
                                                  children: [
                                                    // ➖ minus
                                                    InkWell(
                                                      onTap: () =>
                                                          setLocalState(() {
                                                            final cur =
                                                                temp[pid] ?? 0;
                                                            if (cur <= 1) {
                                                              temp.remove(pid);
                                                            } else {
                                                              temp[pid] =
                                                                  cur - 1;
                                                            }
                                                          }),
                                                      child: Container(
                                                        width: 26,
                                                        height: 26,
                                                        decoration:
                                                            BoxDecoration(
                                                              shape: BoxShape
                                                                  .circle,
                                                              border: Border.all(
                                                                color: Colors
                                                                    .black45,
                                                              ),
                                                            ),
                                                        alignment:
                                                            Alignment.center,
                                                        child: const Icon(
                                                          Icons.remove,
                                                          size: 14,
                                                        ),
                                                      ),
                                                    ),

                                                    const SizedBox(width: 10),

                                                    // 🔢 qty
                                                    Text(
                                                      '$qty',
                                                      style: const TextStyle(
                                                        fontWeight:
                                                            FontWeight.w800,
                                                        fontSize: 16,
                                                      ),
                                                    ),

                                                    const SizedBox(width: 10),

                                                    // ➕ plus
                                                    InkWell(
                                                      onTap: () =>
                                                          setLocalState(() {
                                                            temp[pid] =
                                                                (temp[pid] ??
                                                                    0) +
                                                                1;
                                                          }),
                                                      child: Container(
                                                        width: 26,
                                                        height: 26,
                                                        decoration:
                                                            BoxDecoration(
                                                              shape: BoxShape
                                                                  .circle,
                                                              border: Border.all(
                                                                color: Colors
                                                                    .black45,
                                                              ),
                                                            ),
                                                        alignment:
                                                            Alignment.center,
                                                        child: const Icon(
                                                          Icons.add,
                                                          size: 14,
                                                        ),
                                                      ),
                                                    ),

                                                    const SizedBox(width: 10),

                                                    // 🧾 unit
                                                    Text(
                                                      (_tempUnit[pid] ??
                                                          defaultTempUnit),
                                                      style: const TextStyle(
                                                        fontWeight:
                                                            FontWeight.w600,
                                                        fontSize: 16,
                                                        color: Color.fromARGB(
                                                          223,
                                                          0,
                                                          0,
                                                          0,
                                                        ),
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                              ],
                                            ),
                                          ),
                                        ],
                                      ),
                                    );
                                  }).toList(),
                                ],
                              );
                            },
                          ),

                          const Divider(height: 1),
                          const SizedBox(height: 10),

                          // =======================
                          // 3️⃣ ADD ITEM BUTTON
                          // =======================
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              OutlinedButton.icon(
                                onPressed: () =>
                                    _openAddItemSheet(setLocalState),
                                icon: const Icon(Icons.add),
                                label: const Text('Add Item'),
                              ),
                              ElevatedButton(
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: _customerSaveColor(
                                    customerId,
                                  ),
                                ),
                                onPressed: (_custSaving[customerId] == true)
                                    ? null
                                    : () async {
                                        setState(
                                          () => _custSaving[customerId] = true,
                                        );

                                        try {
                                          // ✅ build payload items = existing items + temporary added items
                                          final List<Map<String, dynamic>>
                                          payloadItems = [];

                                          // 1) EXISTING items (already in card)
                                          for (final rawItem in items) {
                                            final o = rawItem as dynamic;
                                            final idKey = _idKey(o);

                                            final productId = _toInt(
                                              o['product_id'],
                                            );
                                            final variantId = _toInt(
                                              o['variant_id'],
                                            ); // might be 0
                                            final qty =
                                                qtyMap[idKey] ?? _initialQty(o);

                                            final title =
                                                (o['product_title'] ??
                                                        o['title'] ??
                                                        'Item')
                                                    .toString();
                                            final variantTitle =
                                                (o['variant_title'] ??
                                                        o['variant'] ??
                                                        '')
                                                    .toString();
                                            final imageUrl =
                                                (o['image_url'] ??
                                                        o['img_src'] ??
                                                        '')
                                                    .toString();

                                            payloadItems.add({
                                              "product_id": productId > 0
                                                  ? productId
                                                  : null,
                                              "variant_id": variantId > 0
                                                  ? variantId
                                                  : null,
                                              "title": title,
                                              "variant": variantTitle,
                                              "image_url": imageUrl,
                                              "quantity": qty,
                                              "source": "existing",
                                              "draft_order_item_id": _toInt(
                                                o['draft_order_item_id'],
                                              ), // optional
                                            });
                                          }

                                          // 2) TEMP items (Added Temporary)
                                          final temp =
                                              _tempAdds[customerId] ?? {};
                                          temp.forEach((pid, qty) {
                                            final pTitle =
                                                _tempTitle[pid] ?? 'Item';
                                            final pImg = _tempImg[pid] ?? '';
                                            final pUnit =
                                                _tempUnit[pid] ??
                                                defaultTempUnit;

                                            final vId =
                                                _tempVariant[customerId]?[pid];

                                            payloadItems.add({
                                              "product_id":
                                                  _tempProductId[pid] ?? pid,
                                              "variant_id":
                                                  (vId != null && vId > 0)
                                                  ? vId
                                                  : null,
                                              "title": pTitle,
                                              "variant": pUnit,
                                              "image_url": pImg,
                                              "quantity": qty,
                                              "source": "temp",
                                            });
                                          });

                                          if (payloadItems.isEmpty) {
                                            ScaffoldMessenger.of(
                                              context,
                                            ).showSnackBar(
                                              const SnackBar(
                                                content: Text(
                                                  'No items to save',
                                                ),
                                              ),
                                            );
                                            return;
                                          }

                                          final draftOrderId = _toInt(
                                            first['draft_order_id'],
                                          );
                                          final zoneId = _toInt(
                                            first['zone_id'],
                                          ); // if present

                                          final res = await api.createOrder(
                                            customerId: customerId,
                                            subscriptionTypeId:
                                                subscriptionTypeId,
                                            draftOrderId: draftOrderId > 0
                                                ? draftOrderId
                                                : null,
                                            zoneId: zoneId > 0 ? zoneId : null,
                                            deliveryDate: widget
                                                .deliveryDate, // ✅ NOW VALID
                                            items: payloadItems,
                                          );

                                          // ✅ clear temp items for this customer after success
                                          setState(() {
                                            _tempAdds.remove(customerId);
                                          });

                                          ScaffoldMessenger.of(
                                            context,
                                          ).showSnackBar(
                                            SnackBar(
                                              content: Text(
                                                'Order created (#${res['order_id']})',
                                              ),
                                            ),
                                          );

                                          // ✅ refresh list
                                          await widget.onRefresh();

                                          // ✅ mark this customer as saved (green) after successful save
                                          _markCustomerSaved(customerId);
                                        } catch (e) {
                                          ScaffoldMessenger.of(
                                            context,
                                          ).showSnackBar(
                                            SnackBar(
                                              content: Text('Save failed: $e'),
                                            ),
                                          );
                                        } finally {
                                          setState(
                                            () =>
                                                _custSaving[customerId] = false,
                                          );
                                        }
                                      },

                                child: const Text('Save'),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  );
                },
              );
            },
          );
        },
      ),
    );
  }
}

class _TasksList extends StatelessWidget {
  final Future<List<WorkTask>> future;
  final Future<void> Function() onRefresh;
  final void Function(WorkTask task) onMore;
  final bool completedMode;

  const _TasksList({
    required this.future,
    required this.onRefresh,
    required this.onMore,
    this.completedMode = false,
  });

  @override
  Widget build(BuildContext context) {
    return RefreshIndicator(
      onRefresh: onRefresh,
      child: FutureBuilder<List<WorkTask>>(
        future: future,
        builder: (context, snap) {
          if (snap.connectionState == ConnectionState.waiting) {
            return ListView(
              children: [
                SizedBox(height: 120),
                Center(child: CircularProgressIndicator()),
              ],
            );
          }
          if (snap.hasError) {
            return ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Text('Failed to load: ${snap.error}'),
                const SizedBox(height: 12),
                ElevatedButton(
                  onPressed: () => onRefresh(),
                  child: const Text('Retry'),
                ),
              ],
            );
          }

          final items = snap.data ?? const <WorkTask>[];
          if (items.isEmpty) {
            return ListView(
              children: const [
                SizedBox(height: 140),
                Center(child: Text('No items')),
              ],
            );
          }

          return ListView.separated(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 18),
            itemCount: items.length,
            separatorBuilder: (_, __) => const SizedBox(height: 10),
            itemBuilder: (_, i) => _TaskCard(
              task: items[i],
              onMore: onMore,
              completedMode: completedMode,
            ),
          );
        },
      ),
    );
  }
}

class _TaskCard extends StatelessWidget {
  final WorkTask task;
  final void Function(WorkTask task) onMore;
  final bool completedMode;

  const _TaskCard({
    required this.task,
    required this.onMore,
    required this.completedMode,
  });

  @override
  Widget build(BuildContext context) {
    final title = task.customerName.isNotEmpty ? task.customerName : 'Customer';
    final sub = [
      if (task.nagar.isNotEmpty) task.nagar,
      if (task.addressLine.isNotEmpty) task.addressLine,
    ].join(' • ');

    return Card(
      elevation: 1,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Top row
            Row(
              children: [
                Expanded(
                  child: Text(
                    title,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                IconButton(
                  onPressed: () => onMore(task),
                  icon: const Icon(Icons.more_vert),
                ),
              ],
            ),

            if (sub.isNotEmpty) ...[
              Text(sub, style: const TextStyle(color: Colors.black54)),
              const SizedBox(height: 8),
            ],

            Row(
              children: [
                _pill('ID #${task.id}'),
                const SizedBox(width: 8),
                if (task.amount > 0)
                  _pill('COD ₹${task.amount.toStringAsFixed(0)}'),
                const Spacer(),
                _statusChip(task.status, completedMode),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _SheetHeader extends StatelessWidget {
  final WorkTask task;
  const _SheetHeader({required this.task});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        const Icon(Icons.work_outline),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            '${task.customerName} • #${task.id}',
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
          ),
        ),
      ],
    );
  }
}

extension _MyDeliveriesStateX on _TabMyWorkState {
  Widget _buildSelectedTypeContent() {
    final now = DateTime.now(); // ✅ ADD HERE
    final todayStr =
        '${now.year.toString().padLeft(4, '0')}-'
        '${now.month.toString().padLeft(2, '0')}-'
        '${now.day.toString().padLeft(2, '0')}';
    final bool isDeliveredView = _tabController.index == 2;

    final String? selectedDate = isDeliveredView
        ? _doneSelectedDate
        : _pendingSelectedDate;

    final String selectedMode = isDeliveredView ? 'Delivered' : 'Pending';
    return Column(
      children: [
        if (_isDateView && selectedDate != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
            child: Row(
              children: [
                // LEFT: Separate back button
                Material(
                  color: Colors.transparent,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: () {
                      setState(() {
                        _isDateView = false;

                        _selectedSubscriptionTypeId = null;
                        _deliveryType = null;
                        _tabController.index = 0;

                        _todayOrdersF = null;
                        _pendingOrdersF = null;
                        _completedOrdersF = null;
                        _summaryF = null;

                        _pendingSelectedDate = null;
                        _doneSelectedDate = null;
                      });
                    },
                    child: Container(
                      width: 44,
                      height: 44,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: const Color(0xFFFFCC80)),
                      ),
                      child: const Icon(
                        Icons.arrow_back,
                        size: 21,
                        color: Color(0xFFE65100),
                      ),
                    ),
                  ),
                ),

                const SizedBox(width: 10),

                // RIGHT: Separate date selection button
                Expanded(
                  child: Material(
                    color: Colors.transparent,
                    child: InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: () async {
                        await _openMilkDairyFullScreenModal(
                          returnToCurrentOrdersOnClose: true,
                        );
                      },
                      child: Container(
                        height: 44,
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        decoration: BoxDecoration(
                          color: const Color(0xFFFFF3E0),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: const Color(0xFFFFCC80)),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                '$selectedMode • ${_fmtDate(selectedDate)}',
                                style: const TextStyle(
                                  color: Color(0xFFE65100),
                                  fontWeight: FontWeight.w800,
                                  fontSize: 14,
                                ),
                              ),
                            ),
                            const Icon(
                              Icons.calendar_month_outlined,
                              size: 19,
                              color: Color(0xFFE65100),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),

        _MyWorkDashboardHeader(
          future: _summaryF ?? (_summaryF = _buildSummaryFuture()),
          onNextMore: (t) => _openTaskActions(t),
          onRefresh: _refreshAll,
          onTapToday: () {
            final id = _selectedSubscriptionTypeId;
            if (id == null) return;
            setState(() {
              _todayOrdersF = _activeApi.fetchOrders(
                subscriptionTypeId: id,
                status: 'today',
              );
              _tabController.index = 0;
            });
          },
          onTapPending: () {
            _tabController.index = 1;
            _refreshCurrentTab();
          },
          onTapDone: () {
            _tabController.index = 2;
            _refreshCurrentTab();
          },
        ),
        const SizedBox(height: 6),
        Expanded(
          child: TabBarView(
            controller: _tabController,
            children: [
              _TodayOrdersList(
                future:
                    _todayOrdersF ??
                    (_todayOrdersF = _activeApi.fetchOrders(
                      subscriptionTypeId: _selectedSubscriptionTypeId!,

                      status: 'today',
                    )),
                onRefresh: () async {
                  final id = _selectedSubscriptionTypeId!;
                  final f = _apiWork.fetchOrders(
                    subscriptionTypeId: id,

                    status: 'today',
                  );

                  setState(() {
                    _todayOrdersF = f;
                    _summaryF = _buildSummaryFuture();
                  });

                  await f; // ✅ important
                },
                api: _activeApi,
                subscriptionTypeId:
                    _selectedSubscriptionTypeId!, // ✅ FIXED HERE
                deliveryDate: todayStr, // ✅ ADD THIS
              ),

              // ✅ Pending (old UI, date-filtered)
              _TodayOrdersList(
                future:
                    _pendingOrdersF ??
                    (_pendingOrdersF = _apiWork.fetchOrders(
                      subscriptionTypeId: _selectedSubscriptionTypeId!,
                      status: 'pending',
                      deliveryDate: _pendingSelectedDate,
                    )),
                onRefresh: () async {
                  final id = _selectedSubscriptionTypeId!;
                  final f = _apiWork.fetchOrders(
                    subscriptionTypeId: id,
                    status: 'pending',
                    deliveryDate: _pendingSelectedDate,
                  );

                  setState(() {
                    _pendingOrdersF = f;
                    _summaryF = _buildSummaryFuture();
                  });

                  await f;
                },
                api: _activeApi,
                subscriptionTypeId: _selectedSubscriptionTypeId!,
                deliveryDate: _pendingSelectedDate ?? todayStr, // ✅ ADD THIS
              ),

              // ✅ Completed (old UI, date-filtered)
              _TodayOrdersList(
                future:
                    _completedOrdersF ??
                    (_completedOrdersF = _apiWork.fetchOrders(
                      subscriptionTypeId: _selectedSubscriptionTypeId!,
                      status: 'completed',
                      deliveryDate: _doneSelectedDate,
                    )),
                onRefresh: () async {
                  final id = _selectedSubscriptionTypeId!;
                  final f = _apiWork.fetchOrders(
                    subscriptionTypeId: id,
                    status: 'completed',
                    deliveryDate: _doneSelectedDate,
                  );

                  setState(() {
                    _completedOrdersF = f;
                    _summaryF = _buildSummaryFuture();
                  });

                  await f;
                },
                api: _activeApi,
                subscriptionTypeId: _selectedSubscriptionTypeId!,
                deliveryDate: _doneSelectedDate ?? todayStr, // ✅ ADD THIS
              ),
            ],
          ),
        ),
      ],
    );
  }

  int _countUniqueOrders(List<dynamic> rows) {
    final ids = <String>{};

    for (final raw in rows) {
      if (raw is! Map) continue;

      final id =
          raw['today_order_id'] ?? raw['order_id'] ?? raw['draft_order_id'];

      if (id != null && id.toString().isNotEmpty) {
        ids.add(id.toString());
        continue;
      }

      // Fallback when backend does not send an order ID.
      final customerId =
          raw['customer_id'] ?? raw['for_user_id'] ?? raw['user_id'];

      if (customerId != null) {
        ids.add(customerId.toString());
      }
    }

    return ids.length;
  }

  Future<_WorkSummary> _buildSummaryFuture() async {
    final id = _selectedSubscriptionTypeId;

    if (id == null) {
      return _WorkSummary(
        todayCount: 0,
        pendingCount: 0,
        completedCount: 0,
        codPendingTotal: 0,
        nextTask: null,
      );
    }

    // Pending screen open ayithe pending selected date.
    // Delivered screen open ayithe delivered selected date.
    final String? selectedDate = _tabController.index == 2
        ? _doneSelectedDate
        : _pendingSelectedDate;

    if (selectedDate == null || selectedDate.isEmpty) {
      return _WorkSummary(
        todayCount: 0,
        pendingCount: 0,
        completedCount: 0,
        codPendingTotal: 0,
        nextTask: null,
      );
    }

    final results = await Future.wait<List<dynamic>>([
      _activeApi.fetchOrders(
        subscriptionTypeId: id,
        status: 'pending',
        deliveryDate: selectedDate,
      ),
      _activeApi.fetchOrders(
        subscriptionTypeId: id,
        status: 'completed',
        deliveryDate: selectedDate,
      ),
    ]);

    final pendingRows = results[0];
    final completedRows = results[1];

    final pendingCount = _countUniqueOrders(pendingRows);
    final completedCount = _countUniqueOrders(completedRows);

    return _WorkSummary(
      // Selected date total orders
      todayCount: pendingCount + completedCount,
      pendingCount: pendingCount,
      completedCount: completedCount,
      codPendingTotal: 0,
      nextTask: null,
    );
  }

  Future<void> _refreshCurrentTab() async {
    final i = _tabController.index;

    setState(() {
      if (i == 0) {
        _todayOrdersF = _activeApi.fetchOrders(
          subscriptionTypeId: _selectedSubscriptionTypeId!,
          status: 'today',
        );
      }

      if (i == 1) {
        _pendingOrdersF = _activeApi.fetchOrders(
          subscriptionTypeId: _selectedSubscriptionTypeId!,
          status: 'pending',
          deliveryDate: _pendingSelectedDate,
        );
      }

      if (i == 2) {
        _completedOrdersF = _activeApi.fetchOrders(
          subscriptionTypeId: _selectedSubscriptionTypeId!,
          status: 'completed',
          deliveryDate: _doneSelectedDate,
        );
      }

      _summaryF = _buildSummaryFuture();
    });
  }

  void _openTaskActions(WorkTask task) {
    showModalBottomSheet(
      context: context,
      showDragHandle: true,
      builder: (_) {
        final isCompleted = task.status == 'completed';
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _SheetHeader(task: task),
                const SizedBox(height: 10),

                // Start (only for Today/Pending)
                if (!isCompleted)
                  ListTile(
                    leading: const Icon(Icons.play_circle_outline),
                    title: const Text('Start Task'),
                    onTap: () async {
                      Navigator.pop(context);
                      await _safeRun(() => _activeApi.startTask(task.id));
                      _refreshAll();
                    },
                  ),

                // Navigate (placeholder - later integrate google maps)
                ListTile(
                  leading: const Icon(Icons.navigation_outlined),
                  title: const Text('Navigate'),
                  subtitle: const Text('Open map (next step)'),
                  onTap: () {
                    Navigator.pop(context);
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text(
                          'Integrate maps next (Google Maps / Mappls).',
                        ),
                      ),
                    );
                  },
                ),

                // Delivered
                if (!isCompleted)
                  ListTile(
                    leading: const Icon(Icons.check_circle_outline),
                    title: const Text('Mark Delivered'),
                    subtitle: task.amount > 0
                        ? Text(
                            'Cash expected: ₹${task.amount.toStringAsFixed(0)}',
                          )
                        : null,
                    onTap: () async {
                      Navigator.pop(context);
                      final cash = await _askCashCollected(task.amount);
                      if (cash == null) return;
                      await _safeRun(
                        () => _activeApi.completeTask(
                          taskId: task.id,
                          delivered: true,
                          cashCollected: cash,
                        ),
                      );
                      _refreshAll();
                    },
                  ),

                // Not Delivered
                if (!isCompleted)
                  ListTile(
                    leading: const Icon(Icons.error_outline),
                    title: const Text('Not Delivered'),
                    subtitle: const Text('Reason required'),
                    onTap: () async {
                      Navigator.pop(context);
                      final reason = await _askReason();
                      if (reason == null || reason.trim().isEmpty) return;
                      await _safeRun(
                        () => _activeApi.completeTask(
                          taskId: task.id,
                          delivered: false,
                          cashCollected: 0,
                          reason: reason.trim(),
                        ),
                      );
                      _refreshAll();
                    },
                  ),

                // View details (simple)
                ListTile(
                  leading: const Icon(Icons.receipt_long_outlined),
                  title: const Text('View Details'),
                  onTap: () {
                    Navigator.pop(context);
                    _showTaskDetails(task);
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _safeRun(Future<void> Function() fn) async {
    try {
      _toast('Please wait...');
      await fn();
      _toast('Done');
    } catch (e) {
      _toast('Error: $e');
    }
  }

  void _toast(String msg) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<double?> _askCashCollected(double expected) async {
    final c = TextEditingController(
      text: expected > 0 ? expected.toStringAsFixed(0) : '',
    );
    return showDialog<double>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Cash Collected'),
        content: TextField(
          controller: c,
          keyboardType: TextInputType.number,
          decoration: InputDecoration(
            labelText: 'Amount',
            hintText: expected > 0
                ? 'Expected ₹${expected.toStringAsFixed(0)}'
                : '₹0',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () {
              final v = double.tryParse(c.text.trim()) ?? 0;
              Navigator.pop(context, v);
            },
            child: const Text('Confirm'),
          ),
        ],
      ),
    );
  }

  Future<String?> _askReason() async {
    final c = TextEditingController();
    return showDialog<String>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Reason'),
        content: TextField(
          controller: c,
          minLines: 2,
          maxLines: 4,
          decoration: const InputDecoration(
            hintText:
                'Example: Customer not at home / Phone not reachable / Address wrong',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(context, c.text),
            child: const Text('Submit'),
          ),
        ],
      ),
    );
  }

  void _showTaskDetails(WorkTask t) {
    showDialog(
      context: context,
      builder: (_) => AlertDialog(
        title: Text('Task #${t.id}'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Customer: ${t.customerName}'),
            const SizedBox(height: 6),
            Text('Mobile: ${t.mobile}'),
            const SizedBox(height: 6),
            Text('Nagar: ${t.nagar}'),
            const SizedBox(height: 6),
            Text('Address: ${t.addressLine}'),
            const SizedBox(height: 6),
            Text('Amount: ₹${t.amount.toStringAsFixed(0)}'),
            if (t.notes != null && t.notes!.trim().isNotEmpty) ...[
              const SizedBox(height: 6),
              Text('Notes: ${t.notes}'),
            ],
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }
}

class _MyWorkDashboardHeader extends StatelessWidget {
  final Future<_WorkSummary> future;
  final void Function(WorkTask task) onNextMore;
  final VoidCallback onRefresh;

  final VoidCallback onTapToday;
  final VoidCallback onTapPending;
  final VoidCallback onTapDone;

  const _MyWorkDashboardHeader({
    required this.future,
    required this.onNextMore,
    required this.onRefresh,
    required this.onTapToday,
    required this.onTapPending,
    required this.onTapDone,
  });

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<_WorkSummary>(
      future: future,
      builder: (context, snap) {
        if (snap.connectionState == ConnectionState.waiting) {
          return const Padding(
            padding: EdgeInsets.fromLTRB(12, 10, 12, 8),
            child: SizedBox(height: 92),
          );
        }

        if (snap.hasError) {
          return Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
            child: Row(
              children: [
                const Expanded(child: Text('Dashboard summary failed')),
                TextButton(onPressed: onRefresh, child: const Text('Retry')),
              ],
            ),
          );
        }

        final s = snap.data!;
        return Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
          child: Column(
            children: [
              // Summary cards
              Row(
                children: [
                  Expanded(
                    child: _kpi(
                      'Total',
                      s.todayCount.toString(),
                      onTap: onTapToday,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _kpi(
                      'Pending',
                      s.pendingCount.toString(),
                      onTap: onTapPending,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _kpi(
                      'Delivered',
                      s.completedCount.toString(),
                      onTap: onTapDone,
                    ),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _kpi(String label, String value, {VoidCallback? onTap}) {
    Color backgroundColor;
    Color textColor;
    IconData icon;

    if (label == 'Pending') {
      backgroundColor = Colors.orange.shade50;
      textColor = Colors.orange.shade800;
      icon = Icons.schedule_outlined;
    } else if (label == 'Delivered') {
      backgroundColor = Colors.green.shade50;
      textColor = Colors.green.shade800;
      icon = Icons.check_circle_outline;
    } else {
      // Total
      backgroundColor = Colors.blue.shade50;
      textColor = Colors.blue.shade700;
      icon = Icons.local_shipping_outlined;
    }

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        height: 42,
        padding: const EdgeInsets.symmetric(horizontal: 6),
        decoration: BoxDecoration(
          color: backgroundColor,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: textColor.withOpacity(0.18)),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 16, color: textColor),
            const SizedBox(width: 4),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: label == 'Delivered' ? 11 : 13,
                  color: textColor,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            const SizedBox(width: 3),
            Text(
              value,
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
                color: textColor,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _nextStopCard(BuildContext context, WorkTask t) {
    final title = t.customerName.isNotEmpty ? t.customerName : 'Customer';
    final sub = [
      if (t.nagar.isNotEmpty) t.nagar,
      if (t.addressLine.isNotEmpty) t.addressLine,
    ].join(' • ');

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFE6E0D8)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Next stop',
            style: TextStyle(fontSize: 12, color: Colors.black54),
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              TextButton(
                onPressed: () => onNextMore(t),
                child: const Text('More'),
              ),
            ],
          ),
          if (sub.isNotEmpty)
            Text(sub, style: const TextStyle(color: Colors.black54)),
          const SizedBox(height: 8),
          Row(
            children: [
              if (t.amount > 0)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFFF3E0),
                    borderRadius: BorderRadius.circular(100),
                  ),
                  child: Text(
                    'COD ₹${t.amount.toStringAsFixed(0)}',
                    style: const TextStyle(fontSize: 12),
                  ),
                ),
              const Spacer(),
              IconButton(
                onPressed: () {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Maps integration next step')),
                  );
                },
                icon: const Icon(Icons.navigation_outlined),
                tooltip: 'Navigate',
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _WorkSummary {
  final int todayCount;
  final int pendingCount;
  final int completedCount;
  final double codPendingTotal;
  final WorkTask? nextTask;

  _WorkSummary({
    required this.todayCount,
    required this.pendingCount,
    required this.completedCount,
    required this.codPendingTotal,
    required this.nextTask,
  });
}

String _prettyFreq(String freq) {
  switch (freq) {
    case 'daily':
      return 'Daily';
    case 'alternate_days':
      return 'Alternate days';
    case 'weekdays':
      return 'Weekdays';
    case 'weekends':
      return 'Weekends';
    case 'sat':
      return 'Saturday';
    case 'sun':
      return 'Sunday';
    default:
      return freq;
  }
}
