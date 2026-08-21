// lib/config/api_config.dart
/// Base URL for your Laravel API
/// - Web: http://localhost:8000/api
/// - Android Emulator: http://10.0.2.2:8000/api
/// - Physical device: http://<YOUR_PC_LAN_IP>:8000/api
// const kApiBase = String.fromEnvironment(
//   'API_BASE',
//   // defaultValue: 'http://localhost:8000/api', // for Flutter Web on same PC
//   defaultValue: 'http://192.168.1.14:8000/api', // <-- USE YOUR PC IP HERE
// );
const kApiBase = String.fromEnvironment(
  'API_BASE',
  defaultValue: 'http://localhost:8000/api', // for Flutter Web on same PC
  //defaultValue: 'http://127.0.0.1/dayli', // for Flutter Web on same PC

  // Production
  // defaultValue: 'https://api.dayli.in/api', // for Flutter Web on same PC
  //  defaultValue: 'https://127.0.0.1/api', // for Flutter Web on same PC
);
