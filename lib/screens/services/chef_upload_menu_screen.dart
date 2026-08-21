import 'package:flutter/material.dart';
import 'package:dayli/services/home_food_api.dart';

class ChefUploadMenuScreen extends StatefulWidget {
  final String apiBaseUrl;
  final String authToken;

  const ChefUploadMenuScreen({
    super.key,
    required this.apiBaseUrl,
    required this.authToken,
  });

  @override
  State<ChefUploadMenuScreen> createState() => _ChefUploadMenuScreenState();
}

class _ChefUploadMenuScreenState extends State<ChefUploadMenuScreen> {
  final _formKey = GlobalKey<FormState>();

  final _titleController = TextEditingController();
  final _descriptionController = TextEditingController();
  final _priceController = TextEditingController();
  final _qtyController = TextEditingController();

  DateTime _menuDate = DateTime.now();
  String _mealType = 'lunch';
  bool _isVeg = true;

  @override
  void dispose() {
    _titleController.dispose();
    _descriptionController.dispose();
    _priceController.dispose();
    _qtyController.dispose();
    super.dispose();
  }

  Future<void> _saveMenu() async {
    if (!_formKey.currentState!.validate()) return;

    try {
      final api = HomeFoodApi(
        apiBaseUrl: widget.apiBaseUrl,
        authToken: widget.authToken,
      );

      await api.uploadMenu(
        menuDate:
            '${_menuDate.year}-${_menuDate.month.toString().padLeft(2, '0')}-${_menuDate.day.toString().padLeft(2, '0')}',
        mealType: _mealType,
        title: _titleController.text.trim(),
        description: _descriptionController.text.trim(),
        price: double.parse(_priceController.text.trim()),
        isVeg: _isVeg,
        availableQty: int.parse(_qtyController.text.trim()),
      );

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Menu uploaded successfully')),
      );

      Navigator.pop(context);
    } catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(e.toString())));
    }
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _menuDate,
      firstDate: DateTime.now().subtract(const Duration(days: 1)),
      lastDate: DateTime.now().add(const Duration(days: 30)),
    );

    if (picked != null) {
      setState(() => _menuDate = picked);
    }
  }

  String _formatDate(DateTime date) {
    return '${date.day}-${date.month}-${date.year}';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFFFF8F3),
      appBar: AppBar(
        title: const Text('Chef Upload Menu'),
        backgroundColor: const Color(0xFFFFDDBA),
        foregroundColor: const Color(0xFF2D2420),
        elevation: 0,
      ),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            _sectionTitle('Menu Date'),
            InkWell(
              onTap: _pickDate,
              borderRadius: BorderRadius.circular(14),
              child: _boxRow(
                icon: Icons.calendar_month,
                title: _formatDate(_menuDate),
                trailing: Icons.edit_calendar,
              ),
            ),

            const SizedBox(height: 16),
            _sectionTitle('Meal Type'),
            Row(
              children: [
                _mealChip('breakfast', 'Breakfast'),
                const SizedBox(width: 8),
                _mealChip('lunch', 'Lunch'),
                const SizedBox(width: 8),
                _mealChip('dinner', 'Dinner'),
              ],
            ),

            const SizedBox(height: 16),
            _sectionTitle('Food Details'),
            _input(
              controller: _titleController,
              label: 'Menu Title',
              hint: 'Eg: Rice, Dal, Curry, Curd',
              validator: 'Enter menu title',
            ),
            const SizedBox(height: 12),
            _input(
              controller: _descriptionController,
              label: 'Description',
              hint: 'Eg: Home style Andhra lunch',
              maxLines: 3,
            ),

            const SizedBox(height: 16),
            _sectionTitle('Price & Quantity'),
            Row(
              children: [
                Expanded(
                  child: _input(
                    controller: _priceController,
                    label: 'Price',
                    hint: '90',
                    keyboardType: TextInputType.number,
                    validator: 'Enter price',
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _input(
                    controller: _qtyController,
                    label: 'Available Qty',
                    hint: '25',
                    keyboardType: TextInputType.number,
                    validator: 'Enter quantity',
                  ),
                ),
              ],
            ),

            const SizedBox(height: 16),
            SwitchListTile(
              value: _isVeg,
              onChanged: (value) => setState(() => _isVeg = value),
              title: const Text(
                'Vegetarian',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
              subtitle: Text(_isVeg ? 'Veg menu' : 'Non-veg menu'),
              activeColor: Colors.green,
              tileColor: const Color(0xFFFFEFE4),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),

            const SizedBox(height: 24),
            ElevatedButton(
              onPressed: _saveMenu,
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFFFFA726),
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 15),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
              ),
              child: const Text(
                'Upload Menu',
                style: TextStyle(fontWeight: FontWeight.w800),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _sectionTitle(String text) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text(
        text,
        style: const TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.w800,
          color: Color(0xFF7A4300),
        ),
      ),
    );
  }

  Widget _mealChip(String value, String label) {
    final selected = _mealType == value;

    return Expanded(
      child: GestureDetector(
        onTap: () => setState(() => _mealType = value),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 12),
          decoration: BoxDecoration(
            color: selected ? const Color(0xFFFFDDBA) : Colors.white,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: selected
                  ? const Color(0xFFFFA726)
                  : const Color(0xFFEAD9CC),
            ),
          ),
          child: Center(
            child: Text(
              label,
              style: TextStyle(
                fontWeight: FontWeight.w700,
                color: selected
                    ? const Color(0xFF7A4300)
                    : const Color(0xFF2D2420),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _input({
    required TextEditingController controller,
    required String label,
    required String hint,
    String? validator,
    int maxLines = 1,
    TextInputType? keyboardType,
  }) {
    return TextFormField(
      controller: controller,
      maxLines: maxLines,
      keyboardType: keyboardType,
      validator: validator == null
          ? null
          : (value) {
              if (value == null || value.trim().isEmpty) {
                return validator;
              }
              return null;
            },
      decoration: InputDecoration(
        labelText: label,
        hintText: hint,
        filled: true,
        fillColor: Colors.white,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: Color(0xFFEAD9CC)),
        ),
      ),
    );
  }

  Widget _boxRow({
    required IconData icon,
    required String title,
    required IconData trailing,
  }) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFFFFEFE4),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFEAD9CC)),
      ),
      child: Row(
        children: [
          Icon(icon, color: const Color(0xFF9A5A00)),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              title,
              style: const TextStyle(
                fontWeight: FontWeight.w700,
                color: Color(0xFF2D2420),
              ),
            ),
          ),
          Icon(trailing),
        ],
      ),
    );
  }
}
