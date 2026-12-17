// ============================================================================
// TAGIHAN SAYA - KEUANGAN DI AKUN SISWA (v1.49.0)
// - Siswa melihat tagihan aktifnya (sisa, jatuh tempo, status), riwayat pembayaran, dan pengajuan transfer.
// - Bayar online (DOKU): pilih metode dulu -> total = sisa tagihan + biaya admin metode itu (tetap, tidak bisa diubah)
//   -> halaman DOKU dibuka di dalam aplikasi. Lunas tercatat otomatis.
// - Transfer manual: hanya ke rekening lembaga di Pengaturan Referral; siswa mengunggah bukti -> Bendahara/Admin
//   memverifikasi -> pemasukan tercatat (boleh mencicil, tanpa biaya admin).
// - Sasaran tagihan "Siswa" (siswa tertentu): NILAI SASARAN berisi daftar ID WB dipisah koma.
// ============================================================================
var KS = {
  TAB_TF: 'TAGIHAN TRANSFER',
  HDR_TF: ['ID', 'WAKTU', 'TAGIHAN', 'ID WB', 'NAMA', 'JUMLAH', 'REKENING TUJUAN', 'BUKTI', 'CATATAN SISWA', 'STATUS', 'DIPROSES OLEH', 'DIPROSES PADA', 'CATATAN', 'ID TRANSAKSI']
};
if (typeof API_FLUTTER !== 'undefined' && API_FLUTTER && API_FLUTTER.TAMBAHAN) {
  ['waSiswaTagihan', 'waSiswaBayarOnline', 'waSiswaCekBayar', 'waSiswaBayarTransfer'].forEach(function(f) { API_FLUTTER.TAMBAHAN[f] = true; });
}

// Akun siswa (nama + rombel) -> warga belajar di Data Induk (sama seperti Kartu Pencapaian Studi).
function ksWb_(s) {
  var nn = normNama_(s.nama), peta = nilPetaBm_(), simR = '', wb = null;
  Object.keys(peta.rombel).forEach(function(r) { if (peta.rombel[r][s.idRombel]) simR = r; });
  if (simR) {
    var nisn = '';
    (nilSiswaBm_()[String(s.idRombel)] || []).forEach(function(x) { if (normNama_(x.nama) === nn) nisn = x.nisn; });
    wb = nilCocokWb_(absWbRombel_(simR), nisn, s.nama);
  }
  if (!wb) throw new Error('Data Anda belum terhubung dengan Data Induk sekolah, jadi tagihan belum bisa ditampilkan. Hubungi admin.');
  var w = keuWbSemua_().filter(function(x) { return x.id === wb.id; })[0];
  if (!w) throw new Error('Data warga belajar tidak ditemukan.');
  return w;
}

// ---------- tab pengajuan transfer ----------
function ksTfBaca_() {
  var t = absBaca_(KS.TAB_TF, KS.HDR_TF), out = [];
  for (var i = 1; i < t.v.length; i++) {
    var g = function(n) { return absNilai_(t, t.v[i], n); };
    var id = sTeks_(g('ID')).trim();
    if (!id) continue;
    out.push({ baris: i + 1, id: id, waktu: sTeks_(g('WAKTU')), idTagihan: sTeks_(g('TAGIHAN')).trim(), idWb: sTeks_(g('ID WB')).trim(), nama: sTeks_(g('NAMA')),
      jumlah: keuAngka_(g('JUMLAH')), rekening: sTeks_(g('REKENING TUJUAN')), bukti: sTeks_(g('BUKTI')).trim(), catatanSiswa: sTeks_(g('CATATAN SISWA')),
      status: sTeks_(g('STATUS')).trim() || 'Menunggu', oleh: sTeks_(g('DIPROSES OLEH')), pada: sTeks_(g('DIPROSES PADA')), catatan: sTeks_(g('CATATAN')),
      idTransaksi: sTeks_(g('ID TRANSAKSI')) });
  }
  return { t: t, data: out };
}
function ksTfUbah_(t, baris, isi) {
  Object.keys(isi).forEach(function(k) { var c = absCol_(t, k); if (c >= 0) t.sh.getRange(baris, c + 1).setValue(isi[k]); });
}

