import 'package:flutter/material.dart';

/// Website ke OptionGroup jaisa: ek ya kai options chips mein.
/// multi=false: ek chuno. multi=true: ek ya zyada.
class OptionGroup extends StatelessWidget {
  final String title;
  final String? hint;
  final List<Map<String, dynamic>> options; // har row mein 'code' aur 'label'
  final List<String> selected;
  final bool multi;
  final ValueChanged<String> onPick;

  const OptionGroup({
    super.key,
    required this.title,
    this.hint,
    required this.options,
    required this.selected,
    this.multi = false,
    required this.onPick,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(title,
                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
              ),
              Text(
                multi ? 'Choose one or more' : 'Choose one',
                style: const TextStyle(fontSize: 11, color: Colors.black54),
              ),
            ],
          ),
          if (hint != null && hint!.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(hint!, style: const TextStyle(fontSize: 12, color: Colors.black54)),
            ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: options.map((o) {
              final code = (o['code'] ?? '').toString();
              final label = (o['label'] ?? code).toString();
              final isOn = selected.contains(code);
              return multi
                  ? FilterChip(
                      label: Text(label),
                      selected: isOn,
                      onSelected: (_) => onPick(code),
                    )
                  : ChoiceChip(
                      label: Text(label),
                      selected: isOn,
                      onSelected: (_) => onPick(code),
                    );
            }).toList(),
          ),
        ],
      ),
    );
  }
}