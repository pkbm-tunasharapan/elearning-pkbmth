// =====================================================================
// Salinan lengkap seluruh Spreadsheet ke Supabase (skema sh/data) DIHENTIKAN.
// Spreadsheet adalah sumber data utama & arsip semua semester; Supabase hanya memegang data semester berjalan
// yang dipakai aplikasi. Nama fungsi dipertahankan agar pemicu lama yang masih terpasang
// (shImporHarian / shImporLanjut) berjalan sekali, menghapus dirinya sendiri, lalu berhenti.
// =====================================================================

function shBersihkan_() {
  ScriptApp.getProjectTriggers().forEach(function(t) {
    var f = t.getHandlerFunction();
    if (f === 'shImporHarian' || f === 'shImporLanjut') ScriptApp.deleteTrigger(t);
  });
  var sp = PropertiesService.getScriptProperties(), semua = sp.getProperties();
  Object.keys(semua).forEach(function(k) { if (k === 'SH_IMPOR' || k.indexOf('SH_SIDIK_') === 0) sp.deleteProperty(k); });
}
function shImporHarian() { shBersihkan_(); }
function shImporLanjut() { shBersihkan_(); }
function shPastikanHarian_() { shBersihkan_(); }   // dipanggil bljPemicu: memastikan pemicu lama terhapus
// Editor: jalankan sekali untuk menghapus pemicu & catatan salinan lama.
function shImporSemua() { shBersihkan_(); Logger.log('Salinan harian dihentikan, pemicu dihapus.'); }
