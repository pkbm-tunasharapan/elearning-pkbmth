// v1.203.0: naskah Kontrak Kerja Tutor (draft v8 yang disetujui), SK Pengangkatan, dan Surat Tugas.
// {{MULAI}} dan {{AKHIR}} diisi dari kontrak. Mengubah kata-kata = naikkan KTR.VERSI; kontrak lama
// harus tetap dicetak dengan naskah versinya sendiri (ISI.versi).
var KTN_PASAL = [
  ['PENUGASAN',
   '<ol><li>PIHAK PERTAMA menugaskan PIHAK KEDUA sebagai Tutor, dan PIHAK KEDUA menerima penugasan tersebut.</li><li>Mata pelajaran, rombongan belajar, dan unit belajar yang diampu tercantum dalam Lampiran 1.</li><li>PIHAK KEDUA bertanggung jawab atas peserta didik pada unit yang ditugaskan kepadanya, baik layanan Reguler maupun Flexi.</li></ol>'],
  ['JANGKA WAKTU',
   '<ol><li>Kontrak ini berlaku selama satu semester, sejak {{MULAI}} sampai dengan {{AKHIR}}.</li><li>Tanggal persetujuan PIHAK KEDUA dicatat sebagai tanggal kontrak. Apabila PIHAK KEDUA menyetujui setelah semester dimulai, hak dan kewajiban tetap dihitung sejak tanggal mulai pada ayat (1).</li><li>Kontrak tidak diperpanjang secara otomatis. Penugasan semester berikutnya dituangkan dalam kontrak baru.</li></ol>'],
  ['HAK DAN KEWAJIBAN PIHAK PERTAMA',
   '<p>(1) PIHAK PERTAMA berhak:</p><ol><li>menetapkan pembagian tugas, jadwal, kalender akademik, dan standar pembelajaran;</li><li>memantau dan mengevaluasi kehadiran, pembelajaran, serta penilaian yang dilaksanakan PIHAK KEDUA;</li><li>menerima perangkat pembelajaran, nilai, dan laporan dari PIHAK KEDUA tepat waktu;</li><li>memberikan teguran atau tindakan sesuai Pasal 9 apabila terjadi pelanggaran.</li></ol><p>(2) PIHAK PERTAMA berkewajiban:</p><ol><li>membayar honor PIHAK KEDUA sesuai Lampiran 2;</li><li>menyediakan akses aplikasi TH.E-Course, materi dasar, dan tempat Tatap Muka (TTM);</li><li>menyampaikan jadwal serta perubahannya sebelum pelaksanaan;</li><li>memindai kehadiran PIHAK KEDUA pada setiap TTM dan menyediakan absensi manual apabila QR bermasalah;</li><li>memberikan pendampingan dan menangani kendala yang dilaporkan PIHAK KEDUA;</li><li>menjaga kerahasiaan data pribadi PIHAK KEDUA.</li></ol>'],
  ['HAK DAN KEWAJIBAN PIHAK KEDUA',
   '<p>(1) PIHAK KEDUA berhak:</p><ol><li>menerima honor secara utuh dan tepat waktu sesuai Lampiran 2;</li><li>melihat rincian kehadiran, potongan, dan pembayaran honor melalui aplikasi;</li><li>memperoleh akses, informasi, dan pendampingan yang diperlukan untuk melaksanakan tugas;</li><li>menyampaikan keberatan atas penilaian kinerja, potongan honor, atau perubahan tugas.</li></ol><p>(2) PIHAK KEDUA berkewajiban:</p><ol><li>melaksanakan pembelajaran sesuai rencana sesi dan jadwal TTM pada Lampiran 2;</li><li>hadir pada TTM sesuai jadwal dan menunjukkan kartu QR untuk dipindai Kepala Sekolah;</li><li>membuka setiap sesi di aplikasi selama minggu sesi berjalan;</li><li>menilai jawaban diskusi paling lambat 7 (tujuh) hari setelah sesi berakhir, sesuai Lampiran 2 bagian D;</li><li>menyiapkan perangkat pembelajaran dan soal, memproses pengajuan ujian, melaksanakan remedial atau susulan, serta mengisi nilai sesuai jadwal;</li><li>membimbing peserta didik dengan santun, adil, dan tanpa diskriminasi;</li><li>menjaga kerahasiaan akun, soal, nilai, dan data peserta didik.</li></ol>'],
  ['HONOR',
   '<ol><li>PIHAK KEDUA menerima honor bulanan. Besaran, dasar perhitungan, potongan, dan jadwal pembayarannya dirinci dalam Lampiran 2.</li><li>Honor dihitung dari dua kewajiban, yaitu sesi pembelajaran di aplikasi dan TTM, sesuai rencana pada Lampiran 2.</li><li>PIHAK PERTAMA tidak mengenakan potongan di luar ketentuan Lampiran 2, kecuali diwajibkan oleh peraturan perundang-undangan atau disetujui PIHAK KEDUA secara tertulis.</li></ol>'],
  ['SESI DAN TTM YANG TIDAK TERLAKSANA',
   '<ol><li>PIHAK KEDUA yang berhalangan hadir wajib memberi tahu PIHAK PERTAMA paling lambat 1 (satu) hari sebelum TTM, kecuali dalam keadaan darurat.</li><li>Sesi yang tidak diselesaikan dan TTM yang tidak dihadiri dipotong sesuai Lampiran 2, apa pun alasannya.</li><li>PIHAK KEDUA dapat mengganti TTM pada hari lain dengan persetujuan PIHAK PERTAMA. TTM pengganti yang terlaksana pada bulan yang sama tidak dipotong.</li></ol>'],
  ['PERUBAHAN JADWAL DAN PENUGASAN',
   '<ol><li>Tanggal sesi dan TTM pada Lampiran 2 adalah rencana menurut kalender akademik pada saat kontrak diterbitkan. Apabila ada penetapan hari libur, agenda lembaga, atau pelaksanaan ujian yang mengubahnya, yang berlaku adalah <b>kalender dan jadwal terbaru di aplikasi</b>.</li><li>PIHAK PERTAMA memberitahukan perubahan jadwal melalui aplikasi paling lambat 3 (tiga) hari sebelumnya, kecuali libur mendadak yang ditetapkan pemerintah atau keadaan darurat.</li><li>Perubahan tanggal tidak mengurangi honor bulanan dan tidak memerlukan adendum. Akibatnya terhadap perhitungan diatur dalam Lampiran 2 bagian F.</li><li>Adendum yang disetujui PARA PIHAK diperlukan untuk perubahan honor, mata pelajaran, rombongan belajar, unit, atau tanggal berakhirnya kontrak, serta penambahan TTM melebihi jumlah pada Lampiran 2.</li></ol>'],
  ['LARANGAN DAN PERLINDUNGAN PESERTA DIDIK',
   '<p>PIHAK KEDUA dilarang:</p><ol><li>melakukan kekerasan, pelecehan, perundungan, atau diskriminasi terhadap peserta didik;</li><li>meminta atau menerima imbalan yang berkaitan dengan nilai, kelulusan, atau ujian;</li><li>memungut pembayaran dari peserta didik atas nama lembaga;</li><li>membocorkan soal, mengubah nilai tanpa dasar, atau mengisi kehadiran yang tidak sebenarnya;</li><li>menyebarkan data, foto, atau dokumen peserta didik tanpa izin, atau meminjamkan akun kepada orang lain.</li></ol>'],
  ['TEGURAN DAN PENGAKHIRAN',
   '<ol><li>Pelanggaran kewajiban ditangani secara bertahap: teguran lisan, teguran tertulis, lalu pengakhiran kontrak. PIHAK KEDUA diberi kesempatan menjelaskan pada setiap tahap.</li><li>Pelanggaran berat terhadap Pasal 8 dapat langsung mengakibatkan penghentian tugas dan pengakhiran kontrak setelah diperiksa PIHAK PERTAMA.</li><li>Masing-masing pihak dapat mengakhiri kontrak dengan pemberitahuan tertulis paling lambat 30 (tiga puluh) hari sebelumnya.</li><li>Pengunduran diri PIHAK KEDUA diajukan melalui aplikasi TH.E-Course dengan alasan tertulis, setelah seluruh tugas online sampai saat pengajuan selesai, dan berlaku sejak disetujui PIHAK PERTAMA. Sejak saat itu akun PIHAK KEDUA dinonaktifkan dan hanya dapat membuka biodata.</li><li>Pada saat kontrak berakhir, PIHAK KEDUA menyerahkan nilai dan pekerjaan yang belum selesai, dan PIHAK PERTAMA membayar honor atas tugas yang telah dilaksanakan.</li></ol>'],
  ['MATERI DAN KERAHASIAAN',
   '<ol><li>Materi dan soal yang dibuat PIHAK KEDUA untuk tugas dalam kontrak ini dapat digunakan PIHAK PERTAMA untuk pembelajaran di PKBM Tunas Harapan, dengan tetap mencantumkan PIHAK KEDUA sebagai pembuatnya.</li><li>PARA PIHAK menjaga data pribadi sesuai Undang-Undang Nomor 27 Tahun 2022 tentang Pelindungan Data Pribadi. Kewajiban ini tetap berlaku setelah kontrak berakhir.</li></ol>'],
  ['KEADAAN KAHAR DAN PERSELISIHAN',
   '<ol><li>Apabila bencana, wabah, atau kebijakan pemerintah menghambat pelaksanaan kontrak, PARA PIHAK bermusyawarah untuk menyesuaikan tugas, jadwal, dan honor.</li><li>Perselisihan diselesaikan secara musyawarah. Apabila dalam 30 (tiga puluh) hari tidak tercapai mufakat, perselisihan diselesaikan sesuai peraturan perundang-undangan.</li></ol>'],
  ['PERSETUJUAN ELEKTRONIK DAN PENUTUP',
   '<ol><li>PARA PIHAK sepakat bahwa kontrak ini dibuat dan disetujui secara elektronik melalui aplikasi TH.E-Course. Aplikasi mencatat nama akun serta waktu persetujuan, tanda tangan, dan paraf.</li><li>Paraf dibubuhkan pada setiap halaman dan tanda tangan pada akhir kontrak. Lampiran 1 dan Lampiran 2 merupakan bagian yang tidak terpisahkan dari kontrak ini.</li><li>Setelah ditandatangani PARA PIHAK, isi kontrak tidak dapat diubah selain melalui adendum. PIHAK KEDUA dapat mengunduh salinannya kapan saja.</li><li>Setelah PIHAK KEDUA menyetujui dan menandatangani kontrak ini, aplikasi menerbitkan <b>SK Pengangkatan Tutor</b> dan <b>Surat Tugas</b> dengan masa berlaku yang sama. Keduanya berakhir apabila kontrak ini berakhir.</li></ol>']
];

