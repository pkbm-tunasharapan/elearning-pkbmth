// ============================================================================
// v1.99.0: SURAT KETERANGAN DITERIMA untuk siswa.
// - Data siswa dari WARGA BELAJAR (+ BIODATA WB untuk alamat & orang tua). Rombel bawaan = rombel siswa saat ini,
//   boleh dipilih rombel lain (program di surat mengikuti rombel terpilih).
// - Nomor otomatis per tahun: NNN/SKet/PKBM-TH/<bulan romawi>/<tahun>; cetak ulang siswa+rombel+tahun ajaran yang
//   sama memakai nomor yang sama. Semua surat tercatat di tab SURAT KETERANGAN.
// - Cap & contoh tanda tangan (PNG latar transparan) disimpan di Google Drive (folder rahasia), diatur Admin / KS.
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
  var rb = honProgramRombel_(), rombel = [];
  Object.keys(rb).forEach(function(id) { if (id && rb[id].nama) rombel.push({ id: id, nama: rb[id].nama, program: rb[id].program }); });
  rombel.sort(function(a, b) { return a.nama.localeCompare(b.nama, 'id', { numeric: true }); });
  var siswa = keuWbSemua_().filter(function(w) { return w.aktif || w.calon; }).map(function(w) {
    return { id: w.id, nama: w.nama, nisn: w.nisn, idRombel: w.idRombel, namaRombel: w.namaRombel, calon: w.calon };
  }).sort(function(a, b) { return a.nama.localeCompare(b.nama); });
  var t = skdBaca_(), riwayat = [];
  for (var i = t.v.length - 1; i >= 1 && riwayat.length < 60; i--) {
    var r = t.v[i];
    riwayat.push({ nomor: sTeks_(absNilai_(t, r, 'NOMOR')).trim(), idWb: sTeks_(absNilai_(t, r, 'ID WB')).trim(), nama: sTeks_(absNilai_(t, r, 'NAMA')).trim(),
      idRombel: sTeks_(absNilai_(t, r, 'ID ROMBEL')).trim(), rombel: sTeks_(absNilai_(t, r, 'ROMBEL')).trim(), tahunAjaran: sTeks_(absNilai_(t, r, 'TAHUN AJARAN')).trim(),
      tanggal: absTgl_(absNilai_(t, r, 'TANGGAL SURAT')), oleh: sTeks_(absNilai_(t, r, 'DICETAK OLEH')).trim() });
  }
  var hari = absHariIni_(), pr = PropertiesService.getScriptProperties(), kop = kwKop_();
  return {
    siswa: siswa, rombel: rombel, riwayat: riwayat, tahunAjaran: nilPeriode_().tahun, hariIni: hari,
    nomorBerikut: skdNomor_(skdUrutBerikut_(t, hari.slice(0, 4)), hari),
    tempat: pr.getProperty(SKD.PROP_TEMPAT) || kop.kota || '',
    adaCap: !!pr.getProperty(SKD.PROP_CAP), adaTtd: !!pr.getProperty(SKD.PROP_TTD)
  };
}

// q: {idWb, idRombel, tanggal (yyyy-MM-dd), tahunAjaran, tempat, nomor ('' = otomatis / nomor lama bila pernah dicetak)}
function waStafSuratDiterima(token, q) {
  var p = stafDariToken_(token);
  q = q || {};
  var idWb = String(q.idWb || '').trim(), idRombel = String(q.idRombel || '').trim();
  var tgl = /^\d{4}-\d{2}-\d{2}$/.test(String(q.tanggal || '')) ? String(q.tanggal) : absHariIni_();
  var ta = String(q.tahunAjaran || '').trim() || nilPeriode_().tahun, tempat = String(q.tempat || '').trim();
  if (!idWb) throw new Error('Pilih siswa.');
  var rb = honProgramRombel_(), r = rb[idRombel];
  if (!r) throw new Error('Pilih rombel tujuan.');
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
      if (sTeks_(absNilai_(t, rr, 'ID WB')).trim() === idWb && sTeks_(absNilai_(t, rr, 'ID ROMBEL')).trim() === idRombel &&
          sTeks_(absNilai_(t, rr, 'TAHUN AJARAN')).trim() === ta) { lama = sTeks_(absNilai_(t, rr, 'NOMOR')).trim(); break; }
    }
    var urut = '';
    if (!nomor && lama) nomor = lama;
    if (!nomor) { urut = skdUrutBerikut_(t, tgl.slice(0, 4)); nomor = skdNomor_(urut, tgl); }
    else { var mu = /^(\d{1,4})\//.exec(nomor); urut = mu ? Number(mu[1]) : ''; }
    var baris = absBaris_(t, { 'NOMOR': nomor, 'URUT': urut, 'TAHUN': tgl.slice(0, 4), 'JENIS': 'Diterima', 'ID WB': idWb, 'NAMA': s.nama, 'ID ROMBEL': idRombel,
      'ROMBEL': r.nama, 'PROGRAM': r.program, 'TAHUN AJARAN': ta, 'TANGGAL SURAT': tgl, 'DICETAK OLEH': p.nama, 'WAKTU': absWaktu_() });
    t.sh.getRange(t.sh.getLastRow() + 1, 1, 1, baris.length).setNumberFormat('@').setValues([baris]);
  } finally { lk.releaseLock(); }
  if (tempat) PropertiesService.getScriptProperties().setProperty(SKD.PROP_TEMPAT, tempat);
  catat_(p.peran, idRombel, p.nama, 'Cetak surat keterangan diterima', s.nama + ' · ' + nomor, 'OK');
  var kop = kwKop_();
  return {
    nomor: nomor, tanggal: tgl, tempat: tempat || kop.kota, tahunAjaran: ta,
    siswa: { nama: s.nama, nisn: s.nisn, jk: s.jk, tempatLahir: s.tempatLahir, tglLahir: s.tglLahir, alamat: s.alamat, ortu: s.ayah || s.ibu || s.wali || '' },
    rombel: { id: idRombel, nama: r.nama, program: skdNamaProgram_(r.program) },
    kop: kop, kepala: kop.kepala, cap: skdGambarB64_(SKD.PROP_CAP), ttd: skdGambarB64_(SKD.PROP_TTD)
  };
}
