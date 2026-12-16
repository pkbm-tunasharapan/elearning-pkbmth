// ============================================================================
// TEMPLAT NILAI DISKUSI (v1.98.0): unduh -> isi -> unggah, per rombel x mapel
// - Hanya tutor pengampu (aturan penilaian diskusi yang sama: ndBolehNilai_).
// - Berisi daftar siswa rombel + satu kolom per diskusi yang sesinya SEDANG BERJALAN atau SUDAH LEWAT
//   (yang akan datang tidak ikut). Judul kolom cukup "Sesi N · Smt S".
// - Kode format ditandatangani HMAC (mapel, tahun ajaran, daftar ID diskusi): kolom tidak bisa digeser/ditukar.
// - Unggah = pratinjau dulu (nilai lama -> baru), lalu terapkan.
// - Siswa tanpa jawaban yang diberi nilai: baris jawaban dibuat dengan teks "[Dinilai dari diskusi tatap muka]".
// ============================================================================
var DTK = { VERSI: 'DISKv1', TANDA: '[Dinilai dari diskusi tatap muka]', WARNA: 'FF7C3AED', CACHE_DETIK: 1200, MAKS_BYTE: 4 * 1048576 };

function dtKelasBoleh_(p) {
  var peta = ndPetaPengampu_();
  return mapelAktifSemua_().filter(function(m) { return ndBolehNilai_(p, m.idMapel, peta); });
}

// Daftar kelas (rombel x mapel) yang boleh dinilai, untuk dipilih di aplikasi.
function waStafDiskusiTemplatKelas(token) {
  var p = stafDariToken_(token);
  // v1.124.10: pimpinan hanya melihat mapel yang BELUM punya tutor pengampu -> beri keterangan agar tidak membingungkan
  var peta = ndPetaPengampu_();
  var out = dtKelasBoleh_(p).map(function(m) {
    var ket = '';
    if (!ndAdalahPengampu_(p, m.idMapel)) { var pg = peta[String(m.idMapel)] || []; ket = pg.length ? ' (pengampu: ' + pg.join(', ') + ')' : ' (belum ada tutor pengampu)'; }
    return { idMapel: m.idMapel, namaMapel: m.namaMapel + ket, idRombel: m.idRombel, namaRombel: m.namaRombel };
  });
  out.sort(function(a, b) { return String(a.namaRombel).localeCompare(String(b.namaRombel), 'id', { numeric: true }) || String(a.namaMapel).localeCompare(String(b.namaMapel)); });
  return { kelas: out };
}

// Diskusi aktif mapel ini pada sesi berjalan/lewat: [{id, smt, n, label, mulaiMs}]
function dtItem_(idMapel) {
  var cfg = taBaca_(), now = Date.now(), v = materiTanpaKonten_(), c = materiCols_(), out = [];
  for (var i = 1; i < v.length; i++) {
    var r = v[i];
    if (sTeks_(r[c.idMapel - 1]).trim() !== String(idMapel)) continue;
    if (sTeks_(r[c.jenis - 1]).trim() !== 'Diskusi' || sTeks_(r[c.status - 1]).trim() !== 'Aktif') continue;
    var p = taParse_(cfg, c.sesi ? r[c.sesi - 1] : '');
    if (!p) continue;
    var info = taInfo_(cfg, p.smt, p.n, now);
    if (info.status === 'mendatang') continue;
    out.push({ id: sTeks_(r[c.id - 1]).trim(), smt: p.smt, n: p.n, mulaiMs: info.mulaiMs, judul: sTeks_(r[c.judul - 1]).slice(0, 120) });
  }
  out.sort(function(a, b) { return (a.smt - b.smt) || (a.n - b.n); });
  var hit = {};
  out.forEach(function(x) {
    var k = x.smt + '|' + x.n;
    hit[k] = (hit[k] || 0) + 1;
    x.label = 'Sesi ' + x.n + ' · Smt ' + x.smt + (hit[k] > 1 ? ' (' + hit[k] + ')' : '');
  });
  return { item: out, tahun: String(cfg.label || '') };
}
function dtTanda_(idMapel, tahun, ids) { return nxlTandaTangan_([DTK.VERSI, idMapel, tahun, ids.join(',')]); }

