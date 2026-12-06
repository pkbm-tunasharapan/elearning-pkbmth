import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'ujian/jaga_web_stub.dart' if (dart.library.js_interop) 'ujian/jaga_web_web.dart';

/// v1.54.0: pengamanan ujian di APK Android.
/// - [aman]: FLAG_SECURE (layar ujian tidak bisa di-screenshot, direkam, atau dilihat di daftar aplikasi terbaru).
/// - [perangkat]: "ID perangkat|merek model"; satu siswa hanya boleh memakai satu perangkat per ujian.
/// - [layarTerbagi]: true bila aplikasi berjalan di layar terbagi / jendela mengambang.
class UjianAman {
  UjianAman._();
  static const _kanal = MethodChannel('the_course/ujian');
  static String? _id;

  /// v1.86.0: peristiwa dari Android selama layar ujian aktif: 'layar_terbagi' (seketika) atau
  /// 'jendela_lain' (jendela aplikasi lain mengambil fokus > 3 detik). null = tidak didengarkan.
  static void Function(String jenis)? _pendengar;
  static set pendengar(void Function(String jenis)? f) {
    _pendengar = f;
    if (kIsWeb) return;
    _kanal.setMethodCallHandler(f == null
        ? null
        : (call) async {
            if (call.method == 'peristiwa') _pendengar?.call('${(call.arguments as Map?)?['jenis'] ?? ''}');
            return null;
          });
  }

  static Future<void> aman(bool aktif) async {
    if (kIsWeb) return;
    try {
      await _kanal.invokeMethod<bool>('aman', {'aktif': aktif});
    } catch (_) {}
  }

  static Future<String> perangkat() async {
    if (_id != null) return _id!;
    // v1.114.0: browser -> "web-<acak>|Web Chrome (Windows)". Server hanya menerima awalan web- untuk masa ujian APK+Web.
    if (kIsWeb) {
      try {
        final sp = await SharedPreferences.getInstance();
        var acak = sp.getString('uj_perangkat_web') ?? '';
        if (acak.isEmpty) {
          final r = Random.secure();
          acak = 'web-${List.generate(16, (_) => r.nextInt(16).toRadixString(16)).join()}';
          await sp.setString('uj_perangkat_web', acak);
        }
        return _id = '$acak|${JagaWeb.namaBrowser()}';
      } catch (_) {
        return _id = 'web-sementara|${JagaWeb.namaBrowser()}';
      }
    }
    var hasil = '';
    if (!kIsWeb) {
      try {
        hasil = await _kanal.invokeMethod<String>('perangkat') ?? '';
      } catch (_) {}
    }
    if (hasil.isEmpty || hasil.startsWith('|')) {
      // cadangan: ID acak yang disimpan aplikasi (hilang bila data aplikasi dihapus)
      try {
        final sp = await SharedPreferences.getInstance();
        var acak = sp.getString('uj_perangkat') ?? '';
        if (acak.isEmpty) {
          final r = Random.secure();
          acak = 'app-${List.generate(16, (_) => r.nextInt(16).toRadixString(16)).join()}';
          await sp.setString('uj_perangkat', acak);
        }
        hasil = '$acak|${hasil.startsWith('|') ? hasil.substring(1) : 'perangkat'}';
      } catch (_) {}
    }
    return _id = hasil;
  }

  static Future<bool> layarTerbagi() async {
    if (kIsWeb) return false;
    try {
      return await _kanal.invokeMethod<bool>('layarTerbagi') ?? false;
    } catch (_) {
      return false;
    }
  }
}
