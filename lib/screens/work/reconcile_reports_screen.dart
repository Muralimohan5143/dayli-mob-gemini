import 'package:flutter/material.dart';
import 'dart:convert';
import 'package:http/http.dart' as http;

import '/config/api_config.dart';
import 'package:shared_preferences/shared_preferences.dart';

class ReconcileReportsScreen extends StatefulWidget {
  const ReconcileReportsScreen({super.key});

  @override
  State<ReconcileReportsScreen> createState() => _ReconcileReportsScreenState();
}

class _ReconcileReportsScreenState extends State<ReconcileReportsScreen> {
  String _exceptionType = 'loss';
  DateTime? _exceptionFromDate;
  DateTime? _exceptionToDate;
  String _typeName(dynamic subscriptionTypeId) {
    switch (subscriptionTypeId?.toString()) {
      case '3':
        return 'milk & dairy';
      default:
        return 'type ${subscriptionTypeId ?? ''}';
    }
  }

  List reports = [];
  Future<String?> getToken() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString('auth_token');
  }

  bool loading = true;

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    final res = await http.get(
      Uri.parse('$kApiBase/reconcile-reports'),
      headers: {'Authorization': 'Bearer ${await getToken()}'},
    );

    final data = jsonDecode(res.body);
    setState(() {
      reports = data['data'];
      loading = false;
    });
  }

  Future<void> _postException(Map<String, dynamic> payload) async {
    final token = await getToken();

    final res = await http.post(
      Uri.parse('$kApiBase/reconcile-reports/exception'),
      headers: {
        'Authorization': 'Bearer $token',
        'Accept': 'application/json',
        'Content-Type': 'application/json',
      },
      body: jsonEncode(payload),
    );

    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw Exception('Failed to save exception: ${res.body}');
    }
  }

  @override
  Widget build(BuildContext context) {
    if (loading)
      return const Scaffold(body: Center(child: CircularProgressIndicator()));

    return Scaffold(
      appBar: AppBar(title: const Text('Reconcile Reports')),
      body: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: openExceptionReports,
                icon: const Icon(Icons.menu),
                label: const Text('Exception Reports'),
              ),
            ),
            const SizedBox(height: 8),
            const Padding(
              padding: EdgeInsets.only(bottom: 12),
              child: Row(
                children: [
                  Expanded(
                    flex: 3,
                    child: Text(
                      'type',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  Expanded(
                    flex: 4,
                    child: Text(
                      'date',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  Expanded(
                    flex: 3,
                    child: Text(
                      'status',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  Expanded(
                    flex: 3,
                    child: Text(
                      'action button',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: ListView.builder(
                itemCount: reports.length,
                itemBuilder: (_, i) {
                  final r = reports[i];

                  return Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Row(
                      children: [
                        Expanded(
                          flex: 3,
                          child: Text(
                            _typeName(r['subscription_type_id']),
                            style: const TextStyle(fontSize: 16),
                          ),
                        ),
                        Expanded(
                          flex: 4,
                          child: Text(
                            '${r['delivery_date']}',
                            style: const TextStyle(fontSize: 16),
                          ),
                        ),
                        Expanded(
                          flex: 3,
                          child: Text(
                            '${r['status']}',
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w600,
                              color: r['status'] == 'mismatch'
                                  ? Colors.red
                                  : r['status'] == 'matched'
                                  ? Colors.green
                                  : r['status'] == 'reconciled'
                                  ? Colors.blue
                                  : Colors.black,
                            ),
                          ),
                        ),
                        Expanded(
                          flex: 3,
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: IconButton(
                              icon: const Icon(Icons.visibility_outlined),
                              onPressed: () {
                                openDetails(r['id']);
                              },
                            ),
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _fmtDate(DateTime? d) {
    if (d == null) return '';
    return '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
  }

  String _fmtDateDisplay(DateTime? d) {
    if (d == null) return 'Select';
    return '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';
  }

  String _exceptionTypeLabel(String type) {
    switch (type) {
      case 'purchase':
        return 'Purchases';
      case 'new_customer':
        return 'New Customers';
      default:
        return 'Losses';
    }
  }

  Future<void> openExceptionReports() async {
    Future<List> fetchRows() async {
      final query = <String, String>{};

      query['type'] = _exceptionType;

      if (_exceptionFromDate != null) {
        query['from'] = _fmtDate(_exceptionFromDate);
      }
      if (_exceptionToDate != null) {
        query['to'] = _fmtDate(_exceptionToDate);
      }

      final uri = Uri.parse(
        '$kApiBase/reconcile-reports/exceptions',
      ).replace(queryParameters: query);

      final res = await http.get(
        uri,
        headers: {'Authorization': 'Bearer ${await getToken()}'},
      );

      final data = jsonDecode(res.body);
      return (data['data'] as List?) ?? [];
    }

    List rows = await fetchRows();

    if (!mounted) return;

    showDialog(
      context: context,
      builder: (_) => StatefulBuilder(
        builder: (context, setModalState) {
          Future<void> reloadRows() async {
            final freshRows = await fetchRows();
            setModalState(() {
              rows = freshRows;
            });
          }

          return AlertDialog(
            title: const Text('Exception Reports'),
            content: SizedBox(
              width: MediaQuery.of(context).size.width * 0.90,
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 8,
                      children: [
                        DropdownButton<String>(
                          value: _exceptionType,
                          items: const [
                            DropdownMenuItem(
                              value: 'loss',
                              child: Text('Losses'),
                            ),
                            DropdownMenuItem(
                              value: 'purchase',
                              child: Text('Purchases'),
                            ),
                            DropdownMenuItem(
                              value: 'new_customer',
                              child: Text('New Customers'),
                            ),
                          ],
                          onChanged: (value) async {
                            if (value == null) return;
                            setModalState(() => _exceptionType = value);
                            await reloadRows();
                          },
                        ),
                        OutlinedButton(
                          onPressed: () async {
                            final picked = await showDatePicker(
                              context: context,
                              initialDate: _exceptionFromDate ?? DateTime.now(),
                              firstDate: DateTime(2025),
                              lastDate: DateTime(2100),
                            );
                            if (picked == null) return;
                            setModalState(() => _exceptionFromDate = picked);
                            await reloadRows();
                          },
                          child: Text(
                            'From: ${_fmtDateDisplay(_exceptionFromDate)}',
                          ),
                        ),
                        OutlinedButton(
                          onPressed: () async {
                            final picked = await showDatePicker(
                              context: context,
                              initialDate: _exceptionToDate ?? DateTime.now(),
                              firstDate: DateTime(2025),
                              lastDate: DateTime(2100),
                            );
                            if (picked == null) return;
                            setModalState(() => _exceptionToDate = picked);
                            await reloadRows();
                          },
                          child: Text(
                            'To: ${_fmtDateDisplay(_exceptionToDate)}',
                          ),
                        ),
                        TextButton(
                          onPressed: () async {
                            setModalState(() {
                              _exceptionType = 'loss';
                              _exceptionFromDate = null;
                              _exceptionToDate = null;
                            });
                            await reloadRows();
                          },
                          child: const Text('Clear'),
                        ),
                      ],
                    ),

                    const SizedBox(height: 12),

                    Text(
                      _exceptionTypeLabel(_exceptionType),
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                      ),
                    ),

                    const SizedBox(height: 6),

                    Text(
                      '${_fmtDateDisplay(_exceptionFromDate)} to ${_fmtDateDisplay(_exceptionToDate)}',
                    ),

                    const SizedBox(height: 12),

                    if (rows.isEmpty)
                      const Text('No exception reports found')
                    else
                      Column(
                        children: rows.map((item) {
                          final qty =
                              double.tryParse('${item['total_qty'] ?? 0}') ??
                              0.0;

                          String label;
                          if (_exceptionType == 'purchase') {
                            label = 'Purchased: ${qty.toStringAsFixed(0)}';
                          } else if (_exceptionType == 'new_customer') {
                            label = 'New Customers: ${qty.toStringAsFixed(0)}';
                          } else {
                            label = 'Loss: ${qty.toStringAsFixed(0)}';
                          }

                          return Container(
                            width: double.infinity,
                            margin: const EdgeInsets.only(bottom: 10),
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              border: Border.all(color: Colors.black12),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Text(
                              '${item['variant_title']} → $label',
                              style: const TextStyle(fontSize: 15),
                            ),
                          );
                        }).toList(),
                      ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Close'),
              ),
            ],
          );
        },
      ),
    );
  }

  void openDetails(int id) async {
    final res = await http.get(
      Uri.parse('$kApiBase/reconcile-reports/$id'),
      headers: {'Authorization': 'Bearer ${await getToken()}'},
    );

    final data = jsonDecode(res.body)['data'];
    final rows = data['rows'] as List;
    rows.sort((a, b) {
      double aDiff = (a['diff_qty'] as num).toDouble();
      double bDiff = (b['diff_qty'] as num).toDouble();

      int aPriority = aDiff != 0 ? 1 : 0;
      int bPriority = bDiff != 0 ? 1 : 0;

      return bPriority.compareTo(aPriority);
    });

    showDialog(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text("Reconcile Details"),
        content: SizedBox(
          width: MediaQuery.of(context).size.width * 0.85,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ...rows.map((m) {
                  final hasCorrection = (m['correction_label'] ?? '')
                      .toString()
                      .isNotEmpty;
                  final diff = (m['diff_qty'] as num).toDouble();

                  return Container(
                    width: double.infinity,
                    margin: const EdgeInsets.only(bottom: 12),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: Colors.black12),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${m['title']}',
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'Supplied = ${m['supplied_qty']}   Delivered = ${m['delivered_qty']}',
                          style: const TextStyle(fontSize: 13),
                        ),
                        const SizedBox(height: 8),
                        if (hasCorrection) ...[
                          Text(
                            'Correction: ${m['correction_label']}',
                            style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: Colors.blue,
                            ),
                          ),
                          if (diff != 0)
                            Padding(
                              padding: const EdgeInsets.only(top: 8),
                              child: OutlinedButton(
                                onPressed: () {
                                  openExceptionForm(
                                    m,
                                    data['report'],
                                    diff > 0 ? 'adjust' : 'procurement',
                                  );
                                },
                                child: Text(
                                  diff > 0
                                      ? 'Adjust remaining'
                                      : 'Purchase remaining',
                                ),
                              ),
                            ),
                        ] else if (diff > 0) ...[
                          OutlinedButton(
                            onPressed: () {
                              openExceptionForm(m, data['report'], 'adjust');
                            },
                            child: const Text('Adjust'),
                          ),
                        ] else if (diff < 0) ...[
                          OutlinedButton(
                            onPressed: () {
                              openExceptionForm(
                                m,
                                data['report'],
                                'procurement',
                              );
                            },
                            child: const Text('Purchase'),
                          ),
                        ] else ...[
                          const Text(
                            'Correction: —',
                            style: TextStyle(
                              fontSize: 13,
                              color: Colors.black54,
                            ),
                          ),
                        ],
                      ],
                    ),
                  );
                }).toList(),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void openExceptionForm(dynamic m, dynamic report, String mode) {
    final diffValue = ((m['diff_qty'] as num).toDouble()).abs();
    final qtyController = TextEditingController(
      text: diffValue % 1 == 0
          ? diffValue.toInt().toString()
          : diffValue.toString(),
    );
    final customerNameController = TextEditingController();
    final customerPhoneController = TextEditingController();
    final shopNameController = TextEditingController();
    final shopPhoneController = TextEditingController();
    final localityController = TextEditingController();
    final discussionController = TextEditingController();

    final title = (m['title'] ?? '').toString();
    final suppliedQty = (m['supplied_qty'] ?? '').toString();
    final deliveredQty = (m['delivered_qty'] ?? '').toString();
    final diffQty = (m['diff_qty'] ?? '').toString();

    String modalTitle;
    String exceptionType;
    String direction;
    String? reasonCode;

    String adjustChoice = 'loss'; // default for supplied > delivered

    if (mode == 'adjust') {
      modalTitle = 'Adjust';
      exceptionType = 'loss';
      direction = 'out';
      reasonCode = 'packets_loss';
    } else if (mode == 'procurement') {
      modalTitle = 'Purchased outside';
      exceptionType = 'procurement';
      direction = 'in';
      reasonCode = 'purchased_outside';
    } else {
      modalTitle = 'Resolve';
      exceptionType = 'loss';
      direction = 'out';
      reasonCode = 'packets_loss';
    }

    showDialog(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setModalState) => AlertDialog(
          title: Text(modalTitle),
          content: SizedBox(
            width: 420,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      title,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      'Supplied: $suppliedQty   Delivered: $deliveredQty   Diff: $diffQty',
                    ),
                  ),
                  const SizedBox(height: 16),
                  if (mode == 'adjust') ...[
                    Align(
                      alignment: Alignment.centerLeft,
                      child: const Text(
                        'Adjustment type',
                        style: TextStyle(fontWeight: FontWeight.w600),
                      ),
                    ),
                    RadioListTile<String>(
                      value: 'loss',
                      groupValue: adjustChoice,
                      title: const Text('Packets loss'),
                      contentPadding: EdgeInsets.zero,
                      onChanged: (value) {
                        if (value == null) return;
                        setModalState(() {
                          adjustChoice = value;
                          exceptionType = 'loss';
                          direction = 'out';
                          reasonCode = 'packets_loss';
                        });
                      },
                    ),
                    RadioListTile<String>(
                      value: 'adhoc',
                      groupValue: adjustChoice,
                      title: const Text('New customer delivery'),
                      contentPadding: EdgeInsets.zero,
                      onChanged: (value) {
                        if (value == null) return;
                        setModalState(() {
                          adjustChoice = value;
                          exceptionType = 'adhoc';
                          direction = 'out';
                          reasonCode = 'new_customer_delivery';
                        });
                      },
                    ),
                    const SizedBox(height: 8),
                  ],

                  TextField(
                    controller: qtyController,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'Item qty',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 12),

                  if (mode == 'adjust' && adjustChoice == 'adhoc') ...[
                    TextField(
                      controller: customerNameController,
                      decoration: const InputDecoration(
                        labelText: 'Customer name',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: customerPhoneController,
                      keyboardType: TextInputType.phone,
                      decoration: const InputDecoration(
                        labelText: 'Customer phone',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: localityController,
                      decoration: const InputDecoration(
                        labelText: 'Locality',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 12),
                  ],
                  if (mode == 'procurement') ...[
                    TextField(
                      controller: shopNameController,
                      decoration: const InputDecoration(
                        labelText: 'Shop name',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: shopPhoneController,
                      keyboardType: TextInputType.phone,
                      decoration: const InputDecoration(
                        labelText: 'Shop phone',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: localityController,
                      decoration: const InputDecoration(
                        labelText: 'Locality',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 12),
                  ],

                  TextField(
                    controller: discussionController,
                    maxLines: 3,
                    decoration: const InputDecoration(
                      labelText: 'Discussion',
                      border: OutlineInputBorder(),
                    ),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: () async {
                final qty = double.tryParse(qtyController.text.trim());
                if (qty == null || qty <= 0) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Enter valid qty')),
                  );
                  return;
                }

                final payload = <String, dynamic>{
                  'zone_id': report['zone_id'],
                  'delivery_date': report['delivery_date'],
                  'subscription_type_id': report['subscription_type_id'],
                  'variant_id': m['variant_id'],
                  'exception_type': exceptionType,
                  'direction': direction,
                  'qty': qty,
                  'reason_code': reasonCode,
                  'discussion': discussionController.text.trim(),
                  'customer_name': customerNameController.text.trim().isEmpty
                      ? null
                      : customerNameController.text.trim(),
                  'customer_phone': customerPhoneController.text.trim().isEmpty
                      ? null
                      : customerPhoneController.text.trim(),
                  'shop_name': shopNameController.text.trim().isEmpty
                      ? null
                      : shopNameController.text.trim(),
                  'shop_phone': shopPhoneController.text.trim().isEmpty
                      ? null
                      : shopPhoneController.text.trim(),
                  'locality': localityController.text.trim().isEmpty
                      ? null
                      : localityController.text.trim(),
                };

                try {
                  await _postException(payload);

                  if (!mounted) return;

                  Navigator.pop(dialogContext);

                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('Saved. Reconcile triggered.'),
                    ),
                  );

                  await load();
                  if (!mounted) return;
                  openDetails(report['id']);
                } catch (e) {
                  if (!mounted) return;
                  ScaffoldMessenger.of(
                    context,
                  ).showSnackBar(SnackBar(content: Text(e.toString())));
                }
              },
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
  }
}
