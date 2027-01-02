// ============================================================================
// v1.206.0: TUTOR TATAP MUKA DARI DAFTAR PENGAMPU
// - Tab RENCANA PENGAMPU, JENIS "Tatap": tutor tatap muka per semester x rombel x mapel x unit ('-' = tidak ada tatap muka).
// - Kelas yang belum pernah diatur di layar Pengampu memakai tutor di jadwal mingguan (tab PEMETAAN).
// - Jadwal mingguan hanya menentukan hari, jam, dan ruang. Saat tutor tatap muka diubah, jadwal yang berjalan ditutup kemarin
//   dan dilanjutkan atas nama tutor baru mulai hari ini, sehingga absensi & honor yang sudah tercatat tidak berubah.
// ============================================================================
function rpgJadwalRutin_(x, hari) { return x.aktif && !(x.sampai && x.sampai < hari) && !(x.dari && x.dari === x.sampai); }   // bukan jadwal satu tanggal
function rpgUnitJadwal_(x, js) { return x.unit ? x.unit.split(',').map(function(u) { return u.trim(); }).filter(String) : Object.keys(js || {}); }
// 'rombel|mapel' -> {idUnit: idTutor tatap muka}
function rpgTatap_(data, per) {
  var out = {}, hari = absHariIni_(), jumlah = utuJumlah_(), pt = absPetaTutor_(), eks = rpgPeta_(data, per, 'Tatap');
  jadBacaPm_().data.filter(function(x) { return rpgJadwalRutin_(x, hari); }).sort(function(a, b) { return String(a.dari).localeCompare(String(b.dari)); }).forEach(function(x) {
    var k = x.idRombel + '|' + x.kodeMapel, o = out[k] = out[k] || {};
    rpgUnitJadwal_(x, jumlah[x.idRombel]).forEach(function(u) { if (x.idTutor) o[u] = x.idTutor; });
  });
  Object.keys(eks).forEach(function(k) {
    var o = out[k] = out[k] || {};
    Object.keys(eks[k]).forEach(function(u) { var id = eks[k][u]; if (id === '-' || !pt[id] || !pt[id].aktif) delete o[u]; else o[u] = id; });
  });
  return out;
}
// Ubah data (larik baris RPG) di tempat; mengembalikan jumlah perubahan.
function rpgTatapTulis_(data, kp, baris, nama, kini) {
  var idx = {}, n = 0;
  data.forEach(function(r, i) { if (r[0] === kp && r[1] === 'Tatap') idx[r[2] + '|' + r[3] + '|' + r[4]] = i; });
  baris.forEach(function(x) {
    if (x.tatap === undefined) return;
    var k = x.idRombel + '|' + x.kodeMapel + '|' + x.unit, isi = String(x.tatap || '') || '-', i = idx[k];
    if (i !== undefined && data[i][5] === isi) return;
    n++;
    var r = [kp, 'Tatap', x.idRombel, x.kodeMapel, x.unit, isi, nama, kini];
    if (i === undefined) { idx[k] = data.length; data.push(r); } else data[i] = r;
  });
  return n;
}
// Jadwal x dibagi menurut tutor tatap muka tiap unitnya: {idTutor atau '-': kunci unit}
function rpgTatapBagi_(x, eks, js) {
  var e = eks[x.idRombel + '|' + x.kodeMapel], unit = rpgUnitJadwal_(x, js), per = {}, out = {};
  if (!e || !unit.length) { out[x.idTutor] = x.unit; return out; }
  unit.forEach(function(u) { var t = e[u] || x.idTutor; (per[t] = per[t] || []).push(u); });
  var ks = Object.keys(per);
  ks.forEach(function(t) { out[t] = ks.length === 1 ? x.unit : ubKunci_(per[t]); });
  return out;
}
// Jadwal mingguan seolah-olah daftar Pengampu semester per sudah berlaku (untuk kontrak yang disiapkan).
function rpgJadwalIkut_(per) {
  var eks = rpgPeta_(rpgBaca_().data, per, 'Tatap'), jumlah = utuJumlah_(), out = [];
  jadBacaPm_().data.forEach(function(x) {
    if (!x.aktif || (x.dari && x.dari === x.sampai)) { out.push(x); return; }
    var b = rpgTatapBagi_(x, eks, jumlah[x.idRombel]);
    Object.keys(b).forEach(function(t) { if (t !== '-') out.push(Object.assign({}, x, { idTutor: t, unit: b[t] })); });
  });
  return out;
}
// v1.207.1: semester berikutnya yang sudah ditetapkan tetapi belum berlaku: {per, asal, mulai}; selain itu null.
// draf = true: termasuk yang belum ditetapkan.
function rpgMenunggu_(draf) {
  var t = rpgTujuan_(), mulai = t.terbuka && !t.langsung && (draf || t.meta.tetap) ? taGantiPada_(t.asal) : '';
  return mulai && mulai > absHariIni_() ? { per: t.periode, asal: t.asal, mulai: mulai, tetap: !!t.meta.tetap } : null;
}
// Jadwal dipecah pada hari ganti semester: tutor lama sampai sehari sebelumnya, tutor baru sesudahnya. Hanya untuk ditampilkan / dicetak.
function jadDenganRencana_(data, w) {
  if (!w) return data;
  var eks = rpgPeta_(rpgBaca_().data, w.per, 'Tatap'), jumlah = utuJumlah_(), hari = absHariIni_(), akhir = ujtTambahHari_(w.mulai, -1), out = [];
  data.forEach(function(x) {
    if (!eks[x.idRombel + '|' + x.kodeMapel] || !rpgJadwalRutin_(x, hari) || (x.sampai && x.sampai < w.mulai)) { out.push(x); return; }
    var b = rpgTatapBagi_(x, eks, jumlah[x.idRombel]), ts = Object.keys(b);
    if (ts.length === 1 && ts[0] === x.idTutor) { out.push(x); return; }
    if (!x.dari || x.dari < w.mulai) out.push(Object.assign({}, x, { sampai: akhir }));
    ts.forEach(function(t) { if (t !== '-') out.push(Object.assign({}, x, { idTutor: t, unit: b[t], dari: x.dari > w.mulai ? x.dari : w.mulai })); });
  });
  return out;
}
// Samakan tutor jadwal mingguan dengan daftar Pengampu mulai hari ini. keys: {key: true} atau null = semua kelas.
// lewatiDepan: jadwal yang baru mulai nanti milik semester berikutnya, tidak disentuh.
// uji = peta tatap muka percobaan: hanya menghitung yang akan berpindah / bentrok, tidak menulis.
function jadSelarasTatap_(p, per, keys, lewatiDepan, uji) {
  var out = { pindah: 0, henti: 0, gagal: [] }, hari = absHariIni_(), akhir = ujtTambahHari_(hari, -1), lock = LockService.getScriptLock();
  lock.waitLock(30000);
  try {
    var eks = uji || rpgPeta_(rpgBaca_().data, per, 'Tatap'), jumlah = utuJumlah_(), pt = absPetaTutor_(), pm = jadBacaPm_(), ganti = [];
    pm.data.forEach(function(x) {
      var key = x.idRombel + '|' + x.kodeMapel;
      if (!eks[key] || (keys && !keys[key]) || !rpgJadwalRutin_(x, hari) || (lewatiDepan && x.dari > hari)) return;
      var b = rpgTatapBagi_(x, eks, jumlah[x.idRombel]), ts = Object.keys(b);
      if (ts.length === 1 && ts[0] === x.idTutor) return;
      ganti.push({ x: x, baru: ts.filter(function(t) { return t !== '-'; }).map(function(t) { return Object.assign({}, x, { id: x.id + '|' + t, idTutor: t, unit: b[t], dari: x.dari > hari ? x.dari : hari }); }) });
    });
    // semua perpindahan dianggap terjadi bersamaan; yang bentrok dikembalikan ke jadwal lama lalu diperiksa ulang
    for (var ulang = true; ulang;) {
      ulang = false;
      var lepas = {}, sim = [];
      ganti.forEach(function(g) { lepas[g.x.id] = true; sim = sim.concat(g.baru); });
      sim = sim.concat(pm.data.filter(function(x) { return !lepas[x.id]; }));
      for (var i = 0; i < ganti.length && !ulang; i++) {
        var alasan = '';
        ganti[i].baru.forEach(function(b) { if (!pt[b.idTutor] || !pt[b.idTutor].aktif) alasan = 'tutor nonaktif'; else alasan = alasan || jadBentrok_(sim, b, b.id)[0] || ''; });
        if (!alasan) continue;
        out.gagal.push({ x: ganti[i].x, alasan: alasan });
        ganti.splice(i, 1);
        ulang = true;
      }
    }
    var sel = [], baris = [], cA = absCol_(pm.t, 'AKTIF') + 1, cS = absCol_(pm.t, 'TANGGAL SELESAI') + 1;
    ganti.forEach(function(g) {
      var x = g.x;
      sel.push(x.dari && x.dari >= hari ? { r: x.baris, c: cA, v: false } : { r: x.baris, c: cS, v: akhir });
      if (g.baru.length) out.pindah++; else out.henti++;
      g.baru.forEach(function(b) {
        baris.push(absBaris_(pm.t, { 'ID PEMETAAN': absId_(), 'ROMBEL': b.idRombel, 'MAPEL': b.kodeMapel, 'TUTOR': b.idTutor, 'HARI': b.hari, 'JAM MULAI': b.mulai, 'JAM SELESAI': b.selesai,
          'TANGGAL MULAI': b.dari, 'TANGGAL SELESAI': b.sampai, 'AKTIF': true, 'SESI': b.slot, 'PAKET': b.paket, 'UNIT': b.unit, 'MINGGU KE': b.minggu, 'RUANG': b.ruang, 'LOKASI': b.lokasi }));
      });
    });
    if (uji) { baris = []; sel = []; }
    if (baris.length) pgoTulisTeks_(pm.t.sh, baris);   // yang baru ditulis dulu: terputus di tengah tidak menghilangkan jadwal
    if (!uji) { tulisSelSekaligus_(pm.t.sh, sel); absLupakan_(JAD.TAB_PM); }
  } finally { try { SpreadsheetApp.flush(); } catch (eF) {} lock.releaseLock(); }
  if (out.gagal.length) {
    jadLengkapi_(out.gagal.map(function(g) { return g.x; }));
    out.gagal = out.gagal.map(function(g) { return g.x.namaMapel + ' ' + g.x.namaRombel + ', ' + g.x.hari + ' ' + g.x.mulai + ': ' + g.alasan; });
  }
  if (!uji && (out.pindah || out.henti || out.gagal.length)) catat_(p.peran, '-', p.nama, 'Jadwal mengikuti pengampu', out.pindah + ' berganti tutor, ' + out.henti + ' dihentikan, ' + out.gagal.length + ' bentrok', 'OK');
  return out;
}
// Untuk form jadwal: tutor tatap muka semester yang disiapkan (bila sudah terbuka) atau semester berjalan, dan kelas yang belum punya jam.
function rpgTatapForm_() {
  var s = rpgSumber_('auto'), peta = rpgTatap_(rpgBaca_().data, s.periode), hari = absHariIni_(), jumlah = utuJumlah_(), ada = {}, belum = [];
  jadBacaPm_().data.forEach(function(x) { if (rpgJadwalRutin_(x, hari)) rpgUnitJadwal_(x, jumlah[x.idRombel]).forEach(function(u) { ada[x.idRombel + '|' + x.kodeMapel + '|' + u] = true; }); });
  Object.keys(peta).forEach(function(k) {
    var q = k.split('|');
    Object.keys(peta[k]).forEach(function(u) { if (!ada[k + '|' + u]) belum.push({ idRombel: q[0], kodeMapel: q[1], unit: u, idTutor: peta[k][u] }); });
  });
  return { nama: arsNamaPer_(s.periode), peta: peta, belum: belum, mulai: s.jenis === 'lanjut' && !s.langsung ? taGantiPada_(s.asal) : '' };
}
