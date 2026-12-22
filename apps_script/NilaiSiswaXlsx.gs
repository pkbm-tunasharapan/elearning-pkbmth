// ============================================================================
// FORMAT NILAI PER SISWA (v1.150.0): 1 siswa x banyak mapel
// ----------------------------------------------------------------------------
// Pelengkap format per mapel (NilaiXlsx.gs, DiskusiTemplat.gs): bukan "1 mapel banyak siswa",
// tetapi "1 siswa banyak mapel". Dua file terpisah:
//  1. NILAI UJIAN per siswa: baris = mapel siswa itu yang boleh dinilai pengunduh,
//     kolom = NILAI UTS | KET. UTS | NILAI UAS | KET. UAS | NILAI UJIAN LAINNYA | KET. LAINNYA.
//     Unggah = pratinjau -> terapkan lewat nilInputInti_ per (mapel x jenis), jalur yang sama dengan input tutor.
//     Koordinator Unit: siswa unitnya saja; nilai dikirim ke tutor pengampu (tab NILAI UNIT, status Menunggu),
//     satu batch per (mapel x jenis) dengan satu foto bukti dan catatan yang sama.
//  2. NILAI DISKUSI per siswa: baris = mapel e-learning siswa itu, kolom = gabungan "Sesi N · Smt S" semua mapel
//     (sel mapel yang tidak punya diskusi pada sesi itu dikunci, berisi "–"). Hanya tutor pengampu / pimpinan
//     (aturan ndBolehNilai_ yang sama dengan templat per mapel).
// Pengaman sama dengan format per mapel: kode format ber-HMAC, lembar terkunci kecuali sel kuning, periode harus
// semester berjalan, siswa & mapel diperiksa ulang saat unggah, dan yang disimpan persis isi pratinjau (cache 20 menit).
// ============================================================================
var NXS = {
  VERSI: 'NILAISv1',
  VERSI_DIS: 'DSISv1',
  WARNA: 'FF0F766E',
  KOSONG: '–'
};

function nxsAman_(s) { return String(s || '').replace(/[^A-Za-z0-9]+/g, '_').replace(/^_+|_+$/g, ''); }
function nxsUrutMapel_(a, b) { return String(a.namaMapel).localeCompare(String(b.namaMapel), 'id', { numeric: true }); }
// Baca lembar pertama .xlsx (base64) -> array baris.
function nxsBacaXlsx_(b64) {
  var bytes = Utilities.base64Decode(String(b64 || ''));
  if (!bytes.length) throw new Error('File kosong.');
  if (bytes.length > NXL.MAKS_BYTE) throw new Error('File terlalu besar (maksimal 4 MB).');
  var isi;
  try { isi = Utilities.unzip(Utilities.newBlob(bytes, 'application/zip', 'nilai.zip')); }
  catch (e) { throw new Error('File bukan .xlsx yang valid. Pakai format yang diunduh dari aplikasi, simpan sebagai .xlsx.'); }
  var peta = {};
  isi.forEach(function(b) { peta[b.getName()] = b; });
  var namaSheet = peta['xl/worksheets/sheet1.xml'] ? 'xl/worksheets/sheet1.xml' : Object.keys(peta).filter(function(n) { return /^xl\/worksheets\/[^\/]+\.xml$/.test(n); }).sort()[0];
  if (!namaSheet) throw new Error('Lembar kerja tidak ditemukan di file.');
  var ss = peta['xl/sharedStrings.xml'] ? dpkSharedStrings_(peta['xl/sharedStrings.xml'].getDataAsString('UTF-8')) : [];
  return dpkBacaSheet_(peta[namaSheet].getDataAsString('UTF-8'), ss);
}
function nxsTeks_(x) { return String(x === undefined || x === null ? '' : x).trim(); }
// Cache pratinjau dipotong per 90.000 karakter (batas CacheService 100 KB per kunci; pratinjau rombel bisa ribuan nilai).
function nxsCachePut_(kunci, obj, detik) {
  var t = JSON.stringify(obj), c = CacheService.getScriptCache(), n = Math.max(1, Math.ceil(t.length / 90000)), isi = {};
  for (var i = 0; i < n; i++) isi[kunci + '#' + i] = t.slice(i * 90000, (i + 1) * 90000);
  isi[kunci] = String(n);
  c.putAll(isi, detik);
}
function nxsCacheGet_(kunci) {
  var c = CacheService.getScriptCache(), n = Number(c.get(kunci) || 0);
  if (!n) return null;
  var ks = [];
  for (var i = 0; i < n; i++) ks.push(kunci + '#' + i);
  var v = c.getAll(ks), t = '';
  for (var j = 0; j < n; j++) { if (v[ks[j]] === undefined || v[ks[j]] === null) return null; t += v[ks[j]]; }
  return t;
}
function nxsCacheHapus_(kunci) { try { CacheService.getScriptCache().remove(kunci); } catch (e) {} }
// Nilai label di kolom sesudah label (mis. "Kode format") pada 12 baris pertama.
function nxsLabel_(baris, label) {
  for (var i = 0; i < Math.min(baris.length, 12); i++) {
    var r = baris[i] || [];
    for (var j = 0; j < r.length - 1; j++) if (nxsTeks_(r[j]).toUpperCase() === label) return nxsTeks_(r[j + 1]);
  }
  return '';
}

// =========================== 1. NILAI UJIAN PER SISWA ===========================
// Kelas (rombel x mapel) di rombel ini yang boleh dinilai staf ini.
function nxsKelasRombel_(p, idRombel) {
  idRombel = String(idRombel || '').trim();
  if (!idRombel) throw new Error('Pilih rombel.');
  var ku = typeof nuKoord_ === 'function' && nuKoord_(p);
  if (!ku && !nilPeran_(p).input) throw new Error('Peran Anda tidak dapat menginput nilai.');
  var kelas = (ku ? nuKelasKu_(p) : nilKelasBoleh_(p)).filter(function(k) { return String(k.idRombel) === idRombel; });
  if (!kelas.length) throw new Error(ku ? 'Rombel ini tidak punya siswa di unit Anda.' : 'Tidak ada mapel di rombel ini yang dapat Anda nilai.');
  kelas.sort(nxsUrutMapel_);
  return { ku: ku, kelas: kelas };
}
// Mapel siswa ini: [{kelas, w}] (siswa harus ada di daftar siswa yang boleh dinilai untuk kelas itu).
function nxsMapelSiswa_(p, kr, idWb) {
  var out = [];
  kr.kelas.forEach(function(k) {
    var w = nxlWb_(p, k).filter(function(x) { return x.id === String(idWb); })[0];
    if (w) out.push({ kelas: k, w: w });
  });
  return out;
}
// v1.151.1: { 'kodeMapel|jenis': {nilai, ket} } unggahan Koordinator Unit yang masih menunggu (bukan nilai tercatat).
function nxsNilaiSiswa_(p, ku, per, idRombel, idWb) {
  var out = {};
  if (ku) {
    try {
      var akhir = {};
      nuSemua_(per).data.forEach(function(o) {
        if (o.ROMBEL !== idRombel || o['WARGA BELAJAR'] !== idWb || o.STATUS === 'Diganti') return;
        var k = o.MAPEL + '|' + o.JENIS, l = akhir[k];
        if (!l || o.WAKTU >= l.WAKTU) akhir[k] = o;
      });
      Object.keys(akhir).forEach(function(k) { if (akhir[k].STATUS === 'Menunggu') out[k] = { nilai: akhir[k].NILAI, ket: akhir[k].KETERANGAN }; });
    } catch (e) {}
  }
  return out;
}
// { 'kodeMapel|jenis': {nilai, ket, sumber} } nilai tercatat satu siswa (lihat nxlTercatat_).
function nxsTercatat_(per, idRombel, mp) {
  var ctx = nxlCtx_(per, idRombel), out = {};
  mp.forEach(function(m) {
    NXL.JENIS.forEach(function(j) { var t = nxlTercatat_(ctx, m.kelas, j, [m.w])[m.w.id]; if (t) out[m.kelas.kodeMapel + '|' + j] = t; });
  });
  return out;
}
function nxsKode_(idRombel, idWb, per) {
  var bagian = [NXS.VERSI, idRombel, idWb, per.tahun, per.semester];
  return bagian.join('|') + '|' + nxlTandaTangan_(bagian);
}

// Daftar siswa rombel yang punya minimal satu mapel yang boleh dinilai. d: {idRombel}
function waStafNilaiSiswaDaftar(token, d) {
  var p = stafDariToken_(token);
  nxlPakaiUnit_(p, d);   // v1.164.0
  d = d || {};
  var kr = nxsKelasRombel_(p, d.idRombel), siswa = {}, urut = [];
  kr.kelas.forEach(function(k) {
    nxlWb_(p, k).forEach(function(w) {
      if (!siswa[w.id]) { siswa[w.id] = { id: w.id, nama: w.nama, nisn: w.nisn, mapel: 0 }; urut.push(siswa[w.id]); }
      siswa[w.id].mapel++;
    });
  });
  urut.sort(function(a, b) { return a.nama.localeCompare(b.nama); });
  return { siswa: urut, rombel: kr.kelas[0].namaRombel, mapel: kr.kelas.length, ku: kr.ku };
}

