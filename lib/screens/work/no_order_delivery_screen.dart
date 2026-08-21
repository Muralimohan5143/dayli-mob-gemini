import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

class NoOrderDeliveryScreen extends StatefulWidget {
  const NoOrderDeliveryScreen({super.key});

  @override
  State<NoOrderDeliveryScreen> createState() => _NoOrderDeliveryScreenState();
}

class _NoOrderDeliveryScreenState extends State<NoOrderDeliveryScreen> {
  final _formKey = GlobalKey<FormState>();

  DateTime? _deliveryDate;
  DateTime? _fromDate;
  DateTime? _toDate;
  int? _subscriptionTypeId;
  String? _templateKey;
  final TextEditingController _reasonController = TextEditingController();
  String? _reasonKey;
  String? _reasonLabel;
  String? _customerReason;

  int? _vendorId;
  int? _deliveryExecId;
  String? _impactLevel;

  final Set<int> _selectedVariantIds = {};
  final Map<int, int> _variantToProductId = {};

  List<Map<String, dynamic>> _reasons = [];
  List<Map<String, dynamic>> _products = [];
  List<Map<String, dynamic>> _vendors = [];
  List<Map<String, dynamic>> _deliveryExecs = [];
  List<Map<String, dynamic>> _transportationImpacts = [];

  bool _loading = false;

  // CHANGE if your API base is different
  final String apiBase = const String.fromEnvironment(
    'API_BASE',
    defaultValue: 'https://api.dayli.in/api',
  );

  List<Map<String, dynamic>> _subscriptionTypes = [
    {'id': 3, 'name': 'Milk & Dairy'},
  ];

  final String _templateKeyValue = 'no_milk_2';

  @override
  void initState() {
    super.initState();
    _templateKey = _templateKeyValue;
    _loadOptions();
  }

  @override
  void dispose() {
    _reasonController.dispose();
    super.dispose();
  }

  String _formatDate(DateTime date) {
    return '${date.year.toString().padLeft(4, '0')}-'
        '${date.month.toString().padLeft(2, '0')}-'
        '${date.day.toString().padLeft(2, '0')}';
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();

    final picked = await showDatePicker(
      context: context,
      initialDate: _deliveryDate ?? now,
      firstDate: DateTime(now.year - 1),
      lastDate: DateTime(now.year + 1),
    );

    if (picked != null) {
      setState(() {
        _deliveryDate = picked;
      });
    }
  }

  Future<void> _pickRangeDate({required bool isFrom}) async {
    final now = DateTime.now();

    final picked = await showDatePicker(
      context: context,
      initialDate: isFrom
          ? (_fromDate ?? _deliveryDate ?? now)
          : (_toDate ?? _fromDate ?? _deliveryDate ?? now),
      firstDate: DateTime(now.year - 1),
      lastDate: DateTime(now.year + 1),
    );

    if (picked != null) {
      setState(() {
        if (isFrom) {
          _fromDate = picked;

          if (_toDate != null && _toDate!.isBefore(picked)) {
            _toDate = picked;
          }
        } else {
          _toDate = picked;
        }
      });
    }
  }

  Future<void> _loadOptions() async {
    try {
      final url = Uri.parse('$apiBase/no-order-delivery/options');
      final response = await http.get(
        url,
        headers: {'Accept': 'application/json'},
      );

      final data = jsonDecode(response.body);

      if (response.statusCode >= 200 && response.statusCode < 300) {
        setState(() {
          _subscriptionTypes = List<Map<String, dynamic>>.from(
            data['subscription_types'] ?? [],
          );
          _reasons = List<Map<String, dynamic>>.from(data['reasons'] ?? []);
          _transportationImpacts = List<Map<String, dynamic>>.from(
            data['transportation_impacts'] ?? [],
          );
        });
      }
    } catch (_) {
      // keep hardcoded fallback
    }
  }

  Future<void> _loadProducts() async {
    if (_subscriptionTypeId == null) return;

    final url = Uri.parse(
      '$apiBase/no-order-delivery/products?subscription_type_id=$_subscriptionTypeId',
    );

    final response = await http.get(
      url,
      headers: {'Accept': 'application/json'},
    );
    final data = jsonDecode(response.body);

    if (response.statusCode >= 200 && response.statusCode < 300) {
      setState(() {
        _products = List<Map<String, dynamic>>.from(data['products'] ?? []);
        _variantToProductId.clear();

        for (final item in _products) {
          if (item['variant_id'] != null && item['product_id'] != null) {
            _variantToProductId[item['variant_id']] = item['product_id'];
          }
        }
      });
    }
  }

