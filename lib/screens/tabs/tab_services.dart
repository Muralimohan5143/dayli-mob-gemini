import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import 'package:dayli/screens/services/today_food_menu_screen.dart';
import 'package:dayli/screens/services/weekly_food_regimen_screen.dart';
import 'package:dayli/screens/services/chef_upload_menu_screen.dart';
import 'package:dayli/screens/services/service_provider_list_screen.dart';
import 'package:dayli/screens/services/customer_service_feed_screen.dart';

class TabServices extends StatefulWidget {
  final String apiBaseUrl;
  final String authToken;

  const TabServices({
    super.key,
    required this.apiBaseUrl,
    required this.authToken,
  });

  @override
  State<TabServices> createState() => _TabServicesState();
}

class _TabServicesState extends State<TabServices> {
  int _mainTab = 0; // 0 Services, 1 Requests, 2 Subscriptions
  int _selectedCategoryTab = 0;
  int _requestTab = 0;
  int _serviceBannerIndex = 0;

  final PageController _serviceBannerController = PageController(
    viewportFraction: 0.96,
  );
  final TextEditingController _serviceSearchController =
      TextEditingController();

  List<String> _tabs = [];
  List<Map<String, dynamic>> _services = [];
  List<Map<String, dynamic>> _allServices = [];
  final Map<String, List<Map<String, dynamic>>> _servicesCache = {};
  final Map<String, Future<List<Map<String, dynamic>>>> _servicesInFlight = {};
  List<Map<String, dynamic>> _serviceAds = [];
  bool _loadingCategories = true;
  bool _loadingServices = false;
  String? _serviceError;

  bool _loadingRequests = true;
  bool _loadingServiceAds = true;
  List<Map<String, dynamic>> _requests = [];

  @override
  void initState() {
    super.initState();
    _loadServiceCategories();
    _loadRequests();
    _loadServiceAds();
  }

  @override
  void dispose() {
    _serviceBannerController.dispose();
    _serviceSearchController.dispose();
    super.dispose();
  }

  Future<void> _loadServiceCategories() async {
    setState(() {
      _loadingCategories = true;
      _serviceError = null;
    });

    try {
      final res = await http.get(
        Uri.parse('${widget.apiBaseUrl}/mobile/services/categories'),
        headers: {
          'Authorization': 'Bearer ${widget.authToken}',
          'Accept': 'application/json',
        },
      );

      final body = jsonDecode(res.body);

      if (res.statusCode == 200 && body['status'] == true) {
        final cats = (body['data'] as List).map((e) => e.toString()).toList();

        setState(() {
          _tabs = ['All', ...cats];
          _selectedCategoryTab = 0;
        });

        await _loadServicesByCategory('All');
      } else {
        setState(() => _serviceError = 'Failed to load categories');
      }
    } catch (e) {
      setState(() => _serviceError = e.toString());
    } finally {
      if (mounted) setState(() => _loadingCategories = false);
    }
  }

