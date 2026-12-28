// ============================================================================
// PAYMENT GATEWAY DOKU CHECKOUT (v1.48.0, Keuangan Tahap E)
// - Kunci: Pengaturan Referral -> Payment gateway -> DOKU (Client ID + Secret Key; disimpan di Script Properties,
//   bersama aturan referral; Secret Key tidak pernah dikirim balik utuh ke aplikasi).
// - Order dibuat lewat POST /checkout/v1/payment (tanda tangan HMACSHA256), pembeli membayar di halaman DOKU.
// - Pembayaran dicatat otomatis saat DOKU mengirim notifikasi (Notification URL = alamat /exec web app) ATAU saat
//   pemeriksaan status (tombol Cek status, pembukaan daftar, pemicu tiap jam). Notifikasi TIDAK dipercaya begitu
//   saja: status selalu dikonfirmasi ke DOKU (GET /orders/v1/status) karena Apps Script tidak bisa membaca header
//   tanda tangan notifikasi.
// - Pemasukan dicatat sebesar yang dibayar; biaya layanan per kanal (QRIS, VA, e-wallet, kartu) dicatat terpisah
//   sebagai pengeluaran ADM dengan nomor invoice yang sama. Akun kas: Saldo Payment Gateway.
// - Jenis order: Pendaftaran (referral), Tagihan WB, dan Custom (VA custom pembayar umum, v1.68.0 - VaCustom.gs).
// ============================================================================
var GW = {
  TAB: 'GATEWAY ORDER',
  HDR: ['INVOICE', 'WAKTU', 'JENIS', 'REF', 'ID WB', 'NAMA', 'URAIAN', 'JUMLAH', 'STATUS', 'URL', 'KADALUARSA', 'KANAL', 'DIBAYAR PADA', 'ID TRANSAKSI', 'CATATAN', 'PENYEDIA', 'DIBUAT OLEH', 'POKOK', 'BIAYA ADMIN', 'METODE', 'INFO BAYAR'],
  BASE: { sandbox: 'https://api-sandbox.doku.com', produksi: 'https://api.doku.com' },
  MASA_BAWAAN: 1440, REKON_HARI: 3,
  V_POPUP: '1.90.0'   // v1.90.0: versi aplikasi pertama yang menampilkan info bayar sebagai popup (Midtrans Core API)
};
// Aplikasi pemanggil sudah bisa menampilkan popup info bayar? (versi dikirim aplikasi di setiap permintaan)
function gwPopupBoleh_() {
  var v = String(globalThis.__API_V || '');
  return !!v && typeof updBanding_ === 'function' && updBanding_(v, GW.V_POPUP) >= 0;
}
function gwInfo_(x) {
  try { var j = JSON.parse(String((x && x['INFO BAYAR']) || '') || 'null'); return j && typeof j === 'object' ? j : null; } catch (e) { return null; }
}

// ---------- tabel order ----------
function gwTab_() {
  // Rancangan 03b: pesanan di Supabase (lembar tiruan, IndukDua.gs). Pembaca & penulis di bawah tidak berubah.
  if (typeof in2Utama_ === 'function' && in2Utama_('gw')) return in2Baca_(GW.TAB).sh;
  var ss = SpreadsheetApp.getActiveSpreadsheet(), sh = ss.getSheetByName(GW.TAB);
  if (!sh) {
    sh = ss.insertSheet(GW.TAB);
    sh.getRange(1, 1, 1, GW.HDR.length).setValues([GW.HDR]).setFontWeight('bold');
    sh.setFrozenRows(1);
    sh.getRange(2, 1, 1000, GW.HDR.length).setNumberFormat('@');
  } else if (sh.getLastColumn() < GW.HDR.length) {
    var ada = sh.getLastColumn();   // v1.49.0: kolom baru di kanan
    sh.getRange(1, ada + 1, 1, GW.HDR.length - ada).setValues([GW.HDR.slice(ada)]).setFontWeight('bold');
  }
  return sh;
}
function gwBaca_() {
  var sh = gwTab_(), n = sh.getLastRow() - 1, out = [];
  if (n < 1) return out;
  sh.getRange(2, 1, n, GW.HDR.length).getValues().forEach(function(r, i) {
    if (!sTeks_(r[0]).trim()) return;
    var o = { _baris: i + 2 };
    GW.HDR.forEach(function(h, j) { o[h] = r[j] instanceof Date ? Utilities.formatDate(r[j], absTz_(), 'yyyy-MM-dd HH:mm') : sTeks_(r[j]); });
    out.push(o);
  });
  return out;
}
function gwTambah_(o) {
  var sh = gwTab_(), row = GW.HDR.map(function(h) { return o[h] === undefined || o[h] === null ? '' : o[h]; });
  sh.getRange(sh.getLastRow() + 1, 1, 1, GW.HDR.length).setNumberFormat('@').setValues([row]);
}
function gwUbah_(baris, o) {
  var sh = gwTab_();
  Object.keys(o).forEach(function(h) { var j = GW.HDR.indexOf(h); if (j >= 0) sh.getRange(baris, j + 1).setValue(o[h]); });
}
function gwCari_(invoice) { return gwBaca_().filter(function(x) { return x['INVOICE'] === String(invoice); })[0] || null; }

// ---------- aturan & API DOKU ----------
function gwDoku_() {
  var g = rfAturan_().gateway || {};
  return { aktif: !!g.aktif && g.penyedia === 'doku' && !!g.dokuClientId && !!g.dokuSecretKey, produksi: !!g.produksi, clientId: g.dokuClientId || '',
    secret: g.dokuSecretKey || '', masa: Math.round(Number(g.dokuMasaBayar) || GW.MASA_BAWAAN), g: g };
}
// v1.89.0: Midtrans Snap sebagai penyedia kedua (pilihan "penyedia" di Pengaturan Referral -> Payment gateway).
// Batas waktu bayar memakai pengaturan yang sama (dokuMasaBayar, menit).
function gwMidtrans_(produksi) {
  var g = rfAturan_().gateway || {};
  return { aktif: !!g.aktif && g.penyedia === 'midtrans' && !!g.serverKey, produksi: produksi === undefined ? !!g.produksi : !!produksi,
    serverKey: g.serverKey || '', masa: Math.round(Number(g.dokuMasaBayar) || GW.MASA_BAWAAN), g: g, penyedia: 'midtrans', nama: 'Midtrans' };
}
// Penyedia yang dipakai untuk order BARU.
function gwAktif_() {
  var g = rfAturan_().gateway || {};
  if (g.penyedia !== 'midtrans') { var d = gwDoku_(); d.penyedia = 'doku'; d.nama = 'DOKU'; return d; }   // tanpa pilihan = DOKU (seperti sebelumnya)
  return gwMidtrans_();
}
// Penyedia order yang SUDAH dibuat (kolom PENYEDIA), supaya order lama tetap diperiksa ke penyedia asalnya.
function gwOrderMidtrans_(x) { return /^Midtrans/i.test(String((x && x['PENYEDIA']) || '')); }
function gwNamaOrder_(x) { return gwOrderMidtrans_(x) ? 'Midtrans' : 'DOKU'; }
// Pengaturan gateway dengan penyedia order itu (untuk katalog metode & biaya layanan).
function gwCfgOrder_(x) {
  var g = JSON.parse(JSON.stringify(rfAturan_().gateway || {}));
  g.penyedia = gwOrderMidtrans_(x) ? 'midtrans' : 'doku';
  return g;
}
// v1.89.2: nama kanal untuk tampilan pengguna (notifikasi, status), tanpa nama penyedia: "QRIS", "VA BRI", "GoPay".
// Nama penyedia (DOKU/Midtrans) hanya ada di pencatatan keuangan lembaga.
function gwNamaKanal_(x, kanal) {
  var m = null;
  try { m = gwMetodeCari_(kanal || (x && x['METODE']), gwCfgOrder_(x)); } catch (e) {}
  if (m && m.nama) return String(m.nama).replace(/\s*\(.*\)\s*$/, '');
  var k = String(kanal || '').trim();
  return k ? k.replace(/_/g, ' ') : 'online';
}
function gwWajibAktif_() {
  var d = gwAktif_();
  if (!d.aktif) throw new Error('Pembayaran online belum diaktifkan Admin (Pengaturan Referral → Payment gateway).');
  return d;
}
function gwWaktuUtc_() { return Utilities.formatDate(new Date(), 'UTC', "yyyy-MM-dd'T'HH:mm:ss'Z'"); }
function gwTandaTangan_(d, reqId, ts, target, body) {
  var komp = 'Client-Id:' + d.clientId + '\nRequest-Id:' + reqId + '\nRequest-Timestamp:' + ts + '\nRequest-Target:' + target;
  if (body !== null && body !== undefined) {
    komp += '\nDigest:' + Utilities.base64Encode(Utilities.computeDigest(Utilities.DigestAlgorithm.SHA_256, body, Utilities.Charset.UTF_8));
  }
  return 'HMACSHA256=' + Utilities.base64Encode(Utilities.computeHmacSha256Signature(komp, d.secret, Utilities.Charset.UTF_8));
}
function gwPanggil_(d, metode, target, isi) {
  var body = isi ? JSON.stringify(isi) : null, reqId = Utilities.getUuid(), ts = gwWaktuUtc_();
  var opsi = {
    method: metode, muteHttpExceptions: true,
    headers: { 'Client-Id': d.clientId, 'Request-Id': reqId, 'Request-Timestamp': ts, 'Signature': gwTandaTangan_(d, reqId, ts, target, body) }
  };
  if (body) { opsi.contentType = 'application/json'; opsi.payload = body; }
  var res = UrlFetchApp.fetch((d.produksi ? GW.BASE.produksi : GW.BASE.sandbox) + target, opsi);
  var j = {};
  try { j = JSON.parse(res.getContentText() || '{}'); } catch (e) {}
  return { kode: res.getResponseCode(), json: j, teks: res.getContentText().slice(0, 300) };
}

