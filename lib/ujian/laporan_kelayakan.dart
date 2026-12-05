import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;

import '../api.dart';
import '../berkas.dart';
import '../honor/honor.dart' show rp;
import '../session.dart';
import '../widgets.dart';
import 'dispensasi_langsung.dart';

String? get _t => Sesi.instance.token;

String _pct(dynamic v) => v == null ? '–' : '${v is num ? (v == v.roundToDouble() ? v.round() : v) : v}%';

/// v1.93.0: Laporan siswa BELUM LAYAK satu jenis ujian (UTS/UAS Semester 1, UTS/UAS Semester 2, UPK).
/// Tabel rincian penyebab (mapel: ketuntasan & absensi; keuangan: sisa tagihan). Cetak PDF F4 lanskap berkop resmi; juga Excel.
/// v1.100.0: tiga cakupan cetak (global, per unit, per siswa = satu halaman pemberitahuan per siswa) dan sakelar
/// "Rincian keuangan": bila dimatikan, sisa & nama tagihan tidak dicetak, hanya keterangan "belum layak, silakan hubungi
/// bagian keuangan" (cocok untuk pengumuman umum).
class LaporanKelayakanScreen extends StatefulWidget {
  const LaporanKelayakanScreen({super.key, this.ujian = ''});
  final String ujian;

  @override
  State<LaporanKelayakanScreen> createState() => _LaporanKelayakanScreenState();
}

class _LaporanKelayakanScreenState extends State<LaporanKelayakanScreen> {
  late String _ujian = widget.ujian;
  String _mode = 'global';   // global | unit | siswa
  String _unit = '*';        // unit terpilih (mode unit) / penyaring siswa (mode siswa; '*' = semua unit)
  String _siswa = '*';       // id siswa (mode siswa; '*' = semua siswa, satu halaman per siswa)
  bool _rinciKeu = false;    // false = keterangan keuangan saja, tanpa nominal & nama tagihan
  Map<String, dynamic>? _data;

  static const _ketKeu = 'Belum layak dari sisi keuangan. Silakan hubungi bagian keuangan.';

  String get _unitEfektif => _mode == 'global' ? '*' : _unit;

  List<Map<String, dynamic>> _baris(Map<String, dynamic> d) {
    final u = _unitEfektif;
    var r = daftar(d['siswa']).map(peta).where((s) => u == '*' || teks(s['unit']) == u).toList();
    if (_mode == 'siswa' && _siswa != '*') r = r.where((s) => teks(s['id']) == _siswa).toList();
    return r;
  }

  String _namaUnit(Map<String, dynamic> d) {
    final id = _unitEfektif;
    if (id == '*') return 'Semua unit';
    final u = daftar(d['unit']).map(peta).where((x) => teks(x['id']) == id).toList();
    return u.isEmpty ? id : teks(u.first['nama']);
  }

  String _sebab(Map<String, dynamic> s) => [if (s['akademik'] == true) 'Akademik', if (s['keuangan'] == true) 'Keuangan'].join(' & ');

  List<String> _rinciMapel(Map<String, dynamic> s, num syarat) => [
        for (final m in daftar(s['mapel']).map(peta))
          '${teks(m['nama'])}: '
              '${m['okTuntas'] == true ? '' : 'tuntas ${_pct(m['tuntas'])} (${angka(m['done'])}/${angka(m['total'])} item)'}'
              '${m['okTuntas'] != true && m['okAbsen'] != true ? ' · ' : ''}'
              '${m['okAbsen'] == true ? '' : 'absensi ${_pct(m['absen'])}'}',
      ];

  /// Isi keterangan keuangan satu siswa sesuai sakelar "Rincian keuangan".
  String _keuHtml(Map<String, dynamic> s) {
    if (s['keuangan'] != true) return '-';
    if (!_rinciKeu) return escHtml(_ketKeu);
    final tag = daftar(s['tagihan']).map((e) => teks(e)).toList();
    return '<b>${escHtml(rp(s['sisa']))}</b>${tag.isEmpty ? '' : '<br><span class="kecil">${tag.map(escHtml).join('<br>')}</span>'}';
  }

  Future<String> _logo(Map<String, dynamic> kop) async {
    if (teks(kop['logo']).isNotEmpty) return 'data:image/png;base64,${teks(kop['logo'])}';
    try {
      return 'data:image/png;base64,${base64Encode((await rootBundle.load('assets/logo_kop.png')).buffer.asUint8List())}';
    } catch (_) {
      return '';
    }
  }

