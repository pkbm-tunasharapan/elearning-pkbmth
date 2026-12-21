// ============================================================================
// RENCANA REMEDIAL (v1.141.0): tutor menentukan bentuk remedial per kelas
// ----------------------------------------------------------------------------
// Remedial tidak selalu ujian tertulis. Tutor pengampu memilih masa ujian (UTS/UAS) dan kelasnya (rombel x mapel),
// melihat siswa yang nilai terbaiknya di bawah KKM (dicentang otomatis, bisa diubah), lalu menentukan bentuknya:
//  - ujian : ujian remedial tertulis di aplikasi -> baris "Akses Ujian" jenis Remedial (seperti remedial massal).
//  - tugas : tugas non-tulis (mis. makalah dicetak, dikumpulkan saat tatap muka). Tutor menulis judul, instruksi,
//            cara pengumpulan, dan tanggal pengumpulan per unit (pilihan dari jadwal tatap muka unit itu, atau
//            tanggal lain). Akses remedial tertulis yang masih terbuka untuk siswa itu dibatalkan agar tidak dobel.
// Setelah disimpan, siswa terpilih (bukan seluruh rombel) melihat kartu "Remedial" di beranda + notifikasi.
// Kartu hilang setelah nilai siswa itu diisi (UTS/UAS kelas itu, lewat input nilai / .xlsx / Nilai Unit), setelah
// akses ujian berakhir, atau 7 hari setelah tanggal pengumpulan. Rencana bisa diubah atau dibatalkan (siswa diberi tahu).
// Disimpan hanya di spreadsheet (tab RENCANA REMEDIAL di database Data Induk), satu baris per siswa.
// Status: Aktif | Dinilai | Diganti (diubah tutor) | Batal.
// v1.141.1: selama rencana aktif, tombol "Ajukan remedial" siswa untuk ujian itu disembunyikan (Apps Script & Supabase);
// pengajuan remedial yang masih menunggu tutor berstatus "Dialihkan"; bila pengajuan remedial tetap disetujui (akses tertulis),
// rencana siswa itu dibatalkan.
// ============================================================================
var RR = {
  TAB: 'RENCANA REMEDIAL',
  HDR: ['ID', 'RENCANA', 'WAKTU', 'TAHUN PELAJARAN', 'SEMESTER', 'MASA', 'NAMA MASA', 'JENIS', 'ID UJIAN', 'ID ROMBEL', 'ROMBEL', 'NAMA ROMBEL',
    'MAPEL', 'NAMA MAPEL', 'NAMA SISWA', 'WARGA BELAJAR', 'UNIT', 'NAMA UNIT', 'NILAI', 'KKM', 'BENTUK', 'JUDUL', 'INSTRUKSI', 'CARA',
    'TANGGAL', 'JAM', 'LOKASI', 'AKSES MULAI', 'AKSES SELESAI', 'TUTOR', 'ID TUTOR', 'STATUS', 'DIUBAH PADA', 'CATATAN STATUS'],
  PERAN: ['Tutor', 'Admin', 'Superadmin', 'Kepala Sekolah', 'Koordinator Kurikulum'],
  AWALAN: 'RR-', HARI_DEPAN: 45, MAKS_TANGGAL: 12, TAMPIL_SESUDAH: 7, MAKS_HARI_AKSES: 60
};
var RR_MEMO_ = null;

function rrWajib_(p) {
  if (RR.PERAN.indexOf(p.peran) < 0) throw new Error('Rencana remedial hanya untuk tutor pengampu, Admin, Kepala Sekolah, atau Koordinator Kurikulum.');
}
function rrTeks_(v, maks, baris) {
  var s = String(v === null || v === undefined ? '' : v);
  s = baris ? s.replace(/\r/g, '').replace(/[ \t]+/g, ' ').replace(/\n{3,}/g, '\n\n').trim() : s.replace(/\s+/g, ' ').trim();
  return s.slice(0, maks || 300);
}
function rrTglSah_(t) { return /^\d{4}-\d{2}-\d{2}$/.test(String(t || '')); }
function rrTambahHari_(iso, n) {
  var p = String(iso).split('-'), d = new Date(Number(p[0]), Number(p[1]) - 1, Number(p[2]) + n);
  return Utilities.formatDate(d, absTz_(), 'yyyy-MM-dd');
}
function rrTglPanjang_(iso) {
  var hari = ['Minggu', 'Senin', 'Selasa', 'Rabu', 'Kamis', 'Jumat', 'Sabtu'], bln = ['Januari', 'Februari', 'Maret', 'April', 'Mei', 'Juni', 'Juli', 'Agustus', 'September', 'Oktober', 'November', 'Desember'];
  var p = String(iso || '').split('-');
  if (p.length !== 3) return String(iso || '');
  var d = new Date(Number(p[0]), Number(p[1]) - 1, Number(p[2]));
  return hari[d.getDay()] + ', ' + Number(p[2]) + ' ' + bln[Number(p[1]) - 1] + ' ' + p[0];
}

