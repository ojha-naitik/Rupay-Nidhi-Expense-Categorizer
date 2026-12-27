import 'dart:convert';

import 'package:material_ui/material_ui.dart';

import 'main.dart';
import 'theme.dart';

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
  String query = '';
  int show = 0; // 0 all, 1 money out, 2 money in

  // A correction is stored on that one row as 'userCategory'.
  // The predicted 'category' and the other transactions are never changed.
  String categoryOf(Map t) => t['userCategory'] ?? t['category'];
  String money(num v) => '₹${v.toStringAsFixed(2)}';

  Future<void> change(Map<String, dynamic> t, String? c) async {
    setState(() {
      if (c == null || c == t['category']) {
        t.remove('userCategory');
      } else {
        t['userCategory'] = c;
      }
    });
    final key = 'history:${widget.email}';
    final history = jsonDecode(prefs.getString(key) ?? '[]') as List;
    final i = history.indexWhere((r) => r['when'] == widget.record['when']);
    if (i < 0) return;
    history[i] = widget.record;
    await prefs.setString(key, jsonEncode(history));
  }

  @override
  Widget build(BuildContext context) {
    final all = (widget.record['transactions'] as List)
        .cast<Map<String, dynamic>>();
    double sum(Iterable<Map> list, String k) =>
        list.fold(0.0, (s, t) => s + t[k]);
    final groups = <String, List<Map<String, dynamic>>>{};
    final visible = all.where(
      (t) =>
          t['description'].toString().toLowerCase().contains(query) &&
          (show == 0 || t[show == 1 ? 'debit' : 'credit'] > 0),
    );
    // The totals and bars always cover everything; search only filters the list.
    final everything = <String, List<Map<String, dynamic>>>{};
    for (final t in all) {
      everything.putIfAbsent(categoryOf(t), () => []).add(t);
    }
    for (final t in visible) {
      groups.putIfAbsent(categoryOf(t), () => []).add(t);
    }
    final spent = sum(all, 'debit');
    final bars =
        everything.entries.where((e) => sum(e.value, 'debit') > 0).toList()
          ..sort(
            (a, b) => sum(b.value, 'debit').compareTo(sum(a.value, 'debit')),
          );
    final pending = everything[review]?.length ?? 0;
    Color colorOf(String n) =>
        categories.where((c) => c.$1 == n).firstOrNull?.$3 ?? Colors.grey;
    final names = groups.keys.toList()
      ..sort(
        (a, b) => a == review
            ? -1
            : b == review
            ? 1
            : a.compareTo(b),
      );

    return Scaffold(
      appBar: AppBar(title: Text(widget.record['file'])),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Container(
            padding: const EdgeInsets.all(22),
            decoration: BoxDecoration(
              gradient: gradient,
              borderRadius: BorderRadius.circular(20),
            ),
            child: DefaultTextStyle.merge(
              style: const TextStyle(color: Colors.white, fontSize: 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Spent ${money(spent)}',
                    style: const TextStyle(
                      fontSize: 28,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  Text('Received ${money(sum(all, 'credit'))}'),
                  if (pending > 0) Text('$pending transactions need review'),
                ],
              ),
            ),
          ),
          const SizedBox(height: 20),
          for (final e in bars) ...[
            Text(
              '${e.key}: ${money(sum(e.value, 'debit'))} '
              '(${(sum(e.value, 'debit') / spent * 100).toStringAsFixed(1)}%)',
            ),
            const SizedBox(height: 4),
            TweenAnimationBuilder<double>(
              tween: Tween(begin: 0, end: sum(e.value, 'debit') / spent),
              duration: const Duration(milliseconds: 600),
              builder: (_, v, _) => LinearProgressIndicator(
                value: v,
                minHeight: 14,
                borderRadius: BorderRadius.circular(10),
                backgroundColor: border,
                color: colorOf(e.key),
              ),
            ),
            const SizedBox(height: 12),
          ],
          const SizedBox(height: 8),
          TextField(
            onChanged: (v) => setState(() => query = v.trim().toLowerCase()),
            decoration: const InputDecoration(
              hintText: 'Search transactions',
              prefixIcon: Icon(Icons.search),
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            children: [
              for (final (i, label) in const [
                'All',
                'Money out',
                'Money in',
              ].indexed)
                ChoiceChip(
                  label: Text(label),
                  selected: show == i,
                  onSelected: (_) => setState(() => show = i),
                ),
            ],
          ),
          const SizedBox(height: 12),
          if (names.isEmpty)
            const Text(
              'No transactions match. Clear the search or choose All.',
            ),
          for (final n in names)
            Container(
              margin: const EdgeInsets.only(bottom: 12),
              decoration: panel(),
              child: Material(
                color: Colors.transparent,
                child: ExpansionTile(
                  shape: const Border(),
                  collapsedShape: const Border(),
                  leading: Icon(
                    categories.where((c) => c.$1 == n).firstOrNull?.$2 ??
                        Icons.help_outline,
                    color: colorOf(n),
                  ),
                  key: PageStorageKey(n),
                  initiallyExpanded: n == review,
                  title: Text(n),
                  subtitle: Text(
                    'Debit ${money(sum(groups[n]!, 'debit'))}, '
                    'credit ${money(sum(groups[n]!, 'credit'))}',
                  ),
                  children: [
                    for (final t in groups[n]!)
                      ListTile(
                        title: Text(t['description']),
                        subtitle: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${t['date']}  ${t['debit'] > 0 ? 'Debit ${money(t['debit'])}' : 'Credit ${money(t['credit'])}'}',
                            ),
                            if (n == review)
                              const Text(
                                'Needs review',
                                style: TextStyle(color: Colors.red),
                              ),
                            DropdownButton<String>(
                              isExpanded: true,
                              hint: const Text('Choose a category'),
                              value: n == review ? null : n,
                              items: [
                                for (final c in categories)
                                  DropdownMenuItem(
                                    value: c.$1,
                                    child: Text(c.$1),
                                  ),
                              ],
                              onChanged: (c) => change(t, c),
                            ),
                            if (t['userCategory'] != null)
                              TextButton(
                                onPressed: () => change(t, null),
                                child: Text('Undo (was ${t['category']})'),
                              ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}
