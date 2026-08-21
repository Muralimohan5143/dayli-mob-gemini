import 'dart:async';
import 'package:flutter/material.dart';
import '/screens/tabs/models/work_task.dart';
import '/services/my_work_api.dart';
import '/screens/admin/invoices_payments_screen.dart';

// part '/screens/admin/my_deliveries_view.dart';
part 'package:dayli/screens/admin/my_supplies_view.dart';

class TabMySupplies extends StatefulWidget {
  final String apiBaseUrl;
  final String authToken;
  // ✅ ADD
  final MyWorkApi? apiOverride;

  const TabMySupplies({
    super.key,
    required this.apiBaseUrl,
    required this.authToken,
    this.apiOverride, // ✅ ADD
  });

  @override
  State<TabMySupplies> createState() => _TabMySuppliesState();
}

class _TabMySuppliesState extends State<TabMySupplies>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;

  late final MyWorkApi _api;

  List<dynamic> _subscriptionTypes = [];
  bool _loadingTypes = true;
  int? _selectedSubscriptionTypeId;
  String? _roleSlug;
  bool _roleLoading = true;
  String? _deliveryType; // 'milk' or 'vegetables'
  int? _zoneId;
  String? _error;

  bool _isDateView = false; // ✅ true when viewing pending/delivered date orders

  bool _showLeftMenu = false;
  bool _showDeliveryTypesInMenu =
      false; // show types only after tapping "My deliveries"

  void _toggleLeftMenu() {
    setState(() => _showLeftMenu = !_showLeftMenu);
  }

  void _closeLeftMenu() {
    if (_showLeftMenu) setState(() => _showLeftMenu = false);
  }

  void _openInvoicesPayments() {
    _closeLeftMenu();
    // UI placeholder: create a proper screen later.
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Invoices & Payments (coming soon)')),
    );
  }

  // cache futures so tab switch doesn't refetch every time unless refreshed
  Future<List<dynamic>>? _todayOrdersF;
  Future<List<dynamic>>? _pendingOrdersF;
  Future<List<dynamic>>? _completedOrdersF;

  Future<_WorkSummary>? _summaryF; // ✅ dashboard summary

  // ✅ Date filters (picked from modal)
  String? _pendingSelectedDate; // yyyy-mm-dd
  String? _doneSelectedDate; // yyyy-mm-dd

  // ✅ Date options for modal
  List<String> _pendingDateOptions = const [];
  List<String> _doneDateOptions = const [];

  late Future<List<dynamic>> _todayFuture;
  @override
  void initState() {
    super.initState();

    _api =
        widget.apiOverride ??
        MyWorkApi(
          apiBaseUrl: widget.apiBaseUrl,
          authToken: widget.authToken,
          module: 'my-supplies',
        );

    _tabController = TabController(length: 3, vsync: this);

    _loadRoleAndData();
    _loadSubscriptionTypes();

    // ✅ Open old-style left menu AFTER first frame
    WidgetsBinding.instance.addPostFrameCallback((_) {
      setState(() {
        // _showLeftMenu = true;
      });
    });
  }

  Future<void> _loadSubscriptionTypes() async {
    if (!mounted) return;
    setState(() => _loadingTypes = true);

    try {
      final list = await _api.fetchMyWorkSubscriptionTypes();

      if (!mounted) return;
      setState(() {
        _subscriptionTypes = list;
        _error = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _subscriptionTypes = [];
        _error = e.toString();
      });
    } finally {
      if (!mounted) return;
      setState(() => _loadingTypes = false);
    }
  }

  Future<void> _loadRoleAndData() async {
    setState(() => _roleLoading = true);

    try {
      final me = await _api.fetchMe();

      String? role;
      final services = (me['user_services'] is List)
          ? (me['user_services'] as List)
          : <dynamic>[];

      final hasApprovedVendor = services.any((s) {
        if (s is! Map) return false;

        final roleName = (s['role_name'] ?? '').toString();
        final status = (s['status'] ?? '').toString().toLowerCase();

        return roleName == 'vendor' && status == 'approved';
      });

      if (hasApprovedVendor) {
        role = 'vendor';
      } else {
        final r = me['role'] ?? me['role_slug'] ?? me['primary_role'];
        if (r != null) {
          role = r.toString();
        } else {
          final roles = me['roles'];
          if (roles is List && roles.isNotEmpty) {
            role = roles.first.toString();
          }
        }
      }

      final zoneIdRaw = me['zone_id'];

      setState(() {
        _roleSlug = role;
        _zoneId = (zoneIdRaw is int)
            ? zoneIdRaw
            : int.tryParse(zoneIdRaw?.toString() ?? '');
        _roleLoading = false;
        _error = null;
      });

      if (hasApprovedVendor) {
        setState(() {
          _subscriptionTypes = List<dynamic>.from(_subscriptionTypes);
        });
      }

      if (role != null && (_isDeliveryBoy(role) || _isVendor(role))) {
        _refreshAll();
      }
    } catch (e) {
      setState(() {
        _roleLoading = false;
        _error = e.toString();
      });
    }
  }

  bool _isDeliveryBoy(String? slug) {
    if (slug == null) return false;
    return slug == 'workman-delivery-boy' ||
        slug.startsWith(
          'workman-delivery-boy-',
        ); // milk/grocery/puja-items etc.
  }

  bool _isVendor(String? slug) {
    if (slug == null) return false;
    return slug == 'vendor' || slug.startsWith('vendor-');
  }

  void _selectDeliveryType(String type) {
    final want = type.toLowerCase();

    int? id;

    for (final e in _subscriptionTypes) {
      if (e is Map) {
        final name = (e['name'] ?? '').toString().toLowerCase();

        final isMilk = want == 'milk' && name.contains('milk');
        final isVeg =
            (want == 'vegetables') &&
            (name.contains('veg') || name.contains('vegetable'));

        if (isMilk || isVeg) {
          final raw = e['id'];
          id = (raw is int) ? raw : int.tryParse(raw?.toString() ?? '');
          break;
        }
      }
    }

    if (want == 'milk') {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _openMilkDairyFullScreenModal();
      });
      return; // ✅ don’t load today before modal
    }

    setState(() {
      _deliveryType = want;
      _selectedSubscriptionTypeId = id;
      _showLeftMenu = false;
      _tabController.index = 0;
    });

    _refreshAll(); // now it won’t early-return
  }

  Future<void> _loadDeliveryDateOptions() async {
    if (_selectedSubscriptionTypeId == null) return;

    try {
      final res = await _api.fetchDeliveryDateOptions(
        subscriptionTypeId: _selectedSubscriptionTypeId!,
      );

      // ✅ support both direct and wrapped responses
      final root = (res['data'] is Map) ? (res['data'] as Map) : res;

      final pending = (root['pending_dates'] is List)
          ? (root['pending_dates'] as List)
          : const [];
      final done = (root['done_dates'] is List)
          ? (root['done_dates'] as List)
          : const [];

      if (!mounted) return;

      setState(() {
        _pendingDateOptions = pending.map((e) => e.toString()).toList();
        _doneDateOptions = done.map((e) => e.toString()).toList();
      });

      // ✅ quick debug (remove later)
      // ignore: avoid_print
      print(
        'pending_dates=${_pendingDateOptions.length}, done_dates=${_doneDateOptions.length}',
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _pendingDateOptions = const [];
        _doneDateOptions = const [];
      });

      // ignore: avoid_print
      print('fetchDeliveryDateOptions error: $e');
    }
  }

  void _refreshAll() {
    if (_selectedSubscriptionTypeId == null) return;

    setState(() {
      _todayOrdersF = _api.fetchOrders(
        subscriptionTypeId: _selectedSubscriptionTypeId!,
        status: 'today',
      );

      _pendingOrdersF = _api.fetchOrders(
        subscriptionTypeId: _selectedSubscriptionTypeId!,
        status: 'pending',
        deliveryDate: _pendingSelectedDate,
      );

      _completedOrdersF = _api.fetchOrders(
        subscriptionTypeId: _selectedSubscriptionTypeId!,
        status: 'completed',
        deliveryDate: _doneSelectedDate,
      );

      _summaryF = _buildSummaryFuture();
    });
  }

  Future<void> _openMilkDairyFullScreenModal() async {
    // Ensure date options are loaded (pending/done distinct delivery_date lists)
    await _loadDeliveryDateOptions();

    // Default selections
    String? selPending = _pendingDateOptions.isNotEmpty
        ? _pendingDateOptions.first
        : null;
    String? selDone = _doneDateOptions.isNotEmpty
        ? _doneDateOptions.first
        : null;

    final result = await showDialog<String>(
      context: context,
      barrierDismissible: true,
      builder: (_) {
        return Dialog.fullscreen(
          child: StatefulBuilder(
            builder: (context, setLocal) {
              return Scaffold(
                appBar: AppBar(
                  title: const Text('Milk & Dairy'),
                  leading: IconButton(
                    icon: const Icon(Icons.close),
                    onPressed: () => Navigator.pop(context, 'close'),
                  ),
                ),
                body: SingleChildScrollView(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    children: [
                      // ✅ Card 1: Update Pending (loads Pending tab list for selected date)
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          border: Border.all(color: Colors.black12),
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'Update Pending Delivery Date',
                              style: TextStyle(
                                fontWeight: FontWeight.w700,
                                fontSize: 16,
                              ),
                            ),
                            const SizedBox(height: 10),
                            DropdownButtonFormField<String>(
                              value: _pendingDateOptions.isEmpty
                                  ? null
                                  : selPending,
                              items: _pendingDateOptions.isEmpty
                                  ? [
                                      const DropdownMenuItem<String>(
                                        value: null,
                                        enabled: false,
                                        child: Text('No pending dates'),
                                      ),
                                    ]
                                  : _pendingDateOptions
                                        .map(
                                          (d) => DropdownMenuItem(
                                            value: d,
                                            child: Text(_fmtDate(d)),
                                          ),
                                        )
                                        .toList(),

                              onChanged: (v) {
                                setLocal(() => selPending = v);
                              },
                              decoration: const InputDecoration(
                                labelText: 'Pending dates',
                                border: OutlineInputBorder(),
                                isDense: true,
                              ),
                            ),
                            const SizedBox(height: 12),
                            SizedBox(
                              width: double.infinity,
                              height: 46,
                              child: ElevatedButton(
                                onPressed: selPending == null
                                    ? null
                                    : () async {
                                        // ✅ 1) Close modal
                                        Navigator.pop(context, 'open_pending');

                                        // ✅ 2) Switch to Pending tab + load list for selected date
                                        setState(() {
                                          _pendingSelectedDate = selPending;
                                          _tabController.index = 1;

                                          _todayOrdersF =
                                              null; // ✅ ADD THIS LINE

                                          _pendingOrdersF = _api.fetchOrders(
                                            subscriptionTypeId:
                                                _selectedSubscriptionTypeId!,
                                            status: 'pending',
                                            deliveryDate: _pendingSelectedDate,
                                          );

                                          _summaryF = _buildSummaryFuture();
                                          _isDateView = true; // ✅ ADD THIS
                                        });
                                      },
                                child: const Text('Open Pending'),
                              ),
                            ),
                          ],
                        ),
                      ),

                      const SizedBox(height: 18),

                      // ✅ Card 2: Edit Delivery (loads Completed tab list for selected date)
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          border: Border.all(color: Colors.black12),
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'Edit Delivery Date',
                              style: TextStyle(
                                fontWeight: FontWeight.w700,
                                fontSize: 16,
                              ),
                            ),
                            const SizedBox(height: 10),
                            DropdownButtonFormField<String>(
                              value: selDone,
                              items: _doneDateOptions
                                  .map(
                                    (d) => DropdownMenuItem(
                                      value: d,
                                      child: Text(_fmtDate(d)),
                                    ),
                                  )
                                  .toList(),
                              onChanged: (v) {
                                setLocal(() => selDone = v);
                              },
                              decoration: const InputDecoration(
                                labelText: 'Delivered dates',
                                border: OutlineInputBorder(),
                                isDense: true,
                              ),
                            ),
                            const SizedBox(height: 12),
                            SizedBox(
                              width: double.infinity,
                              height: 46,
                              child: OutlinedButton(
                                onPressed: selDone == null
                                    ? null
                                    : () async {
                                        Navigator.pop(
                                          context,
                                          'open_delivered',
                                        );

                                        setState(() {
                                          _doneSelectedDate = selDone;
                                          _tabController.index = 2;

                                          _todayOrdersF =
                                              null; // ✅ ADD THIS LINE

                                          _completedOrdersF = _api.fetchOrders(
                                            subscriptionTypeId:
                                                _selectedSubscriptionTypeId!,
                                            status: 'completed',
                                            deliveryDate: _doneSelectedDate,
                                          );

                                          _summaryF = _buildSummaryFuture();
                                          _isDateView = true; // ✅ ADD THIS
                                        });
                                      },
                                child: const Text('Open Delivered'),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        );
      },
    );
    if (!mounted) return;

    if (result == null || result == 'close') {
      setState(() {
        _isDateView = false;

        // ✅ go to dashboard mode
        _selectedSubscriptionTypeId = null;
        _deliveryType = null;
        _tabController.index = 0;

        // ✅ clear lists so orders list won't show
        _todayOrdersF = null;
        _pendingOrdersF = null;
        _completedOrdersF = null;
        _summaryF = null;

        _pendingSelectedDate = null;
        _doneSelectedDate = null;

        // ✅ open left menu + expand My deliveries
        _showLeftMenu = true;
        _showDeliveryTypesInMenu = true;
      });
    }
  }

  String _fmtDate(String iso) {
    // iso: yyyy-mm-dd
    final parts = iso.split('-');
    if (parts.length != 3) return iso;
    final y = int.tryParse(parts[0]) ?? 0;
    final m = int.tryParse(parts[1]) ?? 0;
    final d = int.tryParse(parts[2]) ?? 0;
    if (y == 0 || m == 0 || d == 0) return iso;
    return '$d ${_monthShort(m)} $y';
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const bg = Color(0xFFF8F5F0);

    if (_roleLoading) {
      return const Scaffold(
        backgroundColor: bg,
        body: Center(child: CircularProgressIndicator()),
      );
    }

    // if (_deliveryType == null) {
    //   return _buildDeliveryChooser();
    // }

    // ✅ If NOT delivery boy -> show message
    if (!_isVendor(_roleSlug)) {
      return Scaffold(
        backgroundColor: bg,
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Text(
              'My Supplies is available only for Vendor accounts.\n\nCurrent role: ${_roleSlug ?? "unknown"}',
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 15),
            ),
          ),
        ),
      );
    }

    // ✅ If delivery boy and type not chosen yet -> show dashboard mockup UI (inside Scaffold body)

    return Scaffold(
      backgroundColor: bg,

      appBar: AppBar(
        title: Text(
          _selectedSubscriptionTypeId == null
              ? (_isVendor(_roleSlug) ? 'My Supplies' : 'My Supplies')
              : _subscriptionTypes.firstWhere(
                  (e) => e['id'] == _selectedSubscriptionTypeId,
                  orElse: () => {'name': 'Delivery'},
                )['name'],
        ),

        backgroundColor: bg,
        elevation: 0,

        leading: IconButton(
          icon: Icon(_isDateView ? Icons.arrow_back : Icons.menu),
          onPressed: () {
            if (_isDateView) {
              // 🔙 Go back to Update Pending / Edit Date modal
              setState(() {
                _isDateView = false;
              });
              _openMilkDairyFullScreenModal();
            } else {
              setState(() {
                _showLeftMenu = !_showLeftMenu;
              });
            }
          },
        ),

        //changes done by kiran
        actions: [
          IconButton(onPressed: _refreshAll, icon: const Icon(Icons.refresh)),
        ],
      ),

      body: Stack(
        children: [
          // ✅ Show dashboard mockup UI first. After selecting type, show deliveries.
          if (_selectedSubscriptionTypeId == null)
            _buildMyWorkEmptyDashboard()
          else
            _buildSelectedTypeContent(), // <-- your existing orders UI (header + tabs)
          // ✅ when menu open: clicking outside closes it
          if (_showLeftMenu)
            Positioned.fill(
              child: GestureDetector(
                onTap: () => setState(() => _showLeftMenu = false),
                child: Container(color: Colors.transparent),
              ),
            ),

          // ✅ menu card (same look like your old UI)
          AnimatedPositioned(
            duration: const Duration(milliseconds: 160),
            curve: Curves.easeOut,
            left: _showLeftMenu ? 12 : -260,
            top: 12,
            child: Material(
              elevation: 4,
              borderRadius: BorderRadius.circular(10),
              child: Container(
                width: 240,
                decoration: BoxDecoration(
                  color: const Color(0xFFF8EEE8),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    InkWell(
                      onTap: () {
                        setState(() {
                          _showDeliveryTypesInMenu = !_showDeliveryTypesInMenu;
                        });
                      },
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 12,
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                _isVendor(_roleSlug)
                                    ? 'My supplies'
                                    : 'My deliveries',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                  color: Colors.black54,
                                ),
                              ),
                            ),

                            Icon(
                              _showDeliveryTypesInMenu
                                  ? Icons.keyboard_arrow_up
                                  : Icons.keyboard_arrow_down,
                              color: Colors.black45,
                            ),
                          ],
                        ),
                      ),
                    ),
                    const Divider(height: 1),

                    // ✅ product types list
                    if (_showDeliveryTypesInMenu) ...[
                      ..._subscriptionTypes.map((e) {
                        final id = e['id'];
                        final name = (e['name'] ?? 'Delivery').toString();
                        final selected = _selectedSubscriptionTypeId == id;

                        return InkWell(
                          onTap: () async {
                            final lower = name.toLowerCase();
                            final isMilk = lower.contains('milk');

                            setState(() {
                              _selectedSubscriptionTypeId = id;
                              _showLeftMenu = false;

                              // reset everything first
                              _todayOrdersF = null;
                              _pendingOrdersF = null;
                              _completedOrdersF = null;

                              _pendingSelectedDate = null;
                              _doneSelectedDate = null;

                              // don’t force today tab if milk (modal will decide)
                              _tabController.index = 0;
                              _summaryF = null;
                            });

                            if (isMilk) {
                              // ✅ OPEN MODAL FIRST (do NOT load today here)
                              await _openMilkDairyFullScreenModal();

                              // ✅ If user closes modal without choosing, then load today default
                              if (!mounted) return;
                              if (_tabController.index == 0 &&
                                  _todayOrdersF == null) {
                                setState(() {
                                  _todayOrdersF = _api.fetchOrders(
                                    subscriptionTypeId: id,
                                    status: 'today',
                                  );
                                  _summaryF = _buildSummaryFuture();
                                });
                              }
                              return;
                            }

                            // ✅ Non-milk types: _refreshAll loads each list once.
                            _refreshAll();
                          },

                          child: Container(
                            color: selected
                                ? Colors.black.withOpacity(0.06)
                                : Colors.transparent,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 14,
                            ),
                            child: Text(
                              name,
                              style: TextStyle(
                                fontWeight: selected
                                    ? FontWeight.w700
                                    : FontWeight.w500,
                              ),
                            ),
                          ),
                        );
                      }).toList(),
                    ],
                    const Divider(height: 1),

                    InkWell(
                      onTap: () {
                        setState(() {
                          _showLeftMenu = false; // close menu
                        });

                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => InvoicesPaymentsScreen(
                              apiBaseUrl: widget.apiBaseUrl,
                              authToken: widget.authToken,
                            ),
                          ),
                        );
                      },
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 14,
                        ),
                        child: Row(
                          children: [
                            const Icon(
                              Icons.receipt_long_outlined,
                              size: 18,
                              color: Colors.black54,
                            ),
                            const SizedBox(width: 10),
                            const Expanded(
                              child: Text(
                                'Payments received',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(fontWeight: FontWeight.w600),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  // Widget _buildDeliveryChooser() {
  //   return Scaffold(
  //     backgroundColor: const Color(0xFFF8F5F0),
  //     appBar: AppBar(
  //       title: const Text('My Supplies'),
  //       backgroundColor: const Color(0xFFF8F5F0),
  //       elevation: 0,
  //       leading: IconButton(
  //         icon: const Icon(Icons.menu),
  //         onPressed: () => setState(() => _showLeftMenu = !_showLeftMenu),
  //       ),
  //     ),
  //     body: Stack(
  //       children: [
  //         const SizedBox.expand(),

  //         if (_showLeftMenu)
  //           Positioned.fill(
  //             child: GestureDetector(
  //               onTap: () => setState(() => _showLeftMenu = false),
  //               child: Container(color: Colors.transparent),
  //             ),
  //           ),

  //         AnimatedPositioned(
  //           duration: const Duration(milliseconds: 160),
  //           curve: Curves.easeOut,
  //           left: _showLeftMenu ? 12 : -260,
  //           top: 12,
  //           child: Material(
  //             elevation: 4,
  //             borderRadius: BorderRadius.circular(10),
  //             child: Container(
  //               width: 240,
  //               decoration: BoxDecoration(
  //                 color: const Color(0xFFF8EEE8),
  //                 borderRadius: BorderRadius.circular(10),
  //               ),
  //               child: Column(
  //                 mainAxisSize: MainAxisSize.min,
  //                 crossAxisAlignment: CrossAxisAlignment.stretch,
  //                 children: [
  //                   const Padding(
  //                     padding: EdgeInsets.symmetric(
  //                       horizontal: 14,
  //                       vertical: 12,
  //                     ),
  //                     child: Text(
  //                       'My deliveries',
  //                       style: TextStyle(
  //                         fontWeight: FontWeight.w700,
  //                         color: Colors.black54,
  //                       ),
  //                     ),
  //                   ),
  //                   const Divider(height: 1),

  //                   // ✅ ALL product types from API
  //                   if (_subscriptionTypes.isEmpty)
  //                     const Padding(
  //                       padding: EdgeInsets.symmetric(
  //                         horizontal: 14,
  //                         vertical: 14,
  //                       ),
  //                       child: Text('Loading...'),
  //                     )
  //                   else
  //                     ..._subscriptionTypes.map((e) {
  //                       final rawId = e['id'];
  //                       final int? id = (rawId is int)
  //                           ? rawId
  //                           : int.tryParse(rawId?.toString() ?? '');

  //                       final String name = (e['name'] ?? 'Delivery')
  //                           .toString();

  //                       if (id == null) return const SizedBox.shrink();

  //                       final bool selected = _selectedSubscriptionTypeId == id;

  //                       return InkWell(
  //                         onTap: () {
  //                           setState(() {
  //                             _selectedSubscriptionTypeId = id;
  //                             _showLeftMenu = false;

  //                             _tabController.index = 0;
  //                             _todayOrdersF = _api.fetchOrders(
  //                               subscriptionTypeId: id,
  //                               status: 'today',
  //                             );
  //                             _pendingOrdersF = null;
  //                             _completedOrdersF = null;
  //                             _summaryF = _buildSummaryFuture();
  //                           });

  //                           _refreshAll(); // optional; keep if you want header counts refreshed
  //                         },
  //                         child: Container(
  //                           color: selected
  //                               ? Colors.black.withOpacity(0.06)
  //                               : Colors.transparent,
  //                           padding: const EdgeInsets.symmetric(
  //                             horizontal: 14,
  //                             vertical: 14,
  //                           ),
  //                           child: Text(
  //                             name,
  //                             style: TextStyle(
  //                               fontWeight: selected
  //                                   ? FontWeight.w700
  //                                   : FontWeight.w500,
  //                             ),
  //                           ),
  //                         ),
  //                       );
  //                     }).toList(),
  //                 ],
  //               ),
  //             ),
  //           ),
  //         ),
  //       ],
  //     ),
  //   );
  // }

  /// ✅ Dashboard mockup UI shown when entering My Supplies (before selecting a type)
  /// This matches the wireframe you shared: zone line, delivery type row, KPI chips, tabs, search, and sample cards.
  Widget _buildMyWorkEmptyDashboard() {
    const bg = Color(0xFFF8F5F0);

    // Prefer showing real types if available, else show placeholders
    final types = _subscriptionTypes;

    Widget chip(String label, String value) {
      return Expanded(
        child: Container(
          height: 42,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: Colors.black.withOpacity(0.12)),
            color: Colors.white.withOpacity(0.2),
          ),
          child: Row(
            children: [
              Text(label, style: const TextStyle(fontSize: 12)),
              const Spacer(),
              Text(
                value,
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
        ),
      );
    }

    Widget tabPill(String text) {
      return Expanded(
        child: Container(
          height: 36,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: Colors.black.withOpacity(0.12)),
            color: Colors.white.withOpacity(0.15),
          ),
          child: Text(
            text,
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
        ),
      );
    }

    Widget customerCard(String title, String subline) {
      return Container(
        margin: const EdgeInsets.only(top: 12),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: Colors.black.withOpacity(0.12)),
          color: Colors.white.withOpacity(0.18),
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    subline,
                    style: const TextStyle(fontSize: 12, color: Colors.black54),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            OutlinedButton(onPressed: null, child: const Text('Add')),
            const SizedBox(width: 10),
            OutlinedButton(onPressed: null, child: const Text('Save')),
          ],
        ),
      );
    }

    return Container(
      color: bg,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Zone + date row
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Zone: ${_zoneId ?? "Z?"} • Nagar: (auto)',
                    style: const TextStyle(fontSize: 13, color: Colors.black87),
                  ),
                ),
                Text(
                  '${DateTime.now().day} ${_monthShort(DateTime.now().month)}',
                  style: const TextStyle(fontSize: 13, color: Colors.black87),
                ),
              ],
            ),
            const SizedBox(height: 8),

            // Delivery type row + Today + Refresh + Scan
            Row(
              children: [
                Expanded(
                  flex: 5,
                  child: Container(
                    height: 44,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: Colors.black.withOpacity(0.12)),
                      color: Colors.white.withOpacity(0.18),
                    ),
                    child: DropdownButtonHideUnderline(
                      child: DropdownButton<int>(
                        key: const Key('mysupplies.deliveryTypeDropdown'),
                        value: _selectedSubscriptionTypeId,
                        hint: const Text('Delivery Type: Select'),
                        isExpanded: true,
                        items: types
                            .where((e) => e is Map && e['id'] != null)
                            .map<DropdownMenuItem<int>>((e) {
                              final rawId = (e as Map)['id'];
                              final int id = (rawId is int)
                                  ? rawId
                                  : (int.tryParse(rawId.toString()) ?? -1);
                              final name = (e['name'] ?? 'Delivery').toString();
                              return DropdownMenuItem<int>(
                                value: id,
                                child: Text('Delivery Type: $name'),
                              );
                            })
                            .where((it) => it.value != -1)
                            .toList(),
                        onChanged: (id) {
                          if (id == null) return;
                          setState(() {
                            _selectedSubscriptionTypeId = id;
                            _tabController.index = 0;
                            _showLeftMenu = false;
                          });
                          _refreshAll();
                        },
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  flex: 2,
                  child: SizedBox(
                    height: 44,
                    child: OutlinedButton(
                      onPressed: () {},
                      child: const Text('Today'),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                SizedBox(
                  height: 44,
                  width: 52,
                  child: OutlinedButton(
                    onPressed: _refreshAll,
                    child: const Icon(Icons.refresh, size: 18),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  flex: 3,
                  child: SizedBox(
                    height: 44,
                    child: OutlinedButton(
                      onPressed: () {},
                      child: const Text('Scan QR'),
                    ),
                  ),
                ),
              ],
            ),

            const SizedBox(height: 10),

            // KPI chips
            Row(
              children: [
                chip('Today', '42'),
                const SizedBox(width: 10),
                chip('Pending', '18'),
                const SizedBox(width: 10),
                chip('Done', '24'),
                const SizedBox(width: 10),
                chip('Extras', '5'),
              ],
            ),

            const SizedBox(height: 10),

            // Tabs
            Row(
              children: [
                tabPill('Today'),
                const SizedBox(width: 10),
                tabPill('Pending'),
                const SizedBox(width: 10),
                tabPill('Completed'),
              ],
            ),

            const SizedBox(height: 10),

            // Search
            Container(
              height: 44,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: Colors.black.withOpacity(0.12)),
                color: Colors.white.withOpacity(0.18),
              ),
              alignment: Alignment.centerLeft,
              child: const Text(
                'Search customer / nagar...',
                style: TextStyle(color: Colors.black54),
              ),
            ),

            // Sample customer cards (wireframe)
            customerCard(
              'Customer 1 • House 120',
              'Sub: 1L + 0.5L | Extra: +1 (temp)',
            ),
            customerCard(
              'Customer 2 • House 121',
              'Sub: 1L + 0.5L | Extra: +1 (temp)',
            ),
            customerCard(
              'Customer 3 • House 122',
              'Sub: 1L + 0.5L | Extra: +1 (temp)',
            ),
          ],
        ),
      ),
    );
  }

  String _monthShort(int m) {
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
    return months[(m - 1).clamp(0, 11)];
  }
}

