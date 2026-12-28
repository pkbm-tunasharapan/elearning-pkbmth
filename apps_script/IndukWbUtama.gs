// ============================================================================
// Rancangan 01 Tahap 2 (BALIK ARAH): Supabase menjadi sumber utama Data Induk warga belajar.
// Sakelar: private.konfig 'wb_sumber' = 'supabase' (dibaca lewat RPC wb_sumber, disimpan di cache 60 detik).
//
// Selama sakelar mati ('sheet'): tidak ada yang berubah, semua fungsi di bawah diam.
// Saat sakelar hidup ('supabase'):
// - absBaca_('WARGA BELAJAR' | 'BIODATA WB') dan simTab_(...) mengembalikan TABEL MAYA dari wb_semua
//   (bentuk sama dengan tab Sheet: {sh, v, h}). Kolom KETERANGAN ikut tersedia.
// - t.sh adalah LEMBAR TIRUAN: getRange().setValue(s), appendRow, deleteRow diterjemahkan menjadi
//   wb_tulis (hanya kolom yang berubah yang dikirim). Pemanggil lama tidak perlu ditulis ulang.
//   Penulisan massal dibungkus wbuTunda_() ... wbuKirim_() supaya cukup satu permintaan.
// - Supabase tidak terjangkau: tabel dibaca dari salinan Sheet, HANYA BACA (semua penulisan ditolak).
// - Tab WARGA BELAJAR + BIODATA WB menjadi SALINAN: wbuSalin_() (dari pemicu) menulis ulang isinya bila
//   isi Supabase berubah. Perubahan langsung di Sheet dicatat ke Log Galat lalu ditimpa.
// ============================================================================
var WBU = {
  HDR_WB: ['ID WB', 'NISN', 'NIK', 'NAMA WB', 'JENIS KELAMIN', 'TEMPAT LAHIR', 'TANGGAL LAHIR', 'ROMBEL', 'NO HP', 'STATUS', 'EMAIL', 'KETERANGAN'],
  KOLOM_WB: { 'ID WB': 'id', 'NISN': 'nisn', 'NIK': 'nik', 'NAMA WB': 'nama', 'JENIS KELAMIN': 'jk', 'TEMPAT LAHIR': 'tempat', 'TANGGAL LAHIR': 'tgl',
    'ROMBEL': 'rombel', 'NO HP': 'hp', 'STATUS': 'status', 'EMAIL': 'email', 'KETERANGAN': 'ket' },
  CACHE_MODE: 'wbu_mode', PROP_MODE: 'WBU_MODE', DETIK_MODE: 60,
  PROP_SALIN_SB: 'WBU_SALIN_SB', PROP_SALIN_SHEET: 'WBU_SALIN_SHEET', PROP_SALIN_CEK: 'WBU_SALIN_CEK', MENIT_CEK_SHEET: 15,
  PESAN_RO: 'Data Induk sedang tidak bisa diubah: Supabase tidak terjangkau. Coba lagi beberapa menit lagi.'
};
var WBU_MEMO_ = { mode: null, wb: null, bio: null, tunda: null, oleh: '' };

function wbuJenis_(nama) { return nama === 'WARGA BELAJAR' ? 'wb' : (nama === 'BIODATA WB' ? 'bio' : ''); }

// true bila Supabase sumber utama Data Induk. Gagal menghubungi Supabase -> mode terakhir yang diketahui.
function wbUtama_() {
  if (WBU_MEMO_.mode !== null) return WBU_MEMO_.mode;
  var c = CacheService.getScriptCache(), m = null;
  try { m = c.get(WBU.CACHE_MODE); } catch (e) {}
  if (m !== 'supabase' && m !== 'sheet') {
    var sp = PropertiesService.getScriptProperties();
    if (!bljKunci_()) m = 'sheet';
    else {
      var r = bljRpc_('wb_sumber', {});
      if (r && r.kode === 200 && (r.data === 'supabase' || r.data === 'sheet')) { m = r.data; try { sp.setProperty(WBU.PROP_MODE, m); } catch (eP) {} }
      else m = sp.getProperty(WBU.PROP_MODE) || 'sheet';
    }
    try { c.put(WBU.CACHE_MODE, m, WBU.DETIK_MODE); } catch (eC) {}
  }
  WBU_MEMO_.mode = m === 'supabase';
  return WBU_MEMO_.mode;
}
// Nama pelaku untuk wb_riwayat (opsional; dipasang pemanggil yang tahu siapa yang menulis).
function wbuOleh_(nama) { WBU_MEMO_.oleh = String(nama || '').slice(0, 100); }

