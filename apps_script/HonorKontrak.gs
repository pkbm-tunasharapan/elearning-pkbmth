// ============================================================================
// v1.205.0: HONOR MENURUT KONTRAK KERJA (Lampiran 2 bagian C-G), mulai Genap 2026/2027. Semester sebelumnya tetap cara lama (honBulanan_).
// - Kewajiban sebulan = sesi yang mulai bulan itu + tanggal TTM bulan itu; minggu UAS menambah 2 tugas (koreksi, nilai rapor).
//   Nilai per kewajiban = honor / jumlah kewajiban, dibulatkan ke ribuan. Tanpa kewajiban = honor penuh.
// - TTM tidak dihadiri = 1 nilai. Sesi = nilai x (kelas belum selesai / kelas). Sesi percobaan tidak dipotong.
// - Sesi yang batas penilaiannya belum lewat saat honor disetujui dianggap terlaksana; bila kemudian tidak selesai, potongannya
//   masuk honor bulan terbuka pertama sesudahnya ("susulan"). Honor yang sudah disetujui tidak dihitung ulang.
// - Honor tidak ditahan karena tunggakan: jawaban yang tidak diproses sudah menjadi potongan sesi.
// - Koreksi UAS & nilai rapor diperiksa Kepala Sekolah per kelas (waStafKewajibanTugasPutus).
// Tab RINCIAN HONOR: HONOR = rincian per tutor per bulan (disimpan saat dihitung, disetujui, dan tiap pagi, supaya bulan terakhir
//   masih bisa dibayar sesudah semester berganti atau tutornya berhenti); JADWAL = rencana sesi & TTM terakhir yang diketahui tutor.
// ============================================================================
var HOK = { TAB: 'RINCIAN HONOR', HDR: ['ID', 'JENIS', 'PERIODE', 'BULAN', 'ID TUTOR', 'NAMA', 'ISI', 'PADA'],
  TUGAS: [{ kode: 'KOREKSI UAS', nama: 'Koreksi UAS' }, { kode: 'NILAI RAPOR', nama: 'Pengisian nilai rapor' }] };
var HOK_MEMO_ = null;   // status kewajiban semua tutor, sekali per eksekusi; dikosongkan saat catatan kewajiban berubah

function hokPer_(bulan) { var y = Number(bulan.slice(0, 4)), g = Number(bulan.slice(5, 7)) < 7; return { tahun: g ? (y - 1) + '/' + y : y + '/' + (y + 1), semester: g ? 'Genap' : 'Ganjil' }; }
function hokKontrak_(bulan, aturan) { return aturan.mode !== 'kehadiran' && kwjBerlaku_(hokPer_(bulan)); }
function hokBulan_(b) { return ktnBulan_(b) + ' ' + b.slice(0, 4); }

