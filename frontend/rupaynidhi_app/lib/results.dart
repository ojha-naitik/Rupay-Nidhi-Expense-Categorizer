import 'dart:convert';
import 'package:material_ui/material_ui.dart';
import 'main.dart';

const review = 'Needs Review';
const categories = [
  ('Charity & Donations', Icons.volunteer_activism, Colors.pink),
  ('Entertainment & Recreation', Icons.movie, Colors.purple),
  ('Financial Services', Icons.account_balance, Colors.indigo),
  ('Food & Dining', Icons.restaurant, Colors.deepOrange),
  ('Government & Legal', Icons.gavel, Colors.brown),
  ('Healthcare & Medical', Icons.local_hospital, Colors.red),
  ('Income', Icons.savings, Colors.green),
  ('Shopping & Retail', Icons.shopping_bag, Colors.amber),
  ('Transportation', Icons.directions_bus, Colors.blue),
  ('Utilities & Services', Icons.bolt, Colors.teal),
];

class ResultsPage extends StatefulWidget {
  const ResultsPage({super.key, required this.email, required this.record});
  final String email;
  final Map<String, dynamic> record;
  @override
  State<ResultsPage> createState() => _ResultsPageState();
}

class _ResultsPageState extends State<ResultsPage> {
  // The user's own choices: description -> category, saved on this device.
  late final Map<String, dynamic> mine =
      jsonDecode(prefs.getString('overrides:${widget.email}') ?? '{}');

  String key(Map t) => t['description'].toString().trim().toUpperCase();
  String categoryOf(Map t) => mine[key(t)] ?? t['category'];
  String money(num v) => '₹${v.toStringAsFixed(2)}';

  Future<void> change(Map t, String c) async {
    setState(() => mine[key(t)] = c);
    await prefs.setString('overrides:${widget.email}', jsonEncode(mine));
  }

  @override
  Widget build(BuildContext context) {
    final all = (widget.record['transactions'] as List).cast<Map<String, dynamic>>();
    double sum(Iterable<Map> list, String k) => list.fold(0.0, (s, t) => s + t[k]);
    final groups = <String, List<Map<String, dynamic>>>{};
    for (final t in all) {
      groups.putIfAbsent(categoryOf(t), () => []).add(t);
    }
    final spent = sum(all, 'debit');
    final bars = groups.entries.where((e) => sum(e.value, 'debit') > 0).toList()
      ..sort((a, b) => sum(b.value, 'debit').compareTo(sum(a.value, 'debit')));
    final pending = groups[review]?.length ?? 0;
    Color colorOf(String n) => categories.where((c) => c.$1 == n).firstOrNull?.$3 ?? Colors.grey;
    final names = groups.keys.toList()
      ..sort((a, b) => a == review ? -1 : b == review ? 1 : a.compareTo(b));

    return Scaffold(
      appBar: AppBar(title: Text(widget.record['file'])),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        Text('Spent ${money(spent)}, received ${money(sum(all, 'credit'))}',
            style: Theme.of(context).textTheme.titleLarge),
        if (pending > 0)
          Text('$pending transactions need review', style: const TextStyle(color: Colors.red)),
        const SizedBox(height: 16),
        for (final e in bars) ...[
          Text('${e.key}: ${money(sum(e.value, 'debit'))} '
              '(${(sum(e.value, 'debit') / spent * 100).toStringAsFixed(1)}%)'),
          const SizedBox(height: 4),
          LinearProgressIndicator(
              value: sum(e.value, 'debit') / spent, minHeight: 16, color: colorOf(e.key)),
          const SizedBox(height: 12),
        ],
        const Divider(),
        for (final n in names)
          ExpansionTile(
            key: PageStorageKey(n),
            initiallyExpanded: n == review,
            title: Text(n),
            subtitle: Text('Debit ${money(sum(groups[n]!, 'debit'))}, '
                'credit ${money(sum(groups[n]!, 'credit'))}'),
            children: [
              for (final t in groups[n]!)
                ListTile(
                  title: Text(t['description']),
                  subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('${t['date']}  ${t['debit'] > 0 ? 'Debit ${money(t['debit'])}' : 'Credit ${money(t['credit'])}'}'),
                    if (n == review)
                      const Text('Needs review', style: TextStyle(color: Colors.red)),
                    DropdownButton<String>(
                      isExpanded: true,
                      hint: const Text('Choose a category'),
                      value: n == review ? null : n,
                      items: [for (final c in categories) DropdownMenuItem(value: c.$1, child: Text(c.$1))],
                      onChanged: (c) => change(t, c!),
                    ),
                  ]),
                ),
            ],
          ),
      ]),
    );
  }
}
