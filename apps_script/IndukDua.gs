// ============================================================================
// Rancangan 02: rombel, tutor, mapel, enroll mapel, program di Supabase (public.rombel, tutor, mapel,
// enroll_mapel, program). Sakelar: private.konfig 'induk2_sumber' (RPC induk2_sumber, cache 60 detik).
//
// Sakelar mati (BAYANGAN, Sheet utama):
// - in2Kirim_: isi lima tab dikirim ke induk2_bayangan_set bila sidiknya berubah (pemicu + sesudah simpan
//   Data Induk). Baris yang melanggar aturan (relasi, unik) dilaporkan ke Log Galat sekali sehari.
// - in2Paritas_: sekali sehari Sheet dibandingkan dengan Supabase per kolom -> induk2_paritas.
// Sakelar hidup (UTAMA, Supabase utama) - sama dengan Data Induk WB (IndukWbUtama.gs):
// - absBaca_/simTab_ untuk kelima tab = TABEL MAYA dari induk2_semua; t.sh = LEMBAR TIRUAN yang
//   menerjemahkan setValue(s)/appendRow/deleteRow menjadi induk2_tulis (hanya kolom yang berubah).
// - Supabase tidak terjangkau: baca salinan Sheet, tulis ditolak.
// - in2Salin_ (pemicu): Sheet ditulis ulang dari Supabase; ubahan langsung di Sheet dicatat lalu ditimpa.
// Editor: in2Uji() = mode + kirim/paritas (sakelar mati) atau salin paksa (sakelar hidup).
// ============================================================================
var IN2 = {
  TABEL: {
    program: { tab: 'PROGRAM', kol: [['KODE PROGRAM', 'kode'], ['NAMA PROGRAM', 'nama'], ['SETARA', 'setara']] },
    tutor: { tab: 'TUTOR', awalan: 'TT-', bool: { aktif: 1, pribadi: 1 },
      kol: [['ID TUTOR', 'id'], ['NIK', 'nik'], ['NAMA TUTOR', 'nama'], ['EMAIL', 'email'], ['NO HP', 'hp'], ['AKTIF', 'aktif'],
        ['METODE PEMBAYARAN', 'metode'], ['E-WALLET', 'ewallet'], ['NOMOR E-WALLET', 'no_ewallet'], ['NAMA BANK', 'bank'],
        ['NOMOR REKENING', 'rekening'], ['ATAS NAMA PRIBADI', 'pribadi'], ['ATAS NAMA', 'atas_nama']] },
    mapel: { tab: 'MAPEL', kol: [['KODE MAPEL', 'kode'], ['NAMA MAPEL', 'nama'], ['KELOMPOK', 'kelompok'], ['JENJANG', 'jenjang']] },
    rombel: { tab: 'ROMBEL', awalan: '', bool: { aktif: 1 },
      kol: [['ID ROMBEL', 'id'], ['NAMA ROMBEL', 'nama'], ['PROGRAM', 'program'], ['TINGKAT', 'tingkat'], ['TUTOR', 'tutor'], ['AKTIF', 'aktif']] },
    enroll: { tab: 'ENROLL MAPEL', awalan: '', bool: { aktif: 1 },
      kol: [['ID ENROLL', 'id'], ['ROMBEL', 'rombel'], ['MAPEL', 'mapel'], ['TUTOR', 'tutor'], ['AKTIF', 'aktif'], ['DICATAT PADA', 'dicatat'],
        ['STATUS', 'status'], ['DIAJUKAN OLEH', 'diajukan']] }
  },
  URUT: ['program', 'tutor', 'mapel', 'rombel', 'enroll'],
  CACHE_MODE: 'in2_mode', PROP_MODE: 'IN2_MODE', DETIK_MODE: 60,
  PROP_SIDIK: 'IN2_SIDIK', PROP_GALAT: 'IN2_GALAT_SIDIK', PROP_UJI: 'IN2_UJI_TGL',
  PROP_SALIN_SB: 'IN2_SALIN_SB', PROP_SALIN_SHEET: 'IN2_SALIN_SHEET', PROP_SALIN_CEK: 'IN2_SALIN_CEK', CACHE_KOTOR: 'in2_kotor', MENIT_CEK_SHEET: 15,
  PESAN_RO: 'Data rombel/tutor/mapel sedang tidak bisa diubah: Supabase tidak terjangkau. Coba lagi beberapa menit lagi.'
};
var IN2_MEMO_ = { mode: null, data: null, tunda: null, oleh: '' };

