// ============================================================================
// MAPEL TH.E-COURSE vs DAPODIK (v1.195.0): langkah pertama penyamaan nilai rapor. Yang disimpan di sini hanya pasangan mapel, dan
// NAMA MAPEL di Data Induk bila admin memilih menyamakannya. Dapodik dan nilai tidak diubah.
// - Sumber: rombel & pembelajaran (mapel) dari alat Tarik-Dapodik, ikut di kiriman terakhir (DapodikKirim.gs, isian mp).
// - Rombel dicocokkan dari namanya. Mapel dicocokkan dari kode referensi Dapodik atau nama; sisanya dipilih admin sekali per program
//   (Script Property DAPODIK_PASANGAN: {"PKT-C|INF": "700201090"}).
// - v1.198.1: "tidak dikirim ke Dapodik" berlaku per ROMBEL ({"#<id rombel>|BING": "-"}), karena mapel yang sama bisa ada di A5 tetapi belum di A2.
//   Pilihan lama per program ({"PKT-A|BING": "-"}) diabaikan.
// - v1.197.0: mapel yang hanya ada di Dapodik bisa mengambil nilai mapel TH.E-Course yang setara, walau mapel itu sudah berpasangan
//   ({"PKT-C|+700201090": "INF"}): satu nilai mengisi dua mapel Dapodik. Selalu pilihan admin, tidak pernah ditebak.
// - Di Dapodik nilai menempel ke pembelajaran rombel. Mapel yang belum ada di sana belum punya tempat nilai.
// ============================================================================
var DPM = {
  PROP: 'DAPODIK_PASANGAN', MAKS_B64: 4 * 1048576, MAKS_ROMBEL: 300, MAKS_MAPEL: 200,
  // kode referensi yang terlihat di menu Pembelajaran Dapodik 2027 (28 Des 2026); mapel lain dicocokkan dari namanya
  KODE: { PAI: '100011070', PAK: '100012050', PAKT: '100013010', PAB: '100014140', PAH: '100015010', PAKH: '100016010', PPKN: '200010300', BIND: '300110000',
    BING: '300210000', MTK: '401000000', IPA: '401100000', IPS: '401200000', IPAS: '401900000', PJOK: '500010000', SBD: '843020100', PMB: '999800413', KTR: '999800414' },
  // nama resminya, dipakai selama mapel itu belum ada di kiriman
  NAMA: { '100011070': 'Pendidikan Agama Islam dan Budi Pekerti', '100012050': 'Pendidikan Agama Kristen dan Budi Pekerti', '100013010': 'Pendidikan Agama Katholik dan Budi Pekerti',
    '100014140': 'Pendidikan Agama Buddha dan Budi Pekerti', '100015010': 'Pendidikan Agama Hindu dan Budi Pekerti', '100016010': 'Pendidikan Agama Konghuchu dan Budi Pekerti',
    '200010300': 'Pendidikan Pancasila', '300110000': 'Bahasa Indonesia', '300210000': 'Bahasa Inggris', '401000000': 'Matematika (Umum)', '401100000': 'Ilmu Pengetahuan Alam (IPA)',
    '401200000': 'Ilmu Pengetahuan Sosial (IPS)', '401900000': 'Ilmu Pengetahuan Alam dan Sosial (IPAS)', '500010000': 'Pendidikan Jasmani, Olahraga, dan Kesehatan',
    '843020100': 'Seni Budaya', '999800413': 'Pemberdayaan', '999800414': 'Keterampilan' }
};

function dpmRombel_(s) { return String(s || '').toUpperCase().replace(/\s+/g, ''); }
// "Matematika (Umum)" = "Matematika"
function dpmNama_(s) { return dpkNorm_(String(s || '').replace(/\([^)]*\)/g, ' ')); }

