import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '/config/api_config.dart';

class SubDeliveriesScreen extends StatefulWidget {
  const SubDeliveriesScreen({super.key});

  @override
  State<SubDeliveriesScreen> createState() => _SubDeliveriesScreenState();
}

class _SubDeliveriesScreenState extends State<SubDeliveriesScreen> {
  bool _isLoading = true;
  String? _error;
  List<Map<String, dynamic>> _rows = [];

  @override
  void initState() {
    super.initState();
    _loadDeliveries();
  }

  Future<void> _loadDeliveries() async {
    if (mounted) {
      setState(() {
        _isLoading = true;
        _error = null;
      });
    }

    try {
      final prefs = await SharedPreferences.getInstance();
      final token = prefs.getString('auth_token');

      if (token == null || token.trim().isEmpty) {
        if (!mounted) return;

        setState(() {
          _isLoading = false;
          _error = 'Login required';
        });
        return;
      }

      final response = await http.get(
        Uri.parse('$kApiBase/my-deliveries'),
        headers: {
          'Accept': 'application/json',
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $token',
        },
      );

      if (response.statusCode != 200) {
        throw Exception('Failed to load deliveries (${response.statusCode})');
      }

      final decoded = jsonDecode(response.body);

      final rawList = decoded is Map<String, dynamic>
          ? (decoded['data'] as List? ?? const [])
          : decoded is List
          ? decoded
          : const [];

      final rows = rawList
          .whereType<Map>()
          .map((row) => Map<String, dynamic>.from(row))
          .toList();

      if (!mounted) return;

      setState(() {
        _rows = rows;
        _isLoading = false;
      });
    } catch (e) {
      if (!mounted) return;

      setState(() {
        _isLoading = false;
        _error = e.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  String _formatDate(dynamic value) {
    if (value == null || value.toString().trim().isEmpty) {
      return '-';
    }

    try {
      final date = DateTime.parse(value.toString());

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

      return '${date.day} ${months[date.month - 1]} ${date.year}';
    } catch (_) {
      return value.toString();
    }
  }

  String? _formatDeliveredTime(dynamic value) {
    if (value == null || value.toString().trim().isEmpty) {
      return null;
    }

    try {
      final date = DateTime.parse(value.toString());
      final hour24 = date.hour;
      final hour12 = hour24 == 0
          ? 12
          : hour24 > 12
          ? hour24 - 12
          : hour24;

      final minute = date.minute.toString().padLeft(2, '0');
      final suffix = hour24 >= 12 ? 'PM' : 'AM';

      return '$hour12:$minute $suffix';
    } catch (_) {
      return null;
    }
  }

  String _quantityText(dynamic value) {
    final qty = value is num
        ? value.toDouble()
        : double.tryParse(value?.toString() ?? '') ?? 0;

    if (qty == qty.roundToDouble()) {
      return qty.toInt().toString();
    }

    return qty
        .toStringAsFixed(2)
        .replaceFirst(RegExp(r'0+$'), '')
        .replaceFirst(RegExp(r'\.$'), '');
  }

  _DeliveryStatusStyle _statusStyle(String rawStatus) {
    final status = rawStatus.trim().toLowerCase();

    switch (status) {
      case 'delivered':
        return const _DeliveryStatusStyle(
          label: 'Delivered',
          icon: Icons.check_circle_outline,
          background: Color(0xFFE8F5E9),
          foreground: Color(0xFF2E7D32),
        );

      case 'pending':
        return const _DeliveryStatusStyle(
          label: 'Pending',
          icon: Icons.schedule_outlined,
          background: Color(0xFFFFF3E0),
          foreground: Color(0xFFE65100),
        );

      case 'missed':
      case 'failed':
      case 'not_delivered':
        return const _DeliveryStatusStyle(
          label: 'Not Delivered',
          icon: Icons.error_outline,
          background: Color(0xFFFFEBEE),
          foreground: Color(0xFFC62828),
        );

      default:
        return _DeliveryStatusStyle(
          label: rawStatus.trim().isEmpty ? 'Pending' : rawStatus,
          icon: Icons.local_shipping_outlined,
          background: Colors.grey.shade100,
          foreground: Colors.grey.shade700,
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Deliveries')),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
          ? _buildError()
          : _rows.isEmpty
          ? RefreshIndicator(
              onRefresh: _loadDeliveries,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                children: const [
                  SizedBox(height: 180),
                  Center(
                    child: Text(
                      'No deliveries found',
                      style: TextStyle(
                        fontSize: 15,
                        color: Colors.black54,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            )
          : RefreshIndicator(
              onRefresh: _loadDeliveries,
              child: ListView.builder(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.all(16),
                itemCount: _rows.length,
                itemBuilder: (context, index) {
                  final row = _rows[index];

                  final status = _statusStyle(
                    (row['delivery_status'] ?? 'pending').toString(),
                  );

                  final deliveredTime = _formatDeliveredTime(
                    row['delivered_at'],
                  );

                  final rawItems = row['items'];
                  final items = rawItems is List
                      ? rawItems
                            .whereType<Map>()
                            .map((e) => Map<String, dynamic>.from(e))
                            .toList()
                      : <Map<String, dynamic>>[];

                  return _DeliveryCard(
                    date: _formatDate(row['delivery_date']),
                    deliveredTime: deliveredTime,
                    status: status,
                    items: items,
                    quantityText: _quantityText,
                  );
                },
              ),
            ),
    );
  }

  Widget _buildError() {
    return RefreshIndicator(
      onRefresh: _loadDeliveries,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(24),
        children: [
          const SizedBox(height: 130),
          Icon(Icons.cloud_off_outlined, size: 46, color: Colors.grey.shade500),
          const SizedBox(height: 14),
          Text(
            _error ?? 'Unable to load deliveries',
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 15,
              color: Colors.black54,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 18),
          Center(
            child: OutlinedButton.icon(
              onPressed: _loadDeliveries,
              icon: const Icon(Icons.refresh),
              label: const Text('Retry'),
            ),
          ),
        ],
      ),
    );
  }
}

class _DeliveryCard extends StatelessWidget {
  final String date;
  final String? deliveredTime;
  final _DeliveryStatusStyle status;
  final List<Map<String, dynamic>> items;
  final String Function(dynamic value) quantityText;

  const _DeliveryCard({
    required this.date,
    required this.deliveredTime,
    required this.status,
    required this.items,
    required this.quantityText,
  });

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.only(bottom: 14),
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: Colors.black12),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    color: status.background,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(status.icon, color: status.foreground, size: 22),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        date,
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      if (deliveredTime != null &&
                          status.label == 'Delivered') ...[
                        const SizedBox(height: 3),
                        Text(
                          'Delivered at $deliveredTime',
                          style: TextStyle(
                            fontSize: 12,
                            color: Colors.grey.shade600,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: status.background,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                      color: status.foreground.withValues(alpha: 0.22),
                    ),
                  ),
                  child: Text(
                    status.label,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      color: status.foreground,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            const Divider(height: 1),
            const SizedBox(height: 12),
            if (items.isEmpty)
              const Text(
                'No delivery items found',
                style: TextStyle(color: Colors.black54),
              )
            else
              ...items.map((item) {
                final title = (item['title'] ?? 'Item').toString().trim();
                final variant = (item['variant'] ?? '').toString().trim();
                final skipped =
                    item['skipped'] == true ||
                    (double.tryParse(item['quantity']?.toString() ?? '0') ??
                            0) <=
                        0;

                return Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Icon(
                        Icons.inventory_2_outlined,
                        size: 18,
                        color: Colors.black54,
                      ),
                      const SizedBox(width: 9),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              title,
                              style: const TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            if (variant.isNotEmpty) ...[
                              const SizedBox(height: 2),
                              Text(
                                variant,
                                style: TextStyle(
                                  fontSize: 12,
                                  color: Colors.grey.shade600,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(width: 10),
                      skipped
                          ? Text(
                              'Skipped',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: Colors.red.shade700,
                              ),
                            )
                          : Text(
                              'Qty ${quantityText(item['quantity'])}',
                              style: const TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                    ],
                  ),
                );
              }),
          ],
        ),
      ),
    );
  }
}

class _DeliveryStatusStyle {
  final String label;
  final IconData icon;
  final Color background;
  final Color foreground;

  const _DeliveryStatusStyle({
    required this.label,
    required this.icon,
    required this.background,
    required this.foreground,
  });
}
