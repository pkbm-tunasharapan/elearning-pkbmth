// ============================================================================
// v1.99.0: SURAT KETERANGAN DITERIMA untuk siswa.
// - Data siswa dari WARGA BELAJAR (+ BIODATA WB untuk alamat & orang tua). Rombel bawaan = rombel siswa saat ini,
//   boleh dipilih rombel lain (program di surat mengikuti rombel terpilih).
// - Nomor otomatis per tahun: NNN/SKet/PKBM-TH/<bulan romawi>/<tahun>; cetak ulang siswa+rombel+tahun ajaran yang
//   sama memakai nomor yang sama. Semua surat tercatat di tab SURAT KETERANGAN.
// - Cap & contoh tanda tangan (PNG latar transparan) disimpan di Google Drive (folder rahasia), diatur Admin / KS.
// v1.159.0: SURAT KETERANGAN SEKOLAH (jenis 'Aktif'): siswa benar siswa PKBM dan saat ini duduk di rombel tertentu.
//   Memakai nomor, kop, cap & tanda tangan KS yang sama; riwayat & nomor cetak ulang dipisah per jenis.
// ============================================================================
var SKD = {
  TAB: 'SURAT KETERANGAN',
  HDR: ['NOMOR', 'URUT', 'TAHUN', 'JENIS', 'ID WB', 'NAMA', 'ID ROMBEL', 'ROMBEL', 'PROGRAM', 'TAHUN AJARAN', 'TANGGAL SURAT', 'DICETAK OLEH', 'WAKTU'],
  KODE: 'SKet/PKBM-TH',
  PROP_FOLDER: 'SKD_FOLDER', PROP_CAP: 'SKD_CAP_ID', PROP_TTD: 'SKD_TTD_ID', PROP_TEMPAT: 'SKD_TEMPAT',
  PERAN_GAMBAR: ['Admin', 'Superadmin', 'Kepala Sekolah'],
  ROMAWI: ['I', 'II', 'III', 'IV', 'V', 'VI', 'VII', 'VIII', 'IX', 'X', 'XI', 'XII']
};

function skdBaca_() { return absBaca_(SKD.TAB, SKD.HDR); }

function skdNomor_(urut, tgl) {
  return ('00' + urut).slice(-3) + '/' + SKD.KODE + '/' + SKD.ROMAWI[Number(tgl.slice(5, 7)) - 1] + '/' + tgl.slice(0, 4);
}
function skdUrutBerikut_(t, tahun) {
  var maks = 0;
  for (var i = 1; i < t.v.length; i++) {
    if (sTeks_(absNilai_(t, t.v[i], 'TAHUN')).trim() !== tahun) continue;
    var u = Number(absNilai_(t, t.v[i], 'URUT')) || 0;
    if (u > maks) maks = u;
  }
  return maks + 1;
}
function skdNamaProgram_(p) {
  p = String(p || '').toUpperCase();
  if (/PKT-?A|PAKET A/.test(p)) return 'Paket A';
  if (/PKT-?B|PAKET B/.test(p)) return 'Paket B';
  if (/PKT-?C|PAKET C/.test(p)) return 'Paket C';
  return String(p || '');
}

