// ============================================================================
// NILAI UNIT (v1.140.0): nilai manual oleh Koordinator Unit, dikonfirmasi Tutor Pengampu
// ----------------------------------------------------------------------------
// Contoh: remedial UAS berupa tugas nyata tatap muka di unit Losari. Koordinator Unit Losari yang melaksanakan
// dan menilai, lalu mengunggah nilai lewat format .xlsx yang sama dengan tutor (NilaiXlsx.gs), khusus siswa
// unitnya, dengan bukti (foto). Nilai BELUM sah: tersimpan di tab "NILAI UNIT" berstatus Menunggu sampai
// Tutor Pengampu (Tutor Online mapel itu untuk unit siswa, PengampuOnline.gs) mengonfirmasi. Admin, Superadmin,
// KS, dan Koordinator Kurikulum dapat mengonfirmasi sebagai cadangan. Setelah dikonfirmasi, nilai ditulis ke
// tab NILAI lewat nilInputInti_ (jalur yang sama dengan input tutor).
// - Pengampu tetap pemilik nilai: format .xlsx tutor memuat siswa semua unitnya, dengan kolom CATATAN UNIT
//   (unit, nilai unggahan koordinator, statusnya). Bila tutor mengubah nilai siswa yang punya unggahan
//   koordinator, unggahan yang menunggu menjadi "Diganti pengampu" dan koordinator diberi tahu.
// - Status: Menunggu | Dikonfirmasi | Dikembalikan | Diganti (unggahan baru koordinator) | Diganti pengampu.
// - Disimpan hanya di spreadsheet (tab NILAI UNIT di database Data Induk); tidak ada tabel Supabase.
// ============================================================================
var NU = {
  TAB: 'NILAI UNIT',
  HDR: ['ID', 'BATCH', 'WAKTU', 'TAHUN PELAJARAN', 'SEMESTER', 'ROMBEL', 'NAMA ROMBEL', 'MAPEL', 'NAMA MAPEL', 'JENIS', 'UNIT', 'NAMA UNIT',
    'WARGA BELAJAR', 'NAMA WB', 'NILAI', 'NILAI LAMA', 'KETERANGAN', 'DIISI OLEH', 'ID PENGISI', 'BUKTI', 'CATATAN', 'PENGAMPU',
    'STATUS', 'DIPUTUS OLEH', 'DIPUTUS PADA', 'CATATAN PUTUSAN'],
  PERAN_KOORD: 'Koordinator Unit',
  PUTUS_SEMUA: ['Admin', 'Superadmin', 'Kepala Sekolah', 'Koordinator Kurikulum'],
  PROP_FOLDER: 'NILAI_UNIT_FOLDER',
  MAKS_BUKTI: 3 * 1048576
};
var NU_KONFIRMASI_ = false;   // true saat menulis nilai hasil konfirmasi (hook pengampu dilewati)

function nuKoord_(p) { return !!p && p.peran === NU.PERAN_KOORD; }
// Unit yang dipegang Koordinator Unit: {kunci: 'U1,U2', nama: 'Losari'}
function nuUnitKu_(p) {
  var u = ubUnitSaya_(p);
  if (!u.length) throw new Error('Anda belum ditetapkan sebagai koordinator unit mana pun. Hubungi admin (menu Unit Belajar).');
  return { kunci: ubKunci_(u.map(function(x) { return x.id; })), nama: u.map(function(x) { return x.nama; }).join(', ') };
}
// Siswa aktif per rombel (sekali baca).
function nuWbPerRombel_() {
  var t = absBaca_('WARGA BELAJAR'), out = {};
  for (var i = 1; i < t.v.length; i++) {
    var r = t.v[i], st = sTeks_(absNilai_(t, r, 'STATUS')).trim();
    if (st && st !== 'Aktif') continue;
    var idR = sTeks_(absNilai_(t, r, 'ROMBEL')).trim();
    (out[idR] = out[idR] || []).push({ id: sTeks_(absNilai_(t, r, 'ID WB')).trim(), nisn: sTeks_(absNilai_(t, r, 'NISN')).trim(), nama: sTeks_(absNilai_(t, r, 'NAMA WB')).trim() });
  }
  Object.keys(out).forEach(function(k) { out[k].sort(function(a, b) { return a.nama.localeCompare(b.nama); }); });
  return out;
}
// Siswa rombel yang berada di unit koordinator ini.
function nuWbUnit_(p, idRombel) {
  return ubSaringWb_(absWbRombel_(idRombel), nuUnitKu_(p).kunci, null);
}
// Kelas (rombel x mapel) yang punya siswa unit koordinator ini.
function nuKelasKu_(p) {
  var per = nuWbPerRombel_(), u = nuUnitKu_(p), jumlah = {};
  return absKelas_('').filter(function(k) {
    if (jumlah[k.idRombel] === undefined) jumlah[k.idRombel] = ubSaringWb_((per[k.idRombel] || []).slice(), u.kunci, null).length;
    return jumlah[k.idRombel] > 0;
  }).map(function(k) { var s = JSON.parse(JSON.stringify(k)); s.jumlahUnit = jumlah[k.idRombel]; return s; });
}

