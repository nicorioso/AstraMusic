import 'dart:convert';
import 'dart:io';

import 'package:astramusic/core/theme/astra_palette.dart';
import 'package:astramusic/core/theme/astra_palette_controller.dart';
import 'package:astramusic/core/theme/astra_theme_catalog.dart';
import 'package:astramusic/core/theme/contrast.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final preset in builtInThemes) {
    test('${preset.name} conserva contraste AA en texto y controles', () {
      final colors = preset.colors;
      expect(paletteContrastWarnings(colors), isEmpty);
      expect(
        contrastRatio(colors.textMuted, colors.surfaceHover),
        greaterThanOrEqualTo(4.5),
      );
      expect(
        contrastRatio(colors.accent, colors.surfaceHover),
        greaterThanOrEqualTo(4.5),
      );
      expect(
        contrastRatio(colors.onAccent, colors.accentHover),
        greaterThanOrEqualTo(4.5),
      );
      if (preset != gargantuaTheme) {
        expect(
          contrastRatio(colors.divider, colors.surfaceRaised),
          greaterThanOrEqualTo(3),
        );
      }
    });
  }

  test('migra la paleta activa de ASTRA-013 una sola vez', () async {
    final directory = Directory.systemTemp.createTempSync('astra-legacy-');
    addTearDown(() => directory.deleteSync(recursive: true));
    final file = File('${directory.path}/astra-palette.json');
    final colors = builtInThemes[1].colors.copyWith(
      accent: const Color(0xFF204866),
    );
    final legacy = {
      for (final role in PaletteRole.values)
        role.name: paletteHex(role.colorOf(colors)),
    };
    file.writeAsStringSync(jsonEncode(legacy));

    Future<void> verify() async {
      final container = ProviderContainer(
        overrides: [
          paletteDirectoryProvider.overrideWithValue(() async => directory),
        ],
      );
      try {
        await container.read(astraThemesProvider.notifier).restore();
        final catalog = container.read(astraThemesProvider);
        expect(catalog.active, same(catalog.custom.single));
        expect(catalog.active.name, 'Mi paleta');
        for (final role in PaletteRole.values) {
          expect(role.colorOf(catalog.colors), role.colorOf(colors));
        }
      } finally {
        container.dispose();
      }
    }

    await verify();
    final migrated = file.readAsStringSync();
    expect(jsonDecode(migrated)['version'], 1);
    await verify();
    expect(file.readAsStringSync(), migrated);
  });
}