// ---------- baca ----------
// Dipanggil absBaca_/simTab_ saat wbUtama_(): tabel maya (memo per eksekusi, dibuang absLupakan_).
function wbuBaca_(nama) {
  var j = wbuJenis_(nama);
  if (!WBU_MEMO_.wb || !WBU_MEMO_.bio) wbuMuat_();
  return j === 'wb' ? WBU_MEMO_.wb : WBU_MEMO_.bio;
}
function wbuMuat_() {
  var r = bljRpc_('wb_semua', {});
  if (r && r.kode === 200 && r.data && Array.isArray(r.data.wb)) {
    WBU_MEMO_.wb = wbuTabel_('wb', WBU.HDR_WB, r.data.wb.map(function(x) { return WBU.HDR_WB.map(function(h) { return wbuIsi_(x[WBU.KOLOM_WB[h]]); }); }), false);
    var kb = wbuKolomBio_();
    WBU_MEMO_.bio = wbuTabel_('bio', BIO.HDR, (r.data.bio || []).map(function(x) { return BIO.HDR.map(function(h) { return wbuIsi_(x[kb[h]]); }); }), false);
    return;
  }
  // Supabase tidak terjangkau: salinan Sheet, hanya baca
  try { pmlCatatGalat_('server', 'wbuMuat_', 'wb_semua gagal (HTTP ' + (r && r.kode) + '): Data Induk dibaca dari salinan Sheet, penulisan ditolak', '', '', ''); } catch (eL) {}
  WBU_MEMO_.wb = wbuDariSheet_('WARGA BELAJAR', WBU.HDR_WB, true);
  WBU_MEMO_.bio = wbuDariSheet_('BIODATA WB', BIO.HDR, true);
}
function wbuIsi_(x) { return x === null || x === undefined ? '' : String(x); }
function wbuKolomBio_() { var o = { 'ID WB': 'id' }; Object.keys(WBB.KOLOM_BIO).forEach(function(h) { o[h] = WBB.KOLOM_BIO[h]; }); return o; }
function wbuTabel_(jenis, hdr, rows, ro) {
  var t = { v: [hdr.slice()].concat(rows), h: {} };
  hdr.forEach(function(x, i) { t.h[String(x).trim().toUpperCase()] = i; });
  t.sh = wbuLembar_(jenis, t, ro);
  return t;
}
// Isi tab Sheet apa adanya (untuk mode darurat dan untuk membandingkan salinan).
function wbuDariSheet_(nama, hdr, ro) {
  var sh = simSs_().getSheetByName(nama), v = sh && sh.getLastRow() >= 1 ? sh.getDataRange().getValues() : [hdr.slice()];
  return wbuTabel_(wbuJenis_(nama), v[0].map(function(x) { return String(x).trim(); }), v.slice(1), ro);
}

