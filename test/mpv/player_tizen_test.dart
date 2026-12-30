import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/mpv/models.dart';
import 'package:plezy/mpv/player/platform/player_tizen.dart';
import 'package:plezy/widgets/tizen_subtitle_overlay.dart';
import 'package:video_player_videohole/video_player_platform_interface.dart' as videohole_pi;

class _FakeTizenVideoBackend implements TizenVideoBackend {
  _FakeTizenVideoBackend({required this.url, required this.formatHint, required this.httpHeaders});

  final String url;
  final videohole_pi.VideoFormat? formatHint;
  final Map<String, String> httpHeaders;

  final List<VoidCallback> _listeners = [];
  TizenBackendSnapshot _snapshot = const TizenBackendSnapshot();
  List<TizenVideoTrackInfo> videoTracks = const [];
  List<TizenVideoTrackInfo> audioTracks = const [];
  List<TizenVideoTrackInfo> textTracks = const [];

  Object? initializeError;
  Duration? initializeDelay;
  Object? speedError;
  Object? seekError;
  Future<void> Function(Duration position)? onSeekTo;
  bool rejectSpeedOnRestore = false;
  bool initialized = false;
  bool disposed = false;
  bool hangDispose = false;
  int playCalls = 0;
  int pauseCalls = 0;
  final List<Duration> seeks = [];
  final List<double> speedCalls = [];
  final List<double> volumeCalls = [];
  final List<TizenVideoTrackInfo> selectedTracks = [];

  int get listenerCount => _listeners.length;

  void emit(TizenBackendSnapshot next) {
    _snapshot = next;
    for (final listener in List<VoidCallback>.from(_listeners)) {
      listener();
    }
  }

  @override
  Future<void> initialize() async {
    if (initializeDelay != null) {
      await Future<void>.delayed(initializeDelay!);
    }
    if (initializeError != null) {
      throw initializeError!;
    }
    initialized = true;
    _snapshot = TizenBackendSnapshot(
      isInitialized: true,
      duration: _snapshot.duration == Duration.zero ? const Duration(minutes: 10) : _snapshot.duration,
      width: _snapshot.width == 0 ? 3840 : _snapshot.width,
      height: _snapshot.height == 0 ? 2160 : _snapshot.height,
      errorDescription: _snapshot.errorDescription,
    );
  }

  @override
  void addListener(VoidCallback listener) => _listeners.add(listener);

  @override
  void removeListener(VoidCallback listener) => _listeners.remove(listener);

  @override
  TizenBackendSnapshot get snapshot => _snapshot;

  @override
  Widget buildView() => const SizedBox(key: ValueKey('fake-videohole-surface'));

  @override
  Future<void> play() async {
    playCalls++;
    emit(
      TizenBackendSnapshot(
        isInitialized: true,
        isPlaying: true,
        duration: _snapshot.duration,
        position: _snapshot.position,
        width: _snapshot.width,
        height: _snapshot.height,
        subtitlePayload: _snapshot.subtitlePayload,
      ),
    );
  }

  @override
  Future<void> pause() async {
    pauseCalls++;
    emit(
      TizenBackendSnapshot(
        isInitialized: true,
        isPlaying: false,
        duration: _snapshot.duration,
        position: _snapshot.position,
        width: _snapshot.width,
        height: _snapshot.height,
        subtitlePayload: _snapshot.subtitlePayload,
      ),
    );
  }

  @override
  Future<void> seekTo(Duration position) async {
    seeks.add(position);
    if (onSeekTo != null) {
      await onSeekTo!(position);
    }
    if (seekError != null) {
      throw seekError!;
    }
    _snapshot = TizenBackendSnapshot(
      isInitialized: true,
      isPlaying: _snapshot.isPlaying,
      duration: _snapshot.duration,
      position: position,
      width: _snapshot.width,
      height: _snapshot.height,
      subtitlePayload: _snapshot.subtitlePayload,
    );
  }

  @override
  Future<void> setVolume(double volume) async {
    volumeCalls.add(volume);
  }

  @override
  Future<void> setPlaybackSpeed(double speed) async {
    speedCalls.add(speed);
    if (speedError != null) {
      throw speedError!;
    }
    if (rejectSpeedOnRestore && speed != 1.0) {
      throw Exception('speed restore rejected');
    }
  }

  @override
  Future<List<TizenVideoTrackInfo>> getVideoTracks() async => videoTracks;

  @override
  Future<List<TizenVideoTrackInfo>> getAudioTracks() async => audioTracks;

  @override
  Future<List<TizenVideoTrackInfo>> getTextTracks() async => textTracks;

