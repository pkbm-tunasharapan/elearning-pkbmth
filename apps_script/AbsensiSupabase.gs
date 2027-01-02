// =====================================================================
// Rancangan 05c: tab Absensi (absensi sesi online) dengan public.bl_absensi sebagai sumber utama.
// Sakelar: 'abo' di private.konfig induk2_sumber_tabel. Bila menyala:
// - abBaca_ membaca lewat RPC ab_baca (bisa disaring per mapel di server);
// - abSheet_ / in2LembarUntuk_('Absensi') memberi lembar tiruan (abTiruan_) yang menerjemahkan
//   setValues/appendRow/deleteRows menjadi satu RPC ab_ubah (kunci: ID Mapel|Semester|Sesi|nama);
// - sinkron dua arah Sheet <-> bl_absensi berhenti (bljMentah_ & bl_sinkron);
// - Sheet hanya salinan cadangan (abSalin_ dari pemicu).
// =====================================================================

var ABO = { JENIS: 'abo', BAGIAN: 4, PROP_SIDIK: 'ABO_SIDIK' };
var ABO_MEMO_ = { semua: null, tiruan: null };

function abUtama_() {
  try { return typeof in2Mode_ === 'function' && !!in2Mode_()[ABO.JENIS]; } catch (e) { return false; }
}

function abRpc_(fn, isi) {
  var r = bljRpc_(fn, isi);
  if (!r || r.kode !== 200) throw new Error('Absensi di Supabase tidak dapat diproses (' + fn + ', HTTP ' + (r && r.kode) + '). Coba lagi.');
  return r.data;
}

function abLupakan_() { ABO_MEMO_.semua = null; ABO_MEMO_.tiruan = null; }

// Baris RPC: [id_rombel, id_mapel, smt, n, nama, status, waktu, catatan, kunci_nama]
function abSemua_() {
  if (!ABO_MEMO_.semua) ABO_MEMO_.semua = abBacaSemuaRpc_();
  return ABO_MEMO_.semua;
}
// v1.211.0: dibaca per bagian (SQL 36). Urutan: ID mapel, semester, sesi, nama.
function abBacaSemuaRpc_() {
  var d = bljRpcBagian_('ab_baca_bagian', {}, ABO.BAGIAN);
  if (!d) throw new Error('Absensi di Supabase tidak dapat dibaca. Coba lagi.');
  var u = function(a, b) { return a < b ? -1 : a > b ? 1 : 0; };
  return d.sort(function(a, b) { return u(String(a[1]), String(b[1])) || a[2] - b[2] || a[3] - b[3] || u(String(a[8]), String(b[8])); });
}

function abNamaMapelFn_() {
  var c = {};
  return function(id) {
    if (!(id in c)) { try { c[id] = getNamaMapel_(id) || ''; } catch (e) { c[id] = ''; } }
    return c[id];
  };
}

function abBarisTab_(x, nm) { return [x[0], x[1], nm(x[1]), x[2], x[3], x[4], x[5], x[6], x[7]]; }

// Pengganti abBaca_ saat utama (bentuk keluaran sama).
function abBacaSb_(idMapel) {
  var data = idMapel === null || idMapel === undefined ? abSemua_()
    : (ABO_MEMO_.semua ? ABO_MEMO_.semua.filter(function(x) { return String(x[1]) === String(idMapel); }) : (abRpc_('ab_baca', { p_mapel: String(idMapel) }) || []));
  return data.filter(function(x) { return String(x[4] || '').trim(); }).map(function(x) {
    var w = String(x[6] || '');
    return { idRombel: String(x[0]).trim(), idMapel: String(x[1]).trim(), smt: Number(x[2]) || 0, n: Number(x[3]) || 0,
      nama: String(x[4]).trim(), kunciNama: x[8] || normNama_(x[4]), status: String(x[5] || AB.HADIR).trim(),
      waktu: w, waktuMs: taWaktuMs_(w), catatan: String(x[7] || '') };
  });
}