// ---------- lembar tiruan ----------
function wbuLembar_(jenis, t, ro) {
  var nama = jenis === 'wb' ? 'WARGA BELAJAR' : 'BIODATA WB';
  var lebar = function() { return t.v[0].length; };
  var sh = {
    _wbu: jenis,
    getName: function() { return nama; },
    getParent: function() { return simSs_(); },
    getLastRow: function() { return t.v.length; },
    getLastColumn: lebar, getMaxColumns: lebar,
    getMaxRows: function() { return t.v.length + 1000; },
    getFrozenRows: function() { return 1; },
    setFrozenRows: function() { return sh; }, autoResizeColumns: function() { return sh; }, setColumnWidth: function() { return sh; },
    getDataRange: function() { return rentang(1, 1, t.v.length, lebar()); },
    getRange: function(a, b, c, d) {
      if (typeof a !== 'number') throw new Error('Data Induk (Supabase): getRange hanya menerima nomor baris/kolom.');
      return rentang(a, b, c || 1, d || 1);
    },
    appendRow: function(row) { wbuTulis_(jenis, t, ro, t.v.length + 1, 1, [row]); return sh; },
    deleteRow: function(n) { wbuHapus_(jenis, t, ro, [n]); return sh; },
    deleteRows: function(n, k) { var a = []; for (var i = 0; i < k; i++) a.push(n + i); wbuHapus_(jenis, t, ro, a); return sh; },
    insertColumnAfter: function() { throw new Error('Kolom Data Induk tidak bisa ditambah: data tersimpan di Supabase.'); },
    clear: function() { throw new Error('Data Induk tidak bisa dikosongkan.'); }
  };
  sh.clearContents = sh.clear;
  function rentang(r, c, nr, nc) {
    var g = {
      getRow: function() { return r; }, getColumn: function() { return c; }, getNumRows: function() { return nr; }, getNumColumns: function() { return nc; },
      getLastRow: function() { return r + nr - 1; }, getSheet: function() { return sh; },
      getValues: function() {
        var out = [];
        for (var i = 0; i < nr; i++) {
          var row = t.v[r - 1 + i] || [], o = [];
          for (var j = 0; j < nc; j++) { var x = row[c - 1 + j]; o.push(x === undefined ? '' : x); }
          out.push(o);
        }
        return out;
      },
      getValue: function() { return g.getValues()[0][0]; },
      getDisplayValues: function() { return g.getValues().map(function(row) { return row.map(function(x) { return x instanceof Date ? sTeks_(x) : String(x); }); }); },
      getDisplayValue: function() { return g.getDisplayValues()[0][0]; },
      setValues: function(vals) { wbuTulis_(jenis, t, ro, r, c, vals); return g; },
      setValue: function(x) { wbuTulis_(jenis, t, ro, r, c, [[x]]); return g; },
      clearContent: function() {
        var vals = [];
        for (var i = 0; i < nr; i++) { var o = []; for (var j = 0; j < nc; j++) o.push(''); vals.push(o); }
        wbuTulis_(jenis, t, ro, r, c, vals);
        return g;
      }
    };
    ['setNumberFormat', 'setNumberFormats', 'setFontWeight', 'setFontWeights', 'setBackground', 'setHorizontalAlignment', 'setWrap', 'setFontColor']
      .forEach(function(k) { g[k] = function() { return g; }; });
    return g;
  }
  return sh;
}

