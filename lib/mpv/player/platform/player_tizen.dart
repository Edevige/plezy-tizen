import 'dart:async';
import 'dart:convert';
import 'dart:ffi' as ffi;
import 'dart:math' as math;

import 'package:collection/collection.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:http/http.dart' as http;
import 'package:video_player_videohole/video_player.dart' as videohole;
import 'package:video_player_videohole/video_player_platform_interface.dart' as videohole_pi;

import '../../../media/playback_rate.dart';
import '../../../models/audio_channel_limit.dart';
import '../../../services/tizen_subtitle_parser.dart';
import '../../../utils/app_logger.dart';
import '../../models.dart';
import '../audio_rendering_mode.dart';
import '../player.dart';
import '../player_state.dart';
import '../player_stream_controllers.dart';
import '../player_streams.dart';

/// Subtitle payload pushed to `TizenSubtitleOverlay`.
@immutable
class TizenSubtitlePayload {
  const TizenSubtitlePayload({this.textLines = const [], this.pictureBytes, this.pictureWidth, this.pictureHeight});

  final List<String> textLines;
  final Uint8List? pictureBytes;
  final double? pictureWidth;
  final double? pictureHeight;

  bool get isBitmap => pictureBytes != null && pictureBytes!.isNotEmpty;
  bool get isEmpty => textLines.isEmpty && !isBitmap;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is TizenSubtitlePayload &&
        listEquals(textLines, other.textLines) &&
        listEquals(pictureBytes, other.pictureBytes) &&
        pictureWidth == other.pictureWidth &&
        pictureHeight == other.pictureHeight;
  }

  @override
  int get hashCode => Object.hash(
    Object.hashAll(textLines),
    pictureBytes == null ? null : Object.hashAll(pictureBytes!),
    pictureWidth,
    pictureHeight,
  );
}

/// Subtitle styling snapshot pushed via [PlayerTizen.setSubtitleStyle].
@immutable
class TizenSubtitleStyle {
  const TizenSubtitleStyle({
    required this.fontSize,
    required this.textColor,
    required this.borderSize,
    required this.borderColor,
    required this.bgColor,
    required this.bgOpacity,
    this.subtitlePosition = 100,
    this.bold = false,
    this.italic = false,
    this.anchorToScreen = false,
  });

  final double fontSize;
  final String textColor;
  final double borderSize;
  final String borderColor;
  final String bgColor;
  final int bgOpacity;
  final int subtitlePosition;
  final bool bold;
  final bool italic;
  final bool anchorToScreen;
}

/// Track category exposed by [TizenVideoBackend].
enum TizenTrackType { video, audio, text }

/// Backend-agnostic track metadata returned by [TizenVideoBackend].
class TizenVideoTrackInfo {
  const TizenVideoTrackInfo({
    required this.id,
    required this.type,
    required this.mimeType,
    this.language,
    this.channels,
    this.bitrate,
    this.width,
    this.height,
    this.rawTrack,
  });

  final int id;
  final TizenTrackType type;
  final String mimeType;
  final String? language;
  final int? channels;
  final int? bitrate;
  final int? width;
  final int? height;
  final Object? rawTrack;
}

/// Immutable state snapshot exposed by [TizenVideoBackend].
@immutable
class TizenBackendSnapshot {
  const TizenBackendSnapshot({
    this.isInitialized = false,
    this.isPlaying = false,
    this.isBuffering = false,
    this.isCompleted = false,
    this.position = Duration.zero,
    this.duration = Duration.zero,
    this.bufferedPercent = 0,
    this.volume = 1.0,
    this.playbackSpeed = 1.0,
    this.width = 0,
    this.height = 0,
    this.errorDescription,
    this.subtitlePayload,
  });

  final bool isInitialized;
  final bool isPlaying;
  final bool isBuffering;
  final bool isCompleted;
  final Duration position;
  final Duration duration;
  final int bufferedPercent;
  final double volume;
  final double playbackSpeed;
  final int width;
  final int height;
  final String? errorDescription;
  final TizenSubtitlePayload? subtitlePayload;
}

/// Minimal abstraction over `video_player_videohole`'s `VideoPlayerController` so
/// [PlayerTizen] can be unit-tested without mocking platform channels.
abstract class TizenVideoBackend {
  Future<void> initialize();
  void addListener(VoidCallback listener);
  void removeListener(VoidCallback listener);
  TizenBackendSnapshot get snapshot;
  Widget buildView();
  Future<void> play();
  Future<void> pause();
  Future<void> seekTo(Duration position);
  Future<void> setVolume(double volume);
  Future<void> setPlaybackSpeed(double speed);
  Future<List<TizenVideoTrackInfo>> getVideoTracks();
  Future<List<TizenVideoTrackInfo>> getAudioTracks();
  Future<List<TizenVideoTrackInfo>> getTextTracks();
  Future<bool> setTrackSelection(TizenVideoTrackInfo track);
  Future<void> dispose();
}

typedef TizenBackendFactory =
    TizenVideoBackend Function({
      required String url,
      videohole_pi.VideoFormat? formatHint,
      Map<String, String> httpHeaders,
    });

typedef TizenSubtitleFetcher = Future<String?> Function(String url, Map<String, String> headers);

/// Production [TizenVideoBackend] backed by Samsung `video_player_videohole`
/// (Tizen CAPI MediaPlayer with hardware videohole overlay).
class VideoholeVideoBackend implements TizenVideoBackend {
  VideoholeVideoBackend({
    required String url,
    videohole_pi.VideoFormat? formatHint,
    Map<String, String> httpHeaders = const {},
  }) : _controller = videohole.VideoPlayerController.network(
         url,
         formatHint: formatHint,
         httpHeaders: httpHeaders,
         videoPlayerOptions: videohole_pi.VideoPlayerOptions(),
       );

