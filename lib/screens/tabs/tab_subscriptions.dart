import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import '/config/api_config.dart'; // where kApiBase is defined
import 'package:shared_preferences/shared_preferences.dart';
import '/models/subscription_group.dart';
import 'tab_subscriptions_paused.dart';
import '/utils/date_util.dart';
import 'package:intl/intl.dart';
import '/screens/admin/raise_dispute_sheet.dart';
import '/screens/customer/sub_invoices_screen.dart';
import '/screens/customer/sub_deliveries_screen.dart';
import '/screens/my_addresses_screen.dart';

// TODO: point this to your real API base
// const String apiBaseUrl = 'http://10.0.2.2:8000';

class SubTypeOption {
  final String id;
  final String name;
  bool selected;

  SubTypeOption({required this.id, required this.name, this.selected = false});
}

class ProductRow {
  final String productId;
  final String variantId;
  final String name;
  final String variantTitle;
  final String imageUrl;
  final double price;
  final double mrp;
  final double discountPercent;
  final double discountAmount;
  final double costPrice;

  // 👇 extra fields we will send to backend
  double qty;
  String unit;
  String frequency;
  DateTime? startDate;
  DateTime? endDate;

  final int? draftOrderItemId; // 👈 nullable, id of active subscription row
  bool selected; // 👈 NEW – selection state

  ProductRow({
    required this.productId,
    required this.variantId,
    required this.name,
    required this.variantTitle,
    required this.imageUrl,
    required this.price,
    required this.mrp,
    required this.discountPercent,
    required this.discountAmount,
    required this.costPrice,
    this.qty = 0, // 👈 default Qty 0
    this.unit = 'Kg',
    this.frequency = 'daily',
    this.startDate,
    this.endDate,
    this.draftOrderItemId, // 👈 add here
    this.selected = false,
  });
}

class SubscriptionTypeOption {
  final String id;
  final String name;
  final List<SubTypeOption> subTypes;

  String? selectedSubTypeId; // 👈 currently chosen sub-type
  List<ProductRow> products; // 👈 products for that sub-type
  bool isLoadingProducts; // 👈 spinner flag

  SubscriptionTypeOption({
    required this.id,
    required this.name,
    required this.subTypes,
    this.selectedSubTypeId,
    List<ProductRow>? products,
    this.isLoadingProducts = false,
  }) : products = products ?? [];
}

class TabSubscriptions extends StatefulWidget {
  final http.Client? client;
  final DateTime Function()? now;
  final VoidCallback? onOperatorAddSuccess;

  // operator/customer changes mode
  final int? customerId;
  final bool allowPastStartDate;
  final int autoOpenRequestId;
  final String? openTypeName;
  // ✅ operator/customer changes mode

  final String? customerName;
  final String? customerPhone;

  const TabSubscriptions({
    Key? key,
    this.client,
    this.now,
    this.customerId,
    this.customerName,
    this.customerPhone,
    this.allowPastStartDate = false,
    this.autoOpenRequestId = 0,
    this.openTypeName,
    this.onOperatorAddSuccess,
  }) : super(key: key);
  @override
  State<TabSubscriptions> createState() => _TabSubscriptionsState();
}

// GROUPED VIEW (for Active tab like Sub Change Requests)
final List<SubscriptionGroup> _groupsActive = [];
final List<SubscriptionGroup> _groupsPaused = [];
final List<SubscriptionGroup> _groupsCancel = [];

bool _isGroupsLoading = false;
String? _groupsError;

class _TabSubscriptionsState extends State<TabSubscriptions> {
  int _lastHandledAutoOpenRequestId = 0;
  bool get _isOperatorCustomerMode => widget.customerId != null;

  Uri _withCustomerId(String url) {
    final uri = Uri.parse(url);

    if (widget.customerId == null) return uri;

    return uri.replace(
      queryParameters: {
        ...uri.queryParameters,
        'customer_id': widget.customerId.toString(),
      },
    );
  }

  void _addCustomerIdToPayload(Map<String, dynamic> payload) {
    if (widget.customerId != null) {
      payload['customer_id'] = widget.customerId;
    }
  }

