// ============================================================================
// DASBOR PEMANTAUAN SUSULAN & REMEDIAL (v1.137.0)
// Susulan & remedial tidak memakai pengawas/slot (akses per siswa di tab Akses Ujian), jadi tidak tampil di
// Pantau Ruang. Dasbor ini untuk pengelola ujian (Admin, Superadmin, Kepala Sekolah, Koordinator Kurikulum):
// - waStafMasaPantauSusulan: data dasar per masa (ujian + durasi + mapel + rombel). Status langsung dibaca aplikasi
//   dari Supabase (ss_pantau: uj_akses + uj_status + uj_detak + uj_tambah + uj_perangkat + pw_log + uj_hasil).
//   penuh=true -> jalur cadangan: status dihitung dari spreadsheet (dipakai bila salinan Supabase tidak tersedia).
// - Tindakan (buka kunci, tambah waktu, izinkan perangkat baru) di Supabase lewat ss_aksi (salinan ke spreadsheet lewat
//   antrean 'ujian_pw'); cadangannya waStafMasaSusulanAksi di sini. Semua wajib alasan dan tercatat di log pelanggaran.
// ============================================================================
function pssWajib_(p) {
  if (!ujtKelola_(p)) throw new Error('Dasbor susulan & remedial hanya untuk Admin, Kepala Sekolah, atau Koordinator Kurikulum.');
}
// Ujian masa ini: {idUjian: {u, d, mapel, rombel, idMapel}}
function pssUjian_(m) {
  var mp = ujtPetaMapel_(), out = {};
  muJadwalMasa_(m.id).forEach(function(j) {
    var mm = mp[String(j.idMapel)] || {}, u = String(j.idUjian);
    if (!out[u] || (Number(j.durasi) || 0) > out[u].d) out[u] = { u: u, d: Number(j.durasi) || 0, mapel: mm.namaMapel || String(j.idMapel), rombel: mm.namaRombel || '', idMapel: String(j.idMapel) };
  });
  return out;
}

function waStafMasaPantauSusulan(token, idMasa, penuh) {
  var p = stafDariToken_(token);
  pssWajib_(p);
  var m = muCari_(idMasa), uj = pssUjian_(m);
  var o = { masa: { id: m.id, nama: m.nama, jenis: m.jenis }, ujian: Object.keys(uj).map(function(k) { return uj[k]; }), sekarangMs: Date.now(),
    pimpinan: PW.PIMPINAN.indexOf(p.peran) >= 0 };
  // v1.142.1: masa per unit / siswa tertentu berbagi ID ujian dengan masa lain (mis. Unit Sampiran & Unit Losari) ->
  // aplikasi menyaring status Supabase (ss_pantau, hanya per ID ujian) dengan nama peserta masa ini. null = semua siswa rombel.
  var pilih = muPilihNama_(m);
  o.peserta = pilih ? Object.keys(pilih) : null;
  if (penuh) { o.siswa = pssStatusLembar_(m, uj); o.sumber = 'apps'; }
  return o;
}

