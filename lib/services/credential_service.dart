import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

class SavedCredentials {
  final String username;
  final String password;

  const SavedCredentials({
    required this.username,
    required this.password,
  });

  String get maskedUsername {
    final trimmed = username.trim();
    if (trimmed.length <= 4) return trimmed;
    return '${trimmed.substring(0, 2)}****${trimmed.substring(trimmed.length - 2)}';
  }
}

class CredentialService {
  static const String _rememberKey = 'gdbtu_remember_credentials_v1';
  static const String _usernameKey = 'gdbtu_cas_username_v1';
  static const String _passwordKey = 'gdbtu_cas_password_v1';

  final FlutterSecureStorage _storage;

  const CredentialService({
    FlutterSecureStorage storage = const FlutterSecureStorage(),
  }) : _storage = storage;

  Future<bool> isRememberEnabled() async {
    if (kIsWeb) return false;
    try {
      final raw = await _storage.read(key: _rememberKey);
      if (raw == null) return true; // Enabled by default for convenience
      return raw == 'true';
    } catch (_) {
      return false;
    }
  }

  Future<void> setRememberEnabled(bool enabled) async {
    if (kIsWeb) return;
    try {
      await _storage.write(key: _rememberKey, value: enabled ? 'true' : 'false');
      if (!enabled) {
        await clearCredentials();
      }
    } catch (_) {
      // Ignore secure storage failures on unsupported/locked devices
    }
  }

  Future<SavedCredentials?> loadCredentials() async {
    if (kIsWeb) return null;
    try {
      final enabled = await isRememberEnabled();
      if (!enabled) return null;
      final username = (await _storage.read(key: _usernameKey))?.trim() ?? '';
      final password = await _storage.read(key: _passwordKey) ?? '';
      if (username.isEmpty || password.isEmpty) return null;
      return SavedCredentials(username: username, password: password);
    } catch (_) {
      return null;
    }
  }

  Future<void> saveCredentials({
    required String username,
    required String password,
  }) async {
    if (kIsWeb) return;
    final cleanUser = username.trim();
    if (cleanUser.isEmpty || password.isEmpty) return;
    try {
      final enabled = await isRememberEnabled();
      if (!enabled) return;
      await _storage.write(key: _usernameKey, value: cleanUser);
      await _storage.write(key: _passwordKey, value: password);
    } catch (_) {
      // Never block login flow if keystore fails
    }
  }

  Future<void> clearCredentials() async {
    if (kIsWeb) return;
    try {
      await _storage.delete(key: _usernameKey);
      await _storage.delete(key: _passwordKey);
    } catch (_) {
      // Ignore
    }
  }
}
