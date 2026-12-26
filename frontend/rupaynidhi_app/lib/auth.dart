import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'main.dart';

String errorText(String body) {
  try {
    final d = jsonDecode(body)['detail'];
    return d is String ? d : 'Request failed.';
  } catch (_) {
    return 'Server error. Check the backend terminal.';
  }
}

class AuthPage extends StatefulWidget {
  const AuthPage({super.key});
  @override
  State<AuthPage> createState() => _AuthPageState();
}

class _AuthPageState extends State<AuthPage> {
  final name = TextEditingController();
  final email = TextEditingController();
  final password = TextEditingController();
  bool signup = false, busy = false;
  String? error;

  Future<void> submit() async {
    setState(() { busy = true; error = null; });
    try {
      final r = await http.post(Uri.parse('$api/${signup ? 'signup' : 'login'}'),
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode({'name': name.text, 'email': email.text, 'password': password.text}));
      if (r.statusCode != 200) {
        error = errorText(r.body);
      } else {
        await prefs.setString('user', r.body);
        if (!mounted) return;
        Navigator.pushReplacement(context,
            MaterialPageRoute(builder: (_) => DashboardPage(user: jsonDecode(r.body))));
        return;
      }
    } catch (_) {
      error = 'Cannot reach the server. Is it running?';
    }
    if (mounted) setState(() => busy = false);
  }

  Widget field(String label, TextEditingController c, {bool hide = false}) => Padding(
        padding: const EdgeInsets.only(top: 12),
        child: TextField(
          controller: c,
          obscureText: hide,
          onSubmitted: (_) => submit(),
          decoration: InputDecoration(labelText: label, border: const OutlineInputBorder()),
        ),
      );

  @override
  Widget build(BuildContext context) => Scaffold(
        body: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 380),
              child: Column(children: [
                Image.asset('assets/logo.png', height: 80),
                Text('Rupay-Nidhi', style: Theme.of(context).textTheme.headlineLarge),
                const SizedBox(height: 16),
                SegmentedButton<bool>(
                  segments: const [
                    ButtonSegment(value: false, label: Text('Log in')),
                    ButtonSegment(value: true, label: Text('Sign up')),
                  ],
                  selected: {signup},
                  onSelectionChanged: (s) => setState(() { signup = s.first; error = null; }),
                ),
                if (signup) field('Name', name),
                field('Gmail', email),
                field('Password', password, hide: true),
                if (error != null)
                  Padding(padding: const EdgeInsets.only(top: 12),
                      child: Text(error!, style: const TextStyle(color: Colors.red))),
                const SizedBox(height: 16),
                FilledButton(onPressed: busy ? null : submit,
                    child: Text(busy ? 'Please wait' : signup ? 'Sign up' : 'Log in')),
              ]),
            ),
          ),
        ),
      );
}

