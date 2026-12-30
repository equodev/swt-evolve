import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_svg/flutter_svg.dart';
import '../../gen/image.dart';
import '../assets_manager.dart';
import '../icons_map.dart';
import '../widget_config.dart';
import 'glyph_tone.dart';
import 'read_back_floats.dart';
import 'svg_tint.dart';
import 'theme_mode_override.dart';
import '../../testing/wire_stats.dart' show WireStats;

/// An image's filename, and whether it is icon-sized ([ImageUtils.isIconSized]).
typedef _ReplacedByNameKey = (String filename, bool iconSized);

class ImageUtils {
  static final Map<String, Widget> _iconCache = {};
  static final Map<String, Widget> _imageCache = {};
  // Cache for async image loading Futures to prevent recreation on every rebuild
  static final Map<String, Future<Widget?>> _futureCache = {};
  static final Expando<String> _contentKeys = Expando();
  static final Expando<ImageProvider> _bitmaps = Expando('bitmap');

  /// What each cached render resolved to, readable synchronously by a widget mounted after it did.
  static final Expando<Widget> _resolvedRenders = Expando('resolved render');

  /// The widget [render] resolved to, or null while it is still pending.
  static Widget? resolvedRender(Future<Widget?> render) => _resolvedRenders[render];
  static final Map<String, DecorationImage> _backgroundImageCache = {};
  static final Map<_ReplacedByNameKey, bool> _replacedByName = {};
  static final Map<_ReplacedByNameKey, Future<bool>> _replacedByNamePending = {};

  /// Whether Evolve substitutes its own artwork for [image] by its filename — the bundled set or
  /// the icon map, the same lookup [buildVImageAsync] performs (so an image larger than an icon is
  /// never replaced from them), remembered so a caller that has to choose *which* image to draw can
  /// ask without resolving again.
  ///
  /// Null while the answer is still unknown: the bundle lookup is asynchronous, so a caller
  /// deciding inside `build()` gets an answer only once [resolveReplacedByName] has run.
  static bool? replacedByName(VImage? image) {
    final key = _replacedByNameKey(image);
    return key == null ? null : _replacedByName[key];
  }

  /// Resolves and remembers [replacedByName]. Safe to call repeatedly; the lookup runs once.
  static Future<bool> resolveReplacedByName(VImage image) {
    final key = _replacedByNameKey(image);
    if (key == null) return Future.value(false);
    final known = _replacedByName[key];
    if (known != null) return Future.value(known);
    return _replacedByNamePending[key] ??= _resolveReplacedByName(image, key);
  }

  /// The filename, and whether the image is icon-sized: the same name can be both (a toolbar icon
  /// and a wizard banner), and only the first is replaced.
  static _ReplacedByNameKey? _replacedByNameKey(VImage? image) {
    final filename = image?.filename;
    if (filename == null || filename.isEmpty) return null;
    return (filename, isIconSized(image!));
  }

  static Future<bool> _resolveReplacedByName(VImage image, _ReplacedByNameKey key) async {
    var replaced = false;
    try {
      replaced = await loadReplacementFor(image) != null;
    } catch (_) {
      // Treated as "no replacement", same as buildVImageAsync does.
    }
    replaced = replaced || (isIconSized(image) && buildIconWidget(image.filename!) != null);
    _replacedByName[key] = replaced;
    _replacedByNamePending.remove(key);
    return replaced;
  }

  /// SWT tiles a Control's backgroundImage at native size (unlike buildVImage's
  /// BoxFit.contain path for icons/labels).
  static DecorationImage? buildTiledBackgroundImage(VImage? image) {
    final data = image?.imageData?.data;
    if (data == null) return null;

    // Above 1 for an image holding more pixels than its size, as one drawn at the UI zoom does.
    final pixels = image!.width ?? image.imageData?.width;
    final size = logicalSize(image);
    final scale = pixels == null || pixels <= 0 || size == null ? 1.0 : pixels / size.width;

    final cacheKey = 'tiled-${stableImageKey(image)}-$scale';
    final cached = _backgroundImageCache[cacheKey];
    if (cached != null) return cached;

    final decorationImage = DecorationImage(
      image: MemoryImage(asBytes(data)),
      scale: scale,
      repeat: ImageRepeat.repeat,
      alignment: Alignment.topLeft,
      // Without an explicit fit, repeat defaults to BoxFit.scaleDown per tile.
      fit: BoxFit.none,
    );
    _backgroundImageCache[cacheKey] = decorationImage;
    return decorationImage;
  }

  // ui.Image instances rendered by GCDrawer.standalone, keyed by the remoteRef Java holds so a
  // later drawImage() can reuse them instead of round-tripping PNG bytes (see GCImageDrawer.java).
  // Java mints the refs and hands one down with gcDispose, so it can treat a render as owned by
  // Flutter without waiting for an answer.
  static final Map<int, RemoteRender> _remoteImageCache = {};

  /// Whether [ref]'s picture is already rendered and held here. A ref is minted once per render
  /// and never reused, so a hit can only be that render's own output — nothing still queued can
  /// change it.
  static bool hasRemoteImage(int ref) => _remoteImageCache.containsKey(ref);

  /// Widgets that were handed [ref] before its render landed here, waiting for it.
  static final Map<int, List<Completer<void>>> _remoteWaiters = {};

  static void registerRemoteImage(int ref, ui.Image image) =>
      _registerRemote(ref, RemoteRender.ofImage(image));

  static void _registerRemote(int ref, RemoteRender render) {
    final previous = _remoteImageCache[ref];
    _remoteImageCache[ref] = render;
    previous?.dispose();
    _wakeRemoteWaiters(ref);
  }

  /// Holds a render as a picture; pixels are made only when something reads them.
  static void registerRemotePicture(int ref, ui.Picture picture, int width, int height,
      {int depth = 0, int contentKey = 0}) {
    _registerRemote(ref, RemoteRender(picture, width, height, depth, contentKey));
  }

  static void _wakeRemoteWaiters(int ref) {
    for (final waiter in _remoteWaiters.remove(ref) ?? const <Completer<void>>[]) {
      if (!waiter.isCompleted) waiter.complete();
    }
  }