// ---------- tab ----------
function rrTab_() { return absBaca_(RR.TAB, RR.HDR); }
function rrSemua_(per) {
  if (RR_MEMO_ && RR_MEMO_.k === per.tahun + '|' + per.semester) return RR_MEMO_.d;
  var t = rrTab_(), out = [];
  for (var i = 1; i < t.v.length; i++) {
    var r = t.v[i], o = { _baris: i + 1 };
    RR.HDR.forEach(function(h) { o[h] = sTeks_(absNilai_(t, r, h)); });
    if (!o.ID || o['TAHUN PELAJARAN'] !== per.tahun || o.SEMESTER !== per.semester) continue;
    out.push(o);
  }
  var d = { t: t, data: out };
  RR_MEMO_ = { k: per.tahun + '|' + per.semester, d: d };
  return d;
}

// e-Learning ID mapel -> kunci kelas SIM 'idRombel|kodeMapel'
function rrPetaSim_() {
  var o = {}, k = nilPetaBm_().kelas;
  Object.keys(k).forEach(function(key) { k[key].forEach(function(b) { o[String(b.idMapel)] = key; }); });
  return o;
}

// Masa ujian UTS/UAS yang bisa dipilih (terbaru dulu).
function rrMasaDaftar_() {
  return muSemua_().filter(function(m) { return m.status !== 'Batal'; }).sort(function(a, b) { return String(b.dari).localeCompare(String(a.dari)); })
    .slice(0, 8).map(function(m) { return { id: m.id, nama: m.nama, jenis: muJenisPool_(m.jenis, m.cakupan), dari: m.dari, sampai: m.sampai }; });
}

// Tanggal tatap muka ke depan per unit untuk satu kelas SIM. Mapel itu dulu; bila tidak ada, tatap muka rombel mapel lain.
function rrTatapMuka_(pm, kelas, units) {
  var rows = pm.filter(function(x) { return x.aktif && x.idRombel === kelas.idRombel; }), out = {};
  units.forEach(function(u) {
    var cocok = function(x) { return !x.unit || !u || x.unit.split(',').map(function(y) { return y.trim(); }).indexOf(u) >= 0; };
    var sendiri = rows.filter(function(x) { return x.kodeMapel === kelas.kodeMapel && cocok(x); });
    var lain = !sendiri.length, pakai = lain ? rows.filter(cocok) : sendiri, list = [], ada = {};
    for (var n = 0; n <= RR.HARI_DEPAN && list.length < RR.MAKS_TANGGAL; n++) {
      var tg = brdTgl_(n);
      pakai.forEach(function(x) {
        var k = tg + '|' + x.mulai;
        if (ada[k] || list.length >= RR.MAKS_TANGGAL) return;
        var ok = false;
        try { ok = jadBerlaku_(x, tg); } catch (e) {}
        if (!ok) return;
        ada[k] = true;
        list.push({ tanggal: tg, jam: (x.mulai || '') + (x.selesai ? '–' + x.selesai : ''), lokasi: x.teksLokasi || '', mapel: lain ? (x.namaMapel || '') : '' });
      });
    }
    out[u || '-'] = list;
  });
  return out;
}

// Ringkasan rencana per kelas: {idRencana: {...}}
function rrRingkas_(rows) {
  var o = {};
  rows.forEach(function(r) {
    if (r.STATUS !== 'Aktif' && r.STATUS !== 'Dinilai') return;
    var g = o[r.RENCANA] || (o[r.RENCANA] = { id: r.RENCANA, bentuk: r.BENTUK, judul: r.JUDUL, instruksi: r.INSTRUKSI, cara: r.CARA, waktu: r.WAKTU,
      tutor: r.TUTOR, idTutor: r['ID TUTOR'], aksesMulai: r['AKSES MULAI'], aksesSelesai: r['AKSES SELESAI'], jadwal: {}, siswa: [], aktif: 0, dinilai: 0 });
    g.siswa.push({ nama: r['NAMA SISWA'], status: r.STATUS, unit: r['NAMA UNIT'] });
    if (r.STATUS === 'Aktif') g.aktif++; else g.dinilai++;
    if (r.BENTUK === 'tugas') g.jadwal[r.UNIT || '-'] = { tanggal: r.TANGGAL, jam: r.JAM, lokasi: r.LOKASI, unit: r['NAMA UNIT'] };
    if (r.WAKTU > g.waktu) g.waktu = r.WAKTU;
  });
  return o;
}

