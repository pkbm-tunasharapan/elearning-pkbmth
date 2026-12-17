// ============================================================================
// Rancangan 01 Tahap 1 (BAYANGAN): Data Induk warga belajar di Supabase (public.wb, wb_biodata).
// - Spreadsheet MASIH sumber utama. Setiap putaran bljPemicu (dan sesudah penulisan Data Induk lewat iksIndukSegera_)
//   isi WARGA BELAJAR + BIODATA WB dikirim ke wb_bayangan_set bila sidiknya berubah.
// - Aturan database (NIK/NISN unik, format) sudah berlaku: baris yang melanggar tidak masuk -> Log Galat (sekali sehari).
// - Sekali sehari: wb_semua dibandingkan dengan Sheet per kolom -> wb_paritas (Tahap 2 baru dimulai bila selisih nol).
// - Aplikasi & fungsi lain belum membaca tabel ini. Editor: wbbUji() = kirim paksa + uji kesamaan sekarang.
// ============================================================================
var WBB = { PROP_SIDIK: 'WBB_SIDIK', PROP_UJI: 'WBB_UJI_TGL', PROP_GALAT: 'WBB_GALAT_SIDIK',
  KOLOM_BIO: { 'NAMA': 'nama', 'AGAMA': 'agama', 'ALAMAT': 'alamat', 'RT': 'rt', 'RW': 'rw', 'DUSUN': 'dusun', 'KELURAHAN': 'kelurahan',
    'KECAMATAN': 'kecamatan', 'KODE POS': 'kode_pos', 'HP': 'hp', 'ANAK KE': 'anak_ke', 'SEKOLAH ASAL': 'sekolah_asal', 'NAMA AYAH': 'nama_ayah',
    'PEKERJAAN AYAH': 'pekerjaan_ayah', 'NAMA IBU': 'nama_ibu', 'PEKERJAAN IBU': 'pekerjaan_ibu', 'NAMA WALI': 'nama_wali',
    'PEKERJAAN WALI': 'pekerjaan_wali', 'DIPERBARUI': 'diperbarui' },
  KOLOM_WB: ['id', 'nisn', 'nik', 'nama', 'jk', 'tempat', 'tgl', 'rombel', 'hp', 'email', 'status', 'ket'] };

function wbbTeks_(v) { return String(v === null || v === undefined ? '' : (v instanceof Date ? sTeks_(v) : v)).replace(/\s+/g, ' ').trim(); }
// NISN tersimpan sebagai angka -> nol di depan hilang; kembalikan ke 10 angka.
function wbbNisn_(v) {
  if (typeof v === 'number') return v > 0 ? ('0000000000' + Math.round(v)).slice(-10) : '';
  return String(v === null || v === undefined ? '' : v).replace(/\D/g, '');
}
function wbbNik_(v) { return typeof v === 'number' ? (v > 0 ? String(Math.round(v)) : '') : String(v === null || v === undefined ? '' : v).replace(/\D/g, ''); }

// Baris Sheet -> bentuk kiriman (sama persis dengan keluaran wb_semua). Hasil: {wb: [...], bio: [...]}
// t/b opsional (salinan Sheet di Tahap 2); bawaan absBaca_ + bioBaca_.
function wbbData_(t, b) {
  t = t || absBaca_('WARGA BELAJAR');
  var wb = [], bio = [], ada = {};
  for (var i = 1; i < t.v.length; i++) {
    var r = t.v[i], id = wbbTeks_(absNilai_(t, r, 'ID WB'));
    if (!id || ada[id]) continue;
    ada[id] = true;
    var jk = wbbTeks_(absNilai_(t, r, 'JENIS KELAMIN')).toUpperCase().slice(0, 1);
    wb.push({ id: id, nisn: wbbNisn_(absNilai_(t, r, 'NISN')), nik: wbbNik_(absNilai_(t, r, 'NIK')), nama: wbbTeks_(absNilai_(t, r, 'NAMA WB')),
      jk: jk === 'L' || jk === 'P' ? jk : '', tempat: wbbTeks_(absNilai_(t, r, 'TEMPAT LAHIR')), tgl: absTgl_(absNilai_(t, r, 'TANGGAL LAHIR')) || '',
      rombel: wbbTeks_(absNilai_(t, r, 'ROMBEL')), hp: wbbTeks_(absNilai_(t, r, 'NO HP')), email: wbbTeks_(absNilai_(t, r, 'EMAIL')),
      status: wbbTeks_(absNilai_(t, r, 'STATUS')) || 'Aktif', ket: wbbTeks_(absNilai_(t, r, 'KETERANGAN')) });
  }
  try {
    b = b || bioBaca_();
    var adaB = {};
    for (var j = 1; j < b.v.length; j++) {
      var idB = wbbTeks_(absNilai_(b, b.v[j], 'ID WB'));
      if (!idB || adaB[idB]) continue;
      adaB[idB] = true;
      var o = { id: idB };
      Object.keys(WBB.KOLOM_BIO).forEach(function(h) { o[WBB.KOLOM_BIO[h]] = wbbTeks_(absNilai_(b, b.v[j], h)); });
      bio.push(o);
    }
  } catch (eB) {}
  return { wb: wb, bio: bio };
}

