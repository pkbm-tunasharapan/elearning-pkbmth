// ============================================================================
// PENYELESAIAN OLEH ADMIN (v1.98.0) - khusus Admin / Superadmin
// Untuk siswa yang belajar di luar aplikasi (tatap muka, modul cetak, kendala perangkat, data menyusul):
// admin memilih siswa, lalu mencentang aksi (absensi sesi, baca materi, diskusi). Hanya sesi yang SUDAH LEWAT.
// Setiap catatan ditandai jelas sebagai penyelesaian admin (transparan, dapat diaudit):
//  - Absensi : tab Absensi, kolom Catatan "Diselesaikan Admin: <alasan>", waktu = awal sesi.
//  - Materi  : tab Baca Materi, kolom Catatan (kolom ke-8) "Diselesaikan Admin: <alasan>".
//  - Diskusi : tab Jawaban, teks "[Diselesaikan Admin] <alasan>", TANPA nilai. Tidak masuk daftar belum dinilai,
//              penilaian AI, maupun Penilaian Otomatis; rata-rata diskusi rapor hanya memakai nilai asli.
//  - Ringkasan per siswa x mapel x jenis di tab PENYELESAIAN ADMIN + Log Aktivitas.
// Ketuntasan & kelayakan ujian ikut terpenuhi karena membaca tab-tab yang sama.
// ============================================================================
var PA = {
  TAB: 'PENYELESAIAN ADMIN',
  HDR: ['ID', 'WAKTU', 'OLEH', 'ID ROMBEL', 'ROMBEL', 'NAMA SISWA', 'ID MAPEL', 'MAPEL', 'JENIS', 'JUMLAH', 'SESI', 'ALASAN'],
  TANDA: '[Diselesaikan Admin]',
  ALASAN: ['Mengikuti pembelajaran tatap muka', 'Belajar dengan modul cetak', 'Kendala perangkat / jaringan', 'Siswa pindahan / data menyusul'],
  PERAN: ['Admin', 'Superadmin'],
  MAKS_SISWA: 40
};

function paTanda_(teks) { return String(teks || '').trim().indexOf(PA.TANDA) === 0; }
function paCatatan_(alasan) { return 'Diselesaikan Admin: ' + alasan; }

function paWajib_(token) {
  var p = stafDariToken_(token);
  var dasar = p.peranDasarAsli || p.peranAsli || p.peran;
  if (PA.PERAN.indexOf(p.peran) < 0 && PA.PERAN.indexOf(dasar) < 0) throw new Error('Penyelesaian oleh Admin hanya untuk Admin.');
  return p;
}

// ---------- daftar siswa (rombel e-learning) ----------
function waAdminPaSiswa(token) {
  paWajib_(token);
  var bm = nilSiswaBm_(), out = [], nm = {};
  // v1.101.3: unit belajar tiap siswa (untuk saring per unit). Cocokkan ke Data Induk lewat NISN, lalu nama.
  var unitNama = {}, lab = null, perNisn = {}, perNama = {}, utama = '';
  try {
    ubUnit_().forEach(function(u) { unitNama[u.id] = u.nama; });
    lab = ubPetaSiswa_(); utama = ubUtama_();
    keuWbSemua_().forEach(function(w) {
      if (w.nisn) perNisn[String(w.nisn).replace(/^0+/, '')] = w.id;
      var kn = normNama_(w.nama);
      perNama[kn] = perNama[kn] === undefined ? w.id : '';   // nama ganda -> tidak dipakai
    });
  } catch (eU) { lab = null; }
  var unitDari = function(s) {
    if (!lab) return '';
    var id = (s.nisn && perNisn[String(s.nisn).replace(/^0+/, '')]) || perNama[normNama_(s.nama)] || '';
    return id ? (ubUnitEf_(id, lab) || '') : utama;
  };
  Object.keys(bm).forEach(function(r) {
    if (nm[r] === undefined) { try { nm[r] = getNamaRombel_(r) || r; } catch (e) { nm[r] = r; } }
    bm[r].forEach(function(s) {
      var u = unitDari(s);
      out.push({ idRombel: r, rombel: nm[r], nama: s.nama, nisn: s.nisn || '', unit: u, namaUnit: u ? (unitNama[u] || u) : '' });
    });
  });
  out.sort(function(a, b) { return a.rombel.localeCompare(b.rombel, 'id', { numeric: true }) || a.nama.localeCompare(b.nama); });
  return { siswa: out, alasan: PA.ALASAN, maks: PA.MAKS_SISWA };
}

