// ============================================================================
// TEMPLAT TAGIHAN SISWA (v1.98.2): unduh -> isi -> unggah -> pratinjau -> simpan (Bendahara / Admin)
// - Templat berisi daftar warga belajar aktif (semua / satu rombel): ID WB, Nama, Rombel + kolom isian
//   NAMA TAGIHAN | KATEGORI | JUMLAH | JATUH TEMPO | KETERANGAN. Lembar 2: daftar kategori pemasukan.
// - Satu baris = satu tagihan untuk satu siswa; satu siswa boleh beberapa baris; baris tanpa nama tagihan dilewati.
// - Saat disimpan, baris dengan nama + kategori + jumlah + jatuh tempo + keterangan sama digabung menjadi
//   SATU tagihan bersasaran "Siswa" (ID WB dipisah koma) -> notifikasi & pembayaran VA seperti tagihan biasa.
// ============================================================================
var TT = { CACHE_DETIK: 1800, MAKS_BYTE: 4 * 1048576 };

function ttKategori_() { return keuKategori_().filter(function(k) { return k.jenis === 'Pemasukan'; }); }

// d: {idRombel ('' = semua), nama, kategori, jumlah, jatuhTempo, keterangan}  (opsional: isian bawaan tiap baris)
function waStafTagihanTemplat(token, d) {
  var p = stafDariToken_(token);
  keuWajib_(p, 'catat');
  d = d || {};
  var idR = String(d.idRombel || '').trim();
  var wb = keuWbSemua_().filter(function(w) { return w.aktif && (!idR || w.idRombel === idR); })
    .sort(function(a, b) { return (a.namaRombel + a.nama).localeCompare(b.namaRombel + b.nama, 'id', { numeric: true }); });
  if (!wb.length) throw new Error('Tidak ada warga belajar aktif' + (idR ? ' di rombel ini.' : '.'));
  var kat = ttKategori_(), katB = kat.filter(function(k) { return k.kode === String(d.kategori || ''); })[0];
  var bawaan = [String(d.nama || '').trim(), katB ? katB.kode : '', d.jumlah ? Math.round(keuAngka_(d.jumlah)) : '', d.jatuhTempo ? absTglSah_(d.jatuhTempo) : '', String(d.keterangan || '').trim()];
  var berkas = dlXlsx_([
    { nama: 'TAGIHAN', lebar: [5, 16, 34, 16, 30, 12, 14, 14, 30],
      judul: 'Templat Tagihan Siswa - isi kolom NAMA TAGIHAN, KATEGORI (kode), JUMLAH, JATUH TEMPO (yyyy-mm-dd). Satu baris = satu tagihan; salin baris untuk tagihan kedua.',
      kepala: ['NO', 'ID WB', 'NAMA', 'ROMBEL', 'NAMA TAGIHAN', 'KATEGORI', 'JUMLAH', 'JATUH TEMPO', 'KETERANGAN'],
      baris: wb.map(function(w, i) { return [i + 1, w.id, w.nama, w.namaRombel].concat(bawaan); }) },
    { nama: 'KATEGORI', lebar: [12, 40], judul: 'Kode kategori pemasukan yang sah (isi kolom KATEGORI dengan kode)', kepala: ['KODE', 'NAMA KATEGORI'],
      baris: kat.map(function(k) { return [k.kode, k.nama]; }) }
  ], 'Templat_Tagihan_' + (idR ? String((wb[0] || {}).namaRombel || idR).replace(/[^A-Za-z0-9]+/g, '_') : 'Semua') + '_' + Utilities.formatDate(new Date(), absTz_(), 'yyyyMMdd') + '.xlsx');
  return { nama: berkas.getName(), b64: Utilities.base64Encode(berkas.getBytes()), siswa: wb.length };
}

