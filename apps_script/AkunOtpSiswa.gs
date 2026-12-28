// ============================================================================
// AKUN SISWA DENGAN OTP EMAIL (v1.114.0)
// ----------------------------------------------------------------------------
// 1) Lupa PIN mandiri: di layar masuk siswa mengisi nama + tanggal lahir -> kode OTP 6 angka dikirim ke email
//    akun -> kode + PIN baru -> PIN langsung aktif (tanpa menunggu tutor). v1.114.1: pilihan kedua "verifikasi
//    tanggal lahir" (tanpa email), v1.114.2: HANYA saat kuota email harian habis; maks. 2x per siswa per 24 jam.
// 2) Email wajib: siswa yang belum punya email diminta menambahkan email (diverifikasi OTP). Masa tenggang
//    APO.HARI_TENGGANG hari sejak pertama kali terlihat (dicatat di kolom "Tenggat Email" tab Profil Akun),
//    setelah itu aplikasi mewajibkannya. Tidak diwajibkan saat kuota email harian hampir habis.
// Email akun = email profil (Profil Akun) atau kolom Email/No. HP tab Siswa (profilSiswaData_).
// Kode OTP: hanya hash yang disimpan (CacheService, 10 menit, maks. 5 salah), dibatasi per siswa & per jam.
// ============================================================================
var APO = {
  OTP_DETIK: 600, MAKS_SALAH: 5, MAKS_KIRIM_SISWA_JAM: 4, MAKS_KIRIM_GLOBAL_JAM: 60, MAKS_CARI_JAM: 10,
  SISA_KUOTA_MIN: 15, HARI_TENGGANG: 7, KOLOM_TENGGAT: 8, CK: 'apo_',
  MAKS_TGL_HARI: 2   // v1.114.1: reset PIN lewat verifikasi tanggal lahir (tanpa email), per siswa per 24 jam
};

function apoTgl_(t) {
  t = String(t || '').trim();
  var d = t.replace(/\D/g, '');
  if (/^\d{4}-\d{2}-\d{2}$/.test(t)) return t;
  if (d.length === 8) return d.slice(4) + '-' + d.slice(2, 4) + '-' + d.slice(0, 2);   // ddmmyyyy
  return '';
}
function apoEmail_(idRombel, nama) {
  var e = '';
  try { e = String(profilSiswaData_({ idRombel: idRombel, nama: nama }).email || '').trim().toLowerCase(); } catch (x) {}
  return emailValid_(e) ? e : '';
}
function apoKuotaCukup_() { try { return MailApp.getRemainingDailyQuota() >= APO.SISA_KUOTA_MIN; } catch (e) { return false; } }
function apoIdNama_(nama) { return normNama_(nama).replace(/[^a-z0-9]/g, '').slice(0, 40); }

