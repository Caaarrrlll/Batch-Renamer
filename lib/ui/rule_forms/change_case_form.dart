import 'package:bulk_renamer/models/rule.dart';
import 'package:material_ui/material_ui.dart';

class ChangeCaseRuleWidget extends StatefulWidget {
  final ChangeCaseRule? initial;
  final ValueChanged<ChangeCaseRule> onChanged;

  const ChangeCaseRuleWidget({
    super.key,
    this.initial,
    required this.onChanged,
  });

  @override
  State<ChangeCaseRuleWidget> createState() => _ChangeCaseRuleWidgetState();
}

class _ChangeCaseRuleWidgetState extends State<ChangeCaseRuleWidget> {
  late ChangeCase _changeCase;
  late bool _skipExtension;

  @override
  void initState() {
    super.initState();
    _changeCase = widget.initial?.changeCase ?? ChangeCase.capitalizeWords;
    _skipExtension = widget.initial?.skipExtension ?? true;
  }

  void _update(void Function() modify) {
    setState(modify);
    widget.onChanged(
      ChangeCaseRule(changeCase: _changeCase, skipExtension: _skipExtension),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text("Case", style: Theme.of(context).textTheme.titleMedium),
        RadioGroup<ChangeCase>(
          groupValue: _changeCase,
          onChanged: (v) => _update(() => _changeCase = v!),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: ChangeCase.values
                .map(
                  (c) => RadioListTile<ChangeCase>(
                    value: c,
                    title: Text(_labelForCase(c)),
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    visualDensity: VisualDensity.compact,
                  ),
                )
                .toList(),
          ),
        ),
        Text("Settings", style: Theme.of(context).textTheme.titleMedium),
        CheckboxListTile(
          value: _skipExtension,
          onChanged: (v) => _update(() => _skipExtension = v!),
          title: const Text("Skip file extension"),
          contentPadding: EdgeInsets.zero,
          controlAffinity: ListTileControlAffinity.leading,
          dense: true,
          visualDensity: VisualDensity.compact,
        ),
      ],
    );
  }

  String _labelForCase(ChangeCase c) => switch (c) {
    ChangeCase.capitalizeWords => "Capitalize Every Word",
    ChangeCase.lowerCase => "All Lower Case",
    ChangeCase.upperCase => "All Upper Case",
    ChangeCase.invertCase => "Inverted Case",
    ChangeCase.firstLetter => "First Letter Capital",
  };
}
