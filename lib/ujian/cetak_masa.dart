import 'package:flutter/material.dart';

import '../api.dart';
import '../berkas.dart';
import '../session.dart';
import '../widgets.dart';
import 'daftar_periksa.dart';
import 'ringkas_jadwal.dart';

/// v1.83.0: cetak Jadwal Ujian (untuk siswa / papan pengumuman) dan Jadwal Pengawasan satu masa ujian.
/// PDF F4 berkop; watermark logo ditambahkan otomatis oleh htmlKePdf.

String? get _t => Sesi.instance.token;

const _namaHari = ['Senin', 'Selasa', 'Rabu', 'Kamis', 'Jumat', 'Sabtu', 'Minggu'];
const _namaBulan = ['Januari', 'Februari', 'Maret', 'April', 'Mei', 'Juni', 'Juli', 'Agustus', 'September', 'Oktober', 'November', 'Desember'];

String _tglPanjang(String iso) {
  final d = DateTime.tryParse(iso);
  if (d == null) return iso;
  return '${_namaHari[d.weekday - 1]}, ${d.day} ${_namaBulan[d.month - 1]} ${d.year}';
}

String _kop(Map<String, dynamic> kop) {
  final b = StringBuffer('<div class="kopisi">');
  if (teks(kop['yayasan']).isNotEmpty) b.write('<div class="yy">${escHtml(teks(kop['yayasan']).toUpperCase())}</div>');
  b.write('<div class="lb">${escHtml(teks(kop['nama'], 'PKBM').toUpperCase())}</div>');
  for (final x in barisPiramida(daftar(kop['baris']).map((e) => teks(e)))) {
    b.write('<div class="kecil">${escHtml(x)}</div>');
  }
  b.write('</div><div class="garis"></div>');
  return b.toString();
}

const _css = '.kopisi{text-align:center}.yy{font-size:10pt;font-weight:bold;letter-spacing:.5pt}.lb{font-size:15pt;font-weight:bold}.kecil{font-size:8pt;color:#333}'
    '.garis{border-top:2px solid #111;border-bottom:.5px solid #111;height:2px;margin:4px 0 8px}'
    'h2{text-align:center;font-size:13pt;margin:4px 0 2px}h3{font-size:11pt;margin:12px 0 4px}'
    '.sub{text-align:center;font-size:9.5pt;margin:0 0 8px}.kaki{font-size:8pt;color:#555;margin-top:10px;text-align:right}'
    'table.g{border-collapse:collapse;width:100%}.g th,.g td{border:1px solid #555;padding:4px 5px;font-size:9pt;vertical-align:top}'
    '.g th{font-weight:bold}.tgl,.pw{font-weight:bold;vertical-align:middle}.tgl{white-space:nowrap}.jam{white-space:nowrap;vertical-align:middle}'
    '.mp{font-weight:bold}.kecil2{font-size:8pt;color:#444}.paraf{width:70px}ol{margin:4px 0 0 18px;padding:0}li{font-size:9.5pt;margin:2px 0}'
    '.ttd{width:100%;margin-top:18px}.ttd td{border:none;font-size:10pt;text-align:center;width:50%}';

Future<Map<String, dynamic>?> _data(BuildContext context, String idMasa) async {
  final r = await jalankan(context, () async => peta(await Api.instance('waStafMasaCetak', [_t, idMasa], const Duration(minutes: 2))), teksProses: 'Menyiapkan jadwal...');
  if (!r.ok || r.data == null) return null;
  if (daftar(r.data!['slot']).isEmpty) {
    if (context.mounted) kabar(context, 'Belum ada slot jadwal di masa ujian ini.', galat: true);
    return null;
  }
  return r.data;
}

String _namaBerkas(String awal, Map<String, dynamic> m) => '${awal}_${teks(m['nama']).replaceAll(RegExp(r'[^A-Za-z0-9]+'), '_')}_${tanggalBerkas()}.pdf';

/// Jadwal ujian: per tanggal, jam, mapel, rombel, pelaksanaan + ketentuan peserta.
Future<void> cetakJadwalUjian(BuildContext context, String idMasa) async {
  final d = await _data(context, idMasa);
  if (d == null || !context.mounted) return;
  await htmlKePdf(context, nama: _namaBerkas('Jadwal_Ujian', peta(d['masa'])), args: [_t, htmlJadwalUjian(d)]);
}

