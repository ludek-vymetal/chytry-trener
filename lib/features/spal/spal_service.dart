import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'spal_config.dart';
import 'spal_push.dart';

/// Propojení se SPAL Strength Gym (vstupy, rezervace, permanentky, členství).
/// Účet SPAL je samostatný (Supabase) – nemíchá se s účtem trenéra (Firebase).
class SpalService {
  static bool _hotovo = false;

  /// Volá se při startu aplikace. Chyba nesmí shodit zbytek aplikace.
  static Future<void> init() async {
    if (_hotovo) return;
    try {
      await Supabase.initialize(url: spalSupabaseUrl, anonKey: spalSupabaseKey);
      _hotovo = true;
      unawaited(SpalPush.zaregistrovat());
      Supabase.instance.client.auth.onAuthStateChange.listen((e) {
        if (e.event == AuthChangeEvent.signedOut && !_odhlasujiSam && !_overuji) {
          proc ??= 'Přihlášení ukončil server (${DateTime.now().toString().substring(11, 19)}). '
              'Pošli prosím tuto zprávu správci.';
        }
      }, onError: (Object e) {
        proc = 'Chyba přihlášení: $e';
      });
    } catch (e) {
      debugPrint('SPAL init error: $e');
    }
  }

  static bool get dostupne => _hotovo;
  static SupabaseClient get db => Supabase.instance.client;
  /// Během ověřování po přihlášení se ještě nepřepíná obrazovka (jinak by při chybě
  /// aplikace na okamžik skočila dovnitř a hned zpět na přihlášení bez vysvětlení).
  static bool _overuji = false;
  static final _zmena = StreamController<void>.broadcast();
  static Stream<void> get zmena => _zmena.stream;
  static bool get prihlasen => _hotovo && !_overuji && db.auth.currentSession != null;

  /// Proč skončilo přihlášení (ukáže se na přihlašovací obrazovce). Pro hledání chyb.
  static String? proc;
  static bool _odhlasujiSam = false;
  static String? get email => _hotovo ? db.auth.currentUser?.email : null;

  static Future<void> prihlasit(String email, String heslo) async {
    _overuji = true;
    proc = null;
    try {
      await db.auth.signInWithPassword(email: email.trim(), password: heslo);
      // účet musí být propojený se zákazníkem (role klient)
      try {
        await db.rpc('muj_spal');
      } catch (e) {
        debugPrint('SPAL prihlaseni muj_spal -> $e');
        await odhlasit();
        final text = chyba(e);
        throw AuthException(text.contains('propojen')
            ? 'Tento účet není propojený se zákazníkem SPAL. Požádej o přístup na recepci.'
            : 'Přihlášení se nepodařilo dokončit: $text');
      }
    } finally {
      _overuji = false;
      _zmena.add(null);
    }
    unawaited(SpalPush.zaregistrovat());
  }

  static Future<void> zapomenuteHeslo(String email) => db.auth.resetPasswordForEmail(email.trim(),
      redirectTo: 'https://spal-tablet.pages.dev/heslo.html');
  static Future<void> zmenitHeslo(String heslo) => db.auth.updateUser(UserAttributes(password: heslo));
  static Future<void> odhlasit() async {
    await SpalPush.odregistrovat();
    _odhlasujiSam = true;
    try {
      await db.auth.signOut();
    } finally {
      _odhlasujiSam = false;
    }
  }

  /// Smaže přihlašovací účet SPAL (požadavek Google Play / App Store). Karta zákazníka
  /// s doklady zůstává ve fitku, obsluha dostane úkol údaje do 30 dnů smazat.
  static Future<void> smazatUcet() async {
    await SpalPush.odregistrovat();
    await db.rpc('smazat_muj_ucet');
    try {
      await odhlasit();
    } catch (_) {
      // účet už neexistuje – odhlášení na serveru může selhat, v telefonu se session smaže i tak
    }
  }

  static Map<String, dynamic> _m(Object? v) =>Map<String, dynamic>.from(v as Map);
  static List<Map<String, dynamic>> _l(Object? v) =>
      [for (final x in (v as List? ?? const [])) Map<String, dynamic>.from(x as Map)];

  /// Krátký výpadek serveru (504 Gateway Timeout, 502/503, ztracené spojení) – ne chyba programu.
  static bool jeVypadek(Object e) {
    if (e is TimeoutException) return true;
    if (e is PostgrestException) {
      if (const {'502', '503', '504', '520', '522', '524'}.contains(e.code)) return true;
      if (e.message.isEmpty && '${e.details}'.contains('Timeout')) return true;
      return false;
    }
    final t = e.toString();
    return t.contains('SocketException') || t.contains('ClientException') ||
        t.contains('Failed host lookup') || t.contains('Connection closed') || t.contains('Connection reset');
  }

