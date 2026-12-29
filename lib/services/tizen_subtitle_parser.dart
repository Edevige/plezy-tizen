import 'package:flutter/foundation.dart';

/// Supported plain-text external subtitle formats for Tizen playback.
enum TizenSubtitleFormat { srt, vtt, ass, unknown }

/// A single parsed subtitle dialogue cue with start/end timestamps and text.
@immutable
class TizenSubtitleCue {
  const TizenSubtitleCue({required this.start, required this.end, required this.text});

  final Duration start;
  final Duration end;
  final String text;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is TizenSubtitleCue && start == other.start && end == other.end && text == other.text;

  @override
  int get hashCode => Object.hash(start, end, text);

  @override
  String toString() => 'TizenSubtitleCue($start --> $end: $text)';
}

/// Pure-Dart parser for external `.srt`, `.vtt`, and `.ass`/`.ssa` subtitle files.
///
/// Produces plain-text [TizenSubtitleCue] entries sorted by `start` then `end`.
/// Formatting tags, ASS override blocks, and WebVTT metadata blocks are stripped
/// cleanly so the cues can be rendered directly by `TizenSubtitleOverlay`.
class TizenSubtitleParser {
  const TizenSubtitleParser._();

  static final RegExp _timingLinePattern = RegExp(
    r'^(?:(\d{1,2}):)?(\d{1,2}):(\d{2})[,.](\d{1,3})\s*-->\s*(?:(\d{1,2}):)?(\d{1,2}):(\d{2})[,.](\d{1,3})',
  );
  static final RegExp _srtTimingHintPattern = RegExp(r'\d{1,2}:\d{2}:\d{2},\d{1,3}\s*-->');
  static final RegExp _vttTimingHintPattern = RegExp(r'(?:\d{1,2}:)?\d{2}:\d{2}\.\d{1,3}\s*-->');
  static final RegExp _assTimestampPattern = RegExp(r'^(\d+):(\d{1,2}):(\d{2})\.(\d{1,3})$');
  static final RegExp _htmlTagPattern = RegExp(r'<[^>\n]*>');
  static final RegExp _assNewlinePattern = RegExp(r'\\[Nn]');
  static final RegExp _htmlEntityPattern = RegExp(r'&(?:#(x?)([0-9a-fA-F]+)|(amp|lt|gt|quot|apos|nbsp));');

  /// Detect subtitle format from an optional [formatHint] (extension, codec,
  /// MIME type, or URL) and fallback content inspection.
  static TizenSubtitleFormat detectFormat(String content, {String? formatHint}) {
    final hint = _normalizeHint(formatHint);
    if (hint != null) {
      if (hint == 'srt' || hint == 'subrip' || hint.endsWith('.srt')) {
        return TizenSubtitleFormat.srt;
      }
      if (hint == 'vtt' || hint == 'webvtt' || hint.endsWith('.vtt')) {
        return TizenSubtitleFormat.vtt;
      }
      if (hint == 'ass' || hint == 'ssa' || hint.endsWith('.ass') || hint.endsWith('.ssa')) {
        return TizenSubtitleFormat.ass;
      }
    }

    final trimmed = _stripBom(content).trimLeft();
    if (trimmed.startsWith('WEBVTT')) {
      return TizenSubtitleFormat.vtt;
    }
    if (trimmed.contains('[Events]') ||
        trimmed.contains('[events]') ||
        trimmed.contains('[Script Info]') ||
        trimmed.contains('Dialogue:')) {
      return TizenSubtitleFormat.ass;
    }
    if (_srtTimingHintPattern.hasMatch(trimmed)) {
      return TizenSubtitleFormat.srt;
    }
    if (_vttTimingHintPattern.hasMatch(trimmed)) {
      return TizenSubtitleFormat.vtt;
    }
    return TizenSubtitleFormat.unknown;
  }

