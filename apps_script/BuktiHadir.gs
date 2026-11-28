// ============================================================================
// BUKTI KEHADIRAN & PAKTA INTEGRITAS (v1.97.0) - pembuktian ke Dinas bahwa siswa riil hadir / mengerjakan sendiri
// A. Absensi sesi (mulai Semester 2 / tanggal BH_MULAI): sebelum absensi tercatat, siswa mengirim bukti:
//    selfie (kamera depan; satu per hari - dipakai ulang bila < 3 jam, selain itu foto baru), lokasi GPS (wajib),
//    info perangkat (model, OS, versi aplikasi, ID instalasi). Foto di Drive, data di tab BUKTI ABSENSI.
// B. Pakta integritas: sebelum masuk ruang ujian terjadwal, siswa mencentang pernyataan & bertanda tangan.
//    Tanda tangan (PNG) di Drive + gambar kecil di tab PAKTA INTEGRITAS.
// C. Staf: rekap bukti kehadiran harian. Acuan jarak sementara = koordinat unit utama (lokasi sekretariat di
//    pengaturan absensi); koordinat per unit disiapkan untuk pengembangan berikut. Siswa Setara Flexi tidak diberi
//    penanda jarak (belajar dari mana saja).
// C2. (foto, lokasi, perangkat, penanda), foto penuh, rekap pakta.
//    Admin/KS/Kurikulum/Superadmin: semua; Koordinator Unit: siswa unitnya; Tutor: mapel yang diampu.
// D. Masa simpan: bukti & foto yang lebih tua dari 1 tahun ajaran (400 hari) dihapus otomatis (pemicu harian).
// ============================================================================
var BH = {
  TAB: 'BUKTI ABSENSI',
  HDR: ['ID', 'WAKTU', 'TANGGAL', 'ID ROMBEL', 'NAMA', 'ID MAPEL', 'MAPEL', 'ID ITEM', 'SESI', 'FOTO', 'FOTO ULANG', 'THUMB', 'LAT', 'LNG', 'AKURASI',
    'MODEL', 'OS', 'VERSI APP', 'ID INSTALASI', 'PLATFORM'],
  PROP_FOLDER: 'BH_FOLDER', PROP_MULAI: 'BH_MULAI', MULAI_BAWAAN: '2027-01-11',
  JAM_ULANG: 3, AKURASI_BURUK: 200, JARAK_JAUH: 2000, MAKS_FOTO: 400000, MAKS_THUMB: 45000, SIMPAN_HARI: 400
};
var PK = {
  TAB: 'PAKTA INTEGRITAS',
  HDR: ['ID', 'WAKTU', 'TANGGAL', 'ID ROMBEL', 'NAMA', 'ID MAPEL', 'MAPEL', 'ID UJIAN', 'JUDUL', 'TTD', 'TTD MINI', 'LAT', 'LNG', 'AKURASI',
    'MODEL', 'OS', 'ID INSTALASI'],
  PROP_FOLDER: 'PK_FOLDER',
  TEKS: 'Saya yang bertandatangan di bawah ini menyatakan bahwa saya adalah siswa PKBM Tunas Harapan dan benar-benar mengerjakan ujian ini secara mandiri. ' +
    'Jika di kemudian hari terbukti atau diketahui pernyataan ini salah, maka saya siap menerima konsekuensi akademik.'
};
if (typeof API_FLUTTER !== 'undefined' && API_FLUTTER && API_FLUTTER.TAMBAHAN) {
  ['waSiswaBuktiCek', 'waSiswaBuktiHadir', 'waSiswaPaktaCek', 'waSiswaPakta'].forEach(function(f) { API_FLUTTER.TAMBAHAN[f] = true; });
}

