// ============================================================================
// v1.204.0: KEWAJIBAN TUTOR (Lampiran 2 kontrak kerja, bagian D): SESI + TATAP MUKA (TTM)
// - TTM: Kepala Sekolah memindai QR tutor SEKALI, berlaku untuk semua kelasnya hari itu (dua kelas pada tanggal sama = satu TTM).
//   QR bermasalah: tutor menandatangani absensi manual di HP admin (alasan wajib), berlaku setelah disetujui Kepala Sekolah.
//   Tidak terjadwal hari itu = TTM pengganti: pilih tanggal TTM bulan yang sama yang digantikan.
// - Sesi: 1) "Mulai sesi" + pesan pembuka selama minggu sesi, sekali untuk semua kelas (pesan sampai ke siswanya);
//   2) jawaban diskusi & pengajuan ujian siswa di unitnya diproses tutor itu sendiri, paling lambat 7 hari sesudah sesi berakhir
//   (jawaban susulan: 7 hari sejak dikirim). Penilaian oleh akun lain tidak dihitung.
// - Koreksi: tutor mengajukan, Kepala Sekolah memutuskan, selama honor bulan itu belum disetujui.
// Data: tab KEWAJIBAN TUTOR. SESI BELAJAR tetap diisi per kelas supaya laporan kehadiran & honor cara lama tidak berubah.
// ============================================================================
var KWJ = { TAB: 'KEWAJIBAN TUTOR', HDR: ['ID', 'JENIS', 'PERIODE', 'ID TUTOR', 'NAMA', 'TANGGAL', 'SESI', 'GANTI', 'CARA', 'ISI', 'TTD', 'STATUS', 'OLEH', 'PADA', 'DIPUTUS OLEH', 'DIPUTUS PADA', 'CATATAN'],
  MULAI: 4053, HARI_NILAI: 7, HARI_MANUAL: 7, SESI_COBA: 2, HARI_MS: 86400000 };

// ---------- penyimpanan ----------
function kwjBaca_(segar) {
  if (segar) absLupakan_(KWJ.TAB);
  var t = absBaca_(KWJ.TAB, KWJ.HDR), out = [];
  for (var i = 1; i < t.v.length; i++) {
    var o = { baris: i + 1 };
    KWJ.HDR.forEach(function(h) { o[h] = sTeks_(absNilai_(t, t.v[i], h)).trim(); });
    if (o.ID) out.push(o);
  }
  return { t: t, data: out };
}
function kwjTambah_(t, o) {
  o.ID = absId_(); o.PADA = absWaktu_();
  pgoTulisTeks_(t.sh, [absBaris_(t, o)]);
  absLupakan_(KWJ.TAB);
  return o;
}
function kwjUbah_(t, x, isi) {
  tulisSelSekaligus_(t.sh, Object.keys(isi).map(function(h) { x[h] = isi[h]; return { r: x.baris, c: absCol_(t, h) + 1, v: isi[h] }; }));
  absLupakan_(KWJ.TAB);
}
function kwjPeriode_(per) { return per.tahun + '|' + per.semester; }
function kwjBerlaku_(per) { return nilUrutPer_(per) >= KWJ.MULAI; }   // 4053 = Genap 2026/2027, semester kontrak pertama
function kwjTgl_(iso) { var p = String(iso).split('-'); return jadHariDari_(iso) + ', ' + Number(p[2]) + '/' + Number(p[1]); }
function kwjHidup_(x) { return x.STATUS !== 'Ditolak'; }
function kwjSah_(x) { return x.STATUS === 'Tercatat' || x.STATUS === 'Disetujui'; }
function kwjTutor_(token) {
  var p = stafDariToken_(token), t = p.peran === 'Tutor' ? absTutorSaya_(p) : null;
  if (!t || !t.id) throw new Error('Layar ini hanya untuk tutor yang terhubung ke Data Induk.');
  return { p: p, id: t.id, nama: t.nama };
}