// ---------- unggah -> pratinjau ----------
function waStafTagihanUnggahPratinjau(token, b64) {
  var p = stafDariToken_(token);
  keuWajib_(p, 'catat');
  return ttPratinjau_(p, b64);
}
function ttPratinjau_(p, b64) {
  var bytes = Utilities.base64Decode(String(b64 || ''));
  if (!bytes.length) throw new Error('File kosong.');
  if (bytes.length > TT.MAKS_BYTE) throw new Error('File terlalu besar (maksimal 4 MB).');
  var isi;
  try { isi = Utilities.unzip(Utilities.newBlob(bytes, 'application/zip', 'tagihan.zip')); }
  catch (e) { throw new Error('File bukan .xlsx yang valid. Pakai templat dari aplikasi, simpan sebagai .xlsx.'); }
  var peta = {};
  isi.forEach(function(b) { peta[b.getName()] = b; });
  var namaSheet = peta['xl/worksheets/sheet1.xml'] ? 'xl/worksheets/sheet1.xml' : Object.keys(peta).filter(function(n) { return /^xl\/worksheets\/[^\/]+\.xml$/.test(n); }).sort()[0];
  if (!namaSheet) throw new Error('Lembar kerja tidak ditemukan di file.');
  var ss = peta['xl/sharedStrings.xml'] ? dpkSharedStrings_(peta['xl/sharedStrings.xml'].getDataAsString('UTF-8')) : [];
  var baris = dpkBacaSheet_(peta[namaSheet].getDataAsString('UTF-8'), ss);
  var hdr = -1, k = {};
  for (var i = 0; i < Math.min(baris.length, 15); i++) {
    var r = (baris[i] || []).map(function(x) { return String(x || '').trim().toUpperCase(); });
    if (r.indexOf('ID WB') >= 0 && r.indexOf('NAMA TAGIHAN') >= 0) { hdr = i; r.forEach(function(x, j) { if (x && k[x] === undefined) k[x] = j; }); break; }
  }
  if (hdr < 0) throw new Error('Kolom ID WB dan NAMA TAGIHAN tidak ditemukan. Pakai templat tagihan dari aplikasi.');
  var g = function(r, n) { return k[n] === undefined ? '' : String(r[k[n]] === undefined || r[k[n]] === null ? '' : r[k[n]]).trim(); };
  var wbPeta = {};
  keuWbSemua_().forEach(function(w) { wbPeta[w.id] = w; });
  var katPeta = {}, katNama = {};
  ttKategori_().forEach(function(c) { katPeta[c.kode.toUpperCase()] = c; katNama[c.nama.toUpperCase()] = c; });
  // tagihan aktif yang sudah ada (untuk mencegah tagihan kembar per siswa)
  var tagAda = [];
  try {
    var tt = absBaca_(KEU.TAB_TAG, KEU.HDR_TAG);
    for (var a = 1; a < tt.v.length; a++) {
      var gx = function(n) { return absNilai_(tt, tt.v[a], n); };
      if (!absBenar_(gx('AKTIF'))) continue;
      tagAda.push({ nama: sTeks_(gx('NAMA')).trim(), sasaran: sTeks_(gx('SASARAN')).trim() || 'Semua', nilaiSasaran: sTeks_(gx('NILAI SASARAN')).trim() });
    }
  } catch (eT) {}
  var grup = {}, urut = [], ditolak = [], lewati = 0, dilihat = {}, total = 0, jumlahBaris = 0;
  for (var x = hdr + 1; x < baris.length; x++) {
    var row = baris[x] || [], no = x + 1, idWb = g(row, 'ID WB'), namaT = g(row, 'NAMA TAGIHAN');
    if (!idWb && !namaT) continue;
    if (!namaT) { lewati++; continue; }
    var w = wbPeta[idWb];
    if (!w) { ditolak.push('Baris ' + no + ': ID WB "' + idWb + '" tidak dikenal'); continue; }
    if (!w.aktif && !w.calon) { ditolak.push('Baris ' + no + ': ' + w.nama + ' tidak aktif'); continue; }
    if (namaT.length < 3) { ditolak.push('Baris ' + no + ': nama tagihan terlalu pendek'); continue; }
    var kt = g(row, 'KATEGORI').toUpperCase(), kat = katPeta[kt] || katNama[kt];
    if (!kat) { ditolak.push('Baris ' + no + ' (' + w.nama + '): kategori "' + g(row, 'KATEGORI') + '" bukan kategori pemasukan'); continue; }
    var jml = Math.round(keuAngka_(g(row, 'JUMLAH')));
    if (!(jml > 0)) { ditolak.push('Baris ' + no + ' (' + w.nama + '): jumlah harus lebih dari 0'); continue; }
    var jtM = g(row, 'JATUH TEMPO'), jt = '';
    if (jtM) {
      jt = dpkTgl_(jtM);
      if (!/^\d{4}-\d{2}-\d{2}$/.test(jt)) { ditolak.push('Baris ' + no + ' (' + w.nama + '): jatuh tempo "' + jtM + '" bukan tanggal (yyyy-mm-dd)'); continue; }
    }
    var ket = g(row, 'KETERANGAN').slice(0, 300);
    var kunciS = w.id + '|' + namaT.toLowerCase();
    if (dilihat[kunciS]) { ditolak.push('Baris ' + no + ': ' + w.nama + ' punya dua baris "' + namaT + '"'); continue; }
    dilihat[kunciS] = true;
    var kembar = tagAda.some(function(t) { return t.nama.toLowerCase() === namaT.toLowerCase() && keuKena_(t, w); });
    if (kembar) { ditolak.push('Baris ' + no + ': ' + w.nama + ' sudah punya tagihan aktif "' + namaT + '"'); continue; }
    var kg = [namaT, kat.kode, jml, jt, ket].join('|');
    var gr = grup[kg];
    if (!gr) { gr = grup[kg] = { nama: namaT.slice(0, 120), kategori: kat.kode, namaKategori: kat.nama, jumlah: jml, jatuhTempo: jt, keterangan: ket, siswa: [] }; urut.push(gr); }
    gr.siswa.push({ id: w.id, nama: w.nama, rombel: w.namaRombel });
    total += jml; jumlahBaris++;
  }
  var kunci = Utilities.getUuid().replace(/-/g, '');
  dpkCacheSimpan_('tt_' + kunci, { oleh: p.id, grup: urut.map(function(gr) { return { nama: gr.nama, kategori: gr.kategori, jumlah: gr.jumlah, jatuhTempo: gr.jatuhTempo, keterangan: gr.keterangan, ids: gr.siswa.map(function(s) { return s.id; }) }; }) });
  return { kunci: kunci, tagihan: urut.length, baris: jumlahBaris, total: total, lewati: lewati, ditolak: ditolak.slice(0, 100), jumlahDitolak: ditolak.length,
    grup: urut.map(function(gr) { return { nama: gr.nama, kategori: gr.namaKategori, jumlah: gr.jumlah, jatuhTempo: gr.jatuhTempo, keterangan: gr.keterangan, siswa: gr.siswa.length,
      contoh: gr.siswa.slice(0, 5).map(function(s) { return s.nama + ' (' + s.rombel + ')'; }) }; }) };
}

