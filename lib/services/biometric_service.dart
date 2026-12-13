import 'dart:math';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart' show PlatformException;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:local_auth/local_auth.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../api/api_client.dart';

/// What the fingerprint saved on this phone is: the login name and a per-device token from the SERVER.
/// (Never the password. The server decides who may use fingerprint: users.biometric_enabled + this token.)
class StoredCredentials {
  final String login;
  final String token;
  StoredCredentials(this.login, this.token);

  /// kept so older code that read `.password` still compiles; it is the device token, not a password
  String get password => token;
}

/// Result of asking the phone to check the owner's fingerprint.
enum BioResult { success, failed, cancelled, notEnrolled, notAvailable, lockedOut, error }

/// Outcome of "turn fingerprint sign-in on" (shown to the user as is).
class BioEnable {
  final bool ok;
  final String message;
  /// true when the phone has no fingerprint saved yet (the user must add one in the phone's Settings)
  final bool needsPhoneSetup;
  const BioEnable(this.ok, this.message, {this.needsPhoneSetup = false});
}

/// What this phone can do (used for the hints on the login page).
enum BioSupport { unsupported, notEnrolledOnPhone, ready }

class BiometricService {
  static final LocalAuthentication _auth = LocalAuthentication();
  static const FlutterSecureStorage _storage = FlutterSecureStorage(
    aOptions: AndroidOptions(encryptedSharedPreferences: true),
  );

  // every call to the phone's storage / biometric engine has a time limit, so nothing can freeze the app
  static const _t = Duration(seconds: 4);

  static const _keyLogin = 'bio_login';
  static const _keyToken = 'bio_token';
  static const _keyEnrolled = 'bio_enrolled';
  static const _keyDevice = 'device_uid';
  static const _fb = 'bio_fb_'; // fallback copy in the app's private preferences when the phone's secure storage misbehaves