// ---------- penyimpanan ----------
function hokBaca_() {
  var t = absBaca_(HOK.TAB, HOK.HDR), out = { t: t, HONOR: {}, JADWAL: {} };
  for (var i = 1; i < t.v.length; i++) {
    var g = function(h) { return sTeks_(absNilai_(t, t.v[i], h)).trim(); }, j = g('JENIS');
    if (j === 'HONOR') out.HONOR[g('BULAN') + '|' + g('ID TUTOR')] = { baris: i + 1, isi: g('ISI'), o: ktrJson_(g('ISI')) };
    else if (j === 'JADWAL') out.JADWAL[g('PERIODE') + '|' + g('ID TUTOR')] = { baris: i + 1, isi: g('ISI'), o: ktrJson_(g('ISI')) };
  }
  return out;
}
// daftar: [{jenis, kunci (bulan atau periode), id, nama, o}]. Yang isinya sama tidak ditulis ulang.
function hokSimpan_(daftar) {
  if (!daftar.length) return 0;
  absLupakan_(HOK.TAB);
  var b = hokBaca_(), n = 0;
  daftar.forEach(function(d) {
    var isi = JSON.stringify(d.o), ada = b[d.jenis][d.kunci + '|' + d.id];
    if (ada && ada.isi === isi) return;
    if (ada) tulisSelSekaligus_(b.t.sh, [{ r: ada.baris, c: absCol_(b.t, 'ISI') + 1, v: isi }, { r: ada.baris, c: absCol_(b.t, 'PADA') + 1, v: absWaktu_() }]);
    else pgoTulisTeks_(b.t.sh, [absBaris_(b.t, { 'ID': absId_(), 'JENIS': d.jenis, 'PERIODE': d.jenis === 'JADWAL' ? d.kunci : kwjPeriode_(hokPer_(d.kunci)), 'BULAN': d.jenis === 'HONOR' ? d.kunci : '', 'ID TUTOR': d.id, 'NAMA': d.nama, 'ISI': isi, 'PADA': absWaktu_() })]);
    n++;
  });
  absLupakan_(HOK.TAB);
  return n;
}
// 'yyyy-mm|idTutor' -> true untuk honor yang sudah disetujui / dibayar
function hokKunci_() {
  var t = absBaca_(HON.TAB_REKAP), out = {};
  t.v.slice(1).forEach(function(r) {
    if (HON.KUNCI.indexOf(sTeks_(absNilai_(t, r, 'STATUS')).trim()) >= 0) out[honBulanTeks_(absNilai_(t, r, 'BULAN')) + '|' + sTeks_(absNilai_(t, r, 'TUTOR')).trim()] = true;
  });
  return out;
}
// Honor yang disepakati: kontrak terakhir yang disetujui tutor. Perubahan di Aturan Honor baru berlaku setelah kontrak barunya disetujui.
function hokHonorKontrak_(per) {
  var out = {}, kp = arsKunciPer_(per);
  ktrBaca_().data.forEach(function(x) { if (x.PERIODE === kp && x['DISETUJUI PADA'] && ['Disetujui', 'Diganti'].indexOf(x.STATUS) >= 0) { var h = Number(ktrJson_(x.ISI).honor); if (h > 0) out[x['ID TUTOR']] = h; } });
  return out;
}

