// ============================================================================
// BIAYA STANDAR OTOMATIS (v1.102.0)
// Semua nominal & aturan diatur di Pengaturan > Biaya Standar (script property TH_BIAYA_STANDAR):
//  - Siswa BARU (terdeteksi setelah fitur diaktifkan): Pendaftaran; Biaya Pendidikan SEKALI bila usia > batas usia
//    pada tahun daftar ATAU mendaftar setelah bulan batas (sesuai paket A/B/C). Aktivasi QR memakai tagihan AQR
//    yang sudah ada (sasaran semua siswa) sehingga tidak dibuat ulang.
//  - SEMUA siswa aktif: UTS & UAS (sesuai jumlah per tahun), UPK untuk kelas akhir. Tagihan muncul H-N (bawaan H-6)
//    sebelum ujian. Tanggal: masa ujian yang DITETAPKAN untuk siswa itu (prioritas), selain itu draft kalender akademik.
//  - Anti dobel: siswa yang sudah tercakup tagihan sejenis (buatan sistem ini atau tagihan manual: nama/kategori,
//    tahun pelajaran & semester) dilewati. Siswa baru yang sudah punya tagihan pendaftaran/pendidikan juga dilewati.
//  - Catatan di tab BIAYA STANDAR: siswa lama saat diaktifkan (LAMA), siswa baru yang sudah diproses (DAF/DIK),
//    dan tagihan ujian per jadwal (UJIAN). Rencana biaya per siswa sampai kelas akhir bisa dicetak.
// ============================================================================
var BS = {
  PROP: 'TH_BIAYA_STANDAR',
  TAB: 'BIAYA STANDAR',
  HDR: ['KUNCI', 'JENIS', 'ID WB', 'ID TAGIHAN', 'JUMLAH', 'WAKTU', 'KETERANGAN'],
  KAT: { UTS: 'BSUTS', UAS: 'BSUAS', UPK: 'BSUPK' },
  NAMA_KAT: { UTS: 'Biaya UTS', UAS: 'Biaya UAS', UPK: 'Biaya UPK' },
  BAWAAN: { aktif: false, daftar: 200000, aqr: 20000, uts: 25000, uas: 25000, upk: 50000, didik: { A: 1000000, B: 1300000, C: 1500000 },
    utsPerTahun: 2, uasPerTahun: 2, usia: 21, bulanBatas: 8, hariSebelum: 6, tempoDaftarHari: 7, mulai: '' },
  // pengenal tagihan ujian buatan manual (termasuk istilah Kurikulum Merdeka: ASTS/ASAS/ASAT, kategori ASM)
  POLA: { UTS: /\b(UTS|PTS|ASTS)\b|tengah\s+semester|sumatif\s+tengah/i, UAS: /\b(UAS|PAS|PAT|ASAS|ASAT)\b|akhir\s+semester|akhir\s+tahun|sumatif\s+akhir/i, UPK: /\bUPK\b|pendidikan\s+kesetaraan/i }
};

function bsAturan_() {
  var a = JSON.parse(JSON.stringify(BS.BAWAAN));
  try {
    var s = JSON.parse(PropertiesService.getScriptProperties().getProperty(BS.PROP) || '{}');
    Object.keys(s).forEach(function(k) { if (k === 'didik' && s.didik) Object.keys(s.didik).forEach(function(p) { a.didik[p] = s.didik[p]; }); else a[k] = s[k]; });
  } catch (e) {}
  return a;
}
function bsTab_() { return absBaca_(BS.TAB, BS.HDR); }
function bsCatatan_() {
  var t = bsTab_(), out = { lama: {}, baru: {}, ujian: {} };
  for (var i = 1; i < t.v.length; i++) {
    var g = function(h) { return sTeks_(absNilai_(t, t.v[i], h)).trim(); };
    var j = g('JENIS'), id = g('ID WB');
    if (j === 'LAMA') out.lama[id] = true;
    else if (j === 'DAF' || j === 'DIK') (out.baru[id] = out.baru[id] || {})[j] = g('KETERANGAN') || g('ID TAGIHAN') || '1';
    else if (j === 'UJIAN') out.ujian[g('KUNCI')] = { idTagihan: g('ID TAGIHAN'), baris: i + 1 };
  }
  return out;
}
function bsCatat_(baris) {
  if (!baris.length) return;
  var t = bsTab_(), sh = t.sh, w = absWaktu_();
  var rows = baris.map(function(b) { return absBaris_(t, { 'KUNCI': b.kunci || '', 'JENIS': b.jenis, 'ID WB': b.idWb || '', 'ID TAGIHAN': b.idTagihan || '', 'JUMLAH': b.jumlah || '', 'WAKTU': w, 'KETERANGAN': b.ket || '' }); });
  var r0 = sh.getLastRow() + 1;
  sh.getRange(r0, 1, rows.length, rows[0].length).setNumberFormat('@').setValues(rows);
}

