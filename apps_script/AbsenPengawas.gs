// ============================================================================
// ABSEN PENGAWAS UJIAN (v1.136.0)
// Pada hari ujian serentak (masa ujian yang ditetapkan, sesi yang punya penugasan pengawas), absensi tatap muka
// tutor yang bertugas mengawas diganti absensi pengawas:
// - Pengawas absen per sesi (slot) dari layar ruang pengawas: selfie langsung dari kamera + GPS dalam radius
//   APW.RADIUS m dari koordinat lokasi masa ujian (Masa Ujian -> Lokasi; bawaan Kantor utama / Unit Sampiran).
// - Sebelum absen, token ujian disembunyikan dan tindakan pengawas (ganti token, buka kunci, tambah waktu,
//   izin perangkat, minta pimpinan) ditolak, di Apps Script maupun di Supabase (tabel pw_hadir).
// - Pengelola ujian yang hanya memantau (bukan pengawas ruang itu) tidak wajib absen.
// - Absen tatap muka (pindai QR) untuk tutor yang hari itu bertugas mengawas ditolak: absen lewat ruang pengawas.
// - Susulan & remedial tidak memakai pengawas (akses per siswa), jadi tidak terkena aturan ini.
// Data: tab ABSEN PENGAWAS (spreadsheet MENU, dibuat otomatis). Foto di folder Foto Absensi (rahasia).
// ============================================================================
var APW = {
  TAB: 'ABSEN PENGAWAS',
  HDR: ['ID', 'TANGGAL', 'MASA', 'NAMA MASA', 'SLOT', 'MAPEL', 'JAM SESI', 'ID PENGAWAS', 'NAMA PENGAWAS', 'RUANG', 'JAM ABSEN',
    'LAT', 'LNG', 'AKURASI', 'JARAK', 'LOKASI', 'FOTO', 'DICATAT PADA'],
  RADIUS: 30,          // meter dari koordinat lokasi masa ujian (wajib)
  AKURASI_MAKS: 50,    // GPS lebih kasar dari ini ditolak
  AWAL_MENIT: 120      // absen dibuka 2 jam sebelum sesi mulai sampai sesi berakhir
};
var APW_MEMO_ = null;

function apwBaca_() { return absBaca_(APW.TAB, APW.HDR); }
// {slot|idPengawas: {id, jam, ...}}
function apwPeta_() {
  if (APW_MEMO_) return APW_MEMO_;
  var t = apwBaca_(), o = {};
  for (var i = 1; i < t.v.length; i++) {
    var r = t.v[i], k = sTeks_(absNilai_(t, r, 'SLOT')).trim() + '|' + sTeks_(absNilai_(t, r, 'ID PENGAWAS')).trim();
    o[k] = { id: sTeks_(absNilai_(t, r, 'ID')), jam: absJam_(absNilai_(t, r, 'JAM ABSEN')), jarak: Number(absNilai_(t, r, 'JARAK')) || 0, baris: i + 1 };
  }
  return (APW_MEMO_ = o);
}
function apwLupakan_() { APW_MEMO_ = null; try { absLupakan_(APW.TAB); } catch (e) {} }
function apwSudah_(idSlot, idPengawas) { return apwPeta_()[String(idSlot) + '|' + String(idPengawas)] || null; }

// Ruang (kunci rombel SIM) yang diawasi pengguna ini pada slot s. Kosong = bukan pengawas sesi ini.
function apwRuangSaya_(p, s, m) {
  var per = pwRombelSlot_(m, [s], muKelas_(m)), tugas = pwTugasMasa_(m.id), rb = honProgramRombel_(), out = [];
  Object.keys(per[s.id] || {}).forEach(function(r) {
    var ef = pwEfektif_(tugas, s.id, r);
    if (ef && ef.idPengawas === p.id) out.push({ kunci: r, nama: pwNamaRuang_(r, rb), ruang: ef.ruang || '' });
  });
  return out;
}
function apwLokasi_(m) {
  var l = m.lokasi || muLokasiBaca_('');
  return { lat: Number(l.lat), lng: Number(l.lng), radius: APW.RADIUS, nama: l.nama || 'lokasi ujian' };
}
function apwJendela_(s) {
  var mulai = ujMs_(s.tanggal, s.jam);
  return { bukaMs: mulai - APW.AWAL_MENIT * 60000, akhirMs: ujBatasJadwal_(mulai, s.durasi, s.id, s.tanggal).akhirMs, mulaiMs: mulai };
}

