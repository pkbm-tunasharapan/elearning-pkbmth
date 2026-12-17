import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:http/http.dart' as http;

import 'config.dart';

/// Fase 0.2/0.3: telemetri ringkas dari sisi pengguna (waktu ujung-ke-ujung yang dirasakan, bukan waktu server).
/// Per fungsi dicatat jumlah panggilan, total & maks durasi, jumlah lambat (> 5 detik), kode galat, dan alasan
/// jalur cadangan Supabase -> Apps Script (`{lama: true, alasan}`). Tidak ada argumen, nama, atau token yang dikirim.
/// Agregat dikirim tiap 2 menit ke RPC Supabase `ops_catat` (tabel ops_harian); gagal kirim = data dibuang.
class Telemetri {
  Telemetri._();

  static final Map<String, List<int>> _agg = {}; // 'sumber|fn|kode' -> [n, totalMs, maksMs, lambat]
  static Timer? _jadwal;
  static final _sah = RegExp(r'^[A-Za-z0-9_]{1,60}$');

  /// sumber: 'gas' (Apps Script), 'sb' (RPC Supabase), 'cadangan' (Supabase menolak -> Apps Script).
  static void catat(String sumber, String fn, int ms, {String kode = ''}) {
    if (kSupabaseUrl.isEmpty || !_sah.hasMatch(fn)) return;
    if (_agg.length >= 200 && !_agg.containsKey('$sumber|$fn|$kode')) return;
    final a = _agg.putIfAbsent('$sumber|$fn|$kode', () => [0, 0, 0, 0]);
    a[0]++;
    a[1] += ms;
    if (ms > a[2]) a[2] = ms;
    if (ms > 5000) a[3]++;
    _jadwal ??= Timer(const Duration(minutes: 2), kirim);
  }

  /// Jawaban `{lama: true, alasan}` dari RPC Supabase: catat alasannya (kosong = 'lama').
  static void cadangan(String fn, dynamic alasan) {
    final a = alasan == null ? 'lama' : '$alasan';
    catat('cadangan', fn, 0, kode: a.length > 60 ? a.substring(0, 60) : a);
  }

  static Future<void> kirim() async {
    _jadwal = null;
    if (_agg.isEmpty || kSupabaseUrl.isEmpty || kSupabaseKunciPublik.isEmpty) return;
    final b = <List<Object>>[];
    for (final e in _agg.entries.take(80).toList()) {
      final k = e.key.split('|');
      b.add([k[0], k[1], k.sublist(2).join('|'), ...e.value]);
      _agg.remove(e.key);
    }
    if (_agg.isNotEmpty) _jadwal ??= Timer(const Duration(minutes: 2), kirim);
    try {
      await http
          .post(Uri.parse('$kSupabaseUrl/rest/v1/rpc/ops_catat'),
              headers: {'apikey': kSupabaseKunciPublik, 'Content-Type': 'application/json'},
              body: jsonEncode({
                'p_isi': {'v': kVersi, 'pf': kIsWeb ? 'web' : 'android', 'b': b}
              }))
          .timeout(const Duration(seconds: 10));
    } catch (_) {}
  }
}
