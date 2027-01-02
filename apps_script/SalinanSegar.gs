// ============================================================================
// v1.200.0: SALINAN SELALU MENGIKUTI PERUBAHAN
// Aplikasi membaca banyak layar dari salinan di Supabase. Penanda "basi" dipasang dari TEMPAT MENULIS (wbuKirimOp_, in2KirimOp_,
// brsKotor_), bukan dari daftar nama fungsi, supaya jalur apa pun (simpan, impor, gabung, webhook bayar, antrean) langsung terbaca.
// salSesudah_ dipanggil sekali di akhir permintaan (doPost) dan di akhir putaran antrean: semua tanda dikirim dalam satu RPC.
// Data yang masih ditulis langsung ke Spreadsheet (materi, mapel & rombel e-learning, jadwal) dikenali dari nama fungsi simpannya.
// Tabel yang ditulis siswa terus-menerus saat ujian (Percobaan, Hasil, Akses, Pelanggaran) sengaja tidak ada di daftar umum:
// status ujian punya salinan & penanda sendiri (uj_*), dan siswa yang bersangkutan ditandai lewat brsKotor_.
// ============================================================================
var SAL = {
  ITS: ['wb', 'bio', 'tutor', 'rombel', 'mapel', 'enroll', 'ruang', 'unit', 'program', 'pengaturan', 'pdm'],
  NSB: ['wb', 'tutor', 'rombel', 'mapel', 'enroll', 'knk', 'nil', 'nu', 'ndis', 'rr'],
  // sesi, profil & login siswa (nama, rombel, daftar mapel + tutor)
  // 'materi' = tab Materi/Soal di Spreadsheet, ditulis dari antrean km_tulis
  SESI: ['wb', 'bio', 'rombel', 'mapel', 'enroll', 'sis', 'snon'],
  // isi beranda siswa
  SISWA: ['pengaturan', 'unit', 'nil', 'nu', 'ndis', 'rr', 'pwb', 'sbl', 'tag', 'ker', 'trx', 'dis', 'bs', 'ujj', 'uja', 'muj', 'slu', 'jun', 'knk', 'materi'],
  // tabel yang berlaku untuk banyak siswa: bila siswanya tidak bisa dikenali dari ID, semua beranda ditandai
  UMUM: ['materi', 'pengaturan', 'unit', 'tag', 'bs', 'ujj', 'muj', 'slu', 'jun', 'rombel', 'mapel', 'enroll'],
  STAF: ['materi', 'wb', 'rombel', 'mapel', 'enroll', 'tutor', 'pengguna', 'peran', 'izin', 'tugas', 'unit', 'ruang', 'pengaturan', 'pdm', 'nil', 'nu', 'ndis', 'rr', 'pwb', 'sbl', 'pks',
    'tag', 'ker', 'trx', 'dis', 'bs', 'hon', 'hbyr', 'slip', 'ujj', 'uja', 'muj', 'slu', 'jun'],
  DASBOR: ['wb', 'bio', 'rombel', 'pengaturan', 'ahr'],
  BDN: ['rombel', 'mapel', 'enroll', 'tutor', 'pengguna', 'peran', 'izin', 'tugas', 'unit'],
  INDUK: ['materi', 'wb', 'bio', 'rombel', 'mapel', 'enroll', 'tutor', 'unit', 'pengaturan', 'pengguna', 'peran', 'izin', 'tugas', 'sis', 'snon'],
  // simpanan menu siswa & layar staf (br_menu, staf_simpan, staf_profil), pelengkap BM_KOTOR yang berdasarkan nama fungsi
  MENU: {
    kartu: ['wb', 'bio', 'rombel', 'unit', 'pengaturan', 'muj', 'slu', 'jun', 'ndis', 'dis'],
    kelayakan: ['wb', 'rombel', 'nil', 'ndis', 'dis', 'pwb', 'sbl', 'muj'],
    kalender: ['pengaturan', 'unit', 'rombel', 'ujj', 'muj', 'slu'],
    pencapaian: ['nil', 'nu', 'rr', 'pwb', 'sbl'],
    kisi: ['ujj', 'muj'],
    masaStaf: ['wb', 'bio', 'rombel', 'mapel', 'enroll', 'tutor', 'pengguna', 'peran', 'izin', 'unit', 'muj', 'slu', 'jun', 'ndis', 'dis'],
    stafProfil: ['pengguna', 'peran', 'izin', 'tugas', 'rombel', 'mapel', 'enroll', 'tutor']
  },
  // pembayaran & dispensasi membuka nilai diskusi/ujian yang tertahan di riwayat belajar siswa
  BELAJAR: ['trx', 'tag', 'ker', 'dis', 'ndis'],
  // nilai ujian siswa ikut ditulis ke NILAI saat ujian berlangsung: hanya dihitung bila penulisnya staf
  NILAI: ['nil', 'nu'],
  // ---- fungsi simpan staf yang menulis langsung ke Spreadsheet
  // AbsenHarian & Pengawas: berturut-turut di jam sibuk; tabelnya sendiri sudah menandai yang perlu
  BUKAN: /(AbsenHarian(Pindai|PindaiBanyak|Catat)|Pengawas\w*|Login|MasukSso|MasukGoogle|Keluar|Token|Pdf|Naskah\w*|Pratinjau|Unduh\w*|Laporan\w*|Hangatkan|Foto|Berkas|GantiMode|LaporGalat|RuangKirim|KunciSiswa|LinkDaftar|LinkDetail|SesiDaftar|AdminDaftar|Rinci|Baca|SemesterStatus|Templat(Kelas)?|AiMulaiUnggah|AiKirimPotongan|AiBersihkan|Performa|Log\w*)$/,
  F_SISWA: /Materi|Soal|Kisi|Diskusi|Nilai|Remedial|Masa|Ujian|Ujt|Jadwal|Susulan|Sesi|Agenda|Kalender|Kaldik|Libur|Pemetaan|Unit|SyaratBayar|Dispensasi|Kelayakan|AbsenWb|AbsenTutor|Tagihan|Bayar|Mapel|Rombel|Siswa|Kurikulum|AdminTa|TahunBaru|Kenaikan|AiProses|ImporTerapkan|OfflineTerapkan|ResetData|SinkronSekarang/,
  F_INDUK: /AiProses|ImporTerapkan|OfflineTerapkan|ResetData|SinkronSekarang|Mapel|Rombel|Enrol|Pengampu|Materi|Soal|Kurikulum|Siswa|Tutor|Pengguna|Peran|Izin|Unit|AdminTa|TahunBaru|Kaldik|Libur|Sesi|Masa|Kenaikan|Wali|Induk|Dapodik|Pemutakhiran|Ganda|Templat|TugasTambahan|Semester|Arsip|CekData/,
  F_MATERI: /Materi|Soal|Kurikulum|Templat|Interaktif|SesiSimpan|SesiHapus|UjianSimpan|DapodikTerapkan|CekData|Pemutakhiran|TahunBaru|MediaAjar|AiProses|ImporTerapkan|ResetData/,
  MAKS_TEKS: 400
};
var SAL_UBAH_ = {}, SAL_SUDAH_ = {}, SAL_TEKS_ = {}, SAL_SISWA_ = {}, SAL_DIAM_ = false, SAL_TUGAS_ = null, SAL_NILAI_ = false;

