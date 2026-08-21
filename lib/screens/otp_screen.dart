import 'dart:async';
import 'dart:math'; // 👈 for random OTP
import 'package:flutter/material.dart';
import 'dashboard_screen.dart';
import 'selectzone.dart';
import 'login_screen.dart';
import 'service_login.dart';
import 'serviceman_profile.dart';
import 'customer_basic_profile.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../config/api_config.dart';
import 'package:geolocator/geolocator.dart';
import 'package:flutter/foundation.dart';
import 'package:fluttertoast/fluttertoast.dart';
import 'service_dashboard.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:device_info_plus/device_info_plus.dart';
import 'package:geocoding/geocoding.dart';

// import '/services/interakt_service.dart';
import 'package:flutter/services.dart'; // for RawKeyboardListener + LogicalKeyboardKey
import 'dart:convert';
import 'package:http/http.dart' as http;

// 🔥 ADD THESE TWO LINES:
// const String kApiBaseUrl = "http://localhost:8000";
// const String kApiBaseUrl = "http://192.168.1.14:8000/api"; // <-- your IP
// const String kApiBaseUrl = "http://192.168.1.14:8000";
// const String kDebugAuthToken =
//     "1|qq0dAjyTr9kokjJTfBETl07aBNoPbioHLfyyXNZq8d708ce1";

// import 'tabs/tab_dashboard.dart';
class OtpScreen extends StatefulWidget {
  final String mobileNumber;
  final String userType; // "Customer" or "Vendor"
  final double? latitude;
  final double? longitude;

  const OtpScreen({
    super.key,
    required this.mobileNumber,
    required this.userType,
    this.latitude,
    this.longitude,
  });

  @override
  State<OtpScreen> createState() => _OtpScreenState();
}

class _OtpScreenState extends State<OtpScreen> {
  final List<TextEditingController> otpControllers = List.generate(
    6,
    (index) => TextEditingController(),
  );
  // One FocusNode per OTP box (used by both RawKeyboardListener & TextField)
  final List<FocusNode> otpFocusNodes = List.generate(
    6,
    (index) => FocusNode(),
  );

  bool _isFillingFromPaste = false; // 👈 add this line

  // Used to ignore onChanged when we change text programmatically
  bool _isProgrammaticChange = false;
  // bool _isFillingFromPaste = false; // 👈 add this

  String generatedOtp = ""; // random OTP holder

  // Timer variables
  int secondsRemaining = 60;
  Timer? timer;
  bool canResend = false;

  bool isOtpComplete = false;
  @override
  void initState() {
    super.initState();
    generateOtp(); // first OTP when screen loads
    startTimer();

    for (var controller in otpControllers) {
      controller.addListener(checkOtpCompletion);
    }
  }

  @override
  void dispose() {
    timer?.cancel();

    for (var controller in otpControllers) {
      controller.dispose();
    }
    for (var node in otpFocusNodes) {
      node.dispose();
    }

    super.dispose();
  }

  // void generateOtp() {
  //   // Generate a random 6-digit OTP
  //   var random = Random();
  //   setState(() {
  //     generatedOtp = (100000 + random.nextInt(900000)).toString();
  //   });
  // }

  String _apiRole() {
    final t = widget.userType.trim().toLowerCase(); // "Customer" / "Vendor"
    if (t == 'vendor') return 'vendor';
    if (t == 'customer') return 'customer';
    // fallback
    return 'customer';
  }

