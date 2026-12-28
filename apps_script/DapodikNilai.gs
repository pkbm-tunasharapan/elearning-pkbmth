// ============================================================================
// KIRIM NILAI KE DAPODIK (v1.196.0): nilai akhir rapor -> Pengetahuan dan Keterampilan (diisi SAMA) di Dapodik komputer sekolah.
// - Server tidak bisa menjangkau Dapodik (localhost). Admin menyiapkan paket satu rombel di sini; alat tool/dapodik mengambilnya sekali
//   dengan kunci perangkat, menampilkan ringkasan, dan baru menulis ke Web Service Dapodik setelah operator mengetik KIRIM.
// - Kunci perangkat hanya bisa mengambil paket yang baru disiapkan admin (30 menit, sekali ambil), bukan nilai lain.
// - v1.197.1: nilai yang masih sementara (komponen belum lengkap) IKUT dikirim; jumlahnya hanya diberitahukan. Nilai di TH.E-Course tidak diubah.
// ============================================================================
var DPN = { PROP: 'DAPODIK_NILAI', CK: 'dapodik_nilai_paket', UMUR: 1800, MAKS: 95000, LAPOR_MENIT: 180 };

function dpnAtur_() {
  try { return JSON.parse(PropertiesService.getScriptProperties().getProperty(DPN.PROP) || '{}') || {}; } catch (e) { return {}; }
}
function dpnSimpanAtur_(a) { PropertiesService.getScriptProperties().setProperty(DPN.PROP, JSON.stringify(a)); }

// {idWb|kodeMapel: true} untuk nilai akhir yang belum lengkap pada semester berjalan. Semester yang sudah lewat dianggap final.
function dpnSementara_(idRombel, per, kode) {
  var kini = nilPeriode_(), out = {};
  if (per.tahun !== kini.tahun || per.semester !== kini.semester) return out;
  var k = nilKtx_(kini);   // v1.197.1: periode utuh (smt, dari, sampai); tanpa itu nilai ujian online tidak terbaca
  nilKelasRapor_(idRombel).forEach(function(kl) {
    if (!kode[kl.kodeMapel]) return;
    nilRekapKelas_(k, kl).forEach(function(x) { if (x.akhir !== null && !x.lengkap) out[x.idWb + '|' + kl.kodeMapel] = true; });
  });
  return out;
}

// daftarKode: kode mapel TH.E-Course yang dikirim, atau kode gabungan "INF+700201090" untuk mapel Dapodik yang mengambil nilai mapel setara.
// Hanya mapel berstatus cocok/setara dan siswa yang rombelnya sama di Dapodik.
function waAdminDapodikNilaiSiapkan(token, idRombel, daftarKode) {
  var p = wajibAdmin_(token), d = dpmKiriman_(), pilih = {};
  idRombel = String(idRombel || '');
  (Array.isArray(daftarKode) ? daftarKode : []).forEach(function(k) { pilih[String(k)] = true; });
  if (!dpkKirimAtur_().sidik) throw new Error('Kunci pengiriman Dapodik belum dibuat. Buat dulu di menu Impor Dapodik.');
  var per = d.mp && dpmPeriode_(d.mp.semester);
  if (!per || !d.mp.rombel) throw new Error('Mapel Dapodik belum ditarik. Tekan Tarik dari Dapodik dulu.');
  var rb = dpmBanding_(absKelas_(''), d.mp.rombel, dpmPasangan_()).rombel.filter(function(r) { return r.id === idRombel; })[0];
  if (!rb) throw new Error('Rombel tidak ditemukan.');
  var mapel = rb.mapel.filter(function(m) { return m.status === 'cocok'; }).map(function(m) { return { kode: m.kode, sumber: m.kode, nama: m.nama, dapodik: m.dapodik }; })
    .concat(rb.setara.map(function(m) { return { kode: m.kode, sumber: m.sumber, nama: m.nama + ' (nilai dari ' + m.namaSumber + ')', dapodik: m.dapodik }; }))
    .filter(function(m) { return pilih[m.kode] && m.dapodik.id && m.dapodik.rombelId; });
  if (!mapel.length) throw new Error('Tidak ada mapel yang siap dikirim.');

  var s = dpkDataSim_(), idx = dpkIndeks_(s.sim), diDapodik = {}, ganda = {};
  (d.pd || []).forEach(function(x) {
    var w = dpkCari_(idx, x);
    if (!w || dpmRombel_(x.rombel) !== dpmRombel_(rb.nama)) return;
    if (diDapodik[w.id]) ganda[w.id] = true; else diDapodik[w.id] = x;
  });
  var l = waStafLeger(token, { idRombel: idRombel, tahun: per.tahun, semester: per.semester }), nilai = {};
  l.wb.forEach(function(w) { nilai[w.idWb] = w.nilai; });
  var sumber = {};
  mapel.forEach(function(m) { sumber[m.sumber] = true; });
  var sem = dpnSementara_(idRombel, per, sumber), siswa = [], tanpaDapodik = [];
  var hit = mapel.map(function(m) { return { kode: m.kode, nama: m.nama, dapodik: m.dapodik.nama, rombel: m.dapodik.rombel || rb.nama, siap: 0, kosong: 0, sementara: 0 }; });
  s.sim.forEach(function(w) {
    if (w.rombel !== idRombel || (w.status && w.status !== 'Aktif')) return;
    var x = diDapodik[w.id];
    if (!x || ganda[w.id]) { tanpaDapodik.push(w.nama); return; }
    var ada = false, n = mapel.map(function(m, i) {
      var v = (nilai[w.id] || {})[m.sumber];
      if (typeof v !== 'number' || !(v >= 0 && v <= 100)) { hit[i].kosong++; return null; }
      if (sem[w.id + '|' + m.sumber]) hit[i].sementara++;   // bagian dari 'siap'
      hit[i].siap++; ada = true; return v;
    });
    if (ada) siswa.push({ nisn: x.nisn || '', nama: x.nama, tgl: x.tgl || '', n: n });
  });
  var total = hit.reduce(function(a, h) { return a + h.siap; }, 0);
  if (!total) throw new Error('Belum ada nilai akhir yang siap dikirim untuk mapel ini.');
  var id = Utilities.getUuid(), waktu = absWaktu_();
  var isi = JSON.stringify({ ada: true, id: id, semester: d.mp.semester, rombel: rb.nama, oleh: p.nama, kkm: Number(l.aturan && l.aturan.kkm) || 0,
    mapel: mapel.map(function(m) { return { kode: m.kode, nama: m.nama, rombelId: m.dapodik.rombelId, pembelajaranId: m.dapodik.id, kodeDapodik: m.dapodik.kode }; }), siswa: siswa });
  if (isi.length > DPN.MAKS) throw new Error('Nilai terlalu banyak untuk sekali kirim. Pilih lebih sedikit mapel.');
  dpkKirimKunci_(function() {
    var a = dpnAtur_();
    a.paket = { id: id, idRombel: idRombel, rombel: rb.nama, oleh: p.nama, ms: Date.now(), kode: mapel.map(function(m) { return m.kode; }) };
    CacheService.getScriptCache().put(DPN.CK, isi, DPN.UMUR);
    dpnSimpanAtur_(a);
  });
  catat_(p.peran, '', p.nama, 'Siapkan nilai Dapodik', rb.nama + ': ' + total + ' nilai, ' + mapel.length + ' mapel', 'OK');
  return { id: id, rombel: rb.nama, waktu: waktu, periode: per, siswa: siswa.length, nilai: total, mapel: hit, tanpaDapodik: tanpaDapodik.sort() };
}

