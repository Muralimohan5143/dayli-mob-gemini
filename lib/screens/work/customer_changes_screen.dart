import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import '/config/api_config.dart';
import '/screens/tabs/tab_subscriptions.dart';

class CustomerChangesScreen extends StatefulWidget {
  final String authToken;

  const CustomerChangesScreen({super.key, required this.authToken});

  @override
  State<CustomerChangesScreen> createState() => _CustomerChangesScreenState();
}

class _CustomerChangesScreenState extends State<CustomerChangesScreen> {
  final TextEditingController _searchCtrl = TextEditingController();

  List<dynamic> _items = [];
  bool _loading = false;
  String _tab = 'active';
  int? _selectedCustomerId;
  String? _selectedCustomerName;

  @override
  void initState() {
    super.initState();
    _fetchItems();
  }

  Future<void> _fetchItems() async {
    setState(() => _loading = true);

    try {
      final uri = Uri.parse(
        '$kApiBase/operator/customer-subscriptions'
        '?tab=$_tab&q=${Uri.encodeQueryComponent(_searchCtrl.text)}',
      );

      final res = await http.get(
        uri,
        headers: {
          'Authorization': 'Bearer ${widget.authToken}',
          'Accept': 'application/json',
        },
      );

      if (res.statusCode == 200) {
        final body = jsonDecode(res.body);
        setState(() {
          _items = body['data'] ?? [];
        });
      } else {
        debugPrint('Customer changes failed: ${res.statusCode} ${res.body}');
      }
    } catch (e) {
      debugPrint('Customer changes error: $e');
    }

    if (mounted) {
      setState(() => _loading = false);
    }
  }

  Future<void> _submitChange(
    dynamic item,
    String action, {
    required double qty,
    required String unit,
    required String frequencyType,
    required String? startDate,
    required String? endDate,
  }) async {
    final uri = action == 'edit'
        ? Uri.parse('$kApiBase/my-subscriptions/items/${item['item_id']}')
        : Uri.parse('$kApiBase/my-subscriptions/change');

    final payload = action == 'edit'
        ? {
            'customer_id': item['customer_id'],
            'qty': qty,
            'unit': unit,
            'frequency_type': frequencyType,
            'start_date': startDate,
            'end_date': endDate,
          }
        : {
            'customer_id': item['customer_id'],
            'items': [
              {
                'original_item_id': item['item_id'],
                'product_id': item['product_id'],
                'variant_id': item['variant_id'],
                'qty': action == 'pause' || action == 'cancel' ? 0 : qty,
                'unit': unit,
                'frequency_type': action == 'pause' || action == 'cancel'
                    ? null
                    : frequencyType,
                'start_date': startDate,
                'end_date': action == 'pause' ? endDate : null,
                'price': item['price_snapshot'] ?? 0,
                'mrp': 0,
                'cost_price': 0,
                'discount_percent': 0,
                'discount_amount': 0,
                'action': action,
              },
            ],
          };

    final res = action == 'edit'
        ? await http.put(
            uri,
            headers: {
              'Authorization': 'Bearer ${widget.authToken}',
              'Accept': 'application/json',
              'Content-Type': 'application/json',
            },
            body: jsonEncode(payload),
          )
        : await http.post(
            uri,
            headers: {
              'Authorization': 'Bearer ${widget.authToken}',
              'Accept': 'application/json',
              'Content-Type': 'application/json',
            },
            body: jsonEncode(payload),
          );

    if (res.statusCode == 200 || res.statusCode == 201) {
      _fetchItems();
    } else {
      debugPrint('$action failed: ${res.statusCode} ${res.body}');
    }
  }

  Future<void> _resumeWithFields(
    dynamic item, {
    required double qty,
    required String unit,
    required String frequencyType,
    required String? startDate,
    required String? endDate,
  }) async {
    final uri = Uri.parse(
      '$kApiBase/my-subscriptions/items/${item['item_id']}/resume',
    );

    final payload = {
      'customer_id': item['customer_id'],
      'qty': qty,
      'unit': unit,
      'frequency_type': frequencyType,
      'start_date': startDate,
      'end_date': endDate,
    };

    final res = await http.post(
      uri,
      headers: {
        'Authorization': 'Bearer ${widget.authToken}',
        'Accept': 'application/json',
        'Content-Type': 'application/json',
      },
      body: jsonEncode(payload),
    );

    if (res.statusCode == 200 || res.statusCode == 201) {
      _fetchItems();
    } else {
      debugPrint('Resume failed: ${res.statusCode} ${res.body}');
    }
  }

