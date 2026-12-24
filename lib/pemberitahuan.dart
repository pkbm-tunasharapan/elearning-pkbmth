import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'api.dart';
import 'config.dart';
import 'penanda.dart';
import 'pengguna/lihat_sebagai.dart';
import 'session.dart';
import 'simpan_lokal.dart';
import 'siswa/sesi_siswa.dart';

/// Broadcast/pemberitahuan dari admin (Broadcast.gs).
/// - Aplikasi terbuka: diperiksa berkala oleh [Notif] -> dialog + notifikasi ponsel.
/// - Aplikasi tertutup (Android): WorkManager di MainActivity.kt memeriksa ~15 menit sekali
///   memakai kunci perangkat yang disimpan di shared_preferences (bc_kunci, bc_url, bc_dinotif).
class Pemberitahuan {
  Pemberitahuan._();
  static final Pemberitahuan instance = Pemberitahuan._();

  static const _kanal = MethodChannel('the_course/notif');
  bool get _android => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
  bool _jalan = false;
  bool _daftarJalan = false;
  bool _dialog = false;

  /// v1.50.0: jumlah notifikasi (kejadian) yang belum dibaca, untuk angka di lonceng.
  final belumDibaca = ValueNotifier<int>(0);

  static const _simpanKotak = 'kotakNotif';

  /// Kotak masuk: kejadian 30 hari + pengumuman aktif (server: waNotifKotak).
  Future<List<Map<String, dynamic>>> kotak() async {
    final sp = await SharedPreferences.getInstance();
    var kunci = sp.getString('bc_kunci') ?? '';
    if (kunci.isEmpty) {
      await mulai(paksa: true);
      kunci = sp.getString('bc_kunci') ?? '';
    }
    if (kunci.isEmpty) return [];
    // v1.179.0: isi terakhir tampil seketika; Muatan (zona cache) lalu mengambil yang terbaru di belakang layar
    await SimpanLokal.siapkan();
    final id = _identitas, simpan = SimpanLokal.baca(_simpanKotak), pakai = Zone.current[Api.zonaPakai];
    final Map<String, dynamic> h;
    if (Zone.current[Api.zonaMode] == 'cache' && pakai is List && simpan != null && simpan['id'] == id) {
      pakai.add('waNotifKotak');
      h = simpan;
    } else {
      h = peta(await Api.instance('waNotifKotak', [kunci], const Duration(minutes: 1)));
      if (h['sah'] == true && id == _identitas && !ModeLihat.instance.aktif) SimpanLokal.tulis(_simpanKotak, {'id': id, 'pesan': daftar(h['pesan'])});
    }
    final dib = await dibaca();
    // v1.70.1: pengumuman "tampil sekali" yang sudah dibuka tidak ditampilkan lagi
    final dilihat = (sp.getStringList('bc_dilihat') ?? <String>[]).toSet();
    final p = daftar(h['pesan']).map(peta).where((x) => !(x['sekali'] == true && (dilihat.contains(teks(x['id'])) || dib.contains(teks(x['id']))))).toList();
    belumDibaca.value = p.where((x) => teks(x['tipe']) == 'event' && !dib.contains(teks(x['id']))).length;
    return p;
  }

  Future<Set<String>> dibaca() async {
    final sp = await SharedPreferences.getInstance();
    return (sp.getStringList('np_dibaca') ?? <String>[]).toSet();
  }

  Future<void> tandaiDibaca(Iterable<String> ids) async {
    final sp = await SharedPreferences.getInstance();
    final l = sp.getStringList('np_dibaca') ?? <String>[];
    for (final id in ids) {
      if (id.isNotEmpty && !l.contains(id)) l.add(id);
    }
    await sp.setStringList('np_dibaca', l.length > 400 ? l.sublist(l.length - 400) : l);
    // bc_dilihat: pengumuman yang sudah dibuka dari kotak masuk tidak muncul lagi sebagai dialog
    final dl = sp.getStringList('bc_dilihat') ?? <String>[];
    for (final id in ids) {
      if (id.isNotEmpty && !dl.contains(id)) dl.add(id);
    }
    await sp.setStringList('bc_dilihat', dl.length > 200 ? dl.sublist(dl.length - 200) : dl);
    belumDibaca.value = (belumDibaca.value - ids.length).clamp(0, 9999).toInt();
  }

  String get _identitas {
    final ss = SesiSiswa.instance;
    if (ss.masuk) return 'siswa|${ss.nama.toLowerCase()}|${ss.idRombel}';
    final s = Sesi.instance;
    if (s.masuk) return 'staf|${s.peran}|${s.nama.toLowerCase()}';
    return '';
  }

  // v1.180.2: pendaftaran gagal -> jeda makin panjang (4, 8, 16, 32, lalu 60 menit), bukan tiap 2 menit tanpa batas
  int _gagal = 0;
  String _gagalId = '';
  DateTime? _cobaLagi;

  static String _kunciBaru() {
    final r = Random.secure();
    return [for (var i = 0; i < 32; i++) r.nextInt(256).toRadixString(16).padLeft(2, '0')].join();
  }

