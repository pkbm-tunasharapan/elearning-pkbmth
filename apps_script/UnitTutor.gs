// ============================================================================
// v1.201.0: TUTOR MENANGANI SISWA MENURUT LABEL UNIT
// - Tutor memegang satu atau beberapa unit (mis. Sampiran + Karangjalak). Siswa Reguler maupun Flexi berlabel unit itu
//   menjadi tanggung jawabnya; layanan tidak memengaruhi. Siswa tanpa label = anggota unit utama.
// - Sumbernya tetap tab PENUGASAN ONLINE (rombel x mapel x unit). Layar "Unit per tutor" menulis banyak baris sekaligus.
// - Semua layar tutor yang memuat siswa disaring lewat utuSaring_: penilaian DAN daftar baca (siswa, nilai, kode akses,
//   ujian terkunci, buka sesi, absensi sesi, laporan kehadiran, belum dinilai, notifikasi). Admin & pimpinan tidak disaring.
// ============================================================================

// Kunci unit tutor pada satu kelas: penugasan online; bila bukan Tutor Online, unit di jadwal tatap mukanya.
// '' = semua siswa; '-' = tidak satu pun; null = tidak bertugas di kelas itu.
function utuKunci_(key, idTutor) {
  var k = pgoKunciTutor_(key, idTutor);
  if (k !== null) return k;
  var hari = absHariIni_(), unit = [], ada = false, semua = false;
  jadBacaPm_().data.forEach(function(x) {
    if (!x.aktif || x.idTutor !== idTutor || x.idRombel + '|' + x.kodeMapel !== key || (x.sampai && x.sampai < hari)) return;
    ada = true;
    if (!x.unit) semua = true; else unit = unit.concat(x.unit.split(','));
  });
  return !ada ? null : (semua ? '' : ubKunci_(unit));
}
// Saringan siswa untuk tutor di sebuah mapel e-learning (m: {idMapel, idRombel}): fungsi(nama) -> boolean. null = tanpa saringan.
function utuSaring_(p, m) {
  if (!p || p.peran !== 'Tutor' || !m) return null;
  try {
    var t = absTutorSaya_(p), key = pgoKelasBm_(m.idMapel);
    if (!t || !t.id || !key) return null;
    return pgoFnUnit_(utuKunci_(key, t.id), m.idRombel);
  } catch (e) { return null; }
}
// Saring larik; ambil(x) = nama siswa.
function utuPilih_(p, m, larik, ambil) {
  var f = utuSaring_(p, m);
  return f ? larik.filter(function(x) { return f(ambil ? ambil(x) : x); }) : larik;
}
function utuWajibSiswa_(p, m, nama) {
  var f = utuSaring_(p, m);
  if (f && !f(nama)) throw new Error('Siswa ini bukan di unit yang Anda pegang. Hubungi tutor unitnya atau admin.');
}
// Untuk daftar lintas mapel: fungsi(idMapel, nama) -> boleh. Mapel yang tidak dikenal tidak disaring.
function utuLintas_(p) {
  if (!p || p.peran !== 'Tutor') return function() { return true; };
  var mapel = {}, memo = {};
  mapelAktifSemua_().forEach(function(m) { mapel[m.idMapel] = m; });
  return function(idMapel, nama) {
    var id = String(idMapel);
    if (!(id in memo)) memo[id] = mapel[id] ? utuSaring_(p, mapel[id]) : null;
    return !memo[id] || memo[id](nama);
  };
}
// Untuk daftar per rombel Data Induk: fungsi(idRombel, idWb, kodeMapel?) -> boleh. Tanpa kodeMapel: cukup salah satu kelasnya.
function utuRombel_(p, kelas) {
  var t = p && absPeran_(p).tutor ? absTutorSaya_(p) : null;
  if (!t || !t.id) return function() { return true; };
  var per = {};
  kelas.forEach(function(k) { (per[k.idRombel] = per[k.idRombel] || []).push({ m: k.kodeMapel, k: utuKunci_(k.idRombel + '|' + k.kodeMapel, t.id) }); });
  return function(idRombel, idWb, kodeMapel) {
    return (per[idRombel] || []).some(function(x) {
      return (!kodeMapel || x.m === kodeMapel) && (!x.k || ubDalam_(x.k, ubUnitEf_(idWb)));
    });
  };
}

