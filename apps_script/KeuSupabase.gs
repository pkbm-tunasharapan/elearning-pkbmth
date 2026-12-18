// ============================================================================
// K1 (v1.105.0): CERMIN KEUANGAN DI SUPABASE + UJI KESAMAAN HARIAN
// - Empat tabel (WARGA BELAJAR, TAGIHAN, TRANSAKSI, KERINGANAN TAGIHAN) disalin utuh ke keu_* bila isinya berubah
//   (sidik MD5 per tabel), dari bljPemicu: tiap putaran pukul 05-22 WIB, selain itu paling sering tiap jam.
// - Sekali sehari: hasil keuRinci_ Apps Script untuk SEMUA tagihan dibandingkan dengan rumus SQL (private.keu_rinci)
//   -> tabel keu_paritas. Aplikasi belum membaca data ini; K2 baru memakainya setelah selisih nol beberapa hari.
// - Spreadsheet tetap sumber utama. Editor: keuSupabaseUji() = salin paksa + uji kesamaan sekarang.
// K2 (v1.105.0): TAMPILAN JADI di Supabase (keu_tampil) - Tagihan Saya per warga belajar, daftar & rincian tagihan staf -
//   dihitung dengan fungsi yang SAMA dengan Apps Script (ksSayaInti_, keuDaftarInti_, keuRinci_) lalu disalin.
//   Pengaman kesegaran: setiap penulisan keuangan menandai "kotor" (keu_kotor); Supabase hanya melayani bila salinan
//   dibuat SETELAH penulisan terakhir dan umurnya < 75 menit. Selain itu aplikasi kembali ke Apps Script.
// ============================================================================
var KSB = { PROP_SIDIK: 'KSB_SIDIK_', PROP_AKHIR: 'KSB_AKHIR_MS', PROP_PARITAS: 'KSB_PARITAS_TGL', PROP_TAMPIL: 'KSB_TAMPIL_SIDIK',
  // fungsi aplikasi yang menulis data keuangan / warga belajar / siswa (hanya yang juga cocok dengan SHEET_MEMO_TULIS)
  POLA_KOTOR: /Keu|Tagihan|Honor|Aqr|VaCustom|MasaBayar|SiswaBayar|SiswaCekBayar|Ref(Bayar|CekBayar|Verif|Tarik|Kembali|Konfirmasi)|StafInduk|SamakanInduk|GandaInduk|AdminSiswaTerapkan|SinkronSiswaTerapkan|DapodikTerapkan|Pengguna/,   // v1.105.0: sempit - jangan login/profil siswa
  // penulis keuangan yang namanya tidak cocok dengan SHEET_MEMO_TULIS
  TULIS_LAIN: { waStafTagihanKeringanan: 1, waStafTagihanAktif: 1, waRefKonfirmasiTeruskan: 1, waStafVaCustomCek: 1 },
  // K3: fungsi yang membaca/menulis keuangan -> antrean Supabase diterapkan dulu ke Spreadsheet
  POLA_BACA: /Keu|Tagihan|Tunggakan|Kwitansi|Bayar|Aqr|VaCustom|Honor|Ref(Bayar|CekBayar|Verif|Tarik|Kembali|Konfirmasi)/,
  FN_ANTREAN: 'waStafKeuAntreanProses',
  // Honor (v1.108.0): penulis yang mengubah kehadiran/jadwal/tutor/tunggakan -> salinan honor tidak dipakai sampai disalin ulang
  POLA_HON: /AbsenTutor|AbsenHarian|AbsenAtur|AbsenAcuan|AbsenIsi|Absensi|Pemetaan|Usulan|JadwalAturan|Induk|AjuTutor|TutorKeputusan|Nilai|Diskusi|Ujian|Libur|Pengguna/ };

