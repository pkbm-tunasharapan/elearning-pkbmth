import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../api.dart';
import '../berkas.dart';
import '../session.dart';
import '../widgets.dart';
import 'umum.dart' show FotoServer;

/// v1.97.0: BUKTI KEHADIRAN HARIAN (staf) - siswa yang absen pada tanggal terpilih beserta selfie, lokasi GPS
/// (buka di peta), perangkat, dan penanda (GPS tidak akurat, satu HP dipakai beberapa siswa, jauh dari unit kecuali
/// Setara Flexi). Tab kedua: rekap pakta integritas ujian. Keduanya bisa dicetak PDF untuk Dinas.

String? get _t => Sesi.instance.token;
String _iso(DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
const _bln = ['Januari', 'Februari', 'Maret', 'April', 'Mei', 'Juni', 'Juli', 'Agustus', 'September', 'Oktober', 'November', 'Desember'];
String _tgl(DateTime d) => '${d.day} ${_bln[d.month - 1]} ${d.year}';
Future<void> _peta(double lat, double lng) => launchUrl(Uri.parse('https://www.google.com/maps/search/?api=1&query=$lat,$lng'), mode: LaunchMode.externalApplication);

class BuktiHarianScreen extends StatefulWidget {
  const BuktiHarianScreen({super.key});

  @override
  State<BuktiHarianScreen> createState() => _BuktiHarianScreenState();
}

class _BuktiHarianScreenState extends State<BuktiHarianScreen> {
  DateTime _tanggal = DateTime.now();
  bool _hanyaTanda = false;

  Future<void> _pilihTgl() async {
    final t = await showDatePicker(context: context, initialDate: _tanggal, firstDate: DateTime(2026, 7, 1), lastDate: DateTime.now().add(const Duration(days: 1)));
    if (t != null) setState(() => _tanggal = t);
  }

  Widget _barTgl() => Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
        child: Row(children: [
          Expanded(child: OutlinedButton.icon(onPressed: _pilihTgl, icon: const Icon(Icons.event_outlined), label: Text(_tgl(_tanggal)))),
          IconButton(tooltip: 'Hari sebelumnya', onPressed: () => setState(() => _tanggal = _tanggal.subtract(const Duration(days: 1))), icon: const Icon(Icons.chevron_left)),
          IconButton(tooltip: 'Hari berikutnya', onPressed: () => setState(() => _tanggal = _tanggal.add(const Duration(days: 1))), icon: const Icon(Icons.chevron_right)),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(title: const Text('Bukti Kehadiran'), bottom: const TabBar(tabs: [Tab(text: 'Absensi harian'), Tab(text: 'Pakta integritas')])),
        body: TabBarView(children: [
          Column(children: [
            _barTgl(),
            Expanded(child: _Absensi(key: ValueKey('a${_iso(_tanggal)}$_hanyaTanda'), tanggal: _iso(_tanggal), hanyaTanda: _hanyaTanda, ubahTanda: (v) => setState(() => _hanyaTanda = v))),
          ]),
          Column(children: [
            _barTgl(),
            Expanded(child: _Pakta(key: ValueKey('p${_iso(_tanggal)}'), tanggal: _iso(_tanggal))),
          ]),
        ]),
      ),
    );
  }
}

// ───────────────────────── absensi harian ─────────────────────────
class _Absensi extends StatelessWidget {
  const _Absensi({super.key, required this.tanggal, required this.hanyaTanda, required this.ubahTanda});
  final String tanggal;
  final bool hanyaTanda;
  final ValueChanged<bool> ubahTanda;