// Biaya layanan per kanal. Baris aturan "KANAL persen tetap", mis. "QRIS 0.7 0", "VIRTUAL_ACCOUNT 0 4000", "EMONEY 1.5 0".
function gwBiaya_(jml, kanal, g) {
  var m = gwMetodeCari_(kanal, g);   // v1.49.0: tarif dari katalog metode (kode persis)
  if (m) return { biaya: Math.round(jml * m.persen / 100) + m.tetap, ket: (m.persen ? m.persen + '%' : '') + (m.persen && m.tetap ? ' + ' : '') + (m.tetap ? honRp_(m.tetap) : '') + ' (' + m.nama + ')' };
  var k = String(kanal || '').toUpperCase(), persen = Number(g.biayaPersen) || 0, tetap = Math.round(Number(g.biayaTetap) || 0), cocok = '';
  String(g.biayaKanal || '').split(/\r?\n/).forEach(function(baris) {
    var p = baris.trim().split(/\s+/);
    if (p.length < 2 || !p[0]) return;
    var kunci = p[0].toUpperCase();
    if (k.indexOf(kunci) >= 0 && kunci.length > cocok.length) {
      cocok = kunci; persen = Number(String(p[1]).replace(',', '.')) || 0; tetap = Math.round(Number(String(p[2] || '0').replace(/[^\d]/g, '')) || 0);
    }
  });
  var biaya = Math.round(jml * persen / 100) + tetap;
  return { biaya: biaya, ket: (persen ? persen + '%' : '') + (persen && tetap ? ' + ' : '') + (tetap ? honRp_(tetap) : '') + (cocok ? ' (kanal ' + cocok + ')' : '') };
}

// Buat (atau pakai ulang) order. o: {jenis, ref, idWb, nama, uraian, jumlah, email, hp, oleh}
// v1.49.0: o.pokok = tagihan/biaya pendaftaran; o.metode = kode metode DOKU (dipilih lebih dulu). Total = pokok + biaya admin
// (ditanggung pembayar, dihitung dari katalog metode, tidak bisa diubah).
function gwBuatOrder_(o) {
  var d = gwWajibAktif_(), m = gwMetodeCari_(o.metode, d.g);
  if (!m) throw new Error('Pilih metode pembayaran.');
  var h = gwHitungTotal_(o.pokok, m), jml = h.total;
  if (h.pokok < 1000) throw new Error('Jumlah pembayaran online minimal Rp1.000.');
  var kini = Date.now(), popup = gwPopupBoleh_();
  var lama = gwBaca_().filter(function(x) {
    return x['JENIS'] === o.jenis && x['REF'] === String(o.ref) && x['ID WB'] === String(o.idWb || '') && Number(x['JUMLAH']) === jml && x['METODE'] === m.kode
      && x['STATUS'] === 'Menunggu' && (popup ? (x['URL'] || x['INFO BAYAR']) : x['URL']) && (!x['KADALUARSA'] || new Date(String(x['KADALUARSA']).replace(' ', 'T') + ':00+07:00').getTime() - kini > 10 * 60000);
  })[0];
  if (lama) return { invoice: lama['INVOICE'], url: lama['URL'], jumlah: jml, pokok: h.pokok, biaya: h.biaya, metode: m.nama, kadaluarsa: lama['KADALUARSA'], lama: true,
    judul: o.judul || o.uraian || '', nama: o.nama || '', info: popup ? gwInfo_(lama) : null };
  var awal = o.jenis === 'Pendaftaran' ? 'REG' : o.jenis === 'Custom' ? 'VAC' : 'TAG';
  var invoice = (awal + '-' + Utilities.formatDate(new Date(), absTz_(), 'yyMMdd') + '-' + absId_().toUpperCase()).slice(0, 60);
  var isi = {
    order: { amount: jml, invoice_number: invoice, currency: 'IDR', line_items: [{ name: String(o.uraian || o.jenis).slice(0, 60), price: h.pokok, quantity: 1 }]
      .concat(h.biaya > 0 ? [{ name: ('Biaya admin ' + m.nama).slice(0, 60), price: h.biaya, quantity: 1 }] : []) },
    payment: { payment_due_date: d.masa, payment_method_types: [m.kode] },
    customer: { id: String(o.idWb || o.ref).slice(0, 50), name: String(o.nama || 'Peserta').slice(0, 60) }
  };
  if (o.email && /@/.test(o.email)) isi.customer.email = String(o.email).slice(0, 100);
  if (o.hp) isi.customer.phone = String(o.hp).replace(/[^\d]/g, '').slice(0, 16);
  var pay = {}, info = null;
  if (d.penyedia === 'midtrans') {
    // v1.90.0: aplikasi baru -> Core API (info bayar tampil sebagai popup di aplikasi); aplikasi lama -> halaman Snap
    if (popup && gwMtBisaPopup_(m.kode)) { info = gwMtCharge_(d, invoice, h, m, o); pay.url = ''; }
    else pay.url = gwMtBuat_(d, invoice, h, m, o);
  } else {
  var r = gwPanggil_(d, 'post', '/checkout/v1/payment', isi);
  pay = ((r.json || {}).response || {}).payment || {};
  if (r.kode >= 300 || !pay.url) {
    try { catat_('Sistem', '', o.oleh || 'Sistem', 'DOKU order GAGAL', invoice + ' HTTP ' + r.kode + ' ' + r.teks, 'GAGAL'); } catch (e) {}
    var pesanDoku = '';
    try { pesanDoku = [].concat((r.json || {}).message || (r.json || {}).error || []).join(' ').slice(0, 160); } catch (eM) {}
    void pesanDoku;   // v1.89.2: rincian (termasuk pesan penyedia) tercatat di Log Aktivitas
    throw new Error('Gagal membuat pembayaran online (HTTP ' + r.kode + '). Coba lagi beberapa saat atau pilih metode lain; bila tetap gagal, hubungi admin (rincian di Log Aktivitas).');
  }
  }
  var kd = '';
  try { kd = Utilities.formatDate(new Date(kini + d.masa * 60000), absTz_(), 'yyyy-MM-dd HH:mm'); } catch (e2) {}
  if (info && /^\d{4}-\d{2}-\d{2} \d{2}:\d{2}/.test(String(info.kadaluarsa || ''))) kd = String(info.kadaluarsa).slice(0, 16);   // batas dari Midtrans
  gwTambah_({ 'INVOICE': invoice, 'WAKTU': rfWaktu_(), 'JENIS': o.jenis, 'REF': String(o.ref), 'ID WB': String(o.idWb || ''), 'NAMA': o.nama || '', 'URAIAN': String(o.uraian || '').slice(0, 200),
    'JUMLAH': jml, 'STATUS': 'Menunggu', 'URL': pay.url, 'KADALUARSA': kd, 'PENYEDIA': d.nama + (d.produksi ? '' : ' (sandbox)'), 'DIBUAT OLEH': o.oleh || '',
    'POKOK': h.pokok, 'BIAYA ADMIN': h.biaya, 'METODE': m.kode, 'INFO BAYAR': info ? JSON.stringify(info) : '' });
  return { invoice: invoice, url: pay.url, jumlah: jml, pokok: h.pokok, biaya: h.biaya, metode: m.nama, kadaluarsa: kd, lama: false, judul: o.judul || o.uraian || '', nama: o.nama || '', info: info };
}