// ---------- baca tab ----------
function nuTab_() { return absBaca_(NU.TAB, NU.HDR); }
function nuObj_(t, r, i) {
  var o = { _baris: i + 1 };
  NU.HDR.forEach(function(h) { o[h] = sTeks_(absNilai_(t, r, h)); });
  return o;
}
function nuSemua_(per) {
  var t = nuTab_(), out = [];
  for (var i = 1; i < t.v.length; i++) {
    var o = nuObj_(t, t.v[i], i);
    if (!o.ID) continue;
    if (per && (o['TAHUN PELAJARAN'] !== per.tahun || o.SEMESTER !== per.semester)) continue;
    out.push(o);
  }
  return { t: t, data: out };
}
// Entri terbaru per siswa untuk satu kelas & jenis (selain yang "Diganti" oleh unggahan baru).
function nuTerakhir_(per, idRombel, kodeMapel, jenis) {
  var out = {};
  nuSemua_(per).data.forEach(function(o) {
    if (o.ROMBEL !== String(idRombel) || o.MAPEL !== String(kodeMapel) || o.JENIS !== jenis || o.STATUS === 'Diganti') return;
    var l = out[o['WARGA BELAJAR']];
    if (!l || o.WAKTU >= l.WAKTU) out[o['WARGA BELAJAR']] = o;
  });
  return out;
}
// Teks kolom CATATAN UNIT di format .xlsx: unit siswa + unggahan koordinator.
function nuCatatanXlsx_(per, kelas, jenis, wbs) {
  var out = {}, akhir = {}, unit = {}, lab = {}, utama = '', koord = {};
  try { akhir = nuTerakhir_(per, kelas.idRombel, kelas.kodeMapel, jenis); } catch (e) {}
  try { unit = ubPetaUnit_(); lab = ubPetaSiswa_(); utama = ubUtama_(); } catch (e2) {}
  wbs.forEach(function(w) {
    var l = lab[w.id], ue = l && l.unit ? l.unit : utama, u = ue ? unit[ue] : null, bag = [];
    if (u) {
      if (koord[ue] === undefined) { try { koord[ue] = ubKoordEf_(u).length > 0; } catch (e3) { koord[ue] = false; } }
      bag.push('Unit ' + u.nama + (koord[ue] ? ' (ada Koordinator Unit)' : ''));
    }
    var a = akhir[w.id];
    if (a) bag.push('Unggahan ' + a['DIISI OLEH'] + ': ' + a.NILAI + ' · ' + nuTeksStatus_(a.STATUS));
    out[w.id] = bag.join(' · ');
  });
  return out;
}
function nuTeksStatus_(s) {
  return { 'Menunggu': 'menunggu konfirmasi pengampu', 'Dikonfirmasi': 'dikonfirmasi', 'Dikembalikan': 'dikembalikan', 'Diganti pengampu': 'diganti pengampu' }[s] || String(s || '').toLowerCase();
}

