// ============================================================================
// ANALISIS HASIL MASA UJIAN -> SUSULAN & REMEDIAL MASSAL (v1.131.0)
// ----------------------------------------------------------------------------
// Admin / Kepala Sekolah melihat hasil semua ujian (mode APK) dalam satu masa ujian, lalu memilih siswa:
//  - Susulan : belum punya hasil padahal waktu masuk ujian sudah lewat.
//  - Remedial: nilai terbaik di bawah KKM (KKM jadwal / masa / Aturan Nilai). Dicentang otomatis, bisa diubah.
// Siswa terpilih diberi baris "Akses Ujian" (jenis Susulan / Remedial) dengan rentang waktu yang sama, sekaligus.
// Siswa tetap harus memenuhi syarat ujian lain (kehadiran / pembayaran) saat mulai mengerjakan.
// Data dibaca dari Spreadsheet (Hasil Ujian, Akses Ujian, Jadwal Ujian) lewat rnmInti_ (RekapNilaiMasa.gs).
// ============================================================================
var AMU = { AWALAN: 'ANALISIS-', MAKS_HARI: 60 };

function amuWajib_(p) {
  var q = absPeran_(p);
  if (!q.admin && !q.ks) throw new Error('Analisis susulan & remedial hanya untuk Admin atau Kepala Sekolah.');
}

// Kandidat datar: [{kunci, idUjian, idRombel, rombel, mapel, tanggal, nama, nisn, jenis, nilai, tanda, kkm, akses, saran}]
function amuData_(m, oleh) {
  var r = rnmInti_(m, oleh), now = Date.now(), jad = {}, kkmAt = 70;
  try { kkmAt = nilAturan_().kkm || 70; } catch (e) {}
  muJadwalMasa_(m.id).forEach(function(j) { jad[String(j.idUjian)] = j; });
  // akses personal terakhir per ujian x siswa
  var akses = {};
  ujBaca_('AKSES').forEach(function(a) {
    var k = String(a['ID Ujian']) + '|' + String(a['ID Rombel']).trim() + '|' + normNama_(a['Nama Siswa']);
    if (a['Status'] === 'Dicabut') return;
    akses[k] = { jenis: a['Jenis'], status: a['Status'], mulai: a['Mulai'], selesai: a['Selesai'],
      aktif: a['Status'] === 'Terbuka' && ujMsTeks_(a['Selesai']) > now };
  });
  var out = [], ring = { susulan: 0, remedial: 0, ujian: 0, belumLewat: 0 };
  var ada = {}, rrT = typeof rrTugasAktif_ === 'function' ? rrTugasAktif_() : {};   // v1.141.0: rencana remedial tugas dari tutor
  r.rombel.forEach(function(rb) {
    rb.mapel.forEach(function(c) {
      var j = jad[c.id];
      if (c.tulis || !j) return;
      ring.ujian++;
      var lewat = j.masukSampaiMs > 0 && j.masukSampaiMs < now, kkm = c.kkm || kkmAt;
      if (!lewat) ring.belumLewat++;
      rb.siswa.forEach(function(s) {
        if (!(c.id in s.nilai)) return;
        var v = s.nilai[c.id], jenis = !v ? (lewat ? 'Susulan' : '') : (v.n < kkm ? 'Remedial' : '');
        if (!jenis) return;
        var k = c.id + '|' + rb.idRombel + '|' + normNama_(s.nama), ak = akses[k] || null;
        if (ada[k]) return;
        ada[k] = true;
        if (ak && !ak.aktif && ak.status === 'Terbuka') ak = null;   // akses lama yang kedaluwarsa tidak dihitung
        out.push({ kunci: k, idUjian: c.id, idRombel: rb.idRombel, rombel: rb.nama, mapel: c.mapel, tanggal: c.tanggal, nama: s.nama, nisn: s.nisn,
          jenis: jenis, nilai: v ? v.n : null, tanda: v ? v.t : '', kkm: kkm, akses: ak, rencana: jenis === 'Remedial' ? (rrT[k] || null) : null,
          saran: !(ak && ak.aktif) && !(jenis === 'Remedial' && rrT[k]) });
        ring[jenis === 'Susulan' ? 'susulan' : 'remedial']++;
      });
    });
  });
  out.sort(function(a, b) { return (a.jenis + a.rombel + a.mapel + a.nama).localeCompare(b.jenis + b.rombel + b.mapel + b.nama, 'id', { numeric: true }); });
  return { masa: r.masa, kandidat: out, ringkas: ring, kkmAturan: kkmAt, dibuat: r.dibuat };
}