  Future<void> _cetak(BuildContext context, Map<String, dynamic> d, List<Map<String, dynamic>> rows) async {
    final b = StringBuffer('<h2 style="text-align:center;margin:0">BUKTI KEHADIRAN SISWA</h2><p style="text-align:center;margin:2px 0 8px">Tanggal ${escHtml(tanggal)} · '
        '${rows.length} absensi</p><table style="width:100%;border-collapse:collapse;font-size:8.5pt">'
        '<tr>${['No', 'Foto', 'Nama / rombel', 'Mapel / sesi', 'Waktu', 'Lokasi', 'Perangkat', 'Catatan'].map((h) => '<th style="border:1px solid #555;padding:3px">$h</th>').join()}</tr>');
    for (var i = 0; i < rows.length; i++) {
      final x = rows[i];
      final td = (String v) => '<td style="border:1px solid #555;padding:3px;vertical-align:top">$v</td>';
      b.write('<tr>${td('${i + 1}')}'
          '${td(teks(x['thumb']).isEmpty ? '-' : '<img src="data:image/png;base64,${teks(x['thumb'])}" style="width:52px">')}'
          '${td('<b>${escHtml(teks(x['nama']))}</b><br>${escHtml(teks(x['rombel']))}${x['flexi'] == true ? ' · Flexi' : ''}')}'
          '${td('${escHtml(teks(x['mapel']))}<br>${escHtml(teks(x['sesi']))}')}'
          '${td(escHtml(teks(x['waktu']).length > 11 ? teks(x['waktu']).substring(11) : teks(x['waktu'])))}'
          '${td(x['lat'] == null ? '-' : '${(x['lat'] as num).toStringAsFixed(6)}, ${(x['lng'] as num).toStringAsFixed(6)}<br>±${angka(x['akurasi'])} m${x['jarak'] == null ? '' : ' · ${(angka(x['jarak']) / 1000).toStringAsFixed(1)} km'}')}'
          '${td('${escHtml(teks(x['model']))}<br>${escHtml(teks(x['os']))}')}'
          '${td(escHtml(daftar(x['tanda']).map(teks).join('; ')))}</tr>');
    }
    b.write('</table>');
    await htmlKePdf(context, nama: 'Bukti_Kehadiran_$tanggal.pdf', args: [_t, dokumenA4(b.toString(), '', lanskap: true)]);
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Muatan<Map<String, dynamic>>(
      muat: () async => peta(await Api.instance(
          'waStafBuktiHarian',
          [
            _t,
            {'tanggal': tanggal}
          ],
          const Duration(minutes: 2))),
      bangun: (context, d, segarkan) {
        final semua = daftar(d['data']).map(peta).toList();
        final r = peta(d['ringkas']);
        return DaftarDenganCari(
            petunjuk: 'Cari siswa / rombel / mapel',
            isi: (context, q, kolom) {
              final rows = semua.where((x) => (!hanyaTanda || daftar(x['tanda']).isNotEmpty) && cocokCari(x, q)).toList();
              return RefreshIndicator(
                onRefresh: segarkan,
                child: ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 32), children: [
                  if (d['aktif'] != true) Card(child: ListTile(dense: true, leading: const Icon(Icons.info_outline), title: Text('Bukti selfie & GPS berlaku mulai ${teks(d['mulai'])}.'))),
                  Row(children: [
                    Expanded(child: Text('${angka(r['siswa'])} siswa · ${angka(r['absensi'])} absensi · ${angka(r['ditandai'])} ditandai', style: const TextStyle(fontWeight: FontWeight.w600))),
                    if (semua.isNotEmpty) IconButton(tooltip: 'Cetak PDF', onPressed: () => _cetak(context, d, rows), icon: const Icon(Icons.print_outlined)),
                  ]),
                  SwitchListTile(dense: true, contentPadding: EdgeInsets.zero, value: hanyaTanda, onChanged: ubahTanda, title: const Text('Hanya yang ditandai ⚠')),
                  if (semua.isNotEmpty) kolom,
                  if (rows.isEmpty) const Kosong(pesan: 'Belum ada bukti kehadiran pada tanggal ini.', ikon: Icons.how_to_reg_outlined),
                  for (final x in rows)
                    Card(
                      child: ListTile(
                        onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => _Detail(x: x, acuan: peta(d['acuan'])))),
                        leading: ClipRRect(
                          borderRadius: BorderRadius.circular(8),
                          child: teks(x['thumb']).isEmpty
                              ? Container(width: 48, height: 60, color: cs.surfaceContainerHighest, child: const Icon(Icons.person_outline))
                              : Image.memory(base64Decode(teks(x['thumb'])), width: 48, height: 60, fit: BoxFit.cover),
                        ),
                        title: Text(teks(x['nama']), style: const TextStyle(fontWeight: FontWeight.w700)),
                        subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text('${teks(x['rombel'])} · ${teks(x['mapel'])} · ${teks(x['waktu']).length > 11 ? teks(x['waktu']).substring(11, 16) : ''}'),
                          if (daftar(x['tanda']).isNotEmpty) Wrap(spacing: 4, runSpacing: 2, children: [for (final t in daftar(x['tanda']).map(teks)) Lencana('⚠ $t', warna: Colors.orange.shade800)]),
                        ]),
                        trailing: x['flexi'] == true ? const Lencana('Flexi', warna: Colors.teal) : const Icon(Icons.chevron_right),
                      ),
                    ),
                ]),
              );
            });
      },
    );
  }
}