  /// Čtení ze serveru: při krátkém výpadku to samo zkusí ještě 2× (po 2 a 5 s), než ukáže chybu.
  static Future<T> _cti<T>(Future<T> Function() dotaz) async {
    for (var pokus = 0;; pokus++) {
      try {
        return await dotaz();
      } catch (e) {
        if (pokus >= 2 || !jeVypadek(e)) rethrow;
        await Future<void>.delayed(Duration(seconds: pokus == 0 ? 2 : 5));
      }
    }
  }

  static Future<Map<String, dynamic>> prehled() async => _cti(() async => _m(await db.rpc('muj_spal')));

  /// Měření z váhy FitMao ve fitku – jen vlastní (podle přihlášení),
  /// nejnovější první. [od] = jen novější než tento čas.
  static Future<List<Map<String, dynamic>>> mojeMereni({DateTime? od}) async => _l(
        await db.rpc('moje_mereni', params: {'p_od': od?.toUtc().toIso8601String()}),
      );
  /// Trenér: měření z váhy zákazníků, kteří mu na recepci dali souhlas se sdílením.
  static Future<List<Map<String, dynamic>>> mereniMychKlientu({DateTime? od}) async => _l(
        await db.rpc('mereni_mych_klientu', params: {'p_od': od?.toUtc().toIso8601String()}),
      );
  static Future<Map<String, dynamic>> info() async => _cti(() async => _m(await db.rpc('spal_info')));
  static Future<Map<String, dynamic>> ucet() async => _cti(() async => _m(await db.rpc('muj_ucet')));
  static Future<Map<String, dynamic>> nabidka() async => _cti(() async => _m(await db.rpc('nabidka_web')));
  static Future<List<Map<String, dynamic>>> rezNabidka() async => _cti(() async => _l(await db.rpc('rez_nabidka_web')));
  static Future<List<Map<String, dynamic>>> mojeRezervace() async => _cti(() async => _l(await db.rpc('moje_rezervace')));

  static Future<List<DateTime>> volne(int objekt, DateTime den) async {
    final r = await db.rpc('rez_volne_web', params: {
      'p_objekt': objekt,
      'p_den': '${den.year}-${den.month.toString().padLeft(2, '0')}-${den.day.toString().padLeft(2, '0')}',
    });
    return [for (final x in r as List) DateTime.parse(x as String).toLocal()];
  }

  static Future<void> rezervovat(int objekt, int cinnost, DateTime zacatek, String poznamka) =>
      db.rpc('muj_rezervovat', params: {
        'p_objekt': objekt,
        'p_cinnost': cinnost,
        'p_zacatek': zacatek.toUtc().toIso8601String(),
        'p_poznamka': poznamka,
      });

  static Future<void> zrusitRezervaci(int id) => db.rpc('muj_storno_rezervace', params: {'p_id': id});

  static Future<({String kod, DateTime platiDo})> qr() async {
    final r = _m(await db.rpc('muj_qr'));
    return (kod: r['kod'] as String, platiDo: DateTime.parse(r['plati_do'] as String).toLocal());
  }

  /// Online nákup: server spočítá cenu a založí platbu u GoPay → odkaz na platební bránu.
  static Future<({int id, String url, bool testovaci})> zalozitPlatbu(Map<String, dynamic> nakup) async {
    final n = _m(await db.rpc('muj_nakup', params: {'p': nakup}));
    final id = (n['id'] as num).toInt();
    final r = await db.functions.invoke('gopay', body: {'akce': 'zaplatit', 'platba_id': id});
    final d = r.data;
    if (d is Map && d['gw_url'] is String) {
      return (id: id, url: d['gw_url'] as String, testovaci: d['testovaci'] == true);
    }
    throw Exception(d is Map ? '${d['chyba'] ?? 'Platbu se nepodařilo založit'}' : 'Platbu se nepodařilo založit');
  }

  /// nova / zaplacena / zrusena
  static Future<String> stavPlatby(int id) async =>
      '${_m(await db.rpc('muj_platba', params: {'p_id': id}))['stav']}';

