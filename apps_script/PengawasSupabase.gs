// ============================================================================
// PENGAWAS UJIAN DI SUPABASE (v1.115.0, tahap 1: daftar tugas + pantau ruang)
// ----------------------------------------------------------------------------
// Apps Script menyusun DATA TETAP tiap ruang (slot x ruang: peserta, jadwal, pengawas, ruang, sanksi, kurang hadir)
// lalu mengirimnya ke Supabase (pw_set -> pw_ruang, pw_staf, pw_log, pw_ba). Aplikasi membaca daftar tugas
// (pw_tugas) dan pantauan ruang (pw_pantau) langsung dari Supabase; status siswa diambil SEGAR dari tabel ujian
// Supabase (uj_status, uj_detak, uj_tambah, uj_perangkat, uj_token) dan log pelanggaran (pw_log).
// - Dikirim ulang: tiap ±50 menit saat ada masa ujian aktif (pemicu bljPemicu), saat data siswa berubah
//   (perfVersiData_), dan sesudah penugasan / penetapan / pembatalan masa (pwSbKotor_ menandai salinan basi;
//   selama basi aplikasi kembali ke Apps Script sampai salinan baru terkirim).
// - Log pelanggaran/tindakan: setiap pwCatat_ ikut dikirim ke pw_log (kunci = MD5 baris -> tidak dobel).
// - v1.117.0: penugasan pengawas (layar pengelola) dibaca/disimpan di Supabase (pw_penugasan_baca/simpan); kerangka
//   (masa, slot, rombel, penugasan) dikirim lewat pw_kerangka_set; simpanan disalin ke spreadsheet lewat antrean (aksi 'penugasan').
// - v1.115.0 tahap 2: tindakan pengawas (buka kunci, tambah waktu, izin perangkat, minta pimpinan, token, berita acara)
//   dijalankan di Supabase (pw_aksi, pw_ba_simpan); salinannya ke spreadsheet lewat antrean 'ujian_pw' (pwSbTindakan_).
// ============================================================================
var PWSB = { CK_OK: 'pw_sb_ok', CK_KOTOR: 'pw_sb_kotor', CK_KR_KOTOR: 'pw_sb_kr_kotor', PROP_KR: 'PW_SB_KR', PROP_VERSI: 'PW_SB_VERSI', DETIK_AKTIF: 3000, DETIK_SEPI: 9000 };
var PW_SB_BUF_ = [], PW_SB_TUNDA_ = false;