  /// The render behind [ref], waiting for it when a widget got the ref before the render that
  /// fills it arrived. Null if it never does within [timeout].
  static Future<RemoteRender?> _awaitRemoteRender(int ref,
      {Duration timeout = const Duration(seconds: 10)}) async {
    final ready = _remoteImageCache[ref];
    if (ready != null) return ready;
    final waiter = Completer<void>();
    (_remoteWaiters[ref] ??= []).add(waiter);
    try {
      await waiter.future.timeout(timeout);
    } on TimeoutException {
      _remoteWaiters[ref]?.remove(waiter);
    }
    return _remoteImageCache[ref];
  }

  /// The render behind [ref], still as a picture where it never needed to be pixels.
  static RemoteRender? remoteRender(int ref) => _remoteImageCache[ref];

  /// The render behind [ref] as the answer to Java's explicit `Image/requestPixels`: a byte counting
  /// the [groundPickNumbers] it was drawn under, those as big-endian doubles, then its pixels as
  /// [readBackBytes] gives them. Java hands the answer as it is to a page that reloads
  /// ([restoreRemoteImage]). Null when nothing is registered under that ref in time.
  static Future<Uint8List?> encodeRemoteImage(int ref) async {
    // A page that has just connected can be asked before the render it was sent is in.
    final render = await _awaitRemoteRender(ref, timeout: const Duration(seconds: 20));
    if (render == null) {
      print('[Image] no render registered for remoteRef $ref');
      return null;
    }
    // Java reads the application's own colours, whichever variant this client paints.
    final pixels = await readBackBytes(await render.rasterise(inverted: false));
    if (pixels == null) return null;
    final pick = groundPickNumbers(render.groundPick);
    final header = ByteData(1 + 8 * pick.length)..setUint8(0, pick.length);
    for (var i = 0; i < pick.length; i++) {
      header.setFloat64(1 + 8 * i, pick[i]);
    }
    return (BytesBuilder(copy: false)..add(header.buffer.asUint8List())..add(pixels)).takeBytes();
  }

  /// Marks a [readBackBytes] answer laid out as SWT's PNG reader lays out an RGBA image; a PNG starts
  /// with 0x89.
  static const int swtRows = 2;

  /// The bytes before a [swtRows] answer's pixels: its mark, width and height (big-endian int32s) and
  /// whether every pixel is opaque.
  static const int swtRowsHeader = 10;

  /// [image]'s pixels for Java to read back (dev.equo.swt.ReadBackPixels): a PNG, or where renders
  /// are stored in more than 8 bits a channel ([rendersDeep]) [swtRows]: the bytes Java would read
  /// from its PNG, as the ImageData it would make of them holds them. That is 24-bit RGB rows padded
  /// to 4 bytes, then the alpha bytes, which are left out when all are 255.
  ///
  /// The PNG encoder writes such an image as 16-bit unpremultiplied samples: each of these floats
  /// clamped to 0..1 of 65535 and rounded half to even (Skia's to_unorm), and Java's PNG reader keeps
  /// the high byte of each. The same steps here, in float32 lanes, give the same bytes without
  /// compressing them, which was most of a read-back's time.
  static Future<Uint8List?> readBackBytes(ui.Image image) async {
    final floatFormat = readBackFloatFormat;
    if (floatFormat == null || !await rendersDeep()) return toBytes(image, ui.ImageByteFormat.png);
    final floats = await toBytes(image, floatFormat);
    if (floats == null) return null;
    final width = image.width, height = image.height;
    final rgb = (width * 3 + 3) ~/ 4 * 4 * height;
    final out = Uint8List(swtRowsHeader + rgb + width * height);
    final opaque = swtRowsOf16BitSamples(
        Float32x4List.view(floats.buffer, floats.offsetInBytes, floats.length ~/ 16), width, out, swtRowsHeader,
        swtRowsHeader + rgb);
    ByteData.sublistView(out)
      ..setUint8(0, swtRows)
      ..setUint32(1, width)
      ..setUint32(5, height)
      ..setUint8(9, opaque ? 1 : 0);
    return opaque ? Uint8List.sublistView(out, 0, swtRowsHeader + rgb) : out;
  }

  /// Writes the high byte of the 16-bit sample of each float of [pixels], [width] to a row: red, green
  /// and blue in rows from [rgbAt] of [out], each padded to 4 bytes, alpha from [alphaAt]. True when
  /// every alpha byte is 255.
  @visibleForTesting
  static bool swtRowsOf16BitSamples(Float32x4List pixels, int width, Uint8List out, int rgbAt, int alphaAt) {
    final zero = Float32x4.zero();
    final top = Float32x4.splat(65535);
    // Added to a float32 in 0..65535, 2^23 leaves its integer part, rounded half to even, in the
    // low bits of the sum.
    final shift = Float32x4.splat(8388608);
    final exponent = Int32x4(0x4B000000, 0x4B000000, 0x4B000000, 0x4B000000);
    final bytesPerLine = (width * 3 + 3) ~/ 4 * 4;
    var alphas = 0xFF;
    var a = alphaAt;
    var i = 0;
    for (var row = rgbAt; i < pixels.length; row += bytesPerLine) {
      var o = row;
      for (final end = i + width; i < end; i++) {
        final scaled = (pixels[i] * top).max(zero).min(top);
        final n = Int32x4.fromFloat32x4Bits(scaled + shift) - exponent;
        out[o] = n.x >> 8;
        out[o + 1] = n.y >> 8;
        out[o + 2] = n.z >> 8;
        final alpha = n.w >> 8;
        out[a++] = alpha;
        alphas &= alpha;
        o += 3;
      }
    }
    return alphas == 0xFF;
  }

  /// [image]'s pixels in [format]; null if the engine cannot produce them.
  static Future<Uint8List?> toBytes(ui.Image image, ui.ImageByteFormat format) async =>
      (await image.toByteData(format: format))?.buffer.asUint8List();

