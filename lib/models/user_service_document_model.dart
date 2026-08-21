class UserServiceDocumentModel {
  final int id;

  /// App\Models\VendorZoneService
  /// or App\Models\WorkmanZoneService
  final String? documentableType;

  /// ID from vendor_zone_services or workman_zone_services
  final int? documentableId;

  final String documentType;
  final String filePath;
  final String? fileName;
  final String? mimeType;
  final int? fileSize;
  final String status;
  final String? remarks;
  final Map<String, dynamic>? meta;
  final String? createdAt;
  final String? updatedAt;

  UserServiceDocumentModel({
    required this.id,
    this.documentableType,
    this.documentableId,
    required this.documentType,
    required this.filePath,
    this.fileName,
    this.mimeType,
    this.fileSize,
    required this.status,
    this.remarks,
    this.meta,
    this.createdAt,
    this.updatedAt,
  });

  factory UserServiceDocumentModel.fromJson(Map<String, dynamic> json) {
    return UserServiceDocumentModel(
      id: _toInt(json['id']) ?? 0,
      documentableType: json['documentable_type']?.toString(),
      documentableId: _toInt(json['documentable_id']),
      documentType: json['document_type']?.toString() ?? '',
      filePath: json['file_path']?.toString() ?? '',
      fileName: json['file_name']?.toString(),
      mimeType: json['mime_type']?.toString(),
      fileSize: _toInt(json['file_size']),
      status: json['status']?.toString() ?? 'uploaded',
      remarks: json['remarks']?.toString(),
      meta: _toMap(json['meta']),
      createdAt: json['created_at']?.toString(),
      updatedAt: json['updated_at']?.toString(),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'documentable_type': documentableType,
      'documentable_id': documentableId,
      'document_type': documentType,
      'file_path': filePath,
      'file_name': fileName,
      'mime_type': mimeType,
      'file_size': fileSize,
      'status': status,
      'remarks': remarks,
      'meta': meta,
      'created_at': createdAt,
      'updated_at': updatedAt,
    };
  }

  bool get isUploaded => status == 'uploaded';

  bool get isVerified => status == 'verified';

  bool get isRejected => status == 'rejected';

  static int? _toInt(dynamic value) {
    if (value == null) return null;
    if (value is int) return value;
    if (value is num) return value.toInt();

    return int.tryParse(value.toString());
  }

  static Map<String, dynamic>? _toMap(dynamic value) {
    if (value is Map<String, dynamic>) {
      return value;
    }

    if (value is Map) {
      return Map<String, dynamic>.from(value);
    }

    return null;
  }
}