// Nama tab (seperti dipakai absBaca_/simTab_) -> jenis ('rombel', ...) atau ''.
function in2Jenis_(nama) {
  for (var j in IN2.TABEL) if (IN2.TABEL[j].tab === nama) return j;
  return '';
}
function in2Hdr_(j) { return IN2.TABEL[j].kol.map(function(k) { return k[0]; }); }
function in2Kunci_(j) { return IN2.TABEL[j].kol[0][1]; }

function in2Utama_() {
  if (IN2_MEMO_.mode !== null) return IN2_MEMO_.mode;
  var c = CacheService.getScriptCache(), m = null;
  try { m = c.get(IN2.CACHE_MODE); } catch (e) {}
  if (m !== 'supabase' && m !== 'sheet') {
    var sp = PropertiesService.getScriptProperties();
    if (!bljKunci_()) m = 'sheet';
    else {
      var r = bljRpc_('induk2_sumber', {});
      if (r && r.kode === 200 && (r.data === 'supabase' || r.data === 'sheet')) { m = r.data; try { sp.setProperty(IN2.PROP_MODE, m); } catch (eP) {} }
      else m = sp.getProperty(IN2.PROP_MODE) || 'sheet';
    }
    try { c.put(IN2.CACHE_MODE, m, IN2.DETIK_MODE); } catch (eC) {}
  }
  IN2_MEMO_.mode = m === 'supabase';
  return IN2_MEMO_.mode;
}
function in2Oleh_(nama) { IN2_MEMO_.oleh = String(nama || '').slice(0, 100); }

// ---------- normalisasi ----------
function in2Nilai_(j, k, v) {
  if ((IN2.TABEL[j].bool || {})[k]) return absBenar_(v);
  return wbbTeks_(v);
}
// Baris tabel (Sheet atau maya) -> objek {kolom: nilai} (kolom yang tidak ada di tab tidak diisi).
function in2Objek_(j, t, row) {
  var o = {};
  IN2.TABEL[j].kol.forEach(function(k) { var i = t.h[k[0]]; if (i !== undefined) o[k[1]] = in2Nilai_(j, k[1], row[i]); });
  return o;
}
// Isi kelima tab dalam bentuk kiriman (tanpa baris kosong / ID ganda). tabel = {jenis: t} opsional.
function in2Data_(tabel) {
  var out = {};
  IN2.URUT.forEach(function(j) {
    var t = (tabel && tabel[j]) || absBaca_(IN2.TABEL[j].tab), kunci = in2Kunci_(j), ada = {}, baris = [];
    for (var i = 1; i < t.v.length; i++) {
      var o = in2Objek_(j, t, t.v[i]);
      if (!o[kunci] || ada[o[kunci]]) continue;
      ada[o[kunci]] = true;
      baris.push(o);
    }
    out[j] = baris;
  });
  return out;
}
// Isi induk2_semua -> bentuk yang sama dengan in2Data_.
function in2Normal_(d) {
  var out = {};
  IN2.URUT.forEach(function(j) {
    out[j] = (d[j] || []).map(function(x) {
      var o = {};
      IN2.TABEL[j].kol.forEach(function(k) { var v = x[k[1]]; o[k[1]] = (IN2.TABEL[j].bool || {})[k[1]] ? v === true : wbuIsi_(v); });
      return o;
    });
  });
  return out;
}
// Bandingkan per kolom. Hasil {cocok, selisih, contoh}
function in2Banding_(a, b) {
  var cocok = 0, selisih = 0, contoh = [];
  var catat = function(j, id, nama, beda) { selisih++; if (contoh.length < 20) contoh.push({ jenis: j, id: id, nama: nama || '', beda: beda.slice(0, 5) }); };
  IN2.URUT.forEach(function(j) {
    var kunci = in2Kunci_(j), peta = {};
    (b[j] || []).forEach(function(x) { peta[x[kunci]] = x; });
    (a[j] || []).forEach(function(x) {
      var y = peta[x[kunci]], beda = [];
      if (!y) beda.push('tidak ada di Supabase');
      else IN2.TABEL[j].kol.forEach(function(k) { if (String(x[k[1]]) !== String(y[k[1]])) beda.push(k[1] + ': "' + x[k[1]] + '" ≠ "' + y[k[1]] + '"'); });
      if (y) delete peta[x[kunci]];
      if (beda.length) catat(j, x[kunci], x.nama, beda); else cocok++;
    });
    Object.keys(peta).forEach(function(id) { catat(j, id, peta[id].nama, ['tidak ada di Sheet']); });
  });
  return { cocok: cocok, selisih: selisih, contoh: contoh };
}
function in2Jumlah_(d) { return IN2.URUT.reduce(function(n, j) { return n + (d[j] || []).length; }, 0); }