  /// Registers [copy], what [encodeRemoteImage] answered on another page, as the render behind [ref],
  /// for a page that connected after Java's GC drew it there (see RenderCopies.java). A render already
  /// held here is kept: this client drew it.
  static Future<void> restoreRemoteImage(int ref, Uint8List copy) async {
    if (_remoteImageCache.containsKey(ref)) return;
    _restoring.add(ref);
    final header = ByteData.sublistView(copy);
    final pick = [for (var i = 0; i < copy[0]; i++) header.getFloat64(1 + 8 * i)];
    final image = await _decode(Uint8List.sublistView(copy, 1 + 8 * pick.length));
    // Released while it was decoded: nothing names it any more.
    if (!_restoring.remove(ref) || image == null || _remoteImageCache.containsKey(ref)) {
      image?.dispose();
      return;
    }
    _registerRemote(ref, RemoteRender.restored(image, groundPickOf(pick)));
  }

  /// Refs whose restored render is being decoded.
  static final Set<int> _restoring = {};

  static void releaseRemoteImage(int ref) {
    _restoring.remove(ref);
    // This release arrives on a different comm registry than a drawImage() referencing
    // the same ref, so dispatch order isn't guaranteed to match send order even though
    // Java always sends the draw first. Evicting synchronously could beat an in-flight
    // draw's cache lookup, leaving it permanently blank. Defer by one event-loop turn.
    Future(() {
      _remoteImageCache.remove(ref)?.dispose();
    });
  }

  static Widget? buildIconWidget(
    String filename, {
    double? size,
    Color? color,
    bool enabled = true,
    double? disabledOpacity,
  }) {
    // Our icon map is a substitution like the bundled set, so the same flag governs it.
    if (!useEvolveIcons) return null;

    final preserveColors = preserveIconColors;
    final fade = disabledOpacity ?? AppOpacities.disabled;
    final ground = AppColors.getBackgroundColor();
    final cacheKey =
        '$filename-${size ?? 'default'}-${color?.value ?? 'default'}-$enabled-$preserveColors-$fade-'
        '${ground.toARGB32()}';

    if (_iconCache.containsKey(cacheKey)) {
      return _iconCache[cacheKey];
    }

    final iconData = getIconByName(filename);
    if (iconData == null) return null;

    final isFontAwesome =
        (iconData.fontPackage == 'font_awesome_flutter') ||
        (iconData.fontFamily ?? '').toLowerCase().contains('fontawesome');

    final iconSize =
        size ?? (isFontAwesome ? AppSizes.fontAwesomeIcon : AppSizes.icon);
    final tint = color ?? AppColors.getColor(enabled);

    // A font glyph is monochrome, drawn in the icon theme's color unless tinted. Preserved colors
    // keep that color only where it reads on the ground.
    Widget glyph(Color? iconColor) {
      Widget iconWidget = Icon(iconData, size: iconSize, color: iconColor);
      if (isFontAwesome) {
        iconWidget = Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: iconWidget,
        );
      }
      // Fade only when nothing tinted the icon: a disabled tint already carries the state, and
      // applying both leaves this branch's icons washed out next to a replacement's in the same
      // toolbar. Same rule as _buildBinaryImage and _buildReplacementWidget.
      if (iconColor == null || color == null) {
        iconWidget = Opacity(opacity: enabled ? 1.0 : fade, child: iconWidget);
      }
      return iconWidget;
    }

    final Widget iconWidget = preserveColors
        ? Builder(builder: (context) {
            final themed = IconTheme.of(context).color;
            final reads = themed != null && GlyphTone.colorReadsOn(themed, ground);
            return glyph(reads ? null : tint);
          })
        : glyph(tint);