// Data kelas remedial yang menjadi wewenang p untuk satu masa.
function rrData_(p, m) {
  var a = amuData_(m, p.nama), petaSim = rrPetaSim_(), kelasPeta = {}, jad = {};
  nilKelasBoleh_(p).forEach(function(k) { kelasPeta[k.idRombel + '|' + k.kodeMapel] = k; });
  muJadwalMasa_(m.id).forEach(function(j) { jad[String(j.idUjian)] = j; });
  var lab = {}, unitPeta = {}, utama = '';
  try { lab = ubPetaSiswa_(); unitPeta = ubPetaUnit_(); utama = ubUtama_(); } catch (e) {}
  var per = nilPeriode_(), rr = rrSemua_(per).data, rrKelas = {}, rrSiswa = {};
  rr.forEach(function(r) {
    var kk = r['ID UJIAN'] + '|' + r['ID ROMBEL'];
    (rrKelas[kk] = rrKelas[kk] || []).push(r);
    if (r.STATUS === 'Aktif' || r.STATUS === 'Dinilai') {
      var ks = kk + '|' + normNama_(r['NAMA SISWA']), l = rrSiswa[ks];
      if (!l || r.WAKTU >= l.WAKTU) rrSiswa[ks] = r;
    }
  });
  var grup = {}, wbMemo = {}, aju = {};
  try {   // v1.141.1: pengajuan remedial siswa yang masih menunggu tutor
    ujBaca_('AJU').forEach(function(r) {
      if (r['Jenis'] === 'Remedial' && r['Status'] === 'Menunggu Tutor')
        aju[String(r['ID Ujian']) + '|' + String(r['ID Rombel']).trim() + '|' + normNama_(r['Nama Siswa'])] = { alasan: r['Alasan'] || '', waktu: r['Waktu'] || '' };
    });
  } catch (eA) {}
  a.kandidat.forEach(function(x) {
    if (x.jenis !== 'Remedial') return;
    var j = jad[x.idUjian];
    if (!j) return;
    var key = petaSim[String(j.idMapel)], kelas = key ? kelasPeta[key] : null;
    if (!kelas) return;
    var memo = wbMemo[key];
    if (!memo) {
      var semua = absWbRombel_(kelas.idRombel), boleh = {};
      ubWbNilai_(p, kelas, semua.slice()).forEach(function(w) { boleh[w.id] = true; });
      memo = wbMemo[key] = { semua: semua, boleh: boleh };
    }
    var w = nilCocokWb_(memo.semua, x.nisn, x.nama);
    if (w && !memo.boleh[w.id]) return;   // siswa unit yang bukan wewenang tutor ini
    var ue = w ? ubUnitEf_(w.id, lab) : utama;
    var gk = x.idUjian + '|' + x.idRombel;
    var g = grup[gk] || (grup[gk] = { kunci: gk, idUjian: x.idUjian, idRombel: x.idRombel, rombel: x.rombel, mapel: x.mapel, tanggal: x.tanggal, kkm: x.kkm,
      rombelSim: kelas.idRombel, kodeMapel: kelas.kodeMapel, namaMapelSim: kelas.namaMapel, siswa: [], unit: {} });
    var rs = rrSiswa[gk + '|' + normNama_(x.nama)] || null;
    g.siswa.push({ nama: x.nama, nisn: x.nisn, nilai: x.nilai, tanda: x.tanda, idWb: w ? w.id : '', unit: ue || '', namaUnit: ue && unitPeta[ue] ? unitPeta[ue].nama : '',
      akses: x.akses, aju: aju[gk + '|' + normNama_(x.nama)] || null, rencana: rs ? { id: rs.RENCANA, bentuk: rs.BENTUK, status: rs.STATUS, judul: rs.JUDUL } : null });
    g.unit[ue || '-'] = ue && unitPeta[ue] ? unitPeta[ue].nama : (ue ? ue : 'Tanpa unit');
  });
  var pm = [];
  try { pm = jadLengkapi_(jadBacaPm_().data); } catch (eP) {}
  var kelas = Object.keys(grup).map(function(k) {
    var g = grup[k];
    g.siswa.sort(function(a, b) { return a.nama.localeCompare(b.nama); });
    g.tatapMuka = rrTatapMuka_(pm, { idRombel: g.rombelSim, kodeMapel: g.kodeMapel }, Object.keys(g.unit).map(function(u) { return u === '-' ? '' : u; }));
    var ring = rrRingkas_(rrKelas[k] || []);
    g.rencana = Object.keys(ring).map(function(id) { return ring[id]; }).sort(function(a, b) { return String(b.waktu).localeCompare(String(a.waktu)); });
    return g;
  }).sort(function(a, b) { return (a.rombel + a.mapel).localeCompare(b.rombel + b.mapel, 'id', { numeric: true }); });
  return { masa: { id: m.id, nama: m.nama, jenis: muJenisPool_(m.jenis, m.cakupan) }, kelas: kelas, kkmAturan: a.kkmAturan };
}