// ---------- bayangan (sakelar mati) ----------
function in2Kirim_(paksa) {
  if (!bljKunci_()) return null;
  if (in2Utama_()) return 'utama';
  var sp = PropertiesService.getScriptProperties(), d = in2Data_(), sd = aisSidik_(JSON.stringify(d));
  if (!paksa && sp.getProperty(IN2.PROP_SIDIK) === sd) return 'sama';
  var r = bljRpc_('induk2_bayangan_set', { p_data: d });
  if (!r || r.kode !== 200 || !r.data) {
    try { pmlCatatGalat_('pemicu', 'in2Kirim_', 'HTTP ' + (r && r.kode) + ' ' + JSON.stringify(r && r.data).slice(0, 300), '', '', ''); } catch (eL) {}
    return 'gagal';
  }
  if (r.data.utama) return 'utama';
  sp.setProperty(IN2.PROP_SIDIK, sd);
  var galat = r.data.galat || [];
  if (galat.length) {
    var sg = aisSidik_(JSON.stringify(galat)) + '|' + absHariIni_();
    if (sp.getProperty(IN2.PROP_GALAT) !== sg) {
      sp.setProperty(IN2.PROP_GALAT, sg);
      try {
        pmlCatatGalat_('pemicu', 'in2Kirim_', galat.length + ' baris rombel/tutor/mapel/enroll tidak bisa masuk Supabase (aturan relasi / unik)',
          galat.slice(0, 10).map(function(g) { return g.tabel + ' ' + g.id + (g.nama ? ' ' + g.nama : '') + ': ' + g.galat; }).join('\n'), '', '');
      } catch (eG) {}
    }
  }
  return { jumlah: r.data.jumlah, galat: galat.length, dilewati: r.data.dilewati };
}
function in2Paritas_(d) {
  var r = bljRpc_('induk2_semua', {});
  if (!r || r.kode !== 200 || !r.data) return null;
  d = d || in2Data_();
  var sb = in2Normal_(r.data), b = in2Banding_(d, sb);
  var hasil = { jumlahSheet: in2Jumlah_(d), jumlahSb: in2Jumlah_(sb), cocok: b.cocok, selisih: b.selisih, contoh: b.contoh };
  bljRpc_('induk2_paritas_catat', { p_isi: hasil });
  return hasil;
}
// Dipanggil iksPemicu_
function in2Pemicu_() {
  if (in2Utama_()) {
    try { return { salin: in2Salin_(false) }; } catch (eS) { try { pmlCatatGalat_('pemicu', 'in2Salin_', String(eS && eS.message || eS), eS && eS.stack, '', ''); } catch (eL) {} return { salin: 'gagal' }; }
  }
  var h = { kirim: in2Kirim_(false) };
  try {
    var sp = PropertiesService.getScriptProperties(), hari = absHariIni_();
    if (h.kirim !== 'gagal' && h.kirim !== null && sp.getProperty(IN2.PROP_UJI) !== hari && Number(Utilities.formatDate(new Date(), 'Asia/Jakarta', 'H')) >= 1) {
      var p = in2Paritas_();
      if (p) { sp.setProperty(IN2.PROP_UJI, hari); h.paritas = { cocok: p.cocok, selisih: p.selisih }; }
    }
  } catch (eP) { try { pmlCatatGalat_('pemicu', 'in2Paritas_', String(eP && eP.message || eP), eP && eP.stack, '', ''); } catch (eL2) {} }
  return h;
}