// Unduh format nilai ujian satu siswa. d: {idRombel, idWb}
function waStafNilaiSiswaFormat(token, d) {
  var p = stafDariToken_(token);
  nxlPakaiUnit_(p, d);   // v1.164.0
  d = d || {};
  var kr = nxsKelasRombel_(p, d.idRombel), idWb = String(d.idWb || '').trim(), per = nilPeriode_();
  var mp = nxsMapelSiswa_(p, kr, idWb);
  if (!mp.length) throw new Error(kr.ku ? 'Siswa ini bukan siswa aktif unit Anda di rombel ini.' : 'Siswa ini tidak punya mapel yang dapat Anda nilai di rombel ini.');
  var w = mp[0].w, k0 = mp[0].kelas, ada = nxsNilaiSiswa_(p, kr.ku, per, k0.idRombel, idWb), tc = nxsTercatat_(per, k0.idRombel, mp);
  var sel = function(n) { n = String(n || '').trim(); return n !== '' && !isNaN(Number(n)) ? { v: Number(n), n: true, s: 7 } : { v: '', s: 7 }; };
  var lebar = 10, kosong = function(n) { var a = []; for (var i = 0; i < n; i++) a.push({ v: '', s: 1 }); return a; };
  var baris = [
    [{ v: 'FORMAT NILAI UJIAN PER SISWA — UTS · UAS · Ujian Lainnya' + (kr.ku ? ' · KOORDINATOR UNIT ' + nuUnitKu_(p).nama.toUpperCase() : nxlLabelUnit_()), s: 1 }].concat(kosong(lebar - 1)),
    [{ v: 'Nama siswa', s: 2 }, { v: w.nama }, null, { v: 'Rombel', s: 2 }, { v: k0.namaRombel }],
    [{ v: 'Periode', s: 2 }, { v: 'Semester ' + per.semester + ' ' + per.tahun }, null, { v: 'NISN / ID WB', s: 2 }, { v: (w.nisn ? w.nisn + ' / ' : '') + w.id }],
    [{ v: 'Kode format', s: 2 }, { v: nxsKode_(k0.idRombel, idWb, per) }],
    [{ v: 'Isi kolom NILAI (0–100, kuning) yang masih kosong atau di bawah KKM. Nilai yang sudah tercatat dan mencapai KKM (termasuk hasil ujian TH.E-Course / masa ujian) terkunci dan tetap dipakai. Jangan ubah KODE MAPEL, baris 1–8, atau nama lembar.', s: 6 }],
    [{ v: kr.ku ? 'Nilai dari Koordinator Unit BELUM sah sampai dikonfirmasi tutor pengampu. Saat mengunggah, lampirkan foto bukti.'
      : 'Perhatikan kolomnya: UTS, UAS, dan Ujian Lainnya punya kolom sendiri. Pratinjau menampilkan setiap perubahan sebelum disimpan.', s: 6 }],
    [],
    [{ v: 'NO', s: 3 }, { v: 'KODE MAPEL', s: 3 }, { v: 'MATA PELAJARAN', s: 3 }, { v: 'NILAI UTS', s: 3 }, { v: 'KET. UTS', s: 3 },
      { v: 'NILAI UAS', s: 3 }, { v: 'KET. UAS', s: 3 }, { v: 'NILAI UJIAN LAINNYA', s: 3 }, { v: 'KET. LAINNYA', s: 3 }, { v: 'TUTOR', s: 3 }]
  ];
  mp.forEach(function(m, i) {
    var row = [{ v: i + 1, n: true, s: 4 }, { v: m.kelas.kodeMapel, s: 4 }, { v: m.kelas.namaMapel, s: 4 }];
    NXL.JENIS.forEach(function(j) {
      var t0 = tc[m.kelas.kodeMapel + '|' + j], t = t0 && t0.kunci ? t0 : null, a = ada[m.kelas.kodeMapel + '|' + j] || t0 || {};
      if (t) { var ok = !isNaN(Number(t.nilai)); row.push({ v: ok ? Number(t.nilai) : t.nilai, n: ok, s: 4 }, { v: t.ket || (t.sumber === 'online' ? 'Ujian TH.E-Course' : ''), s: 4 }); return; }
      row.push(sel(a.nilai), { v: a.ket || '', s: 5 });
    });
    row.push({ v: m.kelas.namaTutor || '', s: 4 });
    baris.push(row);
  });
  var nama = 'Nilai_Ujian_Siswa_' + nxsAman_(w.nama) + '_' + nxsAman_(k0.namaRombel) + '_' + per.semester + '_' + per.tahun.replace('/', '-') + '.xlsx';
  var blob = nxlZip_('NILAI PER SISWA', nxlSheetXml_(baris, [5, 14, 30, 12, 20, 12, 20, 14, 20, 24], ['A1:J1']), nxlStylesXml_(NXS.WARNA), nama);
  try { catat_(p.peran, k0.idRombel, p.nama, 'Unduh format nilai per siswa', w.nama + ' (' + mp.length + ' mapel)', 'OK'); } catch (e) {}
  return { nama: nama, b64: Utilities.base64Encode(blob.getBytes()), mapel: mp.length, siswa: w.nama, ku: kr.ku };
}

