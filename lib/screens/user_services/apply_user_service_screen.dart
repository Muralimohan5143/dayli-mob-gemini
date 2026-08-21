import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../config/api_config.dart';
import '../../controllers/user_service_controller.dart';
import 'user_service_detail_screen.dart';

class ApplyUserServiceScreen extends StatefulWidget {
  final int userId;
  final String selectedRole;

  const ApplyUserServiceScreen({
    super.key,
    required this.userId,
    required this.selectedRole,
  });

  @override
  State<ApplyUserServiceScreen> createState() => _ApplyUserServiceScreenState();
}

class _ApplyUserServiceScreenState extends State<ApplyUserServiceScreen> {
  late String roleName;

  // Vendor still uses subscription types for now.
  // List<Map<String, dynamic>> subscriptionTypes = [];

  // Workman broad services:
  // Delivery Service, Painter Service, Carpenter Service, etc.
  List<Map<String, dynamic>> workmanTypes = [];

  // Workman exact variants:
  // Milk Delivery, Vegetable Delivery, Fruit Delivery, etc.
  List<Map<String, dynamic>> serviceVariants = [];

  // String? selectedSubscriptionTypeId;
  String? selectedWorkmanType;
  String? selectedServiceVariantId;

  bool isLoadingOptions = false;
  bool isLoadingVariants = false;

  final zoneIdController = TextEditingController(text: '1');
  final shopNameController = TextEditingController();

  @override
  void initState() {
    super.initState();

    roleName = widget.selectedRole.trim().toLowerCase();

    _loadFormOptions();
  }

  Future<void> _loadFormOptions() async {
    if (mounted) {
      setState(() {
        isLoadingOptions = true;
      });
    }

    try {
      await _loadServiceTypes();
    } catch (e) {
      debugPrint('Apply service options error: $e');

      if (!mounted) return;

      setState(() {
        workmanTypes = [];
        serviceVariants = [];
        selectedWorkmanType = null;
        selectedServiceVariantId = null;
      });
    } finally {
      if (!mounted) return;

      setState(() {
        isLoadingOptions = false;
      });
    }
  }

  Future<void> _loadServiceTypes() async {
    final prefs = await SharedPreferences.getInstance();
    final token = prefs.getString('auth_token') ?? '';

    final response = await http.get(
      Uri.parse('$kApiBase/service-types?role=$roleName'),
      headers: {
        'Accept': 'application/json',
        if (token.isNotEmpty) 'Authorization': 'Bearer $token',
      },
    );

    if (response.statusCode != 200) {
      throw Exception('Failed to load service types: ${response.body}');
    }

    final decoded = jsonDecode(response.body);

    final rawData = decoded is Map && decoded['data'] is List
        ? decoded['data'] as List
        : <dynamic>[];

    final loadedTypes = rawData.map((item) {
      final row = Map<String, dynamic>.from(item as Map);

      return <String, dynamic>{
        'id': (row['id'] ?? row['service_id']).toString(),
        'name': (row['name'] ?? row['title'] ?? '').toString(),
        'handle': (row['handle'] ?? '').toString(),
        'service_type': (row['service_type'] ?? '').toString(),
      };
    }).toList();

    if (!mounted) return;

    setState(() {
      workmanTypes = loadedTypes;

      selectedWorkmanType = workmanTypes.isNotEmpty
          ? workmanTypes.first['id'].toString()
          : null;

      serviceVariants = [];
      selectedServiceVariantId = null;
    });

    final firstServiceId = int.tryParse(selectedWorkmanType ?? '');

    if (firstServiceId != null) {
      await _loadServiceVariants(firstServiceId);
    }
  }