// Lembar tiruan tab Absensi (kolom = AB.HEADERS).
function abTiruan_() {
  if (ABO_MEMO_.tiruan) return ABO_MEMO_.tiruan;
  var nm = abNamaMapelFn_(), lebar = AB.HEADERS.length;
  var v = [AB.HEADERS.slice()].concat(abSemua_().map(function(x) { return abBarisTab_(x, nm); }));
  function kosong() { var b = []; for (var i = 0; i < lebar; i++) b.push(''); return b; }
  function kunci(row) { return { m: String(row[1]).trim(), smt: Number(row[3]) || 0, n: Number(row[4]) || 0, k: normNama_(row[5]) }; }
  function isi(row) {
    var k = kunci(row);
    k.r = String(row[0]).trim(); k.nama = String(row[5]).trim(); k.st = String(row[6] || AB.HADIR).trim();
    k.w = abWaktuTeks_(row[7]); k.c = String(row[8] === null || row[8] === undefined ? '' : row[8]);
    return k;
  }
  function ada(row) { return !!(String(row[1]).trim() && String(row[5]).trim()); }
  function sama(a, b) { return a.m === b.m && a.smt === b.smt && a.n === b.n && a.k === b.k; }
  function kirim(tulis, hapus, semua) {
    abRpc_('ab_ubah', { p_tulis: tulis, p_hapus: hapus, p_semua: !!semua });
    ABO_MEMO_.semua = null;
  }
  function tulisBlok(r, c, vals) {
    var tulis = [], hapus = [];
    vals.forEach(function(baris, i) {
      var ri = r - 1 + i;
      if (ri === 0) return;   // judul kolom tetap
      var lama = ri < v.length ? v[ri] : null, row = lama ? lama.slice() : kosong();
      (baris || []).forEach(function(x, j) { if (c - 1 + j < lebar) row[c - 1 + j] = x; });
      if (lama && ada(lama) && !sama(kunci(lama), kunci(row))) hapus.push(kunci(lama));
      while (v.length < ri) v.push(kosong());
      v[ri] = row;
      if (ada(row)) tulis.push(isi(row));
    });
    if (tulis.length || hapus.length) kirim(tulis, hapus, false);
  }
  function hapusBaris(n, k, kosongkan) {
    var akhir = Math.min(v.length, n - 1 + k), semua = n <= 2 && n - 1 + k >= v.length, hapus = [];
    if (!semua) for (var i = Math.max(1, n - 1); i < akhir; i++) if (ada(v[i])) hapus.push(kunci(v[i]));
    if (semua || hapus.length) kirim([], hapus, semua);
    if (kosongkan) { for (var j = Math.max(1, n - 1); j < akhir; j++) v[j] = kosong(); }
    else v.splice(Math.max(1, n - 1), akhir - Math.max(1, n - 1));
  }
  function rentang(r, c, nr, nc) {
    nr = nr || 1; nc = nc || 1;
    var g = {
      setValues: function(vals) { tulisBlok(r, c, vals); return g; },
      setValue: function(x) {
        var vals = [];
        for (var i = 0; i < nr; i++) { var b = []; for (var j = 0; j < nc; j++) b.push(x); vals.push(b); }
        tulisBlok(r, c, vals); return g;
      },
      getValues: function() {
        var out = [];
        for (var i = 0; i < nr; i++) {
          var src = v[r - 1 + i] || [], b = [];
          for (var j = 0; j < nc; j++) b.push(src[c - 1 + j] === undefined ? '' : src[c - 1 + j]);
          out.push(b);
        }
        return out;
      },
      getValue: function() { return g.getValues()[0][0]; },
      clearContent: function() { hapusBaris(r, nr, true); return g; },
      setNumberFormat: function() { return g; }, setFontWeight: function() { return g; }
    };
    return g;
  }
  var sh = {
    _in2: true, _abo: true,
    getName: function() { return AB.SHEET; },
    getDataRange: function() { return { getValues: function() { return v.map(function(x) { return x.slice(); }); } }; },
    getLastRow: function() { return v.length; },
    getLastColumn: function() { return lebar; },
    getMaxRows: function() { return v.length + 1000; },
    getRange: function(a, b, c, d) {
      if (typeof a !== 'number') throw new Error('Absensi (Supabase): rentang bergaya A1 tidak didukung.');
      return rentang(a, b, c, d);
    },
    appendRow: function(row) { tulisBlok(v.length + 1, 1, [row]); return sh; },
    deleteRow: function(n) { hapusBaris(n, 1); return sh; },
    deleteRows: function(n, k) { hapusBaris(n, k); return sh; },
    setFrozenRows: function() { return sh; }
  };
  ABO_MEMO_.tiruan = sh;
  return sh;
}

