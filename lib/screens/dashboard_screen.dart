import 'package:flutter/material.dart';

// relative imports
import 'tabs/tab_dashboard.dart';
import 'tabs/tab_orders.dart';
import 'tabs/tab_subscriptions.dart';
import 'tabs/tab_my_work.dart'; // ✅ NEW
// import 'tabs/tab_my_supplies.dart';
import 'tabs/tab_my_day.dart';
import 'tabs/tab_services.dart';

import 'tabs/tab_profile.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '/services/my_work_api.dart';
import 'notifications_screen.dart';
import 'cart_screen.dart';

/// Customer dashboard with 5 tabs:
/// Home / Orders / Subs / Wallet / Profile
class MainDashboardShell extends StatefulWidget {
  final String apiBaseUrl;
  final String authToken;
  final String mobileNumber;
  final int initialTabIndex;

  const MainDashboardShell({
    super.key,
    required this.apiBaseUrl,
    required this.authToken,
    required this.mobileNumber,
    this.initialTabIndex = 0,
  });

  @override
  State<MainDashboardShell> createState() => _MainDashboardShellState();
}

class _MainDashboardShellState extends State<MainDashboardShell> {
  late int _currentIndex;
  int _subsAutoOpenKey = 0;
  final Set<int> _visitedTabs = <int>{};

  late final Future<bool> _myJobsAccessFuture;

  @override
  void initState() {
    super.initState();

    _currentIndex = widget.initialTabIndex;
    _visitedTabs.add(_currentIndex);

    _myJobsAccessFuture = _hasMyJobsAccess();

    _loadInitialTab();
  }

  Future<void> _loadInitialTab() async {
    final prefs = await SharedPreferences.getInstance();
    final savedIndex = prefs.getInt('dashboard_tab_index');

    if (savedIndex != null && mounted) {
      setState(() {
        _currentIndex = savedIndex;
        _visitedTabs.add(savedIndex);
      });
      await prefs.remove('dashboard_tab_index');
    }
  }

  String _getTitle(int index, bool hasMyJobsAccess) {
    if (hasMyJobsAccess) {
      switch (index) {
        case 0:
          return 'My Jobs';
        case 1:
          return 'My Day';
        case 2:
          return 'Shop';
        case 3:
          return 'Services';
        default:
          return 'Dayli';
      }
    }

    switch (index) {
      case 0:
        return 'My Day';
      case 1:
        return 'Shop';
      case 2:
        return 'Services';
      default:
        return 'Dayli';
    }
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<bool>(
      future: _myJobsAccessFuture,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          );
        }

        final hasMyJobsAccess = snapshot.data ?? false;

        final List<Widget> pages = [
          if (hasMyJobsAccess)
            TabMyWork(
              apiBaseUrl: widget.apiBaseUrl,
              authToken: widget.authToken,
            ),

          const TabMyDay(),

          TabDashboard(
            apiBaseUrl: widget.apiBaseUrl,
            authToken: widget.authToken,
            onSubscribeNow: () {
              setState(() {
                _subsAutoOpenKey++;
              });
            },
            subsAutoOpenKey: _subsAutoOpenKey,
          ),

          TabServices(
            apiBaseUrl: widget.apiBaseUrl,
            authToken: widget.authToken,
          ),
        ];

        final List<BottomNavigationBarItem> navigationItems = [
          if (hasMyJobsAccess)
            BottomNavigationBarItem(
              icon: Image.asset(
                'assets/images/My_jobs.png',
                width: 24,
                height: 24,
                fit: BoxFit.contain,
              ),
              activeIcon: Image.asset(
                'assets/images/My_jobs.png',
                width: 24,
                height: 24,
                fit: BoxFit.contain,
              ),
              label: 'My Jobs',
            ),

          BottomNavigationBarItem(
            icon: Image.asset(
              'assets/images/Dayli.new.png',
              width: 24,
              height: 24,
              fit: BoxFit.contain,
            ),
            activeIcon: Image.asset(
              'assets/images/Dayli.new.png',
              width: 24,
              height: 24,
              fit: BoxFit.contain,
            ),
            label: 'My Day',
          ),

          BottomNavigationBarItem(
            icon: Image.asset(
              'assets/images/Shop.png',
              width: 24,
              height: 24,
              fit: BoxFit.contain,
            ),
            activeIcon: Image.asset(
              'assets/images/Shop.png',
              width: 24,
              height: 24,
              fit: BoxFit.contain,
            ),
            label: 'Shop',
          ),

          BottomNavigationBarItem(
            icon: Image.asset(
              'assets/images/Services.png',
              width: 24,
              height: 24,
              fit: BoxFit.contain,
            ),
            activeIcon: Image.asset(
              'assets/images/Services.png',
              width: 24,
              height: 24,
              fit: BoxFit.contain,
            ),
            label: 'Services',
          ),
        ];