  String _kopHtml(Map<String, dynamic> kop) {
    final b = StringBuffer('<div class="kopisi">');
    if (teks(kop['yayasan']).isNotEmpty) b.write('<div class="yy">${escHtml(teks(kop['yayasan']).toUpperCase())}</div>');
    b.write('<div class="lb">${escHtml(teks(kop['nama'], 'PKBM').toUpperCase())}</div>');
    for (final x in barisPiramida(daftar(kop['baris']).map((e) => teks(e)))) {
      b.write('<div class="kecil">${escHtml(x)}</div>');
    }
    b.write('</div><div class="garis"></div>');
    return b.toString();
  }

  String _ttdHtml(Map<String, dynamic> kop) =>
      '<table class="ttd"><tr><td></td><td>${escHtml(teks(kop['kota']))}${teks(kop['kota']).isEmpty ? '' : ', '}${escHtml(tanggalIni())}<br>Kepala Sekolah,<br><br><br><br>'
      '${teks(kop['kepala']).isEmpty ? '<b><u>..............................</u></b>' : ttdKs('<b><u>${escHtml(teks(kop['kepala']))}</u></b>')}</td></tr></table>';

  Future<String> _html({required bool excel}) async {
    final d = _data!;
    if (_mode == 'siswa' && !excel) return _htmlPerSiswa(d);
    final kop = peta(d['kop']);
    final rows = _baris(d);
    final global = _unitEfektif == '*';
    final keu = d['keu'] == true;
    final upk = teks(d['ujian']) == 'UPK';
    final syarat = angka(d['syarat'], 80);
    final b = StringBuffer();
    if (!excel) {
      b.write(await watermarkHtml(await _logo(kop), lanskap: true));
      b.write(_kopHtml(kop));
    }
    b.write('<h2>LAPORAN SISWA BELUM LAYAK MENGIKUTI ${escHtml(teks(d['ujianLabel']).toUpperCase())}</h2>');
    b.write('<div class="sub">Tahun Pelajaran ${escHtml(teks(d['periode']))} · ${escHtml(_namaUnit(d))}</div>');
    b.write('<p class="kecil">${escHtml(teks(d['rentang']))} '
        '${upk ? '' : 'Syarat akademik per mapel: ketuntasan sesi & absensi minimal ${_pct(syarat)} (absensi = online + ${_pct(d['tambahTm'])} × persen tatap muka). '}'
        '${keu ? 'Syarat keuangan: tagihan yang sudah jatuh tempo lunas. ' : ''}'
        'Hanya siswa berstatus Belum layak. Dicetak ${escHtml(teks(d['dibuat']))} oleh ${escHtml(teks(d['oleh']))}.</p>');
    // ringkasan per unit (tidak untuk ekspor per siswa)
    if (_mode != 'siswa') {
      final units = daftar(d['unit']).map(peta).where((u) => global || teks(u['id']) == _unitEfektif).toList();
      b.write('<table class="ringkas"><tr><th>Unit</th><th>Siswa dinilai</th><th>Belum layak</th></tr>');
      var tSiswa = 0, tBelum = 0;
      for (final u in units) {
        tSiswa += angka(u['siswa']);
        tBelum += angka(u['belum']);
        b.write('<tr><td>${escHtml(teks(u['nama']))}</td><td class="c">${angka(u['siswa'])}</td><td class="c">${angka(u['belum'])}</td></tr>');
      }
      if (units.length > 1) b.write('<tr class="sub"><td>Jumlah</td><td class="c">$tSiswa</td><td class="c">$tBelum</td></tr>');
      b.write('</table>');
    }
    // tabel rincian
    b.write('<table><tr><th>No</th><th>Nama</th><th>NISN</th><th>Rombel</th>${global ? '<th>Unit</th>' : ''}<th>Belum terpenuhi</th>');
    if (!upk) b.write('<th>Rincian akademik (mapel belum memenuhi)</th>');
    if (keu) b.write('<th>${_rinciKeu ? 'Sisa tagihan' : 'Keuangan'}</th>');
    if (keu) b.write('<th>Permohonan</th>');
    b.write('</tr>');
    var no = 0;
    for (final s in rows) {
      final mapel = _rinciMapel(s, syarat);
      b.write('<tr><td class="c">${++no}</td><td>${escHtml(teks(s['nama']))}</td><td>${escHtml(teks(s['nisn'], '-'))}</td><td>${escHtml(teks(s['rombel']))}</td>'
          '${global ? '<td>${escHtml(teks(s['namaUnit']))}</td>' : ''}<td class="c">${escHtml(_sebab(s))}</td>');
      if (!upk) b.write('<td>${mapel.isEmpty ? '-' : mapel.map(escHtml).join('<br>')}</td>');
      if (keu) {
        b.write('<td>${_keuHtml(s)}</td>');
        b.write('<td>${escHtml(teks(s['permohonan'], '-'))}</td>');
      }
      b.write('</tr>');
    }
    if (rows.isEmpty) b.write('<tr><td colspan="${5 + (global ? 1 : 0) + (upk ? 0 : 1) + (keu ? 2 : 0)}" class="c">Tidak ada siswa yang belum layak.</td></tr>');
    b.write('</table>');
    if (excel) return b.toString();
    b.write(_ttdHtml(kop));
    return dokumenA4(b.toString(), _css, lanskap: true);
  }

