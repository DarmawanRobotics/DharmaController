import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:image_picker_android/image_picker_android.dart';
import 'package:image_picker_platform_interface/image_picker_platform_interface.dart';
import 'package:path_provider/path_provider.dart';

import 'app_settings.dart';

/// How taking a vendor logo ended.
enum LogoResult {
  /// Kept and in use.
  saved,

  /// No picture was picked.
  cancelled,

  /// The file is no picture the app can decode.
  unreadable,

  /// More than [LogoStore.maxBytes], or wider or taller than [LogoStore.maxPixels].
  tooLarge,

  /// The gallery or the app's folder failed.
  failed,
}

/// The vendor's logo file: picked from the gallery, kept in the app's own support folder (no
/// storage permission, gone with the app).
class LogoStore {
  LogoStore({
    Future<XFile?> Function()? pick,
    Future<Directory> Function()? folder,
    Future<Directory?> Function()? cache,
  }) : _pick = pick ?? _fromGallery,
       _folder = folder ?? getApplicationSupportDirectory,
       _cache = cache ?? _pickerCache;

  /// The longest side the photo picker scales a logo down to, in pixels.
  static const side = 512.0;

  /// The biggest logo file kept; a picture of [side] pixels is far smaller.
  static const maxBytes = 2 * 1024 * 1024;

  /// The widest or tallest picture kept, for a file the picker could not scale down.
  static const maxPixels = 4096;

  /// How every logo file's name starts.
  static const prefix = 'vendor_logo_';

  final Future<XFile?> Function() _pick;
  final Future<Directory> Function() _folder;
  final Future<Directory?> Function() _cache;

  /// A folder name the photo picker gives its copy of a picture: a random UUID.
  static final _uuid = RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$');

  /// One picture from the gallery through the Android photo picker, scaled down to [side].
  static Future<XFile?> _fromGallery() {
    // Android 16 and later always use the photo picker; before, only when asked to
    final platform = ImagePickerPlatform.instance;
    if (platform is ImagePickerAndroid) platform.useAndroidPhotoPicker = true;
    return ImagePicker().pickImage(
      source: ImageSource.gallery,
      maxWidth: side,
      maxHeight: side,
      requestFullMetadata: false,
    );
  }

  /// Where the photo picker leaves its copies of a picture: the app's own cache folder on
  /// Android. None elsewhere, where the temporary folder can be other apps' too.
  static Future<Directory?> _pickerCache() async =>
      ImagePickerPlatform.instance is ImagePickerAndroid ? await getTemporaryDirectory() : null;

  /// Picks a logo and makes it the vendor's: checks that it decodes, copies it into the support
  /// folder under a new name (no picture cache shows the old one), saves its path and deletes
  /// the logo files before it. Anything else than [LogoResult.saved] leaves the settings and
  /// the logo in use as they were. The picker's own copies go once the picture is read.
  Future<LogoResult> pick(AppSettings settings) async {
    final XFile? file;
    try {
      file = await _pick();
    } on PlatformException {
      return LogoResult.failed;
    } on MissingPluginException {
      return LogoResult.failed; // no gallery off Android and iOS
    }
    if (file == null) return LogoResult.cancelled;
    final Uint8List bytes;
    try {
      bytes = await file.readAsBytes();
    } on FileSystemException {
      return LogoResult.unreadable;
    } finally {
      // read or not, the picker's copies are of no more use
      await _tidy();
    }
    final checked = await check(bytes);
    if (checked != LogoResult.saved) return checked;
    final File kept;
    try {
      final folder = await _folder();
      await folder.create(recursive: true);
      final extension = _extension(file.name);
      var stamp = DateTime.now().microsecondsSinceEpoch;
      File named() => File('${folder.path}/$prefix$stamp$extension');
      while (await named().exists()) {
        stamp++;
      }
      kept = named();
      await kept.writeAsBytes(bytes, flush: true);
    } on FileSystemException {
      return LogoResult.failed;
    } on PlatformException {
      return LogoResult.failed;
    } on MissingPluginException {
      return LogoResult.failed;
    }
    // the old files go once the new path is saved: a stop in between leaves a spare file, never
    // a path to nothing
    await settings.update(vendorLogo: kept.path);
    await _sweep(kept.parent, keep: kept.path);
    return LogoResult.saved;
  }

  /// Back to Dharma's name and logo: forgets the vendor's and deletes its logo files.
  Future<void> reset(AppSettings settings) async {
    await settings.resetVendor();
    try {
      await _sweep(await _folder());
    } on PlatformException {
      // no support folder here: no logo file either
    } on MissingPluginException {
      // the same off Android and iOS
    }
  }

  /// Whether [bytes] can be a logo: [LogoResult.saved] when they decode to a picture of at most
  /// [maxPixels] a side, else why not. The size is read before anything is decoded.
  static Future<LogoResult> check(Uint8List bytes) async {
    if (bytes.isEmpty) return LogoResult.unreadable;
    if (bytes.length > maxBytes) return LogoResult.tooLarge;
    final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
    ui.ImageDescriptor? descriptor;
    ui.Codec? codec;
    try {
      descriptor = await ui.ImageDescriptor.encoded(buffer);
      final (width, height) = (descriptor.width, descriptor.height);
      if (width < 1 || height < 1) return LogoResult.unreadable;
      if (width > maxPixels || height > maxPixels) return LogoResult.tooLarge;
      // decoded small, at least a pixel a side however long and thin: only whether it decodes
      // matters here
      final scale = math.min(1.0, 64 / math.max(width, height));
      codec = await descriptor.instantiateCodec(
        targetWidth: math.max(1, (width * scale).round()),
        targetHeight: math.max(1, (height * scale).round()),
      );
      final frame = await codec.getNextFrame();
      frame.image.dispose();
      return LogoResult.saved;
    } on Exception {
      return LogoResult.unreadable;
    } finally {
      codec?.dispose();
      descriptor?.dispose();
      buffer.dispose();
    }
  }

  /// Deletes the logo files in [folder] but [keep].
  static Future<void> _sweep(Directory folder, {String? keep}) async {
    if (!await folder.exists()) return;
    await for (final entry in folder.list()) {
      final name = entry.uri.pathSegments.last;
      if (entry is! File || !name.startsWith(prefix) || entry.path == keep) continue;
      try {
        await entry.delete();
      } on FileSystemException {
        // gone already, or held: the next logo sweeps it
      }
    }
  }

  /// Deletes what the photo picker leaves in its cache folder and never deletes itself: its copy
  /// of each picture picked, in a folder of its own named by a UUID, and the copy it scaled
  /// down, `scaled_<name>`. Nothing else in the folder is touched.
  Future<void> _tidy() async {
    try {
      final cache = await _cache();
      if (cache == null || !await cache.exists()) return;
      await for (final entry in cache.list(followLinks: false)) {
        final name = entry.path.split(Platform.pathSeparator).last;
        final copy = entry is Directory && _uuid.hasMatch(name);
        final scaled = entry is File && name.startsWith('scaled_');
        if (!copy && !scaled) continue;
        try {
          await entry.delete(recursive: true);
        } on FileSystemException {
          // gone already, or held: the next pick tidies it
        }
      }
    } on Exception {
      // no cache folder here, or it cannot be read: the pick goes on, Android clears its cache
      // in time
    }
  }

  /// The picked file's extension ('.png'), or none when it is no plain one.
  static String _extension(String name) {
    final dot = name.lastIndexOf('.');
    final extension = dot < 0 ? '' : name.substring(dot).toLowerCase();
    return RegExp(r'^\.[a-z0-9]{1,5}$').hasMatch(extension) ? extension : '';
  }
}
