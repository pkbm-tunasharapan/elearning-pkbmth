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
  POLA_KOTOR: /Keu|Tagihan|Honor|Aqr|VaCustom|MasaBayar|SiswaBayar|SiswaCekBayar|Ref(Bayar|CekBayar|Verif|Tarik|Kembali|Konfirmasi)|StafInduk|SamakanInduk|AdminSiswaTerapkan|SinkronSiswaTerapkan|Pengguna/,   // v1.105.0: sempit - jangan login/profil siswa
  // penulis keuangan yang namanya tidak cocok dengan SHEET_MEMO_TULIS
  TULIS_LAIN: { waStafTagihanKeringanan: 1, waStafTagihanAktif: 1, waRefKonfirmasiTeruskan: 1, waStafVaCustomCek: 1 } };

function ksbData_(c) {
  c = c || {};
  var wb = (c.wbs || keuWbSemua_()).map(function(w) { return { id: w.id, nisn: w.nisn, nama: w.nama, idRombel: w.idRombel, namaRombel: w.namaRombel, program: w.program, aktif: !!w.aktif, calon: !!w.calon }; });
  var tag = (c.tags || keuTagSemua_().data).map(function(t) { return { id: t.id, nama: t.nama, kategori: t.kategori, jumlah: t.jumlah, sasaran: t.sasaran, nilaiSasaran: t.nilaiSasaran,
    jatuhTempo: t.jatuhTempo, keterangan: t.keterangan, tahun: t.tahun, aktif: !!t.aktif, dibuatOleh: t.dibuatOleh }; });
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
  try { hasil.tampil = ksbTampilKirim_(c, mulai, paksa); }
  catch (eT) { hasil.tampil = 'gagal'; try { pmlCatatGalat_('pemicu', 'ksbTampil_', String(eT && eT.message || eT), eT && eT.stack, '', ''); } catch (eL) {} }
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
    if (r.lihat) out[String(u.id)] = [true, !!r.catat];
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
  t.konfig = { online: c.online, metode: c.metode, rekening: c.rekening, lembaga: c.lembaga, akun: bersama.akun, onlineAktif: bersama.onlineAktif, metodeStaf: bersama.metode };
  t.staf = ksbStaf_();
  return { tampil: t, akun: akun };
}
function ksbTampilKirim_(c, mulai, paksa) {
  var x = ksbTampil_(c), sp = PropertiesService.getScriptProperties();
  var s = JSON.stringify(x), sd = aisSidik_(s);
  var r = (!paksa && sp.getProperty(KSB.PROP_TAMPIL) === sd)
    ? bljRpc_('keu_detak', { p_mulai: mulai })
    : bljRpc_('keu_tampil_set', { p_tampil: x.tampil, p_akun: x.akun, p_sidik: sd, p_mulai: mulai });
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
  if (!ok || !fn || !KSB.POLA_KOTOR.test(fn)) return;
  var tulis = (typeof SHEET_MEMO_TULIS !== 'undefined' && SHEET_MEMO_TULIS.test(fn)) || KSB.TULIS_LAIN[fn] === 1;
  if (!tulis) return;
  ksbKotor_();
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