/// v1.101.2: ketentuan peserta ujian online (aplikasi) dan ujian tulis (kertas); dipakai jadwal & kartu ujian. Teks HTML.
const ketentuanOnline = [
  'Hadir di ruang ujian paling lambat 15 menit sebelum ujian dimulai. Batas masuk ujian adalah 15 menit setelah jam mulai; waktu pengerjaan tetap penuh sejak menekan Mulai.',
  'Bawa HP dengan baterai penuh dan kuota/internet yang cukup; masuk ke aplikasi TH.E-Course sebelum ujian dimulai.',
  'Saat memulai ujian, isi <b>kode akses</b> (kartu peserta), <b>PIN</b> (bila punya), dan <b>token</b> yang diumumkan pengawas.',
  'Selama ujian dilarang keluar dari aplikasi atau membuka aplikasi lain. Pelanggaran tercatat otomatis dan ujian dapat terkunci.',
  'Satu siswa satu perangkat. Bila perangkat bermasalah, segera lapor pengawas.',
  'Yang berhalangan hadir mengajukan ujian susulan dari halaman ujian di aplikasi.',
];
const ketentuanTulis = [
  'Hadir di ruang ujian paling lambat 15 menit sebelum ujian dimulai dan tunjukkan kartu peserta kepada pengawas.',
  'Bawa alat tulis sendiri (pulpen/pensil dan penghapus); selama ujian tidak boleh saling meminjam.',
  'Tulis nama dan nomor absen pada naskah/lembar jawaban sebelum mengerjakan, lalu beri tanda silang (X) pada huruf jawaban yang dipilih.',
  'Tanda tangani daftar hadir yang diedarkan pengawas.',
  'HP dimatikan dan disimpan di tempat yang ditentukan pengawas. Dilarang bekerja sama, mencontek, atau membawa catatan.',
  'Peserta yang terlambat wajib melapor kepada pengawas; tidak ada tambahan waktu pengerjaan.',
  'Dilarang meninggalkan ruangan sebelum waktu habis tanpa izin pengawas. Serahkan naskah dan lembar jawaban kepada pengawas sebelum keluar ruangan.',
  'Yang berhalangan hadir segera melapor kepada wali kelas/panitia untuk ujian susulan.',
];