  Future<String?> _loadAuthToken() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString('auth_token'); // or your correct key
  }

  late final http.Client _client;
  late final bool _ownsClient;
  // ✅ THESE MUST BE HERE (class-level)
  DateTime _now() => widget.now?.call() ?? DateTime.now();

  DateTime _todayDate() {
    final n = _now();
    return DateTime(n.year, n.month, n.day);
  }

  late DateTime _asOfDate;
  int _currentTabIndex = 0; // keep track of current tab
  int _subsMainTab = 0; // 0=Subscriptions, 1=Invoices, 2=Deliveries
  ScaffoldMessengerState? _messenger;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Safe capture while widget is active
    _messenger = ScaffoldMessenger.maybeOf(context);
  }

  void _showSnack(String message) {
    if (!mounted) return;
    final messenger = _messenger;
    if (messenger == null) return;

    messenger.showSnackBar(SnackBar(content: Text(message)));
  }

  Future<bool> _submitSelectedProducts(
    List<SubscriptionTypeOption> types, {
    int? addressId,
  }) async {
    // 1) build items array
    final List<Map<String, dynamic>> items = [];

    for (final type in types) {
      for (final p in type.products.where((p) => p.selected)) {
        items.add({
          'subscription_type_id': type.id,
          'sub_type_id': type.selectedSubTypeId,
          'product_id': p.productId,
          'variant_id': p.variantId,
          'price': p.price,
          'mrp': p.mrp,
          'discount_percent': p.discountPercent,
          'discount_amount': p.discountAmount,
          'cost_price': p.costPrice,

          // 👇 NEW FIELDS FOR sub_change_requests
          'qty': p.qty,
          'unit': p.unit,
          'frequency': p.frequency,
          'start_date': p.startDate != null
              ? DateUtil.toApi(p.startDate!)
              : null,
          'end_date': p.endDate != null ? DateUtil.toApi(p.endDate!) : null,
        });
      }
    }

    if (items.isEmpty) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Please select at least one product')),
        );
      }
      return false;
    }

    // 👇 GET TOKEN FROM SharedPreferences
    final prefs = await SharedPreferences.getInstance();
    final token = prefs.getString(
      'auth_token',
    ); // <-- same key you save at login

    if (token == null) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Not logged in. Please login again.')),
        );
      }
      return false;
    }

    // 2) call backend
    final uri = Uri.parse('$kApiBase/my-subscriptions/store-from-selection');

    final Map<String, dynamic> payload = {
      'party_type': 'consumer',
      'items': items,
      if (addressId != null) 'address_id': addressId,
    };

    _addCustomerIdToPayload(payload);

    print('SUBMIT ITEMS: ${jsonEncode(payload)}');

    final resp = await _client.post(
      uri,
      headers: {
        'Accept': 'application/json',
        'Content-Type': 'application/json',
        'Authorization': 'Bearer $token',
      },
      body: jsonEncode(payload),
    );

    if (resp.statusCode == 200 || resp.statusCode == 201) {
      // Success — reload
      await _loadGroupedSubscriptions();
      setState(() {});

      if (widget.customerId != null) {
        widget.onOperatorAddSuccess?.call();

        if (mounted) {
          Navigator.of(context).pop(); // back to Customer Changes
        }
      }

      return true;
    } else if (resp.statusCode == 422) {
      // ❗ DUPLICATE PRODUCT case from backend
      if (mounted) {
        try {
          final body = jsonDecode(resp.body) as Map<String, dynamic>;
          final msg = body['message'] ?? 'You have already added this product.';
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(SnackBar(content: Text(msg)));
        } catch (_) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('You have already added this product.'),
            ),
          );
        }
      }
      return false;
    } else {
      // Other errors
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Failed to save subscription (${resp.statusCode})'),
          ),
        );
      }
      return false;
    }
  }

  // 👇👇 ADD THIS WHOLE METHOD JUST BELOW _submitSelectedProducts 👇👇
  Widget _buildProductRow(SubscriptionTypeOption type, ProductRow row) {
    // 1) Product full title = product + variant
    final String productName = row.name; // from API: prod['title']
    final String variantName = row.variantTitle; // from API: v['variant_title']

    final String productFullTitle = '$productName – $variantName';

    // 2) Discount label: show ONE of % or fixed ₹
    final double discPct = row.discountPercent;
    final double discAmt = row.discountAmount;

    String discountLabel;
    if (discPct != 0) {
      discountLabel = '${discPct.toStringAsFixed(0)}%';
    } else if (discAmt != 0) {
      discountLabel = '₹${discAmt.toStringAsFixed(0)}';
    } else {
      discountLabel = '—';
    }

    // 3) Final Rate = old costPrice
    final double mrp = row.mrp;
    final double finalRate = row.costPrice;

    return Row(
      children: [
        // checkbox
        SizedBox(
          width: 24,
          child: Checkbox(
            value: row.selected, // 👈 your model uses `selected`
            onChanged: (val) {
              setState(() {
                row.selected = val ?? false;
              });

              if (val == true) {
                _openProductConfigDialog(type, row); // 👈 open dialog
              }
            },
          ),
        ),

        // 1. PRODUCT  (fixed length, ellipsis)
        Expanded(
          flex: 3,
          child: Text(
            productFullTitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),

        // 2. MRP
        Expanded(child: Text('₹${mrp.toStringAsFixed(2)}')),

        // 3. DISCOUNT (either % or ₹)
        Expanded(child: Text(discountLabel)),

        // 4. FINAL RATE_TabSubscriptionsState
        Expanded(child: Text('₹${finalRate.toStringAsFixed(2)}')),
      ],
    );
  }
  // 👆👆 TILL HERE 👆👆

  // ... rest of your existing methods/widgets in this class ...

  // Opens a centered dialog when a product is selected
  void _openProductConfigDialog(SubscriptionTypeOption type, ProductRow row) {
    final TextEditingController qtyController = TextEditingController(
      text: row.qty.toString(),
    );

    String selectedUnit = row.unit.isNotEmpty ? row.unit : 'Kg';
    String selectedFrequency = ''; // start empty
    // Default start date = tomorrow (greater than today)
    final now = _now();
    DateTime? startDate =
        row.startDate ??
        DateTime(now.year, now.month, now.day).add(const Duration(days: 1));

    DateTime? endDate = row.endDate;

    final String productFullName = '${row.name} – ${row.variantTitle}';
    final double mrp = row.mrp;
    final double finalRate = row.costPrice;

    String _formatDate(DateTime? d) {
      return DateUtil.formatForUser(context, d);
    }

    showDialog(
      context: context,
      barrierDismissible: true,
      builder: (dialogCtx) {
        return Dialog(
          insetPadding: const EdgeInsets.symmetric(
            horizontal: 32,
            vertical: 24,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
          child: StatefulBuilder(
            builder: (ctx, setModalState) {
              // 🔥 ADD THIS HERE
              Widget requiredLabel(String text) {
                return RichText(
                  text: TextSpan(
                    text: text,
                    style: const TextStyle(color: Colors.black87, fontSize: 14),
                    children: const [
                      TextSpan(
                        text: " *",
                        style: TextStyle(
                          color: Colors.red,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                );
              }

              // 🔥 ENDS HERE
              // 🔹 helper: today without time
              DateTime _todayDate() {
                final now = _now();
                return DateTime(now.year, now.month, now.day);
              }

              Future<void> pickStartDate() async {
                final today = _todayDate();

                final minStartDate = widget.allowPastStartDate
                    ? DateTime(2020, 1, 1)
                    : today;

                final picked = await showDatePicker(
                  context: ctx,
                  initialDate:
                      (startDate != null && !startDate!.isBefore(minStartDate))
                      ? startDate!
                      : today,
                  firstDate: minStartDate,
                  lastDate: DateTime(2032),
                );

                if (picked != null) {
                  if (!widget.allowPastStartDate && picked.isBefore(today)) {
                    // extra safety; normally impossible due to firstDate
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text(
                          'Start date cannot be earlier than today.',
                        ),
                      ),
                    );
                    return;
                  }
                  setModalState(() => startDate = picked);

                  // if endDate is set but now < startDate, reset endDate
                  if (endDate != null && endDate!.isBefore(picked)) {
                    setModalState(() => endDate = null);
                  }
                }
              }

              Future<void> pickEndDate() async {
                final today = _todayDate();
                final DateTime minEnd =
                    (startDate != null && !startDate!.isBefore(today))
                    ? startDate!
                    : today;

                final picked = await showDatePicker(
                  context: ctx,
                  initialDate: (endDate != null && !endDate!.isBefore(minEnd))
                      ? endDate!
                      : minEnd,
                  firstDate: minEnd, // 🚫 cannot be before startDate
                  lastDate: DateTime(2032),
                );

                if (picked != null) {
                  if (picked.isBefore(minEnd)) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('End date cannot be before start date.'),
                      ),
                    );
                    return;
                  }
                  setModalState(() => endDate = picked);
                }
              }

              return ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 520),
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // 1. Product full name
                        Center(
                          child: Text(
                            productFullName,
                            style: const TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w600,
                            ),
                            textAlign: TextAlign.center,
                          ),
                        ),
                        const SizedBox(height: 16),

                        // 2. Variant full name
                        Text(
                          'Variant: ${row.variantTitle}',
                          style: const TextStyle(fontSize: 14),
                        ),
                        const SizedBox(height: 16),

                        // 3. Qty
                        TextField(
                          controller: qtyController,
                          keyboardType: TextInputType.number,
                          decoration: InputDecoration(
                            label: requiredLabel("Qty"),
                            border: const OutlineInputBorder(),
                          ),
                        ),
                        const SizedBox(height: 12),

                        // 4. Unit
                        DropdownButtonFormField<String>(
                          value: selectedUnit,
                          decoration: const InputDecoration(
                            labelText: 'Unit',
                            border: OutlineInputBorder(),
                          ),
                          items: const ['Kg', 'grams', 'Ltr', 'ml', 'pcs'].map((
                            u,
                          ) {
                            return DropdownMenuItem<String>(
                              value: u,
                              child: Text(u),
                            );
                          }).toList(),
                          onChanged: (val) {
                            if (val == null) return;
                            setModalState(() => selectedUnit = val);
                          },
                        ),
                        const SizedBox(height: 12),

                        // 5. Start Date
                        InkWell(
                          onTap: pickStartDate,
                          child: InputDecorator(
                            decoration: InputDecoration(
                              label: requiredLabel("Start Date"),
                              border: const OutlineInputBorder(),
                            ),
                            child: Text(_formatDate(startDate)),
                          ),
                        ),
                        const SizedBox(height: 12),

                        // 6. End Date
                        InkWell(
                          onTap: pickEndDate,
                          child: InputDecorator(
                            decoration: const InputDecoration(
                              labelText: 'End Date',
                              border: OutlineInputBorder(),
                            ),
                            child: Text(_formatDate(endDate)),
                          ),
                        ),
                        const SizedBox(height: 16),

                        // 7. MRP
                        Text(
                          'MRP: ₹${mrp.toStringAsFixed(2)}',
                          style: const TextStyle(fontSize: 14),
                        ),
                        const SizedBox(height: 8),

                        // 8. Unit (MRP unit)
                        Text(
                          'MRP Unit: $selectedUnit',
                          style: const TextStyle(fontSize: 14),
                        ),
                        const SizedBox(height: 8),

                        // 9. Final Rate
                        Text(
                          'Final Rate: ₹${finalRate.toStringAsFixed(2)}',
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 16),

                        // 10. Frequency dropdown
                        DropdownButtonFormField<String>(
                          value: selectedFrequency.isEmpty
                              ? null
                              : selectedFrequency,
                          decoration: InputDecoration(
                            label: requiredLabel("Frequency"),
                            border: const OutlineInputBorder(),
                          ),
                          hint: const Text("Unselected"), // 🔹 show UNSELECTED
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
                          onChanged: (val) {
                            if (val == null) return;
                            setModalState(() => selectedFrequency = val);
                          },
                        ),
                        const SizedBox(height: 24),

                        // Save Subscription button at bottom of dialog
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
                                // 🔹 validate dates
                                DateTime _todayDate() {
                                  final now = _now();
                                  return DateTime(now.year, now.month, now.day);
                                }

                                final today = _todayDate();

                                if (startDate == null) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    const SnackBar(
                                      content: Text(
                                        'Please select a start date.',
                                      ),
                                    ),
                                  );
                                  return;
                                }

                                final sd = DateTime(
                                  startDate!.year,
                                  startDate!.month,
                                  startDate!.day,
                                );

                                if (!widget.allowPastStartDate &&
                                    sd.isBefore(today)) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    const SnackBar(
                                      content: Text(
                                        'Start date cannot be earlier than today.',
                                      ),
                                    ),
                                  );
                                  return;
                                }

                                if (endDate != null) {
                                  final ed = DateTime(
                                    endDate!.year,
                                    endDate!.month,
                                    endDate!.day,
                                  );
                                  if (ed.isBefore(sd)) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      const SnackBar(
                                        content: Text(
                                          'End date cannot be before start date.',
                                        ),
                                      ),
                                    );
                                    return;
                                  }
                                }
                                // 🔥 NEW: Frequency selection required
                                if (selectedFrequency.isEmpty) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    const SnackBar(
                                      content: Text('Please select Frequency'),
                                    ),
                                  );
                                  return; // stop Save
                                }

                                // 1) copy dialog values into the row model
                                row.qty =
                                    double.tryParse(qtyController.text) ?? 1;
                                row.unit = selectedUnit;
                                row.frequency = selectedFrequency;
                                row.startDate = startDate;
                                row.endDate = endDate;

                                // 2) Mark only this row as selected inside this type
                                setState(() {
                                  for (final pr in type.products) {
                                    pr.selected = identical(pr, row);
                                  }
                                });

                                // Operator/customer-change flow must remain unchanged.
                                // It should not open the logged-in operator's address screen.
                                if (_isOperatorCustomerMode) {
                                  final ok = await _submitSelectedProducts([
                                    type,
                                  ]);

                                  if (!mounted) return;

                                  if (ok) {
                                    Navigator.of(dialogCtx).pop();

                                    ScaffoldMessenger.of(context).showSnackBar(
                                      const SnackBar(
                                        content: Text('Subscription saved'),
                                      ),
                                    );
                                  }

                                  return;
                                }

                                // Customer flow: open the existing address screen in selection mode.
                                final selectedAddress =
                                    await Navigator.push<Map<String, dynamic>>(
                                      context,
                                      MaterialPageRoute(
                                        builder: (_) => const MyAddressesScreen(
                                          subscriptionSelectionMode: true,
                                        ),
                                      ),
                                    );

                                if (!mounted) return;

                                // User pressed Back without selecting/saving.
                                if (selectedAddress == null) {
                                  return;
                                }

                                final selectedAddressId = int.tryParse(
                                  selectedAddress['id'].toString(),
                                );

                                if (selectedAddressId == null) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    const SnackBar(
                                      content: Text('Invalid delivery address'),
                                    ),
                                  );
                                  return;
                                }

                                // Address screen is now closed.
                                // Continue the existing subscription save process here.
                                final ok = await _submitSelectedProducts([
                                  type,
                                ], addressId: selectedAddressId);

                                if (!mounted) return;

                                if (ok) {
                                  Navigator.of(dialogCtx).pop();

                                  ScaffoldMessenger.of(context).showSnackBar(
                                    const SnackBar(
                                      content: Text('Subscription saved'),
                                    ),
                                  );
                                }
                              },

                              child: const Text('Next'),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        );
      },
    );
  }

  Future<void> _pickAsOfDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _asOfDate,
      firstDate: DateTime(2020, 1, 1),
      lastDate: DateTime(2100, 12, 31),
    );

    if (picked == null) return;

    setState(() {
      _asOfDate = DateTime(picked.year, picked.month, picked.day);
    });

    // reload for current tab
    await _loadGroupedSubscriptions(tabIndex: _currentTabIndex);
  }

  Future<void> _loadGroupedSubscriptions({int tabIndex = 0}) async {
    if (_isGroupsLoading) return; // 👈 stop multiple API calls
    setState(() {
      _isGroupsLoading = true;
      _groupsError = null;

      if (tabIndex == 0) _groupsActive.clear();
      if (tabIndex == 1) _groupsPaused.clear();
      if (tabIndex == 2) _groupsCancel.clear();
    });

    // 👇 decide tab param based on tab index
    String tabParam;
    if (tabIndex == 0) {
      tabParam = 'active';
    } else if (tabIndex == 1) {
      tabParam = 'paused';
    } else {
      tabParam = 'cancel';
    }

    try {
      final prefs = await SharedPreferences.getInstance();
      final token = prefs.getString('auth_token');

      // 👇 use kApiBase from api_config.dart + tab query
      // final String dateParam = '2025-12-24'; // yyyy-MM-dd

      // final uri = Uri.parse(
      //   '$kApiBase/my-subscriptions?tab=$tabParam&date=$dateParam',
      // );

      final String dateParam = DateFormat('yyyy-MM-dd').format(_asOfDate);
      final uri = _withCustomerId(
        '$kApiBase/my-subscriptions?tab=$tabParam&date=$dateParam',
      );

      final resp = await _client.get(
        uri,
        headers: {
          'Accept': 'application/json',
          'Content-Type': 'application/json',
          if (token != null) 'Authorization': 'Bearer $token',
        },
      );

      if (!mounted) return;

      if (resp.statusCode == 200) {
        final body = jsonDecode(resp.body) as Map<String, dynamic>;
        final List data = body['data'] as List? ?? [];

        final parsed = data
            .map((e) => SubscriptionGroup.fromJson(e as Map<String, dynamic>))
            .toList();

        setState(() {
          if (tabIndex == 0) _groupsActive.addAll(parsed);
          if (tabIndex == 1) _groupsPaused.addAll(parsed);
          if (tabIndex == 2) _groupsCancel.addAll(parsed);

          _isGroupsLoading = false;
        });
      } else {
        setState(() {
          _groupsError = 'Server error: ${resp.statusCode}';
          _isGroupsLoading = false;
        });
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _groupsError = 'Failed to load: $e';
        _isGroupsLoading = false;
      });
    }
  }

  Future<List<SubscriptionTypeOption>>? _typesFuture;
  final Map<String, Future<List<ProductRow>>> _productsBySubTypeFutures = {};
  final Map<String, Future<List<dynamic>>> _variantFuturesByProductId = {};
  // for Add Subscription modal (types + subtypes cache)
  List<SubscriptionTypeOption> _typeOptions = [];
  bool _isTypesLoading = false;
  String? _typesError;
  final TextEditingController _searchController = TextEditingController();
  Timer? _debounce;

  String _searchQuery = '';
  String? _selectedFrequency; // Daily / Alternate / Weekly / null
  String? _selectedType; // Milk / Vegetables / ...
  String? _selectedSubType; // Cow Milk 1L / Leafy Vegetables / ...

  // REAL DATA
  final List<Subscription> _subscriptions = [];
  bool _isLoading = false;

  // late final http.Client _client;
  // late final bool _ownsClient;

  @override
  void initState() {
    super.initState();

    _ownsClient = widget.client == null;
    _client = widget.client ?? http.Client();

    // ✅ injectable "today"
    final n = (widget.now?.call() ?? DateTime.now());
    _asOfDate = DateTime(n.year, n.month, n.day);

    _typesFuture = _fetchTypeAndSubTypes();
    _loadGroupedSubscriptions(tabIndex: 0);

    _lastHandledAutoOpenRequestId = widget.autoOpenRequestId;

    if (widget.autoOpenRequestId > 0) {
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        if (!mounted) return;
        final typeName = widget.openTypeName;
        if (typeName != null && typeName.isNotEmpty) {
          await _openTypeProductsByName(typeName);
        } else {
          _openAddSubscriptionModal();
        }
      });
    }
  }

  @override
  void didUpdateWidget(covariant TabSubscriptions oldWidget) {
    super.didUpdateWidget(oldWidget);

    if (widget.autoOpenRequestId > 0 &&
        widget.autoOpenRequestId != _lastHandledAutoOpenRequestId) {
      _lastHandledAutoOpenRequestId = widget.autoOpenRequestId;

      WidgetsBinding.instance.addPostFrameCallback((_) async {
        if (!mounted) return;
        final typeName = widget.openTypeName;
        if (typeName != null && typeName.isNotEmpty) {
          await _openTypeProductsByName(typeName);
        } else {
          _openAddSubscriptionModal();
        }
      });
    }
  }

  Future<void> _preloadTypeAndSubTypes() async {
    setState(() {
      _isTypesLoading = true;
      _typesError = null;
    });

    try {
      final types = await (_typesFuture ??= _fetchTypeAndSubTypes());
      if (!mounted) return;
      setState(() {
        _typeOptions = types;
        _isTypesLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _typeOptions = [];
        _isTypesLoading = false;
        _typesError = e.toString();
      });
    }
  }

  // ---------------------------------------------------------------------------
  // API: GET /api/my-subscriptions
  // ---------------------------------------------------------------------------

  Future<List<SubscriptionTypeOption>> _fetchTypeAndSubTypes() async {
    // ✅ Use a local client only for this preload (prevents "client closed" mid-loop)
    final http.Client c = http.Client();

    try {
      // 1) Load all subscription types
      final typesResp = await c
          .get(Uri.parse('$kApiBase/subscriptions'))
          .timeout(const Duration(seconds: 15));

      if (typesResp.statusCode != 200) {
        throw Exception(
          'Failed to load subscription types (${typesResp.statusCode})',
        );
      }

      final typesJson = jsonDecode(typesResp.body);
      final List typesData = typesJson['data'] as List? ?? [];

      final List<SubscriptionTypeOption> result = [];

      // 2) For each type, load sub-types
      for (final t in typesData) {
        final String typeId = t['id'].toString();
        final String typeName = t['name']?.toString() ?? '';

        List<SubTypeOption> subTypeOptions = [];

        try {
          final uri = Uri.parse('$kApiBase/subscription-sub-types/$typeId');
          final resp = await c.get(uri).timeout(const Duration(seconds: 10));

          if (resp.statusCode == 200) {
            final subJson = jsonDecode(resp.body);
            final List subData = subJson['data'] as List? ?? [];

            subTypeOptions = subData.map<SubTypeOption>((s) {
              return SubTypeOption(
                id: s['id'].toString(),
                name: s['name']?.toString() ?? '',
              );
            }).toList();
          } else {
            debugPrint(
              'Sub-types load failed for type=$typeId (${resp.statusCode})',
            );
          }
        } on TimeoutException catch (e) {
          debugPrint('Sub-types timeout for type=$typeId: $e');
        } catch (e) {
          debugPrint('Sub-types error for type=$typeId: $e');
        }

        result.add(
          SubscriptionTypeOption(
            id: typeId,
            name: typeName,
            subTypes: subTypeOptions,
          ),
        );
      }

      return result;
    } finally {
      c.close();
    }
  }

  Future<void> _openTypeProductsByName(String typeName) async {
    final types = await (_typesFuture ??= _fetchTypeAndSubTypes());
    if (!mounted || types.isEmpty) return;

    final type = types.firstWhere(
      (t) => t.name.toLowerCase() == typeName.toLowerCase(),
      orElse: () => types.first,
    );

    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => _SubscriptionTypeProductsScreen(
          type: type,
          fetchProductsForSubType: _fetchProductsForSubType,
          onProductTap: _openProductConfigDialog,
        ),
      ),
    );
  }

  Future<void> _loadSubscriptions() async {
    setState(() {
      _isLoading = true;
    });

    try {
      final prefs = await SharedPreferences.getInstance();
      final token = prefs.getString('auth_token');

      // ✅ index URL, not store-from-selection
      final uri = _withCustomerId('$kApiBase/my-subscriptions');

      final resp = await http
          .get(
            uri,
            headers: {
              'Accept': 'application/json',
              if (token != null) 'Authorization': 'Bearer $token',
            },
          )
          .timeout(const Duration(seconds: 8));

      if (!mounted) return;

      if (resp.statusCode == 200) {
        final body = jsonDecode(resp.body);
        final List data = body['data'] as List? ?? [];

        final List<Subscription> parsed = data.map((raw) {
          return Subscription(
            id: raw['id'].toString(),
            type: raw['type'] ?? '',
            subType: raw['sub_type'] ?? '',
            productName: raw['product_name'] ?? '',
            vendorName: raw['vendor_name'] ?? '',
            frequency: raw['frequency'] ?? '',
            quantity: raw['quantity'] ?? '',
            nextDelivery:
                DateTime.tryParse(raw['next_delivery'] ?? '') ?? DateTime.now(),
            cluster: raw['cluster'] ?? '',
            nagar: raw['nagar'] ?? '',
            prepaid: (raw['prepaid'] ?? false) == true,
            status: _parseStatus(raw['status']),
          );
        }).toList();

        setState(() {
          _subscriptions
            ..clear()
            ..addAll(parsed);
          _isLoading = false;
        });
      } else {
        setState(() {
          _subscriptions.clear();
          _isLoading = false;
        });
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _subscriptions.clear();
        _isLoading = false;
      });
    }
  }

  Future<List<ProductRow>> _fetchProductsForSubType(String subTypeId) {
    return _productsBySubTypeFutures.putIfAbsent(
      subTypeId,
      () => _fetchProductsForSubTypeUncached(subTypeId),
    );
  }

  Future<List<ProductRow>> _fetchProductsForSubTypeUncached(
    String subTypeId,
  ) async {
    final response = await _client.get(
      Uri.parse('$kApiBase/products/$subTypeId'),
    );
    if (response.statusCode != 200) {
      _productsBySubTypeFutures.remove(subTypeId);
      throw Exception('Failed to load products');
    }

    final data = jsonDecode(response.body);
    final List productsData = data['data'] as List? ?? [];
    double toDouble(dynamic v) => double.tryParse(v?.toString() ?? '') ?? 0.0;

    final groupedRows = await Future.wait(
      productsData.map<Future<List<ProductRow>>>((prod) async {
        final productId = prod['product_id'].toString();
        final name = prod['title']?.toString() ?? '';
        final imageUrl = prod['img_src']?.toString() ?? '';
        final mrp = toDouble(prod['mrp']);
        final discountPercent = toDouble(prod['discount_percent']);
        final discountAmount = toDouble(prod['discount_amount']);
        final costPrice = toDouble(prod['cost_price']);

        final variants = await _variantFuturesByProductId.putIfAbsent(
          productId,
          () async {
            final vResp = await _client.get(
              Uri.parse('$kApiBase/products/$productId/variants'),
            );
            if (vResp.statusCode != 200) return <dynamic>[];
            final vData = jsonDecode(vResp.body);
            return List<dynamic>.from(vData['data'] as List? ?? const []);
          },
        );

        return variants.map<ProductRow>((v) {
          final variantPrice = toDouble(v['variant_price']);
          return ProductRow(
            productId: productId,
            variantId: v['variant_id'].toString(),
            name: name,
            variantTitle: v['variant_title']?.toString() ?? '',
            imageUrl: imageUrl,
            price: variantPrice,
            mrp: mrp != 0 ? mrp : variantPrice,
            discountPercent: discountPercent,
            discountAmount: discountAmount,
            costPrice: costPrice,
            qty: 1,
            unit: 'Kg',
            frequency: 'daily',
          );
        }).toList();
      }),
    );

    return groupedRows.expand((rows) => rows).toList();
  }

  SubscriptionStatus _parseStatus(dynamic raw) {
    final v = (raw ?? '').toString().toLowerCase();
    switch (v) {
      case 'active':
        return SubscriptionStatus.active;
      case 'paused':
        return SubscriptionStatus.paused;
      case 'ended':
      case 'cancelled':
      case 'canceled':
      case 'archived':
        return SubscriptionStatus.ended;
      default:
        return SubscriptionStatus.active;
    }
  }

  void _onSearchChanged() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 300), () {
      setState(() {
        _searchQuery = _searchController.text.trim().toLowerCase();
      });
    });
  }

  @override
  void dispose() {
    if (_ownsClient) {
      _client.close();
    }
    super.dispose();
  }

  // ---------------------------------------------------------------------------
  // Common "Add subscription" entry point
  // ---------------------------------------------------------------------------

  void _openAddSubscriptionModal() {
    showDialog(
      context: context,
      barrierDismissible: true,
      builder: (ctx) {
        return Dialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
          insetPadding: const EdgeInsets.symmetric(
            horizontal: 20,
            vertical: 60,
          ),
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: SizedBox(
              width: double.infinity,
              height: MediaQuery.of(ctx).size.height * 0.7,
              child: FutureBuilder<List<SubscriptionTypeOption>>(
                // 👇 cached future, so API not called every time
                future:
                    _typesFuture ?? (_typesFuture = _fetchTypeAndSubTypes()),
                builder: (ctx, snapshot) {
                  if (snapshot.connectionState == ConnectionState.waiting) {
                    return const Center(child: CircularProgressIndicator());
                  }

                  if (snapshot.hasError) {
                    return Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Text('Failed to load subscription types'),
                          const SizedBox(height: 8),
                          Text(
                            '${snapshot.error}',
                            style: const TextStyle(fontSize: 11),
                          ),
                          const SizedBox(height: 12),
                          ElevatedButton(
                            onPressed: () {
                              setState(() {
                                _typesFuture = _fetchTypeAndSubTypes(); // ✅
                              });
                            },

                            child: const Text('Retry'),
                          ),
                        ],
                      ),
                    );
                  }

                  final types = snapshot.data ?? [];

                  return StatefulBuilder(
                    builder: (ctx, setModalState) {
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          // =================== HEADER ===================
                          Row(
                            children: [
                              const Expanded(
                                child: Text(
                                  'Add Subscription',
                                  style: TextStyle(
                                    fontSize: 18,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                              IconButton(
                                icon: const Icon(Icons.close),
                                onPressed: () {
                                  Navigator.pop(ctx); // close modal only
                                },
                              ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          const Text(
                            'Select subscription types & sub-types.\n'
                            'Data is coming from Laravel (subscriptions & sub-types).',
                            style: TextStyle(fontSize: 12),
                          ),
                          const SizedBox(height: 12),

                          // =================== LIST OF TYPES ===================
                          Expanded(
                            child: ListView.builder(
                              itemCount: types.length,
                              itemBuilder: (context, index) {
                                final type = types[index];

                                return Card(
                                  elevation: 0,
                                  margin: const EdgeInsets.only(bottom: 8),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(14),
                                    side: BorderSide(
                                      color: Colors.grey.shade300,
                                      width: 0.7,
                                    ),
                                  ),
                                  child: ListTile(
                                    leading: const Icon(
                                      Icons.category_outlined,
                                    ),
                                    title: Text(
                                      type.name,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                    trailing: const Icon(Icons.chevron_right),
                                    onTap: () {
                                      // Navigator.of(ctx).pop();

                                      Navigator.push(
                                        context,
                                        MaterialPageRoute(
                                          builder: (_) =>
                                              _SubscriptionTypeProductsScreen(
                                                type: type,
                                                fetchProductsForSubType:
                                                    _fetchProductsForSubType,
                                                onProductTap:
                                                    _openProductConfigDialog,
                                              ),
                                        ),
                                      );
                                    },
                                  ),
                                );
                              },
                            ),
                          ),

                          const SizedBox(height: 8),
                        ],
                      );
                    },
                  );
                },
              ),
            ),
          ),
        );
      },
    );
  }

  void _openEditSubscriptionModal(
    BuildContext context, {
    required String itemId,
    required String productName,
    required String productId, // ✅ add
    required String variantId, // ✅ add
    required double price, // ✅ add
    required double mrp, // ✅ add
    required double costPrice, // ✅ add
    required double discountPercent, // ✅ add
    required double discountAmount, // ✅ add
    required double qty, // ✅ ADD THIS
    required String unit,
    required String frequency,

    String? startDateIso,
    String? endDateIso,
    bool isPause = false,
    bool isCancel = false,
    bool isResume = false,
    bool isRestart = false,
    SubscriptionGroupItem? actionItem,
    int? actionReloadTab,
  }) {
    final TextEditingController qtyController = TextEditingController(
      // Qty = 0 when opened from Pause or Cancel; otherwise existing qty
      text: (isPause || isCancel) ? '0' : qty.toString(),
    );

    final bool isUpdate = !(isPause || isCancel || isResume || isRestart);

    final String modalTitle = isPause
        ? 'Pause: $productName'
        : isCancel
        ? 'Cancel: $productName'
        : isResume
        ? 'Resume: $productName'
        : isRestart
        ? 'Restart: $productName'
        : 'Edit: $productName';

    final String saveLabel = isPause
        ? 'Pause'
        : isCancel
        ? 'Cancel'
        : isResume
        ? 'Resume'
        : isRestart
        ? 'Restart'
        : 'Save';
    // Normalise unit so it always matches dropdown values
    String selectedUnit = unit.toLowerCase();
    if (!['pcs', 'ltr', 'ml', 'kg'].contains(selectedUnit)) {
      selectedUnit = 'pcs';
    }

    String _normalizeFrequency(String f) {
      final v = (f).trim().toLowerCase();

      // already-correct backend keys
      if ([
        'daily',
        'alternate_days',
        'weekdays',
        'weekends',
        'sat',
        'sun',
        'custom',
        'on_demand',
      ].contains(v)) {
        return v;
      }

      // UI labels / old values
      if (v == 'daily') return 'daily';
      if (v == 'alternate') return 'alternate_days';
      if (v == 'alternate days') return 'alternate_days';
      if (v == 'weekly') return 'weekdays'; // or change to your meaning
      if (v == 'weekdays') return 'weekdays';
      if (v == 'weekends') return 'weekends';

      // fallback
      return 'daily';
    }

    String selectedFrequency = _normalizeFrequency(frequency);

    // Pre-fill from existing dates if available
    final now = DateTime.now();

    DateTime? startDate = DateTime(
      now.year,
      now.month,
      now.day,
    ).add(const Duration(days: 1));

    DateTime? endDate = (endDateIso != null && endDateIso.isNotEmpty)
        ? DateTime.tryParse(endDateIso)
        : null;

    // When pausing/cancelling, default start date to tomorrow
    if (isPause || isCancel) {
      final now = _now();
      final today = DateTime(now.year, now.month, now.day);
      final tomorrow = today.add(const Duration(days: 1));

      startDate = tomorrow;

      if (isPause) {
        endDate = null; // ✅ keep empty until user selects
      } else if (isCancel) {
        endDate = null; // ✅ already correct
      }
    }
    String _formatDateUi(DateTime? d) {
      return DateUtil.formatForUser(context, d);
    }

    final titleText = isPause
        ? "Pause: $productName"
        : isCancel
        ? "Cancel: $productName"
        : isResume
        ? "Resume: $productName"
        : isRestart
        ? "Restart: $productName"
        : "Edit: $productName";

    final actionButtonText = isPause
        ? "Pause Subscription"
        : isCancel
        ? "Cancel Subscription"
        : isResume
        ? "Resume Subscription"
        : isRestart
        ? "Restart Subscription"
        : "Save Subscription";
    showDialog(
      context: context,
      barrierDismissible: true,
      builder: (dialogCtx) {
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            Widget requiredLabel(String text) {
              return RichText(
                text: TextSpan(
                  text: text,
                  style: const TextStyle(color: Colors.black87, fontSize: 14),
                  children: const [
                    TextSpan(
                      text: " *",
                      style: TextStyle(
                        color: Colors.red, // 🔴 only star red
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
              );
            }

            DateTime _todayDate() {
              final now = _now();
              return DateTime(now.year, now.month, now.day);
            }

            Future<void> pickStartDate() async {
              final today = _todayDate();
              final minStart = today.add(const Duration(days: 1)); // > today

              final picked = await showDatePicker(
                context: ctx,
                initialDate:
                    (startDate != null && !startDate!.isBefore(minStart))
                    ? startDate!
                    : minStart,
                firstDate: minStart, // 🔥 strictly greater than today
                lastDate: DateTime(2032),
              );
              if (picked != null) {
                if (picked.isBefore(minStart)) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('Start date must be greater than today.'),
                    ),
                  );
                  return;
                }
                setModalState(() => startDate = picked);

                if (endDate != null && endDate!.isBefore(picked)) {
                  setModalState(() => endDate = null);
                }
              }
            }

            Future<void> pickEndDate() async {
              final today = _todayDate();
              final DateTime effectiveStart =
                  (startDate != null && startDate!.isAfter(today))
                  ? startDate!
                  : today.add(const Duration(days: 1));
              final DateTime minEnd = effectiveStart; // >= startDate (> today)

              final picked = await showDatePicker(
                context: ctx,
                initialDate: (endDate != null && !endDate!.isBefore(minEnd))
                    ? endDate!
                    : minEnd,
                firstDate: minEnd,
                lastDate: DateTime(2032),
              );
              if (picked != null) {
                if (picked.isBefore(minEnd)) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('End date cannot be before start date.'),
                    ),
                  );
                  return;
                }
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
                constraints: const BoxConstraints(
                  maxWidth: 520, // nice centered card on tablet/desktop
                ),
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Center(
                          child: Text(
                            titleText,
                            style: const TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),

                        const SizedBox(height: 20),

                        // Qty
                        TextField(
                          controller: qtyController,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                            labelText: "Qty",
                            border: OutlineInputBorder(),
                          ),
                        ),
                        const SizedBox(height: 12),

                        // Unit
                        DropdownButtonFormField<String>(
                          value: selectedUnit,
                          items: const ["pcs", "ltr", "ml", "kg"]
                              .map(
                                (u) => DropdownMenuItem<String>(
                                  value: u,
                                  child: Text(u),
                                ),
                              )
                              .toList(),
                          onChanged: (val) {
                            if (val == null) return;
                            setModalState(() => selectedUnit = val);
                          },
                          decoration: const InputDecoration(
                            labelText: "Unit",
                            border: OutlineInputBorder(),
                          ),
                        ),
                        const SizedBox(height: 12),

                        // Frequency (Laravel-style options)
                        DropdownButtonFormField<String>(
                          // Always show current frequency value
                          value: selectedFrequency,
                          decoration: InputDecoration(
                            labelText: isPause
                                ? 'Frequency (paused)'
                                : 'Frequency',
                            border: const OutlineInputBorder(),
                          ),
                          hint: const Text('Unselected'),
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
                              ? null // 🔒 disabled in Pause mode
                              : (val) {
                                  if (val == null) return;
                                  setModalState(() => selectedFrequency = val);
                                },
                        ),

                        const SizedBox(height: 12),

                        // Start Date
                        InkWell(
                          onTap: pickStartDate,
                          child: InputDecorator(
                            decoration: InputDecoration(
                              label: isCancel
                                  ? requiredLabel(
                                      "Start Date",
                                    ) // 🔴 star only in Cancel
                                  : const Text(
                                      "Start Date",
                                    ), // normal in Edit/Pause
                              border: const OutlineInputBorder(),
                            ),
                            child: Text(_formatDateUi(startDate)),
                          ),
                        ),
                        const SizedBox(height: 12),

                        // End Date
                        InkWell(
                          onTap: isCancel
                              ? null
                              : pickEndDate, // disabled in Cancel
                          child: InputDecorator(
                            decoration: InputDecoration(
                              label: const Text("End Date"),
                              border: const OutlineInputBorder(),
                            ),
                            child: Text(_formatDateUi(endDate)),
                          ),
                        ),
                        const SizedBox(height: 20),

                        Row(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            TextButton(
                              onPressed: () => Navigator.of(dialogCtx).pop(),
                              child: const Text("CANCEL"),
                            ),
                            const SizedBox(width: 8),
                            ElevatedButton(
                              key: const ValueKey('btn_submit_change'),
                              onPressed: () async {
                                // ✅ RESUME
                                if (isResume) {
                                  final newQty =
                                      double.tryParse(
                                        qtyController.text.trim(),
                                      ) ??
                                      qty;
                                  final unitValue = selectedUnit;
                                  final freqValue = selectedFrequency;

                                  final String? startDateStr =
                                      (startDate == null)
                                      ? null
                                      : _formatYmd(startDate!);
                                  final String? endDateStr = (endDate == null)
                                      ? null
                                      : _formatYmd(endDate!);

                                  Navigator.of(dialogCtx).pop();

                                  await _resumeSubscription(
                                    actionItem!, // paused item
                                    reloadTab: actionReloadTab ?? 1,
                                    qty: newQty,
                                    unit: unitValue,
                                    frequencyType: freqValue,
                                    startDateYmd: startDateStr,
                                    endDateYmd: endDateStr,
                                  );

                                  // ✅ refresh Active also because it moves to Active
                                  await _loadGroupedSubscriptions(tabIndex: 0);
                                  return;
                                }

                                // ✅ RESTART
                                if (isRestart) {
                                  final newQty =
                                      double.tryParse(
                                        qtyController.text.trim(),
                                      ) ??
                                      qty;
                                  final unitValue = selectedUnit;
                                  final freqValue = selectedFrequency;

                                  final String? startDateStr =
                                      (startDate == null)
                                      ? null
                                      : _formatYmd(startDate!);
                                  final String? endDateStr = (endDate == null)
                                      ? null
                                      : _formatYmd(endDate!);

                                  Navigator.of(dialogCtx).pop();

                                  await _restartSubscription(
                                    actionItem!, // cancelled item
                                    reloadTab: actionReloadTab ?? 2,
                                    qty: newQty,
                                    unit: unitValue,
                                    frequencyType: freqValue,
                                    startDateYmd: startDateStr,
                                    endDateYmd: endDateStr,
                                  );

                                  await _loadGroupedSubscriptions(tabIndex: 0);
                                  return;
                                }

                                // 🔹 validate dates
                                DateTime _todayDate() {
                                  final now = _now();
                                  return DateTime(now.year, now.month, now.day);
                                }

                                final today = _todayDate();

                                // ✅ Start Date mandatory ONLY for Cancel
                                if (isCancel && startDate == null) {
                                  _showSnack('Please select a start date.');
                                  return;
                                }

                                // If a start date is provided (Edit/Pause/Cancel), enforce >= today
                                DateTime? sd;
                                if (startDate != null) {
                                  sd = DateTime(
                                    startDate!.year,
                                    startDate!.month,
                                    startDate!.day,
                                  );

                                  if (sd.isBefore(today)) {
                                    _showSnack(
                                      'Start date cannot be earlier than today.',
                                    );
                                    return;
                                  }
                                }

                                // If both dates are given, ensure End >= Start
                                if (startDate != null &&
                                    endDate != null &&
                                    sd != null) {
                                  final ed = DateTime(
                                    endDate!.year,
                                    endDate!.month,
                                    endDate!.day,
                                  );

                                  if (ed.isBefore(sd)) {
                                    _showSnack(
                                      'End date cannot be before start date.',
                                    );
                                    return;
                                  }
                                }

                                // ✅ End Date mandatory ONLY for Pause
                                // if (isPause && endDate == null) {
                                //   _showSnack('Please select an end date.');
                                //   return;
                                // }

                                // 1) Parse values from UI
                                final newQty =
                                    double.tryParse(
                                      qtyController.text.trim(),
                                    ) ??
                                    qty;
                                final String freqValue =
                                    selectedFrequency; // e.g. 'weekdays'
                                final String unitValue = selectedUnit;

                                String? startDateStr;
                                String? endDateStr;

                                if (startDate != null) {
                                  startDateStr =
                                      "${startDate!.year.toString().padLeft(4, '0')}-"
                                      "${startDate!.month.toString().padLeft(2, '0')}-"
                                      "${startDate!.day.toString().padLeft(2, '0')}";
                                }

                                if (endDate != null) {
                                  endDateStr =
                                      "${endDate!.year.toString().padLeft(4, '0')}-"
                                      "${endDate!.month.toString().padLeft(2, '0')}-"
                                      "${endDate!.day.toString().padLeft(2, '0')}";
                                }

                                // 2) Get token
                                final prefs =
                                    await SharedPreferences.getInstance();
                                final token = prefs.getString('auth_token');

                                if (token == null) {
                                  if (context.mounted) {
                                    _showSnack(
                                      'Not logged in. Please login again.',
                                    );
                                  }
                                  return;
                                }
                                // ✅ Pause / Cancel → POST change (do not PUT)
                                if (isPause || isCancel) {
                                  final String action = isPause
                                      ? 'pause'
                                      : 'cancel';

                                  // ---- validate required dates ----
                                  if (startDate == null) {
                                    _showSnack('Please select a start date.');
                                    return;
                                  }
                                  // if (isPause && endDate == null) {
                                  //   _showSnack('Please select an end date.');
                                  //   return;
                                  // }

                                  // ---- normalize to date-only (no time) ----
                                  final DateTime sd = DateTime(
                                    startDate!.year,
                                    startDate!.month,
                                    startDate!.day,
                                  );
                                  // final DateTime? ed = isPause
                                  //     ? DateTime(
                                  //         endDate!.year,
                                  //         endDate!.month,
                                  //         endDate!.day,
                                  //       )
                                  //     : null;

                                  // ---- build YMD strings (ALWAYS yyyy-MM-dd) ----
                                  final String startYmd = _formatYmd(
                                    startDate!,
                                  );
                                  final String? endYmd =
                                      (isPause && endDate != null)
                                      ? _formatYmd(endDate!)
                                      : null;

                                  // ---- request ----
                                  final Uri changeUri = Uri.parse(
                                    '$kApiBase/my-subscriptions/change',
                                  );

                                  final Map<String, dynamic> changePayload = {
                                    "items": [
                                      {
                                        "original_item_id": int.parse(itemId),
                                        "product_id": int.parse(productId),
                                        "variant_id": int.parse(variantId),
                                        "qty": 0,
                                        "unit": unitValue,
                                        "frequency_type": null,
                                        "start_date": startYmd,
                                        "end_date": endYmd,
                                        "price": price,
                                        "mrp": mrp,
                                        "cost_price": costPrice,
                                        "discount_percent": discountPercent,
                                        "discount_amount": discountAmount,
                                        "action": action,
                                      },
                                    ],
                                  };
                                  _addCustomerIdToPayload(changePayload);
                                  debugPrint("CHANGE URL => $changeUri");
                                  debugPrint(
                                    "PAUSE/CANCEL PAYLOAD => ${jsonEncode(changePayload)}",
                                  );

                                  http.Response resp;
                                  try {
                                    resp = await _client.post(
                                      changeUri,
                                      headers: {
                                        'Accept': 'application/json',
                                        'Content-Type': 'application/json',
                                        'Authorization': 'Bearer $token',
                                      },
                                      body: jsonEncode(changePayload),
                                    );
                                  } catch (e) {
                                    _showSnack(
                                      'Network error: $e',
                                    ); // ✅ this is where "Failed to fetch" lands
                                    return;
                                  }

                                  debugPrint(
                                    "CHANGE RESP: ${resp.statusCode} ${resp.body}",
                                  );

                                  if (!context.mounted) return;

                                  if (resp.statusCode == 200 ||
                                      resp.statusCode == 201) {
                                    await _loadGroupedSubscriptions(
                                      tabIndex: 0,
                                    );
                                    Navigator.of(dialogCtx).pop();
                                    _showSnack('Change submitted ($action)');
                                  } else {
                                    _showSnack(
                                      'Change failed (${resp.statusCode}) ${resp.body}',
                                    );
                                  }
                                  return;
                                }

                                // 3) Call API: PUT /api/my-subscriptions/items/{itemId}
                                final uri = Uri.parse(
                                  '$kApiBase/my-subscriptions/items/$itemId',
                                );

                                // ---------- BUILD PAYLOAD ----------
                                final Map<String, dynamic> payload = {
                                  'qty': newQty,
                                  'unit': unitValue,
                                  'frequency_type': freqValue,
                                  'start_date': startDateStr,
                                  'end_date': endDateStr,
                                };
                                _addCustomerIdToPayload(payload);

                                // 🔹 Set status based on which modal this is:
                                if (isPause) {
                                  payload['status'] = 'paused';
                                } else if (isCancel) {
                                  payload['status'] = 'cancelled';
                                }
                                // (Edit case: neither isPause nor isCancel → no status sent → stays active)

                                // ---------- SEND THE REQUEST ----------
                                final resp = await http.put(
                                  uri,
                                  headers: {
                                    'Accept': 'application/json',
                                    'Content-Type': 'application/json',
                                    'Authorization': 'Bearer $token',
                                  },
                                  body: jsonEncode(payload),
                                );

                                if (!context.mounted) return;

                                if (resp.statusCode == 200) {
                                  // reload list & close dialog
                                  await _loadGroupedSubscriptions(
                                    tabIndex: 0,
                                  ); // reload Active tab
                                  Navigator.of(dialogCtx).pop();

                                  _showSnack('Subscription updated');
                                } else {
                                  _showSnack(
                                    'Failed to update (${resp.statusCode})',
                                  );
                                }
                              },

                              child: Text(actionButtonText),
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

  Future<void> _pauseSubscription(SubscriptionGroupItem item) async {
    try {
      final uri = Uri.parse(
        '$kApiBase/my-subscriptions/items/${item.id}/pause',
      );

      final prefs = await SharedPreferences.getInstance();
      final token = prefs.getString('auth_token');

      final resp = await _client.post(
        uri,
        headers: {
          'Accept': 'application/json',
          'Content-Type': 'application/json',
          if (token != null) 'Authorization': 'Bearer $token',
        },
      );

      if (!mounted) return;

      if (resp.statusCode == 200) {
        _showSnack('Subscription paused'); // 👈 use helper
        await _loadGroupedSubscriptions(tabIndex: 0);
      } else {
        _showSnack('Failed to pause: ${resp.statusCode}');
      }
    } catch (e) {
      if (!mounted) return;
      _showSnack('Network error: $e');
    }
  }

  Future<void> _cancelSubscription(
    SubscriptionGroupItem item,
    DateTime startDate,
  ) async {
    try {
      final uri = Uri.parse(
        '$kApiBase/my-subscriptions/items/${item.id}/cancel',
      );

      final prefs = await SharedPreferences.getInstance();
      final token = prefs.getString('auth_token');

      final resp = await _client.post(
        uri,
        headers: {
          'Accept': 'application/json',
          'Content-Type': 'application/json',
          if (token != null) 'Authorization': 'Bearer $token',
        },
        body: jsonEncode({
          'start_date': startDate.toIso8601String().substring(0, 10),
        }),
      );

      if (!mounted) return;

      if (resp.statusCode == 200) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Subscription cancelled')));
        await _loadGroupedSubscriptions(tabIndex: 0);
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to cancel: ${resp.statusCode}')),
        );
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Network error: $e')));
    }
  }

  Future<void> _resumeSubscription(
    SubscriptionGroupItem item, {
    required int reloadTab,

    // ✅ optional overrides from modal
    double? qty,
    String? unit,
    String? frequencyType,
    String? startDateYmd,
    String? endDateYmd,
  }) async {
    try {
      final uri = Uri.parse(
        '$kApiBase/my-subscriptions/items/${item.actionId}/resume',
      );

      final prefs = await SharedPreferences.getInstance();
      final token = prefs.getString('auth_token');

      // ✅ fallback to existing item values if modal didn’t pass
      final payload = {
        "qty": qty ?? item.qty,
        "unit": unit ?? item.unit,
        "frequency_type": frequencyType ?? (item.frequency ?? "daily"),
        "start_date": startDateYmd ?? item.startDate,
        "end_date": endDateYmd ?? item.endDate,
      };
      _addCustomerIdToPayload(payload);

      debugPrint("RESUME URL => $uri");
      debugPrint("RESUME PAYLOAD => ${jsonEncode(payload)}");

      final resp = await _client.post(
        uri,
        headers: {
          'Accept': 'application/json',
          'Content-Type': 'application/json',
          if (token != null) 'Authorization': 'Bearer $token',
        },
        body: jsonEncode(payload), // ✅ IMPORTANT (not empty)
      );

      if (!mounted) return;

      if (resp.statusCode == 200 || resp.statusCode == 201) {
        _showSnack('Subscription resumed');
        await _loadGroupedSubscriptions(tabIndex: reloadTab);
      } else {
        _showSnack('Failed to resume: ${resp.statusCode} ${resp.body}');
      }
    } catch (e) {
      if (!mounted) return;
      _showSnack('Network error: $e');
    }
  }

  Future<void> _restartSubscription(
    SubscriptionGroupItem item, {
    required int reloadTab,

    double? qty,
    String? unit,
    String? frequencyType,
    String? startDateYmd,
    String? endDateYmd,
  }) async {
    try {
      final uri = Uri.parse(
        '$kApiBase/my-subscriptions/items/${item.actionId}/restart',
      );

      final prefs = await SharedPreferences.getInstance();
      final token = prefs.getString('auth_token');

      final payload = {
        "qty": qty ?? item.qty,
        "unit": unit ?? item.unit,
        "frequency_type": frequencyType ?? (item.frequency ?? "daily"),
        "start_date": startDateYmd ?? item.startDate,
        "end_date": endDateYmd ?? item.endDate,
      };
      _addCustomerIdToPayload(payload);

      debugPrint("RESTART URL => $uri");
      debugPrint("RESTART PAYLOAD => ${jsonEncode(payload)}");

      final resp = await _client.post(
        uri,
        headers: {
          'Accept': 'application/json',
          'Content-Type': 'application/json',
          if (token != null) 'Authorization': 'Bearer $token',
        },
        body: jsonEncode(payload),
      );

      if (!mounted) return;

      if (resp.statusCode == 200 || resp.statusCode == 201) {
        _showSnack('Subscription restarted');
        await _loadGroupedSubscriptions(tabIndex: reloadTab);
      } else {
        _showSnack('Failed to restart: ${resp.statusCode} ${resp.body}');
      }
    } catch (e) {
      if (!mounted) return;
      _showSnack('Network error: $e');
    }
  }

  Future<void> _openResumeModal(
    BuildContext context,
    SubscriptionGroupItem item,
  ) async {
    await showDialog(
      context: context,
      barrierDismissible: true,
      builder: (ctx) {
        return Dialog(
          backgroundColor: Colors.transparent,
          insetPadding: const EdgeInsets.symmetric(
            horizontal: 22,
            vertical: 24,
          ),
          child: Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: const Color(0xFFFFF3EA),
              borderRadius: BorderRadius.circular(18),
              boxShadow: const [
                BoxShadow(
                  blurRadius: 18,
                  offset: Offset(0, 10),
                  color: Color(0x33000000),
                ),
              ],
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Resume Subscription',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 10),

                Row(
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(10),
                      child: Container(
                        width: 44,
                        height: 44,
                        color: Colors.orange.shade100,
                        child: (item.image != null && item.image!.isNotEmpty)
                            ? Image.network(
                                item.image!,
                                fit: BoxFit.cover,
                                errorBuilder: (_, __, ___) => const Icon(
                                  Icons.shopping_bag_outlined,
                                  size: 22,
                                ),
                              )
                            : const Icon(Icons.shopping_bag_outlined, size: 22),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        item.productName,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),

                const SizedBox(height: 16),

                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () => Navigator.pop(ctx),
                        style: OutlinedButton.styleFrom(
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                          side: BorderSide(color: Colors.orange.shade200),
                          padding: const EdgeInsets.symmetric(vertical: 12),
                        ),
                        child: const Text('Close'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: ElevatedButton(
                        onPressed: () async {
                          Navigator.pop(ctx);
                          await _resumeSubscription(item, reloadTab: 1);
                        },
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.orange.shade300,
                          foregroundColor: Colors.black,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          elevation: 0,
                        ),
                        child: const Text(
                          'Resume',
                          style: TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _openRestartModal(
    BuildContext context,
    SubscriptionGroupItem item,
  ) async {
    await showDialog(
      context: context,
      barrierDismissible: true,
      builder: (ctx) {
        return Dialog(
          backgroundColor: Colors.transparent,
          insetPadding: const EdgeInsets.symmetric(
            horizontal: 22,
            vertical: 24,
          ),
          child: Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: const Color(0xFFFFF3EA),
              borderRadius: BorderRadius.circular(18),
              boxShadow: const [
                BoxShadow(
                  blurRadius: 18,
                  offset: Offset(0, 10),
                  color: Color(0x33000000),
                ),
              ],
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Restart Subscription',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 10),

                Row(
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(10),
                      child: Container(
                        width: 44,
                        height: 44,
                        color: Colors.orange.shade100,
                        child: (item.image != null && item.image!.isNotEmpty)
                            ? Image.network(
                                item.image!,
                                fit: BoxFit.cover,
                                errorBuilder: (_, __, ___) =>
                                    const Icon(Icons.restart_alt, size: 22),
                              )
                            : const Icon(Icons.restart_alt, size: 22),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        item.productName,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),

                const SizedBox(height: 16),

                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () => Navigator.pop(ctx),
                        style: OutlinedButton.styleFrom(
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                          side: BorderSide(color: Colors.orange.shade200),
                          padding: const EdgeInsets.symmetric(vertical: 12),
                        ),
                        child: const Text('Close'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: ElevatedButton(
                        onPressed: () async {
                          Navigator.pop(ctx);
                          await _restartSubscription(item, reloadTab: 2);
                        },
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.orange.shade300,
                          foregroundColor: Colors.black,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          elevation: 0,
                        ),
                        child: const Text(
                          'Restart',
                          style: TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _deleteSubscription(SubscriptionGroupItem item) async {
    try {
      // 🔁 change path if your API is different
      final uri = Uri.parse('$kApiBase/my-subscriptions/${item.id}');

      final prefs = await SharedPreferences.getInstance();
      final token = prefs.getString('auth_token');

      final resp = await http.delete(
        uri,
        headers: {
          'Accept': 'application/json',
          'Content-Type': 'application/json',
          if (token != null) 'Authorization': 'Bearer $token',
        },
      );

      if (!mounted) return;

      if (resp.statusCode == 200 || resp.statusCode == 204) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Subscription deleted')));
        await _loadGroupedSubscriptions();
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to delete: ${resp.statusCode}')),
        );
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Network error: $e')));
    }
  }

  void _confirmDeleteSubscription(SubscriptionGroupItem item) {
    showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete subscription'),
        content: Text('Delete ${item.productName} from your subscriptions?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Delete', style: TextStyle(color: Colors.red)),
          ),
        ],
      ),
    ).then((confirmed) {
      if (confirmed == true) {
        _deleteSubscription(item);
      }
    });
  }

  // ✅ ADD THIS
  String _formatYmd(DateTime d) {
    final y = d.year.toString().padLeft(4, '0');
    final m = d.month.toString().padLeft(2, '0');
    final day = d.day.toString().padLeft(2, '0');
    return '$y-$m-$day';
  }

  Future<void> _submitPause(
    ProductRow row,
    DateTime startDate,
    DateTime endDate,
  ) async {
    print('🔥🔥🔥 _submitPause CALLED 🔥🔥🔥');
    // safety – we need original row id
    if (row.draftOrderItemId == null) {
      debugPrint('Cannot pause: draftOrderItemId is null');
      return;
    }

    final uri = Uri.parse('$kApiBase/my-subscriptions/change');
    final token = await _loadAuthToken();

    final body = jsonEncode({
      "items": [
        {
          "original_item_id": row.draftOrderItemId, // 👈 existing active row id
          "product_id": row.productId,
          "variant_id": row.variantId,
          "qty": 0, // pause -> 0 qty
          "unit": row.unit,
          "frequency_type": null, // deactivated
          "start_date": _formatYmd(startDate),
          "end_date": _formatYmd(endDate),
          "price": row.price,
          "mrp": row.mrp,
          "cost_price": row.costPrice,
          "discount_percent": row.discountPercent,
          "discount_amount": row.discountAmount,
          "action": "pause",
        },
      ],
    });

    // 👇 ADD THIS LINE HERE
    print('FINAL URL => $uri');

    final res = await _client.post(
      uri,
      headers: {
        "Accept": "application/json",
        "Content-Type": "application/json",
        if (token != null) "Authorization": "Bearer $token",
      },
      body: body,
    );

    if (res.statusCode != 200) {
      debugPrint('Pause failed: ${res.statusCode} ${res.body}');
      throw Exception('Failed to submit pause');
    }

    debugPrint('Pause submitted OK: ${res.body}');
  }

  Future<void> _submitCancel(ProductRow row, DateTime startDate) async {
    if (row.draftOrderItemId == null) {
      debugPrint('Cannot cancel: draftOrderItemId is null');
      return;
    }

    final uri = Uri.parse('$kApiBase/my-subscriptions/change');
    final token = await _loadAuthToken();

    final body = jsonEncode({
      "items": [
        {
          "original_item_id": row.draftOrderItemId,
          "product_id": row.productId,
          "variant_id": row.variantId,
          "qty": 0,
          "unit": row.unit,
          "frequency_type": null,
          "start_date": _formatYmd(startDate),
          "end_date": null, // ✅ cancel = null
          "price": row.price,
          "mrp": row.mrp,
          "cost_price": row.costPrice,
          "discount_percent": row.discountPercent,
          "discount_amount": row.discountAmount,
          "action": "cancel",
        },
      ],
    });

    // 👇 ADD THIS LINE HERE
    print('FINAL URL => $uri');

    final res = await _client.post(
      uri,
      headers: {
        "Accept": "application/json",
        "Content-Type": "application/json",
        if (token != null) "Authorization": "Bearer $token",
      },
      body: body,
    );

    if (res.statusCode != 200) {
      debugPrint('Cancel failed: ${res.statusCode} ${res.body}');
      throw Exception('Failed to submit cancel');
    }

    debugPrint('Cancel submitted OK: ${res.body}');
  }

  Widget _buildSubsDrawer() {
    return Drawer(
      child: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 16, 16, 8),
              child: Text(
                'Subs Menu',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
              ),
            ),
            const Divider(height: 1),

            ListTile(
              leading: const Icon(Icons.receipt_long_outlined),
              title: const Text('Invoices'),
              onTap: () {
                Navigator.pop(context);
                Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const SubInvoicesScreen()),
                );
              },
            ),

            ListTile(
              leading: const Icon(Icons.local_shipping_outlined),
              title: const Text('Deliveries'),
              onTap: () {
                Navigator.pop(context);
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => const SubDeliveriesScreen(),
                  ),
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final active = _filteredSubscriptions(SubscriptionStatus.active);
    final paused = _filteredSubscriptions(SubscriptionStatus.paused);
    final ended = _filteredSubscriptions(SubscriptionStatus.ended);
    // ✅ consider grouped data also
    // final hasAny =M
    //     active.isNotEmpty ||
    //     paused.isNotEmpty ||
    //     ended.isNotEmpty ||
    //     _groups.isNotEmpty;
    final hasAny =
        _groupsActive.isNotEmpty ||
        _groupsPaused.isNotEmpty ||
        _groupsCancel.isNotEmpty ||
        _isGroupsLoading ||
        _groupsError != null;

    return Scaffold(
      floatingActionButton: _subsMainTab == 0 && hasAny
          ? FloatingActionButton.extended(
              onPressed: _openAddSubscriptionModal,
              icon: const Icon(Icons.add),
              label: const Text('Add'),
            )
          : null,
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : Column(
              children: [
                Container(
                  color: Theme.of(context).scaffoldBackgroundColor,
                  child: _SubsMainTabs(
                    selectedIndex: _subsMainTab,
                    currentStatusIndex: _currentTabIndex,
                    onChanged: (index) {
                      setState(() {
                        _subsMainTab = index;
                      });
                    },
                    onStatusChanged: (index) {
                      setState(() {
                        _currentTabIndex = index;
                      });
                      _loadGroupedSubscriptions(tabIndex: index);
                    },
                  ),
                ),

                // if (_subsMainTab == 0)
                //   Align(
                //     alignment: Alignment.centerRight,
                //     child: Padding(
                //       padding: const EdgeInsets.only(
                //         right: 28,
                //         top: 2,
                //         bottom: 4,
                //       ),
                //       child: PopupMenuButton<int>(
                //         icon: const Icon(Icons.filter_list),
                //         initialValue: _currentTabIndex,
                //         onSelected: (index) {
                //           setState(() {
                //             _currentTabIndex = index;
                //           });
                //           _loadGroupedSubscriptions(tabIndex: index);
                //         },
                //         itemBuilder: (context) => const [
                //           PopupMenuItem(value: 0, child: Text('Active')),
                //           PopupMenuItem(value: 1, child: Text('Paused')),
                //           PopupMenuItem(value: 2, child: Text('Cancel')),
                //         ],
                //       ),
                //     ),
                //   ),
                Expanded(
                  child: IndexedStack(
                    index: _subsMainTab,
                    children: [
                      hasAny
                          ? Column(
                              children: [
                                _buildSearchAndFilters(context),
                                _buildTypeSummaryPanel(context),
                                const Divider(height: 1),
                                Expanded(
                                  child: _buildGroupedTabUi(
                                    context,
                                    tabIndex: _currentTabIndex,
                                  ),
                                ),
                              ],
                            )
                          : _buildEmptyFirstTime(context),

                      const SubInvoicesScreen(),

                      const SubDeliveriesScreen(),
                    ],
                  ),
                ),
              ],
            ),
    );
  }

  // ---------------------------------------------------------------------------
  // First-time EMPTY UI
  // ---------------------------------------------------------------------------

  String _formatDateString(String? iso) {
    if (iso == null || iso.isEmpty) return '-';
    final dt = DateTime.tryParse(iso);
    if (dt == null) return iso; // fallback raw
    return '${dt.day.toString().padLeft(2, '0')}/'
        '${dt.month.toString().padLeft(2, '0')}/'
        '${dt.year}';
  }

  String _formatFrequencyLabel(String? raw) {
    if (raw == null || raw.isEmpty) return '-';
    switch (raw) {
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
      case 'custom':
        return 'Custom';
      case 'on_demand':
        return 'On demand';
      default:
        return raw;
    }
  }

  void _openHistorySheet(SubscriptionGroupItem item) {
    showModalBottomSheet(
      context: context,
      builder: (_) => Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'History - ${item.productName}',
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 10),
            const Text('TODO: show history list here'),
            const SizedBox(height: 10),
          ],
        ),
      ),
    );
  }

  Widget _buildGroupedTabUi(BuildContext context, {required int tabIndex}) {
    final groups = tabIndex == 0
        ? _groupsActive
        : tabIndex == 1
        ? _groupsPaused
        : _groupsCancel;
    if (_isGroupsLoading) {
      return const Center(child: CircularProgressIndicator());
    }

    if (_groupsError != null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(_groupsError!),
            const SizedBox(height: 8),
            ElevatedButton(
              onPressed: () => _loadGroupedSubscriptions(tabIndex: tabIndex),
              child: const Text('Retry'),
            ),
          ],
        ),
      );
    }

    if (groups.isEmpty) {
      return Center(
        child: Text(
          tabIndex == 0
              ? 'No active subscriptions'
              : tabIndex == 1
              ? 'No paused subscriptions'
              : 'No cancelled subscriptions',
        ),
      );
    }

    return RefreshIndicator(
      onRefresh: () => _loadGroupedSubscriptions(tabIndex: tabIndex),
      child: ListView.builder(
        padding: const EdgeInsets.all(12),
        itemCount: groups.length,
        itemBuilder: (context, index) {
          final g = groups[index];

          return Card(
            margin: const EdgeInsets.only(bottom: 12),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
            ),
            child: Theme(
              data: Theme.of(
                context,
              ).copyWith(dividerColor: Colors.transparent),
              child: ExpansionTile(
                tilePadding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 8,
                ),
                childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                title: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      g.typeName,
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 16,
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(width: 0.5),
                      ),
                      child: Text(
                        '${g.productCount} product(s)',
                        style: const TextStyle(fontSize: 11),
                      ),
                    ),
                  ],
                ),
                subtitle: Padding(
                  padding: const EdgeInsets.only(top: 4.0),
                  child: Text(
                    'Total Qty: ${g.totalQty}',
                    style: const TextStyle(fontSize: 12),
                  ),
                ),
                children: [
                  // 🔥 SAME PRODUCT ROW UI FOR ALL TABS
                  ...g.items
                      .map(
                        (item) => _buildCompactProductRow(
                          context,
                          item,
                          tabIndex: tabIndex,
                        ),
                      )
                      .toList(),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  bool _isRunningToday(DateTime? startDate, DateTime? endDate) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);

    if (startDate != null) {
      final sd = DateTime(startDate.year, startDate.month, startDate.day);
      if (sd.isAfter(today)) return false; // starts in future
    }

    if (endDate != null) {
      final ed = DateTime(endDate.year, endDate.month, endDate.day);
      if (ed.isBefore(today)) return false; // already ended
    }

    return true; // running
  }

  Widget _buildCompactProductRow(
    BuildContext context,
    SubscriptionGroupItem item, {
    required int tabIndex,
  }) {
    // line 1: product name
    final title = item.productName;

    // line 2: "500 ml, daily, start from 12/16/2025"
    final qtyUnit = '${item.qty} ${item.unit}'.trim();
    final freq = _formatFrequencyLabel(item.frequency);
    final startUi = DateUtil.formatForUser(
      context,
      DateUtil.parseApi(item.startDate),
    );
    final endUi = DateUtil.formatForUser(
      context,
      DateUtil.parseApi(item.endDate),
    );

    final now = DateTime.now();
    final todayOnly = DateTime(now.year, now.month, now.day);

    DateTime? startDt = (item.startDate != null && item.startDate!.isNotEmpty)
        ? DateTime.tryParse(item.startDate!)
        : null;

    DateTime? endDt = (item.endDate != null && item.endDate!.isNotEmpty)
        ? DateTime.tryParse(item.endDate!)
        : null;

    // make them date-only to avoid time issues
    final startOnly = (startDt == null)
        ? null
        : DateTime(startDt.year, startDt.month, startDt.day);

    final endOnly = (endDt == null)
        ? null
        : DateTime(endDt.year, endDt.month, endDt.day);

    // ✅ Running rule: today between start & end (inclusive)
    final bool isRunning =
        (startOnly == null || !todayOnly.isBefore(startOnly)) &&
        (endOnly == null || !todayOnly.isAfter(endOnly));

    final bool canPause = (tabIndex == 0) && isRunning;

    String statusText;

    if (isRunning) {
      statusText = (tabIndex == 0)
          ? 'Active now'
          : (tabIndex == 1)
          ? 'Paused now'
          : 'Cancelled now';
    } else {
      final fromLabel = (tabIndex == 0)
          ? 'Active from'
          : (tabIndex == 1)
          ? 'Pause from'
          : 'Cancel from';

      statusText = '$fromLabel $startUi';
    }

    String line2 = '$qtyUnit, $freq, $statusText';

    return Container(
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        color: Colors.orange.shade50,
        border: Border.all(color: Colors.orange.shade100),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // ✅ product image (if you have URL in item)
          // If you don't have image url in API, keep placeholder icon.
          ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: Container(
              width: 44,
              height: 44,
              color: Colors.orange.shade100,
              child: (item.image != null && item.image!.isNotEmpty)
                  ? Image.network(
                      item.image!,
                      fit: BoxFit.cover,
                      errorBuilder: (_, __, ___) =>
                          const Icon(Icons.local_drink, size: 22),
                    )
                  : const Icon(Icons.local_drink, size: 22),
            ),
          ),
          const SizedBox(width: 10),

          // ✅ text area
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 16, // ✅ was 14
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  line2,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 14.5, // ✅ was 12
                    height: 1.35, // ✅ better readability
                    color: Colors.grey.shade700,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(width: 8),

          // ✅ Actions (More)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: isRunning
                  ? Colors.green.withOpacity(0.15)
                  : Colors.orange.withOpacity(0.15),
              borderRadius: BorderRadius.circular(20),
            ),
            child: Text(
              isRunning ? 'RUNNING' : 'STARTS',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: isRunning ? Colors.green : Colors.orange,
              ),
            ),
          ),
          const SizedBox(width: 8),

          PopupMenuButton<String>(
            key: ValueKey('btn_more_${item.id}'),
            onSelected: (value) async {
              if (value == 'pause' && !canPause) {
                _showSnack('Subscription is not running yet.');
                return;
              }

              // ✅ Edit (Active tab only)
              if (value == 'edit') {
                _openEditSubscriptionModal(
                  context,
                  itemId: item.id.toString(),
                  productName: item.productName,
                  productId: item.productId.toString(),
                  variantId: item.variantId.toString(),
                  price: item.price ?? 0,
                  mrp: item.mrp ?? 0,
                  costPrice: item.costPrice ?? 0,
                  discountPercent: item.discountPercent ?? 0,
                  discountAmount: item.discountAmount ?? 0,
                  qty: item.qty,
                  unit: item.unit,
                  frequency: item.frequency ?? 'daily',
                  startDateIso: item.startDate,
                  endDateIso: item.endDate,
                );
                return;
              }

              // ✅ Active tab actions
              if (tabIndex == 0 && value == 'pause') {
                _openEditSubscriptionModal(
                  context,
                  itemId: item.id.toString(),
                  productName: item.productName,
                  productId: item.productId.toString(),
                  variantId: item.variantId.toString(),
                  price: item.price ?? 0,
                  mrp: item.mrp ?? 0,
                  costPrice: item.costPrice ?? 0,
                  discountPercent: item.discountPercent ?? 0,
                  discountAmount: item.discountAmount ?? 0,
                  qty: item.qty,
                  unit: item.unit,
                  frequency: item.frequency ?? 'daily',
                  startDateIso: item.startDate,
                  endDateIso: item.endDate,
                  isPause: true,
                );
                return;
              }

              if (tabIndex == 0 && value == 'cancel') {
                _openEditSubscriptionModal(
                  context,
                  itemId: item.id.toString(),
                  productName: item.productName,
                  productId: item.productId.toString(),
                  variantId: item.variantId.toString(),
                  price: item.price ?? 0,
                  mrp: item.mrp ?? 0,
                  costPrice: item.costPrice ?? 0,
                  discountPercent: item.discountPercent ?? 0,
                  discountAmount: item.discountAmount ?? 0,
                  qty: item.qty,
                  unit: item.unit,
                  frequency: item.frequency ?? 'daily',
                  startDateIso: item.startDate,
                  endDateIso: item.endDate,
                  isCancel: true,
                );
                return;
              }

              // ✅ Paused tab actions
              if (tabIndex == 1 && value == 'resume') {
                _openEditSubscriptionModal(
                  context,
                  itemId: item.actionId
                      .toString(), // ✅ IMPORTANT (paused row id)
                  productName: item.productName,
                  productId: item.productId.toString(),
                  variantId: item.variantId.toString(),
                  price: item.price ?? 0,
                  mrp: item.mrp ?? 0,
                  costPrice: item.costPrice ?? 0,
                  discountPercent: item.discountPercent ?? 0,
                  discountAmount: item.discountAmount ?? 0,
                  qty: item.qty,
                  unit: item.unit,
                  frequency: item.frequency ?? 'daily',
                  startDateIso: item.startDate,
                  endDateIso: item.endDate,
                  isResume: true,
                  actionItem: item,
                  actionReloadTab: 1,
                );
                return;
              }

              if (tabIndex == 1 && value == 'cancel') {
                _openEditSubscriptionModal(
                  context,
                  itemId: item.id.toString(),
                  productName: item.productName,
                  productId: item.productId.toString(),
                  variantId: item.variantId.toString(),
                  price: item.price ?? 0,
                  mrp: item.mrp ?? 0,
                  costPrice: item.costPrice ?? 0,
                  discountPercent: item.discountPercent ?? 0,
                  discountAmount: item.discountAmount ?? 0,
                  qty: item.qty,
                  unit: item.unit,
                  frequency: item.frequency ?? 'daily',
                  startDateIso: item.startDate,
                  endDateIso: item.endDate,
                  isCancel: true,
                );
                return;
              }

              // ✅ Cancel tab actions
              if (tabIndex == 2 && value == 'restart') {
                _openEditSubscriptionModal(
                  context,
                  itemId: item.actionId
                      .toString(), // ✅ IMPORTANT (paused row id)
                  productName: item.productName,
                  productId: item.productId.toString(),
                  variantId: item.variantId.toString(),
                  price: item.price ?? 0,
                  mrp: item.mrp ?? 0,
                  costPrice: item.costPrice ?? 0,
                  discountPercent: item.discountPercent ?? 0,
                  discountAmount: item.discountAmount ?? 0,
                  qty: item.qty,
                  unit: item.unit,
                  frequency: item.frequency ?? 'daily',
                  startDateIso: item.startDate,
                  endDateIso: item.endDate,
                  isRestart: true,
                  actionItem: item,
                  actionReloadTab: 2,
                );
                return;
              }

              // ✅ History in all tabs
              if (value == 'history') {
                _openHistorySheet(item);
                return;
              }
              // ✅ Raise Dispute (Active tab only)
              if (tabIndex == 0 && value == 'dispute') {
                final token = await _loadAuthToken();

                if (token == null || token.trim().isEmpty) {
                  _showSnack('Login token not found. Please login again.');
                  return;
                }

                showRaiseDisputeSheet(
                  context,
                  orderItem: item,
                  authToken: token, // ✅ correct
                );

                return;
              }
            },
            itemBuilder: (ctx) {
              // ✅ ACTIVE TAB
              if (tabIndex == 0) {
                return [
                  const PopupMenuItem(
                    key: Key('menu_edit'),
                    value: 'edit',
                    child: Text('Edit'),
                  ),

                  PopupMenuItem<String>(
                    value: 'pause',
                    enabled: canPause,
                    child: Row(
                      children: [
                        Text(
                          'Pause',
                          style: TextStyle(
                            color: canPause ? null : Colors.grey,
                          ),
                        ),
                        if (!canPause) ...[
                          const SizedBox(width: 8),
                          const Text(
                            '(starts later)',
                            style: TextStyle(fontSize: 12, color: Colors.grey),
                          ),
                        ],
                      ],
                    ),
                  ),

                  const PopupMenuItem(
                    key: Key('menu_cancel'),
                    value: 'cancel',
                    child: Text('Cancel'),
                  ),

                  PopupMenuItem(value: 'dispute', child: Text('Raise Dispute')),

                  const PopupMenuDivider(),
                  const PopupMenuItem(
                    key: Key('menu_history'),
                    value: 'history',
                    child: Text('Show history'),
                  ),
                ];
              }

              // ✅ PAUSED TAB
              if (tabIndex == 1) {
                return const [
                  PopupMenuItem(
                    key: Key('menu_resume'),
                    value: 'resume',
                    child: Text('Resume'),
                  ),
                  PopupMenuItem(
                    key: Key('menu_cancel'),
                    value: 'cancel',
                    child: Text('Cancel'),
                  ),
                  PopupMenuDivider(),
                  PopupMenuItem(
                    key: Key('menu_history'),
                    value: 'history',
                    child: Text('Show history'),
                  ),
                ];
              }

              // ✅ CANCEL TAB
              return const [
                PopupMenuItem(
                  key: Key('menu_restart'),
                  value: 'restart',
                  child: Text('Restart'),
                ),
                PopupMenuDivider(),
                PopupMenuItem(
                  key: Key('menu_history'),
                  value: 'history',
                  child: Text('Show history'),
                ),
              ];
            },

            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(
                  color: Theme.of(context).colorScheme.primary.withOpacity(0.5),
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text(
                    'More',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(width: 4),
                  Icon(
                    Icons.keyboard_arrow_down,
                    size: 16,
                    color: Theme.of(context).colorScheme.primary,
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyFirstTime(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24.0),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.subscriptions_outlined,
              size: 64,
              color: Colors.grey,
            ),
            const SizedBox(height: 16),
            const Text(
              'No subscriptions yet',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 8),
            const Text(
              'Tap the button below to add your first subscription.',
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 24),
            SizedBox(
              width: 220,
              child: ElevatedButton.icon(
                onPressed: _openAddSubscriptionModal,
                icon: const Icon(Icons.add),
                label: const Text('Add subscriptions'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Search + frequency chip row
  // ---------------------------------------------------------------------------

  Widget _buildSearchAndFilters(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _searchController,
                  decoration: InputDecoration(
                    hintText: 'Search by product / nagar / vendor...',
                    prefixIcon: const Icon(Icons.search),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                    isDense: true,
                  ),
                ),
              ),

              const SizedBox(width: 10),

              PopupMenuButton<int>(
                icon: const Icon(Icons.filter_list),
                initialValue: _currentTabIndex,
                onSelected: (index) {
                  setState(() {
                    _currentTabIndex = index;
                  });
                  _loadGroupedSubscriptions(tabIndex: index);
                },
                itemBuilder: (context) => const [
                  PopupMenuItem(value: 0, child: Text('Active')),
                  PopupMenuItem(value: 1, child: Text('Paused')),
                  PopupMenuItem(value: 2, child: Text('Cancel')),
                ],
              ),
            ],
          ),

          const SizedBox(height: 8),

          SizedBox(
            height: 32,
            child: ListView(
              scrollDirection: Axis.horizontal,
              children: [
                _frequencyChip('All', null),
                _frequencyChip('Daily', 'Daily'),
                _frequencyChip('Alternate', 'Alternate'),
                _frequencyChip('Weekly', 'Weekly'),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _frequencyChip(String label, String? value) {
    final selected = _selectedFrequency == value;
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: ChoiceChip(
        label: Text(label),
        selected: selected,
        onSelected: (_) {
          setState(() {
            _selectedFrequency = value;
          });
        },
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // TYPE + SUBTYPE SUMMARY
  // ---------------------------------------------------------------------------

  Widget _buildTypeSummaryPanel(BuildContext context) {
    final typeStats = _buildTypeStats();

    if (typeStats.isEmpty) {
      return const SizedBox.shrink();
    }

    return Container(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
      color: Theme.of(context).colorScheme.surface.withOpacity(0.7),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.category_outlined, size: 18),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Subscription Types & Sub-types',
                  style: Theme.of(context).textTheme.labelLarge,
                ),
              ),
              if (_selectedType != null || _selectedSubType != null)
                TextButton(
                  onPressed: () {
                    setState(() {
                      _selectedType = null;
                      _selectedSubType = null;
                    });
                  },
                  child: const Text('Clear'),
                ),
            ],
          ),
          const SizedBox(height: 4),
          ...typeStats.map((type) {
            final bool isTypeSelected = _selectedType == type.name;
            return Card(
              elevation: 0,
              margin: const EdgeInsets.only(top: 4),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
                side: BorderSide(
                  color: isTypeSelected
                      ? Theme.of(context).colorScheme.primary
                      : Colors.grey.shade300,
                  width: 0.7,
                ),
              ),
              child: ExpansionTile(
                leading: Icon(type.icon),
                title: Row(
                  children: [
                    Expanded(
                      child: Text(
                        type.name,
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                    ),
                    Text(
                      '${type.total} subs',
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        fontSize: 13.5,
                        color: Colors.black54,
                      ),
                    ),
                  ],
                ),
                subtitle: Text(
                  '${type.active} active • ${type.paused} paused',
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    fontSize: 13.5,
                    color: Colors.grey[700],
                  ),
                ),

                onExpansionChanged: (expanded) {
                  if (expanded) {
                    setState(() {
                      _selectedType = type.name;
                      _selectedSubType = null;
                    });
                  }
                },
                childrenPadding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 4,
                ),
                children: [
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: type.subTypes.map((sub) {
                      final bool selectedSub =
                          _selectedSubType == sub.name && isTypeSelected;
                      return ChoiceChip(
                        label: Text('${sub.name} (${sub.total})'),
                        selected: selectedSub,
                        onSelected: (_) {
                          setState(() {
                            _selectedType = type.name;
                            _selectedSubType = selectedSub ? null : sub.name;
                          });
                        },
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 4),
                ],
              ),
            );
          }).toList(),
        ],
      ),
    );
  }

  List<_TypeStats> _buildTypeStats() {
    final Map<String, _TypeStatsBuilder> builders =
        <String, _TypeStatsBuilder>{};

    for (final s in _subscriptions) {
      final key = s.type;
      final subKey = s.subType;

      builders.putIfAbsent(key, () => _TypeStatsBuilder(typeName: key));

      builders[key]!.add(s, subKey);
    }

    return builders.values.map((b) => b.build()).toList();
  }

  // ---------------------------------------------------------------------------
  // LIST PER TAB
  // ---------------------------------------------------------------------------

  Widget _buildList(
    BuildContext context,
    List<Subscription> items,
    SubscriptionStatus status,
  ) {
    if (items.isEmpty) {
      return Center(
        child: Text(
          'No ${status.name} subscriptions',
          style: Theme.of(context).textTheme.bodyMedium,
        ),
      );
    }

    return RefreshIndicator(
      // onRefresh: _loadSubscriptions,
      onRefresh: _loadGroupedSubscriptions, // or () async {} to disable
      child: ListView.builder(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 88),
        itemCount: items.length,
        itemBuilder: (context, index) {
          final s = items[index];
          return _SubscriptionCard(
            subscription: s,
            onPause: status == SubscriptionStatus.active
                ? () => _changeStatusLocally(s, SubscriptionStatus.paused)
                : null,
            onResume: status == SubscriptionStatus.paused
                ? () => _changeStatusLocally(s, SubscriptionStatus.active)
                : null,
            onDelete: () {
              // TODO: API call to cancel/end
            },
            onEdit: () {
              // TODO: open edit bottom sheet
            },
          );
        },
      ),
    );
  }

  void _changeStatusLocally(Subscription s, SubscriptionStatus newStatus) {
    setState(() {
      final idx = _subscriptions.indexWhere((e) => e.id == s.id);
      if (idx != -1) {
        _subscriptions[idx] = _subscriptions[idx].copyWith(status: newStatus);
      }
    });
    // TODO: also hit backend (pause/resume via sub_change_requests)
  }

  List<Subscription> _filteredSubscriptions(SubscriptionStatus status) {
    return _subscriptions.where((s) {
      if (s.status != status) return false;

      if (_selectedFrequency != null && s.frequency != _selectedFrequency) {
        return false;
      }

      if (_selectedType != null && s.type != _selectedType) return false;
      if (_selectedSubType != null && s.subType != _selectedSubType) {
        return false;
      }

      if (_searchQuery.isEmpty) return true;

      final haystack = [
        s.productName,
        s.vendorName,
        s.cluster,
        s.nagar,
        s.type,
        s.subType,
      ].join(' ').toLowerCase();

      return haystack.contains(_searchQuery);
    }).toList();
  }
}

