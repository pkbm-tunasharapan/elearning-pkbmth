import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../api.dart';
import '../session.dart';

/// v1.160.0: absensi warga belajar (per rombel × mapel) saat jaringan bermasalah.
///
/// Jaringan lancar: absen tetap realtime lewat jalur biasa (Supabase -> Apps Script), antrean ini tidak dipakai.
/// Jaringan bermasalah (E101/E102/E103/E104/E105): absen langsung disimpan di HP tanpa pesan galat, lalu dikirim
/// otomatis di latar belakang ke Apps Script (waStafAbsenWbCatat) begitu jaringan normal, tanpa perlu ditekan lagi.
/// Server menghitung jam absen dari umur catatan (jam server − umur), jadi jam HP yang keliru tidak berpengaruh,
/// dan catatan luring tidak menimpa catatan yang dibuat sesudahnya. Penolakan aturan (mis. QR belum diaktifkan)
/// tetap ditampilkan agar absen tidak hilang diam-diam.
class AbsenWbAntre {
  AbsenWbAntre({
    required this.uid,
    required this.waktuMs,
    required this.tanggal,
    required this.idRombel,
    required this.kodeMapel,
    this.unit,
    this.idWb = '',
    this.kode = '',
    this.nama = '',
    this.status = 'Hadir',
    this.ket = '',
    this.keadaan = 'menunggu',
    this.pesan = '',
  });

  final String uid;
  final int waktuMs;
  final String tanggal, idRombel, kodeMapel;
  final String? unit;
  final String idWb, kode, status, ket;
  String nama;

  /// menunggu · ok · gagal
  String keadaan;
  String pesan;

  bool get selesai => keadaan == 'ok' || keadaan == 'gagal';
  String get jam {
    final d = DateTime.fromMillisecondsSinceEpoch(waktuMs);
    String n(int x) => x.toString().padLeft(2, '0');
    return '${n(d.hour)}:${n(d.minute)}';
  }

  Map<String, dynamic> keJson() => {
        'uid': uid, 'waktuMs': waktuMs, 'tanggal': tanggal, 'idRombel': idRombel, 'kodeMapel': kodeMapel, 'unit': unit,
        'idWb': idWb, 'kode': kode, 'nama': nama, 'status': status, 'ket': ket, 'keadaan': keadaan, 'pesan': pesan,
      };

  static AbsenWbAntre dariJson(Map<String, dynamic> m) => AbsenWbAntre(
        uid: teks(m['uid']),
        waktuMs: angka(m['waktuMs']),
        tanggal: teks(m['tanggal']),
        idRombel: teks(m['idRombel']),
        kodeMapel: teks(m['kodeMapel']),
        unit: m['unit'] == null ? null : teks(m['unit']),
        idWb: teks(m['idWb']),
        kode: teks(m['kode']),
        nama: teks(m['nama']),
        status: teks(m['status'], 'Hadir'),
        ket: teks(m['ket']),
        keadaan: teks(m['keadaan'], 'menunggu'),
        pesan: teks(m['pesan']),
      );
}

class AntreanAbsenWb extends ChangeNotifier {
  AntreanAbsenWb._();
  static final i = AntreanAbsenWb._();

  static const _kunci = 'antreanAbsenWb';

  /// Galat yang berarti jaringan / server tidak terjangkau: absen disimpan di HP, bukan ditampilkan sebagai galat.
  static bool jaringan(ApiException e) => !e.sesiHabis && const {'E101', 'E102', 'E103', 'E104', 'E105'}.contains(e.kode);

  final List<AbsenWbAntre> _daftar = [];
  bool _dimuat = false, _mengirim = false;
  Timer? _ulang;
  int _jeda = 3;
  int _luringSampai = 0;

  /// Baru saja gagal menjangkau server: absen berikutnya langsung disimpan di HP (tanpa menunggu waktu habis lagi).
  bool get jaringanPutus => DateTime.now().millisecondsSinceEpoch < _luringSampai;
  bool get luring => jaringanPutus || menunggu > 0;
  int get menunggu => _daftar.where((p) => p.keadaan == 'menunggu').length;
  List<AbsenWbAntre> get gagal => _daftar.where((p) => p.keadaan == 'gagal').toList();

  void tandaiLuring() {
    _luringSampai = DateTime.now().millisecondsSinceEpoch + 60000;
    notifyListeners();
  }

