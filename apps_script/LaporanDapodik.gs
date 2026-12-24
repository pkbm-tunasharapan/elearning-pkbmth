// ============================================================================
// LAPORAN DATA INDUK vs DAPODIK (v1.98.1) - BACA SAJA, tidak mengubah data apa pun
// Admin mengunggah ekspor "Daftar Peserta Didik" (.xlsx) dari Dapodik (acuan data yang sah).
// Dicocokkan dengan WARGA BELAJAR (Data Induk) memakai dpkBandingkan_ (NIK -> NISN -> nama + tanggal lahir):
//  A. Ada di Data Induk (aktif) tetapi TIDAK ada di Dapodik
//  B. Ada di Dapodik tetapi TIDAK ada di Data Induk
//  C. Ada di keduanya tetapi isinya BERBEDA (kolom, nilai Data Induk, nilai Dapodik)
// Hasil: ringkasan + daftar lengkap + file Excel (4 lembar) sebagai lembar kerja perbaikan di Dapodik.
// ============================================================================
function waAdminDapodikLaporan(token, b64, namaFile) {
  var p = wajibAdmin_(token);
  var sumber = dpkSumber_(b64, namaFile), pd = sumber.pd;   // b64 null = kiriman terakhir (DapodikKirim.gs)
  namaFile = sumber.namaFile;
  var d = dpkDataSim_();
  var h = dpkBandingkan_(pd, d.sim, d.rombelSim);
  var perId = {};
  d.sim.forEach(function(s) { perId[s.baris] = s; });
  // alamat: kolom ALAMAT Data Induk, bila kosong dari tab BIODATA WB
  var bio = {};
  try {
    var tb = bioBaca_();
    for (var i = 1; i < tb.v.length; i++) {
      var g = function(n) { return sTeks_(absNilai_(tb, tb.v[i], n)).trim(); };
      var al = [g('ALAMAT'), g('RT') ? 'RT ' + g('RT') : '', g('RW') ? 'RW ' + g('RW') : '', g('DUSUN'), g('KELURAHAN'), g('KECAMATAN')].filter(String).join(', ');
      if (g('ID WB') && al) bio[g('ID WB')] = al;
    }
  } catch (eB) {}
  var hanyaInduk = h.hilang.map(function(x) {
    var s = perId[x.baris] || {}, alamat = '';
    try { alamat = sTeks_(absNilai_(d.t, d.t.v[x.baris - 1], 'ALAMAT')).trim(); } catch (eA) {}
    return { id: x.id, nama: x.nama, nik: s.nik || '', nisn: s.nisn || '', rombel: x.rombel || '', alamat: alamat || bio[x.id] || '', tgl: s.tgl || '', jk: s.jk || '' };
  }).sort(function(a, b) { return (a.rombel + a.nama).localeCompare(b.rombel + b.nama, 'id', { numeric: true }); });
  var hanyaDapodik = h.baru.map(function(b) {
    return { nama: b.pd.nama, nisn: b.pd.nisn, nik: b.pd.nik, tgl: b.pd.tgl, jk: b.pd.jk, tempat: b.pd.tempat, rombel: b.pd.rombel, nipd: b.pd.nipd };
  }).sort(function(a, b) { return (a.rombel + a.nama).localeCompare(b.rombel + b.nama, 'id', { numeric: true }); });
  var berbeda = h.berubah.map(function(b) {
    var s = perId[b.baris] || {};
    return { id: b.id, nama: b.nama, rombel: d.rombelSim[s.rombel] || s.rombel || '', nisn: s.nisn || '',
      beda: b.ubah.filter(function(u) { return u.kolom !== 'STATUS'; }).map(function(u) { return { label: u.label, induk: String(u.lama || ''), dapodik: String(u.baru || '') }; }),
      nonaktif: b.ubah.some(function(u) { return u.kolom === 'STATUS'; }) };
  }).filter(function(x) { return x.beda.length || x.nonaktif; })
    .sort(function(a, b) { return (a.rombel + a.nama).localeCompare(b.rombel + b.nama, 'id', { numeric: true }); });
  var ringkas = {
    dapodik: pd.length,
    induk: d.sim.filter(function(s) { return s.status === 'Aktif' || !s.status; }).length,
    sama: h.sama, hanyaInduk: hanyaInduk.length, hanyaDapodik: hanyaDapodik.length, berbeda: berbeda.length,
    rombelTakDikenal: h.rombelBaru
  };
  var waktu = absWaktu_();
  var berkas = dlXlsx_([
    { nama: 'Ringkasan', lebar: [44, 14], judul: 'Laporan Data Induk vs Dapodik', kepala: ['Keterangan', 'Jumlah'], baris: [
      ['File Dapodik', String(namaFile || '-')], ['Dibuat', waktu + ' oleh ' + p.nama],
      ['Peserta didik di Dapodik', ringkas.dapodik], ['Warga belajar aktif di Data Induk', ringkas.induk], ['Sudah sama', ringkas.sama],
      ['A. Ada di Data Induk, belum ada di Dapodik', ringkas.hanyaInduk], ['B. Ada di Dapodik, tidak ada di Data Induk', ringkas.hanyaDapodik],
      ['C. Ada di keduanya, data berbeda', ringkas.berbeda],
      ['Rombel Dapodik yang tidak dikenal di Data Induk', ringkas.rombelTakDikenal.join(', ') || '-'],
      ['Catatan', 'Dapodik adalah acuan. Gunakan lembar A, B, C untuk memeriksa dan memperbaiki data di Dapodik.']] },
    { nama: 'A Belum di Dapodik', lebar: [5, 34, 20, 14, 16, 50, 28], judul: 'A. Ada di Data Induk (aktif) tetapi belum ada di Dapodik',
      kepala: ['No', 'Nama', 'NIK', 'NISN', 'Rombel', 'Alamat', 'Tindak lanjut di Dapodik'],
      baris: hanyaInduk.map(function(x, i) { return [i + 1, x.nama, x.nik, x.nisn, x.rombel, x.alamat, '']; }) },
    { nama: 'B Hanya di Dapodik', lebar: [5, 34, 14, 18, 12, 5, 16, 16, 30], judul: 'B. Ada di Dapodik tetapi tidak ada di Data Induk',
      kepala: ['No', 'Nama', 'NISN', 'NIK', 'Tgl lahir', 'JK', 'Tempat lahir', 'Rombel Dapodik', 'Tindak lanjut'],
      baris: hanyaDapodik.map(function(x, i) { return [i + 1, x.nama, x.nisn, x.nik, x.tgl, x.jk, x.tempat, x.rombel, '']; }) },
    { nama: 'C Data Berbeda', lebar: [5, 34, 16, 18, 30, 30, 28], judul: 'C. Ada di keduanya, data berbeda (satu baris per kolom yang berbeda)',
      kepala: ['No', 'Nama (Data Induk)', 'Rombel', 'Kolom', 'Data Induk', 'Dapodik', 'Tindak lanjut'],
      baris: (function() {
        var out = [], no = 0;
        berbeda.forEach(function(x) {
          no++;
          x.beda.forEach(function(u, j) { out.push([j ? '' : no, j ? '' : x.nama, j ? '' : x.rombel, u.label, u.induk, u.dapodik, '']); });
          if (x.nonaktif) out.push([x.beda.length ? '' : no, x.beda.length ? '' : x.nama, x.beda.length ? '' : x.rombel, 'Status', 'Nonaktif', 'Masih terdaftar', '']);
        });
        return out;
      })() }
  ], 'Laporan_DataInduk_vs_Dapodik_' + Utilities.formatDate(new Date(), absTz_(), 'yyyyMMdd_HHmm') + '.xlsx');
  catat_(p.peran, '-', p.nama, 'Laporan Data Induk vs Dapodik', 'A ' + ringkas.hanyaInduk + ', B ' + ringkas.hanyaDapodik + ', C ' + ringkas.berbeda, 'OK');
  return { ringkas: ringkas, hanyaInduk: hanyaInduk, hanyaDapodik: hanyaDapodik, berbeda: berbeda, dibuat: waktu, oleh: p.nama,
    namaFile: String(namaFile || ''), xlsx: { nama: berkas.getName(), b64: Utilities.base64Encode(berkas.getBytes()) } };
}