/// v1.96.0: dokumen HTML jadwal ujian dari data waStafMasaCetak (dipakai juga Laporan Dinas).
String htmlJadwalUjian(Map<String, dynamic> d) {
  final m = peta(d['masa']);
  final slot = daftar(d['slot']).map(peta).toList();
  final b = StringBuffer(_kop(peta(d['kop'])));
  b.write('<h2>JADWAL ${escHtml(teks(m['namaJenis']).toUpperCase())}</h2>');
  b.write('<p class="sub">${escHtml(teks(m['nama']))} · ${escHtml(_tglPanjang(teks(m['dari'])))} s.d. ${escHtml(_tglPanjang(teks(m['sampai'])))}<br>Peserta: ${escHtml(teks(m['peserta']))}</p>');
  b.write('<table class="g"><tr><th style="width:120px">Hari, tanggal</th><th style="width:85px">Waktu</th><th>Mata pelajaran</th><th>Rombel</th><th style="width:105px">Pelaksanaan</th></tr>');
  // v1.92.2: baris bernilai sama (tanggal, waktu, mapel, pelaksanaan) digabung, rombel satu paket lengkap -> "Paket X",
  // dan sel waktu yang sama digabung ke bawah (seperti tanggal).
  final rombelSlot = [for (final s in slot) <String>{for (final r in daftar(s['ruang']).map(peta)) teks(r['rombel']).split(' · ').first}.toList()];
  final paket = anggotaPaket(rombelSlot.expand((x) => x));
  final perTgl = <String, List<(Map<String, dynamic>, List<String>)>>{};
  final kunci = <String, (Map<String, dynamic>, List<String>)>{};
  for (var si = 0; si < slot.length; si++) {
    final s = slot[si];
    final k = [s['tanggal'], s['jam'], s['selesai'], s['durasi'], s['mapel'], s['mode']].map((x) => teks(x)).join('|');
    final ada = kunci[k];
    if (ada != null) {
      for (final r in rombelSlot[si]) {
        if (!ada.$2.contains(r)) ada.$2.add(r);
      }
      continue;
    }
    final baru = (s, [...rombelSlot[si]]);
    kunci[k] = baru;
    perTgl.putIfAbsent(teks(s['tanggal']), () => []).add(baru);
  }
  perTgl.forEach((tgl, l) {
    final rWaktu = rentangSama([for (final x in l) '${teks(x.$1['jam'])}|${teks(x.$1['selesai'])}|${teks(x.$1['durasi'])}']);
    for (var i = 0; i < l.length; i++) {
      final (s, rb) = l[i];
      b.write('<tr>');
      if (i == 0) b.write('<td class="tgl" rowspan="${l.length}">${escHtml(_tglPanjang(tgl))}</td>');
      if (rWaktu[i] > 0) {
        b.write('<td class="jam"${rWaktu[i] > 1 ? ' rowspan="${rWaktu[i]}"' : ''}>${escHtml(teks(s['jam']))}–${escHtml(teks(s['selesai']))}<br><span class="kecil2">${s['durasi']} menit</span></td>');
      }
      b.write('<td class="mp">${escHtml(teks(s['mapel']))}</td><td>${escHtml(ringkasRombel(rb, paket))}</td><td>${escHtml(teks(s['mode']))}</td></tr>');
    }
  });
  b.write('</table>');
  // v1.101.2: ketentuan dibedakan untuk ujian online dan ujian tulis; hanya yang ada di jadwal yang dicetak
  final tulis = slot.any((s) => teks(s['mode']).toLowerCase().contains('tulis'));
  final online = slot.any((s) => !teks(s['mode']).toLowerCase().contains('tulis'));
  if (online) {
    // v1.118.1: slot jendela waktu (punya jam tutup) -> ketentuan batas masuk disesuaikan
    final sOnline = slot.where((s) => !teks(s['mode']).toLowerCase().contains('tulis')).toList();
    final jw = sOnline.where((s) => teks(s['tutup']).isNotEmpty).length;
    const kJendela = 'Untuk mapel bertanda <b>Dibuka</b> (jendela waktu), ujian boleh dimulai kapan saja dalam rentang yang tertulis, '
        'asalkan sisa waktunya masih cukup untuk durasi pengerjaan; semua harus selesai paling lambat jam tutup. Waktu pengerjaan dihitung sejak menekan Mulai.';
    final kOn = jw == 0 ? ketentuanOnline : (jw == sOnline.length ? [kJendela, ...ketentuanOnline.skip(1)] : [ketentuanOnline.first, kJendela, ...ketentuanOnline.skip(1)]);
    b.write('<h3>Ketentuan peserta${tulis ? ' ujian online (aplikasi)' : ''}</h3><ol>${kOn.map((x) => '<li>$x</li>').join()}</ol>');
  }
  if (tulis) {
    b.write('<h3>Ketentuan peserta${online ? ' ujian tulis (kertas)' : ''}</h3><ol>${ketentuanTulis.map((x) => '<li>$x</li>').join()}</ol>');
  }
  b.write('<p class="kaki">Dicetak ${escHtml(teks(d['dibuat']))} oleh ${escHtml(teks(d['oleh']))}</p>');
  return dokumenA4(b.toString(), _css);
}