// class _TasksList extends StatelessWidget {
//   final Future<List<WorkTask>> future;
//   final Future<void> Function() onRefresh;
//   final void Function(WorkTask task) onMore;
//   final bool completedMode;

//   const _TasksList({
//     required this.future,
//     required this.onRefresh,
//     required this.onMore,
//     this.completedMode = false,
//   });

//   @override
//   Widget build(BuildContext context) {
//     return RefreshIndicator(
//       onRefresh: onRefresh,
//       child: FutureBuilder<List<WorkTask>>(
//         future: future,
//         builder: (context, snap) {
//           if (snap.connectionState == ConnectionState.waiting) {
//             return ListView(
//               children: [
//                 SizedBox(height: 120),
//                 Center(child: CircularProgressIndicator()),
//               ],
//             );
//           }
//           if (snap.hasError) {
//             return ListView(
//               padding: const EdgeInsets.all(16),
//               children: [
//                 Text('Failed to load: ${snap.error}'),
//                 const SizedBox(height: 12),
//                 ElevatedButton(
//                   onPressed: () => onRefresh(),
//                   child: const Text('Retry'),
//                 ),
//               ],
//             );
//           }

//           final items = snap.data ?? const <WorkTask>[];
//           if (items.isEmpty) {
//             return ListView(
//               children: const [
//                 SizedBox(height: 140),
//                 Center(child: Text('No items')),
//               ],
//             );
//           }