  Widget _tabButton(String label, String value) {
    final selected = _tab == value;

    return Expanded(
      child: InkWell(
        onTap: () {
          setState(() => _tab = value);
          _fetchItems();
        },
        child: Container(
          margin: const EdgeInsets.only(right: 8),
          padding: const EdgeInsets.symmetric(vertical: 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: Colors.brown.shade300),
            color: selected ? Colors.brown.shade100 : Colors.white,
          ),
          alignment: Alignment.center,
          child: Text(
            label,
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
        ),
      ),
    );
  }

  String _ymd(DateTime d) {
    return '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
  }

  void _openActionModal(dynamic item, String action) {
    final productName = item['product_name'] ?? '';
    final isPause = action == 'pause';
    final isCancel = action == 'cancel';
    final isResume = action == 'resume';
    final isEdit = action == 'edit';

    final qtyCtrl = TextEditingController(
      text: (isPause || isCancel)
          ? '0'
          : (item['resume_qty'] ??
                    item['last_active_qty'] ??
                    item['qty'] ??
                    '1')
                .toString(),
    );

    String selectedUnit = (item['unit'] ?? 'pcs').toString().toLowerCase();
    if (!['pcs', 'ltr', 'ml', 'kg'].contains(selectedUnit)) {
      selectedUnit = 'pcs';
    }

    String selectedFrequency = (item['frequency_type'] ?? 'daily').toString();
    if (selectedFrequency == 'alternate') selectedFrequency = 'alternate_days';
    if (![
      'daily',
      'alternate_days',
      'weekdays',
      'weekends',
      'sat',
      'sun',
      'custom',
      'on_demand',
    ].contains(selectedFrequency)) {
      selectedFrequency = 'daily';
    }

    final now = DateTime.now();

    DateTime? startDate = DateTime(
      now.year,
      now.month,
      now.day,
    ).add(const Duration(days: 1));

    DateTime? endDate = null;

    if (isPause || isCancel || isResume) {
      final now = DateTime.now();
      startDate = DateTime(
        now.year,
        now.month,
        now.day,
      ).add(const Duration(days: 1));
      if (isCancel) endDate = null;
    }

    String title = isPause
        ? 'Pause: $productName'
        : isCancel
        ? 'Cancel: $productName'
        : isResume
        ? 'Resume: $productName'
        : 'Edit: $productName';

    String buttonText = isPause
        ? 'Pause Subscription'
        : isCancel
        ? 'Cancel Subscription'
        : isResume
        ? 'Resume Subscription'
        : 'Save Subscription';

    showDialog(
      context: context,
      builder: (dialogCtx) {
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            Future<void> pickStartDate() async {
              final today = DateTime.now();
              final minStart = DateTime(
                today.year,
                today.month,
                today.day,
              ).add(const Duration(days: 1));

              final picked = await showDatePicker(
                context: ctx,
                initialDate: startDate ?? minStart,
                firstDate: minStart,
                lastDate: DateTime(2032),
              );

              if (picked != null) {
                setModalState(() => startDate = picked);
              }
            }

            Future<void> pickEndDate() async {
              final today = DateTime.now();
              final minEnd =
                  startDate ??
                  DateTime(
                    today.year,
                    today.month,
                    today.day,
                  ).add(const Duration(days: 1));

              final picked = await showDatePicker(
                context: ctx,
                initialDate: endDate ?? minEnd,
                firstDate: minEnd,
                lastDate: DateTime(2032),
              );

              if (picked != null) {
                setModalState(() => endDate = picked);
              }
            }

            return Dialog(
              insetPadding: const EdgeInsets.symmetric(
                horizontal: 32,
                vertical: 24,
              ),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(20),
              ),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 520),
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          title,
                          style: const TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 20),

                        TextField(
                          controller: qtyCtrl,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                            labelText: 'Qty',
                            border: OutlineInputBorder(),
                          ),
                        ),
                        const SizedBox(height: 12),

