// ============================================================================
// MAPEL TH.E-COURSE vs DAPODIK (v1.195.0): langkah pertama penyamaan nilai rapor. HANYA pasangan mapel yang disimpan di sini;
// tidak ada data Dapodik, Data Induk, atau nilai yang diubah.
// - Sumber: rombel & pembelajaran (mapel) dari alat Tarik-Dapodik, ikut di kiriman terakhir (DapodikKirim.gs, isian mp).
// - Rombel dicocokkan dari namanya. Mapel dicocokkan dari kode referensi Dapodik atau nama; sisanya dipilih admin sekali per program
//   (Script Property DAPODIK_PASANGAN: {"PKT-C|INF": "700201090"}, "-" = tidak dikirim ke Dapodik).
// - Di Dapodik nilai menempel ke pembelajaran rombel. Mapel yang belum ada di sana belum punya tempat nilai.
// ============================================================================
var DPM = {
  PROP: 'DAPODIK_PASANGAN', MAKS_B64: 4 * 1048576, MAKS_ROMBEL: 300, MAKS_MAPEL: 200,
  // kode referensi yang terlihat di menu Pembelajaran Dapodik 2027 (28 Des 2026); mapel lain dicocokkan dari namanya
  KODE: { PAI: '100011070', PAK: '100012050', PAKT: '100013010', PAB: '100014140', PAH: '100015010', PAKH: '100016010', PPKN: '200010300', BIND: '300110000',
    BING: '300210000', MTK: '401000000', IPA: '401100000', IPS: '401200000', IPAS: '401900000', PJOK: '500010000', SBD: '843020100', PMB: '999800413', KTR: '999800414' }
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
// "20261" -> 2026/2027 Ganjil
function dpmPeriode_(s) {
  var m = /^(\d{4})([12])$/.exec(String(s || ''));
  return m ? { tahun: m[1] + '/' + (Number(m[1]) + 1), semester: m[2] === '1' ? 'Ganjil' : 'Genap' } : null;
}

// kelas: [{idRombel, namaRombel, program, kodeMapel, namaMapel, namaTutor}] (Data Induk); dp: rombel Dapodik; pas: pasangan pilihan admin.
// status mapel: 'cocok' | 'belum' (belum ada di rombel itu di Dapodik / belum berpasangan) | 'lewati'
function dpmBanding_(kelas, dp, pas) {
  var perNama = {}, dipakai = {}, rombel = {}, urut = [];
  dp.forEach(function(r) { var k = dpmRombel_(r.nama); (perNama[k] = perNama[k] || []).push(r); });
  kelas.forEach(function(k) {
    if (!rombel[k.idRombel]) { rombel[k.idRombel] = { id: k.idRombel, nama: k.namaRombel, program: k.program, kelas: [] }; urut.push(k.idRombel); }
    rombel[k.idRombel].kelas.push(k);
  });
  var hasil = urut.map(function(id) {
    var r = rombel[id], cocokR = perNama[dpmRombel_(r.nama)] || [], ambil = {}, baris = [];
    if (cocokR.length) dipakai[dpmRombel_(r.nama)] = true;
    cocokR.forEach(function(d) { baris = baris.concat(d.mapel); });
    var cari = function(kode) { return baris.filter(function(m) { return m.kode === kode; })[0] || null; };
    var mapel = r.kelas.map(function(k) {
      var pilih = pas[r.program + '|' + k.kodeMapel] || '', x = { kode: k.kodeMapel, nama: k.namaMapel, tutor: k.namaTutor || '', pilihan: pilih, status: 'belum', dapodik: null };
      if (pilih === '-') { x.status = 'lewati'; return x; }
      var d = pilih ? cari(pilih) : (DPM.KODE[k.kodeMapel] && cari(DPM.KODE[k.kodeMapel])) ||
        baris.filter(function(m) { return dpmNama_(m.nama) === dpmNama_(k.namaMapel) || (m.lokal && dpmNama_(m.lokal) === dpmNama_(k.namaMapel)); })[0];
      if (d) { x.status = 'cocok'; x.dapodik = { id: d.id, kode: d.kode, nama: d.nama, guru: d.guru, jam: d.jam }; (ambil[d.kode] = ambil[d.kode] || []).push(x); }
      return x;
    });
    // satu mapel Dapodik hanya boleh menerima nilai dari satu mapel; pilihan admin didahulukan dari cocok otomatis
    Object.keys(ambil).forEach(function(kd) {
      if (ambil[kd].length < 2) return;
      var tetap = ambil[kd].filter(function(x) { return x.pilihan; })[0] || ambil[kd][0];
      ambil[kd].forEach(function(x) { if (x !== tetap) { x.status = 'belum'; x.dapodik = null; x.bentrok = tetap.nama; } });
    });
    var sisa = {}, n = { cocok: 0, belum: 0, lewati: 0 };
    baris.forEach(function(m) { if (!ambil[m.kode]) sisa[m.kode] = { kode: m.kode, nama: m.nama, jam: m.jam }; });
    mapel.forEach(function(x) { n[x.status]++; });
    return { id: r.id, nama: r.nama, program: r.program, adaDapodik: cocokR.length > 0, jumlah: n, mapel: mapel, sisa: Object.keys(sisa).map(function(k) { return sisa[k]; }) };
  });
  hasil.sort(function(a, b) { return String(a.nama).localeCompare(String(b.nama), 'id', { numeric: true }); });
  return { rombel: hasil, rombelLain: dp.filter(function(r) { return !dipakai[dpmRombel_(r.nama)]; }).map(function(r) { return { nama: r.nama, jenis: r.jenis, mapel: r.mapel.length }; }) };
}

function dpmKiriman_() {
  var f = dpkKirimBerkas_(dpkKirimAtur_().berkas), d = null;
  try { d = f && JSON.parse(f.getBlob().getDataAsString('UTF-8')); } catch (e) {}
  return d || {};
}
function dpmSusun_() {
  var d = dpmKiriman_(), mp = d.mp;
  if (!mp || !mp.rombel) return { ada: false, adaSiswa: !!(d.pd && d.pd.length) };
  var h = dpmBanding_(absKelas_(''), mp.rombel, dpmPasangan_()), per = dpmPeriode_(mp.semester), kini = nilPeriode_();
  h.ada = true; h.waktu = mp.waktu || ''; h.periode = per;
  h.semesterBeda = !!per && (per.tahun !== kini.tahun || per.semester !== kini.semester) ? kini.semester + ' ' + kini.tahun : '';
  return h;
}

function waAdminDapodikMapelBaca(token) {
  wajibAdmin_(token);
  return dpmSusun_();
}

// kodeDapodik: kode mapel Dapodik | '-' (tidak dikirim) | '' (kembali ke pencocokan otomatis). Berlaku untuk semua rombel program itu.
function waAdminDapodikMapelPasang(token, program, kodeMapel, kodeDapodik) {
  var p = wajibAdmin_(token);
  program = String(program || '').trim(); kodeMapel = String(kodeMapel || '').trim(); kodeDapodik = String(kodeDapodik || '').trim();
  if (!absKelas_('').some(function(k) { return k.program === program && k.kodeMapel === kodeMapel; })) throw new Error('Mapel tidak ditemukan di program ini.');
  if (kodeDapodik && !/^(-|\d{4,12})$/.test(kodeDapodik)) throw new Error('Kode mapel Dapodik tidak dikenali.');
  var kunci = program + '|' + kodeMapel;
  dpkKirimKunci_(function() {
    var pas = dpmPasangan_();
    if (kodeDapodik && kodeDapodik !== '-') {
      var lain = Object.keys(pas).filter(function(k) { return k !== kunci && k.indexOf(program + '|') === 0 && pas[k] === kodeDapodik; })[0];
      if (lain) throw new Error('Mapel Dapodik itu sudah dipasangkan dengan ' + lain.split('|')[1] + '. Lepaskan dulu pasangannya.');
    }
    if (kodeDapodik) pas[kunci] = kodeDapodik; else delete pas[kunci];
    PropertiesService.getScriptProperties().setProperty(DPM.PROP, JSON.stringify(pas));
  });
  catat_(p.peran, '', p.nama, 'Pasangan mapel Dapodik', kunci + ' -> ' + (kodeDapodik || 'otomatis'), 'OK');
  return dpmSusun_();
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
