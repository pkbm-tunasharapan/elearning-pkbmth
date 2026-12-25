import 'api.dart';
import 'berkas.dart' show escHtml, tanggalIni;

/// v1.181.1: HTML cetakan kalender akademik (daftar sesi dan kisi satu bulan).
/// Satu mapel = satu BARIS. Dahulu satu mapel = satu kolom: dengan 8-12 mapel kolomnya sangat sempit, satu baris sesi setinggi
/// satu halaman, sehingga baris pertama terdorong dan halaman 1 hanya berisi kop.
const cssKalender = '.kc-kop{text-align:center;border-bottom:2px solid #111;padding-bottom:6px;margin-bottom:8px}.kc-sekolah{font-size:13pt;font-weight:700}'
    '.kc-judul{font-size:11pt;font-weight:700}.kc-sub{font-size:9pt}h3{font-size:10pt;margin:8px 0 3px}table{border-collapse:collapse;width:100%}'
    'th,td{border:1px solid #444;padding:3px 4px;font-size:8pt;vertical-align:top;text-align:left}th{font-weight:bold}tr{page-break-inside:avoid}'
    'thead{display:table-header-group}.kc-sesi td{font-size:9pt;border-top:2px solid #111;page-break-after:avoid}'
    '.uj{font-weight:700;color:#b45309}.br{color:#15803d}.uts{color:#6d28d9}.uas{color:#b91c1c}.tm{color:#1d4ed8}.ag{color:#0f766e}'
    '.kc-hal{page-break-after:always}.kc-hal:last-child{page-break-after:auto}'
    '.kisi{table-layout:fixed}.kisi th{text-align:center}.kisi td{height:21mm;font-size:7.5pt}.kisi .t{font-size:11pt;font-weight:700}.kisi .k{color:#666}';

/// Rentang halaman yang terlanjur menjadi tanggal di Spreadsheet ("7-10" -> "2026-07-10 00:00") dikembalikan ke "7-10".
String halamanBuku(dynamic v) {
  final s = teks(v).trim();
  final m = RegExp(r'^\d{4}-(\d{2})-(\d{2})(?:[ T]00:00(?::00)?)?$').firstMatch(s);
  return m == null ? s : '${int.parse(m.group(1)!)}-${int.parse(m.group(2)!)}';
}

/// Buang baris Materi/Diskusi yang hanya mengulang topik ("Materi: Sesi 1: <topik>").
List<String> ringkasBagian(List<String> bagian, String topik) => topik.isEmpty
    ? bagian
    : bagian.where((b) => b.replaceFirst(RegExp(r'^(?:Materi|Diskusi): (?:Diskusi )?(?:Sesi \d+: )?'), '').trim() != topik.trim()).toList();

String _kop(Map<String, dynamic> d, String sub) =>
    '<div class="kc-kop"><div class="kc-sekolah">${escHtml(teks(peta(d['sekolah'])['nama'], 'PKBM TUNAS HARAPAN').toUpperCase())}</div>'
    '<div class="kc-judul">KALENDER AKADEMIK · ${escHtml(d['namaRombel'])}${teks(d['tahunAjaran']).isEmpty ? '' : ' · ${escHtml(d['tahunAjaran'])}'}</div>'
    '<div class="kc-sub">${escHtml(sub)} · Dicetak ${tanggalIni()}</div></div>';

/// Daftar sesi per semester: baris judul sesi, lalu satu baris per mapel. [baris] = isi sesi (mapel, topik, bagian, ujian, jadwal, tatapMuka).
String htmlDaftarSesi(Map<String, dynamic> d, List<Map<String, dynamic>> Function(Map<String, dynamic> sesi) baris, String Function(Map<String, dynamic> sesi) rentang,
    String Function(Map<String, dynamic> ujian) ujianTeks) {
  final sesi = daftar(d['sesi']).map(peta).toList();
  final o = StringBuffer();
  for (final smt in ({for (final s in sesi) angka(s['smt'])}.toList()..sort())) {
    o.write('<div class="kc-hal">${_kop(d, 'Semester $smt')}<table><thead><tr><th style="width:20%">Mata pelajaran</th><th>Kegiatan</th></tr></thead><tbody>');
    for (final s in sesi.where((s) => angka(s['smt']) == smt)) {
      final jenis = teks(s['jenis'], 'Biasa');
      final kls = jenis == 'UTS' ? ' uts' : (jenis == 'UAS' || jenis == 'UPK' ? ' uas' : (teks(s['status']) == 'berjalan' ? ' br' : ''));
      o.write('<tr class="kc-sesi$kls"><td colspan="2"><b>Sesi ${angka(s['n'])}${jenis == 'Biasa' ? '' : ' · ${escHtml(jenis)}'}</b> · ${escHtml(rentang(s))}</td></tr>');
      final kosong = <String>[];
      for (final r in baris(s)) {
        final u = r['ujian'] as Map<String, dynamic>?;
        final tm = r['tatapMuka'] as List<String>;
        final isi = [
          if (u != null) '<div class="uj">${escHtml('${teks(u['jenis'])}: ${ujianTeks(u)}')}</div>',
          for (final b in r['jadwal'] as List<String>) '<div class="uj">${escHtml(b)}</div>',
          if (tm.isNotEmpty) '<div class="tm">Tatap muka: ${escHtml(tm.join('; '))}</div>',
          for (final b in ringkasBagian(r['bagian'] as List<String>, teks(r['topik']))) '<div>${escHtml(b)}</div>',
        ];
        if (isi.isEmpty) {
          kosong.add(teks(r['mapel']));
        } else {
          o.write('<tr><td><b>${escHtml(r['mapel'])}</b></td><td>${isi.join()}</td></tr>');
        }
      }
      if (kosong.isNotEmpty) o.write('<tr><td colspan="2">Belum ada rencana: ${escHtml(kosong.join(', '))}</td></tr>');
    }
    o.write('</tbody></table></div>');
  }
  return o.toString();
}