// Periksa status ke DOKU dan selesaikan bila lunas. Hasil: status order sesudahnya.
function gwPeriksa_(invoice) {
  var x = gwCari_(invoice);
  if (!x) return { status: 'Tidak dikenal' };
  if (x['STATUS'] === 'Lunas') return { status: 'Lunas', idTransaksi: x['ID TRANSAKSI'] };
  if (gwOrderMidtrans_(x)) return gwMtPeriksa_(x);   // v1.89.0
  var d = gwDoku_();
  if (!d.clientId || !d.secret) return { status: x['STATUS'] };
  var r = gwPanggil_(d, 'get', '/orders/v1/status/' + encodeURIComponent(invoice), null);
  var j = r.json || {}, st = String(((j.transaction || {}).status) || '').toUpperCase();
  // v1.48.1: alasan pemeriksaan yang tidak lunas dicatat di order (kolom CATATAN) dan dikembalikan ke aplikasi
  var ket = 'Cek status DOKU ' + rfWaktu_() + ': HTTP ' + r.kode + (st ? ', status ' + st : '') + (st === 'SUCCESS' ? '' : ' ' + String(r.teks || '').replace(/\s+/g, ' ').slice(0, 220));
  if (st !== 'SUCCESS') { try { gwUbah_(x._baris, { 'CATATAN': ket }); } catch (eK) {} }
  if (r.kode >= 300 && r.kode !== 404) return { status: x['STATUS'], galat: ket };
  if (st === 'SUCCESS') {
    var bayar = Math.round(Number((j.order || {}).amount) || Number(x['JUMLAH']) || 0);
    var kanal = String(((j.channel || {}).id) || ((j.service || {}).id) || '');
    return gwSelesai_(x, bayar, kanal);
  }
  if (st === 'FAILED' || st === 'EXPIRED') { gwUbah_(x._baris, { 'STATUS': st === 'FAILED' ? 'Gagal' : 'Kedaluwarsa', 'CATATAN': 'Status DOKU ' + st }); return { status: st === 'FAILED' ? 'Gagal' : 'Kedaluwarsa' }; }
  if (x['KADALUARSA'] && new Date(x['KADALUARSA']).getTime() < Date.now() - 6 * 3600000 && st !== 'PENDING') { gwUbah_(x._baris, { 'STATUS': 'Kedaluwarsa' }); return { status: 'Kedaluwarsa' }; }
  return { status: 'Menunggu', galat: ket };
}

