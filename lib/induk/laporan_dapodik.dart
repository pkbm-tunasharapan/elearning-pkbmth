import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../api.dart';
import '../berkas.dart';
import '../session.dart';
import '../widgets.dart';
import 'kiriman_dapodik.dart';

String? get _t => Sesi.instance.token;

/// v1.98.1: laporan Data Induk vs Dapodik (baca saja). Dapodik = acuan; laporan dipakai untuk memperbaiki data di Dapodik.
class LaporanDapodikScreen extends StatefulWidget {
  const LaporanDapodikScreen({super.key});

  @override
  State<LaporanDapodikScreen> createState() => _LaporanDapodikScreenState();
}

class _LaporanDapodikScreenState extends State<LaporanDapodikScreen> {
  Map<String, dynamic>? _d;
  String _cari = '';

  Future<void> _pilih() async {
    final r = await FilePicker.platform.pickFiles(type: FileType.custom, allowedExtensions: const ['xlsx'], withData: true);
    if (r == null || r.files.isEmpty || !mounted) return;
    final f = r.files.first;
    final Uint8List b = f.bytes ?? (f.path != null ? await File(f.path!).readAsBytes() : Uint8List(0));
    if (!mounted) return;
    if (b.isEmpty) {
      kabar(context, 'File tidak bisa dibaca.', galat: true);
      return;
    }
    await _bandingkan(base64Encode(b), f.name);
  }

  /// [b64] null = kiriman terakhir dari komputer Dapodik.
  Future<void> _bandingkan(String? b64, String nama) async {
    final h = await jalankan(context, () async => peta(await Api.instance('waAdminDapodikLaporan', [_t, b64, nama], const Duration(minutes: 5))),
        teksProses: 'Membandingkan Data Induk dengan Dapodik...');
    if (!h.ok || !mounted) return;
    setState(() => _d = h.data);
  }

  Future<void> _unduh() async {
    final x = peta(_d?['xlsx']);
    if (teks(x['b64']).isEmpty) return;
    await bagikanXlsx(context, base64Decode(teks(x['b64'])), teks(x['nama'], 'Laporan_Dapodik.xlsx'));
  }

  Future<void> _pdf() async {
    final d = _d;
    if (d == null) return;
    await htmlKePdf(context, nama: 'Laporan_DataInduk_vs_Dapodik_${tanggalBerkas()}.pdf', args: [_t, dokumenA4(_html(d), _css, lanskap: true)]);
  }

  bool _cocok(Map<String, dynamic> x) => _cari.isEmpty || teks(x['nama']).toLowerCase().contains(_cari) || teks(x['nisn']).contains(_cari) || teks(x['nik']).contains(_cari);

