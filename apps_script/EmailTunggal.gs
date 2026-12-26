// ============================================================================
// SATU EMAIL SATU AKUN (v1.193.0, diperketat v1.193.1)
// ----------------------------------------------------------------------------
// Kode reset PIN siswa dikirim ke email akun, staf masuk dengan akun Google, dan mitra masuk dengan email, jadi satu
// email hanya boleh dipakai SATU akun dari jenis apa pun: siswa, tutor/staf, atau mitra promotor. Orang yang punya
// akun siswa sekaligus akun staf memakai dua email berbeda.
// Yang dianggap satu akun: akun siswa + catatannya di WARGA BELAJAR + pendaftarannya; akun staf + catatannya di TUTOR.
// Diperiksa hanya saat email BARU atau BERUBAH: data lama yang terlanjur sama tidak dihapus dan tetap bisa disimpan
// untuk perubahan lain.
// diri = akun yang sedang menyimpan: {jenis: 'siswa' | 'staf' | 'mitra', nama: teks atau daftar, tgl: teks atau daftar, id}
// ============================================================================
var EUT = { PESAN: 'Email ini sudah dipakai akun lain. Satu email hanya untuk satu akun; gunakan email milik sendiri.' };

function eutRapi_(e) { e = String(e === null || e === undefined ? '' : e).trim().toLowerCase(); return e.indexOf('@') > 0 ? e : ''; }
function eutNama_(n) { return sswKompak_(String(n || '').split(',')[0]); }   // tanpa gelar di belakang koma
function eutDaftar_(x) { return (Array.isArray(x) ? x : [x]).filter(function(y) { return y !== null && y !== undefined && String(y) !== ''; }); }

// Akun lain yang memakai email ini: {nama, jenis} atau null.
function eutPemilik_(email, diri) {
  email = eutRapi_(email);
  if (!email) return null;
  diri = diri || {};
  var namaDiri = {}, tglDiri = {}, adaTgl = false, i;
  eutDaftar_(diri.nama).forEach(function(n) { if (eutNama_(n)) namaDiri[eutNama_(n)] = true; });
  eutDaftar_(diri.tgl).forEach(function(t) { t = formatTanggalUntukBanding_(t); if (t) { tglDiri[t] = true; adaTgl = true; } });
  // siswa yang sama: nama sama, dan tanggal lahir sama bila keduanya diketahui
  var siswaIni = function(n, t) {
    if (diri.jenis !== 'siswa' || !namaDiri[eutNama_(n)]) return false;
    t = t ? formatTanggalUntukBanding_(t) : '';
    return !t || !adaTgl || tglDiri[t] === true;
  };
  var stafIni = function(n) { return diri.jenis === 'staf' && namaDiri[eutNama_(n)] === true; };
  var profil = {}, ps = profilSheet_(), n = ps.getLastRow() - 1;
  if (n > 0) ps.getRange(2, 1, n, 4).getValues().forEach(function(r) { profil[String(r[0])] = eutRapi_(r[3]); });

  // akun siswa: email profil, atau kontak di tab Siswa (sama dengan profilSiswaData_)
  var v = getSheetData(CONFIG.SHEETS.SISWA), punya = {};
  for (i = 1; i < v.length; i++) {
    var nm = sTeks_(v[i][1]).trim(), e = profil['S|' + String(v[i][0]).trim() + '|' + normNama_(nm)] || eutRapi_(v[i][4]);
    if (!e) continue;
    punya[eutNama_(nm)] = true;
    if (e === email && !siswaIni(nm, v[i][2])) return { nama: nm, jenis: 'akun siswa' };
  }
  // akun staf: dikenali dari ID bila ada, selain itu dari nama
  var staf = bacaPengguna_().filter(function(u) {
    return (profil['P|' + u.id] === email || eutRapi_(u.hp) === email) && !(diri.jenis === 'staf' && diri.id ? u.id === diri.id : stafIni(u.nama));
  })[0];
  if (staf) return { nama: staf.nama, jenis: 'akun staf' };
  var t = absBaca_('TUTOR');
  for (i = 1; i < t.v.length; i++) {
    var tn = sTeks_(absNilai_(t, t.v[i], 'NAMA TUTOR')).trim();
    if (eutRapi_(absNilai_(t, t.v[i], 'EMAIL')) === email && !stafIni(tn)) return { nama: tn, jenis: 'tutor' };
  }
  var sim = ssoCariDiSim_(email);
  if (sim && !stafIni(sim.nama)) return { nama: sim.nama, jenis: 'akun staf' };
  // akun mitra promotor (yang ditolak tidak dihitung)
  var m = mtrBaca_().filter(function(x) { return x['STATUS'] !== 'Ditolak' && eutRapi_(x['EMAIL']) === email && !(diri.jenis === 'mitra' && diri.id && x['ID'] === diri.id); })[0];
  if (m) return { nama: m['NAMA'], jenis: 'mitra promotor' };
  // Data Induk: hanya bila akunnya belum punya email (email akun yang sudah diganti tidak terhalang catatan lama)
  t = absBaca_('WARGA BELAJAR');
  for (i = 1; i < t.v.length; i++) {
    var w = sTeks_(absNilai_(t, t.v[i], 'NAMA WB')).trim();
    if (eutRapi_(absNilai_(t, t.v[i], 'EMAIL')) === email && !punya[eutNama_(w)] && !siswaIni(w, absNilai_(t, t.v[i], 'TANGGAL LAHIR'))) return { nama: w, jenis: 'siswa di Data Induk' };
  }
  // pendaftaran mandiri yang masih menunggu persetujuan
  var d = pdmBaca_().filter(function(x) { return x['STATUS'] === 'Menunggu' && eutRapi_(x['EMAIL']) === email && !siswaIni(x['NAMA'], x['TANGGAL LAHIR']); })[0];
  return d ? { nama: d['NAMA'], jenis: 'pendaftar' } : null;
}

// Galat bila email baru sudah dipakai akun lain. Nama pemiliknya hanya disebut kepada Admin (sebut = true).
function eutPastikan_(baru, lama, diri, sebut) {
  if (!eutRapi_(baru) || eutRapi_(baru) === eutRapi_(lama)) return;
  var p = eutPemilik_(baru, diri);
  if (p) throw new Error(sebut ? 'Email ' + eutRapi_(baru) + ' sudah dipakai ' + p.nama + ' (' + p.jenis + '). Satu email hanya untuk satu akun.' : EUT.PESAN);
}

// Email calon siswa dari formulir (disetujui belakangan): dikosongkan bila sejak itu dipakai akun lain.
function eutCalon_(d) { return eutPemilik_(d.email, { jenis: 'siswa', nama: d.nama, tgl: d.tanggalLahir }) ? '' : d.email; }
