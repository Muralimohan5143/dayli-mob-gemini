import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import '/services/home_service.dart';
import '../category/category_products_screen.dart';
import 'tab_subscriptions.dart';
import 'package:dayli/screens/cart_screen.dart';
import 'package:dayli/services/shopify_cart_api.dart';
import 'tab_orders.dart';

class TabDashboard extends StatefulWidget {
  const TabDashboard({
    super.key,
    this.onSubscribeNow,
    required this.apiBaseUrl,
    required this.authToken,
    this.subsAutoOpenKey = 0,
  });

  final VoidCallback? onSubscribeNow;
  final String apiBaseUrl;
  final String authToken;
  final int subsAutoOpenKey;

  @override
  State<TabDashboard> createState() => _TabDashboardState();
}

class _TabDashboardState extends State<TabDashboard> {
  final PageController _bannerCtrl = PageController(viewportFraction: 0.96);
  int _bannerIndex = 0;
  int _homeTopTab = 0; // 0 Home, 1 Orders, 2 Subs

  String _selectedCategory = 'All';

  String _selectedSubCategory = '';

  bool _loading = true;

  Map<String, dynamic>? _homeData;

  List<dynamic> _todayDeals = [];
  List<dynamic> _milkSubscription = [];
  List<dynamic> _vegetables = [];
  List<dynamic> _pooja = [];
  List<dynamic> _fruits = [];
  List<dynamic> _grocery = [];
  List<dynamic> _flowers = [];

  List<dynamic> _bakery = [];
  List<dynamic> _beverages = [];
  List<dynamic> _sweets = [];
  List<dynamic> _snacks = [];
  List<dynamic> _fish = [];
  List<dynamic> _poultry = [];
  List<dynamic> _meat = [];
  List<dynamic> _homeFood = [];
  List<dynamic> _medical = [];

  List<Map<String, dynamic>> _todayHomeFood = [];
  bool _todayHomeFoodLoading = false;
  String? _todayHomeFoodError;
  String _selectedMealType = 'breakfast';
  final Set<int> _preorderingMenuIds = <int>{};

  int _cartQty = 0;
  double _cartTotal = 0;

  final String _zoneName = 'Nandyal Checkpost';

  final List<_CategoryItem> _categories = const [
    _CategoryItem('All', Icons.grid_view_rounded),

    _CategoryItem(
      'Milk',
      Icons.local_drink_rounded,
      children: [
        _SubCategoryItem('Milk', Icons.local_drink),
        _SubCategoryItem('Curd', Icons.breakfast_dining),
        _SubCategoryItem('Paneer', Icons.cottage),
        _SubCategoryItem('Butter', Icons.icecream),
        _SubCategoryItem('Ghee', Icons.opacity),
      ],
    ),

    _CategoryItem(
      'Fresh',
      Icons.eco_rounded,
      children: [
        _SubCategoryItem('Vegetables', Icons.grass),
        _SubCategoryItem('Fruits', Icons.apple),
        _SubCategoryItem('Flowers', Icons.local_florist),
        _SubCategoryItem('Leafy Greens', Icons.energy_savings_leaf),
      ],
    ),

    _CategoryItem(
      'Grocery',
      Icons.shopping_basket_rounded,
      children: [
        _SubCategoryItem('Rice', Icons.rice_bowl),
        _SubCategoryItem('Atta', Icons.grain),
        _SubCategoryItem('Oil', Icons.opacity),
        _SubCategoryItem('Snacks', Icons.cookie),
        _SubCategoryItem('Beverages', Icons.local_drink),
      ],
    ),

    _CategoryItem(
      'Food',
      Icons.restaurant_rounded,
      children: [
        _SubCategoryItem('Home Food', Icons.home),
        _SubCategoryItem('Bakery', Icons.bakery_dining),
        _SubCategoryItem('Sweets', Icons.cake),
        _SubCategoryItem('Eggs', Icons.egg),
        _SubCategoryItem('Meat', Icons.set_meal),
        _SubCategoryItem('Fish', Icons.phishing),
      ],
    ),

    _CategoryItem(
      'Pooja',
      Icons.temple_hindu_rounded,
      children: [
        _SubCategoryItem('Camphor', Icons.local_fire_department),
        _SubCategoryItem('Incense', Icons.air),
        _SubCategoryItem('Flowers', Icons.local_florist),
        _SubCategoryItem('Oils', Icons.opacity),
      ],
    ),

    _CategoryItem(
      'Medical',
      Icons.medical_services_rounded,
      children: [
        _SubCategoryItem('Medicines', Icons.medication),
        _SubCategoryItem('First Aid', Icons.healing),
        _SubCategoryItem('Wellness', Icons.favorite),
      ],
    ),

    _CategoryItem(
      'More',
      Icons.more_horiz_rounded,
      children: [
        _SubCategoryItem('Stationery', Icons.edit),
        _SubCategoryItem('Pet Care', Icons.pets),
        _SubCategoryItem('Electronics', Icons.devices),
        _SubCategoryItem('Services', Icons.handyman),
      ],
    ),
  ];

  final List<_HomeBanner> _banners = const [
    _HomeBanner(
      title: 'Fresh Milk Every Morning',
      subtitle: 'Vijaya, Arokya, curd & dairy delivered daily',
      cta: 'Subscribe Now',
      icon: Icons.local_drink_rounded,
      image: 'assets/images/banner_milk.png',
    ),
    _HomeBanner(
      title: 'Lowest Prices Everyday',
      subtitle: 'Vegetables, fruits, grocery and home needs',
      cta: 'Order Now',
      icon: Icons.shopping_basket_rounded,
      image: 'assets/images/banner_veggies.png',
    ),
    _HomeBanner(
      title: 'Pooja & Flowers Daily',
      subtitle: 'Oils, flowers, camphor and puja essentials',
      cta: 'EXPLORE',
      icon: Icons.temple_hindu_rounded,
      image: 'assets/images/banner_pooja.png',
    ),
  ];

  final List<_ProductItem> _milkItems = const [
    _ProductItem(
      'Vijaya Gold Milk',
      '500 ml',
      '₹30',
      '₹32',
      '6% OFF',
      Icons.local_drink_rounded,
    ),
    _ProductItem(
      'Vijaya Toned Milk',
      '500 ml',
      '₹28',
      '₹30',
      '7% OFF',
      Icons.local_drink_rounded,
    ),
    _ProductItem(
      'Curd',
      '500 g',
      '₹35',
      '₹40',
      '12% OFF',
      Icons.icecream_rounded,
    ),
    _ProductItem(
      'Cow Milk',
      '1 L',
      '₹58',
      '₹62',
      '6% OFF',
      Icons.local_drink_rounded,
    ),
  ];

  final List<_ProductItem> _veggieItems = const [
    _ProductItem('Tomato', '1 kg', '₹30', '₹40', '25% OFF', Icons.eco_rounded),
    _ProductItem('Onion', '1 kg', '₹38', '₹45', '15% OFF', Icons.eco_rounded),
    _ProductItem('Potato', '1 kg', '₹35', '₹42', '16% OFF', Icons.eco_rounded),
    _ProductItem(
      'Green Chilli',
      '250 g',
      '₹20',
      '₹25',
      '20% OFF',
      Icons.eco_rounded,
    ),
  ];

  final List<_ProductItem> _poojaItems = const [
    _ProductItem(
      'Sesame Oil',
      '1 L',
      '₹299',
      '₹349',
      '14% OFF',
      Icons.oil_barrel_rounded,
    ),
    _ProductItem(
      'Castor Oil',
      '1 L',
      '₹249',
      '₹299',
      '17% OFF',
      Icons.oil_barrel_rounded,
    ),
    _ProductItem(
      'Camphor Tabs',
      '1 pack',
      '₹129',
      '₹149',
      '13% OFF',
      Icons.flare_rounded,
    ),
    _ProductItem(
      'Flowers',
      '1 pack',
      '₹40',
      '₹50',
      '20% OFF',
      Icons.local_florist_rounded,
    ),
  ];

  @override
  void dispose() {
    _bannerCtrl.dispose();
    super.dispose();
  }

