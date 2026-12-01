// ============================================================================
// DAFTAR PERIKSA KESIAPAN UJIAN (v1.97.1) - melengkapi kesiapan bank soal (waStafMasaKesiapan) untuk semua jenis
// masa ujian (UTS, UAS, UPK, Tryout, Ujian lainnya; online maupun tulis):
//  1. Status masa & jadwal (ditetapkan, item ujian dibuat), tanggal slot (lewat, di luar kalender akademik, hari libur)
//  2. Bank soal (ringkasan dari pemeriksaan bank soal)
//  3. Token pengawas tiap slot
//  4. Pengawas & ruang tiap slot x ruang (ruang wajib untuk ujian tulis / masa di unit)
//  5. Peserta: kode akses, tanggal lahir (login), PIN, kelayakan ujian (belum layak / dispensasi diproses)
//  6. Ujian tulis: naskah & kunci perlu dicetak
// Status tiap butir: 'ok' | 'peringatan' | 'masalah'.
// ============================================================================
var KC = { MAKS_RINCI: 80 };

function kcButir_(kode, judul, status, ringkas, rinci) {
  return { kode: kode, judul: judul, status: status, ringkas: ringkas, rinci: (rinci || []).slice(0, KC.MAKS_RINCI), jumlahRinci: (rinci || []).length };
}

// Peserta masa: [{idRombel (e-learning), nama, rombel}] - rombel peserta, pilihan siswa, dan unit (masa per unit).
function kcPeserta_(m) {
  var bm = nilSiswaBm_(), pilih = muPilihNama_(m), lihat = {}, out = [], rbNama = {};
  muKelas_(m).forEach(function(k) {
    (bm[k.idRombel] || []).forEach(function(sw) {
      var kunci = k.idRombel + '|' + normNama_(sw.nama);
      if (lihat[kunci] || (pilih && !pilih[normNama_(sw.nama)])) return;
      lihat[kunci] = true;
      if (rbNama[k.idRombel] === undefined) { try { rbNama[k.idRombel] = getNamaRombel_(k.idRombel) || k.idRombel; } catch (e3) { rbNama[k.idRombel] = k.idRombel; } }
      out.push({ idRombel: String(k.idRombel), nama: sw.nama, rombel: rbNama[k.idRombel] });
    });
  });
  return out.sort(function(a, b) { return (a.rombel + a.nama).localeCompare(b.rombel + b.nama, 'id', { numeric: true }); });
}