    _iconCache[cacheKey] = iconWidget;
    return iconWidget;
  }

  static Widget? _buildBinaryImage({
    required List<int> data,
    Size? points,
    double? size,
    double? width,
    double? height,
    Color? color,
    bool enabled = true,
    BoxConstraints? constraints,
    double? disabledOpacity,
    bool renderAsIcon = true,
  }) {
    final bytes = asBytes(data);
    final source = _contentKeyOf(data);
    final preserveColors = preserveIconColors;
    final fade = disabledOpacity ?? AppOpacities.disabled;
    // Only a monochrome glyph takes the tint: color artwork would be flattened into a silhouette.
    // Preserved colors still give way to the tint where the glyph would not read on the ground.
    final tone = renderAsIcon
        ? GlyphTone.ofEncoded(bytes, GlyphTintLimits.fallback, points: points)
        : null;
    final tinted = tone != null &&
        (!preserveColors || !tone.readsOn(AppColors.getBackgroundColor()));
    final cacheKey = renderAsIcon
        ? 'icon-$source-${size ?? 'default'}-${color?.value ?? 'default'}-$enabled-$tinted-$fade'
        : 'img-$source-${width ?? 'default'}-${height ?? 'default'}-$enabled-$fade';

    if (_imageCache.containsKey(cacheKey)) {
      return _imageCache[cacheKey];
    }

    try {
      Widget imageWidget;
      final ImageProvider bitmap;

      if (renderAsIcon) {
        // Icon rendering (for toolbars)
        final imageSize = size ?? AppSizes.icon;

        Widget iconContent;

        if (tinted) {
          final imageColor = color ?? AppColors.getColor(enabled);
          iconContent = SizedBox(
            width: imageSize,
            height: imageSize,
            child: ImageIcon(
              bitmap = MemoryImage(tone!.inkStencil(bytes) ?? bytes),
              size: imageSize,
              color: imageColor,
            ),
          );
          if (color == null) {
            iconContent = Opacity(
              opacity: enabled ? 1.0 : fade,
              child: iconContent,
            );
          }
        } else {
          final image = Image.memory(
            bytes,
            width: imageSize,
            height: imageSize,
            fit: BoxFit.contain,
          );
          bitmap = image.image;
          iconContent = SizedBox(width: imageSize, height: imageSize, child: image);
          iconContent = Opacity(
            opacity: enabled ? 1.0 : fade,
            child: iconContent,
          );
        }

        if (constraints != null) {
          imageWidget = ConstrainedBox(
            constraints: constraints,
            child: iconContent,
          );
        } else if (size == null && width == null && height == null) {
          // Toolbar click targets get a minimum box. A caller that passed an
          // explicit box must not: label-like widgets (Label, CLabel, Button,
          // ExpandItem) are sized in Java by *Sizes.java from imageData, so a
          // wider image here is taken out of the text, which then ellipsizes.
          imageWidget = ConstrainedBox(
            constraints: BoxConstraints(
              minWidth: AppSizes.toolbarMinSize,
              minHeight: AppSizes.toolbarMinSize,
            ),
            child: iconContent,
          );
        } else {
          imageWidget = iconContent;
        }
      } else {
        // Real image rendering (for labels)
        final image = Image.memory(
          bytes,
          width: width,
          height: height,
          fit: BoxFit.contain,
          errorBuilder: (context, error, stackTrace) =>
              Icon(Icons.broken_image, size: width ?? height ?? 32),
        );
        bitmap = image.image;
        imageWidget = ConstrainedBox(
          constraints:
              constraints ??
              BoxConstraints(maxWidth: width ?? 64, maxHeight: height ?? 64),
          child: Opacity(opacity: enabled ? 1.0 : fade, child: image),
        );
      }

      _bitmaps[imageWidget] = bitmap;
      _imageCache[cacheKey] = imageWidget;
      return imageWidget;
    } catch (e) {
      print('Error decoding image bytes: $e');
      final fallbackSize = renderAsIcon
          ? (size ?? AppSizes.icon)
          : (width ?? height ?? 32);
      return Icon(Icons.broken_image, size: fallbackSize);
    }
  }

  /// Whether [replacement] is a monochrome SVG that would not read on the theme's ground as drawn,
  /// so it takes the theme tint even where the application's icon colors are preserved.
  static bool svgNeedsTint(Object replacement) {
    if (replacement is! String) return false;
    final tone = GlyphTone.ofSvg(replacement, GlyphTintLimits.fallback.channelTolerance);
    return tone != null && !tone.readsOn(AppColors.getBackgroundColor());
  }

  /// [svg] drawn in [tint] as a srcIn colour filter draws it, the tint put into the picture where
  /// it can be (see [SvgTint]): a filtered picture costs a layer of its own on every frame.
  static Widget tintedSvg(String svg, Color? tint, {double? width, double? height}) {
    final baked = tint == null ? null : SvgTint.loader(svg, tint);
    if (baked != null) return SvgPicture(baked, width: width, height: height, fit: BoxFit.contain);
    return SvgPicture.string(
      svg,
      width: width,
      height: height,
      fit: BoxFit.contain,
      colorFilter: tint != null ? ColorFilter.mode(tint, BlendMode.srcIn) : null,
    );
  }

  /// Helper to build widget from replacement object (SVG string or ui.Image). [ownColors] marks an
  /// already-rendered image, not an icon asset: the theme tint is for icon assets only, so it is
  /// drawn in its own colours, only faded when disabled.
  static Widget? _buildReplacementWidget(
    Object replacement, {
    required String filename,
    double? size,
    double? width,
    double? height,
    Color? color,
    bool enabled = true,
    BoxConstraints? constraints,
    bool renderAsIcon = true,
    double? disabledOpacity,
    bool ownColors = false,
  }) {
    final preserveColors = ownColors || preserveIconColors;
    final Color? effectiveTint = preserveColors && !svgNeedsTint(replacement)
        ? null
        : (color ?? AppColors.getColor(enabled));

    final fade = disabledOpacity ?? AppOpacities.disabled;
    final cacheKey =
        'replacement-$filename-${size ?? width ?? height ?? 'default'}-'
        '${color?.value ?? 'default'}-${effectiveTint?.value ?? 'none'}-'
        '$preserveColors-$enabled-$renderAsIcon-$fade';

    if (_imageCache.containsKey(cacheKey)) {
      return _imageCache[cacheKey];
    }

    Widget? widget;

    if (replacement is String) {
      // SVG replacement
      final svgSize = size ?? width ?? height ?? AppSizes.icon;

      if (renderAsIcon) {
        Widget svgContent = SizedBox(
          width: svgSize,
          height: svgSize,
          child: tintedSvg(replacement, effectiveTint, width: svgSize, height: svgSize),
        );

        if (effectiveTint == null || color == null) {
          svgContent = Opacity(opacity: enabled ? 1.0 : fade, child: svgContent);
        }

        if (constraints != null) {
          widget = ConstrainedBox(constraints: constraints, child: svgContent);
        } else if (size == null && width == null && height == null) {
          widget = ConstrainedBox(
            constraints: BoxConstraints(
              minWidth: AppSizes.toolbarMinSize,
              minHeight: AppSizes.toolbarMinSize,
            ),
            child: svgContent,
          );
        } else {
          widget = svgContent;
        }
      } else {
        Widget svgWidget = tintedSvg(replacement, effectiveTint, width: width, height: height);

        if (effectiveTint == null || color == null) {
          svgWidget = Opacity(opacity: enabled ? 1.0 : fade, child: svgWidget);
        }

        widget = ConstrainedBox(
          constraints:
              constraints ??
              BoxConstraints(maxWidth: width ?? 64, maxHeight: height ?? 64),
          child: svgWidget,
        );
      }
    } else if (replacement is ui.Image) {
      // PNG/JPG replacement - show colors as-is (no color filter)
      final imageSize = size ?? width ?? height ?? AppSizes.icon;

      if (renderAsIcon) {
        Widget imageContent = SizedBox(
          width: imageSize,
          height: imageSize,
          child: effectiveTint != null
              ? ColorFiltered(
                  colorFilter: ColorFilter.mode(effectiveTint, BlendMode.srcIn),
                  child: RawImage(
                    image: replacement,
                    width: imageSize,
                    height: imageSize,
                    fit: BoxFit.contain,
                  ),
                )
              : RawImage(
                  image: replacement,
                  width: imageSize,
                  height: imageSize,
                  fit: BoxFit.contain,
                ),
        );

        if (effectiveTint == null || color == null) {
          imageContent = Opacity(
            opacity: enabled ? 1.0 : fade,
            child: imageContent,
          );
        }

        if (constraints != null) {
          widget = ConstrainedBox(
            constraints: constraints,
            child: imageContent,
          );
        } else if (size == null && width == null && height == null) {
          widget = ConstrainedBox(
            constraints: BoxConstraints(
              minWidth: AppSizes.toolbarMinSize,
              minHeight: AppSizes.toolbarMinSize,
            ),
            child: imageContent,
          );
        } else {
          widget = imageContent;
        }
      } else {
        Widget imageWidget = effectiveTint != null
            ? ColorFiltered(
                colorFilter: ColorFilter.mode(effectiveTint, BlendMode.srcIn),
                child: RawImage(
                  image: replacement,
                  width: width,
                  height: height,
                  fit: BoxFit.contain,
                ),
              )
            : RawImage(
                image: replacement,
                width: width,
                height: height,
                fit: BoxFit.contain,
              );

        if (effectiveTint == null || color == null) {
          imageWidget = Opacity(
            opacity: enabled ? 1.0 : fade,
            child: imageWidget,
          );
        }

        widget = ConstrainedBox(
          constraints:
              constraints ??
              BoxConstraints(maxWidth: width ?? 64, maxHeight: height ?? 64),
          child: imageWidget,
        );
      }
    }

    if (widget != null) {
      _imageCache[cacheKey] = widget;
    }
    return widget;
  }

  /// Async version that supports AssetsManager replacement
  /// Caches Futures to prevent recreation on every rebuild
  static Future<Widget?> buildVImageAsync(
    VImage? image, {
    double? size,
    double? width,
    double? height,
    Color? color,
    bool enabled = true,
    BoxConstraints? constraints,
    bool useBinaryImage = true,
    bool renderAsIcon = true,
    double? disabledOpacity,
  }) {
    if (image == null) {
      return Future.value(null);
    }

    // Generate cache key based on all parameters that affect the result
    final preserveColors = preserveIconColors;
    final cacheKey =
        'future-${stableImageKey(image)}-'
        '${size ?? width ?? height ?? 'default'}-${color?.value ?? 'default'}-'
        '$preserveColors-$useEvolveIcons-$enabled-$renderAsIcon-'
        '${disabledOpacity ?? AppOpacities.disabled}-'
        '${AppColors.getBackgroundColor().toARGB32()}';

    // Return cached Future if it exists
    if (_futureCache.containsKey(cacheKey)) {
      return _futureCache[cacheKey]!;
    }

    // Create and cache the Future
    final future = _buildVImageAsyncImpl(
      image,
      size: size,
      width: width,
      height: height,
      color: color,
      enabled: enabled,
      constraints: constraints,
      useBinaryImage: useBinaryImage,
      renderAsIcon: renderAsIcon,
      disabledOpacity: disabledOpacity,
    );

    _futureCache[cacheKey] = future;
    future.then((widget) {
      if (widget != null) _resolvedRenders[future] = widget;
    });
    if (image.remoteRef != null) {
      // A render that never arrived is retried on the next build instead of staying blank.
      future.then((widget) {
        if (widget == null) _futureCache.remove(cacheKey);
      });
    }
    return future;
  }

  /// Completes once [bitmap] is decoded into the image cache. An `Image` handed a new provider
  /// paints nothing until its bytes decode, so a render resolved only after that is drawn with its
  /// pixels on the frame it replaces the previous one.
  static Future<void> _decoded(ImageProvider bitmap) {
    final done = Completer<void>();
    final stream = bitmap.resolve(ImageConfiguration.empty);
    late final ImageStreamListener listener;
    void finish() {
      if (done.isCompleted) return;
      done.complete();
      // Held until the frame that shows the render has subscribed, as precacheImage does.
      SchedulerBinding.instance.addPostFrameCallback((_) => stream.removeListener(listener));
    }

    listener = ImageStreamListener(
      (info, _) {
        info.dispose();
        finish();
      },
      onError: (_, _) => finish(),
    );
    stream.addListener(listener);
    return done.future;
  }

  /// Internal implementation that actually loads the image
  static Future<Widget?> _buildVImageAsyncImpl(
    VImage image, {
    double? size,
    double? width,
    double? height,
    Color? color,
    required bool enabled,
    BoxConstraints? constraints,
    required bool useBinaryImage,
    required bool renderAsIcon,
    double? disabledOpacity,
  }) async {
    // SVG content loaded by Java (no filesystem access needed)
    if (image.svgContent?.isNotEmpty ?? false) {
      return _buildReplacementWidget(
        image.svgContent!,
        filename: image.svgContent!,
        size: size,
        width: width,
        height: height,
        color: color,
        enabled: enabled,
        constraints: constraints,
        renderAsIcon: renderAsIcon,
        disabledOpacity: disabledOpacity,
      );
    }

    final name = _replaceableName(image);
    // A gray or disabled copy of a named icon: its replacement is drawn as a disabled icon is.
    final nameEnabled = enabled && !_isDimmed(image);

    // Try AssetsManager replacement first (if filename exists)
    if (name != null) {
      try {
        final replacement = await loadReplacementFor(image);
        if (replacement != null) {
          return _buildReplacementWidget(
            replacement,
            filename: name,
            size: size,
            width: width,
            height: height,
            color: color,
            enabled: nameEnabled,
            constraints: constraints,
            renderAsIcon: renderAsIcon,
            disabledOpacity: disabledOpacity,
          );
        }
      } catch (e) {
        // Silently ignore AssetsManager errors
      }
    }

    // Try icon filename (from iconMap)
    if (name != null && isIconSized(image)) {
      final iconWidget = buildIconWidget(
        name,
        size: size ?? width ?? height,
        color: color,
        enabled: nameEnabled,
        disabledOpacity: disabledOpacity,
      );
      if (iconWidget != null) {
        return iconWidget;
      }
    }

    // Try binary image data (encoded PNG/JPG bytes sent from Java)
    if (useBinaryImage && image.imageData?.data != null) {
      final widget = _buildBinaryImage(
        data: image.imageData!.data!,
        points: logicalSize(image),
        size: size,
        width: width,
        height: height,
        color: color,
        enabled: enabled,
        constraints: constraints,
        renderAsIcon: renderAsIcon,
        disabledOpacity: disabledOpacity,
      );
      final bitmap = widget == null ? null : _bitmaps[widget];
      if (bitmap != null) await _decoded(bitmap);
      return widget;
    }

    // Drawn with a GC: the render stayed here and Java sent only its ref, no pixels.
    final ref = image.remoteRef;
    if (ref != null) {
      final render = await _awaitRemoteRender(ref);
      if (render == null) return null;
      // A clone, so the widget keeps a valid handle when the ref's render is released.
      return _buildReplacementWidget(
        (await render.rasterise()).clone(),
        filename: 'remote-$ref',
        size: size,
        width: width,
        height: height,
        color: color,
        enabled: enabled,
        constraints: constraints,
        renderAsIcon: renderAsIcon,
        disabledOpacity: disabledOpacity,
        ownColors: true,
      );
    }

    return null;
  }

  /// Synchronous version (backwards compatibility) - without AssetsManager support
  static Widget? buildVImage(
    VImage? image, {
    double? size,
    double? width,
    double? height,
    Color? color,
    bool enabled = true,
    BoxConstraints? constraints,
    bool useBinaryImage = true,
    bool renderAsIcon = true,
    double? disabledOpacity,
  }) {
    if (image == null) return null;

    // SVG content loaded by Java (no filesystem access needed)
    if (image.svgContent?.isNotEmpty ?? false) {
      return _buildReplacementWidget(
        image.svgContent!,
        filename: image.svgContent!,
        size: size,
        width: width,
        height: height,
        color: color,
        enabled: enabled,
        constraints: constraints,
        renderAsIcon: renderAsIcon,
        disabledOpacity: disabledOpacity,
      );
    }

    final name = _replaceableName(image);
    if (name != null) {
      final filename = name;
      final dimmed = _isDimmed(image);
      final nameEnabled = enabled && !dimmed;

      // Same precedence as the async path: a resolved replacement wins, then our icon map, then
      // the application's own bytes. loadReplacement is always consulted so an assets_path
      // override applies even with disable_evolve_icons on; the flag gates what it falls back to.
      final iconSized = isIconSized(image);
      Widget? syncFallback = iconSized
          ? buildIconWidget(
              filename,
              size: size ?? width ?? height,
              color: color,
              enabled: nameEnabled,
              disabledOpacity: disabledOpacity,
            )
          : null;
      if (syncFallback == null && useBinaryImage && image.imageData?.data != null) {
        syncFallback = _buildBinaryImage(
          data: image.imageData!.data!,
          points: logicalSize(image),
          size: size, width: width, height: height,
          color: color, enabled: enabled,
          constraints: constraints, renderAsIcon: renderAsIcon,
        );
      }

      final fallback = syncFallback ?? const SizedBox.shrink();
      // Keyed by file and size class: a FutureBuilder keeps the previous future's data while a new
      // one resolves, and that drawing would show for an image that resolves to other artwork.
      return FutureBuilder<Object?>(
        key: ValueKey((filename, iconSized)),
        future: loadReplacementFor(image),
        builder: (context, snapshot) {
          final data = snapshot.data;
          if (data != null) {
            return _buildReplacementWidget(
              data,
              filename: filename,
              size: size, width: width, height: height,
              color: color, enabled: nameEnabled,
              constraints: constraints, renderAsIcon: renderAsIcon,
            ) ?? fallback;
          }
          return fallback;
        },
      );
    }

    if (useBinaryImage && image.imageData?.data != null) {
      return _buildBinaryImage(
        data: image.imageData!.data!,
        points: logicalSize(image),
        size: size, width: width, height: height,
        color: color, enabled: enabled,
        constraints: constraints, renderAsIcon: renderAsIcon,
      );
    }

    // Drawn with a GC: Java sends only the ref, and the render it names may land after this build.
    if (image.remoteRef != null) {
      final render = buildVImageAsync(
        image,
        size: size, width: width, height: height,
        color: color, enabled: enabled,
        constraints: constraints, useBinaryImage: useBinaryImage,
        renderAsIcon: renderAsIcon, disabledOpacity: disabledOpacity,
      );
      return FutureBuilder<Widget?>(
        future: render,
        initialData: resolvedRender(render),
        builder: (context, snapshot) => snapshot.data ?? const SizedBox.shrink(),
      );
    }

    return null;
  }

  /// The name [image] is looked up by in the pack and the icon map: its filename, else, for a gray
  /// or disabled copy, the name of the icon it was made from.
  static String? _replaceableName(VImage image) {
    if (image.filename?.isNotEmpty ?? false) return image.filename;
    if (_isDimmed(image)) return image.dimmedFilename;
    return null;
  }

  static bool _isDimmed(VImage image) =>
      !(image.filename?.isNotEmpty ?? false) && (image.dimmedFilename?.isNotEmpty ?? false);

  /// The size [image] is laid out at, in points: the size the application made it when its buffer
  /// holds more pixels than that (one drawn with a GC at a UI zoom above 100), else its own width
  /// and height (its pixels' over the zoom they were loaded at), else its pixel data's. Null when
  /// it carries none.
  static Size? logicalSize(VImage? image) {
    int? positive(int? v) => v != null && v > 0 ? v : null;
    final width = positive(image?.logicalWidth) ??
        positive(image?.width) ??
        positive(image?.imageData?.width);
    final height = positive(image?.logicalHeight) ??
        positive(image?.height) ??
        positive(image?.imageData?.height);
    return width == null || height == null ? null : Size(width.toDouble(), height.toDouble());
  }

  /// Largest side, in points, of an image Evolve's own artwork stands in for. Its icons are drawn for
  /// toolbar, menu and tree sizes; a larger image under the same name is other artwork (a wizard's
  /// 75x66 banner is `new_wiz` like the 16 px toolbar icon) and keeps its own.
  static const int iconSizedMax = 32;

  /// Whether [image] is icon-sized, so Evolve's artwork may stand in for it. An image whose size
  /// is not known is taken as an icon, as before sizes were considered.
  static bool isIconSized(VImage image) {
    final size = logicalSize(image);
    return size == null || size.longestSide <= iconSizedMax;
  }

  /// The artwork that stands in for [image] by its name ([AssetsManager.loadReplacement]):
  /// Evolve's bundled set only when the image is icon-sized. Null for an image with no name.
  static Future<Object?> loadReplacementFor(VImage image) {
    final name = _replaceableName(image);
    if (name == null) return Future.value(null);
    return AssetsManager.loadReplacement(name, allowBundled: isIconSized(image));
  }

  /// Returns a stable string key for a VImage suitable for use as a widget key.
  /// Replaced images have filename=null (Java clears it), so we derive a stable
  /// key from the content instead of the object reference (which changes each rebuild).
  static String stableImageKey(VImage? image) {
    if (image == null) return 'no-image';
    final data = image.imageData?.data;
    if (image.filename?.isNotEmpty ?? false) {
      // With its pixels: a file's image has others at another UI zoom.
      return data == null || data.isEmpty ? image.filename! : '${image.filename}-${_contentKeyOf(data)}';
    }
    if (image.svgContent?.isNotEmpty ?? false) {
      return 'svg-${image.svgContent!.hashCode}';
    }
    // The same gray pixels without the name are drawn as pixels, so the name is part of the key.
    if (_isDimmed(image)) {
      return 'dimmed-${image.dimmedFilename}-${stableImageKey(VImage()..imageData = image.imageData)}';
    }
    if (data != null && data.isNotEmpty) return _contentKeyOf(data);
    final ref = image.remoteRef;
    // The variant is part of the key: a render is shown in the colours painted now.
    if (ref != null) return 'remote-$ref-${appColorsInverted ? 'inverted' : 'app'}';
    return 'no-image';
  }

  /// [GlyphTone.contentKey] of [data], worked out once for as long as [data] is held.
  static String _contentKeyOf(List<int> data) =>
      _contentKeys[data] ??= GlyphTone.contentKey(asBytes(data));

  // Cache management
  static void clearCache() {
    _iconCache.clear();
    _imageCache.clear();
    _futureCache.clear();
    _backgroundImageCache.clear();
    _replacedByName.clear();
    _replacedByNamePending.clear();
    RemoteRender.clearKeptRasters();
  }

  static Map<String, int> getCacheStats() => {
    'iconCache': _iconCache.length,
    'imageCache': _imageCache.length,
    'futureCache': _futureCache.length,
  };

  // Byte array utilities
  static List<int>? parseByteArray(dynamic value) {
    if (value == null) return null;

    if (value is String) {
      try {
        return base64Decode(value);
      } catch (e) {
        return null;
      }
    }

    if (value is List) {
      return value.map((e) => (e as num).toInt()).toList();
    }

    return null;
  }

  static String? serializeByteArray(List<int>? value) {
    if (value == null) return null;
    return base64Encode(asBytes(value));
  }

  /// [data] as bytes, copied only when it is not bytes already.
  static Uint8List asBytes(List<int> data) => data is Uint8List ? data : Uint8List.fromList(data);

  static Future<ui.Image?> decodeVImageToUIImage(VImage? image) async {
    final remoteRef = image?.remoteRef;
    if (remoteRef != null) {
      final cached = _remoteImageCache[remoteRef];
      // clone() so one reader's dispose() does not invalidate other readers of the cached image.
      if (cached != null) return (await cached.rasterise()).clone();
      print('No cached render for remoteRef $remoteRef; falling back to decode');
    }

    if (image?.imageData?.data == null) {
      return null;
    }

    final Object data = image!.imageData!.data!;
    if (data is String) return _decode(data);
    // A clone: callers dispose what they are given, and the decoded original serves the next draw.
    final decoded = await (_decodedFrom[data] ??= _decode(data).then((image) {
      if (image != null) _decodedImages[data] = image;
      return image;
    }));
    return decoded?.clone();
  }

  /// [decodeVImageToUIImage] for an image that is a control's background: one the application painted
  /// is moved as [appGround] moves a colour. One it loaded keeps its pixels.
  static Future<ui.Image?> decodeGroundImage(VImage image) async {
    final render = _remoteImageCache[image.remoteRef];
    if (render == null || (!appGroundsMoved && render.groundPick == null)) {
      return decodeVImageToUIImage(image);
    }
    return (await render.rasteriseGround()).clone();
  }

  /// The colour in the middle of [image] as [decodeGroundImage] shows it, or null for an image the
  /// application loaded.
  static Future<Color?> groundColorOf(VImage image) async {
    if (!_remoteImageCache.containsKey(image.remoteRef)) return null;
    final shown = await decodeGroundImage(image);
    if (shown == null) return null;
    final bytes = await shown.toByteData(format: ui.ImageByteFormat.rawStraightRgba);
    final at = (shown.height ~/ 2 * shown.width + shown.width ~/ 2) * 4;
    shown.dispose();
    return bytes == null || bytes.getUint8(at + 3) == 0
        ? null
        : Color.fromARGB(
            255, bytes.getUint8(at), bytes.getUint8(at + 1), bytes.getUint8(at + 2));
  }

  /// What [decodeVImageToUIImage] has already decoded from [data], or null; the caller disposes
  /// what it is given, so it is given a clone.
  static ui.Image? decodedNow(Object data) => _decodedImages[data]?.clone();

  /// Decoded images by the bytes they were decoded from, so an image drawn again is not decoded
  /// again. Held for as long as those bytes are, which is as long as the image is.
  static final Expando<Future<ui.Image?>> _decodedFrom = Expando();

  /// The images of [_decodedFrom] once decoded, for a draw that need not wait for them.
  static final Expando<ui.Image> _decodedImages = Expando();

  static Future<ui.Image?> _decode(Object data) async {
    try {
      final bytes = data is String ? base64Decode(data) : asBytes(data as List<int>);
      final codec = await ui.instantiateImageCodec(bytes);
      final frame = await codec.getNextFrame();
      return frame.image;
    } catch (e) {
      print('Error decoding VImage to ui.Image: $e');
      return null;
    }
  }
}

