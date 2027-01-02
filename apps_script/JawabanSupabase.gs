// =====================================================================
// Rancangan 07: tab Jawaban (jawaban siswa + nilai diskusi) dengan public.bl_jawaban sebagai sumber utama.
// Sakelar: 'jwb' di private.konfig induk2_sumber_tabel. Bila menyala:
// - getSheet('Jawaban') memberi lembar tiruan yang isinya dari RPC jw_baca. Teks jawaban dipotong (JWB.POTONG) karena
//   hampir semua pembaca hanya perlu nilai, waktu, dan awalan; yang perlu teks utuh memakai jwSheet_(idMapel, nama);
// - setValue/setValues/appendRow/deleteRows menjadi RPC jw_ubah yang HANYA membawa kolom yang berubah
//   (kunci: ID Materi + Nama Siswa), jadi kiriman siswa pada saat yang sama tidak tertimpa;
// - sinkron Sheet -> bl_jawaban berhenti (bljMentah_ & bl_sinkron);
// - Sheet hanya salinan cadangan, ditulis ulang sekali sehari sesudah sinkron penuh (jwSalin_).
// =====================================================================

var JWB = { JENIS: 'jwb', TAB: 'Jawaban', POTONG: 200, MEMO_MS: 10000, MAKS_KIRIM: 2000, BAGIAN: 6, BAGIAN_PENUH: 12,
  // nama kolom -> kunci RPC
  KOL: [['ID Rombel', 'r'], ['ID Mapel', 'm'], ['Nama Mapel', 'nm'], ['ID Materi', 'id'], ['Judul Materi', 'jd'], ['Jenis', 'je'], ['Nama Siswa', 'nama'],
    ['Jawaban', 'jw'], ['Nilai', 'nl'], ['Waktu Kirim', 'wm'], ['Komentar Tutor', 'ko'], ['Dinilai Oleh', 'pe'], ['Waktu Dinilai', 'wn']] };
var JWB_MEMO_ = {};

function jwUtama_() {
  try { return typeof in2Mode_ === 'function' && !!in2Mode_()[JWB.JENIS]; } catch (e) { return false; }
}
function jwLupakan_() { JWB_MEMO_ = {}; }

function jwRpc_(fn, isi, baca) {
  var r = baca ? bljRpcBaca_(fn, isi) : bljRpc_(fn, isi);
  if (!r || r.kode !== 200) throw new Error('Data jawaban tidak dapat diproses (' + fn + ', HTTP ' + (r && r.kode) + '). Coba lagi.');
  return r.data;
}

// Nilai sel seperti yang dibaca dari Spreadsheet: angka tetap angka, waktu menjadi Date.
function jwSel_(kunci, x) {
  if (x === null || x === undefined) return '';
  if (kunci === 'wm') return Number(x) > 0 ? new Date(Number(x)) : '';
  if (kunci === 'nl') return /^-?\d+(\.\d+)?$/.test(String(x)) ? Number(x) : String(x);
  if (kunci === 'wn') { var m = /^(\d{4}-\d{2}-\d{2}) (\d{2}:\d{2}:\d{2})$/.exec(String(x)); return m ? new Date(m[1] + 'T' + m[2] + '+07:00') : String(x); }
  return String(x);
}
// Sebaliknya: isi sel -> nilai RPC.
function jwKirimSel_(kunci, x) {
  if (kunci === 'wm') { var w = x instanceof Date ? x.getTime() : (x ? new Date(String(x)).getTime() : 0); return isNaN(w) ? 0 : w; }
  if (kunci === 'id' || kunci === 'r' || kunci === 'm') return sTeks_(x).trim();
  return String(riwayatPrim_(x));
}
function jwHeader_() { return JWB.KOL.map(function(k) { return k[0]; }); }
function jwBaris_(x) { return JWB.KOL.map(function(k, i) { return jwSel_(k[1], x[i]); }); }