class _SubsMainTabs extends StatelessWidget {
  const _SubsMainTabs({
    required this.selectedIndex,
    required this.currentStatusIndex,
    required this.onChanged,
    required this.onStatusChanged,
  });

  final int selectedIndex;
  final int currentStatusIndex;
  final ValueChanged<int> onChanged;
  final ValueChanged<int> onStatusChanged;

  @override
  Widget build(BuildContext context) {
    const tabs = ['Subscriptions', 'Invoices', 'Deliveries'];
    const selectedColor = Color.fromARGB(255, 7, 124, 187);

    return Container(
      height: 58,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Row(
        children: List.generate(tabs.length, (index) {
          final selected = selectedIndex == index;

          return Expanded(
            child: InkWell(
              onTap: () => onChanged(index),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    tabs[index],
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: selected ? selectedColor : Colors.black87,
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                      fontSize: 14,
                    ),
                  ),

                  const SizedBox(height: 7),

                  AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    height: 3,
                    width: selected ? 36 : 0,
                    decoration: BoxDecoration(
                      color: selected ? selectedColor : Colors.transparent,
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                ],
              ),
            ),
          );
        }),
      ),
    );
  }
}
// ---------------------------------------------------------------------------
// Models
// ---------------------------------------------------------------------------

enum SubscriptionStatus { active, paused, ended }

