// ============================================================================
// LAPORAN KELULUSAN JENJANG AKHIR (v1.103.0) - terpisah per Paket A / B / C, konsep sama:
//  1. Berita Acara Rapat Kelulusan Dewan Guru (dihadiri Ketua Yayasan)
//  2. SK Penetapan Kelulusan (rekap jumlah global + per jenis kelamin)
//  3. Daftar nama lulusan + nilai UPK
//  4. Biodata lulusan (lembar data induk + lampiran KK, ijazah terakhir, rapor terakhir) - dicetak dari aplikasi
// Analisa calon lulusan: keputusan kelulusan (tab KENAIKAN KELAS, kelas akhir), nilai UPK (tab NILAI, jenis UPK),
// dan kelengkapan lampiran sebelum dicetak.
// ============================================================================
var KLL = { AKHIR: { A: 6, B: 9, C: 12 }, NAMA_PAKET: { A: 'Paket A (setara SD/MI)', B: 'Paket B (setara SMP/MTs)', C: 'Paket C (setara SMA/MA)' } };

function kllPaketSah_(p) { p = String(p || '').toUpperCase(); if (!KLL.AKHIR[p]) throw new Error('Pilih Paket A, B, atau C.'); return p; }

// Data calon lulusan satu paket.
function kllData_(paket, tahun) {
  paket = kllPaketSah_(paket);
  tahun = String(tahun || nilPeriode_().tahun || '').trim();
  var rb = honProgramRombel_(), akhir = KLL.AKHIR[paket], rombelAkhir = {};
  Object.keys(rb).forEach(function(id) {
    var u = knkUraiNama_(rb[id].nama) || {};
    var pk = u.paket || rlPaket_(rb[id].program);
    if (pk === paket && u.kelas === akhir) rombelAkhir[id] = rb[id].nama;
  });
  // siswa kelas akhir: status Aktif atau Lulus
  var w = absBaca_('WARGA BELAJAR'), siswa = [];
  for (var i = 1; i < w.v.length; i++) {
    var g = function(h) { return sTeks_(absNilai_(w, w.v[i], h)).trim(); };
    var id = g('ID WB'), idR = g('ROMBEL'), st = g('STATUS') || 'Aktif';
    if (!id || !rombelAkhir[idR] || (st !== 'Aktif' && st !== 'Lulus')) continue;
    siswa.push({ id: id, nama: g('NAMA WB'), nisn: g('NISN'), jk: /^p/i.test(g('JENIS KELAMIN')) ? 'P' : 'L', idRombel: idR, rombel: rombelAkhir[idR], status: st });
  }
  // keputusan kelulusan
  var kep = {}, kt = knkBaca_();
  for (var k = 1; k < kt.v.length; k++) {
    if (sTeks_(absNilai_(kt, kt.v[k], 'TAHUN')).trim() !== tahun) continue;
    kep[sTeks_(absNilai_(kt, kt.v[k], 'ID WB')).trim()] = sTeks_(absNilai_(kt, kt.v[k], 'KEPUTUSAN')).trim();
  }
  // nilai UPK
  var upk = {}, mapelAda = {}, nm = honNamaMapel_(), tn = absBaca_(NIL.TAB_NILAI, NIL.HDR_NILAI);
  for (var n = 1; n < tn.v.length; n++) {
    var x = tn.v[n];
    if (sTeks_(absNilai_(tn, x, 'JENIS ASESMEN')).trim() !== 'UPK' || sTeks_(absNilai_(tn, x, 'TAHUN PELAJARAN')).trim() !== tahun) continue;
    var idW = sTeks_(absNilai_(tn, x, 'WARGA BELAJAR')).trim(), kode = sTeks_(absNilai_(tn, x, 'MAPEL')).trim(), v = Number(absNilai_(tn, x, 'NILAI'));
    if (!idW || !kode || isNaN(v)) continue;
    (upk[idW] = upk[idW] || {})[kode] = v;
    mapelAda[kode] = true;
  }
  var mapel = Object.keys(mapelAda).map(function(kd) { return { kode: kd, nama: nm[kd] || kd }; }).sort(function(a, b) { return a.nama.localeCompare(b.nama); });
  // lampiran
  var cs = {};
  try { cs = csSiswa_(siswa.map(function(s) { return s.id; })); } catch (e) {}
  siswa.forEach(function(s) {
    s.keputusan = kep[s.id] || (s.status === 'Lulus' ? 'Lulus' : '');
    var nl = upk[s.id] || {}, isi = Object.keys(nl).map(function(kd) { return nl[kd]; });
    s.upk = nl;
    s.rataUpk = isi.length ? Math.round(isi.reduce(function(a, b) { return a + b; }, 0) / isi.length * 100) / 100 : null;
    var lp = (cs[s.id] || {}).lampiran || [], ada = {};
    lp.forEach(function(l) { ada[l.jenis] = true; });
    s.lampiran = { kk: !!ada.kk, ijazah: !!ada.ijazah, rapor: !!ada.rapor };
    s.kurang = ['kk', 'ijazah', 'rapor'].filter(function(j) { return !ada[j]; }).map(function(j) { return { kk: 'KK', ijazah: 'Ijazah terakhir', rapor: 'Rapor terakhir' }[j]; });
  });
  siswa.sort(function(a, b) { return (a.rombel + a.nama).localeCompare(b.rombel + b.nama, 'id', { numeric: true }); });
  var lulus = siswa.filter(function(s) { return s.keputusan === 'Lulus'; });
  var hit = function(arr, jk) { return arr.filter(function(s) { return s.jk === jk; }).length; };
  var ketua = '';
  try { var u = bacaPengguna_().filter(function(x) { return x.status === 'Aktif' && x.peran === 'Superadmin' && !x.peranKustom; })[0]; ketua = u ? u.nama : ''; } catch (e2) {}
  var tutor = [];
  try { tutor = bacaPengguna_().filter(function(x) { return x.status === 'Aktif' && x.peran === 'Tutor'; }).map(function(x) { return x.nama; }).sort(); } catch (e3) {}
  return { paket: paket, namaPaket: KLL.NAMA_PAKET[paket], tahun: tahun, kelasAkhir: akhir, siswa: siswa, mapel: mapel,
    rekap: { total: siswa.length, l: hit(siswa, 'L'), p: hit(siswa, 'P'), lulus: lulus.length, lulusL: hit(lulus, 'L'), lulusP: hit(lulus, 'P'),
      tidak: siswa.filter(function(s) { return s.keputusan === 'Tidak Lulus'; }).length, belum: siswa.filter(function(s) { return !s.keputusan; }).length },
    ketuaYayasan: ketua, tutor: tutor };
}

