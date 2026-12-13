import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'api.dart';

/// v1.138.0: pengingat ujian siswa sebagai notifikasi lokal HP (Android; dijadwalkan AlarmManager di MainActivity.kt).
/// - 5 menit sebelum ujian dimulai (ujian pada jam yang sama digabung dalam satu notifikasi).
/// - 10 menit sesudah mulai bila siswa belum memulai ujian itu di HP ini (per ujian; ujian tulis/kertas tidak).
/// Sumber: daftar `ingat` di data beranda siswa (Apps Script brdIngatUjian_, disalin ke Supabase).
class IngatUjian {
  IngatUjian._();
  static const _kanal = MethodChannel('the_course/notif');
  static bool get _android => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
  static String _terakhir = '';

  static String _jam(int ms) {
    final d = DateTime.fromMillisecondsSinceEpoch(ms);
    return '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
  }

  static const _bulan = ['Jan', 'Feb', 'Mar', 'Apr', 'Mei', 'Jun', 'Jul', 'Agu', 'Sep', 'Okt', 'Nov', 'Des'];
  static String _tglJam(int ms) {
    final d = DateTime.fromMillisecondsSinceEpoch(ms);
    return '${d.day} ${_bulan[d.month - 1]} ${_jam(ms)}';
  }

  /// Susun daftar alarm dari data server: [{id, ms, judul, isi, uj, cek, dasar}]. Dipisah agar bisa diuji.
  static List<Map<String, dynamic>> susun(List<Map<String, dynamic>> ingat, int kini) {
    final out = <Map<String, dynamic>>[];
    final perJam = <int, List<Map<String, dynamic>>>{};
    for (final x in ingat) {
      final ms = angka(x['ms']);
      if (ms <= 0) continue;
      perJam.putIfAbsent(ms, () => []).add(x);
    }
    for (final e in perJam.entries) {
      final ms = e.key, l = e.value;
      // -5 menit
      if (ms - 5 * 60000 > kini) {
        final nama = l.map((x) => teks(x['judul'])).toSet().join(', ');
        final akses = l.every((x) => teks(x['jenis']) == 'akses');
        out.add({
          'id': 'i5|$ms',
          'ms': ms - 5 * 60000,
          'judul': akses ? 'Akses ujian dibuka 5 menit lagi' : 'Ujian dimulai 5 menit lagi',
          'isi': akses
              ? '$nama dapat dikerjakan mulai pukul ${_jam(ms)}. Siapkan HP, baterai, dan kuota.'
              : '$nama dimulai pukul ${_jam(ms)}. Siapkan HP, baterai, dan kuota, lalu buka aplikasi.',
          'uj': '',
          'cek': false,
          'dasar': ms,
        });
      }
      // +10 menit, per ujian, hanya bila masih boleh mulai
      for (final x in l) {
        if (x['kertas'] == true) continue;
        final t = ms + 10 * 60000, masuk = angka(x['masukMs']);
        if (t <= kini || (masuk > 0 && masuk <= t)) continue;
        final akses = teks(x['jenis']) == 'akses';
        out.add({
          'id': 'i10|${teks(x['id'])}',
          'ms': t,
          'judul': 'Anda belum memulai ${teks(x['judul'])}',
          'isi': akses
              ? '${teks(x['judul'])} sudah dapat dikerjakan sejak pukul ${_jam(ms)}. Segera kerjakan sebelum ${masuk > 0 ? _tglJam(masuk) : 'akses ditutup'}.'
              : '${teks(x['judul'])} sudah dimulai pukul ${_jam(ms)}. Segera mulai sebelum batas masuk pukul ${_jam(masuk)}.',
          'uj': teks(x['uj']),
          'cek': true,
          'dasar': ms,
        });
      }
    }
    out.sort((a, b) => angka(a['ms']).compareTo(angka(b['ms'])));
    return out.length > 60 ? out.sublist(0, 60) : out;
  }

  /// Pasang ulang semua pengingat dari daftar `ingat` (data beranda siswa).
  static Future<void> jadwalkan(dynamic ingat) async {
    if (!_android || ingat is! List) return;
    try {
      final d = susun(ingat.map(peta).toList(), DateTime.now().millisecondsSinceEpoch);
      final js = jsonEncode(d);
      if (js == _terakhir) return;
      _terakhir = js;
      await _kanal.invokeMethod<bool>('ingatUjian', {'data': js});
    } catch (_) {}
  }

  /// Dicatat saat siswa memulai ujian, agar pengingat "+10 menit belum memulai" tidak muncul.
  static Future<void> tandaiMulai(String idUjian) async {
    if (idUjian.isEmpty) return;
    try {
      final sp = await SharedPreferences.getInstance();
      await sp.setInt('uj_mulai|$idUjian', DateTime.now().millisecondsSinceEpoch);
    } catch (_) {}
  }
}
