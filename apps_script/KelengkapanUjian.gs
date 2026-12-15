// ============================================================================
// KELENGKAPAN UJIAN TULIS (v1.101.0)
// Satu paket berkas untuk masa ujian offline (ujian tulis), diunduh sebagai ZIP dari aplikasi:
//  01 Daftar hadir peserta (per slot x ruang)        02 Daftar hadir pengawas (per hari)
//  03 Berita acara pelaksanaan ujian (per slot x ruang)
//  04 Berita acara serah terima naskah soal & lembar jawaban (per slot x ruang)
//  05 Naskah soal & 06 kunci jawaban (per slot x mapel rombel; sama dengan unduhan naskah lain)
// Server membuat satu berkas per panggilan (hindari batas waktu 6 menit); aplikasi mengumpulkan & membuat ZIP.
// ============================================================================
var KLU = {
  BAGIAN: [
    { kode: 'hadir', nama: '01_Daftar_Hadir_Peserta.pdf' },
    { kode: 'pengawas', nama: '02_Daftar_Hadir_Pengawas.pdf' },
    { kode: 'ba', nama: '03_Berita_Acara_Pelaksanaan_Ujian.pdf' },
    { kode: 'serah', nama: '04_Berita_Acara_Serah_Terima_Soal.pdf' }
  ],
  HARI: ['Minggu', 'Senin', 'Selasa', 'Rabu', 'Kamis', 'Jumat', 'Sabtu'],
  BULAN: ['Januari', 'Februari', 'Maret', 'April', 'Mei', 'Juni', 'Juli', 'Agustus', 'September', 'Oktober', 'November', 'Desember']
};