  final videohole.VideoPlayerController _controller;

  @override
  Future<void> initialize() {
    try {
      if (!ffi.DynamicLibrary.process().providesSymbol('ffi_initialize')) {
        appLogger.w(
          'PlayerTizen: ffi_initialize is not visible in RTLD_DEFAULT; video_player_videohole FFI load may fail',
        );
      }
    } catch (_) {
      // Best-effort diagnostic check only.
    }
    return _controller.initialize();
  }

  @override
  void addListener(VoidCallback listener) => _controller.addListener(listener);

  @override
  void removeListener(VoidCallback listener) => _controller.removeListener(listener);

  @override
  TizenBackendSnapshot get snapshot {
    final value = _controller.value;
    final subtitlePayload = _extractSubtitlePayload(value.caption);
    return TizenBackendSnapshot(
      isInitialized: value.isInitialized,
      isPlaying: value.isPlaying,
      isBuffering: value.isBuffering,
      isCompleted: value.isCompleted,
      position: value.position,
      duration: value.duration.end,
      bufferedPercent: value.buffered,
      volume: value.volume,
      playbackSpeed: value.playbackSpeed,
      width: value.size.width.round(),
      height: value.size.height.round(),
      errorDescription: value.hasError ? value.errorDescription : null,
      subtitlePayload: subtitlePayload,
    );
  }

  static TizenSubtitlePayload? _extractSubtitlePayload(videohole.Caption caption) {
    final lines = caption.text
        .split(RegExp(r'\r?\n'))
        .map((line) => line.trim())
        .where((line) => line.isNotEmpty)
        .toList();
    if (lines.isEmpty) return null;
    return TizenSubtitlePayload(textLines: lines);
  }

  @override
  Widget buildView() {
    if (!_controller.value.isInitialized) {
      return const SizedBox.expand();
    }
    return videohole.VideoPlayer(_controller);
  }

  @override
  Future<void> play() => _controller.play();

  @override
  Future<void> pause() => _controller.pause();

  @override
  Future<void> seekTo(Duration position) => _controller.seekTo(position);

  @override
  Future<void> setVolume(double volume) => _controller.setVolume(volume.clamp(0.0, 1.0));

  @override
  Future<void> setPlaybackSpeed(double speed) => _controller.setPlaybackSpeed(speed);

  @override
  Future<List<TizenVideoTrackInfo>> getVideoTracks() async {
    final tracks = await _controller.videoTracks;
    if (tracks == null) return const [];
    return tracks
        .map(
          (t) => TizenVideoTrackInfo(
            id: t.trackId,
            type: TizenTrackType.video,
            mimeType: '',
            width: t.width,
            height: t.height,
            bitrate: t.bitrate,
            rawTrack: t,
          ),
        )
        .toList();
  }

  @override
  Future<List<TizenVideoTrackInfo>> getAudioTracks() async {
    final tracks = await _controller.audioTracks;
    if (tracks == null) return const [];
    return tracks
        .map(
          (t) => TizenVideoTrackInfo(
            id: t.trackId,
            type: TizenTrackType.audio,
            mimeType: '',
            language: t.language,
            channels: t.channel,
            bitrate: t.bitrate,
            rawTrack: t,
          ),
        )
        .toList();
  }

  @override
  Future<List<TizenVideoTrackInfo>> getTextTracks() async {
    final tracks = await _controller.textTracks;
    if (tracks == null) return const [];
    return tracks
        .map(
          (t) => TizenVideoTrackInfo(
            id: t.trackId,
            type: TizenTrackType.text,
            mimeType: '',
            language: t.language,
            rawTrack: t,
          ),
        )
        .toList();
  }

  @override
  Future<bool> setTrackSelection(TizenVideoTrackInfo track) async {
    final raw = track.rawTrack;
    if (raw is videohole.Track) {
      return _controller.setTrackSelection(raw);
    }
    return false;
  }

  @override
  Future<void> dispose() => _controller.dispose();
}

/// Samsung Tizen `video_player_videohole` (CAPI MediaPlayer hardware overlay)
/// backend implementing Plezy's [Player] interface.
class PlayerTizen with PlayerStreamControllersMixin implements Player {
  PlayerTizen({
    TizenBackendFactory? backendFactory,
    TizenSubtitleFetcher? subtitleFetcher,
    Duration initializeTimeout = const Duration(seconds: 20),
    Duration disposeTimeout = const Duration(seconds: 2),
  }) : _isAudioStub = false,
       _backendFactory = backendFactory ?? _defaultBackendFactory,
       _subtitleFetcher = subtitleFetcher ?? _defaultSubtitleFetcher,
       _initializeTimeout = initializeTimeout,
       _disposeTimeout = disposeTimeout;

  /// Safe no-op audio player stub for Tizen v1 (Music/audio-only playback is
  /// disabled on Tizen).
  factory PlayerTizen.audio() => PlayerTizen._audioStub();

  PlayerTizen._audioStub()
    : _isAudioStub = true,
      _backendFactory = _defaultBackendFactory,
      _subtitleFetcher = _defaultSubtitleFetcher,
      _initializeTimeout = const Duration(seconds: 20),
      _disposeTimeout = const Duration(seconds: 2);

