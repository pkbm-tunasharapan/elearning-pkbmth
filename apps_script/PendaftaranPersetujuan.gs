// ============================================================================
// v1.123.0: PENDAFTARAN MANDIRI SISWA BARU PERLU PERSETUJUAN ADMIN / KEPALA SEKOLAH
// Latar: siswa yang sudah didaftarkan lewat link referral lalu mendaftar sendiri (daftar mandiri) mendapat data ganda
//   (WB Aktif dari daftar mandiri + WB Calon dari persetujuan referral).
// Alur baru (hanya untuk siswa BARU = tidak cocok dengan Data Induk; siswa lama yang tersambung lewat NISN/NIK/Data Induk
// tetap langsung aktif seperti sebelumnya):
//   1. OTP benar -> baris di tab PENDAFTARAN MANDIRI (status Menunggu). Belum ada baris di tab Siswa / Data Induk.
//      Email ke pendaftar: menunggu persetujuan. Notifikasi ke Admin & Kepala Sekolah (daftar_mandiri).
//   2. Masuk aplikasi selama menunggu / ditolak -> hanya pemberitahuan "Status akun Anda belum aktif ...".
//   3. Admin / KS menyetujui -> baris tab Siswa + Data Induk (Aktif) seperti daftar mandiri lama, email berisi kode akses.
//      Menolak -> email berisi alasan. Layar persetujuan menampilkan kemungkinan data ganda (Data Induk & referral).
// ============================================================================
var PDM = {
  TAB: 'PENDAFTARAN MANDIRI',
  HDR: ['ID', 'WAKTU', 'NAMA', 'TANGGAL LAHIR', 'EMAIL', 'ID ROMBEL', 'NAMA ROMBEL', 'NISN', 'STATUS', 'DIPUTUS OLEH', 'DIPUTUS PADA', 'CATATAN', 'ID WB'],
  PESAN_MENUNGGU: 'Status akun Anda belum aktif. Silakan cek email Anda untuk membaca status pendaftaran Anda.'
};

function pdmTab_() {
  // Rancangan 04: data di Supabase (lembar tiruan, IndukDua.gs). Pembaca & penulis di bawah tidak berubah.
  var tiruan = typeof in2LembarUntuk_ === 'function' ? in2LembarUntuk_(PDM.TAB) : null;
  if (tiruan) return tiruan;
  var ss = SpreadsheetApp.getActiveSpreadsheet(), sh = ss.getSheetByName(PDM.TAB);
  if (!sh) {
    sh = ss.insertSheet(PDM.TAB);
    sh.getRange(1, 1, 1, PDM.HDR.length).setValues([PDM.HDR]).setFontWeight('bold');
    sh.setFrozenRows(1);
    sh.getRange(2, 1, 999, PDM.HDR.length).setNumberFormat('@');
  }
  return sh;
}
function pdmBaca_() {
  var sh = pdmTab_(), n = sh.getLastRow() - 1, out = [];
  if (n < 1) return out;
  sh.getRange(2, 1, n, PDM.HDR.length).getValues().forEach(function(r, i) {
    if (!sTeks_(r[0]).trim()) return;
    var o = { _baris: i + 2 };
    PDM.HDR.forEach(function(h, j) { o[h] = r[j] instanceof Date ? Utilities.formatDate(r[j], Session.getScriptTimeZone(), h === 'TANGGAL LAHIR' ? 'yyyy-MM-dd' : 'yyyy-MM-dd HH:mm') : sTeks_(r[j]).trim(); });
    out.push(o);
  });
  return out;
}
function pdmUbah_(baris, o) {
  var sh = pdmTab_();
  Object.keys(o).forEach(function(h) { var j = PDM.HDR.indexOf(h); if (j >= 0) sh.getRange(baris, j + 1).setNumberFormat('@').setValue(o[h]); });
}
// Pendaftaran terakhir (bukan Disetujui) dengan nama + tanggal lahir sama.
function pdmCari_(nama, tgl) {
  var nn = normNama_(nama), hasil = null;
  pdmBaca_().forEach(function(x) { if (normNama_(x['NAMA']) === nn && x['TANGGAL LAHIR'] === tgl) hasil = x; });
  return hasil && hasil['STATUS'] !== 'Disetujui' ? hasil : null;
}
function pdmEmail_(email, nama, judul, isi) {
  try {
    if (!email || MailApp.getRemainingDailyQuota() < 1) return false;
    MailApp.sendEmail({ to: email, subject: judul + ' - Belajar Mandiri PKBM Tunas Harapan', name: 'PKBM Tunas Harapan',
      body: 'Halo, ' + (nama || 'Calon siswa') + '\n\n' + isi + '\n\n--\nPKBM Tunas Harapan - Belajar Mandiri\nEmail ini dikirim otomatis, mohon tidak membalas.' });
    return true;
  } catch (e) { return false; }
}

