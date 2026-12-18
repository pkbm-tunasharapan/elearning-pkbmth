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

// Tandai banyak siswa sekaligus: satu baca-tulis cache, bukan satu per siswa. daftar = [[idUjian, idRombel, nama]].
function ulTandaiBanyak_(daftar) {
  var baru = [];
  (daftar || []).forEach(function(x) {
    if (!x[0] || x[1] == null || x[2] == null || x[1] === '*' || x[2] === '*') return;
    var k = String(x[0]) + '|' + String(x[1]) + '|' + String(x[2]);
    if (UL_TANDA_[k]) return;
    UL_TANDA_[k] = 1;
    baru.push(k);
  });
  if (!baru.length) return;
  try {
    var c = CacheService.getScriptCache(), a = [];
    try { a = JSON.parse(c.get(UL.CACHE) || '[]'); } catch (e0) {}
    baru.forEach(function(k) { if (a.indexOf(k) < 0 && a.length < 400) a.push(k); });
    c.put(UL.CACHE, JSON.stringify(a), UL.CACHE_DETIK);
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
    try { ulLembarKirimTanda_(); } catch (eL) {}   // UL4
    if (!daftar.length) return 0;
    var siswa = daftar.map(function(k) { var b = k.split('|'); return { u: b[0], r: b[1], nama: b.slice(2).join('|') }; });
    var ok = 0, pra = siswa.length > UL.POTONG_SISWA ? { sesi: ulBacaSesi_(), hasil: ulBacaHasil_(), akses: ulBacaAkses_() } : null;   // sheet dibaca sekali
    for (var i = 0; i < siswa.length; i += UL.POTONG_SISWA) {
      var isi = ulBahan_(siswa.slice(i, i + UL.POTONG_SISWA), pra);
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
function ulBahan_(siswa, pra) {
  var ingin = {}, out = { p_siswa: [], p_sesi: [], p_hasil: [], p_akses: [] };
  siswa.forEach(function(s) {
    var k = String(s.u) + '|' + String(s.r) + '|' + normNama_(s.nama);
    if (ingin[k]) return;
    ingin[k] = 1;
    out.p_siswa.push({ u: String(s.u), r: String(s.r), k: normNama_(s.nama) });
  });
  var cocok = function(u, r, nama) { return ingin[String(u) + '|' + String(r) + '|' + normNama_(nama)] === 1; };
  (pra ? pra.sesi : ulBacaSesi_()).forEach(function(x) { if (cocok(x.u, x.r, x.nama)) out.p_sesi.push(x); });
  (pra ? pra.hasil : ulBacaHasil_()).forEach(function(x) { if (cocok(x.u, x.r, x.nama)) out.p_hasil.push(x); });
  (pra ? pra.akses : ulBacaAkses_()).forEach(function(x) { if (cocok(x.u, x.r, x.nama)) out.p_akses.push(x); });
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
  var lb = ['AJU', 'PERM', 'JDW', 'REF', 'SSM', 'SANKSI'].map(function(tab) { var k = ulLembarKirim_(tab); if (k !== 200) gagal++; return tab + ':' + k; }).join(' ') + ' KODE:' + ulKodeKirim_();
  var info = 'sesi ' + sesi.length + ', hasil ' + hasil.length + ', akses ' + akses.length + ', lembar ' + lb + ', potongan gagal ' + gagal + ', ' + (Date.now() - t0) + ' ms';
  if (!gagal) PropertiesService.getScriptProperties().setProperty(UL.PROP_PENUH, String(Date.now()));
  return info;
}

// Dipanggil bljPemicu: kirim tanda tertunda; salinan penuh sekali sehari 01-04 WIB.
function ulPemicu_(now, jam) {
  ulKirim_();
  try {   // UL4: peta mapel/enrollment/pimpinan + jadwal terhitung tiap jam (perubahan di luar fungsi ujian)
    var sp = PropertiesService.getScriptProperties(), aRef = Number(sp.getProperty('UL_REF') || 0);
    if (now - aRef > 3600000) { ulLembarKirim_('REF'); ulLembarKirim_('JDW'); ulLembarKirim_('SSM'); ulLembarKirim_('SANKSI'); ulKodeKirim_(); sp.setProperty('UL_REF', String(now)); }
  } catch (eR) {}
  var akhir = Number(PropertiesService.getScriptProperties().getProperty(UL.PROP_PENUH) || 0);
  if (jam >= 1 && jam <= 4 && now - akhir > 20 * 3600000) ulSalinPenuh_();
}

// Editor: salinan penuh sekarang (pertama kali / setelah perbaikan data).
function ulImporPenuh() {
  Logger.log('ul_salin penuh: ' + ulSalinPenuh_());
}

// ---------------------------------------------------------------- UL4: lembar ujian (AJU, PERM, JDW, REF) -> uj_lembar
var UL_LEMBAR_ = {};
function ulLembarTandai_(kunci) {
  if (kunci === 'AJU' || kunci === 'PERM') UL_LEMBAR_[kunci] = 1;
  else if (kunci === 'JADWAL') UL_LEMBAR_.JDW = 1;
}

function ulLembarBaris_(tab) {
  if (tab === 'AJU' || tab === 'PERM') {
    return ujBacaSegar_(tab).filter(function(r) { return r['ID']; }).map(function(r) {
      var o = { _k: String(r['ID']) };
      UJ.H[tab].forEach(function(h) { o[h] = r[h] === undefined || r[h] === null ? '' : String(r[h]); });
      return o;
    });
  }
  if (tab === 'JDW') {
    return ujJadwalSemua_().filter(function(j) { return j.idUjian; }).map(function(j) {
      return { _k: String(j.idUjian), idUjian: String(j.idUjian), idMapel: String(j.idMapel), kunci: j.kunci, smt: j.smt, jenis: j.jenis,
        tanggal: j.tanggal, jam: j.jam, durasi: j.durasi, kkm: j.kkm, mulaiMs: j.mulaiMs || 0, masukSampaiMs: j.masukSampaiMs || 0,
        judul: j.judulKhusus || ujJudul_(j.jenis, j.smt), mode: j.mode || '', masa: j.masa || '', slot: j.slot || '', teks: j.mulaiMs ? ujTeksWaktu_(j.mulaiMs) : '' };
    });
  }
  if (tab === 'REF') {
    var mapel = {}, enrol = {};
    mapelAktifSemua_().forEach(function(m) { mapel[String(m.idMapel)] = { namaMapel: m.namaMapel, namaRombel: m.namaRombel, idRombel: String(m.idRombel) }; });
    bacaEnrollment_().forEach(function(e) { (enrol[e.idPengguna] = enrol[e.idPengguna] || []).push(String(e.idMapel)); });
    var masa = {};
    try { muSemua_().forEach(function(m) { masa[m.id] = m.nama; }); } catch (eM) {}
    var rombel = [];
    try { rombel = ssmRombelAktif_(); } catch (eR) {}
    return [{ _k: 'mapel', peta: mapel }, { _k: 'enrol', peta: enrol }, { _k: 'pimpinan', peta: ujPimpinanAda_() }, { _k: 'masa', peta: masa }, { _k: 'rombel', daftar: rombel }];
  }
  if (tab === 'SANKSI') return [{ _k: 'cfg', peta: pwSanksi_() }];
  if (tab === 'SSM') { SSM_MEMO_.cfg = undefined; return [{ _k: 'cfg', peta: ssmBaca_() }]; }
  return [];
}

function ulLembarKirim_(tab) {
  try { return bljRpc_('ul_lembar_set', { p_tab: tab, p_baris: ulLembarBaris_(tab), p_penuh: true }).kode; } catch (e) { return 0; }
}

function ulLembarKirimTanda_() {
  var t = Object.keys(UL_LEMBAR_);
  UL_LEMBAR_ = {};
  t.forEach(function(tab) { ulLembarKirim_(tab); });
  return t.length;
}

// UL4: salinan tindakan pengajuan/permohonan/akses yang dijalankan di Supabase (antrean 'ujian_staf' aksi 'lembar').
// Baris ditulis per ID (aman diulang), lalu notifikasi & catatan aktivitas seperti fungsi Apps Script aslinya.
function ujsCerminStafLain_(d) {
  if (d.aksi === 'kode') return ulCerminKode_(d);
  if (d.aksi === 'sanksi') {   // UL9
    var x = d.sanksi || {};
    if (x.pimpinanMulai >= 1 && x.beratMulai >= x.pimpinanMulai) {
      PropertiesService.getScriptProperties().setProperty('pw_sanksi', JSON.stringify({ pimpinanMulai: x.pimpinanMulai, beratMulai: x.beratMulai }));
      if (typeof bljKotor_ === 'function') { try { bljKotor_(); } catch (eK) {} }
    }
    if (d.catat) { try { catat_(d.catat.peran, d.catat.id, d.catat.nama, d.catat.aksi, (d.catat.detail || '') + ' (Supabase)', 'OK'); } catch (eC) {} }
    return;
  }
  if (d.aksi !== 'lembar') return;
  var u = d.upd || {};
  var kunci = LockService.getScriptLock();
  kunci.waitLock(30000);
  try {
    ['AJU', 'PERM', 'AKSES'].forEach(function(tab) {
      var baris = u[tab] || [];
      if (!baris.length) return;
      var ada = {};
      ujBacaSegar_(tab).forEach(function(r) { if (r['ID']) ada[String(r['ID'])] = r._baris; });
      baris.forEach(function(o) {
        var id = String(o['ID'] || '');
        if (!id) return;
        var isi = {};
        UJ.H[tab].forEach(function(h) { if (o[h] !== undefined && o[h] !== null) isi[h] = o[h]; });
        if (ada[id]) ujUbah_(tab, ada[id], isi);
        else { ujTambah_(tab, isi); ada[id] = -1; }
      });
    });
    var cabut = u.CABUT || [];
    if (cabut.length) {
      var peta = {};
      cabut.forEach(function(id) { peta[String(id)] = 1; });
      ujBacaSegar_('AKSES').forEach(function(a) { if (peta[String(a['ID'])] && a['Status'] === 'Terbuka') ujUbah_('AKSES', a._baris, { 'Status': 'Dicabut' }); });
    }
  } finally { kunci.releaseLock(); }
  if (d.tinjau) ulCerminTinjau_(d.tinjau);
  if (d.ssm) ulCerminSsm_(d);
  (d.notif || []).forEach(function(n) {
    try {
      if (n.fn === 'remedialPutus') {
        sbNotifRemedialPutus_(n.aju, !!n.setuju, n.teks);
        // v1.141.1: remedial disetujui lewat Supabase -> rencana remedial aktif siswa itu dibatalkan
        if (n.setuju && n.aju && typeof rrBatalSiswa_ === 'function') rrBatalSiswa_(n.aju['ID Ujian'], n.aju['ID Rombel'], n.aju['Nama Siswa'], 'Pengajuan remedial disetujui tutor (ujian tertulis)');
      }
      else if (n.fn === 'remedialBaru') { var jr = ujJadwalDariUjian_(n.idUjian); if (jr) sbNotifRemedialBaru_(jr, n.idRombel, n.nama, n.id); }
    } catch (e) {}
  });
  if (d.catat) { try { catat_(d.catat.peran, d.catat.id, d.catat.nama, d.catat.aksi, (d.catat.detail || '') + ' (Supabase)', 'OK'); } catch (e2) {} }
}

// UL6: salinan keputusan pelanggaran berat (uj_tinjau_putus). AKSES/CABUT sudah ditulis lewat upd.
function ulCerminTinjau_(t) {
  var j = ujJadwalDariUjian_(t.idUjian);
  if (t.keputusan === 'batal' || t.keputusan === 'susulan') {
    ujHasilSiswa_(t.idUjian, t.idRombel, t.nama).baris.forEach(function(h) {
      if (h['Jenis'] !== 'Dibatalkan' || String(h['Nilai']) !== '0') ujUbah_('HASIL', h._baris, { 'Nilai': 0, 'Persen': 0, 'Jenis': 'Dibatalkan' });
    });
    try { if (j) ujTulisJawaban_(j, t.idRombel, t.nama, 'Nilai dibatalkan karena pelanggaran berat: ' + t.alasan, 0); } catch (e) {}
  }
  if (t.keputusan === 'susulan') {
    var b = cariBarisSesiUjian_(t.idUjian, t.idRombel, t.nama);
    if (b) { b.sheet.getRange(b.rowIndex, b.cols.terkunci).setValue(false); b.sheet.getRange(b.rowIndex, b.cols.percobaan).setValue(0); }
  }
  var k = pwKunciSiswa_(t.idUjian, t.idRombel, t.nama), ada = pwLogSiswa_(t.idUjian, t.idRombel, t.nama).some(function(r) {
    return String(r['JENIS']) === t.jenisLog && String(r['WAKTU']) === t.waktu;
  });
  if (!ada) pwCatat_(t.idUjian, t.idRombel, t.nama, t.jenisLog, t.alasan, t.oleh, t.waktu);
  try { CacheService.getScriptCache().remove('pw_berat_' + k); } catch (e2) {}
  try { ujsBasi_(t.idUjian, t.idRombel, t.nama); } catch (e3) {}
}

// UL7: salinan susulan massal (uj_ssm_mulai / uj_ssm_akhiri): konfigurasi -> Script Property, akses massal -> sheet sekaligus.
function ulCerminSsm_(d) {
  var s = d.ssm;
  if (!s || !s.id) return;
  var lama = ssmBaca_();
  if (!lama || lama.id !== s.id || !!s.diakhiri !== !!lama.diakhiri || s.aksesUjian !== lama.aksesUjian) ssmSimpan_(s);
  var baru = d.aksesMassal || [];
  if (baru.length) {
    var ada = {};
    ujBacaSegar_('AKSES').forEach(function(a) { ada[String(a['ID'])] = 1; });
    var baris = baru.filter(function(o) { return o['ID'] && !ada[String(o['ID'])]; }).map(function(o) {
      return UJ.H.AKSES.map(function(h) { return o[h] === undefined || o[h] === null ? '' : o[h]; });
    });
    if (baris.length) {
      var sh = ujTabel_('AKSES'), r0 = sh.getLastRow() + 1;
      sh.getRange(r0, 1, baris.length, UJ.H.AKSES.length).setNumberFormat('@');
      sh.getRange(r0, 1, baris.length, UJ.H.AKSES.length).setValues(baris);
    }
  }
}

// UL8: kode akses siswa (tab Siswa kolom D) -> uj_kode; salinan pembuatan kode dari Supabase -> sheet.
function ulKodeKirim_() {
  try {
    var rows = [];
    getSheetMentah_(CONFIG.SHEETS.SISWA).getDataRange().getValues().forEach(function(r, i) {   // tanpa memo: kode baru saja ditulis
      var idR = sTeks_(r[0]).trim(), nm = sTeks_(r[1]).trim();
      if (i > 0 && idR && nm) rows.push({ r: idR, nama: nm, kode: sTeks_(r[3]).trim().toUpperCase() });
    });
    return bljRpc_('ul_kode_set', { p_baris: rows, p_penuh: true }).kode;
  } catch (e) { return 0; }
}
function ulCerminKode_(d) {
  var peta = {};
  (d.kode || []).forEach(function(x) { peta[x.r + '|' + x.nama] = String(x.kode || ''); });
  var kunci = kmKunciUnik_();
  kunci.waitLock(20000);
  try { in2KunciMulai_();
    var sheet = getSheet(CONFIG.SHEETS.SISWA), v = sheet.getDataRange().getValues();
    for (var i = 1; i < v.length; i++) {
      var k = sTeks_(v[i][0]).trim() + '|' + sTeks_(v[i][1]).trim();
      if (peta.hasOwnProperty(k) && String(v[i][3] || '').trim().toUpperCase() !== peta[k]) sheet.getRange(i + 1, 4).setValue(peta[k]);
    }
  } catch (eKunci) { in2KunciGagal_(); throw eKunci; } finally { try { in2KunciSelesai_(); } finally { kunci.releaseLock(); } }
  if (typeof bljKotor_ === 'function') { try { bljKotor_(); } catch (eK) {} }
  if (d.catat) { try { catat_(d.catat.peran, d.catat.id, d.catat.nama, d.catat.aksi, (d.catat.detail || '') + ' (Supabase)', 'OK'); } catch (e2) {} }
}
