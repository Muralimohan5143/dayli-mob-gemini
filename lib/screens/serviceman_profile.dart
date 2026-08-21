import 'dart:io';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:geolocator/geolocator.dart';
import 'package:geocoding/geocoding.dart';
import 'service_dashboard.dart';
import 'dashboard_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'dart:convert';
import 'package:http/http.dart' as http;
import '../config/api_config.dart';

class ServiceManProfile extends StatefulWidget {
  const ServiceManProfile({
    super.key,
    this.category,
    this.userType,
    required this.latitude,
    required this.longitude,
    required this.mobileNumber,
    required this.authToken,
    this.initialName = '',
    this.initialEmail = '',
    this.initialGender = '',
    this.initialAddress = '',
    this.isNewServiceSignup = false,
  });
  final String authToken;

  final String? category;
  final String? userType;

  final double latitude;
  final double longitude;

  final String mobileNumber;

  // Existing DB values received from OTP API
  final String initialName;
  final String initialEmail;
  final String initialGender;
  final String initialAddress;
  final bool isNewServiceSignup;

  @override
  State<ServiceManProfile> createState() => _ServiceManProfileState();
}

class _ServiceManProfileState extends State<ServiceManProfile> {
  final _formKey = GlobalKey<FormState>();

  // Controllers
  final TextEditingController fullNameController = TextEditingController();
  final TextEditingController emailController = TextEditingController();
  final TextEditingController mobileController = TextEditingController();
  final TextEditingController addressController = TextEditingController();

  String? gender;
  String? currentLocationReadable;
  File? profileImage;

  // Store latest lat/long
  double? savedLat;
  double? savedLong;

