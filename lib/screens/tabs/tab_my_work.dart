import 'dart:async';
import 'package:flutter/material.dart';
import '/screens/tabs/models/work_task.dart';
import '/services/my_work_api.dart';
import '/screens/admin/invoices_payments_screen.dart';
import '/screens/work/milk_invoice_reports_screen.dart';
import '/screens/work/no_order_delivery_screen.dart';
import '/screens/work/reconcile_reports_screen.dart';
import '/screens/work/customer_changes_screen.dart';

import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import '/config/api_config.dart';
import '/utils/date_util.dart';
import '/screens/admin/service_approvals_screen.dart';
import 'package:dayli/screens/services/provider_response_screen.dart';
import '/screens/user_services/apply_user_service_screen.dart';
// import '/screens/tabs/tab_subscriptions.dart' as subs_tab;

part 'package:dayli/screens/admin/my_deliveries_view.dart';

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

class TabMyWork extends StatefulWidget {
  final String apiBaseUrl;
  final String authToken;
  // ✅ ADD
  final MyWorkApi? apiOverride;

  const TabMyWork({
    super.key,
    required this.apiBaseUrl,
    required this.authToken,
    this.apiOverride, // ✅ ADD
  });

  @override
  State<TabMyWork> createState() => _TabMyWorkState();
}

class _TabMyWorkState extends State<TabMyWork> with TickerProviderStateMixin {
  late final TabController _tabController;

  // late MyWorkApi _api;
  late final MyWorkApi _apiWork;
  late final MyWorkApi _apiSupplies;

  late final http.Client _vendorClient;
  late final bool _ownsVendorClient;
  Future<List<SubscriptionTypeOption>>? _vendorTypesFuture;
  Future<Map<String, dynamic>>? _meFuture;
  final Map<String, Future<List<ProductRow>>> _vendorProductsBySubTypeFutures =
      {};
  final Map<String, Future<List<dynamic>>> _vendorVariantFuturesByProductId =
      {};

  List<dynamic> _subscriptionTypes = [];
  List<dynamic> _approvedDeliveryTypes =
      []; // ✅ only approved delivery-boy types
  List<String> _userRoles = [];
  bool _loadingTypes = true;
  bool _deliveryBoyApproved = false; // ✅ for top approval banner
  bool _approvalStatusLoaded = false;
  int? _selectedSubscriptionTypeId;
  String? _roleSlug;
  bool _roleLoading = true;
  int? _currentUserId;
  String? _deliveryType; // 'milk' or 'vegetables'
  int? _zoneId;
  String? _error;
  bool _showNotificationsMenu = false;

  bool _isDateView = false; // ✅ true when viewing pending/delivered date orders

  bool _showLeftMenu = false;
  bool _showDeliveryTypesInMenu =
      false; // show types only after tapping "My deliveries"

  String _workMode = 'deliveries'; // deliveries | supplies | customer_changes

  int _supplierTopTab = 0; // 0 = My Supplies, 1 = My Services

  int _selectedMyServiceTab = 0;
  List<Map<String, dynamic>> _myListedServices = [];

  List<Map<String, dynamic>> _newServiceRequests = [];
  bool _loadingNewServiceRequests = false;

  List<Map<String, dynamic>> _acceptedServiceJobs = [];
  bool _loadingAcceptedServiceJobs = false;

  List<Map<String, dynamic>> _completedServiceJobs = [];
  List<String> _serviceCategories = [];
  List<Map<String, dynamic>> _availableServices = [];
  bool _loadingMyServices = false;

  List<dynamic> _customerSubItems = [];
  bool _loadingCustomerSubItems = false;
  bool _customerSubItemsLoaded = false;
  String _customerSubSearch = '';
  String _customerSubTab = 'all';
  int? _expandedDashboardCustomerId;
  String _deliveryDashboardTab = 'today';

  int _dashTodayCount = 0;
  int _dashPendingCount = 0;
  int _dashDeliveredCount = 0;
  bool _loadingDashCounts = false;

  bool _showSuppliesTypesInMenu =
      false; // show types only after tapping "My supplies"
  MyWorkApi get _activeApi => _workMode == 'supplies' ? _apiSupplies : _apiWork;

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

  Future<Map<String, dynamic>> _fetchMeCached({bool forceRefresh = false}) {
    if (forceRefresh) _meFuture = null;
    return _meFuture ??= _apiWork.fetchMe();
  }

  Future<void> _fetchCustomerSubItems() async {
    if (!mounted) return;
    setState(() => _loadingCustomerSubItems = true);

    Future<List<dynamic>> loadTab(String tab) async {
      final uri = Uri.parse(
        '$kApiBase/operator/customer-subscriptions'
        '?tab=$tab'
        '&q=${Uri.encodeQueryComponent(_customerSubSearch)}',
      );

      final res = await http.get(
        uri,
        headers: {
          'Authorization': 'Bearer ${widget.authToken}',
          'Accept': 'application/json',
        },
      );

      if (res.statusCode != 200) return [];

      final body = jsonDecode(res.body);
      return body['data'] ?? [];
    }

    try {
      final results = await Future.wait<List<dynamic>>([
        loadTab('active'),
        loadTab('paused'),
        loadTab('cancel'),
      ]);

      if (!mounted) return;
      setState(() {
        _customerSubItems = [...results[0], ...results[1], ...results[2]];
      });
    } catch (e) {
      debugPrint('Customer subscriptions error: $e');
    } finally {
      if (mounted) {
        setState(() {
          _loadingCustomerSubItems = false;
          _customerSubItemsLoaded = true;
        });
      }
    }
  }

  Future<void> _loadDeliveryDashboardCounts() async {
    if (_loadingDashCounts) return;

    setState(() => _loadingDashCounts = true);

    int today = 0;
    int pending = 0;
    int delivered = 0;

    try {
      final types = _subscriptionTypes;

      for (final t in types) {
        if (t is! Map || t['id'] == null) continue;

        final id = t['id'] is int
            ? t['id'] as int
            : int.tryParse(t['id'].toString()) ?? 0;

        if (id <= 0) continue;

        final todayRows = await _apiWork.fetchOrders(
          subscriptionTypeId: id,
          status: 'today',
        );

        final pendingRows = await _apiWork.fetchOrders(
          subscriptionTypeId: id,
          status: 'pending',
        );

        final deliveredRows = await _apiWork.fetchOrders(
          subscriptionTypeId: id,
          status: 'completed',
        );

        today += todayRows.length;
        pending += pendingRows.length;
        delivered += deliveredRows.length;
      }

      if (!mounted) return;

      setState(() {
        _dashTodayCount = today;
        _dashPendingCount = pending;
        _dashDeliveredCount = delivered;
      });
      print(
        'FINAL COUNTS => today=$today pending=$pending delivered=$delivered',
      );
    } catch (e) {
      debugPrint('Dashboard counts error: $e');
    } finally {
      if (mounted) setState(() => _loadingDashCounts = false);
    }
  }

  // cache futures so tab switch doesn't refetch every time unless refreshed
  Future<List<dynamic>>? _todayOrdersF;
  Future<List<dynamic>>? _pendingOrdersF;
  Future<List<dynamic>>? _completedOrdersF;

  Future<List<dynamic>>? _supplierTodayOrdersF;

  int? _expandedSupplyTypeId;
  Future<_WorkSummary>? _summaryF; // ✅ dashboard summary

  Future<List<dynamic>>? _homeFoodCatalogueF;

  Future<List<dynamic>>? _homeFoodTodayF;
  Future<List<dynamic>>? _homeFoodOrdersF;
  String? _expandedHomeFoodMeal;

  bool _homeFoodMode = false;
  int _homeFoodTab = 0; // 0 My Items, 1 Today's Menu, 2 Preorders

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
    _tabController = TabController(length: 3, vsync: this);

    _apiWork =
        widget.apiOverride ??
        MyWorkApi(
          apiBaseUrl: widget.apiBaseUrl,
          authToken: widget.authToken,
          module: 'my-work',
        );

    _apiSupplies = MyWorkApi(
      apiBaseUrl: widget.apiBaseUrl,
      authToken: widget.authToken,
      module: 'my-supplies',
    );
    _vendorClient = http.Client();
    _ownsVendorClient = true;

    _loadRoleAndData();
    // _loadSubscriptionTypes();
    _refreshHomeFoodCatalogue();

    _loadMyProviderServices();

    _loadNewServiceRequests();

    _loadAcceptedServiceJobs();

    // ✅ Open old-style left menu AFTER first frame
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;