function kllWajib_(token) { return stafDariToken_(token); }

// v1.103.1: fitur resmi terbuka setelah UPK dilaksanakan: ada masa ujian UPK ditetapkan yang sudah berakhir,
// atau nilai UPK sudah diinput. Sebelum itu hanya pratinjau DRAF (tanda air, tanpa cap & tanda tangan).
function kllUpkSelesai_(d) {
  var hari = absHariIni_();
  try {
    var m = muSemua_().filter(function(x) { return x.jenis === 'UPK' && x.status === 'Ditetapkan' && x.sampai && x.sampai < hari; })[0];
    if (m) return { selesai: true, alasan: 'UPK ' + m.nama + ' selesai ' + m.sampai };
  } catch (e) {}
  if (d && d.mapel && d.mapel.length) return { selesai: true, alasan: 'Nilai UPK sudah diinput' };
  return { selesai: false, alasan: 'UPK belum dilaksanakan: dokumen hanya bisa dilihat sebagai DRAF.' };
}
function kllPaketDaftar_(paket) { return String(paket || '').toUpperCase() === 'SEMUA' ? ['A', 'B', 'C'] : [kllPaketSah_(paket)]; }

// q: {paket: 'A'|'B'|'C'|'SEMUA', tahun}
function waStafKelulusanData(token, q) {
  kllWajib_(token);
  q = q || {};
  var k = kwKop_(), daftarD = kllPaketDaftar_(q.paket).map(function(pk) { return kllData_(pk, q.tahun); }), d;
  if (daftarD.length === 1) d = daftarD[0];
  else {
    d = { paket: 'SEMUA', namaPaket: 'Semua jenjang (Paket A, B, C)', tahun: daftarD[0].tahun, kelasAkhir: '6 / 9 / 12', siswa: [], mapel: [], ketuaYayasan: daftarD[0].ketuaYayasan, tutor: daftarD[0].tutor,
      rekap: { total: 0, l: 0, p: 0, lulus: 0, lulusL: 0, lulusP: 0, tidak: 0, belum: 0 } };
    daftarD.forEach(function(x) {
      x.siswa.forEach(function(s) { s.paket = x.paket; d.siswa.push(s); });
      Object.keys(d.rekap).forEach(function(kk) { d.rekap[kk] += x.rekap[kk]; });
      if (x.mapel.length) d.mapel = d.mapel.concat(x.mapel);
    });
  }
  var st = { selesai: daftarD.some(function(x) { return kllUpkSelesai_(x).selesai; }) };
  st.alasan = st.selesai ? 'UPK sudah dilaksanakan.' : kllUpkSelesai_(null).alasan;
  d.upkSelesai = st.selesai; d.statusUpk = st.alasan;
  d.kepala = k.kepala || ''; d.kota = k.kota || ''; d.lembaga = k.nama || 'PKBM';
  return d;
}