  /// Parse [content] into sorted [TizenSubtitleCue] items.
  static List<TizenSubtitleCue> parse(String content, {String? formatHint}) {
    final normalized = _normalizeContent(content);
    if (normalized.trim().isEmpty) return const [];

    final format = detectFormat(normalized, formatHint: formatHint);
    final cues = switch (format) {
      TizenSubtitleFormat.srt => parseSrt(normalized),
      TizenSubtitleFormat.vtt => parseVtt(normalized),
      TizenSubtitleFormat.ass => parseAss(normalized),
      TizenSubtitleFormat.unknown =>
        normalized.contains('-->')
            ? parseVtt(normalized)
            : (normalized.contains('Dialogue:') ? parseAss(normalized) : <TizenSubtitleCue>[]),
    };

    cues.sort((a, b) {
      final startCompare = a.start.compareTo(b.start);
      if (startCompare != 0) return startCompare;
      return a.end.compareTo(b.end);
    });
    return cues;
  }

  /// Parse SubRip (`.srt`) content into cues.
  static List<TizenSubtitleCue> parseSrt(String content) {
    final lines = _normalizeContent(content).split('\n');
    final cues = <TizenSubtitleCue>[];
    var i = 0;

    while (i < lines.length) {
      final line = lines[i].trim();
      final match = _timingLinePattern.firstMatch(line);
      if (match == null) {
        i++;
        continue;
      }

      final start = _parseTimingEndpoint(match.group(1), match.group(2)!, match.group(3)!, match.group(4)!);
      final end = _parseTimingEndpoint(match.group(5), match.group(6)!, match.group(7)!, match.group(8)!);
      i++;

      final textLines = <String>[];
      while (i < lines.length && lines[i].trim().isNotEmpty) {
        // Guard against malformed SRT files lacking blank lines between cues.
        if (_timingLinePattern.hasMatch(lines[i].trim())) {
          break;
        }
        textLines.add(lines[i]);
        i++;
      }

      if (textLines.length > 1 && i < lines.length && _timingLinePattern.hasMatch(lines[i].trim())) {
        // Drop a trailing numeric cue index that belonged to the next cue.
        if (RegExp(r'^\d+$').hasMatch(textLines.last.trim())) {
          textLines.removeLast();
        }
      }

      final cleaned = _cleanMarkupText(textLines.join('\n'));
      if (cleaned.isNotEmpty && end > start) {
        cues.add(TizenSubtitleCue(start: start, end: end, text: cleaned));
      }
    }

    return cues;
  }

  /// Parse WebVTT (`.vtt`) content into cues.
  static List<TizenSubtitleCue> parseVtt(String content) {
    final lines = _normalizeContent(content).split('\n');
    final cues = <TizenSubtitleCue>[];
    var i = 0;

    // Skip optional WEBVTT header block.
    if (i < lines.length && lines[i].trim().startsWith('WEBVTT')) {
      i++;
      while (i < lines.length && lines[i].trim().isNotEmpty) {
        i++;
      }
    }

    while (i < lines.length) {
      final trimmed = lines[i].trim();
      if (trimmed.isEmpty) {
        i++;
        continue;
      }

      // Skip metadata blocks (NOTE, STYLE, REGION) up to the next blank line.
      if (trimmed == 'NOTE' ||
          trimmed.startsWith('NOTE ') ||
          trimmed.startsWith('NOTE\t') ||
          trimmed == 'STYLE' ||
          trimmed.startsWith('STYLE ') ||
          trimmed.startsWith('STYLE\t') ||
          trimmed == 'REGION' ||
          trimmed.startsWith('REGION ') ||
          trimmed.startsWith('REGION\t')) {
        i++;
        while (i < lines.length && lines[i].trim().isNotEmpty) {
          i++;
        }
        continue;
      }

      var timingMatch = _timingLinePattern.firstMatch(trimmed);
      if (timingMatch == null) {
        // Possibly a cue identifier line followed by the timing line.
        if (i + 1 < lines.length) {
          final nextMatch = _timingLinePattern.firstMatch(lines[i + 1].trim());
          if (nextMatch != null) {
            i++;
            timingMatch = nextMatch;
          } else {
            i++;
            continue;
          }
        } else {
          i++;
          continue;
        }
      }

      final start = _parseTimingEndpoint(
        timingMatch.group(1),
        timingMatch.group(2)!,
        timingMatch.group(3)!,
        timingMatch.group(4)!,
      );
      final end = _parseTimingEndpoint(
        timingMatch.group(5),
        timingMatch.group(6)!,
        timingMatch.group(7)!,
        timingMatch.group(8)!,
      );
      i++;

      final textLines = <String>[];
      while (i < lines.length && lines[i].trim().isNotEmpty) {
        textLines.add(lines[i]);
        i++;
      }

      final cleaned = _cleanMarkupText(textLines.join('\n'));
      if (cleaned.isNotEmpty && end > start) {
        cues.add(TizenSubtitleCue(start: start, end: end, text: cleaned));
      }
    }

    return cues;
  }