// Info absen untuk layar pantau. Wajib hanya bagi pengawas ruang itu (milik).
function apwInfo_(cx) {
  var wajib = !!cx.milik, x = wajib ? apwSudah_(cx.s.id, cx.p.id) : null, lok = apwLokasi_(cx.m), j = apwJendela_(cx.s);
  return { wajib: wajib, sudah: !!x, jam: x ? x.jam : '', lokasi: lok.nama, radius: lok.radius, bukaMs: j.bukaMs, akhirMs: j.akhirMs };
}
// Penjaga tindakan pengawas (Apps Script).
function apwWajib_(cx) {
  if (!cx.milik || apwSudah_(cx.s.id, cx.p.id)) return;
  throw new Error('Absen pengawas dulu (selfie di ' + apwLokasi_(cx.m).nama + ') sebelum membuka token atau melakukan tindakan pengawas.');
}

// d: {lat, lng, akurasi, mock, foto(dataURL)}
function waStafPengawasAbsen(token, idSlot, d) {
  var p = stafDariToken_(token);
  d = d || {};
  var s = pwSlotCari_(idSlot);
  if (!s) throw new Error('Sesi ujian tidak ditemukan.');
  var m = muCari_(s.masa);
  if (m.status !== 'Ditetapkan') throw new Error('Masa ujian ini belum ditetapkan.');
  var ruang = apwRuangSaya_(p, s, m);
  if (!ruang.length) throw new Error('Anda bukan pengawas pada sesi ini.');
  var ada = apwSudah_(s.id, p.id);
  if (ada) return { sukses: true, sudah: true, jam: ada.jam, pesan: 'Anda sudah absen untuk sesi ini pukul ' + ada.jam + '.' };
  var hari = absHariIni_(), now = Date.now(), jd = apwJendela_(s);
  if (s.tanggal !== hari) throw new Error('Absen pengawas hanya pada hari ujian (' + s.tanggal + ').');
  if (now < jd.bukaMs) throw new Error('Absen pengawas dibuka ' + APW.AWAL_MENIT + ' menit sebelum sesi dimulai (pukul ' + pwJam_(jd.bukaMs) + ').');
  if (jd.akhirMs && now > jd.akhirMs) throw new Error('Sesi ini sudah berakhir. Absen pengawas tidak dapat dilakukan lagi.');
  // lokasi (wajib)
  if (d.mock === true) throw new Error('Lokasi palsu (mock location) terdeteksi. Matikan aplikasi pemalsu lokasi lalu ulangi.');
  var lat = Number(d.lat), lng = Number(d.lng), akr = Number(d.akurasi);
  if (d.lat === null || d.lat === undefined || !isFinite(lat) || !isFinite(lng)) throw new Error('Lokasi tidak terbaca. Nyalakan GPS lalu ulangi.');
  if (!(akr > 0) || akr > APW.AKURASI_MAKS) throw new Error('Sinyal GPS kurang akurat (±' + Math.round(akr || 0) + ' m, batas ±' + APW.AKURASI_MAKS + ' m). Tunggu sebentar di dekat jendela / area terbuka lalu ulangi.');
  var lok = apwLokasi_(m), jarak = muJarak_(lat, lng, lok.lat, lok.lng);
  if (jarak > lok.radius) throw new Error('Anda berada ' + Math.round(jarak) + ' m dari ' + lok.nama + '. Absen pengawas hanya dalam radius ' + lok.radius + ' m.');
  if (!d.foto) throw new Error('Selfie wajib untuk absen pengawas.');
  var kunci = LockService.getScriptLock();
  kunci.waitLock(20000);
  var jam;
  try {
    apwLupakan_();
    ada = apwSudah_(s.id, p.id);
    if (ada) return { sukses: true, sudah: true, jam: ada.jam, pesan: 'Anda sudah absen untuk sesi ini pukul ' + ada.jam + '.' };
    var f = absSimpanFoto_(d.foto, 'PENGAWAS_' + Utilities.formatDate(new Date(), absTz_(), 'yyyyMMdd_HHmmss') + '_' + p.id);
    var t = apwBaca_();
    jam = absJamKini_();
    t.sh.appendRow(absBaris_(t, {
      'ID': 'APW-' + absId_().toUpperCase(), 'TANGGAL': hari, 'MASA': m.id, 'NAMA MASA': m.nama, 'SLOT': s.id, 'MAPEL': s.namaMapel, 'JAM SESI': s.jam,
      'ID PENGAWAS': p.id, 'NAMA PENGAWAS': p.nama, 'RUANG': ruang.map(function(r) { return r.nama + (r.ruang ? ' (' + r.ruang + ')' : ''); }).join('; ').slice(0, 300),
      'JAM ABSEN': jam, 'LAT': lat, 'LNG': lng, 'AKURASI': Math.round(akr), 'JARAK': Math.round(jarak), 'LOKASI': lok.nama, 'FOTO': f.id, 'DICATAT PADA': absWaktu_()
    }));
    apwLupakan_();
  } finally { kunci.releaseLock(); }
  apwSbKirim_([{ slot: s.id, id: p.id, jam: jam }]);
  catat_(p.peran, '', p.nama, 'Absen pengawas', m.nama + ' · ' + s.namaMapel + ' ' + s.jam + ' · ' + Math.round(jarak) + ' m', 'OK');
  return { sukses: true, jam: jam, jarak: Math.round(jarak), pesan: 'Absen pengawas tercatat pukul ' + jam + '. Token dan tindakan pengawas sudah terbuka.' };
}

