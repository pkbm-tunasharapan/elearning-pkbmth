// UL1 (v1.119.0): sesi, hasil, dan akses ujian juga disimpan di Supabase (uj_sesi, uj_hasil, uj_akses) sebagai
// langkah memindahkan sumber utama ujian dari Spreadsheet. Tahap ini BAYANGAN: aksi ujian lewat Supabase menulis tabel
// itu sendiri (pemicu bl_antrean_ul), dan setiap perubahan di sheet (jalur Apps Script lama, tindakan staf, salinan
// antrean) disalin per siswa lewat ul_salin. Salinan penuh sekali semalam menutup celah. Belum ada yang membaca tabel ini.

var UL = { CACHE: 'ul_tanda', CACHE_DETIK: 21600, PROP_PENUH: 'UL_PENUH', POTONG: 250, POTONG_SISWA: 25 };
var UL_TANDA_ = {};

// Tandai siswa yang data ujiannya (sesi/hasil/akses) berubah. Murah; dikirim oleh ulKirim_.
function ulTandai_(idUjian, idRombel, nama) {
  if (!idUjian || idRombel == null || nama == null || idRombel === '*' || nama === '*') return;
  var k = String(idUjian) + '|' + String(idRombel) + '|' + String(nama);
  if (UL_TANDA_[k]) return;
  UL_TANDA_[k] = 1;
  try {   // cadangan lintas eksekusi (mis. fungsi menu staf) -> dikirim pemicu berikutnya
    var c = CacheService.getScriptCache(), a = [];
    try { a = JSON.parse(c.get(UL.CACHE) || '[]'); } catch (e0) {}
    if (a.indexOf(k) < 0 && a.length < 400) { a.push(k); c.put(UL.CACHE, JSON.stringify(a), UL.CACHE_DETIK); }
  } catch (e) {}
}

// Kirim semua siswa yang ditandai (eksekusi ini + cadangan cache). Tidak pernah melempar galat.
function ulKirim_() {
  try {
    var c = CacheService.getScriptCache(), dariCache = [];
    try { dariCache = JSON.parse(c.get(UL.CACHE) || '[]'); } catch (e0) {}
    var kunci = {};
    Object.keys(UL_TANDA_).forEach(function(k) { kunci[k] = 1; });
    dariCache.forEach(function(k) { kunci[k] = 1; });
    var daftar = Object.keys(kunci);
    if (!daftar.length) return 0;
    var siswa = daftar.map(function(k) { var b = k.split('|'); return { u: b[0], r: b[1], nama: b.slice(2).join('|') }; });
    var ok = 0;
    for (var i = 0; i < siswa.length; i += UL.POTONG_SISWA) {
      var isi = ulBahan_(siswa.slice(i, i + UL.POTONG_SISWA));
      var r = bljRpc_('ul_salin', isi);
      if (r.kode === 200) ok += siswa.slice(i, i + UL.POTONG_SISWA).length;
    }
    UL_TANDA_ = {};
    if (ok === siswa.length) {
      try {   // buang yang sudah terkirim (tanda baru dari eksekusi lain tetap)
        var kini = JSON.parse(c.get(UL.CACHE) || '[]').filter(function(k) { return !kunci[k]; });
        if (kini.length) c.put(UL.CACHE, JSON.stringify(kini), UL.CACHE_DETIK); else c.remove(UL.CACHE);
      } catch (e1) {}
    }
    return ok;
  } catch (e) { return 0; }
}

// Bahan ul_salin untuk daftar siswa [{u, r, nama}] (dibaca langsung dari sheet, tanpa memo).
function ulBahan_(siswa) {
  var ingin = {}, out = { p_siswa: [], p_sesi: [], p_hasil: [], p_akses: [] };
  siswa.forEach(function(s) {
    var k = String(s.u) + '|' + String(s.r) + '|' + normNama_(s.nama);
    if (ingin[k]) return;
    ingin[k] = 1;
    out.p_siswa.push({ u: String(s.u), r: String(s.r), k: normNama_(s.nama) });
  });
  var cocok = function(u, r, nama) { return ingin[String(u) + '|' + String(r) + '|' + normNama_(nama)] === 1; };
  ulBacaSesi_().forEach(function(x) { if (cocok(x.u, x.r, x.nama)) out.p_sesi.push(x); });
  ulBacaHasil_().forEach(function(x) { if (cocok(x.u, x.r, x.nama)) out.p_hasil.push(x); });
  ulBacaAkses_().forEach(function(x) { if (cocok(x.u, x.r, x.nama)) out.p_akses.push(x); });
  return out;
}

function ulMs_(v) {
  if (v instanceof Date) return v.getTime();
  var n = ujMsTeks_(v);
  return isNaN(n) ? 0 : n;
}