// ---------- siswa ----------
function waSiswaTagihan(token) {
  var s = siswaDariSesi_(token), w = ksWb_(s);
  try { aqrTagihan_(true); } catch (eQ) {}   // v1.67.0: tagihan aktivasi QR dibuat saat pertama dibutuhkan
  var c = ksKonteks_(gwPopupBoleh_());
  c.skd = function(w2) { try { return skdStatusUntuk_(w2.id, '', ''); } catch (eS) { return null; } };   // v1.99.1
  var o = ksSayaInti_(w, c);
  o.online = c.online; o.metode = c.metode; o.rekening = c.rekening; o.lembaga = c.lembaga;
  return o;
}
// v1.105.0 (K2): data bersama Tagihan Saya, dibaca sekali - dipakai waSiswaTagihan (satu siswa) dan salinan Supabase (semua siswa).
function ksKonteks_(popup) {
  var tags = keuTagSemua_().data, namaTag = {};
  tags.forEach(function(t) { namaTag[t.id] = t.nama; });
  var at = rfAturan_(), d = gwAktif_();   // v1.89.0: DOKU atau Midtrans
  return { pb: keuBayarPeta_(), kat: keuKatPeta_(), tf: ksTfBaca_().data, tags: tags, namaTag: namaTag, trx: keuSemua_(), gw: gwBaca_(), popup: popup,
    online: d.aktif, metode: d.aktif ? gwMetode_(d.g) : [], rekening: at.rekening || [], lembaga: nilLembaga_().nama };
}
// Isi Tagihan Saya untuk satu warga belajar (tanpa online/metode/rekening/lembaga yang sama untuk semua).
function ksSayaInti_(w, c) {
  var pb = c.pb, kat = c.kat, namaTag = c.namaTag;
  var tf = c.tf.filter(function(x) { return x.idWb === w.id; });
  var menungguTf = {};
  tf.forEach(function(x) { if (x.status === 'Menunggu') menungguTf[x.idTagihan] = (menungguTf[x.idTagihan] || 0) + x.jumlah; });
  var tagihan = c.tags.filter(function(t) { return t.aktif && keuKena_(t, w); }).map(function(t) {
    var r = keuRinci_(t, [w], pb)[0];
    return { id: t.id, nama: t.nama, kategori: kat[t.kategori] ? kat[t.kategori].nama : t.kategori, jumlah: t.jumlah, jatuhTempo: t.jatuhTempo, keterangan: t.keterangan,
      dibayar: r.dibayar, keringanan: r.keringanan, sisa: r.sisa, status: r.status, transferDiperiksa: menungguTf[t.id] || 0, terkunci: !!menungguTf[t.id] && r.sisa > 0 };
  }).sort(function(a, b) { return (a.sisa > 0 ? 0 : 1) - (b.sisa > 0 ? 0 : 1) || String(a.jatuhTempo || '9').localeCompare(String(b.jatuhTempo || '9')); });
  // v1.102.0: termasuk pembayaran tanpa tagihan yang dicatat petugas atas nama siswa (kwitansi tetap muncul)
  var riwayat = c.trx.filter(function(x) { return x.idWb === w.id && x.jenis === 'Pemasukan' && keuSah_(x); }).map(function(x) {
    return { id: x.id, tanggal: x.tanggal, tagihan: namaTag[x.idTagihan] || (x.kategori === 'ADP' ? 'Biaya admin pembayaran online' : x.uraian), jumlah: x.jumlah,
      cara: /DOKU|Midtrans/.test(x.uraian) ? 'Online' : (x.dicatatOleh === 'Gateway otomatis' ? 'Online' : 'Petugas / transfer') };
  }).sort(function(a, b) { return b.tanggal.localeCompare(a.tanggal); }).slice(0, 100);
  var popup = c.popup;   // v1.90.0: aplikasi lama hanya bisa membuka order yang punya halaman (URL)
  var pending = c.gw.filter(function(o) { return o['JENIS'] === 'Tagihan' && o['ID WB'] === w.id && o['STATUS'] === 'Menunggu' && (popup || o['URL']); }).map(function(o) {
    return { invoice: o['INVOICE'], idTagihan: o['REF'], total: Number(o['JUMLAH']) || 0, metode: o['METODE'], url: o['URL'], kadaluarsa: o['KADALUARSA'], info: popup ? gwInfo_(o) : null };
  });
  return {
    suratDiterima: c.skd(w),
    wb: { id: w.id, nama: w.nama, rombel: w.namaRombel }, tagihan: tagihan, riwayat: riwayat, pending: pending,
    transfer: tf.slice(-20).reverse().map(function(x) { return { id: x.id, waktu: x.waktu, idTagihan: x.idTagihan, tagihan: namaTag[x.idTagihan] || x.idTagihan, jumlah: x.jumlah, status: x.status, catatan: x.catatan }; })
  };
}
// v1.124.0: satu tagihan hanya boleh punya satu bukti transfer yang menunggu pemeriksaan (berlaku untuk semua tagihan).
// Selama ada yang Menunggu, tagihan terkunci (tidak bisa dibayar transfer/online lagi) sampai bendahara memutuskan.
KS.PESAN_TUNGGU = 'Pembayaran untuk tagihan ini sudah dikonfirmasi dan sedang menunggu pemeriksaan bendahara. Tagihan dapat dibuka lagi setelah pemeriksaan selesai.';
function ksTfMenunggu_(idWb, idTagihan, tfData) {
  return (tfData || ksTfBaca_().data).filter(function(x) { return x.status === 'Menunggu' && x.idWb === String(idWb) && (!idTagihan || x.idTagihan === String(idTagihan)); });
}
function ksTagWb_(token, idTagihan) {
  var s = siswaDariSesi_(token), w = ksWb_(s), tag = keuTagCari_(idTagihan);
  if (!tag.aktif || !keuKena_(tag, w)) throw new Error('Tagihan ini tidak untuk Anda.');
  var row = keuRinci_(tag, [w], keuBayarPeta_())[0];
  return { s: s, w: w, tag: tag, row: row };
}
// Bayar online: total = sisa tagihan + biaya admin metode (tidak bisa diubah).
function waSiswaBayarOnline(token, idTagihan, metode) {
  var k = ksTagWb_(token, idTagihan);
  if (k.row.sisa <= 0) throw new Error('Tagihan ini sudah lunas.');
  if (ksTfMenunggu_(k.w.id, k.tag.id).length) throw new Error(KS.PESAN_TUNGGU);
  var kontak = gwHpWb_(k.w.id);
  var o = gwBuatOrder_({ jenis: 'Tagihan', ref: k.tag.id, idWb: k.w.id, nama: k.w.nama, judul: k.tag.nama, uraian: k.tag.nama + ' - ' + k.w.nama, pokok: k.row.sisa, metode: metode,
    hp: kontak.hp, email: kontak.email, oleh: k.w.nama + ' (siswa)' });
  try { catat_('Siswa', k.s.idRombel, k.w.nama, 'Bayar tagihan online', k.tag.nama + ' ' + o.jumlah + ' ' + o.invoice, 'OK'); } catch (e) {}
  return o;
}
function waSiswaCekBayar(token, invoice) {
  var s = siswaDariSesi_(token), w = ksWb_(s), x = gwCari_(invoice);
  if (!x || x['ID WB'] !== w.id) throw new Error('Pembayaran tidak ditemukan.');
  return gwPeriksa_(invoice);
}
// d: {idTagihan, jumlah, rekening, bukti (dataURL), catatan}
function waSiswaBayarTransfer(token, d) {
  d = d || {};
  var k = ksTagWb_(token, d.idTagihan);
  if (k.row.sisa <= 0) throw new Error('Tagihan ini sudah lunas.');
  var jml = Math.round(keuAngka_(d.jumlah) || k.row.sisa);
  if (!(jml > 0) || jml > k.row.sisa) throw new Error('Jumlah transfer 1 s.d. sisa tagihan (' + honRp_(k.row.sisa) + ').');
  var rek = (rfAturan_().rekening || []).map(function(r) { return [r.bank, r.nomor, 'a.n. ' + r.atasNama].join(' · '); });
  if (!rek.length) throw new Error('Rekening lembaga belum diatur. Hubungi admin atau bayar online.');
  var tujuan = rek.indexOf(String(d.rekening || '')) >= 0 ? String(d.rekening) : rek[0];
  if (!d.bukti) throw new Error('Unggah foto bukti transfer.');
  if (ksTfMenunggu_(k.w.id, k.tag.id).length) throw new Error(KS.PESAN_TUNGGU);
  var f = keuSimpanBukti_(d.bukti, 'TF-' + k.tag.id + '-' + k.w.id + '-' + Utilities.formatDate(new Date(), absTz_(), 'yyyyMMdd_HHmmss'));
  var id = 'TF-' + absId_().toUpperCase();
  // v1.124.0: kunci + periksa ulang -> dua kiriman bersamaan (ketuk dua kali / kirim ulang otomatis) tidak tercatat ganda
  var lock = LockService.getScriptLock();
  if (!lock.tryLock(20000)) throw new Error('Server sedang sibuk. Coba lagi sebentar.');
  try {
    var t = absBaca_(KS.TAB_TF, KS.HDR_TF);
    if (ksTfMenunggu_(k.w.id, k.tag.id).length) throw new Error(KS.PESAN_TUNGGU);
    t.sh.appendRow(absBaris_(t, { 'ID': id, 'WAKTU': rfWaktu_(), 'TAGIHAN': k.tag.id, 'ID WB': k.w.id, 'NAMA': k.w.nama, 'JUMLAH': jml, 'REKENING TUJUAN': tujuan,
      'BUKTI': f, 'CATATAN SISWA': String(d.catatan || '').slice(0, 200), 'STATUS': 'Menunggu' }));
    SpreadsheetApp.flush();
  } finally { lock.releaseLock(); }
  try { catat_('Siswa', k.s.idRombel, k.w.nama, 'Kirim bukti transfer tagihan', k.tag.nama + ' ' + jml + ' ' + id, 'OK'); } catch (e) {}
  npKirim_('transfer_masuk', { judul: 'Bukti transfer tagihan ' + honRp_(jml), isi: k.w.nama + ' (' + k.w.namaRombel + ') · ' + k.tag.nama + '. Periksa di Tagihan → Bukti transfer.', aksi: 'transfer', ref: id });   // v1.50.0: notifikasi
  return { sukses: true, id: id, pesan: 'Bukti transfer terkirim. Bendahara akan memeriksanya.' };
}

