import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:cryptography/dart.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Where the data key lives. On Android it is protected by the Keystore.
abstract interface class VaultKeyStore {
  Future<String?> read();
  Future<void> write(String value);
}

class SecureVaultKeyStore implements VaultKeyStore {
  const SecureVaultKeyStore();

  static const _keyName = 'local_vault_key_v1';
  // resetOnError defaults to true: on any Keystore hiccup the plugin would
  // delete the stored key, and every report would become unreadable. A read
  // error must surface as an error and be retried, never erase the key.
  static const _storage = FlutterSecureStorage(
    aOptions: AndroidOptions(resetOnError: false),
  );

  @override
  Future<String?> read() => _storage.read(key: _keyName);

  @override
  Future<void> write(String value) =>
      _storage.write(key: _keyName, value: value);
}

/// Records, outside the secure storage, that a key was created. If the key
/// later disappears while data exists, the app must stop instead of making
/// a new key, which would leave every saved report unreadable forever.
abstract interface class VaultKeyMarker {
  Future<bool> exists();
  Future<void> set();
}

class PreferencesVaultKeyMarker implements VaultKeyMarker {
  const PreferencesVaultKeyMarker();

  static const _name = 'local_vault_key_created_v1';

  @override
  Future<bool> exists() async =>
      (await SharedPreferences.getInstance()).getBool(_name) ?? false;

  @override
  Future<void> set() async =>
      (await SharedPreferences.getInstance()).setBool(_name, true);
}

/// The data key exists on record but cannot be read. Nothing is overwritten.
class VaultKeyUnavailable implements Exception {
  const VaultKeyUnavailable(this.message);
  final String message;
  @override
  String toString() => 'VaultKeyUnavailable: $message';
}

/// Encrypted data that fails authentication (corrupted or tampered).
class VaultDataCorrupted implements Exception {
  const VaultDataCorrupted();
}

/// Encrypts reports and photos at rest with AES-256-GCM.
///
/// Binary format: `GSV1` | nonce (12 bytes) | ciphertext | tag (16 bytes).
/// Text format (database column): `gsv1:` + base64 of the binary format.
/// Plain data written before encryption existed is still readable, and is
/// re-encrypted by the migrations in the store and attachment storage.
class LocalVault {
  /// Use [LocalVault.device] in the app: two vaults racing on first run
  /// could each create a different key.
  @visibleForTesting
  LocalVault({VaultKeyStore? keyStore, VaultKeyMarker? marker})
      : _keyStore = keyStore ?? const SecureVaultKeyStore(),
        _marker = marker ?? const PreferencesVaultKeyMarker();

  /// A vault with a fixed key, for tests.
  @visibleForTesting
  LocalVault.withKey(List<int> key)
      : _keyStore = _MemoryKeyStore(base64Encode(key)),
        _marker = _MemoryMarker(true);

  /// The vault used by the app on the device.
  // ignore: invalid_use_of_visible_for_testing_member
  static final LocalVault device = LocalVault();

  static const _magic = <int>[0x47, 0x53, 0x56, 0x31]; // GSV1
  static const _textPrefix = 'gsv1:';
  static const _nonceLength = 12;
  static const _macLength = 16;

  final VaultKeyStore _keyStore;
  final VaultKeyMarker _marker;
  Future<Uint8List>? _key;

  static bool isEncrypted(List<int> data) =>
      data.length >= _magic.length + _nonceLength + _macLength &&
      data[0] == _magic[0] &&
      data[1] == _magic[1] &&
      data[2] == _magic[2] &&
      data[3] == _magic[3];

  static bool isEncryptedText(String value) => value.startsWith(_textPrefix);

  Future<Uint8List> _loadKey() => _key ??= _readOrCreateKey().catchError(
        (Object error) {
          _key = null; // allow a retry on the next call
          throw error;
        },
      );

  Future<Uint8List> _readOrCreateKey() async {
    final stored = await _keyStore.read();
    if (stored != null) {
      final key = base64Decode(stored);
      if (key.length != 32) {
        throw const VaultKeyUnavailable('Chave local com tamanho inválido.');
      }
      if (!await _marker.exists()) await _marker.set();
      return key;
    }
    if (await _marker.exists()) {
      throw const VaultKeyUnavailable(
        'A chave que protege os relatórios não foi encontrada.',
      );
    }
    final random = Random.secure();
    final key = Uint8List.fromList(
      List<int>.generate(32, (_) => random.nextInt(256)),
    );
    await _keyStore.write(base64Encode(key));
    // Read back before relying on it: a key that was not really stored
    // would make everything written with it unreadable after a restart.
    final check = await _keyStore.read();
    if (check != base64Encode(key)) {
      throw const VaultKeyUnavailable('Não foi possível guardar a chave local.');
    }
    await _marker.set();
    return key;
  }