// Nilai sel -> nilai kolom Supabase (normalisasi sama dengan wbbData_).
function wbuNilai_(k, v) {
  if (k === 'nisn') return wbbNisn_(v);
  if (k === 'nik') return wbbNik_(v);
  if (k === 'tgl') return v === '' || v === null || v === undefined ? '' : absTgl_(v);
  if (k === 'jk') { var j = wbbTeks_(v).toUpperCase().slice(0, 1); return j === 'L' || j === 'P' ? j : ''; }
  return wbbTeks_(v);
}
function wbuObjek_(jenis, t, row) {
  var peta = jenis === 'wb' ? WBU.KOLOM_WB : wbuKolomBio_(), o = {};
  Object.keys(peta).forEach(function(h) {
    if (h === 'ID WB') return;
    var i = t.h[h];
    if (i !== undefined) o[peta[h]] = wbuNilai_(peta[h], row[i]);
  });
  return o;
}
// Satu baris (lama -> baru) menjadi satu operasi wb_tulis. null = tidak ada yang berubah.
function wbuOperasi_(jenis, t, lama, row) {
  var iId = t.h['ID WB'];
  var o = wbuObjek_(jenis, t, row), isi = {};
  if (!lama) {
    var adaIsi = Object.keys(o).some(function(k) { return o[k] !== ''; });
    if (!adaIsi && !wbbTeks_(row[iId])) return null;
    var id = wbbTeks_(row[iId]);
    if (!id) {
      if (jenis === 'bio') throw new Error('Biodata tanpa ID WB.');
      id = 'WB-' + absId_().toUpperCase();
      row[iId] = id;
    }
    Object.keys(o).forEach(function(k) { if (o[k] !== '' || jenis === 'bio') isi[k] = o[k]; });
    return jenis === 'wb' ? { aksi: 'simpan', id: id, isi: isi, paksa: true } : { aksi: 'bio', id: id, isi: isi };
  }
  var idL = wbbTeks_(lama[iId]);
  if (wbbTeks_(row[iId]) !== idL) throw new Error('ID WB tidak bisa diubah.');
  var a = wbuObjek_(jenis, t, lama);
  Object.keys(o).forEach(function(k) { if (a[k] !== o[k]) isi[k] = o[k]; });
  if (!Object.keys(isi).length) return null;
  return jenis === 'wb' ? { aksi: 'simpan', id: idL, isi: isi, paksa: true } : { aksi: 'bio', id: idL, isi: isi };
}

// Tulis blok nilai mulai baris r kolom c (1-based) ke tabel maya + Supabase.
function wbuTulis_(jenis, t, ro, r, c, vals) {
  if (ro) throw new Error(WBU.PESAN_RO);
  var kerja = [];
  (vals || []).forEach(function(nilai, i) {
    var b = r + i;
    if (b === 1) {
      var beda = (nilai || []).some(function(x, j) { return String(x).trim().toUpperCase() !== String(t.v[0][c - 1 + j] === undefined ? '' : t.v[0][c - 1 + j]).trim().toUpperCase(); });
      if (beda) throw new Error('Judul kolom Data Induk tidak bisa diubah.');
      return;
    }
    var lama = b <= t.v.length ? t.v[b - 1] : null, row = lama ? lama.slice() : t.v[0].map(function() { return ''; });
    (nilai || []).forEach(function(x, j) { if (c - 1 + j < row.length) row[c - 1 + j] = x instanceof Date ? absTgl_(x) : x; });
    var op = wbuOperasi_(jenis, t, lama, row);
    if (op) kerja.push({ b: b, row: row, op: op });
  });
  if (!kerja.length) return;
  var terapkan = function(k) {
    if (k.b <= t.v.length) t.v[k.b - 1] = k.row;
    else t.v.push(k.row);
  };
  if (WBU_MEMO_.tunda) {
    kerja.forEach(function(k) { terapkan(k); wbuAntre_(k.op); });
    return;
  }
  var hasil = wbuKirimOp_(kerja.map(function(k) { return k.op; })), galat = [];
  kerja.forEach(function(k, i) { var h = hasil[i] || {}; if (h.ok) terapkan(k); else galat.push(h.galat || 'gagal'); });
  if (galat.length) throw new Error(galat.join(' · '));
}
function wbuHapus_(jenis, t, ro, daftar) {
  if (ro) throw new Error(WBU.PESAN_RO);
  var iId = t.h['ID WB'], ops = [], baris = [];
  daftar.forEach(function(b) {
    if (b < 2 || b > t.v.length) return;
    var id = wbbTeks_(t.v[b - 1][iId]);
    baris.push(b);
    if (!id) return;
    if (jenis === 'wb') ops.push({ aksi: 'hapus', id: id });
    else { var kosong = {}; Object.keys(WBB.KOLOM_BIO).forEach(function(h) { kosong[WBB.KOLOM_BIO[h]] = ''; }); ops.push({ aksi: 'bio', id: id, isi: kosong }); }
  });
  if (ops.length) {
    if (WBU_MEMO_.tunda) ops.forEach(wbuAntre_);
    else {
      var galat = wbuKirimOp_(ops).filter(function(h) { return !h.ok; }).map(function(h) { return h.galat || 'gagal'; });
      if (galat.length) throw new Error(galat.join(' · '));
    }
  }
  var dihapus = {};
  baris.sort(function(a, b) { return b - a; }).forEach(function(b) { dihapus[wbbTeks_(t.v[b - 1][iId])] = true; t.v.splice(b - 1, 1); });
  var tb = WBU_MEMO_.bio;   // biodata ikut terhapus di Supabase (cascade)
  if (jenis === 'wb' && tb && tb !== t) tb.v = tb.v.filter(function(r, i) { return i === 0 || !dihapus[wbbTeks_(r[tb.h['ID WB']])]; });
}