function waStafMasaAnalisis(token, idMasa) {
  var p = stafDariToken_(token);
  amuWajib_(p);
  return amuData_(muCari_(idMasa), p.nama);
}

// item: [kunci 'idUjian|idRombel|namaNormal' dari waStafMasaAnalisis]
// d: { mulaiTanggal, mulaiJam, selesaiTanggal, selesaiJam, catatan }
function waStafMasaAnalisisBuka(token, idMasa, item, d) {
  var p = stafDariToken_(token);
  amuWajib_(p);
  d = d || {};
  var m = muCari_(idMasa);
  if (m.status === 'Batal') throw new Error('Masa ujian ini sudah dibatalkan.');
  var mulai = ujMs_(d.mulaiTanggal, d.mulaiJam), selesai = ujMs_(d.selesaiTanggal, d.selesaiJam), now = Date.now();
  if (isNaN(mulai) || isNaN(selesai)) throw new Error('Isi tanggal dan jam akses dibuka serta ditutup.');
  if (selesai <= mulai) throw new Error('Waktu akses ditutup harus setelah waktu dibuka.');
  if (selesai < now) throw new Error('Waktu akses sudah lewat.');
  if (selesai - mulai > AMU.MAKS_HARI * 86400000) throw new Error('Rentang akses maksimal ' + AMU.MAKS_HARI + ' hari.');
  var pilih = {};
  (Array.isArray(item) ? item : []).forEach(function(k) { pilih[String(k)] = true; });
  var kunci = kmKunciUnik_();
  kunci.waitLock(30000);
  try {
    var data = amuData_(m, p.nama), dipilih = data.kandidat.filter(function(x) { return pilih[x.kunci]; });
    // v1.141.0: siswa yang sudah punya rencana remedial tugas dari tutor tidak dibukakan remedial tertulis (rencana tutor berlaku)
    var nRencana = dipilih.filter(function(x) { return x.rencana; }).length;
    dipilih = dipilih.filter(function(x) { return !x.rencana; });
    if (!dipilih.length) throw new Error(nRencana ? 'Siswa terpilih sudah punya rencana remedial tugas dari tutor pengampu (menu Rencana Remedial).' : 'Centang siswa dulu (daftar mungkin sudah berubah, muat ulang).');
    // cabut akses terbuka lama milik siswa terpilih agar tidak bertumpuk
    var cabut = {};
    dipilih.forEach(function(x) { cabut[x.kunci] = true; });
    amuStatusAkses_(ujBaca_('AKSES').filter(function(a) {
      return a['Status'] === 'Terbuka' && cabut[String(a['ID Ujian']) + '|' + String(a['ID Rombel']).trim() + '|' + normNama_(a['Nama Siswa'])];
    }).map(function(a) { return a._baris; }), 'Dicabut');
    var tm = ujFmt_(mulai, 'yyyy-MM-dd HH:mm'), ts = ujFmt_(selesai, 'yyyy-MM-dd HH:mm'), kini = ujNow_();
    var idP = AMU.AWALAN + m.id + '-' + Utilities.formatDate(new Date(now), Session.getScriptTimeZone(), 'yyyyMMddHHmm');
    var baris = dipilih.map(function(x) {
      var o = { 'ID': generateId_('AKS-'), 'ID Ujian': x.idUjian, 'ID Rombel': x.idRombel, 'Nama Siswa': x.nama, 'Jenis': x.jenis, 'Mulai': tm, 'Selesai': ts,
        'Status': 'Terbuka', 'ID Permohonan': idP, 'Dibuka Oleh': p.nama, 'Waktu Dibuka': kini, 'Ronde': '' };
      return UJ.H.AKSES.map(function(h) { return o[h] === undefined ? '' : o[h]; });
    });
    var sh = ujTabel_('AKSES'), r0 = sh.getLastRow() + 1;
    sh.getRange(r0, 1, baris.length, UJ.H.AKSES.length).setNumberFormat('@');
    sh.getRange(r0, 1, baris.length, UJ.H.AKSES.length).setValues(baris);
    // status ujian siswa di Supabase basi -> dihitung ulang
    // satu RPC berkelompok (ratusan siswa sekaligus tidak lagi melewati batas waktu aplikasi)
    try { ujsBasiBanyak_(dipilih.map(function(x) { return [x.idUjian, x.idRombel, x.nama]; })); } catch (e) {}
    try { if (typeof ulLembarTandai_ === 'function') ulLembarTandai_('AKSES'); } catch (eUl) {}
    var ns = dipilih.filter(function(x) { return x.jenis === 'Susulan'; }).length, nr = dipilih.length - ns;
    var cat = String(d.catatan || '').replace(/\s+/g, ' ').trim().slice(0, 200);
    catat_(p.peran, '-', p.nama, 'Buka susulan/remedial massal', m.nama + ': ' + ns + ' susulan, ' + nr + ' remedial · ' + tm + ' s/d ' + ts + (cat ? ' · ' + cat : ''), 'OK');
    return { sukses: true, susulan: ns, remedial: nr, mulai: ujTeksWaktu_(mulai), selesai: ujTeksWaktu_(selesai),
      pesan: ns + ' susulan dan ' + nr + ' remedial dibuka ' + ujTeksWaktu_(mulai) + ' s/d ' + ujTeksWaktu_(selesai) + '.' +
        (nRencana ? ' ' + nRencana + ' siswa dilewati karena remedialnya berupa tugas dari tutor.' : '') };
  } finally {
    kunci.releaseLock();
  }
}


