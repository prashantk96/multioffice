import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../../core/utils/formatters.dart';

/// Offline Calculator Toolbox: GST, EMI, SIP, Compound Interest, Age, and
/// Unit Converter — each displaying the formula used.
class CalculatorsView extends StatefulWidget {
  const CalculatorsView({super.key});

  @override
  State<CalculatorsView> createState() => _CalculatorsViewState();
}

class _CalculatorsViewState extends State<CalculatorsView>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;

  // GST
  final _gstAmount = TextEditingController(text: '1000');
  double _gstRate = 18;
  bool _gstInclusive = false;

  // EMI
  final _emiPrincipal = TextEditingController(text: '500000');
  final _emiRate = TextEditingController(text: '8.5');
  final _emiYears = TextEditingController(text: '5');

  // SIP
  final _sipMonthly = TextEditingController(text: '5000');
  final _sipRate = TextEditingController(text: '12');
  final _sipYears = TextEditingController(text: '10');

  // Age
  DateTime _dob = DateTime(2000, 1, 1);

  // Units
  final _unitValue = TextEditingController(text: '1');
  String _unitCategory = 'Length';

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 5, vsync: this);
  }

  @override
  void dispose() {
    _tabController.dispose();
    _gstAmount.dispose();
    _emiPrincipal.dispose();
    _emiRate.dispose();
    _emiYears.dispose();
    _sipMonthly.dispose();
    _sipRate.dispose();
    _sipYears.dispose();
    _unitValue.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Calculators'),
        bottom: TabBar(
          controller: _tabController,
          isScrollable: true,
          tabs: const [
            Tab(text: 'GST'),
            Tab(text: 'EMI'),
            Tab(text: 'SIP'),
            Tab(text: 'Age'),
            Tab(text: 'Units'),
          ],
        ),
      ),
      body: SafeArea(
        top: false,
        child: TabBarView(
          controller: _tabController,
          children: [
            _buildGstTab(),
            _buildEmiTab(),
            _buildSipTab(),
            _buildAgeTab(),
            _buildUnitsTab(),
          ],
        ),
      ),
    );
  }

  Widget _buildGstTab() {
    final amount = double.tryParse(_gstAmount.text) ?? 0;
    final base = _gstInclusive ? amount / (1 + _gstRate / 100) : amount;
    final gst = _gstInclusive ? amount - base : amount * _gstRate / 100;
    final total = base + gst;

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        TextField(
          controller: _gstAmount,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(labelText: 'Amount (₹)'),
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          children: [5.0, 12.0, 18.0, 28.0].map((r) {
            return ChoiceChip(
              label: Text('${r.toInt()}%'),
              selected: _gstRate == r,
              onSelected: (_) => setState(() => _gstRate = r),
            );
          }).toList(),
        ),
        SwitchListTile(
          title: const Text('GST Inclusive'),
          value: _gstInclusive,
          onChanged: (v) => setState(() => _gstInclusive = v),
        ),
        _resultCard([
          ('Base Amount', Formatters.currency(base)),
          ('CGST (${(_gstRate / 2).toStringAsFixed(1)}%)', Formatters.currency(gst / 2)),
          ('SGST (${(_gstRate / 2).toStringAsFixed(1)}%)', Formatters.currency(gst / 2)),
          ('Total GST', Formatters.currency(gst)),
          ('Net Total', Formatters.currency(total)),
        ], formula: _gstInclusive
            ? 'Base = Gross ÷ (1 + rate/100)'
            : 'GST = Base × rate/100; Total = Base + GST'),
      ],
    );
  }

  Widget _buildEmiTab() {
    final p = double.tryParse(_emiPrincipal.text) ?? 0;
    final annualRate = double.tryParse(_emiRate.text) ?? 0;
    final years = double.tryParse(_emiYears.text) ?? 0;
    final n = (years * 12).round();
    final r = annualRate / 12 / 100;

    final emi = (n > 0 && r > 0)
        ? (p * r * math.pow(1 + r, n)) / (math.pow(1 + r, n) - 1)
        : (n > 0 ? p / n : 0.0);
    final totalPay = emi * n;
    final totalInterest = totalPay - p;

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        TextField(
          controller: _emiPrincipal,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(labelText: 'Loan Principal (₹)'),
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _emiRate,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(labelText: 'Annual Interest Rate (%)'),
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _emiYears,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(labelText: 'Tenure (Years)'),
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: 16),
        _resultCard([
          ('Monthly EMI', Formatters.currency(emi)),
          ('Total Interest', Formatters.currency(totalInterest)),
          ('Total Payable', Formatters.currency(totalPay)),
        ], formula: 'EMI = P × r × (1+r)^n ÷ ((1+r)^n − 1)'),
      ],
    );
  }

  Widget _buildSipTab() {
    final monthly = double.tryParse(_sipMonthly.text) ?? 0;
    final annualRate = double.tryParse(_sipRate.text) ?? 0;
    final years = double.tryParse(_sipYears.text) ?? 0;
    final n = (years * 12).round();
    final i = annualRate / 12 / 100;

    final invested = monthly * n;
    final future = (n > 0 && i > 0)
        ? monthly * (((math.pow(1 + i, n) - 1) / i) * (1 + i))
        : invested;
    final gain = future - invested;

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        TextField(
          controller: _sipMonthly,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(labelText: 'Monthly Investment (₹)'),
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _sipRate,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(labelText: 'Expected Annual Return (%)'),
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _sipYears,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(labelText: 'Duration (Years)'),
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: 16),
        _resultCard([
          ('Invested Amount', Formatters.currency(invested)),
          ('Estimated Returns', Formatters.currency(gain)),
          ('Future Value', Formatters.currency(future)),
        ], formula: 'FV = P × [((1+i)^n − 1) ÷ i] × (1+i)'),
      ],
    );
  }

  Widget _buildAgeTab() {
    final now = DateTime.now();
    var years = now.year - _dob.year;
    var months = now.month - _dob.month;
    var days = now.day - _dob.day;
    if (days < 0) {
      months -= 1;
      days += DateTime(now.year, now.month, 0).day;
    }
    if (months < 0) {
      years -= 1;
      months += 12;
    }
    final totalDays = now.difference(_dob).inDays;

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Card(
          child: ListTile(
            leading: const Icon(Icons.cake_rounded),
            title: const Text('Date of Birth'),
            subtitle: Text('${_dob.day}/${_dob.month}/${_dob.year}'),
            trailing: FilledButton.tonal(
              onPressed: () async {
                final picked = await showDatePicker(
                  context: context,
                  initialDate: _dob,
                  firstDate: DateTime(1900),
                  lastDate: DateTime.now(),
                );
                if (picked != null) setState(() => _dob = picked);
              },
              child: const Text('Change'),
            ),
          ),
        ),
        const SizedBox(height: 16),
        _resultCard([
          ('Age', '$years years, $months months, $days days'),
          ('Total Days Lived', '$totalDays days'),
        ], formula: 'Calculated against local device date'),
      ],
    );
  }

  Widget _buildUnitsTab() {
    final v = double.tryParse(_unitValue.text) ?? 0;
    final rows = switch (_unitCategory) {
      'Weight' => [
          ('Kilograms → Pounds', '${(v * 2.20462).toStringAsFixed(3)} lb'),
          ('Kilograms → Grams', '${(v * 1000).toStringAsFixed(1)} g'),
          ('Grams → Ounces', '${(v * 0.035274).toStringAsFixed(3)} oz'),
        ],
      'Data' => [
          ('MB → KB', '${(v * 1024).toStringAsFixed(1)} KB'),
          ('MB → GB', '${(v / 1024).toStringAsFixed(4)} GB'),
          ('MB → Bytes', '${(v * 1024 * 1024).round()} B'),
        ],
      _ => [
          ('Meters → Feet', '${(v * 3.28084).toStringAsFixed(3)} ft'),
          ('Centimeters → Inches', '${(v / 2.54).toStringAsFixed(3)} in'),
          ('Kilometers → Miles', '${(v * 0.621371).toStringAsFixed(4)} mi'),
        ],
    };

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        SegmentedButton<String>(
          segments: const [
            ButtonSegment(value: 'Length', label: Text('Length')),
            ButtonSegment(value: 'Weight', label: Text('Weight')),
            ButtonSegment(value: 'Data', label: Text('Data')),
          ],
          selected: {_unitCategory},
          onSelectionChanged: (s) => setState(() => _unitCategory = s.first),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _unitValue,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(labelText: 'Input Value'),
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: 16),
        _resultCard(rows),
      ],
    );
  }

  Widget _resultCard(List<(String, String)> rows, {String? formula}) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            ...rows.map(
              (r) => Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(child: Text(r.$1)),
                    const SizedBox(width: 8),
                    Text(
                      r.$2,
                      style: const TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 15,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            if (formula != null) ...[
              const Divider(),
              Text(
                'Formula: $formula',
                style: TextStyle(
                  fontSize: 11.5,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
