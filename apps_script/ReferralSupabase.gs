// ============================================================================
// v1.122.0: KREDIT SALDO PROMOTOR DIHITUNG DI SUPABASE (rf_daftar, rf_kredit, rf_aturan)
// Aturan (berlaku untuk pendaftaran lewat link):
// - Pembayaran pendaftar digabung lalu dialokasikan: biaya pendaftaran dulu, sisanya biaya pendidikan.
// - Biaya pendaftaran lunas -> cashback + selisih di atas biaya resmi (tidak berubah).
// - Biaya pendidikan (bila dikenakan: usia > 21 pada tahun daftar, atau usia <= 21 dan mendaftar setelah Agustus):
//     promotor memakai biaya bawaan -> n% dari setiap pembayaran biaya pendidikan (n diatur Admin, bawaan 10%);
//     promotor memasang biaya di atas bawaan -> tanpa n%, hanya selisih di atas bawaan (pembayaran menutup bawaan dulu).
// - Kredit bertahap setiap ada pembayaran. Supabase menghitung; Apps Script hanya menyalin kredit ke tab REFERRAL SALDO
//   (ID kredit = ID baris SALDO, aman diulang) dan mengirim notifikasi.
// - Kredit lama Apps Script (sebelum v1.122.0) tidak dihitung ulang: penanda SALDO DIKREDIT.sb = keadaan sebelum migrasi.
// ============================================================================
var RFSB = {
  JENIS: { cashback: 'Cashback', selisih_daftar: 'Selisih biaya', persen_didik: 'Bonus pendidikan', selisih_didik: 'Selisih biaya' },
  PROP_SIDIK: 'RFSB_SIDIK', PROP_TARIK: 'RFSB_TARIK_MS', CACHE_PERSEN: 'rfsb_persen'
};

function rlPaketX_(x) {
  return rlPaket_(x['PROGRAM']) || (function() {
    try { return rlPaket_((indRef_().program.filter(function(p) { return p.id === x['PROGRAM']; })[0] || {}).nama); } catch (e) { return ''; }
  })();
}

// Baris rf_daftar dari baris REFERRAL DAFTAR. tag: hasil rlTagihanRinci_ (opsional) -> jumlah dibayar menurut Spreadsheet.
function rfSbBaris_(x, tag, kred) {
  var at = rlAturan_(), paket = rlPaketX_(x);
  kred = kred || rlJson_(x['SALDO DIKREDIT'], {});
  var sb = kred.sb || null, biayaDidik = Number(x['BIAYA PENDIDIKAN']) || 0;
  var wajib = x['WAJIB PENDIDIKAN'] === 'Ya' && biayaDidik > 0;
  var bawaan = wajib ? (at.didik[paket] || biayaDidik) : 0;   // paket tak dikenal: anggap biaya bawaan (bukan selisih)
  var o = {
    id: x['ID'], promotorKunci: x['PROMOTOR KUNCI'], promotorNama: x['PROMOTOR NAMA'], nama: x['NAMA'], program: x['PROGRAM'], paket: paket,
    idWb: x['ID WB'] || '', tagDaftar: x['ID TAG DAFTAR'] || '', tagDidik: x['ID TAG PENDIDIKAN'] || '',
    biayaDaftar: Number(x['BIAYA DAFTAR']) || 0, biayaDidik: biayaDidik, bawaanDidik: bawaan, wajib: wajib,
    lamaDaftar: sb ? !!sb.daftar : !!kred.daftar, lamaDidik: sb ? !!sb.pendidikan : !!kred.pendidikan, laporDaftar: 0, laporDidik: 0
  };
  (tag || []).forEach(function(t) { if (t.jenis === 'daftar') o.laporDaftar = Number(t.dibayar) || 0; else o.laporDidik = Number(t.dibayar) || 0; });
  return o;
}

// Kirim baris ke Supabase, hitung, salin kredit baru ke Spreadsheet. null bila Supabase tidak terjangkau.
function rfSbKirim_(rows) {
  var at = rlAturan_();
  var r = bljRpc_('rf_set', { p_baris: rows, p_aturan: { cashback: at.cashback, resmiDaftar: at.resmiDaftar } });
  if (!(r && r.kode === 200 && r.data)) {
    try { pmlCatatGalat_('server', 'rfSbKirim_', 'HTTP ' + (r && r.kode) + ' ' + JSON.stringify(r && r.data).slice(0, 300), '', '', ''); } catch (eL) {}
    return null;
  }
  rfSbCermin_(r.data.kredit || []);
  return r.data;
}