// saring: { m: ID Mapel, k: nama ternormalisasi, penuh: true = teks jawaban utuh }
function jwBaca_(saring) {
  if (!saring.m && !saring.k) {   // v1.211.0: seluruh tabel dibaca per bagian (SQL 36). Urutan: waktu kirim, ID materi, nama
    var d = bljRpcBagian_('jw_baca_bagian', { p_potong: saring.penuh ? null : JWB.POTONG }, saring.penuh ? JWB.BAGIAN_PENUH : JWB.BAGIAN);
    if (!d) throw new Error('Data jawaban tidak dapat dibaca. Coba lagi.');
    var u = function(a, b) { return a < b ? -1 : a > b ? 1 : 0; };
    return d.sort(function(a, b) { return (Number(a[9]) || 0) - (Number(b[9]) || 0) || u(String(a[3]), String(b[3])) || u(String(a[6]), String(b[6])); });
  }
  return jwRpc_('jw_baca', { p_mapel: saring.m || null, p_kunci: saring.k || null, p_potong: saring.penuh ? null : JWB.POTONG }, true) || [];
}
function jwLembar_(saring) {
  var kk = [saring.m || '', saring.k || '', saring.penuh ? 1 : 0].join('|'), ada = JWB_MEMO_[kk];
  if (ada && Date.now() - ada.t < JWB.MEMO_MS) return ada.sh;
  var sh = jwTiruan_(jwBaca_(saring), !!saring.penuh);
  JWB_MEMO_[kk] = { t: Date.now(), sh: sh };
  return sh;
}
// Lembar untuk getSheet('Jawaban') (ringkas) dan in2LembarUntuk_('Jawaban') (utuh: arsip, tahun ajaran baru, reset).
function jwSheetSemua_(penuh) { return jwLembar_({ penuh: penuh }); }
// Lembar satu mapel (opsional satu siswa) dengan teks jawaban utuh. Sakelar mati: tab Jawaban seperti biasa.
function jwSheet_(idMapel, nama) {
  if (!jwUtama_()) return getSheet(CONFIG.SHEETS.JAWABAN);
  return jwLembar_({ m: String(idMapel), k: nama ? normNama_(nama) : '', penuh: true });
}
// Banyak tulisan sel dikirim sekaligus dalam satu transaksi. Lembar biasa: dijalankan langsung.
function jwKelompok_(sh, kerja) { return sh && sh._jwb ? sh.kelompok(kerja) : kerja(); }

// Nilai ujian yang harus ditahan (syarat bayar / dispensasi) ditandai dalam transaksi yang sama, supaya tidak sempat terlihat siswa.
function jwTahan_(baris) {
  var per = {};
  baris.forEach(function(r) {
    if (sTeks_(r[5]).trim() !== 'Ujian' || sTeks_(r[8]).trim() === '') return;
    var m = sTeks_(r[1]).trim(), k = normNama_(r[6]), e = per[m + '|' + k] || (per[m + '|' + k] = { m: m, k: k, nama: String(r[6]), d: {}, j: {}, a: {}, t: [] });
    e.d[sTeks_(r[3]).trim()] = { nilai: r[8] };
  });
  var kunci = Object.keys(per), out = [];
  if (!kunci.length) return out;
  bljSaring_(per, kunci).baris.forEach(function(x) { x.t.forEach(function(id) { out.push({ m: x.m, k: x.k, id: id }); }); });
  return out;
}

