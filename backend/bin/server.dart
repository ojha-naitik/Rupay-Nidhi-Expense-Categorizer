import 'dart:convert';
import 'dart:io';
import 'package:bcrypt/bcrypt.dart';
import 'package:postgres/postgres.dart';
import 'package:shelf/shelf.dart';
import 'package:shelf/shelf_io.dart' as io;

final env = Platform.environment;
late Connection db;

Future<Connection> connect(String name) => Connection.open(
    Endpoint(host: 'localhost', database: name, username: env['PGUSER'] ?? 'postgres',
        password: env['PGPASSWORD'] ?? 'postgres'),
    settings: const ConnectionSettings(sslMode: SslMode.disable));

Response reply(Object body, [int status = 200]) =>
    Response(status, body: jsonEncode(body), headers: {'content-type': 'application/json; charset=utf-8'});

Future<void> main() async {
  final admin = await connect('postgres');
  final found = await admin.execute("SELECT 1 FROM pg_database WHERE datname='rupaynidhi'");
  if (found.isEmpty) await admin.execute('CREATE DATABASE rupaynidhi');
  await admin.close();
  db = await connect('rupaynidhi');
  await db.execute('CREATE TABLE IF NOT EXISTS users(email TEXT PRIMARY KEY, name TEXT NOT NULL, password_hash TEXT NOT NULL)');
  await io.serve(handle, InternetAddress.loopbackIPv4, 8000);
  print('Backend ready on http://127.0.0.1:8000');
}

Future<Response> handle(Request req) async {
  final origin = req.headers['origin'] ?? '';
  final local = RegExp(r'^http://(localhost|127\.0\.0\.1)(:\d+)?$').hasMatch(origin);
  if (origin.isNotEmpty && !local) return reply({'detail': 'Origin not allowed.'}, 403);
  final cors = {'access-control-allow-origin': origin, 'access-control-allow-headers': 'content-type'};
  if (req.method == 'OPTIONS') return Response.ok('', headers: cors);
  Response res;
  try {
    res = switch (req.url.path) {
      'signup' => await auth(req, true),
      'login' => await auth(req, false),
      'analyze' => await analyze(req),
      _ => reply({'detail': 'Not found.'}, 404),
    };
  } catch (e) {
    stderr.writeln(e);
    res = reply({'detail': 'Server error. Check the backend window.'}, 500);
  }
  return res.change(headers: cors);
}

Future<Response> auth(Request req, bool signup) async {
  final body = jsonDecode(await req.readAsString());
  final email = (body['email'] as String).trim().toLowerCase();
  final name = (body['name'] as String? ?? '').trim();
  final password = body['password'] as String;
  final size = utf8.encode(password).length;
  if (signup) {
    if (name.isEmpty || !RegExp(r'^[a-z0-9._+-]+@gmail\.com$').hasMatch(email) || size < 8 || size > 72) {
      return reply({'detail': 'Enter a name, a Gmail address and a password of 8 to 72 characters.'}, 400);
    }
    final added = await db.execute(
        Sql.named('INSERT INTO users VALUES (@e,@n,@h) ON CONFLICT DO NOTHING RETURNING email'),
        parameters: {'e': email, 'n': name, 'h': BCrypt.hashpw(password, BCrypt.gensalt())});
    if (added.isEmpty) return reply({'detail': 'This Gmail is already registered. Log in instead.'}, 409);
    return reply({'name': name, 'email': email});
  }
  final rows = await db.execute(Sql.named('SELECT name, password_hash FROM users WHERE email=@e'),
      parameters: {'e': email});
  if (rows.isEmpty || size > 72 || !BCrypt.checkpw(password, rows.first[1] as String)) {
    return reply({'detail': 'Wrong Gmail or password.'}, 401);
  }
  return reply({'name': rows.first[0], 'email': email});
}

