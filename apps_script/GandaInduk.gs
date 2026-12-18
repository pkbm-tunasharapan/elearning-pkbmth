// ============================================================================
// v1.158.2: DATA GANDA DI DATA INDUK (tab WARGA BELAJAR)
// - Deteksi: baris Aktif / Calon / tanpa status yang NIK-nya sama, NISN-nya sama, atau nama + tanggal lahirnya sama
//   (nama mirip boleh, tanggal lahir selisih <= 1 hari). NIK/NISN yang sama-sama terisi tetapi berbeda = orang berbeda.
// - Gabung SALING MELENGKAPI: satu ID WB dipertahankan; kolom kosongnya diisi dari baris lain, isian yang berbeda
//   dipilih admin. Semua catatan yang memakai ID lain (transaksi, tagihan, referral, biodata, absensi, nilai, ...)
//   dipindah ke ID yang dipertahankan, lalu baris lain dicadangkan utuh ke tab CADANGAN GABUNG INDUK dan dihapus.
// - Pencegahan: Kirim ke Data Induk / pendaftaran online / form pemutakhiran tidak membuat baris baru bila warga belajar
//   yang sama sudah ada (gdiCariSama_). Persetujuan referral & impor Dapodik sudah mencocokkan NIK -> NISN -> nama+tgl.
// Tab yang utama di Supabase (Data Induk, keuangan Rancangan 03a/03b) diubah lewat lembar tiruan (gdiIn2_), bukan sel Sheet.
// ============================================================================
var GDI = {
  PROP_ABAIKAN: 'GDI_ABAIKAN',
  TAB_CADANGAN: 'CADANGAN GABUNG INDUK',
  // tab yang tidak diubah saat memindah ID: Data Induk sendiri, cadangan, dan log riwayat (jejak apa adanya)
  LEWATI: { 'WARGA BELAJAR': 1, 'CADANGAN GABUNG INDUK': 1, 'Log Aktivitas': 1, 'Log Arsip': 1, 'Analisa Ganda': 1 },
  // tab satu-baris-per-warga-belajar (kolom ID WB): baris digabung saling melengkapi, bukan sekadar diganti ID-nya
  UNIK: ['BIODATA WB', 'UNIT SISWA', 'AKTIVASI QR'],
  // kolom yang isinya digabung (bukan dipilih salah satu)
  GABUNG_TEKS: { 'KETERANGAN': 1 }
};

function gdiNik_(v) { var s = String(v == null ? '' : v).replace(/\D/g, ''); return s.length === 16 ? s : ''; }
function gdiKosong_(v) { return v === '' || v === null || v === undefined || v === false || (typeof v === 'string' && !v.trim()); }
function gdiAktif_(st) { st = String(st || '').trim(); return !st || st === 'Aktif' || st === 'Calon'; }

// Alasan dua baris dianggap orang yang sama ([] = bukan). a/b: {nik, nisn, nama, tgl}
function gdiAlasan_(a, b) {
  var alasan = [], nikA = gdiNik_(a.nik), nikB = gdiNik_(b.nik), nisnA = sswNisn_(a.nisn), nisnB = sswNisn_(b.nisn);
  if (nikA && nikA === nikB) alasan.push('NIK sama');
  if (nisnA && nisnA === nisnB) alasan.push('NISN sama');
  var bentrok = (nikA && nikB && nikA !== nikB) || (nisnA && nisnB && nisnA !== nisnB);
  if (!bentrok) {
    var sel = sswSelisihHari_(a.tgl, b.tgl);
    if (sel <= 1) {
      var sama = sswKompak_(a.nama) && sswKompak_(a.nama) === sswKompak_(b.nama);
      if (sama && sel === 0) alasan.push('Nama dan tanggal lahir sama');
      else if (sswMirip_(a.nama, b.nama)) alasan.push('Nama ' + (sama ? 'sama' : 'mirip') + ', tanggal lahir ' + (sel ? 'selisih 1 hari' : 'sama'));
    }
  }
  return alasan;
}

// Baris Data Induk yang sama dengan calon x ({nik, nisn, nama, tgl}); semua status ikut (siswa lama yang kembali).
// Hasil diurutkan: Aktif/Calon dulu.
function gdiCariSama_(wb, x, kecualiId) {
  return (wb || []).filter(function(w) { return w.id !== kecualiId && gdiAlasan_(x, w).length; })
    .sort(function(p, q) { return (gdiAktif_(q.status) ? 1 : 0) - (gdiAktif_(p.status) ? 1 : 0); });
}

