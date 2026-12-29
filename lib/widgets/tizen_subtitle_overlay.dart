import 'package:flutter/material.dart';

import '../mpv/player/platform/player_tizen.dart';
import '../services/settings_service.dart';

/// Flutter subtitle overlay for [PlayerTizen].
///
/// Renders embedded AVPlay captions (text lines and PNG bitmap subtitles) as
/// well as Dart-parsed external SRT/VTT/ASS cues above the AVPlay videohole and
/// beneath player controls. Wrapped in [IgnorePointer] so it never intercepts
/// remote focus or pointer events.
class TizenSubtitleOverlay extends StatelessWidget {
  const TizenSubtitleOverlay({super.key, required this.player});

  final PlayerTizen player;

  static final List<Pref<Object?>> _subtitlePrefs = [
    SettingsService.subtitleFontSize,
    SettingsService.subtitleTextColor,
    SettingsService.subtitleBorderSize,
    SettingsService.subtitleBorderColor,
    SettingsService.subtitleBackgroundColor,
    SettingsService.subtitleBackgroundOpacity,
    SettingsService.subtitlePosition,
    SettingsService.subtitleBold,
    SettingsService.subtitleItalic,
  ];

  static final RegExp _hexColorPattern = RegExp(r'^[0-9a-fA-F]{6}([0-9a-fA-F]{2})?$');

  /// Parse a CSS/Plezy hex color string (`#RRGGBB`, `#AARRGGBB`, or without `#`).
  @visibleForTesting
  static Color parseHexColor(String hex, {Color fallback = Colors.white}) {
    final normalized = hex.trim().replaceFirst('#', '');
    if (!_hexColorPattern.hasMatch(normalized)) return fallback;
    final value = int.parse(normalized, radix: 16);
    if (normalized.length == 6) {
      return Color(0xFF000000 | value);
    }
    return Color(value);
  }

  TizenSubtitleStyle _resolveStyle(SettingsService? settings) {
    final override = player.subtitleStyleNotifier.value;
    if (override != null) return override;
    if (settings == null) {
      return const TizenSubtitleStyle(
        fontSize: 38,
        textColor: '#FFFFFF',
        borderSize: 3,
        borderColor: '#000000',
        bgColor: '#000000',
        bgOpacity: 0,
      );
    }
    return TizenSubtitleStyle(
      fontSize: settings.read(SettingsService.subtitleFontSize).toDouble(),
      textColor: settings.read(SettingsService.subtitleTextColor),
      borderSize: settings.read(SettingsService.subtitleBorderSize).toDouble(),
      borderColor: settings.read(SettingsService.subtitleBorderColor),
      bgColor: settings.read(SettingsService.subtitleBackgroundColor),
      bgOpacity: settings.read(SettingsService.subtitleBackgroundOpacity),
      subtitlePosition: settings.read(SettingsService.subtitlePosition),
      bold: settings.read(SettingsService.subtitleBold),
      italic: settings.read(SettingsService.subtitleItalic),
    );
  }

  @override
  Widget build(BuildContext context) {
    final settings = SettingsService.instanceOrNull;
    final listenables = <Listenable>[
      player.subtitlePayload,
      player.subtitleStyleNotifier,
      if (settings != null) settings.listenableOfAll(_subtitlePrefs),
    ];

    return IgnorePointer(
      child: ListenableBuilder(
        listenable: Listenable.merge(listenables),
        builder: (context, _) {
          final payload = player.subtitlePayload.value;
          if (payload == null || payload.isEmpty) {
            return const SizedBox.shrink();
          }

          final style = _resolveStyle(settings);
          return _SubtitleLayout(payload: payload, style: style);
        },
      ),
    );
  }
}

class _SubtitleLayout extends StatelessWidget {
  const _SubtitleLayout({required this.payload, required this.style});

  final TizenSubtitlePayload payload;
  final TizenSubtitleStyle style;

  @override
  Widget build(BuildContext context) {
    // Map Plezy's subtitlePosition (0=top, 100=default bottom, 150=lower) to
    // fractional vertical alignment within the safe viewport.
    final clampedPos = style.subtitlePosition.clamp(0, 150);
    final alignY = clampedPos <= 100 ? -0.9 + (clampedPos / 100.0) * 1.78 : 0.88 + ((clampedPos - 100) / 50.0) * 0.1;

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 16),
        child: Align(alignment: Alignment(0, alignY), child: payload.isBitmap ? _buildBitmap() : _buildText()),
      ),
    );
  }

  Widget _buildBitmap() {
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 1600, maxHeight: 400),
      child: Image.memory(
        payload.pictureBytes!,
        width: payload.pictureWidth,
        height: payload.pictureHeight,
        fit: BoxFit.contain,
        gaplessPlayback: true,
        errorBuilder: (_, _, _) => const SizedBox.shrink(),
      ),
    );
  }

  Widget _buildText() {
    final text = payload.textLines.join('\n');
    final textColor = TizenSubtitleOverlay.parseHexColor(style.textColor);
    final borderColor = TizenSubtitleOverlay.parseHexColor(style.borderColor, fallback: Colors.black);
    final bgColor = TizenSubtitleOverlay.parseHexColor(style.bgColor, fallback: Colors.black);
    final bgAlpha = (style.bgOpacity.clamp(0, 100)) / 100.0;

    final baseStyle = TextStyle(
      fontSize: style.fontSize.clamp(12.0, 96.0),
      fontWeight: style.bold ? FontWeight.bold : FontWeight.w500,
      fontStyle: style.italic ? FontStyle.italic : FontStyle.normal,
      height: 1.25,
    );

    final textWidget = style.borderSize > 0
        ? Stack(
            alignment: Alignment.center,
            children: [
              Text(
                text,
                textAlign: TextAlign.center,
                style: baseStyle.copyWith(
                  foreground: Paint()
                    ..style = PaintingStyle.stroke
                    ..strokeWidth = style.borderSize * 2
                    ..strokeJoin = StrokeJoin.round
                    ..color = borderColor,
                ),
              ),
              Text(
                text,
                textAlign: TextAlign.center,
                style: baseStyle.copyWith(color: textColor),
              ),
            ],
          )
        : Text(
            text,
            textAlign: TextAlign.center,
            style: baseStyle.copyWith(color: textColor),
          );

    if (bgAlpha <= 0) {
      return textWidget;
    }

    return DecoratedBox(
      decoration: BoxDecoration(
        color: bgColor.withValues(alpha: bgAlpha),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Padding(padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6), child: textWidget),
    );
  }
}
