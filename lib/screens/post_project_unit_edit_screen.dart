import 'dart:convert';
import 'package:flutter/material.dart';
import '../models/unit_row.dart';
import '../utils/api_error.dart';
import '../widgets/attribute_fields.dart';
import '../widgets/option_group.dart';

const _rentUnits = [
  ['per_day', 'Per Day'],
  ['per_month', 'Per Month'],
  ['per_year', 'Per Year'],
];
const _saleUnits = [
  ['per_sqft', 'Per Sq.Ft.'],
  ['per_katha', 'Per Katha'],
];

class PostProjectUnitEditScreen extends StatefulWidget {
  final UnitRow row; // copy: isi mein badlav hote hain
  final String projectName;
  final List<Map<String, dynamic>> defs;
  final Map<int, Set<String>> disabled;
  final List<Map<String, dynamic>> subTypes;
  final String subLabel;
  final bool subMulti;
  final List<Map<String, dynamic>> suitable;
  final bool suitMulti;

  const PostProjectUnitEditScreen({
    super.key,
    required this.row,
    required this.projectName,
    required this.defs,
    required this.disabled,
    required this.subTypes,
    required this.subLabel,
    required this.subMulti,
    required this.suitable,
    required this.suitMulti,
  });

  @override
  State<PostProjectUnitEditScreen> createState() => _PostProjectUnitEditScreenState();
}

class _PostProjectUnitEditScreenState extends State<PostProjectUnitEditScreen> {
  late final String _before;
  late final AttributeFormController _form;
  final _unitNo = TextEditingController();
  final _title = TextEditingController();
  final _rent = TextEditingController();
  final _security = TextEditingController();
  final _maintenance = TextEditingController();
  final _total = TextEditingController();
  final _rate = TextEditingController();
  final _booking = TextEditingController();
  final _unitNoFocus = FocusNode();
  final _titleFocus = FocusNode();
  final _priceFocus = FocusNode();

  late bool _rentNeg, _securityNeg, _maintenanceNeg, _totalNeg, _rateNeg, _bookingNeg;
  late String _priceUnit;
  late List<String> _sub;
  late List<String> _suit;

  UnitRow get r => widget.row;

  @override
  void initState() {
    super.initState();
    _before = jsonEncode(r.toStore());
    _unitNo.text = r.unitNumber;
    _title.text = r.title;
    _rent.text = r.rent;
    _security.text = r.security;
    _maintenance.text = r.maintenance;
    _total.text = r.total;
    _rate.text = r.rate;
    _booking.text = r.booking;
    _rentNeg = r.rentNeg;
    _securityNeg = r.securityNeg;
    _maintenanceNeg = r.maintenanceNeg;
    _totalNeg = r.totalNeg;
    _rateNeg = r.rateNeg;
    _bookingNeg = r.bookingNeg;
    final validUnits = (r.purpose == 'rent' ? _rentUnits : _saleUnits).map((o) => o[0]).toList();
    _priceUnit = validUnits.contains(r.priceUnit) ? r.priceUnit : validUnits.first;
    _sub = [...r.subTypeCodes];
    _suit = [...r.suitableForCodes];

    _form = AttributeFormController(defs: widget.defs, onChanged: () {});
    _form.load([
      for (final e in r.attributes.entries)
        {
          'attribute_definition': int.tryParse(e.key),
          'value': e.value is Map ? (e.value as Map)['value'] : e.value,
          'unit_value': e.value is Map ? (e.value as Map)['unit'] : '',
        }
    ]);
  }

  @override
  void dispose() {
    _form.dispose();
    for (final c in [_unitNo, _title, _rent, _security, _maintenance, _total, _rate, _booking]) {
      c.dispose();
    }
    _unitNoFocus.dispose();
    _titleFocus.dispose();
    _priceFocus.dispose();
    super.dispose();
  }

  UnitRow _collect() {
    r.unitNumber = _unitNo.text;
    r.title = _title.text;
    r.rent = _rent.text;
    r.security = _security.text;
    r.maintenance = _maintenance.text;
    r.total = _total.text;
    r.rate = _rate.text;
    r.booking = _booking.text;
    r.rentNeg = _rentNeg;
    r.securityNeg = _securityNeg;
    r.maintenanceNeg = _maintenanceNeg;
    r.totalNeg = _totalNeg;
    r.rateNeg = _rateNeg;
    r.bookingNeg = _bookingNeg;
    r.priceUnit = _priceUnit;
    r.subTypeCodes = _sub;
    r.suitableForCodes = _suit;
    r.attributes = _form.values();
    r.dirty = r.dirty || jsonEncode(r.toStore()) != _before;
    return r;
  }

  void _back() {
    final out = _collect();
    final blank = !out.isExisting &&
        out.unitNumber.trim().isEmpty &&
        out.rent.trim().isEmpty &&
        out.total.trim().isEmpty &&
        out.attributes.isEmpty;
    Navigator.pop(context, blank ? null : out);
  }

  Future<void> _save() async {
    FocusScope.of(context).unfocus();
    final out = _collect();
    final problem = out.problem();
    if (problem != null) {
      await ApiError.show(context, problem);
      if (!mounted) return;
      if (problem.startsWith('Unit number')) {
        _unitNoFocus.requestFocus();
      } else if (problem.startsWith('Title')) {
        _titleFocus.requestFocus();
      } else {
        _priceFocus.requestFocus();
      }
      return;
    }
    Navigator.pop(context, out);
  }

  List<String> _next(List<String> cur, String code, bool multi) =>
      multi ? (cur.contains(code) ? cur.where((c) => c != code).toList() : [...cur, code]) : [code];