// Unggah -> pratinjau. d: {idRombel, idWb, b64}
function waStafNilaiSiswaPratinjau(token, d) {
  var p = stafDariToken_(token);
  d = d || {};
  var kr = nxsKelasRombel_(p, d.idRombel), idWb = String(d.idWb || '').trim(), per = nilPeriode_();
  var baris = nxsBacaXlsx_(d.b64);
  // 1) kode format
  var kode = nxsLabel_(baris, 'KODE FORMAT');
  if (!kode) throw new Error('Kode format tidak ditemukan. Pakai format per siswa yang diunduh dari aplikasi.');
  var b = kode.split('|');
  if (b[0] === NXL.VERSI) throw new Error('File ini format nilai PER MAPEL. Unggah lewat tombol unggah di mapelnya, bukan di menu per siswa.');
  if (b.length !== 6 || b[0] !== NXS.VERSI || nxlTandaTangan_(b.slice(0, 5)) !== b[5]) throw new Error('Kode format di file ini tidak sah atau sudah diubah. Unduh ulang format dari aplikasi.');
  if (b[1] !== kr.kelas[0].idRombel) throw new Error('File ini untuk rombel lain. Tidak ada nilai yang disimpan.');
  if (idWb && b[2] !== idWb) throw new Error('File ini untuk siswa lain (bukan siswa yang Anda pilih). Tidak ada nilai yang disimpan.');
  idWb = b[2];
  if (b[3] !== per.tahun || b[4] !== per.semester) throw new Error('File ini untuk Semester ' + b[4] + ' ' + b[3] + ', bukan semester berjalan (' + per.semester + ' ' + per.tahun + '). Unduh format terbaru.');
  var mp = nxsMapelSiswa_(p, kr, idWb);
  if (!mp.length) throw new Error(kr.ku ? 'Siswa ini bukan siswa aktif unit Anda di rombel ini.' : 'Siswa ini tidak punya mapel yang dapat Anda nilai di rombel ini.');
  var w = mp[0].w, petaMapel = {};
  mp.forEach(function(m) { petaMapel[m.kelas.kodeMapel] = m.kelas; });
  // 2) tabel
  var hdr = -1, kol = {};
  for (var h = 0; h < Math.min(baris.length, 20); h++) {
    var rr = (baris[h] || []).map(function(x) { return nxsTeks_(x).toUpperCase(); });
    if (rr.indexOf('KODE MAPEL') >= 0) {
      hdr = h;
      kol = { mapel: rr.indexOf('KODE MAPEL'), UTS: rr.indexOf('NILAI UTS'), UAS: rr.indexOf('NILAI UAS'), Lainnya: rr.indexOf('NILAI UJIAN LAINNYA'),
        kUTS: rr.indexOf('KET. UTS'), kUAS: rr.indexOf('KET. UAS'), kLainnya: rr.indexOf('KET. LAINNYA') };
      break;
    }
  }
  if (hdr < 0 || kol.UTS < 0 || kol.UAS < 0 || kol.Lainnya < 0) throw new Error('Tabel nilai (kolom KODE MAPEL, NILAI UTS, NILAI UAS, NILAI UJIAN LAINNYA) tidak ditemukan di file.');
  var ada = nxsNilaiSiswa_(p, kr.ku, per, kr.kelas[0].idRombel, idWb), tc = nxsTercatat_(per, kr.kelas[0].idRombel, mp), at = nilAturan_(), dis = nilDisBaca_(per), hadir = {};
  var grup = {}, urutGrup = [], ubah = [], sama = 0, kosong = 0, ditolak = [], dilihat = {}, tetap = 0;
  for (var x = hdr + 1; x < baris.length; x++) {
    var row = baris[x] || [], km = nxsTeks_(row[kol.mapel]);
    if (!km) continue;
    var kelas = petaMapel[km];
    if (!kelas) { ditolak.push('Baris ' + (x + 1) + ': mapel ' + km + ' bukan mapel siswa ini yang dapat Anda nilai'); continue; }
    if (dilihat[km]) { ditolak.push('Baris ' + (x + 1) + ': ' + kelas.namaMapel + ' muncul dua kali'); continue; }
    dilihat[km] = true;
    NXL.JENIS.forEach(function(jenis) {
      var sel = row[kol[jenis]], s = nxsTeks_(sel).replace(',', '.'), lb = jenis === 'Lainnya' ? 'Ujian Lainnya' : jenis, t = tc[km + '|' + jenis];
      if (t && t.kunci) {   // v1.151.1: nilai tercatat >= KKM tidak diubah lewat format
        if (s === '' || Number(s) === Number(t.nilai)) tetap++;
        else ditolak.push(kelas.namaMapel + ' (' + lb + '): sudah tercatat ' + t.nilai + ' (' + nxlSumber_(t) + ', mencapai KKM), tidak diubah');
        return;
      }
      if (s === '') { kosong++; return; }
      var n = Number(s);
      if (isNaN(n) || n < 0 || n > 100) { ditolak.push(kelas.namaMapel + ' (' + lb + '): "' + sel + '" tidak sah (harus 0–100)'); return; }
      var sembunyi = '';
      if (jenis !== 'Lainnya' && at.blokir) {
        var key = kelas.idRombel + '|' + kelas.kodeMapel;
        if (!hadir[key]) hadir[key] = nilHadirKelas_(per, key);
        var gh = hadir[key].gabung(idWb);
        if (gh.total && gh.persen < at.syaratHadir && !nilDisCari_(dis, idWb, kelas.idRombel, kelas.kodeMapel, jenis)) sembunyi = ' (kehadiran ' + gh.persen + '%: disimpan, tidak ditampilkan ke siswa)';
      }
      var a = ada[km + '|' + jenis] || t || {}, nb = String(nilBulat_(n)), lama = a.nilai || '', kk = kol['k' + jenis], ket = kk >= 0 ? nxsTeks_(row[kk]).slice(0, 200) : '';
      if (lama !== '' && Number(lama) === Number(nb) && (a.ket || '') === ket) { sama++; return; }
      var gk = km + '|' + jenis;
      if (!grup[gk]) { grup[gk] = { idRombel: kelas.idRombel, kodeMapel: km, namaMapel: kelas.namaMapel, jenis: jenis, ubah: [] }; urutGrup.push(grup[gk]); }
      grup[gk].ubah.push({ idWb: idWb, nama: w.nama, lama: lama, baru: nb, ket: ket });
      ubah.push({ mapel: kelas.namaMapel, jenis: jenis, label: lb, nama: kelas.namaMapel + ' · ' + lb + sembunyi, lama: lama, baru: nb, ket: ket, disembunyikan: !!sembunyi });
    });
  }
  var kunci = Utilities.getUuid().replace(/-/g, '');
  nxsCachePut_('nxs_' + kunci, { oleh: p.id, ku: kr.ku, idRombel: kr.kelas[0].idRombel, idWb: idWb, nama: w.nama, tahun: per.tahun, semester: per.semester, grup: urutGrup }, NXL.CACHE_DETIK);
  return { ku: kr.ku, kunci: kunci, siswa: w.nama, rombel: kr.kelas[0].namaRombel, periode: 'Semester ' + per.semester + ' ' + per.tahun,
    ubah: ubah, timpa: ubah.filter(function(u) { return u.lama !== ''; }).length, sama: sama + tetap, tercatat: tetap, kosong: kosong, ditolak: ditolak, mapel: urutGrup.length };
}
function nxsAmbil_(p, kunci) {
  var mentah = nxsCacheGet_('nxs_' + String(kunci || ''));
  if (!mentah) throw new Error('Pratinjau sudah kedaluwarsa (lebih dari 20 menit). Unggah ulang file nilainya.');
  var d = JSON.parse(mentah);
  if (d.oleh !== p.id) throw new Error('Pratinjau ini dibuat oleh akun lain.');
  var per = nilPeriode_();
  if (d.tahun !== per.tahun || d.semester !== per.semester) throw new Error('Semester berjalan sudah berganti. Unggah ulang file nilainya.');
  return d;
}
// Terapkan (tutor / Admin / KS): satu nilInputInti_ per (mapel x jenis).
function waStafNilaiSiswaTerapkan(token, kunci) { return nxsTerapkan_(stafDariToken_(token), kunci); }
// v1.151.0: dipakai juga leger rombel (grup = per mapel x jenis).
function nxsTerapkan_(p, kunci) {
  var d = nxsAmbil_(p, kunci);
  if (d.ku) throw new Error('Nilai Koordinator Unit dikirim ke tutor pengampu untuk dikonfirmasi (menu Nilai Unit).');
  var tersimpan = 0, ditolak = [], jejak = 0, ctx = nxlCtx_(nilPeriode_(), d.idRombel);
  d.grup.forEach(function(g) {
    try {
      var sk = nxlSaringKosong_(ctx.per, g, ctx);   // v1.151.1: yang sudah tercatat tidak ditimpa
      sk.lewat.forEach(function(t) { ditolak.push(g.namaMapel + ' ' + g.jenis + ': ' + t); });
      if (!sk.ubah.length) return;
      var h = nilInputInti_(p, { idRombel: g.idRombel, kodeMapel: g.kodeMapel, jenis: g.jenis, nilai: sk.ubah.map(function(u) { return { idWb: u.idWb, nilai: u.baru, ket: u.ket }; }) });
      tersimpan += h.tersimpan || 0;
      (h.ditolak || []).forEach(function(t) { ditolak.push(g.namaMapel + ' ' + g.jenis + ': ' + t); });
    } catch (e) {
      ditolak.push(g.namaMapel + ' ' + g.jenis + ': ' + (e && e.message ? e.message : e));
      // v1.166.1: jejak lengkap (sekali per unggahan) agar galat Google seperti "tidak memiliki izin" bisa dilacak
      if (!jejak) { jejak = 1; try { pmlCatatGalat_('server', 'nxsTerapkan_', g.namaMapel + ' ' + g.jenis + ': ' + (e && e.message ? e.message : e), e && e.stack, '', p.nama); } catch (eL) {} }
    }
  });
  nxsCacheHapus_('nxs_' + String(kunci));
  try { catat_(p.peran, d.idRombel, p.nama, 'Unggah nilai ' + (d.leger ? 'leger rombel' : 'per siswa') + ' (xlsx)', d.nama + ': ' + tersimpan + ' nilai, ' + d.grup.length + ' mapel/jenis', 'OK'); } catch (e2) {}
  return { sukses: true, tersimpan: tersimpan, ditolak: ditolak };
}

// --- pintu Koordinator Unit (fitur Nilai Unit) ---
function nxsWajibKoord_(token) {
  var p = stafDariToken_(token);
  if (!nuKoord_(p)) throw new Error('Menu ini hanya untuk Koordinator Unit. Tutor memakai menu Nilai & Rapor.');
  return p;
}
function waStafNilaiUnitSiswaDaftar(token, d) { nxsWajibKoord_(token); return waStafNilaiSiswaDaftar(token, d); }
function waStafNilaiUnitSiswaFormat(token, d) { nxsWajibKoord_(token); return waStafNilaiSiswaFormat(token, d); }
function waStafNilaiUnitSiswaPratinjau(token, d) { nxsWajibKoord_(token); return waStafNilaiSiswaPratinjau(token, d); }
// Kirim ke tutor pengampu: satu batch per (mapel x jenis), satu foto bukti untuk semua. e: {bukti, catatan}
function waStafNilaiUnitSiswaKirim(token, kunci, e) { return nxsKirim_(nxsWajibKoord_(token), kunci, e); }
function nxsKirim_(p, kunci, e) {
  var d = nxsAmbil_(p, kunci);
  if (!d.ku) throw new Error('Pratinjau ini dibuat oleh akun lain.');
  e = e || {};
  if (!d.grup.length) return { sukses: true, terkirim: 0 };
  var catatan = String(e.catatan || '').replace(/\s+/g, ' ').trim().slice(0, 300);
  if (catatan.length < 5) throw new Error('Tulis catatan singkat (mis. bentuk tugas nyata yang dinilai).');
  var bukti = nuSimpanBukti_(e.bukti, 'NU-siswa_' + d.nama + '_' + Utilities.formatDate(new Date(), 'Asia/Jakarta', 'yyMMddHHmm') + '.jpg');
  var n = 0, batch = [], gagal = [], ctx = nxlCtx_(nilPeriode_(), d.idRombel);
  d.grup.forEach(function(g) {
    try {
      var sk = nxlSaringKosong_(ctx.per, g, ctx);   // v1.151.1: yang sudah tercatat tidak dikirim
      sk.lewat.forEach(function(t) { gagal.push(g.namaMapel + ' ' + g.jenis + ': ' + t); });
      if (!sk.ubah.length) return;
      var h = nuKirimInti_(p, { idRombel: g.idRombel, kodeMapel: g.kodeMapel, jenis: g.jenis, ubah: sk.ubah }, catatan, bukti);
      n += h.terkirim;
      if (h.batch) batch.push(h.batch);
    } catch (e1) { gagal.push(g.namaMapel + ' ' + g.jenis + ': ' + (e1 && e1.message ? e1.message : e1)); }
  });
  nxsCacheHapus_('nxs_' + String(kunci));
  return { sukses: true, terkirim: n, batch: batch, ditolak: gagal,
    pesan: n + ' nilai ' + d.nama + ' terkirim (' + batch.length + ' mapel/jenis). Nilai sah setelah dikonfirmasi tutor pengampu.' + (gagal.length ? ' Gagal: ' + gagal.join('; ') : '') };
}