function gdiKunci_(ids) { return 'induk:' + ids.slice().sort().join('~'); }
function gdiDaftarAbaikan_() {
  try { return JSON.parse(PropertiesService.getScriptProperties().getProperty(GDI.PROP_ABAIKAN) || '[]'); } catch (e) { return []; }
}

// Kelompok ganda dari daftar baris {baris, id, nik, nisn, nama, tgl, status, ...} (format sswBacaMenu_().wb).
function gdiKelompok_(wb, abaikan) {
  var aktif = (wb || []).filter(function(w) { return w.id && gdiAktif_(w.status); });
  var induk = aktif.map(function(_, i) { return i; }), alasan = {};
  function akar(i) { while (induk[i] !== i) { induk[i] = induk[induk[i]]; i = induk[i]; } return i; }
  for (var i = 0; i < aktif.length; i++) {
    for (var j = i + 1; j < aktif.length; j++) {
      var al = gdiAlasan_(aktif[i], aktif[j]);
      if (!al.length) continue;
      induk[akar(j)] = akar(i);
      alasan[i + '|' + j] = al;
    }
  }
  var grup = {};
  aktif.forEach(function(w, i) { var r = akar(i); (grup[r] = grup[r] || []).push(i); });
  var ab = {}; (abaikan || []).forEach(function(k) { ab[k] = true; });
  var hasil = [];
  Object.keys(grup).forEach(function(r) {
    var anggota = grup[r];
    if (anggota.length < 2) return;
    var ids = anggota.map(function(i) { return aktif[i].id; }), kunci = gdiKunci_(ids);
    if (ab[kunci]) return;
    var al = {};
    anggota.forEach(function(i) { anggota.forEach(function(j) { (alasan[i + '|' + j] || []).forEach(function(x) { al[x] = true; }); }); });
    hasil.push({ kunci: kunci, alasan: Object.keys(al), baris: anggota.map(function(i) { return aktif[i]; }) });
  });
  return hasil;
}

// Saran ID yang dipertahankan: paling banyak dipakai (jejak), lalu Aktif, lalu paling lengkap.
function gdiSaran_(baris, jejak) {
  jejak = jejak || {};
  function skor(w) {
    var n = 0; Object.keys(jejak[w.id] || {}).forEach(function(t) { n += jejak[w.id][t]; });
    var isi = ['nik', 'nisn', 'hp', 'email', 'idRombel', 'tgl'].filter(function(k) { return !gdiKosong_(w[k]); }).length;
    return n * 100 + (w.status === 'Aktif' || !w.status ? 10 : 0) + isi;
  }
  return baris.slice().sort(function(a, b) { return skor(b) - skor(a); })[0].id;
}

// Gabungkan nilai satu kolom: pilihan admin > nilai baris dipertahankan > nilai pertama yang terisi.
function gdiNilaiAkhir_(kolom, nilaiSimpan, nilaiLain, pilihan) {
  if (pilihan !== undefined && pilihan !== null) return pilihan;
  if (GDI.GABUNG_TEKS[kolom]) {
    var semua = [nilaiSimpan].concat(nilaiLain).map(function(v) { return String(v == null ? '' : v).trim(); }).filter(String), u = [];
    semua.forEach(function(s) { if (u.indexOf(s) < 0) u.push(s); });
    return u.join(' | ').slice(0, 1000);
  }
  if (kolom === 'STATUS') {
    var st = [nilaiSimpan].concat(nilaiLain).map(function(v) { return String(v || '').trim(); });
    if (st.indexOf('Aktif') >= 0 || st.indexOf('') >= 0) return 'Aktif';
    if (st.indexOf('Calon') >= 0) return 'Calon';
    return nilaiSimpan;
  }
  if (!gdiKosong_(nilaiSimpan)) return nilaiSimpan;
  for (var i = 0; i < nilaiLain.length; i++) if (!gdiKosong_(nilaiLain[i])) return nilaiLain[i];
  return nilaiSimpan;
}

// Ganti ID lama -> baru di dalam teks sel (utuh, atau sebagai bagian daftar "WB-a, WB-b"). null = tidak berubah.
function gdiGantiId_(teks, lama, baru) {
  var s = String(teks == null ? '' : teks);
  if (s === lama) return baru;
  var esc = lama.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
  var re = new RegExp('(^|[^A-Za-z0-9-])' + esc + '(?![A-Za-z0-9])', 'g');
  var t = s.replace(re, function(m, p) { return p + baru; });
  return t === s ? null : t;
}