  /// Parse ASS/SSA (`.ass` / `.ssa`) `[Events]` dialogue lines into cues.
  static List<TizenSubtitleCue> parseAss(String content) {
    final lines = _normalizeContent(content).split('\n');
    final cues = <TizenSubtitleCue>[];

    var inEvents = false;
    var startIdx = 1;
    var endIdx = 2;
    var textIdx = 9;
    var columnCount = 10;

    for (final rawLine in lines) {
      final line = rawLine.trim();
      if (line.isEmpty || line.startsWith(';')) continue;

      if (line.startsWith('[') && line.endsWith(']')) {
        inEvents = line.toLowerCase() == '[events]';
        continue;
      }

      final lower = line.toLowerCase();
      if (!inEvents && !lower.startsWith('dialogue:')) continue;

      if (lower.startsWith('format:')) {
        final columns = line.substring('format:'.length).split(',').map((c) => c.trim().toLowerCase()).toList();
        if (columns.isNotEmpty) {
          columnCount = columns.length;
          final s = columns.indexOf('start');
          final e = columns.indexOf('end');
          final t = columns.indexOf('text');
          if (s >= 0) startIdx = s;
          if (e >= 0) endIdx = e;
          if (t >= 0) textIdx = t;
        }
        continue;
      }

      if (!lower.startsWith('dialogue:')) continue;

      final payload = line.substring('dialogue:'.length).trimLeft();
      final fields = _splitWithLimit(payload, ',', columnCount);
      if (fields.length <= startIdx || fields.length <= endIdx || fields.length <= textIdx) {
        continue;
      }

      final start = _parseAssTimestamp(fields[startIdx].trim());
      final end = _parseAssTimestamp(fields[endIdx].trim());
      if (start == null || end == null || end <= start) continue;

      final text = _cleanAssText(fields[textIdx]);
      if (text.isNotEmpty) {
        cues.add(TizenSubtitleCue(start: start, end: end, text: text));
      }
    }

    return cues;
  }

  /// Return all cues overlapping [position] (`start <= position < end`).
  ///
  /// [cues] must be sorted by `start` (guaranteed by [parse]). Uses binary
  /// search to bound the upper scan index while preserving overlapping
  /// simultaneous dialogue cues regardless of duration.
  static List<TizenSubtitleCue> lookupActiveCues(List<TizenSubtitleCue> cues, Duration position) {
    if (cues.isEmpty || position < Duration.zero) return const [];

    // Find the first cue whose start is strictly greater than position.
    var low = 0;
    var high = cues.length;
    while (low < high) {
      final mid = low + ((high - low) >> 1);
      if (cues[mid].start <= position) {
        low = mid + 1;
      } else {
        high = mid;
      }
    }

    final active = <TizenSubtitleCue>[];
    for (var i = 0; i < low; i++) {
      final cue = cues[i];
      if (position < cue.end) {
        active.add(cue);
      }
    }
    return active;
  }

