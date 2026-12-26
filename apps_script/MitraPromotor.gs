// ============================================================================
// MITRA PROMOTOR (v1.104.0)
// Orang luar (bukan tutor/staf/siswa) yang ingin menjadi promotor referral.
//  1. Mendaftar sendiri lewat aplikasi/web: identitas, foto KTP, selfie, tanda tangan, rekening atas nama sendiri,
//     dan PIN 6 angka buatannya sendiri (disimpan sebagai hash).                     STATUS: Menunggu
//  2. Admin / Kepala Sekolah memeriksa lalu menyetujui (dapat kode referral) atau menolak.   STATUS: Aktif / Ditolak
//  3. Mitra masuk dengan nomor HP + PIN. Aksesnya HANYA menu Referral (link saya, pendaftar saya, saldo, penarikan).
//     Bukan akun staf: tidak ada izin fitur lain. Bisa dinonaktifkan / PIN di-reset admin kapan saja.
//  Pengaman uang: pendaftar dari mitra tidak boleh bayar tunai lewat mitra (wajib transfer ke rekening lembaga),
//  dan rekening pencairan saldo mitra wajib atas nama mitra sendiri.
// Data: tab MITRA PROMOTOR (spreadsheet e-learning); berkas di folder rahasia referral.
// ============================================================================
var MTR = {
  TAB: 'MITRA PROMOTOR',
  HDR: ['ID', 'WAKTU', 'NAMA', 'HP', 'EMAIL', 'NIK', 'ALAMAT', 'PEKERJAAN', 'INFO', 'KTP', 'FOTO', 'TTD', 'BANK', 'NOMOR', 'ATAS NAMA',
    'STATUS', 'SALT', 'PIN', 'CATATAN', 'DIPROSES OLEH', 'DIPROSES PADA', 'TERAKHIR MASUK',
    'JENIS', 'SANDI AWAL', 'ID PENAWARAN'],   // v1.146.0: mitra lembaga dari penawaran MoU (masuk dengan email + sandi awal -> wajib buat PIN)
  PERAN: 'Mitra Promotor',
  AWAL: 'mitra_', DURASI: 21600,
  GAGAL_MAKS: 5, GAGAL_DETIK: 1800,
  BERKAS: { ktp: 'Foto KTP', foto: 'Foto selfie', ttd: 'Tanda tangan' },
  SANDI_AWAL: '123456', AWAL_PIN: 'mtrawal_', PIN_DETIK: 900
};

if (typeof API_FLUTTER !== 'undefined' && API_FLUTTER && API_FLUTTER.TAMBAHAN) {
  ['waMitraDaftar', 'waMitraMasuk', 'waMitraBuatPin', 'waMitraProfil', 'waMitraKeluar', 'waMitraGantiPin'].forEach(function(f) { API_FLUTTER.TAMBAHAN[f] = true; });
}

// ---------------- tabel ----------------
function mtrTab_() {
  // Rancangan 04: data di Supabase (lembar tiruan, IndukDua.gs). Pembaca & penulis di bawah tidak berubah.
  var tiruan = typeof in2LembarUntuk_ === 'function' ? in2LembarUntuk_(MTR.TAB) : null;
  if (tiruan) return tiruan;
  var ss = SpreadsheetApp.getActiveSpreadsheet(), sh = ss.getSheetByName(MTR.TAB);
  if (!sh) {
    sh = ss.insertSheet(MTR.TAB);
    sh.getRange(1, 1, 1, MTR.HDR.length).setValues([MTR.HDR]).setFontWeight('bold');
    sh.setFrozenRows(1);
    sh.getRange(2, 1, 1000, MTR.HDR.length).setNumberFormat('@');
  } else if (sh.getLastColumn() < MTR.HDR.length) {
    var ada = sh.getLastColumn();
    sh.getRange(1, ada + 1, 1, MTR.HDR.length - ada).setValues([MTR.HDR.slice(ada)]).setFontWeight('bold');
  }
  return sh;
}
function mtrBaca_() {
  var sh = mtrTab_(), n = sh.getLastRow() - 1, out = [];
  if (n < 1) return out;
  sh.getRange(2, 1, n, MTR.HDR.length).getValues().forEach(function(r, i) {
    if (!sTeks_(r[0]).trim()) return;
    var o = { _baris: i + 2 };
    MTR.HDR.forEach(function(h, j) { o[h] = r[j] instanceof Date ? Utilities.formatDate(r[j], absTz_(), 'yyyy-MM-dd HH:mm') : sTeks_(r[j]); });
    out.push(o);
  });
  return out;
}
function mtrUbah_(baris, o) {
  var sh = mtrTab_();
  Object.keys(o).forEach(function(h) { var j = MTR.HDR.indexOf(h); if (j >= 0) sh.getRange(baris, j + 1).setNumberFormat('@').setValue(o[h]); });
}
function mtrCari_(id) {
  var x = mtrBaca_().filter(function(r) { return r['ID'] === String(id); })[0];
  if (!x) throw new Error('Data mitra tidak ditemukan.');
  return x;
}

