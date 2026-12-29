// ============================================================================
// NILAI IKUT ROMBEL (v1.200.2)
// Nilai UTS/UAS/dst. disimpan per rombel. Siswa yang rombelnya dibetulkan (Impor Dapodik atau Data Induk) dulu meninggalkan nilainya di
// rombel lama: leger rombel baru kosong dan nilainya tidak ikut terkirim ke Dapodik. Di sini nilainya dipindahkan ke rombel sekarang.
// - Hanya semester berjalan, hanya antar rombel sepaket, hanya mapel yang juga ada di rombel baru.
// - Nilai yang sudah ada di rombel baru (mapel & jenis sama) tidak ditimpa; yang lama dibiarkan.
// - Bukan untuk kenaikan kelas: lebih dari NPR.MAKS siswa sekaligus, atau Juni ke atas pada semester Genap, dilewati.
// ============================================================================
var NPR = { MAKS: 5 };
var NPR_TUNDA_ = [];   // ID WB yang rombelnya berubah selama simpan massal Data Induk

// ids: [ID WB]. Memakai rombel siswa SEKARANG, jadi aman diulang. Mengembalikan jumlah nilai yang dipindahkan; tidak pernah melempar galat.
function nilIkutRombel_(ids, oleh) {
  var pilih = {}, n = 0;
  (ids || []).forEach(function(x) { x = String(x || '').trim(); if (x && !pilih[x]) { pilih[x] = true; n++; } });
  if (!n || n > NPR.MAKS) return 0;
  try {
    var per = nilPeriode_();
    if (per.smt === 2 && absHariIni_() >= per.sampai.slice(0, 4) + '-06-01') return 0;
    return nprPindah_(pilih, per, String(oleh || 'Sistem'));
  } catch (e) {
    try { pmlCatatGalat_('server', 'nilIkutRombel_', String(e && e.message || e), e && e.stack, '', ''); } catch (eL) {}
    return 0;
  }
}
function nprPindah_(pilih, per, oleh) {
  absLupakan_();
  var teks = function(t, r, k) { return sTeks_(absNilai_(t, r, k)).trim(); };
  var wb = {}, paket = {}, kelas = {}, ubah = [], per1 = {}, basi = {};
  var tw = absBaca_('WARGA BELAJAR'), tr = absBaca_('ROMBEL');
  tw.v.slice(1).forEach(function(r) { var id = teks(tw, r, 'ID WB'); if (pilih[id]) wb[id] = { nama: teks(tw, r, 'NAMA WB'), rombel: teks(tw, r, 'ROMBEL') }; });
  tr.v.slice(1).forEach(function(r) { paket[teks(tr, r, 'ID ROMBEL')] = { program: teks(tr, r, 'PROGRAM'), nama: teks(tr, r, 'NAMA ROMBEL') }; });
  absKelas_('').forEach(function(k) { kelas[k.idRombel + '|' + k.kodeMapel] = k; });
  var lock = LockService.getScriptLock();
  lock.waitLock(20000);
  try { in2KunciMulai_();
    var t = absBaca_(NIL.TAB_NILAI, NIL.HDR_NILAI), ada = {}, calon = [];
    for (var i = 1; i < t.v.length; i++) {
      var r = t.v[i], w = wb[teks(t, r, 'WARGA BELAJAR')];
      if (!w || !w.rombel || teks(t, r, 'TAHUN PELAJARAN') !== per.tahun || teks(t, r, 'SEMESTER') !== per.semester) continue;
      var x = { baris: i + 1, w: w, dari: teks(t, r, 'ROMBEL'), mapel: teks(t, r, 'MAPEL') };
      x.kunci = [teks(t, r, 'WARGA BELAJAR'), x.mapel, teks(t, r, 'JENIS ASESMEN')].join('|');
      if (x.dari === w.rombel) ada[x.kunci] = true; else calon.push(x);
    }
    calon.forEach(function(x) {
      var a = paket[x.dari], b = paket[x.w.rombel], k = kelas[x.w.rombel + '|' + x.mapel];
      if (!a || !b || !a.program || a.program !== b.program || !k || ada[x.kunci]) return;
      ada[x.kunci] = true;
      ubah.push({ r: x.baris, c: absCol_(t, 'ROMBEL') + 1, v: x.w.rombel });
      if (k.idTutor) ubah.push({ r: x.baris, c: absCol_(t, 'TUTOR') + 1, v: k.idTutor });
      var ket = x.w.nama + ': ' + a.nama + ' ke ' + b.nama;
      per1[ket] = (per1[ket] || 0) + 1;
      basi[x.dari] = true; basi[x.w.rombel] = true;
    });
    if (ubah.length) tulisSelSekaligus_(t.sh, ubah);
  } catch (e) { in2KunciGagal_(); throw e; } finally { try { in2KunciSelesai_(); } finally { lock.releaseLock(); } }
  var jumlah = 0;
  Object.keys(per1).forEach(function(ket) { jumlah += per1[ket]; catat_('Sistem', '', oleh, 'Nilai ikut pindah rombel', ket + ', ' + per1[ket] + ' nilai ' + per.semester + ' ' + per.tahun, 'OK'); });
  if (jumlah) {
    nilVersiGanti_();
    Object.keys(basi).forEach(function(id) { try { naBasiRombel_(id); } catch (e) {} });
  }
  return jumlah;
}
// Akhir simpan massal Data Induk.
function nprSelesaiMassal_(oleh) { var ids = NPR_TUNDA_; NPR_TUNDA_ = []; return nilIkutRombel_(ids, oleh); }