// Tabel j ditulis; op {id, isi} dipakai untuk mencari siswa yang terdampak.
function salUbah_(j, op) {
  if (!j || SAL_DIAM_) return;
  SAL_UBAH_[j] = true;
  if (op) { salTeks_(op.id, 0); salTeks_(op.isi, 0); }
  if (j === 'sis' && op && String(op.id || '').indexOf('|') > 0) salSiswa_(normNama_(String(op.id).split('|').slice(1).join('|')), true);   // akun siswa: ID = rombel|nama
}
// Nilai yang diinput staf lewat Supabase (antrean nl_input): salinan nilainya langsung dihitung ulang di putaran yang sama.
function salNilaiStaf_() { SAL_NILAI_ = true; SAL_SUDAH_.nsb = true; }
function salSiswa_(kunciNama, identitas) {
  if (!kunciNama || SAL_DIAM_) return;
  SAL_SISWA_[kunciNama] = identitas || SAL_SISWA_[kunciNama] === 2 ? 2 : 1;
}
// Kumpulkan teks yang berbentuk ID (tanpa spasi, memuat huruf, dan memuat angka atau tanda hubung). NIK/NISN (angka saja) tidak ikut.
function salTeks_(x, dalam) {
  if (x === null || x === undefined || dalam > 4) return;
  if (typeof x === 'object') { Object.keys(x).slice(0, 400).forEach(function(k) { salTeks_(x[k], dalam + 1); }); return; }
  var s = String(x).trim();
  if (/^\d{8}$/.test(s)) { SAL_TEKS_[s] = 1; return; }   // ID acak 8 digit yang kebetulan tanpa huruf
  if (s.length < 3 || s.length > 60 || !/^[\w.\-]+$/.test(s) || !/[A-Za-z]/.test(s) || !/[\d\-]/.test(s)) return;
  SAL_TEKS_[s] = 1;
}
function salFnTulis_(fn) {
  return !!fn && /^wa(Staf|Admin)/.test(fn) && PERF.TANPA_HAPUS[fn] !== 1 && !SAL.BUKAN.test(fn) &&
    (PERF.POLA_UBAH.test(fn) || PERF.POLA_DATA.test(fn) || SHEET_MEMO_TULIS.test(fn));
}

