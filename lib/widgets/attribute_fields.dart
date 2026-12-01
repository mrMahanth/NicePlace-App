import 'package:flutter/material.dart';
import '../services/api_service.dart';

/// Attributes ke saare input boxes ki values yahan rehti hain.
class AttributeFormController {
  final List<Map<String, dynamic>> defs;
  final VoidCallback onChanged;
  final Map<int, TextEditingController> texts = {};
  final Map<int, String> choice = {};
  final Map<int, Set<String>> multi = {};
  final Map<int, String> unit = {};

  AttributeFormController({required this.defs, required this.onChanged}) {
    for (final d in defs) {
      final type = (d['attribute_type'] ?? 'textbox').toString();
      if (type == 'textbox' || type == 'textarea' || type == 'number') {
        final c = TextEditingController();
        c.addListener(onChanged);
        texts[d['id'] as int] = c;
      }
    }
  }

  static List<String> optionsOf(Map<String, dynamic> d) => (d['options'] ?? '')
      .toString()
      .split(',')
      .map((o) => o.trim())
      .where((o) => o.isNotEmpty)
      .toList();

  /// server ki attribute_values list se bharo
  void load(List<dynamic> saved) {
    final byId = {for (final d in defs) d['id'] as int: d};
    for (final av in saved) {
      if (av is! Map) continue;
      final id = av['attribute_definition'];
      final d = byId[id];
      if (d == null) continue;
      final raw = (av['value'] ?? '').toString();
      switch ((d['attribute_type'] ?? 'textbox').toString()) {
        case 'dropdown':
        case 'radio':
          if (raw.isNotEmpty) choice[id] = raw;
          break;
        case 'checkbox':
          multi[id] = raw.split(',').map((e) => e.trim()).where((e) => e.isNotEmpty).toSet();
          break;
        default:
          texts[id]?.text = raw;
          final u = (av['unit_value'] ?? '').toString();
          if (u.isNotEmpty) unit[id] = u;
      }
    }
  }

  /// server ko bhejne wala {id: value ya {value, unit}}
  Map<String, dynamic> values() {
    final out = <String, dynamic>{};
    for (final d in defs) {
      final id = d['id'] as int;
      switch ((d['attribute_type'] ?? 'textbox').toString()) {
        case 'dropdown':
        case 'radio':
          final v = choice[id] ?? '';
          if (v.isNotEmpty) out['$id'] = v;
          break;
        case 'checkbox':
          final s = multi[id] ?? <String>{};
          if (s.isNotEmpty) out['$id'] = s.join(',');
          break;
        case 'number':
          final text = texts[id]?.text.trim() ?? '';
          if (text.isEmpty) break;
          final opts = optionsOf(d);
          out['$id'] = opts.isNotEmpty ? {'value': text, 'unit': unit[id] ?? opts.first} : text;
          break;
        default:
          final text = texts[id]?.text.trim() ?? '';
          if (text.isNotEmpty) out['$id'] = text;
      }
    }
    return out;
  }

  void dispose() {
    for (final c in texts.values) {
      c.dispose();
    }
  }
}

class AttributeFields extends StatefulWidget {
  final AttributeFormController form;
  final Map<int, Set<String>> disabledOptions; // jo options pehle se common hain
  final String disabledNote;

  const AttributeFields({
    super.key,
    required this.form,
    this.disabledOptions = const {},
    this.disabledNote = 'already in common facilities',
  });

  @override
  State<AttributeFields> createState() => _AttributeFieldsState();
}

class _AttributeFieldsState extends State<AttributeFields> {
  AttributeFormController get f => widget.form;

  void _changed(VoidCallback fn) {
    setState(fn);
    f.onChanged();
  }

  String _abs(String url) {
    if (url.startsWith('http')) return url;
    return '${ApiService.baseUrl.replaceFirst(RegExp(r'/api/?$'), '')}$url';
  }

