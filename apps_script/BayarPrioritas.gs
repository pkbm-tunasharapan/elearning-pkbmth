// ============================================================================
// JADWAL BIAYA PER SISWA & PEMBAYARAN GABUNGAN DENGAN PRIORITAS (v1.142.0)
// - Jadwal biaya: setiap item (pendaftaran, aktivasi QR, biaya pendidikan, UTS/UAS tiap semester, UPK kelas akhir)
//   beserta KAPAN dibayar. Tanggal ujian tahun berjalan dari masa ujian yang ditetapkan / draft kalender akademik;
//   tahun berikutnya perkiraan (tanggal kalender digeser per tahun). Dipakai Rincian Biaya & email pendaftar diterima.
// - Tagihan mandiri per siswa: siswa dapat membayar beberapa tagihan dengan SATU transfer.
//     * Lunasi seluruhnya: tagihan ujian yang belum terbit (sampai kelas akhir) dibuat atas nama siswa itu
//       (kategori biaya standar + kunci tahun|semester -> tidak ditagih ulang oleh Biaya Standar otomatis).
//     * Bayar sebagian: dibagi otomatis menurut prioritas
//       1 Biaya pendaftaran · 2 Aktivasi QR ID Card · 3 Biaya pendidikan · 4 Biaya ujian yang sudah terlewati
//       (tagihan lain yang sudah jatuh tempo ikut di sini) · 5 Biaya ujian yang akan datang · 6 tagihan lain.
//   Satu baris TAGIHAN TRANSFER per tagihan (bukti sama, kode gabungan GB-… di catatan) -> verifikasi bendahara seperti biasa.
// ============================================================================
var BP = {
  LABEL: { 1: 'Biaya pendaftaran', 2: 'Aktivasi QR ID Card', 3: 'Biaya pendidikan', 4: 'Biaya ujian yang sudah terlewati', 5: 'Biaya ujian yang akan datang', 6: 'Tagihan lain' },
  KAT_UJIAN: { BSUTS: 1, BSUAS: 1, BSUPK: 1, ASM: 1 },
  MAKS_RINCI: 40
};
if (typeof API_FLUTTER !== 'undefined' && API_FLUTTER && API_FLUTTER.TAMBAHAN) {
  ['waSiswaTagihanAlokasi', 'waSiswaBayarGabungan'].forEach(function(f) { API_FLUTTER.TAMBAHAN[f] = true; });
}

// ---------- prioritas ----------
function bpUjianJenis_(kat, nama) {
  kat = String(kat || ''); nama = String(nama || '');
  if (kat === 'BSUTS') return 'UTS';
  if (kat === 'BSUAS') return 'UAS';
  if (kat === 'BSUPK') return 'UPK';
  if (BS.POLA.UPK.test(nama)) return 'UPK';
  if (BS.POLA.UTS.test(nama)) return 'UTS';
  if (BS.POLA.UAS.test(nama)) return 'UAS';
  return BP.KAT_UJIAN[kat] ? 'UAS' : '';
}
// t: {kategori (kode), nama, jatuhTempo}; hari 'yyyy-MM-dd'
function bpPrioritas_(t, hari) {
  var kat = String(t.kategori || ''), nama = String(t.nama || '');
  if (kat === (typeof RF !== 'undefined' && RF.KAT_DAF ? RF.KAT_DAF : 'DAF') || /pendaftaran/i.test(nama)) return 1;
  if (kat === (typeof AQR !== 'undefined' ? AQR.KAT : 'AQR') || /aktivasi\s+qr/i.test(nama)) return 2;
  if (bsIsDidik_({ kategori: kat, nama: nama }) || /^BPM/i.test(kat)) return 3;
  var lewat = !t.jatuhTempo || String(t.jatuhTempo).slice(0, 10) <= hari;
  if (bpUjianJenis_(kat, nama)) return lewat ? 4 : 5;
  return lewat ? 4 : 6;
}
function bpUrut_(a, b) {
  return a.prioritas - b.prioritas || String(a.jatuhTempo || '9').localeCompare(String(b.jatuhTempo || '9')) || String(a.nama).localeCompare(String(b.nama));
}
// daftar: [{id, nama, sisa, prioritas, jatuhTempo}] (sudah urut); -> {rincian:[{id, nama, jumlah, prioritas}], lebih}
function bpAlokasi_(daftar, jumlah) {
  var sisa = Math.round(Number(jumlah) || 0), rincian = [];
  daftar.forEach(function(t) {
    var j = Math.min(sisa, Math.round(Number(t.sisa) || 0));
    if (j > 0) { rincian.push({ id: t.id, nama: t.nama, jumlah: j, prioritas: t.prioritas, muka: !!t.muka }); sisa -= j; }
  });
  return { rincian: rincian, lebih: sisa };
}