  static TizenVideoBackend _defaultBackendFactory({
    required String url,
    videohole_pi.VideoFormat? formatHint,
    Map<String, String> httpHeaders = const {},
  }) => VideoholeVideoBackend(url: url, formatHint: formatHint, httpHeaders: httpHeaders);

  static Future<String?> _defaultSubtitleFetcher(String url, Map<String, String> headers) async {
    final uri = Uri.tryParse(url);
    if (uri == null) return null;
    try {
      final response = await http
          .get(uri, headers: headers.isEmpty ? null : headers)
          .timeout(const Duration(seconds: 15));
      if (response.statusCode < 200 || response.statusCode >= 300) {
        appLogger.w('PlayerTizen: external subtitle fetch failed (${response.statusCode}) for $url');
        return null;
      }
      return utf8.decode(response.bodyBytes, allowMalformed: true);
    } catch (e) {
      appLogger.w('PlayerTizen: external subtitle fetch error for $url: $e');
      return null;
    }
  }

  /// Detect MPEG-DASH vs HLS format hint from a media URL.
  @visibleForTesting
  static videohole_pi.VideoFormat? detectVideoFormat(String url) {
    final uri = Uri.tryParse(url);
    final path = (uri?.path ?? url).toLowerCase();
    if (path.endsWith('.mpd') || path.contains('.mpd')) {
      return videohole_pi.VideoFormat.dash;
    }
    if (path.endsWith('.m3u8') || path.contains('.m3u8')) {
      return videohole_pi.VideoFormat.hls;
    }
    final protocol = uri?.queryParameters['protocol']?.toLowerCase();
    if (protocol == 'dash') {
      return videohole_pi.VideoFormat.dash;
    }
    if (protocol == 'hls') {
      return videohole_pi.VideoFormat.hls;
    }
    return null;
  }

  /// Filter and canonicalize HTTP headers supported by `video_player_videohole`.
  ///
  /// Native `media_player.cc` reads `"Cookie"` and `"User-Agent"`
  /// case-sensitively and ignores all other headers, so `X-Plex-Token` must
  /// remain in the URL query string.
  @visibleForTesting
  static Map<String, String> buildHttpHeaders(Map<String, String>? headers) {
    if (headers == null || headers.isEmpty) return const {};
    final normalized = <String, String>{};
    for (final entry in headers.entries) {
      if (entry.value.isEmpty) continue;
      final key = entry.key.toLowerCase();
      if (key == 'cookie') {
        normalized['Cookie'] = entry.value;
      } else if (key == 'user-agent') {
        normalized['User-Agent'] = entry.value;
      }
    }
    return normalized;
  }

  final bool _isAudioStub;
  final TizenBackendFactory _backendFactory;
  final TizenSubtitleFetcher _subtitleFetcher;
  final Duration _initializeTimeout;
  final Duration _disposeTimeout;

  late final PlayerStreams _streams = createStreams();
  PlayerState _state = const PlayerState();
  TizenVideoBackend? _backend;
  bool _disposed = false;
  bool _isLive = false;
  int _openGeneration = 0;

  Duration _currentPosition = Duration.zero;
  Duration _timelineOffset = Duration.zero;
  Duration? _timelineDurationOverride;
  double _appliedRate = 1.0;
  double _desiredRate = 1.0;
  int _activeSeeks = 0;
  int _boxFitMode = 0;
  int _videoWidth = 0;
  int _videoHeight = 0;
  String? _lastErrorDescription;

  // Embedded track metadata returned by videohole backend for track selection lookup.
  List<TizenVideoTrackInfo> _nativeAudioTracks = const [];
  List<TizenVideoTrackInfo> _nativeTextTracks = const [];
  List<SubtitleTrack> _externalSubtitles = const [];
  Map<String, String> _mediaHeaders = const {};

  // External parsed subtitle state and sticky sub-visibility.
  String? _activeExternalSubtitleUrl;
  List<TizenSubtitleCue> _externalCues = const [];
  bool _externalCuesLoaded = false;
  TizenSubtitlePayload? _lastEmbeddedSubtitlePayload;
  bool _subtitlesHidden = false;
  String? _hiddenSubtitleTrackId;
  Duration _subDelay = Duration.zero;

  /// Reactive subtitle payload consumed by `TizenSubtitleOverlay`.
  final ValueNotifier<TizenSubtitlePayload?> subtitlePayload = ValueNotifier<TizenSubtitlePayload?>(null);

  /// Reactive subtitle style override pushed via [setSubtitleStyle].
  final ValueNotifier<TizenSubtitleStyle?> subtitleStyleNotifier = ValueNotifier<TizenSubtitleStyle?>(null);

  /// Bumped whenever the active videohole backend, video dimensions, or box-fit mode changes.
  final ValueNotifier<int> _surfaceRevision = ValueNotifier<int>(0);

  void _notifySurfaceChanged() {
    if (!_disposed) {
      _surfaceRevision.value++;
    }
  }

  /// Whether this instance is the no-op audio stub returned by [PlayerTizen.audio].
  bool get isAudioStub => _isAudioStub;

  @override
  PlayerState get state => _state;

  @override
  PlayerStreams get streams => _streams;

  @override
  Duration get currentPosition => _currentPosition;

  @override
  Duration? get outgoingSourcePosition => null;

  @override
  Duration get timelineOffset => _timelineOffset;

  @override
  bool get audioPassthroughActive => false;

  @override
  String get playerType => 'videohole';

  @override
  bool get supportsSecondarySubtitles => false;

  @override
  bool get detectsFpsAfterRender => false;

  @override
  bool get needsDecoderRefreshAfterDisplaySwitch => false;

