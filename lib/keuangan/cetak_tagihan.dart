import 'package:flutter/material.dart';

import '../absensi/umum.dart';
import '../api.dart';
import '../berkas.dart';
import '../honor/honor.dart' show rp;
import '../session.dart';
import '../widgets.dart';

String? get _t => Sesi.instance.token;

num _n(dynamic v) => v is num ? v : num.tryParse('$v') ?? 0;

/// v1.154.0: cetak tagihan warga belajar gabungan, dikelompokkan per siswa atau per tagihan (dengan rincian nama siswa).
class CetakTagihanScreen extends StatefulWidget {
  const CetakTagihanScreen({super.key});

  @override
  State<CetakTagihanScreen> createState() => _CetakTagihanScreenState();
}

class _CetakTagihanScreenState extends State<CetakTagihanScreen> {
  String _grup = 'siswa';
  String _status = 'belum';
  String _rombel = '';
  bool _perHalaman = false;
  final Set<String> _tagPilih = {}; // kosong = semua tagihan aktif

  static const _labelStatus = {'belum': 'Belum lunas', 'lunas': 'Lunas', 'semua': 'Semua'};

  List<Map<String, dynamic>> _saring(Map<String, dynamic> d) {
    final aktif = {for (final t in daftar(d['tagihan']).map(peta)) teks(t['id']): t['aktif'] == true};
    return daftar(d['baris']).map(peta).where((x) {
      final id = teks(x['idTagihan']);
      if (_tagPilih.isEmpty ? aktif[id] != true : !_tagPilih.contains(id)) return false;
      if (_rombel.isNotEmpty && teks(x['idRombel']) != _rombel) return false;
      final lunas = teks(x['status']) == 'Lunas';
      if (_status == 'belum' && lunas) return false;
      if (_status == 'lunas' && !lunas) return false;
      return true;
    }).toList();
  }