// Pemicu: salin bl_absensi -> tab Absensi (cadangan) bila isinya berubah.
function abSalin_() {
  if (!abUtama_()) return null;
  abLupakan_();
  var data = abSemua_(), sd = aisSidik_(JSON.stringify(data)), sp = PropertiesService.getScriptProperties();
  if (sp.getProperty(ABO.PROP_SIDIK) === sd) return 'sama';
  var nm = abNamaMapelFn_(), rows = data.map(function(x) { return abBarisTab_(x, nm); }), lebar = AB.HEADERS.length;
  var ss = SpreadsheetApp.getActiveSpreadsheet(), sh = ss.getSheetByName(AB.SHEET) || ss.insertSheet(AB.SHEET);
  var akhir = sh.getLastRow();
  sh.getRange(1, 1, 1, lebar).setValues([AB.HEADERS]);
  if (rows.length) {
    sh.getRange(2, 8, rows.length, 1).setNumberFormat('@');
    sh.getRange(2, 1, rows.length, lebar).setValues(rows);
  }
  if (akhir > rows.length + 1) sh.getRange(rows.length + 2, 1, akhir - rows.length - 1, lebar).clearContent();
  sp.setProperty(ABO.PROP_SIDIK, sd);
  return rows.length;
}

// Sesudah sinkron penuh: isi tab Absensi vs bl_absensi (rombel, status, waktu). Selama 'abo_beda' tidak muncul, sakelar 'abo' aman dinyalakan.
function abBanding_(per) {
  if (abUtama_()) return null;
  var sb = {}, beda = [];
  abBacaSemuaRpc_().forEach(function(x) { sb[x[1] + '|' + x[8] + '|' + x[2] + '|' + x[3]] = [x[0], x[5], x[6]].join('~'); });
  Object.keys(per).forEach(function(k) {
    Object.keys(per[k].a).forEach(function(n) {
      var a = per[k].a[n], kk = k + '|' + n;
      if (sb[kk] !== [a.r, a.st, a.w].join('~')) beda.push(kk);
      delete sb[kk];
    });
  });
  beda = beda.concat(Object.keys(sb));
  opsCatat_('banding', beda.length ? 'abo_beda' : 'abo_sama', beda.length);
  if (beda.length) pmlCatatGalat_('pemicu', 'abBanding_', beda.length + ' absensi beda antara Sheet dan Supabase', beda.slice(0, 5).join('; '), '', '');
  return beda.length;
}

// Editor: bandingkan jumlah baris tab Absensi dengan bl_absensi sebelum sakelar dinyalakan.
function abCocokkan() {
  var sh = SpreadsheetApp.getActiveSpreadsheet().getSheetByName(AB.SHEET), v = sh ? sh.getDataRange().getValues() : [], kunciSheet = {};
  for (var i = 1; i < v.length; i++) {
    if (!String(v[i][1]).trim() || !String(v[i][5]).trim()) continue;
    kunciSheet[String(v[i][1]).trim() + '|' + (Number(v[i][3]) || 0) + '|' + (Number(v[i][4]) || 0) + '|' + normNama_(v[i][5])] = 1;
  }
  var sb = {};
  abBacaSemuaRpc_().forEach(function(x) { sb[x[1] + '|' + x[2] + '|' + x[3] + '|' + x[8]] = 1; });
  var hanyaSheet = Object.keys(kunciSheet).filter(function(k) { return !sb[k]; }), hanyaSb = Object.keys(sb).filter(function(k) { return !kunciSheet[k]; });
  var h = { sheet: Object.keys(kunciSheet).length, supabase: Object.keys(sb).length, hanyaSheet: hanyaSheet.length, hanyaSupabase: hanyaSb.length,
    contohSheet: hanyaSheet.slice(0, 5), contohSupabase: hanyaSb.slice(0, 5) };
  Logger.log(JSON.stringify(h));
  return h;
}