  @override
  Widget build(BuildContext context) {
    final d = _d;
    final cs = Theme.of(context).colorScheme;
    if (d == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Data Induk vs Dapodik')),
        body: ListView(padding: const EdgeInsets.all(16), children: [
          Card(
            color: cs.primaryContainer,
            child: const Padding(
              padding: EdgeInsets.all(14),
              child: Text('Laporan ini hanya membaca, tidak mengubah data apa pun. Dapodik dipakai sebagai acuan.\n\n'
                  'Pakai kiriman dari komputer Dapodik, atau unduh "Daftar Peserta Didik" (.xlsx) dari Dapodik lalu pilih file itu. Hasilnya:\n'
                  'A. Ada di Data Induk tetapi belum ada di Dapodik\n'
                  'B. Ada di Dapodik tetapi tidak ada di Data Induk\n'
                  'C. Ada di keduanya tetapi datanya berbeda (nama, NISN, NIK, tanggal lahir, rombel, dll.)'),
            ),
          ),
          const SizedBox(height: 8),
          KartuKirimanDapodik(onPakai: () => _bandingkan(null, '')),
          const SizedBox(height: 4),
          OutlinedButton.icon(onPressed: _pilih, icon: const Icon(Icons.upload_file_rounded), label: const Text('Pilih file Dapodik (.xlsx)')),
        ]),
      );
    }
    final rk = peta(d['ringkas']);
    final a = daftar(d['hanyaInduk']).map(peta).where(_cocok).toList();
    final b = daftar(d['hanyaDapodik']).map(peta).where(_cocok).toList();
    final c = daftar(d['berbeda']).map(peta).where(_cocok).toList();
    Widget angkaK(String label, dynamic n, Color w) => Card(
          margin: EdgeInsets.zero,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
              Text('${n ?? 0}', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 20, color: w)),
              Text(label, style: const TextStyle(fontSize: 12)),
            ]),
          ),
        );
    return DefaultTabController(
      length: 3,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Data Induk vs Dapodik'),
          actions: [
            IconButton(tooltip: 'Unduh Excel', onPressed: _unduh, icon: const Icon(Icons.table_view_rounded)),
            IconButton(tooltip: 'Cetak PDF', onPressed: _pdf, icon: const Icon(Icons.picture_as_pdf_outlined)),
            IconButton(tooltip: 'Kembali ke pilihan sumber data', onPressed: () => setState(() => _d = null), icon: const Icon(Icons.swap_horiz_rounded)),
          ],
          bottom: TabBar(isScrollable: true, tabs: [
            Tab(text: 'A. Belum di Dapodik (${rk['hanyaInduk'] ?? 0})'),
            Tab(text: 'B. Hanya di Dapodik (${rk['hanyaDapodik'] ?? 0})'),
            Tab(text: 'C. Berbeda (${rk['berbeda'] ?? 0})'),
          ]),
        ),
        body: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
            child: Wrap(spacing: 8, runSpacing: 8, children: [
              angkaK('di Dapodik', rk['dapodik'], cs.primary),
              angkaK('aktif di Data Induk', rk['induk'], cs.primary),
              angkaK('sudah sama', rk['sama'], Colors.green.shade700),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 4),
            child: TextField(
              decoration: const InputDecoration(prefixIcon: Icon(Icons.search_rounded), hintText: 'Cari nama / NIK / NISN', isDense: true),
              onChanged: (v) => setState(() => _cari = v.trim().toLowerCase()),
            ),
          ),
          Expanded(
            child: TabBarView(children: [
              _tabelA(a),
              _daftar(b, (x) => '${teks(x['rombel'], '-')} · NIK ${teks(x['nik'], '-')} · NISN ${teks(x['nisn'], '-')} · lahir ${teks(x['tgl'], '-')}',
                  'Semua peserta didik Dapodik ada di Data Induk.'),
              c.isEmpty
                  ? const Kosong(pesan: 'Tidak ada perbedaan data.')
                  : ListView(padding: const EdgeInsets.fromLTRB(12, 4, 12, 24), children: [
                      for (final x in c)
                        Card(
                          margin: const EdgeInsets.symmetric(vertical: 3),
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Text('${teks(x['nama'])} · ${teks(x['rombel'], '-')}', style: const TextStyle(fontWeight: FontWeight.w700)),
                              for (final u in daftar(x['beda']).map(peta))
                                Padding(
                                  padding: const EdgeInsets.only(top: 3),
                                  child: Text('${teks(u['label'])}: Data Induk "${teks(u['induk'], '(kosong)')}" · Dapodik "${teks(u['dapodik'], '(kosong)')}"',
                                      style: const TextStyle(fontSize: 12.5)),
                                ),
                              if (x['nonaktif'] == true)
                                const Padding(padding: EdgeInsets.only(top: 3), child: Text('Status: nonaktif di Data Induk, masih terdaftar di Dapodik', style: TextStyle(fontSize: 12.5))),
                            ]),
                          ),
                        ),
                    ]),
            ]),
          ),
        ]),
      ),
    );
  }

  /// Tabel A: No | Nama | NIK | NISN | Rombel | Alamat
  Widget _tabelA(List<Map<String, dynamic>> l) {
    if (l.isEmpty) return const Kosong(pesan: 'Semua warga belajar aktif di Data Induk sudah ada di Dapodik.');
    final cs = Theme.of(context).colorScheme;
    TableCell sel(String t, {bool tebal = false}) => TableCell(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
            child: Text(t, style: TextStyle(fontSize: 12.5, fontWeight: tebal ? FontWeight.w800 : null)),
          ),
        );
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 24),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Table(
          border: TableBorder.all(color: cs.outlineVariant),
          defaultColumnWidth: const IntrinsicColumnWidth(),
          columnWidths: const {5: FixedColumnWidth(260)},
          children: [
            TableRow(decoration: BoxDecoration(color: cs.surfaceContainerHighest), children: [
              for (final h in ['No', 'Nama', 'NIK', 'NISN', 'Rombel', 'Alamat']) sel(h, tebal: true),
            ]),
            for (var i = 0; i < l.length; i++)
              TableRow(children: [
                sel('${i + 1}'),
                sel(teks(l[i]['nama'])),
                sel(teks(l[i]['nik'], '-')),
                sel(teks(l[i]['nisn'], '-')),
                sel(teks(l[i]['rombel'], '-')),
                sel(teks(l[i]['alamat'], '-')),
              ]),
          ],
        ),
      ),
    );
  }

  Widget _daftar(List<Map<String, dynamic>> l, String Function(Map<String, dynamic>) sub, String kosong) {
    if (l.isEmpty) return Kosong(pesan: kosong);
    return ListView(padding: const EdgeInsets.fromLTRB(12, 4, 12, 24), children: [
      for (var i = 0; i < l.length; i++)
        Card(
          margin: const EdgeInsets.symmetric(vertical: 3),
          child: ListTile(dense: true, leading: Text('${i + 1}'), title: Text(teks(l[i]['nama'])), subtitle: Text(sub(l[i]))),
        ),
    ]);
  }
}

