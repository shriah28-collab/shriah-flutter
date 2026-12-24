part of 'shell.dart';

/// Floating bottom bar (rounded card, gradient icon tile for the active tab).
class FloatingNav extends StatelessWidget {
  final List<({IconData icon, String label, String key})> items;
  final int index;
  final ValueChanged<int> onTap;

  /// The big + in the middle: every new entry from any page.
  final VoidCallback? onAdd;
  const FloatingNav({super.key, required this.items, required this.index, required this.onTap, this.onAdd});
  @override
  Widget build(BuildContext context) => Container(
        color: AppColors.background,
        child: SafeArea(
          top: false,
          child: Container(
            height: 75,
            margin: const EdgeInsets.fromLTRB(11, 4, 11, 10),
            decoration: BoxDecoration(
              color: AppColors.card.withValues(alpha: .98),
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: AppColors.border),
              boxShadow: [
                BoxShadow(
                    color: (UiPrefs.instance.aurora ? const Color(0xFF3C1EA0) : Colors.black).withValues(alpha: UiPrefs.instance.aurora ? .3 : .12),
                    blurRadius: 32,
                    spreadRadius: -12,
                    offset: const Offset(0, 12)),
                const BoxShadow(color: Color(0x0F140A3C), blurRadius: 6, offset: Offset(0, 2)),
              ],
            ),
            child: Row(children: [
              for (var i = 0; i < items.length; i++) ...[
                if (onAdd != null && i == items.length ~/ 2)
                  Semantics(
                    button: true,
                    label: tr('New entry'),
                    child: InkWell(
                      key: const Key('nav-add'),
                      customBorder: const CircleBorder(),
                      onTap: onAdd,
                      child: Container(
                        width: 50,
                        height: 50,
                        decoration: BoxDecoration(shape: BoxShape.circle, gradient: primaryGradient()),
                        child: const Icon(Lucide.plus, size: 26, color: Colors.white),
                      ),
                    ),
                  ),
                Expanded(
                  child: InkWell(
                    key: Key(items[i].key),
                    borderRadius: BorderRadius.circular(24),
                    onTap: () => onTap(i),
                    child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                      AnimatedContainer(
                        duration: const Duration(milliseconds: 200),
                        width: 37,
                        height: 37,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(16),
                          gradient: i == index ? primaryGradient() : null,
                          boxShadow: i == index
                              ? [BoxShadow(color: AppColors.primary.withValues(alpha: .45), blurRadius: 30, spreadRadius: -10, offset: const Offset(0, 10))]
                              : null,
                        ),
                        child: Icon(items[i].icon, size: 21, color: i == index ? Colors.white : AppColors.muted),
                      ),
                      const SizedBox(height: 3),
                      FitText(items[i].label,
                          style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: i == index ? AppColors.primary : AppColors.muted)),
                    ]),
                  ),
                ),
              ],
            ]),
          ),
        ),
      );
}