// ---------- baca (sakelar hidup) ----------
function in2Baca_(nama) {
  if (!IN2_MEMO_.data) in2Muat_();
  return IN2_MEMO_.data[in2Jenis_(nama)];
}
function in2Muat_() {
  var r = bljRpc_('induk2_semua', {}), data = {};
  if (r && r.kode === 200 && r.data && Array.isArray(r.data.rombel)) {
    var sb = in2Normal_(r.data);
    IN2.URUT.forEach(function(j) {
      data[j] = in2Tabel_(j, in2Hdr_(j), sb[j].map(function(x) { return IN2.TABEL[j].kol.map(function(k) { return x[k[1]]; }); }), false);
    });
  } else {
    try { pmlCatatGalat_('server', 'in2Muat_', 'induk2_semua gagal (HTTP ' + (r && r.kode) + '): rombel/tutor/mapel dibaca dari salinan Sheet, penulisan ditolak', '', '', ''); } catch (eL) {}
    IN2.URUT.forEach(function(j) { data[j] = in2DariSheet_(j, true); });
  }
  IN2_MEMO_.data = data;
}
function in2Tabel_(j, hdr, rows, ro) {
  var t = { v: [hdr.slice()].concat(rows), h: {} };
  hdr.forEach(function(x, i) { t.h[String(x).trim().toUpperCase()] = i; });
  t.sh = in2Lembar_(j, t, ro);
  return t;
}
function in2DariSheet_(j, ro) {
  var sh = simSs_().getSheetByName(simNamaTab_(IN2.TABEL[j].tab));
  var v = sh && sh.getLastRow() >= 1 ? sh.getDataRange().getValues() : [in2Hdr_(j)];
  return in2Tabel_(j, v[0].map(function(x) { return String(x).trim(); }), v.slice(1), ro);
}

// ---------- lembar tiruan ----------
function in2Lembar_(j, t, ro) {
  var nama = simNamaTab_(IN2.TABEL[j].tab);
  var lebar = function() { return t.v[0].length; };
  var sh = {
    _in2: j,
    getName: function() { return nama; },
    getParent: function() { return simSs_(); },
    getLastRow: function() { return t.v.length; },
    getLastColumn: lebar, getMaxColumns: lebar,
    getMaxRows: function() { return t.v.length + 1000; },
    getFrozenRows: function() { return 1; },
    setFrozenRows: function() { return sh; }, autoResizeColumns: function() { return sh; }, setColumnWidth: function() { return sh; },
    getDataRange: function() { return rentang(1, 1, t.v.length, lebar()); },
    getRange: function(a, b, c, d) {
      if (typeof a !== 'number') throw new Error('Data induk (Supabase): getRange hanya menerima nomor baris/kolom.');
      return rentang(a, b, c || 1, d || 1);
    },
    appendRow: function(row) { in2Tulis_(j, t, ro, t.v.length + 1, 1, [row]); return sh; },
    deleteRow: function(n) { in2Hapus_(j, t, ro, [n]); return sh; },
    deleteRows: function(n, k) { var a = []; for (var i = 0; i < k; i++) a.push(n + i); in2Hapus_(j, t, ro, a); return sh; },
    insertColumnAfter: function() { throw new Error('Kolom ' + nama + ' tidak bisa ditambah: data tersimpan di Supabase.'); },
    clear: function() { throw new Error(nama + ' tidak bisa dikosongkan.'); }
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
          for (var k = 0; k < nc; k++) { var x = row[c - 1 + k]; o.push(x === undefined ? '' : x); }
          out.push(o);
        }
        return out;
      },
      getValue: function() { return g.getValues()[0][0]; },
      getDisplayValues: function() { return g.getValues().map(function(row) { return row.map(function(x) { return x === true ? 'TRUE' : (x === false ? 'FALSE' : (x instanceof Date ? sTeks_(x) : String(x))); }); }); },
      getDisplayValue: function() { return g.getDisplayValues()[0][0]; },
      setValues: function(vals) { in2Tulis_(j, t, ro, r, c, vals); return g; },
      setValue: function(x) { in2Tulis_(j, t, ro, r, c, [[x]]); return g; },
      clearContent: function() {
        var vals = [];
        for (var i = 0; i < nr; i++) { var o = []; for (var k = 0; k < nc; k++) o.push(''); vals.push(o); }
        in2Tulis_(j, t, ro, r, c, vals);
        return g;
      }
    };
    ['setNumberFormat', 'setNumberFormats', 'setFontWeight', 'setFontWeights', 'setBackground', 'setHorizontalAlignment', 'setWrap', 'setFontColor', 'insertCheckboxes']
      .forEach(function(k) { g[k] = function() { return g; }; });
    return g;
  }
  return sh;
}