// Penyelesaian (sekali saja, dikunci).
function gwSelesai_(x, bayar, kanal) {
  var lock = LockService.getScriptLock();
  lock.waitLock(25000);
  try {
    // Rancangan 03b: di dalam kunci pesanan & transaksi dibaca segar dari Supabase, dan pesanan Lunas + transaksi + VA + QR
    // tersimpan SEKALIGUS sebelum kunci dilepas (gagal -> tidak ada yang tersimpan, pesanan tetap Menunggu).
    return typeof in2KeuDalamKunci_ === 'function' ? in2KeuDalamKunci_(function() { return gwSelesaiInti_(x, bayar, kanal); }) : gwSelesaiInti_(x, bayar, kanal);
  } finally {
    // v1.70.6: tulisan wajib tersimpan sebelum kunci dilepas; tanpa ini panggilan berikutnya (notifikasi DOKU / cek status
    // dari aplikasi) bisa membaca status lama 'Menunggu' lalu mencatat pembayaran yang sama dua kali.
    try { SpreadsheetApp.flush(); } catch (eF) {}
    lock.releaseLock();
  }
}
function gwSelesaiInti_(x, bayar, kanal) {
  x = gwCari_(x['INVOICE']);
  if (x['STATUS'] === 'Lunas') return { status: 'Lunas', idTransaksi: x['ID TRANSAKSI'] };
  // v1.70.6: pengaman catat ganda - bila transaksi dengan invoice ini sudah ada di Arus Keuangan, cukup tandai Lunas
  var sudah = gwTrxAda_(x['INVOICE']);
  if (sudah) {
    gwUbah_(x._baris, { 'STATUS': 'Lunas', 'DIBAYAR PADA': x['DIBAYAR PADA'] || rfWaktu_(), 'KANAL': kanal || x['KANAL'], 'ID TRANSAKSI': sudah, 'CATATAN': 'Sudah tercatat sebelumnya (tidak dicatat ulang)' });
    return { status: 'Lunas', idTransaksi: sudah };
  }
  var g = gwCfgOrder_(x), nmG = gwNamaOrder_(x), nmK = gwNamaKanal_(x, kanal), fee = gwBiaya_(bayar, kanal || x['METODE'], g), ids = '', catatan = '';   // v1.89.0
  var pokok = Math.round(Number(x['POKOK']) || bayar), adminBayar = Math.max(0, bayar - pokok);   // v1.49.0
  if (x['JENIS'] === 'Pendaftaran') {
    var rf = rfCari_(x['REF']);
    if (['Lunas', 'Pengembalian Diajukan', 'Dikembalikan'].indexOf(rf['STATUS BAYAR']) >= 0) {
      catatan = 'Pendaftaran sudah berstatus ' + rf['STATUS BAYAR'] + ' saat pembayaran ' + nmG + ' masuk; periksa kemungkinan bayar ganda.';
      ids = gwCatatLain_(x, bayar, kanal, fee, catatan);
    } else {
      rfUbah_('DAFTAR', rf._baris, { 'STATUS BAYAR': 'Lunas', 'JUMLAH BAYAR': pokok, 'METODE BAYAR': 'Online ' + nmK, 'ORDER GATEWAY': x['INVOICE'],
        'VERIF BAYAR OLEH': 'Gateway otomatis', 'VERIF BAYAR PADA': rfWaktu_(), 'DIPERBARUI': rfWaktu_() });
      var oto = { nama: 'Gateway otomatis', peran: 'Sistem', biayaGw: fee };
      ids = rfCatatBayarAman_(rfCari_(x['REF']), oto, true);
      if (adminBayar > 0) ids = [ids, gwCatatAdminBayar_(x, adminBayar, kanal, 'Swadaya')].filter(String).join(',');
      rfSelesaikan_(rfCari_(x['REF']), oto);
      rfNotif_(rf['PROMOTOR KUNCI'], 'Pembayaran lunas: ' + rf['NAMA'], 'Dibayar online (' + nmK + ').');
      npKirim_('bayar_online_masuk', { judul: 'Biaya pendaftaran dibayar online ' + honRp_(pokok), isi: rf['NAMA'] + ' (' + nmK + ').', aksi: 'referral_admin', ref: 'gw|' + x['INVOICE'] });   // v1.50.0: notifikasi
    }
  } else if (x['JENIS'] === 'Custom') {
    ids = vcCatat_(x, pokok, kanal, fee, bayar, adminBayar);   // v1.68.0: VA custom pembayar umum
  } else {
    ids = gwCatatTagihan_(x, pokok, kanal, fee, bayar, adminBayar);
  }
  // Rancangan 03a: GATEWAY ORDER masih di Sheet -> transaksi (Supabase) disimpan DULU, baru pesanan ditandai Lunas
  // (tidak ada Lunas tanpa transaksi). Rancangan 03b: pesanan sudah di Supabase -> keduanya satu kiriman (in2KeuDalamKunci_).
  if (typeof in2KeuSimpanSekarang_ === 'function' && !(typeof in2Utama_ === 'function' && in2Utama_('gw'))) in2KeuSimpanSekarang_();
  gwUbah_(x._baris, { 'STATUS': 'Lunas', 'DIBAYAR PADA': rfWaktu_(), 'KANAL': kanal, 'ID TRANSAKSI': ids, 'CATATAN': catatan, 'JUMLAH': bayar });
  try { catat_('Sistem', '', 'Gateway otomatis', nmG + ' lunas', x['INVOICE'] + ' ' + honRp_(bayar) + ' ' + kanal, 'OK'); } catch (e) {}
  return { status: 'Lunas', idTransaksi: ids };
}
// ID transaksi Arus Keuangan yang sudah memuat invoice ini ('' = belum ada).
function gwTrxAda_(invoice) {
  var inv = String(invoice || '');
  if (!inv) return '';
  var t = keuTrxTab_(), cU = absCol_(t, 'URAIAN'), cI = absCol_(t, 'ID TRANSAKSI'), cS = absCol_(t, 'STATUS'), ids = [];
  if (cU < 0) return '';
  for (var i = 1; i < t.v.length; i++) {
    if (String(t.v[i][cU]).indexOf('invoice ' + inv) < 0) continue;
    if (cS >= 0 && String(t.v[i][cS]).trim() && String(t.v[i][cS]).trim() !== 'Disetujui') continue;
    ids.push(String(t.v[i][cI]));
  }
  return ids.join(',');
}
function gwBarisDasar_(tgl, sumber, nmG) {
  var sim = {};
  try { sim = absSim_(); } catch (e) {}
  return { 'TANGGAL': tgl, 'STATUS': 'Disetujui', 'TANGGAL KEPUTUSAN': tgl, 'TAHUN PELAJARAN': sim.tahun || '', 'DICATAT OLEH': 'Gateway otomatis', 'DICATAT PADA': absWaktu_(),
    'SUMBER DANA': sumber, 'AKUN KAS': kalAkunBawaan_('gateway'), 'DIPUTUS OLEH': 'Sistem (pembayaran online ' + (nmG || 'DOKU') + ')' };
}
function gwCatatBiaya_(x, bayar, kanal, fee, sumber) {
  if (!(fee.biaya > 0)) return '';
  rfKategori_(KAL.KAT_ADM, 'Biaya Administrasi Payment Gateway', 'Pengeluaran');
  var nmG = gwNamaOrder_(x);
  return rfTrx_(kalGabung_(gwBarisDasar_(absHariIni_(), sumber, nmG), {
    'JENIS': 'Pengeluaran', 'KATEGORI KEUANGAN': KAL.KAT_ADM, 'PIHAK TERKAIT': nmG, 'JUMLAH': fee.biaya,
    'URAIAN': ('Biaya layanan ' + nmG + ' ' + fee.ket + ' atas ' + honRp_(bayar) + ' (invoice ' + x['INVOICE'] + ', ' + (x['NAMA'] || '') + ')').slice(0, 300),
    'CATATAN KEPUTUSAN': 'Dibayar ' + honRp_(bayar) + ' - biaya ' + honRp_(fee.biaya) + ' = diterima bersih ' + honRp_(bayar - fee.biaya) + '. Sesuaikan bila laporan ' + nmG + ' berbeda.'
  }));
}
function gwCatatTagihan_(x, bayar, kanal, fee, total, adminBayar) {
  total = total || bayar;
  var tag = keuTagCari_(x['REF']), sumber = KEU.SUMBER_KAT[tag.kategori] || 'Swadaya', nmG = gwNamaOrder_(x), nmK = gwNamaKanal_(x, kanal);
  var t = keuTrxTab_(), id = 'TRX-' + absId_().toUpperCase();
  t.sh.appendRow(absBaris_(t, kalGabung_(gwBarisDasar_(absHariIni_(), sumber, nmG), {
    'ID TRANSAKSI': id, 'JENIS': 'Pemasukan', 'KATEGORI KEUANGAN': tag.kategori, 'WARGA BELAJAR': x['ID WB'], 'TAGIHAN': tag.id, 'JUMLAH': bayar,
    'URAIAN': ('Pembayaran ' + tag.nama + ' - ' + x['NAMA'] + ' (' + nmG + ' ' + kanal + ', invoice ' + x['INVOICE'] + ')').slice(0, 300), 'PIHAK TERKAIT': x['NAMA'],
    'CATATAN KEPUTUSAN': 'Dibayar online; dicatat sebesar yang dibayar'
  })));
  var a = adminBayar > 0 ? gwCatatAdminBayar_(x, adminBayar, kanal, sumber) : '';
  var b = gwCatatBiaya_(x, total, kanal, fee, sumber);
  try { catat_('Sistem', '', 'Gateway otomatis', 'Bayar tagihan online', tag.nama + ' ' + x['NAMA'] + ' ' + bayar + (adminBayar ? ' + admin ' + adminBayar : ''), 'OK'); } catch (e) {}
  npBayarDiterima_(x['ID WB'], tag.nama, bayar, 'online ' + nmK);   // v1.50.0: notifikasi
  aqrSetelahBayar_(tag.id, x['ID WB'], 'Online ' + nmK, id);   // v1.67.0: aktivasi QR otomatis bila lunas
  if (typeof rlSetelahBayar_ === 'function') rlSetelahBayar_(tag.id, x['ID WB']);   // v1.93.0
  npKirim_('bayar_online_masuk', { judul: 'Pembayaran online masuk ' + honRp_(bayar), isi: tag.nama + ' - ' + x['NAMA'] + ' (' + nmK + ').', aksi: 'keuangan', ref: 'gw|' + x['INVOICE'] });
  return [id, a, b].filter(String).join(',');
}
// Uang masuk yang tidak cocok dengan apa pun (mis. bayar ganda): tetap dicatat agar kas sesuai, ditandai untuk diperiksa.
function gwCatatLain_(x, bayar, kanal, fee, catatan) {
  rfKategori_('LPM', 'Penerimaan Lain-lain', 'Pemasukan');
  var nmG = gwNamaOrder_(x);
  var id = rfTrx_(kalGabung_(gwBarisDasar_(absHariIni_(), 'Swadaya', nmG), {
    'JENIS': 'Pemasukan', 'KATEGORI KEUANGAN': 'LPM', 'PIHAK TERKAIT': x['NAMA'], 'JUMLAH': bayar,
    'URAIAN': ('Pembayaran ' + nmG + ' perlu diperiksa: ' + x['URAIAN'] + ' (invoice ' + x['INVOICE'] + ', ' + kanal + ')').slice(0, 300), 'CATATAN KEPUTUSAN': catatan.slice(0, 300)
  }));
  return [id, gwCatatBiaya_(x, bayar, kanal, fee, 'Swadaya')].filter(String).join(',');
}

