// ============================================================================
// PENAWARAN KERJA SAMA MITRA LEMBAGA (MoU) (v1.144.0)
// Admin / Kepala Sekolah / Bendahara mengisi data LEMBAGA tujuan (mis. pondok pesantren, LPK / P3MI) -> sistem menyusun SATU PDF:
//   1. Surat resmi penawaran kerja sama (bernomor, TTD Kepala)
//   2. Draft Nota Kesepahaman (MoU): para pihak, ruang lingkup, hak & kewajiban, tata cara, larangan, data pribadi, jangka waktu, dst.
//   3. Lampiran MoU: skema pendapatan promotor - DIAMBIL dari aturan referral yang berlaku (cashback, selisih biaya resmi,
//      n% biaya pendidikan / selisih di atas bawaan, minimal penarikan) sehingga sama dengan perhitungan saldo di aplikasi.
// -> dikirim otomatis ke email lembaga (lampiran PDF), disimpan di folder referral, tercatat di tab PENAWARAN MITRA.
// ============================================================================
var PM = {
  TAB: 'PENAWARAN MITRA',
  HDR: ['ID', 'NOMOR', 'WAKTU', 'JENIS LEMBAGA', 'NAMA LEMBAGA', 'LEGALITAS', 'ALAMAT', 'PIMPINAN', 'JABATAN', 'EMAIL', 'HP', 'MASA (BULAN)',
    'CATATAN', 'SKEMA', 'STATUS', 'BERKAS', 'DIBUAT OLEH', 'PERAN', 'KETERANGAN',
    'MOU SAH', 'TANGGAL SAH', 'CARA SETUJU'],   // v1.147.0: PDF Nota Kesepahaman sah (tanggal = saat dijadikan mitra)
  JENIS: ['Pondok Pesantren', 'LPK / P3MI (PJTKI)', 'Yayasan / Lembaga Sosial', 'Perusahaan', 'Lembaga Lainnya'],
  MASA: [6, 12, 24, 36],
  ROMAWI: ['I', 'II', 'III', 'IV', 'V', 'VI', 'VII', 'VIII', 'IX', 'X', 'XI', 'XII']
};

