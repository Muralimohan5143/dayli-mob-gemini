import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:dayli/screens/services/customer_service_feed_screen.dart';

class MyServiceRequestsScreen extends StatefulWidget {
  final String apiBaseUrl;
  final String authToken;

  const MyServiceRequestsScreen({
    super.key,
    required this.apiBaseUrl,
    required this.authToken,
  });

  @override
  State<MyServiceRequestsScreen> createState() =>
      _MyServiceRequestsScreenState();
}

class _MyServiceRequestsScreenState extends State<MyServiceRequestsScreen> {
  bool _loading = true;
  List<Map<String, dynamic>> _requests = [];

  @override
  void initState() {
    super.initState();
    _loadRequests();
  }

  Future<void> _loadRequests() async {
    setState(() => _loading = true);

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
      if (mounted) setState(() => _loading = false);
    }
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
    if (status == 'customer_review') {
      return '$responseCount responses';
    }
    if (status == 'posted') {
      return 'Waiting';
    }
    if (status == 'assigned') {
      return 'Assigned';
    }
    if (status == 'completed') {
      return 'Completed';
    }
    if (status == 'cancelled') {
      return 'Cancelled';
    }
    return status;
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

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFFFF8F3),
      appBar: AppBar(
        title: const Text('My Requests'),
        backgroundColor: Colors.white,
        foregroundColor: Colors.black87,
        elevation: 0,
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _requests.isEmpty
          ? const Center(child: Text('No service requests yet'))
          : RefreshIndicator(
              onRefresh: _loadRequests,
              child: ListView.builder(
                padding: const EdgeInsets.all(16),
                itemCount: _requests.length,
                itemBuilder: (context, index) {
                  final item = _requests[index];

                  final status = item['status']?.toString() ?? '';
                  final responseCount =
                      int.tryParse(item['response_count'].toString()) ?? 0;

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
                            const Icon(
                              Icons.assignment_outlined,
                              color: Colors.orange,
                            ),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    item['title']?.toString() ??
                                        'Service Request',
                                    style: const TextStyle(
                                      fontSize: 18,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                  const SizedBox(height: 6),
                                  Text(
                                    item['service_title']?.toString() ?? '',
                                    style: const TextStyle(
                                      color: Colors.black87,
                                    ),
                                  ),
                                  if ((item['address']?.toString() ?? '')
                                      .isNotEmpty)
                                    Padding(
                                      padding: const EdgeInsets.only(top: 4),
                                      child: Text(
                                        item['address'].toString(),
                                        style: const TextStyle(
                                          color: Colors.grey,
                                        ),
                                      ),
                                    ),
                                  const SizedBox(height: 8),
                                  Text(
                                    item['preferred_date']?.toString() ?? '',
                                    style: const TextStyle(color: Colors.grey),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 10),
                            Chip(
                              label: Text(_statusLabel(status, responseCount)),
                              backgroundColor: _statusColor(
                                status,
                              ).withOpacity(0.12),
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
                },
              ),
            ),
    );
  }
}