function dpnKunci_(kunci) {
  kunci = String(kunci || '');
  if (!DPKK.POLA.test(kunci) || dpkKirimAtur_().sidik !== sha256_(kunci)) throw new Error('Kunci pengiriman Dapodik tidak berlaku. Buat kunci baru di menu Impor Dapodik.');
}

// Dipanggil alat. Paket langsung dihapus dari server setelah diambil.
function waDapodikNilaiAmbil(kunci) {
  dpnKunci_(kunci);
  return dpkKirimKunci_(function() {
    var c = CacheService.getScriptCache(), a = dpnAtur_(), d = null;
    try { d = JSON.parse(c.get(DPN.CK) || 'null'); } catch (e) {}
    c.remove(DPN.CK);
    return d && a.paket && a.paket.id === d.id ? d : { ada: false };
  });
}

// Dipanggil alat setelah selesai atau dibatalkan. hasil: {batal, pesan, mapel: [{kode, baru, ubah, sama, gagal, lewat}]}. Hanya jumlah, tanpa nama siswa.
function waDapodikNilaiLapor(kunci, id, hasil) {
  dpnKunci_(kunci);
  hasil = hasil && typeof hasil === 'object' ? hasil : {};
  return dpkKirimKunci_(function() {
    var a = dpnAtur_(), pk = a.paket;
    if (!pk || pk.id !== String(id || '') || Date.now() - pk.ms > DPN.LAPOR_MENIT * 60000) throw new Error('Pengiriman nilai ini tidak dikenali atau sudah terlalu lama.');
    var x = { id: pk.id, waktu: absWaktu_(), oleh: pk.oleh, mapel: 0, baru: 0, ubah: 0, sama: 0, gagal: 0, lewat: 0, batal: hasil.batal === true, pesan: String(hasil.pesan || '').slice(0, 200) };
    (Array.isArray(hasil.mapel) ? hasil.mapel : []).slice(0, DPM.MAKS_MAPEL).forEach(function(m) {
      if (!m || pk.kode.indexOf(String(m.kode)) < 0) return;
      x.mapel++;
      ['baru', 'ubah', 'sama', 'gagal', 'lewat'].forEach(function(k) { x[k] += Math.min(1000, Math.max(0, Math.round(Number(m[k]) || 0))); });
    });
    a.hasil = a.hasil || {};
    a.hasil[pk.idRombel] = x;
    var urut = Object.keys(a.hasil).sort(function(m, n) { return a.hasil[n].waktu < a.hasil[m].waktu ? -1 : 1; });
    urut.slice(20).forEach(function(k) { delete a.hasil[k]; });   // batas ukuran Script Property
    delete a.paket;
    dpnSimpanAtur_(a);
    catat_('Sistem', '', pk.oleh, 'Kirim nilai ke Dapodik', pk.rombel + ': ' + (x.batal ? 'dibatalkan' : x.baru + ' baru, ' + x.ubah + ' diganti, ' + x.sama + ' sudah sama, ' + x.gagal + ' gagal, ' + x.lewat + ' dilewati'), x.gagal ? 'SEBAGIAN' : 'OK');
    return { diterima: true };
  });
}

// Hasil pengiriman terakhir tiap rombel: {idRombel: {...}}
function waAdminDapodikNilaiBaca(token) {
  wajibAdmin_(token);
  return dpnAtur_().hasil || {};
}
