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

function iksData_rombel_() {
  var rombel = [];
  getSheetData(CONFIG.SHEETS.ROMBEL).forEach(function(r, i) {
    var id = sTeks_(r[0]).trim();
    if (i === 0 || !id) return;
    rombel.push({ id: id, nama: sTeks_(r[1]).trim(), wali: sTeks_(r[2]).trim(), aktif: sTeks_(r[3]).trim() !== 'Nonaktif' });
  });
  return rombel;
}
// Salinan login staf (m_staf + staf_kred). Rancangan 02c: kode di tab Pengguna boleh sudah berupa hash (in2KodeHash_).
function iksStaf_() {
  return bacaPengguna_().map(function(p) {
    var aktif = p.status === 'Aktif' && !!p.peran;
    return { id: p.id, nama: p.nama, peran: p.peran, peranKustom: p.peranKustom || '', aktif: aktif,
      h: aktif && p.kode ? in2KodeHash_(p.id, p.kode) : '' };
  });
}
function iksData_() {
  var rombel = iksData_rombel_();
  var wb = keuWbSemua_();
  var staf = iksStaf_();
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
  Object.keys(d).forEach(function(tb) { hasil[tb] = iksKirimInduk_(sp, tb, d[tb], paksa); });
  try { if (typeof wbbPemicu_ === 'function') hasil.wbBayangan = wbbPemicu_(); } catch (eW) { hasil.wbBayangan = 'gagal'; }   // Rancangan 01 Tahap 1
  try { if (typeof in2Pemicu_ === 'function') hasil.induk2 = in2Pemicu_(); } catch (e2) { hasil.induk2 = 'gagal'; }   // Rancangan 02
  try { hasil.buka = iksSalin_('buka', iksBukaData_(), sp, paksa); } catch (eB) { hasil.buka = 'gagal'; }   // Tahap 1: Buka Sesi
  // Tahap 1: kelola materi - tiap +-25 menit saja (membaca tab Materi & Soal); simpanan lewat aplikasi dikirim seketika
  var kmAkhir = Number(sp.getProperty('IKS_KM_AKHIR') || 0);
  if (paksa || Date.now() - kmAkhir > 25 * 60000) {
    try { hasil.baca = iksSalin_('baca', iksBacaData_(), sp, paksa); } catch (eBc) { hasil.baca = 'gagal'; }   // Tahap 1: Baca Materi
    try { hasil.materi = iksMateri_(null, false); if (hasil.materi && hasil.materi.tuntas) sp.setProperty('IKS_KM_AKHIR', String(Date.now())); }
    catch (eM) { hasil.materi = 'gagal'; try { pmlCatatGalat_('pemicu', 'iksMateri_', String(eM && eM.message || eM), eM && eM.stack, '', ''); } catch (eL) {} }
  }
  iksBersihCabut_(sp);
  return hasil;
}

// Satu tabel induk -> Supabase (hanya bila sidiknya berubah, kecuali paksa). Hasil: jumlah | 'sama' | 'gagal'.
function iksKirimInduk_(sp, tb, baris, paksa) {
  var sd = aisSidik_(JSON.stringify(baris));
  if (!paksa && sp.getProperty(IKS.PROP_SIDIK + tb) === sd) return 'sama';
  var r = bljRpc_('induk_set', { p_tabel: tb, p_baris: baris, p_sidik: sd });
  if (r && r.kode === 200) { sp.setProperty(IKS.PROP_SIDIK + tb, sd); return baris.length; }
  try { pmlCatatGalat_('pemicu', 'iksPemicu_', tb + ' HTTP ' + (r && r.kode) + ' ' + JSON.stringify(r && r.data).slice(0, 300), '', '', ''); } catch (eL) {}
  return 'gagal';
}