function pwSbWaktu_(v) {
  if (v instanceof Date) return Utilities.formatDate(v, Session.getScriptTimeZone(), 'yyyy-MM-dd HH:mm:ss');
  return String(v === undefined || v === null ? '' : v).replace(/^'/, '');
}
function pwSbBarisLog_(idUjian, idRombel, nama, jenis, detail, oleh, waktu) {
  var u = String(idUjian), r = String(idRombel), k = ujNormNama_(nama), w = pwSbWaktu_(waktu), j = String(jenis || '');
  return { kunci: pwHash_([u, r, k, j, w].join('|')), u: u, r: r, k: k, waktu: w, jenis: j, detail: String(detail || '').slice(0, 300), oleh: String(oleh || 'Sistem') };
}

// ---------- log (dipanggil pwCatat_) ----------
function pwSbLog_(idUjian, idRombel, nama, jenis, detail, oleh, waktu) {
  try { PW_SB_BUF_.push(pwSbBarisLog_(idUjian, idRombel, nama, jenis, detail, oleh, waktu)); } catch (e) { return; }
  if (!PW_SB_TUNDA_) pwSbLogKirim_();
}
function pwSbLogKirim_() {
  if (!PW_SB_BUF_.length || typeof bljRpc_ !== 'function') return;
  var b = PW_SB_BUF_;
  PW_SB_BUF_ = [];
  try { bljRpc_('pw_set', { p_ruang: null, p_masa: null, p_penuh: false, p_staf: null, p_log: b, p_ba: null, p_basi: false }); } catch (e) {}
}
function pwSbBa_(idSlot, ruang, waktu) {
  if (typeof bljRpc_ !== 'function') return;
  try { bljRpc_('pw_set', { p_ruang: null, p_masa: null, p_penuh: false, p_staf: null, p_log: null, p_ba: [{ slot: String(idSlot), ruang: String(ruang), waktu: String(waktu || '') }], p_basi: false }); } catch (e) {}
}

// Penugasan / masa berubah: salinan Supabase ditandai basi (aplikasi memakai Apps Script) sampai pemicu berikutnya mengirim ulang.
function pwSbKotor_() {
  try { CacheService.getScriptCache().put(PWSB.CK_KOTOR, '1', 21600); CacheService.getScriptCache().remove(PWSB.CK_OK); } catch (e) {}
  if (typeof bljRpc_ !== 'function') return;
  try { bljRpc_('pw_set', { p_ruang: null, p_masa: null, p_penuh: false, p_staf: null, p_log: null, p_ba: null, p_basi: true }); } catch (e2) {}
}

// ---------- data tetap tiap ruang ----------
function pwSbRuang_() {
  var batas = ujtTambahHari_(absHariIni_(), -2), rb = honProgramRombel_(), sekolah = pwSekolah_(), sk = pwSanksi_();
  var ruang = [], log = [], ba = [], idUjian = {};
  muSemua_().filter(function(m) { return m.status === 'Ditetapkan' && m.sampai >= batas; }).forEach(function(m) {
    var slot = muSlot_(m.id), kelas = muKelas_(m), per = pwRombelSlot_(m, slot, kelas), tugas = pwTugasMasa_(m.id), jadM = muJadwalMasa_(m.id);
    var kh = [];
    try { kh = muKurangHadir_(m).daftar || []; } catch (eK) {}
    var syarat = 0;
    try { syarat = nilAturan_().syaratHadir; } catch (eS) {}
    slot.forEach(function(s) {
      if (s.tanggal < batas) return;
      Object.keys(per[s.id]).forEach(function(r) {
        var kr = pwUraiRuang_(r), ef = pwEfektif_(tugas, s.id, r);
        var kelasR = kelas.filter(function(k) { return k.kode === s.kode && k.idRombelSim === kr.rombel; });
        var idx = {};
        kelasR.forEach(function(k) { idx[k.idMapel] = k; });
        var jad = jadM.filter(function(j) { return j.slot === s.id && idx[String(j.idMapel)]; });
        var cx = { m: m, s: s, kelas: kelasR, jadwal: jad, unit: kr.unit, idRombelSim: kr.rombel, kunciRuang: r };
        var khR = {};
        kh.forEach(function(x) { if (x.idRombelSim === kr.rombel && x.kode === s.kode && !x.dispensasi) khR[normNama_(x.nama)] = { persen: x.persen, syarat: syarat }; });
        var peserta = pwPeserta_(cx).map(function(x) {
          idUjian[x.idUjian] = true;
          return { nama: x.nama, nisn: x.nisn || '', idRombel: x.idRombel, idUjian: x.idUjian, durasi: x.j.durasi, k: ujNormNama_(x.nama), kh: khR[normNama_(x.nama)] || null };
        });
        var namaRuang = pwNamaRuang_(r, rb), mulai = ujMs_(s.tanggal, s.jam), j0 = jad[0];
        ruang.push({ slot: s.id, ruang: r, masa: m.id, idPengawas: ef ? ef.idPengawas : '', tanggal: s.tanggal, data: {
          tugas: { masa: m.id, namaMasa: m.nama, jenis: m.jenis, slot: s.id, tanggal: s.tanggal, jam: s.jam, durasi: s.durasi, mapel: s.namaMapel,
            rombel: r, namaRombel: namaRuang, ruang: ef ? ef.ruang : '', offline: muModeSlot_(m, s) === 'Offline', pengawas: ef ? ef.namaPengawas : '',
            mulaiMs: mulai, akhirMs: ujBatasJadwal_(mulai, s.durasi, s.id, s.tanggal).akhirMs, tutup: s.tutup || '' },
          slot: { id: s.id, tanggal: s.tanggal, jam: s.jam, durasi: s.durasi, mapel: s.namaMapel, token: s.token || '', tutup: s.tutup || '',
            mulaiMs: j0 ? j0.mulaiMs : mulai, masukSampaiMs: j0 ? j0.masukSampaiMs : 0, akhirMs: j0 ? j0.akhirMs : 0 },
          masa: { id: m.id, nama: m.nama, jenis: m.jenis, smt: m.smt }, namaRombel: namaRuang,
          offline: jad.some(function(j) { return j.mode === 'Kertas'; }), ruang: ef ? ef.ruang : '', pengawas: ef ? ef.namaPengawas : '',
          jumlahJadwal: jad.length, peserta: peserta, sekolah: sekolah, sanksi: sk, tryout: m.jenis === 'TRYOUT',
          absenPw: typeof apwLokasi_ === 'function' ? (function(l, jd) { return { lokasi: l.nama, radius: l.radius, bukaMs: jd.bukaMs, akhirMs: jd.akhirMs }; })(apwLokasi_(m), apwJendela_(s)) : null } });
      });
    });
  });
  if (Object.keys(idUjian).length) {
    pwBaca_(PW.TAB_LG, PW.HDR_LG).forEach(function(x) {
      if (idUjian[x['ID UJIAN']]) log.push(pwSbBarisLog_(x['ID UJIAN'], x['ID ROMBEL'], x['NAMA SISWA'], x['JENIS'], x['DETAIL'], x['OLEH'], x['WAKTU']));
    });
    var slotAda = {};
    ruang.forEach(function(x) { slotAda[x.slot] = true; });
    pwBaca_(PW.TAB_BA, PW.HDR_BA).forEach(function(x) {
      if (slotAda[x['SLOT']]) ba.push({ slot: x['SLOT'], ruang: x['ROMBEL'], waktu: pwSbWaktu_(x['WAKTU']), idPengawas: String(x['ID PENGAWAS'] || ''),
        pengawas: String(x['NAMA PENGAWAS'] || ''), keterangan: String(x['KETERANGAN'] || ''), ttd: String(x['TTD'] || '') });
    });
  }
  var staf = bacaPengguna_().filter(function(u) { return u.status === 'Aktif' && u.peran; })
    .map(function(u) { return { id: u.id, nama: u.nama, peran: u.peran, label: u.peranKustom || u.peran, kelola: ujtKelola_(u), pimpinan: PW.PIMPINAN.indexOf(u.peran) >= 0 }; });
  return { ruang: ruang, log: log, ba: ba, staf: staf };
}

function pwSbKirim_() {
  if (typeof bljRpc_ !== 'function') return { sukses: false };
  var d = pwSbRuang_();
  // log dikirim lebih dulu dalam potongan agar satu permintaan tidak terlalu besar
  for (var i = 0; i < d.log.length; i += 500) bljRpc_('pw_set', { p_ruang: null, p_masa: null, p_penuh: false, p_staf: null, p_log: d.log.slice(i, i + 500), p_ba: null, p_basi: false });
  var r = bljRpc_('pw_set', { p_ruang: d.ruang, p_masa: null, p_penuh: true, p_staf: d.staf, p_log: null, p_ba: d.ba, p_basi: false });
  try { if (typeof apwSbSemua_ === 'function') apwSbSemua_(); } catch (eA) {}   // v1.136.0: absen pengawas ikut disalin
  var ok = r && r.kode === 200;
  var nKr = 0;
  if (ok && pwSbKerangkaPerlu_()) { try { nKr = pwSbKerangkaKirim_(); } catch (eK) {} }   // v1.117.0: kerangka layar penugasan (sesudah pw_staf terkirim)
  if (ok) {
    var c = CacheService.getScriptCache();
    c.put(PWSB.CK_OK, '1', d.ruang.length ? PWSB.DETIK_AKTIF : PWSB.DETIK_SEPI);
    c.remove(PWSB.CK_KOTOR);
    try { PropertiesService.getScriptProperties().setProperty(PWSB.PROP_VERSI, String(perfVersiData_())); } catch (e) {}
  }
  return { sukses: ok, ruang: d.ruang.length, log: d.log.length, staf: d.staf.length, kerangka: nKr };
}

// Dipanggil bljPemicu (tiap 10 menit): kirim ulang bila kedaluwarsa, ditandai basi, atau data siswa berubah.
function pwSbPemicu_() {
  var c = CacheService.getScriptCache(), v = '';
  try { v = String(perfVersiData_()); } catch (e) {}
  var perlu = !c.get(PWSB.CK_OK) || !!c.get(PWSB.CK_KOTOR) || PropertiesService.getScriptProperties().getProperty(PWSB.PROP_VERSI) !== v;
  if (perlu) pwSbKirim_();
  else if (c.get(PWSB.CK_KR_KOTOR)) { try { pwSbKerangkaKirim_(); } catch (eK) {} }
}

// ---------- v1.117.0: penugasan pengawas (layar pengelola) ----------
// Kerangka tiap masa yang belum lewat 2 hari (Draft maupun Ditetapkan): slot, rombel, penugasan dari spreadsheet.
function pwSbKerangkaKirim_() {
  var batas = ujtTambahHari_(absHariIni_(), -2), out = [];
  muSemua_().filter(function(m) { return m.sampai >= batas; }).forEach(function(m) {
    try { var k = pwKerangka_(m); out.push({ masa: m.id, data: { masa: k.masa, slot: k.slot, rombel: k.rombel }, tugas: k.tugas }); } catch (e) {}
  });
  var r = bljRpc_('pw_kerangka_set', { p_kerangka: out, p_basi_masa: null });
  if (r && r.kode === 200) {
    try { CacheService.getScriptCache().remove(PWSB.CK_KR_KOTOR); } catch (e2) {}
    try { PropertiesService.getScriptProperties().setProperty(PWSB.PROP_KR, String(perfVersiData_()) + '|' + Date.now()); } catch (e3) {}
  }
  return out.length;
}
// Kirim ulang kerangka hanya bila ditandai basi, data siswa berubah, atau sudah 6 jam (Supabase menganggap basi sesudah 12 jam).
function pwSbKerangkaPerlu_() {
  if (CacheService.getScriptCache().get(PWSB.CK_KR_KOTOR)) return true;
  var v = String(PropertiesService.getScriptProperties().getProperty(PWSB.PROP_KR) || '').split('|');
  var versi = '';
  try { versi = String(perfVersiData_()); } catch (e) {}
  return v[0] !== versi || !(Number(v[1]) > Date.now() - 6 * 3600000);
}
// Slot / peserta / penugasan masa berubah lewat Apps Script: kerangka masa itu basi (aplikasi memakai Apps Script) sampai dikirim ulang.
function pwSbKerangkaBasi_(idMasa) {
  try { CacheService.getScriptCache().put(PWSB.CK_KR_KOTOR, '1', 21600); } catch (e) {}
  if (typeof bljRpc_ !== 'function') return;
  try { bljRpc_('pw_kerangka_set', { p_kerangka: null, p_basi_masa: String(idMasa || '') }); } catch (e2) {}
}

// ---------- tahap 2: salinan tindakan pengawas dari Supabase ke spreadsheet (antrean 'ujian_pw') ----------
// Supabase sudah memperbarui tabel ujian & log; di sini hanya spreadsheet, log aktivitas, dan notifikasi.
function pwSbTindakan_(d) {
  var oleh = String(d.oleh || ''), a = String(d.alasan || ''), w = String(d.waktu || pwWaktu_());
  if (d.aksi === 'token') {
    var s = pwSlotCari_(d.slot);
    if (s) pwTab_(MU.TAB_SLOT, MU.HDR_SLOT).getRange(s.baris, MU.HDR_SLOT.indexOf('TOKEN') + 1).setNumberFormat('@').setValue(String(d.token || ''));
    catat_(d.olehPeran || 'Staf', '', oleh, 'Ganti token ujian', d.slot + ' ' + (d.mapel || '') + ' (Supabase)', 'OK');
    return;
  }
  if (d.aksi === 'penugasan') {   // v1.117.0: penugasan disimpan di Supabase -> tulis ke spreadsheet (tanpa menandai basi)
    pwTugasTulis_({ nama: oleh || 'Supabase', peran: d.olehPeran || 'Staf' }, muCari_(d.masa), d.tugas || [], true);
    return;
  }
  if (d.aksi === 'ba') {
    var sh = pwTab_(PW.TAB_BA, PW.HDR_BA);
    var lama = pwBaca_(PW.TAB_BA, PW.HDR_BA).filter(function(r) { return r['SLOT'] === d.slot && r['ROMBEL'] === d.ruang; })[0];
    var row = [lama ? lama['ID'] : 'BA-' + absId_().toUpperCase(), d.masa, d.slot, d.ruang, d.olehId, oleh, w, Number(d.terdaftar) || 0, Number(d.hadir) || 0,
      Number(d.tidak) || 0, Number(d.pelanggaran) || 0, String(d.keterangan || '').slice(0, 2000), String(d.ttd || '')];
    if (lama) sh.getRange(lama._baris, 1, 1, row.length).setNumberFormat('@').setValues([row]);
    else sh.appendRow(row.map(function(v) { return typeof v === 'number' ? v : pwTeks_(v); }));
    catat_(d.olehPeran || 'Staf', d.olehId, oleh, 'Berita acara ujian', (d.namaMasa || '') + ' · ' + (d.mapel || '') + ' · ' + (d.namaRombel || '') + ' (Supabase)', 'OK');
    return;
  }
  var u = String(d.idUjian), r = String(d.idRombel), nama = String(d.nama);
  if (d.aksi === 'buka') {
    var kunci = LockService.getScriptLock();
    kunci.waitLock(20000);
    try {
      var b = cariBarisSesiUjian_(u, r, nama);
      if (b) { b.sheet.getRange(b.rowIndex, b.cols.terkunci).setValue(false); b.sheet.getRange(b.rowIndex, b.cols.percobaan).setValue(0); }
    } finally { kunci.releaseLock(); }
    pwCatat_(u, r, nama, 'Kunci dibuka pengawas', a, oleh, w);
    catat_(d.olehPeran || 'Staf', d.olehId, oleh, 'Pengawas buka kunci ujian', nama + ' (ujian ' + u + '): ' + a + ' (Supabase)', 'OK');
  } else if (d.aksi === 'tambah') {
    var n = Number(d.menit) || 0;
    pwTab_(PW.TAB_TW, PW.HDR_TW).appendRow([pwTeks_(w), pwTeks_(u), pwTeks_(r), pwTeks_(nama), n, pwTeks_(a), pwTeks_(oleh)]);
    try { CacheService.getScriptCache().remove('pw_tw'); } catch (e) {}
    PW_TW_ = null;
    pwCatat_(u, r, nama, 'Tambah waktu ' + n + ' menit', a, oleh, w);
    catat_(d.olehPeran || 'Staf', d.olehId, oleh, 'Pengawas tambah waktu ujian', nama + ' +' + n + ' menit (ujian ' + u + '): ' + a + ' (Supabase)', 'OK');
  } else if (d.aksi === 'perangkat') {
    var k = pwKunciSiswa_(u, r, nama), shP = pwTab_(PW.TAB_PD, PW.HDR_PD), kol = PW.HDR_PD.indexOf('STATUS') + 1;
    pwBaca_(PW.TAB_PD, PW.HDR_PD).forEach(function(x) {
      if (x['STATUS'] === 'Aktif' && pwKunciSiswa_(x['ID UJIAN'], x['ID ROMBEL'], x['NAMA SISWA']) === k) shP.getRange(x._baris, kol).setValue('Direset');
    });
    try { CacheService.getScriptCache().remove('pw_pd_' + k); } catch (e2) {}
    pwCatat_(u, r, nama, 'Perangkat baru diizinkan pengawas', a, oleh, w);
    catat_(d.olehPeran || 'Staf', d.olehId, oleh, 'Pengawas izinkan perangkat baru', nama + ' (ujian ' + u + '): ' + a + ' (Supabase)', 'OK');
  } else if (d.aksi === 'minta') {
    pwCatat_(u, r, nama, 'Permintaan buka kunci ke pimpinan', a, oleh, w);
    try {
      npKirim_('ujian_minta_buka', { judul: 'Permintaan buka kunci ujian', isi: oleh + ' meminta kunci ' + nama + ' (' + (d.namaRombel || '') + ', ' + (d.mapel || '') + ', kunci ke-' + (d.kunciKe || 0) + ') dibuka: ' + a +
        '. Buka di menu Pengawas Ujian.', aksi: 'pengawas_ujian', ref: 'mb|' + pwKunciSiswa_(u, r, nama) + '|' + (d.kunciTotal || 0) });
    } catch (eN) {}
  }
}