class _Detail extends StatelessWidget {
  const _Detail({required this.x, required this.acuan});
  final Map<String, dynamic> x, acuan;

  @override
  Widget build(BuildContext context) {
    final lat = x['lat'], lng = x['lng'];
    Widget baris(String a, String b) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SizedBox(width: 120, child: Text(a, style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant))),
            Expanded(child: Text(b, style: const TextStyle(fontWeight: FontWeight.w600))),
          ]),
        );
    return Scaffold(
      appBar: AppBar(title: Text(teks(x['nama']))),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        SizedBox(
          height: 360,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: FotoServer(muat: () async => peta(await Api.instance('waStafBuktiFoto', [_t, teks(x['id'])], const Duration(minutes: 1)))),
          ),
        ),
        if (x['fotoUlang'] == true) const Padding(padding: EdgeInsets.only(top: 4), child: Text('Foto selfie yang sama dengan absensi sebelumnya hari ini (< 3 jam).', style: TextStyle(fontSize: 12))),
        const SizedBox(height: 10),
        for (final t in daftar(x['tanda']).map(teks))
          Card(color: Colors.orange.shade50, child: ListTile(dense: true, leading: const Icon(Icons.warning_amber_rounded, color: Colors.orange), title: Text(t))),
        baris('Rombel', '${teks(x['rombel'])}${x['flexi'] == true ? ' · Setara Flexi' : ''}'),
        baris('Mapel / sesi', '${teks(x['mapel'])} · ${teks(x['sesi'])}'),
        baris('Waktu', teks(x['waktu'])),
        baris('Lokasi', lat == null ? '-' : '${(lat as num).toStringAsFixed(6)}, ${(lng as num).toStringAsFixed(6)}'),
        baris('Akurasi GPS', x['akurasi'] == null ? '-' : '± ${angka(x['akurasi'])} m'),
        if (x['jarak'] != null) baris('Jarak ke ${teks(acuan['nama'], 'unit utama')}', '${(angka(x['jarak']) / 1000).toStringAsFixed(2)} km'),
        baris('Perangkat', teks(x['model'], '-')),
        baris('Sistem', teks(x['os'], '-')),
        baris('Versi aplikasi', teks(x['versi'], '-')),
        baris('ID instalasi', teks(x['idInstalasi'], '-')),
        const SizedBox(height: 12),
        if (lat != null) FilledButton.icon(onPressed: () => _peta((lat as num).toDouble(), (lng as num).toDouble()), icon: const Icon(Icons.map_outlined), label: const Text('Buka lokasi di peta')),
      ]),
    );
  }
}

// ───────────────────────── pakta integritas ─────────────────────────
class _Pakta extends StatelessWidget {
  const _Pakta({super.key, required this.tanggal});
  final String tanggal;