// fn/args: fungsi aplikasi yang berhasil ('' bila gagal / bukan dari aplikasi). tanpaIts: ind_tampil sudah diperbarui Supabase sendiri.
function salSesudah_(tanpaIts, fn, args) {
  var u = SAL_UBAH_, siswa = SAL_SISWA_, sudah = SAL_SUDAH_, tulis = salFnTulis_(fn), belajar = BLJ_UBAH_;
  BLJ_UBAH_ = false;
  if (tulis && Array.isArray(args)) salTeks_(args.slice(1), 0);   // args[0] = token
  var teks = Object.keys(SAL_TEKS_);
  SAL_UBAH_ = {}; SAL_SISWA_ = {}; SAL_TEKS_ = {}; SAL_SUDAH_ = {};
  if (SAL_DIAM_) return;
  if (!tulis && !SAL_NILAI_) SAL.NILAI.forEach(function(j) { delete u[j]; });
  var ada = function(d) { return d.some(function(j) { return u[j] === true; }); };
  if (!tanpaIts && !sudah.its && ada(SAL.ITS)) itsTandai_();
  if (!sudah.nsb && ada(SAL.NSB)) nsbTandai_();
  SAL_SUDAH_ = {}; SAL_NILAI_ = false;

  var fSiswa = tulis && SAL.F_SISWA.test(fn), fInduk = tulis && SAL.F_INDUK.test(fn);
  var identitas = ada(SAL.SESI), beranda = identitas || ada(SAL.SISWA) || fSiswa;
  var lunak = Object.keys(siswa).filter(function(k) { return siswa[k] === 1; }), keras = Object.keys(siswa).filter(function(k) { return siswa[k] === 2; });
  var jenis = Object.keys(SAL.MENU).filter(function(m) { return ada(SAL.MENU[m]); }), tugas = [];
  if (tulis || ada(SAL.STAF) || lunak.length) jenis.push('stafBeranda');
  if (ada(SAL.DASBOR)) { jenis.push('dasbor'); try { CacheService.getScriptCache().remove('dsb|' + absHariIni_()); } catch (eD) {} }
  if (ada(SAL.BDN) || fInduk) { jenis.push('bdn'); tugas.push('bdn'); }
  if (ada(SAL.INDUK) || fInduk) tugas.push('induk');
  // iksMateriSesudah_ sudah mengirim mapel yang disebut; selain itu semua mapel diperiksa di belakang layar
  if (tulis && SAL.F_MATERI.test(fn) && !(IKS_KM.POLA_TULIS.test(fn) && args && typeof args[1] === 'string' && args[1])) tugas.push('materi');
  var kotor = tugas.length > 0;
  if (belajar || ada(SAL.BELAJAR)) tugas.push('belajar');
  if (!jenis.length && !beranda && !lunak.length && !keras.length && !tugas.length) return;

  // cache data Apps Script (beranda, daftar): fungsi yang tidak dikenali perfSetelah_ tetap membuangnya
  var perf = tulis && (PERF.POLA_UBAH.test(fn) || PERF.POLA_DATA.test(fn));
  if (!perf && (tulis || ada(SAL.STAF) || ada(SAL.INDUK))) { try { salVersi_(ada(SAL.INDUK) || fInduk); } catch (eV) {} }
  if (kotor) { try { bljKotor_(); } catch (eK) {} BLJ_UBAH_ = false; }   // cadangan: sinkron belajar pada pemicu berikutnya
  if (!bljKunci_()) return;
  if (belajar) { try { SpreadsheetApp.flush(); } catch (eF) {} }   // eksekusi yang dibangunkan harus sudah membaca isi terbaru
  var r = bljRpc_('salinan_tandai', { p_jenis: jenis, p_siswa: lunak, p_sesi: keras, p_teks: teks.slice(0, SAL.MAKS_TEKS), p_beranda: beranda, p_identitas: identitas,
    p_semua: fSiswa || ada(SAL.UMUM) || (beranda && teks.length > SAL.MAKS_TEKS), p_tugas: tugas });
  if (r && r.kode === 200 && r.data && Array.isArray(r.data.siswa) && r.data.siswa.length) salBrsTambah_(r.data.siswa);
}
// Versi data berganti -> cache lama tidak terpakai. penuh: snapshot materi siswa di Supabase ikut basi (penanda 'dv').
function salVersi_(penuh) {
  if (penuh) { perfGantiVersi_(); return; }
  PERF_DATA_MEMO_ = {};
  CacheService.getScriptCache().put('data_versi', String(Date.now()), 21600);
}
// Siswa yang sesinya basi dihitung ulang pada pemicu berikutnya (bersama siswa kotor lain).
function salBrsTambah_(kunci) {
  try {
    var c = CacheService.getScriptCache(), a = JSON.parse(c.get(BRS.KOTOR) || '[]');
    kunci.forEach(function(k) { if (a.indexOf(k) < 0) a.push(k); });
    c.put(BRS.KOTOR, JSON.stringify(a.slice(-400)), 21600);
  } catch (e) {}
}

