// ============================================================================
// REKAP NILAI MASA UJIAN (v1.98.0) - semua jenis masa (UTS, UAS, UPK, Ujian lainnya, Tryout)
// Per rombel: tabel siswa x mapel berisi nilai ujian (nilai terbaik, persen 0-100) dari tab Hasil Ujian.
// Penanda: R = hasil remedial, S = susulan. Di bawah tiap mapel: tertinggi, terendah, rata-rata (tanpa peringkat).
// Jadwal ujian tulis (Kertas) tidak tercatat di Hasil Ujian; nilainya di menu Nilai & Rapor.
// v1.152.0: UTS / UAS juga membaca tab NILAI (upload format / input Nilai & Rapor), sama seperti rapor:
//   nilai tercatat di NILAI dipakai (tanda U = nilai upload/input); bila tidak ada, hasil ujian TH.E-Course.
// ============================================================================
function waStafMasaRekapNilai(token, idMasa) {
  var p = stafDariToken_(token);
  muWajib_(p);
  return rnmInti_(muCari_(idMasa), p.nama);
}
function rnmInti_(m, oleh) {
  var jad = muJadwalMasa_(m.id);
  if (!jad.length) throw new Error('Masa ujian ini belum ditetapkan, jadi belum ada nilai.');
  var mapel = ujtPetaMapel_(), bm = nilSiswaBm_(), pilih = muPilihNama_(m), ids = {};
  jad.forEach(function(j) { ids[String(j.idUjian)] = true; });
  // v1.161.0: nilai acuan = kejadian TERAKHIR (baris Hasil Ujian ditambahkan berurutan waktu)
  var terbaik = {};
  ujBaca_('HASIL').forEach(function(h) {
    var idU = String(h['ID Ujian']);
    if (!ids[idU] || (parseInt(h['Total'], 10) || 0) <= 0) return;
    var k = idU + '|' + String(h['ID Rombel']).trim() + '|' + normNama_(h['Nama Siswa']), persen = parseFloat(h['Persen']) || 0;
    terbaik[k] = { n: persen, tgl: absTgl_(h['Waktu']), tanda: h['Jenis'] === 'Susulan' ? 'S' : ((parseInt(h['Ronde'], 10) || 0) > 0 || /remedial/i.test(String(h['Jenis'])) ? 'R' : '') };
  });
  var manual = {};
  var tglM = {};
  try { manual = rnmManual_(m, jad, tglM); } catch (eM) { console.warn('rnmManual_: ' + eM); }
  // masa per unit: ujian yang sama dipakai unit lain -> siswa unit lain tidak ikut
  var winU = {};
  munSemua_().forEach(function(w) { if (w.masa !== m.id) winU[w.idUjian] = (winU[w.idUjian] || []).concat(w.unit); });
  var rombel = {};
  jad.forEach(function(j) {
    var mm = mapel[String(j.idMapel)] || {}, idR = String(mm.idRombel || '');
    if (!idR) return;
    var r = rombel[idR] || (rombel[idR] = { idRombel: idR, nama: mm.namaRombel || idR, mapel: [], siswa: {} });
    var lainU = !j.jadwalUnit ? winU[String(j.idUjian)] : null;
    var kol = { id: String(j.idUjian), mapel: mm.namaMapel || String(j.idMapel), tanggal: j.tanggal, tulis: j.mode === 'Kertas', kkm: j.kkm || m.kkm || 0 };
    r.mapel.push(kol);
    (bm[idR] || []).forEach(function(sw) {
      if (pilih && !pilih[normNama_(sw.nama)]) return;
      if (lainU && lainU.indexOf(munUnitSiswa_(idR, sw.nama)) >= 0) return;
      var s = r.siswa[normNama_(sw.nama)] || (r.siswa[normNama_(sw.nama)] = { nama: sw.nama, nisn: sw.nisn || '', nilai: {} });
      var kk = kol.id + '|' + idR + '|' + normNama_(sw.nama), t = terbaik[kk], u = manual[kk];
      if (u !== undefined && t && !naManualMenang_(tglM[kk], t.tgl)) u = undefined;
      s.nilai[kol.id] = u !== undefined ? { n: Math.round(u * 10) / 10, t: 'U' } : (t ? { n: Math.round(t.n * 10) / 10, t: t.tanda } : null);
    });
  });
  var hasil = Object.keys(rombel).map(function(k) {
    var r = rombel[k];
    r.mapel.sort(function(a, b) { return (a.tanggal + a.mapel).localeCompare(b.tanggal + b.mapel); });
    var siswa = Object.keys(r.siswa).map(function(x) { return r.siswa[x]; }).sort(function(a, b) { return a.nama.localeCompare(b.nama); });
    r.mapel.forEach(function(c) {
      var nil = siswa.map(function(s) { return s.nilai[c.id]; }).filter(function(v) { return v; }).map(function(v) { return v.n; });
      c.ikut = nil.length;
      c.tertinggi = nil.length ? Math.max.apply(null, nil) : null;
      c.terendah = nil.length ? Math.min.apply(null, nil) : null;
      c.rata = nil.length ? Math.round(nil.reduce(function(a, b) { return a + b; }, 0) / nil.length * 10) / 10 : null;
      c.dibawahKkm = c.kkm ? nil.filter(function(v) { return v < c.kkm; }).length : 0;
    });
    return { idRombel: r.idRombel, nama: r.nama, mapel: r.mapel, siswa: siswa };
  }).sort(function(a, b) { return a.nama.localeCompare(b.nama, 'id', { numeric: true }); });
  var kop = {};
  try { kop = kuKop_(); } catch (e) {}
  return { masa: { id: m.id, nama: m.nama, jenis: m.jenis, smt: m.smt, dari: m.dari, sampai: m.sampai, kkm: m.kkm },
    rombel: hasil, kop: kop, dibuat: absWaktu_(), oleh: oleh };
}