// ---------- absensi TTM ----------
// Baris TTM tutor ini pada tanggal itu yang masih berlaku; null = belum ada.
function kwjTtmAda_(data, idTutor, tgl) {
  return data.filter(function(x) { return x.JENIS === 'TTM' && x['ID TUTOR'] === idTutor && x.TANGGAL === tgl && kwjHidup_(x); })[0] || null;
}
// Tanggal TTM bulan [tgl] yang boleh digantikan: belum dihadiri dan belum ada penggantinya.
function kwjPilihanGanti_(idTutor, tgl, data) {
  var per = nilPeriode_(), sesi;
  try { sesi = ktrSesi_(per); } catch (e) { return []; }
  var milik = data.filter(function(x) { return x.JENIS === 'TTM' && x['ID TUTOR'] === idTutor && kwjHidup_(x); });
  return ktrTtm_(idTutor, sesi).ttm.map(function(x) { return x.t; }).filter(function(t) {
    return t.slice(0, 7) === tgl.slice(0, 7) && t !== tgl && !milik.some(function(x) { return x.TANGGAL === t || x.GANTI === t; });
  });
}
// Kehadiran per kelas di SESI BELAJAR (dipakai laporan kehadiran & honor cara lama).
function kwjTulisSesi_(idTutor, tgl, ganti, oleh, ket, jam) {
  var id = '';
  jadTutorHari_(idTutor, ganti || tgl).forEach(function(j) {
    var ps = absSesiPastikan_(tgl, { idRombel: j.idRombel, kodeMapel: j.kodeMapel, idTutor: idTutor }, oleh, j.unit || ''), ts = ps.t, b = ps.s.baris;
    var cur = ts.sh.getRange(b, 1, 1, ts.v[0].length).getValues()[0];
    id = id || ps.s.id;
    if (sTeks_(absNilai_(ts, cur, 'STATUS')).trim() === 'Hadir' && sTeks_(absNilai_(ts, cur, 'TUTOR')).trim() === idTutor) return;
    var isi = { 'TUTOR': idTutor, 'STATUS': 'Hadir', 'JAM HADIR': jam || '', 'JADWAL': 'PM:' + j.id, 'KETERANGAN': ket };
    Object.keys(isi).forEach(function(h) { var c = absCol_(ts, h); if (c >= 0) { ts.sh.getRange(b, c + 1).setValue(isi[h]); if (ts.v[b - 1]) ts.v[b - 1][c] = isi[h]; } });
  });
  return id;
}
// Aturan bersama pindai & manual. Hasil: {t, ganti} atau {perluGanti, pilihan}. Melempar galat bila tidak boleh.
function kwjCekTtm_(idTutor, tgl, ganti, data) {
  var t = absPetaTutor_()[String(idTutor || '').trim()];
  if (!t) throw new Error('QR tidak dikenali sebagai kartu tutor.');
  var tolak = typeof apwTolakTatapMuka_ === 'function' ? apwTolakTatapMuka_(t.nama, tgl) : '';
  if (tolak) throw new Error(tolak);
  var ada = kwjTtmAda_(data, t.id, tgl);
  if (ada) return { t: t, ada: ada };
  if (jadTutorHari_(t.id, tgl).length) return { t: t, ganti: '' };
  var pilihan = kwjPilihanGanti_(t.id, tgl, data);
  ganti = String(ganti || '').trim();
  if (ganti && pilihan.indexOf(ganti) >= 0) return { t: t, ganti: ganti };
  if (ganti) throw new Error('Tanggal ' + kwjTgl_(ganti) + ' tidak bisa digantikan. Pilih TTM bulan yang sama yang belum dihadiri.');
  if (!pilihan.length) throw new Error(t.nama + ' tidak punya jadwal tatap muka pada ' + kwjTgl_(tgl) + ', dan tidak ada TTM bulan itu yang perlu diganti.');
  return { t: t, perluGanti: true, pilihan: pilihan };
}
function kwjKelasHari_(idTutor, tgl) {
  var rb = honProgramRombel_(), mp = honNamaMapel_();
  return jadTutorHari_(idTutor, tgl).sort(function(a, b) { return a.mulai.localeCompare(b.mulai); })
    .map(function(j) { return { mapel: mp[j.kodeMapel] || j.kodeMapel, rombel: (rb[j.idRombel] || {}).nama || j.idRombel, jam: j.mulai + '–' + j.selesai }; });
}
// d: {idTutor (isi QR), ganti, kodeDarurat, kodeBuka}. Kepala Sekolah; Front Office hanya dengan kode darurat.
function waStafAbsenTutorTtmCatat(token, d) {
  var p = stafDariToken_(token), q = absPeran_(p);
  d = d || {};
  if (!(q.ks || q.fo)) throw new Error('QR tutor dipindai Kepala Sekolah. Bila QR bermasalah, admin memakai Absensi manual.');
  absJendela_(absSim_(), d.kodeBuka);
  var hari = absHariIni_();
  return ktrKunciLock_(function() {
    var b = kwjBaca_(true), c = kwjCekTtm_(d.idTutor, hari, d.ganti, b.data);
    if (c.perluGanti) return { perluGanti: true, nama: c.t.nama, pilihan: c.pilihan };
    if (c.ada && kwjSah_(c.ada)) return { sudah: true, nama: c.t.nama, jam: c.ada.PADA.slice(11, 16), kelas: kwjKelasHari_(c.t.id, c.ada.GANTI || hari) };
    var kd = q.fo ? absKodeCek_(d.kodeDarurat, c.t.id, hari) : null, ket = q.fo ? 'DARURAT: diabsen Front Office ' + p.nama + ' dengan kode KS' : 'Diabsen KS ' + p.nama;
    if (c.ganti) ket += ' | PENGGANTI TTM ' + c.ganti;
    if (c.ada) {   // absensi manual hari ini masih menunggu: pindaian menggantikannya
      kwjUbah_(b.t, c.ada, { CARA: 'QR', STATUS: 'Tercatat', 'DIPUTUS OLEH': p.nama, 'DIPUTUS PADA': absWaktu_() });
      c.ganti = c.ada.GANTI;
    } else kwjTambah_(b.t, { JENIS: 'TTM', PERIODE: kwjPeriode_(nilPeriode_()), 'ID TUTOR': c.t.id, NAMA: c.t.nama, TANGGAL: hari, GANTI: c.ganti, CARA: q.fo ? 'Kode darurat' : 'QR', STATUS: 'Tercatat', OLEH: p.nama });
    var idSesi = kwjTulisSesi_(c.t.id, hari, c.ganti, p.nama, ket, absJamKini_());
    if (kd) absKodeTandai_(kd, p.nama, idSesi);
    catat_(p.peran, '', p.nama, q.fo ? 'Absen tutor DARURAT' : 'Absen tutor', c.t.nama + (c.ganti ? ' (pengganti ' + c.ganti + ')' : ''), 'OK');
    return { sukses: true, nama: c.t.nama, ganti: c.ganti, jam: absJamKini_().slice(0, 5), kelas: kwjKelasHari_(c.t.id, c.ganti || hari) };
  });
}
// QR bermasalah. d: {idTutor, tanggal, ganti, alasan, ttd}. Admin -> menunggu Kepala Sekolah; Kepala Sekolah -> langsung berlaku.
function waStafAbsenTutorManualSimpan(token, d) {
  var p = stafDariToken_(token), q = absPeran_(p);
  d = d || {};
  if (!(q.ks || q.admin)) throw new Error('Absensi manual tutor diisi di Admin atau Kepala Sekolah.');
  var hari = absHariIni_(), tgl = String(d.tanggal || hari).trim(), alasan = String(d.alasan || '').trim();
  if (!/^\d{4}-\d\d-\d\d$/.test(tgl) || tgl > hari || tgl < ujtTambahHari_(hari, -KWJ.HARI_MANUAL)) throw new Error('Absensi manual hanya untuk hari ini sampai ' + KWJ.HARI_MANUAL + ' hari ke belakang. Selebihnya tutor mengajukan koreksi.');
  return ktrKunciLock_(function() {
    var b = kwjBaca_(true), c = kwjCekTtm_(d.idTutor, tgl, d.ganti, b.data);
    if (c.perluGanti) return { perluGanti: true, nama: c.t.nama, pilihan: c.pilihan };
    if (c.ada) throw new Error(c.t.nama + (kwjSah_(c.ada) ? ' sudah tercatat hadir pada ' : ' sudah mengisi absensi manual untuk ') + kwjTgl_(tgl) + (kwjSah_(c.ada) ? '.' : ', menunggu persetujuan Kepala Sekolah.'));
    if (alasan.length < 10) throw new Error('Tuliskan mengapa QR tidak bisa dipindai (minimal 10 huruf).');
    var ttd = ktrGambar_(d.ttd, 'Tanda tangan');
    var x = kwjTambah_(b.t, { JENIS: 'TTM', PERIODE: kwjPeriode_(nilPeriode_()), 'ID TUTOR': c.t.id, NAMA: c.t.nama, TANGGAL: tgl, GANTI: c.ganti, CARA: 'Manual', ISI: alasan.slice(0, 300), TTD: ttd,
      STATUS: q.ks ? 'Disetujui' : 'Menunggu', OLEH: p.nama, 'DIPUTUS OLEH': q.ks ? p.nama : '', 'DIPUTUS PADA': q.ks ? absWaktu_() : '' });
    if (q.ks) kwjTulisSesi_(c.t.id, tgl, c.ganti, p.nama, 'Absensi manual, disetujui ' + p.nama + ': ' + x.ISI, '');
    else npKirim_('kewajiban_admin', { judul: 'Absensi manual tutor perlu disetujui', isi: c.t.nama + ', ' + kwjTgl_(tgl) + ': ' + x.ISI, aksi: 'kewajiban_tutor', ref: 'kwjm|' + x.ID });
    catat_(p.peran, '', p.nama, 'Absensi manual tutor', c.t.nama + ' · ' + tgl, 'OK');
    return { sukses: true, menunggu: !q.ks, nama: c.t.nama };
  });
}
// Layar Absen Tutor: siapa yang terjadwal hari ini, dan tanggal yang bisa diisi manual per tutor.
function waStafAbsenTutorHariData(token) {
  var p = stafDariToken_(token), q = absPeran_(p);
  if (!(q.ks || q.admin || q.fo)) throw new Error('Absen tutor hanya untuk Kepala Sekolah, Admin, dan Front Office.');
  var hari = absHariIni_(), data = kwjBaca_().data, pt = absPetaTutor_(), out = [];
  Object.keys(pt).forEach(function(id) {
    if (!pt[id].aktif) return;
    var kelas = kwjKelasHari_(id, hari), x = kwjTtmAda_(data, id, hari), manual = [];
    if (q.ks || q.admin) for (var i = 0; i <= KWJ.HARI_MANUAL; i++) {
      var t = ujtTambahHari_(hari, -i);
      if (!kwjTtmAda_(data, id, t) && jadTutorHari_(id, t).length) manual.push(t);
    }
    out.push({ id: id, nama: pt[id].nama, kelas: kelas, manual: manual, hadir: x ? { sah: kwjSah_(x), jam: x.CARA === 'Manual' ? '' : x.PADA.slice(11, 16), cara: x.CARA, ganti: x.GANTI } : null });
  });
  out.sort(function(a, b) { return a.nama.localeCompare(b.nama); });
  return { tanggal: hari, pindai: q.ks || q.fo, darurat: q.fo, bolehManual: q.ks || q.admin, langsung: q.ks, tutor: out, menunggu: q.ks ? data.filter(function(x) { return x.STATUS === 'Menunggu'; }).length : 0 };
}
// Absen per kelas dari aplikasi versi lama: ikut dihitung sebagai TTM hari itu.
function kwjDariLama_(t, hari, cara, oleh) {
  try {
    var b = kwjBaca_(true), x = kwjTtmAda_(b.data, t.id, hari);
    if (!x) kwjTambah_(b.t, { JENIS: 'TTM', PERIODE: kwjPeriode_(nilPeriode_()), 'ID TUTOR': t.id, NAMA: t.nama, TANGGAL: hari, CARA: cara, STATUS: 'Tercatat', OLEH: oleh });
    else if (!kwjSah_(x)) kwjUbah_(b.t, x, { CARA: cara, STATUS: 'Tercatat', 'DIPUTUS OLEH': oleh, 'DIPUTUS PADA': absWaktu_() });
  } catch (e) { try { pmlCatatGalat_('server', 'kwjDariLama_', e.message, e.stack, '', ''); } catch (e1) {} }
}

