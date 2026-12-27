import 'dart:convert';

import 'package:file_selector/file_selector.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'auth.dart';
import 'results.dart';
import 'services/api_service.dart';
import 'services/csv_import_service.dart';
import 'theme.dart';
import 'screens/csv_preview_page.dart';
import 'services/sample_download.dart';

late SharedPreferences prefs;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  prefs = await SharedPreferences.getInstance();
  runApp(const RupaynidhiApp());
}

/// The logged-in user, or null. Logins saved without a token are ignored.
Map<String, dynamic>? savedUser() {
  final raw = prefs.getString('user');
  if (raw == null) return null;
  final user = jsonDecode(raw) as Map<String, dynamic>;
  return user['token'] == null ? null : user;
}

class RupaynidhiApp extends StatelessWidget {
  const RupaynidhiApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Rupay-Nidhi',
      debugShowCheckedModeBanner: false,
      theme: appTheme(),
      home: savedUser() == null
          ? const AuthPage()
          : DashboardPage(user: savedUser()!),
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
  final CsvImportService _csvService = CsvImportService();

  String get token => widget.user['token'];

  @override
  void initState() {
    super.initState();
    sessionIsValid(token).then((valid) {
      if (!valid && mounted) logout();
    });
  }

  Future<void> logout() async {
    await endSession(token);
    await prefs.remove('user');
    if (!mounted) return;
    Navigator.pushAndRemoveUntil(
      context,
      MaterialPageRoute(builder: (_) => const AuthPage()),
      (_) => false,
    );
  }

  int tab = 0;
  bool busy = false;
  String get email => widget.user['email'];
  List get history => jsonDecode(prefs.getString('history:$email') ?? '[]');