// ---------------------------------------------------------------------------------------------------------------
// v1.134.0: DAFTAR & PEMBATALAN AKSES SUSULAN / REMEDIAL per masa ujian (Admin / Kepala Sekolah).
// Cakupan: baris Akses Ujian untuk ujian masa ini dan siswa peserta masa (masa per unit: hanya siswa unit itu).
// Batal = Status 'Dicabut' (akses yang sudah dipakai siswa untuk mulai mengerjakan tidak dapat dibatalkan).
// ---------------------------------------------------------------------------------------------------------------

// Ubah kolom Status banyak baris Akses Ujian sekaligus (satu panggilan RangeList; baris lain tidak tersentuh).
function amuStatusAkses_(barisList, status) {
  if (!barisList || !barisList.length) return 0;
  var sh = ujTabel_('AKSES'), kol = UJ.H.AKSES.indexOf('Status') + 1, huruf = '';
  for (var n = kol; n > 0; n = Math.floor((n - 1) / 26)) huruf = String.fromCharCode(65 + (n - 1) % 26) + huruf;
  for (var i = 0; i < barisList.length; i += 400) {
    sh.getRangeList(barisList.slice(i, i + 400).map(function(b) { return huruf + b; })).setValue(status);
  }
  if (UJS_MEMO_) delete UJS_MEMO_['uj_AKSES'];
  try { if (typeof ulLembarTandai_ === 'function') ulLembarTandai_('AKSES'); } catch (eUl) {}
  return barisList.length;
}

function amuAksesMasa_(m) {
  var jad = {}, mp = ujtPetaMapel_(), pilih = muPilihNama_(m);
  muJadwalMasa_(m.id).forEach(function(j) { jad[String(j.idUjian)] = j; });
  var out = [];
  ujBaca_('AKSES').forEach(function(a) {
    var j = jad[String(a['ID Ujian'])];
    if (!j || a['Status'] === 'Dicabut') return;
    if (pilih && !pilih[normNama_(a['Nama Siswa'])]) return;
    var mm = mp[String(j.idMapel)] || {};
    out.push({ id: String(a['ID']), baris: a._baris, idUjian: String(a['ID Ujian']), idRombel: String(a['ID Rombel']).trim(), nama: a['Nama Siswa'],
      rombel: mm.namaRombel || String(a['ID Rombel']), mapel: mm.namaMapel || String(j.idMapel), jenis: a['Jenis'] || 'Susulan', status: a['Status'],
      mulai: a['Mulai'], selesai: a['Selesai'], idPermohonan: a['ID Permohonan'] || '', oleh: a['Dibuka Oleh'] || '', waktu: a['Waktu Dibuka'] || '',
      lewat: ujMsTeks_(a['Selesai']) < Date.now() });
  });
  return out;
}

