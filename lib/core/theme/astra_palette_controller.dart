import 'dart:convert';
import 'dart:io';

import 'package:astramusic/core/theme/astra_colors.dart';
import 'package:astramusic/core/theme/astra_palette.dart';
import 'package:astramusic/core/theme/astra_theme_catalog.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';

final paletteDirectoryProvider = Provider<Future<Directory> Function()>(
  (ref) => getApplicationSupportDirectory,
);

final astraThemesProvider =
    NotifierProvider<AstraPaletteController, AstraThemeCatalog>(
      AstraPaletteController.new,
    );

final astraPaletteProvider = Provider<AstraColors>(
  (ref) => ref.watch(astraThemesProvider.select((catalog) => catalog.colors)),
);

class AstraPaletteController extends Notifier<AstraThemeCatalog> {
  Future<void>? _restore;
  bool _saving = false;

  @override
  AstraThemeCatalog build() => const AstraThemeCatalog();

  Future<File> _file() async {
    final directory = await ref.read(paletteDirectoryProvider)();
    return File(path.join(directory.path, 'astra-palette.json'));
  }

  Future<void> restore() => _restore ??= _readSaved();

  Future<void> _readSaved() async {
    try {
      final file = await _file();
      if (!await file.exists()) return;
      final data = jsonDecode(await file.readAsString());
      if (!ref.mounted || data is! Map<String, dynamic>) return;

      if (!data.containsKey('version')) {
        final colors = _decodePalette(data);
        if (colors == null) return;
        const id = 'custom-1';
        final catalog = AstraThemeCatalog(
          activeId: id,
          custom: [AstraThemeEntry(id, 'Mi paleta', colors)],
        );
        state = catalog;
        await _write(file, catalog);
        return;
      }

      if (data['version'] != 1 || data['themes'] is! List) return;
      final themes = <AstraThemeEntry>[];
      final ids = builtInThemes.map((theme) => theme.id).toSet();
      for (final item in data['themes'] as List) {
        if (item is! Map<String, dynamic>) continue;
        final id = item['id'];
        final name = item['name'];
        final colors = _decodePalette(item['palette']);
        if (id is String &&
            id.isNotEmpty &&
            name is String &&
            name.trim().isNotEmpty &&
            colors != null &&
            ids.add(id)) {
          themes.add(AstraThemeEntry(id, name, colors));
        }
      }
      final activeId = data['activeId'];
      state = AstraThemeCatalog(
        custom: List.unmodifiable(themes),
        activeId: activeId is String && ids.contains(activeId)
            ? activeId
            : gargantuaTheme.id,
      );
    } on Exception {
      // Ante una lectura inválida se conserva Gargantua. Si falla la escritura
      // de la migración, la paleta recuperada sigue disponible esta sesión.
    }
  }

  AstraColors? _decodePalette(Object? data) {
    if (data is! Map<String, dynamic>) return null;
    var colors = AstraColors.gargantua;
    for (final role in PaletteRole.values) {
      final value = data[role.name];
      final color = value is String ? parsePaletteHex(value) : null;
      if (color == null) return null;
      colors = role.apply(colors, color);
    }
    return derivePalette(colors);
  }

  void preview(AstraColors colors) {
    if (_saving || !ref.mounted) return;
    state = AstraThemeCatalog(
      activeId: state.activeId,
      custom: state.custom,
      preview: derivePalette(colors),
    );
  }

  void discard() {
    if (!ref.mounted || state.preview == null) return;
    state = AstraThemeCatalog(activeId: state.activeId, custom: state.custom);
  }

  Future<void> apply(AstraThemeEntry theme) => _commit(theme.id, state.custom);

  Future<void> saveNew(String name) {
    var index = 1;
    final ids = state.custom.map((theme) => theme.id).toSet();
    while (ids.contains('custom-$index')) {
      index++;
    }
    final entry = AstraThemeEntry('custom-$index', name, state.colors);
    return _commit(entry.id, [...state.custom, entry]);
  }

  Future<void> saveChanges(AstraThemeEntry theme) =>
      _replace(AstraThemeEntry(theme.id, theme.name, state.colors), theme.id);

  Future<void> rename(AstraThemeEntry theme, String name) =>
      _replace(AstraThemeEntry(theme.id, name, theme.colors), state.activeId);

  Future<void> _replace(AstraThemeEntry replacement, String activeId) =>
      _commit(activeId, [
        for (final theme in state.custom)
          theme.id == replacement.id ? replacement : theme,
      ]);

  Future<void> delete(AstraThemeEntry theme) => _commit(
    state.activeId == theme.id ? gargantuaTheme.id : state.activeId,
    state.custom.where((entry) => entry.id != theme.id).toList(),
  );

  Future<void> _commit(String activeId, List<AstraThemeEntry> themes) async {
    if (_saving) throw const FileSystemException('Escritura en curso');
    _saving = true;
    try {
      final catalog = AstraThemeCatalog(
        activeId: activeId,
        custom: List.unmodifiable(themes),
      );
      await _write(await _file(), catalog);
      if (ref.mounted) state = catalog;
    } finally {
      _saving = false;
    }
  }

  Future<void> _write(File file, AstraThemeCatalog catalog) async {
    await file.parent.create(recursive: true);
    final temporary = File('${file.path}.tmp');
    await temporary.writeAsString(
      jsonEncode({
        'version': 1,
        'activeId': catalog.activeId,
        'themes': [
          for (final theme in catalog.custom)
            {
              'id': theme.id,
              'name': theme.name,
              'palette': {
                for (final role in PaletteRole.values)
                  role.name: paletteHex(role.colorOf(theme.colors)),
              },
            },
        ],
      }),
      flush: true,
    );
    await temporary.rename(file.path);
  }
}
