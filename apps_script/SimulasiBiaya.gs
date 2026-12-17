// ============================================================================
// SIMULASI BIAYA PENDIDIKAN CALON SISWA (v1.156.0)
// Gambaran biaya sejak mendaftar sampai kelas akhir untuk calon siswa yang BELUM terdaftar, memakai kriteria
// pendaftaran yang sama dengan tagihan sungguhan:
//  - jalur 'link'    : pendaftaran lewat link/referral (ReferralLink.gs) -> biaya daftar & pendidikan rlAturan_(),
//                      kriteria usia/bulan RL.USIA / RL.BULAN_BATAS (rlWajibDidik_), jatuh tempo RL.JATUH_TEMPO_DAFTAR_HARI.
//  - jalur 'standar' : pendaftaran langsung (Biaya Standar otomatis) -> bsAturan_() (daftar, didik, usia, bulanBatas, tempoDaftarHari).
// Biaya pendidikan dikenakan bila usia (tahun daftar - tahun lahir) > batas ATAU mendaftar setelah bulan batas.
// Aktivasi QR & biaya ujian (UTS/UAS/UPK) mengikuti Biaya Standar + kalender akademik / masa ujian (bpJadwalUjian_),
// urutan prioritas sama dengan Rincian Biaya pendaftar (bpJadwalPendaftar_). Hanya baca: tidak menulis apa pun.
// ============================================================================
var SIMB = { MAKS_HARI_DEPAN: 400, BULAN: ['Januari', 'Februari', 'Maret', 'April', 'Mei', 'Juni', 'Juli', 'Agustus', 'September', 'Oktober', 'November', 'Desember'] };

function sbTgl_(s, label, wajib) {
  s = String(s || '').trim().slice(0, 10);
  if (!s) { if (wajib) throw new Error(label + ' wajib diisi.'); return ''; }
  if (!/^\d{4}-\d{2}-\d{2}$/.test(s) || isNaN(new Date(s + 'T00:00:00Z').getTime())) throw new Error(label + ' tidak sah (format yyyy-mm-dd).');
  return s;
}
function sbTambahHari_(iso, n) { return new Date(new Date(iso + 'T00:00:00Z').getTime() + n * 86400000).toISOString().slice(0, 10); }

