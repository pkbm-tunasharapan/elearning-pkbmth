// ============================================================================
// PENGAWAS UJIAN DI SUPABASE (v1.115.0, tahap 1: daftar tugas + pantau ruang)
// ----------------------------------------------------------------------------
// Apps Script menyusun DATA TETAP tiap ruang (slot x ruang: peserta, jadwal, pengawas, ruang, sanksi, kurang hadir)
// lalu mengirimnya ke Supabase (pw_set -> pw_ruang, pw_staf, pw_log, pw_ba). Aplikasi membaca daftar tugas
// (pw_tugas) dan pantauan ruang (pw_pantau) langsung dari Supabase; status siswa diambil SEGAR dari tabel ujian
// Supabase (uj_status, uj_detak, uj_tambah, uj_perangkat, uj_token) dan log pelanggaran (pw_log).
// - Dikirim ulang: tiap ±50 menit saat ada masa ujian aktif (pemicu bljPemicu), saat data siswa berubah
//   (perfVersiData_), dan sesudah penugasan / penetapan / pembatalan masa (pwSbKotor_ menandai salinan basi;
//   selama basi aplikasi kembali ke Apps Script sampai salinan baru terkirim).
// - Log pelanggaran/tindakan: setiap pwCatat_ ikut dikirim ke pw_log (kunci = MD5 baris -> tidak dobel).
// - Tindakan pengawas (buka kunci, tambah waktu, token, izin perangkat, berita acara) masih lewat Apps Script
//   (tahap 2); hasilnya sudah tercermin di tabel ujian Supabase.
// ============================================================================
var PWSB = { CK_OK: 'pw_sb_ok', CK_KOTOR: 'pw_sb_kotor', PROP_VERSI: 'PW_SB_VERSI', DETIK_AKTIF: 3000, DETIK_SEPI: 9000 };
var PW_SB_BUF_ = [], PW_SB_TUNDA_ = false;

