// ============================================================================
// FORMAT NILAI XLSX: unduh format -> isi -> unggah (v1.38.3)
// ----------------------------------------------------------------------------
// Tutor mengunduh format nilai UTS / UAS / Ujian Lainnya untuk satu kelas (rombel x mapel),
// mengisinya di Excel/Google Sheets, lalu mengunggahnya kembali.
//
// Pengaman salah kirim (mis. nilai UTS masuk sebagai UAS):
//  1. "Kode format" di dalam file memuat jenis, rombel, mapel, dan periode, ditandatangani HMAC
//     dengan kunci rahasia server. Diubah sedikit saja -> ditolak.
//  2. Saat mengunggah, tutor memilih jenis nilai; harus SAMA dengan jenis di dalam file.
//  3. Rombel, mapel, dan periode file harus sama dengan kelas & semester berjalan.
//  4. Lembar terkunci kecuali kolom NILAI/KETERANGAN; judul, nama lembar, dan warna berbeda per jenis.
//  5. Unggah = PRATINJAU dulu (nilai lama -> baru). Yang disimpan persis isi pratinjau (disimpan sementara di cache).
// File dibuat dan dibaca tanpa layanan tambahan (zip + XML), memakai pembaca xlsx di Dapodik.gs.
// ============================================================================

var NXL = {
  JENIS: ['UTS', 'UAS', 'Lainnya'],
  LABEL: { UTS: 'UTS (Ujian Tengah Semester)', UAS: 'UAS (Ujian Akhir Semester)', Lainnya: 'Ujian Lainnya' },
  WARNA: { UTS: 'FF2563EB', UAS: 'FFEA580C', Lainnya: 'FF16A34A' },
  PROP_RAHASIA: 'NILAI_XLSX_RAHASIA',
  VERSI: 'NILAIv1',
  MAKS_BYTE: 4 * 1048576,
  CACHE_DETIK: 1200
};

function nxlRahasia_() {
  var sp = PropertiesService.getScriptProperties(), r = sp.getProperty(NXL.PROP_RAHASIA);
  if (!r) { r = Utilities.getUuid() + Utilities.getUuid(); sp.setProperty(NXL.PROP_RAHASIA, r); }
  return r;
}
function nxlTandaTangan_(bagian) {
  var b = Utilities.computeHmacSha256Signature(bagian.join('|'), nxlRahasia_());
  return b.slice(0, 6).map(function(x) { return ('0' + ((x + 256) % 256).toString(16)).slice(-2); }).join('').toUpperCase();
}
function nxlKode_(jenis, kelas, per) {
  var bagian = [NXL.VERSI, jenis, kelas.idRombel, kelas.kodeMapel, per.tahun, per.semester];
  return bagian.join('|') + '|' + nxlTandaTangan_(bagian);
}
function nxlJenis_(j) {
  j = String(j || '').trim();
  if (NXL.JENIS.indexOf(j) < 0) throw new Error('Jenis nilai harus UTS, UAS, atau Ujian Lainnya.');
  return j;
}
// Kelas yang boleh diinput nilai oleh staf ini.
function nxlKelas_(p, idRombel, kodeMapel) {
  // v1.140.0: Koordinator Unit: kelas yang punya siswa unitnya (nilai menunggu konfirmasi pengampu, NilaiUnit.gs)
  if (typeof nuKoord_ === 'function' && nuKoord_(p)) {
    var ku = absKelasCek_(nuKelasKu_(p), idRombel, kodeMapel);
    if (!ku) throw new Error('Kelas ini tidak punya siswa di unit Anda.');
    return ku;
  }
  if (!nilPeran_(p).input) throw new Error('Peran Anda tidak dapat menginput nilai.');
  var kelas = absKelasCek_(nilKelasBoleh_(p), idRombel, kodeMapel);
  if (!kelas) throw new Error('Kelas tidak ditemukan atau bukan kelas Anda.');
  return kelas;
}
// v1.164.0: Admin / pimpinan boleh mengunduh format nilai khusus satu unit (d.unit = ID UNIT). Berlaku untuk satu eksekusi.
var NXL_UNIT_ = '', NXL_UNIT_NAMA_ = '', NXL_BELUM_ = false;   // NXL_BELUM_: hanya siswa yang nilainya kosong / di bawah KKM
function nxlPakaiUnit_(p, d) {
  NXL_UNIT_ = ''; NXL_UNIT_NAMA_ = ''; NXL_BELUM_ = !!(d && d.belum);
  var u = d && d.unit ? String(d.unit).trim() : '';
  if (!u || NU.PUTUS_SEMUA.indexOf(p.peran) < 0) return;
  var unit = ubPetaUnit_()[u];
  if (!unit) throw new Error('Unit tidak ditemukan.');
  NXL_UNIT_ = ubKunci_(u); NXL_UNIT_NAMA_ = unit.nama || u;
}
function nxlLabelUnit_() { return NXL_UNIT_NAMA_ ? ' · UNIT ' + NXL_UNIT_NAMA_.toUpperCase() : ''; }
// Daftar unit untuk pilihan unduh format (kosong bila peran tidak berhak).
function waStafNilaiUnitPilihan(token) {
  var p = stafDariToken_(token);
  if (NU.PUTUS_SEMUA.indexOf(p.peran) < 0) return [];
  return ubUnit_().filter(function(u) { return u.id && u.aktif !== false; }).map(function(u) { return { id: u.id, nama: u.nama || u.id }; });
}
// Siswa dalam format: tutor = siswa unit yang diampunya; Koordinator Unit = siswa unitnya (v1.140.0).
function nxlWb_(p, kelas) {
  if (typeof nuKoord_ === 'function' && nuKoord_(p)) return nuWbUnit_(p, kelas.idRombel);
  var w = absWbRombel_(kelas.idRombel);
  if (typeof ubWbNilai_ === 'function') w = ubWbNilai_(p, kelas, w);   // v1.66.0: hanya siswa unit tutor
  if (NXL_UNIT_) w = ubSaringWb_(w, NXL_UNIT_, null);   // v1.164.0: format khusus satu unit (admin / pimpinan)
  return w;
}
// Koordinator Unit: nilai pembanding = unggahannya yang masih menunggu (bila ada), selain itu nilai resmi.
function nxlTimpaUnit_(p, ada, kelas, jenis, per) {
  if (typeof nuKoord_ !== 'function' || !nuKoord_(p)) return ada;
  try {
    var t = nuTerakhir_(per, kelas.idRombel, kelas.kodeMapel, jenis);
    Object.keys(t).forEach(function(id) { if (t[id].STATUS === 'Menunggu') ada[id] = { nilai: t[id].NILAI, ket: t[id].KETERANGAN }; });
  } catch (e) {}
  return ada;
}