  static String? _normalizeHint(String? formatHint) {
    if (formatHint == null) return null;
    final trimmed = formatHint.trim();
    if (trimmed.isEmpty) return null;
    final uri = Uri.tryParse(trimmed);
    final candidate = (uri != null && uri.path.isNotEmpty) ? uri.path : trimmed;
    return candidate.toLowerCase();
  }

  static String _stripBom(String content) {
    if (content.startsWith('\uFEFF')) {
      return content.substring(1);
    }
    return content;
  }

  static String _normalizeContent(String content) {
    return _stripBom(content).replaceAll('\r\n', '\n').replaceAll('\r', '\n');
  }

  static Duration _parseTimingEndpoint(String? hoursStr, String minutesStr, String secondsStr, String millisStr) {
    final hours = hoursStr == null ? 0 : int.parse(hoursStr);
    final minutes = int.parse(minutesStr);
    final seconds = int.parse(secondsStr);
    final millis = int.parse(millisStr.padRight(3, '0').substring(0, 3));
    return Duration(hours: hours, minutes: minutes, seconds: seconds, milliseconds: millis);
  }

  static Duration? _parseAssTimestamp(String value) {
    final match = _assTimestampPattern.firstMatch(value);
    if (match == null) return null;
    final hours = int.parse(match.group(1)!);
    final minutes = int.parse(match.group(2)!);
    final seconds = int.parse(match.group(3)!);
    final fraction = match.group(4)!;
    // ASS uses centiseconds (2 digits); padRight to 3 handles 1-3 digits cleanly.
    final millis = int.parse(fraction.padRight(3, '0').substring(0, 3));
    return Duration(hours: hours, minutes: minutes, seconds: seconds, milliseconds: millis);
  }

  static List<String> _splitWithLimit(String input, String delimiter, int limit) {
    if (limit <= 1) return [input];
    final result = <String>[];
    var start = 0;
    while (result.length < limit - 1) {
      final index = input.indexOf(delimiter, start);
      if (index < 0) break;
      result.add(input.substring(start, index));
      start = index + delimiter.length;
    }
    result.add(input.substring(start));
    return result;
  }

  static String _cleanMarkupText(String raw) {
    final withoutTags = raw.replaceAll(_htmlTagPattern, '');
    final decoded = _decodeHtmlEntities(withoutTags);
    return decoded.split('\n').map((line) => line.trim()).where((line) => line.isNotEmpty).join('\n');
  }

  static String _cleanAssText(String raw) {
    final withoutTags = _stripAssOverrideBlocks(raw);
    final normalized = withoutTags.replaceAll(_assNewlinePattern, '\n').replaceAll(r'\h', ' ');
    return normalized.split('\n').map((line) => line.trim()).where((line) => line.isNotEmpty).join('\n');
  }

  static String _stripAssOverrideBlocks(String input) {
    if (!input.contains('{')) return input;
    final buffer = StringBuffer();
    var depth = 0;
    for (var i = 0; i < input.length; i++) {
      final unit = input.codeUnitAt(i);
      if (unit == 0x7B) {
        depth++;
      } else if (unit == 0x7D && depth > 0) {
        depth--;
      } else if (depth == 0) {
        buffer.writeCharCode(unit);
      }
    }
    return buffer.toString();
  }

  static String _decodeHtmlEntities(String input) {
    if (!input.contains('&')) return input;
    return input.replaceAllMapped(_htmlEntityPattern, (match) {
      final digits = match.group(2);
      if (digits != null) {
        final isHex = match.group(1)!.isNotEmpty;
        final codePoint = int.tryParse(digits, radix: isHex ? 16 : 10);
        if (codePoint == null || codePoint < 0 || codePoint > 0x10FFFF) {
          return match.group(0)!;
        }
        return String.fromCharCode(codePoint);
      }
      return switch (match.group(3)) {
        'amp' => '&',
        'lt' => '<',
        'gt' => '>',
        'quot' => '"',
        'apos' => "'",
        'nbsp' => ' ',
        _ => match.group(0)!,
      };
    });
  }
}
