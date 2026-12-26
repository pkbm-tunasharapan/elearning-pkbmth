// ============================================================================
// PENDAFTARAN LEWAT LINK REFERRAL (v1.93.0, beta)
// Setiap promotor (semua pengguna kecuali Dinas Pendidikan) punya kode & link pendaftaran sendiri.
// Alur:
//  1. Calon peserta membuka link promotor (tanpa login), mengisi formulir + berkas (rapor opsional, dianjurkan kelas akhir).
//     Biaya TIDAK ditampilkan kepada pendaftar. Promotor mendapat notifikasi.            TAHAP: Menunggu Promotor
//  2. Promotor memeriksa berkas, mengatur biaya (tidak boleh di bawah biaya resmi), teknis pembayaran
//     (biaya pendaftaran wajib lunas; biaya pendidikan: tanggal rencana bayar), menandatangani, lalu mengirim.
//     Admin, Kepala Sekolah, Bendahara mendapat notifikasi.                               TAHAP: Menunggu Persetujuan
//  3. Admin / KS menyetujui (atau menolak). Disetujui -> peserta dibuat di Data Induk (status Calon), tagihan atas namanya
//     dibuat, pendaftar menerima email + halaman status: Surat Pernyataan Diterima & Rincian Biaya (2 PDF).
//                                                                                          TAHAP: Menunggu Pembayaran
//  4. Pendaftar mengonfirmasi pembayaran (bukti) kepada promotornya -> promotor memeriksa & meneruskan sesuai tagihan
//     -> masuk antrean "Bukti transfer tagihan" (Admin/Bendahara memverifikasi seperti biasa).
//                                                                                          TAHAP: Konfirmasi Bayar / Verifikasi Bayar
//  5. Biaya pendaftaran lunas -> peserta Aktif, saldo promotor = cashback + selisih di atas biaya resmi, kwitansi tersedia
//     di halaman status, Admin diminta mengatur unit, rombel, dan label.                   TAHAP: Diterima
//     v1.122.0: kredit saldo dihitung Supabase (ReferralSupabase.gs), bertahap per pembayaran: pendaftaran dulu, lalu pendidikan;
//     biaya pendidikan bawaan -> n% (Admin, bawaan 10%) dari yang dibayar; di atas bawaan -> hanya selisih di atas bawaan.
// Biaya pendidikan dikenakan bila (tahun daftar - tahun lahir) > 21, ATAU mendaftar setelah bulan Agustus tahun daftar.
// ============================================================================
var RL = {
  TAB_KODE: 'REFERRAL KODE', HDR_KODE: ['KODE', 'PROMOTOR KUNCI', 'NAMA', 'PERAN', 'DIBUAT'],
  // kolom tambahan di tab REFERRAL DAFTAR (ditambahkan di kanan)
  KOLOM: ['SUMBER', 'KODE PROMOTOR', 'KODE STATUS', 'EMAIL', 'KELAS TUJUAN', 'TAHAP', 'BIAYA DAFTAR', 'BIAYA PENDIDIKAN', 'WAJIB PENDIDIKAN',
    'JADWAL PENDIDIKAN', 'CATATAN PROMOTOR', 'TTD PROMOTOR', 'DITINJAU PADA', 'PUTUSAN OLEH', 'PUTUSAN PADA', 'CATATAN PUTUSAN',
    'ID TAG DAFTAR', 'ID TAG PENDIDIKAN', 'KONFIRMASI', 'DOKUMEN', 'SALDO DIKREDIT',
    'KELAS AWAL', 'ALASAN KELAS'],   // v1.143.0: kelas pilihan pendaftar & alasan penyesuaian kelas oleh promotor
  RESMI_DAFTAR: 200000,
  DIDIK: { A: 1000000, B: 1300000, C: 1500000 },
  USIA: 21, BULAN_BATAS: 8,
  JATUH_TEMPO_DAFTAR_HARI: 7,
  MAKS_PER_KODE_JAM: 15, MAKS_GLOBAL_JAM: 80,
  KAT_DIK: 'DIK',
  // v1.93.0: selama tahap beta, link status di e-mail & PDF mengarah ke web beta; ubah ke false saat rilis produksi
  WEB_BETA: false,
  HURUF: 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789'
};
(function() {
  if (typeof RF !== 'undefined' && RF.TAB && RF.TAB.DAFTAR) RL.KOLOM.forEach(function(k) { if (RF.TAB.DAFTAR.indexOf(k) < 0) RF.TAB.DAFTAR.push(k); });
  if (typeof RF !== 'undefined' && RF.BERKAS && !RF.BERKAS.rapor) RF.BERKAS.rapor = 'Rapor terakhir';
  if (typeof API_FLUTTER !== 'undefined' && API_FLUTTER && API_FLUTTER.TAMBAHAN) {
    ['waRlInfo', 'waRlDaftar', 'waRlStatus', 'waRlDokumen', 'waRlKonfirmasi', 'waRlKwitansi',
      'waRefLinkSaya', 'waRefTinjau', 'waRefTinjauKirim', 'waRefTinjauTolak', 'waRefKonfirmasiTeruskan', 'waRefKonfirmasiBukti']
      .forEach(function(f) { API_FLUTTER.TAMBAHAN[f] = true; });
  }
})();

// ---------------- aturan biaya ----------------
function rlAturan_() {
  var a = rfAturan_();
  var didik = a.rlDidik || {};
  return {
    resmiDaftar: Math.round(Number(a.rlResmiDaftar) || RL.RESMI_DAFTAR),
    didik: { A: Math.round(Number(didik.A) || RL.DIDIK.A), B: Math.round(Number(didik.B) || RL.DIDIK.B), C: Math.round(Number(didik.C) || RL.DIDIK.C) },
    cashback: Math.round(Number(a.cashback) || 0),
    rekening: a.rekening || []
  };
}
function rlPaket_(program) {
  var m = /paket\s*([ABC])\b/i.exec(String(program || '')) || /^PKT-([ABC])$/i.exec(String(program || ''));
  return m ? m[1].toUpperCase() : '';
}
// Biaya pendidikan dikenakan? tglDaftar & tglLahir 'yyyy-MM-dd'
function rlWajibDidik_(tglLahir, tglDaftar) {
  var thL = Number(String(tglLahir || '').slice(0, 4)), thD = Number(String(tglDaftar).slice(0, 4)), blD = Number(String(tglDaftar).slice(5, 7));
  var usia = thL ? thD - thL : 0;
  if (usia > RL.USIA) return { wajib: true, alasan: 'Usia ' + usia + ' tahun pada tahun mendaftar (lebih dari ' + RL.USIA + ')' };
  if (blD > RL.BULAN_BATAS) return { wajib: true, alasan: 'Mendaftar setelah bulan Agustus ' + thD };
  return { wajib: false, alasan: 'Usia ' + usia + ' tahun dan mendaftar sebelum September' };
}

// ---------------- kode promotor ----------------
function rlTabKode_() {
  // Rancangan 04: data di Supabase (lembar tiruan, IndukDua.gs). Pembaca & penulis di bawah tidak berubah.
  var tiruan = typeof in2LembarUntuk_ === 'function' ? in2LembarUntuk_(RL.TAB_KODE) : null;
  if (tiruan) return tiruan;
  var ss = SpreadsheetApp.getActiveSpreadsheet(), sh = ss.getSheetByName(RL.TAB_KODE);
  if (!sh) {
    sh = ss.insertSheet(RL.TAB_KODE);
    sh.getRange(1, 1, 1, RL.HDR_KODE.length).setValues([RL.HDR_KODE]).setFontWeight('bold');
    sh.setFrozenRows(1);
    sh.getRange(2, 1, 1000, RL.HDR_KODE.length).setNumberFormat('@');
  }
  return sh;
}
function rlKodeSemua_() {
  var sh = rlTabKode_(), n = sh.getLastRow() - 1, out = [];
  if (n < 1) return out;
  sh.getRange(2, 1, n, RL.HDR_KODE.length).getValues().forEach(function(r) {
    if (sTeks_(r[0]).trim()) out.push({ kode: sTeks_(r[0]).trim().toUpperCase(), kunci: sTeks_(r[1]).trim(), nama: sTeks_(r[2]).trim(), peran: sTeks_(r[3]).trim() });
  });
  return out;
}
function rlKodeUntuk_(a) {
  var ada = rlKodeSemua_().filter(function(k) { return k.kunci === a.kunci; })[0];
  if (ada) return ada.kode;
  var lock = LockService.getScriptLock();
  lock.waitLock(20000);
  try {
    in2KunciMulai_();   // Rancangan 04: baca segar; tulisan referral/pendaftaran (dan keuangan) tersimpan sebelum kunci dilepas
    var semua = rlKodeSemua_(), dipakai = {};
    semua.forEach(function(k) { dipakai[k.kode] = true; if (k.kunci === a.kunci) ada = k; });
    if (ada) return ada.kode;
    var kode = '';
    for (var i = 0; i < 50 && (!kode || dipakai[kode]); i++) {
      kode = '';
      for (var j = 0; j < 6; j++) kode += RL.HURUF.charAt(Math.floor(Math.random() * RL.HURUF.length));
    }
    rlTabKode_().appendRow([kode, a.kunci, a.nama, a.peran, rfWaktu_()]);
    return kode;
  } catch (eKunci) { in2KunciGagal_(); throw eKunci; } finally { try { in2KunciSelesai_(); } finally { lock.releaseLock(); } }
}
function rlPromotorDariKode_(kode) {
  kode = String(kode || '').trim().toUpperCase();
  if (!/^[A-Z0-9]{6}$/.test(kode)) throw new Error('Link pendaftaran tidak valid. Minta link terbaru kepada orang yang merekomendasikan Anda.');
  var k = rlKodeSemua_().filter(function(x) { return x.kode === kode; })[0];
  if (!k) throw new Error('Link pendaftaran tidak dikenal. Minta link terbaru kepada orang yang merekomendasikan Anda.');
  return k;
}
function rlNamaDepan_(n) { return String(n || '').trim().split(/\s+/)[0] || 'promotor'; }

// ---------------- baris pendaftaran ----------------
function rlCariStatus_(kodeStatus) {
  kodeStatus = String(kodeStatus || '').trim().toUpperCase();
  if (!/^[A-Z0-9]{10,24}$/.test(kodeStatus)) throw new Error('Kode pendaftaran tidak valid.');
  var x = rfBaca_('DAFTAR').filter(function(y) { return y['KODE STATUS'] === kodeStatus; })[0];
  if (!x) throw new Error('Kode pendaftaran tidak ditemukan.');
  return x;
}
function rlTahap_(x) { return x['TAHAP'] || ''; }
function rlJson_(s, b) { return rfJson_(s, b); }
function rlTglIndo_(iso) {
  var b = ['Januari', 'Februari', 'Maret', 'April', 'Mei', 'Juni', 'Juli', 'Agustus', 'September', 'Oktober', 'November', 'Desember'];
  var m = /^(\d{4})-(\d{2})-(\d{2})/.exec(String(iso || ''));
  return m ? Number(m[3]) + ' ' + b[Number(m[2]) - 1] + ' ' + m[1] : String(iso || '');
}
function rlKelasDaftar_() {
  var out = [];
  for (var i = 1; i <= 12; i++) out.push({ kelas: i, paket: i <= 6 ? 'A' : (i <= 9 ? 'B' : 'C'), akhir: i === 6 || i === 9 || i === 12 });
  return out;
}
function rlLinkWeb_(beta) {
  return beta ? 'https://th-ecourse-beta.pages.dev/' : 'https://pkbm-tunasharapan.github.io/elearning-pkbmth/';
}

// ---------------- publik: formulir ----------------
function waRlInfo(kode) {
  var k = rlPromotorDariKode_(kode), program = [];
  try { program = indRef_().program.map(function(x) { return { id: x.id, nama: x.nama }; }); } catch (e) {}
  return { promotor: rlNamaDepan_(k.nama), program: program, kelas: rlKelasDaftar_(), berkasJenis: RF.BERKAS, berkasWajib: RF.WAJIB_BERKAS,
    lembaga: (function() { try { return nilLembaga_().nama || kNamaLembaga_(); } catch (e2) { return 'PKBM Tunas Harapan'; } })() };
}
function kNamaLembaga_() { return 'PKBM Tunas Harapan'; }