// Isi kiriman: JSON {semester, rombel: [{id, nama, tingkat, jenis, mapel: [{id, kode, nama, lokal, guru, jam}]}]} dalam base64.
function dpmBacaKiriman_(b64) {
  b64 = String(b64 || '');
  if (!b64) return null;
  if (b64.length > DPM.MAKS_B64) throw new Error('Daftar mapel Dapodik terlalu besar.');
  var d = null;
  try { d = JSON.parse(Utilities.newBlob(Utilities.base64Decode(b64)).getDataAsString('UTF-8')); } catch (e) {}
  if (!d || !Array.isArray(d.rombel)) throw new Error('Daftar mapel Dapodik tidak bisa dibaca.');
  if (d.rombel.length > DPM.MAKS_ROMBEL) throw new Error('Jumlah rombel Dapodik tidak wajar.');
  var t = function(x, n) { return String(x === null || x === undefined ? '' : x).trim().slice(0, n || 150); };
  return {
    semester: /^\d{5}$/.test(t(d.semester)) ? t(d.semester) : '',
    rombel: d.rombel.filter(function(r) { return r && t(r.nama); }).map(function(r) {
      return { id: t(r.id, 40), nama: t(r.nama, 80), tingkat: t(r.tingkat, 60), jenis: t(r.jenis, 60),
        mapel: (Array.isArray(r.mapel) ? r.mapel : []).slice(0, DPM.MAKS_MAPEL).filter(function(m) { return m && t(m.kode); }).map(function(m) {
          return { id: t(m.id, 40), kode: t(m.kode, 12), nama: t(m.nama), lokal: t(m.lokal), guru: t(m.guru, 100), jam: Number(m.jam) || 0 };
        }) };
    })
  };
}

function dpmPasangan_() {
  try { return JSON.parse(PropertiesService.getScriptProperties().getProperty(DPM.PROP) || '{}') || {}; } catch (e) { return {}; }
}
function dpmKunciLewati_(idRombel, kodeMapel) { return '#' + idRombel + '|' + kodeMapel; }
// Pilihan admin untuk satu mapel di satu rombel: '-' (rombel ini tidak dikirim) | kode Dapodik (berlaku satu program) | ''
function dpmPilih_(pas, k) {
  if (pas[dpmKunciLewati_(k.idRombel, k.kodeMapel)] === '-') return '-';
  var x = pas[k.program + '|' + k.kodeMapel] || '';
  return x === '-' ? '' : x;
}
// "20261" -> 2026/2027 Ganjil
function dpmPeriode_(s) {
  var m = /^(\d{4})([12])$/.exec(String(s || ''));
  return m ? { tahun: m[1] + '/' + (Number(m[1]) + 1), semester: m[2] === '1' ? 'Ganjil' : 'Genap' } : null;
}