class Subscription {
  final String id;
  final String type;
  final String subType;
  final String productName;
  final String vendorName;
  final String frequency;
  final String quantity;
  final DateTime nextDelivery;
  final String cluster;
  final String nagar;
  final bool prepaid;
  final SubscriptionStatus status;

  Subscription({
    required this.id,
    required this.type,
    required this.subType,
    required this.productName,
    required this.vendorName,
    required this.frequency,
    required this.quantity,
    required this.nextDelivery,
    required this.cluster,
    required this.nagar,
    required this.prepaid,
    required this.status,
  });

  Subscription copyWith({
    String? id,
    String? type,
    String? subType,
    String? productName,
    String? vendorName,
    String? frequency,
    String? quantity,
    DateTime? nextDelivery,
    String? cluster,
    String? nagar,
    bool? prepaid,
    SubscriptionStatus? status,
  }) {
    return Subscription(
      id: id ?? this.id,
      type: type ?? this.type,
      subType: subType ?? this.subType,
      productName: productName ?? this.productName,
      vendorName: vendorName ?? this.vendorName,
      frequency: frequency ?? this.frequency,
      quantity: quantity ?? this.quantity,
      nextDelivery: nextDelivery ?? this.nextDelivery,
      cluster: cluster ?? this.cluster,
      nagar: nagar ?? this.nagar,
      prepaid: prepaid ?? this.prepaid,
      status: status ?? this.status,
    );
  }
}

