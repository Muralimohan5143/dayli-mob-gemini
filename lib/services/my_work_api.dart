import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import '/screens/tabs/models/work_task.dart';

class MyWorkApi {
  final String apiBaseUrl; // e.g. http://192.168.1.14:8001/api
  final String authToken;

  /// ✅ Controls which backend module to hit:
  ///   - 'my-work' (delivery boy)
  ///   - 'my-supplies' (vendor)
  final String module;

  // ✅ ADD THIS
  final http.Client _client;

  MyWorkApi({
    required this.apiBaseUrl,
    required this.authToken,
    this.module = 'my-work',

    // ✅ ADD THIS
    http.Client? client,
  }) : _client = client ?? http.Client();

  Map<String, String> get _headers {
    final h = <String, String>{
      'Accept': 'application/json',
      'Content-Type': 'application/json',
    };

    // ✅ only send Authorization if token is present
    if (authToken.trim().isNotEmpty) {
      h['Authorization'] = 'Bearer $authToken';
    }

    return h;
  }

  String _u(String path) {
    var base = apiBaseUrl.endsWith('/')
        ? apiBaseUrl.substring(0, apiBaseUrl.length - 1)
        : apiBaseUrl;

    // ✅ if base doesn't end with /api, add it
    if (!base.endsWith('/api')) {
      base = '$base/api';
    }

    final p = path.startsWith('/') ? path : '/$path';
    return '$base$p';
  }

  String? extractRoleSlug(Map<String, dynamic> me) {
    final r = me['role'] ?? me['role_slug'] ?? me['primary_role'];
    if (r != null) return r.toString();

    final roles = me['roles'];
    if (roles is List && roles.isNotEmpty) return roles.first.toString();

    return null;
  }

  /// GET my-work/orders
  Future<List<WorkTask>> fetchTasks(
    String status, {
    String? deliveryDate, // yyyy-mm-dd
    int? subscriptionTypeId,
    String? mode, // mode=dates
  }) async {
    final qp = <String, String>{'status': status};

    if (deliveryDate != null && deliveryDate.isNotEmpty) {
      qp['delivery_date'] = deliveryDate;
    }
    if (subscriptionTypeId != null && subscriptionTypeId > 0) {
      qp['subscription_type_id'] = subscriptionTypeId.toString();
    }
    if (mode != null && mode.isNotEmpty) {
      qp['mode'] = mode;
    }

    final uri = Uri.parse(_u('$module/orders')).replace(queryParameters: qp);

    final res = await _client.get(uri, headers: _headers);

    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw Exception('Failed to fetch tasks (${res.statusCode}) ${res.body}');
    }

    final data = jsonDecode(res.body);
    final list = (data is Map && data['data'] is List)
        ? (data['data'] as List)
        : (data is List ? data : <dynamic>[]);

    return list
        .map((e) => WorkTask.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  /// GET my-work/orders?mode=dates
  Future<Map<String, dynamic>> fetchDeliveryDateOptions({
    required int subscriptionTypeId,
  }) async {
    final uri = Uri.parse(_u('$module/orders')).replace(
      queryParameters: {
        'mode': 'dates',
        'subscription_type_id': subscriptionTypeId.toString(),
      },
    );

    final res = await _client.get(uri, headers: _headers);

    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw Exception(
        'Failed to fetch delivery date options (${res.statusCode}) ${res.body}',
      );
    }

    final data = jsonDecode(res.body);
    return (data is Map<String, dynamic>) ? data : <String, dynamic>{};
  }

  /// GET my-work/summary
  Future<Map<String, dynamic>> fetchSummary({int? zoneId}) async {
    final uri = zoneId != null && zoneId > 0
        ? Uri.parse(_u('$module/summary?zone_id=$zoneId'))
        : Uri.parse(_u('$module/summary'));

    final res = await _client.get(uri, headers: _headers);

    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw Exception('Summary failed (${res.statusCode}) ${res.body}');
    }

