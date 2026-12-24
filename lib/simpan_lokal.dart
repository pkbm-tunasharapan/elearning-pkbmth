import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// v1.104.3: simpanan tampilan terakhir di HP (beranda staf: dasbor, agenda, lencana). Saat aplikasi dibuka,
/// data terakhir langsung tampil lalu diperbarui diam-diam dari server. Dihapus semua saat keluar akun.
class SimpanLokal {
  static SharedPreferences? _sp;
  static const _awal = 'lokal_';
  static const _maks = 300000;

  /// Dipanggil sekali sebelum beranda dibangun (Sesi.muat) agar [baca] bisa dipakai seketika di initState.
  static Future<void> siapkan() async {
    try {
      _sp ??= await SharedPreferences.getInstance();
    } catch (_) {}
  }

  static String _hariIni() {
    final n = DateTime.now();
    return '${n.year}-${n.month}-${n.day}';
  }

  /// [hariIni]: hanya simpanan yang ditulis hari ini (data harian seperti kehadiran & agenda).
  static Map<String, dynamic>? baca(String kunci, {bool hariIni = false}) {
    final s = _sp?.getString(_awal + kunci);
    if (s == null) return null;
    try {
      final w = jsonDecode(s);
      if (w is! Map || w['d'] is! Map) return null;
      if (hariIni && w['t'] != _hariIni()) return null;
      return Map<String, dynamic>.from(w['d'] as Map);
    } catch (_) {
      return null;
    }
  }

  static void tulis(String kunci, Map<String, dynamic> data) {
    final sp = _sp;
    if (sp == null) return;
    try {
      final s = jsonEncode({'t': _hariIni(), 'd': data});
      if (s.length < _maks) sp.setString(_awal + kunci, s);
    } catch (_) {}
  }

  static void hapus(String kunci) => _sp?.remove(_awal + kunci);

  static Future<void> hapusSemua() async {
    try {
      final sp = _sp ?? await SharedPreferences.getInstance();
      for (final k in sp.getKeys().where((k) => k.startsWith(_awal)).toList()) {
        await sp.remove(k);
      }
    } catch (_) {}
  }
}