function muKesiapanCek_(m, ringkasBank) {
  var out = [], slot = muSlot_(m.id).sort(function(a, b) { return (a.tanggal + a.jam).localeCompare(b.tanggal + b.jam); });
  var kini = absHariIni_(), nmMp = {}, cfg = taBaca_();
  try { nmMp = muNamaMapel_(); } catch (eN) {}
  var teksSlot = function(s) { return s.tanggal + ' ' + s.jam + ' · ' + (s.namaMapel || nmMp[s.kode] || s.kode); };

  // 1. status & tanggal
  if (!slot.length) out.push(kcButir_('slot', 'Slot jadwal', 'masalah', 'Belum ada slot jadwal (tanggal, jam, mapel).'));
  if (m.status !== 'Ditetapkan') {
    out.push(kcButir_('tetap', 'Masa ujian ditetapkan', 'masalah', 'Masih Draft: item ujian, jadwal, dan token belum dibuat. Tetapkan setelah daftar periksa ini aman.'));
  } else {
    var jml = muJadwalMasa_(m.id).length;   // v1.100.2: termasuk jadwal khusus unit (masa per unit)
    out.push(kcButir_('tetap', 'Masa ujian ditetapkan', jml ? 'ok' : 'masalah', jml ? jml + ' jadwal ujian (mapel x rombel) sudah dibuat.' : 'Ditetapkan tetapi belum ada jadwal ujian yang terbentuk.'));
  }
  var lewat = [], luarKal = [], libur = [];
  var lb = [];
  try { lb = agSah_().filter(function(a) { return a.sasaran.mode === 'semua' && (/libur/i.test(a.jenis) || a.statusLain === 'Libur'); }); } catch (eA) {}
  slot.forEach(function(s) {
    if (m.status !== 'Ditetapkan' && s.tanggal < kini) lewat.push(teksSlot(s));
    try { if (!ujtSesiDariTanggal_(cfg, s.tanggal)) luarKal.push(teksSlot(s)); } catch (eK) {}
    lb.forEach(function(a) { if (s.tanggal >= a.dari && s.tanggal <= a.sampai) libur.push(teksSlot(s) + ' (' + a.nama + ')'); });
  });
  if (slot.length) {
    var rinciTgl = lewat.map(function(x) { return 'Sudah lewat: ' + x; }).concat(luarKal.map(function(x) { return 'Di luar kalender akademik: ' + x; }))
      .concat(libur.map(function(x) { return 'Hari libur: ' + x; }));
    out.push(kcButir_('tanggal', 'Tanggal & jam slot', lewat.length || luarKal.length ? 'masalah' : (libur.length ? 'peringatan' : 'ok'),
      rinciTgl.length ? rinciTgl.length + ' slot bermasalah.' : slot.length + ' slot di dalam kalender akademik, bukan hari libur.', rinciTgl));
  }

  // 2. bank soal
  if (ringkasBank) {
    var kosong = Number(ringkasBank.Kosong || 0), kurang = Number(ringkasBank.Kurang || 0), seb = Number(ringkasBank.Sebagian || 0);
    out.push(kcButir_('bank', 'Bank soal', kosong ? 'masalah' : (kurang || seb ? 'peringatan' : 'ok'),
      kosong ? kosong + ' jadwal tanpa bank soal: siswa tidak bisa mulai.' : (kurang || seb ? kurang + ' kurang, ' + seb + ' sebagian (lihat tabel di bawah).' : 'Semua jadwal memiliki bank soal cukup.')));
  }

  // 3. token
  if (m.status === 'Ditetapkan') {
    var online = slot.filter(function(s) { return muModeSlot_(m, s) === 'Online'; });
    var tanpaToken = online.filter(function(s) { return !s.token; }).map(teksSlot);
    if (online.length) out.push(kcButir_('token', 'Token ujian (pengawas)', tanpaToken.length ? 'peringatan' : 'ok',
      tanpaToken.length ? tanpaToken.length + ' slot online tanpa token: siswa bisa mulai tanpa token pengawas (pengamanan berkurang). Buat token lewat menu Pengawasan → slot → Token baru.'
        : 'Semua ' + online.length + ' slot online punya token (tampil di menu Pengawasan 30 menit sebelum mulai).', tanpaToken));
  }

  // 4. pengawas & ruang
  var kelas = muKelas_(m), per = pwRombelSlot_(m, slot, kelas), tugas = pwTugasMasa_(m.id), rb = honProgramRombel_();
  var tanpaPw = [], tanpaRuang = [], nRuang = 0;
  slot.forEach(function(s) {
    var perluRuang = muModeSlot_(m, s) === 'Offline' || m.tempat === 'Di unit';
    Object.keys(per[s.id] || {}).forEach(function(kr) {
      nRuang++;
      var ef = pwEfektif_(tugas, s.id, kr), nmR = (rb[kr.split('~')[0]] || {}).nama || kr.split('~')[0];
      if (kr.indexOf('~') >= 0) nmR += ' · ' + (kr.split('~')[1] === '-' ? 'tanpa unit' : kr.split('~')[1]);
      if (!ef || !ef.idPengawas) tanpaPw.push(teksSlot(s) + ' · ' + nmR);
      else if (perluRuang && !ef.ruang) tanpaRuang.push(teksSlot(s) + ' · ' + nmR);
    });
  });
  out.push(kcButir_('pengawas', 'Pengawas tiap ruang', tanpaPw.length ? 'masalah' : 'ok',
    tanpaPw.length ? tanpaPw.length + ' dari ' + nRuang + ' ruang belum punya pengawas (token & pantauan tidak terpegang).' : 'Semua ' + nRuang + ' ruang punya pengawas.', tanpaPw));
  if (tanpaRuang.length) out.push(kcButir_('ruang', 'Ruang fisik (ujian tulis / di unit)', 'peringatan', tanpaRuang.length + ' ruang belum diisi nama ruang.', tanpaRuang));

  // 5. peserta
  var ps = kcPeserta_(m), D = kuData_(), tgl = {}, pinP = {};
  try {
    var v = getSheetData(CONFIG.SHEETS.SISWA);
    for (var i = 1; i < v.length; i++) {
      var kk = sTeks_(v[i][0]).trim() + '|' + normNama_(v[i][1]);
      if (!tgl[kk]) tgl[kk] = formatTanggalUntukBanding_(v[i][2]) || '';
    }
  } catch (eS) {}
  try { pinP = pinPeta_(); } catch (ePp) {}
  var tanpaKode = [], tanpaTgl = [], tanpaPin = [], belumLayak = [], dispen = [];
  ps.forEach(function(x) {
    var k = x.idRombel + '|' + normNama_(x.nama), lbl = x.nama + ' (' + x.rombel + ')';
    if (!D.siswaKode[k]) tanpaKode.push(lbl);
    if (!tgl[k]) tanpaTgl.push(lbl);
    else { var rp = pinP[pinKunci_(x.nama, tgl[k])]; if (!(rp && rp.status === 'Aktif' && rp.hash)) tanpaPin.push(lbl); }
    if (kuUjianMasa_(m)) {
      var kl = kuKelayakan_(x.idRombel, x.nama, m);
      if (kl.status === 'Belum layak') {
        var al = [], keu = String(kl.alasan || '').match(/keuangan \([^)]*\)/);
        if (/akademik/.test(kl.alasan || '')) al.push('akademik');
        if (keu) al.push(keu[0]);
        belumLayak.push(lbl + (al.length ? ': ' + al.join(', ') : '') + (kl.proses ? ' [dispensasi: ' + kl.proses + ']' : ''));
      }
      else if (kl.dispensasi) dispen.push(lbl);
    }
  });
  out.push(kcButir_('peserta', 'Peserta', ps.length ? 'ok' : 'masalah', ps.length ? ps.length + ' siswa peserta.' : 'Tidak ada peserta (periksa pilihan rombel / siswa / unit).'));
  // v1.100.2: kode akses, login, dan PIN hanya untuk ujian online di aplikasi; ujian tulis (offline) dikerjakan di kertas
  var adaOnline = slot.some(function(s) { return muModeSlot_(m, s) === 'Online'; });
  if (!adaOnline && slot.length) {
    out.push(kcButir_('kode', 'Kode akses, login & PIN', 'ok', 'Tidak diperlukan: semua jadwal ujian tulis (offline), dikerjakan di kertas.'));
  } else {
    var catOn = slot.some(function(s) { return muModeSlot_(m, s) === 'Offline'; }) ? ' (hanya untuk jadwal online; jadwal tulis tidak memerlukannya)' : '';
    out.push(kcButir_('kode', 'Kode akses peserta', tanpaKode.length ? 'masalah' : 'ok',
      tanpaKode.length ? tanpaKode.length + ' peserta belum punya kode akses (tidak bisa mulai ujian online). Pakai tombol "Buat kode akses semua siswa".' + catOn : 'Semua peserta punya kode akses.', tanpaKode));
    if (tanpaTgl.length) out.push(kcButir_('login', 'Data login siswa', 'masalah', tanpaTgl.length + ' peserta tanpa tanggal lahir di data siswa (tidak bisa masuk aplikasi).' + catOn, tanpaTgl));
    out.push(kcButir_('pin', 'PIN siswa', tanpaPin.length ? 'peringatan' : 'ok',
      tanpaPin.length ? tanpaPin.length + ' peserta belum membuat PIN. Minta membuat PIN sebelum hari ujian.' + catOn : 'Semua peserta sudah punya PIN.', tanpaPin));
  }
  if (kuUjianMasa_(m)) {
    out.push(kcButir_('layak', 'Kelayakan ujian', belumLayak.length ? 'peringatan' : 'ok',
      belumLayak.length ? belumLayak.length + ' peserta belum layak: tidak bisa mulai kecuali dispensasi disetujui.' : 'Semua peserta layak' + (dispen.length ? ' (' + dispen.length + ' dengan dispensasi).' : '.'), belumLayak));
  }

  // 6. ujian tulis
  var tulis = slot.filter(function(s) { return muModeSlot_(m, s) === 'Offline'; });
  if (tulis.length) out.push(kcButir_('naskah', 'Naskah ujian tulis', 'peringatan', tulis.length + ' slot ujian tulis: cetak naskah & kunci (detail masa → Ujian tulis), siapkan lembar jawaban.', tulis.map(teksSlot)));

  var urut = { masalah: 0, peringatan: 1, ok: 2 };
  var hitung = { ok: 0, peringatan: 0, masalah: 0 };
  out.forEach(function(x) { hitung[x.status]++; });
  return { butir: out, hitung: hitung, siap: hitung.masalah === 0, peserta: ps.length,
    urut: out.slice().sort(function(a, b) { return urut[a.status] - urut[b.status]; }).map(function(x) { return x.kode; }) };
}