  Widget _header(Map<String, dynamic> d) {
    final icon = (d['icon'] ?? '').toString();
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        children: [
          if (icon.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: Image.network(_abs(icon), width: 18, height: 18, fit: BoxFit.cover,
                  errorBuilder: (c, e, s) => const SizedBox.shrink()),
            ),
          Expanded(
            child: Text(
              '${d['attribute_name'] ?? ''}${d['is_required'] == true ? ' *' : ''}',
              style: const TextStyle(fontWeight: FontWeight.w500),
            ),
          ),
        ],
      ),
    );
  }

  Widget _input(Map<String, dynamic> d) {
    final id = d['id'] as int;
    final type = (d['attribute_type'] ?? 'textbox').toString();
    final opts = AttributeFormController.optionsOf(d);
    final hint = (d['attribute_name'] ?? '').toString();
    final off = widget.disabledOptions[id] ?? <String>{};
    String label(String o) => off.contains(o) ? '$o (${widget.disabledNote})' : o;

    switch (type) {
      case 'textarea':
        return TextField(
          controller: f.texts[id],
          maxLines: 3,
          decoration: InputDecoration(hintText: hint, border: const OutlineInputBorder()),
        );
      case 'number':
        if (opts.isNotEmpty) {
          final u = opts.contains(f.unit[id]) ? f.unit[id]! : opts.first;
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                flex: 3,
                child: TextField(
                  controller: f.texts[id],
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: InputDecoration(hintText: hint, border: const OutlineInputBorder()),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                flex: 2,
                child: SizedBox(
                  height: 56,
                  child: DropdownButtonFormField<String>(
                    key: ValueKey('u$id$u'),
                    initialValue: u,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      border: OutlineInputBorder(),
                      contentPadding: EdgeInsets.symmetric(horizontal: 12),
                    ),
                    items: opts.map((o) => DropdownMenuItem(value: o, child: Text(o, maxLines: 1))).toList(),
                    onChanged: (v) => _changed(() {
                      if (v != null) f.unit[id] = v;
                    }),
                  ),
                ),
              ),
            ],
          );
        }
        final ul = (d['unit_label'] ?? '').toString();
        return TextField(
          controller: f.texts[id],
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(
            hintText: hint,
            suffixText: ul.isEmpty ? null : ul,
            border: const OutlineInputBorder(),
          ),
        );
      case 'dropdown':
        final cur = f.choice[id];
        return DropdownButtonFormField<String>(
          key: ValueKey('dd$id${cur ?? ''}'),
          initialValue: opts.contains(cur) ? cur : null,
          isExpanded: true,
          hint: const Text('Select'),
          decoration: const InputDecoration(border: OutlineInputBorder()),
          items: opts
              .map((o) => DropdownMenuItem(value: o, enabled: !off.contains(o), child: Text(label(o))))
              .toList(),
          onChanged: (v) => _changed(() {
            if (v != null) f.choice[id] = v;
          }),
        );
      case 'radio':
        return Wrap(
          spacing: 8,
          runSpacing: 4,
          children: opts
              .map((o) => ChoiceChip(
                    label: Text(label(o)),
                    selected: !off.contains(o) && f.choice[id] == o,
                    onSelected: off.contains(o) ? null : (_) => _changed(() => f.choice[id] = o),
                  ))
              .toList(),
        );
      case 'checkbox':
        final sel = f.multi.putIfAbsent(id, () => <String>{});
        return Wrap(
          spacing: 8,
          runSpacing: 4,
          children: opts
              .map((o) => FilterChip(
                    label: Text(label(o)),
                    selected: !off.contains(o) && sel.contains(o),
                    onSelected: off.contains(o)
                        ? null
                        : (on) => _changed(() {
                              if (on) {
                                sel.add(o);
                              } else {
                                sel.remove(o);
                              }
                            }),
                  ))
              .toList(),
        );
      default:
        return TextField(
          controller: f.texts[id],
          decoration: InputDecoration(hintText: hint, border: const OutlineInputBorder()),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final d in f.defs)
          Padding(
            key: ValueKey(d['id']),
            padding: const EdgeInsets.only(bottom: 18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [_header(d), _input(d)],
            ),
          ),
      ],
    );
  }
}