// Daftar akses susulan/remedial masa ini, dikelompokkan per pembukaan (ID Permohonan + rentang waktu).
function waStafMasaAksesDaftar(token, idMasa) {
  var p = stafDariToken_(token);
  amuWajib_(p);
  var m = muCari_(idMasa), grup = {};
  amuAksesMasa_(m).forEach(function(x) {
    var k = (x.idPermohonan || '(tanpa ID)') + '|' + x.mulai + '|' + x.selesai;
    var g = grup[k] || (grup[k] = { kunci: k, idPermohonan: x.idPermohonan, mulai: x.mulai, selesai: x.selesai, oleh: x.oleh, waktu: x.waktu,
      massal: x.idPermohonan.indexOf(AMU.AWALAN) === 0, item: [], terbuka: 0, dipakai: 0, susulan: 0, remedial: 0 });
    g.item.push({ id: x.id, nama: x.nama, rombel: x.rombel, mapel: x.mapel, jenis: x.jenis, status: x.status, lewat: x.lewat });
    if (x.status === 'Terbuka' && !x.lewat) g.terbuka++; else if (x.status !== 'Terbuka') g.dipakai++;
    if (x.jenis === 'Remedial') g.remedial++; else g.susulan++;
    if (x.waktu > g.waktu) g.waktu = x.waktu;
  });
  var daftar = Object.keys(grup).map(function(k) { return grup[k]; });
  daftar.forEach(function(g) { g.item.sort(function(a, b) { return (a.jenis + a.rombel + a.mapel + a.nama).localeCompare(b.jenis + b.rombel + b.mapel + b.nama, 'id', { numeric: true }); }); });
  daftar.sort(function(a, b) { return String(b.waktu).localeCompare(String(a.waktu)); });
  return { masa: { id: m.id, nama: m.nama }, grup: daftar };
}

// Batalkan akses terpilih (id baris Akses Ujian). Yang sudah dipakai / sudah berakhir dilewati. alasan wajib.
function waStafMasaAksesBatal(token, idMasa, ids, alasan) {
  var p = stafDariToken_(token);
  amuWajib_(p);
  alasan = String(alasan || '').replace(/\s+/g, ' ').trim();
  if (alasan.length < 5) throw new Error('Tulis alasan pembatalan (minimal 5 huruf).');
  var pilih = {};
  (Array.isArray(ids) ? ids : [ids]).forEach(function(x) { if (x) pilih[String(x)] = true; });
  if (!Object.keys(pilih).length) throw new Error('Pilih akses yang akan dibatalkan.');
  var m = muCari_(idMasa), kunci = kmKunciUnik_();
  kunci.waitLock(30000);
  try {
    var semua = amuAksesMasa_(m).filter(function(x) { return pilih[x.id]; });
    var batal = semua.filter(function(x) { return x.status === 'Terbuka' && !x.lewat; });
    var lewati = semua.length - batal.length + Object.keys(pilih).length - semua.length;
    if (!batal.length) throw new Error('Tidak ada akses yang bisa dibatalkan (sudah dipakai, sudah berakhir, atau sudah dibatalkan).');
    amuStatusAkses_(batal.map(function(x) { return x.baris; }), 'Dicabut');
    try { ujsBasiBanyak_(batal.map(function(x) { return [x.idUjian, x.idRombel, x.nama]; })); } catch (eB) {}
    var ns = batal.filter(function(x) { return x.jenis !== 'Remedial'; }).length, nr = batal.length - ns;
    catat_(p.peran, '-', p.nama, 'Batalkan susulan/remedial', m.nama + ': ' + ns + ' susulan, ' + nr + ' remedial dibatalkan · ' + alasan.slice(0, 200), 'OK');
    try {
      var wbIds = {};
      batal.forEach(function(x) { var w = sbWbSiswa_(x.idRombel, x.nama); if (w) wbIds[w.id] = 1; });
      if (Object.keys(wbIds).length) npKirim_('remedial_diputus', { judul: 'Jadwal susulan/remedial dibatalkan',
        isi: 'Akses susulan/remedial Anda di ' + m.nama + ' dibatalkan: ' + alasan.slice(0, 150), aksi: 'rekap_nilai', siswa: Object.keys(wbIds), ref: 'batal|' + m.id + '|' + Date.now() });
    } catch (eN) {}
    return { sukses: true, dibatalkan: batal.length, susulan: ns, remedial: nr, dilewati: lewati,
      pesan: batal.length + ' akses dibatalkan (' + ns + ' susulan, ' + nr + ' remedial).' + (lewati ? ' ' + lewati + ' dilewati karena sudah dipakai atau berakhir.' : '') };
  } finally {
    kunci.releaseLock();
  }
}