  Future<void> generateOtp() async {
    // Optional: disable button while sending
    // setState(() => isSendingOtp = true);

    // ✅ Ask location at SEND OTP time (Customer only)
    if (widget.userType == "Customer") {
      final ok = await _ensureCustomerLocationReady();
      if (!ok) return; // stop here if location not granted
    }

    // 👇 This becomes: http://192.168.1.14:8000/api/auth/send-otp
    final url = Uri.parse("$kApiBase/auth/send-otp");
    // final url = Uri.parse("$kApiBaseUrl/api/auth/send-otp");

    try {
      final response = await http.post(
        url,
        headers: {
          "Accept": "application/json",
          "Content-Type": "application/json",
        },
        body: jsonEncode({
          "phone": widget.mobileNumber, // ex: "6364168111"
          "role": _apiRole(), // ✅ ADD THIS
        }),
      );

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);

        // for local dev – we get 'otp' from Laravel
        setState(() {
          generatedOtp = (data["otp"] ?? "").toString();
        });

        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text("OTP sent to +91${widget.mobileNumber}")),
        );

        // Start countdown
        startTimer();
      } else if (response.statusCode == 404) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text("Phone not registered:flutter")),
        );
      } else if (response.statusCode == 422) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text("Invalid phone number")));
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text("Failed to send OTP: ${response.body}")),
        );
      }
    } catch (e) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text("Network error: $e")));
    } finally {
      // setState(() => isSendingOtp = false);
    }
  }

  void sendOtp() async {
    Fluttertoast.showToast(
      msg: "Sending OTP...",
      toastLength: Toast.LENGTH_SHORT,
      gravity: ToastGravity.BOTTOM,
    );

    // 👇 then make API call
    await generateOtp();
  }

  void startTimer() {
    setState(() {
      secondsRemaining = 60;
      canResend = false;
    });

    timer?.cancel();
    timer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (secondsRemaining > 0) {
        setState(() {
          secondsRemaining--;
        });
      } else {
        setState(() {
          canResend = true;
        });
        t.cancel();
      }
    });
  }

  // void resendOtp() {
  //   generateOtp();
  //   startTimer();
  //   ScaffoldMessenger.of(
  //     context,
  //   ).showSnackBar(SnackBar(content: Text("New OTP sent: $generatedOtp")));
  // }

  Future<void> resendOtp() async {
    await generateOtp();
    startTimer();
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text("OTP resent")));
  }

  String getEnteredOtp() {
    return otpControllers.map((controller) => controller.text).join();
  }

  void checkOtpCompletion() {
    setState(() {
      isOtpComplete = otpControllers.every((c) => c.text.isNotEmpty);
    });
  }

  Future<bool> _ensureCustomerLocationReady() async {
    final enabled = await Geolocator.isLocationServiceEnabled();
    if (!enabled) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text("Please enable Location Services to continue."),
        ),
      );
      await Geolocator.openLocationSettings();
      return false;
    }

    var perm = await Geolocator.checkPermission();
    if (perm == LocationPermission.denied) {
      perm = await Geolocator.requestPermission();
      if (perm == LocationPermission.denied) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text("Location permission denied.")),
        );
        return false;
      }
    }

    if (perm == LocationPermission.deniedForever) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text("Enable location permission in App Settings."),
        ),
      );
      await Geolocator.openAppSettings();
      return false;
    }

    final pos = await Geolocator.getCurrentPosition(
      desiredAccuracy: LocationAccuracy.high,
    );

    final prefs = await SharedPreferences.getInstance();

    String city = 'Current Location';

    try {
      final places = await placemarkFromCoordinates(
        pos.latitude,
        pos.longitude,
      );

      if (places.isNotEmpty) {
        city =
            places.first.locality ??
            places.first.subAdministrativeArea ??
            places.first.administrativeArea ??
            'Current Location';
      }
    } catch (e) {
      debugPrint('CITY ERROR => $e');
    }

    await prefs.setString('customer_city', city);
    debugPrint("CITY => $city");

    // optional: store for later use

    await prefs.setDouble('customer_lat', pos.latitude);
    await prefs.setDouble('customer_lng', pos.longitude);

    debugPrint("REAL CUSTOMER LOCATION => ${pos.latitude}, ${pos.longitude}");

    await _resolveAndSaveZoneFromLocation(pos.latitude, pos.longitude);

    return true;
  }

  Future<void> _resolveAndSaveZoneFromLocation(double lat, double lng) async {
    // kApiBase already includes /api in your config
    final uri = Uri.parse('$kApiBase/zone/resolve?lat=$lat&lng=$lng');

    final res = await http.get(uri, headers: {'Accept': 'application/json'});

    if (res.statusCode != 200) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text("Zone failed ${res.statusCode}: ${res.body}")),
      );
      return;
    }
    print("ZONE URL => ${uri.toString()}");
    final data = jsonDecode(res.body);

    final prefs = await SharedPreferences.getInstance();
    if (data['zone_id'] != null) {
      await prefs.setInt('zone_id', (data['zone_id'] as num).toInt());
    }
    if (data['zone_code'] != null) {
      await prefs.setString('zone_code', data['zone_code'].toString());
    }
    if (data['zone_name'] != null) {
      await prefs.setString('zone_name', data['zone_name'].toString());
    }

    if (data['city'] != null) {
      await prefs.setString('customer_city', data['city'].toString());

      debugPrint("CITY FROM API => ${data['city']}");
    }
  }

  void verifyOtp() async {
    String enteredOtp = getEnteredOtp();

    // 👇 This becomes: http://192.168.1.14:8000/api/auth/verify-otp
    final url = Uri.parse("$kApiBase/auth/verify-otp");
    debugPrint("📡 Calling send-otp: $url");

    debugPrint(
      "🔐 Verifying OTP at: $url with phone=${widget.mobileNumber}, otp=$enteredOtp",
    );

    final response = await http.post(
      url,
      headers: {
        "Accept": "application/json",
        "Content-Type": "application/json",
      },
      body: jsonEncode({
        "phone": widget.mobileNumber,
        "otp": enteredOtp,
        "role": _apiRole(), // ✅ ADD THIS
      }),
    );
    debugPrint("📡 send-otp status=${response.statusCode}");
    debugPrint("📡 send-otp body=${response.body}");

    debugPrint("✅ verify-otp status=${response.statusCode}");
    debugPrint("✅ verify-otp body=${response.body}");

    if (response.statusCode == 200) {
      final data = jsonDecode(response.body);

      // ⭐ REAL Sanctum token from API
      final String token = data["token"];

      // 🔐 SAVE TOKEN GLOBALLY FOR LATER (Subscriptions tab, etc.)
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        'auth_token',
        token,
      ); // 👈 SAME KEY used in TabSubscriptions

      await prefs.setInt('user_id', data['user_id']);
      await prefs.setString('mobile_number', widget.mobileNumber);
      // 🔔 REGISTER DEVICE TOKEN (NEW CODE)

      // 🔔 REGISTER DEVICE TOKEN - ANDROID + WEB

      try {
        final fcm = FirebaseMessaging.instance;

        String? fcmToken;
        String platform;
        String deviceId;
        String appVersion;

        if (kIsWeb) {
          // 🌐 CHROME / WEB

          final permission = await fcm.requestPermission(
            alert: true,
            badge: true,
            sound: true,
          );

          debugPrint(
            "WEB NOTIFICATION PERMISSION => ${permission.authorizationStatus}",
          );

          fcmToken = await fcm.getToken(
            vapidKey:
                'BP2DnPz7GebaxcnO8DPWc0HrnEcVUTWO6DSB_PNVrVzN5PEBDzv-X73igd-pc85tR8oLZV0A0pSv2spQOocfPz0',
          );

          platform = 'web';
          deviceId = 'chrome-web';
          appVersion = 'web';
        } else {
          // 📱 ANDROID APP

          fcmToken = await fcm.getToken();

          final deviceInfo = DeviceInfoPlugin();
          final android = await deviceInfo.androidInfo;

          final packageInfo = await PackageInfo.fromPlatform();

          platform = 'android';
          deviceId = android.model;
          appVersion = packageInfo.version;
        }

        debugPrint("FCM TOKEN => $fcmToken");

        if (fcmToken != null && fcmToken.isNotEmpty) {
          final devicePayload = {
            "token": fcmToken,
            "platform": platform,
            "device_id": deviceId,
            "app_version": appVersion,
          };

          final deviceUrl = Uri.parse("$kApiBase/device-tokens");

          final deviceResponse = await http.post(
            deviceUrl,
            headers: {
              "Authorization": "Bearer $token",
              "Content-Type": "application/json",
              "Accept": "application/json",
            },
            body: jsonEncode(devicePayload),
          );

          debugPrint("FCM REGISTER URL => $deviceUrl");
          debugPrint("FCM REGISTER STATUS => ${deviceResponse.statusCode}");
          debugPrint("FCM REGISTER BODY => ${deviceResponse.body}");

          if (deviceResponse.statusCode >= 200 &&
              deviceResponse.statusCode < 300) {
            debugPrint("✅ Device token registered successfully");
          } else {
            debugPrint(
              "❌ Device token registration failed: "
              "${deviceResponse.statusCode} ${deviceResponse.body}",
            );
          }
        }
      } catch (e) {
        debugPrint("Device token registration failed: $e");
      }

      final dataMap = data is Map ? data : <String, dynamic>{};

      final role = (dataMap['role'] ?? 'customer').toString().toLowerCase();
      await prefs.setString('user_role', role);
      // ✅ Set app_mode based on role

      if (role.startsWith('vendor')) {
        await prefs.setString('app_mode', 'vendor');
      } else if (role.startsWith('workman-delivery-boy')) {
        await prefs.setString('app_mode', 'delivery');
      } else {
        await prefs.setString('app_mode', 'customer');
      }

      // if backend sends roles[]
      final roles = dataMap['roles'];
      if (roles is List && roles.isNotEmpty) {
        await prefs.setStringList(
          'user_roles',
          roles.map((e) => e.toString().toLowerCase()).toList(),
        );
      }

      bool _asBool(dynamic value) {
        return value == true ||
            value == 1 ||
            value == '1' ||
            value.toString().toLowerCase() == 'true';
      }

      final bool backendServiceUser = _asBool(dataMap['is_service_user']);

      final bool customerProfileCompleted = _asBool(
        dataMap['customer_profile_completed'],
      );

      final bool serviceProfileCompleted = _asBool(
        dataMap['service_profile_completed'],
      );

      /*
      |--------------------------------------------------------------------------
      | Final login destination
      |--------------------------------------------------------------------------
      |
      | 1. Existing vendor/workman always opens My Jobs,
      |    even when Customer Login was clicked.
      |
      | 2. Vendor/Delivery Login continues through service onboarding.
      |
      | 3. Normal customer uses customer profile and My Day.
      |
      */

      final bool serviceLoginSelected =
          widget.userType.trim().toLowerCase() != 'customer';

      /*
|--------------------------------------------------------------------------
| Existing service role from backend
|--------------------------------------------------------------------------
*/

      final bool hasExistingServiceRole = backendServiceUser;

      /*
|--------------------------------------------------------------------------
| 1. EXISTING VENDOR / WORKMAN
|--------------------------------------------------------------------------
|
| Complete profile   → My Jobs
| Incomplete profile → ServiceManProfile → My Jobs
|
*/

      if (hasExistingServiceRole) {
        final effectiveRole = role;

        await prefs.setString('user_role', effectiveRole);

        if (effectiveRole.startsWith('workman')) {
          await prefs.setString('app_mode', 'delivery');
        } else if (effectiveRole.startsWith('vendor')) {
          await prefs.setString('app_mode', 'vendor');
        }

        if (serviceProfileCompleted) {
          if (!mounted) return;

          Navigator.pushAndRemoveUntil(
            context,
            MaterialPageRoute(
              builder: (_) => MainDashboardShell(
                apiBaseUrl: kApiBase,
                authToken: token,
                mobileNumber: widget.mobileNumber,
              ),
            ),
            (route) => false,
          );
        } else {
          if (!mounted) return;

          Navigator.pushAndRemoveUntil(
            context,
            MaterialPageRoute(
              builder: (_) => ServiceManProfile(
                userType: effectiveRole,

                // Existing service user, not a new signup
                isNewServiceSignup: false,

                latitude:
                    double.tryParse((dataMap['latitude'] ?? '').toString()) ??
                    widget.latitude ??
                    0.0,

                longitude:
                    double.tryParse((dataMap['longitude'] ?? '').toString()) ??
                    widget.longitude ??
                    0.0,

                mobileNumber: widget.mobileNumber,
                authToken: token,

                initialName: (dataMap['name'] ?? dataMap['display_name'] ?? '')
                    .toString(),

                initialEmail: (dataMap['email'] ?? '').toString(),

                initialGender: (dataMap['gender'] ?? '').toString(),

                initialAddress: (dataMap['address'] ?? '').toString(),
              ),
            ),
            (route) => false,
          );
        }

        return;
      }

      /*
|--------------------------------------------------------------------------
| 2. FIRST-TIME VENDOR / WORKMAN SIGNUP
|--------------------------------------------------------------------------
|
| User entered through service signup/login,
| but backend has no vendor/workman role yet.
|
| Incomplete profile → ServiceManProfile → Role Selection
| Complete profile   → Role Selection directly
|
*/

      if (serviceLoginSelected) {
        await prefs.setString('app_mode', 'service_onboarding');
        await prefs.setString('user_role', 'customer');

        if (serviceProfileCompleted) {
          if (!mounted) return;

          Navigator.pushAndRemoveUntil(
            context,
            MaterialPageRoute(
              builder: (_) => ServiceDashboard(
                latitude:
                    double.tryParse((dataMap['latitude'] ?? '').toString()) ??
                    widget.latitude ??
                    0.0,
                longitude:
                    double.tryParse((dataMap['longitude'] ?? '').toString()) ??
                    widget.longitude ??
                    0.0,
                mobileNumber: widget.mobileNumber,
                authToken: token,
              ),
            ),
            (route) => false,
          );
        } else {
          if (!mounted) return;

          Navigator.pushAndRemoveUntil(
            context,
            MaterialPageRoute(
              builder: (_) => ServiceManProfile(
                userType: null,

                // New signup: after profile save show Role Selection
                isNewServiceSignup: true,

                latitude:
                    double.tryParse((dataMap['latitude'] ?? '').toString()) ??
                    widget.latitude ??
                    0.0,

                longitude:
                    double.tryParse((dataMap['longitude'] ?? '').toString()) ??
                    widget.longitude ??
                    0.0,

                mobileNumber: widget.mobileNumber,
                authToken: token,

                initialName: (dataMap['name'] ?? dataMap['display_name'] ?? '')
                    .toString(),

                initialEmail: (dataMap['email'] ?? '').toString(),

                initialGender: (dataMap['gender'] ?? '').toString(),

                initialAddress: (dataMap['address'] ?? '').toString(),
              ),
            ),
            (route) => false,
          );
        }

        return;
      }

      /*
|--------------------------------------------------------------------------
| 3. CUSTOMER-ONLY LOGIN
|--------------------------------------------------------------------------
|
| Customer profile complete   → My Day
| Customer profile incomplete → CustomerBasicProfile → My Day
|
*/

      await prefs.setString('user_role', 'customer');
      await prefs.setString('app_mode', 'customer');

      if (customerProfileCompleted) {
        if (!mounted) return;

        Navigator.pushAndRemoveUntil(
          context,
          MaterialPageRoute(
            builder: (_) => MainDashboardShell(
              apiBaseUrl: kApiBase,
              authToken: token,
              mobileNumber: widget.mobileNumber,
            ),
          ),
          (route) => false,
        );
      } else {
        if (!mounted) return;

        Navigator.pushAndRemoveUntil(
          context,
          MaterialPageRoute(
            builder: (_) => CustomerBasicProfile(
              authToken: token,
              mobileNumber: widget.mobileNumber,
              initialName: (dataMap['name'] ?? dataMap['display_name'] ?? '')
                  .toString(),
              initialEmail: (dataMap['email'] ?? '').toString(),
              initialGender: (dataMap['gender'] ?? '').toString(),
            ),
          ),
          (route) => false,
        );
      }

      return;
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text("OTP verify failed: ${response.body}")),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.orange.shade50,
      appBar: AppBar(
        title: Text("${widget.userType} OTP Verification"),
        backgroundColor: Colors.orange,
      ),
      body: Center(
        child: Container(
          width: double.infinity,
          margin: const EdgeInsets.all(20),
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(20),
            boxShadow: const [
              BoxShadow(
                color: Colors.black26,
                blurRadius: 10,
                spreadRadius: 2,
                offset: Offset(0, 5),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // 👇 Show OTP on top
              Text(
                "Your OTP: $generatedOtp",
                style: const TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.bold,
                  color: Colors.deepOrange,
                ),
              ),

              const SizedBox(height: 20),
              const Text(
                "We have sent an OTP to",
                style: TextStyle(fontSize: 18, color: Colors.black87),
              ),
              const SizedBox(height: 8),
              Text(
                widget.mobileNumber,
                style: const TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.bold,
                  color: Colors.deepOrange,
                ),
              ),
              const SizedBox(height: 30),

              // OTP input fields
              SizedBox(
                height: 70,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: List.generate(6, (index) {
                    return SizedBox(
                      width: 45,
                      height: 60,
                      child: Focus(
                        onKeyEvent: (node, event) {
                          // ✅ Catch backspace even when current field is already empty
                          if (event is KeyDownEvent &&
                              event.logicalKey ==
                                  LogicalKeyboardKey.backspace) {
                            if (otpControllers[index].text.isEmpty &&
                                index > 0) {
                              // move to previous box + clear it (recommended UX)
                              otpControllers[index - 1].clear();
                              FocusScope.of(
                                context,
                              ).requestFocus(otpFocusNodes[index - 1]);
                              checkOtpCompletion();
                              return KeyEventResult.handled;
                            }
                          }
                          return KeyEventResult.ignored;
                        },
                        child: TextField(
                          controller: otpControllers[index],
                          focusNode: otpFocusNodes[index],
                          keyboardType: TextInputType.number,
                          textAlign: TextAlign.center,
                          maxLength: index == 0 ? 6 : 1,
                          decoration: InputDecoration(
                            counterText: "",
                            contentPadding: const EdgeInsets.symmetric(
                              vertical: 10,
                            ),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                          ),
                          onChanged: (value) {
                            if (_isFillingFromPaste) return;

                            final digits = value.replaceAll(
                              RegExp(r'[^0-9]'),
                              '',
                            );

                            // ✅ Paste OTP like 123456
                            if (digits.length > 1) {
                              _isFillingFromPaste = true;

                              for (int i = 0; i < otpControllers.length; i++) {
                                otpControllers[i].text = i < digits.length
                                    ? digits[i]
                                    : "";
                              }

                              _isFillingFromPaste = false;
                              checkOtpCompletion();

                              if (digits.length >= 6) {
                                FocusScope.of(context).unfocus();
                                verifyOtp();
                              } else {
                                FocusScope.of(context).requestFocus(
                                  otpFocusNodes[digits.length.clamp(0, 5)],
                                );
                              }

                              return;
                            }

                            // ✅ Normal single digit typing
                            if (value.isNotEmpty && index < 5) {
                              FocusScope.of(
                                context,
                              ).requestFocus(otpFocusNodes[index + 1]);
                            }

                            if (value.isEmpty && index > 0) {
                              FocusScope.of(
                                context,
                              ).requestFocus(otpFocusNodes[index - 1]);
                            }

                            checkOtpCompletion();

                            final enteredOtp = getEnteredOtp();
                            if (enteredOtp.length == 6) {
                              FocusScope.of(context).unfocus();
                              verifyOtp();
                            }
                          },
                        ),
                      ),
                    );
                  }),
                ),
              ),

              const SizedBox(height: 20),

              // 👇 Countdown below OTP input
              if (!canResend)
                Text(
                  "Resend OTP in 00:${secondsRemaining.toString().padLeft(2, '0')}",
                  style: const TextStyle(
                    fontSize: 16,
                    color: Colors.red,
                    fontWeight: FontWeight.w500,
                  ),
                )
              else
                TextButton(
                  onPressed: resendOtp,
                  child: const Text(
                    "Resend OTP",
                    style: TextStyle(
                      fontSize: 16,
                      color: Colors.deepOrange,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),

              const SizedBox(height: 20),

              // Verify button (still available as backup)
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: isOtpComplete
                        ? Colors.orange
                        : Colors.grey,
                    padding: const EdgeInsets.symmetric(vertical: 15),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(15),
                    ),
                  ),
                  onPressed: isOtpComplete ? verifyOtp : null,
                  child: const Text(
                    "VERIFY OTP",
                    style: TextStyle(fontSize: 18, color: Colors.white),
                  ),
                ),
              ),

              const SizedBox(height: 15),

              // Change phone
              TextButton(
                onPressed: () {
                  if (widget.userType == "Customer") {
                    Navigator.pushReplacement(
                      context,
                      MaterialPageRoute(
                        builder: (context) => const LoginScreen(),
                      ),
                    );
                  } else if (widget.userType == "Vendor") {
                    Navigator.pushReplacement(
                      context,
                      MaterialPageRoute(
                        builder: (context) => ServiceLogin(
                          latitude: widget.latitude ?? 0.0,
                          longitude: widget.longitude ?? 0.0,
                        ),
                      ),
                    );
                  }
                },
                child: const Text(
                  "Change Phone Number?",
                  style: TextStyle(
                    fontSize: 16,
                    color: Colors.deepOrange,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
