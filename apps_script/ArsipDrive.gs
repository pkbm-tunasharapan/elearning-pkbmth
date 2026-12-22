// ============================================================================
// ARSIP DRIVE (v1.167.0)
// ----------------------------------------------------------------------------
// Penyimpanan Google akun lembaga penuh -> Sheets menolak baris baru ("tidak memiliki izin...").
// Admin memilih berkas terbesar, aplikasi desktop mengunduhnya ke disk lokal (bertahap, per potongan),
// lalu berkas dihapus PERMANEN dari Drive. Berkas yang masih dipakai aplikasi ditandai dan tidak bisa dihapus.
// Memakai Drive REST v3 dengan token skrip (cakupan Drive sudah dipakai DriveApp).
// ============================================================================
var ADR = { API: 'https://www.googleapis.com/drive/v3', POTONG: 6 * 1024 * 1024 };

function adrFetch_(url, opsi) {
  opsi = opsi || {};
  opsi.headers = Object.assign({ Authorization: 'Bearer ' + ScriptApp.getOAuthToken() }, opsi.headers || {});
  opsi.muteHttpExceptions = true;
  var r = UrlFetchApp.fetch(url, opsi), k = r.getResponseCode();
  if (k >= 300) throw new Error('Drive menolak (HTTP ' + k + '): ' + String(r.getContentText()).slice(0, 200));
  return r;
}

// Berkas yang masih dipakai aplikasi: spreadsheet utama, APK rilis aktif/uji, spreadsheet arsip semester.
function adrDipakai_() {
  var sp = PropertiesService.getScriptProperties(), out = {};
  out[SpreadsheetApp.getActiveSpreadsheet().getId()] = 'Database utama';
  ['RILIS_BERKAS', 'RILIS_UJI_BERKAS'].forEach(function(k) { var v = sp.getProperty(k); if (v) out[v] = 'APK rilis aktif'; });
  ['APP_URL_UNDUH', 'RILIS_UJI_URL'].forEach(function(k) { var m = /\/d\/([A-Za-z0-9_-]{20,})/.exec(sp.getProperty(k) || ''); if (m) out[m[1]] = 'APK rilis aktif'; });
  return out;
}

// Daftar 100 berkas terbesar milik akun skrip + kuota.
function waAdminDriveBesar(token) {
  wajibAdmin_(token);
  var q = encodeURIComponent("'me' in owners and trashed=false and mimeType!='application/vnd.google-apps.folder'");
  var f = JSON.parse(adrFetch_(ADR.API + '/files?q=' + q + '&orderBy=quotaBytesUsed%20desc&pageSize=100&fields=files(id,name,mimeType,quotaBytesUsed,modifiedTime)').getContentText()).files || [];
  var kuota = JSON.parse(adrFetch_(ADR.API + '/about?fields=storageQuota').getContentText()).storageQuota || {};
  var pakai = adrDipakai_();
  return {
    kuota: { batas: Number(kuota.limit || 0), terpakai: Number(kuota.usage || 0), sampah: Number(kuota.usageInDriveTrash || 0) },
    berkas: f.map(function(x) {
      return { id: x.id, nama: x.name, mime: x.mimeType, ukuran: Number(x.quotaBytesUsed || 0), ubah: String(x.modifiedTime || '').slice(0, 10),
        dipakai: pakai[x.id] || (x.mimeType === 'application/vnd.google-apps.spreadsheet' ? 'Spreadsheet (mungkin arsip)' : '') };
    })
  };
}

// Satu potongan isi berkas (base64). Berkas Google (Docs/Sheets) diekspor: Sheets -> xlsx, lainnya -> pdf.
function waAdminDriveUnduh(token, id, mulai) {
  wajibAdmin_(token);
  id = String(id || ''); mulai = Number(mulai) || 0;
  var m = JSON.parse(adrFetch_(ADR.API + '/files/' + encodeURIComponent(id) + '?fields=id,name,mimeType,size').getContentText());
  if (/^application\/vnd\.google-apps\./.test(m.mimeType)) {
    var xl = m.mimeType === 'application/vnd.google-apps.spreadsheet';
    var tipe = xl ? 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet' : 'application/pdf';
    var b = adrFetch_(ADR.API + '/files/' + encodeURIComponent(id) + '/export?mimeType=' + encodeURIComponent(tipe)).getContent();
    return { nama: m.name + (xl ? '.xlsx' : '.pdf'), total: b.length, mulai: 0, b64: Utilities.base64Encode(b), selesai: true };
  }
  var total = Number(m.size || 0), akhir = Math.min(total, mulai + ADR.POTONG) - 1;
  if (total === 0) return { nama: m.name, total: 0, mulai: 0, b64: '', selesai: true };
  var isi = adrFetch_(ADR.API + '/files/' + encodeURIComponent(id) + '?alt=media', { headers: { Range: 'bytes=' + mulai + '-' + akhir } }).getContent();
  return { nama: m.name, total: total, mulai: mulai, b64: Utilities.base64Encode(isi), selesai: mulai + isi.length >= total };
}

// Hapus permanen (tidak lewat Sampah). Hanya dipanggil aplikasi setelah unduhan tersimpan utuh di disk.
function waAdminDriveHapus(token, id, ukuranLokal) {
  var p = wajibAdmin_(token);
  id = String(id || '');
  if (adrDipakai_()[id]) throw new Error('Berkas ini masih dipakai aplikasi; tidak dihapus.');
  var m = JSON.parse(adrFetch_(ADR.API + '/files/' + encodeURIComponent(id) + '?fields=name,mimeType,size').getContentText());
  if (!/^application\/vnd\.google-apps\./.test(m.mimeType) && Number(m.size || 0) !== Number(ukuranLokal)) throw new Error('Ukuran unduhan tidak sama dengan di Drive; tidak dihapus.');
  adrFetch_(ADR.API + '/files/' + encodeURIComponent(id), { method: 'delete' });
  catat_(p.peran, '', p.nama, 'Arsip Drive', 'Diunduh lalu dihapus: ' + m.name, 'OK');
  return { ok: true };
}

function waAdminDriveKosongkanSampah(token) {
  var p = wajibAdmin_(token);
  adrFetch_(ADR.API + '/files/trash', { method: 'delete' });
  catat_(p.peran, '', p.nama, 'Arsip Drive', 'Sampah Drive dikosongkan', 'OK');
  return { ok: true };
}