// =========================== 2. NILAI DISKUSI PER SISWA ===========================
// Mapel e-learning rombel ini yang boleh dinilai: [{m, siswa: {k: {nama,k,nisn}}}]
function dtsMapelRombel_(p, idRombel) {
  idRombel = String(idRombel || '').trim();
  if (!idRombel) throw new Error('Pilih rombel.');
  var mapel = dtKelasBoleh_(p).filter(function(m) { return String(m.idRombel) === idRombel; });
  if (!mapel.length) throw new Error('Tidak ada mapel di rombel ini yang dapat Anda nilai.');
  mapel.sort(nxsUrutMapel_);
  return mapel.map(function(m) {
    var s = {};
    dtSiswa_({ p: p, m: m }).forEach(function(x) { s[x.k] = x; });
    return { m: m, siswa: s };
  });
}
function waStafDiskusiSiswaDaftar(token, idRombel) {
  var p = stafDariToken_(token), mr = dtsMapelRombel_(p, idRombel), siswa = {}, urut = [];
  mr.forEach(function(x) {
    Object.keys(x.siswa).forEach(function(k) {
      if (!siswa[k]) { siswa[k] = { k: k, nama: x.siswa[k].nama, nisn: x.siswa[k].nisn, mapel: 0 }; urut.push(siswa[k]); }
      siswa[k].mapel++;
    });
  });
  urut.sort(function(a, b) { return a.nama.localeCompare(b.nama); });
  return { siswa: urut, rombel: mr[0].m.namaRombel, mapel: mr.length };
}
// Kolom sesi gabungan + baris per mapel. Hanya mapel yang siswanya ada dan punya diskusi berjalan/lewat.
function dtsSusun_(p, idRombel, k) {
  var mr = dtsMapelRombel_(p, idRombel), baris = [], label = {}, tahun = '', s = null, lewat = [];
  mr.forEach(function(x) {
    if (!x.siswa[k]) return;
    s = s || x.siswa[k];
    var it = dtItem_(x.m.idMapel);
    if (!it.item.length) { lewat.push(x.m.namaMapel); return; }
    tahun = tahun || it.tahun;
    var peta = {};
    it.item.forEach(function(i) { peta[i.label] = i; label[i.label] = { smt: i.smt, n: i.n, l: i.label }; });
    baris.push({ m: x.m, item: it.item, peta: peta });
  });
  if (!s) throw new Error('Siswa ini tidak ada di mapel yang dapat Anda nilai pada rombel ini.');
  var kol = Object.keys(label).map(function(l) { return label[l]; }).sort(function(a, b) { return (a.smt - b.smt) || (a.n - b.n) || a.l.localeCompare(b.l); }).map(function(x) { return x.l; });
  baris.forEach(function(b) { b.ids = kol.map(function(l) { return b.peta[l] ? b.peta[l].id : ''; }); });
  return { s: s, baris: baris, kol: kol, tahun: tahun, lewat: lewat, mr: mr };
}
function dtsTanda_(idRombel, k, tahun, kol, baris) {
  return nxlTandaTangan_([NXS.VERSI_DIS, idRombel, k, tahun, kol.join('~')].concat(baris.map(function(b) { return b.idMapel + '=' + b.ids.join(','); })));
}
// Unduh templat nilai diskusi satu siswa.
function waStafDiskusiSiswaUnduh(token, idRombel, k) {
  var p = stafDariToken_(token); var kkm = nxlKkm_();
  idRombel = String(idRombel || '').trim(); k = normNama_(k);
  var z = dtsSusun_(p, idRombel, k);
  if (!z.baris.length) throw new Error('Belum ada diskusi pada sesi yang sedang berjalan atau sudah lewat untuk mapel siswa ini.');
  var vJawaban = getSheet(CONFIG.SHEETS.JAWABAN).getDataRange().getValues();
  var tanda = dtsTanda_(idRombel, k, z.tahun, z.kol, z.baris.map(function(b) { return { idMapel: String(b.m.idMapel), ids: b.ids }; }));
  var lebarIsi = 2 + z.kol.length + 2, kosong = function(n) { var a = []; for (var i = 0; i < n; i++) a.push({ v: '', s: 1 }); return a; };
  var tabel = [
    [{ v: 'FORMAT NILAI DISKUSI PER SISWA', s: 1 }].concat(kosong(lebarIsi - 1)),
    [{ v: 'Nama siswa', s: 2 }, { v: z.s.nama }, { v: 'Rombel', s: 2 }, { v: z.baris[0].m.namaRombel }],
    [{ v: 'Tahun ajaran', s: 2 }, { v: z.tahun }, { v: 'NISN', s: 2 }, { v: z.s.nisn || '' }],
    [{ v: 'Kode format', s: 2 }, { v: [NXS.VERSI_DIS, idRombel, z.tahun, tanda].join('|') }],
    [{ v: 'Isi nilai 0–100 pada sel kuning (kosong atau di bawah KKM); nilai yang mencapai KKM terkunci. Sel "' + NXS.KOSONG + '" berarti mapel itu tidak punya diskusi pada sesi tersebut.', s: 6 }],
    [{ v: 'Jangan ubah nama siswa, baris 1–8, urutan kolom, atau kolom ID MAPEL / ID DISKUSI. Siswa yang belum menjawab di aplikasi tetap bisa diberi nilai (diskusi tatap muka).', s: 6 }],
    [],
    [{ v: 'NO', s: 3 }, { v: 'MATA PELAJARAN', s: 3 }].concat(z.kol.map(function(l) { return { v: l, s: 3 }; })).concat([{ v: 'ID MAPEL', s: 3 }, { v: 'ID DISKUSI', s: 3 }])
  ];
  z.baris.forEach(function(b, i) {
    var ada = dtNilaiAda_(b.m.idMapel, vJawaban);
    var row = [{ v: i + 1, n: true, s: 4 }, { v: b.m.namaMapel, s: 4 }];
    b.ids.forEach(function(id) {
      if (!id) { row.push({ v: NXS.KOSONG, s: 4 }); return; }
      row.push(dtSel_(ada[id + '|' + k], kkm));
    });
    row.push({ v: String(b.m.idMapel), s: 6 }, { v: b.ids.join(','), s: 6 });
    tabel.push(row);
  });
  var lebar = [5, 30].concat(z.kol.map(function() { return 13; })).concat([12, 28]);
  var nama = 'Nilai_Diskusi_Siswa_' + nxsAman_(z.s.nama) + '_' + nxsAman_(z.baris[0].m.namaRombel) + '_' + nxsAman_(z.tahun) + '.xlsx';
  var blob = nxlZip_('DISKUSI PER SISWA', nxlSheetXml_(tabel, lebar, ['A1:' + nxlKol_(lebarIsi - 1) + '1']), nxlStylesXml_(DTK.WARNA), nama);
  try { kmCatat_(p, z.baris[0].m.idMapel, 'Unduh templat nilai diskusi per siswa', z.s.nama + ': ' + z.baris.length + ' mapel', 'OK'); } catch (e) {}
  return { nama: nama, b64: Utilities.base64Encode(blob.getBytes()), siswa: z.s.nama, mapel: z.baris.length, diskusi: z.kol.length, lewat: z.lewat };
}
// Unggah -> pratinjau.
function waStafDiskusiSiswaPratinjau(token, idRombel, b64) {
  var p = stafDariToken_(token); var kkm = nxlKkm_();
  idRombel = String(idRombel || '').trim();
  var baris = nxsBacaXlsx_(b64);
  var kode = nxsLabel_(baris, 'KODE FORMAT'), nama = nxsLabel_(baris, 'NAMA SISWA'), b = kode.split('|');
  if (b[0] === DTK.VERSI) throw new Error('File ini templat diskusi PER MAPEL. Unggah lewat tombol unggah di mapelnya, bukan di menu per siswa.');
  if (b.length !== 4 || b[0] !== NXS.VERSI_DIS) throw new Error('Kode format tidak ditemukan atau bukan templat nilai diskusi per siswa. Unduh templat dari aplikasi.');
  if (b[1] !== idRombel) throw new Error('File ini untuk rombel lain. Tidak ada nilai yang disimpan.');
  var hdr = -1, kM = -1, kD = -1, kol = [];
  for (var h = 0; h < Math.min(baris.length, 20); h++) {
    var up = (baris[h] || []).map(function(x) { return nxsTeks_(x).toUpperCase(); });
    if (up[0] === 'NO' && up[1] === 'MATA PELAJARAN') {
      hdr = h; kM = up.indexOf('ID MAPEL'); kD = up.indexOf('ID DISKUSI');
      kol = (baris[h] || []).slice(2, kM).map(nxsTeks_);
      break;
    }
  }
  if (hdr < 0 || kM < 0 || kD < 0) throw new Error('Tabel nilai (kolom MATA PELAJARAN, ID MAPEL, ID DISKUSI) tidak ditemukan.');
  var isi = [];
  for (var x = hdr + 1; x < baris.length; x++) {
    var row = baris[x] || [], idM = nxsTeks_(row[kM]);
    if (!idM) continue;
    var ids = nxsTeks_(row[kD]).split(',');
    if (ids.length !== kol.length) throw new Error('Kolom ID DISKUSI baris ' + (x + 1) + ' sudah diubah. Unduh ulang templat dari aplikasi.');
    isi.push({ idMapel: idM, ids: ids, row: row, no: x + 1 });
  }
  var k = normNama_(nama);
  if (!k || !isi.length || dtsTanda_(idRombel, k, b[2], kol, isi) !== b[3]) throw new Error('Kode format, nama siswa, atau kolom diskusi di file ini sudah diubah. Unduh ulang templat dari aplikasi.');
  var mr = dtsMapelRombel_(p, idRombel), boleh = {};
  mr.forEach(function(x) { boleh[String(x.m.idMapel)] = x; });
  var ubah = [], sama = 0, kosong = 0, ditolak = [], dilihat = {}, vJawaban = getSheet(CONFIG.SHEETS.JAWABAN).getDataRange().getValues(), namaS = nama;
  isi.forEach(function(r) {
    var x = boleh[r.idMapel];
    if (!x) { ditolak.push('Baris ' + r.no + ': mapel ini tidak dapat Anda nilai'); return; }
    var s = x.siswa[k];
    if (!s) { ditolak.push(x.m.namaMapel + ': ' + nama + ' bukan siswa mapel ini'); return; }
    namaS = s.nama;
    if (dilihat[r.idMapel]) { ditolak.push('Baris ' + r.no + ': ' + x.m.namaMapel + ' muncul dua kali'); return; }
    dilihat[r.idMapel] = true;
    var info = {};
    dtItem_(r.idMapel).item.forEach(function(i) { info[i.id] = i; });
    var ada = dtNilaiAda_(r.idMapel, vJawaban);
    r.ids.forEach(function(id, j) {
      var sel = r.row[2 + j], t = nxsTeks_(sel).replace(',', '.');
      if (!id || t === '' || t === NXS.KOSONG) { if (id) kosong++; return; }
      var d = info[id];
      if (!d) { ditolak.push(x.m.namaMapel + ' (' + kol[j] + '): diskusi sudah tidak aktif atau belum dimulai'); return; }
      var n = Number(t);
      if (isNaN(n) || n < 0 || n > 100) { ditolak.push(x.m.namaMapel + ' (' + d.label + '): "' + sel + '" bukan nilai 0–100'); return; }
      n = Math.round(n * 10) / 10;
      var a = ada[id + '|' + k], lama = a ? a.nilai : '';
      if (a && nxlTerkunci_(lama, kkm)) { if (Number(lama.replace(',', '.')) !== n) ditolak.push(x.m.namaMapel + ' (' + d.label + '): sudah dinilai ' + lama + ' (mencapai KKM), tidak diubah'); else sama++; return; }
      if (lama !== '' && Number(lama.replace(',', '.')) === n) { sama++; return; }
      ubah.push({ idMapel: r.idMapel, mapel: x.m.namaMapel, nama: s.nama, idMateri: id, label: x.m.namaMapel + ' · ' + d.label, lama: lama, baru: n, baru_baris: !a });
    });
  });
  var kunci = Utilities.getUuid().replace(/-/g, '');
  nxsCachePut_('dts_' + kunci, { oleh: p.id, idRombel: idRombel, nama: namaS, ubah: ubah.map(function(u) { return { idMapel: u.idMapel, nama: u.nama, idMateri: u.idMateri, baru: u.baru }; }) }, DTK.CACHE_DETIK);
  return { kunci: kunci, siswa: namaS, rombel: mr[0].m.namaRombel, ubah: ubah, timpa: ubah.filter(function(u) { return u.lama !== ''; }).length,
    barisBaru: ubah.filter(function(u) { return u.baru_baris; }).length, sama: sama, kosong: kosong, ditolak: ditolak.slice(0, 80) };
}
// Terapkan: hak dinilai ulang per mapel, lalu satu kali tulis ke tab jawaban (dtTulis_).
function waStafDiskusiSiswaTerapkan(token, idRombel, kunci) {
  var p = stafDariToken_(token);
  var mentah = nxsCacheGet_('dts_' + String(kunci || ''));
  if (!mentah) throw new Error('Pratinjau sudah kedaluwarsa (lebih dari 20 menit). Unggah ulang filenya.');
  var d = JSON.parse(mentah);
  if (d.oleh !== p.id || d.idRombel !== String(idRombel || '').trim()) throw new Error('Pratinjau ini bukan milik Anda atau untuk rombel lain.');
  if (!d.ubah.length) return { tersimpan: 0 };
  var boleh = {}, grup = {}, urut = [];
  dtKelasBoleh_(p).forEach(function(m) { if (String(m.idRombel) === d.idRombel) boleh[String(m.idMapel)] = m; });
  d.ubah.forEach(function(u) {
    var m = boleh[u.idMapel];
    if (!m) return;
    if (!grup[u.idMapel]) { grup[u.idMapel] = { m: m, ubah: [] }; urut.push(grup[u.idMapel]); }
    grup[u.idMapel].ubah.push(u);
  });
  var h = dtTulis_(p, urut);
  nxsCacheHapus_('dts_' + String(kunci));
  try { kmCatat_(p, urut.length ? urut[0].m.idMapel : '', 'Unggah nilai diskusi per siswa (templat)', d.nama + ': ' + h.tersimpan + ' nilai, ' + urut.length + ' mapel', 'OK'); } catch (e4) {}
  return { tersimpan: h.tersimpan, mapel: urut.length, ditolak: (h.lewat || []).map(function(x) { return x + ': sudah mencapai KKM, tidak diubah'; }) };
}