// ---------- umum ----------
function bhFolder_(prop, nama) {
  var props = PropertiesService.getScriptProperties(), id = props.getProperty(prop);
  if (id) { try { return DriveApp.getFolderById(id); } catch (e) {} }
  var f = DriveApp.createFolder(nama);
  props.setProperty(prop, f.getId());
  return f;
}
function bhSub_(induk, nama) {
  var it = induk.getFoldersByName(nama);
  return it.hasNext() ? it.next() : induk.createFolder(nama);
}
function bhMulai_() {
  var p = PropertiesService.getScriptProperties().getProperty(BH.PROP_MULAI);
  if (p && /^\d{4}-\d{2}-\d{2}$/.test(p)) return p;
  try { var k = taBaca_().kaldik; if (k && k.s2 && k.s2.mulai) return k.s2.mulai; } catch (e) {}
  return BH.MULAI_BAWAAN;
}
function bhAktif_() { return absHariIni_() >= bhMulai_(); }
function bhB64_(s, maks, label) {
  var m = /^(?:data:image\/(?:jpeg|png|webp);base64,)?([A-Za-z0-9+\/=]+)$/.exec(String(s || '').trim());
  if (!m) throw new Error(label + ' tidak dikenali.');
  if (m[1].length > maks) throw new Error(label + ' terlalu besar.');
  return m[1];
}
function bhPerangkat_(d) {
  return { model: String(d.model || '').slice(0, 80), os: String(d.os || '').slice(0, 80), versi: String(d.versi || '').slice(0, 20),
    idInstalasi: String(d.idInstalasi || '').slice(0, 60), platform: String(d.platform || '').slice(0, 20) };
}
function bhAngka_(v) { var n = Number(v); return isFinite(n) && v !== '' && v !== null && v !== undefined ? n : null; }

// ---------- A. siswa: bukti absensi ----------
function bhFotoTerakhir_(s) {
  var t = absBaca_(BH.TAB, BH.HDR), h0 = absHariIni_(), batas = Date.now() - BH.JAM_ULANG * 3600000, nn = normNama_(s.nama);
  for (var i = t.v.length - 1; i >= 1; i--) {
    var r = t.v[i];
    if (sTeks_(absNilai_(t, r, 'TANGGAL')) !== h0) continue;
    if (sTeks_(absNilai_(t, r, 'ID ROMBEL')) !== String(s.idRombel) || normNama_(absNilai_(t, r, 'NAMA')) !== nn) continue;
    var foto = sTeks_(absNilai_(t, r, 'FOTO'));
    var w = new Date(String(absNilai_(t, r, 'WAKTU')).replace(' ', 'T') + '+07:00').getTime();
    if (foto && !sTeks_(absNilai_(t, r, 'FOTO ULANG')) && isFinite(w) && w >= batas) return { foto: foto, thumb: sTeks_(absNilai_(t, r, 'THUMB')) };
  }
  return null;
}
function waSiswaBuktiCek(token) {
  var s = siswaDariSesi_(token), aktif = bhAktif_();
  return { aktif: aktif, mulai: bhMulai_(), perluFoto: aktif ? !bhFotoTerakhir_(s) : false, jamUlang: BH.JAM_ULANG };
}
// d: {idMapel, mapel, idItem, sesi, foto?, thumb?, lat, lng, akurasi, model, os, versi, idInstalasi, platform}
function waSiswaBuktiHadir(token, d) {
  var s = siswaDariSesi_(token);
  d = d || {};
  if (!bhAktif_()) return { sukses: true, lewati: true };
  var lat = bhAngka_(d.lat), lng = bhAngka_(d.lng);
  if (lat === null || lng === null) throw new Error('Lokasi GPS wajib untuk absensi. Nyalakan GPS dan izinkan lokasi untuk aplikasi.');
  var kunci = LockService.getScriptLock();
  kunci.waitLock(20000);
  try {
    var t = absBaca_(BH.TAB, BH.HDR), nn = normNama_(s.nama), idItem = String(d.idItem || '');
    for (var i = t.v.length - 1; i >= 1; i--) {   // idempoten: satu bukti per item absensi
      if (sTeks_(absNilai_(t, t.v[i], 'ID ITEM')) === idItem && sTeks_(absNilai_(t, t.v[i], 'ID ROMBEL')) === String(s.idRombel) &&
        normNama_(absNilai_(t, t.v[i], 'NAMA')) === nn && idItem) return { sukses: true, id: sTeks_(absNilai_(t, t.v[i], 'ID')), sudah: true };
    }
    var h0 = absHariIni_(), waktu = absWaktu_(), foto = '', ulang = '', thumb = '';
    if (d.foto) {
      var b = bhB64_(d.foto, BH.MAKS_FOTO, 'Foto');
      var per = nilPeriode_(), folder = bhSub_(bhSub_(bhFolder_(BH.PROP_FOLDER, 'TH.E-Course - Bukti Absensi Siswa (rahasia)'), per.tahun.replace('/', '-') + ' ' + per.semester), h0);
      foto = folder.createFile(Utilities.newBlob(Utilities.base64Decode(b), 'image/jpeg', h0 + '_' + waktu.slice(11, 16).replace(':', '') + '_' + s.nama + '.jpg')).getId();
      thumb = d.thumb ? bhB64_(d.thumb, BH.MAKS_THUMB, 'Foto kecil') : '';
    } else {
      var lama = bhFotoTerakhir_(s);
      if (!lama) throw new Error('Ambil foto selfie dulu untuk absensi ini.');
      foto = lama.foto; ulang = 'Ya'; thumb = lama.thumb;
    }
    var pr = bhPerangkat_(d), id = 'BH-' + absId_().toUpperCase();
    t.sh.appendRow(absBaris_(t, { 'ID': id, 'WAKTU': waktu, 'TANGGAL': h0, 'ID ROMBEL': String(s.idRombel), 'NAMA': s.nama, 'ID MAPEL': String(d.idMapel || ''),
      'MAPEL': String(d.mapel || '').slice(0, 80), 'ID ITEM': idItem, 'SESI': String(d.sesi || '').slice(0, 40), 'FOTO': foto, 'FOTO ULANG': ulang, 'THUMB': thumb,
      'LAT': lat, 'LNG': lng, 'AKURASI': bhAngka_(d.akurasi), 'MODEL': pr.model, 'OS': pr.os, 'VERSI APP': pr.versi, 'ID INSTALASI': pr.idInstalasi, 'PLATFORM': pr.platform }));
    return { sukses: true, id: id };
  } finally { try { SpreadsheetApp.flush(); } catch (eF) {} kunci.releaseLock(); }
}

