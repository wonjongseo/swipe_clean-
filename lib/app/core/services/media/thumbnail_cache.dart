import 'dart:async';
import 'dart:collection';
import 'package:flutter/services.dart';

class ThumbnailCache {
  static final _entries = <String, Uint8List>{};
  static final _pending = <String, Future<Uint8List?>>{};
  static final _queue = Queue<Future<void> Function()>();
  static int _active = 0, _bytes = 0, _generation = 0;
  static int get generation => _generation;
  static const maxBytes = 12 * 1024 * 1024;
  static void clear() {
    _entries.clear();
    _bytes = 0;
    _generation++;
  }

  static Future<Uint8List?> load(String id, int size) {
    final key = '$_generation:$size:$id';
    final cached = _entries.remove(key);
    if (cached != null) {
      _entries[key] = cached;
      return Future.value(cached);
    }
    if (_pending.containsKey(key)) return _pending[key]!;
    final done = Completer<Uint8List?>();
    _pending[key] = done.future;
    final generation = _generation;
    _queue.add(() async {
      Uint8List? data;
      try {
        if (generation != _generation) return;
        data = await const MethodChannel(
          'swipe_clean/device',
        ).invokeMethod<Uint8List>('localThumbnail', {'id': id, 'size': size});
        if (data != null &&
            generation == _generation &&
            data.length <= maxBytes) {
          _entries[key] = data;
          _bytes += data.length;
          while (_entries.length > 32 || _bytes > maxBytes) {
            final first = _entries.keys.first;
            _bytes -= _entries.remove(first)!.length;
          }
        }
      } catch (_) {
        data = null;
      } finally {
        _pending.remove(key);
        done.complete(generation == _generation ? data : null);
      }
    });
    _pump();
    return done.future;
  }

  static void _pump() {
    while (_active < 3 && _queue.isNotEmpty) {
      _active++;
      final task = _queue.removeFirst();
      unawaited(
        task().whenComplete(() {
          _active--;
          _pump();
        }),
      );
    }
  }
}
