import 'package:astramusic/core/theme/astra_colors.dart';
import 'package:astramusic/core/theme/astra_palette.dart';
import 'package:astramusic/core/theme/astra_palette_controller.dart';
import 'package:astramusic/core/theme/astra_theme.dart';
import 'package:astramusic/core/theme/astra_theme_catalog.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

Future<bool?> showPaletteEditor(
  BuildContext context, {
  AstraThemeEntry? theme,
  bool editable = false,
}) => showDialog<bool>(
  context: context,
  builder: (context) => _AppearanceEditor(theme: theme, editable: editable),
);

class _AppearanceEditor extends ConsumerStatefulWidget {
  const _AppearanceEditor({required this.theme, required this.editable});

  final AstraThemeEntry? theme;
  final bool editable;

  @override
  ConsumerState<_AppearanceEditor> createState() => _AppearanceEditorState();
}

class _AppearanceEditorState extends ConsumerState<_AppearanceEditor> {
  final _hex = TextEditingController();
  final _invalidRoles = <PaletteRole, String>{};
  PaletteRole _role = PaletteRole.background;
  late HSLColor _picker;
  bool _saving = false;
  bool _saveFailed = false;

  @override
  void initState() {
    super.initState();
    _syncField(ref.read(astraPaletteProvider));
  }

  @override
  void dispose() {
    _hex.dispose();
    super.dispose();
  }

  void _syncField(AstraColors colors) {
    final color = _role.colorOf(colors);
    _picker = HSLColor.fromColor(color);
    _hex.text = _invalidRoles[_role] ?? paletteHex(color);
  }

  void _editHex(String value, AstraColors colors) {
    final color = parsePaletteHex(value);
    setState(() {
      if (color == null) {
        _invalidRoles[_role] = value;
        return;
      }
      _invalidRoles.remove(_role);
      _picker = HSLColor.fromColor(color);
      ref
          .read(astraThemesProvider.notifier)
          .preview(_role.apply(colors, color));
    });
  }

  void _pick(HSLColor value, AstraColors colors) {
    final color = value.toColor();
    setState(() {
      _picker = value;
      _invalidRoles.remove(_role);
      _hex.text = paletteHex(color);
      ref
          .read(astraThemesProvider.notifier)
          .preview(_role.apply(colors, color));
    });
  }