// ---------- anti tagihan ujian dobel (v1.142.0) ----------
// Siswa yang sudah punya tagihan ujian PRIBADI (kategori biaya standar, sasaran Siswa: lunasi di muka / Biaya Standar otomatis)
// tidak terkena tagihan ujian UMUM (manual: Semua / Rombel / Program / daftar siswa) untuk ujian yang sama (jenis, tahun, semester -
// aturan bsTagihanSejenis_). Bila siswa sudah membayar tagihan umum itu (dan belum membayar yang pribadi), yang pribadi dikecualikan.
// Hasil: tag.kecuali = {idWb: true}; dibaca keuKena_ dan disalin ke Supabase (keu_tagihan.kecuali) agar rumus SQL sama.
function bpKecualiPasang_(tags) {
  var cats = {};
  Object.keys(BS.KAT).forEach(function(k) { cats[BS.KAT[k]] = k; });
  var per = tags.filter(function(t) { return t.aktif && cats[t.kategori] && t.sasaran === 'Siswa' && t.nilaiSasaran; });
  if (!per.length) return tags;
  var luas = tags.filter(function(t) { return t.aktif && !cats[t.kategori] && !bsIsDidik_(t) && !/pendaftaran/i.test(t.nama) && bpUjianJenis_(t.kategori, t.nama); });
  if (!luas.length) return tags;
  var pasang = [];
  per.forEach(function(m) {
    var jenis = cats[m.kategori], k = /UJ\|(?:UTS|UAS|UPK)\|([^|]*)\|(\d)\|/.exec(m.keterangan || '');
    var tahun = k ? k[1] : m.tahun, smt = k ? Number(k[2]) : bsSmtNama_(m.nama);
    var ids = String(m.nilaiSasaran).replace(/\s+/g, '').split(',').filter(String);
    luas.forEach(function(t) {
      if (t.id !== m.id && bsTagihanSejenis_([t], jenis, tahun, smt, m.jatuhTempo).length) ids.forEach(function(id) { pasang.push([t, m, id]); });
    });
  });
  if (!pasang.length) return tags;
  var pb = null;
  try { pb = keuBayarPeta_(); } catch (e) { pb = null; }
  var ada = function(t, id) { var x = t.id + '|' + id; return !!pb && ((pb.bayar[x] || 0) + (pb.ker[x] || 0)) > 0; };
  pasang.forEach(function(p) {
    var buang = ada(p[0], p[2]) && !ada(p[1], p[2]) ? p[1] : p[0];
    (buang.kecuali = buang.kecuali || {})[p[2]] = true;
  });
  return tags;
}

