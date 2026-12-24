import 'package:local_auth/local_auth.dart';

/// The phone's own screen lock (fingerprint, face, PIN, pattern) guards Fifty30 when App lock is
/// on. Nothing about it is stored by Fifty30: the phone checks it and only says yes or no.
class AppLock {
  AppLock._();

  static final _auth = LocalAuthentication();

  /// False when the phone has no screen lock set, so there is nothing to check against.
  static Future<bool> available() async {
    try {
      return await _auth.isDeviceSupported();
    } catch (_) {
      return false;
    }
  }

  /// Shows the phone's prompt; true once it's the owner. PIN or pattern is allowed as well as
  /// fingerprint, so a wet finger never locks anyone out.
  static Future<bool> confirm(String reason) async {
    try {
      return await _auth.authenticate(localizedReason: reason, persistAcrossBackgrounding: true);
    } catch (_) {
      // LocalAuthException (lockout, no screen lock, cancelled) or a missing plugin: still locked.
      return false;
    }
  }
}
