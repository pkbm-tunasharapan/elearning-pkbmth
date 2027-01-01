// ============================================================================
// TUTUP SEMESTER (v1.187.0)
// ----------------------------------------------------------------------------
// Semester tetap berganti menurut kalender akademik (taSelaraskanSemester_), tetapi arsip dan penghapusan data semester
// lama DITAHAN sampai Admin menutup semester itu. Selama belum ditutup, nilainya masih bisa dilengkapi (tsPeriodeIsi_).
// Syarat menutup: semua pemeriksaan tuntas, atau ditandai Admin "sudah diperiksa" beserta alasannya.
//   Properti TS_TUTUP   : {'2026/2027|Ganjil': {oleh, pada, tgl}}
//   Properti TS_KECUALI : {'2026/2027|Ganjil': {uas: {alasan, jumlah, oleh, pada}}}
// ============================================================================
var TS = { PROP: 'TS_TUTUP', PROP_KEC: 'TS_KECUALI', JEDA_HARI: 0 };   // JEDA_HARI: jarak tutup semester -> data dihapus dari database utama
// Pemeriksaan yang harus nol atau ditandai. server = dihitung ulang di sini saat menutup; lainnya dari layar pemeriksaan.
TS.HAL = {
  rombel: { nama: 'Rombel siswa tidak cocok', server: true },
  uas: { nama: 'Nilai UAS kosong', server: true }, uts: { nama: 'Nilai UTS kosong', server: true },
  diskusi: { nama: 'Siswa tanpa nilai diskusi', server: true }, kkm: { nama: 'Nilai akhir di bawah KKM', server: true },
  wali: { nama: 'Rombel tanpa wali kelas', server: true }, kalender: { nama: 'Kalender semester berikutnya', server: true },
  materi: { nama: 'Mapel tanpa materi semester berikutnya', server: true },
  gagal: { nama: 'Input nilai yang gagal tersimpan' }, bdn: { nama: 'Jawaban diskusi belum dinilai' },
  unit: { nama: 'Nilai unit menunggu konfirmasi', server: true }, ujian: { nama: 'Remedial dan permohonan ujian' }
};

function tsBaca_(prop) {
  var s = PropertiesService.getScriptProperties().getProperty(prop);
  return s ? JSON.parse(s) : {};   // isi rusak -> galat (jangan dianggap "belum ditutup" lalu tertimpa)
}
function tsTulis_(prop, o) { PropertiesService.getScriptProperties().setProperty(prop, JSON.stringify(o)); }
function tsTutup_(per) { return tsBaca_(TS.PROP)[arsKunciPer_(per)] || null; }
function tsUrutMulai_() { var a = ARS.MULAI.split('|'); return nilUrutPer_({ tahun: a[0], semester: a[1] }); }

// Semester lama yang belum ditutup, tertua lebih dulu.
function tsBelumTutup_(kini) {
  var out = [], x = arsSebelum_(kini), awal = tsUrutMulai_(), t = tsBaca_(TS.PROP);
  while (nilUrutPer_(x) >= awal) { if (!t[arsKunciPer_(x)]) out.unshift(nilPeriode_(x)); x = arsSebelum_(x); }
  return out;
}
function tsTerbuka_(per, kini) {
  return nilUrutPer_(per) < nilUrutPer_(kini) && nilUrutPer_(per) >= tsUrutMulai_() && !tsTutup_(per);
}
// Periode tujuan input nilai/dispensasi. Tanpa d.tahun = semester berjalan; semester lama hanya selama belum ditutup.
function tsPeriodeIsi_(d) {
  var kini = nilPeriode_();
  if (!d || !d.tahun || !d.semester) return kini;
  var per = nilPeriode_({ tahun: d.tahun, semester: d.semester });
  if (nilUrutPer_(per) === nilUrutPer_(kini) || tsTerbuka_(per, kini)) return per;
  throw new Error(arsNamaPer_(per) + (tsTutup_(per) ? ' sudah ditutup. Admin dapat membukanya lagi di Kesiapan Semester selama datanya belum dipindahkan ke arsip.' : ' tidak dapat diisi.'));
}
// Warga belajar sebuah rombel pada periode per (sesudah kenaikan kelas, anggotanya sudah di rombel lain).
function tsWbRombel_(idRombel, per, kini) {
  if (per.tahun === kini.tahun) return absWbRombel_(idRombel);
  return tsWbSemua_(per, kini)[idRombel] || [];
}
function tsWbSemua_(per, kini) {
  var rb = absBaca_('ROMBEL'), rk = nilRiwayatKtx_(), out = {};
  for (var i = 1; i < rb.v.length; i++) {
    var id = sTeks_(absNilai_(rb, rb.v[i], 'ID ROMBEL')).trim();
    if (id) absWbRombel_(id).forEach(function(w) {
      var r = nilRombelPeriode_(rk, w.id, id, per, kini);
      if (r) (out[r] = out[r] || []).push(w);
    });
  }
  Object.keys(out).forEach(function(r) { out[r].sort(function(a, b) { return a.nama.localeCompare(b.nama); }); });
  return out;
}

