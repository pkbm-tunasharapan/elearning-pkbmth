// ============================================================================
// v1.104.8: DATA GLOBAL KECIL DI SUPABASE (app_info) - dibaca setiap aplikasi dibuka.
//   rilis   : versi resmi (+ penanda ada rilis uji) -> app_versi()   [pengganti waStafVersiApp untuk non-penguji]
//   promosi : popup promosi                         -> app_promosi() [pengganti waStafPromosi]
//   ult     : ulang tahun hari ini                  -> ult_baca()    [pengganti waUlangTahun / waStafUlangTahun]
// Dikirim hanya bila isinya berubah (sidik di Script Properties). bljPemicu memeriksa tiap putaran (ringan: cache).
// ============================================================================
var AIS = { PROP: 'AIS_SIDIK_' };

function aisSidik_(s) {
  return Utilities.base64EncodeWebSafe(Utilities.computeDigest(Utilities.DigestAlgorithm.MD5, s, Utilities.Charset.UTF_8)).slice(0, 16);
}
// buat: function() -> nilai (dipanggil hanya bila sidik berubah). sidikSumber: teks penentu perubahan.
function aisKirimBila_(kunci, sidikSumber, buat, paksa) {
  try {
    if (!pndRahasia_()) return false;
    var sp = PropertiesService.getScriptProperties(), sd = aisSidik_(String(sidikSumber));
    if (!paksa && sp.getProperty(AIS.PROP + kunci) === sd) return true;
    var r = bljRpc_('app_info_set', { p_kunci: kunci, p_nilai: buat() });
    if (r && r.kode >= 200 && r.kode < 300) { sp.setProperty(AIS.PROP + kunci, sd); return true; }
  } catch (e) {}
  return false;
}

function aisRilis_(paksa) {
  var r = rlsResmi_(), u = rlsUji_();
  var nilai = { resmi: { versi: r.versi || '', url: r.url || '', catatan: r.catatan || '' }, uji: u ? { versi: u.versi } : null };
  var s = JSON.stringify(nilai);
  return aisKirimBila_('rilis', s, function() { return nilai; }, paksa);
}

function aisPromosi_(paksa) {
  var a = promoAturan_();
  var s = JSON.stringify([a.aktif, a.judul, a.teks, a.tombol, a.aksi, a.url, a.sasaran, a.rev, a.gambarFile]);
  return aisKirimBila_('promosi', s, function() {
    if (!a.aktif) return { aktif: false };
    var out = { aktif: true, judul: a.judul, teks: a.teks, tombol: a.tombol, aksi: a.aksi, url: a.url, sasaran: a.sasaran, rev: Number(a.rev) || 0, adaGambar: !!a.gambarFile };
    if (a.gambarFile) out.gambar = promoGambar_(a.gambarFile);
    return out;
  }, paksa);
}

function aisUlangTahun_(paksa) {
  var d = ultDaftar_(), hari = absHariIni_();
  var nilai = { tanggal: hari, daftar: d.map(function(x) { return { idWb: x.idWb, nama: x.nama, rombel: x.rombel, usia: x.usia, ruang: x.ruang || '', namaEl: x.namaEl || '' }; }) };
  var s = JSON.stringify(nilai);
  return aisKirimBila_('ult', s, function() { return nilai; }, paksa);
}

// Dari bljPemicu.
function aisPemicu_() {
  if (!pndRahasia_()) return;
  try { aisRilis_(false); } catch (e1) {}
  try { aisPromosi_(false); } catch (e2) {}
  try { aisUlangTahun_(false); } catch (e3) {}
}

// Editor: kirim ulang semuanya.
function appInfoSiapkan() {
  return { rilis: aisRilis_(true), promosi: aisPromosi_(true), ult: aisUlangTahun_(true) };
}
