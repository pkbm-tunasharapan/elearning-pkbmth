// ============================================================================
// PERFORMA SERVER (aplikasi 1.35.1)
// 1) Pencatat lama proses tiap fungsi API (dipanggil dari doPost). Hasil dilihat dengan laporanPerforma()
//    (Run dari editor, hasil di Log eksekusi) atau waAdminPerforma (Admin). Panggilan cepat dicatat
//    sebagian (1 dari 4, dihitung ulang), panggilan lambat (>= 1,5 detik) selalu dicatat.
// 2) Cache data yang dibaca di hampir setiap permintaan:
//    - daftar pengguna (pemeriksaan sesi stafDariToken_) selama 10 menit (v1.88.2; sebelumnya 2 menit);
//    - pengaturan absensi dari spreadsheet SIM (absSim_) selama 5 menit.
//    Cache dihapus otomatis setiap ada fungsi Admin/simpan/ubah yang berhasil, sehingga perubahan
//    pengaturan atau pengguna langsung berlaku.
// ============================================================================
var PERF = {
  AKTIF: true,
  LAMBAT_MS: 1500,
  SAMPEL: 4,
  CACHE_PENGGUNA: 'pengguna_v1',
  CACHE_SIM: 'abs_sim_v1',
  POLA_UBAH: /^waAdmin|Simpan|Hapus|Atur|Ubah|Nonaktif|Pengguna|Sandi|Tambah|Impor/,
  // v1.65.0: fungsi yang mengubah data lain -> versi cache data diganti (cache pengguna/pengaturan tetap)
  POLA_DATA: /Tetapkan|Batal|Setujui|Tolak|Putus|Sahkan|Terapkan|Verifikasi|Proses|Ajukan|Input|Terbit|Gabung|Pindah|Buat|Reset|Status$/,
  // v1.90.2: fungsi yang namanya cocok pola di atas tetapi hanya MEMBACA (atau hanya menulis draf/log milik satu orang).
  // Dulu setiap panggilannya mengosongkan semua cache, sehingga beranda siswa/staf terus dihitung ulang.
  TANPA_HAPUS: {
    waAdminAiStatus: 1, waAdminAiUji: 1, waAdminBroadcastDaftar: 1, waAdminCekData: 1, waAdminCekDataJadwal: 1, waAdminCekDataRinci: 1,
    waAdminDaftarMapel: 1, waAdminDaftarPendaftaran: 1, waAdminDapodikPratinjau: 1, waAdminDapodikTerkirim: 1, waAdminDapodikMapelBaca: 1, waAdminDapodikMapelRinci: 1, waAdminDapodikMapelPasang: 1, waAdminDapodikMapelLewati: 1, waAdminDapodikMapelSetara: 1, waAdminDapodikNilaiSiapkan: 1, waAdminDapodikNilaiBaca: 1, waDapodikNilaiAmbil: 1, waDapodikNilaiLapor: 1, waAdminGandaDaftar: 1, waAdminImporPratinjau: 1,
    waAdminIntipDaftar: 1, waAdminKerangkaBaca: 1, waAdminKerangkaDaftar: 1, waAdminKerangkaPromptManual: 1, waAdminLog: 1, waAdminLogGalat: 1,
    waAdminNotifAturan: 1, waAdminOfflinePratinjau: 1, waAdminOtoNilaiPratinjau: 1, waAdminPeranDaftar: 1, waAdminPeranIzin: 1,
    waAdminPerforma: 1, waAdminRefGatewayTes: 1, waAdminResetRencana: 1, waAdminRilisStatus: 1, waAdminSinkronSiswaPratinjau: 1,
    waAdminSiswaPratinjau: 1, waAdminSusulanBaca: 1, waAdminTaBaca: 1, waAdminTutorPengajuan: 1,
    waStafMasaSlotImporPratinjau: 1, waStafPemetaanImporPratinjau: 1, waStafPengampuImporPratinjau: 1, waStafUnitImporPratinjau: 1,
    waSimpanDraftDiskusi: 1, waLaporPindahTab: 1, waDaftarTutorStatus: 1, waStafAiStatus: 1, waStafKsAbsenStatus: 1
  },
  RIWAYAT_DETIK: 300   // v1.90.2: cache riwayat jawaban per siswa per mapel
};
var PERF_MEMO_ = { pengguna: null, sim: null };

