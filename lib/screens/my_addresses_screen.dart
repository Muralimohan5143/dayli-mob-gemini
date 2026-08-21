import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../config/api_config.dart';

class MyAddressesScreen extends StatefulWidget {
  final bool subscriptionSelectionMode;

  const MyAddressesScreen({super.key, this.subscriptionSelectionMode = false});

  @override
  State<MyAddressesScreen> createState() => _MyAddressesScreenState();
}

class _MyAddressesScreenState extends State<MyAddressesScreen> {
  bool _loading = true;
  String? _error;
  List<Map<String, dynamic>> _addresses = [];
  Map<String, dynamic>? _selectedAddress;

  String _userName = '';
  String _userPhone = '';

  @override
  void initState() {
    super.initState();
    _loadAddresses();
  }

  Future<Map<String, String>> _headers() async {
    final prefs = await SharedPreferences.getInstance();
    final token = prefs.getString('auth_token');

    return {
      'Accept': 'application/json',
      'Content-Type': 'application/json',
      if (token != null && token.isNotEmpty) 'Authorization': 'Bearer $token',
    };
  }

  Future<void> _loadAddresses() async {
    if (mounted) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }

    try {
      final response = await http.get(
        Uri.parse('$kApiBase/mobile/addresses'),
        headers: await _headers(),
      );

      if (response.statusCode != 200) {
        throw Exception('Failed to load addresses (${response.statusCode})');
      }

      final decoded = jsonDecode(response.body);

      final user = decoded['user'];

      _userName = user?['name']?.toString() ?? '';
      _userPhone = user?['phone']?.toString() ?? '';
      final rawList = decoded['addresses'];

      final addresses = rawList is List
          ? rawList
                .whereType<Map>()
                .map((item) => Map<String, dynamic>.from(item))
                .toList()
          : <Map<String, dynamic>>[];

      if (!mounted) return;

      Map<String, dynamic>? defaultAddress;

      for (final address in addresses) {
        final isDefault =
            address['is_default'] == true ||
            address['is_default'] == 1 ||
            address['is_default'] == '1';

        if (isDefault) {
          defaultAddress = address;
          break;
        }
      }

      defaultAddress ??= addresses.isNotEmpty ? addresses.first : null;

      setState(() {
        _addresses = addresses;

        if (widget.subscriptionSelectionMode) {
          final selectedId = _selectedAddress?['id'];

          if (selectedId != null) {
            for (final address in addresses) {
              if (address['id'].toString() == selectedId.toString()) {
                _selectedAddress = address;
                break;
              }
            }
          } else {
            _selectedAddress = defaultAddress;
          }
        }

        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;

      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  Future<void> _openAddressForm({Map<String, dynamic>? address}) async {
    final saved = await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (_) => AddressFormScreen(address: address)),
    );

    if (saved == true) {
      await _loadAddresses();
    }
  }

  Future<void> _makeDefault(Map<String, dynamic> address) async {
    final id = address['id'];
    if (id == null) return;

    try {
      final response = await http.post(
        Uri.parse('$kApiBase/mobile/addresses/$id/default'),
        headers: await _headers(),
      );

      if (response.statusCode != 200) {
        throw Exception('Unable to set default address');
      }

      await _loadAddresses();

      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Default address updated')));
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(e.toString())));
    }
  }

  Future<void> _deleteAddress(Map<String, dynamic> address) async {
    final id = address['id'];
    if (id == null) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: const Text('Delete address'),
          content: const Text('Are you sure you want to delete this address?'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Cancel'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('Delete', style: TextStyle(color: Colors.red)),
            ),
          ],
        );
      },
    );

    if (confirmed != true) return;

    try {
      final response = await http.delete(
        Uri.parse('$kApiBase/mobile/addresses/$id'),
        headers: await _headers(),
      );

      if (response.statusCode != 200) {
        throw Exception('Unable to delete address');
      }

      await _loadAddresses();

      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Address deleted')));
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(e.toString())));
    }
  }

  String _fullAddress(Map<String, dynamic> address) {
    final parts = <String>[
      address['line1']?.toString() ?? '',
      address['line2']?.toString() ?? '',
      address['nagar']?.toString() ?? '',
      address['city']?.toString() ?? '',
      address['state']?.toString() ?? '',
      address['pincode']?.toString() ?? '',
    ].where((value) => value.trim().isNotEmpty).toList();

    return parts.join(', ');
  }

  String finalAddressPhone(Map<String, dynamic> address) {
    final phone = (address['receiver_phone'] ?? '').toString().trim();

    if (phone.isEmpty) return '';

    return phone.startsWith('+91') ? phone : '+91 $phone';
  }

  Widget _buildAddressCard(Map<String, dynamic> address) {
    final isDefault =
        address['is_default'] == true ||
        address['is_default'] == 1 ||
        address['is_default'] == '1';

    final label = (address['label'] ?? 'Home').toString();

    final isSelected =
        widget.subscriptionSelectionMode &&
        _selectedAddress?['id'].toString() == address['id'].toString();

    return InkWell(
      onTap: widget.subscriptionSelectionMode
          ? () {
              setState(() {
                _selectedAddress = address;
              });
            }
          : null,
      borderRadius: BorderRadius.circular(18),
      child: Card(
        margin: const EdgeInsets.only(bottom: 14),
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(
            color: isSelected
                ? Colors.deepOrange
                : isDefault
                ? Colors.orange
                : Colors.grey.shade300,
            width: isSelected || isDefault ? 1.5 : 1,
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 10, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  if (widget.subscriptionSelectionMode)
                    Radio<String>(
                      value: address['id'].toString(),
                      groupValue: _selectedAddress?['id'].toString(),
                      activeColor: Colors.deepOrange,
                      onChanged: (_) {
                        setState(() {
                          _selectedAddress = address;
                        });
                      },
                    )
                  else
                    Icon(
                      label == 'Work'
                          ? Icons.work_outline
                          : Icons.home_outlined,
                      color: Colors.orange,
                    ),

                  const SizedBox(width: 10),

                  Expanded(
                    child: Text(
                      label,
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),

                  if (isDefault)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.green.shade50,
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.check_circle,
                            size: 14,
                            color: Colors.green,
                          ),
                          SizedBox(width: 4),
                          Text(
                            'Default',
                            style: TextStyle(
                              color: Colors.green,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),

              const SizedBox(height: 18),

              Text(
                (address['receiver_name'] ?? '').toString().trim().isNotEmpty
                    ? address['receiver_name'].toString()
                    : _userName,
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                ),
              ),

              if (finalAddressPhone(address).isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(
                  finalAddressPhone(address),
                  style: TextStyle(
                    fontSize: 14,
                    height: 1,
                    color: Colors.grey.shade700,
                  ),
                ),
                const SizedBox(height: 2),
              ],

              Text(
                address['line1']?.toString() ?? '',
                style: const TextStyle(fontSize: 16),
              ),

              if ((address['line2'] ?? '').toString().trim().isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 3),
                  child: Text(
                    address['line2'].toString(),
                    style: const TextStyle(fontSize: 16),
                  ),
                ),

              if ((address['nagar'] ?? '').toString().trim().isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 3),
                  child: Text(
                    address['nagar'].toString(),
                    style: const TextStyle(fontSize: 16),
                  ),
                ),

              Padding(
                padding: const EdgeInsets.only(top: 3),
                child: Text(
                  [address['city'], address['pincode']]
                      .where(
                        (value) =>
                            value != null && value.toString().trim().isNotEmpty,
                      )
                      .join(' - '),
                  style: const TextStyle(fontSize: 16),
                ),
              ),

              if ((address['state'] ?? '').toString().trim().isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 3),
                  child: Text(
                    address['state'].toString(),
                    style: const TextStyle(fontSize: 16),
                  ),
                ),

              if (!widget.subscriptionSelectionMode) ...[
                const SizedBox(height: 12),
                const Divider(),
                const SizedBox(height: 12),

                Row(
                  children: [
                    Expanded(
                      child: InkWell(
                        onTap: () => _openAddressForm(address: address),
                        child: const Row(
                          children: [
                            Icon(
                              Icons.edit_outlined,
                              color: Colors.brown,
                              size: 20,
                            ),
                            SizedBox(width: 6),
                            Text('Edit', style: TextStyle(fontSize: 16)),
                          ],
                        ),
                      ),
                    ),

                    Expanded(
                      child: InkWell(
                        onTap: () => _deleteAddress(address),
                        child: const Row(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            Icon(
                              Icons.delete_outline,
                              color: Colors.red,
                              size: 20,
                            ),
                            SizedBox(width: 6),
                            Text(
                              'Delete',
                              style: TextStyle(color: Colors.red, fontSize: 16),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildBody() {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }

    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.error_outline,
                size: 46,
                color: Colors.redAccent,
              ),
              const SizedBox(height: 12),
              Text(_error!, textAlign: TextAlign.center),
              const SizedBox(height: 16),
              ElevatedButton(
                onPressed: _loadAddresses,
                child: const Text('Retry'),
              ),
            ],
          ),
        ),
      );
    }

    if (_addresses.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.location_on_outlined,
                size: 72,
                color: Colors.orange.shade300,
              ),
              const SizedBox(height: 14),
              const Text(
                'No saved addresses',
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 8),
              Text(
                'Add your delivery address to continue with orders and subscriptions.',
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.grey.shade700, height: 1.4),
              ),
              const SizedBox(height: 20),
              ElevatedButton.icon(
                onPressed: () => _openAddressForm(),
                icon: const Icon(Icons.add_location_alt_outlined),
                label: const Text('Add address'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.orange,
                  foregroundColor: Colors.white,
                ),
              ),
            ],
          ),
        ),
      );
    }

    return RefreshIndicator(
      onRefresh: _loadAddresses,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 100),
        children: [..._addresses.map(_buildAddressCard)],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFFFFBF7),

      appBar: AppBar(
        title: Text(
          widget.subscriptionSelectionMode
              ? 'Select Delivery Address'
              : 'My Addresses',
        ),
        backgroundColor: const Color(0xFFFFFBF7),
        surfaceTintColor: Colors.transparent,
      ),

      body: _buildBody(),

      floatingActionButton: _addresses.isEmpty
          ? null
          : FloatingActionButton.extended(
              onPressed: () => _openAddressForm(),
              backgroundColor: Colors.orange,
              foregroundColor: Colors.white,
              icon: const Icon(Icons.add),
              label: const Text('Add address'),
            ),

      bottomNavigationBar:
          widget.subscriptionSelectionMode && _addresses.isNotEmpty
          ? SafeArea(
              child: Container(
                padding: const EdgeInsets.all(16),
                color: Colors.white,
                child: SizedBox(
                  height: 52,
                  child: ElevatedButton(
                    onPressed: _selectedAddress == null
                        ? null
                        : () {
                            Navigator.pop(context, _selectedAddress);
                          },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.orange,
                      foregroundColor: Colors.white,
                      disabledBackgroundColor: Colors.grey.shade300,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    child: const Text(
                      'Save Subscription',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
              ),
            )
          : null,
    );
  }
}