// ---------- cap & tanda tangan ----------
function skdGambarB64_(prop) {
  var id = PropertiesService.getScriptProperties().getProperty(prop);
  if (!id) return '';
  try { return Utilities.base64Encode(DriveApp.getFileById(id).getBlob().getBytes()); } catch (e) { return ''; }
}
function skdWajibGambar_(token) {
  var p = stafDariToken_(token);
  if (SKD.PERAN_GAMBAR.indexOf(p.peran) < 0) throw new Error('Cap & tanda tangan hanya diatur Admin atau Kepala Sekolah.');
  return p;
}
function waAdminSuratGambar(token) {
  skdWajibGambar_(token);
  var pr = PropertiesService.getScriptProperties();
  return { cap: skdGambarB64_(SKD.PROP_CAP), ttd: skdGambarB64_(SKD.PROP_TTD), tempat: pr.getProperty(SKD.PROP_TEMPAT) || '' };
}
// q: {jenis: 'cap'|'ttd', png: base64 PNG ('' = hapus)}
function waAdminSuratGambarSimpan(token, q) {
  var p = skdWajibGambar_(token);
  q = q || {};
  var jenis = q.jenis === 'cap' ? 'cap' : q.jenis === 'ttd' ? 'ttd' : '';
  if (!jenis) throw new Error('Jenis gambar tidak dikenal.');
  var prop = jenis === 'cap' ? SKD.PROP_CAP : SKD.PROP_TTD, pr = PropertiesService.getScriptProperties();
  var lama = pr.getProperty(prop), png = String(q.png || '').replace(/^data:[^,]*,/, '');
  if (png) {
    var bytes = Utilities.base64Decode(png);
    if (bytes.length > 3 * 1024 * 1024) throw new Error('Gambar terlalu besar (maks. 3 MB).');
    var f = bhFolder_(SKD.PROP_FOLDER, 'TH.E-Course - Cap & Tanda Tangan Surat (rahasia)')
      .createFile(Utilities.newBlob(bytes, 'image/png', (jenis === 'cap' ? 'Cap' : 'Tanda tangan') + ' ' + absWaktu_() + '.png'));
    pr.setProperty(prop, f.getId());
  } else {
    pr.deleteProperty(prop);
  }
  if (lama) { try { DriveApp.getFileById(lama).setTrashed(true); } catch (e) {} }
  catat_(p.peran, '-', p.nama, 'Surat: ' + (png ? 'ganti ' : 'hapus ') + (jenis === 'cap' ? 'cap' : 'tanda tangan'), '', 'OK');
  return { sukses: true };
}

// ---------- daftar siswa, rombel, riwayat ----------
function waStafSuratDiterimaDaftar(token) {
  stafDariToken_(token);
  return skdDaftar_('Diterima');
}
function waStafSuratAktifDaftar(token) {
  stafDariToken_(token);
  return skdDaftar_('Aktif');
}
function waStafSuratAktif(token, q) {
  var p = stafDariToken_(token);
  q = q || {};
  q.jenis = 'Aktif';
  return skdTerbitkan_(q, p);
}
// jenis: 'Diterima' (siswa aktif + calon) | 'Aktif' (hanya siswa aktif yang sudah punya rombel)
function skdJenis_(t, r) { return sTeks_(absNilai_(t, r, 'JENIS')).trim() || 'Diterima'; }
function skdDaftar_(jenis) {
  var rb = honProgramRombel_(), rombel = [];
  Object.keys(rb).forEach(function(id) { if (id && rb[id].nama) rombel.push({ id: id, nama: rb[id].nama, program: rb[id].program }); });
  rombel.sort(function(a, b) { return a.nama.localeCompare(b.nama, 'id', { numeric: true }); });
  var siswa = keuWbSemua_().filter(function(w) { return jenis === 'Aktif' ? (w.aktif && !w.calon && !!w.idRombel) : (w.aktif || w.calon); }).map(function(w) {
    return { id: w.id, nama: w.nama, nisn: w.nisn, idRombel: w.idRombel, namaRombel: w.namaRombel, calon: w.calon };
  }).sort(function(a, b) { return a.nama.localeCompare(b.nama); });
  var t = skdBaca_(), riwayat = [];
  for (var i = t.v.length - 1; i >= 1 && riwayat.length < 60; i--) {
    var r = t.v[i];
    if (skdJenis_(t, r) !== jenis) continue;
    riwayat.push({ nomor: sTeks_(absNilai_(t, r, 'NOMOR')).trim(), idWb: sTeks_(absNilai_(t, r, 'ID WB')).trim(), nama: sTeks_(absNilai_(t, r, 'NAMA')).trim(),
      idRombel: sTeks_(absNilai_(t, r, 'ID ROMBEL')).trim(), rombel: sTeks_(absNilai_(t, r, 'ROMBEL')).trim(), tahunAjaran: sTeks_(absNilai_(t, r, 'TAHUN AJARAN')).trim(),
      tanggal: absTgl_(absNilai_(t, r, 'TANGGAL SURAT')), oleh: sTeks_(absNilai_(t, r, 'DICETAK OLEH')).trim() });
  }
  var hari = absHariIni_(), pr = PropertiesService.getScriptProperties(), kop = kwKop_();
  return {
    jenis: jenis, siswa: siswa, rombel: rombel, riwayat: riwayat, tahunAjaran: nilPeriode_().tahun, hariIni: hari,
    nomorBerikut: (function() { try { return srtNomorBerikut_('PKBM-TH', 'SKet', hari); } catch (e) { return ''; } })(),   // v1.169.0: dari Agenda Surat
    tempat: pr.getProperty(SKD.PROP_TEMPAT) || kop.kota || '',
    adaCap: !!pr.getProperty(SKD.PROP_CAP), adaTtd: !!pr.getProperty(SKD.PROP_TTD)
  };
}