function ksbData_(c) {
  c = c || {};
  var wb = (c.wbs || keuWbSemua_()).map(function(w) { return { id: w.id, nisn: w.nisn, nama: w.nama, idRombel: w.idRombel, namaRombel: w.namaRombel, program: w.program, aktif: !!w.aktif, calon: !!w.calon }; });
  var tag = (c.tags || keuTagSemua_().data).map(function(t) { return { id: t.id, nama: t.nama, kategori: t.kategori, jumlah: t.jumlah, sasaran: t.sasaran, nilaiSasaran: t.nilaiSasaran,
    jatuhTempo: t.jatuhTempo, keterangan: t.keterangan, tahun: t.tahun, aktif: !!t.aktif, dibuatOleh: t.dibuatOleh,
    kecuali: t.kecuali ? Object.keys(t.kecuali).sort().join(',') : '' }; });   // v1.142.0: kolom keu_tagihan.kecuali (private.keu_kena)
  var trx = (c.trx || keuSemua_()).map(function(x) { var o = {}; Object.keys(x).forEach(function(k) { if (k !== 'baris') o[k] = x[k]; }); return o; });
  var ker = [], t = absBaca_(KEU.TAB_KER, KEU.HDR_KER);
  for (var i = 1; i < t.v.length; i++) {
    var g = function(n) { return absNilai_(t, t.v[i], n); };
    var idT = sTeks_(g('TAGIHAN')).trim(), idW = sTeks_(g('WARGA BELAJAR')).trim(), j = keuAngka_(g('JUMLAH'));
    if (!idT && !idW && !j) continue;
    ker.push({ urut: i, id: sTeks_(g('ID')).trim(), idTagihan: idT, idWb: idW, jumlah: j });
  }
  return { wb: wb, tagihan: tag, transaksi: trx, keringanan: ker };
}

// Salin tabel yang berubah. Hasil: {tabel: jumlah | 'sama' | 'gagal'}.
function ksbSinkron_(paksa) {
  ksbAntrean_(false);   // K3: penulisan dari Supabase masuk Spreadsheet dulu
  var mulai = Date.now();   // K2: salinan mencakup semua penulisan yang selesai sebelum saat ini
  try { aqrTagihan_(true); } catch (eQ) {}
  var c = ksKonteks_(true);
  c.wbs = keuWbSemua_();
  var sp = PropertiesService.getScriptProperties(), d = ksbData_(c), hasil = {};
  Object.keys(d).forEach(function(tb) {
    var s = JSON.stringify(d[tb]), sd = aisSidik_(s);
    if (!paksa && sp.getProperty(KSB.PROP_SIDIK + tb) === sd) { hasil[tb] = 'sama'; return; }
    var r = bljRpc_('keu_cermin_set', { p_tabel: tb, p_baris: d[tb], p_sidik: sd });
    if (r && r.kode === 200) { sp.setProperty(KSB.PROP_SIDIK + tb, sd); hasil[tb] = d[tb].length; }
    else {
      hasil[tb] = 'gagal';
      try { pmlCatatGalat_('pemicu', 'ksbSinkron_', tb + ' HTTP ' + (r && r.kode) + ' ' + JSON.stringify(r && r.data).slice(0, 300), '', '', ''); } catch (eL) {}
    }
  });
  try { hasil.tampil = ksbTampilKirim_(c, mulai, paksa, d.keringanan); }
  catch (eT) { hasil.tampil = 'gagal'; try { pmlCatatGalat_('pemicu', 'ksbTampil_', String(eT && eT.message || eT), eT && eT.stack, '', ''); } catch (eL) {} }
  try {   // v1.122.0: kredit saldo promotor referral (dihitung Supabase dari salinan keuangan ini)
    hasil.referral = rfSbSinkron_(['wb', 'tagihan', 'transaksi', 'keringanan'].some(function(k) { return typeof hasil[k] === 'number'; }));
  } catch (eR) { try { pmlCatatGalat_('pemicu', 'rfSbSinkron_', String(eR && eR.message || eR).slice(0, 300), eR && eR.stack, '', ''); } catch (eL) {} }
  sp.setProperty(KSB.PROP_AKHIR, String(Date.now()));
  return hasil;
}

