import 'package:bulk_renamer/ui/rule_forms/delete_form.dart';
import 'package:bulk_renamer/ui/rule_forms/find_replace_form.dart';
import 'package:bulk_renamer/ui/rule_forms/insert_form.dart';
import 'package:bulk_renamer/ui/rule_forms/clean_up_form.dart';
import 'package:bulk_renamer/ui/rule_forms/change_case_form.dart';
import 'package:bulk_renamer/ui/rule_forms/regex_form.dart';
import 'package:bulk_renamer/ui/rule_forms/serialize_form.dart';
import 'package:bulk_renamer/models/rule.dart';
import 'package:material_ui/material_ui.dart';

class AddRuleDialog extends StatefulWidget {
  final Rule? existing;

  const AddRuleDialog({super.key, this.existing});

  static Future<Rule?> show(BuildContext context, {Rule? existing}) {
    return showDialog<Rule>(
      context: context,
      builder: (_) => AddRuleDialog(existing: existing),
    );
  }

  @override
  State<AddRuleDialog> createState() => _AddRuleDialogState();
}

enum _RuleType {
  findReplace,
  insert,
  delete,
  cleanUp,
  changeCase,
  regex,
  serialize,
}

class _AddRuleDialogState extends State<AddRuleDialog> {
  _RuleType? _selectedRule;
  Rule? _result;

  @override
  void initState() {
    super.initState();
    final existing = widget.existing;
    if (existing != null) _select(_typeOf(existing));
  }

  /// Opens the form for [type]. The confirm button works straight away: it
  /// confirms the rule being edited, or a new rule with default settings,
  /// until the form reports a change.
  void _select(_RuleType type) {
    _selectedRule = type;
    final existing = widget.existing;
    final start = existing != null && _typeOf(existing) == type
        ? existing
        : _sampleOf(type);
    _result = _usable(start);
  }

  /// [rule], or null if it can't be confirmed yet.
  Rule? _usable(Rule rule) =>
      rule is RegexRule && !rule.isExpressionValid ? null : rule;

  _RuleType _typeOf(Rule rule) => switch (rule) {
    FindReplaceRule() => _RuleType.findReplace,
    InsertRule() => _RuleType.insert,
    DeleteRule() => _RuleType.delete,
    CleanUpRule() => _RuleType.cleanUp,
    ChangeCaseRule() => _RuleType.changeCase,
    RegexRule() => _RuleType.regex,
    SerializeRule() => _RuleType.serialize,
  };

  void _confirm() {
    if (_result != null) {
      Navigator.of(context).pop(_result);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isEditing = widget.existing != null;

    return Dialog(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 580),
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  if (_selectedRule != null)
                    IconButton(
                      icon: const Icon(Icons.arrow_back),
                      onPressed: () => setState(() {
                        _selectedRule = null;
                        _result = null;
                      }),
                    ),
                  Text(
                    _selectedRule != null
                        ? _labelForType(_selectedRule!)
                        : "Add Rule",
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                ],
              ),
              const SizedBox(height: 16),
              if (_selectedRule == null) ...[
                ..._RuleType.values.map(
                  (type) => ListTile(
                    leading: Icon(_iconForType(type)),
                    title: Text(_labelForType(type)),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => setState(() => _select(type)),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                ),
              ] else ...[
                _buildFormWidget(),
                const SizedBox(height: 16),
                Align(
                  alignment: Alignment.centerRight,
                  child: FilledButton(
                    onPressed: _result != null ? _confirm : null,
                    child: Text(isEditing ? "Save Changes" : "Add Rule"),
                  ),
                ),
              ],
              if (_selectedRule == null) ...[
                const SizedBox(height: 8),
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text("Cancel"),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  /// A default rule of each type. Icons and labels are read from it so they
  /// are only defined once, in the rule model.
  Rule _sampleOf(_RuleType type) => switch (type) {
    _RuleType.findReplace => const FindReplaceRule(),
    _RuleType.insert => const InsertRule(),
    _RuleType.delete => const DeleteRule(),
    _RuleType.cleanUp => const CleanUpRule(),
    _RuleType.changeCase => const ChangeCaseRule(),
    _RuleType.regex => const RegexRule(),
    _RuleType.serialize => SerializeRule(),
  };

  IconData _iconForType(_RuleType type) => _sampleOf(type).icon;

  String _labelForType(_RuleType type) => _sampleOf(type).label;

  Widget _buildFormWidget() {
    return switch (_selectedRule!) {
      _RuleType.findReplace => FindReplaceRuleWidget(
        initial: widget.existing is FindReplaceRule
            ? widget.existing as FindReplaceRule
            : null,
        onChanged: (rule) => setState(() => _result = rule),
      ),
      _RuleType.insert => InsertRuleWidget(
        initial: widget.existing is InsertRule
            ? widget.existing as InsertRule
            : null,
        onChanged: (rule) => setState(() => _result = rule),
      ),
      _RuleType.delete => DeleteRuleWidget(
        initial: widget.existing is DeleteRule
            ? widget.existing as DeleteRule
            : null,
        onChanged: (rule) => setState(() => _result = rule),
      ),
      _RuleType.cleanUp => CleanUpRuleWidget(
        initial: widget.existing is CleanUpRule
            ? widget.existing as CleanUpRule
            : null,
        onChanged: (rule) => setState(() => _result = rule),
      ),
      _RuleType.changeCase => ChangeCaseRuleWidget(
        initial: widget.existing is ChangeCaseRule
            ? widget.existing as ChangeCaseRule
            : null,
        onChanged: (rule) => setState(() => _result = rule),
      ),
      _RuleType.regex => RegexRuleWidget(
        initial: widget.existing is RegexRule
            ? widget.existing as RegexRule
            : null,
        onChanged: (rule) => setState(() {
          _result = _usable(rule);
        }),
      ),
      _RuleType.serialize => SerializeRuleWidget(
        initial: widget.existing is SerializeRule
            ? widget.existing as SerializeRule
            : null,
        onChanged: (rule) => setState(() => _result = rule),
      ),
    };
  }
}
