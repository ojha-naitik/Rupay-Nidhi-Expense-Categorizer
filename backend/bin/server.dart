import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:bcrypt/bcrypt.dart';
import 'package:crypto/crypto.dart';
import 'package:postgres/postgres.dart';
import 'package:shelf/shelf.dart';
import 'package:shelf/shelf_io.dart' as io;

final env = Platform.environment;
late Connection db;

Future<Connection> connect(String name) => Connection.open(
      Endpoint(
        host: env['PGHOST'] ?? 'localhost',
        port: int.parse(env['PGPORT'] ?? '5432'),
        database: name,
        username: env['PGUSER'] ?? 'postgres',
        password: env['PGPASSWORD'] ?? 'postgres',
      ),
      settings: const ConnectionSettings(sslMode: SslMode.disable),
    );

Response reply(Object body, [int status = 200]) => Response(status,
    body: jsonEncode(body),
    headers: {'content-type': 'application/json; charset=utf-8'});

Future<void> main() async {
  final admin = await connect('postgres');
  final found = await admin
      .execute("SELECT 1 FROM pg_database WHERE datname='rupaynidhi'");
  if (found.isEmpty) await admin.execute('CREATE DATABASE rupaynidhi');
  await admin.close();

  db = await connect('rupaynidhi');
  await db.execute('CREATE TABLE IF NOT EXISTS users('
      'email TEXT PRIMARY KEY, name TEXT NOT NULL, password_hash TEXT NOT NULL)');
  await db.execute('CREATE TABLE IF NOT EXISTS sessions('
      'token_hash TEXT PRIMARY KEY, '
      'email TEXT NOT NULL REFERENCES users(email) ON DELETE CASCADE, '
      'expires_at TIMESTAMPTZ NOT NULL)');

  await io.serve(handle, InternetAddress.loopbackIPv4, 8000);
  print('Backend ready on http://127.0.0.1:8000');
}

Future<Response> handle(Request req) async {
  final origin = req.headers['origin'] ?? '';
  final local =
      RegExp(r'^http://(localhost|127\.0\.0\.1)(:\d+)?$').hasMatch(origin);
  if (origin.isNotEmpty && !local) {
    return reply({'detail': 'Origin not allowed.'}, 403);
  }
  final cors = {
    'access-control-allow-origin': origin,
    'access-control-allow-headers': 'content-type, authorization',
    'access-control-allow-methods': 'GET, POST, OPTIONS',
  };
  if (req.method == 'OPTIONS') return Response.ok('', headers: cors);

  Response res;
  try {
    res = switch ((req.method, req.url.path)) {
      ('POST', 'signup') => await signup(req),
      ('POST', 'login') => await login(req),
      ('GET', 'me') => await me(req),
      ('POST', 'logout') => await logout(req),
      ('POST', 'categorize') => await categorize(req),
      _ => reply({'detail': 'Not found.'}, 404),
    };
  } on FormatException {
    res = reply({'detail': 'Invalid request.'}, 400);
  } catch (e, stack) {
    stderr.writeln('$e\n$stack');
    res = reply({'detail': 'Server error. Check the backend window.'}, 500);
  }
  return res.change(headers: cors);
}

Future<Map<String, dynamic>> readJson(Request req) async {
  final bytes = <int>[];
  await for (final chunk in req.read()) {
    bytes.addAll(chunk);
    if (bytes.length > 2000000) throw const FormatException('Too large');
  }
  final body = jsonDecode(utf8.decode(bytes));
  if (body is! Map<String, dynamic>) throw const FormatException('Not an object');
  return body;
}

String text(Map<String, dynamic> body, String key) {
  final value = body[key];
  return value is String ? value : '';
}

String hashToken(String token) => sha256.convert(utf8.encode(token)).toString();

String? tokenOf(Request req) {
  final header = req.headers['authorization'] ?? '';
  return header.startsWith('Bearer ') ? header.substring(7) : null;
}

