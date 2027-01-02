// ============================================================================
// v1.208.0: HARI, JAM, DAN RUANG DIATUR DARI PENGAMPU
// - Tutor, mapel, rombel, dan unit selalu dari daftar Pengampu; di sini hanya hari, jam, minggu, dan ruang.
// - Perubahan berlaku mulai satu tanggal: jadwal lama ditutup sehari sebelumnya, yang baru ditulis sebagai baris sendiri,
//   sehingga absensi & honor yang sudah tercatat tidak berubah.
// - Pengganti satu tanggal: jadwal tetapnya dipecah di tanggal itu lalu dilanjutkan.
// ============================================================================
function jamAmbil_(pm, ids) {
  var ada = {}, out = [];
  (Array.isArray(ids) ? ids : []).forEach(function(id) { ada[String(id)] = true; });
  pm.data.forEach(function(x) { if (ada[x.id] && x.aktif) { out.push(x); delete ada[x.id]; } });
  if (Object.keys(ada).length) throw new Error('Jadwal sudah berubah. Muat ulang halaman ini.');
  return out;
}
// Tulis: lama ditutup sebelum tanggal mulai (yang belum berjalan dinonaktifkan), baru ditambahkan. Bentrok diperiksa dulu.
function jamTulis_(pm, lama, mulai, baru) {
  var akhir = ujtTambahHari_(mulai, -1), tutup = {}, sel = [], cA = absCol_(pm.t, 'AKTIF') + 1, cS = absCol_(pm.t, 'TANGGAL SELESAI') + 1;
  lama.forEach(function(x) { tutup[x.id] = true; });
  var sim = pm.data.filter(function(x) { return x.aktif && !tutup[x.id]; });
  lama.forEach(function(x) { if (!x.dari || x.dari < mulai) sim.push(Object.assign({}, x, { sampai: x.sampai && x.sampai < akhir ? x.sampai : akhir })); });
  baru.forEach(function(b, i) { b.id = 'baru|' + i; b.aktif = true; });
  sim = jadDenganRencana_(sim.concat(baru), rpgMenunggu_());
  baru.forEach(function(b) {
    var x = jadBentrok_(sim, b, b.id);
    if (x.length) throw new Error('Bentrok: ' + x.filter(function(s, i) { return x.indexOf(s) === i; }).join('; ') + '.');
  });
  ['UNIT', 'MINGGU KE', 'RUANG', 'LOKASI'].forEach(function(k) { ubPastikanKolom_(JAD.TAB_PM, k); });
  absLupakan_(JAD.TAB_PM);
  var t = absBaca_(JAD.TAB_PM);
  if (baru.length) pgoTulisTeks_(t.sh, baru.map(function(b) {
    return absBaris_(t, { 'ID PEMETAAN': absId_(), 'ROMBEL': b.idRombel, 'MAPEL': b.kodeMapel, 'TUTOR': b.idTutor, 'HARI': b.hari, 'JAM MULAI': b.mulai, 'JAM SELESAI': b.selesai,
      'TANGGAL MULAI': b.dari, 'TANGGAL SELESAI': b.sampai, 'AKTIF': true, 'SESI': b.slot, 'PAKET': b.paket, 'UNIT': b.unit, 'MINGGU KE': b.minggu, 'RUANG': b.ruang, 'LOKASI': b.lokasi });
  }));   // yang baru ditulis dulu: terputus di tengah tidak menghilangkan jadwal
  lama.forEach(function(x) { sel.push(x.dari && x.dari >= mulai ? { r: x.baris, c: cA, v: false } : { r: x.baris, c: cS, v: x.sampai && x.sampai < akhir ? x.sampai : akhir }); });
  tulisSelSekaligus_(t.sh, sel);
  absLupakan_(JAD.TAB_PM);
}
function jamKunci_(fn) {
  var k = LockService.getScriptLock();
  k.waitLock(30000);
  try { return fn(); } finally { try { SpreadsheetApp.flush(); } catch (e) {} k.releaseLock(); }
}
// d: {id: [jadwal yang diganti], idTutor, kodeMapel, rombel: [..] (kosong = hentikan), unit: [..], hari, slot | (jamMulai, jamSelesai), minggu, ruang, lokasi, mulai}
function waStafPemetaanJamSimpan(token, d) {
  var p = pgoWajib_(token);
  d = d || {};
  var hari = absHariIni_(), mulai = d.mulai ? absTglSah_(d.mulai) : hari, rombel = (Array.isArray(d.rombel) ? d.rombel : []).map(String);
  if (mulai < hari) throw new Error('Tanggal mulai tidak boleh sebelum hari ini.');
  return jamKunci_(function() {
    var pm = jadBacaPm_(), lama = jamAmbil_(pm, d.id), baru = [];
    if (!lama.length && !rombel.length) throw new Error('Pilih minimal satu rombel.');
    if (rombel.length) {
      var t = rpgTujuan_(), ganti = t.terbuka && !t.langsung ? taGantiPada_(t.asal) : '', per = ganti && mulai >= ganti ? t.periode : nilPeriode_();
      var tatap = rpgTatap_(rpgBaca_().data, per), semua = absKelas_(''), idT = String(d.idTutor || ''), unit = ubKunciSah_(d.unit).split(',').filter(String);
      if (JAD.HARI.indexOf(String(d.hari || '')) < 0) throw new Error('Pilih harinya.');
      var s = d.slot ? jadAturan_().slot.filter(function(x) { return x.id === d.slot; })[0] : { nama: lama.length ? lama[0].slot : '', mulai: jadJamSah_(d.jamMulai), selesai: jadJamSah_(d.jamSelesai) };
      if (!s) throw new Error('Pilih sesinya.');
      if (s.selesai <= s.mulai) throw new Error('Jam selesai harus setelah jam mulai.');
      var lok = jadLokasiSah_(d), minggu = jadMingguSah_(d.minggu), sampai = lama.length ? lama[0].sampai : '';
      if (sampai && sampai < mulai) throw new Error('Jadwal ini sudah berakhir sebelum tanggal itu.');
      rombel.filter(function(r, i) { return rombel.indexOf(r) === i; }).forEach(function(r) {
        var k = absKelasCek_(semua, r, d.kodeMapel), m = tatap[r + '|' + d.kodeMapel] || {};
        if (!k) throw new Error('Mapel itu tidak ada di salah satu rombel.');
        var us = unit.length ? unit.filter(function(u) { return m[u] === idT; }) : Object.keys(m).filter(function(u) { return m[u] === idT; });
        if (!us.length) throw new Error(k.namaMapel + ' ' + k.namaRombel + ' bukan kelas tatap muka tutor ini di daftar Pengampu.');
        baru.push({ idRombel: r, kodeMapel: k.kodeMapel, idTutor: idT, hari: d.hari, mulai: s.mulai, selesai: s.selesai, dari: mulai, sampai: sampai, slot: s.nama, paket: k.program,
          unit: unit.length ? ubKunci_(us) : '', minggu: minggu, ruang: lok.ruang, lokasi: lok.lokasi });
      });
    }
    jamTulis_(pm, lama, mulai, baru);
    catat_(p.peran, '-', p.nama, baru.length ? 'Atur hari & jam' : 'Hentikan jadwal', (d.kodeMapel || (lama[0] || {}).kodeMapel) + ': ' + (baru.length ? baru.length + ' rombel, ' + d.hari + ' ' + baru[0].mulai : lama.length + ' jadwal') + ' mulai ' + mulai, 'OK');
    return { sukses: true, jumlah: baru.length, mulai: mulai };
  });
}
// d: {id: [..], tanggal, idTutor ('' = pertemuan tanggal itu ditiadakan)}
function waStafPemetaanPenggantiSimpan(token, d) {
  var p = pgoWajib_(token), tgl = absTglSah_(d && d.tanggal), idT = String(d.idTutor || ''), pt = absPetaTutor_();
  if (tgl < absHariIni_()) throw new Error('Tanggal itu sudah lewat.');
  if (idT && (!pt[idT] || !pt[idT].aktif)) throw new Error('Tutor tidak ditemukan atau nonaktif.');
  return jamKunci_(function() {
    var pm = jadBacaPm_(), lama = jamAmbil_(pm, d.id), baru = [], ts = absBaca_('SESI BELAJAR'), besok = ujtTambahHari_(tgl, 1);
    if (!lama.length) throw new Error('Pilih jadwalnya.');
    lama.forEach(function(x) {
      if (!jadBerlakuDasar_(x, tgl)) throw new Error('Jadwal sudah berubah. Muat ulang halaman ini.');
      var sesi = absSesiCari_(ts, tgl, x.idRombel, x.kodeMapel, x.unit);
      if (sesi && sTeks_(absNilai_(ts, sesi.r, 'STATUS')).trim() === 'Hadir') throw new Error('Tutor sudah absen pada pertemuan ini, jadi tidak bisa diganti lagi.');
      if (idT) baru.push(Object.assign({}, x, { idTutor: idT, dari: tgl, sampai: tgl, minggu: '' }));
      if (!x.sampai || x.sampai > tgl) baru.push(Object.assign({}, x, { dari: besok }));
    });
    jamTulis_(pm, lama, tgl, baru);
    catat_(p.peran, '-', p.nama, idT ? 'Tutor pengganti' : 'Tiadakan pertemuan', lama[0].kodeMapel + ' ' + tgl + (idT ? ': ' + pt[idT].nama : ''), 'OK');
    return { sukses: true };
  });
}