/// Kisi satu bulan: sesi, tatap muka, ujian, dan agenda per tanggal; rincian agenda & ujian di bawahnya.
/// [ujian] = {tanggal iso: [{jenis, mapel, jam, ket}]}, [tatapMuka] = {tanggal iso: {mapel}}.
String htmlBulan(Map<String, dynamic> d, DateTime bulan, String namaBulan, Map<String, List<Map<String, dynamic>>> ujian, Map<String, Set<String>> tatapMuka) {
  String iso(int t) => '${bulan.year}-${bulan.month.toString().padLeft(2, '0')}-${t.toString().padLeft(2, '0')}';
  bool dalam(Map<String, dynamic> x, String dari, String sampai, String h) => teks(x[dari]).compareTo(h) <= 0 && teks(x[sampai]).compareTo(h) >= 0;
  final sesi = daftar(d['sesi']).map(peta).toList(), agenda = daftar(d['agenda']).map(peta).toList();
  final jml = DateTime(bulan.year, bulan.month + 1, 0).day, geser = DateTime(bulan.year, bulan.month).weekday % 7;
  final o = StringBuffer('<div class="kc-hal">${_kop(d, namaBulan)}<table class="kisi"><thead><tr>');
  for (final h in ['Minggu', 'Senin', 'Selasa', 'Rabu', 'Kamis', 'Jumat', 'Sabtu']) {
    o.write('<th>$h</th>');
  }
  o.write('</tr></thead><tbody>');
  for (var i = 0; i < geser + jml; i += 7) {
    o.write('<tr>');
    for (var k = i; k < i + 7; k++) {
      final t = k - geser + 1;
      if (t < 1 || t > jml) {
        o.write('<td></td>');
        continue;
      }
      final h = iso(t);
      final s = sesi.where((x) => dalam(x, 'mulai', 'selesai', h)).firstOrNull;
      final jenis = teks(s?['jenis'], 'Biasa');
      final uj = <String, int>{};
      for (final u in ujian[h] ?? const <Map<String, dynamic>>[]) {
        uj[teks(u['jenis'])] = (uj[teks(u['jenis'])] ?? 0) + 1;
      }
      o.write('<td><span class="t">$t</span>'
          '${s == null ? '' : ' <span class="${jenis == 'UTS' ? 'uts' : (jenis == 'Biasa' ? 'k' : 'uas')}">Sesi ${angka(s['n'])}${jenis == 'Biasa' ? '' : ' · ${escHtml(jenis)}'}</span>'}'
          '${uj.entries.map((e) => '<div class="uj">${escHtml(e.key)}: ${e.value} mapel</div>').join()}'
          '${(tatapMuka[h] ?? const {}).isEmpty ? '' : '<div class="tm">Tatap muka: ${tatapMuka[h]!.length} mapel</div>'}'
          '${agenda.where((a) => dalam(a, 'dari', 'sampai', h)).map((a) => '<div class="ag">${escHtml(teks(a['nama']))}</div>').join()}</td>');
    }
    o.write('</tr>');
  }
  o.write('</tbody></table>');
  final bln = agenda.where((a) => teks(a['sampai']).compareTo(iso(1)) >= 0 && teks(a['dari']).compareTo(iso(jml)) <= 0).toList();
  String tgl(String x) => x.length < 10 ? x : '${int.parse(x.substring(8, 10))}/${int.parse(x.substring(5, 7))}/${x.substring(0, 4)}';
  if (bln.isNotEmpty) {
    o.write('<h3>Agenda lembaga</h3><table><tbody>');
    for (final a in bln) {
      final dari = teks(a['dari']), sampai = teks(a['sampai']);
      o.write('<tr><td style="width:20%">${tgl(dari)}${dari == sampai ? '' : ' – ${tgl(sampai)}'}</td><td><b>${escHtml(teks(a['nama']))}</b> · ${escHtml(teks(a['jenis']))}'
          '${teks(a['ket']).isEmpty ? '' : '<br>${escHtml(teks(a['ket']))}'}</td></tr>');
    }
    o.write('</tbody></table>');
  }
  final hari = [for (var t = 1; t <= jml; t++) if ((ujian[iso(t)] ?? const []).isNotEmpty || (tatapMuka[iso(t)] ?? const {}).isNotEmpty) iso(t)];
  if (hari.isNotEmpty) {
    o.write('<h3>Ujian, asesmen, dan tatap muka</h3><table><thead><tr><th style="width:20%">Tanggal</th><th>Kegiatan</th></tr></thead><tbody>');
    for (final h in hari) {
      o.write('<tr><td>${tgl(h)}</td><td>'
          '${(ujian[h] ?? const <Map<String, dynamic>>[]).map((u) => '<div>${escHtml('${teks(u['jenis'])} · ${teks(u['mapel'])} · ${teks(u['jam'])}${teks(u['ket']).isEmpty ? '' : ' · ${teks(u['ket'])}'}')}</div>').join()}'
          '${(tatapMuka[h] ?? const {}).isEmpty ? '' : '<div class="tm">Tatap muka: ${escHtml(tatapMuka[h]!.join(', '))}</div>'}</td></tr>');
    }
    o.write('</tbody></table>');
  }
  o.write('</div>');
  return o.toString();
}
