import 'dart:async';

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';

import 'spal_service.dart';

/// Push notifikace SPAL (končící členství / permanentka / depozit, připomenutí rezervace).
/// Po přihlášení do SPAL uloží token telefonu na server; při odhlášení ho smaže.
/// Jen Android a iOS; chyba nesmí nic shodit.
class SpalPush {
  static StreamSubscription<String>? _obnova;
  static String? _token;

  static bool get _podporovano =>
      !kIsWeb && (defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS);

  /// Zavolat po přihlášení do SPAL a při startu aplikace, když je zákazník přihlášený.
  static Future<void> zaregistrovat() async {
    if (!_podporovano || !SpalService.prihlasen) return;
    try {
      final fm = FirebaseMessaging.instance;
      final p = await fm.requestPermission(alert: true, badge: true, sound: true);
      if (p.authorizationStatus == AuthorizationStatus.denied) return;
      await fm.setForegroundNotificationPresentationOptions(alert: true, badge: true, sound: true);
      if (defaultTargetPlatform == TargetPlatform.iOS) {
        // na iOS je token Firebase k dispozici až po APNs tokenu
        for (var i = 0; i < 10 && await fm.getAPNSToken() == null; i++) {
          await Future<void>.delayed(const Duration(seconds: 1));
        }
      }
      final t = await fm.getToken();
      if (t != null) await _ulozit(t);
      _obnova ??= fm.onTokenRefresh.listen(_ulozit);
    } catch (e) {
      debugPrint('SPAL push registrace -> $e');
    }
  }

  static Future<void> _ulozit(String t) async {
    if (!SpalService.prihlasen) return;
    try {
      await SpalService.db.rpc('push_token_ulozit', params: {
        'p_token': t,
        'p_platforma': defaultTargetPlatform == TargetPlatform.iOS ? 'ios' : 'android',
      });
      _token = t;
    } catch (e) {
      debugPrint('SPAL push token -> $e');
    }
  }

  /// Zavolat PŘED odhlášením ze SPAL (pak už by server token nesmazal).
  static Future<void> odregistrovat() async {
    if (!_podporovano) return;
    try {
      final t = _token ?? await FirebaseMessaging.instance.getToken();
      if (t != null && SpalService.prihlasen) {
        await SpalService.db.rpc('push_token_smazat', params: {'p_token': t});
      }
    } catch (e) {
      debugPrint('SPAL push odhlaseni -> $e');
    }
    _token = null;
  }
}
