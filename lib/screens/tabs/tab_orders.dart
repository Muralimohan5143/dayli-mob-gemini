import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import '../order_details_screen.dart';
import 'package:intl/intl.dart';

// --------------- MODELS -----------------

enum OrderStatus { pending, approved, outForDelivery, delivered, cancelled }

extension OrderStatusX on OrderStatus {
  String get label {
    switch (this) {
      case OrderStatus.pending:
        return 'Pending';
      case OrderStatus.approved:
        return 'Confirmed'; // 👈 renamed label
      case OrderStatus.outForDelivery:
        return 'Out for Delivery';
      case OrderStatus.delivered:
        return 'Fulfilled'; // 👈 renamed label
      case OrderStatus.cancelled:
        return 'Cancelled';
    }
  }

  Color get color {
    switch (this) {
      case OrderStatus.pending:
        return Colors.orange;
      case OrderStatus.approved:
        return Colors.blueGrey;
      case OrderStatus.outForDelivery:
        return Colors.indigo;
      case OrderStatus.delivered:
        return Colors.green;
      case OrderStatus.cancelled:
        return Colors.red;
    }
  }
}

OrderStatus _statusFromApi(String? status) {
  switch (status) {
    case 'pending':
      return OrderStatus.pending;
    case 'confirmed':
      return OrderStatus.approved; // Confirmed
    case 'fulfilled':
      return OrderStatus.delivered; // Fulfilled
    case 'cancelled':
      return OrderStatus.cancelled;
    default:
      return OrderStatus.pending;
  }
}

class OrderItem {
  final String name;
  final int qty;
  const OrderItem({required this.name, required this.qty});
}

class OrderModel {
  /// Numeric ID from DB (orders.id) – used for /api/orders/{id}
  final int dbId;

  /// Display ID (Shopify number like "#1265")
  final String id;

  final String customerName;
  final String phone;
  final String addressLine;
  final String nagar; // locality/cluster
  final DateTime scheduledFor; // created_at for now
  final OrderStatus status;
  final List<OrderItem> items;

  const OrderModel({
    required this.dbId,
    required this.id,
    required this.customerName,
    required this.phone,
    required this.addressLine,
    required this.nagar,
    required this.scheduledFor,
    required this.status,
    required this.items,
  });

  /// Build from /api/my-orders JSON
  factory OrderModel.fromJson(Map<String, dynamic> json) {
    Map<String, dynamic> meta = <String, dynamic>{};

    final rawMeta = json['meta'];
    if (rawMeta is Map<String, dynamic>) {
      meta = rawMeta;
    } else if (rawMeta is String && rawMeta.isNotEmpty) {
      try {
        final decoded = jsonDecode(rawMeta);
        if (decoded is Map<String, dynamic>) meta = decoded;
      } catch (_) {}
    }

    final createdAtStr = json['created_at']?.toString();
    final createdAt = createdAtStr != null
        ? DateTime.parse(createdAtStr)
        : DateTime.now();

    // If you later include customer name / address in meta, map here:
    final customerName = meta['customer_name']?.toString() ?? 'My Order';
    final phone = meta['phone']?.toString() ?? '';
    final addressLine = meta['address']?.toString() ?? 'Address coming soon';
    final nagar = meta['nagar']?.toString() ?? 'My Area';

    // Items: if you later send from API, parse; for now, 1 dummy item.
    final List<OrderItem> items = [];
    if (meta['items'] is List) {
      for (final it in (meta['items'] as List)) {
        if (it is Map<String, dynamic>) {
          items.add(
            OrderItem(
              name: it['title']?.toString() ?? 'Item',
              qty: (it['quantity'] as int?) ?? 1,
            ),
          );
        }
      }
    }
    if (items.isEmpty) {
      items.add(const OrderItem(name: 'Order items', qty: 1));
    }

    final int dbId = json['id'] is int
        ? json['id'] as int
        : int.tryParse(json['id']?.toString() ?? '0') ?? 0;

    return OrderModel(
      dbId: dbId,
      // Display id: Shopify order number like "#1265"
      id: json['number']?.toString() ?? 'ORD-${dbId.toString()}',
      customerName: customerName,
      phone: phone,
      addressLine: addressLine,
      nagar: nagar,
      scheduledFor: createdAt,
      status: _statusFromApi(json['status']?.toString()),
      items: items,
    );
  }
}

class ClusterGroup {
  final String nagar;
  final List<OrderModel> orders;
  const ClusterGroup(this.nagar, this.orders);
}

// --------------- REPOSITORY (REAL API) -----------------

class OrdersRepository {
  final String apiBaseUrl;
  final String authToken;

  OrdersRepository({required this.apiBaseUrl, required this.authToken});

  static const List<String> _nagars = <String>[
    'Sindhu Estate',
    'Malla Reddy Venture',
    'Nandyal Checkpost',
    'Lakshmi Nagar',
    'Srinivasa Colony',
  ];

