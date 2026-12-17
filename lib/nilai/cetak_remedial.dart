import 'package:flutter/material.dart';

import '../api.dart';
import '../berkas.dart';
import '../session.dart';
import 'rencana_remedial.dart' show tglRemedial;

String? get _t => Sesi.instance.token;

String _a(dynamic v) {
  final n = num.tryParse(teks(v));
  if (n == null) return teks(v, '-');
  return n == n.roundToDouble() ? n.toInt().toString() : n.toStringAsFixed(1);
}

/// Satu baris remedial: siswa × kelas (mapel-rombel) beserta rencana & statusnya.
class _Baris {
  _Baris(this.k, this.s, this.r);
  final Map<String, dynamic> k, s;
  final Map<String, dynamic>? r; // rencana lengkap (dari daftar rencana kelas)

  String get mapel => teks(k['mapel']);
  String get rombel => teks(k['rombel']);
  String get nama => teks(s['nama']);
  Map<String, dynamic>? get rs => s['rencana'] == null ? null : peta(s['rencana']);
  bool get selesai => teks(rs?['status']) == 'Dinilai';

  String get status {
    if (rs == null) return s['aju'] is Map ? 'Mengajukan, belum ada rencana' : 'Belum ada rencana';
    return selesai ? 'Sudah dinilai' : 'Sedang remedial';
  }

  String get bentuk {
    if (rs == null) return '-';
    final tugas = teks(rs!['bentuk']) == 'tugas';
    final b = StringBuffer(tugas ? 'Tugas' : 'Ujian tertulis');
    if (teks(rs!['judul']).isNotEmpty) b.write(': ${teks(rs!['judul'])}');
    final r = this.r;
    if (r != null) {
      if (tugas) {
        final jd = peta(r['jadwal']);
        final j = jd[teks(s['unit'])] ?? jd['-'] ?? (jd.values.isEmpty ? null : jd.values.first);
        if (j != null && teks(peta(j)['tanggal']).isNotEmpty) {
          b.write(' · dikumpulkan ${tglRemedial(teks(peta(j)['tanggal']))}${teks(peta(j)['jam']).isEmpty ? '' : ' ${teks(peta(j)['jam'])}'}');
        }
      } else if (teks(r['aksesMulai']).isNotEmpty) {
        b.write(' · ${teks(r['aksesMulai'])} s/d ${teks(r['aksesSelesai'])}');
      }
    }
    return b.toString();
  }
}

/// v1.155.0: cetak daftar siswa remedial satu masa ujian, dikelompokkan per mapel atau per rombel.
/// Data dari Rencana Remedial (siswa di bawah KKM pada kelas dalam wewenang pengguna).
class CetakRemedialScreen extends StatefulWidget {
  const CetakRemedialScreen({super.key, required this.data});
  final Map<String, dynamic> data;

  @override
  State<CetakRemedialScreen> createState() => _CetakRemedialScreenState();
}

class _CetakRemedialScreenState extends State<CetakRemedialScreen> {
  String _grup = 'mapel';
  String _mapel = '';
  String _rombel = '';
  bool _belumSelesai = false;
  bool _perHalaman = true;
  bool _kolomNilai = true;

  List<_Baris> get _semua {
    final out = <_Baris>[];
    for (final k in daftar(widget.data['kelas']).map(peta)) {
      final rc = {for (final r in daftar(k['rencana']).map(peta)) teks(r['id']): r};
      for (final s in daftar(k['siswa']).map(peta)) {
        final id = s['rencana'] == null ? '' : teks(peta(s['rencana'])['id']);
        out.add(_Baris(k, s, rc[id]));
      }
    }
    return out;
  }

  List<_Baris> _saring(List<_Baris> xs) => xs.where((x) => (_mapel.isEmpty || x.mapel == _mapel) && (_rombel.isEmpty || x.rombel == _rombel) && (!_belumSelesai || !x.selesai)).toList();

