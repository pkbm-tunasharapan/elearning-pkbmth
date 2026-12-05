import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../api.dart';

/// v1.104.0: sesi Mitra Promotor (orang luar, akun khusus menu Referral). Masuk dengan nomor HP + PIN.
class SesiMitra extends ChangeNotifier {
  SesiMitra._();
  static final SesiMitra instance = SesiMitra._();

  static const _kunci = 'mitraToken';

  String? token;
  Map<String, dynamic> profil = {};
  bool siap = false;
  String? pesanKeluar;

  bool get masuk => token != null && profil.isNotEmpty;
  String get nama => teks(profil['nama'], '-');

  Future<void> muat() async {
    try {
      final sp = await SharedPreferences.getInstance();
      token = sp.getString(_kunci);
      if (token != null) {
        try {
          final p = peta(await Api.instance('waMitraProfil', [token]));
          if (p['sesiHabis'] == true || teks(p['nama']).isEmpty) throw StateError('sesi');
          profil = p;
        } catch (_) {
          token = null;
          profil = {};
          await sp.remove(_kunci);
        }
      }
    } finally {
      siap = true;
      notifyListeners();
    }
  }

  /// Mengembalikan pesan galat, atau null bila berhasil.
  Future<String?> masukPin(String hp, String pin) async {
    final r = peta(await Api.instance('waMitraMasuk', [hp.trim(), pin.trim()]));
    if (r['sukses'] != true || teks(r['token']).isEmpty) return teks(r['pesan'], 'Nomor HP atau PIN salah.');
    token = teks(r['token']);
    profil = peta(r['profil']);
    final sp = await SharedPreferences.getInstance();
    await sp.setString(_kunci, token!);
    pesanKeluar = null;
    notifyListeners();
    return null;
  }

  Future<void> keluar({bool lokal = false, String? pesan}) async {
    final t = token;
    Api.instance.bersihkanCache();
    token = null;
    profil = {};
    pesanKeluar = pesan;
    final sp = await SharedPreferences.getInstance();
    await sp.remove(_kunci);
    notifyListeners();
    if (!lokal && t != null) {
      try {
        await Api.instance('waMitraKeluar', [t]);
      } catch (_) {}
    }
  }
}
