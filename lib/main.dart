import 'dart:async';
import 'dart:io';
import 'dart:ui';

import 'package:astramusic/core/db/app_database.dart';
import 'package:astramusic/core/diagnostics/performance_diagnostics.dart';
import 'package:astramusic/core/platform/artwork_provider.dart';
import 'package:astramusic/core/platform/desktop_window.dart';
import 'package:astramusic/core/platform/track_availability.dart';
import 'package:astramusic/core/theme/astra_palette_controller.dart';
import 'package:astramusic/core/theme/astra_theme.dart';
import 'package:astramusic/core/widgets/responsive_shell.dart';
import 'package:astramusic/core/widgets/desktop_window_frame.dart';
import 'package:astramusic/features/library/data/drift_track_repository.dart';
import 'package:astramusic/features/library/presentation/library_providers.dart';
import 'package:astramusic/features/player/application/playback_persistence_coordinator.dart';
import 'package:astramusic/features/player/data/astra_audio_handler.dart';
import 'package:astramusic/features/player/data/audio_handler_player_service.dart';
import 'package:astramusic/features/player/data/drift_playback_state_repository.dart';
import 'package:astramusic/features/player/presentation/player_controller.dart';
import 'package:audio_service/audio_service.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:just_audio_media_kit/just_audio_media_kit.dart';
import 'package:permission_handler/permission_handler.dart';

final _playbackMessengerKey = GlobalKey<ScaffoldMessengerState>();
const _desktopWindow = SystemDesktopWindowController();
bool _desktopWindowConfigured = false;

void main() {
  runZonedGuarded(() async {
    PerformanceDiagnostics.instance.startStartup();
    WidgetsFlutterBinding.ensureInitialized();
    if (Platform.isAndroid) {
      PaintingBinding.instance.imageCache.maximumSizeBytes = 64 * 1024 * 1024;
    }
    FlutterError.onError = (details) {
      _logStartupError(details.exception, details.stack ?? StackTrace.current);
      FlutterError.presentError(details);
    };
    PlatformDispatcher.instance.onError = (error, stack) {
      _logStartupError(error, stack);
      return true;
    };
    if (Platform.isLinux || Platform.isWindows) {
      try {
        await _desktopWindow.initialize();
        _desktopWindowConfigured = true;
      } catch (error, stack) {
        _logStartupError(error, stack);
      }
    }
    runApp(const StartupGate(initializer: initializeAstraMusic));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      PerformanceDiagnostics.instance.recordFirstFrame();
    });
  }, _logStartupError);
}

@visibleForTesting
Future<StartupResources> initializeAstraMusic() async {
  AppDatabase? database;
  AstraAudioHandler? handler;
  AudioHandlerPlayerService? playerService;
  PlaybackPersistenceCoordinator? persistence;
  try {
    if (Platform.isLinux || Platform.isWindows) {
      JustAudioMediaKit.ensureInitialized();
    }
    final notificationPermissionGranted =
        await _requestNotificationPermission();
    handler = await AudioService.init<AstraAudioHandler>(
      builder: AstraAudioHandler.new,
      config: const AudioServiceConfig(
        androidNotificationChannelId: 'com.nicorioso.astramusic.channel.audio',
        androidNotificationChannelName: 'AstraMusic',
        androidNotificationChannelDescription: 'Reproducción de audio local',
        androidNotificationIcon: 'drawable/ic_stat_astramusic',
        androidNotificationOngoing: false,
        androidStopForegroundOnPause: true,
      ),
    );
    await handler.configureAudioSession();
    final artworkProvider = CachedArtworkProvider();
    playerService = AudioHandlerPlayerService(
      handler,
      artworkProvider: artworkProvider,
    );
    database = AppDatabase();
    await database.customSelect('SELECT 1').getSingle();
    persistence = PlaybackPersistenceCoordinator(
      playerService,
      DriftPlaybackStateRepository(database),
      onQueueSaveFailure: () => showQueueSaveFailure(_playbackMessengerKey),
    );
    unawaited(
      persistence.start().catchError(
        (Object error, StackTrace stack) => _logStartupError(error, stack),
      ),
    );
    unawaited(
      TrackAvailabilityService(DriftTrackRepository(database))
          .refresh()
          .catchError(
            (Object error, StackTrace stack) => _logStartupError(error, stack),
          ),
    );
    return StartupResources(
      database: database,
      playerService: playerService,
      artworkProvider: artworkProvider,
      persistence: persistence,
      notificationPermissionGranted: notificationPermissionGranted,
    );
  } catch (error, stackTrace) {
    try {
      await persistence?.dispose();
    } catch (cleanupError, cleanupStackTrace) {
      _logStartupError(cleanupError, cleanupStackTrace);
    }
    try {
      if (playerService != null) {
        await playerService.dispose();
      } else {
        await handler?.dispose();
      }
    } catch (cleanupError, cleanupStackTrace) {
      _logStartupError(cleanupError, cleanupStackTrace);
    }
    try {
      await database?.close();
    } catch (cleanupError, cleanupStackTrace) {
      _logStartupError(cleanupError, cleanupStackTrace);
    }
    Error.throwWithStackTrace(error, stackTrace);
  }
}

@visibleForTesting
final class StartupResources {
  StartupResources({
    required this.database,
    required this.playerService,
    required this.artworkProvider,
    required this.persistence,
    required this.notificationPermissionGranted,
  });

  final AppDatabase database;
  final AudioHandlerPlayerService playerService;
  final ArtworkProvider artworkProvider;
  final PlaybackPersistenceCoordinator persistence;
  final bool notificationPermissionGranted;
  Future<void>? _disposeFuture;