// ---------- rombel: nomor kelas, paket, kelas akhir ----------
function bsKelas_(namaRombel) { var m = /(\d{1,2})(?!.*\d)/.exec(String(namaRombel || '')); return m ? Number(m[1]) : 0; }
function bsPaketKelas_(k) { return k >= 1 && k <= 6 ? 'A' : (k <= 9 ? 'B' : (k <= 12 ? 'C' : '')); }
function bsKelasAkhir_(paket) { return paket === 'A' ? 6 : (paket === 'B' ? 9 : (paket === 'C' ? 12 : 0)); }

// ---------- jadwal ujian: draft kalender + masa ditetapkan (prioritas) ----------
// Hasil: [{kunci, jenis, smt, tahun, tanggal, sumber, idMasa, siswa:[idWb]}]; siswa = siswa aktif berombel (UPK: kelas akhir).
function bsJadwal_(a) {
  var cfg = taBaca_(), tahun = cfg.label || absSim_().tahun, rb = honProgramRombel_(), now = Date.now();
  var wbs = keuWbSemua_().filter(function(w) { return w.aktif && w.idRombel; });
  var akhir = function(w) { var r = rb[w.idRombel]; return !!r && ujsKelasAkhir_(r.nama); };
  var masa = [];
  try { masa = muSemua_().filter(function(m) { return m.status === 'Ditetapkan'; }); } catch (e) {}
  var out = [];
  var tambah = function(jenis, smt, sesi) {
    var kal = sesi ? taInfo_(cfg, smt, sesi, now).mulaiIso : '';
    var calon = wbs.filter(function(w) { return jenis !== 'UPK' || akhir(w); }), sisa = {};
    calon.forEach(function(w) { sisa[w.id] = true; });
    masa.filter(function(m) { return m.jenis === jenis && (jenis === 'UPK' || Number(m.smt) === smt); }).forEach(function(m) {
      var pilih = muPilihWb_(m), rombel = null;
      if (m.peserta.mode === 'rombel') { rombel = {}; m.peserta.rombel.forEach(function(r) { rombel[String(r)] = true; }); }
      var ids = calon.filter(function(w) { return sisa[w.id] && (pilih ? pilih[w.id] : (rombel ? rombel[w.idRombel] : true)); }).map(function(w) { return w.id; });
      ids.forEach(function(id) { delete sisa[id]; });
      if (ids.length) out.push({ kunci: 'UJ|' + jenis + '|' + tahun + '|' + smt + '|' + m.id, jenis: jenis, smt: smt, tahun: tahun, tanggal: m.dari, sumber: 'Masa ujian: ' + m.nama, idMasa: m.id, siswa: ids });
    });
    var rest = Object.keys(sisa);
    if (rest.length && kal) out.push({ kunci: 'UJ|' + jenis + '|' + tahun + '|' + smt + '|KAL', jenis: jenis, smt: smt, tahun: tahun, tanggal: kal, sumber: 'Draft kalender akademik', idMasa: '', siswa: rest });
  };
  var nSmt = Math.min(2, cfg.jumlahSemester || 2);
  for (var s = 1; s <= nSmt; s++) {
    if (s <= Number(a.utsPerTahun)) tambah('UTS', s, cfg.uts);
    if (s <= Number(a.uasPerTahun)) tambah('UAS', s, cfg.uas);
  }
  tambah('UPK', nSmt, cfg.upk || 0);
  return out.sort(function(x, y) { return String(x.tanggal).localeCompare(String(y.tanggal)); });
}
function bsTglTambah_(iso, hari) {
  var d = new Date(String(iso).slice(0, 10) + 'T00:00:00+07:00');
  return Utilities.formatDate(new Date(d.getTime() + hari * 86400000), absTz_(), 'yyyy-MM-dd');
}