  @override
  bool get providesNativeStats => false;

  @override
  bool get disposed => _disposed;

  /// Widget hosting the videohole overlay surface when initialized.
  ///
  /// Uses real layout sizing (`AspectRatio` / `OverflowBox`) instead of
  /// `FittedBox` because `video_player_videohole`'s `VideoPlayer` measures
  /// `RenderBox.size` directly without applying transform scales.
  Widget buildVideoSurface() {
    if (_isAudioStub || _disposed) return const SizedBox.expand();
    return ValueListenableBuilder<int>(
      valueListenable: _surfaceRevision,
      builder: (context, _, _) {
        final backend = _backend;
        if (_disposed || backend == null) return const SizedBox.expand();
        final view = backend.buildView();
        final hasDims = _videoWidth > 0 && _videoHeight > 0;
        if (!hasDims || _boxFitMode == 2) {
          return SizedBox.expand(child: view);
        }
        if (_boxFitMode == 1) {
          return LayoutBuilder(
            builder: (context, constraints) {
              final hasConstraints =
                  constraints.hasBoundedWidth &&
                  constraints.hasBoundedHeight &&
                  constraints.maxWidth > 0 &&
                  constraints.maxHeight > 0;
              if (!hasConstraints) {
                return SizedBox.expand(child: view);
              }
              final scale = math.max(constraints.maxWidth / _videoWidth, constraints.maxHeight / _videoHeight);
              final width = _videoWidth * scale;
              final height = _videoHeight * scale;
              return ClipRect(
                child: OverflowBox(
                  minWidth: width,
                  maxWidth: width,
                  minHeight: height,
                  maxHeight: height,
                  child: SizedBox(width: width, height: height, child: view),
                ),
              );
            },
          );
        }
        return Center(
          child: AspectRatio(aspectRatio: _videoWidth / _videoHeight, child: view),
        );
      },
    );
  }

  @override
  Future<void> open(
    Media media, {
    bool play = true,
    bool isLive = false,
    List<SubtitleTrack>? externalSubtitles,
    Duration? timelineDuration,
    Duration timelineOffset = Duration.zero,
  }) async {
    if (_isAudioStub || _disposed) return;

    final generation = ++_openGeneration;
    await _disposeCurrentBackend();
    if (_disposed || generation != _openGeneration) return;

    _isLive = isLive;
    _timelineOffset = timelineOffset;
    _timelineDurationOverride = timelineDuration;
    _currentPosition = media.start ?? timelineOffset;
    _appliedRate = 1.0;
    _desiredRate = 1.0;
    _activeSeeks = 0;
    _videoWidth = 0;
    _videoHeight = 0;
    _lastErrorDescription = null;
    _nativeAudioTracks = const [];
    _nativeTextTracks = const [];
    _externalSubtitles = List.unmodifiable(externalSubtitles ?? const <SubtitleTrack>[]);
    _mediaHeaders = Map.unmodifiable(media.headers ?? const <String, String>{});
    _activeExternalSubtitleUrl = null;
    _externalCues = const [];
    _externalCuesLoaded = false;
    _lastEmbeddedSubtitlePayload = null;
    _hiddenSubtitleTrackId = null;
    subtitlePayload.value = null;

    final initialTracks = Tracks(subtitle: _externalSubtitles);
    _updateState(
      _state.copyWith(
        playing: false,
        completed: false,
        buffering: true,
        position: _currentPosition,
        duration: timelineDuration ?? Duration.zero,
        seekable: false,
        buffer: Duration.zero,
        rate: 1.0,
        tracks: initialTracks,
        track: const TrackSelection(),
        hasRenderedFrame: false,
      ),
    );
    fileStartedController.add(null);
    bufferingController.add(true);
    positionController.add(_currentPosition);
    tracksController.add(initialTracks);
    if (timelineDuration != null) {
      durationController.add(timelineDuration);
    }

    final formatHint = detectVideoFormat(media.uri);
    final httpHeaders = buildHttpHeaders(_mediaHeaders);
    appLogger.i('PlayerTizen: opening media (formatHint=${formatHint?.name ?? "direct"}, isLive=$isLive)');
    final backend = _backendFactory(url: media.uri, formatHint: formatHint, httpHeaders: httpHeaders);
    _backend = backend;
    backend.addListener(_onBackendChanged);

    try {
      await backend.initialize().timeout(_initializeTimeout);
    } catch (e) {
      if (_disposed || generation != _openGeneration) {
        await _disposeBackendInstance(backend);
        return;
      }
      _backend = null;
      _notifySurfaceChanged();
      _updateState(_state.copyWith(buffering: false));
      bufferingController.add(false);
      _emitDecodeError('Tizen player initialization failed: $e');
      fileLoadFailedController.add(null);
      await _disposeBackendInstance(backend);
      return;
    }

    if (_disposed || generation != _openGeneration) {
      await _disposeBackendInstance(backend);
      return;
    }

    final snap = backend.snapshot;
    if (snap.errorDescription != null) {
      final errMsg = snap.errorDescription!;
      _backend = null;
      _notifySurfaceChanged();
      _updateState(_state.copyWith(buffering: false));
      bufferingController.add(false);
      _emitDecodeError(errMsg);
      fileLoadFailedController.add(null);
      await _disposeBackendInstance(backend);
      return;
    }

    _videoWidth = snap.width;
    _videoHeight = snap.height;
    _notifySurfaceChanged();
    final resolvedDuration = _timelineDurationOverride ?? snap.duration;
    final seekable = !isLive && resolvedDuration > Duration.zero;

    await _refreshTracks(backend, generation);
    if (_disposed || generation != _openGeneration) return;

    appLogger.i(
      'PlayerTizen: initialized (${snap.width}x${snap.height}, '
      'duration=${resolvedDuration.inSeconds}s, '
      'audioTracks=${_nativeAudioTracks.length}, '
      'textTracks=${_nativeTextTracks.length})',
    );

    _updateState(
      _state.copyWith(
        buffering: snap.isBuffering,
        duration: resolvedDuration,
        seekable: seekable,
        hasRenderedFrame: true,
      ),
    );
    bufferingController.add(snap.isBuffering);
    durationController.add(resolvedDuration);
    seekableController.add(seekable);
    fileLoadedController.add(null);
    primaryMediaReadyController.add(null);
    playbackRestartController.add(null);

    try {
      await backend.setVolume((_state.volume / 100.0).clamp(0.0, 1.0));
    } catch (e) {
      appLogger.w('PlayerTizen: failed to apply initial volume: $e');
    }

    if (_disposed || generation != _openGeneration) return;

    final start = media.start;
    if (start != null && start > _timelineOffset) {
      await seek(start);
      if (_disposed || generation != _openGeneration) return;
    }

    if (play) {
      await this.play();
    }
  }