// ---------- rencana: apa yang belum ada untuk tiap siswa (hanya sesi lewat) ----------
function paRencana_(siswa, aksi) {
  var cfg = taBaca_(), now = Date.now(), info = {};
  var sesiInfo = function(smt, n) { var k = smt + '|' + n; return info[k] || (info[k] = taInfo_(cfg, smt, n, now)); };
  var tutup = typeof mgSesiTutup_ === 'function' ? mgSesiTutup_() : {};
  // mapel aktif per rombel e-learning
  var mpRombel = {}, nmMapel = {};
  var vm = getSheet(CONFIG.SHEETS.MAPEL).getDataRange().getValues();
  for (var i = 1; i < vm.length; i++) {
    if (!vm[i][0] || vm[i][4] !== 'Aktif') continue;
    (mpRombel[String(vm[i][1]).trim()] = mpRombel[String(vm[i][1]).trim()] || []).push(String(vm[i][0]).trim());
    nmMapel[String(vm[i][0]).trim()] = String(vm[i][2] || '');
  }
  // item materi / diskusi per mapel pada sesi lewat
  var item = {};
  if (aksi.materi || aksi.diskusi) {
    var v = materiTanpaKonten_(), c = materiCols_(), ujSet = {};
    try { ujJadwalSemua_().forEach(function(j) { if (j.idUjian) ujSet[String(j.idUjian)] = true; }); } catch (e1) {}
    for (var a = 1; a < v.length; a++) {
      var r = v[a], id = sTeks_(r[c.id - 1]).trim(), jenis = sTeks_(r[c.jenis - 1]).trim();
      if (!id || sTeks_(r[c.status - 1]).trim() !== 'Aktif') continue;
      if (!((jenis === 'Materi' && aksi.materi) || (jenis === 'Diskusi' && aksi.diskusi))) continue;
      var p = taParse_(cfg, c.sesi ? r[c.sesi - 1] : '');
      if (!p || taJenis_(cfg, p.n) !== 'Biasa' || sesiInfo(p.smt, p.n).status !== 'lewat') continue;
      var idM = sTeks_(r[c.idMapel - 1]).trim();
      (item[idM] = item[idM] || []).push({ id: id, jenis: jenis, judul: sTeks_(r[c.judul - 1]).slice(0, 120), smt: p.smt, n: p.n });
    }
  }
  // data yang sudah ada
  var adaAbs = {}, adaBaca = {}, adaJwb = {};
  if (aksi.absensi) abBaca_(null).forEach(function(x) { adaAbs[x.idMapel + '|' + x.kunciNama + '|' + x.smt + '|' + x.n] = true; });
  if (aksi.materi) {
    var sb = SpreadsheetApp.getActiveSpreadsheet().getSheetByName(BACA.SHEET);
    if (sb && sb.getLastRow() > 1) sb.getRange(2, 1, sb.getLastRow() - 1, 4).getValues().forEach(function(x) { adaBaca[sTeks_(x[0]).trim() + '|' + sTeks_(x[2]).trim() + '|' + normNama_(x[3])] = true; });
  }
  if (aksi.materi || aksi.diskusi) {
    var vj = getSheetData(CONFIG.SHEETS.JAWABAN);
    if (vj.length) {
      var hd = vj[0].map(function(z) { return String(z).trim(); }), iR = hd.indexOf('ID Rombel'), iMt = hd.indexOf('ID Materi'), iS = hd.indexOf('Nama Siswa');
      for (var b = 1; b < vj.length; b++) {
        adaJwb[sTeks_(vj[b][iR]).trim() + '|' + sTeks_(vj[b][iMt]).trim() + '|' + normNama_(vj[b][iS])] = true;
        adaJwb['*|' + sTeks_(vj[b][iMt]).trim() + '|' + normNama_(vj[b][iS])] = true;
      }
    }
  }
  return siswa.map(function(s) {
    var nn = normNama_(s.nama), rencana = { absensi: [], materi: [], diskusi: [] };
    (mpRombel[s.idRombel] || []).forEach(function(idM) {
      if (aksi.absensi) {
        for (var smt = 1; smt <= cfg.jumlahSemester; smt++) {
          for (var n = 1; n <= cfg.sesiPerSemester; n++) {
            if (!abSesiWajib_(cfg, smt, n) || taJenis_(cfg, n) !== 'Biasa' || tutup[idM + '|' + smt + '|' + n]) continue;
            var inf = sesiInfo(smt, n);
            if (inf.status !== 'lewat' || adaAbs[idM + '|' + nn + '|' + smt + '|' + n]) continue;
            rencana.absensi.push({ idMapel: idM, mapel: nmMapel[idM], smt: smt, n: n, mulaiMs: inf.mulaiMs });
          }
        }
      }
      (item[idM] || []).forEach(function(it) {
        var k = s.idRombel + '|' + it.id + '|' + nn;
        if (it.jenis === 'Materi') {
          if (adaBaca[k] || adaJwb[k]) return;
          rencana.materi.push({ idMapel: idM, mapel: nmMapel[idM], id: it.id, judul: it.judul, smt: it.smt, n: it.n, mulaiMs: sesiInfo(it.smt, it.n).mulaiMs });
        } else {
          if (adaJwb[k] || adaJwb['*|' + it.id + '|' + nn]) return;
          rencana.diskusi.push({ idMapel: idM, mapel: nmMapel[idM], id: it.id, judul: it.judul, smt: it.smt, n: it.n, mulaiMs: sesiInfo(it.smt, it.n).mulaiMs });
        }
      });
    });
    return { idRombel: s.idRombel, nama: s.nama, rencana: rencana };
  });
}