// ---------------------------------------------------------------------------
// Type stats helpers
// ---------------------------------------------------------------------------

class _SubTypeStats {
  final String name;
  final int active;
  final int paused;
  final int ended;

  const _SubTypeStats({
    required this.name,
    required this.active,
    required this.paused,
    required this.ended,
  });

  int get total => active + paused + ended;
}

class _TypeStats {
  final String name;
  final IconData icon;
  final List<_SubTypeStats> subTypes;
  final int active;
  final int paused;
  final int ended;

  const _TypeStats({
    required this.name,
    required this.icon,
    required this.subTypes,
    required this.active,
    required this.paused,
    required this.ended,
  });

  int get total => active + paused + ended;
}

class _TypeStatsBuilder {
  final String typeName;
  final Map<String, _StatusCounter> subCounters = <String, _StatusCounter>{};
  int active = 0;
  int paused = 0;
  int ended = 0;

  _TypeStatsBuilder({required this.typeName});

  void add(Subscription s, String subTypeName) {
    switch (s.status) {
      case SubscriptionStatus.active:
        active++;
        break;
      case SubscriptionStatus.paused:
        paused++;
        break;
      case SubscriptionStatus.ended:
        ended++;
        break;
    }

    subCounters.putIfAbsent(subTypeName, () => _StatusCounter());
    subCounters[subTypeName]!.addStatus(s.status);
  }