// ---------- jadwal ujian per siswa ----------
function bpGeserTahun_(iso, n) {
  iso = String(iso || '').slice(0, 10);
  if (!iso || !n) return iso;
  var y = Number(iso.slice(0, 4)) + n, md = iso.slice(4);
  if (md === '-02-29' && !(y % 4 === 0 && (y % 100 !== 0 || y % 400 === 0))) md = '-02-28';
  return y + md;
}
// o: {kelas, akhir, hari, a(aturan biaya standar)} -> [{jenis, smt, tahun, kelas, tanggal, muncul, perkiraan, jumlah}]
// Hanya ujian pada/sesudah hari ini. Tahun pelajaran kalender sudah selesai -> mulai tahun berikutnya.
function bpJadwalUjian_(o) {
  var a = o.a || bsAturan_(), hari = o.hari || absHariIni_(), kelas = Number(o.kelas) || 0, akhir = Number(o.akhir) || 0;
  if (!kelas || !akhir || kelas > akhir) return [];
  var cfg = taBaca_(), label = String(cfg.label || absSim_().tahun || ''), th0 = Number(label.slice(0, 4)) || Number(hari.slice(0, 4));
  var nSmt = Math.min(2, cfg.jumlahSemester || 2), geser = 0;
  var kal = function(smt, sesi) { try { return sesi ? taInfo_(cfg, smt, sesi, 0).mulaiIso : ''; } catch (e) { return ''; } };
  try { var selesai = taInfo_(cfg, nSmt, cfg.sesiPerSemester, 0).selesaiIso; if (selesai && hari > selesai) geser = 1; } catch (e0) {}
  // masa ujian yang ditetapkan (tahun berjalan): tanggal mulai paling awal per jenis|semester
  var masa = {};
  try {
    muSemua_().filter(function(m) { return m.status === 'Ditetapkan' && m.dari; }).forEach(function(m) {
      var k = m.jenis + '|' + (m.jenis === 'UPK' ? nSmt : Number(m.smt));
      if (!masa[k] || String(m.dari) < masa[k]) masa[k] = String(m.dari).slice(0, 10);
    });
  } catch (e1) {}
  var out = [];
  var tambah = function(jenis, smt, sesi, y, k) {
    var n = y + geser, tgl = n === 0 ? (masa[jenis + '|' + smt] || kal(smt, sesi)) : bpGeserTahun_(kal(smt, sesi), n);
    if (tgl && tgl < hari) return;
    var jml = Number(a[jenis.toLowerCase()]) || 0;
    if (!jml) return;
    out.push({ jenis: jenis, smt: smt, tahun: (th0 + n) + '/' + (th0 + n + 1), kelas: k, tanggal: tgl, muncul: tgl ? bsTglTambah_(tgl, -Number(a.hariSebelum || 6)) : '',
      perkiraan: n > 0 || !tgl || !masa[jenis + '|' + smt], jumlah: jml });
  };
  for (var y = 0, k = kelas; k <= akhir; y++, k++) {
    for (var s = 1; s <= nSmt; s++) {
      if (s <= Number(a.utsPerTahun)) tambah('UTS', s, cfg.uts, y, k);
      if (s <= Number(a.uasPerTahun)) tambah('UAS', s, cfg.uas, y, k);
    }
    if (k === akhir) tambah('UPK', nSmt, cfg.upk || 0, y, k);
  }
  return out.sort(function(x, z) { return String(x.tanggal || '9').localeCompare(String(z.tanggal || '9')); });
}
function bpNamaUjian_(u) { return (u.jenis === 'UPK' ? 'Biaya UPK' : 'Biaya ' + u.jenis + ' Semester ' + u.smt) + ' ' + u.tahun; }
function bpKapanUjian_(u) {
  if (!u.tanggal) return 'Menjelang ' + u.jenis + ' (tanggal mengikuti kalender akademik)';
  return 'Ditagih mulai ' + rlTglIndo_(u.muncul) + ', paling lambat ' + rlTglIndo_(u.tanggal) + (u.perkiraan ? ' (perkiraan)' : '');
}

