import 'package:flutter/material.dart';

import '../api.dart';
import '../berkas.dart';
import '../penanda.dart' show stafSimpan;
import '../session.dart';
import '../widgets.dart';

String? get _t => Sesi.instance.token;

const _namaJenis = {'UTS': 'UTS', 'UAS': 'UAS', 'UPK': 'UPK', 'LAIN': 'Ujian Lainnya', 'TRYOUT': 'Tryout'};

String _angka(dynamic v) {
  if (v == null) return '–';
  final n = num.tryParse('$v');
  if (n == null) return '–';
  return n == n.roundToDouble() ? n.toInt().toString() : n.toStringAsFixed(1);
}

/// v1.98.0: rekap nilai satu masa ujian (termasuk tryout): per rombel, siswa x mapel, tertinggi, terendah & rata-rata per mapel.
class RekapNilaiMasaScreen extends StatefulWidget {
  const RekapNilaiMasaScreen({super.key, required this.idMasa});
  final String idMasa;

  @override
  State<RekapNilaiMasaScreen> createState() => _RekapNilaiMasaScreenState();
}

class _RekapNilaiMasaScreenState extends State<RekapNilaiMasaScreen> {
  String _rombel = '';
  bool _awal = true;

  @override
  Widget build(BuildContext context) {
    return Muatan<Map<String, dynamic>>(
      muat: () async {
        // v1.113.0: pembukaan pertama dari simpanan Supabase (bila segar); segarkan -> Apps Script
        if (_awal) {
          _awal = false;
          final sb = await stafSimpan(_t, 'waStafMasaRekapNilai', [widget.idMasa]);
          if (sb != null && sb.data is Map) return peta(sb.data);
        }
        return peta(await Api.instance('waStafMasaRekapNilai', [_t, widget.idMasa], const Duration(minutes: 3)));
      },
      bangun: (context, d, segarkan) {
        final ms = peta(d['masa']);
        final rombel = daftar(d['rombel']).map(peta).toList();
        final pilih = rombel.isEmpty ? <String, dynamic>{} : rombel.firstWhere((r) => teks(r['idRombel']) == _rombel, orElse: () => rombel.first);
        return Scaffold(
          appBar: AppBar(title: const Text('Rekap nilai'), actions: [
            IconButton(
              tooltip: 'Cetak PDF',
              icon: const Icon(Icons.print_rounded),
              onPressed: rombel.isEmpty ? null : () => _cetak(context, d, rombel.length > 1 ? null : teks(pilih['idRombel'])),
            ),
          ]),
          body: rombel.isEmpty
              ? const Kosong(pesan: 'Belum ada jadwal atau nilai di masa ujian ini.')
              : ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 32), children: [
                  Text(teks(ms['nama']), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
                  Text('${_namaJenis[teks(ms['jenis'])] ?? teks(ms['jenis'])} · ${teks(ms['dari'])} s.d. ${teks(ms['sampai'])}', style: const TextStyle(fontSize: 12.5)),
                  const SizedBox(height: 8),
                  DropdownButtonFormField<String>(
                    isExpanded: true,
                    initialValue: teks(pilih['idRombel']),
                    decoration: const InputDecoration(labelText: 'Rombel', isDense: true),
                    items: [for (final r in rombel) DropdownMenuItem(value: teks(r['idRombel']), child: Text(teks(r['nama'])))],
                    onChanged: (v) => setState(() => _rombel = v ?? ''),
                  ),
                  const SizedBox(height: 6),
                  const Text('Nilai = hasil terbaik (0–100). R = remedial, S = susulan, – = belum/tidak mengikuti. Ujian tulis: nilai di menu Nilai & Rapor.',
                      style: TextStyle(fontSize: 12)),
                  const SizedBox(height: 8),
                  _Tabel(r: pilih),
                  const SizedBox(height: 12),
                  Wrap(spacing: 8, runSpacing: 8, children: [
                    OutlinedButton.icon(
                      onPressed: () => _cetak(context, d, teks(pilih['idRombel'])),
                      icon: const Icon(Icons.picture_as_pdf_outlined),
                      label: Text('Cetak ${teks(pilih['nama'])}'),
                    ),
                    if (rombel.length > 1)
                      FilledButton.icon(
                        onPressed: () => _cetak(context, d, null),
                        icon: const Icon(Icons.picture_as_pdf_rounded),
                        label: Text('Cetak semua rombel (${rombel.length})'),
                      ),
                  ]),
                ]),
        );
      },
    );
  }

  Future<void> _cetak(BuildContext context, Map<String, dynamic> d, String? idRombel) async {
    final html = htmlRekapNilaiMasa(d, idRombel);
    final ms = peta(d['masa']);
    await htmlKePdf(context,
        nama: 'Rekap_Nilai_${teks(ms['nama']).replaceAll(RegExp(r'[^A-Za-z0-9]+'), '_')}_${tanggalBerkas()}.pdf', args: [_t, dokumenA4(html, _css, lanskap: true)]);
  }
}

