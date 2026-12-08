import 'dart:async';

import 'package:astramusic/core/platform/artwork_provider.dart';
import 'package:astramusic/features/library/domain/track.dart';
import 'package:astramusic/features/player/data/audio_handler_player_service.dart';
import 'package:astramusic/features/player/data/astra_audio_handler.dart';
import 'package:astramusic/features/player/data/queue_load_strategy.dart';
import 'package:audio_service/audio_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart';

import '../../../support/recording_audio_player.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const original = [
    MediaItem(id: 'a', title: 'A'),
    MediaItem(id: 'b', title: 'B'),
    MediaItem(id: 'c', title: 'C'),
  ];
  const first = MediaItem(id: 'x', title: 'X');
  const second = MediaItem(id: 'y', title: 'Y');
  const third = MediaItem(id: 'z', title: 'Z');

  for (final shuffle in [false, true]) {
    test(
      'respeta la fila y continúa la playlist (aleatorio: $shuffle)',
      () async {
        final player = RecordingAudioPlayer();
        final handler = AstraAudioHandler(player: player);
        addTearDown(() async {
          await handler.dispose();
          await player.closeTestStreams();
        });

        await handler.loadQueue(original);
        if (shuffle) await handler.setShuffleMode(AudioServiceShuffleMode.all);
        await handler.play();
        final remainder = player.sources.skip(1).toList();
        const position = Duration(seconds: 25);
        await player.seek(position);

        await Future.wait([
          handler.addToRow([first]),
          handler.addToRow([second, first]),
        ]);
        expect(player.sources, ['a', 'x', 'y', 'x', ...remainder]);
        expect(handler.mediaItem.value?.id, 'a');
        expect(player.position, position);

        await handler.skipToNext();
        expect(handler.mediaItem.value?.id, 'x');
        await player.seek(position);
        await handler.addToRow([third]);
        expect(player.sources, ['a', 'x', 'y', 'x', 'z', ...remainder]);
        expect(handler.mediaItem.value?.id, 'x');
        expect(player.position, position);
        expect(player.playing, isTrue);

        for (final expected in ['y', 'x', 'z', ...remainder]) {
          await handler.skipToNext();
          expect(handler.mediaItem.value?.id, expected);
        }
      },
    );
  }

  test('mantiene pendientes al alternar aleatorio y los limpia al cargar otra cola', () async {
    final player = RecordingAudioPlayer();
    final handler = AstraAudioHandler(player: player);
    addTearDown(() async {
      await handler.dispose();
      await player.closeTestStreams();
    });

    await handler.addToRow([first, second]);
    expect(player.sources, ['x', 'y']);
    expect(player.playing, isFalse);

    await handler.loadQueue(original);
    await handler.addToRow([first, second]);
    await handler.setShuffleMode(AudioServiceShuffleMode.all);
    expect(player.sources.take(3), ['a', 'x', 'y']);
    await handler.setShuffleMode(AudioServiceShuffleMode.none);
    expect(player.sources, ['a', 'x', 'y', 'b', 'c']);

    await handler.loadQueue([first, second]);
    await handler.addToRow([third]);
    expect(player.sources, ['x', 'z', 'y']);
  });

  test('revierte una inserción parcial y conserva la fila anterior', () async {
    final player = RecordingAudioPlayer();
    final handler = AstraAudioHandler(player: player);
    addTearDown(() async {
      await handler.dispose();
      await player.closeTestStreams();
    });

    await handler.loadQueue(original);
    await handler.addToRow([first]);
    const position = Duration(seconds: 25);
    await player.seek(position);
    player.failingSourceId = third.id;

    await expectLater(handler.addToRow([second, third]), throwsStateError);
    expect(player.sources, ['a', 'x', 'b', 'c']);
    expect(handler.mediaItem.value?.id, 'a');
    expect(player.position, position);

    await handler.addToRow([second]);
    expect(player.sources, ['a', 'x', 'y', 'b', 'c']);
  });

  test('serializa controles externos detrás de una carga en curso', () async {
    final player = RecordingAudioPlayer();
    final strategy = _BlockingQueueLoadStrategy();
    final handler = AstraAudioHandler(
      player: player,
      queueLoadStrategy: strategy,
    );
    addTearDown(() async {
      await handler.dispose();
      await player.closeTestStreams();
    });

    final load = handler.loadQueue(const [MediaItem(id: 'uno', title: 'Uno')]);
    await strategy.started.future;
    final pause = handler.pause();
    await Future<void>.delayed(Duration.zero);

    expect(player.pauseCalls, 0);

    strategy.release.complete();
    await Future.wait([load, pause]);
    expect(player.pauseCalls, 1);
  });

  test(
    'serializa fallos del reproductor detrás de la mutación activa',
    () async {
      final player = RecordingAudioPlayer();
      await player.seek(Duration.zero, index: 0);
      final strategy = _BlockingQueueLoadStrategy();
      final handler = AstraAudioHandler(
        player: player,
        queueLoadStrategy: strategy,
      );
      addTearDown(() async {
        await handler.dispose();
        await player.closeTestStreams();
      });

      final load = handler.loadQueue(const [
        MediaItem(id: 'uno', title: 'Uno'),
      ]);
      await strategy.started.future;
      player.emitPlayerError(PlayerException(1, 'archivo dañado', 0));
      await Future<void>.delayed(Duration.zero);

      expect(player.pauseCalls, 0);

      strategy.release.complete();
      await load;
      await Future<void>.delayed(Duration.zero);
      expect(player.pauseCalls, 1);
    },
  );

  test(
    'onTaskRemoved detiene audio y conserva el handler utilizable',
    () async {
      final player = RecordingAudioPlayer();
      final handler = AstraAudioHandler(player: player);
      addTearDown(() async {
        await handler.dispose();
        await player.closeTestStreams();
      });

      await handler.onTaskRemoved();

      expect(player.stopCalls, 1);
      expect(player.disposeCalls, 0);
      await handler.pause();
      expect(player.pauseCalls, 1);
    },
  );

  test('el servicio cancela carátulas pendientes al desmontarse', () async {
    final player = RecordingAudioPlayer();
    final handler = AstraAudioHandler(player: player);
    final artwork = _BlockingArtworkProvider();
    final service = AudioHandlerPlayerService(
      handler,
      artworkProvider: artwork,
    );
    addTearDown(player.closeTestStreams);

    handler.mediaItem.add(const MediaItem(id: 'uno', title: 'Uno'));
    await artwork.started.future;
    await service.dispose();
    handler.mediaItem.add(const MediaItem(id: 'dos', title: 'Dos'));
    artwork.release.complete('/ruta/que/no-debe-aplicarse.jpg');
    await Future<void>.delayed(Duration.zero);

    expect(artwork.calls, 1);
    expect(player.disposeCalls, 1);
  });
}

final class _BlockingArtworkProvider implements ArtworkProvider {
  final started = Completer<void>();
  final release = Completer<String?>();
  int calls = 0;

  @override
  Future<String?> artworkFor(Track track, {required int size}) {
    calls++;
    started.complete();
    return release.future;
  }
}

final class _BlockingQueueLoadStrategy implements QueueLoadStrategy {
  final started = Completer<void>();
  final release = Completer<void>();

  @override
  Future<Duration?> load(
    AudioPlayer player,
    List<AudioSource> sources, {
    required int startIndex,
    required Duration initialPosition,
  }) async {
    started.complete();
    await release.future;
    return null;
  }
}