// Satu baris (lama -> baru) menjadi satu operasi induk2_tulis. null = tidak berubah.
function in2Operasi_(j, t, lama, row) {
  var kunci = in2Kunci_(j), iId = t.h[IN2.TABEL[j].kol[0][0]], o = in2Objek_(j, t, row), isi = {};
  delete o[kunci];
  if (!lama) {
    var adaIsi = Object.keys(o).some(function(k) { return o[k] !== '' && o[k] !== false; });
    var id = wbbTeks_(row[iId]);
    if (!adaIsi && !id) return null;
    if (!id) {
      if (IN2.TABEL[j].awalan === undefined) throw new Error(IN2.TABEL[j].kol[0][0] + ' wajib diisi.');
      id = IN2.TABEL[j].awalan + absId_();
      row[iId] = id;
    }
    var sel = {};
    IN2.TABEL[j].kol.forEach(function(kv) { var i = t.h[kv[0]]; sel[kv[1]] = i === undefined ? '' : row[i]; });
    Object.keys(o).forEach(function(k) {   // sel kosong (termasuk boolean) -> nilai bawaan Supabase
      if (o[k] !== '' && !(sel[k] === '' || sel[k] === null || sel[k] === undefined)) isi[k] = o[k];
    });
    return { tabel: j, aksi: 'simpan', id: id, isi: isi };
  }
  var idL = wbbTeks_(lama[iId]);
  if (wbbTeks_(row[iId]) !== idL) throw new Error(IN2.TABEL[j].kol[0][0] + ' tidak bisa diubah.');
  var a = in2Objek_(j, t, lama);
  Object.keys(o).forEach(function(k) { if (a[k] !== o[k]) isi[k] = o[k]; });
  if (!Object.keys(isi).length) return null;
  return { tabel: j, aksi: 'simpan', id: idL, isi: isi };
}
function in2Tulis_(j, t, ro, r, c, vals) {
  if (ro) throw new Error(IN2.PESAN_RO);
  var kerja = [];
  (vals || []).forEach(function(nilai, i) {
    var b = r + i;
    if (b === 1) {
      var beda = (nilai || []).some(function(x, k) { return String(x).trim().toUpperCase() !== String(t.v[0][c - 1 + k] === undefined ? '' : t.v[0][c - 1 + k]).trim().toUpperCase(); });
      if (beda) throw new Error('Judul kolom ' + IN2.TABEL[j].tab + ' tidak bisa diubah.');
      return;
    }
    var lama = b <= t.v.length ? t.v[b - 1] : null, row = lama ? lama.slice() : t.v[0].map(function() { return ''; });
    (nilai || []).forEach(function(x, k) { if (c - 1 + k < row.length) row[c - 1 + k] = x instanceof Date ? sTeks_(x) : x; });
    var op = in2Operasi_(j, t, lama, row);
    if (op) kerja.push({ b: b, row: row, op: op });
  });
  if (!kerja.length) return;
  var terapkan = function(k) {
    var rapi = k.row.map(function(x, i) { var kol = IN2.TABEL[j].kol.filter(function(q) { return t.h[q[0]] === i; })[0]; return kol ? in2Nilai_(j, kol[1], x) : x; });
    if (k.b <= t.v.length) t.v[k.b - 1] = rapi; else t.v.push(rapi);
  };
  if (IN2_MEMO_.tunda) { kerja.forEach(function(k) { terapkan(k); in2Antre_(k.op); }); return; }
  var hasil = in2KirimOp_(kerja.map(function(k) { return k.op; })), galat = [];
  kerja.forEach(function(k, i) { var h = hasil[i] || {}; if (h.ok) terapkan(k); else galat.push(h.galat || 'gagal'); });
  if (galat.length) throw new Error(galat.join(' · '));
}
function in2Hapus_(j, t, ro, daftar) {
  if (ro) throw new Error(IN2.PESAN_RO);
  var iId = t.h[IN2.TABEL[j].kol[0][0]], ops = [], baris = [];
  daftar.forEach(function(b) {
    if (b < 2 || b > t.v.length) return;
    baris.push(b);
    var id = wbbTeks_(t.v[b - 1][iId]);
    if (id) ops.push({ tabel: j, aksi: 'hapus', id: id });
  });
  if (ops.length) {
    if (IN2_MEMO_.tunda) ops.forEach(in2Antre_);
    else {
      var galat = in2KirimOp_(ops).filter(function(h) { return !h.ok; }).map(function(h) { return h.galat || 'gagal'; });
      if (galat.length) throw new Error(galat.join(' · '));
    }
  }
  baris.sort(function(a, b) { return b - a; }).forEach(function(b) { t.v.splice(b - 1, 1); });
}