// q: {paket: 'A'|'B'|'C'|'SEMUA', tahun, jenis: 'cover'|'ba'|'sk'|'daftar'|'lengkap', tanggal (yyyy-MM-dd), tempat, nomor, ketuaYayasan}
function waStafKelulusanCetak(token, q) {
  var p = kllWajib_(token);
  q = q || {};
  var c = { kop: kwKop_() }, jenis = String(q.jenis || ''), daftarJ = jenis === 'lengkap' ? ['cover', 'ba', 'sk', 'daftar'] : [jenis];
  var hal = [], lanskap = false, siap = false, dataPk = kllPaketDaftar_(q.paket).map(function(pk) { return kllData_(pk, q.tahun); });
  siap = dataPk.some(function(x) { return kllUpkSelesai_(x).selesai; });
  c.draf = !siap;   // sebelum UPK: DRAF
  dataPk.forEach(function(d) {
    if (dataPk.length > 1 && !d.siswa.length) return;   // global: lewati jenjang tanpa siswa kelas akhir
    daftarJ.forEach(function(j) { var h = kllHalaman_(d, j, q, c); hal = hal.concat(h.hal); if (h.lanskap) lanskap = true; });
  });
  if (!hal.length) throw new Error('Tidak ada siswa kelas akhir untuk dicetak.');
  try { catat_(p.peran, '-', p.nama, 'Cetak laporan kelulusan', jenis + ' Paket ' + q.paket + (c.draf ? ' (draf)' : ''), 'OK'); } catch (eC) {}
  var nmPk = String(q.paket || '').toUpperCase() === 'SEMUA' ? 'Semua_Jenjang' : 'Paket_' + String(q.paket).toUpperCase();
  var nmJ = { cover: 'Cover_Laporan_Kelulusan', ba: 'Berita_Acara_Rapat_Kelulusan', sk: 'SK_Penetapan_Kelulusan', daftar: 'Daftar_Lulusan_Nilai_UPK', lengkap: 'Laporan_Kelulusan_Lengkap' }[jenis] || 'Kelulusan';
  return kluPdf_(kluDok_(c, hal, lanskap), (c.draf ? 'DRAF_' : '') + nmJ + '_' + nmPk + '.pdf');
}
// v1.155.1: blok tanda tangan rapi: baris tempat/tanggal, jabatan, ruang cap & tanda tangan (32 mm; cap 29 mm), nama
// diletakkan per baris tabel sehingga jabatan dan nama kolom kiri & kanan selalu sejajar.
var KLL_TD = 'width:50%;text-align:center;vertical-align:top;font-size:10.5pt;padding:0;border:none';
function kllTtd_(kiri, kanan) {
  var sel = function(x, k) { return '<td style="' + KLL_TD + (x && x.kiri ? ';text-align:left;padding-left:14mm' : '') + '">' + ((x && x[k]) || '') + '</td>'; };
  return '<table style="width:100%;border-collapse:collapse;margin-top:16px;page-break-inside:avoid">' +
    '<tr>' + sel(kiri, 'atas') + sel(kanan, 'atas') + '</tr>' +
    '<tr>' + sel(kiri, 'jabatan') + sel(kanan, 'jabatan') + '</tr>' +
    '<tr><td style="' + KLL_TD + ';height:' + TKS.RUANG_MM + 'mm"></td><td style="' + KLL_TD + ';height:' + TKS.RUANG_MM + 'mm"></td></tr>' +
    '<tr>' + sel(kiri, 'nama') + sel(kanan, 'nama') + '</tr>' +
    '<tr>' + sel(kiri, 'nip') + sel(kanan, 'nip') + '</tr></table>';
}
// butir bernomor dengan indentasi gantung (nomor di kolom sendiri, teks rata kiri-kanan sejajar)
function kllButir_(items) {
  return '<table style="width:100%;border-collapse:collapse">' + items.map(function(it) {
    return '<tr><td style="width:6mm;vertical-align:top;padding:0 0 3px 0;font-size:10.5pt">' + it[0] + '</td><td style="vertical-align:top;text-align:justify;padding:0 0 3px 0;font-size:10.5pt">' + it[1] + '</td></tr>';
  }).join('') + '</table>';
}
// baris label : isi (Menimbang, Mengingat, Menetapkan, PERTAMA, ...) dengan kolom titik dua sejajar
function kllPasal_(rows) {
  return '<table style="width:100%;border-collapse:collapse;margin:4px 0 6px">' + rows.map(function(r) {
    return '<tr><td style="width:26mm;vertical-align:top;padding:2px 0;font-size:10.5pt">' + r[0] + '</td><td style="width:5mm;vertical-align:top;padding:2px 0;font-size:10.5pt">' + (r[0] ? ':' : '') +
      '</td><td style="vertical-align:top;text-align:justify;padding:2px 0;font-size:10.5pt">' + r[1] + '</td></tr>';
  }).join('') + '</table>';
}
// Halaman satu jenis dokumen untuk satu paket. Hasil {hal: [...], lanskap}
function kllHalaman_(d, jenis, q, c) {
  var k = c.kop, e = kluE_;
  var tgl = /^\d{4}-\d{2}-\d{2}$/.test(String(q.tanggal || '')) ? String(q.tanggal) : absHariIni_();
  var tglP = kluTgl_(tgl), tglTanpaHari = tglP.replace(/^[^,]+,\s*/, ''), hari = tglP.split(',')[0];
  var lembaga = k.nama || 'PKBM', ketua = String(q.ketuaYayasan || d.ketuaYayasan || '').trim(), tempat = String(q.tempat || '').trim() || 'ruang rapat ' + lembaga;
  var nomor = String(q.nomor || '').trim(), kota = k.kota || '';
  var lulus = d.siswa.filter(function(s) { return s.keputusan === 'Lulus'; }), r = d.rekap;
  // DRAF: tanpa cap & tanda tangan otomatis
  var ksNama = k.kepala ? (c.draf ? '<b><u>' + e(k.kepala) + '</u></b>' : ttdKsNama_('<b><u>' + e(k.kepala) + '</u></b>')) : '<b><u>..............................</u></b>';
  var judulPaket = 'PROGRAM ' + d.namaPaket.toUpperCase();
  var hal, lanskap = false;
  if (jenis === 'cover') {
    var logo = k.logo || kluLogoBawaan_();
    hal = [{ html: '<div style="position:relative;height:296mm;text-align:center;padding-top:22mm;box-sizing:border-box">' +
      (logo ? '<div style="width:70mm;height:70mm;margin:0 auto 14mm;background:url(data:image/png;base64,' + logo + ') center / contain no-repeat;-webkit-print-color-adjust:exact;print-color-adjust:exact"></div>' : '') +
      '<div style="font-size:22pt;font-weight:bold;letter-spacing:1px">LAPORAN KELULUSAN</div>' +
      '<div style="font-size:15pt;font-weight:bold;margin-top:6mm">PESERTA DIDIK ' + e(judulPaket) + '</div>' +
      '<div style="font-size:13pt;margin-top:4mm">KELAS ' + d.kelasAkhir + ' · TAHUN PELAJARAN ' + e(d.tahun) + '</div>' +
      '<div style="font-size:11pt;margin-top:22mm;line-height:1.7">Berisi:<br>1. Berita Acara Rapat Dewan Guru<br>2. Surat Keputusan Penetapan Kelulusan<br>3. Daftar Lulusan dan Nilai UPK<br>4. Biodata Lulusan</div>' +
      '<div style="position:absolute;left:0;right:0;bottom:6mm;text-align:center">' +
      (k.yayasan ? '<div style="font-size:12pt;font-weight:bold">' + e(String(k.yayasan).toUpperCase()) + '</div>' : '') +
      '<div style="font-size:18pt;font-weight:bold">' + e(lembaga.toUpperCase()) + '</div>' +
      (k.baris || []).slice().sort(function(a, b) { return String(b).length - String(a).length; }).map(function(b) { return '<div style="font-size:8.5pt">' + e(b) + '</div>'; }).join('') +
      '<div style="font-size:13pt;font-weight:bold;margin-top:4mm">' + e(String(d.tahun).split('/').pop() || '') + '</div></div></div>', tanpaKop: true }];
  } else if (jenis === 'ba') {
    var hadir = [['Ketua Yayasan', ketua || '..............................'], ['Kepala ' + lembaga, k.kepala || '..............................']]
      .concat(d.tutor.map(function(t) { return ['Tutor', t]; }));
    hal = ['<div class="jd">BERITA ACARA RAPAT DEWAN GURU<br>PENETAPAN KELULUSAN PESERTA DIDIK ' + e(judulPaket) + '</div><div class="sj">Tahun Pelajaran ' + e(d.tahun) + (nomor ? ' · Nomor: ' + e(nomor) : '') + '</div>' +
      '<p class="p">Pada hari ini <b>' + e(hari) + '</b>, tanggal <b>' + e(tglTanpaHari) + '</b>, bertempat di ' + e(tempat) + ', telah dilaksanakan rapat dewan guru (tutor) ' + e(lembaga) +
      ' untuk menetapkan kelulusan peserta didik kelas ' + d.kelasAkhir + ' ' + e(d.namaPaket) + ' tahun pelajaran ' + e(d.tahun) + '. Rapat dipimpin oleh Kepala ' + e(lembaga) +
      ' dan dihadiri oleh Ketua Yayasan' + (ketua ? ' (' + e(ketua) + ')' : '') + ' beserta dewan guru sebagaimana daftar hadir terlampir.</p>' +
      '<p class="p"><b>Dasar pertimbangan</b> kelulusan peserta didik:</p><ol class="p" style="margin-top:0">' +
      '<li>Telah menyelesaikan seluruh program pembelajaran pada jenjang ' + e(d.namaPaket) + ';</li>' +
      '<li>Memperoleh nilai sikap/perilaku minimal baik;</li>' +
      '<li>Telah mengikuti Ujian Pendidikan Kesetaraan (UPK) yang diselenggarakan satuan pendidikan;</li>' +
      '<li>Hasil pertimbangan rapat dewan guru atas capaian pembelajaran dan kehadiran peserta didik.</li></ol>' +
      '<p class="p"><b>Hasil rapat</b> menetapkan bahwa dari <b>' + r.total + '</b> peserta didik kelas akhir (laki-laki ' + r.l + ', perempuan ' + r.p + '):</p>' +
      '<table class="g" style="width:70%;margin:0 auto 6px"><tr><th>Keterangan</th><th>Laki-laki</th><th>Perempuan</th><th>Jumlah</th></tr>' +
      '<tr><td>Dinyatakan LULUS</td><td class="c">' + r.lulusL + '</td><td class="c">' + r.lulusP + '</td><td class="c"><b>' + r.lulus + '</b></td></tr>' +
      '<tr><td>Tidak lulus / belum ditetapkan</td><td class="c">' + (r.l - r.lulusL) + '</td><td class="c">' + (r.p - r.lulusP) + '</td><td class="c">' + (r.total - r.lulus) + '</td></tr></table>' +
      '<p class="p">Daftar nama peserta didik yang dinyatakan lulus dan nilai UPK tercantum dalam lampiran Surat Keputusan Kepala ' + e(lembaga) + ' tentang Penetapan Kelulusan. ' +
      'Demikian berita acara ini dibuat dengan sebenarnya untuk dapat dipergunakan sebagaimana mestinya.</p>' +
      kllTtd_({ atas: '&nbsp;', jabatan: 'Ketua Yayasan,', nama: '<b><u>' + e(ketua || '..............................') + '</u></b>' },
        { atas: e(kota ? kota + ', ' : '') + e(tglTanpaHari), jabatan: 'Kepala ' + e(lembaga) + ',', nama: ksNama }),
      '<div class="jd">DAFTAR HADIR RAPAT DEWAN GURU<br>PENETAPAN KELULUSAN ' + e(judulPaket) + '</div><div class="sj">' + e(tglP) + ' · ' + e(tempat) + '</div>' +
      '<table class="g"><tr><th style="width:6%">No</th><th>Nama</th><th style="width:22%">Jabatan</th><th style="width:28%">Tanda tangan</th></tr>' +
      hadir.map(function(h, i) { return '<tr><td class="c">' + (i + 1) + '</td><td>' + e(h[1]) + '</td><td>' + e(h[0]) + '</td><td style="height:22px">' + (i + 1) + '.</td></tr>'; }).join('') +
      [1, 2, 3].map(function(x) { return '<tr><td class="c">' + (hadir.length + x) + '</td><td></td><td></td><td style="height:22px">' + (hadir.length + x) + '.</td></tr>'; }).join('') + '</table>'];
  } else if (jenis === 'sk') {
    hal = ['<div class="jd">KEPUTUSAN KEPALA ' + e(lembaga.toUpperCase()) + '<br>NOMOR: ' + e(nomor || '........................................') + '</div>' +
      '<div class="jd" style="font-size:11pt">TENTANG<br>PENETAPAN KELULUSAN PESERTA DIDIK ' + e(judulPaket) + '<br>TAHUN PELAJARAN ' + e(d.tahun) + '</div>' +
      '<div class="sj" style="font-weight:bold">KEPALA ' + e(lembaga.toUpperCase()) + ',</div>' +
      kllPasal_([
        ['Menimbang', kllButir_([
          ['a.', 'bahwa peserta didik kelas ' + d.kelasAkhir + ' ' + e(d.namaPaket) + ' telah menyelesaikan program pembelajaran dan mengikuti Ujian Pendidikan Kesetaraan;'],
          ['b.', 'bahwa berdasarkan hasil rapat dewan guru tanggal ' + e(tglTanpaHari) + ' perlu menetapkan kelulusan peserta didik dengan Surat Keputusan Kepala ' + e(lembaga) + ';']])],
        ['Mengingat', kllButir_([
          ['1.', 'Undang-Undang Nomor 20 Tahun 2003 tentang Sistem Pendidikan Nasional;'],
          ['2.', 'Peraturan perundang-undangan tentang standar penilaian dan kelulusan pendidikan kesetaraan yang berlaku;'],
          ['3.', 'Berita Acara Rapat Dewan Guru Penetapan Kelulusan ' + e(lembaga) + ' tanggal ' + e(tglTanpaHari) + '.']])]]) +
      '<div class="jd" style="font-size:11pt;margin:8px 0 4px">MEMUTUSKAN:</div>' +
      kllPasal_([
        ['Menetapkan', '<b>KEPUTUSAN KEPALA ' + e(lembaga.toUpperCase()) + ' TENTANG PENETAPAN KELULUSAN PESERTA DIDIK ' + e(judulPaket) + ' TAHUN PELAJARAN ' + e(d.tahun) + '.</b>'],
        ['KESATU', 'Menyatakan peserta didik kelas ' + d.kelasAkhir + ' ' + e(d.namaPaket) + ' tahun pelajaran ' + e(d.tahun) + ' sebanyak <b>' + r.lulus + ' orang</b>, terdiri atas <b>' + r.lulusL +
          ' laki-laki</b> dan <b>' + r.lulusP + ' perempuan</b>, dinyatakan <b>LULUS</b> sebagaimana tercantum dalam lampiran keputusan ini.'],
        ['KEDUA', 'Rekapitulasi peserta didik kelas akhir:<table class="g" style="width:100%;margin-top:4px"><tr><th>Keterangan</th><th style="width:16%">Laki-laki</th><th style="width:16%">Perempuan</th><th style="width:14%">Jumlah</th></tr>' +
          '<tr><td>Peserta didik kelas akhir</td><td class="c">' + r.l + '</td><td class="c">' + r.p + '</td><td class="c">' + r.total + '</td></tr>' +
          '<tr><td>Lulus</td><td class="c">' + r.lulusL + '</td><td class="c">' + r.lulusP + '</td><td class="c"><b>' + r.lulus + '</b></td></tr>' +
          '<tr><td>Tidak lulus / belum ditetapkan</td><td class="c">' + (r.l - r.lulusL) + '</td><td class="c">' + (r.p - r.lulusP) + '</td><td class="c">' + (r.total - r.lulus) + '</td></tr></table>'],
        ['KETIGA', 'Keputusan ini berlaku sejak tanggal ditetapkan, dengan ketentuan apabila di kemudian hari terdapat kekeliruan akan diperbaiki sebagaimana mestinya.']]) +
      kllTtd_(null, { kiri: true, atas: '<table style="border-collapse:collapse;text-align:left"><tr><td style="padding:0 4px 0 0;font-size:10.5pt;border:none">Ditetapkan di</td><td style="padding:0;font-size:10.5pt;border:none">: ' + e(kota || '..........') + '</td></tr>' +
        '<tr><td style="padding:0 4px 0 0;font-size:10.5pt;border:none">Pada tanggal</td><td style="padding:0;font-size:10.5pt;border:none">: ' + e(tglTanpaHari) + '</td></tr></table>',
        jabatan: 'Kepala ' + e(lembaga) + ',', nama: ksNama })];
  } else if (jenis === 'daftar') {
    lanskap = d.mapel.length > 5;
    var kolom = d.mapel.map(function(m) { return '<th style="font-size:8pt">' + e(m.nama) + '</th>'; }).join('');
    hal = ['<div class="jd">LAMPIRAN KEPUTUSAN KEPALA ' + e(lembaga.toUpperCase()) + '</div><div class="sj">Nomor: ' + e(nomor || '..........') + ' · Tanggal: ' + e(tglTanpaHari) + '</div>' +
      '<div class="jd" style="font-size:11pt">DAFTAR PESERTA DIDIK YANG DINYATAKAN LULUS<br>' + e(judulPaket) + ' TAHUN PELAJARAN ' + e(d.tahun) + '</div>' +
      '<table class="g"><tr><th>No</th><th>NISN</th><th>Nama</th><th>L/P</th><th>Rombel</th>' + kolom + '<th>Rata-rata UPK</th><th>Ket.</th></tr>' +
      (lulus.length ? lulus.map(function(s, i) {
        return '<tr><td class="c">' + (i + 1) + '</td><td>' + e(s.nisn) + '</td><td>' + e(s.nama) + '</td><td class="c">' + s.jk + '</td><td>' + e(s.rombel) + '</td>' +
          d.mapel.map(function(m) { var v = s.upk[m.kode]; return '<td class="c">' + (v === undefined ? '-' : v) + '</td>'; }).join('') +
          '<td class="c"><b>' + (s.rataUpk === null ? '-' : s.rataUpk) + '</b></td><td class="c">LULUS</td></tr>';
      }).join('') : '<tr><td colspan="' + (7 + d.mapel.length) + '" class="c">Belum ada peserta didik yang ditetapkan lulus.</td></tr>') +
      '</table><p class="kk">Jumlah lulusan: ' + r.lulus + ' orang (laki-laki ' + r.lulusL + ', perempuan ' + r.lulusP + ').' + (d.mapel.length ? '' : ' Nilai UPK belum diinput (menu Nilai, jenis UPK).') + '</p>' +
      kllTtd_(null, { atas: e(kota ? kota + ', ' : '') + e(tglTanpaHari), jabatan: 'Kepala ' + e(lembaga) + ',', nama: ksNama })];
  } else throw new Error('Jenis dokumen tidak dikenal.');
  return { hal: hal, lanskap: lanskap };
}
