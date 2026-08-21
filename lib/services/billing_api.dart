import 'dart:convert';
import 'package:http/http.dart' as http;

class BillingApi {
  final String baseUrl; // ex: https://dayli.in/api
  final String token;

  BillingApi({required this.baseUrl, required this.token});

  Map<String, String> get _headers => {
    'Accept': 'application/json',
    'Content-Type': 'application/json',
    'Authorization': 'Bearer $token',
  };

  Future<List<Map<String, dynamic>>> searchCustomers(String query) async {
    final uri = Uri.parse(
      '$baseUrl/admin/billing/search',
    ).replace(queryParameters: {'query': query});
    final res = await http.get(uri, headers: _headers);
    if (res.statusCode >= 400)
      throw Exception('HTTP ${res.statusCode}: ${res.body}');
    final j = jsonDecode(res.body);
    final list = (j is List) ? j : (j['data'] ?? []);
    return (list as List).cast<Map<String, dynamic>>();
  }

  Future<Map<String, dynamic>> fetchUserUnpaid(dynamic userId) async {
    final uri = Uri.parse(
      '$baseUrl/admin/billing/user-unpaid',
    ).replace(queryParameters: {'user_id': '$userId'});
    final res = await http.get(uri, headers: _headers);
    if (res.statusCode >= 400)
      throw Exception('HTTP ${res.statusCode}: ${res.body}');
    final j = jsonDecode(res.body);
    return (j is Map<String, dynamic>) ? j : {};
  }

  Future<List<Map<String, dynamic>>> fetchUnpaidInvoices({
    required String month,
    String? search,
  }) async {
    final qp = <String, String>{'month': month};
    if (search != null) qp['search'] = search;

    final uri = Uri.parse(
      '$baseUrl/admin/billing/unpaid-invoices',
    ).replace(queryParameters: qp);
    final res = await http.get(uri, headers: _headers);
    if (res.statusCode >= 400)
      throw Exception('HTTP ${res.statusCode}: ${res.body}');
    final j = jsonDecode(res.body);
    final list = (j is List) ? j : (j['data'] ?? []);
    return (list as List).cast<Map<String, dynamic>>();
  }

  Future<void> collectPayment({
    required dynamic invoiceId,
    required double amount,
    required DateTime paymentDate,
    required String method,
    String? note,
  }) async {
    // NEW endpoint
    final uri = Uri.parse('$baseUrl/admin/billing/inward-payment');

    final body = {
      'invoice_id': invoiceId,
      'amount': amount,
      'payment_date':
          '${paymentDate.year.toString().padLeft(4, '0')}-${paymentDate.month.toString().padLeft(2, '0')}-${paymentDate.day.toString().padLeft(2, '0')}',
      'method': method,
      if (note != null && note.trim().isNotEmpty) 'note': note.trim(),
    };

    final res = await http.post(uri, headers: _headers, body: jsonEncode(body));
    if (res.statusCode >= 400) {
      throw Exception('HTTP ${res.statusCode}: ${res.body}');
    }
  }

  /// Automatic allocation across user's unpaid/partial invoices.
  /// Backend will split this amount across invoices (oldest-first).
  Future<void> collectPaymentAuto({
    required dynamic userId,
    required double amount,
    required DateTime paymentDate,
    required String method,
    String? note,
  }) async {
    final uri = Uri.parse('$baseUrl/admin/billing/inward-payment-auto');

    final body = {
      'user_id': userId,
      'amount': amount,
      'payment_date':
          '${paymentDate.year.toString().padLeft(4, '0')}-${paymentDate.month.toString().padLeft(2, '0')}-${paymentDate.day.toString().padLeft(2, '0')}',
      'method': method,
      if (note != null && note.trim().isNotEmpty) 'note': note.trim(),
    };

    final res = await http.post(uri, headers: _headers, body: jsonEncode(body));
    if (res.statusCode >= 400) {
      throw Exception('HTTP ${res.statusCode}: ${res.body}');
    }
  }

  /// Submit payment with explicit allocations (created from UI preview/manual).
  /// Backend should:
  /// 1) create inward_payments row (one row)
  /// 2) apply allocations to invoices (paid/partial)
  Future<void> collectPaymentWithAllocations({
    required dynamic userId,
    required double amount,
    required DateTime paymentDate,
    required String method,
    String? note,
    required List<Map<String, dynamic>> allocations,
  }) async {
    final uri = Uri.parse('$baseUrl/admin/billing/inward-payment-allocations');

    final body = {
      'user_id': userId,
      'amount': amount,
      'payment_date':
          '${paymentDate.year.toString().padLeft(4, '0')}-${paymentDate.month.toString().padLeft(2, '0')}-${paymentDate.day.toString().padLeft(2, '0')}',
      'method': method,
      if (note != null && note.trim().isNotEmpty) 'note': note.trim(),
      'allocations': allocations,
    };

    final res = await http.post(uri, headers: _headers, body: jsonEncode(body));
    if (res.statusCode >= 400) {
      throw Exception('HTTP ${res.statusCode}: ${res.body}');
    }
  }

  /// Zone Manager: fetch UPI payments waiting for manual verification.
  Future<List<Map<String, dynamic>>> fetchPendingUpiVerifications() async {
    final uri = Uri.parse('$baseUrl/admin/billing/upi-pending-verifications');

    final res = await http.get(uri, headers: _headers);

    if (res.statusCode >= 400) {
      throw Exception('HTTP ${res.statusCode}: ${res.body}');
    }

    final j = jsonDecode(res.body);

    final list = (j is List)
        ? j
        : (j is Map<String, dynamic> ? (j['data'] ?? []) : []);

    return (list as List)
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
  }

  /// Zone Manager manually verified the transaction in PhonePe/bank.
  Future<Map<String, dynamic>> approveUpiVerification(
    dynamic attemptId, {
    String? note,
  }) async {
    final uri = Uri.parse(
      '$baseUrl/admin/billing/upi-verifications/$attemptId/approve',
    );

    final body = <String, dynamic>{
      if (note != null && note.trim().isNotEmpty) 'note': note.trim(),
    };

    final res = await http.post(uri, headers: _headers, body: jsonEncode(body));

    final dynamic decoded = res.body.trim().isEmpty
        ? <String, dynamic>{}
        : jsonDecode(res.body);

    if (res.statusCode >= 400) {
      final message = decoded is Map
          ? (decoded['message'] ?? 'Approval failed').toString()
          : 'Approval failed';

      throw Exception(message);
    }

    return decoded is Map
        ? Map<String, dynamic>.from(decoded)
        : <String, dynamic>{};
  }

  /// Zone Manager checked the transaction and rejected it.
  Future<Map<String, dynamic>> rejectUpiVerification(
    dynamic attemptId, {
    String? note,
  }) async {
    final uri = Uri.parse(
      '$baseUrl/admin/billing/upi-verifications/$attemptId/reject',
    );

    final body = <String, dynamic>{
      if (note != null && note.trim().isNotEmpty) 'note': note.trim(),
    };

    final res = await http.post(uri, headers: _headers, body: jsonEncode(body));

    final dynamic decoded = res.body.trim().isEmpty
        ? <String, dynamic>{}
        : jsonDecode(res.body);

    if (res.statusCode >= 400) {
      final message = decoded is Map
          ? (decoded['message'] ?? 'Rejection failed').toString()
          : 'Rejection failed';

      throw Exception(message);
    }

    return decoded is Map
        ? Map<String, dynamic>.from(decoded)
        : <String, dynamic>{};
  }
}