// Kirim OTP & simpan sesinya. d: {jenis: 'pin'|'email', idRombel, nama, tgl?, email}
function apoKirim_(d, keperluan) {
  if (!apoKuotaCukup_()) return { sukses: false, kuotaHabis: true, bolehTgl: d.jenis === 'pin', pesan: d.jenis === 'pin' ? 'Pengiriman email hari ini sudah mencapai batas. Gunakan "Verifikasi tanggal lahir" di bawah, atau coba lagi besok.' : 'Pengiriman email hari ini sudah mencapai batas. Coba lagi besok atau hubungi tutor.' };
  if (bacaHitung_('apoglobal') >= APO.MAKS_KIRIM_GLOBAL_JAM) return { sukses: false, pesan: 'Terlalu banyak permintaan kode saat ini. Coba lagi beberapa saat lagi.' };
  if (hitung_('apokirim_' + d.jenis + '_' + apoIdNama_(d.nama), 3600) > APO.MAKS_KIRIM_SISWA_JAM) {
    return { sukses: false, pesan: 'Terlalu sering meminta kode. Coba lagi satu jam lagi.' };
  }
  var otp = buatOtp_(), sesi = Utilities.getUuid();
  try { kirimOtpEmail_(d.email, otp, d.nama, keperluan); } catch (e) { return { sukses: false, pesan: pesanEmailGagal_(e) }; }
  hitung_('apoglobal', 3600);
  CacheService.getScriptCache().put(APO.CK + sesi, JSON.stringify({ h: hashOtp_(sesi, otp), a: 0, d: d }), APO.OTP_DETIK);
  return { sukses: true, sesi: sesi, emailMasked: maskEmail_(d.email), menit: Math.round(APO.OTP_DETIK / 60) };
}
// Periksa OTP. Mengembalikan {d} bila cocok (sesi langsung dihapus), atau {pesan}.
function apoPeriksa_(sesi, kode, jenis) {
  var c = CacheService.getScriptCache(), k = APO.CK + String(sesi || ''), raw = sesi ? c.get(k) : null;
  if (!raw) return { pesan: 'Kode sudah kedaluwarsa. Minta kode baru.' };
  var o = JSON.parse(raw);
  if (!o.d || o.d.jenis !== jenis) return { pesan: 'Kode tidak berlaku untuk permintaan ini. Minta kode baru.' };
  if (o.t) { c.remove(k); return { d: o.d, t: true }; }   // sesi verifikasi tanggal lahir: tanpa kode
  if (o.a >= APO.MAKS_SALAH) { c.remove(k); return { pesan: 'Terlalu banyak kode salah. Minta kode baru.' }; }
  if (hashOtp_(sesi, String(kode || '').replace(/\D/g, '')) !== o.h) {
    o.a++;
    c.put(k, JSON.stringify(o), APO.OTP_DETIK);
    var sisa = APO.MAKS_SALAH - o.a;
    return { pesan: sisa > 0 ? 'Kode salah. Sisa ' + sisa + ' kali percobaan.' : 'Terlalu banyak kode salah. Minta kode baru.' };
  }
  c.remove(k);
  return { d: o.d };
}

// Siswa aktif dengan nama + tanggal lahir persis: {idRombel, nama, tgl} atau null.
function apoCariSiswa_(nama, tgl) {
  var v = getSheetData(CONFIG.SHEETS.SISWA), nn = normNama_(nama);
  for (var i = 1; i < v.length; i++) {
    if (normNama_(v[i][1]) !== nn || formatTanggalUntukBanding_(v[i][2]) !== tgl) continue;
    var rb = String(v[i][0] || '').trim(), nm = String(v[i][1] || '').trim();
    if (rb && siswaTerdaftar_(nm, rb)) return { idRombel: rb, nama: nm, tgl: tgl };
  }
  return null;
}

