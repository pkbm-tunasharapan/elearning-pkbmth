// =====================================================================
// Tahap 4 migrasi Supabase: ABSENSI HARIAN warga belajar (tab PRESENSI HARIAN)
// Supabase memegang catatan HARI INI (public.ah_hadir) + konteks (jam buka/tutup, acuan jam masuk, siswa & aktivasi QR).
// Pindai/catat manual dari aplikasi ditulis langsung ke Supabase lalu disalin ke Sheet lewat bl_antrean (ah_tulis).
// Tanggal lain, di luar jam (Kode Buka), siswa/QR yang belum dikenal Supabase -> aplikasi memakai Apps Script.
// =====================================================================

var AHS = { PROP_SIDIK: 'AHS_SIDIK', PROP_AKHIR: 'AHS_AKHIR_MS', SELA_MS: 10 * 60000,
  POLA_SESUDAH: /^(waStafAbsenHarian(Pindai|PindaiBanyak|Catat)|waAdminAbsenAtur|waStafAqr(Atur|AturMassal)|waAdminTaSimpan|waStafJadwal)/ };

function ahsKonteks_(hari) {
  var sim = absSim_(), wbT = absBaca_('WARGA BELAJAR'), aqr = {}, lab = {}, wb = {};
  try { aqr = aqrPeta_(); } catch (eQ) {}
  try { lab = ubPetaSiswa_(); } catch (eU) {}
  for (var i = 1; i < wbT.v.length; i++) {
    var r = wbT.v[i], id = sTeks_(absNilai_(wbT, r, 'ID WB')).trim();
    if (!id) continue;
    var unit = '';
    try { unit = typeof ubUnitEf_ === 'function' ? ubUnitEf_(id, lab) : ''; } catch (eE) {}
    wb[id] = { nisn: sTeks_(absNilai_(wbT, r, 'NISN')).trim(), nama: sTeks_(absNilai_(wbT, r, 'NAMA WB')).trim(), rombel: sTeks_(absNilai_(wbT, r, 'ROMBEL')).trim(),
      status: sTeks_(absNilai_(wbT, r, 'STATUS')).trim(), unit: unit || '', qr: !!(aqr[id] && aqr[id].aktif) };
  }
  return { tanggal: hari, jamBuka: sim.jamBuka || '', jamTutup: sim.jamTutup || '', aktif: sim.aktif !== false, rombel: ahPetaRombel_(), acuan: ahAcuanHari_(hari), wb: wb };
}

function ahsBaris_(hari) {
  var t = ahBaca_(), out = [];
  for (var i = 1; i < t.v.length; i++) {
    var r = t.v[i];
    if (absTgl_(absNilai_(t, r, 'TANGGAL')) !== hari) continue;
    out.push({ idWb: sTeks_(absNilai_(t, r, 'WARGA BELAJAR')).trim(), nama: sTeks_(absNilai_(t, r, 'NAMA')).trim(), rombel: sTeks_(absNilai_(t, r, 'ROMBEL')).trim(),
      status: sTeks_(absNilai_(t, r, 'STATUS')).trim(), datang: absJam_(absNilai_(t, r, 'JAM DATANG')) || '', pulang: absJam_(absNilai_(t, r, 'JAM PULANG')) || '',
      ket: sTeks_(absNilai_(t, r, 'KETERANGAN')).trim(), oleh: sTeks_(absNilai_(t, r, 'DICATAT OLEH')).trim() });
  }
  return out;
}

// Kirim konteks (bila berubah) + baris hari ini.
function ahsKirim_() {
  var mulai = Date.now(), hari = absHariIni_(), sp = PropertiesService.getScriptProperties();
  var k = ahsKonteks_(hari), s = JSON.stringify(k), sd = aisSidik_(s);
  var baru = sp.getProperty(AHS.PROP_SIDIK) !== sd;
  var r = bljRpc_('ah_set', { p_konteks: baru ? k : null, p_sidik: sd, p_tanggal: hari, p_baris: ahsBaris_(hari), p_mulai: mulai });
  if (r && r.kode === 200) {
    if (baru) sp.setProperty(AHS.PROP_SIDIK, sd);
    sp.setProperty(AHS.PROP_AKHIR, String(mulai));
    return { ok: true, konteks: baru, baris: r.data };
  }
  sp.deleteProperty(AHS.PROP_SIDIK);
  return { ok: false, kode: r && r.kode };
}

// Dari bljPemicu: tiap ~10 menit (dan pertama kali setelah pergantian hari).
function ahsPemicu_() {
  if (!pndRahasia_()) return null;
  var sp = PropertiesService.getScriptProperties(), akhir = Number(sp.getProperty(AHS.PROP_AKHIR) || 0), now = Date.now();
  var hariAkhir = akhir ? Utilities.formatDate(new Date(akhir), 'Asia/Jakarta', 'yyyy-MM-dd') : '';
  if (now - akhir < AHS.SELA_MS && hariAkhir === absHariIni_()) return null;
  try { return ahsKirim_(); }
  catch (e) { try { pmlCatatGalat_('pemicu', 'ahsPemicu_', String(e && e.message || e), e && e.stack, '', ''); } catch (eL) {} return null; }
}

// Dari doPost: absensi harian / pengaturan jam / aktivasi QR lewat jalur lama -> Supabase ikut diperbarui.
function ahsSesudah_(fn) {
  if (!fn || !AHS.POLA_SESUDAH.test(fn) || !pndRahasia_()) return;
  try { ahsKirim_(); } catch (e) {}
}

// Antrean ah_tulis (dari ah_staf_pindai / ah_staf_catat): data = keadaan akhir baris hari itu.
function ahsTerapkan_(d) {
  var kunci = LockService.getScriptLock();
  kunci.waitLock(25000);
  try {
    var t = ahBaca_(), ada = ahCari_(t, String(d.tanggal), String(d.idWb));
    var isi = { 'STATUS': d.status || '', 'JAM DATANG': d.datang || '', 'JAM PULANG': d.pulang || '', 'KETERANGAN': d.ket || '', 'DICATAT OLEH': d.oleh || '', 'DIUBAH PADA': absWaktu_() };
    if (!ada) {
      isi['ID'] = absId_(); isi['TANGGAL'] = String(d.tanggal); isi['WARGA BELAJAR'] = String(d.idWb); isi['NAMA'] = d.nama || ''; isi['ROMBEL'] = d.rombel || '';
      var baris = absBaris_(t, isi);
      t.sh.appendRow(baris);
    } else {
      var row = ada.r.slice();
      Object.keys(isi).forEach(function(k) { var c = absCol_(t, k); if (c >= 0) row[c] = isi[k]; });
      t.sh.getRange(ada.baris, 1, 1, row.length).setValues([row]);
    }
  } finally { kunci.releaseLock(); }
  // pindaian yang sama dikirim ulang lewat Apps Script tidak tercatat dua kali
  if (d.uid) { try { CacheService.getScriptCache().put('ahp|' + d.uid, JSON.stringify({ uid: d.uid, ok: true, nama: d.nama, pesan: (d.nama || '') + ' sudah tercatat.' }), 21600); } catch (eC) {} }
}

// Editor: kirim sekarang.
function ahsUji() {
  var h = ahsKirim_();
  Logger.log(JSON.stringify(h));
  return h;
}
