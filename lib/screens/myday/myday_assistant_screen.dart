import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:speech_to_text/speech_to_text.dart' as stt;
import 'package:permission_handler/permission_handler.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:flutter_contacts/flutter_contacts.dart';
// import 'package:device_apps/device_apps.dart';
import 'package:flutter/services.dart';

import 'package:dayli/screens/myday/vault_screens.dart';
import 'package:dayli/screens/dashboard_screen.dart';

class MyDayAssistantScreen extends StatefulWidget {
  final String apiBaseUrl;
  final String authToken;
  final String mobileNumber;
  final bool autoStartMic;

  const MyDayAssistantScreen({
    super.key,
    this.apiBaseUrl = '',
    this.authToken = '',
    this.mobileNumber = '',
    this.autoStartMic = false,
  });

  @override
  State<MyDayAssistantScreen> createState() => _MyDayAssistantScreenState();
}

class _MyDayAssistantScreenState extends State<MyDayAssistantScreen> {
  static const String _apiBase = String.fromEnvironment(
    'API_BASE',
    defaultValue: 'http://localhost:8000/api',
  );

  final stt.SpeechToText _speech = stt.SpeechToText();

  bool _ready = false;
  bool _listening = false;
  bool _loading = false;
  String _command = 'Tap mic and say: show my Aadhaar';

  @override
  void initState() {
    super.initState();
    _initSpeech();

    if (widget.autoStartMic) {
      Future.delayed(const Duration(seconds: 3), () {
        if (mounted && _ready) {
          _startListening();
        }
      });
    }
  }

  Future<void> _initSpeech() async {
    final permission = await Permission.microphone.request();

    if (!permission.isGranted) {
      debugPrint('Microphone permission denied');

      if (!mounted) return;

      setState(() {
        _ready = false;
      });

      return;
    }

    final ready = await _speech.initialize(
      onStatus: (status) {
        debugPrint('Speech Status: $status');
      },
      onError: (error) {
        debugPrint('Speech Error: $error');
      },
    );

    debugPrint('Speech initialize result = $ready');

    if (!mounted) return;

    setState(() {
      _ready = ready;
    });
  }

