import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;

import '../api.dart';
import '../nilai/kesiapan_semester.dart' show tanggalPanjang;
import '../berkas.dart';
import '../session.dart';
import '../widgets.dart';
import 'jadwal.dart';

String? get _t => Sesi.instance.token;

/// v1.207.1: jadwal mingguan satu semester saat semester berikutnya sudah ditetapkan. [ganti] = hari pertama semester baru.
bool jadwalSemester(Map<String, dynamic> x, String ganti, bool lama) {
  if (ganti.isEmpty) return true;
  if (lama) return teks(x['dari']).compareTo(ganti) < 0;
  return teks(x['sampai']).isEmpty || teks(x['sampai']).compareTo(ganti) >= 0;
}

/// v1.76.0: cetak jadwal tatap muka mingguan yang mudah dibaca (PDF F4 lanskap berkop / Excel).
/// A. Tabel per hari: baris = sesi, kolom = rombel; isi = mapel, tutor, unit + tanda minggu (1 & 3 / 2 & 4).
/// B. Jadwal per tutor: hari, sesi, rombel, mapel, unit, minggu.
class CetakJadwalScreen extends StatefulWidget {
  const CetakJadwalScreen({super.key});

  @override
  State<CetakJadwalScreen> createState() => _CetakJadwalScreenState();
}

class _CetakJadwalScreenState extends State<CetakJadwalScreen> {
  Map<String, dynamic>? _data;
  String _unit = '';          // '' = semua unit
  bool _perHari = true;
  bool _perTutor = true;
  String _tutor = '';         // '' = semua tutor (bagian per tutor)
  bool _perPaket = true;      // v1.78.2: kolom per paket (Paket A/B/C) atau per rombel
  String _bulan = '';         // v1.79.0: '' = mingguan (tanpa tanggal); 'yyyy-MM' = bulan tertentu, dengan tanggal

  bool _lama = false;         // v1.207.1: mingguan: semester yang sedang berjalan, bukan semester berikutnya yang sudah ditetapkan

  static const _namaBulan = ['Januari', 'Februari', 'Maret', 'April', 'Mei', 'Juni', 'Juli', 'Agustus', 'September', 'Oktober', 'November', 'Desember'];
  static String _teksBulan(String ym) => '${_namaBulan[int.parse(ym.substring(5, 7)) - 1]} ${ym.substring(0, 4)}';

  /// Tanggal pertemuan sebuah jadwal di bulan [ym]: hari sama, pola minggu cocok (minggu ke-5 ikut 1 & 3),
  /// dalam rentang tanggal mulai–selesai jadwal.
  static List<int> _tanggal(Map<String, dynamic> x, String ym) {
    final y = int.parse(ym.substring(0, 4)), m = int.parse(ym.substring(5, 7));
    final akhir = DateTime(y, m + 1, 0).day, hari = hariMinggu.indexOf(teks(x['hari'])) + 1;
    final mg = teks(x['minggu']);
    final boleh = mg.isEmpty ? {1, 2, 3, 4, 5} : {for (final t in mg.split(',')) int.tryParse(t.trim()) ?? 0};
    if (boleh.contains(1) || boleh.contains(3)) boleh.add(5);
    final dari = teks(x['dari']), sampai = teks(x['sampai']), out = <int>[];
    for (var d = 1; d <= akhir; d++) {
      final t = DateTime(y, m, d);
      if (t.weekday != hari || !boleh.contains(((d - 1) ~/ 7) + 1)) continue;
      final iso = '$ym-${d.toString().padLeft(2, '0')}';
      if (dari.isNotEmpty && iso.compareTo(dari) < 0) continue;
      if (sampai.isNotEmpty && iso.compareTo(sampai) > 0) continue;
      if (peta(x['tiada']).containsKey(iso)) continue;   // v1.92.1: ditiadakan agenda lembaga / hari ujian masa
      out.add(d);
    }
    return out;
  }