// ---------- perhitungan ----------
function hokStatus_() { return HOK_MEMO_ || (HOK_MEMO_ = kwjStatus_(null)); }
function hokPotong_(per, belum, kelas) { return !belum || !kelas ? 0 : belum >= kelas ? per : Math.round(per * belum / kelas / 1000) * 1000; }
function hokGagal_(s) { return s.status === 'Sebagian' || s.status === 'Tidak terlaksana'; }
function hokTunda_(s) { return !s.coba && (s.status === 'Berjalan' || s.status === 'Masa penilaian'); }
// Potongan & total dari butir-butirnya. o: {honor, sesi, ttm, tugas, susulan}
function hokSusun_(o) {
  var gagal = 0;
  o.q = o.sesi.length + o.ttm.length + o.tugas.length;
  o.per = ktrNilai_(o.honor, o.q);
  o.sesi.forEach(function(s) { var b = !s.coba && hokGagal_(s) ? s.kelas - s.beres : 0; s.potong = hokPotong_(o.per, b, s.kelas); gagal += b ? b / s.kelas : 0; });
  o.ttm.forEach(function(t) { t.potong = t.status === 'Tidak hadir' ? o.per : 0; if (t.potong) gagal++; });
  o.tugas.forEach(function(t) { t.potong = hokPotong_(o.per, t.belum.length, t.kelas); gagal += t.kelas ? t.belum.length / t.kelas : 0; });
  var jml = function(a) { return a.reduce(function(n, x) { return n + (x.potong || 0); }, 0); };
  o.semuaGagal = o.q > 0 && Math.abs(gagal - o.q) < 1e-6;
  o.potongan = o.semuaGagal ? o.honor : Math.min(o.honor, jml(o.sesi) + jml(o.ttm) + jml(o.tugas) + jml(o.susulan));
  o.total = o.honor - o.potongan;
  o.tunda = o.sesi.filter(hokTunda_).map(function(s) { return { n: s.n, per: o.per }; });
  return o;
}
// Sesi bulan-bulan lalu yang dianggap terlaksana saat honornya disetujui dan belum ditagih. Ditagih di bulan terbuka pertama sesudahnya.
function hokSusulan_(id, bulan, sesi, simpan, kunci) {
  var awal = bulan.slice(0, 5) + (bulan.slice(5) < '07' ? '01' : '07'), bl = [], lunas = {}, out = { susulan: [], tuntas: [], tunda: [] };
  for (var m = Number(awal.slice(5)); m <= Number(awal.slice(5)) + 5; m++) bl.push(bulan.slice(0, 5) + ('0' + m).slice(-2));
  bl.forEach(function(b) { var x = simpan[b + '|' + id]; if (b !== bulan && x && kunci[b + '|' + id]) (x.o.tuntas || []).forEach(function(n) { lunas[n] = true; }); });
  bl.forEach(function(b, i) {
    var x = simpan[b + '|' + id];
    if (b >= bulan || !x || !kunci[b + '|' + id] || bl.slice(i + 1, bl.indexOf(bulan)).some(function(k) { return !kunci[k + '|' + id]; })) return;
    (x.o.tunda || []).forEach(function(y) {
      var s = sesi.filter(function(q) { return q.n === y.n; })[0];
      if (lunas[y.n] || !s) return;
      if (hokTunda_(s)) { out.tunda.push(y.n); return; }
      out.tuntas.push(y.n);
      var p = hokGagal_(s) ? hokPotong_(y.per, s.kelas.length - s.beres, s.kelas.length) : 0;
      if (p) out.susulan.push({ n: y.n, bulan: b, beres: s.beres, kelas: s.kelas.length, potong: p });
    });
  });
  return out;
}
function hokRinci_(t, bulan, sesi, honor, aturan, simpan, kunci) {
  var di = function(iso) { return iso.slice(0, 7) === bulan; }, su = hokSusulan_(t.id, bulan, t.sesi, simpan, kunci), uas = sesi.some(function(s) { return s.jenis === 'UAS' && di(s.a); });
  var tunggu = function(x) { return x.status === 'Menunggu' || (x.koreksi && x.koreksi.status === 'Menunggu'); }, ada = {}, milik = t.sesi.filter(function(s) { return di(s.a); }), ttm = t.ttm.filter(function(x) { return di(x.t); });
  milik.forEach(function(s) { ada[s.n] = s; });
  return hokSusun_({ kontrak: true, nama: t.nama, honor: honor, kelas: t.kelas,
    sesi: sesi.filter(function(s) { return di(s.a); }).map(function(s) {
      var x = ada[s.n];
      return { n: s.n, a: s.a, b: s.b, jenis: s.jenis, coba: !!(x && x.coba), status: x ? x.status : 'Mendatang', beres: x ? x.beres : 0, kelas: t.kelas, batas: x ? x.batas || ujtTambahHari_(s.b, KWJ.HARI_NILAI) : '' };
    }),
    ttm: ttm.map(function(x) { return { t: x.t, status: x.status, cara: x.cara, ditiadakan: !!x.ditiadakan }; }),
    tugas: uas ? HOK.TUGAS.map(function(g) { var x = (t.tugas || []).filter(function(k) { return k.kode === g.kode; })[0]; return { kode: g.kode, nama: g.nama, diperiksa: !!(x && x.diperiksa), belum: x ? x.belum : [], kelas: t.kelas, catatan: x ? x.catatan : '' }; }) : [],
    susulan: su.susulan, tuntas: su.tuntas, tundaLalu: su.tunda, menunggu: milik.filter(tunggu).length + ttm.filter(tunggu).length,
    akhir: /-(06|12)$/.test(bulan), tanggalBayar: honTanggalBayar_(bulan, aturan) });
}
// Tutor yang sudah tidak mengampu: yang belum terlaksana saat ia berhenti dihitung tidak terlaksana (honor sebatas tugas yang dikerjakan).
function hokBerhenti_(o) {
  o = JSON.parse(JSON.stringify(o));
  o.sesi.forEach(function(s) { if (s.status === 'Mendatang' || s.status === 'Berjalan') { s.status = 'Tidak terlaksana'; s.beres = 0; } });
  o.ttm.forEach(function(t) { if (t.status === 'Mendatang' || t.status === 'Hari ini') t.status = 'Tidak hadir'; });
  o.tugas.forEach(function(t) { if (!t.diperiksa && !t.belum.length) { t.diperiksa = true; for (var i = 0; i < t.kelas; i++) t.belum.push('-'); } });
  o.berhenti = true; o.menunggu = 0; o.arsip = true;
  return hokSusun_(o);
}
// {idTutor: rincian} untuk satu bulan. Semester yang belum dimulai = kosong; semester lama = rincian tersimpan.
function hokHitung_(bulan, aturan) {
  var per = hokPer_(bulan), kini = nilPeriode_(), beda = nilUrutPer_(per) - nilUrutPer_(kini), out = {};
  if (beda > 0) return out;
  var simpan = hokBaca_().HONOR, milik = Object.keys(simpan).filter(function(k) { return k.slice(0, 8) === bulan + '|'; });
  var arsip = function() { milik.forEach(function(k) { out[k.slice(8)] = Object.assign({}, simpan[k].o, { arsip: true }); }); return out; }, st, sesi;
  if (beda < 0) return arsip();
  if (String(taBaca_().label) !== String(kini.tahun) && milik.length) return arsip();   // kalender sudah berganti tahun ajaran: pakai rincian tersimpan
  sesi = ktrSesi_(kini); st = hokStatus_();
  var kunci = hokKunci_(), sepakat = hokHonorKontrak_(kini);
  st.tutor.forEach(function(t) { if (t.kelas) out[t.id] = hokRinci_(t, bulan, sesi, sepakat[t.id] || honHonorTutor_(aturan, t.id), aturan, simpan, kunci); });
  milik.forEach(function(k) { if (!out[k.slice(8)]) out[k.slice(8)] = hokBerhenti_(simpan[k].o); });
  return out;
}
// Bentuk yang dipakai rekap, Honor Saya, dan aplikasi versi lama (wajib / tidakHadir / potonganPer).
function hokTampil_(o) {
  return Object.assign({}, o, { wajib: o.q, tanggalWajib: o.ttm.map(function(t) { return t.t; }), tidakHadir: o.ttm.filter(function(t) { return t.potong; }).map(function(t) { return t.t; }), potonganPer: o.per, libur: [] });
}
function hokInti_(b) { var o = Object.assign({}, b); ['wajib', 'tanggalWajib', 'tidakHadir', 'potonganPer', 'libur'].forEach(function(k) { delete o[k]; }); return o; }   // kebalikannya, untuk disimpan
// Dari honKehadiran_: out sudah berisi kehadiran per kelas.
function hokGabung_(bulan, aturan, out) {
  var r = hokHitung_(bulan, aturan);
  Object.keys(out).forEach(function(id) { if (!r[id]) delete out[id]; });
  Object.keys(r).forEach(function(id) {
    var x = out[id] || (out[id] = { sesi: [], hari: {} });
    x.jumlah = r[id].ttm.filter(function(t) { return t.status === 'Hadir'; }).length;
    x.total = r[id].total; x.bulanan = hokTampil_(r[id]);
  });
}
// Yang membuat honor belum bisa disetujui.
function hokHalangan_(bulan, o) {
  var out = [];
  if (bulan >= honBulanIni_()) out.push(hokBulan_(bulan) + ' belum berakhir');
  if (o.arsip) return out;
  if (o.menunggu) out.push(o.menunggu + ' absensi manual atau koreksi menunggu keputusan Kepala Sekolah');
  if (o.tugas.some(function(t) { return !t.diperiksa; })) out.push('koreksi UAS dan nilai rapor belum diperiksa Kepala Sekolah di menu Kewajiban Tutor');
  var td = o.tunda.map(function(x) { return x.n; }).concat(o.tundaLalu || []);
  if (o.akhir && td.length) out.push('penilaian Sesi ' + td.join(', ') + ' belum lewat batasnya, dan ini honor terakhir semester ini');
  return out;
}
// Potongan yang tampil di catatan rekap dan slip: [{label, nilai}]
function hokPotongan_(o) {
  if (o.semuaGagal) return [{ label: 'Seluruh kewajiban bulan ini tidak terlaksana', nilai: -o.honor }];
  var out = [], jml = function(a) { return -a.reduce(function(n, x) { return n + x.potong; }, 0); }, ada = function(a) { return a.filter(function(x) { return x.potong; }); };
  var t = ada(o.ttm), s = ada(o.sesi), g = ada(o.tugas), u = ada(o.susulan), kls = function(x) { return 'Sesi ' + x.n + ' (' + (x.kelas - x.beres) + ' dari ' + x.kelas + ' kelas)'; };
  if (t.length) out.push({ label: 'TTM tidak dihadiri: ' + t.map(function(x) { return kwjTgl_(x.t); }).join('; '), nilai: jml(t) });
  if (s.length) out.push({ label: 'Belum selesai: ' + s.map(kls).join(', '), nilai: jml(s) });
  if (g.length) out.push({ label: 'Belum selesai: ' + g.map(function(x) { return x.nama + ' (' + x.belum.length + ' dari ' + x.kelas + ' kelas)'; }).join(', '), nilai: jml(g) });
  if (u.length) out.push({ label: 'Dari bulan lalu: ' + u.map(kls).join(', '), nilai: jml(u) });
  return out;
}
function hokCatatan_(o) {
  var p = hokPotongan_(o);
  return ('Kewajiban ' + o.q + ' (sesi ' + o.sesi.length + ', TTM ' + o.ttm.length + (o.tugas.length ? ', tugas UAS ' + o.tugas.length : '') + '). ' + (p.length ? p.map(function(x) { return x.label + ' ' + honRp_(-x.nilai); }).join('. ') : 'Tanpa potongan') + '. Jadwal bayar ' + o.tanggalBayar).slice(0, 900);
}
function hokSlip_(o) {
  var n = function(a, f) { return a.filter(f).length; };
  return [{ label: 'Honor bulanan', nilai: o.honor }, { label: 'Kewajiban (nilai per kewajiban ' + honRp_(o.per) + ')', teks: 'sesi ' + n(o.sesi, function(s) { return !hokGagal_(s) || s.coba; }) + '/' + o.sesi.length + ', TTM ' + n(o.ttm, function(t) { return !t.potong; }) + '/' + o.ttm.length }].concat(o.semuaGagal ? hokPotongan_(o) : [['TTM tidak dihadiri', o.ttm, function(x) { return Number(x.t.slice(8)) + '/' + Number(x.t.slice(5, 7)); }], ['sesi belum selesai', o.sesi, function(x) { return x.n; }],
    ['tugas UAS belum selesai', o.tugas, function(x) { return x.nama; }], ['sesi bulan lalu belum selesai', o.susulan, function(x) { return x.n; }]].map(function(g) {   // satu baris per jenis: ruang slip terbatas
    var a = g[1].filter(function(x) { return x.potong; });
    return a.length ? { label: 'Potongan ' + g[0] + ': ' + a.map(g[2]).join(', '), nilai: -a.reduce(function(k, x) { return k + x.potong; }, 0) } : null;
  }).filter(Boolean));
}
// Koreksi tutor ditutup setelah potongannya terkunci. Sesi yang masih dinilai saat honornya disetujui tetap bisa dikoreksi sampai ditagih.
function hokKoreksiTutup_(id, n, bulan) {
  var kunci = hokKunci_();
  if (!kunci[bulan + '|' + id]) return false;
  var simpan = hokBaca_().HONOR, x = simpan[bulan + '|' + id];
  if (!n || !x || !(x.o.tunda || []).some(function(y) { return y.n === Number(n); })) return true;
  return Object.keys(kunci).some(function(k) { return k.slice(8) === id && simpan[k] && (simpan[k].o.tuntas || []).indexOf(Number(n)) >= 0; });
}
// Tiap pagi: simpan rincian bulan ini dan bulan lalu yang belum disetujui.
function hokBekukan_() {
  var per = nilPeriode_(), aturan = honAturan_(), kini = honBulanIni_(), kunci = hokKunci_(), baru = [];
  if (!kwjBerlaku_(per)) return 0;
  [ujtTambahHari_(kini + '-01', -1).slice(0, 7), kini].forEach(function(b) {
    if (nilUrutPer_(hokPer_(b)) !== nilUrutPer_(per) || !hokKontrak_(b, aturan)) return;
    var r = hokHitung_(b, aturan);
    Object.keys(r).forEach(function(id) { if (!kunci[b + '|' + id] && !r[id].berhenti) baru.push({ jenis: 'HONOR', kunci: b, id: id, nama: r[id].nama, o: r[id] }); });
  });
  return ktrKunciLock_(function() { return hokSimpan_(baru); });
}