// ---------- nilai TERCATAT (v1.151.1) ----------
// Format nilai (per mapel, per siswa, leger) menampilkan nilai yang sudah tercatat, terkunci: nilai manual di tab NILAI
// (tidak kosong), lalu nilai ujian online TH.E-Course (Hasil Ujian, termasuk masa ujian serentak; sama dengan yang dipakai
// leger) bila belum ada nilai manual. Unggahan HANYA mengisi yang kosong atau di bawah KKM; nilai tercatat >= KKM tidak berubah
// (koreksi lewat menu Nilai & Rapor > leger mapel). Nilai tercatat di bawah KKM tetap boleh diperbarui (remedial).
function nxlOnlineKtx_(per) {
  var k = { ujian: {}, hasil: {}, tglH: {}, peta: null, siswaBm: null };
  try {
    ujJadwalSemua_().forEach(function(jj) { if (jj.smt === per.smt && jj.idUjian) k.ujian[jj.idMapel + '|' + jj.jenis] = jj.idUjian; });
    if (!Object.keys(k.ujian).length) return k;
    ujBaca_('HASIL').forEach(function(h) {
      var hk = h['ID Ujian'] + '|' + h['ID Rombel'] + '|' + normNama_(h['Nama Siswa']), ps = parseFloat(h['Persen']) || 0;
      k.hasil[hk] = ps; k.tglH[hk] = absTgl_(h['Waktu']);   // v1.161.0: sitting terakhir menggantikan
    });
    k.peta = nilPetaBm_(); k.siswaBm = nilSiswaBm_();
  } catch (e) { k.peta = null; }
  return k;
}
// {idWb: nilai online} untuk satu kelas & jenis (UTS / UAS), seperti nilRekapKelas_.
function nxlOnline_(ktx, kelas, jenis, wbs) {
  var out = {};
  if (!ktx || !ktx.peta || NIL.JENIS.indexOf(jenis) < 0) return out;
  var bm = ktx.peta.kelas[kelas.idRombel + '|' + kelas.kodeMapel] || [], siswa = [];
  if (!bm.length) return out;
  bm.forEach(function(b) { (ktx.siswaBm[b.idRombel] || []).forEach(function(x) { siswa.push(x); }); });
  wbs.forEach(function(w) {
    var c = nilCocokBm_(w, siswa);
    if (!c) return;
    var nn = normNama_(c.nama), on = null, tg = '';
    bm.forEach(function(b) {
      var idU = ktx.ujian[b.idMapel + '|' + jenis];
      if (!idU) return;
      var hk = idU + '|' + b.idRombel + '|' + nn, val = ktx.hasil[hk], t = (ktx.tglH || {})[hk] || '';
      if (val !== undefined && (on === null || t >= tg)) { on = nilBulat_(val); tg = t; }
    });
    if (on !== null) { out[w.id] = on; (out._tgl = out._tgl || {})[w.id] = tg; }
  });
  return out;
}
// Bahan sekali baca untuk satu rombel: nilai manual tidak kosong {kodeMapel|jenis|idWb: {nilai, ket}} + konteks ujian online.
function nxlCtx_(per, idRombel, tNilai) {
  var t = tNilai || absBaca_(NIL.TAB_NILAI, NIL.HDR_NILAI), manual = {};
  for (var i = 1; i < t.v.length; i++) {
    var x = t.v[i];
    if (sTeks_(absNilai_(t, x, 'ROMBEL')).trim() !== String(idRombel)) continue;
    if (sTeks_(absNilai_(t, x, 'TAHUN PELAJARAN')).trim() !== per.tahun || sTeks_(absNilai_(t, x, 'SEMESTER')).trim() !== per.semester) continue;
    var n = sTeks_(absNilai_(t, x, 'NILAI')).trim();
    if (n === '') continue;
    manual[[sTeks_(absNilai_(t, x, 'MAPEL')).trim(), sTeks_(absNilai_(t, x, 'JENIS ASESMEN')).trim(), sTeks_(absNilai_(t, x, 'WARGA BELAJAR')).trim()].join('|')] =
      { nilai: n, ket: sTeks_(absNilai_(t, x, 'KETERANGAN')), tgl: absTgl_(absNilai_(t, x, 'TANGGAL')) };
  }
  return { per: per, manual: manual, ktx: nxlOnlineKtx_(per), kkm: nxlKkm_() };
}
// {idWb: {nilai, ket, sumber: 'manual' | 'online'}} nilai tercatat satu kelas & jenis.
// kunci = true bila nilai >= KKM (dipakai apa adanya); di bawah KKM boleh diperbarui lewat format (remedial).
function nxlTercatat_(ctx, kelas, jenis, wbs) {
  var out = {}, on = nxlOnline_(ctx.ktx, kelas, jenis, wbs), kkm = ctx.kkm === undefined ? nxlKkm_() : ctx.kkm;
  wbs.forEach(function(w) {
    var m = ctx.manual[kelas.kodeMapel + '|' + jenis + '|' + w.id], t = null;
    if (m && on[w.id] !== undefined && !naManualMenang_(m.tgl, (on._tgl || {})[w.id])) m = null;   // v1.161.0: online lebih baru
    if (m) t = { nilai: m.nilai, ket: m.ket, sumber: 'manual' };
    else if (on[w.id] !== undefined) t = { nilai: String(on[w.id]), ket: '', sumber: 'online' };
    if (t) { t.kunci = nxlTerkunci_(t.nilai, kkm); out[w.id] = t; }
  });
  return out;
}
// v1.151.1: KKM dari aturan nilai; nilai tercatat >= KKM terkunci (berlaku untuk ujian dan diskusi).
function nxlKkm_() { try { return Number(nilAturan_().kkm) || 0; } catch (e) { return 0; } }
function nxlTerkunci_(nilai, kkm) {
  var s = String(nilai === undefined || nilai === null ? '' : nilai).trim().replace(',', '.');
  return s !== '' && !isNaN(Number(s)) && Number(s) >= kkm;
}
function nxlSumber_(t) { return t.sumber === 'online' ? 'hasil ujian TH.E-Course' : 'nilai tercatat'; }
// Sebelum menyimpan: buang yang ternyata sudah tercatat (mis. diisi orang lain sejak pratinjau). g: {idRombel, kodeMapel, jenis, ubah}
function nxlSaringKosong_(per, g, ctx) {
  ctx = ctx || nxlCtx_(per, g.idRombel);
  var ids = {};
  g.ubah.forEach(function(u) { ids[u.idWb] = true; });
  var wbs = absWbRombel_(g.idRombel).filter(function(w) { return ids[w.id]; });
  var tc = nxlTercatat_(ctx, { idRombel: g.idRombel, kodeMapel: g.kodeMapel }, g.jenis, wbs), lewat = [];
  var ubah = g.ubah.filter(function(u) { var t = tc[u.idWb]; if (t && t.kunci) { lewat.push(u.nama + ' (sudah tercatat ' + t.nilai + ', di atas KKM)'); return false; } return true; });
  return { ubah: ubah, lewat: lewat };
}

