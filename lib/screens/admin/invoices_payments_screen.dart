import 'package:flutter/material.dart';
import '/services/billing_api.dart';

class InvoicesPaymentsScreen extends StatefulWidget {
  final String
  apiBaseUrl; // IMPORTANT: should be like https://dayli.in/api OR http://127.0.0.1:8000/api
  final String authToken;

  const InvoicesPaymentsScreen({
    super.key,
    required this.apiBaseUrl,
    required this.authToken,
  });

  @override
  State<InvoicesPaymentsScreen> createState() => _InvoicesPaymentsScreenState();
}

class _InvoicesPaymentsScreenState extends State<InvoicesPaymentsScreen> {
  BillingApi get _api =>
      BillingApi(baseUrl: widget.apiBaseUrl, token: widget.authToken);

  // UI state
  final TextEditingController _searchC = TextEditingController();
  final TextEditingController _amountC = TextEditingController();
  DateTime _receivedDate = DateTime.now();
  String _method = 'cash'; // cash|upi|card|bank|wallet|other

  // Allocation mode
  bool _manualAllocation = false;

  // Manual allocation amount controllers per invoice
  final Map<int, TextEditingController> _manualAmtControllers = {};

  bool _loadingSearch = false;
  bool _loadingUserUnpaid = false;
  bool _loadingUnpaidList = false;
  bool _postingPayment = false;

  // Top-level screen mode: 0 = Record Payment, 1 = Pending UPI
  int _paymentViewIndex = 0;

  bool _loadingPendingUpi = false;
  bool _processingUpiAction = false;
  List<Map<String, dynamic>> _pendingUpi = [];

  List<Map<String, dynamic>> _searchResults = [];

  Map<String, dynamic>? _selectedUser; // {id,name,phone,address...}
  Map<String, dynamic>? _userUnpaid; // {customer,summary,invoices}
  List<Map<String, dynamic>> _unpaidInvoices = [];

  dynamic _selectedInvoiceId; // chosen invoice for collect

  String _month = _yyyymm(DateTime.now()); // for unpaid invoices list
  final TextEditingController _unpaidSearchC = TextEditingController();

  @override
  void initState() {
    super.initState();
    _loadUnpaidInvoices();
    _loadPendingUpi();
  }

  @override
  void dispose() {
    _searchC.dispose();
    _amountC.dispose();
    _unpaidSearchC.dispose();
    for (final c in _manualAmtControllers.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _pickReceivedDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _receivedDate,
      firstDate: DateTime(2020, 1, 1),
      lastDate: DateTime(DateTime.now().year + 2, 12, 31),
    );
    if (picked == null) return;
    setState(() => _receivedDate = picked);
  }

