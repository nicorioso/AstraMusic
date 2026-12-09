# AstraMusic
Reproductor de música LOCAL, gratuito. Versión 1.3.0+5; distribución para Android y Linux x86-64. Windows conserva soporte de compilación y su distribución está aplazada. Flutter 3.47.x / Dart 3.13.x (no actualizar SDK).
Consulta [el historial](docs/historial-agents.md) y [el changelog](CHANGELOG.md) cuando necesites contexto de versiones.

## Respuesta
- Español. Informe final ≤10 líneas: qué cambió, resultado de analyze/test, dudas. No pegues diffs ni logs.

## Ahorro de tokens
- No leas *.g.dart, build/, .dart_tool/, pubspec.lock ni docs/ salvo que la tarea lo exija.
- Busca con rg y lee solo los archivos necesarios. No audites todo lib/.
- Salida silenciosa: `flutter analyze --no-pub`, `flutter test --reporter failures-only`, y `| tail -n 30` en comandos largos.
- Por tarea ejecuta SOLO analyze y test. Builds (linux/apk) solo si la tarea lo pide.
- Publicar el APK firmado y el paquete Linux x86-64 con `install.sh` y SHA-256
  según [la guía de publicación](docs/release.md). Mantener `android/key.properties`
  y el almacén de claves fuera de Git.

## Reglas
- el arranque nunca depende de archivos del usuario; restauraciones y verificaciones corren tras el primer frame y con try/catch.
- diálogos y paneles: contenido acotado y contexts capturados antes de await; todo flujo de UI tiene test por su camino real, no solo con fakes.
- Sin sudo. No ejecutes la app. No compiles Windows.
- Dependencias solo con `flutter pub add`; no inventes APIs: lee el paquete en ~/.pub-cache. permission_handler fijado en 12.0.3.
- Un commit pequeño por tarea; nunca commitear secretos.
- Si algo falla, repórtalo; no lo sustituyas en silencio. Cada bug corregido lleva un test.

## Arquitectura
lib/core (platform, db, utils) y lib/features (library, player, playlists, settings). Riverpod 3.x, drift, just_audio + audio_service.
- Playlists usa modelos/repositorios de dominio; la UI nunca recibe filas de drift.
- `SmartPackageService` mantiene `.amplaylist` como ZIP con `playlist.json`
  versión 1, `audio/` e imágenes opcionales en `images/`; validar rutas y
  referencias al importar y preservar el rollback ante errores.
- La navegación admite destinos de playlist y conserva una pila simple en escritorio.
- pantallas secundarias en móvil viven dentro del shell (pila del provider); solo el reproductor completo es ruta aparte.
- UI no usa tipos de drift. Lo específico de plataforma va detrás de interfaces en core/platform.
- Usa la extensión `AstraColors` del tema global en `lib/core/theme`. Gargantua es el predeterminado; conserva la restauración del catálogo y el descarte de vistas previas.
- Los fondos decorativos van en Stack, nunca envolviendo el contenido con altura fija.
- La raíz responsive usa `DesktopShell` y `MobileShell` con navegación Riverpod.
- Selección múltiple: pulsación prolongada y toque en móvil; Ctrl/Cmd y Shift en
  escritorio. Atajos del shell mediante `Shortcuts`/`Actions`.
- Ventana de Linux/Windows sin marco mediante `DesktopWindowController` y
  `DesktopWindowFrame`; probar arrastre, doble clic y controles con el puerto.
- Breakpoint único: escritorio desde 840 dp; móvil por debajo de 840 dp.
- La rejilla de Inicio muestra hasta 8 playlists: recientes primero; si faltan,
  favoritos y luego las más nuevas por creación, sin duplicados.
- El color dinámico se cachea por carátula, se oscurece y solo se usa con contraste ≥ 4,5; en otro caso usa el fondo del tema vigente.
- Descargas de YouTube: `AudioDownloadBackend` separa escritorio (`yt-dlp`/FFmpeg en PATH) de Android (canal Kotlin con motor integrado). `AudioDownloadService` valida rutas y duplicados, guarda audio/carátulas en soporte privado y revierte archivos nuevos ante error; `AudioDownloadController` expone el flujo por Riverpod. Playlists: hasta dos trabajos en escritorio, uno en Android, con errores por pista y rollback de la playlist si falla `addTracks`. Guía: `docs/guia-descargas-youtube.md`.
- Toda animación de UI respeta `MediaQuery.disableAnimations` y evita reconstrucciones por ticks fuera del widget de progreso.
- Toda pantalla a pantalla completa tiene botón visible de salida y Escape en escritorio.
- Cambio de esquema: migración con backfill + test + build_runner + commitear lo generado.

## Audio (no romper)
- Conserva la fila manual FIFO de `ManualQueueOrder` al alternar aleatorio y continúa la cola vigente después de consumirla.
- InterruptionPolicy es pura y concentra pausas, reanudación y ducking; los plugins solo traducen eventos.
- Nunca solicitar REQUEST_IGNORE_BATTERY_OPTIMIZATIONS; solo abrir los ajustes del sistema.
- Aleatorio = permutación manual de la cola; NUNCA setShuffleModeEnabled/shuffle() (media_kit lo ignora). No ConcatenatingAudioSource.
- Slider: seek SOLO en onChangeEnd; seeks pendientes se coalescen (gana el último).
- Errores: fatales (canción actual) saltan a la siguiente; no fatales muestran mensaje y NO deshabilitan controles.
- Búsqueda: usar search_text y normalizeForSearch; orden por sort_title.
- Borrar es solo de la app; excluded_uris evita que los escaneos revivan canciones.
- Favoritos: `is_favorite` es verdadero si y solo si `favorited_at` no es nulo.
- Playlists: `markPlayed` registra el inicio desde una playlist y `watchRecent` excluye las nunca reproducidas.

Diseño: docs/diseno-ui.md (leer solo en tareas de UI)

Iconos de la app: regenerar con `dart run flutter_launcher_icons`.
