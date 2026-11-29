import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import '../../../utils/app_directories.dart';

/// Opt-in diagnostic build. Never accepts messages, URLs, headers, or bodies.
class SafeDiagnostics extends WidgetsBindingObserver {
  SafeDiagnostics._();
  static const enabled = bool.fromEnvironment('KELIVO_SAFE_DIAGNOSTICS');
  static final _observer = SafeDiagnostics._();
  static Future<void> _queue = Future<void>.value();
  static int _pending = 0;
  static int _sequence = 0;
  static bool _installed = false;
  static const maxBytes = 1024 * 1024;
  static const fileName = 'flutter_logs_diagnostics.txt';

  static void install() {
    if (!enabled || _installed) return;
    _installed = true;
    WidgetsBinding.instance.addObserver(_observer);
    final flutterHandler = FlutterError.onError;
    FlutterError.onError = (details) {
      failure('flutter_error', details.exception, details.stack);
      if (flutterHandler != null) {
        flutterHandler(details);
      } else {
        FlutterError.dumpErrorToConsole(details);
      }
    };
    final platformHandler = ui.PlatformDispatcher.instance.onError;
    ui.PlatformDispatcher.instance.onError = (error, stack) {
      failure('platform_error', error, stack);
      return platformHandler?.call(error, stack) ?? false;
    };
    _write({'event': 'startup', 'os': Platform.operatingSystem, 'schema': 1});
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _write({'event': 'lifecycle', 'state': state.name});
  }

  static int requestStarted() {
    final id = ++_sequence;
    _write({'event': 'request_start', 'id': id});
    return id;
  }

  static void requestStatus(int id, int status, int elapsedMs) {
    _write({'event': 'request_headers', 'id': id,
      'status': status, 'elapsed_ms': elapsedMs});
  }

  static void requestFinished(int id, int elapsedMs, String outcome) {
    _write({'event': 'request_end', 'id': id, 'elapsed_ms': elapsedMs,
      'outcome': const ['complete', 'cancelled', 'error'].contains(outcome)
          ? outcome : 'error'});
  }

  /// Drop exception messages entirely: regex redaction cannot safely remove
  /// arbitrary chat content, custom tokens, filesystem paths, or server bodies.
  static Map<String, Object> errorMetadata(Object error, StackTrace? stack) {
    final type = error.runtimeType.toString();
    // Match complete VM stack frames, not arbitrary URI-like substrings.
    // In particular, the suffix of SECRET.dart:20:3 is not a dart: URI.
    final frames = RegExp(
      r'^[ \t]*#[0-9]+[ \t]+[^\r\n]*?\(((?:package:[A-Za-z_][A-Za-z0-9_]*/[A-Za-z0-9_./-]+\.dart|dart:[A-Za-z_][A-Za-z0-9_./-]*):[0-9]+(?::[0-9]+)?)\)[ \t]*$',
      multiLine: true,
    ).allMatches(stack?.toString() ?? '').take(24)
        .map((m) => m.group(1)!).toList();
    return {'error_type': RegExp(r'^[A-Za-z_][A-Za-z0-9_<>?, ]{0,100}$')
        .hasMatch(type) ? type : 'Exception', 'frames': frames};
  }

  static void failure(String kind, Object error, StackTrace? stack) {
    const allowed = ['flutter_error', 'platform_error', 'startup_error',
      'request_error', 'tool_error'];
    _write({'event': allowed.contains(kind) ? kind : 'platform_error',
      ...errorMetadata(error, stack)});
  }

  static void toolResult(bool isError, int elapsedMs) {
    _write({'event': 'tool_result', 'is_error': isError,
      'elapsed_ms': elapsedMs});
  }

  static void _write(Map<String, Object> data) {
    if (!enabled || _pending >= 128) return;
    final text = '${jsonEncode({'time': DateTime.now().toUtc().toIso8601String(), ...data})}\n';
    final bytes = utf8.encode(text);
    if (bytes.length > 8192) return;
    _pending++;
    _queue = _queue.then((_) async {
      try {
        final root = await AppDirectories.getContentDirectory();
        final dir = Directory('${root.path}/logs');
        await dir.create(recursive: true);
        final file = File('${dir.path}/$fileName');
        if (await file.exists() && await file.length() + bytes.length > maxBytes) {
          final oldest = File('${file.path}.2.txt');
          final previous = File('${file.path}.1.txt');
          if (await oldest.exists()) await oldest.delete();
          if (await previous.exists()) await previous.rename(oldest.path);
          await file.rename(previous.path);
        }
        await file.writeAsBytes(bytes, mode: FileMode.append, flush: true);
      } catch (_) {
        // Logging must never break startup, requests, tools, or error handlers.
      } finally {
        _pending--;
      }
    });
  }
}