function perfTanggal_() { return Utilities.formatDate(new Date(), 'Asia/Jakarta', 'yyyyMMdd'); }

// Dipanggil doPost setelah fungsi selesai.
function perfSetelah_(fn, ms, ok) {
  fn = String(fn || '(tanpa fn)');
  try { if (typeof kuCatat_ === 'function') kuCatat_(fn, ms, ok); } catch (eKu) {}   // v1.58.0: kinerja fungsi ujian per jam
  try {
    if (PERF.TANPA_HAPUS[fn] === 1) { /* hanya membaca: cache tetap */ }
    else if (ok && PERF.POLA_UBAH.test(fn)) {
      perfHapusCache_();
      // v1.104.7: peran/status pengguna berubah -> profil notifikasi perangkat (Supabase) dihitung ulang
      if (/^waAdmin\w*Pengguna/.test(fn) && typeof ntBasiSemua_ === 'function') ntBasiSemua_();
    }
    else if (ok && PERF.POLA_DATA.test(fn)) perfGantiVersi_();
  } catch (e) {}
  try { if (typeof ksbSetelahFn_ === 'function') ksbSetelahFn_(fn, ok); } catch (eKsb) {}   // v1.105.0 (K2): salinan keuangan Supabase basi
  try { if (typeof bmSetelahFn_ === 'function') bmSetelahFn_(fn, ok); } catch (eBm) {}   // v1.111.0: simpanan menu siswa basi
  try { if (typeof UL_TANDA_ !== 'undefined' && (Object.keys(UL_TANDA_).length || Object.keys(UL_LEMBAR_).length)) ulKirim_(); } catch (eUl) {}   // UL1: data ujian berubah -> Supabase
  try { if (typeof opsSimpan_ === 'function') opsSimpan_(); } catch (eOps) {}   // Fase 0.4: hitungan UrlFetch eksekusi ini
  if (!PERF.AKTIF || fn === 'waStafHangatkan') return;
  try {
    var bobot = 1;
    if (ms < PERF.LAMBAT_MS) {
      if (Math.random() * PERF.SAMPEL >= 1) return;
      bobot = PERF.SAMPEL;
    }
    var c = CacheService.getScriptCache(), k = 'perf|' + perfTanggal_();
    var d = {};
    try { d = JSON.parse(c.get(k) || '{}'); } catch (e1) {}
    var x = d[fn] || [0, 0, 0, 0, 0];
    x[0] += bobot;             // jumlah panggilan (perkiraan)
    x[1] += ms * bobot;        // total ms (perkiraan)
    if (ms > x[2]) x[2] = ms;  // terlama
    if (!ok) x[3] += bobot;    // galat
    if (ms >= PERF.LAMBAT_MS) x[4] += 1; // lambat (pasti)
    d[fn] = x;
    var s = JSON.stringify(d);
    if (s.length < 90000) c.put(k, s, 21600);
    perfSimpanJam_(c);
  } catch (e2) {}
}