  Future<void> _save({required bool copy}) async {
    final navigator = Navigator.of(context);
    final controller = ref.read(astraThemesProvider.notifier);
    final name = copy ? await askThemeName(context) : null;
    if (!mounted || (copy && name == null)) return;
    setState(() {
      _saving = true;
      _saveFailed = false;
    });
    try {
      if (name == null) {
        await controller.saveChanges(widget.theme!);
      } else {
        await controller.saveNew(name);
      }
      if (mounted) navigator.pop(true);
    } on Exception {
      if (mounted) {
        setState(() {
          _saving = false;
          _saveFailed = true;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = ref.watch(astraPaletteProvider);
    final warnings = paletteContrastWarnings(colors);
    final editorTheme = warnings.isEmpty
        ? Theme.of(context)
        : buildAstraTheme();
    final editorColors = editorTheme.extension<AstraColors>() ?? colors;
    return PopScope(
      canPop: !_saving,
      child: Shortcuts(
        shortcuts: const {
          SingleActivator(LogicalKeyboardKey.escape): DismissIntent(),
        },
        child: Actions(
          actions: {
            DismissIntent: CallbackAction<DismissIntent>(
              onInvoke: (_) {
                if (!_saving) Navigator.of(context).pop();
                return null;
              },
            ),
          },
          child: Theme(
            data: editorTheme,
            child: AlertDialog(
              title: Text(
                widget.theme == null
                    ? 'Crear tema'
                    : 'Editar paleta · ${widget.theme!.name}',
              ),
              scrollable: true,
              content: SizedBox(
                width: 400,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    DropdownButton<PaletteRole>(
                      isExpanded: true,
                      value: _role,
                      onChanged: _saving
                          ? null
                          : (role) {
                              setState(() {
                                _role = role!;
                                _syncField(colors);
                              });
                            },
                      items: [
                        for (final role in PaletteRole.values)
                          DropdownMenuItem(
                            value: role,
                            child: Text(
                              role.label +
                                  (_invalidRoles.containsKey(role)
                                      ? ' (hex inválido)'
                                      : ''),
                            ),
                          ),
                      ],
                    ),
                    TextField(
                      key: const Key('appearance-hex'),
                      controller: _hex,
                      enabled: !_saving,
                      autocorrect: false,
                      textCapitalization: TextCapitalization.characters,
                      decoration: InputDecoration(
                        labelText: 'Hexadecimal',
                        hintText: '#RRGGBB',
                        errorText: _invalidRoles.containsKey(_role)
                            ? 'Usa el formato #RRGGBB.'
                            : null,
                        prefixIcon: Padding(
                          padding: const EdgeInsets.all(12),
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: _role.colorOf(colors),
                              border: Border.all(color: editorColors.textMuted),
                              borderRadius: BorderRadius.circular(4),
                            ),
                          ),
                        ),
                      ),
                      onChanged: (value) => _editHex(value, colors),
                    ),
                    _channel(
                      'Tono',
                      _picker.hue,
                      360,
                      (value) => _picker.withHue(value),
                      colors,
                    ),
                    _channel(
                      'Saturación',
                      _picker.saturation,
                      1,
                      (value) => _picker.withSaturation(value),
                      colors,
                    ),
                    _channel(
                      'Luminosidad',
                      _picker.lightness,
                      1,
                      (value) => _picker.withLightness(value),
                      colors,
                    ),
                    if (warnings.isNotEmpty)
                      Text(
                        'Contraste bajo que puede dificultar la lectura. ${warnings.join('. ')}.',
                      ),
                    if (_saveFailed)
                      const Text(
                        'No se pudo guardar la paleta. Intenta de nuevo.',
                      ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: _saving
                      ? null
                      : () {
                          setState(() {
                            _invalidRoles.clear();
                            _syncField(AstraColors.gargantua);
                            ref
                                .read(astraThemesProvider.notifier)
                                .preview(AstraColors.gargantua);
                          });
                        },
                  child: const Text('Restaurar Gargantua'),
                ),
                OutlinedButton(
                  onPressed: _saving ? null : () => Navigator.of(context).pop(),
                  child: const Text('Cancelar'),
                ),
                if (widget.editable)
                  OutlinedButton(
                    onPressed: _saving || _invalidRoles.isNotEmpty
                        ? null
                        : () => _save(copy: false),
                    child: const Text('Guardar cambios'),
                  ),
                FilledButton(
                  onPressed: _saving || _invalidRoles.isNotEmpty
                      ? null
                      : () => _save(copy: true),
                  child: Text(
                    _saving ? 'Guardando…' : 'Guardar como nuevo tema',
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _channel(
    String label,
    double value,
    double max,
    HSLColor Function(double) update,
    AstraColors colors,
  ) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(label),
      Semantics(
        label: label,
        child: Slider(
          value: value,
          max: max,
          onChanged: _saving ? null : (value) => _pick(update(value), colors),
        ),
      ),
    ],
  );
}

Future<String?> askThemeName(BuildContext context, {AstraThemeEntry? theme}) =>
    showDialog<String>(
      context: context,
      builder: (context) => Theme(
        data: buildAstraTheme(),
        child: _ThemeNameDialog(theme: theme),
      ),
    );

class _ThemeNameDialog extends ConsumerStatefulWidget {
  const _ThemeNameDialog({this.theme});

  final AstraThemeEntry? theme;

  @override
  ConsumerState<_ThemeNameDialog> createState() => _ThemeNameDialogState();
}

class _ThemeNameDialogState extends ConsumerState<_ThemeNameDialog> {
  final _form = GlobalKey<FormState>();

  void _submit() {
    if (_form.currentState!.validate()) _form.currentState!.save();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(
      widget.theme == null ? 'Nombre del nuevo tema' : 'Renombrar tema',
    ),
    scrollable: true,
    content: Form(
      key: _form,
      child: TextFormField(
        key: const Key('theme-name'),
        initialValue: widget.theme?.name,
        autofocus: true,
        maxLength: 48,
        textCapitalization: TextCapitalization.sentences,
        decoration: const InputDecoration(labelText: 'Nombre'),
        onFieldSubmitted: (_) => _submit(),
        validator: (value) {
          final name = value?.trim() ?? '';
          if (name.isEmpty) return 'Escribe un nombre.';
          if (ref
              .read(astraThemesProvider)
              .containsName(name, exceptId: widget.theme?.id)) {
            return 'Ya existe un tema con ese nombre.';
          }
          return null;
        },
        onSaved: (value) => Navigator.of(context).pop(value!.trim()),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('Cancelar'),
      ),
      FilledButton(onPressed: _submit, child: const Text('Guardar nombre')),
    ],
  );
}
