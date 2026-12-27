// ============================================================================
// JAGA SISWA (v1.194.0): fungsi siswa lama mengenali siswa hanya dari nama + ID rombel yang dikirim, sehingga siapa pun
// yang tahu nama seorang siswa bisa memanggilnya. Kini aplikasi menyertakan tanda masuk siswa di permintaan
// ("sis": {s: token sesi Apps Script, t: tanda belajar}); salah satunya harus sah dan milik siswa yang disebut.
// ----------------------------------------------------------------------------
// WAJIB=false : hanya mencatat (ops_harian, sumber "rinci", kode "sjg:<hasil> v<versi>"), tidak menolak siapa pun.
//               Dipakai sampai APK lama (belum mengirim "sis") tidak dipakai lagi.
// WAJIB=true  : permintaan tanpa tanda yang sah ditolak, dan halaman siswa lama diarahkan ke aplikasi web.
// Hasil: ok | kosong (aplikasi / halaman lama, tidak mengirim tanda) | basi (tanda habis atau tidak sah) | beda (tanda milik siswa lain).
// ============================================================================
var SJG = {
  WAJIB: false,
  // Sudah memeriksa kode akses pribadi siswa: hanya dicatat, supaya ujian yang sedang berjalan tidak pernah terputus.
  KODE_AKSES: { waMulaiUjian: true, waSubmitUjian: true, waLaporPindahTab: true, waUjianDetak: true }
};

// Siswa pemilik tanda di permintaan ini: null (tidak mengirim) atau daftar {k: nama ternormalisasi, r: ID rombel}.
function sjgSiapa_() {
  var x = globalThis.__API_SIS;
  if (!x || typeof x !== 'object') return null;
  var out = [], t = bljTandaBaca_(x.t);
  if (t) out.push(t);
  if (x.s && String(x.s).length >= 40) {
    var m = CacheService.getScriptCache().get(SS.AWAL + String(x.s));
    if (m) { try { var d = JSON.parse(m); out.push({ k: normNama_(d.nama), r: String(d.idRombel || '').trim() }); } catch (e) {} }
  }
  return out;
}

// nama kosong (undefined) = fungsi tanpa nama siswa: cukup tanda siswa mana pun yang sah.
function sjgHasil_(nama, idRombel) {
  var d = sjgSiapa_();
  if (!d) return 'kosong';
  if (!d.length) return 'basi';
  if (nama === undefined) return 'ok';
  var k = normNama_(nama), r = idRombel === undefined ? null : String(idRombel || '').trim();
  return d.some(function(x) { return x.k === k && (r === null || x.r === r); }) ? 'ok' : 'beda';
}

function sjgPeriksa_(fn, nama, idRombel) {
  if (globalThis.__INTIP) return 'ok';   // mode lihat: kuncinya sudah diperiksa intipJaga_
  var h = 'basi';
  try { h = sjgHasil_(nama, idRombel); } catch (e) {}
  try {
    var v = String(globalThis.__API_V || '').replace(/[^0-9.]/g, '').slice(0, 12);
    opsCatat_('rinci', fn, 0, 'sjg:' + h + ' v' + (v || (globalThis.__API_FN ? 'lama' : 'web')));
    if (!globalThis.__API_FN) opsSimpan_();   // google.script.run dari halaman web lama tidak melewati doPost
  } catch (e2) {}
  if (h === 'ok' || !SJG.WAJIB || SJG.KODE_AKSES[fn] === true) return h;
  if (h === 'kosong') throw new Error('Aplikasi ini versi lama. Pasang versi terbaru dari ' + UPD.ALAMAT + ', lalu buka lagi.');
  throw new Error('SESI_HABIS');
}

// Halaman siswa lama saat WAJIB: arahkan ke aplikasi web.
function sjgHalaman_() {
  var url = 'https://' + UPD.ALAMAT.replace(/[^\/]*$/, '');
  return HtmlService.createHtmlOutput('<div style="font-family:sans-serif;max-width:480px;margin:15vh auto;padding:0 20px;text-align:center">' +
    '<h2>Halaman ini sudah dipindah</h2><p>Belajar kini lewat aplikasi web. Masuk dengan nama dan PIN yang sama.</p>' +
    '<p><a target="_top" style="display:inline-block;background:#6C4CE0;color:#fff;padding:12px 22px;border-radius:10px;text-decoration:none" href="' + url + '">Buka aplikasi</a></p></div>')
    .setTitle('Halaman dipindah').addMetaTag('viewport', 'width=device-width, initial-scale=1');
}
