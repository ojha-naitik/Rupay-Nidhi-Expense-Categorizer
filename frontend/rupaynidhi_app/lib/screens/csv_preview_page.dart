import 'package:material_ui/material_ui.dart';

import '../theme.dart';

const Map<String, String> fields = {
  'date': 'Date',
  'description': 'Description / Narration',
  'debit': 'Debit / Withdrawal',
  'credit': 'Credit / Deposit',
  'amount': 'Amount',
  'type': 'Transaction Type (DR/CR)',
};

class CsvPreviewPage extends StatefulWidget {
  const CsvPreviewPage({
    super.key,
    required this.headers,
    required this.rows,
    required this.initialMapping,
  });

  final List<String> headers;
  final List<List<String>> rows;
  final Map<String, int?> initialMapping;

  @override
  State<CsvPreviewPage> createState() => _CsvPreviewPageState();
}

class _CsvPreviewPageState extends State<CsvPreviewPage> {
  late Map<String, int?> mapping;

  @override
  void initState() {
    super.initState();

    mapping = {for (final key in fields.keys) key: widget.initialMapping[key]};
  }

  Widget mappingDropdown(String key, String label) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: DropdownButtonFormField<int?>(
        initialValue: mapping[key],
        isExpanded: true,
        decoration: InputDecoration(
          labelText: label,
          border: const OutlineInputBorder(),
        ),
        items: [
          const DropdownMenuItem<int?>(
            value: null,
            child: Text('Not selected'),
          ),
          for (var i = 0; i < widget.headers.length; i++)
            DropdownMenuItem<int?>(
              value: i,
              child: Text(
                widget.headers[i].isEmpty
                    ? 'Column ${i + 1}'
                    : widget.headers[i],
                overflow: TextOverflow.ellipsis,
              ),
            ),
        ],
        onChanged: (value) {
          setState(() => mapping[key] = value);
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final hasAmount =
        mapping['amount'] != null ||
        mapping['debit'] != null ||
        mapping['credit'] != null;

    final valid = mapping['description'] != null && hasAmount;

    return Scaffold(
      appBar: AppBar(title: const Text('Review CSV Import')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            const Text(
              'Confirm your CSV columns',
              style: TextStyle(fontSize: 23, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            const Text(
              'Rupaynidhi detected these columns. '
              'Correct any mistakes before importing. If your file has one money '
              'column, choose it as Amount; debit and credit are worked out for you.',
            ),
            const SizedBox(height: 24),

            for (final entry in fields.entries)
              mappingDropdown(entry.key, entry.value),

            const Divider(height: 32),

            const Text(
              'CSV Preview',
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18),
            ),
            const SizedBox(height: 12),

            if (widget.rows.isEmpty)
              const Text('No transaction rows found.')
            else
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: DataTable(
                  columns: [
                    for (final header in widget.headers)
                      DataColumn(label: Text(header)),
                  ],
                  rows: [
                    for (final row in widget.rows.take(5))
                      DataRow(
                        cells: [
                          for (var i = 0; i < widget.headers.length; i++)
                            DataCell(
                              Text(
                                i < row.length ? row[i] : '',
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                        ],
                      ),
                  ],
                ),
              ),

            const SizedBox(height: 28),

            Center(
              child: GradientButton(
                label: 'Confirm columns',
                icon: Icons.check_circle_outline,
                onPressed: valid ? () => Navigator.pop(context, mapping) : null,
              ),
            ),

            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
          ],
        ),
      ),
    );
  }
}