// ---------- kirim ----------
function in2KirimOp_(ops) {
  var r = bljRpc_('induk2_tulis', { p_oleh: IN2_MEMO_.oleh || 'Apps Script', p_item: ops });
  if (!r || r.kode !== 200 || !Array.isArray(r.data)) {
    var pesan = r && r.data && (r.data.message || r.data.hint) ? String(r.data.message || r.data.hint) : 'HTTP ' + (r && r.kode);
    try { pmlCatatGalat_('server', 'in2KirimOp_', 'induk2_tulis gagal: ' + pesan, JSON.stringify(ops).slice(0, 500), '', ''); } catch (eL) {}
    throw new Error('Data tidak tersimpan (Supabase: ' + pesan + '). Coba lagi.');
  }
  try { CacheService.getScriptCache().put(IN2.CACHE_KOTOR, '1', 21600); } catch (eC) {}
  return r.data;
}
function in2Tunda_() { if (!IN2_MEMO_.tunda) IN2_MEMO_.tunda = []; }
function in2Antre_(op) {
  var q = IN2_MEMO_.tunda, akhir = null;
  for (var i = q.length - 1; i >= 0; i--) if (q[i].tabel === op.tabel && q[i].id === op.id) { akhir = q[i]; break; }
  if (akhir && akhir.aksi === 'simpan' && op.aksi === 'simpan') { Object.keys(op.isi).forEach(function(k) { akhir.isi[k] = op.isi[k]; }); return; }
  q.push(op);
}
// Kirim antrean. lunak=true: penolakan dicatat ke Log Galat, tidak dilempar.
function in2Kirim2_(lunak) {
  var q = IN2_MEMO_.tunda;
  IN2_MEMO_.tunda = null;
  if (!q || !q.length) return 0;
  var galat = [];
  for (var i = 0; i < q.length; i += 200) {
    var bagian = q.slice(i, i + 200), hasil;
    try { hasil = in2KirimOp_(bagian); } catch (e) { IN2_MEMO_.data = null; throw e; }
    hasil.forEach(function(h, k) { if (!h.ok) galat.push(bagian[k].tabel + ' ' + (h.id || bagian[k].id) + ': ' + (h.galat || 'gagal')); });
  }
  if (galat.length) {
    IN2_MEMO_.data = null;
    if (lunak) {
      try { pmlCatatGalat_('pemicu', 'in2Kirim2_', galat.length + ' perubahan rombel/tutor/mapel ditolak Supabase', galat.slice(0, 10).join('\n'), '', ''); } catch (eL) {}
      return q.length - galat.length;
    }
    throw new Error(galat.length + ' perubahan ditolak: ' + galat.slice(0, 5).join(' · ') + (galat.length > 5 ? ' …' : ''));
  }
  return q.length;
}
function in2Batal_() { if (IN2_MEMO_.tunda) { IN2_MEMO_.tunda = null; IN2_MEMO_.data = null; } }
// absLupakan_: kirim antrean yang tertinggal lalu buang tabel maya (mode antrean tetap).
function in2Lupakan_(nama) {
  if (nama && !in2Jenis_(nama)) return;
  var antre = !!IN2_MEMO_.tunda;
  try { in2Kirim2_(); } finally { IN2_MEMO_.data = null; if (antre) IN2_MEMO_.tunda = []; }
}

