import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../absensi/umum.dart' show lokasiAkurat;
import '../api.dart';
import '../pengguna/lihat_sebagai.dart';
import '../referral/referral.dart' show PadTandaTangan;
import '../widgets.dart';
import 'bukti_hadir.dart' show infoPerangkat;
import 'sesi_siswa.dart';

/// v1.97.0: PAKTA INTEGRITAS sebelum masuk ruang ujian terjadwal. Siswa mencentang pernyataan dan bertanda tangan
/// di layar; tersimpan (tanda tangan, waktu, perangkat, lokasi bila ada) lalu ruang ujian terbuka.
const teksPakta = 'Saya yang bertandatangan di bawah ini menyatakan bahwa saya adalah siswa PKBM Tunas Harapan dan benar-benar '
    'mengerjakan ujian ini secara mandiri. Jika di kemudian hari terbukti atau diketahui pernyataan ini salah, maka saya siap '
    'menerima konsekuensi akademik.';

/// Status pakta satu ujian untuk siswa ini: {wajib, sudah}. Gagal dibaca -> tidak menghalangi (anggap sudah).
Future<Map<String, dynamic>> cekPakta(String idUjian) async {
  try {
    // v1.179.0: pakta yang sudah ditandatangani tidak ditanyakan lagi ke server (+-8 detik setiap ujian dibuka)
    final sp = await SharedPreferences.getInstance();
    if ((sp.getStringList(_simpanPakta) ?? const <String>[]).contains(_kunciPakta(idUjian))) return {'wajib': true, 'sudah': true};
    final r = peta(await Api.instance('waSiswaPaktaCek', [SesiSiswa.instance.token, idUjian], const Duration(seconds: 40)));
    if (r['sudah'] == true) await _ingatPakta(idUjian);
    return r;
  } catch (_) {
    return {'wajib': false, 'sudah': true};
  }
}

const _simpanPakta = 'paktaSudah';
String _kunciPakta(String idUjian) => '${SesiSiswa.instance.idRombel}|${SesiSiswa.instance.nama.toLowerCase()}|$idUjian';

Future<void> _ingatPakta(String idUjian) async {
  if (ModeLihat.instance.aktif) return;
  try {
    final sp = await SharedPreferences.getInstance(), k = _kunciPakta(idUjian);
    final l = [...(sp.getStringList(_simpanPakta) ?? const <String>[]).where((x) => x != k), k];
    await sp.setStringList(_simpanPakta, l.length > 100 ? l.sublist(l.length - 100) : l);
  } catch (_) {}
}

class PaktaIntegritas extends StatefulWidget {
  const PaktaIntegritas({super.key, required this.idUjian, required this.idMapel, required this.mapel, required this.judul, required this.selesai, this.teks});
  final String idUjian, idMapel, mapel, judul;
  final VoidCallback selesai;
  final String? teks;

  @override
  State<PaktaIntegritas> createState() => _PaktaIntegritasState();
}

class _PaktaIntegritasState extends State<PaktaIntegritas> {
  bool _setuju = false;
  String? _ttd;   // data URI PNG
  bool _kirim = false;

  Future<void> _tandaTangan() async {
    final png = await Navigator.of(context).push<String>(MaterialPageRoute(builder: (_) => const PadTandaTangan(judul: 'Tanda tangan peserta ujian')));
    if (png != null && mounted) setState(() => _ttd = png);
  }