  static Future<void> _put(String key, String value) async {
    var secureOk = false;
    try {
      await _storage.write(key: key, value: value).timeout(_t);
      secureOk = true;
    } catch (_) {}
    // always keep a private copy too: some phones lose / time out the secure store, and then fingerprint would "forget" itself
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('$_fb$key', value);
    } catch (_) {
      if (!secureOk) rethrow;
    }
  }

  static Future<String?> _get(String key) async {
    try {
      final v = await _storage.read(key: key).timeout(_t);
      if (v != null && v.isNotEmpty) return v;
    } catch (_) {}
    try {
      final prefs = await SharedPreferences.getInstance();
      final v = prefs.getString('$_fb$key');
      if (v != null && v.isNotEmpty) return v;
    } catch (_) {}
    return null;
  }

  /// why the last enable() failed
  static String lastError = '';

  /// A random id for THIS install, created once. The server ties the fingerprint token to it.
  static Future<String> deviceId() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      var id = prefs.getString(_keyDevice);
      if (id == null || id.length < 8) {
        final r = Random.secure();
        id = List.generate(24, (_) => r.nextInt(16).toRadixString(16)).join();
        await prefs.setString(_keyDevice, id);
      }
      return id;
    } catch (_) {
      return 'flutter_device_fallback';
    }
  }

  /// Can this phone do fingerprint / face sign-in, and is one saved in its Settings? (only a hint — see [authenticate])
  static Future<BioSupport> support() async {
    if (kIsWeb) return BioSupport.unsupported;
    try {
      final supported = await _auth.isDeviceSupported().timeout(_t);
      if (!supported) return BioSupport.unsupported;
      final can = await _auth.canCheckBiometrics.timeout(_t);
      return can ? BioSupport.ready : BioSupport.notEnrolledOnPhone;
    } catch (_) {
      // the check itself failed: let the real prompt decide instead of hiding the button
      return BioSupport.ready;
    }
  }

  static Future<bool> isAvailable() async => (await support()) != BioSupport.unsupported;

  /// Has the user switched fingerprint sign-in ON on this phone? (token saved)
  static Future<bool> isEnrolled() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (prefs.getBool(_keyEnrolled) != true) return false;
      return (await _get(_keyToken)) != null;
    } catch (_) {
      return false;
    }
  }

  /// Switch fingerprint sign-in ON for the account that is signed in right now (no password needed or kept).
  /// Returns false on failure; [lastError] says why.
  static Future<bool> enable(String login, [String? password]) async {
    lastError = '';
    try {
      final dev = await deviceId();
      final token = await ApiClient.biometricEnable(dev);
      if (token == null) {
        lastError = ApiClient.bioError;
        return false;
      }
      await _put(_keyLogin, login);
      await _put(_keyToken, token);
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_keyEnrolled, true);
      return true;
    } catch (_) {
      lastError = 'This phone could not save the fingerprint setting.';
      return false;
    }
  }

  /// Like Opay / banking apps: the phone's fingerprint prompt appears FIRST (place your finger), and only when it
  /// passes does the school server switch fingerprint sign-in on. Phones with only a screen lock use that instead.
  static Future<BioEnable> enableWithFingerprint(String login) async {
    final scan = await authenticateDetailed(reason: 'Place your finger on the sensor to turn on fingerprint sign-in', allowDeviceLock: true);
    switch (scan) {
      case BioResult.success:
        break;
      case BioResult.notEnrolled:
        return const BioEnable(false, 'No fingerprint is saved on this phone. Add one in Settings → Security, then try again.', needsPhoneSetup: true);
      case BioResult.notAvailable:
        return const BioEnable(false, 'Fingerprint is not available on this phone.');
      case BioResult.lockedOut:
        return const BioEnable(false, 'Too many tries. Wait a moment and try again.');
      case BioResult.error:
        return const BioEnable(false, 'The fingerprint could not be checked on this phone.');
      default:
        return const BioEnable(false, 'Fingerprint was not recognised. Please try again.');
    }
    final ok = await enable(login);
    return ok ? const BioEnable(true, 'Fingerprint sign-in is on.') : BioEnable(false, lastError.isEmpty ? 'Could not turn on fingerprint. Check your internet and try again.' : lastError);
  }

  /// The phone's own fingerprint / face check. The real prompt is used to find out whether a fingerprint exists.
  /// With [allowDeviceLock] a phone that has NO fingerprint hardware / enrolment can use its screen lock (PIN / pattern).
  static Future<BioResult> authenticateDetailed({String reason = 'Sign in to SchoolsMirror', bool allowDeviceLock = false}) async {
    Future<BioResult> attempt(bool biometricOnly) async {
      try {
        final ok = await _auth.authenticate(
          localizedReason: reason,
          options: AuthenticationOptions(stickyAuth: true, biometricOnly: biometricOnly),
        );
        return ok ? BioResult.success : BioResult.failed;
      } on PlatformException catch (e) {
        switch (e.code) {
          case 'NotEnrolled':
          case 'PasscodeNotSet':
            return BioResult.notEnrolled;
          case 'NotAvailable':
            return BioResult.notAvailable;
          case 'LockedOut':
          case 'PermanentlyLockedOut':
            return BioResult.lockedOut;
          case 'auth_in_progress':
            return BioResult.cancelled;
          default:
            return BioResult.error;
        }
      } catch (_) {
        return BioResult.error;
      }
    }

    final first = await attempt(true);
    if (!allowDeviceLock || (first != BioResult.notEnrolled && first != BioResult.notAvailable)) return first;
    try {
      if (!await _auth.isDeviceSupported().timeout(_t)) return first;
    } catch (_) {
      return first;
    }
    final second = await attempt(false); // screen lock instead of a fingerprint
    return second == BioResult.notEnrolled ? first : second;
  }

  static Future<bool> authenticate({String reason = 'Sign in to SchoolsMirror'}) async => (await authenticateDetailed(reason: reason, allowDeviceLock: true)) == BioResult.success;

  /// Only call this AFTER the fingerprint check passed
  static Future<StoredCredentials?> retrieveCredentials() async {
    final login = await _get(_keyLogin);
    final token = await _get(_keyToken);
    if (login == null || token == null) return null;
    return StoredCredentials(login, token);
  }

  /// Switch fingerprint sign-in OFF: tells the server, then wipes this phone's token.
  static Future<void> disable() async {
    try {
      await ApiClient.biometricDisable(await deviceId());
    } catch (_) {}
    await wipeLocal();
  }

  /// remove only what is on this phone (used when the server says the token is no longer valid)
  static Future<void> wipeLocal() async {
    try {
      await _storage.delete(key: _keyLogin).timeout(_t);
      await _storage.delete(key: _keyToken).timeout(_t);
    } catch (_) {}
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove('$_fb$_keyLogin');
      await prefs.remove('$_fb$_keyToken');
      await prefs.setBool(_keyEnrolled, false);
    } catch (_) {}
  }
}
