import '../media/media_source_info.dart';
import '../media/media_version.dart';
import '../models/plex/plex_video_playback_data.dart';
import '../utils/codec_utils.dart';

/// User-configurable playback strategy on Samsung Tizen TVs (QE65S90FATXZT).
enum TizenPlaybackMode { auto, forceDirectPlay, forceTranscode }

/// Transcode streaming protocol used on Tizen.
///
/// Defaults to MPEG-DASH because `video_player_avplay` requires a Partner-level
/// Samsung certificate for HLS (even clear/non-DRM HLS; see
/// `flutter-tizen/plugins#1206` / PR `#1227`), whereas DASH plays under Public
/// developer certificates.
enum TizenTranscodeProtocol { dash, hls }

const String _tizenTranscodeProtocolEnv = String.fromEnvironment('TIZEN_TRANSCODE_PROTOCOL', defaultValue: 'dash');

/// Resolves the compile-time transcode protocol for Tizen (`dash` by default;
/// pass `--dart-define=TIZEN_TRANSCODE_PROTOCOL=hls` for Partner-signed builds).
TizenTranscodeProtocol defaultTizenTranscodeProtocol() {
  return switch (_tizenTranscodeProtocolEnv.trim().toLowerCase()) {
    'hls' => TizenTranscodeProtocol.hls,
    _ => TizenTranscodeProtocol.dash,
  };
}

/// Evaluation result returned by [TizenPlaybackProfile.evaluate].
class TizenPlaybackDecision {
  final bool shouldTranscode;
  final bool burnSubtitle;
  final String? reason;

  const TizenPlaybackDecision({required this.shouldTranscode, required this.burnSubtitle, this.reason});

  const TizenPlaybackDecision.directPlay() : shouldTranscode = false, burnSubtitle = false, reason = null;

  @override
  String toString() =>
      'TizenPlaybackDecision(shouldTranscode: $shouldTranscode, burnSubtitle: $burnSubtitle, reason: $reason)';
}

/// Direct Play vs. server transcode capability profile for the Samsung
/// QE65S90FATXZT (2025 S90F QD-OLED, Tizen 10.0).
class TizenPlaybackProfile {
  TizenPlaybackProfile._();

  static const Set<String> _supportedVideoCodecs = {
    'h264',
    'avc',
    'avc1',
    'h265',
    'hevc',
    'hev1',
    'hvc1',
    'av1',
    'av01',
    'vp9',
    'vp09',
  };

  static const Set<String> _hevcCodecs = {'hevc', 'h265', 'hev1', 'hvc1'};

  static const Set<String> _supportedContainers = {
    'mkv',
    'matroska',
    'mp4',
    'mov',
    'm4v',
    'webm',
    'ts',
    'mpegts',
    'avi',
    'mpg',
    'mpeg',
    'vob',
    'ps',
    '3gp',
    'flv',
    'asf',
  };

  /// Samsung 2025 TV Video Specifications state HEVC is supported only in
  /// MKV, MP4, or TS containers.
  static const Set<String> _hevcSupportedContainers = {'mkv', 'matroska', 'mp4', 'ts', 'mpegts'};

  static const Set<String> _supportedAudioCodecs = {
    'aac',
    'ac3',
    'eac3',
    'ec3',
    'eac3joc',
    'ec3joc',
    'flac',
    'opus',
    'mp3',
    'pcm',
    'lpcm',
    'pcms16le',
    'pcms24le',
    'pcms32le',
    'pcmf32le',
    'vorbis',
  };

  static const Set<String> _unsupportedAudioCodecs = {
    'dts',
    'dca',
    'dtshd',
    'dtsx',
    'truehd',
    'mlp',
    'mlpa',
    'wma',
    'wmav1',
    'wmav2',
    'wmapro',
    'wmalossless',
    'amr',
    'amrnb',
    'amrwb',
    'qcelp',
  };

