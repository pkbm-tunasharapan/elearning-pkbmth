// =====================================================================
// Tahap 5 migrasi Supabase: DATA INDUK, PENDAFTARAN MANDIRI, BIODATA RAPOR (baca)
// Apps Script menghitung tampilan yang sama dengan waStafIndukDaftar (per tabel), waStafDaftarMandiri
// (menunggu / semua) dan waStafBiodataRombel (per rombel aktif) lalu menyimpannya ke public.ind_tampil
// (hanya baris berubah). Penyimpanan tetap lewat Apps Script; setelah menyimpan, salinan ditandai basi
// (aplikasi memakai Apps Script) sampai dihitung ulang.
//   ind:<tabel>   pdm:menunggu   pdm:semua   bio:<idRombel>   bioakses {idStaf: [idRombel wali]}
// =====================================================================

var ITS = {
  PROP_AKHIR: 'ITS_AKHIR_MS', PROP_KOTOR: 'ITS_KOTOR_MS', SELA_MS: 30 * 60000, POTONG: 1500000,
  POLA_KOTOR: /^(waStafInduk(Simpan|SimpanBanyak|Nonaktif|NonaktifBanyak)|waAdminDapodikTerapkan|waAdminDapodikMapelSamakan|waStafDaftarMandiriPutus|waDaftarVerifikasi|waStafWaliSimpan|waAdminTa(Simpan|KaldikSimpan)|waStafTahunBaruJalankan|waAdminAturDaftar|waStafKenaikanSimpan|waStafUnit(Simpan|Tetapkan|ImporTerapkan)|waStafAqr(Atur|AturMassal)|wa[A-Za-z]*Biodata[A-Za-z]*(Simpan|Kirim|Ubah|Impor|Terapkan)[A-Za-z]*)$/
};

function itsData_() {
  var out = {}, admin = { id: '-', nama: 'Sistem', peran: 'Admin' };
  Object.keys(IND).forEach(function(k) {
    try { var d = indDaftarData_(admin, k); delete d.tulis; out['ind:' + k] = d; } catch (e) {}   // tulis diisi Supabase menurut peran
  });
  try { out['pdm:menunggu'] = pdmDaftarData_({}); } catch (e1) {}
  try { out['pdm:semua'] = pdmDaftarData_({ status: 'semua' }); } catch (e2) {}
  var rombel = [];
  try { var rb = ahPetaRombel_(); rombel = Object.keys(rb).filter(function(id) { return rb[id].aktif; }); } catch (e3) {}
  rombel.forEach(function(id) { try { out['bio:' + id] = bioRombelData_(id); } catch (e4) {} });
  // wali kelas (tutor) yang boleh membuka biodata rapor rombelnya
  var akses = {};
  try {
    bacaPengguna_().forEach(function(u) {
      if (u.status !== 'Aktif' || u.peran !== 'Tutor') return;
      var p = u;
      try { if (typeof izPeriksa_ === 'function') p = izPeriksa_(u) || u; } catch (eI) {}
      var boleh = rombel.filter(function(id) { try { return nilAksesRapor_(p, id); } catch (eA) { return false; } });
      if (boleh.length) akses[u.id] = boleh;
    });
  } catch (e5) {}
  out.bioakses = akses;
  return out;
}

function itsKirim_() {
  var mulai = Date.now(), data = itsData_(), kunci = Object.keys(data);
  var r = bljRpc_('ind_sidik', {});
  var lama = r && r.kode === 200 && r.data && typeof r.data === 'object' ? r.data : {};
  var kirim = [], ukuran = 0, gagal = 0, terkirim = 0;
  var kirimKini = function(akhir) {
    // p_awal: baris yang ditulis aplikasi lewat Supabase sesudah hitungan ini dimulai tidak ditimpa (v1.157.0)
    var h = bljRpc_('ind_set', { p_baris: kirim, p_kunci: akhir ? kunci : null, p_mulai: akhir ? mulai : 0, p_awal: mulai });
    if (h && h.kode === 200) terkirim += kirim.length; else gagal++;
    kirim = []; ukuran = 0;
  };
  kunci.forEach(function(k) {
    var s = JSON.stringify(data[k]), sd = aisSidik_(s);
    if (lama[k] === sd) return;
    kirim.push({ kunci: k, isi: data[k], sidik: sd });
    ukuran += s.length;
    if (ukuran > ITS.POTONG) kirimKini(false);
  });
  if (!gagal) kirimKini(true);
  if (!gagal) PropertiesService.getScriptProperties().setProperty(ITS.PROP_AKHIR, String(mulai));
  return { baris: kunci.length, dikirim: terkirim, gagal: gagal, detik: Math.round((Date.now() - mulai) / 1000) };
}

// Dari bljPemicu: tiap ~30 menit (siang), atau segera bila data berubah lewat Apps Script.
function itsPemicu_(paksa) {
  if (!pndRahasia_()) return null;
  var sp = PropertiesService.getScriptProperties(), now = Date.now();
  var akhir = Number(sp.getProperty(ITS.PROP_AKHIR) || 0), kotor = Number(sp.getProperty(ITS.PROP_KOTOR) || 0);
  var jam = Number(Utilities.formatDate(new Date(now), 'Asia/Jakarta', 'H'));
  if (!paksa && !(kotor > akhir) && (now - akhir < ITS.SELA_MS || jam < 5 || jam > 22) && now - akhir < 3 * 3600000) return null;
  var c = CacheService.getScriptCache();
  if (c.get('its_jalan')) return null;
  c.put('its_jalan', '1', 300);
  try { return itsKirim_(); }
  catch (e) { try { pmlCatatGalat_('pemicu', 'itsPemicu_', String(e && e.message || e), e && e.stack, '', ''); } catch (eL) {} return null; }
  finally { c.remove('its_jalan'); }
}

// Dari doPost: penyimpanan data induk / pendaftaran / biodata -> salinan basi sampai dihitung ulang (pemicu berikutnya).
function itsSesudah_(fn) {
  if (!fn || !ITS.POLA_KOTOR.test(fn)) return;
  itsTandai_();
}
function itsTandai_() {
  SAL_SUDAH_.its = true;
  try {
    PropertiesService.getScriptProperties().setProperty(ITS.PROP_KOTOR, String(Date.now()));
    bljRpc_('ind_kotor', {});
  } catch (e) {}
}

// Editor: hitung & kirim sekarang.
function itsUji() {
  var h = itsPemicu_(true);
  Logger.log(JSON.stringify(h));
  return h;
}