  @override
  Future<bool> setTrackSelection(TizenVideoTrackInfo track) async {
    selectedTracks.add(track);
    return true;
  }

  @override
  Future<void> dispose() async {
    if (hangDispose) {
      return Completer<void>().future;
    }
    disposed = true;
    _listeners.clear();
  }
}

void main() {
  group('PlayerTizen static helpers', () {
    test('detectVideoFormat recognizes DASH and HLS URLs and protocol query params', () {
      expect(
        PlayerTizen.detectVideoFormat('https://server/video/:/transcode/universal/start.mpd?X-Plex-Token=tok'),
        videohole_pi.VideoFormat.dash,
      );
      expect(
        PlayerTizen.detectVideoFormat('https://server/video/:/transcode/universal/start.m3u8?X-Plex-Token=tok'),
        videohole_pi.VideoFormat.hls,
      );
      expect(
        PlayerTizen.detectVideoFormat('https://server/stream?protocol=dash&X-Plex-Token=tok'),
        videohole_pi.VideoFormat.dash,
      );
      expect(
        PlayerTizen.detectVideoFormat('https://server/stream?protocol=hls&X-Plex-Token=tok'),
        videohole_pi.VideoFormat.hls,
      );
      expect(PlayerTizen.detectVideoFormat('https://server/library/parts/1/file.mkv?X-Plex-Token=tok'), isNull);
    });

    test('buildHttpHeaders canonicalizes Cookie/User-Agent and drops empty or unsupported headers', () {
      expect(
        PlayerTizen.buildHttpHeaders({
          'cookie': 'sid=abc',
          'user-agent': 'Plezy-Tizen/1.0',
          'X-Plex-Token': 'ignored-here',
          'Authorization': 'Bearer nope',
          'Cookie-Extra': 'ignored',
        }),
        {'Cookie': 'sid=abc', 'User-Agent': 'Plezy-Tizen/1.0'},
      );
      expect(PlayerTizen.buildHttpHeaders({'cookie': '', 'user-agent': ''}), isEmpty);
      expect(PlayerTizen.buildHttpHeaders(null), isEmpty);
    });

    test('TizenSubtitleOverlay.parseHexColor parses 6/8-digit hex and falls back safely', () {
      expect(TizenSubtitleOverlay.parseHexColor('#FF8800'), const Color(0xFFFF8800));
      expect(TizenSubtitleOverlay.parseHexColor('8000FF00'), const Color(0x8000FF00));
      expect(TizenSubtitleOverlay.parseHexColor('invalid', fallback: const Color(0xFF123456)), const Color(0xFF123456));
      expect(TizenSubtitleOverlay.parseHexColor('-12345', fallback: const Color(0xFF123456)), const Color(0xFF123456));
    });
  });

  group('PlayerTizen playback lifecycle', () {
    test(
      'open configures backend, preserves query token, merges embedded and external tracks, and emits ready',
      () async {
        late _FakeTizenVideoBackend backend;
        final player = PlayerTizen(
          backendFactory: ({required url, formatHint, httpHeaders = const {}}) {
            backend = _FakeTizenVideoBackend(url: url, formatHint: formatHint, httpHeaders: httpHeaders)
              ..audioTracks = const [
                TizenVideoTrackInfo(
                  id: 1,
                  type: TizenTrackType.audio,
                  mimeType: 'audio/eac3',
                  language: 'eng',
                  channels: 6,
                ),
              ]
              ..textTracks = const [
                TizenVideoTrackInfo(id: 2, type: TizenTrackType.text, mimeType: 'text/vtt', language: 'eng'),
              ];
            return backend;
          },
        );
        addTearDown(player.dispose);

        var restarts = 0;
        final sub = player.streams.playbackRestart.listen((_) => restarts++);
        addTearDown(sub.cancel);

        final sidecar = SubtitleTrack.uri(
          'https://plex.local/library/streams/99.srt?encoding=utf-8&X-Plex-Token=secret',
          title: 'English (SRT)',
          language: 'eng',
          codec: 'srt',
        );
        await player.open(
          const Media(
            'https://plex.local/video/:/transcode/universal/start.mpd?X-Plex-Token=secret',
            headers: {'User-Agent': 'PlezyTest'},
          ),
          externalSubtitles: [sidecar],
        );

        expect(player.playerType, 'videohole');
        expect(player.supportsSecondarySubtitles, isFalse);
        expect(player.audioPassthroughActive, isFalse);
        expect(backend.url, contains('X-Plex-Token=secret'));
        expect(backend.formatHint, videohole_pi.VideoFormat.dash);
        expect(backend.httpHeaders, {'User-Agent': 'PlezyTest'});
        expect(player.state.hasRenderedFrame, isTrue);
        expect(player.state.duration, const Duration(minutes: 10));
        expect(player.state.seekable, isTrue);
        expect(player.state.playing, isTrue);
        expect(restarts, 1);

        expect(player.state.tracks.audio.single.id, '1');
        expect(player.state.tracks.subtitle, hasLength(2));
        expect(player.state.tracks.subtitle[1], sidecar);
        expect(player.state.tracks.subtitle[1].isExternal, isTrue);
        expect(player.state.tracks.subtitle[1].uri, sidecar.uri);

        expect(await player.getProperty('dwidth'), '3840');
        expect(await player.getProperty('dheight'), '2160');
        expect(await player.getProperty('pause'), 'no');
      },
    );

    test('emits PlayerError.decodeFailed on init failure and runtime playback error', () async {
      late _FakeTizenVideoBackend backend;
      final errors = <PlayerError>[];

      final failingInitPlayer = PlayerTizen(
        backendFactory: ({required url, formatHint, httpHeaders = const {}}) {
          backend = _FakeTizenVideoBackend(url: url, formatHint: formatHint, httpHeaders: httpHeaders)
            ..initializeError = Exception('codec unsupported');
          return backend;
        },
      );
      addTearDown(failingInitPlayer.dispose);
      final initSub = failingInitPlayer.streams.error.listen(errors.add);
      addTearDown(initSub.cancel);

      await failingInitPlayer.open(const Media('https://plex.local/file.mkv'));
      await Future<void>.delayed(Duration.zero);
      expect(errors, hasLength(1));
      expect(errors.single.cause, PlayerError.decodeFailed);
      expect(errors.single.message, contains('codec unsupported'));

      final runtimeErrors = <PlayerError>[];
      final runtimePlayer = PlayerTizen(
        backendFactory: ({required url, formatHint, httpHeaders = const {}}) {
          backend = _FakeTizenVideoBackend(url: url, formatHint: formatHint, httpHeaders: httpHeaders);
          return backend;
        },
      );
      addTearDown(runtimePlayer.dispose);
      final runtimeSub = runtimePlayer.streams.error.listen(runtimeErrors.add);
      addTearDown(runtimeSub.cancel);

      await runtimePlayer.open(const Media('https://plex.local/file.mkv'));
      backend.emit(const TizenBackendSnapshot(isInitialized: true, errorDescription: 'Tizen decoder crash'));
      // Duplicate emission for the same error string is deduplicated.
      backend.emit(const TizenBackendSnapshot(isInitialized: true, errorDescription: 'Tizen decoder crash'));
      await Future<void>.delayed(Duration.zero);
      expect(runtimeErrors, hasLength(1));
      expect(runtimeErrors.single.cause, PlayerError.decodeFailed);
      expect(runtimeErrors.single.message, 'Tizen decoder crash');
    });

    test('external subtitle sync respects sub-delay, sticky sub-visibility, and embedded fallback', () async {
      late _FakeTizenVideoBackend backend;
      final sidecar = SubtitleTrack.uri('https://plex.local/sub.srt?X-Plex-Token=abc', codec: 'srt');
      final player = PlayerTizen(
        backendFactory: ({required url, formatHint, httpHeaders = const {}}) {
          backend = _FakeTizenVideoBackend(url: url, formatHint: formatHint, httpHeaders: httpHeaders);
          return backend;
        },
        subtitleFetcher: (url, headers) async => '''1
00:00:02,000 --> 00:00:05,000
External cue
''',
      );
      addTearDown(player.dispose);

      await player.open(const Media('https://plex.local/movie.mkv'), externalSubtitles: [sidecar]);
      await player.selectSubtitleTrack(sidecar);

      backend.emit(
        const TizenBackendSnapshot(
          isInitialized: true,
          isPlaying: true,
          duration: Duration(minutes: 10),
          position: Duration(seconds: 3),
        ),
      );
      expect(player.subtitlePayload.value?.textLines, ['External cue']);

      // Positive sub-delay shifts cue appearance later (at 3s with +2s delay, effective is 1s -> hidden).
      await player.setProperty('sub-delay', '2.0');
      expect(player.subtitlePayload.value, isNull);
      await player.setProperty('sub-delay', '0.0');
      expect(player.subtitlePayload.value?.textLines, ['External cue']);

      // Sticky hide/restore via sub-visibility.
      await player.setProperty('sub-visibility', 'no');
      expect(player.subtitlePayload.value, isNull);
      expect(player.state.track.subtitle, SubtitleTrack.off);

      // Selecting while hidden remembers the track without displaying it.
      await player.selectSubtitleTrack(sidecar);
      expect(player.subtitlePayload.value, isNull);

      await player.setProperty('sub-visibility', 'yes');
      expect(player.subtitlePayload.value?.textLines, ['External cue']);

      // Switching off allows embedded bitmap captions to display.
      await player.selectSubtitleTrack(SubtitleTrack.off);
      expect(player.subtitlePayload.value, isNull);
    });

    test('propagates embedded Tizen bitmap captions when no external subtitle is selected', () async {
      late _FakeTizenVideoBackend backend;
      final player = PlayerTizen(
        backendFactory: ({required url, formatHint, httpHeaders = const {}}) {
          backend = _FakeTizenVideoBackend(url: url, formatHint: formatHint, httpHeaders: httpHeaders);
          return backend;
        },
      );
      addTearDown(player.dispose);

      await player.open(const Media('https://plex.local/movie.mkv'));
      final bytes = Uint8List.fromList([137, 80, 78, 71]);
      backend.emit(
        TizenBackendSnapshot(
          isInitialized: true,
          isPlaying: true,
          duration: const Duration(minutes: 5),
          subtitlePayload: TizenSubtitlePayload(pictureBytes: bytes, pictureWidth: 640, pictureHeight: 120),
        ),
      );
      expect(player.subtitlePayload.value?.isBitmap, isTrue);
      expect(player.subtitlePayload.value?.pictureBytes, bytes);
    });

    test('open() emits PlayerError.decodeFailed and disposes backend on initializeTimeout', () async {
      late _FakeTizenVideoBackend backend;
      final errors = <PlayerError>[];
      final player = PlayerTizen(
        initializeTimeout: const Duration(milliseconds: 25),
        backendFactory: ({required url, formatHint, httpHeaders = const {}}) {
          backend = _FakeTizenVideoBackend(url: url, formatHint: formatHint, httpHeaders: httpHeaders)
            ..initializeDelay = const Duration(milliseconds: 200);
          return backend;
        },
      );
      addTearDown(player.dispose);
      final sub = player.streams.error.listen(errors.add);
      addTearDown(sub.cancel);

      await player.open(const Media('https://plex.local/hung.mkv'));
      await Future<void>.delayed(Duration.zero);

      expect(errors, hasLength(1));
      expect(errors.single.cause, PlayerError.decodeFailed);
      expect(errors.single.message, contains('TimeoutException'));
      expect(player.state.buffering, isFalse);
      expect(backend.disposed, isTrue);
      expect(backend.listenerCount, 0);
    });

    testWidgets('buildVideoSurface rebuilds after open() and updates layout for boxFitMode 0/1/2', (tester) async {
      late _FakeTizenVideoBackend backend;
      final player = PlayerTizen(
        backendFactory: ({required url, formatHint, httpHeaders = const {}}) {
          backend = _FakeTizenVideoBackend(url: url, formatHint: formatHint, httpHeaders: httpHeaders)
            .._snapshot = const TizenBackendSnapshot(width: 1920, height: 800);
          return backend;
        },
      );
      addTearDown(() async => player.dispose());

      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: SizedBox(width: 800, height: 600, child: player.buildVideoSurface()),
        ),
      );
      expect(find.byKey(const ValueKey('fake-videohole-surface')), findsNothing);

      await player.open(const Media('https://plex.local/scope.mkv'));
      await tester.pump();
      expect(find.byKey(const ValueKey('fake-videohole-surface')), findsOneWidget);

      // Mode 0 (contain): 1920x800 (2.4:1) fitted inside 800x600 -> 800x333.33
      var size = tester.getSize(find.byKey(const ValueKey('fake-videohole-surface')));
      expect(size.width, closeTo(800.0, 0.1));
      expect(size.height, closeTo(800.0 / 2.4, 0.1));

      // Mode 1 (cover): 1920x800 scaled to cover 800x600 -> 1440x600 (real size, no FittedBox)
      await player.setBoxFitMode(1);
      await tester.pump();
      expect(find.byType(FittedBox), findsNothing);
      size = tester.getSize(find.byKey(const ValueKey('fake-videohole-surface')));
      expect(size.width, closeTo(1440.0, 0.1));
      expect(size.height, closeTo(600.0, 0.1));

      // Mode 2 (fill): stretched to full viewport 800x600
      await player.setBoxFitMode(2);
      await tester.pump();
      size = tester.getSize(find.byKey(const ValueKey('fake-videohole-surface')));
      expect(size.width, closeTo(800.0, 0.1));
      expect(size.height, closeTo(600.0, 0.1));
    });

    test('setRate clamps bounds and falls back cleanly when Tizen rejects rate', () async {
      late _FakeTizenVideoBackend backend;
      final player = PlayerTizen(
        backendFactory: ({required url, formatHint, httpHeaders = const {}}) {
          backend = _FakeTizenVideoBackend(url: url, formatHint: formatHint, httpHeaders: httpHeaders);
          return backend;
        },
      );
      addTearDown(player.dispose);

      await player.open(const Media('https://plex.local/movie.mkv'));

      await player.setRate(12.0);
      expect(player.state.rate, 8.0);
      expect(backend.speedCalls.last, 8.0);

      await player.setRate(0.1);
      expect(player.state.rate, 0.25);
      expect(backend.speedCalls.last, 0.25);

      backend.speedError = Exception('rate rejected in last 3 seconds');
      await player.setRate(1.05);
      expect(player.state.rate, 0.25);
    });

    test('seek resets speed to 1.0 before seek, restores afterward, and emits playbackRestart', () async {
      late _FakeTizenVideoBackend backend;
      final player = PlayerTizen(
        backendFactory: ({required url, formatHint, httpHeaders = const {}}) {
          backend = _FakeTizenVideoBackend(url: url, formatHint: formatHint, httpHeaders: httpHeaders);
          return backend;
        },
      );
      addTearDown(player.dispose);

      await player.open(
        const Media('https://plex.local/movie.mkv'),
        timelineOffset: const Duration(seconds: 30),
        timelineDuration: const Duration(minutes: 10),
      );
      await player.setRate(1.5);
      backend.speedCalls.clear();

      var restarts = 0;
      final sub = player.streams.playbackRestart.listen((_) => restarts++);
      addTearDown(sub.cancel);

      await player.seek(const Duration(seconds: 90));
      await Future<void>.delayed(Duration.zero);
      expect(backend.speedCalls, [1.0, 1.5]);
      expect(backend.seeks, [const Duration(seconds: 60)]);
      expect(player.currentPosition, const Duration(seconds: 90));
      expect(restarts, 1);

      // If restoring rate fails, state.rate falls back to 1.0.
      backend.rejectSpeedOnRestore = true;
      await player.seek(const Duration(seconds: 120));
      expect(player.state.rate, 1.0);
    });

    test('stop retains position, duration, and selected track for TV background suspend/resume', () async {
      late _FakeTizenVideoBackend backend;
      final player = PlayerTizen(
        backendFactory: ({required url, formatHint, httpHeaders = const {}}) {
          backend = _FakeTizenVideoBackend(url: url, formatHint: formatHint, httpHeaders: httpHeaders)
            ..audioTracks = const [
              TizenVideoTrackInfo(id: 7, type: TizenTrackType.audio, mimeType: 'audio/aac', language: 'fra'),
            ];
          return backend;
        },
      );
      addTearDown(player.dispose);

      await player.open(const Media('https://plex.local/movie.mkv'));
      final audio = player.state.tracks.audio.single;
      await player.selectAudioTrack(audio);
      backend.emit(
        const TizenBackendSnapshot(
          isInitialized: true,
          isPlaying: true,
          duration: Duration(minutes: 10),
          position: Duration(minutes: 2, seconds: 15),
        ),
      );

      await player.stop();
      expect(player.state.playing, isFalse);
      expect(player.state.position, const Duration(minutes: 2, seconds: 15));
      expect(player.state.duration, const Duration(minutes: 10));
      expect(player.state.track.audio, audio);
      expect(player.subtitlePayload.value, isNull);
    });

    test('PlayerTizen.audio() is a safe no-op stub and dispose is idempotent', () async {
      final audio = PlayerTizen.audio();
      expect(audio.isAudioStub, isTrue);
      expect(audio.playerType, 'videohole');

      await audio.open(const Media('https://plex.local/song.mp3'));
      await audio.play();
      await audio.pause();
      await audio.seek(const Duration(seconds: 10));
      await audio.setRate(1.5);
      await audio.setVolume(50);
      await audio.stop();
      expect(await audio.getProperty('pause'), isNull);
      expect(audio.disposed, isFalse);

      await audio.dispose();
      await audio.dispose();
      expect(audio.disposed, isTrue);
    });
  });

  group('PlayerTizen regression tests', () {
    test('converts bufferedPercent (0-100) into buffered Duration relative to media duration', () async {
      late _FakeTizenVideoBackend backend;
      final player = PlayerTizen(
        backendFactory: ({required url, formatHint, httpHeaders = const {}}) {
          backend = _FakeTizenVideoBackend(url: url, formatHint: formatHint, httpHeaders: httpHeaders);
          return backend;
        },
      );
      addTearDown(player.dispose);

      await player.open(const Media('https://plex.local/movie.mkv'));
      backend.emit(
        const TizenBackendSnapshot(
          isInitialized: true,
          isPlaying: true,
          duration: Duration(seconds: 200),
          bufferedPercent: 25,
        ),
      );
      expect(player.state.buffer, const Duration(seconds: 50));

      backend.emit(
        const TizenBackendSnapshot(
          isInitialized: true,
          isPlaying: true,
          duration: Duration(seconds: 200),
          bufferedPercent: 150,
        ),
      );
      expect(player.state.buffer, const Duration(seconds: 200));

      backend.emit(
        const TizenBackendSnapshot(
          isInitialized: true,
          isPlaying: true,
          duration: Duration(seconds: 200),
          bufferedPercent: -10,
        ),
      );
      expect(player.state.buffer, Duration.zero);
    });

    test('overlapping seeks at rate=2.0 restore speed only after final seek completes', () async {
      late _FakeTizenVideoBackend backend;
      final c1 = Completer<void>();
      final c2 = Completer<void>();
      var call = 0;

      final player = PlayerTizen(
        backendFactory: ({required url, formatHint, httpHeaders = const {}}) {
          backend = _FakeTizenVideoBackend(url: url, formatHint: formatHint, httpHeaders: httpHeaders)
            ..onSeekTo = (_) => (++call == 1 ? c1.future : c2.future);
          return backend;
        },
      );
      addTearDown(player.dispose);

      await player.open(const Media('https://plex.local/movie.mkv'));
      await player.setRate(2.0);
      backend.speedCalls.clear();

      final f1 = player.seek(const Duration(seconds: 30));
      await Future<void>.delayed(Duration.zero);
      final f2 = player.seek(const Duration(seconds: 60));
      await Future<void>.delayed(Duration.zero);

      expect(backend.speedCalls, [1.0]);
      c1.complete();
      await f1;
      expect(backend.speedCalls, [1.0]);

      c2.complete();
      await f2;
      expect(backend.speedCalls, [1.0, 2.0]);
    });

    test('setRate during in-flight seek defers backend speed write and restores new desired rate', () async {
      late _FakeTizenVideoBackend backend;
      final gate = Completer<void>();

      final player = PlayerTizen(
        backendFactory: ({required url, formatHint, httpHeaders = const {}}) {
          backend = _FakeTizenVideoBackend(url: url, formatHint: formatHint, httpHeaders: httpHeaders)
            ..onSeekTo = (_) => gate.future;
          return backend;
        },
      );
      addTearDown(player.dispose);

      await player.open(const Media('https://plex.local/movie.mkv'));
      await player.setRate(2.0);
      backend.speedCalls.clear();

      final f1 = player.seek(const Duration(seconds: 30));
      await Future<void>.delayed(Duration.zero);
      await player.setRate(1.5);
      expect(player.state.rate, 1.5);
      expect(backend.speedCalls, [1.0]);

      gate.complete();
      await f1;
      expect(backend.speedCalls, [1.0, 1.5]);
    });

    test('seekTo throw restores _appliedRate so subsequent seeks stay synced', () async {
      late _FakeTizenVideoBackend backend;
      final player = PlayerTizen(
        backendFactory: ({required url, formatHint, httpHeaders = const {}}) {
          backend = _FakeTizenVideoBackend(url: url, formatHint: formatHint, httpHeaders: httpHeaders);
          return backend;
        },
      );
      addTearDown(player.dispose);

      await player.open(const Media('https://plex.local/movie.mkv'));
      await player.setRate(2.0);
      backend.speedCalls.clear();

      backend.seekError = StateError('seek boom');
      await expectLater(player.seek(const Duration(seconds: 30)), throwsA(isA<StateError>()));
      expect(backend.speedCalls, [1.0, 2.0]);
      expect(player.state.rate, 2.0);

      backend.seekError = null;
      backend.speedCalls.clear();
      await player.seek(const Duration(seconds: 40));
      expect(backend.speedCalls, [1.0, 2.0]);
    });

    test('stale seek completing after open() does not overwrite new media position', () async {
      final backends = <_FakeTizenVideoBackend>[];
      final seekGate = Completer<void>();

      final player = PlayerTizen(
        backendFactory: ({required url, formatHint, httpHeaders = const {}}) {
          final b = _FakeTizenVideoBackend(url: url, formatHint: formatHint, httpHeaders: httpHeaders);
          if (backends.isEmpty) {
            b.onSeekTo = (_) => seekGate.future;
          }
          backends.add(b);
          return b;
        },
      );
      addTearDown(player.dispose);

      await player.open(const Media('https://plex.local/movie1.mkv'));
      final staleSeek = player.seek(const Duration(minutes: 5));
      await Future<void>.delayed(Duration.zero);

      await player.open(const Media('https://plex.local/movie2.mkv'));
      expect(player.currentPosition, Duration.zero);

      seekGate.complete();
      await staleSeek;
      expect(player.currentPosition, Duration.zero);
    });

    test('_hiddenSubtitleTrackId is cleared across open()', () async {
      var openCount = 0;
      final player = PlayerTizen(
        backendFactory: ({required url, formatHint, httpHeaders = const {}}) {
          openCount++;
          return _FakeTizenVideoBackend(url: url, formatHint: formatHint, httpHeaders: httpHeaders)
            ..textTracks = [
              TizenVideoTrackInfo(
                id: 2,
                type: TizenTrackType.text,
                mimeType: 'text/vtt',
                language: openCount == 1 ? 'eng' : 'fra',
              ),
            ];
        },
      );
      addTearDown(player.dispose);

      await player.open(const Media('https://plex.local/movie1.mkv'));
      await player.selectSubtitleTrack(player.state.tracks.subtitle.single);
      await player.setProperty('sub-visibility', 'no');

      await player.open(const Media('https://plex.local/movie2.mkv'));
      await player.setProperty('sub-visibility', 'yes');
      expect(player.state.track.subtitle, isNull);
    });

    test('guards non-finite sub-delay and setRate values and clamps sub-delay to +/-300s', () async {
      late _FakeTizenVideoBackend backend;
      final player = PlayerTizen(
        backendFactory: ({required url, formatHint, httpHeaders = const {}}) {
          backend = _FakeTizenVideoBackend(url: url, formatHint: formatHint, httpHeaders: httpHeaders);
          return backend;
        },
      );
      addTearDown(player.dispose);

      await player.open(const Media('https://plex.local/movie.mkv'));
      await player.setRate(1.5);
      await player.setRate(double.nan);
      await player.setRate(double.infinity);
      await player.setRate(double.negativeInfinity);
      expect(player.state.rate, 1.5);

      await player.setProperty('sub-delay', '1.5');
      expect(await player.getProperty('sub-delay'), '1.5');
      await player.setProperty('sub-delay', 'NaN');
      await player.setProperty('sub-delay', 'Infinity');
      await player.setProperty('sub-delay', '-Infinity');
      expect(await player.getProperty('sub-delay'), '1.5');

      await player.setProperty('sub-delay', '99999');
      expect(await player.getProperty('sub-delay'), '300.0');
      await player.setProperty('sub-delay', '-99999');
      expect(await player.getProperty('sub-delay'), '-300.0');
    });

    test('external subtitle 404 or throw clears active URL so embedded captions display', () async {
      late _FakeTizenVideoBackend backend;
      var shouldThrow = false;
      final sidecar = SubtitleTrack.uri('https://plex.local/missing.srt', codec: 'srt');

      final player = PlayerTizen(
        backendFactory: ({required url, formatHint, httpHeaders = const {}}) {
          backend = _FakeTizenVideoBackend(url: url, formatHint: formatHint, httpHeaders: httpHeaders);
          return backend;
        },
        subtitleFetcher: (_, _) async {
          if (shouldThrow) throw TimeoutException('timed out');
          return null;
        },
      );
      addTearDown(player.dispose);

      await player.open(const Media('https://plex.local/movie.mkv'), externalSubtitles: [sidecar]);
      backend.emit(
        const TizenBackendSnapshot(
          isInitialized: true,
          isPlaying: true,
          duration: Duration(minutes: 5),
          subtitlePayload: TizenSubtitlePayload(textLines: ['Embedded line']),
        ),
      );
      expect(player.subtitlePayload.value?.textLines, ['Embedded line']);

      await player.selectSubtitleTrack(sidecar);
      expect(player.subtitlePayload.value?.textLines, ['Embedded line']);

      shouldThrow = true;
      await player.selectSubtitleTrack(sidecar);
      expect(player.subtitlePayload.value?.textLines, ['Embedded line']);
    });

    test('open() error paths dispose failed backend and clear buffering flag', () async {
      late _FakeTizenVideoBackend backend;
      final initErrorPlayer = PlayerTizen(
        backendFactory: ({required url, formatHint, httpHeaders = const {}}) {
          backend = _FakeTizenVideoBackend(url: url, formatHint: formatHint, httpHeaders: httpHeaders)
            ..initializeError = Exception('init failed');
          return backend;
        },
      );
      addTearDown(initErrorPlayer.dispose);

      await initErrorPlayer.open(const Media('https://plex.local/movie.mkv'));
      expect(initErrorPlayer.state.buffering, isFalse);
      expect(backend.disposed, isTrue);
      expect(backend.listenerCount, 0);

      final snapErrorPlayer = PlayerTizen(
        backendFactory: ({required url, formatHint, httpHeaders = const {}}) {
          backend = _FakeTizenVideoBackend(url: url, formatHint: formatHint, httpHeaders: httpHeaders)
            .._snapshot = const TizenBackendSnapshot(errorDescription: 'snap boom');
          return backend;
        },
      );
      addTearDown(snapErrorPlayer.dispose);

      await snapErrorPlayer.open(const Media('https://plex.local/movie.mkv'));
      expect(snapErrorPlayer.state.buffering, isFalse);
      expect(backend.disposed, isTrue);
      expect(backend.listenerCount, 0);
    });

    test('play() re-syncs subtitle overlay and sub-visibility toggle reuses cached external cues', () async {
      late _FakeTizenVideoBackend backend;
      var fetchCount = 0;
      final sidecar = SubtitleTrack.uri('https://plex.local/cached.srt', codec: 'srt');

      final player = PlayerTizen(
        backendFactory: ({required url, formatHint, httpHeaders = const {}}) {
          backend = _FakeTizenVideoBackend(url: url, formatHint: formatHint, httpHeaders: httpHeaders);
          return backend;
        },
        subtitleFetcher: (_, _) async {
          fetchCount++;
          return '''1
00:00:01,000 --> 00:00:10,000
Cached cue
''';
        },
      );
      addTearDown(player.dispose);

      await player.open(const Media('https://plex.local/movie.mkv'), externalSubtitles: [sidecar]);
      await player.selectSubtitleTrack(sidecar);
      backend.emit(
        const TizenBackendSnapshot(
          isInitialized: true,
          isPlaying: true,
          duration: Duration(minutes: 5),
          position: Duration(seconds: 2),
        ),
      );
      expect(fetchCount, 1);
      expect(player.subtitlePayload.value?.textLines, ['Cached cue']);

      await player.stop();
      expect(player.subtitlePayload.value, isNull);
      await player.play();
      expect(player.subtitlePayload.value?.textLines, ['Cached cue']);

      await player.setProperty('sub-visibility', 'no');
      expect(player.subtitlePayload.value, isNull);
      await player.setProperty('sub-visibility', 'yes');
      expect(fetchCount, 1);
      expect(player.subtitlePayload.value?.textLines, ['Cached cue']);
    });

    test(
      'open() emits error and fileLoadFailed without deadlocking when initialize throws and dispose hangs',
      () async {
        late _FakeTizenVideoBackend backend;
        final errors = <PlayerError>[];
        var fileLoadFailedCount = 0;

        final player = PlayerTizen(
          disposeTimeout: const Duration(milliseconds: 25),
          backendFactory: ({required url, formatHint, httpHeaders = const {}}) {
            backend = _FakeTizenVideoBackend(url: url, formatHint: formatHint, httpHeaders: httpHeaders)
              ..initializeError = Exception('FFI_LIBRARY_LOAD_FAILED')
              ..hangDispose = true;
            return backend;
          },
        );
        addTearDown(player.dispose);
        final errSub = player.streams.error.listen(errors.add);
        final failSub = player.streams.fileLoadFailed.listen((_) => fileLoadFailedCount++);
        addTearDown(errSub.cancel);
        addTearDown(failSub.cancel);

        await player.open(const Media('https://plex.local/movie.mkv')).timeout(const Duration(seconds: 2));
        await Future<void>.delayed(Duration.zero);

        expect(errors, hasLength(1));
        expect(errors.single.cause, PlayerError.decodeFailed);
        expect(errors.single.message, contains('FFI_LIBRARY_LOAD_FAILED'));
        expect(fileLoadFailedCount, 1);
        expect(player.state.buffering, isFalse);
        expect(backend.listenerCount, 0);
      },
    );

    test('dispose() completes within disposeTimeout when backend dispose hangs', () async {
      late _FakeTizenVideoBackend backend;
      final player = PlayerTizen(
        disposeTimeout: const Duration(milliseconds: 25),
        backendFactory: ({required url, formatHint, httpHeaders = const {}}) {
          backend = _FakeTizenVideoBackend(url: url, formatHint: formatHint, httpHeaders: httpHeaders)
            ..hangDispose = true;
          return backend;
        },
      );

      await player.open(const Media('https://plex.local/movie.mkv'));
      await player.dispose().timeout(const Duration(seconds: 2));

      expect(player.disposed, isTrue);
      expect(backend.listenerCount, 0);
    });
  });
}
