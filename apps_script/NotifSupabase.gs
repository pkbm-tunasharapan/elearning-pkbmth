// ============================================================================
// v1.104.7: PEMERIKSAAN NOTIFIKASI DI SUPABASE (pengganti beban waNotifCek)
// - Aplikasi & pemeriksa latar Android memanggil nt_cek(kunci) di Supabase; pencocokannya sama dengan waNotifCek
//   (bcCocok_ + npCocok_ + pengingat PIN).
// - Profil perangkat (peran kini, ID WB/tutor, jenis notifikasi yang boleh diterima, pengingat PIN) dihitung di sini
//   lalu disalin ke nt_perangkat; berlaku sampai ganti hari WIB. Bila nt_cek menjawab {lama}, aplikasi memanggil
//   waNotifCek(kunci, {sb:'lama'}) yang menyegarkan profil itu. Jadi Apps Script kira-kira sekali per perangkat per hari.
// - Kejadian (npKirim_) dan pengumuman aktif (bcLupakan_) disalin seketika; gagal -> diulang bljPemicu.
// - Aturan notifikasi, izin peran, atau data pengguna berubah -> semua profil basi (nt_basi_semua).
// - Kunci perangkat TIDAK disalin: Supabase hanya menyimpan sha256-nya.
// ============================================================================
var NTS = { PROP_EV: 'NT_EV_GAGAL', PROP_BC: 'NT_BC_GAGAL', PROP_SIAP: 'NT_SIAP_V1', PROP_VERSI: 'NT_VERSI', PROP_HITUNG: 'NT_HITUNG' };
// v1.113.0: profil berlaku 7 hari di Supabase (1 hari bila ID WB/tutor belum ada); pengingat PIN dihitung nt_cek dari
// {reset, tenggat}. Perubahan pengguna/izin/aturan -> profil perangkat yang tersalin dihitung ulang di sini (ntPemicu_),
// bukan lagi ditandai basi sehingga setiap perangkat memanggil waNotifCek.

function ntHash_(kunci) {
  return Utilities.computeDigest(Utilities.DigestAlgorithm.SHA_256, String(kunci), Utilities.Charset.UTF_8)
    .map(function(b) { return ('0' + (b & 255).toString(16)).slice(-2); }).join('');
}
function ntPinKunci_(rombel, nama) { return String(rombel || '') + '|' + normNama_(nama); }
function ntOk_(r) { return r && r.kode >= 200 && r.kode < 300; }

// Profil satu perangkat. a = hasil bcAudiens_ (peran staf sudah peran kini), pin = pinPengingat_(a) atau null.
function ntProfil_(kunci, a, pin) {
  var at = npAturan_(), ctx = npKonteks_(a), ok = [], aktif = [];
  NP.JENIS.forEach(function(j) {
    var boleh = at[j.kode] || [];
    if (!boleh.length) return;
    aktif.push(j.kode);   // dikirim per ID staf (e.staf) cukup jenisnya aktif
    if (j.sasaran !== 'peran') { ok.push(j.kode); return; }   // siswa/tutor: dicocokkan per ID di Supabase
    if (a.jenis !== 'staf' || j.hanyaStaf) return;
    if (j.batas && j.batas.indexOf(a.peran) < 0) return;
    if (j.fitur) {
      var iz = npIzinFitur_(a, j.fitur);
      if (!iz.boleh) return;
      if ((j.wajib && j.wajib.indexOf(a.peran) >= 0) || boleh.indexOf(a.peran) >= 0 || iz.tambahan) ok.push(j.kode);
      return;
    }
    if (boleh.indexOf(a.peran) >= 0) ok.push(j.kode);
  });
  return {
    h: ntHash_(kunci), jenis: a.jenis, id: String(a.id || ''),
    wb: a.jenis === 'siswa' ? String(ctx.wb() || '') : '', tutor: a.jenis === 'staf' ? String(ctx.tutor() || '') : '',
    rombel: String(a.rombel || ''), peran: String(a.peran || ''), ok: ok, aktif: aktif, pin: ntPinProfil_(a, pin),
    tanggal: absHariIni_(), pk: a.jenis === 'siswa' ? ntPinKunci_(a.rombel, a.nama) : ''
  };
}