function paMasukan_(d) {
  d = d || {};
  var lihat = {}, siswa = (Array.isArray(d.siswa) ? d.siswa : []).map(function(x) { return { idRombel: String(x.idRombel || '').trim(), nama: String(x.nama || '').trim() }; })
    .filter(function(x) { var k = x.idRombel + '|' + normNama_(x.nama); if (!x.idRombel || !x.nama || lihat[k]) return false; lihat[k] = true; return true; });
  if (!siswa.length) throw new Error('Pilih siswa terlebih dahulu.');
  if (siswa.length > PA.MAKS_SISWA) throw new Error('Maksimal ' + PA.MAKS_SISWA + ' siswa sekali proses.');
  var bm = nilSiswaBm_();
  siswa.forEach(function(s) {
    var c = (bm[s.idRombel] || []).filter(function(x) { return normNama_(x.nama) === normNama_(s.nama); })[0];
    if (!c) throw new Error('Siswa ' + s.nama + ' tidak ditemukan di rombelnya.');
    s.nama = c.nama;
  });
  var a = d.aksi || {}, aksi = { absensi: a.absensi === true, materi: a.materi === true, diskusi: a.diskusi === true };
  if (!aksi.absensi && !aksi.materi && !aksi.diskusi) throw new Error('Centang minimal satu aksi.');
  return { siswa: siswa, aksi: aksi };
}

function paSesiTeks_(daftar) {
  var per = {};
  daftar.forEach(function(x) { (per[x.smt] = per[x.smt] || {})[x.n] = true; });
  return Object.keys(per).sort().map(function(s) { return 'Smt ' + s + ': sesi ' + Object.keys(per[s]).map(Number).sort(function(a, b) { return a - b; }).join(', '); }).join(' · ');
}

// ---------- pratinjau ----------
function waAdminPaPratinjau(token, d) {
  paWajib_(token);
  var m = paMasukan_(d), hasil = paRencana_(m.siswa, m.aksi), total = { absensi: 0, materi: 0, diskusi: 0 };
  var out = hasil.map(function(h) {
    var r = h.rencana;
    total.absensi += r.absensi.length; total.materi += r.materi.length; total.diskusi += r.diskusi.length;
    return { idRombel: h.idRombel, nama: h.nama, absensi: r.absensi.length, materi: r.materi.length, diskusi: r.diskusi.length,
      rinci: { absensi: paSesiTeks_(r.absensi), materi: paSesiTeks_(r.materi), diskusi: paSesiTeks_(r.diskusi) } };
  });
  return { siswa: out, total: total, aksi: m.aksi };
}

