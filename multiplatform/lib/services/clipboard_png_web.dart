import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:typed_data';
import 'package:web/web.dart' as web;

Future<void> copyPngBytesToClipboard(Uint8List bytes) async {
  final blob = web.Blob(
    <JSAny>[bytes.toJS].toJS,
    web.BlobPropertyBag(type: 'image/png'),
  );
  final itemInit = JSObject()..['image/png'] = blob;
  final clipboardItem = web.ClipboardItem(itemInit);
  await web.window.navigator.clipboard.write(<web.ClipboardItem>[clipboardItem].toJS).toDart;
}