    final decoded = jsonDecode(res.body);
    return (decoded is Map<String, dynamic>) ? decoded : <String, dynamic>{};
  }

  /// POST my-work/{id}/start
  Future<void> startTask(int taskId) async {
    final uri = Uri.parse(_u('$module/$taskId/start'));
    final res = await _client.post(uri, headers: _headers);

    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw Exception('Start failed (${res.statusCode}) ${res.body}');
    }
  }

  /// POST my-work/{id}/complete
  Future<void> completeTask({
    required int taskId,
    required bool delivered,
    required double cashCollected,
    String? reason,
  }) async {
    final uri = Uri.parse(_u('$module/$taskId/complete'));
    final body = jsonEncode({
      'delivered': delivered,
      'cash_collected': cashCollected,
      'reason': reason,
    });

    final res = await _client.post(uri, headers: _headers, body: body);

    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw Exception('Complete failed (${res.statusCode}) ${res.body}');
    }
  }

  /// GET me
  Future<String?> fetchRoleSlug() async {
    final uri = Uri.parse(_u('me'));
    debugPrint('ME URL => $uri');

    final res = await _client.get(uri, headers: _headers);

    if (res.statusCode != 200) return null;

    final data = jsonDecode(res.body);
    if (data['role'] != null) return data['role'];
    if (data['roles'] is List && data['roles'].isNotEmpty) {
      return data['roles'][0];
    }
    return null;
  }

  /// GET /api/me  (full object)
  Future<Map<String, dynamic>> fetchMe() async {
    final uri = Uri.parse(_u('me'));
    debugPrint('ME URL => $uri');

    final res = await _client.get(uri, headers: _headers);

    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw Exception('Failed to fetch me (${res.statusCode}) ${res.body}');
    }

    final data = jsonDecode(res.body);
    return (data is Map<String, dynamic>) ? data : <String, dynamic>{};
  }

  Future<List<dynamic>> fetchOrders({
    required int subscriptionTypeId,
    String status = 'today',
    String? deliveryDate, // yyyy-mm-dd
  }) async {
    final qp = <String, String>{
      'subscription_type_id': subscriptionTypeId.toString(),
      'status': status,
    };

    if (deliveryDate != null && deliveryDate.trim().isNotEmpty) {
      qp['delivery_date'] = deliveryDate.trim(); // ✅ IMPORTANT (snake_case)
    }

    final uri = Uri.parse(_u('$module/orders')).replace(queryParameters: qp);

    debugPrint('FETCH ORDERS URL => $uri'); // ✅ keep for testing

    final res = await _client.get(uri, headers: _headers);

    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw Exception('Failed to fetch orders (${res.statusCode}) ${res.body}');
    }

    final data = jsonDecode(res.body);
    return (data['data'] as List?) ?? [];
  }

  Future<void> addItemForCustomer({
    required int customerId,
    required int subscriptionTypeId,
    required int productId,
    int? variantId,
    required int qty,
    required String frequencyType,
    required String unit,
  }) async {
    final uri = Uri.parse(_u('$module/add-item'));

    final body = jsonEncode({
      'customer_id': customerId,
      'subscription_type_id': subscriptionTypeId,
      'product_id': productId,
      'variant_id': variantId,
      'qty': qty,
      'frequency_type': frequencyType,
      'unit': unit,
    });

    final res = await _client.post(uri, headers: _headers, body: body);

    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw Exception('Add item failed (${res.statusCode}) ${res.body}');
    }
  }

  /// GET my-work/add-item-options
  Future<Map<String, dynamic>> fetchAddItemOptions({
    required int customerId,
    required int subscriptionTypeId,
    String? subtypeSlug, // ✅ ADD
  }) async {
    final extra = (subtypeSlug != null && subtypeSlug.isNotEmpty)
        ? '&subtype_slug=$subtypeSlug'
        : '';

    final uri = Uri.parse(
      _u(
        '$module/add-item-options'
        '?customer_id=$customerId'
        '&subscription_type_id=$subscriptionTypeId'
        '$extra',
      ),
    );

    final res = await _client.get(uri, headers: _headers);

    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw Exception(
        'Add-item options failed (${res.statusCode}) ${res.body}',
      );
    }

    final data = jsonDecode(res.body);
    return (data is Map<String, dynamic>) ? data : <String, dynamic>{};
  }

  /// POST my-work/item/update-qty
  Future<void> updateItemQty({
    required int draftOrderItemId,
    required int qty,
  }) async {
    final uri = Uri.parse(_u('$module/item/update-qty'));

    final body = jsonEncode({
      'draft_order_item_id': draftOrderItemId,
      'qty': qty,
    });

    final res = await _client.post(uri, headers: _headers, body: body);

    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw Exception('Update qty failed (${res.statusCode}) ${res.body}');
    }
  }

  /// POST {module}/create-order
  /// - my-work: needs customer_id + subscription_type_id
  /// - my-supplies: needs change_request_id (SCR id)
  Future<Map<String, dynamic>> createOrder({
    int? customerId,
    int? subscriptionTypeId,
    int? changeRequestId, // ✅ for my-supplies
    int? draftOrderId,
    int? zoneId,
    required String deliveryDate, // ✅ ADD THIS
    required List<Map<String, dynamic>> items,
  }) async {
    final uri = Uri.parse(_u('$module/create-order'));

    final payload = <String, dynamic>{
      'items': items,
      'delivery_date': deliveryDate, // ✅ ADD THIS
      if (draftOrderId != null) 'draft_order_id': draftOrderId,
      if (zoneId != null) 'zone_id': zoneId,
    };

    if (module == 'my-supplies') {
      // ✅ Vendor flow
      // If SCR id is available, send it. Else fallback to customer + subscriptionType.
      if (changeRequestId != null && changeRequestId > 0) {
        payload['change_request_id'] = changeRequestId;
      } else {
        if (customerId == null || customerId <= 0) {
          throw Exception('customerId is required for my-supplies (fallback)');
        }
        if (subscriptionTypeId == null || subscriptionTypeId <= 0) {
          throw Exception(
            'subscriptionTypeId is required for my-supplies (fallback)',
          );
        }
        payload['customer_id'] = customerId;
        payload['subscription_type_id'] = subscriptionTypeId;
      }
    } else {
      // ✅ Delivery boy flow (my-work)
      if (customerId == null || customerId <= 0) {
        throw Exception('customerId is required for my-work');
      }
      if (subscriptionTypeId == null || subscriptionTypeId <= 0) {
        throw Exception('subscriptionTypeId is required for my-work');
      }
      payload['customer_id'] = customerId;
      payload['subscription_type_id'] = subscriptionTypeId;
    }

    final body = jsonEncode(payload);

    final res = await _client.post(uri, headers: _headers, body: body);

    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw Exception('Create order failed (${res.statusCode}) ${res.body}');
    }

    final decoded = jsonDecode(res.body);
    return (decoded is Map<String, dynamic>) ? decoded : <String, dynamic>{};
  }

  /// GET my-work/add-item-products
  Future<List<dynamic>> fetchAddItemProducts({
    required int subscriptionTypeId,
  }) async {
    final uri = Uri.parse(
      _u('$module/add-item-products?subscription_type_id=$subscriptionTypeId'),
    );

    final res = await _client.get(uri, headers: _headers);

    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw Exception(
        'Add-item products failed (${res.statusCode}) ${res.body}',
      );
    }

    final data = jsonDecode(res.body);
    return (data['data'] as List?) ?? [];
  }

  Future<List<Map<String, dynamic>>> fetchMyWorkSubscriptionTypes() async {
    final uri = Uri.parse(_u('$module/subscription-types'));
    final res = await _client.get(uri, headers: _headers);

    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw Exception(
        'subscription-types failed: ${res.statusCode} ${res.body}',
      );
    }

    final decoded = jsonDecode(res.body) as Map<String, dynamic>;
    final data = (decoded['data'] is List) ? (decoded['data'] as List) : [];
    return data.map((e) => Map<String, dynamic>.from(e as Map)).toList();
  }

  /// POST disputes (raise a dispute)
  Future<void> raiseDispute({
    required int subscriptionItemId,
    required int expectedProductId,
    int? expectedVariantId,
    required double expectedQty,
    required String disputeType,

    // ✅ NEW
    List<Map<String, dynamic>>? deliveredItems, // [{p_id, v_id, qty}]
    double? deliveredQty,

    String? notes,
    String? disputeDate, // YYYY-MM-DD
  }) async {
    final uri = Uri.parse(_u('subscriptions/raise-dispute'));

    final payload = <String, dynamic>{
      'subscription_item_id': subscriptionItemId,

      'expected_product_id': expectedProductId,
      if (expectedVariantId != null) 'expected_variant_id': expectedVariantId,
      'expected_qty': expectedQty,

      'dispute_type': disputeType,

      // ✅ wrong product -> delivered_items array
      if (deliveredItems != null && deliveredItems.isNotEmpty)
        'delivered_items': deliveredItems,

      // ✅ quantity mismatch -> delivered_qty
      if (deliveredQty != null) 'delivered_qty': deliveredQty,

      if (notes != null && notes.trim().isNotEmpty) 'notes': notes.trim(),
      if (disputeDate != null) 'dispute_date': disputeDate,
    };

    final res = await _client.post(
      uri,
      headers: _headers,
      body: jsonEncode(payload),
    );

    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw Exception('Raise dispute failed (${res.statusCode}) ${res.body}');
    }
  }

  Future<List<dynamic>> fetchProductsForSubType({
    required String subTypeId,
  }) async {
    final uri = Uri.parse(_u('products/$subTypeId'));
    final res = await _client.get(uri, headers: _headers);

    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw Exception('Products failed (${res.statusCode}) ${res.body}');
    }

    final decoded = jsonDecode(res.body);
    if (decoded is Map && decoded['data'] is List) {
      return decoded['data'] as List;
    }
    return [];
  }

  Future<List<dynamic>> fetchAllProducts() async {
    final uri = Uri.parse(
      _u('$module/all-products'),
    ); // change if your route differs
    final res = await _client.get(uri, headers: _headers);

    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw Exception('All products failed (${res.statusCode}) ${res.body}');
    }

    final decoded = jsonDecode(res.body);

    if (decoded is Map && decoded['data'] is List)
      return decoded['data'] as List;
    if (decoded is List) return decoded;
    return [];
  }

  Future<List<dynamic>> fetchCustomerSubscriptions({
    required int customerId,
    String tab = 'all',
  }) async {
    final uri = Uri.parse(_u('operator/customer-subscriptions')).replace(
      queryParameters: {
        'customer_id': customerId.toString(),
        'tab': tab, // all / active / paused / cancelled
      },
    );

    final res = await _client.get(uri, headers: _headers);

    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw Exception(
        'Customer subscriptions failed (${res.statusCode}) ${res.body}',
      );
    }

    final decoded = jsonDecode(res.body);

    if (decoded is Map && decoded['data'] is List) {
      return decoded['data'] as List;
    }

    if (decoded is List) return decoded;

    return [];
  }
}