// ---------- lupa PIN (tanpa sesi; dipanggil dari layar masuk) ----------
// metode: 'email' (bawaan, kode OTP ke email) | 'tgl' (v1.114.1: cukup nama + tanggal lahir cocok; antisipasi
// kuota email habis / akun tanpa email). Keamanan 'tgl' setara masuk pertama dengan tanggal lahir, dibatasi
// APO.MAKS_TGL_HARI kali per siswa per 24 jam dan dicatat di Log.
function waSiswaLupaPinKirim(nama, tglLahir, metode) {
  var lewatTgl = String(metode || '') === 'tgl';
  nama = String(nama || '').replace(/\s+/g, ' ').trim();
  var tgl = apoTgl_(tglLahir);
  if (!nama || !tgl) return { sukses: false, pesan: 'Isi nama lengkap dan tanggal lahir (ddmmyyyy).' };
  if (hitung_('apocari_' + apoIdNama_(nama), 3600) > APO.MAKS_CARI_JAM) return { sukses: false, pesan: 'Terlalu banyak percobaan. Coba lagi satu jam lagi.' };
  var s = apoCariSiswa_(nama, tgl);
  if (!s) return { sukses: false, pesan: 'Nama dan tanggal lahir tidak cocok dengan data siswa aktif. Periksa ejaan nama sesuai data sekolah.' };
  var r = pinPeta_()[pinKunci_(s.nama, tgl)];
  if (!r || r.status !== 'Aktif' || !r.hash) {
    return { sukses: false, pesan: 'Akun ini belum punya PIN aktif. Masuk dengan tanggal lahir 8 angka (ddmmyyyy), lalu buat PIN.' };
  }
  if (lewatTgl) {
    // v1.114.2: hanya saat kuota email harian habis (selain itu wajib OTP email)
    if (apoKuotaCukup_()) {
      return { sukses: false, bolehTgl: false, pesan: 'Verifikasi tanggal lahir hanya tersedia saat pengiriman email sedang penuh. Gunakan "Kirim kode ke email".' };
    }
    if (hitung_('apotgl_' + apoIdNama_(s.nama) + '_' + tgl, 86400) > APO.MAKS_TGL_HARI) {
      return { sukses: false, pesan: 'Reset PIN lewat tanggal lahir sudah ' + APO.MAKS_TGL_HARI + ' kali hari ini. Coba lagi besok, gunakan email, atau minta tutor me-reset PIN.' };
    }
    var sesiT = Utilities.getUuid();
    CacheService.getScriptCache().put(APO.CK + sesiT, JSON.stringify({ t: 1, a: 0, d: { jenis: 'pin', idRombel: s.idRombel, nama: s.nama, tgl: tgl, email: '' } }), APO.OTP_DETIK);
    try { catat_('Siswa', s.idRombel, s.nama, 'Lupa PIN - verifikasi tanggal lahir', 'cocok', 'OK'); } catch (eT) {}
    return { sukses: true, sesi: sesiT, metode: 'tgl', menit: Math.round(APO.OTP_DETIK / 60) };
  }
  var email = apoEmail_(s.idRombel, s.nama);
  if (!email) {
    var habis = !apoKuotaCukup_();
    return { sukses: false, tanpaEmail: true, bolehTgl: habis, kuotaHabis: habis, pesan: habis
      ? 'Akun ini belum punya email dan pengiriman email hari ini sedang penuh. Gunakan "Verifikasi tanggal lahir" di bawah, atau minta tutor/admin me-reset PIN.'
      : 'Akun ini belum punya email, jadi PIN tidak bisa di-reset sendiri. Minta tutor atau admin me-reset PIN Anda, lalu tambahkan email setelah masuk.' };
  }
  var h = apoKirim_({ jenis: 'pin', idRombel: s.idRombel, nama: s.nama, tgl: tgl, email: email },
    'Ada permintaan reset PIN untuk akun Belajar Mandiri Anda. Masukkan kode berikut di aplikasi untuk membuat PIN baru.');
  try { catat_('Siswa', s.idRombel, s.nama, 'Lupa PIN - kode dikirim', h.sukses ? maskEmail_(email) : h.pesan, h.sukses ? 'OK' : 'GAGAL'); } catch (e) {}
  return h;
}
function waSiswaLupaPinSimpan(sesi, kode, pin) {
  var c = apoPeriksa_(sesi, kode, 'pin');
  if (!c.d) return { sukses: false, pesan: c.pesan };
  var d = c.d;
  pin = String(pin || '').trim();
  var lemah = pinLemah_(pin, d.tgl);
  if (lemah) {
    // kode sudah dipakai untuk memeriksa; kembalikan sesi agar siswa cukup memilih PIN lain
    CacheService.getScriptCache().put(APO.CK + sesi, JSON.stringify(c.t ? { t: 1, a: 0, d: d } : { h: hashOtp_(sesi, String(kode || '').replace(/\D/g, '')), a: 0, d: d }), APO.OTP_DETIK);
    return { sukses: false, pinLemah: true, pesan: lemah };
  }
  if (!apoCariSiswa_(d.nama, d.tgl)) return { sukses: false, pesan: 'Data siswa tidak ditemukan. Hubungi tutor.' };
  var garam = Utilities.getUuid();
  pinTulis_(pinKunci_(d.nama, d.tgl), { nama: d.nama, idRombel: d.idRombel, tgl: d.tgl, hash: pinHash_(pin, garam), garam: garam, status: 'Aktif' });
  CacheService.getScriptCache().remove(pinKunciGagal_(d.nama));
  try { catat_('Siswa', d.idRombel, d.nama, c.t ? 'Reset PIN mandiri (tanggal lahir)' : 'Reset PIN mandiri (OTP email)', c.t ? '-' : maskEmail_(d.email), 'OK'); } catch (e) {}
  return { sukses: true, nama: d.nama, pesan: 'PIN baru tersimpan. Masuk dengan nama dan PIN baru Anda.' };
}