  // Mingguan: tanda Mg 1 & 3 / Mg 2 & 4. Bulanan: tanggal ditulis di kolom Sesi, sel tanpa tanda.
  String _keteranganWaktu(Map<String, dynamic> x) => _bulan.isEmpty ? _lencana(teks(x['minggu'])) : '';
  static const _bulanPendek = ['Jan', 'Feb', 'Mar', 'Apr', 'Mei', 'Jun', 'Jul', 'Agu', 'Sep', 'Okt', 'Nov', 'Des'];
  String _tglLabel(String hari, int tg) => '$hari, $tg ${_bulanPendek[int.parse(_bulan.substring(5, 7)) - 1]}';

  /// Nama paket sebuah jadwal: dari PAKET (PKT-B) atau nama rombel (B7) -> "Paket B".
  static String _paket(Map<String, dynamic> x) {
    final m = RegExp(r'([ABC])\s*$', caseSensitive: false).firstMatch(teks(x['paket']).trim()) ??
        RegExp(r'(?:^|[^A-Za-z])([ABC])\s*\d', caseSensitive: false).firstMatch(teks(x['namaRombel']));
    return m != null ? 'Paket ${m.group(1)!.toUpperCase()}' : teks(x['paket'], teks(x['namaRombel']));
  }

  /// v1.92.1: ruang tanpa nama unit di dalam kurung bila unitnya sudah ditulis, mis. "Lab. Komputer (Unit X)" -> "Lab. Komputer".
  static String _lokasi(Map<String, dynamic> x) {
    final l = teks(x['teksLokasi']), u = teks(x['namaUnit']);
    return u.isNotEmpty && l.endsWith(' ($u)') ? l.substring(0, l.length - u.length - 3) : l;
  }

  /// v1.92.1: pertemuan yang ditiadakan pada bulan [ym] (untuk catatan di bawah tabel).
  /// v1.92.3: dikelompokkan per alasan (mis. "pembelajaran selesai setelah UAS" cukup ditulis sekali), tanggal urut.
  static List<(String, List<String>)> _tiadaBulan(List<Map<String, dynamic>> semua, String ym) {
    final out = <String, Set<String>>{};
    for (final x in semua) {
      peta(x['tiada']).forEach((iso, alasan) {
        if (iso.startsWith(ym)) out.putIfAbsent(teks(alasan), () => <String>{}).add(iso);
      });
    }
    final l = [for (final e in out.entries) (e.key, e.value.toList()..sort())];
    l.sort((a, c) => a.$2.first.compareTo(c.$2.first));
    return l;
  }

  String _catatanTiada(List<Map<String, dynamic>> semua) {
    final td = _tiadaBulan(semua.where(_cocokUnit).toList(), _bulan);
    if (td.isEmpty) return '';
    final isi = td.map((e) => '${escHtml(_kapital(e.$1))}: ${e.$2.map((iso) => escHtml(_tglLabel(hariMinggu[DateTime.parse(iso).weekday - 1], int.parse(iso.substring(8))))).join(', ')}').join('; ');
    return '<p class="catatan"><b>Tatap muka ditiadakan:</b> $isi.</p>';
  }