  // Fetch ALL orders once from API, then filter by tab/status/search locally.
  Future<List<OrderModel>> fetchOrders({
    required OrderStatus tabStatus,
    required DateTime day,
    required int page,
    String search = '',
    String? nagar,
    String sortBy = 'time', // time | name
  }) async {
    // Very simple paging: only page 0 loads, others return empty
    if (page > 0) return [];

    final uri = Uri.parse('$apiBaseUrl/my-orders');

    final res = await http.get(
      uri,
      headers: {
        'Accept': 'application/json',
        'Authorization': 'Bearer $authToken',
      },
    );

    debugPrint('my-orders status=${res.statusCode}');
    debugPrint('my-orders body=${res.body}');

    if (res.statusCode != 200) {
      throw Exception('Failed to load orders: ${res.body}');
    }

    final decoded = json.decode(res.body);

    // 👇 Handle both: [ ... ]  OR  { "data": [ ... ] }
    final List<dynamic> raw;
    if (decoded is List) {
      raw = decoded;
    } else if (decoded is Map<String, dynamic> && decoded['data'] is List) {
      raw = decoded['data'] as List<dynamic>;
    } else {
      // unexpected shape – bail out
      throw Exception(
        'Unexpected my-orders JSON shape: ${decoded.runtimeType}',
      );
    }

    List<OrderModel> all = raw
        .map((e) => OrderModel.fromJson(e as Map<String, dynamic>))
        .toList();

    // 👇 for now, **no filters removed by mistake**
    // If you want to see *all* orders, comment out all filters, then add back.

    // 1) Filter by status (tab)
    all = all.where((o) => o.status == tabStatus).toList();

    // 2) (DATE FILTER REMOVED FOR NOW)

    // 3) Optional: filter by nagar
    if (nagar != null && nagar.isNotEmpty) {
      all = all.where((o) => o.nagar == nagar).toList();
    }

    // 4) search filter
    final q = search.trim().toLowerCase();
    if (q.isNotEmpty) {
      all = all.where((o) {
        return o.customerName.toLowerCase().contains(q) ||
            o.id.toLowerCase().contains(q) ||
            o.nagar.toLowerCase().contains(q);
      }).toList();
    }

    // 5) sort
    if (sortBy == 'name') {
      all.sort((a, b) => a.customerName.compareTo(b.customerName));
    } else {
      all.sort((a, b) => a.scheduledFor.compareTo(b.scheduledFor));
    }

    debugPrint('my-orders parsed count = ${all.length}');
    return all;
  }

  List<String> getAllNagars() => _nagars;
}

// --------------- PAGE -----------------

class TabOrders extends StatefulWidget {
  /// 👇 Pass your API base URL (e.g. https://ops.dayli.in) and auth token
  final String apiBaseUrl;
  final String authToken;

  const TabOrders({
    super.key,
    required this.apiBaseUrl,
    required this.authToken,
  });

  @override
  State<TabOrders> createState() => _OrdersPageState();
}

class _OrdersPageState extends State<TabOrders> with TickerProviderStateMixin {
  late final TabController _tabs;
  late final OrdersRepository _repo;

  // UI State
  DateTime _currentDay = DateTime.now();
  String _search = '';
  String? _selectedNagar;
  String _sortBy = 'time';

  // Data State per tab (4 tabs now)
  final Map<int, List<OrderModel>> _pages = {
    0: <OrderModel>[],
    1: <OrderModel>[],
    2: <OrderModel>[],
    3: <OrderModel>[],
  };
  final Map<int, int> _pageIndex = {0: 0, 1: 0, 2: 0, 3: 0};
  final Map<int, bool> _isLoading = {0: false, 1: false, 2: false, 3: false};
  final Map<int, bool> _hasMore = {0: true, 1: true, 2: true, 3: true};

  final ScrollController _scroll = ScrollController();
  Timer? _debounce;

  // Selection mode
  final Set<String> _selectedIds = <String>{};