// ---------- kirim ----------
function wbuKirimOp_(ops) {
  var r = bljRpc_('wb_tulis', { p_oleh: WBU_MEMO_.oleh || 'Apps Script', p_item: ops });
  if (!r || r.kode !== 200 || !Array.isArray(r.data)) {
    var pesan = r && r.data && (r.data.message || r.data.hint) ? String(r.data.message || r.data.hint) : 'HTTP ' + (r && r.kode);
    try { pmlCatatGalat_('server', 'wbuKirimOp_', 'wb_tulis gagal: ' + pesan, JSON.stringify(ops).slice(0, 500), '', ''); } catch (eL) {}
    throw new Error('Data Induk tidak tersimpan (Supabase: ' + pesan + '). Coba lagi.');
  }
  try { CacheService.getScriptCache().put('wbu_kotor', '1', 21600); } catch (eC) {}
  ops.forEach(function(o) { salUbah_(o.aksi === 'bio' ? 'bio' : 'wb', o); });
  return r.data;
}
// Antrean penulisan massal: operasi untuk ID yang sama digabung.
function wbuTunda_() { if (!WBU_MEMO_.tunda) WBU_MEMO_.tunda = []; }
function wbuAntre_(op) {
  var q = WBU_MEMO_.tunda, akhir = null;
  for (var i = q.length - 1; i >= 0; i--) if (q[i].id === op.id) { akhir = q[i]; break; }
  if (akhir && akhir.aksi === op.aksi && (op.aksi === 'simpan' || op.aksi === 'bio')) {
    Object.keys(op.isi).forEach(function(k) { akhir.isi[k] = op.isi[k]; });
    return;
  }
  q.push(op);
}
// Kirim antrean (aman dipanggil kapan saja; tanpa antrean = tidak melakukan apa-apa). Galat -> throw sesudah semua dikirim.
// lunak=true (pemicu): operasi yang ditolak dicatat ke Log Galat, tidak dilempar.
function wbuKirim_(lunak) {
  var q = WBU_MEMO_.tunda;
  WBU_MEMO_.tunda = null;
  if (!q || !q.length) return 0;
  var galat = [];
  for (var i = 0; i < q.length; i += 200) {
    var bagian = q.slice(i, i + 200), hasil;
    try { hasil = wbuKirimOp_(bagian); } catch (e) { WBU_MEMO_.wb = WBU_MEMO_.bio = null; throw e; }
    hasil.forEach(function(h, j) { if (!h.ok) galat.push((h.id || bagian[j].id) + ': ' + (h.galat || 'gagal')); });
  }
  if (galat.length) {
    WBU_MEMO_.wb = WBU_MEMO_.bio = null;   // tabel maya sempat diubah lebih dulu: muat ulang dari Supabase
    if (lunak) {
      try { pmlCatatGalat_('pemicu', 'wbuKirim_', galat.length + ' perubahan Data Induk ditolak Supabase', galat.slice(0, 10).join('\n'), '', ''); } catch (eL) {}
      return q.length - galat.length;
    }
    throw new Error(galat.length + ' perubahan Data Induk ditolak: ' + galat.slice(0, 5).join(' · ') + (galat.length > 5 ? ' …' : ''));
  }
  return q.length;
}
// Dipanggil di finally penulis massal: antrean yang belum terkirim (karena galat di tengah) dibuang + tabel maya dimuat ulang.
function wbuBatal_() { if (WBU_MEMO_.tunda) { WBU_MEMO_.tunda = null; WBU_MEMO_.wb = WBU_MEMO_.bio = null; } }
// absLupakan_: kirim antrean yang tertinggal lalu buang tabel maya.
function wbuLupakan_(nama) {
  if (nama && !wbuJenis_(nama)) return;
  var antre = !!WBU_MEMO_.tunda;
  try { wbuKirim_(); } finally { WBU_MEMO_.wb = WBU_MEMO_.bio = null; if (antre) WBU_MEMO_.tunda = []; }   // mode antrean tetap
}