// ---------- salinan Supabase -> Sheet (sakelar hidup) ----------
function in2SidikSheet_() {
  var tb = {};
  IN2.URUT.forEach(function(j) { tb[j] = in2DariSheet_(j, true); });
  return aisSidik_(JSON.stringify(in2Data_(tb)));
}
function in2TulisSheet_(j, rows) {
  var ss = simSs_(), nama = simNamaTab_(IN2.TABEL[j].tab), sh = ss.getSheetByName(nama) || ss.insertSheet(nama), hdr = in2Hdr_(j);
  var lebar = Math.max(hdr.length, sh.getLastColumn()), n = sh.getLastRow();
  if (n > 1) sh.getRange(2, 1, n - 1, lebar).clearContent();
  if (sh.getLastColumn() > hdr.length) sh.getRange(1, hdr.length + 1, 1, sh.getLastColumn() - hdr.length).clearContent();
  sh.getRange(1, 1, 1, hdr.length).setValues([hdr]).setFontWeight('bold');
  if (rows.length) {
    IN2.TABEL[j].kol.forEach(function(k, i) { if (!(IN2.TABEL[j].bool || {})[k[1]]) sh.getRange(2, i + 1, rows.length, 1).setNumberFormat('@'); });
    sh.getRange(2, 1, rows.length, hdr.length).setValues(rows);
  }
  try { sh.setFrozenRows(1); } catch (e) {}
}
function in2Salin_(paksa) {
  if (!in2Utama_()) return null;
  var r = bljRpc_('induk2_semua', {});
  if (!r || r.kode !== 200 || !r.data || !Array.isArray(r.data.rombel)) return 'gagal';
  var sp = PropertiesService.getScriptProperties(), sb = in2Normal_(r.data), sdSb = aisSidik_(JSON.stringify(sb));
  var lamaSb = sp.getProperty(IN2.PROP_SALIN_SB), lamaSheet = sp.getProperty(IN2.PROP_SALIN_SHEET), cek = Number(sp.getProperty(IN2.PROP_SALIN_CEK) || 0), kini = Date.now();
  var kotor = null;
  try { kotor = CacheService.getScriptCache().get(IN2.CACHE_KOTOR); } catch (eC) {}
  if (!paksa && lamaSb === sdSb && !kotor && kini - cek < IN2.MENIT_CEK_SHEET * 60000) return 'sama';
  var tb = {};
  IN2.URUT.forEach(function(j) { tb[j] = in2DariSheet_(j, true); });
  var asli = in2Data_(tb), sdSheet = aisSidik_(JSON.stringify(asli));
  sp.setProperty(IN2.PROP_SALIN_CEK, String(kini));
  if (!paksa && lamaSb === sdSb && lamaSheet === sdSheet) { try { CacheService.getScriptCache().remove(IN2.CACHE_KOTOR); } catch (eR) {} return 'sama'; }
  var edit = 0;
  if (lamaSheet !== sdSheet) {
    var beda = in2Banding_(asli, sb);
    edit = beda.selisih;
    if (lamaSheet && edit) {
      try {
        pmlCatatGalat_('pemicu', 'in2Salin_', edit + ' perubahan langsung di tab ROMBEL/TUTOR/MAPEL/ENROLL MAPEL/PROGRAM ditimpa dari Supabase. Ubah lewat aplikasi.',
          beda.contoh.slice(0, 10).map(function(c) { return c.jenis + ' ' + c.id + ' ' + c.nama + ': ' + c.beda.join('; '); }).join('\n'), '', '');
      } catch (eL) {}
    }
  }
  IN2.URUT.forEach(function(j) { in2TulisSheet_(j, sb[j].map(function(x) { return IN2.TABEL[j].kol.map(function(k) { return x[k[1]]; }); })); });
  try { SpreadsheetApp.flush(); } catch (eF) {}
  sp.setProperty(IN2.PROP_SALIN_SB, sdSb);
  sp.setProperty(IN2.PROP_SALIN_SHEET, in2SidikSheet_());
  try { CacheService.getScriptCache().remove(IN2.CACHE_KOTOR); } catch (eR2) {}
  var n = {};
  IN2.URUT.forEach(function(j) { n[j] = sb[j].length; });
  return { jumlah: n, editLangsung: edit };
}

// Editor: sakelar mati -> kirim paksa + uji kesamaan; sakelar hidup -> salin paksa.
function in2Uji() {
  try { CacheService.getScriptCache().remove(IN2.CACHE_MODE); } catch (e) {}
  IN2_MEMO_.mode = null;
  var h = { utama: in2Utama_() };
  if (h.utama) h.salin = in2Salin_(true);
  else {
    h.kirim = in2Kirim_(true);
    var p = in2Paritas_();
    h.paritas = p && { jumlahSheet: p.jumlahSheet, jumlahSb: p.jumlahSb, cocok: p.cocok, selisih: p.selisih, contoh: p.contoh.slice(0, 5) };
  }
  Logger.log(JSON.stringify(h));
  return h;
}