function pmTab_() {
  // Rancangan 04: data di Supabase (lembar tiruan, IndukDua.gs). Pembaca & penulis di bawah tidak berubah.
  var tiruan = typeof in2LembarUntuk_ === 'function' ? in2LembarUntuk_(PM.TAB) : null;
  if (tiruan) return tiruan;
  var ss = SpreadsheetApp.getActiveSpreadsheet(), sh = ss.getSheetByName(PM.TAB);
  if (!sh) {
    sh = ss.insertSheet(PM.TAB);
    sh.getRange(1, 1, 1, PM.HDR.length).setValues([PM.HDR]).setFontWeight('bold');
    sh.setFrozenRows(1);
    sh.getRange(2, 1, 1000, PM.HDR.length).setNumberFormat('@');
  } else if (sh.getLastColumn() < PM.HDR.length) {
    var ada = sh.getLastColumn();
    sh.getRange(1, ada + 1, 1, PM.HDR.length - ada).setValues([PM.HDR.slice(ada)]).setFontWeight('bold');
  }
  return sh;
}
function pmBaca_() {
  var sh = pmTab_(), n = sh.getLastRow() - 1, out = [];
  if (n < 1) return out;
  sh.getRange(2, 1, n, PM.HDR.length).getValues().forEach(function(r, i) {
    var o = { _baris: i + 2 };
    PM.HDR.forEach(function(h, j) { o[h] = r[j] instanceof Date ? Utilities.formatDate(r[j], absTz_(), 'yyyy-MM-dd HH:mm') : String(r[j] === null ? '' : r[j]); });
    if (o['ID']) out.push(o);
  });
  return out;
}
function pmEsc_(s) { return String(s === undefined || s === null ? '' : s).replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;'); }
function pmRp_(n) { return 'Rp' + String(Math.round(Number(n) || 0)).replace(/\B(?=(\d{3})+(?!\d))/g, '.'); }
function pmTerbilangBulan_(n) { return { 6: 'enam', 12: 'dua belas', 24: 'dua puluh empat', 36: 'tiga puluh enam' }[n] || String(n); }

// ---------- skema pendapatan (aturan referral berlaku) ----------
function pmSkema_() {
  var at = rlAturan_(), rf = rfAturan_(), persen = 10;
  try { persen = rfSbPersen_(); } catch (e) {}
  return { cashback: at.cashback, resmiDaftar: at.resmiDaftar, didik: at.didik, persen: persen, minTarik: Number(rf.minTarik) || 0,
    usia: RL.USIA, bulanBatas: RL.BULAN_BATAS };
}
// Contoh perhitungan untuk lampiran (Paket C).
function pmContoh_(s) {
  var dik = Number(s.didik.C) || 0, lebihDaftar = 50000, lebihDidik = 250000;
  return [
    { kasus: 'Pendaftar usia sekolah, mendaftar sebelum September (tanpa biaya pendidikan); biaya pendaftaran resmi ' + pmRp_(s.resmiDaftar) + ' lunas',
      rincian: 'Cashback ' + pmRp_(s.cashback), jumlah: s.cashback },
    { kasus: 'Pendaftar dikenai biaya pendidikan Paket C sesuai bawaan ' + pmRp_(dik) + ' (dibayar lunas); biaya pendaftaran resmi lunas',
      rincian: 'Cashback ' + pmRp_(s.cashback) + ' + ' + s.persen + '% × ' + pmRp_(dik) + ' = ' + pmRp_(s.cashback) + ' + ' + pmRp_(dik * s.persen / 100),
      jumlah: s.cashback + Math.round(dik * s.persen / 100) },
    { kasus: 'Promotor memasang biaya pendaftaran ' + pmRp_(s.resmiDaftar + lebihDaftar) + ' dan biaya pendidikan ' + pmRp_(dik + lebihDidik) + ' (keduanya lunas)',
      rincian: 'Cashback ' + pmRp_(s.cashback) + ' + selisih pendaftaran ' + pmRp_(lebihDaftar) + ' + selisih biaya pendidikan ' + pmRp_(lebihDidik) + ' (tanpa ' + s.persen + '%)',
      jumlah: s.cashback + lebihDaftar + lebihDidik }
  ];
}

// ---------- isi dokumen ----------
function pmKonteks_(jenis) {
  if (/pesantren/i.test(jenis)) return { sasaran: 'santri, alumni, dan masyarakat di lingkungan pondok pesantren', manfaat: 'memperoleh ijazah pendidikan kesetaraan (Paket A, Paket B, dan Paket C) yang diakui negara tanpa mengganggu kegiatan kepesantrenan, melalui pembelajaran yang jadwalnya dapat disesuaikan dengan kegiatan pondok' };
  if (/LPK|P3MI|PJTKI/i.test(jenis)) return { sasaran: 'peserta pelatihan, calon Pekerja Migran Indonesia, dan alumni', manfaat: 'memenuhi persyaratan pendidikan formal melalui pendidikan kesetaraan (Paket A, Paket B, dan Paket C) yang diakui negara, dengan proses pembelajaran dan penilaian sesuai ketentuan' };
  if (/perusahaan/i.test(jenis)) return { sasaran: 'karyawan beserta keluarganya', manfaat: 'menyetarakan dan melanjutkan pendidikan melalui pendidikan kesetaraan (Paket A, Paket B, dan Paket C) dengan jadwal yang fleksibel di luar jam kerja' };
  return { sasaran: 'anggota, binaan, dan masyarakat di lingkungan lembaga', manfaat: 'memperoleh layanan pendidikan kesetaraan (Paket A, Paket B, dan Paket C) yang diakui negara' };
}
function pmCss_() {
  return '<style>body{font-family:"Times New Roman",Times,serif;font-size:11.5pt;color:#111;line-height:1.45}table{border-collapse:collapse;width:100%}table.ident td{vertical-align:top;padding:1px 0}table.ident td.lb{width:72px;white-space:nowrap}table.ident td.tt{width:12px;text-align:center}' +
    'td,th{padding:3px 6px;vertical-align:top}.b td,.b th{border:1px solid #444}.r{text-align:right}.c{text-align:center}' +
    'h2{text-align:center;font-size:13pt;margin:6px 0 2px}h3{text-align:center;font-size:11.5pt;margin:12px 0 4px}.sub{text-align:center;font-size:10.5pt;margin-bottom:10px}' +
    '.hal{page-break-before:always}p{margin:5px 0;text-align:justify}ol,ul{margin:3px 0 3px 0;padding-left:22px}li{margin:2px 0;text-align:justify}' +
    '.mtr{border:1px dashed #777;width:70px;height:46px;margin:6px auto;font-size:8pt;color:#777;text-align:center;padding-top:12px}.kk{font-size:9.5pt;color:#333}' +
    '.sah{border:1.5px solid #15803d;color:#15803d;border-radius:6px;width:150px;margin:8px auto;padding:6px 4px;font-size:9pt;font-weight:bold}' +
    'table.pihak td{padding:1px 4px;vertical-align:top}table.pihak td.no{width:22px}table.pihak td.lb{width:140px;white-space:nowrap}table.pihak td.tt{width:8px;padding:1px 0}' +
    '.wm{position:fixed;top:50%;left:50%;width:110mm;height:110mm;margin:-55mm 0 0 -55mm;opacity:.07;z-index:-1;text-align:center}.wm img{width:110mm;height:110mm;object-fit:contain}' +
    '.sahpita{border:1px solid #15803d;color:#15803d;text-align:center;font-size:9pt;font-weight:bold;padding:3px;margin-bottom:8px}</style>';
}
// x: data penawaran {nomor, tanggal, jenis, lembaga, legalitas, alamat, pimpinan, jabatan, email, hp, masa, catatan}, s: skema, oleh: staf
// v1.147.0: sah = {tanggal: 'yyyy-MM-dd', cara, ket, idMitra, oleh} -> NOTA KESEPAHAMAN SAH (tanpa surat & tanda DRAFT),
// bertanggal saat "Jadikan Mitra Promotor"; PIHAK KEDUA menyatakan bersedia secara elektronik (lisan/chat/email tercatat).
// v1.148.0: baris identitas para pihak: no | label | : | isi (isi panjang turun sejajar, tidak di bawah titik dua)
function pmBarisPihak_(no, label, isiHtml) {
  return '<tr><td class="no">' + no + '</td><td class="lb">' + label + '</td><td class="tt">:</td><td>' + isiHtml + '</td></tr>';
}
// Identitas PKBM dari baris kop (PENGATURAN > KOP KWITANSI), dipisah: Alamat, Izin operasional, Akta notaris, SK Kemenkumham.
// Contoh kop: "Ijin Ops. 400.3.3.1/ 1990/Opr.PKBM/BPNF, Akta Notaris Saleh Bafadal, SH. No 37 ..., SK KEMENKUMHAM NOMOR AHU-..., Sekretariat : Jl. ..., eMail : ..."
function pmIdentitasPkbm_(k) {
  // v1.159.2: tiap baris kop & tiap bagian yang dipisah "•" = batas tegas (" | "), agar keterangan tanpa label
  // (mis. alamat di baris terakhir) tidak ikut terambil ke keterangan sebelumnya
  var t = (k.baris || []).map(function(b) { return String(b).split(/\s*•\s*/).join(' | '); }).join(' | ').replace(/\s+/g, ' ').trim();
  var batas = '(?=\\s*\\||,\\s*(?:I[jz]in\\b|Akta\\b|SK\\b|Sekretariat\\b|Alamat\\b|e-?mail\\b|Telp\\b|Tlp\\b|HP\\b|NPSN\\b|Website\\b)|$)';
  var ambil = function(pola) { var m = new RegExp(pola + '\\s*:?\\s*(.+?)' + batas, 'i').exec(t); return m ? m[1].replace(/[\s,]+$/, '').trim() : ''; };
  var izin = ambil('\\bI[jz]in\\s+Op(?:s|erasional)?\\.?');
  var akta = ambil('\\bAkta\\s+(?:Pendirian\\s+)?(?:Notaris)?');
  var sk = ambil('\\bSK\\s+(?:KEMENKUMHAM|KEMENKUM\\s*HAM|MENKUMHAM)(?:\\s+(?:NOMOR|NO\\.?))?');
  var alamat = ambil('\\b(?:Sekretariat|Alamat)') || String(k.alamat || '').trim();
  var out = [];
  if (alamat) out.push(['Alamat', alamat]);
  if (izin) out.push(['Izin operasional', izin]);
  if (akta) out.push(['Akta notaris', akta]);
  if (sk) out.push(['SK Kemenkumham', /^AHU/i.test(sk) ? 'Nomor ' + sk : sk]);
  if (!out.length) out.push(['Alamat', t.replace(/ \| /g, ', ') || '-']);
  return out;
}
// v1.148.0: watermark logo lembaga samar di tengah SETIAP halaman (PDF dibuat Chromium: position:fixed diulang per halaman).
function pmWatermark_(k) {
  var b64 = (typeof LOGO_KOP_B64 !== 'undefined' && LOGO_KOP_B64) || (k && k.logo) || '';
  if (!b64) return '';
  return '<div class="wm"><img src="data:image/png;base64,' + b64 + '"></div>';
}
function pmCaraTeks_(c) { return { 'Lisan': 'lisan', 'Chat WhatsApp': 'chat WhatsApp', 'Balasan email': 'balasan email', 'Lainnya': 'cara lain' }[c] || String(c || '').toLowerCase(); }
function pmHariIndo_(iso) {
  var m = /^(\d{4})-(\d{2})-(\d{2})/.exec(String(iso || ''));
  return m ? ['Minggu', 'Senin', 'Selasa', 'Rabu', 'Kamis', 'Jumat', 'Sabtu'][new Date(Date.UTC(+m[1], +m[2] - 1, +m[3])).getUTCDay()] : '';
}
// tanggal berakhir: + masa bulan - 1 hari (mis. 15 Des 2026 + 12 bln -> 14 Des 2027)
function pmTglAkhir_(iso, bulan) {
  var m = /^(\d{4})-(\d{2})-(\d{2})/.exec(String(iso || ''));
  if (!m) return '';
  var d = new Date(Date.UTC(+m[1], +m[2] - 1 + Number(bulan || 0), +m[3]));
  if (d.getUTCDate() !== +m[3]) d = new Date(Date.UTC(d.getUTCFullYear(), d.getUTCMonth(), 0));   // 31 -> akhir bulan
  d = new Date(d.getTime() - 86400000);
  return d.toISOString().slice(0, 10);
}
function pmTerbilang_(n) {
  var a = ['', 'satu', 'dua', 'tiga', 'empat', 'lima', 'enam', 'tujuh', 'delapan', 'sembilan', 'sepuluh', 'sebelas'];
  n = Math.floor(Number(n) || 0);
  if (n < 12) return a[n];
  if (n < 20) return pmTerbilang_(n - 10) + ' belas';
  if (n < 100) return pmTerbilang_(Math.floor(n / 10)) + ' puluh' + (n % 10 ? ' ' + pmTerbilang_(n % 10) : '');
  if (n < 200) return 'seratus' + (n - 100 ? ' ' + pmTerbilang_(n - 100) : '');
  if (n < 1000) return pmTerbilang_(Math.floor(n / 100)) + ' ratus' + (n % 100 ? ' ' + pmTerbilang_(n % 100) : '');
  if (n < 2000) return 'seribu' + (n - 1000 ? ' ' + pmTerbilang_(n - 1000) : '');
  return pmTerbilang_(Math.floor(n / 1000)) + ' ribu' + (n % 1000 ? ' ' + pmTerbilang_(n % 1000) : '');
}
function pmHtml_(x, s, oleh, sah) {
  var k = {};
  try { k = kwKop_(); } catch (e) {}
  var e = pmEsc_, kon = pmKonteks_(x.jenis), lem = k.nama || 'PKBM', kepala = k.kepala || '..............................';
  var tgl = rlTglIndo_(x.tanggal), kota = k.kota ? k.kota + ', ' : '';
  var ttdKs = function() {
    return '<br>Kepala ' + e(lem) + '<br><br><br><br>' + (k.kepala ? ttdKsNama_('<b><u>' + e(kepala) + '</u></b>') : '<b><u>' + e(kepala) + '</u></b>');
  };
  // 1. SURAT PENAWARAN
  var surat = rlKopHtml_() +
    '<table><tr><td style="width:66%;vertical-align:top;padding:0"><table class="ident">' +
    '<tr><td class="lb">Nomor</td><td class="tt">:</td><td>' + e(x.nomor) + '</td></tr>' +
    '<tr><td class="lb">Lampiran</td><td class="tt">:</td><td>1 (satu) berkas draft Nota Kesepahaman beserta lampirannya</td></tr>' +
    '<tr><td class="lb">Perihal</td><td class="tt">:</td><td><b>Penawaran Kerja Sama Kemitraan Layanan Pendidikan Kesetaraan</b></td></tr></table></td>' +
    '<td class="r" style="vertical-align:top">' + e(kota) + tgl + '</td></tr></table>' +
    '<p style="margin-top:12px">Kepada Yth.<br><b>' + e(x.jabatan) + ' ' + e(x.lembaga) + '</b><br>u.p. ' + e(x.pimpinan) + '<br>' + e(x.alamat) + '</p>' +
    '<p style="margin-top:10px">Dengan hormat,</p>' +
    '<p>Puji syukur kami panjatkan ke hadirat Tuhan Yang Maha Esa. Semoga Bapak/Ibu beserta seluruh keluarga besar ' + e(x.lembaga) + ' senantiasa dalam keadaan sehat dan sukses dalam menjalankan tugas.</p>' +
    '<p>' + e(lem) + ' adalah satuan pendidikan nonformal yang menyelenggarakan program pendidikan kesetaraan Paket A (setara SD), Paket B (setara SMP), dan Paket C (setara SMA) ' +
    'dengan pembelajaran tatap muka dan daring melalui aplikasi e-learning lembaga. Ijazah pendidikan kesetaraan memiliki hak eligibilitas yang sama dengan ijazah pendidikan formal ' +
    'sesuai Undang-Undang Nomor 20 Tahun 2003 tentang Sistem Pendidikan Nasional.</p>' +
    '<p>Sehubungan dengan hal tersebut, kami bermaksud menawarkan <b>kerja sama kemitraan</b> kepada ' + e(x.lembaga) + ' agar ' + e(kon.sasaran) + ' dapat ' + e(kon.manfaat) + '. ' +
    'Dalam kerja sama ini ' + e(x.lembaga) + ' berperan sebagai <b>mitra promotor</b> yang memperkenalkan program dan mendampingi pendaftaran melalui tautan pendaftaran resmi, ' +
    'serta memperoleh <b>imbalan</b> dari setiap peserta didik yang mendaftar dan melunasi biayanya sesuai skema terlampir.</p>' +
    '<p>Pokok-pokok penawaran kami:</p><ol>' +
    '<li>Pendaftaran peserta didik secara daring melalui tautan pendaftaran khusus milik mitra; seluruh pembayaran langsung ke rekening resmi lembaga.</li>' +
    '<li>Imbalan bagi mitra: cashback ' + pmRp_(s.cashback) + ' per peserta didik yang biaya pendaftarannya lunas, ditambah ' + s.persen + '% dari pembayaran biaya pendidikan ' +
    '(rincian lengkap pada Lampiran Nota Kesepahaman).</li>' +
    '<li>Saldo imbalan dapat dipantau langsung di aplikasi dan dicairkan ke rekening yang terdaftar.</li>' +
    '<li>Jangka waktu kerja sama ' + x.masa + ' (' + pmTerbilangBulan_(x.masa) + ') bulan dan dapat diperpanjang.</li></ol>' +
    (x.catatan ? '<p>' + e(x.catatan).replace(/\n/g, '<br>') + '</p>' : '') +
    '<p>Bersama surat ini kami lampirkan draft Nota Kesepahaman (MoU) beserta lampiran skema pendapatan sebagai bahan pertimbangan. ' +
    'Apabila Bapak/Ibu berkenan, kami siap melakukan audiensi untuk membahas dan menyempurnakan draft tersebut sebelum ditandatangani bersama. ' +
    'Konfirmasi dapat disampaikan dengan membalas email ini' + (oleh.hp ? ' atau menghubungi ' + e(oleh.nama) + ' (' + e(oleh.hp) + ')' : '') + '.</p>' +
    '<p>Demikian surat penawaran ini kami sampaikan. Atas perhatian dan kerja samanya kami ucapkan terima kasih.</p>' +
    '<table style="margin-top:16px"><tr><td style="width:50%"></td><td class="c">Hormat kami,' + ttdKs() + '</td></tr></table>';

  // 2. DRAFT MoU
  var pasal = [];
  var P = function(judul, isi) { pasal.push('<h3>Pasal ' + (pasal.length + 1) + '<br>' + judul + '</h3>' + isi); };
  var ol = function(l) { return '<ol>' + l.map(function(t) { return '<li>' + t + '</li>'; }).join('') + '</ol>'; };
  P('MAKSUD DAN TUJUAN', ol([
    'Nota Kesepahaman ini dimaksudkan sebagai landasan kerja sama PARA PIHAK dalam perluasan akses layanan pendidikan kesetaraan Paket A, Paket B, dan Paket C.',
    'Tujuan kerja sama ini adalah memberikan kesempatan kepada ' + e(kon.sasaran) + ' untuk ' + e(kon.manfaat) + '.']));
  P('RUANG LINGKUP', ol([
    'Sosialisasi dan promosi program pendidikan kesetaraan PIHAK PERTAMA di lingkungan PIHAK KEDUA.',
    'Pendampingan calon peserta didik dalam pendaftaran melalui tautan pendaftaran resmi milik PIHAK KEDUA.',
    'Fasilitasi tempat dan/atau waktu pembelajaran bila disepakati, tanpa mengurangi standar pembelajaran dan penilaian PIHAK PERTAMA.',
    'Pemberian imbalan kepada PIHAK KEDUA atas peserta didik yang mendaftar melalui PIHAK KEDUA sesuai Lampiran Nota Kesepahaman ini.']));
  P('HAK DAN KEWAJIBAN PIHAK PERTAMA', '<p>(1) PIHAK PERTAMA berhak:</p>' + ol([
    'menetapkan persyaratan, kelas/jenjang, dan biaya resmi pendidikan sesuai ketentuan lembaga dan peraturan perundang-undangan;',
    'menerima atau menolak calon peserta didik yang tidak memenuhi persyaratan, termasuk menyesuaikan kelas berdasarkan berkas yang diajukan;',
    'menerima seluruh pembayaran dari peserta didik melalui rekening resmi lembaga;',
    'melakukan evaluasi pelaksanaan kerja sama serta menangguhkan akun mitra apabila terjadi pelanggaran.']) +
    '<p>(2) PIHAK PERTAMA berkewajiban:</p>' + ol([
    'menyelenggarakan pembelajaran, penilaian, dan administrasi peserta didik sesuai standar nasional pendidikan;',
    'menyediakan tautan pendaftaran khusus dan akses aplikasi bagi PIHAK KEDUA untuk memantau pendaftar dan saldo imbalan;',
    'membayarkan imbalan kepada PIHAK KEDUA secara transparan sesuai Lampiran Nota Kesepahaman ini;',
    'menjaga kerahasiaan data PIHAK KEDUA dan peserta didik.']));
  P('HAK DAN KEWAJIBAN PIHAK KEDUA', '<p>(1) PIHAK KEDUA berhak:</p>' + ol([
    'memperoleh tautan pendaftaran khusus, materi sosialisasi, dan informasi program dari PIHAK PERTAMA;',
    'memantau status pendaftar dan saldo imbalan melalui aplikasi PIHAK PERTAMA;',
    'menerima imbalan sesuai Lampiran Nota Kesepahaman ini.']) +
    '<p>(2) PIHAK KEDUA berkewajiban:</p>' + ol([
    'menyampaikan informasi program, persyaratan, dan biaya secara benar dan sesuai materi resmi PIHAK PERTAMA;',
    'memastikan setiap calon peserta didik mendaftar melalui tautan resmi dan melakukan pembayaran langsung ke rekening resmi PIHAK PERTAMA;',
    'memeriksa kelengkapan dan kebenaran berkas calon peserta didik sebelum diteruskan kepada PIHAK PERTAMA;',
    'menunjuk satu orang perwakilan yang didaftarkan sebagai Mitra Promotor pada aplikasi PIHAK PERTAMA dan bertanggung jawab atas seluruh aktivitas akun tersebut;',
    'mendorong peserta didik yang didaftarkan untuk mengikuti pembelajaran dan penilaian hingga selesai.']));
  P('TATA CARA PENDAFTARAN DAN PEMBAYARAN', ol([
    'Calon peserta didik mendaftar melalui tautan pendaftaran PIHAK KEDUA dengan mengunggah berkas yang dipersyaratkan.',
    'PIHAK KEDUA meninjau berkas dan menetapkan biaya pendaftaran serta biaya pendidikan yang tidak boleh kurang dari biaya resmi/bawaan PIHAK PERTAMA.',
    'Pimpinan PIHAK PERTAMA memutuskan penerimaan. Calon peserta didik yang diterima memperoleh surat diterima dan rincian biaya melalui email.',
    'Seluruh pembayaran dilakukan dengan transfer ke rekening resmi PIHAK PERTAMA. PIHAK KEDUA <b>tidak diperkenankan menerima pembayaran tunai</b> dari calon peserta didik atas nama PIHAK PERTAMA.',
    'Bukti pembayaran diverifikasi oleh bendahara PIHAK PERTAMA sebelum imbalan dikreditkan.']));
  P('IMBALAN', ol([
    'PIHAK KEDUA berhak atas imbalan dari setiap peserta didik yang terdaftar melalui tautan PIHAK KEDUA dan telah melakukan pembayaran yang terverifikasi.',
    'Besaran, cara perhitungan, dan tata cara pencairan imbalan diatur dalam Lampiran yang merupakan bagian tidak terpisahkan dari Nota Kesepahaman ini.',
    'Imbalan dicairkan ke rekening atas nama pemilik akun Mitra Promotor yang ditunjuk PIHAK KEDUA. Pembagian imbalan di internal PIHAK KEDUA menjadi tanggung jawab PIHAK KEDUA.',
    'Kewajiban perpajakan atas imbalan menjadi tanggung jawab masing-masing pihak sesuai ketentuan peraturan perundang-undangan.']));
  P('LARANGAN', '<p>PIHAK KEDUA dilarang:</p>' + ol([
    'menjanjikan kelulusan, nilai, atau ijazah tanpa mengikuti proses pembelajaran dan penilaian yang berlaku;',
    'memungut biaya di luar ketentuan atau menerima pembayaran tunai atas nama PIHAK PERTAMA;',
    'memalsukan atau mengubah dokumen calon peserta didik;',
    'menggunakan nama, logo, dan atribut PIHAK PERTAMA di luar ruang lingkup Nota Kesepahaman ini tanpa persetujuan tertulis.']));
  P('KERAHASIAAN DAN PELINDUNGAN DATA PRIBADI', ol([
    'PARA PIHAK wajib menjaga kerahasiaan data pribadi calon peserta didik dan peserta didik sesuai Undang-Undang Nomor 27 Tahun 2022 tentang Pelindungan Data Pribadi.',
    'Data pribadi hanya digunakan untuk keperluan pendaftaran dan layanan pendidikan dan tidak boleh diberikan kepada pihak lain tanpa persetujuan pemilik data.',
    'Kewajiban kerahasiaan tetap berlaku setelah Nota Kesepahaman ini berakhir.']));
  P('JANGKA WAKTU', ol([
    sah ? 'Nota Kesepahaman ini berlaku selama ' + x.masa + ' (' + pmTerbilangBulan_(x.masa) + ') bulan, terhitung sejak tanggal ' + rlTglIndo_(sah.tanggal) + ' sampai dengan tanggal ' +
      rlTglIndo_(pmTglAkhir_(sah.tanggal, x.masa)) + ', dan dapat diperpanjang atas kesepakatan PARA PIHAK.'
      : 'Nota Kesepahaman ini berlaku selama ' + x.masa + ' (' + pmTerbilangBulan_(x.masa) + ') bulan sejak tanggal ditandatangani dan dapat diperpanjang atas kesepakatan PARA PIHAK.',
    'Peserta didik yang telah terdaftar sebelum Nota Kesepahaman berakhir tetap dilayani hingga selesai, dan imbalan atas pembayaran yang telah terverifikasi tetap menjadi hak PIHAK KEDUA.']));
  P('EVALUASI, SANKSI, DAN PENGAKHIRAN', ol([
    'PARA PIHAK melakukan evaluasi pelaksanaan kerja sama sekurang-kurangnya setiap 6 (enam) bulan.',
    'Pelanggaran terhadap Pasal 7 atau Pasal 8 dapat mengakibatkan teguran tertulis, penangguhan akun Mitra Promotor, penahanan imbalan atas transaksi yang bermasalah, hingga pengakhiran Nota Kesepahaman.',
    'Masing-masing pihak dapat mengakhiri Nota Kesepahaman ini dengan pemberitahuan tertulis sekurang-kurangnya 30 (tiga puluh) hari sebelumnya.']));
  P('KEADAAN KAHAR', ol([
    'Keadaan kahar adalah keadaan di luar kemampuan PARA PIHAK, antara lain bencana alam, wabah, kerusuhan, atau kebijakan pemerintah, yang menghambat pelaksanaan Nota Kesepahaman ini.',
    'Pihak yang mengalami keadaan kahar wajib memberitahukan secara tertulis paling lambat 14 (empat belas) hari sejak terjadinya, dan PARA PIHAK akan bermusyawarah untuk penyesuaiannya.']));
  P('PENYELESAIAN PERSELISIHAN', ol([
    'Perselisihan yang timbul dari Nota Kesepahaman ini diselesaikan secara musyawarah untuk mufakat.',
    'Apabila musyawarah tidak mencapai mufakat dalam 30 (tiga puluh) hari, PARA PIHAK sepakat menyelesaikannya melalui Pengadilan Negeri' + (k.kota ? ' ' + e(k.kota) : ' di wilayah kedudukan PIHAK PERTAMA') + '.']));
  P('PENUTUP', ol([
    'Hal-hal yang belum diatur dalam Nota Kesepahaman ini akan diatur kemudian dalam addendum yang disepakati dan ditandatangani PARA PIHAK.',
    sah ? 'Nota Kesepahaman ini disahkan pada tanggal ' + rlTglIndo_(sah.tanggal) + ' berdasarkan pernyataan kesediaan PIHAK KEDUA atas draft Nota Kesepahaman nomor ' + e(x.nomor) +
      '/MoU yang telah diterimanya, yang disampaikan melalui ' + e(pmCaraTeks_(sah.cara)) + (sah.ket ? ' (' + e(sah.ket) + ')' : '') + ' dan tercatat pada sistem PIHAK PERTAMA. ' +
      'Dokumen elektronik ini sah dan mengikat PARA PIHAK sesuai Undang-Undang Nomor 11 Tahun 2008 tentang Informasi dan Transaksi Elektronik beserta perubahannya.'
      : 'Nota Kesepahaman ini dibuat dalam rangkap 2 (dua), masing-masing bermeterai cukup dan mempunyai kekuatan hukum yang sama.',
    ].concat(sah ? ['Apabila diperlukan, PARA PIHAK dapat menandatangani salinan cetak Nota Kesepahaman ini di atas meterai tanpa mengubah tanggal berlakunya.'] : [])));
  var ttdKedua = function() {
    return sah ? 'PIHAK KEDUA<br>' + e(x.lembaga) + '<div class="sah">Menyatakan bersedia<br>melalui ' + e(pmCaraTeks_(sah.cara)) + '<br>' + rlTglIndo_(sah.tanggal) + '</div><b><u>' + e(x.pimpinan) + '</u></b><br>' + e(x.jabatan) : '';
  };
  var ttdPertama = function() { return 'PIHAK PERTAMA<br>' + e(lem) + '<br><br><br><br>' + (k.kepala ? ttdKsNama_('<b><u>' + e(kepala) + '</u></b>') : '<b><u>' + e(kepala) + '</u></b>') + '<br>Kepala'; };
  var ttdBersama = sah ? '<p style="margin-top:14px">' + e(k.kota ? k.kota + ', ' : '') + rlTglIndo_(sah.tanggal) + '</p><table style="margin-top:6px;page-break-inside:avoid"><tr><td class="c" style="width:50%">' + ttdKedua() +
    '</td><td class="c">' + ttdPertama() + '</td></tr></table>' : '<table style="margin-top:22px;page-break-inside:avoid"><tr><td class="c" style="width:50%">PIHAK KEDUA<br>' + e(x.lembaga) + '<div class="mtr">Meterai<br>Rp10.000</div><br><b><u>' + e(x.pimpinan) + '</u></b><br>' + e(x.jabatan) + '</td>' +
    '<td class="c">PIHAK PERTAMA<br>' + e(lem) + '<div class="mtr">Meterai<br>Rp10.000</div><br><b><u>' + e(kepala) + '</u></b><br>Kepala</td></tr></table>';
  var mou = (sah ? '<div class="sahpita">NOTA KESEPAHAMAN SAH · berlaku ' + rlTglIndo_(sah.tanggal) + ' s.d. ' + rlTglIndo_(pmTglAkhir_(sah.tanggal, x.masa)) +
    (sah.idMitra ? ' · Mitra ' + e(sah.idMitra) : '') + '</div>' : '<div class="hal"></div>') + '<h2>NOTA KESEPAHAMAN (MEMORANDUM OF UNDERSTANDING)</h2><div class="sub">ANTARA<br><b>' + e(String(lem).toUpperCase()) + '</b><br>DENGAN<br><b>' +
    e(String(x.lembaga).toUpperCase()) + '</b><br>TENTANG<br><b>KERJA SAMA KEMITRAAN LAYANAN PENDIDIKAN KESETARAAN</b><br>Nomor: ' + e(x.nomor) + '/MoU' + (sah ? '' : '<br><i>(DRAFT)</i>') + '</div>' +
    (sah ? '<p>Pada hari ini <b>' + pmHariIndo_(sah.tanggal) + '</b> tanggal <b>' + pmTerbilang_(sah.tanggal.slice(8, 10)) + '</b> bulan <b>' + rlTglIndo_(sah.tanggal).split(' ')[1] +
      '</b> tahun <b>' + pmTerbilang_(sah.tanggal.slice(0, 4)) + '</b> (' + rlTglIndo_(sah.tanggal) + '), yang bertanda tangan di bawah ini:</p>'
      : '<p>Pada hari ini ............... tanggal ............... bulan ............... tahun ............... , yang bertanda tangan di bawah ini:</p>') +
    // v1.148.0: identitas per baris (alamat, izin operasional, akta notaris, SK Kemenkumham dipisah); titik dua di kolom sendiri -> baris lanjutan sejajar
    '<table class="pihak">' +
    pmBarisPihak_('1.', 'Nama', '<b>' + e(kepala) + '</b>') + pmBarisPihak_('', 'Jabatan', 'Kepala ' + e(lem)) +
    pmIdentitasPkbm_(k).map(function(b) { return pmBarisPihak_('', b[0], e(b[1])); }).join('') +
    '<tr><td></td><td colspan="3">dalam hal ini bertindak untuk dan atas nama ' + e(lem) + ', selanjutnya disebut <b>PIHAK PERTAMA</b>.</td></tr>' +
    pmBarisPihak_('2.', 'Nama', '<b>' + e(x.pimpinan) + '</b>') + pmBarisPihak_('', 'Jabatan', e(x.jabatan) + ' ' + e(x.lembaga)) +
    pmBarisPihak_('', 'Jenis lembaga', e(x.jenis)) + (x.legalitas ? pmBarisPihak_('', 'Legalitas', e(x.legalitas)) : '') + pmBarisPihak_('', 'Alamat', e(x.alamat)) +
    '<tr><td></td><td colspan="3">dalam hal ini bertindak untuk dan atas nama ' + e(x.lembaga) + ', selanjutnya disebut <b>PIHAK KEDUA</b>.</td></tr></table>' +
    '<p>PIHAK PERTAMA dan PIHAK KEDUA selanjutnya secara bersama-sama disebut <b>PARA PIHAK</b>. PARA PIHAK terlebih dahulu menerangkan bahwa PIHAK PERTAMA adalah satuan pendidikan nonformal ' +
    'penyelenggara pendidikan kesetaraan, dan PIHAK KEDUA adalah lembaga berjenis ' + e(x.jenis) + ' yang memiliki ' + e(kon.sasaran) + '. Berdasarkan hal tersebut, PARA PIHAK sepakat mengadakan ' +
    'Nota Kesepahaman dengan ketentuan sebagai berikut:</p>' + pasal.join('') + ttdBersama;

  // 3. LAMPIRAN: SKEMA PENDAPATAN
  var contoh = pmContoh_(s);
  var lampiran = '<div class="hal"></div><p><b>LAMPIRAN</b><br>Nota Kesepahaman Nomor ' + e(x.nomor) + '/MoU</p><h2>SKEMA PENDAPATAN MITRA PROMOTOR</h2><div class="sub">' + e(x.lembaga) + '</div>' +
    '<p><b>A. Komponen imbalan</b></p><table class="b"><tr><th style="width:5%">No</th><th style="width:30%">Komponen</th><th>Ketentuan</th><th style="width:20%">Besaran</th></tr>' +
    '<tr><td class="c">1</td><td>Cashback pendaftaran</td><td>Diberikan satu kali untuk setiap peserta didik yang biaya pendaftarannya lunas dan terverifikasi.</td><td class="r">' + pmRp_(s.cashback) + ' / peserta</td></tr>' +
    '<tr><td class="c">2</td><td>Selisih biaya pendaftaran</td><td>Bila mitra menetapkan biaya pendaftaran di atas biaya resmi (' + pmRp_(s.resmiDaftar) + '), selisihnya menjadi hak mitra setelah lunas.</td><td class="r">Biaya ditetapkan − ' + pmRp_(s.resmiDaftar) + '</td></tr>' +
    '<tr><td class="c">3</td><td>Bagi hasil biaya pendidikan (biaya bawaan)</td><td>Bila mitra memakai biaya pendidikan bawaan: persentase dari <b>setiap</b> pembayaran biaya pendidikan yang terverifikasi (bertahap mengikuti cicilan).</td><td class="r">' + s.persen + '% × pembayaran</td></tr>' +
    '<tr><td class="c">4</td><td>Selisih biaya pendidikan (di atas bawaan)</td><td>Bila mitra menetapkan biaya pendidikan di atas bawaan: <b>tanpa</b> bagi hasil ' + s.persen + '%; mitra memperoleh selisih di atas bawaan. Pembayaran peserta menutup biaya bawaan lebih dahulu, kelebihannya dikreditkan kepada mitra.</td><td class="r">Biaya ditetapkan − bawaan</td></tr></table>' +
    '<p><b>B. Biaya resmi dan bawaan PIHAK PERTAMA</b></p><table class="b"><tr><th>Uraian</th><th style="width:25%">Paket A</th><th style="width:25%">Paket B</th><th style="width:25%">Paket C</th></tr>' +
    '<tr><td>Biaya pendaftaran resmi (minimal)</td><td class="r" colspan="3">' + pmRp_(s.resmiDaftar) + '</td></tr>' +
    '<tr><td>Biaya pendidikan bawaan (minimal)</td><td class="r">' + pmRp_(s.didik.A) + '</td><td class="r">' + pmRp_(s.didik.B) + '</td><td class="r">' + pmRp_(s.didik.C) + '</td></tr></table>' +
    '<p class="kk">Biaya pendidikan dikenakan kepada peserta didik yang berusia lebih dari ' + s.usia + ' tahun pada tahun mendaftar, atau yang mendaftar setelah bulan ke-' + s.bulanBatas +
    ' (Agustus). Peserta didik lain hanya dikenai biaya pendaftaran, sehingga imbalan mitra berupa cashback (dan selisih biaya pendaftaran bila ada).</p>' +
    '<p><b>C. Contoh perhitungan (Paket C)</b></p><table class="b"><tr><th style="width:5%">No</th><th>Keadaan</th><th style="width:34%">Perhitungan</th><th style="width:15%">Imbalan</th></tr>' +
    contoh.map(function(c, i) { return '<tr><td class="c">' + (i + 1) + '</td><td>' + e(c.kasus) + '</td><td>' + e(c.rincian) + '</td><td class="r"><b>' + pmRp_(c.jumlah) + '</b></td></tr>'; }).join('') + '</table>' +
    '<p><b>D. Pengkreditan dan pencairan</b></p>' + ol([
      'Imbalan dikreditkan otomatis ke saldo akun Mitra Promotor setiap kali pembayaran peserta didik diverifikasi bendahara PIHAK PERTAMA, dan dapat dipantau di aplikasi.',
      'Pembayaran peserta didik digabung lalu dialokasikan berurutan: biaya pendaftaran terlebih dahulu, kemudian biaya pendidikan.',
      'Saldo dapat dicairkan melalui menu penarikan di aplikasi dengan jumlah minimal ' + pmRp_(s.minTarik) + ' per pengajuan, ke rekening atas nama pemilik akun Mitra Promotor.',
      'Pembayaran yang dibatalkan, dikembalikan, atau ditolak saat verifikasi tidak menimbulkan imbalan.',
      'Besaran pada lampiran ini mengikuti ketentuan PIHAK PERTAMA pada tanggal ' + tgl + (sah ? ' sebagaimana tercantum dalam draft yang disetujui PIHAK KEDUA' : '') +
      '. Perubahan ketentuan diberitahukan secara tertulis dan tidak berlaku surut atas pembayaran yang telah terverifikasi.']) +
    (sah ? '<table style="margin-top:18px;page-break-inside:avoid"><tr><td class="c" style="width:50%">' + ttdKedua() + '</td><td class="c">' + ttdPertama() + '</td></tr></table>'
      : '<table style="margin-top:18px"><tr><td class="c" style="width:50%">PIHAK KEDUA<br><br><br><br><b><u>' + e(x.pimpinan) + '</u></b></td><td class="c">PIHAK PERTAMA<br><br><br><br><b><u>' + e(kepala) + '</u></b></td></tr></table>');
  return '<html><head><meta charset="utf-8">' + pmCss_() + '</head><body>' + pmWatermark_(k) + (sah ? '' : surat) + mou + lampiran + '</body></html>';
}

// ---------- data & validasi ----------
function pmBersih_(d) {
  d = d || {};
  var t = function(k, n) { return String(d[k] === undefined || d[k] === null ? '' : d[k]).trim().slice(0, n || 200); };
  var x = { jenis: t('jenis', 60), lembaga: t('lembaga', 150), legalitas: t('legalitas', 150), alamat: t('alamat', 300), pimpinan: t('pimpinan', 120),
    jabatan: t('jabatan', 80), email: t('email', 120).toLowerCase(), hp: t('hp', 30), masa: parseInt(d.masa, 10) || 12, catatan: t('catatan', 800) };
  if (PM.JENIS.indexOf(x.jenis) < 0) throw new Error('Pilih jenis lembaga.');
  if (x.lembaga.length < 3) throw new Error('Isi nama lembaga tujuan.');
  if (x.alamat.length < 10) throw new Error('Isi alamat lembaga dengan lengkap.');
  if (x.pimpinan.length < 3) throw new Error('Isi nama pimpinan / penanggung jawab lembaga.');
  if (x.jabatan.length < 3) throw new Error('Isi jabatan pimpinan (mis. Pengasuh, Direktur).');
  if (!emailValid_(x.email)) throw new Error('Isi alamat email lembaga yang valid. Penawaran dikirim ke email ini.');
  if (PM.MASA.indexOf(x.masa) < 0) throw new Error('Pilih jangka waktu kerja sama.');
  return x;
}
function pmNomor_(semua, tanggal) {
  var th = tanggal.slice(0, 4), n = semua.filter(function(r) { return String(r['WAKTU']).slice(0, 4) === th; }).length + 1;
  return ('00' + n).slice(-3) + '/PKS-MITRA/' + PM.ROMAWI[Number(tanggal.slice(5, 7)) - 1] + '/' + th;
}
function pmPdf_(x, s, oleh) {
  return rlPdf_(pmHtml_(x, s, oleh), 'Penawaran_Kerja_Sama_' + String(x.lembaga).replace(/[^A-Za-z0-9]+/g, '_').slice(0, 40));
}
function pmEmail_(x, blob, oleh) {
  var lem = rlLembaga_(), e = pmEsc_;
  var isi = 'Yth. ' + x.jabatan + ' ' + x.lembaga + ' (u.p. ' + x.pimpinan + '),\n\n' +
    'Bersama email ini ' + lem + ' menyampaikan surat penawaran kerja sama kemitraan layanan pendidikan kesetaraan (Paket A, B, dan C), ' +
    'beserta draft Nota Kesepahaman (MoU) dan lampiran skema pendapatan mitra, dalam satu berkas PDF terlampir (nomor ' + x.nomor + ').\n\n' +
    'Kami berharap dapat bertemu untuk membahas penawaran ini. Konfirmasi atau pertanyaan dapat disampaikan dengan membalas email ini' +
    (oleh.hp ? ' atau menghubungi ' + oleh.nama + ' (' + oleh.hp + ')' : '') + '.\n\nHormat kami,\n' + lem;
  var html = '<div style="font-family:Arial,sans-serif;font-size:14px;color:#222">' + e(isi).replace(/\n/g, '<br>') + '</div>';
  MailApp.sendEmail(x.email, 'Penawaran Kerja Sama Kemitraan - ' + lem, isi, { name: lem, htmlBody: html, attachments: [blob] });
}

// ---------- endpoint (Admin, Superadmin, Kepala Sekolah, Bendahara: IZN 'penawaranMitra') ----------
function waStafMouData(token) {
  var p = stafDariToken_(token), q = absPeran_(p);
  var k = {}, mitra = {};
  try { k = kwKop_(); } catch (e) {}
  try { mtrBaca_().forEach(function(m) { if (m['ID PENAWARAN'] && m['STATUS'] !== 'Ditolak') mitra[m['ID PENAWARAN']] = m; }); } catch (e2) {}
  return { jenis: PM.JENIS, masa: PM.MASA, skema: pmSkema_(), lembaga: { nama: k.nama || '', kepala: k.kepala || '' },
    bolehMitra: !!(q.admin || q.ks),   // v1.146.0: keputusan menjadi mitra hanya Admin / Kepala Sekolah
    riwayat: pmBaca_().reverse().slice(0, 200).map(function(r) {
      var m = mitra[r['ID']];
      return { id: r['ID'], nomor: r['NOMOR'], waktu: r['WAKTU'], jenis: r['JENIS LEMBAGA'], lembaga: r['NAMA LEMBAGA'], pimpinan: r['PIMPINAN'], jabatan: r['JABATAN'],
        email: r['EMAIL'], hp: r['HP'], status: r['STATUS'], keterangan: r['KETERANGAN'], oleh: r['DIBUAT OLEH'], adaBerkas: !!r['BERKAS'],
        mouSah: !!r['MOU SAH'], tanggalSah: r['TANGGAL SAH'] || '',
        mitra: m ? { id: m['ID'], status: m['STATUS'], belumPin: m['SANDI AWAL'] === 'Ya', terakhirMasuk: m['TERAKHIR MASUK'] } : null };
    }) };
}
// d: data lembaga + {pratinjau: bool, hpPengirim}. pratinjau -> hanya PDF (tidak disimpan / dikirim).
function waStafMouKirim(token, d) {
  var p = stafDariToken_(token);
  var x = pmBersih_(d), s = pmSkema_(), oleh = { nama: p.nama, peran: p.peran, hp: String((d || {}).hpPengirim || '').trim().slice(0, 30) };
  x.tanggal = absHariIni_();
  if (d && d.pratinjau) {
    x.nomor = '(nomor diberikan saat dikirim)';
    var b0 = pmPdf_(x, s, oleh);
    return { b64: Utilities.base64Encode(b0.getBytes()), mime: 'application/pdf', nama: b0.getName() };
  }
  var lock = LockService.getScriptLock();
  if (!lock.tryLock(20000)) throw new Error('Server sedang sibuk. Coba lagi sebentar.');
  var id = 'PKS-' + absId_().toUpperCase(), baris = 0;
  try {
    in2KunciMulai_();   // Rancangan 04: baca segar; tulisan referral/pendaftaran (dan keuangan) tersimpan sebelum kunci dilepas
    var semua = pmBaca_();
    x.nomor = pmNomor_(semua, x.tanggal);
    var sh = pmTab_();
    baris = sh.getLastRow() + 1;
    sh.getRange(baris, 1, 1, PM.HDR.length).setNumberFormat('@').setValues([[id, x.nomor, rfWaktu_(), x.jenis, x.lembaga, x.legalitas, x.alamat, x.pimpinan, x.jabatan,
      x.email, x.hp, String(x.masa), x.catatan, JSON.stringify(s), 'Diproses', '', p.nama, p.peran, ''].concat(PM.HDR.slice(19).map(function() { return ''; }))]);
    SpreadsheetApp.flush();
  } catch (eKunci) { in2KunciGagal_(); throw eKunci; } finally { try { in2KunciSelesai_(); } finally { lock.releaseLock(); } }
  var blob = pmPdf_(x, s, oleh), status = 'Terkirim', ket = '', idBerkas = '';
  try { idBerkas = rfFolder_().createFile(blob).getId(); } catch (eF) { ket = 'PDF tidak tersimpan: ' + String(eF && eF.message || eF).slice(0, 120); }
  try { pmEmail_(x, blob, oleh); } catch (eM) { status = 'Gagal kirim'; ket = (ket ? ket + ' · ' : '') + 'Email gagal: ' + String(eM && eM.message || eM).slice(0, 150); }
  var sh2 = pmTab_();
  sh2.getRange(baris, PM.HDR.indexOf('STATUS') + 1).setValue(status);
  sh2.getRange(baris, PM.HDR.indexOf('BERKAS') + 1).setValue(idBerkas);
  sh2.getRange(baris, PM.HDR.indexOf('KETERANGAN') + 1).setValue(ket);
  try { catat_(p.peran, p.id, p.nama, 'Kirim penawaran kerja sama mitra', x.nomor + ' · ' + x.lembaga + ' · ' + status, status === 'Terkirim' ? 'OK' : 'GAGAL'); } catch (eC) {}
  if (status !== 'Terkirim') throw new Error('Penawaran ' + x.nomor + ' tercatat, tetapi email gagal dikirim. ' + ket + ' Unduh PDF di riwayat lalu kirim manual, atau kirim ulang.');
  return { sukses: true, id: id, nomor: x.nomor, pesan: 'Penawaran ' + x.nomor + ' terkirim ke ' + x.email + '.' };
}
// jenis: '' = PDF penawaran (surat + draft), 'sah' = Nota Kesepahaman sah (v1.147.0)
function waStafMouUnduh(token, id, jenis) {
  stafDariToken_(token);
  var r = pmBaca_().filter(function(z) { return z['ID'] === String(id); })[0];
  if (!r) throw new Error('Penawaran tidak ditemukan.');
  if (jenis === 'sah') {
    if (!r['MOU SAH']) throw new Error('Nota Kesepahaman sah belum diterbitkan untuk penawaran ini.');
    return rfBerkasB64_(r['MOU SAH']);
  }
  if (!r['BERKAS']) throw new Error('PDF penawaran ini tidak tersimpan.');
  return rfBerkasB64_(r['BERKAS']);
}

// ---------- v1.146.0: lembaga bersedia -> langsung jadi Mitra Promotor (Admin / Kepala Sekolah) ----------
// Tanpa formulir pendaftaran: data diambil dari penawaran. Username = email lembaga, sandi awal 123456.
// Saat pertama masuk, mitra WAJIB membuat PIN; setelah itu sandi awal tidak berlaku (MitraPromotor.gs: waMitraBuatPin).
// d: {setuju: true, cara: 'Lisan' | 'Chat WhatsApp' | 'Balasan email' | 'Lainnya', keterangan}
var PM_CARA = ['Lisan', 'Chat WhatsApp', 'Balasan email', 'Lainnya'];
function waStafMouTetapkanMitra(token, id, d) {
  var p = mtrPetugas_(token);   // Admin / Kepala Sekolah saja
  d = d || {};
  if (d.setuju !== true) throw new Error('Pastikan lembaga sudah menyatakan bersedia menjadi mitra.');
  var cara = String(d.cara || '').trim(), ket = String(d.keterangan || '').replace(/\s+/g, ' ').trim().slice(0, 300);
  if (PM_CARA.indexOf(cara) < 0) throw new Error('Pilih cara lembaga menyatakan bersedia.');
  if (cara === 'Lainnya' && ket.length < 5) throw new Error('Tulis keterangan cara lembaga menyatakan bersedia.');
  var lock = LockService.getScriptLock();
  if (!lock.tryLock(20000)) throw new Error('Server sedang sibuk. Coba lagi sebentar.');
  var r, idMitra, email, tanggal = absHariIni_();
  try {
    in2KunciMulai_();   // Rancangan 04: baca segar; tulisan referral/pendaftaran (dan keuangan) tersimpan sebelum kunci dilepas
    r = pmBaca_().filter(function(z) { return z['ID'] === String(id); })[0];
    if (!r) throw new Error('Penawaran tidak ditemukan.');
    if (['Terkirim', 'Gagal kirim'].indexOf(r['STATUS']) < 0) throw new Error('Penawaran ini berstatus ' + (r['STATUS'] || '-') + '; hanya penawaran yang sudah dikirim yang bisa dijadikan mitra.');
    email = mtrEmail_(r['EMAIL']);
    if (!emailValid_(email)) throw new Error('Email lembaga pada penawaran ini tidak valid.');
    var semua = mtrBaca_();
    var dobel = semua.filter(function(m) { return m['STATUS'] !== 'Ditolak' && (m['ID PENAWARAN'] === r['ID'] || mtrEmail_(m['EMAIL']) === email); })[0];
    if (dobel) throw new Error('Email ' + email + ' sudah terdaftar sebagai mitra (' + dobel['NAMA'] + ', status ' + dobel['STATUS'] + ').');
    eutPastikan_(email, '', { jenis: 'mitra' }, true);   // v1.193.1
    var hp = mtrHp_(r['HP']);
    if (!mtrHpSah_(hp)) hp = '';
    else if (semua.some(function(m) { return m['HP'] === hp && m['STATUS'] !== 'Ditolak'; })) hp = '';   // HP sudah dipakai mitra lain: masuk cukup dengan email
    idMitra = rfId_('MTR-');
    var salt = Utilities.getUuid().replace(/-/g, ''), waktu = rfWaktu_();
    var info = 'Mitra lembaga dari penawaran ' + r['NOMOR'] + ' · u.p. ' + r['PIMPINAN'] + ' (' + r['JABATAN'] + ')' + (r['LEGALITAS'] ? ' · ' + r['LEGALITAS'] : '');
    var row = {
      'ID': idMitra, 'WAKTU': waktu, 'NAMA': r['NAMA LEMBAGA'], 'HP': hp, 'EMAIL': email, 'ALAMAT': r['ALAMAT'], 'PEKERJAAN': r['JENIS LEMBAGA'], 'INFO': info,
      'STATUS': 'Aktif', 'SALT': salt, 'PIN': mtrHashPin_(salt, MTR.SANDI_AWAL),
      'CATATAN': 'Bersedia: ' + cara + (ket ? ' - ' + ket : ''), 'DIPROSES OLEH': p.nama, 'DIPROSES PADA': waktu,
      'JENIS': 'Lembaga', 'SANDI AWAL': 'Ya', 'ID PENAWARAN': r['ID']
    };
    var sh = mtrTab_(), b = sh.getLastRow() + 1;
    sh.getRange(b, 1, 1, MTR.HDR.length).setNumberFormat('@').setValues([MTR.HDR.map(function(h) { return row[h] === undefined ? '' : row[h]; })]);
    var shP = pmTab_();
    shP.getRange(r._baris, PM.HDR.indexOf('STATUS') + 1).setValue('Menjadi mitra');
    shP.getRange(r._baris, PM.HDR.indexOf('KETERANGAN') + 1).setValue('Mitra ' + idMitra + ' · bersedia: ' + cara + (ket ? ' - ' + ket : '') + ' · oleh ' + p.nama + ', ' + waktu);
    SpreadsheetApp.flush();
    row._baris = b;
    mtrAktifkan_(row);
  } catch (eKunci) { in2KunciGagal_(); throw eKunci; } finally { try { in2KunciSelesai_(); } finally { lock.releaseLock(); } }
  // v1.147.0: draft MoU otomatis menjadi Nota Kesepahaman SAH bertanggal hari ini
  var mou = null, galatMou = '';
  try { mou = pmSahkan_(r, { tanggal: tanggal, cara: cara, ket: ket, idMitra: idMitra }); } catch (eS) { galatMou = String(eS && eS.message || eS).slice(0, 150); }
  var terkirim = true;
  try { pmEmailMitra_(r, email, mou ? mou.blob : null, tanggal); } catch (eM) { terkirim = false; }
  try { catat_(p.peran, p.id, p.nama, 'Jadikan mitra promotor dari penawaran', r['NOMOR'] + ' · ' + r['NAMA LEMBAGA'] + ' · ' + idMitra, 'OK'); } catch (eC) {}
  return { sukses: true, id: idMitra, nama: r['NAMA LEMBAGA'], username: email, sandi: MTR.SANDI_AWAL, emailTerkirim: terkirim, link: rlLinkWeb_(false) + '?mitra=masuk',
    mouSah: !!mou, tanggalSah: tanggal,
    pesan: r['NAMA LEMBAGA'] + ' kini Mitra Promotor.' +
      (mou ? ' Nota Kesepahaman sah bertanggal ' + rlTglIndo_(tanggal) + ' diterbitkan.' : ' Nota Kesepahaman sah gagal dibuat (' + galatMou + '); terbitkan ulang dari riwayat.') +
      (terkirim ? ' Petunjuk masuk' + (mou ? ' dan MoU sah' : '') + ' dikirim ke ' + email + '.' : ' Email gagal dikirim; sampaikan data masuk secara langsung.') };
}
// Nota Kesepahaman sah dari data & skema penawaran (yang disetujui lembaga). Disimpan di folder referral, dicatat di baris penawaran.
// sah: {tanggal, cara, ket, idMitra}
function pmSahkan_(r, sah) {
  var x = { nomor: r['NOMOR'], tanggal: String(r['WAKTU'] || '').slice(0, 10), jenis: r['JENIS LEMBAGA'], lembaga: r['NAMA LEMBAGA'], legalitas: r['LEGALITAS'],
    alamat: r['ALAMAT'], pimpinan: r['PIMPINAN'], jabatan: r['JABATAN'], masa: Number(r['MASA (BULAN)']) || 12, catatan: '' };
  var s = rfJson_(r['SKEMA'], null) || pmSkema_();
  var aman = function(t) { return String(t || '').replace(/[^A-Za-z0-9]+/g, '_').replace(/^_+|_+$/g, ''); };
  var blob = rlPdf_(pmHtml_(x, s, { nama: '', hp: '' }, sah), 'MoU_SAH_' + aman(x.nomor) + '_' + aman(x.lembaga));
  var idBerkas = rfFolder_().createFile(blob).getId();
  var sh = pmTab_();
  sh.getRange(r._baris, PM.HDR.indexOf('MOU SAH') + 1).setValue(idBerkas);
  sh.getRange(r._baris, PM.HDR.indexOf('TANGGAL SAH') + 1).setValue(sah.tanggal);
  sh.getRange(r._baris, PM.HDR.indexOf('CARA SETUJU') + 1).setValue(sah.cara + (sah.ket ? ' - ' + sah.ket : ''));
  return { blob: blob, id: idBerkas };
}
// Terbitkan MoU sah untuk penawaran yang sudah "Menjadi mitra" sebelum v1.147.0 (tanggal = tanggal dijadikan mitra). Admin / Kepala Sekolah.
function waStafMouTerbitkanSah(token, id) {
  var p = mtrPetugas_(token);
  var r = pmBaca_().filter(function(z) { return z['ID'] === String(id); })[0];
  if (!r) throw new Error('Penawaran tidak ditemukan.');
  if (r['STATUS'] !== 'Menjadi mitra') throw new Error('Nota Kesepahaman sah hanya untuk penawaran yang sudah dijadikan mitra.');
  if (r['MOU SAH']) throw new Error('Nota Kesepahaman sah sudah diterbitkan (' + rlTglIndo_(r['TANGGAL SAH']) + ').');
  var m = mtrBaca_().filter(function(z) { return z['ID PENAWARAN'] === r['ID'] && z['STATUS'] !== 'Ditolak'; })[0];
  if (!m) throw new Error('Akun mitra dari penawaran ini tidak ditemukan.');
  var cat = /^Bersedia: ([^-]+?)(?: - (.*))?$/.exec(String(m['CATATAN'] || '')) || [];
  var tanggal = String(m['DIPROSES PADA'] || m['WAKTU'] || absHariIni_()).slice(0, 10);
  var mou = pmSahkan_(r, { tanggal: tanggal, cara: (cat[1] || 'Lisan').trim(), ket: (cat[2] || '').trim(), idMitra: m['ID'] });
  var terkirim = true;
  try { pmEmailSah_(r, mtrEmail_(m['EMAIL'] || r['EMAIL']), mou.blob, tanggal); } catch (eM) { terkirim = false; }
  try { catat_(p.peran, p.id, p.nama, 'Terbitkan MoU sah mitra', r['NOMOR'] + ' · ' + r['NAMA LEMBAGA'] + ' · ' + tanggal, 'OK'); } catch (eC) {}
  return { sukses: true, tanggalSah: tanggal, emailTerkirim: terkirim,
    pesan: 'Nota Kesepahaman sah bertanggal ' + rlTglIndo_(tanggal) + ' diterbitkan' + (terkirim ? ' dan dikirim ke email lembaga.' : '; email gagal dikirim, unduh dari riwayat.') };
}
function pmEmailSah_(r, email, blob, tanggal) {
  var lem = rlLembaga_();
  var isi = 'Yth. ' + r['JABATAN'] + ' ' + r['NAMA LEMBAGA'] + ' (u.p. ' + r['PIMPINAN'] + '),\n\n' +
    'Bersama email ini kami sampaikan Nota Kesepahaman kerja sama kemitraan nomor ' + r['NOMOR'] + '/MoU yang telah sah dan berlaku sejak ' + rlTglIndo_(tanggal) +
    ', beserta lampiran skema pendapatan mitra (PDF terlampir). Mohon disimpan sebagai arsip lembaga.\n\nHormat kami,\n' + lem;
  MailApp.sendEmail(email, 'Nota Kesepahaman sah - ' + lem, isi, { name: lem, htmlBody: '<div style="font-family:Arial,sans-serif;font-size:14px;color:#222">' + pmEsc_(isi).replace(/\n/g, '<br>') + '</div>', attachments: [blob] });
}
function pmEmailMitra_(r, email, blobSah, tanggal) {
  var lem = rlLembaga_(), link = rlLinkWeb_(false) + '?mitra=masuk';
  var isi = 'Yth. ' + r['JABATAN'] + ' ' + r['NAMA LEMBAGA'] + ' (u.p. ' + r['PIMPINAN'] + '),\n\n' +
    'Terima kasih atas kesediaan ' + r['NAMA LEMBAGA'] + ' menjadi mitra kerja sama ' + lem + ' (penawaran nomor ' + r['NOMOR'] + '). ' +
    'Akun Mitra Promotor lembaga Anda sudah aktif.\n\n' +
    'Cara masuk:\n1. Buka ' + link + ' atau aplikasi TH.E-Course, pilih "Mitra promotor? Masuk atau daftar".\n' +
    '2. Username: ' + email + '\n3. Sandi awal: ' + MTR.SANDI_AWAL + '\n' +
    '4. Saat pertama kali masuk, Anda WAJIB membuat PIN 6 angka. Setelah PIN dibuat, sandi awal tidak berlaku lagi; selanjutnya masuk dengan email ini dan PIN Anda.\n\n' +
    'Setelah masuk, lengkapi rekening pencairan (atas nama lembaga) di menu Referral, lalu bagikan link pendaftaran khusus lembaga Anda kepada calon peserta didik.\n\n' +
    (blobSah ? 'Terlampir Nota Kesepahaman nomor ' + r['NOMOR'] + '/MoU yang telah SAH dan berlaku sejak ' + rlTglIndo_(tanggal) + ' (sesuai draft yang telah Anda setujui), beserta lampiran skema pendapatan. Mohon disimpan sebagai arsip lembaga.\n\n' : '') +
    'Demi keamanan, segera masuk dan buat PIN. Jangan bagikan PIN kepada siapa pun.\n\nHormat kami,\n' + lem;
  var html = '<div style="font-family:Arial,sans-serif;font-size:14px;color:#222">' + pmEsc_(isi).replace(/\n/g, '<br>') + '</div>';
  MailApp.sendEmail(email, 'Akun Mitra Promotor aktif' + (blobSah ? ' & Nota Kesepahaman sah' : '') + ' - ' + lem, isi, blobSah ? { name: lem, htmlBody: html, attachments: [blobSah] } : { name: lem, htmlBody: html });
}
