import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:share_plus/share_plus.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:dayli/screens/myday/vault_screens.dart';
import 'package:dayli/screens/myday/myday_assistant_screen.dart';

class TabMyDay extends StatefulWidget {
  const TabMyDay({super.key});

  @override
  State<TabMyDay> createState() => _TabMyDayState();
}

class _TabMyDayState extends State<TabMyDay> {
  final _colors = _MyDayColors();
  final FlutterTts _flutterTts = FlutterTts();
  bool _isSpeaking = false;

  static const String _apiBase = String.fromEnvironment(
    'API_BASE',
    defaultValue: 'http://localhost:8000/api',
  );

  int _selectedModule = 0;
  bool _loading = true;
  bool _savingLikes = false;
  bool _savingNote = false;
  bool _savingTodo = false;
  bool _savingRoutine = false;
  String? _error;

  Map<String, dynamic> _data = <String, dynamic>{};
  List<dynamic> _apiFeedItems = <dynamic>[];
  bool _feedLoading = false;
  String? _feedError;
  List<dynamic> _likeOptions = <dynamic>[];
  Map<String, dynamic>? _myDayAd;
  bool _adLoading = false;
  bool _adImpressionSent = false;
  final Set<String> _selectedLikeKeys = <String>{};
  final Set<String> _hidingLikeKeys = <String>{};

  final List<_MyDayModule> _modules = const [
    _MyDayModule('Likes', Icons.favorite_rounded),
    _MyDayModule('Notes', Icons.sticky_note_2_rounded),
    _MyDayModule('Todos', Icons.check_circle_rounded),
    _MyDayModule(
      'Routines',
      Icons.event_repeat_rounded,
    ), // <-- Clearer calendar-repeat icon for routines/habits
    _MyDayModule('Vault', Icons.lock_rounded),
  ];
  @override
  void initState() {
    super.initState();
    _configureTts();
    _loadMyDay();
    _loadMyDayAd();
  }

  Future<void> _configureTts() async {
    await _flutterTts.setLanguage('en-IN');
    await _flutterTts.setSpeechRate(0.45);
    await _flutterTts.setPitch(1.0);
    await _flutterTts.awaitSpeakCompletion(true);

    _flutterTts.setStartHandler(() {
      if (mounted) setState(() => _isSpeaking = true);
    });

    _flutterTts.setCompletionHandler(() {
      if (mounted) setState(() => _isSpeaking = false);
    });

    _flutterTts.setCancelHandler(() {
      if (mounted) setState(() => _isSpeaking = false);
    });

    _flutterTts.setErrorHandler((message) {
      if (mounted) {
        setState(() => _isSpeaking = false);
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Read aloud failed: $message')));
      }
    });
  }

  @override
  void dispose() {
    _flutterTts.stop();
    super.dispose();
  }