        if (_currentIndex >= pages.length) {
          _currentIndex = 0;
        }

        return PopScope(
          canPop: false,
          child: Scaffold(
            appBar: AppBar(
              toolbarHeight: 46,
              automaticallyImplyLeading: false,
              elevation: 0,
              backgroundColor: Colors.white,
              foregroundColor: Colors.black87,
              title: Text(
                _getTitle(_currentIndex, hasMyJobsAccess),
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              actions: [
                IconButton(
                  onPressed: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(builder: (_) => const CartScreen()),
                    );
                  },
                  icon: const Icon(Icons.shopping_cart_outlined),
                ),
                IconButton(
                  onPressed: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => const NotificationsScreen(),
                      ),
                    );
                  },
                  icon: const Icon(Icons.notifications_none),
                ),
                IconButton(
                  onPressed: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(builder: (_) => const TabProfile()),
                    );
                  },
                  icon: const Icon(Icons.person_outline),
                ),
              ],
            ),
            body: IndexedStack(
              index: _currentIndex,
              children: List<Widget>.generate(
                pages.length,
                (index) => _visitedTabs.contains(index)
                    ? pages[index]
                    : const SizedBox.shrink(),
              ),
            ),
            bottomNavigationBar: BottomNavigationBar(
              type: BottomNavigationBarType.fixed,
              currentIndex: _currentIndex,
              selectedItemColor: Colors.orange,
              unselectedItemColor: Colors.black54,
              onTap: (index) {
                setState(() {
                  _currentIndex = index;
                  _visitedTabs.add(index);
                });
              },
              items: navigationItems,
            ),
          ),
        );
      },
    );
  }

  Future<bool> _hasMyJobsAccess() async {
    try {
      final api = MyWorkApi(
        apiBaseUrl: widget.apiBaseUrl,
        authToken: widget.authToken,
        module: 'my-work',
      );

      final me = await api.fetchMe();

      final roles = (me['roles'] is List)
          ? (me['roles'] as List)
                .map((role) => role.toString().toLowerCase())
                .toList()
          : <String>[];

      final services = (me['user_services'] is List)
          ? (me['user_services'] as List)
          : <dynamic>[];

      final hasPrivilegedRole = roles.any(
        (role) =>
            role == 'vendor' ||
            role.startsWith('vendor-') ||
            role == 'workman' ||
            role == 'workman-delivery-boy' ||
            role.startsWith('workman-delivery-boy-') ||
            role == 'zone-manager' ||
            role == 'admin',
      );

      final hasApprovedService = services.any((service) {
        if (service is! Map) return false;

        final roleName = (service['role_name'] ?? '').toString().toLowerCase();

        final serviceHandle = (service['service_handle'] ?? '')
            .toString()
            .toLowerCase();

        final status = (service['status'] ?? '').toString().toLowerCase();

        if (status != 'approved') return false;

        final approvedVendor =
            roleName == 'vendor' || roleName.startsWith('vendor-');

        final approvedDeliveryBoy =
            roleName == 'workman' &&
            (serviceHandle == 'workman-delivery-boy' ||
                serviceHandle.startsWith('workman-delivery-boy-'));

        return approvedVendor || approvedDeliveryBoy;
      });

      final directRole =
          (me['role'] ?? me['role_slug'] ?? me['primary_role'] ?? '')
              .toString()
              .toLowerCase();

      final hasDirectPrivilegedRole =
          directRole == 'vendor' ||
          directRole.startsWith('vendor-') ||
          directRole == 'workman' ||
          directRole == 'workman-delivery-boy' ||
          directRole.startsWith('workman-delivery-boy-') ||
          directRole == 'zone-manager' ||
          directRole == 'admin';

      return hasPrivilegedRole || hasApprovedService || hasDirectPrivilegedRole;
    } catch (e) {
      debugPrint('My Jobs access check failed: $e');

      // Safe fallback:
      // API fail ayithe customer laga My Jobs hide chestham.
      return false;
    }
  }
}
