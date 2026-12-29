import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/services/tizen_subtitle_parser.dart';

void main() {
  group('TizenSubtitleParser.detectFormat', () {
    test('prefers explicit formatHint including URLs with query strings', () {
      expect(
        TizenSubtitleParser.detectFormat(
          '',
          formatHint: 'https://plex.example/library/streams/42.srt?X-Plex-Token=abc',
        ),
        TizenSubtitleFormat.srt,
      );
      expect(TizenSubtitleParser.detectFormat('', formatHint: 'webvtt'), TizenSubtitleFormat.vtt);
      expect(TizenSubtitleParser.detectFormat('', formatHint: 'ssa'), TizenSubtitleFormat.ass);
      expect(TizenSubtitleParser.detectFormat('', formatHint: '.ass'), TizenSubtitleFormat.ass);
    });

    test('falls back to content inspection when hint is missing', () {
      expect(TizenSubtitleParser.detectFormat('\uFEFFWEBVTT\n\n00:01.000 --> 00:02.000\nHi'), TizenSubtitleFormat.vtt);
      expect(TizenSubtitleParser.detectFormat('1\n00:00:01,000 --> 00:00:02,000\nHi'), TizenSubtitleFormat.srt);
      expect(
        TizenSubtitleParser.detectFormat('[Events]\nFormat: Start, End, Text\nDialogue: 0:00:01.00,0:00:02.00,Hi'),
        TizenSubtitleFormat.ass,
      );
      expect(TizenSubtitleParser.detectFormat('plain text with no timing'), TizenSubtitleFormat.unknown);
    });
  });

  group('SRT parsing', () {
    test('parses multi-line cues, strips HTML tags, and decodes entities', () {
      const srt = '''\uFEFF1\r
00:00:01,250 --> 00:00:04,500\r
<i>Hello</i> &amp; <b>welcome</b>\r
<font color="#ffff00">Line &quot;two&quot;&nbsp;here</font>\r
\r
2\r
00:00:05,000 --> 00:00:06,100\r
Second cue &#39;ok&#39;\r
''';
      final cues = TizenSubtitleParser.parse(srt);
      expect(cues, hasLength(2));
      expect(
        cues[0],
        const TizenSubtitleCue(
          start: Duration(seconds: 1, milliseconds: 250),
          end: Duration(seconds: 4, milliseconds: 500),
          text: 'Hello & welcome\nLine "two" here',
        ),
      );
      expect(
        cues[1],
        const TizenSubtitleCue(
          start: Duration(seconds: 5),
          end: Duration(seconds: 6, milliseconds: 100),
          text: "Second cue 'ok'",
        ),
      );
    });

    test('handles missing blank lines between cues without leaking next index', () {
      const srt = '''1
00:00:01,000 --> 00:00:02,000
First line
2
00:00:02,500 --> 00:00:03,500
Second line
''';
      final cues = TizenSubtitleParser.parse(srt, formatHint: 'srt');
      expect(cues.map((c) => c.text).toList(), ['First line', 'Second line']);
    });

    test('skips empty cues and invalid reversed timing ranges', () {
      const srt = '''1
00:00:05,000 --> 00:00:03,000
Reversed

2
00:00:06,000 --> 00:00:07,000
<i>   </i>

3
00:00:08,000 --> 00:00:09,000
Valid
''';
      final cues = TizenSubtitleParser.parse(srt);
      expect(cues, hasLength(1));
      expect(cues.single.text, 'Valid');
    });
  });

  group('WebVTT parsing', () {
    test('skips header, NOTE, STYLE, REGION blocks, cue IDs, and cue settings', () {
      const vtt = '''WEBVTT - Example file

NOTE This comment block should be ignored
even across multiple lines.

STYLE
::cue { color: yellow; }

REGION
id:top
width:50%

intro-1
00:01.500 --> 00:03.250 align:start line:80%
<v Speaker>Hello <b>world</b> &lt;3&gt;</v>

01:02:03.040 --> 01:02:05.000 position:50%
Multi-line
caption&#x21;
''';
      final cues = TizenSubtitleParser.parse(vtt, formatHint: 'vtt');
      expect(cues, hasLength(2));
      expect(
        cues[0],
        const TizenSubtitleCue(
          start: Duration(seconds: 1, milliseconds: 500),
          end: Duration(seconds: 3, milliseconds: 250),
          text: 'Hello world <3>',
        ),
      );
      expect(
        cues[1],
        const TizenSubtitleCue(
          start: Duration(hours: 1, minutes: 2, seconds: 3, milliseconds: 40),
          end: Duration(hours: 1, minutes: 2, seconds: 5),
          text: 'Multi-line\ncaption!',
        ),
      );
    });
  });

  group('ASS/SSA parsing', () {
    test('maps dynamic Format columns, preserves commas in Text, and strips override tags', () {
      const ass = '''[Script Info]
Title: Test

[Events]
Format: Layer, Style, Start, End, Text
Dialogue: 0,Default,0:00:02.05,0:00:04.50,{\\an8\\i1}Hello, world!\\NSecond\\hline
Format: Marked, Start, End, Style, Name, MarginL, MarginR, MarginV, Effect, Text
Dialogue: 0,0:00:00.50,0:00:01.20,Default,,0,0,0,,Wait, {\\c&HFFFFFF&}first\\nline
''';
      final cues = TizenSubtitleParser.parse(ass, formatHint: 'ass');
      // Sorted by start time.
      expect(cues, hasLength(2));
      expect(
        cues[0],
        const TizenSubtitleCue(
          start: Duration(milliseconds: 500),
          end: Duration(seconds: 1, milliseconds: 200),
          text: 'Wait, first\nline',
        ),
      );
      expect(
        cues[1],
        const TizenSubtitleCue(
          start: Duration(seconds: 2, milliseconds: 50),
          end: Duration(seconds: 4, milliseconds: 500),
          text: 'Hello, world!\nSecond line',
        ),
      );
    });

    test('handles standard Format layout with commas inside final Text column', () {
      const ass = '''[Events]
Format: Layer, Start, End, Style, Name, MarginL, MarginR, MarginV, Effect, Text
Dialogue: 0,0:00:10.00,0:00:12.75,Default,,0,0,0,,One, two, three\\hfour\\Nfive
''';
      final cues = TizenSubtitleParser.parse(ass);
      expect(cues, hasLength(1));
      expect(
        cues.single,
        const TizenSubtitleCue(
          start: Duration(seconds: 10),
          end: Duration(seconds: 12, milliseconds: 750),
          text: 'One, two, three four\nfive',
        ),
      );
    });
  });

  group('TizenSubtitleParser.lookupActiveCues', () {
    test('returns overlapping simultaneous cues and respects half-open [start, end) bounds', () {
      final cues = TizenSubtitleParser.parse('''1
00:00:01,000 --> 00:00:05,000
Long background cue

2
00:00:02,000 --> 00:00:03,000
First speaker

3
00:00:03,000 --> 00:00:04,000
Second speaker
''');

      expect(TizenSubtitleParser.lookupActiveCues(cues, const Duration(milliseconds: 999)), isEmpty);
      expect(TizenSubtitleParser.lookupActiveCues(cues, const Duration(seconds: 1)).map((c) => c.text), [
        'Long background cue',
      ]);
      expect(TizenSubtitleParser.lookupActiveCues(cues, const Duration(milliseconds: 2500)).map((c) => c.text), [
        'Long background cue',
        'First speaker',
      ]);
      expect(TizenSubtitleParser.lookupActiveCues(cues, const Duration(seconds: 3)).map((c) => c.text), [
        'Long background cue',
        'Second speaker',
      ]);
      expect(TizenSubtitleParser.lookupActiveCues(cues, const Duration(seconds: 5)), isEmpty);
      expect(TizenSubtitleParser.lookupActiveCues(const [], const Duration(seconds: 1)), isEmpty);
      expect(TizenSubtitleParser.lookupActiveCues(cues, const Duration(seconds: -1)), isEmpty);
    });
  });

  group('Empty and malformed inputs', () {
    test('returns empty list without throwing', () {
      expect(TizenSubtitleParser.parse(''), isEmpty);
      expect(TizenSubtitleParser.parse('   \n\r\n  '), isEmpty);
      expect(TizenSubtitleParser.parse('Dialogue: bad line', formatHint: 'ass'), isEmpty);
      expect(TizenSubtitleParser.parse('not a subtitle'), isEmpty);
    });
  });

  group('Regression edge cases', () {
    test('decodes HTML entities in a single pass without double-decoding', () {
      const srt = '''1
00:00:01,000 --> 00:00:02,000
&amp;lt;script&amp;gt; &amp;#65; &lt;b&gt;bold&lt;/b&gt;
''';
      final cues = TizenSubtitleParser.parse(srt);
      expect(cues.single.text, '&lt;script&gt; &#65; <b>bold</b>');
    });

    test('strips nested ASS override blocks cleanly using depth counting', () {
      const ass = '''[Events]
Format: Layer, Start, End, Style, Name, MarginL, MarginR, MarginV, Effect, Text
Dialogue: 0,0:00:01.00,0:00:02.00,Default,,0,0,0,,{outer {inner} still outer}Visible
''';
      final cues = TizenSubtitleParser.parse(ass);
      expect(cues.single.text, 'Visible');
    });

    test('does not swallow multiline literal angle brackets', () {
      const srt = '''1
00:00:01,000 --> 00:00:02,000
If x < 5
and y > 3 then OK
''';
      final cues = TizenSubtitleParser.parse(srt);
      expect(cues.single.text, 'If x < 5\nand y > 3 then OK');
    });

    test('parses Dialogue lines even when [Events] header is omitted', () {
      const ass = 'Dialogue: 0,0:00:01.00,0:00:02.50,Default,,0,0,0,,No header line';
      expect(TizenSubtitleParser.detectFormat(ass), TizenSubtitleFormat.ass);
      final cues = TizenSubtitleParser.parse(ass);
      expect(cues, hasLength(1));
      expect(cues.single.text, 'No header line');
    });

    test('skips WebVTT STYLE and REGION blocks delimited by tabs even with arrows', () {
      const vtt = '''WEBVTT

STYLE\tinline
00:00.000 --> 00:01.000
::cue { color: red; }

REGION\ttop
00:01.000 --> 00:02.000
id:top

00:03.000 --> 00:04.000
Real cue
''';
      final cues = TizenSubtitleParser.parse(vtt, formatHint: 'vtt');
      expect(cues, hasLength(1));
      expect(cues.single.text, 'Real cue');
    });
  });
}