//           return ListView.separated(
//             padding: const EdgeInsets.fromLTRB(12, 12, 12, 18),
//             itemCount: items.length,
//             separatorBuilder: (_, __) => const SizedBox(height: 10),
//             itemBuilder: (_, i) => _TaskCard(
//               task: items[i],
//               onMore: onMore,
//               completedMode: completedMode,
//             ),
//           );
//         },
//       ),
//     );
//   }
// }

Widget _pill(String text) {
  return Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
    decoration: BoxDecoration(
      color: const Color(0xFFF1EEE9),
      borderRadius: BorderRadius.circular(100),
    ),
    child: Text(text, style: const TextStyle(fontSize: 12)),
  );
}

Widget _statusChip(String status, bool completedMode) {
  final label = completedMode
      ? 'Completed'
      : status[0].toUpperCase() + status.substring(1);
  return Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
    decoration: BoxDecoration(
      color: completedMode ? const Color(0xFFE6F4EA) : const Color(0xFFFFF3E0),
      borderRadius: BorderRadius.circular(100),
    ),
    child: Text(label, style: const TextStyle(fontSize: 12)),
  );
}

class _DeliveryCard extends StatelessWidget {
  final String title;
  final String subtitle;
  final IconData icon;
  final VoidCallback onTap;

  const _DeliveryCard({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: const Color(0xFFE6E0D8)),
        ),
        child: Row(
          children: [
            CircleAvatar(
              radius: 20,
              backgroundColor: const Color(0xFFF3EFE8),
              child: Icon(icon, color: Colors.black87),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 16,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(subtitle, style: const TextStyle(color: Colors.black54)),
                ],
              ),
            ),
            const Icon(Icons.chevron_right),
          ],
        ),
      ),
    );
  }
}