// Tagihan yang sudah ada (manual / sistem) yang menutup ujian [jenis, tahun, smt] sekitar [tanggal].
function bsTagihanSejenis_(tags, jenis, tahun, smt, tanggal) {
  return tags.filter(function(t) {
    if (t.kategori === BS.KAT[jenis]) return String(t.keterangan || '').indexOf('|' + tahun + '|' + smt + '|') >= 0 || (t.tahun === tahun && bsSmtNama_(t.nama) === smt);
    // dikenali dari NAMA tagihan saja (keterangan sering menyebut "UAS" sebagai pengingat); biaya pendidikan bukan tagihan ujian
    if (bsIsDidik_(t) || /pendaftaran/i.test(t.nama) || !BS.POLA[jenis].test(t.nama)) return false;
    if (t.tahun && tahun && t.tahun !== tahun) return false;
    var sm = bsSmtNama_(t.nama);
    if (sm) return jenis === 'UPK' || sm === smt;
    // tanpa keterangan semester: jatuh tempo dalam ±60 hari dari tanggal ujian, atau tanpa jatuh tempo (anggap sudah ada)
    if (!t.jatuhTempo || !tanggal) return true;
    var selisih = Math.abs(new Date(t.jatuhTempo + 'T00:00:00').getTime() - new Date(String(tanggal).slice(0, 10) + 'T00:00:00').getTime()) / 86400000;
    return selisih <= 60;
  });
}
function bsSmtNama_(s) {
  s = String(s || '');
  var m = /semester\s*(1|2|i{1,2}|ganjil|genap)\b/i.exec(s) || /\b(?:UTS|UAS|PTS|PAS|ASTS|ASAS)\s*-?\s*(1|2)\b/i.exec(s);
  if (!m) return /\b(PAT|ASAT)\b|akhir\s+tahun/i.test(s) ? 2 : 0;
  var x = m[1].toLowerCase();
  return x === '1' || x === 'i' || x === 'ganjil' ? 1 : 2;
}

