import 'dart:async';

import 'package:flutter/material.dart';

import '../api.dart' show teks, angka, peta;
import '../penanda.dart';
import '../simpan_lokal.dart';
import '../widgets.dart';
import '../siswa/sesi_siswa.dart';
import 'isi_sesi.dart';
import 'sesi_view.dart';

SesiSiswa get _s => SesiSiswa.instance;
String _kunci(String idMateri) => 'si|${_s.idRombel}|${_s.nama}|$idMateri';
Map<String, dynamic> _arg(String idMateri) => {'p_tanda': teks(_s.data['tandaBelajar']), 'p_nama': _s.nama, 'p_id_materi': idMateri};

/// Sesi Interaktif yang terbit untuk materi ini, atau null (sakelar mati, belum dibuat, atau server tidak menjawab dan belum pernah dibuka).
/// Bentuk: {isi, versi, keadaan, belum}. Simpanan di HP dipakai saat jaringan putus.
Future<Map<String, dynamic>?> muatSesiSiswa(String idMateri) async {
  final lokal = SimpanLokal.baca(_kunci(idMateri));
  final r = await rpcBelajar('si_baca', _arg(idMateri));
  if (r == null) return lokal;
  if (r['ada'] != true) {
    SimpanLokal.hapus(_kunci(idMateri));
    return null;
  }
  final belum = lokal?['belum'] == true;
  final sisa = peta(lokal?['keadaan']);
  final keadaan = pilihKeadaan(peta(r['keadaan']), sisa, lokalBelumTerkirim: belum);
  final d = {'isi': peta(r['isi']), 'versi': angka(r['versi']), 'keadaan': keadaan, 'belum': belum && identical(keadaan, sisa)};
  SimpanLokal.tulis(_kunci(idMateri), d);
  return d;
}

/// Materi di mapel ini yang Sesi Interaktifnya terbuka: idMateri -> sudah selesai. Null bila server tidak menjawab.
Future<Map<String, bool>?> daftarSesiSiswa(String idMapel) async {
  final r = await rpcBelajar('si_siswa_daftar', {'p_tanda': teks(_s.data['tandaBelajar']), 'p_nama': _s.nama, 'p_id_mapel': idMapel});
  if (r == null) return null;
  return {for (final e in peta(r['sesi']).entries) e.key: e.value == true};
}

class SesiSiswaLayar extends StatefulWidget {
  const SesiSiswaLayar({super.key, required this.idMateri, required this.judul, required this.data, this.bukaDiskusi, this.sudahDiskusi = false});
  final String idMateri, judul;

  /// Hasil [muatSesiSiswa].
  final Map<String, dynamic> data;

  /// Membuka diskusi sesi yang sama; true bila tanggapan terkirim. Null bila tidak ada diskusinya.
  final Future<bool> Function()? bukaDiskusi;

  /// Tanggapan diskusinya sudah terkirim.
  final bool sudahDiskusi;

  @override
  State<SesiSiswaLayar> createState() => _SesiSiswaLayarState();
}

class _SesiSiswaLayarState extends State<SesiSiswaLayar> with WidgetsBindingObserver {
  late KeadaanSesi _k = KeadaanSesi.dari(peta(widget.data['isi']), peta(widget.data['keadaan']));
  late int _versi = angka(widget.data['versi']);
  late bool _belum = widget.data['belum'] == true;
  Timer? _tunda;
  Future<bool>? _jalan;
  int _ubahKe = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (_belum) unawaited(_kirim());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _tunda?.cancel();
    if (_belum) unawaited(_kirim());
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused && _belum) unawaited(_kirim());
  }

  void _ubah(bool langkah) {
    _ubahKe++;
    _belum = true;
    _simpanLokal();
    _tunda?.cancel();
    if (langkah) {
      unawaited(_kirim());
    } else {
      _tunda = Timer(const Duration(seconds: 3), () => unawaited(_kirim()));
    }
    setState(() {});
  }

  void _simpanLokal() => SimpanLokal.tulis(_kunci(widget.idMateri), {'isi': _k.isi, 'versi': _versi, 'keadaan': _k.toJson(), 'belum': _belum});

  /// Satu pengiriman pada satu waktu; perubahan yang masuk selama mengirim dikirim sesudahnya. true bila semuanya sudah di server.
  Future<bool> _kirim() async {
    while (_jalan != null) {
      await _jalan;
    }
    if (!_belum) return true;
    final f = _kirimSekali();
    _jalan = f;
    try {
      return await f;
    } finally {
      _jalan = null;
    }
  }

  Future<bool> _kirimSekali() async {
    final ke = _ubahKe;
    final r = await rpcBelajar('si_simpan', {..._arg(widget.idMateri), 'p_versi': _versi, 'p_maju': _k.majuServer, 'p_keadaan': _k.toJson(), 'p_selesai': _k.selesai});
    if (r?['usang'] == true && mounted) {
      // Tutor menerbitkan perbaikan saat siswa mengerjakan: ambil isi baru, pertahankan jawaban yang masih cocok.
      final b = await rpcBelajar('si_baca', _arg(widget.idMateri));
      if (b == null || b['ada'] != true || !mounted) return false;
      setState(() {
        _versi = angka(b['versi']);
        _k = KeadaanSesi.dari(peta(b['isi']), _k.toJson());
      });
      _simpanLokal();
      final u = await rpcBelajar('si_simpan', {..._arg(widget.idMateri), 'p_versi': _versi, 'p_maju': _k.majuServer, 'p_keadaan': _k.toJson(), 'p_selesai': _k.selesai});
      if (mounted) kabar(context, 'Isi sesi ini baru diperbarui tutor. Jawaban Anda tetap dipakai.');
      return _beres(u?['sukses'] == true, ke);
    }
    return _beres(r?['sukses'] == true, ke);
  }

  bool _beres(bool ok, int ke) {
    if (ok && ke == _ubahKe) {
      _belum = false;
      _simpanLokal();
    }
    if (mounted) setState(() {});
    return ok && !_belum;
  }

  Future<void> _diskusi() async {
    // Syarat diskusi yang lebih ringan bergantung pada Penutup yang sudah tercatat di server.
    if (_belum) {
      final r = await jalankan(context, _kirim, teksProses: 'Menyimpan hasil sesi...');
      if (!mounted) return;
      if (!r.ok || r.data != true) {
        kabar(context, 'Hasil sesi belum terkirim karena jaringan terputus. Jawaban Anda aman di perangkat ini. Coba lagi sesaat lagi.', galat: true);
        return;
      }
    }
    final terkirim = await widget.bukaDiskusi!();
    if (terkirim && mounted) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: Text(widget.judul, overflow: TextOverflow.ellipsis)),
      body: SafeArea(
        child: SesiView(
          keadaan: _k,
          mode: ModeSesi.siswa,
          onUbah: _ubah,
          onDiskusi: widget.bukaDiskusi == null ? null : _diskusi,
          sudahDiskusi: widget.sudahDiskusi,
          onSelesai: () => Navigator.maybePop(context),
          status: Text(_belum ? 'Tersimpan di perangkat' : (_ubahKe > 0 || _k.maju > 0 ? 'Tersimpan' : ''), style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant)),
        ),
      ),
    );
  }
}
