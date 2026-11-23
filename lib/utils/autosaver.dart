import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';

/// User type karna band kare to 1.5 second baad khud save karta hai.
/// Screen ka data har badlav par update() ko do. label ko ValueListenableBuilder se dikhao.
class Autosaver {
  final Future<void> Function() save;
  final Duration delay;
  final ValueNotifier<String> label = ValueNotifier<String>('');

  Timer? _timer;
  String? _lastSaved;
  bool _enabled = false;
  bool _disposed = false;

  Autosaver({required this.save, this.delay = const Duration(milliseconds: 1500)});

  /// Loading khatam hone par true karo, aur listing draft na ho to false.
  void setEnabled(bool value) => _enabled = value;

  /// Pehli value wo hai jo server ke paas pehle se hai, isliye sirf yaad rakhte hain.
  void update(Object? data) {
    if (!_enabled || _disposed) return;
    final json = jsonEncode(data);
    if (_lastSaved == null) {
      _lastSaved = json;
      return;
    }
    if (json == _lastSaved) {
      _timer?.cancel();
      return;
    }
    _timer?.cancel();
    _timer = Timer(delay, () => _run(json));
  }

  Future<void> _run(String json) async {
    if (_disposed) return;
    label.value = 'Saving...';
    try {
      await save();
      _lastSaved = json;
      if (!_disposed) label.value = 'Saved ✓';
    } catch (_) {
      if (!_disposed) {
        label.value = 'Could not save. Check your internet; it will try again when you type.';
      }
    }
  }

  /// "Save & Next" ya "Back" dabane par: jo baaki hai wo turant save karo.
  Future<void> flush(Object? data) async {
    _timer?.cancel();
    final json = jsonEncode(data);
    if (_lastSaved != null && json == _lastSaved) return;
    await save();
    _lastSaved = json;
  }

  /// Data reload hone ke baad pehli value ko dobara "server ke paas jo hai" maan lo
  void resetBaseline() {
    _timer?.cancel();
    _lastSaved = null;
  }

  /// Kisi aur tarah (jaise Save & Next) se save ho chuka: ab autosave dobara na bheje
  void markSaved(Object? data) {
    _timer?.cancel();
    _lastSaved = jsonEncode(data);
  }

  void dispose() {
    _disposed = true;
    _timer?.cancel();
    label.dispose();
  }
}