// ---------- bukti ----------
function nuFolder_() {
  var pr = PropertiesService.getScriptProperties(), id = pr.getProperty(NU.PROP_FOLDER);
  if (id) { try { return DriveApp.getFolderById(id); } catch (e) {} }
  var f = DriveApp.createFolder('TH.E-Course - Bukti Nilai Unit');
  pr.setProperty(NU.PROP_FOLDER, f.getId());
  return f;
}
function nuSimpanBukti_(dataUrl, nama) {
  var m = /^data:(image\/(?:jpeg|png|webp));base64,(.+)$/.exec(String(dataUrl || ''));
  if (!m) throw new Error('Bukti wajib berupa foto (JPG/PNG): hasil tugas, lembar penilaian, atau kegiatan.');
  if (m[2].length > NU.MAKS_BUKTI * 1.4) throw new Error('Foto bukti terlalu besar (maksimal 3 MB).');
  return nuFolder_().createFile(Utilities.newBlob(Utilities.base64Decode(m[2]), m[1], nama)).getId();
}

// ---------- unggah koordinator (dari pratinjau NilaiXlsx) ----------
// e: {bukti: dataUrl foto, catatan}
function waStafNilaiUnitKirim(token, kunci, e) {
  var p = stafDariToken_(token);
  if (!nuKoord_(p)) throw new Error('Kirim nilai unit hanya untuk Koordinator Unit.');
  e = e || {};
  var c = CacheService.getScriptCache(), mentah = c.get('nxl_' + String(kunci || ''));
  if (!mentah) throw new Error('Pratinjau sudah kedaluwarsa (lebih dari 20 menit). Unggah ulang file nilainya.');
  var d = JSON.parse(mentah);
  if (d.oleh !== p.id || !d.ku) throw new Error('Pratinjau ini dibuat oleh akun lain.');
  var per = nilPeriode_();
  if (d.tahun !== per.tahun || d.semester !== per.semester) throw new Error('Semester berjalan sudah berganti. Unggah ulang file nilainya.');
  if (!d.ubah.length) return { sukses: true, terkirim: 0 };
  var catatan = String(e.catatan || '').replace(/\s+/g, ' ').trim().slice(0, 300);
  if (catatan.length < 5) throw new Error('Tulis catatan singkat (mis. bentuk tugas nyata yang dinilai).');
  var kelas = absKelasCek_(nuKelasKu_(p), d.idRombel, d.kodeMapel);
  if (!kelas) throw new Error('Kelas ini tidak punya siswa di unit Anda.');
  var sk = nxlSaringKosong_(per, d);   // v1.151.1: nilai yang sudah tercatat tidak dikirim
  if (!sk.ubah.length) throw new Error('Semua nilai di unggahan ini sudah tercatat, tidak ada yang dikirim.');
  d.ubah = sk.ubah;
  var bukti = nuSimpanBukti_(e.bukti, 'NU_' + kelas.namaMapel + '_' + kelas.namaRombel + '.jpg');
  var h = nuKirimInti_(p, d, catatan, bukti);
  c.remove('nxl_' + String(kunci));
  return { sukses: true, terkirim: h.terkirim, batch: h.batch, pesan: h.terkirim + ' nilai terkirim. Nilai sah setelah dikonfirmasi tutor pengampu.' };
}
// Inti kirim satu (kelas x jenis) sebagai satu batch berstatus Menunggu (v1.150.0: dipakai juga format per siswa).
// d: {idRombel, kodeMapel, jenis, ubah: [{idWb, lama, baru, ket}]}, bukti = ID file Drive.
function nuKirimInti_(p, d, catatan, bukti) {
  var per = nilPeriode_();
  var kelas = absKelasCek_(nuKelasKu_(p), d.idRombel, d.kodeMapel);
  if (!kelas) throw new Error('Kelas ini tidak punya siswa di unit Anda.');
  var u = nuUnitKu_(p), batch = 'NU-' + Utilities.formatDate(new Date(), 'Asia/Jakarta', 'yyMMddHHmm') + '-' + absId_().slice(0, 4).toUpperCase();
  var lab = ubPetaSiswa_(), unitPeta = ubPetaUnit_(), utama = ubUtama_(), key = kelas.idRombel + '|' + kelas.kodeMapel, waktu = absWaktu_();
  var sah = {};
  nuWbUnit_(p, kelas.idRombel).forEach(function(w) { sah[w.id] = w; });
  var lock = LockService.getScriptLock();
  lock.waitLock(20000);
  var tutorNotif = {}, n = 0;
  try { if (typeof in2KunciMulai_ === 'function') in2KunciMulai_();   // Rancangan 06a: baca segar; simpan sebelum kunci dilepas
    var s = nuSemua_(per), t = s.t, ganti = [], baru = [];
    var idBaru = {};
    d.ubah.forEach(function(x) { if (sah[x.idWb]) idBaru[x.idWb] = true; });
    s.data.forEach(function(o) {   // unggahan lama yang masih menunggu untuk siswa yang sama -> Diganti
      if (o.STATUS !== 'Menunggu' || o.ROMBEL !== kelas.idRombel || o.MAPEL !== kelas.kodeMapel || o.JENIS !== d.jenis || !idBaru[o['WARGA BELAJAR']]) return;
      ganti.push({ r: o._baris, c: absCol_(t, 'STATUS') + 1, v: 'Diganti' }, { r: o._baris, c: absCol_(t, 'DIPUTUS PADA') + 1, v: waktu },
        { r: o._baris, c: absCol_(t, 'CATATAN PUTUSAN') + 1, v: 'Diganti unggahan ' + batch });
    });
    d.ubah.forEach(function(x) {
      var w = sah[x.idWb];
      if (!w) return;
      var l = lab[w.id], ue = l && l.unit ? l.unit : utama, tt = '';
      try { tt = pgoTutorUnit_(key, ue); } catch (eT) {}
      if (tt) tutorNotif[tt] = true;
      baru.push(absBaris_(t, {
        'ID': absId_(), 'BATCH': batch, 'WAKTU': waktu, 'TAHUN PELAJARAN': per.tahun, 'SEMESTER': per.semester, 'ROMBEL': kelas.idRombel, 'NAMA ROMBEL': kelas.namaRombel,
        'MAPEL': kelas.kodeMapel, 'NAMA MAPEL': kelas.namaMapel, 'JENIS': d.jenis, 'UNIT': ue, 'NAMA UNIT': ue && unitPeta[ue] ? unitPeta[ue].nama : '',
        'WARGA BELAJAR': w.id, 'NAMA WB': w.nama, 'NILAI': x.baru, 'NILAI LAMA': x.lama, 'KETERANGAN': x.ket, 'DIISI OLEH': p.nama, 'ID PENGISI': p.id,
        'BUKTI': bukti, 'CATATAN': catatan, 'PENGAMPU': tt, 'STATUS': 'Menunggu'
      }));
      n++;
    });
    tulisSelSekaligus_(t.sh, ganti);
    if (baru.length) t.sh.getRange(t.sh.getLastRow() + 1, 1, baru.length, baru[0].length).setValues(baru);
  } catch (eK) { if (typeof in2KunciGagal_ === 'function') in2KunciGagal_(); throw eK;
  } finally { try { if (typeof in2KunciSelesai_ === 'function') in2KunciSelesai_(); } finally { lock.releaseLock(); } }
  try { catat_(p.peran, kelas.idRombel, p.nama, 'Unggah nilai unit ' + d.jenis, kelas.namaMapel + ' ' + kelas.namaRombel + ': ' + n + ' nilai (' + batch + ', menunggu konfirmasi)', 'OK'); } catch (eC) {}
  try {
    var tt2 = Object.keys(tutorNotif);
    if (tt2.length) npKirim_('nilai_unit_tunggu', { judul: 'Konfirmasi nilai ' + d.jenis + ' ' + kelas.namaMapel, isi: p.nama + ' (Koordinator Unit ' + u.nama + ') mengunggah ' + n + ' nilai ' +
      kelas.namaMapel + ' · ' + kelas.namaRombel + '. Periksa bukti lalu konfirmasi.', aksi: 'nilai_unit', ref: 'nu|' + batch, tutor: tt2 });
  } catch (eN) {}
  return { terkirim: n, batch: batch };
}