class AddressFormScreen extends StatefulWidget {
  final Map<String, dynamic>? address;

  const AddressFormScreen({super.key, this.address});

  bool get isEditing => address != null;

  @override
  State<AddressFormScreen> createState() => _AddressFormScreenState();
}

class _AddressFormScreenState extends State<AddressFormScreen> {
  final _formKey = GlobalKey<FormState>();

  late final TextEditingController _labelController;
  late final TextEditingController _receiverNameController;
  late final TextEditingController _receiverPhoneController;
  late final TextEditingController _line1Controller;
  late final TextEditingController _line2Controller;
  late final TextEditingController _nagarController;
  late final TextEditingController _cityController;
  late final TextEditingController _stateController;
  late final TextEditingController _pincodeController;

  double? _lat;
  double? _lng;
  int? _zoneId;

  bool _saving = false;
  bool _locating = false;
  bool _isDefault = false;

  @override
  void initState() {
    super.initState();

    final address = widget.address;

    _labelController = TextEditingController(
      text: address?['label']?.toString() ?? 'Home',
    );
    _receiverNameController = TextEditingController(
      text: address?['receiver_name']?.toString() ?? '',
    );
    _receiverPhoneController = TextEditingController(
      text: address?['receiver_phone']?.toString() ?? '',
    );
    _line1Controller = TextEditingController(
      text: address?['line1']?.toString() ?? '',
    );
    _line2Controller = TextEditingController(
      text: address?['line2']?.toString() ?? '',
    );
    _nagarController = TextEditingController(
      text: address?['nagar']?.toString() ?? '',
    );
    _cityController = TextEditingController(
      text: address?['city']?.toString() ?? '',
    );
    _stateController = TextEditingController(
      text: address?['state']?.toString() ?? 'Andhra Pradesh',
    );
    _pincodeController = TextEditingController(
      text: address?['pincode']?.toString() ?? '',
    );

    _lat = _toDouble(address?['lat']);
    _lng = _toDouble(address?['lng']);
    _zoneId = _toInt(address?['zone_id']);

    _isDefault =
        address?['is_default'] == true ||
        address?['is_default'] == 1 ||
        address?['is_default'] == '1';
  }