// ---------------- bantu ----------------
// 08xx / +628xx / 628xx -> 628xx
function mtrHp_(hp) {
  var s = String(hp || '').replace(/[^\d]/g, '');
  if (s.indexOf('0') === 0) s = '62' + s.slice(1);
  else if (s.indexOf('8') === 0) s = '62' + s;
  return s;
}
function mtrHpSah_(hp) { return /^628\d{7,12}$/.test(hp); }
function mtrHashPin_(salt, pin) { return sha256_(pepper_() + ':mitra:' + salt + ':' + String(pin).trim()); }
function mtrPinSah_(pin) {
  pin = String(pin || '').trim();
  if (!/^\d{6}$/.test(pin)) return 'PIN harus 6 angka.';
  if (/^(\d)\1{5}$/.test(pin) || '0123456789'.indexOf(pin) >= 0 || '9876543210'.indexOf(pin) >= 0) return 'PIN terlalu mudah ditebak. Hindari angka kembar atau berurutan.';
  return '';
}
// Nama rekening = nama mitra (abaikan gelar, tanda baca, huruf besar/kecil; boleh salah satu memuat yang lain).
function mtrNamaCocok_(a, b) {
  var f = function(s) { return normNama_(s).replace(/[^a-z ]/g, ' ').replace(/\s+/g, ' ').trim(); };
  var x = f(a), y = f(b);
  if (!x || !y) return false;
  return x === y || x.indexOf(y) >= 0 || y.indexOf(x) >= 0;
}
function mtrPublik_(x, lengkap) {
  var o = { id: x['ID'], waktu: x['WAKTU'], nama: x['NAMA'], hp: x['HP'], email: x['EMAIL'], status: x['STATUS'], catatan: x['CATATAN'],
    diprosesOleh: x['DIPROSES OLEH'], diprosesPada: x['DIPROSES PADA'], terakhirMasuk: x['TERAKHIR MASUK'],
    jenis: x['JENIS'] || 'Perorangan', belumPin: x['SANDI AWAL'] === 'Ya', idPenawaran: x['ID PENAWARAN'] || '' };
  if (lengkap) {
    o.nik = x['NIK']; o.alamat = x['ALAMAT']; o.pekerjaan = x['PEKERJAAN']; o.info = x['INFO'];
    o.rekening = { bank: x['BANK'], nomor: x['NOMOR'], atasNama: x['ATAS NAMA'] };
    o.berkas = Object.keys(MTR.BERKAS).filter(function(k) { return !!x[k.toUpperCase()]; });
  }
  return o;
}

