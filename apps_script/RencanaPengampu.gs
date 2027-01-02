// ============================================================================
// v1.202.0: RENCANA PENGAMPU SEMESTER BERIKUTNYA
// - Terbuka setelah Admin menutup semester (TutupSemester.gs). Rencana dimulai kosong: Admin/Kepala Sekolah memetakan ulang
//   tutor per rombel x mapel x unit sambil melihat pengampu semester sebelumnya.
// - Penugasan yang sedang berlaku TIDAK berubah sampai semesternya berganti. Rencana yang sudah ditetapkan diterapkan oleh
//   pemicu (malam pergantian semester, atau +-1 menit setelah ditetapkan bila semesternya sudah berjalan).
// - Yang diterapkan: tab PENUGASAN ONLINE, tutor di ENROLL MAPEL, akses e-learning, dan tutor di jadwal mingguan (v1.206.0).
// - v1.206.0: SATU DAFTAR. Layar Pengampu membaca & menulis semester berjalan maupun yang disiapkan lewat fungsi di file ini
//   (jenis 'kini' / 'lanjut'). Tiap kelas x unit punya tutor online dan tutor tatap muka. Tutor tatap muka disimpan sebagai
//   baris JENIS "Tatap" ('-' = tidak ada tatap muka); tanpa baris itu dipakai tutor di jadwal mingguan. Lihat AmpuanTatap.gs.
// - Pengampu semester lama disimpan sebagai baris JENIS "Riwayat": dipakai leger semester lama dan kolom "semester lalu".
//   Properti RPG_META: {'2026/2027|Genap': {tetap: {oleh, pada, kosong}, berlaku: {pada, jumlah, tanpaAkun}, galat}}
// ============================================================================
var RPG = { TAB: 'RENCANA PENGAMPU', HDR: ['PERIODE', 'JENIS', 'ROMBEL', 'MAPEL', 'UNIT', 'TUTOR', 'DIUBAH OLEH', 'DIUBAH PADA'],
  PROP: 'RPG_META', PEMICU: 'pemicuRencanaPengampu', MAKS: 3000 };

function rpgSesudah_(per) {
  var y = nilAwalTahun_(per.tahun);
  return nilPeriode_(per.semester === 'Genap' ? { tahun: (y + 1) + '/' + (y + 2), semester: 'Ganjil' } : { tahun: y + '/' + (y + 1), semester: 'Genap' });
}
// Semester yang disiapkan: semester berjalan bila semester lalu baru ditutup dan rencananya belum berlaku; selain itu semester berikutnya.
function rpgTujuan_() {
  var kini = nilPeriode_(), lalu = nilPeriode_(arsSebelum_(kini)), m = tsBaca_(RPG.PROP), mk = m[arsKunciPer_(kini)] || {};
  var langsung = !tsTutup_(kini) && nilUrutPer_(lalu) >= tsUrutMulai_() && !mk.berlaku;
  var per = langsung ? kini : rpgSesudah_(kini), asal = langsung ? lalu : kini;
  return { periode: per, asal: asal, langsung: langsung, terbuka: !!tsTutup_(asal), meta: m[arsKunciPer_(per)] || {} };
}
function rpgMetaUbah_(per, fn) {
  var o = tsBaca_(RPG.PROP), k = arsKunciPer_(per), x = o[k] || (o[k] = {});
  fn(x);
  tsTulis_(RPG.PROP, o);
}
function rpgBaca_() {
  var t = absBaca_(RPG.TAB, RPG.HDR), out = [];
  for (var i = 1; i < t.v.length; i++) {
    var r = RPG.HDR.map(function(h) { return sTeks_(absNilai_(t, t.v[i], h)).trim(); });
    if (r[0] && r[5]) out.push(r);
  }
  return { sh: t.sh, data: out, baris: t.v.length - 1 };
}
// Tulis ulang seluruh isi tab sekaligus; sisa baris lama dikosongkan.
function rpgTulis_(t, data) {
  var n = Math.max(data.length, t.baris), isi = [];
  for (var i = 0; i < n; i++) isi.push(data[i] || RPG.HDR.map(function() { return ''; }));
  if (n) t.sh.getRange(2, 1, n, RPG.HDR.length).setNumberFormat('@').setValues(isi);
  absLupakan_(RPG.TAB);
}
// 'rombel|mapel' -> {idUnit: idTutor}
function rpgPeta_(data, per, jenis) {
  var out = {}, kp = arsKunciPer_(per);
  data.forEach(function(r) { if (r[0] === kp && r[1] === jenis) (out[r[2] + '|' + r[3]] = out[r[2] + '|' + r[3]] || {})[r[4]] = r[5]; });
  return out;
}
// Tutor Online kelas key untuk unit u pada semester per: semester lama dari riwayat bila ada, selain itu penugasan sekarang.
function rpgTutorPer_(key, u, per) {
  try {
    if (per && nilUrutPer_(per) < nilUrutPer_(nilPeriode_()) && (tsBaca_(RPG.PROP)[arsKunciPer_(rpgSesudah_(per))] || {}).berlaku) {
      var h = rpgPeta_(rpgBaca_().data, per, 'Riwayat')[key] || {};
      return h[u] || (u ? '' : h[ubUtama_()] || h[Object.keys(h)[0]]) || '';
    }
  } catch (e) {}
  return null;
}

