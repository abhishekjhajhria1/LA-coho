import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../rust/api/health.dart' as health;
import '../rust/api/types.dart';
import '../l10n/i18n.dart';

/// Personal details used for calories, heart-rate zones and the crew. Stored
/// only on this phone.
class UserProfile {
  const UserProfile({
    this.name = '',
    this.age = 30,
    this.weightKg = 70,
    this.sex = Sex.unspecified,
    this.maxHrOverride,
    this.saveToHealth = true,
    this.healthConnected = false,
    this.onboarded = false,
    this.voiceCoach = true,
    this.language = '',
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

  /// The first-run welcome and permission walkthrough is done.
  final bool onboarded;

  /// Spoken counts and form cues by default.
  final bool voiceCoach;

  /// App language code ('' follows the phone).
  final String language;

  int get maxHr => maxHrOverride ?? health.maxHeartRate(age: age);

  /// The name friends see, or a neutral default.
  String get displayName => name.trim().isEmpty ? t('You') : name.trim();

  UserProfile copyWith({
    String? name,
    int? age,
    double? weightKg,
    Sex? sex,
    int? Function()? maxHrOverride,
    bool? saveToHealth,
    bool? healthConnected,
    bool? onboarded,
    bool? voiceCoach,
    String? language,
  }) => UserProfile(
    name: name ?? this.name,
    age: age ?? this.age,
    weightKg: weightKg ?? this.weightKg,
    sex: sex ?? this.sex,
    maxHrOverride: maxHrOverride != null ? maxHrOverride() : this.maxHrOverride,
    saveToHealth: saveToHealth ?? this.saveToHealth,
    healthConnected: healthConnected ?? this.healthConnected,
    onboarded: onboarded ?? this.onboarded,
    voiceCoach: voiceCoach ?? this.voiceCoach,
    language: language ?? this.language,
  );

  Map<String, Object?> toJson() => {
    'name': name,
    'age': age,
    'weightKg': weightKg,
    'sex': sex.name,
    'maxHrOverride': maxHrOverride,
    'saveToHealth': saveToHealth,
    'healthConnected': healthConnected,
    'onboarded': onboarded,
    'voiceCoach': voiceCoach,
    'language': language,
  };

  /// Tolerates older saved profiles (which had server fields) and bad data.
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
      onboarded: json['onboarded'] as bool? ?? false,
      voiceCoach: json['voiceCoach'] as bool? ?? true,
      language: json['language'] as String? ?? '',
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

  @override
  Future<UserProfile> load() async {
    try {
      final raw = await _prefs.getString(_key);
      return raw == null
          ? const UserProfile()
          : UserProfile.fromJson(jsonDecode(raw));
    } catch (_) {
      return const UserProfile();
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

/// The user's profile, observable by the UI.
class UserSession extends ChangeNotifier {
  UserSession(this._store);

  final ProfileStore _store;
  UserProfile _profile = const UserProfile();

  UserProfile get profile => _profile;

  Future<void> load() async {
    _profile = await _store.load();
    notifyListeners();
  }

  Future<void> update(UserProfile profile) async {
    _profile = profile;
    notifyListeners();
    await _store.save(profile);
  }

  @visibleForTesting
  set profileForTest(UserProfile p) => _profile = p;
}