function ktnTgl_(iso) { return kluTgl_(String(iso || '').slice(0, 10)).replace(/^[^,]+,\s*/, ''); }
function ktnTglPendek_(iso) { return Number(iso.slice(8, 10)) + ' ' + KLU.BULAN[Number(iso.slice(5, 7)) - 1].slice(0, 3); }
function ktnRentang_(a, b) { return a.slice(0, 7) === b.slice(0, 7) ? Number(a.slice(8)) + '–' + Number(b.slice(8)) + ' ' + KLU.BULAN[Number(b.slice(5, 7)) - 1] : ktnTglPendek_(a) + '–' + ktnTglPendek_(b); }
function ktnRp_(n) { return n < 0 ? '-' + honRp_(-n) : honRp_(n); }
function ktnOl_(a) { return '<ol>' + a.map(function(x) { return '<li>' + x + '</li>'; }).join('') + '</ol>'; }
function ktnBulan_(b) { return KLU.BULAN[Number(b.slice(5, 7)) - 1]; }
function ktnGambar_(s, tinggi) { return /^data:image\/png;base64,[A-Za-z0-9+\/=]+$/.test(String(s || '')) ? '<img src="' + s + '" style="height:' + tinggi + 'mm;max-width:60mm">' : ''; }
var KTN_CSS = '@page{size:215mm 330mm;margin:12mm 16mm 26mm}body{font-family:"Times New Roman",serif;font-size:10.5pt;line-height:1.4}h2{font-size:12.5pt;text-align:center;margin:0 0 8px}h3{font-size:10.5pt;text-align:center;margin:11px 0 4px;page-break-after:avoid}' +
  'h4{font-size:10.5pt;margin:12px 0 4px;page-break-after:avoid}ol{margin:2px 0;padding-left:20px}li{text-align:justify;margin-bottom:2px;page-break-inside:avoid}p{text-align:justify;margin:5px 0}' +
  'table.g{margin:4px 0}table.g th{background:#e8eef6}table.g th,table.g td{padding:3px 6px;font-size:9.8pt}table.g tr{page-break-inside:avoid}.nw{white-space:nowrap}.k{font-size:9.5pt}.utuh{page-break-inside:avoid}' +
  '.box{border:1.3px solid #333;padding:6px 10px;margin:8px 0;page-break-inside:avoid}table.ps{width:100%;border-collapse:collapse}table.ps>tbody>tr>td{vertical-align:top;padding:3px 0;text-align:justify}table.bt{border-collapse:collapse}table.bt td{vertical-align:top;text-align:justify;padding:0 0 2px}';