// kelas: [{idRombel, namaRombel, program, kodeMapel, namaMapel, namaTutor}] (Data Induk); dp: rombel Dapodik; pas: pasangan pilihan admin.
// status mapel: 'cocok' | 'belum' (belum ada di rombel itu di Dapodik / belum berpasangan) | 'lewati'
// Mapel pilihan berada di rombel tersendiri di Dapodik (jenis "Matapelajaran Pilihan", mis. "C11-EKO"): ikut rombel induknya (C11).
function dpmInduk_(r) {
  var n = dpmRombel_(r.nama);
  return /pilihan/i.test(r.jenis || '') && n.indexOf('-') > 0 ? n.slice(0, n.indexOf('-')) : '';
}
function dpmBanding_(kelas, dp, pas) {
  var perNama = {}, pilihan = {}, dipakai = {}, rombel = {}, urut = [];
  dp.forEach(function(r) {
    var k = dpmRombel_(r.nama), induk = dpmInduk_(r);
    if (induk) (pilihan[induk] = pilihan[induk] || []).push(r); else (perNama[k] = perNama[k] || []).push(r);
  });
  kelas.forEach(function(k) {
    if (!rombel[k.idRombel]) { rombel[k.idRombel] = { id: k.idRombel, nama: k.namaRombel, program: k.program, kelas: [] }; urut.push(k.idRombel); }
    rombel[k.idRombel].kelas.push(k);
  });
  var hasil = urut.map(function(id) {
    var r = rombel[id], cocokR = perNama[dpmRombel_(r.nama)] || [], ambil = {}, baris = [];
    if (cocokR.length) dipakai[dpmRombel_(r.nama)] = true;
    // rombel biasa didahulukan; mapel pilihan membawa nama rombelnya (nilainya masuk ke rombel itu)
    cocokR.forEach(function(d) {
      d.mapel.forEach(function(m) { baris.push({ id: m.id, kode: m.kode, nama: m.nama, lokal: m.lokal, guru: m.guru, jam: m.jam, rombelId: d.id }); });
    });
    (cocokR.length ? pilihan[dpmRombel_(r.nama)] || [] : []).forEach(function(d) {
      d.mapel.forEach(function(m) { baris.push({ id: m.id, kode: m.kode, nama: m.nama, lokal: m.lokal, guru: m.guru, jam: m.jam, rombelId: d.id, rombel: d.nama }); });
    });
    var cari = function(kode) { return baris.filter(function(m) { return m.kode === kode; })[0] || null; };
    var mapel = r.kelas.map(function(k) {
      var pilih = dpmPilih_(pas, k), x = { kode: k.kodeMapel, nama: k.namaMapel, tutor: k.namaTutor || '', pilihan: pilih, status: 'belum', dapodik: null };
      if (pilih === '-') { x.status = 'lewati'; return x; }
      var d = pilih ? cari(pilih) : (DPM.KODE[k.kodeMapel] && cari(DPM.KODE[k.kodeMapel])) ||
        baris.filter(function(m) { return dpmNama_(m.nama) === dpmNama_(k.namaMapel) || (m.lokal && dpmNama_(m.lokal) === dpmNama_(k.namaMapel)); })[0];
      if (d) { x.status = 'cocok'; x.dapodik = { id: d.id, kode: d.kode, nama: d.nama, guru: d.guru, jam: d.jam, rombelId: d.rombelId || '' }; if (d.rombel) x.dapodik.rombel = d.rombel; (ambil[d.kode] = ambil[d.kode] || []).push(x); }
      return x;
    });
    // satu mapel Dapodik hanya boleh menerima nilai dari satu mapel; pilihan admin didahulukan dari cocok otomatis
    Object.keys(ambil).forEach(function(kd) {
      if (ambil[kd].length < 2) return;
      var tetap = ambil[kd].filter(function(x) { return x.pilihan; })[0] || ambil[kd][0];
      ambil[kd].forEach(function(x) { if (x !== tetap) { x.status = 'belum'; x.dapodik = null; x.bentrok = tetap.nama; } });
    });
    var sisa = {}, n = { cocok: 0, belum: 0, lewati: 0 };
    var setara = [];
    baris.forEach(function(m) {
      if (ambil[m.kode] || sisa[m.kode] || setara.some(function(x) { return x.dapodik.kode === m.kode; })) return;
      var sumber = pas[r.program + '|+' + m.kode] || '', k = sumber && r.kelas.filter(function(y) { return y.kodeMapel === sumber; })[0];
      // kode gabungan membedakannya dari pengiriman mapel sumbernya sendiri (DapodikNilai.gs)
      if (k) setara.push({ kode: sumber + '+' + m.kode, sumber: sumber, namaSumber: k.namaMapel, nama: m.nama, dapodik: { id: m.id, kode: m.kode, nama: m.nama, guru: m.guru, jam: m.jam, rombelId: m.rombelId || '', rombel: m.rombel || '' } });
      else sisa[m.kode] = { kode: m.kode, nama: m.nama, jam: m.jam };
    });
    mapel.forEach(function(x) { n[x.status]++; });
    return { id: r.id, nama: r.nama, program: r.program, adaDapodik: cocokR.length > 0, jumlah: n, mapel: mapel, setara: setara, sisa: Object.keys(sisa).map(function(k) { return sisa[k]; }) };
  });
  hasil.sort(function(a, b) { return String(a.nama).localeCompare(String(b.nama), 'id', { numeric: true }); });
  return { rombel: hasil, rombelLain: dp.filter(function(r) { return !dipakai[dpmInduk_(r) || dpmRombel_(r.nama)]; }).map(function(r) { return { nama: r.nama, jenis: r.jenis, mapel: r.mapel.length }; }) };
}