  _TypeStats build() {
    final List<_SubTypeStats> subTypes = subCounters.entries.map((e) {
      final c = e.value;
      return _SubTypeStats(
        name: e.key,
        active: c.active,
        paused: c.paused,
        ended: c.ended,
      );
    }).toList()..sort((a, b) => a.name.compareTo(b.name));

    return _TypeStats(
      name: typeName,
      icon: _iconForType(typeName),
      subTypes: subTypes,
      active: active,
      paused: paused,
      ended: ended,
    );
  }

  IconData _iconForType(String type) {
    switch (type.toLowerCase()) {
      case 'milk':
        return Icons.local_drink_outlined;
      case 'vegetables':
        return Icons.grass_outlined;
      case 'groceries':
        return Icons.shopping_basket_outlined;
      default:
        return Icons.category_outlined;
    }
  }
}

class _StatusCounter {
  int active = 0;
  int paused = 0;
  int ended = 0;

  void addStatus(SubscriptionStatus status) {
    switch (status) {
      case SubscriptionStatus.active:
        active++;
        break;
      case SubscriptionStatus.paused:
        paused++;
        break;
      case SubscriptionStatus.ended:
        ended++;
        break;
    }
  }
}

// ---------------------------------------------------------------------------
// Subscription card UI
// ---------------------------------------------------------------------------

