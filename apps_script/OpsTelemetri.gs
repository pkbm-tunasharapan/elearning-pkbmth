// Fase 0.4 - telemetri pemicu & kuota Apps Script ke Supabase (tabel ops_harian, RPC ops_catat; tanpa data pribadi).
//   pemicu|bljPemicu, pemicu|sinkronSimSetara : durasi eksekusi pemicu (kuota waktu pemicu akun konsumen 90 mnt/hari)
//   pemicu|waSbAntrean      : total satu eksekusi pengurasan antrean (termasuk menunggu saat sepi)
//   pemicu|waSbAntrean_kerja: bagian yang benar-benar menyalin butir (sisanya = tidur menunggu)
//   kuota|urlfetch_rpc      : jumlah UrlFetch ke RPC Supabase lewat bljRpc_ (kuota UrlFetch 20.000/hari)
//   kuota|email_sisa        : sisa kuota email harian saat dikirim (rata-rata = total_ms / n; maks = maks_ms)
// Penumpukan: memori per eksekusi -> cache skrip (opsSimpan_) -> Supabase paling sering tiap 10 menit (opsKirim_).
//   srv|<fn>                : durasi fungsi API di server (tanpa jaringan HP; bandingkan dengan gas|<fn> dari aplikasi)
//   rinci|<fn>|tab:<TAB>    : waktu baca satu tab (absBaca_), uj:<JENIS> (ujBaca_), rpc:<nama> (bljRpc_) di dalam <fn>
//   rinci|<fn>|sh:<Tab>     : waktu baca satu sheet utuh (getSheetData, Absensi)
//   rinci|<fn>|h:<bagian>   : waktu hitungan nilai (06c). Bertumpuk: h:nilKtx memuat tab:/uj:/sh:/h:diskusi, h:rekapKelas
//                             memuat h:hdrOnline, h:hdrOnline memuat sh:Absensi. Jangan dijumlahkan begitu saja.
//   banding|nld_sama, nld_beda : pembanding nilai diskusi 06c (n = jumlah banding, total_ms = jumlah kunci yang beda)
//   Sumber baru WAJIB ditambahkan ke daftar di RPC ops_catat; yang tidak terdaftar dibuang tanpa galat.
//   rinci|bljPemicu|L:<langkah>: durasi tiap langkah pemicu belajar
var OPS_BUF_ = {};
var OPS_FN_ = '', OPS_T_ = 0;

// Catat waktu satu bacaan di dalam fungsi yang sedang berjalan (API atau pemicu).
function opsRinci_(label, t0) {
  try { opsCatat_('rinci', String(OPS_FN_ || globalThis.__API_FN || 'lain').replace(/[^A-Za-z0-9_]/g, '').slice(0, 60) || 'lain', Date.now() - t0, label); } catch (e) {}
}
// Penanda langkah pemicu: durasi sejak penanda sebelumnya dicatat atas nama langkah yang baru selesai.
function opsLangkah_(nama) {
  var n = Date.now();
  if (OPS_T_ && nama) { try { opsCatat_('rinci', 'bljPemicu', n - OPS_T_, 'L:' + nama); } catch (e) {} }
  OPS_T_ = n;
}
var OPS = { CACHE: 'ops_agg', AKHIR: 'ops_kirim_akhir', JEDA_MS: 10 * 60000 };

function opsCatat_(sumber, fn, ms, kode) {
  var k = sumber + '|' + fn + '|' + (kode || '');
  var a = OPS_BUF_[k] || (OPS_BUF_[k] = [0, 0, 0, 0]);
  ms = Math.max(0, Math.round(Number(ms) || 0));
  a[0]++; a[1] += ms; if (ms > a[2]) a[2] = ms; if (ms > 5000) a[3]++;
}

// Gabungkan buffer eksekusi ini ke cache skrip (dipanggil di akhir doPost dan akhir pemicu).
function opsSimpan_() {
  var ks = Object.keys(OPS_BUF_);
  if (!ks.length) return;
  try {
    var c = CacheService.getScriptCache(), d = {};
    try { d = JSON.parse(c.get(OPS.CACHE) || '{}'); } catch (e) {}
    ks.forEach(function(k) {
      var a = OPS_BUF_[k], b = d[k] || [0, 0, 0, 0];
      d[k] = [b[0] + a[0], b[1] + a[1], Math.max(b[2], a[2]), b[3] + a[3]];
    });
    var s = JSON.stringify(d);
    if (s.length < 90000) c.put(OPS.CACHE, s, 21600);
  } catch (e2) {}
  OPS_BUF_ = {};
}

// Kirim agregat ke Supabase (dari bljPemicu; paling sering tiap OPS.JEDA_MS). Gagal kirim = agregat dibuang.
function opsKirim_() {
  try { opsCatat_('kuota', 'email_sisa', MailApp.getRemainingDailyQuota()); } catch (eM) {}
  opsSimpan_();
  try {
    var c = CacheService.getScriptCache(), akhir = Number(c.get(OPS.AKHIR) || 0);
    if (Date.now() - akhir < OPS.JEDA_MS) return 0;
    var d = {};
    try { d = JSON.parse(c.get(OPS.CACHE) || '{}'); } catch (e) {}
    c.remove(OPS.CACHE);
    c.put(OPS.AKHIR, String(Date.now()), 21600);
    var b = Object.keys(d).map(function(k) {
      var p = k.split('|');
      return [p[0], p[1], p.slice(2).join('|')].concat(d[k]);
    });
    if (!b.length || !PND.URL) return 0;
    var minta = [];   // RPC menerima paling banyak 400 baris per kiriman
    for (var i = 0; i < b.length; i += 400) minta.push({ url: PND.URL + '/rest/v1/rpc/ops_catat',
      method: 'post', contentType: 'application/json', muteHttpExceptions: true,
      headers: { apikey: PND.KUNCI_PUBLIK }, payload: JSON.stringify({ p_isi: { v: '', pf: 'gas', b: b.slice(i, i + 400) } }) });
    UrlFetchApp.fetchAll(minta);
    return b.length;
  } catch (e2) { return 0; }
}