// ---------------- pendaftaran (publik, tanpa login) ----------------
// d: {nama, hp, email, nik, alamat, pekerjaan, info, bank, nomor, atasNama, pin, setuju}; berkas: {ktp, foto, ttd} (dataUrl)
function waMitraDaftar(d, berkas) {
  d = d || {}; berkas = berkas || {};
  var nama = String(d.nama || '').replace(/\s+/g, ' ').trim().slice(0, 80);
  var hp = mtrHp_(d.hp), nik = String(d.nik || '').replace(/[^\d]/g, ''), email = String(d.email || '').trim().slice(0, 120);
  var alamat = String(d.alamat || '').trim().slice(0, 250), pekerjaan = String(d.pekerjaan || '').trim().slice(0, 60), info = String(d.info || '').trim().slice(0, 300);
  var bank = String(d.bank || '').trim().slice(0, 40), nomor = String(d.nomor || '').replace(/[^\d]/g, '').slice(0, 30), an = String(d.atasNama || '').replace(/\s+/g, ' ').trim().slice(0, 60);
  if (nama.length < 3) throw new Error('Isi nama lengkap sesuai KTP.');
  if (!mtrHpSah_(hp)) throw new Error('Nomor HP/WhatsApp belum benar. Contoh: 081234567890.');
  if (nik.length !== 16) throw new Error('NIK harus 16 angka sesuai KTP.');
  if (email && !emailValid_(email)) throw new Error('Alamat email belum benar.');
  if (alamat.length < 5) throw new Error('Isi alamat lengkap.');
  if (!bank || nomor.length < 6 || an.length < 3) throw new Error('Lengkapi rekening pencairan: nama bank/e-wallet, nomor (min 6 angka), dan atas nama.');
  if (!mtrNamaCocok_(an, nama)) throw new Error('Rekening pencairan harus atas nama Anda sendiri (' + nama + ').');
  var gp = mtrPinSah_(d.pin);
  if (gp) throw new Error(gp);
  if (d.setuju !== true) throw new Error('Centang persetujuan ketentuan mitra promotor.');
  Object.keys(MTR.BERKAS).forEach(function(k) { if (!berkas[k]) throw new Error('Unggah ' + MTR.BERKAS[k] + '.'); });
  if (hitung_('mtrdaftar_' + hp, 3600) > 5) throw new Error('Terlalu banyak percobaan. Coba lagi 1 jam lagi.');
  var kunci = LockService.getScriptLock();
  kunci.waitLock(20000);
  var id;
  try {
    in2KunciMulai_();   // Rancangan 04: baca segar; tulisan referral/pendaftaran (dan keuangan) tersimpan sebelum kunci dilepas
    var ada = mtrBaca_().filter(function(x) { return (x['HP'] === hp || x['NIK'] === nik) && x['STATUS'] !== 'Ditolak'; })[0];
    if (ada) throw new Error('Nomor HP atau NIK ini sudah terdaftar sebagai mitra (status: ' + ada['STATUS'] + '). ' + (ada['STATUS'] === 'Aktif' ? 'Silakan masuk.' : 'Hubungi admin bila perlu bantuan.'));
    eutPastikan_(email, '', { jenis: 'mitra' });   // v1.193.1
    id = rfId_('MTR-');
    var simpan = {};
    Object.keys(MTR.BERKAS).forEach(function(k) { simpan[k] = rfSimpanBerkas_(berkas[k], id + '_' + k + '_' + nama); });
    var salt = Utilities.getUuid().replace(/-/g, '');
    var row = {
      'ID': id, 'WAKTU': rfWaktu_(), 'NAMA': nama, 'HP': hp, 'EMAIL': email, 'NIK': nik, 'ALAMAT': alamat, 'PEKERJAAN': pekerjaan, 'INFO': info,
      'KTP': simpan.ktp, 'FOTO': simpan.foto, 'TTD': simpan.ttd, 'BANK': bank, 'NOMOR': nomor, 'ATAS NAMA': an,
      'STATUS': 'Menunggu', 'SALT': salt, 'PIN': mtrHashPin_(salt, d.pin)
    };
    var sh = mtrTab_(), r = sh.getLastRow() + 1;
    sh.getRange(r, 1, 1, MTR.HDR.length).setNumberFormat('@').setValues([MTR.HDR.map(function(h) { return row[h] === undefined ? '' : row[h]; })]);
  } catch (eKunci) { in2KunciGagal_(); throw eKunci; } finally { try { in2KunciSelesai_(); } finally { kunci.releaseLock(); } }
  try { catat_('Mitra', '', nama, 'Daftar mitra promotor', id, 'OK'); } catch (e) {}
  npKirim_('mitra_baru', { judul: 'Pendaftaran mitra promotor: ' + nama, isi: (pekerjaan ? pekerjaan + ' · ' : '') + 'HP ' + hp + '. Periksa KTP & data, lalu setujui atau tolak di Kelola Referral → Mitra.', aksi: 'referral_admin', ref: id });
  return { sukses: true, id: id, pesan: 'Pendaftaran terkirim. Admin akan memeriksa data Anda. Setelah disetujui, masuk dengan nomor HP dan PIN yang Anda buat.' };
}