// Salinan ke Supabase (pw_hadir) agar jalur cepat ikut membuka token.
// aktif=true menyalakan gerbang absen di Supabase (penanda pw_meta 'absen_pw'; dikirim bersama salinan ruang pengawas).
function apwSbKirim_(daftar, aktif) {
  if (typeof bljRpc_ !== 'function' || (!aktif && (!daftar || !daftar.length))) return;
  try { bljRpc_('pw_hadir_set', { p_hadir: daftar || [], p_aktif: aktif ? true : null }); } catch (e) {}
}
// Kirim ulang absen 3 hari terakhir + nyalakan gerbang absen (dipanggil tiap salinan ruang pengawas dikirim).
function apwSbSemua_() {
  var t = apwBaca_(), batas = ujtTambahHari_(absHariIni_(), -3), out = [];
  for (var i = 1; i < t.v.length; i++) {
    if (absTgl_(absNilai_(t, t.v[i], 'TANGGAL')) < batas) continue;
    out.push({ slot: sTeks_(absNilai_(t, t.v[i], 'SLOT')).trim(), id: sTeks_(absNilai_(t, t.v[i], 'ID PENGAWAS')).trim(), jam: absJam_(absNilai_(t, t.v[i], 'JAM ABSEN')) });
  }
  apwSbKirim_(out, true);
  return out.length;
}

// ---------- tatap muka diganti absen pengawas ----------
// Nama (dinormalkan) pengawas yang bertugas pada tanggal ini di masa ujian yang ditetapkan -> [{masa, mapel, jam}].
function apwPengawasHari_(tanggal) {
  var out = {};
  muSemua_().filter(function(m) { return m.status === 'Ditetapkan' && m.dari <= tanggal && m.sampai >= tanggal; }).forEach(function(m) {
    var tugas = pwTugasMasa_(m.id), slot = muSlot_(m.id).filter(function(s) { return s.tanggal === tanggal; });
    if (!slot.length) return;
    var per = pwRombelSlot_(m, slot, muKelas_(m));
    slot.forEach(function(s) {
      Object.keys(per[s.id] || {}).forEach(function(r) {
        var ef = pwEfektif_(tugas, s.id, r);
        if (!ef || !ef.idPengawas) return;
        var k = normNama_(ef.namaPengawas);
        (out[k] = out[k] || []).push({ masa: m.nama, mapel: s.namaMapel, jam: s.jam });
      });
    });
  });
  return out;
}
// Pesan penolakan absen tatap muka untuk tutor ini pada hari ini ('' = boleh).
function apwTolakTatapMuka_(namaTutor, tanggal) {
  var x = [];
  try { x = apwPengawasHari_(tanggal)[normNama_(namaTutor)] || []; } catch (e) { return ''; }
  if (!x.length) return '';
  return namaTutor + ' bertugas sebagai pengawas ujian hari ini (' + x[0].masa + ', ' + x.map(function(y) { return y.jam + ' ' + y.mapel; }).slice(0, 3).join(', ') +
    '). Pada hari ujian serentak, absen tatap muka diganti absen pengawas: tutor absen sendiri dengan selfie di menu Pengawas Ujian.';
}

