import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../controllers/user_service_controller.dart';
import 'apply_user_service_screen.dart';
import 'user_service_detail_screen.dart';

class MyUserServicesScreen extends StatefulWidget {
  final int userId;

  const MyUserServicesScreen({super.key, required this.userId});

  @override
  State<MyUserServicesScreen> createState() => _MyUserServicesScreenState();
}

class _MyUserServicesScreenState extends State<MyUserServicesScreen> {
  @override
  void initState() {
    super.initState();
    Future.microtask(() {
      context.read<UserServiceController>().loadMyServices();
    });
  }

  @override
  Widget build(BuildContext context) {
    final ctrl = context.watch<UserServiceController>();

    return Scaffold(
      appBar: AppBar(title: const Text('My Services')),
      floatingActionButton: FloatingActionButton(
        onPressed: () {
          Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => ApplyUserServiceScreen(
                userId: widget.userId,
                selectedRole: 'Vendor',
              ),
            ),
          );
        },
        child: const Icon(Icons.add),
      ),
      body: ctrl.isLoading
          ? const Center(child: CircularProgressIndicator())
          : ctrl.error != null
          ? Center(child: Text(ctrl.error!))
          : RefreshIndicator(
              onRefresh: ctrl.loadMyServices,
              child: ListView.builder(
                padding: const EdgeInsets.all(12),
                itemCount: ctrl.services.length,
                itemBuilder: (context, index) {
                  final item = ctrl.services[index];
                  return Card(
                    child: ListTile(
                      title: Text(
                        '${item.roleName} / ${item.serviceHandle ?? 'general'}',
                      ),
                      subtitle: Text(
                        'Status: ${item.status}\nZone: ${item.zoneId ?? '-'} | Docs: ${item.documents.length}',
                      ),
                      isThreeLine: true,
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () {
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => UserServiceDetailScreen(
                              applicationType: item.applicationType,
                              applicationId: item.id,
                            ),
                          ),
                        );
                      },
                    ),
                  );
                },
              ),
            ),
    );
  }
}
