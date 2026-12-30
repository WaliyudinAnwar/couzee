import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'update_service.dart';

/// Dua "kursi" dalam satu pasangan. Hanya penanda teknis: kedua kursi
/// setara (sama-sama bisa menelepon dan berbagi layar), dan perangkat apa
/// pun boleh memakai kursi mana pun.
enum Role { anak, sepupu }

/// Jenis perangkat ini, dikirim ke sepupu supaya aplikasinya tahu apakah
/// perangkat ini bisa dibunyikan saat Couzee tertutup (hanya Android).
String get myDevice => Platform.isIOS ? 'ios' : 'android';

Role? roleFromName(String? n) =>
    Role.values.where((r) => r.name == n).firstOrNull;

Role otherRole(Role r) => r == Role.anak ? Role.sepupu : Role.anak;

class Profile {
  const Profile({required this.name, required this.avatarId, this.photo, this.device, this.build});

  final String name;
  final String avatarId;

  /// JPEG kecil (sekitar 256 px) dalam base64, atau null untuk avatar.
  final String? photo;

  /// 'ios' atau 'android' (null untuk data lama).
  final String? device;

  /// Nomor build aplikasi (null untuk versi sebelum fitur ini).
  final int? build;

  Map<String, Object?> toMap() => {
    'name': name,
    'avatar': avatarId,
    'photo': photo,
    'device': device ?? myDevice,
    if ((build ?? 0) > 0) 'build': build,
  };

  static Profile fromMap(Map<String, dynamic>? m, String fallbackName) =>
      Profile(
        name: (m?['name'] as String?)?.trim().isNotEmpty == true
            ? m!['name'] as String
            : fallbackName,
        avatarId: (m?['avatar'] as String?) ?? 'bear',
        photo: m?['photo'] as String?,
        device: m?['device'] as String?,
        build: (m?['build'] as num?)?.toInt(),
      );
}

/// Pengaturan lokal perangkat, diisi orang tua sekali di awal.
class AppState extends ChangeNotifier {
  AppState(this._prefs);

  final SharedPreferences _prefs;

  static Future<AppState> load() async =>
      AppState(await SharedPreferences.getInstance());

  Role? get role => roleFromName(_prefs.getString('role'));
  String? get pairCode => _prefs.getString('pairCode');
  bool get isSetUp => role != null && (pairCode?.isNotEmpty ?? false);

  Profile get me => Profile(
    name: _prefs.getString('myName') ?? 'Aku',
    avatarId: _prefs.getString('myAvatar') ?? (role == Role.sepupu ? 'cat' : 'bear'),
    photo: _prefs.getString('myPhoto'),
    device: myDevice,
    build: myBuild,
  );

  Future<void> setUp({required Role role, required String pairCode}) async {
    await _prefs.setString('role', role.name);
    await _prefs.setString('pairCode', pairCode.trim().toUpperCase());
    notifyListeners();
  }

  Future<void> setMyProfile({String? name, String? avatarId, String? photo, bool clearPhoto = false}) async {
    if (name != null) await _prefs.setString('myName', name.trim());
    if (avatarId != null) await _prefs.setString('myAvatar', avatarId);
    if (clearPhoto) {
      await _prefs.remove('myPhoto');
    } else if (photo != null) {
      await _prefs.setString('myPhoto', photo);
    }
    notifyListeners();
  }
}