// Notifikasi HTTP DOKU (dipanggil dari doPost). Isi notifikasi hanya pemicu; status dikonfirmasi ke DOKU.
function dokuNotif_(body) {
  var inv = String(((body || {}).order || {}).invoice_number || '');
  if (!inv || !gwCari_(inv)) return { ok: false };
  // v1.48.2: notifikasi datang ±2 detik setelah bayar, saat cek status DOKU kadang masih PENDING.
  // Bila notifikasi menyatakan SUCCESS, cek ulang sampai 3 kali dengan jeda (tetap dikonfirmasi ke DOKU).
  var h = gwPeriksa_(inv), sukses = String(((body || {}).transaction || {}).status || '').toUpperCase() === 'SUCCESS';
  for (var i = 0; i < 3 && sukses && h.status === 'Menunggu'; i++) {
    Utilities.sleep(3000 + i * 2000);
    h = gwPeriksa_(inv);
  }
  return h;
}
// Pemicu tiap jam: periksa order yang masih menunggu (maks. 3 hari).
function gwRekonsiliasi_() {
  var d = gwDoku_(), g = d.g || {};
  if ((!d.clientId || !d.secret) && !g.serverKey) return 0;   // v1.89.0: DOKU atau Midtrans
  var batas = Date.now() - GW.REKON_HARI * 86400000, n = 0;
  if (gwBaca_().some(function(x) { return x['STATUS'] === 'Menunggu'; }) && typeof ksbAntrean_ === 'function') ksbAntrean_(true);   // v1.105.0 (K3)
  gwBaca_().forEach(function(x) {
    if (x['STATUS'] !== 'Menunggu' || new Date(x['WAKTU']).getTime() < batas || n >= 40) return;
    n++;
    try { gwPeriksa_(x['INVOICE']); } catch (e) {}
  });
  if (n && typeof ksbKotor_ === 'function') ksbKotor_();   // v1.105.0 (K2)
  return n;
}

// ---------- endpoint petugas: tagihan WB ----------
function gwHpWb_(idWb) {
  try {
    var t = absBaca_('WARGA BELAJAR');
    for (var i = 1; i < t.v.length; i++) {
      if (sTeks_(absNilai_(t, t.v[i], 'ID WB')).trim() !== idWb) continue;
      return { hp: sTeks_(absNilai_(t, t.v[i], 'NO HP')).trim() || sTeks_(absNilai_(t, t.v[i], 'HP')).trim(), email: sTeks_(absNilai_(t, t.v[i], 'EMAIL')).trim() };
    }
  } catch (e) {}
  return { hp: '', email: '' };
}
// d: {idTagihan, idWb, metode} - v1.49.0: jumlah = sisa tagihan + biaya admin metode (tidak bisa diubah)
function waStafTagihanLinkBayar(token, d) {
  var p = stafDariToken_(token);
  keuWajib_(p, 'catat');
  d = d || {};
  var tag = keuTagCari_(d.idTagihan);
  var w = keuWbSemua_().filter(function(x) { return x.id === String(d.idWb); })[0];
  if (!w || !keuKena_(tag, w)) throw new Error('Warga belajar ini tidak termasuk sasaran tagihan.');
  var row = keuRinci_(tag, [w], keuBayarPeta_())[0];
  if (row.sisa <= 0) throw new Error('Tagihan ini sudah lunas.');
  var kontak = gwHpWb_(w.id);
  var o = gwBuatOrder_({ jenis: 'Tagihan', ref: tag.id, idWb: w.id, nama: w.nama, judul: tag.nama, uraian: tag.nama + ' - ' + w.nama, pokok: row.sisa, metode: d.metode, hp: kontak.hp, email: kontak.email, oleh: p.nama });
  catat_(p.peran, w.idRombel, p.nama, 'Link bayar ' + gwAktif_().nama, tag.nama + ' ' + w.nama + ' ' + o.jumlah + ' ' + o.invoice, 'OK');
  o.nama = w.nama; o.tagihan = tag.nama; o.hp = kontak.hp; o.lembaga = nilLembaga_().nama;
  return o;
}
function waStafTagihanCekBayar(token, invoice) {
  var p = stafDariToken_(token);
  keuWajib_(p, 'lihat');
  return gwPeriksa_(invoice);
}
// Daftar order (q: {idTagihan?}); order menunggu milik tagihan itu diperiksa sekalian (maks. 10).
function waStafTagihanOrder(token, q) {
  var p = stafDariToken_(token);
  keuWajib_(p, 'lihat');
  q = q || {};
  var n = 0, semua = gwBaca_().filter(function(x) { return !q.idTagihan || (x['JENIS'] === 'Tagihan' && x['REF'] === String(q.idTagihan)); });
  semua.forEach(function(x) { if (x['STATUS'] === 'Menunggu' && n < 10) { n++; try { gwPeriksa_(x['INVOICE']); } catch (e) {} } });
  if (n) semua = gwBaca_().filter(function(x) { return !q.idTagihan || (x['JENIS'] === 'Tagihan' && x['REF'] === String(q.idTagihan)); });
  return { aktif: gwAktif_().aktif, order: semua.reverse().slice(0, 300).map(function(x) {
    return { invoice: x['INVOICE'], waktu: x['WAKTU'], jenis: x['JENIS'], idWb: x['ID WB'], nama: x['NAMA'], uraian: x['URAIAN'], jumlah: Number(x['JUMLAH']) || 0,
      status: x['STATUS'], url: x['STATUS'] === 'Menunggu' ? x['URL'] : '', info: x['STATUS'] === 'Menunggu' ? gwInfo_(x) : null, kadaluarsa: x['KADALUARSA'], kanal: x['KANAL'], dibayarPada: x['DIBAYAR PADA'], catatan: x['CATATAN'] };
  }) };
}

// ---------- promotor: cek status pembayaran online ----------
function waRefCekBayar(token, id) {
  var m = rfMilik_(token, id), x = m.x;
  if (!x['ORDER GATEWAY'] || !/^(DOKU|Midtrans|Online)/.test(String(x['METODE BAYAR']))) return { status: x['STATUS BAYAR'] || 'Belum' };
  var h = gwPeriksa_(x['ORDER GATEWAY']);
  return { status: h.status, statusBayar: rfCari_(id)['STATUS BAYAR'] };
}

// ---------- pemicu tiap jam (dipasang saat DOKU diaktifkan) ----------
function pemicuGatewayDoku() {
  try { gwRekonsiliasi_(); } catch (e) { try { pmlCatatGalat_('pemicu', 'pemicuGatewayDoku', String(e && e.message || e), e && e.stack, '', ''); } catch (e2) {} }
  try { salSesudah_(); } catch (eSal) {}   // v1.200.0
  if (typeof bljPastikanPemicu_ === 'function') bljPastikanPemicu_();   // v1.92.x (Belajar.gs)
}
function gwPastikanPemicu_() {
  var ada = ScriptApp.getProjectTriggers().some(function(t) { return t.getHandlerFunction() === 'pemicuGatewayDoku'; });
  if (!ada) ScriptApp.newTrigger('pemicuGatewayDoku').timeBased().everyHours(1).create();
}