// ---------- penilaian per kelas ----------
// Kelas (mapel x rombel) tutor semester berjalan: {key, nama, bm: [{idMapel, idRombel}], fn: saringan siswa unitnya}
function kwjKelas_(baris, idTutor, peta) {
  var ada = {}, out = [];
  (baris || []).forEach(function(b) {
    if (ada[b.kelas]) return;
    ada[b.kelas] = true;
    var kunci = pgoKunciTutor_(b.kelas, idTutor), fn = {}, bm = (peta.kelas[b.kelas] || []).filter(function(m) { return m.aktif; });
    bm.forEach(function(m) { fn[m.idMapel] = pgoFnUnit_(kunci, m.idRombel); });
    out.push({ key: b.kelas, nama: b.mapel + ' ' + b.rombel, kunci: kunci, bm: bm, fn: fn });
  });
  return out.sort(function(a, b) { return a.nama.localeCompare(b.nama, 'id', { numeric: true }); });
}
function kwjKini_() { return Date.now(); }
function kwjAkhirMs_(iso) { var p = iso.split('-'); return new Date(Number(p[0]), Number(p[1]) - 1, Number(p[2]) + 1).getTime() - 1; }
function kwjMateriSesi_(smt) {
  var cfg = taBaca_(), v = materiTanpaKonten_(), c = materiCols_(), out = {};
  for (var i = 1; i < v.length; i++) {
    var id = sTeks_(v[i][c.id - 1]).trim(), p = id ? taParse_(cfg, c.sesi ? v[i][c.sesi - 1] : '') : null;
    if (p && p.smt === smt) out[id] = p.n;
  }
  return out;
}
// tutor: {id: {kelas: kwjKelas_, nama: {normNama: true}}}. Hasil: {id: {n: {key: {jml, proses, belum, telat, lain, batas}}}}
function kwjNilai_(tutor, sesi, smt) {
  var kini = kwjKini_(), jeda = KWJ.HARI_NILAI * KWJ.HARI_MS, akhir = {}, per = {}, out = {}, ragu = [], materi = kwjMateriSesi_(smt);
  sesi.forEach(function(s) { akhir[s.n] = kwjAkhirMs_(s.b); });
  Object.keys(tutor).forEach(function(id) {
    out[id] = {};
    tutor[id].kelas.forEach(function(k) { k.bm.forEach(function(m) { (per[m.idMapel] = per[m.idMapel] || []).push({ id: id, k: k, fn: k.fn[m.idMapel] }); }); });
  });
  var sel = function(id, n, key) { var o = out[id][n] = out[id][n] || {}; return o[key] = o[key] || { jml: 0, proses: 0, belum: 0, telat: 0, lain: 0, batas: 0 }; };
  var hitung = function(id, n, key, hasil, batas) {
    var o = sel(id, n, key);
    o.jml++;
    if (hasil) o[hasil]++;
    if (hasil === 'proses' && (!o.batas || batas < o.batas)) o.batas = batas;
  };
  var v = getSheetData(CONFIG.SHEETS.JAWABAN), hd = (v[0] || []).map(function(x) { return String(x).trim(); }), k = {};
  ['ID Mapel', 'ID Materi', 'Jenis', 'Nama Siswa', 'Jawaban', 'Nilai', 'Waktu Kirim', 'Dinilai Oleh', 'Waktu Dinilai'].forEach(function(h) { k[h] = hd.indexOf(h); });
  for (var i = 1; i < v.length; i++) {
    var r = v[i], g = per[sTeks_(r[k['ID Mapel']]).trim()], idMt = sTeks_(r[k['ID Materi']]).trim(), n = materi[idMt];
    if (!g || !n || !akhir[n] || sTeks_(r[k.Jenis]).trim() !== 'Diskusi' || !sTeks_(r[k.Jawaban]).trim() || paTanda_(r[k.Jawaban])) continue;
    var siswa = sTeks_(r[k['Nama Siswa']]).trim(), batas = Math.max(akhir[n], rbMs_(r[k['Waktu Kirim']])) + jeda, kosong = sTeks_(r[k.Nilai]).trim() === '';
    var oleh = k['Dinilai Oleh'] >= 0 ? normNama_(r[k['Dinilai Oleh']]) : '', ms = k['Waktu Dinilai'] >= 0 ? rbMs_(r[k['Waktu Dinilai']]) : 0;
    g.forEach(function(x) {
      if (x.fn && !x.fn(siswa)) return;
      if (kosong) return hitung(x.id, n, x.k.key, kini <= batas ? 'proses' : 'belum', batas);
      if (tutor[x.id].nama[oleh] && ms <= batas) return hitung(x.id, n, x.k.key, '');
      ragu.push({ x: x, n: n, batas: batas, sendiri: !!tutor[x.id].nama[oleh], kunci: [sTeks_(r[k['ID Mapel']]).trim(), idMt, normNama_(siswa)].join('|') });
    });
  }
  if (ragu.length) {
    // penilaian pertama tutor ada di log: nilai yang kemudian diperbaiki atau ditimpa akun lain tetap dihitung
    var perlu = {}, awal = {}, lg = ndSheetLog_().getDataRange().getValues();
    ragu.forEach(function(x) { perlu[x.kunci] = true; });
    lg.forEach(function(r, i) {
      var kk = [sTeks_(r[1]).trim(), sTeks_(r[2]).trim(), normNama_(r[3])].join('|'), m = i && perlu[kk] ? rbMs_(r[0]) : 0;
      if (!m) return;
      var a = awal[kk] = awal[kk] || {}, o = normNama_(r[7]);
      if (!a[o] || m < a[o]) a[o] = m;
    });
    ragu.forEach(function(q) {
      var a = awal[q.kunci] || {}, m = 0;
      Object.keys(a).forEach(function(o) { if (tutor[q.x.id].nama[o] && (!m || a[o] < m)) m = a[o]; });
      hitung(q.x.id, q.n, q.x.k.key, m && m <= q.batas ? '' : (m || q.sendiri ? 'telat' : 'lain'));
    });
  }
  // pengajuan susulan / remedial masuk ke sesi saat diajukan
  ujBaca_('AJU').forEach(function(a) {
    var g = per[String(a['ID Mapel'] || '').trim()], tgl = absTgl_(a['Waktu']), s = null;
    if (!g || Number(a['Semester']) !== smt) return;
    sesi.forEach(function(x) { if (x.a <= tgl) s = x; });
    if (!s) return;
    var batas = Math.max(akhir[s.n], rbMs_(a['Waktu'])) + jeda, oleh = normNama_(a['Tutor']), ms = rbMs_(a['Waktu Tutor']);
    g.forEach(function(x) {
      if (x.fn && !x.fn(String(a['Nama Siswa'] || '').trim())) return;
      if (String(a['Status']).trim() === 'Menunggu Tutor') return hitung(x.id, s.n, x.k.key, kini <= batas ? 'proses' : 'belum', batas);
      if (!oleh || oleh === 'sistem') return;   // selesai otomatis, tidak ada yang perlu diproses
      hitung(x.id, s.n, x.k.key, tutor[x.id].nama[oleh] ? (ms <= batas ? '' : 'telat') : 'lain');
    });
  });
  return out;
}

