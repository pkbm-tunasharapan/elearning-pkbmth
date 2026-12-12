// ============================================================================
// TAHAP 0 MIGRASI SUPABASE: tabel induk + login staf
// - Rombel, Warga Belajar, Pengguna (staf) disalin utuh ke m_rombel / m_wb / m_staf bila isinya berubah
//   (sidik per tabel di Script Properties), dari bljPemicu. Kode akses staf hanya dikirim sebagai hash berpepper.
// - Aplikasi login staf lewat RPC staf_masuk -> tanda st2.<exp>.<hex id>.<hmac> (12 jam).
//   stafDariToken_ menerima tanda st2 (diperiksa di sini tanpa memanggil Supabase), jadi semua endpoint lama tetap jalan.
// - Tahap 1: paket tahun ajaran (taPaket_) -> ta_konfig + ta_sesi; dikirim juga segera setelah admin menyimpan TA/kaldik.
// - Spreadsheet tetap sumber utama. Editor: iksUji() = salin paksa sekarang.
// ============================================================================
var IKS = { PROP_SIDIK: 'IKS_SIDIK_', PROP_CABUT: 'IKS_CABUT_' };

function iksData_() {
  var rombel = [];
  getSheetData(CONFIG.SHEETS.ROMBEL).forEach(function(r, i) {
    var id = sTeks_(r[0]).trim();
    if (i === 0 || !id) return;
    rombel.push({ id: id, nama: sTeks_(r[1]).trim(), wali: sTeks_(r[2]).trim(), aktif: sTeks_(r[3]).trim() !== 'Nonaktif' });
  });
  var wb = keuWbSemua_();
  var pep = pepper_(), staf = bacaPengguna_().map(function(p) {
    var aktif = p.status === 'Aktif' && !!p.peran;
    return { id: p.id, nama: p.nama, peran: p.peran, peranKustom: p.peranKustom || '', aktif: aktif,
      h: aktif && p.kode ? sha256_(pep + ':staf:' + p.id + ':' + String(p.kode).trim().toUpperCase()) : '' };
  });
  // Tahap 1: jadwal sesi tahun ajaran (status dihitung Supabase dari mulaiMs/selesaiMs)
  TA_MEMO_ = null; TA_JADWAL_MEMO_ = null;
  var cfg = taBaca_(), paket = taPaket_(cfg, 0);
  paket.adaKaldik = !!taJadwal_(cfg);
  paket.sesi = paket.sesi.map(function(x) { var o = {}; Object.keys(x).forEach(function(k) { if (k !== 'status') o[k] = x[k]; }); return o; });
  return { rombel: rombel, wb: wb, staf: staf, ta: [paket] };
}

// Hasil: {tabel: jumlah | 'sama' | 'gagal'}
function iksPemicu_(paksa) {
  if (!bljKunci_()) return null;
  var sp = PropertiesService.getScriptProperties(), d = iksData_(), hasil = {};
  Object.keys(d).forEach(function(tb) {
    var sd = aisSidik_(JSON.stringify(d[tb]));
    if (!paksa && sp.getProperty(IKS.PROP_SIDIK + tb) === sd) { hasil[tb] = 'sama'; return; }
    var r = bljRpc_('induk_set', { p_tabel: tb, p_baris: d[tb], p_sidik: sd });
    if (r && r.kode === 200) { sp.setProperty(IKS.PROP_SIDIK + tb, sd); hasil[tb] = d[tb].length; }
    else {
      hasil[tb] = 'gagal';
      try { pmlCatatGalat_('pemicu', 'iksPemicu_', tb + ' HTTP ' + (r && r.kode) + ' ' + JSON.stringify(r && r.data).slice(0, 300), '', '', ''); } catch (eL) {}
    }
  });
  iksBersihCabut_(sp);
  return hasil;
}

function iksUji() { var h = iksPemicu_(true); Logger.log(JSON.stringify(h)); return h; }

// Catatan: salinan staf bisa tertinggal +-10 menit (jeda bljPemicu). Akun yang dinonaktifkan tetap ditolak
// stafDariToken_ (memeriksa Spreadsheet di setiap permintaan); kode baru yang belum tersalin jatuh ke waStafLogin.

// Tanda st2 -> id pengguna, atau '' bila tidak sah/kedaluwarsa/dicabut.
function iksTandaSt2_(token) {
  try {
    var b = String(token || '').split('.');
    if (b.length !== 4 || b[0] !== 'st2' || !/^[0-9]{10,15}$/.test(b[1]) || !/^[0-9a-f]+$/.test(b[2]) || !/^[0-9a-f]{64}$/.test(b[3])) return '';
    if (Number(b[1]) < Date.now()) return '';
    var k = bljKunci_();
    if (!k) return '';
    var sah = bljHex_(Utilities.computeHmacSha256Signature(b[0] + '.' + b[1] + '.' + b[2], k, Utilities.Charset.UTF_8));
    if (sah !== b[3]) return '';
    if (PropertiesService.getScriptProperties().getProperty(IKS.PROP_CABUT + b[3].slice(0, 32))) return '';
    var hex = b[2], bytes = [];
    for (var i = 0; i < hex.length; i += 2) { var v = parseInt(hex.substr(i, 2), 16); bytes.push(v > 127 ? v - 256 : v); }
    return Utilities.newBlob(bytes).getDataAsString('UTF-8');
  } catch (e) { return ''; }
}

// Keluar: cabut di Apps Script (Script Properties sampai kedaluwarsa) dan di Supabase.
function iksCabut_(token) {
  var b = String(token || '').split('.');
  if (b.length !== 4) return;
  try { PropertiesService.getScriptProperties().setProperty(IKS.PROP_CABUT + b[3].slice(0, 32), b[1]); } catch (e) {}
  try {
    UrlFetchApp.fetch(PND.URL + '/rest/v1/rpc/staf_keluar', { method: 'post', contentType: 'application/json', muteHttpExceptions: true,
      headers: { apikey: PND.KUNCI_PUBLIK }, payload: JSON.stringify({ p_tanda: token }) });
  } catch (e2) {}
}

function iksBersihCabut_(sp) {
  try {
    var semua = sp.getProperties(), kini = Date.now();
    Object.keys(semua).forEach(function(k) { if (k.indexOf(IKS.PROP_CABUT) === 0 && Number(semua[k]) < kini) sp.deleteProperty(k); });
  } catch (e) {}
}
