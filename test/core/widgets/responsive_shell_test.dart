import 'package:astramusic/core/db/app_database.dart';
import 'package:astramusic/features/library/data/drift_track_repository.dart';
import 'package:astramusic/features/player/data/astra_audio_handler.dart';
import 'package:astramusic/features/player/data/audio_handler_player_service.dart';
import 'package:astramusic/features/playlists/data/drift_playlist_repository.dart';
import 'package:drift/native.dart';
import 'package:astramusic/features/library/domain/smart_playlist_repository.dart';

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:desktop_drop/desktop_drop.dart';

import 'package:astramusic/core/platform/audio_player_service.dart';
import 'package:astramusic/core/platform/audio_download_backend.dart';
import 'package:astramusic/core/diagnostics/performance_diagnostics.dart';
import 'package:astramusic/core/navigation/app_navigation.dart';
import 'package:astramusic/core/platform/artwork_cache.dart';
import 'package:astramusic/core/platform/android_system_settings.dart';
import 'package:astramusic/core/platform/portable_file_picker.dart';
import 'package:astramusic/core/theme/astra_colors.dart';
import 'package:astramusic/core/theme/astra_palette_controller.dart';
import 'package:astramusic/core/theme/astra_theme.dart';
import 'package:astramusic/main.dart';
import 'package:astramusic/core/utils/search_normalization.dart';
import 'package:astramusic/core/widgets/responsive_shell.dart';
import 'package:astramusic/core/widgets/track_artwork.dart';
import 'package:astramusic/core/widgets/play_circle_button.dart';
import 'package:astramusic/features/library/domain/track.dart';
import 'package:astramusic/features/library/domain/track_repository.dart';
import 'package:astramusic/features/library/application/artwork_backfill_service.dart';
import 'package:astramusic/features/library/application/audio_download_controller.dart';
import 'package:astramusic/features/library/application/audio_download_service.dart';
import 'package:astramusic/features/library/presentation/library_providers.dart';
import 'package:astramusic/features/player/presentation/player_controller.dart';
import 'package:astramusic/features/playlists/domain/playlist.dart';
import 'package:astramusic/features/playlists/domain/playlist_repository.dart';
import 'package:astramusic/features/playlists/presentation/playlist_providers.dart';
import 'package:astramusic/features/playlists/presentation/playlist_widgets.dart';
import 'package:astramusic/features/settings/portable_library_tools.dart';
import 'package:flutter/material.dart' hide RepeatMode;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/recording_audio_player.dart';