// ---------- email wajib (dengan sesi siswa) ----------
function apoTenggat_(s, catat) {
  var sh = profilSheet_(), kunci = profilKunciSiswa_(s), ada = profilCari_(kunci), hari = absHariIni_();
  if (sh.getRange(1, APO.KOLOM_TENGGAT).getValue() === '') sh.getRange(1, APO.KOLOM_TENGGAT).setValue('Tenggat Email').setFontWeight('bold');
  var t = ada ? String(sh.getRange(ada.baris, APO.KOLOM_TENGGAT).getDisplayValue() || '').trim() : '';
  if (t || !catat) return t;
  t = pinTambahHari_(hari, APO.HARI_TENGGANG);
  if (ada) sh.getRange(ada.baris, APO.KOLOM_TENGGAT).setNumberFormat('@').setValue(t);
  else {
    sh.appendRow([kunci, 'Siswa', s.nama, '', '', '', waktuSekarang_(), t]);
    sh.getRange(sh.getLastRow(), APO.KOLOM_TENGGAT).setNumberFormat('@').setValue(t);
  }
  return t;
}
// {ada, emailMasked, perlu, wajib, sisaHari, tenggat}
function waSiswaEmailStatus(token) {
  var s = siswaDariSesi_(token), email = apoEmail_(s.idRombel, s.nama);
  if (email) return { ada: true, emailMasked: maskEmail_(email), perlu: false, wajib: false };
  var kuota = apoKuotaCukup_(), tenggat = apoTenggat_(s, true), sisa = pinSelisihHari_(absHariIni_(), tenggat);
  return { ada: false, perlu: true, wajib: kuota && sisa < 0, sisaHari: Math.max(0, sisa), tenggat: tenggat, kuotaHabis: !kuota };
}
function waSiswaEmailKirim(token, email) {
  var s = siswaDariSesi_(token);
  email = String(email || '').trim().toLowerCase();
  if (!emailValid_(email)) return { sukses: false, pesan: 'Alamat email belum benar. Contoh: nama@gmail.com' };
  if (eutPemilik_(email, { jenis: 'siswa', nama: s.nama, tgl: profilSiswaData_(s).tanggalLahir })) return { sukses: false, pesan: EUT.PESAN };   // v1.193.0
  var h = apoKirim_({ jenis: 'email', idRombel: s.idRombel, nama: s.nama, email: email },
    'Anda menambahkan email ini ke akun Belajar Mandiri. Masukkan kode berikut di aplikasi untuk memastikan email ini milik Anda. Email ini dipakai bila Anda lupa PIN.');
  try { catat_('Siswa', s.idRombel, s.nama, 'Tambah email - kode dikirim', h.sukses ? maskEmail_(email) : h.pesan, h.sukses ? 'OK' : 'GAGAL'); } catch (e) {}
  return h;
}
function waSiswaEmailVerifikasi(token, sesi, kode) {
  var s = siswaDariSesi_(token), c = apoPeriksa_(sesi, kode, 'email');
  if (!c.d) return { sukses: false, pesan: c.pesan };
  if (String(c.d.idRombel) !== String(s.idRombel) || normNama_(c.d.nama) !== normNama_(s.nama)) return { sukses: false, pesan: 'Kode ini untuk akun lain.' };
  if (eutPemilik_(c.d.email, { jenis: 'siswa', nama: s.nama, tgl: profilSiswaData_(s).tanggalLahir })) return { sukses: false, pesan: EUT.PESAN };   // v1.193.0: dipakai orang lain sejak kode dikirim
  var lama = profilSiswaData_(s), kunci = profilKunciSiswa_(s), ada = profilCari_(kunci);
  profilTulis_(kunci, 'Siswa', s.nama, { email: c.d.email, hp: lama.hp || '', foto: null });
  // kolom Email/No. HP tab Siswa diisi bila masih kosong (nomor HP yang sudah ada tetap tersimpan di profil)
  try {
    var sh = getSheet(CONFIG.SHEETS.SISWA);
    profilBarisSiswa_(s).forEach(function(x) { if (!sTeks_(x.r[4]).trim()) sh.getRange(x.baris, 5).setNumberFormat('@').setValue(c.d.email); });
  } catch (eS) {}
  if (typeof brsKotor_ === 'function') brsKotor_(s.idRombel, s.nama, true);   // profil di Supabase disalin ulang
  try { catat_('Siswa', s.idRombel, s.nama, 'Email terverifikasi', maskEmail_(c.d.email), 'OK'); } catch (e) {}
  return { sukses: true, ada: true, emailMasked: maskEmail_(c.d.email), perlu: false, wajib: false, baru: !ada };
}