// ---------- pembuat xlsx minimal ----------
function nxlEsc_(s) {
  return String(s === null || s === undefined ? '' : s).replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;').replace(/"/g, '&quot;')
    .replace(/[\u0000-\u0008\u000B\u000C\u000E-\u001F]/g, '');
}
function nxlKol_(i) { var s = ''; i++; while (i > 0) { var m = (i - 1) % 26; s = String.fromCharCode(65 + m) + s; i = Math.floor((i - 1) / 26); } return s; }
// sel: {v, s (indeks gaya), n (angka?)}
function nxlSheetXml_(baris, lebar, gabung) {
  var x = ['<?xml version="1.0" encoding="UTF-8" standalone="yes"?>',
    '<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">',
    '<sheetViews><sheetView workbookViewId="0"><pane ySplit="8" topLeftCell="A9" activePane="bottomLeft" state="frozen"/></sheetView></sheetViews>',
    '<cols>'];
  lebar.forEach(function(w, i) { x.push('<col min="' + (i + 1) + '" max="' + (i + 1) + '" width="' + w + '" customWidth="1"/>'); });
  x.push('</cols><sheetData>');
  baris.forEach(function(r, i) {
    var no = i + 1;
    x.push('<row r="' + no + '">');
    r.forEach(function(c, j) {
      if (!c) return;
      var ref = nxlKol_(j) + no, st = c.s ? ' s="' + c.s + '"' : '';
      if (c.v === '' || c.v === null || c.v === undefined) x.push('<c r="' + ref + '"' + st + '/>');
      else if (c.n) x.push('<c r="' + ref + '"' + st + '><v>' + Number(c.v) + '</v></c>');
      else x.push('<c r="' + ref + '"' + st + ' t="inlineStr"><is><t xml:space="preserve">' + nxlEsc_(c.v) + '</t></is></c>');
    });
    x.push('</row>');
  });
  x.push('</sheetData>');
  x.push('<sheetProtection sheet="1" objects="1" scenarios="1" formatColumns="0" formatRows="0" sort="0" autoFilter="0"/>');
  if (gabung && gabung.length) { x.push('<mergeCells count="' + gabung.length + '">'); gabung.forEach(function(g) { x.push('<mergeCell ref="' + g + '"/>'); }); x.push('</mergeCells>'); }
  x.push('</worksheet>');
  return x.join('');
}
function nxlStylesXml_(warna) {
  // gaya: 0 biasa, 1 judul (putih tebal di atas warna jenis), 2 label tebal, 3 kepala tabel, 4 data terkunci,
  //       5 isian (kuning, tidak terkunci), 6 teks kecil miring, 7 isian angka (kuning, tidak terkunci)
  return '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>' +
    '<styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">' +
    '<fonts count="4"><font><sz val="11"/><name val="Calibri"/></font><font><b/><sz val="14"/><color rgb="FFFFFFFF"/><name val="Calibri"/></font>' +
    '<font><b/><sz val="11"/><name val="Calibri"/></font><font><i/><sz val="10"/><color rgb="FF555555"/><name val="Calibri"/></font></fonts>' +
    '<fills count="5"><fill><patternFill patternType="none"/></fill><fill><patternFill patternType="gray125"/></fill>' +
    '<fill><patternFill patternType="solid"><fgColor rgb="' + warna + '"/><bgColor indexed="64"/></patternFill></fill>' +
    '<fill><patternFill patternType="solid"><fgColor rgb="FFFFF7CC"/><bgColor indexed="64"/></patternFill></fill>' +
    '<fill><patternFill patternType="solid"><fgColor rgb="FFE5E7EB"/><bgColor indexed="64"/></patternFill></fill></fills>' +
    '<borders count="2"><border><left/><right/><top/><bottom/><diagonal/></border>' +
    '<border><left style="thin"><color rgb="FF999999"/></left><right style="thin"><color rgb="FF999999"/></right><top style="thin"><color rgb="FF999999"/></top><bottom style="thin"><color rgb="FF999999"/></bottom><diagonal/></border></borders>' +
    '<cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs>' +
    '<cellXfs count="8">' +
    '<xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/>' +
    '<xf numFmtId="0" fontId="1" fillId="2" borderId="0" xfId="0" applyFont="1" applyFill="1"/>' +
    '<xf numFmtId="0" fontId="2" fillId="0" borderId="0" xfId="0" applyFont="1"/>' +
    '<xf numFmtId="0" fontId="2" fillId="4" borderId="1" xfId="0" applyFont="1" applyFill="1" applyBorder="1"/>' +
    '<xf numFmtId="49" fontId="0" fillId="0" borderId="1" xfId="0" applyNumberFormat="1" applyBorder="1"/>' +
    '<xf numFmtId="49" fontId="0" fillId="3" borderId="1" xfId="0" applyNumberFormat="1" applyFill="1" applyBorder="1" applyProtection="1"><protection locked="0"/></xf>' +
    '<xf numFmtId="0" fontId="3" fillId="0" borderId="0" xfId="0" applyFont="1"/>' +
    '<xf numFmtId="0" fontId="0" fillId="3" borderId="1" xfId="0" applyFill="1" applyBorder="1" applyProtection="1"><protection locked="0"/></xf>' +
    '</cellXfs><cellStyles count="1"><cellStyle name="Normal" xfId="0" builtinId="0"/></cellStyles></styleSheet>';
}
function nxlZip_(namaLembar, sheetXml, stylesXml, namaBerkas) {
  var b = function(nama, isi) { return Utilities.newBlob(isi, 'application/xml', nama); };
  var ct = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?><Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">' +
    '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/>' +
    '<Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>' +
    '<Override PartName="/xl/worksheets/sheet1.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>' +
    '<Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/></Types>';
  var rels = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">' +
    '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/></Relationships>';
  var wb = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?><workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">' +
    '<sheets><sheet name="' + nxlEsc_(namaLembar) + '" sheetId="1" r:id="rId1"/></sheets></workbook>';
  var wbRels = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">' +
    '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet1.xml"/>' +
    '<Relationship Id="rId2" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/></Relationships>';
  return Utilities.zip([b('[Content_Types].xml', ct), b('_rels/.rels', rels), b('xl/workbook.xml', wb), b('xl/_rels/workbook.xml.rels', wbRels),
    b('xl/worksheets/sheet1.xml', sheetXml), b('xl/styles.xml', stylesXml)], namaBerkas);
}