  @override
  void initState() {
    super.initState();

    // Existing DB values
    mobileController.text = widget.mobileNumber;
    fullNameController.text = widget.initialName.trim();
    emailController.text = widget.initialEmail.trim();
    addressController.text = widget.initialAddress.trim();

    // Normalise backend gender value
    final rawGender = widget.initialGender.trim().toLowerCase();

    if (rawGender == 'male') {
      gender = 'Male';
    } else if (rawGender == 'female') {
      gender = 'Female';
    } else if (rawGender == 'other') {
      gender = 'Other';
    }

    // Store valid coordinates only
    if (widget.latitude != 0.0 && widget.longitude != 0.0) {
      savedLat = widget.latitude;
      savedLong = widget.longitude;

      // Existing address already available, so don't overwrite it.
      if (widget.initialAddress.trim().isEmpty) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          _reverseGeocode(savedLat!, savedLong!);
        });
      }
    }

    if (widget.initialAddress.trim().isNotEmpty) {
      currentLocationReadable = null;
    }
  }

  // ---------------- Image picker ----------------
  Future<void> _pickImage() async {
    try {
      final XFile? picked = await ImagePicker().pickImage(
        source: ImageSource.gallery,
      );
      if (picked != null) {
        setState(() => profileImage = File(picked.path));
      }
    } catch (e) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text("Failed to pick image: $e")));
    }
  }

  // ---------------- Reverse Geocoding ----------------
  Future<void> _reverseGeocode(double lat, double lng) async {
    try {
      final placemarks = await placemarkFromCoordinates(lat, lng);
      if (placemarks.isNotEmpty) {
        final p = placemarks.first;
        final fullAddress = [
          p.street,
          p.subLocality,
          p.locality,
          p.administrativeArea,
          p.postalCode,
          p.country,
        ].where((e) => (e != null && e.trim().isNotEmpty)).join(", ");

        setState(() {
          currentLocationReadable = fullAddress;
          addressController.text = fullAddress; // auto-fill
        });
      }
    } catch (e) {
      setState(() {
        currentLocationReadable = "Reverse geocoding failed: $e";
      });
    }
  }

  // ---------------- Get Location ----------------
  Future<void> _getLocation() async {
    final serviceEnabled = await Geolocator.isLocationServiceEnabled();
    if (!serviceEnabled) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("Please enable Location Services.")),
      );
      await Geolocator.openLocationSettings();
      return;
    }

    LocationPermission permission = await Geolocator.checkPermission();

    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
      if (permission == LocationPermission.denied) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text("Location permission denied.")),
        );
        return;
      }
    }

    if (permission == LocationPermission.deniedForever) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            "Location permission permanently denied. Please enable in App Settings.",
          ),
        ),
      );
      await Geolocator.openAppSettings();
      return;
    }

    Position pos = await Geolocator.getCurrentPosition(
      desiredAccuracy: LocationAccuracy.high,
    );

    setState(() {
      savedLat = pos.latitude;
      savedLong = pos.longitude;
    });

    _reverseGeocode(savedLat!, savedLong!);
  }

  // ---------------- Save/Next ----------------
  bool _saving = false;

  Future<void> _onSave() async {
    if (!_formKey.currentState!.validate()) return;
    if (_saving) return;

    setState(() => _saving = true);

    try {
      final url = Uri.parse("$kApiBase/profile/service");

      final res = await http.post(
        url,
        headers: {
          "Accept": "application/json",
          "Content-Type": "application/json",
          "Authorization": "Bearer ${widget.authToken}",
        },
        body: jsonEncode({
          "full_name": fullNameController.text.trim(),
          "email": emailController.text.trim().isEmpty
              ? null
              : emailController.text.trim(),
          "gender": gender,

          "address": addressController.text.trim(),
          "latitude": savedLat ?? widget.latitude,
          "longitude": savedLong ?? widget.longitude,
        }),
      );

      if (res.statusCode == 200) {
        final prefs = await SharedPreferences.getInstance();

        if (!mounted) return;

        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text("Profile saved successfully ✅")),
        );

        /*
  |--------------------------------------------------------------------------
  | NEW SERVICE SIGNUP
  |--------------------------------------------------------------------------
  |
  | User does not yet have vendor/workman role.
  | After basic profile, show Vendor / Workman selection.
  |
  */

        if (widget.isNewServiceSignup) {
          await prefs.setString('app_mode', 'service_onboarding');

          Navigator.pushAndRemoveUntil(
            context,
            MaterialPageRoute(
              builder: (_) => ServiceDashboard(
                latitude: savedLat ?? widget.latitude,
                longitude: savedLong ?? widget.longitude,
                mobileNumber: widget.mobileNumber,
                authToken: widget.authToken,
              ),
            ),
            (route) => false,
          );

          return;
        }

        /*
  |--------------------------------------------------------------------------
  | EXISTING VENDOR / WORKMAN
  |--------------------------------------------------------------------------
  |
  | Existing service user completed missing profile details.
  | Open My Jobs directly.
  |
  */

        final role = (widget.userType ?? '').trim().toLowerCase();

        await prefs.setString('user_role', role);

        if (role.startsWith('workman')) {
          await prefs.setString('app_mode', 'delivery');
        } else if (role.startsWith('vendor')) {
          await prefs.setString('app_mode', 'vendor');
        }

        Navigator.pushAndRemoveUntil(
          context,
          MaterialPageRoute(
            builder: (_) => MainDashboardShell(
              apiBaseUrl: kApiBase,
              authToken: widget.authToken,
              mobileNumber: widget.mobileNumber,
            ),
          ),
          (route) => false,
        );
      } else {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text("Save failed: ${res.body}")));
      }
    } catch (e) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text("Save error: $e")));
    } finally {
      setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final orangeBg = Colors.orange.shade50;

    return Scaffold(
      appBar: AppBar(
        title: const Text("ServiceMan Profile"),
        backgroundColor: Colors.deepOrange,
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (widget.userType != null || widget.category != null) ...[
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    if (widget.userType != null)
                      Chip(
                        label: Text("Type: ${widget.userType}"),
                        backgroundColor: orangeBg,
                      ),
                    if (widget.category != null)
                      Chip(
                        label: Text("Category: ${widget.category}"),
                        backgroundColor: orangeBg,
                      ),
                  ],
                ),
                const SizedBox(height: 12),
              ],

              // Profile photo
              Center(
                child: Stack(
                  children: [
                    CircleAvatar(
                      radius: 60,
                      backgroundColor: Colors.orange.shade200,
                      backgroundImage: profileImage != null
                          ? FileImage(profileImage!)
                          : null,
                      child: profileImage == null
                          ? const Icon(
                              Icons.person,
                              size: 60,
                              color: Colors.white,
                            )
                          : null,
                    ),
                    Positioned(
                      right: 0,
                      bottom: 0,
                      child: InkWell(
                        onTap: _pickImage,
                        child: const CircleAvatar(
                          radius: 20,
                          backgroundColor: Colors.deepOrange,
                          child: Icon(
                            Icons.camera_alt,
                            color: Colors.white,
                            size: 20,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),

              // Full Name
              TextFormField(
                controller: fullNameController,
                decoration: _decoration("Full Name"),
                validator: (v) =>
                    (v == null || v.trim().isEmpty) ? "Enter full name" : null,
              ),
              const SizedBox(height: 12),

              // Email
              TextFormField(
                controller: emailController,
                decoration: _decoration("Email"),
                keyboardType: TextInputType.emailAddress,
                validator: (v) {
                  if (v == null || v.trim().isEmpty) {
                    return "Enter email";
                  }
                  final regex = RegExp(r'^[^@]+@[^@]+\.[^@]+');
                  if (!regex.hasMatch(v.trim())) {
                    return "Enter valid email";
                  }
                  return null;
                },
              ),
              const SizedBox(height: 12),

              // Gender
              DropdownButtonFormField<String>(
                value: gender,
                decoration: _decoration("Gender"),
                items: const ["Male", "Female", "Other"]
                    .map((g) => DropdownMenuItem(value: g, child: Text(g)))
                    .toList(),
                onChanged: (v) => setState(() => gender = v),
                validator: (v) => v == null ? "Select gender" : null,
              ),
              const SizedBox(height: 12),

              // Mobile (read-only)
              TextFormField(
                controller: mobileController,
                readOnly: true,
                decoration: _decoration("Mobile Number"),
                keyboardType: TextInputType.phone,
              ),
              const SizedBox(height: 12),

              // Address with "Use My Location"
              TextFormField(
                controller: addressController,
                maxLines: 2,
                decoration: _decoration("Address").copyWith(
                  suffixIcon: TextButton.icon(
                    onPressed: _getLocation,
                    icon: const Icon(
                      Icons.my_location,
                      color: Colors.deepOrange,
                      size: 20,
                    ),
                    label: const Text(
                      "Use My Location",
                      style: TextStyle(
                        color: Colors.deepOrange,
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ),
                validator: (v) =>
                    (v == null || v.trim().isEmpty) ? "Enter address" : null,
              ),

              if (currentLocationReadable != null) ...[
                const SizedBox(height: 8),
                Text(
                  currentLocationReadable!,
                  style: const TextStyle(fontSize: 13, color: Colors.black87),
                ),
              ],

              const SizedBox(height: 20),

              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  onPressed: _onSave,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.deepOrange,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  child: const Text(
                    "Next",
                    style: TextStyle(color: Colors.white, fontSize: 16),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  InputDecoration _decoration(String label) {
    return InputDecoration(
      labelText: label,
      filled: true,
      fillColor: Colors.orange.shade50,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
      focusedBorder: OutlineInputBorder(
        borderSide: const BorderSide(color: Colors.deepOrange, width: 1.4),
        borderRadius: BorderRadius.circular(12),
      ),
    );
  }
}