// x: {tglLahir | usiaKini (usia saat ini, tahun), tglDaftar, kelas (1-12), jalur: 'link'|'standar', nama?, ubah?} -> rincian simulasi
// v1.156.1: usia WAJIB (kriteria pendaftaran): dari tanggal lahir, atau usia saat ini bila tanggal lahir belum diketahui.
// ubah (opsional, HANYA untuk simulasi ini, pengaturan lembaga tidak berubah):
//   {daftar, aqr, didik, uts, uas, upk, potongan (dari biaya pendidikan), wajibDidik: 'otomatis'|'ya'|'tidak'}
var SB_UBAH = [['daftar', 'Biaya pendaftaran'], ['aqr', 'Aktivasi QR ID Card'], ['didik', 'Biaya pendidikan'], ['uts', 'Biaya UTS'], ['uas', 'Biaya UAS'], ['upk', 'Biaya UPK'], ['potongan', 'Potongan biaya pendidikan']];
function sbUbah_(u) {
  u = u || {};
  var o = {};
  SB_UBAH.forEach(function(k) {
    var v = u[k[0]];
    if (v === undefined || v === null || String(v).trim() === '') return;
    var n = Math.round(Number(String(v).replace(/[^\d-]/g, '')));
    if (!isFinite(n) || n < 0 || n > 1000000000) throw new Error(k[1] + ' tidak sah.');
    o[k[0]] = n;
  });
  o.wajibDidik = ['ya', 'tidak'].indexOf(u.wajibDidik) >= 0 ? u.wajibDidik : 'otomatis';
  return o;
}
function sbSimulasi_(x) {
  x = x || {};
  var hari = absHariIni_();
  var kelas = Math.round(Number(x.kelas) || 0);
  if (kelas < 1 || kelas > 12) throw new Error('Pilih kelas tujuan (kelas 1 sampai 12).');
  var tglD = sbTgl_(x.tglDaftar || hari, 'Tanggal daftar', true), tglL = sbTgl_(x.tglLahir, 'Tanggal lahir', false);
  if (tglD < hari) throw new Error('Tanggal daftar tidak boleh sebelum hari ini.');
  if (tglD > sbTambahHari_(hari, SIMB.MAKS_HARI_DEPAN)) throw new Error('Tanggal daftar paling jauh sekitar satu tahun ke depan (kalender akademik belum tersedia).');
  if (tglL && tglL >= tglD) throw new Error('Tanggal lahir harus sebelum tanggal daftar.');
  var usiaIsi = String(x.usiaKini === undefined || x.usiaKini === null ? '' : x.usiaKini).trim();
  if (!tglL && !usiaIsi) throw new Error('Isi tanggal lahir atau usia calon: usia termasuk kriteria biaya pendidikan.');
  if (!tglL) {
    var uL = Math.round(Number(usiaIsi));
    if (!(uL >= 4 && uL <= 90)) throw new Error('Usia tidak sah (4 sampai 90 tahun).');
  }
  // tanpa tanggal lahir: tahun lahir ~ tahun ini - usia saat ini (anggap ulang tahun tahun ini sudah lewat;
  // bila belum, tahun lahir 1 lebih awal -> usia pada tahun daftar +1). Kriteria hanya memakai tahun.
  var thKini = Number(hari.slice(0, 4)), tglHitung = tglL || ((thKini - uL) + '-01-01');
  var link = x.jalur !== 'standar';
  var a = bsAturan_(), paket = bsPaketKelas_(kelas), akhir = bsKelasAkhir_(paket), ub = sbUbah_(x.ubah), ubahan = [];
  var nominal = function(k, asli) { if (ub[k] === undefined || ub[k] === Math.round(Number(asli) || 0)) return Math.round(Number(asli) || 0); ubahan.push({ kunci: k, asli: Math.round(Number(asli) || 0), jadi: ub[k] }); return ub[k]; };
  var at = link ? rlAturan_() : null;
  var batas = link ? { usia: RL.USIA, bulanBatas: RL.BULAN_BATAS } : { usia: Number(a.usia) || 21, bulanBatas: Number(a.bulanBatas) || 8 };
  var wajibAuto = rlWajibDidikAturan_(batas, tglHitung, tglD), wajib = wajibAuto;
  wajibAuto.alasan = String(wajibAuto.alasan || '').replace(/bulan ke-(\d+)/, function(m, n) { return 'akhir ' + (SIMB.BULAN[Number(n) - 1] || m); });
  if (ub.wajibDidik === 'ya') wajib = { wajib: true, alasan: 'Ditetapkan petugas (menurut kriteria: ' + (wajibAuto.wajib ? 'dikenakan' : 'tidak dikenakan') + ')' };
  if (ub.wajibDidik === 'tidak') wajib = { wajib: false, alasan: 'Dibebaskan petugas (menurut kriteria: ' + (wajibAuto.wajib ? 'dikenakan' : 'tidak dikenakan') + ')' };
  var thD = Number(tglD.slice(0, 4)), usia = thD - Number(tglHitung.slice(0, 4));
  var bDaftar = nominal('daftar', link ? at.resmiDaftar : a.daftar), bDidik = nominal('didik', (link ? at.didik : a.didik)[paket]);
  var aUj = JSON.parse(JSON.stringify(a));
  ['uts', 'uas', 'upk'].forEach(function(k) { aUj[k] = nominal(k, a[k]); });
  var potongan = wajib.wajib ? Math.min(bDidik, ub.potongan || 0) : 0;
  if (potongan) ubahan.push({ kunci: 'potongan', asli: 0, jadi: potongan });
  var tempo = link ? (RL.JATUH_TEMPO_DAFTAR_HARI || 7) : (Number(a.tempoDaftarHari) || 7);

  var item = [];
  if (bDaftar > 0) item.push({ prioritas: 1, kelompok: 'awal', uraian: 'Biaya pendaftaran (wajib lunas)', kapan: 'Paling lambat ' + rlTglIndo_(sbTambahHari_(tglD, tempo)) + ' (' + tempo + ' hari setelah disetujui)', jumlah: bDaftar });
  var aqr = null;
  try { aqr = aqrTagihan_(false); } catch (eA) {}
  var jAqr = nominal('aqr', aqr ? aqr.jumlah : a.aqr);
  if (jAqr > 0) item.push({ prioritas: 2, kelompok: 'awal', uraian: 'Aktivasi QR ID Card', kapan: 'Setelah biaya pendaftaran lunas dan akun siswa aktif', jumlah: jAqr });
  if (wajib.wajib && bDidik - potongan > 0) item.push({ prioritas: 3, kelompok: 'awal', uraian: 'Biaya pendidikan Paket ' + paket + ' (sekali)' + (potongan ? ', ' + honRp_(bDidik) + ' dikurangi potongan ' + honRp_(potongan) : ''),
    kapan: 'Boleh dicicil sesuai rencana bayar yang disepakati', jumlah: bDidik - potongan, alasan: wajib.alasan });
  var ujian = bpJadwalUjian_({ kelas: kelas, akhir: akhir, hari: tglD, a: aUj });
  ujian.forEach(function(u) {
    item.push({ prioritas: 5, kelompok: 'ujian', uraian: bpNamaUjian_(u) + ' (kelas ' + u.kelas + ')', kapan: bpKapanUjian_(u), jumlah: u.jumlah,
      tahun: u.tahun, kelas: u.kelas, jenis: u.jenis, tanggal: u.tanggal, perkiraan: !!u.perkiraan });
  });
  item.forEach(function(t, i) { t.no = i + 1; });
  var jml = function(l) { return l.reduce(function(s, t) { return s + t.jumlah; }, 0); };
  var awal = item.filter(function(t) { return t.kelompok === 'awal'; });
  // rekap per tahun pelajaran
  var perTahun = [], idx = {};
  ujian.forEach(function(u) {
    var k = u.tahun;
    if (!(k in idx)) { idx[k] = perTahun.length; perTahun.push({ tahun: u.tahun, kelas: u.kelas, jumlah: 0, rincian: [] }); }
    var r = perTahun[idx[k]];
    r.jumlah += u.jumlah;
    r.rincian.push(u.jenis === 'UPK' ? 'UPK' : u.jenis + ' smt ' + u.smt);
  });

  // kriteria & saran (mengapa biaya pendidikan dikenakan / tidak, dan bagaimana bila tanggal daftar berbeda)
  var bln = SIMB.BULAN[batas.bulanBatas - 1] || ('bulan ke-' + batas.bulanBatas);
  var kriteria = [
    { teks: 'Usia pada tahun mendaftar tidak lebih dari ' + batas.usia + ' tahun', ok: usia <= batas.usia,
      ket: 'Usia ' + usia + ' tahun pada ' + thD + (tglL ? '' : ' (dari usia saat ini ' + uL + ' tahun; tanggal lahir belum diketahui)') },
    { teks: 'Mendaftar paling lambat akhir ' + bln, ok: Number(tglD.slice(5, 7)) <= batas.bulanBatas, ket: 'Mendaftar ' + rlTglIndo_(tglD) }
  ];
  var saran = [];
  if (!tglL && usia === batas.usia) saran.push('Perkiraan dari usia saat ini: bila ulang tahun calon tahun ini BELUM lewat, usianya pada ' + thD + ' menjadi ' + (usia + 1) +
    ' tahun (lebih dari ' + batas.usia + ') dan biaya pendidikan dikenakan. Pastikan dengan tanggal lahir.');
  if (wajib.wajib && usia <= batas.usia && Number(tglD.slice(5, 7)) > batas.bulanBatas) {
    var thN = thD + 1, usiaN = usia + 1;
    saran.push(usiaN <= batas.usia
      ? 'Bila mendaftar antara Januari dan akhir ' + bln + ' ' + thN + ' (usia ' + usiaN + ' tahun), biaya pendidikan tidak dikenakan, tetapi mulai belajar lebih lambat.'
      : 'Pada ' + thN + ' usia sudah ' + usiaN + ' tahun, sehingga biaya pendidikan tetap dikenakan.');
  }
  if (!wajib.wajib && bDidik > 0 && ub.wajibDidik === 'otomatis') saran.push('Biaya pendidikan Paket ' + paket + ' (' + honRp_(bDidik) + ') TIDAK dikenakan karena kedua kriteria terpenuhi. Bila mendaftar setelah akhir ' + bln + ' ' + thD + ', biaya ini dikenakan.');
  if (ujian.some(function(u) { return u.perkiraan; })) saran.push('Tanggal ujian bertanda (perkiraan) mengikuti kalender akademik tahun berjalan dan dapat berubah.');

  return {
    calon: { nama: String(x.nama || '').trim().slice(0, 120), tglLahir: tglL, usiaKini: tglL ? null : uL, tglDaftar: tglD, usia: usia, kelas: kelas, paket: paket, kelasAkhir: akhir,
      lamaTahun: akhir ? akhir - kelas + 1 : 0 },
    jalur: link ? 'link' : 'standar', namaJalur: link ? 'Pendaftaran lewat link (referral)' : 'Pendaftaran langsung (Biaya Standar)',
    didik: { wajib: !!wajib.wajib, alasan: wajib.alasan, jumlah: bDidik, potongan: potongan, menurutKriteria: !!wajibAuto.wajib, pilihan: ub.wajibDidik },
    ubahan: ubahan.map(function(u) { var k = SB_UBAH.filter(function(z) { return z[0] === u.kunci; })[0]; u.label = k ? k[1] : u.kunci; return u; }), kriteria: kriteria, saran: saran,
    item: item, perTahun: perTahun, totalAwal: jml(awal), totalUjian: jml(ujian), total: jml(item),
    aturan: { usia: batas.usia, bulanBatas: batas.bulanBatas, namaBulan: bln, hariSebelum: a.hariSebelum, daftar: bDaftar, aqr: jAqr,
      didik: link ? at.didik : a.didik, uts: a.uts, uas: a.uas, upk: a.upk, didikPaket: Number((link ? at.didik : a.didik)[paket]) || 0 },
    pilihan: bpTeksPilihan_()
  };
}

