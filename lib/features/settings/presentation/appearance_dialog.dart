import 'package:astramusic/core/theme/astra_colors.dart';
import 'package:astramusic/core/theme/astra_palette.dart';
import 'package:astramusic/core/theme/astra_palette_controller.dart';
import 'package:astramusic/core/theme/astra_theme.dart';
import 'package:astramusic/core/theme/astra_theme_catalog.dart';
import 'package:astramusic/features/settings/presentation/appearance_editor.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

Future<void> showAppearanceDialog(BuildContext context, WidgetRef ref) async {
  await ref.read(astraThemesProvider.notifier).restore();
  if (!context.mounted) return;
  await showDialog<void>(
    context: context,
    builder: (context) => const _AppearanceDialog(),
  );
}

enum _ThemeAction { rename, delete }

class _AppearanceDialog extends ConsumerStatefulWidget {
  const _AppearanceDialog();

  @override
  ConsumerState<_AppearanceDialog> createState() => _AppearanceDialogState();
}

class _AppearanceDialogState extends ConsumerState<_AppearanceDialog> {
  bool _busy = false;
  bool _failed = false;

  Future<void> _run(
    Future<void> Function(AstraPaletteController) action,
  ) async {
    final controller = ref.read(astraThemesProvider.notifier);
    setState(() {
      _busy = true;
      _failed = false;
    });
    try {
      await action(controller);
    } on Exception {
      if (mounted) _failed = true;
    } finally {
      controller.discard();
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _manage(AstraThemeEntry theme, _ThemeAction action) =>
      _run((controller) async {
        if (action == _ThemeAction.rename) {
          final name = await askThemeName(context, theme: theme);
          if (mounted && name != null) await controller.rename(theme, name);
          return;
        }
        final catalog = ref.read(astraThemesProvider);
        final active = catalog.activeId == theme.id;
        final dialogTheme = _readableTheme(context, catalog.colors);
        final confirmed = await showDialog<bool>(
          context: context,
          builder: (context) => Theme(
            data: dialogTheme,
            child: AlertDialog(
              title: Text('¿Eliminar ${theme.name}?'),
              content: Text(
                active
                    ? 'Se eliminará el tema y se activará Gargantua.'
                    : 'Se eliminará de Mis temas.',
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(context).pop(false),
                  child: const Text('Cancelar'),
                ),
                FilledButton(
                  onPressed: () => Navigator.of(context).pop(true),
                  child: const Text('Eliminar tema'),
                ),
              ],
            ),
          ),
        );
        if (mounted && confirmed == true) await controller.delete(theme);
      });

  Widget _tile(
    AstraThemeEntry theme, {
    required bool active,
    bool custom = false,
  }) => ListTile(
    key: ValueKey('theme-${theme.id}'),
    contentPadding: EdgeInsets.zero,
    title: Text(theme.name),
    subtitle: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (active) const Text('Tema activo'),
        _PaletteSample(colors: theme.colors),
      ],
    ),
    trailing: custom
        ? PopupMenuButton<_ThemeAction>(
            tooltip: 'Opciones de ${theme.name}',
            enabled: !_busy,
            onSelected: (action) => _manage(theme, action),
            itemBuilder: (context) => const [
              PopupMenuItem(
                value: _ThemeAction.rename,
                child: Text('Renombrar'),
              ),
              PopupMenuItem(
                value: _ThemeAction.delete,
                child: Text('Eliminar'),
              ),
            ],
          )
        : null,
    onTap: _busy
        ? null
        : () => _run((controller) async {
            controller.preview(theme.colors);
            await showDialog<void>(
              context: context,
              builder: (context) =>
                  _ThemePreview(theme: theme, editable: custom),
            );
          }),
  );

  @override
  Widget build(BuildContext context) {
    final catalog = ref.watch(astraThemesProvider);
    final dialogTheme = _readableTheme(context, catalog.colors);
    return PopScope(
      canPop: !_busy,
      child: Theme(
        data: dialogTheme,
        child: AlertDialog(
          title: const Text('Apariencia'),
          scrollable: true,
          content: SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Temas predefinidos',
                  style: dialogTheme.textTheme.titleSmall,
                ),
                for (final theme in builtInThemes)
                  _tile(theme, active: catalog.activeId == theme.id),
                const Divider(),
                Text('Mis temas', style: dialogTheme.textTheme.titleSmall),
                for (final theme in catalog.custom)
                  _tile(
                    theme,
                    active: catalog.activeId == theme.id,
                    custom: true,
                  ),
                Align(
                  alignment: Alignment.centerLeft,
                  child: OutlinedButton.icon(
                    onPressed: _busy
                        ? null
                        : () => _run((controller) async {
                            controller.preview(catalog.active.colors);
                            await showPaletteEditor(context);
                          }),
                    icon: const Icon(Icons.add),
                    label: const Text('Crear tema'),
                  ),
                ),
                if (_failed)
                  const Text('No se pudo guardar. Intenta de nuevo.'),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: _busy ? null : () => Navigator.of(context).pop(),
              child: const Text('Cerrar'),
            ),
          ],
        ),
      ),
    );
  }
}

