import 'package:astramusic/core/theme/astra_colors.dart';
import 'package:astramusic/core/theme/contrast.dart';
import 'package:flutter/material.dart';

enum PaletteRole {
  background('Fondo'),
  surface('Superficie'),
  raisedSurface('Superficie elevada'),
  text('Texto principal'),
  mutedText('Texto secundario'),
  accent('Acento'),
  border('Bordes');

  const PaletteRole(this.label);
  final String label;

  Color colorOf(AstraColors colors) => switch (this) {
    background => colors.voidColor,
    surface => colors.surface,
    raisedSurface => colors.surfaceRaised,
    text => colors.text,
    mutedText => colors.textMuted,
    accent => colors.accent,
    border => colors.divider,
  };

  AstraColors apply(AstraColors colors, Color color) => switch (this) {
    background => colors.copyWith(voidColor: color),
    surface => colors.copyWith(surface: color),
    raisedSurface => colors.copyWith(surfaceRaised: color),
    text => colors.copyWith(text: color),
    mutedText => colors.copyWith(textMuted: color),
    accent => colors.copyWith(accent: color),
    border => colors.copyWith(divider: color),
  };
}

Color? parsePaletteHex(String value) {
  if (value.length != 7 || !RegExp(r'^#[0-9a-fA-F]{6}$').hasMatch(value)) {
    return null;
  }
  return Color(0xFF000000 | int.parse(value.substring(1), radix: 16));
}

String paletteHex(Color color) =>
    '#${(color.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}';

AstraColors derivePalette(AstraColors colors) {
  const original = AstraColors.gargantua;
  if (PaletteRole.values.every(
    (role) => role.colorOf(colors) == role.colorOf(original),
  )) {
    return original;
  }

  final accent = colors.accent;
  final onAccent =
      contrastRatio(accent, Colors.black) >= contrastRatio(accent, Colors.white)
      ? Colors.black
      : Colors.white;
  return colors.copyWith(
    surfaceHover: Color.lerp(colors.surfaceRaised, accent, 0.13),
    accentHover: Color.lerp(
      accent,
      onAccent == Colors.black ? Colors.white : Colors.black,
      0.15,
    ),
    onAccent: onAccent,
    textDisabled: Color.lerp(colors.surface, colors.textMuted, 0.55),
    gradientTop: accent.withValues(alpha: 0.15),
    ember: Color.lerp(accent, colors.surface, 0.35),
    photon: colors.text,
  );
}

List<String> paletteContrastWarnings(AstraColors colors) {
  final backgrounds = [
    colors.voidColor,
    colors.surface,
    colors.surfaceRaised,
    colors.surfaceHover,
    Color.alphaBlend(colors.gradientTop, colors.surface),
    Color.alphaBlend(colors.gradientTop, colors.voidColor),
  ];
  return [
    if (backgrounds.any((color) => contrastRatio(colors.text, color) < 4.5))
      'Texto principal sobre fondo o superficies',
    if (backgrounds.any(
      (color) => contrastRatio(colors.textMuted, color) < 4.5,
    ))
      'Texto secundario sobre fondo o superficies',
    if (backgrounds.any((color) => contrastRatio(colors.accent, color) < 4.5))
      'Texto de botones y controles en acento',
    if (contrastRatio(colors.onAccent, colors.accent) < 4.5 ||
        contrastRatio(colors.onAccent, colors.accentHover) < 4.5)
      'Texto sobre botones rellenos',
  ];
}