// Dari waDaftarVerifikasi (OTP benar, siswa baru): catat sebagai menunggu persetujuan.
function pdmAjukan_(d) {
  var ada = pdmCari_(d.nama, d.tgl);
  if (ada && ada['STATUS'] === 'Menunggu') return { sukses: true, menunggu: true, nama: ada['NAMA'], namaRombel: ada['NAMA ROMBEL'], kataSandi: kataSandiDariTanggal_(d.tgl),
    emailMasked: maskEmail_(ada['EMAIL']), pesan: 'Pendaftaran Anda sudah kami terima sebelumnya dan sedang menunggu persetujuan.' };
  var id = 'PDM-' + Utilities.formatDate(new Date(), Session.getScriptTimeZone(), 'yyMMdd') + '-' + Utilities.getUuid().slice(0, 5).toUpperCase();
  var namaRombel = getNamaRombel_(d.idRombel);
  var sh = pdmTab_(), b = sh.getLastRow() + 1;
  sh.getRange(b, 1, 1, PDM.HDR.length).setNumberFormat('@').setValues([[id, waktuSekarang_(), d.nama, d.tgl, d.email, d.idRombel, namaRombel, d.nisn || '', 'Menunggu', '', '', '', '']]);
  pdmEmail_(d.email, d.nama, 'Pendaftaran diterima, menunggu persetujuan',
    'Pendaftaran Anda di kelas ' + namaRombel + ' sudah kami terima dan sedang menunggu persetujuan Admin / Kepala Sekolah.\n' +
    'Hasilnya akan kami kirim ke email ini. Selama belum disetujui, akun Anda belum aktif.\n\n' +
    'Setelah disetujui, masuk aplikasi dengan nama lengkap dan kata sandi ' + kataSandiDariTanggal_(d.tgl) + '.');
  try { npKirim_('daftar_mandiri', { judul: 'Pendaftaran mandiri menunggu persetujuan: ' + d.nama, isi: 'Kelas ' + namaRombel + ' · lahir ' + d.tgl + '. Periksa kemungkinan data ganda sebelum menyetujui.',
    aksi: 'daftar_mandiri', ref: 'pdm|' + id }); } catch (eN) {}
  catat_('Calon siswa', d.idRombel, d.nama, 'Daftar - menunggu persetujuan', id + ' · email ' + maskEmail_(d.email), 'OK');
  return { sukses: true, menunggu: true, nama: d.nama, namaRombel: namaRombel, kataSandi: kataSandiDariTanggal_(d.tgl), emailMasked: maskEmail_(d.email),
    pesan: 'Pendaftaran terkirim dan menunggu persetujuan Admin / Kepala Sekolah. Hasilnya akan dikirim ke email Anda.' };
}

// Dari waLogin bila nama + tanggal lahir tidak ada di tab Siswa: pendaftaran yang belum aktif -> pesan khusus.
function pdmStatusLogin_(nama, tgl) {
  var x = pdmCari_(nama, tgl);
  if (!x) return null;
  if (x['STATUS'] === 'Ditolak') return { sukses: false, menunggu: true, ditolak: true, pesan: 'Pendaftaran Anda tidak disetujui' + (x['CATATAN'] ? ': ' + x['CATATAN'] : '') + '. Silakan cek email Anda.' };
  return { sukses: false, menunggu: true, pesan: PDM.PESAN_MENUNGGU };
}

