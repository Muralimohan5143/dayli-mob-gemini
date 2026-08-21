import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'user_services/apply_user_service_screen.dart';

class AppLocalizations {
  static Map<String, dynamic> _localizedStrings = {};

  static Future<void> load(String langCode) async {
    String jsonString = await rootBundle.loadString(
      "assets/translations/$langCode.json",
    );
    _localizedStrings = json.decode(jsonString);
  }

  static String t(String key) {
    return _localizedStrings[key] ?? key;
  }
}

class ServiceDashboard extends StatefulWidget {
  final double latitude;
  final double longitude;
  final String mobileNumber;
  final String authToken;

  const ServiceDashboard({
    Key? key,
    required this.latitude,
    required this.longitude,
    required this.mobileNumber,
    required this.authToken,
  }) : super(key: key);

  @override
  State<ServiceDashboard> createState() => _ServiceDashboardState();
}

class _ServiceDashboardState extends State<ServiceDashboard> {
  static const Color _bgColor = Color(0xFFF7EEDF);
  static const Color _cardColor = Color(0xFFFFFBF5);
  static const Color _accent = Color(0xFFF97316);
  static const Color _textDark = Color(0xFF5A3825);
  static const Color _textMuted = Color(0xFF9A7B64);
  static const Color _selectedTile = Color(0xFFFFF0DB);

  String userType = "";

  @override
  void initState() {
    super.initState();
    _initLanguage();
  }

  Future<void> _initLanguage() async {
    await AppLocalizations.load("en");
    if (mounted) setState(() {});
  }

  void _showLanguagePopup() {
    showDialog(
      context: context,
      builder: (ctx) {
        return AlertDialog(
          title: const Text("Select Language"),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _buildLangTile("English", "en", ctx),
              _buildLangTile("Hindi", "hi", ctx),
              _buildLangTile("తెలుగు", "te", ctx),
              _buildLangTile("தமிழ்", "ta", ctx),
            ],
          ),
        );
      },
    );
  }

  ListTile _buildLangTile(String title, String code, BuildContext ctx) {
    return ListTile(
      title: Text(title),
      onTap: () async {
        await AppLocalizations.load(code);
        if (mounted) setState(() {});
        Navigator.pop(ctx);
      },
    );
  }

  Future<void> _handleContinue() async {
    if (userType.isEmpty) return;

    final prefs = await SharedPreferences.getInstance();
    final userId = prefs.getInt('user_id') ?? 0;

    if (userId <= 0) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('User ID not found. Please login again.')),
      );
      return;
    }

    if (!mounted) return;
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) =>
            ApplyUserServiceScreen(userId: userId, selectedRole: userType),
      ),
    );
  }

  Widget _buildRoleCard({
    required String value,
    required String title,
    required String subtitle,
    required IconData icon,
  }) {
    final isSelected = userType == value;

    return InkWell(
      borderRadius: BorderRadius.circular(22),
      onTap: () {
        setState(() {
          userType = value;
        });
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 18),
        decoration: BoxDecoration(
          color: isSelected ? _selectedTile : Colors.white,
          borderRadius: BorderRadius.circular(22),
          border: Border.all(
            color: isSelected ? _accent : const Color(0xFFE7D7C7),
            width: isSelected ? 2 : 1.2,
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(0.04),
              blurRadius: 18,
              offset: const Offset(0, 8),
            ),
          ],
        ),
        child: Column(
          children: [
            Container(
              width: 64,
              height: 64,
              decoration: BoxDecoration(
                color: const Color(0xFFFFF4E7),
                borderRadius: BorderRadius.circular(18),
              ),
              child: Icon(icon, size: 34, color: _accent),
            ),
            const SizedBox(height: 14),
            Text(
              title,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w700,
                color: _textDark,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              subtitle,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 14,
                height: 1.3,
                color: _textMuted,
              ),
            ),
            const SizedBox(height: 8),
            AnimatedOpacity(
              duration: const Duration(milliseconds: 180),
              opacity: isSelected ? 1 : 0,
              child: Align(
                alignment: Alignment.centerRight,
                child: Container(
                  width: 28,
                  height: 28,
                  decoration: const BoxDecoration(
                    color: _accent,
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(Icons.check, size: 18, color: Colors.white),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildHeroRoleSelector() {
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 760),
        child: Container(
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(
            color: _cardColor,
            borderRadius: BorderRadius.circular(28),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withOpacity(0.07),
                blurRadius: 30,
                offset: const Offset(0, 14),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Select your role',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 32,
                  fontWeight: FontWeight.w800,
                  color: _textDark,
                ),
              ),
              const SizedBox(height: 24),
              LayoutBuilder(
                builder: (context, constraints) {
                  final isNarrow = constraints.maxWidth < 520;
                  return Flex(
                    direction: isNarrow ? Axis.vertical : Axis.horizontal,
                    children: [
                      _buildRoleCard(
                        value: 'Vendor',
                        title: 'Vendor',
                        subtitle: 'Supply products',
                        icon: Icons.storefront_rounded,
                      ),
                      SizedBox(
                        width: isNarrow ? 0 : 18,
                        height: isNarrow ? 18 : 0,
                      ),
                      _buildRoleCard(
                        value: 'Workman',
                        title: 'Workman',
                        subtitle: 'Delivery & Service tasks',
                        icon: Icons.two_wheeler_rounded,
                      ),
                    ],
                  );
                },
              ),
              const SizedBox(height: 24),
              SizedBox(
                height: 58,
                child: ElevatedButton(
                  onPressed: userType.isEmpty ? null : _handleContinue,
                  style: ElevatedButton.styleFrom(
                    elevation: 0,
                    backgroundColor: _accent,
                    foregroundColor: Colors.white,
                    disabledBackgroundColor: const Color(0xFFF4C7A6),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(18),
                    ),
                  ),
                  child: const Text(
                    'Continue',
                    style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildLocationText() {
    return Padding(
      padding: const EdgeInsets.only(bottom: 18),
      child: Row(
        children: [
          const Icon(Icons.location_on_outlined, color: _accent, size: 18),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              '${widget.latitude}, ${widget.longitude}',
              style: const TextStyle(fontSize: 16, color: _textMuted),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _bgColor,
      appBar: AppBar(
        elevation: 0,
        backgroundColor: const Color(0xFFF4DFC7),
        foregroundColor: _textDark,
        title: const Text(
          'Role selection',
          style: TextStyle(fontWeight: FontWeight.w700),
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 10),
            child: TextButton.icon(
              onPressed: _showLanguagePopup,
              icon: const Icon(Icons.language, size: 18, color: _textDark),
              label: const Text('Language', style: TextStyle(color: _textDark)),
            ),
          ),
        ],
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 980),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [_buildLocationText(), _buildHeroRoleSelector()],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
