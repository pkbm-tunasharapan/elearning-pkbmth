// ============================================================================
// CETAK DATA SISWA (v1.102.0)
//  - Formulir pendaftaran per siswa (pelengkap berkas pendaftaran)
//  - Lembar Data Induk per siswa
//  - Daftar Data Induk (siswa terpilih / tersaring di layar Data Induk)
// Data dari WARGA BELAJAR + BIODATA WB (+ data formulir pendaftaran referral bila ada). Cap & ttd KS otomatis.
// ============================================================================
function csSiswa_(ids) {
  var mau = {};
  ids.forEach(function(x) { mau[String(x)] = true; });
  var rb = honProgramRombel_(), out = {}, lab = null, unitNama = {};
  try { lab = ubPetaSiswa_(); ubUnit_().forEach(function(u) { unitNama[u.id] = u.nama; }); } catch (eU) {}
  var w = absBaca_('WARGA BELAJAR');
  var g = function(r, h) { return sTeks_(absNilai_(w, r, h)).trim(); };
  for (var i = 1; i < w.v.length; i++) {
    var r = w.v[i], id = g(r, 'ID WB');
    if (!id || !mau[id]) continue;
    var idR = g(r, 'ROMBEL'), un = lab ? (ubUnitEf_(id, lab) || '') : '';
    out[id] = { id: id, nama: g(r, 'NAMA WB'), nisn: g(r, 'NISN'), nik: g(r, 'NIK'), jk: g(r, 'JENIS KELAMIN'), tempatLahir: g(r, 'TEMPAT LAHIR'),
      tglLahir: absTgl_(absNilai_(w, r, 'TANGGAL LAHIR')), rombel: rb[idR] ? rb[idR].nama : idR, program: rb[idR] ? rb[idR].program : '', status: g(r, 'STATUS') || 'Aktif',
      hp: g(r, 'NO HP') || g(r, 'HP'), email: g(r, 'EMAIL'), ket: g(r, 'KETERANGAN'), unit: un ? (unitNama[un] || un) : '',
      agama: g(r, 'AGAMA'), alamat: g(r, 'ALAMAT'), ayah: g(r, 'NAMA AYAH'), ibu: g(r, 'NAMA IBU'), wali: g(r, 'NAMA WALI'), sekolahAsal: g(r, 'SEKOLAH ASAL') };
  }
  var b = bioBaca_();
  for (var j = 1; j < b.v.length; j++) {
    var y = b.v[j], s = out[sTeks_(absNilai_(b, y, 'ID WB')).trim()];
    if (!s) continue;
    var h = function(k) { return sTeks_(absNilai_(b, y, k)).trim(); };
    var al = [h('ALAMAT'), h('RT') || h('RW') ? 'RT ' + (h('RT') || '-') + '/RW ' + (h('RW') || '-') : '', h('DUSUN'), h('KELURAHAN'), h('KECAMATAN'), h('KODE POS')].filter(String).join(', ');
    if (al) s.alamat = al;
    s.agama = h('AGAMA') || s.agama; s.hp = s.hp || h('HP'); s.anakKe = h('ANAK KE'); s.sekolahAsal = h('SEKOLAH ASAL') || s.sekolahAsal;
    s.ayah = h('NAMA AYAH') || s.ayah; s.kerjaAyah = h('PEKERJAAN AYAH'); s.ibu = h('NAMA IBU') || s.ibu; s.kerjaIbu = h('PEKERJAAN IBU');
    s.wali = h('NAMA WALI') || s.wali; s.kerjaWali = h('PEKERJAAN WALI');
  }
  // data formulir pendaftaran referral (bila ada): melengkapi yang kosong
  try {
    rfBaca_('DAFTAR').forEach(function(x) {
      var s = out[x['ID WB']];
      if (!s) return;
      var d = rfJson_(x['DATA'], {});
      s.daftarId = x['ID']; s.daftarWaktu = x['WAKTU']; s.kelasTujuan = x['KELAS TUJUAN']; s.programDaftar = x['PROGRAM'];
      ['agama', 'sekolahAsal', 'email'].forEach(function(k) { if (!s[k] && d[k]) s[k] = d[k]; });
      if (!s.ayah && d.ayahNama) s.ayah = d.ayahNama;
      if (!s.ibu && d.ibuNama) s.ibu = d.ibuNama;
      if (!s.wali && d.waliNama) s.wali = d.waliNama;
      if (!s.kerjaAyah && d.ayahKerja) s.kerjaAyah = d.ayahKerja;
      if (!s.kerjaIbu && d.ibuKerja) s.kerjaIbu = d.ibuKerja;
      var bk = rfJson_(x['BERKAS'], {});   // v1.102.2: pas foto / selfie & tanda tangan dari berkas pendaftaran
      if (bk.foto) s.fotoId = bk.foto;
      if (bk.ttd) s.ttdId = bk.ttd;
      // v1.102.2: lampiran untuk cetak lengkap
      s.lampiran = ['ijazah', 'kk', 'ktp', 'rapor'].filter(function(k) { return bk[k]; }).map(function(k) { return { jenis: k, label: (RF.BERKAS || {})[k] || k, id: bk[k] }; });
    });
  } catch (eR) {}
  // v1.102.2: belum ada foto/ttd -> ambil dari spreadsheet Pemutakhiran Data (tab PENDAFTARAN: selfie_id, signature_id)
  try {
    var kurang = Object.keys(out).filter(function(k) { return !out[k].fotoId || !out[k].ttdId || !(out[k].lampiran || []).length; });
    var idPmk = kurang.length ? PropertiesService.getScriptProperties().getProperty('PMK_SHEET') : '';
    if (idPmk) {
      var pv = SpreadsheetApp.openById(idPmk).getSheetByName('PENDAFTARAN').getDataRange().getDisplayValues();
      var ph = pv[0].map(function(x) { return String(x).trim().toLowerCase(); }), c = function(n) { return ph.indexOf(n); };
      var nol = function(x) { return String(x || '').replace(/\D/g, '').replace(/^0+/, ''); };
      var perNik = {}, perNisn = {}, perNama = {};
      for (var q = 1; q < pv.length; q++) {
        var o = { foto: String(pv[q][c('selfie_id')] || '').trim(), ttd: String(pv[q][c('signature_id')] || '').trim(),
          lampiran: [['ijazah_id', 'Ijazah terakhir'], ['kk_id', 'Kartu Keluarga'], ['ktp_id', 'KTP / Akta kelahiran']]
            .map(function(x) { return { jenis: x[0].replace('_id', ''), label: x[1], id: String(pv[q][c(x[0])] || '').trim() }; }).filter(function(x) { return /^[-\w]{20,}$/.test(x.id); }) };
        if (!o.foto && !o.ttd && !o.lampiran.length) continue;
        var nk = nol(pv[q][c('nik')]), ns = nol(pv[q][c('nisn')]), nm = normNama_(pv[q][c('nama')]);
        if (nk) perNik[nk] = o;
        if (ns) perNisn[ns] = o;
        if (nm) perNama[nm] = perNama[nm] === undefined ? o : null;   // nama ganda tidak dipakai
      }
      kurang.forEach(function(k) {
        var s = out[k], o = (s.nik && perNik[nol(s.nik)]) || (s.nisn && perNisn[nol(s.nisn)]) || perNama[normNama_(s.nama)];
        if (!o) return;
        if (!s.fotoId && /^[-\w]{20,}$/.test(o.foto)) s.fotoId = o.foto;
        if (!s.ttdId && /^[-\w]{20,}$/.test(o.ttd)) s.ttdId = o.ttd;
        if (!(s.lampiran || []).length && o.lampiran.length) s.lampiran = o.lampiran;
      });
    }
  } catch (eP) {}
  return out;
}
// Gambar (data URI) dari berkas Drive (hanya gambar) atau dari foto profil siswa; '' bila tidak ada.
// Diperkecil (thumbnail Drive lebar 400 px) agar PDF tetap ringan; gambar asli hanya bila sudah kecil. Hasil disimpan per eksekusi.
var CS_GAMBAR_ = {};
function csGambar_(fileId) {
  if (!fileId) return '';
  if (CS_GAMBAR_[fileId] !== undefined) return CS_GAMBAR_[fileId];
  var hasil = '';
  try {
    var f = DriveApp.getFileById(fileId), mime = f.getMimeType();
    if (/^image\//.test(mime)) {
      if (f.getSize() <= 150000) hasil = 'data:' + mime + ';base64,' + Utilities.base64Encode(f.getBlob().getBytes());
      else {
        var r = UrlFetchApp.fetch('https://drive.google.com/thumbnail?id=' + encodeURIComponent(fileId) + '&sz=w400',
          { headers: { Authorization: 'Bearer ' + ScriptApp.getOAuthToken() }, muteHttpExceptions: true });
        var bl = r.getResponseCode() === 200 ? r.getBlob() : null;
        if (bl && /^image\//.test(bl.getContentType())) hasil = 'data:' + bl.getContentType() + ';base64,' + Utilities.base64Encode(bl.getBytes());
        else { var th = f.getThumbnail(); if (th) hasil = 'data:' + th.getContentType() + ';base64,' + Utilities.base64Encode(th.getBytes()); }
      }
    }
  } catch (e) { hasil = ''; }
  CS_GAMBAR_[fileId] = hasil;
  return hasil;
}
function csFoto_(s) {
  var f = csGambar_(s.fotoId);
  if (f) return f;
  // cadangan: foto profil siswa di aplikasi
  try {
    var idR = '';
    var w = keuWbSemua_().filter(function(x) { return x.id === s.id; })[0];
    if (w) idR = w.idRombel;
    var pr = idR ? profilCari_('S|' + idR + '|' + normNama_(s.nama)) : null;
    if (pr && /^data:image\//.test(pr.foto || '')) return pr.foto;
    if (pr && /^[-\w]{25,}$/.test(pr.foto || '')) return csGambar_(pr.foto);
  } catch (e2) {}
  return '';
}
function csKotakFoto_(s) {
  var f = csFoto_(s);
  return f ? '<div style="width:30mm;height:40mm;border:1px solid #333;background:url(' + f + ') center / cover no-repeat;-webkit-print-color-adjust:exact;print-color-adjust:exact"></div>'
    : '<div style="width:30mm;height:40mm;border:1px solid #333;text-align:center;line-height:40mm;font-size:9pt">Pas foto 3×4</div>';
}
var CS_KOP_ = null;
function csKop_() { return CS_KOP_ || (CS_KOP_ = kwKop_()); }
function csProgram_(p) { var k = rlPaket_(p); return k ? 'Paket ' + k + (k === 'A' ? ' (setara SD/MI)' : k === 'B' ? ' (setara SMP/MTs)' : ' (setara SMA/MA)') : (p || '-'); }
function csTgl_(iso) { return iso ? kluTgl_(iso).replace(/^[^,]+,\s*/, '') : '-'; }
function csBaris_(no, label, isi) { return '<tr><td style="width:6%">' + no + '</td><td style="width:32%">' + label + '</td><td>: ' + (isi ? kluE_(isi) : '........................................................') + '</td></tr>'; }

function csFormulir_(s) {
  var n = 0, b = function(l, v) { return csBaris_(++n + '.', l, v); };
  var h = '<div class="jd">FORMULIR PENDAFTARAN PESERTA DIDIK</div><div class="sj">Tahun Pelajaran ' + kluE_(absSim_().tahun || '') +
    (s.daftarId ? ' · No. Pendaftaran ' + kluE_(s.daftarId) : '') + '</div>' +
    '<table style="width:100%"><tr><td style="vertical-align:top">' +
    '<p class="p"><b>A. DATA CALON PESERTA DIDIK</b></p><table class="id" style="width:100%">' +
    b('Nama lengkap', s.nama) + b('NISN', s.nisn) + b('NIK', s.nik) + b('Jenis kelamin', s.jk) +
    b('Tempat, tanggal lahir', [s.tempatLahir, s.tglLahir ? csTgl_(s.tglLahir) : ''].filter(String).join(', ')) + b('Agama', s.agama) +
    b('Anak ke-', s.anakKe) + b('Alamat', s.alamat) + b('Nomor HP / WhatsApp', s.hp) + b('Email', s.email) + '</table>' +
    '</td><td style="width:32mm;vertical-align:top;padding-top:30px">' + csKotakFoto_(s) + '</td></tr></table>' +
    '<p class="p"><b>B. DATA ORANG TUA / WALI</b></p><table class="id" style="width:100%">' +
    b('Nama ayah', s.ayah) + b('Pekerjaan ayah', s.kerjaAyah) + b('Nama ibu', s.ibu) + b('Pekerjaan ibu', s.kerjaIbu) + b('Nama wali', s.wali) + b('Pekerjaan wali', s.kerjaWali) + '</table>' +
    '<p class="p"><b>C. DATA PENDIDIKAN</b></p><table class="id" style="width:100%">' +
    b('Sekolah asal', s.sekolahAsal) + b('Program yang dipilih', csProgram_(s.program || s.programDaftar)) +
    b('Kelas / rombel', s.rombel || (s.kelasTujuan ? 'Kelas ' + s.kelasTujuan : '')) + b('Unit belajar', s.unit) + b('Tanggal mendaftar', s.daftarWaktu ? csTgl_(String(s.daftarWaktu).slice(0, 10)) : '') + '</table>' +
    '<p class="p">Dengan ini saya menyatakan bahwa data di atas benar dan bersedia mematuhi seluruh peraturan yang berlaku di ' + kluE_((csKop_() || {}).nama || 'PKBM') + '.</p>' +
    // v1.102.0: orang tua (opsional) kiri, pendaftar kanan sejajar; Kepala PKBM di baris bawah, di tengah
    '<table class="tt" style="margin-top:10px"><tr><td style="width:50%">&nbsp;<br>Orang tua / wali <span style="font-size:8.5pt">(bila ada)</span>,<div style="height:18mm"></div>' +
    '<b><u>' + kluE_(s.ayah || s.ibu || s.wali || '..............................') + '</u></b></td>' +
    '<td style="width:50%">' + kluE_(((csKop_() || {}).kota ? csKop_().kota + ', ' : '')) + '..............................<br>Pendaftar / peserta didik,' +
    // tanda tangan pendaftar dari berkas pendaftaran (bila ada), setinggi ruang tanda tangan
    '<div style="height:18mm;line-height:0">' + (csGambar_(s.ttdId) ? '<img src="' + csGambar_(s.ttdId) + '" style="height:17mm;max-width:60mm">' : '') + '</div>' +
    '<b><u>' + kluE_(s.nama) + '</u></b></td></tr>' +
    '<tr><td colspan="2" style="text-align:center;padding-top:14px">Mengetahui,<br>Kepala ' + kluE_((csKop_() || {}).nama || 'PKBM') + '<br><br><br><br>' +
    ((csKop_() || {}).kepala ? ttdKsNama_('<b><u>' + kluE_(csKop_().kepala) + '</u></b>') : '<b><u>..............................</u></b>') + '</td></tr></table>';
  return h;
}
function csInduk_(s) {
  var n = 0, b = function(l, v) { return csBaris_(++n + '.', l, v); };
  return '<div class="jd">LEMBAR DATA INDUK PESERTA DIDIK</div><div class="sj">ID ' + kluE_(s.id) + ' · Status ' + kluE_(s.status) + '</div>' +
    '<table style="width:100%"><tr><td style="vertical-align:top">' +
    '<p class="p"><b>A. IDENTITAS PESERTA DIDIK</b></p><table class="id" style="width:100%">' +
    b('Nama lengkap', s.nama) + b('NISN', s.nisn) + b('NIK', s.nik) + b('Jenis kelamin', s.jk) +
    b('Tempat, tanggal lahir', [s.tempatLahir, s.tglLahir ? csTgl_(s.tglLahir) : ''].filter(String).join(', ')) + b('Agama', s.agama) + b('Anak ke-', s.anakKe) +
    b('Alamat', s.alamat) + b('Nomor HP', s.hp) + b('Email', s.email) + '</table>' +
    '</td><td style="width:32mm;vertical-align:top;padding-top:30px">' + csKotakFoto_(s) + '</td></tr></table>' +
    '<p class="p"><b>B. ORANG TUA / WALI</b></p><table class="id" style="width:100%">' +
    b('Nama ayah', s.ayah) + b('Pekerjaan ayah', s.kerjaAyah) + b('Nama ibu', s.ibu) + b('Pekerjaan ibu', s.kerjaIbu) + b('Nama wali', s.wali) + b('Pekerjaan wali', s.kerjaWali) + '</table>' +
    '<p class="p"><b>C. PENDIDIKAN</b></p><table class="id" style="width:100%">' +
    b('Program', csProgram_(s.program)) + b('Rombel / kelas', s.rombel) + b('Unit belajar', s.unit) + b('Sekolah asal', s.sekolahAsal) + b('Status', s.status) + '</table>' +
    kluTtdKs_({ kop: csKop_() }, 'Petugas Data', '', absHariIni_());
}
// Satu lampiran: {judul, mime, b64}; null bila tidak bisa dibaca.
function csLampiran_(l) {
  try {
    var f = DriveApp.getFileById(l.id), mime = f.getMimeType();
    if (mime === 'application/pdf') return { judul: l.label, mime: mime, b64: Utilities.base64Encode(f.getBlob().getBytes()) };
    if (!/^image\//.test(mime)) return null;
    if (f.getSize() > 400000) {
      var r = UrlFetchApp.fetch('https://drive.google.com/thumbnail?id=' + encodeURIComponent(l.id) + '&sz=w1400',
        { headers: { Authorization: 'Bearer ' + ScriptApp.getOAuthToken() }, muteHttpExceptions: true });
      if (r.getResponseCode() === 200 && /^image\//.test(r.getBlob().getContentType())) return { judul: l.label, mime: r.getBlob().getContentType(), b64: Utilities.base64Encode(r.getBlob().getBytes()) };
    }
    return { judul: l.label, mime: mime, b64: Utilities.base64Encode(f.getBlob().getBytes()) };
  } catch (e) { return null; }
}
// jenis: 'formulir' | 'lengkap' | 'induk'
function waStafIndukCetak(token, idWb, jenis) {
  stafDariToken_(token);
  var s = csSiswa_([String(idWb || '')])[String(idWb || '')];
  if (!s) throw new Error('Siswa tidak ditemukan di Data Induk.');
  var c = { kop: csKop_() };
  if (jenis === 'formulir') return kluPdf_(kluDok_(c, [csFormulir_(s)]), 'Formulir_Pendaftaran_' + kluNamaBerkas_(s.nama) + '.pdf');
  if (jenis === 'biodataLulus') {
    // v1.103.0: biodata lulusan = lembar data induk + lampiran KK, ijazah terakhir, rapor terakhir (yang ada)
    var hb = kluPdf_(kluDok_(c, [csInduk_(s)]), 'Biodata_' + kluNamaBerkas_(s.nama) + '.pdf');
    hb.lampiran = (s.lampiran || []).filter(function(l) { return ['kk', 'ijazah', 'rapor'].indexOf(l.jenis) >= 0; }).map(function(l) { return csLampiran_(l); }).filter(Boolean);
    return hb;
  }
  if (jenis === 'lengkap') {
    // formulir + semua lampiran (gambar diperkecil lebar 1400 px; PDF apa adanya) - aplikasi menggabungkan jadi satu PDF
    var h = kluPdf_(kluDok_(c, [csFormulir_(s)]), 'Formulir_Pendaftaran_Lengkap_' + kluNamaBerkas_(s.nama) + '.pdf');
    h.lampiran = (s.lampiran || []).map(function(l) { return csLampiran_(l); }).filter(Boolean);
    return h;
  }
  return kluPdf_(kluDok_(c, [csInduk_(s)]), 'Data_Induk_' + kluNamaBerkas_(s.nama) + '.pdf');
}
// ids: daftar ID WB (urutan dipertahankan); judul: keterangan saringan
function waStafIndukCetakDaftar(token, ids, judul) {
  stafDariToken_(token);
  ids = (Array.isArray(ids) ? ids : []).map(String).filter(String).slice(0, 1500);
  if (!ids.length) throw new Error('Tidak ada data untuk dicetak.');
  var peta = csSiswa_(ids), rows = ids.map(function(id) { return peta[id]; }).filter(Boolean);
  var per = 25, hal = [];
  for (var i = 0; i < rows.length; i += per) {
    var bag = rows.slice(i, i + per);
    var h = (i === 0 ? '<div class="jd">DAFTAR DATA INDUK PESERTA DIDIK</div><div class="sj">' + kluE_(judul || 'Semua peserta didik') + ' · ' + rows.length + ' orang · dicetak ' + kluE_(csTgl_(absHariIni_())) + '</div>' : '') +
      '<table class="g"><tr><th>No</th><th>NISN</th><th>NIK</th><th>Nama</th><th>L/P</th><th>Tempat, tgl lahir</th><th>Rombel</th><th>Unit</th><th>Status</th><th>HP</th><th>Orang tua / wali</th><th>Alamat</th></tr>' +
      bag.map(function(s, k) {
        return '<tr><td class="c">' + (i + k + 1) + '</td><td>' + kluE_(s.nisn) + '</td><td>' + kluE_(s.nik) + '</td><td>' + kluE_(s.nama) + '</td><td class="c">' + kluE_(/^p/i.test(s.jk) ? 'P' : (s.jk ? 'L' : '')) + '</td>' +
          '<td>' + kluE_([s.tempatLahir, s.tglLahir ? csTgl_(s.tglLahir) : ''].filter(String).join(', ')) + '</td><td>' + kluE_(s.rombel) + '</td><td>' + kluE_(s.unit) + '</td><td>' + kluE_(s.status) + '</td>' +
          '<td>' + kluE_(s.hp) + '</td><td>' + kluE_(s.ayah || s.ibu || s.wali) + '</td><td>' + kluE_(s.alamat) + '</td></tr>';
      }).join('') + '</table>';
    if (i + per >= rows.length) h += kluTtdKs_({ kop: csKop_() }, 'Petugas Data', '', absHariIni_());
    hal.push(h);
  }
  return kluPdf_(kluDok_({ kop: csKop_() }, hal, true), 'Daftar_Data_Induk_' + absHariIni_() + '.pdf');
}
