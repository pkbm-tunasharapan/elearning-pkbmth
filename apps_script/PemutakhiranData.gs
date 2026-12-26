// ============================================================================
// LENGKAPI DARI PEMUTAKHIRAN (v1.98.3) - khusus Admin
// Sumber: spreadsheet "Pemutakhiran Data Peserta Didik", lembar SISWA (isian siswa: nik, nisn, nama, jk,
// tempat_lahir, tanggal_lahir, agama, alamat, hp, sekolah_asal, ayah_*, ibu_*, ...).
// Prinsip: HANYA MENGISI KOLOM YANG MASIH KOSONG di Data Induk (WARGA BELAJAR) dan BIODATA WB. Nilai yang sudah ada
// tidak pernah ditimpa (perbedaan diperiksa lewat Laporan Data Induk vs Dapodik). Isian tidak wajar ditolak.
// Pratinjau dulu, lalu terapkan (cek ulang "masih kosong" saat menulis).
// ============================================================================
var PMK = {
  LEMBAR: 'SISWA',
  AGAMA: ['Islam', 'Kristen', 'Katolik', 'Hindu', 'Buddha', 'Konghucu'],
  CACHE_DETIK: 1800,
  // kolom Data Induk / Biodata yang boleh dilengkapi
  WB: [['NIK', 'NIK'], ['NISN', 'NISN'], ['TEMPAT LAHIR', 'Tempat lahir'], ['JENIS KELAMIN', 'Jenis kelamin'], ['NO HP', 'No HP']],
  BIO: [['AGAMA', 'Agama'], ['ALAMAT', 'Alamat'], ['HP', 'HP (biodata)'], ['SEKOLAH ASAL', 'Sekolah asal'], ['NAMA AYAH', 'Nama ayah'],
    ['PEKERJAAN AYAH', 'Pekerjaan ayah'], ['NAMA IBU', 'Nama ibu'], ['PEKERJAAN IBU', 'Pekerjaan ibu']]
};

function pmkIdSheet_(url) {
  var s = String(url || '').trim(), m = /\/d\/([A-Za-z0-9_-]{20,})/.exec(s);
  if (m) return m[1];
  if (/^[A-Za-z0-9_-]{20,}$/.test(s)) return s;
  throw new Error('Tempel tautan Google Spreadsheet pemutakhiran data.');
}
function pmkHp_(s) {
  s = String(s || '').replace(/[^\d]/g, '').replace(/^62/, '0');
  if (/^8\d{8,11}$/.test(s)) s = '0' + s;
  return /^08\d{8,11}$/.test(s) ? s : '';
}
function pmkTeks_(s, min) {
  s = String(s || '').replace(/\s+/g, ' ').trim();
  if (s.length < (min || 3) || /^[\d\W]+$/.test(s) || /^(-|tidak ada|tdk ada|null|none)$/i.test(s)) return '';
  return s.slice(0, 200);
}