// Rancangan 03a/03b: jenis IndukDua yang utama di Supabase untuk nama tab ini ('' = tab Sheet biasa).
function gdiIn2_(tab) {
  if (typeof in2Jenis_ !== 'function') return '';
  for (var j in IN2.TABEL) if (simNamaTab_(IN2.TABEL[j].tab) === tab || IN2.TABEL[j].tab === tab) return in2Utama_(j) ? j : '';
  return '';
}
// Jenis utama yang bisa memuat ID WB (Pengguna & tab satu-baris-per-WB tidak ikut; LEWATI tetap dilewati).
function gdiIn2Daftar_() {
  if (typeof in2Daftar_ !== 'function') return [];
  return in2Daftar_(true).filter(function(j) {
    var tab = simNamaTab_(IN2.TABEL[j].tab);
    return j !== 'pengguna' && !GDI.LEWATI[tab] && GDI.UNIK.indexOf(tab) < 0;
  });
}

// ---------- akses spreadsheet ----------
function gdiTeksSel_(v) { return v instanceof Date ? sTeks_(v) : String(v == null ? '' : v); }

// Jumlah sel yang memakai tiap ID per tab: {id: {tab: n}} (TextFinder seluruh spreadsheet, tanpa tab LEWATI).
function gdiJejak_(ids) {
  var ss = simSs_(), out = {};
  ids.forEach(function(id) {
    out[id] = {};
    ss.createTextFinder(id).matchCase(true).findAll().forEach(function(rg) {
      var tab = rg.getSheet().getName();
      if (GDI.LEWATI[tab] || gdiGantiId_(gdiTeksSel_(rg.getValue()), id, '#') === null) return;
      out[id][tab] = (out[id][tab] || 0) + 1;
    });
  });
  return out;
}

function gdiBacaInduk_() {
  absLupakan_('WARGA BELAJAR');
  var menu = sswBacaMenu_();
  menu.v = menu.sh.getDataRange().getValues();
  return menu;
}

function gdiDaftar_() {
  var menu = sswBacaMenu_();
  return gdiKelompok_(menu.wb, gdiDaftarAbaikan_()).map(function(g) {
    return { kunci: g.kunci, alasan: g.alasan, saran: gdiSaran_(g.baris, null), baris: g.baris.map(gdiRingkas_) };
  });
}
function gdiRingkas_(w) {
  return { id: w.id, baris: w.baris, nama: w.nama, nik: w.nik, nisn: w.nisn, tgl: w.tgl, namaRombel: w.namaRombel, hp: w.hp, email: w.email, status: w.status || 'Aktif' };
}

// Rincian untuk layar gabung: semua kolom tiap baris + jejak + saran.
function waAdminGandaIndukRinci(token, ids) {
  wajibAdmin_(token);
  ids = (Array.isArray(ids) ? ids : []).map(String).filter(String);
  if (ids.length < 2) throw new Error('Pilih minimal dua data.');
  var menu = gdiBacaInduk_(), K = menu.K, kolom = [];
  var baris = ids.map(function(id) {
    var w = menu.wb.filter(function(x) { return x.id === id; })[0];
    if (!w) throw new Error('Data ' + id + ' tidak ditemukan lagi di Data Induk. Muat ulang analisa.');
    return w;
  });
  menu.head.forEach(function(h, c) {
    if (!h || c === K.id) return;
    var nilai = baris.map(function(w) {
      var v = menu.v[w.baris - 1][c];
      if (c === K.rombel) return w.namaRombel || gdiTeksSel_(v);
      return c === K.tgl ? w.tgl : gdiTeksSel_(v).trim();
    });
    var terisi = nilai.filter(String), beda = terisi.filter(function(v, i) { return terisi.indexOf(v) === i; }).length > 1;
    if (!terisi.length) return;
    kolom.push({ nama: h, nilai: nilai, beda: beda && !GDI.GABUNG_TEKS[h] && h !== 'STATUS' });
  });
  var jejak = gdiJejak_(ids);
  return { ids: ids, kolom: kolom, jejak: jejak, saran: gdiSaran_(baris, jejak), baris: baris.map(gdiRingkas_) };
}

