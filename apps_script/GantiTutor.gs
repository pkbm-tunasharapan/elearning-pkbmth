// ============================================================================
// v1.207.0: GANTI TUTOR (satu kali simpan)
// - Semua tugas seorang tutor dipindahkan ke penggantinya: kelas online, tatap muka + jadwal mingguan, wali kelas, pengawas ujian.
// - mulai 'lanjut' = semester yang disiapkan (berlaku otomatis saat semester berganti); 'kini' = mulai hari ini, termasuk semester
//   yang sudah disiapkan. Absensi, nilai, dan honor yang sudah tercatat tetap atas nama tutor lama.
// - Wali kelas terjadwal: tab RENCANA PENGAMPU, JENIS "Wali", kolom MAPEL = tutor yang digantikan. Hanya berlaku bila walinya
//   masih tutor itu, jadi penggantian manual sesudahnya tidak tertimpa.
// - Saat semester berganti, wali semester lama disimpan (JENIS "WaliLama") supaya tanda tangan rapornya tidak ikut berganti.
// - Aman diulang: yang sudah berpindah tidak ditemukan lagi, jadi proses yang terputus cukup dijalankan sekali lagi.
// ============================================================================
// ---------- wali kelas ----------
// {idRombel: {lama, baru}} wali yang dijadwalkan untuk semester per dan masih berlaku
function rpgWaliRencana_(data, per, wali) {
  var out = {}, kp = arsKunciPer_(per);
  data.forEach(function(r) { if (r[0] === kp && r[1] === 'Wali' && (wali[r[2]] || '') === r[3]) out[r[2]] = { lama: r[3], baru: r[5] }; });
  return out;
}
function rpgWaliLama_(data, per) {
  var out = {}, kp = arsKunciPer_(per);
  data.forEach(function(r) { if (r[0] === kp && r[1] === 'WaliLama') out[r[2]] = r[5]; });
  return out;
}
// ubah: {idRombel: idTutor}
function gttWaliTulis_(ubah) {
  var rb = absBaca_('ROMBEL'), c = absCol_(rb, 'TUTOR'), n = 0;
  if (c < 0) throw new Error('Kolom TUTOR tidak ada di tabel ROMBEL.');
  for (var i = 1; i < rb.v.length; i++) {
    var id = sTeks_(absNilai_(rb, rb.v[i], 'ID ROMBEL')).trim();
    if (!ubah[id] || sTeks_(absNilai_(rb, rb.v[i], 'TUTOR')).trim() === ubah[id]) continue;
    rb.sh.getRange(i + 1, c + 1).setValue(ubah[id]);
    n++;
  }
  if (n) { absLupakan_('ROMBEL'); try { itsTandai_(); nsbTandai_(); } catch (e) {} }
  return n;
}
// Semester berganti: simpan wali semester lama (sekali), lalu pasang wali yang dijadwalkan.
function rpgWaliTerapkan_(t) {
  var lock = LockService.getScriptLock();
  lock.waitLock(30000);
  try { in2KunciMulai_();
    var b = rpgBaca_(), wali = nilWaliPeta_(), kl = arsKunciPer_(t.asal), ubah = {}, pt = absPetaTutor_();
    if (!b.data.some(function(r) { return r[0] === kl && r[1] === 'WaliLama'; })) {
      Object.keys(wali).forEach(function(id) { b.data.push([kl, 'WaliLama', id, '', '', wali[id], 'Sistem', absWaktu_()]); });
      rpgTulis_(b, b.data);
    }
    var w = rpgWaliRencana_(b.data, t.periode, wali);
    Object.keys(w).forEach(function(id) { if (pt[w[id].baru] && pt[w[id].baru].aktif) ubah[id] = w[id].baru; });
    return gttWaliTulis_(ubah);
  } catch (e) { in2KunciGagal_(); throw e; } finally { try { in2KunciSelesai_(); SpreadsheetApp.flush(); } finally { lock.releaseLock(); } }
}

