import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../models.dart';
import '../theme.dart';

/// Keeps forms and lists at a readable width on tablets and in browsers.
class PageBody extends StatelessWidget {
  const PageBody({super.key, required this.children, this.bottom = 96});

  final List<Widget> children;
  final double bottom;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final side = box.maxWidth > 752 ? (box.maxWidth - 720) / 2 : 16.0;
      return ListView(
        padding: EdgeInsets.fromLTRB(side, 8, side, bottom),
        children: children,
      );
    },
  );
}

class SectionTitle extends StatelessWidget {
  const SectionTitle(this.text, {super.key, this.action});

  final String text;
  final Widget? action;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 20, bottom: 8),
    child: Row(
      children: [
        Expanded(
          child: Text(text, style: Theme.of(context).textTheme.titleMedium),
        ),
        ?action,
      ],
    ),
  );
}

class EmptyNote extends StatelessWidget {
  const EmptyNote({
    super.key,
    required this.title,
    required this.body,
    this.action,
  });

  final String title;
  final String body;
  final Widget? action;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 48, horizontal: 16),
    child: Column(
      children: [
        Text(
          title,
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.headlineSmall,
        ),
        const SizedBox(height: 8),
        Text(
          body,
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 16, color: inkSoft),
        ),
        if (action != null) ...[const SizedBox(height: 20), action!],
      ],
    ),
  );
}

/// In place of a page whose subject has gone, perhaps from another phone.
class DeletedScreen extends StatelessWidget {
  const DeletedScreen(this.title, {super.key});

  final String title;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(),
    body: PageBody(
      children: [EmptyNote(title: title, body: 'Go back to see the others.')],
    ),
  );
}

class NoteLine extends StatelessWidget {
  const NoteLine(this.text, {super.key, required this.icon});

  final String text;
  final IconData icon;

  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Icon(icon, size: 19, color: warn),
      const SizedBox(width: 6),
      Expanded(
        child: Text(
          text,
          style: const TextStyle(
            color: warn,
            fontSize: 15,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    ],
  );
}

Future<bool> confirm(
  BuildContext context, {
  required String title,
  required String body,
  required String action,
}) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(action),
          ),
        ],
      ),
    ) ??
    false;

void showNote(BuildContext context, String text, {SnackBarAction? action}) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(text),
        action: action,
        persist: false,
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 4),
      ),
    );
}

/// Edits sets, reps, weight and rest, and steps for an exercise that
/// [countsSteps]. Returns null when dismissed.
Future<Target?> editTarget(
  BuildContext context, {
  required String title,
  required String subtitle,
  required Target target,
  required bool timed,
  bool countsSteps = false,
  Target? resetTo,
}) => showModalBottomSheet<Target>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  constraints: const BoxConstraints(maxWidth: 560),
  builder: (_) =>
      _TargetSheet(title, subtitle, target, timed, countsSteps, resetTo),
);

class _TargetSheet extends StatefulWidget {
  const _TargetSheet(
    this.title,
    this.subtitle,
    this.target,
    this.timed,
    this.countsSteps,
    this.resetTo,
  );

  final String title;
  final String subtitle;
  final Target target;
  final bool timed;
  final bool countsSteps;
  final Target? resetTo;

  @override
  State<_TargetSheet> createState() => _TargetSheetState();
}

class _TargetSheetState extends State<_TargetSheet> {
  late Target t = widget.target;

