import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:just_audio/just_audio.dart';

final class RecordingAudioPlayer extends AudioPlayer {
  RecordingAudioPlayer();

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
  Stream<Duration> get positionStream => const Stream.empty();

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
