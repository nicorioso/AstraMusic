import 'dart:async';

import 'package:astramusic/core/platform/artwork_provider.dart';
import 'package:astramusic/features/library/domain/track.dart';
import 'package:astramusic/features/player/data/audio_handler_player_service.dart';
import 'package:astramusic/features/player/data/astra_audio_handler.dart';
import 'package:astramusic/features/player/data/queue_load_strategy.dart';
import 'package:audio_service/audio_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart';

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
        final player = _RecordingAudioPlayer();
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
    final player = _RecordingAudioPlayer();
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
    final player = _RecordingAudioPlayer();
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
    final player = _RecordingAudioPlayer();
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
      final player = _RecordingAudioPlayer();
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
      final player = _RecordingAudioPlayer();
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
    final player = _RecordingAudioPlayer();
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

final class _RecordingAudioPlayer extends AudioPlayer {
  _RecordingAudioPlayer();

  final _playbackEvents = StreamController<PlaybackEvent>.broadcast(sync: true);
  final _errors = StreamController<PlayerException>.broadcast(sync: true);
  final _indices = StreamController<int?>.broadcast(sync: true);
  final sources = <String>[];
  String? failingSourceId;
  int? _index;
  bool _playing = false;
  Duration _position = Duration.zero;
  int pauseCalls = 0;
  int stopCalls = 0;
  int disposeCalls = 0;

  @override
  Stream<PlaybackEvent> get playbackEventStream => _playbackEvents.stream;

  @override
  Stream<PlayerException> get errorStream => _errors.stream;

  @override
  Stream<Duration?> get durationStream => const Stream.empty();

  @override
  Stream<int?> get currentIndexStream => _indices.stream;

  @override
  Stream<SequenceState> get sequenceStateStream => const Stream.empty();

  @override
  Stream<double> get speedStream => const Stream.empty();

  @override
  Stream<ProcessingState> get processingStateStream => const Stream.empty();

  @override
  double get speed => 1;

  @override
  bool get playing => _playing;

  @override
  int? get currentIndex => _index;

  @override
  int? get nextIndex {
    final next = (_index ?? -1) + 1;
    return next < sources.length ? next : null;
  }

  @override
  Duration get position => _position;

  @override
  Duration get bufferedPosition => Duration.zero;

  @override
  ProcessingState get processingState => ProcessingState.idle;

  @override
  PlaybackEvent get playbackEvent => PlaybackEvent(currentIndex: _index);

  @override
  Future<Duration?> setAudioSources(
    List<AudioSource> audioSources, {
    bool preload = true,
    int? initialIndex,
    Duration? initialPosition,
    ShuffleOrder? shuffleOrder,
  }) async {
    sources
      ..clear()
      ..addAll(audioSources.map(_sourceId));
    await seek(initialPosition, index: initialIndex);
    return null;
  }

  @override
  Future<void> seek(Duration? position, {int? index}) async {
    _position = position ?? Duration.zero;
    if (index != null) {
      _index = index;
      _indices.add(index);
    }
  }

  @override
  Future<void> addAudioSource(AudioSource source) async {
    final id = _sourceId(source);
    if (id == failingSourceId) throw StateError('No se pudo añadir $id');
    sources.add(id);
    _index ??= 0;
  }

  @override
  Future<void> moveAudioSource(int currentIndex, int newIndex) async {
    sources.insert(newIndex, sources.removeAt(currentIndex));
  }

  String _sourceId(AudioSource source) =>
      ((source as IndexedAudioSource).tag as MediaItem).id;

  @override
  Future<void> play() async {
    _playing = true;
  }

  @override
  Future<void> pause() async {
    _playing = false;
    pauseCalls++;
  }

  @override
  Future<void> stop() async {
    stopCalls++;
  }

  @override
  Future<void> dispose() async {
    disposeCalls++;
  }

  void emitPlayerError(PlayerException error) => _errors.add(error);

  Future<void> closeTestStreams() async {
    await _playbackEvents.close();
    await _errors.close();
    await _indices.close();
  }
}
