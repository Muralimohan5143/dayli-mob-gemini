import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:dayli/screens/services/customer_service_feed_screen.dart';

class ServiceProviderListScreen extends StatefulWidget {
  final String category;
  final int serviceId;
  final String apiBaseUrl;
  final String authToken;

  const ServiceProviderListScreen({
    super.key,
    required this.category,
    required this.serviceId,
    required this.apiBaseUrl,
    required this.authToken,
  });

  @override
  State<ServiceProviderListScreen> createState() =>
      _ServiceProviderListScreenState();
}

class _ServiceProviderListScreenState extends State<ServiceProviderListScreen> {
  final _problemController = TextEditingController();
  final _detailsController = TextEditingController();
  final _addressController = TextEditingController();

  DateTime selectedDate = DateTime.now();
  String selectedSlot = '09:00 AM - 11:00 AM';
  bool _submitting = false;

  final slots = const [
    '09:00 AM - 11:00 AM',
    '11:00 AM - 01:00 PM',
    '02:00 PM - 04:00 PM',
    '04:00 PM - 06:00 PM',
  ];

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: selectedDate,
      firstDate: DateTime.now(),
      lastDate: DateTime.now().add(const Duration(days: 30)),
    );

    if (picked != null) {
      setState(() => selectedDate = picked);
    }
  }

  Future<void> _submitRequirement() async {
    if (_problemController.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please describe your problem')),
      );
      return;
    }

    setState(() => _submitting = true);

    final date =
        '${selectedDate.year}-${selectedDate.month.toString().padLeft(2, '0')}-${selectedDate.day.toString().padLeft(2, '0')}';

    try {
      final res = await http.post(
        Uri.parse('${widget.apiBaseUrl}/mobile/service-requests/create'),
        headers: {
          'Authorization': 'Bearer ${widget.authToken}',
          'Accept': 'application/json',
          'Content-Type': 'application/json',
        },
        body: jsonEncode({
          'service_id': widget.serviceId,
          'title': '${widget.category} requirement',
          'ai_summary': _problemController.text.trim(),
          'request_json': {
            'problem': _problemController.text.trim(),
            'details': _detailsController.text.trim(),
            'source': 'customer_app',
          },
          'preferred_date': date,
          'preferred_time': selectedSlot,
          'address': _addressController.text.trim(),
        }),
      );

      final body = jsonDecode(res.body);

      if (res.statusCode == 200 && body['status'] == true) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Requirement posted successfully')),
        );

        Navigator.pushReplacement(
          context,
          MaterialPageRoute(
            builder: (_) => CustomerServiceFeedScreen(
              requestId: body['data']['id'],
              apiBaseUrl: widget.apiBaseUrl,
              authToken: widget.authToken,
            ),
          ),
        );
      } else {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(body['message']?.toString() ?? 'Submit failed'),
          ),
        );
      }
    } catch (e) {
      debugPrint('submit requirement error: $e');
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFFFF8F3),
      appBar: AppBar(
        title: Text('${widget.category} Requirement'),
        backgroundColor: Colors.white,
        foregroundColor: Colors.black87,
        elevation: 0,
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text(
            'Tell Mitra what you need',
            style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 8),
          const Text(
            'We will find suitable service providers and bring their responses to you.',
            style: TextStyle(color: Colors.grey),
          ),
          const SizedBox(height: 20),

          TextField(
            controller: _problemController,
            maxLines: 3,
            decoration: const InputDecoration(
              labelText: 'What is the problem?',
              hintText: 'Example: Inverter not giving backup',
              filled: true,
              fillColor: Colors.white,
            ),
          ),
          const SizedBox(height: 16),

          TextField(
            controller: _detailsController,
            maxLines: 4,
            decoration: const InputDecoration(
              labelText: 'More details',
              hintText: 'Brand, symptoms, urgency, photos later...',
              filled: true,
              fillColor: Colors.white,
            ),
          ),
          const SizedBox(height: 16),

          ListTile(
            tileColor: Colors.white,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
            title: const Text('Preferred Date'),
            subtitle: Text(
              '${selectedDate.day}-${selectedDate.month}-${selectedDate.year}',
            ),
            trailing: const Icon(Icons.calendar_month),
            onTap: _pickDate,
          ),
          const SizedBox(height: 16),

          DropdownButtonFormField<String>(
            value: selectedSlot,
            decoration: const InputDecoration(
              labelText: 'Preferred Time Slot',
              filled: true,
              fillColor: Colors.white,
            ),
            items: slots
                .map((e) => DropdownMenuItem(value: e, child: Text(e)))
                .toList(),
            onChanged: (v) => setState(() => selectedSlot = v!),
          ),
          const SizedBox(height: 16),

          TextField(
            controller: _addressController,
            maxLines: 3,
            decoration: const InputDecoration(
              labelText: 'Service Address',
              filled: true,
              fillColor: Colors.white,
            ),
          ),
          const SizedBox(height: 30),

          ElevatedButton(
            onPressed: _submitting ? null : _submitRequirement,
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.orange,
              foregroundColor: Colors.white,
              padding: const EdgeInsets.all(14),
            ),
            child: Text(_submitting ? 'Posting...' : 'Post Requirement'),
          ),
        ],
      ),
    );
  }
}
