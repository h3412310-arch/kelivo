import 'package:flutter_test/flutter_test.dart';
import 'package:Kelivo/core/services/logging/safe_diagnostics.dart';
import 'package:Kelivo/core/services/logging/flutter_logger.dart';
import 'package:Kelivo/core/services/logging/context_logger.dart';
import 'package:Kelivo/core/services/network/request_logger.dart';

void main() {
  test('exception messages, URLs, local paths and chat text are never retained', () {
    final metadata = SafeDiagnostics.errorMetadata(
      StateError('secret-token chat text https://example.com/?api_key=SECRET'),
      StackTrace.fromString('#0 f (package:Kelivo/main.dart:10:2)\n'
          '#1 f (file:///private/user/SECRET.dart:20:3)\n'
          '#2 https://example.com/?token=SECRET\n'
          '#3 f (dart:async/zone.dart:30:4)'),
    );
    expect(metadata['error_type'], 'StateError');
    expect(metadata['frames'], [
      'package:Kelivo/main.dart:10:2', 'dart:async/zone.dart:30:4',
    ]);
    expect(metadata.toString(), isNot(contains('SECRET')));
    expect(metadata.toString(), isNot(contains('chat text')));
    expect(metadata.toString(), isNot(contains('private')));
  });

  test('only complete VM frames can contribute source locations', () {
    final metadata = SafeDiagnostics.errorMetadata(
      Exception('ignored'),
      StackTrace.fromString('#0 f (file:///private/SECRET.dart:20:3)\n'
          '#1 f (https://example.com/dart:async/SECRET.dart:20:3)\n'
          'message package:Kelivo/SECRET.dart:1:2\n'
          '#2 f (dart:20:3)\n'
          '#3 f (package:Kelivo/main.dart:7:8) trailing SECRET\n'
          '#4 f (dart:async/zone.dart:9:10)\n'
          '#5 f (package:Kelivo/main.dart:11:12)'),
    );
    expect(metadata['frames'], [
      'dart:async/zone.dart:9:10', 'package:Kelivo/main.dart:11:12',
    ]);
    expect(metadata.toString(), isNot(contains('SECRET')));
  });

  test('stack output is bounded to 24 source frames', () {
    final stack = StackTrace.fromString(List.filled(
      200, '#0 f (package:Kelivo/main.dart:10:2)',
    ).join('\n'));
    final metadata = SafeDiagnostics.errorMetadata(Exception('ignored'), stack);
    expect((metadata['frames'] as List).length, 24);
  });

  test('safe build cannot enable legacy print, full HTTP or context capture', () async {
    expect(SafeDiagnostics.enabled, isTrue,
      reason: 'Run with --dart-define=KELIVO_SAFE_DIAGNOSTICS=true');
    await FlutterLogger.setEnabled(true);
    await RequestLogger.setEnabled(true);
    await ContextLogger.setEnabled(true);
    expect(FlutterLogger.enabled, isFalse);
    expect(RequestLogger.enabled, isFalse);
    expect(ContextLogger.enabled, isFalse);
  });
}