function jwTiruan_(data, penuh) {
  var hdr = jwHeader_(), lebar = hdr.length, v = [hdr].concat(data.map(jwBaris_)), tunda = null, sh;
  function kosong() { return hdr.map(function() { return ''; }); }
  function ada(row) { return !!(sTeks_(row[3]).trim() && String(row[6] || '').trim()); }
  function kunci(row) { return { id: sTeks_(row[3]).trim(), nama: String(row[6]) }; }
  function teksKunci(k) { return k.id + '\n' + k.nama; }
  function samaSel(a, b) { return (a instanceof Date ? a.getTime() : a) === (b instanceof Date ? b.getTime() : b); }
  function kirim(tulis, hapus) {   // tulis: { kunci: { op, row } }
    var k = Object.keys(tulis), ops = k.map(function(x) { return tulis[x].op; }), tahan = jwTahan_(k.map(function(x) { return tulis[x].row; }));
    for (var i = 0; i < Math.max(ops.length, hapus.length); i += JWB.MAKS_KIRIM) {
      jwRpc_('jw_ubah', { p_tulis: ops.slice(i, i + JWB.MAKS_KIRIM), p_hapus: hapus.slice(i, i + JWB.MAKS_KIRIM), p_tahan: i ? [] : tahan });
    }
    Object.keys(JWB_MEMO_).forEach(function(x) { if (JWB_MEMO_[x].sh !== sh) delete JWB_MEMO_[x]; });   // salinan lain di eksekusi ini basi
  }
  function tulisBlok(r, c, vals) {
    var tulis = tunda || {}, hapus = [], baru = [];
    vals.forEach(function(baris, i) {
      var ri = r - 1 + i;
      if (ri === 0) return;   // judul kolom tetap
      var lama = ri < v.length ? v[ri] : null, row = lama ? lama.slice() : kosong();
      (baris || []).forEach(function(x, j) { if (c - 1 + j < lebar) row[c - 1 + j] = x === null || x === undefined ? '' : x; });
      baru.push([ri, row]);
      if (!ada(row)) { if (lama && ada(lama)) hapus.push(kunci(lama)); return; }
      var k = kunci(row), kk = teksKunci(k), ganti = !lama || !ada(lama) || teksKunci(kunci(lama)) !== kk;
      if (lama && ada(lama) && ganti) {
        if (!penuh) throw new Error('Jawaban (Supabase): ID materi atau nama siswa tidak dapat diganti lewat lembar ringkas.');
        hapus.push(kunci(lama));
      }
      var isi = {}, n = 0;
      JWB.KOL.forEach(function(kol, j) {
        if (kol[1] === 'id' || kol[1] === 'nama' || (!ganti && samaSel(lama[j], row[j]))) return;
        isi[kol[1]] = jwKirimSel_(kol[1], row[j]); n++;
      });
      if (!n) return;
      var op = tulis[kk] ? tulis[kk].op : { id: k.id, nama: k.nama, k: normNama_(k.nama) };
      Object.keys(isi).forEach(function(x) { op[x] = isi[x]; });
      tulis[kk] = { op: op, row: row };
    });
    if (hapus.length && tunda) throw new Error('Jawaban (Supabase): penghapusan tidak dapat digabung dengan tulisan berkelompok.');
    if (!tunda && (Object.keys(tulis).length || hapus.length)) kirim(tulis, hapus);
    baru.forEach(function(x) { while (v.length < x[0]) v.push(kosong()); v[x[0]] = x[1]; });   // sesudah tersimpan
  }
  function hapusBaris(n, k, kosongkan) {
    var awal = Math.max(1, n - 1), akhir = Math.min(v.length, n - 1 + k), hapus = [];
    for (var i = awal; i < akhir; i++) if (ada(v[i])) hapus.push(kunci(v[i]));
    if (hapus.length) kirim({}, hapus);   // per kunci: kiriman siswa yang baru masuk tidak ikut terhapus
    if (kosongkan) { for (var j = awal; j < akhir; j++) v[j] = kosong(); }
    else if (akhir > awal) v.splice(awal, akhir - awal);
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
      clearContent: function() {
        if (c > 1 || nc < lebar) { var b = []; for (var i = 0; i < nr; i++) { var s = []; for (var j = 0; j < nc; j++) s.push(''); b.push(s); } tulisBlok(r, c, b); return g; }
        hapusBaris(r, nr, true); return g;
      },
      setNumberFormat: function() { return g; }, setFontWeight: function() { return g; }
    };
    return g;
  }
  sh = {
    _in2: true, _jwb: true, _penuh: penuh,
    getName: function() { return JWB.TAB; },
    getDataRange: function() { return { getValues: function() { return v.map(function(x) { return x.slice(); }); } }; },
    getLastRow: function() { return v.length; },
    getLastColumn: function() { return lebar; },
    getMaxRows: function() { return v.length + 1000; },
    getMaxColumns: function() { return lebar; },
    getRange: function(a, b, c, d) {
      if (typeof a !== 'number') throw new Error('Jawaban (Supabase): rentang bergaya A1 tidak didukung.');
      return rentang(a, b, c, d);
    },
    appendRow: function(row) { tulisBlok(v.length + 1, 1, [row]); return sh; },
    deleteRow: function(n) { hapusBaris(n, 1); return sh; },
    deleteRows: function(n, k) { hapusBaris(n, k); return sh; },
    setFrozenRows: function() { return sh; },
    kelompok: function(kerja) {
      if (tunda) return kerja();
      var semula = v.slice(), hasil, kumpul;   // baris selalu diganti utuh (tidak diubah di tempat), jadi salinan dangkal cukup
      tunda = {};
      try {
        try { hasil = kerja(); kumpul = tunda; } finally { tunda = null; }
        if (Object.keys(kumpul).length) kirim(kumpul, []);
      } catch (e) { v.length = 0; semula.forEach(function(x) { v.push(x); }); throw e; }   // gagal: tidak ada yang tersimpan, isi lembar kembali
      return hasil;
    }
  };
  return sh;
}