// ---------- petugas: verifikasi transfer ----------
function waStafTagihanTransfer(token, q) {
  var p = stafDariToken_(token), r = keuWajib_(p, 'lihat');
  q = q || {};
  var namaTag = {};
  keuTagSemua_().data.forEach(function(t) { namaTag[t.id] = t.nama; });
  var rb = {};
  keuWbSemua_().forEach(function(w) { rb[w.id] = w.namaRombel; });
  var data = ksTfBaca_().data.filter(function(x) { return q.semua || x.status === 'Menunggu'; }).reverse().slice(0, 200).map(function(x) {
    return { id: x.id, waktu: x.waktu, idTagihan: x.idTagihan, tagihan: namaTag[x.idTagihan] || x.idTagihan, idWb: x.idWb, nama: x.nama, rombel: rb[x.idWb] || '',
      jumlah: x.jumlah, rekening: x.rekening, catatanSiswa: x.catatanSiswa, status: x.status, oleh: x.oleh, pada: x.pada, catatan: x.catatan, adaBukti: !!x.bukti };
  });
  return { transfer: data, catat: r.catat, akun: kalAkun_().filter(function(a) { return a.aktif !== false; }) };
}
function waStafTagihanTransferBukti(token, id) {
  var p = stafDariToken_(token);
  keuWajib_(p, 'lihat');
  var x = ksTfBaca_().data.filter(function(y) { return y.id === String(id); })[0];
  if (!x || !x.bukti) throw new Error('Bukti tidak ditemukan.');
  var b = DriveApp.getFileById(x.bukti).getBlob();
  return { b64: Utilities.base64Encode(b.getBytes()), mime: b.getContentType() };
}
// terima: catat pemasukan tagihan (akun pilihan, bawaan Rekening Bank); tolak: alasan wajib.
function waStafTagihanTransferPutus(token, id, terima, catatan, akun) {
  var p = stafDariToken_(token);
  keuWajib_(p, 'catat');
  return keuTfPutusInti_(p, id, terima, catatan, akun, {});
}
// v1.105.0 (K3): juga dipakai antrean Supabase (o.idTrx = ID transaksi dari Supabase, o.tanpaKunci).
function keuTfPutusInti_(p, id, terima, catatan, akun, o) {
  o = o || {};
  var lock = o.tanpaKunci ? null : LockService.getScriptLock();
  if (lock) lock.waitLock(20000);
  try {
    var tf = ksTfBaca_(), x = tf.data.filter(function(y) { return y.id === String(id); })[0];
    if (!x) throw new Error('Pengajuan transfer tidak ditemukan.');
    if (x.status !== 'Menunggu') throw new Error('Pengajuan ini sudah ' + x.status + '.');
    catatan = String(catatan || '').trim().slice(0, 300);
    if (!terima) {
      if (catatan.length < 5) throw new Error('Tulis alasan penolakan (minimal 5 huruf).');
      ksTfUbah_(tf.t, x.baris, { 'STATUS': 'Ditolak', 'DIPROSES OLEH': p.nama, 'DIPROSES PADA': rfWaktu_(), 'CATATAN': catatan });
      catat_(p.peran, '-', p.nama, 'Tolak transfer tagihan', x.id + ' ' + x.nama + ': ' + catatan, 'OK');
      if (typeof rlSetelahTolak_ === 'function') rlSetelahTolak_(x.id);   // v1.93.0
      npKirim_('transfer_ditolak', { judul: 'Bukti transfer ditolak', isi: honRp_(x.jumlah) + ': ' + catatan + '. Silakan kirim ulang atau bayar online.', aksi: 'tagihan_saya', siswa: [x.idWb] });   // v1.50.0: notifikasi
      return { sukses: true };
    }
    var tag = keuTagCari_(x.idTagihan), w = keuWbSemua_().filter(function(y) { return y.id === x.idWb; })[0];
    if (!w) throw new Error('Warga belajar tidak ditemukan.');
    var row = keuRinci_(tag, [w], keuBayarPeta_())[0];
    if (x.jumlah > row.sisa) throw new Error('Jumlah transfer (' + honRp_(x.jumlah) + ') melebihi sisa tagihan saat ini (' + honRp_(row.sisa) + '). Tolak lalu minta siswa mengajukan ulang.');
    var t = keuTrxTab_(), idTrx = o.idTrx || 'TRX-' + absId_().toUpperCase();
    t.sh.appendRow(absBaris_(t, {
      'ID TRANSAKSI': idTrx, 'TANGGAL': String(x.waktu).slice(0, 10) || absHariIni_(), 'JENIS': 'Pemasukan', 'KATEGORI KEUANGAN': tag.kategori, 'WARGA BELAJAR': w.id,
      'URAIAN': ('Pembayaran ' + tag.nama + ' - ' + w.nama + ' (transfer ' + x.rekening + ', ' + x.id + ')').slice(0, 300), 'JUMLAH': x.jumlah,
      'SUMBER DANA': KEU.SUMBER_KAT[tag.kategori] || 'Swadaya', 'PIHAK TERKAIT': w.nama, 'BUKTI': x.bukti, 'STATUS': 'Disetujui', 'DIPUTUS OLEH': p.nama,
      'TANGGAL KEPUTUSAN': absWaktu_(), 'CATATAN KEPUTUSAN': ('Transfer diverifikasi. ' + catatan).trim(), 'TAHUN PELAJARAN': absSim_().tahun,
      'DICATAT OLEH': p.nama, 'DICATAT PADA': absWaktu_(), 'TAGIHAN': tag.id, 'AKUN KAS': kalAkunSah_(akun) || kalAkunBawaan_('transfer')
    }));
    ksTfUbah_(tf.t, x.baris, { 'STATUS': 'Diterima', 'DIPROSES OLEH': p.nama, 'DIPROSES PADA': rfWaktu_(), 'CATATAN': catatan, 'ID TRANSAKSI': idTrx });
    catat_(p.peran, w.idRombel, p.nama, 'Terima transfer tagihan', tag.nama + ' ' + w.nama + ' ' + x.jumlah, 'OK');
    npBayarDiterima_(w.id, tag.nama, x.jumlah, 'transfer diverifikasi');   // v1.50.0: notifikasi
    aqrSetelahBayar_(tag.id, w.id, 'Transfer', idTrx);   // v1.67.0
    if (typeof rlSetelahBayar_ === 'function') rlSetelahBayar_(tag.id, w.id);   // v1.93.0: pendaftaran lewat link referral
    return { sukses: true, idTransaksi: idTrx };
  } finally { try { SpreadsheetApp.flush(); } catch (eF) {} if (lock) lock.releaseLock(); }
}
function ksJumlahTfMenunggu_() {
  try { return ksTfBaca_().data.filter(function(x) { return x.status === 'Menunggu'; }).length; } catch (e) { return 0; }
}

