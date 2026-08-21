import 'package:flutter/material.dart';
import 'package:dayli/services/home_food_api.dart';
import '/screens/home_food/food_order_summary_screen.dart';

class TodayFoodMenuScreen extends StatefulWidget {
  final String apiBaseUrl;
  final String authToken;

  const TodayFoodMenuScreen({
    super.key,
    required this.apiBaseUrl,
    required this.authToken,
  });

  @override
  State<TodayFoodMenuScreen> createState() => _TodayFoodMenuScreenState();
}

class _TodayFoodMenuScreenState extends State<TodayFoodMenuScreen> {
  bool _loading = true;
  List<dynamic> _menus = [];

  @override
  void initState() {
    super.initState();
    _loadMenus();
  }

  Future<void> _loadMenus() async {
    try {
      final api = HomeFoodApi(
        apiBaseUrl: widget.apiBaseUrl,
        authToken: widget.authToken,
      );

      final menus = await api.getTodayMenus();

      setState(() {
        _menus = menus;
        _loading = false;
      });
    } catch (e) {
      setState(() => _loading = false);

      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(e.toString())));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFFFF8F3),
      appBar: AppBar(
        title: const Text('Today’s Menu'),
        backgroundColor: const Color(0xFFFFDDBA),
        foregroundColor: const Color(0xFF2D2420),
        elevation: 0,
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _menus.isEmpty
          ? const Center(child: Text('No menus available today'))
          : RefreshIndicator(
              onRefresh: _loadMenus,
              child: ListView.builder(
                padding: const EdgeInsets.all(16),
                itemCount: _menus.length,
                itemBuilder: (context, index) {
                  final item = _menus[index];

                  return Container(
                    margin: const EdgeInsets.only(bottom: 14),
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFFEFE4),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: const Color(0xFFEAD9CC)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    item['chef']?['name'] ?? '',
                                    style: const TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w700,
                                      color: Color(0xFF6B5B52),
                                    ),
                                  ),

                                  const SizedBox(height: 4),

                                  Text(
                                    (item['meal_type'] ?? '').toUpperCase(),
                                    style: const TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w700,
                                      color: Color(0xFF9A5A00),
                                    ),
                                  ),
                                ],
                              ),
                            ),

                            Text(
                              (item['is_veg'] ?? true) ? 'Veg' : 'Non-Veg',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: (item['is_veg'] ?? true)
                                    ? Colors.green
                                    : Colors.red,
                              ),
                            ),
                          ],
                        ),

                        const SizedBox(height: 8),

                        Text(
                          item['item_name'] ?? '',
                          style: const TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w800,
                            color: Color(0xFF2D2420),
                          ),
                        ),

                        const SizedBox(height: 6),

                        Text(
                          item['description'] ?? '',
                          style: const TextStyle(
                            fontSize: 13,
                            color: Color(0xFF6B5B52),
                          ),
                        ),

                        const SizedBox(height: 6),

                        Text(
                          'Available: ${item['available_qty'] ?? 0}',
                          style: const TextStyle(
                            fontSize: 13,
                            color: Color(0xFF6B5B52),
                          ),
                        ),

                        const SizedBox(height: 12),

                        Row(
                          children: [
                            Text(
                              '₹${item['price']}',
                              style: const TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.w800,
                                color: Color(0xFF2D2420),
                              ),
                            ),

                            const Spacer(),

                            ElevatedButton(
                              onPressed: () {
                                Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                    builder: (_) => FoodOrderSummaryScreen(
                                      apiBaseUrl: widget.apiBaseUrl,
                                      authToken: widget.authToken,
                                      menuItem: item,
                                    ),
                                  ),
                                );
                              },
                              style: ElevatedButton.styleFrom(
                                backgroundColor: const Color(0xFFFFA726),
                                foregroundColor: Colors.white,
                              ),
                              child: const Text('Order'),
                            ),
                          ],
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
    );
  }
}
