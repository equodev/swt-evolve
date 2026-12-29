import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as path;
import 'package:swtflutter/src/impl/config_flags.dart';
import 'package:swtflutter/src/impl/icon_aliases.dart' as aliases;
import 'package:swtflutter/src/impl/utils/bundled_assets.dart';
import 'package:swtflutter/src/impl/widget_config.dart';

class AssetsManager {
  static String? _cachedAssetsPath;
  static bool _hasAttemptedResolve = false;

  /// Forgets the resolved `assets_path`, so the next lookup reads the config flag again.
  @visibleForTesting
  static void resetForTesting() {
    _cachedAssetsPath = null;
    _hasAttemptedResolve = false;
  }

  /// Strips a leading UTF-8 BOM (U+FEFF) from an SVG string. flutter_svg's XML
  /// parser fails on a BOM before the root element, leaving the icon blank
  /// (which reads as "white" on a light theme). Most bundled icons carry one.
  static String _stripBom(String svg) =>
      svg.isNotEmpty && svg.codeUnitAt(0) == 0xFEFF ? svg.substring(1) : svg;

  /// True when [content] actually looks like an SVG document. On Flutter web,
  /// `rootBundle.loadString` for a MISSING asset does not throw — the app is
  /// served by a server whose SPA fallback returns index.html (HTTP 200) for
  /// unknown paths. That HTML would otherwise be handed to SvgPicture.string,
  /// which fails to parse it and renders a blank icon. Guard against it so a
  /// missing bundled icon falls through to the real image instead.
  static bool _looksLikeSvg(String content) {
    final t = content.trimLeft();
    if (t.startsWith('<svg')) return true;
    // Allow a leading XML prolog / comment before the root <svg> element.
    return t.startsWith('<?xml') && t.contains('<svg');
  }

  static Future<String?> _resolveAssetsPath() async {
    if (kIsWeb) return null;
    // Return cached value if we've already resolved it successfully
    if (_cachedAssetsPath != null) {
      return _cachedAssetsPath;
    }

    var configPath = getConfigFlags().assets_path;

    if (configPath == null) {
      if (!_hasAttemptedResolve) {
        _hasAttemptedResolve = true;
      }
      return null;
    }

    configPath = configPath.replaceAll('"', '');

    String absolutePath;
    if (path.isRelative(configPath)) {
      absolutePath = path.join(Directory.current.path, configPath);
    } else {
      absolutePath = configPath;
    }

    if (!await Directory(absolutePath).exists()) {
      return null;
    }

    // Cache the successful result
    _cachedAssetsPath = absolutePath;
    return absolutePath;
  }

  @visibleForTesting
  static const iconAliases = aliases.iconAliases;

  /// The artwork that stands in for the image named [filename]: the product's own, from its assets
  /// path, else Evolve's bundled set when [allowBundled] (an image larger than an icon keeps its
  /// artwork). Images go through ImageUtils.loadReplacementFor, which sets it from their size.
  static Future<Object?> loadReplacement(String filename, {required bool allowBundled}) async {
    final assetsPath = await _resolveAssetsPath();
    if (assetsPath != null) {
      final result = await _loadFromExternalPath(filename, assetsPath);
      if (result != null) return result;
    }

    if (allowBundled && useEvolveIcons) {
      return await _loadFromBundleAssets(filename);
    }

    return null;
  }

  /// The bundled SVG named like [filename], or null. The pack holds SVGs only, and an owner-drawn
  /// row commits only once every icon it draws is looked up: one request per name, which
  /// [rootBundle] keeps for the rest of the run, found or not.
  static Future<Object?> _loadFromBundleAssets(String filename) async {
    final name = filename.split('/').last.split('.').first;
    final base = iconAliases[name] ?? name;
    try {
      final content =
          _stripBom(await rootBundle.loadString(BundledAssets.path('assets/icons/$base.svg')));
      // On web a missing asset yields the SPA fallback HTML, not a 404.
      return _looksLikeSvg(content) ? content : null;
    } catch (_) {
      return null;
    }
  }

  static Future<Object?> _loadFromExternalPath(
    String filename,
    String assetsPath,
  ) async {
    if (kIsWeb) return null;
    // Extract just the filename without path (e.g., "toolbar/new_24.png" -> "new_24")
    String filenameOnly = filename;
    if (filename.contains('/')) {
      filenameOnly = filename.split('/').last;
    }
    final base = filenameOnly.split('.').first;
    final formats = ['svg', 'png', 'jpg', 'jpeg'];

    for (final format in formats) {
      try {
        final file = File('$assetsPath/$base.$format');
        if (await file.exists()) {
          if (format == 'svg') {
            final content = _stripBom(await file.readAsString());
            if (!_looksLikeSvg(content)) continue;
            return content;
          } else {
            final bytes = await file.readAsBytes();
            final codec = await ui.instantiateImageCodec(bytes);
            final frame = await codec.getNextFrame();
            return frame.image;
          }
        }
      } catch (e) {
        // Silently ignore errors
      }
    }
    return null;
  }
}