List<List<String>> parseCsv(String text) {
  final rows = <List<String>>[];
  var row = <String>[];
  final cell = StringBuffer();
  var quoted = false;
  void endCell() {
    row.add(cell.toString().trim());
    cell.clear();
  }
  for (var i = 0; i < text.length; i++) {
    final c = text[i];
    if (c == '"') {
      if (quoted && i + 1 < text.length && text[i + 1] == '"') {
        cell.write('"');
        i++;
      } else {
        quoted = !quoted;
      }
    } else if (c == ',' && !quoted) {
      endCell();
    } else if (c == '\n' && !quoted) {
      endCell();
      rows.add(row);
      row = [];
    } else {
      cell.write(c);
    }
  }
  endCell();
  rows.add(row);
  return rows;
}

double number(String s) =>
    double.tryParse(RegExp(r'-?\d+(\.\d+)?').firstMatch(s.replaceAll(',', ''))?[0] ?? '') ?? 0;

Future<List<dynamic>> predict(List<String> descriptions) async {
  final process = await Process.start(env['PYTHON'] ?? 'python', ['../ml-engine/predict.py']);
  final out = process.stdout.transform(utf8.decoder).join();
  final err = process.stderr.transform(utf8.decoder).join();
  process.stdin.add(utf8.encode(jsonEncode(descriptions)));
  await process.stdin.close();
  if (await process.exitCode != 0) throw Exception(await err);
  return jsonDecode(await out);
}

Future<Response> analyze(Request req) async {
  final bytes = <int>[];
  await for (final chunk in req.read()) {
    bytes.addAll(chunk);
    if (bytes.length > 5000000) return reply({'detail': 'CSV must be under 5 MB.'}, 413);
  }
  final rows = parseCsv(utf8.decode(bytes, allowMalformed: true).replaceFirst('\uFEFF', ''));
  const desc = ['transaction description', 'description', 'narration', 'particulars', 'transaction details', 'details', 'remarks'];
  List<String> clean(List<String> r) => [
        for (final h in r)
          h.toLowerCase().replaceAll(RegExp(r'\(.*?\)|[._]'), ' ').trim().replaceAll(RegExp(r'\s+'), ' ')
      ];
  final start = rows.indexWhere((r) => clean(r).any(desc.contains));
  if (start < 0) return reply({'detail': 'No Description or Narration column found.'}, 400);
  final head = clean(rows[start]);
  int col(List<String> names) => head.indexWhere(names.contains);
  final d = col(desc);
  final dr = col(['debit', 'withdrawal', 'withdrawal amt', 'withdrawal amount', 'debit amount']);
  final cr = col(['credit', 'deposit', 'deposit amt', 'deposit amount', 'credit amount']);
  final am = col(['amount', 'transaction amount', 'amt']);
  final ty = col(['type', 'dr/cr', 'cr/dr', 'transaction type']);
  final dt = col(['date', 'transaction date', 'txn date', 'value date']);
  String at(List<String> r, int i) => i >= 0 && i < r.length ? r[i] : '';
  final body = rows.skip(start + 1).where((r) => at(r, d).isNotEmpty).toList();
  if (body.isEmpty) return reply({'detail': 'The CSV has no transactions.'}, 400);
  final signed = body.any((r) => number(at(r, am)) < 0);
  final found = await predict([for (final r in body) at(r, d)]);
  return reply({
    'transactions': [
      for (var i = 0; i < body.length; i++) () {
        final r = body[i];
        var debit = number(at(r, dr)).abs(), credit = number(at(r, cr)).abs();
        if (dr < 0 && cr < 0) {
          final value = number(at(r, am));
          final mark = (ty >= 0 ? at(r, ty) : at(r, am)).toLowerCase();
          final isCredit = RegExp(r'cr$|credit').hasMatch(mark)
              ? true
              : RegExp(r'dr$|debit').hasMatch(mark)
                  ? false
                  : signed ? value > 0 : found[i] == 'Income';
          debit = isCredit ? 0 : value.abs();
          credit = isCredit ? value.abs() : 0;
        }
        return {'date': at(r, dt), 'description': at(r, d), 'debit': debit, 'credit': credit, 'category': found[i]};
      }()
    ]
  });
}