  void _openOrderDetailsModal(OrderModel summary) {
    showDialog(
      context: context,
      barrierDismissible: true,
      builder: (ctx) {
        final size = MediaQuery.of(ctx).size;

        return Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: size.width * 0.95,
              maxHeight: size.height * 0.9,
            ),
            child: Material(
              borderRadius: BorderRadius.circular(16),
              clipBehavior: Clip.antiAlias,
              color: Theme.of(ctx).scaffoldBackgroundColor,
              child: OrderDetailsModal(
                apiBaseUrl: widget.apiBaseUrl,
                authToken: widget.authToken,
                orderId: summary.dbId, // numeric orders.id
                orderNumber: summary.id, // "#1255"
              ),
            ),
          ),
        );
      },
    );
  }

  @override
  void initState() {
    super.initState();
    _repo = OrdersRepository(
      apiBaseUrl: widget.apiBaseUrl,
      authToken: widget.authToken,
    );
    _tabs = TabController(length: 4, vsync: this);
    _tabs.addListener(() {
      if (_tabs.indexIsChanging) return;

      // 👇 force rebuild so `final tab = _tabs.index;` in build()
      //     picks the new tab and shows correct orders + chip label
      setState(() {});

      _ensureLoaded(_tabs.index, refresh: false);
    });
    _scroll.addListener(_onScroll);
    // initial load
    _ensureLoaded(0, refresh: true);
  }

  @override
  void dispose() {
    _tabs.dispose();
    _scroll.dispose();
    _debounce?.cancel();
    super.dispose();
  }

  void _onScroll() {
    final tab = _tabs.index;
    if (!_hasMore[tab]!) return;
    if (_isLoading[tab]!) return;
    if (_scroll.position.pixels > _scroll.position.maxScrollExtent - 400) {
      _loadPage(tab);
    }
  }

  // 👇 4 tabs → 4 statuses
  OrderStatus _tabStatus(int tab) {
    switch (tab) {
      case 0:
        return OrderStatus.pending; // Pending
      case 1:
        return OrderStatus.approved; // Confirmed
      case 2:
        return OrderStatus.delivered; // Fulfilled
      case 3:
        return OrderStatus.cancelled; // Cancelled
      default:
        return OrderStatus.pending;
    }
  }

  Future<void> _ensureLoaded(int tab, {required bool refresh}) async {
    if (refresh) {
      _pageIndex[tab] = 0;
      _hasMore[tab] = true;
      _pages[tab] = <OrderModel>[];
    }
    await _loadPage(tab);
  }

  Future<void> _loadPage(int tab) async {
    if (_isLoading[tab] == true || _hasMore[tab] == false) return;
    setState(() => _isLoading[tab] = true);

    final page = _pageIndex[tab]!;
    try {
      final data = await _repo.fetchOrders(
        tabStatus: _tabStatus(tab),
        day: DateTime(_currentDay.year, _currentDay.month, _currentDay.day),
        page: page,
        search: _search,
        nagar: _selectedNagar,
        sortBy: _sortBy,
      );
      setState(() {
        _pages[tab] = [..._pages[tab]!, ...data];
        _pageIndex[tab] = page + 1;
        _hasMore[tab] = data.isNotEmpty;
      });
    } catch (e) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Failed to load orders: $e')));
    } finally {
      setState(() => _isLoading[tab] = false);
    }
  }

  void _onSearchChanged(String val) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 350), () {
      setState(() => _search = val);
      _ensureLoaded(_tabs.index, refresh: true);
    });
  }

  void _toggleSelect(String orderId) {
    setState(() {
      if (_selectedIds.contains(orderId)) {
        _selectedIds.remove(orderId);
      } else {
        _selectedIds.add(orderId);
      }
    });
  }

  void _clearSelection() => setState(() => _selectedIds.clear());

  void _bulkMarkDelivered() {
    final tab = _tabs.index;
    final updated = _pages[tab]!.map((o) {
      if (_selectedIds.contains(o.id)) {
        return OrderModel(
          dbId: o.dbId,
          id: o.id,
          customerName: o.customerName,
          phone: o.phone,
          addressLine: o.addressLine,
          nagar: o.nagar,
          scheduledFor: o.scheduledFor,
          status: OrderStatus.delivered,
          items: o.items,
        );
      }
      return o;
    }).toList();
    setState(() {
      _pages[tab] = updated;
      _selectedIds.clear();
    });
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Selected orders marked as Fulfilled')),
    );
  }

  List<ClusterGroup> _groupByCluster(List<OrderModel> input) {
    final Map<String, List<OrderModel>> map = {};
    for (final o in input) {
      (map[o.nagar] ??= <OrderModel>[]).add(o);
    }
    final groups =
        map.entries
            .map(
              (e) => ClusterGroup(
                e.key,
                e.value
                  ..sort((a, b) => a.scheduledFor.compareTo(b.scheduledFor)),
              ),
            )
            .toList()
          ..sort((a, b) => a.nagar.compareTo(b.nagar));
    return groups;
  }

  @override
  Widget build(BuildContext context) {
    final tab = _tabs.index;
    final orders = _pages[tab] ?? const <OrderModel>[];
    final isEmpty = orders.isEmpty && !_isLoading[tab]!;

    return Scaffold(
      backgroundColor: const Color(0xFFF7F2FF),

      // ----------------- BODY -----------------
      body: Column(
        children: [
          // ----------------- COLOURFUL HEADER + TABS -----------------
          Container(
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                colors: [
                  Color(0xFFFFC36A),
                  Color(0xFFFF7A7A),
                  Color(0xFFB37CFF),
                ],
                begin: Alignment.centerLeft,
                end: Alignment.centerRight,
              ),
            ),
            child: Column(
              children: [
                const SizedBox(height: 8),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    IconButton(
                      tooltip: 'Calendar day',
                      onPressed: () async {
                        final picked = await showDatePicker(
                          context: context,
                          initialDate: _currentDay,
                          firstDate: DateTime.now().subtract(
                            const Duration(days: 365),
                          ),
                          lastDate: DateTime.now().add(
                            const Duration(days: 365),
                          ),
                        );
                        if (picked != null) {
                          setState(() => _currentDay = picked);
                          _ensureLoaded(tab, refresh: true);
                        }
                      },
                      icon: const Icon(Icons.calendar_today),
                    ),
                  ],
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 6,
                  ),
                  child: Container(
                    height: 40,
                    decoration: BoxDecoration(
                      color: Colors.white.withOpacity(0.15),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: TabBar(
                      controller: _tabs,
                      labelColor: Colors.black87,
                      unselectedLabelColor: Colors.white.withOpacity(0.9),
                      indicatorSize: TabBarIndicatorSize.tab,
                      indicator: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      labelStyle: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                      tabs: const [
                        Tab(text: 'Pending'),
                        Tab(text: 'Confirmed'),
                        Tab(text: 'Fulfilled'),
                        Tab(text: 'Cancelled'),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: 6),

          // Search & sort row (styled)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
            child: Row(
              children: [
                // Left drawer button
                Container(
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(14),
                    boxShadow: [
                      BoxShadow(
                        blurRadius: 8,
                        offset: const Offset(0, 3),
                        color: Colors.black.withOpacity(0.08),
                      ),
                    ],
                  ),
                  child: IconButton(
                    icon: const Icon(Icons.dehaze),
                    tooltip: 'Filters',
                    onPressed: () => _openLeftFilterDrawer(context),
                  ),
                ),
                const SizedBox(width: 8),

                // Search box
                Expanded(
                  child: Container(
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(24),
                      boxShadow: [
                        BoxShadow(
                          blurRadius: 10,
                          offset: const Offset(0, 4),
                          color: Colors.black.withOpacity(0.08),
                        ),
                      ],
                    ),
                    child: TextField(
                      onChanged: _onSearchChanged,
                      decoration: const InputDecoration(
                        hintText: 'Search by name, ID, or Nagar…',
                        hintStyle: TextStyle(fontSize: 13),
                        border: InputBorder.none,
                        prefixIcon: Icon(Icons.search),
                        contentPadding: EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 10,
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),

                // Sort button
                Container(
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(14),
                    boxShadow: [
                      BoxShadow(
                        blurRadius: 8,
                        offset: const Offset(0, 3),
                        color: Colors.black.withOpacity(0.08),
                      ),
                    ],
                  ),
                  child: PopupMenuButton<String>(
                    tooltip: 'Sort',
                    initialValue: _sortBy,
                    onSelected: (v) {
                      setState(() => _sortBy = v);
                      _ensureLoaded(_tabs.index, refresh: true);
                    },
                    itemBuilder: (c) => const [
                      PopupMenuItem(value: 'time', child: Text('Sort by Time')),
                      PopupMenuItem(value: 'name', child: Text('Sort by Name')),
                    ],
                    child: const Padding(
                      padding: EdgeInsets.all(6.0),
                      child: Icon(Icons.sort),
                    ),
                  ),
                ),
              ],
            ),
          ),

          // Filter chips row
          SizedBox(
            height: 44,
            child: ListView(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              scrollDirection: Axis.horizontal,
              children: [
                _FilterChip(
                  label: _selectedNagar == null
                      ? 'All Nagars'
                      : _selectedNagar!,
                  icon: Icons.place,
                  onTap: () async {
                    final ng = await _pickNagar(context);
                    if (ng != null) {
                      setState(() => _selectedNagar = ng == 'All' ? null : ng);
                      _ensureLoaded(tab, refresh: true);
                    }
                  },
                ),
                const SizedBox(width: 8),
                _FilterChip(
                  label: _tabStatus(tab).label,
                  icon: Icons.local_shipping,
                  onTap: () {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('Switch tabs to change status view.'),
                      ),
                    );
                  },
                ),
              ],
            ),
          ),

          const Divider(height: 1),

          // List area
          Expanded(
            child: RefreshIndicator(
              onRefresh: () => _ensureLoaded(tab, refresh: true),
              child: isEmpty
                  ? _EmptyState(
                      onRetry: () => _ensureLoaded(tab, refresh: true),
                    )
                  : CustomScrollView(
                      controller: _scroll,
                      slivers: [
                        ..._buildGroupedSlivers(orders),
                        SliverToBoxAdapter(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 16),
                            child: Center(
                              child: _isLoading[tab]!
                                  ? const CircularProgressIndicator()
                                  : _hasMore[tab]!
                                  ? const SizedBox.shrink()
                                  : const Text(
                                      'No more orders',
                                      style: TextStyle(
                                        color: Colors.black54,
                                        fontSize: 13,
                                      ),
                                    ),
                            ),
                          ),
                        ),
                      ],
                    ),
            ),
          ),
        ],
      ),

      // Bulk selection bar (same logic)
      bottomNavigationBar: _selectedIds.isEmpty
          ? null
          : _BulkBar(
              count: _selectedIds.length,
              onClear: _clearSelection,
              onMarkDelivered: _bulkMarkDelivered,
            ),

      // Colourful Optimize Route button
      floatingActionButton: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(40),
          boxShadow: [
            BoxShadow(
              blurRadius: 10,
              offset: const Offset(0, 6),
              color: const Color(0xFF7C4DFF).withOpacity(0.35),
            ),
          ],
        ),
        child: FloatingActionButton.extended(
          backgroundColor: const Color(0xFFD1C4FF),
          foregroundColor: const Color(0xFF4A148C),
          icon: const Icon(Icons.alt_route_rounded),
          onPressed: () {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text('Optimize route by cluster (stub).'),
              ),
            );
          },
          label: const Text(
            'Optimize Route',
            style: TextStyle(fontWeight: FontWeight.w600),
          ),
        ),
      ),
    );
  }

  List<Widget> _buildGroupedSlivers(List<OrderModel> orders) {
    final groups = _groupByCluster(orders);
    final List<Widget> out = [];
    for (final g in groups) {
      out.add(
        SliverPersistentHeader(
          pinned: true,
          delegate: _HeaderDelegate(title: '${g.nagar} • ${g.orders.length}'),
        ),
      );
      out.add(
        SliverList(
          delegate: SliverChildBuilderDelegate((context, index) {
            final o = g.orders[index];
            final selected = _selectedIds.contains(o.id);
            return _OrderTile(
              order: o,
              selected: selected,
              onTap: () {
                if (_selectedIds.isNotEmpty) {
                  _toggleSelect(o.id);
                } else {
                  _openOrderDetailsModal(o); // 👈 NEW
                }
              },
              onLongPress: () => _toggleSelect(o.id),
              onMarkDelivered: () {
                setState(() {
                  final tab = _tabs.index;
                  final replaced = _pages[tab]!
                      .map(
                        (e) => e.id == o.id
                            ? OrderModel(
                                dbId: e.dbId, // 👈 REQUIRED
                                id: e.id,
                                customerName: e.customerName,
                                phone: e.phone,
                                addressLine: e.addressLine,
                                nagar: e.nagar,
                                scheduledFor: e.scheduledFor,
                                status: OrderStatus.delivered,
                                items: e.items,
                              )
                            : e,
                      )
                      .toList();
                  _pages[tab] = replaced;
                });
              },
            );
          }, childCount: g.orders.length),
        ),
      );
    }
    return out;
  }

  Future<String?> _pickNagar(BuildContext context) async {
    final nagars = ['All', ..._repo.getAllNagars()];
    return showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => ListView.separated(
        itemCount: nagars.length,
        separatorBuilder: (_, __) => const Divider(height: 1),
        itemBuilder: (ctx, i) => ListTile(
          title: Text(nagars[i]),
          onTap: () => Navigator.pop(ctx, nagars[i]),
        ),
      ),
    );
  }

  void _openLeftFilterDrawer(BuildContext context) {
    final size = MediaQuery.of(context).size;

    showGeneralDialog(
      context: context,
      barrierDismissible: true,
      barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
      barrierColor: Colors.black54,
      transitionDuration: const Duration(milliseconds: 250),
      pageBuilder: (dialogCtx, animation, secondaryAnimation) {
        return Align(
          alignment: Alignment.centerLeft,
          child: Material(
            color: Colors.white,
            elevation: 12,
            borderRadius: const BorderRadius.only(
              topRight: Radius.circular(12),
              bottomRight: Radius.circular(12),
            ),
            child: SizedBox(
              width: size.width * 0.72,
              height: size.height,
              child: _buildLeftFilterContent(dialogCtx),
            ),
          ),
        );
      },
      transitionBuilder: (dialogCtx, anim, secondaryAnim, child) {
        return SlideTransition(
          position: Tween<Offset>(
            begin: const Offset(-1, 0),
            end: Offset.zero,
          ).animate(CurvedAnimation(parent: anim, curve: Curves.easeOutCubic)),
          child: child,
        );
      },
    );
  }

  Widget _buildLeftFilterContent(BuildContext context) {
    final tab = _tabs.index;
    final currentStatus = _tabStatus(tab);

    return SafeArea(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Padding(
            padding: EdgeInsets.all(16),
            child: Text(
              'Filters',
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
            ),
          ),
          const Divider(height: 1),
          ListTile(
            leading: const Icon(Icons.place),
            title: const Text('Nagar'),
            subtitle: Text(_selectedNagar ?? 'All Nagars'),
            onTap: () async {
              final ng = await _pickNagar(context);
              if (!mounted) return;
              Navigator.of(context).pop();
              if (ng != null) {
                setState(() {
                  _selectedNagar = ng == 'All' ? null : ng;
                });
                _ensureLoaded(tab, refresh: true);
              }
            },
          ),
          ListTile(
            leading: const Icon(Icons.local_shipping),
            title: const Text('Status'),
            subtitle: Text(currentStatus.label),
            onTap: () {
              Navigator.of(context).pop();
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text(
                    'Status is controlled by the tabs (Pending / Confirmed / Fulfilled / Cancelled).',
                  ),
                ),
              );
            },
          ),
          ListTile(
            leading: const Icon(Icons.sort),
            title: const Text('Sort'),
            subtitle: Text(_sortBy == 'time' ? 'By Time' : 'By Name'),
            onTap: () {
              Navigator.of(context).pop();
              setState(() {
                _sortBy = _sortBy == 'time' ? 'name' : 'time';
              });
              _ensureLoaded(tab, refresh: true);
            },
          ),
        ],
      ),
    );
  }

  void _showOrderSheet(OrderModel o) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) {
        final totalQty = o.items.fold<int>(0, (s, it) => s + it.qty);
        return Padding(
          padding: EdgeInsets.only(
            bottom: MediaQuery.of(ctx).viewInsets.bottom + 12,
            left: 12,
            right: 12,
            top: 8,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    o.id,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  _StatusChip(status: o.status),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                o.customerName,
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 4),
              Text(o.addressLine),
              Text(o.nagar, style: const TextStyle(color: Colors.black54)),
              const SizedBox(height: 8),
              Row(
                children: [
                  const Icon(Icons.schedule, size: 16),
                  const SizedBox(width: 6),
                  Text(_fmtTime(o.scheduledFor)),
                ],
              ),
              const SizedBox(height: 12),
              const Text(
                'Items',
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 6),
              ...o.items.map(
                (it) => Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [Text(it.name), Text('×${it.qty}')],
                ),
              ),
              const Divider(height: 20),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text(
                    'Total Qty',
                    style: TextStyle(fontWeight: FontWeight.w600),
                  ),
                  Text('$totalQty'),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      icon: const Icon(Icons.call),
                      onPressed: () {
                        Navigator.pop(ctx);
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text('Call ${o.phone} (stub)')),
                        );
                      },
                      label: const Text('Call'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: ElevatedButton.icon(
                      icon: const Icon(Icons.check_circle_outline),
                      onPressed: () {
                        Navigator.pop(ctx);
                        setState(() {
                          final tab = _tabs.index;
                          _pages[tab] = _pages[tab]!
                              .map(
                                (e) => e.id == o.id
                                    ? OrderModel(
                                        dbId: e.dbId,
                                        id: e.id,
                                        customerName: e.customerName,
                                        phone: e.phone,
                                        addressLine: e.addressLine,
                                        nagar: e.nagar,
                                        scheduledFor: e.scheduledFor,
                                        status: OrderStatus.delivered,
                                        items: e.items,
                                      )
                                    : e,
                              )
                              .toList();
                        });
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text('Order ${o.id} marked Fulfilled'),
                          ),
                        );
                      },
                      label: const Text('Mark Fulfilled'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              TextButton.icon(
                icon: const Icon(Icons.navigation_outlined),
                onPressed: () {
                  Navigator.pop(ctx);
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text('Open maps to ${o.nagar} (stub)')),
                  );
                },
                label: const Text('Navigate'),
              ),
              const SizedBox(height: 4),
            ],
          ),
        );
      },
    );
  }
}

