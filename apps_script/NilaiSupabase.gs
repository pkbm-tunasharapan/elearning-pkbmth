// =====================================================================
// Tahap 3 migrasi Supabase: NILAI (rekap & input UTS/UAS)
// Apps Script menghitung tampilan yang sama dengan waStafNilaiKelas / waStafNilaiRekap lalu menyimpannya ke
// public.nl_tampil (hanya baris yang berubah). Aplikasi membaca Supabase bila salinan segar; input nilai UTS/UAS
// masuk bl_antrean (nl_input) dan disalin ke tab NILAI oleh nsbInput_ (fungsi inti yang sama: nilInputInti_).
//   kelas:<idStaf>                 -> nilKelasData_(p)
//   rekap:<idRombel>|<kodeMapel>   -> rekap tampilan staf non-tutor (semua siswa rombel)
//   leger:<idRombel>               -> leger semester berjalan semua mapel (v1.180.0; dibaca nl_staf_leger)
//   rekap:<key>:<idStaf>           -> rekap khusus tutor (siswa unit penugasannya, nama tutor & penanda tangan)
// Staf dengan tugas tambahan Tutor (ganti mode) tidak disalin -> aplikasi memakai Apps Script.
// =====================================================================

var NSB = {
  PROP_AKHIR: 'NSB_AKHIR_MS', PROP_KOTOR: 'NSB_KOTOR_MS',
  SELA_MS: 25 * 60000,
  // v1.180.0: impor diskusi (Rombel/Siswa/Templat), nilai offline, Dapodik & kenaikan kelas ikut menandai salinan basi
  POLA_DOMAIN: /^wa(Staf|Admin)(Nilai|OtoNilai|TugasNilai|Dispensasi|Wali|Pemetaan|Unit|Diskusi|Offline|Dapodik|Kenaikan|CatatanNilai|Presensi|Sesi|Kelas|Enroll|Tutor|Rombel|Wb|Siswa)/,
  POLA_TULIS: /(Simpan|Hapus|Input|Terapkan|Batal|Beri|Cabut|Tetapkan|Atur|Jalankan|Tambah|Ubah|Catat|Isi|Buat|Tutup|Proses|Pindah|Aktif|Samakan)/,
  POTONG: 1500000
};
var NSB_MEMO_ = null;      // {k, rk, lembaga}: nilKtx_, rekap kelas & kop dihitung sekali per putaran
var NSB_TUNDA_ = false;    // nl_input diterapkan di putaran antrean ini -> hitung ulang setelahnya

function nsbStafDaftar_() {
  var mt = false;
  try { mt = mtAktif_(); } catch (eM) {}
  return bacaPengguna_().filter(function(u) {
    if (u.status !== 'Aktif' || !u.peran || u.peran === 'Dinas Pendidikan' || (mt && u.peran !== 'Admin')) return false;
    try { if (typeof tgTambahanTutor_ === 'function' && tgTambahanTutor_(u)) return false; } catch (eT) { return false; }
    return true;
  }).map(function(u) {
    var p = u;
    try { if (typeof izPeriksa_ === 'function') p = izPeriksa_(u) || u; } catch (eI) {}
    return p;
  });
}

function nsbData_() {
  var out = {}, wakil = null, rapor = {};
  NSB_MEMO_ = { rk: {} };
  var memoSendiri = !SHEET_MEMO_;
  if (memoSendiri) SHEET_MEMO_ = {};
  try {
    nsbStafDaftar_().forEach(function(p) {
      var kel;
      try { kel = nilKelasData_(p); } catch (e) { return; }   // tidak berhak nilai
      out['kelas:' + p.id] = kel;
      kel.rombelRapor.forEach(function(r) { rapor[r.id] = true; });
      if (kel.peran.tutor) {
        kel.kelas.forEach(function(k) {
          try { out['rekap:' + k.idRombel + '|' + k.kodeMapel + ':' + p.id] = nilRekapData_(p, { idRombel: k.idRombel, kodeMapel: k.kodeMapel }); } catch (e2) {}
        });
      } else if (kel.peran.lihatSemua && (!wakil || kel.kelas.length > wakil.n)) wakil = { p: p, n: kel.kelas.length, kelas: kel.kelas };
    });
    if (wakil) wakil.kelas.forEach(function(k) {
      try {
        var r = nilRekapData_(wakil.p, { idRombel: k.idRombel, kodeMapel: k.kodeMapel });
        delete r.bolehInput; delete r.bolehDispensasi;   // diisi Supabase menurut peran staf yang membuka
        out['rekap:' + k.idRombel + '|' + k.kodeMapel] = r;
      } catch (e3) {}
    });
    // v1.180.0: leger/rapor per rombel. Rekap kelasnya sudah ada di NSB_MEMO_, jadi hampir tanpa hitungan tambahan.
    Object.keys(rapor).forEach(function(id) {
      try { out['leger:' + id] = nilLegerUnit_(nilLegerKini_(id, {})); } catch (e4) {}   // rombel tanpa mapel -> aplikasi memakai Apps Script
    });
  } finally { NSB_MEMO_ = null; if (memoSendiri) SHEET_MEMO_ = null; }
  return out;
}

