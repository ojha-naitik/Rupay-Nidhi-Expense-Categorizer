import 'dart:convert';
import 'package:file_selector/file_selector.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'auth.dart';
import 'results.dart';

const api = String.fromEnvironment('API', defaultValue: 'http://127.0.0.1:8000');
late SharedPreferences prefs;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  prefs = await SharedPreferences.getInstance();
  runApp(const RupaynidhiApp());
}

class RupaynidhiApp extends StatelessWidget {
  const RupaynidhiApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Rupay-Nidhi',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        scaffoldBackgroundColor: const Color(0xFFF6F8F7),
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF146B55),
        ),
        fontFamily: 'Roboto',
      ),
      home: prefs.getString('user') == null
          ? const AuthPage()
          : DashboardPage(user: jsonDecode(prefs.getString('user')!)),
    );
  }
}

class DashboardPage extends StatefulWidget {
  const DashboardPage({super.key, required this.user});
  final Map<String, dynamic> user;
  static const green = Color(0xFF146B55);
  static const dark = Color(0xFF173B32);
  @override
  State<DashboardPage> createState() => _DashboardPageState();
}

class _DashboardPageState extends State<DashboardPage> {
  int tab = 0;
  bool busy = false;
  String get email => widget.user['email'];
  List get history => jsonDecode(prefs.getString('history:$email') ?? '[]');

  Future<void> open(List history, int i) async {
    await Navigator.push(context, MaterialPageRoute(
        builder: (_) => ResultsPage(email: email, record: history[i])));
    if (mounted) setState(() {});
  }

  Future<void> importCsv() async {
    final file = await openFile(acceptedTypeGroups: const [
      XTypeGroup(label: 'CSV', extensions: ['csv'],
          mimeTypes: ['text/csv', 'text/comma-separated-values'],
          uniformTypeIdentifiers: ['public.comma-separated-values-text']),
    ]);
    if (file == null) return;
    setState(() => busy = true);
    String? error;
    try {
      final r = await http.post(Uri.parse('$api/analyze'),
          headers: {'Content-Type': 'text/csv'}, body: await file.readAsBytes());
      if (r.statusCode != 200) {
        error = errorText(r.body);
      } else {
        final list = history
          ..insert(0, {
            'file': file.name,
            'when': DateTime.now().toString().substring(0, 16),
            'transactions': jsonDecode(utf8.decode(r.bodyBytes))['transactions'],
          });
        // Browser storage is small, so keep only the latest 10 imports.
        final kept = list.take(10).toList();
        await prefs.setString('history:$email', jsonEncode(kept));
        if (mounted) await open(kept, 0);
      }
    } catch (e) {
      error = 'Import failed: $e';
    }
    if (!mounted) return;
    setState(() => busy = false);
    if (error != null) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(error)));
  }

  void showProfile() => showDialog(
        context: context,
        builder: (dialog) => AlertDialog(
          icon: CircleAvatar(radius: 32, child: Text(widget.user['name'][0].toUpperCase())),
          title: Text(widget.user['name']),
          content: Text(email, textAlign: TextAlign.center),
          actions: [
            TextButton(
              onPressed: () async {
                await prefs.remove('user');
                if (!mounted) return;
                Navigator.pushAndRemoveUntil(context,
                    MaterialPageRoute(builder: (_) => const AuthPage()), (_) => false);
              },
              child: const Text('Log out'),
            ),
          ],
        ),
      );

  @override
  Widget build(BuildContext context) {
    final past = history;
    final wide = MediaQuery.of(context).size.width >= 850;
    void select(int i) => setState(() => tab = i);
    return Scaffold(
      appBar: AppBar(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.white,
        title: Row(children: [
          Image.asset('assets/logo.png', height: 32),
          const SizedBox(width: 10),
          const Text('Rupay-Nidhi', style: TextStyle(fontWeight: FontWeight.bold, color: DashboardPage.dark)),
        ]),
        actions: [
          IconButton(
            tooltip: 'Profile',
            onPressed: showProfile,
            icon: const CircleAvatar(
              backgroundColor: Color(0xFFE0EEE8),
              child: Icon(Icons.person, color: DashboardPage.green),
            ),
          ),
          const SizedBox(width: 12),
        ],
      ),
      body: Row(children: [
        if (wide) Sidebar(selected: tab, onSelect: select),
        Expanded(
          child: SingleChildScrollView(
            padding: EdgeInsets.all(wide ? 28 : 16),
            child: switch (tab) {
              0 => DashboardContent(
                  name: widget.user['name'],
                  latest: past.isEmpty ? null : past.first,
                  busy: busy,
                  onImport: importCsv,
                  onOpen: () => open(past, 0),
                ),
              1 => Column(children: [
                  for (final c in categories)
                    ListTile(leading: Icon(c.$2, color: c.$3), title: Text(c.$1)),
                ]),
              _ => Column(children: [
                  if (past.isEmpty) const Text('No imports yet. Import a CSV from the Dashboard.'),
                  for (var i = 0; i < past.length; i++)
                    ListTile(
                      title: Text(past[i]['file']),
                      subtitle: Text('${past[i]['when']}, ${past[i]['transactions'].length} transactions'),
                      onTap: () => open(past, i),
                    ),
                ]),
            },
          ),
        ),
      ]),
      bottomNavigationBar: wide
          ? null
          : NavigationBar(
              selectedIndex: tab,
              onDestinationSelected: select,
              destinations: const [
                NavigationDestination(icon: Icon(Icons.dashboard_outlined), label: 'Dashboard'),
                NavigationDestination(icon: Icon(Icons.category_outlined), label: 'Categories'),
                NavigationDestination(icon: Icon(Icons.history), label: 'Recent history'),
              ],
            ),
    );
  }
}

