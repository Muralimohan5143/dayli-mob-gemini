import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../config/api_config.dart';
import '../../controllers/user_service_controller.dart';
import '../../models/user_service_model.dart';
import '../dashboard_screen.dart';

class UserServiceDetailScreen extends StatefulWidget {
  /// vendor | workman
  final String applicationType;

  /// ID from vendor_zone_services or workman_zone_services
  final int applicationId;

  const UserServiceDetailScreen({
    super.key,
    required this.applicationType,
    required this.applicationId,
  });

  @override
  State<UserServiceDetailScreen> createState() =>
      _UserServiceDetailScreenState();
}

class _UserServiceDetailScreenState extends State<UserServiceDetailScreen> {
  @override
  void initState() {
    super.initState();

    Future.microtask(_loadDetails);
  }

  Future<void> _loadDetails() {
    return context.read<UserServiceController>().loadServiceDetails(
      applicationType: widget.applicationType,
      applicationId: widget.applicationId,
    );
  }

  Future<void> _pickAndUpload(String documentType) async {
    final result = await FilePicker.platform.pickFiles(
      allowMultiple: false,
      withData: true,
      type: FileType.custom,
      allowedExtensions: const [
        'jpg',
        'jpeg',
        'png',
        'pdf',
      ],
    );

    if (result == null || result.files.isEmpty) {
      return;
    }

    final selectedFile = result.files.single;
    final controller = context.read<UserServiceController>();

    bool uploaded = false;

    if (selectedFile.bytes != null) {
      uploaded = await controller.uploadDocumentBytes(
        applicationType: widget.applicationType,
        applicationId: widget.applicationId,
        documentType: documentType,
        bytes: selectedFile.bytes!,
        fileName: selectedFile.name,
      );
    } else if (selectedFile.path != null) {
      uploaded = await controller.uploadDocument(
        applicationType: widget.applicationType,
        applicationId: widget.applicationId,
        documentType: documentType,
        file: File(selectedFile.path!),
      );
    }

    if (!mounted) {
      return;
    }

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          uploaded
              ? '${_labelize(documentType)} uploaded'
              : controller.error ?? 'Upload failed',
        ),
      ),
    );
  }

  Future<void> _deleteDocument(int documentId) async {
    final controller = context.read<UserServiceController>();

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: const Text('Delete Document'),
          content: const Text(
            'Are you sure you want to delete this document?',
          ),
          actions: [
            TextButton(
              onPressed: () {
                Navigator.pop(dialogContext, false);
              },
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                Navigator.pop(dialogContext, true);
              },
              child: const Text('Delete'),
            ),
          ],
        );
      },
    );

    if (confirmed != true || !mounted) {
      return;
    }

    final deleted = await controller.deleteServiceDocument(
      documentId: documentId,
      applicationType: widget.applicationType,
      applicationId: widget.applicationId,
    );

    if (!mounted) {
      return;
    }

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          deleted
              ? 'Document deleted'
              : controller.error ?? 'Delete failed',
        ),
      ),
    );
  }

  Future<void> _resubmit() async {
    final controller = context.read<UserServiceController>();

    final resubmitted = await controller.resubmitService(
      applicationType: widget.applicationType,
      applicationId: widget.applicationId,
    );

    if (!mounted) {
      return;
    }

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          resubmitted
              ? 'Resubmitted for review'
              : controller.error ?? 'Resubmit failed',
        ),
      ),
    );
  }

  bool _allRequiredDocsUploaded(UserServiceModel service) {
    final requiredDocuments = _requiredDocTypes(service).toSet();

    if (requiredDocuments.isEmpty) {
      return true;
    }

    final uploadedDocuments = service.documents
        .where((document) => document.status != 'rejected')
        .map((document) => document.documentType)
        .toSet();

    return requiredDocuments.every(
      uploadedDocuments.contains,
    );
  }

  bool _isDocumentUploaded(
    UserServiceModel service,
    String documentType,
  ) {
    return service.documents.any(
      (document) =>
          document.documentType == documentType &&
          document.status != 'rejected',
    );
  }

  Future<void> _goToMainDashboard() async {
    final preferences = await SharedPreferences.getInstance();

    final token = preferences.getString('auth_token') ?? '';
    final mobile = preferences.getString('mobile_number') ?? '';

    if (!mounted) {
      return;
    }

    Navigator.pushAndRemoveUntil(
      context,
      MaterialPageRoute(
        builder: (_) {
          return MainDashboardShell(
            apiBaseUrl: kApiBase,
            authToken: token,
            mobileNumber: mobile,
            initialTabIndex: 3,
          );
        },
      ),
      (route) => false,
    );
  }

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<UserServiceController>();
    final service = controller.selectedService;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Service Details'),
      ),
      body: controller.isLoading && service == null
          ? const Center(
              child: CircularProgressIndicator(),
            )
          : service == null
              ? _ErrorState(
                  message:
                      controller.error ?? 'No service data available',
                  onRetry: _loadDetails,
                )
              : RefreshIndicator(
                  onRefresh: _loadDetails,
                  child: ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.all(16),
                    children: [
                      _ServiceHeader(service: service),
                      const SizedBox(height: 16),

                      if (controller.error != null &&
                          controller.error!.trim().isNotEmpty) ...[
                        _MessageCard(
                          icon: Icons.error_outline,
                          message: controller.error!,
                        ),
                        const SizedBox(height: 16),
                      ],

                      if (service.rejectionReason != null &&
                          service.rejectionReason!
                              .trim()
                              .isNotEmpty) ...[
                        _MessageCard(
                          icon: Icons.warning_amber_rounded,
                          title: 'Rejection Reason',
                          message: service.rejectionReason!,
                        ),
                        const SizedBox(height: 16),
                      ],

                      _buildDocumentUploadSection(
                        context,
                        service,
                        controller,
                      ),

                      const SizedBox(height: 20),

                      _buildUploadedDocumentsSection(
                        context,
                        service,
                        controller,
                      ),

                      const SizedBox(height: 24),

                      if (_canContinueToDashboard(service))
                        SizedBox(
                          width: double.infinity,
                          child: FilledButton.icon(
                            onPressed: controller.isSubmitting
                                ? null
                                : _goToMainDashboard,
                            icon: const Icon(
                              Icons.dashboard_outlined,
                            ),
                            label: const Text(
                              'Continue to Dashboard',
                            ),
                          ),
                        ),

                      if (service.isRejected) ...[
                        SizedBox(
                          width: double.infinity,
                          child: FilledButton.icon(
                            onPressed: controller.isSubmitting
                                ? null
                                : _resubmit,
                            icon: const Icon(Icons.refresh),
                            label: const Text(
                              'Resubmit for Review',
                            ),
                          ),
                        ),
                      ],

                      if (controller.isSubmitting) ...[
                        const SizedBox(height: 16),
                        const Center(
                          child: CircularProgressIndicator(),
                        ),
                      ],

                      const SizedBox(height: 32),
                    ],
                  ),
                ),
    );
  }

  Widget _buildDocumentUploadSection(
    BuildContext context,
    UserServiceModel service,
    UserServiceController controller,
  ) {
    final requiredDocuments = _requiredDocTypes(service);

    if (requiredDocuments.isEmpty) {
      return const SizedBox.shrink();
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Required Documents',
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 6),
        const Text(
          'Upload JPG, PNG, or PDF files up to 5 MB.',
        ),
        const SizedBox(height: 12),

        ...requiredDocuments.map((documentType) {
          final uploaded = _isDocumentUploaded(
            service,
            documentType,
          );

          return Card(
            margin: const EdgeInsets.only(bottom: 10),
            child: ListTile(
              leading: CircleAvatar(
                child: Icon(
                  uploaded
                      ? Icons.check
                      : Icons.upload_file_outlined,
                ),
              ),
              title: Text(
                _labelize(documentType),
              ),
              subtitle: Text(
                uploaded
                    ? 'Uploaded'
                    : 'Required document',
              ),
              trailing: uploaded
                  ? const Icon(
                      Icons.check_circle,
                    )
                  : OutlinedButton(
                      onPressed: controller.isSubmitting
                          ? null
                          : () {
                              _pickAndUpload(documentType);
                            },
                      child: const Text('Upload'),
                    ),
            ),
          );
        }),
      ],
    );
  }

  Widget _buildUploadedDocumentsSection(
    BuildContext context,
    UserServiceModel service,
    UserServiceController controller,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Uploaded Documents',
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 12),

        if (service.documents.isEmpty)
          const Card(
            child: Padding(
              padding: EdgeInsets.all(16),
              child: Text(
                'No documents uploaded yet.',
              ),
            ),
          ),

        ...service.documents.map((document) {
          return Card(
            margin: const EdgeInsets.only(bottom: 10),
            child: ListTile(
              leading: Icon(
                _documentStatusIcon(document.status),
              ),
              title: Text(
                _labelize(document.documentType),
              ),
              subtitle: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Status: ${_labelize(document.status)}',
                  ),
                  if (document.fileName != null &&
                      document.fileName!.trim().isNotEmpty)
                    Text(
                      document.fileName!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  if (document.remarks != null &&
                      document.remarks!.trim().isNotEmpty)
                    Text(
                      'Remarks: ${document.remarks}',
                    ),
                ],
              ),
              trailing: IconButton(
                tooltip: 'Delete',
                icon: const Icon(Icons.delete_outline),
                onPressed: controller.isSubmitting
                    ? null
                    : () {
                        _deleteDocument(document.id);
                      },
              ),
            ),
          );
        }),
      ],
    );
  }

  bool _canContinueToDashboard(
    UserServiceModel service,
  ) {
    if (!_allRequiredDocsUploaded(service)) {
      return false;
    }

    return service.status == 'pending' ||
        service.status == 'under_review' ||
        service.isApproved;
  }

  List<String> _requiredDocTypes(
    UserServiceModel service,
  ) {
    final skipDocuments =
        service.meta?['skip_documents'] == true;

    if (skipDocuments) {
      return const [];
    }

    if (service.isVendor) {
      return const [
        'profile_photo',
        'aadhaar_front',
        'aadhaar_back',
        'pan_card',
      ];
    }

    if (service.isWorkman &&
        service.serviceVariantSku ==
            'SERVICE-DELIVERY-MILK') {
      return const [
        'profile_photo',
        'aadhaar_front',
        'aadhaar_back',
        'pan_card',
        'driving_license',
      ];
    }

    return const [];
  }

  IconData _documentStatusIcon(String status) {
    switch (status) {
      case 'verified':
        return Icons.verified_outlined;

      case 'rejected':
        return Icons.error_outline;

      case 'uploaded':
      default:
        return Icons.upload_file_outlined;
    }
  }

  String _labelize(String value) {
    final normalized = value
        .replaceAll('-', ' ')
        .replaceAll('_', ' ')
        .trim();

    if (normalized.isEmpty) {
      return '';
    }

    return normalized
        .split(RegExp(r'\s+'))
        .map((word) {
          if (word.isEmpty) {
            return word;
          }

          return '${word[0].toUpperCase()}'
              '${word.substring(1)}';
        })
        .join(' ');
  }
}

