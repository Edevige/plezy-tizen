import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/media/media_display_criteria.dart';
import 'package:plezy/media/media_source_info.dart';
import 'package:plezy/media/media_version.dart';
import 'package:plezy/models/plex/plex_video_playback_data.dart';
import 'package:plezy/services/tizen_playback_profile.dart';

PlexVideoPlaybackData _buildPlaybackData({
  String? videoCodec = 'hevc',
  String? container = 'mkv',
  int? doviProfile,
  List<MediaAudioTrack> audioTracks = const [],
  List<MediaSubtitleTrack> subtitleTracks = const [],
}) {
  return PlexVideoPlaybackData(
    videoUrl: 'http://plex.local/library/parts/1/file.mkv?X-Plex-Token=abc',
    availableVersions: [MediaVersion(id: 'v1', videoCodec: videoCodec, container: container)],
    mediaInfo: MediaSourceInfo(
      videoUrl: 'http://plex.local/library/parts/1/file.mkv?X-Plex-Token=abc',
      audioTracks: audioTracks.isEmpty ? [MediaAudioTrack(id: 1, codec: 'aac', selected: true)] : audioTracks,
      subtitleTracks: subtitleTracks,
      chapters: const [],
      displayCriteria: doviProfile == null ? null : MediaDisplayCriteria(doviProfile: doviProfile),
    ),
  );
}