// v1.152.0: nilai UTS / UAS dari tab NILAI (upload format nilai / input Nilai & Rapor) untuk jadwal masa ini.
// {idUjian|idRombel TH.E-Course|normNama: nilai}. Pemetaan rombel+mapel SIM <-> TH.E-Course lewat nilPetaBm_, siswa lewat NISN / nama.
function rnmManual_(m, jad, tglOut) {
  var out = {}, jn = {};
  jad.forEach(function(j) { if (NIL.JENIS.indexOf(j.jenis) >= 0) (jn[String(j.idMapel)] = jn[String(j.idMapel)] || []).push(j); });
  if (!Object.keys(jn).length) return out;
  var per = nilPeriode_(), smt = Number(m.smt) || per.smt;
  if (smt !== per.smt) per = nilPeriode_({ tahun: per.tahun, semester: smt === 1 ? 'Ganjil' : 'Genap' });
  var peta = nilPetaBm_(), pasang = [];
  Object.keys(peta.kelas).forEach(function(key) {
    (peta.kelas[key] || []).forEach(function(b) { if (jn[String(b.idMapel)]) pasang.push({ key: key, idMapel: String(b.idMapel), idRombel: String(b.idRombel) }); });
  });
  if (!pasang.length) return out;
  var t = absBaca_(NIL.TAB_NILAI, NIL.HDR_NILAI), man = {};
  for (var i = 1; i < t.v.length; i++) {
    var x = t.v[i];
    if (sTeks_(absNilai_(t, x, 'TAHUN PELAJARAN')).trim() !== per.tahun || sTeks_(absNilai_(t, x, 'SEMESTER')).trim() !== per.semester) continue;
    var jen = sTeks_(absNilai_(t, x, 'JENIS ASESMEN')).trim();
    if (NIL.JENIS.indexOf(jen) < 0) continue;
    var n = Number(sTeks_(absNilai_(t, x, 'NILAI')).trim().replace(',', '.'));
    if (sTeks_(absNilai_(t, x, 'NILAI')).trim() === '' || isNaN(n)) continue;
    man[[sTeks_(absNilai_(t, x, 'ROMBEL')).trim(), sTeks_(absNilai_(t, x, 'MAPEL')).trim(), jen, sTeks_(absNilai_(t, x, 'WARGA BELAJAR')).trim()].join('|')] =
      { n: n, tgl: absTgl_(absNilai_(t, x, 'TANGGAL')) };
  }
  if (!Object.keys(man).length) return out;
  var wbR = {}, bm = nilSiswaBm_();
  keuWbSemua_().forEach(function(w) { (wbR[w.idRombel] = wbR[w.idRombel] || []).push(w); });
  pasang.forEach(function(p) {
    var idRS = p.key.split('|')[0], km = p.key.slice(idRS.length + 1);
    (bm[p.idRombel] || []).forEach(function(sw) {
      var w = nilCocokWb_(wbR[idRS] || [], sw.nisn, sw.nama);
      if (!w) return;
      jn[p.idMapel].forEach(function(j) {
        var v = man[idRS + '|' + km + '|' + j.jenis + '|' + w.id], ko = String(j.idUjian) + '|' + p.idRombel + '|' + normNama_(sw.nama);
        if (v !== undefined) { out[ko] = v.n; if (tglOut) tglOut[ko] = v.tgl; }
      });
    });
  });
  return out;
}