  Future<void> dispose() => _disposeFuture ??= _dispose();

  Future<void> _dispose() async {
    try {
      await persistence.dispose();
    } finally {
      try {
        await playerService.dispose();
      } finally {
        await database.close();
      }
    }
  }
}

@visibleForTesting
class StartupGate extends StatefulWidget {
  const StartupGate({required this.initializer, super.key});

  final Future<StartupResources> Function() initializer;

  @override
  State<StartupGate> createState() => _StartupGateState();
}

class _StartupGateState extends State<StartupGate> {
  StartupResources? _resources;
  Object? _error;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _initialize());
  }

  Future<void> _initialize() async {
    if (!_loading) setState(() => _loading = true);
    setState(() => _error = null);
    try {
      final resources = await widget.initializer().timeout(
        const Duration(seconds: 15),
      );
      if (!mounted) {
        await resources.dispose();
        return;
      }
      setState(() {
        _resources = resources;
        _loading = false;
      });
    } catch (error, stack) {
      _logStartupError(error, stack);
      if (!mounted) return;
      setState(() {
        _error = error;
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final resources = _resources;
    if (resources != null) {
      return ProviderScope(
        overrides: [
          audioPlayerServiceProvider.overrideWithValue(resources.playerService),
          notificationPermissionGrantedProvider.overrideWithValue(
            resources.notificationPermissionGranted,
          ),
          artworkProviderProvider.overrideWithValue(resources.artworkProvider),
          appDatabaseProvider.overrideWithValue(resources.database),
        ],
        child: PlaybackLifecycle(
          resources: resources,
          child: const AstraMusicApp(),
        ),
      );
    }
    return MaterialApp(
      title: 'AstraMusic',
      theme: buildAstraTheme(),
      darkTheme: buildAstraTheme(),
      themeMode: ThemeMode.dark,
      builder: _buildDesktopWindowFrame,
      home: _error == null
          ? const Scaffold(body: Center(child: CircularProgressIndicator()))
          : StartupErrorScreen(error: _error!, onRetry: _initialize),
    );
  }
}

@visibleForTesting
class StartupErrorScreen extends StatelessWidget {
  const StartupErrorScreen({
    required this.error,
    required this.onRetry,
    super.key,
  });

  final Object error;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.error_outline, size: 48),
            const SizedBox(height: 16),
            Text(
              'No fue posible iniciar AstraMusic.\n$error',
              key: const Key('startup-error-message'),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 16),
            FilledButton(
              key: const Key('startup-retry-button'),
              onPressed: onRetry,
              child: const Text('Reintentar'),
            ),
          ],
        ),
      ),
    ),
  );
}

class PlaybackLifecycle extends ConsumerStatefulWidget {
  const PlaybackLifecycle({
    required this.resources,
    required this.child,
    super.key,
  });

  final StartupResources resources;
  final Widget child;

  @override
  ConsumerState<PlaybackLifecycle> createState() => _PlaybackLifecycleState();
}

class _PlaybackLifecycleState extends ConsumerState<PlaybackLifecycle> {
  late final AppLifecycleListener _listener;

  @override
  void initState() {
    super.initState();
    _listener = AppLifecycleListener(
      onResume: () =>
          ref.read(appForegroundProvider.notifier).setForeground(true),
      onInactive: () =>
          ref.read(appForegroundProvider.notifier).setForeground(false),
      onPause: () {
        ref.read(appForegroundProvider.notifier).setForeground(false);
        unawaited(widget.resources.persistence.flush());
      },
      onDetach: () {
        ref.read(appForegroundProvider.notifier).setForeground(false);
        unawaited(widget.resources.persistence.flush());
      },
    );
  }

  @override
  void dispose() {
    _listener.dispose();
    unawaited(widget.resources.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

Future<bool> _requestNotificationPermission() async {
  if (!Platform.isAndroid) return true;
  try {
    final status = await Permission.notification.request();
    return status.isGranted;
  } catch (_) {
    return false;
  }
}

void _logStartupError(Object error, StackTrace stack) {
  if (kDebugMode) debugPrint('AstraMusic: $error\n$stack');
}

class AstraMusicApp extends ConsumerStatefulWidget {
  const AstraMusicApp({super.key});

  @override
  ConsumerState<AstraMusicApp> createState() => _AstraMusicAppState();
}

class _AstraMusicAppState extends ConsumerState<AstraMusicApp> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(ref.read(astraPaletteProvider.notifier).restore());
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = buildAstraTheme(ref.watch(astraPaletteProvider));
    return MaterialApp(
      title: 'AstraMusic',
      scaffoldMessengerKey: _playbackMessengerKey,
      theme: theme,
      darkTheme: theme,
      themeMode: ThemeMode.dark,
      themeAnimationDuration: Duration.zero,
      builder: _buildDesktopWindowFrame,
      home: const ResponsiveShell(),
    );
  }
}

Widget _buildDesktopWindowFrame(BuildContext context, Widget? child) {
  if (!_desktopWindowConfigured) return child ?? const SizedBox.shrink();
  return DesktopWindowFrame(
    window: _desktopWindow,
    child: child ?? const SizedBox.shrink(),
  );
}

void showQueueSaveFailure(GlobalKey<ScaffoldMessengerState> messengerKey) {
  messengerKey.currentState?.showSnackBar(
    const SnackBar(
      content: Text('No se pudo guardar la cola de reproducción.'),
    ),
  );
}