// ---------- K2: tampilan jadi ----------
// Akun siswa (ID Rombel + nama di tab Siswa) -> ID WB, sama persis dengan ksWb_.
function ksbAkun_(c) {
  var peta = nilPetaBm_(), bm = nilSiswaBm_(), perR = {}, wbId = {}, out = [], ada = {};
  c.wbs.forEach(function(w) { wbId[w.id] = w; });
  getSheetData(CONFIG.SHEETS.SISWA).forEach(function(r, i) {
    if (i === 0) return;
    var rb = sTeks_(r[0]).trim(), nm = String(r[1] || '').trim(), nn = normNama_(nm);
    if (!rb || !nn || ada[nn + '|' + rb]) return;
    var simR = '', wb = null;
    Object.keys(peta.rombel).forEach(function(x) { if (peta.rombel[x][rb]) simR = x; });
    if (simR) {
      var nisn = '';
      (bm[rb] || []).forEach(function(x) { if (normNama_(x.nama) === nn) nisn = x.nisn; });
      if (!perR[simR]) perR[simR] = absWbRombel_(simR);
      wb = nilCocokWb_(perR[simR], nisn, nm);
    }
    if (!wb || !wbId[wb.id]) return;
    ada[nn + '|' + rb] = true;
    out.push({ k: nn, r: rb, w: wb.id });
  });
  return out;
}
// skdStatusUntuk_ dengan data yang sudah dibaca (logika = skdKelayakan_ tanpa kelas/program tujuan).
function ksbSkdPeta_() {
  var t = skdBaca_(), m = {};
  for (var i = 1; i < t.v.length; i++) {
    var id = sTeks_(absNilai_(t, t.v[i], 'ID WB')).trim();
    if (id) m[id] = { idRombel: sTeks_(absNilai_(t, t.v[i], 'ID ROMBEL')).trim() };
  }
  return m;
}
function ksbSkd_(w, c) {
  try {
    var tag = c.tags.filter(function(t) { return t.aktif && t.sasaran === 'Siswa' && keuKena_(t, w); });
    var katDaf = (typeof RF !== 'undefined' && RF.KAT_DAF) || '';
    if (!tag.some(function(t) { return (katDaf && t.kategori === katDaf) || /pendaftaran/i.test(t.nama); })) return null;
    var belum = tag.filter(function(t) { var r = keuRinci_(t, [w], c.pb)[0]; return !r || r.sisa > 0; });
    if (belum.length) return { tersedia: false, alasan: 'Tersedia setelah pembayaran ' + belum.map(function(t) { return t.nama; }).join(', ') + ' lunas dan diverifikasi.' };
    var lama = c.skdPeta[w.id];
    if (!((lama && lama.idRombel) || w.idRombel)) return { tersedia: false, alasan: 'Pembayaran lunas. Surat tersedia setelah petugas menetapkan kelas Anda.' };
    return { tersedia: true, alasan: '' };
  } catch (e) { return null; }
}
// Hak keuangan per staf aktif: [lihat, catat] (keuPeran_ setelah izin per fitur, seperti stafDariToken_).
function ksbStaf_() {
  var mt = false, out = {};
  try { mt = mtAktif_(); } catch (eM) {}
  bacaPengguna_().forEach(function(u) {
    if (u.status !== 'Aktif' || !u.peran || u.peran === 'Dinas Pendidikan' || (mt && u.peran !== 'Admin')) return;
    var p = u;
    try { if (typeof izPeriksa_ === 'function') p = izPeriksa_(u) || u; } catch (eI) {}
    var r = keuPeran_(p);
    if (r.lihat) out[String(u.id)] = [true, !!r.catat, u.nama, p.peran, !!r.putus];   // K3: nama & peran pencatat; K4: putus
  });
  return out;
}
function ksbTampil_(c) {
  c.skdPeta = ksbSkdPeta_();
  c.skd = function(w) { return ksbSkd_(w, c); };
  var akun = ksbAkun_(c), wbId = {}, t = {};
  c.wbs.forEach(function(w) { wbId[w.id] = w; });
  akun.forEach(function(a) { if (!t['saya:' + a.w]) t['saya:' + a.w] = ksSayaInti_(wbId[a.w], c); });
  var bersama = keuRinciBersama_();
  c.tags.forEach(function(tag) { t['rinci:' + tag.id] = { tagihan: tag, wb: keuRinci_(tag, c.wbs, c.pb) }; });
  t.daftar = keuDaftarInti_(JSON.parse(JSON.stringify(c.tags)), c.wbs, c.pb);   // salinan: keuDaftarInti_ menambah kolom pada objek tagihan
  t.konfig = { online: c.online, metode: c.metode, rekening: c.rekening, lembaga: c.lembaga, akun: bersama.akun, onlineAktif: bersama.onlineAktif, metodeStaf: bersama.metode,
    akunSemua: kalAkun_().map(function(a) { return { kode: a.kode }; }), lembagaLengkap: nilLembaga_(),
    antreanJenis: ['bayar', 'keringanan', 'tf_terima', 'tf_tolak', 'trx', 'batal'] };   // Tahap 2: jenis antrean yang dikenal ksbTerapkan_   // K3: validasi akun & kwitansi
  t.tf = {};   // K3: bukti transfer yang menunggu verifikasi
  c.tf.forEach(function(x) { if (x.status === 'Menunggu') t.tf[x.id] = { idTagihan: x.idTagihan, idWb: x.idWb, jumlah: x.jumlah }; });
  t.staf = ksbStaf_();
  // K4 (v1.107.0): ringkasan keuangan, buku kas & daftar transaksi bulan ini dan bulan lalu (rentang persis seperti aplikasi)
  t.konteks = keuKonteksInti_(c.trx);
  var hari = absHariIni_(), y = Number(hari.slice(0, 4)), m = Number(hari.slice(5, 7));
  [[y, m], m === 1 ? [y - 1, 12] : [y, m - 1]].forEach(function(b) {
    var bl = b[0] + '-' + ('0' + b[1]).slice(-2), akhir = new Date(b[0], b[1], 0).getDate();
    var q = { dari: bl + '-01', sampai: bl + '-' + ('0' + akhir).slice(-2) }, k = q.dari + '|' + q.sampai;
    t['lap:' + k] = keuLaporanInti_(q, c.trx);
    t['trx:' + k] = keuDaftarTrxInti_(q, c.trx);
  });
  t['trx:menunggu'] = keuDaftarTrxInti_({ status: 'Menunggu' }, c.trx);
  try { ksbLanjutan_(t, c); } catch (eL2) {   // gagal: kunci lanjutan tidak ada -> aplikasi memakai Apps Script
    Object.keys(t).forEach(function(k) { if (/^(pjk:|tgk|akunKas$|kwSaya$)/.test(k)) delete t[k]; });
    try { pmlCatatGalat_('pemicu', 'ksbLanjutan_', String(eL2 && eL2.message || eL2).slice(0, 300), '', '', ''); } catch (eL3) {}
  }
  try { ksbArusVa_(t, c); } catch (eA) {   // v1.110.0: gagal -> kunci arus/VA tidak ada -> aplikasi memakai Apps Script
    Object.keys(t).forEach(function(k) { if (/^(arus|va)/.test(k)) delete t[k]; });
    try { pmlCatatGalat_('pemicu', 'ksbArusVa_', String(eA && eA.message || eA).slice(0, 300), '', '', ''); } catch (eA2) {}
  }
  try { ksbHonor_(t); } catch (eH) {   // honor gagal: kunci honor tidak ada -> aplikasi memakai Apps Script
    Object.keys(t).forEach(function(k) { if (/^hon/.test(k)) delete t[k]; });
    try { pmlCatatGalat_('pemicu', 'ksbHonor_', String(eH && eH.message || eH).slice(0, 300), '', '', ''); } catch (eL) {}
  }
  return { tampil: t, akun: akun };
}
function ksbTampilKirim_(c, mulai, paksa, ker) {
  var x = ksbTampil_(c), sp = PropertiesService.getScriptProperties();
  var s = JSON.stringify(x), sd = aisSidik_(s);
  // K3: ID yang sudah ada di data salinan ini (transaksi, keringanan, transfer yang sudah diputus) -> antrean termuat
  var termuat = c.trx.map(function(t) { return t.id; }).concat((ker || []).map(function(k) { return k.id; }).filter(String),
    c.tf.filter(function(t) { return t.status !== 'Menunggu'; }).map(function(t) { return t.id; }),
    c.trx.filter(function(t) { return t.status === 'Dibatalkan'; }).map(function(t) { return 'batal:' + t.id; }));   // Tahap 2
  var r = (!paksa && sp.getProperty(KSB.PROP_TAMPIL) === sd)
    ? bljRpc_('keu_detak', { p_mulai: mulai, p_termuat: termuat })
    : bljRpc_('keu_tampil_set', { p_tampil: x.tampil, p_akun: x.akun, p_sidik: sd, p_mulai: mulai, p_termuat: termuat });
  if (!(r && r.kode === 200)) {
    sp.deleteProperty(KSB.PROP_TAMPIL);
    try { pmlCatatGalat_('pemicu', 'ksbTampilKirim_', 'HTTP ' + (r && r.kode) + ' ' + JSON.stringify(r && r.data).slice(0, 300), '', '', ''); } catch (eL) {}
    return 'gagal';
  }
  sp.setProperty(KSB.PROP_TAMPIL, sd);
  return Object.keys(x.tampil).length;
}
// Penanda "data keuangan berubah": salinan Supabase tidak dipakai sampai disalin ulang.
function ksbKotor_() {
  try {
    if (!pndRahasia_()) return;
    PropertiesService.getScriptProperties().setProperty('KSB_KOTOR_MS', String(Date.now()));
    var r = bljRpc_('keu_kotor', {});
    if (!(r && r.kode === 200)) r = bljRpc_('keu_kotor', {});
  } catch (e) {}
}
// Dari perfSetelah_: fungsi aplikasi yang menulis.
function ksbSetelahFn_(fn, ok) {
  if (!ok || !fn || fn === KSB.FN_ANTREAN) return;
  var keu = KSB.POLA_KOTOR.test(fn), hon = !keu && KSB.POLA_HON.test(fn);
  if (!keu && !hon) return;
  var tulis = (typeof SHEET_MEMO_TULIS !== 'undefined' && SHEET_MEMO_TULIS.test(fn)) || KSB.TULIS_LAIN[fn] === 1;
  if (!tulis) return;
  if (keu) ksbKotor_(); else ksbKotorHon_();
}
// Honor: penanda terpisah agar absen/jadwal tidak menahan salinan keuangan.
function ksbKotorHon_() {
  try {
    if (!pndRahasia_()) return;
    PropertiesService.getScriptProperties().setProperty('KSB_KOTOR_MS', String(Date.now()));
    var r = bljRpc_('keu_kotor_hon', {});
    if (!(r && r.kode === 200)) r = bljRpc_('keu_kotor_hon', {});
  } catch (e) {}
}
// Keuangan lanjutan (v1.109.0): buku pajak, akun kas, tunggakan per WB, kwitansi saya per staf.
function ksbLanjutan_(t, c) {
  var hari = absHariIni_(), y = Number(hari.slice(0, 4)), m = Number(hari.slice(5, 7));
  [[y, m], m === 1 ? [y - 1, 12] : [y, m - 1]].forEach(function(b) {
    var bl = b[0] + '-' + ('0' + b[1]).slice(-2), akhir = new Date(b[0], b[1], 0).getDate();
    var q = { dari: bl + '-01', sampai: bl + '-' + ('0' + akhir).slice(-2) };
    t['pjk:' + q.dari + '|' + q.sampai] = keuPajakInti_(q, c.trx);
  });
  t.akunKas = { akun: kalDaftarAkunSaldo_(c.trx), pajak: pjkAturan_() };
  var kode = {};
  c.wbs.forEach(function(w) {
    t['tgk:' + w.id] = keuTunggakanInti_(w, c.pb, c.tags);
    if (!(w.id in kode)) kode[w.id] = w.id;
  });
  c.wbs.forEach(function(w) { if (w.nisn && !(w.nisn in kode)) kode[w.nisn] = w.id; });
  t.tgkKode = kode;
  var kat = keuKatPeta_(), per = {}, mt = false, kw = {};
  c.trx.forEach(function(x) { if (x.idPengguna && kwBolehCetak_(x)) (per[x.idPengguna] = per[x.idPengguna] || []).push(x); });
  try { mt = mtAktif_(); } catch (eM) {}
  bacaPengguna_().forEach(function(u) {
    if (u.status !== 'Aktif' || !u.peran || u.peran === 'Dinas Pendidikan' || (mt && u.peran !== 'Admin')) return;
    kw[String(u.id)] = kwSayaDaftar_(per[String(u.id)] || [], kat);
  });
  t.kwSaya = kw;
}
// v1.110.0: Laporan Arus (tanpa rincian transaksi) untuk periode bawaan layar Arus + daftar Custom Transaction (VA).
// Lampiran arus (tagihan, referral, honor, menunggu) tidak bergantung periode -> satu kunci arusLamp.
function ksbArusVa_(t, c) {
  var trx = c.trx.slice(), lamp = keuArusLampiran_(trx, c), hari = absHariIni_(), y = Number(hari.slice(0, 4)), m = Number(hari.slice(5, 7));
  var tp = /(\d{4})/.exec(String((t.konteks || {}).tahun || '')), ta = tp ? Number(tp[1]) : (m >= 7 ? y : y - 1);
  var akhirBl = function(th, bl) { return th + '-' + ('0' + bl).slice(-2) + '-' + ('0' + new Date(th, bl, 0).getDate()).slice(-2); };
  var per = [[y + '-' + ('0' + m).slice(-2) + '-01', akhirBl(y, m)]];
  var pm = m === 1 ? [y - 1, 12] : [y, m - 1];
  per.push([pm[0] + '-' + ('0' + pm[1]).slice(-2) + '-01', akhirBl(pm[0], pm[1])]);
  per.push([ta + '-07-01', ta + '-12-31'], [(ta + 1) + '-01-01', (ta + 1) + '-06-30'], [ta + '-07-01', (ta + 1) + '-06-30']);   // semester ganjil/genap, tahun pelajaran
  per.push([y + '-01-01', y + '-12-31'], [y + '-01-01', y + '-06-30'], [y + '-07-01', y + '-12-31']);   // tahun anggaran, tahap I/II
  var ada = {};
  per.forEach(function(q) {
    var k = q[0] + '|' + q[1];
    if (ada[k]) return;
    ada[k] = true;
    var o = keuArusInti_({ dari: q[0], sampai: q[1] }, trx, lamp);
    delete o.tagihan; delete o.referral; delete o.honor; delete o.menungguDaftar;
    o.baris = [];
    t['arus:' + k] = o;
  });
  t.arusLamp = lamp;
  t.vaDaftar = vcDaftarInti_({ wbs: c.wbs, tags: c.tags, pb: c.pb, gw: c.gw });
  var mt = false, st = {};
  try { mt = mtAktif_(); } catch (eM) {}
  bacaPengguna_().forEach(function(u) {
    if (u.status !== 'Aktif' || !u.peran || (mt && u.peran !== 'Admin')) return;
    var p = u;
    try { if (typeof izPeriksa_ === 'function') p = izPeriksa_(u) || u; } catch (eI) {}
    if (VC.PERAN.indexOf(String(p.peran || '')) >= 0) st[String(u.id)] = p.peran;
  });
  t.vaStaf = st;
}
// Honor (v1.108.0): rekap bulan ini & bulan lalu, Honor Saya & tunggakan per tutor, hak per staf.
function ksbHonor_(t) {
  var aturan = honAturan_(), tutor = absPetaTutor_(), bayar = honPembayaran_(), batal = {};
  try { batal = honPembayaranBatal_(); } catch (eB) {}
  var tab = absBaca_(HON.TAB_REKAP), hari = absHariIni_(), y = Number(hari.slice(0, 4)), m = Number(hari.slice(5, 7)), hadirIni = null;
  [[y, m], m === 1 ? [y - 1, 12] : [y, m - 1]].forEach(function(b, i) {
    var bl = b[0] + '-' + ('0' + b[1]).slice(-2), hadir = honKehadiran_(bl, aturan);
    if (i === 0) hadirIni = hadir;
    t['hon:' + bl] = honRekapInti_(bl, null, 'dua', { aturan: aturan, tutor: tutor, hadir: hadir, bayar: bayar, batal: batal, tab: tab });
  });
  var pengguna = honPetaPengguna_(), cache = {}, tg = {};
  Object.keys(pengguna).forEach(function(tt) { tg[tt] = honTunggakan_(pengguna[tt], aturan, cache); });
  t.honTg = tg;
  var mt = false, staf = {};
  try { mt = mtAktif_(); } catch (eM) {}
  bacaPengguna_().forEach(function(u) {
    if (u.status !== 'Aktif' || !u.peran || u.peran === 'Dinas Pendidikan' || (mt && u.peran !== 'Admin')) return;
    try { if (typeof tgTambahanTutor_ === 'function' && tgTambahanTutor_(u)) return; } catch (eT) { return; }   // mode Tutor tergantung sesi: tetap lewat Apps Script
    var p = u;
    try { if (typeof izPeriksa_ === 'function') p = izPeriksa_(u) || u; } catch (eI) {}
    var hp = honPeran_(p);
    if (!hp.lihatSemua && !hp.tutor) return;
    var s = hp.tutor ? absTutorSaya_(p) : null;
    if (hp.tutor && !s) return;   // belum terhubung: pesan galat dari Apps Script
    staf[String(u.id)] = [!!hp.lihatSemua, !!hp.kelola, !!hp.setuju, !!hp.bayar, s ? s.id : ''];
    if (s && !t['honSaya:' + s.id]) t['honSaya:' + s.id] = honSayaInti_(s, { aturan: aturan, bayar: bayar, tab: tab, hadirIni: hadirIni, tunggakan: tg[s.id] || honTunggakan_(null, aturan, cache) });
  });
  t.honStaf = staf;
  t.honHari = hari;
}

