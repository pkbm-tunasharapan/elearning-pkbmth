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
  var ada = {};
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
          jenis: jenis, nilai: v ? v.n : null, tanda: v ? v.t : '', kkm: kkm, akses: ak, saran: !(ak && ak.aktif) });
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
    if (!dipilih.length) throw new Error('Centang siswa dulu (daftar mungkin sudah berubah, muat ulang).');
    // cabut akses terbuka lama milik siswa terpilih agar tidak bertumpuk
    var cabut = {};
    dipilih.forEach(function(x) { cabut[x.kunci] = true; });
    ujBaca_('AKSES').forEach(function(a) {
      if (a['Status'] === 'Terbuka' && cabut[String(a['ID Ujian']) + '|' + String(a['ID Rombel']).trim() + '|' + normNama_(a['Nama Siswa'])])
        ujUbah_('AKSES', a._baris, { 'Status': 'Dicabut' });
    });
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
      pesan: ns + ' susulan dan ' + nr + ' remedial dibuka ' + ujTeksWaktu_(mulai) + ' s/d ' + ujTeksWaktu_(selesai) + '.' };
  } finally {
    kunci.releaseLock();
  }
}