  /// Catatan untuk satu kelas & tanggal (urut waktu), dipakai untuk menimpa status di daftar yang tampil.
  List<AbsenWbAntre> untuk(String tanggal, String idRombel, String kodeMapel) =>
      _daftar.where((p) => p.tanggal == tanggal && p.idRombel == idRombel && p.kodeMapel == kodeMapel).toList();

  Future<void> muat() async {
    if (_dimuat) return;
    _dimuat = true;
    try {
      final sp = await SharedPreferences.getInstance();
      final s = sp.getString(_kunci);
      if (s != null && s.isNotEmpty) {
        final batas = DateTime.now().millisecondsSinceEpoch - 3 * 86400000;
        for (final m in (jsonDecode(s) as List)) {
          final p = AbsenWbAntre.dariJson(peta(m));
          if (p.selesai && p.waktuMs < batas) continue;
          _daftar.add(p);
        }
      }
    } catch (_) {}
    notifyListeners();
    kirim();
  }

  Future<void> _simpan() async {
    try {
      while (_daftar.length > 400) {
        final i = _daftar.indexWhere((p) => p.selesai);
        if (i < 0) break;
        _daftar.removeAt(i);
      }
      final sp = await SharedPreferences.getInstance();
      await sp.setString(_kunci, jsonEncode(_daftar.map((p) => p.keJson()).toList()));
    } catch (_) {}
  }

  /// Simpan satu absen di HP lalu picu pengiriman di latar belakang.
  AbsenWbAntre tambah({
    required String tanggal,
    required String idRombel,
    required String kodeMapel,
    String? unit,
    String idWb = '',
    String kode = '',
    String nama = '',
    String status = 'Hadir',
    String ket = '',
  }) {
    final now = DateTime.now().millisecondsSinceEpoch;
    final p = AbsenWbAntre(
      uid: '${now.toRadixString(36)}${math.Random().nextInt(1 << 30).toRadixString(36)}',
      waktuMs: now,
      tanggal: tanggal,
      idRombel: idRombel,
      kodeMapel: kodeMapel,
      unit: unit,
      idWb: idWb,
      kode: kode,
      nama: nama,
      status: status,
      ket: ket,
    );
    _daftar.add(p);
    _simpan();
    notifyListeners();
    _ulang?.cancel();
    _ulang = Timer(Duration(seconds: _jeda), kirim);
    return p;
  }

  void hapus(String uid) {
    _daftar.removeWhere((p) => p.uid == uid);
    _simpan();
    notifyListeners();
  }

  /// Kirim antrean satu per satu (urut waktu). Gagal jaringan -> coba lagi otomatis (jeda 3 dtk s.d. 60 dtk).
  Future<void> kirim() async {
    if (_mengirim) return;
    final token = Sesi.instance.token;
    if (token == null) return;
    _mengirim = true;
    _ulang?.cancel();
    try {
      while (true) {
        final p = _daftar.where((x) => x.keadaan == 'menunggu').fold<AbsenWbAntre?>(null, (a, b) => a == null || b.waktuMs < a.waktuMs ? b : a);
        if (p == null) break;
        final umur = math.max(1, (DateTime.now().millisecondsSinceEpoch - p.waktuMs) ~/ 1000);
        try {
          final r = peta(await Api.instance('waStafAbsenWbCatat', [
            token,
            {
              'tanggal': p.tanggal, 'idRombel': p.idRombel, 'kodeMapel': p.kodeMapel, if (p.unit != null) 'unit': p.unit,
              if (p.kode.isNotEmpty) 'kode': p.kode else 'idWb': p.idWb,
              'status': p.status, 'keterangan': p.ket, 'umur': umur,
            }
          ], const Duration(seconds: 60)));
          p.keadaan = 'ok';
          if (teks(r['nama']).isNotEmpty) p.nama = teks(r['nama']);
          p.pesan = teks(r['pesan']);
        } on ApiException catch (e) {
          if (jaringan(e)) rethrow;
          if (e.sesiHabis) break;   // dikirim lagi setelah masuk kembali
          p.keadaan = 'gagal';
          p.pesan = e.pesan;
        }
        _luringSampai = 0;
        _jeda = 3;
        await _simpan();
        notifyListeners();
      }
    } on ApiException catch (_) {
      _jadwalUlang();
    } catch (_) {
      _jadwalUlang();
    } finally {
      _mengirim = false;
      notifyListeners();
    }
  }

  void _jadwalUlang() {
    _luringSampai = DateTime.now().millisecondsSinceEpoch + 60000;
    _ulang?.cancel();
    _ulang = Timer(Duration(seconds: _jeda), kirim);
    _jeda = math.min(60, _jeda * 2);
  }
}