// ============================================================================
// KATALOG METODE BAYAR & BIAYA ADMIN DITANGGUNG PEMBAYAR (v1.49.0)
// Baris pengaturan "KODE | Nama | persen | biaya tetap". Kode = payment_method_types DOKU Checkout.
// Paylater/cicilan (Akulaku, Kredivo, Indodana, Atome, ...) selalu disaring walau tertulis di pengaturan.
// Total = pokok + biaya admin. Untuk biaya persen, total dinaikkan (gross-up) agar lembaga menerima utuh:
//   total = ceil((pokok + tetap) / (1 - persen/100)).
// ============================================================================
var GWM = {
  BAWAAN: [
    'VIRTUAL_ACCOUNT_BCA | VA BCA | 0 | 4000',
    'VIRTUAL_ACCOUNT_BANK_MANDIRI | VA Mandiri | 0 | 4000',
    'VIRTUAL_ACCOUNT_BRI | VA BRI | 0 | 4000',
    'VIRTUAL_ACCOUNT_BNI | VA BNI | 0 | 4000',
    'VIRTUAL_ACCOUNT_BANK_BJB | VA Bank BJB | 0 | 4000',
    'VIRTUAL_ACCOUNT_BANK_SYARIAH_MANDIRI | VA BSI | 0 | 4000',
    'VIRTUAL_ACCOUNT_BANK_PERMATA | VA Permata | 0 | 4000',
    'VIRTUAL_ACCOUNT_BANK_CIMB | VA CIMB Niaga | 0 | 4000',
    'VIRTUAL_ACCOUNT_BANK_DANAMON | VA Danamon | 0 | 4000',
    'VIRTUAL_ACCOUNT_BTN | VA BTN | 0 | 4000',
    'VIRTUAL_ACCOUNT_BNC | VA Bank Neo Commerce | 0 | 4000',
    'VIRTUAL_ACCOUNT_DOKU | VA DOKU (ATM Bersama/Prima/Alto) | 0 | 4000',
    'QRIS | QRIS (semua e-wallet & m-banking) | 0.7 | 0',
    'EMONEY_SHOPEEPAY | ShopeePay | 2 | 0',
    'EMONEY_OVO | OVO | 1.5 | 0',
    'EMONEY_DANA | DANA | 1.5 | 0',
    'ONLINE_TO_OFFLINE_ALFA | Alfamart / Alfamidi | 0 | 5000',
    'ONLINE_TO_OFFLINE_INDOMARET | Indomaret | 0 | 5000'
  ].join('\n'),
  // v1.89.0: kode = enabled_payments Midtrans Snap (huruf kecil saat dikirim). Tarif umum Midtrans; sesuaikan dengan kontrak.
  BAWAAN_MT: [
    'BCA_VA | VA BCA | 0 | 4000',
    'BNI_VA | VA BNI | 0 | 4000',
    'BRI_VA | VA BRI | 0 | 4000',
    'ECHANNEL | VA Mandiri (Mandiri Bill) | 0 | 4000',
    'PERMATA_VA | VA Permata | 0 | 4000',
    'OTHER_VA | VA bank lain (ATM Bersama/Prima/Alto) | 0 | 4000',
    'OTHER_QRIS | QRIS (semua e-wallet & m-banking) | 0.7 | 0',
    'GOPAY | GoPay | 2 | 0',
    'SHOPEEPAY | ShopeePay | 2 | 0',
    'INDOMARET | Indomaret | 0 | 5000',
    'ALFAMART | Alfamart | 0 | 5000'
  ].join('\n'),
  LARANG: /PEER_TO_PEER|AKULAKU|KREDIVO|INDODANA|ATOME|PAYLATER|CICIL|INSTALLMENT/i
};
function gwMetode_(g) {
  g = g || (rfAturan_().gateway || {});
  var mt = g.penyedia === 'midtrans';   // v1.89.0: katalog sesuai penyedia (tanpa pilihan = katalog DOKU, seperti sebelumnya)
  var teks = (mt ? String(g.metodeBayarMidtrans || '').trim() || GWM.BAWAAN_MT : String(g.metodeBayar || '').trim() || GWM.BAWAAN), out = [], ada = {};
  teks.split(/\r?\n/).forEach(function(b) {
    var p = b.split('|').map(function(s) { return s.trim(); });
    var kode = String(p[0] || '').toUpperCase().replace(/[^A-Z0-9_]/g, '');
    if (!kode || ada[kode] || GWM.LARANG.test(kode)) return;
    ada[kode] = true;
    out.push({ kode: kode, nama: p[1] || kode, persen: Math.max(0, Number(String(p[2] || '0').replace(',', '.')) || 0),
      tetap: Math.max(0, Math.round(Number(String(p[3] || '0').replace(/[^\d]/g, '')) || 0)),
      grup: /^VIRTUAL_ACCOUNT|_VA$|^ECHANNEL$/.test(kode) ? 'Virtual Account' : /^QRIS|^EMONEY|_QRIS$|^GOPAY$|^SHOPEEPAY$/.test(kode) ? 'QRIS & e-wallet'
        : /^ONLINE_TO_OFFLINE|^INDOMARET$|^ALFAMART$/.test(kode) ? 'Gerai retail' : 'Lainnya' });
  });
  return out;
}
function gwMetodeCari_(kode, g) {
  var k = String(kode || '').toUpperCase();
  if (!k) return null;
  return gwMetode_(g).filter(function(m) { return m.kode === k; })[0] || null;
}
function gwHitungTotal_(pokok, m) {
  pokok = Math.round(Number(pokok) || 0);
  var p = (Number(m.persen) || 0) / 100, t = Math.round(Number(m.tetap) || 0);
  var total = p > 0 && p < 0.5 ? Math.ceil((pokok + t) / (1 - p)) : pokok + t;
  return { pokok: pokok, biaya: total - pokok, total: total };
}
// Biaya admin yang dibayar pembayar dicatat sebagai pemasukan tersendiri (ADP), terpisah dari tagihannya.
function gwCatatAdminBayar_(x, jumlah, kanal, sumber) {
  if (!(jumlah > 0)) return '';
  rfKategori_('ADP', 'Biaya Admin dari Pembayar', 'Pemasukan');
  var nmG = gwNamaOrder_(x);
  return rfTrx_(kalGabung_(gwBarisDasar_(absHariIni_(), sumber || 'Swadaya', nmG), {
    'JENIS': 'Pemasukan', 'KATEGORI KEUANGAN': 'ADP', 'WARGA BELAJAR': x['ID WB'] || '', 'PIHAK TERKAIT': x['NAMA'], 'JUMLAH': Math.round(jumlah),
    'URAIAN': ('Biaya admin pembayaran online ' + (kanal || x['METODE'] || '') + ' dibayar ' + (x['NAMA'] || '') + ' (invoice ' + x['INVOICE'] + ')').slice(0, 300),
    'CATATAN KEPUTUSAN': 'Dibebankan ke pembayar; menutup biaya layanan ' + nmG + ' (ADM) dengan invoice yang sama'
  }));
}

// ============================================================================
// TES KONEKSI PAYMENT GATEWAY (v1.50.1) - Admin, tanpa membuat order/pembayaran.
// DOKU: cek status invoice fiktif bertanda tangan -> 404 "tidak ditemukan" = kunci & mode benar; 401/signature = salah.
// Midtrans: GET /v2/{order fiktif}/status dengan Server Key -> status_code 404 = kunci benar; 401 = salah.
// d (opsional) = isian form yang belum disimpan: {penyedia, produksi, dokuClientId, dokuSecretKey, serverKey};
// nilai bertanda •••• memakai yang tersimpan.
// ============================================================================
function waAdminRefGatewayTes(token, d) {
  var p = wajibAdmin_(token);
  d = d || {};
  var g = rfAturan_().gateway || {}, pilih = function(baru, lama) { var s = String(baru === undefined || baru === null ? '' : baru).trim(); return s && s.indexOf('••••') !== 0 ? s : (lama || ''); };
  var penyedia = String(d.penyedia || g.penyedia || 'midtrans').toLowerCase() === 'doku' ? 'doku' : 'midtrans';
  var produksi = d.produksi !== undefined ? d.produksi === true : !!g.produksi;
  var mode = produksi ? 'produksi' : 'sandbox', inv = 'TES-KONEKSI-' + absId_().toUpperCase(), h;
  try {
    if (penyedia === 'doku') {
      var dk = { clientId: pilih(d.dokuClientId, g.dokuClientId), secret: pilih(d.dokuSecretKey, g.dokuSecretKey), produksi: produksi };
      if (!dk.clientId || !dk.secret) return { ok: false, penyedia: 'DOKU', mode: mode, pesan: 'Client ID dan Secret Key DOKU belum diisi.' };
      var r = gwPanggil_(dk, 'get', '/orders/v1/status/' + inv, null), teks = String(r.teks || ''), low = teks.toLowerCase();
      var gagalKunci = r.kode === 401 || r.kode === 403 || /signature|client[ -]?id|unauthori|invalid key/.test(low);
      h = gagalKunci
        ? { ok: false, pesan: 'Kunci ditolak DOKU (HTTP ' + r.kode + '). Periksa Client ID / Secret Key dan pastikan saklar Mode produksi sesuai jenis kunci (' + mode + ').' }
        : (r.kode === 404 || r.kode === 200 || r.kode === 400)
          ? { ok: true, pesan: 'Terhubung ke DOKU ' + mode + '. Client ID dan Secret Key diterima.' }
          : { ok: false, pesan: 'Jawaban DOKU tidak terduga (HTTP ' + r.kode + ').' };
      h.detail = 'HTTP ' + r.kode + ' ' + teks.replace(/\s+/g, ' ').slice(0, 200);
      h.penyedia = 'DOKU';
    } else {
      var sk = pilih(d.serverKey, g.serverKey);
      if (!sk) return { ok: false, penyedia: 'Midtrans', mode: mode, pesan: 'Server Key Midtrans belum diisi.' };
      var res = UrlFetchApp.fetch(rfMidtransBase_({ produksi: produksi }) + '/v2/' + inv + '/status', {
        method: 'get', muteHttpExceptions: true, headers: { Authorization: 'Basic ' + Utilities.base64Encode(sk + ':'), Accept: 'application/json' } });
      var j = rfJson_(res.getContentText(), {}), sc = String(j.status_code || res.getResponseCode());
      h = sc === '401' || res.getResponseCode() === 401
        ? { ok: false, pesan: 'Server Key ditolak Midtrans. Periksa kunci dan saklar Mode produksi (' + mode + ').' }
        : sc === '404' || sc === '200'
          ? { ok: true, pesan: 'Terhubung ke Midtrans ' + mode + '. Server Key diterima.' }
          : { ok: false, pesan: 'Jawaban Midtrans tidak terduga (' + sc + ': ' + String(j.status_message || '').slice(0, 120) + ').' };
      h.detail = 'HTTP ' + res.getResponseCode() + ' · ' + sc + ' ' + String(j.status_message || '').slice(0, 150);
      h.penyedia = 'Midtrans';
    }
  } catch (e) {
    h = { ok: false, penyedia: penyedia === 'doku' ? 'DOKU' : 'Midtrans', pesan: 'Tidak dapat menghubungi server gateway: ' + String((e && e.message) || e).slice(0, 150) };
  }
  h.mode = mode;
  h.webhook = '';
  try { h.webhook = ScriptApp.getService().getUrl(); } catch (eU) {}
  try { catat_(p.peran, '', p.nama, 'Tes koneksi gateway', h.penyedia + ' ' + mode + ': ' + (h.ok ? 'OK' : h.pesan), h.ok ? 'OK' : 'GAGAL'); } catch (eL) {}
  return h;
}

