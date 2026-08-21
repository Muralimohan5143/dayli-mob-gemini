import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

class ServiceApprovalsScreen extends StatefulWidget {
  final String apiBaseUrl;
  final String authToken;

  const ServiceApprovalsScreen({
    super.key,
    required this.apiBaseUrl,
    required this.authToken,
  });

  @override
  State<ServiceApprovalsScreen> createState() => _ServiceApprovalsScreenState();
}

class _ServiceApprovalsScreenState extends State<ServiceApprovalsScreen> {
  List<dynamic> _pending = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _loadPending();
  }

  Future<void> _loadPending() async {
    final url = Uri.parse(
      "${widget.apiBaseUrl}/admin/user-services/pending-approvals",
    );

    final res = await http.get(
      url,
      headers: {
        "Authorization": "Bearer ${widget.authToken}",
        "Accept": "application/json",
      },
    );

    print("PENDING APPROVALS STATUS => ${res.statusCode}");
    print("PENDING APPROVALS BODY => ${res.body}");

    final json = jsonDecode(res.body);

    if (res.statusCode != 200) {
      setState(() {
        _pending = [];
        _loading = false;
      });

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            json["message"]?.toString() ?? "Failed to load approvals",
          ),
        ),
      );
      return;
    }

    setState(() {
      _pending = ((json["data"]?["data"]) as List?) ?? [];
      _loading = false;
    });
  }

  Future<void> _approve(int id) async {
    final url = Uri.parse(
      "${widget.apiBaseUrl}/admin/user-services/$id/approve",
    );

    await http.post(
      url,
      headers: {
        "Authorization": "Bearer ${widget.authToken}",
        "Accept": "application/json",
      },
    );

    _loadPending();
  }

  Future<void> _reject(int id) async {
    final url = Uri.parse(
      "${widget.apiBaseUrl}/admin/user-services/$id/reject",
    );

    await http.post(
      url,
      headers: {
        "Authorization": "Bearer ${widget.authToken}",
        "Accept": "application/json",
      },
      body: {"reason": "Rejected by admin"},
    );

    _loadPending();
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }

    if (_pending.isEmpty) {
      return const Scaffold(body: Center(child: Text("No pending approvals")));
    }

    return Scaffold(
      appBar: AppBar(title: const Text("Service Approvals")),
      body: ListView.builder(
        itemCount: _pending.length,
        itemBuilder: (context, index) {
          final item = _pending[index];

          return Card(
            margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    item["user"]["name"] ?? "",
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 16,
                    ),
                  ),

                  const SizedBox(height: 4),

                  Text("Mobile: ${item["user"]["phone"] ?? ""}"),
                  Text("Role: ${item["role_name"]}"),
                  Text("Service: ${item["service_handle"]}"),
                  Text("Zone: ${item["zone_id"]}"),

                  const SizedBox(height: 10),

                  Text(
                    "Documents",
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),

                  const SizedBox(height: 6),

                  ...(item["documents"] as List? ?? []).map((doc) {
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: Text(
                        "- ${doc["document_type"]} (${doc["status"]})",
                        style: const TextStyle(fontSize: 13),
                      ),
                    );
                  }).toList(),

                  const SizedBox(height: 12),

                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.green,
                        ),
                        onPressed: () => _approve(item["id"]),
                        child: const Text("Approve"),
                      ),

                      const SizedBox(width: 10),

                      ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.red,
                        ),
                        onPressed: () => _reject(item["id"]),
                        child: const Text("Reject"),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}