// Siswa rombel (disaring unit untuk tutor) + nilai yang sudah ada { idMateri|normNama: {baris, nilai} }
function dtSiswa_(r) {
  var ros = bacaRoster_(r.m.idRombel), sr = typeof pgoSaringSiswaBm_ === 'function' ? pgoSaringSiswaBm_(r.p, r.m) : null;
  if (sr) ros = ros.filter(function(s) { return sr(s.nama); });
  var nisn = {};
  (nilSiswaBm_()[String(r.m.idRombel)] || []).forEach(function(s) { nisn[normNama_(s.nama)] = s.nisn || ''; });
  return ros.map(function(s) { return { nama: s.nama, k: s.k, nisn: nisn[s.k] || '' }; });
}
function dtNilaiAda_(idMapel, vJawaban) {
  var v = vJawaban || getSheet(CONFIG.SHEETS.JAWABAN).getDataRange().getValues(), out = {};
  if (v.length < 2) return out;
  var k = ndKolomJawaban_(v[0]);
  for (var i = 1; i < v.length; i++) {
    if (sTeks_(v[i][k.mapel]).trim() !== String(idMapel)) continue;
    out[sTeks_(v[i][k.materi]).trim() + '|' + normNama_(v[i][k.siswa])] = { baris: i + 1, nilai: sTeks_(v[i][k.nilai]).trim(), rombel: k.rombel >= 0 ? sTeks_(v[i][k.rombel]).trim() : '' };
  }
  return out;
}

// ---------- unduh templat ----------
function waStafDiskusiTemplatUnduh(token, idMapel) {
  var r = wajibPengampu_(token, idMapel), f = dtTemplatBuat_(r, idMapel);
  if (!f) throw new Error('Belum ada diskusi pada sesi yang sedang berjalan atau sudah lewat untuk mapel ini.');
  try { kmCatat_(r.p, idMapel, 'Unduh templat nilai diskusi', f.diskusi + ' diskusi, ' + f.siswa + ' siswa', 'OK'); } catch (e) {}
  return { nama: f.nama, b64: Utilities.base64Encode(f.blob.getBytes()), siswa: f.siswa, diskusi: f.diskusi };
}
// Satu templat (.xlsx) untuk satu mapel; null bila belum ada diskusi berjalan/lewat. vJawaban = isi tab jawaban (opsional, unduh per rombel).
function dtTemplatBuat_(r, idMapel, vJawaban) {
  var it = dtItem_(idMapel), item = it.item;
  if (!item.length) return null;
  var siswa = dtSiswa_(r), ada = dtNilaiAda_(idMapel, vJawaban), ids = item.map(function(x) { return x.id; }), kkm = nxlKkm_();
  var kode = [DTK.VERSI, String(idMapel), it.tahun, dtTanda_(String(idMapel), it.tahun, ids)].join('|');
  var lebarIsi = 3 + item.length, kosong = function(n) { var a = []; for (var i = 0; i < n; i++) a.push({ v: '', s: 1 }); return a; };
  var judul = [{ v: 'FORMAT NILAI DISKUSI', s: 1 }].concat(kosong(lebarIsi - 1));
  var baris = [
    judul,
    [{ v: 'Mata pelajaran', s: 2 }, { v: r.m.namaMapel }, { v: 'Rombel', s: 2 }, { v: r.m.namaRombel }],
    [{ v: 'Tahun ajaran', s: 2 }, { v: it.tahun }],
    [{ v: 'Kode format', s: 2 }, { v: kode }],
    [{ v: 'Isi nilai 0–100 pada sel kuning (kosong atau di bawah KKM). Nilai yang sudah mencapai KKM terkunci dan tetap dipakai. Jangan ubah nama siswa, baris 1–8, atau urutan kolom.', s: 6 }],
    [{ v: 'Hanya diskusi pada sesi yang sedang berjalan atau sudah lewat. Siswa yang belum menjawab di aplikasi tetap bisa diberi nilai (dari diskusi tatap muka).', s: 6 }],
    [{ v: 'ID DISKUSI', s: 6 }, { v: '', s: 6 }, { v: '', s: 6 }].concat(ids.map(function(id) { return { v: id, s: 6 }; })),
    [{ v: 'NO', s: 3 }, { v: 'NAMA SISWA', s: 3 }, { v: 'NISN', s: 3 }].concat(item.map(function(x) { return { v: x.label, s: 3 }; }))
  ];
  siswa.forEach(function(s, i) {
    var row = [{ v: i + 1, n: true, s: 4 }, { v: s.nama, s: 4 }, { v: s.nisn, s: 4 }];
    item.forEach(function(x) {
      row.push(dtSel_(ada[x.id + '|' + s.k], kkm));
    });
    baris.push(row);
  });
  var lebar = [5, 34, 14].concat(item.map(function() { return 14; }));
  var aman = function(t) { return String(t || '').replace(/[^A-Za-z0-9]+/g, '_').replace(/^_+|_+$/g, ''); };
  var nama = 'Nilai_Diskusi_' + aman(r.m.namaMapel) + '_' + aman(r.m.namaRombel) + '_' + aman(it.tahun) + '.xlsx';
  var blob = nxlZip_('NILAI DISKUSI', nxlSheetXml_(baris, lebar, ['A1:' + nxlKol_(lebarIsi - 1) + '1']), nxlStylesXml_(DTK.WARNA), nama);
  return { nama: nama, blob: blob, siswa: siswa.length, diskusi: item.length };
}