// keuRinci_ Apps Script untuk semua tagihan vs private.keu_rinci (Supabase).
function ksbParitas_() {
  var wbs = keuWbSemua_(), pb = keuBayarPeta_(), baris = [];
  keuTagSemua_().data.forEach(function(tag) {
    keuRinci_(tag, wbs, pb).forEach(function(r) { baris.push([tag.id, r.idWb, r.dibayar, r.keringanan, r.sisa]); });
  });
  var r = bljRpc_('keu_paritas_cek', { p_baris: baris });
  var h = r && r.kode === 200 ? r.data : null;
  if (!h) { try { pmlCatatGalat_('pemicu', 'ksbParitas_', 'HTTP ' + (r && r.kode) + ' ' + JSON.stringify(r && r.data).slice(0, 300), '', '', ''); } catch (eL) {} }
  else if (h.selisih > 0) { try { catat_('Sistem', '-', 'Uji keuangan Supabase', 'Selisih keuangan Supabase', h.selisih + ' dari ' + h.pasang + ' pasang tagihan-siswa berbeda', 'PERIKSA'); } catch (eC) {} }
  return h;
}

// Dari bljPemicu.
function ksbPemicu_(now, jam) {
  if (!pndRahasia_()) return;
  var sp = PropertiesService.getScriptProperties(), akhir = Number(sp.getProperty(KSB.PROP_AKHIR) || 0);
  var siang = jam >= 5 && jam <= 22, kotor = Number(sp.getProperty('KSB_KOTOR_MS') || 0) > akhir;
  if (!siang && !kotor && now - akhir < 3600000) return;
  var hari = Utilities.formatDate(new Date(now), 'Asia/Jakarta', 'yyyy-MM-dd');
  var uji = sp.getProperty(KSB.PROP_PARITAS) !== hari;
  var h = ksbSinkron_(false);
  if (uji && Object.keys(h).every(function(k) { return k === 'tampil' || h[k] !== 'gagal'; })) {
    if (ksbParitas_()) sp.setProperty(KSB.PROP_PARITAS, hari);
  }
}