  Future<void> _addToCart(_ProductItem item) async {
    try {
      await ShopifyCartApi.addToCart(item: item);
      await _loadCartSummary();

      if (!mounted) return;

      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('${item.name} added to cart')));
    } catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Add to cart failed: $e')));
    }
  }

  Future<void> _loadCartSummary() async {
    try {
      final data = await ShopifyCartApi.getCart();

      if (!mounted) return;

      setState(() {
        _cartQty = data['total_qty'] ?? 0;
        _cartTotal = double.tryParse('${data['total'] ?? 0}') ?? 0;
      });
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final colors = _DayliColors();

    if (_loading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }

    return Scaffold(
      backgroundColor: _categoryBackground(),
      body: SafeArea(
        child: Column(
          children: [
            _TopHeader(
              colors: colors,
              zoneName: _zoneName,
              bgColor: _categoryHeaderColor(),
              products: _allSearchProducts(),
              cartQty: _cartQty,
              selectedTopTab: _homeTopTab,
              onTopTabChanged: (i) {
                setState(() {
                  _homeTopTab = i;
                });
              },
              onCartTap: () {
                Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const CartScreen()),
                ).then((_) => _loadCartSummary());
              },
            ),

            Expanded(
              child: IndexedStack(
                index: _homeTopTab,
                children: [
                  CustomScrollView(
                    physics: const BouncingScrollPhysics(),
                    slivers: [
                      SliverToBoxAdapter(
                        child: Padding(
                          padding: const EdgeInsets.only(bottom: 0),
                          child: _BannerCarousel(
                            banners: _banners,
                            controller: _bannerCtrl,
                            index: _bannerIndex,
                            colors: colors,
                            onChanged: (i) => setState(() => _bannerIndex = i),
                            onSubscribeNow: widget.onSubscribeNow,
                            onOrderNow: () {
                              setState(() {
                                _selectedCategory = 'Fresh';
                                _selectedSubCategory = 'Vegetables';
                              });
                            },
                            onExplore: () {
                              setState(() {
                                _selectedCategory = 'Pooja';
                                _selectedSubCategory = 'Camphor';
                              });
                            },
                          ),
                        ),
                      ),
                      SliverToBoxAdapter(
                        child: _CategoryTabs(
                          items: _categories,
                          colors: colors,
                          selectedTitle: _selectedCategory,
                          selectedSubTitle: _selectedSubCategory,
                          onSelected: (title) {
                            setState(() {
                              _selectedCategory = title;
                              _selectedSubCategory = title == 'Food'
                                  ? 'Home Food'
                                  : '';
                            });

                            if (title == 'Food') {
                              _loadTodayHomeFood();
                            }
                          },
                          onSubSelected: (title) {
                            setState(() {
                              _selectedSubCategory = title;
                            });
                          },
                        ),
                      ),
                      ..._buildSelectedSections(colors),
                      if (_selectedCategory == 'All')
                        SliverToBoxAdapter(child: _PromoStrip(colors: colors)),
                      const SliverToBoxAdapter(child: SizedBox(height: 24)),
                    ],
                  ),

                  TabOrders(
                    apiBaseUrl: widget.apiBaseUrl,
                    authToken: widget.authToken,
                  ),

                  TabSubscriptions(
                    autoOpenRequestId: widget.subsAutoOpenKey,
                    openTypeName: 'Milk & Dairy',
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  void initState() {
    super.initState();
    _loadHome();
    _loadTodayHomeFood();
    _loadCartSummary();
  }

  Future<void> _loadHome() async {
    try {
      final data = await HomeService.loadHome();

      setState(() {
        _homeData = data;

        final sections = data['sections'] ?? {};

        _todayDeals = sections['today_deals'] ?? [];
        _milkSubscription = sections['milk_subscription'] ?? [];
        _vegetables = sections['fresh_vegetables'] ?? [];
        _pooja = sections['pooja_essentials'] ?? [];
        _fruits = sections['fruits'] ?? [];
        _grocery = sections['grocery_essentials'] ?? [];
        _flowers = sections['flowers'] ?? [];

        _bakery = sections['bakery_snacks'] ?? [];
        _beverages = sections['beverages'] ?? [];
        _sweets = sections['sweets_confectionery'] ?? [];
        _snacks = sections['chaats_quick_snacks'] ?? [];
        _fish = sections['fish_seafood'] ?? [];
        _poultry = sections['poultry'] ?? [];
        _meat = sections['meat'] ?? [];
        _homeFood = sections['home_food'] ?? [];
        _medical = sections['medical'] ?? [];

        _loading = false;
      });
    } catch (e) {
      debugPrint(e.toString());

      setState(() {
        _loading = false;
      });
    }
  }

  Uri _mobileUri(String path) {
    final base = widget.apiBaseUrl.endsWith('/')
        ? widget.apiBaseUrl.substring(0, widget.apiBaseUrl.length - 1)
        : widget.apiBaseUrl;

    final normalizedPath = path.startsWith('/') ? path : '/$path';
    return Uri.parse('$base$normalizedPath');
  }

  Map<String, String> _apiHeaders() {
    return {
      'Accept': 'application/json',
      'Content-Type': 'application/json',
      if (widget.authToken.trim().isNotEmpty)
        'Authorization': 'Bearer ${widget.authToken.trim()}',
    };
  }

  Future<void> _loadTodayHomeFood() async {
    if (_todayHomeFoodLoading) return;

    if (mounted) {
      setState(() {
        _todayHomeFoodLoading = true;
        _todayHomeFoodError = null;
      });
    }

    try {
      final response = await http.get(
        _mobileUri('/food/today?zone_id=1'),
        headers: _apiHeaders(),
      );

      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw Exception('Today menu request failed (${response.statusCode})');
      }

      final decoded = jsonDecode(response.body);
      final rows = _extractTodayHomeFoodRows(decoded);

      if (!mounted) return;

      setState(() {
        _todayHomeFood = rows;
        _todayHomeFoodLoading = false;

        final availableMeals = rows
            .map(_mealTypeOf)
            .where((meal) => meal.isNotEmpty)
            .toSet();

        if (availableMeals.isNotEmpty &&
            !availableMeals.contains(_selectedMealType)) {
          _selectedMealType = availableMeals.first;
        }
      });
    } catch (e) {
      debugPrint('Today Home Food load failed: $e');

      if (!mounted) return;

      setState(() {
        _todayHomeFoodLoading = false;
        _todayHomeFoodError = e.toString();
      });
    }
  }

  List<Map<String, dynamic>> _extractTodayHomeFoodRows(dynamic decoded) {
    dynamic rows = decoded;

    if (decoded is Map) {
      rows =
          decoded['data'] ??
          decoded['menus'] ??
          decoded['items'] ??
          decoded['today_menus'] ??
          decoded['food_menu_today'] ??
          [];

      if (rows is Map) {
        rows =
            rows['data'] ??
            rows['menus'] ??
            rows['items'] ??
            rows['today_menus'] ??
            [];
      }
    }

    if (rows is! List) return [];

    return rows
        .whereType<Map>()
        .map((row) => Map<String, dynamic>.from(row))
        .where((row) {
          final status = '${row['status'] ?? ''}'.toLowerCase();
          final broadcast =
              '${row['broadcast_status'] ?? row['broadcastStatus'] ?? ''}'
                  .toLowerCase();

          final statusAllowed =
              status.isEmpty ||
              status == 'broadcasted' ||
              status == 'sent' ||
              status == 'cooking';

          final broadcastAllowed =
              broadcast.isEmpty ||
              broadcast == 'sent' ||
              broadcast == 'broadcasted';

          return statusAllowed && broadcastAllowed;
        })
        .toList();
  }

  String _mealTypeOf(Map<String, dynamic> row) {
    return '${row['meal_type'] ?? row['mealType'] ?? ''}'.trim().toLowerCase();
  }

  String _todayFoodName(Map<String, dynamic> row) {
    return '${row['item_name'] ?? row['name'] ?? row['product_name'] ?? row['title'] ?? row['variant_title'] ?? 'Home Food'}'
        .trim();
  }

  String _todayFoodImage(Map<String, dynamic> row) {
    return '${row['image_url'] ?? row['image'] ?? row['product_image'] ?? row['featured_image'] ?? ''}'
        .trim();
  }

  double _todayFoodPriceValue(Map<String, dynamic> row) {
    final raw =
        row['price'] ??
        row['variant_price'] ??
        row['selling_price'] ??
        row['amount'] ??
        0;

    return double.tryParse(
          '$raw'.replaceAll('₹', '').replaceAll(',', '').trim(),
        ) ??
        0;
  }

  int _todayFoodAvailableQty(Map<String, dynamic> row) {
    final raw =
        row['available_qty'] ??
        row['available_quantity'] ??
        row['qty_available'] ??
        row['planned_qty'] ??
        0;

    return int.tryParse('$raw') ?? 0;
  }

  int? _todayFoodMenuId(Map<String, dynamic> row) {
    final raw = row['menu_today_id'] ?? row['food_menu_today_id'] ?? row['id'];

    return int.tryParse('$raw');
  }

  String _formatMoney(double value) {
    if (value == value.roundToDouble()) {
      return '₹${value.toStringAsFixed(0)}';
    }

    return '₹${value.toStringAsFixed(2)}';
  }

  Future<void> _orderTodayFood(Map<String, dynamic> row, int qty) async {
    final menuId = _todayFoodMenuId(row);

    if (menuId == null) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Menu item ID is missing')));
      return;
    }

    if (qty < 1) return;

    if (_preorderingMenuIds.contains(menuId)) return;

    setState(() {
      _preorderingMenuIds.add(menuId);
    });

    try {
      final response = await http.post(
        _mobileUri('/food/preorder'),
        headers: _apiHeaders(),
        body: jsonEncode({'food_menu_today_id': menuId, 'qty': qty}),
      );

      dynamic decoded;
      try {
        decoded = jsonDecode(response.body);
      } catch (_) {
        decoded = null;
      }

      if (response.statusCode < 200 || response.statusCode >= 300) {
        final message = decoded is Map
            ? '${decoded['message'] ?? decoded['error'] ?? 'Order failed'}'
            : 'Order failed (${response.statusCode})';
        throw Exception(message);
      }

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '$qty plate${qty == 1 ? '' : 's'} of ${_todayFoodName(row)} ordered',
          ),
        ),
      );

      await _loadTodayHomeFood();
    } catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))),
      );
    } finally {
      if (mounted) {
        setState(() {
          _preorderingMenuIds.remove(menuId);
        });
      }
    }
  }

  List<Map<String, dynamic>> _todayFoodOffers(Map<String, dynamic> groupedRow) {
    final rawOffers = groupedRow['offers'];

    if (rawOffers is! List) return [];

    return rawOffers
        .whereType<Map>()
        .map((offer) => Map<String, dynamic>.from(offer))
        .where((offer) {
          return _todayFoodMenuId(offer) != null &&
              _todayFoodAvailableQty(offer) > 0;
        })
        .toList();
  }

  String _todayFoodChefName(Map<String, dynamic> offer) {
    return '${offer['chef_name'] ?? offer['vendor_name'] ?? 'Home Chef'}'
        .trim();
  }

  String _todayFoodCutoffText(Map<String, dynamic> offer) {
    final raw = '${offer['cutoff_time'] ?? ''}'.trim();

    if (raw.isEmpty) return '';

    final parts = raw.split(':');
    if (parts.length < 2) return raw;

    final hour24 = int.tryParse(parts[0]);
    final minute = int.tryParse(parts[1]);

    if (hour24 == null || minute == null) return raw;

    final suffix = hour24 >= 12 ? 'PM' : 'AM';
    final hour12 = hour24 == 0
        ? 12
        : hour24 > 12
        ? hour24 - 12
        : hour24;

    return '${hour12.toString().padLeft(2, '0')}:'
        '${minute.toString().padLeft(2, '0')} $suffix';
  }

  Future<void> _showGroupedTodayFoodOrderDialog(
    Map<String, dynamic> groupedRow,
  ) async {
    final offers = _todayFoodOffers(groupedRow);

    if (offers.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No home chef offer is available')),
      );
      return;
    }

    Map<String, dynamic>? selectedOffer;

    if (offers.length == 1) {
      selectedOffer = offers.first;
    } else {
      selectedOffer = await showDialog<Map<String, dynamic>>(
        context: context,
        barrierColor: Colors.black.withOpacity(0.45),
        builder: (dialogContext) {
          return Dialog(
            insetPadding: const EdgeInsets.symmetric(
              horizontal: 22,
              vertical: 50,
            ),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(24),
            ),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 560),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(18, 16, 18, 18),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                'Choose Home Chef',
                                style: TextStyle(
                                  fontSize: 19,
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                              const SizedBox(height: 3),
                              Text(
                                _todayFoodName(groupedRow),
                                style: const TextStyle(
                                  color: Color(0xFF6D625C),
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          onPressed: () => Navigator.pop(dialogContext),
                          icon: const Icon(Icons.close_rounded),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Flexible(
                      child: ListView.separated(
                        shrinkWrap: true,
                        itemCount: offers.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 10),
                        itemBuilder: (context, index) {
                          final offer = offers[index];
                          final price = _todayFoodPriceValue(offer);
                          final availableQty = _todayFoodAvailableQty(offer);
                          final cutoff = _todayFoodCutoffText(offer);
                          final note = '${offer['special_note'] ?? ''}'.trim();

                          return InkWell(
                            onTap: () => Navigator.pop(dialogContext, offer),
                            borderRadius: BorderRadius.circular(15),
                            child: Container(
                              padding: const EdgeInsets.all(14),
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(15),
                                border: Border.all(
                                  color: const Color(0xFFEFD8C7),
                                ),
                              ),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Container(
                                    width: 42,
                                    height: 42,
                                    decoration: const BoxDecoration(
                                      color: Color(0xFFFFF3E8),
                                      shape: BoxShape.circle,
                                    ),
                                    child: const Icon(
                                      Icons.person_rounded,
                                      color: Color(0xFFFF6A00),
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          _todayFoodChefName(offer),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            fontSize: 14,
                                            fontWeight: FontWeight.w900,
                                          ),
                                        ),
                                        const SizedBox(height: 5),
                                        Text(
                                          '${_formatMoney(price)} per plate',
                                          style: const TextStyle(
                                            fontSize: 12.5,
                                            fontWeight: FontWeight.w800,
                                          ),
                                        ),
                                        const SizedBox(height: 3),
                                        Text(
                                          '$availableQty plates available',
                                          style: const TextStyle(
                                            color: Color(0xFF087F5B),
                                            fontSize: 11,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                        if (cutoff.isNotEmpty) ...[
                                          const SizedBox(height: 3),
                                          Text(
                                            'Order before $cutoff',
                                            style: const TextStyle(
                                              color: Color(0xFF6D625C),
                                              fontSize: 10.5,
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                        ],
                                        if (note.isNotEmpty) ...[
                                          const SizedBox(height: 3),
                                          Text(
                                            note,
                                            maxLines: 2,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                              color: Color(0xFF6D625C),
                                              fontSize: 10.5,
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                        ],
                                      ],
                                    ),
                                  ),
                                  const Icon(
                                    Icons.chevron_right_rounded,
                                    color: Color(0xFFFF6A00),
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      );
    }

    if (selectedOffer == null || !mounted) return;

    await _showTodayFoodQuantityDialog(
      groupedRow: groupedRow,
      selectedOffer: selectedOffer,
    );
  }

  Future<void> _showTodayFoodQuantityDialog({
    required Map<String, dynamic> groupedRow,
    required Map<String, dynamic> selectedOffer,
  }) async {
    final availableQty = _todayFoodAvailableQty(selectedOffer);

    if (availableQty <= 0) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('This chef is sold out')));
      return;
    }

    int qty = 1;
    final unitPrice = _todayFoodPriceValue(selectedOffer);

    final selectedQty = await showDialog<int>(
      context: context,
      barrierColor: Colors.black.withOpacity(0.45),
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            final total = unitPrice * qty;

            return Dialog(
              insetPadding: const EdgeInsets.symmetric(horizontal: 28),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(24),
              ),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 18, 20, 20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            _todayFoodName(groupedRow),
                            style: const TextStyle(
                              fontSize: 19,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                        ),
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          onPressed: () => Navigator.pop(dialogContext),
                          icon: const Icon(Icons.close_rounded),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: Text(
                        _todayFoodChefName(selectedOffer),
                        style: const TextStyle(
                          color: Color(0xFFFF6A00),
                          fontSize: 12.5,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: Text(
                        '${_formatMoney(unitPrice)} per plate • '
                        '$availableQty available',
                        style: const TextStyle(
                          color: Color(0xFF6D625C),
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    const SizedBox(height: 22),
                    const Text(
                      'How many plates?',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFFF3E8),
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: const Color(0xFFFFC08A)),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            onPressed: qty > 1
                                ? () {
                                    setDialogState(() {
                                      qty--;
                                    });
                                  }
                                : null,
                            icon: const Icon(Icons.remove_rounded),
                          ),
                          SizedBox(
                            width: 54,
                            child: Text(
                              '$qty',
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                fontSize: 22,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                          ),
                          IconButton(
                            onPressed: qty < availableQty
                                ? () {
                                    setDialogState(() {
                                      qty++;
                                    });
                                  }
                                : null,
                            icon: const Icon(Icons.add_rounded),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 18),
                    Row(
                      children: [
                        const Text(
                          'Total',
                          style: TextStyle(
                            color: Color(0xFF6D625C),
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const Spacer(),
                        Text(
                          _formatMoney(total),
                          style: const TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 18),
                    SizedBox(
                      width: double.infinity,
                      height: 48,
                      child: ElevatedButton(
                        onPressed: () => Navigator.pop(dialogContext, qty),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFFFF6A00),
                          foregroundColor: Colors.white,
                          elevation: 0,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(13),
                          ),
                        ),
                        child: Text(
                          'CONFIRM $qty PLATE${qty == 1 ? '' : 'S'}',
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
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

    if (selectedQty == null || !mounted) return;

    final orderRow = <String, dynamic>{
      ...selectedOffer,
      'item_name': _todayFoodName(groupedRow),
    };

    await _orderTodayFood(orderRow, selectedQty);
  }

  List<Widget> _buildTodayHomeFoodSection(_DayliColors colors) {
    final meals = const [
      ('breakfast', 'Breakfast'),
      ('lunch', 'Lunch'),
      ('dinner', 'Dinner'),
      ('snacks', 'Snacks'),
    ];

    final filteredItems = _todayHomeFood
        .where((row) => _mealTypeOf(row) == _selectedMealType)
        .toList();

    return [
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 18, 12, 6),
          child: Row(
            children: [
              Container(
                width: 9,
                height: 9,
                decoration: const BoxDecoration(
                  color: Color(0xFF22A06B),
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 7),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      "Today's Home Food",
                      style: TextStyle(
                        color: colors.text,
                        fontSize: 18,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Freshly prepared by local home chefs',
                      style: TextStyle(
                        color: colors.textSoft,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                visualDensity: VisualDensity.compact,
                tooltip: 'Refresh',
                onPressed: _todayHomeFoodLoading ? null : _loadTodayHomeFood,
                icon: const Icon(Icons.refresh_rounded, size: 21),
              ),
            ],
          ),
        ),
      ),
      SliverToBoxAdapter(
        child: SizedBox(
          height: 45,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
            itemCount: meals.length,
            separatorBuilder: (_, __) => const SizedBox(width: 8),
            itemBuilder: (context, index) {
              final meal = meals[index];
              final selected = _selectedMealType == meal.$1;

              return InkWell(
                onTap: () {
                  setState(() {
                    _selectedMealType = meal.$1;
                  });
                },
                borderRadius: BorderRadius.circular(999),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  decoration: BoxDecoration(
                    color: selected ? const Color(0xFF6D4C41) : Colors.white,
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(
                      color: selected
                          ? const Color(0xFF6D4C41)
                          : const Color(0xFFE7CDB9),
                    ),
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    meal.$2,
                    style: TextStyle(
                      color: selected ? Colors.white : colors.brown,
                      fontSize: 12,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
      if (_todayHomeFoodLoading && _todayHomeFood.isEmpty)
        const SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.symmetric(vertical: 24),
            child: Center(child: CircularProgressIndicator()),
          ),
        )
      else if (_todayHomeFoodError != null && _todayHomeFood.isEmpty)
        SliverToBoxAdapter(
          child: _TodayHomeFoodMessage(
            icon: Icons.wifi_off_rounded,
            title: 'Could not load today’s menu',
            subtitle: 'Tap refresh to try again.',
            actionLabel: 'Retry',
            onAction: _loadTodayHomeFood,
          ),
        )
      else if (filteredItems.isEmpty)
        const SliverToBoxAdapter(
          child: _TodayHomeFoodMessage(
            icon: Icons.restaurant_menu_rounded,
            title: 'No items broadcasted yet',
            subtitle: 'Please check another meal or come back shortly.',
          ),
        )
      else
        SliverToBoxAdapter(
          child: SizedBox(
            height: 220,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.fromLTRB(12, 7, 12, 8),
              itemCount: filteredItems.length,
              separatorBuilder: (_, __) => const SizedBox(width: 10),
              itemBuilder: (context, index) {
                final row = filteredItems[index];
                final menuId = _todayFoodMenuId(row);
                final isSubmitting =
                    menuId != null && _preorderingMenuIds.contains(menuId);

                final minPrice =
                    double.tryParse('${row['min_price'] ?? 0}') ?? 0;
                final totalAvailableQty =
                    int.tryParse('${row['total_available_qty'] ?? 0}') ?? 0;
                final vendorCount =
                    int.tryParse('${row['vendor_count'] ?? 0}') ?? 0;

                return _TodayHomeFoodCard(
                  name: _todayFoodName(row),
                  minPrice: minPrice,
                  totalAvailableQty: totalAvailableQty,
                  vendorCount: vendorCount,
                  imageUrl: _todayFoodImage(row),
                  isSubmitting: isSubmitting,
                  onOrder: () => _showGroupedTodayFoodOrderDialog(row),
                );
              },
            ),
          ),
        ),
    ];
  }

  List<_ProductItem> _apiItems(List<dynamic> rows) {
    final Map<String, _ProductItem> grouped = {};

    for (final row in rows.whereType<Map<String, dynamic>>()) {
      final productId = row['product_id'].toString();

      final item = _ProductItem.fromApi(row);

      if (!grouped.containsKey(productId)) {
        grouped[productId] = item.copyWith(variants: [item]);
      } else {
        grouped[productId] = grouped[productId]!.copyWith(
          variants: [...grouped[productId]!.variants, item],
        );
      }
    }

    return grouped.values.toList();
  }

  List<_ProductItem> _allSearchProducts() {
    return [
      ..._apiItems(_todayDeals),
      ..._apiItems(_milkSubscription),
      ..._apiItems(_vegetables),
      ..._apiItems(_pooja),
      ..._apiItems(_fruits),
      ..._apiItems(_grocery),
      ..._apiItems(_flowers),
      ..._apiItems(_homeFood),
      ..._apiItems(_bakery),
      ..._apiItems(_beverages),
      ..._apiItems(_sweets),
      ..._apiItems(_snacks),
      ..._apiItems(_fish),
      ..._apiItems(_poultry),
      ..._apiItems(_meat),
      ..._apiItems(_medical),
    ];
  }

  List<Widget> _sectionWidgets(
    _DayliColors colors,
    String title,
    List<dynamic> rows, {
    bool grid = false,
  }) {
    final items = _apiItems(rows);

    return [
      SliverToBoxAdapter(
        child: _SectionHeader(title: title, onViewAll: () {}),
      ),

      if (grid)
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          sliver: SliverGrid(
            delegate: SliverChildBuilderDelegate(
              (context, index) => _ProductCard(
                item: items[index],
                colors: colors,
                onAdd: _addToCart,
              ),
              childCount: items.length,
            ),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 3,
              mainAxisSpacing: 8,
              crossAxisSpacing: 8,
              childAspectRatio: 0.88,
            ),
          ),
        )
      else
        SliverToBoxAdapter(
          child: _HorizontalProducts(
            items: items,
            colors: colors,
            onAdd: _addToCart,
          ),
        ),
    ];
  }

  List<Widget> _buildSelectedSections(_DayliColors colors) {
    if (_selectedCategory == 'Milk') {
      return _sectionWidgets(
        colors,
        _selectedSubCategory.isEmpty ? 'Milk & Dairy' : _selectedSubCategory,
        _milkSubscription,
        grid: true,
      );
    }

    if (_selectedCategory == 'Fresh') {
      if (_selectedSubCategory == 'Vegetables') {
        return _sectionWidgets(
          colors,
          'Fresh Vegetables',
          _vegetables,
          grid: true,
        );
      }

      if (_selectedSubCategory == 'Fruits') {
        return _sectionWidgets(colors, 'Fresh Fruits', _fruits, grid: true);
      }

      if (_selectedSubCategory == 'Flowers') {
        return _sectionWidgets(colors, 'Fresh Flowers', _flowers, grid: true);
      }

      if (_selectedSubCategory == 'Leafy Greens') {
        return _sectionWidgets(colors, 'Leafy Greens', _vegetables, grid: true);
      }

      return [
        ..._sectionWidgets(colors, 'Fresh Vegetables', _vegetables, grid: true),
        ..._sectionWidgets(colors, 'Fresh Fruits', _fruits, grid: true),
        ..._sectionWidgets(colors, 'Fresh Flowers', _flowers, grid: true),
      ];
    }

    if (_selectedCategory == 'Grocery') {
      if (_selectedSubCategory == 'Beverages') {
        return _sectionWidgets(colors, 'Beverages', _beverages, grid: true);
      }

      if (_selectedSubCategory == 'Snacks') {
        return _sectionWidgets(colors, 'Bakery & Snacks', _bakery, grid: true);
      }

      if (_selectedSubCategory == 'Rice' ||
          _selectedSubCategory == 'Atta' ||
          _selectedSubCategory == 'Oil') {
        return _sectionWidgets(
          colors,
          _selectedSubCategory,
          _grocery,
          grid: true,
        );
      }

      return [
        ..._sectionWidgets(colors, 'Grocery Essentials', _grocery, grid: true),
        ..._sectionWidgets(colors, 'Bakery & Snacks', _bakery, grid: true),
        ..._sectionWidgets(colors, 'Beverages', _beverages, grid: true),
        ..._sectionWidgets(
          colors,
          'Sweets & Confectionery',
          _sweets,
          grid: true,
        ),
        ..._sectionWidgets(
          colors,
          'Chaats & Quick Snacks',
          _snacks,
          grid: true,
        ),
      ];
    }

    if (_selectedCategory == 'Food') {
      if (_selectedSubCategory == 'Home Food' || _selectedSubCategory.isEmpty) {
        return [
          ..._buildTodayHomeFoodSection(colors),
          ..._sectionWidgets(colors, 'More Home Food', _homeFood, grid: true),
        ];
      }

      if (_selectedSubCategory == 'Bakery') {
        return _sectionWidgets(colors, 'Bakery & Snacks', _bakery, grid: true);
      }

      if (_selectedSubCategory == 'Sweets') {
        return _sectionWidgets(
          colors,
          'Sweets & Confectionery',
          _sweets,
          grid: true,
        );
      }

      if (_selectedSubCategory == 'Fish') {
        return _sectionWidgets(colors, 'Fish & Seafood', _fish, grid: true);
      }

      if (_selectedSubCategory == 'Meat') {
        return _sectionWidgets(colors, 'Meat', _meat, grid: true);
      }

      if (_selectedSubCategory == 'Eggs') {
        return _sectionWidgets(colors, 'Poultry', _poultry, grid: true);
      }

      return [
        ..._buildTodayHomeFoodSection(colors),
        ..._sectionWidgets(colors, 'More Home Food', _homeFood, grid: true),
        ..._sectionWidgets(colors, 'Fish & Seafood', _fish, grid: true),
        ..._sectionWidgets(colors, 'Poultry', _poultry, grid: true),
        ..._sectionWidgets(colors, 'Meat', _meat, grid: true),
      ];
    }

    if (_selectedCategory == 'Pooja') {
      return _sectionWidgets(
        colors,
        _selectedSubCategory.isEmpty
            ? 'Pooja Essentials'
            : _selectedSubCategory,
        _pooja,
        grid: true,
      );
    }

    if (_selectedCategory == 'Medical') {
      return _sectionWidgets(
        colors,
        _selectedSubCategory.isEmpty ? 'Medical' : _selectedSubCategory,
        _medical,
        grid: true,
      );
    }

    if (_selectedCategory == 'More') {
      return _sectionWidgets(
        colors,
        _selectedSubCategory.isEmpty ? 'More' : _selectedSubCategory,
        [],
        grid: true,
      );
    }

    return [
      ..._sectionWidgets(colors, "Today's Deals", _todayDeals),
      ..._sectionWidgets(colors, 'Milk Subscription', _milkSubscription),
      ..._sectionWidgets(colors, 'Fresh Vegetables', _vegetables),
      ..._sectionWidgets(colors, 'Fresh Fruits', _fruits),
      ..._sectionWidgets(colors, 'Pooja Essentials', _pooja),
    ];
  }

  Color _categoryBackground() {
    switch (_selectedCategory) {
      case 'Milk':
        return const Color(0xFFD9EEFF);
      case 'Fresh':
        return const Color(0xFFDDF5DD);
      case 'Grocery':
        return const Color(0xFFFFF0CC);
      case 'Food':
        return const Color(0xFFFFF8E8);
      case 'Pooja':
        return const Color(0xFFFFE7C2);
      case 'Medical':
        return const Color(0xFFE8F5E9);
      case 'More':
        return const Color(0xFFF3E5F5);
      default:
        return const Color(0xFFF5F0FF); // Light Lavender
    }
  }

  Color _categoryHeaderColor() {
    switch (_selectedCategory) {
      case 'Milk':
        return const Color(0xFF1976D2);
      case 'Fresh':
        return const Color(0xFF2E7D32);
      case 'Grocery':
        return const Color(0xFFF9A825);
      case 'Food':
        return const Color(0xFF6D4C41);
      case 'Pooja':
        return const Color(0xFFFF6D00);
      case 'Medical':
        return const Color(0xFF388E3C);
      case 'More':
        return const Color(0xFF7B1FA2);
      default:
        return const Color(0xFF8E6CCF); // Lavender
    }
  }
}

class _TopHeader extends StatelessWidget {
  const _TopHeader({
    required this.colors,
    required this.zoneName,
    required this.bgColor,
    required this.products,
    required this.cartQty,
    required this.selectedTopTab,
    required this.onTopTabChanged,
    required this.onCartTap,
  });

  final _DayliColors colors;
  final String zoneName;
  final Color bgColor;
  final List<_ProductItem> products;
  final int cartQty;
  final int selectedTopTab;
  final ValueChanged<int> onTopTabChanged;
  final VoidCallback onCartTap;

  @override
  Widget build(BuildContext context) {
    return Container(
      color: bgColor,
      padding: const EdgeInsets.fromLTRB(12, 2, 12, 6),
      child: Column(
        children: [
          _HomeTopTabBar(
            selectedIndex: selectedTopTab,
            onChanged: onTopTabChanged,
          ),

          if (selectedTopTab == 0) ...[
            const SizedBox(height: 2),
            Row(
              children: [
                Expanded(
                  child: InkWell(
                    onTap: () {
                      showSearch(
                        context: context,
                        delegate: _DayliProductSearchDelegate(
                          products: products,
                          colors: colors,
                        ),
                      );
                    },
                    borderRadius: BorderRadius.circular(12),
                    child: Container(
                      height: 46,
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      child: Row(
                        children: [
                          Icon(Icons.search_rounded, color: colors.textSoft),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'Search for "Milk, Veggies, Pooja Items"',
                              style: TextStyle(
                                color: colors.textSoft,
                                fontSize: 14,
                              ),
                            ),
                          ),
                          Icon(
                            Icons.mic_none_rounded,
                            color: colors.textSoft,
                            size: 20,
                          ),
                          const SizedBox(width: 8),
                          Icon(
                            Icons.qr_code_scanner_rounded,
                            color: colors.textSoft,
                            size: 20,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  onPressed: onCartTap,
                  icon: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      const Icon(
                        Icons.shopping_cart_outlined,
                        color: Colors.white,
                        size: 28,
                      ),
                      if (cartQty > 0)
                        Positioned(
                          right: -6,
                          top: -6,
                          child: Container(
                            padding: const EdgeInsets.all(4),
                            decoration: const BoxDecoration(
                              color: Colors.red,
                              shape: BoxShape.circle,
                            ),
                            child: Text(
                              '$cartQty',
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 10,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _HomeTopTabBar extends StatelessWidget {
  const _HomeTopTabBar({required this.selectedIndex, required this.onChanged});

  final int selectedIndex;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    const tabs = ['Products', 'Orders', 'Subscriptions'];

    return SizedBox(
      height: 50,
      child: Stack(
        children: [
          Positioned.fill(
            child: CustomPaint(
              painter: _InstamartTabLinePainter(selectedIndex: selectedIndex),
            ),
          ),
          Row(
            children: List.generate(tabs.length, (i) {
              return Expanded(
                child: InkWell(
                  onTap: () => onChanged(i),
                  splashColor: Colors.transparent,
                  highlightColor: Colors.transparent,
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 14),
                    child: Center(
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: i == selectedIndex
                              ? Colors.white
                              : Colors.transparent,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          tabs[i],
                          style: TextStyle(
                            color: i == selectedIndex
                                ? const Color(0xFFFF6D00)
                                : Colors.white,
                            fontSize: 14,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              );
            }),
          ),
        ],
      ),
    );
  }
}

class _InstamartTabLinePainter extends CustomPainter {
  _InstamartTabLinePainter({required this.selectedIndex});

  final int selectedIndex;

  @override
  void paint(Canvas canvas, Size size) {
    final tabW = size.width / 3;

    final baseY = size.height - 8;
    final topY = size.height - 24;

    final left = selectedIndex * tabW + 38;
    final right = (selectedIndex + 1) * tabW - 38;

    final paint = Paint()
      ..color = Colors.white
      ..strokeWidth = 2.6
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final path = Path()
      ..moveTo(0, baseY)
      ..lineTo(left - 16, baseY)
      ..quadraticBezierTo(left - 12, baseY, left, topY)
      ..lineTo(right, topY)
      ..quadraticBezierTo(right + 12, baseY, right + 24, baseY)
      ..lineTo(size.width, baseY);

    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant _InstamartTabLinePainter oldDelegate) {
    return oldDelegate.selectedIndex != selectedIndex;
  }
}

class _StepTabPainter extends CustomPainter {
  _StepTabPainter({required this.selectedIndex});

  final int selectedIndex;

  @override
  void paint(Canvas canvas, Size size) {
    final tabW = size.width / 3;
    final left = selectedIndex * tabW + 22;
    final right = (selectedIndex + 1) * tabW - 22;

    final paint = Paint()
      ..color = Colors.white
      ..strokeWidth = 3
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final path = Path()
      ..moveTo(left, size.height - 4)
      ..lineTo(left, 6)
      ..lineTo(right, 6)
      ..lineTo(right, size.height - 4)
      ..lineTo(size.width - 18, size.height - 4);

    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant _StepTabPainter oldDelegate) {
    return oldDelegate.selectedIndex != selectedIndex;
  }
}

class _CategoryTabs extends StatelessWidget {
  const _CategoryTabs({
    required this.items,
    required this.colors,
    required this.selectedTitle,
    required this.selectedSubTitle,
    required this.onSelected,
    required this.onSubSelected,
  });

  final List<_CategoryItem> items;
  final _DayliColors colors;
  final String selectedTitle;
  final String selectedSubTitle;
  final ValueChanged<String> onSelected;
  final ValueChanged<String> onSubSelected;

  Color _categoryIconColor(String title) {
    switch (title) {
      case 'All':
        return const Color(0xFF8E6CCF);
      case 'Milk':
        return const Color(0xFF2F80ED);
      case 'Fresh':
        return const Color(0xFF43A047);
      case 'Grocery':
        return const Color(0xFF00A896);
      case 'Food':
        return const Color(0xFFF28C28);
      case 'Pooja':
        return const Color(0xFFF49923);
      case 'Medical':
        return const Color(0xFF2E8B57);
      case 'More':
        return const Color(0xFF7C4DCC);
      default:
        return const Color(0xFF6C757D);
    }
  }

  @override
  Widget build(BuildContext context) {
    final selectedItem = items.firstWhere(
      (e) => e.title == selectedTitle,
      orElse: () => items.first,
    );

    return Container(
      margin: const EdgeInsets.fromLTRB(6, 2, 6, 2),
      decoration: BoxDecoration(
        color: const Color(0xFFF5F0FF),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFFE9E1F7)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.06),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            height: 66,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.fromLTRB(10, 0, 10, 0),
              itemBuilder: (context, index) {
                final item = items[index];
                final selected = item.title == selectedTitle;
                final itemColor = _categoryIconColor(item.title);

                return Material(
                  color: Colors.transparent,
                  child: InkWell(
                    onTap: () => onSelected(item.title),
                    borderRadius: BorderRadius.circular(14),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 180),
                      width: 63,
                      margin: const EdgeInsets.symmetric(vertical: 5),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 4,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: selected
                            ? itemColor.withOpacity(0.12)
                            : Colors.white,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: selected
                              ? itemColor.withOpacity(0.65)
                              : const Color(0xFFE3E3E3),
                          width: selected ? 1.5 : 1,
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withOpacity(
                              selected ? 0.08 : 0.035,
                            ),
                            blurRadius: selected ? 5 : 3,
                            offset: const Offset(0, 2),
                          ),
                        ],
                      ),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            item.icon,
                            color: itemColor,
                            size: selected ? 25 : 23,
                          ),
                          const SizedBox(height: 3),
                          Text(
                            item.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: selected
                                  ? itemColor
                                  : const Color(0xFF343A40),
                              fontSize: 10.5,
                              fontWeight: selected
                                  ? FontWeight.w800
                                  : FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
              separatorBuilder: (_, __) => const SizedBox(width: 4),
              itemCount: items.length,
            ),
          ),
          if (selectedItem.children.isNotEmpty)
            Container(
              height: 40,
              color: Colors.white,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 3,
                ),
                itemBuilder: (context, index) {
                  final child = selectedItem.children[index];
                  final selected = child.title == selectedSubTitle;
                  final activeColor = _categoryIconColor(selectedTitle);

                  return InkWell(
                    onTap: () => onSubSelected(child.title),
                    borderRadius: BorderRadius.circular(999),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      decoration: BoxDecoration(
                        color: selected
                            ? activeColor
                            : activeColor.withOpacity(0.10),
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(
                          color: activeColor.withOpacity(0.35),
                        ),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            child.icon,
                            size: 16,
                            color: selected ? Colors.white : activeColor,
                          ),
                          const SizedBox(width: 6),
                          Text(
                            child.title,
                            style: TextStyle(
                              color: selected
                                  ? Colors.white
                                  : const Color(0xFF343A40),
                              fontSize: 12,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
                separatorBuilder: (_, __) => const SizedBox(width: 8),
                itemCount: selectedItem.children.length,
              ),
            ),
        ],
      ),
    );
  }
}

class _BannerCarousel extends StatelessWidget {
  const _BannerCarousel({
    required this.banners,
    required this.controller,
    required this.index,
    required this.colors,
    required this.onChanged,
    this.onSubscribeNow,
    this.onOrderNow,
    this.onExplore,
  });

  final List<_HomeBanner> banners;
  final PageController controller;
  final int index;
  final _DayliColors colors;
  final ValueChanged<int> onChanged;
  final VoidCallback? onSubscribeNow;
  final VoidCallback? onOrderNow;
  final VoidCallback? onExplore;

  @override
  Widget build(BuildContext context) {
    return Container(
      color: colors.bg,
      padding: const EdgeInsets.only(top: 4),
      child: Column(
        children: [
          SizedBox(
            height: 112,
            child: PageView.builder(
              controller: controller,
              itemCount: banners.length,
              onPageChanged: onChanged,
              itemBuilder: (context, i) => _HeroBanner(
                item: banners[i],
                colors: colors,
                activeIndex: index,
                total: banners.length,
                onSubscribeNow: onSubscribeNow,
                onOrderNow: onOrderNow,
                onExplore: onExplore,
              ),
            ),
          ),
          // const SizedBox(height: 7),
          // Row(
          //   mainAxisAlignment: MainAxisAlignment.center,
          //   children: List.generate(
          //     banners.length,
          //     (i) => AnimatedContainer(
          //       duration: const Duration(milliseconds: 220),
          //       margin: const EdgeInsets.symmetric(horizontal: 3),
          //       height: 5,
          //       width: i == index ? 22 : 6,
          //       decoration: BoxDecoration(
          //         color: i == index
          //             ? colors.orange
          //             : colors.orange.withOpacity(.25),
          //         borderRadius: BorderRadius.circular(9),
          //       ),
          //     ),
          //   ),
          // ),
        ],
      ),
    );
  }
}

class _HeroBanner extends StatelessWidget {
  const _HeroBanner({
    required this.item,
    required this.colors,
    required this.activeIndex,
    required this.total,
    this.onSubscribeNow,
    this.onOrderNow,
    this.onExplore,
  });
  final _HomeBanner item;
  final _DayliColors colors;
  final int activeIndex;
  final int total;
  final VoidCallback? onSubscribeNow;
  final VoidCallback? onOrderNow;
  final VoidCallback? onExplore;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 5),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: item.cta == 'Subscribe Now'
              ? [const Color(0xFFEAF4FF), const Color(0xFFEAF4FF)]
              : item.cta == 'Order Now'
              ? [const Color(0xFFF1FBEA), const Color(0xFFF1FBEA)]
              : [const Color(0xFFFFF3E8), const Color(0xFFFFF3E8)],
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
        ),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: item.cta == 'Subscribe Now'
              ? const Color(0xFF90CAF9)
              : item.cta == 'Order Now'
              ? const Color(0xFFA5D6A7)
              : const Color(0xFFFFCC80),
        ),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: Stack(
        children: [
          // Positioned(
          //   right: 65,
          //   top: 5,
          //   bottom: 5,
          //   child: Image.asset(item.image, width: 130, fit: BoxFit.contain),
          // ),
          Row(
            children: [
              ClipRect(
                child: SizedBox(
                  height: 70,
                  width: 70,
                  child: Image.asset(item.image, fit: BoxFit.cover),
                ),
              ),
              const SizedBox(width: 14),
              SizedBox(
                width: 130,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      item.title,
                      style: TextStyle(
                        color: colors.text,
                        fontWeight: FontWeight.w900,
                        fontSize: 17,
                      ),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      item.subtitle,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: colors.textSoft, fontSize: 12.5),
                    ),
                  ],
                ),
              ),
              const Spacer(),
              ElevatedButton(
                onPressed: () {
                  if (item.cta == 'Subscribe Now') {
                    onSubscribeNow?.call();
                  } else if (item.cta == 'Order Now') {
                    onOrderNow?.call();
                  } else if (item.cta == 'EXPLORE') {
                    onExplore?.call();
                  }
                },
                style: ElevatedButton.styleFrom(
                  backgroundColor: item.cta == 'Subscribe Now'
                      ? const Color(0xFF1976D2) // Blue
                      : item.cta == 'Order Now'
                      ? const Color(0xFF43A047) // Green
                      : const Color(0xFFFF6F00), // Orange
                  foregroundColor: Colors.white,
                  elevation: 0,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 9,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                child: Text(
                  item.cta == 'Subscribe Now' ? 'Subscribe\nNow' : item.cta,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),

          Positioned(
            bottom: 0,
            left: 0,
            right: 0,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: List.generate(
                total,
                (i) => AnimatedContainer(
                  duration: const Duration(milliseconds: 220),
                  margin: const EdgeInsets.symmetric(horizontal: 3),
                  height: 5,
                  width: i == activeIndex ? 20 : 6,
                  decoration: BoxDecoration(
                    color: i == activeIndex
                        ? colors.orange
                        : colors.orange.withOpacity(.25),
                    borderRadius: BorderRadius.circular(9),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _TodayHomeFoodCard extends StatelessWidget {
  const _TodayHomeFoodCard({
    required this.name,
    required this.minPrice,
    required this.totalAvailableQty,
    required this.vendorCount,
    required this.imageUrl,
    required this.isSubmitting,
    required this.onOrder,
  });

  final String name;
  final double minPrice;
  final int totalAvailableQty;
  final int vendorCount;
  final String imageUrl;
  final bool isSubmitting;
  final VoidCallback onOrder;

  String _money(double value) {
    if (value == value.roundToDouble()) {
      return '₹${value.toStringAsFixed(0)}';
    }

    return '₹${value.toStringAsFixed(2)}';
  }

  @override
  Widget build(BuildContext context) {
    final soldOut = totalAvailableQty <= 0;

    return Container(
      width: 166,
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFEFD8C7)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.045),
            blurRadius: 9,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            height: 60,
            width: double.infinity,
            decoration: BoxDecoration(
              color: const Color(0xFFFFF3E8),
              borderRadius: BorderRadius.circular(12),
            ),
            clipBehavior: Clip.antiAlias,
            child: imageUrl.isNotEmpty
                ? Image.network(
                    imageUrl,
                    fit: BoxFit.contain,
                    errorBuilder: (_, __, ___) => const Icon(
                      Icons.restaurant_rounded,
                      color: Color(0xFFFF6A00),
                      size: 34,
                    ),
                  )
                : const Icon(
                    Icons.restaurant_rounded,
                    color: Color(0xFFFF6A00),
                    size: 34,
                  ),
          ),
          const SizedBox(height: 7),
          Text(
            name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: Color(0xFF222222),
              fontSize: 13,
              fontWeight: FontWeight.w900,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            vendorCount == 1
                ? 'From 1 home chef'
                : 'From $vendorCount home chefs',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: Color(0xFF6D625C),
              fontSize: 10.5,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            '${_money(minPrice)} onwards',
            style: const TextStyle(
              color: Color(0xFF222222),
              fontSize: 14,
              fontWeight: FontWeight.w900,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            soldOut ? 'Sold out' : '$totalAvailableQty plates available',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: soldOut ? Colors.red.shade700 : const Color(0xFF087F5B),
              fontSize: 10,
              fontWeight: FontWeight.w800,
            ),
          ),
          const Spacer(),
          SizedBox(
            width: double.infinity,
            height: 34,
            child: ElevatedButton(
              onPressed: soldOut || isSubmitting ? null : onOrder,
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFFFF6A00),
                foregroundColor: Colors.white,
                disabledBackgroundColor: const Color(0xFFE7DED8),
                disabledForegroundColor: const Color(0xFF8C817A),
                elevation: 0,
                padding: EdgeInsets.zero,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(9),
                ),
              ),
              child: isSubmitting
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : Text(
                      soldOut ? 'SOLD OUT' : 'ORDER',
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
            ),
          ),
        ],
      ),
    );
  }
}

class _TodayHomeFoodMessage extends StatelessWidget {
  const _TodayHomeFoodMessage({
    required this.icon,
    required this.title,
    required this.subtitle,
    this.actionLabel,
    this.onAction,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 7, 12, 8),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFEFD8C7)),
      ),
      child: Row(
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: const BoxDecoration(
              color: Color(0xFFFFF3E8),
              shape: BoxShape.circle,
            ),
            child: Icon(icon, color: const Color(0xFFFF6A00)),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  subtitle,
                  style: const TextStyle(
                    color: Color(0xFF6D625C),
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
          if (actionLabel != null && onAction != null)
            TextButton(onPressed: onAction, child: Text(actionLabel!)),
        ],
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({required this.title, required this.onViewAll});

  final String title;
  final VoidCallback onViewAll;

  @override
  Widget build(BuildContext context) {
    final colors = _DayliColors();
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 3),
      child: Row(
        children: [
          Expanded(
            child: Text(
              title,
              style: TextStyle(
                color: colors.text,
                fontSize: 17,
                fontWeight: FontWeight.w900,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _HorizontalProducts extends StatelessWidget {
  const _HorizontalProducts({
    required this.items,
    required this.colors,
    required this.onAdd,
  });

  final List<_ProductItem> items;
  final _DayliColors colors;
  final void Function(_ProductItem item) onAdd;
  @override
  Widget build(BuildContext context) {
    return SizedBox(
       height: 148,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 0),
        itemBuilder: (context, index) =>
            _ProductCard(item: items[index], colors: colors, onAdd: onAdd),
        separatorBuilder: (_, __) => const SizedBox(width: 8),
        itemCount: items.length,
      ),
    );
  }
}

class _ProductCard extends StatelessWidget {
  const _ProductCard({
    required this.item,
    required this.colors,
    required this.onAdd,
  });

  final _ProductItem item;
  final _DayliColors colors;
  final void Function(_ProductItem item) onAdd;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: () => _showProductSheet(context, item, colors, onAdd),
      borderRadius: BorderRadius.circular(14),
      child: Container(
        width: 100,
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: colors.border),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(.04),
              blurRadius: 8,
              offset: const Offset(0, 3),
            ),
          ],
        ),
        child: Stack(
          children: [
            Positioned(
              top: 8,
              left: 8,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 3),
                decoration: BoxDecoration(
                  color: colors.blueSoft,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  'BESTSELLER',
                  style: TextStyle(
                    color: colors.blue,
                    fontSize: 8,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(6, 20, 6, 4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Center(
                    child: Container(
                      height: 40,
                      width: 60,
                      decoration: BoxDecoration(
                        color: colors.softOrange,
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: item.imageUrl.isNotEmpty
                          ? Padding(
                              padding: const EdgeInsets.all(4),
                              child: Image.network(
                                item.imageUrl,
                                fit: BoxFit.contain,
                                errorBuilder: (_, __, ___) => Icon(
                                  item.icon,
                                  size: 30,
                                  color: colors.orange,
                                ),
                              ),
                            )
                          : Icon(item.icon, size: 34, color: colors.orange),
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    item.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: colors.text,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    item.unit,
                    style: TextStyle(color: colors.textSoft, fontSize: 11),
                  ),
                  const SizedBox(height: 6),
                  // Text(
                  //   item.offer,
                  //   style: TextStyle(
                  //     color: colors.green,
                  //     fontSize: 10,
                  //     fontWeight: FontWeight.w900,
                  //   ),
                  // ),
                  // const SizedBox(height: 2),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        item.price,
                        style: TextStyle(
                          color: colors.text,
                          fontSize: 14,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                      const SizedBox(width: 4),
                      Text(
                        item.mrp,
                        style: TextStyle(
                          color: colors.textSoft,
                          fontSize: 10,
                          decoration: TextDecoration.lineThrough,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            Positioned(
              right: 7,
              bottom: 7,
              child: Material(
                color: Colors.transparent,
                child: InkWell(
                  onTap: () => _showProductSheet(context, item, colors, onAdd),
                  borderRadius: BorderRadius.circular(10),
                  child: Container(
                    height: 30,
                    padding: const EdgeInsets.symmetric(horizontal: 5),
                    decoration: BoxDecoration(
                      color: const Color(0xFF18A999),
                      borderRadius: BorderRadius.circular(10),
                      boxShadow: [
                        BoxShadow(
                          color: const Color(0xFF18A999).withOpacity(0.22),
                          blurRadius: 5,
                          offset: const Offset(0, 2),
                        ),
                      ],
                    ),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(Icons.add_rounded, size: 16, color: Colors.white),
                        SizedBox(width: 2),
                        Text(
                          'ADD',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 10.5,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _showProductSheet(
    BuildContext context,
    _ProductItem item,
    _DayliColors colors,
    void Function(_ProductItem item) onAdd,
  ) {
    final variants = item.variants.isNotEmpty ? item.variants : [item];

    showDialog(
      context: context,
      barrierColor: Colors.black.withOpacity(0.45),
      builder: (_) {
        _ProductItem selected = variants.first;

        return StatefulBuilder(
          builder: (context, setLocalState) {
            return Dialog(
              backgroundColor: Colors.transparent,
              insetPadding: const EdgeInsets.symmetric(
                horizontal: 30,
                vertical: 70,
              ),
              child: Container(
                width: 300,
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(26),
                ),
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Stack(
                        children: [
                          ClipRRect(
                            borderRadius: const BorderRadius.vertical(
                              top: Radius.circular(26),
                            ),
                            child: Container(
                              height: 100,
                              width: double.infinity,
                              color: const Color(0xFFFFEFE6),
                              child: item.imageUrl.isNotEmpty
                                  ? Image.network(
                                      item.imageUrl,
                                      fit: BoxFit.contain,
                                    )
                                  : Icon(
                                      item.icon,
                                      size: 80,
                                      color: colors.orange,
                                    ),
                            ),
                          ),
                          Positioned(
                            top: 14,
                            left: 14,
                            child: _roundIcon(
                              icon: Icons.keyboard_arrow_down,
                              onTap: () => Navigator.pop(context),
                            ),
                          ),
                          Positioned(
                            top: 14,
                            right: 64,
                            child: _roundIcon(
                              icon: Icons.bookmark_border,
                              onTap: () {},
                            ),
                          ),
                          Positioned(
                            top: 14,
                            right: 14,
                            child: _roundIcon(
                              icon: Icons.ios_share,
                              onTap: () {},
                            ),
                          ),
                          const Positioned(
                            bottom: 12,
                            left: 0,
                            right: 0,
                            child: Center(
                              // child: Text(
                              //   '12 MINS',
                              //   style: TextStyle(
                              //     fontSize: 12,
                              //     fontWeight: FontWeight.w800,
                              //     color: Colors.black54,
                              //   ),
                              // ),
                            ),
                          ),
                        ],
                      ),

                      Padding(
                        padding: const EdgeInsets.all(14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              item.name,
                              style: TextStyle(
                                color: colors.text,
                                fontSize: 18,
                                fontWeight: FontWeight.w900,
                              ),
                            ),

                            const SizedBox(height: 6),

                            Text(
                              selected.unit,
                              style: TextStyle(
                                color: colors.textSoft,
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                              ),
                            ),

                            if (variants.length > 1) ...[
                              const SizedBox(height: 14),
                              Wrap(
                                spacing: 10,
                                runSpacing: 10,
                                children: variants.map((v) {
                                  final isSelected =
                                      v.unit == selected.unit &&
                                      v.price == selected.price;

                                  return InkWell(
                                    onTap: () {
                                      setLocalState(() {
                                        selected = v;
                                      });
                                    },
                                    child: Container(
                                      width: 120,
                                      padding: const EdgeInsets.all(12),
                                      decoration: BoxDecoration(
                                        color: Colors.white,
                                        borderRadius: BorderRadius.circular(14),
                                        border: Border.all(
                                          color: isSelected
                                              ? Colors.blue
                                              : const Color(0xFFE4E4E4),
                                          width: isSelected ? 2 : 1,
                                        ),
                                      ),
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            v.unit,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              color: colors.text,
                                              fontSize: 14,
                                              fontWeight: FontWeight.w900,
                                            ),
                                          ),
                                          const SizedBox(height: 6),
                                          if (v.offer.isNotEmpty)
                                            Text(
                                              v.offer,
                                              style: const TextStyle(
                                                color: Color(0xFF008060),
                                                fontWeight: FontWeight.w900,
                                                fontSize: 12,
                                              ),
                                            ),
                                          const SizedBox(height: 5),
                                          Row(
                                            children: [
                                              Text(
                                                v.price,
                                                style: TextStyle(
                                                  color: colors.text,
                                                  fontSize: 15,
                                                  fontWeight: FontWeight.w900,
                                                ),
                                              ),
                                              const SizedBox(width: 5),
                                              if (v.mrp.isNotEmpty)
                                                Flexible(
                                                  child: Text(
                                                    v.mrp,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                    style: const TextStyle(
                                                      color: Colors.black45,
                                                      decoration: TextDecoration
                                                          .lineThrough,
                                                      fontSize: 12,
                                                    ),
                                                  ),
                                                ),
                                            ],
                                          ),
                                        ],
                                      ),
                                    ),
                                  );
                                }).toList(),
                              ),
                            ],

                            const SizedBox(height: 18),

                            Row(
                              children: [
                                Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    if (selected.offer.isNotEmpty)
                                      Text(
                                        selected.offer,
                                        style: const TextStyle(
                                          color: Color(0xFF008060),
                                          fontWeight: FontWeight.w900,
                                          fontSize: 14,
                                        ),
                                      ),
                                    Row(
                                      children: [
                                        Text(
                                          selected.price,
                                          style: TextStyle(
                                            color: colors.text,
                                            fontSize: 22,
                                            fontWeight: FontWeight.w900,
                                          ),
                                        ),
                                        const SizedBox(width: 6),
                                        if (selected.mrp.isNotEmpty)
                                          Text(
                                            selected.mrp,
                                            style: const TextStyle(
                                              color: Colors.black45,
                                              decoration:
                                                  TextDecoration.lineThrough,
                                              fontSize: 13,
                                            ),
                                          ),
                                      ],
                                    ),
                                  ],
                                ),
                                const Spacer(),
                                SizedBox(
                                  height: 48,
                                  width: 130,
                                  child: ElevatedButton(
                                    onPressed: () {
                                      onAdd(selected);
                                      Navigator.pop(context);
                                    },
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: colors.orange,
                                      foregroundColor: Colors.white,
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(12),
                                      ),
                                    ),
                                    child: const Text(
                                      'ADD',
                                      style: TextStyle(
                                        fontWeight: FontWeight.w900,
                                        fontSize: 18,
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),

                            const SizedBox(height: 16),

                            Container(
                              width: double.infinity,
                              padding: const EdgeInsets.all(14),
                              decoration: BoxDecoration(
                                border: Border.all(color: colors.border),
                                borderRadius: BorderRadius.circular(14),
                              ),
                              child: const Padding(
                                padding: EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 8,
                                ),
                                child: Row(
                                  mainAxisAlignment:
                                      MainAxisAlignment.spaceBetween,
                                  children: [
                                    Text(
                                      'Payment Offers  ›',
                                      style: TextStyle(
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                    Text(
                                      '₹100 OFF',
                                      style: TextStyle(
                                        fontWeight: FontWeight.w900,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),

                            // const SizedBox(height: 12),

                            // Center(
                            //   child: Text(
                            //     'View product details ⌄',
                            //     style: TextStyle(
                            //       color: colors.orange,
                            //       fontWeight: FontWeight.w900,
                            //     ),
                            //   ),
                            // ),
                          ],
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
  }

  Widget _roundIcon({required IconData icon, required VoidCallback onTap}) {
    return InkWell(
      onTap: onTap,
      child: Container(
        height: 38,
        width: 38,
        decoration: BoxDecoration(
          color: Colors.white.withOpacity(0.9),
          shape: BoxShape.circle,
        ),
        child: Icon(icon, size: 22),
      ),
    );
  }
}

class _PromoStrip extends StatelessWidget {
  const _PromoStrip({required this.colors});

  final _DayliColors colors;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 18, 12, 0),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: colors.greenSoft,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          Icon(Icons.local_offer_rounded, color: colors.green, size: 34),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              'Daily milk subscription, vegetables and pooja items in one app',
              style: TextStyle(
                color: colors.text,
                fontWeight: FontWeight.w900,
                fontSize: 14,
              ),
            ),
          ),
          OutlinedButton(
            onPressed: () {},
            style: OutlinedButton.styleFrom(
              side: BorderSide(color: colors.green),
              foregroundColor: colors.green,
              visualDensity: VisualDensity.compact,
            ),
            child: const Text('VIEW'),
          ),
        ],
      ),
    );
  }
}

class _HomeBanner {
  final String title;
  final String subtitle;
  final String cta;
  final IconData icon;
  final String image;

  const _HomeBanner({
    required this.title,
    required this.subtitle,
    required this.cta,
    required this.icon,
    required this.image,
  });
}

class _CategoryItem {
  final String title;
  final IconData icon;
  final List<_SubCategoryItem> children;

  const _CategoryItem(this.title, this.icon, {this.children = const []});
}

class _SubCategoryItem {
  final String title;
  final IconData icon;

  const _SubCategoryItem(this.title, this.icon);
}

class _DayliProductSearchDelegate extends SearchDelegate<_ProductItem?> {
  _DayliProductSearchDelegate({required this.products, required this.colors});

  final List<_ProductItem> products;
  final _DayliColors colors;

  @override
  String get searchFieldLabel => 'Search milk, veggies, pooja items';

  @override
  List<Widget>? buildActions(BuildContext context) {
    return [
      if (query.isNotEmpty)
        IconButton(
          icon: const Icon(Icons.close),
          onPressed: () {
            query = '';
          },
        ),
    ];
  }

  @override
  Widget? buildLeading(BuildContext context) {
    return IconButton(
      icon: const Icon(Icons.arrow_back),
      onPressed: () {
        close(context, null);
      },
    );
  }

  List<_ProductItem> _results() {
    final q = query.trim().toLowerCase();

    if (q.isEmpty) {
      return products.take(20).toList();
    }

    return products.where((p) {
      return p.name.toLowerCase().contains(q) ||
          p.unit.toLowerCase().contains(q);
    }).toList();
  }

  @override
  Widget buildResults(BuildContext context) {
    return _buildList(context);
  }

  @override
  Widget buildSuggestions(BuildContext context) {
    return _buildList(context);
  }

  Widget _buildList(BuildContext context) {
    final results = _results();

    if (results.isEmpty) {
      return const Center(child: Text('No products found'));
    }

    return ListView.separated(
      padding: const EdgeInsets.all(12),
      itemCount: results.length,
      separatorBuilder: (_, __) => const Divider(height: 1),
      itemBuilder: (context, index) {
        final item = results[index];

        return ListTile(
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 4,
            vertical: 6,
          ),
          leading: ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: item.imageUrl.isNotEmpty
                ? Image.network(
                    item.imageUrl,
                    width: 52,
                    height: 52,
                    fit: BoxFit.cover,
                  )
                : Icon(item.icon, color: colors.orange, size: 34),
          ),
          title: Text(
            item.name,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
          subtitle: Text(item.unit),
          trailing: Text(
            item.price,
            style: const TextStyle(fontWeight: FontWeight.w800),
          ),
          onTap: () {
            close(context, item);
          },
        );
      },
    );
  }
}

class _ProductItem {
  final String name;
  final String unit;
  final String price;
  final String mrp;
  final String offer;
  final String imageUrl;
  final IconData icon;
  final List<_ProductItem> variants;

  final int? productId;
  final int? variantId;
  final String? shopifyProductGid;
  final String? shopifyVariantGid;

  const _ProductItem(
    this.name,
    this.unit,
    this.price,
    this.mrp,
    this.offer,
    this.icon, {
    this.imageUrl = '',
    this.variants = const [],
    this.productId,
    this.variantId,
    this.shopifyProductGid,
    this.shopifyVariantGid,
  });

  factory _ProductItem.fromApi(Map<String, dynamic> json) {
    final price = (json['price'] ?? 0).toString();
    final mrp = json['mrp'];

    return _ProductItem(
      json['name'] ?? '',
      json['unit'] ?? json['variant'] ?? '',
      '₹$price',
      mrp == null ? '' : '₹$mrp',
      (json['discount_percent'] ?? 0) > 0
          ? '${json['discount_percent']}% OFF'
          : '',
      Icons.image_rounded,
      imageUrl: json['image_url'] ?? '',
      productId: json['product_id'],
      variantId: json['variant_id'],
      shopifyProductGid: json['shopify_product_gid'],
      shopifyVariantGid: json['shopify_variant_gid'],
    );
  }

  _ProductItem copyWith({
    String? name,
    String? unit,
    String? price,
    String? mrp,
    String? offer,
    String? imageUrl,
    IconData? icon,
    List<_ProductItem>? variants,
    int? productId,
    int? variantId,
    String? shopifyProductGid,
    String? shopifyVariantGid,
  }) {
    return _ProductItem(
      name ?? this.name,
      unit ?? this.unit,
      price ?? this.price,
      mrp ?? this.mrp,
      offer ?? this.offer,
      icon ?? this.icon,
      imageUrl: imageUrl ?? this.imageUrl,
      variants: variants ?? this.variants,
      productId: productId ?? this.productId,
      variantId: variantId ?? this.variantId,
      shopifyProductGid: shopifyProductGid ?? this.shopifyProductGid,
      shopifyVariantGid: shopifyVariantGid ?? this.shopifyVariantGid,
    );
  }
}

class _DayliColors {
  final Color orange = const Color(0xFFFF6A00);
  final Color brown = const Color(0xFF8A3F00);
  final Color bg = const Color(0xFFFFFBF6);
  final Color softOrange = const Color(0xFFFFEEE2);
  final Color border = const Color(0xFFF1D9C7);
  final Color text = const Color(0xFF222222);
  final Color textSoft = const Color(0xFF6D625C);
  final Color green = const Color(0xFF087F5B);
  final Color greenSoft = const Color(0xFFE6F7EF);
  final Color blue = const Color(0xFF0077A8);
  final Color blueSoft = const Color(0xFFE8F7FF);
}

class _CartItem {
  final _ProductItem item;
  int qty;

  _CartItem({required this.item, this.qty = 1});

  double get priceValue {
    return double.tryParse(
          item.price.replaceAll('₹', '').replaceAll(',', '').trim(),
        ) ??
        0;
  }

  double get lineTotal => priceValue * qty;
}