  /// Evaluates whether [data] should Direct Play or transcode on Tizen under
  /// [mode] and [burnComplexSubtitles].
  ///
  /// When [hasPreferredSubtitleTrack] is true, [preferredSubtitleTrack] is
  /// inspected instead of the server-selected track in `data.mediaInfo` (so an
  /// explicit user selection — including off/`null` — drives burn-in).
  static TizenPlaybackDecision evaluate(
    PlexVideoPlaybackData data, {
    required TizenPlaybackMode mode,
    required bool burnComplexSubtitles,
    MediaSubtitleTrack? preferredSubtitleTrack,
    bool hasPreferredSubtitleTrack = false,
  }) {
    if (mode == TizenPlaybackMode.forceDirectPlay) {
      return const TizenPlaybackDecision.directPlay();
    }

    final burnTarget = burnComplexSubtitles
        ? (hasPreferredSubtitleTrack || preferredSubtitleTrack != null
              ? _embeddedComplexSubtitle(preferredSubtitleTrack)
              : _selectedEmbeddedComplexSubtitle(data.mediaInfo))
        : null;
    final shouldBurn = burnTarget != null;

    if (mode == TizenPlaybackMode.forceTranscode) {
      return TizenPlaybackDecision(
        shouldTranscode: true,
        burnSubtitle: shouldBurn,
        reason: shouldBurn ? 'force-transcode-burn-subtitle' : 'force-transcode',
      );
    }

    final version = _selectedVersion(data);
    final rawVideoCodec = version?.videoCodec;
    final videoCodec = _normalizeCodec(rawVideoCodec);
    if (videoCodec.isNotEmpty) {
      if (!_supportedVideoCodecs.contains(videoCodec)) {
        return TizenPlaybackDecision(
          shouldTranscode: true,
          burnSubtitle: shouldBurn,
          reason: 'unsupported-video-codec:${rawVideoCodec!.trim()}',
        );
      }
    }

    final rawContainer = version?.container;
    final containerTokens = _normalizeContainerTokens(rawContainer);
    if (containerTokens.isNotEmpty) {
      final hasSupportedContainer = containerTokens.any(_supportedContainers.contains);
      if (!hasSupportedContainer) {
        return TizenPlaybackDecision(
          shouldTranscode: true,
          burnSubtitle: shouldBurn,
          reason: 'unsupported-container:${rawContainer!.trim()}',
        );
      }
      if (_hevcCodecs.contains(videoCodec) && !containerTokens.any(_hevcSupportedContainers.contains)) {
        return TizenPlaybackDecision(
          shouldTranscode: true,
          burnSubtitle: shouldBurn,
          reason: 'unsupported-hevc-container:${rawContainer!.trim()}',
        );
      }
    }

    // Dolby Vision Profile 5 has no HDR10 base layer and Samsung TVs do not
    // support Dolby Vision; Profile 7/8 carry an HDR10 base layer.
    final doviProfile = data.mediaInfo?.displayCriteria?.doviProfile;
    if (doviProfile == 5) {
      return TizenPlaybackDecision(
        shouldTranscode: true,
        burnSubtitle: shouldBurn,
        reason: 'unsupported-dolby-vision-profile-5',
      );
    }

    final audioTrack = _selectedAudioTrack(data.mediaInfo);
    final rawAudioCodec = audioTrack?.codec;
    final audioCodec = _normalizeCodec(rawAudioCodec);
    if (audioCodec.isNotEmpty) {
      if (_unsupportedAudioCodecs.contains(audioCodec) || !_supportedAudioCodecs.contains(audioCodec)) {
        return TizenPlaybackDecision(
          shouldTranscode: true,
          burnSubtitle: shouldBurn,
          reason: 'unsupported-audio-codec:${rawAudioCodec!.trim()}',
        );
      }
    }

    if (shouldBurn) {
      return TizenPlaybackDecision(
        shouldTranscode: true,
        burnSubtitle: true,
        reason: 'burn-complex-subtitle:${burnTarget.codec?.trim() ?? 'unknown'}',
      );
    }

    return const TizenPlaybackDecision.directPlay();
  }

  static MediaVersion? _selectedVersion(PlexVideoPlaybackData data) {
    if (data.selectedMediaIndex < 0 || data.selectedMediaIndex >= data.availableVersions.length) {
      return null;
    }
    return data.availableVersions[data.selectedMediaIndex];
  }

  static MediaAudioTrack? _selectedAudioTrack(MediaSourceInfo? info) {
    final tracks = info?.audioTracks;
    if (tracks == null || tracks.isEmpty) return null;
    for (final track in tracks) {
      if (track.selected) return track;
    }
    for (final track in tracks) {
      if (track.isDefault) return track;
    }
    return tracks.first;
  }

  static MediaSubtitleTrack? _selectedEmbeddedComplexSubtitle(MediaSourceInfo? info) {
    final tracks = info?.subtitleTracks;
    if (tracks == null || tracks.isEmpty) return null;
    for (final track in tracks) {
      if (track.selected) {
        return _embeddedComplexSubtitle(track);
      }
    }
    return null;
  }

  static MediaSubtitleTrack? _embeddedComplexSubtitle(MediaSubtitleTrack? selected) {
    if (selected == null) return null;
    // External sidecar tracks stay client-rendered by TizenSubtitleOverlay.
    if (selected.key != null && selected.key!.trim().isNotEmpty) return null;
    final normalized = _normalizeCodec(selected.codec);
    final imageCheckCodec = selected.codec?.trim().toLowerCase().replaceAll(RegExp(r'[\s-]+'), '_');
    if (normalized == 'ass' || normalized == 'ssa' || CodecUtils.isImageSubtitleCodec(imageCheckCodec)) {
      return selected;
    }
    return null;
  }

  static String _normalizeCodec(String? raw) {
    if (raw == null) return '';
    return raw.trim().toLowerCase().replaceAll(RegExp(r'[\s._-]+'), '');
  }

  static List<String> _normalizeContainerTokens(String? raw) {
    if (raw == null) return const [];
    return raw
        .split(',')
        .map((part) => part.trim().toLowerCase().replaceAll(RegExp(r'[\s._-]+'), ''))
        .where((part) => part.isNotEmpty)
        .toList(growable: false);
  }
}