function pmkRencana_(idSheet) {
  var ss;
  try { ss = SpreadsheetApp.openById(idSheet); } catch (e) { throw new Error('Spreadsheet tidak bisa dibuka. Pastikan dibagikan ke akun lembaga.'); }
  var sh = ss.getSheetByName(PMK.LEMBAR);
  if (!sh) throw new Error('Lembar "' + PMK.LEMBAR + '" tidak ditemukan di spreadsheet ini.');
  try { PropertiesService.getScriptProperties().setProperty('PMK_SHEET', String(idSheet)); } catch (eP) {}   // v1.102.2: sumber foto & ttd formulir cetak
  var v = sh.getDataRange().getDisplayValues(), hd = (v[0] || []).map(function(x) { return String(x).trim().toLowerCase(); });
  if (hd.indexOf('nama') < 0 || hd.indexOf('nik') < 0) throw new Error('Lembar SISWA harus punya kolom nama dan nik (format pemutakhiran data).');
  var d = dpkDataSim_(), t = d.t, perNik = {}, perNisn = {}, perNT = {}, perN = {}, nikDipakai = {};
  d.sim.forEach(function(s) {
    if (s.nik) { perNik[s.nik] = s; nikDipakai[s.nik] = s.id; }
    if (s.nisn) perNisn[s.nisn] = s;
    perNT[dpkNorm_(s.nama) + '|' + s.tgl] = s;
    (perN[dpkNorm_(s.nama)] = perN[dpkNorm_(s.nama)] || []).push(s);
  });
  var bio = {}, tb = bioBaca_();
  for (var i = 1; i < tb.v.length; i++) {
    var id = sTeks_(absNilai_(tb, tb.v[i], 'ID WB')).trim();
    if (!id) continue;
    var o = {}; BIO.HDR.forEach(function(h) { o[h] = sTeks_(absNilai_(tb, tb.v[i], h)).trim(); });
    bio[id] = o;
  }
  var rencana = [], ditolak = [], tidakCocok = [], calon = [], dicek = {}, hitung = {};
  // lampiran (tab PENDAFTARAN): per siswa_id -> status verifikasi & tautan berkas
  var lampiran = {};
  try {
    var pv = ss.getSheetByName('PENDAFTARAN').getDataRange().getDisplayValues(), ph = pv[0].map(function(x) { return String(x).trim().toLowerCase(); });
    for (var q = 1; q < pv.length; q++) {
      var sid = String(pv[q][ph.indexOf('siswa_id')] || '').trim();
      if (sid) lampiran[sid] = { status: String(pv[q][ph.indexOf('status')] || '').trim(), url: String(pv[q][ph.indexOf('bundle_url')] || '').trim() };
    }
  } catch (eL) {}
  // rombel Data Induk per kode program kelas (mis. "C10" -> rombel "Kelas C10")
  var rombelProg = {};
  Object.keys(d.rombelSim).forEach(function(id) {
    var k = String(d.rombelSim[id]).toUpperCase().replace(/^\s*KELAS\s*/, '').replace(/[^A-Z0-9]/g, '');
    (rombelProg[k] = rombelProg[k] || []).push(id);
  });
  // calon yang sudah pernah didaftarkan dari form ini (KETERANGAN memuat id form)
  var sudahCalon = {};
  for (var z = 1; z < t.v.length; z++) {
    var ket = String(absNilai_(t, t.v[z], 'KETERANGAN') || ''), mm = /form pemutakhiran ([0-9a-f-]{8,})/i.exec(ket);
    if (mm) sudahCalon[mm[1]] = true;
  }
  for (var r = 1; r < v.length; r++) {
    var row = v[r], g = function(n) { var k = hd.indexOf(n); return k < 0 ? '' : String(row[k] || '').trim(); };
    var nama = g('nama').replace(/\s+/g, ' ');
    if (!nama) continue;
    var nikM = g('nik').replace(/\D/g, ''), nisnM = g('nisn').replace(/\D/g, ''), tgl = dpkTgl_(g('tanggal_lahir'));
    if (nisnM.length >= 8 && nisnM.length < 10) nisnM = ('0000000000' + nisnM).slice(-10);
    var s = (nikM && perNik[nikM]) || (nisnM && perNisn[nisnM]) || perNT[dpkNorm_(nama) + '|' + tgl] || ((perN[dpkNorm_(nama)] || []).length === 1 ? perN[dpkNorm_(nama)][0] : null);
    if (!s && /^\d{4}-\d{2}-\d{2}$/.test(tgl)) {   // v1.98.3: ejaan beda (mis. MUHAMAMAD vs Muhammad), tanggal lahir sama
      var kand = d.sim.filter(function(x) { return x.tgl === tgl && sswMirip_(x.nama, nama); });
      if (kand.length === 1) s = kand[0];
    }
    if (!s) {
      tidakCocok.push(nama + (g('program') ? ' (' + g('program') + ')' : ''));
      var idForm = g('id');
      if (idForm && sudahCalon[idForm]) continue;
      var prog = g('program').toUpperCase().replace(/[^A-Z0-9]/g, ''), rb = rombelProg[prog] || [];
      calon.push({ idForm: idForm || ('baris-' + (r + 1)), nama: nama, program: g('program'), idRombel: rb.length === 1 ? rb[0] : '', namaRombel: rb.length === 1 ? d.rombelSim[rb[0]] : '',
        tgl: /^\d{4}-\d{2}-\d{2}$/.test(tgl) ? tgl : '', jk: (g('jk').toUpperCase().slice(0, 1) === 'L' || g('jk').toUpperCase().slice(0, 1) === 'P') ? g('jk').toUpperCase().slice(0, 1) : '',
        nik: /^\d{16}$/.test(nikM) && !/^0000/.test(nikM) ? nikM : '', nisn: /^\d{10}$/.test(nisnM) ? nisnM : '', tempat: pmkTeks_(g('tempat_lahir'), 3),
        hp: pmkHp_(g('hp')), email: g('email'), agama: (PMK.AGAMA.filter(function(x) { return x.toLowerCase() === g('agama').toLowerCase(); })[0] || ''),
        alamat: pmkTeks_(g('alamat').replace(/,\s*Kode Pos\s*$/i, ''), 5), ayah: pmkTeks_(g('ayah_nama'), 3), ibu: pmkTeks_(g('ibu_nama'), 3),
        sekolahAsal: pmkTeks_(g('sekolah_asal'), 3), diisi: g('created_at'), lampiran: lampiran[idForm] || null });
      continue;
    }
    // pengaman: nama di lembar harus mirip nama Data Induk (mis. "Kiara Kiara" untuk RAFA -> lewati seluruh baris)
    var a = dpkNorm_(nama), b2 = dpkNorm_(s.nama), mirip = a === b2 || sswMirip_(nama, s.nama) || a.indexOf(b2) >= 0 || b2.indexOf(a) >= 0 ||
      nama.split(' ').some(function(x) { return x.length >= 4 && s.nama.toLowerCase().indexOf(x.toLowerCase()) >= 0; });
    if (!mirip) { ditolak.push(s.nama + ': nama di lembar "' + nama + '" berbeda jauh, baris dilewati'); continue; }
    if (dicek[s.id]) continue;
    dicek[s.id] = true;
    var wbRow = t.v[s.baris - 1], wbNilai = function(k) { var c = absCol_(t, k); return c < 0 ? null : String(wbRow[c] || '').trim(); };
    var isi = [], tolak = function(label, nilai, alasan) { ditolak.push(s.nama + ': ' + label + ' "' + String(nilai).slice(0, 40) + '" ' + alasan); };
    var usul = function(tempat, kolom, label, nilai) {
      if (!nilai) return;
      isi.push({ tempat: tempat, kolom: kolom, label: label, nilai: nilai });
      hitung[label] = (hitung[label] || 0) + 1;
    };
    // --- Data Induk ---
    if (wbNilai('NIK') === '' && g('nik')) {
      if (!/^\d{16}$/.test(nikM)) tolak('NIK', g('nik'), 'bukan 16 digit');
      else if (/^0000/.test(nikM)) tolak('NIK', g('nik'), 'tidak wajar (diawali 0000)');
      else if (nikDipakai[nikM] && nikDipakai[nikM] !== s.id) tolak('NIK', nikM, 'sudah dipakai siswa lain');
      else usul('WB', 'NIK', 'NIK', nikM);
    }
    if (wbNilai('NISN') === '' && g('nisn')) {
      if (!/^\d{10}$/.test(nisnM)) tolak('NISN', g('nisn'), 'bukan 10 digit');
      else usul('WB', 'NISN', 'NISN', nisnM);
    }
    if (wbNilai('TEMPAT LAHIR') === '') usul('WB', 'TEMPAT LAHIR', 'Tempat lahir', pmkTeks_(g('tempat_lahir'), 3));
    if (wbNilai('JENIS KELAMIN') === '') { var jk = g('jk').toUpperCase().slice(0, 1); if (jk === 'L' || jk === 'P') usul('WB', 'JENIS KELAMIN', 'Jenis kelamin', jk); }
    if (wbNilai('NO HP') === '' && g('hp')) { var hp = pmkHp_(g('hp')); if (hp) usul('WB', 'NO HP', 'No HP', hp); else tolak('No HP', g('hp'), 'bukan nomor HP'); }
    // --- Biodata ---
    var bo = bio[s.id] || {}, kosongBio = function(k) { return !String(bo[k] || '').trim(); };
    if (kosongBio('AGAMA') && g('agama')) {
      var ag = PMK.AGAMA.filter(function(x) { return x.toLowerCase() === g('agama').toLowerCase(); })[0];
      if (ag) usul('BIO', 'AGAMA', 'Agama', ag); else tolak('Agama', g('agama'), 'tidak dikenal');
    }
    if (kosongBio('ALAMAT') && kosongBio('KELURAHAN')) usul('BIO', 'ALAMAT', 'Alamat', pmkTeks_(g('alamat').replace(/,\s*Kode Pos\s*$/i, ''), 5));
    if (kosongBio('HP')) usul('BIO', 'HP', 'HP (biodata)', pmkHp_(g('hp')));
    if (kosongBio('SEKOLAH ASAL')) usul('BIO', 'SEKOLAH ASAL', 'Sekolah asal', pmkTeks_(g('sekolah_asal'), 3));
    if (kosongBio('NAMA AYAH')) usul('BIO', 'NAMA AYAH', 'Nama ayah', pmkTeks_(g('ayah_nama'), 3));
    if (kosongBio('PEKERJAAN AYAH')) usul('BIO', 'PEKERJAAN AYAH', 'Pekerjaan ayah', pmkTeks_(g('ayah_pekerjaan'), 3));
    if (kosongBio('NAMA IBU')) usul('BIO', 'NAMA IBU', 'Nama ibu', pmkTeks_(g('ibu_nama'), 3));
    if (kosongBio('PEKERJAAN IBU')) usul('BIO', 'PEKERJAAN IBU', 'Pekerjaan ibu', pmkTeks_(g('ibu_pekerjaan'), 3));
    if (isi.length) rencana.push({ id: s.id, nama: s.nama, rombel: d.rombelSim[s.rombel] || s.rombel, isi: isi });
  }
  return { rencana: rencana, ditolak: ditolak, tidakCocok: tidakCocok, calon: calon, hitung: hitung, baris: v.length - 1 };
}