      setState(() {
        if (_isZoneManagerOnlyMenu()) {
          _showLeftMenu = true;
        }

        if (_hasVendorAccess() && _hasDeliveryAccess()) {
          // both roles: start with My Supplies
          _workMode = 'supplies';
          _supplierTopTab = 0;
          _showLeftMenu = false;
          _showSuppliesTypesInMenu = false;
          _showDeliveryTypesInMenu = false;
        } else if (_hasVendorAccess()) {
          _workMode = 'supplies';
          _supplierTopTab = 0;
          _showLeftMenu = false;
          _showSuppliesTypesInMenu = false;
        } else if (_hasDeliveryAccess()) {
          _workMode = 'deliveries';
          _showLeftMenu = false;
          _showDeliveryTypesInMenu = true;
        }
      });
    });
  }

  Future<void> _loadMyProviderServices() async {
    if (!mounted) return;

    setState(() {
      _loadingMyServices = true;
    });

    try {
      final response = await http.get(
        Uri.parse('${widget.apiBaseUrl}/my-user-services'),
        headers: {
          'Authorization': 'Bearer ${widget.authToken}',
          'Accept': 'application/json',
        },
      );

      final body = response.body.trim().isNotEmpty
          ? jsonDecode(response.body)
          : <String, dynamic>{};

      if (response.statusCode != 200) {
        throw Exception(
          body is Map && body['message'] != null
              ? body['message'].toString()
              : 'Failed to load my services',
        );
      }

      final rawData = body is Map && body['data'] is List
          ? body['data'] as List
          : <dynamic>[];

      final normalized = rawData.whereType<Map>().map((raw) {
        final item = Map<String, dynamic>.from(raw);

        final serviceTitle = (item['service_title'] ?? 'Service').toString();

        final variantTitle = (item['service_variant_title'] ?? '').toString();

        final status = (item['status'] ?? 'pending').toString().toLowerCase();

        return <String, dynamic>{
          ...item,

          'title': variantTitle.isNotEmpty ? variantTitle : serviceTitle,

          'subtitle': variantTitle.isNotEmpty
              ? serviceTitle
              : (item['service_variant_sku'] ?? '').toString(),

          'status': status,
          'application_type':
              (item['application_type'] ?? item['role_name'] ?? '')
                  .toString()
                  .toLowerCase(),
        };
      }).toList();

      if (!mounted) return;

      setState(() {
        _myListedServices = normalized;
      });
    } catch (e) {
      debugPrint('Load my services error: $e');

      if (!mounted) return;

      setState(() {
        _myListedServices = [];
      });
    } finally {
      if (mounted) {
        setState(() {
          _loadingMyServices = false;
        });
      }
    }
  }

  Future<void> _loadNewServiceRequests() async {
    if (!mounted) return;

    setState(() => _loadingNewServiceRequests = true);

    try {
      final res = await http.get(
        Uri.parse('${widget.apiBaseUrl}/mobile/my/service-requests'),
        headers: {
          'Authorization': 'Bearer ${widget.authToken}',
          'Accept': 'application/json',
        },
      );

      final body = jsonDecode(res.body);

      if (res.statusCode == 200 && body['status'] == true) {
        setState(() {
          _newServiceRequests = List<Map<String, dynamic>>.from(body['data']);
        });
      }
    } catch (e) {
      debugPrint('Load service requests error: $e');
    } finally {
      if (mounted) {
        setState(() => _loadingNewServiceRequests = false);
      }
    }
  }

  Future<void> _loadAcceptedServiceJobs() async {
    if (!mounted) return;

    setState(() => _loadingAcceptedServiceJobs = true);

    try {
      final res = await http.get(
        Uri.parse('${widget.apiBaseUrl}/mobile/my/service-assignments'),
        headers: {
          'Authorization': 'Bearer ${widget.authToken}',
          'Accept': 'application/json',
        },
      );

      final body = jsonDecode(res.body);

      if (res.statusCode == 200 && body['status'] == true) {
        final allJobs = List<Map<String, dynamic>>.from(body['data']);

        setState(() {
          _acceptedServiceJobs = allJobs
              .where((e) => e['status'] != 'completed')
              .toList();

          _completedServiceJobs = allJobs
              .where((e) => e['status'] == 'completed')
              .toList();
        });
      }
    } catch (e) {
      debugPrint('Load accepted jobs error: $e');
    } finally {
      if (mounted) {
        setState(() => _loadingAcceptedServiceJobs = false);
      }
    }
  }

  Future<void> _updateServiceAssignmentStatus(
    int assignmentId,
    String nextStatus,
  ) async {
    try {
      final res = await http.post(
        Uri.parse(
          '${widget.apiBaseUrl}/mobile/service-assignments/$assignmentId/status',
        ),
        headers: {
          'Authorization': 'Bearer ${widget.authToken}',
          'Accept': 'application/json',
          'Content-Type': 'application/json',
        },
        body: jsonEncode({'status': nextStatus}),
      );

      final body = jsonDecode(res.body);

      if (res.statusCode == 200 && body['status'] == true) {
        await _loadAcceptedServiceJobs();

        if (!mounted) return;
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Status updated')));
      } else {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(body['message']?.toString() ?? 'Failed')),
        );
      }
    } catch (e) {
      debugPrint('Update assignment status error: $e');
    }
  }

  String _nextAssignmentStatus(String status) {
    switch (status) {
      case 'assigned':
        return 'provider_confirmed';
      case 'provider_confirmed':
        return 'provider_enroute';
      case 'provider_enroute':
        return 'in_progress';
      case 'in_progress':
        return 'completed';
      default:
        return status;
    }
  }

  String _statusButtonText(String status) {
    switch (status) {
      case 'assigned':
        return 'Confirm';
      case 'provider_confirmed':
        return 'Enroute';
      case 'provider_enroute':
        return 'Start';
      case 'in_progress':
        return 'Complete';
      default:
        return '';
    }
  }

  Future<void> _loadServiceCategoriesForAdd() async {
    final res = await http.get(
      Uri.parse('${widget.apiBaseUrl}/mobile/services/categories'),
      headers: {
        'Authorization': 'Bearer ${widget.authToken}',
        'Accept': 'application/json',
      },
    );

    final body = jsonDecode(res.body);

    if (res.statusCode == 200 && body['status'] == true) {
      _serviceCategories = (body['data'] as List)
          .map((e) => e.toString())
          .toList();
    }
  }

  Future<List<Map<String, dynamic>>> _loadServicesForCategory(
    String category,
  ) async {
    final uri = Uri.parse(
      '${widget.apiBaseUrl}/mobile/services?category=${Uri.encodeQueryComponent(category)}',
    );

    final res = await http.get(
      uri,
      headers: {
        'Authorization': 'Bearer ${widget.authToken}',
        'Accept': 'application/json',
      },
    );

    final body = jsonDecode(res.body);

    if (res.statusCode == 200 && body['status'] == true) {
      return List<Map<String, dynamic>>.from(body['data']);
    }

    return [];
  }

  Future<void> _addMyProviderServiceFromApi(
    Map<String, dynamic> service,
  ) async {
    final res = await http.post(
      Uri.parse('${widget.apiBaseUrl}/mobile/my/services/add'),
      headers: {
        'Authorization': 'Bearer ${widget.authToken}',
        'Accept': 'application/json',
        'Content-Type': 'application/json',
      },
      body: jsonEncode({
        'service_id': service['service_id'] ?? service['id'],
        'variant_id': null,
        'description': service['description'],
        'starting_price': null,
      }),
    );

    final body = jsonDecode(res.body);

    if (res.statusCode == 200 && body['status'] == true) {
      await _loadMyProviderServices();

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('${service['title']} added to your services')),
      );
    } else {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(body['message']?.toString() ?? 'Failed to add service'),
        ),
      );
    }
  }

  void _openMilkInvoiceReports() {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const MilkInvoiceReportsScreen()),
    );
  }

  void _openNoOrderDelivery() {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const NoOrderDeliveryScreen()),
    );
  }

  Widget _buildSubMenuItem(String title, {required VoidCallback onTap}) {
    return InkWell(
      onTap: () {
        _closeLeftMenu();
        onTap();
      },
      child: Padding(
        padding: const EdgeInsets.only(left: 40, top: 10, bottom: 10),
        child: Row(
          children: [
            const Icon(Icons.circle, size: 6, color: Colors.black45),
            const SizedBox(width: 10),
            Text(title, style: const TextStyle(fontSize: 13)),
          ],
        ),
      ),
    );
  }

  Future<void> _loadSubscriptionTypes() async {
    if (!mounted) return;
    setState(() => _loadingTypes = true);

    try {
      final list = _workMode == 'supplies'
          ? await _apiSupplies.fetchMyWorkSubscriptionTypes()
          : await _apiWork.fetchMyWorkSubscriptionTypes();

      if (!mounted) return;
      setState(() {
        _subscriptionTypes = list;
        _error = null;
      });

      await _loadApprovedDeliveryTypes();
    } catch (e) {
      print('LOAD TYPES ERROR => $e');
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

  Future<void> _loadApprovedDeliveryTypes() async {
    try {
      final me = await _fetchMeCached();

      final services = (me['user_services'] is List)
          ? (me['user_services'] as List)
          : <dynamic>[];

      final hasApprovedDelivery = services.any((s) {
        if (s is! Map) return false;

        final roleName = (s['role_name'] ?? '').toString().toLowerCase();

        final variantSku = (s['service_variant_sku'] ?? '')
            .toString()
            .toUpperCase();

        final status = (s['status'] ?? '').toString().toLowerCase();

        final isActive =
            s['is_active'] == true ||
            s['is_active'] == 1 ||
            s['is_active']?.toString() == '1';

        return roleName == 'workman' &&
            variantSku == 'SERVICE-DELIVERY-MILK' &&
            status == 'approved' &&
            isActive;
      });

      if (!mounted) return;

      setState(() {
        _approvedDeliveryTypes = hasApprovedDelivery
            ? List<dynamic>.from(_subscriptionTypes)
            : [];

        _deliveryBoyApproved = hasApprovedDelivery;
        _approvalStatusLoaded = true;
      });
    } catch (e) {
      debugPrint('Load approved delivery types error: $e');

      if (!mounted) return;

      setState(() {
        _approvedDeliveryTypes = [];
        _deliveryBoyApproved = false;
        _approvalStatusLoaded = true;
      });
    }
  }

  Future<void> _loadRoleAndData() async {
    setState(() => _roleLoading = true);

    try {
      final me = await _fetchMeCached();
      // print('ME RESPONSE => $me');

      String? role;

      // 🔹 first check approved services
      final services = me['user_services'];

      if (services is List) {
        for (final s in services) {
          if (s is Map &&
              (s['role_name'] ?? '').toString().toLowerCase() == 'workman' &&
              (s['service_variant_sku'] ?? '').toString().toUpperCase() ==
                  'SERVICE-DELIVERY-MILK' &&
              (s['status'] ?? '').toString().toLowerCase() == 'approved' &&
              (s['is_active'] == true ||
                  s['is_active'] == 1 ||
                  s['is_active']?.toString() == '1')) {
            role = 'workman';
            break;
          }

          if (s is Map &&
              s['role_name'] == 'vendor' &&
              s['status'] == 'approved') {
            role = 'vendor';
            break;
          }
        }
      }

      // 🔹 fallback to normal role
      final rolesList = (me['roles'] is List)
          ? (me['roles'] as List).map((e) => e.toString()).toList()
          : <String>[];

      if (role == null || role.isEmpty) {
        final r = me['role'] ?? me['role_slug'] ?? me['primary_role'];

        if (r != null && r.toString().trim().isNotEmpty) {
          role = r.toString().trim();
        } else if (rolesList.isNotEmpty) {
          role = rolesList.first;
        }
      }

      // ✅ promote privileged roles from roles array
      if (rolesList.contains('zone-manager')) {
        role = 'zone-manager';
      } else if (rolesList.contains('admin')) {
        role = 'admin';
      }

      final zoneIdRaw = me['zone_id'];

      if (!mounted) return;
      setState(() {
        _roleSlug = role;
        _currentUserId = me['id'] is int
            ? me['id'] as int
            : int.tryParse(me['id']?.toString() ?? '');
        _userRoles = (me['roles'] is List)
            ? (me['roles'] as List).map((e) => e.toString()).toList()
            : <String>[];

        if (role == 'vendor' || (role?.startsWith('vendor-') ?? false)) {
          _workMode = 'supplies';
        } else if (role == 'zone-manager') {
          _workMode = 'manager';
        } else {
          _workMode = 'deliveries';
        }

        _zoneId = (zoneIdRaw is int)
            ? zoneIdRaw
            : int.tryParse(zoneIdRaw?.toString() ?? '');
        _roleLoading = false;
        _error = null;
      });

      if (role != null && (_isDeliveryBoy(role) || _isVendor(role))) {
        await _loadSubscriptionTypes();

        if (_isDeliveryBoy(role)) {
          await _loadDeliveryDashboardCounts();
        }
      }
    } catch (e) {
      print('LOAD ROLE ERROR => $e');

      if (!mounted) return;
      setState(() {
        _roleLoading = false;
        _roleSlug = 'error'; // ✅ so unknown ani raakunda
        _error = e.toString();
      });
    }
  }

  bool _isDeliveryBoy(String? slug) {
    if (slug == null) return false;
    return slug == 'workman' ||
        slug == 'workman-delivery-boy' ||
        slug.startsWith('workman-delivery-boy-');
  }

  bool _isVendor(String? slug) {
    if (slug == null) return false;
    return slug == 'vendor' || slug.startsWith('vendor-');
  }

  bool _hasVendorAccess() {
    return _userRoles.contains('vendor') ||
        _userRoles.any((r) => r.startsWith('vendor-')) ||
        _roleSlug == 'vendor' ||
        (_roleSlug?.startsWith('vendor-') ?? false);
  }

  bool _hasDeliveryAccess() {
    return _userRoles.contains('workman') ||
        _userRoles.contains('workman-delivery-boy') ||
        _userRoles.any((r) => r.startsWith('workman-delivery-boy-')) ||
        _isDeliveryBoy(_roleSlug);
  }

  bool _canSeeServiceApprovals() {
    return _userRoles.contains('admin') ||
        _userRoles.contains('zone-manager') ||
        _roleSlug == 'admin' ||
        _roleSlug == 'zone-manager';
  }

  bool _isZoneManagerOnlyMenu() {
    return _userRoles.contains('zone-manager') || _roleSlug == 'zone-manager';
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
      final res = await _activeApi.fetchDeliveryDateOptions(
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
      _todayOrdersF = _activeApi.fetchOrders(
        subscriptionTypeId: _selectedSubscriptionTypeId!,
        status: 'today',
      );

      _pendingOrdersF = _activeApi.fetchOrders(
        subscriptionTypeId: _selectedSubscriptionTypeId!,
        status: 'pending',
        deliveryDate: _pendingSelectedDate,
      );

      _completedOrdersF = _activeApi.fetchOrders(
        subscriptionTypeId: _selectedSubscriptionTypeId!,
        status: 'completed',
        deliveryDate: _doneSelectedDate,
      );

      _summaryF = _buildSummaryFuture();
    });
  }

  Future<void> _openMilkDairyFullScreenModal({
    bool returnToCurrentOrdersOnClose = false,
  }) async {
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

                                          _pendingOrdersF = _activeApi
                                              .fetchOrders(
                                                subscriptionTypeId:
                                                    _selectedSubscriptionTypeId!,
                                                status: 'pending',
                                                deliveryDate:
                                                    _pendingSelectedDate,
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

                                          _completedOrdersF = _activeApi
                                              .fetchOrders(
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
      // Orders screen nunchi Change Date click chesi modal open chesunte,
      // X click chesina current orders screen lone undali.
      if (returnToCurrentOrdersOnClose) {
        return;
      }

      setState(() {
        _isDateView = false;

        _selectedSubscriptionTypeId = null;
        _deliveryType = null;
        _tabController.index = 0;

        _todayOrdersF = null;
        _pendingOrdersF = null;
        _completedOrdersF = null;
        _summaryF = null;

        _pendingSelectedDate = null;
        _doneSelectedDate = null;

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

  String _deliveryDisplayName(String rawName) {
    final name = rawName.toLowerCase();

    if (name.contains('milk') || name.contains('dairy')) {
      return 'Milk Delivery';
    }

    if (name.contains('vegetable') || name.contains('veg')) {
      return 'Vegetable Delivery';
    }

    if (name.contains('fruit')) {
      return 'Fruit Delivery';
    }

    return rawName.toLowerCase().contains('delivery')
        ? rawName
        : '$rawName Delivery';
  }

  Widget _buildDeliveryTypeTabs() {
    final deliveryTypes = _approvedDeliveryTypes.isNotEmpty
        ? _approvedDeliveryTypes
        : _subscriptionTypes;

    if (deliveryTypes.isEmpty) {
      return const SizedBox.shrink();
    }

    return Container(
      color: const Color(0xFFF8F5F0),
      padding: const EdgeInsets.fromLTRB(14, 1, 14, 6),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: deliveryTypes.whereType<Map>().map<Widget>((type) {
            final rawId = type['id'];

            final int? id = rawId is int
                ? rawId
                : int.tryParse(rawId?.toString() ?? '');

            if (id == null) {
              return const SizedBox.shrink();
            }

            final rawName = (type['name'] ?? 'Service').toString();
            final displayName = _deliveryDisplayName(rawName);
            final selected = _selectedSubscriptionTypeId == id;

            return Padding(
              padding: const EdgeInsets.only(right: 10),
              child: ChoiceChip(
                label: Text(displayName),
                selected: selected,
                selectedColor: Colors.orange.shade100,
                labelStyle: TextStyle(
                  color: selected ? Colors.orange.shade900 : Colors.black87,
                  fontWeight: FontWeight.w800,
                ),
                onSelected: (_) async {
                  setState(() {
                    _workMode = 'deliveries';
                    _selectedSubscriptionTypeId = id;
                    _showLeftMenu = false;
                    _showSuppliesTypesInMenu = false;
                    _showDeliveryTypesInMenu = false;

                    _todayOrdersF = null;
                    _pendingOrdersF = null;
                    _completedOrdersF = null;

                    _pendingSelectedDate = null;
                    _doneSelectedDate = null;

                    _tabController.index = 0;
                    _summaryF = _buildSummaryFuture();
                  });

                  final lowerName = rawName.toLowerCase();

                  if (lowerName.contains('milk') ||
                      lowerName.contains('dairy')) {
                    await _openMilkDairyFullScreenModal();
                    return;
                  }

                  _refreshAll();
                },
              ),
            );
          }).toList(),
        ),
      ),
    );
  }

  String _normalizeSubscriptionTypeName(String value) {
    return value
        .toLowerCase()
        .replaceAll('&', 'and')
        .replaceAll(RegExp(r'[^a-z0-9]+'), ' ')
        .trim();
  }

  Widget _buildSupplierTypeTabs() {
    if (_subscriptionTypes.isEmpty) return const SizedBox.shrink();

    final chips = _subscriptionTypes.map((e) {
      final id = e['id'];
      final name = (e['name'] ?? 'Supply').toString();
      final selected = !_homeFoodMode && _selectedSubscriptionTypeId == id;

      return Padding(
        padding: const EdgeInsets.only(right: 10),
        child: ChoiceChip(
          label: Text(name),
          selected: selected,
          selectedColor: Colors.orange.shade100,
          labelStyle: TextStyle(
            color: selected ? Colors.orange.shade900 : Colors.black87,
            fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
          ),
          onSelected: (_) async {
            setState(() {
              _homeFoodMode = false;
              _workMode = 'supplies';
              _selectedSubscriptionTypeId = id;
              _summaryF = _buildSummaryFuture();
            });

            await _openMilkDairyFullScreenModal();
          },
        ),
      );
    }).toList();

    chips.add(
      Padding(
        padding: const EdgeInsets.only(right: 10),
        child: ChoiceChip(
          label: const Text('Home Food'),
          selected: _homeFoodMode,
          selectedColor: Colors.orange.shade100,
          labelStyle: TextStyle(
            color: _homeFoodMode ? Colors.orange.shade900 : Colors.black87,
            fontWeight: _homeFoodMode ? FontWeight.w800 : FontWeight.w600,
          ),
          onSelected: (_) {
            setState(() {
              _homeFoodMode = true;
              _homeFoodTab = 1;
              _selectedSubscriptionTypeId = null;
            });
            _refreshHomeFoodCatalogue();
            _refreshHomeFoodToday();
            _refreshHomeFoodOrders();
          },
        ),
      ),
    );

    chips.add(
      Padding(
        padding: const EdgeInsets.only(right: 4),
        child: PopupMenuButton<String>(
          tooltip: 'Manage subscriptions',
          icon: const Icon(Icons.more_vert, size: 27, color: Colors.black87),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
          offset: const Offset(0, 44),
          onSelected: (value) {
            if (value == 'add') {
              _openVendorAddSubscriptionModal(editMode: false);
            }

            if (value == 'edit') {
              _openVendorAddSubscriptionModal(editMode: true);
            }
          },
          itemBuilder: (context) {
            return const [
              PopupMenuItem<String>(
                value: 'add',
                child: Row(
                  children: [
                    Icon(Icons.add_circle_outline, color: Colors.orange),
                    SizedBox(width: 12),
                    Text(
                      'Add Subscription',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ],
                ),
              ),
              PopupMenuDivider(),
              PopupMenuItem<String>(
                value: 'edit',
                child: Row(
                  children: [
                    Icon(Icons.edit_outlined, color: Colors.orange),
                    SizedBox(width: 12),
                    Text(
                      'Edit Subscription',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ],
                ),
              ),
            ];
          },
        ),
      ),
    );

    return Column(
      children: [
        Container(
          color: const Color(0xFFF8F5F0),
          padding: const EdgeInsets.fromLTRB(14, 4, 14, 8),
          child: Row(
            children: [
              Expanded(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(children: chips.sublist(0, chips.length - 1)),
                ),
              ),

              chips.last,
            ],
          ),
        ),
        // if (_homeFoodMode)
        //   Container(
        //     color: const Color(0xFFF8F5F0),
        //     padding: const EdgeInsets.fromLTRB(14, 0, 14, 8),
        //     child: Row(
        //       children: [
        //         _homeFoodSubTab('My Items', 0),
        //         const SizedBox(width: 8),
        //         _homeFoodSubTab("Today's Menu", 1),
        //         const SizedBox(width: 8),
        //         _homeFoodSubTab('Preorders', 2),
        //       ],
        //     ),
        //   ),
      ],
    );
  }

  Widget _homeFoodSubTab(String title, int index) {
    final selected = _homeFoodTab == index;

    return Expanded(
      child: InkWell(
        onTap: () {
          setState(() => _homeFoodTab = index);
        },
        child: Container(
          height: 42,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: selected ? Colors.orange : Colors.white,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: Colors.orange.shade200),
          ),
          child: Text(
            title,
            style: TextStyle(
              color: selected ? Colors.white : Colors.black87,
              fontWeight: FontWeight.w800,
              fontSize: 13,
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _openApplyServiceScreen() async {
    if (_currentUserId == null) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Unable to identify current user')),
      );
      return;
    }

    final selectedRole = _workMode == 'supplies' ? 'vendor' : 'workman';

    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ApplyUserServiceScreen(
          userId: _currentUserId!,
          selectedRole: selectedRole,
        ),
      ),
    );

    if (!mounted) return;

    await _loadMyProviderServices();

    if (!mounted) return;

    setState(() {
      _selectedMyServiceTab = 0;
    });
  }

  Widget _buildMyServicesDashboard() {
    final currentApplicationType = _workMode == 'supplies'
        ? 'vendor'
        : 'workman';

    final visibleMyServices = _myListedServices.where((item) {
      return (item['application_type'] ?? '').toString().toLowerCase() ==
          currentApplicationType;
    }).toList();
    Future<void> showAddServiceSheet() async {
      await _loadServiceCategoriesForAdd();

      String? selectedCategory;
      List<Map<String, dynamic>> selectedServices = [];
      bool loadingServices = false;

      if (!mounted) return;

      showDialog(
        context: context,
        builder: (_) {
          return StatefulBuilder(
            builder: (context, setDialogState) {
              Future<void> openCategory(String title) async {
                setDialogState(() {
                  selectedCategory = selectedCategory == title ? null : title;
                  selectedServices = [];
                  loadingServices = true;
                });

                if (selectedCategory != null) {
                  final rows = await _loadServicesForCategory(title);
                  if (context.mounted) {
                    setDialogState(() {
                      selectedServices = rows;
                      loadingServices = false;
                    });
                  }
                } else {
                  setDialogState(() => loadingServices = false);
                }
              }

              Widget categoryDropdownTile(String title) {
                final isOpen = selectedCategory == title;

                return Container(
                  margin: const EdgeInsets.only(bottom: 10),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFFEFE4),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: const Color(0xFFEAD9CC)),
                  ),
                  child: Column(
                    children: [
                      ListTile(
                        leading: const Icon(
                          Icons.home_repair_service,
                          color: Colors.orange,
                        ),
                        title: Text(
                          title,
                          style: const TextStyle(fontWeight: FontWeight.w800),
                        ),
                        trailing: Icon(
                          isOpen
                              ? Icons.keyboard_arrow_up
                              : Icons.chevron_right,
                        ),
                        onTap: () => openCategory(title),
                      ),

                      if (isOpen)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                          child: loadingServices
                              ? const Padding(
                                  padding: EdgeInsets.all(16),
                                  child: CircularProgressIndicator(),
                                )
                              : Column(
                                  children: selectedServices.map((item) {
                                    return _serviceOptionTile(
                                      icon: _iconForMyService(
                                        item['title']?.toString() ?? '',
                                      ),
                                      title: item['title']?.toString() ?? '',
                                      subtitle:
                                          item['description']?.toString() ?? '',
                                      service: item,
                                    );
                                  }).toList(),
                                ),
                        ),
                    ],
                  ),
                );
              }

              return Dialog(
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(24),
                ),
                child: Container(
                  constraints: const BoxConstraints(maxHeight: 620),
                  padding: const EdgeInsets.all(18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Text(
                        'Add My Service',
                        style: TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 20),
                      Expanded(
                        child: ListView(
                          children: _serviceCategories
                              .map((c) => categoryDropdownTile(c))
                              .toList(),
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          );
        },
      );
    }

    Widget buildSelectedBody() {
      if (_selectedMyServiceTab == 0) {
        if (_loadingMyServices) {
          return const Center(child: CircularProgressIndicator());
        }

        if (visibleMyServices.isEmpty) {
          return const Padding(
            padding: EdgeInsets.all(24),
            child: Center(child: Text('No services added yet')),
          );
        }

        return Column(
          children: visibleMyServices
              .map((item) => _myServiceCard(item))
              .toList(),
        );
      }

      if (_selectedMyServiceTab == 1) {
        if (_loadingNewServiceRequests) {
          return const Center(child: CircularProgressIndicator());
        }

        if (_newServiceRequests.isEmpty) {
          return const Padding(
            padding: EdgeInsets.all(24),
            child: Center(child: Text('No new requests')),
          );
        }

        return Column(
          children: _newServiceRequests.map((item) {
            return Card(
              margin: const EdgeInsets.only(bottom: 12),
              child: ListTile(
                leading: const Icon(
                  Icons.campaign_outlined,
                  color: Colors.orange,
                ),
                title: Text(
                  item['ai_summary']?.toString() ??
                      item['title']?.toString() ??
                      'Service Request',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                subtitle: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(item['service_title']?.toString() ?? ''),
                    Text(item['address']?.toString() ?? ''),
                    Text(
                      '${item['preferred_date'] ?? ''} '
                      '${item['preferred_time_from'] ?? ''}',
                    ),
                  ],
                ),
                trailing: item['already_responded'] == true
                    ? Chip(
                        backgroundColor: const Color(0xFFE8F5E9), // Light Green
                        side: const BorderSide(color: Color(0xFF4CAF50)),
                        label: const Text(
                          'Responded',
                          style: TextStyle(
                            color: Color(0xFF2E7D32),
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      )
                    : ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(
                            0xFFE3F2FD,
                          ), // Light Blue
                          foregroundColor: const Color(0xFF1565C0),
                          elevation: 0,
                          side: const BorderSide(color: Color(0xFF64B5F6)),
                        ),
                        onPressed: () async {
                          final changed = await Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => ProviderResponseScreen(
                                requestItem: item,
                                apiBaseUrl: widget.apiBaseUrl,
                                authToken: widget.authToken,
                              ),
                            ),
                          );

                          if (changed == true) {
                            await _loadNewServiceRequests();
                          }
                        },
                        child: const Text('Respond'),
                      ),
              ),
            );
          }).toList(),
        );
      }

      if (_selectedMyServiceTab == 2) {
        if (_loadingAcceptedServiceJobs) {
          return const Center(child: CircularProgressIndicator());
        }

        if (_acceptedServiceJobs.isEmpty) {
          return const Padding(
            padding: EdgeInsets.all(24),
            child: Center(child: Text('No accepted jobs')),
          );
        }

        return Column(
          children: _acceptedServiceJobs.map((item) {
            final status = item['status']?.toString() ?? '';

            return Card(
              margin: const EdgeInsets.only(bottom: 12),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(
                      Icons.assignment_turned_in_outlined,
                      color: Colors.green,
                    ),

                    const SizedBox(width: 12),

                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            item['title']?.toString() ?? 'Assigned Job',
                            style: const TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 18,
                            ),
                          ),

                          Text(item['service_title']?.toString() ?? ''),

                          Text(item['address']?.toString() ?? ''),

                          Text(
                            '${item['preferred_date'] ?? ''} '
                            '${item['preferred_time_from'] ?? ''}',
                          ),

                          Text('Quote: ₹${item['quoted_price'] ?? '-'}'),
                        ],
                      ),
                    ),

                    const SizedBox(width: 8),

                    Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Chip(
                          backgroundColor: status == 'assigned'
                              ? const Color(0xFFFFF3E0)
                              : status == 'provider_confirmed'
                              ? const Color(0xFFE3F2FD)
                              : const Color(0xFFE8F5E9),
                          side: BorderSide(
                            color: status == 'assigned'
                                ? const Color(0xFFFFB74D)
                                : status == 'provider_confirmed'
                                ? const Color(0xFF64B5F6)
                                : const Color(0xFF81C784),
                          ),
                          label: Text(
                            status.replaceAll('_', ' '),
                            style: TextStyle(
                              color: status == 'assigned'
                                  ? const Color(0xFFE65100)
                                  : status == 'provider_confirmed'
                                  ? const Color(0xFF1565C0)
                                  : const Color(0xFF2E7D32),
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),

                        const SizedBox(height: 40),

                        SizedBox(
                          width: 110,
                          height: 38,
                          child: ElevatedButton(
                            onPressed: () {
                              final status =
                                  item['status']?.toString() ?? 'assigned';

                              final nextStatus = _nextAssignmentStatus(status);

                              if (nextStatus != status) {
                                _updateServiceAssignmentStatus(
                                  item['id'],
                                  nextStatus,
                                );
                              }
                            },
                            style: ElevatedButton.styleFrom(
                              elevation: 0,
                              backgroundColor: status == 'assigned'
                                  ? const Color(0xFFFFF3E0)
                                  : status == 'provider_confirmed'
                                  ? const Color(0xFFE3F2FD)
                                  : const Color(0xFFE8F5E9),
                              foregroundColor: status == 'assigned'
                                  ? const Color(0xFFE65100)
                                  : status == 'provider_confirmed'
                                  ? const Color(0xFF1565C0)
                                  : const Color(0xFF2E7D32),
                              side: BorderSide(
                                color: status == 'assigned'
                                    ? const Color(0xFFFFB74D)
                                    : status == 'provider_confirmed'
                                    ? const Color(0xFF64B5F6)
                                    : const Color(0xFF81C784),
                              ),
                            ),

                            child: Text(_statusButtonText(status)),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            );
          }).toList(),
        );
      }

      if (_selectedMyServiceTab == 3) {
        if (_completedServiceJobs.isEmpty) {
          return const Center(
            child: Padding(
              padding: EdgeInsets.all(24),
              child: Text('No completed jobs'),
            ),
          );
        }

        return Column(
          children: _completedServiceJobs.map((item) {
            return Card(
              margin: const EdgeInsets.only(bottom: 12),
              child: ListTile(
                leading: const Icon(
                  Icons.check_circle,
                  color: Color(0xFF2E7D32),
                ),
                title: Text(
                  item['title']?.toString() ?? '',
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
                subtitle: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(item['service_title']?.toString() ?? ''),
                    Text(item['address']?.toString() ?? ''),
                    Text('Quote ₹${item['quoted_price'] ?? '-'}'),
                  ],
                ),
                trailing: const Chip(
                  backgroundColor: Color(0xFFE8F5E9),
                  side: BorderSide(color: Color(0xFF81C784)),
                  label: Text(
                    'Completed',
                    style: TextStyle(
                      color: Color(0xFF2E7D32),
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            );
          }).toList(),
        );
      }

      return const Padding(
        padding: EdgeInsets.all(24),
        child: Center(child: Text('No data found')),
      );
    }

    Widget pill(String title, int index) {
      final selected = _selectedMyServiceTab == index;

      Color bg;
      Color border;
      Color textColor;

      if (index == 1) {
        bg = const Color(0xFFE3F2FD); // light blue
        border = const Color(0xFF90CAF9);
        textColor = const Color(0xFF1976D2);
      } else if (index == 2) {
        bg = const Color(0xFFFFF3E0); // light orange
        border = const Color(0xFFFFCC80);
        textColor = const Color(0xFFE65100);
      } else {
        bg = const Color(0xFFE8F5E9); // light green
        border = const Color(0xFFA5D6A7);
        textColor = const Color(0xFF2E7D32);
      }

      return GestureDetector(
        onTap: () {
          setState(() {
            _selectedMyServiceTab = index;
          });
        },
        child: Container(
          margin: const EdgeInsets.only(right: 10),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
          decoration: BoxDecoration(
            color: selected ? bg : Colors.white,
            borderRadius: BorderRadius.circular(13),
            border: Border.all(color: border, width: 1.2),
          ),
          child: Text(
            title,
            style: TextStyle(
              fontSize: 14,
              color: textColor,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
      );
    }

    return Container(
      color: const Color(0xFFF8F5F0),
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                ...visibleMyServices.map((item) {
                  final title = item['title']?.toString() ?? '';
                  return Container(
                    margin: const EdgeInsets.only(right: 8),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(
                        color: const Color(0xFFFFB74D),
                        width: 1.1,
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.orange.withOpacity(0.06),
                          blurRadius: 8,
                          offset: const Offset(0, 3),
                        ),
                      ],
                    ),
                    child: Text(
                      title,
                      style: const TextStyle(
                        fontWeight: FontWeight.w800,
                        color: Colors.black87,
                      ),
                    ),
                  );
                }).toList(),

                GestureDetector(
                  onTap: _openApplyServiceScreen,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 9,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(13),
                      border: Border.all(color: Colors.orange.shade200),
                    ),
                    child: const Row(
                      children: [
                        Icon(Icons.add, color: Colors.brown),
                        SizedBox(width: 8),
                        Text(
                          'Add',
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            color: Colors.black87,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: 16),

          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                pill('New (${_newServiceRequests.length})', 1),
                pill('Accepted (${_acceptedServiceJobs.length})', 2),
                pill('Completed (${_completedServiceJobs.length})', 3),
              ],
            ),
          ),

          const SizedBox(height: 16),

          buildSelectedBody(),
        ],
      ),
    );
  }

  Widget _statusCard(String title, int count, {required bool selected}) {
    return GestureDetector(
      child: GestureDetector(
        onTap: () => setState(() {
          _selectedMyServiceTab = title == 'New'
              ? 1
              : title == 'Accepted'
              ? 2
              : 3;
        }),
        child: Container(
          margin: const EdgeInsets.only(right: 8),
          padding: const EdgeInsets.symmetric(vertical: 10),
          decoration: BoxDecoration(
            color: selected ? const Color(0xFFFF8A00) : Colors.white,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: const Color(0xFFFF8A00)),
          ),
          child: Column(
            children: [
              Text(
                title,
                style: TextStyle(
                  color: selected ? Colors.white : const Color(0xFFFF8A00),
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                '$count',
                style: TextStyle(
                  color: selected ? Colors.white : Colors.black,
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _serviceCategoryTile(String title, IconData icon) {
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: ListTile(
        leading: Icon(icon, color: Colors.orange),
        title: Text(title, style: const TextStyle(fontWeight: FontWeight.w800)),
        trailing: const Icon(Icons.chevron_right),
        onTap: () {
          Navigator.of(context).pop();

          Future.delayed(const Duration(milliseconds: 200), () {
            _openServiceListSheet(title);
          });
        },
      ),
    );
  }

  void _openServiceListSheet(String category) {
    final services = _servicesByCategory(category);

    showDialog(
      context: context,
      builder: (_) {
        return Dialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(24),
          ),
          child: Container(
            constraints: const BoxConstraints(maxHeight: 500),
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  category,
                  style: const TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 16),
                Expanded(
                  child: ListView(
                    children: services.map<Widget>((item) {
                      return _serviceOptionTile(
                        icon: item['icon'] as IconData,
                        title: item['title'] as String,
                        subtitle: item['subtitle'] as String,
                        service: item,
                      );
                    }).toList(),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  List<Map<String, dynamic>> _servicesByCategory(String category) {
    if (category == 'Household') {
      return [
        {
          'title': 'Electrician',
          'subtitle': 'Wiring, fan fitting, switch repair',
          'icon': Icons.electrical_services,
        },
        {
          'title': 'Plumber',
          'subtitle': 'Leakage, taps, bathroom work',
          'icon': Icons.plumbing,
        },
        {
          'title': 'Carpenter',
          'subtitle': 'Furniture repair and fittings',
          'icon': Icons.handyman,
        },
        {
          'title': 'AC Service',
          'subtitle': 'AC repair and installation',
          'icon': Icons.ac_unit,
        },
        {
          'title': 'Cleaning',
          'subtitle': 'Home and bathroom cleaning',
          'icon': Icons.cleaning_services,
        },
        {
          'title': 'Painting',
          'subtitle': 'Building and house painting',
          'icon': Icons.format_paint,
        },
      ];
    }

    if (category == 'Beauty') {
      return [
        {
          'title': 'Pedicure',
          'subtitle': 'At-home women beauty service',
          'icon': Icons.spa,
        },
        {
          'title': 'Manicure',
          'subtitle': 'Nail care and grooming',
          'icon': Icons.spa,
        },
        {
          'title': 'Mehendi',
          'subtitle': 'Functions, festivals, marriages',
          'icon': Icons.brush,
        },
        {
          'title': 'Bridal Makeup',
          'subtitle': 'Marriage and function makeup',
          'icon': Icons.face_retouching_natural,
        },
        {
          'title': 'Facial',
          'subtitle': 'Skin care and glow treatments',
          'icon': Icons.face,
        },
      ];
    }

    if (category == 'Medical') {
      return [
        {
          'title': 'Doctor Consultation',
          'subtitle': 'General physician and specialists',
          'icon': Icons.medical_services,
        },
        {
          'title': 'Nurse at Home',
          'subtitle': 'Home nursing and elderly care',
          'icon': Icons.health_and_safety,
        },
        {
          'title': 'Physiotherapy',
          'subtitle': 'Physio support at home',
          'icon': Icons.accessibility_new,
        },
        {
          'title': 'Lab Sample Collection',
          'subtitle': 'Blood tests and diagnostics',
          'icon': Icons.science,
        },
      ];
    }

    if (category == 'Tutors') {
      return [
        {
          'title': 'Home Tutor',
          'subtitle': 'School and college subjects',
          'icon': Icons.school,
        },
        {
          'title': 'Spoken English',
          'subtitle': 'English speaking classes',
          'icon': Icons.record_voice_over,
        },
        {
          'title': 'Music Teacher',
          'subtitle': 'Music training at home',
          'icon': Icons.music_note,
        },
        {
          'title': 'Dance Teacher',
          'subtitle': 'Dance training at home',
          'icon': Icons.directions_walk,
        },
      ];
    }

    return [
      {
        'title': 'Priest Booking',
        'subtitle': 'Pooja and homam services',
        'icon': Icons.temple_hindu,
      },
      {
        'title': 'Astrology',
        'subtitle': 'Astrology consultation',
        'icon': Icons.auto_awesome,
      },
      {
        'title': 'Vastu',
        'subtitle': 'Home vastu consultation',
        'icon': Icons.home,
      },
    ];
  }

  Widget _serviceOptionTile({
    required IconData icon,
    required String title,
    required String subtitle,
    required Map<String, dynamic> service,
  }) {
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: ListTile(
        leading: Icon(icon, color: Colors.orange),
        title: Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
        subtitle: Text(subtitle),
        trailing: const Icon(Icons.chevron_right),
        onTap: () async {
          Navigator.pop(context);
          await _addMyProviderServiceFromApi(service);
          setState(() => _selectedMyServiceTab = 0);
        },
      ),
    );
  }

  IconData _iconForMyService(String title) {
    final t = title.toLowerCase();

    if (t.contains('electric')) return Icons.electrical_services;
    if (t.contains('plumb')) return Icons.plumbing;
    if (t.contains('carpenter')) return Icons.handyman;
    if (t.contains('ac')) return Icons.ac_unit;
    if (t.contains('clean')) return Icons.cleaning_services;
    if (t.contains('paint')) return Icons.format_paint;
    if (t.contains('beauty') ||
        t.contains('pedicure') ||
        t.contains('manicure'))
      return Icons.spa;
    if (t.contains('mehendi')) return Icons.brush;
    if (t.contains('makeup')) return Icons.face_retouching_natural;
    if (t.contains('doctor') || t.contains('nurse'))
      return Icons.medical_services;
    if (t.contains('physio')) return Icons.accessibility_new;
    if (t.contains('tutor')) return Icons.school;
    if (t.contains('music')) return Icons.music_note;
    if (t.contains('priest') || t.contains('pooja')) return Icons.temple_hindu;

    return Icons.home_repair_service;
  }

  Widget _myServiceCard(Map<String, dynamic> item) {
    final status = (item['status'] ?? 'pending').toString().toLowerCase();

    final isActive =
        status == 'approved' &&
        (item['is_active'] == true ||
            item['is_active'] == 1 ||
            item['is_active']?.toString() == '1');

    final statusLabel = switch (status) {
      'approved' => 'Approved',
      'under_review' => 'Under Review',
      'rejected' => 'Rejected',
      'inactive' => 'Inactive',
      'suspended' => 'Suspended',
      _ => 'Pending',
    };

    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.black12),
      ),
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: const BoxDecoration(
              color: Color(0xFFFFF3E0),
              shape: BoxShape.circle,
            ),
            child: Icon(
              _iconForMyService(item['title']?.toString() ?? ''),
              color: Colors.orange,
              size: 24,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item['title'],
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 4),
                Text(item['subtitle']),
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: isActive
                  ? const Color(0xFFE8F5E9)
                  : const Color(0xFFFFF3E0),
              borderRadius: BorderRadius.circular(20),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (isActive)
                  const Padding(
                    padding: EdgeInsets.only(right: 5),
                    child: Icon(Icons.circle, color: Colors.green, size: 8),
                  ),
                Text(
                  statusLabel,
                  style: TextStyle(
                    color: isActive ? Colors.green : Colors.orange,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _serviceJobCard(
    Map<String, dynamic> item, {
    bool showAcceptReject = false,
    bool showStart = false,
    bool showCompleted = false,
  }) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFFFFFCFA),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFFEFE4D8)),
        boxShadow: const [
          BoxShadow(
            color: Color(0x11000000),
            blurRadius: 10,
            offset: Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(item['icon'] as IconData, color: Colors.orange),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  item['title'],
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              Text(
                item['status'],
                style: const TextStyle(
                  color: Colors.orange,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),

          const SizedBox(height: 10),

          Text('Customer: ${item['customer']}'),
          Text('Time: ${item['time']}'),
          Text('Address: ${item['address']}'),

          const SizedBox(height: 12),

          if (showAcceptReject)
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('Request rejected')),
                      );
                    },
                    child: const Text('Reject'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: ElevatedButton(
                    onPressed: () {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('Request accepted')),
                      );
                    },
                    child: const Text('Accept'),
                  ),
                ),
              ],
            ),

          if (showStart)
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                onPressed: () {
                  ScaffoldMessenger.of(
                    context,
                  ).showSnackBar(const SnackBar(content: Text('Job started')));
                },
                child: const Text('Start Job'),
              ),
            ),

          if (showCompleted)
            const Text(
              'Job completed successfully',
              style: TextStyle(
                color: Colors.green,
                fontWeight: FontWeight.w700,
              ),
            ),
        ],
      ),
    );
  }

  @override
  void dispose() {
    if (_ownsVendorClient) {
      _vendorClient.close();
    }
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
    if (!_hasDeliveryAccess() &&
        !_hasVendorAccess() &&
        !_isZoneManagerOnlyMenu()) {
      return Scaffold(
        backgroundColor: bg,
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Text(
              'My Work is available only for Vendor / Workman / Zone Manager accounts.\n\nCurrent role: ${_roleSlug ?? "unknown"}',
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
      body: Stack(
        children: [
          Column(
            children: [
              const SizedBox.shrink(),
              if (_workMode == 'deliveries' &&
                  _approvalStatusLoaded &&
                  !_deliveryBoyApproved)
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  margin: const EdgeInsets.fromLTRB(12, 12, 12, 0),
                  decoration: BoxDecoration(
                    color: Colors.orange.shade100,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Text(
                    "Documents submitted. Waiting for admin approval.",
                    textAlign: TextAlign.center,
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                  ),
                ),
              Expanded(
                child: _workMode == 'supplies'
                    ? Column(
                        children: [
                          _hasVendorAccess() && _hasDeliveryAccess()
                              ? _MyJobsCombinedTopTabs(
                                  selectedIndex: _workMode == 'deliveries'
                                      ? 1
                                      : _supplierTopTab == 1
                                      ? 2
                                      : 0,
                                  onChanged: (i) {
                                    setState(() {
                                      _selectedSubscriptionTypeId = null;
                                      _showLeftMenu = false;

                                      if (i == 0) {
                                        _workMode = 'supplies';
                                        _supplierTopTab = 0;
                                      } else if (i == 1) {
                                        _workMode = 'deliveries';
                                      } else {
                                        _workMode = 'supplies';
                                        _supplierTopTab = 1;
                                      }
                                    });
                                  },
                                )
                              : _SupplierTopTabs(
                                  selectedIndex: _supplierTopTab,
                                  onChanged: (i) {
                                    setState(() {
                                      _supplierTopTab = i;
                                      _selectedSubscriptionTypeId = null;
                                      _showLeftMenu = false;
                                    });
                                  },
                                ),
                          Expanded(
                            child: _supplierTopTab == 0
                                ? Column(
                                    children: [
                                      _buildSupplierTypeTabs(),
                                      Expanded(
                                        child:
                                            _selectedSubscriptionTypeId == null
                                            ? _buildMyWorkEmptyDashboard()
                                            : _buildSelectedTypeContent(),
                                      ),
                                    ],
                                  )
                                : _buildMyServicesDashboard(),
                          ),
                        ],
                      )
                    : Column(
                        children: [
                          // Date-wise Pending/Delivered orders screen lo hide cheyyi.
                          if (!_isDateView) _DeliveryTopTabs(),

                          if (!_isDateView) _buildDeliveryTypeTabs(),

                          Expanded(
                            child: _selectedSubscriptionTypeId == null
                                ? _buildMyWorkEmptyDashboard()
                                : _buildSelectedTypeContent(),
                          ),
                        ],
                      ),
              ),
            ],
          ),

          if (_workMode == 'deliveries' && _hasDeliveryAccess())
            Positioned(
              right: 20,
              bottom: 24,
              child: FloatingActionButton.extended(
                heroTag: 'customer-change-requests',
                backgroundColor: const Color(0xFFFFD8AE),
                foregroundColor: const Color(0xFF7A4A12),
                icon: const Icon(Icons.people_alt_outlined),
                label: const Text(
                  'Customer Changes',
                  style: TextStyle(fontWeight: FontWeight.w800),
                ),
                onPressed: () {
                  setState(() {
                    _showLeftMenu = false;
                    _showSuppliesTypesInMenu = false;
                    _showDeliveryTypesInMenu = false;
                  });

                  Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) =>
                          CustomerChangesScreen(authToken: widget.authToken),
                    ),
                  );
                },
              ),
            ),

          // ✅ when menu open: clicking outside closes it
          if (_showLeftMenu &&
              _workMode != 'supplies' &&
              _workMode != 'deliveries')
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
            left:
                (_showLeftMenu &&
                    _workMode != 'supplies' &&
                    _workMode != 'deliveries')
                ? 12
                : -260,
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
                    if (_hasDeliveryAccess()) ...[
                      InkWell(
                        onTap: () async {
                          final willOpen = !_showDeliveryTypesInMenu;

                          setState(() {
                            _workMode = 'deliveries';
                            _showDeliveryTypesInMenu = willOpen;
                            _showSuppliesTypesInMenu = false;
                          });

                          if (willOpen) {
                            await _loadApprovedDeliveryTypes();
                          }
                        },
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 12,
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: const Text(
                                  'My deliveries',
                                  style: TextStyle(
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

                      if (_showDeliveryTypesInMenu) ...[
                        ..._approvedDeliveryTypes.map((e) {
                          final id = e['id'];
                          final name = (e['name'] ?? 'Delivery').toString();
                          final selected =
                              _workMode == 'deliveries' &&
                              _selectedSubscriptionTypeId == id;

                          return InkWell(
                            onTap: () async {
                              final lower = name.toLowerCase();
                              final isMilk = lower.contains('milk');

                              setState(() {
                                _workMode = 'deliveries';
                                _selectedSubscriptionTypeId = id;
                                _showLeftMenu = false;

                                _todayOrdersF = null;
                                _pendingOrdersF = null;
                                _completedOrdersF = null;

                                _pendingSelectedDate = null;
                                _doneSelectedDate = null;

                                _tabController.index = 0;
                                _summaryF = null;
                              });

                              if (isMilk) {
                                await _openMilkDairyFullScreenModal();

                                if (!mounted) return;
                                if (_tabController.index == 0 &&
                                    _todayOrdersF == null) {
                                  setState(() {
                                    _todayOrdersF = _activeApi.fetchOrders(
                                      subscriptionTypeId: id,
                                      status: 'today',
                                    );
                                    _summaryF = _buildSummaryFuture();
                                  });
                                }
                                return;
                              }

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
                    ],

                    if (_hasVendorAccess()) ...[
                      const Divider(height: 1),
                      InkWell(
                        onTap: () {
                          setState(() {
                            _showSuppliesTypesInMenu =
                                !_showSuppliesTypesInMenu;
                            _showDeliveryTypesInMenu = false;
                          });
                        },
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 12,
                          ),
                          child: Row(
                            children: [
                              const Icon(
                                Icons.inventory_2_outlined,
                                size: 18,
                                color: Colors.black54,
                              ),
                              const SizedBox(width: 10),
                              const Expanded(
                                child: Text(
                                  'My supplies',
                                  style: TextStyle(
                                    fontWeight: FontWeight.w700,
                                    color: Colors.black54,
                                  ),
                                ),
                              ),
                              Icon(
                                _showSuppliesTypesInMenu
                                    ? Icons.keyboard_arrow_up
                                    : Icons.keyboard_arrow_down,
                                color: Colors.black45,
                              ),
                            ],
                          ),
                        ),
                      ),

                      if (_showSuppliesTypesInMenu) ...[
                        ..._subscriptionTypes.map((e) {
                          final id = e['id'];
                          final name = (e['name'] ?? 'Supply').toString();
                          final selected =
                              _workMode == 'supplies' &&
                              _selectedSubscriptionTypeId == id;

                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              InkWell(
                                onTap: () async {
                                  setState(() {
                                    _workMode = 'supplies';
                                    _selectedSubscriptionTypeId = id;
                                    _showLeftMenu = false;
                                    _showSuppliesTypesInMenu = false;
                                    _showDeliveryTypesInMenu = false;

                                    _todayOrdersF = null;
                                    _pendingOrdersF = null;
                                    _completedOrdersF = null;

                                    _pendingSelectedDate = null;
                                    _doneSelectedDate = null;

                                    _tabController.index = 0;
                                    _summaryF = _buildSummaryFuture();
                                  });

                                  await _openMilkDairyFullScreenModal();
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
                              ),

                              if (name.toLowerCase().contains('milk'))
                                Padding(
                                  padding: const EdgeInsets.fromLTRB(
                                    14,
                                    0,
                                    14,
                                    10,
                                  ),
                                  child: SizedBox(
                                    height: 36,
                                    child: ElevatedButton.icon(
                                      onPressed:
                                          _openVendorAddSubscriptionModal,
                                      icon: const Icon(Icons.add, size: 16),
                                      label: const Text('Add'),
                                    ),
                                  ),
                                ),
                            ],
                          );
                        }).toList(),
                      ],
                    ],
                    const Divider(height: 1),

                    if (_hasDeliveryAccess() || _isZoneManagerOnlyMenu()) ...[
                      const Divider(height: 1),
                      InkWell(
                        onTap: () {
                          setState(() {
                            _showLeftMenu = false;
                            _showSuppliesTypesInMenu = false;
                            _showDeliveryTypesInMenu = false;
                          });

                          Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) => CustomerChangesScreen(
                                authToken: widget.authToken,
                              ),
                            ),
                          );
                        },
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 12,
                          ),
                          child: Row(
                            children: const [
                              Icon(
                                Icons.people_alt_outlined,
                                size: 18,
                                color: Colors.black54,
                              ),
                              SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  'Customer Changes',
                                  style: TextStyle(
                                    fontWeight: FontWeight.w700,
                                    color: Colors.black54,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],

                    if (_canSeeServiceApprovals()) ...[
                      const Divider(height: 1),
                      InkWell(
                        onTap: () {
                          setState(() {
                            _showLeftMenu = false;
                          });

                          Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => ServiceApprovalsScreen(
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
                                Icons.verified_user_outlined,
                                size: 18,
                                color: Colors.black54,
                              ),
                              const SizedBox(width: 10),
                              const Expanded(
                                child: Text(
                                  'Service Approvals',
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

                    if (_isZoneManagerOnlyMenu()) ...[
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

                    // 🔽 Send Notifications (Expandable)
                    if (_isZoneManagerOnlyMenu()) ...[
                      Container(
                        margin: const EdgeInsets.only(top: 4),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Column(
                          children: [
                            InkWell(
                              onTap: () {
                                setState(() {
                                  _showNotificationsMenu =
                                      !_showNotificationsMenu;
                                });
                              },
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                  vertical: 14,
                                ),
                                child: Row(
                                  children: [
                                    const Icon(
                                      Icons.notifications_outlined,
                                      size: 18,
                                    ),
                                    const SizedBox(width: 10),
                                    const Expanded(
                                      child: Text(
                                        'Send notifications',
                                        style: TextStyle(
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ),
                                    Icon(
                                      _showNotificationsMenu
                                          ? Icons.expand_less
                                          : Icons.expand_more,
                                      size: 18,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            if (_showNotificationsMenu) ...[
                              _buildSubMenuItem(
                                'Milk invoice reports',
                                onTap: _openMilkInvoiceReports,
                              ),
                              _buildSubMenuItem(
                                'No-order delivery',
                                onTap: _openNoOrderDelivery,
                              ),
                            ],
                          ],
                        ),
                      ),
                    ],

                    if (_isZoneManagerOnlyMenu()) ...[
                      InkWell(
                        onTap: () {
                          setState(() {
                            _showLeftMenu = false;
                          });

                          Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => ReconcileReportsScreen(),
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
                              const Icon(Icons.analytics_outlined, size: 18),
                              const SizedBox(width: 10),
                              const Expanded(
                                child: Text(
                                  'Reconcile reports',
                                  style: TextStyle(fontWeight: FontWeight.w600),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// ✅ Dashboard mockup UI shown when entering My Work (before selecting a type)
  /// This matches the wireframe you shared: zone line, delivery type row, KPI chips, tabs, search, and sample cards.
  Widget _buildMyWorkEmptyDashboard() {
    if (_isZoneManagerOnlyMenu()) {
      return _buildZoneManagerDashboard();
    }

    if (_workMode == 'supplies') {
      return _buildSupplierDashboard();
    }

    return _buildDeliveryDashboard();
  }

  Widget _dashboardChip(String label, String value) {
    Color bgColor = Colors.blue.shade50;
    Color textColor = Colors.blue.shade700;

    if (label.toLowerCase().contains('pending')) {
      bgColor = Colors.orange.shade50;
      textColor = Colors.orange.shade800;
    }

    if (label.toLowerCase().contains('delivered') ||
        label.toLowerCase().contains('supplied')) {
      bgColor = Colors.green.shade50;
      textColor = Colors.green.shade800;
    }

    return Expanded(
      child: Container(
        height: 42,
        padding: const EdgeInsets.symmetric(horizontal: 6),
        decoration: BoxDecoration(
          color: bgColor,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: textColor.withOpacity(0.18)),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: label == 'Today Orders' ? 11 : 13,
                  color: textColor,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            const SizedBox(width: 3),
            Text(
              value,
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
                color: textColor,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _dashboardTabPill(String text) {
    return Expanded(
      child: Container(
        height: 36,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: Colors.black.withOpacity(0.12)),
          color: Colors.white.withOpacity(0.15),
        ),
        child: Text(text, style: const TextStyle(fontWeight: FontWeight.w600)),
      ),
    );
  }

  Widget _dashboardTypeDropdown({
    required String hint,
    required String prefix,
    required List<dynamic> types,
    required Key key,
  }) {
    return Container(
      height: 44,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.black.withOpacity(0.12)),
        color: Colors.white.withOpacity(0.18),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<int>(
          key: key,
          value: _selectedSubscriptionTypeId,
          hint: Text(hint),
          isExpanded: true,
          items: types
              .where((e) => e is Map && e['id'] != null)
              .map<DropdownMenuItem<int>>((e) {
                final rawId = (e as Map)['id'];
                final int id = (rawId is int)
                    ? rawId
                    : (int.tryParse(rawId.toString()) ?? -1);
                final name = (e['name'] ?? '').toString();
                return DropdownMenuItem<int>(
                  value: id,
                  child: Text('$prefix: $name'),
                );
              })
              .where((it) => it.value != -1)
              .toList(),
          onChanged: (id) {
            if (id == null) return;

            setState(() {
              _workMode = prefix.toLowerCase().contains('supply')
                  ? 'supplies'
                  : 'deliveries';
              _selectedSubscriptionTypeId = id;
              _showLeftMenu = false;

              _pendingSelectedDate = null;
              _doneSelectedDate = null;
              _tabController.index = 0;

              _todayOrdersF = _activeApi.fetchOrders(
                subscriptionTypeId: id,
                status: 'today',
              );

              _pendingOrdersF = _activeApi.fetchOrders(
                subscriptionTypeId: id,
                status: 'pending',
              );

              _completedOrdersF = _activeApi.fetchOrders(
                subscriptionTypeId: id,
                status: 'completed',
              );

              _summaryF = _buildSummaryFuture();
            });
          },
        ),
      ),
    );
  }

  Widget _buildDeliveryDashboard() {
    const bg = Color(0xFFF8F5F0);

    if (!_loadingCustomerSubItems && !_customerSubItemsLoaded) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _fetchCustomerSubItems();
      });
    }

    final grouped = <String, List<dynamic>>{};

    for (final row in _customerSubItems) {
      if (row is! Map) continue;
      final cid = (row['customer_id'] ?? row['user_id'] ?? '').toString();
      final phone = (row['customer_phone'] ?? row['phone'] ?? '').toString();
      final name = (row['customer_name'] ?? row['name'] ?? 'Customer')
          .toString();
      final key = cid.isNotEmpty ? cid : '$phone|$name';
      grouped.putIfAbsent(key, () => []).add(row);
    }

    return Container(
      color: bg,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Zone: ${_zoneId ?? "Z?"} • Nagar: (auto)',
                        style: const TextStyle(fontSize: 13),
                      ),
                    ),
                    Text(
                      '${DateTime.now().day} ${_monthShort(DateTime.now().month)}',
                    ),
                  ],
                ),
                const SizedBox(height: 2),

                Row(
                  children: [
                    _dashboardChip('Today Orders', _dashTodayCount.toString()),
                    const SizedBox(width: 8),
                    _dashboardChip('Pending', _dashPendingCount.toString()),
                    const SizedBox(width: 8),
                    _dashboardChip('Delivered', _dashDeliveredCount.toString()),
                  ],
                ),
                const SizedBox(height: 2),

                // Row(
                //   children: [
                //     _dashboardTabPill('Today'),
                //     const SizedBox(width: 10),
                //     _dashboardTabPill('Pending'),
                //     const SizedBox(width: 10),
                //     _dashboardTabPill('Delivered'),
                //   ],
                // ),
                const SizedBox(height: 4),

                TextField(
                  decoration: InputDecoration(
                    hintText: 'Search customer / phone / nagar...',
                    prefixIcon: const Icon(Icons.search),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    isDense: true,
                  ),
                  onChanged: (v) {
                    _customerSubSearch = v;
                    _fetchCustomerSubItems();
                  },
                ),
                const SizedBox(height: 5),
              ],
            ),
          ),

          Expanded(
            child: _loadingCustomerSubItems
                ? const Center(child: CircularProgressIndicator())
                : grouped.isEmpty
                ? const Center(child: Text('No customers found'))
                : ListView(
                    padding: const EdgeInsets.fromLTRB(14, 0, 14, 18),
                    children: grouped.entries.map((entry) {
                      final rows = entry.value;
                      final first = rows.first as Map;

                      final customerId =
                          int.tryParse(
                            (first['customer_id'] ?? first['user_id'] ?? '0')
                                .toString(),
                          ) ??
                          0;

                      final name =
                          (first['customer_name'] ??
                                  first['name'] ??
                                  'Customer')
                              .toString();

                      final phone =
                          (first['customer_phone'] ?? first['phone'] ?? '')
                              .toString();

                      final address = (first['address'] ?? first['nagar'] ?? '')
                          .toString();

                      final expanded =
                          _expandedDashboardCustomerId == customerId;

                      return Card(
                        margin: const EdgeInsets.only(bottom: 6),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 8,
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              InkWell(
                                onTap: () {
                                  setState(() {
                                    _expandedDashboardCustomerId = expanded
                                        ? null
                                        : customerId;
                                  });
                                },
                                child: Row(
                                  children: [
                                    Icon(
                                      expanded
                                          ? Icons.keyboard_arrow_up
                                          : Icons.keyboard_arrow_down,
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        name,
                                        style: const TextStyle(
                                          fontWeight: FontWeight.w800,
                                        ),
                                      ),
                                    ),
                                    Text(phone),
                                  ],
                                ),
                              ),

                              if (address.isNotEmpty) ...[
                                const SizedBox(height: 2),
                                Text(
                                  address,
                                  style: const TextStyle(
                                    fontSize: 12,
                                    color: Colors.black54,
                                  ),
                                ),
                              ],

                              if (expanded) ...[
                                const Divider(height: 22),
                                _buildDashboardCustomerSubs(rows),
                              ],
                            ],
                          ),
                        ),
                      );
                    }).toList(),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildDashboardCustomerSubs(List<dynamic> rows) {
    String cleanStatus(Map r) {
      final status = (r['status'] ?? '').toString().toLowerCase();

      if (status == 'paused' || status.contains('pause')) return 'Paused';
      if (status == 'cancelled' ||
          status == 'cancel' ||
          status.contains('cancel')) {
        return 'Cancelled';
      }
      return 'Active';
    }

    Color statusColor(String status) {
      if (status == 'Paused') return Colors.orange;
      if (status == 'Cancelled') return Colors.red;
      return Colors.green;
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: rows.whereType<Map>().map((r) {
        final type =
            (r['subscription_type_name'] ??
                    r['type_name'] ??
                    r['subscription_type'] ??
                    '')
                .toString();

        final frequency = (r['frequency_type'] ?? r['frequency'] ?? '')
            .toString();

        final product =
            (r['product_name'] ??
                    r['product_title'] ??
                    r['title'] ??
                    r['name'] ??
                    'Item')
                .toString();

        final variant =
            (r['variant_title'] ?? r['variant'] ?? r['variant_name'] ?? '')
                .toString();

        final qty = (r['qty'] ?? r['quantity'] ?? r['product_count'] ?? '')
            .toString();

        final status = cleanStatus(r);

        return Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  '$product${variant.isNotEmpty ? " ($variant)" : ""}'
                  '${frequency.isNotEmpty ? " • $frequency" : ""}'
                  '${qty.isNotEmpty ? " • Qty: ${double.tryParse(qty)?.toInt() ?? qty}" : ""}',
                  style: const TextStyle(fontSize: 13),
                ),
              ),
              PopupMenuButton<String>(
                onSelected: (action) {
                  _openDeliveryCustomerAction(r, action);
                },
                itemBuilder: (_) {
                  if (status == 'Active') {
                    return const [
                      PopupMenuItem(value: 'edit', child: Text('Edit')),
                      PopupMenuItem(value: 'pause', child: Text('Pause')),
                      PopupMenuItem(value: 'cancel', child: Text('Cancel')),
                    ];
                  }

                  if (status == 'Paused') {
                    return const [
                      PopupMenuItem(value: 'resume', child: Text('Resume')),
                    ];
                  }

                  return const [];
                },
                child: Text(
                  status,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                    color: statusColor(status),
                  ),
                ),
              ),
            ],
          ),
        );
      }).toList(),
    );
  }

  void _openDeliveryCustomerAction(Map item, String action) {
    _openActionModal(item, action);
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
      _refreshAll();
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
      _refreshAll();
    } else {
      debugPrint('Resume failed: ${res.statusCode} ${res.body}');
    }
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

  void _refreshHomeFoodCatalogue() {
    setState(() {
      _homeFoodCatalogueF = _fetchHomeFoodCatalogue();
    });
  }

  Future<List<dynamic>> _fetchHomeFoodCatalogue() async {
    final res = await http.get(
      Uri.parse('$kApiBase/chef/food-menu-catalogue'),
      headers: {
        'Accept': 'application/json',
        'Authorization': 'Bearer ${widget.authToken}',
      },
    );

    if (res.statusCode != 200) {
      throw Exception('Home Food load failed: ${res.statusCode}');
    }

    final decoded = jsonDecode(res.body);
    if (decoded is Map && decoded['data'] is List) {
      return decoded['data'];
    }

    return [];
  }

  void _refreshHomeFoodToday() {
    setState(() {
      _homeFoodTodayF = _fetchHomeFoodToday();
    });
  }

  Future<List<dynamic>> _fetchHomeFoodToday() async {
    final res = await http.get(
      Uri.parse('$kApiBase/chef/food-menu-today'),
      headers: {
        'Accept': 'application/json',
        'Authorization': 'Bearer ${widget.authToken}',
      },
    );

    if (res.statusCode != 200) {
      throw Exception('Today menu load failed: ${res.statusCode}');
    }

    final decoded = jsonDecode(res.body);
    if (decoded is Map && decoded['data'] is List) {
      return decoded['data'];
    }

    return [];
  }

  int _toInt(dynamic v) {
    if (v is int) return v;
    return int.tryParse(v?.toString() ?? '') ?? 0;
  }

  Future<void> _openAddFoodTodayDialog(String mealType) async {
    _refreshHomeFoodCatalogue();

    final catalogue = await _fetchHomeFoodCatalogue();
    final items = catalogue.where((raw) {
      final item = Map<String, dynamic>.from(raw as Map);
      return (item['meal_type'] ?? '').toString() == mealType;
    }).toList();

    if (items.isEmpty) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('No $mealType items found. Add items first.')),
      );
      return;
    }

    int? selectedId = _toInt(
      Map<String, dynamic>.from(items.first as Map)['id'],
    );
    final qtyCtrl = TextEditingController(text: '10');
    final cutoffCtrl = TextEditingController(text: '09:00:00');
    final noteCtrl = TextEditingController();

    final saved = await showDialog<bool>(
      context: context,
      builder: (_) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            return AlertDialog(
              title: Text('Add ${mealType.toUpperCase()}'),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    DropdownButtonFormField<int>(
                      value: selectedId,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Select Food Item',
                        border: OutlineInputBorder(),
                      ),
                      items: items.map((raw) {
                        final item = Map<String, dynamic>.from(raw as Map);
                        return DropdownMenuItem<int>(
                          value: _toInt(item['id']),
                          child: Text((item['item_name'] ?? 'Item').toString()),
                        );
                      }).toList(),
                      onChanged: (v) {
                        setDialogState(() => selectedId = v);
                      },
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: qtyCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Today Qty',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: cutoffCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Cutoff Time',
                        hintText: '09:00:00',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: noteCtrl,
                      maxLines: 2,
                      decoration: const InputDecoration(
                        labelText: 'Special Note',
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context, false),
                  child: const Text('Cancel'),
                ),
                ElevatedButton(
                  onPressed: () => Navigator.pop(context, true),
                  child: const Text('Save'),
                ),
              ],
            );
          },
        );
      },
    );

    if (saved != true || selectedId == null) return;

    final selected = items
        .map((raw) => Map<String, dynamic>.from(raw as Map))
        .firstWhere((item) => _toInt(item['id']) == selectedId);

    final qty = int.tryParse(qtyCtrl.text.trim()) ?? 0;
    if (qty <= 0) return;

    final res = await http.post(
      Uri.parse('$kApiBase/chef/food-menu-today'),
      headers: {
        'Accept': 'application/json',
        'Content-Type': 'application/json',
        'Authorization': 'Bearer ${widget.authToken}',
      },
      body: jsonEncode({
        'food_menu_id': _toInt(selected!['id']),
        'planned_qty': qty,
        'available_qty': qty,
        'cutoff_time': cutoffCtrl.text.trim(),
        'special_note': noteCtrl.text.trim(),
      }),
    );

    if (!mounted) return;

    if (res.statusCode == 200 || res.statusCode == 201) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Added to today menu')));
      _refreshHomeFoodToday();
    } else {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Save failed: ${res.statusCode}')));
    }
  }

  Future<void> _openEditFoodTodayDialog(Map<String, dynamic> item) async {
    final qtyCtrl = TextEditingController(
      text: '${item['planned_qty'] ?? item['available_qty'] ?? 1}',
    );
    final cutoffCtrl = TextEditingController(
      text: (item['cutoff_time'] ?? '09:00:00').toString(),
    );
    final noteCtrl = TextEditingController(
      text: (item['special_note'] ?? '').toString(),
    );

    final saved = await showDialog<bool>(
      context: context,
      builder: (_) {
        return AlertDialog(
          title: Text('Edit ${(item['item_name'] ?? 'Food Item').toString()}'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: qtyCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Today Qty',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: cutoffCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Cutoff Time',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: noteCtrl,
                  maxLines: 2,
                  decoration: const InputDecoration(
                    labelText: 'Special Note',
                    border: OutlineInputBorder(),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Update'),
            ),
          ],
        );
      },
    );

    if (saved != true) return;

    final qty = int.tryParse(qtyCtrl.text.trim()) ?? 0;
    if (qty <= 0) return;

    final id = item['id'];

    final res = await http.put(
      Uri.parse('$kApiBase/chef/food-menu-today/$id'),
      headers: {
        'Accept': 'application/json',
        'Content-Type': 'application/json',
        'Authorization': 'Bearer ${widget.authToken}',
      },
      body: jsonEncode({
        'planned_qty': qty,
        'available_qty': qty,
        'cutoff_time': cutoffCtrl.text.trim(),
        'special_note': noteCtrl.text.trim(),
      }),
    );

    if (!mounted) return;

    if (res.statusCode == 200) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Today menu item updated')));
      _refreshHomeFoodToday();
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Update failed: ${res.statusCode}')),
      );
    }
  }

  Future<void> _deleteFoodTodayItem(Map<String, dynamic> item) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (_) {
        return AlertDialog(
          title: const Text('Delete item?'),
          content: Text(
            'Remove ${(item['item_name'] ?? 'this item').toString()} from today menu?',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Delete'),
            ),
          ],
        );
      },
    );

    if (confirm != true) return;

    final id = item['id'];

    final res = await http.delete(
      Uri.parse('$kApiBase/chef/food-menu-today/$id'),
      headers: {
        'Accept': 'application/json',
        'Authorization': 'Bearer ${widget.authToken}',
      },
    );

    if (!mounted) return;

    if (res.statusCode == 200) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Item removed')));
      _refreshHomeFoodToday();
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Delete failed: ${res.statusCode}')),
      );
    }
  }

  void _refreshHomeFoodOrders() {
    setState(() {
      _homeFoodOrdersF = _fetchHomeFoodOrders();
    });
  }

  Future<List<dynamic>> _fetchHomeFoodOrders() async {
    final res = await http.get(
      Uri.parse('$kApiBase/mobile/chef/home-food-orders'),
      headers: {
        'Accept': 'application/json',
        'Authorization': 'Bearer ${widget.authToken}',
      },
    );

    if (res.statusCode != 200) {
      throw Exception('Home Food orders load failed: ${res.statusCode}');
    }

    final decoded = jsonDecode(res.body);
    if (decoded is Map && decoded['data'] is List) {
      return decoded['data'];
    }

    return [];
  }

  bool _isHomeFoodItemBroadcasted(Map<String, dynamic> item) {
    return (item['broadcast_status'] ?? '').toString() == 'sent' ||
        (item['status'] ?? '').toString() == 'broadcasted' ||
        (item['status'] ?? '').toString() == 'cooking';
  }

  Future<void> _broadcastHomeFoodItem(Map<String, dynamic> item) async {
    final id = _toInt(item['id']);
    if (id <= 0 || _isHomeFoodItemBroadcasted(item)) return;

    final res = await http.post(
      Uri.parse('$kApiBase/chef/food-menu-today/$id/broadcast'),
      headers: {
        'Accept': 'application/json',
        'Authorization': 'Bearer ${widget.authToken}',
      },
    );

    if (!mounted) return;

    if (res.statusCode == 200) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '${(item['item_name'] ?? 'Food item').toString()} broadcasted',
          ),
        ),
      );
      _refreshHomeFoodToday();
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Broadcast failed: ${res.statusCode}')),
      );
    }
  }

  Future<void> _pauseHomeFoodItem(Map<String, dynamic> item) async {
    final id = _toInt(item['id']);
    if (id <= 0) return;

    final res = await http.post(
      Uri.parse('$kApiBase/chef/food-menu-today/$id/pause'),
      headers: {
        'Accept': 'application/json',
        'Authorization': 'Bearer ${widget.authToken}',
      },
    );

    if (!mounted) return;

    if (res.statusCode == 200) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Orders paused for this item')),
      );
      _refreshHomeFoodToday();
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Pause failed: ${res.statusCode}')),
      );
    }
  }

  Future<void> _resumeHomeFoodItem(Map<String, dynamic> item) async {
    final id = _toInt(item['id']);
    if (id <= 0) return;

    final res = await http.post(
      Uri.parse('$kApiBase/chef/food-menu-today/$id/resume'),
      headers: {
        'Accept': 'application/json',
        'Authorization': 'Bearer ${widget.authToken}',
      },
    );

    if (!mounted) return;

    Map<String, dynamic> body = {};

    try {
      body = Map<String, dynamic>.from(jsonDecode(res.body) as Map);
    } catch (_) {}

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          body['message']?.toString() ??
              (res.statusCode == 200 ? 'Orders resumed' : 'Resume failed'),
        ),
      ),
    );

    if (res.statusCode == 200) {
      _refreshHomeFoodToday();
    }
  }

  Future<void> _stopHomeFoodItem(Map<String, dynamic> item) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: const Text('Stop orders?'),
          content: Text(
            'Stop new orders for ${(item['item_name'] ?? 'this item').toString()} today?',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('Stop Orders'),
            ),
          ],
        );
      },
    );

    if (confirmed != true) return;

    final id = _toInt(item['id']);
    if (id <= 0) return;

    final res = await http.post(
      Uri.parse('$kApiBase/chef/food-menu-today/$id/stop'),
      headers: {
        'Accept': 'application/json',
        'Authorization': 'Bearer ${widget.authToken}',
      },
    );

    if (!mounted) return;

    if (res.statusCode == 200) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Orders stopped for this item')),
      );
      _refreshHomeFoodToday();
    } else {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Stop failed: ${res.statusCode}')));
    }
  }

  Future<void> _acceptHomeFoodOrder(int orderId) async {
    final res = await http.post(
      Uri.parse('$kApiBase/mobile/chef/home-food-orders/$orderId/accept'),
      headers: {
        'Accept': 'application/json',
        'Authorization': 'Bearer ${widget.authToken}',
      },
    );

    if (!mounted) return;

    Map<String, dynamic> body = {};
    try {
      body = Map<String, dynamic>.from(jsonDecode(res.body) as Map);
    } catch (_) {}

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          body['message']?.toString() ??
              (res.statusCode == 200
                  ? 'Order accepted successfully'
                  : 'Unable to accept order'),
        ),
      ),
    );

    if (res.statusCode == 200) {
      _refreshHomeFoodOrders();
      _refreshHomeFoodToday();
    }
  }

  Future<void> _completeHomeFoodOrder(int orderId) async {
    final res = await http.post(
      Uri.parse('$kApiBase/mobile/chef/home-food-orders/$orderId/complete'),
      headers: {
        'Accept': 'application/json',
        'Authorization': 'Bearer ${widget.authToken}',
      },
    );

    if (!mounted) return;

    Map<String, dynamic> body = {};

    try {
      body = Map<String, dynamic>.from(jsonDecode(res.body) as Map);
    } catch (_) {}

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          body['message']?.toString() ??
              (res.statusCode == 200
                  ? 'Order completed successfully'
                  : 'Unable to complete order'),
        ),
      ),
    );

    if (res.statusCode == 200) {
      _refreshHomeFoodOrders();
      _refreshHomeFoodToday();
    }
  }

  Future<void> _rejectHomeFoodOrder(Map<String, dynamic> order) async {
    final reasonController = TextEditingController();

    final reason = await showDialog<String>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: const Text('Reject Order'),
          content: TextField(
            controller: reasonController,
            maxLines: 3,
            decoration: const InputDecoration(
              labelText: 'Reason',
              hintText: 'Example: Item unavailable today',
              border: OutlineInputBorder(),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: () {
                final value = reasonController.text.trim();
                if (value.isEmpty) return;
                Navigator.pop(dialogContext, value);
              },
              child: const Text('Reject'),
            ),
          ],
        );
      },
    );

    if (reason == null || reason.isEmpty) return;

    final orderId = _toInt(order['order_id']);
    final res = await http.post(
      Uri.parse('$kApiBase/mobile/chef/home-food-orders/$orderId/reject'),
      headers: {
        'Accept': 'application/json',
        'Authorization': 'Bearer ${widget.authToken}',
        'Content-Type': 'application/json',
      },
      body: jsonEncode({'reason': reason}),
    );

    if (!mounted) return;

    Map<String, dynamic> body = {};
    try {
      body = Map<String, dynamic>.from(jsonDecode(res.body) as Map);
    } catch (_) {}

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          body['message']?.toString() ??
              (res.statusCode == 200
                  ? 'Order rejected'
                  : 'Unable to reject order'),
        ),
      ),
    );

    if (res.statusCode == 200) {
      _refreshHomeFoodOrders();
      _refreshHomeFoodToday();
    }
  }

  Widget _homeFoodOrderStatusPill({
    required String title,
    required int count,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 9),
        decoration: BoxDecoration(
          color: selected ? Colors.orange : Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: Colors.orange.shade300),
        ),
        child: Text(
          '$title $count',
          style: TextStyle(
            color: selected ? Colors.white : Colors.deepOrange,
            fontWeight: FontWeight.w800,
          ),
        ),
      ),
    );
  }

  Widget _buildHomeFoodOrderCard(Map<String, dynamic> order, String status) {
    final orderId = _toInt(order['order_id']);
    final qty = _toInt(order['qty']);
    final total = double.tryParse(order['total']?.toString() ?? '0') ?? 0.0;
    final itemName = (order['item_name'] ?? 'Food Item').toString();
    final reason = (order['cancel_reason'] ?? '').toString();

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFFFFFCFA),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFEADFD5)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(Icons.restaurant_menu, color: Colors.deepOrange),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      itemName,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text('Order #$orderId • Customer #${order['customer_id']}'),
                    Text(
                      '$qty plate${qty == 1 ? '' : 's'} • ₹${total.toStringAsFixed(0)}',
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (status == 'cancelled' && reason.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              'Reason: $reason',
              style: const TextStyle(
                color: Colors.red,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
          const SizedBox(height: 12),
          if (status == 'pending')
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => _rejectHomeFoodOrder(order),
                    child: const Text('REJECT'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: ElevatedButton(
                    onPressed: () => _acceptHomeFoodOrder(orderId),
                    child: const Text('ACCEPT'),
                  ),
                ),
              ],
            )
          else if (status == 'confirmed')
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Align(
                  alignment: Alignment.centerRight,
                  child: Text(
                    '✓ Accepted',
                    style: TextStyle(
                      color: Colors.green,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                ElevatedButton.icon(
                  onPressed: () => _completeHomeFoodOrder(orderId),
                  icon: const Icon(Icons.check_circle_outline),
                  label: const Text('MARK COMPLETED'),
                ),
              ],
            )
          else if (status == 'fulfilled')
            const Align(
              alignment: Alignment.centerRight,
              child: Text(
                '✓ Completed',
                style: TextStyle(
                  color: Colors.green,
                  fontWeight: FontWeight.w800,
                ),
              ),
            )
          else
            const Align(
              alignment: Alignment.centerRight,
              child: Text(
                'Rejected',
                style: TextStyle(
                  color: Colors.red,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
        ],
      ),
    );
  }

  Future<void> _openHomeFoodOrdersDialog(String mealType, String title) async {
    List<dynamic> orders;

    try {
      orders = await (_homeFoodOrdersF ??= _fetchHomeFoodOrders());
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Orders load failed: $e')));
      return;
    }

    final mealOrders = orders
        .where((raw) {
          final order = Map<String, dynamic>.from(raw as Map);
          return (order['meal_type'] ?? '').toString() == mealType;
        })
        .map((raw) => Map<String, dynamic>.from(raw as Map))
        .toList();

    if (!mounted) return;

    int selectedTab = 0;

    await showDialog<void>(
      context: context,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            final pending = mealOrders
                .where((e) => (e['status'] ?? '').toString() == 'pending')
                .toList();
            final accepted = mealOrders
                .where((e) => (e['status'] ?? '').toString() == 'confirmed')
                .toList();
            final completed = mealOrders
                .where((e) => (e['status'] ?? '').toString() == 'fulfilled')
                .toList();
            final rejected = mealOrders
                .where((e) => (e['status'] ?? '').toString() == 'cancelled')
                .toList();

            final visible = selectedTab == 0
                ? pending
                : selectedTab == 1
                ? accepted
                : selectedTab == 2
                ? completed
                : rejected;

            final status = selectedTab == 0
                ? 'pending'
                : selectedTab == 1
                ? 'confirmed'
                : selectedTab == 2
                ? 'fulfilled'
                : 'cancelled';

            return Dialog(
              insetPadding: const EdgeInsets.symmetric(
                horizontal: 18,
                vertical: 28,
              ),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(22),
              ),
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  maxWidth: 560,
                  maxHeight: 650,
                ),
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              '$title Orders',
                              style: const TextStyle(
                                fontSize: 20,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                          ),
                          IconButton(
                            onPressed: () => Navigator.pop(dialogContext),
                            icon: const Icon(Icons.close),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children: [
                            _homeFoodOrderStatusPill(
                              title: 'New',
                              count: pending.length,
                              selected: selectedTab == 0,
                              onTap: () =>
                                  setDialogState(() => selectedTab = 0),
                            ),
                            const SizedBox(width: 8),
                            _homeFoodOrderStatusPill(
                              title: 'Accepted',
                              count: accepted.length,
                              selected: selectedTab == 1,
                              onTap: () =>
                                  setDialogState(() => selectedTab = 1),
                            ),
                            const SizedBox(width: 8),
                            _homeFoodOrderStatusPill(
                              title: 'Completed',
                              count: completed.length,
                              selected: selectedTab == 2,
                              onTap: () =>
                                  setDialogState(() => selectedTab = 2),
                            ),
                            const SizedBox(width: 8),
                            _homeFoodOrderStatusPill(
                              title: 'Rejected',
                              count: rejected.length,
                              selected: selectedTab == 3,
                              onTap: () =>
                                  setDialogState(() => selectedTab = 3),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 14),
                      Expanded(
                        child: visible.isEmpty
                            ? Center(
                                child: Text(
                                  selectedTab == 0
                                      ? 'No new orders'
                                      : selectedTab == 1
                                      ? 'No accepted orders'
                                      : selectedTab == 2
                                      ? 'No completed orders'
                                      : 'No rejected orders',
                                  style: const TextStyle(color: Colors.black54),
                                ),
                              )
                            : ListView(
                                children: visible
                                    .map(
                                      (order) => _buildHomeFoodOrderCard(
                                        order,
                                        status,
                                      ),
                                    )
                                    .toList(),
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

    _refreshHomeFoodOrders();
    _refreshHomeFoodToday();
  }

  Widget _buildHomeFoodTodayWorkflow() {
    final meals = const [
      ['breakfast', 'Breakfast'],
      ['lunch', 'Lunch'],
      ['dinner', 'Dinner'],
      ['snacks', 'Snacks'],
    ];

    return FutureBuilder<List<dynamic>>(
      future: _homeFoodTodayF ??= _fetchHomeFoodToday(),
      builder: (context, menuSnap) {
        if (menuSnap.connectionState == ConnectionState.waiting &&
            !menuSnap.hasData) {
          return const Padding(
            padding: EdgeInsets.all(30),
            child: Center(child: CircularProgressIndicator()),
          );
        }

        if (menuSnap.hasError) {
          return Padding(
            padding: const EdgeInsets.all(20),
            child: Text('Today menu load failed: ${menuSnap.error}'),
          );
        }

        final todayItems = menuSnap.data ?? [];

        return FutureBuilder<List<dynamic>>(
          future: _homeFoodOrdersF ??= _fetchHomeFoodOrders(),
          builder: (context, orderSnap) {
            final allOrders = orderSnap.data ?? [];

            return Column(
              children: meals.map((m) {
                final mealType = m[0];
                final title = m[1];

                final rows = todayItems.where((raw) {
                  final item = Map<String, dynamic>.from(raw as Map);
                  return (item['meal_type'] ?? '').toString() == mealType;
                }).toList();

                final mealOrders = allOrders
                    .where((raw) {
                      final order = Map<String, dynamic>.from(raw as Map);
                      return (order['meal_type'] ?? '').toString() == mealType;
                    })
                    .map((raw) => Map<String, dynamic>.from(raw as Map))
                    .toList();

                final activeOrders = mealOrders.where((order) {
                  final status = (order['status'] ?? '').toString();
                  return status == 'pending' || status == 'confirmed';
                }).toList();

                final orderCount = activeOrders.length;
                final toMake = activeOrders.fold<int>(
                  0,
                  (sum, order) => sum + _toInt(order['qty']),
                );

                final open = _expandedHomeFoodMeal == mealType;

                return Container(
                  margin: const EdgeInsets.only(bottom: 12),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: Colors.black.withOpacity(0.12)),
                    color: Colors.white.withOpacity(0.35),
                  ),
                  child: Column(
                    children: [
                      ListTile(
                        title: Text(
                          title,
                          style: const TextStyle(
                            fontWeight: FontWeight.w900,
                            fontSize: 17,
                          ),
                        ),
                        trailing: Icon(
                          open
                              ? Icons.keyboard_arrow_up
                              : Icons.keyboard_arrow_down,
                        ),
                        onTap: () {
                          setState(() {
                            _expandedHomeFoodMeal = open ? null : mealType;
                          });
                        },
                      ),
                      if (open) ...[
                        if (rows.isEmpty)
                          const Padding(
                            padding: EdgeInsets.fromLTRB(14, 4, 14, 14),
                            child: Text('No items added today'),
                          )
                        else
                          ...rows.map((raw) {
                            final item = Map<String, dynamic>.from(raw as Map);
                            final broadcasted = _isHomeFoodItemBroadcasted(
                              item,
                            );
                            final status = (item['status'] ?? '').toString();
                            final stopped = status == 'stopped';

                            return Padding(
                              padding: const EdgeInsets.fromLTRB(12, 2, 8, 8),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Padding(
                                    padding: EdgeInsets.only(top: 5),
                                    child: Icon(Icons.restaurant_menu),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          (item['item_name'] ?? 'Food Item')
                                              .toString(),
                                          style: const TextStyle(
                                            fontWeight: FontWeight.w800,
                                            fontSize: 16,
                                          ),
                                        ),
                                        const SizedBox(height: 3),
                                        Text(
                                          '${mealType.toUpperCase()} • ₹${item['price'] ?? 0}',
                                        ),
                                        Text(
                                          'Qty: ${item['planned_qty']} • Available: ${item['available_qty']}',
                                        ),
                                        if (stopped)
                                          const Padding(
                                            padding: EdgeInsets.only(top: 3),
                                            child: Text(
                                              'Orders stopped',
                                              style: TextStyle(
                                                color: Colors.red,
                                                fontWeight: FontWeight.w700,
                                              ),
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),
                                  PopupMenuButton<String>(
                                    tooltip: 'Item actions',
                                    icon: const Icon(Icons.more_vert),
                                    onSelected: (action) async {
                                      if (action == 'edit') {
                                        await _openEditFoodTodayDialog(item);
                                      } else if (action == 'delete') {
                                        await _deleteFoodTodayItem(item);
                                      } else if (action == 'broadcast') {
                                        await _broadcastHomeFoodItem(item);
                                      } else if (action == 'pause') {
                                        await _pauseHomeFoodItem(item);
                                      } else if (action == 'resume') {
                                        await _resumeHomeFoodItem(item);
                                      } else if (action == 'stop') {
                                        await _stopHomeFoodItem(item);
                                      }
                                    },
                                    itemBuilder: (_) {
                                      if (status == 'draft') {
                                        return const [
                                          PopupMenuItem<String>(
                                            value: 'edit',
                                            child: Text('Edit'),
                                          ),
                                          PopupMenuItem<String>(
                                            value: 'delete',
                                            child: Text('Delete'),
                                          ),
                                          PopupMenuDivider(),
                                          PopupMenuItem<String>(
                                            value: 'broadcast',
                                            child: Text('Broadcast'),
                                          ),
                                        ];
                                      }

                                      if (status == 'paused') {
                                        return const [
                                          PopupMenuItem<String>(
                                            value: 'edit',
                                            child: Text('Edit'),
                                          ),
                                          PopupMenuItem<String>(
                                            value: 'resume',
                                            child: Text('Resume Orders'),
                                          ),
                                          PopupMenuItem<String>(
                                            value: 'stop',
                                            child: Text('Stop Orders'),
                                          ),
                                          PopupMenuDivider(),
                                          PopupMenuItem<String>(
                                            enabled: false,
                                            value: 'broadcasted',
                                            child: Row(
                                              children: [
                                                Icon(
                                                  Icons.check_circle,
                                                  size: 18,
                                                  color: Colors.green,
                                                ),
                                                SizedBox(width: 8),
                                                Text('Broadcasted'),
                                              ],
                                            ),
                                          ),
                                        ];
                                      }

                                      if (status == 'stopped') {
                                        return const [
                                          PopupMenuItem<String>(
                                            enabled: false,
                                            value: 'stopped',
                                            child: Row(
                                              children: [
                                                Icon(
                                                  Icons.stop_circle_outlined,
                                                  size: 18,
                                                  color: Colors.red,
                                                ),
                                                SizedBox(width: 8),
                                                Text('Orders Stopped'),
                                              ],
                                            ),
                                          ),
                                        ];
                                      }

                                      return const [
                                        PopupMenuItem<String>(
                                          value: 'edit',
                                          child: Text('Edit'),
                                        ),
                                        PopupMenuItem<String>(
                                          value: 'pause',
                                          child: Text('Pause Orders'),
                                        ),
                                        PopupMenuItem<String>(
                                          value: 'stop',
                                          child: Text('Stop Orders'),
                                        ),
                                        PopupMenuDivider(),
                                        PopupMenuItem<String>(
                                          enabled: false,
                                          value: 'broadcasted',
                                          child: Row(
                                            children: [
                                              Icon(
                                                Icons.check_circle,
                                                size: 18,
                                                color: Colors.green,
                                              ),
                                              SizedBox(width: 8),
                                              Text('Broadcasted'),
                                            ],
                                          ),
                                        ),
                                      ];
                                    },
                                  ),
                                ],
                              ),
                            );
                          }),
                        Container(
                          margin: const EdgeInsets.fromLTRB(12, 4, 12, 12),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 10,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFFFFF8F2),
                            borderRadius: BorderRadius.circular(13),
                            border: Border.all(
                              color: Colors.orange.withOpacity(0.30),
                            ),
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: InkWell(
                                  onTap: () => _openHomeFoodOrdersDialog(
                                    mealType,
                                    title,
                                  ),
                                  child: Text(
                                    'Orders $orderCount',
                                    style: const TextStyle(
                                      color: Colors.deepOrange,
                                      fontWeight: FontWeight.w900,
                                    ),
                                  ),
                                ),
                              ),
                              Expanded(
                                child: Text(
                                  'To make: $toMake plates',
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                              Expanded(
                                child: Align(
                                  alignment: Alignment.centerRight,
                                  child: TextButton.icon(
                                    onPressed: () =>
                                        _openAddFoodTodayDialog(mealType),
                                    icon: const Icon(Icons.add, size: 18),
                                    label: const Text('Add Item'),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ],
                  ),
                );
              }).toList(),
            );
          },
        );
      },
    );
  }

  Widget _buildHomeFoodCatalogueCard() {
    return Container(
      margin: const EdgeInsets.only(top: 12),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.black.withOpacity(0.12)),
        color: Colors.white.withOpacity(0.18),
      ),
      child: ExpansionTile(
        leading: const Icon(Icons.restaurant_menu),
        title: const Text(
          'Home Food',
          style: TextStyle(fontWeight: FontWeight.w800),
        ),
        children: [
          FutureBuilder<List<dynamic>>(
            future: _homeFoodCatalogueF,
            builder: (context, snap) {
              if (snap.connectionState == ConnectionState.waiting) {
                return const Padding(
                  padding: EdgeInsets.all(16),
                  child: CircularProgressIndicator(),
                );
              }

              if (snap.hasError) {
                return Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text('Failed: ${snap.error}'),
                );
              }

              final items = snap.data ?? [];

              if (items.isEmpty) {
                return const Padding(
                  padding: EdgeInsets.all(16),
                  child: Text('No Home Food items added yet'),
                );
              }

              return Column(
                children: items.map((raw) {
                  final item = Map<String, dynamic>.from(raw as Map);
                  final name = (item['item_name'] ?? 'Item').toString();
                  final meal = (item['meal_type'] ?? '').toString();
                  final price = (item['price'] ?? '0').toString();

                  return ListTile(
                    title: Text(name),
                    subtitle: Text('$meal • ₹$price'),
                    trailing: ElevatedButton(
                      onPressed: () {
                        // next step: add to food_menu_today
                      },
                      child: const Text('Add Today'),
                    ),
                  );
                }).toList(),
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _buildSupplierDashboard() {
    const bg = Color(0xFFF8F5F0);
    final types = _subscriptionTypes;

    return Container(
      color: bg,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SizedBox.shrink(),

            if (!_homeFoodMode) ...[
              Row(
                children: [
                  Expanded(flex: 4, child: _dashboardChip('Today Orders', '0')),
                  const SizedBox(width: 8),
                  Expanded(flex: 3, child: _dashboardChip('Pending', '0')),
                  const SizedBox(width: 8),
                  Expanded(flex: 3, child: _dashboardChip('Supplied', '0')),
                ],
              ),
              const SizedBox(height: 10),
            ],

            if (!_homeFoodMode) ...[
              _dashboardSearchBox('Search product / variant...'),
              const SizedBox(height: 14),
            ],
            if (_homeFoodMode) ...[
              _buildHomeFoodTodayWorkflow(),
            ] else ...[
              if (types.isEmpty)
                const Center(
                  child: Padding(
                    padding: EdgeInsets.all(24),
                    child: Text('No supply types found'),
                  ),
                )
              else
                ...types.map((e) {
                  final id = e['id'];
                  final name = (e['name'] ?? 'Supply').toString();

                  return Container(
                    margin: const EdgeInsets.only(top: 12),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: Colors.black.withOpacity(0.12)),
                      color: Colors.white.withOpacity(0.18),
                    ),
                    child: Column(
                      children: [
                        InkWell(
                          onTap: () {
                            final typeId = id is int
                                ? id
                                : int.tryParse(id.toString()) ?? 0;

                            setState(() {
                              _expandedSupplyTypeId =
                                  _expandedSupplyTypeId == typeId
                                  ? null
                                  : typeId;
                            });
                          },
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 16,
                            ),
                            child: Row(
                              children: [
                                const Icon(Icons.inventory_2_outlined),
                                const SizedBox(width: 14),
                                Expanded(
                                  child: Text(
                                    name,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ),
                                Icon(
                                  _expandedSupplyTypeId ==
                                          (id is int
                                              ? id
                                              : int.tryParse(id.toString()) ??
                                                    0)
                                      ? Icons.keyboard_arrow_up
                                      : Icons.keyboard_arrow_down,
                                ),
                              ],
                            ),
                          ),
                        ),

                        if (_expandedSupplyTypeId ==
                            (id is int ? id : int.tryParse(id.toString()) ?? 0))
                          _supplierOrdersBody(id),
                      ],
                    ),
                  );
                }).toList(),
            ],
          ],
        ),
      ),
    );
  }

  Widget _supplierOrdersBody(dynamic rawId) {
    final int typeId = rawId is int
        ? rawId
        : int.tryParse(rawId.toString()) ?? 0;

    final now = DateTime.now();
    final todayStr =
        '${now.year.toString().padLeft(4, '0')}-'
        '${now.month.toString().padLeft(2, '0')}-'
        '${now.day.toString().padLeft(2, '0')}';

    _supplierTodayOrdersF ??= _apiSupplies.fetchOrders(
      subscriptionTypeId: typeId,
      status: 'today',
      deliveryDate: todayStr,
    );

    return FutureBuilder<List<dynamic>>(
      future: _supplierTodayOrdersF,
      builder: (context, snap) {
        if (snap.connectionState == ConnectionState.waiting) {
          return const Padding(
            padding: EdgeInsets.all(18),
            child: Center(child: CircularProgressIndicator()),
          );
        }

        if (snap.hasError) {
          return Padding(
            padding: const EdgeInsets.all(16),
            child: Text('Failed: ${snap.error}'),
          );
        }

        final rows = snap.data ?? [];

        if (rows.isEmpty) {
          return const Padding(
            padding: EdgeInsets.all(16),
            child: Text('No supplier orders today'),
          );
        }

        final Map<int, int> qtyMap = {};
        final Map<int, bool> changedMap = {};

        int rowId(dynamic r, int index) {
          return int.tryParse(
                (r['id'] ??
                        r['order_item_id'] ??
                        r['order_id'] ??
                        r['variant_id'] ??
                        index)
                    .toString(),
              ) ??
              index;
        }

        int readQty(dynamic r) {
          final raw = r['qty'] ?? r['quantity'] ?? r['required_qty'] ?? 0;
          if (raw is num) return raw.round();
          return int.tryParse(raw.toString()) ?? 0;
        }

        return StatefulBuilder(
          builder: (context, setInnerState) {
            int totalQty = 0;
            final children = <Widget>[];

            for (int i = 0; i < rows.length; i++) {
              final r = rows[i];
              final id = rowId(r, i);
              qtyMap.putIfAbsent(id, () => readQty(r));
              totalQty += qtyMap[id] ?? 0;

              final productTitle =
                  (r['product_title'] ??
                          r['product_name'] ??
                          r['name'] ??
                          'Product')
                      .toString()
                      .trim();

              final variantTitle =
                  (r['variant_title'] ?? r['variant_name'] ?? '')
                      .toString()
                      .trim();

              final title = variantTitle.isNotEmpty
                  ? variantTitle
                  : productTitle;

              final imageUrl =
                  (r['img_src'] ?? r['image'] ?? r['image_url'] ?? '')
                      .toString();

              children.add(
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
                  child: Row(
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(12),
                        child: Container(
                          width: 58,
                          height: 58,
                          color: const Color(0xFFF3E2B8),
                          child: imageUrl.isNotEmpty
                              ? Image.network(imageUrl, fit: BoxFit.cover)
                              : const Icon(Icons.inventory_2_outlined),
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              title,
                              style: const TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Row(
                              children: [
                                const Text(
                                  'Daily',
                                  style: TextStyle(color: Colors.black54),
                                ),
                                const SizedBox(width: 12),
                                const Text(
                                  'Active',
                                  style: TextStyle(color: Colors.black54),
                                ),
                                const SizedBox(width: 16),
                                InkWell(
                                  onTap: () {
                                    setInnerState(() {
                                      final old = qtyMap[id] ?? 0;
                                      if (old > 0) qtyMap[id] = old - 1;
                                      changedMap[id] = true;
                                    });
                                  },
                                  child: const Padding(
                                    padding: EdgeInsets.symmetric(
                                      horizontal: 4,
                                      vertical: 2,
                                    ),
                                    child: Text(
                                      '−',
                                      style: TextStyle(
                                        fontSize: 24,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                ),
                                Text(
                                  '${qtyMap[id] ?? 0} pcs',
                                  style: const TextStyle(
                                    fontSize: 17,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                InkWell(
                                  onTap: () {
                                    setInnerState(() {
                                      qtyMap[id] = (qtyMap[id] ?? 0) + 1;
                                      changedMap[id] = true;
                                    });
                                  },
                                  child: const Padding(
                                    padding: EdgeInsets.symmetric(
                                      horizontal: 4,
                                      vertical: 2,
                                    ),
                                    child: Text(
                                      '+',
                                      style: TextStyle(
                                        fontSize: 22,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              );
            }

            return Container(
              margin: const EdgeInsets.fromLTRB(10, 8, 10, 10),
              padding: const EdgeInsets.fromLTRB(10, 10, 10, 14),
              decoration: BoxDecoration(
                color: const Color(0xFFFFEFE5),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: Colors.black.withOpacity(0.08)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      const Expanded(
                        child: Text(
                          'Today supplier orders',
                          style: TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 15,
                          ),
                        ),
                      ),
                      Text(
                        '$totalQty pcs',
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                    ],
                  ),
                  const Divider(height: 22),
                  ...children,
                  const Divider(height: 22),
                  Row(
                    children: [
                      OutlinedButton.icon(
                        onPressed: () {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text('Add item action pending'),
                            ),
                          );
                        },
                        icon: const Icon(Icons.add),
                        label: const Text('Add Item'),
                      ),
                      const Spacer(),
                      ElevatedButton(
                        onPressed: () async {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text(
                                'Supplier quantities ready to save',
                              ),
                            ),
                          );
                        },
                        child: const Text('Save'),
                      ),
                    ],
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildZoneManagerDashboard() {
    const bg = Color(0xFFF8F5F0);

    return Container(
      color: bg,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Zone: ${_zoneId ?? "Z?"} • Manager Dashboard',
              style: const TextStyle(fontSize: 13),
            ),
            const SizedBox(height: 14),

            Row(
              children: [
                Expanded(
                  child: _zoneActionTile(
                    icon: Icons.verified_user_outlined,
                    title: 'Service Approvals',
                    onTap: () {
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => ServiceApprovalsScreen(
                            apiBaseUrl: widget.apiBaseUrl,
                            authToken: widget.authToken,
                          ),
                        ),
                      );
                    },
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _zoneActionTile(
                    icon: Icons.receipt_long_outlined,
                    title: 'Payments Received',
                    onTap: () {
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
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),

            Row(
              children: [
                Expanded(
                  child: _zoneActionTile(
                    icon: Icons.people_alt_outlined,
                    title: 'Customer Changes',
                    onTap: () {
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => CustomerChangesScreen(
                            authToken: widget.authToken,
                          ),
                        ),
                      );
                    },
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _zoneActionTile(
                    icon: Icons.notifications_outlined,
                    title: 'Send Notifications',
                    onTap: () {
                      setState(() => _showLeftMenu = true);
                    },
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),

            Row(
              children: [
                Expanded(
                  child: _zoneActionTile(
                    icon: Icons.analytics_outlined,
                    title: 'Reconcile Reports',
                    onTap: () {
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => ReconcileReportsScreen(),
                        ),
                      );
                    },
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _zoneActionTile(
                    icon: Icons.description_outlined,
                    title: 'Invoice Reports',
                    onTap: _openMilkInvoiceReports,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _dashboardSearchBox(String hint) {
    return Container(
      height: 44,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.black.withOpacity(0.12)),
        color: Colors.white.withOpacity(0.18),
      ),
      child: Row(
        children: [
          const Icon(Icons.search, size: 18),
          const SizedBox(width: 8),
          Text(hint, style: const TextStyle(color: Colors.black54)),
        ],
      ),
    );
  }

  Widget _deliverySampleCard(String title, String subline) {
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
          const Icon(Icons.person_outline),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 4),
                Text(
                  subline,
                  style: const TextStyle(fontSize: 12, color: Colors.black54),
                ),
              ],
            ),
          ),
          const Icon(Icons.chevron_right),
        ],
      ),
    );
  }

  Widget _supplierSampleCard(String title, String subline) {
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
          const Icon(Icons.inventory_2_outlined),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 4),
                Text(
                  subline,
                  style: const TextStyle(fontSize: 12, color: Colors.black54),
                ),
              ],
            ),
          ),
          OutlinedButton(onPressed: null, child: const Text('Enter')),
        ],
      ),
    );
  }

  Widget _zoneActionTile({
    required IconData icon,
    required String title,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        height: 110,
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: Colors.black.withOpacity(0.12)),
          color: Colors.white.withOpacity(0.22),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, size: 26, color: Colors.black54),
            const Spacer(),
            Text(
              title,
              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14),
            ),
          ],
        ),
      ),
    );
  }

  Future<List<SubscriptionTypeOption>> _fetchVendorTypeAndSubTypes() async {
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

  Future<List<ProductRow>> _fetchVendorProductsForSubType(String subTypeId) {
    return _vendorProductsBySubTypeFutures.putIfAbsent(
      subTypeId,
      () => _fetchVendorProductsForSubTypeUncached(subTypeId),
    );
  }

  Future<List<ProductRow>> _fetchVendorProductsForSubTypeUncached(
    String subTypeId,
  ) async {
    final response = await _vendorClient.get(
      Uri.parse('$kApiBase/products/$subTypeId'),
    );
    if (response.statusCode != 200) {
      _vendorProductsBySubTypeFutures.remove(subTypeId);
      throw Exception('Failed to load products');
    }
    final data = jsonDecode(response.body);
    final List productsData = data['data'] as List? ?? [];
    double toDouble(dynamic v) => double.tryParse(v?.toString() ?? '') ?? 0.0;

    final groupedRows = await Future.wait(
      productsData.map<Future<List<ProductRow>>>((prod) async {
        final productId = prod['product_id'].toString();
        final name = prod['title']?.toString() ?? '';
        final mrp = toDouble(prod['mrp']);
        final discountPercent = toDouble(prod['discount_percent']);
        final discountAmount = toDouble(prod['discount_amount']);
        final costPrice = toDouble(prod['cost_price']);

        final variants = await _vendorVariantFuturesByProductId.putIfAbsent(
          productId,
          () async {
            final vResp = await _vendorClient.get(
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

  Widget _buildVendorProductRow(SubscriptionTypeOption type, ProductRow row) {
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
                _openVendorProductConfigDialog(type, row); // 👈 open dialog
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

  void _openVendorProductConfigDialog(
    SubscriptionTypeOption type,
    ProductRow row,
  ) {
    final TextEditingController qtyController = TextEditingController(
      text: row.qty.toString(),
    );

    String selectedUnit = row.unit.isNotEmpty ? row.unit : 'Kg';
    String selectedFrequency = ''; // start empty
    // Default start date = tomorrow (greater than today)
    final now = DateTime.now();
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
                final now = DateTime.now();
                return DateTime(now.year, now.month, now.day);
              }

              Future<void> pickStartDate() async {
                final today = _todayDate();

                final picked = await showDatePicker(
                  context: ctx,
                  // if a valid future startDate already selected, keep it
                  initialDate:
                      (startDate != null && !startDate!.isBefore(today))
                      ? startDate!
                      : today,
                  firstDate: today, // 🚫 block past dates
                  lastDate: DateTime(2032),
                );

                if (picked != null) {
                  if (picked.isBefore(today)) {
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
                                  final now = DateTime.now();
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

                                if (sd.isBefore(today)) {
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

                                // ✅ 3) ACTION ROUTING
                                // If Resume / Restart → call API directly and reload tab

                                // Otherwise keep your existing Save flow (Edit/Pause/Cancel)
                                final ok = await _submitVendorSelectedProducts([
                                  type,
                                ]);

                                if (!mounted) return;

                                if (ok) {
                                  Navigator.of(dialogCtx).pop();
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    const SnackBar(
                                      content: Text('Supplier item saved'),
                                    ),
                                  );
                                  _refreshAll();
                                }
                              },

                              child: const Text('Save Subscription'),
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

  void _openVendorAddSubscriptionModal({bool editMode = false}) {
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
                    _vendorTypesFuture ??
                    (_vendorTypesFuture = _fetchVendorTypeAndSubTypes()),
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
                                _vendorTypesFuture =
                                    _fetchVendorTypeAndSubTypes(); // ✅
                              });
                            },

                            child: const Text('Retry'),
                          ),
                        ],
                      ),
                    );
                  }

                  final allTypes = snapshot.data ?? [];

                  // Subscription categories already belonging to this supplier.
                  final addedTypeNames = _subscriptionTypes
                      .whereType<Map>()
                      .map(
                        (item) => _normalizeSubscriptionTypeName(
                          (item['name'] ?? '').toString(),
                        ),
                      )
                      .where((name) => name.isNotEmpty)
                      .toSet();

                  // Home Food is already displayed as a supplier tab.
                  addedTypeNames.add(
                    _normalizeSubscriptionTypeName('Home Food'),
                  );

                  final types = allTypes.where((type) {
                    final normalizedName = _normalizeSubscriptionTypeName(
                      type.name,
                    );

                    final alreadyAdded = addedTypeNames.contains(
                      normalizedName,
                    );

                    // Edit mode: show only added types.
                    // Add mode: show only remaining types.
                    return editMode ? alreadyAdded : !alreadyAdded;
                  }).toList();

                  return StatefulBuilder(
                    builder: (ctx, setModalState) {
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          // =================== HEADER ===================
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  editMode
                                      ? 'Edit Subscription'
                                      : 'Add Subscription',
                                  style: const TextStyle(
                                    fontSize: 18,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                              IconButton(
                                icon: const Icon(Icons.close),
                                onPressed: () => Navigator.of(ctx).pop(),
                              ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Text(
                            editMode
                                ? 'Select one of your existing subscription types and add or manage its items.'
                                : 'Select a new subscription type that has not been added yet.',
                            style: const TextStyle(
                              fontSize: 12,
                              color: Colors.black54,
                            ),
                          ),
                          const SizedBox(height: 12),

                          // =================== LIST OF TYPES ===================
                          Expanded(
                            child: types.isEmpty
                                ? Center(
                                    child: Column(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(
                                          editMode
                                              ? Icons.edit_note_outlined
                                              : Icons.check_circle_outline,
                                          size: 48,
                                          color: Colors.orange.shade300,
                                        ),
                                        const SizedBox(height: 12),
                                        Text(
                                          editMode
                                              ? 'No existing subscriptions found'
                                              : 'All available subscription types are already added',
                                          textAlign: TextAlign.center,
                                          style: const TextStyle(
                                            fontWeight: FontWeight.w700,
                                            color: Colors.black54,
                                          ),
                                        ),
                                      ],
                                    ),
                                  )
                                : ListView.builder(
                                    itemCount: types.length,
                                    itemBuilder: (context, index) {
                                      final type = types[index];

                                      return Card(
                                        elevation: 0,
                                        margin: const EdgeInsets.only(
                                          bottom: 8,
                                        ),
                                        shape: RoundedRectangleBorder(
                                          borderRadius: BorderRadius.circular(
                                            14,
                                          ),
                                          side: BorderSide(
                                            color: Colors.grey.shade300,
                                            width: 0.7,
                                          ),
                                        ),
                                        child: ExpansionTile(
                                          leading: const Icon(
                                            Icons.category_outlined,
                                          ),
                                          title: Text(
                                            type.name,
                                            style: const TextStyle(
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                          childrenPadding:
                                              const EdgeInsets.fromLTRB(
                                                16,
                                                0,
                                                16,
                                                12,
                                              ),
                                          children: [
                                            // ---------- SUB-TYPES AS CHIPS ----------
                                            if (type.subTypes.isEmpty)
                                              const Text(
                                                'No sub-types available',
                                                style: TextStyle(fontSize: 13),
                                              )
                                            else
                                              Column(
                                                crossAxisAlignment:
                                                    CrossAxisAlignment.start,
                                                children: [
                                                  const Text(
                                                    'Sub-types',
                                                    style: TextStyle(
                                                      fontSize: 13,
                                                      fontWeight:
                                                          FontWeight.w600,
                                                    ),
                                                  ),
                                                  const SizedBox(height: 6),
                                                  Wrap(
                                                    spacing: 8,
                                                    runSpacing: 8,
                                                    children: type.subTypes.map((
                                                      s,
                                                    ) {
                                                      final bool selected =
                                                          type.selectedSubTypeId ==
                                                          s.id;
                                                      return ChoiceChip(
                                                        label: Text(s.name),
                                                        selected: selected,
                                                        onSelected: (_) async {
                                                          setModalState(() {
                                                            type.selectedSubTypeId =
                                                                s.id;
                                                            type.isLoadingProducts =
                                                                true;
                                                            type.products = [];
                                                          });

                                                          try {
                                                            final rows =
                                                                await _fetchVendorProductsForSubType(
                                                                  s.id,
                                                                );
                                                            setModalState(() {
                                                              type.products =
                                                                  rows;
                                                              type.isLoadingProducts =
                                                                  false;
                                                            });
                                                          } catch (_) {
                                                            setModalState(() {
                                                              type.products =
                                                                  [];
                                                              type.isLoadingProducts =
                                                                  false;
                                                            });
                                                          }
                                                        },
                                                      );
                                                    }).toList(),
                                                  ),
                                                ],
                                              ),

                                            const SizedBox(height: 10),

                                            // =================== PRODUCTS TABLE ===================
                                            if (type.selectedSubTypeId != null)
                                              SizedBox(
                                                height: 220,
                                                child: Column(
                                                  children: [
                                                    // HEADER ROW
                                                    Container(
                                                      padding:
                                                          const EdgeInsets.symmetric(
                                                            vertical: 8,
                                                            horizontal: 8,
                                                          ),
                                                      color: Colors
                                                          .orange
                                                          .shade200,
                                                      child: const Row(
                                                        children: [
                                                          // Checkbox spacer
                                                          SizedBox(
                                                            width: 24,
                                                            child: SizedBox(),
                                                          ),

                                                          // 1. Product (product + variant + unit)
                                                          Expanded(
                                                            flex: 3,
                                                            child: Text(
                                                              'Product',
                                                              style: TextStyle(
                                                                fontWeight:
                                                                    FontWeight
                                                                        .bold,
                                                              ),
                                                            ),
                                                          ),

                                                          // 2. MRP
                                                          Expanded(
                                                            child: Text(
                                                              'MRP',
                                                              style: TextStyle(
                                                                fontWeight:
                                                                    FontWeight
                                                                        .bold,
                                                              ),
                                                            ),
                                                          ),

                                                          // 3. Discount (percentage or ₹)
                                                          Expanded(
                                                            child: Text(
                                                              'Discount',
                                                              style: TextStyle(
                                                                fontWeight:
                                                                    FontWeight
                                                                        .bold,
                                                              ),
                                                            ),
                                                          ),

                                                          // 4. Final Rate (old Cost Price)
                                                          Expanded(
                                                            child: Text(
                                                              'Final Rate',
                                                              style: TextStyle(
                                                                fontWeight:
                                                                    FontWeight
                                                                        .bold,
                                                              ),
                                                            ),
                                                          ),
                                                        ],
                                                      ),
                                                    ),
                                                    const Divider(height: 1),

                                                    // DATA ROWS
                                                    Expanded(
                                                      child:
                                                          type.isLoadingProducts
                                                          ? const Center(
                                                              child:
                                                                  CircularProgressIndicator(),
                                                            )
                                                          : type
                                                                .products
                                                                .isEmpty
                                                          ? const Center(
                                                              child: Text(
                                                                'No products for this sub-type',
                                                                style:
                                                                    TextStyle(
                                                                      fontSize:
                                                                          13,
                                                                    ),
                                                              ),
                                                            )
                                                          : ListView.builder(
                                                              itemCount: type
                                                                  .products
                                                                  .length,
                                                              itemBuilder: (context, idx) {
                                                                final p = type
                                                                    .products[idx];

                                                                return Container(
                                                                  padding:
                                                                      const EdgeInsets.symmetric(
                                                                        vertical:
                                                                            6,
                                                                        horizontal:
                                                                            8,
                                                                      ),
                                                                  decoration: BoxDecoration(
                                                                    border: Border(
                                                                      bottom: BorderSide(
                                                                        color: Colors
                                                                            .grey
                                                                            .shade300,
                                                                      ),
                                                                    ),
                                                                  ),
                                                                  child:
                                                                      _buildVendorProductRow(
                                                                        type,
                                                                        p,
                                                                      ),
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

  bool _isHomeFoodType(SubscriptionTypeOption type) {
    return type.name.toLowerCase().replaceAll('-', ' ').contains('home food');
  }

  String _mealTypeFromSubType(SubscriptionTypeOption type) {
    final sub = type.subTypes
        .where((s) => s.id == type.selectedSubTypeId)
        .map((s) => s.name.toLowerCase())
        .firstOrNull;

    if (sub == null) return 'snacks';

    if (sub.contains('breakfast')) return 'breakfast';
    if (sub.contains('lunch')) return 'lunch';
    if (sub.contains('dinner')) return 'dinner';
    if (sub.contains('snack')) return 'snacks';
    if (sub.contains('festival')) return 'snacks';

    return 'snacks';
  }

  Future<bool> _submitHomeFoodSelectedProducts(
    List<SubscriptionTypeOption> types,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    final token = prefs.getString('auth_token');

    if (token == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Not logged in. Please login again.')),
      );
      return false;
    }

    final selectedRows = <Map<String, dynamic>>[];

    for (final type in types.where(_isHomeFoodType)) {
      final mealType = _mealTypeFromSubType(type);

      for (final p in type.products.where((p) => p.selected)) {
        final title = p.variantTitle.isNotEmpty
            ? '${p.name} – ${p.variantTitle}'
            : p.name;

        selectedRows.add({
          'menu_date': DateUtil.toApi(p.startDate ?? DateTime.now()),
          'meal_type': mealType,
          'product_id': p.productId,
          'variant_id': p.variantId,
          'title': title,
          'description': null,
          'price': p.costPrice > 0 ? p.costPrice : p.price,
          'is_veg': true,
          'available_qty': p.qty.toInt(),
        });
      }
    }

    if (selectedRows.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please select at least one Home Food item'),
        ),
      );
      return false;
    }

    for (final payload in selectedRows) {
      final resp = await _vendorClient.post(
        Uri.parse('$kApiBase/chef/food-menus'),
        headers: {
          'Accept': 'application/json',
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $token',
        },
        body: jsonEncode(payload),
      );

      if (resp.statusCode != 200 && resp.statusCode != 201) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Home Food save failed: ${resp.statusCode}')),
        );
        return false;
      }
    }

    return true;
  }

  Future<bool> _submitVendorSelectedProducts(
    List<SubscriptionTypeOption> types,
  ) async {
    final hasSelectedHomeFoodItems = types
        .where(_isHomeFoodType)
        .any((type) => type.products.any((p) => p.selected));

    if (hasSelectedHomeFoodItems) {
      return await _submitHomeFoodSelectedProducts(types);
    }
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
    final uri = Uri.parse('$kApiBase/my-subscriptionsR');

    final payload = {'party_type': 'supplier', 'items': items};

    print('SUBMIT ITEMS: ${jsonEncode(payload)}');

    final resp = await _vendorClient.post(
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
      _refreshAll();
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

class _MyJobsCombinedTopTabs extends StatelessWidget {
  final int selectedIndex;
  final ValueChanged<int> onChanged;

  const _MyJobsCombinedTopTabs({
    required this.selectedIndex,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    Widget tab(String text, int index) {
      final selected = selectedIndex == index;

      return Expanded(
        child: InkWell(
          onTap: () => onChanged(index),
          child: Container(
            height: 46,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: selected ? Colors.orange : Colors.white,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: Colors.orange.withOpacity(0.35)),
            ),
            child: Text(
              text,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: selected ? Colors.white : Colors.orange,
                fontWeight: FontWeight.w800,
                fontSize: 13,
              ),
            ),
          ),
        ),
      );
    }

    return Container(
      color: const Color(0xFFF8F5F0),
      padding: const EdgeInsets.fromLTRB(14, 8, 14, 8),
      child: Row(
        children: [
          tab('My Supplies', 0),
          const SizedBox(width: 8),
          tab('My Deliveries', 1),
          const SizedBox(width: 8),
          tab('My Services', 2),
        ],
      ),
    );
  }
}

class _DeliveryTopTabs extends StatelessWidget {
  const _DeliveryTopTabs();

  @override
  Widget build(BuildContext context) {
    return Container(
      color: const Color(0xFFF8F5F0),
      padding: const EdgeInsets.fromLTRB(14, 2, 14, 0),
      child: Row(
        children: [
          Expanded(
            child: Container(
              height: 46,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: Colors.orange,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: Colors.orange.withOpacity(0.35)),
              ),
              child: const Text(
                'My Services',
                style: TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ),
          const SizedBox(width: 10),
          const Expanded(child: SizedBox()),
        ],
      ),
    );
  }
}

class _SupplierTopTabs extends StatelessWidget {
  final int selectedIndex;
  final ValueChanged<int> onChanged;

  const _SupplierTopTabs({
    required this.selectedIndex,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    Widget tab(String text, int index) {
      final selected = selectedIndex == index;

      return Expanded(
        child: InkWell(
          onTap: () => onChanged(index),
          child: Container(
            height: 46,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: selected ? Colors.orange : Colors.white,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: Colors.orange.withOpacity(0.35)),
            ),
            child: Text(
              text,
              style: TextStyle(
                color: selected ? Colors.white : Colors.orange,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
        ),
      );
    }

    return Container(
      color: const Color(0xFFF8F5F0),
      padding: const EdgeInsets.fromLTRB(14, 8, 14, 8),
      child: Row(
        children: [
          tab('My Supplies', 0),
          const SizedBox(width: 10),
          tab('My Services', 1),
        ],
      ),
    );
  }
}