// ---------- unduh templat SEMUA MAPEL satu rombel (v1.145.0) ----------
// Hanya untuk efisiensi: satu .zip berisi satu templat .xlsx per mapel (isi & kode format sama dengan unduh per mapel),
// unggah tetap per mapel. Mapel yang belum punya diskusi berjalan/lewat dilewati dan disebutkan.
function waStafDiskusiTemplatUnduhRombel(token, idRombel) {
  var p = stafDariToken_(token);
  idRombel = String(idRombel || '').trim();
  if (!idRombel) throw new Error('Pilih rombel.');
  var mapel = dtKelasBoleh_(p).filter(function(m) { return String(m.idRombel) === idRombel; });
  if (!mapel.length) throw new Error('Tidak ada mapel di rombel ini yang dapat Anda nilai.');
  mapel.sort(function(a, b) { return String(a.namaMapel).localeCompare(String(b.namaMapel), 'id', { numeric: true }); });
  var vJawaban = getSheet(CONFIG.SHEETS.JAWABAN).getDataRange().getValues();
  var berkas = [], dipakai = {}, daftar = [], lewat = [];
  mapel.forEach(function(m) {
    var f = dtTemplatBuat_({ p: p, m: m }, m.idMapel, vJawaban);
    if (!f) { lewat.push(m.namaMapel); return; }
    var nama = f.nama, i = 2;
    while (dipakai[nama]) nama = f.nama.replace(/\.xlsx$/, '_' + (i++) + '.xlsx');
    dipakai[nama] = 1;
    f.blob.setName(nama);
    berkas.push(f.blob);
    daftar.push({ mapel: m.namaMapel, siswa: f.siswa, diskusi: f.diskusi });
  });
  if (!berkas.length) throw new Error('Belum ada diskusi pada sesi yang sedang berjalan atau sudah lewat untuk semua mapel di rombel ini.');
  var aman = function(t) { return String(t || '').replace(/[^A-Za-z0-9]+/g, '_').replace(/^_+|_+$/g, ''); };
  var nama = 'Nilai_Diskusi_' + aman(mapel[0].namaRombel) + '_SemuaMapel_' + aman(dtItem_(mapel[0].idMapel).tahun) + '.zip';
  var zip = Utilities.zip(berkas, nama);
  try { kmCatat_(p, mapel[0].idMapel, 'Unduh templat nilai diskusi per rombel', mapel[0].namaRombel + ': ' + daftar.length + ' mapel', 'OK'); } catch (e) {}
  return { nama: nama, b64: Utilities.base64Encode(zip.getBytes()), mapel: daftar.length, daftar: daftar, lewat: lewat };
}

