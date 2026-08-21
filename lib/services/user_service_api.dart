import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import '../models/user_service_model.dart';

class UserServiceApi {
  final String baseUrl;
  final Future<String?> Function() tokenProvider;

  UserServiceApi({required this.baseUrl, required this.tokenProvider});

  Future<Map<String, String>> _headers({bool jsonContent = true}) async {
    final token = await tokenProvider();

    return {
      'Accept': 'application/json',
      if (jsonContent) 'Content-Type': 'application/json',
      if (token != null && token.isNotEmpty) 'Authorization': 'Bearer $token',
    };
  }

  Map<String, dynamic> _decodeObject(String body) {
    if (body.trim().isEmpty) {
      return <String, dynamic>{};
    }

    final decoded = jsonDecode(body);

    if (decoded is Map<String, dynamic>) {
      return decoded;
    }

    if (decoded is Map) {
      return Map<String, dynamic>.from(decoded);
    }

    return <String, dynamic>{};
  }

  String _errorMessage(Map<String, dynamic> body, String fallback) {
    final message = body['message'];

    if (message != null && message.toString().trim().isNotEmpty) {
      return message.toString();
    }

    final errors = body['errors'];

    if (errors is Map && errors.isNotEmpty) {
      final firstValue = errors.values.first;

      if (firstValue is List && firstValue.isNotEmpty) {
        return firstValue.first.toString();
      }

      return firstValue.toString();
    }

    return fallback;
  }

  void _validateApplicationType(String applicationType) {
    if (applicationType != 'vendor' && applicationType != 'workman') {
      throw ArgumentError('applicationType must be vendor or workman');
    }
  }

  Future<List<UserServiceModel>> fetchMyServices() async {
    final uri = Uri.parse('$baseUrl/my-user-services');

    final response = await http.get(uri, headers: await _headers());

    final body = _decodeObject(response.body);

    if (response.statusCode >= 200 && response.statusCode < 300) {
      final rawData = body['data'];

      if (rawData is! List) {
        return <UserServiceModel>[];
      }

      return rawData
          .whereType<Map>()
          .map(
            (item) =>
                UserServiceModel.fromJson(Map<String, dynamic>.from(item)),
          )
          .toList();
    }

    throw Exception(_errorMessage(body, 'Failed to fetch user services'));
  }

  Future<UserServiceModel> applyService({
    required int userId,
    required String roleName,
    required int zoneId,

    /// Preferred new field.
    int? serviceVariantId,

    /// Temporary compatibility with the old Flutter screen.
    String? serviceHandle,
    int? subscriptionTypeId,

    Map<String, dynamic>? meta,
  }) async {
    _validateApplicationType(roleName);

    final uri = Uri.parse('$baseUrl/user-services/apply');

    final payload = <String, dynamic>{
      'user_id': userId,
      'role_name': roleName,
      'zone_id': zoneId,
      if (serviceVariantId != null) 'service_variant_id': serviceVariantId,
      if (serviceHandle != null && serviceHandle.trim().isNotEmpty)
        'service_handle': serviceHandle.trim(),
      if (subscriptionTypeId != null)
        'subscription_type_id': subscriptionTypeId,
      if (meta != null) 'meta': meta,
    };

    final response = await http.post(
      uri,
      headers: await _headers(),
      body: jsonEncode(payload),
    );

    final body = _decodeObject(response.body);

    if (response.statusCode >= 200 && response.statusCode < 300) {
      final data = body['data'];

      if (data is Map) {
        return UserServiceModel.fromJson(Map<String, dynamic>.from(data));
      }

      throw Exception('Invalid service application response');
    }

    throw Exception(_errorMessage(body, 'Failed to apply service'));
  }

  Future<UserServiceModel> fetchServiceDetails({
    required String applicationType,
    required int applicationId,
  }) async {
    _validateApplicationType(applicationType);

    final uri = Uri.parse(
      '$baseUrl/user-services/'
      '$applicationType/$applicationId',
    );

    final response = await http.get(uri, headers: await _headers());

    final body = _decodeObject(response.body);

    if (response.statusCode >= 200 && response.statusCode < 300) {
      final data = body['data'];

      if (data is Map) {
        return UserServiceModel.fromJson(Map<String, dynamic>.from(data));
      }

      throw Exception('Invalid service details response');
    }

    throw Exception(_errorMessage(body, 'Failed to fetch service details'));
  }

  Future<void> uploadDocument({
    required String applicationType,
    required int applicationId,
    required String documentType,
    required File file,
  }) async {
    _validateApplicationType(applicationType);

    final token = await tokenProvider();

    final uri = Uri.parse(
      '$baseUrl/user-services/'
      '$applicationType/$applicationId/documents',
    );

    final request = http.MultipartRequest('POST', uri);

    request.headers.addAll({
      'Accept': 'application/json',
      if (token != null && token.isNotEmpty) 'Authorization': 'Bearer $token',
    });

    request.fields['document_type'] = documentType;

    request.files.add(await http.MultipartFile.fromPath('file', file.path));

    final streamedResponse = await request.send();

    final response = await http.Response.fromStream(streamedResponse);

    final body = _decodeObject(response.body);

    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception(_errorMessage(body, 'Failed to upload document'));
    }
  }

  Future<bool> uploadDocumentBytes({
    required String applicationType,
    required int applicationId,
    required String documentType,
    required List<int> bytes,
    required String fileName,
  }) async {
    _validateApplicationType(applicationType);

    final token = await tokenProvider();

    final uri = Uri.parse(
      '$baseUrl/user-services/'
      '$applicationType/$applicationId/documents',
    );

    final request = http.MultipartRequest('POST', uri);

    request.headers.addAll({
      'Accept': 'application/json',
      if (token != null && token.isNotEmpty) 'Authorization': 'Bearer $token',
    });

    request.fields['document_type'] = documentType;

    request.files.add(
      http.MultipartFile.fromBytes('file', bytes, filename: fileName),
    );

    final streamedResponse = await request.send();

    final response = await http.Response.fromStream(streamedResponse);

    if (response.statusCode >= 200 && response.statusCode < 300) {
      return true;
    }

    final body = _decodeObject(response.body);

    throw Exception(_errorMessage(body, 'Failed to upload document'));
  }

  Future<void> deleteDocument(int documentId) async {
    final uri = Uri.parse('$baseUrl/user-service-documents/$documentId');

    final response = await http.delete(uri, headers: await _headers());

    final body = _decodeObject(response.body);

    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception(_errorMessage(body, 'Failed to delete document'));
    }
  }

  Future<UserServiceModel> resubmit({
    required String applicationType,
    required int applicationId,
  }) async {
    _validateApplicationType(applicationType);

    final uri = Uri.parse(
      '$baseUrl/user-services/'
      '$applicationType/$applicationId/resubmit',
    );

    final response = await http.post(uri, headers: await _headers());

    final body = _decodeObject(response.body);

    if (response.statusCode >= 200 && response.statusCode < 300) {
      final data = body['data'];

      if (data is Map) {
        return UserServiceModel.fromJson(Map<String, dynamic>.from(data));
      }

      throw Exception('Invalid resubmit response');
    }

    throw Exception(_errorMessage(body, 'Failed to resubmit service'));
  }
}