// v1.65.0: ringkasan hari ini disalin ke tab KINERJA SERVER paling sering sekali per jam (bahan optimasi berikutnya).
function perfSimpanJam_(c) {
  return;   // v1.171.0: tidak lagi ditulis ke tab (Drive penuh); ringkasan kinerja sudah di Supabase ops_harian
  var jam = Utilities.formatDate(new Date(), 'Asia/Jakarta', 'yyyyMMddHH');
  if (c.get('perf_jam|' + jam)) return;
  c.put('perf_jam|' + jam, '1', 7200);
  try {
    var r = perfRingkas_(), hdr = ['TANGGAL', 'FUNGSI', 'PANGGILAN', 'RATA MS', 'TERLAMA MS', 'LAMBAT', 'GALAT', 'BEBAN DETIK', 'DIPERBARUI'];
    var sh = bcSheet_('KINERJA SERVER', hdr), n = sh.getLastRow() - 1, hapus = [];
    if (n > 0) sh.getRange(2, 1, n, 1).getValues().forEach(function(v, i) { if (String(v[0]) === r.tanggal) hapus.push(i + 2); });
    hapus.reverse().forEach(function(b) { sh.deleteRow(b); });
    var waktu = Utilities.formatDate(new Date(), 'Asia/Jakarta', 'yyyy-MM-dd HH:mm');
    var baris = r.fungsi.slice(0, 80).map(function(x) { return ["'" + r.tanggal, x.fn, x.panggilan, x.rataMs, x.terlamaMs, x.lambat, x.galat, Math.round(x.bebanMs / 1000), waktu]; });
    if (baris.length) sh.getRange(sh.getLastRow() + 1, 1, baris.length, hdr.length).setValues(baris);
    var total = sh.getLastRow() - 1;
    if (total > 2400) sh.deleteRows(2, total - 2000);
  } catch (e) {}
}

// ---------- v1.65.0: cache data lintas permintaan, diperbarui otomatis setiap ada penyimpanan ----------
// Versi data berganti setiap fungsi ubah/simpan berhasil (perfHapusCache_), sehingga cache lama tidak terpakai lagi.
var PERF_DATA_MEMO_ = {};
function perfVersiData_() {
  var c = CacheService.getScriptCache(), v = c.get('data_versi');
  if (!v) { v = String(Date.now()); c.put('data_versi', v, 21600); }
  return v;
}
function perfCacheData_(nama, detik, hitung) {
  if (PERF_DATA_MEMO_[nama] !== undefined) return PERF_DATA_MEMO_[nama];
  var c = CacheService.getScriptCache(), k = 'dt|' + nama + '|' + perfVersiData_();
  try { var l = c.get(k); if (l) return (PERF_DATA_MEMO_[nama] = JSON.parse(l)); } catch (e) {}
  var hasil = hitung();
  try { var s = JSON.stringify(hasil); if (s.length < 95000) c.put(k, s, detik); } catch (e2) {}
  return (PERF_DATA_MEMO_[nama] = hasil);
}

// v1.88.6: cache bertanda versi data untuk hasil besar (dipecah per 45.000 karakter, batas CacheService 100 KB per
// nilai). Selalu segar terhadap penyimpanan lewat aplikasi & edit langsung di spreadsheet (versi data berganti);
// masa simpan membatasi kemungkinan penulisan lain (mis. pemicu terjadwal). Setiap pemanggilan menerima objek baru.
function perfCacheBesar_(nama, detik, hitung) {
  var c = CacheService.getScriptCache(), k = 'db|' + nama + '|' + perfVersiData_(), UK = 45000, MAKS = 40;
  try {
    var n = parseInt(c.get(k) || '0', 10);
    if (n > 0 && n <= MAKS) {
      var kunci = [];
      for (var i = 0; i < n; i++) kunci.push(k + '|' + i);
      var bag = c.getAll(kunci), s = '';
      for (var j = 0; j < n && s !== null; j++) s = (bag[kunci[j]] === undefined || bag[kunci[j]] === null) ? null : s + bag[kunci[j]];
      if (s !== null) return JSON.parse(s);
    }
  } catch (e) {}
  var hasil = hitung();
  try {
    var t = JSON.stringify(hasil), m = Math.max(1, Math.ceil(t.length / UK));
    if (m <= MAKS) {
      var o = {};
      for (var x = 0; x < m; x++) o[k + '|' + x] = t.substr(x * UK, UK);
      c.putAll(o, detik);
      c.put(k, String(m), detik);
    }
  } catch (e2) {}
  return hasil;
}

