import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/focus/transport_keys.dart';

void main() {
  test('classifyTransportKey maps play, pause, and toggle keys', () {
    expect(classifyTransportKey(LogicalKeyboardKey.mediaPlay), TransportCommand.play);
    expect(classifyTransportKey(LogicalKeyboardKey.mediaPause), TransportCommand.pause);
    expect(classifyTransportKey(LogicalKeyboardKey.mediaPlayPause), TransportCommand.toggle);
    expect(classifyTransportKey(LogicalKeyboardKey.mediaStop), isNull);
    expect(classifyTransportKey(LogicalKeyboardKey.space), isNull);
  });

  test('classifyMediaSeekKey maps fast-forward, rewind, and skip keys', () {
    expect(classifyMediaSeekKey(LogicalKeyboardKey.mediaFastForward), MediaSeekDirection.forward);
    expect(classifyMediaSeekKey(LogicalKeyboardKey.mediaSkipForward), MediaSeekDirection.forward);
    expect(classifyMediaSeekKey(LogicalKeyboardKey.mediaRewind), MediaSeekDirection.backward);
    expect(classifyMediaSeekKey(LogicalKeyboardKey.mediaSkipBackward), MediaSeekDirection.backward);
    expect(classifyMediaSeekKey(LogicalKeyboardKey.mediaTrackNext), isNull);
  });

  test('classifyMediaTrackKey maps next and previous track keys', () {
    expect(classifyMediaTrackKey(LogicalKeyboardKey.mediaTrackNext), MediaSeekDirection.forward);
    expect(classifyMediaTrackKey(LogicalKeyboardKey.mediaTrackPrevious), MediaSeekDirection.backward);
    expect(classifyMediaTrackKey(LogicalKeyboardKey.mediaFastForward), isNull);
  });

  test('classifyPlayerSkipKey merges seek and track keys', () {
    expect(classifyPlayerSkipKey(LogicalKeyboardKey.mediaFastForward), MediaSeekDirection.forward);
    expect(classifyPlayerSkipKey(LogicalKeyboardKey.mediaTrackNext), MediaSeekDirection.forward);
    expect(classifyPlayerSkipKey(LogicalKeyboardKey.mediaRewind), MediaSeekDirection.backward);
    expect(classifyPlayerSkipKey(LogicalKeyboardKey.mediaTrackPrevious), MediaSeekDirection.backward);
    expect(classifyPlayerSkipKey(LogicalKeyboardKey.channelUp), isNull);
  });

  test('isMediaStopKey matches only mediaStop', () {
    expect(isMediaStopKey(LogicalKeyboardKey.mediaStop), isTrue);
    expect(isMediaStopKey(LogicalKeyboardKey.mediaPause), isFalse);
    expect(isMediaStopKey(LogicalKeyboardKey.escape), isFalse);
  });

  test('classifyChannelKey maps channelUp and channelDown', () {
    expect(classifyChannelKey(LogicalKeyboardKey.channelUp), MediaSeekDirection.forward);
    expect(classifyChannelKey(LogicalKeyboardKey.channelDown), MediaSeekDirection.backward);
    expect(classifyChannelKey(LogicalKeyboardKey.arrowUp), isNull);
  });

  test('isTizenExitKey matches XF86Exit HID usage and LogicalKeyboardKey.exit', () {
    const hidExit = KeyDownEvent(
      physicalKey: PhysicalKeyboardKey(0x000c0094),
      logicalKey: LogicalKeyboardKey(0x02000000000),
      timeStamp: Duration.zero,
    );
    const logicalExit = KeyDownEvent(
      physicalKey: PhysicalKeyboardKey.escape,
      logicalKey: LogicalKeyboardKey.exit,
      timeStamp: Duration.zero,
    );
    const backKey = KeyDownEvent(
      physicalKey: PhysicalKeyboardKey.escape,
      logicalKey: LogicalKeyboardKey.escape,
      timeStamp: Duration.zero,
    );

    expect(isTizenExitKey(hidExit), isTrue);
    expect(isTizenExitKey(logicalExit), isTrue);
    expect(isTizenExitKey(backKey), isFalse);
  });
}