// d: data formulir (RF_KOLOM + email + kelasTujuan); berkas: {foto, ijazah, kk, ktp, ttd, rapor}
function waRlDaftar(kode, d, berkas) {
  var k = rlPromotorDariKode_(kode);
  if (hitung_('rlk|' + k.kode, 3600) > RL.MAKS_PER_KODE_JAM || hitung_('rlg', 3600) > RL.MAKS_GLOBAL_JAM) throw new Error('Terlalu banyak pendaftaran dalam satu jam. Coba lagi nanti.');
  d = d || {};
  var o = rfBersihData_(d);
  var email = String(d.email || '').trim().toLowerCase();
  if (!emailValid_(email)) throw new Error('Isi alamat email yang aktif. Pemberitahuan pendaftaran dikirim ke email ini.');
  o.email = email;
  var kelas = parseInt(d.kelasTujuan, 10);
  if (!(kelas >= 1 && kelas <= 12)) throw new Error('Pilih kelas yang dituju.');
  berkas = berkas || {};
  RF.WAJIB_BERKAS.forEach(function(b) { if (!berkas[b]) throw new Error('Unggah ' + RF.BERKAS[b] + '.'); });
  var dobel = rfBaca_('DAFTAR').filter(function(x) { return x['NIK'] === o.nik && rfStatus_(x) !== 'Ditolak' && rlTahap_(x) !== 'Ditolak' && rlTahap_(x) !== 'Dibatalkan'; })[0];
  if (dobel) {
    // Kiriman ulang (tombol ditekan dua kali / jawaban pertama lambat): NIK, kode promotor & email sama, dalam 30 menit
    // -> pendaftaran yang sudah ada dianggap hasilnya. Selain itu tetap ditolak (kode status hanya untuk pengirim yang sama).
    var batas = Utilities.formatDate(new Date(Date.now() - 30 * 60000), absTz_(), 'yyyy-MM-dd HH:mm');
    if (String(dobel['KODE PROMOTOR'] || '') === k.kode && String(dobel['EMAIL'] || '').trim().toLowerCase() === email &&
        String(dobel['WAKTU'] || '') >= batas && dobel['KODE STATUS']) {
      return { sukses: true, id: dobel['ID'], kodeStatus: dobel['KODE STATUS'], promotor: rlNamaDepan_(k.nama), ulang: true };
    }
    throw new Error('NIK ini sudah terdaftar. Bila ini keliru, hubungi orang yang merekomendasikan Anda.');
  }
  eutPastikan_(email, '', { jenis: 'siswa', nama: o.nama, tgl: o.tanggalLahir });   // v1.193.1
  var id = rfId_('DAF-'), simpan = {};
  Object.keys(RF.BERKAS).forEach(function(b) { if (berkas[b]) simpan[b] = rfSimpanBerkas_(berkas[b], id + '_' + b + '_' + o.nama); });
  var kodeStatus = Utilities.getUuid().replace(/-/g, '').slice(0, 16).toUpperCase();
  rfTambah_('DAFTAR', {
    'ID': id, 'WAKTU': rfWaktu_(), 'PROMOTOR KUNCI': k.kunci, 'PROMOTOR NAMA': k.nama, 'PROMOTOR PERAN': k.peran, 'PROMOTOR INFO': JSON.stringify({ kode: k.kode, peran: k.peran }),
    'NAMA': o.nama, 'NIK': o.nik, 'PROGRAM': o.program, 'HP': o.hp, 'DATA': JSON.stringify(o), 'BERKAS': JSON.stringify(simpan),
    'STATUS BERKAS': 'Menunggu', 'STATUS BAYAR': 'Belum', 'DIPERBARUI': rfWaktu_(),
    'SUMBER': 'Link', 'KODE PROMOTOR': k.kode, 'KODE STATUS': kodeStatus, 'EMAIL': email, 'KELAS TUJUAN': String(kelas), 'TAHAP': 'Menunggu Promotor'
  });
  try { catat_('Pendaftar', '', o.nama, 'Daftar lewat link referral', id + ' · promotor ' + k.nama, 'OK'); } catch (e) {}
  rfNotif_(k.kunci, 'Pendaftar baru: ' + o.nama, 'Mendaftar lewat link Anda (kelas ' + kelas + '). Periksa berkas dan atur biayanya di menu Referral.');
  return { sukses: true, id: id, kodeStatus: kodeStatus, promotor: rlNamaDepan_(k.nama) };
}

// ---------------- publik: status pendaftar ----------------
function rlTagihanRinci_(x) {
  var out = [], ids = [x['ID TAG DAFTAR'], x['ID TAG PENDIDIKAN']].filter(String);
  if (!ids.length || !x['ID WB'] || x['ID WB'] === '-') return out;
  var w = rlWbObj_(x['ID WB']), pb = keuBayarPeta_();
  if (!w) return out;
  ids.forEach(function(idT) {
    var tag = null;
    try { tag = keuTagCari_(idT); } catch (e) { tag = null; }
    if (!tag) return;
    var r = keuRinci_(tag, [w], pb)[0];
    if (!r) return;
    out.push({ id: tag.id, nama: tag.nama, jumlah: tag.jumlah, dibayar: r.dibayar, keringanan: r.keringanan, sisa: r.sisa, status: r.status, jatuhTempo: tag.jatuhTempo,
      jenis: idT === x['ID TAG DAFTAR'] ? 'daftar' : 'pendidikan' });
  });
  return out;
}
function rlWbObj_(idWb) {
  return keuWbSemua_().filter(function(w) { return w.id === String(idWb); })[0] || null;
}
// v1.124.0: bukti pembayaran pendaftar yang sudah diteruskan dan masih menunggu pemeriksaan bendahara.
function rlTfMenunggu_(x) {
  var tags = [x['ID TAG DAFTAR'], x['ID TAG PENDIDIKAN']].filter(String), wb = String(x['ID WB'] || '');
  if (!wb || wb === '-' || !tags.length) return [];
  return ksTfBaca_().data.filter(function(t) { return t.status === 'Menunggu' && t.idWb === wb && tags.indexOf(t.idTagihan) >= 0; });
}
function waRlStatus(kodeStatus) {
  var x = rlCariStatus_(kodeStatus), tahap = rlTahap_(x), at = rlAturan_();
  var o = { id: x['ID'], nama: x['NAMA'], tahap: tahap, waktu: x['WAKTU'], promotor: rlNamaDepan_(x['PROMOTOR NAMA']), kelas: x['KELAS TUJUAN'], program: x['PROGRAM'],
    catatan: tahap === 'Ditolak' ? (x['CATATAN PUTUSAN'] || x['CATATAN PROMOTOR']) : (tahap === 'Dibatalkan' ? String(x['CATATAN PUTUSAN'] || '').replace(/^Dibatalkan: /, '') : ''),
    tunai: !/^mitra\|/.test(String(x['PROMOTOR KUNCI'] || '')) };   // v1.104.0: pendaftar lewat mitra promotor wajib transfer
  // rincian biaya hanya setelah disetujui
  if (['Menunggu Pembayaran', 'Konfirmasi Bayar', 'Verifikasi Bayar', 'Diterima'].indexOf(tahap) >= 0) {
    o.tagihan = rlTagihanRinci_(x);
    o.rekening = at.rekening;
    o.dokumen = Object.keys(rlJson_(x['DOKUMEN'], {}));
    if (rlKelasBeda_(x)) o.penyesuaianKelas = { dari: String(x['KELAS AWAL']), ke: String(x['KELAS TUJUAN']), alasan: String(x['ALASAN KELAS'] || '') };   // v1.143.0
    try { o.suratDiterima = skdStatusUntuk_(x['ID WB'], x['KELAS TUJUAN'], x['PROGRAM']); } catch (eS) {}   // v1.99.1
    o.konfirmasi = rlJson_(x['KONFIRMASI'], []).map(function(k) { return { waktu: k.waktu, jumlah: k.jumlah, metode: k.metode, status: k.status, catatan: k.catatanPetugas || '' }; });
    o.menungguPeriksa = rlJson_(x['KONFIRMASI'], []).some(function(k) { return k.status === 'Menunggu Promotor'; }) || rlTfMenunggu_(x).length > 0;   // v1.124.0
    o.bolehKonfirmasi = o.tagihan.some(function(t) { return t.sisa > 0; }) && !o.menungguPeriksa;
    // kwitansi: transaksi pemasukan atas tagihan pendaftar ini
    try {
      var ids = [x['ID TAG DAFTAR'], x['ID TAG PENDIDIKAN']].filter(String);
      o.pembayaran = keuSemua_().filter(function(t) { return t.idWb === x['ID WB'] && t.jenis === 'Pemasukan' && ids.indexOf(t.idTagihan) >= 0 && kwBolehCetak_(t); })
        .map(function(t) { return { id: t.id, tanggal: t.tanggal, jumlah: t.jumlah, uraian: t.uraian }; });
    } catch (e) { o.pembayaran = []; }
  }
  return o;
}
function waRlDokumen(kodeStatus, jenis) {
  var x = rlCariStatus_(kodeStatus), dok = rlJson_(x['DOKUMEN'], {});
  if (!dok[jenis]) throw new Error('Dokumen belum tersedia.');
  return rfBerkasB64_(dok[jenis]);
}
function waRlKwitansi(kodeStatus, ids) {
  var x = rlCariStatus_(kodeStatus);
  var tags = [x['ID TAG DAFTAR'], x['ID TAG PENDIDIKAN']].filter(String);
  ids = (Array.isArray(ids) ? ids : [ids]).map(String).filter(String).slice(0, KW.MAKS);
  var semua = {};
  keuSemua_().forEach(function(t) { semua[t.id] = t; });
  var trx = ids.map(function(id) {
    var t = semua[id];
    if (!kwBolehCetak_(t) || t.jenis !== 'Pemasukan' || t.idWb !== x['ID WB'] || tags.indexOf(t.idTagihan) < 0) throw new Error('Kwitansi ini tidak tersedia.');
    return t;
  });
  if (!trx.length) throw new Error('Pilih pembayaran.');
  var no = kwTerbitkan_(trx, null, null), c = kwKonteks_();
  return { kwitansi: trx.map(function(t, i) { return kwIsi_(t, no[i], no[i].ttd, c.kat, c.wb, c.akun, c.lembaga); }), kop: kwKop_() };
}
// d: {jumlah, metode: 'Transfer'|'Tunai', rekening, bukti (dataUrl), catatan}
function waRlKonfirmasi(kodeStatus, d) {
  var x = rlCariStatus_(kodeStatus);
  if (['Menunggu Pembayaran', 'Konfirmasi Bayar', 'Verifikasi Bayar', 'Diterima'].indexOf(rlTahap_(x)) < 0) throw new Error('Pendaftaran belum disetujui.');
  d = d || {};
  var sisa = rlTagihanRinci_(x).reduce(function(t, r) { return t + r.sisa; }, 0);
  if (sisa <= 0) throw new Error('Semua tagihan sudah lunas.');
  var kon = rlJson_(x['KONFIRMASI'], []);
  if (kon.some(function(k) { return k.status === 'Menunggu Promotor'; })) throw new Error('Konfirmasi sebelumnya masih diperiksa promotor.');
  if (rlTfMenunggu_(x).length) throw new Error('Pembayaran sebelumnya sedang diperiksa bendahara. Konfirmasi berikutnya dapat dikirim setelah pemeriksaan selesai.');   // v1.124.0
  var jml = Math.round(keuAngka_(d.jumlah));
  if (!(jml > 0) || jml > sisa) throw new Error('Jumlah pembayaran 1 s.d. ' + honRp_(sisa) + '.');
  var metode = d.metode === 'Tunai' ? 'Tunai' : 'Transfer';
  if (metode === 'Tunai' && /^mitra\|/.test(String(x['PROMOTOR KUNCI'] || ''))) throw new Error('Pembayaran tunai tidak tersedia untuk pendaftaran ini. Silakan transfer ke rekening lembaga lalu unggah buktinya.');
  var f = '';
  if (metode === 'Transfer') {
    if (!d.bukti) throw new Error('Unggah foto bukti transfer.');
    f = rfSimpanBerkas_(d.bukti, x['ID'] + '_konfirmasi_' + Utilities.formatDate(new Date(), absTz_(), 'yyyyMMdd_HHmmss'));
  }
  // v1.124.0: kunci + baca ulang -> dua kiriman bersamaan tidak tercatat ganda
  var lock = LockService.getScriptLock();
  if (!lock.tryLock(20000)) throw new Error('Server sedang sibuk. Coba lagi sebentar.');
  try {
    in2KunciMulai_();   // Rancangan 04: baca segar; tulisan referral/pendaftaran (dan keuangan) tersimpan sebelum kunci dilepas
  x = rlCariStatus_(kodeStatus); kon = rlJson_(x['KONFIRMASI'], []);
  if (kon.some(function(k) { return k.status === 'Menunggu Promotor'; })) throw new Error('Konfirmasi sebelumnya masih diperiksa promotor.');
  kon.push({ id: 'KB-' + absId_().toUpperCase(), waktu: rfWaktu_(), jumlah: jml, metode: metode, rekening: metode === 'Transfer' ? String(d.rekening || '').slice(0, 120) : '', bukti: f,
    catatan: String(d.catatan || '').slice(0, 200), status: 'Menunggu Promotor' });
  rfUbah_('DAFTAR', x._baris, { 'KONFIRMASI': JSON.stringify(kon), 'TAHAP': 'Konfirmasi Bayar', 'DIPERBARUI': rfWaktu_() });
  SpreadsheetApp.flush();
  } catch (eKunci) { in2KunciGagal_(); throw eKunci; } finally { try { in2KunciSelesai_(); } finally { lock.releaseLock(); } }
  rfNotif_(x['PROMOTOR KUNCI'], 'Konfirmasi pembayaran: ' + x['NAMA'], honRp_(jml) + ' (' + metode + '). Periksa dan teruskan ke bendahara di menu Referral.');
  return { sukses: true, pesan: 'Konfirmasi terkirim. Promotor Anda akan memeriksa dan meneruskannya ke bendahara.' };
}

