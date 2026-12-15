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
// Nilai tersimpan satu siswa: { 'kodeMapel|jenis': {nilai, ket} }; Koordinator Unit: unggahannya yang masih menunggu menimpa.
function nxsNilaiSiswa_(p, ku, per, idRombel, idWb) {
  var t = absBaca_(NIL.TAB_NILAI, NIL.HDR_NILAI), out = {};
  for (var i = 1; i < t.v.length; i++) {
    var x = t.v[i];
    if (sTeks_(absNilai_(t, x, 'WARGA BELAJAR')).trim() !== idWb || sTeks_(absNilai_(t, x, 'ROMBEL')).trim() !== idRombel) continue;
    if (sTeks_(absNilai_(t, x, 'TAHUN PELAJARAN')).trim() !== per.tahun || sTeks_(absNilai_(t, x, 'SEMESTER')).trim() !== per.semester) continue;
    out[sTeks_(absNilai_(t, x, 'MAPEL')).trim() + '|' + sTeks_(absNilai_(t, x, 'JENIS ASESMEN')).trim()] = { nilai: sTeks_(absNilai_(t, x, 'NILAI')).trim(), ket: sTeks_(absNilai_(t, x, 'KETERANGAN')) };
  }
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
function nxsKode_(idRombel, idWb, per) {
  var bagian = [NXS.VERSI, idRombel, idWb, per.tahun, per.semester];
  return bagian.join('|') + '|' + nxlTandaTangan_(bagian);
}

// Daftar siswa rombel yang punya minimal satu mapel yang boleh dinilai. d: {idRombel}
function waStafNilaiSiswaDaftar(token, d) {
  var p = stafDariToken_(token);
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
  d = d || {};
  var kr = nxsKelasRombel_(p, d.idRombel), idWb = String(d.idWb || '').trim(), per = nilPeriode_();
  var mp = nxsMapelSiswa_(p, kr, idWb);
  if (!mp.length) throw new Error(kr.ku ? 'Siswa ini bukan siswa aktif unit Anda di rombel ini.' : 'Siswa ini tidak punya mapel yang dapat Anda nilai di rombel ini.');
  var w = mp[0].w, k0 = mp[0].kelas, ada = nxsNilaiSiswa_(p, kr.ku, per, k0.idRombel, idWb);
  var sel = function(n) { n = String(n || '').trim(); return n !== '' && !isNaN(Number(n)) ? { v: Number(n), n: true, s: 7 } : { v: '', s: 7 }; };
  var lebar = 10, kosong = function(n) { var a = []; for (var i = 0; i < n; i++) a.push({ v: '', s: 1 }); return a; };
  var baris = [
    [{ v: 'FORMAT NILAI UJIAN PER SISWA — UTS · UAS · Ujian Lainnya' + (kr.ku ? ' · KOORDINATOR UNIT ' + nuUnitKu_(p).nama.toUpperCase() : ''), s: 1 }].concat(kosong(lebar - 1)),
    [{ v: 'Nama siswa', s: 2 }, { v: w.nama }, null, { v: 'Rombel', s: 2 }, { v: k0.namaRombel }],
    [{ v: 'Periode', s: 2 }, { v: 'Semester ' + per.semester + ' ' + per.tahun }, null, { v: 'NISN / ID WB', s: 2 }, { v: (w.nisn ? w.nisn + ' / ' : '') + w.id }],
    [{ v: 'Kode format', s: 2 }, { v: nxsKode_(k0.idRombel, idWb, per) }],
    [{ v: 'Isi kolom NILAI (0–100, kuning) per mapel. Kosongkan bila tidak ingin mengubah. Jangan ubah KODE MAPEL, baris 1–8, atau nama lembar.', s: 6 }],
    [{ v: kr.ku ? 'Nilai dari Koordinator Unit BELUM sah sampai dikonfirmasi tutor pengampu. Saat mengunggah, lampirkan foto bukti.'
      : 'Perhatikan kolomnya: UTS, UAS, dan Ujian Lainnya punya kolom sendiri. Pratinjau menampilkan setiap perubahan sebelum disimpan.', s: 6 }],
    [],
    [{ v: 'NO', s: 3 }, { v: 'KODE MAPEL', s: 3 }, { v: 'MATA PELAJARAN', s: 3 }, { v: 'NILAI UTS', s: 3 }, { v: 'KET. UTS', s: 3 },
      { v: 'NILAI UAS', s: 3 }, { v: 'KET. UAS', s: 3 }, { v: 'NILAI UJIAN LAINNYA', s: 3 }, { v: 'KET. LAINNYA', s: 3 }, { v: 'TUTOR', s: 3 }]
  ];
  mp.forEach(function(m, i) {
    var row = [{ v: i + 1, n: true, s: 4 }, { v: m.kelas.kodeMapel, s: 4 }, { v: m.kelas.namaMapel, s: 4 }];
    NXL.JENIS.forEach(function(j) { var a = ada[m.kelas.kodeMapel + '|' + j] || {}; row.push(sel(a.nilai), { v: a.ket || '', s: 5 }); });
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
  var ada = nxsNilaiSiswa_(p, kr.ku, per, kr.kelas[0].idRombel, idWb), at = nilAturan_(), dis = nilDisBaca_(per), hadir = {};
  var grup = {}, urutGrup = [], ubah = [], sama = 0, kosong = 0, ditolak = [], dilihat = {};
  for (var x = hdr + 1; x < baris.length; x++) {
    var row = baris[x] || [], km = nxsTeks_(row[kol.mapel]);
    if (!km) continue;
    var kelas = petaMapel[km];
    if (!kelas) { ditolak.push('Baris ' + (x + 1) + ': mapel ' + km + ' bukan mapel siswa ini yang dapat Anda nilai'); continue; }
    if (dilihat[km]) { ditolak.push('Baris ' + (x + 1) + ': ' + kelas.namaMapel + ' muncul dua kali'); continue; }
    dilihat[km] = true;
    NXL.JENIS.forEach(function(jenis) {
      var sel = row[kol[jenis]], s = nxsTeks_(sel).replace(',', '.');
      if (s === '') { kosong++; return; }
      var n = Number(s), lb = jenis === 'Lainnya' ? 'Ujian Lainnya' : jenis;
      if (isNaN(n) || n < 0 || n > 100) { ditolak.push(kelas.namaMapel + ' (' + lb + '): "' + sel + '" tidak sah (harus 0–100)'); return; }
      var sembunyi = '';
      if (jenis !== 'Lainnya' && at.blokir) {
        var key = kelas.idRombel + '|' + kelas.kodeMapel;
        if (!hadir[key]) hadir[key] = nilHadirKelas_(per, key);
        var gh = hadir[key].gabung(idWb);
        if (gh.total && gh.persen < at.syaratHadir && !nilDisCari_(dis, idWb, kelas.idRombel, kelas.kodeMapel, jenis)) sembunyi = ' (kehadiran ' + gh.persen + '%: disimpan, tidak ditampilkan ke siswa)';
      }
      var a = ada[km + '|' + jenis] || {}, nb = String(nilBulat_(n)), lama = a.nilai || '', kk = kol['k' + jenis], ket = kk >= 0 ? nxsTeks_(row[kk]).slice(0, 200) : '';
      if (lama !== '' && Number(lama) === Number(nb) && (a.ket || '') === ket) { sama++; return; }
      var gk = km + '|' + jenis;
      if (!grup[gk]) { grup[gk] = { idRombel: kelas.idRombel, kodeMapel: km, namaMapel: kelas.namaMapel, jenis: jenis, ubah: [] }; urutGrup.push(grup[gk]); }
      grup[gk].ubah.push({ idWb: idWb, nama: w.nama, lama: lama, baru: nb, ket: ket });
      ubah.push({ mapel: kelas.namaMapel, jenis: jenis, label: lb, nama: kelas.namaMapel + ' · ' + lb + sembunyi, lama: lama, baru: nb, ket: ket, disembunyikan: !!sembunyi });
    });
  }
  var kunci = Utilities.getUuid().replace(/-/g, '');
  CacheService.getScriptCache().put('nxs_' + kunci, JSON.stringify({ oleh: p.id, ku: kr.ku, idRombel: kr.kelas[0].idRombel, idWb: idWb, nama: w.nama, tahun: per.tahun, semester: per.semester, grup: urutGrup }), NXL.CACHE_DETIK);
  return { ku: kr.ku, kunci: kunci, siswa: w.nama, rombel: kr.kelas[0].namaRombel, periode: 'Semester ' + per.semester + ' ' + per.tahun,
    ubah: ubah, timpa: ubah.filter(function(u) { return u.lama !== ''; }).length, sama: sama, kosong: kosong, ditolak: ditolak, mapel: urutGrup.length };
}
function nxsAmbil_(p, kunci) {
  var mentah = CacheService.getScriptCache().get('nxs_' + String(kunci || ''));
  if (!mentah) throw new Error('Pratinjau sudah kedaluwarsa (lebih dari 20 menit). Unggah ulang file nilainya.');
  var d = JSON.parse(mentah);
  if (d.oleh !== p.id) throw new Error('Pratinjau ini dibuat oleh akun lain.');
  var per = nilPeriode_();
  if (d.tahun !== per.tahun || d.semester !== per.semester) throw new Error('Semester berjalan sudah berganti. Unggah ulang file nilainya.');
  return d;
}
// Terapkan (tutor / Admin / KS): satu nilInputInti_ per (mapel x jenis).
function waStafNilaiSiswaTerapkan(token, kunci) {
  var p = stafDariToken_(token), d = nxsAmbil_(p, kunci);
  if (d.ku) throw new Error('Nilai Koordinator Unit dikirim ke tutor pengampu untuk dikonfirmasi (menu Nilai Unit).');
  var tersimpan = 0, ditolak = [];
  d.grup.forEach(function(g) {
    try {
      var h = nilInputInti_(p, { idRombel: g.idRombel, kodeMapel: g.kodeMapel, jenis: g.jenis, nilai: g.ubah.map(function(u) { return { idWb: u.idWb, nilai: u.baru, ket: u.ket }; }) });
      tersimpan += h.tersimpan || 0;
      (h.ditolak || []).forEach(function(t) { ditolak.push(g.namaMapel + ' ' + g.jenis + ': ' + t); });
    } catch (e) { ditolak.push(g.namaMapel + ' ' + g.jenis + ': ' + (e && e.message ? e.message : e)); }
  });
  CacheService.getScriptCache().remove('nxs_' + String(kunci));
  try { catat_(p.peran, d.idRombel, p.nama, 'Unggah nilai per siswa (xlsx)', d.nama + ': ' + tersimpan + ' nilai, ' + d.grup.length + ' mapel/jenis', 'OK'); } catch (e2) {}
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
function waStafNilaiUnitSiswaKirim(token, kunci, e) {
  var p = nxsWajibKoord_(token), d = nxsAmbil_(p, kunci);
  if (!d.ku) throw new Error('Pratinjau ini dibuat oleh akun lain.');
  e = e || {};
  if (!d.grup.length) return { sukses: true, terkirim: 0 };
  var catatan = String(e.catatan || '').replace(/\s+/g, ' ').trim().slice(0, 300);
  if (catatan.length < 5) throw new Error('Tulis catatan singkat (mis. bentuk tugas nyata yang dinilai).');
  var bukti = nuSimpanBukti_(e.bukti, 'NU-siswa_' + d.nama + '_' + Utilities.formatDate(new Date(), 'Asia/Jakarta', 'yyMMddHHmm') + '.jpg');
  var n = 0, batch = [], gagal = [];
  d.grup.forEach(function(g) {
    try {
      var h = nuKirimInti_(p, { idRombel: g.idRombel, kodeMapel: g.kodeMapel, jenis: g.jenis, ubah: g.ubah }, catatan, bukti);
      n += h.terkirim;
      if (h.batch) batch.push(h.batch);
    } catch (e1) { gagal.push(g.namaMapel + ' ' + g.jenis + ': ' + (e1 && e1.message ? e1.message : e1)); }
  });
  CacheService.getScriptCache().remove('nxs_' + String(kunci));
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
  var p = stafDariToken_(token);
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
    [{ v: 'Isi nilai 0–100 pada sel kuning. Sel "' + NXS.KOSONG + '" berarti mapel itu tidak punya diskusi pada sesi tersebut. Kosongkan bila tidak ingin mengubah.', s: 6 }],
    [{ v: 'Jangan ubah nama siswa, baris 1–8, urutan kolom, atau kolom ID MAPEL / ID DISKUSI. Siswa yang belum menjawab di aplikasi tetap bisa diberi nilai (diskusi tatap muka).', s: 6 }],
    [],
    [{ v: 'NO', s: 3 }, { v: 'MATA PELAJARAN', s: 3 }].concat(z.kol.map(function(l) { return { v: l, s: 3 }; })).concat([{ v: 'ID MAPEL', s: 3 }, { v: 'ID DISKUSI', s: 3 }])
  ];
  z.baris.forEach(function(b, i) {
    var ada = dtNilaiAda_(b.m.idMapel, vJawaban);
    var row = [{ v: i + 1, n: true, s: 4 }, { v: b.m.namaMapel, s: 4 }];
    b.ids.forEach(function(id) {
      if (!id) { row.push({ v: NXS.KOSONG, s: 4 }); return; }
      var a = ada[id + '|' + k], n = a ? a.nilai : '';
      row.push(n !== '' && !isNaN(Number(n.replace(',', '.'))) ? { v: Number(n.replace(',', '.')), n: true, s: 7 } : { v: '', s: 7 });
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
  var p = stafDariToken_(token);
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
      if (lama !== '' && Number(lama.replace(',', '.')) === n) { sama++; return; }
      ubah.push({ idMapel: r.idMapel, mapel: x.m.namaMapel, nama: s.nama, idMateri: id, label: x.m.namaMapel + ' · ' + d.label, lama: lama, baru: n, baru_baris: !a });
    });
  });
  var kunci = Utilities.getUuid().replace(/-/g, '');
  CacheService.getScriptCache().put('dts_' + kunci, JSON.stringify({ oleh: p.id, idRombel: idRombel, nama: namaS, ubah: ubah }), DTK.CACHE_DETIK);
  return { kunci: kunci, siswa: namaS, rombel: mr[0].m.namaRombel, ubah: ubah, timpa: ubah.filter(function(u) { return u.lama !== ''; }).length,
    barisBaru: ubah.filter(function(u) { return u.baru_baris; }).length, sama: sama, kosong: kosong, ditolak: ditolak.slice(0, 80) };
}
// Terapkan: hak dinilai ulang per mapel, lalu satu kali tulis ke tab jawaban (dtTulis_).
function waStafDiskusiSiswaTerapkan(token, idRombel, kunci) {
  var p = stafDariToken_(token);
  var c = CacheService.getScriptCache(), mentah = c.get('dts_' + String(kunci || ''));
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
  c.remove('dts_' + String(kunci));
  try { kmCatat_(p, urut.length ? urut[0].m.idMapel : '', 'Unggah nilai diskusi per siswa (templat)', d.nama + ': ' + h.tersimpan + ' nilai, ' + urut.length + ' mapel', 'OK'); } catch (e4) {}
  return { tersimpan: h.tersimpan, mapel: urut.length };
}