  static String _kapital(String s) => s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);

  String _kolomId(Map<String, dynamic> x) => _perPaket ? _paket(x) : teks(x['idRombel']);
  String _kolomNama(Map<String, dynamic> x) => _perPaket ? _paket(x) : teks(x['namaRombel']);

  /// Jadwal yang sama (mapel, tutor, unit, minggu) di beberapa rombel satu paket cukup ditulis sekali.
  static List<Map<String, dynamic>> _unik(List<Map<String, dynamic>> xs, String Function(Map<String, dynamic>) kunci) {
    final ada = <String>{};
    return xs.where((x) => ada.add(kunci(x))).toList();
  }

  bool _cocokUnit(Map<String, dynamic> x) {
    if (_unit.isEmpty) return true;
    final u = teks(x['unit']);
    return u.isEmpty || u.split(',').contains(_unit);   // jadwal tanpa unit = semua siswa rombel
  }

  List<Map<String, dynamic>> _jadwal(Map<String, dynamic> d) => daftar(d['pemetaan']).map(peta).where((x) {
        if (_bulan.isNotEmpty && _tanggal(x, _bulan).isEmpty) return false;   // v1.79.0: tidak ada pertemuan di bulan itu
        if (_bulan.isEmpty && !jadwalSemester(x, teks(d['ganti']), _lama)) return false;
        return _cocokUnit(x);
      }).toList();

  static int _urutHari(String h) => hariMinggu.indexOf(h) < 0 ? 9 : hariMinggu.indexOf(h);

  static String _lencana(String m) => m.isEmpty
      ? ''
      : '<span class="${m == '2,4' ? 'm24' : 'm13'}">${m == '2,4' ? 'Mg 2 &amp; 4' : (m == '1,3' ? 'Mg 1 &amp; 3' : 'Mg ${escHtml(m.replaceAll(',', ' &amp; '))}')}</span>';

  Future<String> _logo(Map<String, dynamic> kop) async {
    if (teks(kop['logo']).isNotEmpty) return 'data:image/png;base64,${teks(kop['logo'])}';
    try {
      return 'data:image/png;base64,${base64Encode((await rootBundle.load('assets/logo_kop.png')).buffer.asUint8List())}';
    } catch (_) {
      return '';
    }
  }

  Future<String> _html({required bool excel}) async {
    final d = _data!;
    final kop = peta(d['kop']);
    final js = _jadwal(d);
    final b = StringBuffer();
    if (!excel) {
      final logo = await _logo(kop);
      b.write(await watermarkHtml(logo, lanskap: true));   // v1.79.5
      // v1.79.5: kop tanpa logo (logo jadi watermark), keterangan piramida terbalik
      b.write('<div class="kopisi">');
      if (teks(kop['yayasan']).isNotEmpty) b.write('<div class="yy">${escHtml(teks(kop['yayasan']).toUpperCase())}</div>');
      b.write('<div class="lb">${escHtml(teks(kop['nama'], 'PKBM').toUpperCase())}</div>');
      for (final x in barisPiramida(daftar(kop['baris']).map((e) => teks(e)))) {
        b.write('<div class="kecil">${escHtml(x)}</div>');
      }
      b.write('</div><div class="garis"></div>');
    }
    final namaUnit = _unit.isEmpty ? 'Semua unit' : teks(daftar(d['unit']).map(peta).where((u) => teks(u['id']) == _unit).firstOrNull?['nama'], _unit);
    b.write('<h2>JADWAL TATAP MUKA ${_bulan.isEmpty ? 'MINGGUAN' : 'BULAN ${_teksBulan(_bulan).toUpperCase()}'}</h2>');
    final ganti = teks(d['ganti']);
    final smt = ganti.isEmpty || _bulan.isNotEmpty ? '' : '${teks(daftar(d['semester'])[_lama ? 0 : 1])}, ${_lama ? 'sebelum' : 'mulai'} ${tanggalPanjang(ganti)}';
    if (smt.isNotEmpty) b.write('<p class="sub"><b>${escHtml(smt)}</b></p>');
    b.write('<p class="sub">Unit: <b>${escHtml(namaUnit)}</b></p>');
    final kaki = '<p class="kaki">Dicetak ${escHtml(teks(d['dibuat']))} oleh ${escHtml(teks(d['oleh']))}</p>';
    if (js.isEmpty) {
      b.write('<p>Belum ada jadwal tatap muka${_bulan.isEmpty ? '' : ' pada ${_teksBulan(_bulan)}'}.</p>');
      if (_bulan.isNotEmpty) b.write(_catatanTiada(daftar(d['pemetaan']).map(peta).toList()));   // v1.92.3: mis. semua pertemuan sudah selesai setelah UAS
      b.write(kaki);
      return excel ? b.toString() : dokumenA4(b.toString(), _css, lanskap: true);
    }
    final hariAda = {for (final x in js) teks(x['hari'])}.toList()..sort((a, c) => _urutHari(a).compareTo(_urutHari(c)));

    if (_perHari) {
      b.write('<h3>A. Jadwal per hari</h3>');
      for (final h in hariAda) {
        final jh = js.where((x) => teks(x['hari']) == h).toList();
        // kolom = rombel (urut paket lalu nama), baris = jam sesi
        final rombel = <String, (String, String)>{};
        for (final x in jh) {
          rombel[_kolomId(x)] = (_perPaket ? _paket(x) : teks(x['paket']), _kolomNama(x));
        }
        final kolom = rombel.keys.toList()
          ..sort((a, c) => '${rombel[a]!.$1}|${rombel[a]!.$2}'.compareTo('${rombel[c]!.$1}|${rombel[c]!.$2}'));
        // v1.79.0: bulanan -> satu baris per tanggal pertemuan × sesi (tanggal di kolom Sesi)
        final tglHari = _bulan.isEmpty ? <int>[0] : ({for (final x in jh) ..._tanggal(x, _bulan)}.toList()..sort());
        final bln = _bulan.isNotEmpty;   // v1.79.4: bulanan -> kolom Tanggal digabung (rowspan) untuk semua sesi tanggal itu
        // v1.92.1: tabel bulanan panjang boleh berlanjut ke halaman berikutnya (per baris), kepala tabel diulang
        b.write('<table class="grid hari${bln ? ' panjang' : ''}"><thead><tr><th class="hr" colspan="${kolom.length + (bln ? 2 : 1)}">${escHtml(h.toUpperCase())}</th></tr>');
        b.write('<tr>${bln ? '<th style="width:22mm">Tanggal</th>' : ''}<th style="width:24mm">Sesi</th>');
        for (final r in kolom) {
          b.write('<th>${escHtml(rombel[r]!.$2)}</th>');
        }
        b.write('</tr></thead><tbody>');
        for (final tg in tglHari) {
        final berlaku = tg == 0 ? jh : jh.where((x) => _tanggal(x, _bulan).contains(tg)).toList();
        final jam = {for (final x in berlaku) '${teks(x['mulai'])}|${teks(x['selesai'])}'}.toList()..sort();
        for (var ji = 0; ji < jam.length; ji++) {
          final j = jam[ji];
          final isi = berlaku.where((x) => '${teks(x['mulai'])}|${teks(x['selesai'])}' == j).toList();
          final namaSesi = isi.map((x) => teks(x['slot'])).firstWhere((s) => s.isNotEmpty, orElse: () => '');
          final p = j.split('|');
          b.write('<tr>');
          if (tg != 0 && ji == 0) b.write('<td class="tgl" rowspan="${jam.length}"><span class="tg">${escHtml(_tglLabel(h, tg))}</span></td>');
          b.write('<td class="sesi"><b>${escHtml(namaSesi)}</b><br>${escHtml(p[0])}–${escHtml(p[1])}</td>');
          for (final r in kolom) {
            final sel = _unik(isi.where((x) => _kolomId(x) == r).toList(),
                (x) => '${teks(x['namaMapel'])}|${teks(x['namaTutor'])}|${teks(x['namaUnit'])}|${teks(x['minggu'])}|${teks(x['teksLokasi'])}|${teks(x['dari'])}|${teks(x['sampai'])}')
              ..sort((a, c) => teks(a['minggu']).compareTo(teks(c['minggu'])));
            b.write('<td>');
            for (var i = 0; i < sel.length; i++) {
              final x = sel[i];
              if (i > 0) b.write('<div class="pisah"></div>');
              b.write('<div class="mp">${escHtml(teks(x['namaMapel']))} ${_keteranganWaktu(x)}</div>'
                  '<div class="tt">${escHtml(teks(x['namaTutor']))}</div>'
                  '${teks(x['namaUnit']).isEmpty ? '' : '<div class="un">${escHtml(teks(x['namaUnit']))}</div>'}'
                  '${_lokasi(x).isEmpty ? '' : '<div class="un">Ruang: ${escHtml(_lokasi(x))}</div>'}');
            }
            if (sel.isEmpty) b.write('<span class="kosong">–</span>');
            b.write('</td>');
          }
          b.write('</tr>');
        }
        }
        b.write('</tbody></table>');
      }
      // v1.92.1: catatan pertemuan yang ditiadakan (libur / diganti ujian masa)
      if (_bulan.isNotEmpty) b.write(_catatanTiada(daftar(d['pemetaan']).map(peta).toList()));
    }

    if (_perTutor) {
      final tutor = <String, String>{};
      for (final x in js) {
        tutor[teks(x['idTutor'])] = teks(x['namaTutor']);
      }
      final ids = tutor.keys.where((k) => _tutor.isEmpty || k == _tutor).toList()..sort((a, c) => tutor[a]!.compareTo(tutor[c]!));
      b.write('<h3 class="${_perHari && !excel ? 'baru' : ''}">${_perHari ? 'B' : 'A'}. Jadwal per tutor</h3>');
      for (final id in ids) {
        final jt = _unik(js.where((x) => teks(x['idTutor']) == id).toList(),
            (x) => '${teks(x['hari'])}|${teks(x['mulai'])}|${_kolomId(x)}|${teks(x['namaMapel'])}|${teks(x['namaUnit'])}|${teks(x['minggu'])}|${teks(x['teksLokasi'])}|${teks(x['dari'])}|${teks(x['sampai'])}')
          ..sort((a, c) => _urutHari(teks(a['hari'])).compareTo(_urutHari(teks(c['hari']))) != 0
              ? _urutHari(teks(a['hari'])).compareTo(_urutHari(teks(c['hari'])))
              : '${teks(a['mulai'])}${teks(a['minggu'])}'.compareTo('${teks(c['mulai'])}${teks(c['minggu'])}'));
        // v1.79.0: bulanan -> satu baris per tanggal pertemuan, tanggal di kolom Sesi
        final baris = <(Map<String, dynamic>, int)>[
          if (_bulan.isEmpty) for (final x in jt) (x, 0) else for (final x in jt) for (final tg in _tanggal(x, _bulan)) (x, tg)
        ];
        if (_bulan.isNotEmpty) baris.sort((a, c) => a.$2 != c.$2 ? a.$2.compareTo(c.$2) : teks(a.$1['mulai']).compareTo(teks(c.$1['mulai'])));
        b.write('<table class="grid tutor"><tr><th class="hr" colspan="7">${escHtml(tutor[id]!)} · ${baris.length} ${_bulan.isEmpty ? 'jadwal' : 'pertemuan'}</th></tr>'
            '<tr><th style="width:22mm">${_bulan.isEmpty ? 'Hari' : 'Tanggal'}</th><th style="width:30mm">Sesi</th><th>${_perPaket ? 'Paket' : 'Rombel'}</th><th>Mapel</th><th>Unit</th><th>Ruang / lokasi</th>'
            '${_bulan.isEmpty ? '<th style="width:32mm">Minggu</th>' : ''}</tr>');
        for (var bi = 0; bi < baris.length; bi++) {
          final (x, tg) = baris[bi];
          final sesi = '${escHtml(teks(x['slot']))} ${escHtml(teks(x['mulai']))}–${escHtml(teks(x['selesai']))}';
          var selTgl = '';
          if (tg == 0) {
            selTgl = '<td>${escHtml(teks(x['hari']))}</td>';
          } else if (bi == 0 || baris[bi - 1].$2 != tg) {
            final n = baris.where((e) => e.$2 == tg).length;   // v1.79.4: tanggal ditulis sekali (rowspan)
            selTgl = '<td class="tgl" rowspan="$n"><span class="tg">${escHtml(_tglLabel(teks(x['hari']), tg))}</span></td>';
          }
          b.write('<tr>$selTgl<td>$sesi</td>'
              '<td>${escHtml(_kolomNama(x))}</td><td>${escHtml(teks(x['namaMapel']))}</td><td>${escHtml(teks(x['namaUnit'], 'Semua siswa'))}</td>'
              '<td>${escHtml(_lokasi(x).isEmpty ? '–' : _lokasi(x))}</td>'
              '${tg == 0 ? '<td>${teks(x['minggu']).isEmpty ? 'Setiap minggu' : _lencana(teks(x['minggu']))}</td>' : ''}</tr>');
        }
        b.write('</table>');
      }
    }
    b.write(kaki);   // v1.79.0: keterangan pencetak di bawah
    if (excel) return b.toString();
    return dokumenA4(b.toString(), _css, lanskap: true);
  }

  static const _css = '.kopt{width:100%;border-collapse:collapse}.kopt td{border:none;vertical-align:middle}.kopisi{text-align:center}'
      '.yy{font-size:10pt;font-weight:bold;letter-spacing:.5pt}.lb{font-size:15pt;font-weight:bold}.kecil{font-size:8pt;color:#333}'
      '.garis{border-top:2px solid #111;border-bottom:.5px solid #111;height:2px;margin:4px 0 8px}'
      'h2{text-align:center;font-size:13pt;margin:4px 0 2px}h3{font-size:11pt;margin:10px 0 4px}h3.baru{page-break-before:always}'
      '.sub{text-align:center;font-size:9pt;margin:0 0 6px}.kaki{font-size:8pt;color:#555;margin-top:10px;text-align:right}'
      '.tg{display:inline-block;font-size:8pt;font-weight:bold;color:#1d4ed8}'
      'table.grid{border-collapse:collapse;width:100%;margin-bottom:8px;page-break-inside:avoid}table.grid.panjang{page-break-inside:auto}'
      '.grid tr{page-break-inside:avoid}thead{display:table-header-group}.catatan{font-size:8.5pt;margin:2px 0 8px}'
      '.grid th,.grid td{border:1px solid #555;padding:3px 4px;font-size:8.5pt;vertical-align:top}.grid th{font-weight:bold}'
      '.grid th.hr{color:#5B21B6;border-bottom:2px solid #5B21B6;text-align:left;font-size:10pt;letter-spacing:.5pt}'
      '.sesi{white-space:nowrap;font-weight:bold}.tgl{white-space:nowrap;vertical-align:middle;font-weight:bold}.mp{font-weight:bold}.tt{color:#222}.un{font-size:7.5pt;color:#555}'
      '.pisah{border-top:1px dashed #999;margin:3px 0}.kosong{color:#aaa}'
      '.m13,.m24{display:inline-block;font-size:7pt;font-weight:bold;padding:0 3px;border-radius:3px;border:1px solid}'
      '.m13{color:#1d4ed8}.m24{color:#c2410c}';

  Future<void> _unduh(bool excel) async {
    if (_data == null) return kabar(context, 'Tunggu data selesai dimuat.');
    if (!_perHari && !_perTutor) return kabar(context, 'Pilih minimal satu bagian untuk dicetak.', galat: true);
    final nm = 'Jadwal_Tatap_Muka_${_bulan.isEmpty ? '' : '${_bulan}_'}${tanggalBerkas()}';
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
      appBar: AppBar(title: const Text('Cetak Jadwal')),
      body: Muatan<Map<String, dynamic>>(
        muat: () async => peta(await Api.instance('waStafJadwalCetak', [_t, {'rencana': true}], const Duration(minutes: 2))),
        bangun: (context, d, segarkan) {
          _data = d;
          final cs = Theme.of(context).colorScheme;
          final unit = daftar(d['unit']).map(peta).toList();
          final js = _jadwal(d);
          final tutor = <String, String>{for (final x in js) teks(x['idTutor']): teks(x['namaTutor'])};
          if (!tutor.containsKey(_tutor)) _tutor = ''; // tutor terpilih tidak mengajar di periode / unit ini
          final idsTutor = tutor.keys.toList()..sort((a, c) => tutor[a]!.compareTo(tutor[c]!));
          return ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 32), children: [
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('${js.length} jadwal akan dicetak', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
                  const SizedBox(height: 4),
                  Text('PDF F4 lanskap berkop. Jadwal minggu ke-1 & 3 diberi tanda biru, minggu ke-2 & 4 tanda oranye.',
                      style: TextStyle(fontSize: 12.5, color: cs.onSurfaceVariant)),
                ]),
              ),
            ),
            if (unit.isNotEmpty) ...[
              const JudulBagian('Unit belajar'),
              Wrap(spacing: 6, runSpacing: 6, children: [
                ChoiceChip(label: const Text('Semua unit'), selected: _unit.isEmpty, onSelected: (_) => setState(() => _unit = '')),
                for (final u in unit) ChoiceChip(label: Text(teks(u['nama'])), selected: _unit == teks(u['id']), onSelected: (_) => setState(() => _unit = teks(u['id']))),
              ]),
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text('Jadwal tanpa unit (untuk semua siswa rombel) selalu ikut tercetak.', style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant)),
              ),
            ],
            const JudulBagian('Periode cetak'),
            DropdownButtonFormField<String>(
              isExpanded: true,
              initialValue: _bulan,
              decoration: const InputDecoration(labelText: 'Periode', isDense: true),
              items: [
                const DropdownMenuItem(value: '', child: Text('Mingguan (tanpa tanggal)')),
                for (var i = 0; i < 6; i++)
                  () {
                    final n = DateTime.now(), t = DateTime(n.year, n.month + i);
                    final ym = '${t.year}-${t.month.toString().padLeft(2, '0')}';
                    return DropdownMenuItem(value: ym, child: Text('Bulan ${_teksBulan(ym)} (dengan tanggal)'));
                  }(),
              ],
              onChanged: (v) => setState(() => _bulan = v ?? ''),
            ),
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(_bulan.isEmpty ? 'Pola mingguan: jadwal selang-seling diberi tanda Mg 1 & 3 / Mg 2 & 4.' : 'Hanya jadwal yang ada pertemuannya di ${_teksBulan(_bulan)}. Tanggal pertemuan ditulis di kolom Sesi.',
                  style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant)),
            ),
            if (_bulan.isEmpty && teks(d['ganti']).isNotEmpty) ...[
              const SizedBox(height: 8),
              Wrap(spacing: 6, runSpacing: 6, children: [
                for (final lama in [false, true])
                  ChoiceChip(label: Text(teks(daftar(d['semester'])[lama ? 0 : 1])), selected: _lama == lama, onSelected: (_) => setState(() => _lama = lama)),
              ]),
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text('Semester berganti pada ${tanggalPanjang(teks(d['ganti']))}.', style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant)),
              ),
            ],
            const JudulBagian('Tampilan kolom'),
            SegmentedButton<bool>(
              segments: const [
                ButtonSegment(value: true, label: Text('Per paket'), icon: Icon(Icons.layers_rounded)),
                ButtonSegment(value: false, label: Text('Per rombel'), icon: Icon(Icons.view_column_rounded)),
              ],
              selected: {_perPaket},
              onSelectionChanged: (v) => setState(() => _perPaket = v.first),
            ),
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(_perPaket ? 'Kolom: Paket A, Paket B, Paket C. Kelas gabungan (mis. B7, B8, B9) cukup ditulis sekali.' : 'Kolom: setiap rombel (B7, B8, B9, ...).',
                  style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant)),
            ),
            const JudulBagian('Isi cetakan'),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              value: _perHari,
              onChanged: (v) => setState(() => _perHari = v == true),
              title: Text('Jadwal per hari (tabel sesi × ${_perPaket ? 'paket' : 'rombel'})'),
              subtitle: const Text('Untuk ditempel di papan pengumuman / dibagikan ke siswa.'),
            ),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              value: _perTutor,
              onChanged: (v) => setState(() => _perTutor = v == true),
              title: const Text('Jadwal per tutor'),
              subtitle: const Text('Satu tabel untuk tiap tutor: hari, sesi, rombel, mapel, minggu.'),
            ),
            if (_perTutor && idsTutor.length > 1)
              DropdownButtonFormField<String>(
                key: ValueKey(idsTutor.join('|')),
                isExpanded: true,
                initialValue: _tutor,
                decoration: const InputDecoration(labelText: 'Tutor (bagian per tutor)', isDense: true),
                items: [
                  const DropdownMenuItem(value: '', child: Text('Semua tutor')),
                  for (final id in idsTutor) DropdownMenuItem(value: id, child: Text(tutor[id]!)),
                ],
                onChanged: (v) => setState(() => _tutor = v ?? ''),
              ),
            const SizedBox(height: 20),
            FilledButton.icon(
              style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
              onPressed: () => _unduh(false),
              icon: const Icon(Icons.picture_as_pdf_outlined),
              label: const Text('Cetak PDF'),
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(46)),
              onPressed: () => _unduh(true),
              icon: const Icon(Icons.grid_on_rounded),
              label: const Text('Unduh Excel'),
            ),
          ]);
        },
      ),
    );
  }
}