// ============================================================================
// MIDTRANS SNAP (v1.89.0) - pembayaran online pendaftaran, tagihan WB, dan VA custom lewat Midtrans.
// - Order: POST /snap/v1/transactions (Basic auth Server Key) -> redirect_url = halaman bayar Midtrans.
// - Notifikasi (Payment Notification URL = alamat /exec): tanda tangan SHA-512 diperiksa di refWebhook_, lalu status
//   SELALU dikonfirmasi ke Midtrans (GET /v2/{order_id}/status) sebelum dicatat lunas.
// - Order yang masih menunggu juga diperiksa tiap jam (pemicuGatewayDoku) dan saat daftar order dibuka.
// ============================================================================
function gwMtBase_(d, snap) {
  if (snap) return d.produksi ? 'https://app.midtrans.com' : 'https://app.sandbox.midtrans.com';
  return d.produksi ? 'https://api.midtrans.com' : 'https://api.sandbox.midtrans.com';
}
function gwMtPanggil_(d, metode, url, isi) {
  var opsi = { method: metode, muteHttpExceptions: true,
    headers: { Authorization: 'Basic ' + Utilities.base64Encode(d.serverKey + ':'), Accept: 'application/json' } };
  if (isi) { opsi.contentType = 'application/json'; opsi.payload = JSON.stringify(isi); }
  var res = UrlFetchApp.fetch(url, opsi), j = {};
  try { j = JSON.parse(res.getContentText() || '{}'); } catch (e) {}
  return { kode: res.getResponseCode(), json: j || {}, teks: String(res.getContentText() || '').slice(0, 300) };
}
// Membuat transaksi Snap; hasil = URL halaman bayar. h: {pokok, biaya, total}; m: metode katalog; o: data order.
function gwMtBuat_(d, invoice, h, m, o) {
  var items = [{ id: 'POKOK', price: h.pokok, quantity: 1, name: String(o.uraian || o.jenis || 'Pembayaran').slice(0, 50) }];
  if (h.biaya > 0) items.push({ id: 'ADMIN', price: h.biaya, quantity: 1, name: ('Biaya admin ' + m.nama).slice(0, 50) });
  var isi = {
    transaction_details: { order_id: invoice, gross_amount: h.total },
    item_details: items,
    customer_details: { first_name: String(o.nama || 'Peserta').slice(0, 50) },
    enabled_payments: [String(m.kode).toLowerCase()],
    expiry: { unit: 'minute', duration: d.masa }
  };
  if (o.email && /@/.test(o.email)) isi.customer_details.email = String(o.email).slice(0, 100);
  if (o.hp) isi.customer_details.phone = String(o.hp).replace(/[^\d]/g, '').slice(0, 16);
  var r = gwMtPanggil_(d, 'post', gwMtBase_(d, true) + '/snap/v1/transactions', isi);
  if (r.kode >= 300 || !r.json.redirect_url) {
    try { catat_('Sistem', '', o.oleh || 'Sistem', 'Midtrans order GAGAL', invoice + ' HTTP ' + r.kode + ' ' + r.teks, 'GAGAL'); } catch (e) {}
    var pesan = '';
    try { pesan = [].concat(r.json.error_messages || r.json.status_message || []).join(' ').slice(0, 160); } catch (eM) {}
    void pesan;   // v1.89.2: rincian (termasuk pesan penyedia) tercatat di Log Aktivitas
    throw new Error('Gagal membuat pembayaran online (HTTP ' + r.kode + '). Coba lagi beberapa saat atau pilih metode lain; bila tetap gagal, hubungi admin (rincian di Log Aktivitas).');
  }
  return r.json.redirect_url;
}
// Kode kanal dari jawaban status Midtrans, disamakan dengan kode katalog (untuk biaya layanan).
function gwMtKanal_(j) {
  var t = String(j.payment_type || '').toLowerCase();
  if (t === 'bank_transfer') {
    if (j.permata_va_number) return 'PERMATA_VA';
    var va = (j.va_numbers || [])[0];
    return va && va.bank ? String(va.bank).toUpperCase() + '_VA' : 'OTHER_VA';
  }
  if (t === 'echannel') return 'ECHANNEL';
  if (t === 'qris') return 'OTHER_QRIS';
  if (t === 'cstore') return String(j.store || 'CSTORE').toUpperCase();
  return t.toUpperCase();
}
// Periksa status order Midtrans dan selesaikan bila lunas. Mode (sandbox/produksi) mengikuti order itu.
function gwMtPeriksa_(x) {
  var inv = x['INVOICE'], d = gwMidtrans_(!/sandbox/i.test(String(x['PENYEDIA'] || '')));
  if (!d.serverKey) return { status: x['STATUS'] };
  var r = gwMtPanggil_(d, 'get', gwMtBase_(d, false) + '/v2/' + encodeURIComponent(inv) + '/status', null);
  var j = r.json || {}, sc = String(j.status_code || r.kode), st = String(j.transaction_status || '').toLowerCase();
  var lunas = st === 'settlement' || (st === 'capture' && String(j.fraud_status || 'accept').toLowerCase() === 'accept');
  var ket = 'Cek status Midtrans ' + rfWaktu_() + ': HTTP ' + r.kode + ', kode ' + sc + (st ? ', status ' + st : '') + (lunas ? '' : ' ' + String(j.status_message || '').slice(0, 160));
  if (!lunas) { try { gwUbah_(x._baris, { 'CATATAN': ket }); } catch (eK) {} }
  if (lunas && String(j.order_id || inv) === String(inv)) {
    var bayar = Math.round(Number(j.gross_amount) || Number(x['JUMLAH']) || 0);
    return gwSelesai_(x, bayar, gwMtKanal_(j));
  }
  if (st === 'expire') { gwUbah_(x._baris, { 'STATUS': 'Kedaluwarsa', 'CATATAN': 'Status Midtrans expire' }); return { status: 'Kedaluwarsa' }; }
  if (st === 'cancel' || st === 'deny' || st === 'failure') { gwUbah_(x._baris, { 'STATUS': 'Gagal', 'CATATAN': 'Status Midtrans ' + st }); return { status: 'Gagal' }; }
  if (r.kode >= 300 && r.kode !== 404 && sc !== '404') return { status: x['STATUS'], galat: ket };
  // belum ada transaksi (pembeli belum memilih bayar) atau pending: kedaluwarsa bila sudah jauh lewat batas
  if (st !== 'pending' && x['KADALUARSA'] && new Date(String(x['KADALUARSA']).replace(' ', 'T') + ':00+07:00').getTime() < Date.now() - 6 * 3600000) {
    gwUbah_(x._baris, { 'STATUS': 'Kedaluwarsa' });
    return { status: 'Kedaluwarsa' };
  }
  return { status: 'Menunggu', galat: ket };
}
// Notifikasi Midtrans untuk order di GATEWAY ORDER (tanda tangan sudah diperiksa di refWebhook_).
// Notifikasi bisa tiba sebelum status settlement terbaca: cek ulang sampai 3 kali dengan jeda.
function gwMtNotif_(body) {
  var inv = String((body || {}).order_id || '');
  if (!inv || !gwCari_(inv)) return { ok: false };
  var h = gwPeriksa_(inv), st = String((body || {}).transaction_status || '').toLowerCase();
  var sukses = st === 'settlement' || st === 'capture';
  for (var i = 0; i < 3 && sukses && h.status === 'Menunggu'; i++) {
    Utilities.sleep(3000 + i * 2000);
    h = gwPeriksa_(inv);
  }
  return h;
}