// ---------- jadwal biaya pendaftar (Rincian Biaya & email) ----------
// x: baris REFERRAL DAFTAR yang sudah disetujui -> {item:[{no, prioritas, uraian, kapan, jumlah}], total, totalAwal}
function bpJadwalPendaftar_(x) {
  var a = bsAturan_(), hari = absHariIni_(), tag = rlTagihanRinci_(x), item = [];
  var daf = tag.filter(function(t) { return t.jenis === 'daftar'; })[0], dik = tag.filter(function(t) { return t.jenis === 'pendidikan'; })[0];
  if (daf) item.push({ prioritas: 1, uraian: 'Biaya pendaftaran (wajib lunas)', kapan: 'Paling lambat ' + rlTglIndo_(daf.jatuhTempo), jumlah: daf.jumlah });
  var aqr = null;
  try { aqr = aqrTagihan_(false); } catch (eA) {}
  var jAqr = aqr ? Number(aqr.jumlah) || 0 : Number(a.aqr) || 0;
  if (jAqr > 0) item.push({ prioritas: 2, uraian: 'Aktivasi QR ID Card', kapan: 'Setelah biaya pendaftaran lunas dan akun siswa aktif, sebelum kartu dipakai untuk absensi (menu Tagihan di aplikasi)', jumlah: jAqr });
  if (dik) item.push({ prioritas: 3, uraian: 'Biaya pendidikan', kapan: dik.jatuhTempo ? 'Sesuai rencana bayar, paling lambat ' + rlTglIndo_(dik.jatuhTempo) + ' (boleh dicicil)' : 'Boleh dicicil sesuai kesepakatan', jumlah: dik.jumlah });
  var kelas = Number(x['KELAS TUJUAN']) || 0, paket = rlPaket_(x['PROGRAM']) || bsPaketKelas_(kelas);
  bpJadwalUjian_({ kelas: kelas, akhir: bsKelasAkhir_(paket), hari: hari, a: a }).forEach(function(u) {
    item.push({ prioritas: 5, uraian: bpNamaUjian_(u) + ' (kelas ' + u.kelas + ')', kapan: bpKapanUjian_(u), jumlah: u.jumlah, ujian: u });
  });
  var total = item.reduce(function(s, t) { return s + t.jumlah; }, 0);
  item.forEach(function(t, i) { t.no = i + 1; });
  return { item: item, total: total, aturan: a };
}
function bpTeksJadwal_(j) {
  return j.item.map(function(t) { return t.no + '. ' + t.uraian + ' ' + honRp_(t.jumlah) + ': ' + t.kapan + '.'; }).join('\n') +
    '\nTotal seluruhnya sampai kelas akhir: ' + honRp_(j.total) + '.';
}
function bpTeksPilihan_() {
  return 'Pilihan pembayaran: (1) LUNASI SELURUHNYA sekaligus - di aplikasi, menu Tagihan > Bayar sekaligus > Lunasi seluruhnya, termasuk biaya ujian yang akan datang; ' +
    'atau (2) BAYAR SEBAGIAN / BERTAHAP - setiap pembayaran dibagi otomatis dengan urutan: 1. Biaya pendaftaran, 2. Aktivasi QR ID Card, 3. Biaya pendidikan, ' +
    '4. Biaya ujian yang sudah terlewati, 5. Biaya ujian yang akan datang.';
}

