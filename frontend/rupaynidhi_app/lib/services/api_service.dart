import 'dart:convert';

import 'package:http/http.dart' as http;

const api = String.fromEnvironment(
  'API',
  defaultValue: 'http://127.0.0.1:8000',
);

class SessionExpired implements Exception {}

Map<String, String> _headers(String? token) => {
  'Content-Type': 'application/json',
  if (token != null) 'Authorization': 'Bearer $token',
};

/// Returns false only when the server says the session is no longer valid.
/// An unreachable server does not log the person out.
Future<bool> sessionIsValid(String token) async {
  try {
    final r = await http.get(Uri.parse('$api/me'), headers: _headers(token));
    return r.statusCode != 401;
  } catch (_) {
    return true;
  }
}

Future<void> endSession(String token) async {
  try {
    await http.post(Uri.parse('$api/logout'), headers: _headers(token));
  } catch (_) {
    // Logging out on this device still works if the server is down.
  }
}

Future<List<String>> categorize(String token, List<String> descriptions) async {
  final r = await http.post(
    Uri.parse('$api/categorize'),
    headers: _headers(token),
    body: jsonEncode({'descriptions': descriptions}),
  );
  if (r.statusCode == 401) throw SessionExpired();
  final body = jsonDecode(r.body);
  if (r.statusCode != 200) throw Exception(body['detail']);
  return List<String>.from(body['categories']);
}