// ============================================================================
// MIDTRANS CORE API (v1.90.0) - info bayar (nomor VA, kode bayar, QRIS, tombol e-wallet) dikirim ke aplikasi dan
// ditampilkan sebagai popup, tanpa halaman web. Status, notifikasi, rekonsiliasi, dan pencatatan sama dengan Snap.
// Info disimpan di kolom INFO BAYAR (JSON) agar popup bisa dibuka ulang.
// ============================================================================
function gwMtBisaPopup_(kode) {
  return /^(BCA|BNI|BRI|CIMB|PERMATA|OTHER)_VA$|^ECHANNEL$|^OTHER_QRIS$|^GOPAY$|^SHOPEEPAY$|^INDOMARET$|^ALFAMART$/.test(String(kode || ''));
}
// Isi permintaan /v2/charge per metode katalog.
function gwMtIsiCharge_(kode, uraian) {
  var k = String(kode || '');
  var mva = /^(BCA|BNI|BRI|CIMB)_VA$/.exec(k);
  if (mva) return { payment_type: 'bank_transfer', bank_transfer: { bank: mva[1].toLowerCase() } };
  if (k === 'PERMATA_VA') return { payment_type: 'bank_transfer', bank_transfer: { bank: 'permata' } };
  if (k === 'OTHER_VA') return { payment_type: 'bank_transfer', bank_transfer: { bank: 'bni' } };   // dibayar dari bank lain lewat ATM Bersama/Prima/Alto
  if (k === 'ECHANNEL') return { payment_type: 'echannel', echannel: { bill_info1: 'Pembayaran', bill_info2: String(uraian || 'Tagihan').slice(0, 18) } };
  if (k === 'OTHER_QRIS') return { payment_type: 'qris', qris: { acquirer: 'gopay' } };
  if (k === 'GOPAY') return { payment_type: 'gopay', gopay: { enable_callback: false } };
  if (k === 'SHOPEEPAY') return { payment_type: 'shopeepay', shopeepay: {} };
  if (k === 'INDOMARET' || k === 'ALFAMART') return { payment_type: 'cstore', cstore: { store: k.toLowerCase(), message: String(uraian || 'Pembayaran').slice(0, 20) } };
  return null;
}
// Info bayar dari jawaban /v2/charge (bentuk yang dipakai popup aplikasi).
function gwMtInfo_(kode, j, m, h) {
  var aksi = {};
  (j.actions || []).forEach(function(a) { if (a && a.name) aksi[a.name] = a.url; });
  var dasar = { metode: m.nama, kode: kode, total: h.total, pokok: h.pokok, biaya: h.biaya, kadaluarsa: String(j.expiry_time || '') };
  var t = String(j.payment_type || '');
  if (t === 'bank_transfer') {
    var va = (j.va_numbers || [])[0] || {}, bank = j.permata_va_number ? 'permata' : String(va.bank || '');
    dasar.jenis = 'va'; dasar.bank = bank.toUpperCase(); dasar.nomor = String(j.permata_va_number || va.va_number || '');
    dasar.antarBank = kode === 'OTHER_VA';
  } else if (t === 'echannel') {
    dasar.jenis = 'mandiri'; dasar.kodePerusahaan = String(j.biller_code || ''); dasar.kodeBayar = String(j.bill_key || '');
  } else if (t === 'qris') {
    dasar.jenis = 'qris'; dasar.qr = String(j.qr_string || ''); dasar.qrUrl = String(aksi['generate-qr-code'] || '');
  } else if (t === 'gopay' || t === 'shopeepay') {
    dasar.jenis = 'ewallet'; dasar.aplikasi = t === 'gopay' ? 'GoPay' : 'ShopeePay';
    dasar.tautan = String(aksi['deeplink-redirect'] || ''); dasar.qrUrl = String(aksi['generate-qr-code'] || ''); dasar.qr = String(j.qr_string || '');
  } else if (t === 'cstore') {
    dasar.jenis = 'gerai'; dasar.gerai = String(j.store || '').toLowerCase() === 'alfamart' ? 'Alfamart' : 'Indomaret'; dasar.kodeBayar = String(j.payment_code || '');
  }
  return dasar;
}
function gwMtCharge_(d, invoice, h, m, o) {
  var isi = gwMtIsiCharge_(m.kode, o.uraian);
  if (!isi) throw new Error('Metode ini belum bisa dipakai. Pilih metode lain.');
  var items = [{ id: 'POKOK', price: h.pokok, quantity: 1, name: String(o.uraian || o.jenis || 'Pembayaran').slice(0, 50) }];
  if (h.biaya > 0) items.push({ id: 'ADMIN', price: h.biaya, quantity: 1, name: ('Biaya admin ' + m.nama).slice(0, 50) });
  isi.transaction_details = { order_id: invoice, gross_amount: h.total };
  isi.item_details = items;
  isi.customer_details = { first_name: String(o.nama || 'Peserta').slice(0, 50) };
  if (o.email && /@/.test(o.email)) isi.customer_details.email = String(o.email).slice(0, 100);
  if (o.hp) isi.customer_details.phone = String(o.hp).replace(/[^\d]/g, '').slice(0, 16);
  isi.custom_expiry = { expiry_duration: d.masa, unit: 'minute' };
  var r = gwMtPanggil_(d, 'post', gwMtBase_(d, false) + '/v2/charge', isi);
  var sc = String(r.json.status_code || '');
  if (r.kode >= 300 || !/^20[01]$/.test(sc)) {
    try { catat_('Sistem', '', o.oleh || 'Sistem', 'Midtrans charge GAGAL', invoice + ' ' + m.kode + ' HTTP ' + r.kode + ' ' + r.teks, 'GAGAL'); } catch (e) {}
    throw new Error('Gagal membuat pembayaran online (HTTP ' + r.kode + (sc ? ', kode ' + sc : '') + '). Coba lagi beberapa saat atau pilih metode lain; bila tetap gagal, hubungi admin (rincian di Log Aktivitas).');
  }
  var info = gwMtInfo_(m.kode, r.json, m, h);
  // konteks pembayaran (tampil di popup, gambar instruksi, pesan WA; juga saat popup dibuka ulang)
  info.judul = String(o.judul || o.uraian || '').slice(0, 120); info.nama = String(o.nama || '').slice(0, 80); info.jenisOrder = String(o.jenis || '');
  info.uraian = String(o.uraian || '').slice(0, 160);
  if (!info.jenis || (info.jenis === 'va' && !info.nomor) || (info.jenis === 'qris' && !info.qr && !info.qrUrl)) {
    try { catat_('Sistem', '', o.oleh || 'Sistem', 'Midtrans charge tanpa info bayar', invoice + ' ' + m.kode + ' ' + r.teks, 'GAGAL'); } catch (e2) {}
    throw new Error('Info pembayaran belum tersedia. Coba lagi atau pilih metode lain.');
  }
  return info;
}
