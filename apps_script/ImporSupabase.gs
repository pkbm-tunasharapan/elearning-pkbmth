// ============================================================================
// MIGRASI DATA: SELURUH SPREADSHEET -> SUPABASE (skema sh, satu tabel per tab)
// Jalankan shImporSemua() SEKALI dari editor Apps Script. Proses berlanjut sendiri (pemicu tiap 1 menit) sampai
// semua tab tersalin, lalu pemicunya dihapus. Pantau dengan shImporStatus().
// - Tiap tab: tabel sh.t_<nama_tab> dibuat ulang; kolom = judul baris 1 (semua teks); _baris = nomor baris asli.
// - Tanggal -> 'yyyy-MM-dd HH:mm:ss' (zona skrip), angka/boolean -> teks, sel kosong -> null, baris kosong dilewati.
// - Skema sh tidak dibuka ke API publik. Data tidak melewati pihak lain: Apps Script -> Supabase langsung.
// Menjalankan ulang shImporSemua() = salin ulang semua tab dari awal (data Supabase diganti isi Spreadsheet terkini).
// ============================================================================
var SHI = { PROP: 'SH_IMPOR', FN: 'shImporLanjut', MAKS_MS: 270000, MAKS_BYTE: 1500000, PARALEL: 4 };

function shImporSemua() {
  var tabs = SpreadsheetApp.getActiveSpreadsheet().getSheets().map(function(s) { return s.getName(); });
  shSimpan_({ antre: tabs, tab: null, i: 0, mulai: Date.now(), hasil: {}, paksa: true });
  shPastikanHarian_();
  shImporLanjut();
}

// Tiap malam (+-01.00): salin ulang hanya tab yang isinya berubah (sidik per tab), supaya Supabase tetap segar
// sampai Supabase menjadi sumber utama. Pemicunya dipasang otomatis oleh shImporSemua / bljPemicu.
function shImporHarian() {
  var st = shBaca_();
  if (st && !st.selesai && st.mulai > Date.now() - 6 * 3600000) return;   // impor sebelumnya masih berjalan
  var tabs = SpreadsheetApp.getActiveSpreadsheet().getSheets().map(function(s) { return s.getName(); });
  shSimpan_({ antre: tabs, tab: null, i: 0, mulai: Date.now(), hasil: {}, paksa: false });
  shImporLanjut();
}
function shPastikanHarian_() {
  var ada = ScriptApp.getProjectTriggers().some(function(t) { return t.getHandlerFunction() === 'shImporHarian'; });
  if (!ada) ScriptApp.newTrigger('shImporHarian').timeBased().everyDays(1).atHour(1).create();
}

function shImporStatus() {
  var st = shBaca_();
  var teks = !st ? 'Belum pernah dijalankan.' : (st.selesai ? 'SELESAI: ' : 'BERJALAN (sisa ' + st.antre.length + ' tab, sedang ' + st.tab + '): ') + JSON.stringify(st.hasil);
  Logger.log(teks);
  return teks;
}

