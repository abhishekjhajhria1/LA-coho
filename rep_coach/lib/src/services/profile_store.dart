import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../rust/api/health.dart' as health;
import '../rust/api/types.dart';

/// Personal details used for calories, heart-rate zones and the community.
class UserProfile {
  const UserProfile({
    this.name = '',
    this.age = 30,
    this.weightKg = 70,
    this.sex = Sex.unspecified,
    this.maxHrOverride,
    this.saveToHealth = true,
    this.healthConnected = false,
    this.serverUrl = '',
    this.authToken,
    this.username,
  });

  final String name;
  final int age;
  final double weightKg;
  final Sex sex;

  /// Measured maximum heart rate, if the user knows it.
  final int? maxHrOverride;

  /// Write finished workouts to Apple Health / Health Connect.
  final bool saveToHealth;

  /// The user granted access to Apple Health / Health Connect.
  final bool healthConnected;

  /// Rep Coach community server (empty = not configured).
  final String serverUrl;
  final String? authToken;
  final String? username;

  int get maxHr => maxHrOverride ?? health.maxHeartRate(age: age);

  bool get signedIn => serverUrl.isNotEmpty && authToken != null;

  UserProfile copyWith({
    String? name,
    int? age,
    double? weightKg,
    Sex? sex,
    int? Function()? maxHrOverride,
    bool? saveToHealth,
    bool? healthConnected,
    String? serverUrl,
    String? Function()? authToken,
    String? Function()? username,
  }) => UserProfile(
    name: name ?? this.name,
    age: age ?? this.age,
    weightKg: weightKg ?? this.weightKg,
    sex: sex ?? this.sex,
    maxHrOverride: maxHrOverride != null ? maxHrOverride() : this.maxHrOverride,
    saveToHealth: saveToHealth ?? this.saveToHealth,
    healthConnected: healthConnected ?? this.healthConnected,
    serverUrl: serverUrl ?? this.serverUrl,
    authToken: authToken != null ? authToken() : this.authToken,
    username: username != null ? username() : this.username,
  );

  Map<String, Object?> toJson() => {
    'name': name,
    'age': age,
    'weightKg': weightKg,
    'sex': sex.name,
    'maxHrOverride': maxHrOverride,
    'saveToHealth': saveToHealth,
    'healthConnected': healthConnected,
    'serverUrl': serverUrl,
    'authToken': authToken,
    'username': username,
  };

  static UserProfile fromJson(Object? json) {
    if (json is! Map) return const UserProfile();
    int? asInt(Object? v) => v is num ? v.toInt() : null;
    return UserProfile(
      name: json['name'] as String? ?? '',
      age: (asInt(json['age']) ?? 30).clamp(10, 100),
      weightKg: ((json['weightKg'] as num?)?.toDouble() ?? 70).clamp(25, 300),
      sex:
          Sex.values.where((s) => s.name == json['sex']).firstOrNull ??
          Sex.unspecified,
      maxHrOverride: asInt(json['maxHrOverride']),
      saveToHealth: json['saveToHealth'] as bool? ?? true,
      healthConnected: json['healthConnected'] as bool? ?? false,
      serverUrl: json['serverUrl'] as String? ?? '',
      authToken: json['authToken'] as String?,
      username: json['username'] as String?,
    );
  }
}

abstract class ProfileStore {
  Future<UserProfile> load();
  Future<void> save(UserProfile profile);
}

class PrefsProfileStore implements ProfileStore {
  static const _key = 'user_profile_v1';
  late final SharedPreferencesAsync _prefs = SharedPreferencesAsync();

  /// Server baked in at build time: `--dart-define=REP_COACH_SERVER=https://...`.
  static const defaultServer = String.fromEnvironment('REP_COACH_SERVER');

  @override
  Future<UserProfile> load() async {
    try {
      final raw = await _prefs.getString(_key);
      final profile = raw == null
          ? const UserProfile()
          : UserProfile.fromJson(jsonDecode(raw));
      return profile.serverUrl.isEmpty && defaultServer.isNotEmpty
          ? profile.copyWith(serverUrl: defaultServer)
          : profile;
    } catch (_) {
      return const UserProfile(serverUrl: defaultServer);
    }
  }

  @override
  Future<void> save(UserProfile profile) =>
      _prefs.setString(_key, jsonEncode(profile.toJson()));
}

class MemoryProfileStore implements ProfileStore {
  MemoryProfileStore([this._profile = const UserProfile()]);
  UserProfile _profile;

  @override
  Future<UserProfile> load() async => _profile;

  @override
  Future<void> save(UserProfile profile) async => _profile = profile;
}
