// ============================================================================
// REKAP NILAI MASA UJIAN (v1.98.0) - semua jenis masa (UTS, UAS, UPK, Ujian lainnya, Tryout)
// Per rombel: tabel siswa x mapel berisi nilai ujian (nilai terbaik, persen 0-100) dari tab Hasil Ujian.
// Penanda: R = hasil remedial, S = susulan. Di bawah tiap mapel: tertinggi, terendah, rata-rata (tanpa peringkat).
// Jadwal ujian tulis (Kertas) tidak tercatat di Hasil Ujian; nilainya di menu Nilai & Rapor.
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
  // nilai terbaik per ujian x siswa
  var terbaik = {};
  ujBaca_('HASIL').forEach(function(h) {
    var idU = String(h['ID Ujian']);
    if (!ids[idU] || (parseInt(h['Total'], 10) || 0) <= 0) return;
    var k = idU + '|' + String(h['ID Rombel']).trim() + '|' + normNama_(h['Nama Siswa']), persen = parseFloat(h['Persen']) || 0;
    var x = terbaik[k];
    if (!x || persen > x.n) terbaik[k] = { n: persen, tanda: h['Jenis'] === 'Susulan' ? 'S' : ((parseInt(h['Ronde'], 10) || 0) > 0 || /remedial/i.test(String(h['Jenis'])) ? 'R' : '') };
  });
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
      var t = terbaik[kol.id + '|' + idR + '|' + normNama_(sw.nama)];
      s.nilai[kol.id] = t ? { n: Math.round(t.n * 10) / 10, t: t.tanda } : null;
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