// ---------- rencana proses (dipakai pratinjau & eksekusi) ----------
function bsRencana_(a) {
  var hari = absHariIni_(), cat = bsCatatan_(), tags = keuTagSemua_().data, wbAll = keuWbSemua_(), wbPeta = {};
  wbAll.forEach(function(w) { wbPeta[w.id] = w; });
  var ujian = bsJadwal_(a).map(function(g) {
    var muncul = bsTglTambah_(g.tanggal, -Number(a.hariSebelum || 6));
    var sejenis = bsTagihanSejenis_(tags, g.jenis, g.tahun, g.smt, g.tanggal);
    var sudah = [], baru = [];
    g.siswa.forEach(function(id) {
      var w = wbPeta[id];
      (w && sejenis.some(function(t) { return keuKena_(t, w); }) ? sudah : baru).push(id);
    });
    var status = String(g.tanggal) < hari ? 'Lewat' : (hari >= muncul ? 'Waktunya ditagih' : 'Menunggu H-' + a.hariSebelum);
    return { kunci: g.kunci, jenis: g.jenis, smt: g.smt, tahun: g.tahun, tanggal: g.tanggal, muncul: muncul, sumber: g.sumber, status: status,
      jumlah: Number(a[g.jenis.toLowerCase()]) || 0, siswa: g.siswa.length, sudahAda: sudah.length, akanDitagih: baru, tercatat: cat.ujian[g.kunci] || null };
  });
  // siswa baru: belum tercatat LAMA & belum diproses lengkap
  var baru = [];
  if (a.mulai) {
    var rb = honProgramRombel_(), bio = {}, wb = absBaca_('WARGA BELAJAR');
    for (var i = 1; i < wb.v.length; i++) {
      var id = sTeks_(absNilai_(wb, wb.v[i], 'ID WB')).trim();
      if (id) bio[id] = { tglLahir: absTgl_(absNilai_(wb, wb.v[i], 'TANGGAL LAHIR')), ket: sTeks_(absNilai_(wb, wb.v[i], 'KETERANGAN')) };
    }
    wbAll.forEach(function(w) {
      if (cat.lama[w.id] || !(w.aktif || w.calon)) return;
      var sd = cat.baru[w.id] || {};
      if (sd.DAF && sd.DIK) return;
      var kena = function(re, kat) { return tags.some(function(t) { return (t.kategori === kat || re.test(t.nama)) && keuKena_(t, w); }); };
      var daf = sd.DAF ? null : (kena(/pendaftaran/i, typeof RF !== 'undefined' ? RF.KAT_DAF : 'DAF') ? 'sudah ada' : 'buat');
      var info = bio[w.id] || {}, wajib = rlWajibDidikAturan_(a, info.tglLahir, hari);
      var paket = rlPaket_(w.program) || bsPaketKelas_(bsKelas_(w.namaRombel)) || bsPaketDariKet_(info.ket);
      var dik = sd.DIK ? null : (!wajib.wajib ? 'tidak wajib' : (kena(/biaya\s+pendidikan/i, typeof RL !== 'undefined' ? RL.KAT_DIK : 'DIK') ? 'sudah ada' : (paket ? 'buat' : 'tunggu paket')));
      if (!daf && !dik) return;
      baru.push({ idWb: w.id, nama: w.nama, rombel: w.namaRombel || (w.calon ? 'Calon' : ''), daftar: daf, didik: dik, alasanDidik: wajib.alasan, paket: paket,
        jumlahDidik: paket ? Number(a.didik[paket]) || 0 : 0 });
    });
  }
  return { ujian: ujian, baru: baru };
}
function bsPaketDariKet_(ket) { var m = /kelas tujuan\s*(\d{1,2})/i.exec(String(ket || '')); return m ? bsPaketKelas_(Number(m[1])) : ''; }
// Seperti rlWajibDidik_, memakai batas dari pengaturan biaya standar.
function rlWajibDidikAturan_(a, tglLahir, tglDaftar) {
  var thL = Number(String(tglLahir || '').slice(0, 4)), thD = Number(String(tglDaftar).slice(0, 4)), blD = Number(String(tglDaftar).slice(5, 7));
  var usia = thL ? thD - thL : 0, batas = Number(a.usia) || 21, bulan = Number(a.bulanBatas) || 8;
  if (usia > batas) return { wajib: true, alasan: 'Usia ' + usia + ' tahun (lebih dari ' + batas + ')' };
  if (blD > bulan) return { wajib: true, alasan: 'Mendaftar setelah bulan ke-' + bulan };
  return { wajib: false, alasan: thL ? 'Usia ' + usia + ' tahun, mendaftar sebelum batas' : 'Tanggal lahir belum diisi' };
}