// =========================== 3. LEGER NILAI UJIAN PER ROMBEL (v1.151.0) ===========================
// Banyak siswa x banyak mapel, satu file per jenis: baris = siswa, kolom = mapel. Sel siswa yang tidak boleh dinilai
// pada mapel itu dikunci ("–"). Tanpa kolom keterangan: keterangan lama dipertahankan saat menyimpan.
// Kode format: NILAILv1|jenis|rombel|tahun|semester|HMAC (ikut menandatangani urutan KODE MAPEL di baris 7).
NXS.VERSI_LEGER = 'NILAILv1';
function nxlLegerTanda_(jenis, idRombel, per, kodeMapel) {
  return nxlTandaTangan_([NXS.VERSI_LEGER, jenis, idRombel, per.tahun, per.semester, kodeMapel.join(',')]);
}
// Siswa rombel (urut nama) + peta boleh dinilai per mapel {kodeMapel: {idWb: true}}.
function nxlLegerSiswa_(p, kr) {
  var siswa = {}, urut = [], boleh = {};
  kr.kelas.forEach(function(k) {
    boleh[k.kodeMapel] = {};
    nxlWb_(p, k).forEach(function(w) {
      boleh[k.kodeMapel][w.id] = true;
      if (!siswa[w.id]) { siswa[w.id] = w; urut.push(w); }
    });
  });
  urut.sort(function(a, b) { return a.nama.localeCompare(b.nama); });
  return { siswa: urut, peta: siswa, boleh: boleh };
}
// v1.151.1: {'kodeMapel|idWb': {nilai, ket}} unggahan Koordinator Unit yang masih menunggu (bukan nilai tercatat).
function nxlLegerAda_(p, ku, per, idRombel, jenis) {
  var out = {};
  if (ku) {
    try {
      var akhir = {};
      nuSemua_(per).data.forEach(function(o) {
        if (o.ROMBEL !== idRombel || o.JENIS !== jenis || o.STATUS === 'Diganti') return;
        var k = o.MAPEL + '|' + o['WARGA BELAJAR'], l = akhir[k];
        if (!l || o.WAKTU >= l.WAKTU) akhir[k] = o;
      });
      Object.keys(akhir).forEach(function(k) { if (akhir[k].STATUS === 'Menunggu') out[k] = { nilai: akhir[k].NILAI, ket: akhir[k].KETERANGAN }; });
    } catch (e) {}
  }
  return out;
}
// {'kodeMapel|idWb': {nilai, ket, sumber}} nilai tercatat seluruh rombel untuk satu jenis (lihat nxlTercatat_).
function nxlLegerTercatat_(per, kr, sw, jenis) {
  var ctx = nxlCtx_(per, kr.kelas[0].idRombel), out = {};
  kr.kelas.forEach(function(k) {
    var tc = nxlTercatat_(ctx, k, jenis, sw.siswa.filter(function(w) { return sw.boleh[k.kodeMapel][w.id]; }));
    Object.keys(tc).forEach(function(id) { out[k.kodeMapel + '|' + id] = tc[id]; });
  });
  return out;
}
// Unduh leger. d: {idRombel, jenis}
function waStafNilaiLegerFormat(token, d) {
  var p = stafDariToken_(token);
  nxlPakaiUnit_(p, d);   // v1.164.0
  d = d || {};
  var jenis = nxlJenis_(d.jenis), kr = nxsKelasRombel_(p, d.idRombel), per = nilPeriode_(), r0 = kr.kelas[0];
  var sw = nxlLegerSiswa_(p, kr), ada = nxlLegerAda_(p, kr.ku, per, r0.idRombel, jenis), tc = nxlLegerTercatat_(per, kr, sw, jenis);
  if (!sw.siswa.length) throw new Error('Tidak ada siswa di rombel ini yang dapat Anda nilai.');
  var km = kr.kelas.map(function(k) { return k.kodeMapel; });
  var label = NXL.LABEL[jenis], judulNilai = jenis === 'Lainnya' ? 'NILAI UJIAN LAINNYA' : 'NILAI ' + jenis;
  var lebarIsi = 4 + km.length, kosong = function(n) { var a = []; for (var i = 0; i < n; i++) a.push({ v: '', s: 1 }); return a; };
  var baris = [
    [{ v: 'LEGER ' + judulNilai + ' — semua siswa × semua mapel · hanya untuk ' + label + (kr.ku ? ' · KOORDINATOR UNIT ' + nuUnitKu_(p).nama.toUpperCase() : nxlLabelUnit_()), s: 1 }].concat(kosong(lebarIsi - 1)),
    [{ v: 'Rombel', s: 2 }, null, { v: r0.namaRombel }, { v: 'Jenis nilai', s: 2 }, { v: label }],
    [{ v: 'Periode', s: 2 }, null, { v: 'Semester ' + per.semester + ' ' + per.tahun }],
    [{ v: 'Kode format', s: 2 }, null, { v: [NXS.VERSI_LEGER, jenis, r0.idRombel, per.tahun, per.semester, nxlLegerTanda_(jenis, r0.idRombel, per, km)].join('|') }],
    [{ v: 'Isi nilai 0–100 pada sel kuning yang kosong atau di bawah KKM (baris = siswa, kolom = mapel). Nilai yang sudah tercatat dan mencapai KKM (termasuk hasil ujian TH.E-Course / masa ujian) terkunci dan tetap dipakai. Sel "' + NXS.KOSONG + '" = siswa itu tidak dapat Anda nilai di mapel tersebut.', s: 6 }],
    [{ v: kr.ku ? 'Nilai dari Koordinator Unit BELUM sah sampai dikonfirmasi tutor pengampu tiap mapel. Saat mengunggah, lampirkan foto bukti.'
      : 'Saat mengunggah, pilih jenis "' + label + '". Jangan ubah ID WB, baris 1–8, atau urutan kolom.', s: 6 }],
    [{ v: 'KODE MAPEL', s: 6 }, { v: '', s: 6 }, { v: '', s: 6 }, { v: '', s: 6 }].concat(km.map(function(k) { return { v: k, s: 6 }; })),
    [{ v: 'NO', s: 3 }, { v: 'ID WB', s: 3 }, { v: 'NISN', s: 3 }, { v: 'NAMA', s: 3 }].concat(kr.kelas.map(function(k) { return { v: k.namaMapel, s: 3 }; }))
  ];
  sw.siswa.forEach(function(w, i) {
    var row = [{ v: i + 1, n: true, s: 4 }, { v: w.id, s: 4 }, { v: w.nisn, s: 4 }, { v: w.nama, s: 4 }];
    km.forEach(function(k) {
      if (!sw.boleh[k][w.id]) { row.push({ v: NXS.KOSONG, s: 4 }); return; }
      var t0 = tc[k + '|' + w.id], t = t0 && t0.kunci ? t0 : null, n = String((t || ada[k + '|' + w.id] || t0 || {}).nilai || '').trim(), ok = n !== '' && !isNaN(Number(n));
      if (t) { row.push({ v: ok ? Number(n) : n, n: ok, s: 4 }); return; }   // tercatat >= KKM: terkunci
      row.push(ok ? { v: Number(n), n: true, s: 7 } : { v: '', s: 7 });
    });
    baris.push(row);
  });
  var nama = 'Leger_' + (jenis === 'Lainnya' ? 'UjianLainnya' : jenis) + '_' + nxsAman_(r0.namaRombel) + '_' + per.semester + '_' + per.tahun.replace('/', '-') + '.xlsx';
  var lebar = [5, 14, 13, 30].concat(km.map(function() { return 14; }));
  var blob = nxlZip_('LEGER ' + (jenis === 'Lainnya' ? 'LAINNYA' : jenis), nxlSheetXml_(baris, lebar, ['A1:' + nxlKol_(lebarIsi - 1) + '1']), nxlStylesXml_(NXL.WARNA[jenis]), nama);
  try { catat_(p.peran, r0.idRombel, p.nama, 'Unduh leger nilai ' + jenis, r0.namaRombel + ' (' + sw.siswa.length + ' siswa, ' + km.length + ' mapel)', 'OK'); } catch (e) {}
  return { nama: nama, b64: Utilities.base64Encode(blob.getBytes()), siswa: sw.siswa.length, mapel: km.length, ku: kr.ku, tercatat: Object.keys(tc).length };
}
// Unggah leger -> pratinjau. d: {idRombel, jenis (dipilih), b64}
function waStafNilaiLegerPratinjau(token, d) {
  var p = stafDariToken_(token);
  d = d || {};
  var jenis = nxlJenis_(d.jenis), kr = nxsKelasRombel_(p, d.idRombel), per = nilPeriode_(), r0 = kr.kelas[0];
  var baris = nxsBacaXlsx_(d.b64), kode = nxsLabel_(baris, 'KODE FORMAT');
  if (!kode) { for (var q = 0; q < Math.min(baris.length, 12); q++) if (nxsTeks_((baris[q] || [])[0]).toUpperCase() === 'KODE FORMAT') kode = nxsTeks_((baris[q] || [])[2]); }
  var b = kode.split('|');
  if (b[0] === NXL.VERSI || b[0] === NXS.VERSI) throw new Error('File ini format ' + (b[0] === NXL.VERSI ? 'per mapel' : 'per siswa') + ', bukan leger rombel. Unggah lewat menunya masing-masing.');
  if (b.length !== 6 || b[0] !== NXS.VERSI_LEGER) throw new Error('Kode format tidak ditemukan. Pakai leger yang diunduh dari aplikasi.');
  if (b[1] !== jenis) throw new Error('SALAH JENIS: file ini adalah leger ' + (NXL.LABEL[b[1]] || b[1]) + ', tetapi Anda memilih ' + NXL.LABEL[jenis] + '. Tidak ada nilai yang disimpan.');
  if (b[2] !== r0.idRombel) throw new Error('File ini untuk rombel lain (bukan ' + r0.namaRombel + '). Tidak ada nilai yang disimpan.');
  if (b[3] !== per.tahun || b[4] !== per.semester) throw new Error('File ini untuk Semester ' + b[4] + ' ' + b[3] + ', bukan semester berjalan (' + per.semester + ' ' + per.tahun + '). Unduh leger terbaru.');
  var hdr = -1, kId = -1, km = [];
  for (var h = 0; h < Math.min(baris.length, 20); h++) {
    var rr = (baris[h] || []).map(function(x) { return nxsTeks_(x).toUpperCase(); });
    if (rr[0] === 'KODE MAPEL') km = (baris[h] || []).slice(4).map(nxsTeks_).filter(String);
    if (rr.indexOf('ID WB') >= 0 && rr[0] === 'NO') { hdr = h; kId = rr.indexOf('ID WB'); break; }
  }
  if (hdr < 0 || !km.length) throw new Error('Tabel leger (baris KODE MAPEL dan kolom ID WB) tidak ditemukan di file.');
  if (nxlLegerTanda_(jenis, r0.idRombel, per, km) !== b[5]) throw new Error('Kode format atau urutan kolom mapel di file ini sudah diubah. Unduh ulang leger dari aplikasi.');
  var kelas = {};
  kr.kelas.forEach(function(k) { kelas[k.kodeMapel] = k; });
  var sw = nxlLegerSiswa_(p, kr), ada = nxlLegerAda_(p, kr.ku, per, r0.idRombel, jenis), tc = nxlLegerTercatat_(per, kr, sw, jenis), at = nilAturan_(), dis = nilDisBaca_(per), hadir = {};
  var grup = {}, urutGrup = [], ubah = [], sama = 0, kosong = 0, ditolak = [], dilihat = {}, tolakMapel = {}, tetap = 0;
  for (var x = hdr + 1; x < baris.length; x++) {
    var row = baris[x] || [], id = nxsTeks_(row[kId]);
    if (!id) continue;
    var w = sw.peta[id];
    if (!w) { ditolak.push('Baris ' + (x + 1) + ': ID ' + id + (kr.ku ? ' bukan siswa aktif unit Anda di rombel ini' : ' bukan siswa yang dapat Anda nilai di rombel ini')); continue; }
    if (dilihat[id]) { ditolak.push('Baris ' + (x + 1) + ': ' + w.nama + ' muncul dua kali'); continue; }
    dilihat[id] = true;
    km.forEach(function(k, j) {
      var sel = row[4 + j], s = nxsTeks_(sel).replace(',', '.');
      if (s === '' || s === NXS.KOSONG) { if (s === '') kosong++; return; }
      var kl = kelas[k];
      if (!kl) { if (!tolakMapel[k]) { tolakMapel[k] = 1; ditolak.push('Mapel ' + k + ' sudah tidak dapat Anda nilai di rombel ini'); } return; }
      if (!sw.boleh[k][id]) { ditolak.push(w.nama + ' · ' + kl.namaMapel + ': siswa ini tidak dapat Anda nilai di mapel ini'); return; }
      var t = tc[k + '|' + id];
      if (t && t.kunci) {   // v1.151.1: nilai tercatat >= KKM tidak diubah lewat format
        if (Number(s) === Number(t.nilai)) tetap++;
        else ditolak.push(w.nama + ' · ' + kl.namaMapel + ': sudah tercatat ' + t.nilai + ' (' + nxlSumber_(t) + ', mencapai KKM), tidak diubah');
        return;
      }
      var n = Number(s);
      if (isNaN(n) || n < 0 || n > 100) { ditolak.push(w.nama + ' · ' + kl.namaMapel + ': "' + sel + '" tidak sah (harus 0–100)'); return; }
      var sembunyi = '';
      if (jenis !== 'Lainnya' && at.blokir) {
        var key = kl.idRombel + '|' + k;
        if (!hadir[key]) hadir[key] = nilHadirKelas_(per, key);
        var gh = hadir[key].gabung(id);
        if (gh.total && gh.persen < at.syaratHadir && !nilDisCari_(dis, id, kl.idRombel, k, jenis)) sembunyi = ' (kehadiran ' + gh.persen + '%: disimpan, tidak ditampilkan ke siswa)';
      }
      var a = ada[k + '|' + id] || t || {}, nb = String(nilBulat_(n)), lama = a.nilai || '';
      if (lama !== '' && Number(lama) === Number(nb)) { sama++; return; }
      if (!grup[k]) { grup[k] = { idRombel: kl.idRombel, kodeMapel: k, namaMapel: kl.namaMapel, jenis: jenis, ubah: [] }; urutGrup.push(grup[k]); }
      grup[k].ubah.push({ idWb: id, nama: w.nama, lama: lama, baru: nb, ket: a.ket || '' });   // keterangan lama dipertahankan
      ubah.push({ nama: w.nama + ' · ' + kl.namaMapel + sembunyi, lama: lama, baru: nb, disembunyikan: !!sembunyi });
    });
  }
  var kunci = Utilities.getUuid().replace(/-/g, '');
  nxsCachePut_('nxs_' + kunci, { oleh: p.id, ku: kr.ku, leger: true, idRombel: r0.idRombel, nama: r0.namaRombel, tahun: per.tahun, semester: per.semester, grup: urutGrup }, NXL.CACHE_DETIK);
  return { ku: kr.ku, kunci: kunci, jenis: jenis, label: NXL.LABEL[jenis], rombel: r0.namaRombel, periode: 'Semester ' + per.semester + ' ' + per.tahun,
    ubah: ubah.slice(0, 400), jumlah: ubah.length, timpa: ubah.filter(function(u) { return u.lama !== ''; }).length, sama: sama + tetap, tercatat: tetap, kosong: kosong, ditolak: ditolak.slice(0, 120), mapel: urutGrup.length };
}
function waStafNilaiLegerTerapkan(token, kunci) { return nxsTerapkan_(stafDariToken_(token), kunci); }
function waStafNilaiUnitLegerFormat(token, d) { nxsWajibKoord_(token); return waStafNilaiLegerFormat(token, d); }
function waStafNilaiUnitLegerPratinjau(token, d) { nxsWajibKoord_(token); return waStafNilaiLegerPratinjau(token, d); }
function waStafNilaiUnitLegerKirim(token, kunci, e) { return nxsKirim_(nxsWajibKoord_(token), kunci, e); }

