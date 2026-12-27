
import 'dart:convert';

import 'package:http/http.dart' as http;

// Leave API empty for Flutter Web production.
// It will automatically use the website's own domain.
// For a separately hosted API, supply --dart-define=API=https://...
const api = String.fromEnvironment('API', defaultValue: '');

Uri apiUri(String path) {
  if (api.isNotEmpty) {
    return Uri.parse(api).resolve('/$path');
  }

  final origin = Uri.base;
  if (origin.host == 'localhost' || origin.host == '127.0.0.1') {
    return Uri(
      scheme: 'http',
      host: '127.0.0.1',
      port: 8000,
      path: '/$path',
    );
  }

  return origin.resolve('/$path');
}

class SessionExpired implements Exception {}

Map<String, String> _headers(String? token) => {
  'Content-Type': 'application/json',
  if (token != null) 'Authorization': 'Bearer $token',
};

Future<bool> sessionIsValid(String token) async {
  try {
    final r = await http.get(
      apiUri('me'),
      headers: _headers(token),
    );
    return r.statusCode != 401;
  } catch (_) {
    return true;
  }
}

Future<void> endSession(String token) async {
  try {
    await http.post(
      apiUri('logout'),
      headers: _headers(token),
    );
  } catch (_) {}
}

Future<List<String>> categorize(
  String token,
  List<String> descriptions,
) async {
  final r = await http.post(
    apiUri('categorize'),
    headers: _headers(token),
    body: jsonEncode({'descriptions': descriptions}),
  );

  if (r.statusCode == 401) {
    throw SessionExpired();
  }

  if (r.statusCode != 200) {
    throw Exception(
      'Categorization failed (${r.statusCode}): ${r.body}',
    );
  }

  final body = jsonDecode(r.body);

  return List<String>.from(body['categories']);
}