  Future<void> _loadServicesByCategory(
    String category, {
    bool forceRefresh = false,
  }) async {
    final cacheKey = category.trim().toLowerCase();

    if (!forceRefresh && _servicesCache.containsKey(cacheKey)) {
      if (!mounted) return;
      final cached = _servicesCache[cacheKey]!;
      setState(() {
        _allServices = List<Map<String, dynamic>>.from(cached);
        _services = List<Map<String, dynamic>>.from(cached);
        _loadingServices = false;
        _serviceError = null;
      });
      return;
    }

    setState(() {
      _loadingServices = true;
      _serviceError = null;
    });

    Future<List<Map<String, dynamic>>> load() async {
      final uri = category == 'All'
          ? Uri.parse('${widget.apiBaseUrl}/mobile/services')
          : Uri.parse(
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
      if (res.statusCode != 200 || body['status'] != true) {
        throw Exception('Failed to load services');
      }
      return List<Map<String, dynamic>>.from(body['data']);
    }

    try {
      if (forceRefresh) {
        _servicesCache.remove(cacheKey);
        _servicesInFlight.remove(cacheKey);
      }
      final rows = await _servicesInFlight.putIfAbsent(cacheKey, load);
      _servicesInFlight.remove(cacheKey);
      _servicesCache[cacheKey] = rows;
      if (!mounted) return;
      setState(() {
        _allServices = List<Map<String, dynamic>>.from(rows);
        _services = List<Map<String, dynamic>>.from(rows);
      });
    } catch (e) {
      _servicesInFlight.remove(cacheKey);
      if (mounted) setState(() => _serviceError = e.toString());
    } finally {
      if (mounted) setState(() => _loadingServices = false);
    }
  }

  Future<void> _loadRequests() async {
    setState(() => _loadingRequests = true);

    try {
      final res = await http.get(
        Uri.parse('${widget.apiBaseUrl}/mobile/customer/service-requests'),
        headers: {
          'Authorization': 'Bearer ${widget.authToken}',
          'Accept': 'application/json',
        },
      );

      final body = jsonDecode(res.body);

      if (res.statusCode == 200 && body['status'] == true) {
        setState(() {
          _requests = List<Map<String, dynamic>>.from(body['data']);
        });
      }
    } catch (e) {
      debugPrint('Load my service requests error: $e');
    } finally {
      if (mounted) setState(() => _loadingRequests = false);
    }
  }

  Future<void> _loadServiceAds() async {
    try {
      final res = await http.get(
        Uri.parse('${widget.apiBaseUrl}/mobile/ads?placement=services_top'),
        headers: {
          'Authorization': 'Bearer ${widget.authToken}',
          'Accept': 'application/json',
        },
      );

      if (res.statusCode < 200 || res.statusCode >= 300) {
        return;
      }

      final decoded = jsonDecode(res.body);

      if (!mounted) return;

      if (decoded is Map<String, dynamic>) {
        final data = decoded['data'];

        setState(() {
          if (data is Map) {
            _serviceAds = [Map<String, dynamic>.from(data)];
          } else {
            _serviceAds = [];
          }
        });
      }
    } catch (e) {
      debugPrint('Load service ads error: $e');
    } finally {
      if (mounted) {
        setState(() => _loadingServiceAds = false);
      }
    }
  }

  void _filterServices(String value) {
    final query = value.trim().toLowerCase();

    setState(() {
      if (query.isEmpty) {
        _services = List<Map<String, dynamic>>.from(_allServices);
        return;
      }

      _services = _allServices.where((item) {
        final title = '${item['title'] ?? ''}'.toLowerCase();
        final description = '${item['description'] ?? ''}'.toLowerCase();
        final provider = '${item['provider_name'] ?? ''}'.toLowerCase();
        final location =
            '${item['nagar'] ?? item['area'] ?? item['location'] ?? ''}'
                .toLowerCase();

        return title.contains(query) ||
            description.contains(query) ||
            provider.contains(query) ||
            location.contains(query);
      }).toList();
    });
  }

  String _serviceAdImageUrl(Map<String, dynamic> ad) {
    final direct = '${ad['image_url'] ?? ''}'.trim();
    if (direct.isNotEmpty) return direct;

    final path = '${ad['image_path'] ?? ''}'.trim();
    if (path.isEmpty) return '';
    if (path.startsWith('http://') || path.startsWith('https://')) return path;

    final uri = Uri.parse(widget.apiBaseUrl);
    final origin = '${uri.scheme}://${uri.authority}';
    final cleanPath = path.startsWith('/') ? path.substring(1) : path;

    if (cleanPath.startsWith('storage/')) {
      return '$origin/$cleanPath';
    }

    return '$origin/storage/$cleanPath';
  }

  String _serviceImageUrl(Map<String, dynamic> item) {
    final direct = '${item['image_url'] ?? ''}'.trim();
    if (direct.isNotEmpty) return direct;

    final path = '${item['img_src'] ?? item['image_path'] ?? ''}'.trim();
    if (path.isEmpty) return '';

    if (path.startsWith('http://') || path.startsWith('https://')) {
      return path;
    }

    final uri = Uri.parse(widget.apiBaseUrl);
    final origin = '${uri.scheme}://${uri.authority}';
    final cleanPath = path.startsWith('/') ? path.substring(1) : path;

    if (cleanPath.startsWith('storage/')) {
      return '$origin/$cleanPath';
    }

    return '$origin/storage/$cleanPath';
  }

  Future<void> _handleServiceAdTap(Map<String, dynamic> ad) async {
    final actionType = '${ad['action_type'] ?? ''}'.trim().toLowerCase();
    final actionValue = '${ad['action_value'] ?? ''}'.trim();

    if (actionType == 'category' && actionValue.isNotEmpty) {
      final index = _tabs.indexWhere(
        (tab) => tab.toLowerCase() == actionValue.toLowerCase(),
      );

      if (index >= 0) {
        setState(() {
          _selectedCategoryTab = index;
          _serviceSearchController.clear();
        });
        await _loadServicesByCategory(_tabs[index]);
        return;
      }
    }

    if (actionType == 'service' && actionValue.isNotEmpty) {
      final serviceId = int.tryParse(actionValue);
      Map<String, dynamic>? service;

      for (final item in _allServices) {
        final itemId = int.tryParse(
          '${item['service_id'] ?? item['id'] ?? ''}',
        );
        final title = '${item['title'] ?? ''}';

        if ((serviceId != null && itemId == serviceId) ||
            title.toLowerCase() == actionValue.toLowerCase()) {
          service = item;
          break;
        }
      }

      if (service != null && mounted) {
        final selectedService = service;

        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => ServiceProviderListScreen(
              category: selectedService['title']?.toString() ?? '',
              serviceId: selectedService['service_id'] ?? selectedService['id'],
              apiBaseUrl: widget.apiBaseUrl,
              authToken: widget.authToken,
            ),
          ),
        );
        return;
      }
    }