  Future<String?> _token() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString('auth_token');
  }

  Future<Map<String, String>> _headers() async {
    final token = await _token();
    return <String, String>{
      'Accept': 'application/json',
      'Content-Type': 'application/json',
      if (token != null && token.isNotEmpty) 'Authorization': 'Bearer $token',
    };
  }

  Future<Map<String, String>> _locationParams() async {
    final prefs = await SharedPreferences.getInstance();

    final lat = prefs.getDouble('customer_lat');
    final lng = prefs.getDouble('customer_lng');
    final city = prefs.getString('customer_city');
    debugPrint('MY DAY LOCATION => lat=$lat, lng=$lng');

    if (lat == null || lng == null) {
      return <String, String>{
        'city': city?.isNotEmpty == true ? city! : 'Nandyal',
      };
    }

    return <String, String>{
      'lat': lat.toString(),
      'lng': lng.toString(),
      'city': city?.isNotEmpty == true ? city! : 'Current Location',
    };
  }

  Future<void> _loadMyDay() async {
    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final locationParams = await _locationParams();

      final uri = Uri.parse(
        '$_apiBase/mobile/my-day',
      ).replace(queryParameters: locationParams);

      debugPrint('MY DAY URL => $uri');

      final res = await http
          .get(uri, headers: await _headers())
          .timeout(const Duration(seconds: 15));

      if (res.statusCode != 200) {
        throw Exception('MyDay API failed: HTTP ${res.statusCode}');
      }

      final decoded = jsonDecode(res.body) as Map<String, dynamic>;

      final data = decoded['data'];
      if (data is! Map<String, dynamic>) {
        throw Exception('Invalid MyDay response');
      }

      if (!mounted) return;
      setState(() {
        _data = data;
        _loading = false;
      });

      if (_likes.isEmpty) {
        await _loadLikeOptions();
      } else {
        await _loadLiveFeed();
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  Future<void> _loadMyDayAd() async {
    setState(() {
      _adLoading = true;
    });

    try {
      final res = await http
          .get(
            Uri.parse('$_apiBase/mobile/ads?placement=myday_likes'),
            headers: await _headers(),
          )
          .timeout(const Duration(seconds: 15));

      if (res.statusCode != 200) {
        throw Exception('Ad API failed: HTTP ${res.statusCode}');
      }

      final decoded = jsonDecode(res.body) as Map<String, dynamic>;
      final data = decoded['data'];

      if (!mounted) return;

      setState(() {
        _myDayAd = data is Map<String, dynamic> ? data : null;
        _adLoading = false;
      });

      if (_myDayAd != null && !_adImpressionSent) {
        await _trackAdImpression();
      }
    } catch (e) {
      debugPrint('MY DAY AD ERROR => $e');

      if (!mounted) return;

      setState(() {
        _myDayAd = null;
        _adLoading = false;
      });
    }
  }

  Future<void> _trackAdImpression() async {
    final ad = _myDayAd;
    if (ad == null) return;

    final id = ad['id'];
    if (id == null) return;

    _adImpressionSent = true;

    try {
      await http.post(
        Uri.parse('$_apiBase/mobile/ads/$id/impression'),
        headers: await _headers(),
      );
    } catch (e) {
      debugPrint('AD IMPRESSION ERROR => $e');
    }
  }

  Future<void> _handleAdClick() async {
    final ad = _myDayAd;
    if (ad == null) return;

    final id = ad['id'];

    if (id != null) {
      try {
        await http.post(
          Uri.parse('$_apiBase/mobile/ads/$id/click'),
          headers: await _headers(),
        );
      } catch (e) {
        debugPrint('AD CLICK ERROR => $e');
      }
    }

    final actionType = _text(ad['action_type']);
    final actionValue = _text(ad['action_value']);

    if (actionType == 'internal_route' && actionValue == 'shop') {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt('dashboard_tab_index', 2);

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Open Shop from bottom menu')),
      );
    }
  }

  Future<void> _loadLikeOptions() async {
    try {
      final res = await http
          .get(
            Uri.parse('$_apiBase/mobile/my-day/likes/options'),
            headers: await _headers(),
          )
          .timeout(const Duration(seconds: 15));

      if (res.statusCode != 200) return;

      final decoded = jsonDecode(res.body) as Map<String, dynamic>;
      final data = decoded['data'];

      if (!mounted) return;
      setState(() {
        _likeOptions = data is List ? data : <dynamic>[];
      });
    } catch (_) {}
  }

  Future<void> _loadLiveFeed() async {
    final keys = _likes
        .map((item) => _text(_asMap(item)['interest_key']))
        .where((key) => key.isNotEmpty)
        .toList();

    if (keys.isEmpty) return;

    setState(() {
      _feedLoading = true;
      _feedError = null;
    });

    try {
      final locationParams = await _locationParams();

      final uri = Uri.parse(
        '$_apiBase/mobile/myday/feed',
      ).replace(queryParameters: {'keys': keys.join(','), ...locationParams});

      debugPrint('MY DAY FEED URL => $uri');

      final res = await http
          .get(uri, headers: await _headers())
          .timeout(const Duration(seconds: 30));

      if (res.statusCode != 200) {
        throw Exception('Live feed failed: HTTP ${res.statusCode}');
      }

      final decoded = jsonDecode(res.body) as Map<String, dynamic>;
      final items = decoded['items'] ?? decoded['data'];

      if (!mounted) return;
      setState(() {
        _apiFeedItems = items is List ? items : <dynamic>[];
        _feedLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _feedError = 'Today feed is taking time. Please refresh.';
        _feedLoading = false;
      });
    }
  }

  Future<void> _saveLikes() async {
    if (_selectedLikeKeys.length < 3) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Select at least 3 likes')));
      return;
    }

    setState(() => _savingLikes = true);

    try {
      final res = await http
          .post(
            Uri.parse('$_apiBase/mobile/my-day/likes'),
            headers: await _headers(),
            body: jsonEncode({'likes': _selectedLikeKeys.toList()}),
          )
          .timeout(const Duration(seconds: 15));

      if (res.statusCode != 200) {
        throw Exception('Save likes failed: HTTP ${res.statusCode}');
      }

      await _loadMyDay();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(e.toString())));
    } finally {
      if (mounted) setState(() => _savingLikes = false);
    }
  }

  Future<void> _saveNote({
    int? id,
    required String title,
    String? body,
    bool isPinned = false,
  }) async {
    if (title.trim().isEmpty) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Note title is required')));
      return;
    }

    setState(() => _savingNote = true);

    try {
      final isEdit = id != null;
      final uri = Uri.parse(
        isEdit
            ? '$_apiBase/mobile/my-day/notes/$id'
            : '$_apiBase/mobile/my-day/notes',
      );

      final payload = {
        'title': title.trim(),
        'body': body?.trim(),
        'color': 'peach',
        'icon': 'note',
        'is_pinned': isPinned,
      };

      final res = isEdit
          ? await http
                .put(uri, headers: await _headers(), body: jsonEncode(payload))
                .timeout(const Duration(seconds: 15))
          : await http
                .post(uri, headers: await _headers(), body: jsonEncode(payload))
                .timeout(const Duration(seconds: 15));

      if (res.statusCode != 200) {
        throw Exception('Save note failed: HTTP ${res.statusCode}');
      }

      if (mounted) Navigator.of(context).pop();
      await _loadMyDay();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(e.toString())));
    } finally {
      if (mounted) setState(() => _savingNote = false);
    }
  }

  Future<void> _deleteNote(int id) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete note?'),
        content: const Text('This note will be removed from MyDay.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(context).pop(true),
            style: ElevatedButton.styleFrom(
              backgroundColor: _colors.orange,
              foregroundColor: Colors.white,
            ),
            child: const Text('Delete'),
          ),
        ],
      ),
    );

    if (confirm != true) return;

    try {
      final res = await http
          .delete(
            Uri.parse('$_apiBase/mobile/my-day/notes/$id'),
            headers: await _headers(),
          )
          .timeout(const Duration(seconds: 15));

      if (res.statusCode != 200) {
        throw Exception('Delete note failed: HTTP ${res.statusCode}');
      }

      await _loadMyDay();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(e.toString())));
    }
  }

  Future<void> _saveTodo({
    int? id,
    required String title,
    String? description,
    String priority = 'normal',
  }) async {
    if (title.trim().isEmpty) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Todo title is required')));
      return;
    }

    setState(() => _savingTodo = true);

    try {
      final isEdit = id != null;
      final uri = Uri.parse(
        isEdit
            ? '$_apiBase/mobile/my-day/todos/$id'
            : '$_apiBase/mobile/my-day/todos',
      );

      final payload = {
        'title': title.trim(),
        'description': description?.trim(),
        'priority': priority,
        'status': 'pending',
      };

      final res = isEdit
          ? await http
                .put(uri, headers: await _headers(), body: jsonEncode(payload))
                .timeout(const Duration(seconds: 15))
          : await http
                .post(uri, headers: await _headers(), body: jsonEncode(payload))
                .timeout(const Duration(seconds: 15));

      if (res.statusCode != 200) {
        throw Exception('Save todo failed: HTTP ${res.statusCode}');
      }

      if (mounted) Navigator.of(context).pop();
      await _loadMyDay();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(e.toString())));
    } finally {
      if (mounted) setState(() => _savingTodo = false);
    }
  }

  Future<void> _completeTodo(int id) async {
    try {
      final res = await http
          .post(
            Uri.parse('$_apiBase/mobile/my-day/todos/$id/complete'),
            headers: await _headers(),
          )
          .timeout(const Duration(seconds: 15));

      if (res.statusCode != 200) {
        throw Exception('Complete todo failed: HTTP ${res.statusCode}');
      }

      await _loadMyDay();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(e.toString())));
    }
  }

  Future<void> _reopenTodo(int id) async {
    try {
      final res = await http
          .post(
            Uri.parse('$_apiBase/mobile/my-day/todos/$id/reopen'),
            headers: await _headers(),
          )
          .timeout(const Duration(seconds: 15));

      if (res.statusCode != 200) {
        throw Exception('Reopen todo failed: HTTP ${res.statusCode}');
      }

      await _loadMyDay();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(e.toString())));
    }
  }

  Future<void> _deleteTodo(int id) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete todo?'),
        content: const Text('This todo will be removed from MyDay.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(context).pop(true),
            style: ElevatedButton.styleFrom(
              backgroundColor: _colors.orange,
              foregroundColor: Colors.white,
            ),
            child: const Text('Delete'),
          ),
        ],
      ),
    );

    if (confirm != true) return;

    try {
      final res = await http
          .delete(
            Uri.parse('$_apiBase/mobile/my-day/todos/$id'),
            headers: await _headers(),
          )
          .timeout(const Duration(seconds: 15));

      if (res.statusCode != 200) {
        throw Exception('Delete todo failed: HTTP ${res.statusCode}');
      }

      await _loadMyDay();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(e.toString())));
    }
  }

  Future<void> _saveRoutine({
    int? id,
    required String title,
    String? description,
    String frequencyType = 'daily',
    String? timeOfDay,
  }) async {
    if (title.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Routine title is required')),
      );
      return;
    }

    setState(() => _savingRoutine = true);

    try {
      final isEdit = id != null;
      final uri = Uri.parse(
        isEdit
            ? '$_apiBase/mobile/my-day/routines/$id'
            : '$_apiBase/mobile/my-day/routines',
      );

      final payload = {
        'title': title.trim(),
        'description': description?.trim(),
        'icon': 'routine',
        'frequency_type': frequencyType,
        'time_of_day': (timeOfDay == null || timeOfDay.trim().isEmpty)
            ? null
            : timeOfDay.trim(),
        'is_active': true,
      };

      final res = isEdit
          ? await http
                .put(uri, headers: await _headers(), body: jsonEncode(payload))
                .timeout(const Duration(seconds: 15))
          : await http
                .post(uri, headers: await _headers(), body: jsonEncode(payload))
                .timeout(const Duration(seconds: 15));

      if (res.statusCode != 200) {
        throw Exception('Save routine failed: HTTP ${res.statusCode}');
      }

      if (mounted) Navigator.of(context).pop();
      await _loadMyDay();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(e.toString())));
    } finally {
      if (mounted) setState(() => _savingRoutine = false);
    }
  }

  Future<void> _completeRoutine(int id) async {
    await _routineAction(id, 'complete');
  }

  Future<void> _skipRoutine(int id) async {
    await _routineAction(id, 'skip');
  }

  Future<void> _reopenRoutine(int id) async {
    await _routineAction(id, 'reopen');
  }

  Future<void> _routineAction(int id, String action) async {
    try {
      final res = await http
          .post(
            Uri.parse('$_apiBase/mobile/my-day/routines/$id/$action'),
            headers: await _headers(),
          )
          .timeout(const Duration(seconds: 15));

      if (res.statusCode != 200) {
        throw Exception('Routine $action failed: HTTP ${res.statusCode}');
      }

      await _loadMyDay();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(e.toString())));
    }
  }

  Future<void> _deleteRoutine(int id) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete routine?'),
        content: const Text('This routine will be removed from MyDay.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(context).pop(true),
            style: ElevatedButton.styleFrom(
              backgroundColor: _colors.orange,
              foregroundColor: Colors.white,
            ),
            child: const Text('Delete'),
          ),
        ],
      ),
    );

    if (confirm != true) return;

    try {
      final res = await http
          .delete(
            Uri.parse('$_apiBase/mobile/my-day/routines/$id'),
            headers: await _headers(),
          )
          .timeout(const Duration(seconds: 15));

      if (res.statusCode != 200) {
        throw Exception('Delete routine failed: HTTP ${res.statusCode}');
      }

      await _loadMyDay();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(e.toString())));
    }
  }

  void _showNoteSheet({Map<String, dynamic>? note}) {
    final titleController = TextEditingController(
      text: note == null ? '' : _text(note['title']),
    );
    final bodyController = TextEditingController(
      text: note == null ? '' : _text(note['body']),
    );
    bool isPinned = note == null ? false : note['is_pinned'] == true;
    final noteId = note == null ? null : int.tryParse(_text(note['id']));

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setSheetState) {
            return Padding(
              padding: EdgeInsets.only(
                left: 16,
                right: 16,
                top: 16,
                bottom: MediaQuery.of(context).viewInsets.bottom + 16,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(
                        note == null ? 'Add Note' : 'Edit Note',
                        style: _titleStyle(20),
                      ),
                      const Spacer(),
                      IconButton(
                        onPressed: () => Navigator.of(context).pop(),
                        icon: const Icon(Icons.close),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: titleController,
                    decoration: InputDecoration(
                      labelText: 'Title',
                      hintText: 'Example: Call Vishnu',
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    textInputAction: TextInputAction.next,
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: bodyController,
                    maxLines: 4,
                    decoration: InputDecoration(
                      labelText: 'Body',
                      hintText: 'Write details here...',
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    activeColor: _colors.primary,
                    value: isPinned,
                    title: const Text('Pin this note'),
                    onChanged: (value) {
                      setSheetState(() => isPinned = value ?? false);
                    },
                  ),
                  const SizedBox(height: 8),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton(
                      onPressed: _savingNote
                          ? null
                          : () => _saveNote(
                              id: noteId,
                              title: titleController.text,
                              body: bodyController.text,
                              isPinned: isPinned,
                            ),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: _colors.primary,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      child: Text(_savingNote ? 'Saving...' : 'Save Note'),
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  void _showTodoDialog({Map<String, dynamic>? todo}) {
    final titleController = TextEditingController(
      text: todo == null ? '' : _text(todo['title']),
    );
    final descController = TextEditingController(
      text: todo == null ? '' : _text(todo['description']),
    );
    String priority = todo == null
        ? 'normal'
        : _text(todo['priority'], 'normal');
    if (!['low', 'normal', 'high'].contains(priority)) {
      priority = 'normal';
    }
    final todoId = todo == null ? null : int.tryParse(_text(todo['id']));

    showDialog(
      context: context,
      barrierDismissible: true,
      builder: (context) {
        return Dialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(24),
          ),
          insetPadding: const EdgeInsets.symmetric(
            horizontal: 24,
            vertical: 24,
          ),
          child: StatefulBuilder(
            builder: (context, setDialogState) {
              return Padding(
                padding: EdgeInsets.only(
                  left: 16,
                  right: 16,
                  top: 16,
                  bottom: MediaQuery.of(context).viewInsets.bottom + 16,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(
                          todo == null ? 'Add Todo' : 'Edit Todo',
                          style: _titleStyle(20),
                        ),
                        const Spacer(),
                        IconButton(
                          onPressed: () => Navigator.of(context).pop(),
                          icon: const Icon(Icons.close),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: titleController,
                      decoration: InputDecoration(
                        labelText: 'Title',
                        hintText: 'Example: Pay electricity bill',
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      textInputAction: TextInputAction.next,
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: descController,
                      maxLines: 3,
                      decoration: InputDecoration(
                        labelText: 'Description',
                        hintText: 'Optional details...',
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String>(
                      value: priority,
                      decoration: InputDecoration(
                        labelText: 'Priority',
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      items: const [
                        DropdownMenuItem(value: 'low', child: Text('Low')),
                        DropdownMenuItem(
                          value: 'normal',
                          child: Text('Normal'),
                        ),
                        DropdownMenuItem(value: 'high', child: Text('High')),
                      ],
                      onChanged: (value) {
                        setDialogState(() => priority = value ?? 'normal');
                      },
                    ),
                    const SizedBox(height: 16),
                    SizedBox(
                      width: double.infinity,
                      child: ElevatedButton(
                        onPressed: _savingTodo
                            ? null
                            : () => _saveTodo(
                                id: todoId,
                                title: titleController.text,
                                description: descController.text,
                                priority: priority,
                              ),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: _colors.orange,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        child: Text(_savingTodo ? 'Saving...' : 'Save Todo'),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        );
      },
    );
  }

  void _showRoutineDialog({Map<String, dynamic>? routine}) {
    final titleController = TextEditingController(
      text: routine == null ? '' : _text(routine['title']),
    );
    final descController = TextEditingController(
      text: routine == null ? '' : _text(routine['description']),
    );
    String frequencyType = routine == null
        ? 'daily'
        : _text(routine['frequency_type'], 'daily');
    if (![
      'daily',
      'weekdays',
      'weekends',
      'weekly',
      'custom',
    ].contains(frequencyType)) {
      frequencyType = 'daily';
    }
    final timeController = TextEditingController(
      text: routine == null
          ? ''
          : _text(routine['time_of_day']).substring(
              0,
              _text(routine['time_of_day']).length >= 5
                  ? 5
                  : _text(routine['time_of_day']).length,
            ),
    );
    final routineId = routine == null
        ? null
        : int.tryParse(_text(routine['id']));

    showDialog(
      context: context,
      barrierDismissible: true,
      builder: (context) {
        return Dialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(24),
          ),
          insetPadding: const EdgeInsets.symmetric(
            horizontal: 24,
            vertical: 24,
          ),
          child: StatefulBuilder(
            builder: (context, setDialogState) {
              return Padding(
                padding: EdgeInsets.only(
                  left: 16,
                  right: 16,
                  top: 16,
                  bottom: MediaQuery.of(context).viewInsets.bottom + 16,
                ),
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Text(
                            routine == null ? 'Add Routine' : 'Edit Routine',
                            style: _titleStyle(20),
                          ),
                          const Spacer(),
                          IconButton(
                            onPressed: () => Navigator.of(context).pop(),
                            icon: const Icon(Icons.close),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: titleController,
                        decoration: InputDecoration(
                          labelText: 'Title',
                          hintText: 'Example: Drink water',
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        textInputAction: TextInputAction.next,
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: descController,
                        maxLines: 3,
                        decoration: InputDecoration(
                          labelText: 'Description',
                          hintText: 'Optional details...',
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      DropdownButtonFormField<String>(
                        value: frequencyType,
                        decoration: InputDecoration(
                          labelText: 'Frequency',
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        items: const [
                          DropdownMenuItem(
                            value: 'daily',
                            child: Text('Daily'),
                          ),
                          DropdownMenuItem(
                            value: 'weekdays',
                            child: Text('Weekdays'),
                          ),
                          DropdownMenuItem(
                            value: 'weekends',
                            child: Text('Weekends'),
                          ),
                          DropdownMenuItem(
                            value: 'weekly',
                            child: Text('Weekly'),
                          ),
                          DropdownMenuItem(
                            value: 'custom',
                            child: Text('Custom'),
                          ),
                        ],
                        onChanged: (value) {
                          setDialogState(
                            () => frequencyType = value ?? 'daily',
                          );
                        },
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: timeController,
                        decoration: InputDecoration(
                          labelText: 'Time optional',
                          hintText: 'HH:mm  example 06:30',
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        keyboardType: TextInputType.datetime,
                      ),
                      const SizedBox(height: 16),
                      SizedBox(
                        width: double.infinity,
                        child: ElevatedButton(
                          onPressed: _savingRoutine
                              ? null
                              : () => _saveRoutine(
                                  id: routineId,
                                  title: titleController.text,
                                  description: descController.text,
                                  frequencyType: frequencyType,
                                  timeOfDay: timeController.text,
                                ),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: _colors.orange,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(vertical: 14),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                          ),
                          child: Text(
                            _savingRoutine ? 'Saving...' : 'Save Routine',
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        );
      },
    );
  }

  List<dynamic> get _likes =>
      _data['likes'] is List ? _data['likes'] as List : <dynamic>[];
  List<dynamic> get _feedItems =>
      _data['feed_items'] is List ? _data['feed_items'] as List : <dynamic>[];
  List<dynamic> get _todayFeedItems =>
      _apiFeedItems.isNotEmpty ? _apiFeedItems : _feedItems;
  List<dynamic> get _notes =>
      _data['notes'] is List ? _data['notes'] as List : <dynamic>[];
  List<dynamic> get _todos =>
      _data['todos'] is List ? _data['todos'] as List : <dynamic>[];
  List<dynamic> get _routines =>
      _data['routines'] is List ? _data['routines'] as List : <dynamic>[];

  Map<String, dynamic> _asMap(dynamic value) {
    return value is Map<String, dynamic> ? value : <String, dynamic>{};
  }

  String _text(dynamic value, [String fallback = '']) {
    if (value == null) return fallback;
    final s = value.toString().trim();
    return s.isEmpty ? fallback : s;
  }

  // ImageProvider _networkOrAsset(String imageUrl, String fallbackAsset) {
  //   if (imageUrl.isNotEmpty) {
  //     return NetworkImage(imageUrl);
  //   }

  //   return AssetImage(fallbackAsset);
  // }

  String _greeting() {
    final hour = DateTime.now().hour;
    if (hour < 12) return 'Good morning';
    if (hour < 17) return 'Good afternoon';
    return 'Good evening';
  }

  @override
  Widget build(BuildContext context) {
    final user = _asMap(_data['user']);
    final showChooseLikes = !_loading && _likes.isEmpty;

    return Scaffold(
      backgroundColor: const Color(0xFFF8F5EF),
      floatingActionButton: Container(
        width: 55,
        height: 55,
        padding: const EdgeInsets.all(2),
        decoration: BoxDecoration(
          color: Colors.white,
          shape: BoxShape.circle,
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(0.24),
              blurRadius: 14,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        child: FloatingActionButton(
          elevation: 0,
          backgroundColor: _colors.orange,
          foregroundColor: Colors.white,
          shape: const CircleBorder(),
          onPressed: () {
            Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const MyDayAssistantScreen()),
            );
          },
          child: const Icon(Icons.mic_rounded, size: 27),
        ),
      ),
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: _loadMyDay,
          child: CustomScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: [
              SliverToBoxAdapter(child: _buildGreetingCard(user)),
              if (_loading)
                const SliverToBoxAdapter(
                  child: LinearProgressIndicator(minHeight: 2),
                ),
              if (_error != null) SliverToBoxAdapter(child: _buildErrorPill()),
              if (showChooseLikes)
                SliverToBoxAdapter(child: _buildChooseLikes())
              else ...[
                SliverToBoxAdapter(child: _buildModuleSelector()),
                SliverToBoxAdapter(child: _buildSelectedModule()),
              ],
              const SliverToBoxAdapter(child: SizedBox(height: 24)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildGreetingCard(Map<String, dynamic> user) {
    final name = _text(user['name'], 'User');
    final city = _text(user['city'], 'Nandyal');
    final dateText = _text(user['date_text'], _fallbackDateText());

    final greeting = _asMap(_data['greeting']);
    final greetingImageUrl = _text(greeting['image_url']);

    debugPrint('Greeting image URL: $greetingImageUrl');

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 1, 16, 2),
      child: Container(
        height: 143,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(28),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(0.18),
              blurRadius: 22,
              offset: const Offset(0, 10),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(28),
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (greetingImageUrl.isNotEmpty)
                Image.network(
                  greetingImageUrl,
                  fit: BoxFit.cover,
                  webHtmlElementStrategy: WebHtmlElementStrategy.prefer,
                  errorBuilder: (context, error, stackTrace) {
                    debugPrint('Greeting image error: $error');

                    return Container(color: const Color(0xFFF3F0EB));
                  },
                )
              else
                Container(color: const Color(0xFFF3F0EB)),

              Container(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [
                      Colors.white.withOpacity(0.55),
                      Colors.white.withOpacity(0.05),
                    ],
                    begin: Alignment.centerLeft,
                    end: Alignment.centerRight,
                  ),
                ),
                padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                child: Row(
                  children: [
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.only(left: 2, top: 18),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${_greeting()},',
                              style: const TextStyle(
                                color: Color(0xFF111827),
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 1),
                            Text(
                              name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Color(0xFF111827),
                                fontSize: 22,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                            const SizedBox(height: 1),
                            Row(
                              children: [
                                const Icon(
                                  Icons.calendar_month_rounded,
                                  size: 16,
                                  color: Color(0xFF111827),
                                ),
                                const SizedBox(width: 4),
                                Expanded(
                                  child: Text(
                                    dateText,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: Color(0xFF111827),
                                      fontSize: 16,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 1),
                            Row(
                              children: [
                                const Icon(
                                  Icons.location_on_outlined,
                                  size: 17,
                                  color: Color(0xFF111827),
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  city,
                                  style: const TextStyle(
                                    color: Color(0xFF111827),
                                    fontSize: 16,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),

                    const SizedBox(width: 10),

                    Container(
                      width: 64,
                      height: 110,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(24),
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            Colors.white.withOpacity(0.92),
                            const Color(0xFFFFF4E6),
                          ],
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withOpacity(0.15),
                            blurRadius: 12,
                            offset: const Offset(0, 5),
                          ),
                        ],
                      ),
                      child: Column(
                        children: [
                          const SizedBox(height: 10),

                          const Icon(
                            Icons.wb_sunny_rounded,
                            color: Color(0xFFFF8A00),
                            size: 24,
                          ),

                          const SizedBox(height: 4),

                          const Text(
                            '32°C',
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w900,
                              color: Color(0xFF222222),
                            ),
                          ),

                          const SizedBox(height: 2),

                          const Text(
                            'Sunny',
                            style: TextStyle(
                              fontSize: 12,
                              color: Color(0xFF555555),
                              fontWeight: FontWeight.w600,
                            ),
                          ),

                          const Spacer(),

                          InkWell(
                            onTap: _loadMyDay,
                            borderRadius: BorderRadius.circular(18),
                            child: Container(
                              height: 25,
                              width: double.infinity,
                              decoration: const BoxDecoration(
                                color: Color(0xFFFF8A00),
                                borderRadius: BorderRadius.only(
                                  bottomLeft: Radius.circular(24),
                                  bottomRight: Radius.circular(24),
                                ),
                              ),
                              child: const Icon(
                                Icons.refresh_rounded,
                                color: Colors.white,
                                size: 18,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildErrorPill() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
      child: Text(
        _error!,
        style: TextStyle(color: _colors.subtle, fontSize: 12),
      ),
    );
  }

  Widget _buildChooseLikes() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: _cardDecoration(Colors.white),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Choose what you love ❤️', style: _titleStyle(20)),
            const SizedBox(height: 6),
            Text(
              'Select minimum 3 interests. We will build your MyDay from these.',
              style: _subtleStyle(),
            ),
            const SizedBox(height: 16),
            if (_likeOptions.isEmpty)
              Text('Loading likes options...', style: _subtleStyle())
            else
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: _likeOptions.map((item) {
                  final map = _asMap(item);
                  final key = _text(map['key']);
                  final title = _text(map['title'], key);
                  final selected = _selectedLikeKeys.contains(key);
                  return FilterChip(
                    selected: selected,
                    label: Text(title),
                    selectedColor: _colors.peach,
                    checkmarkColor: _colors.orange,
                    onSelected: (_) {
                      setState(() {
                        if (selected) {
                          _selectedLikeKeys.remove(key);
                        } else {
                          _selectedLikeKeys.add(key);
                        }
                      });
                    },
                  );
                }).toList(),
              ),
            const SizedBox(height: 18),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                onPressed: _savingLikes ? null : _saveLikes,
                style: ElevatedButton.styleFrom(
                  backgroundColor: _colors.orange,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                child: Text(_savingLikes ? 'Saving...' : 'Save My Likes'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showEditLikesDialog() async {
    await _loadLikeOptions();

    final tempSelected = <String>{
      ..._likes
          .map((item) {
            final map = _asMap(item);
            return _text(map['interest_key']);
          })
          .where((key) => key.isNotEmpty),
    };

    if (!mounted) return;

    bool saving = false;

    showDialog(
      context: context,
      barrierDismissible: true,
      builder: (dialogContext) {
        return Dialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(24),
          ),
          insetPadding: const EdgeInsets.symmetric(
            horizontal: 18,
            vertical: 24,
          ),
          child: StatefulBuilder(
            builder: (context, setDialogState) {
              return Padding(
                padding: const EdgeInsets.all(18),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text('Edit Likes ❤️', style: _titleStyle(20)),
                        ),
                        IconButton(
                          onPressed: saving
                              ? null
                              : () => Navigator.pop(dialogContext),
                          icon: const Icon(Icons.close),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text('Select minimum 3 interests.', style: _subtleStyle()),
                    const SizedBox(height: 16),
                    if (_likeOptions.isEmpty)
                      Text('Loading likes options...', style: _subtleStyle())
                    else
                      Flexible(
                        child: SingleChildScrollView(
                          child: Wrap(
                            spacing: 10,
                            runSpacing: 10,
                            children: _likeOptions.map((item) {
                              final map = _asMap(item);
                              final key = _text(map['key']);
                              final title = _text(map['title'], key);
                              final selected = tempSelected.contains(key);

                              return FilterChip(
                                selected: selected,
                                label: Text(title),
                                selectedColor: _colors.peach,
                                checkmarkColor: _colors.orange,
                                onSelected: saving
                                    ? null
                                    : (_) {
                                        setDialogState(() {
                                          if (selected) {
                                            tempSelected.remove(key);
                                          } else {
                                            tempSelected.add(key);
                                          }
                                        });
                                      },
                              );
                            }).toList(),
                          ),
                        ),
                      ),
                    const SizedBox(height: 18),
                    SizedBox(
                      width: double.infinity,
                      child: ElevatedButton(
                        onPressed: saving
                            ? null
                            : () async {
                                if (tempSelected.length < 3) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    const SnackBar(
                                      content: Text('Select at least 3 likes'),
                                    ),
                                  );
                                  return;
                                }

                                setDialogState(() => saving = true);

                                try {
                                  final res = await http
                                      .post(
                                        Uri.parse(
                                          '$_apiBase/mobile/my-day/likes',
                                        ),
                                        headers: await _headers(),
                                        body: jsonEncode({
                                          'likes': tempSelected.toList(),
                                        }),
                                      )
                                      .timeout(const Duration(seconds: 15));

                                  if (res.statusCode != 200) {
                                    throw Exception(
                                      'Save likes failed: HTTP ${res.statusCode}',
                                    );
                                  }

                                  if (mounted) {
                                    Navigator.pop(dialogContext);
                                    await _loadMyDay();
                                  }
                                } catch (e) {
                                  if (!mounted) return;
                                  setDialogState(() => saving = false);
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(content: Text(e.toString())),
                                  );
                                }
                              },
                        style: ElevatedButton.styleFrom(
                          backgroundColor: _colors.orange,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        child: Text(saving ? 'Saving...' : 'Save Likes'),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        );
      },
    );
  }

  Future<void> _confirmHideFeed(Map<String, dynamic> item, String key) async {
    if (key.isEmpty || _hidingLikeKeys.contains(key)) return;

    if (_likes.length <= 3) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Keep at least 3 likes in My Day.')),
      );
      return;
    }

    final title = _text(item['title'], _labelForKey(key));

    final shouldHide = await showModalBottomSheet<bool>(
      context: context,
      backgroundColor: Colors.white,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
      ),
      builder: (sheetContext) {
        return SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(22, 16, 22, 22),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 44,
                  height: 5,
                  decoration: BoxDecoration(
                    color: const Color(0xFFD8D8D8),
                    borderRadius: BorderRadius.circular(20),
                  ),
                ),
                const SizedBox(height: 20),
                Container(
                  width: 58,
                  height: 58,
                  decoration: BoxDecoration(
                    color: const Color(0xFFFFF1E6),
                    borderRadius: BorderRadius.circular(18),
                  ),
                  child: Icon(
                    Icons.visibility_off_outlined,
                    color: _colors.orange,
                    size: 29,
                  ),
                ),
                const SizedBox(height: 14),
                Text(
                  'Hide $title from My Day?',
                  textAlign: TextAlign.center,
                  style: _titleStyle(20),
                ),
                const SizedBox(height: 8),
                Text(
                  'You can add it back anytime from Edit Likes.',
                  textAlign: TextAlign.center,
                  style: _subtleStyle(14),
                ),
                const SizedBox(height: 22),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () => Navigator.of(sheetContext).pop(false),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: _colors.ink,
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          side: BorderSide(color: _colors.stroke),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(15),
                          ),
                        ),
                        child: const Text('Cancel'),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: ElevatedButton.icon(
                        onPressed: () => Navigator.of(sheetContext).pop(true),
                        icon: const Icon(Icons.visibility_off_outlined),
                        label: const Text('Hide'),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: _colors.orange,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(15),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );

    if (shouldHide == true) {
      await _hideFeedLike(key, title);
    }
  }

  Future<void> _hideFeedLike(String key, String title) async {
    final remainingKeys = _likes
        .map((item) => _text(_asMap(item)['interest_key']))
        .where((savedKey) => savedKey.isNotEmpty && savedKey != key)
        .toList();

    if (remainingKeys.length < 3) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Keep at least 3 likes in My Day.')),
      );
      return;
    }

    setState(() => _hidingLikeKeys.add(key));

    try {
      final res = await http
          .post(
            Uri.parse('$_apiBase/mobile/my-day/likes'),
            headers: await _headers(),
            body: jsonEncode({'likes': remainingKeys}),
          )
          .timeout(const Duration(seconds: 15));

      if (res.statusCode != 200) {
        throw Exception('Hide like failed: HTTP ${res.statusCode}');
      }

      if (!mounted) return;

      setState(() {
        _apiFeedItems = _apiFeedItems.where((raw) {
          final feed = _asMap(raw);
          final payload = _asMap(feed['payload_json']);
          final feedKey = _text(
            feed['interest_key'],
            _text(feed['key'], _text(feed['type'], _text(payload['source']))),
          );
          return feedKey != key;
        }).toList();
      });

      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('$title hidden from My Day')));

      await _loadMyDay();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(e.toString())));
    } finally {
      if (mounted) {
        setState(() => _hidingLikeKeys.remove(key));
      }
    }
  }

  Widget _buildModuleSelector() {
    final colors = [
      const Color(0xFF6D28D9),
      const Color(0xFF0284C7),
      const Color(0xFF16A34A),
      const Color(0xFFDB2777),
      const Color(0xFF4F46E5),
    ];

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 1),
      child: Container(
        height: 60,
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 7),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(26),
          border: Border.all(color: const Color(0xFFE9E5DE)),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(0.07),
              blurRadius: 16,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        child: Row(
          children: List.generate(_modules.length, (index) {
            final item = _modules[index];
            final selected = _selectedModule == index;
            final color = colors[index];

            return Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 2),
                child: Material(
                  // Give unselected items a crisp white card background so they look like buttons
                  color: selected ? color.withOpacity(0.12) : Colors.white,
                  borderRadius: BorderRadius.circular(17),
                  child: InkWell(
                    onTap: () {
                      setState(() => _selectedModule = index);
                    },
                    borderRadius: BorderRadius.circular(17),
                    splashColor: color.withOpacity(0.12),
                    highlightColor: color.withOpacity(0.06),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 180),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(17),
                        // Add a visible border outline to unselected items for clear click affordance
                        border: Border.all(
                          color: selected
                              ? color.withOpacity(0.45)
                              : const Color(0xFFE5E0D8),
                          width: selected ? 1.4 : 1,
                        ),
                        boxShadow: selected
                            ? []
                            : [
                                BoxShadow(
                                  color: Colors.black.withOpacity(0.03),
                                  blurRadius: 4,
                                  offset: const Offset(0, 2),
                                ),
                              ],
                      ),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(item.icon, color: color, size: 23),
                          const SizedBox(height: 4),
                          Text(
                            item.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: selected ? color : const Color(0xFF4A4E53),
                              fontSize: 9.5,
                              fontWeight: selected
                                  ? FontWeight.w800
                                  : FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            );
          }),
        ),
      ),
    );
  }

  Widget _buildSelectedModule() {
    switch (_selectedModule) {
      case 1:
        return _buildNotes();
      case 2:
        return _buildTodos();
      case 3:
        return _buildRoutines();
      case 4:
        return _buildVault();
      default:
        return _buildLikes();
    }
  }

  Widget _buildLikes() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (_adLoading)
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            child: LinearProgressIndicator(minHeight: 2),
          )
        else if (_myDayAd != null)
          _buildMyDayAdBanner(),

        Padding(
          padding: const EdgeInsets.fromLTRB(16, 2, 6, 4),
          child: Row(
            children: [
              Expanded(child: Text('Today for you', style: _titleStyle(18))),
              TextButton.icon(
                onPressed: _showEditLikesDialog,
                icon: Icon(
                  Icons.edit_rounded,
                  size: 18,
                  color: _colors.linkBlue,
                ),
                label: Text(
                  'Edit Likes',
                  style: TextStyle(
                    color: _colors.linkBlue,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
        ),

        if (_feedLoading)
          _emptyCard('Loading today feed...')
        else if (_feedError != null && _todayFeedItems.isEmpty)
          _emptyCard('Today feed is taking time. Please refresh.')
        else if (_todayFeedItems.isEmpty)
          _emptyCard('Feed items will appear here after your likes are saved.')
        else
          ..._todayFeedItems.map((item) => _buildFeedCard(_asMap(item))),
      ],
    );
  }

  Widget _buildMyDayAdBanner() {
    final ad = _myDayAd!;

    final title = _text(ad['title'], 'Sponsored');
    final subtitle = _text(ad['subtitle']);
    final imageUrl = _text(ad['image_url']);
    final buttonText = _text(ad['button_text'], 'View');

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 6),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(20),
        child: InkWell(
          onTap: _handleAdClick,
          borderRadius: BorderRadius.circular(20),
          child: Container(
            height: 145,
            width: double.infinity,
            decoration: BoxDecoration(
              color: const Color(0xFFFFF1E6),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: _colors.primary.withOpacity(0.40)),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withOpacity(0.07),
                  blurRadius: 14,
                  offset: const Offset(0, 6),
                ),
              ],
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(20),
              child: Stack(
                children: [
                  Positioned.fill(
                    child: imageUrl.isNotEmpty
                        ? Image.network(
                            imageUrl,
                            fit: BoxFit.cover,
                            alignment: Alignment.centerRight,
                            errorBuilder: (_, __, ___) {
                              return Container(color: const Color(0xFFFFF1E6));
                            },
                          )
                        : Container(color: const Color(0xFFFFF1E6)),
                  ),

                  Positioned.fill(
                    child: Container(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.centerLeft,
                          end: Alignment.centerRight,
                          colors: [
                            Colors.white.withOpacity(0.98),
                            Colors.white.withOpacity(0.88),
                            Colors.white.withOpacity(0.15),
                          ],
                        ),
                      ),
                    ),
                  ),

                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 13, 14, 13),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  color: Colors.white.withOpacity(0.94),
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(
                                    color: _colors.primary,
                                    width: 1,
                                  ),
                                ),
                                child: Text(
                                  'Sponsored',
                                  style: TextStyle(
                                    color: _colors.primary,
                                    fontSize: 10,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),

                              const Spacer(),

                              Text(
                                title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Color(0xFF222222),
                                  fontSize: 20,
                                  fontWeight: FontWeight.w900,
                                ),
                              ),

                              if (subtitle.isNotEmpty) ...[
                                const SizedBox(height: 4),
                                Text(
                                  subtitle,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: Color(0xFF555555),
                                    fontSize: 13,
                                    height: 1.25,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),

                        const SizedBox(width: 12),

                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 11,
                          ),
                          decoration: BoxDecoration(
                            color: _colors.primary,
                            borderRadius: BorderRadius.circular(14),
                            boxShadow: [
                              BoxShadow(
                                color: _colors.primary.withOpacity(0.22),
                                blurRadius: 8,
                                offset: const Offset(0, 4),
                              ),
                            ],
                          ),
                          child: Text(
                            buttonText,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 13,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _premiumLikeCard(Map<String, dynamic> item) {
    final key = _text(item['interest_key']);
    final title = _text(item['interest_title'], 'Like');
    final category = _text(item['category'], 'myday');

    String image = 'assets/images/myday/default.jpg';
    Color color = const Color(0xFFFF7A1A);

    if (key == 'weather') {
      image = 'assets/images/myday/weather.jpg';
      color = const Color(0xFF2563EB);
    } else if (key == 'gita') {
      image = 'assets/images/myday/gita.jpg';
      color = const Color(0xFFFF7A1A);
    } else if (key == 'health') {
      image = 'assets/images/myday/health.jpg';
      color = const Color(0xFFDB2777);
    } else if (key == 'astro') {
      image = 'assets/images/myday/astro.jpg';
      color = const Color(0xFF8B5CF6);
    } else if (key == 'quote') {
      image = 'assets/images/myday/quote.jpg';
      color = const Color(0xFF14B8A6);
    } else if (key == 'story') {
      image = 'assets/images/myday/story.jpg';
      color = const Color(0xFFF59E0B);
    } else if (key == 'movies') {
      image = 'assets/images/myday/movies.jpg';
      color = const Color(0xFFE11D48);
    } else if (key == 'music') {
      image = 'assets/images/myday/music.jpg';
      color = const Color(0xFF7C3AED);
    } else if (key == 'news') {
      image = 'assets/images/myday/news.jpg';
      color = const Color(0xFF2563EB);
    } else if (key == 'cricket') {
      image = 'assets/images/myday/cricket.jpg';
      color = const Color(0xFF16A34A);
    } else if (key == 'gold') {
      image = 'assets/images/myday/gold.jpg';
      color = const Color(0xFFEAB308);
    } else if (key == 'silver') {
      image = 'assets/images/myday/silver.jpg';
      color = const Color(0xFF64748B);
    } else if (key == 'petrol') {
      image = 'assets/images/myday/petrol.jpg';
      color = const Color(0xFFDC2626);
    } else if (key == 'recipe') {
      image = 'assets/images/myday/recipe.jpg';
      color = const Color(0xFFEA580C);
    } else if (key == 'fun_fact') {
      image = 'assets/images/myday/fun_fact.jpg';
      color = const Color(0xFF0EA5E9);
    }

    return Container(
      width: 132,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.08),
            blurRadius: 12,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Stack(
              clipBehavior: Clip.none,
              children: [
                SizedBox(
                  height: 62,
                  width: double.infinity,
                  child: Image.asset(image, fit: BoxFit.cover),
                ),
                Positioned(
                  left: 10,
                  bottom: -18,
                  child: Container(
                    width: 38,
                    height: 38,
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(14),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withOpacity(0.08),
                          blurRadius: 8,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    child: Icon(_iconFor(key), color: color, size: 21),
                  ),
                ),
              ],
            ),

            const SizedBox(height: 22),

            Padding(
              padding: const EdgeInsets.fromLTRB(10, 0, 8, 6),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(title, style: _titleStyle(13)),
                        const SizedBox(height: 2),
                        Text(
                          category,
                          style: TextStyle(
                            color: color,
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Container(
                    width: 26,
                    height: 26,
                    decoration: BoxDecoration(
                      color: color.withOpacity(0.10),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      Icons.chevron_right_rounded,
                      color: color,
                      size: 22,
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

  Widget _feedTextLines({
    required String text,
    required TextStyle style,
    int maxLines = 1,
    double horizontalPadding = 7,
    double verticalPadding = 3,
  }) {
    if (text.trim().isEmpty) {
      return const SizedBox.shrink();
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final maxWidth = constraints.maxWidth;

        final painter = TextPainter(
          text: TextSpan(text: text, style: style),
          textDirection: TextDirection.ltr,
          maxLines: maxLines,
          ellipsis: '…',
        )..layout(maxWidth: maxWidth - (horizontalPadding * 2));

        final lineMetrics = painter.computeLineMetrics();
        final lines = <String>[];

        var currentOffset = 0;

        for (
          var index = 0;
          index < lineMetrics.length && index < maxLines;
          index++
        ) {
          final boundary = painter.getLineBoundary(
            TextPosition(offset: currentOffset),
          );

          var line = text
              .substring(
                boundary.start.clamp(0, text.length),
                boundary.end.clamp(0, text.length),
              )
              .replaceAll('\n', '')
              .trim();

          currentOffset = boundary.end;

          final hasRemainingText =
              currentOffset < text.length && index == maxLines - 1;

          if (hasRemainingText && line.isNotEmpty) {
            line = '$line…';
          }

          if (line.isNotEmpty) {
            lines.add(line);
          }
        }

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: lines.map((line) {
            return Container(
              margin: const EdgeInsets.only(bottom: 3),
              padding: EdgeInsets.symmetric(
                horizontal: horizontalPadding,
                vertical: verticalPadding,
              ),
              decoration: BoxDecoration(
                color: Colors.white.withOpacity(0.94),
                borderRadius: BorderRadius.circular(5),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withOpacity(0.10),
                    blurRadius: 3,
                    offset: const Offset(0, 1),
                  ),
                ],
              ),
              child: Text(
                line,
                maxLines: 1,
                overflow: TextOverflow.clip,
                style: style.copyWith(
                  color: const Color(0xFF171717),
                  backgroundColor: Colors.transparent,
                ),
              ),
            );
          }).toList(),
        );
      },
    );
  }

  Color _feedIconColor(String key) {
    switch (key) {
      case 'weather':
        return const Color(0xFF1976D2);

      case 'astro':
        return const Color(0xFF7C4DCC);

      case 'quote':
        return const Color(0xFFE09A16);

      case 'gita':
        return const Color(0xFFF49923);

      case 'story':
        return const Color(0xFF8D6E63);

      case 'movies':
        return const Color(0xFFC62828);

      case 'music':
        return const Color(0xFFD81B60);

      case 'news':
        return const Color(0xFF1565C0);

      case 'cricket':
        return const Color(0xFF2E8B57);

      case 'health':
        return const Color(0xFF43A047);

      case 'recipe':
        return const Color(0xFFEF6C00);

      case 'gold':
        return const Color(0xFFE8B520);

      case 'silver':
        return const Color(0xFF78909C);

      case 'petrol':
        return const Color(0xFFD32F2F);

      case 'diesel':
        return const Color(0xFF455A64);

      case 'fun_fact':
        return const Color(0xFF00ACC1);

      default:
        return _colors.primary;
    }
  }

  Color _feedIconBackground(String key) {
    switch (key) {
      case 'weather':
        return const Color(0xFFE3F2FD);

      case 'astro':
        return const Color(0xFFF0E8FF);

      case 'quote':
        return const Color(0xFFFFF4D6);

      case 'gita':
        return const Color(0xFFFFEEDB);

      case 'story':
        return const Color(0xFFF2E8E3);

      case 'movies':
        return const Color(0xFFFFE5E5);

      case 'music':
        return const Color(0xFFFFE5F0);

      case 'news':
        return const Color(0xFFE4EEFF);

      case 'cricket':
        return const Color(0xFFE5F5EA);

      case 'health':
        return const Color(0xFFE8F5E9);

      case 'recipe':
        return const Color(0xFFFFE9D9);

      case 'gold':
        return const Color(0xFFFFF5CC);

      case 'silver':
        return const Color(0xFFEDF1F3);

      case 'petrol':
        return const Color(0xFFFFE5E5);

      case 'diesel':
        return const Color(0xFFE8ECEE);

      case 'fun_fact':
        return const Color(0xFFE2F7FA);

      default:
        return const Color(0xFFF8F8F2);
    }
  }

  Widget _feedIconBox(String key) {
    final iconColor = _feedIconColor(key);
    final backgroundColor = _feedIconBackground(key);

    return Container(
      width: 56,
      height: 56,
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: BorderRadius.circular(17),
        border: Border.all(color: Colors.white, width: 2),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.14),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Icon(_iconFor(key), color: iconColor, size: 26),
    );
  }

  Widget _feedHeadingChip({required String text, required String key}) {
    final color = _feedIconColor(key);
    final background = _feedIconBackground(key);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: color.withOpacity(0.20)),
      ),
      child: Text(
        text,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          color: color,
          fontSize: 13,
          fontWeight: FontWeight.w800,
          height: 1.15,
        ),
      ),
    );
  }

  Widget _buildFeedCard(Map<String, dynamic> item) {
    final payload = _asMap(item['payload_json']);

    final key = _text(
      item['interest_key'],
      _text(item['key'], _text(item['type'], _text(payload['source']))),
    );

    final title = _text(item['title'], _labelForKey(key));
    final subtitle = _text(item['subtitle']);
    final body = _text(item['body']);
    final imageUrl = _text(item['image_url']);

    debugPrint('$key image URL: $imageUrl');

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(18),
        child: InkWell(
          onTap: () => _showFeedDetailsDialog(item),
          borderRadius: BorderRadius.circular(18),
          child: Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: _colors.stroke),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withOpacity(0.05),
                  blurRadius: 12,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(18),
              child: Stack(
                children: [
                  Positioned.fill(
                    child: imageUrl.isNotEmpty
                        ? Image.network(
                            imageUrl,
                            fit: BoxFit.cover,
                            alignment: Alignment.centerRight,
                            webHtmlElementStrategy:
                                WebHtmlElementStrategy.prefer,
                            errorBuilder: (context, error, stackTrace) {
                              debugPrint('$key image error: $error');

                              return Container(color: Colors.white);
                            },
                          )
                        : Container(color: Colors.white),
                  ),

                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      gradient: imageUrl.isNotEmpty
                          ? LinearGradient(
                              begin: Alignment.bottomCenter,
                              end: Alignment.topCenter,
                              colors: [
                                Colors.black.withOpacity(0.45),
                                Colors.black.withOpacity(0.10),
                              ],
                            )
                          : const LinearGradient(
                              colors: [Colors.white, Colors.white],
                            ),
                    ),
                    child: Row(
                      children: [
                        _feedIconBox(key),

                        const SizedBox(width: 14),

                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              _feedHeadingChip(text: title, key: key),
                              if (subtitle.isNotEmpty) ...[
                                const SizedBox(height: 4),
                                _feedTextLines(
                                  text: subtitle,
                                  maxLines: 1,
                                  horizontalPadding: 7,
                                  verticalPadding: 4,
                                  style: const TextStyle(
                                    color: Color(0xFF171717),
                                    fontSize: 17,
                                    fontWeight: FontWeight.w900,
                                    height: 1.15,
                                  ),
                                ),
                              ],

                              if (body.isNotEmpty) ...[
                                const SizedBox(height: 3),
                                _feedTextLines(
                                  text: body,
                                  maxLines: 3,
                                  horizontalPadding: 7,
                                  verticalPadding: 2,
                                  style: const TextStyle(
                                    color: Color(0xFF171717),
                                    fontSize: 13,
                                    height: 1.30,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),

                        const SizedBox(width: 6),

                        Icon(
                          Icons.open_in_full_rounded,
                          color: imageUrl.isNotEmpty
                              ? Colors.white
                              : _colors.orange,
                          size: 20,
                        ),
                      ],
                    ),
                  ),

                  Positioned(
                    top: 10,
                    right: 10,
                    child: Material(
                      color: Colors.white.withOpacity(0.94),
                      shape: const CircleBorder(),
                      elevation: 4,
                      child: InkWell(
                        customBorder: const CircleBorder(),
                        onTap: _hidingLikeKeys.contains(key)
                            ? null
                            : () => _confirmHideFeed(item, key),
                        child: SizedBox(
                          width: 38,
                          height: 38,
                          child: _hidingLikeKeys.contains(key)
                              ? Padding(
                                  padding: const EdgeInsets.all(10),
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2.2,
                                    color: _colors.hideGrey,
                                  ),
                                )
                              : Icon(
                                  Icons.visibility_off_outlined,
                                  color: _colors.hideGrey,
                                  size: 20,
                                ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  dynamic _payloadValue(
    Map<String, dynamic> payload,
    List<String> possibleKeys,
  ) {
    for (final key in possibleKeys) {
      final value = payload[key];

      if (value != null && value.toString().trim().isNotEmpty) {
        return value;
      }
    }

    return null;
  }

  Widget _feedSectionTitle(String title, IconData icon) {
    return Padding(
      padding: const EdgeInsets.only(top: 8, bottom: 12),
      child: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: const Color(0xFFFFF1E6),
              borderRadius: BorderRadius.circular(11),
            ),
            child: Icon(icon, color: _colors.orange, size: 20),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              title,
              style: TextStyle(
                color: _colors.ink,
                fontSize: 19,
                fontWeight: FontWeight.w900,
              ),
            ),
          ),
        ],
      ),
    );
  }

  String _valueWithUntil(
    Map<String, dynamic> payload,
    String valueKey,
    String endKey,
  ) {
    final value = _text(payload[valueKey]);
    final end = _text(payload[endKey]);

    if (value.isEmpty) return '';
    if (end.isEmpty) return value;

    return '$value\nUntil $end';
  }

  Widget _feedDetailBox({
    required String label,
    required dynamic value,
    IconData icon = Icons.info_outline_rounded,
  }) {
    if (value == null) return const SizedBox.shrink();

    final text = value is List
        ? value.map((item) => '• ${item.toString()}').join('\n')
        : value.toString().trim();

    if (text.isEmpty) return const SizedBox.shrink();

    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(15),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(17),
        border: Border.all(color: const Color(0xFFE9E2D9)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: const Color(0xFFFFF1E6),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, color: _colors.orange, size: 20),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: const TextStyle(
                    color: Color(0xFF222222),
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 5),
                SelectableText(
                  text,
                  style: const TextStyle(
                    color: Color(0xFF555555),
                    fontSize: 15,
                    height: 1.45,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  String _weatherNumber(dynamic value, {String suffix = '', int decimals = 0}) {
    if (value == null) return '--';
    final number = double.tryParse(value.toString());
    if (number == null) return value.toString();
    return '${number.toStringAsFixed(decimals)}$suffix';
  }

  Widget _weatherMetricGrid(Map<String, dynamic> payload) {
    final metrics = <Map<String, dynamic>>[
      {
        'label': 'Feels like',
        'value': _weatherNumber(payload['feels_like'], suffix: '°C'),
        'icon': Icons.device_thermostat_rounded,
      },
      {
        'label': 'Humidity',
        'value': _weatherNumber(payload['humidity'], suffix: '%'),
        'icon': Icons.water_drop_outlined,
      },
      {
        'label': 'Wind',
        'value':
            '${_weatherNumber(payload['wind_speed'], suffix: ' km/h')} ${_text(payload['wind_direction_text'])}',
        'icon': Icons.air_rounded,
      },
      {
        'label': 'Pressure',
        'value': _weatherNumber(payload['pressure'], suffix: ' hPa'),
        'icon': Icons.speed_rounded,
      },
      {
        'label': 'Visibility',
        'value': payload['visibility'] == null
            ? '--'
            : '${((double.tryParse(payload['visibility'].toString()) ?? 0) / 1000).toStringAsFixed(1)} km',
        'icon': Icons.visibility_outlined,
      },
      {
        'label': 'UV index',
        'value': _weatherNumber(payload['uv_index'], decimals: 1),
        'icon': Icons.wb_sunny_outlined,
      },
      {
        'label': 'Rain chance',
        'value': _weatherNumber(payload['rain_chance'], suffix: '%'),
        'icon': Icons.umbrella_outlined,
      },
      {
        'label': 'Cloud cover',
        'value': _weatherNumber(payload['cloud_cover'], suffix: '%'),
        'icon': Icons.cloud_outlined,
      },
    ];

    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: metrics.length,
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 2,
        mainAxisSpacing: 10,
        crossAxisSpacing: 10,
        childAspectRatio: 1.65,
      ),
      itemBuilder: (context, index) {
        final metric = metrics[index];
        return Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(17),
            border: Border.all(color: const Color(0xFFE9E2D9)),
          ),
          child: Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: const Color(0xFFEAF4FF),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  metric['icon'] as IconData,
                  color: const Color(0xFF2563EB),
                  size: 20,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      metric['label'].toString(),
                      style: const TextStyle(
                        color: Color(0xFF6B7280),
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      metric['value'].toString(),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Color(0xFF222222),
                        fontSize: 14,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _weatherHourlyForecast(dynamic value) {
    final items = value is List ? value : <dynamic>[];
    if (items.isEmpty) return const SizedBox.shrink();

    return SizedBox(
      height: 148,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: items.length,
        separatorBuilder: (_, __) => const SizedBox(width: 10),
        itemBuilder: (context, index) {
          final item = _asMap(items[index]);
          return Container(
            width: 92,
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: const Color(0xFFE9E2D9)),
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  _text(item['time'], '--'),
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                    color: Color(0xFF555555),
                  ),
                ),
                const SizedBox(height: 8),
                const Icon(
                  Icons.cloud_outlined,
                  color: Color(0xFF2563EB),
                  size: 25,
                ),
                const SizedBox(height: 7),
                Text(
                  _weatherNumber(item['temperature'], suffix: '°'),
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Rain ${_weatherNumber(item['rain_chance'], suffix: '%')}',
                  style: const TextStyle(
                    fontSize: 10,
                    color: Color(0xFF6B7280),
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _weatherTomorrow(dynamic value) {
    final item = _asMap(value);
    if (item.isEmpty) return const SizedBox.shrink();

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFFEAF4FF),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFFCFE2FF)),
      ),
      child: Row(
        children: [
          const Icon(Icons.calendar_today_outlined, color: Color(0xFF2563EB)),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _text(item['condition'], 'Weather update'),
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'High ${_weatherNumber(item['max_temperature'], suffix: '°')}  •  Low ${_weatherNumber(item['min_temperature'], suffix: '°')}  •  Rain ${_weatherNumber(item['rain_chance'], suffix: '%')}',
                  style: const TextStyle(
                    color: Color(0xFF555555),
                    fontSize: 12,
                    height: 1.35,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _weatherDailyForecast(dynamic value) {
    final items = value is List ? value : <dynamic>[];
    if (items.isEmpty) return const SizedBox.shrink();

    return Column(
      children: items.map((raw) {
        final item = _asMap(raw);
        return Container(
          margin: const EdgeInsets.only(bottom: 9),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: const Color(0xFFE9E2D9)),
          ),
          child: Row(
            children: [
              SizedBox(
                width: 48,
                child: Text(
                  _text(item['day'], '--'),
                  style: const TextStyle(fontWeight: FontWeight.w900),
                ),
              ),
              const Icon(Icons.cloud_outlined, color: Color(0xFF2563EB)),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  _text(item['condition'], 'Weather'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Color(0xFF555555),
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              Text(
                '${_weatherNumber(item['max_temperature'], suffix: '°')} / ${_weatherNumber(item['min_temperature'], suffix: '°')}',
                style: const TextStyle(fontWeight: FontWeight.w900),
              ),
              const SizedBox(width: 8),
              Text(
                '${_weatherNumber(item['rain_chance'], suffix: '%')}',
                style: const TextStyle(
                  color: Color(0xFF2563EB),
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
        );
      }).toList(),
    );
  }

  Widget _richListCard({
    required String title,
    String subtitle = '',
    String description = '',
    String trailing = '',
    String imageUrl = '',
    IconData icon = Icons.info_outline_rounded,
  }) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(17),
        border: Border.all(color: const Color(0xFFE9E2D9)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: SizedBox(
              width: 62,
              height: 76,
              child: imageUrl.isNotEmpty
                  ? Image.network(
                      imageUrl,
                      fit: BoxFit.cover,
                      errorBuilder: (_, __, ___) => Container(
                        color: const Color(0xFFFFF1E6),
                        child: Icon(icon, color: _colors.orange),
                      ),
                    )
                  : Container(
                      color: const Color(0xFFFFF1E6),
                      child: Icon(icon, color: _colors.orange),
                    ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w900,
                    color: Color(0xFF222222),
                  ),
                ),
                if (subtitle.isNotEmpty) ...[
                  const SizedBox(height: 3),
                  Text(
                    subtitle,
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFFFF7A1A),
                    ),
                  ),
                ],
                if (description.isNotEmpty) ...[
                  const SizedBox(height: 5),
                  Text(
                    description,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 12,
                      height: 1.35,
                      color: Color(0xFF666666),
                    ),
                  ),
                ],
                if (trailing.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Text(
                    trailing,
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF6B7280),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _recipeIngredients(dynamic value) {
    final items = value is List ? value : <dynamic>[];
    if (items.isEmpty) return const SizedBox.shrink();

    return Column(
      children: items.map((raw) {
        final item = _asMap(raw);
        return _feedDetailBox(
          label: _text(item['ingredient'], 'Ingredient'),
          value: _text(item['measurement'], _text(item['display'])),
          icon: Icons.shopping_basket_outlined,
        );
      }).toList(),
    );
  }

  Widget _numberedSteps(dynamic value) {
    final items = value is List ? value : <dynamic>[];
    if (items.isEmpty) return const SizedBox.shrink();

    return Column(
      children: List.generate(items.length, (index) {
        return _feedDetailBox(
          label: 'Step ${index + 1}',
          value: items[index],
          icon: Icons.restaurant_menu_rounded,
        );
      }),
    );
  }

  Widget _movieList(dynamic value) {
    final items = value is List ? value : <dynamic>[];
    if (items.isEmpty) return const SizedBox.shrink();

    return Column(
      children: items.map((raw) {
        final item = _asMap(raw);
        final rating = _text(item['rating']);
        final release = _text(item['release_date']);
        return _richListCard(
          title: _text(item['title'], 'Movie'),
          subtitle: [
            if (rating.isNotEmpty) '⭐ $rating',
            if (release.isNotEmpty) release,
          ].join(' • '),
          description: _text(item['overview']),
          trailing: _text(item['language']),
          imageUrl: _text(item['poster_url']),
          icon: Icons.movie_outlined,
        );
      }).toList(),
    );
  }

  Widget _musicList(dynamic value) {
    final items = value is List ? value : <dynamic>[];
    if (items.isEmpty) return const SizedBox.shrink();

    return Column(
      children: items.map((raw) {
        final item = _asMap(raw);
        final listeners = _text(item['listeners']);
        return _richListCard(
          title: _text(item['name'], 'Track'),
          subtitle: _text(item['artist'], 'Unknown artist'),
          trailing: listeners.isEmpty ? '' : '$listeners listeners',
          imageUrl: _text(item['image_url']),
          icon: Icons.music_note_outlined,
        );
      }).toList(),
    );
  }

  Widget _newsList(dynamic value) {
    final items = value is List ? value : <dynamic>[];
    if (items.isEmpty) return const SizedBox.shrink();

    return Column(
      children: items.map((raw) {
        final item = _asMap(raw);
        return _richListCard(
          title: _text(item['title'], 'Headline'),
          subtitle: _text(item['source_name']),
          description: _text(item['description'], _text(item['content'])),
          trailing: _text(item['published_at']),
          imageUrl: _text(item['image_url']),
          icon: Icons.newspaper_outlined,
        );
      }).toList(),
    );
  }

  String _cricketScoreText(dynamic value) {
    final scores = value is List ? value : <dynamic>[];
    return scores
        .map((raw) {
          final score = _asMap(raw);
          final inning = _text(score['inning']);
          final runs = _text(score['runs']);
          final wickets = _text(score['wickets']);
          final overs = _text(score['overs']);
          var line = inning;
          if (runs.isNotEmpty)
            line +=
                '${line.isNotEmpty ? ': ' : ''}$runs${wickets.isNotEmpty ? '/$wickets' : ''}';
          if (overs.isNotEmpty) line += ' ($overs ov)';
          return line;
        })
        .where((line) => line.trim().isNotEmpty)
        .join('\n');
  }

  Widget _cricketMatches(dynamic value) {
    final items = value is List ? value : <dynamic>[];
    if (items.isEmpty) return const SizedBox.shrink();
    return Column(
      children: items.map((raw) {
        final item = _asMap(raw);
        return Container(
          width: double.infinity,
          margin: const EdgeInsets.only(bottom: 10),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: const Color(0xFFE9E2D9)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                _text(item['name'], 'Cricket match'),
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w900,
                ),
              ),
              if (_text(item['status']).isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(
                  _text(item['status']),
                  style: const TextStyle(
                    color: Color(0xFF16A34A),
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
              if (_cricketScoreText(item['scores']).isNotEmpty) ...[
                const SizedBox(height: 7),
                Text(
                  _cricketScoreText(item['scores']),
                  style: const TextStyle(
                    height: 1.4,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
              if (_text(item['venue']).isNotEmpty) ...[
                const SizedBox(height: 5),
                Text(
                  _text(item['venue']),
                  style: const TextStyle(
                    color: Color(0xFF6B7280),
                    fontSize: 12,
                  ),
                ),
              ],
            ],
          ),
        );
      }).toList(),
    );
  }

  List<Widget> _buildFeedDetailSections(
    String key,
    Map<String, dynamic> payload,
  ) {
    switch (key) {
      case 'weather':
        return [
          _feedSectionTitle('Current Weather', Icons.cloud_outlined),
          _feedDetailBox(
            label: 'Current condition',
            value: [
              _weatherNumber(payload['temperature'], suffix: '°C'),
              _text(payload['condition']),
            ].where((value) => value.isNotEmpty).join(' • '),
            icon: Icons.thermostat_rounded,
          ),
          _weatherMetricGrid(payload),
          _feedSectionTitle('Sunrise & Sunset', Icons.wb_twilight_rounded),
          _feedDetailBox(
            label: 'Sun timings',
            value:
                'Sunrise: ${_text(payload['sunrise'], '--')}\nSunset: ${_text(payload['sunset'], '--')}',
            icon: Icons.wb_sunny_outlined,
          ),
          _feedSectionTitle('Hourly Forecast', Icons.schedule_rounded),
          _weatherHourlyForecast(payload['hourly_forecast']),
          _feedSectionTitle('Tomorrow', Icons.calendar_today_outlined),
          _weatherTomorrow(payload['tomorrow']),
          _feedSectionTitle('7 Day Forecast', Icons.date_range_rounded),
          _weatherDailyForecast(payload['daily_forecast']),
          _feedSectionTitle('Weather Advice', Icons.lightbulb_outline_rounded),
          _feedDetailBox(
            label: 'Today’s advice',
            value: payload['weather_advice'],
            icon: Icons.health_and_safety_outlined,
          ),
        ];

      case 'gita':
        return [
          _feedSectionTitle('Sacred Verse', Icons.menu_book_outlined),
          _feedDetailBox(
            label: 'Sanskrit',
            value: _payloadValue(payload, ['sanskrit', 'verse', 'sloka']),
            icon: Icons.temple_hindu_outlined,
          ),
          _feedDetailBox(
            label: 'Transliteration',
            value: _payloadValue(payload, ['transliteration']),
            icon: Icons.translate_rounded,
          ),
          _feedSectionTitle(
            'Meaning & Guidance',
            Icons.lightbulb_outline_rounded,
          ),
          _feedDetailBox(
            label: 'Meaning',
            value: _payloadValue(payload, [
              'meaning',
              'translation',
              'english',
            ]),
            icon: Icons.auto_stories_outlined,
          ),
          _feedDetailBox(
            label: 'Explanation',
            value: _payloadValue(payload, [
              'explanation',
              'commentary',
              'summary',
            ]),
            icon: Icons.psychology_outlined,
          ),
          _feedDetailBox(
            label: 'Life Lesson',
            value: _payloadValue(payload, ['life_lesson']),
            icon: Icons.volunteer_activism_outlined,
          ),
          _feedDetailBox(
            label: 'Today’s Practice',
            value: _payloadValue(payload, [
              'todays_practice',
              'today_practice',
            ]),
            icon: Icons.task_alt_rounded,
          ),
          _feedSectionTitle('Reference', Icons.bookmark_outline_rounded),
          _feedDetailBox(
            label: 'Chapter and Verse',
            value: _payloadValue(payload, ['reference', 'chapter_verse']),
            icon: Icons.bookmark_outline_rounded,
          ),
          _feedDetailBox(
            label: 'Chapter',
            value: _payloadValue(payload, ['chapter']),
            icon: Icons.menu_book_rounded,
          ),
          _feedDetailBox(
            label: 'Verse Number',
            value: _payloadValue(payload, ['verse_number']),
            icon: Icons.numbers_rounded,
          ),
        ];

      case 'health':
        return [
          _feedSectionTitle(
            'Today’s Health Tip',
            Icons.favorite_border_rounded,
          ),
          _feedDetailBox(
            label: 'Health Tip',
            value: _payloadValue(payload, [
              'tip',
              'health_tip',
              'description',
              'text',
            ]),
            icon: Icons.favorite_border_rounded,
          ),
          _feedDetailBox(
            label: 'Benefits',
            value: _payloadValue(payload, ['benefits', 'benefit']),
            icon: Icons.health_and_safety_outlined,
          ),
          _feedDetailBox(
            label: 'Science',
            value: _payloadValue(payload, ['science', 'why_it_works']),
            icon: Icons.science_outlined,
          ),
          _feedDetailBox(
            label: 'What To Do',
            value: _payloadValue(payload, [
              'what_to_do',
              'steps',
              'actions',
              'recommendations',
            ]),
            icon: Icons.checklist_rounded,
          ),
          _feedSectionTitle('Daily Support', Icons.self_improvement_rounded),
          _feedDetailBox(
            label: 'Foods',
            value: _payloadValue(payload, ['foods', 'food_advice']),
            icon: Icons.restaurant_outlined,
          ),
          _feedDetailBox(
            label: 'Exercise',
            value: _payloadValue(payload, ['exercise', 'activity']),
            icon: Icons.directions_walk_rounded,
          ),
          _feedDetailBox(
            label: 'Hydration',
            value: _payloadValue(payload, ['hydration', 'water']),
            icon: Icons.water_drop_outlined,
          ),
          _feedDetailBox(
            label: 'Sleep',
            value: _payloadValue(payload, ['sleep', 'sleep_advice']),
            icon: Icons.bedtime_outlined,
          ),
          _feedSectionTitle('Safety', Icons.warning_amber_rounded),
          _feedDetailBox(
            label: 'Precautions',
            value: _payloadValue(payload, [
              'precautions',
              'precaution',
              'warning',
            ]),
            icon: Icons.warning_amber_rounded,
          ),
          _feedDetailBox(
            label: 'References',
            value: _payloadValue(payload, ['references', 'reference']),
            icon: Icons.source_outlined,
          ),
          _feedDetailBox(
            label: 'Disclaimer',
            value: _payloadValue(payload, ['disclaimer']),
            icon: Icons.info_outline_rounded,
          ),
        ];

      case 'astro':
        return [
          _feedSectionTitle('Sun & Moon', Icons.wb_sunny_outlined),

          _feedDetailBox(
            label: 'Sunrise',
            value: _payloadValue(payload, ['sunrise']),
            icon: Icons.wb_sunny_rounded,
          ),
          _feedDetailBox(
            label: 'Sunset',
            value: _payloadValue(payload, ['sunset']),
            icon: Icons.nights_stay_outlined,
          ),
          _feedDetailBox(
            label: 'Moonrise',
            value: _payloadValue(payload, ['moonrise']),
            icon: Icons.dark_mode_outlined,
          ),
          _feedDetailBox(
            label: 'Moonset',
            value: _payloadValue(payload, ['moonset']),
            icon: Icons.bedtime_outlined,
          ),

          _feedSectionTitle('Panchang', Icons.temple_hindu_outlined),

          _feedDetailBox(
            label: 'Tithi',
            value: _valueWithUntil(payload, 'tithi', 'tithi_end'),
            icon: Icons.calendar_month_outlined,
          ),

          _feedDetailBox(
            label: 'Next Tithi',
            value: _valueWithUntil(payload, 'next_tithi', 'next_tithi_end'),
            icon: Icons.navigate_next_rounded,
          ),
          _feedDetailBox(
            label: 'Nakshatra',
            value: _valueWithUntil(payload, 'nakshatra', 'nakshatra_end'),
            icon: Icons.star_outline_rounded,
          ),

          _feedDetailBox(
            label: 'Next Nakshatra',
            value: _valueWithUntil(
              payload,
              'next_nakshatra',
              'next_nakshatra_end',
            ),
            icon: Icons.auto_awesome_outlined,
          ),

          _feedDetailBox(
            label: 'Nakshatra Lord',
            value: [
              _text(payload['nakshatra_lord']),
              _text(payload['nakshatra_lord_vedic_name']),
            ].where((value) => value.isNotEmpty).join(' • '),
            icon: Icons.person_outline_rounded,
          ),
          _feedDetailBox(
            label: 'Yoga',
            value: _valueWithUntil(payload, 'yoga', 'yoga_end'),
            icon: Icons.self_improvement_rounded,
          ),
          _feedDetailBox(
            label: 'Next Yoga',
            value: _valueWithUntil(payload, 'next_yoga', 'next_yoga_end'),
            icon: Icons.auto_awesome_outlined,
          ),
          _feedDetailBox(
            label: 'Karana',
            value: _valueWithUntil(payload, 'karana', 'karana_end'),
            icon: Icons.temple_hindu_outlined,
          ),
          _feedDetailBox(
            label: 'Next Karana',
            value: _valueWithUntil(payload, 'next_karana', 'next_karana_end'),
            icon: Icons.update_rounded,
          ),

          _feedSectionTitle('Traditional Calendar', Icons.event_note_outlined),

          _feedDetailBox(
            label: 'Paksha',
            value: _payloadValue(payload, ['paksha']),
            icon: Icons.brightness_4_outlined,
          ),
          _feedDetailBox(
            label: 'Weekday',
            value: _payloadValue(payload, ['weekday']),
            icon: Icons.today_outlined,
          ),
          _feedDetailBox(
            label: 'Amanta Month',
            value: _payloadValue(payload, ['amanta_month']),
            icon: Icons.calendar_view_month_outlined,
          ),
          _feedDetailBox(
            label: 'Purnimanta Month',
            value: _payloadValue(payload, ['purnimanta_month']),
            icon: Icons.calendar_month_outlined,
          ),
          _feedDetailBox(
            label: 'Moon Sign',
            value: _payloadValue(payload, ['moon_sign', 'rashi']),
            icon: Icons.nightlight_round,
          ),
          _feedDetailBox(
            label: 'Sun Sign',
            value: _payloadValue(payload, ['sun_sign']),
            icon: Icons.sunny,
          ),

          _feedSectionTitle('Samvat & Calendar', Icons.history_edu_outlined),

          _feedDetailBox(
            label: 'Pravishte / Gate',
            value: _payloadValue(payload, ['pravishte']),
            icon: Icons.numbers_rounded,
          ),
          _feedDetailBox(
            label: 'Shaka Samvat',
            value: _payloadValue(payload, ['shaka_samvat']),
            icon: Icons.history_rounded,
          ),
          _feedDetailBox(
            label: 'Vikram Samvat',
            value: _payloadValue(payload, ['vikram_samvat']),
            icon: Icons.history_toggle_off_rounded,
          ),
          _feedDetailBox(
            label: 'Gujarati Samvat',
            value: _payloadValue(payload, ['gujarati_samvat']),
            icon: Icons.event_repeat_outlined,
          ),

          _feedSectionTitle('Important Timings', Icons.schedule_rounded),

          _feedDetailBox(
            label: 'Rahukalam',
            value: _payloadValue(payload, ['rahukalam']),
            icon: Icons.warning_amber_rounded,
          ),
          _feedDetailBox(
            label: 'Yamagandam',
            value: _payloadValue(payload, ['yamagandam']),
            icon: Icons.timer_off_outlined,
          ),
          _feedDetailBox(
            label: 'Gulika Kalam',
            value: _payloadValue(payload, ['gulika_kalam']),
            icon: Icons.access_time_rounded,
          ),
          _feedDetailBox(
            label: 'Abhijit Muhurta',
            value: _payloadValue(payload, ['abhijit_muhurta']),
            icon: Icons.auto_awesome_rounded,
          ),

          _feedSectionTitle(
            'Today’s Guidance',
            Icons.lightbulb_outline_rounded,
          ),

          _feedDetailBox(
            label: 'Daily Guidance',
            value: _payloadValue(payload, ['daily_guidance']),
            icon: Icons.volunteer_activism_outlined,
          ),
        ];

      case 'quote':
        return [
          _feedSectionTitle('Quote of the Day', Icons.format_quote_rounded),
          _feedDetailBox(
            label: 'Quote',
            value: _payloadValue(payload, ['quote', 'text', 'content']),
            icon: Icons.format_quote_rounded,
          ),
          _feedDetailBox(
            label: 'Author',
            value: _payloadValue(payload, ['author', 'by']),
            icon: Icons.person_outline_rounded,
          ),
          _feedDetailBox(
            label: 'About the Author',
            value: _payloadValue(payload, ['about_author', 'author_bio']),
            icon: Icons.account_circle_outlined,
          ),
          _feedDetailBox(
            label: 'Explanation',
            value: _payloadValue(payload, ['explanation', 'meaning']),
            icon: Icons.lightbulb_outline_rounded,
          ),
          _feedDetailBox(
            label: 'Today’s Reflection',
            value: _payloadValue(payload, ['reflection', 'todays_reflection']),
            icon: Icons.self_improvement_rounded,
          ),
        ];

      case 'story':
        return [
          _feedSectionTitle('Daily Story', Icons.auto_stories_outlined),
          _feedDetailBox(
            label: 'Title',
            value: _payloadValue(payload, ['title', 'story_title']),
            icon: Icons.title_rounded,
          ),
          _feedDetailBox(
            label: 'Reading Time',
            value: _payloadValue(payload, ['reading_time']),
            icon: Icons.schedule_rounded,
          ),
          _feedDetailBox(
            label: 'Story',
            value: _payloadValue(payload, [
              'story',
              'content',
              'text',
              'description',
            ]),
            icon: Icons.auto_stories_outlined,
          ),
          _feedSectionTitle('What It Teaches', Icons.lightbulb_outline_rounded),
          _feedDetailBox(
            label: 'Moral',
            value: _payloadValue(payload, ['moral', 'lesson', 'takeaway']),
            icon: Icons.lightbulb_outline_rounded,
          ),
          _feedDetailBox(
            label: 'Life Lesson',
            value: _payloadValue(payload, ['life_lesson']),
            icon: Icons.volunteer_activism_outlined,
          ),
          _feedDetailBox(
            label: 'Today’s Action',
            value: _payloadValue(payload, ['todays_action', 'today_action']),
            icon: Icons.task_alt_rounded,
          ),
        ];

      case 'recipe':
        return [
          _feedSectionTitle('Recipe', Icons.restaurant_outlined),
          _feedDetailBox(
            label: 'Recipe Name',
            value: _payloadValue(payload, ['recipe_name']),
            icon: Icons.restaurant_menu_rounded,
          ),
          _feedDetailBox(
            label: 'Category & Cuisine',
            value: [
              _text(payload['category']),
              _text(payload['cuisine']),
            ].where((value) => value.isNotEmpty).join(' • '),
            icon: Icons.category_outlined,
          ),
          _feedSectionTitle('Ingredients', Icons.shopping_basket_outlined),
          _recipeIngredients(payload['ingredients']),
          _feedSectionTitle(
            'Cooking Steps',
            Icons.format_list_numbered_rounded,
          ),
          _numberedSteps(payload['steps']),
          _feedDetailBox(
            label: 'Tags',
            value: payload['tags'],
            icon: Icons.sell_outlined,
          ),
          _feedDetailBox(
            label: 'Video Link',
            value: _payloadValue(payload, ['video_url']),
            icon: Icons.play_circle_outline_rounded,
          ),
          _feedDetailBox(
            label: 'Source Link',
            value: _payloadValue(payload, ['source_url']),
            icon: Icons.link_rounded,
          ),
        ];

      case 'news':
        final featured = _asMap(payload['featured_article']);
        return [
          _feedSectionTitle('Top Headline', Icons.newspaper_outlined),
          _feedDetailBox(
            label: _text(featured['title'], 'Top headline'),
            value: _text(featured['description'], _text(featured['content'])),
            icon: Icons.article_outlined,
          ),
          _feedDetailBox(
            label: 'Source & Published',
            value: [
              _text(featured['source_name']),
              _text(featured['published_at']),
            ].where((value) => value.isNotEmpty).join(' • '),
            icon: Icons.public_rounded,
          ),
          _feedSectionTitle('More Headlines', Icons.view_list_rounded),
          _newsList(payload['articles']),
        ];

      case 'movies':
        final featured = _asMap(payload['featured_movie']);
        return [
          _feedSectionTitle('Featured Movie', Icons.movie_outlined),
          _feedDetailBox(
            label: _text(featured['title'], 'Featured movie'),
            value: _text(featured['overview']),
            icon: Icons.description_outlined,
          ),
          _feedDetailBox(
            label: 'Rating & Release',
            value: [
              if (_text(featured['rating']).isNotEmpty)
                '⭐ ${_text(featured['rating'])}',
              _text(featured['release_date']),
              _text(featured['language']),
            ].where((value) => value.isNotEmpty).join(' • '),
            icon: Icons.star_outline_rounded,
          ),
          _feedSectionTitle('Now Playing', Icons.local_movies_outlined),
          _movieList(payload['movies']),
        ];

      case 'music':
        final featured = _asMap(payload['featured_track']);
        return [
          _feedSectionTitle('Trending Track', Icons.music_note_outlined),
          _feedDetailBox(
            label: _text(featured['name'], 'Trending track'),
            value: _text(featured['artist']),
            icon: Icons.album_outlined,
          ),
          _feedDetailBox(
            label: 'Listeners',
            value: _payloadValue(featured, ['listeners']),
            icon: Icons.headphones_outlined,
          ),
          _feedSectionTitle('Trending in India', Icons.trending_up_rounded),
          _musicList(payload['tracks']),
        ];

      case 'cricket':
        final featured = _asMap(payload['featured_match']);
        return [
          _feedSectionTitle('Featured Match', Icons.sports_cricket_outlined),
          _feedDetailBox(
            label: _text(featured['name'], 'Cricket match'),
            value: [
              _text(featured['status']),
              _cricketScoreText(featured['scores']),
              _text(featured['venue']),
              _text(featured['match_type']),
            ].where((value) => value.isNotEmpty).join('\n'),
            icon: Icons.scoreboard_outlined,
          ),
          _feedSectionTitle('Current Matches', Icons.live_tv_outlined),
          _cricketMatches(payload['matches']),
          _feedDetailBox(
            label: 'Last updated',
            value: payload['updated_at'],
            icon: Icons.update_rounded,
          ),
        ];

      case 'gold':
      case 'silver':
        return [
          _feedSectionTitle(
            key == 'gold' ? 'Gold Price' : 'Silver Price',
            Icons.currency_rupee_rounded,
          ),
          _feedDetailBox(
            label: 'Current price',
            value: _payloadValue(payload, [
              'formatted_price',
              'current_price',
              'price',
            ]),
            icon: Icons.currency_rupee_rounded,
          ),
          _feedDetailBox(
            label: 'Unit & Currency',
            value: [
              _text(payload['unit']),
              _text(payload['currency']),
            ].where((value) => value.isNotEmpty).join(' • '),
            icon: Icons.straighten_rounded,
          ),
          _feedDetailBox(
            label: 'Location',
            value: _payloadValue(payload, ['location', 'city']),
            icon: Icons.location_on_outlined,
          ),
          _feedDetailBox(
            label: 'Market note',
            value: payload['trend_note'],
            icon: Icons.show_chart_rounded,
          ),
          _feedDetailBox(
            label: 'Updated',
            value: payload['updated_at'],
            icon: Icons.schedule_rounded,
          ),
        ];

      case 'petrol':
      case 'diesel':
        return [
          _feedSectionTitle(
            key == 'petrol' ? 'Petrol Price' : 'Diesel Price',
            Icons.local_gas_station_outlined,
          ),
          _feedDetailBox(
            label: 'Current price',
            value: payload['current_price'] == null
                ? null
                : '₹${payload['current_price']} / L',
            icon: Icons.currency_rupee_rounded,
          ),
          _feedDetailBox(
            label: 'City',
            value: _payloadValue(payload, ['city', 'location']),
            icon: Icons.location_on_outlined,
          ),
          _feedDetailBox(
            label: 'Price date',
            value: _payloadValue(payload, ['date', 'updated_at']),
            icon: Icons.calendar_today_outlined,
          ),
          _feedDetailBox(
            label: 'Price note',
            value: payload['trend_note'],
            icon: Icons.show_chart_rounded,
          ),
          _feedDetailBox(
            label: 'Fuel saving tip',
            value: payload['fuel_saving_tip'],
            icon: Icons.eco_outlined,
          ),
        ];

      case 'fun_fact':
        return [
          _feedSectionTitle('Did You Know?', Icons.lightbulb_outline_rounded),
          _feedDetailBox(
            label: 'Fact',
            value: _payloadValue(payload, ['fact', 'text', 'content']),
            icon: Icons.lightbulb_outline_rounded,
          ),
          _feedDetailBox(
            label: 'Explanation',
            value: payload['explanation'],
            icon: Icons.psychology_outlined,
          ),
          _feedDetailBox(
            label: 'Did you know?',
            value: payload['did_you_know'],
            icon: Icons.auto_awesome_outlined,
          ),
          _feedDetailBox(
            label: 'Learn more',
            value: payload['learn_more'],
            icon: Icons.school_outlined,
          ),
          _feedDetailBox(
            label: 'Category',
            value: payload['category'],
            icon: Icons.category_outlined,
          ),
        ];

      default:
        return payload.entries
            .where(
              (entry) =>
                  entry.value != null &&
                  entry.value.toString().trim().isNotEmpty,
            )
            .map(
              (entry) => _feedDetailBox(
                label: entry.key
                    .replaceAll('_', ' ')
                    .split(' ')
                    .map(
                      (word) => word.isEmpty
                          ? ''
                          : '${word[0].toUpperCase()}${word.substring(1)}',
                    )
                    .join(' '),
                value: entry.value,
              ),
            )
            .toList();
    }
  }

  String _plainPayloadText(dynamic value, {int depth = 0}) {
    if (value == null || depth > 3) return '';

    if (value is Map) {
      return value.entries
          .where((entry) => !entry.key.toString().startsWith('_'))
          .map((entry) {
            final child = _plainPayloadText(entry.value, depth: depth + 1);
            if (child.trim().isEmpty) return '';
            final label = entry.key
                .toString()
                .replaceAll('_', ' ')
                .split(' ')
                .where((word) => word.isNotEmpty)
                .map((word) => '${word[0].toUpperCase()}${word.substring(1)}')
                .join(' ');
            return '$label: $child';
          })
          .where((line) => line.trim().isNotEmpty)
          .join('\n');
    }

    if (value is List) {
      return value
          .map((item) => _plainPayloadText(item, depth: depth + 1))
          .where((line) => line.trim().isNotEmpty)
          .map((line) => '• $line')
          .join('\n');
    }

    return value.toString().trim();
  }

  String _feedShareText(Map<String, dynamic> item) {
    final payload = _asMap(item['payload_json']);
    final title = _text(item['title'], 'MyDay');
    final subtitle = _text(item['subtitle']);
    final body = _text(item['body']);
    final details = _plainPayloadText(payload);

    final sections = <String>[
      title,
      if (subtitle.isNotEmpty) subtitle,
      if (body.isNotEmpty) body,
      if (details.isNotEmpty) details,
      'Shared from Dayli MyDay',
    ];

    return sections.join('\n\n');
  }

  Future<void> _copyFeed(Map<String, dynamic> item) async {
    await Clipboard.setData(ClipboardData(text: _feedShareText(item)));
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('Copied to clipboard')));
  }

  Future<void> _shareFeed(Map<String, dynamic> item) async {
    final title = _text(item['title'], 'Dayli MyDay');
    await SharePlus.instance.share(
      ShareParams(text: _feedShareText(item), subject: title),
    );
  }

  Future<void> _toggleReadAloud(Map<String, dynamic> item) async {
    if (_isSpeaking) {
      await _flutterTts.stop();
      if (mounted) setState(() => _isSpeaking = false);
      return;
    }

    final text = _feedShareText(
      item,
    ).replaceAll('Shared from Dayli MyDay', '').trim();

    if (text.isEmpty) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Nothing available to read')),
      );
      return;
    }

    await _flutterTts.speak(text);
  }

  Widget _feedActionButton({
    required IconData icon,
    required String label,
    required VoidCallback onPressed,
    bool active = false,
  }) {
    return Expanded(
      child: OutlinedButton.icon(
        onPressed: onPressed,
        icon: Icon(icon, size: 19),
        label: Text(label),
        style: OutlinedButton.styleFrom(
          foregroundColor: active ? Colors.white : _colors.orange,
          backgroundColor: active ? _colors.orange : Colors.white,
          side: BorderSide(color: _colors.orange.withOpacity(0.45)),
          padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
        ),
      ),
    );
  }

  List<Color> _modalBackgroundColors(String key) {
    switch (key) {
      case 'weather':
        return const [Color(0xFFF7FBFF), Color(0xFFEAF5FF)];

      case 'astro':
        return const [Color(0xFFFFFCF5), Color(0xFFFFEECF)];

      case 'gita':
        return const [Color(0xFFFFFBF2), Color(0xFFFFE8C7)];

      case 'health':
        return const [Color(0xFFFFF8FB), Color(0xFFFFE8F1)];

      case 'quote':
        return const [Color(0xFFF7FFFC), Color(0xFFE5F8F1)];

      case 'story':
        return const [Color(0xFFFFFBF4), Color(0xFFFFEBCF)];

      case 'recipe':
        return const [Color(0xFFFFFAF3), Color(0xFFFFE7CF)];

      case 'news':
        return const [Color(0xFFF7FAFF), Color(0xFFE8F0FF)];

      case 'movies':
        return const [Color(0xFFFFF7F9), Color(0xFFFFE7ED)];

      case 'music':
        return const [Color(0xFFFBF8FF), Color(0xFFF0E7FF)];

      case 'cricket':
        return const [Color(0xFFF6FFF8), Color(0xFFE4F7E9)];

      case 'gold':
        return const [Color(0xFFFFFDF3), Color(0xFFFFF0B8)];

      case 'silver':
        return const [Color(0xFFFCFCFD), Color(0xFFECEFF3)];

      case 'petrol':
      case 'diesel':
        return const [Color(0xFFFFF8F6), Color(0xFFFFE8E1)];

      case 'fun_fact':
        return const [Color(0xFFF6FCFF), Color(0xFFE3F5FF)];

      default:
        return const [Color(0xFFFAF8F4), Color(0xFFF4EFE8)];
    }
  }

  IconData _modalPatternIcon(String key) {
    switch (key) {
      case 'astro':
      case 'gita':
        return Icons.filter_vintage_rounded;

      case 'weather':
        return Icons.cloud_outlined;

      case 'health':
        return Icons.favorite_border_rounded;

      case 'recipe':
        return Icons.restaurant_outlined;

      case 'news':
        return Icons.public_rounded;

      case 'movies':
        return Icons.movie_outlined;

      case 'music':
        return Icons.music_note_rounded;

      case 'cricket':
        return Icons.sports_cricket_rounded;

      case 'gold':
      case 'silver':
        return Icons.auto_awesome_rounded;

      case 'petrol':
      case 'diesel':
        return Icons.local_gas_station_outlined;

      default:
        return Icons.auto_awesome_outlined;
    }
  }

  void _showFeedDetailsDialog(Map<String, dynamic> item) {
    final payload = _asMap(item['payload_json']);

    final key = _text(
      item['interest_key'],
      _text(item['key'], _text(item['type'], _text(payload['source']))),
    );

    final title = _text(item['title'], _labelForKey(key));
    final subtitle = _text(item['subtitle']);
    final body = _text(item['body']);
    final imageUrl = _text(item['image_url']);

    final modalColors = _modalBackgroundColors(key);
    final modalPatternIcon = _modalPatternIcon(key);

    showDialog(
      context: context,
      barrierDismissible: true,
      barrierColor: Colors.black.withOpacity(0.65),
      builder: (dialogContext) {
        final screenHeight = MediaQuery.of(dialogContext).size.height;
        final screenWidth = MediaQuery.of(dialogContext).size.width;

        return Dialog(
          backgroundColor: Colors.transparent,
          insetPadding: const EdgeInsets.symmetric(
            horizontal: 14,
            vertical: 24,
          ),
          child: Container(
            width: screenWidth,
            height: screenHeight * 0.88,
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: modalColors,
              ),
              borderRadius: BorderRadius.circular(26),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withOpacity(0.25),
                  blurRadius: 30,
                  offset: const Offset(0, 14),
                ),
              ],
            ),
            clipBehavior: Clip.antiAlias,
            child: Stack(
              children: [
                Positioned(
                  top: 235,
                  right: -34,
                  child: IgnorePointer(
                    child: Icon(
                      modalPatternIcon,
                      size: 170,
                      color: _colors.orange.withOpacity(0.055),
                    ),
                  ),
                ),
                Positioned(
                  bottom: 60,
                  left: -42,
                  child: IgnorePointer(
                    child: Icon(
                      modalPatternIcon,
                      size: 150,
                      color: _colors.orange.withOpacity(0.045),
                    ),
                  ),
                ),
                Column(
                  children: [
                    SizedBox(
                      height: 210,
                      width: double.infinity,
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          if (imageUrl.isNotEmpty)
                            Image.network(
                              imageUrl,
                              fit: BoxFit.cover,
                              webHtmlElementStrategy:
                                  WebHtmlElementStrategy.prefer,
                              errorBuilder: (context, error, stackTrace) {
                                return Container(
                                  color: const Color(0xFFF1ECE6),
                                );
                              },
                            )
                          else
                            Container(color: const Color(0xFFF1ECE6)),
                          Container(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                colors: [
                                  Colors.black.withOpacity(0.05),
                                  Colors.black.withOpacity(0.60),
                                ],
                              ),
                            ),
                          ),
                          Positioned(
                            left: 18,
                            right: 60,
                            bottom: 18,
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                Container(
                                  width: 54,
                                  height: 54,
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFFFF1E6),
                                    borderRadius: BorderRadius.circular(17),
                                  ),
                                  child: Icon(
                                    _iconFor(key),
                                    color: _colors.orange,
                                    size: 27,
                                  ),
                                ),
                                const SizedBox(width: 13),
                                Expanded(
                                  child: Text(
                                    title,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 22,
                                      height: 1.15,
                                      fontWeight: FontWeight.w900,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Positioned(
                            top: 12,
                            right: 12,
                            child: Material(
                              color: Colors.white.withOpacity(0.94),
                              shape: const CircleBorder(),
                              child: IconButton(
                                onPressed: () =>
                                    Navigator.of(dialogContext).pop(),
                                icon: const Icon(Icons.close_rounded),
                                color: const Color(0xFF222222),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    Expanded(
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.fromLTRB(20, 20, 20, 28),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (subtitle.isNotEmpty) ...[
                              Text(
                                subtitle,
                                style: const TextStyle(
                                  color: Color(0xFF242424),
                                  fontSize: 23,
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                              const SizedBox(height: 12),
                            ],
                            if (body.isNotEmpty && key != 'astro')
                              Container(
                                width: double.infinity,
                                padding: const EdgeInsets.all(16),
                                decoration: BoxDecoration(
                                  color: Colors.white,
                                  borderRadius: BorderRadius.circular(18),
                                  border: Border.all(
                                    color: const Color(0xFFE9E2D9),
                                  ),
                                ),
                                child: SelectableText(
                                  body,
                                  style: const TextStyle(
                                    color: Color(0xFF555555),
                                    fontSize: 16,
                                    height: 1.55,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ),
                            if (payload.isNotEmpty) ...[
                              const SizedBox(height: 18),
                              if (key != 'astro')
                                Text(
                                  'Details',
                                  style: TextStyle(
                                    color: _colors.ink,
                                    fontSize: 18,
                                    fontWeight: FontWeight.w900,
                                  ),
                                ),
                              if (key != 'astro') const SizedBox(height: 12),
                              ..._buildFeedDetailSections(
                                key,
                                payload,
                              ).where((widget) => widget is! SizedBox),
                            ],
                            const SizedBox(height: 20),
                            StatefulBuilder(
                              builder: (context, setActionState) {
                                return Row(
                                  children: [
                                    _feedActionButton(
                                      icon: Icons.copy_rounded,
                                      label: 'Copy',
                                      onPressed: () => _copyFeed(item),
                                    ),
                                    const SizedBox(width: 8),
                                    _feedActionButton(
                                      icon: Icons.share_rounded,
                                      label: 'Share',
                                      onPressed: () => _shareFeed(item),
                                    ),
                                    const SizedBox(width: 8),
                                    _feedActionButton(
                                      icon: _isSpeaking
                                          ? Icons.stop_circle_outlined
                                          : Icons.volume_up_outlined,
                                      label: _isSpeaking ? 'Stop' : 'Listen',
                                      active: _isSpeaking,
                                      onPressed: () async {
                                        await _toggleReadAloud(item);
                                        if (context.mounted) {
                                          setActionState(() {});
                                        }
                                      },
                                    ),
                                  ],
                                );
                              },
                            ),
                            const SizedBox(height: 12),
                            SizedBox(
                              width: double.infinity,
                              child: ElevatedButton.icon(
                                onPressed: () =>
                                    Navigator.of(dialogContext).pop(),
                                icon: const Icon(Icons.close_rounded),
                                label: const Text('Close'),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: _colors.orange,
                                  foregroundColor: Colors.white,
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 14,
                                  ),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(16),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildNotes() {
    return _simpleList(
      title: 'Notes',
      buttonText: '+ Add note',
      onAdd: () => _showNoteSheet(),
      emptyText: 'No notes yet. Tap + Add note to create your first note.',
      children: _notes.map((n) {
        final item = _asMap(n);
        final id = int.tryParse(_text(item['id']));
        final pinned = item['is_pinned'] == true;
        return _noteTile(
          note: item,
          id: id,
          title: _text(item['title'], 'Note'),
          body: _text(item['body'], 'No details'),
          isPinned: pinned,
        );
      }).toList(),
    );
  }

  Widget _buildTodos() {
    return _simpleList(
      title: 'Todos',
      buttonText: '+ Add todo',
      onAdd: () => _showTodoDialog(),
      emptyText: 'No todos yet. Tap + Add todo to create your first task.',
      children: _todos.map((t) {
        final item = _asMap(t);
        final id = int.tryParse(_text(item['id']));
        final completed = _text(item['status']) == 'completed';
        return _todoTile(
          todo: item,
          id: id,
          title: _text(item['title'], 'Todo'),
          description: _text(item['description']),
          priority: _text(item['priority'], 'normal'),
          completed: completed,
        );
      }).toList(),
    );
  }

  Widget _buildRoutines() {
    return _simpleList(
      title: 'Routines',
      buttonText: '+ Add routine',
      onAdd: () => _showRoutineDialog(),
      emptyText:
          'No routines yet. Tap + Add routine to create your first habit.',
      children: _routines.map((r) {
        final item = _asMap(r);
        final id = int.tryParse(_text(item['id']));
        final logs = item['logs'] is List ? item['logs'] as List : <dynamic>[];
        String todayStatus = 'pending';
        if (logs.isNotEmpty) {
          todayStatus = _text(_asMap(logs.first)['status'], 'pending');
        }
        return _routineTile(
          routine: item,
          id: id,
          title: _text(item['title'], 'Routine'),
          description: _text(item['description']),
          frequency: _text(item['frequency_type'], 'daily'),
          time: _text(item['time_of_day']),
          currentStreak: _text(item['current_streak'], '0'),
          bestStreak: _text(item['best_streak'], '0'),
          todayStatus: todayStatus,
        );
      }).toList(),
    );
  }

  Widget _buildVault() {
    final items = [
      _VaultUiItem(
        'People',
        'Save contacts and important people',
        Icons.people_outline,
        const Color(0xFFEAF4FF),
        const Color(0xFF1565C0),
      ),
      _VaultUiItem(
        'Important Dates',
        'Remember birthdays and anniversaries',
        Icons.event_outlined,
        const Color(0xFFEAF7EA),
        const Color(0xFF2E7D32),
      ),
      _VaultUiItem(
        'Documents',
        'Store IDs and important files',
        Icons.description_outlined,
        const Color(0xFFF3EDFF),
        const Color(0xFF5E35B1),
      ),
      _VaultUiItem(
        'Custom Data',
        'Save anything that matters',
        Icons.extension_outlined,
        const Color(0xFFFFF3E0),
        const Color(0xFFEF6C00),
      ),
    ];

    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 6, 10, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Your Vault',
            style: TextStyle(fontSize: 26, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 4),
          const Text(
            'Save what matters. Access anytime, securely.',
            style: TextStyle(fontSize: 14, color: Colors.black54),
          ),
          const SizedBox(height: 16),
          GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: items.length,
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 2,
              mainAxisSpacing: 10,
              crossAxisSpacing: 10,
              childAspectRatio: 1.28,
            ),
            itemBuilder: (context, index) => _vaultCard(items[index]),
          ),
        ],
      ),
    );
  }

  Widget _vaultCard(_VaultUiItem item) {
    return InkWell(
      borderRadius: BorderRadius.circular(22),
      onTap: () {
        Widget screen;

        switch (item.title) {
          case 'People':
            screen = const VaultPeopleScreen();
            break;
          case 'Important Dates':
            screen = const VaultDatesScreen();
            break;
          case 'Documents':
            screen = const VaultDocumentsScreen();
            break;
          case 'Custom Data':
            screen = const VaultCustomScreen();
            break;
          default:
            return;
        }

        Navigator.push(context, MaterialPageRoute(builder: (_) => screen));
      },
      child: Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: item.bg,
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: item.color.withOpacity(0.22)),
          boxShadow: const [
            BoxShadow(
              color: Color(0x12000000),
              blurRadius: 10,
              offset: Offset(0, 4),
            ),
          ],
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 42,
              height: 42,
              decoration: const BoxDecoration(
                color: Colors.white,
                shape: BoxShape.circle,
              ),
              child: Icon(item.icon, color: item.color, size: 30),
            ),
            const SizedBox(height: 12),
            Text(
              item.title,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: item.color,
                fontSize: 15,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              item.subtitle,
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: Colors.black54,
                fontSize: 11,
                height: 1.25,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _simpleList({
    required String title,
    required String buttonText,
    required String emptyText,
    required List<Widget> children,
    VoidCallback? onAdd,
  }) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                title,
                style: const TextStyle(
                  color: Color(0xFF343A40),
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const Spacer(),
              TextButton(
                onPressed: onAdd,
                style: TextButton.styleFrom(
                  foregroundColor: const Color(0xFF4F6EF7),
                ),
                child: Text(
                  buttonText,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (children.isEmpty) _emptyCard(emptyText) else ...children,
        ],
      ),
    );
  }

  String _noteCategory(Map<String, dynamic> note, bool isPinned) {
    final category = _text(note['category']).toLowerCase();

    if (category.isNotEmpty) {
      return category;
    }

    return isPinned ? 'personal' : 'work';
  }

  Color _noteCategoryColor(String category) {
    switch (category.toLowerCase()) {
      case 'personal':
        return const Color(0xFFEF6C00);

      case 'work':
        return const Color(0xFF4F6EF7);

      case 'family':
        return const Color(0xFF2E8B57);

      case 'finance':
        return const Color(0xFF7C4DCC);

      case 'reminder':
        return const Color(0xFFC62828);

      case 'shopping':
        return const Color(0xFF00897B);

      default:
        return const Color(0xFF7A9B76);
    }
  }

  Color _noteCategoryBackground(String category) {
    switch (category.toLowerCase()) {
      case 'personal':
        return const Color(0xFFFFF0E5);

      case 'work':
        return const Color(0xFFE9EEFF);

      case 'family':
        return const Color(0xFFEAF6EC);

      case 'finance':
        return const Color(0xFFF2EBFF);

      case 'reminder':
        return const Color(0xFFFFE8E8);

      case 'shopping':
        return const Color(0xFFE5F6F4);

      default:
        return const Color(0xFFF1F4EF);
    }
  }

  IconData _noteCategoryIcon(String category) {
    switch (category.toLowerCase()) {
      case 'personal':
        return Icons.person_rounded;

      case 'work':
        return Icons.work_rounded;

      case 'family':
        return Icons.family_restroom_rounded;

      case 'finance':
        return Icons.account_balance_wallet_rounded;

      case 'reminder':
        return Icons.notifications_active_rounded;

      case 'shopping':
        return Icons.shopping_bag_rounded;

      default:
        return Icons.sticky_note_2_outlined;
    }
  }

  String _noteCategoryLabel(String category) {
    if (category.isEmpty) return 'Note';

    return '${category[0].toUpperCase()}${category.substring(1)}';
  }

  Widget _noteTile({
    required Map<String, dynamic> note,
    required int? id,
    required String title,
    required String body,
    required bool isPinned,
  }) {
    final category = _noteCategory(note, isPinned);
    final accent = _noteCategoryColor(category);
    final bg = _noteCategoryBackground(category);
    final categoryIcon = _noteCategoryIcon(category);
    final categoryLabel = _noteCategoryLabel(category);

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.07),
            blurRadius: 12,
            offset: const Offset(0, 5),
          ),
        ],
        border: Border.all(color: const Color(0xFFECE7DD)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(
                    color: bg,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Icon(categoryIcon, color: accent, size: 22),
                ),

                const SizedBox(width: 12),

                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFF343A40),
                        ),
                      ),

                      const SizedBox(height: 3),

                      Text(
                        body,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 13,
                          color: Color(0xFF6C757D),
                          height: 1.25,
                        ),
                      ),

                      const SizedBox(height: 7),

                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: bg,
                          borderRadius: BorderRadius.circular(9),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(categoryIcon, size: 13, color: accent),
                            const SizedBox(width: 4),
                            Text(
                              categoryLabel,
                              style: TextStyle(
                                color: accent,
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),

                Column(
                  children: [
                    Icon(
                      isPinned
                          ? Icons.push_pin_rounded
                          : Icons.push_pin_outlined,
                      color: isPinned ? _colors.primary : _colors.hideGrey,
                      size: 18,
                    ),

                    Container(
                      margin: const EdgeInsets.only(top: 6),
                      width: 34,
                      height: 34,
                      decoration: BoxDecoration(
                        color: const Color(0xFFF8F8F8),
                        shape: BoxShape.circle,
                        border: Border.all(color: const Color(0xFFE9E9E9)),
                      ),
                      child: PopupMenuButton<String>(
                        padding: EdgeInsets.zero,
                        icon: const Icon(
                          Icons.more_vert,
                          size: 20,
                          color: Color(0xFF6C757D),
                        ),
                        onSelected: (value) {
                          if (value == 'edit') {
                            _showNoteSheet(note: note);
                          } else if (value == 'delete' && id != null) {
                            _deleteNote(id);
                          }
                        },
                        itemBuilder: (context) => const [
                          PopupMenuItem(value: 'edit', child: Text('Edit')),
                          PopupMenuItem(value: 'delete', child: Text('Delete')),
                        ],
                      ),
                    ),
                  ],
                ),
              ],
            ),

            const SizedBox(height: 8),

            const Divider(height: 1, color: Color(0xFFECE7DD)),

            const SizedBox(height: 6),

            const Row(
              children: [
                Icon(
                  Icons.access_time_rounded,
                  color: Color(0xFF6C757D),
                  size: 14,
                ),
                SizedBox(width: 6),
                Text(
                  'Updated recently',
                  style: TextStyle(color: Color(0xFF6C757D), fontSize: 11),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _todoTile({
    required Map<String, dynamic> todo,
    required int? id,
    required String title,
    required String description,
    required String priority,
    required bool completed,
  }) {
    final accent = completed
        ? const Color(0xFF16A34A)
        : const Color(0xFFFF7A1A);
    final bg = completed ? const Color(0xFFEAF7EA) : const Color(0xFFFFF1E7);

    final priorityText = priority.isEmpty ? 'normal' : priority;
    final priorityColor = priorityText == 'high'
        ? const Color(0xFFDC2626)
        : priorityText == 'low'
        ? const Color(0xFF16A34A)
        : const Color(0xFFFF7A1A);

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.05),
            blurRadius: 12,
            offset: const Offset(0, 5),
          ),
        ],
        border: Border.all(color: const Color(0xFFF2E6D8)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            InkWell(
              borderRadius: BorderRadius.circular(16),
              onTap: id == null
                  ? null
                  : completed
                  ? () => _reopenTodo(id)
                  : () => _completeTodo(id),
              child: Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: bg,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Icon(
                  completed
                      ? Icons.check_circle_rounded
                      : Icons.radio_button_unchecked_rounded,
                  color: accent,
                  size: 24,
                ),
              ),
            ),

            const SizedBox(width: 12),

            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                      color: completed
                          ? const Color(0xFF9CA3AF)
                          : const Color(0xFF222222),
                      decoration: completed ? TextDecoration.lineThrough : null,
                    ),
                  ),
                  const SizedBox(height: 3),
                  if (description.isNotEmpty)
                    Text(
                      description,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 13,
                        color: Color(0xFF666666),
                        height: 1.25,
                      ),
                    ),
                  const SizedBox(height: 7),
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: priorityColor.withOpacity(0.10),
                          borderRadius: BorderRadius.circular(9),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.flag_rounded,
                              size: 13,
                              color: priorityColor,
                            ),
                            const SizedBox(width: 4),
                            Text(
                              priorityText,
                              style: TextStyle(
                                color: priorityColor,
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      if (completed)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFFEAF7EA),
                            borderRadius: BorderRadius.circular(9),
                          ),
                          child: const Text(
                            'Completed',
                            style: TextStyle(
                              color: Color(0xFF16A34A),
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),

            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                color: const Color(0xFFF8F8F8),
                shape: BoxShape.circle,
                border: Border.all(color: const Color(0xFFE9E9E9)),
              ),
              child: PopupMenuButton<String>(
                padding: EdgeInsets.zero,
                icon: const Icon(Icons.more_vert, size: 20),
                onSelected: (value) {
                  if (value == 'edit') {
                    _showTodoDialog(todo: todo);
                  } else if (value == 'complete' && id != null) {
                    _completeTodo(id);
                  } else if (value == 'reopen' && id != null) {
                    _reopenTodo(id);
                  } else if (value == 'delete' && id != null) {
                    _deleteTodo(id);
                  }
                },
                itemBuilder: (context) => [
                  const PopupMenuItem(value: 'edit', child: Text('Edit')),
                  if (!completed)
                    const PopupMenuItem(
                      value: 'complete',
                      child: Text('Complete'),
                    ),
                  if (completed)
                    const PopupMenuItem(value: 'reopen', child: Text('Reopen')),
                  const PopupMenuItem(value: 'delete', child: Text('Delete')),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _routineTile({
    required Map<String, dynamic> routine,
    required int? id,
    required String title,
    required String description,
    required String frequency,
    required String time,
    required String currentStreak,
    required String bestStreak,
    required String todayStatus,
  }) {
    final completed = todayStatus == 'completed';
    final skipped = todayStatus == 'skipped';

    final accent = completed
        ? const Color(0xFF16A34A)
        : skipped
        ? const Color(0xFF6B7280)
        : const Color(0xFFFF7A1A);

    final bg = completed
        ? const Color(0xFFEAF7EA)
        : skipped
        ? const Color(0xFFF3F4F6)
        : const Color(0xFFFFF1E7);

    final displayTime = time.isNotEmpty
        ? (time.length >= 5 ? time.substring(0, 5) : time)
        : '';

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.05),
            blurRadius: 12,
            offset: const Offset(0, 5),
          ),
        ],
        border: Border.all(color: const Color(0xFFF2E6D8)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            InkWell(
              borderRadius: BorderRadius.circular(16),
              onTap: id == null
                  ? null
                  : completed
                  ? () => _reopenRoutine(id)
                  : () => _completeRoutine(id),
              child: Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: bg,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Icon(
                  completed
                      ? Icons.check_circle_rounded
                      : skipped
                      ? Icons.remove_circle_outline_rounded
                      : Icons.radio_button_unchecked_rounded,
                  color: accent,
                  size: 24,
                ),
              ),
            ),

            const SizedBox(width: 12),

            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                      color: completed
                          ? const Color(0xFF9CA3AF)
                          : const Color(0xFF222222),
                      decoration: completed ? TextDecoration.lineThrough : null,
                    ),
                  ),

                  const SizedBox(height: 3),

                  if (description.isNotEmpty)
                    Text(
                      description,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 13,
                        color: Color(0xFF666666),
                      ),
                    ),

                  const SizedBox(height: 7),

                  Wrap(
                    spacing: 6,
                    runSpacing: 5,
                    children: [
                      _routineChip(
                        icon: Icons.repeat_rounded,
                        text: frequency,
                        color: const Color(0xFFDB2777),
                      ),
                      if (displayTime.isNotEmpty)
                        _routineChip(
                          icon: Icons.schedule_rounded,
                          text: displayTime,
                          color: const Color(0xFF2563EB),
                        ),
                      _routineChip(
                        icon: Icons.local_fire_department_rounded,
                        text: '$currentStreak day',
                        color: const Color(0xFFFF7A1A),
                      ),
                      _routineChip(
                        icon: Icons.emoji_events_rounded,
                        text: 'Best $bestStreak',
                        color: const Color(0xFFF59E0B),
                      ),
                    ],
                  ),
                ],
              ),
            ),

            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                color: const Color(0xFFF8F8F8),
                shape: BoxShape.circle,
                border: Border.all(color: const Color(0xFFE9E9E9)),
              ),
              child: PopupMenuButton<String>(
                padding: EdgeInsets.zero,
                icon: const Icon(Icons.more_vert, size: 20),
                onSelected: (value) {
                  if (value == 'edit') {
                    _showRoutineDialog(routine: routine);
                  } else if (value == 'complete' && id != null) {
                    _completeRoutine(id);
                  } else if (value == 'skip' && id != null) {
                    _skipRoutine(id);
                  } else if (value == 'reopen' && id != null) {
                    _reopenRoutine(id);
                  } else if (value == 'delete' && id != null) {
                    _deleteRoutine(id);
                  }
                },
                itemBuilder: (context) => [
                  const PopupMenuItem(value: 'edit', child: Text('Edit')),
                  if (!completed)
                    const PopupMenuItem(
                      value: 'complete',
                      child: Text('Complete today'),
                    ),
                  if (!skipped)
                    const PopupMenuItem(
                      value: 'skip',
                      child: Text('Skip today'),
                    ),
                  if (completed || skipped)
                    const PopupMenuItem(
                      value: 'reopen',
                      child: Text('Reopen today'),
                    ),
                  const PopupMenuItem(value: 'delete', child: Text('Delete')),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _routineChip({
    required IconData icon,
    required String text,
    required Color color,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withOpacity(0.10),
        borderRadius: BorderRadius.circular(9),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: color),
          const SizedBox(width: 4),
          Text(
            text,
            style: TextStyle(
              color: color,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }

  Widget _tile(IconData icon, String title, String subtitle) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: _cardDecoration(Colors.white),
      child: Row(
        children: [
          _iconBox(icon, _colors.wheat, 42),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: _titleStyle(14)),
                const SizedBox(height: 4),
                Text(subtitle, style: _subtleStyle(13)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _emptyCard(String text) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(16),
        decoration: _cardDecoration(Colors.white),
        child: Text(text, style: _subtleStyle()),
      ),
    );
  }

  Widget _sectionTitle(String title) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 2, 16, 4),
      child: Text(title, style: _titleStyle(18)),
    );
  }

  Widget _iconBox(IconData icon, Color bg, double size, {Color? iconColor}) {
    return Container(
      height: size,
      width: size,
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(size * 0.30),
      ),
      child: Icon(icon, color: iconColor ?? _colors.orange, size: size * 0.46),
    );
  }

  String _labelForKey(String key) {
    switch (key) {
      case 'weather':
        return 'Weather';
      case 'astro':
        return 'Astro';
      case 'quote':
        return 'Quote of the Day';
      case 'gita':
        return 'Gita Verse';
      case 'story':
        return 'Daily Story';
      case 'movies':
        return 'Movies';
      case 'music':
        return 'Music';
      case 'news':
        return 'News';
      case 'cricket':
        return 'Cricket';
      case 'health':
        return 'Health Tip';
      case 'recipe':
        return 'Recipe';
      case 'gold':
        return 'Gold Price';
      case 'silver':
        return 'Silver Price';
      case 'petrol':
        return 'Petrol Price';
      case 'diesel':
        return 'Diesel Price';
      case 'fun_fact':
        return 'Fun Fact';
      default:
        return 'MyDay';
    }
  }

  IconData _iconFor(String key) {
    switch (key) {
      case 'weather':
        return Icons.cloud_outlined;
      case 'astro':
        return Icons.temple_hindu_outlined;
      case 'quote':
        return Icons.format_quote;
      case 'gita':
        return Icons.menu_book_outlined;
      case 'story':
        return Icons.auto_stories_outlined;
      case 'movies':
        return Icons.movie_outlined;
      case 'music':
        return Icons.music_note_outlined;
      case 'news':
        return Icons.newspaper_outlined;
      case 'cricket':
        return Icons.sports_cricket_outlined;
      case 'gold':
        return Icons.paid_outlined;
      case 'silver':
        return Icons.toll_outlined;
      case 'petrol':
      case 'diesel':
        return Icons.local_gas_station_outlined;
      case 'health':
        return Icons.favorite_border;
      case 'recipe':
        return Icons.restaurant_outlined;
      case 'fun_fact':
        return Icons.lightbulb_outline;
      default:
        return Icons.favorite_border;
    }
  }

  String _fallbackDateText() {
    final now = DateTime.now();
    const weekdays = [
      'Monday',
      'Tuesday',
      'Wednesday',
      'Thursday',
      'Friday',
      'Saturday',
      'Sunday',
    ];
    const months = [
      'January',
      'February',
      'March',
      'April',
      'May',
      'June',
      'July',
      'August',
      'September',
      'October',
      'November',
      'December',
    ];
    return '${weekdays[now.weekday - 1]}, ${now.day} ${months[now.month - 1]} ${now.year}';
  }

  BoxDecoration _cardDecoration(Color color) {
    return BoxDecoration(
      color: color,
      borderRadius: BorderRadius.circular(18),
      border: Border.all(color: _colors.stroke),
      boxShadow: [
        BoxShadow(
          color: Colors.black.withOpacity(0.025),
          blurRadius: 12,
          offset: const Offset(0, 4),
        ),
      ],
    );
  }

  TextStyle _titleStyle(double size) => TextStyle(
    fontSize: size,
    fontWeight: FontWeight.w800,
    color: _colors.ink,
  );

  TextStyle _subtleStyle([double size = 13]) =>
      TextStyle(fontSize: size, color: _colors.subtle, height: 1.35);
}

class _VaultUiItem {
  final String title;
  final String subtitle;
  final IconData icon;
  final Color bg;
  final Color color;

  const _VaultUiItem(this.title, this.subtitle, this.icon, this.bg, this.color);
}

class _MyDayColors {
  final Color bg = const Color(0xFFFAF7EF);
  final Color surface = const Color(0xFFF8F8F2);

  final Color primary = const Color(0xFF7A9B76);
  final Color wheat = const Color(0xFFE7D7A5);
  final Color peach = const Color(0xFFFFE7D7);

  final Color orange = const Color(0xFFFF7A1A);
  final Color linkBlue = const Color(0xFF1565C0);
  final Color hideGrey = const Color(0xFF6C757D);

  final Color ink = const Color(0xFF343A40);
  final Color subtle = const Color(0xFF6C757D);
  final Color stroke = const Color(0xFFE9ECEF);
}

class _MyDayModule {
  final String title;
  final IconData icon;
  const _MyDayModule(this.title, this.icon);
}