// ---------- tagihan siswa untuk pembayaran gabungan ----------
// -> {wb, hari, tagihan:[{id, nama, kategori, sisa, jatuhTempo, prioritas, label, terkunci}], muka:[{kunci, nama, jenis, smt, tahun, tanggal, sisa, prioritas, muka:true}], ...}
function bpSiswa_(w) {
  var hari = absHariIni_(), a = bsAturan_(), tags = keuTagSemua_().data, pb = keuBayarPeta_(), tf = ksTfBaca_().data, kunci = {};
  tf.forEach(function(x) { if (x.status === 'Menunggu' && x.idWb === w.id) kunci[x.idTagihan] = true; });
  var kena = tags.filter(function(t) { return t.aktif && keuKena_(t, w); });
  var tagihan = kena.map(function(t) {
    var r = keuRinci_(t, [w], pb)[0];
    var p = bpPrioritas_(t, hari);
    return { id: t.id, nama: t.nama, kategori: t.kategori, sisa: r ? r.sisa : 0, jatuhTempo: t.jatuhTempo, prioritas: p, label: BP.LABEL[p], terkunci: !!kunci[t.id] };
  }).filter(function(t) { return t.sisa > 0; }).sort(bpUrut_);
  // ujian yang belum ditagih sampai kelas akhir (untuk "lunasi seluruhnya")
  var muka = [], kelas = bsKelas_(w.namaRombel), paket = rlPaket_(w.program) || bsPaketKelas_(kelas);
  if (w.aktif && kelas) {
    bpJadwalUjian_({ kelas: kelas, akhir: bsKelasAkhir_(paket), hari: hari, a: a }).forEach(function(u) {
      var ada = bsTagihanSejenis_(tags, u.jenis, u.tahun, u.smt, u.tanggal).some(function(t) { return t.aktif && keuKena_(t, w); });
      if (ada) return;
      muka.push({ id: 'MUKA|' + u.jenis + '|' + u.tahun + '|' + u.smt, nama: bpNamaUjian_(u), jenis: u.jenis, smt: u.smt, tahun: u.tahun, kelas: u.kelas, tanggal: u.tanggal,
        jatuhTempo: u.tanggal, perkiraan: u.perkiraan, sisa: u.jumlah, prioritas: 5, label: BP.LABEL[5], muka: true });
    });
  }
  var bisa = tagihan.filter(function(t) { return !t.terkunci; });
  var jml = function(l) { return l.reduce(function(s, t) { return s + t.sisa; }, 0); };
  return { wb: { id: w.id, nama: w.nama, rombel: w.namaRombel }, hari: hari, tagihan: tagihan, muka: muka,
    totalSekarang: jml(bisa), totalSemua: jml(bisa) + jml(muka), terkunci: tagihan.length - bisa.length };
}
// Buat tagihan ujian di muka atas nama satu siswa. Lock dipegang pemanggil. -> peta id MUKA|… -> ID TAGIHAN
function bpBuatMuka_(w, muka) {
  if (!muka.length) return {};
  var tt = absBaca_(KEU.TAB_TAG, KEU.HDR_TAG), peta = {};
  muka.forEach(function(u) {
    rfKategori_(BS.KAT[u.jenis], BS.NAMA_KAT[u.jenis], 'Pemasukan');
    var id = 'TAG-BS-' + absId_().toUpperCase();
    tt.sh.appendRow(absBaris_(tt, { 'ID TAGIHAN': id, 'NAMA': u.nama, 'KATEGORI': BS.KAT[u.jenis], 'JUMLAH': u.sisa, 'SASARAN': 'Siswa', 'NILAI SASARAN': w.id,
      'JATUH TEMPO': u.tanggal || '', 'KETERANGAN': 'Dilunasi di muka oleh siswa · UJ|' + u.jenis + '|' + u.tahun + '|' + u.smt + '|MUKA|' + (u.perkiraan ? ' · tanggal perkiraan' : ''),
      'TAHUN PELAJARAN': u.tahun, 'AKTIF': true, 'DIBUAT OLEH': 'Sistem (lunasi seluruhnya)', 'DIBUAT PADA': absWaktu_() }));
    peta[u.id] = id;
  });
  try { absLupakan_(KEU.TAB_TAG); } catch (eL) {}
  return peta;
}