// Gabung data ganda (dipakai gdiGabung_): hapus baris lain lalu lengkapi baris yang dipertahankan, dalam satu transaksi.
// rS = baris WARGA BELAJAR akhir (urutan kolom tabel maya). Biodata digabung: kolom kosong diisi dari baris lain.
function wbuGabung_(simpan, lain, rS) {
  var t = wbuBaca_('WARGA BELAJAR'), b = wbuBaca_('BIODATA WB');
  var isi = wbuObjek_('wb', t, rS), kb = b.h['ID WB'], semua = [simpan].concat(lain), bio = null;
  if (!isi.status) delete isi.status;
  semua.forEach(function(id) {
    for (var i = 1; i < b.v.length; i++) {
      if (wbbTeks_(b.v[i][kb]) !== id) continue;
      var o = wbuObjek_('bio', b, b.v[i]);
      if (!bio) bio = o;
      else Object.keys(o).forEach(function(k) { if (!bio[k] && o[k]) bio[k] = o[k]; });
    }
  });
  var op = { aksi: 'gabung', simpan: simpan, hapus: lain, isi: isi };
  if (bio) op.bio = bio;
  var h = wbuKirimOp_([op])[0] || {};
  WBU_MEMO_.wb = WBU_MEMO_.bio = null;
  if (!h.ok) throw new Error(h.galat || 'Gabung Data Induk gagal.');
  return h;
}