// Ganti nama/rombel siswa (idsPindahJejak_). Bila identitas tujuan sudah punya jawaban untuk materi itu, jawaban lama
// dibiarkan pada nama lama supaya tidak ada yang tertimpa. Hasil: jumlah jawaban yang dipindah.
function jwPindahJejak_(dari, ke) {
  var h = jwRpc_('jw_pindah', { p_kunci: normNama_(dari.nama), p_rombel: String(dari.rombel), p_nama: String(ke.nama), p_kunci_baru: normNama_(ke.nama), p_rombel_baru: String(ke.rombel) });
  jwLupakan_();
  if (h && h.lewat) { try { pmlCatatGalat_('server', 'jwPindahJejak_', h.lewat + ' jawaban tidak dipindah: identitas tujuan sudah punya jawaban untuk diskusi yang sama', '', '', ''); } catch (e) {} }
  return Number(h && h.pindah) || 0;
}

// Cadangan harian: bl_jawaban -> tab Jawaban di Spreadsheet.
function jwSalin_() {
  if (!jwUtama_()) return null;
  var rows = jwBaca_({ penuh: true }).map(jwBaris_), lebar = JWB.KOL.length;
  var ss = SpreadsheetApp.getActiveSpreadsheet(), sh = ss.getSheetByName(JWB.TAB) || ss.insertSheet(JWB.TAB), akhir = sh.getLastRow();
  if (!rows.length && akhir > 1) { pmlCatatGalat_('pemicu', 'jwSalin_', 'Supabase mengembalikan 0 jawaban; cadangan di Spreadsheet tidak diubah', '', '', ''); return 0; }
  sh.getRange(1, 1, 1, lebar).setValues([jwHeader_()]);
  // sel teks yang tampak seperti rumus disimpan harfiah; batas satu sel Spreadsheet 50.000 karakter
  rows = rows.map(function(r) { return r.map(function(x) { return typeof x === 'string' ? (/^[=+']/.test(x) ? "'" + x : x).slice(0, 49000) : x; }); });
  for (var i = 0; i < rows.length; i += 4000) sh.getRange(i + 2, 1, Math.min(4000, rows.length - i), lebar).setValues(rows.slice(i, i + 4000));
  if (akhir > rows.length + 1) sh.getRange(rows.length + 2, 1, akhir - rows.length - 1, lebar).clearContent();
  return rows.length;
}

// Sesudah sinkron penuh (sakelar mati): isi tab Jawaban vs bl_jawaban. 'jwb_sama' = sakelar aman dinyalakan.
// Baris ganda di Spreadsheet (materi & nama sama) dihitung sekali, yang terakhir dipakai, sama seperti sinkronnya.
function jwBanding_(per) {
  if (jwUtama_()) return null;
  var sb = {}, beda = [], teks = function(r, m, nl, jw, wm, ko, pe) { return bljSidik_({ d: [r, m, nl, jw, Number(wm) || 0, ko, pe] }); };
  jwBaca_({ penuh: true }).forEach(function(x) { sb[x[3] + '|' + x[6]] = teks(x[0], x[1], x[8], x[7], x[9], x[10], x[11]); });
  Object.keys(per).forEach(function(k) {
    Object.keys(per[k].j).forEach(function(n) {
      var j = per[k].j[n];
      if (!j.id) return;
      if (sb[n] !== teks(j.r, per[k].m, j.nl, j.jw, j.wm, j.ko, j.pe)) beda.push((sb[n] ? 'beda ' : 'hanya Sheet ') + n);
      delete sb[n];
    });
  });
  beda = beda.concat(Object.keys(sb).map(function(n) { return 'hanya Supabase ' + n; }));
  opsCatat_('banding', beda.length ? 'jwb_beda' : 'jwb_sama', beda.length);
  if (beda.length) pmlCatatGalat_('pemicu', 'jwBanding_', beda.length + ' jawaban beda antara Sheet dan Supabase', beda.slice(0, 5).join('; '), '', '');
  return beda.length;
}

// Editor: tulis cadangan sekarang juga (wajib dijalankan sebelum sakelar dimatikan lagi).
function jwSalinSekarang() { var n = jwSalin_(); Logger.log(String(n)); return n; }