// ---------------- promotor ----------------
function waRefLinkSaya(token) {
  var a = rfAkun_(token), kode = rlKodeUntuk_(a), at = rlAturan_();
  return { kode: kode, link: rlLinkWeb_(false) + '?daftar=' + kode, linkBeta: rlLinkWeb_(true) + '?daftar=' + kode, resmiDaftar: at.resmiDaftar, didik: at.didik, cashback: at.cashback,
    bonusPersen: rfSbPersen_() };
}
function rlMilikLink_(token, id) {
  var m = rfMilik_(token, id);
  if (m.x['SUMBER'] !== 'Link') throw new Error('Pendaftaran ini bukan dari link referral.');
  return m;
}
function rlRingkas_(x, lengkap) {
  var d = rlJson_(x['DATA'], {});
  var o = { id: x['ID'], waktu: x['WAKTU'], nama: x['NAMA'], program: x['PROGRAM'], kelas: x['KELAS TUJUAN'], tahap: rlTahap_(x), promotor: x['PROMOTOR NAMA'],
    biayaDaftar: Number(x['BIAYA DAFTAR']) || 0, biayaPendidikan: Number(x['BIAYA PENDIDIKAN']) || 0, wajibPendidikan: x['WAJIB PENDIDIKAN'] === 'Ya',
    jadwalPendidikan: x['JADWAL PENDIDIKAN'], catatanPromotor: x['CATATAN PROMOTOR'], catatanPutusan: x['CATATAN PUTUSAN'], putusanOleh: x['PUTUSAN OLEH'],
    konfirmasiMenunggu: rlJson_(x['KONFIRMASI'], []).filter(function(k) { return k.status === 'Menunggu Promotor'; }).length, idWb: x['ID WB'] || '',
    kelasAwal: rlKelasBeda_(x) ? String(x['KELAS AWAL']) : '', alasanKelas: rlKelasBeda_(x) ? String(x['ALASAN KELAS'] || '') : '' };
  if (lengkap) {
    o.data = d; o.berkas = Object.keys(rlJson_(x['BERKAS'], {})); o.email = x['EMAIL']; o.hp = x['HP'];
    o.konfirmasi = rlJson_(x['KONFIRMASI'], []).map(function(k) { var c = JSON.parse(JSON.stringify(k)); c.adaBukti = !!k.bukti; delete c.bukti; return c; });
    o.tagihan = rlTagihanRinci_(x);
  }
  return o;
}
// Tinjauan promotor: data lengkap + usulan biaya bawaan.
function waRefTinjau(token, id) {
  var m = rlMilikLink_(token, id), x = m.x, at = rlAturan_(), d = rlJson_(x['DATA'], {});
  var paket = rlPaket_(x['PROGRAM']) || (function() { try { return rlPaket_((indRef_().program.filter(function(p) { return p.id === x['PROGRAM']; })[0] || {}).nama); } catch (e) { return ''; } })();
  var w = rlWajibDidik_(d.tanggalLahir, String(x['WAKTU']).slice(0, 10));
  var o = rlRingkas_(x, true);
  o.paket = paket;
  o.bawaan = { daftar: at.resmiDaftar, pendidikan: w.wajib ? (at.didik[paket] || 0) : 0, wajibPendidikan: w.wajib, alasan: w.alasan, cashback: at.cashback,
    bonusPersen: rfSbPersen_() };   // v1.122.0
  o.kelasAkhir = ['6', '9', '12'].indexOf(String(x['KELAS TUJUAN'])) >= 0;
  // v1.143.0: promotor dapat menyesuaikan kelas (dalam paket yang sama) dengan alasan
  o.kelasPilihan = rlKelasPilihan_(paket, x);
  o.kelasDipilih = String(x['KELAS AWAL'] || x['KELAS TUJUAN']);
  return o;
}
// ---------------- penyesuaian kelas (v1.143.0) ----------------
function rlKelasBeda_(x) { return !!String(x['KELAS AWAL'] || '').trim() && String(x['KELAS AWAL']) !== String(x['KELAS TUJUAN']); }
function rlKelasPilihan_(paket, x) {
  var semua = rlKelasDaftar_();
  if (!paket) paket = bsPaketKelas_(Number(x['KELAS AWAL'] || x['KELAS TUJUAN']) || 0);
  return semua.filter(function(k) { return !paket || k.paket === paket; }).map(function(k) { return k.kelas; });
}
// -> {ubah: {kolom}, dari, ke} ; galat bila tidak sah
function rlKelasUbah_(x, paket, kelas, alasan) {
  var awal = String(x['KELAS AWAL'] || x['KELAS TUJUAN']), ke = String(kelas === undefined || kelas === null || kelas === '' ? x['KELAS TUJUAN'] : parseInt(kelas, 10));
  if (ke === awal) return { ubah: { 'KELAS TUJUAN': awal, 'KELAS AWAL': '', 'ALASAN KELAS': '' }, dari: awal, ke: awal };
  if (rlKelasPilihan_(paket, x).indexOf(Number(ke)) < 0) throw new Error('Kelas ' + ke + ' tidak tersedia untuk program ini. Pilih kelas dalam paket yang sama, atau tolak pendaftaran agar pendaftar memilih program lain.');
  alasan = String(alasan || '').trim();
  if (alasan.length < 15) throw new Error('Tulis alasan penyesuaian kelas (minimal 15 huruf). Alasan dicantumkan di surat untuk pendaftar.');
  return { ubah: { 'KELAS TUJUAN': ke, 'KELAS AWAL': awal, 'ALASAN KELAS': alasan.slice(0, 600) }, dari: awal, ke: ke };
}
// d: {biayaDaftar, biayaPendidikan, jadwalPendidikan (yyyy-mm-dd), catatan, ttd (dataUrl PNG), kelas, alasanKelas (v1.143.0)}
function waRefTinjauKirim(token, id, d) {
  var m = rlMilikLink_(token, id), x = m.x, at = rlAturan_();
  if (rlTahap_(x) !== 'Menunggu Promotor') throw new Error('Pendaftaran ini sudah ' + rlTahap_(x) + '.');
  d = d || {};
  var info = waRefTinjau(token, id);
  var bd = Math.round(keuAngka_(d.biayaDaftar));
  if (bd < at.resmiDaftar) throw new Error('Biaya pendaftaran tidak boleh di bawah biaya resmi ' + honRp_(at.resmiDaftar) + '.');
  var bp = 0, jadwal = '';
  if (info.bawaan.wajibPendidikan) {
    bp = Math.round(keuAngka_(d.biayaPendidikan));
    if (bp < info.bawaan.pendidikan) throw new Error('Biaya pendidikan tidak boleh di bawah bawaan ' + honRp_(info.bawaan.pendidikan) + ' (Paket ' + (info.paket || '?') + ').');
    jadwal = absTglSah_(d.jadwalPendidikan);
    if (jadwal < absHariIni_()) throw new Error('Tanggal rencana bayar biaya pendidikan tidak boleh sebelum hari ini.');
  }
  var kls = rlKelasUbah_(x, info.paket, d.kelas, d.alasanKelas);
  if (!d.ttd) throw new Error('Tanda tangani tinjauan Anda terlebih dahulu.');
  var ttd = rfSimpanBerkas_(d.ttd, x['ID'] + '_ttd_promotor');
  rfUbah_('DAFTAR', x._baris, kls.ubah);
  rfUbah_('DAFTAR', x._baris, { 'BIAYA DAFTAR': bd, 'BIAYA PENDIDIKAN': bp, 'WAJIB PENDIDIKAN': info.bawaan.wajibPendidikan ? 'Ya' : 'Tidak', 'JADWAL PENDIDIKAN': jadwal,
    'CATATAN PROMOTOR': String(d.catatan || '').slice(0, 300), 'TTD PROMOTOR': ttd, 'DITINJAU PADA': rfWaktu_(), 'STATUS BERKAS': 'Terverifikasi',
    'VERIF BERKAS OLEH': x['PROMOTOR NAMA'] + ' (promotor)', 'VERIF BERKAS PADA': rfWaktu_(), 'TAHAP': 'Menunggu Persetujuan', 'DIPERBARUI': rfWaktu_() });
  var lebih = (bd > at.resmiDaftar ? ' · daftar di atas resmi' : '') + (bp > info.bawaan.pendidikan ? ' · pendidikan di atas bawaan' : '') +
    (kls.dari !== kls.ke ? ' · kelas disesuaikan ' + kls.dari + ' → ' + kls.ke : '');
  npKirim_('referral_tinjau', { judul: 'Pendaftaran menunggu persetujuan: ' + x['NAMA'], isi: 'Promotor ' + x['PROMOTOR NAMA'] + ' · daftar ' + honRp_(bd) + (bp ? ' · pendidikan ' + honRp_(bp) : '') + lebih,
    aksi: 'referral_admin', ref: 'rltinjau|' + x['ID'] });
  try { catat_(m.a.peran, '', m.a.nama, 'Tinjau pendaftaran referral', x['ID'] + ' ' + x['NAMA'] + ' daftar ' + bd + ' pendidikan ' + bp + (kls.dari !== kls.ke ? ' kelas ' + kls.dari + '->' + kls.ke : ''), 'OK'); } catch (e) {}
  return { sukses: true };
}
function waRefTinjauTolak(token, id, alasan) {
  var m = rlMilikLink_(token, id), x = m.x;
  if (rlTahap_(x) !== 'Menunggu Promotor') throw new Error('Pendaftaran ini sudah ' + rlTahap_(x) + '.');
  alasan = String(alasan || '').trim();
  if (alasan.length < 5) throw new Error('Tulis alasan (minimal 5 huruf).');
  rfUbah_('DAFTAR', x._baris, { 'TAHAP': 'Ditolak', 'STATUS BERKAS': 'Ditolak', 'CATATAN PROMOTOR': alasan.slice(0, 300), 'DIPERBARUI': rfWaktu_() });
  rlEmail_(x, 'Pendaftaran belum dapat diproses', 'Pendaftaran Anda belum dapat diproses.\nAlasan: ' + alasan + '.\nSilakan hubungi orang yang merekomendasikan Anda.', []);
  return { sukses: true };
}
function waRefKonfirmasiBukti(token, id, idKonfirmasi) {
  var m = rlMilikLink_(token, id), k = rlJson_(m.x['KONFIRMASI'], []).filter(function(y) { return y.id === String(idKonfirmasi); })[0];
  if (!k || !k.bukti) throw new Error('Bukti tidak ada.');
  return rfBerkasB64_(k.bukti);
}
// Promotor memeriksa konfirmasi pendaftar: teruskan (dibagi ke tagihan) atau tolak.
// d: {idKonfirmasi, terima: bool, alasan, rincian: [{idTagihan, jumlah}]}
function waRefKonfirmasiTeruskan(token, id, d) {
  var m = rlMilikLink_(token, id), x = m.x;
  d = d || {};
  var kon = rlJson_(x['KONFIRMASI'], []), k = kon.filter(function(y) { return y.id === String(d.idKonfirmasi); })[0];
  if (!k || k.status !== 'Menunggu Promotor') throw new Error('Konfirmasi tidak ditemukan atau sudah diproses.');
  if (!d.terima) {
    var al = String(d.alasan || '').trim();
    if (al.length < 5) throw new Error('Tulis alasan (minimal 5 huruf).');
    k.status = 'Ditolak promotor'; k.catatanPetugas = al.slice(0, 200);
    rfUbah_('DAFTAR', x._baris, { 'KONFIRMASI': JSON.stringify(kon), 'TAHAP': 'Menunggu Pembayaran', 'DIPERBARUI': rfWaktu_() });
    rlEmail_(x, 'Konfirmasi pembayaran perlu diperbaiki', 'Konfirmasi pembayaran ' + honRp_(k.jumlah) + ' belum dapat diteruskan.\nAlasan: ' + al + '.\nSilakan perbaiki dan kirim ulang konfirmasi melalui halaman status pendaftaran.', []);
    return { sukses: true };
  }
  var tag = rlTagihanRinci_(x), rinci = Array.isArray(d.rincian) ? d.rincian : [];
  // bawaan (v1.142.0): urutan prioritas pembayaran - pendaftaran, biaya pendidikan (lalu tagihan lain menurut prioritas)
  if (!rinci.length) {
    var sisaK = k.jumlah, hariK = absHariIni_();
    tag.map(function(t) { return { t: t, p: t.jenis === 'daftar' ? 1 : (t.jenis === 'pendidikan' ? 3 : bpPrioritas_(t, hariK)) }; })
      .sort(function(a, b) { return a.p - b.p; }).map(function(z) { return z.t; }).forEach(function(t) {
      var j = Math.min(sisaK, t.sisa); if (j > 0) { rinci.push({ idTagihan: t.id, jumlah: j }); sisaK -= j; }
    });
  }
  var total = 0;
  rinci = rinci.map(function(r) {
    var t = tag.filter(function(z) { return z.id === String(r.idTagihan); })[0];
    var j = Math.round(keuAngka_(r.jumlah));
    if (!t) throw new Error('Tagihan tidak dikenal.');
    if (!(j > 0) || j > t.sisa) throw new Error('Jumlah untuk ' + t.nama + ' 1 s.d. ' + honRp_(t.sisa) + '.');
    total += j;
    return { t: t, jumlah: j };
  });
  if (!rinci.length) throw new Error('Tidak ada tagihan yang bisa dibayar.');
  if (total !== k.jumlah) throw new Error('Pembagian (' + honRp_(total) + ') harus sama dengan jumlah konfirmasi (' + honRp_(k.jumlah) + ').');
  var w = rlWbObj_(x['ID WB']);
  if (!w) throw new Error('Data peserta belum ada di Data Induk.');
  var tf = absBaca_(KS.TAB_TF, KS.HDR_TF), idTf = [];
  var rekTujuan = k.metode === 'Tunai' ? 'Tunai (via promotor ' + x['PROMOTOR NAMA'] + ')' : (k.rekening || ((rlAturan_().rekening || [])[0] ? [rlAturan_().rekening[0].bank, rlAturan_().rekening[0].nomor].join(' · ') : 'Transfer'));
  rinci.forEach(function(r) {
    var idT = 'TF-' + absId_().toUpperCase();
    tf.sh.appendRow(absBaris_(tf, { 'ID': idT, 'WAKTU': rfWaktu_(), 'TAGIHAN': r.t.id, 'ID WB': w.id, 'NAMA': w.nama, 'JUMLAH': r.jumlah, 'REKENING TUJUAN': rekTujuan,
      'BUKTI': k.bukti || '', 'CATATAN SISWA': ('Pendaftaran referral ' + x['ID'] + ' · diteruskan promotor ' + x['PROMOTOR NAMA'] + (k.catatan ? ' · ' + k.catatan : '')).slice(0, 200), 'STATUS': 'Menunggu' }));
    idTf.push(idT);
  });
  k.status = 'Diteruskan'; k.teruskan = idTf; k.diteruskanPada = rfWaktu_();
  rfUbah_('DAFTAR', x._baris, { 'KONFIRMASI': JSON.stringify(kon), 'TAHAP': 'Verifikasi Bayar', 'DIPERBARUI': rfWaktu_() });
  npKirim_('transfer_masuk', { judul: 'Pembayaran pendaftar baru ' + honRp_(k.jumlah), isi: w.nama + ' (referral ' + x['PROMOTOR NAMA'] + ', ' + k.metode + '). Periksa di Tagihan → Bukti transfer.', aksi: 'transfer', ref: idTf[0] });
  try { catat_(m.a.peran, '', m.a.nama, 'Teruskan pembayaran pendaftar', x['ID'] + ' ' + k.jumlah, 'OK'); } catch (e) {}
  return { sukses: true };
}

