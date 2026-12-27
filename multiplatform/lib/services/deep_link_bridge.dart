export 'deep_link_bridge_stub.dart'
    if (dart.library.js_interop) 'deep_link_bridge_web.dart'
    if (dart.library.io) 'deep_link_bridge_io.dart';
