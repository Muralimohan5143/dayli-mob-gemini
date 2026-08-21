import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:http/http.dart' as http;
import 'package:flutter/services.dart';
import '/config/api_config.dart';
import 'package:flutter/foundation.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:qr_flutter/qr_flutter.dart';

class SubInvoicesScreen extends StatefulWidget {
  final String? reportId;
  final String? startDate;
  final String? endDate;
  final String? subscriptionTypeId;

  const SubInvoicesScreen({
    super.key,
    this.reportId,
    this.startDate,
    this.endDate,
    this.subscriptionTypeId,
  });

  @override
  State<SubInvoicesScreen> createState() => _SubInvoicesScreenState();
}

class _SubInvoicesScreenState extends State<SubInvoicesScreen> {
  bool _isLoading = true;
  String? _error;
  List<dynamic> _rows = [];

  @override
  void initState() {
    super.initState();
    _loadInvoices();
  }

  Future<void> _showWebUpiPayment({
    required String upiUri,
    required dynamic attemptId,
    required double amount,
  }) async {
    if (!mounted) return;

    await showDialog(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: const Text('Pay with UPI'),
          content: SizedBox(
            width: 320,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'Amount: ₹${amount.toStringAsFixed(2)}',
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                  ),
                ),

                const SizedBox(height: 18),

                QrImageView(data: upiUri, size: 220),

                const SizedBox(height: 14),

                const Text(
                  'Scan this QR using GPay, PhonePe, Paytm or any UPI app.',
                  textAlign: TextAlign.center,
                ),

                const SizedBox(height: 18),

                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    onPressed: () async {
                      final uri = Uri.parse(upiUri);

                      try {
                        final launched = await launchUrl(
                          uri,
                          mode: LaunchMode.externalApplication,
                        );

                        if (!launched && mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text(
                                'Could not open a UPI app. Please scan the QR code instead.',
                              ),
                            ),
                          );
                        }
                      } catch (e) {
                        if (!mounted) return;

                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text(
                              'Could not open a UPI app. Please scan the QR code instead.',
                            ),
                          ),
                        );
                      }
                    },
                    icon: const Icon(Icons.open_in_new),
                    label: const Text('Open UPI App'),
                  ),
                ),

                const SizedBox(height: 8),

                Text(
                  'Payment attempt: $attemptId',
                  style: TextStyle(fontSize: 11, color: Colors.grey.shade600),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Close'),
            ),
          ],
        );
      },
    );
  }

  Future<void> _payNow(Map<String, dynamic> row) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final token = prefs.getString('auth_token');

      if (token == null || token.isEmpty) {
        throw Exception('Login required');
      }

      final invoiceId = row['id'];

      // 1. Create payment attempt in Laravel
      final response = await http.post(
        Uri.parse('$kApiBase/payments/upi/initiate'),
        headers: {
          'Accept': 'application/json',
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $token',
        },
        body: jsonEncode({'invoice_id': invoiceId}),
      );

      final body = jsonDecode(response.body);

      if (response.statusCode != 200 || body['ok'] != true) {
        throw Exception(body['message'] ?? 'Unable to initiate payment');
      }

      final upiUri = body['upi_uri']?.toString();

      if (upiUri == null || upiUri.isEmpty) {
        throw Exception('UPI payment link not received');
      }

      final attemptId = body['attempt_id'];

      // Web cannot use the Android MethodChannel.
      if (kIsWeb) {
        if (!mounted) return;

        await _showWebUpiPayment(
          upiUri: upiUri,
          attemptId: attemptId,
          amount: _toDouble(row['current_due']),
        );

        return;
      }

      // Android: open UPI app through native MethodChannel.
      const upiChannel = MethodChannel('dayli/upi');

      final result = await upiChannel.invokeMethod<dynamic>('startUpiPayment', {
        'upiUri': upiUri,
      });
      if (!mounted) return;

      // 3. Read result returned from GPay / PhonePe
      final resultMap = Map<String, dynamic>.from(result as Map);

      final resultCode = resultMap['resultCode'];
      final upiResponse = resultMap['response']?.toString() ?? '';

      debugPrint('UPI attempt ID: $attemptId');
      debugPrint('UPI resultCode: $resultCode');
      debugPrint('UPI response: $upiResponse');

      final normalized = upiResponse.toLowerCase();

      final isSuccess = normalized.contains('status=success');

      final isFailed =
          normalized.contains('status=failure') ||
          normalized.contains('status=failed');

      final isSubmitted =
          normalized.contains('status=submitted') ||
          normalized.contains('status=pending');

      final hasTransactionId =
          !normalized.contains('txnid=null') && normalized.contains('txnid=');

      String title;
      String message;
      IconData icon;
      Color color;

      // Android RESULT_CANCELED = 0.
      // Your GPay back-button test returned:
      // resultCode=0 + txnId=null + Status=Submitted.
      // So this must NOT be shown as successful/pending payment.
      if (resultCode == 0 && !hasTransactionId) {
        title = 'Payment Not Completed';
        message =
            'The payment was not completed. You can try again when you are ready.';
        icon = Icons.cancel_outlined;
        color = Colors.grey.shade700;
      } else if (isFailed) {
        title = 'Payment Failed';
        message = 'The payment could not be completed. Please try again.';
        icon = Icons.error_outline;
        color = Colors.red.shade700;
      } else if (isSuccess) {
        // Do NOT say "Payment Successful" yet.
        // Backend verification is still pending.
        title = 'Payment Submitted';
        message =
            'Your payment was submitted. We are confirming it before updating your invoice.';
        icon = Icons.hourglass_top;
        color = Colors.orange.shade700;
      } else if (isSubmitted) {
        title = 'Payment Processing';
        message =
            'Your payment is being processed. We will update your invoice after confirmation.';
        icon = Icons.schedule;
        color = Colors.orange.shade700;
      } else {
        title = 'Payment Not Confirmed';
        message =
            'We could not confirm the payment yet. Your invoice has not been changed.';
        icon = Icons.info_outline;
        color = Colors.orange.shade700;
      }

      if (!mounted) return;

      await showDialog(
        context: context,
        builder: (dialogContext) {
          return AlertDialog(
            title: Row(
              children: [
                Icon(icon, color: color, size: 28),
                const SizedBox(width: 10),
                Expanded(child: Text(title)),
              ],
            ),
            content: Text(
              message,
              style: const TextStyle(fontSize: 15, height: 1.4),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text('OK'),
              ),
            ],
          );
        },
      );
    } on PlatformException catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.message ?? 'Unable to open UPI app')),
      );
    } catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))),
      );
    }
  }

  Future<void> _loadInvoices() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });

    try {
      final prefs = await SharedPreferences.getInstance();
      final token = prefs.getString('auth_token');

      if (token == null || token.isEmpty) {
        setState(() {
          _error = 'Login required';
          _isLoading = false;
        });
        return;
      }

      final query = <String, String>{};

      if (widget.startDate != null && widget.startDate!.isNotEmpty) {
        query['start_date'] = widget.startDate!;
      }

      if (widget.endDate != null && widget.endDate!.isNotEmpty) {
        query['end_date'] = widget.endDate!;
      }

      if (widget.subscriptionTypeId != null &&
          widget.subscriptionTypeId!.isNotEmpty) {
        query['subscription_type_id'] = widget.subscriptionTypeId!;
      }

      final uri = Uri.parse(
        '$kApiBase/zone-manager/my-invoices',
      ).replace(queryParameters: query);

      final resp = await http.get(
        uri,
        headers: {
          'Accept': 'application/json',
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $token',
        },
      );

      if (resp.statusCode == 200) {
        final body = jsonDecode(resp.body) as Map<String, dynamic>;

        setState(() {
          _rows = (body['data'] as List?) ?? [];
          _isLoading = false;
        });
      } else {
        setState(() {
          _error = 'Failed to load invoices (${resp.statusCode})';
          _isLoading = false;
        });
      }
    } catch (e) {
      setState(() {
        _error = 'Failed to load invoices: $e';
        _isLoading = false;
      });
    }
  }

  double _toDouble(dynamic value) {
    if (value is num) {
      return value.toDouble();
    }

    return double.tryParse(value?.toString() ?? '0') ?? 0;
  }

  String _money(dynamic value) {
    final amount = _toDouble(value);
    return amount.toStringAsFixed(2);
  }

  String _monthLabel(dynamic dateValue) {
    if (dateValue == null) {
      return '-';
    }

    try {
      final dt = DateTime.parse(dateValue.toString());

      const months = [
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

      return '${months[dt.month - 1]}-${dt.year}';
    } catch (_) {
      return dateValue.toString();
    }
  }

  Widget _buildAmountRow(
    String label,
    dynamic value, {
    Color? labelColor,
    Color? valueColor,
    bool bold = false,
    double fontSize = 14,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: TextStyle(
                fontSize: fontSize,
                color: labelColor ?? Colors.black87,
                fontWeight: bold ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
          ),
          Text(
            '₹${_money(value)}',
            style: TextStyle(
              fontSize: fontSize,
              color: valueColor ?? Colors.black87,
              fontWeight: bold ? FontWeight.w800 : FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStatusChip(String status) {
    final normalized = status.trim().toLowerCase();

    Color backgroundColor;
    Color foregroundColor;
    String label;

    switch (normalized) {
      case 'paid':
        backgroundColor = Colors.green.shade50;
        foregroundColor = Colors.green.shade700;
        label = 'PAID';
        break;

      case 'partial':
        backgroundColor = Colors.orange.shade50;
        foregroundColor = Colors.orange.shade800;
        label = 'PARTIAL';
        break;

      case 'unpaid':
      default:
        backgroundColor = Colors.red.shade50;
        foregroundColor = Colors.red.shade700;
        label = 'UNPAID';
        break;
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: foregroundColor.withValues(alpha: 0.30)),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w800,
          color: foregroundColor,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Invoices')),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Text(_error!),
              ),
            )
          : _rows.isEmpty
          ? const Center(child: Text('No invoices found'))
          : RefreshIndicator(
              onRefresh: _loadInvoices,
              child: ListView.builder(
                padding: const EdgeInsets.all(16),
                itemCount: _rows.length,
                itemBuilder: (context, index) {
                  final row = _rows[index] as Map<String, dynamic>;

                  final invoiceTitle =
                      row['invoice_number'] != null &&
                          row['invoice_number'].toString().isNotEmpty
                      ? row['invoice_number'].toString()
                      : 'Invoice #${row['id']}';

                  final paymentStatus = (row['payment_status'] ?? 'unpaid')
                      .toString();

                  final currentDue = _toDouble(row['current_due']);

                  return Card(
                    margin: const EdgeInsets.only(bottom: 14),
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                      side: const BorderSide(color: Colors.black12),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          /*
                                   * HEADER
                                   */
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      row['billing_name'] ?? 'Customer',
                                      style: const TextStyle(
                                        fontSize: 18,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                    const SizedBox(height: 3),
                                    Text(
                                      invoiceTitle,
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: Colors.grey.shade600,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              _buildStatusChip(paymentStatus),
                            ],
                          ),

                          const SizedBox(height: 14),

                          /*
                                   * INVOICE DETAILS
                                   */
                          Row(
                            children: [
                              Icon(
                                Icons.calendar_month_outlined,
                                size: 17,
                                color: Colors.grey.shade600,
                              ),
                              const SizedBox(width: 7),
                              Text(
                                'Invoice: ${_monthLabel(row['invoice_date'])}',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),

                          const SizedBox(height: 6),

                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Icon(
                                Icons.date_range_outlined,
                                size: 17,
                                color: Colors.grey.shade600,
                              ),
                              const SizedBox(width: 7),
                              Expanded(
                                child: Text(
                                  '${row['order_start_date'] ?? '-'}  →  ${row['order_end_date'] ?? '-'}',
                                  style: TextStyle(color: Colors.grey.shade700),
                                ),
                              ),
                            ],
                          ),

                          const SizedBox(height: 16),

                          Divider(height: 1, color: Colors.grey.shade300),

                          const SizedBox(height: 12),

                          /*
                                   * BILL SUMMARY
                                   */
                          Text(
                            'Bill Summary',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: Colors.grey.shade700,
                            ),
                          ),

                          const SizedBox(height: 7),

                          // 1. PREVIOUS DUE
                          _buildAmountRow(
                            'Previous Due',
                            row['previous_due'],
                            valueColor: Colors.orange.shade800,
                          ),

                          // 2. MILK AMOUNT
                          _buildAmountRow('Milk Amount', row['subtotal']),

                          // 3. DELIVERY FEE
                          _buildAmountRow('Delivery Fee', row['delivery_fee']),

                          const Padding(
                            padding: EdgeInsets.symmetric(vertical: 7),
                            child: Divider(height: 1),
                          ),

                          // 4. TOTAL AMOUNT
                          _buildAmountRow(
                            'Total Amount',
                            row['grand_total'] ?? row['total'],
                            bold: true,
                            fontSize: 15,
                          ),

                          const SizedBox(height: 4),

                          // 5. AMOUNT PAID
                          _buildAmountRow(
                            'Amount Paid',
                            row['paid_amount'],
                            labelColor: Colors.green.shade700,
                            valueColor: Colors.green.shade700,
                            bold: true,
                          ),

                          const Padding(
                            padding: EdgeInsets.symmetric(vertical: 7),
                            child: Divider(height: 1),
                          ),

                          /*
                                   * 6. CURRENT DUE
                                   */
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 10,
                            ),
                            decoration: BoxDecoration(
                              color: currentDue > 0
                                  ? Colors.red.shade50
                                  : Colors.green.shade50,
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    currentDue > 0
                                        ? 'Current Due'
                                        : 'Amount Due',
                                    style: TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w800,
                                      color: currentDue > 0
                                          ? Colors.red.shade700
                                          : Colors.green.shade700,
                                    ),
                                  ),
                                ),
                                Text(
                                  '₹${_money(currentDue)}',
                                  style: TextStyle(
                                    fontSize: 17,
                                    fontWeight: FontWeight.w900,
                                    color: currentDue > 0
                                        ? Colors.red.shade700
                                        : Colors.green.shade700,
                                  ),
                                ),
                              ],
                            ),
                          ),

                          const SizedBox(height: 16),

                          /*
                                   * ACTIONS
                                   */
                          Row(
                            children: [
                              Expanded(
                                child: ElevatedButton(
                                  onPressed: currentDue <= 0
                                      ? null
                                      : () => _payNow(row),
                                  style: ElevatedButton.styleFrom(
                                    minimumSize: const Size(0, 46),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(24),
                                    ),
                                  ),
                                  child: Text(
                                    currentDue <= 0 ? 'Paid' : 'Pay Now',
                                  ),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: OutlinedButton(
                                  onPressed: () {
                                    Navigator.pop(context);
                                  },
                                  style: OutlinedButton.styleFrom(
                                    minimumSize: const Size(0, 46),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(24),
                                    ),
                                  ),
                                  child: const Text('Close'),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
    );
  }
}