// ---------- status ----------
// ids: null = semua tutor pengampu. Hasil: {periode, berlaku, sesiKini, tutor: [{id, nama, kelas, sesi: [...], ttm: [...]}]}
function kwjStatus_(ids) {
  var per = nilPeriode_(), hari = absHariIni_(), out = { periode: per, berlaku: kwjBerlaku_(per), hari: hari, tutor: [] };
  if (!out.berlaku) return out;
  var sesi = ktrSesi_(per), pengampu = ktrPengampu_({ per: per, berlaku: true }), pt = absPetaTutor_(), akun = honPetaPengguna_(), peta = nilPetaBm_(), data = kwjBaca_().data.filter(function(x) { return x.PERIODE === kwjPeriode_(per); });
  var lewat = sesi.filter(function(s) { return s.a <= hari; }), hitung = {}, coba = nilUrutPer_(per) === KWJ.MULAI ? KWJ.SESI_COBA : 0;
  var daftar = (ids || Object.keys(pt).filter(function(id) { return pt[id].aktif && (pengampu[id] || []).length; }));
  daftar.forEach(function(id) {
    var nama = {};
    nama[normNama_((pt[id] || {}).nama)] = true;
    (akun[id] || []).forEach(function(u) { nama[normNama_(u.nama)] = true; });
    delete nama[''];
    hitung[id] = { kelas: kwjKelas_(pengampu[id], id, peta), nama: nama };
  });
  var nilai = lewat.length ? kwjNilai_(hitung, lewat, per.semester === 'Genap' ? 2 : 1) : {};
  daftar.forEach(function(id) {
    var milik = data.filter(function(x) { return x['ID TUTOR'] === id; }), kelas = hitung[id].kelas;
    out.tutor.push({ id: id, nama: (pt[id] || {}).nama || id, kelas: kelas.length,
      sesi: kelas.length ? lewat.map(function(s) { return kwjSatuSesi_(s, kelas, (nilai[id] || {})[s.n] || {}, milik, hari, s.n <= coba); }) : [], ttm: kwjSatuTtm_(id, sesi, milik, hari) });
  });
  out.tutor.sort(function(a, b) { return a.nama.localeCompare(b.nama); });
  out.sesiKini = lewat.filter(function(s) { return s.b >= hari; })[0] || null;
  return out;
}
function kwjKoreksi_(milik, uji) {
  var x = milik.filter(function(k) { return k.JENIS === 'KOREKSI' && uji(k); }).pop();
  return x ? { status: x.STATUS, alasan: x.ISI, catatan: x.CATATAN } : null;
}
function kwjSatuSesi_(s, kelas, nilai, milik, hari, coba) {
  var buka = milik.filter(function(x) { return x.JENIS === 'SESI' && x.SESI === String(s.n); })[0], kor = kwjKoreksi_(milik, function(k) { return k.SESI === String(s.n); }), sah = !!kor && kor.status === 'Disetujui';
  var proses = 0, batas = 0, rinci = kelas.map(function(k) {
    var o = nilai[k.key] || { jml: 0, proses: 0, belum: 0, telat: 0, lain: 0, batas: 0 };
    proses += o.proses;
    if (o.batas && (!batas || o.batas < batas)) batas = o.batas;
    return { kelas: k.nama, jawaban: o.jml, proses: o.proses, belum: o.belum, telat: o.telat, lain: o.lain, selesai: sah || (o.jml ? !(o.proses + o.belum + o.telat + o.lain) : !!buka) };
  });
  var beres = rinci.filter(function(r) { return r.selesai; }).length, tutup = hari > ujtTambahHari_(s.b, KWJ.HARI_NILAI) && !proses;
  var status = hari <= s.b ? 'Berjalan' : beres === kelas.length ? 'Selesai' : !tutup ? 'Masa penilaian' : beres ? 'Sebagian' : 'Tidak terlaksana';
  return { n: s.n, a: s.a, b: s.b, jenis: s.jenis, coba: coba, dibuka: buka ? buka.PADA.slice(0, 16) : '', pesan: buka ? buka.ISI : '', kelas: rinci, beres: beres, proses: proses,
    batas: batas ? taIsoLokal_(new Date(batas)) : '', status: status, koreksi: kor };
}
function kwjSatuTtm_(id, sesi, milik, hari) {
  var hadir = milik.filter(function(x) { return x.JENIS === 'TTM'; }), ada = {}, out = ktrTtm_(id, sesi).ttm.map(function(x) {
    ada[x.t] = true;
    var sama = hadir.filter(function(h) { return h.TANGGAL === x.t || h.GANTI === x.t; }), r = sama.filter(kwjSah_)[0] || sama.filter(function(h) { return h.STATUS === 'Menunggu'; })[0] || sama.pop();
    var kor = kwjKoreksi_(milik, function(k) { return k.TANGGAL === x.t; });
    var status = (r && kwjSah_(r)) || (kor && kor.status === 'Disetujui') ? 'Hadir' : r && r.STATUS === 'Menunggu' ? 'Menunggu' : x.t > hari ? 'Mendatang' : x.t === hari ? 'Hari ini' : 'Tidak hadir';
    return { t: x.t, n: x.n, status: status, cara: r ? r.CARA : '', jam: r && r.CARA !== 'Manual' ? r.PADA.slice(11, 16) : '', pengganti: r && r.GANTI ? r.TANGGAL : '', catatan: r && r.STATUS === 'Ditolak' ? r.CATATAN : '', koreksi: kor };
  });
  // hadir pada tanggal yang jadwalnya kemudian ditiadakan: tetap dihitung hadir (Lampiran 2 bagian F)
  hadir.forEach(function(h) {
    if (kwjSah_(h) && !h.GANTI && !ada[h.TANGGAL]) { ada[h.TANGGAL] = true; out.push({ t: h.TANGGAL, n: 0, status: 'Hadir', cara: h.CARA, jam: h.CARA === 'Manual' ? '' : h.PADA.slice(11, 16), pengganti: '', catatan: '', koreksi: null, ditiadakan: true }); }
  });
  // hari menjadi pengawas ujian: absennya lewat ruang pengawas
  try {
    if (out.some(function(x) { return x.status === 'Tidak hadir' || x.status === 'Hari ini'; })) {
      var t = apwBaca_(), aw = {}, akun = (honPetaPengguna_()[id] || []).map(function(u) { return u.id; });
      for (var i = 1; i < t.v.length; i++) if (akun.indexOf(sTeks_(absNilai_(t, t.v[i], 'ID PENGAWAS')).trim()) >= 0) aw[absTgl_(absNilai_(t, t.v[i], 'TANGGAL'))] = absJam_(absNilai_(t, t.v[i], 'JAM ABSEN'));
      out.forEach(function(x) { if (aw[x.t] !== undefined && x.status !== 'Hadir') { x.status = 'Hadir'; x.cara = 'Pengawas ujian'; x.jam = aw[x.t]; } });
    }
  } catch (e) {}
  return out.sort(function(a, b) { return a.t.localeCompare(b.t); });
}