  Future<void> _refreshTracks(TizenVideoBackend backend, int generation) async {
    try {
      _nativeAudioTracks = await backend.getAudioTracks();
    } catch (e) {
      appLogger.w('PlayerTizen: failed to query audio tracks: $e');
      _nativeAudioTracks = const [];
    }
    try {
      _nativeTextTracks = await backend.getTextTracks();
    } catch (e) {
      appLogger.w('PlayerTizen: failed to query text tracks: $e');
      _nativeTextTracks = const [];
    }
    if (_disposed || generation != _openGeneration) return;

    final audioTracks = _nativeAudioTracks
        .map(
          (t) => AudioTrack(
            id: t.id.toString(),
            language: t.language,
            codec: t.mimeType,
            channels: t.channels,
            bitrate: t.bitrate,
          ),
        )
        .toList();

    final embeddedSubs = _nativeTextTracks
        .map((t) => SubtitleTrack(id: t.id.toString(), language: t.language, codec: t.mimeType, isContainer: true))
        .toList();

    // Preserve exact external sidecar instances (full URI, isExternal: true)
    // so PlaybackSubtitleResolver.nativeTrackForSource matches them cleanly.
    final tracks = Tracks(audio: audioTracks, subtitle: [...embeddedSubs, ..._externalSubtitles]);
    _updateState(_state.copyWith(tracks: tracks));
    tracksController.add(tracks);
  }

  void _onBackendChanged() {
    final backend = _backend;
    if (_disposed || backend == null) return;
    final snap = backend.snapshot;

    final previousWidth = _videoWidth;
    final previousHeight = _videoHeight;
    if (snap.width > 0) _videoWidth = snap.width;
    if (snap.height > 0) _videoHeight = snap.height;
    if (_videoWidth != previousWidth || _videoHeight != previousHeight) {
      _notifySurfaceChanged();
    }

    final err = snap.errorDescription;
    if (err != null && err != _lastErrorDescription) {
      _emitDecodeError(err);
    }

    final duration = _timelineDurationOverride ?? snap.duration;
    final position = snap.position + _timelineOffset;
    final percent = snap.bufferedPercent.clamp(0, 100);
    final buffer = duration > Duration.zero
        ? Duration(milliseconds: (duration.inMilliseconds * percent / 100).round())
        : Duration.zero;
    final seekable = !_isLive && duration > Duration.zero;
    final playing = snap.isCompleted ? false : snap.isPlaying;

    final playingChanged = playing != _state.playing;
    final completedChanged = snap.isCompleted != _state.completed;
    final bufferingChanged = snap.isBuffering != _state.buffering;
    final durationChanged = duration > Duration.zero && duration != _state.duration;
    final seekableChanged = seekable != _state.seekable;
    final positionChanged = position != _currentPosition;
    final bufferChanged = buffer != _state.buffer;

    _currentPosition = position;
    _updateState(
      _state.copyWith(
        playing: playing,
        completed: snap.isCompleted,
        buffering: snap.isBuffering,
        position: position,
        duration: duration > Duration.zero ? duration : _state.duration,
        seekable: seekable,
        buffer: buffer,
      ),
    );

    if (playingChanged) playingController.add(playing);
    if (completedChanged) completedController.add(snap.isCompleted);
    if (bufferingChanged) bufferingController.add(snap.isBuffering);
    if (durationChanged) durationController.add(duration);
    if (seekableChanged) seekableController.add(seekable);
    if (positionChanged) positionController.add(position);
    if (bufferChanged) bufferController.add(buffer);

    _lastEmbeddedSubtitlePayload = snap.subtitlePayload;
    _syncSubtitleOverlay();
  }

  void _emitDecodeError(String message) {
    _lastErrorDescription = message;
    appLogger.e('PlayerTizen error: $message');
    if (!errorController.isClosed) {
      errorController.add(PlayerError(message, cause: PlayerError.decodeFailed));
    }
  }