// Acuan nama resmi: {kode: nama} dari seluruh mapel di kiriman, ditambah daftar tetap di atas.
function dpmAcuan_(dp) {
  var o = {};
  Object.keys(DPM.NAMA).forEach(function(k) { o[k] = DPM.NAMA[k]; });
  dp.forEach(function(r) { r.mapel.forEach(function(m) { if (m.nama) o[m.kode] = m.nama; }); });
  return o;
}
// Mapel Data Induk yang namanya berbeda dari nama resmi Dapodik. aman = boleh disamakan: Data Induk dan e-learning dihubungkan lewat
// kunciMapel_/absNormNama_ (isi kurung, tanda baca, dan huruf besar diabaikan), jadi nama yang kuncinya berubah akan memutus nilai diskusi & ujian.
function dpmBedaNama_(kelas, acuan, pas) {
  var per = {}, urut = [], perNama = {};
  Object.keys(acuan).forEach(function(k) { if (!perNama[dpmNama_(acuan[k])]) perNama[dpmNama_(acuan[k])] = k; });
  kelas.forEach(function(k) {
    var pilih = dpmPilih_(pas, k);
    if (!per[k.kodeMapel]) { per[k.kodeMapel] = { kode: k.kodeMapel, nama: k.namaMapel, dp: {} }; urut.push(k.kodeMapel); }
    if (pilih === '-') return;
    var kd = pilih || (acuan[DPM.KODE[k.kodeMapel]] ? DPM.KODE[k.kodeMapel] : '') || perNama[dpmNama_(k.namaMapel)] || '';
    if (kd && acuan[kd]) per[k.kodeMapel].dp[kd] = true;
  });
  var out = [];
  urut.forEach(function(kode) {
    var x = per[kode], kd = Object.keys(x.dp);
    if (!kd.length || kd.every(function(k) { return acuan[k] === x.nama; })) return;
    var baru = acuan[kd[0]], sebab = kd.length > 1 ? 'program' : (kunciMapel_(baru) !== kunciMapel_(x.nama) ? 'sambungan' : '');
    out.push({ kode: kode, nama: x.nama, namaDapodik: kd.map(function(k) { return acuan[k]; }).join(' / '), kodeDapodik: kd.join(' / '), aman: !sebab, sebab: sebab });
  });
  return out.sort(function(a, b) { return a.aman === b.aman ? a.nama.localeCompare(b.nama) : (a.aman ? -1 : 1); });
}

function dpmKiriman_() {
  var f = dpkKirimBerkas_(dpkKirimAtur_().berkas), d = null;
  try { d = f && JSON.parse(f.getBlob().getDataAsString('UTF-8')); } catch (e) {}
  return d || {};
}
function dpmSusun_() {
  var d = dpmKiriman_(), mp = d.mp;
  if (!mp || !mp.rombel) return { ada: false, adaSiswa: !!(d.pd && d.pd.length) };
  var kelas = absKelas_(''), pas = dpmPasangan_(), acuan = dpmAcuan_(mp.rombel);
  var h = dpmBanding_(kelas, mp.rombel, pas), per = dpmPeriode_(mp.semester), kini = nilPeriode_();
  h.bedaNama = dpmBedaNama_(kelas, acuan, pas);
  h.acuan = Object.keys(acuan).map(function(k) { return { kode: k, nama: acuan[k] }; }).sort(function(a, b) { return a.nama.localeCompare(b.nama); });
  h.nilaiTerkirim = dpnAtur_().hasil || {};   // DapodikNilai.gs
  h.ada = true; h.waktu = mp.waktu || ''; h.periode = per;
  h.semesterBeda = !!per && (per.tahun !== kini.tahun || per.semester !== kini.semester) ? kini.semester + ' ' + kini.tahun : '';
  return h;
}

function waAdminDapodikMapelBaca(token) {
  wajibAdmin_(token);
  return dpmSusun_();
}