                        DropdownButtonFormField<String>(
                          value: selectedUnit,
                          decoration: const InputDecoration(
                            labelText: 'Unit',
                            border: OutlineInputBorder(),
                          ),
                          items: const ['pcs', 'ltr', 'ml', 'kg']
                              .map(
                                (u) =>
                                    DropdownMenuItem(value: u, child: Text(u)),
                              )
                              .toList(),
                          onChanged: (v) {
                            if (v != null)
                              setModalState(() => selectedUnit = v);
                          },
                        ),
                        const SizedBox(height: 12),

                        DropdownButtonFormField<String>(
                          value: selectedFrequency,
                          decoration: const InputDecoration(
                            labelText: 'Frequency',
                            border: OutlineInputBorder(),
                          ),
                          items: const [
                            DropdownMenuItem(
                              value: 'daily',
                              child: Text('Daily'),
                            ),
                            DropdownMenuItem(
                              value: 'alternate_days',
                              child: Text('Alternate days'),
                            ),
                            DropdownMenuItem(
                              value: 'weekdays',
                              child: Text('Weekdays'),
                            ),
                            DropdownMenuItem(
                              value: 'weekends',
                              child: Text('Weekends'),
                            ),
                            DropdownMenuItem(
                              value: 'sat',
                              child: Text('Saturday'),
                            ),
                            DropdownMenuItem(
                              value: 'sun',
                              child: Text('Sunday'),
                            ),
                            DropdownMenuItem(
                              value: 'custom',
                              child: Text('Custom'),
                            ),
                            DropdownMenuItem(
                              value: 'on_demand',
                              child: Text('On demand'),
                            ),
                          ],
                          onChanged: isPause
                              ? null
                              : (v) {
                                  if (v != null) {
                                    setModalState(() => selectedFrequency = v);
                                  }
                                },
                        ),
                        const SizedBox(height: 12),

                        InkWell(
                          onTap: pickStartDate,
                          child: InputDecorator(
                            decoration: const InputDecoration(
                              labelText: 'Start Date',
                              border: OutlineInputBorder(),
                            ),
                            child: Text(
                              startDate == null
                                  ? 'Select date'
                                  : _ymd(startDate!),
                            ),
                          ),
                        ),
                        const SizedBox(height: 12),

                        InkWell(
                          onTap: isCancel ? null : pickEndDate,
                          child: InputDecorator(
                            decoration: const InputDecoration(
                              labelText: 'End Date',
                              border: OutlineInputBorder(),
                            ),
                            child: Text(
                              endDate == null ? 'Select date' : _ymd(endDate!),
                            ),
                          ),
                        ),
                        const SizedBox(height: 20),