// Watermark rapor (120 mm, tengah halaman F4) berulang di setiap halaman lewat position:fixed.
function ktnDok_(halaman, bawahMm) {
  var wm = '<div data-wm="1" style="position:fixed;left:' + (215 - 32 - 120) / 2 + 'mm;top:93mm;width:120mm;z-index:-1"><img src="data:image/png;base64,' + WM_RAPOR_B64 + '" style="width:120mm"></div>';
  return kluDok_({ kop: kwKop_() }, halaman).replace('</style></head><body>', KTN_CSS + (bawahMm ? '@page{margin-bottom:' + bawahMm + 'mm}' : '') + '</style></head><body>' + wm);
}
function ktnMapel_(d) {
  return '<table class="g"><tr><th style="width:7%">No</th><th>Mata pelajaran</th><th>Rombongan belajar</th><th>Unit belajar</th><th>Layanan</th></tr>' + d.mapel.map(function(m, i) {
    return '<tr><td class="c">' + (i + 1) + '</td><td>' + kluE_(m.mapel) + '</td><td>' + kluE_(m.rombel.join(', ')) + '</td><td>' + kluE_(m.unit) + '</td><td>Reguler dan Flexi</td></tr>';
  }).join('') + '</table>';
}
function ktnKop_(d) { var k = JSON.parse(JSON.stringify(kwKop_())); if (d.kepala) k.kepala = d.kepala; return k; }   // nama kepala saat kontrak dibuat
function ktnTempat_(d) { return d.tempat.length ? 'Unit Belajar ' + d.tempat.join(', ') : ''; }