  Future<void> _loadServiceVariants(int serviceId) async {
    if (mounted) {
      setState(() {
        isLoadingVariants = true;
        serviceVariants = [];
        selectedServiceVariantId = null;
      });
    }

    try {
      final prefs = await SharedPreferences.getInstance();
      final token = prefs.getString('auth_token') ?? '';

      final response = await http.get(
        Uri.parse('$kApiBase/mobile/services/$serviceId/variants'),
        headers: {
          'Accept': 'application/json',
          if (token.trim().isNotEmpty) 'Authorization': 'Bearer $token',
        },
      );

      debugPrint(
        'SERVICE VARIANTS URL => '
        '$kApiBase/mobile/services/$serviceId/variants',
      );

      debugPrint('SERVICE VARIANTS STATUS => ${response.statusCode}');

      debugPrint('SERVICE VARIANTS BODY => ${response.body}');

      if (response.statusCode != 200) {
        throw Exception('Failed to load service variants: ${response.body}');
      }

      final decoded = jsonDecode(response.body);

      final rawData = decoded is Map && decoded['data'] is List
          ? decoded['data'] as List
          : <dynamic>[];

      final loadedVariants = rawData
          .map((item) {
            final row = Map<String, dynamic>.from(item as Map);

            return <String, dynamic>{
              'id': (row['variant_id'] ?? row['id']).toString(),
              'name': (row['title'] ?? row['name'] ?? '').toString(),
              'sku': (row['sku'] ?? '').toString(),
              'meta': row['meta'],
            };
          })
          .where((item) {
            return item['id'].toString().isNotEmpty &&
                item['name'].toString().isNotEmpty;
          })
          .toList();

      if (!mounted) {
        return;
      }

      setState(() {
        serviceVariants = loadedVariants;
        selectedServiceVariantId = null;
      });
    } catch (e) {
      debugPrint('Load service variants error: $e');

      if (!mounted) {
        return;
      }

      setState(() {
        serviceVariants = [];
        selectedServiceVariantId = null;
      });

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Failed to load service types: $e')),
      );
    } finally {
      if (!mounted) {
        return;
      }

      setState(() {
        isLoadingVariants = false;
      });
    }
  }

  String? get selectedWorkmanHandle {
    if (selectedWorkmanType == null) {
      return null;
    }

    try {
      final item = workmanTypes.firstWhere(
        (row) => row['id'].toString() == selectedWorkmanType,
      );

      final handle = item['handle']?.toString().trim();

      if (handle == null || handle.isEmpty) {
        return null;
      }

      return handle;
    } catch (_) {
      return null;
    }
  }

  String _buildVendorHandle(Map<String, dynamic> selectedType) {
    final slug = (selectedType['slug'] ?? '').toString().trim();

    if (slug.isNotEmpty) {
      return slug;
    }

    return (selectedType['name'] ?? '')
        .toString()
        .trim()
        .toLowerCase()
        .replaceAll('&', 'and')
        .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
        .replaceAll(RegExp(r'-+'), '-')
        .replaceAll(RegExp(r'^-|-$'), '');
  }

  Future<void> _submitApplication() async {
    final zoneId = int.tryParse(zoneIdController.text.trim());

    final serviceVariantId = int.tryParse(selectedServiceVariantId ?? '');

    if (selectedWorkmanType == null) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Select service')));
      return;
    }

    if (serviceVariantId == null || serviceVariantId <= 0) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Select service variant')));
      return;
    }

    if (zoneId == null || zoneId <= 0) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Enter a valid Zone ID')));
      return;
    }

    final controller = context.read<UserServiceController>();

    final service = roleName == 'vendor'
        ? await controller.applyVendorService(
            userId: widget.userId,
            zoneId: zoneId,
            serviceVariantId: serviceVariantId,
            meta: {'shop_name': shopNameController.text.trim()},
          )
        : await controller.applyWorkmanService(
            userId: widget.userId,
            zoneId: zoneId,
            serviceVariantId: serviceVariantId,
          );

    if (!mounted || service == null) return;

    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => UserServiceDetailScreen(
          applicationType: service.applicationType,
          applicationId: service.id,
        ),
      ),
    );
  }

  @override
  void dispose() {
    zoneIdController.dispose();
    shopNameController.dispose();

    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<UserServiceController>();

    if (isLoadingOptions) {
      return Scaffold(
        appBar: AppBar(title: const Text('Apply Service')),
        body: const Center(child: CircularProgressIndicator()),
      );
    }

    return Scaffold(
      appBar: AppBar(title: const Text('Apply Service')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            'Applying for '
            '${roleName == 'vendor' ? 'Vendor' : 'Workman'} role',
            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w600),
          ),

          const SizedBox(height: 16),

          DropdownButtonFormField<String>(
            key: ValueKey('service-$roleName-$selectedWorkmanType'),
            initialValue: selectedWorkmanType,
            isExpanded: true,
            decoration: const InputDecoration(
              labelText: 'Select Service',
              border: OutlineInputBorder(),
            ),
            items: workmanTypes.map((item) {
              return DropdownMenuItem<String>(
                value: item['id'].toString(),
                child: Text(item['name'].toString()),
              );
            }).toList(),
            onChanged: isLoadingVariants
                ? null
                : (value) async {
                    if (value == null) return;

                    setState(() {
                      selectedWorkmanType = value;
                      serviceVariants = [];
                      selectedServiceVariantId = null;
                    });

                    final serviceId = int.tryParse(value);

                    if (serviceId != null) {
                      await _loadServiceVariants(serviceId);
                    }
                  },
          ),

          const SizedBox(height: 12),

          DropdownButtonFormField<String>(
            key: ValueKey(
              'variant-$roleName-'
              '$selectedWorkmanType-'
              '$selectedServiceVariantId',
            ),
            initialValue: selectedServiceVariantId,
            isExpanded: true,
            decoration: InputDecoration(
              labelText: 'Select Service Variant',
              border: const OutlineInputBorder(),
              suffixIcon: isLoadingVariants
                  ? const Padding(
                      padding: EdgeInsets.all(14),
                      child: SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    )
                  : null,
            ),
            items: serviceVariants.map((item) {
              return DropdownMenuItem<String>(
                value: item['id'].toString(),
                child: Text(item['name'].toString()),
              );
            }).toList(),
            onChanged: isLoadingVariants
                ? null
                : (value) {
                    setState(() {
                      selectedServiceVariantId = value;
                    });
                  },
          ),

          if (!isLoadingVariants && serviceVariants.isEmpty) ...[
            const SizedBox(height: 8),
            const Text(
              'No service variants available.',
              style: TextStyle(color: Colors.red),
            ),
          ],
          const SizedBox(height: 12),

          TextField(
            controller: zoneIdController,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(
              labelText: 'Zone ID',
              border: OutlineInputBorder(),
            ),
          ),

          const SizedBox(height: 12),

          if (roleName == 'vendor')
            TextField(
              controller: shopNameController,
              decoration: const InputDecoration(
                labelText: 'Shop Name',
                border: OutlineInputBorder(),
              ),
            ),

          const SizedBox(height: 16),

          if (controller.error != null && controller.error!.trim().isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Text(
                controller.error!,
                style: const TextStyle(color: Colors.red),
              ),
            ),

          ElevatedButton(
            onPressed: controller.isSubmitting || isLoadingVariants
                ? null
                : _submitApplication,
            child: controller.isSubmitting
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Text('Apply Now'),
          ),
        ],
      ),
    );
  }
}