class _Tabel extends StatelessWidget {
  const _Tabel({required this.r});
  final Map<String, dynamic> r;

  @override
  Widget build(BuildContext context) {
    final mapel = daftar(r['mapel']).map(peta).toList();
    final siswa = daftar(r['siswa']).map(peta).toList();
    final cs = Theme.of(context).colorScheme;
    TableCell sel(String t, {bool tebal = false, Color? warna, TextAlign al = TextAlign.center}) => TableCell(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
            child: Text(t, textAlign: al, style: TextStyle(fontSize: 12.5, fontWeight: tebal ? FontWeight.w800 : null, color: warna)),
          ),
        );
    final kepala = cs.surfaceContainerHighest;
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Table(
        border: TableBorder.all(color: cs.outlineVariant),
        defaultColumnWidth: const IntrinsicColumnWidth(),
        defaultVerticalAlignment: TableCellVerticalAlignment.middle,
        children: [
          TableRow(decoration: BoxDecoration(color: kepala), children: [
            sel('No', tebal: true),
            sel('Nama siswa', tebal: true, al: TextAlign.left),
            for (final m in mapel) sel('${teks(m['mapel'])}${m['tulis'] == true ? '\n(tulis)' : ''}', tebal: true),
          ]),
          for (var i = 0; i < siswa.length; i++)
            TableRow(children: [
              sel('${i + 1}'),
              sel(teks(siswa[i]['nama']), al: TextAlign.left),
              for (final m in mapel)
                () {
                  final v = peta(siswa[i]['nilai'])[teks(m['id'])];
                  if (v == null) return sel('–', warna: cs.onSurfaceVariant);
                  final n = num.tryParse('${peta(v)['n']}') ?? 0;
                  final kkm = num.tryParse('${m['kkm']}') ?? 0;
                  final t = teks(peta(v)['t']);
                  return sel('${_angka(n)}${t.isEmpty ? '' : ' $t'}', warna: kkm > 0 && n < kkm ? Colors.red.shade700 : null);
                }(),
            ]),
          TableRow(decoration: BoxDecoration(color: kepala), children: [
            sel(''),
            sel('Tertinggi', tebal: true, al: TextAlign.left),
            for (final m in mapel) sel(_angka(m['tertinggi']), tebal: true),
          ]),
          TableRow(decoration: BoxDecoration(color: kepala), children: [
            sel(''),
            sel('Terendah', tebal: true, al: TextAlign.left),
            for (final m in mapel) sel(_angka(m['terendah']), tebal: true),
          ]),
          TableRow(decoration: BoxDecoration(color: kepala), children: [
            sel(''),
            sel('Rata-rata', tebal: true, al: TextAlign.left),
            for (final m in mapel) sel(_angka(m['rata']), tebal: true),
          ]),
        ],
      ),
    );
  }
}