function waStafTagihanSimulasiBiaya(token, x) {
  keuWajib_(stafDariToken_(token), 'lihat');
  return sbSimulasi_(x);
}

// PDF berkop untuk dibagikan ke calon siswa / orang tua
function waStafTagihanSimulasiBiayaCetak(token, x) {
  keuWajib_(stafDariToken_(token), 'lihat');
  var r = sbSimulasi_(x), c = { kop: kwKop_() }, e = kluE_, s = r.calon, rp = honRp_;
  var tanda = function(ok) { return ok === null ? '–' : (ok ? 'Ya' : 'Tidak'); };
  var awal = r.item.filter(function(t) { return t.kelompok === 'awal'; }), uj = r.item.filter(function(t) { return t.kelompok === 'ujian'; });
  var baris = function(t, i) {
    return '<tr><td class="c">' + (i + 1) + '</td><td>' + e(t.uraian) + (t.alasan ? '<br><span class="kk">' + e(t.alasan) + '</span>' : '') + '</td><td>' + e(t.kapan) + '</td><td class="r">' + rp(t.jumlah) + '</td></tr>';
  };
  var h = '<div class="jd">SIMULASI BIAYA PENDIDIKAN</div><div class="sj">Gambaran biaya calon peserta didik sejak mendaftar sampai kelas akhir</div>' +
    '<table class="id">' + (s.nama ? '<tr><td>Nama calon</td><td>: <b>' + e(s.nama) + '</b></td></tr>' : '') +
    '<tr><td>Jalur pendaftaran</td><td>: ' + e(r.namaJalur) + '</td></tr>' +
    '<tr><td>Kelas tujuan</td><td>: Kelas ' + s.kelas + ' · Paket ' + s.paket + ' (kelas akhir ' + s.kelasAkhir + ', ' + s.lamaTahun + ' tahun pelajaran)</td></tr>' +
    '<tr><td>Tanggal lahir</td><td>: ' + (s.tglLahir ? rlTglIndo_(s.tglLahir) : 'belum diketahui (usia saat ini ' + s.usiaKini + ' tahun)') + ' · usia ' + s.usia + ' tahun pada ' + s.tglDaftar.slice(0, 4) + '</td></tr>' +
    '<tr><td>Rencana tanggal daftar</td><td>: ' + rlTglIndo_(s.tglDaftar) + '</td></tr></table>' +
    '<p class="p"><b>Kriteria biaya pendidikan</b> (dikenakan bila salah satu kriteria tidak terpenuhi)</p>' +
    '<table class="g"><tr><th style="width:6%">No</th><th>Kriteria</th><th style="width:30%">Keadaan calon</th><th style="width:12%">Terpenuhi</th></tr>' +
    r.kriteria.map(function(k, i) { return '<tr><td class="c">' + (i + 1) + '</td><td>' + e(k.teks) + '</td><td>' + e(k.ket) + '</td><td class="c">' + tanda(k.ok) + '</td></tr>'; }).join('') +
    '<tr><td colspan="4"><b>Kesimpulan:</b> biaya pendidikan ' + (r.didik.wajib ? '<b>DIKENAKAN</b>' : '<b>TIDAK dikenakan</b>') + ' (' + e(r.didik.alasan) + ').</td></tr></table>' +
    '<p class="p"><b>A. Biaya saat mendaftar</b></p>' +
    '<table class="g"><tr><th style="width:6%">No</th><th>Uraian</th><th style="width:38%">Waktu bayar</th><th style="width:16%">Jumlah</th></tr>' +
    awal.map(baris).join('') + '<tr><td colspan="3" class="r"><b>Jumlah A</b></td><td class="r"><b>' + rp(r.totalAwal) + '</b></td></tr></table>' +
    '<p class="p"><b>B. Biaya ujian sampai kelas akhir</b> (tagihan muncul ' + r.aturan.hariSebelum + ' hari sebelum ujian)</p>' +
    '<table class="g"><tr><th style="width:6%">No</th><th>Uraian</th><th style="width:38%">Waktu bayar</th><th style="width:16%">Jumlah</th></tr>' +
    (uj.length ? uj.map(baris).join('') : '<tr><td colspan="4" class="c">Tidak ada biaya ujian.</td></tr>') +
    '<tr><td colspan="3" class="r"><b>Jumlah B</b></td><td class="r"><b>' + rp(r.totalUjian) + '</b></td></tr></table>' +
    (r.perTahun.length ? '<p class="p"><b>Rekap per tahun pelajaran</b></p><table class="g"><tr><th style="width:22%">Tahun pelajaran</th><th style="width:10%">Kelas</th><th>Ujian</th><th style="width:16%">Jumlah</th></tr>' +
      r.perTahun.map(function(t) { return '<tr><td class="c">' + e(t.tahun) + '</td><td class="c">' + t.kelas + '</td><td>' + e(t.rincian.join(', ')) + '</td><td class="r">' + rp(t.jumlah) + '</td></tr>'; }).join('') + '</table>' : '') +
    '<p class="p" style="font-size:12pt"><b>Total perkiraan biaya (A + B): ' + rp(r.total) + '</b></p>' +
    (r.saran.length ? '<p class="p"><b>Catatan</b></p>' + kllButir_(r.saran.map(function(t, i) { return [(i + 1) + '.', e(t)]; })) : '') +
    '<p class="kk">' + e(r.pilihan) + '</p>' +
    (r.ubahan.length ? '<p class="kk">Nominal disesuaikan untuk simulasi ini: ' + r.ubahan.map(function(u) { return e(u.label) + ' ' + (u.kunci === 'potongan' ? rp(u.jadi) : rp(u.asli) + ' menjadi ' + rp(u.jadi)); }).join('; ') + '.</p>' : '') +
    '<p class="kk">Simulasi ini bukan tagihan. Besaran mengikuti pengaturan lembaga pada tanggal cetak dan dapat berubah sesuai kebijakan lembaga.</p>' +
    kluTtdKs_(c, 'Bendahara', '', absHariIni_());
  return kluPdf_(kluDok_(c, [h]), 'Simulasi_Biaya_' + (s.nama ? kluNamaBerkas_(s.nama) + '_' : '') + 'Kelas' + s.kelas + '.pdf');
}