// ---------- tugas UAS (Kepala Sekolah) ----------
// Bagian status tutor sejak minggu UAS dimulai: [{kode, nama, diperiksa, belum: [nama kelas], catatan}]
function hokTugas_(sesi, milik, hari) {
  var u = sesi.filter(function(s) { return s.jenis === 'UAS' && s.a <= hari; })[0];
  return !u ? [] : HOK.TUGAS.map(function(g) {
    var x = milik.filter(function(k) { return k.JENIS === 'TUGAS' && k.CARA === g.kode; }).pop();
    return { kode: g.kode, nama: g.nama, diperiksa: !!x, belum: x ? [].concat(ktrJson_(x.ISI).belum || []) : [], catatan: x ? x.CATATAN : '' };
  });
}
// d: {idTutor, kode, belum: [nama kelas yang belum selesai], catatan}. Bisa diubah sampai honornya disetujui.
function waStafKewajibanTugasPutus(token, d) {
  var p = stafDariToken_(token), per = nilPeriode_(), hari = absHariIni_();
  d = d || {};
  if (!absPeran_(p).ks) throw new Error('Koreksi UAS dan nilai rapor diperiksa Kepala Sekolah.');
  var t = kwjStatus_([String(d.idTutor || '')]).tutor[0], g = HOK.TUGAS.filter(function(x) { return x.kode === d.kode; })[0], u = ktrSesi_(per).filter(function(s) { return s.jenis === 'UAS'; })[0];
  if (!g || !t || !t.kelas) throw new Error('Tugas atau tutor tidak ditemukan. Muat ulang layar ini.');
  if (!u || u.a > hari) throw new Error('Minggu UAS belum dimulai.');
  var nama = (t.sesi[0] ? t.sesi[0].kelas : []).map(function(k) { return k.kelas; }), belum = (Array.isArray(d.belum) ? d.belum : []).map(String).filter(function(x, i, a) { return nama.indexOf(x) >= 0 && a.indexOf(x) === i; }), cat = String(d.catatan || '').trim().slice(0, 300);
  if (belum.length && cat.length < 5) throw new Error('Tuliskan apa yang belum selesai.');
  if (hokKunci_()[u.a.slice(0, 7) + '|' + t.id]) throw new Error('Honor bulan itu sudah disetujui, jadi pemeriksaannya tidak bisa diubah.');
  ktrKunciLock_(function() {
    var b = kwjBaca_(true), x = b.data.filter(function(k) { return k.JENIS === 'TUGAS' && k.PERIODE === kwjPeriode_(per) && k['ID TUTOR'] === t.id && k.CARA === g.kode; }).pop();
    var isi = { ISI: JSON.stringify({ belum: belum }), CATATAN: cat, 'DIPUTUS OLEH': p.nama, 'DIPUTUS PADA': absWaktu_() };
    if (x) kwjUbah_(b.t, x, isi);
    else kwjTambah_(b.t, Object.assign({ JENIS: 'TUGAS', PERIODE: kwjPeriode_(per), 'ID TUTOR': t.id, NAMA: t.nama, SESI: u.n, CARA: g.kode, STATUS: 'Tercatat', OLEH: p.nama }, isi));
  });
  npKirim_('kewajiban_tutor', { judul: g.nama + (belum.length ? ' belum selesai' : ' selesai'), isi: belum.length ? 'Belum selesai: ' + belum.join(', ') + '. ' + cat : 'Kepala Sekolah menyatakan tugas ini selesai untuk semua kelas Anda.', tutor: [t.id], aksi: 'kewajiban_saya', ref: 'kwjt|' + g.kode + '|' + t.id + '|' + Date.now() });
  catat_(p.peran, '', p.nama, 'Periksa tugas UAS tutor', t.nama + ' · ' + g.nama + ': ' + (belum.length ? belum.length + ' kelas belum' : 'selesai'), 'OK');
  return waStafKewajibanData(token);
}

