import 'dart:io';

import 'package:flutter/foundation.dart';

import '../models/user_service_model.dart';
import '../services/user_service_api.dart';

class UserServiceController extends ChangeNotifier {
  final UserServiceApi api;

  UserServiceController({required this.api});

  bool isLoading = false;
  bool isSubmitting = false;

  String? error;

  List<UserServiceModel> services = [];
  UserServiceModel? selectedService;

  Future<void> loadMyServices() async {
    try {
      isLoading = true;
      error = null;
      notifyListeners();

      services = await api.fetchMyServices();
    } catch (e) {
      error = _cleanError(e);
    } finally {
      isLoading = false;
      notifyListeners();
    }
  }

  Future<UserServiceModel?> applyVendorMilk({
    required int userId,
    required int zoneId,
    int? serviceVariantId,
    int? subscriptionTypeId,
    Map<String, dynamic>? meta,
  }) async {
    return applyVendorService(
      userId: userId,
      zoneId: zoneId,
      serviceVariantId: serviceVariantId,
      serviceHandle: 'milk',
      subscriptionTypeId: subscriptionTypeId,
      meta: meta,
    );
  }

  Future<UserServiceModel?> applyVendorService({
    required int userId,
    required int zoneId,
    int? serviceVariantId,
    String? serviceHandle,
    int? subscriptionTypeId,
    Map<String, dynamic>? meta,
  }) async {
    return _applyService(
      userId: userId,
      roleName: 'vendor',
      zoneId: zoneId,
      serviceVariantId: serviceVariantId,
      serviceHandle: serviceHandle,
      subscriptionTypeId: subscriptionTypeId,
      meta: meta,
    );
  }

  Future<UserServiceModel?> applyWorkmanService({
    required int userId,
    required int zoneId,
    int? serviceVariantId,
    String? serviceHandle,
    int? subscriptionTypeId,
    Map<String, dynamic>? meta,
  }) async {
    return _applyService(
      userId: userId,
      roleName: 'workman',
      zoneId: zoneId,
      serviceVariantId: serviceVariantId,
      serviceHandle: serviceHandle,
      subscriptionTypeId: subscriptionTypeId,
      meta: meta,
    );
  }

  Future<UserServiceModel?> _applyService({
    required int userId,
    required String roleName,
    required int zoneId,
    int? serviceVariantId,
    String? serviceHandle,
    int? subscriptionTypeId,
    Map<String, dynamic>? meta,
  }) async {
    try {
      isSubmitting = true;
      error = null;
      notifyListeners();

      final service = await api.applyService(
        userId: userId,
        roleName: roleName,
        zoneId: zoneId,
        serviceVariantId: serviceVariantId,
        serviceHandle: serviceHandle,
        subscriptionTypeId: subscriptionTypeId,
        meta: meta,
      );

      selectedService = service;

      await loadMyServices();

      return service;
    } catch (e) {
      error = _cleanError(e);
      notifyListeners();
      return null;
    } finally {
      isSubmitting = false;
      notifyListeners();
    }
  }

  Future<void> loadServiceDetails({
    required String applicationType,
    required int applicationId,
  }) async {
    try {
      isLoading = true;
      error = null;
      notifyListeners();

      selectedService = await api.fetchServiceDetails(
        applicationType: applicationType,
        applicationId: applicationId,
      );
    } catch (e) {
      error = _cleanError(e);
    } finally {
      isLoading = false;
      notifyListeners();
    }
  }

  Future<bool> uploadDocument({
    required String applicationType,
    required int applicationId,
    required String documentType,
    required File file,
  }) async {
    try {
      isSubmitting = true;
      error = null;
      notifyListeners();

      await api.uploadDocument(
        applicationType: applicationType,
        applicationId: applicationId,
        documentType: documentType,
        file: file,
      );

      await loadServiceDetails(
        applicationType: applicationType,
        applicationId: applicationId,
      );

      await loadMyServices();

      return true;
    } catch (e) {
      error = _cleanError(e);
      notifyListeners();
      return false;
    } finally {
      isSubmitting = false;
      notifyListeners();
    }
  }

  Future<bool> uploadDocumentBytes({
    required String applicationType,
    required int applicationId,
    required String documentType,
    required List<int> bytes,
    required String fileName,
  }) async {
    try {
      isSubmitting = true;
      error = null;
      notifyListeners();

      await api.uploadDocumentBytes(
        applicationType: applicationType,
        applicationId: applicationId,
        documentType: documentType,
        bytes: bytes,
        fileName: fileName,
      );

      await loadServiceDetails(
        applicationType: applicationType,
        applicationId: applicationId,
      );

      await loadMyServices();

      return true;
    } catch (e) {
      error = _cleanError(e);
      notifyListeners();
      return false;
    } finally {
      isSubmitting = false;
      notifyListeners();
    }
  }

  Future<bool> deleteServiceDocument({
    required int documentId,
    required String applicationType,
    required int applicationId,
  }) async {
    try {
      isSubmitting = true;
      error = null;
      notifyListeners();

      await api.deleteDocument(documentId);

      await loadServiceDetails(
        applicationType: applicationType,
        applicationId: applicationId,
      );

      await loadMyServices();

      return true;
    } catch (e) {
      error = _cleanError(e);
      notifyListeners();
      return false;
    } finally {
      isSubmitting = false;
      notifyListeners();
    }
  }

  Future<bool> resubmitService({
    required String applicationType,
    required int applicationId,
  }) async {
    try {
      isSubmitting = true;
      error = null;
      notifyListeners();

      selectedService = await api.resubmit(
        applicationType: applicationType,
        applicationId: applicationId,
      );

      await loadServiceDetails(
        applicationType: applicationType,
        applicationId: applicationId,
      );

      await loadMyServices();

      return true;
    } catch (e) {
      error = _cleanError(e);
      notifyListeners();
      return false;
    } finally {
      isSubmitting = false;
      notifyListeners();
    }
  }

  UserServiceModel? findService(String roleName, [String? serviceHandle]) {
    try {
      return services.firstWhere((service) {
        final roleMatches =
            service.roleName == roleName || service.applicationType == roleName;

        final handleMatches =
            serviceHandle == null ||
            service.serviceHandle == serviceHandle ||
            service.serviceVariantSku == serviceHandle;

        return roleMatches && handleMatches;
      });
    } catch (_) {
      return null;
    }
  }

  UserServiceModel? findServiceByApplication({
    required String applicationType,
    required int applicationId,
  }) {
    try {
      return services.firstWhere(
        (service) =>
            service.applicationType == applicationType &&
            service.id == applicationId,
      );
    } catch (_) {
      return null;
    }
  }

  void clearSelectedService() {
    selectedService = null;
    notifyListeners();
  }

  void clearError() {
    error = null;
    notifyListeners();
  }

  String _cleanError(Object errorObject) {
    final message = errorObject.toString();

    if (message.startsWith('Exception: ')) {
      return message.substring('Exception: '.length);
    }

    return message;
  }
}