                        Row(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            TextButton(
                              onPressed: () => Navigator.of(dialogCtx).pop(),
                              child: const Text('CANCEL'),
                            ),
                            const SizedBox(width: 8),
                            ElevatedButton(
                              onPressed: () async {
                                final qty =
                                    double.tryParse(qtyCtrl.text.trim()) ?? 1;
                                final startYmd = startDate == null
                                    ? null
                                    : _ymd(startDate!);
                                final endYmd = endDate == null
                                    ? null
                                    : _ymd(endDate!);

                                Navigator.of(dialogCtx).pop();

                                if (isResume) {
                                  await _resumeWithFields(
                                    item,
                                    qty: qty,
                                    unit: selectedUnit,
                                    frequencyType: selectedFrequency,
                                    startDate: startYmd,
                                    endDate: endYmd,
                                  );
                                } else {
                                  await _submitChange(
                                    item,
                                    action,
                                    qty: qty,
                                    unit: selectedUnit,
                                    frequencyType: selectedFrequency,
                                    startDate: startYmd,
                                    endDate: endYmd,
                                  );
                                }
                              },
                              child: Text(buttonText),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }

  Widget _card(dynamic item) {
    final status = (item['status'] ?? '').toString();

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.black12),
        color: Colors.white,
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${item['customer_name'] ?? 'Customer'} • ${item['customer_phone'] ?? ''}',
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 15,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  item['product_name'] ?? '',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 4),
                Text(
                  'Qty: ${item['qty']} ${item['unit'] ?? ''} • ${item['frequency_type'] ?? ''} • $status',
                  style: const TextStyle(color: Colors.black54, fontSize: 12),
                ),
              ],
            ),
          ),
          PopupMenuButton<String>(
            onSelected: (value) {
              _openActionModal(item, value);
            },
            itemBuilder: (_) => [
              if (status == 'active')
                const PopupMenuItem(value: 'edit', child: Text('Edit')),
              if (status == 'active')
                const PopupMenuItem(value: 'pause', child: Text('Pause')),
              if (status == 'active')
                const PopupMenuItem(value: 'cancel', child: Text('Cancel')),
              if (status == 'paused')
                const PopupMenuItem(value: 'resume', child: Text('Resume')),
            ],
          ),
        ],
      ),
    );
  }

  void _openSelectCustomerForAdd() {
    final searchCtrl = TextEditingController();
    List<dynamic> results = [];
    bool loading = false;

    showDialog(
      context: context,
      builder: (dialogCtx) {
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            Future<void> searchCustomers(String q) async {
              setModalState(() => loading = true);

              final uri = Uri.parse(
                '$kApiBase/operator/customers?q=${Uri.encodeQueryComponent(q)}',
              );

              final res = await http.get(
                uri,
                headers: {
                  'Authorization': 'Bearer ${widget.authToken}',
                  'Accept': 'application/json',
                },
              );

              if (res.statusCode == 200) {
                final body = jsonDecode(res.body);
                setModalState(() {
                  results = body['data'] ?? [];
                });
              }

              setModalState(() => loading = false);
            }

            return Dialog(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: SizedBox(
                  width: 520,
                  height: 500,
                  child: Column(
                    children: [
                      const Text(
                        'Select Customer',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: searchCtrl,
                        decoration: const InputDecoration(
                          hintText: 'Search customer / phone',
                          prefixIcon: Icon(Icons.search),
                          border: OutlineInputBorder(),
                        ),
                        onChanged: searchCustomers,
                      ),
                      const SizedBox(height: 12),
                      if (loading)
                        const CircularProgressIndicator()
                      else
                        Expanded(
                          child: ListView.builder(
                            itemCount: results.length,
                            itemBuilder: (_, i) {
                              final c = results[i];
                              return ListTile(
                                title: Text(c['name'] ?? 'Customer'),
                                subtitle: Text(c['phone'] ?? ''),
                                onTap: () {
                                  Navigator.pop(dialogCtx);

                                  Navigator.of(context).push(
                                    MaterialPageRoute(
                                      builder: (_) => TabSubscriptions(
                                        customerId: c['id'],
                                        allowPastStartDate: true,
                                        autoOpenRequestId: 1,
                                        onOperatorAddSuccess: () {
                                          _fetchItems(); // refresh list after returning
                                        },
                                      ),
                                    ),
                                  );
                                },
                              );
                            },
                          ),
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

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xfffffaf7),
      appBar: AppBar(
        title: const Text('Customer Change Request'),
        backgroundColor: Colors.white,
        foregroundColor: Colors.black,
        elevation: 0.5,
      ),
      body: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          children: [
            TextField(
              controller: _searchCtrl,
              decoration: InputDecoration(
                hintText: 'Search customer / phone / product',
                prefixIcon: const Icon(Icons.search),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
              onChanged: (_) => _fetchItems(),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                _tabButton('Active', 'active'),
                _tabButton('Paused', 'paused'),
                _tabButton('Cancel', 'cancel'),
              ],
            ),
            const SizedBox(height: 12),
            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : _items.isEmpty
                  ? const Center(child: Text('No customer subscriptions found'))
                  : ListView.builder(
                      itemCount: _items.length,
                      itemBuilder: (_, i) => _card(_items[i]),
                    ),
            ),
          ],
        ),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _openSelectCustomerForAdd,
        icon: const Icon(Icons.add),
        label: const Text('Add'),
        backgroundColor: const Color(0xffffcc99),
        foregroundColor: Colors.brown,
      ),
    );
  }
}