class _ThemePreview extends ConsumerStatefulWidget {
  const _ThemePreview({required this.theme, required this.editable});

  final AstraThemeEntry theme;
  final bool editable;

  @override
  ConsumerState<_ThemePreview> createState() => _ThemePreviewState();
}

class _ThemePreviewState extends ConsumerState<_ThemePreview> {
  bool _busy = false;
  bool _failed = false;

  Future<void> _act({required bool edit}) async {
    final controller = ref.read(astraThemesProvider.notifier);
    final navigator = Navigator.of(context);
    setState(() {
      _busy = true;
      _failed = false;
    });
    try {
      if (edit) {
        final saved = await showPaletteEditor(
          context,
          theme: widget.theme,
          editable: widget.editable,
        );
        if (!mounted) return;
        if (saved != true) {
          controller.preview(widget.theme.colors);
          return;
        }
      } else {
        await controller.apply(widget.theme);
      }
      if (mounted) navigator.pop();
    } on Exception {
      if (mounted) _failed = true;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = ref.watch(astraPaletteProvider);
    return PopScope(
      canPop: !_busy,
      child: Theme(
        data: _readableTheme(context, colors),
        child: AlertDialog(
          title: Text('Vista previa de ${widget.theme.name}'),
          scrollable: true,
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _PaletteSample(colors: widget.theme.colors),
              if (paletteContrastWarnings(colors).isNotEmpty)
                const Text('Algunas combinaciones tienen contraste bajo.'),
              if (_failed) const Text('No se pudo aplicar. Intenta de nuevo.'),
            ],
          ),
          actions: [
            TextButton(
              onPressed: _busy ? null : () => Navigator.of(context).pop(),
              child: const Text('Cancelar'),
            ),
            OutlinedButton(
              onPressed: _busy ? null : () => _act(edit: true),
              child: const Text('Editar'),
            ),
            FilledButton(
              onPressed: _busy ? null : () => _act(edit: false),
              child: const Text('Aplicar'),
            ),
          ],
        ),
      ),
    );
  }
}

ThemeData _readableTheme(BuildContext context, AstraColors colors) =>
    paletteContrastWarnings(colors).isEmpty
    ? Theme.of(context)
    : buildAstraTheme();

class _PaletteSample extends StatelessWidget {
  const _PaletteSample({required this.colors});

  final AstraColors colors;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Wrap(
        spacing: 4,
        children: [
          for (final role in PaletteRole.values)
            DecoratedBox(
              decoration: BoxDecoration(
                color: role.colorOf(colors),
                border: Border.all(color: context.astraColors.divider),
                borderRadius: BorderRadius.circular(4),
              ),
              child: const SizedBox(width: 22, height: 16),
            ),
        ],
      ),
    ),
  );
}
