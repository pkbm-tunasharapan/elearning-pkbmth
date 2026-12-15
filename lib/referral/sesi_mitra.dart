import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../api.dart';

/// v1.104.0: sesi Mitra Promotor (orang luar, akun khusus menu Referral). Masuk dengan nomor HP / email + PIN.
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

  /// v1.146.0: akun mitra lembaga yang masih memakai sandi awal: token sekali pakai untuk membuat PIN.
  static const perluPin = '__PERLU_PIN__';
  String? tokenBuatPin;
  String namaBuatPin = '';

  /// [id] = nomor HP atau email. Mengembalikan pesan galat, null bila berhasil, atau [perluPin] bila wajib membuat PIN dulu.
  Future<String?> masukPin(String id, String pin) async {
    final r = peta(await Api.instance('waMitraMasuk', [id.trim(), pin.trim()]));
    if (r['sukses'] == true && r['wajibPin'] == true && teks(r['tokenPin']).isNotEmpty) {
      tokenBuatPin = teks(r['tokenPin']);
      namaBuatPin = teks(r['nama']);
      return perluPin;
    }
    if (r['sukses'] != true || teks(r['token']).isEmpty) return teks(r['pesan'], 'Nomor HP/email atau PIN salah.');
    await _simpanSesi(r);
    return null;
  }

  /// Membuat PIN pertama (wajib); sandi awal gugur dan sesi langsung dimulai.
  Future<void> buatPinPertama(String pin) async {
    final r = peta(await Api.instance('waMitraBuatPin', [tokenBuatPin ?? '', pin.trim()]));
    if (r['sukses'] != true || teks(r['token']).isEmpty) throw StateError(teks(r['pesan'], 'PIN gagal dibuat.'));
    tokenBuatPin = null;
    await _simpanSesi(r);
  }

  Future<void> _simpanSesi(Map<String, dynamic> r) async {
    token = teks(r['token']);
    profil = peta(r['profil']);
    final sp = await SharedPreferences.getInstance();
    await sp.setString(_kunci, token!);
    pesanKeluar = null;
    notifyListeners();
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