// ---------- daftar unggahan ----------
// Hak atas satu batch: {lihat, putus}
function nuHak_(p, b, idTutor) {
  if (NU.PUTUS_SEMUA.indexOf(p.peran) >= 0) return { lihat: true, putus: true };
  if (nuKoord_(p)) {
    var milik = b['ID PENGISI'] === String(p.id), dalam = false;
    try { dalam = ubDalam_(nuUnitKu_(p).kunci, b.UNIT); } catch (e) {}
    return { lihat: milik || dalam, putus: false };
  }
  if (p.peran === 'Tutor' && idTutor) {
    var pg = b.PENGAMPU;
    if (!pg) { try { pg = pgoTutorUnit_(b.ROMBEL + '|' + b.MAPEL, b.UNIT); } catch (e2) {} }
    return { lihat: pg === idTutor, putus: pg === idTutor };
  }
  return { lihat: false, putus: false };
}
function nuIdTutor_(p) {
  if (p.peran !== 'Tutor') return '';
  try { var t = absTutorSaya_(p); return t ? t.id : ''; } catch (e) { return ''; }
}
// q: {status: 'Menunggu' | 'semua'}
function waStafNilaiUnitDaftar(token, q) {
  var p = stafDariToken_(token);
  q = q || {};
  if (NU.PUTUS_SEMUA.indexOf(p.peran) < 0 && !nuKoord_(p) && p.peran !== 'Tutor') throw new Error('Nilai unit untuk Koordinator Unit, Tutor Pengampu, dan pimpinan.');
  var per = nilPeriode_(), idTutor = nuIdTutor_(p), grup = {}, urut = [];
  nuSemua_(per).data.forEach(function(o) {
    var g = grup[o.BATCH];
    if (!g) {
      var h = nuHak_(p, o, idTutor);
      if (!h.lihat) return;
      g = grup[o.BATCH] = { batch: o.BATCH, waktu: o.WAKTU, idRombel: o.ROMBEL, rombel: o['NAMA ROMBEL'], kodeMapel: o.MAPEL, mapel: o['NAMA MAPEL'], jenis: o.JENIS,
        unit: o['NAMA UNIT'], diisiOleh: o['DIISI OLEH'], catatan: o.CATATAN, adaBukti: !!o.BUKTI, bolehPutus: h.putus, siswa: [], status: {} };
      urut.push(g);
    }
    g.siswa.push({ id: o.ID, idWb: o['WARGA BELAJAR'], nama: o['NAMA WB'], nilai: o.NILAI, lama: o['NILAI LAMA'], ket: o.KETERANGAN, status: o.STATUS,
      diputusOleh: o['DIPUTUS OLEH'], diputusPada: o['DIPUTUS PADA'], catatanPutusan: o['CATATAN PUTUSAN'] });
    g.status[o.STATUS] = (g.status[o.STATUS] || 0) + 1;
  });
  urut.forEach(function(g) {
    g.menunggu = g.status['Menunggu'] || 0;
    g.ringkas = Object.keys(g.status).map(function(k) { return g.status[k] + ' ' + k.toLowerCase(); }).join(', ');
    g.bolehPutus = g.bolehPutus && g.menunggu > 0;
  });
  var data = urut.filter(function(g) { return q.status === 'semua' || g.menunggu > 0; }).sort(function(a, b) { return b.waktu.localeCompare(a.waktu); });
  var out = { data: data, peran: { koord: nuKoord_(p), putus: NU.PUTUS_SEMUA.indexOf(p.peran) >= 0 || p.peran === 'Tutor' }, periode: 'Semester ' + per.semester + ' ' + per.tahun };
  if (nuKoord_(p)) {
    var u = nuUnitKu_(p);
    out.unit = u.nama;
    out.kelas = nuKelasKu_(p).map(function(k) { return { idRombel: k.idRombel, namaRombel: k.namaRombel, kodeMapel: k.kodeMapel, namaMapel: k.namaMapel, namaTutor: k.namaTutor, jumlahUnit: k.jumlahUnit }; });
  }
  return out;
}
function waStafNilaiUnitBukti(token, batch) {
  var p = stafDariToken_(token);
  var per = nilPeriode_(), idTutor = nuIdTutor_(p);
  var o = nuSemua_(per).data.filter(function(x) { return x.BATCH === String(batch || ''); })[0];
  if (!o || !nuHak_(p, o, idTutor).lihat) throw new Error('Unggahan tidak ditemukan atau di luar cakupan Anda.');
  if (!o.BUKTI) throw new Error('Unggahan ini tidak punya bukti.');
  var b = DriveApp.getFileById(o.BUKTI).getBlob();
  return { b64: Utilities.base64Encode(b.getBytes()), mime: b.getContentType() };
}

