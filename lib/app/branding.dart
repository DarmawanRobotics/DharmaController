import 'dart:io';

import 'package:material_ui/material_ui.dart';

/// The brand a person sees in the app: the vendor's name and logo, set in the System settings,
/// else Dharma's. The start screen header, the About page and the app's title wear it. The
/// Android launcher keeps "Dharma Controller": its label is in the manifest, fixed when the app
/// is built.
@immutable
class Brand {
  const Brand({this.vendor = defaultVendor, this.logo = ''});

  /// The vendor of a fresh install.
  static const defaultVendor = 'Dharma';

  /// The longest vendor name kept, in characters.
  static const maxName = 24;

  /// The logo built into the app.
  static const logoAsset = 'assets/images/logo.png';

  /// The vendor's name; never empty.
  final String vendor;

  /// The vendor's logo file (an absolute path), or empty for [logoAsset].
  final String logo;

  /// A vendor name as it is kept: trimmed and cut to [maxName] characters (whole letters, so an
  /// accent or an emoji is never cut in half). Empty stands for [defaultVendor].
  static String cleanName(String name) =>
      name.trim().characters.take(maxName).toString().trimRight();

  /// The app's name: "Dharma Controller" by default.
  String get appName => '$vendor Controller';

  /// The word at the top of the start screen: the vendor's name in capitals.
  String get headerWord => vendor.toUpperCase();

  /// Dharma's own name and logo.
  bool get isDefault => vendor == defaultVendor && logo.isEmpty;
}

/// The vendor's logo, scaled to fit a square of [size]; the built-in logo when there is no file
/// of the vendor's, or when it cannot be read or decoded.
class VendorLogo extends StatelessWidget {
  const VendorLogo({super.key, required this.path, this.size = 26});

  /// The logo file, or empty for the built-in logo.
  final String path;
  final double size;

  @override
  Widget build(BuildContext context) {
    final builtIn = Image.asset(Brand.logoAsset, width: size, height: size);
    if (path.isEmpty) return builtIn;
    // decoded at the size it is shown, not the size it was picked at
    final ratio = MediaQuery.maybeDevicePixelRatioOf(context) ?? 1;
    return Image.file(
      File(path),
      width: size,
      height: size,
      fit: BoxFit.contain,
      cacheWidth: (size * ratio).ceil(),
      // a new logo replaces the old one without an empty frame between them
      gaplessPlayback: true,
      errorBuilder: (context, error, stack) => builtIn,
    );
  }
}
