// A page built from several reads. A part that could not be read is named on the page; it is never counted as 0.
import 'package:flutter/material.dart';

import '../core/i18n.dart';
import '../core/log.dart';
import '../core/theme.dart';
import 'lucide.dart';

/// Runs the reads of a page and remembers which ones failed.
class LoadParts {
  final failed = <String>[];
  bool get complete => failed.isEmpty;
  bool has(String name) => !failed.contains(name);

  /// The answer, or null when it failed ([name] is what the user sees).
  Future<T?> get<T>(String name, Future<T> Function() read) async {
    try {
      return await read();
    } catch (e, st) {
      logError('load:$name', e, st);
      failed.add(name);
      return null;
    }
  }
}

/// a + b + …, or null when one of them is unknown.
double? sumKnown(List<double?> parts) => parts.any((p) => p == null) ? null : parts.fold<double>(0, (s, p) => s + p!);

/// "These parts did not load" with a Retry button.
class MissingParts extends StatelessWidget {
  final List<String> failed;
  final Future<void> Function() onRetry;
  const MissingParts(this.failed, this.onRetry, {super.key});

  @override
  Widget build(BuildContext context) {
    if (failed.isEmpty) return const SizedBox.shrink();
    return Container(
      key: const Key('missing-parts'),
      margin: const EdgeInsets.symmetric(vertical: 6),
      padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
      decoration: BoxDecoration(
          color: AppColors.warning.withValues(alpha: .12),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppColors.warning.withValues(alpha: .5))),
      child: Row(children: [
        Icon(Lucide.circleAlert, size: 18, color: AppColors.warning),
        const SizedBox(width: 10),
        Expanded(
            child: Text('${tr('Not loaded')}: ${failed.map(tr).join(', ')}. ${tr('Totals that need it are shown as —')}',
                style: TextStyle(fontSize: 13, color: AppColors.foreground))),
        TextButton(onPressed: onRetry, child: Text(tr('Retry'))),
      ]),
    );
  }
}
