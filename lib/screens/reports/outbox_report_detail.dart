import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

class OutboxReportDetailScreen extends StatefulWidget {
  final int reportId;
  final String apiBaseUrl;
  final String authToken;

  const OutboxReportDetailScreen({
    super.key,
    required this.reportId,
    required this.apiBaseUrl,
    required this.authToken,
  });

  @override
  State<OutboxReportDetailScreen> createState() =>
      _OutboxReportDetailScreenState();
}

class _OutboxReportDetailScreenState extends State<OutboxReportDetailScreen> {
  bool loading = true;
  List customers = [];
  Map report = {};

  @override
  void initState() {
    super.initState();
    fetchData();
  }

  Future<void> fetchData() async {
    setState(() => loading = true);

    final res = await http.get(
      Uri.parse(
        "${widget.apiBaseUrl}/zone-manager/outbox-reports/${widget.reportId}",
      ),
      headers: {
        "Authorization": "Bearer ${widget.authToken}",
        "Accept": "application/json",
      },
    );

    final data = jsonDecode(res.body);

    setState(() {
      report = data['report'] ?? {};
      customers = data['customers'] ?? [];
      loading = false;
    });
  }

  Future<void> generateAndSend() async {
    setState(() => loading = true);

    final res = await http.post(
      Uri.parse(
        "${widget.apiBaseUrl}/zone-manager/outbox-reports/${widget.reportId}/generate",
      ),
      headers: {
        "Authorization": "Bearer ${widget.authToken}",
        "Accept": "application/json",
        "Content-Type": "application/json",
      },
      body: jsonEncode({"auto_send": true}),
    );

    final data = jsonDecode(res.body);

    if (!mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(data['message'] ?? "Invoice generation started")),
    );

