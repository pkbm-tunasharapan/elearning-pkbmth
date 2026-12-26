// ============================================================================
// SATU EMAIL SATU AKUN (v1.193.0)
// ----------------------------------------------------------------------------
// Kode reset PIN siswa dikirim ke email akun dan staf masuk dengan akun Google, jadi satu email hanya boleh
// dipakai satu orang. Diperiksa hanya saat email BARU atau BERUBAH: data lama yang terlanjur sama tidak dihapus
// dan tetap bisa disimpan untuk perubahan lain. Orang yang sama dikenali dari namanya (akun, Data Induk, dan
// siswa yang juga staf boleh memakai email yang sama).
// ============================================================================
var EUT = { PESAN: 'Email ini sudah dipakai akun lain. Satu email hanya untuk satu akun; gunakan email milik sendiri.' };

function eutRapi_(e) { e = String(e === null || e === undefined ? '' : e).trim().toLowerCase(); return e.indexOf('@') > 0 ? e : ''; }

function eutNama_(n) { return sswKompak_(String(n || '').split(',')[0]); }   // tanpa gelar di belakang koma

// Pemilik lain dari email: {nama, jenis} atau null. nama = pemilik yang sedang menyimpan (teks atau daftar nama).
function eutPemilik_(email, nama) {
  email = eutRapi_(email);
  if (!email) return null;
  var diri = {};
  (Array.isArray(nama) ? nama : [nama]).forEach(function(n) { if (eutNama_(n)) diri[eutNama_(n)] = true; });
  var lain = function(n) { return !diri[eutNama_(n)]; };
  var i, profil = {}, ps = profilSheet_(), n = ps.getLastRow() - 1;
  if (n > 0) ps.getRange(2, 1, n, 4).getValues().forEach(function(r) { profil[String(r[0])] = eutRapi_(r[3]); });
  // akun siswa: email profil, atau kontak di tab Siswa (sama dengan profilSiswaData_)
  var v = getSheetData(CONFIG.SHEETS.SISWA), punya = {};
  for (i = 1; i < v.length; i++) {
    var nm = sTeks_(v[i][1]).trim(), e = profil['S|' + String(v[i][0]).trim() + '|' + normNama_(nm)] || eutRapi_(v[i][4]);
    if (!e) continue;
    punya[eutNama_(nm)] = true;
    if (e === email && lain(nm)) return { nama: nm, jenis: 'siswa' };
  }
  // akun staf
  var staf = bacaPengguna_().filter(function(u) { return (profil['P|' + u.id] || eutRapi_(u.hp)) === email && lain(u.nama); })[0];
  if (staf) return { nama: staf.nama, jenis: 'staf' };
  var sim = ssoCariDiSim_(email);
  if (sim && lain(sim.nama)) return { nama: sim.nama, jenis: 'staf' };
  // Data Induk: hanya bila akunnya belum punya email (email akun yang sudah diganti tidak terhalang catatan lama)
  var t = absBaca_('WARGA BELAJAR');
  for (i = 1; i < t.v.length; i++) {
    var w = sTeks_(absNilai_(t, t.v[i], 'NAMA WB')).trim();
    if (eutRapi_(absNilai_(t, t.v[i], 'EMAIL')) === email && !punya[eutNama_(w)] && lain(w)) return { nama: w, jenis: 'siswa' };
  }
  // pendaftaran mandiri yang masih menunggu persetujuan
  var d = pdmBaca_().filter(function(x) { return x['STATUS'] === 'Menunggu' && eutRapi_(x['EMAIL']) === email && lain(x['NAMA']); })[0];
  return d ? { nama: d['NAMA'], jenis: 'pendaftar' } : null;
}

// Galat bila email baru sudah dipakai orang lain. Nama pemiliknya hanya disebut kepada Admin (sebut = true).
function eutPastikan_(baru, lama, nama, sebut) {
  if (!eutRapi_(baru) || eutRapi_(baru) === eutRapi_(lama)) return;
  var p = eutPemilik_(baru, nama);
  if (p) throw new Error(sebut ? 'Email ' + eutRapi_(baru) + ' sudah dipakai ' + p.nama + ' (' + p.jenis + '). Satu email hanya untuk satu akun.' : EUT.PESAN);
}
