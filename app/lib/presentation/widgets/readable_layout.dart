import 'package:flutter/material.dart';

import '../../core/theme/app_space.dart';

/// Balances a short last line without shortening the name or splitting words.
/// The replacement is one code unit, so search match offsets stay unchanged.
String balancedName(
    BuildContext context, String name, TextStyle style, double width,
    {bool measureBold = false}) {
  if (!width.isFinite || width <= 0 || name.length < 16) return name;
  final painter = TextPainter(
    textDirection: Directionality.of(context),
    textScaler: MediaQuery.textScalerOf(context),
  );
  try {
    double measure(String text) {
      painter.text = TextSpan(text: text, style: style);
      painter.layout();
      return painter.width;
    }

    painter.text = TextSpan(text: name, style: style);
    painter.layout(maxWidth: width);
    final lines = painter.computeLineMetrics();
    var unbalanced =
        lines.length == 2 && lines.last.width < lines.first.width * .45;
    if (measureBold && lines.length == 1) {
      painter.text = TextSpan(
          text: name, style: style.copyWith(fontWeight: FontWeight.w700));
      painter.layout(maxWidth: width);
      final boldLines = painter.computeLineMetrics();
      unbalanced = boldLines.length == 2 &&
          boldLines.last.width < boldLines.first.width * .45;
    }
    // A name within a few pixels of the edge can still wrap in the real
    // paragraph because of inherited letter spacing or subpixel shaping.
    if (lines.length == 1 &&
        lines.single.width > width - 12 &&
        lines.single.width <= width &&
        name.split(' ').length >= 3) {
      unbalanced = true;
    }
    if (!unbalanced) return name;
    var best = lines.length == 2
        ? (lines.first.width - lines.last.width).abs()
        : width;
    int? cut;
    for (final space in RegExp(r'(?<=\S) (?=\S)').allMatches(name)) {
      final a = measure(name.substring(0, space.start));
      final b = measure(name.substring(space.end));
      final score = (a - b).abs();
      if (a <= width && b <= width && score < best - 1) {
        best = score;
        cut = space.start;
      }
    }
    return cut == null ? name : name.replaceRange(cut, cut + 1, '\n');
  } finally {
    painter.dispose();
  }
}

/// Inserts breaks only at spaces, so a long word starts on its own line.
String wordWrappedName(
    BuildContext context, String name, TextStyle style, double width) {
  if (!width.isFinite || width <= 0) return name;
  final painter = TextPainter(
    textDirection: Directionality.of(context),
    textScaler: MediaQuery.textScalerOf(context),
  );
  try {
    var line = '';
    final lines = <String>[];
    for (final word in name.split(' ')) {
      final candidate = line.isEmpty ? word : '$line $word';
      painter.text = TextSpan(text: candidate, style: style);
      painter.layout();
      if (line.isNotEmpty && painter.width > width) {
        lines.add(line);
        line = word;
      } else {
        line = candidate;
      }
    }
    lines.add(line);
    return lines.join('\n');
  } finally {
    painter.dispose();
  }
}

/// Keep a metric group on one common baseline, or stack the whole group.
class AtomicReadouts extends StatelessWidget {
  const AtomicReadouts(this.values,
      {super.key, required this.style, this.runSpacing = 0});

  final List<String> values;
  final TextStyle style;
  final double runSpacing;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, constraints) {
      final painter = TextPainter(
        text: TextSpan(text: values.join(' · '), style: style),
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context),
        maxLines: 1,
      )..layout();
      final fits = painter.width <= constraints.maxWidth;
      painter.dispose();
      if (fits) {
        return Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            for (var i = 0; i < values.length; i++) ...[
              if (i > 0) Text(' · ', style: style),
              Text(values[i], style: style, softWrap: false),
            ],
          ],
        );
      }
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (var i = 0; i < values.length; i++) ...[
            if (i > 0) SizedBox(height: runSpacing),
            Text(values[i], style: style),
          ],
        ],
      );
    });
  }
}

/// Aligns the icon's centre with the first line even if the text wraps.
class FirstLineIconText extends StatelessWidget {
  const FirstLineIconText(
      {super.key,
      required this.icon,
      required this.text,
      required this.style,
      this.trailing,
      this.gap = Space.x2});

  final Icon icon;
  final String text;
  final TextStyle style;
  final Widget? trailing;
  final double gap;

  @override
  Widget build(BuildContext context) {
    final painter = TextPainter(
      text: TextSpan(
          text: text, style: DefaultTextStyle.of(context).style.merge(style)),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
    );
    final line = painter.preferredLineHeight;
    painter.dispose();
    final size = icon.size ?? IconTheme.of(context).size ?? 24;
    final d = (line - size) / 2;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(padding: EdgeInsets.only(top: d > 0 ? d : 0), child: icon),
        SizedBox(width: gap),
        Expanded(
            child: Padding(
          padding: EdgeInsets.only(top: d < 0 ? -d : 0),
          child: Text(text, style: style),
        )),
        if (trailing != null) ...[SizedBox(width: gap), trailing!],
      ],
    );
  }
}