// ---------- pemeriksaan ----------
function gttPilihan_() {
  var t = rpgTujuan_(), out = [];
  if (t.terbuka) out.push({ jenis: 'lanjut', nama: arsNamaPer_(t.periode), mulai: t.langsung ? '' : taGantiPada_(t.asal) });
  if (!(t.terbuka && t.langsung)) out.push({ jenis: 'kini', nama: 'Hari ini', mulai: absHariIni_() });
  return { t: t, pilihan: out };
}
// Baris untuk waStafRencanaPengampuSimpan: semua kelas x unit milik dari, diganti ke.
function gttBaris_(data, per, online, dari, ke, sah, unitSah) {
  var b = {}, isi = function(k, u, kolom) {
    if (!sah[k] || !unitSah[u]) return;
    var q = k.split('|'), x = b[k + '|' + u] = b[k + '|' + u] || { idRombel: q[0], kodeMapel: q[1], unit: u };
    x[kolom] = ke;
  };
  [[online, 'idTutor'], [rpgTatap_(data, per), 'tatap'], [rpgPeta_(data, per, 'Tatap'), 'tatap']].forEach(function(s) {
    Object.keys(s[0]).forEach(function(k) { Object.keys(s[0][k]).forEach(function(u) { if (s[0][k][u] === dari) isi(k, u, s[1]); }); });
  });
  return Object.keys(b).map(function(k) { return b[k]; });
}
function gttSusun_(dari, ke, mulai) {
  var g = gttPilihan_(), t = g.t, kini = nilPeriode_(), data = rpgBaca_().data, sah = {}, unitSah = {}, hari = absHariIni_(), aktif = {};
  if (!g.pilihan.some(function(x) { return x.jenis === mulai; })) throw new Error('Pilihan waktunya sudah berubah. Muat ulang halaman ini.');
  pgoPasangan_().forEach(function(k) { sah[k.idRombel + '|' + k.kodeMapel] = true; });
  ubUnit_().forEach(function(u) { if (u.aktif) unitSah[u.id] = true; });
  var out = { kini: [], lanjut: [], wali: [], waliRencana: [], pengawas: [], t: t, per: mulai === 'kini' ? kini : t.periode }, unit = Object.keys(unitSah);
  if (mulai === 'kini') {
    var on = {}, peta = pgoPeta_();
    Object.keys(peta).forEach(function(k) { on[k] = {}; unit.forEach(function(u) { on[k][u] = peta[k].unit[u] || peta[k].semua; }); });
    out.kini = gttBaris_(data, kini, on, dari, ke, sah, unitSah);
    // bawaan "semua unit" yang semua unitnya sudah dipegang tutor lain tetap harus dilepas
    var ada = {};
    out.kini.forEach(function(x) { if (x.idTutor) ada[x.idRombel + '|' + x.kodeMapel] = true; });
    Object.keys(peta).forEach(function(k) {
      if (peta[k].semua !== dari || ada[k] || !sah[k] || !unit.length) return;
      var q = k.split('|');
      out.kini.push({ idRombel: q[0], kodeMapel: q[1], unit: unit[0], idTutor: on[k][unit[0]] });
    });
  }
  if (t.terbuka) out.lanjut = gttBaris_(data, t.periode, rpgPeta_(data, t.periode, 'Rencana'), dari, ke, sah, unitSah);
  // wali kelas rombel aktif
  var rb = absBaca_('ROMBEL'), wali = nilWaliPeta_(), plan = rpgWaliRencana_(data, t.periode, wali);
  for (var i = 1; i < rb.v.length; i++) if (absBenar_(absNilai_(rb, rb.v[i], 'AKTIF'))) aktif[sTeks_(absNilai_(rb, rb.v[i], 'ID ROMBEL')).trim()] = sTeks_(absNilai_(rb, rb.v[i], 'NAMA ROMBEL')).trim();
  Object.keys(aktif).forEach(function(id) {
    var w = wali[id] || '', nanti = plan[id] ? plan[id].baru : w;
    if (mulai === 'kini' && w === dari) out.wali.push({ id: id, nama: aktif[id] });
    if (mulai === 'lanjut' ? nanti === dari : !!plan[id] && (w === dari || nanti === dari)) out.waliRencana.push({ id: id, nama: aktif[id], lama: mulai === 'kini' && w === dari ? ke : w, baru: nanti === dari ? ke : nanti });
  });
  // pengawas masa ujian yang belum dimulai
  var akun = pgoAkunTutor_(), ids = (akun[dari] || []).map(function(u) { return u.id; }), batas = mulai === 'kini' ? hari : (taGantiPada_(t.asal) || hari);
  out.akun = (akun[ke] || [])[0] || null;
  if (ids.length) muSemua_().forEach(function(m) {
    if (!(m.dari >= batas)) return;
    var tugas = pwTugasMasa_(m.id), n = tugas.filter(function(r) { return ids.indexOf(r['ID PENGAWAS']) >= 0; }).length;
    if (n) out.pengawas.push({ m: m, n: n, tugas: tugas.map(function(r) { return { slot: r['SLOT'], rombel: r['ROMBEL'], ruang: r['RUANG'], idPengawas: ids.indexOf(r['ID PENGAWAS']) >= 0 && out.akun ? out.akun.id : r['ID PENGAWAS'] }; }) });
  });
  return out;
}
// Jadwal yang tidak bisa berpindah karena bentrok (simulasi, tidak menulis apa pun).
function gttBentrok_(s, mulai) {
  var baris = (mulai === 'kini' ? s.kini : s.lanjut).filter(function(x) { return x.tatap; }), keys = {};
  if (!baris.length) return [];
  var data = rpgBaca_().data.map(function(r) { return r.slice(); });
  rpgTatapTulis_(data, arsKunciPer_(s.per), baris, '', '');
  baris.forEach(function(x) { keys[x.idRombel + '|' + x.kodeMapel] = true; });
  return jadSelarasTatap_(null, s.per, keys, mulai === 'kini' && s.t.terbuka, rpgPeta_(data, s.per, 'Tatap')).gagal;
}
// Yang tidak dipindahkan otomatis.
function gttSisa_(dari, mulai) {
  var out = [], hari = absHariIni_(), n = 0, us = 0, ktr = 0;
  jadBacaPm_().data.forEach(function(x) { if (x.aktif && x.idTutor === dari && x.dari && x.dari === x.sampai && x.dari >= hari) n++; });
  if (n) out.push(n + ' jadwal tutor pengganti satu tanggal. Ganti di Jadwal > Per tanggal.');
  var t = jadTabUsulan_();
  for (var i = 1; i < t.v.length; i++) { var o = jadUsulanObj_(t, t.v[i]); if (o.tutor === dari && o.status === 'Menunggu') us++; }
  if (us) out.push(us + ' usulan jadwal yang menunggu persetujuan. Tolak di Usulan Jadwal bila tidak dipakai.');
  ktr = ktrMilik_(ktrBaca_().data, dari).length;
  if (ktr) out.push(ktr + ' kontrak kerja. Tarik atau terbitkan ulang di Kontrak Kerja Tutor.');
  return out;
}
function gttData_(dari, ke, mulai) {
  var g = gttPilihan_(), pt = absPetaTutor_(), wali = nilWaliPeta_(), pakai = {};
  Object.keys(wali).forEach(function(k) { pakai[wali[k]] = true; });
  var out = { pilihan: g.pilihan, tutor: Object.keys(pt).map(function(k) { return pt[k]; }).filter(function(x) { return x.aktif || pakai[x.id]; })
    .map(function(x) { return { id: x.id, nama: x.nama, aktif: !!x.aktif }; }).sort(function(a, b) { return a.nama.localeCompare(b.nama); }) };
  if (!dari || !ke) return out;
  if (!pt[dari]) throw new Error('Tutor yang diganti tidak ditemukan.');
  if (!pt[ke] || !pt[ke].aktif) throw new Error('Tutor pengganti tidak ditemukan atau nonaktif.');
  if (dari === ke) throw new Error('Pilih tutor pengganti yang berbeda.');
  var s = gttSusun_(dari, ke, mulai), nm = {}, un = {}, js = utuJumlah_();
  pgoPasangan_().forEach(function(k) { nm[k.idRombel + '|' + k.kodeMapel] = k; });
  ubUnit_().forEach(function(u) { un[u.id] = u.nama; });
  var ringkas = function(l, kolom) {
    return l.filter(function(x) { return x[kolom] === ke && (kolom === 'tatap' || (js[x.idRombel] || {})[x.unit]); }).map(function(x) {
      var k = nm[x.idRombel + '|' + x.kodeMapel];
      return { mapel: k.namaMapel, rombel: k.namaRombel, unit: un[x.unit] };
    });
  };
  var utama = mulai === 'kini' ? s.kini : s.lanjut;
  out.hasil = { online: ringkas(utama, 'idTutor'), tatap: ringkas(utama, 'tatap'), wali: (mulai === 'kini' ? s.wali : s.waliRencana).map(function(x) { return x.nama; }),
    pengawas: s.akun ? s.pengawas.reduce(function(a, x) { return a + x.n; }, 0) : 0, rencana: mulai === 'kini' ? s.lanjut.length : 0, bentrok: gttBentrok_(s, mulai), sisa: gttSisa_(dari, mulai), tanpaAkun: !s.akun };
  if (!s.akun && s.pengawas.length) out.hasil.sisa.push('Tugas pengawas ujian, karena penggantinya belum punya akun Tutor aktif.');
  out.hasil.jumlah = s.kini.length + s.lanjut.length + s.wali.length + s.waliRencana.length + out.hasil.pengawas;
  return out;
}
// d: {dari, ke, mulai}; tanpa dari/ke = pilihan saja.
function waStafPengampuGantiPeriksa(token, d) {
  pgoWajib_(token);
  d = d || {};
  return gttData_(String(d.dari || ''), String(d.ke || ''), String(d.mulai || ''));
}
// d: {dari, ke, mulai, jumlah}: jumlah = yang dilihat pengguna di ringkasan.
function waStafPengampuGanti(token, d) {
  var p = pgoWajib_(token), dari = String(d && d.dari || ''), ke = String(d && d.ke || ''), mulai = String(d && d.mulai || '');
  var lihat = gttData_(dari, ke, mulai), pt = absPetaTutor_();
  if (!lihat.hasil) throw new Error('Pilih tutor yang diganti dan penggantinya.');
  if (!lihat.hasil.jumlah) throw new Error('Tidak ada tugas yang perlu dipindahkan.');
  if (lihat.hasil.jumlah !== Number(d.jumlah)) throw new Error('Datanya baru saja berubah. Periksa lagi ringkasannya.');
  var s = gttSusun_(dari, ke, mulai), jadwal = null;
  if (s.kini.length) jadwal = rpgSimpanKini_(token, p, arsKunciPer_(nilPeriode_()), s.kini).jadwal;
  if (s.lanjut.length) waStafRencanaPengampuSimpan(token, { periode: arsKunciPer_(s.t.periode), baris: s.lanjut });
  if (s.wali.length || s.waliRencana.length) {
    var lock = LockService.getScriptLock();
    lock.waitLock(30000);
    try { in2KunciMulai_();
      if (s.waliRencana.length) {
        var b = rpgBaca_(), kp = arsKunciPer_(s.t.periode), ganti = {};
        s.waliRencana.forEach(function(x) { ganti[x.id] = true; });
        var data = b.data.filter(function(r) { return !(r[0] === kp && r[1] === 'Wali' && ganti[r[2]]); });
        s.waliRencana.forEach(function(x) { if (x.lama !== x.baru) data.push([kp, 'Wali', x.id, x.lama, '', x.baru, p.nama, absWaktu_()]); });
        rpgTulis_(b, data);
      }
      var ubah = {};
      s.wali.forEach(function(x) { ubah[x.id] = ke; });
      if (s.wali.length) gttWaliTulis_(ubah);
    } catch (e) { in2KunciGagal_(); throw e; } finally { try { in2KunciSelesai_(); SpreadsheetApp.flush(); } finally { lock.releaseLock(); } }
  }
  if (s.akun) s.pengawas.forEach(function(x) { pwTugasTulis_(p, x.m, x.tugas); });
  catat_(p.peran, '-', p.nama, 'Ganti tutor', pt[dari].nama + ' → ' + pt[ke].nama + ' (' + (mulai === 'kini' ? 'mulai hari ini' : arsNamaPer_(s.t.periode)) + '): ' + lihat.hasil.online.length + ' online, ' +
    lihat.hasil.tatap.length + ' tatap muka, wali ' + (lihat.hasil.wali.join(', ') || '-') + ', ' + lihat.hasil.pengawas + ' pengawas', 'OK');
  return { sukses: true, hasil: lihat.hasil, gagal: (jadwal && jadwal.gagal) || lihat.hasil.bentrok };
}