const _css = '.kopisi{text-align:center}.lb{font-size:14pt;font-weight:bold}.kecil{font-size:8pt;color:#333}'
    '.garis{border-top:2px solid #111;border-bottom:.5px solid #111;height:2px;margin:4px 0 8px}'
    'h2{text-align:center;font-size:12.5pt;margin:4px 0 2px}h3{font-size:10.5pt;margin:10px 0 4px}.sub{text-align:center;font-size:9pt;margin:0 0 6px}'
    'table.g{border-collapse:collapse;width:100%}.g th,.g td{border:1px solid #555;padding:3px 4px;font-size:8.5pt;text-align:center}'
    '.g td.nm{text-align:left;white-space:nowrap}.g th{font-weight:bold;background:#eee}.g tr.ring td{font-weight:bold;background:#f3f3f3}'
    '.bawah{color:#b91c1c}.ket{font-size:8pt;color:#444;margin:4px 0}.kaki{font-size:8pt;color:#555;margin-top:8px;text-align:right}'
    '.pisah{page-break-before:always}';

/// HTML rekap (semua rombel bila idRombel null).
String htmlRekapNilaiMasa(Map<String, dynamic> d, String? idRombel) {
  final ms = peta(d['masa']), kop = peta(d['kop']);
  final rombel = daftar(d['rombel']).map(peta).where((r) => idRombel == null || teks(r['idRombel']) == idRombel).toList();
  final b = StringBuffer();
  var pertama = true;
  for (final r in rombel) {
    b.write('<div class="${pertama ? '' : 'pisah'}">');
    pertama = false;
    b.write('<div class="kopisi"><div class="lb">${escHtml(teks(kop['nama'], 'PKBM').toUpperCase())}</div>');
    for (final x in daftar(kop['baris']).map((e) => teks(e))) {
      b.write('<div class="kecil">${escHtml(x)}</div>');
    }
    b.write('</div><div class="garis"></div>');
    b.write('<h2>REKAP NILAI ${escHtml((_namaJenis[teks(ms['jenis'])] ?? teks(ms['jenis'])).toUpperCase())}</h2>');
    b.write('<p class="sub">${escHtml(teks(ms['nama']))} · ${escHtml(teks(ms['dari']))} s.d. ${escHtml(teks(ms['sampai']))} · Rombel ${escHtml(teks(r['nama']))}</p>');
    final mapel = daftar(r['mapel']).map(peta).toList();
    final siswa = daftar(r['siswa']).map(peta).toList();
    b.write('<table class="g"><tr><th style="width:24px">No</th><th>Nama siswa</th>');
    for (final m in mapel) {
      b.write('<th>${escHtml(teks(m['mapel']))}${m['tulis'] == true ? '<br><span class="ket">(tulis)</span>' : ''}</th>');
    }
    b.write('</tr>');
    for (var i = 0; i < siswa.length; i++) {
      b.write('<tr><td>${i + 1}</td><td class="nm">${escHtml(teks(siswa[i]['nama']))}</td>');
      for (final m in mapel) {
        final v = peta(siswa[i]['nilai'])[teks(m['id'])];
        if (v == null) {
          b.write('<td>–</td>');
          continue;
        }
        final n = num.tryParse('${peta(v)['n']}') ?? 0, kkm = num.tryParse('${m['kkm']}') ?? 0, t = teks(peta(v)['t']);
        b.write('<td class="${kkm > 0 && n < kkm ? 'bawah' : ''}">${_angka(n)}${t.isEmpty ? '' : ' $t'}</td>');
      }
      b.write('</tr>');
    }
    b.write('<tr class="ring"><td></td><td class="nm">Tertinggi</td>');
    for (final m in mapel) {
      b.write('<td>${_angka(m['tertinggi'])}</td>');
    }
    b.write('</tr><tr class="ring"><td></td><td class="nm">Terendah</td>');
    for (final m in mapel) {
      b.write('<td>${_angka(m['terendah'])}</td>');
    }
    b.write('</tr><tr class="ring"><td></td><td class="nm">Rata-rata</td>');
    for (final m in mapel) {
      b.write('<td>${_angka(m['rata'])}</td>');
    }
    b.write('</tr></table>');
    b.write('<p class="ket">Nilai = hasil terbaik (0–100). R = remedial, S = susulan, – = belum/tidak mengikuti. Merah = di bawah KKM. '
        'Ujian tulis dinilai di menu Nilai &amp; Rapor.</p>');
    b.write('<p class="kaki">Dicetak ${escHtml(teks(d['dibuat']))} oleh ${escHtml(teks(d['oleh']))}</p></div>');
  }
  return b.toString();
}