class _ServiceHeader extends StatelessWidget {
  final UserServiceModel service;

  const _ServiceHeader({
    required this.service,
  });

  @override
  Widget build(BuildContext context) {
    final serviceName =
        service.serviceVariantTitle ??
        service.serviceTitle ??
        service.serviceHandle ??
        'Service';

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              serviceName,
              style: Theme.of(context)
                  .textTheme
                  .titleMedium
                  ?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
            ),
            const SizedBox(height: 12),

            _DetailRow(
              label: 'Role',
              value: _labelizeStatic(
                service.applicationType,
              ),
            ),
            _DetailRow(
              label: 'Service Category',
              value: service.serviceTitle ?? '-',
            ),
            _DetailRow(
              label: 'Service Variant',
              value: service.serviceVariantTitle ?? '-',
            ),
            _DetailRow(
              label: 'Zone ID',
              value: service.zoneId?.toString() ?? '-',
            ),
            _DetailRow(
              label: 'Status',
              value: _labelizeStatic(service.status),
            ),

            if (service.serviceVariantSku != null)
              _DetailRow(
                label: 'Service Code',
                value: service.serviceVariantSku!,
              ),
          ],
        ),
      ),
    );
  }

  static String _labelizeStatic(String value) {
    final normalized = value
        .replaceAll('-', ' ')
        .replaceAll('_', ' ')
        .trim();

    if (normalized.isEmpty) {
      return '-';
    }

    return normalized
        .split(RegExp(r'\s+'))
        .map((word) {
          if (word.isEmpty) {
            return word;
          }

          return '${word[0].toUpperCase()}'
              '${word.substring(1)}';
        })
        .join(' ');
  }
}

class _DetailRow extends StatelessWidget {
  final String label;
  final String value;

  const _DetailRow({
    required this.label,
    required this.value,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 7),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 125,
            child: Text(
              label,
              style: const TextStyle(
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          Expanded(
            child: Text(value),
          ),
        ],
      ),
    );
  }
}

class _MessageCard extends StatelessWidget {
  final IconData icon;
  final String? title;
  final String message;

  const _MessageCard({
    required this.icon,
    this.title,
    required this.message,
  });

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (title != null) ...[
                    Text(
                      title!,
                      style: const TextStyle(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 4),
                  ],
                  Text(message),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ErrorState extends StatelessWidget {
  final String message;
  final Future<void> Function() onRetry;

  const _ErrorState({
    required this.message,
    required this.onRetry,
  });

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.error_outline,
              size: 44,
            ),
            const SizedBox(height: 12),
            Text(
              message,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: onRetry,
              child: const Text('Retry'),
            ),
          ],
        ),
      ),
    );
  }
}