class Sidebar extends StatelessWidget {
  const Sidebar({super.key, required this.selected, required this.onSelect});
  final int selected;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 230,
      color: Colors.white,
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'MENU',
            style: TextStyle(
              color: Colors.grey,
              fontSize: 11,
              fontWeight: FontWeight.bold,
              letterSpacing: 1.5,
            ),
          ),
          const SizedBox(height: 18),
          for (final (i, item) in const [
            (Icons.dashboard_outlined, 'Dashboard'),
            (Icons.category_outlined, 'Categories'),
            (Icons.history, 'Recent history'),
          ].indexed)
            SidebarItem(icon: item.$1, label: item.$2, selected: selected == i, onTap: () => onSelect(i)),
          const Spacer(),
          const Divider(),
          
          const SizedBox(height: 12),
          const Text(
            'PRIVATE BY DESIGN',
            style: TextStyle(
              color: DashboardPage.green,
              fontSize: 10,
              fontWeight: FontWeight.bold,
              letterSpacing: 1,
            ),
          ),
        ],
      ),
    );
  }
}

class SidebarItem extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback? onTap;

  const SidebarItem({
    super.key,
    required this.icon,
    required this.label,
    this.selected = false,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: selected ? const Color(0xFFE8F3EE) : Colors.transparent,
        borderRadius: BorderRadius.circular(10),
        child: ListTile(
          dense: true,
          onTap: onTap,
          leading: Icon(icon, color: selected ? DashboardPage.green : Colors.blueGrey),
          title: Text(
            label,
            style: TextStyle(
              fontSize: 14,
              fontWeight: selected ? FontWeight.bold : FontWeight.normal,
              color: selected ? DashboardPage.green : Colors.black87,
            ),
          ),
        ),
      ),
    );
  }
}

class DashboardContent extends StatelessWidget {
  const DashboardContent({super.key, required this.name, required this.latest,
      required this.busy, required this.onImport, required this.onOpen});
  final String name;
  final Map<String, dynamic>? latest;
  final bool busy;
  final VoidCallback onImport, onOpen;

  @override
  Widget build(BuildContext context) {
    final rows = (latest?['transactions'] as List?) ?? [];
    double sum(String k) => rows.fold(0.0, (s, t) => s + t[k]);
    String money(double v) => '₹ ${v.toStringAsFixed(2)}';
    final hour = DateTime.now().hour;
    final greet = hour < 12 ? 'Good morning' : hour < 17 ? 'Good afternoon' : 'Good evening';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '$greet, $name!',
          style: const TextStyle(
            fontSize: 27,
            fontWeight: FontWeight.bold,
            color: DashboardPage.dark,
          ),
        ),
        const SizedBox(height: 6),
        const Text(
          'Here is your financial overview.',
          style: TextStyle(color: Colors.blueGrey),
        ),
        const SizedBox(height: 10),
        const Text(
          'Rupay-Nidhi sorts your bank transactions into categories. '
          'Import a CSV file to see your income, expenses and spending by category.',
          style: TextStyle(fontSize: 17, color: Colors.blueGrey, height: 1.5),
        ),
        const SizedBox(height: 26),