// ---------------- petugas: daftar & persetujuan ----------------
// q: {tahap: '' | 'aktif' | nama tahap}
function waStafRefVerifLinkDaftar(token, q) {
  var r = rfPetugas_(token);
  if (!r.lihat) throw new Error('Kelola pendaftaran referral untuk Admin, Kepala Sekolah, Bendahara, dan Front Office.');
  q = q || {};
  var aktif = ['Menunggu Promotor', 'Menunggu Persetujuan', 'Menunggu Pembayaran', 'Konfirmasi Bayar', 'Verifikasi Bayar'];
  var data = rfBaca_('DAFTAR').filter(function(x) { return x['SUMBER'] === 'Link'; }).filter(function(x) {
    return !q.tahap || (q.tahap === 'aktif' ? aktif.indexOf(rlTahap_(x)) >= 0 : rlTahap_(x) === q.tahap);
  }).reverse().slice(0, 300).map(function(x) { return rlRingkas_(x, false); });
  var at = rlAturan_();
  return { data: data, bolehPutus: r.admin || r.q.ks, resmiDaftar: at.resmiDaftar, didik: at.didik };
}
function waStafRefVerifLinkDetail(token, id) {
  var r = rfPetugas_(token);
  if (!r.lihat) throw new Error('Tidak ada akses.');
  var x = rfCari_(id);
  if (x['SUMBER'] !== 'Link') throw new Error('Bukan pendaftaran lewat link.');
  var o = rlRingkas_(x, true), at = rlAturan_(), d = rlJson_(x['DATA'], {});
  var w = rlWajibDidik_(d.tanggalLahir, String(x['WAKTU']).slice(0, 10)), paket = rlPaket_(x['PROGRAM']);
  o.bawaan = { daftar: at.resmiDaftar, pendidikan: w.wajib ? (at.didik[paket] || 0) : 0, alasan: w.alasan };
  if (!x['ID WB'] && rlTahap_(x) === 'Menunggu Persetujuan') { try { o.wbAda = rlWbAda_(d); } catch (eW) {} }
  o.bolehPutus = (r.admin || r.q.ks) && rlTahap_(x) === 'Menunggu Persetujuan';
  o.bolehBatal = (r.admin || r.q.ks) && RL_BATAL_TAHAP.indexOf(rlTahap_(x)) >= 0;   // v1.135.0
  return o;
}
function waStafRefVerifLinkBerkas(token, id, jenis) {
  var r = rfPetugas_(token);
  if (!r.lihat) throw new Error('Tidak ada akses.');
  var x = rfCari_(id);
  if (jenis === 'ttdPromotor') return rfBerkasB64_(x['TTD PROMOTOR']);
  return rfBerkasB64_(rlJson_(x['BERKAS'], {})[jenis]);
}
// Pendaftar yang sudah ada di Data Induk (mis. hasil impor Dapodik): cocok NIK, lalu NISN, lalu nama + tanggal lahir.
// Hasil: {baris, id, nama, rombel, namaRombel, status} | null.
function rlWbAda_(d) {
  d = d || {};
  var nik = String(d.nik || '').replace(/\D/g, ''), nisn = String(d.nisn || '').replace(/\D/g, '');
  var nm = dpkNorm_(d.nama), tgl = String(d.tanggalLahir || '').slice(0, 10);
  var t = absBaca_('WARGA BELAJAR'), sim = [], rombelSim = {}, cocok = null;
  for (var j = 1; j < t.v.length; j++) {
    var r = t.v[j], nama = sTeks_(absNilai_(t, r, 'NAMA WB')).trim();
    if (!nama) continue;
    sim.push({ baris: j + 1, id: sTeks_(absNilai_(t, r, 'ID WB')).trim(), nama: nama,
      nisn: sTeks_(absNilai_(t, r, 'NISN')).replace(/\D/g, ''), nik: sTeks_(absNilai_(t, r, 'NIK')).replace(/\D/g, ''),
      tgl: absTgl_(absNilai_(t, r, 'TANGGAL LAHIR')), rombel: sTeks_(absNilai_(t, r, 'ROMBEL')).trim(), status: sTeks_(absNilai_(t, r, 'STATUS')).trim() });
  }
  // v1.158.2: bila ada beberapa yang cocok, utamakan yang Aktif / Calon (sama seperti impor Dapodik)
  var pilih = function(arr) { return arr.filter(function(s) { return !s.status || s.status === 'Aktif' || s.status === 'Calon'; })[0] || arr[0]; };
  if (nik.length === 16) cocok = pilih(sim.filter(function(s) { return s.nik === nik; }));
  if (!cocok && nisn.length >= 8) cocok = pilih(sim.filter(function(s) { return s.nisn === nisn; }));
  if (!cocok && nm && tgl) cocok = pilih(sim.filter(function(s) { return dpkNorm_(s.nama) === nm && s.tgl === tgl; }));
  if (!cocok || !cocok.id) return null;
  try { rombelSim = honProgramRombel_(); } catch (eR) {}   // nama rombel hanya untuk tampilan
  return { baris: cocok.baris, id: cocok.id, nama: cocok.nama, rombel: cocok.rombel, namaRombel: (rombelSim[cocok.rombel] || {}).nama || '', status: cocok.status || 'Aktif' };
}
// Isi kolom yang masih kosong pada baris Data Induk yang dipakai ulang (data lama tidak ditimpa).
// Status: Aktif tetap Aktif; selain itu menjadi Calon sampai biaya pendaftaran lunas.
function rlWbPakai_(t, ada, isi) {
  var r = t.v[ada.baris - 1] || [], teks = { 'NIK': true, 'NISN': true, 'NO HP': true, 'HP': true };
  Object.keys(isi).forEach(function(k) {
    var c = absCol_(t, k), v = isi[k];
    if (c < 0 || v === '' || v === null || v === undefined) return;
    if (sTeks_(r[c]).trim()) return;
    var sel = t.sh.getRange(ada.baris, c + 1);
    if (teks[k]) sel.setNumberFormat('@');
    sel.setValue(v);
  });
  var cs = absCol_(t, 'STATUS');
  if (cs >= 0 && ada.status !== 'Aktif') t.sh.getRange(ada.baris, cs + 1).setValue('Calon');
  try { absLupakan_('WARGA BELAJAR'); } catch (eL) {}
  try { if (typeof indSegarkan_ === 'function') indSegarkan_(); } catch (e0) {}
}