// ---------- B. siswa: pakta integritas ----------
function pkCari_(s, idUjian) {
  var t = absBaca_(PK.TAB, PK.HDR), nn = normNama_(s.nama);
  for (var i = t.v.length - 1; i >= 1; i--) {
    if (sTeks_(absNilai_(t, t.v[i], 'ID UJIAN')) === String(idUjian) && sTeks_(absNilai_(t, t.v[i], 'ID ROMBEL')) === String(s.idRombel) &&
      normNama_(absNilai_(t, t.v[i], 'NAMA')) === nn) return { id: sTeks_(absNilai_(t, t.v[i], 'ID')), waktu: sTeks_(absNilai_(t, t.v[i], 'WAKTU')) };
  }
  return null;
}
function waSiswaPaktaCek(token, idUjian) {
  var s = siswaDariSesi_(token), j = null;
  try { j = ujJadwalDariUjian_(idUjian); } catch (e) {}
  var p = j ? pkCari_(s, idUjian) : null;
  return { wajib: !!j, sudah: !!p, waktu: p ? p.waktu : '', teks: PK.TEKS };
}
// d: {idUjian, idMapel, mapel, judul, ttd (png b64), setuju: true, lat?, lng?, akurasi?, model, os, idInstalasi}
function waSiswaPakta(token, d) {
  var s = siswaDariSesi_(token);
  d = d || {};
  if (d.setuju !== true) throw new Error('Centang pernyataan pakta integritas.');
  var ttd = bhB64_(d.ttd, 300000, 'Tanda tangan');
  if (ttd.length < 600) throw new Error('Tanda tangan belum diisi.');
  var j = ujJadwalDariUjian_(d.idUjian);
  if (!j) throw new Error('Ujian tidak ditemukan.');
  var kunci = LockService.getScriptLock();
  kunci.waitLock(20000);
  try {
    var ada = pkCari_(s, d.idUjian);
    if (ada) return { sukses: true, id: ada.id, sudah: true };
    var h0 = absHariIni_(), waktu = absWaktu_(), per = nilPeriode_();
    var folder = bhSub_(bhSub_(bhFolder_(PK.PROP_FOLDER, 'TH.E-Course - Pakta Integritas Ujian (rahasia)'), per.tahun.replace('/', '-') + ' ' + per.semester), h0);
    var fid = folder.createFile(Utilities.newBlob(Utilities.base64Decode(ttd), 'image/png', h0 + '_' + s.nama + '_' + String(d.idUjian) + '.png')).getId();
    var pr = bhPerangkat_(d), id = 'PK-' + absId_().toUpperCase(), t = absBaca_(PK.TAB, PK.HDR);
    t.sh.appendRow(absBaris_(t, { 'ID': id, 'WAKTU': waktu, 'TANGGAL': h0, 'ID ROMBEL': String(s.idRombel), 'NAMA': s.nama, 'ID MAPEL': String(d.idMapel || j.idMapel),
      'MAPEL': String(d.mapel || '').slice(0, 80), 'ID UJIAN': String(d.idUjian), 'JUDUL': String(d.judul || '').slice(0, 80), 'TTD': fid,
      'TTD MINI': ttd.length <= BH.MAKS_THUMB ? ttd : '', 'LAT': bhAngka_(d.lat), 'LNG': bhAngka_(d.lng), 'AKURASI': bhAngka_(d.akurasi),
      'MODEL': pr.model, 'OS': pr.os, 'ID INSTALASI': pr.idInstalasi }));
    try { catat_('Siswa', s.idRombel, s.nama, 'Pakta integritas', String(d.idUjian) + ' ' + String(d.mapel || ''), 'OK'); } catch (eC) {}
    return { sukses: true, id: id };
  } finally { try { SpreadsheetApp.flush(); } catch (eF) {} kunci.releaseLock(); }
}

