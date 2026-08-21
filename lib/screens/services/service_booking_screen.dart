import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

class ServiceBookingScreen extends StatefulWidget {
  final String providerName;
  final int providerServiceId;
  final String apiBaseUrl;
  final String authToken;

  const ServiceBookingScreen({
    super.key,
    required this.providerName,
    required this.providerServiceId,
    required this.apiBaseUrl,
    required this.authToken,
  });

  @override
  State<ServiceBookingScreen> createState() => _ServiceBookingScreenState();
}

class _ServiceBookingScreenState extends State<ServiceBookingScreen> {
  final _addressController = TextEditingController();
  final _notesController = TextEditingController();

  DateTime selectedDate = DateTime.now();
  String selectedSlot = '09:00 AM - 11:00 AM';
  bool _submitting = false;

  final slots = [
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

  Future<void> _confirmBooking() async {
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
          'provider_service_id': widget.providerServiceId,
          'service_date': date,
          'preferred_time': selectedSlot,
          'address': _addressController.text,
          'problem_description': _notesController.text,
        }),
      );

      final body = jsonDecode(res.body);

      if (res.statusCode == 200 && body['status'] == true) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Booking request submitted')),
        );
        Navigator.pop(context);
      } else {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(body['message']?.toString() ?? 'Booking failed'),
          ),
        );
      }
    } catch (e) {
      debugPrint('booking error: $e');
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFFFF8F3),
      appBar: AppBar(title: const Text('Book Service')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            widget.providerName,
            style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 20),
          ListTile(
            tileColor: Colors.white,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
            title: const Text('Service Date'),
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
            onChanged: (v) {
              setState(() => selectedSlot = v!);
            },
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
          const SizedBox(height: 16),
          TextField(
            controller: _notesController,
            maxLines: 3,
            decoration: const InputDecoration(
              labelText: 'Special Instructions',
              hintText: 'Example: Please come after 4 PM',
              filled: true,
              fillColor: Colors.white,
            ),
          ),
          const SizedBox(height: 30),
          ElevatedButton(
            onPressed: _submitting ? null : _confirmBooking,
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Text(
                _submitting ? 'Submitting...' : 'Confirm Booking',
                style: const TextStyle(fontSize: 16),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