/// Jadwal pengawasan: per slot x ruang + rekap tugas per pengawas + tanda tangan.
Future<void> cetakJadwalPengawas(BuildContext context, String idMasa) async {
  final d = await _data(context, idMasa);
  if (d == null || !context.mounted) return;
  final m = peta(d['masa']);
  final kop = peta(d['kop']);
  final slot = daftar(d['slot']).map(peta).toList();
  final b = StringBuffer(_kop(kop));
  b.write('<h2>JADWAL PENGAWAS ${escHtml(teks(m['namaJenis']).toUpperCase())}</h2>');
  b.write('<p class="sub">${escHtml(teks(m['nama']))} · ${escHtml(_tglPanjang(teks(m['dari'])))} s.d. ${escHtml(_tglPanjang(teks(m['sampai'])))} · Peserta: ${escHtml(teks(m['peserta']))}</p>');
  b.write('<table class="g"><tr><th style="width:120px">Hari, tanggal</th><th style="width:80px">Waktu</th><th>Mata pelajaran</th><th>Rombel</th><th>Ruang</th><th>Pengawas</th><th class="paraf">Paraf</th></tr>');
  // v1.91.1: baris bernilai sama digabung; rombel satu paket yang lengkap ditulis "Paket B" (ringkas_jadwal.dart)
  final datar = <Map<String, String>>[];
  for (final s in slot) {
    final ruang = daftar(s['ruang']).map(peta).toList();
    for (final r in ruang.isEmpty ? [<String, dynamic>{}] : ruang) {
      datar.add({'tanggal': teks(s['tanggal']), 'jam': teks(s['jam']), 'selesai': teks(s['selesai']), 'mapel': teks(s['mapel']), 'mode': teks(s['mode']),
        'rombel': teks(r['rombel']), 'ruang': teks(r['ruang']), 'pengawas': teks(r['pengawas'])});
    }
  }
  final baris = gabungBarisPengawas(datar, anggotaPaket(datar.map((x) => x['rombel'] ?? '')));
  final perTgl = <String, List<BarisPengawas>>{};
  final rekap = <String, List<String>>{};
  var kosong = 0;
  for (final x in baris) {
    perTgl.putIfAbsent(x.tanggal, () => []).add(x);
    if (x.pengawas.isEmpty) {
      kosong++;
    } else {
      rekap.putIfAbsent(x.pengawas, () => []).add('${_tglPanjang(x.tanggal)} ${x.jam} · ${x.mapel} · ${x.rombelRingkas}${x.ruang.isEmpty ? '' : ' (${x.ruang})'}');
    }
  }
  String rs(int n) => n > 1 ? ' rowspan="$n"' : '';
  perTgl.forEach((tgl, l) {
    urutBarisPengawas(l);   // v1.91.2: pengawas yang sama berdekatan
    final rJam = rentangSama([for (final x in l) '${x.jam}|${x.selesai}']);
    final rPw = rentangSama([for (final x in l) x.pengawas.isEmpty ? '#${x.mapel}|${x.rombelRingkas}' : x.pengawas]);   // "belum ditentukan" tidak digabung
    for (var i = 0; i < l.length; i++) {
      final x = l[i];
      b.write('<tr>');
      if (i == 0) b.write('<td class="tgl" rowspan="${l.length}">${escHtml(_tglPanjang(tgl))}</td>');
      if (rJam[i] > 0) b.write('<td class="jam"${rs(rJam[i])}>${escHtml(x.jam)}–${escHtml(x.selesai)}</td>');
      b.write('<td class="mp">${escHtml(x.mapel)}<br><span class="kecil2">${escHtml(x.mode)}</span></td>'
          '<td>${escHtml(x.rombelRingkas.isEmpty ? '-' : x.rombelRingkas)}</td><td>${escHtml(x.ruang.isEmpty ? '-' : x.ruang)}</td>');
      if (rPw[i] > 0) b.write('<td class="pw"${rs(rPw[i])}>${escHtml(x.pengawas.isEmpty ? 'belum ditentukan' : x.pengawas)}</td><td${rs(rPw[i])}></td>');
      b.write('</tr>');
    }
  });
  b.write('</table>');
  if (kosong > 0) b.write('<p class="kecil2">Catatan: $kosong baris jadwal belum memiliki pengawas.</p>');
  if (rekap.isNotEmpty) {
    b.write('<h3>Rekap tugas per pengawas</h3><table class="g"><tr><th style="width:170px">Pengawas</th><th style="width:55px">Jumlah</th><th>Rincian</th></tr>');
    for (final e in (rekap.entries.toList()..sort((a, c) => a.key.compareTo(c.key)))) {
      b.write('<tr><td class="mp">${escHtml(e.key)}</td><td style="text-align:center">${e.value.length}</td><td>${e.value.map(escHtml).join('<br>')}</td></tr>');
    }
    b.write('</table>');
  }
  b.write('<table class="ttd"><tr><td></td><td>${escHtml(teks(kop['kota']))}${teks(kop['kota']).isEmpty ? '' : ', '}......................<br>Kepala ${escHtml(teks(kop['nama'], 'PKBM'))}'
      '<br><br><br><br>${teks(kop['kepala']).isEmpty ? '(.....................................)' : ttdKs('<b><u>${escHtml(teks(kop['kepala']))}</u></b>')}</td></tr></table>');
  b.write('<p class="kaki">Dicetak ${escHtml(teks(d['dibuat']))} oleh ${escHtml(teks(d['oleh']))}</p>');
  await htmlKePdf(context, nama: _namaBerkas('Jadwal_Pengawas', m), args: [_t, dokumenA4(b.toString(), _css, lanskap: true)]);
}