// ---------- API tutor ----------
// Kartu beranda (ringan: tidak membaca jawaban siswa).
function waStafKewajibanInfo(token) {
  var x = kwjTutor_(token), per = nilPeriode_(), hari = absHariIni_(), out = { berlaku: kwjBerlaku_(per), hari: hari, sesi: null };
  if (!out.berlaku) return out;
  var s = null, data = kwjBaca_().data.filter(function(k) { return k.PERIODE === kwjPeriode_(per) && k['ID TUTOR'] === x.id; });
  try { s = ktrSesi_(per).filter(function(q) { return q.a <= hari && q.b >= hari; })[0]; } catch (e) {}
  var kelas = ktrMapel_(ktrPengampu_({ per: per, berlaku: true })[x.id] || []).kelas;
  if (s && kelas) {
    var b = data.filter(function(k) { return k.JENIS === 'SESI' && k.SESI === String(s.n); })[0];
    out.sesi = { n: s.n, a: s.a, b: s.b, jenis: s.jenis, dibuka: b ? b.PADA.slice(0, 16) : '', kelas: kelas };
  }
  var h = kwjKelasHari_(x.id, hari), r = kwjTtmAda_(data, x.id, hari);
  if (h.length || r) out.ttm = { kelas: h, hadir: !!r && kwjSah_(r), menunggu: !!r && !kwjSah_(r), jam: r && r.CARA !== 'Manual' ? r.PADA.slice(11, 16) : '' };
  return out;
}
function waStafKewajibanSaya(token) {
  var x = kwjTutor_(token), r = kwjStatus_([x.id]);
  return { periode: r.periode, berlaku: r.berlaku, hari: r.hari, sesiKini: r.sesiKini || null, saya: r.tutor[0] || null };
}
// d: {n, pesan}
function waStafKewajibanMulaiSimpan(token, d) {
  var x = kwjTutor_(token), per = nilPeriode_(), hari = absHariIni_(), pesan = String((d || {}).pesan || '').trim();
  if (!kwjBerlaku_(per)) throw new Error('Mulai sesi dipakai sejak semester Genap 2026/2027.');
  var s = ktrSesi_(per).filter(function(q) { return q.a <= hari && q.b >= hari; })[0];
  if (!s) throw new Error('Tidak ada sesi yang berjalan hari ini.');
  if (Number((d || {}).n) !== s.n) throw new Error('Sesi yang berjalan sekarang adalah Sesi ' + s.n + '. Muat ulang layar ini.');
  if (pesan.length < 20) throw new Error('Tulis pesan pembuka untuk siswa (minimal 20 huruf).');
  var baris = ktrPengampu_({ per: per, berlaku: true })[x.id] || [];
  if (!baris.length) throw new Error('Anda belum mengampu kelas pada semester ini.');
  var baru = ktrKunciLock_(function() {
    var b = kwjBaca_(true);
    if (b.data.some(function(k) { return k.JENIS === 'SESI' && k.PERIODE === kwjPeriode_(per) && k['ID TUTOR'] === x.id && k.SESI === String(s.n); })) return false;
    kwjTambah_(b.t, { JENIS: 'SESI', PERIODE: kwjPeriode_(per), 'ID TUTOR': x.id, NAMA: x.nama, TANGGAL: hari, SESI: s.n, ISI: pesan.slice(0, 500), STATUS: 'Tercatat', OLEH: x.p.nama });
    return true;
  });
  if (baru) {
    try { npKirim_('sesi_dibuka', { judul: 'Sesi ' + s.n + ' dibuka ' + x.nama, isi: pesan, siswa: kwjSiswa_(x.id, baris), aksi: 'beranda', ref: 'kwjs|' + kwjPeriode_(per) + '|' + s.n + '|' + x.id }); } catch (e) {}
    catat_(x.p.peran, '', x.p.nama, 'Mulai sesi', 'Sesi ' + s.n, 'OK');
  }
  return waStafKewajibanInfo(token);
}
function kwjSiswa_(idTutor, baris) {
  var ada = {}, kelas = {};
  baris.forEach(function(b) { kelas[b.kelas] = true; });
  Object.keys(kelas).forEach(function(key) {
    var kunci = pgoKunciTutor_(key, idTutor);
    if (kunci !== null) absWbRombel_(key.split('|')[0]).forEach(function(w) { if (ubDalam_(kunci, ubUnitEf_(w.id))) ada[w.id] = true; });
  });
  return Object.keys(ada);
}
// Honor bulan itu sudah disetujui / dibayar?
function kwjHonorKunci_(idTutor, bulan) {
  var t = absBaca_(HON.TAB_REKAP);
  return t.v.slice(1).some(function(r) { return sTeks_(absNilai_(t, r, 'TUTOR')).trim() === idTutor && honBulanTeks_(absNilai_(t, r, 'BULAN')) === bulan && HON.KUNCI.indexOf(sTeks_(absNilai_(t, r, 'STATUS')).trim()) >= 0; });
}
// d: {n} atau {tanggal}, {alasan}
function waStafKewajibanKoreksiAjukan(token, d) {
  var x = kwjTutor_(token), alasan = String((d || {}).alasan || '').trim(), n = Number((d || {}).n) || 0, tgl = String((d || {}).tanggal || '').trim();
  if (alasan.length < 15) throw new Error('Jelaskan apa yang keliru dan buktinya (minimal 15 huruf).');
  var st = kwjStatus_([x.id]), saya = st.tutor[0] || { sesi: [], ttm: [] };
  var k = n ? saya.sesi.filter(function(s) { return s.n === n; })[0] : saya.ttm.filter(function(t) { return t.t === tgl; })[0];
  if (!k) throw new Error('Catatan itu tidak ditemukan. Muat ulang layar ini.');
  if (n ? k.status === 'Selesai' || k.status === 'Berjalan' : k.status !== 'Tidak hadir') throw new Error('Catatan ini belum perlu dikoreksi.');
  if (k.koreksi && k.koreksi.status === 'Menunggu') throw new Error('Koreksi untuk catatan ini sudah diajukan dan menunggu Kepala Sekolah.');
  if (kwjHonorKunci_(x.id, (n ? k.a : k.t).slice(0, 7))) throw new Error('Honor bulan itu sudah disetujui, jadi catatannya tidak bisa dikoreksi lagi.');
  var nama = n ? 'Sesi ' + n : 'TTM ' + kwjTgl_(tgl), id = ktrKunciLock_(function() {
    var b = kwjBaca_(true);
    if (b.data.some(function(q) { return q.JENIS === 'KOREKSI' && q.STATUS === 'Menunggu' && q.PERIODE === kwjPeriode_(st.periode) && q['ID TUTOR'] === x.id && (n ? q.SESI === String(n) : q.TANGGAL === tgl); })) return '';
    return kwjTambah_(b.t, { JENIS: 'KOREKSI', PERIODE: kwjPeriode_(st.periode), 'ID TUTOR': x.id, NAMA: x.nama, TANGGAL: n ? '' : tgl, SESI: n || '', ISI: alasan.slice(0, 500), STATUS: 'Menunggu', OLEH: x.p.nama }).ID;
  });
  if (id) {
    npKirim_('kewajiban_admin', { judul: 'Koreksi kewajiban tutor', isi: x.nama + ', ' + nama + ': ' + alasan, aksi: 'kewajiban_tutor', ref: 'kwjk|' + id });
    catat_(x.p.peran, '', x.p.nama, 'Ajukan koreksi kewajiban', nama, 'OK');
  }
  return waStafKewajibanSaya(token);
}