        busy
            ? const CircularProgressIndicator()
            : FilledButton.icon(onPressed: onImport,
                icon: const Icon(Icons.upload_file), label: const Text('Import CSV')),
        const SizedBox(height: 20),
        LayoutBuilder(
          builder: (context, constraints) {
            final columns = constraints.maxWidth > 900
                ? 3
                : constraints.maxWidth > 550
                    ? 2
                    : 1;

            final cards = [
              SummaryCard(
                title: 'Net flow',
                amount: money(sum('credit') - sum('debit')),
                subtitle: 'Latest import',
                icon: Icons.account_balance_wallet_outlined,
                color: DashboardPage.green,
              ),
              SummaryCard(
                title: 'Income',
                amount: money(sum('credit')),
                subtitle: 'Latest import',
                icon: Icons.trending_up,
                color: Color(0xFF278B72),
              ),
              SummaryCard(
                title: 'Expenses',
                amount: money(sum('debit')),
                subtitle: 'Latest import',
                icon: Icons.trending_down,
                color: Color(0xFFD18A39),
              ),
            ];

            return GridView.count(
              crossAxisCount: columns,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              crossAxisSpacing: 16,
              mainAxisSpacing: 16,
              childAspectRatio: columns == 1 ? 3.1 : 1.8,
              children: cards,
            );
          },
        ),

        const SizedBox(height: 28),

        const Text(
          'Recent Transactions',
          style: TextStyle(
            fontSize: 19,
            fontWeight: FontWeight.bold,
            color: DashboardPage.dark,
          ),
        ),
        const SizedBox(height: 14),

        Material(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          child: Column(
            children: [
              if (rows.isEmpty)
                const Padding(padding: EdgeInsets.all(18), child: Text('Import a CSV to see transactions.')),
              for (final t in rows.take(4))
                TransactionTile(
                  title: t['description'],
                  category: t['category'],
                  amount: t['debit'] > 0 ? '- ${money(t['debit'] * 1.0)}' : '+ ${money(t['credit'] * 1.0)}',
                  icon: Icons.receipt_long_outlined,
                  color: DashboardPage.green,
                  isIncome: t['debit'] == 0,
                ),
              if (rows.isNotEmpty)
                TextButton(onPressed: onOpen, child: const Text('See chart and all transactions')),
            ],
          ),
        ),
        const SizedBox(height: 28),

        const Text(
          'Privacy First',
          style: TextStyle(
            fontSize: 19,
            fontWeight: FontWeight.bold,
            color: DashboardPage.dark,
          ),
        ),
        const SizedBox(height: 12),

        Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: const Color(0xFFE8F3EE),
            borderRadius: BorderRadius.circular(16),
          ),
          child: const Row(
            children: [
              Icon(
                Icons.shield_outlined,
                size: 35,
                color: DashboardPage.green,
              ),
              SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Your financial data stays private.',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        color: DashboardPage.dark,
                      ),
                    ),
                    SizedBox(height: 5),
                    Text(
                      'Transaction processing and categorization '
                      'run on your own computer.',
                      style: TextStyle(
                        fontSize: 12,
                        color: Colors.blueGrey,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 25),
      ],
    );
  }
}

class SummaryCard extends StatelessWidget {
  final String title;
  final String amount;
  final String subtitle;
  final IconData icon;
  final Color color;

  const SummaryCard({
    super.key,
    required this.title,
    required this.amount,
    required this.subtitle,
    required this.icon,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Row(
            children: [
              Icon(icon, color: color),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                    color: Colors.blueGrey,
                    fontSize: 13,
                  ),
                ),
              ),
            ],
          ),
          Text(
            amount,
            style: const TextStyle(
              fontSize: 23,
              fontWeight: FontWeight.bold,
              color: DashboardPage.dark,
            ),
          ),
          Text(
            subtitle,
            style: const TextStyle(
              fontSize: 11,
              color: Colors.blueGrey,
            ),
          ),
        ],
      ),
    );
  }
}

class TransactionTile extends StatelessWidget {
  final String title;
  final String category;
  final String amount;
  final IconData icon;
  final Color color;
  final bool isIncome;

  const TransactionTile({
    super.key,
    required this.title,
    required this.category,
    required this.amount,
    required this.icon,
    required this.color,
    this.isIncome = false,
  });

  @override
  Widget build(BuildContext context) {
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(
        horizontal: 16,
        vertical: 5,
      ),
      leading: CircleAvatar(
        backgroundColor: color.withValues(alpha: 0.12),
        child: Icon(icon, color: color),
      ),
      title: Text(
        title,
        style: const TextStyle(
          fontWeight: FontWeight.w600,
          fontSize: 14,
        ),
      ),
      subtitle: Text(category),
      trailing: Text(
        amount,
        style: TextStyle(
          fontWeight: FontWeight.bold,
          color: isIncome ? DashboardPage.green : Colors.black87,
        ),
      ),
    );
  }
}