  Future<void> _lanjut() async {
    final ttd = _ttd;
    if (!_setuju || ttd == null) return;
    setState(() => _kirim = true);
    try {
      final pr = await infoPerangkat();
      Map<String, dynamic> lok = {};
      try {
        final p = await lokasiAkurat(cukup: 50).timeout(const Duration(seconds: 15));
        lok = {'lat': p.latitude, 'lng': p.longitude, 'akurasi': p.accuracy};
      } catch (_) {}   // lokasi opsional untuk pakta
      await Api.instance('waSiswaPakta', [
        SesiSiswa.instance.token,
        {'idUjian': widget.idUjian, 'idMapel': widget.idMapel, 'mapel': widget.mapel, 'judul': widget.judul, 'setuju': true, 'ttd': ttd.substring(ttd.indexOf(',') + 1), ...lok, ...pr},
      ], const Duration(minutes: 2));
      await _ingatPakta(widget.idUjian);
      if (!mounted) return;
      kabar(context, 'Pakta integritas tersimpan. Selamat mengerjakan.');
      widget.selesai();
    } on ApiException catch (e) {
      if (mounted) kabar(context, e.ramah, galat: true);
    } finally {
      if (mounted) setState(() => _kirim = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final s = SesiSiswa.instance;
    final kini = DateTime.now();
    const bln = ['Januari', 'Februari', 'Maret', 'April', 'Mei', 'Juni', 'Juli', 'Agustus', 'September', 'Oktober', 'November', 'Desember'];
    final ttd = _ttd;
    return ListView(padding: const EdgeInsets.fromLTRB(16, 16, 16, 32), children: [
      Icon(Icons.verified_user_outlined, size: 44, color: cs.primary),
      const SizedBox(height: 6),
      const Text('PAKTA INTEGRITAS', textAlign: TextAlign.center, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900, letterSpacing: 1)),
      Text('Wajib diisi sebelum masuk ruang ujian', textAlign: TextAlign.center, style: TextStyle(fontSize: 12.5, color: cs.onSurfaceVariant)),
      const SizedBox(height: 12),
      Card(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            for (final b in [
              ('Nama', s.nama),
              ('Rombel', s.namaRombel),
              ('Mata pelajaran', widget.mapel),
              ('Ujian', widget.judul),
              ('Tanggal', '${kini.day} ${bln[kini.month - 1]} ${kini.year}'),
            ])
              Padding(
                padding: const EdgeInsets.only(bottom: 3),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  SizedBox(width: 110, child: Text(b.$1, style: TextStyle(color: cs.onSurfaceVariant))),
                  Expanded(child: Text(b.$2, style: const TextStyle(fontWeight: FontWeight.w600))),
                ]),
              ),
          ]),
        ),
      ),
      CheckboxListTile(
        value: _setuju,
        onChanged: _kirim ? null : (v) => setState(() => _setuju = v == true),
        controlAffinity: ListTileControlAffinity.leading,
        contentPadding: EdgeInsets.zero,
        title: Text(widget.teks?.isNotEmpty == true ? widget.teks! : teksPakta, style: const TextStyle(fontSize: 14, height: 1.4), textAlign: TextAlign.justify),
      ),
      const SizedBox(height: 8),
      Text('Tanda tangan', style: TextStyle(fontWeight: FontWeight.w700, color: cs.onSurfaceVariant)),
      const SizedBox(height: 6),
      InkWell(
        onTap: _kirim ? null : _tandaTangan,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          height: 150,
          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12), border: Border.all(color: ttd == null ? cs.outline : cs.primary)),
          alignment: Alignment.center,
          child: ttd == null
              ? Row(mainAxisSize: MainAxisSize.min, children: [Icon(Icons.draw_outlined, color: cs.primary), const SizedBox(width: 8), const Text('Ketuk untuk tanda tangan', style: TextStyle(color: Colors.black54))])
              : Padding(padding: const EdgeInsets.all(8), child: Image.memory(base64Decode(ttd.substring(ttd.indexOf(',') + 1)), fit: BoxFit.contain)),
        ),
      ),
      if (ttd != null) Align(alignment: Alignment.centerRight, child: TextButton(onPressed: _kirim ? null : _tandaTangan, child: const Text('Ulangi tanda tangan'))),
      const SizedBox(height: 12),
      FilledButton.icon(
        style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
        onPressed: !_setuju || ttd == null || _kirim ? null : _lanjut,
        icon: _kirim ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.login_rounded),
        label: Text(_kirim ? 'Menyimpan...' : 'Lanjut ke ruang ujian'),
      ),
    ]);
  }
}