// ---------- unggah -> pratinjau ----------
function waStafDiskusiTemplatPratinjau(token, idMapel, b64) {
  var r = wajibPengampu_(token, idMapel);
  var bytes = Utilities.base64Decode(String(b64 || ''));
  if (!bytes.length) throw new Error('File kosong.');
  if (bytes.length > DTK.MAKS_BYTE) throw new Error('File terlalu besar (maksimal 4 MB).');
  var isi;
  try { isi = Utilities.unzip(Utilities.newBlob(bytes, 'application/zip', 'nilai.zip')); }
  catch (e) { throw new Error('File bukan .xlsx yang valid. Pakai templat yang diunduh dari aplikasi, simpan sebagai .xlsx.'); }
  var peta = {};
  isi.forEach(function(b) { peta[b.getName()] = b; });
  var namaSheet = peta['xl/worksheets/sheet1.xml'] ? 'xl/worksheets/sheet1.xml' : Object.keys(peta).filter(function(n) { return /^xl\/worksheets\/[^\/]+\.xml$/.test(n); }).sort()[0];
  if (!namaSheet) throw new Error('Lembar kerja tidak ditemukan di file.');
  var ss = peta['xl/sharedStrings.xml'] ? dpkSharedStrings_(peta['xl/sharedStrings.xml'].getDataAsString('UTF-8')) : [];
  var baris = dpkBacaSheet_(peta[namaSheet].getDataAsString('UTF-8'), ss);
  var kode = '', ids = null, hdr = -1;
  for (var i = 0; i < Math.min(baris.length, 15); i++) {
    var rr = (baris[i] || []).map(function(x) { return String(x === undefined || x === null ? '' : x).trim(); });
    var up = rr.map(function(x) { return x.toUpperCase(); });
    if (!kode && up[0] === 'KODE FORMAT') kode = rr[1] || '';
    if (!ids && up[0] === 'ID DISKUSI') ids = rr.slice(3).filter(function(x, j, a) { return x !== '' || a.slice(j).some(String); });
    if (hdr < 0 && up[0] === 'NO' && up[1] === 'NAMA SISWA') hdr = i;
  }
  ids = (ids || []).filter(String);
  var b = kode.split('|');
  if (b.length !== 4 || b[0] !== DTK.VERSI) throw new Error('Kode format tidak ditemukan atau bukan templat nilai diskusi. Unduh templat dari aplikasi.');
  if (b[1] !== String(idMapel)) throw new Error('File ini untuk mapel/rombel lain (bukan ' + r.m.namaMapel + ' · ' + r.m.namaRombel + '). Tidak ada nilai yang disimpan.');
  if (!ids.length || dtTanda_(b[1], b[2], ids) !== b[3]) throw new Error('Kode format atau kolom diskusi di file ini sudah diubah. Unduh ulang templat dari aplikasi.');
  if (hdr < 0) throw new Error('Tabel nilai (kolom NO dan NAMA SISWA) tidak ditemukan.');
  var it = dtItem_(idMapel), info = {};
  it.item.forEach(function(x) { info[x.id] = x; });
  var siswa = {}, daftarSiswa = dtSiswa_(r);
  daftarSiswa.forEach(function(s) { siswa[s.k] = s; });
  var ada = dtNilaiAda_(idMapel), ubah = [], sama = 0, kosong = 0, ditolak = [], dilihat = {}, kkm = nxlKkm_();
  for (var x = hdr + 1; x < baris.length; x++) {
    var row = baris[x] || [], nm = String(row[1] || '').trim();
    if (!nm) continue;
    var s = siswa[normNama_(nm)];
    if (!s) { ditolak.push('Baris ' + (x + 1) + ': ' + nm + ' bukan siswa rombel ini'); continue; }
    if (dilihat[s.k]) { ditolak.push('Baris ' + (x + 1) + ': ' + s.nama + ' muncul dua kali'); continue; }
    dilihat[s.k] = true;
    ids.forEach(function(id, j) {
      var sel = row[3 + j], t = String(sel === undefined || sel === null ? '' : sel).trim().replace(',', '.');
      if (t === '') { kosong++; return; }
      var d = info[id];
      if (!d) { ditolak.push(s.nama + ': diskusi kolom ' + (j + 1) + ' sudah tidak aktif atau belum dimulai'); return; }
      var n = Number(t);
      if (isNaN(n) || n < 0 || n > 100) { ditolak.push(s.nama + ' (' + d.label + '): "' + sel + '" bukan nilai 0–100'); return; }
      n = Math.round(n * 10) / 10;
      var a = ada[id + '|' + s.k], lama = a ? a.nilai : '';
      if (a && nxlTerkunci_(lama, kkm)) { if (Number(lama.replace(',', '.')) !== n) ditolak.push(s.nama + ' (' + d.label + '): sudah dinilai ' + lama + ' (mencapai KKM), tidak diubah'); else sama++; return; }
      if (lama !== '' && Number(lama.replace(',', '.')) === n) { sama++; return; }
      ubah.push({ nama: s.nama, idMateri: id, label: d.label, lama: lama, baru: n, baru_baris: !a });
    });
  }
  var kunci = Utilities.getUuid().replace(/-/g, '');
  CacheService.getScriptCache().put('dt_' + kunci, JSON.stringify({ oleh: r.p.id, idMapel: String(idMapel), ubah: ubah }), DTK.CACHE_DETIK);
  return { kunci: kunci, mapel: r.m.namaMapel, rombel: r.m.namaRombel, ubah: ubah, timpa: ubah.filter(function(u) { return u.lama !== ''; }).length,
    barisBaru: ubah.filter(function(u) { return u.baru_baris; }).length, sama: sama, kosong: kosong, ditolak: ditolak.slice(0, 80) };
}