// ---------- boleh dihapus dari database utama? ----------
function tsTglBersih_(per) {
  var t = tsTutup_(per);
  if (!t) return '';
  var dasar = String(t.tgl || '') > String(per.sampai) ? String(t.tgl) : String(per.sampai), b = dasar.split('-');
  return new Date(Date.UTC(Number(b[0]), Number(b[1]) - 1, Number(b[2]) + TS.JEDA_HARI)).toISOString().slice(0, 10);
}
function tsBolehBersih_(per) { var t = tsTglBersih_(per); return !!t && absHariIni_() >= t; }

// ---------- pemeriksaan (bentuk sama dengan nl_staf_semester di Supabase) ----------
function tsPeriksa_(p, per, kini) {
  var memo = !SHEET_MEMO_;
  if (memo) SHEET_MEMO_ = {};
  try {
    var k = nilKtx_(per), kelas = nilKelasBoleh_(p), bobot = k.at.bobot || {}, nilai = [];
    if (per.tahun !== kini.tahun) { k.wb = tsWbSemua_(per, kini); kelas.forEach(function(kl) { k.wb[kl.idRombel] = k.wb[kl.idRombel] || []; }); }
    kelas.forEach(function(kl) {
      var o = { kelas: kl, siswa: 0, uts: [], uas: [], diskusi: [], kkm: [] };
      nilRekapKelas_(k, kl).forEach(function(x) {
        o.siswa++;
        if (!x.akhirManual) {
          if (Number(bobot.uts) > 0 && x.uts.nilai === null) o.uts.push(x.nama);
          if (Number(bobot.uas) > 0 && x.uas.nilai === null) o.uas.push(x.nama);
          if (Number(bobot.diskusi) > 0 && x.diskusi === null) o.diskusi.push(x.nama);
        }
        if (x.lengkap && !x.tuntas) o.kkm.push(x.nama);
      });
      if (o.uts.length + o.uas.length + o.diskusi.length + o.kkm.length) nilai.push(o);
    });
    var rb = absBaca_('ROMBEL'), wali = [];
    for (var i = 1; i < rb.v.length; i++) {
      if (sTeks_(absNilai_(rb, rb.v[i], 'ID ROMBEL')).trim() && absBenar_(absNilai_(rb, rb.v[i], 'AKTIF')) && !sTeks_(absNilai_(rb, rb.v[i], 'TUTOR')).trim())
        wali.push(sTeks_(absNilai_(rb, rb.v[i], 'NAMA ROMBEL')).trim());
    }
    var unit = {};
    nuSemua_(per).data.forEach(function(o) { if (o.STATUS === 'Menunggu') unit[o.BATCH] = true; });
    var d = { periode: per, unit: Object.keys(unit).length, peran: nilKelasData_(p).peran, dihitung: Date.now(), basi: false, rombel: tsRombelBeda_(per), mulaiBerikut: null, hariLagi: null,
      jumlahKelas: kelas.length, nilai: nilai, gagal: [], wali: wali.sort(), materi: null };
    if (per.semester === 'Ganjil') {
      var cfg = taBaca_(), j = String(cfg.label || '').trim() === per.tahun ? taJadwal_(cfg) : null;
      if (j && j[2] && j[2][0]) d.mulaiBerikut = taIsoLokal_(j[2][0].a);
      if (String(cfg.label || '').trim() !== per.tahun) d.mulaiBerikut = kini.dari;   // tahun ajaran berikutnya sudah berjalan
      d.materi = tsMateriKosong_(cfg);
    }
    return d;
  } finally { if (memo) SHEET_MEMO_ = null; }
}
// v1.189.0: siswa yang rombelnya patut dicurigai salah. Tiga tanda:
//   akun      : rombel akun belajar berbeda dari Data Induk (absensi, diskusi, dan ujiannya tercatat di rombel lain);
//   riwayat   : absensi/diskusinya masih tercatat atas rombel lama (akun dipindah tanpa membawa riwayat, mis. impor Dapodik);
//   data      : absensi atau nilai diskusinya di mapel rombel lain lebih banyak daripada di mapel rombel sekarang. Rapor hanya membaca
//               mapel rombel sekarang, jadi datanya tidak terhitung (v1.205.1; dulu melihat absensi terakhir, sehingga siswa yang
//               sudah dipindah dan datanya sudah lengkap tertandai terus).
function tsRombelBeda_(per) {
  var bm = sswBacaBm_(), out = [], milik = {}, isi = {}, nAkun = {}, jejak = {};
  sswCocokkan_(bm, sswBacaMenu_());
  bm.rows.forEach(function(s) { var k = normNama_(s.nama); nAkun[k] = (nAkun[k] || 0) + 1; });
  function catatJejak(k, r) { if (nAkun[k] === 1 && r) { var j = jejak[k] || (jejak[k] = {}); j[r] = (j[r] || 0) + 1; } }   // nama ganda tidak bisa dibedakan
  var vj = getSheetData(CONFIG.SHEETS.JAWABAN), hj = (vj[0] || []).map(function(x) { return String(x).trim(); }), jN = hj.indexOf('Nama Siswa'), jR = hj.indexOf('ID Rombel');
  var jM = hj.indexOf('ID Mapel'), jJ = hj.indexOf('Jenis'), jS = hj.indexOf('Nilai'), jW = hj.indexOf('Waktu Kirim');
  mapelAktifSemua_().forEach(function(m) { milik[String(m.idMapel)] = String(m.idRombel); });
  function catatIsi(rombel, k, idMapel, apa) {
    var r = milik[idMapel], x;
    if (!r) return;
    x = isi[rombel + '|' + k] || (isi[rombel + '|' + k] = {});
    x = x[r] || (x[r] = { absensi: 0, diskusi: 0 });
    x[apa]++;
  }
  if (jN >= 0 && jR >= 0) vj.slice(1).forEach(function(r) {
    var k = normNama_(r[jN]), rb = String(r[jR]).trim();
    catatJejak(k, rb);
    if (jM < 0 || jJ < 0 || jS < 0 || sTeks_(r[jJ]).trim() !== 'Diskusi' || !sTeks_(r[jS]).trim()) return;
    var tgl = jW >= 0 && per.dari ? absTgl_(r[jW]) : '';
    if (tgl && (tgl < per.dari || tgl > per.sampai)) return;
    catatIsi(rb, k, sTeks_(r[jM]).trim(), 'diskusi');
  });
  abBaca_(null).forEach(function(a) {
    catatJejak(a.kunciNama, a.idRombel);
    if (a.smt === per.smt) catatIsi(a.idRombel, a.kunciNama, a.idMapel, 'absensi');
  });
  bm.rows.forEach(function(s) {
    var w = s.wb;
    if (!w || w.status === 'Nonaktif') return;
    var akun = !!w.namaRombel && sswKunciKelas_(w.namaRombel) !== sswKunciKelas_(s.namaRombel);
    var k = normNama_(s.nama), x = isi[s.rombel + '|' + k] || {}, sini = x[s.rombel] || { absensi: 0, diskusi: 0 };
    var lain = Object.keys(x).filter(function(r) { return r !== s.rombel && (x[r].absensi > sini.absensi || x[r].diskusi > sini.diskusi); })
      .sort(function(p, q) { return x[q].absensi + x[q].diskusi - x[p].absensi - x[p].diskusi; })[0];
    var sisa = Object.keys(jejak[k] || {}).filter(function(r) { return r !== s.rombel; })
      .map(function(r) { return { rombel: r, nama: bm.namaRombel[r] || r, jumlah: jejak[k][r] }; });
    if (!akun && !lain && !sisa.length) return;
    out.push({ nama: s.nama, idRombel: s.rombel, induk: w.namaRombel || '-', akun: s.namaRombel, bedaAkun: akun, riwayat: sisa,
      aktif: lain ? (bm.namaRombel[lain] || lain) : '', jumlahAktif: lain ? x[lain].absensi : 0, sini: lain ? sini : null, sana: lain ? x[lain] : null });
  });
  return out.sort(function(a, b) { return a.nama.localeCompare(b.nama); });
}
// Mapel e-learning aktif tanpa materi aktif di semester 2.
function tsMateriKosong_(cfg) {
  var m = kmMateri_(), c = m.c, v = m.sheet.getDataRange().getValues(), ada = {};
  for (var i = 1; i < v.length; i++) {
    if (sTeks_(v[i][c.jenis - 1]).trim() !== 'Materi' || sTeks_(v[i][c.status - 1]).trim() !== 'Aktif') continue;
    var s = taParse_(cfg, v[i][c.sesi - 1]);
    if (s && s.smt === 2) ada[sTeks_(v[i][c.idMapel - 1]).trim()] = true;
  }
  return mapelAktifSemua_().filter(function(x) { return !ada[x.idMapel]; }).map(function(x) { return { idMapel: x.idMapel, namaMapel: x.namaMapel, idRombel: x.idRombel }; });
}
// Jumlah per pemeriksaan yang dihitung server.
function tsHitung_(d) {
  var n = function(k) { return d.nilai.reduce(function(a, x) { return a + x[k].length; }, 0); };
  var out = { uas: n('uas'), uts: n('uts'), diskusi: n('diskusi'), kkm: n('kkm'), wali: d.wali.length, unit: d.unit, rombel: d.rombel.length };
  if (d.periode.semester === 'Ganjil') { out.kalender = d.mulaiBerikut ? 0 : 1; out.materi = (d.materi || []).length; }
  return out;
}
// Yang menghalangi penutupan. jumlah[hal] tidak ada = belum diperiksa. Tanda "sudah diperiksa" gugur bila jumlahnya bertambah.
function tsHalangan_(jumlah, kecuali, semester) {
  var out = [];
  Object.keys(TS.HAL).forEach(function(h) {
    if (semester === 'Genap' && (h === 'kalender' || h === 'materi')) return;
    var n = jumlah[h], k = kecuali[h];
    if (typeof n !== 'number' || isNaN(n) || n < 0) { out.push(TS.HAL[h].nama + ' (belum diperiksa)'); return; }
    if (n > 0 && !(k && n <= Number(k.jumlah))) out.push(TS.HAL[h].nama + ' (' + n + ')');
  });
  return out;
}