// Pengingat PIN + {reset, tenggat} supaya nt_cek bisa menghitung teks & sisa hari tiap hari tanpa Apps Script.
function ntPinProfil_(a, pin) {
  if (!pin) return null;
  var o = {};
  Object.keys(pin).forEach(function(k) { o[k] = pin[k]; });
  try {
    var st = pinStatusCepat_(a.nama, a.rombel);
    if (st && st.tenggat) { o.reset = !!st.reset; o.tenggat = String(st.tenggat); }
  } catch (e) {}
  return o;
}

// Dipanggil waNotifCek. paksa = aplikasi baru melapor nt_cek {lama}. Klien lama: paling banyak sekali sehari per versi.
function ntProfilKirim_(kunci, a, pin, paksa) {
  try {
    var c = CacheService.getScriptCache(), k = 'ntp_' + String(kunci).slice(0, 60);
    var tanda = absHariIni_() + '|' + (PropertiesService.getScriptProperties().getProperty(NTS.PROP_VERSI) || '0');
    if (!paksa && c.get(k) === tanda) return;
    var r = bljRpc_('nt_perangkat_set', { p_baris: [ntProfil_(kunci, a, pin)] });
    if (ntOk_(r)) c.put(k, tanda, 21600);
  } catch (e) {}
}
function ntPerangkatHapus_(kunci) {
  try { if (String(kunci || '').length >= 40) bljRpc_('nt_perangkat_hapus', { p_hash: ntHash_(kunci) }); } catch (e) {}
}
function ntVersiNaik_() {
  try { PropertiesService.getScriptProperties().setProperty(NTS.PROP_VERSI, String(Date.now())); } catch (e) {}
}
// Aturan / izin / pengguna berubah: profil perangkat yang tersalin dihitung ulang oleh ntPemicu_ (paling lambat
// +-10 menit). cakupan 'staf' (pengguna, izin) atau 'semua' (aturan notifikasi).
function ntBasiSemua_(cakupan) {
  ntVersiNaik_();
  try {
    var sp = PropertiesService.getScriptProperties(), lama = sp.getProperty(NTS.PROP_HITUNG);
    if (lama !== 'semua') sp.setProperty(NTS.PROP_HITUNG, cakupan === 'semua' ? 'semua' : 'staf');
  } catch (e) {}
}

// Hitung ulang profil semua perangkat yang ada di Supabase (nt_perangkat). true bila berhasil.
function ntHitungSemua_(cakupan) {
  var r = bljRpc_('nt_perangkat_hash', {});
  if (!ntOk_(r) || !Array.isArray(r.data)) return false;
  var ada = {};
  r.data.forEach(function(h) { ada[String(h)] = 1; });
  var sh = bcSheet_(BC.SH_PR, BC.H_PR), n = sh.getLastRow();
  if (n < 2) return true;
  var v = sh.getRange(2, 1, n - 1, BC.H_PR.length).getValues(), lihat = {}, baris = [], hapus = [];
  for (var i = v.length - 1; i >= 0; i--) {   // terbaru dulu; kunci ganda cukup sekali
    var kunci = sTeks_(v[i][0]);
    if (kunci.length < 40 || lihat[kunci]) continue;
    lihat[kunci] = 1;
    var jenis = sTeks_(v[i][1]);
    if (cakupan !== 'semua' && jenis !== 'staf') continue;
    var h = ntHash_(kunci);
    if (!ada[h]) continue;
    var a = bcPeranKini_({ jenis: jenis, id: sTeks_(v[i][2]), nama: sTeks_(v[i][3]), rombel: sTeks_(v[i][4]), peran: sTeks_(v[i][5]) });
    if (!a) { hapus.push(h); continue; }
    var pin = null;
    try { pin = pinPengingat_(a); } catch (eP) {}
    baris.push(ntProfil_(kunci, a, pin));
  }
  for (var j = 0; j < baris.length; j += 100) {
    if (!ntOk_(bljRpc_('nt_perangkat_set', { p_baris: baris.slice(j, j + 100) }))) return false;
  }
  hapus.forEach(function(x) { bljRpc_('nt_perangkat_hapus', { p_hash: x }); });
  return true;
}
// PIN siswa dibuat / di-reset: pengingat PIN perangkatnya dihitung ulang.
function ntBasiPin_(rombel, nama) {
  try {
    ntVersiNaik_();
    bljRpc_('nt_basi_pin', { p_kunci: ntPinKunci_(rombel, nama) });
  } catch (e) {}
}