function waAdminImporPemutakhiranPratinjau(token, url) {
  var p = wajibAdmin_(token);
  var r = pmkRencana_(pmkIdSheet_(url));
  var kunci = Utilities.getUuid().replace(/-/g, '');
  dpkCacheSimpan_('pmk_' + kunci, { oleh: p.id, rencana: r.rencana });
  return { kunci: kunci, baris: r.baris, siswa: r.rencana.length, kolom: r.rencana.reduce(function(n, x) { return n + x.isi.length; }, 0), hitung: r.hitung,
    rencana: r.rencana, ditolak: r.ditolak, tidakCocok: r.tidakCocok, calon: r.calon };
}

function waAdminImporPemutakhiranTerapkan(token, kunci) {
  var p = wajibAdmin_(token);
  var d = dpkCacheAmbil_('pmk_' + String(kunci || ''));
  if (!d) throw new Error('Pratinjau sudah kedaluwarsa. Ulangi pratinjau.');
  if (d.oleh !== p.id) throw new Error('Pratinjau ini dibuat oleh akun lain.');
  var lk = LockService.getScriptLock();
  lk.waitLock(30000);
  var nWb = 0, nBio = 0, waktu = absWaktu_();
  try {
    absLupakan_();
    wbuTunda_(); wbuOleh_(p.nama);
    var t = absBaca_('WARGA BELAJAR'), barisWb = {};
    for (var i = 1; i < t.v.length; i++) { var id = sTeks_(absNilai_(t, t.v[i], 'ID WB')).trim(); if (id) barisWb[id] = i; }
    var tb = bioBaca_(), barisBio = {}, bioBaru = [];
    for (var j = 1; j < tb.v.length; j++) { var idb = sTeks_(absNilai_(tb, tb.v[j], 'ID WB')).trim(); if (idb) barisBio[idb] = j; }
    d.rencana.forEach(function(x) {
      var iw = barisWb[x.id];
      if (iw !== undefined) {
        // hanya sel yang dilengkapi (sel lain, mis. tanggal lahir, tidak disentuh)
        x.isi.filter(function(u) { return u.tempat === 'WB'; }).forEach(function(u) {
          var c = absCol_(t, u.kolom);
          if (c >= 0 && !String(t.v[iw][c] || '').trim()) { t.sh.getRange(iw + 1, c + 1).setNumberFormat('@').setValue(u.nilai); nWb++; }
        });
      }
      var isiBio = x.isi.filter(function(u) { return u.tempat === 'BIO'; });
      if (!isiBio.length) return;
      var ib = barisBio[x.id];
      var rb = ib !== undefined ? tb.v[ib].slice() : absBaris_(tb, { 'ID WB': x.id, 'NAMA': bioTeks_(x.nama) });
      var ubahB = false;
      isiBio.forEach(function(u) {
        var c = absCol_(tb, u.kolom);
        if (c >= 0 && !String(rb[c] || '').trim()) { rb[c] = bioTeks_(u.nilai); ubahB = true; nBio++; }
      });
      if (!ubahB) return;
      var cD = absCol_(tb, 'DIPERBARUI'); if (cD >= 0) rb[cD] = waktu;
      if (ib !== undefined) tb.sh.getRange(ib + 1, 1, 1, rb.length).setNumberFormat('@').setValues([rb]);
      else { bioBaru.push(rb); barisBio[x.id] = -1; }
    });
    if (bioBaru.length) tb.sh.getRange(tb.sh.getLastRow() + 1, 1, bioBaru.length, bioBaru[0].length).setNumberFormat('@').setValues(bioBaru);
    wbuKirim_();
    try { SpreadsheetApp.flush(); } catch (eF) {}
  } finally { wbuBatal_(); lk.releaseLock(); }
  try { CacheService.getScriptCache().remove('pmk_' + String(kunci) + '_n'); } catch (eC) {}
  try { absLupakan_(); } catch (eL) {}
  catat_(p.peran, '-', p.nama, 'Lengkapi dari pemutakhiran', nWb + ' kolom Data Induk, ' + nBio + ' kolom biodata (' + d.rencana.length + ' siswa)', 'OK');
  return { sukses: true, siswa: d.rencana.length, dataInduk: nWb, biodata: nBio };
}