// Editor: salin paksa lalu uji kesamaan sekarang.
function keuSupabaseUji() {
  var s = ksbSinkron_(true), p = ksbParitas_();
  Logger.log(JSON.stringify({ salin: s, paritas: p }));
  return { salin: s, paritas: p };
}

// ---------- K3: antrean penulisan dari Supabase (keu_tulis) -> Spreadsheet ----------
// Fungsi tulis yang sama dengan jalur Apps Script (keuBayarInti_, keuKerInti_, keuTfPutusInti_): catatan aktivitas, notifikasi,
// aktivasi QR, referral ikut berjalan. Aman diulang (ID dari Supabase diperiksa dulu). kotor=true: penulisan Apps Script akan menyusul.
function ksbAntrean_(kotor) {
  try {
    if (!pndRahasia_()) return 0;
    var r = bljRpc_('keu_antrean_ambil', { p_kotor: !!kotor });
    if (!r || r.kode !== 200 || !Array.isArray(r.data) || !r.data.length) return 0;
    var hasil = [], lock = LockService.getScriptLock();
    lock.waitLock(25000);
    try {
      r.data.forEach(function(x) {
        try { in2KeuJalanSendiri_(function() { ksbTerapkan_(x); }); hasil.push({ id: x.id, ok: true }); }   // Rancangan 03a: per butir, sekaligus
        catch (e) {
          var g = String(e && e.message || e);
          hasil.push({ id: x.id, ok: false, galat: g });
          try { catat_('Sistem', '-', (x.data && x.data.olehNama) || '-', 'Antrean keuangan gagal', x.jenis + ' ' + x.id + ' ' + x.idTagihan + ' ' + x.idWb + ' ' + x.jumlah + ': ' + g, 'PERIKSA'); } catch (eC) {}
          try { pmlCatatGalat_('server', 'ksbAntrean_', x.id + ': ' + g, e && e.stack, '', ''); } catch (eL) {}
        }
      });
      try { SpreadsheetApp.flush(); } catch (eF) {}
    } finally { lock.releaseLock(); }
    var s = bljRpc_('keu_antrean_selesai', { p_hasil: hasil });
    if (!(s && s.kode === 200)) bljRpc_('keu_antrean_selesai', { p_hasil: hasil });
    return hasil.length;
  } catch (e2) {
    try { pmlCatatGalat_('server', 'ksbAntrean_', String(e2 && e2.message || e2), e2 && e2.stack, '', ''); } catch (eL2) {}
    return 0;
  }
}
function in2KeuJalanSendiri_(kerja) { return typeof in2KeuAtomik_ === 'function' ? in2KeuAtomik_(kerja, true) : kerja(); }
function ksbTerapkan_(x) {
  var d = x.data || {}, p = { id: x.olehId, nama: d.olehNama || 'Petugas', peran: d.olehPeran || 'Bendahara' };
  if (x.jenis === 'bayar') {
    if (keuSemua_().some(function(t) { return t.id === x.id; })) return;
    keuBayarInti_(p, { idTagihan: x.idTagihan, idWb: x.idWb, jumlah: x.jumlah, tanggal: d.tanggal, akun: d.akun, catatan: d.catatan }, { id: x.id, tanpaKunci: true });
  } else if (x.jenis === 'keringanan') {
    var t = absBaca_(KEU.TAB_KER, KEU.HDR_KER);
    for (var i = 1; i < t.v.length; i++) if (sTeks_(absNilai_(t, t.v[i], 'ID')).trim() === x.id) return;
    keuKerInti_(p, { idTagihan: x.idTagihan, idWb: x.idWb, jumlah: x.jumlah, alasan: d.alasan }, { id: x.id });
  } else if (x.jenis === 'tf_terima' || x.jenis === 'tf_tolak') {
    var tf = ksTfBaca_().data.filter(function(y) { return y.id === String(d.idTf); })[0];
    if (!tf) throw new Error('Pengajuan transfer tidak ditemukan.');
    if (tf.status !== 'Menunggu') {
      if ((x.jenis === 'tf_terima' && tf.status === 'Diterima' && tf.idTransaksi === x.id) || (x.jenis === 'tf_tolak' && tf.status === 'Ditolak')) return;
      throw new Error('Pengajuan ini sudah ' + tf.status + '.');
    }
    keuTfPutusInti_(p, d.idTf, x.jenis === 'tf_terima', d.catatan, d.akun, { idTrx: x.id, tanpaKunci: true });
  } else if (x.jenis === 'trx') {   // Tahap 2: catat transaksi umum
    if (keuSemua_().some(function(t) { return t.id === x.id; })) return;
    keuSimpanInti_(p, d, { id: x.id, tanpaKunci: true });
  } else if (x.jenis === 'batal') {   // Tahap 2: batal transaksi (id antrean = 'batal:' + ID transaksi)
    var idB = String(d.idTrx || ''), o = keuSemua_().filter(function(t) { return t.id === idB; })[0];
    if (!o) throw new Error('Transaksi tidak ditemukan.');
    if (o.status === 'Dibatalkan') return;
    keuBatalInti_(p, idB, d.alasan);
  } else throw new Error('Jenis antrean tidak dikenal: ' + x.jenis);
}
// Dari doPost sebelum fungsi dijalankan.
function ksbSebelumFn_(fn) {
  if (!fn || fn === KSB.FN_ANTREAN || !KSB.POLA_BACA.test(fn)) return;
  var tulis = KSB.POLA_KOTOR.test(fn) && ((typeof SHEET_MEMO_TULIS !== 'undefined' && SHEET_MEMO_TULIS.test(fn)) || KSB.TULIS_LAIN[fn] === 1);
  ksbAntrean_(tulis);
}
// Aplikasi staf memanggil ini (tanpa menunggu) setelah keu_tulis berhasil, supaya Spreadsheet segera menyusul.
function waStafKeuAntreanProses(token) {
  stafDariToken_(token);
  return { diproses: ksbAntrean_(false) };
}