// v1.125.0: cetak rekap tagihan satu siswa (semua tagihan: jumlah, keringanan, terbayar, sisa + riwayat pembayaran). Untuk staf keuangan.
function waStafTagihanSiswaCetak(token, idWb) {
  var p = stafDariToken_(token);
  keuWajib_(p, 'lihat');
  var w = keuWbSemua_().filter(function(x) { return x.id === String(idWb); })[0];
  if (!w) throw new Error('Warga belajar tidak ditemukan.');
  var c = ksKonteks_(false); c.skd = function() { return null; };
  var o = ksSayaInti_(w, c), e = kluE_, k = { kop: kwKop_() };
  var rp = function(n) { return 'Rp' + String(Math.round(n || 0)).replace(/\B(?=(\d{3})+(?!\d))/g, '.'); };
  var tot = { j: 0, k: 0, d: 0, s: 0 };
  var baris = o.tagihan.map(function(t, i) {
    tot.j += t.jumlah || 0; tot.k += t.keringanan || 0; tot.d += t.dibayar || 0; tot.s += t.sisa || 0;
    return '<tr><td class="c">' + (i + 1) + '</td><td>' + e(t.nama) + '<br><span style="font-size:8pt;color:#555">' + e(t.kategori || '') + (t.jatuhTempo ? ' · jatuh tempo ' + e(t.jatuhTempo) : '') + '</span></td>' +
      '<td class="r">' + rp(t.jumlah) + '</td><td class="r">' + (t.keringanan ? rp(t.keringanan) : '-') + '</td><td class="r">' + rp(t.dibayar) + '</td><td class="r">' + rp(t.sisa) + '</td>' +
      '<td class="c">' + (t.sisa > 0 ? (t.transferDiperiksa ? 'Diperiksa' : 'Belum lunas') : 'Lunas') + '</td></tr>';
  }).join('');
  var h = '<div class="jd">REKAP TAGIHAN &amp; BIAYA MASA PENDIDIKAN</div><div class="sj">Per ' + e(absHariIni_()) + '</div>' +
    '<table class="id"><tr><td>Nama</td><td>: <b>' + e(w.nama) + '</b></td></tr><tr><td>Rombel</td><td>: ' + e(w.namaRombel || '-') + '</td></tr></table>' +
    '<table class="g"><tr><th style="width:5%">No</th><th>Tagihan</th><th style="width:13%">Jumlah</th><th style="width:12%">Keringanan</th><th style="width:13%">Terbayar</th><th style="width:13%">Sisa</th><th style="width:11%">Status</th></tr>' +
    (baris || '<tr><td colspan="7" class="c">Tidak ada tagihan.</td></tr>') +
    '<tr><th colspan="2" class="r">Total</th><th class="r">' + rp(tot.j) + '</th><th class="r">' + rp(tot.k) + '</th><th class="r">' + rp(tot.d) + '</th><th class="r">' + rp(tot.s) + '</th><th></th></tr></table>' +
    '<p class="p"><b>Riwayat pembayaran</b></p><table class="g"><tr><th style="width:5%">No</th><th style="width:16%">Tanggal</th><th>Untuk</th><th style="width:16%">Cara</th><th style="width:15%">Jumlah</th></tr>' +
    (o.riwayat.length ? o.riwayat.slice().reverse().map(function(x, i) {
      return '<tr><td class="c">' + (i + 1) + '</td><td class="c">' + e(String(x.tanggal).slice(0, 10)) + '</td><td>' + e(x.tagihan) + '</td><td class="c">' + e(x.cara) + '</td><td class="r">' + rp(x.jumlah) + '</td></tr>';
    }).join('') : '<tr><td colspan="5" class="c">Belum ada pembayaran.</td></tr>') + '</table>' +
    ksMasaPendidikan_(idWb, tot, rp) +
    kluTtdKs_(k, 'Bendahara', '', absHariIni_());
  return kluPdf_(kluDok_(k, [h]), 'Rekap_Tagihan_' + kluNamaBerkas_(w.nama) + '.pdf');
}