  double? _toDouble(dynamic value) {
    if (value == null) return null;
    if (value is num) return value.toDouble();
    return double.tryParse(value.toString());
  }

  int? _toInt(dynamic value) {
    if (value == null) return null;
    if (value is num) return value.toInt();
    return int.tryParse(value.toString());
  }

  @override
  void dispose() {
    _labelController.dispose();
    _receiverNameController.dispose();
    _receiverPhoneController.dispose();
    _line1Controller.dispose();
    _line2Controller.dispose();
    _nagarController.dispose();
    _cityController.dispose();
    _stateController.dispose();
    _pincodeController.dispose();
    super.dispose();
  }

  Future<Map<String, String>> _headers() async {
    final prefs = await SharedPreferences.getInstance();
    final token = prefs.getString('auth_token');

    return {
      'Accept': 'application/json',
      'Content-Type': 'application/json',
      if (token != null && token.isNotEmpty) 'Authorization': 'Bearer $token',
    };
  }

  Future<void> _useCurrentLocation() async {
    setState(() => _locating = true);

    try {
      final serviceEnabled = await Geolocator.isLocationServiceEnabled();

      if (!serviceEnabled) {
        await Geolocator.openLocationSettings();
        throw Exception('Please enable location services');
      }

      var permission = await Geolocator.checkPermission();

      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }

      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        throw Exception('Location permission is required');
      }