  /// Makes sure the key is available (creating it on first use).
  Future<void> ensureReady() async {
    await _loadKey();
  }

  Future<Uint8List> encrypt(Uint8List plain) async {
    final key = await _loadKey();
    return compute(_encryptSync, (key: key, data: plain));
  }

  /// Decrypts [data]; plain data from before encryption is returned as is.
  Future<Uint8List> decrypt(Uint8List data) async {
    if (!isEncrypted(data)) return data;
    final key = await _loadKey();
    try {
      return await compute(_decryptSync, (key: key, data: data));
    } on SecretBoxAuthenticationError {
      throw const VaultDataCorrupted();
    }
  }

  /// Decrypts many database values off the UI isolate. A value that fails
  /// comes back as null so one damaged report does not hide the others.
  Future<List<String?>> decryptTexts(List<String> values) async {
    if (!values.any(isEncryptedText)) return values;
    final key = await _loadKey();
    return compute(_decryptTextsSync, (key: key, values: values));
  }

  Future<String> encryptText(String plain) async {
    final key = await _loadKey();
    final bytes = _encryptSync(
      (key: key, data: Uint8List.fromList(utf8.encode(plain))),
    );
    return '$_textPrefix${base64Encode(bytes)}';
  }

  /// Decrypts a database value; plain values from before encryption are
  /// returned as is.
  Future<String> decryptText(String value) async {
    if (!isEncryptedText(value)) return value;
    final key = await _loadKey();
    try {
      final bytes = _decryptSync(
        (key: key, data: base64Decode(value.substring(_textPrefix.length))),
      );
      return utf8.decode(bytes);
    } on SecretBoxAuthenticationError {
      throw const VaultDataCorrupted();
    } on FormatException {
      throw const VaultDataCorrupted();
    }
  }
}

List<String?> _decryptTextsSync(({Uint8List key, List<String> values}) input) {
  return [
    for (final value in input.values)
      if (!LocalVault.isEncryptedText(value))
        value
      else
        () {
          try {
            return utf8.decode(
              _decryptSync((
                key: input.key,
                data: base64Decode(
                  value.substring(LocalVault._textPrefix.length),
                ),
              )),
            );
          } catch (_) {
            return null;
          }
        }(),
  ];
}

Uint8List _encryptSync(({Uint8List key, Uint8List data}) input) {
  final random = Random.secure();
  final nonce = List<int>.generate(
    LocalVault._nonceLength,
    (_) => random.nextInt(256),
  );
  final box = DartAesGcm.with256bits().encryptSync(
    input.data,
    secretKeyData: SecretKeyData(input.key),
    nonce: nonce,
    aad: LocalVault._magic,
  );
  return (BytesBuilder(copy: false)
        ..add(LocalVault._magic)
        ..add(box.nonce)
        ..add(box.cipherText)
        ..add(box.mac.bytes))
      .takeBytes();
}

Uint8List _decryptSync(({Uint8List key, Uint8List data}) input) {
  final data = input.data;
  if (!LocalVault.isEncrypted(data)) throw const VaultDataCorrupted();
  const start = 4;
  final nonce = data.sublist(start, start + LocalVault._nonceLength);
  final cipherText = data.sublist(
    start + LocalVault._nonceLength,
    data.length - LocalVault._macLength,
  );
  final mac = Mac(data.sublist(data.length - LocalVault._macLength));
  final plain = DartAesGcm.with256bits().decryptSync(
    SecretBox(cipherText, nonce: nonce, mac: mac),
    secretKeyData: SecretKeyData(input.key),
    aad: LocalVault._magic,
  );
  return Uint8List.fromList(plain);
}

class _MemoryKeyStore implements VaultKeyStore {
  _MemoryKeyStore(this._value);
  String? _value;
  @override
  Future<String?> read() async => _value;
  @override
  Future<void> write(String value) async => _value = value;
}

class _MemoryMarker implements VaultKeyMarker {
  _MemoryMarker(this._exists);
  bool _exists;
  @override
  Future<bool> exists() async => _exists;
  @override
  Future<void> set() async => _exists = true;
}
