import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

class ProviderResponseScreen extends StatefulWidget {
  final Map<String, dynamic> requestItem;
  final String apiBaseUrl;
  final String authToken;

  const ProviderResponseScreen({
    super.key,
    required this.requestItem,
    required this.apiBaseUrl,
    required this.authToken,
  });

  @override
  State<ProviderResponseScreen> createState() => _ProviderResponseScreenState();
}

class _ProviderResponseScreenState extends State<ProviderResponseScreen> {
  final _priceController = TextEditingController();
  final _messageController = TextEditingController();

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

  Future<void> _submitResponse() async {
    if (_priceController.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please enter estimated price')),
      );
      return;
    }

    setState(() => _submitting = true);

    final date =
        '${selectedDate.year}-${selectedDate.month.toString().padLeft(2, '0')}-${selectedDate.day.toString().padLeft(2, '0')}';

    try {
      final requestId = widget.requestItem['id'];

      final res = await http.post(
        Uri.parse(
          '${widget.apiBaseUrl}/mobile/service-requests/$requestId/respond',
        ),
        headers: {
          'Authorization': 'Bearer ${widget.authToken}',
          'Accept': 'application/json',
          'Content-Type': 'application/json',
        },
        body: jsonEncode({
          'quoted_price': _priceController.text.trim(),
          'proposed_date': date,
          'proposed_time': selectedSlot,
          'message': _messageController.text.trim(),
          'response_json': {
            'source': 'provider_app',
            'estimated_price': _priceController.text.trim(),
            'provider_message': _messageController.text.trim(),
          },
        }),
      );

      final body = jsonDecode(res.body);

      if (res.statusCode == 200 && body['status'] == true) {
        if (!mounted) return;

        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Response submitted successfully')),
        );

        Navigator.pop(context, true);
      } else {
        if (!mounted) return;

        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              body['message']?.toString() ?? 'Failed to submit response',
            ),
          ),
        );
      }
    } catch (e) {
      debugPrint('submit response error: $e');
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Something went wrong')));
    } finally {
      if (mounted) {
        setState(() => _submitting = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final title =
        widget.requestItem['ai_summary']?.toString() ??
        widget.requestItem['title']?.toString() ??
        'Service Request';

    final serviceTitle = widget.requestItem['service_title']?.toString() ?? '';
    final address = widget.requestItem['address']?.toString() ?? '';
    final preferredDate =
        widget.requestItem['preferred_date']?.toString() ?? '';
    final preferredTime =
        widget.requestItem['preferred_time_from']?.toString() ?? '';

    return Scaffold(
      backgroundColor: const Color(0xFFFFF8F3),
      appBar: AppBar(
        title: const Text('Submit Response'),
        backgroundColor: Colors.white,
        foregroundColor: Colors.black87,
        elevation: 0,
      ),
      body: ListView(
        padding: const EdgeInsets.all(18),
        children: [
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: const Color(0xFFFFEFE4),
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: const Color(0xFFEAD9CC)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 8),
                Text(serviceTitle),
                const SizedBox(height: 4),
                Text(address),
                const SizedBox(height: 4),
                Text('$preferredDate $preferredTime'),
              ],
            ),
          ),
          const SizedBox(height: 22),

          TextField(
            controller: _priceController,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(
              labelText: 'Estimated Cost',
              prefixText: '₹ ',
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
            title: const Text('Available Date'),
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
              labelText: 'Available Time Slot',
              filled: true,
              fillColor: Colors.white,
            ),
            items: slots
                .map((e) => DropdownMenuItem(value: e, child: Text(e)))
                .toList(),
            onChanged: (v) {
              if (v != null) {
                setState(() => selectedSlot = v);
              }
            },
          ),
          const SizedBox(height: 16),

          TextField(
            controller: _messageController,
            maxLines: 5,
            decoration: const InputDecoration(
              labelText: 'Message to Customer',
              hintText:
                  'Example: I can visit tomorrow morning. Most likely battery water issue.',
              filled: true,
              fillColor: Colors.white,
            ),
          ),
          const SizedBox(height: 30),

          ElevatedButton(
            onPressed: _submitting ? null : _submitResponse,
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.orange,
              foregroundColor: Colors.white,
              padding: const EdgeInsets.all(15),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
            child: Text(
              _submitting ? 'Submitting...' : 'Submit Response',
              style: const TextStyle(fontSize: 16),
            ),
          ),
        ],
      ),
    );
  }
}
