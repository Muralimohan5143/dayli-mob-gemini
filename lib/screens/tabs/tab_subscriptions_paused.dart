import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:http/http.dart' as http;

import '/config/api_config.dart'; // kApiBase
import '/models/subscription_group.dart'; // your existing model
import 'package:dayli/screens/tabs/tab_subscriptions_paused.dart';

class PausedCancelSubscriptionsTab extends StatefulWidget {
  const PausedCancelSubscriptionsTab({super.key});

  @override
  State<PausedCancelSubscriptionsTab> createState() =>
      _PausedCancelSubscriptionsTabState();
}

class _PausedCancelSubscriptionsTabState
    extends State<PausedCancelSubscriptionsTab> {
  bool _isLoading = false;
  String? _error;
  final List<SubscriptionGroup> _groups = [];

  @override
  void initState() {
    super.initState();
    _loadPausedCancelGroups();
  }

  Future<void> _loadPausedCancelGroups() async {
    if (_isLoading) return;

    setState(() {
      _isLoading = true;
      _error = null;
      _groups.clear();
    });

    try {
      final prefs = await SharedPreferences.getInstance();
      final token = prefs.getString('auth_token');

      // 👇 hit the same API but for paused/cancel tab
      final uri = Uri.parse('$kApiBase/my-subscriptions?tab=paused_cancel');

      final resp = await http.get(
        uri,
        headers: {
          'Accept': 'application/json',
          'Content-Type': 'application/json',
          if (token != null) 'Authorization': 'Bearer $token',
        },
      );

      if (!mounted) return;

      if (resp.statusCode == 200) {
        final body = jsonDecode(resp.body) as Map<String, dynamic>;
        final List data = body['data'] as List? ?? [];

        final parsed = data
            .map((e) => SubscriptionGroup.fromJson(e as Map<String, dynamic>))
            .toList();

        setState(() {
          _groups.addAll(parsed);
          _isLoading = false;
        });
      } else {
        setState(() {
          _error = 'Server error: ${resp.statusCode}';
          _isLoading = false;
        });
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = 'Failed to load: $e';
        _isLoading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return const Center(child: CircularProgressIndicator());
    }

    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(_error!, textAlign: TextAlign.center),
              const SizedBox(height: 12),
              ElevatedButton(
                onPressed: _loadPausedCancelGroups,
                child: const Text('Retry'),
              ),
            ],
          ),
        ),
      );
    }

    if (_groups.isEmpty) {
      return const Center(child: Text('No paused or cancelled subscriptions'));
    }

    // Simple grouped UI – adjust to match your active tab style
    return ListView.separated(
      padding: const EdgeInsets.all(12),
      itemCount: _groups.length,
      separatorBuilder: (_, __) => const SizedBox(height: 8),
      itemBuilder: (context, index) {
        final group = _groups[index];

        return Card(
          elevation: 1,
          child: ExpansionTile(
            title: Text(
              group.typeName,
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            subtitle: Text(
              'Items: ${group.productCount} · Total Qty: ${group.totalQty}',
            ),
            children: [
              const Divider(height: 1),
              ...group.items.map((item) {
                return ListTile(
                  leading: item.image != null
                      ? Image.network(
                          item.image!,
                          width: 40,
                          height: 40,
                          fit: BoxFit.cover,
                        )
                      : const Icon(Icons.shopping_bag_outlined),
                  title: Text(item.productName),
                  subtitle: Text(
                    'Qty: ${item.qty} ${item.unit} · '
                    'Freq: ${item.frequency ?? '-'}\n'
                    'Status: ${item.status ?? '-'}',
                  ),
                  dense: true,
                );
              }).toList(),
              const SizedBox(height: 8),
            ],
          ),
        );
      },
    );
  }
}
