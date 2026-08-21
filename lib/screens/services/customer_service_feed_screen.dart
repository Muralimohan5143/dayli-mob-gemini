import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

class CustomerServiceFeedScreen extends StatefulWidget {
  final int requestId;
  final String apiBaseUrl;
  final String authToken;

  const CustomerServiceFeedScreen({
    super.key,
    required this.requestId,
    required this.apiBaseUrl,
    required this.authToken,
  });

  @override
  State<CustomerServiceFeedScreen> createState() =>
      _CustomerServiceFeedScreenState();
}

class _CustomerServiceFeedScreenState extends State<CustomerServiceFeedScreen> {
  bool _loading = true;
  bool _selecting = false;

  Map<String, dynamic>? _request;
  List<Map<String, dynamic>> _responses = [];

  int? _primaryResponseId;
  int? _secondaryResponseId;

  @override
  void initState() {
    super.initState();
    _loadFeed();
  }

  Future<void> _loadFeed() async {
    setState(() => _loading = true);

    try {
      final res = await http.get(
        Uri.parse(
          '${widget.apiBaseUrl}/mobile/service-requests/${widget.requestId}/feed',
        ),
        headers: {
          'Authorization': 'Bearer ${widget.authToken}',
          'Accept': 'application/json',
        },
      );

      final body = jsonDecode(res.body);

      if (res.statusCode == 200 && body['status'] == true) {
        setState(() {
          _request = Map<String, dynamic>.from(body['data']['request']);
          _responses = List<Map<String, dynamic>>.from(
            body['data']['responses'],
          );
        });
      }
    } catch (e) {
      debugPrint('Feed load error: $e');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _selectProviders() async {
    if (_primaryResponseId == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please select primary provider')),
      );
      return;
    }

    setState(() => _selecting = true);

    try {
      final res = await http.post(
        Uri.parse(
          '${widget.apiBaseUrl}/mobile/service-requests/${widget.requestId}/select-providers',
        ),
        headers: {
          'Authorization': 'Bearer ${widget.authToken}',
          'Accept': 'application/json',
          'Content-Type': 'application/json',
        },
        body: jsonEncode({
          'primary_response_id': _primaryResponseId,
          'secondary_response_id': _secondaryResponseId,
        }),
      );

      final body = jsonDecode(res.body);

      if (res.statusCode == 200 && body['status'] == true) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Provider selected successfully')),
        );
        Navigator.pop(context, true);
      } else {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(body['message']?.toString() ?? 'Failed')),
        );
      }
    } catch (e) {
      debugPrint('Select provider error: $e');
    } finally {
      if (mounted) setState(() => _selecting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }

    final title =
        _request?['ai_summary']?.toString() ??
        _request?['title']?.toString() ??
        'Service Request';

    return Scaffold(
      backgroundColor: const Color(0xFFFFF8F3),
      appBar: AppBar(
        title: const Text('Provider Responses'),
        backgroundColor: Colors.white,
        foregroundColor: Colors.black87,
        elevation: 0,
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            title,
            style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 8),
          Text(_request?['address']?.toString() ?? ''),
          const SizedBox(height: 20),

          if (_responses.isEmpty) const Center(child: Text('No responses yet')),

          ..._responses.map((item) {
            final id = item['id'];

            return Card(
              margin: const EdgeInsets.only(bottom: 14),
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item['provider_name']?.toString() ?? 'Provider',
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text('Quote: ₹${item['quoted_price'] ?? '-'}'),
                    Text(
                      'Time: ${item['proposed_date'] ?? ''} '
                      '${item['proposed_time_from'] ?? ''} - '
                      '${item['proposed_time_to'] ?? ''}',
                    ),
                    const SizedBox(height: 8),
                    Text(item['message']?.toString() ?? ''),
                    const SizedBox(height: 12),

                    RadioListTile<int>(
                      value: id,
                      groupValue: _primaryResponseId,
                      title: const Text('Select as Primary'),
                      onChanged: (v) {
                        setState(() {
                          _primaryResponseId = v;
                          if (_secondaryResponseId == v) {
                            _secondaryResponseId = null;
                          }
                        });
                      },
                    ),

                    RadioListTile<int>(
                      value: id,
                      groupValue: _secondaryResponseId,
                      title: const Text('Select as Secondary'),
                      onChanged: (v) {
                        setState(() {
                          if (_primaryResponseId != v) {
                            _secondaryResponseId = v;
                          }
                        });
                      },
                    ),
                  ],
                ),
              ),
            );
          }),

          const SizedBox(height: 20),

          if (_responses.isNotEmpty)
            ElevatedButton(
              onPressed: _selecting ? null : _selectProviders,
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.orange,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.all(15),
              ),
              child: Text(_selecting ? 'Selecting...' : 'Confirm Provider'),
            ),
        ],
      ),
    );
  }
}