// pilihan = { simpan: ID WB dipertahankan, ids: [semua ID dalam kelompok], nilai: {KOLOM: indeks baris pilihan} }
function waAdminGandaIndukGabung(token, pilihan) {
  var adm = wajibAdmin_(token);
  pilihan = pilihan || {};
  var ids = (Array.isArray(pilihan.ids) ? pilihan.ids : []).map(String).filter(String), simpan = String(pilihan.simpan || '');
  if (ids.length < 2 || ids.indexOf(simpan) < 0) throw new Error('Pilih data yang dipertahankan.');
  try { if (typeof ksbAntrean_ === 'function') ksbAntrean_(false); } catch (eA) {}   // pembayaran yang masih antre di Supabase masuk Sheet dulu
  var kunci = LockService.getScriptLock();
  kunci.waitLock(30000);
  var hasil;
  try {
    in2KunciMulai_();   // Rancangan 03b: baca segar; perpindahan ID di tabel keuangan Supabase tersimpan sekaligus sebelum kunci dilepas
    hasil = gdiGabung_(simpan, ids, pilihan.nilai || {}, adm.nama || 'Admin');
  } catch (eKunci) { in2KunciGagal_(); throw eKunci; } finally { try { in2KunciSelesai_(); } finally { kunci.releaseLock(); } }
  try { absLupakan_(); if (typeof indSegarkan_ === 'function') indSegarkan_(); } catch (e1) {}
  try { if (typeof iksIndukSegera_ === 'function') iksIndukSegera_(); } catch (e2) {}
  var ket = hasil.lain.join(', ') + ' digabung ke ' + simpan + ' (' + hasil.nama + ')' + (hasil.diisi.length ? ' · dilengkapi: ' + hasil.diisi.join(', ') : '') +
    (Object.keys(hasil.pindah).length ? ' · dipindah: ' + JSON.stringify(hasil.pindah) : '');
  try { sswRiwayat_([[waktuSekarang_(), 'Gabung Data Induk ganda', hasil.nama, 'Semua', hasil.lain.join(', '), simpan, adm.nama || 'Admin']]); } catch (e3) {}
  catat_('Admin', adm.id, adm.nama, 'Gabung Data Induk ganda', ket, 'OK');
  return { ok: true, ket: ket, simpan: simpan, diisi: hasil.diisi, pindah: hasil.pindah };
}