  Widget _negotiable(bool v, ValueChanged<bool> on) => Align(
        alignment: Alignment.centerLeft,
        child: InkWell(
          onTap: () => setState(() => on(!v)),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Checkbox(value: v, visualDensity: VisualDensity.compact, onChanged: (x) => setState(() => on(x ?? false))),
              const Text('Negotiable', style: TextStyle(fontSize: 12)),
            ],
          ),
        ),
      );

  Widget _money(String label, TextEditingController c, bool neg, ValueChanged<bool> on, {FocusNode? focus}) =>
      Padding(
        padding: const EdgeInsets.only(top: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: c,
              focusNode: focus,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(labelText: label, border: const OutlineInputBorder()),
            ),
            _negotiable(neg, on),
          ],
        ),
      );

  Widget _moneyUnit(String label, TextEditingController c, bool neg, ValueChanged<bool> on, List<List<String>> opts,
          {FocusNode? focus}) =>
      Padding(
        padding: const EdgeInsets.only(top: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  flex: 5,
                  child: TextField(
                    controller: c,
                    focusNode: focus,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: InputDecoration(labelText: label, border: const OutlineInputBorder()),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  flex: 4,
                  child: SizedBox(
                    height: 56,
                    child: DropdownButtonFormField<String>(
                      key: ValueKey('pu$_priceUnit'),
                      initialValue: _priceUnit,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        border: OutlineInputBorder(),
                        contentPadding: EdgeInsets.symmetric(horizontal: 12),
                      ),
                      items: opts.map((o) => DropdownMenuItem(value: o[0], child: Text(o[1], maxLines: 1))).toList(),
                      onChanged: (v) => setState(() {
                        if (v != null) _priceUnit = v;
                      }),
                    ),
                  ),
                ),
              ],
            ),
            _negotiable(neg, on),
          ],
        ),
      );

  @override
  Widget build(BuildContext context) {
    final rent = r.purpose == 'rent';
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop) _back();
      },
      child: Scaffold(
        appBar: AppBar(title: Text(r.isExisting ? 'Edit Unit' : 'New Unit')),
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (r.isExisting && r.status == 'live')
              Container(
                margin: const EdgeInsets.only(bottom: 12),
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(color: const Color(0xFFFFF8E1), borderRadius: BorderRadius.circular(8)),
                child: const Text(
                  'This unit is live. Saving changes sends it back for admin approval.',
                  style: TextStyle(fontSize: 12),
                ),
              ),
            if (r.isExisting)
              TextField(
                controller: _title,
                focusNode: _titleFocus,
                decoration: const InputDecoration(labelText: 'Title *', border: OutlineInputBorder()),
              )
            else
              TextField(
                controller: _unitNo,
                focusNode: _unitNoFocus,
                decoration: const InputDecoration(
                  labelText: 'Unit Number / Name *',
                  hintText: 'e.g. A-101',
                  border: OutlineInputBorder(),
                ),
              ),
            const SizedBox(height: 8),
            Text.rich(TextSpan(text: 'Listing for: ', style: const TextStyle(fontSize: 12, color: Colors.black54), children: [
              TextSpan(text: rent ? 'Rent' : 'Sale', style: const TextStyle(fontWeight: FontWeight.bold)),
              const TextSpan(text: ' (same as the project)'),
            ])),
            if (!r.isExisting && widget.subTypes.isNotEmpty)
              OptionGroup(
                title: widget.subLabel,
                options: widget.subTypes,
                selected: _sub,
                multi: widget.subMulti,
                onPick: (code) => setState(() => _sub = _next(_sub, code, widget.subMulti)),
              ),
            if (!r.isExisting && widget.suitable.isNotEmpty)
              OptionGroup(
                title: 'Suitable for',
                options: widget.suitable,
                selected: _suit,
                multi: widget.suitMulti,
                onPick: (code) => setState(() => _suit = _next(_suit, code, widget.suitMulti)),
              ),
            if (rent) ...[
              _moneyUnit('Rent Amount *', _rent, _rentNeg, (v) => _rentNeg = v, _rentUnits, focus: _priceFocus),
              _money('Security Deposit (optional)', _security, _securityNeg, (v) => _securityNeg = v),
              _money('Maintenance (optional)', _maintenance, _maintenanceNeg, (v) => _maintenanceNeg = v),
            ] else ...[
              _money('Total Price *', _total, _totalNeg, (v) => _totalNeg = v, focus: _priceFocus),
              _moneyUnit('Rate Per Unit (optional)', _rate, _rateNeg, (v) => _rateNeg = v, _saleUnits),
              _money('Booking Amount (optional)', _booking, _bookingNeg, (v) => _bookingNeg = v),
            ],
            if (widget.defs.isNotEmpty) ...[
              const SizedBox(height: 20),
              const Text('Unit amenities / attributes', style: TextStyle(fontWeight: FontWeight.bold)),
              if (widget.disabled.isNotEmpty)
                const Padding(
                  padding: EdgeInsets.only(top: 2, bottom: 8),
                  child: Text(
                    'Options already selected as common amenities of the project are locked here.',
                    style: TextStyle(fontSize: 12, color: Colors.black54),
                  ),
                ),
              const SizedBox(height: 8),
              AttributeFields(form: _form, disabledOptions: widget.disabled),
            ],
            const SizedBox(height: 16),
            ElevatedButton(
              onPressed: _save,
              style: ElevatedButton.styleFrom(padding: const EdgeInsets.all(14)),
              child: const Text('Save Unit'),
            ),
          ],
        ),
      ),
    );
  }
}