/// A GC render kept as a picture, rasterised at most once and only when its pixels are read.
class RemoteRender {
  RemoteRender(this.picture, this.width, this.height, [this.depth = 0, this.contentKey = 0])
      : inverted = appColorsInverted,
        groundPick = appGroundPick;

  RemoteRender.ofImage(ui.Image image) : this._ofImage(image, appColorsInverted, appGroundPick);

  /// A render another page drew under [groundPick], from the pixels Java read there, which are in the
  /// application's own colours.
  RemoteRender.restored(ui.Image image, Object? groundPick) : this._ofImage(image, false, groundPick);

  RemoteRender._ofImage(ui.Image image, this.inverted, this.groundPick)
      : picture = null,
        width = image.width,
        height = image.height,
        depth = 0,
        contentKey = 0,
        _raster = image;

  final ui.Picture? picture;
  final int width, height;

  /// How many earlier renders [picture] draws inside itself as its base.
  final int depth;

  /// What Java names this render's content by, 0 when unnamed: renders with the same key draw the
  /// same pixels, so the pixels made of one serve the next ([_rastersByContent]).
  final int contentKey;
  ui.Image? _raster;

  /// Whether the application's colours were remapped ([appColorsInverted]) when this was painted.
  final bool inverted;

  /// The pick this was drawn under ([appGroundPick]).
  final Object? groundPick;