// q: {idWb, idRombel, tanggal (yyyy-MM-dd), tahunAjaran, tempat, nomor ('' = otomatis / nomor lama bila pernah dicetak)}
function waStafSuratDiterima(token, q) {
  var p = stafDariToken_(token);
  q = q || {};
  q.jenis = 'Diterima';
  return skdTerbitkan_(q, p);
}
function skdTerbitkan_(q, p) {
  var jenis = q.jenis === 'Aktif' ? 'Aktif' : 'Diterima';
  var idWb = String(q.idWb || '').trim(), idRombel = String(q.idRombel || '').trim();
  var tgl = /^\d{4}-\d{2}-\d{2}$/.test(String(q.tanggal || '')) ? String(q.tanggal) : absHariIni_();
  var ta = String(q.tahunAjaran || '').trim() || nilPeriode_().tahun, tempat = String(q.tempat || '').trim();
  var tempatSimpan = tempat;
  if (!tempat) tempat = PropertiesService.getScriptProperties().getProperty(SKD.PROP_TEMPAT) || '';
  if (!idWb) throw new Error('Pilih siswa.');
  var rb = honProgramRombel_(), r = rb[idRombel];
  if (!r) throw new Error(jenis === 'Aktif' ? 'Pilih rombel siswa.' : 'Pilih rombel tujuan.');
  // data siswa
  var w = absBaca_('WARGA BELAJAR'), s = null;
  for (var i = 1; i < w.v.length; i++) {
    if (sTeks_(absNilai_(w, w.v[i], 'ID WB')).trim() !== idWb) continue;
    var x = w.v[i];
    s = { nama: sTeks_(absNilai_(w, x, 'NAMA WB')).trim(), nisn: sTeks_(absNilai_(w, x, 'NISN')).trim(), jk: sTeks_(absNilai_(w, x, 'JENIS KELAMIN')).trim(),
      tempatLahir: sTeks_(absNilai_(w, x, 'TEMPAT LAHIR')).trim(), tglLahir: absTgl_(absNilai_(w, x, 'TANGGAL LAHIR')),
      alamat: sTeks_(absNilai_(w, x, 'ALAMAT')).trim(), ayah: sTeks_(absNilai_(w, x, 'NAMA AYAH')).trim(), ibu: sTeks_(absNilai_(w, x, 'NAMA IBU')).trim() };
    break;
  }
  if (!s) throw new Error('Siswa tidak ditemukan di Data Induk.');
  var b = bioBaca_();
  for (var j = 1; j < b.v.length; j++) {
    if (sTeks_(absNilai_(b, b.v[j], 'ID WB')).trim() !== idWb) continue;
    var y = b.v[j], g = function(h) { return sTeks_(absNilai_(b, y, h)).trim(); };
    var al = [g('ALAMAT'), g('RT') || g('RW') ? 'RT ' + (g('RT') || '-') + '/RW ' + (g('RW') || '-') : '', g('DUSUN'), g('KELURAHAN'), g('KECAMATAN'), g('KODE POS')]
      .filter(String).join(', ');
    if (al) s.alamat = al;
    s.ayah = g('NAMA AYAH') || s.ayah; s.ibu = g('NAMA IBU') || s.ibu; s.wali = g('NAMA WALI');
    break;
  }
  // nomor
  var lk = LockService.getScriptLock();
  lk.waitLock(30000);
  var nomor = String(q.nomor || '').trim();
  try {
    var t = skdBaca_(), lama = '';
    for (var k = t.v.length - 1; k >= 1; k--) {
      var rr = t.v[k];
      if (skdJenis_(t, rr) === jenis && sTeks_(absNilai_(t, rr, 'ID WB')).trim() === idWb && sTeks_(absNilai_(t, rr, 'ID ROMBEL')).trim() === idRombel &&
          sTeks_(absNilai_(t, rr, 'TAHUN AJARAN')).trim() === ta) { lama = sTeks_(absNilai_(t, rr, 'NOMOR')).trim(); break; }
    }
    var urut = '';
    if (!nomor && lama) nomor = lama;
    if (!nomor) {
      // v1.169.0: nomor dari Agenda Surat (register PKBM-TH, jenis SKet) agar satu urutan dengan surat lain
      var ag = srtTambah_({ register: 'PKBM-TH', tanggal: tgl, jenis: 'Surat Keterangan', bagian: 'Lembaga (PKBM)', sumber: 'aplikasi',
        ref: 'skd|' + jenis + '|' + idWb + '|' + idRombel + '|' + ta,
        perihal: (jenis === 'Aktif' ? 'SURAT KETERANGAN SEKOLAH ' : 'SURAT KETERANGAN DITERIMA ') + s.nama, tujuan: 'Nama terkait' }, p.nama);
      urut = ag.urut; nomor = ag.nomor;
    }
    else { var mu = /^(\d{1,4})\//.exec(nomor); urut = mu ? Number(mu[1]) : ''; }
    var baris = absBaris_(t, { 'NOMOR': nomor, 'URUT': urut, 'TAHUN': tgl.slice(0, 4), 'JENIS': jenis, 'ID WB': idWb, 'NAMA': s.nama, 'ID ROMBEL': idRombel,
      'ROMBEL': r.nama, 'PROGRAM': r.program, 'TAHUN AJARAN': ta, 'TANGGAL SURAT': tgl, 'DICETAK OLEH': p.nama, 'WAKTU': absWaktu_() });
    t.sh.getRange(t.sh.getLastRow() + 1, 1, 1, baris.length).setNumberFormat('@').setValues([baris]);
  } finally { lk.releaseLock(); }
  if (tempatSimpan) PropertiesService.getScriptProperties().setProperty(SKD.PROP_TEMPAT, tempatSimpan);
  catat_(p.peran, idRombel, p.nama, jenis === 'Aktif' ? 'Cetak surat keterangan sekolah' : 'Cetak surat keterangan diterima', s.nama + ' · ' + nomor, 'OK');
  var kop = kwKop_();
  return {
    jenis: jenis, nomor: nomor, tanggal: tgl, tempat: tempat || kop.kota, tahunAjaran: ta,
    siswa: { nama: s.nama, nisn: s.nisn, jk: s.jk, tempatLahir: s.tempatLahir, tglLahir: s.tglLahir, alamat: s.alamat, ortu: s.ayah || s.ibu || s.wali || '' },
    rombel: { id: idRombel, nama: r.nama, program: skdNamaProgram_(r.program) },
    kop: kop, kepala: kop.kepala, cap: skdGambarB64_(SKD.PROP_CAP), ttd: skdGambarB64_(SKD.PROP_TTD)
  };
}

// ---------- v1.99.1: unduhan mandiri oleh siswa baru ----------
// Surat tersedia bila SEMUA tagihan atas nama siswa (sasaran "Siswa") sudah lunas dan pembayarannya terverifikasi
// (transfer yang masih menunggu verifikasi belum dihitung). Rombel: surat yang pernah terbit -> rombel siswa -> kelas tujuan pendaftaran.
if (typeof API_FLUTTER !== 'undefined' && API_FLUTTER && API_FLUTTER.TAMBAHAN) {
  ['waRlSuratDiterima', 'waSiswaSuratDiterima'].forEach(function(f) { API_FLUTTER.TAMBAHAN[f] = true; });
}
function skdTerakhir_(idWb) {
  var t = skdBaca_();
  for (var i = t.v.length - 1; i >= 1; i--) {
    var r = t.v[i];
    if (sTeks_(absNilai_(t, r, 'ID WB')).trim() !== idWb || skdJenis_(t, r) !== 'Diterima') continue;
    return { nomor: sTeks_(absNilai_(t, r, 'NOMOR')).trim(), idRombel: sTeks_(absNilai_(t, r, 'ID ROMBEL')).trim(), tahunAjaran: sTeks_(absNilai_(t, r, 'TAHUN AJARAN')).trim(),
      tanggal: absTgl_(absNilai_(t, r, 'TANGGAL SURAT')) };
  }
  return null;
}
// kelas tujuan ("10", "Kelas 10", "C10") + program ("PKT-C", "Paket C") -> ID rombel bila tepat satu yang cocok
function skdRombelTujuan_(kelas, program) {
  var rb = honProgramRombel_(), k = String(kelas || '').toUpperCase().replace(/^\s*KELAS\s*/, '').replace(/[^A-Z0-9]/g, '');
  if (/^\d+$/.test(k)) k = (rlPaket_(program) || '') + k;
  if (!k) return '';
  var cocok = Object.keys(rb).filter(function(id) { return String(rb[id].nama).toUpperCase().replace(/^\s*KELAS\s*/, '').replace(/[^A-Z0-9]/g, '') === k; });
  return cocok.length === 1 ? cocok[0] : '';
}
// -> {tersedia, alasan, idRombel}
function skdKelayakan_(idWb, kelasTujuan, programTujuan) {
  var w = keuWbSemua_().filter(function(x) { return x.id === idWb; })[0];
  if (!w) return { tersedia: false, alasan: 'Data siswa belum ada di Data Induk.' };
  var pb = keuBayarPeta_(), tag = keuTagSemua_().data.filter(function(t) { return t.aktif && t.sasaran === 'Siswa' && keuKena_(t, w); });
  // hanya untuk siswa baru: harus ada tagihan pendaftaran (kategori Pendaftaran atau nama memuat "pendaftaran")
  var katDaf = (typeof RF !== 'undefined' && RF.KAT_DAF) || '';
  if (!tag.some(function(t) { return (katDaf && t.kategori === katDaf) || /pendaftaran/i.test(t.nama); })) return { tersedia: false, alasan: 'Belum ada tagihan pendaftaran atas nama Anda.', bukanBaru: true };
  var belum = tag.filter(function(t) { var r = keuRinci_(t, [w], pb)[0]; return !r || r.sisa > 0; });
  if (belum.length) return { tersedia: false, alasan: 'Tersedia setelah pembayaran ' + belum.map(function(t) { return t.nama; }).join(', ') + ' lunas dan diverifikasi.' };
  var lama = skdTerakhir_(idWb);
  var idRombel = (lama && lama.idRombel) || w.idRombel || skdRombelTujuan_(kelasTujuan, programTujuan);
  if (!idRombel) return { tersedia: false, alasan: 'Pembayaran lunas. Surat tersedia setelah petugas menetapkan kelas Anda.' };
  return { tersedia: true, alasan: '', idRombel: idRombel, lama: lama };
}
function skdMandiri_(idWb, kelasTujuan, programTujuan, oleh) {
  var k = skdKelayakan_(idWb, kelasTujuan, programTujuan);
  if (!k.tersedia) throw new Error(k.alasan);
  var lama = k.lama && k.lama.idRombel === k.idRombel ? k.lama : null;
  return skdTerbitkan_({ idWb: idWb, idRombel: k.idRombel, nomor: lama ? lama.nomor : '', tanggal: lama ? lama.tanggal : '', tahunAjaran: lama ? lama.tahunAjaran : '' },
    { nama: oleh, peran: 'Siswa' });
}
// halaman status pendaftaran (link referral, tanpa login)
function waRlSuratDiterima(kodeStatus) {
  var x = rlCariStatus_(kodeStatus);
  if (!x['ID WB'] || x['ID WB'] === '-') throw new Error('Pendaftaran belum disetujui.');
  return skdMandiri_(x['ID WB'], x['KELAS TUJUAN'], x['PROGRAM'], 'Pendaftar (unduh mandiri)');
}
// aplikasi siswa
function waSiswaSuratDiterima(token) {
  var s = siswaDariSesi_(token), w = ksWb_(s);
  return skdMandiri_(w.id, '', '', 'Siswa (unduh mandiri)');
}
function skdStatusUntuk_(idWb, kelas, program) {
  try { var k = skdKelayakan_(idWb, kelas, program); return k.bukanBaru ? null : { tersedia: k.tersedia, alasan: k.alasan }; } catch (e) { return null; }
}

// ---------- v1.100.0: cap & tanda tangan Kepala Sekolah otomatis di semua berkas cetak ----------
// Berkas HTML menandai nama Kepala Sekolah dengan <span data-ttdks="1">NAMA</span>. Saat HTML diubah ke PDF di server
// (waStafHtmlPdf / waSiswaHtmlPdf / berkas buatan server), penanda diganti cap + tanda tangan (PNG transparan) di atas nama.
// Gambar tidak pernah dikirim ke perangkat pengguna; hanya tertanam di PDF hasil.
// v1.155.1: ukuran cap & ttd sebanding ruang tanda tangan (RUANG_MM): ttd ~78% tinggi ruang, cap ~1,03x ruang
// (bawah cap 3,5 mm di bawah garis nama, puncaknya tetap di bawah baris jabatan). Lebar dibatasi agar tidak masuk kolom sebelah.
var TKS = { PENANDA: /<span data-ttdks="1">/g, RUANG_MM: 32, TTD_MM: 25, CAP_MM: 33, TTD_MAKS_LEBAR: 62, CAP_MAKS_LEBAR: 42 };
var TKS_GAMBAR_ = null;
// lebar/tinggi PNG dari header IHDR (byte 16-23)
function tksUkuran_(b64) {
  var b = Utilities.base64Decode(b64.slice(0, 64));
  var n = function(i) { return ((b[i] & 255) << 24 >>> 0) + ((b[i + 1] & 255) << 16) + ((b[i + 2] & 255) << 8) + (b[i + 3] & 255); };
  return { w: n(16) || 1, h: n(20) || 1 };
}
function tksGambar_() {
  if (TKS_GAMBAR_) return TKS_GAMBAR_;
  var g = { cap: skdGambarB64_(SKD.PROP_CAP), ttd: skdGambarB64_(SKD.PROP_TTD) };
  if (g.cap) g.capU = tksUkuran_(g.cap);
  if (g.ttd) g.ttdU = tksUkuran_(g.ttd);
  TKS_GAMBAR_ = g;
  return g;
}
// gambar dimuat SEKALI per dokumen (kelas CSS berlatar data URI); tiap tanda tangan hanya memakai kelasnya
// tinggi gambar mengikuti TKS, dikecilkan sebanding bila lebarnya melewati batas (rasio asli dipertahankan)
function tksUkuranMm_(u, tinggi, maksLebar) {
  var r = (u && u.w && u.h) ? u.w / u.h : 1, h = Math.min(tinggi, maksLebar / r);
  return { w: (h * r).toFixed(1), h: h.toFixed(1) };
}
function tksGaya_(g) {
  var o = '';
  if (g.cap) {
    var c = tksUkuranMm_(g.capU, TKS.CAP_MM, TKS.CAP_MAKS_LEBAR);
    o += '.tks-cap{position:absolute;left:-7mm;bottom:-3.5mm;width:' + c.w + 'mm;height:' + c.h +
      'mm;background:url(data:image/png;base64,' + g.cap + ') no-repeat;background-size:100% 100%;opacity:0.93;transform:rotate(-8deg);-webkit-transform:rotate(-8deg);' +
      '-webkit-print-color-adjust:exact;print-color-adjust:exact}';
  }
  if (g.ttd) {
    var t = tksUkuranMm_(g.ttdU, TKS.TTD_MM, TKS.TTD_MAKS_LEBAR);
    o += '.tks-ttdw{position:absolute;left:-50mm;right:-50mm;bottom:1.2mm;text-align:center;line-height:0}' +
      '.tks-ttd{display:inline-block;width:' + t.w + 'mm;height:' + t.h + 'mm;background:url(data:image/png;base64,' + g.ttd +
      ') no-repeat;background-size:100% 100%;-webkit-print-color-adjust:exact;print-color-adjust:exact}';
  }
  return o;
}
// v1.155.1: sel tabel cetakan selalu bening (tanpa warna latar, termasuk putih) supaya tanda air/watermark
// (z-index:-1) tidak terpotong oleh header atau baris berwarna. Dipasang di setiap HTML -> PDF.
var PDF_BENING = '<style data-bening="1">table,thead,tbody,tfoot,tr,th,td{background-color:transparent!important}</style>';
function pdfBening_(html) {
  html = String(html || '');
  if (html.indexOf('data-bening="1"') >= 0) return html;
  html = pdfRuangTtd_(html);
  var i = html.search(/<\/head>/i);
  return i >= 0 ? html.slice(0, i) + PDF_BENING + html.slice(i) : PDF_BENING + html;
}

// v1.155.3: gambar data-URI PNG yang sama berulang (watermark logo per halaman: <img src="data:..." style="width:Wmm">)
// disimpan SEKALI sebagai latar CSS; tiap halaman cukup memakai kelasnya. Dokumen berkop per siswa (puluhan halaman)
// sebelumnya membengkak > batas ukuran ("Dokumen terlalu besar untuk dibuat PDF").
function pdfGambarSekali_(html) {
  html = String(html || '');
  var re = /<img src="(data:image\/png;base64,[A-Za-z0-9+\/=]+)" style="width:([\d.]+)mm">/g, hitung = {}, m;
  while ((m = re.exec(html))) hitung[m[1]] = (hitung[m[1]] || 0) + 1;
  var kelas = {}, css = '', n = 0;
  Object.keys(hitung).forEach(function(uri) {
    if (hitung[uri] < 2) return;
    var u = { w: 1, h: 1 };
    try { u = tksUkuran_(uri.slice(uri.indexOf(',') + 1)); } catch (e) {}
    var k = 'pgs' + (n++);
    kelas[uri] = { k: k, r: u.h / u.w };
    css += '.' + k + '{display:inline-block;background:url(' + uri + ') no-repeat;background-size:100% 100%;-webkit-print-color-adjust:exact;print-color-adjust:exact}';
  });
  if (!css) return html;
  html = html.replace(re, function(t, uri, w) {
    var x = kelas[uri];
    return x ? '<span class="' + x.k + '" style="width:' + w + 'mm;height:' + (Number(w) * x.r).toFixed(1) + 'mm"></span>' : t;
  });
  var gaya = '<style>' + css + '</style>', i = html.search(/<\/head>/i);
  return i >= 0 ? html.slice(0, i) + gaya + html.slice(i) : gaya + html;
}

// v1.155.1: ruang cap & tanda tangan seragam TKS.RUANG_MM di semua cetakan (server & aplikasi). Pola lama
// "Jabatan<br><br><br><br>Nama" (3-6 <br>, ~15-20 mm) diganti satu jarak tetap, hanya bila diikuti nama/garis/ttd.
function pdfRuangTtd_(html) {
  var ruang = '<div style="height:' + TKS.RUANG_MM + 'mm;line-height:0;font-size:0"></div>';
  return String(html || '').replace(/(?:<br\s*\/?>\s*){3,6}(?=(?:<b\b|<u\b|<span\b|<img\b|\(|[^<\s]))/gi, ruang);
}

function ttdKsSisip_(html) {
  html = pdfBening_(html);
  if (html.indexOf('data-ttdks="1"') < 0) return html;
  var g = { cap: '', ttd: '' };
  try { g = tksGambar_(); } catch (e) {}
  if (!g.cap && !g.ttd) return html.replace(TKS.PENANDA, '<span>');
  var lapis = (g.cap ? '<span class="tks-cap"></span>' : '') + (g.ttd ? '<span class="tks-ttdw"><span class="tks-ttd"></span></span>' : '');
  // hanya bila nama tercetak = Kepala Sekolah aktif (rapor periode lalu bisa ditandatangani kepala sebelumnya)
  // nama dibandingkan tanpa gelar (bagian sebelum koma); sumber: akun KS aktif & isian Identitas_Sekolah
  var ks = {};
  try { ks[tksInti_(nilLembaga_().kepala)] = true; } catch (e2) {}
  try { ks[tksInti_((getIdentitasSekolah_() || {}).namaKepala)] = true; } catch (e3) {}
  delete ks[''];
  var cek = Object.keys(ks).length > 0, ada = false;
  html = html.replace(/<span data-ttdks="1">([\s\S]*?)<\/span>/g, function(m, isi) {
    if (cek && !ks[tksInti_(isi)]) return '<span>' + isi + '</span>';
    ada = true;
    return '<span style="position:relative;display:inline-block">' + lapis + isi + '</span>';
  });
  if (!ada) return html;
  var gaya = '<style>' + tksGaya_(g) + '</style>';
  return html.indexOf('</head>') >= 0 ? html.replace('</head>', gaya + '</head>') : gaya + html;
}
// v1.180.1: HTML kiriman APLIKASI staf tidak dapat dipastikan isinya, jadi cap & ttd KS hanya ditempel untuk staf yang
// berizin "ubah" pada fitur capKs (bawaan: Admin, Superadmin, Kepala Sekolah; peran lain lewat Peran & Izin).
// Tanpa izin: dokumen tetap jadi, ruang cap kosong untuk tanda tangan basah. Setiap pemakaian dicatat di Log Aktivitas.
// Berkas yang HTML-nya disusun server memakai ttdKsSisip_ langsung.
function ttdKsBoleh_(p) {
  // peran asli, bukan peran pelaksana fitur tambahan (izTerapkanProksi_)
  var peta = izPetaPengguna_({ peran: p.peranDasarAsli || p.peranAsli || p.peran, peranKustom: p.peranKustom || '' });
  return peta.capKs === 'ubah';
}
function ttdKsLepas_(html) { return String(html || '').replace(TKS.PENANDA, '<span>'); }
function ttdKsRingkas_(html) {
  return tksNorm_(String(html || '').replace(/<(style|title)\b[^>]*>[\s\S]*?<\/\1>/gi, ' ').replace(/<[^>]*>/g, ' ')).slice(0, 120);
}
// -> { html, tanpaCap }: tanpaCap = dokumen meminta cap tetapi staf ini tidak berizin.
function ttdKsSisipStaf_(p, html) {
  html = String(html || '');
  if (html.indexOf('data-ttdks="1"') < 0) return { html: pdfBening_(html), tanpaCap: false };
  if (!ttdKsBoleh_(p)) return { html: pdfBening_(ttdKsLepas_(html)), tanpaCap: true };
  var jadi = ttdKsSisip_(html);
  if (/class="tks-(cap|ttdw)"/.test(jadi)) catat_(p.peran, p.id, p.nama, 'Cetak dengan cap & ttd KS', ttdKsRingkas_(html) + ' · sidik ' + sha256_(html).slice(0, 12), 'OK');
  return { html: jadi, tanpaCap: false };
}
function tksNorm_(s) {
  return String(s || '').replace(/<[^>]*>/g, '').replace(/&amp;/g, '&').replace(/&quot;/g, '"').replace(/&#39;/g, "'").replace(/\s+/g, ' ').trim().toLowerCase();
}
function tksInti_(s) { return tksNorm_(s).split(',')[0].replace(/\.$/, '').trim(); }
function ttdKsNama_(namaHtml) { return '<span data-ttdks="1">' + namaHtml + '</span>'; }