// Kredit dari Supabase -> tab REFERRAL SALDO + notifikasi promotor, lalu tandai selesai.
function rfSbCermin_(list) {
  if (!list || !list.length) return 0;
  var lock = LockService.getDocumentLock();
  if (!lock.tryLock(20000)) return 0;   // dicoba lagi pada putaran berikutnya
  var ids = [], per = {}, n = 0;
  try {
    in2KunciMulai_();   // Rancangan 04: baca segar; tulisan referral/pendaftaran (dan keuangan) tersimpan sebelum kunci dilepas
    var ada = {};
    rfBaca_('SALDO').forEach(function(s) { ada[s['ID']] = true; });
    list.forEach(function(k) {
      if (!k || !k.id) return;
      if (!ada[k.id]) {
        rfTambah_('SALDO', { 'ID': k.id, 'WAKTU': rfWaktu_(), 'PROMOTOR KUNCI': k.promotorKunci, 'PROMOTOR NAMA': k.promotorNama, 'JENIS': RFSB.JENIS[k.komponen] || 'Bonus',
          'JUMLAH': Number(k.jumlah) || 0, 'REF': k.idDaftar, 'KETERANGAN': String(k.keterangan || '').slice(0, 300) });
        ada[k.id] = true; n++;
        var p = per[k.promotorKunci] || (per[k.promotorKunci] = { total: 0, isi: [] });
        p.total += Number(k.jumlah) || 0; p.isi.push(k.keterangan + ': ' + honRp_(Number(k.jumlah) || 0));
        try { catat_('Sistem', '-', 'Referral', 'Kredit saldo promotor (Supabase)', k.promotorNama + ' · ' + k.keterangan + ' · ' + k.jumlah, 'OK'); } catch (eC) {}
      }
      ids.push(k.id);
    });
    try { SpreadsheetApp.flush(); } catch (eF) {}
  } catch (eKunci) { in2KunciGagal_(); throw eKunci; } finally { try { in2KunciSelesai_(); } finally { lock.releaseLock(); } }
  Object.keys(per).forEach(function(kunci) {
    try { rfNotif_(kunci, 'Saldo bertambah ' + honRp_(per[kunci].total), per[kunci].isi.join('\n').slice(0, 500)); } catch (eN) {}
  });
  var s = bljRpc_('rf_kredit_selesai', { p_id: ids });
  if (!(s && s.kode === 200)) bljRpc_('rf_kredit_selesai', { p_id: ids });
  return n;
}

// Ambil kredit yang belum tersalin (Supabase menghitung ulang dulu dari salinan keuangan terbaru).
function rfSbTarik_() {
  var r = bljRpc_('rf_kredit_ambil', {});
  if (!(r && r.kode === 200 && r.data)) return 'gagal';
  PropertiesService.getScriptProperties().setProperty(RFSB.PROP_TARIK, String(Date.now()));
  try { CacheService.getScriptCache().put(RFSB.CACHE_PERSEN, String(r.data.bonusPersen), 600); } catch (eC) {}
  return rfSbCermin_(r.data.kredit || []);
}

// Dari ksbSinkron_: kirim pendaftaran link yang sudah punya tagihan (bila berubah), tarik kredit bila keuangan berubah / tiap 30 menit.
function rfSbSinkron_(keuBerubah) {
  if (!pndRahasia_()) return 'tanpa rahasia';
  var sp = PropertiesService.getScriptProperties(), hasil = {};
  var rows = rfBaca_('DAFTAR').filter(function(x) { return x['SUMBER'] === 'Link' && x['ID WB'] && x['ID WB'] !== '-' && x['ID TAG DAFTAR']; })
    .map(function(x) { return rfSbBaris_(x, null, null); });
  var at = rlAturan_(), sd = aisSidik_(JSON.stringify(rows) + '|' + at.cashback + '|' + at.resmiDaftar + '|' + JSON.stringify(at.didik));
  if (sp.getProperty(RFSB.PROP_SIDIK) !== sd) {
    var k = rfSbKirim_(rows);
    if (k) { sp.setProperty(RFSB.PROP_SIDIK, sd); hasil.kirim = rows.length; } else hasil.kirim = 'gagal';
  }
  var akhir = Number(sp.getProperty(RFSB.PROP_TARIK) || 0);
  if (keuBerubah || Date.now() - akhir > 30 * 60000) hasil.tarik = rfSbTarik_();
  return hasil;
}

// n% untuk tampilan (cache 10 menit).
function rfSbPersen_() {
  var c = CacheService.getScriptCache(), v = null;
  try { v = c.get(RFSB.CACHE_PERSEN); } catch (e) {}
  if (v !== null && v !== '' && !isNaN(Number(v))) return Number(v);
  var r = bljRpc_('rf_persen', {});
  var n = (r && r.kode === 200 && r.data && typeof r.data.bonusPersen === 'number') ? r.data.bonusPersen : 10;
  try { c.put(RFSB.CACHE_PERSEN, String(n), 600); } catch (e2) {}
  return n;
}

// Editor: kirim semua + tarik sekarang.
function rfSupabaseSekarang() {
  PropertiesService.getScriptProperties().deleteProperty(RFSB.PROP_SIDIK);
  var h = rfSbSinkron_(true);
  Logger.log(JSON.stringify(h));
  return h;
}