  Future<String?> _token() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString('auth_token') ??
        prefs.getString('token') ??
        prefs.getString('access_token');
  }

  Future<Map<String, String>> _headers() async {
    final token = await _token();
    return {
      'Accept': 'application/json',
      if (token != null && token.isNotEmpty) 'Authorization': 'Bearer $token',
    };
  }

  Future<void> _startListening() async {
    if (!_ready) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Mic not ready. Check permission.')),
      );
      return;
    }

    setState(() {
      _listening = true;
      _command = 'Listening...';
    });

    await _speech.listen(
      listenFor: const Duration(seconds: 12),
      pauseFor: const Duration(seconds: 5),
      partialResults: true,
      cancelOnError: false,
      listenMode: stt.ListenMode.dictation,
      onResult: (result) async {
        final text = result.recognizedWords.trim();
        if (text.isEmpty) return;

        setState(() => _command = text);

        if (result.finalResult) {
          await _speech.stop();
          if (!mounted) return;
          setState(() => _listening = false);
          await _handleCommand(text);
        }
      },
    );
  }

  Future<void> _handleCommand(String text) async {
    final q = text.toLowerCase().trim();

    if (q.startsWith('call ')) {
      final name = q.replaceFirst('call ', '').replaceFirst('to ', '').trim();

      await _callContact(name);
      return;
    }

    if (q.contains('aadhaar') || q.contains('aadhar')) {
      _openDocuments('aadhaar');
      return;
    }

    if (q.contains('pan')) {
      _openDocuments('pan');
      return;
    }

    if (q.contains('passport')) {
      _openDocuments('passport');
      return;
    }

    if (q.contains('insurance')) {
      _openDocuments('insurance');
      return;
    }

    if (q.contains('vault')) {
      _openVaultMenu();
      return;
    }
    if (q.contains('orders')) {
      _openDashboardTab(1);
      return;
    }

    if (q.contains('subscription')) {
      _openDashboardTab(2);
      return;
    }

    if (q.contains('my day')) {
      _openDashboardTab(3);
      return;
    }

    if (q.contains('jobs') || q.contains('work')) {
      _openDashboardTab(4);
      return;
    }
    if (q.startsWith('open ')) {
      final appName = q.replaceFirst('open ', '').trim();
      await _openInstalledAppNative(appName);
      return;
    }

    await _searchVault(text);
  }

  void _openDocuments(String type) {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => VaultDocumentDirectScreen(type: type)),
    );

    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text('Opening ${type.toUpperCase()}')));
  }

  void _openVaultMenu() {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const VaultDocumentsScreen()),
    );
  }

  Future<void> _openDashboardTab(int tabIndex) async {
    final prefs = await SharedPreferences.getInstance();

    final apiBaseUrl = widget.apiBaseUrl.isNotEmpty
        ? widget.apiBaseUrl
        : _apiBase;

    final authToken = widget.authToken.isNotEmpty
        ? widget.authToken
        : (prefs.getString('auth_token') ?? '');

    final mobileNumber = widget.mobileNumber.isNotEmpty
        ? widget.mobileNumber
        : (prefs.getString('mobile_number') ?? '');

    if (!mounted) return;

    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => MainDashboardShell(
          apiBaseUrl: apiBaseUrl,
          authToken: authToken,
          mobileNumber: mobileNumber,
          initialTabIndex: tabIndex,
        ),
      ),
    );
  }

  Future<void> _openWhatsApp() async {
    final uri = Uri.parse('whatsapp://');

    if (await canLaunchUrl(uri)) {
      await launchUrl(uri);
    } else {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('WhatsApp not installed')));
    }
  }

  Future<void> _callContact(String contactName) async {
    contactName = contactName
        .toLowerCase()
        .replaceFirst('to ', '')
        .replaceFirst('the ', '')
        .replaceFirst('call ', '')
        .trim();

    final status = await Permission.contacts.request();

    debugPrint('CONTACT PERMISSION STATUS = $status');

    if (!status.isGranted) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Contacts permission denied')),
      );
      return;
    }

    final contacts = await FlutterContacts.getContacts(
      withProperties: true,
      withPhoto: false,
    );

    final matches = contacts.where((c) {
      final name = c.displayName.toLowerCase();
      return name.contains(contactName) && c.phones.isNotEmpty;
    }).toList();

    if (matches.isEmpty) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('No users available for: $contactName')),
      );
      return;
    }

    if (matches.length == 1) {
      await _callPhone(matches.first);
      return;
    }

    if (!mounted) return;

    showModalBottomSheet(
      context: context,
      builder: (_) {
        return ListView.builder(
          shrinkWrap: true,
          itemCount: matches.length,
          itemBuilder: (context, index) {
            final contact = matches[index];
            final phone = contact.phones.first.number;

            return ListTile(
              leading: const Icon(Icons.person),
              title: Text(contact.displayName),
              subtitle: Text(phone),
              trailing: const Icon(Icons.call),
              onTap: () async {
                Navigator.pop(context);
                await _callPhone(contact);
              },
            );
          },
        );
      },
    );
  }

  Future<void> _callPhone(Contact contact) async {
    if (contact.phones.isEmpty) return;

    final phone = contact.phones.first.number
        .replaceAll(' ', '')
        .replaceAll('-', '')
        .replaceAll('(', '')
        .replaceAll(')', '');

    final uri = Uri.parse('tel:$phone');

    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  Future<void> _openApp(String url) async {
    final uri = Uri.parse(url);

    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  Future<void> _openInstalledAppNative(String appName) async {
    const channel = MethodChannel('dayli/apps');

    try {
      final launched = await channel.invokeMethod<bool>('launchAppByName', {
        'appName': appName,
      });

      if (launched != true) {
        await _openPlayStoreForApp(appName);
      }
    } catch (e) {
      await _openPlayStoreForApp(appName);
    }
  }

  Future<void> _openPlayStoreForApp(String appName) async {
    final cleanName = appName.trim();

    final packageMap = {
      'whatsapp': 'com.whatsapp',
      'whatsapp business': 'com.whatsapp.w4b',
      'interakt': 'com.haptik.interakt',
      'instagram': 'com.instagram.android',
      'facebook': 'com.facebook.katana',
      'gmail': 'com.google.android.gm',
      'youtube': 'com.google.android.youtube',
    };

    final packageName = packageMap[cleanName.toLowerCase()];

    Uri uri;

    if (packageName != null) {
      uri = Uri.parse('market://details?id=$packageName');
    } else {
      uri = Uri.parse('market://search?q=${Uri.encodeComponent(cleanName)}');
    }

    final fallbackUri = packageName != null
        ? Uri.parse(
            'https://play.google.com/store/apps/details?id=$packageName',
          )
        : Uri.parse(
            'https://play.google.com/store/search?q=${Uri.encodeComponent(cleanName)}&c=apps',
          );

    try {
      final opened = await launchUrl(uri, mode: LaunchMode.externalApplication);

      if (!opened) {
        await launchUrl(fallbackUri, mode: LaunchMode.externalApplication);
      }
    } catch (e) {
      await launchUrl(fallbackUri, mode: LaunchMode.externalApplication);
    }
  }

  Future<void> _searchVault(String query) async {
    setState(() => _loading = true);

    try {
      final res = await http
          .get(
            Uri.parse('$_apiBase/mobile/myday/vault'),
            headers: await _headers(),
          )
          .timeout(const Duration(seconds: 15));

      if (res.statusCode < 200 || res.statusCode >= 300) {
        throw Exception('Vault search failed: HTTP ${res.statusCode}');
      }

      final decoded = jsonDecode(res.body) as Map<String, dynamic>;
      final vaultText = jsonEncode(decoded).toLowerCase();
      final found = vaultText.contains(query.toLowerCase());

      if (!mounted) return;

      if (found) {
        Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => const VaultDocumentsScreen()),
        );
      } else {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('No result found for "$query"')));
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(e.toString())));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFFAF7F2),
      appBar: AppBar(
        backgroundColor: const Color(0xFFFAF7F2),
        elevation: 0,
        foregroundColor: Colors.black87,
        title: const Text(
          'MyDay Assistant',
          style: TextStyle(fontWeight: FontWeight.w800),
        ),
      ),
      body: Padding(
        padding: const EdgeInsets.all(22),
        child: Column(
          children: [
            const Spacer(),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(22),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(24),
                border: Border.all(color: const Color(0xFFFFD7B5)),
              ),
              child: Column(
                children: [
                  Icon(
                    _listening ? Icons.mic : Icons.mic_none,
                    size: 72,
                    color: const Color(0xFFFF7A1A),
                  ),
                  const SizedBox(height: 18),
                  Text(
                    _command,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'Try: show my Aadhaar, open PAN, show passport',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Colors.black54),
                  ),
                ],
              ),
            ),
            const Spacer(),
            SizedBox(
              width: double.infinity,
              height: 56,
              child: ElevatedButton.icon(
                onPressed: _loading || _listening ? null : _startListening,
                icon: _loading
                    ? const SizedBox(
                        height: 18,
                        width: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.mic),
                label: Text(_listening ? 'Listening...' : 'Start Speaking'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFFFF7A1A),
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(18),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