  String _html(List<_Baris> xs) {
    final l = peta(widget.data['lembaga']), masa = peta(widget.data['masa']);
    final kop = '<div class="kop"><div class="lb">${escHtml(teks(l['nama'], 'PKBM'))}</div><div>NPSN ${escHtml(teks(l['npsn']))} · ${escHtml(teks(l['alamat']))}</div></div>';
    final perMapel = _grup == 'mapel';
    final judul = 'DAFTAR SISWA REMEDIAL ${perMapel ? 'PER MATA PELAJARAN' : 'PER ROMBEL'}';
    final info = '<p class="info">Masa ujian: <b>${escHtml(teks(masa['nama']))}</b> · ${_mapel.isEmpty ? 'semua mapel' : 'mapel ${escHtml(_mapel)}'} · '
        '${_rombel.isEmpty ? 'semua rombel' : 'rombel ${escHtml(_rombel)}'}${_belumSelesai ? ' · hanya yang belum selesai' : ''} · dicetak ${tanggalIni()}</p>';
    final ttd = '<table class="ttd"><tr><td>Mengetahui,<br>Kepala ${escHtml(teks(l['nama'], 'PKBM'))}<br><br><br><br><b><u>${escHtml(teks(l['kepala'], '..............................'))}</u></b></td>'
        '<td>${tanggalIni()}<br>${perMapel ? 'Tutor pengampu' : 'Wali kelas'}<br><br><br><br>(..............................)</td></tr></table>';

    // kelompok
    final grup = <String, List<_Baris>>{};
    for (final x in xs) {
      grup.putIfAbsent(perMapel ? x.mapel : x.rombel, () => []).add(x);
    }
    final kunci = grup.keys.toList()..sort((a, b) => a.compareTo(b));
    final b = StringBuffer('$kop<h2>$judul</h2>$info');

    // ringkasan
    b.write('<h3>Ringkasan</h3><table><thead><tr><th>No</th><th>${perMapel ? 'Mata pelajaran' : 'Rombel'}</th><th>Siswa remedial</th><th>Belum ada rencana</th>'
        '<th>Sedang remedial</th><th>Sudah dinilai</th></tr></thead><tbody>');
    var i = 0, tS = 0, tB = 0, tA = 0, tD = 0;
    for (final k in kunci) {
      final g = grup[k]!;
      final s = g.map((x) => perMapel ? '${x.rombel}|${x.nama}' : x.nama).toSet().length;
      final bl = g.where((x) => x.rs == null).length, ak = g.where((x) => x.rs != null && !x.selesai).length, dn = g.where((x) => x.selesai).length;
      i++;
      tS += s;
      tB += bl;
      tA += ak;
      tD += dn;
      b.write('<tr><td class="c">$i</td><td>${escHtml(k)}</td><td class="c">$s</td><td class="c">$bl</td><td class="c">$ak</td><td class="c">$dn</td></tr>');
    }
    b.write(
        '<tr class="sub"><td colspan="2">Jumlah${perMapel ? ' (siswa dihitung per mapel)' : ''}</td><td class="c">$tS</td><td class="c">$tB</td><td class="c">$tA</td><td class="c">$tD</td></tr></tbody></table>');
    b.write('<p class="info">Siswa remedial = nilai terbaik di bawah KKM pada masa ujian ini. Siswa yang nilai remedialnya sudah mencapai KKM tidak lagi tercantum.</p>');
    if (!_perHalaman) b.write(ttd);

    // rincian per kelompok
    var n = 0;
    for (final k in kunci) {
      n++;
      final g = grup[k]!
        ..sort((a, c) {
          final p = perMapel ? a.rombel.compareTo(c.rombel) : a.nama.compareTo(c.nama);
          if (p != 0) return p;
          return perMapel ? a.nama.compareTo(c.nama) : a.mapel.compareTo(c.mapel);
        });
      final siswaN = g.map((x) => perMapel ? '${x.rombel}|${x.nama}' : x.nama).toSet().length;
      if (_perHalaman) {
        b.write('<div class="hal">$kop<h2>$judul</h2>$info');
      }
      b.write('<h3>${_perHalaman ? '' : '$n. '}${perMapel ? 'Mata pelajaran' : 'Rombel'}: ${escHtml(k)} <span class="ket">· $siswaN siswa</span></h3>');
      final kolNilai = _kolomNilai ? '<th class="isi">Nilai remedial</th><th class="isi">Paraf</th>' : '';
      if (perMapel) {
        b.write('<table><thead><tr><th>No</th><th>Nama siswa</th><th>Rombel</th><th>Nilai</th><th>KKM</th><th>Bentuk remedial &amp; jadwal</th><th>Status</th>$kolNilai</tr></thead><tbody>');
        for (var j = 0; j < g.length; j++) {
          final x = g[j];
          b.write('<tr><td class="c">${j + 1}</td><td>${escHtml(x.nama)}${teks(x.s['namaUnit']).isEmpty ? '' : '<br><span class="ket">Unit ${escHtml(teks(x.s['namaUnit']))}</span>'}</td>'
              '<td>${escHtml(x.rombel)}</td><td class="c bawah">${_a(x.s['nilai'])}${teks(x.s['tanda']).isEmpty ? '' : ' ${escHtml(teks(x.s['tanda']))}'}</td>'
              '<td class="c">${_a(x.k['kkm'])}</td><td class="kecil">${escHtml(x.bentuk)}</td><td class="kecil">${escHtml(x.status)}</td>${_kolomNilai ? '<td></td><td></td>' : ''}</tr>');
        }
      } else {
        b.write('<table><thead><tr><th>No</th><th>Nama siswa</th><th>Mata pelajaran</th><th>Nilai</th><th>KKM</th><th>Bentuk remedial &amp; jadwal</th><th>Status</th>$kolNilai</tr></thead><tbody>');
        var no = 0;
        String? lalu;
        for (final x in g) {
          final baru = x.nama != lalu;
          if (baru) no++;
          lalu = x.nama;
          b.write('<tr class="${baru ? 'awal' : ''}"><td class="c">${baru ? '$no' : ''}</td><td>${baru ? '<b>${escHtml(x.nama)}</b>' : ''}</td><td>${escHtml(x.mapel)}</td>'
              '<td class="c bawah">${_a(x.s['nilai'])}${teks(x.s['tanda']).isEmpty ? '' : ' ${escHtml(teks(x.s['tanda']))}'}</td><td class="c">${_a(x.k['kkm'])}</td>'
              '<td class="kecil">${escHtml(x.bentuk)}</td><td class="kecil">${escHtml(x.status)}</td>${_kolomNilai ? '<td></td><td></td>' : ''}</tr>');
        }
      }
      b.write('</tbody></table>');
      if (_perHalaman) b.write('$ttd</div>');
    }
    const css = 'h2{text-align:center;font-size:13pt;margin:4px 0 4px}h3{font-size:10.5pt;margin:12px 0 4px;page-break-after:avoid}.ket{font-weight:normal;font-size:8.5pt;color:#444}'
        'table{border-collapse:collapse;width:100%}th,td{border:1px solid #555;padding:3px 5px;font-size:9pt}th{font-weight:bold;background:#eee}tr{page-break-inside:avoid}'
        'thead{display:table-header-group}.c{text-align:center;white-space:nowrap}.bawah{color:#b71c1c;font-weight:bold}.kecil{font-size:8.5pt}.isi{width:13%}'
        '.sub td{font-weight:bold;background:#f5f5f5}tr.awal td{border-top:1.5px solid #222}'
        '.kop{text-align:center;border-bottom:2px solid #333;padding-bottom:6px;margin-bottom:8px}.lb{font-size:14pt;font-weight:bold}.info{font-size:9pt;margin:2px 0 8px}'
        '.ttd{width:100%;margin-top:22px}.ttd td{border:none;text-align:center;vertical-align:top;font-size:10pt}.hal{page-break-before:always}';
    return dokumenA4(b.toString(), css);
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final semua = _semua;
    final mapel = semua.map((x) => x.mapel).toSet().toList()..sort();
    final rombel = semua.map((x) => x.rombel).toSet().toList()..sort();
    final xs = _saring(semua);
    final siswa = xs.map((x) => '${x.rombel}|${x.nama}').toSet().length;
    return Scaffold(
      appBar: AppBar(title: const Text('Cetak daftar remedial')),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 32), children: [
        Text('Masa ujian: ${teks(peta(widget.data['masa'])['nama'])}', style: const TextStyle(fontWeight: FontWeight.w700)),
        const SizedBox(height: 10),
        SegmentedButton<String>(
          showSelectedIcon: false,
          segments: const [
            ButtonSegment(value: 'mapel', label: Text('Per mapel'), icon: Icon(Icons.menu_book_outlined)),
            ButtonSegment(value: 'rombel', label: Text('Per rombel'), icon: Icon(Icons.groups_outlined)),
          ],
          selected: {_grup},
          onSelectionChanged: (v) => setState(() => _grup = v.first),
        ),
        const SizedBox(height: 10),
        DropdownButtonFormField<String>(
          isExpanded: true,
          initialValue: _mapel,
          decoration: const InputDecoration(labelText: 'Mata pelajaran', isDense: true),
          items: [
            const DropdownMenuItem(value: '', child: Text('Semua mapel')),
            for (final m in mapel) DropdownMenuItem(value: m, child: Text(m, overflow: TextOverflow.ellipsis)),
          ],
          onChanged: (v) => setState(() => _mapel = v ?? ''),
        ),
        const SizedBox(height: 10),
        DropdownButtonFormField<String>(
          isExpanded: true,
          initialValue: _rombel,
          decoration: const InputDecoration(labelText: 'Rombel', isDense: true),
          items: [
            const DropdownMenuItem(value: '', child: Text('Semua rombel')),
            for (final r in rombel) DropdownMenuItem(value: r, child: Text(r, overflow: TextOverflow.ellipsis)),
          ],
          onChanged: (v) => setState(() => _rombel = v ?? ''),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          value: _belumSelesai,
          onChanged: (v) => setState(() => _belumSelesai = v),
          title: const Text('Hanya yang belum selesai'),
          subtitle: const Text('Sembunyikan siswa yang remedialnya sudah dinilai'),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          value: _perHalaman,
          onChanged: (v) => setState(() => _perHalaman = v),
          title: Text(_grup == 'mapel' ? 'Satu halaman per mapel' : 'Satu halaman per rombel'),
          subtitle: Text(_grup == 'mapel' ? 'Untuk dibagikan ke tutor pengampu' : 'Untuk wali kelas / ditempel di kelas'),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          value: _kolomNilai,
          onChanged: (v) => setState(() => _kolomNilai = v),
          title: const Text('Kolom kosong "Nilai remedial" & "Paraf"'),
          subtitle: const Text('Untuk diisi tangan saat remedial'),
        ),
        const SizedBox(height: 8),
        Card(
          color: cs.primaryContainer,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Text(xs.isEmpty
                ? 'Tidak ada siswa remedial sesuai pilihan.'
                : '$siswa siswa · ${xs.length} remedial (siswa × mapel) · ${xs.where((x) => x.rs == null).length} belum ada rencana · ${xs.where((x) => x.selesai).length} sudah dinilai'),
          ),
        ),
        const SizedBox(height: 8),
        FilledButton.icon(
          onPressed: xs.isEmpty
              ? null
              : () => htmlKePdf(context,
                  nama: 'Remedial_${_grup == 'mapel' ? 'per_mapel' : 'per_rombel'}_${teks(peta(widget.data['masa'])['nama']).replaceAll(RegExp(r'[^A-Za-z0-9]+'), '_')}.pdf', args: [_t, _html(xs)]),
          icon: const Icon(Icons.print_outlined),
          label: const Text('Cetak PDF'),
        ),
      ]),
    );
  }
}
