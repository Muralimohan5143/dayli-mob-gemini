import 'user_service_document_model.dart';

class UserServiceModel {
  final int id;

  /// vendor | workman
  final String applicationType;

  final int userId;
  final String roleName;

  final int? zoneId;

  /// New service model
  final int? serviceVariantId;
  final String? serviceVariantTitle;
  final String? serviceVariantSku;

  /// Parent service
  final String? serviceTitle;
  final String? serviceHandle;

  final String status;
  final bool isActive;

  final int? approvedBy;
  final String? approvedAt;
  final String? rejectionReason;

  final Map<String, dynamic>? meta;

  final String? createdAt;
  final String? updatedAt;

  final List<UserServiceDocumentModel> documents;

  UserServiceModel({
    required this.id,
    required this.applicationType,
    required this.userId,
    required this.roleName,
    this.zoneId,
    this.serviceVariantId,
    this.serviceVariantTitle,
    this.serviceVariantSku,
    this.serviceTitle,
    this.serviceHandle,
    required this.status,
    required this.isActive,
    this.approvedBy,
    this.approvedAt,
    this.rejectionReason,
    this.meta,
    this.createdAt,
    this.updatedAt,
    required this.documents,
  });

  factory UserServiceModel.fromJson(Map<String, dynamic> json) {
    final docs = json['documents'] as List?;

    return UserServiceModel(
      id: json['id'] ?? 0,

      applicationType: json['application_type'] ?? json['role_name'] ?? '',

      userId: json['user_id'] ?? 0,

      roleName: json['role_name'] ?? '',

      zoneId: json['zone_id'],

      serviceVariantId: json['service_variant_id'],

      serviceVariantTitle: json['service_variant_title'],

      serviceVariantSku: json['service_variant_sku'],

      serviceTitle: json['service_title'],

      serviceHandle: json['service_handle'],

      status: json['status'] ?? 'pending',

      isActive: json['is_active'] == true || json['is_active'] == 1,

      approvedBy: json['approved_by'],

      approvedAt: json['approved_at'],

      rejectionReason: json['rejection_reason'],

      meta: json['meta'] is Map<String, dynamic> ? json['meta'] : null,

      createdAt: json['created_at'],

      updatedAt: json['updated_at'],

      documents: docs == null
          ? []
          : docs.map((e) => UserServiceDocumentModel.fromJson(e)).toList(),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,

      'application_type': applicationType,

      'user_id': userId,

      'role_name': roleName,

      'zone_id': zoneId,

      'service_variant_id': serviceVariantId,

      'service_variant_title': serviceVariantTitle,

      'service_variant_sku': serviceVariantSku,

      'service_title': serviceTitle,

      'service_handle': serviceHandle,

      'status': status,

      'is_active': isActive,

      'approved_by': approvedBy,

      'approved_at': approvedAt,

      'rejection_reason': rejectionReason,

      'meta': meta,

      'created_at': createdAt,

      'updated_at': updatedAt,

      'documents': documents.map((e) => e.toJson()).toList(),
    };
  }

  bool get isApproved => status == 'approved' && isActive;

  bool get isPending => status == 'pending' || status == 'under_review';

  bool get isRejected => status == 'rejected';

  bool get isVendor => applicationType == 'vendor';

  bool get isWorkman => applicationType == 'workman';
}