// q: {idMasa} (kosong = masa terbaru)
function waStafRemedialData(token, q) {
  var p = stafDariToken_(token);
  rrWajib_(p);
  q = q || {};
  var daftar = rrMasaDaftar_();
  var id = String(q.idMasa || '') || (daftar[0] ? daftar[0].id : '');
  if (!id) return { daftarMasa: daftar, masa: null, kelas: [], hariIni: absHariIni_() };
  var d = rrData_(p, muCari_(id));
  d.daftarMasa = daftar;
  d.hariIni = absHariIni_();
  d.peran = p.peran;
  try { d.lembaga = nilLembaga_(); } catch (eL) {}   // v1.155.0: kop cetak daftar remedial
  return d;
}

// Batalkan akses ujian yang masih terbuka (belum dipakai) untuk daftar [{idUjian, idRombel, nama}] atau milik rencana tertentu.
function rrCabutAkses_(sasaran, idRencana) {
  var k = {};
  sasaran.forEach(function(x) { k[String(x.idUjian) + '|' + String(x.idRombel).trim() + '|' + normNama_(x.nama)] = true; });
  var baris = [];
  ujBaca_('AKSES').forEach(function(a) {
    if (a['Status'] !== 'Terbuka') return;
    var kk = String(a['ID Ujian']) + '|' + String(a['ID Rombel']).trim() + '|' + normNama_(a['Nama Siswa']);
    if (k[kk] || (idRencana && String(a['ID Permohonan']) === String(idRencana))) baris.push(a._baris);
  });
  return amuStatusAkses_(baris, 'Dicabut');
}

function rrNotif_(wbIds, judul, isi, ref) {
  try {
    var ids = Object.keys(wbIds);
    if (ids.length) npKirim_('remedial_rencana', { judul: judul, isi: isi, aksi: 'beranda', siswa: ids, ref: ref });
  } catch (e) {}
}
function rrWbIds_(list) {
  var o = {};
  list.forEach(function(x) { var w = null; try { w = sbWbSiswa_(x.idRombel, x.nama); } catch (e) {} if (w && w.id) o[w.id] = true; });
  return o;
}
function rrSegarkan_(list) {
  list.forEach(function(x) { try { brdLupakanSiswa_(x.idRombel, x.nama); } catch (e) {} });
  try { ujsBasiBanyak_(list.map(function(x) { return [x.idUjian, x.idRombel, x.nama]; })); } catch (e2) {}
}