function ntEventBaris_(e) {
  var j = npJenis_(e.jenis) || {};
  return { id: e.id, ms: e.ms, waktu: Utilities.formatDate(new Date(e.ms), Session.getScriptTimeZone(), 'yyyy-MM-dd HH:mm'), jenis: e.jenis,
    sasaran: j.sasaran || 'peran', hanyaStaf: !!j.hanyaStaf, judul: e.judul, isi: e.isi, aksi: e.aksi || '',
    siswa: e.siswa || [], tutor: e.tutor || [], staf: e.staf || [] };
}
// Dipanggil npKirim_ setelah baris ditulis. Tidak pernah melempar galat.
function ntEventKirim_(e) {
  try {
    if (!pndRahasia_()) return;
    if (ntOk_(bljRpc_('nt_event_tambah', { p_baris: [ntEventBaris_(e)] }))) return;
  } catch (eX) {}
  try { PropertiesService.getScriptProperties().setProperty(NTS.PROP_EV, '1'); } catch (eY) {}
}
// Semua kejadian 3 hari terakhir (idempoten: id yang sudah ada dilewati).
function ntEventUlang_() {
  var r = bljRpc_('nt_event_tambah', { p_baris: npBaca_(NP.HARI_TAMPIL, 600).map(ntEventBaris_) });
  return ntOk_(r);
}
// Pengumuman aktif diganti seluruhnya. Dipanggil bcLupakan_ (kirim / tarik / ubah langsung di tab).
function ntBcKirim_() {
  try {
    if (!pndRahasia_()) return false;
    var baris = bcAktif_().map(function(b) {
      var s = {}, sa = b.sasaran || {};
      Object.keys(sa).forEach(function(k) { s[k] = sa[k]; });
      if (Array.isArray(s.rombel)) s.rombel = s.rombel.map(String);
      if (Array.isArray(s.peran)) s.peran = s.peran.map(String);
      return { id: b.id, waktu: b.waktu, waktuMs: b.waktuMs, berlakuMs: b.berlakuMs, judul: b.judul, isi: b.isi, oleh: b.oleh, sasaran: s };
    });
    var r = bljRpc_('nt_bc_set', { p_baris: baris });
    if (ntOk_(r)) return true;
    PropertiesService.getScriptProperties().setProperty(NTS.PROP_BC, '1');
  } catch (e) { try { PropertiesService.getScriptProperties().setProperty(NTS.PROP_BC, '1'); } catch (e2) {} }
  return false;
}

// Dari bljPemicu (tiap 10 menit): ulangi salinan yang gagal; penyalinan awal sekali.
function ntPemicu_() {
  var sp = PropertiesService.getScriptProperties(), siap = sp.getProperty(NTS.PROP_SIAP) === '1';
  if (!pndRahasia_()) return;
  var hitung = sp.getProperty(NTS.PROP_HITUNG);
  if (hitung) {
    sp.deleteProperty(NTS.PROP_HITUNG);   // dihapus dulu: perubahan selama proses berjalan memasang tanda baru
    var berhasil = false;
    try { berhasil = ntHitungSemua_(hitung); } catch (eH) {}
    if (!berhasil && sp.getProperty(NTS.PROP_HITUNG) !== 'semua') sp.setProperty(NTS.PROP_HITUNG, hitung);
  }
  if (!siap || sp.getProperty(NTS.PROP_EV) === '1') { if (ntEventUlang_()) sp.deleteProperty(NTS.PROP_EV); else return; }
  if (!siap || sp.getProperty(NTS.PROP_BC) === '1') {
    try { CacheService.getScriptCache().remove(BC.CACHE); } catch (e) {}
    if (ntBcKirim_()) sp.deleteProperty(NTS.PROP_BC); else return;
  }
  if (!siap) sp.setProperty(NTS.PROP_SIAP, '1');
}

// Editor: jalankan sekali untuk menyalin kejadian & pengumuman aktif sekarang juga.
function notifSupabaseSiapkan() {
  PropertiesService.getScriptProperties().deleteProperty(NTS.PROP_SIAP);
  ntPemicu_();
  return PropertiesService.getScriptProperties().getProperty(NTS.PROP_SIAP);
}