// ---------- konfirmasi / kembalikan ----------
// aksi: 'konfirmasi' | 'kembalikan'; catatan wajib untuk kembalikan
function waStafNilaiUnitPutus(token, batch, aksi, catatan) {
  var p = stafDariToken_(token);
  if (['konfirmasi', 'kembalikan'].indexOf(aksi) < 0) throw new Error('Aksi tidak dikenal.');
  catatan = String(catatan || '').replace(/\s+/g, ' ').trim().slice(0, 300);
  if (aksi === 'kembalikan' && catatan.length < 5) throw new Error('Tulis alasan pengembalian agar koordinator unit bisa memperbaiki.');
  var per = nilPeriode_(), idTutor = nuIdTutor_(p), waktu = absWaktu_();
  var lock = LockService.getScriptLock();
  lock.waitLock(20000);
  var rows, kelas, hasil = { tersimpan: 0, ditolak: [] };
  try { if (typeof in2KunciMulai_ === 'function') in2KunciMulai_();   // Rancangan 06a: baca segar; simpan sebelum kunci dilepas
    var s = nuSemua_(per), t = s.t;
    rows = s.data.filter(function(o) { return o.BATCH === String(batch || '') && o.STATUS === 'Menunggu'; });
    if (!rows.length) throw new Error('Tidak ada nilai yang menunggu konfirmasi di unggahan ini (mungkin sudah diputus).');
    if (!nuHak_(p, rows[0], idTutor).putus) throw new Error('Konfirmasi nilai unit oleh tutor pengampu mapel ini, atau Admin / KS / Koordinator Kurikulum.');
    kelas = { idRombel: rows[0].ROMBEL, kodeMapel: rows[0].MAPEL, namaRombel: rows[0]['NAMA ROMBEL'], namaMapel: rows[0]['NAMA MAPEL'], jenis: rows[0].JENIS };
    if (aksi === 'konfirmasi') {
      // tulis ke tab NILAI lewat jalur input biasa; pelaksana = peran luas agar semua siswa unit diterima
      var pelaksana = { id: p.id, nama: (rows[0]['DIISI OLEH'] + ' · dikonfirmasi ' + p.nama).slice(0, 80), peran: 'Admin' };
      NU_KONFIRMASI_ = true;
      try {
        hasil = nilInputInti_(pelaksana, { idRombel: kelas.idRombel, kodeMapel: kelas.kodeMapel, jenis: kelas.jenis,
          nilai: rows.map(function(o) { return { idWb: o['WARGA BELAJAR'], nilai: o.NILAI, ket: o.KETERANGAN }; }) });
      } finally { NU_KONFIRMASI_ = false; }
    }
    var st = aksi === 'konfirmasi' ? 'Dikonfirmasi' : 'Dikembalikan', ed = [];
    rows.forEach(function(o) {
      ed.push({ r: o._baris, c: absCol_(t, 'STATUS') + 1, v: st }, { r: o._baris, c: absCol_(t, 'DIPUTUS OLEH') + 1, v: p.nama },
        { r: o._baris, c: absCol_(t, 'DIPUTUS PADA') + 1, v: waktu }, { r: o._baris, c: absCol_(t, 'CATATAN PUTUSAN') + 1, v: catatan });
    });
    tulisSelSekaligus_(t.sh, ed);
  } catch (eK) { if (typeof in2KunciGagal_ === 'function') in2KunciGagal_(); throw eK;
  } finally { try { if (typeof in2KunciSelesai_ === 'function') in2KunciSelesai_(); } finally { lock.releaseLock(); } }
  try { catat_(p.peran, kelas.idRombel, p.nama, (aksi === 'konfirmasi' ? 'Konfirmasi' : 'Kembalikan') + ' nilai unit ' + kelas.jenis, kelas.namaMapel + ' ' + kelas.namaRombel + ': ' + rows.length + ' nilai (' + batch + ')', 'OK'); } catch (eC) {}
  try {
    npKirim_('nilai_unit_putus', { judul: 'Nilai ' + kelas.jenis + ' ' + kelas.namaMapel + (aksi === 'konfirmasi' ? ' dikonfirmasi' : ' dikembalikan'),
      isi: p.nama + (aksi === 'konfirmasi' ? ' mengonfirmasi ' : ' mengembalikan ') + rows.length + ' nilai ' + kelas.namaMapel + ' · ' + kelas.namaRombel + (catatan ? '. Catatan: ' + catatan : '.'),
      aksi: 'nilai_unit', ref: 'nup|' + batch + '|' + aksi, staf: [rows[0]['ID PENGISI']] });
  } catch (eN) {}
  return { sukses: true, jumlah: rows.length, tersimpan: hasil.tersimpan, ditolak: hasil.ditolak,
    pesan: aksi === 'konfirmasi' ? rows.length + ' nilai dikonfirmasi dan tersimpan.' : rows.length + ' nilai dikembalikan ke koordinator unit.' };
}