  /// Kunci dibuat dan disimpan di perangkat SEBELUM dikirim, jadi pengulangan memakai kunci yang sama dan server tidak
  /// menambah baris. Bila jawaban Apps Script tidak sampai, pendaftaran dipastikan lewat Supabase (nt_cek).
  Future<String> _daftar(SharedPreferences sp, String id, bool siswa, String token) async {
    var usul = sp.getString('bc_usul') ?? '';
    if (usul.isEmpty || sp.getString('bc_usul_id') != id) {
      usul = _kunciBaru();
      await sp.setString('bc_usul', usul);
      await sp.setString('bc_usul_id', id);
    }
    try {
      return teks(peta(await Api.instance('waNotifDaftar', [siswa ? 'siswa' : 'staf', token, kIsWeb ? 'web' : 'android', usul]))['kunci']);
    } on ApiException catch (e) {
      if (!const {'E101', 'E102', 'E103', 'E104', 'E105'}.contains(e.kode)) rethrow;
      final h = await rpcTanpaTanda('nt_cek', {'p_kunci': usul});
      if (h == null || h['sah'] == false) rethrow;
      return usul;
    }
  }

  /// Daftarkan perangkat ini (sekali per akun) dan nyalakan pemeriksaan latar belakang.
  /// [paksa]: abaikan jeda sesudah gagal (pengguna membuka kotak notifikasi).
  Future<void> mulai({bool paksa = false}) async {
    if (_daftarJalan || ModeLihat.instance.aktif) return;   // v1.81.0: mode lihat tidak mendaftarkan perangkat ke akun yang dilihat
    _daftarJalan = true;
    try {
      final id = _identitas;
      if (id.isEmpty) return;
      final sp = await SharedPreferences.getInstance();
      var kunci = sp.getString('bc_kunci') ?? '';
      if (kunci.isEmpty || sp.getString('bc_id') != id) {
        final tunggu = _cobaLagi;
        if (!paksa && _gagalId == id && tunggu != null && DateTime.now().isBefore(tunggu)) return;
        if (kunci.isNotEmpty) {
          try {
            await Api.instance('waNotifKeluar', [kunci]);
          } catch (_) {}
        }
        final siswa = SesiSiswa.instance.masuk;
        final token = siswa ? SesiSiswa.instance.token : (Sesi.instance.token ?? '');
        if (token.isEmpty) return;
        try {
          kunci = await _daftar(sp, id, siswa, token);
        } catch (_) {
          _gagal = _gagalId == id ? min(_gagal + 1, 5) : 1;
          _gagalId = id;
          _cobaLagi = DateTime.now().add(Duration(minutes: min(60, 2 << _gagal)));
          rethrow;
        }
        _gagal = 0;
        _cobaLagi = null;
        if (kunci.isEmpty || id != _identitas) return;
        await sp.setString('bc_kunci', kunci);
        await sp.setString('bc_id', id);
        await sp.remove('bc_usul');
        await sp.remove('bc_usul_id');
      }
      await sp.setString('bc_url', kApiUrl);
      // v1.104.7: pemeriksa latar Android memeriksa lewat Supabase dulu (nt_cek), Apps Script hanya cadangan
      await sp.setString('sb_url', kSupabaseUrl);
      await sp.setString('sb_kunci_publik', kSupabaseKunciPublik);
      if (_android) {
        try {
          await _kanal.invokeMethod<bool>('izin');
          await _kanal.invokeMethod<bool>('jadwalkan', {'aktif': true});
        } catch (_) {}
      }
    } catch (_) {
    } finally {
      _daftarJalan = false;
    }
  }

  /// Saat keluar: perangkat berhenti menerima pemberitahuan akun ini.
  Future<void> keluar() async {
    SimpanLokal.hapus(_simpanKotak);
    try {
      final sp = await SharedPreferences.getInstance();
      // v1.180.2: pendaftaran yang belum pasti (bc_usul) mungkin sudah tercatat di server, jadi ikut dihapus
      final kunci = sp.getString('bc_kunci') ?? sp.getString('bc_usul') ?? '';
      _cobaLagi = null;
      for (final k in const ['bc_kunci', 'bc_id', 'bc_usul', 'bc_usul_id']) {
        await sp.remove(k);
      }
      if (_android) {
        try {
          await _kanal.invokeMethod<bool>('jadwalkan', {'aktif': false});
        } catch (_) {}
      }
      if (kunci.isNotEmpty) await Api.instance('waNotifKeluar', [kunci]);
    } catch (_) {}
  }