  void _syncSubtitleOverlay() {
    if (_disposed) return;
    if (_subtitlesHidden) {
      if (subtitlePayload.value != null) {
        subtitlePayload.value = null;
      }
      return;
    }

    if (_activeExternalSubtitleUrl != null) {
      final effectivePosition = _currentPosition - _subDelay;
      final activeCues = TizenSubtitleParser.lookupActiveCues(_externalCues, effectivePosition);
      if (activeCues.isEmpty) {
        if (subtitlePayload.value != null) {
          subtitlePayload.value = null;
        }
      } else {
        final lines = activeCues.map((c) => c.text).where((t) => t.isNotEmpty).toList();
        subtitlePayload.value = lines.isEmpty ? null : TizenSubtitlePayload(textLines: lines);
      }
      return;
    }

    final selectedSub = _state.track.subtitle;
    if (selectedSub != null && selectedSub.id == SubtitleTrack.off.id) {
      if (subtitlePayload.value != null) {
        subtitlePayload.value = null;
      }
      return;
    }

    final embedded = _lastEmbeddedSubtitlePayload;
    subtitlePayload.value = (embedded == null || embedded.isEmpty) ? null : embedded;
  }

  @override
  Future<void> play() async {
    if (_isAudioStub || _disposed) return;
    final backend = _backend;
    if (backend == null) return;
    await backend.play();
    if (_disposed) return;
    _updateState(_state.copyWith(playing: true, completed: false));
    playingController.add(true);
    _syncSubtitleOverlay();
  }

  @override
  Future<void> pause() async {
    if (_isAudioStub || _disposed) return;
    final backend = _backend;
    if (backend == null) return;
    await backend.pause();
    if (_disposed) return;
    _updateState(_state.copyWith(playing: false));
    playingController.add(false);
  }

  @override
  Future<void> playOrPause() async {
    if (_isAudioStub || _disposed) return;
    if (_state.playing) {
      await pause();
    } else {
      await play();
    }
  }

  @override
  Future<void> stop() async {
    if (_isAudioStub || _disposed) return;
    final backend = _backend;
    if (backend != null) {
      try {
        await backend.pause();
      } catch (e) {
        appLogger.w('PlayerTizen: stop pause error: $e');
      }
    }
    if (_disposed) return;
    // Retain Dart-side position, duration, and selected tracks for TV
    // background suspend/resume.
    _updateState(_state.copyWith(playing: false));
    playingController.add(false);
    subtitlePayload.value = null;
  }

  @override
  Future<void> seek(Duration position) async {
    if (_isAudioStub || _disposed) return;
    final backend = _backend;
    if (backend == null) return;
    final generation = _openGeneration;

    var target = position < Duration.zero ? Duration.zero : position;
    if (_state.duration > Duration.zero && target > _state.duration) {
      target = _state.duration;
    }
    final sourceTarget = target - _timelineOffset;
    final clampedSource = sourceTarget < Duration.zero ? Duration.zero : sourceTarget;

    playheadJumpController.add(target);

    // Reset playback speed to 1.0 around seekTo for Tizen MediaPlayer stability.
    // Ref-count overlapping seeks so speed is reset on 0 -> 1 and restored
    // to the latest _desiredRate on 1 -> 0.
    _activeSeeks++;
    final isFirstActiveSeek = _activeSeeks == 1;
    if (isFirstActiveSeek && _appliedRate != 1.0) {
      try {
        await backend.setPlaybackSpeed(1.0);
        if (!_disposed && generation == _openGeneration) {
          _appliedRate = 1.0;
        }
      } catch (e) {
        appLogger.w('PlayerTizen: failed to reset speed before seek: $e');
      }
    }

    if (_disposed || generation != _openGeneration) {
      if (generation == _openGeneration) _activeSeeks--;
      return;
    }

    try {
      await backend.seekTo(clampedSource);
    } finally {
      if (generation == _openGeneration) {
        _activeSeeks--;
        if (_activeSeeks == 0 && !_disposed && _appliedRate != _desiredRate) {
          final restoreRate = _desiredRate;
          try {
            await backend.setPlaybackSpeed(restoreRate);
            if (!_disposed && generation == _openGeneration) {
              _appliedRate = restoreRate;
            }
          } catch (e) {
            appLogger.w('PlayerTizen: failed to restore speed ($restoreRate) after seek: $e');
            if (!_disposed && generation == _openGeneration) {
              _appliedRate = 1.0;
              _desiredRate = 1.0;
              _updateState(_state.copyWith(rate: 1.0));
              rateController.add(1.0);
            }
          }
        }
      }
    }

    if (_disposed || generation != _openGeneration) return;
    _currentPosition = target;
    _updateState(_state.copyWith(position: target, completed: false));
    positionController.add(target);
    _syncSubtitleOverlay();
    playbackRestartController.add(null);
  }

  @override
  Future<void> setNext(Media? media) async {}

  @override
  Future<void> selectAudioTrack(AudioTrack track) async {
    if (_isAudioStub || _disposed) return;
    final backend = _backend;
    if (backend == null) return;

    final nativeTrack = _nativeAudioTracks.firstWhereOrNull((t) => t.id.toString() == track.id);
    if (nativeTrack == null) {
      appLogger.w('PlayerTizen: audio track ${track.id} not found in native tracks');
      return;
    }

    final ok = await backend.setTrackSelection(nativeTrack);
    if (_disposed || !ok) return;
    final selection = _state.track.copyWith(audio: track);
    _updateState(_state.copyWith(track: selection));
    trackController.add(selection);
  }