  @override
  Widget build(BuildContext context) {
    final resetTo = widget.resetTo;
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        20,
        0,
        20,
        20 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(widget.title, style: Theme.of(context).textTheme.headlineSmall),
          const SizedBox(height: 2),
          Text(
            widget.subtitle,
            style: const TextStyle(fontSize: 15, color: inkSoft),
          ),
          const SizedBox(height: 16),
          NumberRow(
            label: 'Sets',
            value: t.sets.toDouble(),
            min: 1,
            max: 20,
            onChanged: (v) => setState(() => t = t.copyWith(sets: v.round())),
          ),
          NumberRow(
            label: widget.timed ? 'Seconds' : 'Reps',
            value: t.reps.toDouble(),
            min: 1,
            max: 999,
            step: widget.timed ? 5 : 1,
            onChanged: (v) => setState(() => t = t.copyWith(reps: v.round())),
          ),
          NumberRow(
            label: 'Weight in kg',
            value: t.kg,
            max: 500,
            step: 2.5,
            decimal: true,
            onChanged: (v) => setState(() => t = t.copyWith(kg: v)),
          ),
          NumberRow(
            label: 'Rest in seconds',
            value: t.rest.toDouble(),
            max: 900,
            step: 15,
            onChanged: (v) => setState(() => t = t.copyWith(rest: v.round())),
          ),
          if (widget.countsSteps)
            NumberRow(
              label: 'Steps',
              value: t.steps.toDouble(),
              max: 99999,
              step: 500,
              onChanged: (v) =>
                  setState(() => t = t.copyWith(steps: v.round())),
            ),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: () => Navigator.pop(context, t),
            child: const Text('Save'),
          ),
          if (resetTo != null && resetTo != t)
            TextButton(
              onPressed: () => Navigator.pop(context, resetTo),
              child: Text(
                'Go back to the plan: '
                '${describeTarget(resetTo, timed: widget.timed, countsSteps: widget.countsSteps)}',
              ),
            ),
        ],
      ),
    );
  }
}

/// A number with minus and plus buttons that can also be typed.
class NumberRow extends StatefulWidget {
  const NumberRow({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
    this.min = 0,
    required this.max,
    this.step = 1,
    this.decimal = false,
  });

  final String label;
  final double value;
  final double min;
  final double max;
  final double step;
  final bool decimal;
  final ValueChanged<double> onChanged;

  @override
  State<NumberRow> createState() => _NumberRowState();
}

class _NumberRowState extends State<NumberRow> {
  late final _text = TextEditingController(text: _format(widget.value));

  String _format(double v) =>
      v == v.roundToDouble() ? v.toStringAsFixed(0) : '$v';

  void _set(double v) {
    final next = v.clamp(widget.min, widget.max).toDouble();
    _text.text = _format(next);
    widget.onChanged(next);
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 5),
    child: Row(
      children: [
        Expanded(
          child: Text(
            widget.label,
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w500),
          ),
        ),
        IconButton.outlined(
          tooltip: 'Less: ${widget.label}',
          onPressed: widget.value <= widget.min
              ? null
              : () => _set(widget.value - widget.step),
          icon: const Icon(Icons.remove),
        ),
        SizedBox(
          width: 84,
          child: Semantics(
            label: widget.label,
            child: TextField(
              controller: _text,
              textAlign: TextAlign.center,
              style: numerals(28),
              keyboardType: TextInputType.numberWithOptions(
                decimal: widget.decimal,
              ),
              inputFormatters: [
                FilteringTextInputFormatter.allow(
                  RegExp(widget.decimal ? r'^\d*[.]?\d*' : r'\d'),
                ),
                LengthLimitingTextInputFormatter(5),
              ],
              decoration: const InputDecoration.collapsed(hintText: ''),
              onTap: () => _text.selection = TextSelection(
                baseOffset: 0,
                extentOffset: _text.text.length,
              ),
              // Out-of-range typing is held to the limits; an empty box keeps
              // the last number.
              onChanged: (s) {
                final v = double.tryParse(s);
                if (v == null) return;
                widget.onChanged(v.clamp(widget.min, widget.max).toDouble());
              },
              onTapOutside: (_) {
                FocusManager.instance.primaryFocus?.unfocus();
                _text.text = _format(widget.value);
              },
            ),
          ),
        ),
        IconButton.outlined(
          tooltip: 'More: ${widget.label}',
          onPressed: widget.value >= widget.max
              ? null
              : () => _set(widget.value + widget.step),
          icon: const Icon(Icons.add),
        ),
      ],
    ),
  );
}