// Hitung semua lalu kirim baris yang berubah. Mengembalikan ringkasan.
function nsbKirim_() {
  var mulai = Date.now(), data = nsbData_(), kunci = Object.keys(data);
  var r = bljRpc_('nl_sidik', {});
  var lama = r && r.kode === 200 && r.data && typeof r.data === 'object' ? r.data : {};
  var kirim = [], ukuran = 0, terkirim = 0, gagal = 0;
  var kirimKini = function(selesai) {
    var h = bljRpc_('nl_set', { p_baris: kirim, p_selesai: selesai, p_kunci: selesai ? kunci : null, p_mulai: mulai });
    if (h && h.kode === 200) terkirim += kirim.length; else gagal++;
    kirim = []; ukuran = 0;
  };
  kunci.forEach(function(k) {
    var s = JSON.stringify(data[k]), sd = aisSidik_(s);
    if (lama[k] === sd) return;
    kirim.push({ kunci: k, isi: data[k], sidik: sd });
    ukuran += s.length;
    if (ukuran > NSB.POTONG) kirimKini(false);
  });
  if (!gagal) kirimKini(true);
  if (!gagal) PropertiesService.getScriptProperties().setProperty(NSB.PROP_AKHIR, String(mulai));
  return { baris: kunci.length, dikirim: terkirim, gagal: gagal, detik: Math.round((Date.now() - mulai) / 1000) };
}

// Dari bljPemicu: siang hari tiap ~25 menit, atau segera bila nilai berubah lewat jalur lama.
function nsbPemicu_(paksa) {
  if (!pndRahasia_()) return null;
  var sp = PropertiesService.getScriptProperties(), now = Date.now();
  var akhir = Number(sp.getProperty(NSB.PROP_AKHIR) || 0), kotor = Number(sp.getProperty(NSB.PROP_KOTOR) || 0);
  var jam = Number(Utilities.formatDate(new Date(now), 'Asia/Jakarta', 'H'));
  if (!paksa && !(kotor > akhir) && (now - akhir < NSB.SELA_MS || jam < 5 || jam > 22)) return null;
  var c = CacheService.getScriptCache();
  if (c.get('nsb_jalan')) return null;
  c.put('nsb_jalan', '1', 300);
  try { return nsbKirim_(); }
  catch (e) { try { pmlCatatGalat_('pemicu', 'nsbPemicu_', String(e && e.message || e), e && e.stack, '', ''); } catch (eL) {} return null; }
  finally { c.remove('nsb_jalan'); }
}

// Dari doPost: fungsi yang mengubah nilai/kehadiran/pemetaan -> salinan basi sampai dihitung ulang.
function nsbSesudah_(fn) {
  if (!fn || !NSB.POLA_DOMAIN.test(fn) || !NSB.POLA_TULIS.test(fn)) return;
  nsbTandai_();
}
function nsbTandai_() {
  SAL_SUDAH_.nsb = true;
  try {
    PropertiesService.getScriptProperties().setProperty(NSB.PROP_KOTOR, String(Date.now()));
    bljRpc_('nl_kotor', {});
  } catch (e) {}
}

// Antrean nl_input (dari nl_staf_input).
function nsbInput_(d) {
  var p = null;
  bacaPengguna_().forEach(function(u) { if (u.id === String(d.idStaf) && u.status === 'Aktif') p = u; });
  if (!p) throw new Error('Staf tidak ditemukan / tidak aktif: ' + d.idStaf);
  try { if (typeof izPeriksa_ === 'function') p = izPeriksa_(p) || p; } catch (eI) {}
  nilInputInti_(p, { idRombel: d.idRombel, kodeMapel: d.kodeMapel, jenis: d.jenis, nilai: d.nilai || [] });
  NSB_TUNDA_ = true;
  salNilaiStaf_();   // v1.200.0: beranda & pencapaian siswa ikut basi
}
function nsbTundaKirim_() {
  if (!NSB_TUNDA_) return;
  NSB_TUNDA_ = false;
  try { PropertiesService.getScriptProperties().setProperty(NSB.PROP_KOTOR, String(Date.now())); } catch (e) {}
  nsbPemicu_(true);
}

// Editor: hitung & kirim sekarang.
function nsbUji() {
  var h = nsbPemicu_(true);
  Logger.log(JSON.stringify(h));
  return h;
}