// ---------- pengaturan "Unit per tutor" ----------
// d: {idTutor, unit: [id], ambilAlih: bool, pengganti: idTutor atau ''}
// Berlaku untuk semua kelas (rombel x mapel) yang sekarang dipegang tutor itu, di unit mana pun.
// - unit dicentang: tutor ini memegangnya. Bila unit itu sudah dipegang tutor lain, dibiarkan kecuali ambilAlih.
// - unit tidak dicentang: dilepas ke pengganti; tanpa pengganti -> kembali ke tutor bawaan kelas, atau belum ada tutor.
// Hasil: {baris: [{idRombel, kodeMapel, unit, idTutor}] untuk pgoTulis_, ubah, tetapLain, kosong, kelas}
function utuRencana_(d, peta, unitAktif, kelas, jumlah) {
  var T = d.idTutor, S = {}, out = { baris: [], ubah: [], tetapLain: [], kosong: [], kelas: 0 };
  d.unit.forEach(function(u) { S[u] = true; });
  kelas.forEach(function(k) {
    var o = peta[k.idRombel + '|' + k.kodeMapel];
    if (!o || (o.semua !== T && !Object.keys(o.unit).some(function(u) { return o.unit[u] === T; }))) return;
    out.kelas++;
    var siswa = jumlah[k.idRombel] || {}, bawaan = o.semua === T ? '' : o.semua, baru = {}, beda = false;
    unitAktif.forEach(function(u) {
      var lama = o.unit[u] || o.semua || '', jadi = lama, info = { idRombel: k.idRombel, kodeMapel: k.kodeMapel, namaRombel: k.namaRombel, namaMapel: k.namaMapel, unit: u, lama: lama, siswa: siswa[u] || 0 };
      if (S[u]) {
        if (lama && lama !== T && !d.ambilAlih) { if (info.siswa) out.tetapLain.push(info); }
        else jadi = T;
      } else if (lama === T) jadi = d.pengganti || bawaan;
      baru[u] = jadi;
      info.baru = jadi;
      if (jadi !== lama) { beda = true; out.ubah.push(info); }
      if (!jadi && info.siswa) out.kosong.push(info);
    });
    if (!beda) return;
    var tulis = function(u, t) { out.baris.push({ idRombel: k.idRombel, kodeMapel: k.kodeMapel, unit: u, idTutor: t }); };
    if (o.semua === T) tulis('', '');   // bawaan dilepas: tiap unit ditulis tersendiri
    unitAktif.forEach(function(u) {
      var ingin = baru[u] === bawaan ? '' : baru[u];   // sama dengan bawaan: baris unit tidak diperlukan
      if (ingin !== (o.unit[u] || '')) tulis(u, ingin);
    });
  });
  return out;
}
// Jumlah siswa aktif: idRombel -> {idUnit: jumlah}. Siswa tanpa label = unit utama.
function utuJumlah_() {
  var lab = ubPetaSiswa_(), out = {};
  keuWbSemua_().forEach(function(w) {
    if (!w.aktif || !w.idRombel) return;
    var u = ubUnitEf_(w.id, lab), o = out[w.idRombel] = out[w.idRombel] || {};
    o[u] = (o[u] || 0) + 1;
  });
  return out;
}
function utuSiapkan_(token, d) {
  var p = pgoWajib_(token), pt = absPetaTutor_(), unit = ubUnit_().filter(function(u) { return u.aktif; }), nmU = {}, jumlah = utuJumlah_();
  unit.forEach(function(u) { nmU[u.id] = u.nama; });
  d = { idTutor: String(d && d.idTutor || '').trim(), pengganti: String(d && d.pengganti || '').trim(), ambilAlih: !!(d && d.ambilAlih === true),
    unit: (d && Array.isArray(d.unit) ? d.unit : []).map(function(u) { return String(u).trim(); }).filter(function(u, i, a) { return u && a.indexOf(u) === i; }) };
  if (!pt[d.idTutor] || !pt[d.idTutor].aktif) throw new Error('Tutor tidak ditemukan atau nonaktif.');
  if (d.pengganti && (!pt[d.pengganti] || !pt[d.pengganti].aktif)) throw new Error('Tutor pengganti tidak ditemukan atau nonaktif.');
  if (d.pengganti === d.idTutor) throw new Error('Tutor pengganti harus tutor lain.');
  if (!d.unit.length) throw new Error('Pilih minimal satu unit. Untuk melepas semua kelas tutor ini, ganti tutornya di daftar kelas.');
  d.unit.forEach(function(u) { if (!nmU[u]) throw new Error('Unit tidak dikenal atau nonaktif.'); });
  var r = utuRencana_(d, pgoPeta_(), unit.map(function(u) { return u.id; }), pgoPasangan_(), jumlah);
  var nm = function(id) { return id ? (pt[id] ? pt[id].nama : id) : ''; };
  var tampil = function(x) { return { kelas: x.namaMapel + ' · ' + x.namaRombel, unit: nmU[x.unit], lama: nm(x.lama), baru: nm(x.baru), siswa: x.siswa }; };
  return { p: p, d: d, r: r, nama: nm(d.idTutor), unitTeks: d.unit.map(function(u) { return nmU[u]; }).join(', '),
    lihat: { nama: nm(d.idTutor), kelas: r.kelas, sidik: sha256_(JSON.stringify(r.baris)).slice(0, 16), ubah: r.ubah.map(tampil), tetapLain: r.tetapLain.map(tampil), kosong: r.kosong.map(tampil) } };
}
function waStafPengampuUnitPratinjau(token, d) { return utuSiapkan_(token, d).lihat; }
// sidik: dari pratinjau; bila penugasan sudah berubah sejak itu, minta periksa ulang.
function waStafPengampuUnitTerapkan(token, d, sidik) {
  var s = utuSiapkan_(token, d);
  if (s.lihat.sidik !== String(sidik || '')) throw new Error('Penugasan sudah berubah sejak pratinjau. Periksa ulang lalu simpan.');
  if (!s.r.baris.length) return { sukses: true, diubah: 0, tanpaAkun: [] };
  var h = waStafPengampuSimpan(token, s.r.baris);
  catat_(s.p.peran, '-', s.p.nama, 'Atur unit tutor', s.nama + ': ' + s.unitTeks + ' (' + s.r.ubah.length + ' penugasan)', 'OK');
  return h;
}