// ---------- API pimpinan ----------
function waStafKewajibanData(token) {
  var p = stafDariToken_(token), q = absPeran_(p);
  if (!(q.ks || q.admin || q.sa)) throw new Error('Daftar kewajiban tutor hanya untuk Kepala Sekolah, Admin, dan Ketua Yayasan.');
  var r = kwjStatus_(null);
  r.putus = q.ks;
  r.menunggu = kwjBaca_().data.filter(function(x) { return x.STATUS === 'Menunggu'; }).map(function(x) {
    return { id: x.ID, jenis: x.JENIS, nama: x.NAMA, tanggal: x.TANGGAL, sesi: Number(x.SESI) || 0, ganti: x.GANTI, alasan: x.ISI, ttd: x.TTD, oleh: x.OLEH, pada: x.PADA.slice(0, 16) };
  });
  return r;
}
// d: {id, setuju, catatan}
function waStafKewajibanPutus(token, d) {
  var p = stafDariToken_(token);
  d = d || {};
  if (!absPeran_(p).ks) throw new Error('Hanya Kepala Sekolah yang dapat memutuskan.');
  var setuju = d.setuju === true, cat = String(d.catatan || '').trim().slice(0, 300);
  if (!setuju && cat.length < 5) throw new Error('Tuliskan alasan penolakan.');
  var x = ktrKunciLock_(function() {
    var b = kwjBaca_(true), k = b.data.filter(function(q) { return q.ID === String(d.id || ''); })[0];
    if (!k) throw new Error('Pengajuan tidak ditemukan.');
    if (k.STATUS !== 'Menunggu') throw new Error('Pengajuan ini sudah diputuskan. Muat ulang layar ini.');
    var bulan = (k.TANGGAL || ktrSesi_(nilPeriode_()).filter(function(s) { return String(s.n) === k.SESI; }).map(function(s) { return s.a; })[0] || '').slice(0, 7);
    if (setuju && k.JENIS === 'KOREKSI' && kwjHonorKunci_(k['ID TUTOR'], bulan)) throw new Error('Honor bulan itu sudah disetujui, jadi koreksinya hanya bisa ditolak.');
    kwjUbah_(b.t, k, { STATUS: setuju ? 'Disetujui' : 'Ditolak', 'DIPUTUS OLEH': p.nama, 'DIPUTUS PADA': absWaktu_(), CATATAN: cat });
    if (setuju && k.TANGGAL) kwjTulisSesi_(k['ID TUTOR'], k.TANGGAL, k.GANTI, p.nama, (k.JENIS === 'TTM' ? 'Absensi manual' : 'Koreksi') + ', disetujui ' + p.nama + ': ' + k.ISI, '');
    return k;
  });
  var nama = x.JENIS === 'TTM' ? 'Absensi manual ' + kwjTgl_(x.TANGGAL) : 'Koreksi ' + (x.SESI ? 'Sesi ' + x.SESI : 'TTM ' + kwjTgl_(x.TANGGAL));
  npKirim_('kewajiban_tutor', { judul: nama + (setuju ? ' disetujui' : ' ditolak'), isi: setuju ? 'Catatan kewajiban Anda sudah diperbarui.' : 'Alasan: ' + cat, tutor: [x['ID TUTOR']], aksi: 'kewajiban_saya', ref: 'kwjp|' + x.ID });
  catat_(p.peran, '', p.nama, setuju ? 'Setujui kewajiban tutor' : 'Tolak kewajiban tutor', x.NAMA + ' · ' + nama, 'OK');
  return waStafKewajibanData(token);
}