// ---------- pemberitahuan perubahan jadwal (Pasal 7) ----------
function hokRentang_(s) { return ktnRentang_(s.a, s.b); }
// Kalimat perubahan yang masih akan datang; [] = tidak ada. x & y: {sesi: [{n, a, b, jenis}], ttm: ['yyyy-mm-dd']}
function hokBeda_(x, y, hari) {
  var out = [], lama = {}, geser = [], daftar = function(a) { return a.slice(0, 5).map(kwjTgl_).join('; ') + (a.length > 5 ? '; dan ' + (a.length - 5) + ' lainnya' : ''); };
  x.sesi.forEach(function(s) { lama[s.n] = s; });
  y.sesi.forEach(function(s) { var l = lama[s.n]; if (l && (l.a !== s.a || l.b !== s.b) && (s.b >= hari || l.b >= hari)) geser.push({ l: l, s: s }); });
  if (geser.length > 2) out.push('Sesi ' + geser[0].s.n + ' sampai ' + geser[geser.length - 1].s.n + ' bergeser; Sesi ' + geser[0].s.n + ' menjadi ' + hokRentang_(geser[0].s));
  else geser.forEach(function(g) { out.push('Sesi ' + g.s.n + ' pindah dari ' + hokRentang_(g.l) + ' ke ' + hokRentang_(g.s)); });
  var hapus = x.ttm.filter(function(t) { return t >= hari && y.ttm.indexOf(t) < 0; }), tambah = y.ttm.filter(function(t) { return t >= hari && x.ttm.indexOf(t) < 0; });
  if (hapus.length) out.push('TTM ditiadakan: ' + daftar(hapus));
  if (tambah.length) out.push('TTM baru: ' + daftar(tambah));
  if (!out.length) return out;
  var hit = function(z) { var o = {}; z.sesi.forEach(function(s) { var b = s.a.slice(0, 7); o[b] = (o[b] || 0) + (s.jenis === 'UAS' ? 3 : 1); }); z.ttm.forEach(function(t) { var b = t.slice(0, 7); o[b] = (o[b] || 0) + 1; }); return o; };
  var a = hit(x), b = hit(y), bl = Object.keys(Object.assign({}, a, b)).sort().filter(function(k) { return k >= hari.slice(0, 7) && (a[k] || 0) !== (b[k] || 0); });
  if (bl.length) out.push('Jumlah kewajiban ' + bl.map(function(k) { return ktnBulan_(k) + ' dari ' + (a[k] || 0) + ' menjadi ' + (b[k] || 0); }).join(', '));
  out.push('Honor bulanan tidak berubah');
  return out;
}
// Bandingkan rencana tiap tutor dengan yang terakhir ia ketahui (awalnya: lampiran kontraknya). Hasil: [id tutor yang dikabari], null = belum berlaku.
function hokJadwalKabar_(sebab) {
  var per = nilPeriode_(), hari = absHariIni_(), kp = kwjPeriode_(per), kabar = [], simpan = [];
  if (!kwjBerlaku_(per)) return null;
  var sesi = ktrSesi_(per), pg = ktrPengampu_({ per: per, berlaku: true }), pt = absPetaTutor_(), lama = hokBaca_().JADWAL, kontrak = ktrBaca_().data;
  Object.keys(pg).forEach(function(id) {
    if (!pt[id] || !pt[id].aktif) return;
    var y = { sesi: sesi, ttm: ktrTtm_(id, sesi).ttm.map(function(t) { return t.t; }) }, x = (lama[kp + '|' + id] || {}).o;
    if (!x) {
      var k = ktrAktif_(kontrak, arsKunciPer_(per), id), isi = k ? ktrJson_(k.ISI) : {};
      if (isi.sesi && isi.ttm) x = { sesi: isi.sesi, ttm: isi.ttm.map(function(t) { return t.t; }) };
    }
    var beda = x && x.sesi ? hokBeda_(x, y, hari) : [];
    if (beda.length) kabar.push({ id: id, isi: beda.join('. ') + '.' });
    simpan.push({ jenis: 'JADWAL', kunci: kp, id: id, nama: pt[id].nama, o: y });
  });
  ktrKunciLock_(function() { hokSimpan_(simpan); });
  kabar.forEach(function(k) { npKirim_('jadwal_tutor', { judul: 'Jadwal berubah' + (sebab ? ': ' + sebab : ''), isi: k.isi, tutor: [k.id], aksi: 'kewajiban_saya', ref: 'jdw|' + k.id + '|' + Date.now() }); });
  return kabar.map(function(k) { return k.id; });
}
// Dari agenda / kalender: gagal mengabari tidak boleh menggagalkan penyimpanannya; pemicu pagi akan mencoba lagi.
function hokKabari_(sebab) {
  try { return hokJadwalKabar_(sebab) || []; } catch (e) { try { pmlCatatGalat_('server', 'hokJadwalKabar_', String(e && e.message || e), e && e.stack, '', ''); } catch (e1) {} return []; }
}