// ---------- endpoint: unduh format ----------
// d: {idRombel, kodeMapel, jenis}
function waStafNilaiFormat(token, d) {
  var p = stafDariToken_(token);
  nxlPakaiUnit_(p, d);
  d = d || {};
  var jenis = nxlJenis_(d.jenis), kelas = nxlKelas_(p, d.idRombel, d.kodeMapel), per = nilPeriode_();
  var f = nxlFormatBuat_(p, kelas, jenis, per);
  if (NXL_BELUM_ && !f.jumlah) throw new Error('Semua siswa ' + kelas.namaMapel + ' ' + kelas.namaRombel + ' sudah punya nilai ' + jenis + ' di atas KKM. Tidak ada format yang perlu diisi.');
  try { catat_(p.peran, kelas.idRombel, p.nama, 'Unduh format nilai ' + jenis, kelas.namaMapel + ' ' + kelas.namaRombel, 'OK'); } catch (e) {}
  return { nama: f.nama, b64: Utilities.base64Encode(f.blob.getBytes()), jumlah: f.jumlah, ku: f.ku };
}
// Satu file format nilai (.xlsx) untuk satu kelas (rombel x mapel). tNilai = tab NILAI yang sudah dibaca (opsional, untuk unduh per rombel).
function nxlFormatBuat_(p, kelas, jenis, per, ctx) {
  var wbs = nxlWb_(p, kelas), ku = typeof nuKoord_ === 'function' && nuKoord_(p);
  ctx = ctx || nxlCtx_(per, kelas.idRombel);
  var tc = nxlTercatat_(ctx, kelas, jenis, wbs), ada = nxlTimpaUnit_(p, {}, kelas, jenis, per);   // ada = unggahan koordinator yang menunggu
  if (NXL_BELUM_) wbs = wbs.filter(function(w) { return !(tc[w.id] && tc[w.id].kunci); });   // v1.165.0: hanya nilai kosong / di bawah KKM
  var cat = {};
  try { cat = nuCatatanXlsx_(per, kelas, jenis, wbs); } catch (eCat) {}   // v1.140.0: kolom CATATAN UNIT
  var label = NXL.LABEL[jenis], judulNilai = jenis === 'Lainnya' ? 'NILAI UJIAN LAINNYA' : 'NILAI ' + jenis;
  var baris = [
    [{ v: 'FORMAT ' + judulNilai + ' — hanya untuk ' + label + (ku ? ' · KOORDINATOR UNIT ' + nuUnitKu_(p).nama.toUpperCase() : nxlLabelUnit_()), s: 1 }, { v: '', s: 1 }, { v: '', s: 1 }, { v: '', s: 1 }, { v: '', s: 1 }, { v: '', s: 1 }, { v: '', s: 1 }],
    [{ v: 'Mata pelajaran', s: 2 }, { v: kelas.namaMapel }, null, { v: 'Rombel', s: 2 }, { v: kelas.namaRombel }],
    [{ v: 'Periode', s: 2 }, { v: 'Semester ' + per.semester + ' ' + per.tahun }, null, { v: 'Jenis nilai', s: 2 }, { v: label }],
    [{ v: 'Kode format', s: 2 }, { v: nxlKode_(jenis, kelas, per) }],
    [{ v: 'Isi kolom NILAI (0–100, kuning) yang masih kosong atau di bawah KKM. Nilai yang sudah tercatat dan mencapai KKM (termasuk hasil ujian TH.E-Course / masa ujian) terkunci dan tetap dipakai. Jangan ubah ID WB, baris 1–8, atau nama lembar.', s: 6 }],
    [{ v: ku ? 'Nilai dari Koordinator Unit BELUM sah sampai dikonfirmasi tutor pengampu. Saat mengunggah, lampirkan foto bukti (hasil tugas / lembar penilaian).'
      : 'Saat mengunggah, pilih jenis "' + label + '". Bila jenis yang dipilih berbeda dengan file ini, unggahan ditolak.', s: 6 }],
    [],
    [{ v: 'NO', s: 3 }, { v: 'ID WB', s: 3 }, { v: 'NISN', s: 3 }, { v: 'NAMA', s: 3 }, { v: judulNilai, s: 3 }, { v: 'KETERANGAN', s: 3 }, { v: 'CATATAN UNIT', s: 3 }]
  ];
  wbs.forEach(function(w, i) {
    var t0 = tc[w.id], t = t0 && t0.kunci ? t0 : null, a = t || ada[w.id] || t0 || {}, n = String(a.nilai || '').trim(), ok = n !== '' && !isNaN(Number(n));
    var catatan = [t0 ? (t ? 'Tercatat: ' : 'Di bawah KKM, boleh diperbarui: ') + nxlSumber_(t0) : '', cat[w.id] || ''].filter(String).join(' · ');
    baris.push([{ v: i + 1, n: true, s: 4 }, { v: w.id, s: 4 }, { v: w.nisn, s: 4 }, { v: w.nama, s: 4 },
      t ? { v: ok ? Number(n) : n, n: ok, s: 4 } : (ok ? { v: Number(n), n: true, s: 7 } : { v: '', s: 7 }), { v: a.ket || '', s: t ? 4 : 5 }, { v: catatan, s: 4 }]);
  });
  var namaLembar = (jenis === 'Lainnya' ? 'NILAI UJIAN LAINNYA' : 'NILAI ' + jenis);
  var aman = function(s) { return String(s || '').replace(/[^A-Za-z0-9]+/g, '_').replace(/^_+|_+$/g, ''); };
  var nama = 'Nilai_' + (jenis === 'Lainnya' ? 'UjianLainnya' : jenis) + '_' + aman(kelas.namaMapel) + '_' + aman(kelas.namaRombel) + '_' + per.semester + '_' + per.tahun.replace('/', '-') + '.xlsx';
  var blob = nxlZip_(namaLembar, nxlSheetXml_(baris, [5, 14, 14, 34, 16, 30, 46], ['A1:G1']), nxlStylesXml_(NXL.WARNA[jenis]), nama);
  return { nama: nama, blob: blob, jumlah: wbs.length, ku: ku, tercatat: Object.keys(tc).length };
}