// ---------- pengingat harian (pemicuNotifHarian) ----------
function kwjIngat_() {
  var per = nilPeriode_(), hari = absHariIni_(), n = 0;
  if (!kwjBerlaku_(per)) return 0;
  var sesi = ktrSesi_(per), kini = sesi.filter(function(s) { return s.a <= hari && s.b >= hari; })[0], kirim = function(id, judul, isi, ref) {
    npKirim_('kewajiban_tutor', { judul: judul, isi: isi, tutor: [id], aksi: 'kewajiban_saya', ref: ref + '|' + id }); n++;
  };
  if (kini && (hari === kini.a || hari >= ujtTambahHari_(kini.b, -1))) {
    var buka = {}, pt = absPetaTutor_(), pg = ktrPengampu_({ per: per, berlaku: true });
    kwjBaca_().data.forEach(function(x) { if (x.JENIS === 'SESI' && x.PERIODE === kwjPeriode_(per) && x.SESI === String(kini.n)) buka[x['ID TUTOR']] = true; });
    Object.keys(pg).forEach(function(id) {
      if (buka[id] || !pt[id] || !pt[id].aktif) return;
      if (hari === kini.a) kirim(id, 'Sesi ' + kini.n + ' dimulai hari ini', 'Tekan Mulai sesi di beranda dan tulis pesan pembuka untuk siswa Anda.', 'kwja|' + hari);
      else kirim(id, 'Sesi ' + kini.n + ' belum Anda buka', 'Sesi ini berakhir ' + kwjTgl_(kini.b) + '. Tekan Mulai sesi di beranda sebelum lewat.', 'kwjb|' + hari);
    });
  }
  var tenggat = sesi.filter(function(s) { var b = ujtTambahHari_(s.b, KWJ.HARI_NILAI); return hari <= b && hari >= ujtTambahHari_(b, -2); })[0];
  if (tenggat) kwjStatus_(null).tutor.forEach(function(t) {
    var s = t.sesi.filter(function(x) { return x.n === tenggat.n; })[0];
    if (s && s.proses) kirim(t.id, 'Penilaian Sesi ' + s.n + ' hampir lewat batas', s.proses + ' jawaban atau pengajuan belum Anda proses. Batasnya ' + kwjTgl_(ujtTambahHari_(tenggat.b, KWJ.HARI_NILAI)) + '.', 'kwjn|' + hari);
  });
  return n;
}