/// Creates a 7-day session. Only the token's hash is stored.
Future<Response> startSession(String name, String email) async {
  final random = Random.secure();
  final token = base64Url.encode(List.generate(32, (_) => random.nextInt(256)));
  await db.execute('DELETE FROM sessions WHERE expires_at < now()');
  await db.execute(
      Sql.named("INSERT INTO sessions VALUES (@t, @e, now() + interval '7 days')"),
      parameters: {'t': hashToken(token), 'e': email});
  return reply({'name': name, 'email': email, 'token': token});
}

Future<({String name, String email})?> currentUser(Request req) async {
  final token = tokenOf(req);
  if (token == null) return null;
  final rows = await db.execute(
      Sql.named('SELECT u.name, u.email FROM sessions s '
          'JOIN users u ON u.email = s.email '
          'WHERE s.token_hash = @t AND s.expires_at > now()'),
      parameters: {'t': hashToken(token)});
  if (rows.isEmpty) return null;
  return (name: rows.first[0] as String, email: rows.first[1] as String);
}

Response get expired => reply({'detail': 'Please log in again.'}, 401);

Future<Response> signup(Request req) async {
  final body = await readJson(req);
  final email = text(body, 'email').trim().toLowerCase();
  final name = text(body, 'name').trim();
  final password = text(body, 'password');
  final size = utf8.encode(password).length;
  if (name.isEmpty ||
      !RegExp(r'^[a-z0-9._+-]+@gmail\.com$').hasMatch(email) ||
      size < 8 ||
      size > 72) {
    return reply({
      'detail': 'Enter a name, a Gmail address and a password of 8 to 72 characters.'
    }, 400);
  }
  final added = await db.execute(
      Sql.named('INSERT INTO users VALUES (@e, @n, @h) '
          'ON CONFLICT DO NOTHING RETURNING email'),
      parameters: {
        'e': email,
        'n': name,
        'h': BCrypt.hashpw(password, BCrypt.gensalt()),
      });
  if (added.isEmpty) {
    return reply({'detail': 'This Gmail is already registered. Log in instead.'}, 409);
  }
  return startSession(name, email);
}

Future<Response> login(Request req) async {
  final body = await readJson(req);
  final email = text(body, 'email').trim().toLowerCase();
  final password = text(body, 'password');
  final rows = await db.execute(
      Sql.named('SELECT name, password_hash FROM users WHERE email = @e'),
      parameters: {'e': email});
  if (rows.isEmpty ||
      utf8.encode(password).length > 72 ||
      !BCrypt.checkpw(password, rows.first[1] as String)) {
    return reply({'detail': 'Wrong Gmail or password.'}, 401);
  }
  return startSession(rows.first[0] as String, email);
}

Future<Response> me(Request req) async {
  final user = await currentUser(req);
  return user == null ? expired : reply({'name': user.name, 'email': user.email});
}

Future<Response> logout(Request req) async {
  final token = tokenOf(req);
  if (token != null) {
    await db.execute(Sql.named('DELETE FROM sessions WHERE token_hash = @t'),
        parameters: {'t': hashToken(token)});
  }
  return reply({'ok': true});
}

Future<Response> categorize(Request req) async {
  if (await currentUser(req) == null) return expired;
  final list = (await readJson(req))['descriptions'];
  if (list is! List || list.length > 5000 || list.any((d) => d is! String)) {
    return reply({'detail': 'Send 1 to 5000 transaction descriptions.'}, 400);
  }

  final process = await Process.start(
      env['PYTHON'] ?? 'python', ['../ml-engine/predict.py']);
  final out = process.stdout.transform(utf8.decoder).join();
  final err = process.stderr.transform(utf8.decoder).join();
  process.stdin.add(utf8.encode(jsonEncode(list)));
  await process.stdin.close();
  if (await process.exitCode != 0) {
    stderr.writeln(await err);
    return reply({'detail': 'The ML model failed. Check the backend window.'}, 500);
  }
  return reply({'categories': jsonDecode(await out)});
}