// Kirim bayangan bila berubah. Hasil: {wb, bio, galat} | 'sama' | 'gagal' | null (kunci belum disiapkan)
function wbbKirim_(paksa) {
  if (!bljKunci_()) return null;
  if (typeof wbUtama_ === 'function' && wbUtama_()) return 'utama';   // Tahap 2: Supabase sumber utama, tidak ada yang dikirim
  var sp = PropertiesService.getScriptProperties(), d = wbbData_(), sd = aisSidik_(JSON.stringify(d));
  if (!paksa && sp.getProperty(WBB.PROP_SIDIK) === sd) return 'sama';
  var r = bljRpc_('wb_bayangan_set', { p_wb: d.wb, p_bio: d.bio });
  if (!r || r.kode !== 200 || !r.data) {
    try { pmlCatatGalat_('pemicu', 'wbbKirim_', 'HTTP ' + (r && r.kode) + ' ' + JSON.stringify(r && r.data).slice(0, 300), '', '', ''); } catch (eL) {}
    return 'gagal';
  }
  sp.setProperty(WBB.PROP_SIDIK, sd);
  var galat = r.data.galat || [];
  if (galat.length) {   // baris yang melanggar aturan: laporkan sekali per isi galat yang sama, paling sering sekali sehari
    var sg = aisSidik_(JSON.stringify(galat)) + '|' + absHariIni_();
    if (sp.getProperty(WBB.PROP_GALAT) !== sg) {
      sp.setProperty(WBB.PROP_GALAT, sg);
      try {
        pmlCatatGalat_('pemicu', 'wbbKirim_', galat.length + ' baris Data Induk tidak bisa masuk Supabase (aturan NIK/NISN unik / format)',
          galat.slice(0, 10).map(function(g) { return g.id + ' ' + g.nama + ': ' + g.galat; }).join('\n'), '', '');
      } catch (eG) {}
    }
  }
  return { wb: r.data.wb, bio: r.data.bio, galat: galat.length };
}

// Bandingkan isi Sheet (d) dengan isi Supabase (s, bentuk sama) per kolom. Hasil: {cocok, selisih, contoh}
function wbbBanding_(d, s) {
  var sb = {}, contoh = [], cocok = 0, selisih = 0;
  (s.wb || []).forEach(function(x) { sb['wb|' + x.id] = x; });
  (s.bio || []).forEach(function(x) { sb['bio|' + x.id] = x; });
  var banding = function(jenis, baris, kolom) {
    baris.forEach(function(x) {
      var y = sb[jenis + '|' + x.id], beda = [];
      if (!y) beda.push('tidak ada di Supabase');
      else kolom.forEach(function(k) { if (String(x[k] || '') !== String(y[k] || '')) beda.push(k + ': "' + x[k] + '" ≠ "' + y[k] + '"'); });
      if (y) delete sb[jenis + '|' + x.id];
      if (beda.length) { selisih++; if (contoh.length < 20) contoh.push({ jenis: jenis, id: x.id, nama: x.nama, beda: beda.slice(0, 5) }); }
      else cocok++;
    });
  };
  banding('wb', d.wb, WBB.KOLOM_WB);
  banding('bio', d.bio, Object.keys(WBB.KOLOM_BIO).map(function(h) { return WBB.KOLOM_BIO[h]; }));
  Object.keys(sb).forEach(function(k) {   // ada di Supabase, tidak ada di Sheet
    selisih++;
    if (contoh.length < 20) contoh.push({ jenis: k.split('|')[0], id: sb[k].id, nama: sb[k].nama, beda: ['tidak ada di Sheet'] });
  });
  return { cocok: cocok, selisih: selisih, contoh: contoh };
}

// Bandingkan isi Supabase dengan Sheet per kolom. Hasil disimpan di wb_paritas.
function wbbParitas_(d) {
  var r = bljRpc_('wb_semua', {});
  if (!r || r.kode !== 200 || !r.data) return null;
  d = d || wbbData_();
  var b = wbbBanding_(d, r.data);
  var hasil = { jumlahSheet: d.wb.length, jumlahSb: (r.data.wb || []).length, cocok: b.cocok, selisih: b.selisih, contoh: b.contoh, galat: [] };
  bljRpc_('wb_paritas_catat', { p_isi: hasil });
  return hasil;
}

// Dipanggil iksPemicu_: kirim bila berubah; uji kesamaan sekali sehari (sesudah pukul 01 WIB).
function wbbPemicu_() {
  if (typeof wbUtama_ === 'function' && wbUtama_()) {   // Tahap 2: salin Supabase -> Sheet (+ deteksi ubah langsung)
    try { return { salin: wbuSalin_(false) }; } catch (eS) { try { pmlCatatGalat_('pemicu', 'wbuSalin_', String(eS && eS.message || eS), eS && eS.stack, '', ''); } catch (eL) {} return { salin: 'gagal' }; }
  }
  var h = { kirim: wbbKirim_(false) };
  try {
    var sp = PropertiesService.getScriptProperties(), hari = absHariIni_();
    if (h.kirim !== 'gagal' && h.kirim !== null && sp.getProperty(WBB.PROP_UJI) !== hari && Number(Utilities.formatDate(new Date(), 'Asia/Jakarta', 'H')) >= 1) {
      var p = wbbParitas_();
      if (p) { sp.setProperty(WBB.PROP_UJI, hari); h.paritas = { cocok: p.cocok, selisih: p.selisih }; }
    }
  } catch (eP) { try { pmlCatatGalat_('pemicu', 'wbbParitas_', String(eP && eP.message || eP), eP && eP.stack, '', ''); } catch (eL) {} }
  return h;
}

// Editor: kirim paksa + uji kesamaan sekarang.
function wbbUji() {
  var k = wbbKirim_(true), p = wbbParitas_();
  var h = { kirim: k, paritas: p && { jumlahSheet: p.jumlahSheet, jumlahSb: p.jumlahSb, cocok: p.cocok, selisih: p.selisih, contoh: p.contoh.slice(0, 5) } };
  Logger.log(JSON.stringify(h));
  return h;
}
