import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:bcrypt/bcrypt.dart';
import 'package:crypto/crypto.dart';
import 'package:postgres/postgres.dart';
import 'package:shelf/shelf.dart';
import 'package:shelf/shelf_io.dart' as io;

final env = _loadEnvironment();

Map<String, String> _loadEnvironment() {
  final values = Map<String, String>.from(Platform.environment);
  final candidates = <File>[
    File('${Directory.current.path}${Platform.pathSeparator}.env'),
    File(
      '${Platform.script.resolve('../.env').toFilePath()}',
    ),
  ];

  for (final file in candidates) {
    if (!file.existsSync()) continue;
    for (final line in file.readAsLinesSync()) {
      final trimmed = line.trim();
      if (trimmed.isEmpty || trimmed.startsWith('#')) continue;
      final separator = trimmed.indexOf('=');
      if (separator < 1) continue;
      final key = trimmed.substring(0, separator).trim();
      var value = trimmed.substring(separator + 1).trim();
      if ((value.startsWith('"') && value.endsWith('"')) ||
          (value.startsWith("'") && value.endsWith("'"))) {
        value = value.substring(1, value.length - 1);
      }
      values.putIfAbsent(key, () => value);
    }
  }
  return values;
}

late Connection db;

Future<Connection> connect(String name) => Connection.open(
      Endpoint(
        host: env['PGHOST'] ?? 'localhost',
        port: int.parse(env['PGPORT'] ?? '5432'),
        database: name,
        username: env['PGUSER'] ?? 'postgres',
        password: env['PGPASSWORD'] ?? '',
      ),
      settings: ConnectionSettings(
        sslMode: (env['PGSSL'] ?? 'disable') == 'require'
            ? SslMode.require
            : SslMode.disable,
      ),
    );

Response reply(Object body, [int status = 200]) => Response(status,
    body: jsonEncode(body),
    headers: {'content-type': 'application/json; charset=utf-8'});

Future<void> main() async {
  if ((env['PGPASSWORD'] ?? '').isEmpty) {
    stderr.writeln(
      'PostgreSQL configuration missing: set PGPASSWORD in the backend environment or backend/.env.',
    );
    exitCode = 2;
    return;
  }

  try {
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
  } on PgException catch (e) {
    stderr.writeln(
      'PostgreSQL connection failed: '
      'check PGHOST, PGPORT, PGUSER, PGPASSWORD, and PGSSL. ${e.message}',
    );
    exitCode = 2;
    return;
  }

  final host = env['HOST'] ?? '0.0.0.0';
  final port = int.parse(env['PORT'] ?? '8000');
  final address = host == '0.0.0.0'
      ? InternetAddress.anyIPv4
      : await InternetAddress.lookup(host).then((addresses) => addresses.first);

  await io.serve(handle, address, port);
  print('Backend ready on http://$host:$port');
}

Future<Response> handle(Request req) async {
  final origin = req.headers['origin'] ?? '';
  final allowedOrigins = (env['ALLOWED_ORIGINS'] ?? '')
      .split(',')
      .map((value) => value.trim())
      .where((value) => value.isNotEmpty)
      .toSet();
  final local =
      RegExp(r'^https?://(localhost|127\.0\.0\.1)(:\d+)?$').hasMatch(origin);
  if (origin.isNotEmpty &&
      !local &&
      !allowedOrigins.contains(origin) &&
      !allowedOrigins.contains('*')) {
    return reply({'detail': 'Origin not allowed.'}, 403);
  }
  final corsOrigin =
      origin.isEmpty ? '' : (allowedOrigins.contains('*') ? '*' : origin);
  final cors = {
    'access-control-allow-origin': corsOrigin,
    'access-control-allow-headers': 'content-type, authorization',
    'access-control-allow-methods': 'GET, POST, OPTIONS',
  };
  if (req.method == 'OPTIONS') return Response.ok('', headers: cors);

  Response res;
  try {
    res = switch ((req.method, req.url.path)) {
      ('GET', 'health') => reply({'ok': true}),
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
  if (body is! Map<String, dynamic>)
    throw const FormatException('Not an object');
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
      Sql.named(
          "INSERT INTO sessions VALUES (@t, @e, now() + interval '7 days')"),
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
      'detail':
          'Enter a name, a Gmail address and a password of 8 to 72 characters.'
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
    return reply(
        {'detail': 'This Gmail is already registered. Log in instead.'}, 409);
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
  return user == null
      ? expired
      : reply({'name': user.name, 'email': user.email});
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
  if (list is! List ||
      list.isEmpty ||
      list.length > 5000 ||
      list.any((d) => d is! String)) {
    return reply({'detail': 'Send 1 to 5000 transaction descriptions.'}, 400);
  }

  final mlEngine = env['ML_ENGINE'] != null
      ? Directory(env['ML_ENGINE']!)
      : Directory(Platform.script.resolve('../../ml-engine').toFilePath());
  final script = File('${mlEngine.path}${Platform.pathSeparator}predict.py');

  if (!await script.exists()) {
    stderr.writeln('Prediction script missing: ${script.path}');
    return reply(
        {'detail': 'The ML prediction service is not installed.'}, 500);
  }

  final python = env['PYTHON'];
  final executables = python == null
      ? (Platform.isWindows ? ['python', 'python3'] : ['python3', 'python'])
      : [python];

  for (final executable in executables) {
    try {
      final process = await Process.start(
        executable,
        [script.path],
        workingDirectory: mlEngine.path,
      );
      final out = process.stdout.transform(utf8.decoder).join();
      final err = process.stderr.transform(utf8.decoder).join();
      process.stdin.add(utf8.encode(jsonEncode(list)));
      await process.stdin.close();

      final exitCode = await process.exitCode;
      final stdout = await out;
      final stderrText = await err;

      if (exitCode != 0) {
        stderr.writeln('ML prediction failed:\n$stderrText');
        return reply(
          {'detail': 'The ML model failed. Check the backend window.'},
          500,
        );
      }

      final decoded = jsonDecode(stdout);
      if (decoded is! List ||
          decoded.length != list.length ||
          decoded.any((category) => category is! String)) {
        stderr.writeln('Invalid ML prediction output: $stdout');
        return reply(
          {'detail': 'The ML model returned an invalid response.'},
          500,
        );
      }
      return reply({'categories': decoded});
    } on ProcessException catch (e) {
      if (executable == executables.last) {
        stderr.writeln('Could not start Python: ${e.message}');
        return reply(
          {'detail': 'The ML Python runtime is unavailable.'},
          503,
        );
      }
    }
  }

  return reply({'detail': 'The ML Python runtime is unavailable.'}, 503);
}