// Sesudah impor Dapodik / perubahan data siswa: salin rombel + warga belajar SEKARANG (tanpa menunggu bljPemicu +-10 menit).
// Ringan: tidak membaca staf, tahun ajaran, maupun materi. Galat tidak menggagalkan penyimpanan (pemicu berikutnya mengulang).
function iksIndukSegera_() {
  try {
    if (!bljKunci_()) return null;
    var sp = PropertiesService.getScriptProperties(), rombel = iksData_rombel_();
    var h = { rombel: iksKirimInduk_(sp, 'rombel', rombel, false), wb: iksKirimInduk_(sp, 'wb', keuWbSemua_(), false) };
    try { if (typeof wbbKirim_ === 'function') h.wbBayangan = wbbKirim_(false); } catch (eW) { h.wbBayangan = 'gagal'; }   // Rancangan 01 Tahap 1
    try { if (typeof in2Kirim_ === 'function') h.induk2 = in2Kirim_(false); } catch (e2) { h.induk2 = 'gagal'; }   // Rancangan 02
    return h;
  } catch (e) {
    try { pmlCatatGalat_('server', 'iksIndukSegera_', String(e && e.message || e), e && e.stack, '', ''); } catch (eL) {}
    return null;
  }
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

// ---------------------------------------------------------------- Tahap 1: kelola materi (baca) di Supabase
// Materi lengkap per mapel -> km_materi (km_staf_materi = waStafMateriLengkap). Hanya mapel yang isinya berubah dikirim
// (sidik per mapel), paralel 15 sekaligus, maks. +-60 dtk per putaran. Bila satu putaran tuntas tanpa gagal, km_set('*')
// menghapus mapel yang hilang dan menandai salinan masih segar (Supabase menolak salinan > 45 menit -> Apps Script).
// Setelah staf menyimpan materi/soal lewat aplikasi, mapel itu dikirim segera (ApiFlutter -> iksMateriSesudah_).
var IKS_KM = { PROP: 'IKS_KM_', POLA_TULIS: /^waStaf(Materi(Simpan|Hapus|Status|HapusMassal)|Soal(Simpan|Hapus)|UjianSimpan|DiskusiTemplatTerapkan|AiProses|Kurikulum(Terbit|RakitUjian))$/, PARALEL: 15, MAKS_MS: 60000 };

function iksMateriData_(hanya) {
  var m = kmMateri_(), v = m.sheet.getDataRange().getValues(), c = m.c, jumlah = kmJumlahSoalPerUjian_(), jadwal = {};
  try { ujJadwalSemua_().forEach(function(j) { jadwal[String(j.idUjian)] = true; }); } catch (e) {}
  var aktif = mapelAktifSemua_().map(function(x) { return x.idMapel; }), per = {};
  aktif.forEach(function(id) { if (!hanya || hanya.indexOf(id) >= 0) per[id] = []; });
  for (var i = 1; i < v.length; i++) {
    var idM = sTeks_(v[i][c.idMapel - 1]).trim();
    if (!per[idM] || !sTeks_(v[i][c.id - 1]).trim()) continue;
    var it = kmItemDariBaris_(v[i], c, jumlah);
    per[idM].push({ id: it.id, urut: i, jenis: it.jenis, judul: it.judul, konten: it.konten, youtube: it.youtube, file: it.file, status: it.status,
      sesi: it.sesi, dibuat: it.dibuat, durasi: it.durasi, batas: it.batas, jumlahSoal: it.jumlahSoal || 0, terjadwal: it.jenis === 'Ujian' && !!jadwal[String(it.id)] });
  }
  // soal ujian milik mapel yang dikirim
  var ujMapel = {}, soal = {};
  Object.keys(per).forEach(function(idM) { per[idM].forEach(function(x) { if (x.jenis === 'Ujian') ujMapel[x.id] = idM; }); });
  var q = kmSoal_(), vq = q.sheet.getDataRange().getValues();
  for (var j = 1; j < vq.length; j++) {
    var iu = String(vq[j][q.c.idUjian - 1]), idS = sTeks_(vq[j][q.c.id - 1]).trim();
    if (!ujMapel[iu] || !idS || (!vq[j][q.c.pertanyaan - 1] && !idS)) continue;
    var so = kmSoalDariBaris_(vq[j], q.c);
    (soal[ujMapel[iu]] = soal[ujMapel[iu]] || []).push({ id: idS, idUjian: iu, urut: j, pertanyaan: so.pertanyaan, opsi: so.opsi, kunci: so.kunci, poin: so.poin });
  }
  var nama = ndPetaPengampu_(), ids = {};
  bacaEnrollment_().forEach(function(e) { (ids[e.idMapel] = ids[e.idMapel] || []).push(e.idPengguna); });
  var out = {};
  Object.keys(per).forEach(function(id) { out[id] = { baris: per[id], soal: soal[id] || [], pengampu: { ids: ids[id] || [], nama: nama[id] || [] } }; });
  return { per: out, aktif: aktif };
}

// hanya: [idMapel] atau null (semua). paksa: abaikan sidik. Hasil: {dikirim, sama, gagal, tuntas}
function iksMateri_(hanya, paksa) {
  var rahasia = pndRahasia_();
  if (!rahasia) return null;
  var mulai = Date.now(), d = iksMateriData_(hanya), sp = PropertiesService.getScriptProperties(), lama = sp.getProperties();
  var antre = [], hasil = { dikirim: 0, sama: 0, gagal: 0, tuntas: false };
  Object.keys(d.per).forEach(function(id) {
    var sd = aisSidik_(JSON.stringify(d.per[id]));
    if (!paksa && lama[IKS_KM.PROP + id] === sd) { hasil.sama++; return; }
    antre.push({ id: id, sd: sd });
  });
  for (var i = 0; i < antre.length; i += IKS_KM.PARALEL) {
    if (Date.now() - mulai > IKS_KM.MAKS_MS) break;
    var potong = antre.slice(i, i + IKS_KM.PARALEL);
    var res = UrlFetchApp.fetchAll(potong.map(function(x) {
      return { url: PND.URL + '/rest/v1/rpc/km_set', method: 'post', contentType: 'application/json', muteHttpExceptions: true,
        headers: { apikey: PND.KUNCI_PUBLIK },
        payload: JSON.stringify({ p_rahasia: rahasia, p_id_mapel: x.id, p_baris: d.per[x.id].baris, p_pengampu: d.per[x.id].pengampu, p_sidik: x.sd, p_soal: d.per[x.id].soal }) };
    }));
    res.forEach(function(r, j) {
      if (r.getResponseCode() === 200) { sp.setProperty(IKS_KM.PROP + potong[j].id, potong[j].sd); hasil.dikirim++; }
      else {
        hasil.gagal++;
        try { pmlCatatGalat_('pemicu', 'iksMateri_', potong[j].id + ' HTTP ' + r.getResponseCode() + ' ' + r.getContentText().slice(0, 300), '', '', ''); } catch (eL) {}
      }
    });
  }
  if (!hanya && hasil.dikirim + hasil.sama === Object.keys(d.per).length) {
    var r2 = bljRpc_('km_set', { p_id_mapel: '*', p_baris: d.aktif, p_pengampu: {}, p_sidik: '' });
    hasil.tuntas = !!(r2 && r2.kode === 200);
    if (hasil.tuntas) Object.keys(lama).forEach(function(k) {   // sidik mapel yang sudah tidak aktif
      if (k.indexOf(IKS_KM.PROP) === 0 && d.aktif.indexOf(k.slice(IKS_KM.PROP.length)) < 0) sp.deleteProperty(k);
    });
  }
  return hasil;
}

function iksMateriUji() { var h = iksMateri_(null, true); Logger.log(JSON.stringify(h)); return h; }

// Dari doPost setelah fungsi tulis materi/soal berhasil (args[1] = idMapel).
function iksMateriSesudah_(fn, args) {
  if (!IKS_KM.POLA_TULIS.test(fn) || !args || typeof args[1] !== 'string' || !args[1]) return;
  try { iksMateri_([args[1]], false); } catch (e) {}
}

// ---------------------------------------------------------------- Tahap 1: sesi baca & buka sesi
// Tab Baca Materi -> bl_baca (gabung; tanda baru dari siswa masuk Supabase seketika lewat pemicu SQL).
// Tab Buka Sesi -> bl_buka. Buka/cabut sesi oleh staf lewat Supabase (bl_staf_buka_sesi/_cabut) masuk ke sini lewat bl_antrean.
function iksBacaData_() {
  var sh = SpreadsheetApp.getActiveSpreadsheet().getSheetByName(BACA.SHEET), out = [];
  if (!sh || sh.getLastRow() < 2) return out;
  sh.getRange(2, 1, sh.getLastRow() - 1, 7).getValues().forEach(function(x) {
    var r = sTeks_(x[0]).trim(), i = sTeks_(x[2]).trim(), n = sTeks_(x[3]).trim();
    if (r && i && n) out.push({ r: r, m: sTeks_(x[1]).trim(), i: i, n: n, p: String(x[4]), t: String(x[5]), j: Number(x[6]) || 1 });
  });
  return out;
}
function iksBukaData_() {
  return taBacaBuka_().map(function(b) {
    var p = taParse_(taBaca_(), b.sesi) || { smt: 1, n: 1 };
    return { id: b.id, waktu: b.waktu, idRombel: b.idRombel, nama: b.nama, idMapel: b.idMapel, smt: p.smt, n: p.n, alasan: b.alasan, oleh: b.oleh,
      berlakuMs: b.berlakuMs, dicabut: b.dicabut ? 'Dicabut' : '' };
  });
}
function iksSalin_(tb, baris, sp, paksa) {
  var sd = aisSidik_(JSON.stringify(baris));
  if (!paksa && sp.getProperty(IKS.PROP_SIDIK + 'salin_' + tb) === sd) return 'sama';
  var r = bljRpc_('bl_salin_set', { p_tabel: tb, p_baris: baris });
  if (r && r.kode === 200) { sp.setProperty(IKS.PROP_SIDIK + 'salin_' + tb, sd); return baris.length; }
  try { pmlCatatGalat_('pemicu', 'iksSalin_', tb + ' HTTP ' + (r && r.kode) + ' ' + JSON.stringify(r && r.data).slice(0, 300), '', '', ''); } catch (eL) {}
  return 'gagal';
}
// Antrean Supabase -> tab Buka Sesi (idempoten: ID sama tidak ditambah dua kali).
function iksBukaSalin_(jenis, d) {
  var sh = taSheetBuka_(), ada = null;
  taBacaBuka_().forEach(function(b) { if (b.id === String(d.id)) ada = b; });
  var p = { peran: d.peran, id: d.idStaf, nama: d.oleh };
  if (jenis === 'buka_sesi') {
    if (ada) return;
    sh.appendRow([d.id, d.waktu, d.idRombel, d.nama, d.idMapel, d.smt, d.n, d.alasan, d.oleh, taWaktuTeks_(Number(d.berlakuMs)), '']);
    kmCatat_(p, d.idMapel, 'Buka sesi siswa', d.nama + ' · ' + d.sesi + ' · ' + d.alasan + ' (Supabase)', 'OK');
  } else {
    if (!ada || ada.dicabut) return;
    sh.getRange(ada.baris, TA.HEADERS_BUKA.length).setValue(d.teks);
    kmCatat_(p, d.idMapel, 'Cabut buka sesi', d.nama + ' · ' + d.sesi + ' (Supabase)', 'OK');
  }
  if (typeof bljKotor_ === 'function') bljKotor_();
}

// ---------------------------------------------------------------- Tahap 1: tulis materi & soal lewat Supabase
// km_staf_simpan/status/hapus, km_staf_soal_simpan/hapus menulis km_* di Supabase lalu bl_antrean 'km_tulis' -> di sini
// diterapkan ke tab Materi / Soal Ujian (idempoten), dicatat ke Log Aktivitas, lalu mapelnya disalin ulang sekali per putaran.
var IKS_KM_TUNDA_ = null;
function iksKmTulis_(d) {
  var p = { peran: d.peran, id: d.idStaf, nama: d.oleh }, kunci = kmKunciUnik_();
  kunci.waitLock(20000);
  try {
    if (d.aksi === 'simpan' || d.aksi === 'status' || d.aksi === 'hapus') {
      var m = kmMateri_(), c = m.c, v = m.sheet.getDataRange().getValues(), letak = {};
      for (var i = 1; i < v.length; i++) { var idb = sTeks_(v[i][c.id - 1]).trim(); if (idb && letak[idb] === undefined) letak[idb] = i; }
      if (d.aksi === 'simpan') {
        var k = letak[d.id];
        if (k === undefined) {
          if (!d.baru) return;
          var b = []; for (var x = 0; x < m.lebar; x++) b.push('');
          b[c.id - 1] = d.id; b[c.idMapel - 1] = d.idMapel; b[c.jenis - 1] = d.jenis; b[c.status - 1] = 'Draft'; b[c.dibuatPada - 1] = d.dibuat;
          b[c.judul - 1] = d.judul; b[c.konten - 1] = d.konten; b[c.youtube - 1] = d.youtube; b[c.file - 1] = d.file; b[c.sesi - 1] = d.sesi; b[c.batasWaktu - 1] = d.batas;
          m.sheet.appendRow(b);
        } else {
          var r = v[k].slice(); while (r.length < m.lebar) r.push('');
          r[c.judul - 1] = d.judul; r[c.konten - 1] = d.konten; r[c.youtube - 1] = d.youtube; r[c.file - 1] = d.file; r[c.sesi - 1] = d.sesi; r[c.batasWaktu - 1] = d.batas;
          m.sheet.getRange(k + 1, 1, 1, m.lebar).setValues([r]);
        }
        kmCatat_(p, d.idMapel, d.baru ? 'Materi tambah' : 'Materi ubah', d.jenis + ': ' + d.judul + ' (Supabase)', 'OK');
      } else if (d.aksi === 'status') {
        var sel = [];
        (d.ids || []).forEach(function(id) { if (letak[id] !== undefined) sel.push(m.sheet.getRange(letak[id] + 1, c.status).getA1Notation()); });
        if (sel.length) m.sheet.getRangeList(sel).setValue(d.status);
        var j = d.judul || [];
        kmCatat_(p, d.idMapel, 'Status ' + d.status, (j.length + ' item' + (j.length <= 5 ? ': ' + j.join('; ') : '') + ' (Supabase)').slice(0, 480), 'OK');
      } else {
        if (letak[d.id] === undefined) return;
        m.sheet.deleteRow(letak[d.id] + 1);
        kmCatat_(p, d.idMapel, 'Materi hapus', d.judul + ' (Supabase)', 'OK');
      }
    } else {
      var q = kmSoal_(), qc = q.c, vq = q.sheet.getDataRange().getValues(), ks = -1;
      for (var n = 1; n < vq.length; n++) if (String(vq[n][qc.id - 1]) === String(d.id)) { ks = n; break; }
      if (d.aksi === 'soal_simpan') {
        var bs = []; for (var y = 0; y < q.lebar; y++) bs.push('');
        bs[qc.id - 1] = d.id; bs[qc.idUjian - 1] = d.idUjian; bs[qc.pertanyaan - 1] = d.pertanyaan; bs[qc.kunci - 1] = d.kunci; bs[qc.poin - 1] = d.poin;
        KM.HURUF_OPSI.forEach(function(h) { bs[qc['opsi' + h] - 1] = (d.opsi || {})[h] || ''; });
        if (ks >= 0) q.sheet.getRange(ks + 1, 1, 1, q.lebar).setValues([bs]);
        else if (d.baru) q.sheet.appendRow(bs);
        kmCatat_(p, d.idMapel, d.baru ? 'Soal tambah' : 'Soal ubah', d.idUjian + ' (Supabase)', 'OK');
      } else if (ks >= 0) {
        q.sheet.deleteRow(ks + 1);
        kmCatat_(p, d.idMapel, 'Soal hapus', d.idUjian + ' (Supabase)', 'OK');
      }
    }
  } finally { kunci.releaseLock(); }
  if (typeof bljKotor_ === 'function') bljKotor_();
  if (IKS_KM_TUNDA_) IKS_KM_TUNDA_[d.idMapel] = true; else try { iksMateri_([d.idMapel], false); } catch (e) {}
}
function iksKmTundaMulai_() { IKS_KM_TUNDA_ = {}; }
function iksKmTundaKirim_() {
  var t = IKS_KM_TUNDA_; IKS_KM_TUNDA_ = null;
  if (t && Object.keys(t).length) try { iksMateri_(Object.keys(t), false); } catch (e) {}
}