// d: {idMasa, idUjian, idRombel, siswa: [nama], bentuk: 'tugas'|'ujian', judul, instruksi, cara,
//     jadwal: {idUnit|'-': {tanggal, jam, lokasi}} (tugas), mulaiTanggal, mulaiJam, selesaiTanggal, selesaiJam (ujian),
//     ganti: ID rencana lama bila mengubah}
function waStafRemedialSimpan(token, d) {
  var p = stafDariToken_(token);
  rrWajib_(p);
  d = d || {};
  var m = muCari_(d.idMasa);
  if (m.status === 'Batal') throw new Error('Masa ujian ini sudah dibatalkan.');
  var bentuk = d.bentuk === 'ujian' || d.bentuk === 'tugas' ? d.bentuk : '';
  if (!bentuk) throw new Error('Pilih bentuk remedial: ujian tertulis di aplikasi atau tugas.');
  var judul = rrTeks_(d.judul, 150), instruksi = rrTeks_(d.instruksi, 1500, true), cara = rrTeks_(d.cara, 300), now = Date.now(), h0 = absHariIni_();
  var mulai = NaN, selesai = NaN;
  if (bentuk === 'tugas') {
    if (judul.length < 3) throw new Error('Tulis judul tugas remedial (mis. "Makalah: Keamanan Data Pribadi").');
    if (instruksi.length < 10) throw new Error('Tulis instruksi tugas: apa yang dikerjakan, format, dan jumlah halaman.');
    if (cara.length < 3) throw new Error('Tulis cara pengumpulan (mis. dicetak dan dikumpulkan saat tatap muka).');
  } else {
    mulai = ujMs_(d.mulaiTanggal, d.mulaiJam); selesai = ujMs_(d.selesaiTanggal, d.selesaiJam);
    if (isNaN(mulai) || isNaN(selesai)) throw new Error('Isi tanggal dan jam akses ujian remedial dibuka serta ditutup.');
    if (selesai <= mulai) throw new Error('Waktu akses ditutup harus setelah waktu dibuka.');
    if (selesai < now) throw new Error('Waktu akses ujian remedial sudah lewat.');
    if (selesai - mulai > RR.MAKS_HARI_AKSES * 86400000) throw new Error('Rentang akses maksimal ' + RR.MAKS_HARI_AKSES + ' hari.');
    if (!judul) judul = 'Ujian remedial tertulis di aplikasi';
  }
  var pilih = {};
  (Array.isArray(d.siswa) ? d.siswa : []).forEach(function(n) { if (n) pilih[normNama_(n)] = true; });
  var gk = String(d.idUjian || '') + '|' + String(d.idRombel || '').trim();
  var kunci = kmKunciUnik_();
  kunci.waitLock(30000);
  var dipilih, g, id, batalLama = [], dialihkan = 0;
  try {
    var data = rrData_(p, m);
    g = data.kelas.filter(function(x) { return x.kunci === gk; })[0];
    if (!g) throw new Error('Kelas tidak ditemukan, bukan kelas Anda, atau tidak ada siswa remedial (muat ulang).');
    dipilih = g.siswa.filter(function(s) { return pilih[normNama_(s.nama)]; });
    if (!dipilih.length) throw new Error('Centang minimal satu siswa remedial.');
    var jadwal = d.jadwal || {}, unitPeta = {};
    try { unitPeta = ubPetaUnit_(); } catch (eU) {}
    if (bentuk === 'tugas') {
      dipilih.forEach(function(s) {
        var j = jadwal[s.unit || '-'] || jadwal['*'];
        if (!j || !rrTglSah_(j.tanggal)) throw new Error('Pilih tanggal pengumpulan untuk siswa unit ' + (s.namaUnit || 'tanpa unit') + '.');
        if (j.tanggal < h0) throw new Error('Tanggal pengumpulan untuk unit ' + (s.namaUnit || 'tanpa unit') + ' sudah lewat.');
        s._jd = { tanggal: j.tanggal, jam: rrTeks_(j.jam, 40), lokasi: rrTeks_(j.lokasi, 120) };
      });
    }
    var per = nilPeriode_(), s0 = rrSemua_(per), t = s0.t, waktu = absWaktu_(), ed = [];
    id = RR.AWALAN + Utilities.formatDate(new Date(), 'Asia/Jakarta', 'yyMMddHHmm') + '-' + absId_().slice(0, 4).toUpperCase();
    var ganti = String(d.ganti || '');
    if (ganti) {
      var lama = s0.data.filter(function(r) { return r.RENCANA === ganti; })[0];
      if (!lama) throw new Error('Rencana yang diubah tidak ditemukan.');
      if (lama['ID UJIAN'] + '|' + lama['ID ROMBEL'] !== gk) throw new Error('Rencana yang diubah bukan untuk kelas ini.');
    }
    s0.data.forEach(function(r) {
      if (r.STATUS !== 'Aktif') return;
      var sama = r['ID UJIAN'] + '|' + r['ID ROMBEL'] === gk && pilih[normNama_(r['NAMA SISWA'])];
      if (!(ganti && r.RENCANA === ganti) && !sama) return;
      if (!sama) batalLama.push({ idUjian: r['ID UJIAN'], idRombel: r['ID ROMBEL'], nama: r['NAMA SISWA'] });   // dikeluarkan dari rencana
      ed.push({ r: r._baris, c: absCol_(t, 'STATUS') + 1, v: sama ? 'Diganti' : 'Batal' }, { r: r._baris, c: absCol_(t, 'DIUBAH PADA') + 1, v: waktu },
        { r: r._baris, c: absCol_(t, 'CATATAN STATUS') + 1, v: (sama ? 'Diganti ' : 'Dikeluarkan dari rencana baru ') + id + ' oleh ' + p.nama });
    });
    // akses tertulis yang masih terbuka untuk siswa terpilih (dan akses milik rencana lama) dibatalkan agar tidak dobel
    rrCabutAkses_(dipilih.map(function(s) { return { idUjian: g.idUjian, idRombel: g.idRombel, nama: s.nama }; }).concat(batalLama), ganti);
    dialihkan = rrAlihkanAju_(g, dipilih, p, id, judul);
    var tm = '', ts = '';
    if (bentuk === 'ujian') {
      tm = ujFmt_(mulai, 'yyyy-MM-dd HH:mm'); ts = ujFmt_(selesai, 'yyyy-MM-dd HH:mm');
      var kini = ujNow_(), ak = dipilih.map(function(s) {
        var o = { 'ID': generateId_('AKS-'), 'ID Ujian': g.idUjian, 'ID Rombel': g.idRombel, 'Nama Siswa': s.nama, 'Jenis': 'Remedial', 'Mulai': tm, 'Selesai': ts,
          'Status': 'Terbuka', 'ID Permohonan': id, 'Dibuka Oleh': p.nama, 'Waktu Dibuka': kini, 'Ronde': '' };
        return UJ.H.AKSES.map(function(h) { return o[h] === undefined ? '' : o[h]; });
      });
      var sh = ujTabel_('AKSES'), r0 = sh.getLastRow() + 1;
      sh.getRange(r0, 1, ak.length, UJ.H.AKSES.length).setNumberFormat('@');
      sh.getRange(r0, 1, ak.length, UJ.H.AKSES.length).setValues(ak);
      if (UJS_MEMO_) delete UJS_MEMO_['uj_AKSES'];
      try { if (typeof ulLembarTandai_ === 'function') ulLembarTandai_('AKSES'); } catch (eUl) {}
    }
    var baru = dipilih.map(function(s) {
      var jd = s._jd || {};
      return absBaris_(t, {
        'ID': absId_(), 'RENCANA': id, 'WAKTU': waktu, 'TAHUN PELAJARAN': per.tahun, 'SEMESTER': per.semester, 'MASA': m.id, 'NAMA MASA': m.nama,
        'JENIS': muJenisPool_(m.jenis, m.cakupan), 'ID UJIAN': g.idUjian, 'ID ROMBEL': g.idRombel, 'ROMBEL': g.rombelSim, 'NAMA ROMBEL': g.rombel,
        'MAPEL': g.kodeMapel, 'NAMA MAPEL': g.mapel, 'NAMA SISWA': s.nama, 'WARGA BELAJAR': s.idWb, 'UNIT': s.unit, 'NAMA UNIT': s.namaUnit,
        'NILAI': s.nilai === null || s.nilai === undefined ? '' : s.nilai, 'KKM': g.kkm, 'BENTUK': bentuk, 'JUDUL': judul, 'INSTRUKSI': instruksi, 'CARA': cara,
        'TANGGAL': jd.tanggal || '', 'JAM': jd.jam || '', 'LOKASI': jd.lokasi || '', 'AKSES MULAI': tm, 'AKSES SELESAI': ts,
        'TUTOR': p.nama, 'ID TUTOR': p.id, 'STATUS': 'Aktif', 'DIUBAH PADA': '', 'CATATAN STATUS': ''
      });
    });
    tulisSelSekaligus_(t.sh, ed);
    t.sh.getRange(t.sh.getLastRow() + 1, 1, baru.length, baru[0].length).setNumberFormat('@').setValues(baru);
    RR_MEMO_ = null;
  } finally {
    kunci.releaseLock();
  }
  var semuaKena = dipilih.map(function(s) { return { idUjian: g.idUjian, idRombel: g.idRombel, nama: s.nama }; }).concat(batalLama);
  rrSegarkan_(semuaKena);
  var teksBentuk = bentuk === 'tugas' ? 'tugas "' + judul + '"' : 'ujian tertulis di aplikasi (' + ujTeksWaktu_(mulai) + ' s/d ' + ujTeksWaktu_(selesai) + ')';
  rrNotif_(rrWbIds_(dipilih.map(function(s) { return { idRombel: g.idRombel, nama: s.nama }; })), (d.ganti ? 'Remedial diperbarui: ' : 'Remedial ') + g.mapel,
    'Bentuk remedial ' + m.nama + ': ' + teksBentuk + '. Lihat rinciannya di beranda.', 'rr|' + id);
  if (batalLama.length) rrNotif_(rrWbIds_(batalLama), 'Remedial ' + g.mapel + ' dibatalkan', 'Anda tidak lagi termasuk rencana remedial ' + g.mapel + ' (' + m.nama + '). Tanyakan ke tutor bila ada pertanyaan.', 'rrb|' + id);
  try { catat_(p.peran, g.rombelSim, p.nama, 'Rencana remedial ' + bentuk, g.mapel + ' ' + g.rombel + ' (' + m.nama + '): ' + dipilih.length + ' siswa · ' + judul + ' (' + id + ')', 'OK'); } catch (eC) {}
  return { sukses: true, id: id, jumlah: dipilih.length, dikeluarkan: batalLama.length, dialihkan: dialihkan,
    pesan: 'Rencana remedial tersimpan untuk ' + dipilih.length + ' siswa. Informasinya sudah tampil di beranda siswa.' +
      (dialihkan ? ' ' + dialihkan + ' pengajuan remedial siswa dialihkan ke rencana ini.' : '') };
}