const _css = 'h2{text-align:center;font-size:13pt;margin:2px 0}h3{font-size:10.5pt;margin:12px 0 4px}.sub{text-align:center;font-size:9pt;margin:0 0 8px}'
    'table{border-collapse:collapse;width:100%}th,td{border:1px solid #555;padding:3px 4px;font-size:8.5pt;vertical-align:top}'
    '.ket{font-size:8pt;color:#444}';

String _html(Map<String, dynamic> d) {
  final rk = peta(d['ringkas']);
  final b = StringBuffer('<h2>LAPORAN DATA INDUK vs DAPODIK</h2>')
    ..write('<p class="sub">File: ${escHtml(teks(d['namaFile'], '-'))} · dibuat ${escHtml(teks(d['dibuat']))} oleh ${escHtml(teks(d['oleh']))}</p>')
    ..write('<table><tr><th>Di Dapodik</th><th>Aktif di Data Induk</th><th>Sudah sama</th><th>A. Belum di Dapodik</th><th>B. Hanya di Dapodik</th><th>C. Berbeda</th></tr>'
        '<tr><td>${rk['dapodik']}</td><td>${rk['induk']}</td><td>${rk['sama']}</td><td>${rk['hanyaInduk']}</td><td>${rk['hanyaDapodik']}</td><td>${rk['berbeda']}</td></tr></table>')
    ..write('<p class="ket">Dapodik adalah acuan. Gunakan daftar di bawah untuk memeriksa dan memperbaiki data di Dapodik.</p>');
  final a = daftar(d['hanyaInduk']).map(peta).toList();
  b.write('<h3>A. Ada di Data Induk, belum ada di Dapodik (${a.length})</h3>'
      '<table><tr><th style="width:24px">No</th><th>Nama</th><th>NIK</th><th>NISN</th><th>Rombel</th><th>Alamat</th><th style="width:110px">Tindak lanjut</th></tr>');
  for (var i = 0; i < a.length; i++) {
    final x = a[i];
    b.write('<tr><td>${i + 1}</td><td>${escHtml(teks(x['nama']))}</td><td>${escHtml(teks(x['nik'], '-'))}</td><td>${escHtml(teks(x['nisn'], '-'))}</td>'
        '<td>${escHtml(teks(x['rombel'], '-'))}</td><td>${escHtml(teks(x['alamat'], '-'))}</td><td></td></tr>');
  }
  b.write('</table>');
  final bb = daftar(d['hanyaDapodik']).map(peta).toList();
  b.write('<h3>B. Ada di Dapodik, tidak ada di Data Induk (${bb.length})</h3>'
      '<table><tr><th style="width:24px">No</th><th>Nama</th><th>NIK</th><th>NISN</th><th>Tgl lahir</th><th>JK</th><th>Rombel Dapodik</th><th style="width:110px">Tindak lanjut</th></tr>');
  for (var i = 0; i < bb.length; i++) {
    final x = bb[i];
    b.write('<tr><td>${i + 1}</td><td>${escHtml(teks(x['nama']))}</td><td>${escHtml(teks(x['nik'], '-'))}</td><td>${escHtml(teks(x['nisn'], '-'))}</td>'
        '<td>${escHtml(teks(x['tgl']))}</td><td>${escHtml(teks(x['jk']))}</td><td>${escHtml(teks(x['rombel'], '-'))}</td><td></td></tr>');
  }
  b.write('</table>');
  final c = daftar(d['berbeda']).map(peta).toList();
  b.write('<h3>C. Ada di keduanya, data berbeda (${c.length})</h3><table><tr><th style="width:24px">No</th><th>Nama (Data Induk)</th><th>Rombel</th><th>Kolom</th><th>Data Induk</th><th>Dapodik</th><th style="width:110px">Tindak lanjut</th></tr>');
  for (var i = 0; i < c.length; i++) {
    final x = c[i];
    final baris = [
      ...daftar(x['beda']).map(peta).map((u) => [teks(u['label']), teks(u['induk']), teks(u['dapodik'])]),
      if (x['nonaktif'] == true) ['Status', 'Nonaktif', 'Masih terdaftar'],
    ];
    for (var j = 0; j < baris.length; j++) {
      final awal = j == 0
          ? '<td rowspan="${baris.length}">${i + 1}</td><td rowspan="${baris.length}">${escHtml(teks(x['nama']))}</td><td rowspan="${baris.length}">${escHtml(teks(x['rombel']))}</td>'
          : '';
      final akhir = j == 0 ? '<td rowspan="${baris.length}"></td>' : '';
      b.write('<tr>$awal<td>${escHtml(baris[j][0])}</td><td>${escHtml(baris[j][1])}</td><td>${escHtml(baris[j][2])}</td>$akhir</tr>');
    }
  }
  b.write('</table>');
  return b.toString();
}