// x = baris KONTRAK TUTOR ({} = pratinjau); ks = sudah ditandatangani Kepala Sekolah
function ktnKontrak_(d, x, ks) {
  var e = kluE_, kop = ktnKop_(d), setuju = x['DISETUJUI PADA'] || '', per = d.per.semester + ' Tahun Pelajaran ' + d.per.tahun, nama = '<b>' + e(d.nama) + '</b>', titik = '..............................';
  var ksNama = ks ? ttdKsNama_('<b><u>' + e(kop.kepala) + '</u></b>') : '<b><u>' + e(kop.kepala) + '</u></b>';
  var id = function(a) { return a.map(function(r) { return '<tr><td style="width:18px">' + (r[2] || '') + '</td><td style="width:110px">' + r[0] + '</td><td>: ' + r[1] + '</td></tr>'; }).join(''); };
  var h = '<div class="jd" style="font-size:14pt">KONTRAK KERJA TUTOR</div><div class="sj">Semester ' + e(per) + '<br>Nomor: ' + e(x.NOMOR || '(terbit saat dikirim)') + '</div>' +
    '<p>Pada tanggal ' + (setuju ? e(ktnTgl_(setuju)) : titik) + ', yang bertanda tangan di bawah ini:</p><table class="id">' +
    id([['Nama', '<b>' + e(kop.kepala) + '</b>', '1.'], ['Jabatan', 'Kepala ' + e(kop.nama)], ['Alamat', e(kop.alamat || '')]]) +
    '<tr><td></td><td colspan="2">bertindak untuk dan atas nama ' + e(kop.nama) + ', selanjutnya disebut <b>PIHAK PERTAMA</b>.</td></tr>' +
    id([['Nama', nama, '2.'], ['NIK', e(x.NIK || titik)], ['Alamat', e(x.ALAMAT || titik)]]) +
    '<tr><td></td><td colspan="2">bertindak untuk dan atas nama diri sendiri, selanjutnya disebut <b>PIHAK KEDUA</b>.</td></tr></table>' +
    '<p>PIHAK PERTAMA dan PIHAK KEDUA secara bersama-sama disebut <b>PARA PIHAK</b>. PARA PIHAK sepakat mengikatkan diri dalam Kontrak Kerja Tutor dengan ketentuan sebagai berikut.</p>' +
    (d.ganti ? '<p>Kontrak ini menggantikan Kontrak Kerja Tutor Nomor ' + e(d.ganti.nomor) + ' tanggal ' + e(ktnTgl_(d.ganti.tanggal)) + (d.ganti.disetujui ? '. Hak dan kewajiban yang sudah timbul sebelum penggantian tetap berlaku.' : '.') + '</p>' : '') +
    KTN_PASAL.map(function(p, i) {
      return '<h3>Pasal ' + (i + 1) + '<br>' + p[0] + '</h3>' + p[1].replace('{{MULAI}}', ktnTgl_(d.mulai)).replace('{{AKHIR}}', ktnTgl_(d.akhir));
    }).join('') +
    '<div class="box"><b>Saya telah membaca, memahami, dan menyetujui seluruh isi kontrak ini beserta lampirannya.</b><br><span class="k">' +
    (setuju ? 'Disetujui secara elektronik oleh ' + e(d.nama) + ' pada ' + e(ktnTgl_(setuju)) + ' pukul ' + e(setuju.slice(11, 16).replace(':', '.')) + ' WIB' : 'Belum disetujui') + '</span></div>' +
    '<table class="tt utuh"><tr><td></td><td>' + e((kop.kota ? kop.kota + ', ' : '') + (setuju ? ktnTgl_(setuju) : titik)) + '</td></tr><tr><td>PIHAK PERTAMA<br>Kepala ' + e(kop.nama) + '<div style="height:24mm"></div>' + ksNama + '</td><td>PIHAK KEDUA<br>Tutor<div style="height:24mm">' +
    ktnGambar_(x.TTD, 23) + '</div><b><u>' + e(d.nama) + '</u></b></td></tr></table>';
  var l1 = '<h2>LAMPIRAN 1<br>MATA PELAJARAN YANG DIAMPU</h2><p>Tutor: ' + nama + ' &nbsp;•&nbsp; Semester ' + e(per) + '</p>' + ktnMapel_(d) + '<p class="k">Daftar ini mengikuti hasil pemetaan pengampu untuk semester yang bersangkutan.</p>';
  return ktnDok_([h, { html: l1 }, { html: ktnHonor_(d, x) }]);
}