// ---------- endpoint siswa ----------
function waSiswaTagihanAlokasi(token) {
  var s = siswaDariSesi_(token), w = ksWb_(s);
  try { aqrTagihan_(true); } catch (eQ) {}
  var o = bpSiswa_(w), at = rfAturan_();
  o.rekening = at.rekening || [];
  o.prioritas = [1, 2, 3, 4, 5].map(function(p) { return BP.LABEL[p]; });
  return o;
}
// d: {lunasSemua: bool, jumlah, rekening, bukti (dataURL), catatan}
function waSiswaBayarGabungan(token, d) {
  d = d || {};
  var s = siswaDariSesi_(token), w = ksWb_(s);
  var rek = (rfAturan_().rekening || []).map(function(r) { return [r.bank, r.nomor, 'a.n. ' + r.atasNama].join(' · '); });
  if (!rek.length) throw new Error('Rekening lembaga belum diatur. Hubungi admin atau bayar per tagihan.');
  var tujuan = rek.indexOf(String(d.rekening || '')) >= 0 ? String(d.rekening) : rek[0];
  if (!d.bukti) throw new Error('Unggah foto bukti transfer.');
  var gb = 'GB-' + absId_().toUpperCase(), f = '';
  var lock = LockService.getScriptLock();
  if (!lock.tryLock(25000)) throw new Error('Server sedang sibuk. Coba lagi sebentar.');
  var hasil;
  try {
    var o = bpSiswa_(w), lunas = d.lunasSemua === true;
    var total = lunas ? o.totalSemua : o.totalSekarang;
    if (total <= 0) throw new Error(o.terkunci ? KS.PESAN_TUNGGU : 'Tidak ada tagihan yang perlu dibayar.');
    var jml = Math.round(keuAngka_(d.jumlah) || (lunas ? total : 0));
    if (lunas && jml !== total) throw new Error('Data tagihan berubah. Muat ulang lalu periksa total pelunasan (' + honRp_(total) + ').');
    if (!(jml > 0) || jml > total) throw new Error('Jumlah transfer 1 s.d. ' + honRp_(total) + '.');
    var daftar = o.tagihan.filter(function(t) { return !t.terkunci; }).concat(lunas ? o.muka : []).sort(bpUrut_);
    var al = bpAlokasi_(daftar, jml);
    if (al.rincian.length > BP.MAKS_RINCI) throw new Error('Terlalu banyak tagihan dalam satu pembayaran. Bayar sebagian dulu.');
    f = keuSimpanBukti_(d.bukti, 'TF-' + gb + '-' + w.id + '-' + Utilities.formatDate(new Date(), absTz_(), 'yyyyMMdd_HHmmss'));
    var peta = bpBuatMuka_(w, al.rincian.filter(function(r) { return r.muka; }).map(function(r) { return o.muka.filter(function(u) { return u.id === r.id; })[0]; }));
    var t = absBaca_(KS.TAB_TF, KS.HDR_TF), ids = [];
    var cat = ('Bayar gabungan ' + gb + ' (' + al.rincian.length + ' tagihan, ' + honRp_(jml) + (lunas ? ', lunasi seluruhnya' : '') + ')' + (d.catatan ? ' · ' + String(d.catatan) : '')).slice(0, 200);
    var rows = al.rincian.map(function(r) {
      var id = 'TF-' + absId_().toUpperCase();
      ids.push(id);
      return absBaris_(t, { 'ID': id, 'WAKTU': rfWaktu_(), 'TAGIHAN': r.muka ? peta[r.id] : r.id, 'ID WB': w.id, 'NAMA': w.nama, 'JUMLAH': r.jumlah, 'REKENING TUJUAN': tujuan,
        'BUKTI': f, 'CATATAN SISWA': cat, 'STATUS': 'Menunggu' });
    });
    t.sh.getRange(t.sh.getLastRow() + 1, 1, rows.length, rows[0].length).setValues(rows);
    SpreadsheetApp.flush();
    hasil = { sukses: true, kode: gb, id: ids, rincian: al.rincian.map(function(r) { return { nama: r.nama, jumlah: r.jumlah, prioritas: r.prioritas }; }), tagihanBaru: Object.keys(peta).length };
  } finally { lock.releaseLock(); }
  try { catat_('Siswa', s.idRombel, w.nama, 'Kirim bukti transfer gabungan', gb + ' ' + d.jumlah + ' · ' + hasil.rincian.length + ' tagihan', 'OK'); } catch (e) {}
  npKirim_('transfer_masuk', { judul: 'Bukti transfer gabungan ' + honRp_(hasil.rincian.reduce(function(x, r) { return x + r.jumlah; }, 0)),
    isi: w.nama + ' (' + w.namaRombel + ') · ' + hasil.rincian.length + ' tagihan (' + gb + '). Periksa di Tagihan → Bukti transfer.', aksi: 'transfer', ref: hasil.id[0] });
  hasil.pesan = 'Bukti transfer terkirim untuk ' + hasil.rincian.length + ' tagihan. Bendahara akan memeriksanya.';
  return hasil;
}
