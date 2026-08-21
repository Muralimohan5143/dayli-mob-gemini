import 'package:geolocator/geolocator.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'dart:convert';
import 'service_dashboard.dart';
import '../config/api_config.dart';

// Put this near your imports or in lib/config/api_config.dart
// const kApiBase = String.fromEnvironment(
//   'API_BASE',
//   defaultValue: 'http://localhost:8000/api', // web on same PC
// );

class SelectZoneScreen extends StatefulWidget {
  final double latitude;
  final double longitude;
  final String mobileNumber;
  final String authToken;

  const SelectZoneScreen({
    super.key,
    required this.latitude,
    required this.longitude,
    required this.mobileNumber,
    required this.authToken,
  });

  @override
  State<SelectZoneScreen> createState() => _SelectZoneScreenState();
}

class _SelectZoneScreenState extends State<SelectZoneScreen> {
  final TextEditingController _pincodeController = TextEditingController();
  bool isLoading = false;

  // ✅ Allowed zone coordinates
  final List<Map<String, double>> allowedZones = [
    {'lat': 15.828126, 'lon': 78.036364}, // Kurnool Checkpost
    {'lat': 22.187, 'lon': 84.8536}, // Kupari Checkpost
  ];

  // 🔹 Function to check pincode via API
  Future<void> checkPincode() async {
    final pincode = _pincodeController.text.trim();

    if (!RegExp(r'^\d{6}$').hasMatch(pincode)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Enter a valid 6-digit pincode')),
      );
      return;
    }

    setState(() => isLoading = true);

    try {
      final uri = Uri.parse('$kApiBase/check-pincode/$pincode');
      final res = await http.get(Uri.parse('$kApiBase/check-pincode/$pincode'));

      if (res.statusCode != 200) {
        throw Exception('HTTP ${res.statusCode}');
      }

      final data = json.decode(res.body) as Map<String, dynamic>;

      if (data['status'] == true) {
        if (!mounted) return;
        Navigator.pushReplacement(
          context,
          MaterialPageRoute(
            builder: (_) => ServiceDashboard(
              latitude: widget.latitude,
              longitude: widget.longitude,
              mobileNumber: widget.mobileNumber,
              authToken: widget.authToken,
            ),
          ),
        );
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(data['message'] ?? 'Service not available')),
        );
      }
    } catch (e) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Error checking pincode: $e')));
    } finally {
      if (mounted) setState(() => isLoading = false);
    }
  }

  // 🔹 Function to get current location
  Future<Position> _determinePosition() async {
    bool serviceEnabled;
    LocationPermission permission;

    serviceEnabled = await Geolocator.isLocationServiceEnabled();
    if (!serviceEnabled) {
      throw Exception("Location services are disabled.");
    }

    permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
      if (permission == LocationPermission.denied) {
        throw Exception("Location permissions are denied");
      }
    }

    if (permission == LocationPermission.deniedForever) {
      throw Exception("Location permissions are permanently denied.");
    }

    return await Geolocator.getCurrentPosition(
      desiredAccuracy: LocationAccuracy.high,
    );
  }

  // ✅ Function to check if location is allowed
  bool _isInAllowedZone(double lat, double lon) {
    const double radius = 5000; // 5 km radius allowed
    for (var zone in allowedZones) {
      final distance = Geolocator.distanceBetween(
        lat,
        lon,
        zone['lat']!,
        zone['lon']!,
      );
      if (distance <= radius) return true;
    }
    return false;
  }

  // 🔹 Handle current location button
  Future<void> _useCurrentLocation() async {
    try {
      Position position = await _determinePosition();
      double lat = position.latitude;
      double lon = position.longitude;

      if (_isInAllowedZone(lat, lon)) {
        // ✅ Within service zone
        Navigator.pushReplacement(
          context,
          MaterialPageRoute(
            builder: (context) => ServiceDashboard(
              latitude: lat,
              longitude: lon,
              mobileNumber: widget.mobileNumber,
              authToken: widget.authToken,
            ),
          ),
        );
      } else {
        // ❌ Not in allowed zone
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text("🚫 Our service is not available in this area."),
            backgroundColor: Colors.redAccent,
          ),
        );
      }
    } catch (e) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text("Error: $e")));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 24),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const Text(
                        "Select Your Zone",
                        style: TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 30),

                      // Pincode input
                      TextField(
                        controller: _pincodeController,
                        decoration: InputDecoration(
                          labelText: "Enter Pincode",
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(8),
                          ),
                        ),
                        keyboardType: TextInputType.number,
                      ),
                      const SizedBox(height: 15),

                      // Continue with Pincode button
                      SizedBox(
                        width: double.infinity,
                        height: 50,
                        child: ElevatedButton(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: Colors.blue,
                          ),
                          onPressed: isLoading ? null : checkPincode,
                          child: isLoading
                              ? const CircularProgressIndicator(
                                  color: Colors.white,
                                )
                              : const Text(
                                  "CONTINUE WITH PINCODE",
                                  style: TextStyle(color: Colors.white),
                                ),
                        ),
                      ),

                      const SizedBox(height: 20),

                      // OR Divider
                      const Row(
                        children: [
                          Expanded(child: Divider()),
                          Padding(
                            padding: EdgeInsets.symmetric(horizontal: 8.0),
                            child: Text("or"),
                          ),
                          Expanded(child: Divider()),
                        ],
                      ),
                      const SizedBox(height: 20),

                      // Use Current Location Button
                      SizedBox(
                        width: double.infinity,
                        height: 45,
                        child: OutlinedButton(
                          onPressed: _useCurrentLocation,
                          child: const Text("USE CURRENT LOCATION"),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),

            // Bottom Buttons
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  OutlinedButton(
                    onPressed: () {
                      Navigator.pop(context);
                    },
                    child: const Text("< BACK"),
                  ),
                  ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.orange,
                    ),
                    onPressed: () {
                      if (_isInAllowedZone(widget.latitude, widget.longitude)) {
                        Navigator.pushReplacement(
                          context,
                          MaterialPageRoute(
                            builder: (context) => ServiceDashboard(
                              latitude: widget.latitude,
                              longitude: widget.longitude,
                              mobileNumber: widget.mobileNumber,
                              authToken: widget.authToken,
                            ),
                          ),
                        );
                      } else {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text(
                              "🚫 Our service is not available in this area.",
                            ),
                            backgroundColor: Colors.redAccent,
                          ),
                        );
                      }
                    },
                    child: const Text("CONTINUE >"),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