// Cadangan: status dari spreadsheet (Akses Ujian + sesi ujian + detak di cache + log pelanggaran).
function pssStatusLembar_(m, uj) {
  var now = Date.now(), akses = amuAksesMasa_(m), sesi = pwIndeksSesi_(), ids = {}, terbaru = {};
  akses.forEach(function(x) {
    var k = pwKunciSiswa_(x.idUjian, x.idRombel, x.nama), ms = ujMsTeks_(x.mulai) || 0;
    if (!terbaru[k] || ms > terbaru[k].ms) terbaru[k] = { x: x, ms: ms };
    ids[x.idUjian] = true;
  });
  var lg = {};
  pwLog_(ids).forEach(function(r) {
    var k = pwKunciSiswa_(r['ID UJIAN'], r['ID ROMBEL'], r['NAMA SISWA']);
    (lg[k] = lg[k] || []).push({ waktu: r['WAKTU'], jenis: r['JENIS'], detail: r['DETAIL'], oleh: r['OLEH'] });
  });
  var detak = {};
  try {
    var kd = Object.keys(terbaru).map(function(k) { return 'pw_d_' + k; });
    for (var i = 0; i < kd.length; i += 100) { var gc = CacheService.getScriptCache().getAll(kd.slice(i, i + 100)); Object.keys(gc).forEach(function(k) { detak[k] = Number(gc[k]); }); }
  } catch (e) {}
  return Object.keys(terbaru).map(function(k) {
    var x = terbaru[k].x, d = (uj[x.idUjian] || {}).d || 0, mAk = ujMsTeks_(x.mulai) || 0, sAk = ujMsTeks_(x.selesai) || 0;
    var o = { id: x.id, idUjian: x.idUjian, idRombel: x.idRombel, nama: x.nama, jenis: x.jenis, mulaiAkses: String(x.mulai), selesaiAkses: String(x.selesai),
      mulaiAksesMs: mAk, selesaiAksesMs: sAk, statusAkses: x.status, terkunci: false, percobaan: 0, mulai: '', sisaMenit: null, tambahMenit: 0, detak: '',
      perangkat: '', nilai: null };
    if (x.status === 'Terbuka') {
      o.status = now > sAk ? 'Tidak dikerjakan' : (now < mAk ? 'Terjadwal' : 'Belum mulai');
    } else {
      var se = sesi[k], st = se ? String(se.row[se.c.status - 1]) : '', kunci = !!(se && se.row[se.c.terkunci - 1] === true);
      var mulai = se ? pwMs_(se.row[se.c.waktuMulai - 1]) : 0, tw = pwTambah_(x.idUjian, x.idRombel, x.nama), dt = detak['pw_d_' + k] || 0;
      var akhir = mulai ? mulai + (d + tw) * 60000 : 0;
      o.status = kunci ? 'Terkunci' : (st === 'Selesai' ? 'Selesai' : 'Mengerjakan');
      if (o.status === 'Mengerjakan' && akhir && now > akhir + 3 * 60000) o.status = 'Waktu habis';
      if (o.status === 'Mengerjakan' && mulai && (dt ? now - dt : now - mulai) > PW.PUTUS_MENIT * 60000) o.status = 'Terputus';
      o.terkunci = kunci; o.percobaan = se ? Number(se.row[se.c.percobaan - 1]) || 0 : 0; o.mulai = pwJam_(mulai); o.tambahMenit = tw; o.detak = dt ? pwJam_(dt) : '';
      if (o.status === 'Mengerjakan' || o.status === 'Terputus') o.sisaMenit = Math.max(0, Math.ceil((akhir - now) / 60000));
    }
    // v1.138.1: hanya catatan sejak akses susulan/remedial dibuka (log ujian utama, mis. "Token salah", tidak ikut terhitung)
    var lgA = (lg[k] || []).filter(function(l) { return !mAk || (ujMsTeks_(l.waktu) || 0) >= mAk; });
    var pel = lgA.filter(function(l) { return l.oleh === 'Sistem'; }), rs = pwRingkasSanksi_(lgA);
    o.pelanggaran = pel.length; o.pelanggaranTerakhir = pel.length ? pel[pel.length - 1].jenis : '';
    o.pelanggaranTerakhirMs = pel.length ? (ujMsTeks_(pel[pel.length - 1].waktu) || 0) : 0;
    o.kunciKe = rs.kunci; o.berat = rs.berat;
    return o;
  });
}