// Batalkan satu rencana (semua siswa yang masih Aktif). alasan wajib.
function waStafRemedialBatal(token, idRencana, alasan) {
  var p = stafDariToken_(token);
  rrWajib_(p);
  alasan = rrTeks_(alasan, 200);
  if (alasan.length < 5) throw new Error('Tulis alasan pembatalan (minimal 5 huruf).');
  var per = nilPeriode_(), kena = [], contoh = null, kunci = kmKunciUnik_();
  kunci.waitLock(30000);
  try {
    RR_MEMO_ = null;
    var s0 = rrSemua_(per), t = s0.t, waktu = absWaktu_(), ed = [];
    var rows = s0.data.filter(function(r) { return r.RENCANA === String(idRencana) && r.STATUS === 'Aktif'; });
    if (!rows.length) throw new Error('Rencana tidak ditemukan atau sudah tidak aktif.');
    contoh = rows[0];
    if (p.peran === 'Tutor' && contoh['ID TUTOR'] !== String(p.id)) {
      var boleh = absKelasCek_(nilKelasBoleh_(p), contoh.ROMBEL, contoh.MAPEL);
      if (!boleh) throw new Error('Rencana ini bukan untuk kelas yang Anda ampu.');
    }
    rows.forEach(function(r) {
      ed.push({ r: r._baris, c: absCol_(t, 'STATUS') + 1, v: 'Batal' }, { r: r._baris, c: absCol_(t, 'DIUBAH PADA') + 1, v: waktu },
        { r: r._baris, c: absCol_(t, 'CATATAN STATUS') + 1, v: 'Dibatalkan ' + p.nama + ': ' + alasan });
      kena.push({ idUjian: r['ID UJIAN'], idRombel: r['ID ROMBEL'], nama: r['NAMA SISWA'] });
    });
    tulisSelSekaligus_(t.sh, ed);
    rrCabutAkses_([], idRencana);
    RR_MEMO_ = null;
  } finally {
    kunci.releaseLock();
  }
  rrSegarkan_(kena);
  rrNotif_(rrWbIds_(kena), 'Remedial ' + contoh['NAMA MAPEL'] + ' dibatalkan', 'Rencana remedial ' + contoh['NAMA MAPEL'] + ' (' + contoh['NAMA MASA'] + ') dibatalkan: ' + alasan, 'rrx|' + idRencana);
  try { catat_(p.peran, contoh.ROMBEL, p.nama, 'Batalkan rencana remedial', contoh['NAMA MAPEL'] + ' ' + contoh['NAMA ROMBEL'] + ': ' + kena.length + ' siswa · ' + alasan, 'OK'); } catch (eC) {}
  return { sukses: true, dibatalkan: kena.length, pesan: 'Rencana remedial dibatalkan untuk ' + kena.length + ' siswa.' };
}