// ---------- proses ----------
function waAdminPaProses(token, d) {
  var p = paWajib_(token);
  var alasan = String((d || {}).alasan || '').trim().slice(0, 150);
  if (!alasan) throw new Error('Pilih atau tulis alasan penyelesaian.');
  var m = paMasukan_(d);
  var kunci = LockService.getScriptLock();
  kunci.waitLock(30000);
  var total = { absensi: 0, materi: 0, diskusi: 0 }, audit = [], waktu = absWaktu_(), nmRombel = {};
  try {
    var hasil = paRencana_(m.siswa, m.aksi), cat = paCatatan_(alasan), tz = Session.getScriptTimeZone();
    var bAbs = [], bBaca = [], bJwb = [];
    var shJ = getSheet(CONFIG.SHEETS.JAWABAN), hdJ = shJ.getRange(1, 1, 1, shJ.getLastColumn()).getValues()[0].map(function(z) { return String(z).trim(); });
    hasil.forEach(function(h) {
      var r = h.rencana;
      if (nmRombel[h.idRombel] === undefined) { try { nmRombel[h.idRombel] = getNamaRombel_(h.idRombel) || h.idRombel; } catch (e) { nmRombel[h.idRombel] = h.idRombel; } }
      r.absensi.forEach(function(x) { bAbs.push([h.idRombel, x.idMapel, x.mapel, x.smt, x.n, h.nama, AB.HADIR, taWaktuTeks_(x.mulaiMs), cat]); });
      r.materi.forEach(function(x) { var st = taWaktuTeks_(x.mulaiMs); bBaca.push([h.idRombel, x.idMapel, x.id, h.nama, st, st, 1, cat]); });
      r.diskusi.forEach(function(x) {
        var row = hdJ.map(function() { return ''; }), isi = { 'ID Rombel': h.idRombel, 'ID Mapel': x.idMapel, 'Nama Mapel': x.mapel, 'ID Materi': x.id,
          'Judul Materi': x.judul, 'Jenis': 'Diskusi', 'Nama Siswa': h.nama, 'Jawaban': PA.TANDA + ' ' + alasan, 'Nilai': '', 'Waktu Kirim': new Date(x.mulaiMs) };
        Object.keys(isi).forEach(function(k) { var i = hdJ.indexOf(k); if (i >= 0) row[i] = isi[k]; });
        bJwb.push(row);
      });
      ['absensi', 'materi', 'diskusi'].forEach(function(j) {
        var perM = {};
        r[j].forEach(function(x) { (perM[x.idMapel] = perM[x.idMapel] || { mapel: x.mapel, l: [] }).l.push(x); });
        Object.keys(perM).forEach(function(idM) {
          audit.push(['PA-' + absId_().toUpperCase(), waktu, p.nama, h.idRombel, nmRombel[h.idRombel], h.nama, idM, perM[idM].mapel,
            j === 'absensi' ? 'Absensi' : (j === 'materi' ? 'Baca materi' : 'Diskusi'), perM[idM].l.length, paSesiTeks_(perM[idM].l), alasan]);
        });
        total[j] += r[j].length;
      });
    });
    if (bAbs.length) {
      var sa = abSheet_(), r0 = sa.getLastRow() + 1;
      sa.getRange(r0, 8, bAbs.length, 1).setNumberFormat('@');
      sa.getRange(r0, 1, bAbs.length, AB.HEADERS.length).setValues(bAbs);
    }
    if (bBaca.length) {
      var sb = bacaSheet_();
      if (String(sb.getRange(1, 8).getValue()).trim() !== 'Catatan') sb.getRange(1, 8).setValue('Catatan').setFontWeight('bold');
      var r1 = sb.getLastRow() + 1;
      sb.getRange(r1, 1, bBaca.length, 6).setNumberFormat('@');
      sb.getRange(r1, 1, bBaca.length, 8).setValues(bBaca);
    }
    if (bJwb.length) shJ.getRange(shJ.getLastRow() + 1, 1, bJwb.length, hdJ.length).setValues(bJwb);
    if (audit.length) {
      var sx = absTab_(PA.TAB, PA.HDR);
      sx.getRange(sx.getLastRow() + 1, 1, audit.length, PA.HDR.length).setValues(audit);
    }
    try { SpreadsheetApp.flush(); } catch (eF) {}
  } finally { kunci.releaseLock(); }
  // segarkan cache siswa (riwayat, beranda, sinkron Supabase)
  m.siswa.forEach(function(s) {
    try { riwayatLupakan_(s.nama); } catch (e1) {}
    try { brdLupakanSiswa_(s.idRombel, s.nama); } catch (e2) {}
  });
  if (total.diskusi || total.materi) { try { kcpTanda_('jwb'); } catch (e3) {} }
  if (total.absensi) bljKotor_();   // v1.205.2: dulu absensi saja tidak menandai apa pun
  catat_(p.peran, '', p.nama, 'Penyelesaian oleh Admin', m.siswa.length + ' siswa: absensi ' + total.absensi + ', materi ' + total.materi + ', diskusi ' + total.diskusi + ' · ' + alasan, 'OK');
  return { sukses: true, siswa: m.siswa.length, total: total };
}

// Riwayat penyelesaian (audit) terbaru.
function waAdminPaRiwayat(token) {
  paWajib_(token);
  var t = absBaca_(PA.TAB, PA.HDR), out = [];
  for (var i = t.v.length - 1; i >= 1 && out.length < 300; i--) {
    var o = {};
    PA.HDR.forEach(function(h) { o[h] = absNilai_(t, t.v[i], h); });
    out.push({ waktu: sTeks_(o['WAKTU']), oleh: sTeks_(o['OLEH']), rombel: sTeks_(o['ROMBEL']), nama: sTeks_(o['NAMA SISWA']), mapel: sTeks_(o['MAPEL']),
      jenis: sTeks_(o['JENIS']), jumlah: Number(o['JUMLAH']) || 0, sesi: sTeks_(o['SESI']), alasan: sTeks_(o['ALASAN']) });
  }
  return { riwayat: out };
}