// Admin / KS: setuju -> Data Induk (Calon), tagihan, dokumen, email. Tolak -> email ke pendaftar.
function waStafRefVerifLinkPutus(token, id, setuju, catatan) {
  var r = rfPetugas_(token);
  if (!(r.admin || r.q.ks)) throw new Error('Persetujuan pendaftaran hanya oleh Admin atau Kepala Sekolah.');
  var lock = LockService.getScriptLock();
  lock.waitLock(25000);
  try {
    in2KunciMulai_();   // Rancangan 04: baca segar; tulisan referral/pendaftaran (dan keuangan) tersimpan sebelum kunci dilepas
    var x = rfCari_(id);
    if (x['SUMBER'] !== 'Link') throw new Error('Bukan pendaftaran lewat link.');
    if (rlTahap_(x) !== 'Menunggu Persetujuan') throw new Error('Pendaftaran ini sudah ' + rlTahap_(x) + '.');
    catatan = String(catatan || '').trim().slice(0, 300);
    if (!setuju) {
      if (catatan.length < 5) throw new Error('Tulis alasan penolakan (minimal 5 huruf).');
      rfUbah_('DAFTAR', x._baris, { 'TAHAP': 'Ditolak', 'STATUS BERKAS': 'Ditolak', 'PUTUSAN OLEH': r.p.nama, 'PUTUSAN PADA': rfWaktu_(), 'CATATAN PUTUSAN': catatan, 'DIPERBARUI': rfWaktu_() });
      rfNotif_(x['PROMOTOR KUNCI'], 'Pendaftaran ditolak: ' + x['NAMA'], catatan);
      rlEmail_(x, 'Pendaftaran tidak dapat diterima', 'Mohon maaf, pendaftaran Anda tidak dapat diterima.\nAlasan: ' + catatan + '.\nBila ada pertanyaan, silakan hubungi orang yang merekomendasikan Anda atau sekretariat.', []);
      catat_(r.p.peran, '-', r.p.nama, 'Tolak pendaftaran referral', x['ID'] + ' ' + x['NAMA'], 'OK');
      return { sukses: true };
    }
    var d = rlJson_(x['DATA'], {});
    // 1. Data Induk (status Calon sampai biaya pendaftaran lunas)
    //    Sudah ada (mis. impor Dapodik, cocok NIK/NISN/nama+tgl lahir) -> pakai ID WB itu, jangan buat baris ganda.
    var alamat = [d.alamat, d.rt ? 'RT ' + d.rt : '', d.rw ? 'RW ' + d.rw : '', d.dusun, d.kelurahan, d.kecamatan, d.kodePos].filter(String).join(', ');
    var isiWb = {
      'NAMA WB': d.nama, 'NIK': d.nik, 'NISN': d.nisn, 'JENIS KELAMIN': d.jk, 'TEMPAT LAHIR': d.tempatLahir, 'TANGGAL LAHIR': d.tanggalLahir,
      'AGAMA': d.agama, 'ALAMAT': alamat, 'NO HP': d.hp, 'HP': d.hp, 'EMAIL': eutCalon_(d), 'NAMA AYAH': d.ayahNama, 'NAMA IBU': d.ibuNama, 'NAMA WALI': d.waliNama,
      'NO KK': d.noKk, 'SEKOLAH ASAL': d.sekolahAsal, 'PROGRAM': d.program,
      'KETERANGAN': 'Pendaftaran referral ' + x['ID'] + ' (promotor ' + x['PROMOTOR NAMA'] + ', kelas tujuan ' + x['KELAS TUJUAN'] + ')'
    };
    var t = absBaca_('WARGA BELAJAR'), adaWb = rlWbAda_(d), idWb;
    if (adaWb) {
      idWb = adaWb.id;
      t = absBaca_('WARGA BELAJAR');
      rlWbPakai_(t, adaWb, isiWb);
    } else {
      idWb = 'WB-' + absId_().toUpperCase();
      isiWb['ID WB'] = idWb; isiWb['STATUS'] = 'Calon';
      var barisWb = absBaris_(t, isiWb);
      // v1.99.1: NIK/NISN/HP sebagai teks (appendRow mengubah "0054..." menjadi angka)
      var rWb = t.sh.getLastRow() + 1;
      ['NIK', 'NISN', 'NO HP', 'HP'].forEach(function(k) { var c = absCol_(t, k); if (c >= 0) t.sh.getRange(rWb, c + 1).setNumberFormat('@'); });
      t.sh.getRange(rWb, 1, 1, barisWb.length).setValues([barisWb]);
      try { if (typeof indSegarkan_ === 'function') indSegarkan_(); } catch (e0) {}
      try { absLupakan_('WARGA BELAJAR'); } catch (eL) {}   // baris baru harus terbaca saat menyusun rincian biaya
    }
    // 2. Tagihan atas nama peserta
    rfKategori_(RF.KAT_DAF, 'Pendaftaran', 'Pemasukan');
    rfKategori_(RL.KAT_DIK, 'Biaya Pendidikan', 'Pemasukan');
    var tt = absBaca_(KEU.TAB_TAG, KEU.HDR_TAG), tahun = absSim_().tahun;
    var jtDaftar = Utilities.formatDate(new Date(Date.now() + RL.JATUH_TEMPO_DAFTAR_HARI * 86400000), absTz_(), 'yyyy-MM-dd');
    var idTagD = 'TAG-' + absId_().toUpperCase();
    tt.sh.appendRow(absBaris_(tt, { 'ID TAGIHAN': idTagD, 'NAMA': 'Biaya Pendaftaran (' + x['ID'] + ')', 'KATEGORI': RF.KAT_DAF, 'JUMLAH': Number(x['BIAYA DAFTAR']),
      'SASARAN': 'Siswa', 'NILAI SASARAN': idWb, 'JATUH TEMPO': jtDaftar, 'KETERANGAN': 'Pendaftaran referral ' + x['ID'] + ' · wajib lunas', 'TAHUN PELAJARAN': tahun,
      'AKTIF': true, 'DIBUAT OLEH': 'Sistem (pendaftaran ' + x['ID'] + ')', 'DIBUAT PADA': absWaktu_() }));
    var idTagP = '';
    if (Number(x['BIAYA PENDIDIKAN']) > 0) {
      idTagP = 'TAG-' + absId_().toUpperCase();
      tt.sh.appendRow(absBaris_(tt, { 'ID TAGIHAN': idTagP, 'NAMA': 'Biaya Pendidikan (' + x['ID'] + ')', 'KATEGORI': RL.KAT_DIK, 'JUMLAH': Number(x['BIAYA PENDIDIKAN']),
        'SASARAN': 'Siswa', 'NILAI SASARAN': idWb, 'JATUH TEMPO': x['JADWAL PENDIDIKAN'] || '', 'KETERANGAN': 'Pendaftaran referral ' + x['ID'] + ' · rencana bayar ' + (x['JADWAL PENDIDIKAN'] || '-'),
        'TAHUN PELAJARAN': tahun, 'AKTIF': true, 'DIBUAT OLEH': 'Sistem (pendaftaran ' + x['ID'] + ')', 'DIBUAT PADA': absWaktu_() }));
    }
    rfUbah_('DAFTAR', x._baris, { 'ID WB': idWb, 'ID TAG DAFTAR': idTagD, 'ID TAG PENDIDIKAN': idTagP, 'TAHAP': 'Menunggu Pembayaran', 'PUTUSAN OLEH': r.p.nama,
      'PUTUSAN PADA': rfWaktu_(), 'CATATAN PUTUSAN': catatan, 'DIPERBARUI': rfWaktu_() });
    // 3. Dokumen + email
    x = rfCari_(id);
    var dok = {}, lampiran = [];
    try {
      var b1 = rlPdf_(rlHtmlSuratDiterima_(x, r.p), 'Surat_Pernyataan_Diterima_' + x['ID']);
      var b2 = rlPdf_(rlHtmlRincianBiaya_(x), 'Rincian_Biaya_' + x['ID']);
      dok.diterima = rfFolder_().createFile(b1).getId();
      dok.biaya = rfFolder_().createFile(b2).getId();
      lampiran = [b1, b2];
      if (rlKelasBeda_(x)) {   // v1.143.0: lembar terpisah alasan penyesuaian kelas
        var b3 = rlPdf_(rlHtmlPenyesuaianKelas_(x, r.p), 'Surat_Penyesuaian_Kelas_' + x['ID']);
        dok.kelas = rfFolder_().createFile(b3).getId();
        lampiran.push(b3);
      }
      rfUbah_('DAFTAR', x._baris, { 'DOKUMEN': JSON.stringify(dok) });
    } catch (eD) { try { catat_('Sistem', '-', 'Referral', 'Gagal membuat dokumen pendaftaran', x['ID'] + ': ' + eD.message, 'GAGAL'); } catch (e9) {} }
    // v1.156.3: rincian biaya, waktu & cara pembayaran ada di lampiran (Rincian Biaya) - email cukup mengarahkan ke lampiran
    if (typeof in2KeuSimpanSekarang_ === 'function') in2KeuSimpanSekarang_();   // Rancangan 04: simpan dulu, baru kirim surel
    rlEmail_(x, 'Pendaftaran Anda DITERIMA', 'Pendaftaran Anda di ' + rlLembaga_() + ' telah disetujui.\n' +
      (rlKelasBeda_(x) ? 'Kelas Anda disesuaikan menjadi kelas ' + x['KELAS TUJUAN'] + '; alasannya dijelaskan pada Surat Keterangan Penyesuaian Kelas terlampir.\n' : '') +
      'Rincian biaya, waktu pembayaran, dan cara pembayaran tercantum pada dokumen terlampir. Mohon periksa lampiran dengan saksama, kemudian lakukan pembayaran dan konfirmasi melalui halaman status pendaftaran.',
      lampiran, 'Selamat, pendaftaran Anda telah disetujui');
    rfNotif_(x['PROMOTOR KUNCI'], 'Pendaftaran disetujui: ' + x['NAMA'], 'Pendaftar sudah menerima surat diterima dan rincian biaya. Pantau konfirmasi pembayarannya di menu Referral.');
    catat_(r.p.peran, '-', r.p.nama, 'Setujui pendaftaran referral', x['ID'] + ' ' + x['NAMA'] + ' -> ' + idWb + (adaWb ? ' (data induk yang sudah ada)' : ''), 'OK');
    return { sukses: true, idWb: idWb, wbLama: !!adaWb };
  } catch (eKunci) { in2KunciGagal_(); throw eKunci; } finally { try { SpreadsheetApp.flush(); } catch (eF) {} try { in2KunciSelesai_(); } finally { lock.releaseLock(); } }
}