function pwSbWaktu_(v) {
  if (v instanceof Date) return Utilities.formatDate(v, Session.getScriptTimeZone(), 'yyyy-MM-dd HH:mm:ss');
  return String(v === undefined || v === null ? '' : v).replace(/^'/, '');
}
function pwSbBarisLog_(idUjian, idRombel, nama, jenis, detail, oleh, waktu) {
  var u = String(idUjian), r = String(idRombel), k = ujNormNama_(nama), w = pwSbWaktu_(waktu), j = String(jenis || '');
  return { kunci: pwHash_([u, r, k, j, w].join('|')), u: u, r: r, k: k, waktu: w, jenis: j, detail: String(detail || '').slice(0, 300), oleh: String(oleh || 'Sistem') };
}

// ---------- log (dipanggil pwCatat_) ----------
function pwSbLog_(idUjian, idRombel, nama, jenis, detail, oleh, waktu) {
  try { PW_SB_BUF_.push(pwSbBarisLog_(idUjian, idRombel, nama, jenis, detail, oleh, waktu)); } catch (e) { return; }
  if (!PW_SB_TUNDA_) pwSbLogKirim_();
}
function pwSbLogKirim_() {
  if (!PW_SB_BUF_.length || typeof bljRpc_ !== 'function') return;
  var b = PW_SB_BUF_;
  PW_SB_BUF_ = [];
  try { bljRpc_('pw_set', { p_ruang: null, p_masa: null, p_penuh: false, p_staf: null, p_log: b, p_ba: null, p_basi: false }); } catch (e) {}
}
function pwSbBa_(idSlot, ruang, waktu) {
  if (typeof bljRpc_ !== 'function') return;
  try { bljRpc_('pw_set', { p_ruang: null, p_masa: null, p_penuh: false, p_staf: null, p_log: null, p_ba: [{ slot: String(idSlot), ruang: String(ruang), waktu: String(waktu || '') }], p_basi: false }); } catch (e) {}
}

// Penugasan / masa berubah: salinan Supabase ditandai basi (aplikasi memakai Apps Script) sampai pemicu berikutnya mengirim ulang.
function pwSbKotor_() {
  try { CacheService.getScriptCache().put(PWSB.CK_KOTOR, '1', 21600); CacheService.getScriptCache().remove(PWSB.CK_OK); } catch (e) {}
  if (typeof bljRpc_ !== 'function') return;
  try { bljRpc_('pw_set', { p_ruang: null, p_masa: null, p_penuh: false, p_staf: null, p_log: null, p_ba: null, p_basi: true }); } catch (e2) {}
}

// ---------- data tetap tiap ruang ----------
function pwSbRuang_() {
  var batas = ujtTambahHari_(absHariIni_(), -2), rb = honProgramRombel_(), sekolah = pwSekolah_(), sk = pwSanksi_();
  var ruang = [], log = [], ba = [], idUjian = {};
  muSemua_().filter(function(m) { return m.status === 'Ditetapkan' && m.sampai >= batas; }).forEach(function(m) {
    var slot = muSlot_(m.id), kelas = muKelas_(m), per = pwRombelSlot_(m, slot, kelas), tugas = pwTugasMasa_(m.id), jadM = muJadwalMasa_(m.id);
    var kh = [];
    try { kh = muKurangHadir_(m).daftar || []; } catch (eK) {}
    var syarat = 0;
    try { syarat = nilAturan_().syaratHadir; } catch (eS) {}
    slot.forEach(function(s) {
      if (s.tanggal < batas) return;
      Object.keys(per[s.id]).forEach(function(r) {
        var kr = pwUraiRuang_(r), ef = pwEfektif_(tugas, s.id, r);
        var kelasR = kelas.filter(function(k) { return k.kode === s.kode && k.idRombelSim === kr.rombel; });
        var idx = {};
        kelasR.forEach(function(k) { idx[k.idMapel] = k; });
        var jad = jadM.filter(function(j) { return j.slot === s.id && idx[String(j.idMapel)]; });
        var cx = { m: m, s: s, kelas: kelasR, jadwal: jad, unit: kr.unit, idRombelSim: kr.rombel, kunciRuang: r };
        var khR = {};
        kh.forEach(function(x) { if (x.idRombelSim === kr.rombel && x.kode === s.kode && !x.dispensasi) khR[normNama_(x.nama)] = { persen: x.persen, syarat: syarat }; });
        var peserta = pwPeserta_(cx).map(function(x) {
          idUjian[x.idUjian] = true;
          return { nama: x.nama, nisn: x.nisn || '', idRombel: x.idRombel, idUjian: x.idUjian, durasi: x.j.durasi, k: ujNormNama_(x.nama), kh: khR[normNama_(x.nama)] || null };
        });
        var namaRuang = pwNamaRuang_(r, rb), mulai = ujMs_(s.tanggal, s.jam), j0 = jad[0];
        ruang.push({ slot: s.id, ruang: r, masa: m.id, idPengawas: ef ? ef.idPengawas : '', tanggal: s.tanggal, data: {
          tugas: { masa: m.id, namaMasa: m.nama, jenis: m.jenis, slot: s.id, tanggal: s.tanggal, jam: s.jam, durasi: s.durasi, mapel: s.namaMapel,
            rombel: r, namaRombel: namaRuang, ruang: ef ? ef.ruang : '', offline: muModeSlot_(m, s) === 'Offline', pengawas: ef ? ef.namaPengawas : '',
            mulaiMs: mulai, akhirMs: mulai + s.durasi * 60000 },
          slot: { id: s.id, tanggal: s.tanggal, jam: s.jam, durasi: s.durasi, mapel: s.namaMapel, token: s.token || '',
            mulaiMs: j0 ? j0.mulaiMs : mulai, masukSampaiMs: j0 ? j0.masukSampaiMs : 0, akhirMs: j0 ? j0.akhirMs : 0 },
          masa: { id: m.id, nama: m.nama, jenis: m.jenis, smt: m.smt }, namaRombel: namaRuang,
          offline: jad.some(function(j) { return j.mode === 'Kertas'; }), ruang: ef ? ef.ruang : '', pengawas: ef ? ef.namaPengawas : '',
          jumlahJadwal: jad.length, peserta: peserta, sekolah: sekolah, sanksi: sk, tryout: m.jenis === 'TRYOUT' } });
      });
    });
  });
  if (Object.keys(idUjian).length) {
    pwBaca_(PW.TAB_LG, PW.HDR_LG).forEach(function(x) {
      if (idUjian[x['ID UJIAN']]) log.push(pwSbBarisLog_(x['ID UJIAN'], x['ID ROMBEL'], x['NAMA SISWA'], x['JENIS'], x['DETAIL'], x['OLEH'], x['WAKTU']));
    });
    var slotAda = {};
    ruang.forEach(function(x) { slotAda[x.slot] = true; });
    pwBaca_(PW.TAB_BA, PW.HDR_BA).forEach(function(x) { if (slotAda[x['SLOT']]) ba.push({ slot: x['SLOT'], ruang: x['ROMBEL'], waktu: pwSbWaktu_(x['WAKTU']) }); });
  }
  var staf = bacaPengguna_().filter(function(u) { return u.status === 'Aktif' && u.peran; })
    .map(function(u) { return { id: u.id, kelola: ujtKelola_(u), pimpinan: PW.PIMPINAN.indexOf(u.peran) >= 0 }; });
  return { ruang: ruang, log: log, ba: ba, staf: staf };
}

function pwSbKirim_() {
  if (typeof bljRpc_ !== 'function') return { sukses: false };
  var d = pwSbRuang_();
  // log dikirim lebih dulu dalam potongan agar satu permintaan tidak terlalu besar
  for (var i = 0; i < d.log.length; i += 500) bljRpc_('pw_set', { p_ruang: null, p_masa: null, p_penuh: false, p_staf: null, p_log: d.log.slice(i, i + 500), p_ba: null, p_basi: false });
  var r = bljRpc_('pw_set', { p_ruang: d.ruang, p_masa: null, p_penuh: true, p_staf: d.staf, p_log: null, p_ba: d.ba, p_basi: false });
  var ok = r && r.kode === 200;
  if (ok) {
    var c = CacheService.getScriptCache();
    c.put(PWSB.CK_OK, '1', d.ruang.length ? PWSB.DETIK_AKTIF : PWSB.DETIK_SEPI);
    c.remove(PWSB.CK_KOTOR);
    try { PropertiesService.getScriptProperties().setProperty(PWSB.PROP_VERSI, String(perfVersiData_())); } catch (e) {}
  }
  return { sukses: ok, ruang: d.ruang.length, log: d.log.length, staf: d.staf.length };
}

// Dipanggil bljPemicu (tiap 10 menit): kirim ulang bila kedaluwarsa, ditandai basi, atau data siswa berubah.
function pwSbPemicu_() {
  var c = CacheService.getScriptCache(), v = '';
  try { v = String(perfVersiData_()); } catch (e) {}
  var perlu = !c.get(PWSB.CK_OK) || !!c.get(PWSB.CK_KOTOR) || PropertiesService.getScriptProperties().getProperty(PWSB.PROP_VERSI) !== v;
  if (perlu) pwSbKirim_();
}