  Future<void> _pickMonth() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: DateTime(now.year, now.month, 1),
      firstDate: DateTime(2020, 1, 1),
      lastDate: DateTime(now.year + 2, 12, 31),
      helpText: 'Select any date in month',
    );
    if (picked == null) return;
    setState(() => _month = _yyyymm(picked));
    await _loadUnpaidInvoices();
  }

  Future<void> _searchUsers() async {
    final q = _searchC.text.trim();
    if (q.isEmpty) {
      setState(() => _searchResults = []);
      return;
    }

    setState(() {
      _loadingSearch = true;
      _searchResults = [];
    });

    try {
      final res = await _api.searchCustomers(q);
      setState(() {
        _searchResults = res;
      });
    } catch (e) {
      _toast('Search failed: $e');
    } finally {
      setState(() => _loadingSearch = false);
    }
  }

  Future<void> _selectUser(Map<String, dynamic> u) async {
    setState(() {
      _selectedUser = u;
      _searchResults = [];
      _loadingUserUnpaid = true;
      _userUnpaid = null;
      _selectedInvoiceId = null;
      _amountC.text = '';
      _receivedDate = DateTime.now();
      _method = 'cash';
    });

    try {
      final data = await _api.fetchUserUnpaid(u['id']);
      final invoices = (data['invoices'] is List)
          ? (data['invoices'] as List).cast<Map<String, dynamic>>()
          : <Map<String, dynamic>>[];

      setState(() {
        _userUnpaid = data;
        if (invoices.isNotEmpty) {
          _selectedInvoiceId = invoices.first['id'];
          // final due = invoices.first['due_amount'];
          // _amountC.text = (due ?? '').toString();
        }
      });
    } catch (e) {
      _toast('Load unpaid failed: $e');
    } finally {
      setState(() => _loadingUserUnpaid = false);
    }
  }

  Future<void> _loadUnpaidInvoices() async {
    setState(() {
      _loadingUnpaidList = true;
      _unpaidInvoices = [];
    });

    try {
      final res = await _api.fetchUnpaidInvoices(
        month: _month,
        search: _unpaidSearchC.text.trim().isEmpty
            ? null
            : _unpaidSearchC.text.trim(),
      );
      setState(() => _unpaidInvoices = res);
    } catch (e) {
      _toast('Unpaid list failed: $e');
    } finally {
      setState(() => _loadingUnpaidList = false);
    }
  }

  // ✅ Allocation preview map: invoiceId -> allocatedAmount
  final Map<int, double> _allocPreview = {};
  Future<void> _confirmPayment() async {
    if (_selectedUser == null) {
      _toast('Select customer first');
      return;
    }
    if (_manualAllocation) {
      _toast('Manual allocation: use Submit in invoice card');
      return;
    }

    final amt = double.tryParse(_amountC.text.trim()) ?? 0;
    if (amt <= 0) {
      _toast('Enter amount');
      return;
    }

    setState(() => _postingPayment = true);

    try {
      await _api.collectPaymentAuto(
        userId: _selectedUser!['id'],
        amount: amt,
        paymentDate: _receivedDate,
        method: _method,
        note: null,
      );

      _toast('Payment saved');

      // refresh selected user unpaid + unpaid list
      await _selectUser(_selectedUser!);
      await _loadUnpaidInvoices();
    } catch (e) {
      _toast('Payment failed: $e');
    } finally {
      setState(() => _postingPayment = false);
    }
  }

  Future<void> _submitPayment() async {
    if (_selectedUser == null) {
      _toast('Select customer first');
      return;
    }

    double amt;

    // ✅ Manual mode: take total from per-invoice Pay amount fields
    if (_manualAllocation) {
      double sum = 0.0;
      for (final c in _manualAmtControllers.values) {
        sum += double.tryParse(c.text.trim()) ?? 0;
      }
      amt = sum;
    } else {
      amt = double.tryParse(_amountC.text.trim()) ?? 0;
    }

    if (amt <= 0) {
      _toast('Enter amount');
      return;
    }

    // Build allocations list (auto or manual)
    final invoices = (_userUnpaid is Map && _userUnpaid!['invoices'] is List)
        ? (_userUnpaid!['invoices'] as List).cast<Map<String, dynamic>>()
        : <Map<String, dynamic>>[];

    final allocations = <Map<String, dynamic>>[];

    if (_manualAllocation) {
      for (final inv in invoices) {
        final id = _toIntId(inv['id']);
        final c = _manualAmtControllers[id];
        final v = double.tryParse(c?.text.trim() ?? '') ?? 0;
        if (v > 0) allocations.add({'invoice_id': id, 'amount': v});
      }
    } else {
      _allocPreview.forEach((invoiceId, v) {
        if (v > 0) allocations.add({'invoice_id': invoiceId, 'amount': v});
      });
    }

    if (allocations.isEmpty) {
      _toast('Allocate first');
      return;
    }

    setState(() => _postingPayment = true);

    try {
      await _api.collectPaymentWithAllocations(
        userId: _selectedUser!['id'],
        amount: amt,
        paymentDate: _receivedDate,
        method: _method,
        note: null,
        allocations: allocations,
      );

      _toast('Payment saved');

      _allocPreview.clear(); // clear preview after submit
      await _selectUser(_selectedUser!);
      await _loadUnpaidInvoices();
    } catch (e) {
      _toast('Submit failed: $e');
    } finally {
      if (mounted) setState(() => _postingPayment = false);
    }
  }

  Future<void> _submitManualInvoice(int invoiceId) async {
    if (_selectedUser == null) {
      _toast('Select customer first');
      return;
    }
    final c = _manualAmtControllers[invoiceId];
    final amt = double.tryParse(c?.text.trim() ?? '') ?? 0;
    if (amt <= 0) {
      _toast('Enter amount');
      return;
    }

    setState(() => _postingPayment = true);
    try {
      await _api.collectPayment(
        invoiceId: invoiceId,
        amount: amt,
        paymentDate: _receivedDate,
        method: _method,
        note: null,
      );
      _toast('Payment saved');
      await _selectUser(_selectedUser!);
      await _loadUnpaidInvoices();
    } catch (e) {
      _toast('Payment failed: $e');
    } finally {
      if (mounted) setState(() => _postingPayment = false);
    }
  }

  Future<void> _submitAllAllocations() async {
    if (_selectedUser == null) {
      _toast('Select customer first');
      return;
    }

    if (_allocPreview.isEmpty) {
      _toast('Allocate amount first');
      return;
    }

    setState(() => _postingPayment = true);

    try {
      await _api.collectPaymentWithAllocations(
        userId: _selectedUser!['id'],
        amount: double.tryParse(_amountC.text) ?? 0,
        paymentDate: _receivedDate,
        method: _method,
        note: null,

        // ✅ IMPORTANT FIX (THIS LINE)
        allocations: _allocPreview.entries
            .where((e) => e.value > 0)
            .map((e) => {'invoice_id': e.key, 'amount': e.value})
            .toList(),
      );

      _toast('Payment saved');

      _allocPreview.clear();
      _amountC.clear();

      await _selectUser(_selectedUser!);
      await _loadUnpaidInvoices();
    } catch (e) {
      _toast('Submit failed: $e');
    } finally {
      if (mounted) setState(() => _postingPayment = false);
    }
  }

  Future<void> _loadPendingUpi() async {
    if (!mounted) return;

    setState(() {
      _loadingPendingUpi = true;
    });

    try {
      final rows = await _api.fetchPendingUpiVerifications();

      if (!mounted) return;

      setState(() {
        _pendingUpi = rows;
      });
    } catch (e) {
      _toast('Pending UPI load failed: $e');
    } finally {
      if (mounted) {
        setState(() {
          _loadingPendingUpi = false;
        });
      }
    }
  }

  Future<bool> _confirmUpiAction({
    required String title,
    required String message,
    required String confirmLabel,
    required Color confirmColor,
  }) async {
    final result = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: Text(title),
          content: Text(message),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: confirmColor),
              onPressed: () => Navigator.pop(dialogContext, true),
              child: Text(confirmLabel),
            ),
          ],
        );
      },
    );

    return result == true;
  }

  Future<void> _approveUpi(Map<String, dynamic> row) async {
    if (_processingUpiAction) return;

    final attemptId = row['attempt_id'];
    final amount = _toDouble(row['amount']);
    final customer = (row['customer_name'] ?? 'Customer').toString();
    final txnId = (row['upi_transaction_id'] ?? '').toString();

    final confirmed = await _confirmUpiAction(
      title: 'Verify & Approve Payment?',
      message:
          'Confirm only after checking the actual PhonePe / bank transaction.\\n\\n'
          'Customer: $customer\\n'
          'Amount: ₹${amount.toStringAsFixed(2)}\\n'
          'UPI Txn ID: ${txnId.isEmpty ? 'Not available' : txnId}',
      confirmLabel: 'Approve',
      confirmColor: Colors.green,
    );

    if (!confirmed || !mounted) return;

    setState(() {
      _processingUpiAction = true;
    });

    try {
      await _api.approveUpiVerification(
        attemptId,
        note: 'Manually verified by Zone Manager',
      );

      _toast('Payment verified and allocated');

      await _loadPendingUpi();

      if (_selectedUser != null) {
        await _selectUser(_selectedUser!);
      }

      await _loadUnpaidInvoices();
    } catch (e) {
      _toast('Approval failed: $e');
    } finally {
      if (mounted) {
        setState(() {
          _processingUpiAction = false;
        });
      }
    }
  }

  Future<void> _rejectUpi(Map<String, dynamic> row) async {
    if (_processingUpiAction) return;

    final attemptId = row['attempt_id'];
    final amount = _toDouble(row['amount']);
    final customer = (row['customer_name'] ?? 'Customer').toString();

    final confirmed = await _confirmUpiAction(
      title: 'Reject Payment?',
      message:
          'Reject only if the transaction is not found or does not match.\\n\\n'
          'Customer: $customer\\n'
          'Amount: ₹${amount.toStringAsFixed(2)}',
      confirmLabel: 'Reject',
      confirmColor: Colors.red,
    );

    if (!confirmed || !mounted) return;

    setState(() {
      _processingUpiAction = true;
    });

    try {
      await _api.rejectUpiVerification(
        attemptId,
        note: 'Rejected after manual verification',
      );

      _toast('Payment verification rejected');
      await _loadPendingUpi();
    } catch (e) {
      _toast('Reject failed: $e');
    } finally {
      if (mounted) {
        setState(() {
          _processingUpiAction = false;
        });
      }
    }
  }

  void _toast(String s) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(s)));
  }

  int _toIntId(dynamic v) =>
      (v is int) ? v : int.tryParse((v ?? '0').toString()) ?? 0;

  double _toDouble(dynamic v) =>
      (v is num) ? v.toDouble() : double.tryParse((v ?? '0').toString()) ?? 0.0;

  /// Subtotal rule:
  /// - payment_status = unpaid  => add grand_total
  /// - payment_status = partial => add unpaid_dues (fallback: due_amount)
  double _computeSubtotalAmount(List<Map<String, dynamic>> invoices) {
    double sum = 0.0;
    for (final inv in invoices) {
      final status = (inv['payment_status'] ?? inv['status'] ?? '')
          .toString()
          .toLowerCase();
      if (status == 'unpaid') {
        sum += _toDouble(
          inv['grand_total'] ?? inv['total'] ?? inv['amount'] ?? 0,
        );
      } else if (status == 'partial') {
        sum += _toDouble(
          inv['unpaid_dues'] ?? inv['due_amount'] ?? inv['due'] ?? 0,
        );
      }
    }
    return sum;
  }

  /// ✅ Allocate button should ONLY update UI preview (no API call)
  void _applyAutoPreview(List<Map<String, dynamic>> invoices) {
    final amt = double.tryParse(_amountC.text.trim()) ?? 0;
    if (amt <= 0) {
      _toast('Enter amount');
      return;
    }

    setState(() {
      _allocPreview.clear();

      // ✅ oldest first (invoice_date)
      final sorted = [...invoices];
      sorted.sort((a, b) {
        final ad = (a['invoice_date'] ?? '').toString();
        final bd = (b['invoice_date'] ?? '').toString();
        return ad.compareTo(bd); // yyyy-mm-dd sorts correctly
      });

      double remaining = amt;

      for (final inv in sorted) {
        if (remaining <= 0) break;

        final invId = _toIntId(inv['id']);
        final due = _toDouble(inv['due_amount']);

        if (due <= 0) continue;

        final alloc = remaining >= due ? due : remaining;
        _allocPreview[invId] = alloc;
        remaining -= alloc;
      }
    });

    _toast('Allocated (preview)');
  }

  // ✅ Manual allocate (per invoice) = UI preview only (no API call)
  // Replaces old allocation for that invoice (NOT add)
  void _applyManualPreviewForInvoice(int invId, double dueNum) {
    final c = _manualAmtControllers[invId];
    final v = double.tryParse(c?.text.trim() ?? '') ?? 0;

    if (v <= 0) {
      _toast('Enter amount');
      return;
    }
    if (v > dueNum) {
      _toast('Amount cannot exceed Due');
      return;
    }

    setState(() {
      _allocPreview[invId] = v; // ✅ replace old value
    });

    // optional
    // _toast('Allocated (preview)');
  }

  bool _hasAnyAllocation(List<Map<String, dynamic>> invoices) {
    if (_manualAllocation) {
      for (final inv in invoices) {
        final id = _toIntId(inv['id']);
        final c = _manualAmtControllers[id];
        final v = double.tryParse(c?.text.trim() ?? '') ?? 0;
        if (v > 0) return true;
      }
      return false;
    }
    return _allocPreview.values.any((v) => v > 0);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Payments received')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
            child: _paymentViewToggle(),
          ),
          Expanded(
            child: _paymentViewIndex == 0
                ? RefreshIndicator(
                    onRefresh: () async {
                      await _loadUnpaidInvoices();
                      if (_selectedUser != null) {
                        await _selectUser(_selectedUser!);
                      }
                    },
                    child: ListView(
                      physics: const AlwaysScrollableScrollPhysics(),
                      padding: const EdgeInsets.all(12),
                      children: [
                        _cardPaymentsReceived(),
                        const SizedBox(height: 12),
                        _cardUnpaidInvoices(),
                      ],
                    ),
                  )
                : RefreshIndicator(
                    onRefresh: _loadPendingUpi,
                    child: _buildPendingUpiView(),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _paymentViewToggle() {
    final pendingCount = _pendingUpi.length;

    return SegmentedButton<int>(
      segments: [
        const ButtonSegment<int>(
          value: 0,
          icon: Icon(Icons.receipt_long_outlined),
          label: Text('Record Payment'),
        ),
        ButtonSegment<int>(
          value: 1,
          icon: const Icon(Icons.verified_user_outlined),
          label: Text(
            pendingCount > 0 ? 'Pending UPI ($pendingCount)' : 'Pending UPI',
          ),
        ),
      ],
      selected: <int>{_paymentViewIndex},
      showSelectedIcon: false,
      onSelectionChanged: (selection) async {
        final value = selection.first;

        setState(() {
          _paymentViewIndex = value;
        });

        if (value == 1) {
          await _loadPendingUpi();
        }
      },
    );
  }

  Widget _buildPendingUpiView() {
    if (_loadingPendingUpi && _pendingUpi.isEmpty) {
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        children: const [
          SizedBox(height: 120),
          Center(child: CircularProgressIndicator()),
        ],
      );
    }

    if (_pendingUpi.isEmpty) {
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(16),
        children: [
          const SizedBox(height: 80),
          Icon(Icons.verified_outlined, size: 56, color: Colors.green.shade600),
          const SizedBox(height: 14),
          const Text(
            'No pending UPI payments',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 6),
          const Text(
            'Payments waiting for manual verification will appear here.',
            textAlign: TextAlign.center,
            style: TextStyle(color: Colors.black54),
          ),
        ],
      );
    }

    return ListView.separated(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.all(12),
      itemCount: _pendingUpi.length,
      separatorBuilder: (_, __) => const SizedBox(height: 12),
      itemBuilder: (context, index) {
        final row = _pendingUpi[index];

        final customerName = (row['customer_name'] ?? 'Customer').toString();
        final phone = (row['phone'] ?? '').toString();
        final invoiceNo = (row['invoice_number'] ?? 'Invoice').toString();
        final amount = _toDouble(row['amount']);
        final txnId = (row['upi_transaction_id'] ?? '').toString();
        final reference = (row['payment_reference'] ?? '').toString();
        final submittedAt = (row['submitted_at'] ?? '').toString();

        return Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            border: Border.all(color: Colors.orange.shade200),
            borderRadius: BorderRadius.circular(14),
            color: Colors.orange.shade50.withValues(alpha: 0.35),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          customerName,
                          style: const TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                        if (phone.isNotEmpty) ...[
                          const SizedBox(height: 3),
                          Text(
                            phone,
                            style: const TextStyle(color: Colors.black54),
                          ),
                        ],
                      ],
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.orange.shade100,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      'PENDING',
                      style: TextStyle(
                        color: Colors.orange.shade900,
                        fontSize: 11,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              _pendingUpiInfoRow('Invoice', invoiceNo),
              _pendingUpiInfoRow(
                'Amount',
                '₹${amount.toStringAsFixed(2)}',
                valueBold: true,
              ),
              _pendingUpiInfoRow(
                'UPI Txn ID',
                txnId.isEmpty ? 'Not available' : txnId,
              ),
              _pendingUpiInfoRow('Dayli Ref', reference),
              if (submittedAt.isNotEmpty)
                _pendingUpiInfoRow('Submitted', submittedAt),
              const SizedBox(height: 12),
              Text(
                'Check this transaction in the actual PhonePe / bank account before approving.',
                style: TextStyle(
                  color: Colors.orange.shade900,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _processingUpiAction
                          ? null
                          : () => _rejectUpi(row),
                      icon: const Icon(Icons.close),
                      label: const Text('Reject'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Colors.red.shade700,
                        side: BorderSide(color: Colors.red.shade300),
                        minimumSize: const Size(0, 46),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: ElevatedButton.icon(
                      onPressed: _processingUpiAction
                          ? null
                          : () => _approveUpi(row),
                      icon: const Icon(Icons.verified_outlined),
                      label: const Text('Verify & Approve'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.green.shade700,
                        foregroundColor: Colors.white,
                        minimumSize: const Size(0, 46),
                      ),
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

  Widget _pendingUpiInfoRow(
    String label,
    String value, {
    bool valueBold = false,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 7),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 92,
            child: Text(
              label,
              style: const TextStyle(color: Colors.black54, fontSize: 12),
            ),
          ),
          Expanded(
            child: SelectableText(
              value,
              style: TextStyle(
                fontWeight: valueBold ? FontWeight.w900 : FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _cardPaymentsReceived() {
    final customer = (_userUnpaid is Map && _userUnpaid!['customer'] is Map)
        ? _userUnpaid!['customer'] as Map
        : null;
    final summary = (_userUnpaid is Map && _userUnpaid!['summary'] is Map)
        ? _userUnpaid!['summary'] as Map
        : null;
    final invoices = (_userUnpaid is Map && _userUnpaid!['invoices'] is List)
        ? (_userUnpaid!['invoices'] as List).cast<Map<String, dynamic>>()
        : <Map<String, dynamic>>[];

    final subtotal = _computeSubtotalAmount(invoices);

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        border: Border.all(color: Colors.black12),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Payments received',
            style: TextStyle(fontWeight: FontWeight.w900, fontSize: 16),
          ),
          const SizedBox(height: 12),

          // Search box
          TextField(
            controller: _searchC,
            textInputAction: TextInputAction.search,
            onSubmitted: (_) => _searchUsers(),
            decoration: InputDecoration(
              hintText: 'Search phone or name',
              prefixIcon: const Icon(Icons.search),
              suffixIcon: _loadingSearch
                  ? const Padding(
                      padding: EdgeInsets.all(12),
                      child: SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    )
                  : IconButton(
                      icon: const Icon(Icons.arrow_forward),
                      onPressed: _searchUsers,
                    ),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
          ),

          if (_searchResults.isNotEmpty) ...[
            const SizedBox(height: 8),
            Container(
              decoration: BoxDecoration(
                border: Border.all(color: Colors.black12),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Column(
                children: _searchResults.take(8).map((u) {
                  final name = (u['name'] ?? '').toString();
                  final phone = (u['phone'] ?? '').toString();
                  return ListTile(
                    dense: true,
                    title: Text(name.isEmpty ? 'Customer' : name),
                    subtitle: Text(phone),
                    onTap: () => _selectUser(u),
                  );
                }).toList(),
              ),
            ),
          ],

          const SizedBox(height: 12),

          if (_loadingUserUnpaid)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 10),
              child: Center(child: CircularProgressIndicator()),
            ),

          if (!_loadingUserUnpaid &&
              _selectedUser != null &&
              customer != null) ...[
            _kv('Name', (customer['name'] ?? '').toString()),
            _kv('Phone', (customer['phone'] ?? '').toString()),
            _kv('Address', (customer['address'] ?? '').toString()),

            const SizedBox(height: 10),

            // Row 1: Method + Date
            Row(
              children: [
                Expanded(
                  child: DropdownButtonFormField<String>(
                    value: _method,
                    decoration: InputDecoration(
                      labelText: 'Method',
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    items: const [
                      DropdownMenuItem(value: 'cash', child: Text('Cash')),
                      DropdownMenuItem(value: 'upi', child: Text('UPI')),
                      DropdownMenuItem(value: 'card', child: Text('Card')),
                      DropdownMenuItem(value: 'bank', child: Text('Bank')),
                      DropdownMenuItem(value: 'wallet', child: Text('Wallet')),
                      DropdownMenuItem(value: 'other', child: Text('Other')),
                    ],
                    onChanged: (v) => setState(() => _method = v ?? 'cash'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: InkWell(
                    onTap: _pickReceivedDate,
                    child: InputDecorator(
                      decoration: InputDecoration(
                        labelText: 'Date',
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      child: Text(_ymd(_receivedDate)),
                    ),
                  ),
                ),
              ],
            ),

            const SizedBox(height: 10),

            // Row 2: Total amount + Amount
            Row(
              children: [
                Expanded(
                  child: InputDecorator(
                    decoration: InputDecoration(
                      labelText: 'Total amount',
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    child: Text('₹${subtotal.toStringAsFixed(0)}'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: TextField(
                    controller: _amountC,
                    keyboardType: TextInputType.number,
                    decoration: InputDecoration(
                      labelText: 'Received Amount',
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                  ),
                ),
              ],
            ),

            const SizedBox(height: 12),

            // SizedBox(
            //   width: double.infinity,
            //   child: ElevatedButton(
            //     onPressed: _postingPayment ? null : _confirmPayment,
            //     child: _postingPayment
            //         ? const SizedBox(
            //             width: 18,
            //             height: 18,
            //             child: CircularProgressIndicator(strokeWidth: 2),
            //           )
            //         : const Text('Confirm'),
            //   ),
            // ),
            if (invoices.isEmpty)
              const Text(
                'No unpaid invoices for this user',
                style: TextStyle(color: Colors.black54),
              )
            else ...[
              const SizedBox(height: 12),
              // Allocation mode segmented toggle (Automatic | Manual)
              _allocationModeToggle(),

              const SizedBox(height: 8),

              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  // ✅ Allocate = UI preview only (no DB write)
                  onPressed: (_postingPayment || _manualAllocation)
                      ? null
                      : () => _applyAutoPreview(invoices),
                  child: _postingPayment
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Text('Allocate'),
                ),
              ),

              // OLD (do not remove)
              // SizedBox(
              //   width: double.infinity,
              //   child: ElevatedButton(
              //     onPressed: (_postingPayment || _manualAllocation)
              //         ? null
              //         : _confirmPayment,
              //     child: _postingPayment
              //         ? const SizedBox(
              //             width: 18,
              //             height: 18,
              //             child: CircularProgressIndicator(strokeWidth: 2),
              //           )
              //         : const Text('allocate'),
              //   ),
              // ),
            ],
          ],
        ],
      ),
    );
  }

  Widget _cardUnpaidInvoices() {
    // invoices come from the selected user search (userUnpaid endpoint)
    final invoices = (_userUnpaid is Map && _userUnpaid!['invoices'] is List)
        ? (_userUnpaid!['invoices'] as List).cast<Map<String, dynamic>>()
        : <Map<String, dynamic>>[];

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        border: Border.all(color: Colors.black12),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Unpaid invoices',
            style: TextStyle(fontWeight: FontWeight.w900, fontSize: 16),
          ),
          const SizedBox(height: 12),

          if (_selectedUser == null)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 10),
              child: Text(
                'Search customer above to see invoice details',
                style: TextStyle(color: Colors.black54),
              ),
            )
          else if (_loadingUserUnpaid)
            const Center(
              child: Padding(
                padding: EdgeInsets.all(10),
                child: CircularProgressIndicator(),
              ),
            )
          else if (invoices.isEmpty)
            const Center(
              child: Padding(
                padding: EdgeInsets.only(top: 12),
                child: Text('No unpaid invoices found for this user'),
              ),
            )
          else
            ...invoices.map((inv) {
              final invoiceNo = (inv['invoice_no'] ?? inv['id']).toString();

              final invId = (inv['id'] is int)
                  ? (inv['id'] as int)
                  : int.tryParse((inv['id'] ?? '0').toString()) ?? 0;

              final dt = (inv['invoice_date'] ?? '').toString();
              final start = (inv['order_start_date'] ?? '').toString();
              final end = (inv['order_end_date'] ?? '').toString();
              final type = (inv['order_type'] ?? '').toString();

              final due = inv['due_amount'] ?? 0;
              final dueNum = _toDouble(due);

              final total = inv['grand_total'] ?? inv['total_amount'] ?? 0;
              final status = (inv['payment_status'] ?? '').toString();

              final previewAlloc = _allocPreview[invId] ?? 0.0;
              final remainingDue = (dueNum - previewAlloc).clamp(
                0.0,
                double.infinity,
              );

              // show status based on preview allocation (works for auto + manual)
              final statusToShow = (_allocPreview.containsKey(invId))
                  ? (previewAlloc >= dueNum
                        ? 'paid'
                        : (previewAlloc > 0 ? 'partial' : status))
                  : status;

              // Controller for manual allocation amount
              final manualC = _manualAmtControllers.putIfAbsent(
                invId,
                () => TextEditingController(),
              );

              return Container(
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  border: Border.all(color: Colors.black12),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            invoiceNo,
                            style: const TextStyle(fontWeight: FontWeight.w800),
                          ),
                        ),
                        _statusChip(statusToShow),
                      ],
                    ),

                    const SizedBox(height: 6),
                    Text(
                      'Invoice date: $dt',
                      style: const TextStyle(color: Colors.black54),
                    ),

                    const SizedBox(height: 4),
                    if (start.isNotEmpty || end.isNotEmpty)
                      Text(
                        'Period: $start → $end',
                        style: const TextStyle(color: Colors.black54),
                      ),

                    const SizedBox(height: 4),
                    if (type.isNotEmpty)
                      Text(
                        'Order type: $type',
                        style: const TextStyle(color: Colors.black54),
                      ),

                    const SizedBox(height: 12),

                    // Row 1: Grand total | Due
                    Row(
                      children: [
                        Expanded(child: _kvSmall('Grand total', '₹$total')),
                        const SizedBox(width: 18),
                        Expanded(
                          child: _kvSmall(
                            'Due',
                            '₹${remainingDue.toStringAsFixed(0)}',
                          ),
                        ),
                      ],
                    ),

                    const SizedBox(height: 12),

                    // Row 2: Pay amount | Allocate
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: TextField(
                            controller: manualC,
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: false,
                            ),
                            decoration: InputDecoration(
                              labelText: 'Pay amount',
                              helperText:
                                  'Max: ₹${remainingDue.toStringAsFixed(0)}',
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                            ),
                            onChanged: (_) => setState(() {}),
                          ),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: SizedBox(
                            height: 40,
                            child: OutlinedButton(
                              onPressed: (!_manualAllocation || _postingPayment)
                                  ? null
                                  : () => _applyManualPreviewForInvoice(
                                      invId,
                                      dueNum,
                                    ),
                              child: const Text('Allocate'),
                            ),
                          ),
                        ),
                      ],
                    ),

                    // if (allocatedNow > 0) ...[
                    //   const SizedBox(height: 6),
                    //   Row(
                    //     children: [
                    //       const Icon(
                    //         Icons.check_circle,
                    //         size: 16,
                    //         color: Colors.green,
                    //       ),
                    //       const SizedBox(width: 6),
                    //       Text(
                    //         'Allocated now: ₹$allocatedNow',
                    //         style: const TextStyle(
                    //           fontWeight: FontWeight.w700,
                    //           color: Colors.green,
                    //         ),
                    //       ),
                    //     ],
                    //   ),
                    // ],
                    const SizedBox(height: 6),
                    if (!_manualAllocation && previewAlloc > 0) ...[
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          const Icon(
                            Icons.check_circle,
                            size: 18,
                            color: Colors.green,
                          ),
                          const SizedBox(width: 8),
                          Text(
                            'Allocated now: ₹${previewAlloc.toStringAsFixed(0)}',
                            style: const TextStyle(
                              color: Colors.green,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Allocated (preview): ₹${previewAlloc.toStringAsFixed(0)}',
                        style: const TextStyle(color: Colors.grey),
                      ),
                    ],

                    const SizedBox(height: 10),
                    // if (_manualAllocation) ...[
                    //   TextField(
                    //     controller: manualC,
                    //     keyboardType: const TextInputType.numberWithOptions(
                    //       decimal: false,
                    //     ),
                    //     decoration: InputDecoration(
                    //       labelText: 'Pay amount',
                    //       helperText:
                    //           'Max: ₹${remainingDue.toStringAsFixed(0)}',
                    //       border: OutlineInputBorder(
                    //         borderRadius: BorderRadius.circular(12),
                    //       ),
                    //     ),
                    //     onChanged: (_) =>
                    //         setState(() {}), // ✅ refresh Submit enable/disable
                    //   ),
                    // ],
                  ],
                ),
              );
            }).toList(),

          const SizedBox(height: 12),

          SizedBox(
            width: double.infinity,
            child: ElevatedButton(
              onPressed: (_postingPayment || !_hasAnyAllocation(invoices))
                  ? null
                  : _submitPayment,

              child: _postingPayment
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Text('Submit'),
            ),
          ),

          const SizedBox(height: 10),

          // SizedBox(
          //   width: double.infinity,
          //   child: ElevatedButton(
          //     onPressed: (_postingPayment || !_hasAnyAllocation(invoices))
          //         ? null
          //         : () {
          //             // ✅ Submit should create inward_payments row (backend call will come here)
          //             _toast('Submit clicked'); // TEMP
          //           },
          //     child: _postingPayment
          //         ? const SizedBox(
          //             width: 18,
          //             height: 18,
          //             child: CircularProgressIndicator(strokeWidth: 2),
          //           )
          //         : const Text('Submit'),
          //   ),
          // ),
        ],
      ),
    );
  }

  // Segmented toggle like the design you shared (Automatic | Manual)
  Widget _allocationModeToggle() {
    const green = Color(0xFF00E676);
    const bg = Color(0xFF2F2F2F);

    Widget seg({
      required String label,
      required bool selected,
      required VoidCallback onTap,
      required bool isLeft,
      required bool isRight,
    }) {
      return Expanded(
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.horizontal(
            left: isLeft ? const Radius.circular(999) : Radius.zero,
            right: isRight ? const Radius.circular(999) : Radius.zero,
          ),
          child: Container(
            height: 46,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: selected
                  ? const Color.fromARGB(255, 241, 99, 4) // orange
                  : const Color.fromARGB(255, 248, 246, 246), // dark bg
              borderRadius: BorderRadius.horizontal(
                left: isLeft ? const Radius.circular(999) : Radius.zero,
                right: isRight ? const Radius.circular(999) : Radius.zero,
              ),
            ),
            child: Text(
              label,
              style: TextStyle(
                fontWeight: FontWeight.w800,
                fontSize: 16,
                color: selected
                    ? Colors
                          .white // ✅ selected = white text
                    : const Color.fromARGB(255, 218, 108, 5), // orange text
              ),
            ),
          ),
        ),
      );
    }

    // In app: _manualAllocation == false => Automatic, true => Manual
    final isAuto = !_manualAllocation;
    return Container(
      height: 50,
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
          color: const Color.fromARGB(255, 231, 134, 8),
          width: 0,
        ),
      ),
      child: Row(
        children: [
          seg(
            label: 'Automatic allocation',
            selected: isAuto,
            isLeft: true,
            isRight: false,
            onTap: () {
              setState(() {
                _manualAllocation = false;

                // optional: manual inputs clear (if you maintain any)
                // _manualAlloc.clear();

                // auto mode lo preview start fresh
                _allocPreview.clear();
              });
            },
          ),
          seg(
            label: 'Manual allocation',
            selected: !isAuto,
            isLeft: false,
            isRight: true,
            onTap: () {
              setState(() {
                _manualAllocation = true;

                // ✅ clear auto-allocation preview
                _allocPreview.clear();
              });
            },
          ),
        ],
      ),
    );
  }

  Widget _statusChip(String status) {
    final s = status.toLowerCase().trim();
    String label = status.isEmpty ? 'unpaid' : status;
    if (s == 'unpaid') label = 'UNPAID';
    if (s == 'partial') label = 'PARTIAL';
    if (s == 'paid') label = 'PAID';

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        border: Border.all(color: Colors.black26),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
      ),
    );
  }

  Widget _kv(String k, String v) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        children: [
          SizedBox(
            width: 90,
            child: Text(k, style: const TextStyle(color: Colors.black54)),
          ),
          Expanded(child: Text(v)),
        ],
      ),
    );
  }

  Widget _kvSmall(String k, String v) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(k, style: const TextStyle(color: Colors.black54, fontSize: 12)),
        const SizedBox(height: 4),
        Text(v, style: const TextStyle(fontWeight: FontWeight.w800)),
      ],
    );
  }

  Widget _miniBox(String title, String value) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        border: Border.all(color: Colors.black12),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(color: Colors.black54, fontSize: 12),
          ),
          const SizedBox(height: 6),
          Text(value, style: const TextStyle(fontWeight: FontWeight.w800)),
        ],
      ),
    );
  }

  static String _yyyymm(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}';
  static String _ymd(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
}