// v1.135.0: Admin / KS membatalkan pendaftaran lewat link yang sudah disetujui tetapi belum dibayar
// (tahap Menunggu Pembayaran / Konfirmasi Bayar). Syarat: belum ada pembayaran tercatat & tidak ada bukti transfer yang
// sedang diperiksa bendahara. Akibat: tahap Dibatalkan, tagihan pendaftar dinonaktifkan (tidak dihapus), peserta di
// Data Induk (status Calon) menjadi Nonaktif, promotor & pendaftar diberi tahu.
var RL_BATAL_TAHAP = ['Menunggu Pembayaran', 'Konfirmasi Bayar'];
function waStafRefVerifLinkBatal(token, id, alasan) {
  var r = rfPetugas_(token);
  if (!(r.admin || r.q.ks)) throw new Error('Pembatalan pendaftaran hanya oleh Admin atau Kepala Sekolah.');
  alasan = String(alasan || '').replace(/\s+/g, ' ').trim();
  if (alasan.length < 5) throw new Error('Tulis alasan pembatalan (minimal 5 huruf).');
  var lock = LockService.getScriptLock();
  lock.waitLock(25000);
  try {
    in2KunciMulai_();   // Rancangan 04: baca segar; tulisan referral/pendaftaran (dan keuangan) tersimpan sebelum kunci dilepas
    var x = rfCari_(id);
    if (x['SUMBER'] !== 'Link') throw new Error('Bukan pendaftaran lewat link.');
    var tahap = rlTahap_(x);
    if (RL_BATAL_TAHAP.indexOf(tahap) < 0) {
      throw new Error(tahap === 'Verifikasi Bayar' ? 'Bukti pembayaran sedang diperiksa bendahara. Tolak buktinya dulu di Tagihan → Bukti transfer.'
        : 'Hanya pendaftaran yang menunggu pembayaran yang dapat dibatalkan (tahap sekarang: ' + (tahap || '-') + ').');
    }
    if (rlTfMenunggu_(x).length) throw new Error('Ada bukti transfer pendaftar yang masih menunggu pemeriksaan bendahara. Tolak buktinya dulu.');
    var tag = rlTagihanRinci_(x), dibayar = 0;
    tag.forEach(function(t) { dibayar += Number(t.dibayar) || 0; });
    if (dibayar > 0) throw new Error('Pendaftar sudah membayar ' + honRp_(dibayar) + '. Pendaftaran yang sudah dibayar tidak dapat dibatalkan di sini.');
    // tagihan pendaftar dinonaktifkan (riwayat tetap ada)
    var ids = [x['ID TAG DAFTAR'], x['ID TAG PENDIDIKAN']].filter(String), nonaktif = 0;
    if (ids.length) {
      var tt = absBaca_(KEU.TAB_TAG, KEU.HDR_TAG), cA = absCol_(tt, 'AKTIF'), cK = absCol_(tt, 'KETERANGAN');
      for (var i = 1; i < tt.v.length; i++) {
        if (ids.indexOf(sTeks_(absNilai_(tt, tt.v[i], 'ID TAGIHAN')).trim()) < 0) continue;
        if (cA >= 0) tt.sh.getRange(i + 1, cA + 1).setValue(false);
        if (cK >= 0) tt.sh.getRange(i + 1, cK + 1).setValue((sTeks_(tt.v[i][cK]) + ' · dibatalkan ' + rfWaktu_() + ' ' + r.p.nama).slice(0, 300));
        nonaktif++;
      }
      try { absLupakan_(KEU.TAB_TAG); } catch (eL) {}
    }
    var idWb = String(x['ID WB'] || '');
    if (idWb && idWb !== '-') { var w = rlWbObj_(idWb); if (w && w.calon) rlWbStatus_(idWb, 'Nonaktif'); }
    var kon = rlJson_(x['KONFIRMASI'], []);
    kon.forEach(function(k) { if (k.status === 'Menunggu Promotor') k.status = 'Dibatalkan'; });
    rfUbah_('DAFTAR', x._baris, { 'TAHAP': 'Dibatalkan', 'KONFIRMASI': JSON.stringify(kon), 'CATATAN PUTUSAN': ('Dibatalkan: ' + alasan).slice(0, 300),
      'PUTUSAN OLEH': r.p.nama, 'PUTUSAN PADA': rfWaktu_(), 'DIPERBARUI': rfWaktu_() });
    rfNotif_(x['PROMOTOR KUNCI'], 'Pendaftaran dibatalkan: ' + x['NAMA'], alasan);
    if (typeof in2KeuSimpanSekarang_ === 'function') in2KeuSimpanSekarang_();   // Rancangan 04: simpan dulu, baru kirim surel
    try { rlEmail_(x, 'Pendaftaran dibatalkan', 'Pendaftaran Anda di ' + rlLembaga_() + ' dibatalkan.\nAlasan: ' + alasan + '.\nTagihan atas pendaftaran ini tidak berlaku lagi.\n' +
      'Bila ada pertanyaan, hubungi promotor Anda atau sekolah.', []); } catch (eE) {}
    catat_(r.p.peran, '-', r.p.nama, 'Batalkan pendaftaran referral', x['ID'] + ' ' + x['NAMA'] + ' (' + tahap + ', ' + nonaktif + ' tagihan dinonaktifkan): ' + alasan.slice(0, 150), 'OK');
    return { sukses: true, tagihan: nonaktif };
  } catch (eKunci) { in2KunciGagal_(); throw eKunci; } finally { try { SpreadsheetApp.flush(); } catch (eF) {} try { in2KunciSelesai_(); } finally { lock.releaseLock(); } }
}

// ---------------- setelah pembayaran tagihan (dipanggil dari verifikasi transfer / catat bayar / online) ----------------
function rlSetelahBayar_(idTagihan, idWb) {
  try {
    idTagihan = String(idTagihan || ''); idWb = String(idWb || '');
    if (!idTagihan || !idWb) return;
    var x = rfBaca_('DAFTAR').filter(function(y) { return y['SUMBER'] === 'Link' && y['ID WB'] === idWb && (y['ID TAG DAFTAR'] === idTagihan || y['ID TAG PENDIDIKAN'] === idTagihan); })[0];
    if (!x) return;
    var tag = rlTagihanRinci_(x), kred = rlJson_(x['SALDO DIKREDIT'], {}), at = rlAturan_(), d = rlJson_(x['DATA'], {});
    var daftar = tag.filter(function(t) { return t.jenis === 'daftar'; })[0], didik = tag.filter(function(t) { return t.jenis === 'pendidikan'; })[0];
    var ubah = {};
    // konfirmasi yang diteruskan dan sudah diverifikasi semua -> tandai selesai
    var kon = rlJson_(x['KONFIRMASI'], []), adaTf = false;
    try {
      var tfPeta = {};
      ksTfBaca_().data.forEach(function(z) { tfPeta[z.id] = z.status; });
      kon.forEach(function(k) {
        if (k.status !== 'Diteruskan' || !k.teruskan) return;
        var st = k.teruskan.map(function(i) { return tfPeta[i]; });
        if (st.every(function(s) { return s === 'Diterima'; })) k.status = 'Diterima';
        else if (st.some(function(s) { return s === 'Ditolak'; })) k.status = 'Ditolak petugas';
        else adaTf = true;
      });
      ubah['KONFIRMASI'] = JSON.stringify(kon);
    } catch (eK) {}
    // v1.122.0: saldo promotor dihitung Supabase (ReferralSupabase.gs). sb = keadaan kredit lama sebelum migrasi (sekali).
    if (!kred.sb) kred.sb = { daftar: !!kred.daftar, pendidikan: !!kred.pendidikan };
    try { rfSbKirim_([rfSbBaris_(x, tag, kred)]); } catch (eS) { try { pmlCatatGalat_('server', 'rlSetelahBayar_', 'rfSbKirim_: ' + String(eS && eS.message || eS), '', '', ''); } catch (eL) {} }
    if (daftar && daftar.sisa <= 0 && !kred.daftar) {
      var selisih = Math.max(0, (Number(x['BIAYA DAFTAR']) || 0) - at.resmiDaftar);
      kred.daftar = rfWaktu_();
      ubah['CASHBACK'] = at.cashback + selisih;
      ubah['STATUS BAYAR'] = 'Lunas'; ubah['JUMLAH BAYAR'] = daftar.dibayar; ubah['TAHAP'] = 'Diterima';
      rlWbStatus_(idWb, 'Aktif');
      rfNotif_(x['PROMOTOR KUNCI'], 'Biaya pendaftaran lunas: ' + x['NAMA'], 'Cashback ' + honRp_(at.cashback) + (selisih ? ' + selisih ' + honRp_(selisih) : '') + ' masuk saldo Anda.');
      npKirim_('referral_atur', { judul: 'Atur siswa baru: ' + x['NAMA'], isi: 'Biaya pendaftaran lunas (kelas tujuan ' + x['KELAS TUJUAN'] + ', ' + x['PROGRAM'] + '). Atur unit, pemetaan rombel, dan label layanannya.',
        aksi: 'data_induk', ref: 'rlatur|' + x['ID'] });
      rlEmail_(x, 'Pembayaran pendaftaran diterima', 'Terima kasih, pembayaran biaya pendaftaran Anda telah kami terima.\nKwitansi dapat diunduh di halaman status pendaftaran. ' +
        'Petugas akan segera mengatur kelas Anda dan memberi tahu cara masuk ke aplikasi.', []);
    }
    if (didik && didik.sisa <= 0 && !kred.pendidikan) kred.pendidikan = rfWaktu_();   // penanda lunas saja; kredit oleh Supabase
    if (!kred.daftar && !adaTf && rlTahap_(x) === 'Verifikasi Bayar') ubah['TAHAP'] = 'Menunggu Pembayaran';
    ubah['SALDO DIKREDIT'] = JSON.stringify(kred);
    ubah['DIPERBARUI'] = rfWaktu_();
    rfUbah_('DAFTAR', x._baris, ubah);
  } catch (e) {
    try { catat_('Sistem', '-', 'Referral', 'Galat setelah bayar pendaftaran', String(e && e.message || e).slice(0, 200), 'GAGAL'); } catch (e2) {}
  }
}
// Transfer ditolak petugas: kembalikan tahap agar pendaftar dapat mengonfirmasi ulang.
function rlSetelahTolak_(idTf) {
  try {
    var x = rfBaca_('DAFTAR').filter(function(y) { return y['SUMBER'] === 'Link' && String(y['KONFIRMASI']).indexOf(String(idTf)) >= 0; })[0];
    if (!x) return;
    var kon = rlJson_(x['KONFIRMASI'], []);
    kon.forEach(function(k) { if (k.teruskan && k.teruskan.indexOf(String(idTf)) >= 0) k.status = 'Ditolak petugas'; });
    rfUbah_('DAFTAR', x._baris, { 'KONFIRMASI': JSON.stringify(kon), 'TAHAP': x['STATUS BAYAR'] === 'Lunas' ? 'Diterima' : 'Menunggu Pembayaran', 'DIPERBARUI': rfWaktu_() });
    rfNotif_(x['PROMOTOR KUNCI'], 'Pembayaran pendaftar ditolak petugas: ' + x['NAMA'], 'Minta pendaftar mengirim ulang konfirmasi pembayaran.');
  } catch (e) {}
}
function rlWbStatus_(idWb, status) {
  var t = absBaca_('WARGA BELAJAR'), c = absCol_(t, 'STATUS');
  for (var i = 1; i < t.v.length; i++) {
    if (sTeks_(absNilai_(t, t.v[i], 'ID WB')).trim() === idWb) { if (c >= 0) t.sh.getRange(i + 1, c + 1).setValue(status); break; }
  }
  try { absLupakan_('WARGA BELAJAR'); } catch (eL) {}
  try { if (typeof indSegarkan_ === 'function') indSegarkan_(); } catch (e) {}
}