// ---------- terapkan ----------
function waStafTagihanUnggahTerapkan(token, kunci) {
  var p = stafDariToken_(token);
  keuWajib_(p, 'catat');
  var d = dpkCacheAmbil_('tt_' + String(kunci || ''));
  if (!d) throw new Error('Pratinjau sudah kedaluwarsa. Unggah ulang filenya.');
  if (d.oleh !== p.id) throw new Error('Pratinjau ini dibuat oleh akun lain.');
  if (!d.grup.length) return { sukses: true, tagihan: 0 };
  var lk = LockService.getScriptLock();
  lk.waitLock(30000);
  var ids = [], sim = absSim_(), waktu = absWaktu_();
  try {
    var t = absBaca_(KEU.TAB_TAG, KEU.HDR_TAG), rows = [];
    d.grup.forEach(function(gr) {
      var id = 'TAG-' + absId_().toUpperCase();
      ids.push(id);
      rows.push(absBaris_(t, { 'ID TAGIHAN': id, 'NAMA': gr.nama, 'KATEGORI': gr.kategori, 'JUMLAH': gr.jumlah, 'SASARAN': 'Siswa', 'NILAI SASARAN': gr.ids.join(','),
        'JATUH TEMPO': gr.jatuhTempo, 'KETERANGAN': gr.keterangan, 'TAHUN PELAJARAN': sim.tahun, 'AKTIF': true, 'DIBUAT OLEH': p.nama, 'DIBUAT PADA': waktu }));
    });
    t.sh.getRange(t.sh.getLastRow() + 1, 1, rows.length, rows[0].length).setValues(rows);
    try { SpreadsheetApp.flush(); } catch (eF) {}
  } finally { lk.releaseLock(); }
  try { CacheService.getScriptCache().remove('tt_' + String(kunci) + '_n'); } catch (eC) {}
  ids.forEach(function(id) { try { npTagihanBaru_(id); } catch (e) {} });
  var siswa = d.grup.reduce(function(s, gr) { return s + gr.ids.length; }, 0);
  catat_(p.peran, '-', p.nama, 'Tagihan dari templat', ids.length + ' tagihan, ' + siswa + ' siswa', 'OK');
  return { sukses: true, tagihan: ids.length, siswa: siswa };
}