// v1.154.1: mutasi tagihan satu siswa ala rekening koran. Debit = tagihan terbit, kredit = pembayaran sah & keringanan,
// saldo = tunggakan berjalan. Hanya tagihan aktif yang mengenai siswa (sama dengan rekap & tunggakan).
// q: {idWb, dari?: 'yyyy-MM-dd', sampai?: 'yyyy-MM-dd'}. Hasil: {wb, lembaga, tagihan (ringkasan), saldoAwal, mutasi, saldoAkhir, total}
function keuMutasiKonteks_() {
  var c = { kat: keuKatPeta_(), pb: keuBayarPeta_(), tags: keuTagSemua_().data.filter(function(t) { return t.aktif; }), trx: {}, ker: {} };
  keuSemua_().forEach(function(x) {
    if (x.jenis !== 'Pemasukan' || !keuSah_(x) || !x.idTagihan || !x.idWb) return;
    (c.trx[x.idWb] = c.trx[x.idWb] || []).push(x);
  });
  var tk = absBaca_(KEU.TAB_KER, KEU.HDR_KER);
  for (var i = 1; i < tk.v.length; i++) {
    var r = tk.v[i], idW = sTeks_(absNilai_(tk, r, 'WARGA BELAJAR')).trim();
    if (!idW) continue;
    (c.ker[idW] = c.ker[idW] || []).push({ id: sTeks_(absNilai_(tk, r, 'ID')).trim(), idTagihan: sTeks_(absNilai_(tk, r, 'TAGIHAN')).trim(),
      jumlah: keuAngka_(absNilai_(tk, r, 'JUMLAH')), alasan: sTeks_(absNilai_(tk, r, 'ALASAN')).trim(), tanggal: absTgl_(absNilai_(tk, r, 'DICATAT PADA')) });
  }
  return c;
}
function keuMutasiWb_(w, c, dari, sampai) {
  var ada = {}, ev = [];
  var ringkas = c.tags.filter(function(t) { return keuKena_(t, w); }).map(function(t) {
    ada[t.id] = t;
    var r = keuRinci_(t, [w], c.pb)[0];
    ev.push({ tanggal: t.dibuatPada || t.jatuhTempo || '', urut: 0, jenis: 'Tagihan', ref: t.id, uraian: 'Tagihan terbit: ' + t.nama + (t.jatuhTempo ? ' (jatuh tempo ' + t.jatuhTempo + ')' : ''), debit: t.jumlah, kredit: 0 });
    return { id: t.id, nama: t.nama, kategori: c.kat[t.kategori] ? c.kat[t.kategori].nama : t.kategori, jatuhTempo: t.jatuhTempo, terbit: t.dibuatPada || '',
      keterangan: String(t.keterangan || '').trim(), jumlah: t.jumlah, dibayar: r.dibayar, keringanan: r.keringanan, sisa: r.sisa, status: r.status, bayar: [] };
  }).sort(function(a, b) { return String(a.terbit || a.jatuhTempo).localeCompare(String(b.terbit || b.jatuhTempo)); });
  (c.trx[w.id] || []).forEach(function(x) {
    if (!ada[x.idTagihan]) return;
    var online = /DOKU|Midtrans/.test(x.uraian) || x.dicatatOleh === 'Gateway otomatis';
    ev.push({ tanggal: x.tanggal, urut: 1, jenis: 'Bayar', ref: x.id, idTagihan: x.idTagihan, cara: online ? 'Online' : 'Petugas / transfer', uraian: 'Pembayaran ' + (online ? 'online' : 'petugas / transfer') + ': ' + ada[x.idTagihan].nama, debit: 0, kredit: x.jumlah });
  });
  (c.ker[w.id] || []).forEach(function(k) {
    if (!ada[k.idTagihan]) return;
    ev.push({ tanggal: k.tanggal, urut: 2, jenis: 'Keringanan', ref: k.id, idTagihan: k.idTagihan, cara: k.alasan, uraian: 'Keringanan: ' + ada[k.idTagihan].nama + (k.alasan ? ' (' + k.alasan + ')' : ''), debit: 0, kredit: k.jumlah });
  });
  ev.sort(function(a, b) { return String(a.tanggal).localeCompare(String(b.tanggal)) || a.urut - b.urut; });
  // v1.154.3: rincian pembayaran/keringanan per tagihan (seluruh waktu) untuk bagian "sudah terbayar" / "belum terbayar"
  var perTag = {};
  ringkas.forEach(function(t) { perTag[t.id] = t; });
  ev.forEach(function(e) {
    if (e.jenis === 'Tagihan' || !e.idTagihan || !perTag[e.idTagihan]) return;
    var t = perTag[e.idTagihan];
    t.bayar.push({ tanggal: e.tanggal, ref: e.ref, jumlah: e.kredit, jenis: e.jenis, cara: e.cara || '' });
    if (e.tanggal && (!t.terakhir || e.tanggal > t.terakhir)) t.terakhir = e.tanggal;
  });
  ringkas.forEach(function(t) { t.lunasPada = t.sisa <= 0 ? (t.terakhir || '') : ''; delete t.terakhir; });
  var saldo = 0, saldoAwal = 0, mutasi = [], tot = { debit: 0, kredit: 0 };
  ev.forEach(function(e) {
    saldo += e.debit - e.kredit;
    if (dari && e.tanggal && e.tanggal < dari) { saldoAwal = saldo; return; }
    if (sampai && e.tanggal > sampai) return;
    tot.debit += e.debit; tot.kredit += e.kredit;
    mutasi.push({ tanggal: e.tanggal, jenis: e.jenis, ref: e.ref, uraian: e.uraian, debit: e.debit, kredit: e.kredit, saldo: saldo });
  });
  return { wb: { id: w.id, nama: w.nama, nisn: w.nisn, rombel: w.namaRombel, idRombel: w.idRombel }, tagihan: ringkas, saldoAwal: saldoAwal, mutasi: mutasi, total: tot,
    saldoAkhir: saldoAwal + tot.debit - tot.kredit, sisaTagihan: ringkas.reduce(function(s, t) { return s + t.sisa; }, 0) };
}
function keuMutasiRentang_(q) {
  var dari = q.dari ? absTgl_(q.dari) : '', sampai = q.sampai ? absTgl_(q.sampai) : '';
  if (dari && sampai && dari > sampai) throw new Error('Tanggal awal setelah tanggal akhir.');
  return { dari: dari, sampai: sampai };
}
function waStafTagihanMutasi(token, q) {
  var p = stafDariToken_(token);
  keuWajib_(p, 'lihat');
  q = q || {};
  var w = keuWbSemua_().filter(function(x) { return x.id === String(q.idWb || ''); })[0];
  if (!w) throw new Error('Warga belajar tidak ditemukan.');
  var rg = keuMutasiRentang_(q), o = keuMutasiWb_(w, keuMutasiKonteks_(), rg.dari, rg.sampai);
  o.lembaga = nilLembaga_(); o.dari = rg.dari; o.sampai = rg.sampai; o.tanggal = absHariIni_();
  return o;
}
// v1.154.2: mutasi tagihan banyak siswa sekaligus (global PKBM / satu rombel). Hanya siswa aktif yang punya tagihan.
// q: {idRombel?, dari?, sampai?, hanyaTunggakan?: true}. Hasil: {lembaga, siswa: [mutasi per siswa], rombel: [{id, nama}], ...}
function waStafTagihanMutasiMassal(token, q) {
  var p = stafDariToken_(token);
  keuWajib_(p, 'lihat');
  q = q || {};
  var rg = keuMutasiRentang_(q), idR = String(q.idRombel || ''), c = keuMutasiKonteks_(), rombel = {}, siswa = [];
  keuWbSemua_().forEach(function(w) {
    if (!w.aktif) return;
    if (w.idRombel) rombel[w.idRombel] = w.namaRombel;
    if (idR && w.idRombel !== idR) return;
    var o = keuMutasiWb_(w, c, rg.dari, rg.sampai);
    if (!o.tagihan.length) return;
    if (q.hanyaTunggakan && o.sisaTagihan <= 0) return;
    siswa.push(o);
  });
  siswa.sort(function(a, b) { return String(a.wb.rombel).localeCompare(String(b.wb.rombel), 'id', { numeric: true }) || a.wb.nama.localeCompare(b.wb.nama); });
  return { lembaga: nilLembaga_(), siswa: siswa, dari: rg.dari, sampai: rg.sampai, tanggal: absHariIni_(),
    rombel: Object.keys(rombel).map(function(id) { return { id: id, nama: rombel[id] }; }).sort(function(a, b) { return a.nama.localeCompare(b.nama, 'id', { numeric: true }); }) };
}