  /// Whether this was painted in other colours than the variant painted now, so drawing it needs
  /// [rasterise]'s converted pixels rather than [picture] or [rasteriseSync].
  bool get stale => inverted != appColorsInverted;

  /// [_raster] moved to the variant [_convertedInverted] names, made once per variant.
  Future<ui.Image>? _converted;
  bool? _convertedInverted;

  /// The named pixels [_raster] is, when it was taken from [_rastersByContent] rather than made here.
  _KeptRaster? _kept;

  bool get hasPixels => _raster != null;

  /// The pixels in the colours of the variant [inverted] names, by default the one painted now: a
  /// render painted before the light/dark button switched it is converted, as its colours would
  /// have been had it been painted after ([convertAppPixels]).
  Future<ui.Image> rasterise({bool? inverted}) {
    final target = inverted ?? appColorsInverted;
    final raster = rasteriseSync();
    if (target == this.inverted) return Future.value(raster);
    if (_convertedInverted != target || _converted == null) {
      final previous = _converted;
      _convertedInverted = target;
      _converted = _convert(raster, target);
      previous?.then((image) => image.dispose());
    }
    return _converted!;
  }

  Future<ui.Image> _convert(ui.Image raster, bool target) async =>
      await _withPixels(raster,
          (pixels) => convertAppPixels(pixels, recordedInverted: inverted, targetInverted: target)) ??
      raster.clone();