function kluE_(s) { return String(s === null || s === undefined ? '' : s).replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;'); }
function kluTgl_(iso) {
  var m = /^(\d{4})-(\d{2})-(\d{2})/.exec(String(iso || ''));
  if (!m) return String(iso || '');
  var d = new Date(Number(m[1]), Number(m[2]) - 1, Number(m[3]));
  return KLU.HARI[d.getDay()] + ', ' + Number(m[3]) + ' ' + KLU.BULAN[Number(m[2]) - 1] + ' ' + m[1];
}
function kluJamSelesai_(jam, durasi) {
  var m = /^(\d{1,2}):(\d{2})/.exec(String(jam || ''));
  if (!m) return '';
  var t = Number(m[1]) * 60 + Number(m[2]) + (Number(durasi) || 0);
  return ('0' + Math.floor(t / 60) % 24).slice(-2) + ':' + ('0' + t % 60).slice(-2);
}
function kluNamaBerkas_(s) { return String(s || '').replace(/[\\\/:*?"<>|#%]+/g, ' ').replace(/\s+/g, '_').replace(/^_+|_+$/g, '').slice(0, 90); }

// Konteks masa: ruang ujian tulis (slot x rombel/unit) lengkap dengan peserta & pengawas.
function kluKonteks_(m) {
  var slot = muSlot_(m.id).filter(function(s) { return muModeSlot_(m, s) === 'Offline'; })
    .sort(function(a, b) { return (a.tanggal + a.jam).localeCompare(b.tanggal + b.jam); });
  if (!slot.length) throw new Error('Masa ujian ini tidak punya jadwal ujian tulis (offline).');
  var kelas = muKelas_(m), per = pwRombelSlot_(m, slot, kelas), tugas = pwTugasMasa_(m.id), rb = honProgramRombel_();
  var pm = {};
  try { pm = ujtPetaMapel_(); } catch (e0) {}
  var pilih = m.peserta.mode === 'siswa' || m.peserta.mode === 'unit' ? muPilihWb_(m) : null;
  var lab = null, wbMemo = {};
  var peserta = function(kr) {
    if (wbMemo[kr]) return wbMemo[kr];
    var idR = kr.split('~')[0], unit = kr.indexOf('~') >= 0 ? kr.split('~')[1] : null;
    if (unit !== null && !lab && typeof ubPetaSiswa_ === 'function') lab = ubPetaSiswa_();
    wbMemo[kr] = (absWbRombel_(idR) || []).filter(function(w) {
      if (pilih && !pilih[w.id]) return false;
      if (unit !== null && lab && (ubUnitEf_(w.id, lab) || '-') !== unit) return false;
      return true;
    });
    return wbMemo[kr];
  };
  var ruang = [];
  slot.forEach(function(s) {
    Object.keys(per[s.id] || {}).sort(function(a, b) { return pwNamaRuang_(a, rb).localeCompare(pwNamaRuang_(b, rb), 'id', { numeric: true }); }).forEach(function(kr) {
      var ef = pwEfektif_(tugas, s.id, kr) || {}, ks = per[s.id][kr];
      ruang.push({ slot: s, kunci: kr, rombel: pwNamaRuang_(kr, rb), ruang: ef.ruang || '', pengawas: ef.namaPengawas || '',
        mapel: s.namaMapel || (ks[0] && pm[ks[0].idMapel] ? pm[ks[0].idMapel].namaMapel : s.kode), idMapel: ks.map(function(k) { return k.idMapel; }), peserta: peserta(kr) });
    });
  });
  var kop = {};
  try { kop = kwKop_(); } catch (e1) {}
  var judul = m.jenis === 'UTS' || m.jenis === 'UAS' ? ujJudul_(m.jenis, m.smt) : m.nama;
  var tahun = '';
  try { tahun = absSim_().tahun || ''; } catch (e2) {}
  return { m: m, slot: slot, ruang: ruang, kop: kop, judul: judul, tahun: tahun, rb: rb, pm: pm };
}

// Dokumen F4 berkop; logo dimuat sekali per dokumen (kelas CSS), halaman dipisah .hal
// v1.103.1: logo bawaan aplikasi (web) bila LOGO KOP di pengaturan kosong; disimpan di cache 6 jam
function kluLogoBawaan_() {
  if (typeof LOGO_KOP_B64 !== 'undefined' && LOGO_KOP_B64) return LOGO_KOP_B64;   // v1.149.0: logo bawaan ikut kode (tanpa unduh)
  var ch = CacheService.getScriptCache(), ada = ch.get('klu_logo');
  if (ada) return ada;
  try {
    var r = UrlFetchApp.fetch('https://pkbm-tunasharapan.github.io/elearning-pkbmth/assets/assets/logo_kop.png', { muteHttpExceptions: true });
    if (r.getResponseCode() !== 200) return '';
    var b64 = Utilities.base64Encode(r.getBlob().getBytes());
    try { ch.put('klu_logo', b64, 21600); } catch (e1) {}
    return b64;
  } catch (e) { return ''; }
}
// halaman: string, atau {html, tanpaKop} (mis. cover). c.draf: tanda air "DRAF".
function kluDok_(c, halaman, lanskap) {
  var k = c.kop || {};
  if (!k.logo) { k = JSON.parse(JSON.stringify(k)); k.logo = kluLogoBawaan_(); }
  var css = '@page{size:' + (lanskap ? '330mm 215mm' : '215mm 330mm') + ';margin:12mm}body{font-family:Arial,Helvetica,sans-serif;font-size:10.5pt;color:#111;line-height:1.35}' +
    '.hal{page-break-after:always}.hal:last-child{page-break-after:auto}' +
    'table.kop{width:100%;border-collapse:collapse;border-bottom:2.5px double #111;margin-bottom:8px}table.kop td{vertical-align:middle;text-align:center;padding:0 0 4px}' +
    '.lg{width:62px;height:62px;background-size:contain;background-repeat:no-repeat;background-position:center;-webkit-print-color-adjust:exact;print-color-adjust:exact}' +
    '.yy{font-size:10pt;font-weight:bold}.lb{font-size:14pt;font-weight:bold}.kc{font-size:8.5pt}' +
    '.jd{text-align:center;font-weight:bold;font-size:12pt;margin:4px 0 2px}.sj{text-align:center;font-size:10pt;margin-bottom:8px}' +
    'table.id{border-collapse:collapse;margin-bottom:8px}table.id td{padding:1px 6px 1px 0;font-size:10pt;vertical-align:top}' +
    'table.g{width:100%;border-collapse:collapse}table.g th,table.g td{border:1px solid #333;padding:4px 5px;font-size:9.5pt;vertical-align:middle}table.g th{background:#e8e8e8}' +
    '.c{text-align:center}.r{text-align:right}.p{text-align:justify;margin:6px 0}.gs{border-bottom:1px dotted #333;height:20px}' +
    'table.tt{width:100%;margin-top:14px;border-collapse:collapse}table.tt td{width:50%;text-align:center;vertical-align:top;font-size:10.5pt;padding:0}' +
    '.kk{font-size:8pt;color:#555;margin-top:6px}' +
    (k.logo ? '.lg{background-image:url(data:image/png;base64,' + k.logo + ')}' : '');
  // v1.102.2: kop kerucut terbalik (baris terpanjang di atas) dan tidak terpotong/terlipat:
  // ukuran huruf baris keterangan disesuaikan agar baris terpanjang muat satu baris di kolom tengah.
  var baris = (k.baris || []).map(String).filter(function(b) { return b.trim(); }).sort(function(a, b) { return b.length - a.length; });
  var lebarMm = (lanskap ? 306 : 191) - 40, terpanjang = baris.length ? baris[0].length : 0;
  var ptKc = terpanjang ? Math.max(6, Math.min(9, lebarMm / (terpanjang * 0.19))) : 8.5;
  var kopHtml = '<table class="kop"><tr><td style="width:70px">' + (k.logo ? '<div class="lg"></div>' : '') + '</td><td>' +
    (k.yayasan ? '<div class="yy">' + kluE_(String(k.yayasan).toUpperCase()) + '</div>' : '') +
    '<div class="lb">' + kluE_(String(k.nama || 'PKBM').toUpperCase()) + '</div>' +
    baris.map(function(b) { return '<div class="kc" style="font-size:' + ptKc.toFixed(1) + 'pt;white-space:nowrap">' + kluE_(b) + '</div>'; }).join('') + '</td><td style="width:70px"></td></tr></table>';
  var draf = c.draf ? '<div style="position:fixed;top:40%;left:0;right:0;text-align:center;font-size:110pt;font-weight:bold;color:#d0d0d0;transform:rotate(-30deg);-webkit-transform:rotate(-30deg);z-index:-1">DRAF</div>' : '';
  var isi = halaman.map(function(h) { return typeof h === 'object' && h ? '<div class="hal" style="position:relative">' + draf + h.html + '</div>' : '<div class="hal" style="position:relative">' + draf + kopHtml + h + '</div>'; }).join('');
  return ttdKsSisip_('<html><head><meta charset="utf-8"><style>' + css + '</style></head><body>' + isi + '</body></html>');
}
function kluPdf_(html, nama) {
  return { nama: nama, b64: Utilities.base64Encode(Utilities.newBlob(html, 'text/html', 'dok.html').getAs('application/pdf').getBytes()) };
}
function kluIdentitas_(c, r) {
  var s = r.slot;
  return '<table class="id">' +
    '<tr><td>Mata pelajaran</td><td>: <b>' + kluE_(r.mapel) + '</b></td><td style="width:20mm"></td><td>Rombel / ruang</td><td>: <b>' + kluE_(r.rombel) + '</b>' + (r.ruang ? ' · ' + kluE_(r.ruang) : '') + '</td></tr>' +
    '<tr><td>Hari, tanggal</td><td>: ' + kluE_(kluTgl_(s.tanggal)) + '</td><td></td><td>Waktu</td><td>: ' + kluE_(s.jam) + ' – ' + kluE_(kluJamSelesai_(s.jam, s.durasi)) + ' (' + s.durasi + ' menit)</td></tr>' +
    '</table>';
}
// Tanda tangan: kiri "Mengetahui, Kepala" (cap & ttd KS otomatis), kanan pembuat (tempat, tanggal, jabatan, nama).
function kluTtdKs_(c, pembuatJabatan, pembuatNama, tanggal) {
  var k = c.kop || {};
  var ks = k.kepala ? ttdKsNama_('<b><u>' + kluE_(k.kepala) + '</u></b>') : '<b><u>..............................</u></b>';
  var tgl = tanggal ? kluTgl_(tanggal).replace(/^[^,]+,\s*/, '') : '..............................';
  return '<table class="tt"><tr><td>Mengetahui,<br>Kepala ' + kluE_(k.nama || 'PKBM') + '<br><br><br><br>' + ks + '</td>' +
    '<td>' + kluE_(k.kota ? k.kota + ', ' : '') + kluE_(tgl) + '<br>' + kluE_(pembuatJabatan || 'Pengawas') + ',<br><br><br><br><b><u>' + kluE_(pembuatNama || '..............................') + '</u></b></td></tr></table>';
}

// 01 daftar hadir peserta: tanda tangan zig-zag (ganjil kiri, genap kanan)
function kluHadir_(c) {
  return kluDok_(c, c.ruang.map(function(r) {
    var rows = r.peserta.map(function(w, i) {
      var no = i + 1;
      return '<tr><td class="c">' + no + '</td><td>' + kluE_(w.nisn || '-') + '</td><td>' + kluE_(w.nama) + '</td>' +
        '<td style="width:24%">' + (no % 2 ? no + '. ' : '') + '</td><td style="width:24%">' + (no % 2 ? '' : no + '. ') + '</td><td style="width:11%"></td></tr>';
    });
    for (var x = r.peserta.length; x < r.peserta.length + 3; x++) rows.push('<tr><td class="c">' + (x + 1) + '</td><td></td><td></td><td>' + ((x + 1) % 2 ? (x + 1) + '. ' : '') + '</td><td>' + ((x + 1) % 2 ? '' : (x + 1) + '. ') + '</td><td></td></tr>');
    return '<div class="jd">DAFTAR HADIR PESERTA ' + kluE_(String(c.judul).toUpperCase()) + '</div><div class="sj">Tahun Pelajaran ' + kluE_(c.tahun) + '</div>' + kluIdentitas_(c, r) +
      '<table class="g"><tr><th style="width:7%">No</th><th style="width:14%">NISN</th><th>Nama peserta</th><th colspan="2">Tanda tangan</th><th>Ket.</th></tr>' + rows.join('') + '</table>' +
      '<p class="p">Jumlah peserta seharusnya: <b>' + r.peserta.length + '</b> orang · hadir: ........ orang · tidak hadir: ........ orang</p>' +
      kluTtdKs_(c, 'Pengawas', r.pengawas, r.slot.tanggal);
  }));
}

// 02 daftar hadir pengawas: satu halaman per hari
function kluPengawas_(c) {
  var perHari = {};
  c.ruang.forEach(function(r) { (perHari[r.slot.tanggal] = perHari[r.slot.tanggal] || []).push(r); });
  return kluDok_(c, Object.keys(perHari).sort().map(function(t) {
    var rows = perHari[t].map(function(r, i) {
      return '<tr><td class="c">' + (i + 1) + '</td><td class="c">' + kluE_(r.slot.jam) + '–' + kluE_(kluJamSelesai_(r.slot.jam, r.slot.durasi)) + '</td><td>' + kluE_(r.mapel) + '</td>' +
        '<td>' + kluE_(r.rombel) + (r.ruang ? '<br>' + kluE_(r.ruang) : '') + '</td><td>' + kluE_(r.pengawas || '') + '</td><td style="width:18%">' + (i + 1) + '.</td></tr>';
    });
    return '<div class="jd">DAFTAR HADIR PENGAWAS ' + kluE_(String(c.judul).toUpperCase()) + '</div><div class="sj">Tahun Pelajaran ' + kluE_(c.tahun) + '</div>' +
      '<table class="id"><tr><td>Hari, tanggal</td><td>: <b>' + kluE_(kluTgl_(t)) + '</b></td></tr></table>' +
      '<table class="g"><tr><th style="width:6%">No</th><th style="width:15%">Waktu</th><th>Mata pelajaran</th><th>Rombel / ruang</th><th>Nama pengawas</th><th>Tanda tangan</th></tr>' + rows.join('') + '</table>' +
      kluTtdKs_(c, 'Panitia', '', t);
  }));
}

// 03 berita acara pelaksanaan
function kluBa_(c) {
  return kluDok_(c, c.ruang.map(function(r) {
    var s = r.slot, g = function(n) { var o = ''; for (var i = 0; i < n; i++) o += '<div class="gs"></div>'; return o; };
    return '<div class="jd">BERITA ACARA PELAKSANAAN ' + kluE_(String(c.judul).toUpperCase()) + '</div><div class="sj">Tahun Pelajaran ' + kluE_(c.tahun) + '</div>' +
      '<p class="p">Pada hari ini <b>' + kluE_(kluTgl_(s.tanggal)) + '</b>, telah diselenggarakan ' + kluE_(c.judul) + ' secara tertulis (luring) di ' + kluE_((c.kop || {}).nama || 'PKBM') + ', dengan keterangan sebagai berikut:</p>' +
      '<table class="id">' +
      '<tr><td>1. Mata pelajaran</td><td>: <b>' + kluE_(r.mapel) + '</b></td></tr>' +
      '<tr><td>2. Rombel / ruang</td><td>: ' + kluE_(r.rombel) + (r.ruang ? ' · ' + kluE_(r.ruang) : '') + '</td></tr>' +
      '<tr><td>3. Waktu</td><td>: pukul ' + kluE_(s.jam) + ' s.d. ' + kluE_(kluJamSelesai_(s.jam, s.durasi)) + ' (' + s.durasi + ' menit)</td></tr>' +
      '<tr><td>4. Jumlah peserta seharusnya</td><td>: <b>' + r.peserta.length + '</b> orang</td></tr>' +
      '<tr><td>5. Jumlah peserta hadir</td><td>: ........ orang</td></tr>' +
      '<tr><td>6. Jumlah peserta tidak hadir</td><td>: ........ orang</td></tr>' +
      '<tr><td>7. Nama peserta tidak hadir</td><td>: ....................................................................................</td></tr>' +
      '</table>' +
      '<p class="p"><b>Catatan selama pelaksanaan ujian:</b></p>' + g(6) +
      '<p class="p">Demikian berita acara ini dibuat dengan sebenarnya untuk dapat dipergunakan sebagaimana mestinya.</p>' +
      kluTtdKs_(c, 'Pengawas', r.pengawas, s.tanggal);
  }));
}

// 04 berita acara serah terima naskah soal & lembar jawaban
function kluSerah_(c) {
  return kluDok_(c, c.ruang.map(function(r) {
    var s = r.slot, n = r.peserta.length;
    var tabel = function(baris) {
      return '<table class="g"><tr><th style="width:6%">No</th><th>Uraian</th><th style="width:16%">Jumlah</th><th style="width:22%">Keadaan</th></tr>' + baris + '</table>';
    };
    return '<div class="jd">BERITA ACARA SERAH TERIMA NASKAH SOAL</div><div class="jd" style="font-size:11pt;margin-top:0">' + kluE_(String(c.judul).toUpperCase()) + '</div>' +
      '<div class="sj">Tahun Pelajaran ' + kluE_(c.tahun) + '</div>' + kluIdentitas_(c, r) +
      '<p class="p"><b>A. Sebelum ujian</b> — panitia menyerahkan kepada pengawas ruang:</p>' +
      tabel('<tr><td class="c">1</td><td>Naskah soal</td><td class="c">' + n + ' + ..... cadangan</td><td>Amplop tersegel / tidak *</td></tr>' +
        '<tr><td class="c">2</td><td>Lembar jawaban</td><td class="c">' + n + ' + ..... cadangan</td><td>Lengkap / tidak *</td></tr>' +
        '<tr><td class="c">3</td><td>Daftar hadir peserta & berita acara pelaksanaan</td><td class="c">1 berkas</td><td>Lengkap / tidak *</td></tr>') +
      '<table class="tt"><tr><td>Yang menyerahkan,<br>Panitia<br><br><br><br><b><u>..............................</u></b></td><td>Yang menerima,<br>Pengawas<br><br><br><br><b><u>' + kluE_(r.pengawas || '..............................') + '</u></b></td></tr></table>' +
      '<p class="p" style="margin-top:14px"><b>B. Setelah ujian</b> — pengawas ruang mengembalikan kepada panitia:</p>' +
      tabel('<tr><td class="c">1</td><td>Lembar jawaban terisi</td><td class="c">........</td><td>Dimasukkan amplop & disegel</td></tr>' +
        '<tr><td class="c">2</td><td>Naskah soal (terpakai & sisa)</td><td class="c">........</td><td>Lengkap / tidak *</td></tr>' +
        '<tr><td class="c">3</td><td>Daftar hadir peserta & berita acara pelaksanaan</td><td class="c">1 berkas</td><td>Sudah ditandatangani</td></tr>') +
      '<table class="tt"><tr><td>Yang menyerahkan,<br>Pengawas<br><br><br><br><b><u>' + kluE_(r.pengawas || '..............................') + '</u></b></td><td>Yang menerima,<br>Panitia<br><br><br><br><b><u>..............................</u></b></td></tr></table>' +
      '<div class="kk">* coret yang tidak perlu. Serah terima pada ' + kluE_(kluTgl_(s.tanggal)) + ', pukul ......... (sebelum) dan pukul ......... (sesudah).</div>';
  }));
}

// Pasangan naskah: slot x mapel e-learning (tanpa ganda bila satu rombel terbagi beberapa unit)
function kluNaskahDaftar_(c) {
  var out = [], ada = {};
  c.ruang.forEach(function(r) {
    r.idMapel.forEach(function(idM) {
      var k = r.slot.id + '|' + idM;
      if (ada[k]) return;
      ada[k] = true;
      var x = c.pm[String(idM)] || {};
      var dasar = kluNamaBerkas_(r.slot.tanggal + '_' + (x.namaMapel || r.mapel) + '_' + (x.namaRombel || r.rombel.split(' · ')[0]));
      out.push({ kode: 'naskah|' + r.slot.id + '|' + idM, nama: '05_Naskah_Soal/' + dasar + '.pdf' });
      out.push({ kode: 'kunci|' + r.slot.id + '|' + idM, nama: '06_Kunci_Jawaban/Kunci_' + dasar + '.pdf' });
    });
  });
  return out;
}

// bagian kosong -> daftar berkas; selain itu -> {nama, b64} satu berkas
function waStafMasaKelengkapan(token, idMasa, bagian) {
  var p = stafDariToken_(token);
  muWajib_(p);
  var m = muCari_(idMasa);
  if (m.status !== 'Ditetapkan') throw new Error('Tetapkan masa ujian dulu agar jadwal, ruang, dan pengawas final.');
  bagian = String(bagian || '');
  if (bagian.indexOf('naskah|') === 0 || bagian.indexOf('kunci|') === 0) {
    var a = bagian.split('|');
    var r0 = waStafMasaNaskah(token, m.id, a[1], a[2], a[0] === 'kunci');
    return { nama: r0.nama, b64: r0.b64 };
  }
  var c = kluKonteks_(m);
  if (!bagian) {
    try { catat_(p.peran, '', p.nama, 'Unduh kelengkapan ujian', m.id + ' ' + m.nama + ' · ' + c.ruang.length + ' ruang', 'OK'); } catch (e) {}
    // nama ZIP: <jenis ujian>_<unit>_<tahun ajaran> (mis. UAS_Karangjalak_2026-2027); tanpa unit -> <jenis>_<nama masa>_<tahun>
    var jenis = { UTS: 'UTS', UAS: 'UAS', UPK: 'UPK', TRYOUT: 'Tryout', LAIN: 'Ujian_Lainnya' }[m.jenis] || m.jenis;
    var unit = (m.peserta.mode === 'unit' ? m.peserta.unit || [] : []).map(function(u) { try { return typeof ubNamaKunci_ === 'function' ? ubNamaKunci_(u) : u; } catch (eU) { return u; } })
      .map(function(u) { return String(u || '').replace(/^unit\s+/i, ''); }).filter(String);
    var zip = kluNamaBerkas_(jenis + '_' + (unit.length ? unit.join('_') : m.nama) + (c.tahun ? '_' + String(c.tahun).replace(/\//g, '-') : '')) + '.zip';
    return { masa: m.nama, zip: zip, ruang: c.ruang.length, berkas: KLU.BAGIAN.concat(kluNaskahDaftar_(c)) };
  }
  var b = KLU.BAGIAN.filter(function(x) { return x.kode === bagian; })[0];
  if (!b) throw new Error('Bagian kelengkapan tidak dikenal.');
  var html = bagian === 'hadir' ? kluHadir_(c) : bagian === 'pengawas' ? kluPengawas_(c) : bagian === 'ba' ? kluBa_(c) : kluSerah_(c);
  return kluPdf_(html, b.nama);
}