  Future<void> _loadVendors() async {
    if (_subscriptionTypeId == null) return;

    final url = Uri.parse(
      '$apiBase/no-order-delivery/vendors?subscription_type_id=$_subscriptionTypeId',
    );

    final response = await http.get(
      url,
      headers: {'Accept': 'application/json'},
    );
    final data = jsonDecode(response.body);

    if (response.statusCode >= 200 && response.statusCode < 300) {
      setState(() {
        _vendors = List<Map<String, dynamic>>.from(data['vendors'] ?? []);
      });
    }
  }

  Future<void> _loadVendorProducts() async {
    if (_subscriptionTypeId == null || _vendorId == null) return;

    final url = Uri.parse(
      '$apiBase/no-order-delivery/vendor-products?subscription_type_id=$_subscriptionTypeId&vendor_id=$_vendorId',
    );

    final response = await http.get(
      url,
      headers: {'Accept': 'application/json'},
    );
    final data = jsonDecode(response.body);

    if (response.statusCode >= 200 && response.statusCode < 300) {
      setState(() {
        _products = List<Map<String, dynamic>>.from(data['products'] ?? []);
        _selectedVariantIds.clear();
        _variantToProductId.clear();

        for (final item in _products) {
          if (item['variant_id'] != null && item['product_id'] != null) {
            _variantToProductId[item['variant_id']] = item['product_id'];
          }
        }
      });
    }
  }

  Future<void> _loadDeliveryExecs() async {
    if (_subscriptionTypeId == null) return;

    final url = Uri.parse(
      '$apiBase/no-order-delivery/delivery-execs?subscription_type_id=$_subscriptionTypeId&zone_id=1',
    );

    final response = await http.get(
      url,
      headers: {'Accept': 'application/json'},
    );
    final data = jsonDecode(response.body);

    if (response.statusCode >= 200 && response.statusCode < 300) {
      setState(() {
        _deliveryExecs = List<Map<String, dynamic>>.from(
          data['delivery_execs'] ?? [],
        );
      });
    }
  }

  String _joinNames(List<String> names) {
    if (names.isEmpty) return 'milk delivery';
    if (names.length == 1) return names.first;
    if (names.length == 2) return '${names[0]} and ${names[1]}';

    final last = names.removeLast();
    return '${names.join(', ')}, and $last';
  }

  String _buildScopeLabel() {
    if (_reasonKey == 'delivery_exec_unavailable') {
      return 'milk delivery in your area';
    }

    if (_reasonKey == 'transportation_issue' && _impactLevel == 'full_zone') {
      return 'milk delivery in your area';
    }

    final names = _products
        .where((p) => _selectedVariantIds.contains(p['variant_id']))
        .map((p) => (p['name'] ?? '').toString())
        .where((name) => name.trim().isNotEmpty)
        .toList();

    return _joinNames(names);
  }

  Future<void> _sendNotification() async {
    if (!_formKey.currentState!.validate()) return;

    if (_fromDate == null || _toDate == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please select From Date and To Date')),
      );
      return;
    }