  /// Cetak per siswa: satu halaman pemberitahuan (F4 tegak) untuk tiap siswa terpilih.
  Future<String> _htmlPerSiswa(Map<String, dynamic> d) async {
    final kop = peta(d['kop']);
    final rows = _baris(d);
    final upk = teks(d['ujian']) == 'UPK';
    final syarat = angka(d['syarat'], 80);
    final wm = await watermarkHtml(await _logo(kop), tetap: false);
    final b = StringBuffer();
    var i = 0;
    for (final s in rows) {
      final akhir = ++i == rows.length;
      b.write('<div style="position:relative${akhir ? '' : ';page-break-after:always'}">$wm${_kopHtml(kop)}');
      b.write('<h2>PEMBERITAHUAN KELAYAKAN MENGIKUTI ${escHtml(teks(d['ujianLabel']).toUpperCase())}</h2>');
      b.write('<div class="sub">Tahun Pelajaran ${escHtml(teks(d['periode']))}</div>');
      b.write('<table class="id"><tr><td style="width:28%">Nama</td><td>: <b>${escHtml(teks(s['nama']))}</b></td></tr>'
          '<tr><td>NISN</td><td>: ${escHtml(teks(s['nisn'], '-'))}</td></tr>'
          '<tr><td>Rombel / Unit</td><td>: ${escHtml(teks(s['rombel']))}${teks(s['namaUnit']).isEmpty ? '' : ' / ${escHtml(teks(s['namaUnit']))}'}</td></tr></table>');
      b.write('<p class="isi">Berdasarkan pemeriksaan kelayakan per ${escHtml(teks(d['dibuat']))}, peserta didik tersebut <b>BELUM LAYAK</b> mengikuti '
          '${escHtml(teks(d['ujianLabel']))} karena syarat berikut belum terpenuhi:</p><ol class="isi">');
      if (!upk && s['akademik'] == true) {
        final mapel = _rinciMapel(s, syarat);
        b.write('<li><b>Akademik</b> (ketuntasan sesi &amp; absensi minimal ${_pct(syarat)} per mapel)'
            '${mapel.isEmpty ? '' : '<ul>${mapel.map((m) => '<li>${escHtml(m)}</li>').join()}</ul>'}</li>');
      }
      if (s['keuangan'] == true) {
        b.write(_rinciKeu ? '<li><b>Keuangan</b>: sisa tagihan yang sudah jatuh tempo ${_keuHtml(s)}</li>' : '<li><b>Keuangan</b>: ${escHtml(_ketKeu)}</li>');
      }
      b.write('</ol><p class="isi">Mohon segera melengkapi syarat di atas sebelum ujian dimulai. '
          '${teks(s['permohonan']).isEmpty ? '' : 'Status permohonan: ${escHtml(teks(s['permohonan']))}. '}'
          'Untuk keterangan lebih lanjut silakan menghubungi tutor/wali kelas${s['keuangan'] == true ? ' atau bagian keuangan' : ''}.</p>');
      b.write('${_ttdHtml(kop)}</div>');
    }
    if (rows.isEmpty) b.write('<p>Tidak ada siswa yang belum layak.</p>');
    return dokumenA4(b.toString(), '$_css.id td{border:none;font-size:10.5pt;padding:2px 4px}.isi{font-size:10.5pt;line-height:1.5}ol.isi li{margin-bottom:6px}');
  }