// v1.125.1: perhitungan biaya selama masa pendidikan (biaya standar): tahun yang sudah lewat, berjalan, dan akan datang + ringkasan.
function ksMasaPendidikan_(idWb, tot, rp) {
  var r;
  try { r = bsRencanaSiswa_(idWb); } catch (e) { return ''; }
  if (!r) return '';
  var e = kluE_, kini = String(nilPeriode_().tahun || ''), jalan = 0, datang = 0;
  var awal = r.awal.reduce(function(t, x) { return t + x.jumlah; }, 0);
  var baris = r.tahunan.map(function(t) {
    var st = String(t.tahun) < kini ? 'Sudah lewat' : (String(t.tahun) === kini ? 'Berjalan' : 'Akan datang');
    if (st === 'Sudah lewat') { /* sudah tercakup tagihan nyata */ } else if (st === 'Berjalan') jalan += t.jumlah; else datang += t.jumlah;
    return '<tr><td class="c">' + e(t.tahun) + '</td><td class="c">' + e(t.kelas) + '</td><td>' + t.item.map(function(x) { return e(x.uraian) + ': ' + rp(x.jumlah); }).join('<br>') +
      '</td><td class="c">' + st + '</td><td class="r">' + rp(t.jumlah) + '</td></tr>';
  }).join('');
  return '<p class="p"><b>Perhitungan biaya selama masa pendidikan</b> (biaya standar lembaga; tahun berjalan ' + e(kini || '-') + ')</p>' +
    '<table class="g"><tr><th style="width:15%">Tahun pelajaran</th><th style="width:8%">Kelas</th><th>Rincian</th><th style="width:13%">Status</th><th style="width:15%">Perkiraan</th></tr>' +
    '<tr><td class="c" colspan="2">Saat mendaftar</td><td>' + r.awal.map(function(x) { return e(x.uraian) + ': ' + rp(x.jumlah); }).join('<br>') + '</td><td class="c">Sudah lewat</td><td class="r">' + rp(awal) + '</td></tr>' +
    (baris || '<tr><td colspan="5" class="c">Kelas belum diketahui (rombel belum diatur).</td></tr>') +
    '<tr><th colspan="4" class="r">Total biaya standar (kelas sekarang s.d. kelas akhir + pendaftaran)</th><th class="r">' + rp(r.total) + '</th></tr></table>' +
    '<p class="p"><b>Ringkasan masa pendidikan</b></p><table class="g" style="width:70%">' +
    '<tr><td>Sudah lewat: tagihan yang sudah diterbitkan (pendaftaran, ujian, dll.)</td><td class="r">' + rp(tot.j) + '</td></tr>' +
    '<tr><td>&nbsp;&nbsp;Sudah dibayar</td><td class="r">' + rp(tot.d) + '</td></tr>' +
    '<tr><td>&nbsp;&nbsp;Keringanan</td><td class="r">' + rp(tot.k) + '</td></tr>' +
    '<tr><td>&nbsp;&nbsp;Sisa tagihan saat ini</td><td class="r">' + rp(tot.s) + '</td></tr>' +
    '<tr><td>Tahun berjalan ' + e(kini) + ' (perkiraan standar; sebagian mungkin sudah diterbitkan di atas)</td><td class="r">' + rp(jalan) + '</td></tr>' +
    '<tr><td>Akan datang sampai kelas akhir (perkiraan)</td><td class="r">' + rp(datang) + '</td></tr>' +
    '<tr><th style="text-align:left">Kewajiban ke depan (sisa tagihan + perkiraan akan datang)</th><th class="r">' + rp(tot.s + datang) + '</th></tr></table>' +
    '<p class="kk">Perkiraan mengikuti pengaturan biaya standar pada tanggal cetak dan dapat berubah sesuai kebijakan lembaga. Tagihan ujian tahun berjalan muncul ' +
    r.aturan.hariSebelum + ' hari sebelum ujian.</p>';
}
