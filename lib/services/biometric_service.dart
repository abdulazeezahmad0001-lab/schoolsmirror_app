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
      return await _storage.containsKey(key: _keyToken).timeout(_t);
    } catch (_) {
      return false;
    }
  }

  /// Switch fingerprint sign-in ON for the account that is signed in right now.
  /// The password is not needed or kept: the server gives this phone its own token. Returns false if it failed.
  static Future<bool> enable(String login, [String? password]) async {
    try {
      final dev = await deviceId();
      final token = await ApiClient.biometricEnable(dev);
      if (token == null) return false;
      await _storage.write(key: _keyLogin, value: login).timeout(_t);
      await _storage.write(key: _keyToken, value: token).timeout(_t);
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_keyEnrolled, true);
      return true;
    } catch (_) {
      return false;
    }
  }

  /// The phone's own fingerprint / face check. The real prompt is used to find out whether a fingerprint exists.
  static Future<BioResult> authenticateDetailed({String reason = 'Sign in to SchoolsMirror'}) async {
    try {
      final ok = await _auth.authenticate(
        localizedReason: reason,
        options: const AuthenticationOptions(stickyAuth: true, biometricOnly: true),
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

  static Future<bool> authenticate({String reason = 'Sign in to SchoolsMirror'}) async => (await authenticateDetailed(reason: reason)) == BioResult.success;

  /// Only call this AFTER the fingerprint check passed
  static Future<StoredCredentials?> retrieveCredentials() async {
    try {
      final login = await _storage.read(key: _keyLogin).timeout(_t);
      final token = await _storage.read(key: _keyToken).timeout(_t);
      if (login == null || token == null || login.isEmpty || token.isEmpty) return null;
      return StoredCredentials(login, token);
    } catch (_) {
      return null;
    }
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
      await prefs.setBool(_keyEnrolled, false);
    } catch (_) {}
  }
}
