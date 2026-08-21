import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import '/screens/reports/outbox_report_detail.dart';
import '../../config/api_config.dart';

class MilkInvoiceReportsScreen extends StatefulWidget {
  const MilkInvoiceReportsScreen({super.key});

  @override
  State<MilkInvoiceReportsScreen> createState() =>
      _MilkInvoiceReportsScreenState();
}

class _MilkInvoiceReportsScreenState extends State<MilkInvoiceReportsScreen> {
  bool _loading = true;
  String _selectedMonth = 'all';
  List<String> _months = [];
  List<dynamic> _rows = [];
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadRows();
  }

  String _formatMonth(String m) {
    final parts = m.split('-');
    if (parts.length != 2) return m;

    final year = parts[0];
    final month = int.tryParse(parts[1]) ?? 1;

    const names = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];

    return '${names[month - 1]} $year';
  }

  Future<void> _loadRows() async {
    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final prefs = await SharedPreferences.getInstance();
      final token = prefs.getString('auth_token');

      if (token == null || token.isEmpty) {
        throw Exception('Auth token not found');
      }

      final uri = Uri.parse(
        '$kApiBase/zone-manager/outbox-reports',
      ).replace(queryParameters: {'report_type': 'monthly_invoice'});

      final resp = await http.get(
        uri,
        headers: {
          'Accept': 'application/json',
          'Authorization': 'Bearer $token',
        },
      );

      if (resp.statusCode != 200) {
        throw Exception('Failed to load reports (${resp.statusCode})');
      }

      final body = jsonDecode(resp.body) as Map<String, dynamic>;
      final data = (body['data'] as List?) ?? [];

      // extract months from API
      final monthsSet = <String>{};

      for (var e in data) {
        final payload = (e['payload_json'] ?? {}) as Map?;
        final m = payload?['month']?.toString();
        if (m != null && m.isNotEmpty) {
          monthsSet.add(m);
        }
      }

      final sortedMonths = monthsSet.toList()..sort(); // ascending

      // if selected month not present, pick latest
      if (_selectedMonth != 'all' &&
          !sortedMonths.contains(_selectedMonth) &&
          sortedMonths.isNotEmpty) {
        _selectedMonth = 'all';
      }

      setState(() {
        _months = sortedMonths;
        _rows = data;
      });
    } catch (e) {
      setState(() {
        _error = e.toString();
      });
    } finally {
      if (mounted) {
        setState(() {
          _loading = false;
        });
      }
    }
  }

  Widget _card(dynamic row) {
    final payload = (row['payload_json'] ?? {}) as Map? ?? {};
    final reportId = row['id']?.toString() ?? '-';
    // final zoneId = payload['zone_id']?.toString() ?? '-';
    final subTypeName = row['subscription_type_name']?.toString() ?? '-';
    final itemCount = payload['item_count']?.toString() ?? '0';
    final orderCount = payload['order_count']?.toString() ?? '0';
    final status = row['status']?.toString() ?? '-';
    final month = payload['month']?.toString() ?? '-';

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border.all(color: Colors.black12),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Report #$reportId',
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: Text(
                  '${_formatMonth(month)} • $subTypeName',
                  style: const TextStyle(
                    fontSize: 14,
                    color: Colors.black87,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 5,
                ),
                decoration: BoxDecoration(
                  color: status.toLowerCase() == 'generated'
                      ? Colors.green.shade50
                      : status.toLowerCase() == 'processing'
                      ? Colors.blue.shade50
                      : Colors.orange.shade50,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                    color: status.toLowerCase() == 'generated'
                        ? Colors.green.shade200
                        : status.toLowerCase() == 'processing'
                        ? Colors.blue.shade200
                        : Colors.orange.shade200,
                  ),
                ),
                child: Text(
                  status[0].toUpperCase() + status.substring(1),
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: status.toLowerCase() == 'generated'
                        ? Colors.green.shade800
                        : status.toLowerCase() == 'processing'
                        ? Colors.blue.shade800
                        : Colors.orange.shade800,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            'Orders: $orderCount   Items: $itemCount',
            style: const TextStyle(fontSize: 14, color: Colors.black87),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: () async {
                    final prefs = await SharedPreferences.getInstance();
                    final token = prefs.getString('auth_token');

                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => OutboxReportDetailScreen(
                          reportId: row['id'],
                          apiBaseUrl: kApiBase,
                          authToken: token!,
                        ),
                      ),
                    );
                  },
                  child: const Text('Preview'),
                ),
              ),
              const SizedBox(width: 10),
              // Expanded(
              //   child: ElevatedButton(
              //     onPressed: () async {
              //       final prefs = await SharedPreferences.getInstance();
              //       final token = prefs.getString('auth_token');

              //       final uri = Uri.parse(
              //         '$kApiBase/zone-manager/outbox-reports/${row['id']}/send',
              //       );

              //       final resp = await http.post(
              //         uri,
              //         headers: {
              //           'Accept': 'application/json',
              //           'Authorization': 'Bearer $token',
              //         },
              //       );

              //       final body = jsonDecode(resp.body);

              //       ScaffoldMessenger.of(context).showSnackBar(
              //         SnackBar(
              //           content: Text(
              //             body['message'] ?? 'Invoice generation started',
              //           ),
              //         ),
              //       );

              //       _loadRows();
              //     },
              //     child: const Text('Send'),
              //   ),
              // ),
            ],
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    const bg = Color(0xFFF8F5F0);
    final visibleRows = _selectedMonth == 'all'
        ? _rows
        : _rows.where((e) {
            final payload = (e['payload_json'] ?? {}) as Map?;
            return _selectedMonth == (payload?['month']?.toString() ?? '');
          }).toList();
    return Scaffold(
      backgroundColor: bg,
      appBar: AppBar(
        title: const Text('Milk Invoice Reports'),
        backgroundColor: bg,
        elevation: 0,
      ),
      body: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          children: [
            Row(
              children: [
                Expanded(
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      border: Border.all(color: Colors.black12),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: DropdownButton<String>(
                      value: _months.contains(_selectedMonth)
                          ? _selectedMonth
                          : null,
                      hint: const Text('All Months'),
                      isExpanded: true,
                      underline: const SizedBox(),
                      items: [
                        const DropdownMenuItem<String>(
                          value: 'all',
                          child: Text('All Months'),
                        ),
                        ..._months.map((m) {
                          return DropdownMenuItem<String>(
                            value: m,
                            child: Text(_formatMonth(m)),
                          );
                        }),
                      ],
                      onChanged: (v) {
                        if (v == null) return;
                        setState(() {
                          _selectedMonth = v;
                          if (v == 'all') {
                            _rows = _rows;
                          }
                        });
                      },
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                SizedBox(
                  height: 48,
                  width: 48,
                  child: OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      padding: EdgeInsets.zero,
                      backgroundColor: Colors.white,
                      side: const BorderSide(color: Colors.black12),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    onPressed: _loadRows,
                    child: const Icon(Icons.refresh),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),

            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : _error != null
                  ? Center(child: Text(_error!))
                  : visibleRows.isEmpty
                  ? const Center(child: Text('No reports found'))
                  : ListView.builder(
                      itemCount: visibleRows.length,
                      itemBuilder: (context, index) =>
                          _card(visibleRows[index]),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
