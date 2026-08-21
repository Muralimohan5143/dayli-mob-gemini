import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../config/api_config.dart';

class NotificationsScreen extends StatefulWidget {
  const NotificationsScreen({super.key});

  @override
  State<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends State<NotificationsScreen> {
  bool _isLoading = true;
  List<dynamic> _items = [];

  @override
  void initState() {
    super.initState();
    _loadNotifications();
  }

  Future<void> _loadNotifications() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final token = prefs.getString('auth_token') ?? '';

      final res = await http.get(
        Uri.parse('$kApiBase/notifications'),
        headers: {
          'Accept': 'application/json',
          'Authorization': 'Bearer $token',
        },
      );

      final body = jsonDecode(res.body);

      if (res.statusCode == 200) {
        setState(() {
          _items = body['data'] ?? [];
          _isLoading = false;
        });
      } else {
        setState(() => _isLoading = false);
      }
    } catch (e) {
      setState(() => _isLoading = false);
    }
  }

  String _formatTime(String? value) {
    if (value == null || value.isEmpty) return '';

    try {
      final dt = DateTime.parse(value);

      // 🔥 force IST conversion
      final ist = dt.add(const Duration(hours: 5, minutes: 30));

      final h = ist.hour > 12 ? ist.hour - 12 : (ist.hour == 0 ? 12 : ist.hour);
      final m = ist.minute.toString().padLeft(2, '0');
      final ampm = ist.hour >= 12 ? 'PM' : 'AM';

      return '$h:$m $ampm'; // ✅ only time
    } catch (_) {
      return value;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Notifications')),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : _items.isEmpty
          ? const Center(child: Text('No notifications yet'))
          : RefreshIndicator(
              onRefresh: _loadNotifications,
              child: ListView.separated(
                itemCount: _items.length,
                separatorBuilder: (_, __) => const Divider(height: 1),
                itemBuilder: (context, index) {
                  final item = _items[index] as Map<String, dynamic>;

                  Map<String, dynamic> payload = {};
                  final rawData = item['data'];

                  if (rawData is String && rawData.isNotEmpty) {
                    try {
                      payload = jsonDecode(rawData) as Map<String, dynamic>;
                    } catch (_) {}
                  } else if (rawData is Map) {
                    payload = Map<String, dynamic>.from(rawData);
                  }

                  // handles both old nested format and new clean format
                  final data = payload['data'] is Map<String, dynamic>
                      ? Map<String, dynamic>.from(payload['data'])
                      : payload;

                  final items = (data['items'] as List?) ?? [];

                  return ListTile(
                    leading: const CircleAvatar(
                      child: Icon(Icons.notifications_none),
                    ),
                    title: Text(item['title'] ?? ''),
                    subtitle: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const SizedBox(height: 4),
                        Text(item['body'] ?? ''),

                        if (items.isNotEmpty) ...[
                          const SizedBox(height: 8),
                          ...items.map<Widget>((e) {
                            final m = Map<String, dynamic>.from(e as Map);
                            final name = m['name'] ?? 'Item';
                            final qty = m['qty'] ?? '';
                            final unit = m['unit'] ?? '';
                            final qtyText = unit.toString().trim().isEmpty
                                ? '$qty'
                                : '$qty $unit';

                            return Padding(
                              padding: const EdgeInsets.only(bottom: 2),
                              child: Text(
                                '• $name ($qtyText)',
                                style: const TextStyle(fontSize: 13),
                              ),
                            );
                          }).toList(),
                        ],

                        const SizedBox(height: 6),
                        Text(
                          _formatTime(item['created_at']),
                          style: const TextStyle(fontSize: 12),
                        ),
                      ],
                    ),
                    isThreeLine: false,
                    onTap: () {
                      // next step: open order details using item['data']
                    },
                  );
                },
              ),
            ),
    );
  }
}