// Cadangan tindakan. aksi: buka | tambah | perangkat
function waStafMasaSusulanAksi(token, idMasa, aksi, idUjian, idRombel, nama, alasan, menit) {
  var p = stafDariToken_(token);
  pssWajib_(p);
  var m = muCari_(idMasa), k = pwKunciSiswa_(idUjian, idRombel, nama);
  var x = amuAksesMasa_(m).filter(function(y) { return pwKunciSiswa_(y.idUjian, y.idRombel, y.nama) === k; })[0];
  if (!x) throw new Error('Siswa ini tidak punya akses susulan / remedial pada masa ujian ini.');
  var a = pwAlasan_(alasan);
  if (aksi === 'buka') {
    var rs = pwRingkasSanksi_(pwLogSiswa_(x.idUjian, x.idRombel, x.nama));
    if (rs.berat) throw new Error('Pelanggaran berat: jawaban sudah dikirim otomatis. Keputusan diambil Kepala Sekolah di Tinjauan Pelanggaran Berat.');
    var kunci = LockService.getScriptLock();
    kunci.waitLock(15000);
    try {
      var b = cariBarisSesiUjian_(x.idUjian, x.idRombel, x.nama);
      if (!b) throw new Error('Siswa ini belum memulai ujian.');
      b.sheet.getRange(b.rowIndex, b.cols.terkunci).setValue(false);
      b.sheet.getRange(b.rowIndex, b.cols.percobaan).setValue(0);
    } finally { kunci.releaseLock(); }
    try { ujsBuka_(x.idUjian, x.idRombel, x.nama); } catch (eS) {}
    pwCatat_(x.idUjian, x.idRombel, x.nama, 'Kunci dibuka pengawas', a, p.nama);
    catat_(p.peran, p.id, p.nama, 'Buka kunci susulan/remedial', x.nama + ' (ujian ' + x.idUjian + '): ' + a, 'OK');
    return { sukses: true };
  }
  if (aksi === 'tambah') {
    var n = parseInt(menit, 10);
    if (!(n >= 1 && n <= 30)) throw new Error('Tambahan waktu 1 sampai 30 menit.');
    var sudah = pwTambah_(x.idUjian, x.idRombel, x.nama);
    if (sudah + n > PW.MAKS_TAMBAH) throw new Error('Total tambahan waktu maksimal ' + PW.MAKS_TAMBAH + ' menit (sudah ' + sudah + ' menit).');
    pwTab_(PW.TAB_TW, PW.HDR_TW).appendRow([pwTeks_(pwWaktu_()), pwTeks_(x.idUjian), pwTeks_(x.idRombel), pwTeks_(x.nama), n, pwTeks_(a), pwTeks_(p.nama)]);
    try { CacheService.getScriptCache().remove('pw_tw'); } catch (e) {}
    PW_TW_ = null;
    if (typeof ujAwasKirim_ === 'function') ujAwasKirim_(null, [{ u: String(x.idUjian), r: String(x.idRombel), k: ujNormNama_(x.nama), menit: sudah + n }]);
    pwCatat_(x.idUjian, x.idRombel, x.nama, 'Tambah waktu ' + n + ' menit', a, p.nama);
    catat_(p.peran, p.id, p.nama, 'Tambah waktu susulan/remedial', x.nama + ' +' + n + ' menit (ujian ' + x.idUjian + '): ' + a, 'OK');
    return { sukses: true, tambahMenit: sudah + n };
  }
  if (aksi === 'perangkat') {
    var sh = pwTab_(PW.TAB_PD, PW.HDR_PD), kol = PW.HDR_PD.indexOf('STATUS') + 1, r0 = 0;
    pwBaca_(PW.TAB_PD, PW.HDR_PD).forEach(function(r) {
      if (r['STATUS'] === 'Aktif' && pwKunciSiswa_(r['ID UJIAN'], r['ID ROMBEL'], r['NAMA SISWA']) === k) { sh.getRange(r._baris, kol).setValue('Direset'); r0++; }
    });
    try { CacheService.getScriptCache().remove('pw_pd_' + k); } catch (e2) {}
    if (typeof ujAwasKirim_ === 'function') ujAwasKirim_([{ u: String(x.idUjian), r: String(x.idRombel), k: ujNormNama_(x.nama), sidik: '' }], null);
    pwCatat_(x.idUjian, x.idRombel, x.nama, 'Perangkat baru diizinkan pengawas', a, p.nama);
    catat_(p.peran, p.id, p.nama, 'Izinkan perangkat baru susulan/remedial', x.nama + ' (ujian ' + x.idUjian + '): ' + a, 'OK');
    return { sukses: true, direset: r0 };
  }
  throw new Error('Tindakan tidak dikenal.');
}