// ============================================================================
// ENDPOINT
// ============================================================================
// Semester yang harus ditutup lebih dulu: yang lama & belum ditutup; bila tidak ada, semester berjalan.
function tsStatus_() {
  var kini = nilPeriode_(), belum = tsBelumTutup_(kini), per = belum[0] || kini, a = arsCari_(function(x) { return x.tahun === per.tahun && x.semester === per.semester; });
  var lalu = arsSebelum_(kini), al = arsCari_(function(x) { return x.tahun === lalu.tahun && x.semester === lalu.semester; }), tl = tsTutup_(lalu);
  return { kini: kini, periode: per, lampau: belum.length > 0, tutup: tsTutup_(per), kecuali: tsBaca_(TS.PROP_KEC)[arsKunciPer_(per)] || {},
    arsip: a ? arsRingkas_(a) : null,
    // semester lalu yang sudah ditutup: masih bisa dibuka lagi selama datanya belum mulai dipindahkan
    lalu: tl ? { periode: nilPeriode_(lalu), tutup: tl, arsip: al ? arsRingkas_(al) : null, bisaBuka: !(al && arsMulaiBersih_(al)), tglBersih: tsTglBersih_(nilPeriode_(lalu)) } : null };
}
function waStafSemesterStatus(token) {
  var p = arsWajib_(token), s = tsStatus_();
  s.admin = p.peran === 'Admin';
  return s;
}
// Pemeriksaan semester lama yang belum ditutup (semester berjalan dibaca aplikasi dari Supabase).
function waStafSemesterPeriksa(token) {
  var p = arsWajib_(token), s = tsStatus_();
  return tsPeriksa_(p, s.periode, s.kini);
}
// Siswa yang rombelnya tidak cocok (dipisah: tidak ada di ringkasan Supabase).
function waStafSemesterRombel(token) {
  arsWajib_(token);
  return { data: tsRombelBeda_(tsStatus_().periode) };
}
// Admin: pindahkan riwayat belajar yang tertinggal di rombel lama ke rombel akun sekarang. Diperiksa ulang di server.
function waAdminSemesterRiwayat(token, d) {
  var p = wajibAdmin_(token), lock = LockService.getScriptLock();
  d = d || {};
  lock.waitLock(30000);
  try { in2KunciMulai_();
    var s = tsRombelBeda_(tsStatus_().periode).filter(function(x) { return x.nama === String(d.nama || '') && x.idRombel === String(d.idRombel || ''); })[0];
    if (!s || !s.riwayat.length) throw new Error('Tidak ada riwayat yang tertinggal untuk siswa ini. Ketuk Periksa ulang.');
    if (s.bedaAkun) throw new Error('Rombel akunnya belum sama dengan Data Induk. Samakan dulu di Sinkron & Data Ganda.');
    var hasil = {};
    s.riwayat.forEach(function(r) {
      var h = idsPindahJejak_({ nama: s.nama, rombel: r.rombel }, { nama: s.nama, rombel: s.idRombel });
      Object.keys(h).forEach(function(k) { hasil[k] = (hasil[k] || 0) + h[k]; });
    });
    catat_('Admin', p.id, p.nama, 'Pindahkan riwayat belajar', s.nama + ': ' + s.riwayat.map(function(r) { return r.nama; }).join(', ') + ' → ' + s.akun + ' · ' + JSON.stringify(hasil), 'OK');
    return { sukses: true, jejak: hasil };
  } catch (eKunci) { in2KunciGagal_(); throw eKunci; } finally { try { in2KunciSelesai_(); } finally { lock.releaseLock(); } }
}
function tsCocokPeriode_(d) {
  var s = tsStatus_();
  if (!d || String(d.tahun) !== s.periode.tahun || String(d.semester) !== s.periode.semester) throw new Error('Semester yang diperiksa sudah berubah. Muat ulang halaman ini.');
  return s;
}
// d: {tahun, semester, hal, jumlah, alasan}; alasan kosong = cabut tanda.
function waAdminSemesterTandai(token, d) {
  var p = wajibAdmin_(token), s = tsCocokPeriode_(d), hal = String(d.hal || ''), alasan = String(d.alasan || '').trim(), n = Number(d.jumlah);
  if (!TS.HAL.hasOwnProperty(hal)) throw new Error('Pemeriksaan tidak dikenal.');
  if (alasan && (alasan.length < 5 || !(n > 0))) throw new Error('Tulis alasan (minimal 5 huruf).');
  if (s.tutup) throw new Error('Semester ini sudah ditutup.');
  var lock = LockService.getScriptLock();
  lock.waitLock(20000);
  try {
    var o = tsBaca_(TS.PROP_KEC), k = arsKunciPer_(s.periode), x = o[k] || (o[k] = {});
    if (alasan) x[hal] = { alasan: alasan.slice(0, 200), jumlah: n, oleh: p.nama, pada: absWaktu_() }; else delete x[hal];
    tsTulis_(TS.PROP_KEC, o);
  } finally { lock.releaseLock(); }
  arsLog_(p, alasan ? 'Ditandai sudah diperiksa' : 'Tanda diperiksa dicabut', arsNamaPer_(s.periode), TS.HAL[hal].nama + (alasan ? ' (' + n + '): ' + alasan : ''), '', '');
  return tsStatus_();
}
// d: {tahun, semester, jumlah: {gagal, bdn, ujian}}
function waAdminSemesterTutup(token, d) {
  var p = wajibAdmin_(token), s = tsCocokPeriode_(d), per = s.periode;
  if (s.tutup) throw new Error(arsNamaPer_(per) + ' sudah ditutup.');
  var jumlah = tsHitung_(tsPeriksa_(p, per, s.kini)), kirim = d.jumlah || {};
  Object.keys(TS.HAL).forEach(function(h) { if (!TS.HAL[h].server) jumlah[h] = typeof kirim[h] === 'number' ? kirim[h] : undefined; });
  var kurang = tsHalangan_(jumlah, s.kecuali, per.semester);
  if (kurang.length) throw new Error('Belum bisa ditutup: ' + kurang.join('; ') + '.');
  var lock = LockService.getScriptLock();
  lock.waitLock(20000);
  try {
    var o = tsBaca_(TS.PROP), k = arsKunciPer_(per);
    if (!o[k]) { o[k] = { oleh: p.nama, pada: absWaktu_(), tgl: absHariIni_() }; tsTulis_(TS.PROP, o); }
  } finally { lock.releaseLock(); }
  try { nilVersiGanti_(); } catch (e) {}
  arsLog_(p, 'Tutup semester', arsNamaPer_(per), Object.keys(s.kecuali).map(function(h) { return h + ': ' + s.kecuali[h].alasan; }).join('; '), '', '');
  // semester yang masih berjalan: arsip dimulai pemicu harian begitu semesternya berganti (data & nilai final)
  if (s.lampau) arsMulai_(per, 'Reguler', p.nama);
  return { sukses: true, lampau: s.lampau };
}
// Batalkan penutupan, selama datanya belum mulai dipindahkan dari database utama. d: {tahun, semester}
function waAdminSemesterBuka(token, d) {
  var p = wajibAdmin_(token), per = nilPeriode_({ tahun: d && d.tahun, semester: d && d.semester }), k = arsKunciPer_(per);
  if (!tsTutup_(per)) throw new Error(arsNamaPer_(per) + ' belum ditutup.');
  var lock = LockService.getScriptLock();
  lock.waitLock(20000);
  try {
    var a = arsCari_(function(x) { return x.tahun === per.tahun && x.semester === per.semester; });
    if (a && arsMulaiBersih_(a)) throw new Error('Data ' + arsNamaPer_(per) + ' sudah dipindahkan ke arsip, jadi tidak bisa dibuka lagi.');
    var o = tsBaca_(TS.PROP);
    delete o[k];
    tsTulis_(TS.PROP, o);
  } finally { lock.releaseLock(); }
  try { nilVersiGanti_(); } catch (e) {}
  arsLog_(p, 'Buka lagi semester', arsNamaPer_(per), '', '', '');
  return { sukses: true };
}