// ---------- hook: nilai UTS/UAS kelas diisi -> rencana siswa itu selesai (Dinilai) ----------
// Dipanggil nilInputInti_ dengan nilai yang benar-benar baru/berubah. berubah: {idWb: nilai}
function rrSetelahNilai_(kelas, jenis, berubah) {
  if (!berubah || !Object.keys(berubah).length) return;
  var per = nilPeriode_();
  RR_MEMO_ = null;
  var s0 = rrSemua_(per), t = s0.t, waktu = absWaktu_(), ed = [], kena = [];
  s0.data.forEach(function(r) {
    if (r.STATUS !== 'Aktif' || r.ROMBEL !== String(kelas.idRombel) || r.MAPEL !== String(kelas.kodeMapel) || r.JENIS !== jenis) return;
    if (!r['WARGA BELAJAR'] || berubah[r['WARGA BELAJAR']] === undefined) return;
    ed.push({ r: r._baris, c: absCol_(t, 'STATUS') + 1, v: 'Dinilai' }, { r: r._baris, c: absCol_(t, 'DIUBAH PADA') + 1, v: waktu },
      { r: r._baris, c: absCol_(t, 'CATATAN STATUS') + 1, v: 'Nilai ' + jenis + ' diisi: ' + berubah[r['WARGA BELAJAR']] });
    kena.push({ idRombel: r['ID ROMBEL'], nama: r['NAMA SISWA'] });
  });
  if (!ed.length) return;
  tulisSelSekaligus_(t.sh, ed);
  RR_MEMO_ = null;
  kena.forEach(function(x) { try { brdLupakanSiswa_(x.idRombel, x.nama); } catch (e) {} });
}

// v1.141.1: rencana aktif satu siswa untuk satu ujian (null bila tidak ada). Dipakai ujStatus_ (tombol "Ajukan remedial").
function rrRencanaSiswa_(idUjian, idRombel, nama) {
  var nn = normNama_(nama), hasil = null;
  try {
    rrSemua_(nilPeriode_()).data.forEach(function(r) {
      if (r.STATUS !== 'Aktif' || r['ID UJIAN'] !== String(idUjian) || r['ID ROMBEL'] !== String(idRombel).trim() || normNama_(r['NAMA SISWA']) !== nn) return;
      if (!hasil || r.WAKTU >= hasil.WAKTU) hasil = r;
    });
  } catch (e) {}
  if (!hasil) return null;
  return { id: hasil.RENCANA, bentuk: hasil.BENTUK, judul: hasil.JUDUL, tanggal: hasil.TANGGAL, teksTanggal: hasil.TANGGAL ? rrTglPanjang_(hasil.TANGGAL) : '',
    aksesMulai: hasil['AKSES MULAI'], aksesSelesai: hasil['AKSES SELESAI'], tutor: hasil.TUTOR };
}

// v1.141.1: pengajuan remedial siswa disetujui (akses tertulis dibuka) -> rencana aktif siswa itu untuk ujian yang sama dibatalkan.
function rrBatalSiswa_(idUjian, idRombel, nama, catatan) {
  var per = nilPeriode_(), nn = normNama_(nama);
  RR_MEMO_ = null;
  var s0 = rrSemua_(per), t = s0.t, waktu = absWaktu_(), ed = [];
  s0.data.forEach(function(r) {
    if (r.STATUS !== 'Aktif' || r['ID UJIAN'] !== String(idUjian) || r['ID ROMBEL'] !== String(idRombel).trim() || normNama_(r['NAMA SISWA']) !== nn) return;
    ed.push({ r: r._baris, c: absCol_(t, 'STATUS') + 1, v: 'Batal' }, { r: r._baris, c: absCol_(t, 'DIUBAH PADA') + 1, v: waktu },
      { r: r._baris, c: absCol_(t, 'CATATAN STATUS') + 1, v: String(catatan || '').slice(0, 200) });
  });
  if (!ed.length) return 0;
  tulisSelSekaligus_(t.sh, ed);
  RR_MEMO_ = null;
  try { brdLupakanSiswa_(idRombel, nama); } catch (e) {}
  return ed.length / 3;
}