// --------------- WIDGETS -----------------

class _HeaderDelegate extends SliverPersistentHeaderDelegate {
  final String title;
  _HeaderDelegate({required this.title});
  @override
  double get maxExtent => 42;
  @override
  double get minExtent => 42;
  @override
  bool shouldRebuild(covariant _HeaderDelegate oldDelegate) =>
      oldDelegate.title != title;
  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) {
    return Container(
      decoration: BoxDecoration(
        color: const Color(0xFFF2ECFF),
        border: Border(
          bottom: BorderSide(color: Colors.black.withOpacity(0.04)),
        ),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 12),
      alignment: Alignment.centerLeft,
      child: Row(
        children: [
          const Icon(Icons.location_on, size: 16, color: Color(0xFF616161)),
          const SizedBox(width: 6),
          Text(
            title,
            style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
          ),
        ],
      ),
    );
  }
}

class _OrderTile extends StatelessWidget {
  final OrderModel order;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback onLongPress;
  final VoidCallback onMarkDelivered;

  const _OrderTile({
    required this.order,
    required this.selected,
    required this.onTap,
    required this.onLongPress,
    required this.onMarkDelivered,
  });

  @override
  Widget build(BuildContext context) {
    final totalQty = order.items.fold<int>(0, (s, it) => s + it.qty);

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(18),
          gradient: const LinearGradient(
            colors: [Color(0xFFFFFFFF), Color(0xFFF3E8FF)],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          boxShadow: [
            BoxShadow(
              blurRadius: selected ? 14 : 8,
              offset: const Offset(0, 5),
              color: Colors.black.withOpacity(selected ? 0.18 : 0.10),
            ),
          ],
          border: selected
              ? Border.all(
                  color: Theme.of(context).colorScheme.primary.withOpacity(0.7),
                  width: 1.6,
                )
              : null,
        ),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(18),
            onTap: onTap,
            onLongPress: onLongPress,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              child: Row(
                children: [
                  // Left: DAYLI logo tile
                  Container(
                    width: 48,
                    height: 48,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(14),
                      color: const Color(0xFFFF6D00),
                      boxShadow: [
                        BoxShadow(
                          blurRadius: 8,
                          offset: const Offset(0, 4),
                          color: Colors.black.withOpacity(0.25),
                        ),
                      ],
                    ),
                    alignment: Alignment.center,
                    child: const Text(
                      'DAYLI',
                      style: TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w800,
                        fontSize: 11,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),

                  // Middle info
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Order ${order.id}',
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          _fmtTime(order.scheduledFor),
                          style: TextStyle(
                            fontSize: 12,
                            color: Colors.grey.shade800,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '$totalQty pcs • ${order.nagar}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12,
                            color: Colors.grey.shade700,
                          ),
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(width: 8),

                  // Right: status chip + quick action if needed later
                  _StatusChip(status: order.status),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _StatusChip extends StatelessWidget {
  final OrderStatus status;
  const _StatusChip({required this.status});

  @override
  Widget build(BuildContext context) {
    final base = status.color;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(999),
        gradient: LinearGradient(
          colors: [base.withOpacity(0.12), base.withOpacity(0.04)],
        ),
        border: Border.all(color: base.withOpacity(0.6), width: 1),
      ),
      child: Text(
        status.label,
        style: TextStyle(
          color: base,
          fontSize: 11,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

class _FilterChip extends StatelessWidget {
  final String label;
  final IconData icon;
  final VoidCallback onTap;

  const _FilterChip({
    required this.label,
    required this.icon,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(24),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(24),
          color: Colors.white,
          boxShadow: [
            BoxShadow(
              blurRadius: 6,
              offset: const Offset(0, 3),
              color: Colors.black.withOpacity(0.08),
            ),
          ],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 16, color: Colors.deepPurple.shade400),
            const SizedBox(width: 6),
            Text(
              label,
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
            ),
            const SizedBox(width: 2),
            const Icon(Icons.keyboard_arrow_down, size: 16),
          ],
        ),
      ),
    );
  }
}

class _BulkBar extends StatelessWidget {
  final int count;
  final VoidCallback onClear;
  final VoidCallback onMarkDelivered;
  const _BulkBar({
    required this.count,
    required this.onClear,
    required this.onMarkDelivered,
  });
  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Container(
        height: 56,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surface,
          border: const Border(top: BorderSide(color: Colors.black12)),
        ),
        child: Row(
          children: [
            Text(
              '$count selected',
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            const Spacer(),
            TextButton(onPressed: onClear, child: const Text('Clear')),
            const SizedBox(width: 8),
            ElevatedButton.icon(
              icon: const Icon(Icons.check),
              onPressed: onMarkDelivered,
              label: const Text('Mark Fulfilled'),
            ),
          ],
        ),
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  final VoidCallback onRetry;
  const _EmptyState({required this.onRetry});
  @override
  Widget build(BuildContext context) {
    return ListView(
      children: [
        const SizedBox(height: 120),
        const Icon(Icons.inbox_outlined, size: 48),
        const SizedBox(height: 8),
        const Center(child: Text('No orders to show')),
        const SizedBox(height: 4),
        const Center(
          child: Text(
            'Try changing filters or pick a different day.',
            style: TextStyle(color: Colors.black54),
          ),
        ),
        const SizedBox(height: 12),
        Center(
          child: OutlinedButton(
            onPressed: onRetry,
            child: const Text('Reload'),
          ),
        ),
      ],
    );
  }
}

class OrderDetailsModal extends StatelessWidget {
  final String apiBaseUrl;
  final String authToken;
  final int orderId;
  final String orderNumber;

  const OrderDetailsModal({
    super.key,
    required this.apiBaseUrl,
    required this.authToken,
    required this.orderId,
    required this.orderNumber,
  });

  Future<Map<String, dynamic>> _fetchOrder() async {
    // For Android emulator use 10.0.2.2; for web/desktop localhost is fine.
    final uri = Uri.parse('$apiBaseUrl/orders/$orderId');

    final res = await http.get(
      uri,
      headers: {
        'Accept': 'application/json',
        'Authorization': 'Bearer $authToken',
      },
    );

    if (res.statusCode != 200) {
      debugPrint('orders/$orderId status=${res.statusCode} body=${res.body}');
      throw Exception('Failed to load order: ${res.statusCode} - ${res.body}');
    }

    final decoded = json.decode(res.body);
    if (decoded is Map<String, dynamic> && decoded['order'] is Map) {
      return decoded['order'] as Map<String, dynamic>;
    }
    throw Exception('Unexpected order JSON shape');
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Map<String, dynamic>>(
      future: _fetchOrder(),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snapshot.hasError) {
          return Center(child: Text('Error: ${snapshot.error}'));
        }

        final order = snapshot.data!;
        final status = (order['status'] ?? '').toString();
        final total = double.tryParse(order['total'].toString()) ?? 0.0;
        final items = (order['items'] as List<dynamic>? ?? []);

        final subtotal =
            double.tryParse(order['subtotal']?.toString() ?? '') ?? 0.0;
        final tax = double.tryParse(order['tax']?.toString() ?? '') ?? 0.0;
        final discount =
            double.tryParse(order['discount']?.toString() ?? '') ?? 0.0;
        final shipping =
            double.tryParse(order['shipping_price']?.toString() ?? '') ?? 0.0;

        final createdAt = (order['created_at'] ?? '').toString();
        final itemCount =
            int.tryParse((order['item_count'] ?? '').toString()) ?? 0;

        final payment =
            (order['financial_status_label'] ??
                    order['financial_status'] ??
                    '-')
                .toString();
        String fulfillment =
            (order['fulfillment_status_label'] ??
                    order['fulfillment_status'] ??
                    '')
                .toString()
                .trim();

        if (fulfillment.isEmpty ||
            fulfillment == '-' ||
            fulfillment == 'null') {
          fulfillment = 'Unfulfilled';
        }

        String nagar = (order['nagar'] ?? '').toString().trim();
        String address = (order['address'] ?? '').toString().trim();

        if (nagar.isEmpty || nagar == '-' || nagar.toLowerCase() == 'null') {
          nagar = '';
        }
        if (address.isEmpty ||
            address == '-' ||
            address.toLowerCase() == 'null') {
          address = '';
        }

        // ✅ shipping address = nagar + address
        String shippingAddress = '';

        if (address.isNotEmpty) {
          // If address already contains nagar, don't repeat
          if (nagar.isNotEmpty &&
              address.toLowerCase().contains(nagar.toLowerCase())) {
            shippingAddress = address;
          } else if (nagar.isNotEmpty) {
            shippingAddress = '$nagar, $address';
          } else {
            shippingAddress = address;
          }
        } else {
          shippingAddress = nagar;
        }

        // shipping_methods comes as List (decoded) OR null
        String deliveryMethod = '-';
        final sm = order['shipping_methods'];
        if (sm is List && sm.isNotEmpty && sm.first is Map) {
          final first = sm.first as Map;
          deliveryMethod = (first['title'] ?? first['code'] ?? '-').toString();
        }

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // ---------- HEADER (same info as your page) ----------
            // ---------- HEADER (new like example) ----------
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
              child: Row(
                children: [
                  IconButton(
                    icon: const Icon(Icons.arrow_back),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                  const SizedBox(width: 4),
                  const Expanded(
                    child: Text(
                      'Order details',
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  _StatusChip(status: _statusFromApi(status)),
                  const SizedBox(width: 8),
                ],
              ),
            ),

            Padding(
              padding: const EdgeInsets.fromLTRB(18, 0, 18, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Order Number: ${orderNumber.replaceAll('#', '').trim()}',
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Order Amount: ₹${total.toStringAsFixed(2)}',
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Order Placed On: ${createdAt.isEmpty ? '-' : _fmtPlacedDate(createdAt)}',
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),

            const Divider(height: 1),

            Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
              child: Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(14),
                  boxShadow: const [
                    BoxShadow(
                      blurRadius: 10,
                      offset: Offset(0, 4),
                      color: Color(0x14000000),
                    ),
                  ],
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Row A
                    // Row(
                    //   children: [
                    //     const Icon(Icons.event, size: 16),
                    //     const SizedBox(width: 6),
                    //     Expanded(
                    //       child: Text(
                    //         createdAt.isEmpty ? '-' : _fmtDate(createdAt),
                    //         style: const TextStyle(fontSize: 13),
                    //       ),
                    //     ),
                    //   ],
                    // ),
                    // const SizedBox(height: 10),

                    // Row B
                    Wrap(
                      spacing: 10,
                      runSpacing: 8,
                      children: [
                        _pill('Items', itemCount == 0 ? '-' : '$itemCount'),
                        _pill('Payment', payment),
                        _pill('Fulfillment', fulfillment),
                      ],
                    ),
                    const SizedBox(height: 10),

                    // Row C
                    Wrap(
                      spacing: 10,
                      runSpacing: 8,
                      children: [
                        _pill(
                          'Shipping Address',
                          shippingAddress.isNotEmpty ? shippingAddress : '-',
                        ),
                        _pill(
                          'Delivery',
                          (deliveryMethod.isNotEmpty) ? deliveryMethod : '-',
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),

            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
              child: Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(14),
                  boxShadow: const [
                    BoxShadow(
                      blurRadius: 10,
                      offset: Offset(0, 4),
                      color: Color(0x14000000),
                    ),
                  ],
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Bill Details',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 10),

                    _billRow('Subtotal', subtotal),
                    _billRow('Discount', -discount), // show as negative
                    _billRow('Shipping', shipping),
                    _billRow('Tax', tax),

                    const Divider(height: 18),

                    _billRow('Total', total, isBold: true),
                  ],
                ),
              ),
            ),

            // ---------- ITEMS LIST (same as your current details UI) ----------
            Expanded(
              child: ListView.builder(
                itemCount: items.length,
                itemBuilder: (context, index) {
                  final it =
                      items[index] as Map<String, dynamic>? ??
                      <String, dynamic>{};
                  final title = (it['title'] ?? '').toString();
                  final variant = (it['variant'] ?? '').toString();
                  final qty = int.tryParse(it['quantity'].toString()) ?? 0;
                  final unitPrice =
                      double.tryParse(it['unit_price'].toString()) ?? 0;
                  final lineTotal =
                      double.tryParse(it['line_total'].toString()) ?? 0;
                  final img = (it['image_url'] ?? '').toString();

                  return ListTile(
                    leading: _OrderItemImage(url: img),
                    title: Text(
                      title,
                      style: const TextStyle(fontWeight: FontWeight.w500),
                    ),
                    subtitle: Text(variant.isNotEmpty ? variant : '$qty pcs'),
                    trailing: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(
                          '₹${lineTotal.toStringAsFixed(2)}',
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '₹${unitPrice.toStringAsFixed(2)} × $qty',
                          style: TextStyle(
                            fontSize: 12,
                            color: Colors.grey[700],
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ],
        );
      },
    );
  }

  String _fmtDate(String iso) {
    try {
      final dt = DateTime.parse(iso).toLocal();
      return DateFormat('d MMM yyyy • h:mm a').format(dt);
    } catch (_) {
      return iso; // fallback
    }
  }

  String _fmtPlacedDate(String iso) {
    try {
      final dt = DateTime.parse(iso).toLocal();
      return DateFormat('d MMMM yyyy').format(dt);
    } catch (_) {
      return iso;
    }
  }

  Widget _pill(String label, String value) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: const Color(0xFFF3F4F6),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        '$label: $value',
        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
      ),
    );
  }
}

Widget _billRow(String label, double amount, {bool isBold = false}) {
  final style = TextStyle(
    fontSize: 13,
    fontWeight: isBold ? FontWeight.w800 : FontWeight.w600,
  );

  return Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Row(
      children: [
        Expanded(child: Text(label, style: style)),
        Text('₹${amount.toStringAsFixed(2)}', style: style),
      ],
    ),
  );
}

class _OrderItemImage extends StatelessWidget {
  final String url;
  const _OrderItemImage({required this.url});

  @override
  Widget build(BuildContext context) {
    if (url.isEmpty) {
      return Container(
        width: 40,
        height: 40,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(8),
          color: Colors.grey[300],
        ),
        child: const Icon(Icons.shopping_bag_outlined, size: 20),
      );
    }

    return ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: Image.network(
        url,
        width: 40,
        height: 40,
        fit: BoxFit.cover,
        errorBuilder: (context, error, stackTrace) {
          return Container(
            width: 40,
            height: 40,
            color: Colors.grey[300],
            child: const Icon(Icons.shopping_bag_outlined, size: 20),
          );
        },
      ),
    );
  }
}

// --------------- HELPERS -----------------

String _fmtTime(DateTime dt) {
  final h = dt.hour % 12 == 0 ? 12 : dt.hour % 12;
  final m = dt.minute.toString().padLeft(2, '0');
  final am = dt.hour < 12 ? 'AM' : 'PM';
  return '${dt.year}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')}  $h:$m $am';
}