  /// Sešit chyb ve fitku (recepce: Nástroje → Sešit chyb). Jen když je zákazník přihlášený
  /// do SPAL (bez přihlášení server zápis nepřijme). Nikdy nevyhodí chybu.
  static final _hlaseno = <String, DateTime>{};
  static final _vypadky = <DateTime>[];
  static Future<void> zapsatChybu(String zprava, {String? detail, String? kde}) async {
    try {
      if (!prihlasen) return;
      final klic = '$kde|${zprava.length > 200 ? zprava.substring(0, 200) : zprava}';
      final minule = _hlaseno[klic];
      if (minule != null && DateTime.now().difference(minule).inSeconds < 30) return;
      _hlaseno[klic] = DateTime.now();
      if (_hlaseno.length > 200) _hlaseno.clear();
      await db.rpc('chyba_zapsat', params: {
        'p_zdroj': 'aplikace',
        'p_zprava': zprava.length > 2000 ? zprava.substring(0, 2000) : zprava,
        'p_detail': detail,
        'p_kde': kde,
        'p_verze': 'Chytrý trenér',
        'p_zarizeni': kIsWeb ? 'web' : defaultTargetPlatform.name,
      });
    } catch (_) {}
  }

  /// Srozumitelná chyba ze serveru.
  static String chyba(Object e) {
    // krátký výpadek serveru se do sešitu zapíše, až když se během 10 minut opakuje 3× (jinak jen šum)
    if (jeVypadek(e)) {
      final ted = DateTime.now();
      _vypadky.removeWhere((t) => ted.difference(t).inMinutes >= 10);
      // stejná chyba se při překreslení obrazovky hlásí víckrát hned po sobě – počítá se jednou za 30 s
      if (_vypadky.isEmpty || ted.difference(_vypadky.last).inSeconds >= 30) _vypadky.add(ted);
      if (_vypadky.length >= 3) {
        _vypadky.clear();
        zapsatChybu('Server SPAL opakovaně neodpovídá (3× za 10 min): $e',
            kde: 'SPAL v aplikaci', detail: StackTrace.current.toString());
      }
      return 'Server SPAL teď neodpovídá – zkus to prosím za chvíli znovu.';
    }
    // hlášky pro zákazníka z databáze (P0001) nejsou chyby programu – ostatní do sešitu chyb
    if (!(e is PostgrestException && e.code == 'P0001') && e is! AuthException) {
      zapsatChybu(e.toString(), kde: 'SPAL v aplikaci', detail: StackTrace.current.toString());
    }
    if (e is PostgrestException) {
      return e.message.isEmpty ? 'Něco se nepovedlo – zkus to prosím za chvíli znovu.' : e.message;
    }
    if (e is AuthException) return e.message;
    if (e is FunctionException) {
      final d = e.details;
      if (d is Map && d['chyba'] != null) return '${d['chyba']}';
      return 'Platbu se nepodařilo založit, zkus to prosím znovu.';
    }
    if (e is Exception && e.toString().startsWith('Exception: ')) return e.toString().substring(11);
    return 'Něco se nepovedlo – zkontroluj připojení k internetu.';
  }
}

/// Je přihlášený účet SPAL? (mění se při přihlášení/odhlášení)
final spalPrihlasenProvider = StreamProvider<bool>((ref) {
  if (!SpalService.dostupne) return Stream.value(false);
  final c = StreamController<bool>();
  c.add(SpalService.prihlasen);
  final a = SpalService.db.auth.onAuthStateChange
      .listen((_) => c.add(SpalService.prihlasen), onError: (_) {});
  final b = SpalService.zmena.listen((_) => c.add(SpalService.prihlasen));
  ref.onDispose(() {
    a.cancel();
    b.cancel();
    c.close();
  });
  return c.stream.distinct();
});

final spalPrehledProvider = FutureProvider.autoDispose<Map<String, dynamic>>((ref) {
  ref.watch(spalPrihlasenProvider);
  return SpalService.prehled();
});
final spalInfoProvider = FutureProvider<Map<String, dynamic>>((ref) {
  ref.watch(spalPrihlasenProvider);
  return SpalService.info();
});
final spalUcetProvider = FutureProvider.autoDispose<Map<String, dynamic>>((ref) {
  ref.watch(spalPrihlasenProvider);
  return SpalService.ucet();
});
final spalRezervaceProvider = FutureProvider.autoDispose<List<Map<String, dynamic>>>((ref) {
  ref.watch(spalPrihlasenProvider);
  return SpalService.mojeRezervace();
});

/// Po změně (rezervace, storno) obnovit přehledy.
void spalObnovit(WidgetRef ref) {
  ref.invalidate(spalPrehledProvider);
  ref.invalidate(spalUcetProvider);
  ref.invalidate(spalRezervaceProvider);
}
