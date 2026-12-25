part of 'widgets.dart';

/// Date field that looks like the web's filled date input.
class DateField extends StatelessWidget {
  final String label;
  final String value;
  final ValueChanged<String> onChanged;

  /// True for expiry dates and plans; an entry is never in the future.
  final bool future;
  const DateField({super.key, required this.label, required this.value, required this.onChanged, this.future = false});
  @override
  Widget build(BuildContext context) {
    final d = DateTime.tryParse(value);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      if (label.isNotEmpty) ...[
        Text(tr(label).toUpperCase(), style: TextStyle(fontSize: 12, letterSpacing: .4, color: AppColors.muted)),
        const SizedBox(height: 4)
      ],
      InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () async {
          final x = await pickDate(context, d ?? DateTime.parse(riyadhToday()), last: future ? DateTime(2100) : null);
          if (x != null) onChanged('${x.year}-${x.month.toString().padLeft(2, '0')}-${x.day.toString().padLeft(2, '0')}');
        },
        child: Container(
          height: 42,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration:
              BoxDecoration(color: AppColors.soft.withValues(alpha: .7), borderRadius: BorderRadius.circular(12), border: Border.all(color: AppColors.border)),
          child: Row(children: [
            Expanded(
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: FitText(d == null ? '—' : fmtDate(ymd(d)), style: TextStyle(fontSize: 15, color: AppColors.foreground)),
              ),
            ),
            const SizedBox(width: 4),
            Icon(Lucide.calendar, size: 15, color: AppColors.foreground),
          ]),
        ),
      ),
    ]);
  }
}