function ktnHonor_(d, x) {
  var e = kluE_, H = d.honor, rp = ktnRp_, bl = d.bulan, tm = d.ttm.length, terbit = x['DITERBITKAN PADA'] ? ktnTgl_(x['DITERBITKAN PADA']) : ktnTgl_(absHariIni_()), th = d.akhir.slice(0, 4);
  var tempat = ktnTempat_(d), per = {}, pertama = d.per.tahun === '2026/2027' && d.per.semester === 'Genap';
  d.ttm.forEach(function(t) { (per[t.n] = per[t.n] || []).push(t.t); });
  var sesi = d.sesi.map(function(s) {
    var k = s.jenis === 'UAS' ? '<b>UAS</b>, koreksi, dan pengisian nilai rapor' : s.jenis === 'UTS' ? 'Materi, diskusi, dan <b>UTS</b>' : s.jenis === 'UPK' ? 'Materi dan diskusi; <b>UPK</b> kelas akhir' : 'Materi, diskusi, dan penilaian';
    var t = s.jenis === 'UAS' ? '<i>Tidak ada TTM (masa ujian)</i>' : per[s.n] ? per[s.n].map(function(q) { return jadHariDari_(q) + ', ' + ktnTglPendek_(q); }).join('; ') : d.libur[s.n] ? '<i>Tidak ada: ' + e(d.libur[s.n]) + '</i>' : '–';
    return '<tr><td class="c">' + s.n + '</td><td>' + ktnTglPendek_(s.a) + ' – ' + ktnTglPendek_(s.b) + ' ' + s.b.slice(0, 4) + '</td><td>' + k + '</td><td>' + t + '</td></tr>';
  }).join('');
  var q = 0, bulan = bl.map(function(b) {
    q += b.q;
    var s = b.sesi.length ? (b.sesi.length > 1 ? b.sesi[0] + '–' + b.sesi[b.sesi.length - 1] : b.sesi[0]) + ' (' + (b.uas ? (b.sesi.length + 2) + ' tugas' : b.sesi.length) + ')' : '–';
    return '<tr><td>' + ktnBulan_(b.b) + ' ' + b.b.slice(0, 4) + '</td><td class="c">' + s + '</td><td>' + (b.ttm.length ? b.ttm.join(', ') + ' (' + b.ttm.length + ')' : '–') + '</td><td class="c"><b>' + b.q + '</b></td><td class="r nw">' + rp(H) + '</td><td class="r nw">' + (b.q ? rp(b.per) : '–') + '</td></tr>';
  }).join('');
  var isi = bl.filter(function(b) { return b.q; }), a = isi.filter(function(b) { return b.ttm.length; })[0] || isi[0], z = isi.filter(function(b) { return b !== a && b.ttm.length; })[0] || a, K = d.kelas, bk = K >= 3 ? 2 : 1;
  var sb = Math.round(a.per * bk / K / 1000) * 1000, ct = function(k, hit, n) { return '<tr><td>' + k + '</td><td>' + hit + '</td><td class="r nw"><b>' + rp(Math.max(0, n)) + '</b></td></tr>'; };
  var contoh = ct(ktnBulan_(a.b) + ': semua sesi dan TTM terlaksana', rp(H) + ' − Rp0', H) + (a.ttm.length ? ct(ktnBulan_(a.b) + ': 1 TTM tidak dihadiri', rp(H) + ' − ' + rp(a.per), H - a.per) : '') +
    ct(ktnBulan_(a.b) + ': satu sesi, ' + bk + ' dari ' + K + ' kelas belum selesai', rp(H) + ' − (' + rp(a.per) + ' × ' + bk + '/' + K + ' = ' + rp(sb) + ')', H - sb) +
    (z.ttm.length ? ct(ktnBulan_(z.b) + ': 1 TTM tidak dihadiri, dan 1 sesi tidak dibuka serta tidak dinilai', rp(H) + ' − (2 × ' + rp(z.per) + ')', H - 2 * z.per) : '') + ct('Seluruh kewajiban bulan itu tidak terlaksana', 'Honor bulan itu tidak dibayarkan', 0);
  var f = bl.filter(function(b) { return b.ttm.length && b.q > 1; }).pop();
  return '<h2>LAMPIRAN 2<br>RINCIAN HONOR DAN DASAR PERHITUNGAN</h2><h4>A. Ringkasan</h4><table class="g"><tr><th>Uraian</th><th style="width:52%">Ketentuan</th></tr><tr><td>Honor bulanan</td><td>' + rp(H) + '</td></tr>' +
    '<tr><td>Masa honor</td><td>' + ktnBulan_(bl[0].b) + ' – ' + ktnBulan_(bl[bl.length - 1].b) + ' ' + th + ' (' + bl.length + ' bulan)</td></tr><tr><td><b>Honor satu semester bila seluruh kewajiban terpenuhi</b></td><td><b>' + rp(H * bl.length) + '</b></td></tr>' +
    '<tr><td>Sesi pembelajaran di aplikasi</td><td>' + d.sesi.length + ' sesi, berlaku untuk seluruh peserta didik yang diampu</td></tr><tr><td>Tatap Muka (TTM)</td><td>' + (tm ? tm + ' pertemuan' + (tempat ? ' di ' + e(tempat) : '') + ', ' + e(d.jadwal.join('; ')) : 'Tidak ada jadwal TTM') + '</td></tr></table>' +
    '<h4>B. Rencana sesi dan TTM &nbsp;<span style="font-weight:normal">(kalender akademik per ' + e(terbit) + ')</span></h4><table class="g"><tr><th style="width:7%">Sesi</th><th style="width:25%">Tanggal</th><th>Kegiatan di aplikasi</th><th style="width:31%">TTM</th></tr>' + sesi + '</table>' +
    '<p class="k">' + (d.jeda.length ? 'Tidak ada sesi dan TTM pada ' + d.jeda.map(function(j) { return ktnRentang_(j.a, j.b) + (j.ket ? ' (' + e(j.ket) + ')' : ''); }).join(', ') + '. ' : '') + '<b>Tanggal dapat berubah mengikuti penetapan libur dan agenda lembaga; yang berlaku adalah kalender terbaru di aplikasi (Pasal 7).</b></p>' +
    '<h4>C. Rincian honor per bulan</h4><table class="g"><tr><th>Bulan</th><th>Sesi<br>(jumlah)</th><th>Tanggal TTM<br>(jumlah)</th><th>Total<br>kewajiban</th><th>Honor penuh</th><th>Nilai per<br>kewajiban</th></tr>' + bulan +
    '<tr><th style="text-align:left">Jumlah</th><th>' + d.sesi.length + ' sesi</th><th>' + tm + ' TTM</th><th>' + q + '</th><th class="r nw">' + rp(H * bl.length) + '</th><th></th></tr></table>' +
    '<p class="k"><b>Nilai per kewajiban = honor bulanan ÷ (jumlah sesi + jumlah TTM bulan itu)</b>, dibulatkan ke ribuan terdekat. Sesi dicatat pada bulan tanggal mulainya. Minggu UAS dihitung 3 tugas: pelaksanaan UAS, koreksi, dan pengisian nilai rapor.</p>' +
    '<div class="utuh"><h4>D. Bukti pelaksanaan kewajiban</h4><table class="g"><tr><th style="width:9%">Jenis</th><th>Bukti yang diakui</th><th style="width:35%">Potongan bila tidak terlaksana</th></tr>' +
    '<tr><td class="c"><b>TTM</b></td><td><b>Kartu QR tutor dipindai Kepala Sekolah</b> pada hari TTM. Apabila QR bermasalah, tutor menandatangani absensi manual di admin, disertai alasan dan persetujuan Kepala Sekolah.</td><td>Satu nilai kewajiban untuk setiap TTM. Beberapa kelas pada tanggal yang sama dihitung satu TTM.</td></tr>' +
    '<tr><td class="c"><b>Sesi</b></td><td><b>1. Buka sesi:</b> tutor menekan "Mulai sesi" dan menulis pesan pembuka selama minggu sesi berjalan, sekali untuk semua kelasnya.<br><b>2. Selesaikan penilaian:</b> jawaban diskusi dan pengajuan ujian di kelasnya selesai diproses paling lambat 7 hari setelah sesi berakhir.</td><td>Nilai kewajiban × (kelas belum selesai ÷ kelas yang diampu)</td></tr></table></div>' +
    ktnOl_(['Kelas adalah satu mata pelajaran pada satu rombongan belajar, dan hanya peserta didik pada unit yang diampu yang dihitung.', 'Kelas dinyatakan selesai apabila seluruh jawaban dan pengajuannya telah diproses oleh PIHAK KEDUA. Kelas tanpa jawaban atau pengajuan dinyatakan selesai apabila sesinya telah dibuka.',
      'Jawaban yang dikirim setelah sesi berakhir dinilai paling lambat 7 hari sejak dikirim.', 'Masuk ke aplikasi saja, atau penilaian yang dikerjakan orang lain, tidak dihitung sebagai pelaksanaan sesi.'].concat(pertama ? ['Sesi 1 dan 2 adalah masa percobaan: hasilnya dicatat, tetapi tidak dipotong.'] : [])
      .concat(['PIHAK KEDUA dapat melihat catatan TTM dan sesinya di aplikasi serta mengajukan koreksi sebelum honor disetujui.'])) +
    '<div class="utuh"><h4>E. Contoh perhitungan (tutor dengan ' + K + ' kelas)</h4><table class="g"><tr><th>Keadaan</th><th style="width:43%">Perhitungan</th><th style="width:17%">Honor diterima</th></tr>' + contoh + '</table></div>' +
    '<div class="utuh"><h4>F. Apabila jadwal berubah</h4><table class="g"><tr><th style="width:36%">Perubahan</th><th>Akibat terhadap honor</th></tr><tr><td>Sesi atau TTM ditiadakan karena libur atau agenda</td><td>Tidak dianggap absen. Honor bulanan tetap; jumlah kewajiban berkurang dan nilai per kewajiban dihitung ulang.</td></tr>' +
    '<tr><td>Sesi atau TTM pindah ke bulan lain</td><td>Dihitung pada bulan yang baru.</td></tr><tr><td>Satu bulan penuh tanpa sesi dan TTM</td><td>Honor bulan itu tetap dibayarkan penuh.</td></tr><tr><td>Dibatalkan mendadak, tutor sudah hadir</td><td>Dihitung hadir.</td></tr><tr><td>Honor bulan itu sudah disetujui atau dibayar</td><td>Tidak dihitung ulang.</td></tr></table>' +
    (f ? '<p class="k"><b>Contoh:</b> satu TTM pada bulan ' + ktnBulan_(f.b) + ' ditiadakan karena perubahan libur. Kewajiban bulan itu berkurang dari ' + f.q + ' menjadi ' + (f.q - 1) + ', dan nilai per kewajiban berubah dari ' + rp(f.per) + ' menjadi ' + rp(ktrNilai_(H, f.q - 1)) + '. Tutor yang melaksanakan ' + (f.q - 1) + ' kewajiban tersebut tetap menerima ' + rp(H) + '.</p>' : '') +
    '</div><div class="utuh"><h4>G. Waktu dan cara pembayaran</h4>' + ktnOl_(['Honor dibayarkan tanggal ' + d.tanggalBayar + ' bulan berikutnya. Apabila jatuh pada hari Minggu, honor dibayarkan hari Senin.', 'Honor dibayarkan secara <b>tunai</b> atau <b>transfer</b> ke rekening/dompet digital PIHAK KEDUA yang tercatat di aplikasi.',
      'Pembayaran tunai disertai tanda terima yang ditandatangani PIHAK KEDUA. Pembayaran transfer disertai bukti transfer. Keduanya dicatat di aplikasi.', 'Sesi yang batas penyelesaiannya belum lewat saat honor dihitung dianggap terlaksana. Apabila kemudian tidak selesai, potongannya diperhitungkan pada honor bulan berikutnya atau, untuk bulan terakhir, sebelum honor terakhir dibayarkan.']) + '</div>';
}

