// ============================================================================
// v1.104.9: "BELUM DINILAI" DI SUPABASE (bdn_baca) - pengganti waStafBelumDinilai.
// Jawaban diskusi sudah ada di bl_jawaban (B2/B3). Yang disalin dari sini hanya LINGKUP per staf (mapel yang terlihat,
// nama tutor, milik saya, tanpa pengampu) = bagian waStafBelumDinilaiInti_ yang bergantung pada pengguna/enrollment.
// Dikirim bersama izin staf (bljIzin_: saat data pengguna/enrollment/mapel berubah, dan sinkron penuh malam).
// ============================================================================
function bdnLingkup_() {
  var mapel = mapelAktifSemua_(), enr = bacaEnrollment_(), pengguna = bacaPengguna_(), petaPg = ndPetaPengampu_();
  var namaAktif = {}, tutorMapel = {}, milikPer = {};
  pengguna.forEach(function(u) { if (u.status === 'Aktif' && u.peran && u.peran !== 'Admin') namaAktif[u.id] = u.nama; });
  enr.forEach(function(e) {
    (milikPer[e.idPengguna] = milikPer[e.idPengguna] || {})[e.idMapel] = true;
    if (namaAktif[e.idPengguna]) (tutorMapel[e.idMapel] = tutorMapel[e.idMapel] || []).push(namaAktif[e.idPengguna]);
  });
  var out = [];
  pengguna.forEach(function(u0) {
    if (u0.status !== 'Aktif' || !u0.peran || u0.peran === 'Dinas Pendidikan') return;
    var p = u0;
    try { if (typeof izPeriksa_ === 'function') p = izPeriksa_(u0) || u0; } catch (eI) {}
    var admin = p.peran === 'Admin' || p.peran === 'Kepala Sekolah' || p.peran === 'Koordinator Kurikulum';
    var milik = milikPer[p.id] || {}, pimpinan = ndPimpinanPenilai_(p), daftar = [];
    mapel.forEach(function(m) {
      if (!admin && milik[m.idMapel] !== true) return;
      var t = admin ? (tutorMapel[m.idMapel] || []) : [];
      if (admin && !t.length && m.tutorTeks) t = [m.tutorTeks];
      var tanpa = pimpinan && !(petaPg[m.idMapel] || []).length;
      var b = { m: m.idMapel, nm: m.namaMapel, rb: m.idRombel, nrb: m.namaRombel, t: t, milik: milik[m.idMapel] === true || tanpa, tp: tanpa }, sr = utuSaring_(p, m);
      if (sr) b.s = bacaRoster_(m.idRombel).filter(function(s) { return sr(s.nama); }).map(function(s) { return s.k; });   // v1.201.0: kunci nama siswa unit tutor
      daftar.push(b);
    });
    out.push({ id: String(p.id), nama: p.nama, peran: p.peran, mapel: daftar });
  });
  return out;
}
function bdnKirim_() {
  try {
    var r = bljRpc_('bdn_lingkup_set', { p_baris: bdnLingkup_() });
    var ok = r && r.kode >= 200 && r.kode < 300;
    if (ok) PropertiesService.getScriptProperties().setProperty('BDN_SIAP_V1', '1');
    else try { pmlCatatGalat_('pemicu', 'bdnKirim_', 'HTTP ' + (r && r.kode) + ' ' + JSON.stringify(r && r.data).slice(0, 300), '', '', ''); } catch (eL) {}
    return ok;
  } catch (e) {
    try { pmlCatatGalat_('pemicu', 'bdnKirim_', String(e && e.message || e), e && e.stack, '', ''); } catch (eL2) {}
    return false;
  }
}
// Dari bljPemicu: penyalinan awal sekali (selanjutnya ikut izin staf).
function bdnPemicu_() {
  var c = CacheService.getScriptCache(), kotor = c.get('bdn_kotor');   // v1.200.0: penyegaran yang tidak sempat dikerjakan waSbAntrean
  if (!pndRahasia_() || (!kotor && PropertiesService.getScriptProperties().getProperty('BDN_SIAP_V1') === '1')) return;
  if (bdnKirim_() && kotor) c.remove('bdn_kotor');
}