  /// The pixels as a control's background is painted now ([moveGroundPixels]), or null when they are
  /// no ground to move; made once per [appColorState].
  Future<ui.Image?>? _ground;
  Object? _groundState;

  Future<ui.Image> rasteriseGround() async {
    if (_ground == null || _groundState != appColorState) {
      final previous = _ground;
      _groundState = appColorState;
      _ground = rasterise(inverted: false).then((raster) =>
          _withPixels(raster, (pixels) => moveGroundPixels(pixels, raster.width, groundPick)));
      previous?.then((image) => image?.dispose());
    }
    return await _ground! ?? await rasterise();
  }

  /// A new image of [raster]'s premultiplied pixels after [change], or null when it changes none.
  static Future<ui.Image?> _withPixels(ui.Image raster, bool Function(Uint8List) change) async {
    final bytes = await raster.toByteData(format: ui.ImageByteFormat.rawRgba);
    if (bytes == null) return null;
    final pixels = bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes);
    if (!change(pixels)) return null;
    final done = Completer<ui.Image>();
    ui.decodeImageFromPixels(pixels, raster.width, raster.height, ui.PixelFormat.rgba8888, done.complete);
    return done.future;
  }

  /// Uses [ui.Picture.toImageSync], which CanvasKit reads back from the GPU, so a render named like
  /// one already rasterised takes that one's pixels instead.
  ui.Image rasteriseSync() {
    final made = _raster;
    if (made != null) return made;
    final key = contentKey == 0 ? null : (contentKey, width, height, inverted);
    if (key == null) {
      if (WireStats.on) WireStats.rendersRasterised++;
      return _raster = picture!.toImageSync(width, height);
    }
    var kept = _rastersByContent.remove(key);
    if (kept != null) {
      if (WireStats.on) WireStats.rendersReused++;
    } else {
      if (WireStats.on) WireStats.rendersRasterised++;
      kept = _KeptRaster(picture!.toImageSync(width, height));
    }
    // In as the most recently used.
    _keep(key, kept);
    kept.users++;
    _kept = kept;
    // The kept image itself, not a clone of it: on the web renderers, disposing a render's clone of
    // a kept toImageSync image blanked the images the other renders draw.
    return _raster = kept.image;
  }

  /// Pixels of named renders, by name and size, least recently used first. Java names only small
  /// images, so the few kept here hold little.
  static final Map<(int, int, int, bool), _KeptRaster> _rastersByContent = {};
  static const int _maxKeptRasters = 64;

  static void _keep((int, int, int, bool) key, _KeptRaster kept) {
    _rastersByContent[key] = kept;
    while (_rastersByContent.length > _maxKeptRasters) {
      _rastersByContent.remove(_rastersByContent.keys.first)!.drop();
    }
  }

  /// Drops the kept pixels of named renders; renders still drawing them keep them until disposed.
  static void clearKeptRasters() {
    for (final kept in _rastersByContent.values) {
      kept.drop();
    }
    _rastersByContent.clear();
  }

  /// How many named renders' pixels are kept, for tests.
  @visibleForTesting
  static int get keptRasters => _rastersByContent.length;

  void dispose() {
    _converted?.then((image) => image.dispose());
    _converted = null;
    _ground?.then((image) => image?.dispose());
    _ground = null;
    final raster = _raster;
    final kept = _kept;
    _raster = null;
    _kept = null;
    if (kept != null) {
      kept.release();
      return;
    }
    // After the frame, not now: on the web renderers, disposing an image made by toImageSync while
    // another is being rasterised in the same frame corrupts that one.
    if (raster != null) WidgetsBinding.instance.endOfFrame.then((_) => raster.dispose());
    // The picture is not disposed: committed display lists may still draw it, and it cannot be
    // cloned. The engine reclaims it once unreferenced.
  }
}

/// A named render's pixels, shared by every render with that name. Disposed once nothing draws them
/// and [RemoteRender._rastersByContent] does not hold them, whichever comes last.
class _KeptRaster {
  _KeptRaster(this.image);

  final ui.Image image;

  /// How many renders draw [image].
  int users = 0;
  bool _dropped = false;

  /// Stops keeping it for later renders.
  void drop() {
    _dropped = true;
    _disposeIfUnused();
  }

  /// One render stops drawing it.
  void release() {
    users--;
    _disposeIfUnused();
  }

  void _disposeIfUnused() {
    if (!_dropped || users > 0) return;
    // After the frame, as in [RemoteRender.dispose].
    WidgetsBinding.instance.endOfFrame.then((_) => image.dispose());
  }
}