function shImporLanjut() {
  shHapusPemicu_();
  var st = shBaca_();
  if (!st || st.selesai) return;
  var rahasia = pndRahasia_();
  if (!rahasia) throw new Error('Rahasia Supabase (pndRahasia_) belum disiapkan.');
  var t0 = Date.now(), ss = SpreadsheetApp.getActiveSpreadsheet();
  st.galat = null;
  try {
    while (st.tab || st.antre.length) {
      if (!st.tab) { st.tab = st.antre.shift(); st.i = 0; st.mulaiTab = false; }
      var sh = ss.getSheetByName(st.tab);
      if (!sh) { st.hasil[st.tab] = 'hilang'; st.tab = null; continue; }
      var v = sh.getDataRange().getValues();
      var header = (v[0] || []).map(function(x) { return shTeks_(x) || ''; });
      if (!st.mulaiTab) {
        var sd = Utilities.base64EncodeWebSafe(Utilities.computeDigest(Utilities.DigestAlgorithm.MD5,
          JSON.stringify(v.map(function(r) { return r.map(shTeks_); })), Utilities.Charset.UTF_8));
        var kp = 'SH_SIDIK_' + Utilities.base64EncodeWebSafe(Utilities.computeDigest(Utilities.DigestAlgorithm.MD5, st.tab)).slice(0, 16);
        var sp0 = PropertiesService.getScriptProperties();
        if (!st.paksa && sp0.getProperty(kp) === sd) { st.hasil[st.tab] = 'sama'; st.tab = null; continue; }
        st.sidikKunci = kp; st.sidik = sd;
      }
      if (!st.mulaiTab) {
        var r0 = shRpc_(rahasia, 'sh_mulai', { p_tab: st.tab, p_header: header });
        if (r0.kode !== 200) throw new Error('sh_mulai ' + st.tab + ': HTTP ' + r0.kode + ' ' + r0.teks);
        st.mulaiTab = true; st.i = 1;
      }
      // potong per ukuran, kirim beberapa potong sekaligus
      while (st.i < v.length) {
        if (Date.now() - t0 > SHI.MAKS_MS) { shSimpan_(st); shPasangPemicu_(); return shImporStatus(); }
        var potong = [], j = st.i;
        for (var p = 0; p < SHI.PARALEL && j < v.length; p++) {
          var isi = [], byte = 0;
          while (j < v.length && byte < SHI.MAKS_BYTE) {
            var baris = v[j], ada = false, out = [j + 1];
            for (var k = 0; k < header.length; k++) { var x = shTeks_(baris[k]); if (x !== null) ada = true; out.push(x); }
            j++;
            if (!ada) continue;
            var s = JSON.stringify(out); byte += s.length; isi.push(out);
          }
          if (isi.length) potong.push(isi);
        }
        if (potong.length) {
          var res = UrlFetchApp.fetchAll(potong.map(function(isi) {
            return { url: PND.URL + '/rest/v1/rpc/sh_tambah', method: 'post', contentType: 'application/json', muteHttpExceptions: true,
              headers: { apikey: PND.KUNCI_PUBLIK }, payload: JSON.stringify({ p_rahasia: rahasia, p_tab: st.tab, p_baris: isi }) };
          }));
          res.forEach(function(r) { if (r.getResponseCode() !== 200) throw new Error('sh_tambah ' + st.tab + ': HTTP ' + r.getResponseCode() + ' ' + r.getContentText().slice(0, 300)); });
        }
        st.i = j;
      }
      var r1 = shRpc_(rahasia, 'sh_selesai', { p_tab: st.tab });
      st.hasil[st.tab] = r1.kode === 200 ? (JSON.parse(r1.teks).jumlah) : 'gagal';
      if (r1.kode === 200 && st.sidikKunci) PropertiesService.getScriptProperties().setProperty(st.sidikKunci, st.sidik);
      st.sidikKunci = null;
      st.tab = null;
    }
    st.selesai = Date.now(); st.coba = 0;
    shSimpan_(st);
    try { catat_('Admin', '', 'Sistem', 'Impor Supabase', 'Selesai: ' + Object.keys(st.hasil).length + ' tab', 'OK'); } catch (e) {}
    return shImporStatus();
  } catch (e) {
    st.galat = String(e && e.message || e);
    shSimpan_(st);
    try { pmlCatatGalat_('pemicu', 'shImporLanjut', st.galat, e && e.stack, '', ''); } catch (eL) {}
    st.coba = (st.coba || 0) + 1;
    shSimpan_(st);
    if (st.coba <= 5) shPasangPemicu_();   // coba lagi semenit kemudian (mulai ulang tab yang sedang berjalan bila galat di tengah)
    throw e;
  }
}

function shTeks_(x) {
  if (x === '' || x === null || x === undefined) return null;
  if (x instanceof Date) return Utilities.formatDate(x, Session.getScriptTimeZone(), 'yyyy-MM-dd HH:mm:ss');
  if (typeof x === 'boolean') return x ? 'TRUE' : 'FALSE';
  return String(x);
}
function shRpc_(rahasia, fn, isi) {
  isi.p_rahasia = rahasia;
  var r = UrlFetchApp.fetch(PND.URL + '/rest/v1/rpc/' + fn, { method: 'post', contentType: 'application/json', muteHttpExceptions: true,
    headers: { apikey: PND.KUNCI_PUBLIK }, payload: JSON.stringify(isi) });
  return { kode: r.getResponseCode(), teks: r.getContentText().slice(0, 2000) };
}
function shBaca_() { var s = PropertiesService.getScriptProperties().getProperty(SHI.PROP); return s ? JSON.parse(s) : null; }
function shSimpan_(st) { PropertiesService.getScriptProperties().setProperty(SHI.PROP, JSON.stringify(st)); }
function shHapusPemicu_() {
  ScriptApp.getProjectTriggers().forEach(function(t) { if (t.getHandlerFunction() === SHI.FN) ScriptApp.deleteTrigger(t); });
}
function shPasangPemicu_() { shHapusPemicu_(); ScriptApp.newTrigger(SHI.FN).timeBased().after(60000).create(); }