// ---------- rekap untuk pengelola ----------
function waStafPengawasAbsenDaftar(token, q) {
  var p = stafDariToken_(token);
  if (!ujtKelola_(p)) throw new Error('Rekap absen pengawas hanya untuk pengelola ujian.');
  q = q || {};
  var t = apwBaca_(), out = [];
  for (var i = t.v.length - 1; i >= 1 && out.length < 500; i--) {
    var r = t.v[i], tgl = absTgl_(absNilai_(t, r, 'TANGGAL')), masa = sTeks_(absNilai_(t, r, 'MASA')).trim();
    if (q.masa && masa !== String(q.masa)) continue;
    if (q.tanggal && tgl !== String(q.tanggal)) continue;
    out.push({ id: sTeks_(absNilai_(t, r, 'ID')), tanggal: tgl, masa: masa, namaMasa: sTeks_(absNilai_(t, r, 'NAMA MASA')), slot: sTeks_(absNilai_(t, r, 'SLOT')),
      mapel: sTeks_(absNilai_(t, r, 'MAPEL')), jamSesi: absJam_(absNilai_(t, r, 'JAM SESI')), pengawas: sTeks_(absNilai_(t, r, 'NAMA PENGAWAS')),
      ruang: sTeks_(absNilai_(t, r, 'RUANG')), jam: absJam_(absNilai_(t, r, 'JAM ABSEN')), jarak: Number(absNilai_(t, r, 'JARAK')) || 0,
      akurasi: Number(absNilai_(t, r, 'AKURASI')) || 0, lokasi: sTeks_(absNilai_(t, r, 'LOKASI')), adaFoto: !!sTeks_(absNilai_(t, r, 'FOTO')).trim() });
  }
  // pengawas yang belum absen untuk sesi yang sudah mulai (hari ini dan sebelumnya, masa ditetapkan)
  var belum = [], now = Date.now(), batas = ujtTambahHari_(absHariIni_(), -7);
  try {
    var sudah = apwPeta_();
    muSemua_().filter(function(m) { return m.status === 'Ditetapkan' && m.sampai >= batas && (!q.masa || m.id === String(q.masa)); }).forEach(function(m) {
      var tugas = pwTugasMasa_(m.id), slot = muSlot_(m.id).filter(function(s) { return s.tanggal >= batas && (!q.tanggal || s.tanggal === String(q.tanggal)); });
      var per = pwRombelSlot_(m, slot, muKelas_(m)), lihat = {};
      slot.forEach(function(s) {
        if (ujMs_(s.tanggal, s.jam) > now) return;
        Object.keys(per[s.id] || {}).forEach(function(r) {
          var ef = pwEfektif_(tugas, s.id, r);
          if (!ef || !ef.idPengawas || sudah[s.id + '|' + ef.idPengawas] || lihat[s.id + '|' + ef.idPengawas]) return;
          lihat[s.id + '|' + ef.idPengawas] = true;
          belum.push({ tanggal: s.tanggal, namaMasa: m.nama, mapel: s.namaMapel, jamSesi: s.jam, pengawas: ef.namaPengawas });
        });
      });
    });
  } catch (e) {}
  belum.sort(function(a, b) { return (b.tanggal + b.jamSesi).localeCompare(a.tanggal + a.jamSesi); });
  return { data: out, belum: belum.slice(0, 300), radius: APW.RADIUS };
}
function waStafPengawasAbsenFoto(token, id) {
  var p = stafDariToken_(token);
  var t = apwBaca_();
  for (var i = 1; i < t.v.length; i++) {
    var r = t.v[i];
    if (sTeks_(absNilai_(t, r, 'ID')) !== String(id)) continue;
    if (!ujtKelola_(p) && sTeks_(absNilai_(t, r, 'ID PENGAWAS')).trim() !== p.id) throw new Error('Tidak diizinkan.');
    var b = DriveApp.getFileById(sTeks_(absNilai_(t, r, 'FOTO')).trim()).getBlob();
    return { b64: Utilities.base64Encode(b.getBytes()), mime: b.getContentType() };
  }
  throw new Error('Data tidak ditemukan.');
}