  Future<void> _cetak(BuildContext context, Map<String, dynamic> d, List<Map<String, dynamic>> rows) async {
    final kop = peta(d['kop']);
    final b = StringBuffer('<div style="text-align:center"><div style="font-weight:bold;font-size:10pt">${escHtml(teks(kop['yayasan']).toUpperCase())}</div>'
        '<div style="font-weight:bold;font-size:15pt">${escHtml(teks(kop['nama'], 'PKBM').toUpperCase())}</div></div>'
        '<div style="border-top:2px solid #111;border-bottom:.5px solid #111;height:2px;margin:4px 0 8px"></div>'
        '<h3 style="text-align:center;margin:4px 0">REKAP PAKTA INTEGRITAS PESERTA UJIAN</h3><p style="text-align:center;margin:0 0 6px">Tanggal ${escHtml(tanggal)}</p>'
        '<p style="font-size:9pt;text-align:justify;border:1px solid #999;padding:6px"><i>"${escHtml(teks(d['teks']))}"</i></p>'
        '<table style="width:100%;border-collapse:collapse;font-size:9pt">'
        '<tr>${['No', 'Nama', 'Rombel', 'Mata pelajaran', 'Waktu', 'Tanda tangan'].map((h) => '<th style="border:1px solid #555;padding:3px">$h</th>').join()}</tr>');
    for (var i = 0; i < rows.length; i++) {
      final x = rows[i];
      final td = (String v) => '<td style="border:1px solid #555;padding:3px;vertical-align:middle">$v</td>';
      b.write('<tr style="page-break-inside:avoid">${td('${i + 1}')}${td(escHtml(teks(x['nama'])))}${td(escHtml(teks(x['rombel'])))}${td(escHtml(teks(x['mapel'])))}'
          '${td(escHtml(teks(x['waktu'])))}${td(teks(x['ttd']).isEmpty ? '(tersimpan di Drive)' : '<img src="data:image/png;base64,${teks(x['ttd'])}" style="height:38px">')}</tr>');
    }
    b.write('</table>');
    await htmlKePdf(context, nama: 'Pakta_Integritas_$tanggal.pdf', args: [_t, dokumenA4(b.toString(), '')]);
  }

  @override
  Widget build(BuildContext context) {
    return Muatan<Map<String, dynamic>>(
      muat: () async => peta(await Api.instance(
          'waStafPaktaRekap',
          [
            _t,
            {'tanggal': tanggal}
          ],
          const Duration(minutes: 2))),
      bangun: (context, d, segarkan) {
        final rows = daftar(d['data']).map(peta).toList();
        return RefreshIndicator(
          onRefresh: segarkan,
          child: ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 32), children: [
            Row(children: [
              Expanded(child: Text('${rows.length} pakta ditandatangani', style: const TextStyle(fontWeight: FontWeight.w600))),
              if (rows.isNotEmpty) IconButton(tooltip: 'Cetak PDF', onPressed: () => _cetak(context, d, rows), icon: const Icon(Icons.print_outlined)),
            ]),
            if (rows.isEmpty) const Kosong(pesan: 'Belum ada pakta integritas pada tanggal ini.', ikon: Icons.verified_user_outlined),
            for (final x in rows)
              Card(
                child: ListTile(
                  title: Text(teks(x['nama']), style: const TextStyle(fontWeight: FontWeight.w700)),
                  subtitle: Text('${teks(x['rombel'])} · ${teks(x['mapel'])}\n${teks(x['waktu'])}${teks(x['model']).isEmpty ? '' : ' · ${teks(x['model'])}'}'),
                  isThreeLine: true,
                  trailing: teks(x['ttd']).isEmpty
                      ? const Icon(Icons.draw_outlined)
                      : Container(width: 90, height: 44, color: Colors.white, child: Image.memory(base64Decode(teks(x['ttd'])), fit: BoxFit.contain)),
                ),
              ),
          ]),
        );
      },
    );
  }
}
