class WorkTask {
  final int id;
  final String customerName;
  final String mobile;
  final String nagar;
  final String addressLine;
  final double amount; // COD amount if any
  final String status; // today | pending | completed
  final String? notes;

  const WorkTask({
    required this.id,
    required this.customerName,
    required this.mobile,
    required this.nagar,
    required this.addressLine,
    required this.amount,
    required this.status,
    this.notes,
  });

  factory WorkTask.fromJson(Map<String, dynamic> j) {
    double toDouble(dynamic v) {
      if (v == null) return 0;
      if (v is num) return v.toDouble();
      return double.tryParse(v.toString()) ?? 0;
    }

    return WorkTask(
      id: (j['id'] ?? 0) as int,
      customerName: (j['customer_name'] ?? j['customerName'] ?? '') as String,
      mobile: (j['mobile'] ?? j['phone'] ?? '') as String,
      nagar: (j['nagar'] ?? '') as String,
      addressLine: (j['address_line'] ?? j['address'] ?? '') as String,
      amount: toDouble(j['amount'] ?? j['cod_amount']),
      status: (j['status'] ?? 'today') as String,
      notes: j['notes']?.toString(),
    );
  }
}