  /// Ambil broadcast aktif; yang belum pernah dikabarkan -> notifikasi ponsel, yang belum dilihat -> dialog.
  Future<void> cek(GlobalKey<NavigatorState> nav) async {
    if (_jalan || _dialog) return;
    _jalan = true;
    final tampil = <Map<String, dynamic>>[];
    SharedPreferences? sp;
    try {
      sp = await SharedPreferences.getInstance();
      await sp.reload(); // pemeriksa latar belakang (native) juga menulis bc_dinotif
      final kunci = sp.getString('bc_kunci') ?? '';
      if (kunci.isEmpty) {
        await mulai();
        return;
      }
      // v1.92.0: lewati waNotifCek bila penanda broadcast & notifikasi peran tidak berubah sejak pemeriksaan
      // lengkap terakhir; pemeriksaan lengkap tetap dilakukan minimal 30 menit sekali (pengingat PIN, masa berlaku).
      final sejakBc = sp.getInt('bc_sejak_ms') ?? 0, lengkapMs = sp.getInt('bc_lengkap_ms') ?? 0;
      if (sejakBc > 0 &&
          DateTime.now().millisecondsSinceEpoch - lengkapMs < const Duration(minutes: 30).inMilliseconds &&
          await Penanda.instance.segarkan() &&
          takAdaBaru(Penanda.instance.semua, {'bc': sejakBc, 'np': sejakBc})) {
        return;
      }
      // v1.104.7: Supabase dulu (profil perangkat dihitung Apps Script sekali sehari); {lama} / gagal -> Apps Script
      final h = await rpcTanpaTanda('nt_cek', {'p_kunci': kunci}) ??
          peta(await Api.instance('waNotifCek', [kunci, {'sb': 'lama'}]));
      final kiniBc = angka(h['sekarangMs']);
      if (kiniBc > 0) {
        await sp.setInt('bc_sejak_ms', kiniBc - 5000);
        await sp.setInt('bc_lengkap_ms', DateTime.now().millisecondsSinceEpoch);
      }
      if (h['sah'] == false) {
        // kunci tidak dikenal server lagi: daftar ulang pada pemeriksaan berikutnya
        await sp.remove('bc_kunci');
        await sp.remove('bc_id');
        return;
      }
      final pesan = daftar(h['pesan']).map(peta).toList().reversed.toList(); // terlama dulu
      final dinotif = (sp.getString('bc_dinotif') ?? '').split(',').where((x) => x.isNotEmpty).toList();
      final dilihat = sp.getStringList('bc_dilihat') ?? <String>[];
      final npDibaca = (sp.getStringList('np_dibaca') ?? <String>[]).toSet();
      var ubah = false, belum = 0;
      final eventBaru = <Map<String, dynamic>>[];
      for (final p in pesan) {
        final id = teks(p['id']);
        if (id.isEmpty) continue;
        final event = teks(p['tipe']) == 'event';   // v1.50.0: notifikasi per peran -> lonceng, bukan dialog
        if (event && !npDibaca.contains(id)) belum++;
        if (!dinotif.contains(id)) {
          if (event) eventBaru.add(p);
          if (_android) {
            try {
              await _kanal.invokeMethod<bool>('tampil', {'id': id, 'judul': teks(p['judul']), 'isi': teks(p['isi'])});
            } catch (_) {}
          }
          dinotif.add(id);
          ubah = true;
        }
        if (!event && !dilihat.contains(id)) tampil.add(p);
      }
      belumDibaca.value = belum;
      if (eventBaru.isNotEmpty) {
        final c = nav.currentContext;
        final m = c == null ? null : ScaffoldMessenger.maybeOf(c);
        final x = eventBaru.last;
        m?.showSnackBar(SnackBar(
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 6),
          content: Text(eventBaru.length > 1 ? '${eventBaru.length} notifikasi baru · ${teks(x['judul'])}' : '${teks(x['judul'])}\n${teks(x['isi'])}', maxLines: 3),
        ));
      }
      if (ubah) {
        final sisa = dinotif.length > 200 ? dinotif.sublist(dinotif.length - 200) : dinotif;
        await sp.setString('bc_dinotif', sisa.join(','));
      }
    } catch (_) {
    } finally {
      _jalan = false;
    }
    if (tampil.isEmpty || sp == null) return;
    _dialog = true;
    try {
      for (final p in tampil) {
        final c = nav.currentContext;
        if (c == null || !c.mounted) break;
        await showDialog<void>(
          context: c,
          builder: (d) => AlertDialog(
            icon: const Icon(Icons.campaign_rounded),
            title: Text(teks(p['judul'], 'Pemberitahuan')),
            content: SingleChildScrollView(
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                SelectableText(teks(p['isi'])),
                const SizedBox(height: 12),
                Text('${teks(p['oleh'])} · ${teks(p['waktu'])}', style: TextStyle(fontSize: 12, color: Theme.of(d).colorScheme.onSurfaceVariant)),
              ]),
            ),
            actions: [FilledButton(onPressed: () => Navigator.pop(d), child: const Text('Mengerti'))],
          ),
        );
        final dilihat = sp.getStringList('bc_dilihat') ?? <String>[];
        dilihat.add(teks(p['id']));
        await sp.setStringList('bc_dilihat', dilihat.length > 200 ? dilihat.sublist(dilihat.length - 200) : dilihat);
      }
    } catch (_) {
    } finally {
      _dialog = false;
    }
  }
}
