import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app/l10n.dart';
import '../app/theme.dart';

final _hexInput = RegExp(r'^#?([0-9A-Fa-f]{6}|[0-9A-Fa-f]{3})$');

/// Parses `#RRGGBB`, `RRGGBB` or `#RGB`; null if it is none of these.
String? normalizeHexInput(String input) {
  final match = _hexInput.firstMatch(input.trim());
  if (match == null) return null;
  var digits = match.group(1)!;
  if (digits.length == 3) digits = digits.split('').map((c) => '$c$c').join();
  return '#${digits.toUpperCase()}';
}

/// Lets the user pick any color: hex code, RGB sliders and numbers, or a hue slider.
Future<String?> showColorPickerDialog(BuildContext context, {required String initial}) =>
    showDialog<String>(
      context: context,
      builder: (_) => _ColorPickerDialog(initial: initial),
    );

final class _ColorPickerDialog extends StatefulWidget {
  const _ColorPickerDialog({required this.initial});
  final String initial;

  @override
  State<_ColorPickerDialog> createState() => _ColorPickerDialogState();
}

class _ColorPickerDialogState extends State<_ColorPickerDialog> {
  late int _r, _g, _b;
  late final TextEditingController _hex;
  late final List<TextEditingController> _channels;
  String? _hexError;

  @override
  void initState() {
    super.initState();
    final color = parseHexColor(normalizeHexInput(widget.initial) ?? '#0046A0');
    _r = (color.r * 255).round();
    _g = (color.g * 255).round();
    _b = (color.b * 255).round();
    _hex = TextEditingController(text: _hexValue);
    _channels = [
      for (final value in [_r, _g, _b]) TextEditingController(text: '$value'),
    ];
  }

  @override
  void dispose() {
    _hex.dispose();
    for (final controller in _channels) {
      controller.dispose();
    }
    super.dispose();
  }

  String get _hexValue =>
      '#${[_r, _g, _b].map((v) => v.toRadixString(16).padLeft(2, '0')).join().toUpperCase()}';

  Color get _color => Color.fromARGB(255, _r, _g, _b);

  /// Updates every control except the one being edited ([from]).
  void _set(int r, int g, int b, {Object? from}) {
    setState(() {
      _r = r.clamp(0, 255);
      _g = g.clamp(0, 255);
      _b = b.clamp(0, 255);
      _hexError = null;
      if (from != _hex) _hex.text = _hexValue;
      for (var i = 0; i < 3; i++) {
        if (from != _channels[i]) _channels[i].text = '${[_r, _g, _b][i]}';
      }
    });
  }

  void _onHex(String text) {
    final hex = normalizeHexInput(text);
    if (hex == null) {
      setState(() => _hexError = text.trim().isEmpty ? null : L.of(context).invalidHex);
      return;
    }
    final color = parseHexColor(hex);
    _set((color.r * 255).round(), (color.g * 255).round(), (color.b * 255).round(), from: _hex);
  }

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final theme = Theme.of(context);
    final hue = HSVColor.fromColor(_color).hue;
    final onColor = ThemeData.estimateBrightnessForColor(_color) == Brightness.dark
        ? Colors.white
        : Colors.black;

    Widget channel(int index, String label, Color tint) {
      final value = [_r, _g, _b][index];
      void update(int v) => _set(
        index == 0 ? v : _r,
        index == 1 ? v : _g,
        index == 2 ? v : _b,
        from: _channels[index],
      );
      return Row(
        children: [
          SizedBox(width: 64, child: Text(label)),
          Expanded(
            child: Slider(
              value: value.toDouble(),
              max: 255,
              divisions: 255,
              activeColor: tint,
              onChanged: (v) {
                update(v.round());
                _channels[index].text = '${v.round()}';
              },
            ),
          ),
          SizedBox(
            width: 64,
            child: TextField(
              controller: _channels[index],
              textAlign: TextAlign.center,
              keyboardType: TextInputType.number,
              inputFormatters: [
                FilteringTextInputFormatter.digitsOnly,
                LengthLimitingTextInputFormatter(3),
              ],
              onChanged: (text) {
                final parsed = int.tryParse(text);
                if (parsed != null) update(parsed);
              },
            ),
          ),
        ],
      );
    }

    return AlertDialog(
      title: Text(l.customColor),
      content: SizedBox(
        width: 460,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                height: 84,
                decoration: BoxDecoration(color: _color, borderRadius: BorderRadius.circular(14)),
                alignment: Alignment.center,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      _hexValue,
                      style: TextStyle(color: onColor, fontSize: 20, fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(width: 16),
                    FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: onColor,
                        foregroundColor: _color,
                      ),
                      onPressed: () {},
                      child: Text(l.preview),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              TextField(
                controller: _hex,
                onChanged: _onHex,
                decoration: InputDecoration(
                  labelText: l.hexCode,
                  hintText: '#7C3AED',
                  errorText: _hexError,
                ),
                style: const TextStyle(fontFeatures: [FontFeature.tabularFigures()]),
                inputFormatters: [LengthLimitingTextInputFormatter(7)],
              ),
              const SizedBox(height: 12),
              // Hue: a quick way to explore colors at the current saturation and brightness.
              SizedBox(
                height: 28,
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    void pick(double dx) {
                      final hsv = HSVColor.fromColor(_color);
                      final next = hsv
                          .withHue((dx / constraints.maxWidth * 360).clamp(0, 359.9))
                          .withSaturation(hsv.saturation < 0.25 ? 0.75 : hsv.saturation)
                          .withValue(hsv.value < 0.25 ? 0.75 : hsv.value)
                          .toColor();
                      _set((next.r * 255).round(), (next.g * 255).round(), (next.b * 255).round());
                    }

                    return GestureDetector(
                      onTapDown: (details) => pick(details.localPosition.dx),
                      onHorizontalDragUpdate: (details) => pick(details.localPosition.dx),
                      child: Stack(
                        clipBehavior: Clip.none,
                        children: [
                          Container(
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(14),
                              gradient: LinearGradient(
                                colors: [
                                  for (var h = 0; h <= 360; h += 60)
                                    HSVColor.fromAHSV(1, h % 360, 0.85, 0.9).toColor(),
                                ],
                              ),
                            ),
                          ),
                          Positioned(
                            left: (hue / 360 * constraints.maxWidth - 3).clamp(
                              0,
                              constraints.maxWidth - 6,
                            ),
                            top: -2,
                            bottom: -2,
                            child: Container(
                              width: 6,
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(3),
                                border: Border.all(color: theme.colorScheme.outline),
                              ),
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(height: 12),
              channel(0, l.red, Colors.red),
              channel(1, l.green, Colors.green),
              channel(2, l.blue, Colors.blue),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(l.cancel)),
        FilledButton(onPressed: () => Navigator.pop(context, _hexValue), child: Text(l.apply)),
      ],
    );
  }
}
