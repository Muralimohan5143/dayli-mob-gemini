import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_tts/flutter_tts.dart';

const _orange = Color(0xFFFF7A1A);
const _bg = Color(0xFFFAF7F2);

const String _apiBase = String.fromEnvironment(
  'API_BASE',
  defaultValue: 'http://localhost:8000/api',
);

const String _vaultPinKey = 'myday_vault_pin';
const String _vaultLockEnabledKey = 'myday_vault_lock_enabled';

class VaultPeopleScreen extends StatelessWidget {
  const VaultPeopleScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return const _VaultLockGate(
      child: _VaultListScreen(
        category: 'people',
        title: 'People',
        items: [_VaultItem('+ Add Person', Icons.add_circle_outline, 'person')],
      ),
    );
  }
}

class VaultDatesScreen extends StatelessWidget {
  const VaultDatesScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return const _VaultLockGate(
      child: _VaultListScreen(
        category: 'important_dates',
        title: 'Important Dates',
        items: [_VaultItem('+ Add Date', Icons.add_circle_outline, 'date')],
      ),
    );
  }
}

class VaultDocumentsScreen extends StatelessWidget {
  const VaultDocumentsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return const _VaultLockGate(
      child: _VaultListScreen(
        category: 'documents',
        title: 'Documents',
        items: [
          _VaultItem('Aadhaar', Icons.badge_outlined, 'aadhaar'),
          _VaultItem('PAN', Icons.credit_card_outlined, 'pan'),
          _VaultItem('Passport', Icons.flight_takeoff_outlined, 'passport'),
          _VaultItem(
            'Insurance',
            Icons.health_and_safety_outlined,
            'insurance',
          ),
          _VaultItem(
            '+ Add Custom',
            Icons.add_circle_outline,
            'custom_document',
          ),
        ],
      ),
    );
  }
}

class VaultDocumentDirectScreen extends StatelessWidget {
  final String type;

  const VaultDocumentDirectScreen({super.key, required this.type});

  @override
  Widget build(BuildContext context) {
    return _VaultLockGate(child: _VaultDirectDocumentLoader(type: type));
  }
}

class _VaultDirectDocumentLoader extends StatefulWidget {
  final String type;

  const _VaultDirectDocumentLoader({required this.type});

  @override
  State<_VaultDirectDocumentLoader> createState() =>
      _VaultDirectDocumentLoaderState();
}

class _VaultDirectDocumentLoaderState
    extends State<_VaultDirectDocumentLoader> {
  bool _loading = true;
  String? _error;
  Map<String, dynamic>? _initialData;

  @override
  void initState() {
    super.initState();
    _loadDocument();
  }

  Future<String?> _token() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString('auth_token') ??
        prefs.getString('token') ??
        prefs.getString('access_token');
  }

  Future<void> _loadDocument() async {
    try {
      final token = await _token();

      final res = await http.get(
        Uri.parse('$_apiBase/mobile/myday/vault'),
        headers: {
          'Accept': 'application/json',
          if (token != null) 'Authorization': 'Bearer $token',
        },
      );

      if (res.statusCode < 200 || res.statusCode >= 300) {
        throw Exception('HTTP ${res.statusCode}: ${res.body}');
      }

      final decoded = jsonDecode(res.body) as Map<String, dynamic>;
      final vault = _normalizeVault(
        Map<String, dynamic>.from(decoded['vault'] ?? _defaultVault()),
      );

      final docs = Map<String, dynamic>.from(vault['documents'] ?? {});
      final raw = docs[widget.type];

      if (raw is Map && raw.isNotEmpty) {
        _initialData = {
          'category': 'documents',
          'type': widget.type,
          'title': _labelForType(widget.type),
          'data': Map<String, dynamic>.from(raw),
        };
      }

      if (!mounted) return;

      setState(() {
        _loading = false;
        _error = null;
      });
    } catch (e) {
      if (!mounted) return;

      setState(() {
        _loading = false;
        _error = e.toString();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Scaffold(
        backgroundColor: _bg,
        body: Center(child: CircularProgressIndicator()),
      );
    }

    if (_error != null) {
      return Scaffold(
        backgroundColor: _bg,
        appBar: AppBar(
          backgroundColor: _bg,
          elevation: 0,
          foregroundColor: Colors.black87,
          title: Text(
            _labelForType(widget.type),
            style: const TextStyle(fontWeight: FontWeight.w800),
          ),
        ),
        body: _ErrorView(message: _error!, onRetry: _loadDocument),
      );
    }

    return VaultFormScreen(
      category: 'documents',
      type: widget.type,
      title: _labelForType(widget.type),
      initialData: _initialData,
    );
  }
}

class VaultCustomScreen extends StatelessWidget {
  const VaultCustomScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return const _VaultLockGate(
      child: _VaultListScreen(
        category: 'custom_data',
        title: 'Custom Data',
        items: [
          _VaultItem('WiFi Password', Icons.wifi_password_outlined, 'custom'),
          _VaultItem('Bike RC Number', Icons.two_wheeler_outlined, 'custom'),
          _VaultItem('Laptop Serial', Icons.laptop_mac_outlined, 'custom'),
          _VaultItem(
            'Gas Consumer No.',
            Icons.local_fire_department_outlined,
            'custom',
          ),
          _VaultItem('+ Add Anything', Icons.add_circle_outline, 'custom'),
        ],
      ),
    );
  }
}

class _VaultLockGate extends StatefulWidget {
  final Widget child;

  const _VaultLockGate({required this.child});

  @override
  State<_VaultLockGate> createState() => _VaultLockGateState();
}

