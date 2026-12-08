import 'dart:collection';
import 'dart:io';

import 'package:astramusic/core/platform/artwork_provider.dart';
import 'package:astramusic/core/theme/astra_colors.dart';
import 'package:astramusic/core/theme/contrast.dart';
import 'package:astramusic/core/widgets/astra_background.dart';
import 'package:astramusic/features/library/domain/track.dart';
import 'package:astramusic/features/library/presentation/library_providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

const minimumDynamicColorContrast = 4.5;
const maximumDynamicColorLightness = 0.2;

Color? darkAccessibleArtworkColor(Color? source, {required Color foreground}) =>
    source == null ? null : _accessibleColor(_darken(source), foreground);

Color _darken(Color source) {
  final hsl = HSLColor.fromColor(source);
  return hsl
      .withLightness(hsl.lightness.clamp(0.0, maximumDynamicColorLightness))
      .toColor();
}

Color? _accessibleColor(Color? background, Color foreground) =>
    background != null &&
        contrastRatio(foreground, background) >= minimumDynamicColorContrast
    ? background
    : null;

final dynamicArtworkColorCacheProvider = Provider<DynamicArtworkColorCache>(
  (ref) => DynamicArtworkColorCache(ref.watch(artworkProviderProvider)),
);

final class DynamicArtworkColorCache {
  DynamicArtworkColorCache(this._artworkProvider, {this.capacity = 48});

  final ArtworkProvider _artworkProvider;
  final int capacity;
  final LinkedHashMap<String, Future<Color?>> _colors = LinkedHashMap();

  Future<Color?> colorFor(Track track, {required Color foreground}) =>
      _backgroundFor(track)
          .then((background) => _accessibleColor(background, foreground));

  Future<Color?> _backgroundFor(Track track) {
    final key = artworkCacheKey(
      artist: track.artist,
      album: track.album,
      uri: track.uri,
    );
    return _colorFor(key, () => _extract(track));
  }

  Future<Color?> colorForImage(String imagePath, {required Color foreground}) =>
      _backgroundForImage(imagePath)
          .then((background) => _accessibleColor(background, foreground));

  Future<Color?> _backgroundForImage(String imagePath) {
    final key = 'file:$imagePath';
    return _colorFor(key, () => _extractFile(imagePath));
  }

  Future<Color?> _colorFor(String key, Future<Color?> Function() load) {
    final cached = _colors.remove(key);
    if (cached != null) {
      _colors[key] = cached;
      return cached;
    }
    final result = load();
    _colors[key] = result;
    while (_colors.length > capacity) {
      _colors.remove(_colors.keys.first);
    }
    return result;
  }

  Future<Color?> _extract(Track track) async {
    try {
      final path = await _artworkProvider.artworkFor(
        track,
        size: artworkThumbnailBucket(ArtworkUsage.dynamicColor),
      );
      if (path == null) return null;
      return await _extractFile(path);
    } on Object {
      return null;
    }
  }

  Future<Color?> _extractFile(String path) async {
    try {
      final file = File(path);
      if (!await file.exists()) return null;
      final scheme = await ColorScheme.fromImageProvider(
        provider: FileImage(file),
        brightness: Brightness.dark,
      );
      return _darken(scheme.primaryContainer);
    } on Object {
      return null;
    }
  }
}

typedef DynamicArtworkColorWidgetBuilder = Widget Function(
  BuildContext context,
  Color? color,
);

class DynamicArtworkColorBuilder extends ConsumerStatefulWidget {
  const DynamicArtworkColorBuilder({
    required this.track,
    required this.builder,
    this.imagePath,
    super.key,
  });

  final Track? track;
  final String? imagePath;
  final DynamicArtworkColorWidgetBuilder builder;

  @override
  ConsumerState<DynamicArtworkColorBuilder> createState() =>
      _DynamicArtworkColorBuilderState();
}

class _DynamicArtworkColorBuilderState
    extends ConsumerState<DynamicArtworkColorBuilder> {
  late Future<Color?> _future;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(DynamicArtworkColorBuilder oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_identity(oldWidget.track, oldWidget.imagePath) !=
        _identity(widget.track, widget.imagePath)) {
      _load();
    }
  }

  void _load() {
    final track = widget.track;
    final cache = ref.read(dynamicArtworkColorCacheProvider);
    final imagePath = widget.imagePath;
    _future = imagePath != null && imagePath.isNotEmpty
        ? cache._backgroundForImage(imagePath)
        : track == null
        ? Future<Color?>.value()
        : cache._backgroundFor(track);
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<Color?>(
    future: _future,
    builder: (context, snapshot) {
      final colors = context.astraColors;
      final background = snapshot.connectionState == ConnectionState.done
          ? snapshot.data
          : null;
      final readable = _accessibleColor(background, colors.text);
      return widget.builder(
        context,
        _accessibleColor(readable, colors.textMuted),
      );
    },
  );
}

String? _identity(Track? track, String? imagePath) =>
    imagePath != null && imagePath.isNotEmpty
    ? 'file:$imagePath'
    : track == null
    ? null
    : artworkCacheKey(artist: track.artist, album: track.album, uri: track.uri);

class DynamicArtworkBackground extends StatelessWidget {
  const DynamicArtworkBackground({
    required this.track,
    required this.child,
    super.key,
  });

  final Track? track;
  final Widget child;

  @override
  Widget build(BuildContext context) => DynamicArtworkColorBuilder(
    track: track,
    builder: (context, color) {
      if (color == null) return AstraBackground(child: child);
      return ColoredBox(
        key: const Key('dynamic-artwork-background'),
        color: context.astraColors.voidColor,
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [color, context.astraColors.voidColor],
            ),
          ),
          child: child,
        ),
      );
    },
  );
}