// v1.141.1: pengajuan remedial siswa yang masih menunggu tutor dialihkan ke rencana remedial (tidak menggantung / diingatkan).
function rrAlihkanAju_(g, dipilih, p, idRencana, judul) {
  var nama = {}, n = 0, kini = ujNow_();
  dipilih.forEach(function(s) { nama[normNama_(s.nama)] = true; });
  ujBaca_('AJU').forEach(function(a) {
    if (a['Jenis'] !== 'Remedial' || a['Status'] !== 'Menunggu Tutor' || String(a['ID Ujian']) !== String(g.idUjian) ||
      String(a['ID Rombel']).trim() !== String(g.idRombel) || !nama[normNama_(a['Nama Siswa'])]) return;
    ujUbah_('AJU', a._baris, { 'Status': 'Dialihkan', 'Tutor': p.nama, 'Waktu Tutor': kini, 'Catatan Tutor': 'Dialihkan ke rencana remedial ' + idRencana + ': ' + judul });
    n++;
  });
  return n;
}

// Rencana tugas aktif per 'idUjian|idRombel|namaNormal' (dipakai analisis remedial massal Admin/KS).
function rrTugasAktif_() {
  var o = {};
  try {
    rrSemua_(nilPeriode_()).data.forEach(function(r) {
      if (r.STATUS === 'Aktif' && r.BENTUK === 'tugas') o[r['ID UJIAN'] + '|' + r['ID ROMBEL'] + '|' + normNama_(r['NAMA SISWA'])] = { judul: r.JUDUL, tutor: r.TUTOR };
    });
  } catch (e) {}
  return o;
}

// ---------- beranda siswa ----------
// s: {idRombel (e-Learning), nama}. Hasil: kartu beranda atau null.
function rrKartuSiswa_(s) {
  var per = nilPeriode_(), nn = normNama_(s.nama), h0 = absHariIni_(), now = Date.now(), rr = [];
  rrSemua_(per).data.forEach(function(r) {
    if (r.STATUS !== 'Aktif' || r['ID ROMBEL'] !== String(s.idRombel) || normNama_(r['NAMA SISWA']) !== nn) return;
    if (r.BENTUK === 'tugas' && r.TANGGAL && rrTambahHari_(r.TANGGAL, RR.TAMPIL_SESUDAH) < h0) return;
    if (r.BENTUK === 'ujian' && ujMsTeks_(r['AKSES SELESAI']) < now) return;
    if (naSudahTuntas_(r['ID UJIAN'], r['ID ROMBEL'], r['NAMA SISWA'], r.KKM)) return;   // v1.166.0: nilai acuan sudah >= KKM
    rr.push({ id: r.RENCANA, mapel: r['NAMA MAPEL'], masa: r['NAMA MASA'], jenis: r.JENIS, bentuk: r.BENTUK, judul: r.JUDUL, instruksi: r.INSTRUKSI, cara: r.CARA,
      tanggal: r.TANGGAL, teksTanggal: r.TANGGAL ? rrTglPanjang_(r.TANGGAL) : '', jam: r.JAM, lokasi: r.LOKASI, unit: r['NAMA UNIT'],
      aksesMulai: r['AKSES MULAI'], aksesSelesai: r['AKSES SELESAI'], tutor: r.TUTOR, nilai: r.NILAI, kkm: r.KKM, waktu: r.WAKTU, idUjian: r['ID UJIAN'] });
  });
  if (!rr.length) return null;
  rr.sort(function(a, b) { return String(a.tanggal || a.aksesMulai).localeCompare(String(b.tanggal || b.aksesMulai)); });
  return { judul: 'Remedial', ikon: 'peringatan', menu: '', kosong: '', rr: rr,
    item: rr.map(function(x) {
      return x.bentuk === 'tugas'
        ? { t: 'Remedial ' + x.mapel + ' (' + x.jenis + ') · tugas', s: x.judul + ' · ' + x.cara, n: brdTglPendek_(x.tanggal), w: x.tanggal <= rrTambahHari_(h0, 2) ? 'merah' : 'kuning' }
        : { t: 'Remedial ' + x.mapel + ' (' + x.jenis + ') · ujian tertulis', s: 'Akses ' + x.aksesMulai + ' s/d ' + x.aksesSelesai, n: brdTglPendek_(String(x.aksesMulai).slice(0, 10)), w: 'merah' };
    }) };
}