// ---------- hasil hitungan langsung menggantikan salinan yang basi ----------
function salBerandaSiswa_(s, d, mulai) {
  if (globalThis.__INTIP || !d || !d.kartu || !s || !bljKunci_()) return;
  try { bljRpc_('br_set', { p_baris: [{ r: String(s.idRombel).trim(), k: normNama_(s.nama), tanggal: absHariIni_(), data: d }], p_ms: mulai }); } catch (e) {}
}
function salBerandaStaf_(p, d, mulai) {
  if (globalThis.__INTIP || globalThis.__DINAS || !d || !d.kartu || !p || !p.id || p.peran === 'Dinas Pendidikan' || !bljKunci_()) return;
  try { bljRpc_('br_staf_set', { p_baris: [{ id: p.id, peran: p.peran, tanggal: absHariIni_(), data: d }], p_ms: mulai }); } catch (e) {}
}

// ---------- v1.210.0: kode baru dipasang -> semua salinan dihitung ulang dengan kode itu ----------
// Dipanggil dari ping (dikirim GitHub sesudah pemasangan) dan bljPemicu (cadangan). Sekali per pemasangan; kode yang lebih lama tidak berpengaruh.
function salRilisBaru_() {
  var sp = PropertiesService.getScriptProperties();
  if (!(KODE_DIPASANG > Number(sp.getProperty('SAL_RILIS') || 0)) || !bljKunci_()) return false;
  sp.setProperty('SAL_RILIS', String(KODE_DIPASANG));
  try { perfHapusCache_(); } catch (e0) {}
  // tandai dulu: layar yang dibuka selama penyegaran menghitung langsung, tidak memakai salinan lama
  itsTandai_(); nsbTandai_();
  bljRpc_('salinan_tandai', { p_jenis: Object.keys(SAL.MENU).concat(['stafBeranda', 'dasbor', 'bdn']), p_siswa: [], p_sesi: [], p_teks: [], p_beranda: true, p_identitas: false,
    p_semua: true, p_tugas: ['bdn', 'induk', 'materi', 'belajar'] });
  try { CacheService.getScriptCache().remove('dsb|' + absHariIni_()); } catch (e1) {}
  itsPemicu_(true); nsbPemicu_(true);
  return true;
}