  static const _css = '.kopisi{text-align:center}.yy{font-size:10pt;font-weight:bold;letter-spacing:.5pt}.lb{font-size:15pt;font-weight:bold}'
      '.garis{border-top:2px solid #111;border-bottom:.5px solid #111;height:2px;margin:4px 0 8px}'
      'h2{text-align:center;font-size:12pt;margin:6px 0 2px}.sub{text-align:center;margin-bottom:6px}'
      'table{border-collapse:collapse;width:100%;margin-top:6px}th,td{border:1px solid #555;padding:3px 5px;font-size:8.5pt;vertical-align:top}th{font-weight:bold;background:#eee}'
      '.c{text-align:center}.sub td{font-weight:bold}.kecil{font-size:7.5pt;color:#333}table.ringkas{width:45%}'
      'table.ttd{margin-top:16px}table.ttd td{border:none;width:50%;font-size:10pt;text-align:center}';

  Future<void> _unduh(bool excel) async {
    if (_data == null) return kabar(context, 'Tunggu data selesai dimuat.');
    final unit = _unitEfektif == '*' ? 'Semua_Unit' : _namaUnit(_data!).replaceAll(RegExp(r'[^A-Za-z0-9]+'), '_');
    final satu = _mode == 'siswa' && _siswa != '*' ? _baris(_data!) : const <Map<String, dynamic>>[];
    final cakupan = satu.isNotEmpty ? teks(satu.first['nama']).replaceAll(RegExp(r'[^A-Za-z0-9]+'), '_') : (_mode == 'siswa' ? 'PerSiswa_$unit' : unit);
    final nm = 'Belum_Layak_${teks(_data!['ujian'])}_${cakupan}_${tanggalBerkas()}';
    final html = await _html(excel: excel);
    if (!mounted) return;
    if (excel) {
      await bagikanExcel(context, html, '$nm.xls');
    } else {
      await htmlKePdf(context, nama: '$nm.pdf', args: [_t, html]);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Laporan Belum Layak'), actions: [
        IconButton(tooltip: 'Cetak PDF (berkop)', icon: const Icon(Icons.picture_as_pdf_outlined), onPressed: () => _unduh(false)),
        IconButton(tooltip: 'Excel', icon: const Icon(Icons.grid_on_rounded), onPressed: () => _unduh(true)),
      ]),
      body: Muatan<Map<String, dynamic>>(
        key: ValueKey(_ujian),
        muat: () async => peta(await Api.instance('waStafKelayakanLaporan', [_t, {'ujian': _ujian}], const Duration(minutes: 6))),
        bangun: (context, d, segarkan) {
          _data = d;
          final cs = Theme.of(context).colorScheme;
          final keu = d['keu'] == true;
          final pilihan = daftar(d['pilihan']).map(peta).where((o) => keu || teks(o['kode']) != 'UPK').toList();
          final units = daftar(d['unit']).map(peta).toList();
          if (_unit != '*' && !units.any((u) => teks(u['id']) == _unit)) _unit = '*';
          if (_mode == 'unit' && _unit == '*' && units.isNotEmpty) _unit = teks(units.first['id']);
          final semuaUnit = daftar(d['siswa']).map(peta).where((x) => _unit == '*' || teks(x['unit']) == _unit).toList();
          if (_siswa != '*' && !semuaUnit.any((x) => teks(x['id']) == _siswa)) _siswa = '*';
          final rows = _baris(d);
          final syarat = angka(d['syarat'], 80);
          return RefreshIndicator(
            onRefresh: segarkan,
            child: ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 32), children: [
              DropdownButtonFormField<String>(
                key: ValueKey('uj${teks(d['ujian'])}'),
                isExpanded: true,
                initialValue: pilihan.any((o) => teks(o['kode']) == teks(d['ujian'])) ? teks(d['ujian']) : null,
                decoration: const InputDecoration(labelText: 'Jenis ujian', isDense: true),
                items: [for (final o in pilihan) DropdownMenuItem(value: teks(o['kode']), child: Text(teks(o['label'])))],
                onChanged: (v) => setState(() => _ujian = v ?? ''),
              ),
              const SizedBox(height: 10),
              SegmentedButton<String>(
                segments: const [
                  ButtonSegment(value: 'global', label: Text('Global'), icon: Icon(Icons.public_rounded)),
                  ButtonSegment(value: 'unit', label: Text('Per unit'), icon: Icon(Icons.apartment_rounded)),
                  ButtonSegment(value: 'siswa', label: Text('Per siswa'), icon: Icon(Icons.person_rounded)),
                ],
                selected: {_mode},
                onSelectionChanged: (v) => setState(() {
                  _mode = v.first;
                  // pengumuman global: bawaan tanpa rincian keuangan; per unit / per siswa: bawaan dengan rincian
                  _rinciKeu = _mode != 'global';
                  if (_mode == 'unit' && _unit == '*' && units.isNotEmpty) _unit = teks(units.first['id']);
                }),
              ),
              const SizedBox(height: 10),
              if (_mode == 'global')
                Text('Semua unit · ${daftar(d['siswa']).length} siswa belum layak', style: const TextStyle(fontWeight: FontWeight.w600)),
              if (_mode != 'global')
                DropdownButtonFormField<String>(
                  key: ValueKey('un$_mode$_unit${units.length}'),
                  isExpanded: true,
                  initialValue: _unit,
                  decoration: const InputDecoration(labelText: 'Unit', isDense: true),
                  items: [
                    if (_mode == 'siswa' || units.isEmpty) DropdownMenuItem(value: '*', child: Text('Semua unit · ${daftar(d['siswa']).length} belum layak')),
                    for (final u in units)
                      DropdownMenuItem(value: teks(u['id']), child: Text('${teks(u['nama'])} · ${angka(u['belum'])} dari ${angka(u['siswa'])} siswa')),
                  ],
                  onChanged: (v) => setState(() {
                    _unit = v ?? '*';
                    _siswa = '*';
                  }),
                ),
              if (_mode == 'siswa') ...[
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  key: ValueKey('sw$_unit$_siswa${semuaUnit.length}'),
                  isExpanded: true,
                  initialValue: _siswa,
                  decoration: const InputDecoration(labelText: 'Siswa', isDense: true),
                  items: [
                    DropdownMenuItem(value: '*', child: Text('Semua siswa (${semuaUnit.length}) · satu halaman per siswa')),
                    for (final x in semuaUnit) DropdownMenuItem(value: teks(x['id']), child: Text('${teks(x['nama'])} · ${teks(x['rombel'])}', overflow: TextOverflow.ellipsis)),
                  ],
                  onChanged: (v) => setState(() => _siswa = v ?? '*'),
                ),
              ],
              if (d['keu'] == true)
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: _rinciKeu,
                  onChanged: (v) => setState(() => _rinciKeu = v),
                  title: const Text('Rincian keuangan di cetakan'),
                  subtitle: Text(_rinciKeu
                      ? 'Sisa tagihan dan nama tagihan dicetak.'
                      : 'Hanya keterangan: "$_ketKeu"'),
                ),
              const SizedBox(height: 8),
              Text('${teks(d['periode'])}. ${teks(d['rentang'])} Hanya siswa berstatus Belum layak. PDF/Excel mengikuti pilihan di atas${_mode == 'siswa' ? ' (PDF: satu halaman per siswa)' : ''}.',
                  style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant)),
              if (rows.isNotEmpty && bolehDispensasiLangsung())
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: OutlinedButton.icon(
                    onPressed: () async {
                      final ok = await dispensasiLangsung(context, ujian: teks(d['ujian']), label: '${teks(d['ujianLabel'])} · ${_namaUnit(d)}', siswa: [
                        for (final s in rows) {'id': teks(s['id']), 'nama': teks(s['nama']), 'rombel': '${teks(s['rombel'])} · ${teks(s['namaUnit'])}', 'akademik': s['akademik'] == true, 'keuangan': s['keuangan'] == true},
                      ]);
                      if (ok) await segarkan();
                    },
                    icon: const Icon(Icons.verified_user_outlined, size: 18),
                    label: Text('Dispensasi langsung (${rows.length} siswa di daftar ini)'),
                  ),
                ),
              const SizedBox(height: 8),
              if (rows.isEmpty) const Kosong(pesan: 'Tidak ada siswa yang belum layak.', ikon: Icons.verified_outlined),
              for (final s in rows)
                Card(
                  margin: const EdgeInsets.only(top: 8),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Row(children: [
                        Expanded(child: Text(teks(s['nama']), style: const TextStyle(fontWeight: FontWeight.w700))),
                        Lencana(_sebab(s), warna: cs.error),
                      ]),
                      Text('${teks(s['rombel'])} · ${teks(s['namaUnit'])}', style: TextStyle(fontSize: 12.5, color: cs.onSurfaceVariant)),
                      for (final m in _rinciMapel(s, syarat)) Text('• $m', style: const TextStyle(fontSize: 12.5)),
                      if (s['keuangan'] == true) Text('• Sisa tagihan ${rp(s['sisa'])}', style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
                      if (teks(s['permohonan']).isNotEmpty) Text('Permohonan: ${teks(s['permohonan'])}', style: const TextStyle(fontSize: 12)),
                    ]),
                  ),
                ),
            ]),
          );
        },
      ),
    );
  }
}