/// v1.83.5: cetak hasil Cek kesiapan bank soal, dikelompokkan per rombel, untuk ditindaklanjuti tutor pengampu.
Future<void> cetakKesiapanBank(BuildContext context, String idMasa, Map<String, dynamic> data) async {
  final d = await _data(context, idMasa);   // kop + identitas masa
  if (d == null || !context.mounted) return;
  final m = peta(d['masa']);
  final isi = daftar(data['kesiapan']).map(peta).toList();
  final rk = peta(data['ringkas']);
  const warna = {'Siap': '#15803d', 'Sebagian': '#1d4ed8', 'Kurang': '#c2410c', 'Kosong': '#b91c1c'};
  final b = StringBuffer(_kop(peta(d['kop'])));
  b.write('<h2>LAPORAN KESIAPAN UJIAN</h2>');
  b.write('<p class="sub">${escHtml(teks(m['nama']))} · ${escHtml(_tglPanjang(teks(m['dari'])))} s.d. ${escHtml(_tglPanjang(teks(m['sampai'])))} · Peserta: ${escHtml(teks(m['peserta']))}</p>');
  // v1.97.1: daftar periksa pelaksanaan
  if (data['cek'] is Map) b.write(htmlDaftarPeriksa(peta(data['cek']), judul: 'A. Daftar periksa pelaksanaan'));
  b.write('<h3>${data['cek'] is Map ? 'B. ' : ''}Kesiapan bank soal</h3>');
  b.write('<table class="g"><tr>');
  for (final s in ['Siap', 'Sebagian', 'Kurang', 'Kosong']) {
    b.write('<td style="text-align:center"><b style="color:${warna[s]}">$s</b><br><span style="font-size:13pt;font-weight:bold">${rk[s] ?? 0}</span></td>');
  }
  b.write('<td style="text-align:center"><b>Jumlah jadwal</b><br><span style="font-size:13pt;font-weight:bold">${isi.length}</span></td></tr></table>');
  b.write('<p class="kecil2">Siap = bank soal cukup. Sebagian = ada sesi tanpa bank soal (soal diambil dari sesi lain). Kurang = soal di bank lebih sedikit dari jumlah soal ujian. '
      'Kosong = belum ada soal, siswa tidak bisa mulai ujian. Bank soal disusun di Mata Pelajaran → (mapel di rombel itu) → tab Kurikulum.</p>');
  final perRombel = <String, List<Map<String, dynamic>>>{};
  for (final x in isi) {
    perRombel.putIfAbsent(teks(x['rombel']), () => []).add(x);
  }
  final urutRombel = perRombel.keys.toList()..sort();
  for (final r in urutRombel) {
    final l = perRombel[r]!..sort((a, c) => teks(a['mapel']).compareTo(teks(c['mapel'])));
    final belum = l.where((x) => teks(x['status']) != 'Siap').length;
    b.write('<h3>Rombel ${escHtml(r)} <span class="kecil2">(${l.length} jadwal${belum == 0 ? ', semua siap' : ', $belum belum siap'})</span></h3>');
    b.write('<table class="g"><tr><th>Mata pelajaran</th><th style="width:130px">Jadwal</th><th style="width:55px">Peserta</th><th style="width:85px">Bank / perlu</th>'
        '<th style="width:70px">Status</th><th>Sesi tanpa bank soal</th><th class="paraf">Paraf tutor</th></tr>');
    for (final x in l) {
      final st = teks(x['status']);
      b.write('<tr><td class="mp">${escHtml(teks(x['mapel']))}</td>'
          '<td class="jam">${escHtml(_tglPanjang(teks(x['tanggal'])))}<br>${escHtml(teks(x['jam']))}</td><td style="text-align:center">${x['peserta'] ?? ''}</td>'
          '<td style="text-align:center">${x['bank'] ?? 0} / ${x['perlu'] ?? 0}</td><td><b style="color:${warna[st] ?? '#111'}">${escHtml(st)}</b></td>'
          '<td>${escHtml(daftar(x['tanpaBank']).join(', '))}</td><td></td></tr>');
    }
    b.write('</table>');
  }
  b.write('<p class="kaki">Dicetak ${escHtml(teks(d['dibuat']))} oleh ${escHtml(teks(d['oleh']))}</p>');
  await htmlKePdf(context, nama: _namaBerkas('Kesiapan_Ujian', m), args: [_t, dokumenA4(b.toString(), _css)]);
}
