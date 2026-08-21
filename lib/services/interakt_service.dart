// import 'dart:convert';
// import 'package:http/http.dart' as http;

// class InteraktService {
//   static const String _apiUrl = "https://api.interakt.ai/v1/public/message/";

//   static const String _apiKey = "eXdZU3JDVks3ZmtyZ19tUjUwOVhnODhSWjA0N1F1c3BxZWFpMTJtcWpLZzo=";

//   static Future<bool> sendOtp({
//     required String phoneNumber,
//     required String otp,
//   }) async {
//     final cleaned = phoneNumber.replaceAll(RegExp(r'[^0-9]'), '');
//     final last10 = cleaned.length > 10
//         ? cleaned.substring(cleaned.length - 10)
//         : cleaned;
  
//   final payload = {
//     "countryCode": "+91",
//     "phoneNumber": last10,
//     "callbackData": "some text here",
//     "type": "Template",
//     "template": {
//         "name": "otp_login2",
//         "languageCode": "en",
//         "bodyValues": [otp],
//         "buttonValues": {
//             "0": [otp]
//         }
//     }
// };

//     final response = await http.post(
//       Uri.parse(_apiUrl),
//       headers: {
//         "Content-Type": "application/json",
//         "Authorization": "Basic $_apiKey",
//       },
//       body: jsonEncode(payload),
//     );

//     print("Interakt STATUS: ${response.statusCode}");
//     print("Interakt BODY: ${response.body}");

//     return response.statusCode >= 200 && response.statusCode < 300;
//   }
// }