// ---------- terapkan ----------
function waStafDiskusiTemplatTerapkan(token, idMapel, kunci) {
  var r = wajibPengampu_(token, idMapel);
  var c = CacheService.getScriptCache(), mentah = c.get('dt_' + String(kunci || ''));
  if (!mentah) throw new Error('Pratinjau sudah kedaluwarsa (lebih dari 20 menit). Unggah ulang filenya.');
  var d = JSON.parse(mentah);
  if (d.oleh !== r.p.id || d.idMapel !== String(idMapel)) throw new Error('Pratinjau ini bukan milik Anda atau untuk mapel lain.');
  if (!d.ubah.length) return { tersimpan: 0 };
  var h = dtTulis_(r.p, [{ m: r.m, ubah: d.ubah }]);
  c.remove('dt_' + String(kunci));
  try { kmCatat_(r.p, idMapel, 'Unggah nilai diskusi (templat)', h.tersimpan + ' nilai', 'OK'); } catch (e4) {}
  return { tersimpan: h.tersimpan, ditolak: (h.lewat || []).map(function(x) { return x + ': sudah mencapai KKM, tidak diubah'; }) };
}

// v1.151.1: sel nilai diskusi di templat: nilai >= KKM terkunci (tetap dipakai), kosong / di bawah KKM boleh diisi.
function dtSel_(a, kkm) {
  var n = a ? String(a.nilai).trim().replace(',', '.') : '';
  if (n === '' || isNaN(Number(n))) return { v: '', s: 7 };
  return { v: Number(n), n: true, s: nxlTerkunci_(n, kkm) ? 4 : 7 };
}
// Tulis nilai diskusi ke tab jawaban (v1.150.0: dipakai templat per mapel dan per siswa).
// grup: [{m: {idMapel, idRombel, namaMapel}, ubah: [{nama, idMateri, baru}]}]. Satu kali baca + satu kali tulis.
function dtTulis_(p, grup) {
  var info = {};
  grup.forEach(function(g) { dtItem_(g.m.idMapel).item.forEach(function(x) { info[String(g.m.idMapel) + '|' + x.id] = x; }); });
  var lk = LockService.getScriptLock();
  lk.waitLock(30000);
  var tersimpan = 0, kabar = [], namaSiswa = {}, lewat = [], kkm = nxlKkm_();
  try {
    var sh = getSheet(CONFIG.SHEETS.JAWABAN);
    ndPastikanKolom_(sh);
    var v = sh.getDataRange().getValues(), hd = v[0].map(function(z) { return String(z).trim(); }), k = ndKolomJawaban_(v[0]);
    var ada = {}, mapel = {};
    grup.forEach(function(g) { mapel[String(g.m.idMapel)] = true; });
    for (var i = 1; i < v.length; i++) {
      var im = sTeks_(v[i][k.mapel]).trim();
      if (mapel[im]) ada[im + '|' + sTeks_(v[i][k.materi]).trim() + '|' + normNama_(v[i][k.siswa])] = i + 1;
    }
    var sekarang = new Date(), baru = [], ed = [];
    grup.forEach(function(g) {
      var idMapel = String(g.m.idMapel);
      g.ubah.forEach(function(u) {
        var x = info[idMapel + '|' + u.idMateri];
        if (!x) return;
        var bar = ada[idMapel + '|' + u.idMateri + '|' + normNama_(u.nama)];
        if (bar && nxlTerkunci_(v[bar - 1][k.nilai], kkm)) { lewat.push(u.nama + ' · ' + x.judul); return; }   // v1.151.1: sudah >= KKM sejak pratinjau
        if (bar) {
          ed.push({ r: bar, c: k.nilai + 1, v: u.baru });   // v1.124.10: tulis sekaligus
          if (k.penilai >= 0) ed.push({ r: bar, c: k.penilai + 1, v: p.nama });
          if (k.waktuNilai >= 0) ed.push({ r: bar, c: k.waktuNilai + 1, v: sekarang });
        } else {
          var row = hd.map(function() { return ''; }), isi = { 'ID Rombel': g.m.idRombel, 'ID Mapel': idMapel, 'Nama Mapel': g.m.namaMapel, 'ID Materi': u.idMateri,
            'Judul Materi': x.judul, 'Jenis': 'Diskusi', 'Nama Siswa': u.nama, 'Jawaban': DTK.TANDA, 'Nilai': u.baru, 'Waktu Kirim': new Date(x.mulaiMs),
            'Dinilai Oleh': p.nama, 'Waktu Dinilai': sekarang };
          Object.keys(isi).forEach(function(h) { var j = hd.indexOf(h); if (j >= 0) row[j] = isi[h]; });
          baru.push(row);
        }
        tersimpan++;
        namaSiswa[u.nama] = true;
        kabar.push({ rombel: g.m.idRombel, idMapel: idMapel, mapel: g.m.namaMapel, idMateri: u.idMateri, judul: x.judul, siswa: u.nama, nilai: u.baru, oleh: p.nama });
      });
    });
    tulisSelSekaligus_(sh, ed);
    if (baru.length) sh.getRange(sh.getLastRow() + 1, 1, baru.length, hd.length).setValues(baru);
    try { nvTulis_('NILAI', kabar); } catch (e1) {}   // v1.124.10: di dalam kunci
    try { SpreadsheetApp.flush(); } catch (eF) {}
  } finally { lk.releaseLock(); }
  try { kcpTanda_('jwb'); } catch (e2) {}
  Object.keys(namaSiswa).forEach(function(n) { try { riwayatLupakan_(n); } catch (e3) {} });
  // v1.153.3: nilai diskusi mengubah ketuntasan (kelayakan) -> penahanan nilai dispensasi akademik dihitung ulang
  // pada sinkron Supabase berikutnya (sama seperti saklar buka nilai masa ujian).
  if (tersimpan) { try { CacheService.getScriptCache().remove('blj_status'); bljKotor_(); } catch (e4) {} }
  return { tersimpan: tersimpan, lewat: lewat };
}