// ---------- eksekusi ----------
function bsProses_(a, oleh) {
  var r = bsRencana_(a), hari = absHariIni_(), hasil = { ujian: 0, siswaUjian: 0, daftar: 0, didik: 0 };
  var lock = LockService.getScriptLock();
  lock.waitLock(30000);
  try {
    in2KunciMulai_();   // Rancangan 03b: baca segar; simpan sebelum kunci dilepas
    var catat = [], tt = absBaca_(KEU.TAB_TAG, KEU.HDR_TAG);
    r.ujian.forEach(function(g) {
      if (g.status !== 'Waktunya ditagih' || !g.akanDitagih.length || !g.jumlah) return;
      rfKategori_(BS.KAT[g.jenis], BS.NAMA_KAT[g.jenis], 'Pemasukan');
      var nama = (g.jenis === 'UPK' ? 'Biaya UPK' : 'Biaya ' + g.jenis + ' Semester ' + g.smt) + ' ' + g.tahun;
      if (g.tercatat && g.tercatat.idTagihan) {
        // tambahkan siswa ke tagihan yang sudah dibuat untuk jadwal ini
        tt = absBaca_(KEU.TAB_TAG, KEU.HDR_TAG);
        for (var i = 1; i < tt.v.length; i++) {
          if (sTeks_(absNilai_(tt, tt.v[i], 'ID TAGIHAN')).trim() !== g.tercatat.idTagihan) continue;
          var c = absCol_(tt, 'NILAI SASARAN'), lama = sTeks_(tt.v[i][c]).split(',').filter(String);
          tt.sh.getRange(i + 1, c + 1).setNumberFormat('@').setValue(lama.concat(g.akanDitagih).join(','));
          break;
        }
        hasil.siswaUjian += g.akanDitagih.length;
        return;
      }
      var id = 'TAG-BS-' + absId_().toUpperCase();
      tt.sh.appendRow(absBaris_(tt, { 'ID TAGIHAN': id, 'NAMA': nama, 'KATEGORI': BS.KAT[g.jenis], 'JUMLAH': g.jumlah, 'SASARAN': 'Siswa', 'NILAI SASARAN': g.akanDitagih.join(','),
        'JATUH TEMPO': g.tanggal, 'KETERANGAN': 'Biaya standar otomatis · ' + g.sumber + ' · ' + g.kunci + '|', 'TAHUN PELAJARAN': g.tahun, 'AKTIF': true,
        'DIBUAT OLEH': 'Sistem (biaya standar)', 'DIBUAT PADA': absWaktu_() }));
      catat.push({ kunci: g.kunci, jenis: 'UJIAN', idTagihan: id, jumlah: g.jumlah, ket: nama });
      hasil.ujian++; hasil.siswaUjian += g.akanDitagih.length;
      try { npTagihanBaru_(id); } catch (eN) {}
    });
    r.baru.forEach(function(s) {
      var jt = bsTglTambah_(hari, Number(a.tempoDaftarHari) || 7);
      if (s.daftar === 'buat' && Number(a.daftar) > 0) {
        rfKategori_(RF.KAT_DAF, 'Pendaftaran', 'Pemasukan');
        var idD = 'TAG-BS-' + absId_().toUpperCase();
        tt.sh.appendRow(absBaris_(tt, { 'ID TAGIHAN': idD, 'NAMA': 'Biaya Pendaftaran - ' + s.nama, 'KATEGORI': RF.KAT_DAF, 'JUMLAH': Number(a.daftar), 'SASARAN': 'Siswa',
          'NILAI SASARAN': s.idWb, 'JATUH TEMPO': jt, 'KETERANGAN': 'Biaya standar otomatis · pendaftaran', 'TAHUN PELAJARAN': absSim_().tahun, 'AKTIF': true,
          'DIBUAT OLEH': 'Sistem (biaya standar)', 'DIBUAT PADA': absWaktu_() }));
        catat.push({ jenis: 'DAF', idWb: s.idWb, idTagihan: idD, jumlah: a.daftar });
        hasil.daftar++;
      } else if (s.daftar) catat.push({ jenis: 'DAF', idWb: s.idWb, ket: s.daftar });
      if (s.didik === 'buat' && s.jumlahDidik > 0) {
        rfKategori_(RL.KAT_DIK, 'Biaya Pendidikan', 'Pemasukan');
        var idP = 'TAG-BS-' + absId_().toUpperCase();
        tt.sh.appendRow(absBaris_(tt, { 'ID TAGIHAN': idP, 'NAMA': 'Biaya Pendidikan Paket ' + s.paket + ' - ' + s.nama, 'KATEGORI': RL.KAT_DIK, 'JUMLAH': s.jumlahDidik, 'SASARAN': 'Siswa',
          'NILAI SASARAN': s.idWb, 'JATUH TEMPO': '', 'KETERANGAN': 'Biaya standar otomatis · ' + s.alasanDidik, 'TAHUN PELAJARAN': absSim_().tahun, 'AKTIF': true,
          'DIBUAT OLEH': 'Sistem (biaya standar)', 'DIBUAT PADA': absWaktu_() }));
        catat.push({ jenis: 'DIK', idWb: s.idWb, idTagihan: idP, jumlah: s.jumlahDidik });
        hasil.didik++;
      } else if (s.didik && s.didik !== 'tunggu paket') catat.push({ jenis: 'DIK', idWb: s.idWb, ket: s.didik });
    });
    bsCatat_(catat);
  } catch (eKunci) { in2KunciGagal_(); throw eKunci; } finally { try { in2KunciSelesai_(); } finally { lock.releaseLock(); } }
  try { absLupakan_(KEU.TAB_TAG); } catch (eL) {}
  if (hasil.ujian || hasil.siswaUjian || hasil.daftar || hasil.didik) {
    try { catat_('Sistem', '-', oleh || 'Sistem', 'Biaya standar', JSON.stringify(hasil), 'OK'); } catch (eC) {}
  }
  return hasil;
}
// Dipanggil pemicu harian (pemicuNotifHarian).
function bsHarian_() {
  var a = bsAturan_();
  if (!a.aktif) return null;
  if (typeof ksbAntrean_ === 'function') ksbAntrean_(true);   // v1.105.0 (K3)
  var h = bsProses_(a, 'Pemicu harian');
  if (typeof ksbKotor_ === 'function') ksbKotor_();   // v1.105.0 (K2)
  return h;
}