// kodeDapodik: kode mapel Dapodik | '' (kembali ke pencocokan otomatis). Berlaku untuk semua rombel program itu.
function waAdminDapodikMapelPasang(token, program, kodeMapel, kodeDapodik) {
  var p = wajibAdmin_(token);
  program = String(program || '').trim(); kodeMapel = String(kodeMapel || '').trim(); kodeDapodik = String(kodeDapodik || '').trim();
  if (!absKelas_('').some(function(k) { return k.program === program && k.kodeMapel === kodeMapel; })) throw new Error('Mapel tidak ditemukan di program ini.');
  if (kodeDapodik === '-') throw new Error('Pilihan tidak dikirim sekarang berlaku per rombel. Muat ulang halaman ini, lalu pilih lagi.');   // aplikasi lama
  if (kodeDapodik && !/^\d{4,12}$/.test(kodeDapodik)) throw new Error('Kode mapel Dapodik tidak dikenali.');
  var kunci = program + '|' + kodeMapel;
  dpkKirimKunci_(function() {
    var pas = dpmPasangan_();
    if (kodeDapodik) {
      var lain = Object.keys(pas).filter(function(k) { return k !== kunci && k.indexOf(program + '|') === 0 && pas[k] === kodeDapodik; })[0];
      if (lain) throw new Error('Mapel Dapodik itu sudah dipasangkan dengan ' + lain.split('|')[1] + '. Lepaskan dulu pasangannya.');
    }
    if (kodeDapodik) pas[kunci] = kodeDapodik; else delete pas[kunci];
    PropertiesService.getScriptProperties().setProperty(DPM.PROP, JSON.stringify(pas));
  });
  catat_(p.peran, '', p.nama, 'Pasangan mapel Dapodik', kunci + ' -> ' + (kodeDapodik || 'otomatis'), 'OK');
  return dpmSusun_();
}

// lewati true = mapel ini tidak dikirim ke Dapodik untuk rombel ini saja; false = dikirim lagi. Pasangan satu program tidak berubah.
function waAdminDapodikMapelLewati(token, idRombel, kodeMapel, lewati) {
  var p = wajibAdmin_(token);
  idRombel = String(idRombel || '').trim(); kodeMapel = String(kodeMapel || '').trim(); lewati = lewati === true;
  var k = absKelas_('').filter(function(x) { return x.idRombel === idRombel && x.kodeMapel === kodeMapel; })[0];
  if (!k) throw new Error('Mapel tidak ditemukan di rombel ini.');
  dpkKirimKunci_(function() {
    var pas = dpmPasangan_(), kunci = dpmKunciLewati_(idRombel, kodeMapel);
    if (lewati) pas[kunci] = '-'; else delete pas[kunci];
    PropertiesService.getScriptProperties().setProperty(DPM.PROP, JSON.stringify(pas));
  });
  catat_(p.peran, '', p.nama, 'Pasangan mapel Dapodik', k.namaRombel + ' ' + kodeMapel + ' -> ' + (lewati ? 'tidak dikirim' : 'dikirim'), 'OK');
  return dpmSusun_();
}

// Mapel yang hanya ada di Dapodik mengambil nilai mapel TH.E-Course yang setara. kodeMapel '' = batal. Berlaku untuk semua rombel program itu.
function waAdminDapodikMapelSetara(token, program, kodeDapodik, kodeMapel) {
  var p = wajibAdmin_(token);
  program = String(program || '').trim(); kodeMapel = String(kodeMapel || '').trim(); kodeDapodik = String(kodeDapodik || '').trim();
  if (!/^\d{4,12}$/.test(kodeDapodik)) throw new Error('Kode mapel Dapodik tidak dikenali.');
  if (!absKelas_('').some(function(k) { return k.program === program && (!kodeMapel || k.kodeMapel === kodeMapel); })) throw new Error('Mapel tidak ditemukan di program ini.');
  var kunci = program + '|+' + kodeDapodik;
  dpkKirimKunci_(function() {
    var pas = dpmPasangan_();
    if (kodeMapel) pas[kunci] = kodeMapel; else delete pas[kunci];
    PropertiesService.getScriptProperties().setProperty(DPM.PROP, JSON.stringify(pas));
  });
  catat_(p.peran, '', p.nama, 'Mapel setara Dapodik', program + ' ' + kodeDapodik + ' <- ' + (kodeMapel || 'dibatalkan'), 'OK');
  return dpmSusun_();
}