// ---------- hook: pengampu mengubah nilai siswa yang punya unggahan koordinator ----------
// Dipanggil nilInputInti_ setelah menyimpan. baru: {idWb: nilai}
function nuSetelahPengampu_(p, kelas, jenis, baru) {
  if (NU_KONFIRMASI_ || !baru || !Object.keys(baru).length) return;
  var per = nilPeriode_(), s = nuSemua_(per), t = s.t, waktu = absWaktu_(), ed = [], kena = {};
  var akhir = {};
  s.data.forEach(function(o) {
    if (o.ROMBEL !== kelas.idRombel || o.MAPEL !== kelas.kodeMapel || o.JENIS !== jenis || baru[o['WARGA BELAJAR']] === undefined) return;
    if (o.STATUS === 'Menunggu') {
      ed.push({ r: o._baris, c: absCol_(t, 'STATUS') + 1, v: 'Diganti pengampu' }, { r: o._baris, c: absCol_(t, 'DIPUTUS OLEH') + 1, v: p.nama },
        { r: o._baris, c: absCol_(t, 'DIPUTUS PADA') + 1, v: waktu }, { r: o._baris, c: absCol_(t, 'CATATAN PUTUSAN') + 1, v: 'Diisi langsung pengampu: ' + baru[o['WARGA BELAJAR']] });
      (kena[o['ID PENGISI']] = kena[o['ID PENGISI']] || []).push(o['NAMA WB'] + ' (' + o.NILAI + ' → ' + baru[o['WARGA BELAJAR']] + ')');
    } else if (o.STATUS === 'Dikonfirmasi') {
      var l = akhir[o['WARGA BELAJAR']];
      if (!l || o.WAKTU >= l.WAKTU) akhir[o['WARGA BELAJAR']] = o;
    }
  });
  Object.keys(akhir).forEach(function(id) {   // nilai yang sudah dikonfirmasi lalu diubah pengampu
    var o = akhir[id];
    if (Number(o.NILAI) !== Number(baru[id])) (kena[o['ID PENGISI']] = kena[o['ID PENGISI']] || []).push(o['NAMA WB'] + ' (' + o.NILAI + ' → ' + baru[id] + ')');
  });
  tulisSelSekaligus_(t.sh, ed);
  Object.keys(kena).forEach(function(idStaf) {
    if (!idStaf) return;
    try {
      npKirim_('nilai_unit_putus', { judul: 'Nilai ' + jenis + ' ' + kelas.namaMapel + ' diubah pengampu', isi: p.nama + ' mengubah nilai ' + kelas.namaRombel + ': ' + kena[idStaf].slice(0, 10).join(', '),
        aksi: 'nilai_unit', staf: [idStaf] });
    } catch (e) {}
  });
}

// ---------- pintu Koordinator Unit untuk unduh & pratinjau format (memakai NilaiXlsx.gs) ----------
function waStafNilaiUnitFormat(token, d) {
  var p = stafDariToken_(token);
  if (!nuKoord_(p)) throw new Error('Format nilai unit hanya untuk Koordinator Unit. Tutor memakai menu Nilai & Rapor.');
  return waStafNilaiFormat(token, d);
}
// v1.145.0: semua mapel satu rombel sekaligus (.zip, satu .xlsx per mapel, hanya siswa unitnya)
function waStafNilaiUnitFormatRombel(token, d) {
  var p = stafDariToken_(token);
  if (!nuKoord_(p)) throw new Error('Format nilai unit hanya untuk Koordinator Unit. Tutor memakai menu Nilai & Rapor.');
  return waStafNilaiFormatRombel(token, d);
}
function waStafNilaiUnitPratinjau(token, d) {
  var p = stafDariToken_(token);
  if (!nuKoord_(p)) throw new Error('Unggah nilai unit hanya untuk Koordinator Unit. Tutor memakai menu Nilai & Rapor.');
  return waStafNilaiUnggahPratinjau(token, d);
}