  @override
  Future<void> selectSubtitleTrack(SubtitleTrack track) async {
    if (_isAudioStub || _disposed) return;

    // Mirror PlayerAndroid sticky sub-visibility semantics: selecting a track
    // while hidden records it for restore without revealing it immediately.
    if (_subtitlesHidden) {
      _hiddenSubtitleTrackId = track.id == SubtitleTrack.off.id ? null : track.id;
      _activeExternalSubtitleUrl = null;
      _externalCues = const [];
      _externalCuesLoaded = false;
      subtitlePayload.value = null;
      final selection = _state.track.copyWith(subtitle: SubtitleTrack.off);
      _updateState(_state.copyWith(track: selection));
      trackController.add(selection);
      return;
    }

    await _applySubtitleTrack(track);
  }

  Future<void> _applySubtitleTrack(SubtitleTrack track) async {
    if (track.id == SubtitleTrack.off.id) {
      _activeExternalSubtitleUrl = null;
      _externalCues = const [];
      _externalCuesLoaded = false;
      subtitlePayload.value = null;
      final selection = _state.track.copyWith(subtitle: SubtitleTrack.off);
      _updateState(_state.copyWith(track: selection));
      trackController.add(selection);
      return;
    }

    if (track.isExternal && track.uri != null && track.uri!.isNotEmpty) {
      final url = track.uri!;
      if (_activeExternalSubtitleUrl == url && _externalCuesLoaded) {
        final selection = _state.track.copyWith(subtitle: track);
        _updateState(_state.copyWith(track: selection));
        trackController.add(selection);
        _syncSubtitleOverlay();
        return;
      }

      final generation = _openGeneration;
      _activeExternalSubtitleUrl = url;
      _externalCues = const [];
      _externalCuesLoaded = false;
      subtitlePayload.value = null;
      final selection = _state.track.copyWith(subtitle: track);
      _updateState(_state.copyWith(track: selection));
      trackController.add(selection);

      String? content;
      try {
        content = await _subtitleFetcher(url, _mediaHeaders);
      } catch (e) {
        appLogger.w('PlayerTizen: external subtitle fetcher error for $url: $e');
        content = null;
      }
      if (_disposed || generation != _openGeneration || _activeExternalSubtitleUrl != url) {
        return;
      }
      if (content == null) {
        // Clear active external URL so embedded captions are not permanently masked.
        _activeExternalSubtitleUrl = null;
        _externalCues = const [];
        _externalCuesLoaded = false;
        _syncSubtitleOverlay();
        return;
      }
      _externalCues = content.isEmpty ? const [] : TizenSubtitleParser.parse(content, formatHint: track.codec ?? url);
      _externalCuesLoaded = true;
      _syncSubtitleOverlay();
      return;
    }

    // Embedded videohole text track.
    _activeExternalSubtitleUrl = null;
    _externalCues = const [];
    _externalCuesLoaded = false;
    final backend = _backend;
    if (backend == null) return;

    final nativeTrack = _nativeTextTracks.firstWhereOrNull((t) => t.id.toString() == track.id);
    if (nativeTrack == null) {
      appLogger.w('PlayerTizen: subtitle track ${track.id} not found in native tracks');
      return;
    }

    final ok = await backend.setTrackSelection(nativeTrack);
    if (_disposed || !ok) return;
    final selection = _state.track.copyWith(subtitle: track);
    _updateState(_state.copyWith(track: selection));
    trackController.add(selection);
    _syncSubtitleOverlay();
  }

  @override
  Future<void> selectSecondarySubtitleTrack(SubtitleTrack track) async {}

  @override
  Future<void> setVolume(double volume) async {
    if (_isAudioStub || _disposed) return;
    final clamped = volume.clamp(0.0, 100.0);
    final backend = _backend;
    if (backend != null) {
      await backend.setVolume(clamped / 100.0);
    }
    if (_disposed) return;
    _updateState(_state.copyWith(volume: clamped));
    volumeController.add(clamped);
  }

  @override
  Future<void> setRate(double rate) async {
    if (_isAudioStub || _disposed || !rate.isFinite) return;
    final clamped = rate.clamp(minimumPlaybackRate, maximumPlaybackRate);
    _desiredRate = clamped;
    final backend = _backend;
    if (backend == null || _activeSeeks > 0) {
      if (backend == null) {
        _appliedRate = clamped;
      }
      _updateState(_state.copyWith(rate: clamped));
      rateController.add(clamped);
      return;
    }

    try {
      await backend.setPlaybackSpeed(clamped);
      if (_disposed) return;
      _appliedRate = clamped;
      _updateState(_state.copyWith(rate: clamped));
      rateController.add(clamped);
    } catch (e) {
      // Tizen MediaPlayer may reject fractional speeds on some hardware. Keep
      // state.rate aligned with the actual applied speed.
      appLogger.w('PlayerTizen: setRate($clamped) rejected, keeping $_appliedRate: $e');
      if (_disposed) return;
      _desiredRate = _appliedRate;
      _updateState(_state.copyWith(rate: _appliedRate));
      rateController.add(_appliedRate);
    }
  }

  @override
  Future<void> setAudioDevice(AudioDevice device) async {}

