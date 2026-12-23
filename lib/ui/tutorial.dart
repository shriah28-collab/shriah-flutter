// TutorialButton (components/tutorial-button.tsx): opens the page's how-to video.
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import 'lucide.dart';
import '../core/i18n.dart';
import '../core/theme.dart';

const tutorials = {
  'price_compare': 'https://shriah.shop/tutorials/price-compare.mp4',
  'purchase_tax': 'https://shriah.shop/tutorials/purchase-tax.mp4',
  'google_sheets': 'https://shriah.shop/tutorials/google-sheets.mp4',
};

class TutorialButton extends StatelessWidget {
  final String id;
  const TutorialButton(this.id, {super.key});
  @override
  Widget build(BuildContext context) => ActionChip(
        avatar: Icon(Lucide.circlePlay, size: 18, color: AppColors.primary),
        label: Text(tr('Tutorial'), style: TextStyle(color: AppColors.primary, fontWeight: FontWeight.w600, fontSize: 12)),
        side: BorderSide(color: AppColors.primary.withValues(alpha: .4)),
        backgroundColor: AppColors.primary.withValues(alpha: .08),
        onPressed: () => launchUrl(Uri.parse(tutorials[id]!), mode: LaunchMode.externalApplication),
      );
}