// ---------------- masuk / sesi ----------------
// v1.146.0: masuk dengan nomor HP ATAU email (mitra lembaga dari penawaran MoU memakai email lembaga).
function mtrEmail_(e) { return String(e || '').trim().toLowerCase(); }
function mtrCariMasuk_(semua, id) {
  id = String(id || '').trim();
  var surel = id.indexOf('@') > 0, kunci = surel ? mtrEmail_(id) : mtrHp_(id);
  return { kunci: kunci, x: semua.filter(function(r) { return surel ? mtrEmail_(r['EMAIL']) === kunci : r['HP'] === kunci; })
    .sort(function(a, b) { return (a['STATUS'] === 'Ditolak') - (b['STATUS'] === 'Ditolak'); })[0] };
}
function mtrSesiBaru_(x) {
  var token = (Utilities.getUuid() + Utilities.getUuid()).replace(/-/g, '');
  CacheService.getScriptCache().put(MTR.AWAL + token, JSON.stringify({ id: x['ID'], s: x['SALT'] }), MTR.DURASI);
  mtrUbah_(x._baris, { 'TERAKHIR MASUK': rfWaktu_() });
  try { catat_('Mitra', '', x['NAMA'], 'Masuk mitra', '', 'OK'); } catch (e2) {}
  return { sukses: true, token: token, profil: mtrProfil_(x) };
}
function waMitraMasuk(hp, pin) {
  var c = mtrCariMasuk_(mtrBaca_(), hp), x = c.x;
  var kg = 'mtrgagal_' + c.kunci;
  if (bacaHitung_(kg) >= MTR.GAGAL_MAKS) return { sukses: false, pesan: 'Terlalu banyak percobaan yang salah. Tunggu 30 menit lalu coba lagi, atau minta admin me-reset PIN.' };
  if (!c.kunci || !x || !x['SALT'] || mtrHashPin_(x['SALT'], pin) !== x['PIN']) {
    hitung_(kg, MTR.GAGAL_DETIK);
    try { catat_('Mitra', '', c.kunci, 'Masuk mitra', 'HP/email atau PIN salah', 'GAGAL'); } catch (e) {}
    return { sukses: false, pesan: 'Nomor HP/email atau PIN salah.' };
  }
  if (x['STATUS'] === 'Menunggu') return { sukses: false, pesan: 'Pendaftaran mitra Anda masih diperiksa admin. Coba lagi setelah disetujui.' };
  if (x['STATUS'] === 'Ditolak') return { sukses: false, pesan: 'Pendaftaran mitra Anda ditolak' + (x['CATATAN'] ? ': ' + x['CATATAN'] : '.') };
  if (x['STATUS'] !== 'Aktif') return { sukses: false, pesan: 'Akun mitra Anda dinonaktifkan. Hubungi admin.' };
  if (mtAktif_()) return { sukses: false, pesan: mtPesan_() };
  try { CacheService.getScriptCache().remove(kg); } catch (e1) {}
  // v1.146.0: masih memakai sandi awal -> belum diberi sesi; wajib membuat PIN dulu (token sekali pakai, 15 menit)
  if (x['SANDI AWAL'] === 'Ya') {
    var tp = (Utilities.getUuid() + Utilities.getUuid()).replace(/-/g, '');
    CacheService.getScriptCache().put(MTR.AWAL_PIN + tp, JSON.stringify({ id: x['ID'], s: x['SALT'] }), MTR.PIN_DETIK);
    return { sukses: true, wajibPin: true, tokenPin: tp, nama: x['NAMA'],
      pesan: 'Ini pertama kali Anda masuk. Buat PIN 6 angka; setelah itu sandi awal tidak berlaku lagi.' };
  }
  return mtrSesiBaru_(x);
}
// v1.146.0: buat PIN pertama (wajib) untuk akun yang masih memakai sandi awal. Sandi awal langsung gugur.
function waMitraBuatPin(tokenPin, pin) {
  var c = CacheService.getScriptCache(), k = MTR.AWAL_PIN + String(tokenPin || ''), raw = tokenPin ? c.get(k) : null;
  if (!raw) throw new Error('Waktu membuat PIN habis. Masuk lagi dengan email dan sandi awal.');
  var s = JSON.parse(raw), x = mtrBaca_().filter(function(r) { return r['ID'] === s.id; })[0];
  if (!x || x['SALT'] !== s.s || x['SANDI AWAL'] !== 'Ya') { c.remove(k); throw new Error('Sesi tidak berlaku lagi. Masuk lagi.'); }
  if (x['STATUS'] !== 'Aktif') { c.remove(k); throw new Error('Akun mitra Anda tidak aktif. Hubungi admin.'); }
  var gp = mtrPinSah_(pin);
  if (gp) throw new Error(gp);
  if (String(pin).trim() === MTR.SANDI_AWAL) throw new Error('PIN tidak boleh sama dengan sandi awal.');
  var salt = Utilities.getUuid().replace(/-/g, '');
  mtrUbah_(x._baris, { 'SALT': salt, 'PIN': mtrHashPin_(salt, pin), 'SANDI AWAL': '' });
  c.remove(k);
  x['SALT'] = salt; x['PIN'] = mtrHashPin_(salt, pin); x['SANDI AWAL'] = '';
  try { catat_('Mitra', '', x['NAMA'], 'Buat PIN pertama mitra (sandi awal gugur)', x['ID'], 'OK'); } catch (e) {}
  return mtrSesiBaru_(x);
}
// Mitra aktif dari token. Galat: SESI_HABIS / MAINTENANCE. PIN di-reset atau dinonaktifkan -> sesi lama gugur.
function mitraDariToken_(token) {
  if (!token) throw new Error('SESI_HABIS');
  var c = CacheService.getScriptCache(), raw = c.get(MTR.AWAL + String(token));
  if (!raw) throw new Error('SESI_HABIS');
  var s = JSON.parse(raw);
  var x = mtrBaca_().filter(function(r) { return r['ID'] === s.id; })[0];
  if (!x || x['STATUS'] !== 'Aktif' || x['SALT'] !== s.s) { c.remove(MTR.AWAL + String(token)); throw new Error('SESI_HABIS'); }
  if (mtAktif_()) throw new Error('MAINTENANCE');
  if (!globalThis.__INTIP) { try { c.put(MTR.AWAL + String(token), raw, MTR.DURASI); } catch (e) {} }
  return { id: x['ID'], nama: x['NAMA'], hp: x['HP'], email: x['EMAIL'], _x: x };
}
function mtrProfil_(x) { return { jenis: 'Mitra', peran: MTR.PERAN, id: x['ID'], nama: x['NAMA'], hp: x['HP'], email: x['EMAIL'] }; }
function waMitraProfil(token) {
  try { return mtrProfil_(mitraDariToken_(token)._x); } catch (e) {
    if (String(e && e.message) === 'SESI_HABIS') return { jenis: 'Mitra', sesiHabis: true };
    throw e;
  }
}
function waMitraKeluar(token) {
  try { CacheService.getScriptCache().remove(MTR.AWAL + String(token || '')); } catch (e) {}
  return { sukses: true };
}
function waMitraGantiPin(token, lama, baru) {
  var m = mitraDariToken_(token), x = m._x;
  if (mtrHashPin_(x['SALT'], lama) !== x['PIN']) throw new Error('PIN lama salah.');
  var gp = mtrPinSah_(baru);
  if (gp) throw new Error(gp);
  var salt = Utilities.getUuid().replace(/-/g, '');
  mtrUbah_(x._baris, { 'SALT': salt, 'PIN': mtrHashPin_(salt, baru) });
  CacheService.getScriptCache().put(MTR.AWAL + String(token), JSON.stringify({ id: x['ID'], s: salt }), MTR.DURASI);   // sesi ini tetap
  try { catat_('Mitra', '', x['NAMA'], 'Ganti PIN mitra', '', 'OK'); } catch (e) {}
  return { sukses: true };
}