void main() {
  group('defaultTizenTranscodeProtocol', () {
    test('defaults to hls with video_player_videohole under Public developer certificates', () {
      expect(defaultTizenTranscodeProtocol(), TizenTranscodeProtocol.hls);
    });
  });

  group('TizenPlaybackProfile.evaluate - mode overrides', () {
    test('forceDirectPlay bypasses unsupported codecs and burn-in', () {
      final data = _buildPlaybackData(
        videoCodec: 'vc1',
        container: 'rmvb',
        doviProfile: 5,
        audioTracks: [MediaAudioTrack(id: 1, codec: 'truehd', selected: true)],
        subtitleTracks: [MediaSubtitleTrack(id: 2, codec: 'pgs', selected: true, forced: false)],
      );

      final decision = TizenPlaybackProfile.evaluate(
        data,
        mode: TizenPlaybackMode.forceDirectPlay,
        burnComplexSubtitles: true,
      );

      expect(decision.shouldTranscode, isFalse);
      expect(decision.burnSubtitle, isFalse);
      expect(decision.reason, isNull);
    });

    test('forceTranscode always transcodes and burns only eligible embedded subtitles', () {
      final embeddedAss = _buildPlaybackData(
        subtitleTracks: [MediaSubtitleTrack(id: 2, codec: 'ass', selected: true, forced: false)],
      );
      final externalAss = _buildPlaybackData(
        subtitleTracks: [
          MediaSubtitleTrack(id: 2, codec: 'ass', key: '/library/streams/2', selected: true, forced: false),
        ],
      );

      final burnOn = TizenPlaybackProfile.evaluate(
        embeddedAss,
        mode: TizenPlaybackMode.forceTranscode,
        burnComplexSubtitles: true,
      );
      expect(burnOn.shouldTranscode, isTrue);
      expect(burnOn.burnSubtitle, isTrue);

      final burnOff = TizenPlaybackProfile.evaluate(
        embeddedAss,
        mode: TizenPlaybackMode.forceTranscode,
        burnComplexSubtitles: false,
      );
      expect(burnOff.shouldTranscode, isTrue);
      expect(burnOff.burnSubtitle, isFalse);

      final sidecar = TizenPlaybackProfile.evaluate(
        externalAss,
        mode: TizenPlaybackMode.forceTranscode,
        burnComplexSubtitles: true,
      );
      expect(sidecar.shouldTranscode, isTrue);
      expect(sidecar.burnSubtitle, isFalse);
    });
  });

  group('TizenPlaybackProfile.evaluate - S90F auto profile', () {
    test('direct plays supported video codecs in compatible containers', () {
      for (final (codec, container) in const [
        ('h264', 'mp4'),
        ('H.264', 'mkv'),
        ('hevc', 'mkv'),
        ('H265', 'mp4'),
        ('hevc', 'ts'),
        ('hevc', 'mpegts'),
        ('av1', 'webm'),
        ('vp9', 'webm'),
      ]) {
        final decision = TizenPlaybackProfile.evaluate(
          _buildPlaybackData(videoCodec: codec, container: container),
          mode: TizenPlaybackMode.auto,
          burnComplexSubtitles: false,
        );
        expect(decision.shouldTranscode, isFalse, reason: '$codec in $container should direct play');
      }
    });

    test('transcodes HEVC in containers outside MKV/MP4/TS', () {
      for (final container in const ['mov', 'avi', 'webm', 'flv']) {
        final decision = TizenPlaybackProfile.evaluate(
          _buildPlaybackData(videoCodec: 'hevc', container: container),
          mode: TizenPlaybackMode.auto,
          burnComplexSubtitles: false,
        );
        expect(decision.shouldTranscode, isTrue, reason: 'HEVC in $container must transcode on 2025 Samsung TV');
        expect(decision.reason, contains('hevc-container'));
      }
    });

    test('transcodes unsupported video codecs and exotic containers', () {
      for (final codec in const ['vc1', 'wmv3', 'wmv2', 'msmpeg4', 'divx', 'rv40', 'mpeg2video']) {
        final decision = TizenPlaybackProfile.evaluate(
          _buildPlaybackData(videoCodec: codec, container: 'mkv'),
          mode: TizenPlaybackMode.auto,
          burnComplexSubtitles: false,
        );
        expect(decision.shouldTranscode, isTrue, reason: '$codec should transcode');
      }

      for (final container in const ['rmvb', 'ogg', 'ogv']) {
        final decision = TizenPlaybackProfile.evaluate(
          _buildPlaybackData(videoCodec: 'h264', container: container),
          mode: TizenPlaybackMode.auto,
          burnComplexSubtitles: false,
        );
        expect(decision.shouldTranscode, isTrue, reason: '$container should transcode');
      }
    });

    test('transcodes Dolby Vision Profile 5 while direct playing Profile 7 and 8', () {
      final p5 = TizenPlaybackProfile.evaluate(
        _buildPlaybackData(videoCodec: 'hevc', container: 'mkv', doviProfile: 5),
        mode: TizenPlaybackMode.auto,
        burnComplexSubtitles: false,
      );
      expect(p5.shouldTranscode, isTrue);

      for (final profile in const [7, 8]) {
        final decision = TizenPlaybackProfile.evaluate(
          _buildPlaybackData(videoCodec: 'hevc', container: 'mkv', doviProfile: profile),
          mode: TizenPlaybackMode.auto,
          burnComplexSubtitles: false,
        );
        expect(decision.shouldTranscode, isFalse, reason: 'DV Profile $profile has HDR10 base layer');
      }
    });

    test('direct plays supported audio codecs and normalizes hyphens/underscores/case', () {
      for (final codec in const [
        'AAC',
        'ac3',
        'eac3',
        'EC-3',
        'e-ac-3',
        'flac',
        'opus',
        'mp3',
        'pcm',
        'lpcm',
        'PCM_S16LE',
        'pcm_s24le',
        'pcm_s32le',
        'pcm_f32le',
        'vorbis',
      ]) {
        final decision = TizenPlaybackProfile.evaluate(
          _buildPlaybackData(audioTracks: [MediaAudioTrack(id: 1, codec: codec, selected: true)]),
          mode: TizenPlaybackMode.auto,
          burnComplexSubtitles: false,
        );
        expect(decision.shouldTranscode, isFalse, reason: '$codec should direct play');
      }
    });

    test('transcodes unsupported audio codecs (DTS, DTS-HD, TrueHD, WMA, AMR, QCELP)', () {
      for (final codec in const [
        'dts',
        'dca',
        'dtshd',
        'DTS-HD',
        'dts_hd',
        'dtsx',
        'truehd',
        'mlp',
        'mlpa',
        'wma',
        'wmav2',
        'wmapro',
        'wmalossless',
        'amr',
        'qcelp',
      ]) {
        final decision = TizenPlaybackProfile.evaluate(
          _buildPlaybackData(audioTracks: [MediaAudioTrack(id: 1, codec: codec, selected: true)]),
          mode: TizenPlaybackMode.auto,
          burnComplexSubtitles: false,
        );
        expect(decision.shouldTranscode, isTrue, reason: '$codec should transcode');
      }
    });

    test('evaluates default or first audio track when none is marked selected', () {
      final defaultUnsupported = _buildPlaybackData(
        audioTracks: [
          MediaAudioTrack(id: 1, codec: 'aac', selected: false, isDefault: false),
          MediaAudioTrack(id: 2, codec: 'truehd', selected: false, isDefault: true),
        ],
      );
      expect(
        TizenPlaybackProfile.evaluate(
          defaultUnsupported,
          mode: TizenPlaybackMode.auto,
          burnComplexSubtitles: false,
        ).shouldTranscode,
        isTrue,
      );

      final firstUnsupported = _buildPlaybackData(
        audioTracks: [
          MediaAudioTrack(id: 1, codec: 'dts', selected: false, isDefault: false),
          MediaAudioTrack(id: 2, codec: 'aac', selected: false, isDefault: false),
        ],
      );
      expect(
        TizenPlaybackProfile.evaluate(
          firstUnsupported,
          mode: TizenPlaybackMode.auto,
          burnComplexSubtitles: false,
        ).shouldTranscode,
        isTrue,
      );
    });

    test('burns embedded ASS/SSA and image subtitles only when enabled; keeps external sidecars client-rendered', () {
      for (final codec in const ['ass', 'SSA', 'pgs', 'hdmv_pgs_subtitle', 'vobsub', 'dvd_subtitle', 'dvbsub']) {
        final embedded = _buildPlaybackData(
          subtitleTracks: [MediaSubtitleTrack(id: 10, codec: codec, selected: true, forced: false)],
        );
        final burnEnabled = TizenPlaybackProfile.evaluate(
          embedded,
          mode: TizenPlaybackMode.auto,
          burnComplexSubtitles: true,
        );
        expect(burnEnabled.shouldTranscode, isTrue, reason: 'embedded $codec should burn when enabled');
        expect(burnEnabled.burnSubtitle, isTrue);

        final burnDisabled = TizenPlaybackProfile.evaluate(
          embedded,
          mode: TizenPlaybackMode.auto,
          burnComplexSubtitles: false,
        );
        expect(burnDisabled.shouldTranscode, isFalse, reason: 'embedded $codec stays client-rendered when disabled');
        expect(burnDisabled.burnSubtitle, isFalse);

        final external = _buildPlaybackData(
          subtitleTracks: [
            MediaSubtitleTrack(id: 10, codec: codec, key: '/library/streams/10', selected: true, forced: false),
          ],
        );
        final externalResult = TizenPlaybackProfile.evaluate(
          external,
          mode: TizenPlaybackMode.auto,
          burnComplexSubtitles: true,
        );
        expect(externalResult.shouldTranscode, isFalse, reason: 'external $codec sidecar must not trigger transcode');
        expect(externalResult.burnSubtitle, isFalse);
      }

      // Embedded plain SRT stays client-rendered even with burnComplexSubtitles enabled.
      final embeddedSrt = _buildPlaybackData(
        subtitleTracks: [MediaSubtitleTrack(id: 11, codec: 'srt', selected: true, forced: false)],
      );
      final srtResult = TizenPlaybackProfile.evaluate(
        embeddedSrt,
        mode: TizenPlaybackMode.auto,
        burnComplexSubtitles: true,
      );
      expect(srtResult.shouldTranscode, isFalse);
      expect(srtResult.burnSubtitle, isFalse);
    });

    test('normalizes hyphenated/spaced image codecs and treats whitespace keys as embedded', () {
      for (final codec in const ['hdmv-pgs-subtitle', 'DVD SUBTITLE', 'dvb subtitle']) {
        final data = _buildPlaybackData(
          subtitleTracks: [MediaSubtitleTrack(id: 20, codec: codec, key: null, selected: true, forced: false)],
        );
        final decision = TizenPlaybackProfile.evaluate(data, mode: TizenPlaybackMode.auto, burnComplexSubtitles: true);
        expect(decision.shouldTranscode, isTrue, reason: '$codec should trigger transcode');
        expect(decision.burnSubtitle, isTrue, reason: '$codec should burn in');
      }

      final whitespaceKey = _buildPlaybackData(
        subtitleTracks: [MediaSubtitleTrack(id: 21, codec: 'ass', key: '   ', selected: true, forced: false)],
      );
      final wsDecision = TizenPlaybackProfile.evaluate(
        whitespaceKey,
        mode: TizenPlaybackMode.auto,
        burnComplexSubtitles: true,
      );
      expect(wsDecision.shouldTranscode, isTrue);
      expect(wsDecision.burnSubtitle, isTrue);
    });

    test('preferredSubtitleTrack overrides server-selected subtitle track for burn-in evaluation', () {
      final serverSrt = MediaSubtitleTrack(id: 1, codec: 'srt', selected: true, forced: false);
      final unselectedAss = MediaSubtitleTrack(id: 2, codec: 'ass', selected: false, forced: false);
      final data1 = _buildPlaybackData(subtitleTracks: [serverSrt, unselectedAss]);

      final pickAss = TizenPlaybackProfile.evaluate(
        data1,
        mode: TizenPlaybackMode.auto,
        burnComplexSubtitles: true,
        preferredSubtitleTrack: unselectedAss,
        hasPreferredSubtitleTrack: true,
      );
      expect(pickAss.shouldTranscode, isTrue);
      expect(pickAss.burnSubtitle, isTrue);

      final serverAss = MediaSubtitleTrack(id: 1, codec: 'ass', selected: true, forced: false);
      final unselectedSrt = MediaSubtitleTrack(id: 2, codec: 'srt', selected: false, forced: false);
      final data2 = _buildPlaybackData(subtitleTracks: [serverAss, unselectedSrt]);

      final pickSrt = TizenPlaybackProfile.evaluate(
        data2,
        mode: TizenPlaybackMode.auto,
        burnComplexSubtitles: true,
        preferredSubtitleTrack: unselectedSrt,
        hasPreferredSubtitleTrack: true,
      );
      expect(pickSrt.shouldTranscode, isFalse);
      expect(pickSrt.burnSubtitle, isFalse);

      final pickOff = TizenPlaybackProfile.evaluate(
        data2,
        mode: TizenPlaybackMode.auto,
        burnComplexSubtitles: true,
        preferredSubtitleTrack: null,
        hasPreferredSubtitleTrack: true,
      );
      expect(pickOff.shouldTranscode, isFalse);
      expect(pickOff.burnSubtitle, isFalse);
    });
  });
}