function ktnTtdKs_(kop, kata, tgl) {
  return '<table style="width:100%;margin-top:16px;page-break-inside:avoid"><tr><td style="width:55%"></td><td><table class="id" style="margin:0"><tr><td>' + kata + ' di</td><td>: ' + kluE_(kop.kota || '') + '</td></tr><tr><td>Pada tanggal</td><td>: ' + kluE_(tgl) + '</td></tr></table>Kepala ' + kluE_(kop.nama) +
    ',<div style="height:24mm"></div>' + ttdKsNama_('<b><u>' + kluE_(kop.kepala) + '</u></b>') + '</td></tr></table>';
}
function ktnBt_(a) { return '<table class="bt">' + a.map(function(r) { return '<tr><td style="width:6mm">' + r[0] + '</td><td>' + r[1] + '</td></tr>'; }).join('') + '</table>'; }
function ktnPs_(a) { return '<table class="ps">' + a.map(function(r) { return '<tr><td style="width:27mm;text-align:left">' + r[0] + '</td><td style="width:5mm">:</td><td>' + r[1] + '</td></tr>'; }).join('') + '</table>'; }
function ktnIzin_(kop) {   // "Izin Operasional 400.3..." dari baris kop
  var m = /Izin Operasional\s*(?:Nomor|No\.?)?\s*:?\s*([^\s•|]+)/i.exec((kop.baris || []).join(' | '));
  return m ? 'Izin Operasional ' + kop.nama + ' Nomor ' + m[1].replace(/[.,;]$/, '') : 'Izin Operasional ' + kop.nama;
}
function ktnSk_(d, x) {
  var e = kluE_, kop = ktnKop_(d), K = kop.nama.toUpperCase(), tgl = ktnTgl_(x['DISETUJUI PADA']), per = d.per.semester + ' TAHUN PELAJARAN ' + d.per.tahun, t = '<div style="text-align:center;font-weight:bold;margin:8px 0">';
  return ktnDok_(['<div class="jd">KEPUTUSAN KEPALA ' + e(K) + '</div><div class="c">NOMOR: ' + e(x['NOMOR SK']) + '</div>' + t + 'TENTANG<br>PENGANGKATAN TUTOR<br>SEMESTER ' + e(per.toUpperCase()) + '</div>' + t + 'KEPALA ' + e(K) + ',</div>' +
    ktnPs_([['Menimbang', ktnBt_([['a.', 'bahwa untuk kelancaran pembelajaran pendidikan kesetaraan Paket A, Paket B, dan Paket C diperlukan tutor pada setiap mata pelajaran dan rombongan belajar;'], ['b.', 'bahwa nama yang tercantum dalam keputusan ini dinilai mampu dan telah menyatakan persetujuannya melalui Kontrak Kerja Tutor;'],
      ['c.', 'bahwa berdasarkan pertimbangan huruf a dan huruf b, perlu menetapkan Keputusan Kepala ' + e(kop.nama) + ' tentang Pengangkatan Tutor.']])],
      ['Mengingat', ktnBt_([['1.', 'Undang-Undang Nomor 20 Tahun 2003 tentang Sistem Pendidikan Nasional;'], ['2.', 'Peraturan Pemerintah Nomor 57 Tahun 2021 tentang Standar Nasional Pendidikan sebagaimana telah diubah dengan Peraturan Pemerintah Nomor 4 Tahun 2022;'], ['3.', e(ktnIzin_(kop)) + ';'],
        ['4.', 'Kontrak Kerja Tutor Nomor ' + e(x.NOMOR) + ' tanggal ' + e(tgl) + '.']])]]) + t + 'MEMUTUSKAN:</div>' +
    ktnPs_([['Menetapkan', '<b>KEPUTUSAN KEPALA ' + e(K) + ' TENTANG PENGANGKATAN TUTOR SEMESTER ' + e(per.toUpperCase()) + '.</b>'],
      ['KESATU', 'Mengangkat <b>' + e(d.nama) + '</b>, NIK ' + e(x.NIK) + ', sebagai <b>Tutor</b> ' + e(kop.nama) + ' dengan mata pelajaran yang diampu sebagai berikut:' + ktnMapel_(d)],
      ['KEDUA', 'Tugas, hak, kewajiban, dan honor tutor mengikuti Kontrak Kerja Tutor. Rincian pelaksanaan tugas dituangkan dalam Surat Tugas.'],
      ['KETIGA', 'Keputusan ini berlaku terhitung mulai tanggal ' + ktnTgl_(d.mulai) + ' sampai dengan ' + ktnTgl_(d.akhir) + ', dan berakhir lebih awal apabila Kontrak Kerja Tutor berakhir.'],
      ['KEEMPAT', 'Biaya yang timbul akibat keputusan ini dibebankan pada anggaran ' + e(kop.nama) + '.'], ['KELIMA', 'Apabila di kemudian hari terdapat kekeliruan dalam keputusan ini, akan diperbaiki sebagaimana mestinya.']]) +
    ktnTtdKs_(kop, 'Ditetapkan', tgl)], 14);
}
function ktnSt_(d, x) {
  var e = kluE_, kop = ktnKop_(d), tempat = ktnTempat_(d), tgl = ktnTgl_(x['DISETUJUI PADA']);
  var id = function(a) { return '<table class="id" style="margin-left:8mm">' + a.map(function(r) { return '<tr><td style="width:36mm">' + r[0] + '</td><td>: ' + r[1] + '</td></tr>'; }).join('') + '</table>'; };
  return ktnDok_(['<div class="jd"><u>SURAT TUGAS</u></div><div class="c">Nomor: ' + e(x['NOMOR ST']) + '</div><p>Yang bertanda tangan di bawah ini:</p>' + id([['Nama', e(kop.kepala)], ['Jabatan', 'Kepala ' + e(kop.nama)]]) +
    '<p>berdasarkan Keputusan Kepala ' + e(kop.nama) + ' Nomor ' + e(x['NOMOR SK']) + ' tentang Pengangkatan Tutor dan Kontrak Kerja Tutor Nomor ' + e(x.NOMOR) + ', menugaskan:</p>' +
    id([['Nama', '<b>' + e(d.nama) + '</b>'], ['NIK', e(x.NIK)], ['Jabatan', 'Tutor'], ['Masa tugas', ktnTgl_(d.mulai) + ' sampai dengan ' + ktnTgl_(d.akhir)], ['Tempat tugas', (tempat ? e(tempat) + ' dan ' : '') + 'aplikasi TH.E-Course']]
      .concat(d.jadwal.length ? [['Jadwal tatap muka', e(d.jadwal.join('; '))]] : [])) +
    '<p>untuk mengampu mata pelajaran berikut pada Semester ' + e(d.per.semester + ' Tahun Pelajaran ' + d.per.tahun) + ':</p>' + ktnMapel_(d) + '<p>dengan rincian tugas:</p>' +
    ktnBt_((d.ttm.length ? ['melaksanakan Tatap Muka (TTM) sesuai jadwal dan kalender akademik terbaru di aplikasi;'] : []).concat(['membuka dan mendampingi sesi pembelajaran di aplikasi TH.E-Course;', 'menilai diskusi, tugas, dan ujian, serta melaksanakan remedial atau susulan;',
      'menyiapkan perangkat pembelajaran dan soal;', 'mengisi nilai rapor dan menyampaikan laporan kepada Kepala PKBM.']).map(function(s, i) { return [(i + 1) + '.', s]; })) +
    '<p>Surat tugas ini diberikan untuk dilaksanakan dengan penuh tanggung jawab dan berakhir apabila masa tugas atau Kontrak Kerja Tutor berakhir.</p>' + ktnTtdKs_(kop, 'Dikeluarkan', tgl)], 14);
}
