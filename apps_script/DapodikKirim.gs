// ============================================================================
// KIRIMAN DAPODIK: alat tool/dapodik di komputer sekolah mengirim tarikan terakhir ke sini (tanpa unggah manual).
// - Kunci perangkat dibuat admin, tampil sekali, dan hanya sidik SHA-256-nya yang disimpan. Kunci itu hanya bisa
//   mengirim (waDapodikKirim) dan mengambil sekali paket nilai yang baru disiapkan admin (DapodikNilai.gs); tidak bisa menerapkan apa pun. Satu kunci berlaku; membuat baru = yang lama mati.
// - Kiriman hanya DISIMPAN (satu berkas JSON di Drive pemilik skrip, tidak dibagikan, ditimpa tiap kiriman). Data Induk baru berubah
//   setelah admin membuka pratinjau lalu menekan Terapkan (Dapodik.gs).
// ============================================================================
var DPKK = { PROP: 'DAPODIK_KIRIM', NAMA: 'TH.E-Course kiriman Dapodik terakhir.json', POLA: /^dpk1_[0-9a-f]{64}$/ };

function dpkKirimAtur_() {
  try { return JSON.parse(PropertiesService.getScriptProperties().getProperty(DPKK.PROP) || '{}') || {}; } catch (e) { return {}; }
}
function dpkKirimSimpanAtur_(a) { PropertiesService.getScriptProperties().setProperty(DPKK.PROP, JSON.stringify(a)); }

// Atur dibaca ulang di dalam kunci, supaya kiriman tidak menghidupkan lagi kunci yang baru saja dicabut.
function dpkKirimKunci_(kerja) {
  var lock = LockService.getScriptLock();
  lock.waitLock(30000);
  try { return kerja(dpkKirimAtur_()); } finally { lock.releaseLock(); }
}

function dpkKirimBerkas_(id) {
  if (!id) return null;
  try { var f = DriveApp.getFileById(id); return f.isTrashed() ? null : f; } catch (e) { return null; }
}

// Dipanggil alat di komputer sekolah. b64 = berkas .xlsx yang sama dengan yang biasa diunggah manual.
// mapelB64 (v1.195.0, boleh kosong): rombel & mapel Dapodik (DapodikMapel.gs). Kosong = daftar mapel dari kiriman sebelumnya dipertahankan.
function waDapodikKirim(kunci, b64, mapelB64) {
  kunci = String(kunci || '');
  var sidik = DPKK.POLA.test(kunci) ? sha256_(kunci) : '';
  var tolak = function() { throw new Error('Kunci pengiriman Dapodik tidak berlaku. Buat kunci baru di menu Impor Dapodik.'); };
  if (!sidik || dpkKirimAtur_().sidik !== sidik) tolak();   // sebelum membaca isi kiriman
  if (String(b64 || '').length > DPK.MAKS_BYTE * 4 / 3 + 4) throw new Error('File terlalu besar (maksimal 8 MB).');
  var pd = dpkBacaXlsx_(b64), mp = dpmBacaKiriman_(mapelB64);
  return dpkKirimKunci_(function(a) {
    if (a.sidik !== sidik) tolak();
    var waktu = absWaktu_(), f = dpkKirimBerkas_(a.berkas), mpLama = null;
    if (mp) mp.waktu = waktu;
    else if (f && a.mapelRombel) { try { mpLama = JSON.parse(f.getBlob().getDataAsString('UTF-8')).mp || null; } catch (e) {} }
    var isi = JSON.stringify({ waktu: waktu, pd: pd, mp: mp || mpLama });
    if (f) f.setContent(isi); else f = DriveApp.createFile(DPKK.NAMA, isi, 'application/json');
    a.berkas = f.getId(); a.waktu = waktu; a.jumlah = pd.length;
    if (mp) { a.mapelRombel = mp.rombel.length; a.mapelWaktu = waktu; }
    else if (!mpLama) { delete a.mapelRombel; delete a.mapelWaktu; }
    dpkKirimSimpanAtur_(a);
    catat_('Sistem', '', 'Alat Dapodik', 'Kiriman Dapodik', pd.length + ' peserta didik' + (mp ? ' dan mapel ' + mp.rombel.length + ' rombel' : '') + ' diterima (belum diterapkan)', 'OK');
    return { jumlah: pd.length, waktu: waktu, rombelMapel: mp ? mp.rombel.length : 0 };
  });
}

// Sumber data pratinjau & laporan: file yang diunggah, atau kiriman terakhir bila b64 === null.
function dpkSumber_(b64, namaFile) {
  if (b64 !== null) return { pd: dpkBacaXlsx_(b64), namaFile: String(namaFile || '') };
  var f = dpkKirimBerkas_(dpkKirimAtur_().berkas), d = null;
  try { d = f && JSON.parse(f.getBlob().getDataAsString('UTF-8')); } catch (e) {}
  if (!d || !d.pd || !d.pd.length) throw new Error('Belum ada kiriman Dapodik yang bisa dibaca. Jalankan Tarik-Dapodik di komputer Dapodik, atau pilih file .xlsx.');
  return { pd: d.pd, namaFile: 'Kiriman Dapodik ' + d.waktu };
}

function dpkKirimInfo_(a) {
  return { kunciAktif: !!a.sidik, kunciDibuat: a.dibuat || '', kunciOleh: a.oleh || '', ada: !!a.berkas, waktu: a.waktu || '', jumlah: a.jumlah || 0,
    mapelRombel: a.mapelRombel || 0, mapelWaktu: a.mapelWaktu || '' };
}
function waAdminDapodikTerkirim(token) {
  wajibAdmin_(token);
  return dpkKirimInfo_(dpkKirimAtur_());
}

// Kunci hanya dikembalikan sekali, di sini.
function waAdminDapodikKunciBuat(token) {
  var p = wajibAdmin_(token);
  var kunci = 'dpk1_' + sha256_(Utilities.getUuid() + Utilities.getUuid() + Utilities.getUuid());
  return dpkKirimKunci_(function(a) {
    a.sidik = sha256_(kunci); a.dibuat = absWaktu_(); a.oleh = p.nama;
    dpkKirimSimpanAtur_(a);
    catat_(p.peran, '', p.nama, 'Kunci kirim Dapodik dibuat', 'Kunci sebelumnya (bila ada) tidak berlaku lagi', 'OK');
    var h = dpkKirimInfo_(a); h.kunci = kunci; return h;
  });
}

// Mencabut kunci sekaligus memindahkan kiriman tersimpan (berisi NIK) ke Sampah Drive. gagalBuang: berkas perlu dihapus sendiri.
function waAdminDapodikKunciCabut(token) {
  var p = wajibAdmin_(token);
  return dpkKirimKunci_(function(a) {
    var h = dpkKirimInfo_({});
    dpkKirimSimpanAtur_({});
    if (a.berkas) { try { DriveApp.getFileById(a.berkas).setTrashed(true); } catch (e) { h.gagalBuang = DPKK.NAMA; } }
    catat_(p.peran, '', p.nama, 'Kunci kirim Dapodik dicabut', h.gagalBuang ? 'Kiriman tersimpan gagal dibuang' : 'Kiriman tersimpan dibuang', 'OK');
    return h;
  });
}