function gdiGabung_(simpan, ids, nilaiPilih, oleh) {
  var menu = gdiBacaInduk_(), K = menu.K, sh = menu.sh, ss = sh.getParent();
  var baris = ids.map(function(id) {
    var w = menu.wb.filter(function(x) { return x.id === id; });
    if (w.length !== 1) throw new Error('Data ' + id + (w.length ? ' muncul lebih dari sekali' : ' tidak ditemukan lagi') + ' di Data Induk. Muat ulang analisa.');
    return w[0];
  });
  var wS = baris.filter(function(w) { return w.id === simpan; })[0], lain = baris.filter(function(w) { return w.id !== simpan; });
  var rS = menu.v[wS.baris - 1].slice(), diisi = [];
  menu.head.forEach(function(h, c) {
    if (!h || c === K.id) return;
    var nilaiLain = lain.map(function(w) { return menu.v[w.baris - 1][c]; }), pil;
    if (nilaiPilih[h] !== undefined && nilaiPilih[h] !== null) {
      var idx = Number(nilaiPilih[h]);
      if (!(idx >= 0 && idx < ids.length)) throw new Error('Pilihan kolom ' + h + ' tidak sah.');
      pil = menu.v[baris[idx].baris - 1][c];
    }
    var akhir = gdiNilaiAkhir_(h, rS[c], nilaiLain, pil);
    if (gdiTeksSel_(akhir) !== gdiTeksSel_(rS[c])) { if (gdiKosong_(rS[c])) diisi.push(h); rS[c] = akhir; }
  });
  var sb = !!sh._wbu;   // Rancangan 01 Tahap 2: Data Induk di Supabase
  // 1. cadangkan baris lain utuh
  var cad = ss.getSheetByName(GDI.TAB_CADANGAN) || ss.insertSheet(GDI.TAB_CADANGAN), lebar = menu.head.length;
  if (cad.getLastRow() === 0) cad.getRange(1, 1, 1, lebar + 3).setValues([['DIGABUNG PADA', 'DIGABUNG KE', 'OLEH'].concat(menu.v[0])]).setFontWeight('bold');
  var cadRows = lain.map(function(w) { return [absWaktu_(), simpan, oleh].concat(menu.v[w.baris - 1].map(gdiTeksSel_)); });
  cad.getRange(cad.getLastRow() + 1, 1, cadRows.length, lebar + 3).setNumberFormat('@').setValues(cadRows);
  // 2. baris yang dipertahankan: lengkap (NIK/NISN/HP tetap teks)
  if (sb) {   // satu transaksi: baris lain dihapus dulu (NIK/NISN tidak bentrok), biodata digabung
    wbuOleh_(oleh);
    wbuGabung_(simpan, lain.map(function(w) { return w.id; }), rS);
  } else {
    [K.nik, K.nisn, K.hp, menu.head.indexOf('HP')].forEach(function(c) { if (c >= 0) sh.getRange(wS.baris, c + 1).setNumberFormat('@'); });
    sh.getRange(wS.baris, 1, 1, rS.length).setValues([rS.map(function(v, c) { return (c === K.nik || c === K.nisn || c === K.hp) ? gdiTeksSel_(v) : v; })]);
  }
  // 3. tab satu-baris-per-WB: lengkapi baris ID yang dipertahankan, buang baris ID lain
  var pindah = {};
  GDI.UNIK.forEach(function(tab) {
    if (sb && tab === 'BIODATA WB') return;   // sudah digabung di Supabase
    var j = gdiIn2_(tab), t = j ? in2Baca_(IN2.TABEL[j].tab).sh : ss.getSheetByName(tab), ganti = false;   // Rancangan 03b: AKTIVASI QR di Supabase
    if (!t || t.getLastRow() < 2) return;
    var v = t.getDataRange().getValues(), kId = v[0].map(function(x) { return String(x).trim().toUpperCase(); }).indexOf('ID WB');
    if (kId < 0) return;
    var iS = -1, iL = [];
    for (var i = 1; i < v.length; i++) {
      var id = String(v[i][kId]).trim();
      if (id === simpan && iS < 0) iS = i; else if (ids.indexOf(id) >= 0) iL.push(i);
    }
    if (!iL.length) return;
    if (iS < 0) { iS = iL.shift(); v[iS][kId] = simpan; ganti = true; }
    var r = v[iS];
    iL.forEach(function(j) { r.forEach(function(x, c) { if (c !== kId && gdiKosong_(r[c]) && !gdiKosong_(v[j][c])) r[c] = v[j][c]; }); });
    // tabel Supabase berkunci ID WB: kunci tidak bisa diubah -> baris baru dengan ID yang dipertahankan, baris lama dihapus
    if (j && ganti && IN2.TABEL[j].kol[0][0] === 'ID WB') { t.appendRow(r); iL.push(iS); }
    else t.getRange(iS + 1, 1, 1, r.length).setValues([r]);
    iL.sort(function(a, b) { return b - a; }).forEach(function(j) { t.deleteRow(j + 1); });
    pindah[tab] = iL.length + 1;
  });
  // 4. semua catatan lain yang memakai ID lama -> ID yang dipertahankan
  lain.forEach(function(w) {
    ss.createTextFinder(w.id).matchCase(true).findAll().forEach(function(rg) {
      var tab = rg.getSheet().getName();
      if (GDI.LEWATI[tab] || (sb && tab === 'BIODATA WB') || gdiIn2_(tab) || rg.getFormula()) return;
      var baru = gdiGantiId_(gdiTeksSel_(rg.getValue()), w.id, simpan);
      if (baru === null) return;
      rg.setValue(baru);
      pindah[tab] = (pindah[tab] || 0) + 1;
    });
  });
  // 4b. Rancangan 03a/03b: tab yang utama di Supabase (salinannya di Sheet ditimpa) -> ganti lewat lembar tiruan
  gdiIn2Daftar_().forEach(function(j) {
    var tab = IN2.TABEL[j].tab, t = in2Baca_(tab);
    for (var i = 1; i < t.v.length; i++) {
      for (var c = 0; c < t.v[i].length; c++) {
        var teks = gdiTeksSel_(t.v[i][c]), baru = teks;
        lain.forEach(function(w) { var x = gdiGantiId_(baru, w.id, simpan); if (x !== null) baru = x; });
        if (baru === teks) continue;
        t.sh.getRange(i + 1, c + 1).setValue(baru);
        pindah[tab] = (pindah[tab] || 0) + 1;
      }
    }
  });
  // 5. hapus baris lain dari Data Induk (dari bawah supaya nomor baris tidak bergeser)
  if (!sb) lain.map(function(w) { return w.baris; }).sort(function(a, b) { return b - a; }).forEach(function(b) { sh.deleteRow(b); });
  SpreadsheetApp.flush();
  absLupakan_();
  return { nama: gdiTeksSel_(rS[K.nama]), lain: lain.map(function(w) { return w.id; }), diisi: diisi, pindah: pindah };
}

function waAdminGandaIndukAbaikan(token, kunci) {
  var adm = wajibAdmin_(token);
  kunci = String(kunci || '');
  if (!/^induk:/.test(kunci)) throw new Error('Kunci tidak sah.');
  var d = gdiDaftarAbaikan_();
  if (d.indexOf(kunci) < 0) d.push(kunci);
  PropertiesService.getScriptProperties().setProperty(GDI.PROP_ABAIKAN, JSON.stringify(d.slice(-300)));
  catat_('Admin', adm.id, adm.nama, 'Tandai bukan Data Induk ganda', kunci, 'OK');
  return true;
}