// Sumber yang dilihat layar Pengampu. jenis: 'kini' | 'lanjut' | 'auto' (semester yang disiapkan bila sudah terbuka).
function rpgSumber_(jenis) {
  var t = rpgTujuan_(), kini = nilPeriode_(), pilihan = t.terbuka ? (t.langsung ? ['lanjut'] : ['lanjut', 'kini']) : ['kini'];
  var j = jenis === 'kini' || jenis === 'lanjut' ? jenis : (t.terbuka ? 'lanjut' : 'kini');
  t.jenis = j;
  t.pilihan = pilihan.map(function(x) { return { jenis: x, nama: arsNamaPer_(x === 'lanjut' ? t.periode : kini) }; });
  if (j === 'kini') { t.periode = kini; t.asal = nilPeriode_(arsSebelum_(kini)); t.langsung = false; t.meta = {}; t.tutup = !!tsTutup_(kini); }
  return t;
}
function rpgData_(p, jenis) {
  var t = rpgSumber_(jenis || 'lanjut'), kini = t.jenis === 'kini', pt = absPetaTutor_(), jumlah = utuJumlah_(), sekarang = pgoPeta_(), jad = pgoJadwal_(absHariIni_()), d = rpgBaca_().data, tatap = rpgTatap_(d, t.periode);
  var unit = ubUnit_().filter(function(u) { return u.aktif; }).map(function(u) { return { id: u.id, nama: u.nama }; });
  var baru = rpgPeta_(d, t.periode, 'Rencana'), riwayat = rpgPeta_(d, t.asal, 'Riwayat'), adaRiwayat = Object.keys(riwayat).length > 0, nama = {}, kosong = 0, total = 0;
  if (kini) {   // semester berjalan: yang dipetakan = penugasan yang sedang berlaku
    baru = {};
    Object.keys(sekarang).forEach(function(k) { var o = sekarang[k]; baru[k] = {}; unit.forEach(function(u) { var id = o.unit[u.id] || o.semua; if (id) baru[k][u.id] = id; }); });
  }
  var pakai = function(id) { if (id) nama[id] = pt[id] ? pt[id].nama : id; return id || ''; };
  var item = pgoPasangan_().map(function(k) {
    var key = k.idRombel + '|' + k.kodeMapel, o = sekarang[key] || { semua: '', unit: {} }, j = jad[key] || { semua: [], unit: {} }, b = baru[key] || {}, r = riwayat[key] || {}, tm = tatap[key] || {}, js = jumlah[k.idRombel] || {};
    return { idRombel: k.idRombel, namaRombel: k.namaRombel, kodeMapel: k.kodeMapel, namaMapel: k.namaMapel,
      unit: unit.filter(function(u) { return js[u.id] || (kini ? o.unit[u.id] : b[u.id] || (adaRiwayat ? r[u.id] : o.unit[u.id])) || tm[u.id]; }).map(function(u) {
        var tb = b[u.id] && pt[b[u.id]] && pt[b[u.id]].aktif ? b[u.id] : '';   // tutor yang sudah nonaktif = belum ada
        if (js[u.id]) { total++; if (!tb) kosong++; }
        return { unit: u.id, namaUnit: u.nama, siswa: js[u.id] || 0, lama: pakai(adaRiwayat ? r[u.id] : (kini ? '' : o.unit[u.id] || o.semua)), baru: pakai(tb),
          tatap: pakai(tm[u.id]), jam: !!(j.semua.length || (j.unit[u.id] || []).length),
          tatapMuka: j.semua.concat(j.unit[u.id] || []).filter(function(x, i, a) { return a.indexOf(x) === i; }).map(pakai) };
      }) };
  });
  var m = t.meta, kelola = jadPeran_(p).kelola;
  return { periode: t.periode, asal: t.asal, jenis: t.jenis, pilihan: t.pilihan, tutup: !!t.tutup, terbuka: t.terbuka, langsung: t.langsung, kelola: kelola, ubah: kelola && (kini || t.terbuka),
    mulai: kini || t.langsung ? '' : taGantiPada_(t.asal), tetap: m.tetap || null, galat: m.galat || '', kosong: kosong, total: total, item: item, unit: unit, nama: nama,
    tutor: Object.keys(pt).map(function(k) { return pt[k]; }).filter(function(x) { return x.aktif; })
      .map(function(x) { return { id: x.id, nama: x.nama }; }).sort(function(a, b) { return a.nama.localeCompare(b.nama); }) };
}
// v1.212.0: untuk Kelola Pengguna. kini = semester pemilik akses e-learning sekarang; lanjut = semester yang disiapkan
// (null bila belum dibuka), isi: {idPengguna: [{nama, n: jumlah rombel}]}.
function rpgAmpuPengguna_() {
  try {
    var t = rpgTujuan_(), out = { kini: arsNamaPer_(t.terbuka ? t.asal : nilPeriode_()), lanjut: null };
    if (!t.terbuka) return out;
    var pt = absPetaTutor_(), akun = pgoAkunTutor_(), nama = {}, unit = {}, r = rpgPeta_(rpgBaca_().data, t.periode, 'Rencana'), hit = {}, isi = {};
    pgoPasangan_().forEach(function(k) { nama[k.idRombel + '|' + k.kodeMapel] = k.namaMapel; });
    ubUnit_().forEach(function(u) { if (u.aktif) unit[u.id] = true; });
    Object.keys(r).forEach(function(key) {
      if (!nama[key]) return;
      Object.keys(r[key]).forEach(function(u) {
        var id = r[key][u];
        if (!unit[u] || !pt[id] || !pt[id].aktif) return;
        (akun[id] || []).forEach(function(a) { var h = hit[a.id] = hit[a.id] || {}; (h[nama[key]] = h[nama[key]] || {})[key.split('|')[0]] = true; });
      });
    });
    Object.keys(hit).forEach(function(id) {
      isi[id] = Object.keys(hit[id]).sort().map(function(m) { return { nama: m, n: Object.keys(hit[id][m]).length }; });
    });
    out.lanjut = { nama: arsNamaPer_(t.periode), mulai: t.langsung ? '' : taGantiPada_(t.asal), tetap: !!t.meta.tetap, isi: isi };
    return out;
  } catch (e) { pmlCatatGalat_('server', 'rpgAmpuPengguna_', String(e && e.message || e), e && e.stack, '', ''); return null; }
}
// d: {jenis: 'kini' | 'lanjut' | 'auto'}; tanpa d (aplikasi lama) = semester yang disiapkan.
function waStafRencanaPengampu(token, d) {
  var p = stafDariToken_(token);
  if (!jadPeran_(p).lihatSemua) throw new Error('Peran Anda tidak dapat melihat penugasan tutor.');
  return rpgData_(p, d && d.jenis);
}
function rpgCek_(periode) {
  var t = rpgTujuan_();
  if (String(periode || '') !== arsKunciPer_(t.periode)) throw new Error('Semester yang disiapkan sudah berubah. Muat ulang halaman ini.');
  if (!t.terbuka) throw new Error(arsNamaPer_(t.asal) + ' belum ditutup. Tutup dulu di Kesiapan Semester.');
  return t;
}
// d: {periode: 'tahun|semester', jenis: 'kini' | 'lanjut', baris: [{idRombel, kodeMapel, unit, idTutor ('' = kosongkan), tatap ('' = tidak ada)}]}
// idTutor / tatap yang tidak dikirim tidak diubah.
function waStafRencanaPengampuSimpan(token, d) {
  var p = pgoWajib_(token), pt = absPetaTutor_(), sah = {}, unitSah = {}, n = 0;
  var baris = (d && Array.isArray(d.baris) ? d.baris : []).slice(0, RPG.MAKS);
  if (!baris.length) throw new Error('Belum ada perubahan.');
  pgoPasangan_().forEach(function(k) { sah[k.idRombel + '|' + k.kodeMapel] = true; });
  ubUnit_().forEach(function(u) { if (u.aktif) unitSah[u.id] = true; });
  baris.forEach(function(x) {
    x.idRombel = String(x.idRombel || ''); x.kodeMapel = String(x.kodeMapel || ''); x.unit = String(x.unit || '');
    if (!sah[x.idRombel + '|' + x.kodeMapel]) throw new Error('Mapel ' + x.kodeMapel + ' tidak ada di rombel itu.');
    if (!unitSah[x.unit]) throw new Error('Unit tidak dikenal atau nonaktif.');
    [x.idTutor, x.tatap].forEach(function(id) { if (id && (!pt[id] || !pt[id].aktif)) throw new Error('Tutor tidak ditemukan atau nonaktif.'); });
  });
  if (d.jenis === 'kini') return rpgSimpanKini_(token, p, d.periode, baris);
  var lock = LockService.getScriptLock();
  lock.waitLock(30000);
  try {
    var t = rpgCek_(d.periode), kp = arsKunciPer_(t.periode), b = rpgBaca_(), idx = {}, kini = absWaktu_();
    b.data.forEach(function(r, i) { if (r[0] === kp && r[1] === 'Rencana') idx[r[2] + '|' + r[3] + '|' + r[4]] = i; });
    n += rpgTatapTulis_(b.data, kp, baris, p.nama, kini);
    baris.forEach(function(x) {
      if (x.idTutor === undefined) return;
      var k = x.idRombel + '|' + x.kodeMapel + '|' + x.unit, i = idx[k], lama = i === undefined ? '' : b.data[i][5], isi = String(x.idTutor || '');
      if (lama === isi) return;
      n++;
      var r = [kp, 'Rencana', x.idRombel, x.kodeMapel, x.unit, isi, p.nama, kini];
      if (i === undefined) { idx[k] = b.data.length; b.data.push(r); } else b.data[i] = r;
    });
    if (n) rpgTulis_(b, b.data.filter(function(r) { return r[5]; }));
  } finally { try { SpreadsheetApp.flush(); } catch (eF) {} lock.releaseLock(); }
  if (n) catat_(p.peran, '-', p.nama, 'Rencana pengampu', arsNamaPer_(t.periode) + ': ' + n + ' berubah', 'OK');
  var out = rpgData_(p);
  out.diubah = n;
  return out;
}
// Semester berjalan: tutor online ke PENUGASAN ONLINE, tutor tatap muka ke daftar "Tatap", lalu jadwal mingguan mengikuti mulai hari ini.
function rpgSimpanKini_(token, p, periode, baris) {
  var per = nilPeriode_(), kp = arsKunciPer_(per), t = rpgTujuan_(), out = { tanpaAkun: [] }, n = 0;
  if (String(periode || '') !== kp || (t.terbuka && t.langsung)) throw new Error('Semester sudah berganti. Muat ulang halaman ini.');
  var on = baris.filter(function(x) { return x.idTutor !== undefined; });
  if (on.length) {
    var r = rpgBarisKini_(on, pgoPeta_(), ubUnit_().filter(function(u) { return u.aktif; }).map(function(u) { return u.id; }));
    if (r.baris.length) { var h = pgoSimpan_(p, r.baris, function(k) { return r.kosong[k]; }); n += h.diubah; out.tanpaAkun = h.tanpaAkun; }
  }
  var tm = baris.filter(function(x) { return x.tatap !== undefined; }), jadwal = null;
  if (tm.length) {
    var lock = LockService.getScriptLock(), nt = 0;
    lock.waitLock(30000);
    try { var b = rpgBaca_(); nt = rpgTatapTulis_(b.data, kp, tm, p.nama, absWaktu_()); if (nt) rpgTulis_(b, b.data); } finally { try { SpreadsheetApp.flush(); } catch (eF) {} lock.releaseLock(); }
    n += nt;
    var keys = {};
    tm.forEach(function(x) { keys[x.idRombel + '|' + x.kodeMapel] = true; });
    jadwal = jadSelarasTatap_(p, per, keys, t.terbuka);
  }
  if (n) catat_(p.peran, '-', p.nama, 'Atur pengampu', arsNamaPer_(per) + ': ' + n + ' berubah', 'OK');
  pgoLupakan_();
  var hasil = rpgData_(p, 'kini');
  hasil.diubah = n; hasil.tanpaAkun = out.tanpaAkun; hasil.jadwal = jadwal;
  return hasil;
}
// Baris untuk pgoTulis_: tutor "semua unit" diurai menjadi per unit, supaya yang dilepas benar-benar kosong.
// kosong[key] = kelas yang tidak punya tutor online lagi.
function rpgBarisKini_(baris, peta, unitAktif) {
  var per = {}, out = { baris: [], kosong: {} };
  baris.forEach(function(x) { var k = x.idRombel + '|' + x.kodeMapel; (per[k] = per[k] || {})[x.unit] = String(x.idTutor || ''); });
  Object.keys(per).forEach(function(k) {
    var o = peta[k] || { semua: '', unit: {} }, q = k.split('|'), isi = false;
    if (o.semua) out.baris.push({ idRombel: q[0], kodeMapel: q[1], unit: '', idTutor: '' });
    unitAktif.forEach(function(u) {
      var jadi = u in per[k] ? per[k][u] : (o.unit[u] || o.semua || '');
      if (jadi) isi = true;
      if (jadi !== (o.unit[u] || '')) out.baris.push({ idRombel: q[0], kodeMapel: q[1], unit: u, idTutor: jadi });
    });
    if (!isi) out.kosong[k] = true;
  });
  return out;
}
// Tetapkan rencana. d: {periode, kosong}: kosong = jumlah kelas tanpa tutor yang dilihat dan disetujui pengguna.
function waStafRencanaPengampuTetapkan(token, d) {
  var p = pgoWajib_(token), t = rpgCek_(d && d.periode), s = rpgData_(p);
  if (s.total - s.kosong < 1) throw new Error('Belum ada pengampu yang dipetakan.');
  if (s.kosong !== Number(d.kosong)) throw new Error('Pemetaan sudah berubah. Muat ulang lalu periksa lagi.');
  if (!t.meta.tetap || t.meta.galat) {
    rpgMetaUbah_(t.periode, function(m) { m.tetap = { oleh: p.nama, pada: absWaktu_(), kosong: s.kosong }; delete m.galat; });
    catat_(p.peran, '-', p.nama, 'Tetapkan pengampu', arsNamaPer_(t.periode) + ': ' + (s.total - s.kosong) + ' dari ' + s.total + ' terisi', 'OK');
  }
  if (t.langsung) rpgJadwal_(1);
  return rpgData_(p);
}
function waStafRencanaPengampuBukaLagi(token, d) {
  var p = pgoWajib_(token), t = rpgCek_(d && d.periode);
  rpgMetaUbah_(t.periode, function(m) {
    if (m.berlaku) throw new Error('Pengampu sudah berlaku. Ubah lewat tab Pengampu.');
    delete m.tetap; delete m.galat;
  });
  catat_(p.peran, '-', p.nama, 'Buka lagi rencana pengampu', arsNamaPer_(t.periode), 'OK');
  return rpgData_(p);
}