    if (_reasonKey == null || _customerReason == null) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Please select reason')));
      return;
    }

    if (_reasonKey == 'item_not_available' && _selectedVariantIds.isEmpty) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Please select products')));
      return;
    }

    if (_reasonKey == 'vendor_not_supplies' && _vendorId == null) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Please select vendor')));
      return;
    }

    if (_reasonKey == 'vendor_not_supplies' && _selectedVariantIds.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please select vendor products')),
      );
      return;
    }

    if (_reasonKey == 'delivery_exec_unavailable' && _deliveryExecId == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please select delivery executive')),
      );
      return;
    }

    if (_reasonKey == 'transportation_issue' && _impactLevel == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please select impact level')),
      );
      return;
    }

    if (_reasonKey == 'transportation_issue' &&
        _impactLevel == 'selected_items' &&
        _selectedVariantIds.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please select affected products')),
      );
      return;
    }

    try {
      final url = Uri.parse('$apiBase/no-order-delivery/send');

      final fromDate = _fromDate!;
      final toDate = _toDate!;
      final daysCount = toDate.difference(fromDate).inDays + 1;

      final scopeLabel = _buildScopeLabel();
      final productIds = _selectedVariantIds
          .map((variantId) => _variantToProductId[variantId])
          .whereType<int>()
          .toSet()
          .toList();

      final variantIds = _selectedVariantIds.toList();
      final response = await http.post(
        url,
        headers: {
          'Content-Type': 'application/json',
          'Accept': 'application/json',

          // If this API is protected, add your token here
          // 'Authorization': 'Bearer $token',
        },
        body: jsonEncode({
          'zone_id': 1,
          'subscription_type_id': _subscriptionTypeId,

          'template_key': _templateKeyValue,

          'from_date': _formatDate(fromDate),
          'to_date': _formatDate(toDate),
          'delivery_date': _formatDate(fromDate),
          'days_count': daysCount,

          'reason_key': _reasonKey,
          'reason': _customerReason,

          'scope_label': scopeLabel,

          'vendor_id': _vendorId,
          'delivery_exec_id': _deliveryExecId,
          'impact_level': _impactLevel,

          'product_ids': productIds,
          'variant_ids': variantIds,
        }),
      );

      final data = jsonDecode(response.body);

      if (response.statusCode >= 200 && response.statusCode < 300) {
        if (!mounted) return;

        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(data['message'] ?? 'No delivery notification queued'),
          ),
        );

        setState(() {
          _deliveryDate = null;
          _fromDate = null;
          _toDate = null;
          _subscriptionTypeId = null;
          _templateKey = _templateKeyValue;

          _reasonKey = null;
          _reasonLabel = null;
          _customerReason = null;

          _vendorId = null;
          _deliveryExecId = null;
          _impactLevel = null;

          _selectedVariantIds.clear();
          _variantToProductId.clear();

          _products = [];
          _vendors = [];
          _deliveryExecs = [];

          _reasonController.clear();
        });
      } else {
        throw Exception(data['message'] ?? 'Failed to send notification');
      }
    } catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(e.toString())));
    } finally {
      if (mounted) {
        setState(() => _loading = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final selectedDateText = _deliveryDate == null
        ? 'Select Date'
        : _formatDate(_deliveryDate!);

    return Scaffold(
      appBar: AppBar(title: const Text('No-Order Delivery')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Card(
          elevation: 2,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Form(
              key: _formKey,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text(
                    'Send No-Order Delivery Notification',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                  ),

                  const SizedBox(height: 20),

                  // InkWell(
                  //   onTap: _loading ? null : _pickDate,
                  //   child: InputDecorator(
                  //     decoration: const InputDecoration(
                  //       labelText: 'Delivery Date',
                  //       border: OutlineInputBorder(),
                  //       suffixIcon: Icon(Icons.calendar_today),
                  //     ),
                  //     child: Text(selectedDateText),
                  //   ),
                  // ),

                  // const SizedBox(height: 16),
                  // DropdownButtonFormField<String>(
                  //   value: _templateKey,
                  //   decoration: const InputDecoration(
                  //     labelText: 'Message Template',
                  //     border: OutlineInputBorder(),
                  //   ),
                  //   items: _templates.map((template) {
                  //     return DropdownMenuItem<String>(
                  //       value: template['key'],
                  //       child: Text(template['name']!),
                  //     );
                  //   }).toList(),
                  //   onChanged: _loading
                  //       ? null
                  //       : (value) {
                  //           setState(() {
                  //             _templateKey = value;
                  //           });
                  //         },
                  //   validator: (value) {
                  //     if (value == null) {
                  //       return 'Please select message template';
                  //     }
                  //     return null;
                  //   },
                  // ),
                  const SizedBox(height: 16),

                  DropdownButtonFormField<int>(
                    value: _subscriptionTypeId,
                    decoration: const InputDecoration(
                      labelText: 'Subscription Type',
                      border: OutlineInputBorder(),
                    ),
                    items: _subscriptionTypes.map((type) {
                      return DropdownMenuItem<int>(
                        value: type['id'],
                        child: Text(type['name']),
                      );
                    }).toList(),
                    onChanged: _loading
                        ? null
                        : (value) {
                            setState(() {
                              _subscriptionTypeId = value;
                            });
                          },
                    validator: (value) {
                      if (value == null) {
                        return 'Please select subscription type';
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: 16),

                  DropdownButtonFormField<String>(
                    value: _reasonKey,
                    decoration: const InputDecoration(
                      labelText: 'Reason',
                      border: OutlineInputBorder(),
                    ),
                    items: _reasons.map((reason) {
                      return DropdownMenuItem<String>(
                        value: reason['key'],
                        child: Text(reason['label']),
                      );
                    }).toList(),
                    onChanged: _loading
                        ? null
                        : (value) async {
                            final selected = _reasons.firstWhere(
                              (r) => r['key'] == value,
                            );

                            setState(() {
                              _reasonKey = selected['key'];
                              _reasonLabel = selected['label'];
                              _customerReason = selected['customer_reason'];

                              _vendorId = null;
                              _deliveryExecId = null;
                              _impactLevel = null;
                              _selectedVariantIds.clear();
                              _products = [];
                              _vendors = [];
                              _deliveryExecs = [];

                              _reasonController.text = _customerReason ?? '';
                            });

                            if (value == 'item_not_available') {
                              await _loadProducts();
                            } else if (value == 'vendor_not_supplies') {
                              await _loadVendors();
                            } else if (value == 'delivery_exec_unavailable') {
                              await _loadDeliveryExecs();
                            }
                          },
                    validator: (value) {
                      if (value == null) {
                        return 'Please select reason';
                      }
                      return null;
                    },
                  ),

                  const SizedBox(height: 16),

                  if (true) ...[
                    InkWell(
                      onTap: _loading
                          ? null
                          : () => _pickRangeDate(isFrom: true),
                      child: InputDecorator(
                        decoration: const InputDecoration(
                          labelText: 'From Date',
                          border: OutlineInputBorder(),
                          suffixIcon: Icon(Icons.calendar_today),
                        ),
                        child: Text(
                          _fromDate == null
                              ? 'Select From Date'
                              : _formatDate(_fromDate!),
                        ),
                      ),
                    ),

                    const SizedBox(height: 16),

                    InkWell(
                      onTap: _loading
                          ? null
                          : () => _pickRangeDate(isFrom: false),
                      child: InputDecorator(
                        decoration: const InputDecoration(
                          labelText: 'To Date',
                          border: OutlineInputBorder(),
                          suffixIcon: Icon(Icons.calendar_today),
                        ),
                        child: Text(
                          _toDate == null
                              ? 'Select To Date'
                              : _formatDate(_toDate!),
                        ),
                      ),
                    ),

                    const SizedBox(height: 16),
                  ],

                  TextFormField(
                    controller: _reasonController,
                    enabled: false,
                    decoration: const InputDecoration(
                      labelText: 'Reason Text',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 16),

                  if (_reasonKey == 'vendor_not_supplies') ...[
                    DropdownButtonFormField<int>(
                      value: _vendorId,
                      decoration: const InputDecoration(
                        labelText: 'Vendor',
                        border: OutlineInputBorder(),
                      ),
                      items: _vendors.map((vendor) {
                        return DropdownMenuItem<int>(
                          value: vendor['id'],
                          child: Text(vendor['name']),
                        );
                      }).toList(),
                      onChanged: _loading
                          ? null
                          : (value) async {
                              setState(() {
                                _vendorId = value;
                                _selectedVariantIds.clear();
                                _products = [];
                              });
                              await _loadVendorProducts();
                            },
                      validator: (value) {
                        if (_reasonKey == 'vendor_not_supplies' &&
                            value == null) {
                          return 'Please select vendor';
                        }
                        return null;
                      },
                    ),
                    const SizedBox(height: 16),
                  ],

                  if (_reasonKey == 'delivery_exec_unavailable') ...[
                    DropdownButtonFormField<int>(
                      value: _deliveryExecId,
                      decoration: const InputDecoration(
                        labelText: 'Delivery Executive',
                        border: OutlineInputBorder(),
                      ),
                      items: _deliveryExecs.map((exec) {
                        return DropdownMenuItem<int>(
                          value: exec['id'],
                          child: Text(exec['name']),
                        );
                      }).toList(),
                      onChanged: _loading
                          ? null
                          : (value) {
                              setState(() {
                                _deliveryExecId = value;
                              });
                            },
                      validator: (value) {
                        if (_reasonKey == 'delivery_exec_unavailable' &&
                            value == null) {
                          return 'Please select delivery executive';
                        }
                        return null;
                      },
                    ),
                    const SizedBox(height: 16),
                  ],

                  if (_reasonKey == 'transportation_issue') ...[
                    DropdownButtonFormField<String>(
                      value: _impactLevel,
                      decoration: const InputDecoration(
                        labelText: 'Impact Level',
                        border: OutlineInputBorder(),
                      ),
                      items: _transportationImpacts.map((impact) {
                        return DropdownMenuItem<String>(
                          value: impact['key'],
                          child: Text(impact['label']),
                        );
                      }).toList(),
                      onChanged: _loading
                          ? null
                          : (value) async {
                              setState(() {
                                _impactLevel = value;
                                _selectedVariantIds.clear();
                                _products = [];
                              });

                              if (value == 'selected_items') {
                                await _loadProducts();
                              }
                            },
                      validator: (value) {
                        if (_reasonKey == 'transportation_issue' &&
                            value == null) {
                          return 'Please select impact level';
                        }
                        return null;
                      },
                    ),
                    const SizedBox(height: 16),
                  ],

                  if (_reasonKey == 'item_not_available' ||
                      _reasonKey == 'vendor_not_supplies' ||
                      (_reasonKey == 'transportation_issue' &&
                          _impactLevel == 'selected_items')) ...[
                    const Text(
                      'Affected Products',
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 8),

                    if (_products.isEmpty) const Text('No products found'),

                    ..._products.map((product) {
                      final variantId = product['variant_id'] as int;

                      return CheckboxListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(product['name'] ?? ''),
                        value: _selectedVariantIds.contains(variantId),
                        onChanged: _loading
                            ? null
                            : (checked) {
                                setState(() {
                                  if (checked == true) {
                                    _selectedVariantIds.add(variantId);
                                  } else {
                                    _selectedVariantIds.remove(variantId);
                                  }
                                });
                              },
                      );
                    }).toList(),

                    const SizedBox(height: 16),
                  ],

                  const SizedBox(height: 20),

                  Container(
                    padding: const EdgeInsets.all(18),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFFFBF2),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: const Color(0xFFE0A23B),
                        width: 1.4,
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withOpacity(0.06),
                          blurRadius: 10,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    child: DefaultTextStyle(
                      style: const TextStyle(
                        fontSize: 15.5,
                        height: 1.55,
                        color: Color(0xFF3A2A18),
                        fontWeight: FontWeight.w500,
                      ),
                      child: Builder(
                        builder: (_) {
                          final reason = _customerReason ?? 'reason';

                          if (_fromDate == null || _toDate == null) {
                            return const Text(
                              'Preview:\nSelect From Date and To Date.',
                            );
                          }

                          final days =
                              _toDate!.difference(_fromDate!).inDays + 1;
                          final scope = _buildScopeLabel();

                          return RichText(
                            text: TextSpan(
                              style: const TextStyle(
                                fontSize: 15.5,
                                height: 1.55,
                                color: Color(0xFF3A2A18),
                              ),
                              children: [
                                const TextSpan(
                                  text: 'Preview\n\n',
                                  style: TextStyle(
                                    fontWeight: FontWeight.bold,
                                    fontSize: 16,
                                    color: Color(0xFFE08A00),
                                  ),
                                ),
                                const TextSpan(
                                  text: 'Dear Customer,\n\n',
                                  style: TextStyle(fontWeight: FontWeight.w600),
                                ),
                                TextSpan(
                                  text:
                                      'Delivery of $scope will not be available for $days day(s)\n',
                                ),
                                TextSpan(
                                  text:
                                      'from ${_formatDate(_fromDate!)} to ${_formatDate(_toDate!)}.\n\n',
                                  style: const TextStyle(
                                    color: Color(0xFFD17A00),
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                const TextSpan(
                                  text: 'Reason:\n',
                                  style: TextStyle(fontWeight: FontWeight.bold),
                                ),
                                TextSpan(
                                  text: '$reason\n\n',
                                  style: const TextStyle(
                                    color: Colors.redAccent,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                                const TextSpan(
                                  text:
                                      'Inconvenience caused is regretted.\n\n',
                                ),
                                const TextSpan(
                                  text: '– Team Dayli',
                                  style: TextStyle(
                                    fontWeight: FontWeight.w600,
                                    color: Color(0xFF6A4E2D),
                                  ),
                                ),
                              ],
                            ),
                          );
                        },
                      ),
                    ),
                  ),

                  const SizedBox(height: 24),

                  ElevatedButton.icon(
                    onPressed: _loading ? null : _sendNotification,
                    icon: _loading
                        ? const SizedBox(
                            height: 18,
                            width: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.send),
                    label: Text(_loading ? 'Sending...' : 'Send Notification'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
