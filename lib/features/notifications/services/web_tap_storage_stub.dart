/// Non-web implementation: there is no service-worker hand-off off the web, so
/// there is never anything pending.
Future<Map<String, dynamic>?> takePendingWebTapRaw() async => null;
