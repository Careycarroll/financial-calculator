import 'package:flutter/services.dart';

const _channel = MethodChannel('financial_calculator/clipboard');

Future<void> copyPngBytesToClipboard(Uint8List bytes) async {
  final ok = await _channel.invokeMethod<bool>('copyPng', bytes);
  if (ok != true) {
    throw PlatformException(code: 'COPY_FAILED', message: 'NSPasteboard rejected PNG data.');
  }
}