// ---------- tugas 'segar': salinan tanpa jalur cadangan disegarkan di belakang layar ----------
function salTugas_(d) {
  if (!SAL_TUGAS_) SAL_TUGAS_ = {};
  ((d && d.d) || []).forEach(function(x) { SAL_TUGAS_[String(x)] = true; });
}
function salAdaTugas_() { return !!SAL_TUGAS_; }
// Dari bljPemicu: langkah pemicu berikutnya memang menyalin semuanya; cukup pastikan tidak ada yang dilewati.
function salTugasPemicu_() {
  var t = SAL_TUGAS_, c = CacheService.getScriptCache();
  SAL_TUGAS_ = null;
  if (!t) { t = {}; String(c.get('sal_tunda') || '').split(',').forEach(function(x) { if (x) t[x] = true; }); c.remove('sal_tunda'); }
  if (!Object.keys(t).length) return;
  bljKotor_();
  if (t.materi) PropertiesService.getScriptProperties().deleteProperty('IKS_KM_AKHIR');
  if (t.bdn) c.put('bdn_kotor', '1', 21600);
}
// Dari waSbAntrean (kunci antrean sudah dilepas). Hanya satu penyegaran berjalan; yang datang belakangan dititipkan ke yang berjalan.
function salTugasJalan_(mulai) {
  var t = SAL_TUGAS_, c = CacheService.getScriptCache();
  SAL_TUGAS_ = null;
  if (!t) return;
  var titip = function(x) {
    var a = String(c.get('sal_tunda') || '').split(',').filter(Boolean);
    Object.keys(x).forEach(function(k) { if (a.indexOf(k) < 0) a.push(k); });
    c.put('sal_tunda', a.join(','), 21600);
  };
  if (c.get('sal_jalan') || Date.now() - mulai > 150000) { titip(t); return; }   // sisa waktu eksekusi terlalu pendek -> pemicu berikutnya
  c.put('sal_jalan', '1', 300);
  try {
    for (var n = 0; n < 3 && Object.keys(t).length; n++) {
      salSegarkan_(t, mulai);
      t = {};
      if (Date.now() - mulai > 150000) break;
      String(c.get('sal_tunda') || '').split(',').forEach(function(x) { if (x) t[x] = true; });
      if (Object.keys(t).length) c.remove('sal_tunda');
    }
  } finally { c.remove('sal_jalan'); }
}
// Perubahan dibuat eksekusi lain: isi yang sudah dimuat eksekusi ini harus dibuang dulu.
function salBuangMemo_() {
  SHEET_MEMO_ = null; MATERI_MEMO_ = null; TA_MEMO_ = null; TA_JADWAL_MEMO_ = null;
  PERF_DATA_MEMO_ = {}; PERF_MEMO_.pengguna = null; PERF_MEMO_.sim = null;
  absLupakan_(); abLupakan_(); jwLupakan_();
  if (typeof in2BuangInduk_ === 'function') in2BuangInduk_();
  WBU_MEMO_.wb = WBU_MEMO_.bio = null;
}
function salSegarkan_(t, mulai) {
  var langkah = function(nama, f) {
    var t0 = Date.now();
    try { f(); } catch (e) { try { pmlCatatGalat_('pemicu', 'salSegarkan_:' + nama, String(e && e.message || e), e && e.stack, '', ''); } catch (eL) {} }
    try { opsCatat_('rinci', 'salSegarkan', Date.now() - t0, 'L:' + nama); } catch (eO) {}
  };
  var memo = SHEET_MEMO_ ? {} : null;
  SAL_DIAM_ = true;   // penyegaran tidak boleh memicu penyegaran lagi
  try {
    salBuangMemo_();
    SHEET_MEMO_ = {}; MATERI_MEMO_ = {};
    var bdn = t.bdn === true;
    if (t.belajar) langkah('belajar', function() { bljSinkronSegera_(mulai); });   // paling dulu: absensi & nilai yang baru disimpan
    if (t.induk) {
      langkah('login', function() { iksIndukSegera_(); bljKredSinkron_(false); });
      langkah('acuan', salAcuan_);
      langkah('buka', function() { iksSalin_('buka', iksBukaData_(), PropertiesService.getScriptProperties(), false); });
      langkah('absensi', function() { ahsKirim_(); });
      langkah('ulangtahun', function() { aisUlangTahun_(false); });
      if (Date.now() - mulai < 150000) langkah('izin', function() {
        if (bljIzinSidik_() === PropertiesService.getScriptProperties().getProperty('BLJ_IZIN_SIDIK')) return;
        if (bljIzinSegarkan_().kode === 200) bdn = false;   // bdnKirim_ sudah ikut
      });
    }
    if (bdn) langkah('bdn', function() { if (!bdnKirim_()) CacheService.getScriptCache().put('bdn_kotor', '1', 21600); });
    if (t.materi) {
      if (Date.now() - mulai < 150000) langkah('materi', function() { iksMateri_(null, false); });
      else PropertiesService.getScriptProperties().deleteProperty('IKS_KM_AKHIR');
    }
  } finally {
    SAL_DIAM_ = false; BLJ_UBAH_ = false; SAL_UBAH_ = {}; SAL_SISWA_ = {}; SAL_TEKS_ = {}; SAL_SUDAH_ = {};
    SHEET_MEMO_ = memo; MATERI_MEMO_ = null;
  }
}
// Daftar materi, mapel, siswa & jadwal sesi yang dipakai aturan tulis di Supabase (bl_materi, bl_mapel, bl_siswa, bl_sesi).
function salAcuan_() {
  var mulai = Date.now(), acuan = bljAcuan_(mulai), sidik = bljSidik_({ d: acuan }), st = bljStatusBaca_();
  if (st && st.ac === sidik) return;
  if (bljRpc_('bl_sinkron', { p_acuan: acuan, p_pasang: [], p_penuh: false, p_ms: mulai, p_izin: null }).kode === 200 && st) bljStatusTulis_(st.s, st.t, sidik);
}