// ---------- endpoint: unduh format SEMUA MAPEL satu rombel (v1.145.0) ----------
// Hanya untuk efisiensi: hasilnya satu .zip berisi satu .xlsx per mapel (isi & kode format sama persis dengan unduh per mapel),
// jadi unggah tetap per mapel seperti biasa. d: {idRombel, jenis}
function waStafNilaiFormatRombel(token, d) {
  var p = stafDariToken_(token);
  nxlPakaiUnit_(p, d);
  d = d || {};
  var jenis = nxlJenis_(d.jenis), idRombel = String(d.idRombel || '').trim(), per = nilPeriode_();
  var ku = typeof nuKoord_ === 'function' && nuKoord_(p);
  if (!idRombel) throw new Error('Pilih rombel.');
  if (!ku && !nilPeran_(p).input) throw new Error('Peran Anda tidak dapat menginput nilai.');
  var kelas = (ku ? nuKelasKu_(p) : nilKelasBoleh_(p)).filter(function(k) { return String(k.idRombel) === idRombel; });
  if (!kelas.length) throw new Error(ku ? 'Rombel ini tidak punya siswa di unit Anda.' : 'Tidak ada mapel di rombel ini yang dapat Anda nilai.');
  kelas.sort(function(a, b) { return String(a.namaMapel).localeCompare(String(b.namaMapel), 'id', { numeric: true }); });
  var ctx = nxlCtx_(per, idRombel), berkas = [], dipakai = {}, daftar = [];
  kelas.forEach(function(k) {
    var f = nxlFormatBuat_(p, k, jenis, per, ctx), nama = f.nama, i = 2;
    if (NXL_BELUM_ && !f.jumlah) return;   // v1.165.0: mapel yang semua siswanya sudah tuntas tidak ikut
    while (dipakai[nama]) nama = f.nama.replace(/\.xlsx$/, '_' + (i++) + '.xlsx');
    dipakai[nama] = 1;
    f.blob.setName(nama);
    berkas.push(f.blob);
    daftar.push({ mapel: k.namaMapel, siswa: f.jumlah });
  });
  if (!berkas.length) throw new Error('Semua siswa di rombel ini sudah punya nilai ' + jenis + ' di atas KKM untuk semua mapel. Tidak ada format yang perlu diisi.');
  var aman = function(s) { return String(s || '').replace(/[^A-Za-z0-9]+/g, '_').replace(/^_+|_+$/g, ''); };
  var nama = 'Nilai_' + (jenis === 'Lainnya' ? 'UjianLainnya' : jenis) + '_' + aman(kelas[0].namaRombel) + '_SemuaMapel_' + per.semester + '_' + per.tahun.replace('/', '-') + '.zip';
  var zip = Utilities.zip(berkas, nama);
  try { catat_(p.peran, idRombel, p.nama, 'Unduh format nilai ' + jenis + ' per rombel', kelas[0].namaRombel + ' (' + kelas.length + ' mapel)', 'OK'); } catch (e) {}
  return { nama: nama, b64: Utilities.base64Encode(zip.getBytes()), mapel: daftar.length, daftar: daftar, ku: ku };
}