// ---------------- email & dokumen ----------------
function rlLembaga_() { try { return kwKop_().nama || 'PKBM Tunas Harapan'; } catch (e) { return 'PKBM Tunas Harapan'; } }
function rlLinkStatus_(x) { return rlLinkWeb_(RL.WEB_BETA) + '?pendaftaran=' + x['KODE STATUS']; }
// v1.156.3: email pendaftar berformat (header lembaga, lencana status, isi singkat, daftar lampiran, tombol halaman status).
// isi: teks polos, paragraf dipisah '\n'. Rincian (biaya, jadwal) tidak ditulis di email: ada di lampiran / halaman status.
var RL_SUREL_GAYA = [
  [/tidak dapat diterima/i, 'PENDAFTARAN TIDAK DITERIMA', '#991B1B', '#FEE2E2'],
  [/dibatalkan/i, 'PENDAFTARAN DIBATALKAN', '#991B1B', '#FEE2E2'],
  [/perlu diperbaiki|belum dapat/i, 'PERLU TINDAKAN', '#9A3412', '#FFEDD5'],
  [/^Pembayaran.*diterima/i, 'PEMBAYARAN DITERIMA', '#1E40AF', '#DBEAFE'],
  [/DITERIMA$|disetujui/i, 'PENDAFTARAN DITERIMA', '#166534', '#DCFCE7']
];
function rlSurelGaya_(judul) {
  for (var i = 0; i < RL_SUREL_GAYA.length; i++) if (RL_SUREL_GAYA[i][0].test(judul)) return RL_SUREL_GAYA[i].slice(1);
  return ['PEMBERITAHUAN', '#1E3A5F', '#E0E7FF'];
}
// k: {nama, yayasan, baris[]} (kwKop_). Hasil HTML email (logo lewat cid:logo bila adaLogo).
function rlSurelHtml_(o, k, adaLogo) {
  var esc = function(s) { return String(s || '').replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;').replace(/"/g, '&quot;'); };
  var g = rlSurelGaya_(o.judul), nama = esc(k.nama || 'PKBM Tunas Harapan');
  // kaki: nama · NPSN / alamat sekretariat / email · WA (dari Pengaturan Lembaga & KOP KWITANSI)
  var buang = function(b) { return String(b).replace(/^[^:]{2,20}:\s*/, '').trim(); };
  // v1.159.2: satu baris kop bisa memuat beberapa keterangan dipisah "•" (mis. "alamat • email")
  var brs = [];
  (k.baris || []).forEach(function(b) { String(b).split(/\s*•\s*/).forEach(function(x) { if (x.trim()) brs.push(x.trim()); }); });
  var alamat = brs.filter(function(b) { return /sekretariat|alamat/i.test(b); }).map(buang)[0] || k.alamat || '';
  var surel = brs.filter(function(b) { return /e-?mail/i.test(b); }).map(buang)[0] ||
    ((brs.join(' ').match(/[\w.+-]+@[\w-]+(?:\.[\w-]+)+/) || [''])[0]);
  var waAngka = String(k.wa || '').replace(/\D/g, '').replace(/^0/, '62');
  var kontak = [surel ? esc(surel) : '', k.wa ? 'WA <a href="https://wa.me/' + waAngka + '" style="color:#1E3A5F;text-decoration:none;font-weight:700">' + esc(k.wa) + '</a>' : ''].filter(String).join(' &nbsp;·&nbsp; ');
  var kaki = ['<b style="color:#4B5563">' + nama + '</b>' + (k.npsn ? ' &nbsp;·&nbsp; NPSN ' + esc(k.npsn) : ''), alamat ? esc(alamat) : '', kontak].filter(String);
  var par = String(o.isi || '').split(/\n+/).map(function(t) { return t.trim(); }).filter(String)
    .map(function(t) { return '<p style="margin:0 0 12px">' + esc(t) + '</p>'; }).join('');
  var lamp = (o.lampiran || []).length ? '<tr><td style="padding:4px 32px 8px"><table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="background:#F6F8FB;border:1px solid #E3E8EF;border-radius:10px">' +
    '<tr><td style="padding:14px 18px 6px;font-size:12px;letter-spacing:.08em;text-transform:uppercase;color:#6B7A90;font-weight:700">Lampiran</td></tr>' +
    o.lampiran.map(function(n) { return '<tr><td style="padding:6px 18px;font-size:14px;color:#1F2A37">&#128206;&nbsp; ' + esc(n) + '</td></tr>'; }).join('') +
    '<tr><td style="padding:0 0 10px"></td></tr></table></td></tr>' : '';
  var logo = adaLogo ? '<td style="width:60px" align="center" valign="middle"><img src="cid:logo" width="60" alt="" style="display:block;width:60px;max-width:60px;height:auto;border:0"></td>' : '';
  return '<table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="background:#EEF1F5;padding:28px 0;font-family:\'Segoe UI\',Arial,sans-serif"><tr><td align="center">' +
    '<table role="presentation" width="600" cellpadding="0" cellspacing="0" style="width:600px;max-width:100%;background:#ffffff;border-radius:14px;overflow:hidden">' +
    '<tr><td style="background:#1E3A5F;padding:22px 32px"><table role="presentation" cellpadding="0" cellspacing="0"><tr>' + logo +
    '<td style="padding-left:' + (adaLogo ? 16 : 0) + 'px">' + (k.yayasan ? '<div style="font-size:11px;letter-spacing:.12em;color:#C9A24B;font-weight:700">' + esc(k.yayasan) + '</div>' : '') +
    '<div style="font-size:20px;color:#ffffff;font-weight:700;margin-top:2px">' + nama + '</div></td></tr></table></td></tr>' +
    '<tr><td style="height:4px;background:#C9A24B;font-size:0;line-height:0">&nbsp;</td></tr>' +
    '<tr><td style="padding:28px 32px 4px"><span style="display:inline-block;background:' + g[2] + ';color:' + g[1] + ';font-size:12px;font-weight:700;letter-spacing:.06em;padding:5px 12px;border-radius:999px">' + g[0] + '</span>' +
    '<h1 style="margin:14px 0 0;font-size:22px;line-height:1.35;color:#1F2A37">' + esc(o.kepala || o.judul) + '</h1></td></tr>' +
    '<tr><td style="padding:14px 32px 8px;font-size:15px;line-height:1.65;color:#374151"><p style="margin:0 0 12px">Yth. <b>' + esc(o.nama) + '</b>,</p>' + par + '</td></tr>' + lamp +
    (o.tautan ? '<tr><td style="padding:18px 32px 6px"><a href="' + esc(o.tautan) + '" style="display:inline-block;background:#1E3A5F;color:#ffffff;text-decoration:none;font-weight:700;font-size:14px;padding:12px 22px;border-radius:8px">Buka Halaman Status Pendaftaran</a></td></tr>' : '') +
    '<tr><td style="padding:6px 32px 26px;font-size:13px;color:#6B7A90">Kode pendaftaran: <b style="color:#1F2A37;letter-spacing:.04em">' + esc(o.kode) + '</b></td></tr>' +
    '<tr><td style="padding:0 32px"><div style="border-top:1px solid #E5E7EB"></div></td></tr>' +
    '<tr><td style="padding:18px 32px 6px;font-size:14px;color:#374151;line-height:1.6">Hormat kami,<br><b>' + nama + '</b></td></tr>' +
    '<tr><td style="padding:14px 32px 24px;font-size:12px;color:#8A94A6;line-height:1.6;background:#FAFBFC;border-top:1px solid #EEF1F5">' +
    kaki.join('<br>') + '<br><span style="display:inline-block;margin-top:8px;color:#A0A8B8">Email ini dikirim otomatis. Mohon tidak membalas email ini; hubungi sekretariat bila ada pertanyaan.</span></td></tr>' +
    '</table></td></tr></table>';
}
function rlEmail_(x, judul, isi, lampiran, kepala) {
  var email = x['EMAIL'];
  if (!email || !emailValid_(email)) return;
  try {
    var k = {};
    try { k = kwKop_(); } catch (eK) {}
    var lembaga = k.nama || rlLembaga_(), gambar = null;
    // logo berwarna (sampul rapor) berlatar transparan; cadangan: logo kop
    var b64 = typeof LOGO_SUREL_B64 !== 'undefined' && LOGO_SUREL_B64 ? LOGO_SUREL_B64 : (k.logo || (typeof LOGO_KOP_B64 !== 'undefined' ? LOGO_KOP_B64 : ''));
    if (b64) { try { gambar = { logo: Utilities.newBlob(Utilities.base64Decode(b64), 'image/png', 'logo.png') }; } catch (eL) { gambar = null; } }
    var html = rlSurelHtml_({ judul: judul, kepala: kepala, nama: x['NAMA'], isi: isi, kode: x['ID'], tautan: rlLinkStatus_(x),
      lampiran: (lampiran || []).map(function(b) { try { return b.getName(); } catch (eN) { return ''; } }).filter(String) }, k, !!gambar);
    var o = { name: lembaga, htmlBody: html };
    if (gambar) o.inlineImages = gambar;
    if (lampiran && lampiran.length) o.attachments = lampiran;
    MailApp.sendEmail(email, judul + ' - ' + lembaga, 'Yth. ' + x['NAMA'] + ',\n\n' + isi + '\n\nKode pendaftaran: ' + x['ID'] + '\nHalaman status: ' + rlLinkStatus_(x) + '\n\nHormat kami,\n' + lembaga, o);
  } catch (e) {
    try { catat_('Sistem', '-', 'Referral', 'Email pendaftar gagal', x['ID'] + ': ' + String(e && e.message || e).slice(0, 150), 'GAGAL'); } catch (e2) {}
  }
}
function rlPdf_(html, nama) {
  return Utilities.newBlob(ttdKsSisip_(html), 'text/html', nama + '.html').getAs('application/pdf').setName(nama + '.pdf');
}
function rlKopHtml_() {
  var k = {};
  try { k = kwKop_(); } catch (e) {}
  var esc = function(s) { return String(s || '').replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;'); };
  // v1.149.0: LOGO KOP kosong / gagal dibaca -> logo lembaga bawaan (assets/logo_kop.png). Logo di kotak 22 mm dengan rasio asli
  // (max-width/max-height, tidak ditarik), kolom kanan selebar kolom logo agar teks kop tetap tepat di tengah halaman.
  var b64 = k.logo || (typeof LOGO_KOP_B64 !== 'undefined' ? LOGO_KOP_B64 : '');
  var logo = b64 ? '<img src="data:image/png;base64,' + b64 + '" style="max-width:22mm;max-height:22mm;width:auto;height:auto;display:block;margin:0 auto">' : '';
  return '<table style="width:100%;border-collapse:collapse;border-bottom:3px double #111;margin-bottom:12px"><tr>' +
    '<td style="width:24mm;vertical-align:middle;padding:0 0 6px 0">' + logo + '</td><td style="text-align:center;vertical-align:middle;padding:0 2mm 6px 2mm">' +
    (k.yayasan ? '<div style="font-size:11pt;font-weight:bold">' + esc(String(k.yayasan).toUpperCase()) + '</div>' : '') +
    '<div style="font-size:16pt;font-weight:bold">' + esc(String(k.nama || 'PKBM').toUpperCase()) + '</div>' +
    (k.baris || []).map(function(b) {
      // baris keterangan muat satu baris di kolom tengah (~140 mm): huruf diperkecil seperlunya (8,5 -> min 6,5 pt), lebih panjang lagi boleh terlipat
      var pt = Math.min(8.5, 140 / (Math.max(1, String(b).length) * 0.19));
      return '<div style="font-size:' + Math.max(6.5, pt).toFixed(1) + 'pt' + (pt >= 6.5 ? ';white-space:nowrap' : '') + '">' + esc(b) + '</div>';
    }).join('') +
    '</td><td style="width:24mm;padding:0"></td></tr></table>';
}
function rlCss_() { return '<style>body{font-family:Arial,Helvetica,sans-serif;font-size:11pt;color:#111}table{border-collapse:collapse;width:100%}td,th{padding:4px 6px;vertical-align:top}' +
  '.b td,.b th{border:1px solid #555}.r{text-align:right}h2{text-align:center;font-size:13pt;margin:8px 0}</style>'; }
function rlHtmlSuratDiterima_(x, oleh) {
  var d = rlJson_(x['DATA'], {}), k = {};
  try { k = kwKop_(); } catch (e) {}
  var esc = function(s) { return String(s || '').replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;'); };
  var baris = function(a, b) { return '<tr><td style="width:35%">' + a + '</td><td style="width:8px;padding:4px 0">:</td><td>' + esc(b) + '</td></tr>'; };   // v1.148.0: titik dua sendiri, isi panjang sejajar
  return '<html><head><meta charset="utf-8">' + rlCss_() + '</head><body>' + rlKopHtml_() +
    '<h2>SURAT PERNYATAAN DITERIMA<br><span style="font-size:10pt;font-weight:normal">Nomor: ' + esc(x['ID']) + '</span></h2>' +
    '<p>Yang bertanda tangan di bawah ini, Kepala ' + esc(k.nama || 'PKBM') + ', menyatakan bahwa:</p><table>' +
    baris('Nama lengkap', d.nama) + baris('NIK', d.nik) + baris('Tempat, tanggal lahir', d.tempatLahir + ', ' + rlTglIndo_(d.tanggalLahir)) +
    baris('Program', x['PROGRAM']) + baris('Kelas yang dituju', x['KELAS TUJUAN']) + baris('Alamat', d.alamat) + '</table>' +
    '<p>telah <b>DITERIMA</b> sebagai peserta didik ' + esc(k.nama || 'PKBM') + '. Penempatan kelas dan rombongan belajar ditetapkan setelah biaya pendaftaran dilunasi, ' +
    'sesuai rincian biaya yang diterbitkan bersama surat ini.</p><p>Demikian surat pernyataan ini dibuat untuk dipergunakan sebagaimana mestinya.</p>' +
    '<table style="margin-top:24px"><tr><td style="width:50%"></td><td style="text-align:center">' + esc(k.kota ? k.kota + ', ' : '') + rlTglIndo_(absHariIni_()) +
    '<br>Kepala ' + esc(k.nama || 'PKBM') + '<br><br><br><br>' + (k.kepala ? ttdKsNama_('<b><u>' + esc(k.kepala) + '</u></b>') : '<b><u>..............................</u></b>') +
    '<div style="font-size:8pt;color:#555">Disetujui melalui sistem oleh ' + esc(oleh.nama) + ' (' + esc(oleh.peran) + ')</div></td></tr></table></body></html>';
}
// v1.143.0: lembar terpisah - alasan kelas pendaftar disesuaikan (mis. memilih kelas 12, ditetapkan kelas 11)
function rlHtmlPenyesuaianKelas_(x, oleh) {
  var d = rlJson_(x['DATA'], {}), k = {};
  try { k = kwKop_(); } catch (e) {}
  var esc = function(s) { return String(s || '').replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;'); };
  var baris = function(a, b) { return '<tr><td style="width:38%">' + a + '</td><td style="width:8px;padding:4px 0">:</td><td>' + b + '</td></tr>'; };
  return '<html><head><meta charset="utf-8">' + rlCss_() + '</head><body>' + rlKopHtml_() +
    '<h2>SURAT KETERANGAN PENYESUAIAN KELAS<br><span style="font-size:10pt;font-weight:normal">Nomor: ' + esc(x['ID']) + '/KLS</span></h2>' +
    '<p>Yang bertanda tangan di bawah ini, Kepala ' + esc(k.nama || 'PKBM') + ', menerangkan bahwa calon peserta didik:</p><table>' +
    baris('Nama lengkap', esc(d.nama || x['NAMA'])) + baris('NIK', esc(d.nik || x['NIK'])) + baris('Tempat, tanggal lahir', esc(d.tempatLahir) + ', ' + esc(rlTglIndo_(d.tanggalLahir))) +
    baris('Program', esc(x['PROGRAM'])) + baris('Sekolah asal', esc(d.sekolahAsal || '-')) +
    baris('Kelas yang dipilih saat mendaftar', '<b>Kelas ' + esc(x['KELAS AWAL']) + '</b>') + baris('Kelas yang ditetapkan', '<b>Kelas ' + esc(x['KELAS TUJUAN']) + '</b>') + '</table>' +
    '<p>tidak dapat ditempatkan di kelas ' + esc(x['KELAS AWAL']) + ' dengan alasan sebagai berikut:</p>' +
    '<div style="border:1px solid #555;padding:8px 10px;margin:6px 0 10px">' + esc(x['ALASAN KELAS']).replace(/\n/g, '<br>') + '</div>' +
    '<p>Penyesuaian ini ditetapkan berdasarkan pemeriksaan berkas oleh ' + esc(x['PROMOTOR NAMA']) + ' (yang merekomendasikan) dan disetujui pimpinan. ' +
    'Peserta didik selanjutnya mengikuti pembelajaran di kelas ' + esc(x['KELAS TUJUAN']) + ' beserta rincian biaya yang terlampir. ' +
    'Bila ada keberatan atau dokumen pendukung yang belum dilampirkan (mis. rapor terakhir), silakan menghubungi sekretariat sebelum melakukan pembayaran.</p>' +
    '<table style="margin-top:24px"><tr><td style="width:50%"></td><td style="text-align:center">' + esc(k.kota ? k.kota + ', ' : '') + rlTglIndo_(absHariIni_()) +
    '<br>Kepala ' + esc(k.nama || 'PKBM') + '<br><br><br><br>' + (k.kepala ? ttdKsNama_('<b><u>' + esc(k.kepala) + '</u></b>') : '<b><u>..............................</u></b>') +
    '<div style="font-size:8pt;color:#555">Disetujui melalui sistem oleh ' + esc(oleh.nama) + ' (' + esc(oleh.peran) + ')</div></td></tr></table></body></html>';
}
function rlHtmlRincianBiaya_(x) {
  var at = rlAturan_(), tag = rlTagihanRinci_(x), k = {};
  try { k = kwKop_(); } catch (e) {}
  var esc = function(s) { return String(s || '').replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;'); };
  var total = 0, rows = '', pilihan = '';
  // v1.142.0: seluruh biaya sampai kelas akhir, waktu bayar per item, dan pilihan pembayaran (lunas seluruhnya / bertahap berprioritas)
  var jdw = null;
  try { jdw = bpJadwalPendaftar_(x); } catch (eJ) { jdw = null; }
  if (jdw && jdw.item.length) {
    var baris = function(t) { return '<tr><td style="text-align:center">' + t.no + '</td><td>' + esc(t.uraian) + '</td><td>' + esc(t.kapan) + '</td><td class="r">' + honRp_(t.jumlah) + '</td></tr>'; };
    var awal = jdw.item.filter(function(t) { return t.prioritas <= 3; }), uj = jdw.item.filter(function(t) { return t.prioritas > 3; });
    var sub = function(l) { return l.reduce(function(a, t) { return a + t.jumlah; }, 0); };
    total = jdw.total;
    rows = '<tr><td colspan="4"><b>A. Biaya awal</b></td></tr>' + awal.map(baris).join('') +
      '<tr><td colspan="3" class="r">Jumlah A</td><td class="r">' + honRp_(sub(awal)) + '</td></tr>' +
      (uj.length ? '<tr><td colspan="4"><b>B. Biaya ujian sampai kelas akhir</b> (tagihan muncul ' + jdw.aturan.hariSebelum + ' hari sebelum ujian)</td></tr>' + uj.map(baris).join('') +
        '<tr><td colspan="3" class="r">Jumlah B</td><td class="r">' + honRp_(sub(uj)) + '</td></tr>' : '');
    pilihan = '<p><b>Pilihan pembayaran</b></p><ol>' +
      '<li><b>Lunasi seluruhnya</b> (' + honRp_(total) + '): bayar biaya pendaftaran (dan biaya pendidikan) lewat halaman status pendaftaran; setelah akun siswa aktif, ' +
      'sisanya dapat dilunasi sekaligus di aplikasi, menu <i>Tagihan &rsaquo; Bayar sekaligus &rsaquo; Lunasi seluruhnya</i> (termasuk biaya ujian yang akan datang).</li>' +
      '<li><b>Bayar sebagian / bertahap</b>: setiap pembayaran dibagi otomatis dengan urutan prioritas: 1. Biaya pendaftaran, 2. Aktivasi QR ID Card, 3. Biaya pendidikan, ' +
      '4. Biaya ujian yang sudah terlewati, 5. Biaya ujian yang akan datang.</li></ol>' +
      '<p style="font-size:9pt">Tanggal ujian bertanda <i>perkiraan</i> mengikuti kalender akademik tahun berjalan dan dapat bergeser sesuai kalender yang ditetapkan. Besaran biaya ujian sesuai biaya standar lembaga pada tanggal surat ini.</p>';
  } else {
    rows = tag.map(function(t, i) {
      total += t.jumlah;
      return '<tr><td style="text-align:center">' + (i + 1) + '</td><td>' + esc(t.jenis === 'daftar' ? 'Biaya Pendaftaran (wajib lunas)' : 'Biaya Pendidikan') + '</td><td>' +
        esc(t.jenis === 'daftar' ? 'Paling lambat ' + rlTglIndo_(t.jatuhTempo) : 'Rencana bayar ' + rlTglIndo_(t.jatuhTempo)) + '</td><td class="r">' + honRp_(t.jumlah) + '</td></tr>';
    }).join('');
  }
  var rek = (at.rekening || []).map(function(r) { return '<li>' + esc(r.bank) + ' · <b>' + esc(r.nomor) + '</b> · a.n. ' + esc(r.atasNama) + '</li>'; }).join('');
  var ttd = '';
  try { if (x['TTD PROMOTOR']) { var bl = DriveApp.getFileById(x['TTD PROMOTOR']).getBlob(); ttd = '<img src="data:' + bl.getContentType() + ';base64,' + Utilities.base64Encode(bl.getBytes()) + '" style="height:60px">'; } } catch (e2) {}
  return '<html><head><meta charset="utf-8">' + rlCss_() + '</head><body>' + rlKopHtml_() +
    '<h2>RINCIAN BIAYA PENDIDIKAN<br><span style="font-size:10pt;font-weight:normal">Nomor: ' + esc(x['ID']) + '</span></h2>' +
    '<table><tr><td style="width:30%">Nama</td><td style="width:8px;padding:4px 0">:</td><td>' + esc(x['NAMA']) + '</td></tr><tr><td>Program / kelas</td><td style="padding:4px 0">:</td><td>' + esc(x['PROGRAM']) + ' / kelas ' + esc(x['KELAS TUJUAN']) + '</td></tr></table>' +
    '<table class="b" style="margin-top:10px"><tr><th>No</th><th>Uraian</th><th>Waktu pembayaran</th><th>Jumlah</th></tr>' + rows +
    '<tr><td colspan="3" class="r"><b>Total' + (jdw ? ' seluruhnya sampai kelas akhir' : '') + '</b></td><td class="r"><b>' + honRp_(total) + '</b></td></tr></table>' + pilihan +
    '<p><b>Cara pembayaran</b></p><ol><li>Transfer ke rekening resmi lembaga:<ul>' + (rek || '<li>Hubungi sekretariat untuk nomor rekening.</li>') + '</ul></li>' +
    '<li>Atau bayar tunai di sekretariat ' + esc(k.nama || 'lembaga') + '.</li>' +
    '<li>Setelah membayar, lakukan <b>konfirmasi pembayaran</b> lewat halaman status pendaftaran: ' + esc(rlLinkStatus_(x)) + '</li></ol>' +
    '<p style="font-size:9.5pt">Biaya pendaftaran wajib dilunasi agar penempatan kelas dapat diproses. Kwitansi resmi tersedia di halaman status setelah pembayaran diverifikasi bendahara.</p>' +
    '<table style="margin-top:16px"><tr><td style="width:50%"></td><td style="text-align:center">Direkomendasikan oleh,<br>' + (ttd || '<br><br><br>') +
    '<br><b>' + esc(x['PROMOTOR NAMA']) + '</b></td></tr></table></body></html>';
}

// v1.176.1: akun siswa baru dibuat (tab Siswa) untuk pendaftar lewat tautan promotor -> beri tahu pendaftar bahwa akun aktif
// dan cara masuk. Sekali per pendaftaran (penanda di Script Properties). Pendaftaran mandiri sudah diberi tahu saat disetujui.
function rlKabarAkunAktif_(baru) {
  var ids = {};
  (baru || []).forEach(function(b) { if (b.idWb) ids[b.idWb] = b; });
  if (!Object.keys(ids).length) return 0;
  var sp = PropertiesService.getScriptProperties(), n = 0;
  rfBaca_('DAFTAR').forEach(function(x) {
    var b = ids[String(x['ID WB'] || '').trim()];
    if (!b || !x['ID'] || sp.getProperty('RL_AKUN_' + x['ID'])) return;
    var t = rlTahap_(x);
    if (t === 'Ditolak' || t === 'Dibatalkan') return;
    rlEmail_(x, 'Akun Anda sudah aktif', 'Akun Anda di ' + rlLembaga_() + ' sudah diaktifkan dan sudah dapat dipakai untuk masuk ke aplikasi.\n\n' +
      'Kelas: ' + b.namaRombel + '\nMasuk dengan:\n  Nama: ' + b.nama + '\n  Kata sandi: ' + kataSandiDariTanggal_(b.tgl) + '\n\n' +
      'Aplikasi: ' + rlLinkWeb_(false), [], 'Selamat, akun Anda sudah aktif');
    try { rfNotif_(x['PROMOTOR KUNCI'], 'Akun siswa aktif: ' + x['NAMA'], 'Pendaftar sudah diberi tahu lewat email bahwa akunnya aktif dan cara masuk aplikasi.'); } catch (eN) {}
    sp.setProperty('RL_AKUN_' + x['ID'], rfWaktu_());
    n++;
  });
  return n;
}
