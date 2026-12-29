// =====================================================================
// v1.157.0 - Tahap 5 (tulis): simpan Data Induk & persetujuan pendaftaran mandiri lewat Supabase.
// Aplikasi memanggil RPC ind_staf_simpan / ind_staf_nonaktif / pdm_staf_putus: Supabase memeriksa hak & isian
// (aturan yang sama dengan Apps Script), memperbarui salinan tampilan (ind_tampil) seketika, lalu menaruh
// antrean bl_antrean (ind_simpan / ind_nonaktif / pdm_putus). Supabase membangunkan waSbAntrean, dan
// fungsi di bawah menerapkannya ke Spreadsheet memakai fungsi inti yang sama dengan jalur lama
// (indSimpanInti_, indNonaktifInti_, pdmPutusInti_). Spreadsheet tetap sumber utama.
// Isian yang tidak lolos pemeriksaan Supabase dijawab {lama:true} -> aplikasi memakai Apps Script (pesan galat sama).
// =====================================================================

function itsTulisStaf_(d) {
  return { id: String(d.idStaf || '-'), nama: String(d.oleh || 'Staf'), peran: String(d.peran || 'Admin'), antrean: true };
}

// Sesudah antrean diterapkan: salinan tampilan dihitung ulang pada pemicu berikutnya (tanpa menandai basi,
// karena Supabase sudah memegang isi terbaru), tabel induk siswa/rombel disalin segera.
function itsTulisSesudah_(tabel) {
  try { PropertiesService.getScriptProperties().setProperty(ITS.PROP_KOTOR, String(Date.now())); } catch (e) {}
  try { salSesudah_(true); } catch (eS) {}   // v1.199.1: salinan nilai ikut basi
  if (tabel === 'wb' || tabel === 'rombel') {
    try { if (typeof iksIndukSegera_ === 'function') iksIndukSegera_(); } catch (e1) {}
    try { if (typeof ksbKotor_ === 'function') ksbKotor_(); } catch (e2) {}
  }
}

// Gagal diterapkan (mis. data berubah di Spreadsheet sejak salinan dibuat): catat, lalu tandai salinan basi supaya
// aplikasi kembali membaca isi Spreadsheet yang sebenarnya.
function itsTulisGagal_(jenis, d, e) {
  var pesan = String(e && e.message || e);
  try { pmlCatatGalat_('pemicu', 'itsTulis:' + jenis, pesan, e && e.stack, '', ''); } catch (eL) {}
  try { catat_(d.peran || 'Admin', '-', d.oleh || 'Staf', 'Gagal menerapkan ' + jenis + ' (Supabase)', pesan.slice(0, 300), 'GAGAL'); } catch (eC) {}
  try { PropertiesService.getScriptProperties().setProperty(ITS.PROP_KOTOR, String(Date.now())); bljRpc_('ind_kotor', {}); } catch (eK) {}
}

// bl_antrean 'ind_simpan': {tabel, d (isian + _id | _idBaru), idStaf, oleh, peran}
function itsIndSimpan_(d) {
  try {
    indSimpanInti_(itsTulisStaf_(d), String(d.tabel), d.d || {});
    itsTulisSesudah_(String(d.tabel));
  } catch (e) { itsTulisGagal_('simpan data induk', d, e); }
}

// bl_antrean 'ind_nonaktif': {tabel, id, idStaf, oleh, peran}
function itsIndNonaktif_(d) {
  try {
    indNonaktifInti_(itsTulisStaf_(d), String(d.tabel), String(d.id));
    itsTulisSesudah_(String(d.tabel));
  } catch (e) { itsTulisGagal_('nonaktifkan data induk', d, e); }
}

// bl_antrean 'pdm_putus': {id, setuju, catatan, idRombel, idStaf, oleh, peran}
function itsPdmPutus_(d) {
  try {
    pdmPutusInti_(itsTulisStaf_(d), String(d.id), { setuju: d.setuju === true, catatan: d.catatan || '', idRombel: d.idRombel || '', antrean: true });
    itsTulisSesudah_('wb');
  } catch (e) { itsTulisGagal_('putusan pendaftaran mandiri', d, e); }
}