  Future<void> open(List history, int i) async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ResultsPage(email: email, record: history[i]),
      ),
    );
    if (mounted) setState(() {});
  }

  Future<void> importCsv() async {
    if (busy) return;

    setState(() => busy = true);

    try {
      // 1. Select CSV file.
      final file = await openFile(
        acceptedTypeGroups: [
          const XTypeGroup(label: 'CSV files', extensions: ['csv']),
        ],
      );

      if (file == null) return;

      // 2. Read and inspect locally.
      final bytes = await file.readAsBytes();
      final inspection = _csvService.inspect(bytes);

      if (!mounted) return;

      // 3. Ask user to confirm detected columns.
      final mapping = await Navigator.push<Map<String, int?>>(
        context,
        MaterialPageRoute(
          builder: (_) => CsvPreviewPage(
            headers: inspection.headers,
            rows: inspection.previewRows,
            initialMapping: inspection.detectedMapping,
          ),
        ),
      );

      if (!mounted || mapping == null) return;

      // 4. Parse transactions using confirmed mapping.
      final transactions = _csvService.parseWithMapping(inspection, mapping);

      // 5. Categorize on the local backend (merchant list, rules, then model).
      // If this fails, nothing is saved and the error is shown.
      final categories = await categorize(token, [
        for (final t in transactions) t['description'] as String,
      ]);
      for (var i = 0; i < transactions.length; i++) {
        transactions[i]['category'] = categories[i];
      }

      // 6. Save import history locally.
      final record = {
        'file': file.name,
        'when': DateTime.now().toIso8601String(),
        'transactions': transactions,
      };

      final previousHistory = List<Map<String, dynamic>>.from(
        (jsonDecode(prefs.getString('history:$email') ?? '[]') as List).map(
          (item) => Map<String, dynamic>.from(item),
        ),
      );

      previousHistory.insert(0, record);

      await prefs.setString(
        'history:$email',
        jsonEncode(previousHistory.take(10).toList()),
      );

      if (!mounted) return;

      // 7. Open imported results.
      await Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => ResultsPage(email: email, record: record),
        ),
      );
    } on SessionExpired {
      if (mounted) await logout();
    } catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('CSV import failed: $e'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    } finally {
      if (mounted) {
        setState(() => busy = false);
      }
    }
  }

  void showProfile() => showDialog(
    context: context,
    builder: (dialog) => AlertDialog(
      icon: CircleAvatar(
        radius: 32,
        child: Text(widget.user['name'][0].toUpperCase()),
      ),
      title: Text(widget.user['name']),
      content: Text(email, textAlign: TextAlign.center),
      actions: [TextButton(onPressed: logout, child: const Text('Log out'))],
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
        title: Row(
          children: [
            Image.asset('assets/logo.png', height: 32),
            const SizedBox(width: 10),
            const Text(
              'Rupay-Nidhi',
              style: TextStyle(
                fontWeight: FontWeight.bold,
                color: DashboardPage.dark,
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Profile',
            onPressed: showProfile,
            icon: const Icon(
              Icons.account_circle_outlined,
              color: DashboardPage.green,
            ),
          ),
          const SizedBox(width: 12),
        ],
      ),
      body: Row(
        children: [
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
                1 => CategoryGrid(
                  rows: past.isEmpty ? const [] : past.first['transactions'],
                  onOpen: past.isEmpty ? null : () => open(past, 0),
                ),
                _ => Column(
                  children: [
                    if (past.isEmpty)
                      const Text(
                        'No imports yet. Import a CSV from the Dashboard.',
                      ),
                    for (var i = 0; i < past.length; i++)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: HoverCard(
                          onTap: () => open(past, i),
                          child: ListTile(
                            leading: const Icon(
                              Icons.description_outlined,
                              color: primary,
                            ),
                            title: Text(past[i]['file']),
                            subtitle: Text(
                              '${past[i]['when'].toString().split('T').first}, ${past[i]['transactions'].length} transactions',
                            ),
                            trailing: const Icon(Icons.chevron_right),
                          ),
                        ),
                      ),
                  ],
                ),
              },
            ),
          ),
        ],
      ),
      bottomNavigationBar: wide
          ? null
          : NavigationBar(
              selectedIndex: tab,
              onDestinationSelected: select,
              destinations: const [
                NavigationDestination(
                  icon: Icon(Icons.dashboard_outlined),
                  label: 'Dashboard',
                ),
                NavigationDestination(
                  icon: Icon(Icons.category_outlined),
                  label: 'Categories',
                ),
                NavigationDestination(
                  icon: Icon(Icons.history),
                  label: 'Recent history',
                ),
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
            SidebarItem(
              icon: item.$1,
              label: item.$2,
              selected: selected == i,
              onTap: () => onSelect(i),
            ),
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
          leading: Icon(
            icon,
            color: selected ? DashboardPage.green : Colors.blueGrey,
          ),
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
  const DashboardContent({
    super.key,
    required this.name,
    required this.latest,
    required this.busy,
    required this.onImport,
    required this.onOpen,
  });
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
    final greet = hour < 12
        ? 'Good morning'
        : hour < 17
        ? 'Good afternoon'
        : 'Good evening';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(26),
          decoration: BoxDecoration(
            gradient: gradient,
            borderRadius: BorderRadius.circular(22),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '$greet, $name!',
                style: const TextStyle(
                  fontSize: 27,
                  fontWeight: FontWeight.bold,
                  color: Colors.white,
                ),
              ),
              const SizedBox(height: 6),
              const Text(
                'Import a bank statement (CSV) to see where your money goes.',
                style: TextStyle(color: Colors.white, fontSize: 15),
              ),
              
              const SizedBox(height: 18),
              Wrap(
                spacing: 12,
                runSpacing: 12,
                children: [
                    FilledButton.icon(
                    onPressed: busy ? null : onImport,
                    style: FilledButton.styleFrom(
                        backgroundColor: Colors.white,
                        foregroundColor: primary,
                        padding: const EdgeInsets.symmetric(
                        horizontal: 24,
                        vertical: 18,
                        ),
                    ),
                    icon: busy
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                            )
                        : const Icon(Icons.upload_file),
                    label: Text(busy ? 'Importing' : 'Import CSV'),
                    ),
                    OutlinedButton.icon(
                    onPressed: () async {
                        try {
                        await downloadSampleCsv();

                        if (!context.mounted) return;
                        ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                            content: Text('Sample CSV download started.'),
                            ),
                        );
                        } catch (e) {
                        if (!context.mounted) return;
                        ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                            content: Text('Could not download sample CSV: $e'),
                            ),
                        );
                        }
                    },
                    style: OutlinedButton.styleFrom(
                        foregroundColor: Colors.white,
                        side: const BorderSide(color: Colors.white),
                        padding: const EdgeInsets.symmetric(
                        horizontal: 24,
                        vertical: 18,
                        ),
                    ),
                    icon: const Icon(Icons.download),
                    label: const Text('Download Sample CSV'),
                    ),
                ],
                ),
            ],
          ),
        ),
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
                onTap: rows.isEmpty ? null : onOpen,
                value: sum('credit') - sum('debit'),
                subtitle: 'Latest import',
                icon: Icons.account_balance_wallet_outlined,
                color: DashboardPage.green,
              ),
              SummaryCard(
                title: 'Income',
                onTap: rows.isEmpty ? null : onOpen,
                value: sum('credit'),
                subtitle: 'Latest import',
                icon: Icons.trending_up,
                color: Color(0xFF278B72),
              ),
              SummaryCard(
                title: 'Expenses',
                onTap: rows.isEmpty ? null : onOpen,
                value: sum('debit'),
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
              childAspectRatio: columns == 1 ? 2.5 : 1.8,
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
                const Padding(
                  padding: EdgeInsets.all(18),
                  child: Text('Import a CSV to see transactions.'),
                ),
              for (final t in rows.take(4))
                TransactionTile(
                  title: t['description'],
                  category: t['userCategory'] ?? t['category'],
                  amount: t['debit'] > 0
                      ? '- ${money(t['debit'] * 1.0)}'
                      : '+ ${money(t['credit'] * 1.0)}',
                  icon: Icons.receipt_long_outlined,
                  color: DashboardPage.green,
                  isIncome: t['debit'] == 0,
                ),
              if (rows.isNotEmpty)
                TextButton(
                  onPressed: onOpen,
                  child: const Text('See chart and all transactions'),
                ),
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
              Icon(Icons.shield_outlined, size: 35, color: DashboardPage.green),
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
                      style: TextStyle(fontSize: 12, color: Colors.blueGrey),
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
  final double value;
  final String subtitle;
  final IconData icon;
  final Color color;
  final VoidCallback? onTap;

  const SummaryCard({
    super.key,
    required this.title,
    required this.value,
    required this.subtitle,
    required this.icon,
    required this.color,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return HoverCard(
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Row(
            children: [
              CircleAvatar(
                radius: 17,
                backgroundColor: color.withValues(alpha: 0.12),
                child: Icon(icon, color: color, size: 19),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(title, style: const TextStyle(color: muted)),
              ),
            ],
          ),
          // Counts up to the new total after an import.
          TweenAnimationBuilder<double>(
            tween: Tween(begin: 0, end: value),
            duration: const Duration(milliseconds: 700),
            curve: Curves.easeOut,
            builder: (_, v, _) => FittedBox(
              child: Text(
                '₹ ${v.toStringAsFixed(2)}',
                style: const TextStyle(
                  fontSize: 24,
                  fontWeight: FontWeight.bold,
                  color: ink,
                ),
              ),
            ),
          ),
          Text(subtitle, style: const TextStyle(fontSize: 11, color: muted)),
        ],
      ),
    );
  }
}

class CategoryGrid extends StatelessWidget {
  const CategoryGrid({super.key, required this.rows, this.onOpen});
  final List rows;
  final VoidCallback? onOpen;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 14,
      runSpacing: 14,
      children: [
        for (final c in categories)
          SizedBox(
            width: 250,
            child: Builder(
              builder: (_) {
                final mine = rows.where(
                  (t) => (t['userCategory'] ?? t['category']) == c.$1,
                );
                final spent = mine.fold(0.0, (s, t) => s + t['debit']);
                return HoverCard(
                  onTap: mine.isEmpty ? null : onOpen,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      CircleAvatar(
                        backgroundColor: c.$3.withValues(alpha: 0.12),
                        child: Icon(c.$2, color: c.$3),
                      ),
                      const SizedBox(height: 10),
                      Text(
                        c.$1,
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                      Text(
                        '${mine.length} transactions, ₹${spent.toStringAsFixed(2)} spent',
                        style: const TextStyle(fontSize: 12, color: muted),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
      ],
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
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 5),
      leading: CircleAvatar(
        backgroundColor: color.withValues(alpha: 0.12),
        child: Icon(icon, color: color),
      ),
      title: Text(
        title,
        style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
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
