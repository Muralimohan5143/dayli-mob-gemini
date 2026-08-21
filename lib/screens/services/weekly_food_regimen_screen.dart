import 'package:flutter/material.dart';

class WeeklyFoodRegimenScreen extends StatefulWidget {
  const WeeklyFoodRegimenScreen({super.key});

  @override
  State<WeeklyFoodRegimenScreen> createState() =>
      _WeeklyFoodRegimenScreenState();
}

class _WeeklyFoodRegimenScreenState extends State<WeeklyFoodRegimenScreen> {
  final List<String> days = const [
    'Monday',
    'Tuesday',
    'Wednesday',
    'Thursday',
    'Friday',
    'Saturday',
    'Sunday',
  ];

  final List<String> meals = const ['Breakfast', 'Lunch', 'Dinner'];

  final Map<String, TextEditingController> _controllers = {};

  @override
  void initState() {
    super.initState();

    for (final day in days) {
      for (final meal in meals) {
        _controllers['$day-$meal'] = TextEditingController();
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

  void _saveRegimen() {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Weekly regimen saved locally for now')),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFFFF8F3),
      appBar: AppBar(
        title: const Text('Weekly Regimen'),
        backgroundColor: const Color(0xFFFFDDBA),
        foregroundColor: const Color(0xFF2D2420),
        elevation: 0,
      ),
      body: ListView.builder(
        padding: const EdgeInsets.all(16),
        itemCount: days.length,
        itemBuilder: (context, index) {
          final day = days[index];

          return Container(
            margin: const EdgeInsets.only(bottom: 16),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: const Color(0xFFFFEFE4),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: const Color(0xFFEAD9CC)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  day,
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                    color: Color(0xFF2D2420),
                  ),
                ),
                const SizedBox(height: 12),

                ...meals.map((meal) {
                  final key = '$day-$meal';

                  return Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: TextField(
                      controller: _controllers[key],
                      maxLines: 2,
                      decoration: InputDecoration(
                        labelText: meal,
                        hintText: 'Eg: less spicy, chapati only, no onion...',
                        filled: true,
                        fillColor: Colors.white,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(14),
                          borderSide: const BorderSide(
                            color: Color(0xFFEAD9CC),
                          ),
                        ),
                      ),
                    ),
                  );
                }),
              ],
            ),
          );
        },
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: ElevatedButton(
            onPressed: _saveRegimen,
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFFFA726),
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(vertical: 15),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
            ),
            child: const Text(
              'Save Weekly Regimen',
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
        ),
      ),
    );
  }
}