    if (!mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('${ad['title'] ?? 'Service offer'} selected')),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      color: _serviceCategoryBackground(_selectedServiceCategory),
      child: Column(
        children: [
          _buildTopTabs(),

          Expanded(
            child: IndexedStack(
              index: _mainTab,
              children: [
                _buildServicesTab(),
                _buildRequestsTab(),
                _buildSubscriptionsTab(),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTopTabs() {
    return _ServicesTopTabBar(
      selectedIndex: _mainTab,
      accentColor: _serviceCategoryColor(_selectedServiceCategory),
      onChanged: (i) {
        setState(() => _mainTab = i);
      },
    );
  }

  Widget _buildServicesTab() {
    return Column(
      children: [
        // Keep only the search bar fixed.
        _buildServicesSearchHeader(),

        // Banner, category panel and service cards scroll together.
        Expanded(child: _buildServicesScrollableBody()),
      ],
    );
  }

  Color _serviceCategoryColor(String title) {
    final t = title.toLowerCase();

    if (t == 'all') return const Color(0xFF5F8F89);
    if (t.contains('house')) return const Color(0xFF9A744E);
    if (t.contains('outdoor')) return const Color(0xFF6F8F3A);
    if (t.contains('security')) return const Color(0xFF536B86);
    if (t.contains('beauty')) return const Color(0xFFB7798C);
    if (t.contains('medical') || t.contains('health')) {
      return const Color(0xFF4F7D72);
    }
    if (t.contains('food')) return const Color(0xFFC28B49);
    if (t.contains('pooja')) return const Color(0xFFB08A3C);

    return const Color(0xFF7A9B76);
  }

  String get _selectedServiceCategory {
    if (_tabs.isEmpty ||
        _selectedCategoryTab < 0 ||
        _selectedCategoryTab >= _tabs.length) {
      return 'All';
    }

    return _tabs[_selectedCategoryTab];
  }

  Color _serviceCategoryBackground(String title) {
    final t = title.toLowerCase();

    if (t == 'all') return const Color(0xFFF3F8F7);
    if (t.contains('house')) return const Color(0xFFF7F0E8);
    if (t.contains('outdoor')) return const Color(0xFFEEF6E8);
    if (t.contains('security')) return const Color(0xFFEEF3F8);
    if (t.contains('beauty')) return const Color(0xFFF8EEF2);
    if (t.contains('medical') || t.contains('health')) {
      return const Color(0xFFEDF5F2);
    }
    if (t.contains('food')) return const Color(0xFFF8F1E8);
    if (t.contains('pooja')) return const Color(0xFFF8F3E8);

    return const Color(0xFFF3F8F7);
  }

  Color _serviceCategorySoftColor(String title) {
    final t = title.toLowerCase();

    if (t == 'all') return const Color(0xFFFFEEF1); // 🌸 Light Pink panel

    final accent = _serviceCategoryColor(title);
    return Color.alphaBlend(accent.withOpacity(0.11), Colors.white);
  }

  Color _serviceCategoryBorderColor(String title) {
    final accent = _serviceCategoryColor(title);
    return Color.alphaBlend(accent.withOpacity(0.30), Colors.white);
  }

  Color _serviceIconColor(String title) {
    final t = title.toLowerCase();

    if (t.contains('paint')) return const Color(0xFFE57373); // Pink
    if (t.contains('carpenter')) return const Color(0xFF9C6B3F); // Brown
    if (t.contains('plumb')) return const Color(0xFF42A5F5); // Blue
    if (t.contains('electric')) return const Color(0xFFFFB300); // Yellow
    if (t.contains('clean')) return const Color(0xFF43A047); // Green
    if (t.contains('ac')) return const Color(0xFF26C6DA); // Cyan
    if (t.contains('beauty')) return const Color(0xFFEC407A); // Rose
    if (t.contains('medical')) return const Color(0xFFEF5350); // Red

    return const Color(0xFF5F8F89);
  }

  Color _serviceIconBackground(String title) {
    return Color.alphaBlend(
      _serviceIconColor(title).withOpacity(.12),
      Colors.white,
    );
  }

  Widget _buildServiceCategories() {
    if (_loadingCategories) {
      return const SizedBox(
        height: 72,
        child: Center(child: CircularProgressIndicator()),
      );
    }

    if (_tabs.isEmpty) {
      return const SizedBox.shrink();
    }

    return Container(
      height: 72,
      color: _serviceCategoryBackground(_selectedServiceCategory),
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 0),
        decoration: BoxDecoration(
          color: _serviceCategorySoftColor(_selectedServiceCategory),
          border: Border.all(
            color: _serviceCategoryBorderColor(_selectedServiceCategory),
          ),
          borderRadius: BorderRadius.circular(18),
          boxShadow: [
            BoxShadow(
              color: Color(0x10000000),
              blurRadius: 10,
              offset: Offset(0, 4),
            ),
          ],
        ),
        child: ListView.builder(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          itemCount: _tabs.length,
          itemBuilder: (context, index) {
            final title = _tabs[index];
            final selected = _selectedCategoryTab == index;

            return Material(
              color: Colors.transparent,
              child: InkWell(
                onTap: () {
                  setState(() {
                    _selectedCategoryTab = index;
                    _serviceSearchController.clear();
                  });
                  _loadServicesByCategory(title);
                },
                borderRadius: BorderRadius.circular(14),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  width: 82,
                  margin: const EdgeInsets.symmetric(vertical: 6),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 5,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: selected
                        ? _serviceCategoryColor(title).withOpacity(0.12)
                        : Colors.white,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: selected
                          ? _serviceCategoryColor(title).withOpacity(0.60)
                          : const Color(0xFFE2E2E2),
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
                        _iconForCategory(title),
                        color: _serviceCategoryColor(title),
                        size: selected ? 24 : 22,
                      ),
                      const SizedBox(height: 3),
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: selected
                              ? _serviceCategoryColor(title)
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
        ),
      ),
    );
  }

  Widget _buildRequestsTab() {
    return Column(
      children: [
        const SizedBox(height: 16),
        Expanded(child: _buildMyRequests()),
      ],
    );
  }

  Widget _buildSubscriptionsTab() {
    return const Center(
      child: Padding(
        padding: EdgeInsets.all(24),
        child: Text(
          'No Active Service Subscriptions\n\nYou don’t have any recurring services yet.',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 16,
            color: Color(0xFF6B5B52),
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }

  Widget _buildServicesSearchHeader() {
    return Container(
      color: _serviceCategoryColor(_selectedServiceCategory),
      padding: const EdgeInsets.fromLTRB(12, 2, 12, 8),
      child: Container(
        height: 46,
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(12),
        ),
        child: TextField(
          controller: _serviceSearchController,
          onChanged: _filterServices,
          textInputAction: TextInputAction.search,
          decoration: InputDecoration(
            hintText: 'Search service / provider / nagar...',
            hintStyle: const TextStyle(color: Color(0xFF6D625C), fontSize: 14),
            prefixIcon: const Icon(
              Icons.search_rounded,
              color: Color(0xFF6D625C),
            ),
            suffixIcon: _serviceSearchController.text.isNotEmpty
                ? IconButton(
                    tooltip: 'Clear',
                    onPressed: () {
                      _serviceSearchController.clear();
                      _filterServices('');
                    },
                    icon: const Icon(
                      Icons.close_rounded,
                      color: Color(0xFF6D625C),
                    ),
                  )
                : const Icon(
                    Icons.mic_none_rounded,
                    color: Color(0xFFFF6A00),
                    size: 21,
                  ),
            filled: true,
            fillColor: Colors.white,
            contentPadding: const EdgeInsets.symmetric(vertical: 12),
            border: InputBorder.none,
            enabledBorder: InputBorder.none,
            focusedBorder: InputBorder.none,
          ),
        ),
      ),
    );
  }

  Widget _buildServiceAdBanner() {
    final ads = _serviceAds.isNotEmpty
        ? _serviceAds
        : <Map<String, dynamic>>[
            {
              'title': 'Home Services at Your Doorstep',
              'subtitle': 'Electrician, plumber, cleaning and more',
              'button_text': 'Book Now',
              'action_type': 'none',
              'image_url': '',
            },
          ];

    if (_loadingServiceAds && _serviceAds.isEmpty) {
      return Container(
        color: const Color(0xFFFFFBF6),
        padding: const EdgeInsets.fromLTRB(12, 6, 12, 5),
        child: Container(
          height: 88,
          decoration: BoxDecoration(
            color: const Color(0xFFF3F8FF),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: const Color(0xFFB9D8FF)),
          ),
          alignment: Alignment.center,
          child: const SizedBox(
            width: 24,
            height: 24,
            child: CircularProgressIndicator(strokeWidth: 2.4),
          ),
        ),
      );
    }

    return Container(
      color: const Color(0xFFFFFBF6),
      padding: const EdgeInsets.fromLTRB(0, 5, 0, 5),
      child: SizedBox(
        height: 112,
        child: PageView.builder(
          controller: _serviceBannerController,
          itemCount: ads.length,
          onPageChanged: (index) {
            setState(() => _serviceBannerIndex = index);
          },
          itemBuilder: (context, index) {
            final ad = ads[index];
            final imageUrl = _serviceAdImageUrl(ad);

            return Container(
              margin: const EdgeInsets.symmetric(horizontal: 5),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                color: const Color(0xFFF3F8FF),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: const Color(0xFF9CCBFF)),
              ),
              child: Stack(
                children: [
                  Row(
                    children: [
                      SizedBox(
                        width: 56,
                        height: 56,
                        child: imageUrl.isNotEmpty
                            ? ClipRRect(
                                borderRadius: BorderRadius.circular(12),
                                child: Image.network(
                                  imageUrl,
                                  fit: BoxFit.cover,
                                  errorBuilder: (_, __, ___) =>
                                      const _ServiceBannerFallbackIcon(),
                                ),
                              )
                            : const _ServiceBannerFallbackIcon(),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${ad['title'] ?? 'Home Services'}',
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Color(0xFF222222),
                                fontSize: 16.5,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                            const SizedBox(height: 5),
                            Text(
                              '${ad['subtitle'] ?? 'Trusted help near you'}',
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Color(0xFF6D625C),
                                fontSize: 12.5,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 10),
                      ElevatedButton(
                        onPressed: () => _handleServiceAdTap(ad),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF1976D2),
                          foregroundColor: Colors.white,
                          elevation: 0,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 13,
                            vertical: 10,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                        child: Text(
                          '${ad['button_text'] ?? 'Book Now'}',
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (ads.length > 1)
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: 0,
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: List.generate(
                          ads.length,
                          (dotIndex) => AnimatedContainer(
                            duration: const Duration(milliseconds: 220),
                            margin: const EdgeInsets.symmetric(horizontal: 3),
                            height: 5,
                            width: dotIndex == _serviceBannerIndex ? 20 : 6,
                            decoration: BoxDecoration(
                              color: dotIndex == _serviceBannerIndex
                                  ? const Color(0xFFFF6B00)
                                  : const Color(0x55FF6B00),
                              borderRadius: BorderRadius.circular(9),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _buildMyRequests() {
    final tabs = ['Pending', 'Confirmed', 'Fulfilled', 'Cancelled'];

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Container(
            height: 46,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(24),
              gradient: const LinearGradient(
                colors: [
                  Color(0xFFFFB066),
                  Color(0xFFFF7B7B),
                  Color(0xFFB86BFF),
                ],
              ),
            ),
            child: Row(
              children: List.generate(tabs.length, (index) {
                final selected = _requestTab == index;

                return Expanded(
                  child: GestureDetector(
                    onTap: () {
                      setState(() {
                        _requestTab = index;
                      });
                    },
                    child: Container(
                      margin: const EdgeInsets.all(4),
                      decoration: BoxDecoration(
                        color: selected ? Colors.white : Colors.transparent,
                        borderRadius: BorderRadius.circular(20),
                      ),
                      alignment: Alignment.center,
                      child: Text(
                        tabs[index],
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          color: selected ? Colors.black87 : Colors.white,
                        ),
                      ),
                    ),
                  ),
                );
              }),
            ),
          ),
        ),

        const SizedBox(height: 18),

        Expanded(child: _buildRequestList()),
      ],
    );
  }

  Widget _buildRequestList() {
    if (_loadingRequests) {
      return const Center(child: CircularProgressIndicator());
    }

    final statusMap = ['posted', 'customer_review', 'completed', 'cancelled'];

    final items = _requests.where((e) {
      return (e['status'] ?? '') == statusMap[_requestTab];
    }).toList();

    if (items.isEmpty) {
      return Center(
        child: Text(
          'No ${['Pending', 'Confirmed', 'Fulfilled', 'Cancelled'][_requestTab]} Requests',
        ),
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      itemCount: items.length,
      itemBuilder: (_, index) {
        final item = items[index];
        return _buildRequestCard(item);
      },
    );
  }

  Widget _buildServicesScrollableBody() {
    return ListView(
      padding: EdgeInsets.zero,
      children: [
        _buildServiceAdBanner(),
        _buildServiceCategories(),
        const SizedBox(height: 2),

        if (_loadingServices)
          const SizedBox(
            height: 220,
            child: Center(child: CircularProgressIndicator()),
          )
        else if (_serviceError != null)
          SizedBox(
            height: 220,
            child: Center(
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Text(_serviceError!, textAlign: TextAlign.center),
              ),
            ),
          )
        else if (_services.isEmpty)
          const SizedBox(
            height: 220,
            child: Center(child: Text('No services found')),
          )
        else
          ..._services.map(_buildServiceCard),

        const SizedBox(height: 20),
      ],
    );
  }

  int _serviceShapeIndex(Map<String, dynamic> item) {
    final rawId = item['service_id'] ?? item['id'] ?? 0;
    final id = int.tryParse(rawId.toString()) ?? 0;

    return id % 6;
  }

  Widget _buildShapedServiceImage({
    required Map<String, dynamic> item,
    required String title,
    required String imageUrl,
  }) {
    final shapeIndex = _serviceShapeIndex(item);

    Widget image = imageUrl.isNotEmpty
        ? Image.network(
            imageUrl,
            width: double.infinity,
            height: double.infinity,
            fit: BoxFit.cover,
            webHtmlElementStrategy: WebHtmlElementStrategy.prefer,
            errorBuilder: (_, error, stackTrace) {
              debugPrint('Service image failed: $imageUrl | $error');

              return Container(
                color: _serviceIconBackground(title),
                alignment: Alignment.center,
                child: Icon(
                  _iconForService(title),
                  color: _serviceIconColor(title),
                  size: 42,
                ),
              );
            },
          )
        : Container(
            color: _serviceIconBackground(title),
            alignment: Alignment.center,
            child: Icon(
              _iconForService(title),
              color: _serviceIconColor(title),
              size: 42,
            ),
          );

    switch (shapeIndex) {
      // Rounded rectangle
      case 0:
        return ClipRRect(borderRadius: BorderRadius.circular(14), child: image);

      // Right-facing half-circle
      case 1:
        return ClipPath(clipper: const RightHalfCircleClipper(), child: image);

      // Diagonal cut
      case 2:
        return ClipPath(clipper: const DiagonalImageClipper(), child: image);

      // Circle
      case 3:
        return Padding(
          padding: const EdgeInsets.all(10),
          child: ClipOval(child: image),
        );

      // Hexagon
      case 4:
        return Padding(
          padding: const EdgeInsets.all(6),
          child: ClipPath(clipper: const HexagonImageClipper(), child: image),
        );

      // Triangle
      case 5:
        return Padding(
          padding: const EdgeInsets.all(6),
          child: ClipPath(clipper: const TriangleImageClipper(), child: image),
        );

      default:
        return image;
    }
  }

  Widget _buildServiceCard(Map<String, dynamic> item) {
    final title = item['title']?.toString() ?? '';
    final description = item['description']?.toString() ?? '';

    final rawImageUrl = _serviceImageUrl(item);
    final imageUrl = rawImageUrl.replaceFirst('localhost', '127.0.0.1');

    return GestureDetector(
      onTap: () {
        if (item['title'] == 'Today’s Menu') {
          Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => TodayFoodMenuScreen(
                apiBaseUrl: widget.apiBaseUrl,
                authToken: widget.authToken,
              ),
            ),
          );
          return;
        }

        if (item['title'] == 'Weekly Regimen') {
          Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => const WeeklyFoodRegimenScreen()),
          );
          return;
        }

        if (item['title'] == 'Chef Upload Menu') {
          Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => ChefUploadMenuScreen(
                apiBaseUrl: widget.apiBaseUrl,
                authToken: widget.authToken,
              ),
            ),
          );
          return;
        }

        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => ServiceProviderListScreen(
              category: title,
              serviceId: item['service_id'] ?? item['id'],
              apiBaseUrl: widget.apiBaseUrl,
              authToken: widget.authToken,
            ),
          ),
        );
      },
      child: Container(
        height: 142,
        margin: const EdgeInsets.fromLTRB(6, 0, 6, 2),
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: _serviceCategoryBorderColor(_selectedServiceCategory),
          ),
          boxShadow: const [
            BoxShadow(
              color: Color(0x0F000000),
              blurRadius: 12,
              offset: Offset(0, 5),
            ),
          ],
        ),
        child: Row(
          children: [
            // LEFT 38% — IMAGE
            // LEFT 38% — HALF-CIRCLE IMAGE
            // LEFT 38% — SERVICE-SPECIFIC IMAGE SHAPE
            Expanded(
              flex: 54,
              child: Padding(
                padding: const EdgeInsets.only(left: 7, top: 5, bottom: 5),
                child: _buildShapedServiceImage(
                  item: item,
                  title: title,
                  imageUrl: imageUrl,
                ),
              ),
            ),

            // RIGHT 62% — TITLE + DESCRIPTION
            Expanded(
              flex: 60,
              child: Container(
                color: Colors.white,
                padding: const EdgeInsets.fromLTRB(12, 16, 12, 16),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 16.5,
                              fontWeight: FontWeight.w800,
                              color: Color(0xFF343A40),
                            ),
                          ),
                          const SizedBox(height: 7),
                          Text(
                            description,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 13,
                              height: 1.30,
                              color: Color(0xFF5F6872),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      width: 34,
                      height: 34,
                      decoration: const BoxDecoration(
                        color: Color(0xFFF8F8F2),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(
                        Icons.chevron_right_rounded,
                        color: Color(0xFF5F6872),
                        size: 24,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _showAddServiceModal() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) {
        String? expandedType;

        return StatefulBuilder(
          builder: (context, setModalState) {
            return Container(
              height: MediaQuery.of(context).size.height * 0.82,
              padding: const EdgeInsets.all(20),
              decoration: const BoxDecoration(
                color: Color(0xFFFFEFE4),
                borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Add Service Request',
                    style: TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w800,
                      color: Color(0xFF2D2420),
                    ),
                  ),
                  const SizedBox(height: 18),

                  Expanded(
                    child: ListView.builder(
                      itemCount: _tabs.length,
                      itemBuilder: (context, index) {
                        final type = _tabs[index];

                        if (type == 'All') {
                          return const SizedBox.shrink();
                        }

                        final isOpen = expandedType == type;

                        return Container(
                          margin: const EdgeInsets.only(bottom: 12),
                          decoration: BoxDecoration(
                            color: const Color(0xFFFFF8F3),
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(color: const Color(0xFFEAD9CC)),
                          ),
                          child: Column(
                            children: [
                              ListTile(
                                leading: Icon(
                                  _iconForCategory(type),
                                  color: Colors.orange,
                                ),
                                title: Text(
                                  type,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w800,
                                    fontSize: 16,
                                  ),
                                ),
                                trailing: Icon(
                                  isOpen
                                      ? Icons.keyboard_arrow_up
                                      : Icons.chevron_right,
                                ),
                                onTap: () async {
                                  setModalState(() {
                                    expandedType = isOpen ? null : type;
                                  });

                                  if (!isOpen) {
                                    await _loadServicesByCategory(type);
                                  }
                                },
                              ),

                              if (isOpen)
                                Padding(
                                  padding: const EdgeInsets.fromLTRB(
                                    14,
                                    0,
                                    14,
                                    14,
                                  ),
                                  child: Column(
                                    children: _services.map((item) {
                                      return GestureDetector(
                                        onTap: () {
                                          Navigator.pop(context);

                                          Navigator.push(
                                            context,
                                            MaterialPageRoute(
                                              builder: (_) =>
                                                  ServiceProviderListScreen(
                                                    category:
                                                        item['title']
                                                            ?.toString() ??
                                                        '',
                                                    serviceId:
                                                        item['service_id'] ??
                                                        item['id'],
                                                    apiBaseUrl:
                                                        widget.apiBaseUrl,
                                                    authToken: widget.authToken,
                                                  ),
                                            ),
                                          );
                                        },
                                        child: Container(
                                          margin: const EdgeInsets.only(
                                            bottom: 10,
                                          ),
                                          padding: const EdgeInsets.all(14),
                                          decoration: BoxDecoration(
                                            color: Colors.white,
                                            borderRadius: BorderRadius.circular(
                                              14,
                                            ),
                                            border: Border.all(
                                              color: const Color(0xFFEAD9CC),
                                            ),
                                          ),
                                          child: Row(
                                            children: [
                                              Icon(
                                                _iconForService(
                                                  item['title']?.toString() ??
                                                      '',
                                                ),
                                                color: Colors.orange,
                                              ),
                                              const SizedBox(width: 12),
                                              Expanded(
                                                child: Column(
                                                  crossAxisAlignment:
                                                      CrossAxisAlignment.start,
                                                  children: [
                                                    Text(
                                                      item['title']
                                                              ?.toString() ??
                                                          '',
                                                      style: const TextStyle(
                                                        fontWeight:
                                                            FontWeight.w800,
                                                        fontSize: 15,
                                                      ),
                                                    ),
                                                    const SizedBox(height: 4),
                                                    Text(
                                                      item['description']
                                                              ?.toString() ??
                                                          '',
                                                      style: const TextStyle(
                                                        fontSize: 13,
                                                        color: Color(
                                                          0xFF6B5B52,
                                                        ),
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                              ),
                                              const Icon(Icons.chevron_right),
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
                      },
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  Future<void> _openFeed(Map<String, dynamic> item) async {
    final changed = await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => CustomerServiceFeedScreen(
          requestId: item['id'],
          apiBaseUrl: widget.apiBaseUrl,
          authToken: widget.authToken,
        ),
      ),
    );

    if (changed == true) {
      await _loadRequests();
    }
  }

  Widget _buildRequestCard(Map<String, dynamic> item) {
    final status = item['status']?.toString() ?? '';
    final responseCount = int.tryParse(item['response_count'].toString()) ?? 0;

    return Card(
      margin: const EdgeInsets.only(bottom: 14),
      elevation: 0,
      color: const Color(0xFFFFEFE4),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: const BorderSide(color: Color(0xFFEAD9CC)),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: () => _openFeed(item),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(Icons.assignment_outlined, color: Colors.orange),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item['title']?.toString() ?? 'Service Request',
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(item['service_title']?.toString() ?? ''),
                    const SizedBox(height: 8),
                    Text(
                      item['preferred_date']?.toString() ?? '',
                      style: const TextStyle(color: Colors.grey),
                    ),
                  ],
                ),
              ),
              Chip(
                label: Text(_statusLabel(status, responseCount)),
                backgroundColor: _statusColor(status).withOpacity(0.12),
                labelStyle: TextStyle(
                  color: _statusColor(status),
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Color _statusColor(String status) {
    switch (status) {
      case 'posted':
        return Colors.orange;
      case 'customer_review':
        return Colors.blue;
      case 'assigned':
        return Colors.green;
      case 'completed':
        return Colors.teal;
      case 'cancelled':
        return Colors.red;
      default:
        return Colors.grey;
    }
  }

  String _statusLabel(String status, int responseCount) {
    if (status == 'customer_review') return '$responseCount responses';
    if (status == 'posted') return 'Waiting';
    if (status == 'assigned') return 'Assigned';
    if (status == 'completed') return 'Completed';
    if (status == 'cancelled') return 'Cancelled';
    return status;
  }

  IconData _iconForCategory(String title) {
    final t = title.toLowerCase();

    if (t == 'all') return Icons.grid_view_rounded;
    if (t.contains('beauty')) return Icons.spa;
    if (t.contains('house')) return Icons.home_repair_service;
    if (t.contains('delivery')) return Icons.delivery_dining;
    if (t.contains('medical') || t.contains('health')) {
      return Icons.medical_services;
    }
    if (t.contains('education')) return Icons.school;
    if (t.contains('food')) return Icons.restaurant;
    if (t.contains('pooja')) return Icons.temple_hindu;

    return Icons.miscellaneous_services;
  }

  IconData _iconForService(String title) {
    final t = title.toLowerCase();

    if (t.contains('electric')) return Icons.electrical_services;
    if (t.contains('plumb')) return Icons.plumbing;
    if (t.contains('carpenter')) return Icons.handyman;
    if (t.contains('ac')) return Icons.ac_unit;
    if (t.contains('clean')) return Icons.cleaning_services;
    if (t.contains('paint')) return Icons.format_paint;

    if (t.contains('beauty') ||
        t.contains('pedicure') ||
        t.contains('manicure')) {
      return Icons.spa;
    }

    if (t.contains('mehendi')) return Icons.brush;
    if (t.contains('makeup')) return Icons.face_retouching_natural;

    if (t.contains('doctor') || t.contains('nurse')) {
      return Icons.medical_services;
    }

    if (t.contains('physio')) return Icons.accessibility_new;
    if (t.contains('tutor')) return Icons.school;
    if (t.contains('music')) return Icons.music_note;
    if (t.contains('priest') || t.contains('pooja')) return Icons.temple_hindu;
    if (t.contains('delivery')) return Icons.delivery_dining;
    if (t.contains('food')) return Icons.restaurant;

    return Icons.home_repair_service;
  }
}

class RightHalfCircleClipper extends CustomClipper<Path> {
  const RightHalfCircleClipper();

  @override
  Path getClip(Size size) {
    return Path()
      ..moveTo(0, 0)
      ..lineTo(size.width * 0.58, 0)
      ..quadraticBezierTo(
        size.width,
        size.height * 0.15,
        size.width,
        size.height * 0.50,
      )
      ..quadraticBezierTo(
        size.width,
        size.height * 0.85,
        size.width * 0.58,
        size.height,
      )
      ..lineTo(0, size.height)
      ..close();
  }

  @override
  bool shouldReclip(covariant RightHalfCircleClipper oldClipper) => false;
}

class DiagonalImageClipper extends CustomClipper<Path> {
  const DiagonalImageClipper();

  @override
  Path getClip(Size size) {
    return Path()
      ..moveTo(0, 0)
      ..lineTo(size.width, 0)
      ..lineTo(size.width * 0.78, size.height)
      ..lineTo(0, size.height)
      ..close();
  }

  @override
  bool shouldReclip(covariant DiagonalImageClipper oldClipper) => false;
}

class HexagonImageClipper extends CustomClipper<Path> {
  const HexagonImageClipper();

  @override
  Path getClip(Size size) {
    return Path()
      ..moveTo(size.width * 0.25, 0)
      ..lineTo(size.width * 0.75, 0)
      ..lineTo(size.width, size.height * 0.50)
      ..lineTo(size.width * 0.75, size.height)
      ..lineTo(size.width * 0.25, size.height)
      ..lineTo(0, size.height * 0.50)
      ..close();
  }

  @override
  bool shouldReclip(covariant HexagonImageClipper oldClipper) => false;
}

class TriangleImageClipper extends CustomClipper<Path> {
  const TriangleImageClipper();

  @override
  Path getClip(Size size) {
    return Path()
      ..moveTo(0, 0)
      ..lineTo(size.width, size.height * 0.50)
      ..lineTo(0, size.height)
      ..close();
  }

  @override
  bool shouldReclip(covariant TriangleImageClipper oldClipper) => false;
}

class _ServiceBannerFallbackIcon extends StatelessWidget {
  const _ServiceBannerFallbackIcon();

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: const Color(0xFFE6F1FF),
        borderRadius: BorderRadius.circular(12),
      ),
      child: const Icon(
        Icons.home_repair_service_rounded,
        color: Color(0xFF1976D2),
        size: 42,
      ),
    );
  }
}

class _ServicesTopTabBar extends StatelessWidget {
  const _ServicesTopTabBar({
    required this.selectedIndex,
    required this.accentColor,
    required this.onChanged,
  });

  final int selectedIndex;
  final Color accentColor;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    const tabs = ['Services', 'Requests', 'Subscriptions'];

    return Container(
      color: accentColor,
      padding: const EdgeInsets.fromLTRB(12, 3, 12, 4),
      child: SizedBox(
        height: 50,
        child: Stack(
          children: [
            Positioned.fill(
              child: CustomPaint(
                painter: _ServicesTabLinePainter(selectedIndex: selectedIndex),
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
                                  ? accentColor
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
      ),
    );
  }
}

class _ServicesTabLinePainter extends CustomPainter {
  _ServicesTabLinePainter({required this.selectedIndex});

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
  bool shouldRepaint(covariant _ServicesTabLinePainter oldDelegate) {
    return oldDelegate.selectedIndex != selectedIndex;
  }
}