class _VaultLockGateState extends State<_VaultLockGate> {
  final _pinController = TextEditingController();
  final _confirmController = TextEditingController();
  bool _loading = true;
  bool _unlocked = false;
  bool _hasPin = false;
  bool _lockEnabled = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadLockState();
  }

  @override
  void dispose() {
    _pinController.dispose();
    _confirmController.dispose();
    super.dispose();
  }

  Future<void> _loadLockState() async {
    final prefs = await SharedPreferences.getInstance();
    final pin = prefs.getString(_vaultPinKey);
    final enabled = prefs.getBool(_vaultLockEnabledKey) ?? false;
    setState(() {
      _hasPin = pin != null && pin.isNotEmpty;
      _lockEnabled = enabled;
      _unlocked = !(enabled && _hasPin);
      _loading = false;
    });
  }

  Future<void> _createPin() async {
    final pin = _pinController.text.trim();
    final confirm = _confirmController.text.trim();

    if (pin.length < 4) {
      setState(() => _error = 'PIN must be at least 4 digits');
      return;
    }
    if (pin != confirm) {
      setState(() => _error = 'PIN and confirm PIN not matching');
      return;
    }

    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_vaultPinKey, pin);
    await prefs.setBool(_vaultLockEnabledKey, true);
    setState(() {
      _hasPin = true;
      _lockEnabled = true;
      _unlocked = true;
      _error = null;
    });
  }

  Future<void> _unlock() async {
    final prefs = await SharedPreferences.getInstance();
    final storedPin = prefs.getString(_vaultPinKey);
    final entered = _pinController.text.trim();

    if (entered == storedPin) {
      setState(() {
        _unlocked = true;
        _error = null;
      });
    } else {
      setState(() => _error = 'Wrong PIN');
    }
  }

  Future<void> _skipForNow() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_vaultLockEnabledKey, false);
    setState(() {
      _lockEnabled = false;
      _unlocked = true;
      _error = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Scaffold(
        backgroundColor: _bg,
        body: Center(child: CircularProgressIndicator()),
      );
    }

    if (_unlocked) return widget.child;

    return Scaffold(
      backgroundColor: _bg,
      appBar: AppBar(
        backgroundColor: _bg,
        elevation: 0,
        foregroundColor: Colors.black87,
        title: const Text(
          'Vault Lock',
          style: TextStyle(fontWeight: FontWeight.w800),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.all(22),
        children: [
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(22),
              border: Border.all(color: const Color(0xFFFFD7B5)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(Icons.lock_outline, color: _orange, size: 42),
                const SizedBox(height: 14),
                Text(
                  _hasPin ? 'Enter Vault PIN' : 'Create Vault PIN',
                  style: const TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  _hasPin
                      ? 'Unlock your personal vault.'
                      : 'Set a PIN to protect People, Dates, Documents and Custom data.',
                  style: const TextStyle(color: Colors.black54),
                ),
                const SizedBox(height: 18),
                TextField(
                  controller: _pinController,
                  obscureText: true,
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(
                    labelText: _hasPin ? 'PIN' : 'New PIN',
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                  ),
                ),
                if (!_hasPin) ...[
                  const SizedBox(height: 12),
                  TextField(
                    controller: _confirmController,
                    obscureText: true,
                    keyboardType: TextInputType.number,
                    decoration: InputDecoration(
                      labelText: 'Confirm PIN',
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                    ),
                  ),
                ],
                if (_error != null) ...[
                  const SizedBox(height: 10),
                  Text(
                    _error!,
                    style: const TextStyle(color: Colors.redAccent),
                  ),
                ],
                const SizedBox(height: 18),
                SizedBox(
                  width: double.infinity,
                  height: 50,
                  child: ElevatedButton(
                    onPressed: _hasPin ? _unlock : _createPin,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: _orange,
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                    ),
                    child: Text(_hasPin ? 'Unlock' : 'Create PIN'),
                  ),
                ),
                if (!_hasPin) ...[
                  const SizedBox(height: 8),
                  Center(
                    child: TextButton(
                      onPressed: _skipForNow,
                      child: const Text('Skip lock for now'),
                    ),
                  ),
                ],
                const SizedBox(height: 8),
                const Text(
                  'Biometric unlock can be enabled after adding local_auth package. PIN lock is active now.',
                  style: TextStyle(color: Colors.black45, fontSize: 12),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _VaultListScreen extends StatefulWidget {
  final String category;
  final String title;
  final List<_VaultItem> items;

  const _VaultListScreen({
    required this.category,
    required this.title,
    required this.items,
  });

  @override
  State<_VaultListScreen> createState() => _VaultListScreenState();
}

class _VaultListScreenState extends State<_VaultListScreen> {
  bool _loading = true;
  String? _error;
  String _searchQuery = '';
  Map<String, dynamic> _vault = _defaultVault();

  @override
  void initState() {
    super.initState();
    _loadVault();
  }

  Future<String?> _token() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString('auth_token') ??
        prefs.getString('token') ??
        prefs.getString('access_token');
  }

  Future<void> _loadVault() async {
    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final token = await _token();
      final res = await http.get(
        Uri.parse('$_apiBase/mobile/myday/vault'),
        headers: {
          'Accept': 'application/json',
          if (token != null) 'Authorization': 'Bearer $token',
        },
      );

      if (res.statusCode < 200 || res.statusCode >= 300) {
        throw Exception('HTTP ${res.statusCode}: ${res.body}');
      }

      final decoded = jsonDecode(res.body) as Map<String, dynamic>;
      final vault = Map<String, dynamic>.from(
        decoded['vault'] ?? _defaultVault(),
      );

      setState(() {
        _vault = _normalizeVault(vault);
        _loading = false;
      });
    } catch (e) {
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  Future<void> _putVault(Map<String, dynamic> vault) async {
    final token = await _token();

    final res = await http.put(
      Uri.parse('$_apiBase/mobile/myday/vault'),
      headers: {
        'Accept': 'application/json',
        'Content-Type': 'application/json',
        if (token != null) 'Authorization': 'Bearer $token',
      },
      body: jsonEncode({'vault_json': vault}),
    );

    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw Exception('PUT vault failed: HTTP ${res.statusCode} ${res.body}');
    }
  }

  Future<void> _deleteItem(_VaultDisplayItem item) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Delete?'),
        content: Text('Delete "${item.title}"?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );

    if (confirm != true) return;

    try {
      final vault = _normalizeVault(Map<String, dynamic>.from(_vault));

      if (widget.category == 'people') {
        final list = List<dynamic>.from(vault['people'] ?? []);
        if (item.editIndex != null) list.removeAt(item.editIndex!);
        vault['people'] = list;
      } else if (widget.category == 'important_dates') {
        final list = List<dynamic>.from(vault['important_dates'] ?? []);
        if (item.editIndex != null) list.removeAt(item.editIndex!);
        vault['important_dates'] = list;
      } else if (widget.category == 'custom_data') {
        final list = List<dynamic>.from(vault['custom_data'] ?? []);
        if (item.editIndex != null) list.removeAt(item.editIndex!);
        vault['custom_data'] = list;
      } else if (widget.category == 'documents') {
        final docs = Map<String, dynamic>.from(vault['documents'] ?? {});
        if (item.type == 'custom_document') {
          final list = List<dynamic>.from(docs['custom'] ?? []);
          if (item.editIndex != null) list.removeAt(item.editIndex!);
          docs['custom'] = list;
        } else {
          docs[item.type] = {};
        }
        vault['documents'] = docs;
      }

      await _putVault(vault);
      await _loadVault();

      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Deleted successfully')));
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Delete failed: $e')));
    }
  }

  Future<void> _openForm({
    required String type,
    required String title,
    Map<String, dynamic>? initialData,
    int? editIndex,
  }) async {
    final changed = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => VaultFormScreen(
          category: widget.category,
          type: type,
          title: title.replaceFirst('+ ', ''),
          initialData: initialData,
          editIndex: editIndex,
        ),
      ),
    );

    if (changed == true) _loadVault();
  }

  void _openTree(dynamic data, String title) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => VaultTreeScreen(title: title, data: data),
      ),
    );
  }

  List<_VaultDisplayItem> _displayItems() {
    final list = <_VaultDisplayItem>[];

    if (widget.category == 'people') {
      final people = (_vault['people'] as List?) ?? [];
      for (var i = 0; i < people.length; i++) {
        final item = Map<String, dynamic>.from(people[i] as Map);
        final data = Map<String, dynamic>.from(item['data'] ?? item);
        list.add(
          _VaultDisplayItem(
            title: _text(data['name'], fallback: item['title'] ?? 'Person'),
            subtitle: [
              _text(data['relationship']),
              _text(data['phone']),
            ].where((e) => e.isNotEmpty).join(' • '),
            icon: Icons.person_outline,
            type: 'person',
            initialData: item,
            editIndex: i,
          ),
        );
      }
    } else if (widget.category == 'important_dates') {
      final dates = (_vault['important_dates'] as List?) ?? [];
      for (var i = 0; i < dates.length; i++) {
        final item = Map<String, dynamic>.from(dates[i] as Map);
        final data = Map<String, dynamic>.from(item['data'] ?? item);
        list.add(
          _VaultDisplayItem(
            title: _text(data['event_name'], fallback: item['title'] ?? 'Date'),
            subtitle: _text(data['date']),
            icon: Icons.event_outlined,
            type: 'date',
            initialData: item,
            editIndex: i,
          ),
        );
      }
    } else if (widget.category == 'custom_data') {
      final custom = (_vault['custom_data'] as List?) ?? [];
      for (var i = 0; i < custom.length; i++) {
        final item = Map<String, dynamic>.from(custom[i] as Map);
        final data = Map<String, dynamic>.from(item['data'] ?? item);
        list.add(
          _VaultDisplayItem(
            title: _text(
              data['title'],
              fallback: item['title'] ?? 'Custom Data',
            ),
            subtitle: _text(data['value'], fallback: data['notes']),
            icon: Icons.extension_outlined,
            type: 'custom',
            initialData: item,
            editIndex: i,
          ),
        );
      }
    } else if (widget.category == 'documents') {
      final docs = Map<String, dynamic>.from(_vault['documents'] ?? {});

      for (final type in ['aadhaar', 'pan', 'passport', 'insurance']) {
        final raw = docs[type];
        if (raw is Map && raw.isNotEmpty) {
          final data = Map<String, dynamic>.from(raw);
          list.add(
            _VaultDisplayItem(
              title: _labelForType(type),
              subtitle: _documentSubtitle(type, data),
              icon: _iconForType(type),
              type: type,
              initialData: {
                'category': 'documents',
                'type': type,
                'title': _labelForType(type),
                'data': data,
              },
            ),
          );
        }
      }

      final customDocs = List<dynamic>.from(docs['custom'] ?? []);
      for (var i = 0; i < customDocs.length; i++) {
        final item = Map<String, dynamic>.from(customDocs[i] as Map);
        final data = Map<String, dynamic>.from(item['data'] ?? item);
        list.add(
          _VaultDisplayItem(
            title: _text(
              data['title'],
              fallback: data['document_type'] ?? item['title'] ?? 'Document',
            ),
            subtitle: [
              _text(data['document_type']),
              _text(data['number']),
              _text(data['expiry_date']),
            ].where((e) => e.isNotEmpty).join(' • '),
            icon: Icons.description_outlined,
            type: 'custom_document',
            initialData: item,
            editIndex: i,
          ),
        );
      }
    }

    return list;
  }

  List<_VaultDisplayItem> _filteredDisplayItems() {
    final query = _searchQuery.trim().toLowerCase();
    final items = _displayItems();
    if (query.isEmpty) return items;
    return items.where((item) {
      return item.title.toLowerCase().contains(query) ||
          item.subtitle.toLowerCase().contains(query) ||
          jsonEncode(item.initialData).toLowerCase().contains(query);
    }).toList();
  }

  List<_VaultItem> _filteredStaticItems() {
    final query = _searchQuery.trim().toLowerCase();

    var items = widget.items;

    // Documents screen lo duplicate Aadhaar/PAN cards raakunda saved fixed docs hide chestham
    if (widget.category == 'documents') {
      items = items.where((item) {
        if (item.type == 'custom_document') return true;
        return !_documentSaved(item.type);
      }).toList();
    }

    if (query.isEmpty) return items;

    return items.where((item) {
      return item.title.toLowerCase().contains(query) ||
          item.type.toLowerCase().contains(query);
    }).toList();
  }

  Map<String, dynamic>? _documentInitialData(String type) {
    final docs = Map<String, dynamic>.from(_vault['documents'] ?? {});
    if (type == 'custom_document') return null;

    final raw = docs[type];
    if (raw is Map && raw.isNotEmpty) {
      return {
        'category': 'documents',
        'type': type,
        'title': _labelForType(type),
        'data': Map<String, dynamic>.from(raw),
      };
    }
    return null;
  }

  bool _documentSaved(String type) {
    final docs = Map<String, dynamic>.from(_vault['documents'] ?? {});
    final raw = docs[type];
    return raw is Map && raw.isNotEmpty;
  }

  bool _hasSavedData() {
    if (widget.category == 'people')
      return ((_vault['people'] as List?) ?? []).isNotEmpty;
    if (widget.category == 'important_dates')
      return ((_vault['important_dates'] as List?) ?? []).isNotEmpty;
    if (widget.category == 'custom_data')
      return ((_vault['custom_data'] as List?) ?? []).isNotEmpty;
    if (widget.category == 'documents') {
      final docs = Map<String, dynamic>.from(_vault['documents'] ?? {});
      final hasFixedDoc = ['aadhaar', 'pan', 'passport', 'insurance'].any((
        key,
      ) {
        final raw = docs[key];
        return raw is Map && raw.isNotEmpty;
      });
      final hasCustomDocs = (docs['custom'] as List?)?.isNotEmpty ?? false;
      return hasFixedDoc || hasCustomDocs;
    }
    return false;
  }

  Future<void> _setOrChangePin() async {
    final pinController = TextEditingController();
    final confirmController = TextEditingController();
    final result = await showDialog<String>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Set Vault PIN'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: pinController,
              obscureText: true,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'PIN'),
            ),
            TextField(
              controller: confirmController,
              obscureText: true,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'Confirm PIN'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(
              context,
              pinController.text.trim() == confirmController.text.trim()
                  ? pinController.text.trim()
                  : '',
            ),
            child: const Text('Save'),
          ),
        ],
      ),
    );

    if (result == null) return;
    if (result.length < 4) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('PIN must be at least 4 digits and matching'),
        ),
      );
      return;
    }

    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_vaultPinKey, result);
    await prefs.setBool(_vaultLockEnabledKey, true);
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('Vault PIN enabled')));
  }

  Future<void> _disablePin() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_vaultLockEnabledKey, false);
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('Vault PIN disabled')));
  }

  @override
  Widget build(BuildContext context) {
    final savedItems = _filteredDisplayItems();
    final staticItems = _filteredStaticItems();
    final showEmptyState = !_loading && _error == null && !_hasSavedData();
    final noSearchResults =
        !_loading &&
        _error == null &&
        _searchQuery.trim().isNotEmpty &&
        savedItems.isEmpty &&
        staticItems.isEmpty;

    return Scaffold(
      backgroundColor: _bg,
      appBar: AppBar(
        backgroundColor: _bg,
        elevation: 0,
        foregroundColor: Colors.black87,
        title: Text(
          widget.title,
          style: const TextStyle(fontWeight: FontWeight.w800),
        ),
        actions: [
          PopupMenuButton<String>(
            onSelected: (value) {
              if (value == 'refresh') _loadVault();
              if (value == 'pin') _setOrChangePin();
              if (value == 'disable_pin') _disablePin();
            },
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'refresh', child: Text('Refresh')),
              PopupMenuItem(value: 'pin', child: Text('Set / Change PIN')),
              PopupMenuItem(value: 'disable_pin', child: Text('Disable PIN')),
            ],
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
          ? _ErrorView(message: _error!, onRetry: _loadVault)
          : ListView(
              padding: const EdgeInsets.all(18),
              children: [
                _searchBox(),
                const SizedBox(height: 14),
                if (showEmptyState && _searchQuery.trim().isEmpty)
                  _emptyStateCard(),
                if (noSearchResults) _noSearchResultsCard(),
                if (widget.category == 'important_dates' &&
                    savedItems.isNotEmpty &&
                    _searchQuery.trim().isEmpty)
                  const _SectionTitle('Upcoming'),

                ...savedItems.map(_savedCard),

                if (savedItems.isNotEmpty) const SizedBox(height: 8),

                ...staticItems.map(_staticCard),
              ],
            ),
    );
  }

  Widget _searchBox() {
    return TextField(
      onChanged: (value) => setState(() => _searchQuery = value),
      decoration: InputDecoration(
        hintText: 'Search ${widget.title}',
        prefixIcon: const Icon(Icons.search),
        suffixIcon: _searchQuery.isEmpty
            ? const Icon(Icons.tune, size: 20)
            : IconButton(
                onPressed: () => setState(() => _searchQuery = ''),
                icon: const Icon(Icons.close),
              ),
        filled: true,
        fillColor: Colors.white,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 18,
          vertical: 16,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(18),
          borderSide: BorderSide.none,
        ),
      ),
    );
  }

  Widget _emptyStateCard() {
    if (widget.category == 'people') {
      return const _InfoCard(
        icon: Icons.people_outline,
        title: 'No People added yet',
        subtitle: 'Save family, friends, doctors and emergency contacts.',
      );
    }

    if (widget.category == 'important_dates') {
      return const _InfoCard(
        icon: Icons.event_outlined,
        title: 'No Important Dates added yet',
        subtitle: 'Save birthdays, anniversaries, renewals and reminders.',
      );
    }

    if (widget.category == 'documents') {
      return const _InfoCard(
        icon: Icons.folder_copy_outlined,
        title: 'No Documents added yet',
        subtitle: 'Save Aadhaar, PAN, Passport, Insurance and more.',
      );
    }

    return const _InfoCard(
      icon: Icons.widgets_outlined,
      title: 'No Custom Data added yet',
      subtitle: 'Save WiFi password, IDs, serial numbers or anything useful.',
    );
  }

  Widget _noSearchResultsCard() {
    return _InfoCard(
      icon: Icons.search_off_outlined,
      title: 'No results found',
      subtitle: 'Try another search word.',
    );
  }

  Widget _savedCard(_VaultDisplayItem item) {
    final data = Map<String, dynamic>.from(item.initialData['data'] ?? {});

    if (widget.category == 'important_dates') {
      return _importantDateCard(item, data);
    }

    String badge = '';
    Color accent = _orange;
    String? avatarText;

    if (widget.category == 'people') {
      badge = _text(data['relationship']);
      accent = const Color(0xFF22A652);
      avatarText = _initials(item.title);
    } else if (widget.category == 'documents') {
      badge = 'Saved';
      accent = _orange;
    } else {
      accent = const Color(0xFF1976D2);
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: InkWell(
        borderRadius: BorderRadius.circular(22),
        onTap: () => _openForm(
          type: item.type,
          title: item.title,
          initialData: item.initialData,
          editIndex: item.editIndex,
        ),
        child: Stack(
          children: [
            _CardShell(
              icon: item.icon,
              title: item.title,
              subtitle: item.subtitle.isEmpty
                  ? 'Saved details available'
                  : item.subtitle,
              badgeText: badge.isEmpty ? null : badge,
              accentColor: accent,
              avatarText: avatarText,
              bottom: widget.category == 'people'
                  ? Row(
                      children: const [
                        Icon(Icons.call, size: 17, color: Color(0xFF229954)),
                        SizedBox(width: 6),
                        Text('Call'),
                        SizedBox(width: 24),
                        Icon(Icons.chat, size: 17, color: Color(0xFF229954)),
                        SizedBox(width: 6),
                        Text('WhatsApp'),
                      ],
                    )
                  : null,
            ),
            Positioned(
              right: 0,
              top: 0,
              child: PopupMenuButton<String>(
                onSelected: (value) {
                  if (value == 'edit') {
                    _openForm(
                      type: item.type,
                      title: item.title,
                      initialData: item.initialData,
                      editIndex: item.editIndex,
                    );
                  } else if (value == 'delete') {
                    _deleteItem(item);
                  }
                },
                itemBuilder: (_) => const [
                  PopupMenuItem(value: 'edit', child: Text('Edit')),
                  PopupMenuItem(value: 'delete', child: Text('Delete')),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _importantDateCard(_VaultDisplayItem item, Map<String, dynamic> data) {
    final dateText = _text(data['date']);
    final daysText = _daysUntilText(dateText);
    final prettyDate = _prettyVaultDate(dateText);
    final iconData = _importantDateIcon(item.title);
    final accent = _importantDateColor(item.title);

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: InkWell(
        borderRadius: BorderRadius.circular(22),
        onTap: () => _openForm(
          type: item.type,
          title: item.title,
          initialData: item.initialData,
          editIndex: item.editIndex,
        ),
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(22),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withOpacity(0.05),
                blurRadius: 18,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          child: Stack(
            children: [
              Row(
                children: [
                  Container(
                    width: 54,
                    height: 54,
                    decoration: BoxDecoration(
                      color: accent.withOpacity(0.13),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(iconData, color: accent, size: 26),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (daysText.isNotEmpty)
                          Container(
                            margin: const EdgeInsets.only(bottom: 6),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 9,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xFFFFEFE5),
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              daysText == 'Today' || daysText == 'Tomorrow'
                                  ? daysText
                                  : 'Upcoming',
                              style: const TextStyle(
                                color: _orange,
                                fontSize: 11,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                          ),
                        Text(
                          item.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 16.5,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                        const SizedBox(height: 5),
                        Text(
                          prettyDate.isEmpty ? dateText : prettyDate,
                          style: const TextStyle(
                            color: Colors.black54,
                            fontSize: 13,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Text(
                    daysText,
                    style: TextStyle(
                      color: accent,
                      fontSize: 12,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  const SizedBox(width: 20),
                  const Icon(Icons.chevron_right, color: Colors.black38),
                ],
              ),
              Positioned(
                right: -12,
                top: -12,
                child: PopupMenuButton<String>(
                  onSelected: (value) {
                    if (value == 'edit') {
                      _openForm(
                        type: item.type,
                        title: item.title,
                        initialData: item.initialData,
                        editIndex: item.editIndex,
                      );
                    } else if (value == 'delete') {
                      _deleteItem(item);
                    }
                  },
                  itemBuilder: (_) => const [
                    PopupMenuItem(value: 'edit', child: Text('Edit')),
                    PopupMenuItem(value: 'delete', child: Text('Delete')),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _staticCard(_VaultItem item) {
    final isDoc =
        widget.category == 'documents' && item.type != 'custom_document';
    final saved = isDoc && _documentSaved(item.type);
    final initialData = isDoc ? _documentInitialData(item.type) : null;

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: InkWell(
        borderRadius: BorderRadius.circular(22),
        onTap: () => _openForm(
          type: item.type,
          title: item.title,
          initialData: initialData,
        ),
        child: _CardShell(
          icon: item.icon,
          title: item.title,
          subtitle: saved ? 'Saved details available' : _staticSubtitle(item),
          badgeText: saved ? 'Saved' : null,
          accentColor: item.title.startsWith('+')
              ? _orange
              : const Color(0xFF1976D2),
        ),
      ),
    );
  }

  String _staticSubtitle(_VaultItem item) {
    if (item.type == 'person') return 'Save family, friends, contacts';
    if (item.type == 'date') return 'Birthdays, anniversaries, renewals';
    if (item.type == 'custom_document') {
      return 'DL, Voter ID, RC, Bank, Insurance etc.';
    }
    if (item.title == 'WiFi Password') return 'Home Network';
    if (item.title == 'Bike RC Number') return 'KA 03 AB 1234';
    if (item.title == 'Laptop Serial') return 'Device serial number';
    if (item.title == 'Gas Consumer No.') return 'Gas account details';
    if (item.title == '+ Add Anything')
      return 'Passwords, IDs, numbers, notes...';
    return 'Tap to add details';
  }
}

class VaultFormScreen extends StatefulWidget {
  final String category;
  final String type;
  final String title;
  final Map<String, dynamic>? initialData;
  final int? editIndex;

  const VaultFormScreen({
    super.key,
    required this.category,
    required this.type,
    required this.title,
    this.initialData,
    this.editIndex,
  });

  @override
  State<VaultFormScreen> createState() => _VaultFormScreenState();
}

class _VaultFormScreenState extends State<VaultFormScreen> {
  final _formKey = GlobalKey<FormState>();
  late final List<_VaultField> _fields;
  final Map<String, TextEditingController> _controllers = {};
  final Map<String, XFile?> _pickedImages = {};
  final Map<String, String> _existingImagePaths = {};
  final ImagePicker _imagePicker = ImagePicker();
  bool _saving = false;
  final FlutterTts _tts = FlutterTts();

  @override
  void initState() {
    super.initState();
    _fields = _fieldsFor(widget.type);
    final data = Map<String, dynamic>.from(widget.initialData?['data'] ?? {});

    for (final field in _fields) {
      if (field.inputType == _VaultInputType.image) {
        _pickedImages[field.key] = null;
        final existing = data[field.key];
        if (existing != null && existing.toString().isNotEmpty) {
          _existingImagePaths[field.key] = existing.toString();
        }
      } else {
        _controllers[field.key] = TextEditingController(
          text: data[field.key]?.toString() ?? '',
        );
      }
    }
  }

  @override
  void dispose() {
    for (final controller in _controllers.values) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<String?> _token() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString('auth_token') ??
        prefs.getString('token') ??
        prefs.getString('access_token');
  }

  Map<String, dynamic> _buildJsonWithImagePaths(
    Map<String, String> uploadedPaths,
  ) {
    return {
      'category': widget.category,
      'type': widget.type,
      'title': widget.title,
      'data': {
        for (final field in _fields)
          if (field.inputType == _VaultInputType.image)
            field.key:
                uploadedPaths[field.key] ?? _existingImagePaths[field.key] ?? ''
          else
            field.key: _controllers[field.key]!.text.trim(),
      },
    };
  }

  Future<void> _pickDate(_VaultField field) async {
    final picked = await showDatePicker(
      context: context,
      initialDate:
          DateTime.tryParse(_controllers[field.key]?.text ?? '') ??
          DateTime.now(),
      firstDate: DateTime(1900),
      lastDate: DateTime(2100),
    );

    if (picked == null) return;

    final value =
        '${picked.year.toString().padLeft(4, '0')}-${picked.month.toString().padLeft(2, '0')}-${picked.day.toString().padLeft(2, '0')}';
    _controllers[field.key]!.text = value;
  }

  Future<void> _pickImage(_VaultField field) async {
    final source = await showModalBottomSheet<ImageSource>(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.camera_alt_outlined),
              title: const Text('Take Photo'),
              onTap: () => Navigator.pop(context, ImageSource.camera),
            ),
            ListTile(
              leading: const Icon(Icons.photo_library_outlined),
              title: const Text('Choose from Gallery'),
              onTap: () => Navigator.pop(context, ImageSource.gallery),
            ),
          ],
        ),
      ),
    );

    if (source == null) return;

    final picked = await _imagePicker.pickImage(
      source: source,
      imageQuality: 75,
      maxWidth: 1600,
    );
    if (picked == null) return;

    setState(() => _pickedImages[field.key] = picked);
  }

  Future<Map<String, dynamic>> _getVault() async {
    final token = await _token();
    final res = await http.get(
      Uri.parse('$_apiBase/mobile/myday/vault'),
      headers: {
        'Accept': 'application/json',
        if (token != null) 'Authorization': 'Bearer $token',
      },
    );

    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw Exception('GET vault failed: HTTP ${res.statusCode} ${res.body}');
    }

    final decoded = jsonDecode(res.body) as Map<String, dynamic>;
    return _normalizeVault(
      Map<String, dynamic>.from(decoded['vault'] ?? _defaultVault()),
    );
  }

  Future<String> _uploadImage(String key, XFile file) async {
    final token = await _token();
    final folder = '${widget.category}/${widget.type}/$key';

    final request = http.MultipartRequest(
      'POST',
      Uri.parse('$_apiBase/mobile/myday/vault/upload'),
    );
    request.headers.addAll({
      'Accept': 'application/json',
      if (token != null) 'Authorization': 'Bearer $token',
    });
    request.fields['folder'] = folder;

    final bytes = await file.readAsBytes();
    request.files.add(
      http.MultipartFile.fromBytes('file', bytes, filename: file.name),
    );

    final streamed = await request.send();
    final res = await http.Response.fromStream(streamed);

    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw Exception('Upload failed: HTTP ${res.statusCode} ${res.body}');
    }

    final decoded = jsonDecode(res.body) as Map<String, dynamic>;
    return decoded['path'].toString();
  }

  Future<void> _putVault(Map<String, dynamic> vault) async {
    final token = await _token();
    final res = await http.put(
      Uri.parse('$_apiBase/mobile/myday/vault'),
      headers: {
        'Accept': 'application/json',
        'Content-Type': 'application/json',
        if (token != null) 'Authorization': 'Bearer $token',
      },
      body: jsonEncode({'vault_json': vault}),
    );

    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw Exception('PUT vault failed: HTTP ${res.statusCode} ${res.body}');
    }
  }

  void _mergeIntoVault(
    Map<String, dynamic> vault,
    Map<String, dynamic> itemJson,
  ) {
    final category = itemJson['category'].toString();
    final type = itemJson['type'].toString();
    final data = Map<String, dynamic>.from(itemJson['data'] ?? {});

    if (category == 'documents') {
      final docs = Map<String, dynamic>.from(vault['documents'] ?? {});
      if (type == 'custom_document') {
        final custom = List<dynamic>.from(docs['custom'] ?? []);
        if (widget.editIndex != null &&
            widget.editIndex! >= 0 &&
            widget.editIndex! < custom.length) {
          custom[widget.editIndex!] = itemJson;
        } else {
          custom.add(itemJson);
        }
        docs['custom'] = custom;
      } else {
        docs[type] = data;
      }
      vault['documents'] = docs;
      return;
    }

    if (category == 'people') {
      final people = List<dynamic>.from(vault['people'] ?? []);
      if (widget.editIndex != null &&
          widget.editIndex! >= 0 &&
          widget.editIndex! < people.length) {
        people[widget.editIndex!] = itemJson;
      } else {
        people.add(itemJson);
      }
      vault['people'] = people;
      return;
    }

    if (category == 'important_dates') {
      final dates = List<dynamic>.from(vault['important_dates'] ?? []);
      if (widget.editIndex != null &&
          widget.editIndex! >= 0 &&
          widget.editIndex! < dates.length) {
        dates[widget.editIndex!] = itemJson;
      } else {
        dates.add(itemJson);
      }
      vault['important_dates'] = dates;
      return;
    }

    final customData = List<dynamic>.from(vault['custom_data'] ?? []);
    if (widget.editIndex != null &&
        widget.editIndex! >= 0 &&
        widget.editIndex! < customData.length) {
      customData[widget.editIndex!] = itemJson;
    } else {
      customData.add(itemJson);
    }
    vault['custom_data'] = customData;
  }

  String _last4(String value) {
    final digits = value.replaceAll(RegExp(r'[^0-9A-Za-z]'), '');
    if (digits.length <= 4) return digits;
    return digits.substring(digits.length - 4);
  }

  Future<void> _readAloud() async {
    final name = _controllers['name']?.text.trim() ?? '';
    final dob = _controllers['dob']?.text.trim() ?? '';

    String speech = '';

    if (widget.type == 'aadhaar') {
      final aadhaar = _controllers['aadhaar_number']?.text.trim() ?? '';
      final last4 = _last4(aadhaar);

      speech =
          'This Aadhaar belongs to ${name.isEmpty ? "the user" : name}. '
          '${dob.isNotEmpty ? "Date of birth is $dob. " : ""}'
          '${last4.isNotEmpty ? "Aadhaar number ending with $last4." : ""}';
    } else if (widget.type == 'pan') {
      final pan = _controllers['pan_number']?.text.trim() ?? '';
      speech =
          'This PAN belongs to ${name.isEmpty ? "the user" : name}. '
          '${pan.isNotEmpty ? "PAN ending with ${_last4(pan)}." : ""}';
    } else if (widget.type == 'passport') {
      final passport = _controllers['passport_number']?.text.trim() ?? '';
      speech =
          'This passport belongs to ${name.isEmpty ? "the user" : name}. '
          '${passport.isNotEmpty ? "Passport number ending with ${_last4(passport)}." : ""}';
    } else {
      speech = '${widget.title} details are open.';
    }

    await _tts.setLanguage('en-IN');
    await _tts.setSpeechRate(0.45);
    await _tts.speak(speech);
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _saving = true);

    try {
      final uploadedPaths = <String, String>{};
      for (final entry in _pickedImages.entries) {
        final image = entry.value;
        if (image != null)
          uploadedPaths[entry.key] = await _uploadImage(entry.key, image);
      }

      final itemJson = _buildJsonWithImagePaths(uploadedPaths);
      final vault = await _getVault();
      _mergeIntoVault(vault, itemJson);
      await _putVault(vault);

      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Vault saved successfully')));
      Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Save failed: $e')));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _bg,
      appBar: AppBar(
        backgroundColor: _bg,
        elevation: 0,
        foregroundColor: Colors.black87,
        title: Text(
          widget.title,
          style: const TextStyle(fontWeight: FontWeight.w800),
        ),
      ),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.all(18),
          children: [
            Container(
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(22),
                border: Border.all(color: const Color(0xFFFFD7B5)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          '${widget.title} Details',
                          style: const TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: 'Read Aloud',
                        onPressed: _readAloud,
                        icon: const Icon(
                          Icons.volume_up_rounded,
                          color: _orange,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  ..._fields.map(_buildField),
                ],
              ),
            ),
            const SizedBox(height: 20),
            SizedBox(
              height: 52,
              child: ElevatedButton(
                onPressed: _saving ? null : _save,
                style: ElevatedButton.styleFrom(
                  backgroundColor: _orange,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(18),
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
                    : const Text(
                        'Save',
                        style: TextStyle(fontWeight: FontWeight.w800),
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildField(_VaultField field) {
    if (field.inputType == _VaultInputType.image)
      return _buildImageField(field);
    final controller = _controllers[field.key]!;

    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: TextFormField(
        controller: controller,
        readOnly: field.inputType == _VaultInputType.date,
        keyboardType: field.keyboardType,
        onTap: field.inputType == _VaultInputType.date
            ? () => _pickDate(field)
            : null,
        validator: field.required
            ? (value) => value == null || value.trim().isEmpty
                  ? '${field.label} is required'
                  : null
            : null,
        decoration: InputDecoration(
          labelText: field.label,
          hintText: field.hint,
          filled: true,
          fillColor: const Color(0xFFFFFBF7),
          suffixIcon: field.inputType == _VaultInputType.date
              ? const Icon(Icons.calendar_today_outlined)
              : null,
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(16)),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(16),
            borderSide: const BorderSide(color: Color(0xFFFFD7B5)),
          ),
        ),
      ),
    );
  }

  Widget _buildImageField(_VaultField field) {
    final picked = _pickedImages[field.key];
    final existing = _existingImagePaths[field.key];

    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () => _pickImage(field),
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: const Color(0xFFFFFBF7),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: const Color(0xFFFFD7B5)),
          ),
          child: Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: const Color(0xFFFFEFE5),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: const Icon(Icons.image_outlined, color: _orange),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      field.label,
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 15,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      picked != null
                          ? picked.name
                          : existing != null && existing.isNotEmpty
                          ? existing.split('/').last
                          : 'Tap to select image',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color:
                            picked == null &&
                                (existing == null || existing.isEmpty)
                            ? Colors.black45
                            : Colors.black87,
                        fontSize: 13,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                onPressed: () => _pickImage(field),
                icon: Icon(
                  picked == null && (existing == null || existing.isEmpty)
                      ? Icons.add_photo_alternate_outlined
                      : Icons.edit_outlined,
                  color: _orange,
                ),
              ),
              if (picked != null || (existing != null && existing.isNotEmpty))
                IconButton(
                  onPressed: () => setState(() {
                    _pickedImages[field.key] = null;
                    _existingImagePaths.remove(field.key);
                  }),
                  icon: const Icon(Icons.close, color: Colors.black45),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class VaultTreeScreen extends StatelessWidget {
  final String title;
  final dynamic data;

  const VaultTreeScreen({super.key, required this.title, required this.data});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _bg,
      appBar: AppBar(
        backgroundColor: _bg,
        elevation: 0,
        foregroundColor: Colors.black87,
        title: Text(title, style: const TextStyle(fontWeight: FontWeight.w800)),
      ),
      body: ListView(
        padding: const EdgeInsets.all(14),
        children: [_VaultTreeNode(name: title, value: data, level: 0)],
      ),
    );
  }
}

class _VaultTreeNode extends StatelessWidget {
  final String name;
  final dynamic value;
  final int level;

  const _VaultTreeNode({
    required this.name,
    required this.value,
    required this.level,
  });

  @override
  Widget build(BuildContext context) {
    if (value is Map) {
      final map = Map<String, dynamic>.from(value as Map);
      return Card(
        child: ExpansionTile(
          initiallyExpanded: level < 1,
          leading: const Icon(Icons.folder_outlined, color: _orange),
          title: Text(
            name,
            style: const TextStyle(fontWeight: FontWeight.w800),
          ),
          subtitle: Text('${map.length} fields'),
          children: map.entries
              .map(
                (entry) => Padding(
                  padding: EdgeInsets.only(left: 12.0 + (level * 8)),
                  child: _VaultTreeNode(
                    name: entry.key,
                    value: entry.value,
                    level: level + 1,
                  ),
                ),
              )
              .toList(),
        ),
      );
    }

    if (value is List) {
      final list = List<dynamic>.from(value as List);
      return Card(
        child: ExpansionTile(
          initiallyExpanded: level < 1,
          leading: const Icon(Icons.list_alt_outlined, color: _orange),
          title: Text(
            name,
            style: const TextStyle(fontWeight: FontWeight.w800),
          ),
          subtitle: Text('${list.length} items'),
          children: [
            for (var i = 0; i < list.length; i++)
              Padding(
                padding: EdgeInsets.only(left: 12.0 + (level * 8)),
                child: _VaultTreeNode(
                  name: 'Item ${i + 1}',
                  value: list[i],
                  level: level + 1,
                ),
              ),
          ],
        ),
      );
    }

    return ListTile(
      contentPadding: EdgeInsets.only(left: 16.0 + (level * 12), right: 16),
      leading: const Icon(Icons.label_outline, color: Colors.black45),
      title: Text(name, style: const TextStyle(fontWeight: FontWeight.w700)),
      subtitle: Text(
        value?.toString().isEmpty ?? true ? '-' : value.toString(),
      ),
    );
  }
}

List<_VaultField> _fieldsFor(String type) {
  switch (type) {
    case 'aadhaar':
      return const [
        _VaultField('name', 'Name', required: true),
        _VaultField(
          'aadhaar_number',
          'Aadhaar Number',
          hint: 'XXXX XXXX XXXX',
          keyboardType: TextInputType.number,
        ),
        _VaultField('dob', 'DOB', inputType: _VaultInputType.date),
        _VaultField('notes', 'Notes'),
        _VaultField(
          'front_image',
          'Front Image',
          inputType: _VaultInputType.image,
        ),
        _VaultField(
          'back_image',
          'Back Image',
          inputType: _VaultInputType.image,
        ),
      ];
    case 'pan':
      return const [
        _VaultField('name', 'Name', required: true),
        _VaultField('pan_number', 'PAN Number', hint: 'ABCDE1234F'),
        _VaultField('dob', 'DOB', inputType: _VaultInputType.date),
        _VaultField('notes', 'Notes'),
        _VaultField('image', 'PAN Image', inputType: _VaultInputType.image),
      ];
    case 'passport':
      return const [
        _VaultField('name', 'Name'),
        _VaultField('passport_number', 'Passport Number', required: true),
        _VaultField('country', 'Country'),
        _VaultField(
          'issue_date',
          'Issue Date',
          inputType: _VaultInputType.date,
        ),
        _VaultField(
          'expiry_date',
          'Expiry Date',
          inputType: _VaultInputType.date,
        ),
        _VaultField('notes', 'Notes'),
        _VaultField(
          'image',
          'Passport Image',
          inputType: _VaultInputType.image,
        ),
      ];
    case 'insurance':
      return const [
        _VaultField('policy_name', 'Policy Name', required: true),
        _VaultField('policy_number', 'Policy Number'),
        _VaultField('provider', 'Provider / Company'),
        _VaultField(
          'expiry_date',
          'Expiry Date',
          inputType: _VaultInputType.date,
        ),
        _VaultField('nominee', 'Nominee'),
        _VaultField('notes', 'Notes'),
        _VaultField(
          'document_image',
          'Document Image',
          inputType: _VaultInputType.image,
        ),
      ];
    case 'custom_document':
      return const [
        _VaultField('document_type', 'Document Type', required: true),
        _VaultField('title', 'Title', required: true),
        _VaultField('number', 'Number / ID'),
        _VaultField(
          'expiry_date',
          'Expiry Date',
          inputType: _VaultInputType.date,
        ),
        _VaultField('notes', 'Notes'),
        _VaultField(
          'image',
          'Document Image',
          inputType: _VaultInputType.image,
        ),
      ];
    case 'person':
      return const [
        _VaultField('name', 'Name', required: true),
        _VaultField('relationship', 'Relationship'),
        _VaultField('dob', 'DOB', inputType: _VaultInputType.date),
        _VaultField('phone', 'Phone', keyboardType: TextInputType.phone),
        _VaultField('blood_group', 'Blood Group'),
        _VaultField('notes', 'Notes'),
        _VaultField('photo', 'Photo', inputType: _VaultInputType.image),
      ];
    case 'date':
      return const [
        _VaultField('event_name', 'Event Name', required: true),
        _VaultField(
          'date',
          'Date',
          inputType: _VaultInputType.date,
          required: true,
        ),
        _VaultField('reminder', 'Reminder Note'),
        _VaultField('notes', 'Notes'),
      ];
    default:
      return const [
        _VaultField('title', 'Title', required: true),
        _VaultField('value', 'Value / Details'),
        _VaultField('notes', 'Notes'),
        _VaultField('image', 'Image', inputType: _VaultInputType.image),
      ];
  }
}

class _SectionTitle extends StatelessWidget {
  final String title;

  const _SectionTitle(this.title);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 4, bottom: 10, top: 2),
      child: Text(
        title,
        style: const TextStyle(
          color: _orange,
          fontSize: 14,
          fontWeight: FontWeight.w900,
        ),
      ),
    );
  }
}

class _CardShell extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final String? badgeText;
  final Color accentColor;
  final Widget? trailing;
  final Widget? bottom;
  final String? avatarText;

  const _CardShell({
    required this.icon,
    required this.title,
    required this.subtitle,
    this.badgeText,
    this.accentColor = _orange,
    this.trailing,
    this.bottom,
    this.avatarText,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(22),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.05),
            blurRadius: 18,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Column(
        children: [
          Row(
            children: [
              Container(
                width: 52,
                height: 52,
                decoration: BoxDecoration(
                  color: accentColor.withOpacity(0.13),
                  shape: BoxShape.circle,
                ),
                child: Center(
                  child: avatarText != null
                      ? Text(
                          avatarText!,
                          style: TextStyle(
                            color: accentColor,
                            fontSize: 20,
                            fontWeight: FontWeight.w900,
                          ),
                        )
                      : Icon(icon, color: accentColor, size: 25),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w900,
                              color: Color(0xFF1F1F1F),
                            ),
                          ),
                        ),
                        if (badgeText != null)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 5,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xFFE8F8EE),
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              badgeText!,
                              style: const TextStyle(
                                color: Color(0xFF179847),
                                fontSize: 11,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 5),
                    Text(
                      subtitle,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.black54,
                        fontSize: 13,
                        height: 1.25,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              trailing ??
                  const Icon(Icons.chevron_right, color: Colors.black38),
            ],
          ),
          if (bottom != null) ...[
            const SizedBox(height: 14),
            const Divider(height: 1, color: Color(0xFFF1E8DE)),
            const SizedBox(height: 10),
            bottom!,
          ],
        ],
      ),
    );
  }
}

class _InfoCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;

  const _InfoCard({
    required this.icon,
    required this.title,
    required this.subtitle,
  });

  @override
  Widget build(BuildContext context) {
    final isCustom = title.toLowerCase().contains('custom');

    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          gradient: isCustom
              ? const LinearGradient(
                  colors: [Color(0xFFF6EFFF), Color(0xFFFFFFFF)],
                )
              : null,
          color: isCustom ? null : Colors.white,
          borderRadius: BorderRadius.circular(22),
          border: Border.all(
            color: isCustom ? const Color(0xFFDCC8FF) : const Color(0xFFF0E5DA),
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(0.04),
              blurRadius: 16,
              offset: const Offset(0, 8),
            ),
          ],
        ),
        child: Row(
          children: [
            Container(
              width: 52,
              height: 52,
              decoration: BoxDecoration(
                color: isCustom
                    ? const Color(0xFFEEE4FF)
                    : const Color(0xFFFFEFE5),
                shape: BoxShape.circle,
              ),
              child: Icon(
                icon,
                color: isCustom ? const Color(0xFF7B3FF2) : _orange,
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      fontSize: 15.5,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  const SizedBox(height: 5),
                  Text(
                    subtitle,
                    style: const TextStyle(
                      color: Colors.black54,
                      fontSize: 13,
                      height: 1.25,
                    ),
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

// class _InfoCard extends StatelessWidget {
//   final IconData icon;
//   final String title;
//   final String subtitle;

//   const _InfoCard({
//     required this.icon,
//     required this.title,
//     required this.subtitle,
//   });

//   @override
//   Widget build(BuildContext context) {
//     return Padding(
//       padding: const EdgeInsets.only(bottom: 14),
//       child: Container(
//         padding: const EdgeInsets.all(18),
//         decoration: BoxDecoration(
//           color: Colors.white,
//           borderRadius: BorderRadius.circular(20),
//           border: Border.all(color: const Color(0xFFFFD7B5)),
//         ),
//         child: Row(
//           children: [
//             Container(
//               width: 46,
//               height: 46,
//               decoration: BoxDecoration(
//                 color: const Color(0xFFFFEFE5),
//                 borderRadius: BorderRadius.circular(14),
//               ),
//               child: Icon(icon, color: _orange),
//             ),
//             const SizedBox(width: 16),
//             Expanded(
//               child: Column(
//                 crossAxisAlignment: CrossAxisAlignment.start,
//                 children: [
//                   Text(
//                     title,
//                     style: const TextStyle(
//                       fontSize: 16,
//                       fontWeight: FontWeight.w800,
//                     ),
//                   ),
//                   const SizedBox(height: 4),
//                   Text(
//                     subtitle,
//                     style: const TextStyle(color: Colors.black54, fontSize: 13),
//                   ),
//                 ],
//               ),
//             ),
//           ],
//         ),
//       ),
//     );
//   }
// }

class _ErrorView extends StatelessWidget {
  final String message;
  final VoidCallback onRetry;

  const _ErrorView({required this.message, required this.onRetry});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.error_outline, color: Colors.redAccent, size: 42),
            const SizedBox(height: 12),
            Text(message, textAlign: TextAlign.center),
            const SizedBox(height: 16),
            ElevatedButton(onPressed: onRetry, child: const Text('Retry')),
          ],
        ),
      ),
    );
  }
}

class _VaultDisplayItem {
  final String title;
  final String subtitle;
  final IconData icon;
  final String type;
  final Map<String, dynamic> initialData;
  final int? editIndex;

  const _VaultDisplayItem({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.type,
    required this.initialData,
    this.editIndex,
  });
}

class _VaultItem {
  final String title;
  final IconData icon;
  final String type;

  const _VaultItem(this.title, this.icon, this.type);
}

class _VaultField {
  final String key;
  final String label;
  final String? hint;
  final bool required;
  final TextInputType keyboardType;
  final _VaultInputType inputType;

  const _VaultField(
    this.key,
    this.label, {
    this.hint,
    this.required = false,
    this.keyboardType = TextInputType.text,
    this.inputType = _VaultInputType.text,
  });
}

enum _VaultInputType { text, date, image }

String _text(dynamic value, {dynamic fallback = ''}) {
  final text = value?.toString() ?? fallback?.toString() ?? '';
  return text.trim();
}

String _initials(String name) {
  final parts = name.trim().split(RegExp(r'\s+'));
  if (parts.isEmpty || parts.first.isEmpty) return '?';
  if (parts.length == 1) return parts.first[0].toUpperCase();
  return '${parts[0][0]}${parts[1][0]}'.toUpperCase();
}

String _daysUntilText(dynamic rawDate) {
  final text = _text(rawDate);
  if (text.isEmpty) return '';

  DateTime? date;
  try {
    date = DateTime.parse(text);
  } catch (_) {
    return '';
  }

  final now = DateTime.now();
  var target = DateTime(now.year, date.month, date.day);

  if (target.isBefore(DateTime(now.year, now.month, now.day))) {
    target = DateTime(now.year + 1, date.month, date.day);
  }

  final days = target.difference(DateTime(now.year, now.month, now.day)).inDays;

  if (days == 0) return 'Today';
  if (days == 1) return 'Tomorrow';
  return 'In $days days';
}

String _prettyVaultDate(dynamic rawDate) {
  final text = _text(rawDate);
  if (text.isEmpty) return '';

  try {
    final date = DateTime.parse(text);
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    const days = [
      'Monday',
      'Tuesday',
      'Wednesday',
      'Thursday',
      'Friday',
      'Saturday',
      'Sunday',
    ];

    return '${date.day} ${months[date.month - 1]} ${date.year} • ${days[date.weekday - 1]}';
  } catch (_) {
    return text;
  }
}

IconData _importantDateIcon(String title) {
  final t = title.toLowerCase();

  if (t.contains('birthday')) return Icons.cake_outlined;
  if (t.contains('anniversary') || t.contains('wedding')) {
    return Icons.card_giftcard_outlined;
  }
  if (t.contains('passport')) return Icons.flight_takeoff_outlined;
  if (t.contains('insurance')) return Icons.event_available_outlined;

  return Icons.event_outlined;
}

Color _importantDateColor(String title) {
  final t = title.toLowerCase();

  if (t.contains('birthday')) return const Color(0xFFE84D4D);
  if (t.contains('anniversary') || t.contains('wedding')) {
    return const Color(0xFF22A652);
  }
  if (t.contains('passport')) return const Color(0xFF7B3FF2);

  return _orange;
}

IconData _iconForType(String type) {
  switch (type) {
    case 'aadhaar':
      return Icons.badge_outlined;
    case 'pan':
      return Icons.credit_card_outlined;
    case 'passport':
      return Icons.flight_takeoff_outlined;
    case 'insurance':
      return Icons.health_and_safety_outlined;
    default:
      return Icons.description_outlined;
  }
}

String _labelForType(String type) {
  switch (type) {
    case 'aadhaar':
      return 'Aadhaar';
    case 'pan':
      return 'PAN';
    case 'passport':
      return 'Passport';
    case 'insurance':
      return 'Insurance';
    default:
      return type;
  }
}

String _documentSubtitle(String type, Map<String, dynamic> data) {
  if (type == 'aadhaar')
    return [
      _text(data['name']),
      _text(data['aadhaar_number']),
    ].where((e) => e.isNotEmpty).join(' • ');
  if (type == 'pan')
    return [
      _text(data['name']),
      _text(data['pan_number']),
    ].where((e) => e.isNotEmpty).join(' • ');
  if (type == 'passport')
    return [
      _text(data['name']),
      _text(data['passport_number']),
      _text(data['expiry_date']),
    ].where((e) => e.isNotEmpty).join(' • ');
  if (type == 'insurance')
    return [
      _text(data['policy_name']),
      _text(data['policy_number']),
      _text(data['expiry_date']),
    ].where((e) => e.isNotEmpty).join(' • ');
  return 'Saved details available';
}

Map<String, dynamic> _defaultVault() {
  return {
    'people': [],
    'important_dates': [],
    'documents': {
      'aadhaar': {},
      'pan': {},
      'passport': {},
      'insurance': {},
      'custom': [],
    },
    'custom_data': [],
  };
}

Map<String, dynamic> _normalizeVault(Map<String, dynamic> vault) {
  final def = _defaultVault();
  final normalized = Map<String, dynamic>.from(def)..addAll(vault);

  final docs = Map<String, dynamic>.from(def['documents'] as Map);
  if (vault['documents'] is Map) {
    docs.addAll(Map<String, dynamic>.from(vault['documents'] as Map));
  }
  docs['custom'] = List<dynamic>.from(docs['custom'] ?? []);
  for (final key in ['aadhaar', 'pan', 'passport', 'insurance']) {
    if (docs[key] is! Map) docs[key] = {};
  }
  normalized['documents'] = docs;

  normalized['people'] = List<dynamic>.from(normalized['people'] ?? []);
  normalized['important_dates'] = List<dynamic>.from(
    normalized['important_dates'] ?? [],
  );
  normalized['custom_data'] = List<dynamic>.from(
    normalized['custom_data'] ?? [],
  );

  return normalized;
}
