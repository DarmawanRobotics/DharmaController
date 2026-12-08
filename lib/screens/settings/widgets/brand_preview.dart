import 'package:material_ui/material_ui.dart';

import '../../../app/branding.dart';
import '../../../theme/theme.dart';

/// The brand as the app wears it: the logo, the vendor's name in the letters of the start
/// screen header, and the app's name.
class BrandPreview extends StatelessWidget {
  const BrandPreview({super.key, required this.brand});

  final Brand brand;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Palette.night,
        borderRadius: BorderRadius.circular(Shape.panel),
        border: Border.all(color: Palette.line),
      ),
      child: Row(
        children: [
          Container(
            width: 56,
            height: 56,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: Palette.panel,
              borderRadius: BorderRadius.circular(Shape.control),
              border: Border.all(color: Palette.line),
            ),
            child: VendorLogo(path: brand.logo, size: 40),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  brand.headerWord,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Txt.title.copyWith(fontSize: 16, letterSpacing: 3.2),
                ),
                const SizedBox(height: 5),
                Text(
                  brand.appName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Txt.body.copyWith(color: Palette.muted),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
