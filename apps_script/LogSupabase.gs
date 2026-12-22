// ============================================================================
// v1.171.0: LOG AKTIVITAS & LOG GALAT di Supabase (lg_aktivitas, lg_galat). Tab lama = arsip baca saja.
// - catat_ / pmlCatatGalat_ menampung log di memori. Di dalam doPost dikirim SEKALI di akhir permintaan (lgKirim_);
//   di luar doPost (pemicu, web lama) dikirim langsung.
// - Gagal kirim -> ditulis ke tab lama seperti dulu (log tidak hilang).
// - Isi tab lama diimpor sekali oleh pemicu belajar (lgImporSekali_), dapat diulang tanpa catatan ganda.
// ============================================================================
var LG_BUF_ = { a: [], g: [] };

function lgTambah_(jenis, baris) {
  LG_BUF_[jenis].push(baris);
  if ((!globalThis.__API_FN && !globalThis.__LG_TUNDA) || LG_BUF_.a.length + LG_BUF_.g.length >= 200) lgKirim_();
}

function lgKirim_() {
  var a = LG_BUF_.a, g = LG_BUF_.g;
  if (!a.length && !g.length) return 0;
  LG_BUF_ = { a: [], g: [] };
  var r = { kode: 0 };
  try { r = bljRpc0_('lg_tulis', { p: { a: a, g: g } }); } catch (e) {}
  if (r.kode === 200) return a.length + g.length;
  // cadangan: tulis ke tab lama
  try { var sa = pastikanSheetAktivitas_(); a.forEach(function(x) { sa.appendRow(x.map(aktTeks_)); }); } catch (e1) {}
  try { var sg = pmlSheet_(PML.SHEET_GALAT, PML.HDR_GALAT); g.forEach(function(x) { sg.appendRow(x.map(function(v) { return pmlAman_(v, 3000); })); }); } catch (e2) {}
  return 0;
}

function lgRpc_(fn, isi) {
  var r = bljRpc0_(fn, isi);
  if (r.kode !== 200) throw new Error('Log belum bisa dibaca dari server data (' + r.kode + '). Coba lagi.');
  return r.data;
}

// Tabel aktivitas berbentuk seperti tab lama (baris 0 = judul) untuk pembaca lama. f: {peran, dari, sampai, batas}
function lgAktivitasTabel_(f) {
  return [AKTIVITAS.HEADERS].concat(lgRpc_('lg_aktivitas_cari', { p: f || {} }) || []);
}
function lgGalatTabel_(f) {
  var d = lgRpc_('lg_galat_baca', { p: f || {} }) || {};
  return [PML.HDR_GALAT].concat(d.baris || []);
}

// Impor isi tab lama sekali. Hasil impor sebelumnya dihapus dulu, jadi aman diulang bila gagal di tengah jalan.
function lgImporSekali_() {
  var sp = PropertiesService.getScriptProperties();
  if (sp.getProperty('LG_IMPOR') === '1' || !pndRahasia_()) return 0;
  var tz = Session.getScriptTimeZone(), ss = SpreadsheetApp.getActiveSpreadsheet();
  var teksW = function(v) { return v instanceof Date ? Utilities.formatDate(v, tz, 'yyyy-MM-dd HH:mm:ss') : String(v || ''); };
  var ambil = function(nama, kol) {
    var sh = ss.getSheetByName(nama);
    if (!sh || sh.getLastRow() < 2) return [];
    return sh.getRange(2, 1, sh.getLastRow() - 1, kol).getValues().filter(function(r) { return r[0] !== '' && r[0] !== null; })
      .map(function(r) { return r.map(function(v, i) { return i === 0 ? teksW(v) : sTeks_(v); }); });
  };
  var a = ambil(AKTIVITAS.SHEET, 7), g = ambil(PML.SHEET_GALAT, 7);
  if (bljRpc0_('lg_impor_reset', {}).kode !== 200) return 0;
  var minta = [], rahasia = pndRahasia_(), tambah = function(p) {
    minta.push({ url: PND.URL + '/rest/v1/rpc/lg_tulis', method: 'post', contentType: 'application/json', muteHttpExceptions: true,
      headers: { apikey: PND.KUNCI_PUBLIK }, payload: JSON.stringify({ p_rahasia: rahasia, p: p }) });
  };
  for (var i = 0; i < a.length; i += 2500) tambah({ impor: true, a: a.slice(i, i + 2500) });
  for (var j = 0; j < g.length; j += 500) tambah({ impor: true, g: g.slice(j, j + 500) });
  var ok = true;
  for (var k = 0; k < minta.length; k += 4) {
    UrlFetchApp.fetchAll(minta.slice(k, k + 4)).forEach(function(res) { if (res.getResponseCode() !== 200) ok = false; });
  }
  if (ok) sp.setProperty('LG_IMPOR', '1');
  return ok ? a.length + g.length : 0;
}