// ---------- penerapan ----------
function rpgHapusPemicu_() { ScriptApp.getProjectTriggers().forEach(function(t) { if (t.getHandlerFunction() === RPG.PEMICU) ScriptApp.deleteTrigger(t); }); }
function rpgJadwal_(menit) {
  rpgHapusPemicu_();
  ScriptApp.newTrigger(RPG.PEMICU).timeBased().after(menit * 60 * 1000).create();
}
function rpgJatuhTempo_() {
  var t = rpgTujuan_();
  return t.langsung && t.terbuka && t.meta.tetap ? t : null;
}
function pemicuRencanaPengampu() {
  try { rpgHapusPemicu_(); } catch (e0) {}
  var t = null;
  try { t = rpgJatuhTempo_(); if (t) rpgTerapkan_(t); } catch (e) {
    var ps = String(e && e.message || e);
    try { if (t) rpgMetaUbah_(t.periode, function(m) { m.galat = ps.slice(0, 200); }); } catch (e1) {}
    pmlCatatGalat_('pemicu', RPG.PEMICU, ps, e && e.stack, '', '');
  }
}
// Aman diulang bila terputus: riwayat hanya ditulis sekali, baris yang sudah benar dilewati.
function rpgTerapkan_(t) {
  var lock = LockService.getScriptLock(), hasil, jumlah = 0;
  lock.waitLock(30000);
  try { in2KunciMulai_();
    pgoLupakan_();
    var pt = absPetaTutor_(), pasang = pgoPasangan_(), unit = ubUnit_().filter(function(u) { return u.aktif; }).map(function(u) { return u.id; });
    var b = rpgBaca_(), kini = absWaktu_(), kl = arsKunciPer_(t.asal), keys = pasang.map(function(k) { return k.idRombel + '|' + k.kodeMapel; }), target = {}, isi = {};
    var rencana = rpgPeta_(b.data, t.periode, 'Rencana');
    keys.forEach(function(k) { unit.forEach(function(u) { var id = (rencana[k] || {})[u]; if (id && pt[id] && pt[id].aktif) { target[k + '|' + u] = id; isi[k] = true; jumlah++; } }); });
    if (!jumlah) throw new Error('Rencana pengampu kosong; penugasan lama dibiarkan.');
    if (!b.data.some(function(r) { return r[0] === kl && r[1] === 'Riwayat'; })) {
      keys.forEach(function(k) { unit.forEach(function(u) { var id = pgoTutorUnit_(k, u), q = k.split('|'); if (id) b.data.push([kl, 'Riwayat', q[0], q[1], u, id, 'Sistem', kini]); }); });
      rpgTulis_(b, b.data);
    }
    // penugasan lama kelas aktif dilepas, yang sama dibiarkan, yang baru ditambah
    var o = absBaca_(PGO.TAB, PGO.HDR), kelas = {}, ada = {}, ubah = [], baru = [];
    keys.forEach(function(k) { kelas[k] = true; });
    for (var i = 1; i < o.v.length; i++) {
      var n = function(h) { return sTeks_(absNilai_(o, o.v[i], h)).trim(); }, key = n('ROMBEL') + '|' + n('MAPEL'), ku = key + '|' + n('UNIT');
      if (!absBenar_(absNilai_(o, o.v[i], 'AKTIF')) || !kelas[key]) continue;
      if (target[ku] && target[ku] === n('TUTOR') && !ada[ku]) { ada[ku] = true; continue; }
      [['AKTIF', false], ['DIUBAH OLEH', t.meta.tetap.oleh], ['DIUBAH PADA', kini]].forEach(function(x) { ubah.push({ r: i + 1, c: absCol_(o, x[0]) + 1, v: x[1] }); });
    }
    Object.keys(target).forEach(function(ku) {
      if (ada[ku]) return;
      var q = ku.split('|');
      baru.push(absBaris_(o, { 'ID': absId_(), 'ROMBEL': q[0], 'MAPEL': q[1], 'UNIT': q[2], 'TUTOR': target[ku], 'AKTIF': true, 'DIUBAH OLEH': t.meta.tetap.oleh, 'DIUBAH PADA': kini }));
    });
    if (baru.length) pgoTulisTeks_(o.sh, baru);   // yang baru ditulis dulu: terputus di tengah tidak menyisakan kelas tanpa tutor
    tulisSelSekaligus_(o.sh, ubah);
    absLupakan_(PGO.TAB); PGO_MEMO_ = {};
    pgoTulisInduk_(keys, function(k) { return !isi[k]; });
    PGO_MEMO_ = {};
    hasil = pgoSelaraskanEnroll_(keys);
    SpreadsheetApp.flush();
  } catch (e) { in2KunciGagal_(); throw e; } finally { try { in2KunciSelesai_(); } finally { lock.releaseLock(); } }
  rpgMetaUbah_(t.periode, function(m) { m.berlaku = { pada: absWaktu_(), jumlah: jumlah, tanpaAkun: hasil.tanpaAkun }; delete m.galat; });
  pgoLupakan_();
  try { jadSelarasTatap_({ nama: t.meta.tetap.oleh, peran: 'Sistem' }, t.periode, null, false); } catch (eJ) { pmlCatatGalat_('pemicu', 'jadSelarasTatap_', String(eJ && eJ.message || eJ), eJ && eJ.stack, '', ''); }
  try { rpgWaliTerapkan_(t); } catch (eW) { pmlCatatGalat_('pemicu', 'rpgWaliTerapkan_', String(eW && eW.message || eW), eW && eW.stack, '', ''); }   // v1.207.0
  try { nilVersiGanti_(); } catch (e2) {}
  catat_('Sistem', '-', t.meta.tetap.oleh, 'Pengampu semester berlaku', arsNamaPer_(t.periode) + ': ' + jumlah + ' penugasan' + (hasil.tanpaAkun.length ? '; tanpa akun: ' + hasil.tanpaAkun.join(', ') : ''), 'OK');
}