// ---------------- petugas ----------------
function pdmPetugas_(token) {
  var p = stafDariToken_(token), q = absPeran_(p);
  if (!(q.admin || q.ks || q.sa)) throw new Error('Persetujuan pendaftaran mandiri hanya untuk Admin atau Kepala Sekolah.');
  return p;
}
// q: {status: 'Menunggu' (bawaan) | 'semua'}
function waStafDaftarMandiri(token, q) { pdmPetugas_(token); return pdmDaftarData_(q); }
// Tahap 5: dipakai juga oleh salinan Supabase.
function pdmDaftarData_(q) {
  q = q || {};
  var semua = q.status === 'semua';
  var rows = pdmBaca_().filter(function(x) { return semua || x['STATUS'] === 'Menunggu'; }).reverse().slice(0, 200);
  var ref = [];
  try { ref = rfBaca_('DAFTAR'); } catch (eR) {}
  var data = rows.map(function(x) {
    var o = { id: x['ID'], waktu: x['WAKTU'], nama: x['NAMA'], tanggalLahir: x['TANGGAL LAHIR'], email: x['EMAIL'], idRombel: x['ID ROMBEL'], namaRombel: x['NAMA ROMBEL'],
      status: x['STATUS'], diputusOleh: x['DIPUTUS OLEH'], diputusPada: x['DIPUTUS PADA'], catatan: x['CATATAN'], mirip: [] };
    if (x['STATUS'] !== 'Menunggu') return o;
    try {
      idsMiripInduk_(x['NAMA'], x['TANGGAL LAHIR']).forEach(function(w) {
        o.mirip.push({ sumber: 'Data Induk', id: w.id, nama: w.nama, ket: (w.status || '-') + (w.namaRombel ? ' · ' + w.namaRombel : ' · belum ada rombel') });
      });
    } catch (eI) {}
    var nn = normNama_(x['NAMA']), em = String(x['EMAIL'] || '').toLowerCase();
    ref.forEach(function(r) {
      if (r['TAHAP'] === 'Ditolak') return;
      var d = {};
      try { d = JSON.parse(r['DATA'] || '{}'); } catch (eJ) {}
      var cocok = (em && String(r['EMAIL'] || d.email || '').toLowerCase() === em) || (normNama_(r['NAMA']) === nn && String(d.tanggalLahir || '') === x['TANGGAL LAHIR']);
      if (cocok) o.mirip.push({ sumber: 'Referral', id: r['ID'], nama: r['NAMA'], ket: (r['TAHAP'] || r['STATUS BAYAR'] || '-') + ' · ' + (r['PROGRAM'] || '') + ' · promotor ' + r['PROMOTOR NAMA'] });
    });
    return o;
  });
  var rombel = [];
  getSheetData(CONFIG.SHEETS.ROMBEL).forEach(function(r, i) {
    if (i === 0 || !String(r[0]).trim() || sTeks_(r[3]).trim() !== 'Aktif') return;
    rombel.push({ idRombel: sTeks_(r[0]).trim(), nama: sTeks_(r[1]).trim() });
  });
  return { data: data, rombel: rombel, tulisSb: true };   // v1.157.0: tulisSb = antrean pdm_putus sudah dikenal Apps Script
}
// d: {setuju: bool, catatan, idRombel (opsional: pindahkan ke kelas lain)}
function waStafDaftarMandiriPutus(token, id, d) { return pdmPutusInti_(pdmPetugas_(token), id, d); }
// Inti putusan (dipakai juga antrean Supabase pdm_putus). d.antrean: sudah diputus -> selesai tanpa galat.
function pdmPutusInti_(p, id, d) {
  d = d || {};
  var catatan = String(d.catatan || '').trim().slice(0, 300);
  var kunci = LockService.getScriptLock();
  kunci.waitLock(25000);
  var x, kodeAkses = '', barisBaru = 0, idRombel = '';
  try {
    in2KunciMulai_();   // Rancangan 04: baca segar; tulisan referral/pendaftaran (dan keuangan) tersimpan sebelum kunci dilepas
    x = pdmBaca_().filter(function(y) { return y['ID'] === String(id); })[0];
    if (!x) throw new Error('Pendaftaran tidak ditemukan.');
    if (x['STATUS'] !== 'Menunggu') { if (d.antrean) return { sukses: true, sudah: true }; throw new Error('Pendaftaran ini sudah ' + x['STATUS'] + '.'); }
    if (!d.setuju) {
      if (catatan.length < 5) throw new Error('Tulis alasan penolakan (minimal 5 huruf).');
      pdmUbah_(x._baris, { 'STATUS': 'Ditolak', 'DIPUTUS OLEH': p.nama, 'DIPUTUS PADA': waktuSekarang_(), 'CATATAN': catatan });
    } else {
      idRombel = String(d.idRombel || x['ID ROMBEL']).trim();
      var adaR = getSheetData(CONFIG.SHEETS.ROMBEL).some(function(r, i) { return i > 0 && sTeks_(r[0]).trim() === idRombel; });
      if (!idRombel || !adaR) throw new Error('Kelas tidak ditemukan.');
      var adaV = cariSiswa_(x['NAMA'], x['TANGGAL LAHIR']);
      if (adaV && adaV.email) throw new Error('Nama dan tanggal lahir ini sudah punya akun siswa (' + getNamaRombel_(adaV.idRombel) + '). Tolak pendaftaran ini sebagai data ganda.');
      kodeAkses = buatKodeAkses_(CONFIG.PANJANG_KODE_AKSES);
      var sheet = getSheet(CONFIG.SHEETS.SISWA);
      var b = adaV ? adaV.baris : sheet.getLastRow() + 1;
      if (adaV) {
        sheet.getRange(b, 4, 1, 3).setNumberFormat('@').setValues([[kodeAkses, x['EMAIL'], waktuSekarang_()]]);
        idRombel = adaV.idRombel;
      } else {
        sheet.getRange(b, 1, 1, 7).setNumberFormat('@').setValues([[idRombel, x['NAMA'], x['TANGGAL LAHIR'], kodeAkses, x['EMAIL'], waktuSekarang_(), x['NISN'] || '']]);
        barisBaru = b;
      }
      pdmUbah_(x._baris, { 'STATUS': 'Disetujui', 'DIPUTUS OLEH': p.nama, 'DIPUTUS PADA': waktuSekarang_(), 'CATATAN': catatan, 'ID ROMBEL': idRombel, 'NAMA ROMBEL': getNamaRombel_(idRombel) });
    }
  } catch (eKunci) { in2KunciGagal_(); throw eKunci; } finally { try { in2KunciSelesai_(); } finally { kunci.releaseLock(); } }
  if (!d.setuju) {
    pdmEmail_(x['EMAIL'], x['NAMA'], 'Pendaftaran tidak disetujui', 'Mohon maaf, pendaftaran Anda tidak disetujui.\nAlasan: ' + catatan + '\n\nSilakan hubungi admin sekolah bila ada pertanyaan.');
    catat_(p.peran, x['ID ROMBEL'], p.nama, 'Tolak pendaftaran mandiri', x['ID'] + ' ' + x['NAMA'] + ': ' + catatan, 'OK');
    return { sukses: true };
  }
  if (barisBaru && typeof sswDaftarKeInduk_ === 'function') { try { SpreadsheetApp.flush(); } catch (eF) {} sswDaftarKeInduk_(barisBaru); }
  try { var nsD = {}; nsD[normNama_(x['NAMA'])] = true; aktCalonJadiSiswa_(nsD); } catch (eA) {}
  pdmEmail_(x['EMAIL'], x['NAMA'], 'Pendaftaran disetujui, akun Anda aktif',
    'Selamat, pendaftaran Anda di kelas ' + getNamaRombel_(idRombel) + ' telah disetujui dan akun Anda sudah aktif.\n\n' +
    'Masuk aplikasi dengan:\n  Nama: ' + x['NAMA'] + '\n  Kata sandi: ' + kataSandiDariTanggal_(x['TANGGAL LAHIR']) + '\n\n' +
    'Kode Akses Anda (diminta saat mengirim jawaban, diskusi, dan ujian): ' + kodeAkses + '\nSimpan kode ini dan jangan berikan kepada siapa pun.');
  catat_(p.peran, idRombel, p.nama, 'Setujui pendaftaran mandiri', x['ID'] + ' ' + x['NAMA'] + ' -> ' + getNamaRombel_(idRombel), 'OK');
  return { sukses: true };
}