// ---------- salinan Supabase -> Sheet ----------
// Normalisasi isi wb_semua ke bentuk wbbData_ (supaya sidik Sheet dan Supabase bisa dibandingkan).
function wbuNormal_(d) {
  var kb = WBB.KOLOM_BIO;
  return {
    wb: (d.wb || []).map(function(x) { var o = {}; WBB.KOLOM_WB.forEach(function(k) { o[k] = wbuIsi_(x[k]); }); o.status = o.status || 'Aktif'; return o; }),
    bio: (d.bio || []).map(function(x) { var o = { id: wbuIsi_(x.id) }; Object.keys(kb).forEach(function(h) { o[kb[h]] = wbuIsi_(x[kb[h]]); }); return o; })
  };
}
function wbuSidikSheet_() {
  return aisSidik_(JSON.stringify(wbbData_(wbuDariSheet_('WARGA BELAJAR', WBU.HDR_WB, true), wbuDariSheet_('BIODATA WB', BIO.HDR, true))));
}
function wbuTulisSheet_(nama, hdr, rows) {
  var ss = simSs_(), sh = ss.getSheetByName(nama) || ss.insertSheet(nama);
  var lebar = Math.max(hdr.length, sh.getLastColumn()), n = sh.getLastRow();
  if (n > 1) sh.getRange(2, 1, n - 1, lebar).clearContent();
  if (sh.getLastColumn() > hdr.length) sh.getRange(1, hdr.length + 1, 1, sh.getLastColumn() - hdr.length).clearContent();
  sh.getRange(1, 1, 1, hdr.length).setValues([hdr]).setFontWeight('bold');
  if (rows.length) sh.getRange(2, 1, rows.length, hdr.length).setNumberFormat('@').setValues(rows);
  try { sh.setFrozenRows(1); } catch (e) {}
}
// paksa=true: tulis ulang walau tidak berubah. Hasil: null (sakelar mati) | 'sama' | 'gagal' | {wb, bio, editLangsung}
function wbuSalin_(paksa) {
  if (!wbUtama_()) return null;
  var r = bljRpc_('wb_semua', {});
  if (!r || r.kode !== 200 || !r.data || !Array.isArray(r.data.wb)) return 'gagal';
  var sp = PropertiesService.getScriptProperties(), sb = wbuNormal_(r.data), sdSb = aisSidik_(JSON.stringify(sb));
  var lamaSb = sp.getProperty(WBU.PROP_SALIN_SB), lamaSheet = sp.getProperty(WBU.PROP_SALIN_SHEET);
  var cek = Number(sp.getProperty(WBU.PROP_SALIN_CEK) || 0), kini = Date.now();
  var kotor = null;
  try { kotor = CacheService.getScriptCache().get('wbu_kotor'); } catch (eC) {}
  // isi Supabase sama dan Sheet baru saja dicek -> tidak perlu membaca Sheet
  if (!paksa && lamaSb === sdSb && !kotor && kini - cek < WBU.MENIT_CEK_SHEET * 60000) return 'sama';
  var asli = wbbData_(wbuDariSheet_('WARGA BELAJAR', WBU.HDR_WB, true), wbuDariSheet_('BIODATA WB', BIO.HDR, true));
  var sdSheet = aisSidik_(JSON.stringify(asli));
  sp.setProperty(WBU.PROP_SALIN_CEK, String(kini));
  if (!paksa && lamaSb === sdSb && lamaSheet === sdSheet) { try { CacheService.getScriptCache().remove('wbu_kotor'); } catch (eR) {} return 'sama'; }
  var edit = 0;
  if (lamaSheet !== sdSheet) {   // Sheet diubah langsung (bukan lewat aplikasi) -> catat, lalu ditimpa
    var beda = wbbBanding_(asli, sb);
    edit = beda.selisih;
    if (lamaSheet && edit) {
      try {
        pmlCatatGalat_('pemicu', 'wbuSalin_', edit + ' perubahan langsung di tab WARGA BELAJAR / BIODATA WB ditimpa dari Supabase. Ubah Data Induk lewat aplikasi.',
          beda.contoh.slice(0, 10).map(function(c) { return c.jenis + ' ' + c.id + ' ' + (c.nama || '') + ': ' + c.beda.join('; '); }).join('\n'), '', '');
      } catch (eL) {}
    }
  }
  var kb = wbuKolomBio_();
  wbuTulisSheet_('WARGA BELAJAR', WBU.HDR_WB, sb.wb.map(function(x) { return WBU.HDR_WB.map(function(h) { return x[WBU.KOLOM_WB[h]]; }); }));
  wbuTulisSheet_('BIODATA WB', BIO.HDR, sb.bio.map(function(x) { return BIO.HDR.map(function(h) { return x[kb[h]]; }); }));
  try { SpreadsheetApp.flush(); } catch (eF) {}
  sp.setProperty(WBU.PROP_SALIN_SB, sdSb);
  sp.setProperty(WBU.PROP_SALIN_SHEET, wbuSidikSheet_());
  try { CacheService.getScriptCache().remove('wbu_kotor'); } catch (eR2) {}
  return { wb: sb.wb.length, bio: sb.bio.length, editLangsung: edit };
}

// Editor: lihat mode + salin paksa sekarang.
function wbuUji() {
  try { CacheService.getScriptCache().remove(WBU.CACHE_MODE); } catch (e) {}
  WBU_MEMO_.mode = null;
  var h = { utama: wbUtama_() };
  if (h.utama) h.salin = wbuSalin_(true);
  Logger.log(JSON.stringify(h));
  return h;
}