  @override
  Future<void> setProperty(String name, String value) async {
    if (_isAudioStub || _disposed) return;
    switch (name) {
      case 'pause':
        if (value == 'yes') {
          await pause();
        } else {
          await play();
        }
      case 'volume':
        await setVolume(double.tryParse(value) ?? 100.0);
      case 'speed':
        await setRate(double.tryParse(value) ?? 1.0);
      case 'sub-visibility':
        if (value == 'no') {
          if (_subtitlesHidden) return;
          _subtitlesHidden = true;
          final current = _state.track.subtitle;
          _hiddenSubtitleTrackId = current != null && current.id != SubtitleTrack.off.id ? current.id : null;
          subtitlePayload.value = null;
          if (_hiddenSubtitleTrackId != null) {
            final selection = _state.track.copyWith(subtitle: SubtitleTrack.off);
            _updateState(_state.copyWith(track: selection));
            trackController.add(selection);
          }
        } else {
          if (!_subtitlesHidden) return;
          _subtitlesHidden = false;
          final storedId = _hiddenSubtitleTrackId;
          _hiddenSubtitleTrackId = null;
          if (storedId != null) {
            final track = _state.tracks.subtitle.firstWhereOrNull((t) => t.id == storedId);
            if (track != null) {
              await _applySubtitleTrack(track);
            }
          }
          _syncSubtitleOverlay();
        }
      case 'sub-delay':
        final seconds = double.tryParse(value);
        if (seconds == null || !seconds.isFinite) return;
        final clamped = seconds.clamp(-300.0, 300.0);
        _subDelay = Duration(milliseconds: (clamped * 1000).round());
        _syncSubtitleOverlay();
      default:
        // Safely ignore mpv-only properties (hdr-enabled, video-aspect-override,
        // panscan, sub-ass-force-margins, video-zoom, etc.).
        break;
    }
  }

  @override
  Future<String?> getProperty(String name) async {
    if (_isAudioStub || _disposed) return null;
    return switch (name) {
      'pause' => _state.playing ? 'no' : 'yes',
      'volume' => _state.volume.toString(),
      'speed' => _state.rate.toString(),
      'time-pos' => ((_currentPosition - _timelineOffset).inMicroseconds / 1000000.0).toString(),
      'duration' => (_state.duration.inMicroseconds / 1000000.0).toString(),
      'seekable' => _state.seekable ? 'yes' : 'no',
      'width' || 'dwidth' => _videoWidth > 0 ? _videoWidth.toString() : null,
      'height' || 'dheight' => _videoHeight > 0 ? _videoHeight.toString() : null,
      'sub-visibility' => _subtitlesHidden ? 'no' : 'yes',
      'sub-delay' => (_subDelay.inMicroseconds / 1000000.0).toString(),
      _ => null,
    };
  }

  @override
  Future<void> setLogLevel(String level) async {}

  @override
  Future<void> command(List<String> args) async {}

  @override
  Future<void> awaitDisplayModeSwitch({int extraDelayMs = 0}) async {}

  @override
  VideoDecoderHold? holdVideoDecoderAtPreload() => null;

  @override
  Future<void> configureSubtitleFonts() async {}

  @override
  Future<void> setAudioPassthrough(bool enabled) async {}

  @override
  Future<AudioRenderingMode?> getAudioRenderingMode() async => null;

  @override
  Future<void> setAudioNormalization(bool enabled) async {}

  @override
  Future<void> setAudioChannelLimit(
    AudioChannelLimit limit, {
    required int centerBoostDb,
    required bool normalize,
  }) async {}

  @override
  Future<bool> setVisible(bool visible, {bool restoreOnWindowVisible = false}) async => true;

  @override
  Future<void> updateFrame() async {}

  @override
  Future<bool> isHdrOutputSupported() async => true;

  @override
  Future<bool> setVideoFrameRate(
    double fps,
    int durationMs, {
    int extraDelayMs = 0,
    int videoWidth = 0,
    int videoHeight = 0,
    bool matchResolution = false,
  }) async => false;

  @override
  Future<void> clearVideoFrameRate() async {}

  @override
  Future<void> setSubtitleStyle({
    required double fontSize,
    required String textColor,
    required double borderSize,
    required String borderColor,
    required String bgColor,
    required int bgOpacity,
    int subtitlePosition = 100,
    bool bold = false,
    bool italic = false,
    bool anchorToScreen = false,
  }) async {
    if (_isAudioStub || _disposed) return;
    subtitleStyleNotifier.value = TizenSubtitleStyle(
      fontSize: fontSize,
      textColor: textColor,
      borderSize: borderSize,
      borderColor: borderColor,
      bgColor: bgColor,
      bgOpacity: bgOpacity,
      subtitlePosition: subtitlePosition,
      bold: bold,
      italic: italic,
      anchorToScreen: anchorToScreen,
    );
  }

  @override
  Future<void> setBoxFitMode(int mode) async {
    if (_isAudioStub || _disposed) return;
    _boxFitMode = mode;
    _notifySurfaceChanged();
  }

  @override
  Future<void> setVideoZoom(double scale) async {}

  @override
  Future<Map<String, dynamic>> getStats() async => const {};

  @override
  Future<String> runtimePlayerType() async => playerType;

  @override
  Future<bool> requestAudioFocus() async => true;

  @override
  Future<void> abandonAudioFocus() async {}

  void _updateState(PlayerState next) {
    _state = next;
  }

  Future<void> _disposeCurrentBackend() async {
    final backend = _backend;
    _backend = null;
    _notifySurfaceChanged();
    if (backend != null) {
      await _disposeBackendInstance(backend);
    }
  }

  Future<void> _disposeBackendInstance(TizenVideoBackend backend) async {
    backend.removeListener(_onBackendChanged);
    try {
      await backend.dispose().timeout(_disposeTimeout);
    } catch (e) {
      appLogger.w('PlayerTizen: backend dispose error: $e');
    }
  }

  @override
  Future<void> dispose({bool preserveDisplayMode = false}) async {
    if (_disposed) return;
    _disposed = true;
    _openGeneration++;
    await _disposeCurrentBackend();
    _surfaceRevision.dispose();
    subtitlePayload.dispose();
    subtitleStyleNotifier.dispose();
    await closeStreamControllers();
  }
}