// ---------- endpoint ----------
function bsWajibAtur_(token) {
  var p = stafDariToken_(token);
  keuWajib_(p, 'catat');
  return p;
}
function waStafTagihanBiayaStandar(token) {
  var p = stafDariToken_(token), r = keuWajib_(p, 'lihat'), a = bsAturan_();
  var rc = bsRencana_(a);
  return { aturan: a, ujian: rc.ujian.map(function(g) { var x = JSON.parse(JSON.stringify(g)); x.akanDitagih = g.akanDitagih.length; x.tercatat = !!g.tercatat; return x; }),
    baru: rc.baru, didik: bsDidikDaftar_(), catat: r.catat, hari: absHariIni_() };
}
// d: pengaturan (semua opsional)
function waStafTagihanBiayaStandarSimpan(token, d) {
  var p = bsWajibAtur_(token);
  d = d || {};
  var a = bsAturan_(), angka = function(v, min, max, nama) { var n = Math.round(Number(v)); if (!(n >= min && n <= max)) throw new Error(nama + ' harus ' + min + '–' + max + '.'); return n; };
  if (d.daftar !== undefined) a.daftar = angka(d.daftar, 0, 100000000, 'Biaya pendaftaran');
  if (d.aqr !== undefined) a.aqr = angka(d.aqr, 0, 10000000, 'Biaya aktivasi QR');
  ['uts', 'uas', 'upk'].forEach(function(k) { if (d[k] !== undefined) a[k] = angka(d[k], 0, 100000000, 'Biaya ' + k.toUpperCase()); });
  if (d.didik) ['A', 'B', 'C'].forEach(function(k) { if (d.didik[k] !== undefined) a.didik[k] = angka(d.didik[k], 0, 1000000000, 'Biaya pendidikan Paket ' + k); });
  if (d.utsPerTahun !== undefined) a.utsPerTahun = angka(d.utsPerTahun, 0, 2, 'Jumlah UTS per tahun');
  if (d.uasPerTahun !== undefined) a.uasPerTahun = angka(d.uasPerTahun, 0, 2, 'Jumlah UAS per tahun');
  if (d.usia !== undefined) a.usia = angka(d.usia, 10, 60, 'Batas usia');
  if (d.bulanBatas !== undefined) a.bulanBatas = angka(d.bulanBatas, 1, 12, 'Bulan batas');
  if (d.hariSebelum !== undefined) a.hariSebelum = angka(d.hariSebelum, 0, 60, 'Hari sebelum ujian');
  if (d.tempoDaftarHari !== undefined) a.tempoDaftarHari = angka(d.tempoDaftarHari, 0, 90, 'Jatuh tempo pendaftaran');
  if (d.aktif !== undefined) {
    a.aktif = d.aktif === true;
    if (a.aktif && !a.mulai) {
      // siswa yang sudah ada saat diaktifkan = siswa lama (tidak dikenai pendaftaran/pendidikan otomatis)
      var cat = bsCatatan_(), lama = [];
      keuWbSemua_().forEach(function(w) { if (!cat.lama[w.id]) lama.push({ jenis: 'LAMA', idWb: w.id }); });
      bsCatat_(lama);
      a.mulai = absWaktu_();
    }
  }
  PropertiesService.getScriptProperties().setProperty(BS.PROP, JSON.stringify(a));
  // biaya Aktivasi QR: dipakai saat tagihan AQR dibuat (aqrTagihan_); tagihan AQR yang sudah ada tidak diubah
  catat_(p.peran, '-', p.nama, 'Atur biaya standar', JSON.stringify(d).slice(0, 300), 'OK');
  if (a.aktif) try { npPastikanPemicu_(); } catch (eP) {}
  return { sukses: true, aturan: a };
}
function waStafTagihanBiayaStandarProses(token) {
  var p = bsWajibAtur_(token), a = bsAturan_();
  if (!a.aktif) throw new Error('Aktifkan biaya standar otomatis dulu.');
  return bsProses_(a, p.nama);
}