    await fetchData();
  }

  String _fmtNum(dynamic v) {
    final n = double.tryParse(v.toString()) ?? 0;
    if (n == n.roundToDouble()) {
      return n.toInt().toString();
    }
    return n.toStringAsFixed(2);
  }

  String _formatMonthRange() {
    final start = report['start_date']?.toString() ?? '';
    if (start.length < 7) return '-';

    final parts = start.split('-');
    if (parts.length < 2) return start;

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

    final year = parts[0];
    final month = int.tryParse(parts[1]) ?? 1;

    return '${names[month - 1]} $year';
  }

  Widget _infoRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        children: [
          SizedBox(
            width: 110,
            child: Text(
              label,
              style: const TextStyle(
                fontWeight: FontWeight.w600,
                color: Colors.black54,
              ),
            ),
          ),
          Expanded(child: Text(value)),
        ],
      ),
    );
  }

  Widget _summaryRow(String label, String value, {bool isGrandTotal = false}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: TextStyle(
                fontSize: isGrandTotal ? 15 : 14,
                fontWeight: isGrandTotal ? FontWeight.w700 : FontWeight.w500,
                color: isGrandTotal ? Colors.black : Colors.black54,
              ),
            ),
          ),
          Text(
            value,
            style: TextStyle(
              fontSize: isGrandTotal ? 15 : 14,
              fontWeight: isGrandTotal ? FontWeight.w700 : FontWeight.w600,
              color: Colors.black,
            ),
          ),
        ],
      ),
    );
  }

  Widget _sectionTitle(String title) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text(
        title,
        style: const TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.w700,
          color: Colors.black87,
        ),
      ),
    );
  }

  Widget _customerCard(Map c) {
    final items = (c['items'] as List?) ?? [];
    final customerName = c['customer_name']?.toString() ?? 'Customer';
    final orderCount = c['order_count']?.toString() ?? '0';
    final subtotal = c['subtotal']?.toString() ?? '0';
    final previousDue = c['previous_due']?.toString() ?? '0';
    final deliveryFee = c['delivery_fee']?.toString() ?? '0';
    final grandTotal = c['grand_total']?.toString() ?? '0';

    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border.all(color: Colors.black12),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            customerName,
            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 4),
          Text(
            "$orderCount orders",
            style: const TextStyle(fontSize: 13, color: Colors.black54),
          ),
          const SizedBox(height: 14),

          _sectionTitle("Items"),

          if (items.isEmpty)
            const Padding(
              padding: EdgeInsets.only(bottom: 12),
              child: Text(
                "No items",
                style: TextStyle(fontSize: 14, color: Colors.black54),
              ),
            )
          else
            ...items.map((item) {
              final title = item['title']?.toString() ?? '-';
              final qty = _fmtNum(item['qty']);
              final lineTotal = item['line_total']?.toString() ?? '0';

              return Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Text(
                        "$title × $qty packets",
                        style: const TextStyle(
                          fontSize: 14,
                          color: Colors.black87,
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Text(
                      "₹$lineTotal",
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              );
            }),

          const Padding(
            padding: EdgeInsets.symmetric(vertical: 6),
            child: Divider(height: 1, color: Colors.black12),
          ),

          _sectionTitle("Summary"),
          _summaryRow("Previous Due", "₹$previousDue"),
          _summaryRow("Subtotal", "₹$subtotal"),
          _summaryRow("Delivery Fee", "₹$deliveryFee"),
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 4),
            child: Divider(height: 1, color: Colors.black12),
          ),
          _summaryRow("Grand Total", "₹$grandTotal", isGrandTotal: true),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    const bg = Color(0xFFF8F5F0);

    final totalAmount = customers.fold<double>(
      0.0,
      (sum, c) => sum + (double.tryParse(c['grand_total'].toString()) ?? 0.0),
    );

    return Scaffold(
      backgroundColor: bg,
      appBar: AppBar(
        title: const Text("Report Details"),
        backgroundColor: bg,
        elevation: 0,
      ),
      body: loading
          ? const Center(child: CircularProgressIndicator())
          : Column(
              children: [
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      border: Border.all(color: Colors.black12),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          "Report #${report['id']}",
                          style: const TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 18,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          "${_formatMonthRange()} • ${report['subscription_type_name'] ?? '-'} • ${(report['status'] ?? '-').toString()}",
                          style: const TextStyle(
                            fontSize: 14,
                            color: Colors.black54,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                        const SizedBox(height: 12),
                        Text(
                          "Customers: ${customers.length}  |  Total: ₹${totalAmount.toStringAsFixed(0)}",
                          style: const TextStyle(
                            fontWeight: FontWeight.w600,
                            fontSize: 14,
                          ),
                        ),
                        const SizedBox(height: 12),
                        SizedBox(
                          width: double.infinity,
                          child: ElevatedButton(
                            onPressed: generateAndSend,
                            style: ElevatedButton.styleFrom(
                              padding: const EdgeInsets.symmetric(vertical: 14),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14),
                              ),
                            ),
                            child: const Text(
                              "Generate & Send",
                              style: TextStyle(fontWeight: FontWeight.w600),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),

                // Padding(
                //   padding: const EdgeInsets.symmetric(horizontal: 12),
                //   child: Column(
                //     children: [
                //       Align(
                //         alignment: Alignment.centerLeft,
                //         child: Text(
                //           "Customers: ${customers.length}  |  Total: ₹${totalAmount.toStringAsFixed(0)}",
                //           style: const TextStyle(fontWeight: FontWeight.w600),
                //         ),
                //       ),
                //       const SizedBox(height: 10),
                //       SizedBox(
                //         width: double.infinity,
                //         child: ElevatedButton(
                //           onPressed: generateInvoices,
                //           style: ElevatedButton.styleFrom(
                //             padding: const EdgeInsets.symmetric(vertical: 14),
                //             shape: RoundedRectangleBorder(
                //               borderRadius: BorderRadius.circular(14),
                //             ),
                //           ),
                //           child: const Text(
                //             "Generate Invoices",
                //             style: TextStyle(fontWeight: FontWeight.w600),
                //           ),
                //         ),
                //       ),
                //     ],
                //   ),
                // ),
                // const SizedBox(height: 10),
                Expanded(
                  child: ListView.builder(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    itemCount: customers.length,
                    itemBuilder: (context, index) {
                      final c = customers[index] as Map;
                      return _customerCard(c);
                    },
                  ),
                ),
              ],
            ),
    );
  }
}