// ---------- kuitansi pembayaran ----------
// Kuitansi pengeluaran resmi (nomor + QR) untuk satu pembayaran honor; pembayaran tunai memuat tanda tangan penerimanya.
function waStafHonorKuitansi(token, idBayar) {
  var p = stafDariToken_(token), hp = honPeran_(p), t = absBaca_(HON.TAB_BAYAR), g = function(r, h) { return sTeks_(absNilai_(t, r, h)).trim(); };
  if (!hp.lihatSemua && !hp.tutor) throw new Error('Peran Anda tidak dapat mengunduh kuitansi honor.');
  var r = t.v.slice(1).filter(function(x) { return g(x, 'ID BAYAR') === String(idBayar); })[0];
  if (!r || g(r, 'DIBATALKAN')) throw new Error('Pembayaran tidak ditemukan atau sudah dibatalkan.');
  var tr = absBaca_(HON.TAB_REKAP), b = honCariRekap_(tr, g(r, 'REKAP HONOR')), o = b ? honBarisRekap_(tr, tr.v[b - 1]) : {};
  if (!hp.lihatSemua) { var s = absTutorSaya_(p); if (!s || o.tutor !== s.id) throw new Error('Kuitansi ini tidak tersedia untuk Anda.'); }
  var x = keuSemua_().filter(function(k) { return k.id === g(r, 'ID TRANSAKSI'); })[0];
  if (!kwBolehCetak_(x)) throw new Error('Transaksi pembayaran ini tidak sah untuk dibuatkan kuitansi.');
  var no = kwTerbitkan_([x], null, { nama: p.nama, jabatan: p.peran })[0], c = kwKonteks_(), isi = kwIsi_(x, no, no.ttd, c.kat, c.wb, c.akun, c.lembaga);
  isi.cara = g(r, 'METODE') || isi.cara;
  if (/tunai/i.test(g(r, 'METODE')) && g(r, 'BUKTI')) {
    var f = DriveApp.getFileById(g(r, 'BUKTI'));
    if (/^TTD_/.test(f.getName())) isi.penerima = { nama: x.pihak || (absPetaTutor_()[o.tutor] || {}).nama || '', gambar: Utilities.base64Encode(f.getBlob().getBytes()) };
  }
  catat_(p.peran, '-', p.nama, 'Unduh kuitansi honor', no.nomor, 'OK');
  return { kwitansi: [isi], kop: kwKop_() };
}