// ---------- endpoint: unggah -> pratinjau ----------
// d: {idRombel, kodeMapel, jenis (dipilih tutor), b64}
function waStafNilaiUnggahPratinjau(token, d) {
  var p = stafDariToken_(token);
  d = d || {};
  var jenis = nxlJenis_(d.jenis), kelas = nxlKelas_(p, d.idRombel, d.kodeMapel), per = nilPeriode_();
  var bytes = Utilities.base64Decode(String(d.b64 || ''));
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
  var baris = dpkBacaSheet_(peta[namaSheet].getDataAsString('UTF-8'), ss);

  // 1) kode format + tanda tangan
  var kode = '';
  for (var i = 0; i < Math.min(baris.length, 12); i++) {
    var r = baris[i] || [];
    for (var j = 0; j < r.length - 1; j++) if (String(r[j]).trim().toUpperCase() === 'KODE FORMAT') { kode = String(r[j + 1] || '').trim(); break; }
    if (kode) break;
  }
  if (!kode) throw new Error('Kode format tidak ditemukan. Pakai format yang diunduh dari aplikasi (tombol "Unduh format"), jangan file buatan sendiri.');
  var b = kode.split('|');
  if (b.length !== 7 || b[0] !== NXL.VERSI || nxlTandaTangan_(b.slice(0, 6)) !== b[6]) {
    throw new Error('Kode format di file ini tidak sah atau sudah diubah. Unduh ulang format dari aplikasi.');
  }
  var fJenis = b[1], fRombel = b[2], fMapel = b[3], fTahun = b[4], fSmt = b[5];
  // 2) jenis pilihan tutor harus sama dengan jenis di file
  if (fJenis !== jenis) {
    throw new Error('SALAH JENIS: file ini adalah format ' + NXL.LABEL[fJenis] + ', tetapi Anda memilih ' + NXL.LABEL[jenis] +
      '. Tidak ada nilai yang disimpan. Pilih jenis yang sesuai dengan file, atau unduh format ' + NXL.LABEL[jenis] + '.');
  }
  // 3) kelas & periode
  if (fRombel !== kelas.idRombel || fMapel !== kelas.kodeMapel) {
    throw new Error('File ini untuk kelas lain (bukan ' + kelas.namaMapel + ' · ' + kelas.namaRombel + '). Tidak ada nilai yang disimpan.');
  }
  if (fTahun !== per.tahun || fSmt !== per.semester) {
    throw new Error('File ini untuk Semester ' + fSmt + ' ' + fTahun + ', bukan semester berjalan (' + per.semester + ' ' + per.tahun + '). Unduh format terbaru.');
  }
  // 4) tabel nilai
  var hdr = -1, kId = -1, kNilai = -1, kKet = -1;
  for (var h = 0; h < Math.min(baris.length, 20); h++) {
    var rr = (baris[h] || []).map(function(x) { return String(x).trim().toUpperCase(); });
    if (rr.indexOf('ID WB') >= 0) {
      hdr = h; kId = rr.indexOf('ID WB'); kKet = rr.indexOf('KETERANGAN');
      rr.forEach(function(x, k) { if (kNilai < 0 && /^NILAI\b/.test(x)) kNilai = k; });
      break;
    }
  }
  if (hdr < 0 || kNilai < 0) throw new Error('Tabel nilai (kolom ID WB dan NILAI) tidak ditemukan di file.');
  var wbs = {}, urut = [], ku = typeof nuKoord_ === 'function' && nuKoord_(p);
  nxlWb_(p, kelas).forEach(function(w) { wbs[w.id] = w; urut.push(w.id); });
  var tc = nxlTercatat_(nxlCtx_(per, kelas.idRombel), kelas, jenis, urut.map(function(id) { return wbs[id]; })), tetap = 0;
  var ada = nxlTimpaUnit_(p, {}, kelas, jenis, per), at = nilAturan_();
  var hk = nilHadirKelas_(per, kelas.idRombel + '|' + kelas.kodeMapel);
  var dis = nilDisBaca_(per);
  var ubah = [], sama = 0, kosong = 0, ditolak = [], dilihat = {};
  for (var x = hdr + 1; x < baris.length; x++) {
    var row = baris[x] || [], id = String(row[kId] || '').trim();
    if (!id) continue;
    var w = wbs[id];
    if (!w) { ditolak.push('Baris ' + (x + 1) + ': ID ' + id + (ku ? ' bukan siswa aktif unit Anda di rombel ini' : ' bukan warga belajar aktif di rombel ini')); continue; }
    if (dilihat[id]) { ditolak.push('Baris ' + (x + 1) + ': ' + w.nama + ' muncul dua kali'); continue; }
    dilihat[id] = true;
    var s = String(row[kNilai] === undefined ? '' : row[kNilai]).trim().replace(',', '.');
    var tcw = tc[id];
    if (tcw && tcw.kunci) {   // v1.151.1: nilai tercatat >= KKM tidak diubah lewat format
      if (s === '' || Number(s) === Number(tcw.nilai)) tetap++;
      else ditolak.push(w.nama + ': sudah tercatat ' + tcw.nilai + ' (' + nxlSumber_(tcw) + ', mencapai KKM), tidak diubah.');
      continue;
    }
    if (s === '') { kosong++; continue; }
    var n = Number(s);
    if (isNaN(n) || n < 0 || n > 100) { ditolak.push(w.nama + ': nilai "' + row[kNilai] + '" tidak sah (harus 0–100)'); continue; }
    // v1.93.1: kehadiran di bawah syarat TIDAK lagi menolak nilai: tetap disimpan, tetapi disembunyikan dari siswa
    // (Kartu Pencapaian) sampai kehadiran memenuhi syarat atau ada dispensasi KS.
    var sembunyi = '';
    if (jenis !== 'Lainnya' && at.blokir) {
      var gh = hk.gabung(w.id);   // kehadiran gabungan TH.E-Course + tatap muka
      if (gh.total && gh.persen < at.syaratHadir && !nilDisCari_(dis, w.id, kelas.idRombel, kelas.kodeMapel, jenis)) sembunyi = ' (kehadiran ' + gh.persen + '%: disimpan, tidak ditampilkan ke siswa)';
    }
    var nb = String(nilBulat_(n)), lama = (ada[id] || tcw || {}).nilai || '', ket = kKet >= 0 ? String(row[kKet] || '').slice(0, 200) : '';
    if (lama !== '' && Number(lama) === Number(nb) && ((ada[id] || tcw || {}).ket || '') === ket) { sama++; continue; }
    ubah.push({ idWb: id, nama: w.nama + sembunyi, lama: lama, baru: nb, ket: ket, disembunyikan: !!sembunyi });
  }
  var kunci = Utilities.getUuid().replace(/-/g, '');
  CacheService.getScriptCache().put('nxl_' + kunci, JSON.stringify({ oleh: p.id, idRombel: kelas.idRombel, kodeMapel: kelas.kodeMapel, jenis: jenis, tahun: per.tahun, semester: per.semester, ubah: ubah, ku: ku }), NXL.CACHE_DETIK);
  return { ku: ku,
    kunci: kunci, jenis: jenis, label: NXL.LABEL[jenis], mapel: kelas.namaMapel, rombel: kelas.namaRombel, periode: 'Semester ' + per.semester + ' ' + per.tahun,
    ubah: ubah, timpa: ubah.filter(function(u) { return u.lama !== ''; }).length, sama: sama + tetap, tercatat: tetap, kosong: kosong, ditolak: ditolak
  };
}