void main() {
  for (final size in const [Size(360, 800), Size(1200, 800)]) {
    testWidgets(
      'fila y quitar de playlist desde sus menús a ${size.width.toInt()} dp',
      (tester) async {
        final fixture = _Fixture();
        final engine = RecordingAudioPlayer();
        final handler = AstraAudioHandler(player: engine);
        final audioService = AudioHandlerPlayerService(handler);
        final database = AppDatabase(NativeDatabase.memory());
        final library = DriftTrackRepository(database);
        final playlists = DriftPlaylistRepository(database);
        Track song(String title) => Track(
          uri: 'file:///$title.mp3',
          title: title,
          dateAdded: DateTime(2026),
        );

        try {
          final playlist = (await tester.runAsync(() async {
            final tracks = ['X', 'A', 'B', 'Y'].map(song).toList();
            await library.upsertAll(tracks);
            final saved = await library.findByUris(
              tracks.map((track) => track.uri).toSet(),
            );
            final ids = {for (final track in saved) track.title: track.id!};
            final result = await playlists.create('Lista de prueba');
            await playlists.addTracks(result.id, [
              ids['X']!,
              ids['A']!,
              ids['B']!,
            ]);
            return result;
          }))!;

          final detail = find.byKey(const Key('playlist-detail'));
          await _setSize(tester, size);
          await tester.pumpWidget(
            fixture.app(
              audioService: audioService,
              trackRepository: library,
              playlistRepository: playlists,
            ),
          );
          await _pumpUntil(
            tester,
            () => find.text(playlist.name).evaluate().isNotEmpty,
          );
          await tester.tap(find.text(playlist.name).first);
          await tester.pump();
          await _pumpUntil(
            tester,
            () => find
                .descendant(
                  of: detail,
                  matching: find.byTooltip('Acciones de X'),
                )
                .evaluate()
                .isNotEmpty,
          );

          await tester.tap(
            find.descendant(of: detail, matching: find.text('A')),
          );
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 400));
          expect(handler.mediaItem.value?.title, 'A');
          expect(engine.playing, isTrue);

          const common = [
            'Editar metadatos',
            'Añadir a fila',
            'Añadir a playlist',
            'Añadir a Me gusta',
          ];
          List<String> menuLabels() => tester
              .widgetList<Text>(
                find.descendant(
                  of: find.byWidgetPredicate(
                    (widget) => widget is PopupMenuItem,
                  ),
                  matching: find.byType(Text),
                ),
              )
              .map((widget) => widget.data!)
              .toList();

          await tester.tap(find.byTooltip('Acciones de X'));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 400));
          expect(menuLabels(), [...common, 'Quitar de esta playlist']);
          await tester.tap(find.text('Añadir a fila'));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 400));

          await tester.tap(
            size.width < 840
                ? find.descendant(
                    of: find.byType(NavigationBar),
                    matching: find.text('Inicio'),
                  )
                : find.byTooltip('Inicio'),
          );
          await tester.pump();
          await _pumpUntil(
            tester,
            () => find.byTooltip('Acciones de Y').evaluate().isNotEmpty,
          );
          await tester.tap(find.byTooltip('Acciones de Y'));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 400));
          expect(menuLabels(), [...common, 'Eliminar de la biblioteca']);
          await tester.tap(find.text('Añadir a fila'));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 400));

          expect(handler.mediaItem.value?.title, 'A');
          expect(
            audioService.playbackQueue
                .skip(engine.currentIndex!)
                .map((track) => track.title),
            ['A', 'X', 'Y', 'B'],
          );
          expect(engine.sources.skip(engine.currentIndex!), [
            'file:///A.mp3',
            'file:///X.mp3',
            'file:///Y.mp3',
            'file:///B.mp3',
          ]);

          await tester.tap(find.text(playlist.name).first);
          await tester.pump();
          await _pumpUntil(
            tester,
            () => find
                .descendant(
                  of: detail,
                  matching: find.byTooltip('Acciones de X'),
                )
                .evaluate()
                .isNotEmpty,
          );
          await tester.tap(find.byTooltip('Acciones de X'));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 400));
          await tester.tap(find.text('Quitar de esta playlist'));
          await tester.pump();
          await _pumpUntil(
            tester,
            () => find.byTooltip('Acciones de X').evaluate().isEmpty,
          );
          expect(
            find.descendant(of: detail, matching: find.text('X')),
            findsNothing,
          );
          List<Track>? saved;
          final lookup = library
              .findByUris({'file:///X.mp3'})
              .then((tracks) => saved = tracks);
          await _pumpUntil(tester, () => saved != null);
          expect((await lookup).single.title, 'X');
        } finally {
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pump();
          var closed = false;
          final closing = Future.wait([
            database.close(),
            audioService.dispose(),
            fixture.dispose(),
          ]).then((_) => engine.closeTestStreams()).then((_) => closed = true);
          await _pumpUntil(tester, () => closed);
          await closing;
        }
      },
    );
  }

  for (final size in const [Size(360, 800), Size(1200, 800)]) {
    testWidgets(
      'Inicio añade una canción a la fila a ${size.width.toInt()} dp',
      (tester) async {
        final fixture = _Fixture();
        addTearDown(fixture.dispose);
        await _setSize(tester, size);
        await tester.pumpWidget(fixture.app());
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('Acciones de Canción 29').first);
        await tester.pumpAndSettle();
        expect(find.text('Añadir a fila'), findsOneWidget);
        expect(find.text('Reproducir a continuación'), findsNothing);
        expect(find.text('Añadir a la cola'), findsNothing);
        await tester.tap(find.text('Añadir a fila'));
        await tester.pumpAndSettle();
        expect(fixture.player.addedToRow, ['Canción 29']);
      },
    );

    testWidgets(
      'los tres puntos de Inicio abren el editor a ${size.width.toInt()} dp',
      (tester) async {
        final fixture = _Fixture();
        addTearDown(fixture.dispose);
        await _setSize(tester, size);
        await tester.pumpWidget(fixture.app());
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('Acciones de Canción 29').first);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Editar metadatos').last);
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('metadata-title')), findsOneWidget);
        expect(find.byKey(const Key('metadata-select-cover')), findsOneWidget);
        await tester.enterText(find.byKey(const Key('metadata-title')), '');
        await tester.tap(find.byKey(const Key('metadata-save')));
        await tester.pump();
        expect(find.text('El título es obligatorio'), findsOneWidget);
      },
    );
  }

  testWidgets('atajos de escritorio ajustan volumen y enfocan búsqueda', (
    tester,
  ) async {
    final fixture = _Fixture();
    addTearDown(fixture.dispose);
    await _setSize(tester, const Size(1200, 800));
    await tester.pumpWidget(fixture.app());
    await tester.pump();
    fixture.player.emitVolume(0.5);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pump();
    expect(fixture.player.volume, closeTo(0.55, 0.001));
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    expect(
      tester
          .widget<TextField>(find.byKey(const Key('desktop-search-field')))
          .focusNode!
          .hasFocus,
      isTrue,
    );
  });

  testWidgets('el shell recibe una entrega nativa y avisa si no hay audio', (
    tester,
  ) async {
    final fixture = _Fixture();
    addTearDown(fixture.dispose);
    await _setSize(tester, const Size(1200, 800));
    await tester.pumpWidget(fixture.app());
    await tester.pump();
    final target = tester.widget<DropTarget>(find.byType(DropTarget));
    target.onDragDone!(
      DropDoneDetails(
        files: [DropItemFile('/tmp/nota.txt')],
        localPosition: Offset.zero,
        globalPosition: Offset.zero,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('No se encontraron archivos de audio.'), findsOneWidget);
  });

  testWidgets('la tabla principal permite selección múltiple con Ctrl clic', (
    tester,
  ) async {
    final fixture = _Fixture();
    addTearDown(fixture.dispose);
    await _setSize(tester, const Size(1200, 800));
    await tester.pumpWidget(fixture.app());
    await tester.pump();
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('desktop-track-table')), findsOneWidget);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.tap(find.text('Canción 29').first);
    await tester.pump();
    await tester.tap(find.text('Canción 28').first);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    expect(find.text('2 seleccionadas'), findsOneWidget);
    expect(find.text('Añadir a fila'), findsOneWidget);
    await tester.tap(find.text('Añadir a fila'));
    await tester.pump();
    expect(fixture.player.addedToRow, ['Canción 29', 'Canción 28']);
  });

  testWidgets('Búsqueda conserva selección múltiple y acciones masivas', (
    tester,
  ) async {
    final fixture = _Fixture();
    addTearDown(fixture.dispose);
    await _setSize(tester, const Size(1200, 800));
    await tester.pumpWidget(fixture.app());
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('desktop-search-field')),
      'Canción',
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('search-results')), findsOneWidget);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.tap(find.text('Canción 0').first);
    await tester.pump();
    await tester.tap(find.text('Canción 1').first);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    expect(find.text('2 seleccionadas'), findsOneWidget);
    expect(find.text('Añadir a fila'), findsOneWidget);
  });

  testWidgets(
    'Búsqueda móvil selecciona con pulsación larga y toques sucesivos',
    (tester) async {
      final fixture = _Fixture();
      addTearDown(fixture.dispose);
      await _setSize(tester, const Size(360, 800));
      await tester.pumpWidget(fixture.app());
      await tester.pumpAndSettle();
      await tester.tap(find.text('Buscar'));
      await tester.pump();
      await tester.enterText(
        find.byKey(const Key('mobile-search-field')),
        'Canción',
      );
      await tester.pumpAndSettle();
      await tester.longPress(find.text('Canción 0').first);
      await tester.pump();
      expect(find.text('1 seleccionadas'), findsOneWidget);
      expect(find.byType(Checkbox), findsWidgets);
      expect(
        find.ancestor(
          of: find.byTooltip('Salir del modo selector'),
          matching: find.byType(CustomScrollView),
        ),
        findsNothing,
      );
      await tester.tap(find.text('Canción 1').first);
      await tester.pump();
      expect(find.text('2 seleccionadas'), findsOneWidget);
      await tester.tap(find.byTooltip('Añadir a fila'));
      await tester.pump();
      expect(fixture.player.addedToRow, ['Canción 0', 'Canción 1']);
      expect(find.text('2 seleccionadas'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('Inicio móvil activa selección con pulsación larga', (
    tester,
  ) async {
    final fixture = _Fixture();
    addTearDown(fixture.dispose);
    await _setSize(tester, const Size(360, 800));
    await tester.pumpWidget(fixture.app());
    await tester.pumpAndSettle();
    await tester.longPress(find.text('Canción 29').first);
    await tester.pump();
    expect(find.text('1 seleccionadas'), findsOneWidget);
    expect(find.byTooltip('Reproducir selección'), findsOneWidget);
    await tester.tap(find.text('Canción 28').first);
    await tester.pump();
    expect(find.text('2 seleccionadas'), findsOneWidget);
    await tester.tap(find.byTooltip('Salir del modo selector'));
    await tester.pump();
    expect(find.text('2 seleccionadas'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Inicio móvil desplaza cabecera y canciones en un solo scroll', (
    tester,
  ) async {
    final fixture = _Fixture();
    addTearDown(fixture.dispose);
    await _setSize(tester, const Size(360, 800));
    await tester.pumpWidget(fixture.app());
    await tester.pumpAndSettle();

    final scroll = find.byKey(const Key('shell-track-list'));
    expect(scroll, findsOneWidget);
    final header = find.descendant(of: scroll, matching: find.text('Inicio'));
    expect(header.hitTestable(), findsOneWidget);
    await tester.drag(scroll, const Offset(0, -700));
    await tester.pumpAndSettle();

    expect(header.hitTestable(), findsNothing);
    expect(
      find.byKey(const Key('home-shortcut-grid')).hitTestable(),
      findsNothing,
    );
    expect(find.byType(TrackArtwork).first, findsOneWidget);
    expect(tester.getSize(find.byType(TrackArtwork).first), const Size(48, 48));
    expect(tester.takeException(), isNull);
  });

  for (final size in const [Size(360, 800), Size(1200, 800)]) {
    testWidgets('gestiona temas desde Ajustes a ${size.width} dp', (
      tester,
    ) async {
      final directory = Directory.systemTemp.createTempSync('astra-themes-');
      addTearDown(() => directory.deleteSync(recursive: true));
      final fixture = _Fixture();
      addTearDown(fixture.dispose);
      await _setSize(tester, size);
      final file = File('${directory.path}/astra-palette.json');
      file.writeAsStringSync('{"background": "#invalido"}');

      ProviderContainer container() => ProviderScope.containerOf(
        tester.element(find.byType(ResponsiveShell)),
      );
      ThemeData theme() =>
          Theme.of(tester.element(find.byType(ResponsiveShell)));
      Color background() => theme().extension<AstraColors>()!.voidColor;
      final hex = find.byKey(const Key('appearance-hex'));

      Future<void> tap(String label) async {
        final target = find.text(label).last;
        await tester.ensureVisible(target);
        await tester.runAsync(() => tester.tap(target));
        await tester.pumpAndSettle();
      }

      Future<void> start() async {
        await tester.runAsync(() async {
          await tester.pumpWidget(fixture.app(paletteDirectory: directory));
          await container().read(astraThemesProvider.notifier).restore();
        });
        await tester.pumpAndSettle();
      }

      Future<void> appearance() async {
        if (size.width < desktopBreakpoint) await tap('Biblioteca');
        await tap('Ajustes');
        await tap('Apariencia');
        expect(find.text('Temas predefinidos'), findsOneWidget);
        expect(find.text('Mis temas'), findsOneWidget);
      }

      Future<void> persist(
        String button,
        String activeId,
        String marker,
      ) async {
        final target = find.text(button).last;
        await tester.ensureVisible(target);
        await tester.runAsync(() async {
          await tester.tap(target);
          for (var attempt = 0; attempt < 100; attempt++) {
            final contents = await file.readAsString();
            final data = jsonDecode(contents) as Map;
            if (data['activeId'] == activeId && contents.contains(marker)) {
              return;
            }
            await Future<void>.delayed(const Duration(milliseconds: 10));
          }
          fail('No se guardó el catálogo esperado tras pulsar $button');
        });
        await tester.pumpAndSettle();
      }

      Future<void> saveAs(String name, String id) async {
        await tap('Guardar como nuevo tema');
        await tester.enterText(find.byKey(const Key('theme-name')), name);
        await persist('Guardar nombre', id, name);
      }

      await start();
      expect(background(), AstraColors.gargantua.voidColor);
      fixture.player.seedTrack(fixture.repository.tracks);
      fixture.player.emitPlaying();
      await tester.pumpAndSettle();
      final playback = container().read(playerControllerProvider);
      expect(playback.isPlaying, isTrue);

      await appearance();
      await tap('Órbita');
      expect(background(), const Color(0xFF0B1220));
      expect(theme().colorScheme.primary, const Color(0xFF69CBFF));
      await persist('Aplicar', 'orbita', 'orbita');
      expect(find.text('Tema activo'), findsOneWidget);
      await tap('Nebulosa');
      expect(background(), const Color(0xFF140D1D));
      await tap('Cancelar');
      expect(background(), const Color(0xFF0B1220));

      await tap('Aurora');
      await tap('Editar');
      final sliders = find.descendant(
        of: find.byType(AlertDialog).last,
        matching: find.byType(Slider),
      );
      await tester.tap(sliders.last);
      await tester.pumpAndSettle();
      expect(background(), isNot(const Color(0xFF0B1714)));
      await tester.enterText(hex, '#FFFFFF');
      await tester.pumpAndSettle();
      expect(background(), Colors.white);
      expect(find.textContaining('Contraste bajo que'), findsOneWidget);
      await tester.enterText(hex, '#XYZ');
      await tester.pumpAndSettle();
      expect(find.text('Usa el formato #RRGGBB.'), findsOneWidget);
      expect(
        tester
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Guardar como nuevo tema'),
            )
            .onPressed,
        isNull,
      );
      expect(background(), Colors.white);
      await tap('Restaurar Gargantua');
      expect(background(), AstraColors.gargantua.voidColor);
      await tap('Cancelar');
      expect(background(), const Color(0xFF0B1714));
      await tap('Editar');
      await tester.enterText(hex, '#102235');
      await tester.pumpAndSettle();
      await saveAs('Mi azul', 'custom-1');
      expect(background(), const Color(0xFF102235));
      await tap('Aurora');
      expect(background(), const Color(0xFF0B1714));
      await tap('Cancelar');

      await tap('Crear tema');
      await tester.enterText(hex, '#241020');
      await tester.pumpAndSettle();
      await saveAs('Mi violeta', 'custom-2');
      expect(background(), const Color(0xFF241020));
      expect(container().read(playerControllerProvider), same(playback));
      await tap('Cerrar');
      expect(find.byType(SettingsDestination), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      await start();
      expect(background(), const Color(0xFF241020));
      await appearance();
      await tap('Mi azul');
      await persist('Aplicar', 'custom-1', 'Mi azul');
      expect(background(), const Color(0xFF102235));
      await tap('Mi violeta');
      await persist('Aplicar', 'custom-2', 'Mi violeta');
      expect(background(), const Color(0xFF241020));

      await tap('Mi azul');
      await tap('Editar');
      await tester.enterText(hex, '#10243A');
      await tester.pumpAndSettle();
      await persist('Guardar cambios', 'custom-1', '#10243A');
      expect(background(), const Color(0xFF10243A));
      await tap('Mi violeta');
      expect(background(), const Color(0xFF241020));
      await tap('Cancelar');

      final options = find.byTooltip('Opciones de Mi azul');
      await tester.ensureVisible(options);
      await tester.runAsync(() => tester.tap(options));
      await tester.pumpAndSettle();
      await tap('Renombrar');
      await tester.enterText(find.byKey(const Key('theme-name')), 'Mi océano');
      await persist('Guardar nombre', 'custom-1', 'Mi océano');
      expect(find.text('Mi océano'), findsOneWidget);
      final renamedOptions = find.byTooltip('Opciones de Mi océano');
      await tester.ensureVisible(renamedOptions);
      await tester.runAsync(() => tester.tap(renamedOptions));
      await tester.pumpAndSettle();
      await tap('Eliminar');
      await tap('Cancelar');
      expect(find.text('Mi océano'), findsOneWidget);
      await tester.runAsync(() => tester.tap(renamedOptions));
      await tester.pumpAndSettle();
      await tap('Eliminar');
      await persist('Eliminar tema', 'gargantua', 'Mi violeta');
      expect(background(), AstraColors.gargantua.voidColor);
      expect(find.text('Mi océano'), findsNothing);
      expect(find.text('Mi violeta'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('Ajustes abre los flujos de portabilidad por el camino real', (
    tester,
  ) async {
    final fixture = _Fixture();
    addTearDown(fixture.dispose);
    await _setSize(tester, const Size(390, 844));
    await tester.pumpWidget(fixture.app());
    await tester.pumpAndSettle();
    _selectDestination(tester, AppDestination.settings);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('settings-export-package')), findsOneWidget);
    await tester.ensureVisible(
      find.byKey(const Key('settings-import-package')),
    );
    expect(find.text('Importar playlist .amplaylist'), findsOneWidget);
    await tester.tap(find.byKey(const Key('settings-import-package')));
    await tester.pumpAndSettle();
    expect(fixture.picker.requestedExtensions, ['amplaylist']);
    await tester.ensureVisible(
      find.byKey(const Key('settings-restore-backup')),
    );
    await tester.tap(find.byKey(const Key('settings-restore-backup')));
    await tester.pumpAndSettle();
    expect(
      find.text(
        'Se reemplazarán la biblioteca, las playlists y los datos locales actuales.',
      ),
      findsOneWidget,
    );
    await tester.tap(find.text('Cancelar').last);
    await tester.pumpAndSettle();
  });
  testWidgets('Inicio muestra listas inteligentes y reproduce desde la fila', (
    tester,
  ) async {
    final fixture = _Fixture(trackCount: 0);
    addTearDown(fixture.dispose);
    await _setSize(tester, const Size(390, 844));
    await tester.pumpWidget(fixture.app());
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(find.byKey(const Key('smart-playlist-recentlyPlayed')));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Historia'), findsOneWidget);
    await tester.tap(find.text('Historia'));
    await tester.pump();
    expect(fixture.player.playQueueCalls, 1);
  });

  testWidgets('lista inteligente vacía no declara vacía la biblioteca', (
    tester,
  ) async {
    final fixture = _Fixture(trackCount: 1);
    addTearDown(fixture.dispose);
    await _setSize(tester, const Size(390, 844));
    await tester.pumpWidget(fixture.app());
    await tester.pump(const Duration(milliseconds: 100));
    await tester.drag(
      find
          .byWidgetPredicate(
            (widget) =>
                widget is ListView && widget.scrollDirection == Axis.horizontal,
          )
          .first,
      const Offset(-350, 0),
    );
    await tester.pump();
    await tester.tap(find.byKey(const Key('smart-playlist-neverPlayed')));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byKey(const Key('smart-playlist-empty')), findsOneWidget);
    expect(find.text('La biblioteca está vacía.'), findsNothing);
    expect(
      tester
          .widget<PlayCircleButton>(
            find.byKey(const Key('home-play-all-button')),
          )
          .onPressed,
      isNull,
    );
  });

  testWidgets('el logo declarado se puede cargar desde rootBundle', (
    tester,
  ) async {
    await tester.pumpWidget(const MaterialApp(home: SizedBox()));
    final data = await rootBundle.load('assets/branding/logo.png');
    expect(data.lengthInBytes, greaterThan(0));
  });

  for (final size in [const Size(360, 800), const Size(937, 1029)]) {
    testWidgets('cabecera de Ajustes no desborda en ${size.width.toInt()} dp', (
      tester,
    ) async {
      final fixture = _Fixture();
      addTearDown(fixture.dispose);
      await _setSize(tester, size);
      await tester.pumpWidget(fixture.app());
      await tester.pumpAndSettle();
      if (size.width < desktopBreakpoint) {
        _selectDestination(tester, AppDestination.settings);
      } else {
        await tester.tap(find.text('Ajustes'));
      }
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('settings-brand-logo')), findsOneWidget);
      expect(find.byKey(const Key('settings-brand-name')), findsOneWidget);
      expect(
        tester.getSize(find.byKey(const Key('settings-brand-logo'))),
        const Size(64, 64),
      );
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('inicia el relleno de carátulas desde el shell real', (
    tester,
  ) async {
    final fixture = _Fixture();
    addTearDown(fixture.dispose);

    await tester.pumpWidget(fixture.app());
    await tester.pump();

    expect(fixture.backfill.runCount, 1);
  });

  testWidgets('confirma antes de vaciar la biblioteca', (tester) async {
    final fixture = _Fixture();
    addTearDown(fixture.dispose);
    await _setSize(tester, const Size(390, 844));
    await tester.pumpWidget(fixture.app());
    await tester.pumpAndSettle();
    _selectDestination(tester, AppDestination.settings);
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(
      find.byKey(const Key('clear-library-button')),
      150,
      scrollable: find.descendant(
        of: find.byType(SettingsDestination),
        matching: find.byType(Scrollable),
      ),
    );
    await tester.tap(find.byKey(const Key('clear-library-button')));
    await tester.pumpAndSettle();
    expect(
      find.text(
        'Se eliminarán de AstraMusic todas las canciones, las playlists '
        'creadas, la cola y las carpetas guardadas. Tus archivos del '
        'dispositivo NO se borran. Esta acción no se puede deshacer.',
      ),
      findsOneWidget,
    );
    await tester.tap(find.text('Cancelar'));
    await tester.pumpAndSettle();
    expect(fixture.repository.clearCount, 0);

    await tester.tap(find.byKey(const Key('clear-library-button')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Eliminar todo'));
    await tester.pumpAndSettle();

    expect(fixture.repository.clearCount, 1);
    expect(fixture.cache.clearCount, 1);
    expect(find.text('Biblioteca vaciada'), findsOneWidget);
  });

  testWidgets('Ajustes avisa si notificaciones están denegadas', (
    tester,
  ) async {
    final fixture = _Fixture();
    addTearDown(fixture.dispose);
    await _setSize(tester, const Size(390, 844));
    await tester.pumpWidget(fixture.app(notificationPermissionGranted: false));
    await tester.pumpAndSettle();
    _selectDestination(tester, AppDestination.settings);
    await tester.pumpAndSettle();

    expect(
      find.byKey(const Key('settings-notification-warning')),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const Key('open-notification-settings')));
    await tester.pump();
    expect(fixture.systemSettings.notificationSettingsCount, 1);
  });

  testWidgets('Diagnóstico muestra las métricas debug y permite salir', (
    tester,
  ) async {
    final fixture = _Fixture();
    addTearDown(fixture.dispose);
    await _setSize(tester, const Size(390, 844));
    await tester.pumpWidget(fixture.app());
    await tester.pumpAndSettle();
    _selectDestination(tester, AppDestination.settings);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('settings-diagnostics-button')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('diagnostics-destination')), findsOneWidget);
    expect(find.text('Arranque hasta primer frame'), findsOneWidget);
    expect(find.text('Caché de carátulas'), findsOneWidget);
    expect(find.text('Reconstrucciones del listado'), findsOneWidget);

    await tester.tap(find.byKey(const Key('close-diagnostics-button')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('settings-destination')), findsOneWidget);
  });

  testWidgets('los ticks de posición no reconstruyen el listado ni sus filas', (
    tester,
  ) async {
    PerformanceDiagnostics.instance.resetForTesting();
    final fixture = _Fixture();
    addTearDown(fixture.dispose);
    await _setSize(tester, const Size(390, 844));
    await tester.pumpWidget(fixture.app());
    await tester.pumpAndSettle();
    final before = PerformanceDiagnostics.instance.value;

    fixture.player.emitPosition(const Duration(seconds: 1));
    await tester.pump();

    final after = PerformanceDiagnostics.instance.value;
    expect(after.listBuilds, before.listBuilds);
    expect(after.trackRowBuilds, before.trackRowBuilds);
  });

  testWidgets('elige el shell y responde al cambio de ancho', (tester) async {
    final fixture = _Fixture();
    addTearDown(fixture.dispose);
    await _setSize(tester, const Size(600, 800));
    await tester.pumpWidget(fixture.app());
    await tester.pump();
    expect(find.byKey(const Key('mobile-shell')), findsOneWidget);

    await _setSize(tester, const Size(1000, 800));
    await tester.pump();
    expect(find.byKey(const Key('desktop-shell')), findsOneWidget);
  });

  testWidgets('conserva la búsqueda al redimensionar entre shells', (
    tester,
  ) async {
    final fixture = _Fixture();
    addTearDown(fixture.dispose);
    await _setSize(tester, const Size(1000, 800));
    await tester.pumpWidget(fixture.app());
    await tester.pump();

    await tester.enterText(
      find.byKey(const Key('desktop-search-field')),
      'canción extensa',
    );
    await tester.pump();
    expect(find.byKey(const Key('search-destination')), findsOneWidget);

    await _setSize(tester, const Size(600, 800));
    await tester.pump();

    final mobileField = tester.widget<TextField>(
      find.byKey(const Key('mobile-search-field')),
    );
    expect(mobileField.controller?.text, 'canción extensa');
    expect(mobileField.controller?.selection.baseOffset, 15);
    expect(tester.takeException(), isNull);
  });

  testWidgets('cambia de destino desde la navegación móvil', (tester) async {
    final fixture = _Fixture();
    addTearDown(fixture.dispose);
    await _setSize(tester, const Size(600, 800));
    await tester.pumpWidget(fixture.app());
    await tester.pump();

    await tester.tap(find.text('Buscar'));
    await tester.pump();
    expect(find.byKey(const Key('search-destination')), findsOneWidget);

    await tester.tap(find.text('Biblioteca'));
    await tester.pump();
    expect(find.byKey(const Key('library-destination')), findsOneWidget);
  });

  testWidgets('las pantallas secundarias móviles muestran retroceso visible', (
    tester,
  ) async {
    final fixture = _Fixture();
    addTearDown(fixture.dispose);
    await _setSize(tester, const Size(600, 800));
    await tester.pumpWidget(fixture.app());
    await tester.pumpAndSettle();

    _selectDestination(tester, AppDestination.artists);
    await tester.pumpAndSettle();

    expect(
      find.byKey(const Key('mobile-secondary-back-button')),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const Key('mobile-secondary-back-button')));
    await tester.pump();
    expect(find.byKey(const Key('library-destination')), findsOneWidget);
  });

  testWidgets('Escape vuelve desde una pantalla secundaria de escritorio', (
    tester,
  ) async {
    final fixture = _Fixture();
    addTearDown(fixture.dispose);
    await _setSize(tester, const Size(1200, 800));
    await tester.pumpWidget(fixture.app());
    await tester.pump();

    await tester.tap(find.text('Ajustes'));
    await tester.pump();
    expect(find.byKey(const Key('settings-destination')), findsOneWidget);
    expect(find.byKey(const Key('desktop-back-button')), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(find.byKey(const Key('settings-destination')), findsNothing);
    expect(find.byKey(const Key('home-destination')), findsOneWidget);
  });

  testWidgets('pliega la barra lateral entre 300 y 72 dp', (tester) async {
    final fixture = _Fixture();
    addTearDown(fixture.dispose);
    await _setSize(tester, const Size(1200, 800));
    await tester.pumpWidget(fixture.app());
    await tester.pump();

    expect(tester.getSize(find.byKey(const Key('desktop-sidebar'))).width, 300);
    await tester.tap(find.byTooltip('Plegar barra lateral'));
    await tester.pumpAndSettle();
    expect(tester.getSize(find.byKey(const Key('desktop-sidebar'))).width, 72);
    await tester.tap(find.byKey(const Key('expand-sidebar-button')));
    await tester.pumpAndSettle();
    expect(tester.getSize(find.byKey(const Key('desktop-sidebar'))).width, 300);
  });

  testWidgets('centra todos los iconos de la barra lateral plegada', (
    tester,
  ) async {
    final fixture = _Fixture();
    addTearDown(fixture.dispose);
    await _setSize(tester, const Size(1200, 800));
    await tester.pumpWidget(fixture.app());
    await tester.pump();
    await tester.tap(find.byTooltip('Plegar barra lateral'));
    await tester.pump();

    final sidebarCenter = tester
        .getRect(find.byKey(const Key('desktop-sidebar')))
        .center
        .dx;
    for (final key in const [
      Key('collapsed-library-button'),
      Key('expand-sidebar-button'),
      ValueKey('collapsed-playlist-7'),
      Key('collapsed-settings-button'),
    ]) {
      final button = find.byKey(key);
      final content = key == const ValueKey('collapsed-playlist-7')
          ? find.descendant(of: button, matching: find.byType(PlaylistCover))
          : find.descendant(of: button, matching: find.byType(Icon));
      expect(
        (tester.getCenter(content).dx - sidebarCenter).abs(),
        lessThanOrEqualTo(1),
        reason: '$key no comparte el eje central',
      );
      final area = tester.getSize(button);
      expect(area.width, greaterThanOrEqualTo(48));
      expect(area.height, greaterThanOrEqualTo(48));
    }
  });

  for (final width in const [900.0, 1200.0, 1600.0]) {
    testWidgets('el volumen conserva ancho y margen a ${width.toInt()} dp', (
      tester,
    ) async {
      final fixture = _Fixture();
      addTearDown(fixture.dispose);
      await _setSize(tester, Size(width, 800));
      await tester.pumpWidget(fixture.app());
      await tester.pump();

      final barRect = tester.getRect(
        find.byKey(const Key('desktop-player-bar')),
      );
      final sliderRect = tester.getRect(
        find.byKey(const Key('desktop-volume-slider')),
      );
      final muteRect = tester.getRect(
        find.byKey(const Key('desktop-mute-button')),
      );
      expect(sliderRect.width, greaterThanOrEqualTo(110));
      expect(sliderRect.left - muteRect.right, greaterThanOrEqualTo(8));
      expect(barRect.right - sliderRect.right, greaterThanOrEqualTo(16));
      expect(sliderRect.top, greaterThanOrEqualTo(barRect.top));
      expect(sliderRect.bottom, lessThanOrEqualTo(barRect.bottom));
    });
  }

  testWidgets('silencia y restaura el volumen anterior', (tester) async {
    final fixture = _Fixture();
    addTearDown(fixture.dispose);
    await _setSize(tester, const Size(1200, 800));
    await tester.pumpWidget(fixture.app());
    await tester.pump();
    fixture.player.emitVolume(0.65);
    await tester.pump();

    await tester.tap(find.byKey(const Key('desktop-mute-button')));
    await tester.pump();
    expect(fixture.player.volume, 0);
    await tester.tap(find.byKey(const Key('desktop-mute-button')));
    await tester.pump();
    expect(fixture.player.volume, 0.65);
  });

  testWidgets('oculta el mini reproductor cuando no hay canción', (
    tester,
  ) async {
    final fixture = _Fixture();
    addTearDown(fixture.dispose);
    await _setSize(tester, const Size(360, 800));
    await tester.pumpWidget(fixture.app());
    await tester.pump();
    expect(find.byKey(const Key('mobile-mini-player')), findsNothing);
  });

  testWidgets(
    'resalta por id en biblioteca, búsqueda, playlist y cola, incluso tras next',
    (tester) async {
      final fixture = _Fixture();
      addTearDown(fixture.dispose);
      await _setSize(tester, const Size(360, 800));
      await tester.pumpWidget(fixture.app());
      await tester.pump();
      fixture.player.seedTrack(fixture.repository.tracks);
      fixture.player.emitShuffle(true);
      await tester.pump();
      final initialContainer = ProviderScope.containerOf(
        tester.element(find.byKey(const Key('mobile-shell'))),
      );
      expect(
        initialContainer.read(playerControllerProvider).shuffleEnabled,
        isTrue,
      );

      await tester.drag(
        find.byKey(const Key('shell-track-list')),
        const Offset(0, -2000),
      );
      await tester.pump();
      expect(
        find.byKey(const ValueKey('current-track-indicator-0')),
        findsOneWidget,
      );
      await tester.tap(find.text('Buscar'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('mobile-search-field')),
        'cancion 0',
      );
      await tester.pump(const Duration(milliseconds: 350));
      expect(
        find.byKey(const ValueKey('current-track-indicator-0')),
        findsOneWidget,
      );

      _selectDestination(tester, AppDestination.playlist(7));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('playlist-detail')), findsOneWidget);
      expect(find.byKey(const Key('mobile-mini-player')), findsOneWidget);
      expect(find.byType(NavigationBar), findsOneWidget);
      expect(
        find.byKey(const ValueKey('current-track-indicator-0')),
        findsOneWidget,
      );

      await tester.runAsync(() => fixture.player.next());
      await tester.pump();
      expect(
        find.byKey(const ValueKey('current-track-indicator-1')),
        findsOneWidget,
      );

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('search-destination')), findsOneWidget);
      expect(find.byKey(const Key('mobile-shell')), findsOneWidget);

      final container = ProviderScope.containerOf(
        tester.element(find.byKey(const Key('mobile-shell'))),
      );
      container
          .read(appDestinationProvider.notifier)
          .select(AppDestination.queue);
      await tester.pump();
      expect(find.byKey(const Key('queue-destination')), findsOneWidget);
      expect(
        find.byKey(const ValueKey('current-track-indicator-1')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'reproducir desde playlist mantiene mini reproductor y navegación móvil',
    (tester) async {
      final fixture = _Fixture();
      addTearDown(fixture.dispose);
      await _setSize(tester, const Size(360, 800));
      await tester.pumpWidget(fixture.app());
      await tester.pumpAndSettle();
      _selectDestination(tester, AppDestination.playlist(7));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Canción 0'));
      await tester.pump();

      expect(find.byKey(const Key('playlist-detail')), findsOneWidget);
      expect(find.byKey(const Key('mobile-mini-player')), findsOneWidget);
      expect(find.byType(NavigationBar), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('la barra de escritorio no contiene controles extra', (
    tester,
  ) async {
    final fixture = _Fixture();
    addTearDown(fixture.dispose);
    await _setSize(tester, const Size(1200, 800));
    await tester.pumpWidget(fixture.app());
    await tester.pump();

    final bar = find.byKey(const Key('desktop-player-bar'));
    expect(
      find.descendant(of: bar, matching: find.byIcon(Icons.queue_music)),
      findsNothing,
    );
    expect(
      find.descendant(of: bar, matching: find.byIcon(Icons.lyrics)),
      findsNothing,
    );
    expect(
      find.descendant(of: bar, matching: find.byIcon(Icons.fullscreen)),
      findsNothing,
    );
    expect(
      find.descendant(
        of: bar,
        matching: find.byKey(const Key('desktop-volume-slider')),
      ),
      findsOneWidget,
    );
  });

  testWidgets('la rejilla móvil abre playlist sin botón fijo de reproducción', (
    tester,
  ) async {
    final fixture = _Fixture();
    addTearDown(fixture.dispose);
    await _setSize(tester, const Size(360, 800));
    await tester.pumpWidget(fixture.app());
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('home-shortcut-play-7')), findsNothing);
    expect(find.textContaining('30 ene 2026'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('home-shortcut-7')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('playlist-detail')), findsOneWidget);
  });

  testWidgets('buscar separa canciones y playlists ignorando acentos', (
    tester,
  ) async {
    final fixture = _Fixture();
    addTearDown(fixture.dispose);
    await _setSize(tester, const Size(360, 800));
    await tester.pumpWidget(fixture.app());
    await tester.pumpAndSettle();
    await tester.tap(find.text('Buscar'));
    await tester.pumpAndSettle();

    expect(
      find.text('Busca canciones, artistas, álbumes o playlists.'),
      findsOneWidget,
    );
    await tester.enterText(
      find.byKey(const Key('mobile-search-field')),
      'exitos',
    );
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.text('Playlists'), findsOneWidget);
    expect(find.text('Éxitos acústicos'), findsOneWidget);

    await tester.enterText(
      find.byKey(const Key('mobile-search-field')),
      'cancion 2',
    );
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.text('Canciones'), findsOneWidget);
    expect(find.text('Canción 2'), findsOneWidget);
  });

  testWidgets('Inicio ordena por fecha de adición descendente', (tester) async {
    final fixture = _Fixture();
    addTearDown(fixture.dispose);
    await _setSize(tester, const Size(360, 800));
    await tester.pumpWidget(fixture.app());
    await tester.pumpAndSettle();

    final titles = tester.widgetList<Text>(
      find.descendant(
        of: find.descendant(
          of: find.byKey(const Key('shell-track-list')),
          matching: find.byType(SliverFixedExtentList),
        ),
        matching: find.byType(Text),
      ),
    );
    expect(titles.first.data, 'Canción 29');
  });

  testWidgets('tabla adapta la columna de álbum al ancho del panel', (
    tester,
  ) async {
    final fixture = _Fixture();
    addTearDown(fixture.dispose);
    await _setSize(tester, const Size(1200, 800));
    await tester.pumpWidget(fixture.app());
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('desktop-album-header')), findsNothing);

    await _setSize(tester, const Size(1600, 800));
    await tester.pumpWidget(fixture.app());
    await tester.pumpAndSettle();
    expect(
      tester.getSize(find.byKey(const Key('destination-content'))).width,
      greaterThan(1100),
    );
    expect(find.byKey(const Key('desktop-album-header')), findsOneWidget);
  });

  testWidgets('muestra las acciones vacías correctas por shell', (
    tester,
  ) async {
    final fixture = _Fixture(trackCount: 0);
    addTearDown(fixture.dispose);
    await _setSize(tester, const Size(360, 800));
    await tester.pumpWidget(fixture.app());
    await tester.pumpAndSettle();
    expect(find.text('Añadir archivos'), findsOneWidget);

    await _setSize(tester, const Size(1400, 900));
    await tester.pumpWidget(fixture.app());
    await tester.pumpAndSettle();
    expect(find.text('Añadir carpeta'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Biblioteca conserva favoritos, creación y acceso a Ajustes', (
    tester,
  ) async {
    final fixture = _Fixture();
    addTearDown(fixture.dispose);
    await _setSize(tester, const Size(360, 800));
    await tester.pumpWidget(fixture.app());
    await tester.pumpAndSettle();
    await tester.tap(find.text('Biblioteca'));
    await tester.pumpAndSettle();

    expect(find.text('Canciones que te gustan'), findsOneWidget);
    expect(find.byKey(const Key('create-playlist-button')), findsOneWidget);
    expect(find.byKey(const Key('library-settings-button')), findsOneWidget);
    await tester.tap(find.byKey(const Key('library-settings-button')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('settings-destination')), findsOneWidget);
  });

  for (final size in const [Size(360, 800), Size(937, 1029), Size(1400, 900)]) {
    testWidgets('contenido y controles válidos a ${size.width.toInt()} px', (
      tester,
    ) async {
      final fixture = _Fixture();
      addTearDown(fixture.dispose);
      await _setSize(tester, size);
      await tester.pumpWidget(fixture.app());
      await tester.pump();
      fixture.player.seedTrack();
      await tester.pump();

      final content = tester.getSize(
        find.byKey(const Key('destination-content')),
      );
      final reserved = size.width >= desktopBreakpoint ? 88.0 : 80.0;
      expect(
        content.height,
        greaterThanOrEqualTo((size.height - reserved) * 0.70),
      );

      final controlKeys = size.width >= desktopBreakpoint
          ? const [
              Key('desktop-shuffle-button'),
              Key('desktop-previous-button'),
              Key('desktop-play-button'),
              Key('desktop-next-button'),
              Key('desktop-repeat-button'),
              Key('desktop-mute-button'),
              Key('desktop-volume-slider'),
            ]
          : const [Key('mobile-mini-player'), Key('mobile-mini-play-button')];
      for (final key in controlKeys) {
        expect(find.byKey(key).hitTestable(), findsOneWidget, reason: '$key');
      }
      expect(tester.takeException(), isNull);
    });
  }
  testWidgets('Biblioteca móvil analiza, descarga y reproduce la pista', (
    tester,
  ) async {
    final fixture = _Fixture();
    addTearDown(fixture.dispose);
    final backend = _WidgetDownloadBackend();
    await _setSize(tester, const Size(390, 844));
    await tester.pumpWidget(
      fixture.app(downloadService: fixture.downloadService(backend)),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Biblioteca').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('library-download-audio')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('mobile-shell')), findsOneWidget);
    expect(find.byType(NavigationBar), findsOneWidget);
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async => call.method == 'Clipboard.getData'
          ? {'text': 'https://youtu.be/abc123?list=PL123'}
          : null,
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    await tester.tap(find.byKey(const Key('download-paste-button')));
    await tester.pump();
    expect(
      tester
          .widget<TextField>(find.byKey(const Key('download-url-field')))
          .controller!
          .text,
      'https://youtu.be/abc123?list=PL123',
    );
    await tester.tap(find.byKey(const Key('download-clear-button')));
    await tester.pump();
    expect(
      tester
          .widget<TextField>(find.byKey(const Key('download-url-field')))
          .controller!
          .text,
      isEmpty,
    );
    await tester.enterText(
      find.byKey(const Key('download-url-field')),
      'https://youtu.be/abc123?list=PL123',
    );
    await tester.tap(find.byKey(const Key('download-analyze-button')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('download-preview')), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const Key('download-preview')),
        matching: find.text('Título de YouTube'),
      ),
      findsOneWidget,
    );
    expect(find.text('Canal'), findsOneWidget);
    expect(find.text('1:12'), findsOneWidget);
    expect(find.byKey(const Key('download-playlist-preview')), findsOneWidget);
    expect(find.byKey(const Key('download-single-choice')), findsOneWidget);
    expect(find.byKey(const Key('download-playlist-choice')), findsOneWidget);
    await tester.tap(find.byKey(const Key('download-start-button')));
    await tester.pumpAndSettle();
    final downloadList = find.descendant(
      of: find.byKey(const Key('audio-download-screen')),
      matching: find.byType(ListView),
    );
    await tester.drag(downloadList, const Offset(0, -500));
    await tester.pumpAndSettle();
    expect(find.text('Terminado'), findsOneWidget);
    expect(find.text('La pista se añadió a tu biblioteca.'), findsOneWidget);
    expect(
      fixture.repository.tracks.any(
        (track) => track.title == 'Título de YouTube',
      ),
      true,
    );
    await tester.tap(find.byKey(const Key('download-play-button')));
    await tester.pump();
    expect(fixture.player.playQueueCalls, 1);
  });

  testWidgets('escritorio cancela y vuelve con Escape', (tester) async {
    final fixture = _Fixture();
    addTearDown(fixture.dispose);
    final backend = _WidgetDownloadBackend(waitForCancel: true);
    await _setSize(tester, const Size(1200, 800));
    await tester.pumpWidget(
      fixture.app(downloadService: fixture.downloadService(backend)),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Tu biblioteca').first);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('library-download-audio')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('download-back-button')), findsOneWidget);
    await tester.enterText(
      find.byKey(const Key('download-url-field')),
      'https://youtu.be/abc123',
    );
    await tester.tap(find.byKey(const Key('download-analyze-button')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('download-start-button')));
    await tester.pump();
    await tester.pump();
    expect(find.byKey(const Key('download-progress')), findsOneWidget);
    await tester.tap(find.byKey(const Key('download-cancel-button')));
    await tester.pumpAndSettle();
    expect(find.text('Cancelado'), findsOneWidget);
    expect(backend.canceled, true);
    expect(
      fixture.repository.tracks.any(
        (track) => track.uri == 'file:///abc123.mp3',
      ),
      false,
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('library-destination')), findsOneWidget);
  });

  testWidgets('playlist móvil muestra elección, progreso y fallo parcial', (
    tester,
  ) async {
    final fixture = _Fixture();
    addTearDown(fixture.dispose);
    final backend = _WidgetDownloadBackend(failSecond: true);
    await _setSize(tester, const Size(390, 844));
    await tester.pumpWidget(
      fixture.app(downloadService: fixture.downloadService(backend)),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Biblioteca').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('library-download-audio')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('download-url-field')),
      'https://youtube.com/playlist?list=PL123',
    );
    await tester.tap(find.byKey(const Key('download-analyze-button')));
    await tester.pumpAndSettle();
    expect(find.text('Lista de prueba'), findsOneWidget);
    expect(
      find.text('Descargar playlist completa (2 canciones)'),
      findsOneWidget,
    );
    expect(find.byKey(const Key('download-single-choice')), findsNothing);
    await tester.tap(find.byKey(const Key('download-start-button')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('download-batch-result')), findsOneWidget);
    expect(
      find.text('1 añadidas, 0 ya existentes, 1 fallidas.'),
      findsOneWidget,
    );
    expect(find.textContaining('Segunda canción:'), findsOneWidget);
    expect(find.byType(NavigationBar), findsOneWidget);
  });

  testWidgets('cancelar playlist durante segunda pista conserva la primera', (
    tester,
  ) async {
    final fixture = _Fixture();
    addTearDown(fixture.dispose);
    final backend = _WidgetDownloadBackend(blockSecond: true);
    await _setSize(tester, const Size(390, 844));
    await tester.pumpWidget(
      fixture.app(downloadService: fixture.downloadService(backend)),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Biblioteca').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('library-download-audio')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('download-url-field')),
      'https://youtube.com/playlist?list=PL123',
    );
    await tester.tap(find.byKey(const Key('download-analyze-button')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('download-start-button')));
    await tester.pump();
    await tester.pump();
    final container = ProviderScope.containerOf(
      tester.element(find.byKey(const Key('audio-download-screen'))),
    );
    expect(
      container.read(audioDownloadControllerProvider).batchProgress?.index,
      2,
    );
    final downloadList = find.descendant(
      of: find.byKey(const Key('audio-download-screen')),
      matching: find.byType(ListView),
    );
    await tester.drag(downloadList, const Offset(0, -400));
    await tester.pump();
    await tester.tap(find.byKey(const Key('download-cancel-button')));
    await tester.pumpAndSettle();
    final result = container.read(audioDownloadControllerProvider).batchResult;
    expect(result?.canceled, true);
    expect(result?.addedCount, 1);
    expect(backend.canceled, true);
    expect(find.byKey(const Key('download-batch-result')), findsOneWidget);
  });

  testWidgets('actualiza motor con carga y reintenta un error 403', (
    tester,
  ) async {
    final fixture = _Fixture();
    addTearDown(fixture.dispose);
    final backend = _WidgetDownloadBackend()..updateGate = Completer<String?>();
    await _setSize(tester, const Size(390, 844));
    await tester.pumpWidget(
      fixture.app(
        downloadService: fixture.downloadService(backend),
        downloadBackend: backend,
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Biblioteca').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('library-download-audio')));
    await tester.pumpAndSettle();
    final update = find.byKey(const Key('download-update-engine'));
    expect(update, findsOneWidget);
    await tester.tap(update);
    await tester.pump();
    expect(tester.widget<TextButton>(update).onPressed, isNull);
    expect(
      find.descendant(
        of: update,
        matching: find.byType(CircularProgressIndicator),
      ),
      findsOneWidget,
    );
    backend.updateGate!.complete('2026.11.17');
    await tester.pumpAndSettle();
    backend.failExtractor = true;
    await tester.enterText(
      find.byKey(const Key('download-url-field')),
      'https://youtu.be/abc123',
    );
    await tester.tap(find.byKey(const Key('download-analyze-button')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('download-start-button')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('download-update-retry')), findsOneWidget);
    await tester.tap(find.byKey(const Key('download-update-retry')));
    await tester.pumpAndSettle();
    expect(backend.updateCalls, 2);
    expect(backend.downloadCalls, 2);
  });

  testWidgets('avisa motor ausente y errores de URL y red', (tester) async {
    final fixture = _Fixture();
    addTearDown(fixture.dispose);
    final backend = _WidgetDownloadBackend(available: false);
    await _setSize(tester, const Size(390, 844));
    await tester.pumpWidget(
      fixture.app(downloadService: fixture.downloadService(backend)),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Biblioteca').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('library-download-audio')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('download-unavailable')), findsOneWidget);
    expect(
      find.text('Descargas no disponibles en este dispositivo.'),
      findsOneWidget,
    );
    expect(
      tester
          .widget<FilledButton>(
            find.byKey(const Key('download-analyze-button')),
          )
          .onPressed,
      isNull,
    );

    backend.available = true;
    backend.failAnalyze = true;
    final container = ProviderScope.containerOf(
      tester.element(find.byKey(const Key('audio-download-screen'))),
    );
    await container
        .read(audioDownloadControllerProvider.notifier)
        .refreshAvailability();
    await tester.pump();
    await tester.enterText(
      find.byKey(const Key('download-url-field')),
      'invalid',
    );
    await tester.tap(find.byKey(const Key('download-analyze-button')));
    await tester.pump();
    expect(find.text('Ingresa una URL válida de YouTube.'), findsOneWidget);
    await tester.enterText(
      find.byKey(const Key('download-url-field')),
      'https://youtu.be/abc123',
    );
    await tester.tap(find.byKey(const Key('download-analyze-button')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Sin conexión a internet'), findsOneWidget);
  });
}

Future<void> _pumpUntil(WidgetTester tester, bool Function() ready) async {
  for (var attempt = 0; attempt < 20 && !ready(); attempt++) {
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pump(const Duration(milliseconds: 50));
  }
  expect(ready(), isTrue, reason: 'La vista no terminó de actualizarse');
}

void _selectDestination(WidgetTester tester, AppDestination destination) {
  ProviderScope.containerOf(tester.element(find.byType(ResponsiveShell)))
      .read(appDestinationProvider.notifier)
      .select(destination);
}

Future<void> _setSize(WidgetTester tester, Size size) async {
  await tester.binding.setSurfaceSize(size);
  addTearDown(() => tester.binding.setSurfaceSize(null));
}

class _WidgetDownloadBackend
    implements AudioDownloadBackend, UpdatableAudioDownloadBackend {
  _WidgetDownloadBackend({
    this.available = true,
    this.waitForCancel = false,
    this.failSecond = false,
    this.blockSecond = false,
  });

  bool available;
  bool failAnalyze = false;
  bool failExtractor = false;
  int updateCalls = 0;
  int downloadCalls = 0;
  Completer<String?>? updateGate;

  @override
  Future<String?> updateEngine() async {
    updateCalls++;
    final version =
        await (updateGate?.future ?? Future<String?>.value('2026.11.17'));
    failExtractor = false;
    return version;
  }

  final bool waitForCancel;
  final bool failSecond;
  final bool blockSecond;
  final _stopped = Completer<void>();
  bool canceled = false;

  @override
  Future<DownloadAvailability> checkAvailability() async =>
      DownloadAvailability(
        available: available,
        error: available
            ? null
            : 'Descargas no disponibles en este dispositivo.',
      );

  @override
  Future<SourcePreview> analyzeUrl(String url) async {
    if (failAnalyze) {
      throw StateError('SocketTimeoutException: connection timed out');
    }
    return const SourcePreview(
      id: 'abc123',
      title: 'Título de YouTube',
      author: 'Canal',
      duration: Duration(seconds: 72),
      type: SourceType.video,
    );
  }

  @override
  Future<PlaylistPreview> analyzePlaylist(String url) async => PlaylistPreview(
    id: 'PL123',
    title: 'Lista de prueba',
    author: 'Canal',
    entries: const [
      PlaylistEntry(id: 'abc123', title: 'Título de YouTube'),
      PlaylistEntry(id: 'def456', title: 'Segunda canción'),
    ],
  );

  @override
  Stream<DownloadEvent> downloadAudio(DownloadRequest request) async* {
    downloadCalls++;
    if (failExtractor) {
      yield const DownloadEvent(
        status: DownloadStatus.failed,
        error: 'HTTP Error 403',
      );
      return;
    }
    final id = Uri.parse(request.url).queryParameters['v'] ?? 'abc123';
    yield const DownloadEvent(
      status: DownloadStatus.downloading,
      downloadedBytes: 1,
      totalBytes: 3,
    );
    if (waitForCancel || (blockSecond && id == 'def456')) {
      await _stopped.future;
      yield const DownloadEvent(status: DownloadStatus.canceled);
      return;
    }
    if (failSecond && id == 'def456') {
      yield const DownloadEvent(
        status: DownloadStatus.failed,
        error: 'Video unavailable',
      );
      return;
    }
    yield DownloadEvent(
      status: DownloadStatus.completed,
      audio: DownloadedAudio(
        id: id,
        temporaryPath: '/tmp/$id.mp3',
        title: 'Título de YouTube',
      ),
    );
  }

  @override
  Future<void> cancel() async {
    canceled = true;
    if (!_stopped.isCompleted) _stopped.complete();
  }
}

class _WidgetDownloadService extends AudioDownloadService {
  _WidgetDownloadService(this.backend, this.repository)
    : super(
        backend: backend,
        tracks: repository,
        supportDirectory: () async => Directory.systemTemp,
        temporaryDirectory: () async => Directory.systemTemp,
      );

  final _WidgetDownloadBackend backend;
  final _FakeTrackRepository repository;

  @override
  Future<DownloadAvailability> checkAvailability() =>
      backend.checkAvailability();

  @override
  Future<SourcePreview> analyzeUrl(String url) => backend.analyzeUrl(url);

  @override
  Future<PlaylistPreview> analyzePlaylist(String url) =>
      backend.analyzePlaylist(url);

  @override
  Future<DownloadBatchResult> downloadPlaylist(
    PlaylistPreview playlist, {
    void Function(BatchProgress progress)? onProgress,
  }) async {
    final successes = <DownloadBatchItem>[];
    final errors = <String, String>{};
    for (var i = 0; i < playlist.entries.length; i++) {
      final entry = playlist.entries[i];
      var failed = false;
      await for (final event in backend.downloadAudio(
        DownloadRequest(url: entry.url, temporaryDirectory: 'unused'),
      )) {
        onProgress?.call(
          BatchProgress(
            index: i + 1,
            total: playlist.entries.length,
            title: entry.title,
            event: event,
          ),
        );
        if (event.status == DownloadStatus.failed) {
          errors[entry.id] = event.error ?? 'Error';
          failed = true;
        }
        if (event.status == DownloadStatus.canceled) {
          return DownloadBatchResult(
            successes: successes,
            errors: errors,
            canceled: true,
          );
        }
      }
      if (!failed) {
        successes.add(
          DownloadBatchItem(
            sourceId: entry.id,
            title: entry.title,
            trackId: 100 + i,
            alreadyPresent: false,
          ),
        );
      }
    }
    return DownloadBatchResult(
      successes: successes,
      errors: errors,
      canceled: false,
    );
  }

  @override
  Future<AudioImportResult> download(
    String url, {
    void Function(DownloadEvent event)? onProgress,
  }) async {
    final preview = await backend.analyzeUrl(url);
    final existing = repository.tracks.where(
      (track) => track.uri == 'file:///abc123.mp3',
    );
    if (existing.isNotEmpty) {
      return AudioImportResult(
        AudioImportStatus.duplicate,
        track: existing.first,
      );
    }
    await for (final event in backend.downloadAudio(
      DownloadRequest(url: url, temporaryDirectory: 'unused'),
    )) {
      onProgress?.call(event);
      if (event.status == DownloadStatus.failed) {
        throw StateError(event.error ?? 'Error de descarga');
      }
      if (event.status == DownloadStatus.canceled) {
        return const AudioImportResult(AudioImportStatus.canceled);
      }
    }
    onProgress?.call(const DownloadEvent(status: DownloadStatus.registering));
    final track = Track(
      uri: 'file:///abc123.mp3',
      title: preview.title,
      artist: preview.author,
      dateAdded: DateTime.utc(2026),
    );
    await repository.upsertAll([track]);
    return AudioImportResult(AudioImportStatus.downloaded, track: track);
  }

  @override
  Future<void> cancel() => backend.cancel();
}

final class _Fixture {
  _Fixture({int trackCount = 30})
    : repository = _FakeTrackRepository(
        List.generate(
          trackCount,
          (index) => Track(
            id: index,
            uri: 'file:///track-$index.mp3',
            title: 'Canción $index',
            artist: 'Artista $index',
            album: 'Álbum $index',
            duration: const Duration(minutes: 3),
            dateAdded: DateTime(2026, 1, index + 1),
          ),
        ),
      );

  final smart = _FakeSmartPlaylistRepository();
  final player = _FakePlayer();
  final cache = _FakeArtworkCache();
  final backfill = _RecordingArtworkBackfill();
  final systemSettings = _FakeAndroidSystemSettings();
  final picker = _CancelPortablePicker();
  final _FakeTrackRepository repository;
  late final _FakePlaylistRepository playlists = _FakePlaylistRepository(
    repository.tracks,
  );

  AudioDownloadService downloadService(_WidgetDownloadBackend backend) =>
      _WidgetDownloadService(backend, repository);

  Widget app({
    bool notificationPermissionGranted = true,
    AudioPlayerService? audioService,
    TrackRepository? trackRepository,
    PlaylistRepository? playlistRepository,
    AudioDownloadService? downloadService,
    AudioDownloadBackend? downloadBackend,
    Directory? paletteDirectory,
  }) => ProviderScope(
    overrides: [
      if (paletteDirectory != null)
        paletteDirectoryProvider.overrideWithValue(
          () async => paletteDirectory,
        ),
      if (downloadService != null)
        audioDownloadServiceProvider.overrideWithValue(downloadService),
      if (downloadBackend != null)
        audioDownloadBackendProvider.overrideWithValue(downloadBackend),
      audioPlayerServiceProvider.overrideWithValue(audioService ?? player),
      trackRepositoryProvider.overrideWithValue(trackRepository ?? repository),
      smartPlaylistRepositoryProvider.overrideWithValue(smart),
      isAndroidPlatformProvider.overrideWithValue(true),
      artworkCacheProvider.overrideWithValue(cache),
      artworkBackfillServiceProvider.overrideWithValue(backfill),
      playlistRepositoryProvider.overrideWithValue(
        playlistRepository ?? playlists,
      ),
      notificationPermissionGrantedProvider.overrideWithValue(
        notificationPermissionGranted,
      ),
      androidSystemSettingsProvider.overrideWithValue(systemSettings),
      portableFilePickerProvider.overrideWithValue(picker),
    ],
    child: paletteDirectory != null
        ? const AstraMusicApp()
        : MaterialApp(
            theme: buildAstraTheme(),
            darkTheme: buildAstraTheme(),
            themeMode: ThemeMode.dark,
            themeAnimationDuration: Duration.zero,
            home: const ResponsiveShell(),
          ),
  );

  Future<void> dispose() async {
    await player.dispose();
  }
}

final class _CancelPortablePicker implements PortableFilePicker {
  List<String>? requestedExtensions;

  @override
  Future<String?> pickFile(List<String> extensions) async {
    requestedExtensions = extensions;
    return null;
  }

  @override
  Future<String?> pickFolder() async => null;

  @override
  Future<bool> save(String name, Uint8List bytes, String mimeType) async =>
      false;
}

final class _FakeAndroidSystemSettings implements AndroidSystemSettings {
  int notificationSettingsCount = 0;
  int batterySettingsCount = 0;

  @override
  Future<bool> openAppNotificationSettings() async {
    notificationSettingsCount++;
    return true;
  }

  @override
  Future<void> openBatteryOptimizationSettings() async {
    batterySettingsCount++;
  }
}

final class _RecordingArtworkBackfill implements ArtworkBackfill {
  int runCount = 0;

  @override
  Future<void> runOnce() async => runCount++;
}

final class _FakePlaylistRepository implements PlaylistRepository {
  _FakePlaylistRepository(this.tracks);

  final List<Track> tracks;
  final markedPlayedIds = <int>[];
  Playlist get playlist => Playlist(
    id: 7,
    name: 'Playlist de prueba',
    trackCount: tracks.length,
    addedAt: DateTime(2026),
    createdAt: DateTime(2026),
    updatedAt: DateTime(2026),
  );
  Playlist get accentedPlaylist => Playlist(
    id: 8,
    name: 'Éxitos acústicos',
    trackCount: 0,
    addedAt: DateTime(2026, 2),
    createdAt: DateTime(2026, 2),
    updatedAt: DateTime(2026, 2),
  );

  @override
  Future<Playlist> create(String name) async => Playlist(
    id: 1,
    name: name.trim(),
    trackCount: 0,
    addedAt: DateTime(2026),
    createdAt: DateTime(2026),
    updatedAt: DateTime(2026),
  );

  @override
  Future<void> delete(int id) async {}

  @override
  Future<void> setCustomArtwork(int id, String? path) async {}

  @override
  Future<AddTracksResult> addTracks(int playlistId, List<int> trackIds) async =>
      AddTracksResult(added: trackIds.length, alreadyPresent: 0);

  @override
  Future<void> removeTrack(int playlistId, int trackId) async {}

  @override
  Future<void> move(int playlistId, int oldIndex, int newIndex) async {}

  @override
  Future<void> markPlayed(int id) async => markedPlayedIds.add(id);

  @override
  Stream<List<Playlist>> watchRecent(int limit) => Stream.value(const []);

  @override
  Future<List<Track>> coverTracks(int playlistId, {int limit = 4}) async =>
      tracks.take(limit).toList();

  @override
  Future<void> rename(int id, String name) async {}

  @override
  Stream<List<Playlist>> watchAll() =>
      Stream.value([playlist, accentedPlaylist]);

  @override
  Stream<Playlist?> watchById(int id) => Stream.value(playlist);

  @override
  Stream<List<Track>> watchTracks(int id) => Stream.value(tracks);
}

final class _FakeTrackRepository implements TrackRepository {
  _FakeTrackRepository(this.tracks);
  final List<Track> tracks;
  int clearCount = 0;
  @override
  Future<int> count() async => tracks.length;
  @override
  Future<void> deleteAll() async {}

  @override
  Future<Set<String>> excludedUris() async => const {};

  @override
  Future<void> excludeAndDelete(Track track) async {}

  @override
  Future<void> restoreExcluded(Set<String> uris) async {}

  @override
  Future<void> clearLibrary() async {
    clearCount++;
    tracks.clear();
  }

  @override
  Future<void> setFavorite(int id, bool favorite) async {}
  @override
  Stream<List<Track>> watchFavorites() =>
      Stream.value(tracks.where((track) => track.isFavorite).toList());

  @override
  Future<void> deleteByUris(Set<String> uris) async {}
  @override
  Future<Track?> getById(int id) async => null;
  @override
  Future<void> markUnavailable(Set<String> uris) async {}
  @override
  Future<void> setAvailability(Map<String, bool> availability) async {}
  @override
  Future<void> upsertAll(List<Track> tracks) async =>
      this.tracks.addAll(tracks);
  @override
  Stream<List<Track>> watchAll() => Stream.value(tracks);
  @override
  Stream<List<Track>> watchSearch(String query) => Stream.value(
    tracks
        .where(
          (track) => normalizeForSearch(
            '${track.title} ${track.artist ?? ''} ${track.album ?? ''}',
          ).contains(normalizeForSearch(query)),
        )
        .toList(),
  );
}

final class _FakeArtworkCache implements ArtworkCache {
  int clearCount = 0;

  @override
  Future<int> sizeBytes() async => 0;

  @override
  Future<void> clear() async => clearCount++;

  @override
  Future<void> deleteByKey(String key) async {}
}

final class _FakePlayer implements AudioPlayerService {
  final _playback = StreamController<AudioPlaybackState>.broadcast(sync: true);
  final _position = StreamController<Duration>.broadcast(sync: true);
  final _duration = StreamController<Duration?>.broadcast(sync: true);
  final _item = StreamController<AudioItem?>.broadcast(sync: true);
  final _queue = StreamController<List<Track>>.broadcast(sync: true);
  final _index = StreamController<int?>.broadcast(sync: true);
  final _shuffle = StreamController<bool>.broadcast(sync: true);
  final _repeat = StreamController<RepeatMode>.broadcast(sync: true);
  final _volume = StreamController<double>.broadcast(sync: true);
  double volume = 1;
  int playQueueCalls = 0;
  List<Track> _tracks = const [];
  var _trackIndex = 0;

  void seedTrack([List<Track>? tracks]) {
    _tracks = tracks ?? const [];
    _trackIndex = 0;
    if (_tracks.isNotEmpty) {
      _queue.add(List.of(_tracks));
      _index.add(0);
    }
    _item.add(
      AudioItem(
        path: _tracks.isEmpty ? 'file:///track-0.mp3' : _tracks.first.uri,
        title: _tracks.isEmpty ? 'Canción actual' : _tracks.first.title,
        artist: _tracks.isEmpty ? 'Artista actual' : _tracks.first.artist,
        duration: const Duration(minutes: 3),
        trackId: _tracks.isEmpty ? 0 : _tracks.first.id,
      ),
    );
    _duration.add(const Duration(minutes: 3));
    _playback.add(const AudioPlaybackState(AudioPlaybackStatus.paused));
  }

  void emitVolume(double value) {
    volume = value;
    _volume.add(value);
  }

  void emitPlaying() =>
      _playback.add(const AudioPlaybackState(AudioPlaybackStatus.playing));

  void emitShuffle(bool value) => _shuffle.add(value);

  void emitPosition(Duration value) => _position.add(value);

  @override
  Stream<AudioItem?> get currentItemStream => _item.stream;
  @override
  Stream<int?> get currentIndexStream => _index.stream;
  @override
  Stream<Duration?> get durationStream => _duration.stream;
  @override
  Stream<AudioPlaybackFailure> get failureStream => const Stream.empty();
  @override
  Stream<AudioPlaybackState> get playbackStateStream => _playback.stream;
  @override
  Stream<Duration> get positionStream => _position.stream;
  @override
  Stream<List<Track>> get queueStream => _queue.stream;
  @override
  Stream<RepeatMode> get repeatModeStream => _repeat.stream;
  @override
  Stream<bool> get shuffleEnabledStream => _shuffle.stream;
  @override
  Stream<double> get volumeStream => _volume.stream;
  @override
  Future<void> addToQueue(Track track) async {}
  @override
  Future<void> clearQueue() async {}
  @override
  Future<void> loadFile({required String path, required String title}) async {}
  @override
  Future<void> moveInQueue(int oldIndex, int newIndex) async {}
  @override
  Future<void> next() async {
    if (_tracks.isEmpty) return;
    _trackIndex = (_trackIndex + 1).clamp(0, _tracks.length - 1);
    final track = _tracks[_trackIndex];
    _index.add(_trackIndex);
    _item.add(
      AudioItem(
        path: track.uri,
        title: track.title,
        artist: track.artist,
        duration: track.duration,
        trackId: track.id,
      ),
    );
  }

  @override
  Future<void> pause() async {}
  @override
  Future<void> play() async {}
  @override
  Future<void> addToRow(List<Track> tracks) async {
    addedToRow.addAll(tracks.map((track) => track.title));
  }

  final addedToRow = <String>[];
  @override
  Future<void> playQueue(List<Track> tracks, {int startIndex = 0}) async {
    playQueueCalls++;
    _tracks = List.of(tracks);
    _trackIndex = startIndex;
    final track = tracks[startIndex];
    _queue.add(List.of(tracks));
    _index.add(startIndex);
    _item.add(
      AudioItem(
        path: track.uri,
        title: track.title,
        artist: track.artist,
        duration: track.duration,
        trackId: track.id,
      ),
    );
  }

  @override
  Future<void> previous() async {}
  @override
  Future<void> removeFromQueue(int index) async {}
  @override
  Future<void> seek(Duration position) async {}
  @override
  Future<void> setRepeatMode(RepeatMode mode) async => _repeat.add(mode);
  @override
  Future<void> setShuffle(bool enabled) async => _shuffle.add(enabled);
  @override
  Future<void> setVolume(double value) async => emitVolume(value);
  @override
  Future<void> skipToIndex(int index) async {}
  @override
  Future<void> stop() async {}

  Future<void> dispose() => Future.wait([
    _playback.close(),
    _position.close(),
    _duration.close(),
    _item.close(),
    _queue.close(),
    _index.close(),
    _shuffle.close(),
    _repeat.close(),
    _volume.close(),
  ]);
}

final class _FakeSmartPlaylistRepository implements SmartPlaylistRepository {
  @override
  Future<void> recordPlay(int trackId) async {}

  @override
  Stream<List<Track>> watch(SmartPlaylist playlist, {int limit = 100}) =>
      Stream.value(
        playlist == SmartPlaylist.neverPlayed
            ? []
            : [
                Track(
                  id: 1,
                  uri: 'file:///historia.mp3',
                  title: 'Historia',
                  dateAdded: DateTime(2026, 1, 1),
                ),
              ],
      );
}
