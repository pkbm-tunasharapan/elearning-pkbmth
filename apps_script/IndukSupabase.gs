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
  // Tahap 1: kelola materi - tiap +-25 menit saja (membaca tab Materi & Soal); simpanan lewat aplikasi dikirim seketika
  var kmAkhir = Number(sp.getProperty('IKS_KM_AKHIR') || 0);
  if (paksa || Date.now() - kmAkhir > 25 * 60000) {
    try { hasil.materi = iksMateri_(null, false); if (hasil.materi && hasil.materi.tuntas) sp.setProperty('IKS_KM_AKHIR', String(Date.now())); }
    catch (eM) { hasil.materi = 'gagal'; try { pmlCatatGalat_('pemicu', 'iksMateri_', String(eM && eM.message || eM), eM && eM.stack, '', ''); } catch (eL) {} }
  }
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

// ---------------------------------------------------------------- Tahap 1: kelola materi (baca) di Supabase
// Materi lengkap per mapel -> km_materi (km_staf_materi = waStafMateriLengkap). Hanya mapel yang isinya berubah dikirim
// (sidik per mapel), paralel 15 sekaligus, maks. +-60 dtk per putaran. Bila satu putaran tuntas tanpa gagal, km_set('*')
// menghapus mapel yang hilang dan menandai salinan masih segar (Supabase menolak salinan > 45 menit -> Apps Script).
// Setelah staf menyimpan materi/soal lewat aplikasi, mapel itu dikirim segera (ApiFlutter -> iksMateriSesudah_).
var IKS_KM = { PROP: 'IKS_KM_', POLA_TULIS: /^waStaf(Materi(Simpan|Hapus|Status|HapusMassal)|Soal(Simpan|Hapus)|UjianSimpan|DiskusiTemplatTerapkan)$/, PARALEL: 15, MAKS_MS: 60000 };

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
  var nama = ndPetaPengampu_(), ids = {};
  bacaEnrollment_().forEach(function(e) { (ids[e.idMapel] = ids[e.idMapel] || []).push(e.idPengguna); });
  var out = {};
  Object.keys(per).forEach(function(id) { out[id] = { baris: per[id], pengampu: { ids: ids[id] || [], nama: nama[id] || [] } }; });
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
        payload: JSON.stringify({ p_rahasia: rahasia, p_id_mapel: x.id, p_baris: d.per[x.id].baris, p_pengampu: d.per[x.id].pengampu, p_sidik: x.sd }) };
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
