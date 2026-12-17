import 'package:dlna_dart/dlna.dart';

/// Resolve legacy Lebo paths before passing them to the DLNA library.
void normalizeLegacyDlnaControlUrls(DLNADevice device) {
  for (final service in device.info.serviceList) {
    final path = service['controlURL'];
    if (path is String && path.startsWith('_urn:schemas-upnp-org:service:')) {
      final base = device.info.URLBase;
      service['controlURL'] = Uri.parse(
        base.endsWith('/') ? base : '$base/',
      ).resolve('./$path').toString();
    }
  }
}
