// ============================================================
// LOG AKTIVITAS PER ORANG
// ------------------------------------------------------------
// Satu tab "Log Aktivitas" mencatat apa yang dilakukan tiap orang (siswa, tutor,
// admin): masuk/keluar, mendaftar, OTP, mengirim jawaban, ujian, perubahan data.
// Admin melihat riwayat satu orang lewat dashboard (tab Log Aktivitas), jadi
// tiap orang punya jejak sendiri yang terpisah dari orang lain.
//
// catat_() tidak pernah melempar galat: kegagalan mencatat tidak boleh
// menggagalkan login, ujian, atau pengiriman jawaban siswa. Tidak memakai
// LockService (appendRow sudah aman dipakai bersamaan) supaya tidak bentrok
// dengan kunci yang sedang dipegang fungsi pemanggil.
// ============================================================

var AKTIVITAS = {
  SHEET: 'Log Aktivitas',
  HEADERS: ['Waktu', 'Peran', 'ID/Kelas', 'Nama', 'Aksi', 'Detail', 'Hasil'],
  BATAS_BACA: 20000,
  BATAS_TAMPIL: 200
};

function pastikanSheetAktivitas_() {
  var ss = SpreadsheetApp.getActiveSpreadsheet();
  var sh = ss.getSheetByName(AKTIVITAS.SHEET);
  if (!sh) {
    sh = ss.insertSheet(AKTIVITAS.SHEET);
    sh.getRange(1, 1, 1, AKTIVITAS.HEADERS.length).setValues([AKTIVITAS.HEADERS]).setFontWeight('bold');
    sh.setFrozenRows(1);
  }
  return sh;
}

// Nilai sel log sebagai teks apa adanya: awalan ' (tidak ikut tersimpan) mencegah Sheets mengubahnya menjadi tanggal,
// angka, atau rumus.
function aktTeks_(x) {
  var s = String(x === null || x === undefined ? '' : x);
  return s ? "'" + s : s;
}

function potongTeks_(t, maks) {
  t = String(t === null || t === undefined ? '' : t);
  return t.length > maks ? t.slice(0, maks - 1) + '…' : t;
}

// peran: 'Siswa' | 'Tutor' | 'Admin' | 'Staf' ; hasil: 'OK' | 'GAGAL'
function catat_(peran, idKelas, nama, aksi, detail, hasil) {
  if (globalThis.__INTIP) return;   // v1.81.0: mode Lihat sebagai tidak meninggalkan jejak
  try {
    var waktu = Utilities.formatDate(new Date(), Session.getScriptTimeZone(), 'yyyy-MM-dd HH:mm:ss');
    // v1.88.7: satu panggilan appendRow (sebelumnya 3: getLastRow + setNumberFormat + setValues). appendRow atomik, jadi
    // dua tindakan pada saat yang sama tidak lagi menulis ke baris yang sama (dulu satu baris log bisa tertimpa).
    // Awalan ' membuat nilai tersimpan apa adanya sebagai teks (dulu lewat format '@'), termasuk isian yang diawali "=".
    // v1.171.0: ke Supabase (lg_aktivitas) lewat penampung; gagal kirim -> tab lama (LogSupabase.gs)
    lgTambah_('a', [
      waktu, potongTeks_(peran, 20), potongTeks_(idKelas, 40), potongTeks_(nama, 80),
      potongTeks_(aksi, 60), potongTeks_(detail, 300), hasil === 'GAGAL' ? 'GAGAL' : 'OK'
    ].map(function(v) { return String(v === null || v === undefined ? '' : v); }));
  } catch (e) {
    // sengaja diabaikan
  }
}

function kunciOrang_(peran, nama) {
  return String(peran) + '|' + normNama_(nama);
}

// Mengembalikan daftar orang (dari log) dan riwayat satu orang (kunci = "Peran|nama").
// kunci kosong -> riwayat terbaru dari semua orang.
// v1.74.1: daftar orang dikelompokkan per NAMA (bukan peran + nama). Satu orang yang tercatat dengan beberapa
// peran (mis. Front Office, Siswa, Staf saat login gagal, Sistem untuk proses otomatis) tampil sekali, dengan semua
// perannya. Kunci = 'N|<nama dinormalkan>'; kunci lama 'Peran|nama' tetap dikenali (dicocokkan lewat namanya).
function waAdminLog(token, kunci) {
  wajibAdmin_(token);
  try { aktRapikanCalonSekali_(); } catch (eR) {}
  // v1.171.0: dari Supabase (orang = 20.000 catatan terakhir, riwayat = 200 terbaru)
  var pilih = aktNamaKunci_(kunci);
  var riwayat = (lgRpc_('lg_aktivitas_cari', { p: { nama_norm: pilih, batas: AKTIVITAS.BATAS_TAMPIL } }) || []).map(function(r) {
    return { waktu: r[0], peran: r[1], kelas: r[2], nama: r[3], aksi: r[4], detail: r[5], hasil: r[6] };
  });
  var daftar = (lgRpc_('lg_aktivitas_orang', {}) || []).map(function(o) {
    var ph = o.peranHit || {};
    o.peran = Object.keys(ph).sort(function(a, b) { return ph[b] - ph[a]; }).join(' · ');
    delete o.peranHit;
    return o;
  });
  daftar.sort(function(a, b) { return a.nama.localeCompare(b.nama); });
  return { orang: daftar, riwayat: riwayat, dibatasi: false };
}
// Nama (dinormalkan) dari kunci pilihan: 'N|nama' (baru) atau 'Peran|nama' (lama). '' = semua orang.
function aktNamaKunci_(kunci) {
  var s = String(kunci || '');
  if (!s) return '';
  var i = s.indexOf('|');
  return normNama_(i >= 0 ? s.slice(i + 1) : s);
}

// v1.74.1: catatan pendaftaran berlabel "Calon siswa" milik siswa yang sudah aktif -> "Siswa".
// namaSet: {namaDinormalkan: true}. Hanya kolom Peran yang diubah. Mengembalikan jumlah baris yang diubah.
function aktCalonJadiSiswa_(namaSet) {
  if (!namaSet || !Object.keys(namaSet).length) return 0;
  return Number(lgRpc_('lg_aktivitas_peran_ubah', { p_nama_norm: Object.keys(namaSet), p_dari: 'Calon siswa', p_ke: 'Siswa' })) || 0;   // v1.171.0
}
// Sekali jalan untuk catatan lama: siswa yang sudah punya akun (kode akses terisi di tab Siswa).
function aktRapikanCalonSekali_() {
  var sp = PropertiesService.getScriptProperties();
  if (sp.getProperty('AKT_CALON_RAPI') === '1') return 0;
  var aktif = {};
  getSheetData(CONFIG.SHEETS.SISWA).forEach(function(r, i) {
    if (i > 0 && sTeks_(r[1]).trim() && sTeks_(r[3]).trim()) aktif[normNama_(r[1])] = true;
  });
  var n = aktCalonJadiSiswa_(aktif);
  sp.setProperty('AKT_CALON_RAPI', '1');
  catat_('Sistem', '', 'Sistem', 'Rapikan log aktivitas', n + ' catatan "Calon siswa" milik siswa aktif diubah menjadi "Siswa"', 'OK');
  return n;
}