// v1.168.0: versi data nilai (NILAI, hasil/status ujian). Diganti setiap nilai disimpan atau status ujian basi,
// sehingga cache Leger/Rekap (bertanda versi ini + versi data umum, maks 30 menit) tidak pernah memakai nilai lama.
function nilVersi_() {
  var c = CacheService.getScriptCache(), v = c.get('nil_versi');
  if (!v) { v = String(Date.now()); c.put('nil_versi', v, 21600); }
  return v;
}
function nilVersiGanti_() { try { CacheService.getScriptCache().put('nil_versi', String(Date.now()), 21600); } catch (e) {} }
function nilCacheKunci_(jenis, bagian) {
  var d = Utilities.base64EncodeWebSafe(Utilities.computeDigest(Utilities.DigestAlgorithm.MD5, JSON.stringify(bagian)));
  return jenis + '|' + d + '|' + nilVersi_();
}

function perfGantiVersi_() {
  PERF_DATA_MEMO_ = {};
  var v = Date.now();
  try { CacheService.getScriptCache().put('data_versi', String(v), 21600); } catch (eV) {}
  pndKirim_('dv', v);   // v1.92.0: snapshot materi di Supabase ikut basi (Penanda.gs)
}
function perfHapusCache_() {
  perfGantiVersi_();
  PERF_MEMO_.pengguna = null;
  PERF_MEMO_.sim = null;
  if (typeof ABS_MEMO_ !== 'undefined') ABS_MEMO_.sim = null;
  CacheService.getScriptCache().removeAll([PERF.CACHE_PENGGUNA, PERF.CACHE_SIM]);
}

function perfRingkas_() {
  var d = {};
  try { d = JSON.parse(CacheService.getScriptCache().get('perf|' + perfTanggal_()) || '{}'); } catch (e) {}
  var baris = Object.keys(d).map(function(fn) {
    var x = d[fn];
    return { fn: fn, panggilan: x[0], rataMs: x[0] ? Math.round(x[1] / x[0]) : 0, terlamaMs: x[2], galat: x[3], lambat: x[4], bebanMs: x[1] };
  });
  baris.sort(function(a, b) { return b.bebanMs - a.bebanMs; });
  return { tanggal: perfTanggal_(), fungsi: baris };
}

// Run dari editor: daftar fungsi dengan beban server terbesar hari ini.
function laporanPerforma() {
  var r = perfRingkas_();
  Logger.log('Performa ' + r.tanggal + ' (beban = jumlah panggilan x rata-rata):');
  r.fungsi.slice(0, 30).forEach(function(x) {
    Logger.log(x.fn + ' | ' + x.panggilan + ' panggilan | rata ' + x.rataMs + ' ms | terlama ' + x.terlamaMs + ' ms | lambat ' + x.lambat + ' | galat ' + x.galat);
  });
  return r;
}

function waAdminPerforma(token) {
  wajibAdmin_(token);
  return perfRingkas_();
}

// ---------- cache daftar pengguna (dipakai stafDariToken_ di setiap permintaan) ----------
function penggunaCache_() {
  if (PERF_MEMO_.pengguna) return PERF_MEMO_.pengguna;
  var c = CacheService.getScriptCache(), s = null;
  try { s = c.get(PERF.CACHE_PENGGUNA); } catch (e) {}
  if (s) {
    try { PERF_MEMO_.pengguna = JSON.parse(s); return PERF_MEMO_.pengguna; } catch (e1) {}
  }
  var d = bacaPengguna_();
  try {
    var j = JSON.stringify(d);
    if (j.length < 90000) c.put(PERF.CACHE_PENGGUNA, j, 600);   // v1.88.2: 10 menit (sebelumnya 2 menit); tetap dihapus setiap pengguna diubah lewat aplikasi
  } catch (e2) {}
  PERF_MEMO_.pengguna = d;
  return d;
}

// ---------- cache pengaturan absensi dari spreadsheet SIM ----------
function absSimCache_() {
  if (PERF_MEMO_.sim) return PERF_MEMO_.sim;
  var c = CacheService.getScriptCache(), s = null;
  try { s = c.get(PERF.CACHE_SIM); } catch (e) {}
  if (s) {
    try { PERF_MEMO_.sim = JSON.parse(s); return PERF_MEMO_.sim; } catch (e1) {}
  }
  var o = absSimBaca_();
  try { c.put(PERF.CACHE_SIM, JSON.stringify(o), 300); } catch (e2) {}
  PERF_MEMO_.sim = o;
  return o;
}