// v1.98.3: daftarkan baris lembar SISWA yang belum ada di Data Induk sebagai warga belajar status "Calon"
// (pendaftar lewat form lama). Data dibaca ulang dari lembar saat ini; admin memilih baris (idForm).
function waAdminImporPemutakhiranCalon(token, url, idForm) {
  var p = wajibAdmin_(token);
  var ids = (Array.isArray(idForm) ? idForm : [idForm]).map(String).filter(String);
  if (!ids.length) throw new Error('Pilih calon yang akan didaftarkan.');
  var r = pmkRencana_(pmkIdSheet_(url)), pilih = r.calon.filter(function(c) { return ids.indexOf(c.idForm) >= 0; });
  if (!pilih.length) throw new Error('Calon tidak ditemukan atau sudah terdaftar. Ulangi pratinjau.');
  var lk = LockService.getScriptLock();
  lk.waitLock(30000);
  var hasil = [];
  try {
    absLupakan_();
    wbuOleh_(p.nama);
    var t = absBaca_('WARGA BELAJAR'), ada = [];
    // v1.158.2: sudah ada di Data Induk bila NIK / NISN / nama + tanggal lahir sama (bukan hanya NIK)
    for (var i = 1; i < t.v.length; i++) {
      ada.push({ id: sTeks_(absNilai_(t, t.v[i], 'ID WB')).trim(), nik: absNilai_(t, t.v[i], 'NIK'), nisn: absNilai_(t, t.v[i], 'NISN'),
        nama: sTeks_(absNilai_(t, t.v[i], 'NAMA WB')).trim(), tgl: absTgl_(absNilai_(t, t.v[i], 'TANGGAL LAHIR')), status: sTeks_(absNilai_(t, t.v[i], 'STATUS')).trim() });
    }
    var rows = [], emailBaru = {};
    pilih.forEach(function(c) {
      if (gdiCariSama_(ada, c).length) return;
      // v1.193.0: email yang sudah dipakai orang lain dikosongkan, calon tetap didaftarkan
      var em = eutRapi_(c.email), emDipakai = !!em && (emailBaru[em] || !!eutPemilik_(em, { jenis: 'siswa', nama: c.nama, tgl: c.tgl }));
      if (em) emailBaru[em] = true;
      var idWb = 'WB-' + absId_().toUpperCase();
      rows.push(absBaris_(t, {
        'ID WB': idWb, 'NAMA WB': c.nama, 'NIK': c.nik, 'NISN': c.nisn, 'JENIS KELAMIN': c.jk, 'TEMPAT LAHIR': c.tempat, 'TANGGAL LAHIR': c.tgl,
        'AGAMA': c.agama, 'ALAMAT': c.alamat, 'NO HP': c.hp, 'HP': c.hp, 'EMAIL': emDipakai ? '' : c.email, 'NAMA AYAH': c.ayah, 'NAMA IBU': c.ibu,
        'SEKOLAH ASAL': c.sekolahAsal, 'PROGRAM': c.program, 'STATUS': 'Calon',
        'KETERANGAN': ('Pendaftaran form pemutakhiran ' + c.idForm + (c.diisi ? ' (diisi ' + c.diisi + ')' : '') + ', kelas tujuan ' + (c.namaRombel || c.program || '-') +
          (c.lampiran ? '; lampiran ' + (c.lampiran.status || '-') + (c.lampiran.url ? ': ' + c.lampiran.url : '') : '; tanpa lampiran') + (emDipakai ? '; email dikosongkan, sudah dipakai akun lain' : '')).slice(0, 480)
      }));
      ada.push({ id: idWb, nik: c.nik, nisn: c.nisn, nama: c.nama, tgl: c.tgl, status: 'Calon' });
      hasil.push({ idWb: idWb, nama: c.nama, rombel: c.namaRombel || c.program, form: c.idForm });
    });
    if (rows.length) {
      var r0 = t.sh.getLastRow() + 1;
      // v1.99.1: NIK/NISN/HP disimpan sebagai TEKS (sebelumnya angka -> nol di depan NISN hilang)
      ['NIK', 'NISN', 'NO HP', 'HP'].forEach(function(k) { var c = absCol_(t, k); if (c >= 0) t.sh.getRange(r0, c + 1, rows.length, 1).setNumberFormat('@'); });
      t.sh.getRange(r0, 1, rows.length, rows[0].length).setValues(rows);
      // biodata (agama, alamat, orang tua, sekolah asal) -> tab BIODATA WB (WARGA BELAJAR tidak punya kolomnya)
      try {
        var b = bioBaca_(), waktu = absWaktu_(), bRows = [];
        pilih.forEach(function(c) {
          var h = hasil.filter(function(x) { return x.nama === c.nama && x.form === c.idForm; })[0];
          if (!h) return;
          bRows.push(absBaris_(b, { 'ID WB': h.idWb, 'NAMA': bioTeks_(c.nama), 'AGAMA': bioTeks_(c.agama), 'ALAMAT': bioTeks_(c.alamat), 'HP': bioTeks_(c.hp),
            'SEKOLAH ASAL': bioTeks_(c.sekolahAsal), 'NAMA AYAH': bioTeks_(c.ayah), 'NAMA IBU': bioTeks_(c.ibu), 'DIPERBARUI': waktu }));
        });
        if (bRows.length) b.sh.getRange(b.sh.getLastRow() + 1, 1, bRows.length, bRows[0].length).setNumberFormat('@').setValues(bRows);
      } catch (eB) {}
    }
    try { SpreadsheetApp.flush(); } catch (eF) {}
  } finally { lk.releaseLock(); }
  try { absLupakan_(); if (typeof indSegarkan_ === 'function') indSegarkan_(); } catch (eS) {}
  catat_(p.peran, '-', p.nama, 'Calon dari form pemutakhiran', hasil.map(function(x) { return x.nama; }).join(', '), 'OK');
  return { sukses: true, didaftarkan: hasil };
}