// ---------- endpoint: terapkan hasil pratinjau ----------
function waStafNilaiUnggahTerapkan(token, kunci) {
  var p = stafDariToken_(token);
  var c = CacheService.getScriptCache(), mentah = c.get('nxl_' + String(kunci || ''));
  if (!mentah) throw new Error('Pratinjau sudah kedaluwarsa (lebih dari 20 menit). Unggah ulang file nilainya.');
  var d = JSON.parse(mentah);
  if (d.oleh !== p.id) throw new Error('Pratinjau ini dibuat oleh akun lain.');
  if (d.ku) throw new Error('Nilai Koordinator Unit dikirim ke tutor pengampu untuk dikonfirmasi (menu Nilai Unit).');
  var per = nilPeriode_();
  if (d.tahun !== per.tahun || d.semester !== per.semester) throw new Error('Semester berjalan sudah berganti. Unggah ulang file nilainya.');
  var sk = nxlSaringKosong_(per, d);
  if (!sk.ubah.length) return { sukses: true, tersimpan: 0, ditolak: sk.lewat };
  var h = waStafNilaiInput(token, { idRombel: d.idRombel, kodeMapel: d.kodeMapel, jenis: d.jenis, nilai: sk.ubah.map(function(u) { return { idWb: u.idWb, nilai: u.baru, ket: u.ket }; }) });
  h.ditolak = (h.ditolak || []).concat(sk.lewat);
  c.remove('nxl_' + String(kunci));
  try { catat_(p.peran, d.idRombel, p.nama, 'Unggah nilai ' + d.jenis + ' (xlsx)', d.kodeMapel + ': ' + h.tersimpan + ' nilai', 'OK'); } catch (e) {}
  return h;
}