// =========================== 4. NILAI DISKUSI PER ROMBEL (v1.151.0) ===========================
// Banyak siswa x banyak mapel dalam satu lembar: satu baris per siswa x mapel (urut per siswa), kolom = gabungan
// "Sesi N · Smt S" semua mapel. Pasangan ID MAPEL -> ID DISKUSI ditandatangani; nama siswa diperiksa ke daftar siswa mapel.
// Pratinjau & terapkan memakai cache dan penulisan yang sama dengan diskusi per siswa (dts_ + dtTulis_).
function dtrTanda_(idRombel, tahun, kol, peta) {
  return nxlTandaTangan_([NXS.VERSI_DIS + 'R', idRombel, tahun, kol.join('~')].concat(Object.keys(peta).sort().map(function(m) { return m + '=' + peta[m]; })));
}
function waStafDiskusiRombelUnduh(token, idRombel) {
  var p = stafDariToken_(token); var kkm = nxlKkm_();
  idRombel = String(idRombel || '').trim();
  var mr = dtsMapelRombel_(p, idRombel), label = {}, tahun = '', mp = [], lewat = [];
  mr.forEach(function(x) {
    var it = dtItem_(x.m.idMapel);
    if (!it.item.length) { lewat.push(x.m.namaMapel); return; }
    tahun = tahun || it.tahun;
    var pt = {};
    it.item.forEach(function(i) { pt[i.label] = i; label[i.label] = { smt: i.smt, n: i.n, l: i.label }; });
    mp.push({ x: x, peta: pt });
  });
  if (!mp.length) throw new Error('Belum ada diskusi pada sesi yang sedang berjalan atau sudah lewat untuk mapel di rombel ini.');
  var kol = Object.keys(label).map(function(l) { return label[l]; }).sort(function(a, b) { return (a.smt - b.smt) || (a.n - b.n) || a.l.localeCompare(b.l); }).map(function(z) { return z.l; });
  var petaIds = {};
  mp.forEach(function(m) { m.ids = kol.map(function(l) { return m.peta[l] ? m.peta[l].id : ''; }); petaIds[String(m.x.m.idMapel)] = m.ids.join(','); });
  var siswa = {}, urut = [];
  mp.forEach(function(m) { Object.keys(m.x.siswa).forEach(function(k) { if (!siswa[k]) { siswa[k] = m.x.siswa[k]; urut.push(siswa[k]); } }); });
  urut.sort(function(a, b) { return a.nama.localeCompare(b.nama); });
  var vJawaban = getSheet(CONFIG.SHEETS.JAWABAN).getDataRange().getValues(), adaM = {};
  mp.forEach(function(m) { adaM[m.x.m.idMapel] = dtNilaiAda_(m.x.m.idMapel, vJawaban); });
  var lebarIsi = 3 + kol.length + 2, kosong = function(n) { var a = []; for (var i = 0; i < n; i++) a.push({ v: '', s: 1 }); return a; };
  var tabel = [
    [{ v: 'FORMAT NILAI DISKUSI PER ROMBEL — semua siswa × semua mapel', s: 1 }].concat(kosong(lebarIsi - 1)),
    [{ v: 'Rombel', s: 2 }, { v: mp[0].x.m.namaRombel }],
    [{ v: 'Tahun ajaran', s: 2 }, { v: tahun }],
    [{ v: 'Kode format', s: 2 }, { v: [NXS.VERSI_DIS + 'R', idRombel, tahun, dtrTanda_(idRombel, tahun, kol, petaIds)].join('|') }],
    [{ v: 'Satu baris = satu siswa pada satu mapel. Isi nilai 0–100 pada sel kuning (kosong atau di bawah KKM); nilai yang mencapai KKM terkunci. Sel "' + NXS.KOSONG + '" = mapel itu tidak punya diskusi pada sesi tersebut.', s: 6 }],
    [{ v: 'Boleh difilter/diurutkan, tetapi jangan ubah nama siswa, baris 1–8, urutan kolom, atau kolom ID MAPEL / ID DISKUSI.', s: 6 }],
    [],
    [{ v: 'NO', s: 3 }, { v: 'NAMA SISWA', s: 3 }, { v: 'MATA PELAJARAN', s: 3 }].concat(kol.map(function(l) { return { v: l, s: 3 }; })).concat([{ v: 'ID MAPEL', s: 3 }, { v: 'ID DISKUSI', s: 3 }])
  ];
  var no = 0;
  urut.forEach(function(s) {
    mp.forEach(function(m) {
      if (!m.x.siswa[s.k]) return;
      var ada = adaM[m.x.m.idMapel], row = [{ v: ++no, n: true, s: 4 }, { v: s.nama, s: 4 }, { v: m.x.m.namaMapel, s: 4 }];
      m.ids.forEach(function(id) {
        if (!id) { row.push({ v: NXS.KOSONG, s: 4 }); return; }
        row.push(dtSel_(ada[id + '|' + s.k], kkm));
      });
      row.push({ v: String(m.x.m.idMapel), s: 6 }, { v: m.ids.join(','), s: 6 });
      tabel.push(row);
    });
  });
  var lebar = [5, 30, 26].concat(kol.map(function() { return 13; })).concat([12, 28]);
  var nama = 'Nilai_Diskusi_Rombel_' + nxsAman_(mp[0].x.m.namaRombel) + '_' + nxsAman_(tahun) + '.xlsx';
  var blob = nxlZip_('DISKUSI ROMBEL', nxlSheetXml_(tabel, lebar, ['A1:' + nxlKol_(lebarIsi - 1) + '1']), nxlStylesXml_(DTK.WARNA), nama);
  try { kmCatat_(p, mp[0].x.m.idMapel, 'Unduh templat nilai diskusi per rombel (semua siswa)', mp[0].x.m.namaRombel + ': ' + urut.length + ' siswa, ' + mp.length + ' mapel', 'OK'); } catch (e) {}
  return { nama: nama, b64: Utilities.base64Encode(blob.getBytes()), siswa: urut.length, mapel: mp.length, baris: no, diskusi: kol.length, lewat: lewat };
}
function waStafDiskusiRombelPratinjau(token, idRombel, b64) {
  var p = stafDariToken_(token); var kkm = nxlKkm_();
  idRombel = String(idRombel || '').trim();
  var baris = nxsBacaXlsx_(b64), kode = nxsLabel_(baris, 'KODE FORMAT'), b = kode.split('|');
  if (b[0] === DTK.VERSI || b[0] === NXS.VERSI_DIS) throw new Error('File ini templat diskusi ' + (b[0] === DTK.VERSI ? 'per mapel' : 'per siswa') + ', bukan per rombel. Unggah lewat menunya masing-masing.');
  if (b.length !== 4 || b[0] !== NXS.VERSI_DIS + 'R') throw new Error('Kode format tidak ditemukan atau bukan templat nilai diskusi per rombel. Unduh templat dari aplikasi.');
  if (b[1] !== idRombel) throw new Error('File ini untuk rombel lain. Tidak ada nilai yang disimpan.');
  var hdr = -1, kM = -1, kD = -1, kol = [];
  for (var h = 0; h < Math.min(baris.length, 20); h++) {
    var up = (baris[h] || []).map(function(x) { return nxsTeks_(x).toUpperCase(); });
    if (up[0] === 'NO' && up[1] === 'NAMA SISWA' && up[2] === 'MATA PELAJARAN') {
      hdr = h; kM = up.indexOf('ID MAPEL'); kD = up.indexOf('ID DISKUSI');
      kol = (baris[h] || []).slice(3, kM).map(nxsTeks_);
      break;
    }
  }
  if (hdr < 0 || kM < 0 || kD < 0) throw new Error('Tabel nilai (kolom NAMA SISWA, MATA PELAJARAN, ID MAPEL, ID DISKUSI) tidak ditemukan.');
  var isi = [], petaIds = {};
  for (var x = hdr + 1; x < baris.length; x++) {
    var row = baris[x] || [], idM = nxsTeks_(row[kM]);
    if (!idM) continue;
    var ids = nxsTeks_(row[kD]);
    if (petaIds[idM] !== undefined && petaIds[idM] !== ids) throw new Error('Kolom ID DISKUSI baris ' + (x + 1) + ' sudah diubah. Unduh ulang templat dari aplikasi.');
    petaIds[idM] = ids;
    isi.push({ idMapel: idM, ids: ids.split(','), row: row, no: x + 1 });
  }
  if (!isi.length) throw new Error('Tidak ada baris nilai di file.');
  if (isi.some(function(r) { return r.ids.length !== kol.length; }) || dtrTanda_(idRombel, b[2], kol, petaIds) !== b[3]) {
    throw new Error('Kode format, kolom sesi, atau kolom ID di file ini sudah diubah. Unduh ulang templat dari aplikasi.');
  }
  var mr = dtsMapelRombel_(p, idRombel), boleh = {}, info = {}, adaM = {}, vJawaban = getSheet(CONFIG.SHEETS.JAWABAN).getDataRange().getValues();
  mr.forEach(function(m) { boleh[String(m.m.idMapel)] = m; });
  var ubah = [], sama = 0, kosong = 0, ditolak = [], dilihat = {}, tolakMapel = {};
  isi.forEach(function(r) {
    var xm = boleh[r.idMapel];
    if (!xm) { if (!tolakMapel[r.idMapel]) { tolakMapel[r.idMapel] = 1; ditolak.push('Mapel ' + nxsTeks_(r.row[2]) + ' tidak dapat Anda nilai'); } return; }
    var nm = nxsTeks_(r.row[1]), k = normNama_(nm), s = xm.siswa[k];
    if (!s) { ditolak.push('Baris ' + r.no + ': ' + nm + ' bukan siswa ' + xm.m.namaMapel); return; }
    if (dilihat[k + '|' + r.idMapel]) { ditolak.push('Baris ' + r.no + ': ' + s.nama + ' · ' + xm.m.namaMapel + ' muncul dua kali'); return; }
    dilihat[k + '|' + r.idMapel] = true;
    if (!info[r.idMapel]) { info[r.idMapel] = {}; dtItem_(r.idMapel).item.forEach(function(i) { info[r.idMapel][i.id] = i; }); adaM[r.idMapel] = dtNilaiAda_(r.idMapel, vJawaban); }
    r.ids.forEach(function(id, j) {
      var sel = r.row[3 + j], t = nxsTeks_(sel).replace(',', '.');
      if (!id || t === '' || t === NXS.KOSONG) { if (id) kosong++; return; }
      var d = info[r.idMapel][id];
      if (!d) { ditolak.push(s.nama + ' · ' + xm.m.namaMapel + ' (' + kol[j] + '): diskusi sudah tidak aktif'); return; }
      var n = Number(t);
      if (isNaN(n) || n < 0 || n > 100) { ditolak.push(s.nama + ' · ' + xm.m.namaMapel + ' (' + d.label + '): "' + sel + '" bukan nilai 0–100'); return; }
      n = Math.round(n * 10) / 10;
      var a = adaM[r.idMapel][id + '|' + k], lama = a ? a.nilai : '';
      if (a && nxlTerkunci_(lama, kkm)) { if (Number(lama.replace(',', '.')) !== n) ditolak.push(s.nama + ' · ' + xm.m.namaMapel + ' (' + d.label + '): sudah dinilai ' + lama + ' (mencapai KKM), tidak diubah'); else sama++; return; }
      if (lama !== '' && Number(lama.replace(',', '.')) === n) { sama++; return; }
      ubah.push({ idMapel: r.idMapel, mapel: xm.m.namaMapel, nama: s.nama, idMateri: id, label: s.nama + ' · ' + xm.m.namaMapel + ' · ' + d.label, lama: lama, baru: n, baru_baris: !a });
    });
  });
  var kunci = Utilities.getUuid().replace(/-/g, '');
  nxsCachePut_('dts_' + kunci, { oleh: p.id, idRombel: idRombel, nama: mr[0].m.namaRombel, ubah: ubah.map(function(u) { return { idMapel: u.idMapel, nama: u.nama, idMateri: u.idMateri, baru: u.baru }; }) }, DTK.CACHE_DETIK);
  return { kunci: kunci, siswa: mr[0].m.namaRombel, rombel: mr[0].m.namaRombel, ubah: ubah.slice(0, 400), jumlah: ubah.length, timpa: ubah.filter(function(u) { return u.lama !== ''; }).length,
    barisBaru: ubah.filter(function(u) { return u.baru_baris; }).length, sama: sama, kosong: kosong, ditolak: ditolak.slice(0, 120) };
}
function waStafDiskusiRombelTerapkan(token, idRombel, kunci) { return waStafDiskusiSiswaTerapkan(token, idRombel, kunci); }
