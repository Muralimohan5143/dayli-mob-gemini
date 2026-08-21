import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'service_login.dart';

class LocationCheckScreen extends StatefulWidget {
  const LocationCheckScreen({Key? key}) : super(key: key);

  @override
  State<LocationCheckScreen> createState() => _LocationCheckScreenState();
}

class _LocationCheckScreenState extends State<LocationCheckScreen> {
  String status = "Checking location...";

  @override
  void initState() {
    super.initState();
    _checkLocation();
  }

  Future<void> _checkLocation() async {
    // 1️⃣ Check if location service (GPS) is enabled
    bool serviceEnabled = await Geolocator.isLocationServiceEnabled();
    if (!serviceEnabled) {
      setState(() {
        status = "Location is turned OFF. Please enable it.";
      });

      // Open settings screen
      await Geolocator.openLocationSettings();
      return _checkLocation(); // 🔁 Re-check after user comes back
    }

    // 2️⃣ Check location permission
    LocationPermission permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
      if (permission == LocationPermission.denied) {
        setState(() {
          status = "Location permission denied. Please allow it.";
        });
        return;
      }
    }

    if (permission == LocationPermission.deniedForever) {
      setState(() {
        status =
        "Location permission permanently denied. Enable it from app settings.";
      });
      await Geolocator.openAppSettings();
      return;
    }

    // 3️⃣ Get current position
    Position position = await Geolocator.getCurrentPosition(
      desiredAccuracy: LocationAccuracy.high,
    );

    // 4️⃣ Redirect to ServiceLogin with lat/lng
    if (!mounted) return;
    Navigator.pushReplacement(
      context,
      MaterialPageRoute(
        builder: (context) => ServiceLogin(
          latitude: position.latitude,
          longitude: position.longitude,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.orange.shade50,
      body: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const CircularProgressIndicator(color: Colors.deepOrange),
            const SizedBox(height: 20),
            Text(
              status,
              style: const TextStyle(fontSize: 16),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }
}
