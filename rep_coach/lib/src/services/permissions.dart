import 'package:flutter/services.dart';

/// What RepUp asks for. Health access goes through the health plugin.
enum AppPermission {
  /// Counting reps and coaching form.
  camera,

  /// Nearby crew sync and heart-rate sensors ("Nearby devices" on Android).
  bluetooth,

  /// Water, meal, movement and workout reminders.
  notifications,
}

enum Access {
  granted,

  /// Not granted, but the system will still show its prompt.
  denied,

  /// The system won't prompt again: the user has to use Settings.
  blocked,

  /// Never asked.
  unknown,
}

abstract class Permissions {
  Future<Access> status(AppPermission permission);
  Future<Access> request(AppPermission permission);
  Future<void> openSettings();
}

/// Talks to the `repup/permissions` channel in MainActivity / AppDelegate.
class PlatformPermissions implements Permissions {
  static const _channel = MethodChannel('repup/permissions');

  static Access _parse(Object? value) => switch (value) {
    'granted' => Access.granted,
    'denied' => Access.denied,
    'blocked' => Access.blocked,
    _ => Access.unknown,
  };

  @override
  Future<Access> status(AppPermission permission) async {
    try {
      return _parse(
        await _channel.invokeMethod<String>('status', {
          'permission': permission.name,
        }),
      );
    } on MissingPluginException {
      return Access.granted;
    } catch (_) {
      return Access.unknown;
    }
  }

  @override
  Future<Access> request(AppPermission permission) async {
    try {
      return _parse(
        await _channel.invokeMethod<String>('request', {
          'permission': permission.name,
        }),
      );
    } on MissingPluginException {
      return Access.granted;
    } catch (_) {
      return Access.denied;
    }
  }

  @override
  Future<void> openSettings() async {
    try {
      await _channel.invokeMethod<void>('openSettings');
    } catch (_) {}
  }
}

/// In-memory permissions for tests and previews.
class FakePermissions implements Permissions {
  FakePermissions({
    Map<AppPermission, Access>? initial,
    this.grantOnRequest = true,
  }) : _state = {...?initial};

  final Map<AppPermission, Access> _state;
  final bool grantOnRequest;
  final requested = <AppPermission>[];
  var settingsOpened = 0;

  @override
  Future<Access> status(AppPermission permission) async =>
      _state[permission] ?? Access.unknown;

  @override
  Future<Access> request(AppPermission permission) async {
    requested.add(permission);
    final current = _state[permission] ?? Access.unknown;
    if (current == Access.blocked) return current;
    return _state[permission] = grantOnRequest ? Access.granted : Access.denied;
  }

  @override
  Future<void> openSettings() async => settingsOpened++;
}