// ---------- C. staf ----------
function bhCakupan_(p) {
  var r = String(p && p.peran || '');
  if (['Admin', 'Superadmin', 'Kepala Sekolah', 'Koordinator Kurikulum'].indexOf(r) >= 0) return { semua: true };
  if (r === 'Tutor') {
    var milik = {};
    bacaEnrollment_().forEach(function(e) { if (e.idPengguna === String(p.id)) milik[e.idMapel] = true; });
    return { mapel: milik };
  }
  if (r === 'Koordinator Unit') {
    var unit = {};
    ubUnitSaya_(p).forEach(function(u) { unit[u.id] = true; });
    return { unit: unit, lab: ubPetaSiswa_(), wb: {} };
  }
  throw new Error('Bukti kehadiran untuk Admin, Kepala Sekolah, Koordinator Kurikulum, Koordinator Unit, dan Tutor.');
}
function bhBoleh_(c, idRombel, nama, idMapel) {
  if (c.semua) return true;
  if (c.mapel) return !!c.mapel[String(idMapel)];
  var k = idRombel + '|' + normNama_(nama);
  if (c.wb[k] === undefined) {
    var w = null;
    try { w = ksWb_({ nama: nama, idRombel: idRombel }); } catch (e) {}
    c.wb[k] = w ? !!c.unit[ubUnitEf_(w.id, c.lab)] : false;
  }
  return c.wb[k];
}
// q: {tanggal, idRombel?} -> {tanggal, data: [...], ringkas}
function waStafBuktiHarian(token, q) {
  var p = stafDariToken_(token), c = bhCakupan_(p);
  q = q || {};
  var tgl = ujTgl_(q.tanggal) || absHariIni_();
  var t = absBaca_(BH.TAB, BH.HDR), mp = ujtPetaMapel_(), rows = [], perangkat = {};
  for (var i = 1; i < t.v.length; i++) {
    var r = t.v[i];
    if (sTeks_(absNilai_(t, r, 'TANGGAL')) !== tgl) continue;
    var idR = sTeks_(absNilai_(t, r, 'ID ROMBEL')), nama = sTeks_(absNilai_(t, r, 'NAMA')), idM = sTeks_(absNilai_(t, r, 'ID MAPEL'));
    if (q.idRombel && idR !== String(q.idRombel)) continue;
    if (!bhBoleh_(c, idR, nama, idM)) continue;
    var ins = sTeks_(absNilai_(t, r, 'ID INSTALASI'));
    if (ins) (perangkat[ins] = perangkat[ins] || {})[idR + '|' + normNama_(nama)] = true;
    rows.push({ id: sTeks_(absNilai_(t, r, 'ID')), waktu: sTeks_(absNilai_(t, r, 'WAKTU')), idRombel: idR, rombel: mp[idM] ? mp[idM].namaRombel : idR, nama: nama,
      mapel: sTeks_(absNilai_(t, r, 'MAPEL')) || (mp[idM] ? mp[idM].namaMapel : idM), sesi: sTeks_(absNilai_(t, r, 'SESI')), fotoUlang: !!sTeks_(absNilai_(t, r, 'FOTO ULANG')),
      thumb: sTeks_(absNilai_(t, r, 'THUMB')), lat: bhAngka_(absNilai_(t, r, 'LAT')), lng: bhAngka_(absNilai_(t, r, 'LNG')), akurasi: bhAngka_(absNilai_(t, r, 'AKURASI')),
      model: sTeks_(absNilai_(t, r, 'MODEL')), os: sTeks_(absNilai_(t, r, 'OS')), versi: sTeks_(absNilai_(t, r, 'VERSI APP')), idInstalasi: ins, platform: sTeks_(absNilai_(t, r, 'PLATFORM')) });
  }
  var acuan = absAturan_(), aLat = bhAngka_(acuan.lat), aLng = bhAngka_(acuan.lng), lab = {}, wbMemo = {};
  try { lab = ubPetaSiswa_(); } catch (eL) {}
  var layananOf = function(x) {
    var k = x.idRombel + '|' + normNama_(x.nama);
    if (wbMemo[k] === undefined) {
      var w = null;
      try { w = ksWb_({ nama: x.nama, idRombel: x.idRombel }); } catch (eW) {}
      wbMemo[k] = w && lab[w.id] ? lab[w.id].layanan : '';
    }
    return wbMemo[k];
  };
  rows.forEach(function(x) {
    x.tanda = [];
    x.layanan = layananOf(x);
    x.flexi = /flexi/i.test(x.layanan);
    x.jarak = aLat !== null && aLng !== null && x.lat !== null && x.lng !== null ? Math.round(absJarak_(aLat, aLng, x.lat, x.lng)) : null;
    if (x.jarak !== null && x.jarak > BH.JARAK_JAUH && !x.flexi) x.tanda.push('Jauh dari unit (' + (Math.round(x.jarak / 100) / 10) + ' km)');
    if (x.akurasi === null || x.akurasi > BH.AKURASI_BURUK) x.tanda.push('GPS tidak akurat' + (x.akurasi === null ? '' : ' (±' + Math.round(x.akurasi) + ' m)'));
    var lain = x.idInstalasi ? Object.keys(perangkat[x.idInstalasi] || {}).length : 0;
    if (lain > 1) x.tanda.push('Satu HP dipakai ' + lain + ' siswa');
  });
  rows.sort(function(a, b) { return (a.rombel + a.nama + a.waktu).localeCompare(b.rombel + b.nama + b.waktu, 'id', { numeric: true }); });
  var siswa = {};
  rows.forEach(function(x) { siswa[x.idRombel + '|' + normNama_(x.nama)] = true; });
  return { tanggal: tgl, mulai: bhMulai_(), aktif: bhAktif_(), data: rows, acuan: aLat !== null && aLng !== null ? { lat: aLat, lng: aLng, nama: 'Unit utama (sekretariat)' } : null,
    ringkas: { absensi: rows.length, siswa: Object.keys(siswa).length, ditandai: rows.filter(function(x) { return x.tanda.length; }).length } };
}
function waStafBuktiFoto(token, id) {
  var p = stafDariToken_(token), c = bhCakupan_(p), t = absBaca_(BH.TAB, BH.HDR);
  for (var i = 1; i < t.v.length; i++) {
    var r = t.v[i];
    if (sTeks_(absNilai_(t, r, 'ID')) !== String(id)) continue;
    if (!bhBoleh_(c, sTeks_(absNilai_(t, r, 'ID ROMBEL')), sTeks_(absNilai_(t, r, 'NAMA')), sTeks_(absNilai_(t, r, 'ID MAPEL')))) throw new Error('Di luar cakupan Anda.');
    var f = DriveApp.getFileById(sTeks_(absNilai_(t, r, 'FOTO')));
    return { b64: Utilities.base64Encode(f.getBlob().getBytes()), mime: f.getMimeType() };
  }
  throw new Error('Bukti tidak ditemukan.');
}
// q: {tanggal?, idUjian?} -> {data: [...]}
function waStafPaktaRekap(token, q) {
  var p = stafDariToken_(token), c = bhCakupan_(p);
  q = q || {};
  var tgl = q.tanggal ? ujTgl_(q.tanggal) : '', t = absBaca_(PK.TAB, PK.HDR), mp = ujtPetaMapel_(), rows = [];
  for (var i = 1; i < t.v.length; i++) {
    var r = t.v[i], idR = sTeks_(absNilai_(t, r, 'ID ROMBEL')), nama = sTeks_(absNilai_(t, r, 'NAMA')), idM = sTeks_(absNilai_(t, r, 'ID MAPEL'));
    if (tgl && sTeks_(absNilai_(t, r, 'TANGGAL')) !== tgl) continue;
    if (q.idUjian && sTeks_(absNilai_(t, r, 'ID UJIAN')) !== String(q.idUjian)) continue;
    if (!bhBoleh_(c, idR, nama, idM)) continue;
    rows.push({ id: sTeks_(absNilai_(t, r, 'ID')), waktu: sTeks_(absNilai_(t, r, 'WAKTU')), nama: nama, rombel: mp[idM] ? mp[idM].namaRombel : idR,
      mapel: sTeks_(absNilai_(t, r, 'MAPEL')) || (mp[idM] ? mp[idM].namaMapel : idM), judul: sTeks_(absNilai_(t, r, 'JUDUL')), ttd: sTeks_(absNilai_(t, r, 'TTD MINI')),
      model: sTeks_(absNilai_(t, r, 'MODEL')), lat: bhAngka_(absNilai_(t, r, 'LAT')), lng: bhAngka_(absNilai_(t, r, 'LNG')) });
  }
  rows.sort(function(a, b) { return (a.rombel + a.mapel + a.nama).localeCompare(b.rombel + b.mapel + b.nama, 'id', { numeric: true }); });
  var kop = {};
  try { kop = kwKop_(); } catch (eK) {}
  return { data: rows, teks: PK.TEKS, kop: kop, tanggal: tgl };
}

// ---------- D. masa simpan (dipanggil pemicu harian) ----------
function bhBersihkan_() {
  var batas = ujtTambahHari_(absHariIni_(), -BH.SIMPAN_HARI), n = 0;
  [[BH.TAB, BH.HDR, 'FOTO'], [PK.TAB, PK.HDR, 'TTD']].forEach(function(x) {
    var t = absBaca_(x[0], x[1]);
    for (var i = t.v.length - 1; i >= 1; i--) {
      if (sTeks_(absNilai_(t, t.v[i], 'TANGGAL')) >= batas) continue;
      var fid = sTeks_(absNilai_(t, t.v[i], x[2]));
      if (fid && !sTeks_(absNilai_(t, t.v[i], 'FOTO ULANG'))) { try { DriveApp.getFileById(fid).setTrashed(true); } catch (e) {} }
      t.sh.deleteRow(i + 1);
      n++;
    }
  });
  return n;
}