// ---------------- petugas (Admin / Kepala Sekolah) ----------------
function mtrPetugas_(token) {
  var p = stafDariToken_(token), q = absPeran_(p);
  if (!(q.admin || q.ks)) throw new Error('Persetujuan mitra promotor hanya untuk Admin dan Kepala Sekolah.');
  return p;
}
function waStafMitraDaftar(token) {
  mtrPetugas_(token);
  var saldo = {}, pendaftar = {};
  try { rfBaca_('SALDO').forEach(function(s) { saldo[s['PROMOTOR KUNCI']] = (saldo[s['PROMOTOR KUNCI']] || 0) + (Number(s['JUMLAH']) || 0); }); } catch (e) {}
  try { rfBaca_('DAFTAR').forEach(function(x) { pendaftar[x['PROMOTOR KUNCI']] = (pendaftar[x['PROMOTOR KUNCI']] || 0) + 1; }); } catch (e2) {}
  var urut = { 'Menunggu': 0, 'Aktif': 1, 'Nonaktif': 2, 'Ditolak': 3 };
  var list = mtrBaca_().map(function(x) {
    var o = mtrPublik_(x, true), k = 'mitra|' + x['ID'];
    o.saldo = saldo[k] || 0; o.pendaftar = pendaftar[k] || 0;
    return o;
  }).sort(function(a, b) { return (urut[a.status] || 9) - (urut[b.status] || 9) || String(b.waktu).localeCompare(String(a.waktu)); });
  return { mitra: list, linkDaftar: (typeof rlLinkWeb_ === 'function' ? rlLinkWeb_(false) : '') + '?mitra=daftar' };
}
// jenis: ktp | foto | ttd
function waStafMitraBerkas(token, id, jenis) {
  mtrPetugas_(token);
  if (!MTR.BERKAS[jenis]) throw new Error('Jenis berkas tidak dikenal.');
  return rfBerkasB64_(mtrCari_(id)[String(jenis).toUpperCase()]);
}
// aksi: setujui | tolak | nonaktif | aktifkan
function waStafMitraPutus(token, id, aksi, catatan) {
  var p = mtrPetugas_(token), x = mtrCari_(id), st = x['STATUS'];
  catatan = String(catatan || '').trim().slice(0, 300);
  var baru;
  if (aksi === 'setujui' || aksi === 'aktifkan') {
    if (aksi === 'setujui' && st !== 'Menunggu') throw new Error('Pendaftaran ini sudah ' + st + '.');
    if (aksi === 'aktifkan' && st !== 'Nonaktif') throw new Error('Hanya mitra nonaktif yang bisa diaktifkan lagi.');
    baru = 'Aktif';
  } else if (aksi === 'tolak') {
    if (st !== 'Menunggu') throw new Error('Pendaftaran ini sudah ' + st + '.');
    if (!catatan) throw new Error('Tulis alasan penolakan.');
    baru = 'Ditolak';
  } else if (aksi === 'nonaktif') {
    if (st !== 'Aktif') throw new Error('Hanya mitra aktif yang bisa dinonaktifkan.');
    baru = 'Nonaktif';
  } else throw new Error('Aksi tidak dikenal.');
  mtrUbah_(x._baris, { 'STATUS': baru, 'CATATAN': catatan, 'DIPROSES OLEH': p.nama, 'DIPROSES PADA': rfWaktu_() });
  if (baru === 'Aktif') mtrAktifkan_(x);
  try { catat_(p.peran, '-', p.nama, 'Mitra promotor: ' + aksi, x['ID'] + ' ' + x['NAMA'] + (catatan ? ' - ' + catatan : ''), 'OK'); } catch (e) {}
  return { sukses: true, status: baru };
}
// Kode & link referral pribadi + rekening pencairan (bila sudah diisi) + notifikasi.
function mtrAktifkan_(x) {
  var kunci = 'mitra|' + x['ID'];
  rlKodeUntuk_({ kunci: kunci, nama: x['NAMA'], peran: MTR.PERAN });
  try {
    if (x['NOMOR'] && !rfRekening_(kunci)) rfTambah_('PROMOTOR', { 'KUNCI': kunci, 'NAMA': x['NAMA'], 'PERAN': MTR.PERAN, 'METODE': /ovo|dana|gopay|shopee|linkaja/i.test(x['BANK']) ? 'E-Wallet' : 'Transfer Bank',
      'BANK': x['BANK'], 'NOMOR': x['NOMOR'], 'ATAS NAMA': x['ATAS NAMA'], 'HP': x['HP'], 'DIPERBARUI': rfWaktu_() });
  } catch (eR) {}
  try { rfNotif_(kunci, 'Akun mitra promotor aktif', 'Selamat bergabung. Bagikan link pendaftaran Anda dari menu Referral.'); } catch (eN) {}
}
// PIN baru dibuat sistem, ditampilkan sekali ke petugas untuk diteruskan ke mitra. Sesi lama mitra gugur.
function waStafMitraResetPin(token, id) {
  var p = mtrPetugas_(token), x = mtrCari_(id);
  if (x['STATUS'] === 'Ditolak') throw new Error('Pendaftaran ini ditolak.');
  var pin = buatOtp_();
  while (mtrPinSah_(pin)) pin = buatOtp_();
  var salt = Utilities.getUuid().replace(/-/g, '');
  mtrUbah_(x._baris, { 'SALT': salt, 'PIN': mtrHashPin_(salt, pin), 'SANDI AWAL': '' });
  try { CacheService.getScriptCache().remove('mtrgagal_' + x['HP']); CacheService.getScriptCache().remove('mtrgagal_' + mtrEmail_(x['EMAIL'])); } catch (e0) {}
  try { catat_(p.peran, '-', p.nama, 'Reset PIN mitra promotor', x['ID'] + ' ' + x['NAMA'], 'OK'); } catch (e) {}
  return { sukses: true, pin: pin, hp: x['HP'], nama: x['NAMA'] };
}