      final position = await Geolocator.getCurrentPosition(
        desiredAccuracy: LocationAccuracy.high,
      );

      final response = await http.get(
        Uri.parse(
          '$kApiBase/zone/resolve'
          '?lat=${position.latitude}'
          '&lng=${position.longitude}',
        ),
        headers: const {'Accept': 'application/json'},
      );

      if (response.statusCode != 200) {
        throw Exception('Unable to resolve current location');
      }

      final data = jsonDecode(response.body);

      if (!mounted) return;

      setState(() {
        _lat = position.latitude;
        _lng = position.longitude;
        _zoneId = _toInt(data['zone_id']);

        final city = data['city']?.toString();
        final pincode = data['pincode']?.toString();

        if (city != null && city.isNotEmpty) {
          _cityController.text = city;
        }

        if (pincode != null && pincode.isNotEmpty) {
          _pincodeController.text = pincode;
        }
      });

      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Current location added')));
    } catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(e.toString())));
    } finally {
      if (mounted) {
        setState(() => _locating = false);
      }
    }
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;

    setState(() => _saving = true);

    try {
      final payload = {
        'label': _labelController.text.trim(),
        'receiver_name': _receiverNameController.text.trim(),
        'receiver_phone': _receiverPhoneController.text.trim(),
        'line1': _line1Controller.text.trim(),
        'line2': _line2Controller.text.trim().isEmpty
            ? null
            : _line2Controller.text.trim(),
        'nagar': _nagarController.text.trim().isEmpty
            ? null
            : _nagarController.text.trim(),
        'city': _cityController.text.trim(),
        'state': _stateController.text.trim().isEmpty
            ? null
            : _stateController.text.trim(),
        'pincode': _pincodeController.text.trim().isEmpty
            ? null
            : _pincodeController.text.trim(),
        'lat': _lat,
        'lng': _lng,
        'zone_id': _zoneId,
        'is_default': _isDefault,
      };

      final uri = widget.isEditing
          ? Uri.parse('$kApiBase/mobile/addresses/${widget.address!['id']}')
          : Uri.parse('$kApiBase/mobile/addresses');

      final response = widget.isEditing
          ? await http.put(
              uri,
              headers: await _headers(),
              body: jsonEncode(payload),
            )
          : await http.post(
              uri,
              headers: await _headers(),
              body: jsonEncode(payload),
            );

      if (response.statusCode != 200 && response.statusCode != 201) {
        String message = 'Unable to save address';

        try {
          final decoded = jsonDecode(response.body);

          if (decoded is Map && decoded['message'] != null) {
            message = decoded['message'].toString();
          }

          if (decoded is Map && decoded['errors'] is Map) {
            final errors = decoded['errors'] as Map;
            if (errors.isNotEmpty) {
              final first = errors.values.first;
              if (first is List && first.isNotEmpty) {
                message = first.first.toString();
              }
            }
          }
        } catch (_) {}

        throw Exception(message);
      }

      if (!mounted) return;
      Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(e.toString())));
    } finally {
      if (mounted) {
        setState(() => _saving = false);
      }
    }
  }

  InputDecoration _decoration(String label, {IconData? icon}) {
    return InputDecoration(
      labelText: label,
      prefixIcon: icon == null ? null : Icon(icon),
      filled: true,
      fillColor: Colors.white,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: Colors.grey.shade300),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFFFFBF7),
      appBar: AppBar(
        title: Text(widget.isEditing ? 'Edit Address' : 'Add Address'),
        backgroundColor: const Color(0xFFFFFBF7),
        surfaceTintColor: Colors.transparent,
      ),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 110),
          children: [
            OutlinedButton.icon(
              onPressed: _locating ? null : _useCurrentLocation,
              icon: _locating
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.my_location),
              label: Text(
                _locating ? 'Getting location...' : 'Use current location',
              ),
              style: OutlinedButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: 15),
                foregroundColor: Colors.deepOrange,
                side: const BorderSide(color: Colors.orange),
              ),
            ),
            const SizedBox(height: 18),
            DropdownButtonFormField<String>(
              initialValue:
                  const [
                    'Home',
                    'Work',
                    'Other',
                  ].contains(_labelController.text)
                  ? _labelController.text
                  : 'Other',
              decoration: _decoration(
                'Address type',
                icon: Icons.bookmark_outline,
              ),
              items: const [
                DropdownMenuItem(value: 'Home', child: Text('Home')),
                DropdownMenuItem(value: 'Work', child: Text('Work')),
                DropdownMenuItem(value: 'Other', child: Text('Other')),
              ],
              onChanged: (value) {
                _labelController.text = value ?? 'Home';
              },
            ),
            const SizedBox(height: 14),
            TextFormField(
              controller: _receiverNameController,
              textCapitalization: TextCapitalization.words,
              decoration: _decoration(
                'Receiver name *',
                icon: Icons.person_outline,
              ),
              validator: (value) {
                if (value == null || value.trim().isEmpty) {
                  return 'Enter receiver name';
                }
                return null;
              },
            ),
            const SizedBox(height: 14),
            TextFormField(
              controller: _receiverPhoneController,
              keyboardType: TextInputType.phone,
              maxLength: 15,
              decoration: _decoration(
                'Receiver mobile number *',
                icon: Icons.phone_outlined,
              ).copyWith(counterText: ''),
              validator: (value) {
                final phone = (value ?? '').replaceAll(RegExp(r'[^0-9]'), '');
                if (phone.length < 10) {
                  return 'Enter a valid mobile number';
                }
                return null;
              },
            ),
            const SizedBox(height: 14),
            TextFormField(
              controller: _line1Controller,
              decoration: _decoration(
                'House / Flat / Building *',
                icon: Icons.home_outlined,
              ),
              validator: (value) {
                if (value == null || value.trim().isEmpty) {
                  return 'Enter house, flat or building';
                }
                return null;
              },
            ),
            const SizedBox(height: 14),
            TextFormField(
              controller: _line2Controller,
              decoration: _decoration(
                'Street / Road / Landmark',
                icon: Icons.signpost_outlined,
              ),
            ),
            const SizedBox(height: 14),
            TextFormField(
              controller: _nagarController,
              decoration: _decoration(
                'Area / Nagar',
                icon: Icons.location_city_outlined,
              ),
            ),
            const SizedBox(height: 14),
            TextFormField(
              controller: _cityController,
              decoration: _decoration(
                'City *',
                icon: Icons.location_on_outlined,
              ),
              validator: (value) {
                if (value == null || value.trim().isEmpty) {
                  return 'Enter city';
                }
                return null;
              },
            ),
            const SizedBox(height: 14),
            TextFormField(
              controller: _stateController,
              decoration: _decoration('State', icon: Icons.map_outlined),
            ),
            const SizedBox(height: 14),
            TextFormField(
              controller: _pincodeController,
              keyboardType: TextInputType.number,
              maxLength: 10,
              decoration: _decoration(
                'Pincode',
                icon: Icons.pin_drop_outlined,
              ).copyWith(counterText: ''),
            ),
            const SizedBox(height: 10),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Set as default address'),
              value: _isDefault,
              activeThumbColor: Colors.orange,
              onChanged: (value) {
                setState(() => _isDefault = value);
              },
            ),
            if (_lat != null && _lng != null)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  'Location: ${_lat!.toStringAsFixed(6)}, '
                  '${_lng!.toStringAsFixed(6)}',
                  style: TextStyle(color: Colors.grey.shade600, fontSize: 12),
                ),
              ),
          ],
        ),
      ),
      bottomNavigationBar: SafeArea(
        child: Container(
          padding: const EdgeInsets.all(16),
          color: Colors.white,
          child: SizedBox(
            height: 52,
            child: ElevatedButton(
              onPressed: _saving ? null : _save,
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.orange,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
              child: _saving
                  ? const SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : Text(
                      widget.isEditing ? 'Update Address' : 'Save Address',
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
            ),
          ),
        ),
      ),
    );
  }
}
