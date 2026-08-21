part of 'package:dayli/screens/tabs/tab_my_supplies.dart';

class _TodayOrdersList extends StatefulWidget {
  final Future<List<dynamic>> future;
  final Future<void> Function() onRefresh;
  final MyWorkApi api;
  final int subscriptionTypeId;
  final String deliveryDate;

  const _TodayOrdersList({
    required this.future,
    required this.onRefresh,
    required this.api,
    required this.subscriptionTypeId,
    required this.deliveryDate,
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

  int _toInt(dynamic v) {
    if (v == null) return 0;
    if (v is num) return v.toInt();
    return int.tryParse(v.toString()) ?? 0;
  }

  String _idKey(dynamic o) =>
      (o['draft_order_item_id'] ?? o['draft_order_id'] ?? '').toString();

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
        "product_id": pid,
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
    final changeRequestId = _toInt(
      first['change_request_id'] ??
          first['scr_id'] ??
          first['subscription_id'] ??
          first['id'],
    ); // ✅ for my-supplies

    final res = await api.createOrder(
      changeRequestId: changeRequestId > 0 ? changeRequestId : null,
      customerId: customerId,
      subscriptionTypeId: subscriptionTypeId,
      deliveryDate: widget.deliveryDate, // ✅ ADD THIS
      draftOrderId: draftOrderId > 0 ? draftOrderId : null,
      zoneId: zoneId > 0 ? zoneId : null,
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
              children: const [
                SizedBox(height: 80),
                Center(child: Text('No milk orders for today')),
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
            itemCount: rows.length,
            itemBuilder: (_, index) {
              final row = rows[index];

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
                          backgroundColor: const Color(
                            0xFFFF9800,
                          ), // Dayli Orange
                          foregroundColor: Colors.white,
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

              String _idKey(dynamic o) =>
                  (o['draft_order_item_id'] ?? o['draft_order_id'] ?? '')
                      .toString();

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
                                                final isSelected =
                                                    selectedMap[productId] ??
                                                    false;
                                                final qtyCtrl = _qtyCtrlFor(
                                                  productId,
                                                );
                                                final isAdding =
                                                    addingMap[productId] ??
                                                    false;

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
                                                            _toggle(productId),
                                                      ),

                                                      Expanded(
                                                        child: InkWell(
                                                          onTap: () => _toggle(
                                                            productId,
                                                          ),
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
                                                                      productId,
                                                                    );

                                                                try {
                                                                  setSheetState(
                                                                    () =>
                                                                        addingMap[productId] =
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
                                                                    m[productId] =
                                                                        (m[productId] ??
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
                                                                    vm[productId] =
                                                                        useVariantId; // ✅ store variant id for that product

                                                                    _tempTitle[productId] =
                                                                        title;
                                                                    _tempImg[productId] =
                                                                        img;
                                                                    _tempUnit[productId] =
                                                                        unit; // ✅ ADD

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
                                                                    selectedMap[productId] =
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
                                                                    () => addingMap[productId] =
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

                            final title =
                                variantTitle.isNotEmpty &&
                                    variantTitle.toLowerCase() !=
                                        'default title'
                                ? variantTitle
                                : productTitle;
                            final imageUrl = (o['image_url'] ?? '').toString();

                            final unit = (o['unit'] ?? '').toString();

                            final freq = (o['frequency_type'] ?? '').toString();
                            final status = (o['item_status'] ?? '').toString();

                           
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
                                                              final next =
                                                                  (current - 1)
                                                                      .clamp(
                                                                        0,
                                                                        9999,
                                                                      );
                                                              qtyMap[idKey] =
                                                                  next;
                                                              _markCustomerDirty(
                                                                customerId,
                                                              );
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
                                                              final current =
                                                                  qtyMap[idKey] ??
                                                                  _initialQty(
                                                                    o,
                                                                  );
                                                              qtyMap[idKey] =
                                                                  (current + 1)
                                                                      .clamp(
                                                                        0,
                                                                        9999,
                                                                      );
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
                                              "product_id": pid,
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
                                          final changeRequestId = _toInt(
                                            first['change_request_id'] ??
                                                first['scr_id'] ??
                                                first['subscription_id'] ??
                                                first['id'],
                                          ); // ✅ for my-supplies

                                          final res = await api.createOrder(
                                            changeRequestId: changeRequestId > 0
                                                ? changeRequestId
                                                : null,
                                            customerId: customerId,
                                            subscriptionTypeId:
                                                subscriptionTypeId,
                                            deliveryDate: widget
                                                .deliveryDate, // ✅ ADD THIS
                                            draftOrderId: draftOrderId > 0
                                                ? draftOrderId
                                                : null,
                                            zoneId: zoneId > 0 ? zoneId : null,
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

extension _MySuppliesStateX on _TabMySuppliesState {
  Widget _buildSelectedTypeContent() {
    final now = DateTime.now();
    final todayStr =
        '${now.year.toString().padLeft(4, '0')}-'
        '${now.month.toString().padLeft(2, '0')}-'
        '${now.day.toString().padLeft(2, '0')}';
    return Column(
      children: [
        _MyWorkDashboardHeader(
          future: _summaryF ?? (_summaryF = _buildSummaryFuture()),
          onNextMore: (t) => _openTaskActions(t),
          onRefresh: _refreshAll,
          onTapToday: () {
            final id = _selectedSubscriptionTypeId;
            if (id == null) return;
            setState(() {
              _todayOrdersF = _api.fetchOrders(
                subscriptionTypeId: id,
                status: 'today',
                deliveryDate: todayStr, // ✅ ADD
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
                future: (_tabController.index == 0)
                    ? (_todayOrdersF ??
                          (_todayOrdersF = _api.fetchOrders(
                            subscriptionTypeId: _selectedSubscriptionTypeId!,
                            status: 'today',
                            deliveryDate: todayStr,
                          )))
                    : (_todayOrdersF ?? Future.value(<dynamic>[])),
                onRefresh: () async {
                  final id = _selectedSubscriptionTypeId!;
                  final f = _api.fetchOrders(
                    subscriptionTypeId: id,
                    status: 'today',
                    deliveryDate: todayStr, // ✅ ADD
                  );

                  setState(() {
                    _todayOrdersF = f;
                    _summaryF = _buildSummaryFuture();
                  });

                  await f; // ✅ important
                },
                api: _api, // ✅ PASS HERE
                subscriptionTypeId:
                    _selectedSubscriptionTypeId!, // ✅ FIXED HERE
                deliveryDate: todayStr, // ✅ ADD
              ),

              // ✅ Pending (old UI, date-filtered)
              _TodayOrdersList(
                future:
                    _pendingOrdersF ??
                    (_pendingOrdersF = _api.fetchOrders(
                      subscriptionTypeId: _selectedSubscriptionTypeId!,
                      status: 'pending',
                      deliveryDate: _pendingSelectedDate,
                    )),
                onRefresh: () async {
                  final id = _selectedSubscriptionTypeId!;
                  final f = _api.fetchOrders(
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
                api: _api,
                subscriptionTypeId: _selectedSubscriptionTypeId!,
                deliveryDate: _pendingSelectedDate ?? todayStr,
              ),

              // ✅ Completed (old UI, date-filtered)
              _TodayOrdersList(
                future:
                    _completedOrdersF ??
                    (_completedOrdersF = _api.fetchOrders(
                      subscriptionTypeId: _selectedSubscriptionTypeId!,
                      status: 'completed',
                      deliveryDate: _doneSelectedDate,
                    )),
                onRefresh: () async {
                  final id = _selectedSubscriptionTypeId!;
                  final f = _api.fetchOrders(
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
                api: _api,
                subscriptionTypeId: _selectedSubscriptionTypeId!,
                deliveryDate: _doneSelectedDate ?? todayStr,
              ),
            ],
          ),
        ),
      ],
    );
  }

  Future<_WorkSummary> _buildSummaryFuture() async {
    if (_selectedSubscriptionTypeId == null) {
      return _WorkSummary(
        todayCount: 0,
        pendingCount: 0,
        completedCount: 0,
        codPendingTotal: 0,
        nextTask: null,
      );
    }

    final summary = await _api.fetchSummary();
    final types = (summary['types'] is List) ? summary['types'] as List : [];

    int todayCount = 0;

    for (final t in types) {
      if (t is Map &&
          t['subscription_type_id'] == _selectedSubscriptionTypeId) {
        final v = t['today'];
        todayCount = (v is int) ? v : int.tryParse(v?.toString() ?? '0') ?? 0;
        break;
      }
    }

    return _WorkSummary(
      todayCount: todayCount,
      pendingCount: 0,
      completedCount: 0,
      codPendingTotal: 0,
      nextTask: null,
    );
  }

  Future<void> _refreshCurrentTab() async {
    final i = _tabController.index;

    setState(() {
      if (i == 0) {
        _todayOrdersF = _api.fetchOrders(
          subscriptionTypeId: _selectedSubscriptionTypeId!,
          status: 'today',
        );
      }

      if (i == 1) {
        _pendingOrdersF = _api.fetchOrders(
          subscriptionTypeId: _selectedSubscriptionTypeId!,
          status: 'pending',
          deliveryDate: _pendingSelectedDate,
        );
      }

      if (i == 2) {
        _completedOrdersF = _api.fetchOrders(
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
                      await _safeRun(() => _api.startTask(task.id));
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
                        () => _api.completeTask(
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
                        () => _api.completeTask(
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
                      'Today',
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
                      'Done',
                      s.completedCount.toString(),
                      onTap: onTapDone,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _kpi(
                      'COD',
                      '₹${s.codPendingTotal.toStringAsFixed(0)}',
                    ),
                  ),
                ],
              ),

              const SizedBox(height: 10),

              // Next stop
              if (s.nextTask != null)
                _nextStopCard(context, s.nextTask!)
              else
                const Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    'Next stop: No tasks',
                    style: TextStyle(color: Colors.black54),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  Widget _kpi(String label, String value, {VoidCallback? onTap}) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: const Color(0xFFE6E0D8)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              style: const TextStyle(fontSize: 12, color: Colors.black54),
            ),
            const SizedBox(height: 4),
            Text(
              value,
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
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