// v1.102.0: tagihan biaya pendidikan per siswa + potongan (keringanan) yang sudah diberikan
function bsIsDidik_(t) { return t.kategori === (typeof RL !== 'undefined' ? RL.KAT_DIK : 'DIK') || /biaya\s+pendidikan/i.test(t.nama); }
function bsDidikDaftar_(hanyaWb) {
  var tags = keuTagSemua_().data.filter(function(t) { return t.aktif && bsIsDidik_(t); });
  if (!tags.length) return [];
  var wbs = keuWbSemua_().filter(function(w) { return !hanyaWb || w.id === hanyaWb; }), pb = keuBayarPeta_(), out = [];
  tags.forEach(function(t) {
    keuRinci_(t, wbs, pb).forEach(function(r) {
      out.push({ idTagihan: t.id, tagihan: t.nama, idWb: r.idWb, nama: r.nama, rombel: r.namaRombel, jumlah: r.tagihan, potongan: r.keringanan, dibayar: r.dibayar, sisa: r.sisa, status: r.status });
    });
  });
  return out.sort(function(a, b) { return (a.sisa > 0 ? 0 : 1) - (b.sisa > 0 ? 0 : 1) || a.nama.localeCompare(b.nama); });
}

// ---------- rencana biaya per siswa sampai kelas akhir ----------
function bsRencanaSiswa_(idWb) {
  var a = bsAturan_(), w = keuWbSemua_().filter(function(x) { return x.id === String(idWb); })[0];
  if (!w) throw new Error('Siswa tidak ditemukan.');
  var cfg = taBaca_(), tahun = cfg.label || absSim_().tahun, th0 = Number(String(tahun).slice(0, 4)) || new Date().getFullYear();
  var kelas = bsKelas_(w.namaRombel), paket = rlPaket_(w.program) || bsPaketKelas_(kelas), akhir = bsKelasAkhir_(paket);
  var wb = absBaca_('WARGA BELAJAR'), tglLahir = '';
  for (var i = 1; i < wb.v.length; i++) if (sTeks_(absNilai_(wb, wb.v[i], 'ID WB')).trim() === w.id) { tglLahir = absTgl_(absNilai_(wb, wb.v[i], 'TANGGAL LAHIR')); break; }
  var awal = [{ uraian: 'Biaya pendaftaran', jumlah: Number(a.daftar) }, { uraian: 'Aktivasi QR ID Card', jumlah: Number(a.aqr) }];
  var wajib = rlWajibDidikAturan_(a, tglLahir, absHariIni_());
  // biaya pendidikan: pakai tagihan nyata (beserta potongan) bila sudah ada, selain itu perkiraan standar
  var dk = bsDidikDaftar_(w.id);
  if (dk.length) dk.forEach(function(x) {
    awal.push({ uraian: x.tagihan + (x.potongan ? ' (potongan Rp' + String(x.potongan).replace(/\B(?=(\d{3})+(?!\d))/g, '.') + ')' : ''), jumlah: x.jumlah - x.potongan });
  });
  else if (wajib.wajib && paket) awal.push({ uraian: 'Biaya pendidikan Paket ' + paket + ' (sekali, ' + wajib.alasan.toLowerCase() + ')', jumlah: Number(a.didik[paket]) || 0 });
  var tahunan = [];
  if (kelas && akhir) {
    for (var k = kelas, y = 0; k <= akhir; k++, y++) {
      var item = [];
      if (a.utsPerTahun > 0) item.push({ uraian: 'UTS × ' + a.utsPerTahun, jumlah: a.utsPerTahun * Number(a.uts) });
      if (a.uasPerTahun > 0) item.push({ uraian: 'UAS × ' + a.uasPerTahun, jumlah: a.uasPerTahun * Number(a.uas) });
      if (k === akhir) item.push({ uraian: 'UPK (kelas akhir)', jumlah: Number(a.upk) });
      tahunan.push({ tahun: (th0 + y) + '/' + (th0 + y + 1), kelas: k, item: item, jumlah: item.reduce(function(s, x) { return s + x.jumlah; }, 0) });
    }
  }
  var total = awal.reduce(function(s, x) { return s + x.jumlah; }, 0) + tahunan.reduce(function(s, x) { return s + x.jumlah; }, 0);
  return { siswa: { id: w.id, nama: w.nama, nisn: w.nisn, rombel: w.namaRombel, paket: paket, kelas: kelas, kelasAkhir: akhir, tglLahir: tglLahir },
    awal: awal, tahunan: tahunan, total: total, didik: wajib, aturan: a };
}
// PDF rincian biaya standar satu siswa.
function waStafTagihanBiayaSiswa(token, idWb) {
  var p = stafDariToken_(token);
  keuWajib_(p, 'lihat');
  var r = bsRencanaSiswa_(idWb), c = { kop: kwKop_() }, e = kluE_, s = r.siswa;
  var rp = function(n) { return 'Rp' + String(Math.round(n || 0)).replace(/\B(?=(\d{3})+(?!\d))/g, '.'); };
  var h = '<div class="jd">RINCIAN BIAYA PENDIDIKAN STANDAR</div><div class="sj">Gambaran biaya sejak mendaftar sampai kelas akhir</div>' +
    '<table class="id"><tr><td>Nama</td><td>: <b>' + e(s.nama) + '</b></td></tr><tr><td>NISN</td><td>: ' + e(s.nisn || '-') + '</td></tr>' +
    '<tr><td>Rombel / program</td><td>: ' + e(s.rombel || '-') + (s.paket ? ' · Paket ' + s.paket : '') + '</td></tr>' +
    '<tr><td>Kelas akhir jenjang</td><td>: ' + (s.kelasAkhir ? 'Kelas ' + s.kelasAkhir : '-') + '</td></tr></table>' +
    '<p class="p"><b>A. Biaya saat mendaftar</b></p><table class="g"><tr><th style="width:6%">No</th><th>Uraian</th><th style="width:22%">Jumlah</th></tr>' +
    r.awal.map(function(x, i) { return '<tr><td class="c">' + (i + 1) + '</td><td>' + e(x.uraian) + '</td><td class="r">' + rp(x.jumlah) + '</td></tr>'; }).join('') +
    '<tr><th colspan="2" class="r">Jumlah</th><th class="r">' + rp(r.awal.reduce(function(t, x) { return t + x.jumlah; }, 0)) + '</th></tr></table>' +
    '<p class="p"><b>B. Biaya ujian per tahun pelajaran</b> (tagihan muncul ' + r.aturan.hariSebelum + ' hari sebelum ujian)</p>' +
    '<table class="g"><tr><th style="width:18%">Tahun pelajaran</th><th style="width:10%">Kelas</th><th>Rincian</th><th style="width:22%">Jumlah</th></tr>' +
    (r.tahunan.length ? r.tahunan.map(function(t) {
      return '<tr><td class="c">' + e(t.tahun) + '</td><td class="c">' + t.kelas + '</td><td>' + t.item.map(function(x) { return e(x.uraian) + ': ' + rp(x.jumlah); }).join('<br>') + '</td><td class="r">' + rp(t.jumlah) + '</td></tr>';
    }).join('') : '<tr><td colspan="4" class="c">Kelas belum diketahui (rombel belum diatur).</td></tr>') +
    '<tr><th colspan="3" class="r">Jumlah</th><th class="r">' + rp(r.tahunan.reduce(function(t, x) { return t + x.jumlah; }, 0)) + '</th></tr></table>' +
    '<p class="p" style="font-size:12pt"><b>Total perkiraan biaya: ' + rp(r.total) + '</b></p>' +
    '<p class="kk">Rincian ini adalah gambaran biaya standar sesuai pengaturan lembaga pada tanggal cetak; besaran dapat berubah mengikuti kebijakan lembaga. ' +
    'Biaya pendidikan dikenakan bila usia lebih dari ' + r.aturan.usia + ' tahun pada tahun mendaftar atau mendaftar setelah bulan ke-' + r.aturan.bulanBatas + '.</p>' +
    kluTtdKs_(c, 'Bendahara', '', absHariIni_());
  return kluPdf_(kluDok_(c, [h]), 'Rincian_Biaya_' + kluNamaBerkas_(s.nama) + '.pdf');
}