// Percobaan Ujian -> [{u, r, k, nama, status, percobaan, terkunci, nilai, wm, ws}]. Baris ganda per siswa (nama beda
// huruf besar/spasi): yang kegiatannya paling akhir (waktu mulai/selesai) menang.
function ulBacaSesi_() {
  var v = getSheet(CONFIG.SHEETS.PERCOBAAN_UJIAN).getDataRange().getValues(), c = sesiCols_(), out = [], sudah = {};
  for (var i = 1; i < v.length; i++) {
    var row = v[i], u = String(row[c.idUjian - 1] || '').trim(), r = String(row[c.idRombel - 1] || '').trim(), nama = String(row[c.nama - 1] || '');
    if (!u || !r || !normNama_(nama)) continue;
    var key = u + '|' + r + '|' + normNama_(nama), wm = ulMs_(row[c.waktuMulai - 1]), ws = ulMs_(row[c.waktuSelesai - 1]);
    if (sudah[key] && Math.max(sudah[key].wm, sudah[key].ws) >= Math.max(wm, ws)) continue;
    var nilai = row[c.nilaiTotal - 1];
    sudah[key] = { u: u, r: r, k: normNama_(nama), nama: nama, status: String(row[c.status - 1] || ''),
      percobaan: Number(row[c.percobaan - 1]) || 0, terkunci: row[c.terkunci - 1] === true,
      nilai: nilai === '' || nilai === null || isNaN(Number(nilai)) ? '' : Number(nilai),
      wm: wm, ws: ws };
  }
  Object.keys(sudah).forEach(function(k) { out.push(sudah[k]); });
  return out;
}

// Hasil Ujian -> [{u, r, k, nama, ronde, jenis, nilai, maks, persen, benar, total, waktu}]; ronde ganda: yang terakhir menang.
function ulBacaHasil_() {
  var peta = {};
  ujBacaSegar_('HASIL').forEach(function(h) {
    var u = String(h['ID Ujian']), r = String(h['ID Rombel']), k = normNama_(h['Nama Siswa']);
    if (!u || !r || !k) return;
    var ronde = parseInt(h['Ronde'], 10) || 0;
    peta[u + '|' + r + '|' + k + '|' + ronde] = { u: u, r: r, k: k, nama: h['Nama Siswa'], ronde: ronde, jenis: h['Jenis'],
      nilai: h['Nilai'], maks: h['Maks'], persen: h['Persen'], benar: h['Benar'], total: h['Total'], waktu: h['Waktu'] };
  });
  return Object.keys(peta).map(function(k) { return peta[k]; });
}

function ulBacaAkses_() {
  return ujBacaSegar_('AKSES').filter(function(a) { return a['ID'] && a['ID Ujian']; }).map(function(a) {
    return { id: String(a['ID']), u: String(a['ID Ujian']), r: String(a['ID Rombel']), k: normNama_(a['Nama Siswa']), nama: a['Nama Siswa'],
      jenis: a['Jenis'], mulai: a['Mulai'], selesai: a['Selesai'], mulaiMs: ulMs_(a['Mulai']), selesaiMs: ulMs_(a['Selesai']),
      status: a['Status'], idPermohonan: a['ID Permohonan'], dibukaOleh: a['Dibuka Oleh'], waktuDibuka: a['Waktu Dibuka'], ronde: a['Ronde'] };
  });
}

// ujBaca_ tanpa memo hitung massal (UJS_MEMO_ bisa berisi salinan lama dalam satu eksekusi).
function ujBacaSegar_(kunci) {
  var memo = UJS_MEMO_;
  UJS_MEMO_ = null;
  try { return ujBaca_(kunci); } finally { UJS_MEMO_ = memo; }
}

// Salinan PENUH semua baris (editor: ulImporPenuh; pemicu: sekali semalam 01-04 WIB). Dipotong per UL.POTONG baris
// (RPC dari Apps Script dibatasi 3 detik).
function ulSalinPenuh_() {
  var t0 = Date.now(), sesi = ulBacaSesi_(), hasil = ulBacaHasil_(), akses = ulBacaAkses_(), gagal = 0, kirim = function(isi) {
    var r = bljRpc_('ul_salin', isi);
    if (r.kode !== 200) gagal++;
  };
  for (var i = 0; i < sesi.length; i += UL.POTONG) kirim({ p_siswa: [], p_sesi: sesi.slice(i, i + UL.POTONG), p_hasil: [], p_akses: [] });
  for (var j = 0; j < hasil.length; j += UL.POTONG) kirim({ p_siswa: [], p_sesi: [], p_hasil: hasil.slice(j, j + UL.POTONG), p_akses: [] });
  for (var q = 0; q < akses.length; q += UL.POTONG) kirim({ p_siswa: [], p_sesi: [], p_hasil: [], p_akses: akses.slice(q, q + UL.POTONG) });
  var info = 'sesi ' + sesi.length + ', hasil ' + hasil.length + ', akses ' + akses.length + ', potongan gagal ' + gagal + ', ' + (Date.now() - t0) + ' ms';
  if (!gagal) PropertiesService.getScriptProperties().setProperty(UL.PROP_PENUH, String(Date.now()));
  return info;
}

// Dipanggil bljPemicu: kirim tanda tertunda; salinan penuh sekali sehari 01-04 WIB.
function ulPemicu_(now, jam) {
  ulKirim_();
  var akhir = Number(PropertiesService.getScriptProperties().getProperty(UL.PROP_PENUH) || 0);
  if (jam >= 1 && jam <= 4 && now - akhir > 20 * 3600000) ulSalinPenuh_();
}

// Editor: salinan penuh sekarang (pertama kali / setelah perbaikan data).
function ulImporPenuh() {
  Logger.log('ul_salin penuh: ' + ulSalinPenuh_());
}
