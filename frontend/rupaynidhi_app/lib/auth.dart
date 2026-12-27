import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';

import 'main.dart';
import 'services/api_service.dart';
import 'theme.dart';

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
  bool signup = false, busy = false, hidden = true;
  String? error;

  Future<void> submit() async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final r = await http.post(
        Uri.parse('$api/${signup ? 'signup' : 'login'}'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({
          'name': name.text,
          'email': email.text,
          'password': password.text,
        }),
      );
      if (r.statusCode != 200) {
        error = errorText(r.body);
      } else {
        await prefs.setString('user', r.body);
        if (!mounted) return;
        Navigator.pushReplacement(
          context,
          MaterialPageRoute(
            builder: (_) => DashboardPage(user: jsonDecode(r.body)),
          ),
        );
        return;
      }
    } catch (_) {
      error = 'Cannot reach the server. Is it running?';
    }
    if (mounted) setState(() => busy = false);
  }

  void choose(bool value) => setState(() {
    signup = value;
    error = null;
  });

  Widget field(
    String label,
    IconData icon,
    TextEditingController c, {
    bool secret = false,
  }) => Padding(
    padding: const EdgeInsets.only(top: 12),
    child: TextField(
      controller: c,
      obscureText: secret && hidden,
      onSubmitted: (_) => busy ? null : submit(),
      decoration: InputDecoration(
        hintText: label,
        prefixIcon: Icon(icon, color: ink),
        suffixIcon: secret
            ? IconButton(
                tooltip: hidden ? 'Show password' : 'Hide password',
                icon: Icon(
                  hidden
                      ? Icons.visibility_outlined
                      : Icons.visibility_off_outlined,
                ),
                onPressed: () => setState(() => hidden = !hidden),
              )
            : null,
      ),
    ),
  );

  Widget tabButton(String label, bool value) => Expanded(
    child: GestureDetector(
      onTap: () => choose(value),
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          padding: const EdgeInsets.symmetric(vertical: 12),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: signup == value ? primary : Colors.transparent,
            borderRadius: BorderRadius.circular(30),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontWeight: FontWeight.bold,
              fontSize: 15,
              color: signup == value ? Colors.white : primary,
            ),
          ),
        ),
      ),
    ),
  );

  Widget card() => Container(
    constraints: const BoxConstraints(maxWidth: 440),
    padding: const EdgeInsets.fromLTRB(32, 16, 32, 20),
    decoration: panel(24),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Image.asset('assets/logo.png', height: 130),
        Text(
          signup ? 'Create your account' : 'Welcome Back!',
          style: const TextStyle(
            fontSize: 27,
            fontWeight: FontWeight.bold,
            color: ink,
          ),
        ),
        const SizedBox(height: 6),
        const Text(
          'Track • Analyze • Save Better',
          style: TextStyle(color: muted, fontSize: 15),
        ),
        const SizedBox(height: 16),
        Container(
          width: 280,
          decoration: BoxDecoration(
            color: border,
            borderRadius: BorderRadius.circular(30),
          ),
          child: Row(
            children: [tabButton('Log in', false), tabButton('Sign up', true)],
          ),
        ),
        const SizedBox(height: 4),
        if (signup) field('Name', Icons.person_outline, name),
        field('Gmail', Icons.mail_outline, email),
        field('Password', Icons.lock_outline, password, secret: true),
        if (error != null)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text(
              error!,
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.red),
            ),
          ),
        const SizedBox(height: 16),
        SizedBox(
          width: double.infinity,
          child: GradientButton(
            label: signup ? 'Sign Up' : 'Sign In',
            icon: signup ? Icons.person_add_alt : Icons.login,
            busy: busy,
            onPressed: submit,
          ),
        ),
        const SizedBox(height: 12),
        const Row(
          children: [
            Expanded(child: Divider()),
            Padding(
              padding: EdgeInsets.symmetric(horizontal: 12),
              child: Text('or', style: TextStyle(color: muted)),
            ),
            Expanded(child: Divider()),
          ],
        ),
        Wrap(
          alignment: WrapAlignment.center,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              signup ? 'Already have an account?' : "Don't have an account?",
              style: const TextStyle(color: muted),
            ),
            TextButton(
              onPressed: () => choose(!signup),
              child: Text(
                signup ? 'Log In  ›' : 'Sign Up  ›',
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
            ),
          ],
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.of(context).size.width >= 1100;
    return Scaffold(
      body: CustomPaint(
        painter: const Waves(),
        child: SizedBox.expand(
          child: Row(
            children: [
              if (wide)
                Expanded(
                  child: Center(
                    child: Transform.rotate(
                      angle: -0.12,
                      child: const Text(
                        'Your Money,\nYour Control.',
                        style: TextStyle(
                          fontSize: 40,
                          height: 1.2,
                          fontStyle: FontStyle.italic,
                          fontWeight: FontWeight.w500,
                          color: primary,
                        ),
                      ),
                    ),
                  ),
                ),
              Expanded(
                child: Center(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(16),
                    child: card(),
                  ),
                ),
              ),
              if (wide)
                Expanded(
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      Icon(
                        Icons.query_stats,
                        size: 280,
                        color: primary.withValues(alpha: 0.1),
                      ),
                      Positioned(
                        bottom: MediaQuery.of(context).size.height * 0.3,
                        right: 50,
                        child: Icon(
                          Icons.account_balance_wallet,
                          size: 110,
                          color: primary.withValues(alpha: 0.16),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
