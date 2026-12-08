import 'dart:convert';
import 'dart:io';

import 'package:astramusic/core/theme/astra_colors.dart';
import 'package:astramusic/core/theme/astra_palette.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';

final paletteDirectoryProvider = Provider<Future<Directory> Function()>(
  (ref) => getApplicationSupportDirectory,
);

final astraPaletteProvider =
    NotifierProvider<AstraPaletteController, AstraColors>(
      AstraPaletteController.new,
    );

class AstraPaletteController extends Notifier<AstraColors> {
  AstraColors _saved = AstraColors.gargantua;
  AstraColors? _draft;
  Future<void>? _restore;
  bool _saving = false;

  @override
  AstraColors build() => AstraColors.gargantua;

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
      if (data is! Map<String, dynamic>) return;

      var colors = AstraColors.gargantua;
      for (final role in PaletteRole.values) {
        final value = data[role.name];
        final color = value is String ? parsePaletteHex(value) : null;
        if (color == null) return;
        colors = role.apply(colors, color);
      }
      if (!ref.mounted) return;
      _saved = derivePalette(colors);
      if (_draft == null) state = _saved;
    } on Exception {
      // Una preferencia local ilegible deja activa la paleta predeterminada.
    }
  }

  bool begin() {
    if (_draft != null || _saving) return false;
    _draft = _saved;
    return true;
  }

  void preview(AstraColors colors) {
    if (_draft == null || _saving) return;
    state = _draft = derivePalette(colors);
  }

  void discard() {
    _draft = null;
    if (ref.mounted) state = _saved;
  }

  Future<void> save() async {
    final draft = _draft;
    if (draft == null || _saving) return;
    _saving = true;
    try {
      await restore();
      final file = await _file();
      await file.parent.create(recursive: true);
      final temporary = File('${file.path}.tmp');
      await temporary.writeAsString(
        jsonEncode({
          for (final role in PaletteRole.values)
            role.name: paletteHex(role.colorOf(draft)),
        }),
        flush: true,
      );
      await temporary.rename(file.path);
      _saved = draft;
      if (ref.mounted) state = draft;
    } finally {
      _saving = false;
    }
  }
}