// ---------- xlsx sederhana beberapa lembar (tanpa proteksi) ----------
// lembar: [{nama, judul, kepala: [..], baris: [[..]], lebar: [..]}]
function dlXlsx_(lembar, namaBerkas) {
  var esc = function(s) { return nxlEsc_(s); };
  var sheetXml = function(l) {
    var x = ['<?xml version="1.0" encoding="UTF-8" standalone="yes"?>',
      '<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">',
      '<sheetViews><sheetView workbookViewId="0"><pane ySplit="3" topLeftCell="A4" activePane="bottomLeft" state="frozen"/></sheetView></sheetViews><cols>'];
    (l.lebar || []).forEach(function(w, i) { x.push('<col min="' + (i + 1) + '" max="' + (i + 1) + '" width="' + w + '" customWidth="1"/>'); });
    x.push('</cols><sheetData>');
    var semua = [[{ v: l.judul || l.nama, s: 1 }], [], l.kepala.map(function(k) { return { v: k, s: 2 }; })]
      .concat(l.baris.map(function(r) { return r.map(function(v) { return { v: v, s: 3, n: typeof v === 'number' }; }); }));
    semua.forEach(function(r, i) {
      x.push('<row r="' + (i + 1) + '">');
      r.forEach(function(c, j) {
        var ref = nxlKol_(j) + (i + 1), st = c.s ? ' s="' + c.s + '"' : '';
        if (c.v === '' || c.v === null || c.v === undefined) x.push('<c r="' + ref + '"' + st + '/>');
        else if (c.n) x.push('<c r="' + ref + '"' + st + '><v>' + Number(c.v) + '</v></c>');
        else x.push('<c r="' + ref + '"' + st + ' t="inlineStr"><is><t xml:space="preserve">' + esc(c.v) + '</t></is></c>');
      });
      x.push('</row>');
    });
    x.push('</sheetData>');
    if (l.baris.length) x.push('<autoFilter ref="A3:' + nxlKol_(l.kepala.length - 1) + (l.baris.length + 3) + '"/>');
    x.push('</worksheet>');
    return x.join('');
  };
  var gaya = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?><styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">' +
    '<fonts count="3"><font><sz val="11"/><name val="Calibri"/></font><font><b/><sz val="13"/><name val="Calibri"/></font><font><b/><sz val="11"/><name val="Calibri"/></font></fonts>' +
    '<fills count="3"><fill><patternFill patternType="none"/></fill><fill><patternFill patternType="gray125"/></fill>' +
    '<fill><patternFill patternType="solid"><fgColor rgb="FFE5E7EB"/><bgColor indexed="64"/></patternFill></fill></fills>' +
    '<borders count="2"><border><left/><right/><top/><bottom/><diagonal/></border>' +
    '<border><left style="thin"><color rgb="FF999999"/></left><right style="thin"><color rgb="FF999999"/></right><top style="thin"><color rgb="FF999999"/></top><bottom style="thin"><color rgb="FF999999"/></bottom><diagonal/></border></borders>' +
    '<cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs><cellXfs count="4">' +
    '<xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/>' +
    '<xf numFmtId="0" fontId="1" fillId="0" borderId="0" xfId="0" applyFont="1"/>' +
    '<xf numFmtId="0" fontId="2" fillId="2" borderId="1" xfId="0" applyFont="1" applyFill="1" applyBorder="1"/>' +
    '<xf numFmtId="49" fontId="0" fillId="0" borderId="1" xfId="0" applyNumberFormat="1" applyBorder="1"/>' +
    '</cellXfs><cellStyles count="1"><cellStyle name="Normal" xfId="0" builtinId="0"/></cellStyles></styleSheet>';
  var b = function(nama, isi) { return Utilities.newBlob(isi, 'application/xml', nama); };
  var ct = ['<?xml version="1.0" encoding="UTF-8" standalone="yes"?><Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">',
    '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/>',
    '<Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>',
    '<Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/>'];
  var wbS = [], wbR = [], file = [];
  lembar.forEach(function(l, i) {
    var n = i + 1;
    ct.push('<Override PartName="/xl/worksheets/sheet' + n + '.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>');
    wbS.push('<sheet name="' + esc(String(l.nama).slice(0, 31)) + '" sheetId="' + n + '" r:id="rId' + n + '"/>');
    wbR.push('<Relationship Id="rId' + n + '" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet' + n + '.xml"/>');
    file.push(b('xl/worksheets/sheet' + n + '.xml', sheetXml(l)));
  });
  ct.push('</Types>');
  var idGaya = lembar.length + 1;
  wbR.push('<Relationship Id="rId' + idGaya + '" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/>');
  var defNames = lembar.map(function(l, i) {
    return l.baris.length ? '<definedName name="_xlnm._FilterDatabase" localSheetId="' + i + '" hidden="1">\'' + esc(String(l.nama).slice(0, 31)) + '\'!$A$3:$' + nxlKol_(l.kepala.length - 1) + '$' + (l.baris.length + 3) + '</definedName>' : '';
  }).join('');
  var wb = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?><workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">' +
    '<sheets>' + wbS.join('') + '</sheets>' + (defNames ? '<definedNames>' + defNames + '</definedNames>' : '') + '</workbook>';
  var rels = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">' +
    '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/></Relationships>';
  var wbRels = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">' + wbR.join('') + '</Relationships>';
  return Utilities.zip([b('[Content_Types].xml', ct.join('')), b('_rels/.rels', rels), b('xl/workbook.xml', wb), b('xl/_rels/workbook.xml.rels', wbRels), b('xl/styles.xml', gaya)].concat(file), namaBerkas);
}
