import 'package:astramusic/core/theme/astra_colors.dart';
import 'package:astramusic/core/theme/astra_palette.dart';
import 'package:flutter/material.dart';

class AstraThemeEntry {
  const AstraThemeEntry(this.id, this.name, this.colors);

  final String id;
  final String name;
  final AstraColors colors;
}

const gargantuaTheme = AstraThemeEntry(
  'gargantua',
  'Gargantua',
  AstraColors.gargantua,
);

final builtInThemes = List<AstraThemeEntry>.unmodifiable([
  gargantuaTheme,
  _preset(
    'orbita',
    'Órbita',
    background: 0x0B1220,
    surface: 0x152238,
    accent: 0x69CBFF,
    raised: 0x1D2E49,
    text: 0xEDF5FF,
    muted: 0xB4C7DE,
    border: 0x7896BB,
  ),
  _preset(
    'nebulosa',
    'Nebulosa',
    background: 0x140D1D,
    surface: 0x241731,
    accent: 0xC9A2FF,
    raised: 0x312043,
    text: 0xF8F0FF,
    muted: 0xD5C1E5,
    border: 0xA58BB9,
  ),
  _preset(
    'aurora',
    'Aurora',
    background: 0x0B1714,
    surface: 0x142823,
    accent: 0x6EE7B7,
    raised: 0x1B352D,
    text: 0xEAFBF5,
    muted: 0xB3D6C9,
    border: 0x75A793,
  ),
]);

AstraThemeEntry _preset(
  String id,
  String name, {
  required int background,
  required int surface,
  required int accent,
  required int raised,
  required int text,
  required int muted,
  required int border,
}) {
  Color opaque(int rgb) => Color(0xFF000000 | rgb);
  return AstraThemeEntry(
    id,
    name,
    derivePalette(
      AstraColors.gargantua.copyWith(
        voidColor: opaque(background),
        surface: opaque(surface),
        accent: opaque(accent),
        surfaceRaised: opaque(raised),
        text: opaque(text),
        textMuted: opaque(muted),
        divider: opaque(border),
      ),
    ),
  );
}

class AstraThemeCatalog {
  const AstraThemeCatalog({
    this.activeId = 'gargantua',
    this.custom = const [],
    this.preview,
  });

  final String activeId;
  final List<AstraThemeEntry> custom;
  final AstraColors? preview;

  AstraThemeEntry get active => [
    ...builtInThemes,
    ...custom,
  ].firstWhere((theme) => theme.id == activeId, orElse: () => gargantuaTheme);

  AstraColors get colors => preview ?? active.colors;

  bool containsName(String name, {String? exceptId}) =>
      [...builtInThemes, ...custom].any(
        (theme) =>
            theme.id != exceptId &&
            theme.name.toLowerCase() == name.toLowerCase(),
      );
}