  String _html(Map<String, dynamic> d, List<Map<String, dynamic>> rows) {
    final l = peta(d['lembaga']);
    final kop = '<div class="kop"><div class="lb">${escHtml(teks(l['nama'], 'PKBM'))}</div><div>NPSN ${escHtml(teks(l['npsn']))} · ${escHtml(teks(l['alamat']))}</div></div>';
    final namaRombel = _rombel.isEmpty ? 'Semua rombel' : teks(daftar(d['rombel']).map(peta).firstWhere((r) => teks(r['id']) == _rombel, orElse: () => const {})['nama'], _rombel);
    final info = '<p class="info">Status: ${escHtml(_labelStatus[_status])} · Rombel: ${escHtml(namaRombel)} · '
        'Tagihan: ${_tagPilih.isEmpty ? 'semua tagihan aktif' : '${_tagPilih.length} tagihan terpilih'} · dicetak ${tanggalIni()}</p>';
    String sel(num v) => '<td class="r">${rp(v)}</td>';
    String total(String label, int span, Iterable<Map<String, dynamic>> xs) {
      num tg = 0, db = 0, kr = 0, ss = 0;
      for (final x in xs) {
        tg += _n(x['tagihan']);
        db += _n(x['dibayar']);
        kr += _n(x['keringanan']);
        ss += _n(x['sisa']);
      }
      return '<tr class="sub"><td colspan="$span">${escHtml(label)}</td>${sel(tg)}${sel(db)}${sel(kr)}${sel(ss)}<td></td></tr>';
    }

    final b = StringBuffer();
    if (_grup == 'siswa') {
      final grup = <String, List<Map<String, dynamic>>>{};
      for (final x in rows) {
        grup.putIfAbsent(teks(x['idWb']), () => []).add(x);
      }
      final kunci = grup.keys.toList()
        ..sort((a, c) {
          final x = grup[a]!.first, y = grup[c]!.first;
          final r = teks(x['namaRombel']).compareTo(teks(y['namaRombel']));
          return r != 0 ? r : teks(x['nama']).compareTo(teks(y['nama']));
        });
      if (!_perHalaman) b.write('$kop<h2>REKAP TAGIHAN PER SISWA</h2>$info');
      var i = 0;
      for (final k in kunci) {
        final xs = grup[k]!..sort((a, c) => teks(a['jatuhTempo']).compareTo(teks(c['jatuhTempo'])));
        final w = xs.first;
        i++;
        if (_perHalaman) {
          b.write('<div class="${i > 1 ? 'hal' : ''}">$kop<h2>TAGIHAN WARGA BELAJAR</h2>'
              '<table class="ring"><tr><td>Nama</td><td>: <b>${escHtml(teks(w['nama']))}</b></td></tr><tr><td>Rombel</td><td>: ${escHtml(teks(w['namaRombel']))}</td></tr>'
              '<tr><td>NISN</td><td>: ${escHtml(teks(w['nisn'], '-'))}</td></tr><tr><td>Tanggal</td><td>: ${tanggalIni()}</td></tr></table>');
        } else {
          b.write('<h3>$i. ${escHtml(teks(w['nama']))} <span class="ket">· ${escHtml(teks(w['namaRombel']))} · NISN ${escHtml(teks(w['nisn'], '-'))}</span></h3>');
        }
        b.write('<table><thead><tr><th>No</th><th>Nama tagihan</th><th>Jatuh tempo</th><th>Tagihan</th><th>Dibayar</th><th>Keringanan</th><th>Sisa</th><th>Status</th></tr></thead><tbody>');
        var j = 0;
        for (final x in xs) {
          j++;
          b.write('<tr><td class="c">$j</td><td>${escHtml(teks(x['namaTagihan']))}</td><td class="c">${teks(x['jatuhTempo']).isEmpty ? '-' : escHtml(tglIndo(teks(x['jatuhTempo'])))}</td>'
              '${sel(_n(x['tagihan']))}${sel(_n(x['dibayar']))}${sel(_n(x['keringanan']))}${sel(_n(x['sisa']))}<td>${escHtml(teks(x['status']))}</td></tr>');
        }
        b.write('${total('Jumlah', 3, xs)}</tbody></table>');
        if (_perHalaman) {
          b.write('<p class="info">Mohon pembayaran dilunasi sebelum jatuh tempo. Abaikan bila sudah membayar.</p>'
              '<table class="ttd"><tr><td></td><td>${tanggalIni()}<br>Bendahara<br><br><br><br>(..............................)</td></tr></table></div>');
        }
      }
      if (!_perHalaman && kunci.isNotEmpty) b.write('<table class="akhir">${total('JUMLAH SELURUHNYA (${kunci.length} siswa)', 3, rows)}</table>');
    } else {
      final urut = daftar(d['tagihan']).map((t) => teks(peta(t)['id'])).toList();
      final grup = <String, List<Map<String, dynamic>>>{};
      for (final x in rows) {
        grup.putIfAbsent(teks(x['idTagihan']), () => []).add(x);
      }
      final kunci = grup.keys.toList()..sort((a, c) => urut.indexOf(a).compareTo(urut.indexOf(c)));
      b.write('$kop<h2>REKAP TAGIHAN PER NAMA TAGIHAN</h2>$info');
      var i = 0;
      for (final k in kunci) {
        final xs = grup[k]!
          ..sort((a, c) {
            final r = teks(a['namaRombel']).compareTo(teks(c['namaRombel']));
            return r != 0 ? r : teks(a['nama']).compareTo(teks(c['nama']));
          });
        final t = xs.first;
        i++;
        b.write('<h3>$i. ${escHtml(teks(t['namaTagihan']))} <span class="ket">· ${rp(t['tagihan'])} per siswa'
            '${teks(t['jatuhTempo']).isEmpty ? '' : ' · jatuh tempo ${escHtml(tglIndo(teks(t['jatuhTempo'])))}'} · ${xs.length} siswa</span></h3>');
        b.write('<table><thead><tr><th>No</th><th>Nama siswa</th><th>Rombel</th><th>Tagihan</th><th>Dibayar</th><th>Keringanan</th><th>Sisa</th><th>Status</th></tr></thead><tbody>');
        var j = 0;
        for (final x in xs) {
          j++;
          b.write('<tr><td class="c">$j</td><td>${escHtml(teks(x['nama']))}</td><td>${escHtml(teks(x['namaRombel']))}</td>'
              '${sel(_n(x['tagihan']))}${sel(_n(x['dibayar']))}${sel(_n(x['keringanan']))}${sel(_n(x['sisa']))}<td>${escHtml(teks(x['status']))}</td></tr>');
        }
        b.write('${total('Jumlah', 3, xs)}</tbody></table>');
      }
      if (kunci.isNotEmpty) b.write('<table class="akhir">${total('JUMLAH SELURUHNYA (${kunci.length} tagihan, ${rows.map((x) => teks(x['idWb'])).toSet().length} siswa)', 3, rows)}</table>');
    }
    const css = 'h2{text-align:center;font-size:13pt;margin:4px 0 4px}h3{font-size:10.5pt;margin:12px 0 4px;page-break-after:avoid}.ket{font-weight:normal;font-size:9pt;color:#444}'
        'table{border-collapse:collapse;width:100%}th,td{border:1px solid #555;padding:3px 5px;font-size:9pt}th{font-weight:bold;background:#eee}tr{page-break-inside:avoid}'
        'thead{display:table-header-group}.r{text-align:right;white-space:nowrap}.c{text-align:center}.sub td{font-weight:bold;background:#f5f5f5}'
        '.kop{text-align:center;border-bottom:2px solid #333;padding-bottom:6px;margin-bottom:8px}.lb{font-size:14pt;font-weight:bold}.info{font-size:9pt;margin:2px 0 8px}'
        '.ring td{border:none;padding:2px 4px;font-size:10pt}.ttd{width:100%;margin-top:22px}.ttd td{border:none;text-align:center;vertical-align:top;font-size:10pt}'
        '.hal{page-break-before:always}.akhir{margin-top:12px}.akhir td{font-size:10pt}';
    return dokumenA4(b.toString(), css);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Cetak tagihan')),
      body: Muatan<Map<String, dynamic>>(
        muat: () async => peta(await Api.instance(
            'waStafTagihanCetak',
            [
              _t,
              {'status': 'semua', 'nonaktif': true}
            ],
            const Duration(minutes: 3))),
        bangun: (context, d, segarkan) {
          final cs = Theme.of(context).colorScheme;
          final tag = daftar(d['tagihan']).map(peta).toList();
          final rombel = daftar(d['rombel']).map(peta).toList();
          final rows = _saring(d);
          final siswa = rows.map((x) => teks(x['idWb'])).toSet().length;
          final sisa = rows.fold<num>(0, (s, x) => s + _n(x['sisa']));
          return ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 32), children: [
            const Text('Kelompokkan', style: TextStyle(fontWeight: FontWeight.w700)),
            const SizedBox(height: 6),
            SegmentedButton<String>(
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(value: 'siswa', label: Text('Per nama siswa'), icon: Icon(Icons.person_outline)),
                ButtonSegment(value: 'tagihan', label: Text('Per nama tagihan'), icon: Icon(Icons.request_quote_outlined)),
              ],
              selected: {_grup},
              onSelectionChanged: (v) => setState(() => _grup = v.first),
            ),
            if (_grup == 'siswa')
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: _perHalaman,
                onChanged: (v) => setState(() => _perHalaman = v),
                title: const Text('Satu halaman per siswa'),
                subtitle: const Text('Berkop + tanda tangan bendahara, untuk dibagikan ke siswa / orang tua'),
              ),
            const SizedBox(height: 10),
            const Text('Status pembayaran', style: TextStyle(fontWeight: FontWeight.w700)),
            Wrap(spacing: 6, children: [
              for (final e in _labelStatus.entries) ChoiceChip(label: Text(e.value), selected: _status == e.key, onSelected: (_) => setState(() => _status = e.key)),
            ]),
            const SizedBox(height: 10),
            DropdownButtonFormField<String>(
              isExpanded: true,
              initialValue: _rombel,
              decoration: const InputDecoration(labelText: 'Rombel', isDense: true),
              items: [
                const DropdownMenuItem(value: '', child: Text('Semua rombel')),
                for (final r in rombel) DropdownMenuItem(value: teks(r['id']), child: Text(teks(r['nama']), overflow: TextOverflow.ellipsis)),
              ],
              onChanged: (v) => setState(() => _rombel = v ?? ''),
            ),
            const SizedBox(height: 12),
            Row(children: [
              Expanded(child: Text(_tagPilih.isEmpty ? 'Tagihan: semua tagihan aktif' : 'Tagihan: ${_tagPilih.length} terpilih', style: const TextStyle(fontWeight: FontWeight.w700))),
              if (_tagPilih.isNotEmpty) TextButton(onPressed: () => setState(_tagPilih.clear), child: const Text('Semua aktif')),
            ]),
            Card(
              child: Column(children: [
                for (final t in tag)
                  CheckboxListTile(
                    dense: true,
                    value: _tagPilih.contains(teks(t['id'])),
                    onChanged: (v) => setState(() => v == true ? _tagPilih.add(teks(t['id'])) : _tagPilih.remove(teks(t['id']))),
                    title: Text(teks(t['nama']), style: TextStyle(color: t['aktif'] == true ? null : cs.outline)),
                    subtitle: Text('${rp(t['jumlah'])}${teks(t['jatuhTempo']).isEmpty ? '' : ' · tempo ${tglIndo(teks(t['jatuhTempo']))}'}${t['aktif'] == true ? '' : ' · ditutup'}'),
                  ),
              ]),
            ),
            const SizedBox(height: 12),
            Card(
              color: cs.primaryContainer,
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Text(rows.isEmpty ? 'Tidak ada data sesuai pilihan.' : '${rows.length} baris tagihan · $siswa siswa · total sisa ${rp(sisa)}'),
              ),
            ),
            const SizedBox(height: 8),
            FilledButton.icon(
              onPressed: rows.isEmpty ? null : () => htmlKePdf(context, nama: 'Tagihan_${_grup == 'siswa' ? 'per_siswa' : 'per_tagihan'}_${teks(d['tanggal'])}.pdf', args: [_t, _html(d, rows)]),
              icon: const Icon(Icons.print_outlined),
              label: const Text('Cetak PDF'),
            ),
          ]);
        },
      ),
    );
  }
}
