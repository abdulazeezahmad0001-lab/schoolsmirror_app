import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:local_auth/local_auth.dart';
import 'package:shared_preferences/shared_preferences.dart';

class StoredCredentials {
  final String login;
  final String password;
  StoredCredentials(this.login, this.password);
}

/// What this phone can do for fingerprint / face sign-in.
enum BioSupport {
  /// no biometric hardware, the web, or the plugin cannot reach it
  unsupported,

  /// the phone can do it but no fingerprint / face is saved in the phone's Settings yet
  notEnrolledOnPhone,

  /// ready to use
  ready,
}

class BiometricService {
  static final LocalAuthentication _auth = LocalAuthentication();
  static const FlutterSecureStorage _storage = FlutterSecureStorage(
    aOptions: AndroidOptions(encryptedSharedPreferences: true),
  );

  // every call to the phone's secure storage / biometric engine gets a time limit, so a stuck call can never freeze the app
  static const _t = Duration(seconds: 4);

  static const _keyLogin = 'bio_login';
  static const _keyPassword = 'bio_password';
  static const _keyEnrolled = 'bio_enrolled';

  /// Can this phone do fingerprint / face sign-in, and is one saved in its Settings?
  static Future<BioSupport> support() async {
    if (kIsWeb) return BioSupport.unsupported;
    try {
      final supported = await _auth.isDeviceSupported().timeout(_t);
      if (!supported) return BioSupport.unsupported;
      final can = await _auth.canCheckBiometrics.timeout(_t);
      if (!can) return BioSupport.notEnrolledOnPhone;
      final list = await _auth.getAvailableBiometrics().timeout(_t);
      return list.isEmpty ? BioSupport.notEnrolledOnPhone : BioSupport.ready;
    } catch (_) {
      return BioSupport.unsupported;
    }
  }

  /// Is fingerprint / face available AND set up on this phone?
  static Future<bool> isAvailable() async => (await support()) == BioSupport.ready;

  /// Has the user switched fingerprint sign-in ON for this account on this phone?
  static Future<bool> isEnrolled() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (prefs.getBool(_keyEnrolled) != true) return false;
      return await _storage.containsKey(key: _keyPassword).timeout(_t);
    } catch (_) {
      return false;
    }
  }

  /// Switch fingerprint sign-in ON: keeps the login details encrypted on this phone. Throws if it could not be saved.
  static Future<void> enable(String login, String password) async {
    await _storage.write(key: _keyLogin, value: login).timeout(_t);
    await _storage.write(key: _keyPassword, value: password).timeout(_t);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_keyEnrolled, true);
  }

  /// Show the system biometric prompt. Returns true if the user passed.
  static Future<bool> authenticate({String reason = 'Log in to SchoolsMirror'}) async {
    try {
      return await _auth.authenticate(
        localizedReason: reason,
        options: const AuthenticationOptions(stickyAuth: true, biometricOnly: true),
      );
    } catch (_) {
      return false;
    }
  }

  /// Only call this AFTER authenticate() returns true
  static Future<StoredCredentials?> retrieveCredentials() async {
    try {
      final login = await _storage.read(key: _keyLogin).timeout(_t);
      final password = await _storage.read(key: _keyPassword).timeout(_t);
      if (login == null || password == null) return null;
      return StoredCredentials(login, password);
    } catch (_) {
      return null;
    }
  }

  /// Switch fingerprint sign-in OFF: wipes the saved login details and the flag.
  static Future<void> disable() async {
    try {
      await _storage.delete(key: _keyLogin).timeout(_t);
      await _storage.delete(key: _keyPassword).timeout(_t);
    } catch (_) {}
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_keyEnrolled, false);
    } catch (_) {}
  }
}