// Menyamakan NAMA MAPEL di Data Induk dengan nama resmi Dapodik untuk kode yang dipilih admin. Kode mapel tidak berubah.
// Nama dihitung ulang di sini (bukan dari aplikasi), dan yang tidak aman ditolak.
function waAdminDapodikMapelSamakan(token, daftarKode) {
  var p = wajibAdmin_(token), d = dpmKiriman_(), mp = d.mp;
  if (!mp || !mp.rombel) throw new Error('Mapel Dapodik belum ditarik.');
  var pilih = {}, ubah = [];
  (Array.isArray(daftarKode) ? daftarKode : []).forEach(function(k) { pilih[String(k)] = true; });
  ubah = dpmBedaNama_(absKelas_(''), dpmAcuan_(mp.rombel), dpmPasangan_()).filter(function(x) { return x.aman && pilih[x.kode]; });
  if (!ubah.length) throw new Error('Tidak ada nama mapel yang bisa disamakan.');
  ubah.forEach(function(x) { indSimpanInti_(p, 'mapel', { _id: x.kode, 'NAMA MAPEL': x.namaDapodik }); });
  catat_(p.peran, '', p.nama, 'Samakan nama mapel dengan Dapodik', ubah.map(function(x) { return x.nama + ' -> ' + x.namaDapodik; }).join('; '), 'OK');
  absLupakan_();
  var h = dpmSusun_();
  h.disamakan = ubah.length;
  return h;
}

// Pemeriksaan satu rombel sebelum nilai dikirim: siswa yang tidak cocok dan nilai akhir yang masih kosong.
function waAdminDapodikMapelRinci(token, idRombel) {
  wajibAdmin_(token);
  idRombel = String(idRombel || '');
  var d = dpmKiriman_(), rb = (d.mp && d.mp.rombel ? dpmBanding_(absKelas_(''), d.mp.rombel, dpmPasangan_()).rombel : []).filter(function(r) { return r.id === idRombel; })[0];
  if (!rb) throw new Error('Rombel tidak ditemukan, atau mapel Dapodik belum ditarik.');
  var s = dpkDataSim_(), idx = dpkIndeks_(s.sim), diDapodik = {}, out = { id: rb.id, nama: rb.nama, siswa: 0, siswaCocok: 0, siswaMasalah: [], nilaiKosong: [], galatNilai: '' };
  (d.pd || []).forEach(function(p) {
    var w = dpkCari_(idx, p);
    if (w) diDapodik[w.id] = p.rombel || '-';
    if (dpmRombel_(p.rombel) !== dpmRombel_(rb.nama)) return;
    if (!w) out.siswaMasalah.push({ nama: p.nama, sebab: 'Ada di Dapodik, tidak ada di Data Induk' });
    else if (w.rombel !== idRombel) out.siswaMasalah.push({ nama: p.nama, sebab: 'Di TH.E-Course rombelnya ' + (s.rombelSim[w.rombel] || '-') });
  });
  s.sim.forEach(function(w) {
    if (w.rombel !== idRombel || (w.status && w.status !== 'Aktif')) return;
    out.siswa++;
    if (!diDapodik[w.id]) out.siswaMasalah.push({ nama: w.nama, sebab: 'Belum ada di Dapodik' });
    else if (dpmRombel_(diDapodik[w.id]) === dpmRombel_(rb.nama)) out.siswaCocok++;
    // beda rombel dilaporkan dari sisi Dapodik bila rombel itu yang dibuka; dari sisi ini disebut juga supaya nilainya tidak dikira ikut
    else out.siswaMasalah.push({ nama: w.nama, sebab: 'Di Dapodik rombelnya ' + diDapodik[w.id] });
  });
  out.siswaMasalah.sort(function(a, b) { return a.nama.localeCompare(b.nama); });
  try {
    var per = dpmPeriode_(d.mp.semester), l = waStafLeger(token, per ? { idRombel: idRombel, tahun: per.tahun, semester: per.semester } : { idRombel: idRombel });
    rb.mapel.forEach(function(m) {
      if (m.status === 'lewati') return;
      var k = l.wb.filter(function(w) { var n = w.nilai[m.kode]; return n === null || n === undefined; });
      if (k.length) out.nilaiKosong.push({ mapel: m.nama, jumlah: k.length, dari: l.wb.length, nama: k.slice(0, 40).map(function(w) { return w.nama; }) });
    });
  } catch (e) { out.galatNilai = String(e.message || e); }
  return out;
}
