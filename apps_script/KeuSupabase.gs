// ============================================================================
// K1 (v1.105.0): CERMIN KEUANGAN DI SUPABASE + UJI KESAMAAN HARIAN
// - Empat tabel (WARGA BELAJAR, TAGIHAN, TRANSAKSI, KERINGANAN TAGIHAN) disalin utuh ke keu_* bila isinya berubah
//   (sidik MD5 per tabel), dari bljPemicu: tiap putaran pukul 05-22 WIB, selain itu paling sering tiap jam.
// - Sekali sehari: hasil keuRinci_ Apps Script untuk SEMUA tagihan dibandingkan dengan rumus SQL (private.keu_rinci)
//   -> tabel keu_paritas. Aplikasi belum membaca data ini; K2 baru memakainya setelah selisih nol beberapa hari.
// - Spreadsheet tetap sumber utama. Editor: keuSupabaseUji() = salin paksa + uji kesamaan sekarang.
// ============================================================================
var KSB = { PROP_SIDIK: 'KSB_SIDIK_', PROP_AKHIR: 'KSB_AKHIR_MS', PROP_PARITAS: 'KSB_PARITAS_TGL' };

function ksbData_() {
  var wb = keuWbSemua_().map(function(w) { return { id: w.id, nisn: w.nisn, nama: w.nama, idRombel: w.idRombel, namaRombel: w.namaRombel, program: w.program, aktif: !!w.aktif, calon: !!w.calon }; });
  var tag = keuTagSemua_().data.map(function(t) { return { id: t.id, nama: t.nama, kategori: t.kategori, jumlah: t.jumlah, sasaran: t.sasaran, nilaiSasaran: t.nilaiSasaran,
    jatuhTempo: t.jatuhTempo, keterangan: t.keterangan, tahun: t.tahun, aktif: !!t.aktif, dibuatOleh: t.dibuatOleh }; });
  var trx = keuSemua_().map(function(x) { var o = {}; Object.keys(x).forEach(function(k) { if (k !== 'baris') o[k] = x[k]; }); return o; });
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
  var sp = PropertiesService.getScriptProperties(), d = ksbData_(), hasil = {};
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
  sp.setProperty(KSB.PROP_AKHIR, String(Date.now()));
  return hasil;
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
  var siang = jam >= 5 && jam <= 22;
  if (!siang && now - akhir < 3600000) return;
  var hari = Utilities.formatDate(new Date(now), 'Asia/Jakarta', 'yyyy-MM-dd');
  var uji = sp.getProperty(KSB.PROP_PARITAS) !== hari;
  var h = ksbSinkron_(false);
  if (uji && Object.keys(h).every(function(k) { return h[k] !== 'gagal'; })) {
    if (ksbParitas_()) sp.setProperty(KSB.PROP_PARITAS, hari);
  }
}

// Editor: salin paksa lalu uji kesamaan sekarang.
function keuSupabaseUji() {
  var s = ksbSinkron_(true), p = ksbParitas_();
  Logger.log(JSON.stringify({ salin: s, paritas: p }));
  return { salin: s, paritas: p };
}