class _SubscriptionCard extends StatelessWidget {
  final Subscription subscription;
  final VoidCallback? onPause;
  final VoidCallback? onResume;
  final VoidCallback? onDelete;
  final VoidCallback? onEdit;

  const _SubscriptionCard({
    Key? key,
    required this.subscription,
    this.onPause,
    this.onResume,
    this.onDelete,
    this.onEdit,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final s = subscription;

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // top row: icon + name + status tag
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                CircleAvatar(
                  radius: 16,
                  child: Icon(
                    s.type.toLowerCase() == 'milk'
                        ? Icons.local_drink
                        : s.type.toLowerCase() == 'vegetables'
                        ? Icons.local_florist
                        : Icons.category,
                    size: 18,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        s.productName,
                        style: Theme.of(context).textTheme.titleMedium
                            ?.copyWith(fontWeight: FontWeight.w600),
                      ),
                      const SizedBox(height: 4),

                      Text(
                        s.vendorName,
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          fontSize: 13.5,
                          color: Colors.grey[700],
                        ),
                      ),
                      const SizedBox(height: 6),

                      Text(
                        'Plan: ${s.frequency} ${s.quantity}',
                        style: const TextStyle(
                          fontSize: 15.5, // 👈 FORCE SIZE
                          height: 1.45,
                          fontWeight: FontWeight.w500,
                          color: Colors.black87,
                        ),
                      ),

                      Text(
                        'Next Delivery: ${_formatNextDelivery(context, s.nextDelivery)}',
                        style: const TextStyle(
                          fontSize: 15, // 👈 FORCE SIZE
                          height: 1.45,
                          color: Colors.black54,
                        ),
                      ),
                    ],
                  ),
                ),

                const SizedBox(width: 8),
                _StatusPill(status: s.status),
              ],
            ),
            const SizedBox(height: 8),
            const Divider(),
            Row(
              children: [
                if (onPause != null)
                  TextButton.icon(
                    onPressed: onPause,
                    icon: const Icon(Icons.pause_circle_outline, size: 18),
                    label: const Text('Pause'),
                  ),
                if (onResume != null)
                  TextButton.icon(
                    onPressed: onResume,
                    icon: const Icon(Icons.play_circle_outline, size: 18),
                    label: const Text('Resume'),
                  ),
                const Spacer(),
                if (onEdit != null)
                  TextButton.icon(
                    onPressed: onEdit,
                    icon: const Icon(Icons.edit_outlined, size: 18),
                    label: const Text('Edit'),
                  ),
                if (onDelete != null)
                  IconButton(
                    onPressed: onDelete,
                    icon: const Icon(Icons.delete_outline),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  String _formatNextDelivery(BuildContext context, DateTime dt) {
    final now = DateTime.now();
    final isToday =
        dt.year == now.year && dt.month == now.month && dt.day == now.day;
    final isTomorrow =
        dt.year == now.year && dt.month == now.month && dt.day == now.day + 1;

    final time =
        '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';

    if (isToday) return 'Today $time';
    if (isTomorrow) return 'Tomorrow $time';
    return '${DateUtil.formatForUser(context, dt)} $time';
  }
}

class _StatusPill extends StatelessWidget {
  final SubscriptionStatus status;

  const _StatusPill({Key? key, required this.status}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    Color bg;
    String text;

    switch (status) {
      case SubscriptionStatus.active:
        bg = Colors.green.shade100;
        text = 'Active';
        break;
      case SubscriptionStatus.paused:
        bg = Colors.orange.shade100;
        text = 'Paused';
        break;
      case SubscriptionStatus.ended:
        bg = Colors.grey.shade300;
        text = 'Ended';
        break;
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Text(
        text,
        style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600),
      ),
    );
  }
}

class _SubscriptionTypeProductsScreen extends StatefulWidget {
  final SubscriptionTypeOption type;
  final Future<List<ProductRow>> Function(String subTypeId)
  fetchProductsForSubType;
  final void Function(SubscriptionTypeOption type, ProductRow row) onProductTap;

  const _SubscriptionTypeProductsScreen({
    required this.type,
    required this.fetchProductsForSubType,
    required this.onProductTap,
  });

  @override
  State<_SubscriptionTypeProductsScreen> createState() =>
      _SubscriptionTypeProductsScreenState();
}

class _SubscriptionTypeProductsScreenState
    extends State<_SubscriptionTypeProductsScreen> {
  String? selectedSubTypeId;
  bool loading = false;
  List<ProductRow> products = [];

  @override
  void initState() {
    super.initState();

    if (widget.type.subTypes.isNotEmpty) {
      selectedSubTypeId = widget.type.subTypes.first.id;
      _loadProducts(selectedSubTypeId!);
    }
  }

  Future<void> _loadProducts(String subTypeId) async {
    setState(() {
      loading = true;
      selectedSubTypeId = subTypeId;
      products = [];
      widget.type.selectedSubTypeId = subTypeId;
    });

    try {
      final rows = await widget.fetchProductsForSubType(subTypeId);
      setState(() {
        products = rows;
        widget.type.products = rows;
        loading = false;
      });
    } catch (_) {
      setState(() {
        products = [];
        widget.type.products = [];
        loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final subTypes = widget.type.subTypes;

    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        title: Text(widget.type.name),
        backgroundColor: Colors.white,
        foregroundColor: Colors.black,
        elevation: 0,
        actions: const [Icon(Icons.search), SizedBox(width: 16)],
      ),
      body: Row(
        children: [
          SizedBox(
            width: 92,
            child: ListView.builder(
              itemCount: subTypes.length,
              itemBuilder: (context, index) {
                final s = subTypes[index];
                final selected = s.id == selectedSubTypeId;

                return InkWell(
                  onTap: () => _loadProducts(s.id),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 14,
                    ),
                    color: selected ? Colors.orange.shade50 : Colors.white,
                    child: Text(
                      s.name,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: selected
                            ? FontWeight.w800
                            : FontWeight.w500,
                        color: selected ? Colors.orange : Colors.black87,
                      ),
                    ),
                  ),
                );
              },
            ),
          ),

          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.all(10),
                  child: Row(
                    children: [
                      _filterChip(Icons.tune, 'Filter'),
                      _filterChip(Icons.sort, 'Sort By'),
                      _filterChip(Icons.local_offer, 'Price Drop'),
                    ],
                  ),
                ),

                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Text(
                    '${products.length} items in ${_selectedSubTypeName()}',
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),

                const SizedBox(height: 8),

                Expanded(
                  child: loading
                      ? const Center(child: CircularProgressIndicator())
                      : products.isEmpty
                      ? const Center(child: Text('No products found'))
                      : GridView.builder(
                          padding: const EdgeInsets.fromLTRB(12, 0, 12, 20),
                          gridDelegate:
                              const SliverGridDelegateWithFixedCrossAxisCount(
                                crossAxisCount: 2,
                                mainAxisSpacing: 14,
                                crossAxisSpacing: 12,
                                childAspectRatio: 0.58,
                              ),
                          itemCount: products.length,
                          itemBuilder: (context, index) {
                            final p = products[index];
                            return _SubProductGridCard(
                              product: p,
                              onAdd: () {
                                widget.onProductTap(widget.type, p);
                              },
                            );
                          },
                        ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  String _selectedSubTypeName() {
    for (final s in widget.type.subTypes) {
      if (s.id == selectedSubTypeId) return s.name;
    }
    return widget.type.name;
  }

  Widget _filterChip(IconData icon, String label) {
    return Container(
      margin: const EdgeInsets.only(right: 8),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      decoration: BoxDecoration(
        border: Border.all(color: Colors.grey.shade300),
        borderRadius: BorderRadius.circular(10),
        color: Colors.white,
      ),
      child: Row(
        children: [
          Icon(icon, size: 18),
          const SizedBox(width: 6),
          Text(label, style: const TextStyle(fontWeight: FontWeight.w600)),
        ],
      ),
    );
  }
}

class _SubProductGridCard extends StatelessWidget {
  final ProductRow product;
  final VoidCallback onAdd;

  const _SubProductGridCard({required this.product, required this.onAdd});

  @override
  Widget build(BuildContext context) {
    final title = product.variantTitle.isEmpty
        ? product.name
        : '${product.name} ${product.variantTitle}';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Stack(
            children: [
              Container(
                width: double.infinity,
                decoration: BoxDecoration(
                  color: Colors.grey.shade100,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(14),
                  child: product.imageUrl.trim().isNotEmpty
                      ? Image.network(
                          product.imageUrl,
                          width: double.infinity,
                          height: double.infinity,
                          fit: BoxFit.contain,
                          errorBuilder: (_, __, ___) {
                            return const Center(
                              child: Icon(
                                Icons.shopping_bag_outlined,
                                size: 56,
                                color: Colors.orange,
                              ),
                            );
                          },
                        )
                      : const Center(
                          child: Icon(
                            Icons.shopping_bag_outlined,
                            size: 56,
                            color: Colors.orange,
                          ),
                        ),
                ),
              ),
              Positioned(
                right: 8,
                bottom: 8,
                child: InkWell(
                  onTap: onAdd,
                  child: Container(
                    height: 42,
                    width: 42,
                    decoration: BoxDecoration(
                      color: Colors.white,
                      border: Border.all(color: Colors.orange, width: 1.5),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Icon(Icons.add, color: Colors.orange),
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 6),
        Text(
          title,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 4),
        Text(
          '₹${product.price.toStringAsFixed(0)}',
          style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16),
        ),
      ],
    );
  }
}
