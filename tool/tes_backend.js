// Tes otomatis backend Apps Script (dijalankan di GitHub Actions sebelum build, juga bisa lokal:
//   node tool/tes_backend.js
// Seluruh apps_script/*.gs dimuat ke satu konteks Node dengan tiruan layanan Google, lalu rumus inti diuji.
// Bila ada tes gagal, proses keluar dengan kode 1 sehingga APK tidak dibuat.
'use strict';
const fs = require('fs');
const path = require('path');
const vm = require('vm');
const crypto = require('crypto');

const akar = path.resolve(__dirname, '..');
const dir = path.join(akar, 'apps_script');

// ---------- tiruan layanan Google ----------
function tokoKunci() {
  const m = new Map();
  return {
    getProperty: (k) => (m.has(k) ? m.get(k) : null),
    setProperty: (k, v) => { m.set(k, String(v)); },
    setProperties: (o) => { Object.keys(o).forEach((k) => m.set(k, String(o[k]))); },
    deleteProperty: (k) => { m.delete(k); },
    _peta: m,
  };
}
const props = tokoKunci();
const cache = (() => {
  const m = new Map();
  return { get: (k) => (m.has(k) ? m.get(k) : null), put: (k, v) => { m.set(k, String(v)); }, remove: (k) => { m.delete(k); }, removeAll: (ks) => { ks.forEach((k) => m.delete(k)); },
    getAll: (ks) => { const o = {}; ks.forEach((k) => { if (m.has(k)) o[k] = m.get(k); }); return o; },
    putAll: (o) => { Object.keys(o).forEach((k) => m.set(k, String(o[k]))); }, _peta: m };
})();
const pad = (n) => String(n).padStart(2, '0');
const Utilities = {
  formatDate: (d, tz, f) => {
    const x = new Date(d.getTime() + 7 * 3600000); // WIB
    return f.replace('yyyy', x.getUTCFullYear()).replace('MM', pad(x.getUTCMonth() + 1)).replace('dd', pad(x.getUTCDate()))
      .replace('HH', pad(x.getUTCHours())).replace('mm', pad(x.getUTCMinutes())).replace('ss', pad(x.getUTCSeconds()));
  },
  getUuid: () => crypto.randomUUID(),
  computeHmacSha256Signature: (v, k) => Array.from(crypto.createHmac('sha256', k).update(v).digest()).map((b) => (b > 127 ? b - 256 : b)),
  base64Encode: (b) => Buffer.from(b).toString('base64'),
  base64EncodeWebSafe: (b) => Buffer.from(b).toString('base64').replace(/\+/g, '-').replace(/\//g, '_'),
  computeDigest: (alg, v) => Array.from(crypto.createHash(alg === 'SHA_512' ? 'sha512' : 'sha256').update(String(v), 'utf8').digest()).map((b) => (b > 127 ? b - 256 : b)),
  DigestAlgorithm: { SHA_256: 'SHA_256', SHA_512: 'SHA_512' }, Charset: { UTF_8: 'UTF_8' },
};
const tolak = (nama) => new Proxy({}, { get: (_, p) => () => { throw new Error('Layanan ' + nama + '.' + String(p) + ' tidak tersedia di tes'); } });
const konteks = {
  console, Utilities,
  Session: { getScriptTimeZone: () => 'Asia/Jakarta' },
  PropertiesService: { getScriptProperties: () => props },
  CacheService: { getScriptCache: () => cache },
  LockService: { getScriptLock: () => ({ waitLock() {}, tryLock: () => true, releaseLock() {} }) },
  Logger: { log() {} },
  SpreadsheetApp: tolak('SpreadsheetApp'), DriveApp: tolak('DriveApp'), ScriptApp: tolak('ScriptApp'), UrlFetchApp: tolak('UrlFetchApp'),
  MailApp: tolak('MailApp'), HtmlService: tolak('HtmlService'), ContentService: tolak('ContentService'),
};
konteks.globalThis = konteks;
vm.createContext(konteks);
// Jam seluruh tes dimulai 26 Des 2026 10.00 WIB (tetap berjalan), supaya tes bertanggal contoh tidak gagal sendiri saat
// kalender lewat dan menahan penerbitan (v1.190.0). TES_GESER_HARI=n menggeser jam untuk mencari tes yang peka tanggal.
const geserJam = Date.UTC(2026, 11, 26, 3) - Date.now() + Number(process.env.TES_GESER_HARI || 0) * 864e5;
const kodeJam = `(function (ms) { const A = Date; globalThis.Date = class Date extends A {
  constructor(...a) { if (a.length) super(...a); else super(A.now() + ms); }
  static now() { return A.now() + ms; }
}; })(${geserJam})`;
vm.runInContext(kodeJam, konteks);
vm.runInThisContext(kodeJam);

// ---------- muat semua .gs ----------
const berkas = fs.readdirSync(dir).filter((f) => f.endsWith('.gs')).sort();
for (const f of berkas) {
  const isi = fs.readFileSync(path.join(dir, f), 'utf8');
  try {
    vm.runInContext(isi, konteks, { filename: f });
  } catch (e) {
    console.error('GAGAL memuat ' + f + ': ' + e.message);
    process.exit(1);
  }
}

konteks.bljRpcBanyak_ = (fn, d) => d.map((x) => konteks.bljRpc_(fn, x));   // v1.211.0: tanpa jaringan

// ---------- kerangka tes ----------
let lulus = 0, gagal = 0;
function tes(nama, fn) {
  try { fn(); lulus++; console.log('  ok   ' + nama); }
  catch (e) { gagal++; console.log('  GAGAL ' + nama + '\n        ' + e.message + (process.env.TUMPUK ? '\n' + e.stack : '')); }
}
function sama(a, b, pesan) {
  const x = JSON.stringify(a), y = JSON.stringify(b);
  if (x !== y) throw new Error((pesan || '') + ' diharapkan ' + y + ', didapat ' + x);
}
const g = konteks;

console.log('Tes backend (' + berkas.length + ' berkas .gs dimuat)');

// 1. pembanding versi
tes('rlsBanding_: urutan versi', () => {
  sama(g.rlsBanding_('1.38.0', '1.37.0') > 0, true);
  sama(g.rlsBanding_('1.10.0', '1.9.0') > 0, true);
  sama(g.rlsBanding_('1.38.4', '1.38.4'), 0);
  sama(g.rlsBanding_('1.38.4', '') > 0, true);
  sama(g.rlsBanding_('1.37.9', '1.38.0') < 0, true);
});

// 2. rumus nilai akhir
const aturan = { bobot: { diskusi: 40, uts: 30, uas: 30 }, kkm: 70, predikatA: 90, predikatB: 80 };
tes('nilAkhir_: lengkap', () => {
  const h = g.nilAkhir_(aturan, 80, 70, 90);
  sama([h.akhir, h.predikat, h.lengkap, h.tuntas], [80, 'B', true, true]);
});
tes('nilAkhir_: sementara (UAS belum ada)', () => {
  const h = g.nilAkhir_(aturan, 80, 70, null);
  sama([h.akhir, h.lengkap], [76, false]);
});
tes('nilAkhir_: belum ada komponen', () => sama(g.nilAkhir_(aturan, null, null, null).akhir, null));
tes('nilPredikat_: batas', () => sama([90, 89, 80, 70, 69].map((n) => g.nilPredikat_(aturan, n)), ['A', 'B', 'B', 'C', 'D']));

// 3. kehadiran gabungan
const lewat = {}; for (let n = 1; n <= 10; n++) lewat['1|' + n] = true;
const on = { aktif: true, lewat: 10, wajibLewat: lewat, wajibMulai: { '1|11': true }, hadir: { 'MP1|budi santoso': { '1|1': true, '1|2': true, '1|3': true, '1|11': true } } };
const bm = [{ idMapel: 'MP1', idRombel: 'R1' }];
tes('hdrGabung_: online + tatap muka', () => { const x = g.hdrGabung_(on, 3, 4, bm, 'Budi  Santoso'); sama([x.hadir, x.total, x.persen], [7, 15, 46.7]); });
tes('hdrGabung_: tanpa tatap muka, pembagi hanya TH.E-Course', () => { const x = g.hdrGabung_(on, 0, 0, bm, 'Budi Santoso'); sama([x.hadir, x.total], [4, 11]); });
tes('hdrGabung_: tidak terhubung e-learning', () => { const x = g.hdrGabung_(on, 3, 4, bm, ''); sama([x.hadir, x.total, x.persen], [3, 4, 75]); });
tes('hdrGabung_: tanpa data', () => sama(g.hdrGabung_({ aktif: false }, 0, 0, bm, 'x').persen, null));

// 4. pemetaan nama e-learning -> Data Induk
tes('absNormNama_: rombel & mapel', () => {
  sama(g.absNormNama_('Kelas A5'), g.absNormNama_('A5'));
  sama(g.absNormNama_('Ilmu Pengetahuan Alam dan Sosial (IPAS)'), g.absNormNama_('Ilmu Pengetahuan Alam dan Sosial'));
  sama(g.absNormNama_('Pendidikan Jasmani Olahraga dan Kesehatan (PJOK)'), g.absNormNama_('Pendidikan Jasmani, Olahraga, dan Kesehatan'));
});

// 5. format nilai xlsx: tulis -> baca
tes('nxlSheetXml_ -> dpkBacaSheet_ pulang-pergi', () => {
  const baris = [[{ v: 'Kode format', s: 2 }, { v: 'NILAIv1|UAS|R1|MTK|2026/2027|Ganjil|ABC' }], [], [{ v: 'ID WB' }, { v: 'NISN' }, { v: 'NAMA' }, { v: 'NILAI UAS' }],
    [{ v: 'WB-1' }, { v: '0081234567' }, { v: "Siti 'A\" & <B>" }, { v: 87.5, n: true }]];
  const r = g.dpkBacaSheet_(g.nxlSheetXml_(baris, [10, 10, 10, 10], []), []);
  sama([r[0][1], r[3][0], r[3][1], r[3][2], r[3][3]], ['NILAIv1|UAS|R1|MTK|2026/2027|Ganjil|ABC', 'WB-1', '0081234567', "Siti 'A\" & <B>", '87.5']);
});
tes('nxlKode_: tanda tangan berbeda per jenis & tahan ubah', () => {
  const kelas = { idRombel: 'R1', kodeMapel: 'MTK' }, per = { tahun: '2026/2027', semester: 'Ganjil' };
  const uts = g.nxlKode_('UTS', kelas, per), uas = g.nxlKode_('UAS', kelas, per);
  const bU = uts.split('|'), bA = uas.split('|');
  sama(bU[6] !== bA[6], true, 'tanda tangan UTS = UAS');
  sama(g.nxlTandaTangan_(bU.slice(0, 6)), bU[6], 'verifikasi UTS');
  const ubah = bU.slice(0, 6); ubah[1] = 'UAS';
  sama(g.nxlTandaTangan_(ubah) === bU[6], false, 'kode diubah lolos');
});

// 6. rilis uji -> resmi
function aturRilis(o) { props._peta.clear(); Object.keys(o).forEach((k) => props.setProperty(k, o[k])); }
const CATAT_ASLI = g.catat_;
g.catat_ = () => {};
g.absWaktu_ = () => '2026-11-10 10:00:00';
tes('rlsCekNaik_: lolos (2 penguji, 13 jam, 0 galat)', () => {
  aturRilis({ APP_VERSI_TERBARU: '1.38.5', RILIS_UJI_VERSI: '1.38.6', RILIS_UJI_MS: String(Date.now() - 13 * 3600000), RILIS_UJI_PAKAI: '["U1","U2"]', RILIS_UJI_GALAT: '0', RILIS_UJI_URL: 'u' });
  sama(g.rlsCekNaik_(), '1.38.6');
  sama([props.getProperty('APP_VERSI_TERBARU'), props.getProperty('APP_WAJIB'), props.getProperty('RILIS_SEBELUM_VERSI'), props.getProperty('RILIS_UJI_VERSI')], ['1.38.6', '1', '1.38.5', null]);
});
tes('rlsCekNaik_: tertahan bila ada galat / penguji kurang / belum 12 jam', () => {
  aturRilis({ APP_VERSI_TERBARU: '1.38.5', RILIS_UJI_VERSI: '1.38.6', RILIS_UJI_MS: String(Date.now() - 13 * 3600000), RILIS_UJI_PAKAI: '["U1","U2"]', RILIS_UJI_GALAT: '1' });
  sama(g.rlsCekNaik_(), '');
  props.setProperty('RILIS_UJI_GALAT', '0'); props.setProperty('RILIS_UJI_PAKAI', '["U1"]');
  sama(g.rlsCekNaik_(), '');
  props.setProperty('RILIS_UJI_PAKAI', '["U1","U2"]'); props.setProperty('RILIS_UJI_MS', String(Date.now() - 2 * 3600000));
  sama(g.rlsCekNaik_(), '');
  sama(props.getProperty('APP_VERSI_TERBARU'), '1.38.5');
});
tes('rlsUntuk_: penguji dapat rilis uji (tidak wajib), lainnya rilis resmi (wajib)', () => {
  aturRilis({ APP_VERSI_TERBARU: '1.38.5', APP_URL_UNDUH: 'resmi', RILIS_UJI_VERSI: '1.38.6', RILIS_UJI_URL: 'uji', RILIS_UJI_MS: String(Date.now()), RILIS_UJI_PAKAI: '[]', RILIS_UJI_GALAT: '0', RILIS_PENGUJI: '["T9"]' });
  g.stafDariToken_ = (t) => ({ A: { id: 'A1', peran: 'Admin' }, T: { id: 'T9', peran: 'Tutor' }, X: { id: 'T2', peran: 'Tutor' } }[t]);
  const a = g.rlsUntuk_('A'), t = g.rlsUntuk_('T'), x = g.rlsUntuk_('X'), s = g.rlsUntuk_('');
  sama([a.versi, a.wajib, a.uji], ['1.38.6', false, true], 'admin');
  sama([t.versi, t.uji], ['1.38.6', true], 'penguji');
  sama([x.versi, x.wajib, x.uji], ['1.38.5', true, false], 'bukan penguji');
  sama([s.versi, s.wajib], ['1.38.5', true], 'tanpa token');
});
tes('rlsCekNaik_: resmi lama (< 1.38.5, tanpa tombol Resmikan) -> rilis uji langsung resmi', () => {
  aturRilis({ APP_VERSI_TERBARU: '1.38.4', RILIS_UJI_VERSI: '1.38.8', RILIS_UJI_MS: String(Date.now()), RILIS_UJI_PAKAI: '[]', RILIS_UJI_GALAT: '0', RILIS_UJI_URL: 'u' });
  sama(g.rlsCekNaik_(), '1.38.8');
  sama([props.getProperty('APP_VERSI_TERBARU'), props.getProperty('RILIS_UJI_VERSI')], ['1.38.8', null]);
});
tes('rlsCatatGalat_: galat jaringan diabaikan, galat aplikasi dihitung', () => {
  aturRilis({ RILIS_UJI_VERSI: '1.38.5', RILIS_UJI_GALAT: '0' });
  g.rlsCatatGalat_('aplikasi', '[E101-ABC] Tidak dapat terhubung', '1.38.5');
  g.rlsCatatGalat_('aplikasi', 'Null check operator', '1.38.4');
  sama(props.getProperty('RILIS_UJI_GALAT'), '0');
  g.rlsCatatGalat_('aplikasi', '[E900-XYZ] Null check operator', '1.38.5 web');
  sama(props.getProperty('RILIS_UJI_GALAT'), '1');
});

// 6b. dasbor: absensi & tugas sesi berjalan (v1.38.9)
tes('dsbOnline_: hitung absen sesi berjalan, belum absensi/tugas, kehadiran semester', () => {
  const simpan = {};
  ['taBaca_', 'taInfo_', 'nilPeriode_', 'abSesiWajib_', 'brdMapelBm_', 'abBaca_', 'getSheetData', 'materiTanpaKonten_', 'taParse_', 'hdrOnline_', 'nilSiswaBm_'].forEach((k) => { simpan[k] = g[k]; });
  try {
    g.taBaca_ = () => ({ sesiPerSemester: 3 });
    g.taInfo_ = (c, smt, n) => ({ status: n < 3 ? 'lewat' : 'berjalan' });
    g.nilPeriode_ = () => ({ smt: 1 });
    g.abSesiWajib_ = () => true;
    g.brdMapelBm_ = () => ({ M1: { idRombel: 'R1', rombel: 'Kelas 10', nama: 'MTK' }, M2: { idRombel: 'R1', rombel: 'Kelas 10', nama: 'IPA' } });
    g.abBaca_ = () => [{ smt: 1, n: 3, idMapel: 'M1', kunciNama: g.normNama_('Ani') }, { smt: 1, n: 3, idMapel: 'M2', kunciNama: g.normNama_('Ani') },
      { smt: 1, n: 3, idMapel: 'M1', kunciNama: g.normNama_('Budi') }, { smt: 1, n: 2, idMapel: 'M2', kunciNama: g.normNama_('Budi') }];
    g.materiTanpaKonten_ = () => g.getSheetData('Materi');
    g.getSheetData = (nama) => nama === 'Materi'
      ? [['ID Materi', 'ID Mapel', 'Jenis', 'Status', 'Sesi'], ['D1', 'M1', 'Diskusi', 'Aktif', 'S1-3'], ['D0', 'M1', 'Diskusi', 'Aktif', 'S1-2']]
      : [['ID Rombel', 'ID Materi', 'Nama Siswa'], ['R1', 'D1', 'Ani']];
    g.taParse_ = (c, x) => { const m = /S([0-9])-([0-9])/.exec(String(x)); return m ? { smt: +m[1], n: +m[2] } : null; };
    g.hdrOnline_ = () => ({ aktif: true, lewat: 2, wajibLewat: { '1|1': true, '1|2': true }, hadir: { ['M1|' + g.normNama_('Ani')]: { '1|1': true, '1|3': true } } });
    g.nilSiswaBm_ = () => ({ R1: [{ nama: 'Ani' }, { nama: 'Budi' }, { nama: 'Cici' }] });
    const o = g.dsbOnline_();
    sama([o.adaSesi, o.wb, o.sudahAbsenWb, o.absen, o.wajibAbsen, o.persenAbsen], [true, 3, 2, 3, 6, 50], 'absen');
    sama([o.tugas, o.wajibTugas, o.belumWb, o.belumAbsenWb, o.belumTugasWb], [1, 3, 2, 2, 2], 'belum');
    sama(o.belum.map((x) => x.nama), ['Cici', 'Budi']);
    // semester: Ani M1 hadir 2 dari (2 lewat + 1 berjalan yg diikuti) = 3; sisanya 0 dari 2 (5 pasang) -> 2/13
    sama([o.semHadir, o.semTotal, o.persenSemester], [2, 13, 15]);
  } finally { Object.keys(simpan).forEach((k) => { g[k] = simpan[k]; }); }
});

// 7. tulis-tembus tutor e-learning -> Data Induk (kasus tutor baru seperti Ikman)
function tabelTiruan(baris) {
  const v = baris.map((r) => r.slice());
  const h = {}; v[0].forEach((x, i) => { h[String(x).trim().toUpperCase()] = i; });
  const sh = {
    getLastRow: () => v.length,
    getRange: (r, c, n, m) => ({
      setValue: (x) => { while (v.length < r) v.push(new Array(v[0].length).fill('')); v[r - 1][c - 1] = x; },
      setValues: (xs) => { xs.forEach((row, i) => { v[r - 1 + i] = row.slice(); }); },
      setNumberFormat() { return this; },
    }),
  };
  return { sh, v, h };
}
tes('itSelarasEnroll_: isi kosong, tambah baru, lepas yang dicabut, jangan timpa tutor lain', () => {
  const en = tabelTiruan([
    ['ID ENROLL', 'ROMBEL', 'MAPEL', 'TUTOR', 'AKTIF', 'DICATAT PADA', 'STATUS', 'DIAJUKAN OLEH'],
    ['E1', 'R1', 'MTK', '', true, '', 'Disetujui', ''],          // diampu di e-learning, tutor kosong -> diisi
    ['E2', 'R1', 'GEO', 'TT-IKMAN', true, '', 'Disetujui', ''],  // tidak lagi diampu -> dilepas
    ['E3', 'R3', 'MTK', 'TT-LAIN', true, '', 'Disetujui', ''],   // diampu, tetapi milik tutor lain -> bentrok, tidak ditimpa
  ]);
  g.absBaca_ = (nama) => { if (nama === 'ENROLL MAPEL') return en; throw new Error('tab ' + nama); };
  g.nilPetaBm_ = () => ({ kelas: { 'R1|MTK': [{ idMapel: 'MP1' }], 'R1|GEO': [{ idMapel: 'MP2' }], 'R2|MTK': [{ idMapel: 'MP3' }], 'R3|MTK': [{ idMapel: 'MP4' }] } });
  g.bacaEnrollment_ = () => [{ idPengguna: 'U1', idMapel: 'MP1' }, { idPengguna: 'U1', idMapel: 'MP3' }, { idPengguna: 'U1', idMapel: 'MP4' }, { idPengguna: 'U2', idMapel: 'MP2' }];
  const h = g.itSelarasEnroll_({ id: 'U1', nama: 'Ikman', peran: 'Tutor', status: 'Aktif' }, 'TT-IKMAN');
  sama([h.isi, h.lepas, h.tambah, h.bentrok.length], [1, 1, 1, 1], 'ringkasan');
  sama(en.v[1][3], 'TT-IKMAN', 'E1 diisi');
  sama(en.v[2][3], '', 'E2 dilepas');
  sama(en.v[3][3], 'TT-LAIN', 'E3 tidak ditimpa');
  const baru = en.v[4];
  sama([baru[1], baru[2], baru[3], baru[6]], ['R2', 'MTK', 'TT-IKMAN', 'Disetujui'], 'baris baru R2|MTK');
});
tes('itSelarasEnroll_: tutor nonaktif -> semua penugasannya dilepas', () => {
  const en = tabelTiruan([['ID ENROLL', 'ROMBEL', 'MAPEL', 'TUTOR', 'AKTIF', 'DICATAT PADA', 'STATUS', 'DIAJUKAN OLEH'], ['E1', 'R1', 'MTK', 'TT-X', true, '', 'Disetujui', '']]);
  g.absBaca_ = () => en;
  const h = g.itSelarasEnroll_({ id: 'U1', nama: 'X', peran: 'Tutor', status: 'Nonaktif' }, 'TT-X');
  sama([h.lepas, en.v[1][3]], [1, '']);
});

// 8. pemulihan sesi siswa (token 6 jam habis -> kunci perangkat)
tes('waPulihSesiSiswa: token berlaku, token habis + kunci perangkat, kunci tidak sah', () => {
  g.getSheetData = (nama) => (nama === 'Siswa' ? [['ID Rombel', 'Nama Siswa'], ['ROM-C10', 'Alisya Dwi Andita']] : []);
  g.getNamaRombel_ = () => 'Kelas C10';
  g.getMapelAktifUntukRombel_ = () => [{ id: 'MP-C04', nama: 'Matematika' }];
  g.bcAudiens_ = (k) => ({ KUNCI_SISWA: { jenis: 'siswa', nama: 'ALISYA DWI ANDITA', rombel: 'ROM-C10' }, KUNCI_STAF: { jenis: 'staf', nama: 'X' } }[k] || null);
  cache.put('sis_' + 'T'.repeat(64), JSON.stringify({ nama: 'Alisya Dwi Andita', idRombel: 'ROM-C10' }));
  const a = g.waPulihSesiSiswa('T'.repeat(64), '');
  sama([a.sukses, a.sesi, a.daftarMapel.length], [true, 'T'.repeat(64), 1], 'token berlaku');
  const b = g.waPulihSesiSiswa('HABIS'.repeat(10), 'KUNCI_SISWA');
  sama([b.sukses, b.sesi.length >= 40, b.sesi !== 'HABIS'.repeat(10)], [true, true, true], 'token baru dari kunci');
  sama(g.waPulihSesiSiswa('HABIS'.repeat(10), 'KUNCI_STAF').sukses, false, 'kunci staf');
  sama(g.waPulihSesiSiswa('', 'KUNCI_PALSU').sukses, false, 'kunci palsu');
  g.getSheetData = () => [['ID Rombel', 'Nama Siswa']];
  sama(g.waPulihSesiSiswa('', 'KUNCI_SISWA').sukses, false, 'siswa sudah tidak terdaftar');
});

// 8. PIN warga belajar (v1.39.0)
function lembarTiruan(kepala) {
  const v = [kepala.slice()];
  const rentang = (r, c, nr, nc) => ({
    setNumberFormat() { return this; },
    setValues(x) { for (let i = 0; i < nr; i++) { while (v.length < r + i) v.push(new Array(kepala.length).fill('')); v[r + i - 1] = x[i].slice(); } return this; },
    getValues() { return v.slice(r - 1, r - 1 + nr).map((b) => b.slice(c - 1, c - 1 + nc)); },
  });
  return { v, getDataRange: () => ({ getValues: () => v.map((b) => b.slice()) }), getLastRow: () => v.length, getRange: rentang };
}
function siapPin() {
  const lembar = lembarTiruan(g.PIN.H);
  g.pinSheet_ = () => lembar;
  cache.remove(g.PIN.CK_PETA);
  ['gagalpin_ani', 'gagalpin_budi'].forEach((k) => cache.remove(k));
  g.getSheetData = (nama) => (nama === 'Siswa'
    ? [['ID Rombel', 'Nama Siswa', 'Tanggal Lahir'], ['ROM-C10', 'Ani', '2009-03-03'], ['ROM-C12', 'Budi', '2008-07-15']] : []);
  g.waLoginAsli_ = (nama, tgl) => {
    const r = { Ani: ['ROM-C10', '2009-03-03'], Budi: ['ROM-C12', '2008-07-15'] }[nama];
    return r && r[1] === tgl ? { sukses: true, nama, idRombel: r[0], namaRombel: 'X', daftarMapel: [] } : { sukses: false, pesan: 'tidak cocok' };
  };
  g.absHariIni_ = () => '2026-11-10';
  g.catat_ = () => {};
  g.__API_V = '1.39.0';
  return lembar;
}
tes('pinLemah_: tolak angka berulang, berurutan, tanggal lahir', () => {
  const t = '2009-03-03';
  sama(g.pinLemah_('12345', t) !== '', true, 'kurang dari 6');
  ['111111', '121212', '123123', '123456', '654321', '030309', '090303'].forEach((p) => sama(g.pinLemah_(p, t) !== '', true, p));
  sama(g.pinLemah_('583920', t), '', 'PIN wajar');
});
tes('PIN: tenggang 7 hari, buat, masuk dengan PIN, TH- ditolak, ujian minta PIN', () => {
  siapPin();
  g.__API_V = '1.38.8';
  const lama = g.pinStatus_('Budi', 'ROM-C12', true);
  sama([lama.tercatat, lama.wajib, g.pinPengingat_({ jenis: 'siswa', nama: 'Budi', rombel: 'ROM-C12' })], [false, false, null], 'aplikasi lama: tenggang belum mulai');
  g.__API_V = '1.39.0';
  const st = g.pinStatus_('Ani', 'ROM-C10', true);
  sama([st.ada, st.perlu, st.wajib, st.tenggat, st.sisaHari], [false, true, false, '2026-11-17', 7], 'tenggang');
  g.absHariIni_ = () => '2026-11-18';
  sama(g.pinStatus_('Ani', 'ROM-C10', true).wajib, true, 'lewat tenggang -> wajib');
  const tok = 'P'.repeat(64);
  cache.put('sis_' + tok, JSON.stringify({ nama: 'Ani', idRombel: 'ROM-C10' }));
  g.siswaTerdaftar_ = () => true;
  sama(g.waSiswaPinBuat(tok, '111111').sukses, false, 'PIN lemah ditolak');
  sama(g.waSiswaPinBuat(tok, '583920').sukses, true, 'buat PIN');
  sama(g.pinStatus_('Ani', 'ROM-C10', false).ada, true, 'status ada');
  sama(g.waLogin('Ani', '583920').sukses, true, 'masuk dengan PIN');
  sama(g.waLogin('Ani', 'TH-03032009').sukses, false, 'TH- ditolak setelah punya PIN');
  sama(g.waSiswaPinBuat(tok, '904817', '000000').sukses, false, 'ganti PIN butuh PIN lama');
  cache.remove('gagalpin_ani');
  sama(g.waSiswaPinBuat(tok, '904817', '583920').sukses, true, 'ganti PIN');
  sama(g.waLogin('Ani', '583920').sukses, false, 'PIN lama tidak berlaku');
  cache.remove('gagalpin_ani');
  g.ujJadwalDariUjian_ = () => ({ idUjian: 'U1' });
  g.cariBarisSesiUjian_ = () => null;
  g.nilGerbangUjian_ = () => '';
  g.ujGerbangMulai_ = () => ({ pesan: 'LANJUT' });
  sama(/PIN/.test(g.waMulaiUjian('U1', 'ROM-C10', 'M1', 'Ani', 'KODE').pesan), true, 'ujian tanpa PIN ditolak');
  sama(/salah/.test(g.waMulaiUjian('U1', 'ROM-C10', 'M1', 'Ani', 'KODE', '111222').pesan), true, 'ujian PIN salah');
  sama(g.waMulaiUjian('U1', 'ROM-C10', 'M1', 'Ani', 'KODE', '904817').pesan, 'LANJUT', 'ujian PIN benar lanjut');
});
tes('PIN: salah 5x dikunci, reset oleh tutor rombel, siswa lain tidak terpengaruh', () => {
  siapPin();
  const tok = 'Q'.repeat(64);
  cache.put('sis_' + tok, JSON.stringify({ nama: 'Ani', idRombel: 'ROM-C10' }));
  g.siswaTerdaftar_ = () => true;
  g.waSiswaPinBuat(tok, '583920');
  for (let i = 0; i < 5; i++) g.waLogin('Ani', '000001');
  sama(/30 menit/.test(g.waLogin('Ani', '583920').pesan), true, 'terkunci walau PIN benar');
  sama(g.waLogin('Budi', 'TH-15072008').sukses, true, 'siswa lain tetap bisa (belum punya PIN)');
  g.stafDariToken_ = (t) => ({ TUTOR: { id: 'U7', nama: 'Pak T', peran: 'Tutor' }, LAIN: { id: 'U8', nama: 'Bu L', peran: 'Tutor' } }[t]);
  g.mapelAktifSemua_ = () => [{ idMapel: 'M1', idRombel: 'ROM-C10' }];
  g.bacaEnrollment_ = () => [{ idPengguna: 'U7', idMapel: 'M1' }];
  let galat = '';
  try { g.waStafPinReset('LAIN', 'ROM-C10', 'Ani'); } catch (e) { galat = e.message; }
  sama(/Reset PIN hanya/.test(galat), true, 'tutor rombel lain ditolak');
  sama(g.waStafPinReset('TUTOR', 'ROM-C10', 'Ani').sukses, true, 'tutor rombel me-reset');
  const st = g.pinStatus_('Ani', 'ROM-C10', false);
  sama([st.ada, st.wajib, st.reset], [false, true, true], 'setelah reset wajib buat ulang');
  sama(g.waLogin('Ani', 'TH-03032009').sukses, true, 'masuk lagi dengan TH- setelah reset');
  sama(g.pinPengingat_({ jenis: 'siswa', nama: 'Budi', rombel: 'ROM-C12' }).id, 'PIN-2026-11-10', 'pengingat harian');
});

// 9. Dinas Pendidikan khusus-lihat (v1.39.1)
tes('Dinas: baca tab mapel boleh, tulis ditolak, rapor semester berjalan, konten tanpa tombol ubah', () => {
  const p = { id: 'D1', nama: 'Bidang PNF', peran: 'Dinas Pendidikan' };
  const coba = (fn, args) => { g.__API_FN = fn; g.__API_ARGS = args || []; try { return g.dinasSaring_(p); } catch (e) { return e.message; } };
  ['waStafAbsensi', 'waStafNilai', 'waStafUjianInfo', 'waNotifDaftar', 'waStafRombelSiswa'].forEach((fn) => sama(coba(fn).peran, 'Kepala Sekolah', fn));
  ['waStafMateriSimpan', 'waStafMateriStatus', 'waStafMateriHapus', 'waStafPinReset', 'waStafNilaiInput', 'waStafAbsenWbCatat'].forEach((fn) => sama(/tidak diizinkan/.test(coba(fn)), true, fn));
  const q = { idRombel: 'R1', tahun: '2024/2025', semester: 'Genap' };
  coba('waStafLeger', ['TOKEN', q]);
  sama([q.idRombel, q.tahun, q.semester], ['R1', undefined, undefined], 'leger dipaksa semester berjalan');
  g.__API_FN = 'waStafMateriLengkap';
  const d = g.dinasRapikan_({ items: [{ id: 'M1', boleh: true, bolehNilai: true }], bolehTambah: true });
  sama([d.items[0].boleh, d.items[0].bolehNilai, d.bolehTambah, d.hanyaBaca], [false, false, false, true]);
  g.__API_FN = '';
});

// 10. rapor semester lampau & nilai otomatis (v1.39.2)
function rkTiruan() {
  const rombel = {}, perKelas = {};
  [['a10', 'C10', 'C', 10], ['a11', 'C11', 'C', 11], ['a12', 'C12', 'C', 12], ['b9', 'B9', 'B', 9], ['b8', 'B8', 'B', 8]].forEach(([id, nama, pk, k]) => {
    rombel[id] = { id, nama, paket: pk, kelas: k, program: 'PKT-' + pk };
    (perKelas[pk + k] = perKelas[pk + k] || []).push(id);
    (perKelas['*' + k] = perKelas['*' + k] || []).push(id);
  });
  return { rombel, perKelas, nilai: {}, naik: {} };
}
tes('nilRombelPeriode_: kelas pada semester lampau (C12 kini -> C11 tahun lalu -> C10 -> B9)', () => {
  const rk = rkTiruan(), kini = { tahun: '2026/2027', semester: 'Ganjil' };
  sama(g.nilRombelPeriode_(rk, 'W1', 'a12', { tahun: '2025/2026', semester: 'Genap' }, kini), 'a11', 'Genap 25/26');
  sama(g.nilRombelPeriode_(rk, 'W1', 'a12', { tahun: '2025/2026', semester: 'Ganjil' }, kini), 'a11', 'Ganjil 25/26');
  sama(g.nilRombelPeriode_(rk, 'W1', 'a12', { tahun: '2024/2025', semester: 'Genap' }, kini), 'a10', '24/25');
  sama(g.nilRombelPeriode_(rk, 'W1', 'a12', { tahun: '2023/2024', semester: 'Genap' }, kini), 'b9', 'lintas paket');
  sama(g.nilRombelPeriode_(rk, 'W1', 'a12', kini, kini), 'a12', 'semester berjalan');
  sama(g.nilRombelPeriode_(rk, 'W1', 'a12', { tahun: '2026/2027', semester: 'Ganjil' }, { tahun: '2026/2027', semester: 'Genap' }), 'a12', 'Ganjil tahun yang sama');
  // tinggal kelas: tercatat di KENAIKAN KELAS tahun lalu di C12 -> rapor tahun lalu tetap C12
  rk.naik['W2|2025/2026'] = { idRombel: 'a12', keputusan: 'Tinggal' };
  sama(g.nilRombelPeriode_(rk, 'W2', 'a12', { tahun: '2025/2026', semester: 'Genap' }, kini), 'a12', 'tinggal kelas');
  // nilai tahun lalu tercatat di rombel tertentu -> dipakai lebih dulu
  rk.nilai['W3|2025/2026|Ganjil'] = { a11: 4, a10: 1 };
  sama(g.nilRombelPeriode_(rk, 'W3', 'a12', { tahun: '2025/2026', semester: 'Ganjil' }, kini), 'a11', 'dari NILAI');
});
tes('nilKeputusanLampau_: naik 11->12 disimpulkan, kelulusan kelas akhir, catatan tercatat menang', () => {
  const simpan = g.knkInfoRombel_;
  try {
    g.knkInfoRombel_ = (id) => ({ a11: { kelas: 11, akhir: false }, a12: { kelas: 12, akhir: true } }[id]);
    const rk = rkTiruan();
    rk.naik['W9|2025/2026'] = { idRombel: 'a11', keputusan: 'Tinggal' };
    const h = { rk, utama: 'a11', grup: { a11: [{ id: 'W1' }, { id: 'W9' }] } };
    const k = g.nilKeputusanLampau_(h, 'a12', { tahun: '2025/2026', semester: 'Genap' });
    sama([k.keputusan.W1, k.otomatis.W1, k.keputusan.W9, !!k.otomatis.W9, k.info.kelas], ['Naik', true, 'Tinggal', false, 11]);
    // kelas akhir C12 Genap lampau, WB kini masih di C12 -> Tidak Lulus; kini di kelas lebih tinggi tidak mungkin -> Lulus hanya bila naik
    const h2 = { rk, utama: 'a12', grup: { a12: [{ id: 'W5' }] } };
    sama(g.nilKeputusanLampau_(h2, 'a12', { tahun: '2025/2026', semester: 'Genap' }).keputusan.W5, 'Tidak Lulus');
  } finally { g.knkInfoRombel_ = simpan; }
});
tes('nilAcak_: dari KKM sampai 85, tidak sama semua', () => {
  const at = { kkm: 70 }, isi = new Set();
  for (let i = 0; i < 300; i++) { const n = g.nilAcak_(at); if (n < 70 || n > 85 || n !== Math.round(n)) throw new Error('di luar rentang: ' + n); isi.add(n); }
  sama(isi.size > 8, true, 'bervariasi');
  sama(g.nilAcak_({ kkm: 90 }), 90, 'KKM di atas 85');
});
tes('nilUrutPer_: urutan semester', () => {
  sama(g.nilUrutPer_({ tahun: '2025/2026', semester: 'Genap' }) < g.nilUrutPer_({ tahun: '2026/2027', semester: 'Ganjil' }), true);
  sama(g.nilUrutPer_({ tahun: '2026/2027', semester: 'Ganjil' }) < g.nilUrutPer_({ tahun: '2026/2027', semester: 'Genap' }), true);
});

// 11. arsip per semester & data offline (v1.40.0)
tes('arsSebelum_ & kode template offline', () => {
  sama(g.arsSebelum_({ tahun: '2026/2027', semester: 'Ganjil' }), { tahun: '2025/2026', semester: 'Genap' });
  sama(g.arsSebelum_({ tahun: '2026/2027', semester: 'Genap' }), { tahun: '2026/2027', semester: 'Ganjil' });
  const kode = g.oflKode_('a12', { tahun: '2025/2026', semester: 'Genap' }), b = kode.split('|');
  sama([b.length, b[0], g.nxlTandaTangan_(b.slice(0, 4)) === b[4]], [5, 'OFFv1', true]);
  sama(g.nxlTandaTangan_(['OFFv1', 'a11', '2025/2026', 'Genap']) === b[4], false, 'rombel diubah -> tanda tangan beda');
});
tes('arsBarisPeriode_: tanggal, sesi tatap muka, nilai per periode', () => {
  const per = { tahun: '2026/2027', semester: 'Ganjil', dari: '2026-07-01', sampai: '2026-12-31' };
  const t = { v: [['ID Rombel', 'Waktu Kirim'], ['R', '2026-08-01 10:00'], ['R', '2027-01-05 09:00'], ['R', ''], ['R', '2026-12-31 23:00']] };
  sama(g.arsBarisPeriode_(t, { tab: 'Jawaban', tgl: 'Waktu Kirim' }, per), [1, 4]);
  const simpan = g.arsBacaTab_;
  try {
    g.arsBacaTab_ = () => ({ v: [['ID SESI', 'TANGGAL'], ['S1', '2026-09-01'], ['S2', '2027-02-01']] });
    const pw = { v: [['ID PRESENSI', 'JADWAL'], ['p1', 'S1'], ['p2', 'S2'], ['p3', 'S1']] };
    sama(g.arsBarisPeriode_(pw, { tab: 'PRESENSI WB', tgl: '*SESI' }, per), [1, 3]);
  } finally { g.arsBacaTab_ = simpan; }
  const n = { v: [['ID NILAI', 'TAHUN PELAJARAN', 'SEMESTER'], ['a', '2026/2027', 'Ganjil'], ['b', '2026/2027', 'Genap'], ['c', '2025/2026', 'Ganjil']] };
  sama(g.arsBarisPeriode_(n, { tab: 'NILAI', nilai: true }, per), [1]);
  const k = { v: [['TAHUN', 'ID ROMBEL'], ['2026/2027', 'x'], ['2025/2026', 'y']] };
  sama(g.arsBarisPeriode_(k, { tab: 'KENAIKAN KELAS', naik: true }, per), [1]);
});
tes('arsRaporHtml_: kelas saat itu, keputusan naik, catatan data offline', () => {
  const d = { lembaga: { nama: 'PKBM TH', npsn: '1', alamat: 'Jl. X, Kab. Bandung', kepala: 'Bu KS' }, rombel: { nama: 'C11', program: 'PKT-C' },
    periode: { tahun: '2025/2026', semester: 'Genap', sampai: '2026-06-30' }, aturan: { kkm: 70 }, wali: { nama: 'Pak Wali' }, offline: true,
    mapel: [{ kode: 'MTK', nama: 'Matematika' }], wb: [{ idWb: 'W1', nama: 'Ani', nisn: '123', nilai: { MTK: 82 }, predikat: { MTK: 'B' }, rata: 82, peringkat: 1, kehadiran: { Sakit: 1, Izin: 0, Alpa: 2 } }],
    kenaikan: { info: { kelas: 11, akhir: false, kelasBerikut: 12, tingkatRomawi: 'V', tingkatBerikutRomawi: 'VI' }, keputusan: { W1: 'Naik' } } };
  const h = g.arsRaporHtml_(d, d.wb);
  sama(/Rombel<\/td><td>: C11/.test(h), true, 'rombel C11');
  sama(/<b>NAIK<\/b> ke kelas 12/.test(h), true, 'naik ke 12');
  sama(h.includes('30 Juni 2026'), true, 'tanggal akhir semester');
  sama(h.includes('hardcopy'), true, 'catatan offline');
  sama(h.includes('size:215mm 330mm'), true, 'kertas F4 tegak');
  sama(g.arsLegerHtml_(d).includes('size:330mm 215mm'), true, 'leger F4 mendatar');
  d.kenaikan = { info: { kelas: 12, akhir: true }, keputusan: { W1: 'Lulus' } };
  sama(/<b>LULUS<\/b>/.test(g.arsRaporHtml_(d, d.wb)), true, 'kelulusan');
});
tes('kode akses arsip: dibuat admin, salah ditolak, benar membuka mode ubah, khusus pengguna tertentu', () => {
  const simpan = {};
  ['absBaca_', 'wajibAdmin_', 'arsWajib_', 'arsAmbil_', 'arsLog_', 'bacaPengguna_'].forEach((k) => { simpan[k] = g[k]; });
  try {
    const lembar = lembarTiruan(g.ARS.HDR_KODE);
    lembar.appendRow = (r) => lembar.v.push(r.slice());
    g.absBaca_ = (nama) => {
      const v = lembar.v, h = {};
      v[0].forEach((x, i) => { h[String(x).trim().toUpperCase()] = i; });
      return { sh: { appendRow: (r) => v.push(r.slice()), getRange: (r, c) => ({ setValue: (x) => { v[r - 1][c - 1] = x; } }) }, v: v.map((b) => b.slice()), h };
    };
    const admin = { id: 'A1', nama: 'Admin', peran: 'Admin' }, ks = { id: 'K1', nama: 'Bu KS', peran: 'Kepala Sekolah' };
    g.wajibAdmin_ = () => admin;
    g.arsWajib_ = (tok) => (tok === 'TA' ? admin : ks);
    g.arsAmbil_ = () => ({ id: 'ARS-2025-2026-Genap', tahun: '2025/2026', semester: 'Genap' });
    g.arsLog_ = () => {};
    g.bacaPengguna_ = () => [{ id: 'K1', nama: 'Bu KS', peran: 'Kepala Sekolah', status: 'Aktif' }];
    ['arsgagal_K1', 'arsgagal_A1'].forEach((k) => cache.remove(k));
    const k1 = g.waAdminArsipKodeBuat('TA', 'ARS-2025-2026-Genap', { jam: 2, untuk: 'K1' });
    sama([k1.kode.length, /^[A-Z2-9]{8}$/.test(k1.kode)], [8, true]);
    let galat = '';
    try { g.waStafArsipBukaUbah('TK', 'x', 'SALAH123'); } catch (e) { galat = e.message; }
    sama(/salah/.test(galat), true, 'kode salah');
    try { g.waStafArsipBukaUbah('TA', 'x', k1.kode); galat = ''; } catch (e) { galat = e.message; }
    sama(/bukan untuk Anda/.test(galat), true, 'kode khusus KS tidak berlaku untuk admin');
    sama(g.waStafArsipBukaUbah('TK', 'x', k1.kode.toLowerCase()).sukses, true, 'kode benar (huruf kecil pun)');
    sama(g.arsBolehUbah_('TK', { id: 'ARS-2025-2026-Genap' }), true, 'mode ubah terbuka');
    sama(g.arsBolehUbah_('TX', { id: 'ARS-2025-2026-Genap' }), false, 'sesi lain tetap hanya baca');
  } finally { Object.keys(simpan).forEach((k) => { g[k] = simpan[k]; }); }
});

// v1.187.0: Tutup Semester. Arsip & penghapusan data ditahan sampai Admin menutup semesternya.
function gantiG(obj, fn) {
  const lama = {};
  Object.keys(obj).forEach((k) => { lama[k] = g[k]; g[k] = obj[k]; });
  try { return fn(); } finally { Object.keys(lama).forEach((k) => { g[k] = lama[k]; }); }
}
function galatDari(fn) { try { fn(); } catch (e) { return e.message; } return ''; }
// Lembar kerja tiruan: [rusak] = nilai yang tersimpan tidak sama dengan yang ditulis (untuk menguji pencocokan isi).
function lembarKerja(isi, opsi) {
  const v = isi.map((r) => r.slice()), o = opsi || {};
  const sh = { v, hapus: 0,
    getLastRow: () => v.length, getLastColumn: () => v.reduce((m, r) => Math.max(m, r.length), 0), getMaxRows: () => 1000, getMaxColumns: () => 26,
    getDataRange: () => ({ getValues: () => v.map((r) => r.slice()) }), clear: () => { v.length = 0; }, setFrozenRows() {},
    deleteRows: (n, k) => { if (o.putus && sh.hapus >= o.putus) throw new Error('koneksi putus'); v.splice(n - 1, k); sh.hapus++; },
    getRange: (r, c, nr) => ({ setNumberFormat() { return this; }, setFontWeight() { return this; },
      setValues(x) { for (let i = 0; i < nr; i++) v[r + i - 1] = x[i].map((s) => (typeof s === 'string' ? s.replace(/^'/, '') : s)).map((s) => (o.rusak && s === o.rusak ? 'X' : s)); return this; } }) };
  return sh;
}
function bukuKerja(tab, opsi) {
  const t = {};
  Object.keys(tab || {}).forEach((k) => { t[k] = lembarKerja(tab[k], opsi); });
  return { t, getSheetByName: (n) => t[n] || null, insertSheet: (n) => (t[n] = lembarKerja([], opsi)), getSheets: () => Object.keys(t).map((k) => t[k]), getId: () => 'SS1' };
}
const PER_GJ = { tahun: '2026/2027', semester: 'Ganjil', smt: 1, dari: '2026-07-01', sampai: '2026-12-31' };
const simPeriode = (smt, tahun) => ({ absSim_: () => ({ tahun: tahun || '2026/2027', semester: smt }) });
const JWB = [['ID Rombel', 'Waktu Kirim', 'Jawaban'], ['R', '2026-08-01 10:00', '=1+1'], ['R', '2027-01-15 08:00', 'genap'], ['R', vm.runInContext('new Date(Date.UTC(2026, 8, 1, 3))', konteks), "'007"], ['R', '2026-12-30 09:00', 'akhir']];
function siapTs(o) {
  props.deleteProperty('TS_TUTUP'); props.deleteProperty('TS_KECUALI');
  const catatan = [];
  return Object.assign({ arsLog_: (p, a) => { catatan.push(a); }, catat_: () => {}, absHariIni_: () => '2027-01-20', absWaktu_: () => '2027-01-20 08:00:00', arsSemua_: () => [], arsCari_: () => null,
    wajibAdmin_: () => ({ id: 'A1', nama: 'Admin', peran: 'Admin' }), arsWajib_: () => ({ id: 'A1', nama: 'Admin', peran: 'Admin' }), nilVersiGanti_: () => {}, _catatan: catatan }, simPeriode('Genap'), o || {});
}
tes('Tutup Semester: pemicu harian menahan arsip sampai semester ditutup, dan tidak menyentuh semester berjalan', () => {
  const mulai = [];
  gantiG(siapTs({ bhBersihkan_: () => {}, taSelaraskanSemester_: () => '', arsMulai_: (per, j) => { mulai.push(per.tahun + '|' + per.semester + '|' + j); }, pmlCatatGalat_: (a, b, m) => { throw new Error(m); } }), () => {
    g.pemicuArsipHarian();
    sama(mulai, [], 'belum ditutup -> tidak ada arsip');
    g.tsTulis_('TS_TUTUP', { '2026/2027|Ganjil': { oleh: 'Admin', tgl: '2026-12-28' }, '2026/2027|Genap': { oleh: 'Admin', tgl: '2027-01-20' } });
    g.pemicuArsipHarian();
    sama(mulai, ['2026/2027|Ganjil|Reguler'], 'hanya yang sudah lewat dan ditutup');
  });
});
tes('Tutup Semester: arsip lama yang belum ditutup tidak dijalankan ulang untuk dibersihkan', () => {
  const ubah = [], a = { tahun: '2026/2027', semester: 'Ganjil', jenis: 'Reguler', status: 'Selesai', bersih: '', progres: {} };
  gantiG(siapTs({ bhBersihkan_: () => {}, taSelaraskanSemester_: () => '', arsSemua_: () => [a], arsCari_: (f) => (f(a) ? a : null), arsSimpan_: (x, u) => { ubah.push(u.status); }, arsMulai_: () => {}, arsKerjakan_: () => {} }), () => {
    g.pemicuArsipHarian();
    sama(ubah, []);
    g.tsTulis_('TS_TUTUP', { '2026/2027|Ganjil': { oleh: 'Admin', tgl: '2027-01-12' } });
    g.pemicuArsipHarian();
    sama(ubah, ['Proses']);
  });
});
tes('arsBersihTab_: dihapus hanya setelah isi tiap baris cocok; semester lain utuh', () => {
  gantiG({ SpreadsheetApp: { flush() {} }, arsLog_: () => {} }, () => {
    const utama = lembarKerja(JWB), ss = bukuKerja({});
    gantiG({ arsBacaTab_: () => ({ sh: utama, v: utama.v.map((r) => r.slice()) }) }, () => g.arsBersihTab_(ss, 'Jawaban', PER_GJ, {}));
    sama(utama.v.slice(1).map((r) => r[2]), ['genap']);
    sama(ss.t.Jawaban.v.slice(1).map((r) => [r[1], r[2]]), [['2026-08-01 10:00', '=1+1'], ['2026-09-01 10:00:00', "'007"], ['2026-12-30 09:00', 'akhir']]);
    const u2 = lembarKerja(JWB), rusak = bukuKerja({}, { rusak: 'akhir' });
    const m = galatDari(() => gantiG({ arsBacaTab_: () => ({ sh: u2, v: u2.v.map((r) => r.slice()) }) }, () => g.arsBersihTab_(rusak, 'Jawaban', PER_GJ, {})));
    sama([/belum tersalin/.test(m), u2.v.length], [true, 5], 'isi beda -> tidak ada yang dihapus');
  });
});
tes('arsBersihTab_: terputus di tengah lalu diulang -> arsip tetap lengkap tanpa ganda', () => {
  gantiG({ SpreadsheetApp: { flush() {} }, arsLog_: () => {} }, () => {
    const opsi = { putus: 1 }, utama = lembarKerja(JWB, opsi), ss = bukuKerja({});
    const jalan = () => gantiG({ arsBacaTab_: () => ({ sh: utama, v: utama.v.map((r) => r.slice()) }) }, () => g.arsBersihTab_(ss, 'Jawaban', PER_GJ, {}));
    sama(galatDari(jalan), 'koneksi putus');
    sama(utama.v.length < 5, true, 'sebagian sudah terhapus');
    opsi.putus = 0;
    jalan();
    sama([utama.v.length, ss.t.Jawaban.v.length], [2, 4]);
  });
});
tes('arsTeksBaris_: sel sangat panjang tidak hilang', () => {
  const p = 'a'.repeat(49000) + 'b'.repeat(50000), r = g.arsTeksBaris_(['x', p]);
  sama([r.length, r[1].length, r.slice(2).map((s) => s.replace(/^\[.*?\] /, '')).join('').length], [4, 49000, 50000]);
});
function jalankanArsip(a, utama, ss, tambahan) {
  const file = { moveTo() {} }, fol = { getId: () => 'F' };
  const buka = tambahan && tambahan.gagalBuka;
  return gantiG(Object.assign({ SpreadsheetApp: { flush() {}, openById: () => { if (buka) throw new Error('x'); return ss; }, create: () => { a.dibuatBaru = true; return ss; } }, DriveApp: { getFileById: () => file, getFolderById: () => fol },
    arsCari_: (f) => (f(a) ? a : null), arsSimpan_: (x, u) => { Object.keys(u).forEach((k) => { a[k] = JSON.parse(JSON.stringify(u[k])); }); }, arsRoot_: () => fol, arsSub_: () => fol, arsJadwalLanjut_: () => {},
    absBaca_: () => ({ v: [[]] }), arsCatatan_: () => {}, arsDaftarSalin_: () => [{ tab: 'Jawaban', tgl: 'Waktu Kirim' }], arsBacaTab_: (n) => (n === 'Jawaban' ? { sh: utama, v: utama.v.map((r) => r.slice()) } : null) }, (tambahan && tambahan.g) || {}), () => {
    cache.remove('ars_jalan');
    g.arsKerjakan_();
  });
}
tes('arsKerjakan_: tanpa penutupan hanya menyalin; sesudah ditutup data dipindahkan; arsip ulang tidak mengosongkan salinan', () => {
  gantiG(siapTs(), () => {
    const utama = lembarKerja(JWB), ss = bukuKerja({});
    const a = { id: 'A', tahun: '2026/2027', semester: 'Ganjil', jenis: 'Reguler', status: 'Proses', data: 'SS1', bersih: '', progres: g.arsProgresAwal_(null) };
    jalankanArsip(a, utama, ss);
    sama([a.status, a.bersih, utama.v.length, ss.t.Jawaban.v.length], ['Selesai', '', 5, 4], 'ditahan');
    g.tsTulis_('TS_TUTUP', { '2026/2027|Ganjil': { oleh: 'Admin', tgl: '2027-01-12' } });
    a.status = 'Proses'; a.progres = g.arsProgresAwal_(a);
    jalankanArsip(a, utama, ss);
    sama([a.status, !!a.bersih, utama.v.length, ss.t.Jawaban.v.length], ['Selesai', true, 2, 4], 'dipindahkan');
    a.status = 'Proses'; a.progres = g.arsProgresAwal_(a);
    jalankanArsip(a, utama, ss);
    sama([a.status, ss.t.Jawaban.v.length], ['Selesai', 4], 'diarsipkan ulang: salinan utuh');
    a.status = 'Proses'; a.progres = g.arsProgresAwal_(a);
    const m = galatDari(() => jalankanArsip(a, utama, ss, { gagalBuka: true }));
    sama([/tidak dapat dibuka/.test(m), !!a.dibuatBaru, a.status], [true, false, 'Gagal'], 'arsip tidak dibuat ulang kosong');
  });
});
tes('arsKerjakan_: nilai gagal dibekukan -> berhenti sebelum menghapus', () => {
  gantiG(siapTs(), () => {
    g.tsTulis_('TS_TUTUP', { '2026/2027|Ganjil': { oleh: 'Admin', tgl: '2027-01-12' } });
    const utama = lembarKerja(JWB), a = { id: 'A', tahun: '2026/2027', semester: 'Ganjil', jenis: 'Reguler', status: 'Proses', data: 'SS1', bersih: '', progres: { langkah: 'beku', i: 0, rombel: [{ kini: 'C10' }] } };
    const m = galatDari(() => jalankanArsip(a, utama, bukuKerja({}), { g: { nilHitungLampau_: () => { throw new Error('Supabase tidak menjawab'); } } }));
    sama([m, a.status, utama.v.length], ['Supabase tidak menjawab', 'Gagal', 5]);
    sama(galatDari(() => gantiG({ nilHitungLampau_: () => { const e = new Error('kelas'); e.tanpaKelas = true; throw e; } }, () => g.arsBeku_('A1', PER_GJ, {}, true))), '', 'rombel baru tanpa riwayat dilewati');
  });
});
const DATA_TS = (o) => Object.assign({ periode: PER_GJ, nilai: [{ uts: [], uas: ['Ani'], diskusi: ['Ani', 'Budi'], kkm: [] }], wali: [], unit: 0, rombel: [], mulaiBerikut: '2027-01-11', materi: [] }, o || {});
tes('waAdminSemesterTutup: ditolak selama ada yang belum tuntas atau belum diperiksa; tanda gugur bila bertambah', () => {
  let d = DATA_TS(), arsip = 0;
  const q = { tahun: '2026/2027', semester: 'Ganjil', jumlah: { gagal: 0, bdn: 0, unit: 0, ujian: 0 } };
  const o = siapTs({ tsPeriksa_: () => d, arsMulai_: () => { arsip++; } });
  gantiG(o, () => {
    let m = galatDari(() => g.waAdminSemesterTutup('T', q));
    sama([/Nilai UAS kosong \(1\)/.test(m), /tanpa nilai diskusi \(2\)/.test(m), arsip], [true, true, 0], m);
    g.waAdminSemesterTandai('T', { tahun: q.tahun, semester: q.semester, hal: 'uas', jumlah: 1, alasan: 'Siswa pindah sekolah' });
    g.waAdminSemesterTandai('T', { tahun: q.tahun, semester: q.semester, hal: 'diskusi', jumlah: 1, alasan: 'Mapel tatap muka' });
    m = galatDari(() => g.waAdminSemesterTutup('T', q));
    sama([/UAS/.test(m), /diskusi \(2\)/.test(m)], [false, true], m);
    g.waAdminSemesterTandai('T', { tahun: q.tahun, semester: q.semester, hal: 'diskusi', jumlah: 2, alasan: 'Mapel tatap muka' });
    m = galatDari(() => g.waAdminSemesterTutup('T', { tahun: q.tahun, semester: q.semester, jumlah: { gagal: 0, bdn: null, ujian: 0 } }));
    sama(/belum dinilai \(belum diperiksa\)/.test(m), true, m);
    sama(/minimal 5/.test(galatDari(() => g.waAdminSemesterTandai('T', { tahun: q.tahun, semester: q.semester, hal: 'kkm', jumlah: 2, alasan: 'ya' }))), true);
    sama(g.waAdminSemesterTutup('T', q), { sukses: true, lampau: true });
    sama([arsip, !!g.tsTutup_(PER_GJ), g.tsStatus_().periode.semester, g.tsStatus_().lalu.bisaBuka], [1, true, 'Genap', true]);
    g.waAdminSemesterBuka('T', q);
    sama([g.tsTutup_(PER_GJ), g.tsStatus_().periode.semester], [null, 'Ganjil']);
  });
});
tes('waAdminSemesterTutup: sebelum semester berganti hanya dicatat; dibuka lagi ditolak setelah data dipindahkan', () => {
  let arsip = 0;
  const q = { tahun: '2026/2027', semester: 'Ganjil', jumlah: { gagal: 0, bdn: 0, unit: 0, ujian: 0 } };
  const a = { id: 'A', tahun: '2026/2027', semester: 'Ganjil', progres: { mulaiBersih: true } };
  gantiG(Object.assign(siapTs({ tsPeriksa_: () => DATA_TS({ nilai: [] }), arsMulai_: () => { arsip++; } }), simPeriode('Ganjil')), () => {
    sama(g.waAdminSemesterTutup('T', q).lampau, false);
    sama([arsip, g.tsBolehBersih_(PER_GJ), g.tsTglBersih_(PER_GJ)], [0, true, '2027-01-20']);
    sama(/sudah ditutup/.test(galatDari(() => g.waAdminSemesterTutup('T', q))), true);
    sama(/tidak bisa dibuka lagi/.test(galatDari(() => gantiG({ arsCari_: (f) => (f(a) ? a : null) }, () => g.waAdminSemesterBuka('T', q)))), true);
  });
  props.deleteProperty('TS_TUTUP');
});
tes('tsPeriodeIsi_: semester lama hanya bisa diisi selama belum ditutup', () => {
  gantiG(siapTs(), () => {
    sama([g.tsPeriodeIsi_({}).semester, g.tsPeriodeIsi_({ tahun: '2026/2027', semester: 'Ganjil' }).semester], ['Genap', 'Ganjil']);
    sama(/tidak dapat diisi/.test(galatDari(() => g.tsPeriodeIsi_({ tahun: '2025/2026', semester: 'Genap' }))), true, 'sebelum sistem mulai');
    g.tsTulis_('TS_TUTUP', { '2026/2027|Ganjil': { oleh: 'Admin' } });
    sama(/sudah ditutup/.test(galatDari(() => g.tsPeriodeIsi_({ tahun: '2026/2027', semester: 'Ganjil' }))), true);
  });
  props.deleteProperty('TS_TUTUP');
});
tes('nilInputInti_: UAS semester lama tersimpan di semester itu, bukan semester berjalan', () => {
  const lembar = lembarTiruan(g.NIL.HDR_NILAI);
  gantiG(siapTs({ nilPeran_: () => ({ input: true }), nilAturan_: () => ({}), nilKelasBoleh_: () => [], absKelasCek_: () => ({ idRombel: 'C10', kodeMapel: 'MTK', namaMapel: 'Mat', namaRombel: 'C10', idTutor: 'T1' }), nilHadirKelas_: () => ({}), nilDisBaca_: () => [],
    absWbRombel_: () => [{ id: 'W1', nama: 'Ani' }], ubWbNilai_: (p, k, w) => w, in2KunciMulai_: () => {}, in2KunciSelesai_: () => {}, naBasiRombel_: () => { throw new Error('status ujian semester berjalan tidak boleh disentuh'); },
    absBaca_: () => { const h = {}; g.NIL.HDR_NILAI.forEach((x, i) => { h[x] = i; }); return { sh: lembar, v: lembar.v.map((r) => r.slice()), h }; }, tulisSelSekaligus_: () => {} }), () => {
    sama(g.nilInputInti_({ nama: 'Admin', peran: 'Admin' }, { idRombel: 'C10', kodeMapel: 'MTK', jenis: 'UAS', tahun: '2026/2027', semester: 'Ganjil', nilai: [{ idWb: 'W1', nilai: '80' }] }).tersimpan, 1);
    const i = (x) => g.NIL.HDR_NILAI.indexOf(x), r = lembar.v[1];
    sama([r[i('NILAI')], r[i('SEMESTER')], r[i('TAHUN PELAJARAN')]], ['80', 'Ganjil', '2026/2027']);
  });
});
tes('tsPeriksa_: nilai kosong, di bawah KKM, wali, kalender & materi semester lama', () => {
  const x = (n, o) => Object.assign({ nama: n, akhirManual: false, uts: { nilai: 80 }, uas: { nilai: 80 }, diskusi: 80, lengkap: true, tuntas: true }, o);
  const kl = { idRombel: 'C10', kodeMapel: 'MTK' }, H = ['ID ROMBEL', 'NAMA ROMBEL', 'AKTIF', 'TUTOR'], h = {};
  H.forEach((k, i) => { h[k] = i; });
  gantiG(siapTs({ tsRombelBeda_: () => [{ nama: 'Ani' }], nilKtx_: () => ({ at: { bobot: { uts: 30, uas: 30, diskusi: 40 } }, wb: {} }), nilKelasBoleh_: () => [kl], nilKelasData_: () => ({ peran: { admin: true } }),
    nilRekapKelas_: () => [x('Ani', { uas: { nilai: null }, lengkap: false, tuntas: false }), x('Budi', { tuntas: false }), x('Cici', { akhirManual: true, uts: { nilai: null }, diskusi: null })],
    absBaca_: () => ({ v: [H, ['C10', 'C10', true, ''], ['C9', 'C9', false, ''], ['C11', 'C11', true, 'T1']], h }), taBaca_: () => ({ label: '2026/2027' }), taJadwal_: () => ({ 2: [{ a: new Date(2027, 0, 11) }] }),
    nuSemua_: () => ({ data: [{ BATCH: 'B1', STATUS: 'Menunggu' }, { BATCH: 'B1', STATUS: 'Menunggu' }, { BATCH: 'B2', STATUS: 'Dikonfirmasi' }] }),
    mapelAktifSemua_: () => [{ idMapel: 'M1', namaMapel: 'Mat', idRombel: 'R' }, { idMapel: 'M2', namaMapel: 'Seni', idRombel: 'R' }], taParse_: (c, s) => ({ smt: s === 'S2' ? 2 : 1 }),
    kmMateri_: () => ({ c: { jenis: 1, status: 2, sesi: 3, idMapel: 4 }, sheet: { getDataRange: () => ({ getValues: () => [[], ['Materi', 'Aktif', 'S2', 'M1'], ['Materi', 'Aktif', 'S1', 'M2'], ['Materi', 'Draft', 'S2', 'M2']] }) } }) }), () => {
    const d = g.tsPeriksa_({}, PER_GJ, g.nilPeriode_());
    sama([d.nilai.length, d.nilai[0].uas, d.nilai[0].uts, d.nilai[0].diskusi, d.nilai[0].kkm, d.nilai[0].siswa], [1, ['Ani'], [], [], ['Budi'], 3]);
    sama([d.wali, d.mulaiBerikut, d.materi.map((m) => m.idMapel)], [['C10'], '2027-01-11', ['M2']]);
    sama(g.tsHitung_(d), { uas: 1, uts: 0, diskusi: 0, kkm: 1, wali: 1, unit: 1, rombel: 1, kalender: 0, materi: 1 });
  });
});
tes('pemicu per jam: pengajuan yang selesai otomatis langsung dikirim ke Supabase', () => {
  sama(/naSelesaikanAju_\(\); ulKirim_\(\);/.test(String(g.bljPemicu || '') + fs.readFileSync(path.join(__dirname, '..', 'apps_script', 'Belajar.gs'), 'utf8')), true);
});
tes('idsPindahJejak_: absensi pindah rombel dalam satu kiriman, siswa lain tidak tersentuh', () => {
  const kirim = [];
  gantiG({ SpreadsheetApp: { getActiveSpreadsheet: () => ({ getSheetByName: () => null }) }, in2SheetAtau_: () => null, abUtama_: () => true, idsCatatGanti_: () => {},
    abSemua_: () => [['R-A5', 'M1', 1, 2, 'YOGI', 'Hadir', '2026-08-01 10:00:00', 'cat'], ['R-C11', 'M2', 1, 1, 'Yogi', 'Hadir', '', ''], ['R-A5', 'M1', 1, 2, 'Ani', 'Hadir', '', '']],
    abRpc_: (f, x) => { kirim.push([f, x]); return {}; } }, () => {
    sama(g.idsPindahJejak_({ nama: 'Yogi', rombel: 'R-A5' }, { nama: 'Yogi', rombel: 'R-C11' }).Absensi, 1);
    sama(kirim, [['ab_ubah', { p_tulis: [{ m: 'M1', smt: 1, n: 2, k: g.normNama_('Yogi'), r: 'R-C11', nama: 'Yogi', st: 'Hadir', w: '2026-08-01 10:00:00', c: 'cat' }], p_hapus: [], p_semua: false }]]);
  });
});
tes('tsRombelBeda_: akun tertinggal & data yang masih di mapel rombel lain tertandai; siswa pindahan yang datanya sudah lengkap tidak', () => {
  const s = (nama, rombel, namaRombel, wb) => ({ nama, rombel, namaRombel, wb });
  const a = (nama, idRombel, idMapel, waktu, smt) => ({ idRombel, idMapel, smt: smt || 1, kunciNama: g.normNama_(nama), waktu, waktuMs: Date.parse(waktu.replace(' ', 'T')) });
  let akunYogi = ['R-A5', 'Kelas A5'], jejakYogi = 'R-A5', vJwb = [['ID Rombel', 'Nama Siswa']];
  gantiG({ getSheetData: () => vJwb, sswBacaMenu_: () => ({}), sswCocokkan_: () => {}, mapelAktifSemua_: () => [{ idMapel: 'A', idRombel: 'R-A5' }, { idMapel: 'C', idRombel: 'R-C11' }, { idMapel: 'B7', idRombel: 'R-B7' }, { idMapel: 'B8', idRombel: 'R-B8' }],
    sswBacaBm_: () => ({ namaRombel: { 'R-A5': 'Kelas A5', 'R-C11': 'Kelas C11', 'R-B7': 'Kelas B7', 'R-B8': 'Kelas B8' }, rows: [
      s('Yogi', akunYogi[0], akunYogi[1], { namaRombel: 'C11', status: 'Aktif' }), s('Nadin', 'R-B8', 'Kelas B8', { namaRombel: 'B8', status: 'Aktif' }),
      s('Fachri', 'R-C11', 'Kelas C11', { namaRombel: 'C11', status: 'Aktif' }), s('Keluar', 'R-B8', 'Kelas B8', { namaRombel: 'C11', status: 'Nonaktif' }), s('Baru', 'R-B8', 'Kelas B8', null)] }),
    abBaca_: () => [a('Yogi', jejakYogi, 'A', '2026-11-16 00:01:00'), a('Yogi', jejakYogi, 'C', '2026-10-25 14:00:00'), a('Yogi', jejakYogi, 'C', '2026-11-10 19:05:12'),
      a('Nadin', 'R-B8', 'B8', '2026-11-16 00:01:00'), a('Nadin', 'R-B8', 'B7', '2026-11-11 12:00:00'), a('Fachri', 'R-C11', 'B7', '2026-11-17 22:00:00'), a('Fachri', 'R-C11', 'C', '2026-11-21 14:00:00'),
      a('Fachri', 'R-C11', 'B7', '2027-01-12 09:00:00', 2)] }, () => {
    // Nadin dan Fachri: absensi terakhir di rombel lama, tetapi data di rombel sekarang tidak kurang -> tidak tertandai
    sama(g.tsRombelBeda_({ smt: 1 }), [{ nama: 'Yogi', idRombel: 'R-A5', induk: 'C11', akun: 'Kelas A5', bedaAkun: true, riwayat: [], aktif: 'Kelas C11', jumlahAktif: 2,
      sini: { absensi: 1, diskusi: 0 }, sana: { absensi: 2, diskusi: 0 } }]);
    // kasus Edy: label sudah dipindah, tetapi semua datanya masih di mapel rombel lama (isian massal ikut dihitung, data semester lain tidak)
    const H = ['ID Rombel', 'ID Mapel', 'Jenis', 'Nama Siswa', 'Nilai', 'Waktu Kirim'];
    vJwb = [H, ['R-B8', 'B7', 'Diskusi', 'NADIN', '80', '2026-09-01'], ['R-B8', 'B7', 'Diskusi', 'Nadin', '85', '2027-02-01'], ['R-B8', 'B7', 'Diskusi', 'Nadin', '', '2026-09-08'], ['R-B8', 'B7', 'Tugas', 'Nadin', '90', '2026-09-08']];
    gantiG({ absTgl_: (x) => x }, () => {
      const n = g.tsRombelBeda_({ smt: 1, dari: '2026-07-01', sampai: '2026-12-31' })[0];
      sama([n.nama, n.bedaAkun, n.riwayat, n.aktif, n.sini, n.sana], ['Nadin', false, [], 'Kelas B7', { absensi: 1, diskusi: 0 }, { absensi: 1, diskusi: 1 }]);
    });
    akunYogi = ['R-C11', 'Kelas C11'];   // akun dipindah tanpa riwayat (impor Dapodik lama)
    vJwb = [['ID Rombel', 'Nama Siswa'], ['R-A5', 'YOGI']];
    sama(g.tsRombelBeda_({ smt: 1 })[0], { nama: 'Yogi', idRombel: 'R-C11', induk: 'C11', akun: 'Kelas C11', bedaAkun: false, riwayat: [{ rombel: 'R-A5', nama: 'Kelas A5', jumlah: 4 }], aktif: '', jumlahAktif: 0, sini: null, sana: null });
    const pindah = [];
    gantiG({ wajibAdmin_: () => ({ id: 'A', nama: 'Admin' }), tsStatus_: () => ({ periode: { smt: 1 } }), in2KunciMulai_: () => {}, in2KunciSelesai_: () => {}, in2KunciGagal_: () => {}, catat_: () => {}, idsPindahJejak_: (d, k) => { pindah.push([d.rombel, k.rombel]); return { Absensi: 3 }; } }, () => {
      sama(g.waAdminSemesterRiwayat('T', { nama: 'Yogi', idRombel: 'R-C11' }).jejak, { Absensi: 3 });
      sama(pindah, [['R-A5', 'R-C11']]);
      sama(/Tidak ada riwayat/.test(galatDari(() => g.waAdminSemesterRiwayat('T', { nama: 'Nadin', idRombel: 'R-B8' }))), true);
    });
    jejakYogi = 'R-C11'; vJwb = [['ID Rombel', 'Nama Siswa']];   // riwayat sudah dipindah
    sama(g.tsRombelBeda_({ smt: 1 }).map((x) => x.nama), []);
  });
});
tes('taSelaraskanSemester_: Ganjil -> Genap tepat pada Sesi 1 Semester 2, hanya maju', () => {
  const uji = (hari, smt) => {
    const isi = [['TAHUN PELAJARAN', 'SEMESTER'], ['2026/2027', smt]];
    const sh = { getLastColumn: () => 2, getRange: (r) => ({ getValues: () => [isi[r - 1].slice()], setValues: (v) => { isi[r - 1] = v[0]; } }) };
    gantiG({ taBaca_: () => ({ label: '2026/2027' }), taJadwal_: () => ({ 2: [{ a: '2027-01-11' }] }), absSimBaca_: () => ({ tahun: isi[1][0], semester: isi[1][1] }), simTab_: () => sh,
      taIsoLokal_: (d) => (typeof d === 'string' ? d : hari), perfHapusCache_: () => {}, itsTandai_: () => {}, catat_: () => {} }, () => g.taSelaraskanSemester_());
    return isi[1][1];
  };
  sama([uji('2027-01-10', 'Ganjil'), uji('2027-01-11', 'Ganjil'), uji('2027-02-01', 'Genap')], ['Ganjil', 'Genap', 'Genap']);
});
tes('v1.209.0 Genap -> Ganjil tahun berikutnya: tahun & semester bersama, hanya dari kalender tahun berikutnya', () => {
  const uji = (hari, per, label, s1) => {
    const isi = [['ID', 'SEMESTER', 'LOGO', 'TAHUN PELAJARAN'], ['P', per[1], 'x', per[0]]];
    const sh = { getLastColumn: () => 4, getRange: (r, c, n, l) => ({ getValues: () => [isi[r - 1].slice(c - 1, c - 1 + l)], setValues: (v) => { isi[r - 1].splice(c - 1, l, ...v[0]); } }) };
    let ket = '';
    gantiG({ taBaca_: () => ({ label }), taJadwal_: () => ({ 1: [{ a: s1 }], 2: [{ a: '2028-01-10' }] }), absSimBaca_: () => ({ tahun: isi[1][3], semester: isi[1][1] }), absSim_: () => ({ tahun: per[0], semester: per[1] }), simTab_: () => sh,
      taIsoLokal_: (d) => (typeof d === 'string' ? d : hari), perfHapusCache_: () => {}, itsTandai_: () => {}, catat_: () => {} }, () => { ket = g.taKetGanti_(); g.taSelaraskanSemester_(); });
    return [isi[1].join(' '), ket.indexOf('pada') > 0];
  };
  const lama = 'P Genap x 2026/2027', G = ['2026/2027', 'Genap'];
  sama(uji('2027-07-11', G, '2027/2028', '2027-07-12'), [lama, true], 'belum harinya');
  sama(uji('2027-07-12', G, '2027/2028', '2027-07-12'), ['P Ganjil x 2027/2028', true], 'tepat Sesi 1');
  sama(uji('2027-07-20', G, '2026/2027', '2026-07-13'), [lama, false], 'kalender baru belum dipasang');
  sama(uji('2027-06-20', G, '2027/2028', '2026-07-13'), [lama, false], 'label baru, tanggal masih tahun lama');
  sama(uji('2028-07-20', G, '2028/2029', '2028-07-10'), [lama, false], 'tidak melompati tahun');
  sama(uji('2027-07-20', ['2026/2027', 'Ganjil'], '2027/2028', '2027-07-12')[0], 'P Ganjil x 2026/2027');
});
tes('v1.209.0 Pengaturan Lembaga: tahun & semester terkunci, honor per hadir tidak tampil, tarif lama wajib diisi', () => {
  const sh = lembarSel([['ID', 'NAMA LEMBAGA', 'TAHUN PELAJARAN', 'SEMESTER', 'HONOR PER HADIR', 'NO WA'], ['PKBM', 'Lama', '2026/2027', 'Ganjil', 62500, '']]);
  const baca = () => { const v = sh.getDataRange().getValues(), h = {}; v[0].forEach((x, i) => { h[x] = i; }); return { sh, v, h }; };
  gantiG({ absBaca_: baca, indPastikanKolom_: () => {}, indRef_: () => ({}), taKetGanti_: () => 'K', catat_: () => {}, wbuOleh_: () => {}, in2Oleh_: () => {} }, () => {
    const d = g.indDaftarData_({ peran: 'Admin' }, 'pengaturan'), k = (n) => d.kolom.filter((x) => x.nama === n)[0];
    sama([k('SEMESTER').ro, k('TAHUN PELAJARAN').ro, k('NAMA LEMBAGA').ro, k('HONOR PER HADIR') === undefined, 'HONOR PER HADIR' in d.baris[0]], [true, true, false, true, false]);
    g.indSimpanInti_({ peran: 'Admin', nama: 'A' }, 'pengaturan', { _id: 'PKBM', 'NAMA LEMBAGA': 'Baru', SEMESTER: 'Genap', 'TAHUN PELAJARAN': '2030/2031', 'HONOR PER HADIR': '1' });
    sama(sh.getDataRange().getValues()[1].slice(0, 5), ['PKBM', 'Baru', '2026/2027', 'Ganjil', 62500], 'aplikasi versi lama pun tidak bisa mengubahnya');
  });
  gantiG({ wajibAdmin_: () => ({ nama: 'A', peran: 'Admin' }), catat_: () => {} }, () => {
    sama(/Isi tarif/.test(galatDari(() => g.waAdminHonorAturanSimpan('T', { mode: 'kehadiran', tarif: null }))), true);
  });
});

// 12. cegah data ganda siswa (v1.40.2)
tes('idsMirip_/idsSama_/idsSamar_: kasus Yogi (spasi bergeser), salah huruf, urutan kata', () => {
  sama(g.idsSama_('Yogi Janui Saputra', 'YOGI JANU ISAPUTRA'), true, 'spasi bergeser = sama');
  sama(g.idsMirip_('Yogi Janui Saputra', 'YOGI JANU ISAPUTRA'), true);
  sama(g.idsMirip_('Muhamad Ridho', 'MUHAMMAD RIDHO'), true, 'salah 1 huruf');
  sama(g.idsMirip_('Saputra Yogi', 'Yogi Saputra'), true, 'urutan kata');
  sama(g.idsMirip_('Ahmad Faisal', 'Ahmad Naufal'), false, 'orang lain');
  sama(g.idsSamar_('YOGI JANU ISAPUTRA'), 'YOGI J*** I*******');
});
tes('idsSaranLogin_: hanya bila tanggal lahir cocok dan tepat satu nama mirip', () => {
  const simpan = g.getSheetData;
  try {
    g.getSheetData = () => [['ID Rombel', 'Nama Siswa', 'Tanggal Lahir'], ['ROM-KELASC11', 'YOGI JANU ISAPUTRA', '2008-01-11'], ['ROM-KELASC12', 'Ari Setiawan', '1999-06-13']];
    sama(g.idsSaranLogin_('Yogi Janui Saputra', '2008-01-11'), 'YOGI JANU ISAPUTRA');
    sama(g.idsSaranLogin_('Yogi Janui Saputra', '2008-01-12'), '', 'tanggal lahir salah -> tanpa saran');
    sama(g.idsSaranLogin_('Budi', '2008-01-11'), '', 'nama jauh -> tanpa saran');
  } finally { g.getSheetData = simpan; }
});
tes('waDaftarCekIdentitas: NISN/NIK + tanggal lahir harus cocok, nama disamarkan', () => {
  const simpan = {};
  ['sswBacaMenu_', 'idsElRombel_', 'cariSiswa_', 'sswBacaBm_', 'catat_'].forEach((k) => { simpan[k] = g[k]; });
  try {
    g.sswBacaMenu_ = () => ({ wb: [{ id: 'W1', nama: 'YOGI JANU ISAPUTRA', nisn: '0081234567', nik: '3209011101080001', tgl: '2008-01-11', namaRombel: 'C11', status: 'Aktif' }] });
    g.idsElRombel_ = () => 'ROM-KELASC11';
    g.cariSiswa_ = () => null;
    g.sswBacaBm_ = () => ({ rows: [] });
    g.catat_ = () => {};
    cache.remove('idsglobal');
    const a = g.waDaftarCekIdentitas({ nomor: '0081234567', tanggalLahir: '2008-01-11' });
    sama([a.ada, a.namaSamar, a.rombel, a.kelasSiap, a.sudahAkun], [true, 'YOGI J*** I*******', 'C11', true, false]);
    sama(g.idsAmbilKunci_(a.kunci).nama, 'YOGI JANU ISAPUTRA', 'identitas tersimpan di server');
    sama(g.waDaftarCekIdentitas({ nomor: '3209011101080001', tanggalLahir: '2008-01-11' }).ada, true, 'lewat NIK');
    sama(g.waDaftarCekIdentitas({ nomor: '0081234567', tanggalLahir: '2008-01-12' }).ada, false, 'tanggal lahir salah');
    sama(g.waDaftarCekIdentitas({ nomor: '0081234567', tanggalLahir: '2008-01-12' }).namaSamar, undefined, 'tidak membocorkan nama');
  } finally { Object.keys(simpan).forEach((k) => { g[k] = simpan[k]; }); }
});
tes('idsIdentitasTerbaru_: sesi lama ikut ganti nama / pindah rombel (kasus Nadin)', () => {
  const simpan = { gsd: g.getSheetData, st: g.siswaTerdaftar_ };
  try {
    g.getSheetData = () => [['ID Rombel', 'Nama Siswa'], ['ROM-KELASB7', 'Nadin'], ['ROM-KELASC11', 'YOGI JANU ISAPUTRA']];
    g.siswaTerdaftar_ = (n, r) => (r === 'ROM-KELASC11' && n === 'YOGI JANU ISAPUTRA') || (r === 'ROM-KELASB7' && n === 'Nadin');
    sama(g.idsIdentitasTerbaru_('Nadin', 'ROM-KELASB8'), { nama: 'Nadin', idRombel: 'ROM-KELASB7' }, 'pindah rombel, nama unik');
    props.deleteProperty(g.IDS.PROP_GANTI);
    g.idsCatatGanti_({ nama: 'Yogi Janui Saputra', rombel: 'ROM-KELASC11' }, { nama: 'YOGI JANU ISAPUTRA', rombel: 'ROM-KELASC11' });
    sama(g.idsIdentitasTerbaru_('Yogi Janui Saputra', 'ROM-KELASC11'), { nama: 'YOGI JANU ISAPUTRA', idRombel: 'ROM-KELASC11' }, 'peta ganti nama');
    sama(g.idsIdentitasTerbaru_('Orang Lain', 'ROM-KELASB7'), null);
  } finally { g.getSheetData = simpan.gsd; g.siswaTerdaftar_ = simpan.st; }
});

// 13. peran & izin (v1.41.0)
tes('izin: setiap fungsi staf/admin punya fitur; fungsi baca Dinas tetap "lihat"', () => {
  const nama = Object.keys(g).filter((k) => /^wa(Staf|Admin)[A-Za-z0-9]+$/.test(k) && typeof g[k] === 'function');
  sama(nama.length > 250, true, 'fungsi termuat');
  const tanpa = nama.filter((n) => !g.izFitur_(n));
  sama(tanpa, [], 'fungsi tanpa fitur (tambahkan polanya di IZN.FITUR)');
  const dinasUbah = Object.keys(g.DINAS.BACA).filter((n) => g.izFitur_(n) !== 'umum' && g.izAksi_(n) !== 'lihat');
  sama(dinasUbah, [], 'fungsi baca Dinas tergolong ubah');
  sama([g.izAksi_('waStafMateriSimpan'), g.izAksi_('waStafMateriLengkap'), g.izAksi_('waStafMateriStatus')], ['ubah', 'lihat', 'ubah']);
});
// v1.194.1: fungsi yang mengubah data memerlukan izin "ubah", walau namanya berakhiran seperti fungsi baca
const IZIN_UBAH_ = ['waAdminAturDaftar', 'waAdminResetData', 'waAdminKerangkaSetujuiSemua', 'waStafDaftarMandiriPutus', 'waStafKeuPajakAturan', 'waStafMasaLaporanSkSimpan',
  'waStafMediaAjarTerbitSemua', 'waStafRefVerifBerkas', 'waStafSuratAktif', 'waStafTagihanAktif', 'waStafKurikulumBacaan', 'waStafKurikulumPeta', 'waStafKurikulumSoal'];
tes('izin: nama bernada mengubah tidak tergolong "lihat"', () => {
  const lihat = Object.keys(g).filter((k) => /^wa(Staf|Admin)[A-Za-z0-9]+$/.test(k) && typeof g[k] === 'function' && g.izAksi_(k) === 'lihat');
  sama(lihat.length > 150, true, 'fungsi termuat');
  // Nama yang memuat kata kerja tetapi memang hanya membaca. Tambahkan di sini hanya sesudah isi fungsinya diperiksa;
  // bila fungsinya mengubah data, masukkan ke IZN.TULIS_PAKSA.
  const HANYA_BACA = ['waStafArsipIsi', 'waStafBukaSesiDaftar', 'waStafKesiapanSemua', 'waStafRefVerifLinkBerkas', 'waStafRefVerifLinkDaftar', 'waStafSesiPromptBuat'];
  const KATA = /(Simpan|Hapus|Tambah|Atur(?!an)|Reset|Setuju|Tolak|Putus|Terbit|Terapkan|Buat|Batal|Kirim|Ganti|Ubah|Aktif$|Tutup|Buka|Verif|Cabut|Bayar|Catat(?!an)|Ajukan|Generate|Hitung|Proses|Tetapkan|Sahkan|Mulai|Akhiri|Selesai|Unggah|Impor|Sinkron|Tarik|Kembali|Pindah|Salin|Isi$|Semua$)/;
  sama(lihat.filter((n) => KATA.test(n) && !/Pratinjau$/.test(n) && HANYA_BACA.indexOf(n) < 0).sort(), [], 'nama bernada mengubah tetapi tergolong lihat');
  sama(HANYA_BACA.filter((n) => lihat.indexOf(n) < 0), [], 'pengecualian yang sudah tidak berlaku');
  // badan fungsinya sendiri juga tidak menulis
  const TULIS = /\.(setValues?|appendRow|deleteRows?|clearContent|setProperty|deleteProperty|setTrashed|createFile|setSharing)\(/;
  sama(lihat.filter((n) => TULIS.test(String(g[n]).replace(/^\s*\/\/.*$/gm, ''))).sort(), [], 'menulis langsung tetapi tergolong lihat');
  sama(IZIN_UBAH_.filter((n) => typeof g[n] !== 'function' || g.izAksi_(n) !== 'ubah'), [], 'fungsi ubah');
});
tes('izin: tingkat "lihat" membuka layar tetapi tidak mengubah; tingkat "ubah" dan bawaan tidak berubah', () => {
  const simpan = g.izData_;
  const coba = (fn, orang) => { g.__API_FN = fn; g.__IZN_OK = ''; g.__IZN_PROKSI = null; try { g.izPeriksa_(orang); return 'boleh'; } catch (e) { return 'tolak'; } };
  // [peran dasar, fitur, fungsi ubah, fungsi yang dipakai layarnya untuk membaca]
  const kasus = [
    ['Tutor', 'mapelSaya', ['waStafKurikulumPeta', 'waStafKurikulumBacaan', 'waStafKurikulumSoal', 'waStafMediaAjarTerbitSemua'], ['waStafKurikulumBaca', 'waStafMediaAjarDaftar', 'waStafSoalDaftar', 'waStafMateriLengkap']],
    ['Kepala Sekolah', 'daftarSetuju', ['waStafDaftarMandiriPutus'], ['waStafDaftarMandiri']],
    ['Bendahara', 'keuangan', ['waStafKeuPajakAturan', 'waStafTagihanAktif'], ['waStafKeuKonteks', 'waStafKeuDaftar', 'waStafTagihanDaftar', 'waStafTagihanRinci']],
    ['Koordinator Kurikulum', 'masaUjian', ['waStafMasaLaporanSkSimpan'], ['waStafMasaLaporan', 'waStafMasaLaporanData', 'waStafMasaLaporanSoal']],
    ['Front Office', 'referralAdmin', ['waStafRefVerifBerkas'], ['waStafRefAdmin', 'waStafRefVerifLinkDaftar', 'waStafRefVerifLinkBerkas']],
    ['Front Office', 'suratAktif', ['waStafSuratAktif'], ['waStafSuratAktifDaftar']],
    ['Admin', 'daftar', ['waAdminAturDaftar'], ['waAdminDaftarPendaftaran']],
    ['Admin', 'cp', ['waAdminKerangkaSetujuiSemua'], ['waAdminKerangkaDaftar', 'waAdminKerangkaBaca']],
    ['Admin', g.izFitur_('waAdminResetData'), ['waAdminResetData'], []]
  ];
  sama(kasus.reduce((a, k) => a.concat(k[2]), []).sort(), IZIN_UBAH_.slice().sort(), 'semua fungsi terwakili');
  try {
    kasus.forEach(([dasar, fitur, ubah, baca]) => {
      sama(ubah.concat(baca).filter((n) => g.izFitur_(n) !== fitur), [], 'fitur ' + fitur);
      const orang = { id: 'U1', nama: 'Uji', peran: dasar, peranKustom: 'Uji Izin' };
      const hasil = (tingkat, daftar) => {
        g.izData_ = () => ({ peran: { 'uji izin': { nama: 'Uji Izin', dasar, status: 'Aktif' } }, izin: tingkat ? { 'Uji Izin': { [fitur]: tingkat } } : {} });
        return daftar.map((n) => coba(n, orang));
      };
      const semua = (daftar, h) => daftar.map(() => h);
      sama(hasil('lihat', ubah), semua(ubah, 'tolak'), fitur + ' lihat: ubah');
      sama(hasil('lihat', baca), semua(baca, 'boleh'), fitur + ' lihat: baca');
      ['ubah', ''].forEach((t) => sama(hasil(t, ubah.concat(baca)), semua(ubah.concat(baca), 'boleh'), fitur + ' ' + (t || 'bawaan')));
    });
    g.izData_ = () => ({ peran: {}, izin: { 'Dinas Pendidikan': { keuangan: 'lihat', suratAktif: 'lihat', masaUjian: 'lihat' } } });
    const pd = { id: 'D1', peran: 'Dinas Pendidikan' };
    sama(IZIN_UBAH_.filter((n) => g.izDinasBoleh_(n, pd)), [], 'Dinas hanya membaca');
    sama(IZIN_UBAH_.filter((n) => coba(n, { id: 'A1', peran: 'Admin' }) !== 'boleh'), [], 'Admin bawaan penuh');
  } finally { g.izData_ = simpan; g.__API_FN = ''; g.__IZN_OK = ''; g.__IZN_PROKSI = null; }
});
tes('izin: peran kustom dibatasi di bawah peran dasar, Admin bawaan selalu penuh', () => {
  const simpan = g.izData_;
  try {
    g.izData_ = () => ({ peran: { 'wali kelas': { nama: 'Wali Kelas', dasar: 'Tutor', status: 'Aktif' } }, izin: { 'Wali Kelas': { nilaiRapor: 'lihat', ruangStaf: 'tidak' }, 'Front Office': { kartuQr: 'tidak' } } });
    const p = { id: 'U1', nama: 'Bu Wali', peran: 'Tutor', peranKustom: 'Wali Kelas' };
    const peta = g.izPetaPengguna_(p);
    sama([peta.nilaiRapor, peta.ruangStaf, peta.mapelSaya, peta.keuangan], ['lihat', 'tidak', 'ubah', undefined]);
    const coba = (fn, orang) => { g.__API_FN = fn; g.__IZN_OK = ''; try { g.izPeriksa_(orang); return 'boleh'; } catch (e) { return 'tolak'; } };
    sama([coba('waStafLeger', p), coba('waStafNilaiInput', p), coba('waStafRuangKirim', p), coba('waStafMateriSimpan', p), coba('waStafProfil', p)], ['boleh', 'tolak', 'tolak', 'boleh', 'boleh']);
    sama(coba('waStafKeuSimpan', p), 'boleh', 'fitur di luar peran dasar: diserahkan ke pemeriksaan lama');
    sama(coba('waAdminKartuQr', { id: 'F1', peran: 'Front Office' }), 'tolak', 'peran bawaan pun bisa dibatasi');
    sama(coba('waAdminPeranSimpan', { id: 'A1', peran: 'Admin' }), 'boleh', 'Admin bawaan penuh');
    g.__API_FN = '';
  } finally { g.izData_ = simpan; }
});

tes('izin tahap 2: fitur tambahan di luar peran dasar berjalan dengan peran pelaksana, hanya untuk fitur itu', () => {
  const simpan = g.izData_;
  try {
    g.izData_ = () => ({ peran: {}, izin: { 'Front Office': { dataInduk: 'lihat', laporanHadir: 'ubah', pengguna: 'ubah', siswaRombel: 'ubah' } } });
    const fo = { id: 'F1', nama: 'Mbak FO', peran: 'Front Office' };
    const peta = g.izPetaPengguna_(fo);
    sama([peta.dataInduk, peta.siswaRombel, peta.pengguna, peta.keuangan], ['lihat', 'ubah', undefined, undefined], 'fitur terkunci (pengguna) tidak bisa diberikan');
    const jalan = (fn) => { g.__API_FN = fn; g.__IZN_OK = ''; g.__IZN_PROKSI = null; try { return g.izPeriksa_(fo); } catch (e) { return 'tolak'; } };
    const a = jalan('waStafIndukDaftar');
    sama([a.peran, a.proksi, a.nama], ['Kepala Sekolah', 'dataInduk', 'Mbak FO'], 'lihat Data Induk sebagai pelaksana');
    sama(jalan('waStafIndukSimpan').peran, 'Front Office', 'ubah Data Induk tidak diberikan -> aturan lama (tidak dinaikkan)');
    sama(jalan('waStafPinReset').peran, 'Admin', 'siswaRombel ubah -> pelaksana Admin');
    sama(jalan('waStafKeuSimpan').peran, 'Front Office', 'fitur lain tidak ikut naik');
    sama(jalan('waAdminSimpanPengguna').peran, 'Front Office', 'fitur terkunci tidak pernah dinaikkan');
    // panggilan stafDariToken_ kedua dalam permintaan yang sama tetap memakai pelaksana
    g.__API_FN = 'waStafIndukDaftar'; g.__IZN_OK = ''; g.__IZN_PROKSI = null;
    g.izPeriksa_(fo);
    sama(g.izPeriksa_(fo).peran, 'Kepala Sekolah', 'panggilan kedua');
    g.__API_FN = '';
  } finally { g.izData_ = simpan; g.__IZN_PROKSI = null; }
});

tes('izin tahap 3: Dinas diberi fitur tambahan (hanya lihat), diturunkan admin, cakupan "semua rombel"', () => {
  const simpan = g.izData_;
  try {
    g.izData_ = () => ({
      peran: { 'operator nilai': { nama: 'Operator Nilai', dasar: 'Tutor', status: 'Aktif', cakupan: 'semua' } },
      izin: { 'Dinas Pendidikan': { keuangan: 'ubah', rpp: 'tidak' } }
    });
    const peta = g.izPetaPeran_('Dinas Pendidikan', 'Dinas Pendidikan');
    sama([peta.keuangan, peta.rpp, peta.pengguna], ['lihat', 'tidak', undefined], 'Dinas: tambahan dibatasi lihat; fitur terkunci tidak');
    const pd = { id: 'D1', nama: 'Bidang PNF', peran: 'Dinas Pendidikan' };
    sama([g.izDinasBoleh_('waStafKeuDaftar', pd), g.izDinasBoleh_('waStafKeuSimpan', pd), g.izDinasBoleh_('waAdminDaftar', pd)], [true, false, false], 'Dinas baca keuangan boleh, ubah tidak');
    const coba = (fn, orang) => { g.__API_FN = fn; g.__IZN_OK = ''; g.__IZN_PROKSI = null; try { return g.dinasSaring_(orang); } catch (e) { return 'tolak'; } };
    sama(coba('waStafKeuDaftar', pd).peran, 'Kepala Sekolah', 'lolos saringan Dinas');
    sama(coba('waStafKeuSimpan', pd), 'tolak', 'tulis tetap ditolak');
    // RPP diturunkan ke "tidak": walau ada di daftar baca Dinas, penjaga menolak
    g.__API_FN = 'waStafRppBaca'; g.__IZN_OK = ''; g.__IZN_PROKSI = null;
    let galat = '';
    try { g.izPeriksa_(g.dinasSaring_(pd)); } catch (e) { galat = e.message; }
    sama(/tidak memiliki izin/.test(galat), true, 'fitur Dinas yang diturunkan admin ditolak');
    // cakupan semua: peran Tutor membaca leger semua rombel sebagai Kepala Sekolah, tetapi mengubah tetap sebagai Tutor
    const op = { id: 'U9', nama: 'Bu Op', peran: 'Tutor', peranKustom: 'Operator Nilai' };
    const jalan = (fn) => { g.__API_FN = fn; g.__IZN_OK = ''; g.__IZN_PROKSI = null; return g.izPeriksa_(op); };
    sama([jalan('waStafLeger').peran, jalan('waStafNilaiInput').peran, jalan('waStafMateriLengkap').peran], ['Kepala Sekolah', 'Tutor', 'Kepala Sekolah']);
    g.__API_FN = '';
  } finally { g.izData_ = simpan; g.__IZN_PROKSI = null; }
});

// 14. kecepatan (v1.42.0)
tes('kecepatan: jalur cepat pemeriksaan chat hanya bila pasti tidak ada yang baru', () => {
  ['kcp|chat', 'kcp|nv'].forEach((k) => cache.remove(k));
  sama(g.kcpTakAdaBaru_(1000, 1000), false, 'penanda belum ada -> jalur lengkap');
  g.kcpTanda_('chat', 5000); g.kcpTanda_('nv', 4000);
  sama(g.kcpTakAdaBaru_(6000, 6000), true, 'tidak ada yang baru');
  sama(g.kcpTakAdaBaru_(4000, 6000), false, 'ada chat baru');
  sama(g.kcpTakAdaBaru_(6000, 3000), false, 'ada notifikasi baru');
  sama(g.kcpTakAdaBaru_(0, 6000), false, 'pemeriksaan pertama -> jalur lengkap');
  g.kcpIsiBila_('chat', 1);
  sama(g.kcpAkhir_('chat'), 5000, 'isi-bila tidak menimpa penanda yang ada');
});

// 15. alur keuangan (v1.44.0)
tes('keuangan: status referral pengembalian dana & format rupiah bertanda', () => {
  sama(g.rfStatus_({ 'STATUS BAYAR': 'Pengembalian Diajukan', 'STATUS BERKAS': 'Terverifikasi' }), 'Pengembalian Diajukan', 'diajukan');
  sama(g.rfStatus_({ 'STATUS BAYAR': 'Dikembalikan', 'STATUS BERKAS': 'Ditolak' }), 'Dana Dikembalikan', 'dikembalikan');
  sama(g.rfStatus_({ 'STATUS BAYAR': 'Lunas', 'STATUS BERKAS': 'Terverifikasi' }), 'Selesai', 'selesai tetap');
  sama(g.kalRp_(-150000), '-Rp150.000', 'minus');
  sama(g.kalRp_(2500), 'Rp2.500', 'plus');
  sama(g.kalTglBayar_({ 'VERIF BAYAR PADA': '2026-11-02 10:15' }), '2026-11-02', 'tanggal bayar');
});

// 16. pajak (v1.46.0)
tes('pajak: PPN termasuk harga & PPh dihitung dari DPP', () => {
  const a = g.pjkHitung_(111000, { aktif: true }, null, 'Pengeluaran');
  sama(a.dpp, 100000, 'dpp'); sama(a.ppn, 11000, 'ppn 11%');
  const b = g.pjkHitung_(1000000, null, { jenis: 'PPh 23' }, 'Pengeluaran');
  sama(b.pph, 20000, 'pph 23 2%'); sama(b.ppn, 0, 'tanpa ppn');
  const c = g.pjkHitung_(1110000, { aktif: true }, { jenis: 'PPh 23', tarif: 2 }, 'Pengeluaran');
  sama(c.pph, 20000, 'pph dari dpp');
  sama(g.pjkHitung_(500000, null, { jenis: 'PPh 21' }, 'Pemasukan').pph, 0, 'pemasukan tidak dipotong');
  sama(g.pjkHitung_(500000, null, { jenis: 'PPh 21', tarif: 2.5 }, 'Pengeluaran').pph, 12500, 'pph 21 2,5%');
});

// 17. metode bayar DOKU & biaya admin ditanggung pembayar (v1.49.0)
tes('gateway: katalog metode, paylater disaring, total tetap', () => {
  const cfg = { metodeBayar: 'VIRTUAL_ACCOUNT_BCA | VA BCA | 0 | 4000\nQRIS | QRIS | 0.7 | 0\nPEER_TO_PEER_AKULAKU | Akulaku | 0 | 0\nEMONEY_OVO | OVO | 1,5 | 0' };
  const m = g.gwMetode_(cfg);
  sama(m.map((x) => x.kode).join(','), 'VIRTUAL_ACCOUNT_BCA,QRIS,EMONEY_OVO', 'akulaku disaring');
  sama(g.gwHitungTotal_(25000, m[0]).total, 29000, 'va: tagihan + 4000');
  const q = g.gwHitungTotal_(25000, m[1]);
  sama(q.total, 25177, 'qris gross-up');
  sama(q.total - Math.round(q.total * 0.007) >= 25000, true, 'lembaga terima utuh');
  sama(g.gwBiaya_(29000, 'VIRTUAL_ACCOUNT_BCA', cfg).biaya, 4000, 'biaya doku va');
  sama(g.gwBiaya_(100000, 'EMONEY_OVO', cfg).biaya, 1500, 'biaya doku ovo');
  sama(g.gwMetodeCari_('PEER_TO_PEER_AKULAKU', cfg), null, 'paylater tidak bisa dipilih');
});

// 18. pusat notifikasi per peran (v1.50.0)
tes('notifikasi: sasaran siswa, tutor, dan peran', () => {
  const at = { tagihan_baru: ['Siswa'], honor_dibayar: ['Tutor'], pengeluaran_menunggu: ['Superadmin'], bayar_online_masuk: [] };
  const ev = (jenis, o) => Object.assign({ jenis: jenis, siswa: [], tutor: [], staf: [] }, o || {});
  const ctxS = { wb: () => 'WB-1', tutor: () => '' }, ctxT = { wb: () => '', tutor: () => 'TT-9' };
  const siswa = { jenis: 'siswa' }, sa = { jenis: 'staf', id: 'U1', peran: 'Superadmin' }, tutor = { jenis: 'staf', id: 'U2', peran: 'Tutor' };
  sama(g.npCocok_(ev('tagihan_baru', { siswa: ['WB-1', 'WB-2'] }), siswa, at, ctxS), true, 'siswa sasaran');
  sama(g.npCocok_(ev('tagihan_baru', { siswa: ['WB-3'] }), siswa, at, ctxS), false, 'siswa lain');
  sama(g.npCocok_(ev('tagihan_baru', { siswa: ['WB-1'] }), sa, at, ctxS), false, 'staf tidak menerima notifikasi siswa');
  sama(g.npCocok_(ev('honor_dibayar', { tutor: ['TT-9'] }), tutor, at, ctxT), true, 'tutor sasaran');
  sama(g.npCocok_(ev('pengeluaran_menunggu'), sa, at, ctxS), true, 'peran dicentang');
  sama(g.npCocok_(ev('pengeluaran_menunggu'), tutor, at, ctxT), false, 'peran tidak dicentang');
  sama(g.npCocok_(ev('bayar_online_masuk'), sa, at, ctxS), false, 'jenis dimatikan admin');
});

// 19. masa ujian serentak: cakupan bank soal & kolom jadwal (v1.52.0)
tes('masa ujian: cakupan tryout/lainnya dan kolom Masa', () => {
  sama(g.muJenisPool_('UTS', 'UAS'), 'UTS', 'uts tetap uts');
  sama(g.muJenisPool_('TRYOUT', 'UTS'), 'UTS', 'tryout cakupan uts');
  sama(g.muJenisPool_('LAIN', ''), 'UAS', 'lainnya bawaan seluruh semester');
  sama(g.UJ.H.JADWAL.indexOf('Masa') > 0 && g.UJ.H.JADWAL.indexOf('Cakupan') > 0, true, 'kolom jadwal');
  const j = g.ujJadwalObj_({ 'Jenis': 'TRYOUT', 'Cakupan': 'UTS', 'Masa': 'MU-1', 'Tanggal': '2026-11-16', 'Jam Mulai': '07:30', 'Durasi Menit': 90 });
  sama(j.jenisPool, 'UTS', 'pool jadwal tryout');
  sama(j.masa, 'MU-1', 'masa terbaca');
  sama(g.ujJadwalObj_({ 'Jenis': 'UAS', 'Cakupan': 'UTS' }).jenisPool, 'UAS', 'uas abaikan cakupan');
  sama(g.nilGerbangUjian_({ jenis: 'TRYOUT' }, 'R', 'N'), '', 'tryout tanpa syarat hadir');
});

// 20. pengawas ujian: penugasan efektif, token, slot jadwal (v1.53.0)
tes('pengawas: penugasan per slot menimpa semua slot', () => {
  const t = [
    { SLOT: '*', ROMBEL: 'R1', RUANG: 'Ruang 1', 'ID PENGAWAS': 'U1', 'NAMA PENGAWAS': 'A' },
    { SLOT: 'SL-2', ROMBEL: 'R1', RUANG: '', 'ID PENGAWAS': 'U2', 'NAMA PENGAWAS': 'B' },
  ];
  sama(g.pwEfektif_(t, 'SL-1', 'R1').idPengawas, 'U1', 'bawaan semua slot');
  sama(g.pwEfektif_(t, 'SL-2', 'R1').idPengawas, 'U2', 'khusus slot');
  sama(g.pwEfektif_(t, 'SL-2', 'R1').ruang, 'Ruang 1', 'ruang ikut bawaan');
  sama(g.pwEfektif_(t, 'SL-1', 'R9'), null, 'rombel tanpa pengawas');
  sama(/^[A-HJ-NP-Z2-9]{6}$/.test(g.muTokenBaru_()), true, 'token 6 karakter tanpa O/0/I/1');
  sama(g.ujJadwalObj_({ 'Jenis': 'UTS', 'Catatan': 'Masa ujian X (slot SL-ABC)' }).slot, 'SL-ABC', 'slot dari catatan lama');
  sama(g.ujJadwalObj_({ 'Jenis': 'UTS', 'Slot': 'SL-9' }).slot, 'SL-9', 'kolom slot');
});
tes('notifikasi: pengajuan tutor hanya untuk yang punya akses fitur', () => {
  const at = { tutor_mapel_baru: ['Admin'] };
  const ev = { jenis: 'tutor_mapel_baru', siswa: [], tutor: [], staf: [] };
  const ctx = { wb: () => '', tutor: () => '' };
  sama(g.npCocok_(ev, { jenis: 'staf', id: 'U1', peran: 'Admin' }, at, ctx), true, 'admin');
  sama(g.npCocok_(ev, { jenis: 'staf', id: 'U2', peran: 'Tutor' }, at, ctx), false, 'tutor tidak');
  sama(g.npCocok_(ev, { jenis: 'staf', id: 'U3', peran: 'Admin' }, { tutor_mapel_baru: [] }, ctx), false, 'dimatikan');
});

// 21. satu perangkat per ujian (v1.54.0)
tes('perangkat: aplikasi lama tanpa ID perangkat', () => {
  const u = g.pwUraiPerangkat_('');
  sama(u.id, '', 'tanpa id'); sama(u.sidik, '', 'tanpa sidik');
  sama(g.pwPerangkat_({ masa: 'MU-1', idUjian: 'U1' }, 'R', 'N', '', true), 'Perbarui aplikasi TH.E-Course ke versi terbaru untuk mengikuti ujian ini.', 'masa ujian wajib aplikasi baru');
  sama(g.pwPerangkat_({ masa: '', idUjian: 'U1' }, 'R', 'N', '', true), '', 'ujian biasa tetap boleh');
  sama(g.pwPerangkat_({ masa: 'MU-1', idUjian: 'U1' }, 'R', 'N', '', false), '', 'kirim jawaban dari aplikasi lama tidak diblokir');
  sama(g.pwPerangkat_(null, 'R', 'N', 'x|y', true), '', 'tanpa jadwal');
});

// 22. sanksi bertingkat (v1.55.0)
tes('sanksi: hitungan kunci, berat, dan reset oleh keputusan', () => {
  const L = (w, j) => ({ waktu: '2026-11-16 08:' + w, jenis: j });
  const a = g.pwRingkasSanksi_([L('01', 'Keluar aplikasi'), L('02', 'Keluar aplikasi - ujian terkunci'), L('05', 'Kunci dibuka pengawas'), L('09', 'Keluar aplikasi - ujian terkunci')]);
  sama(a.kunci, 2, 'dua kali terkunci'); sama(a.berat, false, 'belum berat');
  const b = g.pwRingkasSanksi_([L('09', 'Keluar aplikasi - ujian terkunci'), L('10', 'Permintaan buka kunci ke pimpinan')]);
  sama(b.minta, true, 'menunggu pimpinan');
  const c = g.pwRingkasSanksi_([L('09', 'Layar terbagi / jendela mengambang - ujian terkunci'), L('10', 'Pelanggaran berat - perlu ditinjau'), L('20', 'Keputusan pimpinan: susulan 17 Nov'), L('30', 'Keluar aplikasi - ujian terkunci')]);
  sama(c.berat, false, 'keputusan menghapus status berat'); sama(c.kunci, 1, 'hitungan mulai lagi'); sama(c.kunciTotal, 2, 'total tetap');
  const s = g.pwSanksi_();
  sama(s.pimpinanMulai <= s.beratMulai, true, 'urutan aturan');
});

// 23. syarat pembayaran ujian & remedial (v1.57.0)
tes('syarat bayar: konfigurasi masa dan batas 2 hari remedial', () => {
  sama(g.sbMasaBayar_({ syaratBayar: 50000, kategoriBayar: 'UJN', idTagihan: 'TAG-1' }).aktif, true, 'aktif bila nominal > 0');
  sama(g.sbMasaBayar_({ syaratBayar: 0 }).aktif, false, 'nonaktif bila 0');
  sama(g.sbMasaBayar_(null).aktif, false, 'tanpa masa');
  sama(g.sbStatusWb_({ syaratBayar: 0 }, { id: 'W1' }).lunas, true, 'tanpa syarat dianggap lunas');
  sama(g.sbGerbang_({ masa: '' }, 'R', 'N'), '', 'ujian tanpa masa tidak dicek');
  sama(g.sbTertahan_(null, 'R', 'N'), null, 'tanpa jadwal');
  sama(g.SB.REMEDIAL_JAM, 48, 'remedial 2 hari');
  sama(g.sbJamSejak_('bukan tanggal'), 0, 'waktu tidak sah');
});

// 24. laporan kesiapan sistem (v1.58.0)
tes('kesiapan: penggolongan alasan gagal mulai & rentang tanggal', () => {
  sama(g.kuAlasanGagal_('ujian MTR-1 - Token ujian salah. Minta token dari pengawas'), 'Token salah / belum diisi', 'token');
  sama(g.kuAlasanGagal_('ujian MTR-1 - syarat kehadiran'), 'Syarat kehadiran', 'kehadiran');
  sama(g.kuAlasanGagal_('ujian MTR-1 - syarat pembayaran'), 'Syarat pembayaran', 'pembayaran');
  sama(g.kuAlasanGagal_('ujian MTR-1 - perangkat lain'), 'Perangkat lain', 'perangkat');
  sama(g.kuAlasanGagal_('ujian MTR-1 - PIN salah'), 'PIN salah', 'pin');
  sama(g.kuAlasanGagal_('ujian MTR-1 - Ujian belum dibuka. Dijadwalkan'), 'Belum waktunya', 'belum buka');
  sama(g.kuDalam_('2026-11-16 08:00:00', '2026-11-16', '2026-11-20'), true, 'dalam rentang');
  sama(g.kuDalam_('2026-11-21 08:00:00', '2026-11-16', '2026-11-20'), false, 'luar rentang');
  sama(g.KU.FUNGSI.indexOf('waMulaiUjian') >= 0, true, 'fungsi ujian dipantau');
});

// 25. unit belajar & layanan siswa (v1.60.0)
tes('unit belajar: normalisasi layanan & rencana perubahan label', () => {
  sama([g.ubNormLayanan_('flexi'), g.ubNormLayanan_('Setara Reguler'), g.ubNormLayanan_(' REGULER '), g.ubNormLayanan_('')], ['Flexi', 'Reguler', 'Reguler', '']);
  let galat = '';
  try { g.ubNormLayanan_('Paket C'); } catch (e) { galat = e.message; }
  sama(/Reguler atau Flexi/.test(galat), true, 'layanan tak dikenal ditolak');
  sama(g.ubRencana_({ unit: 'U1', layanan: 'Flexi' }, 'U1', null), null, 'tidak ada perubahan');
  sama(g.ubRencana_({ unit: 'U1', layanan: 'Flexi' }, 'U2', null), { unitLama: 'U1', unitBaru: 'U2', layananLama: 'Flexi', layananBaru: 'Flexi' }, 'pindah unit, layanan tetap');
  sama(g.ubRencana_(undefined, null, 'Reguler'), { unitLama: '', unitBaru: '', layananLama: '', layananBaru: 'Reguler' }, 'siswa baru: hanya layanan');
  sama(g.ubRencana_({ unit: 'U1', layanan: 'Reguler' }, '', null), { unitLama: 'U1', unitBaru: '', layananLama: 'Reguler', layananBaru: 'Reguler' }, 'kosongkan unit');
  sama([g.izFitur_('waStafUnitData'), g.izFitur_('waStafUnitTetapkan')], ['unitBelajar', 'unitBelajar'], 'fitur terdaftar');
  sama([g.izAksi_('waStafUnitData'), g.izAksi_('waStafUnitRiwayat'), g.izAksi_('waStafUnitSimpan'), g.izAksi_('waStafUnitTetapkan')], ['lihat', 'lihat', 'ubah', 'ubah']);
  let tolak = '';
  try { g.ubWajib_({ peran: 'Kepala Sekolah' }); } catch (e) { tolak = e.message; }
  sama(/hanya oleh Admin/.test(tolak), true, 'peran lain ditolak');
  g.ubWajib_({ peran: 'Superadmin' });
  let tolakUbah = '';
  try { g.ubWajib_({ peran: 'Superadmin' }, true); } catch (e) { tolakUbah = e.message; }
  sama(/hanya oleh Admin/.test(tolakUbah), true, 'Superadmin hanya melihat');
  g.ubWajib_({ peran: 'Admin' }, true);
});

// 26. koordinator unit (v1.61.0)
tes('koordinator unit: peran, cakupan unit, izin & notifikasi khusus akun', () => {
  sama([g.normPeran_('koordinator unit'), g.normPeran_('Koordinator Unit')], ['Koordinator Unit', 'Koordinator Unit']);
  sama(g.IZN.BAWAAN.indexOf('Koordinator Unit') >= 0 && g.BC.PERAN.indexOf('Koordinator Unit') >= 0, true, 'terdaftar sebagai peran bawaan');
  sama([g.izFitur_('waStafPantauUnit'), g.izAksi_('waStafPantauUnit'), g.izFitur_('waStafUnitSimpan')], ['pantauanUnit', 'lihat', 'unitBelajar']);
  const simpan = g.ubUnit_;
  g.ubUnit_ = () => [
    { id: 'U1', nama: 'Unit 1', aktif: true, koordinator: ['P1'] },
    { id: 'U2', nama: 'Unit 2', aktif: true, koordinator: ['P1', 'P2'] },
    { id: 'U3', nama: 'Unit 3', aktif: false, koordinator: ['P1'] },
  ];
  try {
    sama(g.ubUnitSaya_({ id: 'P1', peran: 'Koordinator Unit' }).map((u) => u.id), ['U1', 'U2'], 'hanya unit aktif yang dipegang');
    sama(g.ubUnitSaya_({ id: 'P2', peran: 'Koordinator Unit' }).map((u) => u.id), ['U2']);
    sama(g.ubUnitSaya_({ id: 'X', peran: 'Kepala Sekolah' }).length, 2, 'KS melihat semua unit aktif');
    sama(g.ubUnitSaya_({ id: 'P1', peran: 'Tutor' }).length, 0, 'tutor tidak');
  } finally { g.ubUnit_ = simpan; }
  const at = g.npAturan_(), ctx = { wb: () => '', tutor: () => '' };
  const e = { jenis: 'unit_mingguan', staf: ['P1'], siswa: [], tutor: [] };
  sama(g.npCocok_(e, { jenis: 'staf', id: 'P1', peran: 'Koordinator Unit' }, at, ctx), true, 'koordinator yang dituju');
  sama(g.npCocok_(e, { jenis: 'staf', id: 'P2', peran: 'Koordinator Unit' }, at, ctx), false, 'koordinator unit lain tidak menerima');
  sama(g.npCocok_(e, { jenis: 'staf', id: 'A1', peran: 'Admin' }, at, ctx), false, 'peran lain tidak menerima');
  sama(g.ubSkor_({ kurang: [1], lewat: 5 }) > g.ubSkor_({ kurang: [], lewat: 5 }), true, 'kurang hadir diurutkan dulu');
});

// 27. impor label unit dari Excel (v1.61.0)
tes('impor label unit: baca baris templat, cocokkan ID/NISN, galat per baris', () => {
  const U1 = { id: 'UNIT-1', nama: 'Unit 1 Cibinong', aktif: true }, U2 = { id: 'UNIT-2', nama: 'Unit 2', aktif: false };
  const unitPeta = { 'unit 1 cibinong': U1, 'UNIT-1': U1, 'unit 2': U2, 'UNIT-2': U2 };
  const wb = { 'WB-1': { id: 'WB-1', nama: 'Ani' }, 'WB-2': { id: 'WB-2', nama: 'Budi' }, 'WB-3': { id: 'WB-3', nama: 'Cici' }, 'WB-4': { id: 'WB-4', nama: 'Dodi' } };
  const nisnKe = { '0012345678': 'WB-3' };
  const lab = { 'WB-2': { unit: 'UNIT-1', layanan: 'Reguler' }, 'WB-4': { unit: 'UNIT-1', layanan: 'Flexi' } };
  const baris = [
    ['LABEL UNIT BELAJAR'], ['Diunduh', 'x'], [], [], [], [], [],
    ['NO', 'ID WB', 'NISN', 'NAMA', 'ROMBEL', 'UNIT', 'LAYANAN'],
    ['1', 'WB-1', '', 'Ani', 'C10', 'UNIT 1  cibinong', 'flexi'],      // baru: unit & layanan
    ['2', 'WB-2', '', 'Budi', 'C10', 'Unit 1 Cibinong', 'Reguler'],   // sama
    ['3', 'SALAH', '0012345678', 'Cici', 'C10', '', 'Setara Reguler'], // cocok lewat NISN, hanya layanan
    ['4', 'WB-4', '', 'Dodi', 'C10', '-', ''],                         // kosongkan unit
    ['5', 'WB-1', '', 'Ani', 'C10', 'Unit 1 Cibinong', ''],            // dobel
    ['6', 'WB-9', '', 'Eko', 'C10', 'Unit 1 Cibinong', ''],            // tidak ada
    ['7', 'WB-2', '', 'Budi', 'C10', 'Unit 2', ''],                    // dobel (WB-2 sudah) -> galat dobel
    ['8', '', '', '', '', '', ''],
    ['9', 'WB-3', '', 'Cici', 'C10', '', ''],                          // kosong -> dilewati (tapi dobel? kosong dulu)
  ];
  const r = g.ubRencanaImpor_(baris, unitPeta, wb, nisnKe, lab);
  sama(r.item, [
    { id: 'WB-1', unit: 'UNIT-1', layanan: 'Flexi' },
    { id: 'WB-3', unit: null, layanan: 'Reguler' },
    { id: 'WB-4', unit: '', layanan: null },
  ], 'rencana perubahan');
  sama([r.sama, r.kosong, r.galat.length], [1, 1, 3], 'sama/kosong/galat');
  sama(r.galat.map((x) => x.baris), [13, 14, 15], 'nomor baris galat');
  const r2 = g.ubRencanaImpor_([['ID WB', 'UNIT', 'LAYANAN'], ['WB-1', 'Unit 2', ''], ['WB-3', 'Unit 9', ''], ['WB-4', '', 'Paket C']], unitPeta, wb, nisnKe, lab);
  sama(r2.galat.map((x) => x.alasan), ['Unit 2 nonaktif', 'unit "Unit 9" tidak dikenal', 'layanan "Paket C" harus Reguler atau Flexi']);
  let galat = '';
  try { g.ubRencanaImpor_([['A', 'B']], unitPeta, wb, nisnKe, lab); } catch (e) { galat = e.message; }
  sama(/judul kolom/.test(galat), true, 'templat salah ditolak');
});

// 28. pemetaan & kehadiran per unit (v1.62.0)
tes('unit: kunci unit, irisan jadwal, bentrok rombel per unit', () => {
  sama([g.ubKunci_(['U2', 'U1', 'U2', '']), g.ubKunci_(' U3 , U1'), g.ubKunci_('')], ['U1,U2', 'U1,U3', '']);
  sama([g.ubIris_('', 'U1'), g.ubIris_('U1,U2', 'U2'), g.ubIris_('U1', 'U2')], [true, true, false]);
  sama([g.ubDalam_('', 'U1'), g.ubDalam_('U1,U2', 'U2'), g.ubDalam_('U1,U12', 'U2'), g.ubDalam_('U1', '')], [true, true, false, false]);
  const pm = [{ id: 'A', aktif: true, hari: 'Senin', mulai: '08:00', selesai: '09:00', idRombel: 'R1', kodeMapel: 'MTK', idTutor: 'T1', unit: 'U1' }];
  const d = { hari: 'Senin', mulai: '08:00', selesai: '09:00', idRombel: 'R1', kodeMapel: 'MTK', idTutor: 'T2' };
  sama(g.jadBentrok_(pm, Object.assign({ unit: 'U2' }, d), '').length, 0, 'unit berbeda tidak bentrok');
  sama(g.jadBentrok_(pm, Object.assign({ unit: 'U1' }, d), '').length, 1, 'unit sama bentrok');
  sama(g.jadBentrok_(pm, Object.assign({ unit: '' }, d), '').length, 1, 'sesi bersama bentrok');
});
tes('unit: kehadiran tatap muka hanya sesi yang berlaku; Flexi tidak dirugikan', () => {
  const simpan = g.ubPetaSiswa_;
  g.ubPetaSiswa_ = () => ({ W1: { unit: 'U1', layanan: 'Reguler' }, W2: { unit: 'U2', layanan: 'Reguler' }, W3: { unit: 'U1', layanan: 'Flexi' } });
  try {
    const perKey = { 'R|M': [{ id: 'S1', unit: '' }, { id: 'S2', unit: 'U1' }, { id: 'S3', unit: 'U2' }, { id: 'S4', unit: 'U1' }] };
    const rec = { 'W1|S2': true, 'W3|S1': true, 'W4|S3': true };
    sama(g.ubTmWb_(perKey, rec, 'R|M', 'W1', 1, 4), { h: 1, t: 3 }, 'unit 1: sesi bersama + 2 sesi unit 1');
    sama(g.ubTmWb_(perKey, rec, 'R|M', 'W2', 0, 4), { h: 0, t: 2 }, 'unit 2: sesi bersama + sesi unit 2');
    sama(g.ubTmWb_(perKey, rec, 'R|M', 'W3', 1, 4), { h: 1, t: 1 }, 'Flexi: hanya sesi tempat ia tercatat');
    sama(g.ubTmWb_(perKey, rec, 'R|M', 'W4', 1, 4), { h: 1, t: 2 }, 'tanpa label: sesi bersama + sesi tempat ia tercatat');
    sama(g.ubTmWb_({}, rec, 'R|M', 'W1', 2, 5), { h: 2, t: 5 }, 'tanpa data sesi: perilaku lama');
  } finally { g.ubPetaSiswa_ = simpan; }
});

// 29. satu pintu ujian: UPK, draf kalender, slot per rombel, ruang per unit (v1.63.0)
tes('ujian: kelas akhir, slot per rombel, mode, kunci ruang unit', () => {
  sama(['A6', 'B9', 'C12', 'Kelas 12 IPS', 'C10', 'B7', 'Paket A Kelas 5'].map(g.ujsKelasAkhir_), [true, true, true, true, false, false, false]);
  sama([g.muSlotKena_({ rombel: [] }, 'R1'), g.muSlotKena_({ rombel: ['R1', 'R2'] }, 'R2'), g.muSlotKena_({ rombel: ['R1'] }, 'R3')], [true, true, false]);
  sama([g.muModeSlot_({ mode: 'Online' }, { mode: '' }), g.muModeSlot_({ mode: 'Offline' }, { mode: '' }), g.muModeSlot_({ mode: 'Offline' }, { mode: 'Online' })], ['Online', 'Offline', 'Online']);
  sama([g.pwUraiRuang_('R1'), g.pwUraiRuang_('R1~UNIT-A'), g.pwUraiRuang_('R1~')], [{ rombel: 'R1', unit: '' }, { rombel: 'R1', unit: 'UNIT-A' }, { rombel: 'R1', unit: '-' }]);
  sama(g.MU.JENIS.indexOf('UPK') >= 0 && /Kesetaraan/.test(g.ujJudul_('UPK', 2)), true, 'jenis UPK');
});
tes('ujian: draf masa dari kalender akademik (UTS/UAS, UPK bila diatur, yang sudah dibuat ditandai)', () => {
  const cfg = { label: '2026/2027', mulai: '2026-07-27', sesiPerSemester: 18, uts: 9, uas: 18, upk: 15, jumlahSemester: 2, jamTayang: '00:01', jamBatas: '23:59' };
  const now = new Date('2026-08-01T03:00:00Z').getTime();
  const d = g.ujsDraf_(cfg, now, [{ jenis: 'UTS', smt: 1, id: 'MU-1' }], ['R12']);
  sama(d.map((x) => x.jenis + x.smt), ['UTS1', 'UAS1', 'UTS2', 'UPK2', 'UAS2'], 'urut tanggal');
  sama(d[0].sudah, 'MU-1', 'UTS 1 sudah dibuat');
  sama([d[0].dari, d[0].sampai >= d[0].dari], ['2026-09-21', true], 'rentang sesi 9 (tanggal akhir bergantung zona waktu mesin tes)');
  sama(d.filter((x) => x.jenis === 'UPK')[0].peserta, { mode: 'rombel', rombel: ['R12'] }, 'UPK kelas akhir');
  sama(g.ujsDraf_(Object.assign({}, cfg, { upk: 0 }), now, [], ['R12']).some((x) => x.jenis === 'UPK'), false, 'UPK belum diatur');
  const nanti = new Date('2026-12-20T03:00:00Z').getTime();
  sama(g.ujsDraf_(cfg, nanti, [], []).map((x) => x.jenis + x.smt), ['UTS2', 'UAS2'], 'yang lewat tidak ditawarkan');
});

// 30. agenda lembaga (v1.64.0)
tes('agenda: sasaran rombel/jenjang/unit dan jadwal tatap muka yang ditiadakan', () => {
  const tka = { dari: '2027-03-01', sampai: '2027-03-03', sasaran: { mode: 'rombel', nilai: ['R12'] }, statusLain: 'Libur', gantiJadwal: true };
  sama([g.agRombelSasaran_(tka, 'R12', 'PKT-C', ''), g.agRombelSasaran_(tka, 'R10', 'PKT-C', '')], ['penuh', '']);
  sama(!!g.agJadwalLibur_([tka], '2027-03-02', 'R12', 'PKT-C', ''), true, 'sasaran: jadwal diganti agenda');
  sama(!!g.agJadwalLibur_([tka], '2027-03-02', 'R10', 'PKT-C', ''), true, 'bukan sasaran: libur');
  sama(!!g.agJadwalLibur_([tka], '2027-03-05', 'R10', 'PKT-C', ''), false, 'di luar tanggal');
  const biasa = Object.assign({}, tka, { statusLain: 'Belajar biasa' });
  sama(!!g.agJadwalLibur_([biasa], '2027-03-02', 'R10', 'PKT-C', ''), false, 'bukan sasaran belajar biasa: jadwal tetap');
  const tetap = Object.assign({}, biasa, { gantiJadwal: false });
  sama(!!g.agJadwalLibur_([tetap], '2027-03-02', 'R12', 'PKT-C', ''), false, 'sasaran tanpa ganti jadwal');
  const jj = { dari: '2027-03-01', sampai: '2027-03-01', sasaran: { mode: 'jenjang', nilai: ['PKT-B'] }, statusLain: 'Belajar mandiri', gantiJadwal: true };
  sama([!!g.agJadwalLibur_([jj], '2027-03-01', 'R8', 'PKT-B', ''), !!g.agJadwalLibur_([jj], '2027-03-01', 'R11', 'PKT-C', '')], [true, true]);
  const un = { dari: '2027-03-01', sampai: '2027-03-01', sasaran: { mode: 'unit', nilai: ['U1'] }, statusLain: 'Belajar biasa', gantiJadwal: true };
  sama([g.agRombelSasaran_(un, 'R1', '', 'U1'), g.agRombelSasaran_(un, 'R1', '', 'U1,U2'), g.agRombelSasaran_(un, 'R1', '', 'U2')], ['penuh', 'sebagian', '']);
  sama([!!g.agJadwalLibur_([un], '2027-03-01', 'R1', '', 'U1'), !!g.agJadwalLibur_([un], '2027-03-01', 'R1', '', 'U2')], [true, false], 'sesi unit 1 diganti, unit 2 tetap');
  sama([g.izFitur_('waStafAgendaSahkan'), g.izAksi_('waStafAgendaData')], ['agendaLembaga', 'lihat']);
});

// 31. unit utama (v1.64.2)
tes('unit utama: siswa tanpa label ikut unit utama; koordinator bawaan KS', () => {
  const sU = g.ubUnit_, sP = g.ubPetaSiswa_, sB = g.bacaPengguna_;
  g.ubUnit_ = () => [{ id: 'U1', nama: 'Pusat', aktif: true, utama: true, koordinator: [] }, { id: 'U2', nama: 'Unit 2', aktif: true, utama: false, koordinator: ['P2'] }];
  g.ubPetaSiswa_ = () => ({ W2: { unit: 'U2', layanan: 'Reguler' } });
  g.bacaPengguna_ = () => [{ id: 'KS1', peran: 'Kepala Sekolah', status: 'Aktif' }, { id: 'KS0', peran: 'Kepala Sekolah', status: 'Nonaktif' }];
  try {
    sama([g.ubUnitEf_('W2'), g.ubUnitEf_('W9')], ['U2', 'U1'], 'tanpa label -> unit utama');
    sama([g.ubKoordEf_(g.ubUnit_()[0]), g.ubKoordEf_(g.ubUnit_()[1])], [['KS1'], ['P2']], 'unit utama tanpa koordinator -> KS aktif');
    const perKey = { k: [{ id: 'S1', unit: 'U1' }, { id: 'S2', unit: 'U2' }] };
    sama(g.ubTmWb_(perKey, {}, 'k', 'W9', 0, 2), { h: 0, t: 1 }, 'siswa tanpa label menghitung sesi unit utama');
    sama(g.ubLuarUnit_('W9', 'U2'), 'Unit 2'.replace('Unit 2', 'Pusat'), 'siswa unit utama ditolak di sesi unit lain');
  } finally { g.ubUnit_ = sU; g.ubPetaSiswa_ = sP; g.bacaPengguna_ = sB; }
});

// 32. input nilai per unit pemetaan jadwal (v1.66.0)
tes('input nilai: tutor unit hanya melihat siswa unit pemetaannya', () => {
  const sv = ['nilPeran_', 'absTutorSaya_', 'jadBacaPm_', 'absHariIni_', 'ubUnit_', 'ubPetaSiswa_'].map((n) => [n, g[n]]);
  const peran = { tutor: { tutor: true, lihatSemua: false }, admin: { tutor: false, lihatSemua: true } };
  let pm = [];
  g.nilPeran_ = (p) => peran[p.r];
  g.absTutorSaya_ = (p) => ({ id: p.t });
  g.jadBacaPm_ = () => ({ data: pm });
  g.absHariIni_ = () => '2026-11-12';
  g.ubUnit_ = () => [{ id: 'U1', nama: 'Sampiran', aktif: true, utama: true, koordinator: [] }, { id: 'U2', nama: 'Losari', aktif: true, utama: false, koordinator: [] }];
  g.ubPetaSiswa_ = () => ({ W1: { unit: 'U1', layanan: 'Reguler' }, W2: { unit: 'U2', layanan: 'Flexi' } });
  try {
    const kelas = { idRombel: 'C12', kodeMapel: 'PPKN' };
    const wb = () => [{ id: 'W1' }, { id: 'W2' }, { id: 'W3' }];
    const ids = (p) => g.ubWbNilai_(p, kelas, wb()).map((w) => w.id);
    // v1.73.0: dasar saringan = Penugasan Online per unit (bukan jadwal)
    const sP = g.pgoPeta_;
    g.pgoPeta_ = () => ({ 'C12|PPKN': { semua: 'LAIN', unit: { U2: 'PAT', U1: 'SIL' }, ada: true }, 'C12|MTK': { semua: 'BUDI', unit: { U2: 'PAT' }, ada: true } });
    try {
      sama(ids({ r: 'tutor', t: 'PAT' }), ['W2'], 'Patimah: hanya siswa Losari');
      sama(ids({ r: 'tutor', t: 'SIL' }), ['W1', 'W3'], 'Silvi: siswa Sampiran + tanpa label (unit utama)');
      sama(ids({ r: 'tutor', t: 'LAIN' }), [], 'bawaan yang semua unitnya ditimpa: tidak ada siswa');
      sama(ids({ r: 'tutor', t: 'X' }), ['W1', 'W2', 'W3'], 'bukan Tutor Online kelas ini: tanpa saringan (akses kelas diatur terpisah)');
      sama(g.ubWbNilai_({ r: 'tutor', t: 'BUDI' }, { idRombel: 'C12', kodeMapel: 'MTK' }, wb()).map((w) => w.id), ['W1', 'W3'], 'bawaan: semua unit kecuali yang ditimpa');
    } finally { g.pgoPeta_ = sP; }
    sama(ids({ r: 'admin', t: 'PAT' }), ['W1', 'W2', 'W3'], 'admin/KS melihat semua');
  } finally { sv.forEach(([n, f]) => { g[n] = f; }); }
});

// 33. izin absensi khusus Front Office (v1.66.1)
tes('izin: Front Office punya fitur absensi sendiri, terpisah dari Tutor', () => {
  const sD = g.izData_;
  let izin = {};
  g.izData_ = () => ({ peran: {}, izin });
  try {
    const fo = { peran: 'Front Office' }, tutor = { peran: 'Tutor' };
    sama([g.izPetaPengguna_(fo).absensi, g.izPetaPengguna_(fo).absensiFo, g.izPetaPengguna_(tutor).absensi, g.izPetaPengguna_(tutor).absensiFo], ['ubah', 'ubah', 'ubah', undefined], 'bawaan');
    izin = { 'Front Office': { absensiFo: 'tidak' } };
    sama([g.izPetaPengguna_(fo).absensi, g.izPetaPengguna_(tutor).absensi], ['tidak', 'ubah'], 'FO dicabut, Tutor tetap');
    izin = { Tutor: { absensi: 'lihat' } };
    sama([g.izPetaPengguna_(fo).absensi, g.izPetaPengguna_(tutor).absensi], ['ubah', 'lihat'], 'Tutor diubah, FO tetap');
    const f = g.IZN.FITUR.filter((x) => x[0] === 'absensi')[0];
    sama(g.izBisaTambah_(f, 'Front Office'), false, 'absensi Tutor tidak lagi muncul sebagai fitur tambahan FO');
    sama(g.izFiturPeran_(g.izFitur_('waStafAbsenWbCatat'), 'Front Office'), 'absensiFo');
  } finally { g.izData_ = sD; }
});

// 34. aktivasi QR kartu siswa (v1.67.0)
tes('aktivasi QR: belum aktif ditolak saat pindai, centang Admin catat tunai sekali, VA lunas aktif otomatis, FO tidak boleh centang', () => {
  const nama = ['absBaca_', 'keuTagCari_', 'keuWbSemua_', 'keuBayarPeta_', 'keuTrxTab_', 'stafDariToken_', 'absSim_', 'kalAkunBawaan_', 'kalAkunSah_', 'catat_', 'npBayarDiterima_', 'npKirim_', 'aqrTagihan_'];
  const simpan = {};
  nama.forEach((k) => { simpan[k] = g[k]; });
  try {
    const v = [g.AQR.HDR.slice()], trx = [['ID TRANSAKSI', 'JENIS', 'WARGA BELAJAR', 'TAGIHAN', 'JUMLAH', 'AKUN KAS']];
    const tab = (isi) => {
      const h = {};
      isi[0].forEach((x, i) => { h[String(x).toUpperCase()] = i; });
      return { v: isi.map((b) => b.slice()), h, sh: { appendRow: (r) => isi.push(r.slice()), getLastRow: () => isi.length,
        getRange: (r, c) => ({ setValue: (x) => { isi[r - 1][c - 1] = x; }, insertCheckboxes: () => { isi[r - 1][c - 1] = false; } }) } };
    };
    const tag = { id: 'TAG-AQR-1', nama: 'Aktivasi QR ID Card', kategori: 'AQR', jumlah: 20000, sasaran: 'Semua', aktif: true };
    const wbs = [{ id: 'W1', nama: 'Ani', idRombel: 'R1', namaRombel: 'A4', aktif: true }, { id: 'W2', nama: 'Budi', idRombel: 'R1', namaRombel: 'A4', aktif: true }];
    props.setProperty(g.AQR.PROP_TAG, tag.id);
    g.absBaca_ = (n) => (n === g.AQR.TAB ? tab(v) : (() => { throw new Error('tab ' + n); })());
    g.keuTrxTab_ = () => tab(trx);
    g.keuTagCari_ = () => tag;
    g.aqrTagihan_ = () => tag;
    g.keuWbSemua_ = () => wbs;
    g.keuBayarPeta_ = () => {
      const bayar = {};
      trx.slice(1).forEach((r) => { const k = r[3] + '|' + r[2]; bayar[k] = (bayar[k] || 0) + r[4]; });
      return { bayar, ker: {} };
    };
    g.absSim_ = () => ({ tahun: '2026/2027' });
    g.kalAkunBawaan_ = (m) => (m === 'tunai' ? 'TUNAI' : 'BANK');
    g.kalAkunSah_ = () => '';
    g.catat_ = () => {}; g.npBayarDiterima_ = () => {};
    const notif = [];
    g.npKirim_ = (j, o) => { notif.push(j); };
    const orang = { TA: { id: 'A', nama: 'Admin', peran: 'Admin' }, TF: { id: 'F', nama: 'Fia', peran: 'Front Office' } };
    g.stafDariToken_ = (t) => orang[t];
    g.AQR_MEMO_ = null;
    let galat = '';
    try { g.aqrWajibAktif_({ id: 'W1' }); } catch (e) { galat = e.message; }
    sama(galat, 'QR Belum diaktifkan, silahkan lakukan aktivasi terlebih dahulu di bagian akademik', 'pesan kunci');
    galat = '';
    try { g.waStafAqrAtur('TF', { idWb: 'W1', aktif: true }); } catch (e) { galat = e.message; }
    sama(/Admin atau Kepala Sekolah/.test(galat), true, 'FO tidak boleh centang');
    sama(g.waStafAqrLapor('TF', { idWb: 'W1', catatan: 'tunai' }).sukses, true, 'FO melapor');
    sama(notif, ['aqr_lapor'], 'notifikasi ke Admin/KS');
    const h = g.waStafAqrAtur('TA', { idWb: 'W1', aktif: true });
    sama([h.jumlah, trx.length - 1, trx[1][5]], [20000, 1, 'TUNAI'], 'tunai tercatat ke arus keuangan');
    g.AQR_MEMO_ = null;
    sama(g.aqrAktif_('W1'), true, 'W1 aktif');
    g.waStafAqrAtur('TA', { idWb: 'W1', aktif: false });
    g.waStafAqrAtur('TA', { idWb: 'W1', aktif: true });
    sama(trx.length - 1, 1, 'centang ulang tidak mencatat dua kali');
    // VA: pembayaran masuk lewat tagihan -> aktif otomatis
    trx.push(['TRX-VA', 'Pemasukan', 'W2', tag.id, 20000, 'PG']);
    sama(g.aqrSetelahBayar_(tag.id, 'W2', 'VA / online', 'TRX-VA'), true, 'VA lunas');
    g.AQR_MEMO_ = null;
    sama([g.aqrAktif_('W2'), g.aqrPeta_().W2.cara], [true, 'VA / online']);
    sama(g.aqrSetelahBayar_('TAG-LAIN', 'W2', 'x', 'y'), false, 'tagihan lain diabaikan');
    sama(g.izFitur_('waStafAqrAtur'), 'aktivasiQr');
    // v1.67.1: jalur manual ikut terkunci
    const src = fs.readFileSync(path.join(dir, 'AbsenHarian.gs'), 'utf8') + fs.readFileSync(path.join(dir, 'ApiFlutter.gs'), 'utf8');
    sama((src.match(/aqrWajibAktif_\(wb\)/g) || []).length, 3, 'pindai harian, manual harian, per mapel (pindai & manual)');
  } finally { nama.forEach((k) => { g[k] = simpan[k]; }); g.AQR_MEMO_ = null; props.deleteProperty(g.AQR.PROP_TAG); }
});

// 35. VA custom (v1.68.0)
tes('VA custom: kode transaksi wajib yang ada, keterangan otomatis, siswa jadi tagihan, umum dicatat sebesar pokok saat lunas', () => {
  const nama = ['absBaca_', 'keuKatPeta_', 'keuWbSemua_', 'gwHpWb_', 'stafDariToken_', 'absSim_', 'catat_', 'npTagihanBaru_', 'npKirim_', 'keuTrxTab_',
    'gwBarisDasar_', 'gwCatatAdminBayar_', 'gwCatatBiaya_', 'gwCatatLain_', 'rfWaktu_'];
  const simpan = {};
  nama.forEach((k) => { simpan[k] = g[k]; });
  try {
    const tab = (isi) => {
      const h = {};
      isi[0].forEach((x, i) => { h[String(x).toUpperCase()] = i; });
      return { v: isi.map((b) => b.slice()), h, sh: { appendRow: (r) => isi.push(r.slice()), getRange: (r, c) => ({ setValue: (x) => { isi[r - 1][c - 1] = x; } }) } };
    };
    const vc = [g.VC.HDR.slice()], tg = [g.KEU.HDR_TAG.slice()], trx = [['ID TRANSAKSI', 'JENIS', 'KATEGORI KEUANGAN', 'JUMLAH', 'PIHAK TERKAIT', 'URAIAN']];
    g.absBaca_ = (n) => (n === g.VC.TAB ? tab(vc) : n === g.KEU.TAB_TAG ? tab(tg) : (() => { throw new Error('tab ' + n); })());
    g.keuTrxTab_ = () => tab(trx);
    g.keuKatPeta_ = () => ({ DAF: { kode: 'DAF', nama: 'Pendaftaran', jenis: 'Pemasukan' }, ATK: { kode: 'ATK', nama: 'Belanja ATK', jenis: 'Pengeluaran' } });
    g.keuWbSemua_ = () => [{ id: 'W1', nama: 'Ani', idRombel: 'R1', namaRombel: 'A4', aktif: true }];
    g.gwHpWb_ = () => ({ hp: '0812', email: '' });
    g.absSim_ = () => ({ tahun: '2026/2027' });
    g.catat_ = () => {}; g.rfWaktu_ = () => '2026-11-12 10:00';
    const tagBaru = [], notif = [];
    g.npTagihanBaru_ = (id) => tagBaru.push(id);
    g.npKirim_ = (j) => notif.push(j);
    g.gwBarisDasar_ = () => ({ 'STATUS': 'Disetujui' });
    g.gwCatatAdminBayar_ = () => 'ADM1'; g.gwCatatBiaya_ = () => 'FEE1';
    g.gwCatatLain_ = () => 'LAIN';
    const orang = { TF: { nama: 'Fia', peran: 'Front Office' }, TB: { nama: 'Bena', peran: 'Bendahara' }, TT: { nama: 'Tono', peran: 'Tutor' } };
    g.stafDariToken_ = (t) => orang[t];
    sama(g.vcKeterangan_('Pendaftaran', 'Budi Santoso', ''), 'Pembayaran Pendaftaran atas nama Budi Santoso');
    sama(g.vcKeterangan_('Biaya Ujian', 'Ani', 'susulan'), 'Biaya Ujian atas nama Ani - susulan');
    let galat = '';
    try { g.waStafVaCustomBuat('TT', { kategori: 'DAF', nama: 'Budi', pokok: 500000 }); } catch (e) { galat = e.message; }
    sama(/Front Office, dan Bendahara/.test(galat), true, 'tutor ditolak');
    galat = '';
    try { g.waStafVaCustomBuat('TF', { kategori: 'BARU', nama: 'Budi', pokok: 500000 }); } catch (e) { galat = e.message; }
    sama(/sudah ada/.test(galat), true, 'kode baru ditolak');
    galat = '';
    try { g.waStafVaCustomBuat('TF', { kategori: 'ATK', nama: 'Budi', pokok: 500000 }); } catch (e) { galat = e.message; }
    sama(/sudah ada/.test(galat), true, 'kategori pengeluaran ditolak');
    const u = g.waStafVaCustomBuat('TF', { kategori: 'DAF', nama: '  Budi   Santoso ', hp: '0812-11', pokok: '500.000' });
    sama([u.siswa, u.keterangan, tg.length, vc.length - 1], [false, 'Pembayaran Pendaftaran atas nama Budi Santoso', 1, 1], 'umum: tanpa tagihan');
    const s = g.waStafVaCustomBuat('TB', { kategori: 'DAF', idWb: 'W1', pokok: 150000 });
    sama([s.siswa, tg.length - 1, tagBaru.length], [true, 1, 1], 'siswa: tagihan dibuat + notifikasi');
    const tH = tab(tg).h;
    sama([tg[1][tH['SASARAN']], tg[1][tH['NILAI SASARAN']], tg[1][tH['KATEGORI']], tg[1][tH['JUMLAH']]], ['Siswa', 'W1', 'DAF', 150000]);
    // order DOKU "Custom" lunas: pokok 500.000 + admin 4.000
    const x = { INVOICE: 'VAC-1', REF: u.id, NAMA: 'Budi Santoso' };
    const ids = g.vcCatat_(x, 500000, 'VIRTUAL_ACCOUNT_BRI', { biaya: 4000 }, 504000, 4000);
    sama([trx.length - 1, trx[1][2], trx[1][3], trx[1][4], ids.split(',').length], [1, 'DAF', 500000, 'Budi Santoso', 3], 'pemasukan sebesar pokok dengan kode terpilih');
    sama(notif, ['va_custom_lunas']);
    sama(g.vcBaca_().data[0].status, 'Lunas');
    sama(g.vcCatat_(x, 500000, 'BRI', { biaya: 4000 }, 504000, 4000), 'LAIN', 'bayar ganda -> diperiksa');
    sama(g.izFitur_('waStafVaCustomBuat'), 'vaCustom');
  } finally { nama.forEach((k) => { g[k] = simpan[k]; }); }
});

// 36. kwitansi (v1.69.0)
tes('kwitansi: terbilang, nama penandatangan wajib nama orang, nomor tetap per transaksi, verifikasi SAH / tidak berlaku', () => {
  sama(g.kwTerbilang_(504000), 'Lima ratus empat ribu rupiah');
  sama(g.kwTerbilang_(1250000), 'Satu juta dua ratus lima puluh ribu rupiah');
  sama(g.kwTerbilang_(111), 'Seratus sebelas rupiah');
  sama(g.kwTerbilang_(1000), 'Seribu rupiah');
  sama(g.kwTerbilang_(19), 'Sembilan belas rupiah');
  const nama = ['absBaca_', 'keuSemua_', 'stafDariToken_', 'catat_', 'keuKatPeta_', 'keuWbSemua_', 'kalAkun_', 'nilLembaga_', 'kwUrl_', 'kwKop_'];
  const simpan = {};
  nama.forEach((k) => { simpan[k] = g[k]; });
  try {
    const kwt = [g.KW.HDR.slice()];
    const tab = (isi) => {
      const h = {};
      isi[0].forEach((x, j) => { h[String(x).toUpperCase()] = j; });
      return { v: isi.map((b) => b.slice()), h, sh: { appendRow: (r) => isi.push(r.slice()), getLastRow: () => isi.length, getRange: (r, c) => ({ setValue: (x) => { isi[r - 1][c - 1] = x; } }) } };
    };
    g.absBaca_ = (n) => (n === g.KW.TAB ? tab(kwt) : (() => { throw new Error('tab ' + n); })());
    const trx = [
      { id: 'T1', tanggal: '2026-11-12', jenis: 'Pemasukan', kategori: 'DAF', jumlah: 500000, pihak: 'Budi', uraian: 'Pembayaran Pendaftaran atas nama Budi', status: 'Disetujui', akun: 'TUNAI', dicatatOleh: 'Fia' },
      { id: 'T2', tanggal: '2026-11-12', jenis: 'Pengeluaran', kategori: 'ATK', jumlah: 75000, pihak: 'Toko', uraian: 'Kertas', status: 'Disetujui', akun: 'TUNAI' },
      { id: 'T3', tanggal: '2026-11-12', jenis: 'Pengeluaran', kategori: 'ATK', jumlah: 9000, uraian: 'x', status: 'Menunggu' },
      { id: 'T4', tanggal: '2026-11-12', jenis: 'Pemasukan', kategori: 'DAF', jumlah: 20000, pihak: 'Cici', uraian: 'y', status: 'Disetujui' }];
    g.keuSemua_ = () => trx;
    g.catat_ = () => {};
    g.keuKatPeta_ = () => ({ DAF: { nama: 'Pendaftaran' } });
    g.keuWbSemua_ = () => [];
    g.kalAkun_ = () => [{ kode: 'TUNAI', nama: 'Kas Tunai' }];
    g.nilLembaga_ = () => ({ nama: 'PKBM Uji', alamat: 'Jl. A', npsn: '1' });
    g.kwKop_ = () => ({ nama: 'PKBM Uji', baris: [], logo: '' });
    g.kwUrl_ = (k) => 'U?kw=' + k;
    const orang = { TA: { nama: 'Administrator', peran: 'Admin' }, TF: { nama: 'Fia Rahma', peran: 'Front Office' }, TT: { nama: 'Tono', peran: 'Tutor' } };
    g.stafDariToken_ = (t) => orang[t];
    let galat = '';
    try { g.waStafKwitansi('TA', ['T1']); } catch (e) { galat = e.message; }
    sama(/bukan nama orang/.test(galat), true, 'nama generik ditolak');
    galat = '';
    try { g.waStafKwitansi('TT', ['T1']); } catch (e) { galat = e.message; }
    sama(/Front Office/.test(galat), true, 'tutor ditolak');
    galat = '';
    try { g.waStafKwitansi('TF', ['T3']); } catch (e) { galat = e.message; }
    sama(/belum disetujui/.test(galat), true, 'transaksi menunggu ditolak');
    const a = g.waStafKwitansi('TF', ['T1', 'T2']).kwitansi;
    const thn = new Date().getFullYear();
    sama([a[0].nomor, a[1].nomor, a[0].ttd, a[0].terbilang, a[0].cara], ['KW-M/' + thn + '/0001', 'KW-K/' + thn + '/0001', { nama: 'Fia Rahma', jabatan: 'Front Office' }, 'Lima ratus ribu rupiah', 'Kas Tunai']);
    const b = g.waStafKwitansi('TF', ['T4', 'T1']).kwitansi;
    sama([b[0].nomor, b[1].nomor, b[1].kode], ['KW-M/' + thn + '/0002', 'KW-M/' + thn + '/0001', a[0].kode], 'nomor & kode tetap saat cetak ulang');
    sama(kwt.length - 1, 3, 'tidak ada nomor ganda');
    // v1.70.3: dicetak ulang oleh KS -> penandatangan tetap penerbit pertama (Fia)
    orang.TK = { nama: 'Kasih Sayang', peran: 'Kepala Sekolah' };
    const ks = g.waStafKwitansi('TK', ['T1']).kwitansi[0];
    sama([ks.nomor, ks.ttd], ['KW-M/' + thn + '/0001', { nama: 'Fia Rahma', jabatan: 'Front Office' }], 'penandatangan tetap');
    galat = '';
    try { sama(g.waStafKwitansi('TA', ['T1']).kwitansi[0].ttd.nama, 'Fia Rahma'); } catch (e) { galat = e.message; }
    sama(galat, '', 'nama generik boleh mencetak ulang kwitansi yang sudah terbit');
    const H = g.HtmlService;
    let html = '';
    g.HtmlService = { createHtmlOutput: (x) => { html = x; const o = { setTitle: () => o, addMetaTag: () => o }; return o; } };
    try {
      g.kwHalaman_(a[0].kode);
      sama(/KWITANSI SAH/.test(html), true, 'sah');
      trx[0].status = 'Dibatalkan';
      g.kwHalaman_(a[0].kode);
      sama(/TIDAK BERLAKU/.test(html), true, 'dibatalkan -> tidak berlaku');
      g.kwHalaman_('SALAH');
      sama(/tidak terdaftar/.test(html), true, 'kode palsu');
    } finally { g.HtmlService = H; }
    sama([g.izFitur_('waStafKwitansi'), g.izFitur_('waStafKwitansiDaftar')], ['kwitansi', 'kwitansi']);
  } finally { nama.forEach((k) => { g[k] = simpan[k]; }); }
});

// 37. kelayakan ujian (v1.70.0)
tes('kelayakan ujian: rumus absen A, ketuntasan per cakupan UTS/UAS, UPK kelas akhir keuangan saja, permohonan -> rekomendasi -> KS, janji gugur', () => {
  sama(g.klPersenAbsen_({ hadir: 18, total: 25 }, { hadir: 4, total: 4 }).persen, 82, '72% + 10% x 100%');
  sama(g.klPersenAbsen_({ hadir: 10, total: 10 }, { hadir: 2, total: 4 }).persen, 100, 'maks 100');
  sama(g.klPersenAbsen_({ hadir: 0, total: 0 }, { hadir: 3, total: 4 }).persen, 75, 'tanpa online = tatap muka saja');
  const nama = ['absBaca_', 'stafDariToken_', 'catat_', 'npKirim_', 'hdrOnline_', 'nilHadirKelas_', 'keuTagSemua_', 'keuBayarPeta_', 'keuWbSemua_', 'siswaDariSesi_', 'ksWb_', 'absHariIni_', 'absWaktu_'];
  const simpan = {};
  nama.forEach((k) => { simpan[k] = g[k]; });
  try {
    const aju = [g.KL.HDR.slice()];
    const tab = (isi) => {
      const h = {};
      isi[0].forEach((x, j) => { h[String(x).toUpperCase()] = j; });
      return { v: isi.map((b) => b.slice()), h, sh: { appendRow: (r) => isi.push(r.slice()), getRange: (r, c) => ({ setValue: (x) => { isi[r - 1][c - 1] = x; } }) } };
    };
    g.absBaca_ = (n) => (n === g.KL.TAB ? tab(aju) : (() => { throw new Error('tab ' + n); })());
    let hari = '2026-11-13';
    g.absHariIni_ = () => hari; g.absWaktu_ = () => hari + ' 10:00';
    g.catat_ = () => {};
    const notif = [];
    g.npKirim_ = (j) => notif.push(j);
    // sesi 1-3 lewat; UTS di sesi 4 -> batas UTS = sesi 3; item sesi 5 hanya untuk UAS
    const item = { M1: [{ id: 'A', jenis: 'Materi', n: 1, lewat: true }, { id: 'B', jenis: 'Diskusi', n: 2, lewat: true }, { id: 'C', jenis: 'Diskusi', n: 3, lewat: true },
      { id: 'D', jenis: 'Materi', n: 3, lewat: true }, { id: 'E', jenis: 'Diskusi', n: 5, lewat: true }] };
    const baca = { 'BM1|A|ani': true, 'BM1|D|ani': true }, jawab = { 'BM1|B|ani': true, 'BM1|C|ani': true };
    g.hdrOnline_ = () => ({ aktif: true, wajibLewat: { '1|1': 1, '1|2': 1, '1|3': 1, '1|5': 1 }, hadir: { 'M1|ani': { '1|1': 1, '1|2': 1, '1|3': 1, '1|5': 1 } } });
    g.nilHadirKelas_ = () => ({ gabung: () => ({ tatapMuka: { hadir: 0, total: 0 } }) });
    let sisa = 150000;
    g.keuTagSemua_ = () => ({ data: [{ id: 'T1', nama: 'SPP', aktif: true, jumlah: 150000, sasaran: 'Semua', jatuhTempo: '' }] });
    g.keuBayarPeta_ = () => ({ bayar: { 'T1|W1': 150000 - sisa }, ker: {} });
    const w = { id: 'W1', nama: 'Ani', idRombel: 'R12', namaRombel: 'C12', aktif: true };
    g.keuWbSemua_ = () => [w];
    const mkData = () => ({ per: { tahun: '2026/2027', semester: 'Ganjil', smt: 1 }, at: { blokir: true }, cfg: { uts: 4, sesiPerSemester: 18 }, syarat: 80, hari,
      peta: { kelas: { 'R12|MTK': [{ idMapel: 'M1', idRombel: 'BM1', aktif: true }] }, aktif: { 'R12|MTK': true } }, siswaBm: { BM1: [{ idRombel: 'BM1', nama: 'Ani', nisn: '' }] },
      item, baca, jawab, hk: {}, nmMapel: { MTK: 'Matematika' }, rb: { R12: { nama: 'C12' } }, sesiSt: {} });
    g.KL_MEMO_ = { aktif: mkData() };
    const c = { idRombel: 'BM1', nama: 'Ani' };
    let h = g.klWb_(g.KL_MEMO_.aktif, w, c, ['R12|MTK'], { keu: true });
    sama([h.ujian.UTS.mapel[0].tuntas.persen, h.ujian.UAS.mapel[0].tuntas.persen], [100, 80], 'UTS sesi 1-3 tuntas, UAS 4/5');
    sama([h.ujian.UTS.status, h.ujian.UAS.status, h.ujian.UPK.status, h.ujian.UPK.mapel.length], ['Belum layak', 'Belum layak', 'Belum layak', 0], 'keuangan belum lunas; UPK tanpa akademik');
    sama(h.ujian.UTS.alasan, ['keuangan']);
    sama(Object.keys(g.klWb_(g.KL_MEMO_.aktif, Object.assign({}, w, { idRombel: 'R11' }), c, ['R12|MTK'], { keu: true }).ujian), ['UTS', 'UAS'], 'bukan kelas akhir tanpa UPK');
    const ht = g.klWb_(g.KL_MEMO_.aktif, w, c, ['R12|MTK'], { keu: false });
    sama([Object.keys(ht.ujian), ht.ujian.UTS.status, ht.keu], [['UTS', 'UAS'], 'Layak', null], 'tutor: akademik saja');
    g.siswaDariSesi_ = () => ({ nama: 'Ani', idRombel: 'BM1' });
    g.ksWb_ = () => w;
    let galat = '';
    try { g.waSiswaKelayakanAju('tok', { ujian: 'UTS', alasan: 'Menunggu gajian orang tua' }); } catch (e) { galat = e.message; }
    sama(/janji bayar/.test(galat), true, 'keuangan wajib janji bayar');
    const a = g.waSiswaKelayakanAju('tok', { ujian: 'UTS', alasan: 'Menunggu gajian orang tua', janjiTanggal: '2026-11-20', janjiNominal: 100000 });
    sama([a.jenis, notif.slice(-1)[0]], ['Keuangan', 'kl_aju_keuangan']);
    galat = '';
    try { g.waSiswaKelayakanAju('tok', { ujian: 'UTS', alasan: 'Menunggu gajian orang tua', janjiTanggal: '2026-11-20', janjiNominal: 100000 }); } catch (e) { galat = e.message; }
    sama(/sedang diproses/.test(galat), true, 'tidak dobel');
    const orang = { TA: { nama: 'Ana', peran: 'Admin' }, TK: { nama: 'Kurnia', peran: 'Koordinator Kurikulum' }, TB: { nama: 'Bena', peran: 'Bendahara' }, TS: { nama: 'Kasih', peran: 'Kepala Sekolah' }, TT: { nama: 'Tono', peran: 'Tutor', id: 'U9' } };
    g.stafDariToken_ = (t) => orang[t];
    galat = '';
    try { g.waStafKelayakanRekomendasi('TK', { id: a.id, bagian: 'akademik', setuju: true, catatan: 'oke saja' }); } catch (e) { galat = e.message; }
    sama(/Koordinator Unit, Pengampu Mapel, atau Admin/.test(galat), true, 'v1.94.0: kurikulum bukan pemberi rekomendasi akademik');
    galat = '';
    try { g.waStafKelayakanRekomendasi('TA', { id: a.id, bagian: 'akademik', setuju: true, catatan: 'oke saja' }); } catch (e) { galat = e.message; }
    sama(/tidak memerlukan/.test(galat), true, 'permohonan keuangan tidak perlu rekomendasi akademik');
    sama(g.waStafKelayakanRekomendasi('TB', { id: a.id, bagian: 'keuangan', setuju: true, catatan: 'janji wajar' }).status, 'Menunggu KS');
    galat = '';
    try { g.waStafKelayakanPutus('TB', { id: a.id, setuju: true, catatan: 'setuju' }); } catch (e) { galat = e.message; }
    sama(/Kepala Sekolah/.test(galat), true, 'bendahara tidak memutus');
    sama(g.waStafKelayakanPutus('TS', { id: a.id, setuju: true, catatan: 'Boleh ikut UTS' }).status, 'Disetujui');
    g.KL_MEMO_ = { aktif: mkData() };
    h = g.klWb_(g.KL_MEMO_.aktif, w, c, ['R12|MTK'], { keu: true });
    sama([h.ujian.UTS.status, h.ujian.UAS.status], ['Layak dengan catatan', 'Belum layak'], 'izin hanya untuk UTS');
    hari = '2026-11-21'; sisa = 100000;
    g.KL_MEMO_ = { aktif: mkData() };
    h = g.klWb_(g.KL_MEMO_.aktif, w, c, ['R12|MTK'], { keu: true });
    sama([h.ujian.UTS.status, notif.includes('kl_janji')], ['Belum layak', true], 'janji gugur');
    sama(g.izFitur_('waStafKelayakanDaftar'), 'kelayakanUjian');
    galat = '';
    try { g.waStafKelayakanPanggil('TK', { idWb: 'W1', pesan: 'Datang ke ruang guru' }); } catch (e) { galat = e.message; }
    sama(/Pemanggilan/.test(galat), true, 'v1.94.0: kurikulum hanya melihat');
    sama(g.waStafKelayakanPanggil('TA', { idWb: 'W1', pesan: 'Datang ke ruang kurikulum Senin pukul 09.00' }).sukses, true);
  } finally { nama.forEach((k) => { g[k] = simpan[k]; }); g.KL_MEMO_ = {}; }
});

// v1.94.0: dispensasi kelayakan hanya untuk pelaksanaan: nilai ujian siswa yang disetujui ikut tetap ditahan
tes('dispensasi kelayakan: nilai/hasil ujian ditahan hanya untuk ujian & siswa yang diberi dispensasi', () => {
  const sv = ['klAjuBaca_', 'nilPeriode_', 'sbWbSiswa_', 'sbMasaDariJadwal_'], simpan = {};
  sv.forEach((k) => { simpan[k] = g[k]; });
  try {
    g.KL_DIS_MEMO_ = null;
    g.klAjuBaca_ = () => ({ data: [{ STATUS: 'Disetujui', 'ID WB': 'W1', UJIAN: 'UTS', TAHUN: '2026/2027', SEMESTER: 'Ganjil' },
      { STATUS: 'Ditolak', 'ID WB': 'W2', UJIAN: 'UTS', TAHUN: '2026/2027', SEMESTER: 'Ganjil' }] });
    g.nilPeriode_ = (q) => (q ? { tahun: q.tahun, semester: q.semester, smt: q.semester === 'Ganjil' ? 1 : 2 } : { tahun: '2026/2027', semester: 'Ganjil', smt: 1 });
    g.sbWbSiswa_ = (r, n) => ({ id: n === 'Ani' ? 'W1' : 'W2' });
    g.sbMasaDariJadwal_ = () => null;
    sama(g.sbTertahan_({ jenis: 'UTS', smt: 1 }, 'BM1', 'Ani').dispensasi, true, 'UTS Ani ditahan');
    sama(g.sbTertahan_({ jenis: 'UAS', smt: 1 }, 'BM1', 'Ani'), null, 'UAS tidak');
    sama(g.sbTertahan_({ jenis: 'UTS', smt: 2 }, 'BM1', 'Ani'), null, 'semester lain tidak');
    sama(g.sbTertahan_({ jenis: 'UTS', smt: 1 }, 'BM1', 'Budi'), null, 'permohonan ditolak tidak menahan');
    sama(g.sbTertahan_({ jenis: 'TRYOUT', smt: 1 }, 'BM1', 'Ani'), null, 'tryout tanpa syarat');
  } finally { sv.forEach((k) => { g[k] = simpan[k]; }); g.KL_DIS_MEMO_ = null; }
});

// v1.133.0: Admin / KS membuka nilai dispensasi akademik; bagian keuangan tetap menahan sampai lunas
tes('buka nilai dispensasi: saklar ON membuka semua aspek, OFF kembali ke kelayakan', () => {
  const sv = ['klAjuBaca_', 'nilPeriode_', 'sbWbSiswa_', 'sbMasaDariJadwal_', 'sbMasaBayar_', 'sbStatusWb_'], simpan = {};
  sv.forEach((k) => { simpan[k] = g[k]; });
  try {
    g.KL_DIS_MEMO_ = null;
    const per = { TAHUN: '2026/2027', SEMESTER: 'Ganjil', UJIAN: 'UAS', STATUS: 'Disetujui' };
    g.klAjuBaca_ = () => ({ data: [
      Object.assign({ 'ID WB': 'W1', JENIS: 'Akademik', 'NILAI DIBUKA': '2026-12-12 · Admin · tugas lengkap' }, per),
      Object.assign({ 'ID WB': 'W2', JENIS: 'Keduanya', 'NILAI DIBUKA': '2026-12-12 · Admin · tugas lengkap' }, per),
      Object.assign({ 'ID WB': 'W3', JENIS: 'Akademik', 'NILAI DIBUKA': '' }, per)] });
    g.nilPeriode_ = (q) => (q ? { tahun: q.tahun, semester: q.semester, smt: q.semester === 'Ganjil' ? 1 : 2 } : { tahun: '2026/2027', semester: 'Ganjil', smt: 1 });
    g.sbWbSiswa_ = (r, n) => ({ id: { Ani: 'W1', Budi: 'W2', Cici: 'W3' }[n] });
    g.sbMasaDariJadwal_ = () => ({ nama: 'UAS' });
    g.sbMasaBayar_ = () => ({ aktif: true });
    let sisa = 50000;
    g.sbStatusWb_ = () => ({ wajib: true, lunas: sisa === 0, sisa });
    const j = { jenis: 'UAS', smt: 1 };
    sama(g.sbTertahan_(j, 'BM1', 'Ani'), null, 'akademik dibuka -> nilai tampil');
    // v1.152.0: saklar ON membuka semua aspek (akademik + keuangan) walau belum lunas
    sama(g.sbTertahan_(j, 'BM1', 'Budi'), null, 'Keduanya dibuka -> tampil walau belum lunas');
    sama(!!g.sbTertahan_(j, 'BM1', 'Cici'), true, 'belum dibuka tetap ditahan');
    sisa = 0;
    sama(g.sbTertahan_(j, 'BM1', 'Budi'), null, 'Keduanya dibuka + lunas -> tampil');
    // v1.139.0: saklar buka nilai semua siswa di masa ujian
    sisa = 50000;
    g.sbMasaDariJadwal_ = () => ({ nama: 'UAS', nilaiTerbuka: '2026-12-13 14:00 · Kepala Sekolah' });
    sama([g.sbTertahan_(j, 'BM1', 'Budi'), g.sbTertahan_(j, 'BM1', 'Cici')], [null, null], 'saklar terbuka: dispensasi & belum lunas tampil');
    g.sbMasaDariJadwal_ = () => ({ nama: 'UAS', nilaiTerbuka: '' });
    sama([!!g.sbTertahan_(j, 'BM1', 'Budi'), !!g.sbTertahan_(j, 'BM1', 'Cici')], [false, true], 'saklar masa ditutup: saklar siswa ON tetap terbuka, OFF kembali ditahan');
  } finally { sv.forEach((k) => { g[k] = simpan[k]; }); g.KL_DIS_MEMO_ = null; }
});

// v1.152.0: saklar buka nilai dispensasi ON/OFF, siswa tertentu atau semua
tes('saklar buka nilai: ON/OFF per siswa & semua, OFF mengembalikan penahanan', () => {
  const sv = ['klAjuBaca_', 'nilPeriode_', 'stafDariToken_', 'klBukaNilaiSegarkan_', 'npKirim_', 'catat_', 'absWaktu_', 'perfGantiVersi_', 'SpreadsheetApp'], simpan = {};
  sv.forEach((k) => { simpan[k] = g[k]; });
  try {
    const per = { TAHUN: '2026/2027', SEMESTER: 'Ganjil', STATUS: 'Disetujui' };
    const baris = [
      Object.assign({ ID: 'K1', 'ID WB': 'W1', NAMA: 'Ani', UJIAN: 'UAS', JENIS: 'Akademik', 'NILAI DIBUKA': '', baris: 2 }, per),
      Object.assign({ ID: 'K2', 'ID WB': 'W2', NAMA: 'Budi', UJIAN: 'UAS', JENIS: 'Keuangan', 'NILAI DIBUKA': '', baris: 3 }, per),
      Object.assign({ ID: 'K3', 'ID WB': 'W3', NAMA: 'Cici', UJIAN: 'UTS', JENIS: 'Keduanya', 'NILAI DIBUKA': '', baris: 4 }, per),
      Object.assign({ ID: 'K4', 'ID WB': 'W4', NAMA: 'Dedi', UJIAN: 'UAS', JENIS: 'Akademik', 'NILAI DIBUKA': '' }, per, { STATUS: 'Ditolak', baris: 5 })];
    const h = { 'NILAI DIBUKA': 0 }, tulis = [], notif = [];
    g.klAjuBaca_ = () => ({ t: { h, v: [['NILAI DIBUKA']], sh: { getRange: (r, c) => ({ setValue: (v) => { tulis.push([r, v]); baris.find((x) => x.baris === r)['NILAI DIBUKA'] = v; } }) } },
      data: baris.map((x) => Object.assign({}, x)) });
    g.nilPeriode_ = () => ({ tahun: '2026/2027', semester: 'Ganjil', smt: 1 });
    g.stafDariToken_ = (t) => ({ KS: { nama: 'Bu KS', peran: 'Kepala Sekolah' }, T: { nama: 'Pak T', peran: 'Tutor' } }[t]);
    g.klBukaNilaiSegarkan_ = () => {}; g.catat_ = () => {}; g.absWaktu_ = () => '2026-12-16 10:00'; g.perfGantiVersi_ = () => {};
    g.npKirim_ = (k, o) => notif.push(o.siswa);
    g.SpreadsheetApp = { flush() {} };
    let galat = '';
    try { g.waStafKelayakanBukaNilai('KS', { id: ['K1'], catatan: 'ok' }); } catch (e) { galat = e.message; }
    sama(/alasan/.test(galat), true, 'ON wajib alasan');
    const a = g.waStafKelayakanBukaNilai('KS', { id: ['K1', 'K4'], catatan: 'tugas lengkap' });
    sama([a.dibuka.map((x) => x.id), a.lewati.map((x) => x.id), /Bu KS/.test(baris[0]['NILAI DIBUKA'])], [['K1'], ['K4'], true], 'ON siswa tertentu');
    const b = g.waStafKelayakanBukaNilai('KS', { semua: true, ujian: 'UAS', catatan: 'kebijakan sekolah' });
    sama(b.dibuka.map((x) => x.id), ['K2'], 'ON semua UAS: hanya yang belum dibuka, termasuk dispensasi keuangan');
    const c = g.waStafKelayakanBukaNilai('KS', { id: 'K1', buka: false });
    sama([c.ditutup.map((x) => x.id), baris[0]['NILAI DIBUKA']], [['K1'], ''], 'OFF siswa tertentu tanpa alasan');
    const d = g.waStafKelayakanBukaNilai('KS', { semua: true, buka: false });
    sama(d.ditutup.map((x) => x.id), ['K2'], 'OFF semua');
    sama(notif.length, 2, 'notifikasi hanya saat ON');
    galat = '';
    try { g.waStafKelayakanBukaNilai('T', { semua: true, buka: false }); } catch (e) { galat = e.message; }
    sama(/Admin atau Kepala Sekolah/.test(galat), true, 'tutor tidak boleh');
  } finally { sv.forEach((k) => { g[k] = simpan[k]; }); g.KL_DIS_MEMO_ = null; }
});

// v1.152.0: rekap nilai masa UTS/UAS juga membaca tab NILAI (upload), tanda U
tes('rekap nilai masa: nilai upload (tab NILAI) mengisi sel, tanda U; hasil online tetap', () => {
  const sv = ['muJadwalMasa_', 'ujtPetaMapel_', 'nilSiswaBm_', 'muPilihNama_', 'ujBaca_', 'munSemua_', 'munUnitSiswa_', 'nilPeriode_', 'nilPetaBm_', 'absBaca_', 'keuWbSemua_', 'kuKop_', 'absWaktu_'], simpan = {};
  sv.forEach((k) => { simpan[k] = g[k]; });
  try {
    g.muJadwalMasa_ = () => [{ idUjian: 'U1', idMapel: 'M1', jenis: 'UAS', tanggal: '2026-12-01', mode: 'Online', kkm: 70 }];
    g.ujtPetaMapel_ = () => ({ M1: { idRombel: 'BM1', namaRombel: 'Kelas 7', namaMapel: 'IPA' } });
    g.nilSiswaBm_ = () => ({ BM1: [{ nama: 'Ani', nisn: '1' }, { nama: 'Budi', nisn: '2' }, { nama: 'Cici', nisn: '3' }] });
    g.muPilihNama_ = () => null; g.munSemua_ = () => []; g.munUnitSiswa_ = () => '';
    g.ujBaca_ = () => [{ 'ID Ujian': 'U1', 'ID Rombel': 'BM1', 'Nama Siswa': 'Ani', Total: '10', Persen: '88', Jenis: 'Utama', Ronde: '0' }];
    g.nilPeriode_ = () => ({ tahun: '2026/2027', semester: 'Ganjil', smt: 1 });
    g.nilPetaBm_ = () => ({ kelas: { 'R7|IPA': [{ idMapel: 'M1', idRombel: 'BM1' }] } });
    const H = ['ROMBEL', 'MAPEL', 'JENIS ASESMEN', 'WARGA BELAJAR', 'NILAI', 'TAHUN PELAJARAN', 'SEMESTER'];
    const h = {}; H.forEach((x, i) => { h[x] = i; });
    g.absBaca_ = () => ({ h, v: [H, ['R7', 'IPA', 'UAS', 'W2', '75', '2026/2027', 'Ganjil'], ['R7', 'IPA', 'UTS', 'W3', '90', '2026/2027', 'Ganjil'], ['R7', 'IPA', 'UAS', 'W3', '80', '2025/2026', 'Ganjil']] });
    g.keuWbSemua_ = () => [{ id: 'W1', nama: 'Ani', nisn: '1', idRombel: 'R7' }, { id: 'W2', nama: 'Budi', nisn: '2', idRombel: 'R7' }, { id: 'W3', nama: 'Cici', nisn: '3', idRombel: 'R7' }];
    g.kuKop_ = () => ({}); g.absWaktu_ = () => '';
    const r = g.rnmInti_({ id: 'MS1', nama: 'UAS', jenis: 'UAS', smt: 1, kkm: 70 }, 'X');
    const sis = r.rombel[0].siswa, nil = (n) => sis.find((x) => x.nama === n).nilai.U1;
    sama([nil('Ani'), nil('Budi'), nil('Cici')], [{ n: 88, t: '' }, { n: 75, t: 'U' }, null], 'online, upload U, jenis/tahun lain tidak');
    sama(r.rombel[0].mapel[0].ikut, 2, 'statistik ikut menghitung upload');
  } finally { sv.forEach((k) => { g[k] = simpan[k]; }); }
});

// v1.153.3: item diunggah terlambat tidak merugikan; nilai dispensasi akademik mengikuti kelayakan terkini
tes('kelayakan: item terlambat diunggah tutor tidak dihitung bila belum dikerjakan; dispensasi akademik mengikuti status terkini', () => {
  const d = { item: { M1: [
    { id: 'A', jenis: 'Materi', judul: 'a', n: 1, lewat: true, telat: true },
    { id: 'B', jenis: 'Diskusi', judul: 'b', n: 1, lewat: true, telat: true },
    { id: 'C', jenis: 'Materi', judul: 'c', n: 2, lewat: true, telat: false }] }, baca: { 'R1|C|ani': true }, jawab: { 'R1|B|ani': true } };
  const t = g.klTuntas_(d, [{ idMapel: 'M1' }], { idRombel: 'R1', nama: 'Ani' }, 18, false);
  sama([t.done, t.total, t.persen], [2, 2, 100], 'materi terlambat & belum dibuka tidak dihitung; diskusi terlambat yang sudah dinilai dihitung');
  const sv = ['klAjuBaca_', 'nilPeriode_', 'sbWbSiswa_', 'sbMasaDariJadwal_', 'sbMasaBayar_', 'sbStatusWb_', 'klAkaLive_'], simpan = {};
  sv.forEach((k) => { simpan[k] = g[k]; });
  try {
    g.KL_DIS_MEMO_ = null;
    const per = { TAHUN: '2026/2027', SEMESTER: 'Ganjil', UJIAN: 'UAS', STATUS: 'Disetujui', 'NILAI DIBUKA': '', 'MAPEL KURANG': 'Seni Budaya (tuntas 0%)' };
    g.klAjuBaca_ = () => ({ data: [Object.assign({ 'ID WB': 'W1', JENIS: 'Akademik' }, per), Object.assign({ 'ID WB': 'W2', JENIS: 'Keduanya' }, per)] });
    g.nilPeriode_ = (q) => (q ? { tahun: q.tahun, semester: q.semester, smt: q.semester === 'Ganjil' ? 1 : 2 } : { tahun: '2026/2027', semester: 'Ganjil', smt: 1 });
    g.sbWbSiswa_ = (r, n) => ({ id: { Ani: 'W1', Budi: 'W2' }[n] });
    g.sbMasaDariJadwal_ = () => ({ nama: 'UAS' }); g.sbMasaBayar_ = () => ({ aktif: true });
    g.sbStatusWb_ = () => ({ wajib: true, lunas: false, sisa: 50000 });
    const j = { jenis: 'UAS', smt: 1 };
    g.klAkaLive_ = () => ({ ok: true, kurang: '' });
    sama(g.sbTertahan_(j, 'BM1', 'Ani'), null, 'akademik kini terpenuhi -> nilai tampil');
    const b = g.sbTertahan_(j, 'BM1', 'Budi');
    sama([b.bayar, /akademik/.test(b.pesan), /belum lunas/.test(b.pesan)], [true, false, true], 'Keduanya: tinggal alasan biaya');
    g.klAkaLive_ = () => ({ ok: false, kurang: 'Matematika (absen 60%)' });
    const a = g.sbTertahan_(j, 'BM1', 'Ani');
    sama([a.bayar, /Matematika \(absen 60%\)/.test(a.pesan), /Seni Budaya/.test(a.pesan)], [false, true, false], 'alasan memakai kekurangan terkini, tanpa bayar');
    g.klAkaLive_ = () => null;
    sama(/Seni Budaya/.test(g.sbTertahan_(j, 'BM1', 'Ani').pesan), true, 'tidak dapat dihitung -> catatan saat dispensasi');
  } finally { sv.forEach((k) => { g[k] = simpan[k]; }); g.KL_DIS_MEMO_ = null; }
});

tes('hitung ulang nilai tertahan: akademik terpenuhi/kurang dilaporkan, saklar ON dilewati, simpanan disegarkan', () => {
  const sv = ['stafDariToken_', 'klData_', 'keuWbSemua_', 'klAjuPeriode_', 'klAkaLive_', 'klBukaNilaiSegarkan_', 'bljKotor_', 'catat_', 'perfGantiVersi_'], simpan = {};
  sv.forEach((k) => { simpan[k] = g[k]; });
  try {
    let segar = 0, kotor = 0;
    g.stafDariToken_ = (t) => ({ KS: { nama: 'Bu KS', peran: 'Kepala Sekolah' }, T: { nama: 'T', peran: 'Tutor' } }[t]);
    g.klData_ = () => ({}); g.keuWbSemua_ = () => [{ id: 'W1' }, { id: 'W2' }, { id: 'W3' }, { id: 'W4' }];
    const base = { STATUS: 'Disetujui', UJIAN: 'UAS', 'NILAI DIBUKA': '' };
    g.klAjuPeriode_ = () => [Object.assign({}, base, { 'ID WB': 'W1', NAMA: 'Ani', JENIS: 'Akademik' }), Object.assign({}, base, { 'ID WB': 'W2', NAMA: 'Budi', JENIS: 'Keduanya' }),
      Object.assign({}, base, { 'ID WB': 'W3', NAMA: 'Cici', JENIS: 'Akademik', 'NILAI DIBUKA': 'x' }), Object.assign({}, base, { 'ID WB': 'W4', NAMA: 'Dedi', JENIS: 'Keuangan' }),
      Object.assign({}, base, { 'ID WB': 'W1', NAMA: 'Ani', JENIS: 'Akademik', STATUS: 'Ditolak', UJIAN: 'UTS' })];
    g.klAkaLive_ = (w) => (w.id === 'W1' ? { ok: true, kurang: '' } : { ok: false, kurang: 'Seni Budaya (tuntas 40%)' });
    g.klBukaNilaiSegarkan_ = (x) => { segar = x.length; }; g.bljKotor_ = () => { kotor++; }; g.catat_ = () => {}; g.perfGantiVersi_ = () => {};
    const h = g.waStafKelayakanHitungUlang('KS', {});
    sama([h.total, h.dibuka, h.terpenuhi.map((x) => x.nama), h.kurang.map((x) => x.nama + ':' + x.kurang), segar, kotor],
      [4, 1, ['Ani'], ['Budi:Seni Budaya (tuntas 40%)'], 4, 1], 'laporan & penyegaran');
    let galat = '';
    try { g.waStafKelayakanHitungUlang('T', {}); } catch (e) { galat = e.message; }
    sama(/Admin atau Kepala Sekolah/.test(galat), true, 'tutor tidak boleh');
  } finally { sv.forEach((k) => { g[k] = simpan[k]; }); }
});

tes('tugas tambahan selesai: kekurangan diambil dari kriteria kelayakan (mapel kurang saja), admin saja, tercatat sebagai penyelesaian admin', () => {
  const sv = ['stafDariToken_', 'klData_', 'keuWbSemua_', 'klKeysRombel_', 'klCocok_', 'klWb_', 'klBatas_', 'hdrOnline_', 'taInfo_', 'getSheet', 'abSheet_', 'bacaSheet_', 'absTab_',
    'riwayatLupakan_', 'brdLupakanSiswa_', 'kcpTanda_', 'klAjuPeriode_', 'klBukaNilaiSegarkan_', 'bljKotor_', 'catat_', 'absWaktu_', 'perfGantiVersi_', 'SpreadsheetApp', 'taWaktuTeks_'], simpan = {};
  sv.forEach((k) => { simpan[k] = g[k]; });
  try {
    const tulis = {};
    const lembar = (nama, hdr) => ({ getLastRow: () => 1, getLastColumn: () => (hdr || []).length,
      getRange: (r, c, n, m) => ({ getValues: () => [hdr || []], getValue: () => 'Catatan', setNumberFormat() { return this; }, setValue() { return this; }, setFontWeight() { return this; },
        setValues: (v) => { tulis[nama] = (tulis[nama] || []).concat(v); } }) });
    g.stafDariToken_ = (t) => ({ A: { nama: 'Admin', peran: 'Admin' }, KS: { nama: 'KS', peran: 'Kepala Sekolah' } }[t]);
    g.klData_ = () => ({ periodeAktif: true, per: { smt: 1 }, cfg: {}, rb: { R7: { nama: 'Kelas 7' } }, peta: { kelas: { 'R7|SBD': [{ idMapel: 'M1', idRombel: 'BM1' }], 'R7|MTK': [{ idMapel: 'M2', idRombel: 'BM1' }] } },
      item: { M1: [{ id: 'A', jenis: 'Materi', judul: 'a', n: 2, lewat: true }, { id: 'B', jenis: 'Diskusi', judul: 'b', n: 3, lewat: true }, { id: 'K', jenis: 'Ujian', judul: 'k', n: 3, lewat: true },
        { id: 'T', jenis: 'Materi', judul: 't', n: 4, lewat: true, telat: true }, { id: 'Z', jenis: 'Diskusi', judul: 'z', n: 12, lewat: true }],
        M2: [{ id: 'C', jenis: 'Materi', judul: 'c', n: 2, lewat: true }] }, baca: {}, jawab: {} });
    g.keuWbSemua_ = () => [{ id: 'W1', nama: 'Ani', idRombel: 'R7' }];
    g.klKeysRombel_ = () => ['R7|SBD', 'R7|MTK']; g.klCocok_ = () => ({ idRombel: 'BM1', nama: 'Ani' }); g.klBatas_ = () => 8;
    g.klWb_ = () => ({ ujian: { UTS: { akaOk: false, mapel: [{ kode: 'SBD', nama: 'Seni Budaya', ok: false, okTuntas: false, okAbsen: false }, { kode: 'MTK', nama: 'Matematika', ok: true, okTuntas: true, okAbsen: true }] } } });
    g.hdrOnline_ = () => ({ aktif: true, wajibLewat: { '1|1': true, '1|2': true, '1|9': true }, hadir: { 'M1|ani': { '1|1': true } } });
    g.taInfo_ = () => ({ mulaiMs: 0 }); g.taWaktuTeks_ = () => '2026-08-01 00:00:00';
    g.getSheet = () => lembar('jwb', ['ID Rombel', 'ID Mapel', 'Nama Mapel', 'ID Materi', 'Judul Materi', 'Jenis', 'Nama Siswa', 'Jawaban', 'Nilai', 'Waktu Kirim']);
    g.abSheet_ = () => lembar('abs'); g.bacaSheet_ = () => lembar('baca'); g.absTab_ = () => lembar('audit');
    g.riwayatLupakan_ = () => {}; g.brdLupakanSiswa_ = () => {}; g.kcpTanda_ = () => {}; g.klAjuPeriode_ = () => []; g.klBukaNilaiSegarkan_ = () => {};
    g.bljKotor_ = () => {}; g.catat_ = () => {}; g.absWaktu_ = () => 'w'; g.perfGantiVersi_ = () => {}; g.SpreadsheetApp = { flush() {} };
    const pr = g.waStafKelayakanTugasTambahan('A', { idWb: 'W1', ujian: 'UTS', pratinjau: true });
    sama([pr.mapel.length, pr.mapel[0].mapel, pr.total], [1, 'Seni Budaya', { absensi: 1, materi: 1, diskusi: 1, kuis: 1 }], 'hanya mapel kurang; materi terlambat & sesi > batas dilewati; kuis jadi sisa');
    sama(pr.mapel[0].sesiAbsensi, '2', 'absensi hanya sesi wajib terlewat <= batas yang belum hadir');
    let galat = '';
    try { g.waStafKelayakanTugasTambahan('KS', { idWb: 'W1', ujian: 'UTS', catatan: 'tugas lengkap' }); } catch (e) { galat = e.message; }
    sama(/hanya dapat dicatat oleh Admin/.test(galat), true, 'KS tidak boleh');
    const h = g.waStafKelayakanTugasTambahan('A', { idWb: 'W1', ujian: 'UTS', catatan: 'tugas portofolio' });
    sama([h.sukses, tulis.abs.length, tulis.abs[0][6], /Diselesaikan Admin: Tugas tambahan UTS: tugas portofolio/.test(tulis.abs[0][8]), tulis.baca.length, tulis.jwb.length, tulis.jwb[0][8], tulis.audit.length],
      [true, 1, 'Hadir', true, 1, 1, '', 3], 'ditulis: absensi Hadir, baca, diskusi tanpa nilai, audit');
    // v1.153.5 massal: semua siswa belum memenuhi; yang sudah memenuhi & yang hanya tersisa kuis tidak masuk daftar isi
    g.keuWbSemua_ = () => [{ id: 'W1', nama: 'Ani', idRombel: 'R7', aktif: true }, { id: 'W2', nama: 'Budi', idRombel: 'R7', aktif: true },
      { id: 'W3', nama: 'Cici', idRombel: 'R7', aktif: true }, { id: 'W4', nama: 'Dedi', idRombel: 'R7', aktif: false }];
    g.klCocok_ = (d, idR, keys, w) => ({ idRombel: 'BM1', nama: w.nama });
    const ujMapel = { akaOk: false, mapel: [{ kode: 'SBD', nama: 'Seni Budaya', ok: false, okTuntas: false, okAbsen: false }] };
    g.klWb_ = (d, w) => ({ ujian: { UAS: w.id === 'W2' ? { akaOk: true, mapel: [] } : ujMapel } });
    g.klData_ = () => ({ periodeAktif: true, per: { smt: 1 }, cfg: {}, rb: { R7: { nama: 'Kelas 7' } }, peta: { kelas: { 'R7|SBD': [{ idMapel: 'M1', idRombel: 'BM1' }] } },
      item: { M1: [{ id: 'A', jenis: 'Materi', judul: 'a', n: 2, lewat: true }, { id: 'K', jenis: 'Ujian', judul: 'k', n: 3, lewat: true }] },
      baca: { 'BM1|A|cici': true }, jawab: {} });
    g.hdrOnline_ = () => ({ aktif: false, wajibLewat: {}, hadir: {} });
    const pm = g.waStafKelayakanTugasTambahanMassal('A', { ujian: 'UAS1', pratinjau: true });
    sama([pm.siswa.map((x) => x.nama), pm.hanyaKuis.map((x) => x.nama), pm.total.materi], [['Ani'], ['Cici'], 1], 'pratinjau massal: memenuhi/nonaktif dilewati, hanya-kuis dipisah');
    let gm = '';
    try { g.waStafKelayakanTugasTambahanMassal('KS', { ujian: 'UAS', idWbs: ['W1'], catatan: 'tugas lengkap' }); } catch (e) { gm = e.message; }
    sama(/hanya dapat dicatat oleh Admin/.test(gm), true, 'massal: KS tidak boleh');
    gm = '';
    try { g.waStafKelayakanTugasTambahanMassal('A', { ujian: 'UAS', idWbs: [], catatan: 'tugas lengkap' }); } catch (e) { gm = e.message; }
    sama(/minimal satu siswa/.test(gm), true, 'massal: wajib pilih siswa');
    Object.keys(tulis).forEach((k) => { delete tulis[k]; });
    const hm = g.waStafKelayakanTugasTambahanMassal('A', { ujian: 'UAS', idWbs: ['W1', 'W2', 'W3'], catatan: 'remedial kelas' });
    sama([hm.sukses, hm.siswa.length, hm.lewati, tulis.baca.length, /Tugas tambahan UAS: remedial kelas/.test(tulis.baca[0][7]), tulis.audit.length], [true, 1, 2, 1, true, 1], 'massal: hanya siswa terpilih yang bisa dilengkapi ditulis');
  } finally { sv.forEach((k) => { g[k] = simpan[k]; }); }
});

tes('cetak tagihan gabungan: filter status/rombel/tagihan, tagihan nonaktif dilewati, sasaran per rombel', () => {
  const sv = ['stafDariToken_', 'keuWajib_', 'keuTagSemua_', 'keuWbSemua_', 'keuBayarPeta_', 'keuKatPeta_', 'nilLembaga_', 'absHariIni_'], simpan = {};
  sv.forEach((k) => { simpan[k] = g[k]; });
  try {
    g.stafDariToken_ = () => ({ nama: 'B', peran: 'Bendahara' }); g.keuWajib_ = () => ({ lihat: true });
    g.keuTagSemua_ = () => ({ data: [{ id: 'T1', nama: 'SPP Juli', kategori: 'K', jumlah: 100, sasaran: 'Semua', aktif: true, jatuhTempo: '2026-07-10' },
      { id: 'T2', nama: 'UTS', kategori: 'K', jumlah: 50, sasaran: 'Rombel', nilaiSasaran: 'R8', aktif: true, jatuhTempo: '2026-09-01' },
      { id: 'T3', nama: 'Lama', kategori: 'K', jumlah: 10, sasaran: 'Semua', aktif: false }] });
    g.keuWbSemua_ = () => [{ id: 'W1', nama: 'Ani', idRombel: 'R7', namaRombel: 'Kelas 7', aktif: true }, { id: 'W2', nama: 'Budi', idRombel: 'R8', namaRombel: 'Kelas 8', aktif: true },
      { id: 'W3', nama: 'Cici', idRombel: 'R8', namaRombel: 'Kelas 8', aktif: false }];
    g.keuBayarPeta_ = () => ({ bayar: { 'T1|W1': 100, 'T1|W2': 40 }, ker: {} });
    g.keuKatPeta_ = () => ({ K: { nama: 'Iuran' } }); g.nilLembaga_ = () => ({ nama: 'PKBM' }); g.absHariIni_ = () => '2026-12-16';
    const k = (r) => r.baris.map((x) => x.idTagihan + ':' + x.nama + ':' + x.sisa);
    sama(k(g.waStafTagihanCetak('t', {})), ['T1:Budi:60', 'T2:Budi:50'], 'bawaan: belum lunas, tagihan aktif');
    sama(k(g.waStafTagihanCetak('t', { status: 'semua' })), ['T1:Ani:0', 'T1:Budi:60', 'T2:Budi:50'], 'semua status');
    sama(k(g.waStafTagihanCetak('t', { status: 'lunas' })), ['T1:Ani:0'], 'lunas');
    sama(k(g.waStafTagihanCetak('t', { status: 'semua', idRombel: 'R7' })), ['T1:Ani:0'], 'per rombel');
    sama(k(g.waStafTagihanCetak('t', { status: 'semua', idTagihan: ['T3'] })), ['T3:Ani:10', 'T3:Budi:10'], 'tagihan terpilih (termasuk nonaktif)');
    const r = g.waStafTagihanCetak('t', {});
    sama([r.tagihan.length, r.rombel.map((x) => x.nama), r.baris[0].kategori, r.baris[0].status], [3, ['Kelas 7', 'Kelas 8'], 'Iuran', 'Sebagian'], 'daftar pilihan & kategori');
  } finally { sv.forEach((k) => { g[k] = simpan[k]; }); }
});

tes('mutasi tagihan siswa: debit tagihan, kredit bayar & keringanan, saldo berjalan, rentang tanggal', () => {
  const sv = ['stafDariToken_', 'keuWajib_', 'keuTagSemua_', 'keuWbSemua_', 'keuBayarPeta_', 'keuKatPeta_', 'nilLembaga_', 'absHariIni_', 'keuSemua_', 'absBaca_'], simpan = {};
  sv.forEach((k) => { simpan[k] = g[k]; });
  try {
    g.stafDariToken_ = () => ({ nama: 'B', peran: 'Bendahara' }); g.keuWajib_ = () => ({ lihat: true });
    g.keuTagSemua_ = () => ({ data: [{ id: 'T1', nama: 'SPP Juli', kategori: 'K', jumlah: 100, sasaran: 'Semua', aktif: true, jatuhTempo: '2026-07-10', dibuatPada: '2026-07-01' },
      { id: 'T2', nama: 'UTS', kategori: 'K', jumlah: 50, sasaran: 'Semua', aktif: true, jatuhTempo: '2026-09-10', dibuatPada: '2026-09-01' },
      { id: 'T3', nama: 'Ditutup', kategori: 'K', jumlah: 70, sasaran: 'Semua', aktif: false, dibuatPada: '2026-06-01' }] });
    g.keuWbSemua_ = () => [{ id: 'W1', nama: 'Ani', idRombel: 'R7', namaRombel: 'Kelas 7', aktif: true }];
    g.keuBayarPeta_ = () => ({ bayar: { 'T1|W1': 60 }, ker: { 'T1|W1': 10 } });
    g.keuKatPeta_ = () => ({ K: { nama: 'Iuran' } }); g.nilLembaga_ = () => ({ nama: 'PKBM' }); g.absHariIni_ = () => '2026-12-16';
    g.keuSemua_ = () => [{ id: 'X1', idWb: 'W1', jenis: 'Pemasukan', status: 'Disetujui', idTagihan: 'T1', tanggal: '2026-07-05', jumlah: 60, uraian: 'Pembayaran SPP' },
      { id: 'X2', idWb: 'W1', jenis: 'Pemasukan', status: 'Ditolak', idTagihan: 'T1', tanggal: '2026-07-06', jumlah: 99, uraian: '' },
      { id: 'X3', idWb: 'W1', jenis: 'Pemasukan', status: 'Disetujui', idTagihan: 'T3', tanggal: '2026-06-02', jumlah: 70, uraian: '' }];
    const hdr = ['ID', 'TAGIHAN', 'WARGA BELAJAR', 'JUMLAH', 'ALASAN', 'DICATAT PADA'];
    g.absBaca_ = () => ({ h: Object.fromEntries(hdr.map((x, i) => [x, i])), v: [hdr, ['K1', 'T1', 'W1', 10, 'yatim', '2026-07-20 10:00:00']] });
    const m = g.waStafTagihanMutasi('t', { idWb: 'W1' });
    sama(m.mutasi.map((x) => x.jenis + ':' + x.debit + ':' + x.kredit + ':' + x.saldo), ['Tagihan:100:0:100', 'Bayar:0:60:40', 'Keringanan:0:10:30', 'Tagihan:50:0:80'], 'urutan & saldo berjalan');
    sama([m.saldoAkhir, m.sisaTagihan, m.tagihan.length], [80, 80, 2], 'saldo akhir = sisa tagihan; tagihan nonaktif & transaksi ditolak tidak dihitung');
    const t1 = m.tagihan.filter((x) => x.id === 'T1')[0];
    sama(t1.bayar.map((x) => x.jenis + ':' + x.tanggal + ':' + x.jumlah), ['Bayar:2026-07-05:60', 'Keringanan:2026-07-20:10'], 'rincian pembayaran per tagihan');
    sama([t1.lunasPada, m.tagihan.filter((x) => x.id === 'T2')[0].bayar.length], ['', 0], 'belum lunas -> tanpa tanggal lunas');
    const r = g.waStafTagihanMutasi('t', { idWb: 'W1', dari: '2026-07-10', sampai: '2026-08-31' });
    sama([r.saldoAwal, r.mutasi.map((x) => x.jenis), r.saldoAkhir], [40, ['Keringanan'], 30], 'rentang tanggal: saldo awal dibawa');
    g.keuWbSemua_ = () => [{ id: 'W2', nama: 'Budi', idRombel: 'R8', namaRombel: 'Kelas 8', aktif: true }, { id: 'W1', nama: 'Ani', idRombel: 'R7', namaRombel: 'Kelas 7', aktif: true },
      { id: 'W3', nama: 'Cici', idRombel: 'R7', namaRombel: 'Kelas 7', aktif: false }];
    g.keuBayarPeta_ = () => ({ bayar: { 'T1|W1': 60, 'T1|W2': 100, 'T2|W2': 50 }, ker: { 'T1|W1': 10 } });
    const ms = g.waStafTagihanMutasiMassal('t', {});
    sama([ms.siswa.map((x) => x.wb.nama + ':' + x.sisaTagihan), ms.rombel.map((x) => x.nama), ms.siswa[0].saldoAkhir], [['Ani:80', 'Budi:0'], ['Kelas 7', 'Kelas 8'], 80], 'massal: urut rombel, nonaktif dilewati');
    sama(g.waStafTagihanMutasiMassal('t', { hanyaTunggakan: true }).siswa.map((x) => x.wb.nama), ['Ani'], 'massal: hanya yang masih menunggak');
    sama(g.waStafTagihanMutasiMassal('t', { idRombel: 'R8' }).siswa.map((x) => x.wb.nama), ['Budi'], 'massal: per rombel');
  } finally { sv.forEach((k) => { g[k] = simpan[k]; }); }
});

tes('dokumen kelulusan: ruang cap & tanda tangan 32 mm, Ketua Yayasan sejajar Kepala, SK berbutir gantung & diktum KESATU', () => {
  const d = { namaPaket: 'Paket C', kelasAkhir: 12, tahun: '2026/2027', ketuaYayasan: 'Bayu', tutor: [], mapel: [], siswa: [],
    rekap: { total: 2, l: 1, p: 1, lulus: 0, lulusL: 0, lulusP: 0 } };
  const c = { kop: { nama: 'PKBM X', kepala: 'Kepala Y', kota: 'Cirebon' }, draf: true };
  const ba = g.kllHalaman_(d, 'ba', { tanggal: '2026-12-17' }, c).hal[0];
  const baris = ba.slice(ba.lastIndexOf('<table style="width:100%;border-collapse:collapse;margin-top:16px'));
  sama([/Ketua Yayasan,<\/td><td[^>]*>Kepala PKBM X,/.test(baris), /height:32mm/.test(baris), /Bayu<\/u><\/b><\/td><td[^>]*><b><u>Kepala Y/.test(baris)], [true, true, true], 'BA: jabatan & nama sebaris');
  const sk = g.kllHalaman_(d, 'sk', { tanggal: '2026-12-17' }, c).hal[0];
  sama([/KESATU/.test(sk), /PERTAMA/.test(sk), /width:6mm[^>]*>a\.<\/td>/.test(sk), /Ditetapkan di/.test(sk), /height:32mm/.test(sk)], [true, false, true, true, true], 'SK rapi');
  sama(/height:32mm/.test(g.kllHalaman_(d, 'daftar', { tanggal: '2026-12-17' }, c).hal[0]), true, 'daftar lulusan: ruang cap lebar');
});

tes('cetak PDF: sel tabel selalu bening agar watermark tidak terpotong (sekali pasang, tanpa/dengan head)', () => {
  const a = g.pdfBening_('<html><head><style>th{background:#fff}</style></head><body><table><tr><th>x</th></tr></table></body></html>');
  sama([a.indexOf('data-bening') < a.indexOf('</head>'), /th,td\{background-color:transparent!important\}/.test(a), g.pdfBening_(a) === a], [true, true, true]);
  sama(g.pdfBening_('<table></table>').indexOf('data-bening') > 0, true, 'tanpa head: disisipkan di depan');
  sama(g.ttdKsSisip_('<p>x</p>').indexOf('data-bening') > 0, true, 'semua jalur ttdKsSisip_ ikut bening');
});

tes('ruang cap & ttd seragam (RUANG_MM) dan ukuran cap/ttd sebanding, lebar dibatasi', () => {
  const r = g.pdfRuangTtd_('Kepala,<br><br><br><br><b><u>Nama</u></b>|Bendahara<br><br><br><br>(....)|a<br><br>b|<td><br><br><br></td>');
  sama((r.match(/height:32mm/g) || []).length, 2, 'dua blok ttd dilebarkan, sel kosong & 2 br dibiarkan');
  sama(/a<br><br>b/.test(r), true);
  sama(g.tksUkuranMm_({ w: 160, h: 80 }, g.TKS.TTD_MM, g.TKS.TTD_MAKS_LEBAR), { w: '50.0', h: '25.0' }, 'ttd normal setinggi TTD_MM');
  sama(g.tksUkuranMm_({ w: 400, h: 50 }, g.TKS.TTD_MM, g.TKS.TTD_MAKS_LEBAR), { w: '62.0', h: '7.8' }, 'ttd sangat lebar dikecilkan sebanding');
  sama(g.TKS.CAP_MM - 3.5 < g.TKS.RUANG_MM, true, 'puncak cap di bawah baris jabatan');
});

tes('PDF berkop per siswa: watermark berulang disimpan sekali (tidak lagi "Dokumen terlalu besar")', () => {
  const asli = Utilities.base64Decode;
  Utilities.base64Decode = (b) => Array.from(Buffer.from(b, 'base64'));
  try {
    const png = Buffer.alloc(90000, 7); Buffer.from([137, 80, 78, 71, 13, 10, 26, 10, 0, 0, 0, 13, 73, 72, 68, 82]).copy(png, 0);
    png.writeUInt32BE(900, 16); png.writeUInt32BE(450, 20);
    const wm = '<div data-wm="1" style="position:absolute;z-index:-1"><img src="data:image/png;base64,' + png.toString('base64') + '" style="width:120mm"></div>';
    let html = '<html><head><style>x{}</style></head><body>';
    for (let i = 0; i < 40; i++) html += '<div class="hal" style="position:relative">' + wm + 'Siswa ' + i + '</div>';
    html += '</body></html>';
    const h = g.pdfGambarSekali_(html);
    sama([html.length > 3000000, h.length < 200000], [true, true], 'ukuran turun di bawah batas');
    sama([(h.match(/base64,/g) || []).length, (h.match(/class="pgs0" style="width:120mm;height:60\.0mm"/g) || []).length], [1, 40], 'satu gambar, 40 pemakaian, rasio tetap');
    const satu = '<html><head></head><body>' + wm + '</body></html>';
    sama(g.pdfGambarSekali_(satu), satu, 'gambar tunggal tidak diubah');
  } finally { Utilities.base64Decode = asli; }
});

tes('simulasi biaya calon siswa: kriteria pendaftaran, nominal bisa disesuaikan, tanpa mendaftar', () => {
  const sv = ['taBaca_', 'muSemua_', 'absHariIni_', 'aqrTagihan_', 'bsAturan_', 'rfAturan_'];
  const simpan = {}; sv.forEach((k) => { simpan[k] = g[k]; });
  const galatSb = (f, re) => { let m = ''; try { f(); } catch (e) { m = String(e.message); } if (!re.test(m)) throw new Error('galat diharapkan ' + re + ', didapat "' + m + '"'); };
  try {
    g.taBaca_ = () => ({ label: '2026/2027', mulai: '2026-07-27', sesiPerSemester: 18, uts: 9, uas: 18, upk: 0, jumlahSemester: 2 });
    g.muSemua_ = () => []; g.absHariIni_ = () => '2026-12-17'; g.aqrTagihan_ = () => ({ jumlah: 20000 });
    g.bsAturan_ = () => JSON.parse(JSON.stringify(g.BS.BAWAAN));
    g.rfAturan_ = () => ({});
    // usia 20, daftar Desember (setelah Agustus) -> biaya pendidikan dikenakan; kelas 10 -> sampai kelas 12
    const r = g.sbSimulasi_({ kelas: 10, tglLahir: '2006-05-01', tglDaftar: '2026-12-17', jalur: 'link', nama: 'Budi' });
    sama([r.calon.paket, r.calon.kelasAkhir, r.didik.wajib, r.item[0].prioritas, r.item[2].jumlah, r.kriteria.map((k) => k.ok)], ['C', 12, true, 1, 1500000, [true, false]]);
    sama([r.totalAwal, r.total, r.item[r.item.length - 1].jenis, r.perTahun.length], [1720000, 1720000 + r.totalUjian, 'UPK', 3]);
    sama(r.saran.some((t) => /Januari dan akhir/.test(t)), false, 'tanpa saran mendaftar tahun depan');
    // nominal disesuaikan + potongan; ujian ikut nominal baru
    const u = g.sbSimulasi_({ kelas: 10, tglLahir: '2006-05-01', tglDaftar: '2026-12-17', jalur: 'link', ubah: { daftar: '150.000', uts: 30000, potongan: 500000 } });
    sama([u.item[0].jumlah, u.item[2].jumlah, u.item.filter((t) => t.jenis === 'UTS').every((t) => t.jumlah === 30000), u.ubahan.map((x) => x.kunci)], [150000, 1000000, true, ['daftar', 'uts', 'potongan']]);
    // petugas membebaskan biaya pendidikan
    const b = g.sbSimulasi_({ kelas: 7, tglLahir: '2012-01-01', tglDaftar: '2027-01-10', jalur: 'standar', ubah: { wajibDidik: 'tidak' } });
    sama([b.calon.paket, b.calon.kelasAkhir, b.didik.wajib, b.item.some((t) => t.prioritas === 3)], ['B', 9, false, false]);
    galatSb(() => g.sbSimulasi_({ kelas: 13 }), /kelas tujuan/);
    // v1.156.2: PDF untuk calon tanpa catatan internal; saran usia/bulan tidak muncul bila biaya pendidikan ditetapkan lembaga
    const p = g.sbSimulasi_({ kelas: 10, tglLahir: '2006-05-01', tglDaftar: '2026-12-17', jalur: 'link', ubah: { wajibDidik: 'ya' } });
    sama(p.item.some((t) => /cicil/i.test(t.kapan)), false, 'biaya pendidikan tanpa keterangan cicilan');
    sama([p.didik.wajib, p.didik.alasanCalon, p.saran.some((t) => /tidak dikenakan/.test(t))], [true, 'sesuai ketetapan lembaga', false]);
    // v1.156.1: usia wajib; boleh angka usia tanpa tanggal lahir
    galatSb(() => g.sbSimulasi_({ kelas: 10, tglDaftar: '2026-12-17' }), /tanggal lahir atau usia/);
    // usia saat ini 22 (2026), daftar Maret 2027 -> usia 23 pada 2027 -> dikenakan
    const us = g.sbSimulasi_({ kelas: 10, usiaKini: 22, tglDaftar: '2027-03-01', jalur: 'link' });
    sama([us.calon.usia, us.kriteria[0].ok, us.kriteria[1].ok, us.didik.wajib, /Usia 23 tahun/.test(us.didik.alasan)], [23, false, true, true, true]);
    // tepat di batas: peringatan ulang tahun
    const bt = g.sbSimulasi_({ kelas: 10, usiaKini: 21, tglDaftar: '2026-12-20', jalur: 'link' });
    sama([bt.calon.usia, bt.kriteria[0].ok, bt.saran.every((t) => /^Tanggal ujian bertanda/.test(t))], [21, true, true]);
    galatSb(() => g.sbSimulasi_({ kelas: 10, usiaKini: 200 }), /Usia tidak sah/);
    galatSb(() => g.sbSimulasi_({ kelas: 10, usiaKini: 17, tglDaftar: '2026-01-01' }), /sebelum hari ini/);
    galatSb(() => g.sbSimulasi_({ kelas: 10, usiaKini: 17, ubah: { daftar: -5 } }), /tidak sah/);
  } finally { sv.forEach((k) => { g[k] = simpan[k]; }); }
});

// v1.95.0: tanggal sesi mengikuti kalender akademik (kaldik Jawa Barat 2026/2027)
tes('kaldik: minggu libur >= 3 hari dilewati, sesi tetap UAS bertanggal, jeda antarsemester, tanpa kaldik = rumus lama', () => {
  const kaldik = {"s1": {"mulai": "2026-07-27", "rapor": "2026-12-23", "libur": [{"dari": "2026-08-17", "sampai": "2026-08-17", "nama": "Proklamasi Kemerdekaan RI"}, {"dari": "2026-08-25", "sampai": "2026-08-25", "nama": "Maulid Nabi Muhammad SAW"}, {"dari": "2026-12-24", "sampai": "2026-12-24", "nama": "Cuti bersama Natal"}, {"dari": "2026-12-25", "sampai": "2026-12-25", "nama": "Hari Natal"}, {"dari": "2026-12-28", "sampai": "2027-01-08", "nama": "Libur semester 1"}], "tetap": {"18": {"dari": "2026-11-23", "sampai": "2026-12-13", "ket": "Asesmen sumatif akhir semester"}}}, "s2": {"mulai": "2027-01-11", "rapor": "2027-06-25", "libur": [{"dari": "2027-02-06", "sampai": "2027-02-06", "nama": "Tahun Baru Imlek"}, {"dari": "2027-02-08", "sampai": "2027-02-12", "nama": "Libur awal Ramadan"}, {"dari": "2027-03-08", "sampai": "2027-03-19", "nama": "Libur Idul Fitri 1448 H"}, {"dari": "2027-03-09", "sampai": "2027-03-09", "nama": "Hari Raya Nyepi"}, {"dari": "2027-04-26", "sampai": "2027-04-26", "nama": "Wafat Isa Almasih"}, {"dari": "2027-05-01", "sampai": "2027-05-01", "nama": "Hari Buruh"}, {"dari": "2027-05-06", "sampai": "2027-05-06", "nama": "Kenaikan Isa Almasih"}, {"dari": "2027-05-16", "sampai": "2027-05-16", "nama": "Hari Raya Waisak"}, {"dari": "2027-05-17", "sampai": "2027-05-17", "nama": "Idul Adha 1448 H"}, {"dari": "2027-06-01", "sampai": "2027-06-01", "nama": "Hari Lahir Pancasila"}, {"dari": "2027-06-06", "sampai": "2027-06-06", "nama": "Tahun Baru Islam"}, {"dari": "2027-06-28", "sampai": "2027-07-09", "nama": "Libur akhir tahun ajaran"}], "tetap": {"18": {"dari": "2027-06-07", "sampai": "2027-06-20", "ket": "Asesmen sumatif akhir tahun"}}}};
  const cfg = Object.assign({}, g.TA.DEFAULT, { jumlahSemester: 2, sesiPerSemester: 18, uts: 9, uas: 18, kaldik });
  g.TA_JADWAL_MEMO_ = null;
  const j = g.taJadwal_(cfg), r = (s, n) => [g.taIsoLokal_(j[s][n - 1].a), g.taIsoLokal_(j[s][n - 1].b)];
  sama(r(1, 1), ['2026-07-27', '2026-08-02'], 'S1 sesi 1 = jadwal lama');
  sama(r(1, 17), ['2026-11-16', '2026-11-22'], 'S1 sesi 17 tidak bergeser (libur 1 hari tidak menggeser)');
  sama(r(1, 18), ['2026-11-23', '2026-12-13'], 'UAS S1 mencakup ASAS');
  sama(r(2, 1), ['2027-01-11', '2027-01-17'], 'S2 mulai hari pertama masuk, bukan 30 Nov');
  sama(r(2, 5), ['2027-02-15', '2027-02-21'], 'minggu awal Ramadan dilewati');
  sama(r(2, 8), ['2027-03-22', '2027-03-28'], 'dua minggu Idul Fitri dilewati');
  sama(r(2, 9), ['2027-03-29', '2027-04-04'], 'UTS S2');
  sama(r(2, 17), ['2027-05-24', '2027-05-30'], 'sesi 17');
  sama(r(2, 18), ['2027-06-07', '2027-06-20'], 'UAS S2 = ASAT (31 Mei = minggu cadangan)');
  sama(j.peringatan, [], 'minggu efektif cukup');
  const w = j.minggu[2].filter((x) => x.senin === '2027-05-31')[0];
  sama([w.sesi, w.efektif], [[], true], 'minggu cadangan tanpa sesi');
  const rt = g.taRentang_(cfg, 2, 1);
  sama([rt.mulai.getFullYear(), rt.mulai.getMonth(), rt.mulai.getDate(), rt.mulai.getHours(), rt.selesai.getDate(), rt.selesai.getHours()], [2027, 0, 11, 0, 17, 23], 'taRentang_ memakai kaldik');
  const lama = Object.assign({}, cfg, { kaldik: null });
  g.TA_JADWAL_MEMO_ = null;
  const rl = g.taRentang_(lama, 2, 1);
  sama([rl.mulai.getMonth(), rl.mulai.getDate()], [10, 30], 'tanpa kaldik: rumus lama (S2 langsung menyambung)');
  // kurang minggu efektif -> peringatan
  g.TA_JADWAL_MEMO_ = null;
  const sempit = Object.assign({}, cfg, { kaldik: { s1: { mulai: '2026-07-27', libur: [], tetap: { 18: { dari: '2026-10-05', sampai: '2026-10-11' } } } } });
  sama(g.taJadwal_(sempit).peringatan.length > 0, true, 'minggu efektif kurang diperingatkan');
  let galat = '';
  try { g.taKaldikBersih_({ s1: { mulai: '2026-07-27' }, s2: { mulai: '2026-07-01' } }, 18); } catch (e) { galat = e.message; }
  sama(/setelah Semester 1/.test(galat), true);
  g.TA_JADWAL_MEMO_ = null;
});

// v1.95.0: libur kaldik -> agenda KALDIK-* (tambah, ubah nama, hapus yang hilang); agenda kaldik tidak bisa diubah manual
tes('kaldik -> agenda: sinkron libur, agenda kaldik hanya baca', () => {
  const sv = ['muTab_', 'agSemua_', 'agLupakan_', 'ujNow_'], simpan = {};
  sv.forEach((k) => { simpan[k] = g[k]; });
  try {
    let rows = [{ id: 'KALDIK-20261224-20261224', nama: 'Lama', baris: 2 }, { id: 'KALDIK-20260101-20260101', nama: 'Hilang', baris: 3 }, { id: 'AG-X', nama: 'Manual', baris: 4 }];
    const tambah = [], ubah = [], hapus = [];
    g.muTab_ = () => ({ deleteRow: (b) => { hapus.push(b); rows = rows.filter((r) => r.baris !== b); }, appendRow: (r) => tambah.push(r), getRange: (b) => ({ setValue: (v) => ubah.push([b, v]) }) });
    g.agSemua_ = () => rows.map((r) => Object.assign({}, r));
    g.agLupakan_ = () => {};
    g.ujNow_ = () => '2026-11-28 10:00';
    const cfg = { label: '2026/2027', kaldik: { s1: { libur: [{ dari: '2026-12-24', sampai: '2026-12-24', nama: 'Cuti bersama Natal' }, { dari: '2026-12-28', sampai: '2027-01-08', nama: 'Libur semester 1' }] } } };
    const h = g.agSinkronKaldik_(cfg);
    sama([h.tambah, h.ubah, h.hapus], [1, 1, 1]);
    sama(hapus, [3], 'agenda kaldik yang tidak ada lagi dihapus; agenda manual tidak disentuh');
    const baru = tambah[0], i = g.AG.HDR.indexOf.bind(g.AG.HDR);
    sama([baru[i('ID')], baru[i('JENIS')], baru[i('STATUS')], baru[i('GANTI JADWAL')]], ['KALDIK-20261228-20270108', 'Libur (kalender akademik)', 'Disahkan', 'Ya']);
    let galat = '';
    try { g.agWajibManual_({ id: 'KALDIK-20261228-20270108' }); } catch (e) { galat = e.message; }
    sama(/kalender akademik/.test(galat), true);
  } finally { sv.forEach((k) => { g[k] = simpan[k]; }); }
});

// v1.95.0: pengingat H-1 libur (kaldik & libur manual) ke siswa sasaran, tutor terdampak, staf
tes('libur: pengingat H-1, libur panjang menyebut tanggal masuk kembali, Minggu saja dilewati', () => {
  const sv = ['agSah_', 'absHariIni_', 'agPenerima_', 'agTutorTerdampak_', 'npKirim_', 'agTeksSasaran_'], simpan = {};
  sv.forEach((k) => { simpan[k] = g[k]; });
  try {
    const kirim = [];
    g.absHariIni_ = () => '2026-12-27';
    g.agSah_ = () => [
      { id: 'KALDIK-20261228-20270108', nama: 'Libur semester 1', jenis: 'Libur (kalender akademik)', dari: '2026-12-28', sampai: '2027-01-08', sasaran: { mode: 'semua', nilai: [] } },
      { id: 'AG-1', nama: 'TKA', jenis: 'TKA', dari: '2026-12-28', sampai: '2026-12-28', sasaran: { mode: 'semua', nilai: [] } },
      { id: 'AG-2', nama: 'Libur desa', jenis: 'Libur khusus', dari: '2026-12-29', sampai: '2026-12-29', sasaran: { mode: 'semua', nilai: [] } },
    ];
    g.agPenerima_ = () => ({ sasaran: ['W1', 'W2'], bukan: [], rombel: [] });
    g.agTutorTerdampak_ = () => ['T1'];
    g.agTeksSasaran_ = () => 'Semua siswa';
    const taAsli = g.taBaca_; g.taBaca_ = () => ({ kaldik: { s2: { mulai: '2027-01-11' } } });
    g.npKirim_ = (j, o) => kirim.push([j, o.judul, o.isi]);
    sama(g.agPengingatLibur_(), 1, 'hanya libur yang mulai besok; TKA bukan libur');
    sama(kirim.map((x) => x[0]), ['agenda_libur', 'agenda_tutor', 'agenda_staf']);
    sama(/kembali 11 Januari 2027/.test(kirim[0][2]), true, 'masuk kembali = hari pertama semester 2');
    sama(kirim[0][1], 'Besok libur: Libur semester 1');
    g.taBaca_ = taAsli;
  } finally { sv.forEach((k) => { g[k] = simpan[k]; }); }
});

// v1.95.0: templat Excel kaldik -> kaldik (lembar CONTOH Jawa Barat 2026/2027)
tes('templat kaldik: baca baris, kategori otomatis, galat per baris, susun semester, hari pertama semester berjalan dipertahankan', () => {
  const sv = ['oflBacaXlsx_'], simpan = {};
  sv.forEach((k) => { simpan[k] = g[k]; });
  try {
    const hdr = g.KT.KOLOM;
    const isi = g.KT.CONTOH.map((r, i) => [i + 1, String(r[0]), r[1], r[2], r[3], r[4], '']);
    isi.push([99, '', '2026-12-02', '', 'Rapat yayasan', '', '']);   // kategori kosong -> kegiatan, semester kosong -> 1
    g.oflBacaXlsx_ = () => ({ KALDIK: [['TEMPLAT'], [], [], [], [], [], [], hdr].concat(isi) });
    const r = g.ktBaca_('x');
    sama([r.galat, r.baris.length, r.baris[r.baris.length - 1].kategori], [[], g.KT.CONTOH.length + 1, 'kegiatan']);
    const cfg = { uts: 9, uas: 18, sesiPerSemester: 18, kaldik: { s1: { mulai: '2026-07-27', tetap: {} } } };
    const s = g.ktSusun_(r.baris, cfg, {});
    sama(s.galat, []);
    sama([s.kaldik.s1.mulai, s.kaldik.s2.mulai, s.kaldik.s1.rapor, s.kaldik.s2.rapor], ['2026-07-27', '2027-01-11', '2026-12-23', '2027-06-25'], 'S1 berjalan: hari pertama dipertahankan');
    sama(/sudah berjalan/.test(s.info[0]), true);
    sama([s.kaldik.s1.tetap[18].dari, s.kaldik.s1.tetap[18].sampai, s.kaldik.s2.tetap[18].dari, s.kaldik.s2.tetap[18].sampai],
      ['2026-11-30', '2026-12-13', '2027-06-07', '2027-06-20'], 'UAS dibulatkan Senin-Minggu');
    sama(s.kaldik.s2.libur.some((l) => l.dari === '2027-03-08' && l.sampai === '2027-03-19'), true);
    sama(s.kaldik.s1.libur.length, 5);
    const s2 = g.ktSusun_(r.baris, cfg, { gantiMulai: true });
    sama(s2.kaldik.s1.mulai, '2026-07-15', 'gantiMulai: ikut templat');
    // galat per baris
    g.oflBacaXlsx_ = () => ({ KALDIK: [hdr, [1, '3', '2027-01-11', '', 'Hari pertama', 'Hari pertama masuk', ''], [2, '', '2027-02-10', '2027-02-08', 'Libur', 'Libur', ''],
      [3, '', 'besok', '', 'x', '', ''], [4, '', '2027-03-01', '', 'y', 'Liburan', '']] });
    const e = g.ktBaca_('x');
    sama(e.galat.length, 4, 'semester 3, tanggal terbalik, tanggal tak terbaca, kategori tak dikenal');
  } finally { sv.forEach((k) => { g[k] = simpan[k]; }); }
});

// v1.97.0: bukti kehadiran & pakta integritas
tes('bukti kehadiran: belum berlaku dilewati, GPS wajib, pakta wajib centang & tanda tangan', () => {
  const sv = ['siswaDariSesi_', 'absHariIni_', 'ujJadwalDariUjian_'], simpan = {};
  sv.forEach((k) => { simpan[k] = g[k]; });
  try {
    g.siswaDariSesi_ = () => ({ nama: 'Ani', idRombel: 'R1' });
    g.absHariIni_ = () => '2026-12-01';
    const props = g.PropertiesService.getScriptProperties();
    const lama = props.getProperty(g.BH.PROP_MULAI);
    props.setProperty(g.BH.PROP_MULAI, '2027-01-11');
    sama(g.waSiswaBuktiHadir('x', {}).lewati, true, 'sebelum tanggal mulai: dilewati');
    props.setProperty(g.BH.PROP_MULAI, '2026-11-01');
    let galat = '';
    try { g.waSiswaBuktiHadir('x', { idItem: 'ABS|1|1' }); } catch (e) { galat = e.message; }
    sama(/GPS wajib/.test(galat), true);
    g.ujJadwalDariUjian_ = () => ({ idMapel: 'M1' });
    galat = '';
    try { g.waSiswaPakta('x', { idUjian: 'U1', setuju: false, ttd: 'AAAA' }); } catch (e) { galat = e.message; }
    sama(/Centang/.test(galat), true);
    galat = '';
    try { g.waSiswaPakta('x', { idUjian: 'U1', setuju: true, ttd: 'AAAA' }); } catch (e) { galat = e.message; }
    sama(/belum diisi/.test(galat), true);
    if (lama) props.setProperty(g.BH.PROP_MULAI, lama); else props.deleteProperty && props.deleteProperty(g.BH.PROP_MULAI);
  } finally { sv.forEach((k) => { g[k] = simpan[k]; }); }
});

// 38. batalkan jadwal mulai tanggal (v1.70.2)
tes('batalkan jadwal: berlaku sampai sehari sebelum tanggal, yang belum berjalan dinonaktifkan, tanggal lampau ditolak', () => {
  const nama = ['jadBacaPm_', 'stafDariToken_', 'jadPeran_', 'absHariIni_', 'catat_'];
  const simpan = {};
  nama.forEach((k) => { simpan[k] = g[k]; });
  try {
    const isi = [['ID PEMETAAN', 'AKTIF', 'TANGGAL SELESAI'], ['P1', true, ''], ['P2', true, ''], ['P3', true, '2026-11-10']];
    const data = [{ id: 'P1', baris: 2, aktif: true, dari: '2026-07-20', sampai: '' }, { id: 'P2', baris: 3, aktif: true, dari: '2026-11-20', sampai: '' },
      { id: 'P3', baris: 4, aktif: true, dari: '2026-07-20', sampai: '2026-11-10' }];
    g.jadBacaPm_ = () => ({ t: { h: { 'ID PEMETAAN': 0, AKTIF: 1, 'TANGGAL SELESAI': 2 }, sh: { getRange: (r, c) => ({ setValue: (x) => { isi[r - 1][c - 1] = x; } }) } }, data });
    g.stafDariToken_ = () => ({ nama: 'Adi', peran: 'Admin' });
    g.jadPeran_ = () => ({ kelola: true });
    g.absHariIni_ = () => '2026-11-13';
    g.catat_ = () => {};
    let galat = '';
    try { g.waStafPemetaanBatal('t', { id: ['P1'], mulai: '2026-11-01' }); } catch (e) { galat = e.message; }
    sama(/sebelum hari ini/.test(galat), true);
    const h = g.waStafPemetaanBatal('t', { id: ['P1', 'P2', 'P3'], mulai: '2026-11-16' });
    sama([h.jumlah, h.dilewati, isi[1][2], isi[2][1], isi[3][2]], [2, 1, '2026-11-15', false, '2026-11-10']);
    sama(g.izFitur_('waStafPemetaanBatal'), 'jadwal');
  } finally { nama.forEach((k) => { g[k] = simpan[k]; }); }
});

// 39. pemeliharaan: kunci sumber masalah & buang dari daftar (v1.70.4)
tes('pemeliharaan: kunci sumber masalah diurai, masalah yang ditindak dibuang dari daftar audit', () => {
  sama(g.pmlUraiKunci_('el|ROM-C11|Ryan Habibi'), { jenis: 'el', idR: 'ROM-C11', nama: 'Ryan Habibi' });
  sama(g.pmlUraiKunci_('wb|WB-9'), { jenis: 'wb', id: 'WB-9' });
  let galat = '';
  try { g.pmlUraiKunci_(''); } catch (e) { galat = e.message; }
  sama(/Periksa sekarang/.test(galat), true, 'audit lama tanpa kunci');
  const simpan = g.pmlSheet_;
  try {
    const isi = [g.PML.HDR_AUDIT.slice(), ['w', 'Tidak ditemukan di Data Induk', 'Ryan', '', '', 'C11', '', '', 'el|R|Ryan'],
      ['w', 'Rombel berbeda', 'Ani', '', 'W1', 'C10', 'C11', '', 'el|R|Ani'], ['w', 'Tidak ditemukan di Data Induk', 'Kusna', '', '', 'C11', '', '', 'el|R|Kusna']];
    g.pmlSheet_ = () => ({
      getLastRow: () => isi.length,
      getRange: (r, c, n, w) => ({
        getValues: () => isi.slice(r - 1, r - 1 + n).map((x) => x.slice(c - 1, c - 1 + w)),
        clearContent: () => { for (let i = r - 1; i < r - 1 + n; i++) isi[i] = isi[i].map(() => ''); },
        setValues: (vals) => { vals.forEach((v, i) => { isi[r - 1 + i] = v.slice(); }); },
      }),
    });
    sama(g.pmlBuangMasalah_('el|R|Ryan'), 1);
    sama([isi[1][2], isi[2][2], isi[3][2]], ['Ani', 'Kusna', ''], 'sisa digeser naik');
  } finally { g.pmlSheet_ = simpan; }
  sama([g.izFitur_('waAdminCekDataRinci'), g.izFitur_('waAdminCekDataTindak')], ['pemeliharaan', 'pemeliharaan']);
});

// 40. impor jadwal dari Excel (v1.70.5)
tes('impor jadwal: pilihan dikenali, mapel harus ada di rombel, bentrok antarbaris & dengan jadwal lama ditolak, tanggal dibaca', () => {
  const simpan = g.ubPetaUnit_;
  try {
    g.ubPetaUnit_ = () => ({ U1: { id: 'U1', nama: 'Unit Barat', aktif: true } });
    const d = {
      kelas: [{ idRombel: 'R1', kodeMapel: 'MTK', namaRombel: 'C11', namaMapel: 'Matematika', program: 'PKT-C', idTutor: '' },
        { idRombel: 'R1', kodeMapel: 'BIND', namaRombel: 'C11', namaMapel: 'Bahasa Indonesia', program: 'PKT-C', idTutor: 'T2' },
        { idRombel: 'R2', kodeMapel: 'MTK', namaRombel: 'C12', namaMapel: 'Matematika', program: 'PKT-C', idTutor: '' }],
      rombel: [{ id: 'R1', nama: 'C11' }, { id: 'R2', nama: 'C12' }],
      mapel: [{ kode: 'MTK', nama: 'Matematika', label: 'MTK - Matematika' }, { kode: 'BIND', nama: 'Bahasa Indonesia', label: 'BIND - Bahasa Indonesia' }],
      tutor: [{ id: 'T1', nama: 'Budi', label: 'Budi' }, { id: 'T2', nama: 'Sari', label: 'Sari' }],
      slot: [{ id: 'S1', nama: 'Sesi 1', mulai: '15:00', selesai: '16:00', label: 'Sesi 1 (15:00–16:00)' }, { id: 'S2', nama: 'Sesi 2', mulai: '16:00', selesai: '17:00', label: 'Sesi 2 (16:00–17:00)' }],
      unit: [{ id: 'U1', nama: 'Unit Barat' }]
    };
    const ada = [{ id: 'L1', aktif: true, idRombel: 'R2', kodeMapel: 'MTK', idTutor: 'T9', hari: 'Senin', mulai: '16:00', selesai: '17:00', dari: '2026-11-01', sampai: '', unit: '' }];
    const baris = [['TEMPLAT'], [], ['NO', 'ROMBEL', 'MAPEL', 'TUTOR', 'HARI', 'SESI', 'TANGGAL MULAI', 'TANGGAL SELESAI', 'UNIT'],
      ['1', 'C11', 'MTK - Matematika', 'Budi', 'Senin', 'Sesi 1 (15:00–16:00)', '2026-11-16', '31/12/2026', 'Unit Barat'],
      ['2', 'C12', 'MTK - Matematika', 'Budi', 'Senin', 'Sesi 1 (15:00–16:00)', '2026-11-16', '', ''],          // tutor sama jam sama mapel sama = kelas gabungan (boleh)
      ['3', 'C11', 'BIND - Bahasa Indonesia', '', 'Senin', 'Sesi 1', '', '', ''],                                   // rombel C11 sudah ada jadwal jam itu
      ['4', 'C11', 'IPA', 'Budi', 'Selasa', 'Sesi 1', '', '', ''],                                                 // mapel tak dikenal
      ['5', 'C12', 'MTK - Matematika', 'Sari', 'Senin', 'Sesi 2 (16:00–17:00)', '', '', ''],                      // bentrok jadwal lama rombel C12
      ['6', 'C11', 'BIND - Bahasa Indonesia', '', 'jumat', 'Sesi 2', '2026-11-20', '', ''],                         // tutor bawaan kelas (Sari)
      ['', '', '', '', '', '', '', '', '']];
    const r = g.jimRencana_(baris, d, ada, '2026-11-13');
    sama([r.item.length, r.galat.length, r.kosong], [3, 3, 1]);
    sama([r.item[0].sampai, r.item[0].unit, r.item[0].idTutor, r.item[1].dari, r.item[2].hari, r.item[2].idTutor], ['2026-12-31', 'U1', 'T1', '2026-11-16', 'Jumat', 'T2']);
    sama(r.galat.map((x) => x.baris), [6, 7, 8]);
    sama(/rombel sudah ada jadwal/.test(r.galat[0].alasan) && /tidak dikenal/.test(r.galat[1].alasan) && /bentrok/.test(r.galat[2].alasan), true);
    sama(g.jimTgl_('45976'), '2025-11-15', 'nomor seri Excel');
    sama([g.izFitur_('waStafPemetaanTemplat'), g.izFitur_('waStafPemetaanImporTerapkan')], ['jadwal', 'jadwal']);
  } finally { g.ubPetaUnit_ = simpan; }
});

// 41. pengaman catat ganda pembayaran gateway (v1.70.6)
tes('gateway: invoice yang sudah ada di Arus Keuangan tidak dicatat ulang', () => {
  const simpan = { keuTrxTab_: g.keuTrxTab_, gwCari_: g.gwCari_, gwUbah_: g.gwUbah_, gwCatatTagihan_: g.gwCatatTagihan_, rfWaktu_: g.rfWaktu_ };
  try {
    const v = [['ID TRANSAKSI', 'URAIAN', 'STATUS'], ['TRX-1', 'Pembayaran X (DOKU VA, invoice TAG-1)', 'Disetujui'], ['A2', 'Biaya admin (invoice TAG-1)', 'Disetujui'],
      ['TRX-9', 'Pembayaran Y (invoice TAG-2)', 'Dibatalkan']];
    g.keuTrxTab_ = () => ({ v, h: { 'ID TRANSAKSI': 0, URAIAN: 1, STATUS: 2 } });
    sama([g.gwTrxAda_('TAG-1'), g.gwTrxAda_('TAG-2'), g.gwTrxAda_('TAG-3')], ['TRX-1,A2', '', '']);
    const ubah = [];
    let dicatat = 0;
    g.gwCari_ = () => ({ INVOICE: 'TAG-1', STATUS: 'Menunggu', JENIS: 'Tagihan', _baris: 2 });
    g.gwUbah_ = (b, o) => ubah.push(o);
    g.gwCatatTagihan_ = () => { dicatat++; return 'BARU'; };
    g.rfWaktu_ = () => '2026-11-13 10:00';
    const h = g.gwSelesai_({ INVOICE: 'TAG-1' }, 24000, 'VIRTUAL_ACCOUNT_BRI');
    sama([h.status, h.idTransaksi, dicatat, ubah[0].STATUS], ['Lunas', 'TRX-1,A2', 0, 'Lunas']);
  } finally { Object.keys(simpan).forEach((k) => { g[k] = simpan[k]; }); }
});

// 42. kop kwitansi dari PENGATURAN (v1.71.0)
tes('kwitansi: kop dibaca dari PENGATURAN, kota dari alamat', () => {
  const simpan = g.simTab_;
  try {
    const buat = (h, r) => ({ getLastRow: () => 2, getLastColumn: () => h.length, getRange: () => ({ getDisplayValues: () => [h, r] }) });
    g.simTab_ = () => buat(['NAMA LEMBAGA', 'ALAMAT', 'NPSN', 'NAMA YAYASAN', 'KOP KWITANSI'],
      ['PKBM Tunas Harapan', 'Jl. Living Raya No 63, Talun, Kab. Cirebon 45171', 'P1', 'YAYASAN SEKAR ARUM', 'Ijin Ops. 1\nAkta 2 | eMail : a@b.c']);
    const k = g.kwKop_();
    sama([k.yayasan, k.nama, k.baris, k.kota, k.logo], ['YAYASAN SEKAR ARUM', 'PKBM Tunas Harapan', ['Ijin Ops. 1', 'Akta 2', 'eMail : a@b.c'], 'Cirebon', '']);
    g.simTab_ = () => buat(['NAMA LEMBAGA', 'ALAMAT', 'NPSN'], ['PKBM X', 'Jl. A, Kota Bandung', 'P2']);
    const k2 = g.kwKop_();
    sama([k2.yayasan, k2.baris, k2.kota], ['', ['Jl. A, Kota Bandung', 'NPSN P2'], 'Bandung']);
  } finally { g.simTab_ = simpan; }
});

// 43. slip honor (v1.72.0)
tes('slip honor: rincian beku dibaca dari rekap, Bendahara dipilih, keperluan & status bayar wajib', () => {
  const r = g.shRincian_({ tarif: 'Bulanan Rp250.000, potong Rp31.250 x 2', catatan: 'Wajib 8 pertemuan, tidak hadir 2 (2026-10-03, 2026-10-10). Jadwal bayar 2026-11-05', jumlah: 6 });
  sama(r, [{ label: 'Honor bulanan', nilai: 250000 }, { label: 'Pertemuan wajib / hadir', teks: '8 / 6 pertemuan' },
    { label: 'Potongan tidak hadir (2 × Rp31.250): 2026-10-03, 2026-10-10', nilai: -62500 }]);
  sama(g.shRincian_({ tarif: '62500', catatan: 'Satuan per sesi', jumlah: 4 }), [{ label: 'Kehadiran', teks: '4 × Rp62.500' }]);
  const nama = ['bacaPengguna_', 'stafDariToken_', 'absBaca_', 'absPetaTutor_', 'absTutorSaya_'];
  const simpan = {};
  nama.forEach((k) => { simpan[k] = g[k]; });
  try {
    g.bacaPengguna_ = () => [{ nama: 'Bendahara', peran: 'Bendahara', status: 'Aktif' }, { nama: 'Dewi Lestari', peran: 'Bendahara', status: 'Aktif' },
      { nama: 'Rina Sari', peran: 'Bendahara', status: 'Aktif' }, { nama: 'Budi', peran: 'Bendahara', status: 'Nonaktif' }];
    sama([g.shBendahara_(['rina sari']), g.shBendahara_(['admin'])], ['Rina Sari', 'Dewi Lestari']);
    g.stafDariToken_ = () => ({ nama: 'Andi Tutor', peran: 'Tutor' });
    g.absTutorSaya_ = () => ({ id: 'T1' });
    g.absPetaTutor_ = () => ({ T1: { nama: 'Andi Tutor' }, T2: { nama: 'Lain' } });
    const hdr = ['ID REKAP', 'BULAN', 'TUTOR', 'JUMLAH HADIR', 'HONOR PER HADIR', 'TOTAL HONOR', 'STATUS', 'CATATAN'];
    const v = [hdr, ['R1', '2026-10', 'T1', 6, '', 187500, 'Disetujui', ''], ['R2', '2026-10', 'T2', 6, '', 187500, 'Dibayar', '']];
    g.absBaca_ = () => ({ v, h: Object.fromEntries(hdr.map((x, i) => [x, i])) });
    let galat = '';
    try { g.waStafHonorSlip('T', ['R1'], 'ok'); } catch (e) { galat = e.message; }
    sama(/keperluan/i.test(galat), true);
    galat = '';
    try { g.waStafHonorSlip('T', ['R2'], 'Pengajuan pinjaman'); } catch (e) { galat = e.message; }
    sama(galat, 'Slip ini tidak tersedia untuk Anda.');
    galat = '';
    try { g.waStafHonorSlip('T', ['R1'], 'Pengajuan pinjaman'); } catch (e) { galat = e.message; }
    sama(/belum dibayar/.test(galat), true);
  } finally { nama.forEach((k) => { g[k] = simpan[k]; }); }
});

// 44. penugasan tutor per unit + tugas tambahan (v1.73.0)
tes('penugasan: impor per unit, kunci unit tutor, tutor online hanya menilai, mode Tutor tugas tambahan', () => {
  const d = { pasang: [{ idRombel: 'R1', namaRombel: 'XII A', kodeMapel: 'MTK', namaMapel: 'Matematika' }],
    unit: [{ id: 'U1', nama: 'Sampiran' }, { id: 'U3', nama: 'Losari' }],
    peta: { 'R1|MTK': { semua: 'T1', unit: {}, ada: true } },
    tutor: [{ id: 'T1', nama: 'Ikman', label: 'Ikman' }, { id: 'T2', nama: 'Patimah', label: 'Patimah' }] };
  const b = [[], [], [], [], [], [], [1, 'XII A [R1]', 'MTK - Matematika', 'Semua unit', 'Ikman'], [2, 'XII A [R1]', 'MTK - Matematika', 'Losari [U3]', 'Patimah'],
    [3, 'XII A [R1]', 'MTK - Matematika', 'Sampiran [U1]', ''], [4, 'XII A [R1]', 'MTK - Matematika', 'Cirebon [U9]', 'Ikman']];
  const r = g.pgoRencana_(b, d);
  sama([r.sama, r.item.map((x) => x.unit + ':' + x.idTutor), r.galat.map((x) => x.baris)], [2, ['U3:T2'], [10]]);
  const sv = ['pgoPeta_', 'ubUnit_', 'pgoMapelTatapMuka_'];
  const simpan = {};
  sv.forEach((k) => { simpan[k] = g[k]; });
  try {
    g.pgoPeta_ = () => ({ 'R1|MTK': { semua: 'T1', unit: { U3: 'T2' }, ada: true } });
    g.ubUnit_ = () => [{ id: 'U1', aktif: true }, { id: 'U2', aktif: true }, { id: 'U3', aktif: true }];
    sama([g.pgoKunciTutor_('R1|MTK', 'T1'), g.pgoKunciTutor_('R1|MTK', 'T2'), g.pgoKunciTutor_('R1|MTK', 'T9'), g.pgoTutorUnit_('R1|MTK', 'U3'), g.pgoTutorUnit_('R1|MTK', 'U1')],
      ['U1,U2', 'U3', null, 'T2', 'T1']);
    sama(g.pgoSemuaTutor_('R1|MTK'), ['T1', 'T2']);
    const tutor = { id: 'P1', peran: 'Tutor' }, ks = { id: 'P2', peran: 'Kepala Sekolah' };
    g.API_FN_SAAT_INI_ = 'waStafMateriSimpan';
    const tolak = [g.pgoCekTutorOnline_(tutor) !== '', g.pgoCekTutorOnline_(ks)];
    g.API_FN_SAAT_INI_ = 'waStafDiskusiSimpanNilai';
    tolak.push(g.pgoCekTutorOnline_(tutor));
    g.API_FN_SAAT_INI_ = 'waStafMateri';
    tolak.push(g.pgoCekTutorOnline_(tutor));
    sama(tolak, [true, '', '', '']);
    g.pgoMapelTatapMuka_ = () => ({ M1: true });
    sama([g.pgoBolehLihat_(tutor, 'M1'), g.pgoBolehLihat_(tutor, 'M2')], [true, false]);
    g.API_FN_SAAT_INI_ = 'waStafSoalSimpan';
    sama(g.pgoBolehLihat_(tutor, 'M1'), false);
  } finally { sv.forEach((k) => { g[k] = simpan[k]; }); g.API_FN_SAAT_INI_ = ''; }
  // tugas tambahan: mode Tutor hanya bila sesi memilihnya
  const sT = g.tgPeta_, sC = g.CacheService;
  try {
    g.tgPeta_ = () => ({ KU1: true });
    const mode = {};
    g.CacheService = { getScriptCache: () => ({ get: (k) => mode[k] || null, put: (k, v) => { mode[k] = v; }, remove: (k) => { delete mode[k]; } }) };
    const ku = { id: 'KU1', peran: 'Koordinator Unit', peranKustom: '' };
    const a = g.tgTerapkanMode_(ku, 'TOK');
    mode.mode_TOK = 'Tutor';
    const b2 = g.tgTerapkanMode_(ku, 'TOK');
    const c = g.tgTerapkanMode_({ id: 'KU2', peran: 'Koordinator Unit' }, 'TOK');
    sama([a.peran, b2.peran, b2.peranUtama, ku.peran, c.peran], ['Koordinator Unit', 'Tutor', 'Koordinator Unit', 'Koordinator Unit', 'Koordinator Unit']);
  } finally { g.tgPeta_ = sT; g.CacheService = sC; }
});

// 45. laporan pemetaan siswa (v1.74.0)
tes('laporan pemetaan: rekap unit × rombel × layanan, siswa tanpa label ke unit utama, KU hanya unitnya', () => {
  const sv = ['stafDariToken_', 'ubUnitSaya_', 'ubPetaSiswa_', 'ubUtama_', 'bacaPengguna_', 'keuWbSemua_', 'kwKop_', 'catat_', 'absWaktu_'];
  const simpan = {};
  sv.forEach((k) => { simpan[k] = g[k]; });
  try {
    const unit = [{ id: 'U1', nama: 'Sampiran', utama: true, koordinator: [] }, { id: 'U3', nama: 'Losari', utama: false, koordinator: ['K1'] }];
    let peran = 'Admin';
    g.stafDariToken_ = () => ({ id: 'K1', nama: 'X', peran });
    g.ubUnitSaya_ = (p) => (p.peran === 'Admin' ? unit : unit.filter((u) => u.koordinator.includes(p.id)));
    g.ubPetaSiswa_ = () => ({ W1: { unit: 'U1', layanan: 'Reguler' }, W2: { unit: 'U3', layanan: 'Flexi' }, W4: { unit: 'U3', layanan: '' } });
    g.ubUtama_ = () => 'U1';
    g.bacaPengguna_ = () => [{ id: 'K1', nama: 'Bu Koor', peran: 'Tutor', status: 'Aktif' }];   // peran sudah bukan KU: tetap tampil nama
    g.keuWbSemua_ = () => [{ id: 'W1', nama: 'Ani', idRombel: 'R1', namaRombel: 'XII', aktif: true }, { id: 'W2', nama: 'Budi', idRombel: 'R1', namaRombel: 'XII', aktif: true },
      { id: 'W3', nama: 'Cici', idRombel: 'R2', namaRombel: 'IX', aktif: true }, { id: 'W4', nama: 'Dodi', idRombel: 'R1', namaRombel: 'XII', aktif: true },
      { id: 'W5', nama: 'Eka', idRombel: 'R1', namaRombel: 'XII', aktif: false }];
    g.kwKop_ = () => ({}); g.catat_ = () => {}; g.absWaktu_ = () => 'W';
    const a = g.waStafLaporanPemetaanSiswa('T');
    sama(a.unit.map((u) => [u.nama, u.total, u.reguler, u.flexi, u.tanpaLayanan, u.ikutUtama, u.rombel.map((r) => r.nama + ':' + r.total).join(',')]),
      [['Sampiran', 2, 1, 0, 1, 1, 'IX:1,XII:1'], ['Losari', 2, 0, 1, 1, 0, 'XII:2']]);
    sama([a.total.total, a.unit[1].koordinator], [4, ['Bu Koor']]);
    peran = 'Koordinator Unit';
    const b = g.waStafLaporanPemetaanSiswa('T');
    sama([b.unit.map((u) => u.nama), b.total.total, b.semua], [['Losari'], 2, false]);
  } finally { sv.forEach((k) => { g[k] = simpan[k]; }); }
});

// 46. log aktivitas per nama + calon siswa -> siswa (v1.74.1)
tes('log aktivitas: daftar orang per nama, kunci lama dikenali, calon siswa aktif jadi siswa (v1.171.0: dari Supabase)', () => {
  const sv = ['wajibAdmin_', 'lgRpc_', 'aktRapikanCalonSekali_'];
  const simpan = {};
  sv.forEach((k) => { simpan[k] = g[k]; });
  try {
    const data = [
      ['2026-11-01 08:00:00', 'Calon siswa', '', 'ISMAWATI', 'Daftar', '', 'OK'],
      ['2026-11-01 08:05:00', 'Siswa', 'R1', 'Ismawati ', 'Masuk', '', 'OK'],
      ['2026-11-01 08:06:00', 'Siswa', 'R1', 'ISMAWATI', 'Absensi', '', 'OK'],
      ['2026-11-01 09:00:00', 'Staf', '', 'Administrator', 'Masuk', 'kode salah', 'GAGAL'],
      ['2026-11-01 09:01:00', 'Admin', '', 'Administrator', 'Masuk', '', 'OK'],
      ['2026-11-01 10:00:00', 'Calon siswa', '', 'Budi', 'Daftar - OTP salah', '', 'GAGAL'],
    ];
    const nn = (x) => String(x).toLowerCase().replace(/\s+/g, ' ').trim();
    const panggil = [];
    // tiruan RPC lg_* (pengelompokan di SQL)
    g.lgRpc_ = (fn, isi) => {
      panggil.push(fn);
      const baru = data.slice().reverse();
      if (fn === 'lg_aktivitas_cari') return baru.filter((r) => !isi.p.nama_norm || nn(r[3]) === isi.p.nama_norm).slice(0, isi.p.batas);
      if (fn === 'lg_aktivitas_orang') {
        const o = {};
        baru.forEach((r) => { const k = nn(r[3]); const x = o[k] || (o[k] = { kunci: 'N|' + k, nama: r[3].trim(), jumlah: 0, terakhir: r[0], peranHit: {} });
          x.jumlah++; x.peranHit[r[1]] = (x.peranHit[r[1]] || 0) + 1; });
        return Object.values(o);
      }
      if (fn === 'lg_aktivitas_peran_ubah') { let n = 0; data.forEach((r) => { if (r[1] === isi.p_dari && isi.p_nama_norm.includes(nn(r[3]))) { r[1] = isi.p_ke; n++; } }); return n; }
      throw new Error(fn);
    };
    g.wajibAdmin_ = () => ({}); g.aktRapikanCalonSekali_ = () => 0;
    const a = g.waAdminLog('T', '');
    sama(a.orang.map((o) => [o.nama, o.peran, o.jumlah]), [['Administrator', 'Admin · Staf', 2], ['Budi', 'Calon siswa', 1], ['ISMAWATI', 'Siswa · Calon siswa', 3]]);
    sama(g.waAdminLog('T', 'N|ismawati').riwayat.length, 3);
    sama(g.waAdminLog('T', 'Siswa|ismawati').riwayat.length, 3, 'kunci lama (APK lama) tetap jalan');
    const n = g.aktCalonJadiSiswa_({ ismawati: true });
    sama([n, data[0][1], data[5][1]], [1, 'Siswa', 'Calon siswa']);
  } finally { sv.forEach((k) => { g[k] = simpan[k]; }); }
});

tes('v1.171.0 log: catat_ & galat ditampung lalu dikirim sekali; gagal kirim -> tab lama', () => {
  const sv = ['bljRpc0_', 'pastikanSheetAktivitas_', 'pmlSheet_', '__API_FN', 'absWaktu_', 'catat_', 'rlsCatatGalat_'], simpan = {};
  sv.forEach((k) => { simpan[k] = g[k]; });
  try {
    g.catat_ = CATAT_ASLI; g.rlsCatatGalat_ = () => {};
    const kirim = [], tab = [];
    let kode = 200;
    g.bljRpc0_ = (fn, isi) => { kirim.push([fn, isi.p.a.length, isi.p.g.length]); return { kode }; };
    g.pastikanSheetAktivitas_ = () => ({ appendRow: (r) => tab.push(['a', r[3]]) });
    g.pmlSheet_ = () => ({ appendRow: (r) => tab.push(['g', r[2]]) });
    g.absWaktu_ = () => '2026-12-22 10:00:00';
    g.LG_BUF_ = { a: [], g: [] };
    g.__API_FN = 'waStafX';
    g.catat_('Admin', '', 'Bu A', 'Simpan', 'x', 'OK');
    g.catat_('Admin', '', 'Bu A', 'Simpan', 'y', 'OK');
    g.pmlCatatGalat_('server', 'waStafX', 'galat', '', '', '');
    sama(kirim.length, 0, 'di dalam permintaan: belum dikirim');
    g.lgKirim_();
    sama(kirim, [['lg_tulis', 2, 1]]);
    kode = 500;
    g.catat_('Admin', '', 'Bu B', 'Simpan', 'z', 'OK');
    g.lgKirim_();
    sama(tab, [['a', "'Bu B"]], 'gagal -> ditulis ke tab lama (awalan teks)');
    g.__API_FN = undefined; kode = 200;
    g.catat_('Sistem', '', 'Pemicu', 'Jalan', '', 'OK');
    sama(kirim.length, 3, 'di luar permintaan: langsung dikirim');
  } finally { sv.forEach((k) => { g[k] = simpan[k]; }); g.LG_BUF_ = { a: [], g: [] }; }
});

// 47. penilaian diskusi mengikuti izin penilaian, bukan izin Mata Pelajaran (v1.74.2)
tes('izin: Tutor dengan Mata Pelajaran "tidak" tetap bisa menilai diskusi; izin penilaian "tidak" memblokir', () => {
  const simpan = g.izData_;
  try {
    const coba = (fn, orang) => { g.__API_FN = fn; g.__IZN_OK = ''; g.__IZN_PROKSI = null; try { g.izPeriksa_(orang); return 'boleh'; } catch (e) { return 'tolak'; } };
    const t = { id: 'U1', nama: 'Pak Tutor', peran: 'Tutor' };
    const fnNilai = ['waStafSesiDiskusi', 'waStafDiskusiJawaban', 'waStafDiskusiNilaiAi', 'waStafDiskusiSimpanNilai', 'waStafCatatanNilai', 'waStafBelumDinilai'];
    sama(fnNilai.map((f) => g.izFitur_(f)), fnNilai.map(() => 'nilai'));
    g.izData_ = () => ({ peran: {}, izin: { Tutor: { mapelSaya: 'tidak' } } });
    sama(fnNilai.map((f) => coba(f, t)), fnNilai.map(() => 'boleh'), 'konten dibatasi, penilaian tetap jalan');
    sama(coba('waStafMateriLengkap', t), 'tolak', 'konten tetap dibatasi');
    g.izData_ = () => ({ peran: {}, izin: { Tutor: { nilai: 'lihat' } } });
    sama([coba('waStafSesiDiskusi', t), coba('waStafDiskusiSimpanNilai', t)], ['boleh', 'tolak'], 'izin penilaian lihat = hanya melihat');
    g.izData_ = () => ({ peran: {}, izin: {} });
    sama(coba('waStafDiskusiSimpanNilai', { id: 'K1', nama: 'Bu KS', peran: 'Kepala Sekolah' }), 'boleh');
    g.__API_FN = '';
  } finally { g.izData_ = simpan; }
});

// 48. saran AI diskusi: siswa unit lain ditandai, AI hanya untuk tanggapan terpilih (v1.75.0)
tes('diskusi: siswa unit lain tidak tampil, saran AI mengikuti pilihan tutor', () => {
  const sv = ['wajibMapel_', 'wajibPengampu_', 'ndPastikanDiskusi_', 'ndDaftarJawaban_', 'bacaRoster_', 'ndBolehNilai_', 'pgoSaringSiswaBm_', 'utuSaring_',
    'aiWajibSiap_', 'hitung_', 'aiPanggil_', 'aiParseJson_', 'aiTeksDariRespons_', 'ndBangunPrompt_', 'kmCatat_', 'aiRingkasPakai_'];
  const simpan = {};
  sv.forEach((k) => { simpan[k] = g[k]; });
  try {
    const r = { p: { id: 'U1', nama: 'Pak Tutor', peran: 'Tutor' }, m: { idMapel: 'M1', idRombel: 'R1', namaMapel: 'PAI' } };
    g.wajibMapel_ = () => r; g.wajibPengampu_ = () => r; g.ndBolehNilai_ = () => true;
    g.ndPastikanDiskusi_ = () => ({ judul: 'Diskusi', pertanyaan: 'Apa itu ilmu kalam?' });
    g.ndDaftarJawaban_ = () => ({ baris: [{ siswa: 'DIAN', jawaban: 'a' }, { siswa: 'Ismawati', jawaban: 'b' }, { siswa: 'Patna', jawaban: 'c' }, { siswa: 'Tono', jawaban: 'd' }] });
    g.bacaRoster_ = () => [{ nama: 'DIAN', k: 'dian' }, { nama: 'Ismawati', k: 'ismawati' }, { nama: 'Patna', k: 'patna' }, { nama: 'Tono', k: 'tono' }];
    g.utuSaring_ = g.pgoSaringSiswaBm_ = () => (n) => n !== 'Ismawati' && n !== 'Patna';   // Ismawati & Patna: unit lain
    const s = g.waStafSesiDiskusi('T', 'M1', 'X1');
    sama(s.jawaban.map((j) => [j.siswa, j.bolehNilai]), [['DIAN', true], ['Tono', true]]);
    sama([s.total, s.belum], [2, []]);
    let dikirim = 0;
    g.aiWajibSiap_ = () => {}; g.hitung_ = () => 1; g.ndBangunPrompt_ = (m, q, butir) => { dikirim = butir.length; return ''; };
    g.aiPanggil_ = () => ({ json: {} }); g.aiTeksDariRespons_ = () => ''; g.kmCatat_ = () => {}; g.aiRingkasPakai_ = () => '';
    g.aiParseJson_ = () => ({ hasil: [{ no: 1, skor: 88, alasan: 'ok' }, { no: 2, skor: 77, alasan: 'ok' }] });
    const semua = g.ndNilaiAiInti_('T', 'M1', 'X1', 0);
    sama([semua.hasil.map((h) => h.siswa), semua.total, dikirim], [['DIAN', 'Tono'], 2, 2], 'tanpa pilihan: semua siswa unitnya');
    const pilih = g.ndNilaiAiInti_('T', 'M1', 'X1', 0, ['tono ', 'Patna']);
    sama([pilih.hasil.map((h) => [h.siswa, h.skor]), pilih.total], [[['Tono', 88]], 1], 'pilihan dibatasi unit; unit lain tetap tidak dinilai');
    g.utuSaring_ = g.pgoSaringSiswaBm_ = () => null;
    sama(g.waStafSesiDiskusi('T', 'M1', 'X1').jawaban.length, 4, 'tanpa batas unit: semua boleh');
  } finally { sv.forEach((k) => { g[k] = simpan[k]; }); }
});

// 48b. penilai AI mengenal pertanyaan Sesi Interaktif; gangguan Supabase tidak menghentikan penilaian (v1.182.0)
tes('diskusi: pertanyaan Sesi Interaktif ikut ke penilai AI, gagal ambil diabaikan', () => {
  const asli = g.bljRpc_;
  try {
    let fn = '';
    g.bljRpc_ = (f, isi) => { fn = f + ':' + isi.p_id_materi; return { kode: 200, data: 'Berapa perbandingannya?' }; };
    sama(g.ndTanyaInteraktif_('X1').includes('Berapa perbandingannya?'), true);
    sama(fn, 'si_tanya_diskusi:X1');
    [{ kode: 0 }, { kode: 404, data: { message: 'x' } }, { kode: 200, data: '' }, { kode: 200, data: null }].forEach((r) => {
      g.bljRpc_ = () => r;
      sama(g.ndTanyaInteraktif_('X1'), '');
    });
  } finally { g.bljRpc_ = asli; }
});

// 48c. Sesi Interaktif: prompt, jawaban Gemini (rapi, dari chat, terpotong, berantakan) menjadi bentuk isi aplikasi (v1.183.0)
tes('sesi interaktif: jawaban Gemini dibersihkan, izin dan prompt', () => {
  const contoh = JSON.parse(fs.readFileSync(path.join(__dirname, '..', 'assets', 'sesi', 'contoh.json'), 'utf8')).map((x) => x.isi);
  contoh.forEach((c) => {   // contoh siap pakai harus lolos utuh lewat pembersih
    const h = g.siUrai_('Tentu, ini hasilnya:\n```json\n' + JSON.stringify(c, null, 1) + '\n```\nSemoga membantu {ya}.').isi;
    sama([h.masalah, h.tebak, h.simpul, h.diskusi], [c.masalah, c.tebak, c.simpul, c.diskusi]);
    sama([h.jelajah.jenis, h.coba.jenis], [c.jelajah.jenis, c.coba.jenis]);
    sama(h.putus.pilihan.map((p) => [p.teks, p.akibat, p.hasil]), c.putus.pilihan.map((p) => [p.teks, p.akibat, p.hasil]));
    if (c.coba.benda) sama(h.coba.benda, c.coba.benda);
    if (c.coba.urutan) sama(h.coba.urutan, c.coba.urutan);
    if (c.coba.pesanan) sama([h.coba.pesanan, h.takaran.acuanB, h.takaran.maksB], [c.coba.pesanan, 6, 24]);
    if (c.jelajah.titik) sama(new Set(h.jelajah.titik.map((t) => t.id)).size, c.jelajah.titik.length);
  });
  const kotor = g.siSusun_({ sesi: { masalah: { judul: '**Air keruh**', isi: 'Satu.\n\nDua.' }, coba: { jenis: 'Kelompok', kelompok: ['Padat', 'Cair'], benda: [{ nama: 'Es', kelompok: 'padat', alasan: 'x' }, null] },
    putus: { pilihan: [{ teks: 'A', akibat: 'B', hasil: 'BENAR' }] }, diskusi: 'Apa?', periksa: ['Tahun 1500'], tutor: 'T', jahat: 1 } });
  sama([kotor.isi.masalah, kotor.isi.coba.benda, kotor.isi.putus.pilihan[0].hasil, kotor.isi.diskusi.tanya, kotor.isi.jahat, kotor.isi.tutor],
    [{ judul: 'Air keruh', isi: ['Satu.', 'Dua.'] }, [{ nama: 'Es', kelompok: 'Padat', alasan: 'x', petunjuk: '' }], 'belum', 'Apa?', undefined, 'T\nPerlu diperiksa: Tahun 1500']);
  sama(['masalah', 'tebak', 'jelajah', 'coba', 'putus', 'simpul', 'diskusi'].every((k) => typeof kotor.isi[k] === 'object'), true, 'ketujuh bagian selalu ada');
  const penuh = JSON.stringify(contoh[2]);
  const potong = g.siUrai_(penuh.slice(0, penuh.indexOf('"simpul"') + 30));
  sama([potong.terpotong, potong.isi.masalah.judul, potong.isi.simpul.rangkuman], [true, contoh[2].masalah.judul, []]);
  ['', 'halo', '{"a":1}', '[1,2]'].forEach((t) => { let e = ''; try { g.siUrai_(t); } catch (x) { e = x.message; } sama(e.includes('tidak berisi sesi'), true, t); });

  const sv = ['wajibMapel_', 'ndAdalahPengampu_'], simpan = {};
  sv.forEach((k) => { simpan[k] = g[k]; });
  try {
    let peran = 'Tutor', ampu = false;
    g.wajibMapel_ = () => ({ p: { id: 'U', peran }, m: { namaMapel: 'IPA', namaRombel: 'B7' } }); g.ndAdalahPengampu_ = () => ampu;
    const boleh = () => { try { g.siWajibPenyusun_('T', 'M'); return true; } catch (e) { return false; } };
    sama(boleh(), false); ampu = true; sama(boleh(), true);
    peran = 'Dinas Pendidikan'; sama(boleh(), false);
    ampu = false; peran = 'Koordinator Kurikulum'; sama(boleh(), true);
  } finally { sv.forEach((k) => { g[k] = simpan[k]; }); }
  const p = g.siPrompt_({ namaMapel: 'IPA', namaRombel: 'B7' }, { judul: 'Zat', konten: 'ISI BACAAN' }, 'contoh pasar', true);
  sama([/Fase D, kelas 7/.test(p), p.includes('ISI BACAAN'), p.includes('contoh pasar'), p.includes('blok kode')], [true, true, true, true]);
});
tes('sesi interaktif: prompt mengikuti mapel, tidak menyarankan warung/takaran, dan tebakan tanpa jawaban benar ditandai', () => {
  const buat = (m) => g.siPrompt_({ namaMapel: m, namaRombel: 'B8' }, { judul: 'J', konten: 'K' }, '', false);
  const nama = ['Bahasa Indonesia', 'Bahasa Inggris', 'Ekonomi', 'Geografi', 'Ilmu Pengetahuan Alam (IPA)', 'Ilmu Pengetahuan Alam dan Sosial (IPAS)', 'Ilmu Pengetahuan Sosial (IPS)', 'Informatika', 'Matematika',
    'Pendidikan Agama Islam dan Budi Pekerti', 'Pendidikan Jasmani Olahraga dan Kesehatan (PJOK)', 'Pendidikan Jasmani, Olahraga, dan Kesehatan', 'Pendidikan Pancasila', 'Sejarah', 'Seni Budaya', 'Sosiologi'];
  const materi = nama.map((m) => (/materi ([^)]+)\)/.exec(g.siMapel_(m).contoh) || [])[1]);
  sama(materi, ['tanda baca', 'menawarkan bantuan', 'APBN', 'hujan orografis', 'kalor', 'wujud zat', 'interaksi antarwilayah', 'keamanan data', 'keliling dan luas', 'jujur', 'pemanasan', 'pemanasan', 'musyawarah', 'Proklamasi', 'warna', 'perubahan sosial']);
  nama.forEach((m) => { const p = buat(m); sama([p.includes('KHUSUS MAPEL ' + m), p.includes(g.siMapel_(m).cerita), /undefined|Bu Rini|sawah, bengkel/.test(p)], [true, true, false], m); });
  sama([g.siMapel_('Bahasa Sunda').contoh, /undefined/.test(buat('Bahasa Sunda'))], ['', false], 'mapel lain tetap jalan');
  const h = (benar) => g.siSusun_({ tebak: { tanya: 'a', pilihan: ['Es mencair.', 'Bocor'], benar, jawab: 'x' } });
  sama([h('es mencair').periksa, h('').periksa, h('Embun').periksa.length, /tidak ada di pilihannya/.test(h('Embun').isi.tutor), 'benar' in h('Embun').isi.tebak], [[], [], 1, true, false]);
});

// 49. sinkron SIM tidak menimpa peran & status dari aplikasi (v1.75.1)
tes('sinkron SIM: peran & status di tab Pengguna tidak ditimpa, peran kosong diisi, tutor aktif di Data Induk diaktifkan', () => {
  const sv = ['getSheet', 'izPeranKustom_'];
  const simpan = {};
  sv.forEach((k) => { simpan[k] = g[k]; });
  try {
    const data = [
      ['ID', 'NAMA', 'PERAN', 'KODE', 'EMAIL', 'STATUS', 'DIBUAT'],
      ['U1', 'Eva Farihah', 'Bendahara', 'K1', 'eva@x.id', 'Aktif', ''],
      ['U2', 'Pak Lama', 'Tutor', 'K2', 'lama@x.id', 'Nonaktif', ''],
      ['U3', 'Bu Admin Off', 'Admin', 'K3', 'off@x.id', 'Nonaktif', ''],
      ['U4', 'Tanpa Peran', '', 'K4', '', '', ''],
      ['U5', 'Wali', 'Wali Kelas', 'K5', 'wali@x.id', 'Aktif', ''],
    ];
    const sh = {
      getDataRange: () => ({ getValues: () => data.map((r) => r.slice()) }),
      getRange: (r, c) => ({ setValue: (v) => { data[r - 1][c - 1] = v; } }),
      appendRow: (row) => data.push(row),
    };
    g.getSheet = () => sh;
    g.izPeranKustom_ = (n) => (n === 'Wali Kelas' ? { nama: 'Wali Kelas', dasar: 'Tutor' } : null);
    const a = g.ssoSelaraskan_('eva@x.id', { nama: 'Eva', peran: 'Admin' });
    sama([a.peran, a.status, data[1][2]], ['Bendahara', 'Aktif', 'Bendahara'], 'peran Admin dari SIM tidak menimpa Bendahara');
    const b = g.ssoSelaraskan_('lama@x.id', { nama: 'Pak Lama', peran: 'Tutor' });
    sama([b.status, data[2][5]], ['Aktif', 'Aktif'], 'tutor aktif di Data Induk diaktifkan kembali');
    const c = g.ssoSelaraskan_('off@x.id', { nama: 'Bu Admin Off', peran: 'Admin' });
    sama([c.status, data[3][5]], ['Nonaktif', 'Nonaktif'], 'akun dinonaktifkan Admin tetap nonaktif');
    const d = g.ssoSelaraskan_('baru@x.id', { nama: 'Tanpa Peran', peran: 'Kepala Sekolah' });
    sama([d.id, data[4][2], data[4][4], data[4][5]], ['U4', 'Kepala Sekolah', 'baru@x.id', 'Aktif'], 'peran kosong diisi dari SIM');
    const e = g.ssoSelaraskan_('wali@x.id', { nama: 'Wali', peran: 'Tutor' });
    sama([e.peran, data[5][2]], ['Wali Kelas', 'Wali Kelas'], 'peran kustom tidak dikembalikan ke Tutor');
  } finally { sv.forEach((k) => { g[k] = simpan[k]; }); }
});

// 50. jadwal selang-seling minggu ke-1 & 3 / 2 & 4 (v1.76.0)
tes('jadwal minggu ke: berlaku per minggu dalam bulan, minggu ke-5 ikut 1 & 3, 1,3 vs 2,4 tidak bentrok, impor Excel', () => {
  const sv = ['jadKelasAktif_', 'agLiburPm_', 'ubPetaUnit_'];
  const simpan = {};
  sv.forEach((k) => { simpan[k] = g[k]; });
  try {
    sama([g.jadMingguSah_('1,3'), g.jadMingguSah_('2 & 4'), g.jadMingguSah_(13), g.jadMingguSah_('Setiap minggu'), g.jadMingguSah_('1,2,3,4'), g.jadMingguSah_('3,1')],
      ['1,3', '2,4', '1,3', '', '', '1,3']);
    g.jadKelasAktif_ = () => ({ 'R1|INF': true, 'R2|BING': true });
    g.agLiburPm_ = () => false;
    const a = { aktif: true, idRombel: 'R1', kodeMapel: 'INF', hari: 'Senin', minggu: '1,3', dari: '', sampai: '' };
    const b = { aktif: true, idRombel: 'R2', kodeMapel: 'BING', hari: 'Senin', minggu: '2,4', dari: '', sampai: '' };
    // Senin di Juni 2026: 1, 8, 15, 22, 29
    const tgl = ['2026-06-01', '2026-06-08', '2026-06-15', '2026-06-22', '2026-06-29'];
    sama(tgl.map((t) => [g.jadBerlaku_(a, t), g.jadBerlaku_(b, t)]), [[true, false], [false, true], [true, false], [false, true], [true, false]]);
    sama(g.jadBerlaku_(Object.assign({}, a, { minggu: '' }), '2026-06-08'), true, 'kosong = setiap minggu');
    const ada = [{ id: 'X', aktif: true, idRombel: 'R1', kodeMapel: 'INF', idTutor: 'EKA', hari: 'Senin', mulai: '13:00', selesai: '14:30', dari: '', sampai: '', unit: '', minggu: '1,3' }];
    const baru = { idRombel: 'R2', kodeMapel: 'BING', idTutor: 'EKA', hari: 'Senin', mulai: '13:00', selesai: '14:30', dari: '', sampai: '', unit: '', minggu: '2,4' };
    sama(g.jadBentrok_(ada, baru, ''), [], 'Bu Eka minggu 1,3 & 2,4 di sesi yang sama tidak bentrok');
    sama(g.jadBentrok_(ada, Object.assign({}, baru, { minggu: '' })).length, 1, 'setiap minggu vs 1,3 bentrok');
    sama(g.jadBentrok_(ada, Object.assign({}, baru, { minggu: '3' })).length, 1, '1,3 vs 3 bentrok');
    g.ubPetaUnit_ = () => ({});
    const d = {
      kelas: [{ idRombel: 'R1', kodeMapel: 'INF', namaRombel: 'B9', namaMapel: 'Informatika', program: 'PKT-B', idTutor: 'EKA' },
        { idRombel: 'R1', kodeMapel: 'BING', namaRombel: 'B9', namaMapel: 'Bahasa Inggris', program: 'PKT-B', idTutor: 'EKA' }],
      rombel: [{ id: 'R1', nama: 'B9' }],
      mapel: [{ kode: 'INF', nama: 'Informatika', label: 'INF - Informatika' }, { kode: 'BING', nama: 'Bahasa Inggris', label: 'BING - Bahasa Inggris' }],
      tutor: [{ id: 'EKA', nama: 'Eka', label: 'Eka' }],
      slot: [{ id: 'S1', nama: 'Sesi 1', mulai: '13:00', selesai: '14:30', label: 'Sesi 1 (13:00–14:30)' }],
      unit: []
    };
    const baris = [['NO', 'ROMBEL', 'MAPEL', 'TUTOR', 'HARI', 'SESI', 'TANGGAL MULAI', 'TANGGAL SELESAI', 'UNIT', 'MINGGU KE'],
      ['1', 'B9', 'INF - Informatika', 'Eka', 'Senin', 'Sesi 1', '', '', '', '1,3'],
      ['2', 'B9', 'BING - Bahasa Inggris', 'Eka', 'Senin', 'Sesi 1', '', '', '', '2,4'],
      ['3', 'B9', 'BING - Bahasa Inggris', 'Eka', 'Senin', 'Sesi 1', '', '', '', 'Setiap minggu'],   // bentrok dengan keduanya
      ['4', 'B9', 'INF - Informatika', 'Eka', 'Selasa', 'Sesi 1', '', '', '', '5']];                 // minggu tidak sah
    const r = g.jimRencana_(baris, d, [], '2026-11-13');
    sama([r.item.map((x) => x.minggu), r.galat.map((x) => x.baris)], [['1,3', '2,4'], [4, 5]]);
    sama([/bentrok/.test(r.galat[0].alasan), /tidak sah/.test(r.galat[1].alasan)], [true, true]);
  } finally { sv.forEach((k) => { g[k] = simpan[k]; }); }
});

// 51. notifikasi kelayakan ujian sesuai konteks + peran perangkat mengikuti akun sekarang (v1.76.1)
tes('notif kelayakan: Admin & KS semua, Bendahara hanya keuangan, akademik ke koordinator unit & pengampu (per akun); peran perangkat = peran akun sekarang', () => {
  const sv = ['npAturan_', 'npIzinFitur_', 'penggunaCache_'];
  const simpan = {};
  sv.forEach((k) => { simpan[k] = g[k]; });
  try {
    // aturan diubah admin: Bendahara ikut dicentang di akademik (harus tetap ditolak)
    g.npAturan_ = () => ({ kl_aju_akademik: ['Koordinator Kurikulum', 'Bendahara'], kl_aju_keuangan: ['Bendahara'], kl_ks: ['Kepala Sekolah'], kl_janji: ['Bendahara'] });
    g.npIzinFitur_ = () => ({ boleh: true, tambahan: false });
    const at = g.npAturan_(), ctx = {};
    const ev = (jenis) => ({ jenis, siswa: [], tutor: [], staf: [] });
    const terima = (peran) => ['kl_aju_akademik', 'kl_aju_keuangan', 'kl_ks', 'kl_janji'].filter((j) => g.npCocok_(ev(j), { jenis: 'staf', id: 'X', peran }, at, ctx));
    sama(terima('Admin'), ['kl_aju_akademik', 'kl_aju_keuangan', 'kl_ks', 'kl_janji']);
    sama(terima('Kepala Sekolah'), ['kl_aju_akademik', 'kl_aju_keuangan', 'kl_ks', 'kl_janji']);
    sama(terima('Bendahara'), ['kl_aju_keuangan', 'kl_janji']);
    sama(terima('Koordinator Kurikulum'), [], 'v1.94.0: kurikulum tidak lagi menerima');
    sama(g.npCocok_({ jenis: 'kl_aju_akademik', siswa: [], tutor: [], staf: ['K7'] }, { jenis: 'staf', id: 'K7', peran: 'Koordinator Unit' }, at, ctx), true, 'koordinator unit / pengampu yang dituju menerima');
    sama(terima('Front Office'), []);
    g.penggunaCache_ = () => [{ id: 'U1', nama: 'Eva', peran: 'Bendahara', peranKustom: '', status: 'Aktif' }, { id: 'U2', nama: 'Off', peran: 'Admin', status: 'Nonaktif' }];
    sama(g.bcPeranKini_({ jenis: 'staf', id: 'U1', nama: 'Eva', peran: 'Admin' }).peran, 'Bendahara', 'perangkat didaftarkan saat Admin');
    sama(g.bcPeranKini_({ jenis: 'staf', id: 'U2', nama: 'Off', peran: 'Admin' }), null, 'akun nonaktif tidak menerima');
    sama(g.bcPeranKini_({ jenis: 'siswa', id: '', nama: 'Ani', rombel: 'R1', peran: '' }).nama, 'Ani');
  } finally { sv.forEach((k) => { g[k] = simpan[k]; }); }
});

// 52. templat jadwal: rombel menyeluruh "Seluruh Paket A/B/C" (v1.76.2)
tes('impor jadwal: Seluruh Paket B dipecah ke semua rombel B yang punya mapel itu, kelas gabungan, bentrok per rombel', () => {
  const simpan = g.ubPetaUnit_;
  try {
    g.ubPetaUnit_ = () => ({});
    const d = {
      kelas: [{ idRombel: 'R7', kodeMapel: 'INF', namaRombel: 'B7', namaMapel: 'Informatika', program: 'PKT-B', idTutor: '' },
        { idRombel: 'R8', kodeMapel: 'INF', namaRombel: 'B8', namaMapel: 'Informatika', program: 'PKT-B', idTutor: '' },
        { idRombel: 'R9', kodeMapel: 'INF', namaRombel: 'B9', namaMapel: 'Informatika', program: 'PKT-B', idTutor: '' },
        { idRombel: 'R10', kodeMapel: 'INF', namaRombel: 'C10', namaMapel: 'Informatika', program: 'PKT-C', idTutor: '' },
        { idRombel: 'R4', kodeMapel: 'MTK', namaRombel: 'A4', namaMapel: 'Matematika', program: '', idTutor: 'T9' }],
      rombel: [{ id: 'R7', nama: 'B7' }, { id: 'R8', nama: 'B8' }, { id: 'R9', nama: 'B9' }, { id: 'R10', nama: 'C10' }, { id: 'R4', nama: 'A4' }],
      mapel: [{ kode: 'INF', nama: 'Informatika', label: 'INF - Informatika' }, { kode: 'MTK', nama: 'Matematika', label: 'MTK - Matematika' }],
      tutor: [{ id: 'EKA', nama: 'Eka', label: 'Eka' }, { id: 'T9', nama: 'Sari', label: 'Sari' }],
      slot: [{ id: 'S1', nama: 'Sesi 1', mulai: '13:00', selesai: '14:30', label: 'Sesi 1 (13:00–14:30)' }],
      unit: []
    };
    sama([g.jimJenjang_(d.kelas[0]), g.jimJenjang_(d.kelas[4]), g.jimJenjang_({ program: '', namaRombel: 'KELAS C12' })], ['B', 'A', 'C']);
    // B9 sudah ada jadwal rombel di Senin sesi 1 -> hanya B9 yang ditolak
    const ada = [{ id: 'L1', aktif: true, idRombel: 'R9', kodeMapel: 'IPS', idTutor: 'X', hari: 'Senin', mulai: '13:00', selesai: '14:30', dari: '', sampai: '', unit: '', minggu: '' }];
    const baris = [['NO', 'ROMBEL', 'MAPEL', 'TUTOR', 'HARI', 'SESI', 'TANGGAL MULAI', 'TANGGAL SELESAI', 'UNIT', 'MINGGU KE'],
      ['1', 'Seluruh Paket B', 'INF - Informatika', 'Eka', 'Senin', 'Sesi 1', '', '', '', '1,3'],
      ['2', 'Seluruh Paket A', 'INF - Informatika', 'Eka', 'Selasa', 'Sesi 1', '', '', '', ''],     // tidak ada rombel A dengan INF
      ['3', 'Seluruh Paket A', 'MTK - Matematika', '', 'Rabu', 'Sesi 1', '', '', '', '']];          // tutor bawaan kelas
    const r = g.jimRencana_(baris, d, ada, '2026-11-13');
    sama(r.item.map((x) => [x.baris, x.namaRombel, x.idTutor, x.minggu]), [[2, 'B7', 'EKA', '1,3'], [2, 'B8', 'EKA', '1,3'], [4, 'A4', 'T9', '']]);
    sama(r.galat.map((x) => [x.baris, /^B9: bentrok/.test(x.alasan) || /tidak ada rombel Paket A/.test(x.alasan)]), [[2, true], [3, true]]);
  } finally { g.ubPetaUnit_ = simpan; }
});

// 53. kelas hanya dari Data Induk, lepas dari e-learning (v1.77.0)
tes('kelas: hanya ENROLL MAPEL; enrollment & status e-learning diabaikan; kelas tutor dari Pengampu / tutor bawaan / jadwal', () => {
  const sv = ['absKelasSim_', 'pgoSemuaTutor_', 'absPetaTutor_', 'jadBacaPm_', 'bacaEnrollment_', 'nilPetaBm_', 'absKelasBmAktif_'];
  const simpan = {};
  sv.forEach((k) => { simpan[k] = g[k]; });
  try {
    ['*', 'TW', 'TB', 'TZ'].forEach((k) => g.CacheService.getScriptCache().remove('abs_kelas3_' + k));
    const kls = (r, m, t) => ({ idRombel: r, namaRombel: r, program: '', kodeMapel: m, namaMapel: m, idTutor: t || '', namaTutor: '' });
    g.absKelasSim_ = () => [kls('B7', 'IPA'), kls('B7', 'BIND', 'TW'), kls('C12', 'MTK')];
    g.pgoSemuaTutor_ = (key) => (key === 'B7|IPA' ? ['TB'] : []);
    g.absPetaTutor_ = () => ({ TW: { nama: 'Winda' }, TB: { nama: 'Budi' }, TZ: { nama: 'Zaki' } });
    g.jadBacaPm_ = () => ({ data: [{ aktif: true, idTutor: 'TZ', idRombel: 'C12', kodeMapel: 'MTK' }] });
    // jebakan: e-learning punya enrollment & mapel aktif lain -> tidak boleh ikut
    g.bacaEnrollment_ = () => [{ idPengguna: 'U9', idMapel: 'MP-X' }];
    g.nilPetaBm_ = () => ({ kelas: { 'B7|IPA': [{ idMapel: 'MP-IPA', aktif: false }] }, aktif: {}, rombel: {} });
    g.absKelasBmAktif_ = () => [kls('B7', 'INF')];
    sama(g.absKelas_('').map((k) => k.idRombel + '|' + k.kodeMapel), ['B7|BIND', 'B7|IPA', 'C12|MTK'], 'IPA tetap ada walau nonaktif di e-learning; INF e-learning tidak ikut');
    sama(g.absKelas_('TW').map((k) => k.kodeMapel), ['BIND'], 'tutor bawaan ENROLL MAPEL');
    sama(g.absKelas_('TB').map((k) => [k.kodeMapel, k.namaTutor]), [['IPA', 'Budi']], 'Tutor Online dari Pengampu');
    sama(g.absKelas_('TZ').map((k) => [k.kodeMapel, k.tatapMuka === true]), [['MTK', true]], 'tutor tatap muka dari jadwal');
  } finally {
    sv.forEach((k) => { g[k] = simpan[k]; });
    ['*', 'TW', 'TB', 'TZ'].forEach((k) => g.CacheService.getScriptCache().remove('abs_kelas3_' + k));
  }
});

// 54. Data Induk sumber tunggal: e-learning mengikuti satu arah (v1.78.0)
tes('data induk tunggal: status mapel & rombel e-learning ikut Data Induk, mapel baru dibuat, jalur ubah e-learning ditutup', () => {
  const rombelSim = [{ id: 'S7', nama: 'B7', aktif: true }, { id: 'S9', nama: 'B9', aktif: false }];
  const rombelLms = [['ROM-KELASB7', 'Kelas B7', '', 'Aktif'], ['ROM-KELASB9', 'Kelas B9', '', 'Aktif'], ['ROM-X', 'Lain', '', 'Aktif']];
  const kelas = { 'S7|IPA': { idRombel: 'S7', kodeMapel: 'IPA', namaMapel: 'Ilmu Pengetahuan Alam' }, 'S7|INF': { idRombel: 'S7', kodeMapel: 'INF', namaMapel: 'Informatika' } };
  const peta = { kelas: { 'S7|IPA': [{ idMapel: 'MP-B09-KELASB7' }], 'S7|PAK': [{ idMapel: 'MP-PAK-KELASB7' }] } };
  const mapelLms = [['MP-B09-KELASB7', 'ROM-KELASB7', 'IPA', '', 'Nonaktif'], ['MP-PAK-KELASB7', 'ROM-KELASB7', 'Agama Kristen', '', 'Aktif'],
    ['MP-INF-KELASB7', 'ROM-KELASB7', 'Lama', '', 'Nonaktif'], ['MP-LAIN', 'ROM-X', 'Tidak dikenal', '', 'Aktif']];
  const r = g.ditRencana_(rombelSim, rombelLms, kelas, peta, mapelLms);
  sama(r.rombel, [{ baris: 1, status: 'Nonaktif' }], 'B9 nonaktif di Data Induk -> nonaktif di e-learning; rombel tak dikenal dibiarkan');
  sama(r.mapel.map((x) => [x.idMapel, x.status]), [['MP-B09-KELASB7', 'Aktif'], ['MP-PAK-KELASB7', 'Nonaktif']], 'mapel tak terhubung (MP-LAIN) dibiarkan');
  sama(r.baru, [['MP-INF-KELASB7-2', 'ROM-KELASB7', 'Informatika', '', 'Aktif']], 'kelas Data Induk tanpa mapel e-learning dibuat, ID tidak bentrok');
  // jalur ubah langsung di e-learning ditutup
  const sv = ['wajibAdmin_'];
  const simpan = {};
  sv.forEach((k) => { simpan[k] = g[k]; });
  try {
    g.wajibAdmin_ = () => ({ id: 'A', nama: 'Admin', peran: 'Admin' });
    let e1 = '', e2 = '';
    try { g.waAdminSimpanMapel('T', { nama: 'IPA', idRombel: 'R', status: 'Aktif' }); } catch (e) { e1 = e.message; }
    try { g.waAdminSetEnrollment('T', 'U1', ['MP-1']); } catch (e) { e2 = e.message; }
    sama([/Enroll Mapel/.test(e1), /Pengampu/.test(e2), g.ssoSelarasEnroll_('a@b.c', { id: 'U1' })], [true, true, 0]);
  } finally { sv.forEach((k) => { g[k] = simpan[k]; }); }
});

tes('data induk tunggal: rombel yang diaktifkan lagi memakai mapel lamanya; mapel ganda tinggal satu yang aktif', () => {
  const sim = [{ id: 'S2', nama: 'A2', aktif: true }];
  const kls = (k, n) => ({ idRombel: 'S2', kodeMapel: k, namaMapel: n });
  const kelas = { 'S2|MTK': kls('MTK', 'Matematika'), 'S2|BIND': kls('BIND', 'Bahasa Indonesia') };
  const br = (id, n, st) => [id, 'ROM-A2', n, '', st];
  // rombel e-learning masih nonaktif -> peta kosong
  const lama = [br('MP-MTK-A2', 'Matematika', 'Nonaktif'), br('MP-BIND-A2', 'Bahasa Indonesia', 'Nonaktif'), br('MP-IPAS-A2', 'IPAS', 'Nonaktif')];
  const a = g.ditRencana_(sim, [['ROM-A2', 'A2', '', 'Nonaktif']], kelas, { kelas: {} }, lama, {});
  sama([a.rombel.length, a.baru, a.mapel.map((x) => [x.idMapel, x.status])], [1, [], [['MP-MTK-A2', 'Aktif'], ['MP-BIND-A2', 'Aktif']]], 'tidak membuat -2');
  // terlanjur ganda dan IPAS sudah dilepas dari Enroll Mapel
  const ganda = [br('MP-MTK-A2', 'Matematika', 'Nonaktif'), br('MP-BIND-A2', 'Bahasa Indonesia', 'Aktif'), br('MP-IPAS-A2', 'IPAS', 'Nonaktif'),
    br('MP-MTK-A2-2', 'Matematika', 'Aktif'), br('MP-BIND-A2-2', 'Bahasa Indonesia', 'Aktif'), br('MP-IPAS-A2-2', 'IPAS', 'Aktif')];
  const p = (...ids) => ids.map((idMapel) => ({ idMapel }));
  const peta = { kelas: { 'S2|MTK': p('MP-MTK-A2', 'MP-MTK-A2-2'), 'S2|BIND': p('MP-BIND-A2', 'MP-BIND-A2-2'), 'S2|IPAS': p('MP-IPAS-A2', 'MP-IPAS-A2-2') } };
  const rl = [['ROM-A2', 'A2', '', 'Aktif']], b = g.ditRencana_(sim, rl, kelas, peta, ganda, { 'MP-MTK-A2': 32 });
  sama([b.baru, b.mapel.map((x) => [x.idMapel, x.status])], [[], [['MP-MTK-A2', 'Aktif'], ['MP-MTK-A2-2', 'Nonaktif'], ['MP-BIND-A2-2', 'Nonaktif'], ['MP-IPAS-A2-2', 'Nonaktif']]]);
  b.mapel.forEach((x) => { ganda[x.baris][4] = x.status; });
  sama(g.ditRencana_(sim, rl, kelas, peta, ganda, { 'MP-MTK-A2': 32 }).mapel, [], 'sinkron berikutnya tidak mengubah apa pun');
});

tes('kurikulum: rentang halaman yang diubah Spreadsheet menjadi tanggal dikembalikan', () => {
  sama(['2026-06-11 00:00', '12-25', '', '2026-06-11 08:30', '91'].map((x) => g.kurHalaman_(x)), ['6-11', '12-25', '', '2026-06-11 08:30', '91']);
});

tes('pengajuan mapel tutor disetujui -> Tutor Online semua unit di Pengampu (bukan enrollment langsung)', () => {
  const sv = ['itPastikanTutor_', 'nilPetaBm_', 'absKelasSim_', 'pgoPeta_', 'pgoTulis_', 'pgoLupakan_', 'pgoTulisInduk_', 'pgoSelaraskanEnroll_'];
  const simpan = {};
  sv.forEach((k) => { simpan[k] = g[k]; });
  try {
    let ditulis = null, selaras = null;
    g.itPastikanTutor_ = () => 'TT-EKA';
    g.nilPetaBm_ = () => ({ kelas: { 'S7|INF': [{ idMapel: 'MP-INF' }], 'S7|BING': [{ idMapel: 'MP-BING' }], 'S7|IPA': [{ idMapel: 'MP-IPA' }] } });
    g.absKelasSim_ = () => [{ idRombel: 'S7', kodeMapel: 'INF' }, { idRombel: 'S7', kodeMapel: 'BING' }];
    g.pgoPeta_ = () => ({ 'S7|BING': { semua: 'TT-LAIN', unit: {}, ada: true } });
    g.pgoTulis_ = (d) => { ditulis = d; return d.length; };
    g.pgoLupakan_ = () => {}; g.pgoTulisInduk_ = () => {};
    g.pgoSelaraskanEnroll_ = (k) => { selaras = k; };
    const h = g.ditSetujuiPengajuanTutor_({ id: 'U1', nama: 'Eka' }, ['MP-INF', 'MP-BING', 'MP-IPA'], 'Admin');
    sama([h.ditugaskan, ditulis, selaras], [1, [{ idRombel: 'S7', kodeMapel: 'INF', unit: '', idTutor: 'TT-EKA' }], ['S7|INF']]);
    sama(h.dilewati.length, 2, 'BING sudah ada tutor bawaan, IPA belum aktif di Enroll Mapel');
  } finally { sv.forEach((k) => { g[k] = simpan[k]; }); }
});

// 55. profil siswa: sesi habis dijawab sebagai data, bukan galat (v1.78.1)
tes('profil siswa: token kedaluwarsa -> {sesiHabis: true} tanpa galat; galat lain tetap dilempar', () => {
  const simpan = g.siswaDariSesi_;
  try {
    g.siswaDariSesi_ = () => { throw new Error('SESI_HABIS'); };
    const r = g.waProfilSiswa('token-lama');
    sama([r.sesiHabis, r.jenis, r.nama], [true, 'Siswa', '']);
    g.siswaDariSesi_ = () => { throw new Error('Lain'); };
    let galat = '';
    try { g.waProfilSiswa('x'); } catch (e) { galat = e.message; }
    sama(galat, 'Lain');
  } finally { g.siswaDariSesi_ = simpan; }
});

// 56. ruang belajar & lokasi jadwal (v1.79.0)
tes('ruang: bentrok ruang kecuali kelas gabungan, lokasi bebas, ruang nonaktif ditolak, impor RUANG / LOKASI', () => {
  const sv = ['jadRuangPeta_', 'ubPetaUnit_'];
  const simpan = {};
  sv.forEach((k) => { simpan[k] = g[k]; });
  try {
    g.jadRuangPeta_ = () => ({ R1: { kode: 'R1', nama: 'Ruang 1', namaUnit: 'Sampiran', aktif: true }, R9: { kode: 'R9', nama: 'Gudang', aktif: false } });
    sama(g.jadLokasiSah_({ ruang: 'R1', lokasi: 'abaikan' }), { ruang: 'R1', lokasi: '' });
    sama(g.jadLokasiSah_({ ruang: '', lokasi: '  Aula   Desa ' }), { ruang: '', lokasi: 'Aula Desa' });
    let e = '';
    try { g.jadLokasiSah_({ ruang: 'R9' }); } catch (x) { e = x.message; }
    sama(/nonaktif/.test(e), true);
    const ada = [{ id: 'A', aktif: true, idRombel: 'B7', kodeMapel: 'IPA', idTutor: 'T1', hari: 'Senin', mulai: '13:00', selesai: '14:00', dari: '', sampai: '', unit: '', minggu: '', ruang: 'R1' }];
    const lain = { idRombel: 'C10', kodeMapel: 'MTK', idTutor: 'T2', hari: 'Senin', mulai: '13:30', selesai: '14:30', dari: '', sampai: '', unit: '', minggu: '', ruang: 'R1' };
    sama(g.jadBentrok_(ada, lain, '').length, 1, 'ruang sama, kelas lain -> bentrok');
    sama(g.jadBentrok_(ada, Object.assign({}, lain, { kodeMapel: 'IPA', idTutor: 'T1' }), ''), [], 'kelas gabungan boleh satu ruang');
    sama(g.jadBentrok_(ada, Object.assign({}, lain, { ruang: '' }), ''), [], 'tanpa ruang tidak dicek');
    g.ubPetaUnit_ = () => ({});
    const d = {
      kelas: [{ idRombel: 'B7', kodeMapel: 'IPA', namaRombel: 'B7', namaMapel: 'IPA', program: 'PKT-B', idTutor: 'T1' }],
      rombel: [{ id: 'B7', nama: 'B7' }], mapel: [{ kode: 'IPA', nama: 'IPA', label: 'IPA - IPA' }], tutor: [{ id: 'T1', nama: 'Budi', label: 'Budi' }],
      slot: [{ id: 'S1', nama: 'Sesi 1', mulai: '13:00', selesai: '14:00', label: 'Sesi 1 (13:00–14:00)' }], unit: [],
      ruang: [{ kode: 'R1', nama: 'Ruang 1', label: 'Ruang 1 (Sampiran)' }]
    };
    const baris = [['ROMBEL', 'MAPEL', 'TUTOR', 'HARI', 'SESI', 'RUANG / LOKASI'],
      ['B7', 'IPA', 'Budi', 'Senin', 'Sesi 1', 'Ruang 1 (Sampiran)'],
      ['B7', 'IPA', 'Budi', 'Selasa', 'Sesi 1', 'Aula Desa'],
      ['B7', 'IPA', 'Budi', 'Rabu', 'Sesi 1', '']];
    const r = g.jimRencana_(baris, d, [], '2026-11-14');
    sama(r.item.map((x) => [x.hari, x.ruang, x.lokasi]), [['Senin', 'R1', ''], ['Selasa', '', 'Aula Desa'], ['Rabu', '', '']]);
  } finally { sv.forEach((k) => { g[k] = simpan[k]; }); }
});

// 57. beranda tutor: jadwal minggu ini + ruang + agenda yang meniadakan (v1.79.1)
tes('beranda tutor: 7 hari, status absen hari ini, ruang tampil, jadwal ditiadakan agenda diberi keterangan', () => {
  const sv = ['waStafJadwalHari', 'jadBacaPm_', 'jadLengkapi_', 'agLiburPm_', 'brdTgl_', 'absHariIni_', 'jadKelasAktif_'];
  const simpan = {};
  sv.forEach((k) => { simpan[k] = g[k]; });
  try {
    // Senin 16 Nov 2026 = hari ini
    const tgl = ['2026-11-16', '2026-11-17', '2026-11-18', '2026-11-19', '2026-11-20', '2026-11-21', '2026-11-22'];
    g.brdTgl_ = (n) => tgl[n]; g.absHariIni_ = () => tgl[0];
    g.jadKelasAktif_ = () => ({ 'B7|INF': true, 'C10|SBD': true });
    const pm = [
      { id: 'J1', aktif: true, idTutor: 'TW', idRombel: 'B7', kodeMapel: 'INF', hari: 'Senin', mulai: '13:00', selesai: '14:00', dari: '', sampai: '', minggu: '', unit: '' },
      { id: 'J2', aktif: true, idTutor: 'TW', idRombel: 'C10', kodeMapel: 'SBD', hari: 'Kamis', mulai: '15:00', selesai: '16:00', dari: '', sampai: '', minggu: '', unit: '' },
      { id: 'J3', aktif: true, idTutor: 'LAIN', idRombel: 'B7', kodeMapel: 'INF', hari: 'Selasa', mulai: '13:00', selesai: '14:00', dari: '', sampai: '', minggu: '', unit: '' }];
    g.jadBacaPm_ = () => ({ data: pm.map((x) => Object.assign({}, x)) });
    g.jadLengkapi_ = (l) => { l.forEach((x) => { x.namaRombel = x.idRombel; x.namaMapel = x.kodeMapel; x.teksLokasi = x.id === 'J1' ? 'Ruang 1 (Sampiran)' : ''; }); return l; };
    g.agLiburPm_ = (x, t) => (x.id === 'J2' && t === '2026-11-19' ? { nama: 'Hari Guru' } : null);
    g.waStafJadwalHari = () => ({ jadwal: [{ id: 'J1', hadir: true }] });
    const k = g.brdKartuJadwalTutor_('T', { id: 'TW' });
    sama(k.judul, 'Jadwal mengajar minggu ini');
    sama(k.item.map((o) => [o.n, o.w]), [['Sudah diabsen', 'hijau'], ['Ditiadakan', '']]);
    sama([k.item[0].s, /Ditiadakan: Hari Guru/.test(k.item[1].s), k.ringkas], ['B7 · Ruang 1 (Sampiran)', true, '1 pertemuan · 1 ditiadakan']);
  } finally { sv.forEach((k) => { g[k] = simpan[k]; }); }
});

// 58. tutor bawaan jadwal mengacu tab Pengampu (v1.79.3)
tes('jadwal: tutor bawaan dari Pengampu (unit jadwal -> semua unit -> tutor online mana pun -> Enroll Mapel)', () => {
  const sv = ['pgoTutorUnit_', 'pgoSemuaTutor_'];
  const simpan = {};
  sv.forEach((k) => { simpan[k] = g[k]; });
  try {
    const peta = { 'B7|INF': { semua: '', unit: { USMP: 'EKA', ULSR: 'PATIMAH' } }, 'C12|MTK': { semua: 'IKMAN', unit: {} } };
    g.pgoTutorUnit_ = (key, u) => { const o = peta[key]; return o ? ((u && o.unit[u]) || o.semua || '') : ''; };
    g.pgoSemuaTutor_ = (key) => { const o = peta[key]; return o ? [o.semua, ...Object.values(o.unit)].filter(Boolean) : []; };
    const k = (r, m, t) => ({ idRombel: r, kodeMapel: m, idTutor: t || '' });
    sama([g.jadTutorBawaan_(k('B7', 'INF', 'PATIMAH'), 'USMP'), g.jadTutorBawaan_(k('B7', 'INF', 'PATIMAH'), ''), g.jadTutorBawaan_(k('C12', 'MTK'), 'USMP'),
      g.jadTutorBawaan_(k('A1', 'PAI', 'LAMA'), '')], ['EKA', 'EKA', 'IKMAN', 'LAMA']);
  } finally { sv.forEach((k) => { g[k] = simpan[k]; }); }
});

const galat = (f, re) => { let m = ''; try { f(); } catch (e) { m = String(e.message); } if (!re.test(m)) throw new Error('galat diharapkan ' + re + ', didapat "' + m + '"'); };
// 59. Lihat sebagai (v1.81.0): hanya fungsi baca, token lihat tidak sah tanpa kunci
tes('lihat sebagai: hanya fungsi baca; token lihat ditolak tanpa kunci mode lihat; catat_ diam', () => {
  const b = (j, f) => g.intipBoleh_(j, f);
  sama(['waStafProfil', 'waStafBeranda', 'waStafNilaiKelas', 'waStafJadwalHari', 'waStafSesiDiskusi', 'waStafKartu'].map((f) => b('tutor', f)), [true, true, true, true, true, true]);
  sama(['waStafDiskusiSimpanNilai', 'waStafAbsenSimpan', 'waStafPemetaanSimpan', 'waStafMediaAjarTerbitSemua', 'waAdminKerangkaSetujuiSemua', 'waAdminResetData',
    'waNotifDaftar', 'waStafKeluar', 'waStafHtmlPdf', 'waSubmitJawaban', 'waAdminIntipMulai'].map((f) => b('tutor', f)), Array(11).fill(false));
  sama(['waSiswaBeranda', 'waGetMateri', 'waProfilSiswa', 'waStatusUjian'].map((f) => b('siswa', f)), [true, true, true, true]);
  sama(['waSubmitJawaban', 'waMulaiUjian', 'waTandaiBaca', 'waAbsenIsi', 'waRuangKirim', 'waProfilSiswaSimpan', 'waSiswaKelayakanAju', 'waNotifDaftar', 'waSiswaPinBuat',
    'waPulihSesiSiswa', 'waStafProfil', 'waSiswaKwitansi'].map((f) => b('siswa', f)), Array(12).fill(false));
  const c = g.CacheService.getScriptCache();
  c.put('intip_K1', JSON.stringify({ jenis: 'tutor', nama: 'Eka', sesi: 'S1' }));
  galat(() => g.intipJaga_('waStafProfil', 'TIDAKADA'), /MODE_LIHAT_HABIS/);
  galat(() => g.intipJaga_('waStafDiskusiSimpanNilai', 'K1'), /hanya baca/);
  g.__INTIP = false;
  sama(g.intipJaga_('waStafProfil', 'K1').nama, 'Eka');
  sama(g.intipAktif_(), true);
  sama(g.catat_('Admin', '', 'x', 'y', '', 'OK'), undefined);   // tidak menyentuh SpreadsheetApp
  g.__INTIP = false;
  c.put('intipstaf_S1', '1');
  galat(() => g.intipTolakTanpaKunci_('intipstaf_', 'S1'), /SESI_HABIS/);
  g.intipTolakTanpaKunci_('intipstaf_', 'TOKEN_BIASA');
  g.__INTIP = { jenis: 'tutor' };
  g.intipTolakTanpaKunci_('intipstaf_', 'S1');
  g.__INTIP = false;
});

// 60. templat slot masa ujian + pengawas (v1.82.0, v1.82.1)
tes('templat slot masa ujian: tanggal/jam Excel, rombel paket A/B/C, mode, pengawas & ruang, galat per baris', () => {
  const m = { dari: '2026-12-01', sampai: '2026-12-10' };
  const mapel = [
    { kode: 'MTK', nama: 'Matematika', rombelId: [{ id: 'R10', nama: 'C10', paket: 'C' }, { id: 'R11', nama: 'C11', paket: 'C' }, { id: 'R7', nama: 'B7', paket: 'B' }] },
    { kode: 'BIN', nama: 'Bahasa Indonesia', rombelId: [{ id: 'R10', nama: 'C10', paket: 'C' }] }];
  const staf = [{ id: 'U1', nama: 'Eka', label: 'Eka' }, { id: 'U2', nama: 'Rudi', label: 'Rudi [U2]' }, { id: 'U3', nama: 'Rudi', label: 'Rudi [U3]' }];
  const B = [['TEMPLAT'], [], ['NO', 'TANGGAL', 'JAM MULAI', 'DURASI (MENIT)', 'MAPEL', 'ROMBEL', 'JUMLAH SOAL', 'MODE', 'PENGAWAS', 'RUANG'],
    ['1', '2026-12-01', '07:30', '90', 'MTK - Matematika', 'Semua rombel paket C', '40', 'Offline', 'Eka', 'Ruang 1'],
    ['2', '46358', '0.3958333333', '', 'Bahasa Indonesia', 'Semua rombel', '', '', 'Rudi [U3]', ''],
    ['3', '2026-12-02', '7.30', '60', 'MTK', 'Semua rombel paket B', '', 'Ikut masa', '', ''],
    ['4', '2026-12-03', '08:00', '60', 'MTK', 'C11', '', '', '', ''],
    ['5', '2026-12-20', '', '5', 'IPA', 'C99', '2', 'Daring', 'Budi', ''],
    ['6', '2026-12-04', '08:00', '60', 'BIN', 'Semua rombel paket A', '', '', 'Rudi', ''],
    ['7', '', '', '', '', '', '', '', '', '']];
  const r = g.msiRencana_(B, m, mapel, staf);
  sama(r.slot.map((s) => [s.baris, s.tanggal, s.jam, s.durasi, s.kode, s.rombel, s.teksRombel, s.jumlah, s.mode, s.idPengawas, s.ruang]), [
    [4, '2026-12-01', '07:30', 90, 'MTK', ['R10', 'R11'], 'Semua rombel paket C', 40, 'Offline', 'U1', 'Ruang 1'],
    [5, '2026-12-02', '09:30', 90, 'BIN', [], 'Semua rombel', g.UJ.JUMLAH_BAWAAN, '', 'U3', ''],
    [6, '2026-12-02', '07:30', 60, 'MTK', ['R7'], 'Semua rombel paket B', g.UJ.JUMLAH_BAWAAN, '', '', '']]);
  sama(r.galat.map((x) => x.baris), [7, 8, 9]);
  sama(/sudah dijadwalkan di baris 4/.test(r.galat[0].pesan), true);
  sama(['di luar masa', 'jam mulai', 'durasi', 'jumlah soal', 'mapel "IPA"', 'mode "Daring"', 'pengawas "Budi"'].every((k) => r.galat[1].pesan.indexOf(k) >= 0), true);
  sama(['paket A', 'ganda'].every((k) => r.galat[2].pesan.indexOf(k) >= 0), true);
  sama([r.kosong, r.adaPengawas], [1, true]);
});

// 61. masa ujian per unit (v1.83.0)
tes('masa per unit: jadwal khusus unit per siswa, gerbang unit, rencana batal (hapus / pindah / sudah mulai)', () => {
  const sv = ['munSemua_', 'munUnitSiswa_', 'muCari_', 'ksWb_', 'ubUnitEf_', 'ubPetaSiswa_'];
  const simpan = {};
  sv.forEach((k) => { simpan[k] = g[k]; });
  try {
    const W = [{ id: 'JU1', idUjian: 'U1', masa: 'MB', slot: 'SB1', unit: ['LSR', 'KJ'], tanggal: '2026-12-15', jam: '08:00', durasi: 60, mode: 'Kertas', baris: 2 }];
    const unit = { Ana: 'SMP', Budi: 'LSR', Cici: 'KJ' };
    g.munSemua_ = () => W;
    g.munUnitSiswa_ = (r, n) => unit[n] || '';
    const j = { idUjian: 'U1', idMapel: 'M1', tanggal: '2026-12-10', jam: '07:30', durasi: 90, mode: 'APK', masa: 'MA', slot: 'SA1', mulaiMs: 1 };
    const a = g.ujJadwalSiswa_(j, 'R', 'Ana'), b = g.ujJadwalSiswa_(j, 'R', 'Budi');
    sama([a.tanggal, a.masa, a.slot, a.mode], ['2026-12-10', 'MA', 'SA1', 'APK']);
    sama([b.tanggal, b.jam, b.durasi, b.masa, b.slot, b.mode, b.jadwalUnit], ['2026-12-15', '08:00', 60, 'MB', 'SB1', 'Kertas', 'JU1']);
    sama(b.akhirMs - b.mulaiMs, 60 * 60000);
    sama(j.tanggal, '2026-12-10');   // jadwal dasar tidak berubah
    // gerbang peserta unit
    const masa = { MA: { id: 'MA', nama: 'UAS Sampiran', peserta: { mode: 'unit', unit: ['SMP'], siswa: [] } }, MB: { id: 'MB', nama: 'UAS Losari', peserta: { mode: 'unit', unit: ['LSR', 'KJ'], siswa: [] } } };
    g.muCari_ = (id) => masa[id];
    g.ksWb_ = (s) => ({ id: s.nama });
    g.ubPetaSiswa_ = () => ({});
    g.ubUnitEf_ = (id) => unit[id];
    sama([g.muGerbang_(a, 'R', 'Ana'), g.muGerbang_(b, 'R', 'Budi'), g.muGerbang_(b, 'R', 'Cici')], ['', '', '']);
    sama(/tidak terdaftar sebagai peserta UAS Sampiran/.test(g.muGerbang_(j, 'R', 'Budi')), true);
    // rencana batal masa A (dasar): dipindah ke jadwal unit B; Budi (unit B) sudah mulai -> tetap boleh batal
    const jadA = [{ idUjian: 'U1', baris: 5 }, { idUjian: 'U2', baris: 6 }];
    let rc = g.munRencanaBatal_(masa.MA, jadA, W, [{ idUjian: 'U1', idRombel: 'R', nama: 'Budi' }], g.munUnitSiswa_);
    sama([rc.mulai, rc.pindah.map((x) => [x.j.idUjian, x.w.id]), rc.hapusJadwal.map((x) => x.idUjian), rc.hapusWin.length], [false, [['U1', 'JU1']], ['U2'], 0]);
    rc = g.munRencanaBatal_(masa.MA, jadA, W, [{ idUjian: 'U1', idRombel: 'R', nama: 'Ana' }], g.munUnitSiswa_);
    sama(rc.mulai, true);
    // batal masa B (jadwal unit saja)
    rc = g.munRencanaBatal_(masa.MB, [], W, [{ idUjian: 'U1', idRombel: 'R', nama: 'Ana' }], g.munUnitSiswa_);
    sama([rc.mulai, rc.hapusWin.map((w) => w.id), rc.pindah.length], [false, ['JU1'], 0]);
    rc = g.munRencanaBatal_(masa.MB, [], W, [{ idUjian: 'U1', idRombel: 'R', nama: 'Cici' }], g.munUnitSiswa_);
    sama(rc.mulai, true);
  } finally { sv.forEach((k) => { g[k] = simpan[k]; }); }
});

// 62. peringatan slot terlalu rapat (v1.83.2)
tes('slot terlalu rapat: per rombel & tanggal, rombel kosong = semua rombel mapel, jeda = durasi + batas masuk', () => {
  const pk = { MTK: ['R10', 'R11'], IPA: ['R10'], BIN: ['R11'] }, nm = { R10: 'C10', R11: 'C11' };
  const sl = [
    { tanggal: '2026-12-10', jam: '15:00', durasi: 30, kode: 'MTK', namaMapel: 'Matematika', rombel: [] },
    { tanggal: '2026-12-10', jam: '15:30', durasi: 30, kode: 'IPA', namaMapel: 'IPA', rombel: [] },
    { tanggal: '2026-12-10', jam: '15:45', durasi: 30, kode: 'BIN', namaMapel: 'B. Indonesia', rombel: [] },
    { tanggal: '2026-12-11', jam: '07:30', durasi: 60, kode: 'IPA', namaMapel: 'IPA', rombel: [] }];
  const r = g.muSlotRapat_(sl, pk, nm);
  sama(r.map((x) => x.rombel), ['C10']);
  sama(/paling cepat 15:45/.test(r[0].pesan), true);
});

// 63. bank soal terkunci saat ujian mapelnya berlangsung (v1.83.3)
tes('bank soal terkunci: rentang ujian (dasar & jadwal unit), siswa masih mengerjakan; di luar itu bebas', () => {
  const sv = ['ujJadwalSemua_', 'munSemua_', 'getSheetData', 'sesiCols_'];
  const simpan = {};
  sv.forEach((k) => { simpan[k] = g[k]; });
  try {
    const m0 = g.ujMs_('2026-12-10', '15:00');   // zona waktu sama dengan ujMsTeks_ (lokal / CI UTC)
    const J = { idMapel: 'M1', idUjian: 'U1', jenis: 'UAS', smt: 1, tanggal: '2026-12-10', jam: '15:00', durasi: 30, mulaiMs: m0, masukSampaiMs: m0 + 15 * 60000 };
    g.ujJadwalSemua_ = () => [J];
    g.munSemua_ = () => [{ id: 'JU1', idUjian: 'U1', masa: 'MB', slot: 'S', unit: ['LSR'], tanggal: '2026-12-12', jam: '08:00', durasi: 60, mode: 'APK' }];
    let sesi = [['h']];
    g.getSheetData = () => sesi;
    g.sesiCols_ = () => ({ idUjian: 1, status: 2, waktuMulai: 3 });
    const mnt = (n) => m0 + n * 60000;
    sama(g.kurUjianBerjalan_('M1', mnt(-10)), null);
    sama(!!g.kurUjianBerjalan_('M1', mnt(5)), true);
    sama(!!g.kurUjianBerjalan_('M1', mnt(47)), true);    // batas masuk 15 + 30 + 3
    sama(g.kurUjianBerjalan_('M1', mnt(49)), null);
    const w0 = g.ujMs_('2026-12-12', '08:00');
    sama(!!g.kurUjianBerjalan_('M1', w0 + 30 * 60000), true);   // jadwal khusus unit
    sama(g.kurUjianBerjalan_('M2', mnt(5)), null);               // mapel lain bebas
    sesi = [['h'], ['U1', 'Berlangsung', '2026-12-10 15:40:00']];
    sama(/sedang mengerjakan/.test(g.kurUjianBerjalan_('M1', mnt(100)).alasan), true);   // tambahan waktu
    sama(g.kurUjianBerjalan_('M1', mnt(200)), null);             // sesi basi tidak mengunci selamanya
    let pesan = '';
    try { g.ujJadwalSemua_ = () => [J]; g.kurJagaUjian_('M1'); } catch (e) { pesan = e.message; }
    sama(pesan, '');   // sekarang (2026) jauh dari 10 Des -> bebas
  } finally { sv.forEach((k) => { g[k] = simpan[k]; }); }
});

// 64. kunci AI Plus khusus Admin (v1.84.0)
tes('kunci AI: Plus hanya untuk peran Admin murni; peran lain, peran kustom, mode lihat, tanpa pengguna -> Free', () => {
  const pr = g.PropertiesService.getScriptProperties();
  const simpan = ['GEMINI_API_KEY', 'GEMINI_MODEL', 'GEMINI_API_KEY_PLUS', 'GEMINI_MODEL_PLUS'].map((k) => [k, pr.getProperty(k)]);
  try {
    pr.setProperty('GEMINI_API_KEY', 'KUNCI_FREE_xxxxxxxxxxxxxxxx'); pr.setProperty('GEMINI_MODEL', 'gemini-free');
    pr.setProperty('GEMINI_API_KEY_PLUS', 'KUNCI_PLUS_xxxxxxxxxxxxxxxx'); pr.setProperty('GEMINI_MODEL_PLUS', 'gemini-pro');
    const cek = (p, ekstra) => { g.__STAF_P = p; g.__INTIP = false; g.__DINAS = false; g.__AI_PAKSA = ''; Object.assign(g, ekstra || {}); return [g.aiKunci_().slice(0, 10), g.aiModel_()]; };
    const PLUS = ['KUNCI_PLUS', 'gemini-pro'], FREE = ['KUNCI_FREE', 'gemini-free'];
    sama(cek({ peran: 'Admin' }), PLUS);
    sama(cek({ peran: 'Tutor' }), FREE);
    sama(cek({ peran: 'Kepala Sekolah' }), FREE);
    sama(cek({ peran: 'Admin', peranKustom: 'Operator' }), FREE);
    sama(cek({ peran: 'Admin', proksi: 'keuangan', peranDasarAsli: 'Bendahara' }), FREE);
    sama(cek({ peran: 'Admin' }, { __INTIP: { jenis: 'tutor' } }), FREE);
    sama(cek(null), FREE);                                   // pemicu terjadwal / tanpa pengguna
    sama(cek({ peran: 'Admin' }, { __AI_PAKSA: 'free' }), FREE);
    pr.deleteProperty('GEMINI_API_KEY_PLUS');
    sama(cek({ peran: 'Admin' }), FREE);                     // Plus kosong -> Admin memakai Free
  } finally {
    simpan.forEach(([k, v]) => { if (v === null) pr.deleteProperty(k); else pr.setProperty(k, v); });
    g.__STAF_P = null; g.__INTIP = false; g.__AI_PAKSA = '';
  }
});

// 65. daftar model Gemini untuk dipilih (v1.84.1)
tes('daftar model Gemini: hanya model gemini generateContent, tanpa embedding/gambar/audio, versi stabil di atas', () => {
  const r = g.aiDaftarModel_({ models: [
    { name: 'models/gemini-2.5-flash', displayName: 'Gemini 2.5 Flash', supportedGenerationMethods: ['generateContent', 'countTokens'], inputTokenLimit: 1048576, outputTokenLimit: 65536 },
    { name: 'models/gemini-3.5-pro-preview', displayName: 'Gemini 3.5 Pro Preview', supportedGenerationMethods: ['generateContent'] },
    { name: 'models/gemini-3.5-flash', displayName: 'Gemini 3.5 Flash', supportedGenerationMethods: ['generateContent'] },
    { name: 'models/gemini-embedding-001', supportedGenerationMethods: ['embedContent'] },
    { name: 'models/gemini-2.5-flash-image-generation', supportedGenerationMethods: ['generateContent'] },
    { name: 'models/gemini-2.5-flash-preview-tts', supportedGenerationMethods: ['generateContent'] },
    { name: 'models/gemma-3-27b-it', supportedGenerationMethods: ['generateContent'] }] });
  sama(r.map((x) => x.kode), ['gemini-3.5-flash', 'gemini-2.5-flash', 'gemini-3.5-pro-preview']);
  sama([r[1].nama, r[1].masuk, r[1].keluar], ['Gemini 2.5 Flash', 1048576, 65536]);
});

// 66. kisi-kisi: perkiraan sebaran soal per sesi (v1.85.0)
tes('kisi-kisi: soal dibagi bergiliran per tingkat seperti undian; kekurangan tingkat diisi tingkat lain', () => {
  const r = g.kkSebar_([{ mudah: 3, sedang: 4, sulit: 3 }, { mudah: 3, sedang: 4, sulit: 3 }, { mudah: 3, sedang: 4, sulit: 0 }], { mudah: 6, sedang: 9, sulit: 5 });
  sama(r, [{ mudah: 2, sedang: 3, sulit: 3 }, { mudah: 2, sedang: 3, sulit: 2 }, { mudah: 2, sedang: 3, sulit: 0 }]);
  const k = g.kkSebar_([{ mudah: 1, sedang: 1, sulit: 0 }], { mudah: 2, sedang: 1, sulit: 1 });   // bank kurang
  sama(k, [{ mudah: 1, sedang: 1, sulit: 0 }]);
  sama(g.kkSebar_([], { mudah: 5 }), []);
});

tes('bank soal: soal yang membahas fisik buku (halaman, bab, aktivitas, judul, gambar di buku) dibuang; soal isi materi tetap', () => {
  const o = { A: 'satu', B: 'dua', C: 'tiga', D: 'empat', E: 'lima' };
  const buang = ['Apa yang dibahas pada halaman 22-26?', 'Topik di hal. 27 adalah', 'What is on page 30?', 'Menurut buku siswa, panjat pinang adalah',
    'Bab 2 berjudul', 'Pada Activity 3 siswa diminta', 'Unit 1 membahas', 'Judul buku tersebut adalah', 'Gambar pada buku menunjukkan', 'Siapa penerbit buku ini?', 'Bagaimana merancang program dialog di lingkungan PKBM?', 'Apa tantangan bagi warga belajar dewasa?'];
  const tetap = ['Panjat pinang biasanya diadakan saat', 'Read the text. Based on the text, why did Beni win?',
    'Sinta membaca dalam buku cerita tentang', 'Kalimat "I won the race" menggunakan tense'];
  for (const q of buang) sama([q, g.kurBersihSoal_([{ pertanyaan: q, opsi: o, kunci: 'A' }]).length], [q, 0]);
  for (const q of tetap) sama([q, g.kurBersihSoal_([{ pertanyaan: q, opsi: o, kunci: 'A' }]).length], [q, 1]);
  sama(g.kurBersihSoal_([{ pertanyaan: 'Isi materi?', opsi: { A: 'Halaman 22', B: 'b', C: 'c', D: 'd', E: 'e' }, kunci: 'B' }]).length, 0);   // opsi juga diperiksa
});

tes('bank soal: soal yang merujuk cerita/teks tanpa memuat teksnya dibuang; soal dengan teks bacaan di dalamnya tetap', () => {
  const o = { A: 'satu', B: 'dua', C: 'tiga', D: 'empat', E: 'lima' };
  const buang = ['Berdasarkan teks tersebut, siapa juaranya?', 'Apa hobi yang disukai oleh Rani dalam cerita tersebut?', 'Tempat apa yang dikunjungi dalam cerita?',
    'Siapa tokoh utama dongeng di atas?', 'Amanat puisi tersebut adalah'];
  const tetap = ['Apa yang dimaksud dengan teks prosedur?', 'Unsur penting dalam cerita adalah', 'Mengapa puisi akrostik dianggap cara yang kreatif?',
    'Bacalah teks berikut!\nRani suka membaca. Setiap sore ia pergi ke perpustakaan desa bersama adiknya. Di sana ia meminjam buku cerita rakyat dan ' +
    'buku tentang tanaman. Sepulang dari perpustakaan, Rani menulis kata-kata baru di buku catatannya.\n\nApa hobi yang disukai oleh Rani dalam cerita tersebut?'];
  for (const q of buang) sama([q, g.kurBersihSoal_([{ pertanyaan: q, opsi: o, kunci: 'A' }]).length], [q, 0]);
  for (const q of tetap) sama([q.slice(0, 40), g.kurBersihSoal_([{ pertanyaan: q, opsi: o, kunci: 'A' }]).length], [q.slice(0, 40), 1]);
});

tes('impor JSON: kunci yang kehilangan kutip pembuka (opsi": {) diperbaiki otomatis, teks di dalam string tidak berubah', () => {
  const soal = (kunciOpsi) => '{\n  "tingkat": "mudah",\n  "pertanyaan": "Apa arti amanah, \\"terpercaya\\": benar?",\n  ' + kunciOpsi + ': {\n    "A": "Terpercaya, jujur",\n    "B": "Berani",\n    "C": "Dermawan",\n    "D": "Sabar",\n    "E": "Rendah hati"\n  },\n  "kunci": "A"\n}';
  const teks = '{\n  "hasil": [\n    {\n      "id": "1-12",\n      "isi_materi_lengkap": "Paragraf satu, kata: dua.\\n\\nParagraf dua",\n      "soal": [\n' +
    soal('"opsi"') + ',\n' + soal('opsi"') + ',\n' + soal('opsi"') + '\n      ]\n    }\n  ]\n}';
  const r = g.kurParseLonggar_(teks);
  sama(r && r.terpotong, false);
  const s = r.obj.hasil[0].soal;
  sama(s.length, 3);
  sama(s.map(x => x.opsi.A), ['Terpercaya, jujur', 'Terpercaya, jujur', 'Terpercaya, jujur']);
  sama(s[1].pertanyaan, 'Apa arti amanah, "terpercaya": benar?');
  sama(r.obj.hasil[0].isi_materi_lengkap, 'Paragraf satu, kata: dua.\n\nParagraf dua');
  // jalur API juga
  sama(g.aiParseJson_('{"a": 1, b": {"c": 2}}'), { a: 1, b: { c: 2 } });
  // v1.87.3: kunci tanpa kutip sama sekali di awal baris (variabel: "..."); teks "x,\nkata: y" di dalam string tidak disentuh
  const t2 = '{\n  "hasil": [\n    {\n      "id": "1-1",\n      "soal": [\n        {\n          "pertanyaan": "Apa itu, sebut: koefisien?",\n' +
    '          variabel: "Variabel mewakili harga",\n          "opsi": {\n            "A": "Satu",\n            "B": "Dua"\n          },\n          "kunci": "A"\n        }\n      ]\n    }\n  ]\n}';
  const r2 = g.kurParseLonggar_(t2);
  sama(r2.obj.hasil[0].soal[0].variabel, 'Variabel mewakili harga');
  sama(r2.obj.hasil[0].soal[0].pertanyaan, 'Apa itu, sebut: koefisien?');
  sama(g.kurKutipKunci_('{"a": "baris satu,\\nkata: dua"}'), '{"a": "baris satu,\\nkata: dua"}');
});

tes('impor JSON: nama kolom terpotong atau tersisip kutip dibetulkan, salinan berspasi khusus terbaca, letak kerusakan disebutkan', () => {
  const o = { A: 'satu', B: 'dua', C: 'tiga', D: 'empat', E: 'lima' };
  const soal = (k) => '{"tingkat":"sulit",' + k + ':"Apa arti jujur, \\"lurus hati\\"?","opsi":' + JSON.stringify(o) + ',"kunci":"B"}';
  const bungkus = (k) => '{"hasil":[{"id":"1-1","isi_materi_lengkap":"Paragraf satu, kata: dua.","soal":[' + soal('"pertanyaan"') + ',' + soal(k) + ']}]}';
  for (const k of ['"pertanyaan"', '"anyaan"', '"pertanyan"', '"pert"anyaan"', 'anyaan"']) {
    const r = g.kurParseLonggar_(bungkus(k));
    sama([k, r.terpotong, g.kurBersihSoal_(r.obj.hasil[0].soal).map(x => x.pertanyaan)], [k, false, ['Apa arti jujur, "lurus hati"?', 'Apa arti jujur, "lurus hati"?']]);
  }
  // kolom lain tidak dianggap pertanyaan, dan alasannya tercatat
  sama(g.kurBersihSoal_([{ penjelasan: 'bukan soal', opsi: o, kunci: 'A' }]).length, 0);
  sama(g.kurSoalAlasanTolak_([{ penjelasan: 'bukan soal', opsi: o, kunci: 'A' }]).tanya, 1);
  sama(g.kurRapiKolom_({ pertanyaan: 'asli', anyaan: 'lain' }, ['pertanyaan']), { pertanyaan: 'asli', anyaan: 'lain' });
  // salinan dari halaman web
  const baik = bungkus('"pertanyaan"'), nbsp = baik.replace(/":/g, '":\u00a0'), garis = baik.replace('Paragraf', 'Para\\_graf');
  sama(g.kurParseLonggar_(nbsp).obj.hasil.length, 1);
  sama(g.kurParseLonggar_(garis).obj.hasil[0].isi_materi_lengkap, 'Para_graf satu, kata: dua.');
  sama(g.kurParseLonggar_('{\u201chasil\u201d:[{\u201cid\u201d:\u201c1-1\u201d}]}').obj.hasil[0].id, '1-1');
  // JSON sah tidak berubah sedikit pun
  const rumit = { a: 'x,', b: 'C:\\_dir \u201ckutip\u201d', c: ['{"d"', 'e":'], 'f"g': 1 };
  sama(g.kurParseLonggar_(JSON.stringify(rumit)).obj, rumit);
  // letak kerusakan
  sama(g.kurTempatRusak_('{"hasil": [{"id": "1-1" salah "x"}]}').indexOf('salah') >= 0, true);
  sama(g.kurTempatRusak_(baik), '');
});

tes('konten baru dari kurikulum dan AI langsung dikirim ke Supabase', () => {
  const p = g.IKS_KM.POLA_TULIS;
  for (const f of ['waStafKurikulumTerbit', 'waStafKurikulumRakitUjian', 'waStafAiProses', 'waStafMateriSimpan', 'waStafUjianSimpan']) sama([f, p.test(f)], [f, true]);
  for (const f of ['waStafKurikulumBaca', 'waStafAiStatus', 'waStafKurikulumImporManual']) sama([f, p.test(f)], [f, false]);
});

tes('masa: slot online di minggu materi menutup sesi itu untuk kelas peserta; bukan untuk slot tulis, sesi yang sudah mulai, atau rombel campuran unit', () => {
  const cfg = { mulai: '2026-07-27', sesiPerSemester: 18, uts: 9, uas: 18, jumlahSemester: 2, jamTayang: '00:01', jamBatas: '23:59' };
  const tgl = (n) => g.ujtTambahHari_(g.taInfo_(cfg, 1, n, 0).mulaiIso, 2);   // tengah minggu: aman dari zona waktu CI (UTC)
  const awal = g.taInfo_(cfg, 1, 1, 0).mulaiMs - 86400000;
  const kelas = [{ kode: 'MTK', idRombelSim: 'R1', idMapel: 'M1' }, { kode: 'MTK', idRombelSim: 'R2', idMapel: 'M2' }, { kode: 'IPA', idRombelSim: 'R1', idMapel: 'M3' }];
  const slot = [
    { tanggal: tgl(17), kode: 'MTK', rombel: [], mode: '' },          // online, minggu materi
    { tanggal: tgl(18), kode: 'IPA', rombel: [], mode: '' },          // minggu UAS: tidak menutup sesi
    { tanggal: tgl(16), kode: 'IPA', rombel: [], mode: 'Offline' }    // tulis: tidak menutup sesi
  ];
  const asli = { muPilihWb_: g.muPilihWb_, keuWbSemua_: g.keuWbSemua_ };
  try {
    g.muPilihWb_ = () => null;
    const r = g.mgSesiRencana_({ jenis: 'UAS', smt: 1, mode: 'Online', peserta: { mode: 'semua' } }, slot, kelas, cfg, awal);
    sama(r.target.map(t => [t.idMapel, t.smt, t.n]), [['M1', 1, 17], ['M2', 1, 17]]);
    // sudah dimulai
    const r2 = g.mgSesiRencana_({ jenis: 'UAS', smt: 1, mode: 'Online', peserta: { mode: 'semua' } }, slot, kelas, cfg, g.taInfo_(cfg, 1, 17, 0).mulaiMs + 1000);
    sama([r2.target.length, r2.info.length], [0, 1]);
    // peserta unit: R1 berisi siswa unit lain -> tidak ditutup
    g.muPilihWb_ = () => ({ W1: true, W3: true });
    g.keuWbSemua_ = () => [{ id: 'W1', idRombel: 'R1', aktif: true }, { id: 'W2', idRombel: 'R1', aktif: true }, { id: 'W3', idRombel: 'R2', aktif: true }];
    const r3 = g.mgSesiRencana_({ jenis: 'UAS', smt: 1, mode: 'Online', peserta: { mode: 'unit', unit: ['U-S'] } }, slot, kelas, cfg, awal);
    sama(r3.target.map(t => t.idMapel), ['M2']);
    sama(r3.info.length, 1);
    sama(g.mgSesiRencana_({ jenis: 'UAS', smt: 1, peserta: { mode: 'siswa' } }, slot, kelas, cfg, awal).target, []);
  } finally { Object.assign(g, asli); }
});

tes('masa: kehadiran sesi yang ditutup dihitung dari hasil ujian masa; absensi sesi itu disembunyikan', () => {
  const asli = { mgSesiTutup_: g.mgSesiTutup_, ujJadwalSemua_: g.ujJadwalSemua_, munSemua_: g.munSemua_, ujBaca_: g.ujBaca_, taBaca_: g.taBaca_ };
  try {
    g.mgSesiTutup_ = () => ({ 'M1|1|17': 'MU-1', 'M9|2|5': 'MU-1' });
    g.ujJadwalSemua_ = () => [{ idUjian: 'U1', idMapel: 'M1', masa: 'MU-1' }, { idUjian: 'U2', idMapel: 'M2', masa: 'MU-1' }];
    g.munSemua_ = () => [];
    g.ujBaca_ = () => [{ 'ID Ujian': 'U1', 'Nama Siswa': 'Ani  Rahma' }, { 'ID Ujian': 'U1', 'Nama Siswa': 'ani rahma' }, { 'ID Ujian': 'U2', 'Nama Siswa': 'Budi' }];
    const h = g.mgHadirUjian_(1);
    sama(h.length, 1);
    sama([h[0].idMapel, h[0].smt, h[0].n], ['M1', 1, 17]);
    sama(g.mgHadirUjian_(2), []);   // tidak ada hasil ujian M9
    // item absensi sesi 17 tidak disisipkan untuk M1
    g.taBaca_ = () => ({ mulai: '2026-07-27', sesiPerSemester: 18, uts: 9, uas: 18, jumlahSemester: 2, jamTayang: '00:01', jamBatas: '23:59' });
    const ids = g.abSisipItem_('M1', []).map(x => x.id);
    sama(ids.indexOf(g.abIdItem_(1, 17)), -1);
    sama(ids.indexOf(g.abIdItem_(1, 16)) >= 0, true);
  } finally { Object.assign(g, asli); }
});

tes('TTM: ditiadakan pada hari slot masa untuk rombel/unit peserta', () => {
  g.MG_LIBUR_ = [
    { id: 'MU-A', nama: 'UAS Sampiran', slot: [{ tanggal: '2026-12-01', rombel: [] }], rombel: { R1: true }, unit: ['U-S'] },
    { id: 'MU-B', nama: 'UAS Semua', slot: [{ tanggal: '2026-12-10', rombel: ['R9'] }], rombel: null, unit: null }
  ];
  sama(g.mgLiburPm_({ idRombel: 'R1', unit: '' }, '2026-12-01').masa, 'MU-A');
  sama(g.mgLiburPm_({ idRombel: 'R1', unit: 'U-L' }, '2026-12-01'), null);   // pemetaan khusus unit lain
  sama(g.mgLiburPm_({ idRombel: 'R2', unit: '' }, '2026-12-01'), null);      // bukan peserta
  sama(g.mgLiburPm_({ idRombel: 'R1', unit: '' }, '2026-12-02'), null);      // bukan hari ujian
  sama(g.mgLiburPm_({ idRombel: 'R9', unit: '' }, '2026-12-10').masa, 'MU-B');
  sama(g.mgLiburPm_({ idRombel: 'R5', unit: '' }, '2026-12-10'), null);      // slot khusus rombel R9
  g.MG_LIBUR_ = null;
});

tes('ujian kalender akademik: diganti masa (tidak dihapus), dipulihkan saat masa dibatalkan; yang sedang berlangsung tidak diganti', () => {
  const now = 1000000;
  sama(g.mgBolehGanti_({ masa: '', mulaiMs: now + 60000, akhirMs: now + 3600000 }, now), true);
  sama(g.mgBolehGanti_({ masa: '', mulaiMs: now - 60000, akhirMs: now + 3600000 }, now), false);
  sama(g.mgBolehGanti_({ masa: 'MU-9', mulaiMs: now + 60000, akhirMs: now + 3600000 }, now), false);
  const ubah = [], item = [];
  const asli = { ujUbah_: g.ujUbah_, mgStatusItem_: g.mgStatusItem_, ujJadwalSemua_: g.ujJadwalSemua_, ujNow_: g.ujNow_ };
  g.ujUbah_ = (t, b, o) => ubah.push([b, o.Kunci, o.Jenis]);
  g.mgStatusItem_ = (id, st) => item.push([id, st]);
  g.ujNow_ = () => 'kini';
  try {
    g.mgGantiLama_({ id: 'MU-1', nama: 'UAS' }, { baris: 5, kunci: 'M1|1|UAS', jenis: 'UAS', idUjian: 'U-1', catatan: '' });
    sama(ubah[0], [5, 'M1|1|UAS|diganti|MU-1', 'UAS-DIGANTI']);
    sama(item[0], ['U-1', 'Nonaktif']);
    g.ujJadwalSemua_ = () => [
      { baris: 5, kunci: 'M1|1|UAS|diganti|MU-1', jenis: 'UAS-DIGANTI', idUjian: 'U-1' },
      { baris: 6, kunci: 'M2|1|UAS|diganti|MU-1', jenis: 'UAS-DIGANTI', idUjian: 'U-2' },
      { baris: 7, kunci: 'M2|1|UAS', jenis: 'UAS', idUjian: 'U-3', masa: 'MU-7' }   // kunci M2 sudah dipakai masa lain
    ];
    sama(g.mgPulihkanLama_('MU-1'), 1);
    sama(ubah[1], [5, 'M1|1|UAS', 'UAS']);
    sama(item[1], ['U-1', 'Aktif']);
  } finally { Object.assign(g, asli); }
});

tes('masa: tempat pelaksanaan full online / di unit tampil di keterangan TTM yang diganti ujian', () => {
  const asli = g.ubPetaUnit_;
  g.ubPetaUnit_ = () => ({ 'U-S': { nama: 'Sampiran' }, 'U-L': { nama: 'Unit Losari' } });
  try {
    sama(g.muTeksTempat_({ mode: 'Online', tempat: 'Full online', unitTempat: [] }, true), 'full online');
    sama(g.muTeksTempat_({ mode: 'Online', tempat: 'Di unit', unitTempat: ['U-S', 'U-L'] }, true), 'online di Unit Sampiran / Unit Losari');
    sama(g.muTeksTempat_({ mode: 'Online', tempat: 'Di unit', unitTempat: [] }, true), 'online di unit belajar masing-masing');
    sama(g.muTeksTempat_({ mode: 'Offline', tempat: '', unitTempat: ['U-S'] }, true), 'tulis di Unit Sampiran');
    sama(g.muTeksTempat_({ mode: 'Online', tempat: '', unitTempat: [] }, true), '');   // masa lama: belum ditentukan
    sama(g.muTeksTempat_({ mode: 'Online', tempat: 'Full online', unitTempat: [] }, true, 'Kertas'), 'tulis di unit belajar masing-masing');   // slot tulis
    g.MG_LIBUR_ = [{ id: 'MU-A', nama: 'UAS Sampiran', tempat: 'online di Unit Sampiran', slot: [{ tanggal: '2026-12-01', rombel: [] }], rombel: null, unit: null, minggu: null }];
    sama(g.mgLiburPm_({ idRombel: 'R1', unit: '' }, '2026-12-01').nama, 'diganti ujian UAS Sampiran (online di Unit Sampiran)');
  } finally { g.ubPetaUnit_ = asli; g.MG_LIBUR_ = null; }
});

// v1.88.1: kirim jawaban - Materi dibaca sekali, Jawaban dicari lewat kolom D..G, kiriman ganda ditunggu
function siapKirimJawaban() {
  const H = g.CONFIG.HEADERS.MATERI;
  const baris = (id, jenis, kunci) => H.map((h) => ({ 'ID Materi': id, 'ID Mapel': 'MP1', 'Jenis': jenis, 'Judul': 'J-' + id, 'Status': 'Aktif',
    'Kunci Jawaban (A/B/C/D/E)': kunci || '', 'Poin': 100, 'Sesi': '' }[h] ?? ''));
  const hit = { materi: 0, jawabanSemua: 0, utuh: 0 };
  const mv = [H.slice(), baris('M-D', 'Diskusi'), baris('M-U', 'Ujian', 'B')];
  mv[1][H.indexOf('Konten/Instruksi')] = 'isi diskusi';
  const materi = {
    getDataRange: () => { hit.materi++; hit.utuh++; return { getValues: () => mv.map((b) => b.slice()) }; },
    getLastRow: () => mv.length, getLastColumn: () => H.length,
    getRange: (r, c, nr, nc) => {
      if (r === 1 && c === 1 && nr === mv.length) hit.materi++;
      if (c <= H.indexOf('Konten/Instruksi') + 1 && c + (nc || 1) - 1 >= H.indexOf('Konten/Instruksi') + 1 && (nr || 1) > 1) hit.utuh++;
      return { getValues: () => mv.slice(r - 1, r - 1 + (nr || 1)).map((b) => b.slice(c - 1, c - 1 + (nc || 1))), getValue: () => mv[r - 1][c - 1] };
    },
  };
  const jv = [g.CONFIG.HEADERS.JAWABAN.slice(), ['R0', 'MP1', 'X', 'M-D', 'J', 'Diskusi', 'Lain', 'teks', '', new Date()]];
  const jawaban = {
    v: jv,
    getDataRange: () => { hit.jawabanSemua++; return { getValues: () => jv.map((b) => b.slice()) }; },
    getLastRow: () => jv.length,
    appendRow: (r) => jv.push(r.slice()),
    getRange: (r, c, nr, nc) => ({
      getValues: () => jv.slice(r - 1, r - 1 + nr).map((b) => b.slice(c - 1, c - 1 + nc)),
      getValue: () => jv[r - 1][c - 1],
      setValues: (xs) => { xs.forEach((x, i) => { jv[r - 1 + i] = x.slice(); }); },
    }),
  };
  g.getSheet = (n) => (n === g.CONFIG.SHEETS.MATERI ? materi : n === g.CONFIG.SHEETS.JAWABAN ? jawaban : { getDataRange: () => ({ getValues: () => [[]] }) });
  g.getSheetMentah_ = g.getSheet;
  g.getSheetData = (n) => g.getSheet(n).getDataRange().getValues();   // tes lain mengganti getSheetData tanpa memulihkan
  g.taGerbang_ = (idMapel, idMateri) => { g.getMateriById_(idMateri); return ''; };
  g.ndAlasanTolak_ = () => '';
  g.getNamaMapel_ = () => 'Mapel 1';
  g.cekKodeAksesSiswa_ = () => true;
  g.draftHapus_ = () => {}; g.catat_ = () => {}; g.nvTulis_ = () => {}; g.mapelAktifSemua_ = () => [];
  return { hit, jv };
}
tes('waSubmitJawaban: Materi dibaca sekali, Jawaban tidak dibaca utuh, kirim ulang menimpa baris yang sama', () => {
  const asli = ['getSheet', 'getSheetMentah_', 'getSheetData', 'taGerbang_', 'ndAlasanTolak_', 'getNamaMapel_', 'cekKodeAksesSiswa_', 'draftHapus_', 'catat_', 'nvTulis_', 'mapelAktifSemua_']
    .reduce((o, k) => { o[k] = g[k]; return o; }, {});
  try {
    const { hit, jv } = siapKirimJawaban();
    const p = { idRombel: 'R1', idMapel: 'MP1', idMateri: 'M-D', nama: 'Ani', jawaban: 'tanggapan pertama' };
    const a = g.waSubmitJawaban(p);
    sama([a.sukses, a.pesan, jv.length, hit.materi, hit.jawabanSemua], [true, 'Jawaban terkirim.', 3, 1, 0], 'kirim pertama');
    sama(g.MATERI_MEMO_, null, 'memo dilepas');
    sama(hit.utuh, 0, 'kolom Konten tidak pernah dibaca utuh');
    sama(g.getMateriById_('M-D').row[g.materiCols_().konten - 1], 'isi diskusi', 'Konten baris yang dicari tetap terisi');
    const waktu1 = jv[2][9];
    const b = g.waSubmitJawaban(Object.assign({}, p, { jawaban: 'tanggapan diperbaiki' }));
    sama([b.sukses, b.pesan, jv.length, jv[2][7], jv[2][9] === waktu1, jv[1][6]], [true, 'Jawaban diperbarui.', 3, 'tanggapan diperbaiki', true, 'Lain'], 'kirim ulang');
    sama([hit.materi, hit.jawabanSemua], [3, 0], 'tetap sekali per kiriman (1 tambahan dari pemeriksaan Konten di atas)');
    const c = g.waSubmitJawaban({ idRombel: 'R1', idMapel: 'MP1', idMateri: 'M-U', nama: 'Ani', jawaban: 'b', kodeAkses: 'X' });
    sama([c.sukses, c.nilai, jv.length, jv[3][7]], [true, 100, 4, 'B'], 'ujian pilihan ganda');
    sama(g.getMateriById_('M-D') !== null && hit.materi === 5, true, 'di luar kiriman tanpa memo');
  } finally { Object.assign(g, asli); g.MATERI_MEMO_ = null; }
});
tes('waSubmitJawaban: kiriman ganda siswa yang sama menunggu kiriman pertama, lalu menimpa (tidak dobel)', () => {
  const asli = ['getSheet', 'getSheetMentah_', 'getSheetData', 'taGerbang_', 'ndAlasanTolak_', 'getNamaMapel_', 'cekKodeAksesSiswa_', 'draftHapus_', 'catat_', 'nvTulis_', 'mapelAktifSemua_']
    .reduce((o, k) => { o[k] = g[k]; return o; }, {});
  const tidur = g.Utilities.sleep;
  try {
    const { jv } = siapKirimJawaban();
    const p = { idRombel: 'R1', idMapel: 'MP1', idMateri: 'M-D', nama: 'Budi', jawaban: 'satu' };
    g.waSubmitJawaban(p);
    const kk = 'sbm|M-D|Budi';
    cache.put(kk, '1');   // seolah kiriman pertama masih berjalan
    let tunggu = 0;
    g.Utilities.sleep = () => { tunggu++; if (tunggu === 2) cache.remove(kk); };
    const b = g.waSubmitJawaban(Object.assign({}, p, { jawaban: 'dua' }));
    sama([b.pesan, tunggu, jv.length, jv[2][7], cache.get(kk)], ['Jawaban diperbarui.', 2, 3, 'dua', null]);
  } finally { Object.assign(g, asli); g.Utilities.sleep = tidur; g.MATERI_MEMO_ = null; }
});

// v1.88.2: cache notifikasi lebih lama, tetapi isi cache disaring ulang dengan waktu sekarang
tes('bcAktif_: dari cache, broadcast yang sudah habis masa berlakunya tidak ikut', () => {
  const asli = g.bcBacaSemua_;
  try {
    const now = Date.now();
    let baca = 0;
    g.bcBacaSemua_ = () => { baca++; return [
      { id: 'A', status: 'Aktif', waktuMs: now - 1000, berlakuMs: now + 300, judul: 'a', sasaran: {} },
      { id: 'B', status: 'Aktif', waktuMs: now - 2000, berlakuMs: now + 86400000, judul: 'b', sasaran: {} },
    ]; };
    cache.remove(g.BC.CACHE);
    sama(g.bcAktif_().map((b) => b.id), ['A', 'B'], 'baca sheet');
    // A dibuat kedaluwarsa di dalam cache -> tidak boleh ikut walau sheet tidak dibaca ulang
    const isi = JSON.parse(cache.get(g.BC.CACHE)); isi[0].berlakuMs = now - 1; cache.put(g.BC.CACHE, JSON.stringify(isi));
    sama([g.bcAktif_().map((b) => b.id), baca], [['B'], 1], 'dari cache, tersaring');
    g.bcLupakan_();
    g.bcAktif_();
    sama(baca, 2, 'bcLupakan_ memaksa baca ulang');
  } finally { g.bcBacaSemua_ = asli; cache.remove(g.BC.CACHE); }
});
tes('npAktif_: dari cache, kejadian lebih lama dari HARI_TAMPIL tidak ikut', () => {
  const asli = g.npBaca_;
  try {
    const now = Date.now();
    let baca = 0;
    g.npBaca_ = () => { baca++; return [{ id: 'N1', ms: now - 1000 }, { id: 'N2', ms: now - 2000 }]; };
    cache.remove(g.NP.CACHE);
    sama(g.npAktif_().map((e) => e.id), ['N1', 'N2']);
    const isi = JSON.parse(cache.get(g.NP.CACHE)); isi[1].ms = now - (g.NP.HARI_TAMPIL + 1) * 86400000; cache.put(g.NP.CACHE, JSON.stringify(isi));
    sama([g.npAktif_().map((e) => e.id), baca], [['N1'], 1]);
  } finally { g.npBaca_ = asli; cache.remove(g.NP.CACHE); }
});
tes('pinStatusCepat_: cache dipakai di hari yang sama, dihitung ulang saat ganti hari / cache lama', () => {
  const asli = { pinStatus_: g.pinStatus_, absHariIni_: g.absHariIni_ };
  try {
    let hitung = 0, hari = '2026-11-16';
    g.pinStatus_ = () => { hitung++; return { perlu: true, sisaHari: hitung }; };
    g.absHariIni_ = () => hari;
    const ck = g.PIN.CK_STATUS + g.pinCacheId_(g.normNama_('Ani') + '|R1');
    cache.put(ck, JSON.stringify({ perlu: false }));   // format lama (tanpa tanggal) -> diabaikan
    sama([g.pinStatusCepat_('Ani', 'R1').sisaHari, g.pinStatusCepat_('Ani', 'R1').sisaHari, hitung], [1, 1, 1], 'hari sama');
    hari = '2026-11-17';
    sama([g.pinStatusCepat_('Ani', 'R1').sisaHari, hitung], [2, 2], 'ganti hari');
    cache.remove(ck);
  } finally { Object.assign(g, asli); }
});

// v1.88.2: edit langsung di spreadsheet membuang cache terkait
tes('onEdit: edit langsung di tab Pengguna/Broadcast/Notif/PIN/Perangkat membuang cache terkait', () => {
  const asli = g.perfHapusCache_;
  try {
    const ev = (nama, baris, isi) => ({ range: {
      getRow: () => baris, getLastRow: () => baris + isi.length - 1,
      getSheet: () => ({ getName: () => nama, getRange: (r, c, n, m) => ({ getValues: () => isi.slice(0, n).map((x) => x.slice(c - 1, c - 1 + m)) }) }),
    } });
    let hapus = 0;
    g.perfHapusCache_ = () => { hapus++; };
    sama([g.edlBuangCache_(ev('Pengguna', 3, [['U1']])), hapus], ['pengguna', 1]);
    cache.put(g.BC.CACHE, '[]'); cache.put(g.NP.CACHE, '[]');
    sama([g.edlBuangCache_(ev(g.BC.SH, 2, [['x']])), cache.get(g.BC.CACHE)], ['broadcast', null]);
    sama([g.edlBuangCache_(ev(g.NP.TAB, 2, [['x']])), cache.get(g.NP.CACHE)], ['notif', null]);
    const kPin = g.PIN.CK_STATUS + g.pinCacheId_(g.normNama_('Ani Lestari') + '|ROM-C10');
    cache.put(kPin, 'x'); cache.put(g.PIN.CK_PETA, 'x');
    sama([g.edlBuangCache_(ev(g.PIN.SHEET, 5, [['K', 'Ani Lestari', 'ROM-C10']])), cache.get(kPin), cache.get(g.PIN.CK_PETA)], ['pin', null, null]);
    const kunciPr = 'P'.repeat(70);
    cache.put('pn_' + kunciPr.slice(0, 60), 'x');
    sama([g.edlBuangCache_(ev(g.BC.SH_PR, 4, [[kunciPr]])), cache.get('pn_' + kunciPr.slice(0, 60))], ['perangkat', null]);
    sama([g.edlBuangCache_(ev('Siswa', 2, [['x']])), g.edlBuangCache_({}), hapus], ['', '', 1], 'tab lain / tanpa range');
    g.onEdit(null);   // tidak boleh melempar galat
  } finally { g.perfHapusCache_ = asli; }
});

// v1.88.3: cache beranda bertanda (versi data + tanggal + tambahan)
tes('brdCacheBaca_: hanya dipakai bila versi data, tanggal, dan tambahan masih sama', () => {
  const asli = g.absHariIni_;
  try {
    let hari = '2026-11-16';
    g.absHariIni_ = () => hari;
    const k = 'brds_tes';
    const t1 = g.brdTanda_('x');
    g.brdCacheTulis_(cache, k, t1, { kartu: [1] }, 1800);
    sama(g.brdCacheBaca_(cache, k, g.brdTanda_('x')), { kartu: [1] }, 'tanda sama');
    sama(g.brdCacheBaca_(cache, k, g.brdTanda_('y')), null, 'tambahan beda (jawaban baru)');
    g.perfGantiVersi_();
    const lalu = Date.now(); while (Date.now() === lalu) { /* versi berbasis milidetik */ }
    g.perfGantiVersi_();
    sama(g.brdCacheBaca_(cache, k, g.brdTanda_('x')), null, 'versi data berganti');
    g.brdCacheTulis_(cache, k, g.brdTanda_('x'), { kartu: [2] }, 1800);
    hari = '2026-11-17';
    sama(g.brdCacheBaca_(cache, k, g.brdTanda_('x')), null, 'ganti hari');
    cache.put(k, JSON.stringify({ kartu: [9] }));   // format lama (tanpa tanda)
    sama(g.brdCacheBaca_(cache, k, g.brdTanda_('x')), null, 'format lama diabaikan');
    cache.put(g.brdKunciSiswa_('R1', 'Ani'), 'x');
    g.brdLupakanSiswa_('R1', 'ani ');
    sama(cache.get(g.brdKunciSiswa_('R1', 'Ani')), null, 'kirim jawaban membuang beranda siswa itu');
  } finally { g.absHariIni_ = asli; }
});

// v1.88.4: memo baca sheet per permintaan baca
tes('getSheetData: memo per permintaan baca - sekali baca, salinan terpisah, getSheet membuang memo, fungsi tulis tanpa memo', () => {
  const simpan = { getSheet: g.getSheet, getSheetData: g.getSheetData, getSheetMentah_: g.getSheetMentah_, SpreadsheetApp: g.SpreadsheetApp };
  try {
    vm.runInContext(fs.readFileSync(path.join(dir, 'SheetUtils.gs'), 'utf8'), konteks);   // fungsi asli (tes lain menggantinya)
    let baca = 0;
    const isi = [['ID', 'Nama'], ['R1', 'Ani']];
    const lembar = { getDataRange: () => { baca++; return { getValues: () => isi.map((r) => r.slice()) }; } };
    g.SpreadsheetApp = { getActiveSpreadsheet: () => ({ getSheetByName: () => lembar }) };
    g.SHEET_MEMO_ = null;
    g.getSheetData('Siswa'); g.getSheetData('Siswa');
    sama(baca, 2, 'tanpa memo: dibaca tiap kali');
    g.SHEET_MEMO_ = {};
    const a = g.getSheetData('Siswa');
    a[1][1] = 'DIUBAH';
    const b = g.getSheetData('Siswa');
    sama([baca, b[1][1]], [3, 'Ani'], 'memo: sekali baca, salinan terpisah');
    g.getSheet('Siswa');
    g.getSheetData('Siswa');
    sama(baca, 4, 'getSheet (jalur tulis) membuang memo');
    sama([g.memoBolehFn_('waSiswaBeranda'), g.memoBolehFn_('waGetMateri'), g.memoBolehFn_('waStafRuangCek')], [true, true, true], 'fungsi baca');
    sama([g.memoBolehFn_('waSubmitJawaban'), g.memoBolehFn_('waAdminSimpanPengguna'), g.memoBolehFn_('waStafAbsenWbCatat'), g.memoBolehFn_('waStafMasaTetapkan'), g.memoBolehFn_('')],
      [false, false, false, false, false], 'fungsi tulis');
  } finally { g.SHEET_MEMO_ = null; Object.assign(g, simpan); }
});

// v1.88.5: daftar materi siswa - Konten dibaca hanya untuk rentang baris mapel itu
tes('getMateriAktifUntukMapel_: Konten tepat per baris, kolom Konten tidak dibaca utuh', () => {
  const simpan = { getSheet: g.getSheet, getSheetMentah_: g.getSheetMentah_, getSheetData: g.getSheetData, hitungJumlahSoalUjian_: g.hitungJumlahSoalUjian_ };
  try {
    const H = g.CONFIG.HEADERS.MATERI, ik = H.indexOf('Konten/Instruksi');
    const baris = (id, mp, jenis, konten, status) => H.map((h) => ({ 'ID Materi': id, 'ID Mapel': mp, 'Jenis': jenis, 'Judul': 'J-' + id, 'Konten/Instruksi': konten, 'Status': status || 'Aktif', 'Sesi': 'Sesi 1' }[h] ?? ''));
    const mv = [H.slice(), baris('A1', 'MA', 'Materi', 'isi A1'), baris('B1', 'MB', 'Materi', 'isi B1'), baris('B2', 'MB', 'Diskusi', 'isi B2'),
      baris('B3', 'MB', 'Materi', 'isi B3', 'Draft'), baris('B4', 'MB', 'Materi', 'isi B4'), baris('C1', 'MC', 'Materi', 'isi C1')];
    const bacaKonten = [];
    const lembar = {
      getLastRow: () => mv.length, getLastColumn: () => H.length,
      getDataRange: () => { throw new Error('tidak boleh membaca seluruh sheet'); },
      getRange: (r, c, nr, nc) => {
        nr = nr || 1; nc = nc || 1;
        if (c <= ik + 1 && c + nc - 1 >= ik + 1) bacaKonten.push([r, nr]);
        return { getValues: () => mv.slice(r - 1, r - 1 + nr).map((b) => b.slice(c - 1, c - 1 + nc)), setValue() { throw new Error('tidak boleh menulis'); } };
      },
    };
    g.getSheet = g.getSheetMentah_ = () => lembar;
    g.hitungJumlahSoalUjian_ = () => 0;
    const d = g.getMateriAktifUntukMapel_('MB');
    sama(d.map((x) => [x.id, x.konten]), [['B1', 'isi B1'], ['B2', 'isi B2'], ['B4', 'isi B4']], 'konten tepat, Draft dilewati');
    sama(bacaKonten, [[3, 4]], 'Konten dibaca sekali, hanya baris 3..6 (mapel MB)');
    sama(g.materiTanpaKonten_()[0][ik], 'Konten/Instruksi', 'judul kolom Konten tetap ada');
    sama(g.materiTanpaKonten_()[1][ik], '', 'sel Konten dikosongkan');
  } finally { Object.assign(g, simpan); }
});

// v1.88.6: cache besar bertanda versi (daftar materi per mapel)
tes('perfCacheBesar_: dipakai ulang, dipecah bila besar, dihitung ulang saat versi data berganti, objek baru tiap panggilan', () => {
  let hitung = 0;
  const besar = { isi: 'x'.repeat(120000), daftar: [{ id: 'M1', konten: 'é'.repeat(10) }] };
  const f = () => { hitung++; return JSON.parse(JSON.stringify(besar)); };
  g.perfGantiVersi_();
  const a = g.perfCacheBesar_('tes|besar', 900, f);
  const b = g.perfCacheBesar_('tes|besar', 900, f);
  sama([hitung, b.isi.length, b.daftar[0].konten, a !== b], [1, 120000, 'é'.repeat(10), true], 'dipakai ulang & utuh');
  b.daftar[0].id = 'DIUBAH';
  sama(g.perfCacheBesar_('tes|besar', 900, f).daftar[0].id, 'M1', 'perubahan pemanggil tidak memengaruhi cache');
  const kunciPecahan = [...cache._peta.keys()].filter((k) => k.startsWith('db|tes|besar|') && /\|\d+$/.test(k));
  sama(kunciPecahan.length >= 3, true, 'dipecah beberapa bagian');
  const lalu = Date.now(); while (Date.now() === lalu) { /* versi berbasis milidetik */ }
  g.perfGantiVersi_();
  g.perfCacheBesar_('tes|besar', 900, f);
  sama(hitung, 2, 'versi berganti -> dihitung ulang');
  // satu pecahan hilang -> dihitung ulang, bukan data rusak
  const k0 = 'db|tes|besar|' + g.perfVersiData_() + '|1';
  cache.remove(k0);
  sama([g.perfCacheBesar_('tes|besar', 900, f).isi.length, hitung], [120000, 3], 'pecahan hilang');
});

// v1.88.7: log aktivitas ditulis dengan satu appendRow, nilai tetap teks apa adanya
tes('catat_: satu appendRow, nilai berawalan apostrof (teks), mode lihat tidak mencatat', () => {
  const simpan = { catat_: g.catat_, pastikanSheetAktivitas_: g.pastikanSheetAktivitas_ };
  try {
    vm.runInContext(fs.readFileSync(path.join(dir, 'Aktivitas.gs'), 'utf8'), konteks);   // catat_ asli (tes lain menggantinya)
    const tulis = [];
    const lembar = { appendRow: (r) => tulis.push(r), getLastRow() { throw new Error('tidak perlu getLastRow'); }, getRange() { throw new Error('tidak perlu getRange'); } };
    g.pastikanSheetAktivitas_ = () => lembar;
    g.__INTIP = false;
    g.catat_('Siswa', 'ROM-C10', 'Ani', 'Kirim jawaban', '=HYPERLINK("x")', 'OK');
    sama(tulis.length, 1, 'satu panggilan');
    const r = tulis[0];
    sama([r.length, r[1], r[2], r[5], r[6], /^'\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2}$/.test(r[0])], [7, "'Siswa", "'ROM-C10", "'=HYPERLINK(\"x\")", "'OK", true]);
    g.catat_('Staf', '', 'B', 'x', '', 'GAGAL');
    sama([tulis[1][2], tulis[1][5], tulis[1][6]], ['', '', "'GAGAL"], 'sel kosong tetap kosong');
    g.__INTIP = true;
    g.catat_('Siswa', '', 'C', 'x', '', 'OK');
    sama(tulis.length, 2, 'mode lihat tidak mencatat');
  } finally { g.__INTIP = false; Object.assign(g, simpan); }
});

// v1.89.0: Midtrans Snap untuk pembayaran online (tiruan server Midtrans)
function siapMidtrans(statusJawab) {
  const tabel = [], panggil = [];
  const asli = ['rfAturan_', 'gwBaca_', 'gwTambah_', 'gwUbah_', 'gwCari_', 'gwSelesai_', 'catat_', 'UrlFetchApp'].reduce((o, k) => { o[k] = g[k]; return o; }, {});
  g.rfAturan_ = () => ({ gateway: { aktif: true, penyedia: 'midtrans', serverKey: 'SB-Mid-server-TES', produksi: false, dokuMasaBayar: 60 } });
  g.gwBaca_ = () => tabel.map((x, i) => Object.assign({ _baris: i + 2 }, x));
  g.gwTambah_ = (o) => tabel.push(Object.assign({}, o));
  g.gwUbah_ = (b, o) => Object.assign(tabel[b - 2], o);
  g.gwCari_ = (inv) => g.gwBaca_().filter((x) => x['INVOICE'] === String(inv))[0] || null;
  g.catat_ = () => {};
  g.gwSelesai_ = (x, bayar, kanal) => { panggil.push(['selesai', x['INVOICE'], bayar, kanal]); return { status: 'Lunas' }; };
  g.UrlFetchApp = { fetch: (url, opsi) => {
    panggil.push(['fetch', url, opsi.method, opsi.headers.Authorization, opsi.payload ? JSON.parse(opsi.payload) : null]);
    if (/snap\/v1\/transactions$/.test(url)) return { getResponseCode: () => 201, getContentText: () => JSON.stringify({ token: 't', redirect_url: 'https://app.sandbox.midtrans.com/snap/v4/redirection/t' }) };
    return { getResponseCode: () => 200, getContentText: () => JSON.stringify(statusJawab()) };
  } };
  return { tabel, panggil, pulihkan: () => Object.assign(g, asli) };
}
tes('Midtrans: buat order Snap (metode terpilih, total tetap, Basic auth), order lama dipakai ulang', () => {
  const m = siapMidtrans(() => ({}));
  try {
    const o = g.gwBuatOrder_({ jenis: 'Tagihan', ref: 'TG1', idWb: 'WB1', nama: 'Ani', uraian: 'SPP - Ani', pokok: 100000, metode: 'BCA_VA', hp: '0812-3456', oleh: 'Ani (siswa)' });
    const f = m.panggil[0];
    sama([/^https:\/\/app\.sandbox\.midtrans\.com\/snap\/v1\/transactions$/.test(f[1]), f[2], f[3]], [true, 'post', 'Basic ' + Buffer.from('SB-Mid-server-TES:').toString('base64')], 'alamat & kunci');
    sama([f[4].enabled_payments, f[4].transaction_details.gross_amount, f[4].item_details.map((i) => i.price), f[4].expiry, f[4].customer_details.phone],
      [['bca_va'], 104000, [100000, 4000], { unit: 'minute', duration: 60 }, '08123456'], 'isi Snap');
    sama([o.url, o.jumlah, o.biaya, m.tabel[0]['PENYEDIA'], m.tabel[0]['METODE']], ['https://app.sandbox.midtrans.com/snap/v4/redirection/t', 104000, 4000, 'Midtrans (sandbox)', 'BCA_VA'], 'order tercatat');
    m.tabel[0]['KADALUARSA'] = '2999-01-01 00:00';
    const o2 = g.gwBuatOrder_({ jenis: 'Tagihan', ref: 'TG1', idWb: 'WB1', nama: 'Ani', uraian: 'SPP - Ani', pokok: 100000, metode: 'BCA_VA' });
    sama([o2.lama, m.panggil.length], [true, 1], 'dipakai ulang tanpa memanggil Midtrans');
    sama(g.gwMetode_({ penyedia: 'midtrans' }).map((x) => x.grup).filter((v, i, a) => a.indexOf(v) === i), ['Virtual Account', 'QRIS & e-wallet', 'Gerai retail'], 'grup katalog');
  } finally { m.pulihkan(); }
});
tes('Midtrans: cek status - settlement diselesaikan dengan kanal katalog, expire/cancel, belum ada transaksi tetap menunggu', () => {
  let jawab = {};
  const m = siapMidtrans(() => jawab);
  try {
    m.tabel.push({ 'INVOICE': 'TAG-1', 'STATUS': 'Menunggu', 'JUMLAH': 104000, 'PENYEDIA': 'Midtrans (sandbox)', 'KADALUARSA': '2999-01-01 00:00' });
    jawab = { status_code: '404', status_message: "Transaction doesn't exist." };
    sama(g.gwPeriksa_('TAG-1').status, 'Menunggu', 'belum memilih bayar');
    sama(/api\.sandbox\.midtrans\.com\/v2\/TAG-1\/status$/.test(m.panggil[0][1]), true, 'mode sandbox mengikuti order');
    jawab = { status_code: '201', transaction_status: 'pending', order_id: 'TAG-1' };
    sama(g.gwPeriksa_('TAG-1').status, 'Menunggu', 'pending');
    jawab = { status_code: '200', transaction_status: 'settlement', order_id: 'TAG-1', gross_amount: '104000.00', payment_type: 'bank_transfer', va_numbers: [{ bank: 'bca', va_number: '1' }] };
    g.gwPeriksa_('TAG-1');
    sama(m.panggil.filter((p) => p[0] === 'selesai'), [['selesai', 'TAG-1', 104000, 'BCA_VA']], 'lunas');
    sama([g.gwMtKanal_({ payment_type: 'echannel' }), g.gwMtKanal_({ payment_type: 'qris' }), g.gwMtKanal_({ payment_type: 'cstore', store: 'indomaret' }),
      g.gwMtKanal_({ payment_type: 'bank_transfer', permata_va_number: '9' }), g.gwMtKanal_({ payment_type: 'gopay' })],
      ['ECHANNEL', 'OTHER_QRIS', 'INDOMARET', 'PERMATA_VA', 'GOPAY'], 'pemetaan kanal');
    jawab = { status_code: '407', transaction_status: 'expire', order_id: 'TAG-1' };
    sama([g.gwPeriksa_('TAG-1').status, m.tabel[0]['STATUS']], ['Kedaluwarsa', 'Kedaluwarsa'], 'expire');
    m.tabel.push({ 'INVOICE': 'TAG-2', 'STATUS': 'Menunggu', 'JUMLAH': 1000, 'PENYEDIA': 'Midtrans' });
    jawab = { status_code: '202', transaction_status: 'deny', order_id: 'TAG-2' };
    sama(g.gwPeriksa_('TAG-2').status, 'Gagal', 'deny');
    sama(/\/\/api\.midtrans\.com\//.test(m.panggil[m.panggil.length - 1][1]), true, 'order produksi diperiksa ke produksi');
  } finally { m.pulihkan(); }
});
tes('Midtrans: notifikasi - tanda tangan salah ditolak, order gateway diteruskan ke pemeriksaan status', () => {
  let jawab = { status_code: '200', transaction_status: 'settlement', order_id: 'TAG-9', gross_amount: '50000.00', payment_type: 'qris' };
  const m = siapMidtrans(() => jawab);
  try {
    m.tabel.push({ 'INVOICE': 'TAG-9', 'STATUS': 'Menunggu', 'JUMLAH': 50000, 'PENYEDIA': 'Midtrans (sandbox)' });
    const ttd = (b) => require('crypto').createHash('sha512').update(b.order_id + b.status_code + b.gross_amount + 'SB-Mid-server-TES').digest('hex');
    const body = { order_id: 'TAG-9', status_code: '200', gross_amount: '50000.00', transaction_status: 'settlement' };
    sama(g.refWebhook_(Object.assign({}, body, { signature_key: 'palsu' })).alasan, 'tanda tangan', 'palsu ditolak');
    sama(m.panggil.length, 0, 'tidak memanggil Midtrans');
    const h = g.refWebhook_(Object.assign({}, body, { signature_key: ttd(body) }));
    sama([h.status, m.panggil.filter((p) => p[0] === 'selesai')], ['Lunas', [['selesai', 'TAG-9', 50000, 'OTHER_QRIS']]], 'sah -> dikonfirmasi lalu lunas');
  } finally { m.pulihkan(); }
});

// v1.89.2: tampilan pengguna tanpa nama penyedia
tes('gwNamaKanal_ & pesan aktif: nama kanal ramah, tanpa DOKU/Midtrans', () => {
  const asli = g.rfAturan_;
  try {
    g.rfAturan_ = () => ({ gateway: { aktif: false, penyedia: 'midtrans', serverKey: '' } });
    sama([g.gwNamaKanal_({ 'PENYEDIA': 'Midtrans (sandbox)' }, 'OTHER_QRIS'), g.gwNamaKanal_({ 'PENYEDIA': 'Midtrans' }, 'ECHANNEL'),
      g.gwNamaKanal_({ 'PENYEDIA': 'DOKU' }, 'VIRTUAL_ACCOUNT_BRI'), g.gwNamaKanal_({ 'PENYEDIA': 'Midtrans' }, 'XYZ_ABC'), g.gwNamaKanal_({ 'PENYEDIA': 'DOKU' }, '')],
      ['QRIS', 'VA Mandiri', 'VA BRI', 'XYZ ABC', 'online']);
    let pesan = '';
    try { g.gwWajibAktif_(); } catch (e) { pesan = e.message; }
    sama([/belum diaktifkan/.test(pesan), /DOKU|Midtrans/.test(pesan)], [true, false], 'pesan tanpa nama penyedia');
  } finally { g.rfAturan_ = asli; }
});

// v1.90.0: Midtrans Core API -> info bayar untuk popup aplikasi (aplikasi lama tetap Snap)
tes('Midtrans Core API: aplikasi baru dapat info bayar per metode, aplikasi lama tetap halaman Snap, order dipakai ulang', () => {
  const tabel = [], panggil = [];
  const asli = ['rfAturan_', 'gwBaca_', 'gwTambah_', 'gwUbah_', 'gwCari_', 'catat_', 'UrlFetchApp', '__API_V'].reduce((o, k) => { o[k] = g[k]; return o; }, {});
  const jawab = {
    bank_transfer: (b) => ({ status_code: '201', payment_type: 'bank_transfer', expiry_time: '2099-12-31 17:00:00',
      ...(b.bank_transfer.bank === 'permata' ? { permata_va_number: '8562000001' } : { va_numbers: [{ bank: b.bank_transfer.bank, va_number: '12345' + b.bank_transfer.bank }] }) }),
    echannel: () => ({ status_code: '201', payment_type: 'echannel', biller_code: '70012', bill_key: '990011', expiry_time: '2099-12-31 17:00:00' }),
    qris: () => ({ status_code: '201', payment_type: 'qris', qr_string: '00020101021226...', actions: [{ name: 'generate-qr-code', url: 'https://api.sandbox.midtrans.com/v2/qris/x/qr-code' }] }),
    gopay: () => ({ status_code: '201', payment_type: 'gopay', actions: [{ name: 'generate-qr-code', url: 'https://q' }, { name: 'deeplink-redirect', url: 'gojek://gopay/x' }] }),
    shopeepay: () => ({ status_code: '201', payment_type: 'shopeepay', actions: [{ name: 'deeplink-redirect', url: 'https://wsa.wallet.airpay.co.id/x' }] }),
    cstore: (b) => ({ status_code: '201', payment_type: 'cstore', store: b.cstore.store, payment_code: 'KODE' + b.cstore.store }),
  };
  try {
    g.rfAturan_ = () => ({ gateway: { aktif: true, penyedia: 'midtrans', serverKey: 'SB-Mid-server-TES', produksi: false, dokuMasaBayar: 60 } });
    g.gwBaca_ = () => tabel.map((x, i) => Object.assign({ _baris: i + 2 }, x));
    g.gwTambah_ = (o) => tabel.push(Object.assign({}, o));
    g.gwUbah_ = (b, o) => Object.assign(tabel[b - 2], o);
    g.gwCari_ = (inv) => g.gwBaca_().filter((x) => x['INVOICE'] === String(inv))[0] || null;
    g.catat_ = () => {};
    g.UrlFetchApp = { fetch: (url, opsi) => {
      const b = opsi.payload ? JSON.parse(opsi.payload) : null;
      panggil.push([url, b]);
      if (/snap\/v1\/transactions$/.test(url)) return { getResponseCode: () => 201, getContentText: () => JSON.stringify({ redirect_url: 'https://snap/x' }) };
      return { getResponseCode: () => 200, getContentText: () => JSON.stringify(jawab[b.payment_type](b)) };
    } };
    const buat = (metode, ref) => g.gwBuatOrder_({ jenis: 'Tagihan', ref: ref || ('T-' + metode), idWb: 'WB1', nama: 'Ani', uraian: 'SPP - Ani', pokok: 100000, metode });
    // aplikasi lama -> Snap
    g.__API_V = '1.89.2';
    const lamaApp = buat('BCA_VA', 'T-LAMA');
    sama([lamaApp.url, lamaApp.info, /snap/.test(panggil[0][0])], ['https://snap/x', null, true], 'aplikasi lama');
    // aplikasi baru -> Core API
    g.__API_V = '1.90.0';
    const va = buat('BCA_VA');
    const pc = panggil[panggil.length - 1];
    sama([/api\.sandbox\.midtrans\.com\/v2\/charge$/.test(pc[0]), pc[1].payment_type, pc[1].bank_transfer.bank, pc[1].transaction_details.gross_amount, pc[1].custom_expiry],
      [true, 'bank_transfer', 'bca', 104000, { expiry_duration: 60, unit: 'minute' }], 'isi charge VA');
    sama([va.url, va.info.jenis, va.info.bank, va.info.nomor, va.info.total, va.kadaluarsa], ['', 'va', 'BCA', '12345bca', 104000, '2099-12-31 17:00'], 'info VA');
    sama(JSON.parse(tabel[tabel.length - 1]['INFO BAYAR']).nomor, '12345bca', 'info tersimpan');
    const n = panggil.length;
    const ulang = buat('BCA_VA');
    sama([ulang.lama, ulang.info.nomor, panggil.length], [true, '12345bca', n], 'dipakai ulang tanpa charge baru');
    sama(buat('PERMATA_VA').info.nomor, '8562000001', 'permata');
    const lain = buat('OTHER_VA');
    sama([panggil[panggil.length - 1][1].bank_transfer.bank, lain.info.antarBank], ['bni', true], 'VA bank lain lewat BNI');
    const mdr = buat('ECHANNEL').info;
    sama([mdr.jenis, mdr.kodePerusahaan, mdr.kodeBayar], ['mandiri', '70012', '990011'], 'mandiri');
    const qr = buat('OTHER_QRIS').info;
    sama([qr.jenis, qr.qr.slice(0, 6), /qr-code$/.test(qr.qrUrl)], ['qris', '000201', true], 'qris');
    const gp = buat('GOPAY').info;
    sama([gp.jenis, gp.aplikasi, gp.tautan], ['ewallet', 'GoPay', 'gojek://gopay/x'], 'gopay');
    const sp = buat('SHOPEEPAY').info;
    sama([sp.aplikasi, /airpay/.test(sp.tautan)], ['ShopeePay', true], 'shopeepay');
    const im = buat('INDOMARET').info;
    sama([im.jenis, im.gerai, im.kodeBayar], ['gerai', 'Indomaret', 'KODEindomaret'], 'indomaret');
    // aplikasi lama tidak memakai ulang order tanpa halaman
    g.__API_V = '1.89.2';
    const lama2 = buat('BCA_VA');
    sama([lama2.lama, lama2.url], [false, 'https://snap/x'], 'aplikasi lama membuat halaman baru');
  } finally { Object.assign(g, asli); }
});

// v1.90.1: Custom Transaction hanya VA dan QRIS
tes('Custom Transaction: metode bayar hanya Virtual Account dan QRIS, metode lain ditolak', () => {
  const asli = ['rfAturan_', 'gwAktif_', 'stafDariToken_', 'vcCari_', 'gwBuatOrder_'].reduce((o, k) => { o[k] = g[k]; return o; }, {});
  try {
    const gw = { aktif: true, penyedia: 'midtrans', serverKey: 'SB-x' };
    g.rfAturan_ = () => ({ gateway: gw });
    g.gwAktif_ = () => ({ aktif: true, g: gw, nama: 'Midtrans' });
    const m = g.vcMetode_(gw);
    sama(m.map((x) => x.kode), ['BCA_VA', 'BNI_VA', 'BRI_VA', 'ECHANNEL', 'PERMATA_VA', 'OTHER_VA', 'OTHER_QRIS'], 'daftar metode');
    sama(m.filter((x) => x.kode === 'OTHER_QRIS')[0].grup, 'QRIS', 'grup QRIS');
    g.stafDariToken_ = () => ({ nama: 'Fia', peran: 'Front Office' });
    g.vcCari_ = () => ({ t: {}, x: { id: 'VAC-1', status: 'Menunggu', pembayar: 'Budi', keterangan: 'Pembayaran X', pokok: 1000 } });
    let dibuat = 0;
    g.gwBuatOrder_ = () => { dibuat++; throw new Error('lanjut'); };
    let galat = '';
    try { g.waStafVaCustomBayar('T', { id: 'VAC-1', metode: 'GOPAY' }); } catch (e) { galat = e.message; }
    sama([galat, dibuat], ['Pilih metode Virtual Account atau QRIS.', 0], 'gopay ditolak');
    try { g.waStafVaCustomBayar('T', { id: 'VAC-1', metode: 'other_qris' }); } catch (e) { galat = e.message; }
    sama([galat, dibuat], ['lanjut', 1], 'qris diterima');
  } finally { Object.assign(g, asli); }
});


// v1.90.2: fungsi baca tidak lagi mengosongkan cache; riwayat jawaban di-cache per siswa
tes('perfSetelah_: fungsi baca (TANPA_HAPUS) tidak mengosongkan cache, fungsi ubah tetap', () => {
  const asli = ['perfHapusCache_', 'perfGantiVersi_'].reduce((o, k) => { o[k] = g[k]; return o; }, {});
  const aktif = g.PERF.AKTIF;
  try {
    let hapus = 0, versi = 0;
    g.perfHapusCache_ = () => { hapus++; }; g.perfGantiVersi_ = () => { versi++; };
    g.PERF.AKTIF = false;
    ['waAdminRilisStatus', 'waAdminBroadcastDaftar', 'waSimpanDraftDiskusi', 'waAdminLog', 'waLaporPindahTab', 'waStafKsAbsenStatus'].forEach((f) => g.perfSetelah_(f, 100, true));
    sama([hapus, versi], [0, 0], 'fungsi baca');
    g.perfSetelah_('waAdminSimpanPengguna', 100, true);
    g.perfSetelah_('waStafDiskusiSimpanNilai', 100, true);
    g.perfSetelah_('waStafMateriStatus', 100, true);
    g.perfSetelah_('waAdminSimpanPengguna', 100, false);
    sama([hapus, versi], [2, 1], 'fungsi ubah');
    Object.keys(g.PERF.TANPA_HAPUS).forEach((f) => { if (!/^wa/.test(f)) throw new Error('nama salah ' + f); });
  } finally { Object.assign(g, asli); g.PERF.AKTIF = aktif; }
});
tes('waGetRiwayatJawaban: hasil berat di-cache per siswa per mapel; gugur saat siswa kirim/absen atau versi data berganti', () => {
  const asli = ['getSheet', 'abRiwayatSiswa_', 'sbSaringRiwayat_', 'taDibukaUntuk_'].reduce((o, k) => { o[k] = g[k]; return o; }, {});
  try {
    let baca = 0;
    const isi = [['ID Rombel', 'ID Mapel', 'Nama Mapel', 'ID Materi', 'Judul', 'Jenis', 'Nama Siswa', 'Jawaban', 'Nilai', 'Waktu Kirim'],
      ['R1', 'MP1', 'Mat', 'M1', 'x', 'Diskusi', 'Ani', 'jawab ani', 80, '2026-11-16 10:00'],
      ['R1', 'MP1', 'Mat', 'M2', 'x', 'Diskusi', 'Budi', 'jawab budi', '', '2026-11-16 10:00']];
    g.getSheet = () => ({ getDataRange: () => ({ getValues: () => { baca++; return isi.map((r) => r.slice()); } }) });
    g.abRiwayatSiswa_ = () => ({}); g.sbSaringRiwayat_ = () => {};
    let buka = 0; g.taDibukaUntuk_ = () => { buka++; return { S1: true }; };
    const a = g.waGetRiwayatJawaban('MP1', 'Ani');
    sama([a.M1.jawaban, a.M1.nilai, !!a.M2, a.__buka.S1, typeof a.__sekarang, baca], ['jawab ani', 80, false, true, 'number', 1]);
    const b = g.waGetRiwayatJawaban('MP1', 'Ani');
    sama([b.M1.jawaban, baca, buka], ['jawab ani', 1, 2], 'kedua dari cache, sesi dibuka tetap dihitung');
    g.waGetRiwayatJawaban('MP1', 'Budi');
    sama(baca, 2, 'siswa lain dihitung sendiri');
    isi[1][7] = 'jawab ani baru';
    g.brdLupakanSiswa_('R1', 'Ani');
    sama([g.waGetRiwayatJawaban('MP1', 'Ani').M1.jawaban, baca], ['jawab ani baru', 3], 'setelah kirim');
    g.waGetRiwayatJawaban('MP1', 'Budi');
    sama(baca, 3, 'cache Budi tidak terganggu');
    g.perfGantiVersi_();
    g.waGetRiwayatJawaban('MP1', 'Budi');
    sama(baca, 4, 'versi data berganti');
  } finally { Object.assign(g, asli); }
});

// v1.92.0: nama Kepala Sekolah dari akun aktif; nama penanda tangan leger
tes('ksNamaCetak_: akun Kepala Sekolah aktif dipakai, cadangan isian KEPALA PKBM', () => {
  const asli = g.bacaPengguna_;
  try {
    const u = (nama, peran, status, kustom) => ({ id: nama, nama, peran, status: status || 'Aktif', peranKustom: kustom || '' });
    g.bacaPengguna_ = () => [u('Budi', 'Tutor'), u('Siti Aminah', 'Kepala Sekolah'), u('Lama', 'Kepala Sekolah', 'Nonaktif')];
    sama(g.ksNamaCetak_('Pak Lama'), 'Siti Aminah', 'satu akun aktif');
    g.bacaPengguna_ = () => [u('Siti Aminah', 'Kepala Sekolah'), u('Rina', 'Kepala Sekolah')];
    sama([g.ksNamaCetak_('rina'), g.ksNamaCetak_('Orang Lain')], ['Rina', 'Siti Aminah'], 'dua akun: yang sama dengan isian, lalu yang pertama');
    g.bacaPengguna_ = () => [u('Dinas X', 'Kepala Sekolah', 'Aktif', 'Dinas'), u('Budi', 'Tutor')];
    sama(g.ksNamaCetak_('Kepala Cadangan'), 'Kepala Cadangan', 'tanpa akun aktif -> cadangan');
  } finally { g.bacaPengguna_ = asli; }
});
tes('nilNamaTtd_: pengampu utama dari tutor bawaan kelas, koordinator unit dari unit yang dicetak', () => {
  const asli = ['pgoPeta_', 'pgoSemuaTutor_', 'ubUtama_', 'absPetaTutor_', 'ubPetaUnit_', 'bacaPengguna_', 'ubKoordEf_'].reduce((o, k) => { o[k] = g[k]; return o; }, {});
  try {
    g.pgoPeta_ = () => ({ 'R1|MTK': { semua: 'T1', unit: { U2: 'T2' } }, 'R1|IPA': { semua: '', unit: { U1: 'T2' } } });
    g.pgoSemuaTutor_ = () => [];
    g.ubUtama_ = () => 'U1';
    g.absPetaTutor_ = () => ({ T1: { nama: 'Ani' }, T2: { nama: 'Budi' } });
    g.ubPetaUnit_ = () => ({ U1: { id: 'U1', utama: true, koordinator: [] }, U2: { id: 'U2', utama: false, koordinator: ['P9'] } });
    g.bacaPengguna_ = () => [{ id: 'P9', nama: 'Citra' }, { id: 'KS', nama: 'Siti' }];
    g.ubKoordEf_ = (u) => (u.koordinator.length ? u.koordinator : ['KS']);
    sama(g.nilNamaTtd_('R1|MTK', ['U2']), { pengampuUtama: 'Ani', koordinatorUnit: 'Citra' });
    sama(g.nilNamaTtd_('R1|IPA', ['U1']), { pengampuUtama: 'Budi', koordinatorUnit: 'Siti' }, 'tutor unit utama; unit utama tanpa koordinator -> KS');
    sama(g.nilNamaTtd_('R1|MTK', []), { pengampuUtama: 'Ani', koordinatorUnit: '' }, 'tanpa unit');
  } finally { Object.assign(g, asli); }
});

// v1.92.1: cetak jadwal bulanan tidak menampilkan pertemuan yang ditiadakan (agenda / hari ujian masa)
tes('jadTandaiTiada_: tanggal pertemuan yang ditiadakan diberi alasan, yang lain tidak', () => {
  const asli = ['absHariIni_', 'jadBerlakuDasar_', 'agLiburPm_'].reduce((o, k) => { o[k] = g[k]; return o; }, {});
  try {
    g.absHariIni_ = () => '2026-11-21';
    g.jadBerlakuDasar_ = (x, iso) => new Date(iso + 'T00:00:00Z').getUTCDay() === 4;   // setiap Kamis
    g.agLiburPm_ = (x, iso) => (iso === '2026-12-10' ? { nama: 'diganti ujian UAS Semester 1' } : iso === '2026-12-24' ? { nama: 'Libur Natal' } : null);
    const pm = [{ id: 'P1' }];
    g.jadTandaiTiada_(pm);
    sama(pm[0].tiada, { '2026-12-10': 'diganti ujian UAS Semester 1', '2026-12-24': 'Libur Natal' });
  } finally { Object.assign(g, asli); }
});

tes('TTM selesai setelah UAS; kelas akhir mengikuti UAS/UPK yang lebih akhir; masa serentak & kalender akademik', () => {
  const asli = { ujJadwalSemua_: g.ujJadwalSemua_, nilPetaBm_: g.nilPetaBm_ };
  try {
    g.MG_AKHIR_ = null;
    g.MG_LIBUR_ = [
      { id: 'MU-1', nama: 'UAS Ganjil', jenis: 'UAS', slot: [{ tanggal: '2026-12-01', rombel: [] }, { tanggal: '2026-12-03', rombel: ['R12'] }], rombel: null, unit: null },
      { id: 'MU-2', nama: 'UPK', jenis: 'UPK', slot: [{ tanggal: '2026-12-10', rombel: [] }], rombel: { R12: true }, unit: null },
      { id: 'MU-3', nama: 'UTS', jenis: 'UTS', slot: [{ tanggal: '2026-10-01', rombel: [] }], rombel: null, unit: null },
      { id: 'MU-4', nama: 'UAS Unit S', jenis: 'UAS', slot: [{ tanggal: '2026-11-20', rombel: [] }], rombel: { R5: true }, unit: ['U-S'] }
    ];
    g.MG_AKHIR_ = { R7: { '2027-1': { tanggal: '2027-06-05', jenis: 'UAS' } } };   // UAS kalender akademik (bukan masa)
    // rombel biasa: setelah hari UAS terakhir yang berlaku untuknya
    sama(g.mgSelesaiPm_({ idRombel: 'R1', unit: '' }, '2026-12-01'), null);
    sama(g.mgSelesaiPm_({ idRombel: 'R1', unit: '' }, '2026-12-02').nama, 'pembelajaran selesai setelah UAS');
    sama(g.mgSelesaiPm_({ idRombel: 'R1', unit: '' }, '2026-11-30'), null);
    // UTS tidak menghentikan pembelajaran
    sama(g.mgSelesaiPm_({ idRombel: 'R1', unit: '' }, '2026-10-02'), null);
    // semester berikutnya mulai lagi
    sama(g.mgSelesaiPm_({ idRombel: 'R1', unit: '' }, '2027-01-04'), null);
    // kelas akhir: UPK setelah UAS -> tatap muka tetap ada sampai UPK
    sama(g.mgSelesaiPm_({ idRombel: 'R12', unit: '' }, '2026-12-08'), null);
    sama(g.mgSelesaiPm_({ idRombel: 'R12', unit: '' }, '2026-12-11').nama, 'pembelajaran selesai setelah UPK');
    // UPK sebelum UAS -> selesai setelah UAS
    g.MG_LIBUR_[1].slot = [{ tanggal: '2026-11-15', rombel: [] }];
    sama(g.mgSelesaiPm_({ idRombel: 'R12', unit: '' }, '2026-12-02'), null);   // slot UAS R12 terakhir 3 Des
    sama(g.mgSelesaiPm_({ idRombel: 'R12', unit: '' }, '2026-12-04').nama, 'pembelajaran selesai setelah UAS');
    // masa per unit: pemetaan unit lain tidak terkena, unit peserta mengikuti tanggal masa unitnya
    sama(g.mgSelesaiPm_({ idRombel: 'R5', unit: 'U-S' }, '2026-12-02').selesai, '2026-12-01');   // masa semua rombel lebih akhir
    g.MG_LIBUR_[0].rombel = { R1: true };
    sama(g.mgSelesaiPm_({ idRombel: 'R5', unit: 'U-S' }, '2026-11-23').selesai, '2026-11-20');
    sama(g.mgSelesaiPm_({ idRombel: 'R5', unit: 'U-L' }, '2026-11-23'), null);
    // kalender akademik
    sama(g.mgSelesaiPm_({ idRombel: 'R7', unit: '' }, '2027-06-05'), null);
    sama(g.mgSelesaiPm_({ idRombel: 'R7', unit: '' }, '2027-06-08').selesai, '2027-06-05');
    // peta kalender akademik dari tab Jadwal ujian: hanya UAS/UPK bukan masa, per rombel SIM, tanggal terakhir
    g.MG_AKHIR_ = null;
    g.ujJadwalSemua_ = () => [
      { idMapel: 'M1', jenis: 'UAS', tanggal: '2027-06-01', masa: '' }, { idMapel: 'M2', jenis: 'UAS', tanggal: '2027-06-04', masa: '' },
      { idMapel: 'M1', jenis: 'UTS', tanggal: '2027-06-20', masa: '' }, { idMapel: 'M2', jenis: 'UAS', tanggal: '2027-06-25', masa: 'MU-9' },
      { idMapel: 'M1', jenis: 'UAS (diganti masa)', tanggal: '2027-06-28', masa: '' }];
    g.nilPetaBm_ = () => ({ kelas: { 'R7|MTK': [{ idMapel: 'M1' }], 'R7|IPA': [{ idMapel: 'M2' }] } });
    sama(g.mgAkhirKalender_(), { R7: { '2027-1': { tanggal: '2027-06-04', jenis: 'UAS' } } });
  } finally { Object.assign(g, asli); g.MG_LIBUR_ = null; g.MG_AKHIR_ = null; }
});

tes('absensi harian: acuan sesi pertama, Tepat waktu / Terlambat (toleransi), Tidak absen pulang', () => {
  const peta = { R1: [{ mulai: '09:00', unit: '' }, { mulai: '08:00', unit: 'U-L' }, { mulai: '10:00', unit: '' }] };
  // sesi khusus unit lain diabaikan; tanpa unit siswa semua sesi dihitung
  sama(g.ahAcuanSiswa_(peta, 'R1', 'U-S', '07:00'), { jam: '09:00', dari: 'jadwal' });
  sama(g.ahAcuanSiswa_(peta, 'R1', 'U-L', '07:00').jam, '08:00');
  sama(g.ahAcuanSiswa_(peta, 'R2', 'U-S', '07:00'), { jam: '07:00', dari: 'jam buka' });   // tanpa jadwal -> jam buka
  sama(g.ahAcuanSiswa_(peta, 'R2', 'U-S', ''), null);
  const kini = { tanggal: '2026-11-21', jam: '12:00' }, ac = { jam: '09:00' };
  sama(g.ahKategori_({ status: 'Hadir', datang: '09:15', pulang: '' }, ac, '2026-11-21', kini, '16:00'), { kategori: 'Tepat waktu', telat: 0, acuan: '09:00', tanpaPulang: false });
  sama(g.ahKategori_({ status: 'Hadir', datang: '09:16', pulang: '' }, ac, '2026-11-21', kini, '16:00').telat, 16);
  sama(g.ahKategori_({ status: 'Hadir', datang: '09:16', pulang: '' }, ac, '2026-11-21', kini, '16:00').kategori, 'Terlambat');
  sama(g.ahKategori_({ status: 'Hadir', datang: '08:00', pulang: '' }, ac, '2026-11-21', kini, '16:00').kategori, 'Tepat waktu');
  // tidak absen pulang: hari sudah lewat, atau hari ini setelah jam tutup
  sama(g.ahKategori_({ status: 'Hadir', datang: '09:00', pulang: '' }, ac, '2026-11-20', kini, '16:00').tanpaPulang, true);
  sama(g.ahKategori_({ status: 'Hadir', datang: '09:00', pulang: '' }, ac, '2026-11-21', { tanggal: '2026-11-21', jam: '16:01' }, '16:00').tanpaPulang, true);
  sama(g.ahKategori_({ status: 'Hadir', datang: '09:00', pulang: '' }, ac, '2026-11-21', kini, '').tanpaPulang, false);
  sama(g.ahKategori_({ status: 'Hadir', datang: '09:00', pulang: '13:00' }, ac, '2026-11-20', kini, '16:00').tanpaPulang, false);
  // bukan Hadir / tanpa acuan
  sama(g.ahKategori_({ status: 'Izin', datang: '', pulang: '' }, ac, '2026-11-20', kini, '16:00'), { kategori: '', telat: 0, acuan: '', tanpaPulang: false });
  sama(g.ahKategori_({ status: 'Hadir', datang: '10:00', pulang: '' }, null, '2026-11-21', kini, '16:00').kategori, '');
  // pesan pindai datang
  const h = g.ahPesanKategori_({ aksi: 'datang', jam: '09:40', pesan: 'Ani (B7) datang 09:40' }, { id: 'W1', rombel: 'R1' }, '2026-11-21', { peta: peta, lab: { W1: { unit: 'U-S' } }, jamBuka: '07:00' });
  sama(h.pesan, 'Ani (B7) datang 09:40 · terlambat 40 menit (mulai 09:00)');
  sama(g.ahPesanKategori_({ aksi: 'pulang', jam: '13:00', pesan: 'x' }, { id: 'W1', rombel: 'R1' }, '2026-11-21', { peta: peta, lab: {}, jamBuka: '' }).pesan, 'x');
});

tes('data induk: warga belajar disimpan -> langsung masuk tab Siswa (login); simpan massal cukup sekali', () => {
  const asli = { siswaTambahBaru_: g.siswaTambahBaru_, ditSelaraskan_: g.ditSelaraskan_, waStafIndukSimpan: g.waStafIndukSimpan, absLupakan_: g.absLupakan_, indSkema_: g.indSkema_ };
  let n = 0;
  g.siswaTambahBaru_ = () => { n++; return 1; };
  g.ditSelaraskan_ = () => ({});
  try {
    sama(g.indSegarkan_('WARGA BELAJAR').siswa, 1);
    sama(g.indSegarkan_('ROMBEL').siswa, 0);
    sama(n, 1);
    n = 0;
    g.indSkema_ = () => ({ tab: 'WARGA BELAJAR' });
    g.absLupakan_ = () => {};
    g.waStafIndukSimpan = () => { g.indSegarkan_('WARGA BELAJAR'); return { sukses: true }; };
    const h = g.waStafIndukSimpanBanyak('t', 'wb', [{ _id: 'a' }, { _id: 'b' }, { _id: 'c' }]);
    sama([h.ok, h.siswaElearning, n, g.IND_TUNDA_SISWA_], [3, 1, 1, false]);
  } finally { Object.assign(g, asli); }
});

tes('v1.200.1: tutor ditolak menyusun materi walau nama fungsi kosong (halaman staf lama)', () => {
  const nama = ['stafDariToken_', 'mapelAktifSemua_', 'bacaEnrollment_', 'ndAdalahPengampu_', 'aiLindungi_', 'kurJagaUjian_', 'ujtTatapMuka_', 'maBaca_', 'izPetaPengguna_', 'API_FN_SAAT_INI_'], asli = {};
  nama.forEach(n => { asli[n] = g[n]; });
  let p = { id: 'P1', nama: 'T', peran: 'Tutor' };
  const pesan = f => { try { f(); return 'jalan'; } catch (e) { return String(e.message); } };
  const TOLAK = /disusun oleh Admin/;
  try {
    Object.assign(g, { stafDariToken_: () => p, mapelAktifSemua_: () => [{ idMapel: 'M1', idRombel: 'R1' }], bacaEnrollment_: () => [{ idPengguna: 'P1', idMapel: 'M1' }], ndAdalahPengampu_: () => true,
      aiLindungi_: (t, f) => f(), kurJagaUjian_: () => {}, ujtTatapMuka_: () => false, maBaca_: () => ({ baris: [{ id: 'X', idMapel: 'M1' }] }) });
    const susun = { waStafMateriSimpan: [{}], waStafMateriHapus: ['I'], waStafMateriStatus: [['I'], 'Aktif'], waStafMateriHapusMassal: [{}], waStafSoalSimpan: ['U', {}], waStafSoalHapus: ['U', 'S'], waStafKurikulumPeta: [[], {}],
      waStafKurikulumBacaan: ['r', 1, ''], waStafKurikulumSoal: [1], waStafKurikulumUbah: [1, 1, {}], waStafKurikulumHapus: [], waStafKurikulumTerbit: [[]], waStafKurikulumRakitUjian: [{}], waStafKurikulumPromptManual: [{}],
      waStafKurikulumImporManual: [[], {}], waStafAiProses: ['f', {}], waStafUjianSimpan: [{}] };
    for (const fn of ['', 'x']) for (const f of Object.keys(susun)) { g.API_FN_SAAT_INI_ = fn && f; if (!TOLAK.test(pesan(() => g[f]('tok', 'M1', ...susun[f])))) throw new Error(f + ' tidak menolak tutor (' + (fn || 'kosong') + ')'); }
    g.API_FN_SAAT_INI_ = '';
    // media ajar & Sesi Interaktif: tutor pengampu boleh lewat aplikasi maupun halaman lama; bukan pengampu ditolak
    for (const f of Object.keys(g.PGO_KARYA_)) {
      if (typeof g[f] !== 'function') throw new Error(f + ' tidak ada');
      g.API_FN_SAAT_INI_ = f; sama(g.pgoCekTutorOnline_(p), '', f);
      if (f !== 'waStafMediaAjarDaftar') sama([g.maWajibPembuat_('tok', 'M1').p.id, g.siWajibPenyusun_('tok', 'M1').p.id], ['P1', 'P1'], f);
    }
    sama(g.waStafMediaAjarDaftar('tok', 'M1').bolehBuat, true);
    g.API_FN_SAAT_INI_ = 'waStafRuangKirim'; sama(g.ruangStaf_('tok', 'MAPEL:M1').kunci, 'MAPEL:M1', 'chat kelas mapel sendiri');
    sama(/tidak/.test(pesan(() => g.ruangStaf_('tok', 'MAPEL:M9'))), true, 'chat mapel lain ditolak');
    sama(g.maCari_('tok', 'X').r.p.id, 'P1');
    g.ndAdalahPengampu_ = () => false;
    sama([/tutor pengampu/.test(pesan(() => g.maCari_('tok', 'X'))), /tutor pengampu/.test(pesan(() => g.siWajibPenyusun_('tok', 'M1'))), g.waStafMediaAjarDaftar('tok', 'M1').bolehBuat], [true, true, false]);
    g.ndAdalahPengampu_ = () => true; g.API_FN_SAAT_INI_ = '';
    sama(g.wajibMapel_('tok', 'M1').m.idMapel, 'M1', 'melihat tetap boleh');
    // penyusun tidak terpengaruh
    ['Admin', 'Kepala Sekolah', 'Koordinator Kurikulum'].forEach(r => { p = { id: 'P2', peran: r }; g.API_FN_SAAT_INI_ = 'waStafMateriSimpan'; sama(pesan(() => g.waStafMateriSimpan('tok', 'M1', {})), 'Judul wajib diisi.', r); });
    // RPP mengikuti tingkat izin
    p = { id: 'P1', peran: 'Tutor' }; g.API_FN_SAAT_INI_ = '';
    g.izPetaPengguna_ = () => ({ rpp: 'lihat' });
    sama([g.rppAkses_('tok', 'M1').ubah, /hanya dapat melihat RPP/.test(pesan(() => g.rppAkses_('tok', 'M1', true)))], [false, true]);
    g.izPetaPengguna_ = () => ({ rpp: 'ubah' }); sama(g.rppAkses_('tok', 'M1', true).ubah, true);
  } finally { Object.assign(g, asli); }
});

tes('v1.200.1: setiap fungsi berbasis mapel dikenali sebagai baca, nilai, atau susun', () => {
  const fs = require('fs'), dir = require('path').join(__dirname, '..', 'apps_script'), F = {};
  fs.readdirSync(dir).filter(f => f.endsWith('.gs')).forEach(f => {
    for (const m of fs.readFileSync(require('path').join(dir, f), 'utf8').replace(/\r\n/g, '\n').matchAll(/^function (\w+)\([^)]*\)\s*\{(?:(.*)\}\s*(?:\/\/.*)?$|([\s\S]*?)^\})/gm)) F[m[1]] = m[2] || m[3] || '';
  });
  const pakai = (n, cari, lihat) => {
    if (!F[n] || lihat[n]) return false; lihat[n] = 1;
    return [...F[n].matchAll(/\b(\w+_)\(/g)].some(m => m[1] === cari || (/token/.test(F[n]) && m[1] !== 'wajibSusun_' && pakai(m[1], cari, lihat)));
  };
  const lolos = Object.keys(F).filter(n => /^waStaf/.test(n) && pakai(n, 'wajibMapel_', {}) && !g.PIMPINAN_BACA_[n] && !g.PGO_NILAI_[n] && !g.PGO_KARYA_[n]);
  sama(lolos, [], 'pakai wajibSusun_ untuk penyusun, atau daftarkan sebagai baca/nilai');
});

tes('v1.200.1: tutor lolos di semua templat nilai diskusi dan ujian', () => {
  const nama = ['izData_', 'mapelAktifSemua_', 'bacaEnrollment_', 'stafDariToken_', 'ndBolehNilai_', 'API_FN_SAAT_INI_', '__API_FN', '__IZN_OK', '__IZN_PROKSI'], asli = {};
  nama.forEach(n => { asli[n] = g[n]; });
  const p = { id: 'P1', nama: 'T', peran: 'Tutor' };
  try {
    Object.assign(g, { izData_: () => ({ peran: {}, izin: {} }), mapelAktifSemua_: () => [{ idMapel: 'M1' }], bacaEnrollment_: () => [{ idPengguna: 'P1', idMapel: 'M1' }], stafDariToken_: () => p, ndBolehNilai_: () => true });
    const fn = ['DiskusiTemplatKelas', 'DiskusiTemplatUnduh', 'DiskusiTemplatUnduhRombel', 'DiskusiTemplatPratinjau', 'DiskusiTemplatTerapkan', 'DiskusiSiswaDaftar', 'DiskusiSiswaUnduh', 'DiskusiSiswaPratinjau', 'DiskusiSiswaTerapkan',
      'DiskusiRombelUnduh', 'DiskusiRombelPratinjau', 'DiskusiRombelTerapkan', 'NilaiFormat', 'NilaiFormatRombel', 'NilaiUnggahPratinjau', 'NilaiUnggahTerapkan', 'NilaiSiswaDaftar', 'NilaiSiswaFormat', 'NilaiSiswaPratinjau',
      'NilaiSiswaTerapkan', 'NilaiLegerFormat', 'NilaiLegerPratinjau', 'NilaiLegerTerapkan'].map(x => 'waStaf' + x);
    fn.forEach(f => {
      if (typeof g[f] !== 'function') throw new Error(f + ' tidak ada');
      g.API_FN_SAAT_INI_ = f; g.__API_FN = f; g.__IZN_OK = '';
      g.izPeriksa_(p);   // melempar bila izin fitur menolak
    });
    ['waStafDiskusiTemplatUnduh', 'waStafDiskusiTemplatPratinjau', 'waStafDiskusiTemplatTerapkan'].forEach(f => { g.API_FN_SAAT_INI_ = f; sama(g.wajibPengampu_('tok', 'M1').p.id, 'P1', f); });
    sama(g.nilPeran_(p).input, true, 'templat nilai ujian');
    g.ndBolehNilai_ = () => false;   // bukan pengampunya -> tetap ditolak
    let e = ''; try { g.wajibPengampu_('tok', 'M1'); } catch (x) { e = x.message; } sama(/tutor pengampu/.test(e), true);
  } finally { Object.assign(g, asli); }
});

tes('v1.200.0: tulisan lewat jalur mana pun menandai semua salinan terkait sekali per permintaan', () => {
  const nama = ['itsTandai_', 'nsbTandai_', 'bljRpc_', 'pmlCatatGalat_', 'bljKunci_', 'bljKotor_', 'perfGantiVersi_', 'CacheService'], asli = {};
  nama.forEach(n => { asli[n] = g[n]; });
  let its = 0, nsb = 0, kotor = 0, versi = 0, jawab = { kode: 200, data: [{ ok: true }] }, tanda = [];
  const c = {};
  const flush = (...a) => { its = nsb = kotor = versi = 0; tanda = []; g.salSesudah_(...a); return tanda[0] || null; };
  const urut = a => [...a].sort();
  try {
    Object.assign(g, { itsTandai_: () => { its++; }, nsbTandai_: () => { nsb++; }, pmlCatatGalat_: () => {}, bljKunci_: () => 'k', bljKotor_: () => { kotor++; }, perfGantiVersi_: () => { versi++; },
      CacheService: { getScriptCache: () => ({ get: k => c[k] || null, put: (k, v) => { c[k] = v; }, remove: k => { delete c[k]; } }) },
      bljRpc_: (f, d) => { if (f === 'salinan_tandai') { tanda.push(d); return { kode: 200, data: { siswa: d.p_identitas ? ['ani'] : [] } }; } return jawab; } });
    flush();
    sama(flush(), null, 'tanpa tulisan: tidak ada penanda');
    // pendaftaran dari form pemutakhiran (jalur yang dulu lolos)
    for (let i = 0; i < 5; i++) g.wbuKirimOp_([{ aksi: 'tambah', id: 'WB-1A', isi: { nama: 'Ani Budi', nik: '3201000000000001', id_rombel: 'ROM-A2' } }]);
    let d = flush(false, 'waAdminImporPemutakhiranCalon', ['tok-1', { baris: 3 }]);
    sama([its, nsb, tanda.length], [1, 1, 1], 'banyak tulisan = satu penanda');
    sama(urut(d.p_teks), ['ROM-A2', 'WB-1A'], 'hanya ID; NIK, nama, dan token tidak ikut');
    sama([d.p_beranda, d.p_identitas, urut(d.p_tugas)], [true, true, ['bdn', 'induk', 'materi']]);
    ['stafBeranda', 'dasbor', 'kartu', 'kelayakan', 'masaStaf'].forEach(j => sama(d.p_jenis.includes(j), true, j));
    sama(JSON.parse(c[g.BRS.KOTOR]), ['ani'], 'siswa terdampak dihitung ulang');
    sama(flush(), null, 'tanda tidak terbawa ke permintaan berikutnya');
    g.in2KirimOp_([{ tabel: 'enroll', id: 'E-1', isi: { aktif: false } }]); d = flush();
    sama([its, nsb, d.p_semua, d.p_jenis.includes('stafProfil'), d.p_jenis.includes('bdn'), versi, kotor], [1, 1, true, true, true, 1, 1]);
    // pembayaran (webhook, tanpa nama fungsi): hanya siswa itu
    g.in2KirimOp_([{ tabel: 'trx', id: 'TRX-9', isi: { wb: 'WB-2B', jumlah: 50000 } }], true); d = flush(false, '');
    sama([its, nsb, d.p_beranda, d.p_identitas, d.p_semua, d.p_tugas, kotor, d.p_jenis], [0, 0, true, false, false, ['belajar'], 0, ['stafBeranda']]);
    sama([urut(d.p_teks), versi], [['TRX-9', 'WB-2B'], 0], 'snapshot materi tidak ikut basi');
    // ujian siswa: tidak menandai salinan umum
    ['pcu', 'ujh', 'ujk', 'plu', 'nil'].forEach(t => g.in2KirimOp_([{ tabel: t, id: 'X-1', isi: {} }]));
    sama([flush(false, 'waKirimUjian', ['tok']), its, nsb, versi], [null, 0, 0, 0]);
    g.brsKotor_('ROM-A2', 'Ani  Budi'); d = flush();
    sama([d.p_siswa, d.p_sesi, d.p_jenis], [['ani budi'], [], ['stafBeranda']]);
    g.brsKotor_('ROM-A2', 'Ani Budi', true); g.brsKotor_('ROM-A2', 'Ani Budi'); sama(flush().p_sesi, ['ani budi'], 'PIN/profil');
    g.in2KirimOp_([{ tabel: 'sis', id: 'rom-a2|ani budi', isi: { kontak: '0812' } }]); d = flush(); sama([d.p_sesi, d.p_semua, d.p_teks], [['ani budi'], false, []], 'akun siswa: hanya siswa itu');
    // nilai oleh staf
    g.in2KirimOp_([{ tabel: 'nil', id: 'N-1', isi: { wb: 'WB-1A' } }]); d = flush(false, 'waStafNilaiInput', ['tok', {}]);
    sama([nsb, d.p_jenis.includes('pencapaian')], [1, true]);
    g.salNilaiStaf_(); g.in2KirimOp_([{ tabel: 'nil', id: 'N-1', isi: {} }]); d = flush();
    sama([nsb, d.p_jenis.includes('pencapaian')], [0, true], 'antrean nl_input: salinan nilai dihitung ulang sendiri');
    // penyimpanan langsung ke Spreadsheet dikenali dari nama fungsi
    d = flush(false, 'waStafBukaSesi', ['tok', 'MP-MTK-A2', { siswa: 'Ani' }]); sama([d.p_teks, d.p_tugas.includes('induk'), versi], [['MP-MTK-A2'], true, 1]);
    d = flush(false, 'waStafMateriStatus', ['tok', 'MP-MTK-A2', 'MT-1']); sama([d.p_beranda, d.p_tugas.includes('materi')], [true, false], 'materi mapel itu sudah dikirim');
    sama(flush(false, 'waStafKurikulumImporManual', ['tok', {}]).p_tugas.includes('materi'), true);
    ['waStafLogin', 'waStafRaporPdf', 'waStafMasaRinci', 'waStafDiskusiTemplatPratinjau', 'waAdminDapodikPratinjau', 'waSiswaBeranda', 'waSimpanDraftDiskusi'].forEach(f => sama(flush(false, f, ['tok']), null, f));
    // gagal tersimpan / antrean Data Induk
    g.wbuKirimOp_([{ aksi: 'ubah', id: 'WB-1' }]); flush(true); sama([its, nsb], [0, 1], 'daftar sudah diperbarui Supabase');
    jawab = { kode: 500 };
    try { g.wbuKirimOp_([{ aksi: 'ubah', id: 'WB-1' }]); } catch (e) {}
    sama(flush(), null, 'yang gagal tersimpan tidak menandai');
    // penanda dari daftar nama fungsi tidak digandakan
    Object.assign(g, { itsTandai_: asli.itsTandai_, nsbTandai_: asli.nsbTandai_ });
    const rpc = []; g.bljRpc_ = f => { rpc.push(f); return { kode: 200, data: [{ ok: true }] }; };
    g.wbuKirimOp_([{ aksi: 'ubah', id: 'WB-1' }]); g.itsSesudah_('waStafIndukSimpan'); g.salSesudah_();
    sama(rpc, ['wb_tulis', 'ind_kotor', 'nl_kotor', 'salinan_tandai']);
  } finally { Object.assign(g, asli); g.salSesudah_(); }
});

tes('v1.205.2: absensi & nilai diskusi yang ditulis staf langsung dikirim, hanya pasang yang berubah', () => {
  // penanda: tulisan -> tugas 'belajar'; salinan dari Supabase dan penyegaran tidak memicu apa pun
  const c = {}, kirimTanda = [];
  const cache = { getScriptCache: () => ({ get: (k) => c[k] || null, put: (k, v) => { c[k] = v; }, remove: (k) => { delete c[k]; } }) };
  let antre = [[{ id: 1, jenis: 'absensi', data: {} }, { id: 2, jenis: 'jawaban', data: {} }]];
  gantiG({ CacheService: cache, bljKunci_: () => 'k', bljRpc_: (f, d) => { if (f === 'salinan_tandai') kirimTanda.push(d.p_tugas); return { kode: 200, data: f === 'bl_antrean_ambil' ? antre.shift() || [] : {} }; },
    bljSalinAbsensi_: () => g.bljKotor_(), bljSalinJawaban_: () => g.kcpTanda_('jwb') }, () => {
    g.salSesudah_(); kirimTanda.length = 0;
    g.bljKotor_(); g.salSesudah_(); g.salSesudah_();
    sama(kirimTanda, [['belajar']], 'sekali saja');
    kirimTanda.length = 0; sama(g.bljAntreanProses0_(), 2); g.salSesudah_();
    sama(kirimTanda, [], 'kiriman siswa sudah ada di Supabase');
  });
  // pengiriman
  const pasang = (r, st) => ({ m: 'M1', k: 'ani', nama: 'Ani', d: { 'ABS|1|1': { jawaban: st } }, j: {}, a: {}, t: [], rb: { [r]: 1 } });
  let per = { 'M1|ani': pasang('R1', 'Hadir'), 'M1|budi': { ...pasang('R1', 'Hadir'), k: 'budi' } }, terkirim = null, lengkap = 200;
  const status = () => JSON.parse(c.blj_status);
  gantiG({ CacheService: cache, bljMentah_: () => per, bljBukaSemua_: () => [], bljMassalSemua_: () => [], bljKirim_: () => 200,
    bljSaring_: (p, k) => ({ baris: k.map((x) => ({ m: p[x].m, k: p[x].k })), tahan: [] }), bljKirimPotong_: (ac, iz, ps, penuh) => { terkirim = [ac, iz, ps.map((x) => x.k), penuh]; return lengkap; } }, () => {
    delete c.blj_status; sama([g.bljSinkronCepat_(), terkirim], [0, null], 'belum ada status: tunggu sinkron lengkap');
    const s = {}; Object.keys(per).forEach((k) => { s[k] = g.bljSidikPasang_(per[k]); });
    g.bljStatusTulis_(s, [], 'AC');
    sama([g.bljSinkronCepat_(), terkirim], [200, null], 'tidak ada perubahan');
    per = { ...per, 'M1|ani': pasang('R2', 'Hadir') };   // hanya label rombel
    lengkap = 500; sama([g.bljSinkronCepat_(), status().s['M1|ani'] === s['M1|ani']], [500, true], 'gagal: diulang nanti');
    lengkap = 200; sama([g.bljSinkronCepat_(), terkirim], [200, [null, null, ['ani'], false]]);
    sama([status().ac, status().s['M1|ani'] === g.bljSidikPasang_(per['M1|ani']), status().s['M1|budi']], ['AC', true, s['M1|budi']]);
    delete per['M1|budi']; g.bljSinkronCepat_(); sama([terkirim[2], Object.keys(status().s)], [['budi'], ['M1|ani']], 'yang hilang ikut dihapus');
    terkirim = null; for (let i = 0; i <= g.BLJ_CEPAT_MAKS; i++) per['M1|s' + i] = pasang('R1', 'x'); sama([g.bljSinkronCepat_(), terkirim], [0, null], 'terlalu banyak');
  });
  // pembanding Sheet vs Supabase
  const ops = [];
  const sb = [['R1', 'M1', 1, 1, 'Ani', 'Hadir', 'w', '', 'ani']];
  gantiG({ abUtama_: () => false, bljRpcBagian_: () => sb.slice(), opsCatat_: (a, b, n) => ops.push([b, n]), pmlCatatGalat_: () => {} }, () => {
    const p = (r) => ({ 'M1|ani': { a: { '1|1': { r, st: 'Hadir', w: 'w' } } } });
    sama([g.abBanding_(p('R1')), g.abBanding_(p('R2')), g.abBanding_({})], [0, 1, 1]);
    sama(ops, [['abo_sama', 0], ['abo_beda', 1], ['abo_beda', 1]]);
  });
});

// Fungsi asli SheetUtils.gs (tes lain menggantinya); dikembalikan sesudahnya.
function denganSheetUtils(fn) {
  const isi = fs.readFileSync(path.join(dir, 'SheetUtils.gs'), 'utf8'), lama = {};
  [...isi.matchAll(/^(?:function|var) (\w+)/gm)].forEach((m) => { lama[m[1]] = g[m[1]]; });
  vm.runInContext(isi, konteks);
  try { return fn(); } finally { Object.keys(lama).forEach((k) => { g[k] = lama[k]; }); g.jwLupakan_(); }
}
// Rancangan 07: tiruan jw_baca/jw_ubah/jw_pindah di atas larik baris.
function dbJawaban(baris) {
  const K = ['r', 'm', 'nm', 'id', 'jd', 'je', 'nama', 'jw', 'nl', 'wm', 'ko', 'pe', 'wn'], db = { baris, rpc: [], gagal: false };
  const cari = (e) => db.baris.findIndex((x) => x[3] === e.id && x[6] === e.nama);
  db.fn = (fn, isi) => {
    isi = JSON.parse(JSON.stringify(isi)); db.rpc.push([fn, isi]);
    if (db.gagal) return { kode: 500 };
    if (fn === 'jw_baca_bagian') return { kode: 200, data: db.baris.filter((x, i) => i % isi.p_dari === isi.p_bagian).map((x) => x.map((y, i) => (i === 7 && isi.p_potong ? y.slice(0, isi.p_potong) : y))) };
    if (fn === 'jw_baca') return { kode: 200, data: db.baris.filter((x) => (!isi.p_mapel || x[1] === isi.p_mapel) && (!isi.p_kunci || g.normNama_(x[6]) === isi.p_kunci))
      .map((x) => x.map((y, i) => (i === 7 && isi.p_potong ? y.slice(0, isi.p_potong) : y))) };
    if (fn === 'jw_ubah') {
      isi.p_hapus.forEach((e) => { const i = cari(e); if (i >= 0) db.baris.splice(i, 1); });
      isi.p_tulis.forEach((e) => {
        let i = cari(e);
        if (i < 0) { if (!e.m) return; i = db.baris.push(K.map((k) => (k === 'wm' ? 0 : ''))) - 1; db.baris[i][3] = e.id; db.baris[i][6] = e.nama; }
        K.forEach((k, n) => { if (k !== 'id' && k !== 'nama' && k in e) db.baris[i][n] = e[k]; });
      });
    }
    return { kode: 200, data: fn === 'jw_pindah' ? { pindah: 2, lewat: 1 } : {} };
  };
  db.ubah = () => db.rpc.filter((x) => x[0] === 'jw_ubah').map((x) => x[1]);
  return db;
}
const JW_PANJANG = 'x'.repeat(500);
const jwContoh = () => [['R1', 'M1', 'Mat', 'T1', 'Diskusi 1', 'Diskusi', 'Ani', JW_PANJANG, '80', 1764550800000, 'bagus', 'Tutor A', '2025-12-01 09:30:00'],
  ['R1', 'M1', 'Mat', 'T1', 'Diskusi 1', 'Diskusi', 'Budi', 'jawab', '', 1764550900000, '', '', ''], ['R1', 'M2', 'IPA', 'T9', 'Diskusi 9', 'Diskusi', 'Ani', 'ipa', '', 1764551000000, '', '', '']];

tes('Rancangan 07: tab Jawaban dari bl_jawaban (hanya kolom yang berubah dikirim, teks utuh tidak tertimpa)', () => denganSheetUtils(() => {
  const db = dbJawaban(jwContoh());
  gantiG({ in2Mode_: () => ({ jwb: true }), bljRpc_: db.fn, jwTahan_: () => [] }, () => {
    g.jwLupakan_();
    const sh = g.getSheet('Jawaban'), v = sh.getDataRange().getValues();
    sama([v[0].slice(-3), v[1][7].length, v[1][8], v[1][9].getTime(), v[1][12].getTime()], [['Komentar Tutor', 'Dinilai Oleh', 'Waktu Dinilai'], 200, 80, 1764550800000, Date.parse('2025-12-01T09:30:00+07:00')]);
    sama([g.jwSheet_('M1', 'Ani').getDataRange().getValues()[1][7].length, g.in2LembarUntuk_('Jawaban')._penuh], [500, true]);
    // satu sel
    db.rpc.length = 0; sh.getRange(3, 9).setValue(75);
    sama(db.ubah(), [{ p_tulis: [{ id: 'T1', nama: 'Budi', k: 'budi', nl: '75' }], p_hapus: [], p_tahan: [] }]);
    // tulis blok kolom: yang tidak berubah tidak dikirim; teks jawaban panjang tetap utuh
    db.rpc.length = 0; g.tulisSelSekaligus_(sh, [{ r: 2, c: 9, v: 90 }, { r: 4, c: 9, v: 60 }, { r: 4, c: 12, v: 'Tutor B' }]);
    sama(db.ubah(), [{ p_tulis: [{ id: 'T1', nama: 'Ani', k: 'ani', nl: '90' }, { id: 'T9', nama: 'Ani', k: 'ani', nl: '60', pe: 'Tutor B' }], p_hapus: [], p_tahan: [] }], 'satu transaksi');
    sama([db.baris[0][7].length, db.baris[0][8]], [500, '90']);
    db.rpc.length = 0; sh.getRange(1, 1, 4, 13).setValues(sh.getDataRange().getValues()); sama(db.ubah(), [], 'isi sama: tidak ada kiriman');
    // baris baru lalu dipotong
    sh.appendRow(['R1', 'M1', 'Mat', 'T2', 'Diskusi 2', 'Diskusi', 'Ani', 'baru', '', new Date(1764552000000)]);
    sama([db.baris.length, db.baris[3][9], sh.getLastRow()], [4, 1764552000000, 5]);
    sama(/tidak dapat diganti/.test(galatDari(() => sh.getRange(2, 7).setValue('Ani B'))), true);
    sama([db.baris[0][6], sh.getRange(2, 7).getValue()], ['Ani', 'Ani'], 'penolakan tidak mengubah apa pun');
    // kelompok gagal: tidak ada yang tersimpan, memo dibuang
    db.rpc.length = 0;
    galatDari(() => g.jwKelompok_(sh, () => { sh.getRange(3, 9).setValue(10); throw new Error('putus'); }));
    sama([db.ubah(), g.getSheet('Jawaban').getRange(3, 9).getValue()], [[], 75]);
    db.gagal = true; sama(/Coba lagi/.test(galatDari(() => sh.getRange(3, 9).setValue(11))), true); db.gagal = false;
    sama(sh.getRange(3, 9).getValue(), 75, 'gagal tersimpan: isi lembar tidak ikut berubah');
    // hapus: per kunci
    g.jwLupakan_(); db.rpc.length = 0; const u = g.in2LembarUntuk_('Jawaban'); u.deleteRows(2, 2);
    sama([db.ubah()[0].p_hapus, db.baris.length, u.getLastRow()], [[{ id: 'T1', nama: 'Ani' }, { id: 'T1', nama: 'Budi' }], 2, 3]);
  });
}));

tes('Rancangan 07: nilai ujian tertahan ditandai bersamaan; antrean, sinkron, pindah identitas & cadangan', () => denganSheetUtils(() => {
  const db = dbJawaban(jwContoh()), log = [], kabar = [];
  gantiG({ in2Mode_: () => ({ jwb: true }), bljRpc_: db.fn, bljWaktu_: () => {}, abBaca_: () => [], ujJadwalSemua_: () => [{ masa: 'X', idMapel: 'M1', idUjian: 'U1' }],
    mapelAktifSemua_: () => [{ idMapel: 'M1', idRombel: 'R1' }], sbTertahan_: (j, r, n) => (n === 'Ani' ? { pesan: 'x' } : null), pmlCatatGalat_: () => {},
    LockService: { getScriptLock: () => ({ waitLock: () => {}, releaseLock: () => {} }) }, ndSheetLog_: () => ({ appendRow: (r) => log.push(r) }), nvTulis_: (t, d) => kabar.push(...d),
    catat_: () => {}, salSiswa_: () => {}, nvCatatJawaban_: () => {}, draftHapus_: () => {}, kcpTanda_: () => {}, brdLupakanSiswa_: () => {} }, () => {
    g.jwLupakan_();
    const sh = g.jwSheet_('M1');
    sh.appendRow(['R1', 'M1', 'Mat', 'U1', 'UTS', 'Ujian', 'Ani', '8 dari 10', 80, new Date(1764552000000)]);
    sh.appendRow(['R1', 'M1', 'Mat', 'U1', 'UTS', 'Ujian', 'Budi', '9 dari 10', 90, new Date(1764552000000)]);
    sama(db.ubah().map((x) => x.p_tahan), [[{ m: 'M1', k: 'ani', id: 'U1' }], []]);
    // sinkron: jawaban tidak dikirim balik, hanya daftar tertahan
    const per = g.bljMentah_(), h = g.bljSaring_(per, ['M1|ani', 'M1|budi']);
    sama(h.baris.map((x) => [x.k, x.j, x.t]), [['ani', [], ['U1']], ['budi', [], []]]);
    // antrean: sudah di Supabase -> tidak ditulis ulang
    db.rpc.length = 0;
    g.bljSalinJawaban_({ idRombel: 'R1', idMapel: 'M1', idMateri: 'T1', nama: 'Budi', jawaban: 'lama', waktuMs: 1, jenis: 'Diskusi' });
    g.bljSalinNilai_({ idMapel: 'M1', mapel: 'Mat', idMateri: 'T1', judul: 'D', oleh: 'Tutor A', waktu: 'w', daftar: [{ siswa: 'Budi', rombel: 'R1', nilai: '77', skorAi: '' }] });
    sama([db.ubah(), log.length, kabar[0].nilai, kabar[0].rombel], [[], 1, 77, 'R1']);
    // pindah identitas: satu RPC
    db.rpc.length = 0; sama(g.jwPindahJejak_({ nama: 'Ani', rombel: 'R1' }, { nama: 'Ani B', rombel: 'R2' }), 2);
    sama([db.rpc[0][1].p_kunci, db.rpc[0][1].p_kunci_baru, db.rpc[0][1].p_rombel_baru], ['ani', 'ani b', 'R2']);
    // cadangan: teks utuh; 0 baris tidak menghapus cadangan
    const tulis = [], tab = { getLastRow: () => 9, getRange: (...a) => ({ setValues: (x) => tulis.push([a, x]), clearContent: () => tulis.push([a, 'kosong']) }) };
    gantiG({ SpreadsheetApp: { getActiveSpreadsheet: () => ({ getSheetByName: () => tab }) } }, () => {
      sama([g.jwSalin_(), tulis[1][1][0][7].length, tulis[2]], [5, 500, [[7, 1, 3, 13], 'kosong']]);
      tulis.length = 0; db.baris = []; sama([g.jwSalin_(), tulis], [0, []]);
    });
  });
  // pembanding sebelum sakelar dinyalakan
  const ops = [], db2 = dbJawaban(jwContoh());
  gantiG({ in2Mode_: () => ({}), bljRpc_: db2.fn, opsCatat_: (a, b, n) => ops.push([b, n]), pmlCatatGalat_: () => {} }, () => {
    const per = {};
    db2.baris.forEach((x) => { const k = x[1] + '|' + g.normNama_(x[6]), e = per[k] = per[k] || { m: x[1], j: {} }; e.j[x[3] + '|' + x[6]] = { id: x[3], nama: x[6], r: x[0], jw: x[7], nl: x[8], wm: x[9], ko: x[10], pe: x[11] }; });
    sama(g.jwBanding_(per), 0);
    db2.baris[0][7] += 'y'; db2.baris.pop(); sama(g.jwBanding_(per), 2, 'teks di luar 200 huruf pun dibandingkan');
    sama(ops, [['jwb_sama', 0], ['jwb_beda', 2]]);
  });
}));

tes('v1.200.0: tugas segar dikerjakan sekali, tanpa memicu dirinya sendiri', () => {
  const nama = ['iksIndukSegera_', 'bljKredSinkron_', 'salAcuan_', 'iksSalin_', 'iksBukaData_', 'ahsKirim_', 'aisUlangTahun_', 'bljIzinSidik_', 'bljIzinSegarkan_', 'bdnKirim_', 'iksMateri_', 'bljKotor_',
    'salBuangMemo_', 'pmlCatatGalat_', 'bljRpc_', 'bljKunci_', 'CacheService', 'PropertiesService'], asli = {};
  nama.forEach(n => { asli[n] = g[n]; });
  const c = {}, p = { BLJ_IZIN_SIDIK: 'lama', IKS_KM_AKHIR: '5' }; let log = [], rpc = 0;
  const catat = (n, h) => () => { log.push(n); return h; };
  try {
    Object.assign(g, { salBuangMemo_: catat('memo'), iksIndukSegera_: () => { log.push('induk'); g.in2KirimOp_([{ tabel: 'rombel', id: 'ROM-A2', isi: {} }]); }, bljKredSinkron_: catat('kred'), salAcuan_: () => { throw new Error('putus'); },
      iksSalin_: catat('buka'), iksBukaData_: () => [], ahsKirim_: catat('absensi'), aisUlangTahun_: catat('ult'), bljIzinSidik_: () => 'baru', bljIzinSegarkan_: catat('izin', { kode: 200 }), bdnKirim_: catat('bdn', true),
      iksMateri_: catat('materi'), bljKotor_: catat('kotor'), pmlCatatGalat_: catat('galat'), bljKunci_: () => 'k', bljRpc_: () => { rpc++; return { kode: 200, data: [{ ok: true }] }; },
      CacheService: { getScriptCache: () => ({ get: k => c[k] || null, put: (k, v) => { c[k] = v; }, remove: k => { delete c[k]; } }) },
      PropertiesService: { getScriptProperties: () => ({ getProperty: k => p[k] || null, setProperty: (k, v) => { p[k] = v; }, deleteProperty: k => { delete p[k]; } }) } });
    g.salTugas_({ d: ['induk'] }); g.salTugas_({ d: ['bdn', 'induk'] }); sama(g.salAdaTugas_(), true);
    g.salTugasJalan_(Date.now());
    sama(log, ['memo', 'induk', 'kred', 'galat', 'buka', 'absensi', 'ult', 'izin'], 'satu langkah gagal tidak menghentikan yang lain; bdn ikut izin');
    sama([g.salAdaTugas_(), c.sal_jalan], [false, undefined]);
    rpc = 0; g.salSesudah_(); sama(rpc, 0, 'penyegaran tidak menandai apa pun');
    // izin tidak berubah -> hanya lingkup belum dinilai
    log = []; p.BLJ_IZIN_SIDIK = 'baru'; g.salTugas_({ d: ['bdn', 'materi'] }); g.salTugasJalan_(Date.now()); sama(log, ['memo', 'bdn', 'materi']);
    // yang sedang berjalan mengerjakan titipan; waktu habis -> pemicu berikutnya
    log = []; c.sal_jalan = '1'; g.salTugas_({ d: ['materi', 'bdn'] }); g.salTugasJalan_(Date.now()); sama([log, c.sal_tunda], [[], 'materi,bdn']);
    delete c.sal_jalan; g.salTugasPemicu_(); sama([log, p.IKS_KM_AKHIR, c.bdn_kotor, c.sal_tunda], [['kotor'], undefined, '1', undefined]);
    log = []; g.salTugasPemicu_(); sama(log, [], 'tidak ada tugas');
    g.salTugas_({ d: ['induk'] }); g.salTugasJalan_(Date.now() - 200000); sama([log, c.sal_tunda], [[], 'induk']);
  } finally { Object.assign(g, asli); g.salSesudah_(); }
});

tes('v1.199.0: Enroll Mapel berubah -> status mapel langsung diperbarui', () => {
  const asli = { bljRpc_: g.bljRpc_, bljKotor_: g.bljKotor_ };
  let kotor = 0; const rpc = [];
  try {
    g.bljKotor_ = () => { kotor++; };
    g.bljRpc_ = (f, d) => { rpc.push([f, d]); return { kode: 200, data: 1 }; };
    g.ditKirimStatus_([{ idMapel: 'MP-BING-A2', status: 'Nonaktif' }, { idMapel: 'MP-MTK-A2', status: 'Aktif' }]);
    sama(rpc, [['bl_mapel_status', { p_mapel: [{ id: 'MP-BING-A2', aktif: false }, { id: 'MP-MTK-A2', aktif: true }] }]]);
    g.ditKirimStatus_([]);
    sama([rpc.length, kotor], [1, 2], 'hanya mapel baru: cukup sinkron belajar');
    g.bljRpc_ = () => { throw new Error('putus'); };
    g.ditKirimStatus_([{ idMapel: 'X', status: 'Aktif' }]);
  } finally { Object.assign(g, asli); }
});

tes('v1.123.0: pendaftaran mandiri siswa baru menunggu persetujuan; login hanya pemberitahuan', () => {
  const asli = { pdmBaca_: g.pdmBaca_, waLoginAsli_: g.waLoginAsli_, catat_: g.catat_, idsSaranLogin_: g.idsSaranLogin_, cariSiswa_: g.cariSiswa_, eutPemilik_: g.eutPemilik_,
    pdmAjukan_: g.pdmAjukan_, getSheet: g.getSheet, buatKodeAkses_: g.buatKodeAkses_ };
  try {
    let baris = [];
    g.pdmBaca_ = () => baris;
    g.catat_ = () => {};
    g.waLoginAsli_ = () => ({ sukses: false });
    g.idsSaranLogin_ = () => '';
    sama(g.waLogin('Siti Uji', 'TH-31121998').menunggu, undefined);
    baris = [{ ID: 'PDM-1', NAMA: 'SITI UJI', 'TANGGAL LAHIR': '1998-12-31', STATUS: 'Menunggu', CATATAN: '' }];
    const h = g.waLogin('siti  uji', 'TH-31121998');
    sama([h.sukses, h.menunggu, h.pesan], [false, true, 'Status akun Anda belum aktif. Silakan cek email Anda untuk membaca status pendaftaran Anda.']);
    baris[0].STATUS = 'Ditolak'; baris[0].CATATAN = 'data ganda';
    sama(/tidak disetujui: data ganda/.test(g.waLogin('Siti Uji', 'TH-31121998').pesan), true);
    baris[0].STATUS = 'Disetujui';
    sama(g.pdmStatusLogin_('Siti Uji', '1998-12-31'), null);
    g.cariSiswa_ = () => null;
    g.buatKodeAkses_ = () => { throw new Error('kode akses tidak boleh dibuat'); };
    g.getSheet = () => { throw new Error('tab Siswa tidak boleh ditulis'); };
    let diajukan = null;
    g.pdmAjukan_ = (d) => { diajukan = d; return { sukses: true, menunggu: true }; };
    let milik = null; g.eutPemilik_ = () => milik;
    const sesi = 'sesi-uji-pdm';
    g.CacheService.getScriptCache().put('otpdaftar_' + sesi, JSON.stringify({ h: g.hashOtp_(sesi, '123456'), a: 0, kirim: 1, t: Date.now(),
      d: { nama: 'SITI UJI', tgl: '1998-12-31', email: 's@contoh.id', idRombel: 'ROM-1', nisn: '', baru: true } }), 600);
    const v = g.waDaftarVerifikasi(sesi, '123456');
    sama([v.menunggu, diajukan && diajukan.nama], [true, 'SITI UJI']);
    // v1.193.0: email terpakai orang lain sesudah kode dikirim -> tidak diajukan
    g.CacheService.getScriptCache().put('otpdaftar_' + sesi, JSON.stringify({ h: g.hashOtp_(sesi, '123456'), a: 0, d: { nama: 'ANI UJI', tgl: '1998-12-31', email: 's@contoh.id', idRombel: 'ROM-1', baru: true } }), 600);
    milik = { nama: 'Lain', jenis: 'siswa' }; diajukan = null;
    sama([g.waDaftarVerifikasi(sesi, '123456').pesan, diajukan], [g.EUT.PESAN, null], 'email terpakai');
  } finally { Object.assign(g, asli); }
});

// v1.131.0: ujian tulis soal unik per siswa
tes('naskah tulis per siswa: soal berbeda antar siswa, tetap sama saat dicetak ulang', () => {
  const asli = { ujtPetaMapel_: g.ujtPetaMapel_, ujPool_: g.ujPool_, kurPaket_: g.kurPaket_, getNamaRombel_: g.getNamaRombel_, kNamaLembaga_: g.kNamaLembaga_ };
  try {
    g.ujtPetaMapel_ = () => ({ 'MP-1': { namaMapel: 'IPA', namaRombel: 'Kelas B8', idRombel: 'R1' } });
    const bank = [];
    ['mudah', 'sedang', 'sulit'].forEach((t) => { for (let i = 0; i < 12; i++) bank.push({ tingkat: t, pertanyaan: t + ' soal ' + i, opsi: { A: 'a' + i, B: 'b' + i, C: 'c' + i, D: 'd' + i }, kunci: 'A' }); });
    g.ujPool_ = () => ({ sesi: [{ bank }], total: bank.length, tanpaBank: [] });
    g.kurPaket_ = () => 'B'; g.getNamaRombel_ = () => 'Kelas B8'; g.kNamaLembaga_ = () => 'PKBM';
    const j = () => ({ idMapel: 'MP-1', smt: 1, jenisPool: 'UAS', komposisi: { mudah: 4, sedang: 4, sulit: 2 }, durasi: 60, kkm: 70, mulaiMs: Date.now(), jenis: 'UAS', masa: 'MU-1', slot: 'SL-1' });
    const a1 = g.ujtNaskahBagian_(j(), false, { id: 'WB-1', nama: 'Ani' }), a2 = g.ujtNaskahBagian_(j(), true, { id: 'WB-1', nama: 'Ani' });
    const b1 = g.ujtNaskahBagian_(j(), false, { id: 'WB-2', nama: 'Budi' });
    const sidik = (b) => b.soal.map((q) => q.pertanyaan + q.kunci).join('|');
    sama(a1.soal.length, 10);
    sama(sidik(a1) === sidik(a2), true, 'naskah & kunci siswa yang sama harus identik');
    sama(sidik(a1) === sidik(b1), false, 'naskah dua siswa harus berbeda');
    sama([a1.kode === a2.kode, a1.kode === b1.kode, a1.kode.length, a1.html.indexOf('Ani') >= 0], [true, false, 6, true]);
  } finally { Object.assign(g, asli); }
});

// v1.133.1: agenda beranda memuat jendela akses susulan / remedial
tes('agenda beranda: akses susulan/remedial tampil (staf diringkas, siswa miliknya sendiri)', () => {
  const sv = ['ujJadwalSemua_', 'ujBaca_', 'brdMapelBm_', 'muSemua_', 'nilAsSemua_', 'absHariIni_', 'brdTgl_', 'ujJadwalSiswa_'], simpan = {};
  sv.forEach((k) => { simpan[k] = g[k]; });
  const JamVm = vm.runInContext('Date', konteks), jamAsli = JamVm.now;   // jam dikunci: akses contoh berakhir 25 Des 2026
  try {
    JamVm.now = () => Date.UTC(2026, 11, 12, 3);
    g.absHariIni_ = () => '2026-12-12';
    g.brdTgl_ = (n) => { const d = new Date(Date.UTC(2026, 11, 12 + n)); return d.toISOString().slice(0, 10); };
    g.ujJadwalSemua_ = () => [{ idUjian: 'U1', idMapel: 'M1', tanggal: '2026-12-07', jenis: 'UAS', jam: '08:00', durasi: 45 },
      { idUjian: 'U2', idMapel: 'M2', tanggal: '2026-12-08', jenis: 'UAS', jam: '08:00', durasi: 45 }];
    g.ujJadwalSiswa_ = (j) => j;
    g.brdMapelBm_ = () => ({ M1: { nama: 'IPA', rombel: 'Kelas C12', idRombel: 'R1' }, M2: { nama: 'IPS', rombel: 'Kelas C12', idRombel: 'R1' } });
    g.muSemua_ = () => []; g.nilAsSemua_ = () => [];
    const ak = (u, nama, jenis, mulai, selesai, st) => ({ 'ID Ujian': u, 'ID Rombel': 'R1', 'Nama Siswa': nama, Jenis: jenis, Mulai: mulai, Selesai: selesai, Status: st || 'Terbuka' });
    g.ujBaca_ = (k) => (k === 'AKSES' ? [
      ak('U1', 'Ani', 'Susulan', '2026-12-21 06:00', '2026-12-25 23:59'), ak('U2', 'Ani', 'Susulan', '2026-12-21 06:00', '2026-12-25 23:59'),
      ak('U1', 'Budi', 'Remedial', '2026-12-21 06:00', '2026-12-25 23:59'),
      ak('U1', 'Cici', 'Susulan', '2026-11-01 06:00', '2026-11-02 23:59'),            // sudah lewat
      ak('U1', 'Dodi', 'Susulan', '2026-12-21 06:00', '2026-12-25 23:59', 'Dipakai'),  // sudah dipakai
      ak('U1', 'Eka', 'Susulan', '2027-02-01 06:00', '2027-02-02 23:59')] : []);       // di luar 3 minggu
    const staf = g.brdAgenda_(null, null, 21);
    const t = staf.map((x) => x.t).sort();
    sama(t, ['Remedial · 1 siswa', 'Susulan · 1 siswa'], 'staf: diringkas per jenis & rentang, siswa dihitung sekali');
    sama(staf[0].s.indexOf('2026-12-21 06:00 s.d. 2026-12-25 23:59') >= 0, true);
    const tutor = g.brdAgenda_((id) => id === 'M1', null, 21).map((x) => x.t).sort();
    sama(tutor, ['Remedial IPA · 1 siswa', 'Susulan IPA · 1 siswa'], 'tutor: per mapel yang diampu');
    const ani = g.brdAgenda_(null, null, 21, { idRombel: 'R1', nama: 'Ani' });
    sama([ani.length, ani.map((x) => x.t).sort().join('|'), !!ani[0].uj], [2, 'Susulan IPA|Susulan IPS', true], 'siswa: hanya miliknya, bisa diketuk');
  } finally { JamVm.now = jamAsli; sv.forEach((k) => { g[k] = simpan[k]; }); }
});

// v1.134.0: batalkan akses susulan / remedial
tes('batal akses susulan/remedial: hanya yang Terbuka & belum berakhir, ditulis sekaligus di kolom Status', () => {
  const sv = ['stafDariToken_', 'muCari_', 'kmKunciUnik_', 'amuAksesMasa_', 'ujTabel_', 'ujsBasiBanyak_', 'catat_', 'sbWbSiswa_', 'npKirim_', 'ulLembarTandai_'], simpan = {};
  sv.forEach((k) => { simpan[k] = g[k]; });
  try {
    g.stafDariToken_ = () => ({ peran: 'Admin', nama: 'Admin Akademik' });
    g.muCari_ = () => ({ id: 'MU-1', nama: 'UAS Losari' });
    g.kmKunciUnik_ = () => ({ waitLock() {}, releaseLock() {} });
    const x = (id, baris, status, lewat, jenis) => ({ id, baris, status, lewat, jenis, idUjian: 'U1', idRombel: 'R1', nama: 'S' + id });
    g.amuAksesMasa_ = () => [x('A1', 5, 'Terbuka', false, 'Susulan'), x('A2', 9, 'Terbuka', false, 'Remedial'), x('A3', 12, 'Dipakai', false, 'Susulan'), x('A4', 15, 'Terbuka', true, 'Susulan')];
    const tulis = []; let basi = [];
    g.ujTabel_ = () => ({ getRangeList: (l) => ({ setValue: (v) => tulis.push([l, v]) }) });
    g.ujsBasiBanyak_ = (l) => { basi = l; };
    g.catat_ = () => {}; g.sbWbSiswa_ = () => null; g.npKirim_ = () => {}; g.ulLembarTandai_ = () => {};
    let galat = '';
    try { g.waStafMasaAksesBatal('T', 'MU-1', ['A1'], 'x'); } catch (e) { galat = e.message; }
    sama(/alasan/.test(galat), true, 'alasan wajib');
    galat = '';
    try { g.waStafMasaAksesBatal('T', 'MU-1', ['A3', 'A4'], 'jadwal bentrok'); } catch (e) { galat = e.message; }
    sama(/Tidak ada akses/.test(galat), true, 'dipakai / berakhir tidak bisa');
    const r = g.waStafMasaAksesBatal('T', 'MU-1', ['A1', 'A2', 'A3', 'A4', 'A9'], 'jadwal bentrok');
    sama([r.dibatalkan, r.susulan, r.remedial, r.dilewati], [2, 1, 1, 3]);
    sama(tulis, [[['H5', 'H9'], 'Dicabut']], 'satu tulisan RangeList kolom Status (H)');
    sama(basi.length, 2);
  } finally { sv.forEach((k) => { g[k] = simpan[k]; }); }
});

// v1.135.0: batalkan pendaftaran lewat link yang belum dibayar
tes('batal pendaftaran link: hanya Menunggu Pembayaran tanpa bayar, tagihan dinonaktifkan', () => {
  const sv = ['rfPetugas_', 'rfCari_', 'rlTfMenunggu_', 'rlTagihanRinci_', 'absBaca_', 'absLupakan_', 'rlWbObj_', 'rlWbStatus_', 'rfUbah_', 'rfNotif_', 'rlEmail_', 'catat_', 'SpreadsheetApp'], simpan = {};
  sv.forEach((k) => { simpan[k] = g[k]; });
  try {
    let x = null, bayar = 0, tf = [];
    const sel = [], ubah = [], wb = [];
    g.rfPetugas_ = () => ({ admin: true, q: {}, p: { nama: 'Admin', peran: 'Admin' } });
    g.rfCari_ = () => x;
    g.rlTfMenunggu_ = () => tf;
    g.rlTagihanRinci_ = () => [{ dibayar: bayar }];
    const v = [['ID TAGIHAN', 'KETERANGAN', 'AKTIF'], ['TAG-A', 'Daftar', true], ['TAG-B', 'Lain', true], ['TAG-C', 'Didik', true]];
    g.absBaca_ = () => ({ v, h: { 'ID TAGIHAN': 0, 'KETERANGAN': 1, 'AKTIF': 2 }, sh: { getRange: (r, c) => ({ setValue: (val) => sel.push([r, c, val]) }) } });
    g.absLupakan_ = () => {}; g.rlWbObj_ = () => ({ calon: true }); g.rlWbStatus_ = (id, st) => wb.push([id, st]);
    g.rfUbah_ = (k, b, o) => ubah.push(o); g.rfNotif_ = () => {}; g.rlEmail_ = () => {}; g.catat_ = () => {};
    g.SpreadsheetApp = { flush() {} };
    const dasar = { SUMBER: 'Link', TAHAP: 'Menunggu Pembayaran', 'ID TAG DAFTAR': 'TAG-A', 'ID TAG PENDIDIKAN': 'TAG-C', 'ID WB': 'WB-1', KONFIRMASI: '[]', NAMA: 'Calon', ID: 'D1' };
    const galat = (fn) => { try { fn(); return ''; } catch (e) { return e.message; } };
    x = dasar;
    sama(/alasan/.test(galat(() => g.waStafRefVerifLinkBatal('T', 'D1', 'x'))), true, 'alasan wajib');
    x = Object.assign({}, dasar, { TAHAP: 'Verifikasi Bayar' });
    sama(/Tolak buktinya/.test(galat(() => g.waStafRefVerifLinkBatal('T', 'D1', 'tidak jadi daftar'))), true, 'verifikasi bayar ditolak');
    x = Object.assign({}, dasar, { TAHAP: 'Diterima' });
    sama(/menunggu pembayaran/.test(galat(() => g.waStafRefVerifLinkBatal('T', 'D1', 'tidak jadi daftar'))), true, 'diterima ditolak');
    x = dasar; bayar = 100000;
    sama(/sudah membayar/.test(galat(() => g.waStafRefVerifLinkBatal('T', 'D1', 'tidak jadi daftar'))), true, 'sudah bayar ditolak');
    bayar = 0; tf = [{}];
    sama(/bukti transfer/.test(galat(() => g.waStafRefVerifLinkBatal('T', 'D1', 'tidak jadi daftar'))), true, 'bukti menunggu ditolak');
    tf = [];
    g.rfPetugas_ = () => ({ admin: false, q: {}, p: { nama: 'FO' } });
    sama(/Admin atau Kepala Sekolah/.test(galat(() => g.waStafRefVerifLinkBatal('T', 'D1', 'tidak jadi daftar'))), true, 'bukan Admin/KS');
    g.rfPetugas_ = () => ({ admin: false, q: { ks: true }, p: { nama: 'KS', peran: 'Kepala Sekolah' } });
    const r = g.waStafRefVerifLinkBatal('T', 'D1', 'tidak jadi daftar');
    sama(r.tagihan, 2);
    sama(sel.filter((z) => z[1] === 3).map((z) => [z[0], z[2]]), [[2, false], [4, false]], 'TAG-A & TAG-C nonaktif, TAG-B tetap');
    sama(wb, [['WB-1', 'Nonaktif']]);
    sama([ubah[0].TAHAP, ubah[0]['CATATAN PUTUSAN']], ['Dibatalkan', 'Dibatalkan: tidak jadi daftar']);
  } finally { sv.forEach((k) => { g[k] = simpan[k]; }); }
});

// v1.136.0: absen pengawas (selfie + GPS radius 30 m) membuka token & tindakan
tes('absen pengawas: radius 30 m, selfie wajib, token tertahan sebelum absen', () => {
  const sv = ['stafDariToken_', 'pwSlotCari_', 'muCari_', 'apwRuangSaya_', 'apwJendela_', 'absHariIni_', 'absBaca_', 'absSimpanFoto_', 'bljRpc_', 'catat_', 'absLupakan_'], simpan = {};
  sv.forEach((k) => { simpan[k] = g[k]; });
  try {
    const v = [g.APW.HDR.slice()], kirim = [];
    g.stafDariToken_ = () => ({ id: 'USR-1', nama: 'Bu Ani', peran: 'Tutor' });
    g.absHariIni_ = () => '2026-12-20';
    g.pwSlotCari_ = () => ({ id: 'SL-1', masa: 'MU-1', tanggal: '2026-12-20', jam: '08:00', durasi: 90, namaMapel: 'IPA' });
    g.muCari_ = () => ({ id: 'MU-1', nama: 'UAS', status: 'Ditetapkan', lokasi: { lat: -6.767109753436235, lng: 108.51956775767269, radius: 100, nama: 'Unit Sampiran' } });
    let ruang = [{ kunci: 'R1', nama: '9A', ruang: 'Ruang 1' }];
    g.apwRuangSaya_ = () => ruang;
    g.apwJendela_ = () => ({ bukaMs: Date.now() - 1000, akhirMs: Date.now() + 3600000 });
    g.absBaca_ = () => ({ v, h: Object.fromEntries(g.APW.HDR.map((k, i) => [k, i])), sh: { appendRow: (r) => v.push(r) } });
    g.absLupakan_ = () => {};
    g.absSimpanFoto_ = () => ({ id: 'FOTO-1' });
    g.bljRpc_ = (fn, isi) => { kirim.push([fn, isi]); return { kode: 200 }; };
    g.catat_ = () => {};
    g.APW_MEMO_ = null;
    const galat = (fn) => { try { fn(); return ''; } catch (e) { return e.message; } };
    const dekat = { lat: -6.76711, lng: 108.51975, akurasi: 10, foto: 'data:image/jpeg;base64,AAAA' };   // +-20 m
    const jauh = Object.assign({}, dekat, { lng: 108.5200 });   // +-50 m
    sama(/radius 30 m/.test(galat(() => g.waStafPengawasAbsen('T', 'SL-1', jauh))), true, 'di luar 30 m ditolak walau radius masa 100 m');
    sama(/palsu/.test(galat(() => g.waStafPengawasAbsen('T', 'SL-1', Object.assign({}, dekat, { mock: true })))), true, 'lokasi palsu');
    sama(/kurang akurat/.test(galat(() => g.waStafPengawasAbsen('T', 'SL-1', Object.assign({}, dekat, { akurasi: 80 })))), true, 'GPS kasar');
    sama(/Selfie wajib/.test(galat(() => g.waStafPengawasAbsen('T', 'SL-1', Object.assign({}, dekat, { foto: '' })))), true, 'selfie wajib');
    ruang = [];
    sama(/bukan pengawas/.test(galat(() => g.waStafPengawasAbsen('T', 'SL-1', dekat))), true, 'bukan pengawas sesi');
    ruang = [{ kunci: 'R1', nama: '9A', ruang: 'Ruang 1' }];
    const cx = { milik: true, s: { id: 'SL-1', tanggal: '2026-12-20', jam: '08:00', durasi: 90 }, p: { id: 'USR-1' }, m: g.muCari_() };
    sama(/Absen pengawas dulu/.test(galat(() => g.apwWajib_(cx))), true, 'tindakan ditolak sebelum absen');
    sama(g.apwInfo_(cx).sudah, false);
    const r = g.waStafPengawasAbsen('T', 'SL-1', dekat);
    sama([r.sukses, r.sudah === true, v.length], [true, false, 2]);
    sama(kirim[0][0], 'pw_hadir_set');
    sama(g.apwInfo_(cx).sudah, true);
    sama(galat(() => g.apwWajib_(cx)), '', 'sesudah absen boleh');
    sama(g.apwWajib_({ milik: false, s: cx.s, p: { id: 'KS' }, m: cx.m }), undefined, 'pengelola yang memantau tidak wajib');
    sama(g.waStafPengawasAbsen('T', 'SL-1', dekat).sudah, true, 'absen kedua: sudah');
  } finally { sv.forEach((k) => { g[k] = simpan[k]; }); g.APW_MEMO_ = null; }
});

tes('absen pengawas: tatap muka tutor pengawas ditolak pada hari ujian', () => {
  const simpan = g.apwPengawasHari_;
  try {
    g.apwPengawasHari_ = () => ({ [g.normNama_('Bu Ani')]: [{ masa: 'UAS Ganjil', mapel: 'IPA', jam: '08:00' }] });
    sama(/absen pengawas/.test(g.apwTolakTatapMuka_('Bu Ani', '2026-12-20')), true);
    sama(g.apwTolakTatapMuka_('Pak Budi', '2026-12-20'), '');
  } finally { g.apwPengawasHari_ = simpan; }
});

// v1.137.0: dasbor susulan & remedial (cadangan Apps Script)
tes('pantau susulan: status dari spreadsheet & tindakan hanya untuk siswa berakses', () => {
  const sv = ['stafDariToken_', 'muCari_', 'amuAksesMasa_', 'pwIndeksSesi_', 'pwLog_', 'pwTambah_', 'muJadwalMasa_', 'ujtPetaMapel_', 'muPilihNama_'], simpan = {};
  sv.forEach((k) => { simpan[k] = g[k]; });
  try {
    g.stafDariToken_ = () => ({ id: 'U1', nama: 'Kurikulum', peran: 'Koordinator Kurikulum' });
    g.muCari_ = () => ({ id: 'MU-1', nama: 'UAS', jenis: 'UAS' });
    g.muPilihNama_ = () => null;
    g.muJadwalMasa_ = () => [{ idUjian: 'UJ1', idMapel: 'M1', durasi: 90 }];
    g.ujtPetaMapel_ = () => ({ M1: { namaMapel: 'IPA', namaRombel: '9A' } });
    const jam = (ms) => g.Utilities.formatDate(new Date(ms), 'Asia/Jakarta', 'yyyy-MM-dd HH:mm');
    const kini = Date.now();
    const ak = (nama, status, mulai, selesai, jenis) => ({ id: 'A-' + nama, idUjian: 'UJ1', idRombel: 'R1', nama, jenis, status, mulai: jam(mulai), selesai: jam(selesai) });
    g.amuAksesMasa_ = () => [
      ak('Andi', 'Terbuka', kini - 10 * 3600000, kini + 10 * 3600000, 'Susulan'),
      ak('Budi', 'Terbuka', kini + 86400000, kini + 2 * 86400000, 'Susulan'),
      ak('Cici', 'Terbuka', kini - 2 * 86400000, kini - 86400000, 'Remedial'),
      ak('Dedi', 'Dipakai', kini - 3600000, kini + 3600000, 'Susulan'),
    ];
    g.pwIndeksSesi_ = () => ({ [g.pwKunciSiswa_('UJ1', 'R1', 'Dedi')]: { row: ['Selesai', false, kini - 1800000, kini - 600000, 1], c: { status: 1, terkunci: 2, waktuMulai: 3, waktuSelesai: 4, percobaan: 5 } } });
    const lg = (nama, ms, jenis) => ({ 'WAKTU': jam(ms) + ':00', 'ID UJIAN': 'UJ1', 'ID ROMBEL': 'R1', 'NAMA SISWA': nama, 'JENIS': jenis, 'DETAIL': '', 'OLEH': 'Sistem' });
    g.pwLog_ = () => [lg('Andi', kini - 2 * 86400000, 'Token salah'), lg('Dedi', kini - 2 * 86400000, 'Token salah'), lg('Dedi', kini - 1800000, 'Keluar aplikasi')];
    g.pwTambah_ = () => 0;
    const r = g.waStafMasaPantauSusulan('T', 'MU-1', true);
    const pel = {}; r.siswa.forEach((x) => { pel[x.nama] = [x.pelanggaran, x.pelanggaranTerakhir]; });
    sama([pel.Andi, pel.Dedi], [[0, ''], [1, 'Keluar aplikasi']], 'log ujian utama (sebelum akses dibuka) tidak dihitung');
    sama(r.ujian, [{ u: 'UJ1', d: 90, mapel: 'IPA', rombel: '9A', idMapel: 'M1' }]);
    const st = {}; r.siswa.forEach((x) => { st[x.nama] = x.status; });
    sama(st, { Andi: 'Belum mulai', Budi: 'Terjadwal', Cici: 'Tidak dikerjakan', Dedi: 'Selesai' });
    g.muPilihNama_ = () => null;
    sama(g.waStafMasaPantauSusulan('T', 'MU-1', false).siswa, undefined, 'tanpa penuh: hanya data dasar');
    sama(g.waStafMasaPantauSusulan('T', 'MU-1', false).peserta, null, 'masa per rombel: tanpa saringan');
    // v1.142.1: masa per unit (Sampiran / Losari berbagi ID ujian) -> nama peserta masa ini untuk menyaring ss_pantau
    g.muPilihNama_ = () => ({ 'andi': true, 'dedi rahma': true });
    sama(g.waStafMasaPantauSusulan('T', 'MU-1', false).peserta, ['andi', 'dedi rahma']);
    let galat = '';
    try { g.waStafMasaSusulanAksi('T', 'MU-1', 'tambah', 'UJ1', 'R1', 'Eko', 'jaringan putus', 10); } catch (e) { galat = e.message; }
    sama(/tidak punya akses/.test(galat), true, 'siswa tanpa akses ditolak');
    g.stafDariToken_ = () => ({ id: 'U2', nama: 'Tutor', peran: 'Tutor' });
    galat = '';
    try { g.waStafMasaPantauSusulan('T', 'MU-1'); } catch (e) { galat = e.message; }
    sama(/hanya untuk/.test(galat), true, 'tutor ditolak');
  } finally { sv.forEach((k) => { g[k] = simpan[k]; }); }
});

// v1.138.0: pengingat ujian siswa (-5 menit & +10 menit)
tes('brdIngatUjian_: jadwal mendatang, lewati yang sudah dikerjakan / tertutup / tidak boleh ikut, plus akses susulan', () => {
  const sv = ['ujBaca_', 'ujJadwalSemua_', 'ujJadwalSiswa_', 'muGerbang_'], simpan = {};
  sv.forEach((k) => { simpan[k] = g[k]; });
  try {
    const kini = Date.now(), d2 = (n) => String(n).padStart(2, '0');
    const jam = (ms) => { const d = new Date(ms); return d.getFullYear() + '-' + d2(d.getMonth() + 1) + '-' + d2(d.getDate()) + ' ' + d2(d.getHours()) + ':' + d2(d.getMinutes()); };   // zona waktu mesin, sama dengan ujMs_
    const tg = (ms) => jam(ms).split(' ');
    const j = (id, ms, mode) => ({ idUjian: id, idMapel: 'M1', jenis: 'UAS', tanggal: tg(ms)[0], jam: tg(ms)[1], mode: mode || 'Online' });
    g.ujJadwalSemua_ = () => [j('U1', kini + 3600000), j('U2', kini + 7200000), j('U3', kini - 3 * 3600000), j('U4', kini + 30 * 86400000),
      j('U5', kini + 3 * 3600000), j('U6', kini + 4 * 3600000, 'Kertas'), { idUjian: 'U7', idMapel: 'M9', jenis: 'UAS', tanggal: tg(kini + 3600000)[0], jam: '10:00' }];
    g.ujJadwalSiswa_ = (x) => x;
    g.muGerbang_ = (x) => (x.idUjian === 'U5' ? 'Belum lunas' : '');
    g.ujBaca_ = (t) => (t === 'HASIL' ? [{ 'ID Rombel': 'R1', 'Nama Siswa': 'Andi', 'ID Ujian': 'U2' }]
      : [{ ID: 'AK1', 'ID Ujian': 'U3', 'ID Rombel': 'R1', 'Nama Siswa': 'andi ', Status: 'Terbuka', Jenis: 'Susulan', Mulai: jam(kini + 86400000), Selesai: jam(kini + 2 * 86400000) },
        { ID: 'AK2', 'ID Ujian': 'U3', 'ID Rombel': 'R1', 'Nama Siswa': 'Budi', Status: 'Terbuka', Mulai: jam(kini), Selesai: jam(kini + 86400000) }]);
    const r = g.brdIngatUjian_({ nama: 'Andi', idRombel: 'R1' }, { M1: { nama: 'IPA' } });
    sama(r.map((x) => x.id), ['j|U1', 'j|U6', 'a|AK1']);
    sama([r[0].judul, r[0].kertas, r[0].masukMs - r[0].ms], ['UAS IPA', false, g.UJ.MASUK_MENIT * 60000]);
    sama([r[1].kertas, r[2].jenis, r[2].judul], [true, 'akses', 'Susulan IPA']);
  } finally { sv.forEach((k) => { g[k] = simpan[k]; }); }
});

tes('saklar buka nilai semua siswa: hanya Admin/Superadmin/KS, tersimpan di kolom NILAI TERBUKA', () => {
  const sv = ['stafDariToken_', 'muCari_', 'muTab_', 'ujJadwalSemua_', 'ujsBasi_', 'catat_', 'bljKotor_'], simpan = {};
  sv.forEach((k) => { simpan[k] = g[k]; });
  try {
    const tulis = [], basi = [];
    g.muCari_ = () => ({ id: 'MU-1', nama: 'UAS Ganjil', baris: 5 });
    g.muTab_ = () => ({ getRange: (r, c) => ({ setValue: (v) => tulis.push([r, c, v]) }) });
    g.ujJadwalSemua_ = () => [{ masa: 'MU-1', idUjian: 'U1' }, { masa: 'MU-2', idUjian: 'U2' }];
    g.ujsBasi_ = (id) => basi.push(id); g.catat_ = () => {}; g.bljKotor_ = () => {};
    g.stafDariToken_ = () => ({ peran: 'Koordinator Kurikulum', nama: 'K' });
    let galat = ''; try { g.waStafMasaNilaiTerbuka('T', 'MU-1', true); } catch (e) { galat = e.message; }
    sama(/hanya untuk/.test(galat), true, 'kurikulum ditolak');
    g.stafDariToken_ = () => ({ peran: 'Kepala Sekolah', nama: 'Bu KS' });
    const r = g.waStafMasaNilaiTerbuka('T', 'MU-1', true);
    const kol = g.MU.HDR.indexOf('NILAI TERBUKA') + 1;
    sama([r.sukses, tulis[0][0], tulis[0][1], / · Bu KS$/.test(tulis[0][2]), basi], [true, 5, kol, true, ['U1']]);
    g.waStafMasaNilaiTerbuka('T', 'MU-1', false);
    sama(tulis[1][2], '', 'tutup = kosong');
    sama(g.muObj_({ 'NILAI TERBUKA': ' x ' }).nilaiTerbuka, 'x');
  } finally { sv.forEach((k) => { g[k] = simpan[k]; }); }
});

tes('cekKodeAksesSiswa_: nama beda huruf besar/kecil tetap cocok (v1.139.1)', () => {
  const simpan = g.getSheet;
  try {
    g.getSheet = () => ({ getDataRange: () => ({ getValues: () => [['ID Rombel', 'Nama Siswa', 'Tgl', 'Kode'], ['R1', 'SITI AMINAH', '', 'KODE01'], ['R1', 'Budi', '', 'KODE02']] }) });
    sama([g.cekKodeAksesSiswa_('R1', 'Siti Aminah', 'kode01'), g.cekKodeAksesSiswa_('R1', ' siti  aminah ', 'KODE01'), g.cekKodeAksesSiswa_('R1', 'Siti Aminah', 'SALAH1'),
      g.cekKodeAksesSiswa_('R2', 'Siti Aminah', 'KODE01'), g.cekKodeAksesSiswa_('R1', 'Budi', 'KODE02')], [true, true, false, false, true]);
  } finally { g.getSheet = simpan; }
});

// v1.140.0: nilai unit (Koordinator Unit mengunggah, Tutor Pengampu mengonfirmasi)
tes('nilai unit: kirim koordinator -> menunggu, hanya pengampu/pimpinan yang memutus, pengampu mengganti', () => {
  const sv = ['stafDariToken_', 'nuTab_', 'nilPeriode_', 'ubUnitSaya_', 'absWbRombel_', 'absKelas_', 'nuWbPerRombel_', 'ubPetaSiswa_', 'ubPetaUnit_', 'ubUtama_',
    'pgoTutorUnit_', 'nuSimpanBukti_', 'npKirim_', 'catat_', 'tulisSelSekaligus_', 'absTutorSaya_', 'nilInputInti_', 'absWaktu_'], simpan = {};
  sv.forEach((k) => { simpan[k] = g[k]; });
  try {
    const H = g.NU.HDR, v = [H.slice()], h = {}; H.forEach((x, i) => { h[x] = i; });
    const sh = { getLastRow: () => v.length, getRange: () => ({ setValues: (rows) => rows.forEach((r) => v.push(r.slice())) }) };
    g.nuTab_ = () => ({ sh, v, h });
    g.tulisSelSekaligus_ = (x, ed) => ed.forEach((e) => { v[e.r - 1][e.c - 1] = e.v; });
    g.nilPeriode_ = () => ({ tahun: '2026/2027', semester: 'Ganjil', smt: 1 });
    g.absWaktu_ = (() => { let n = 0; return () => '2026-12-14 10:0' + (n++); })();
    g.ubUnitSaya_ = (p) => (p.id === 'KU1' ? [{ id: 'LSR', nama: 'Losari' }] : []);
    g.ubPetaSiswa_ = () => ({ W1: { unit: 'LSR' }, W2: { unit: 'LSR' }, W3: { unit: '' } });
    g.ubPetaUnit_ = () => ({ LSR: { nama: 'Losari' }, SMP: { nama: 'Sampiran' } });
    g.ubUtama_ = () => 'SMP';
    const wb = [{ id: 'W1', nama: 'Ani' }, { id: 'W2', nama: 'Budi' }, { id: 'W3', nama: 'Cici' }];
    g.absWbRombel_ = () => wb.map((x) => Object.assign({}, x));
    g.nuWbPerRombel_ = () => ({ R1: wb.map((x) => Object.assign({}, x)) });
    g.absKelas_ = () => [{ idRombel: 'R1', namaRombel: '12A', kodeMapel: 'INF', namaMapel: 'Informatika', idTutor: 'T-EKA' }, { idRombel: 'R9', namaRombel: '7A', kodeMapel: 'INF', namaMapel: 'Informatika' }];
    g.pgoTutorUnit_ = (key, u) => (u === 'LSR' || u === 'SMP' ? 'T-EKA' : '');
    g.nuSimpanBukti_ = () => 'FOTO1';
    const notif = []; g.npKirim_ = (j, o) => notif.push([j, o]); g.catat_ = () => {};
    const KU = { id: 'KU1', nama: 'Patimah', peran: 'Koordinator Unit' }, EKA = { id: 'U-EKA', nama: 'Eka', peran: 'Tutor' }, LAIN = { id: 'U-X', nama: 'X', peran: 'Tutor' };
    // cakupan koordinator: hanya siswa Losari, hanya rombel yang punya siswa Losari
    sama(g.nuWbUnit_(KU, 'R1').map((w) => w.id), ['W1', 'W2']);
    sama(g.nuKelasKu_(KU).map((k) => k.idRombel + ':' + k.jumlahUnit), ['R1:2']);
    sama(g.nxlWb_(KU, { idRombel: 'R1' }).map((w) => w.id), ['W1', 'W2']);
    // kirim
    let me = KU; g.stafDariToken_ = () => me;
    const cache = g.CacheService.getScriptCache();
    cache.put('nxl_K1', JSON.stringify({ oleh: 'KU1', ku: true, idRombel: 'R1', kodeMapel: 'INF', jenis: 'UAS', tahun: '2026/2027', semester: 'Ganjil',
      ubah: [{ idWb: 'W1', baru: '80', lama: '40', ket: 'tugas nyata' }, { idWb: 'W2', baru: '75', lama: '', ket: '' }, { idWb: 'W3', baru: '90', lama: '', ket: '' }] }));
    let galat = ''; try { g.waStafNilaiUnitKirim('T', 'K1', { bukti: 'x', catatan: '' }); } catch (e) { galat = e.message; }
    sama(/catatan/.test(galat), true, 'catatan wajib');
    const r = g.waStafNilaiUnitKirim('T', 'K1', { bukti: 'x', catatan: 'Remedial poster' });
    sama([r.terkirim, v.length - 1, v[1][h.STATUS], v[1][h.PENGAMPU], v[1][h.UNIT], v[1][h.BUKTI]], [2, 2, 'Menunggu', 'T-EKA', 'LSR', 'FOTO1'], 'siswa Sampiran (W3) tidak ikut');
    sama([notif[0][0], notif[0][1].tutor], ['nilai_unit_tunggu', ['T-EKA']]);
    const batch = v[1][h.BATCH];
    // daftar & hak
    g.absTutorSaya_ = (p) => ({ id: p.id === 'U-EKA' ? 'T-EKA' : 'T-LAIN' });
    me = EKA; const dE = g.waStafNilaiUnitDaftar('T', {});
    sama([dE.data.length, dE.data[0].menunggu, dE.data[0].bolehPutus], [1, 2, true]);
    me = LAIN; sama(g.waStafNilaiUnitDaftar('T', {}).data.length, 0, 'tutor lain tidak melihat');
    galat = ''; try { g.waStafNilaiUnitPutus('T', batch, 'konfirmasi', ''); } catch (e) { galat = e.message; }
    sama(/tutor pengampu/.test(galat), true, 'tutor lain tidak boleh memutus');
    me = KU; galat = ''; try { g.waStafNilaiUnitPutus('T', batch, 'konfirmasi', ''); } catch (e) { galat = e.message; }
    sama(/tutor pengampu/.test(galat), true, 'koordinator tidak memutus sendiri');
    // konfirmasi oleh pengampu -> nilInputInti_ dengan semua nilai batch
    const tulis = []; g.nilInputInti_ = (p, d) => { tulis.push([p.peran, d]); return { tersimpan: d.nilai.length, ditolak: [] }; };
    me = EKA; const k = g.waStafNilaiUnitPutus('T', batch, 'konfirmasi', '');
    sama([k.tersimpan, tulis[0][1].jenis, tulis[0][1].nilai.map((x) => x.idWb + '=' + x.nilai), v[1][h.STATUS], v[2][h['DIPUTUS OLEH']]],
      [2, 'UAS', ['W1=80', 'W2=75'], 'Dikonfirmasi', 'Eka']);
    sama(notif[notif.length - 1][1].staf, ['KU1'], 'koordinator diberi tahu');
    // unggahan baru, lalu pengampu mengisi langsung -> Diganti pengampu
    cache.put('nxl_K2', JSON.stringify({ oleh: 'KU1', ku: true, idRombel: 'R1', kodeMapel: 'INF', jenis: 'UAS', tahun: '2026/2027', semester: 'Ganjil', ubah: [{ idWb: 'W2', baru: '70', lama: '75', ket: '' }] }));
    me = KU; g.waStafNilaiUnitKirim('T', 'K2', { bukti: 'x', catatan: 'Revisi nilai' });
    sama(v[3][h.STATUS], 'Menunggu');
    g.nuSetelahPengampu_(EKA, { idRombel: 'R1', kodeMapel: 'INF', namaMapel: 'Informatika', namaRombel: '12A' }, 'UAS', { W2: '78', W1: '85' });
    sama([v[3][h.STATUS], v[1][h.STATUS]], ['Diganti pengampu', 'Dikonfirmasi']);
    const akhir = notif[notif.length - 1][1];
    sama([akhir.staf, /Budi \(70 → 78\)/.test(akhir.isi), /Ani \(80 → 85\)/.test(akhir.isi)], [['KU1'], true, true]);
    // jalur konfirmasi tidak memicu hook
    g.NU_KONFIRMASI_ = true; const n0 = notif.length; g.nuSetelahPengampu_(EKA, { idRombel: 'R1', kodeMapel: 'INF' }, 'UAS', { W1: '10' }); g.NU_KONFIRMASI_ = false;
    sama(notif.length, n0);
  } finally { sv.forEach((k) => { g[k] = simpan[k]; }); }
});

tes('rencana remedial: data kelas tutor, simpan tugas per unit, ubah, nilai -> dinilai, kartu beranda', () => {
  const sv = ['stafDariToken_', 'rrTab_', 'nilPeriode_', 'absWaktu_', 'amuData_', 'rrPetaSim_', 'nilKelasBoleh_', 'muJadwalMasa_', 'absWbRombel_', 'ubWbNilai_',
    'ubPetaSiswa_', 'ubPetaUnit_', 'ubUtama_', 'jadBacaPm_', 'jadLengkapi_', 'jadBerlaku_', 'muCari_', 'muSemua_', 'ujBaca_', 'amuStatusAkses_', 'sbWbSiswa_',
    'npKirim_', 'catat_', 'brdLupakanSiswa_', 'ujsBasiBanyak_', 'tulisSelSekaligus_', 'absHariIni_', 'brdTgl_', 'ujTabel_', 'absKelasCek_', 'ujUbah_'], simpan = {};
  sv.forEach((k) => { simpan[k] = g[k]; });
  try {
    const H = g.RR.HDR, v = [H.slice()], h = {}; H.forEach((x, i) => { h[x] = i; });
    const rng = { setNumberFormat: () => rng, setValues: (rows) => rows.forEach((r) => v.push(r.slice())) };
    const sh = { getLastRow: () => v.length, getRange: () => rng };
    g.rrTab_ = () => ({ sh, v, h }); g.RR_MEMO_ = null;
    g.tulisSelSekaligus_ = (x, ed) => ed.forEach((e) => { v[e.r - 1][e.c - 1] = e.v; });
    g.nilPeriode_ = () => ({ tahun: '2026/2027', semester: 'Ganjil', smt: 1 });
    g.absWaktu_ = (() => { let n = 0; return () => '2026-12-14 10:' + String(n++).padStart(2, '0'); })();
    g.absHariIni_ = () => '2026-12-14';
    g.brdTgl_ = (n) => { const d = new Date(Date.UTC(2026, 11, 14 + n)); return d.toISOString().slice(0, 10); };
    const M = { id: 'M1', nama: 'UAS Ganjil', jenis: 'UAS', status: 'Aktif' };
    g.muCari_ = () => M; g.muSemua_ = () => [M];
    g.amuData_ = () => ({ kkmAturan: 70, kandidat: [
      { kunci: 'U1|E1|ani', idUjian: 'U1', idRombel: 'E1', rombel: '12A', mapel: 'Informatika', nama: 'Ani', nisn: '', jenis: 'Remedial', nilai: 50, kkm: 70, akses: { aktif: true } },
      { kunci: 'U1|E1|budi', idUjian: 'U1', idRombel: 'E1', rombel: '12A', mapel: 'Informatika', nama: 'Budi', nisn: '', jenis: 'Remedial', nilai: 60, kkm: 70, akses: null },
      { kunci: 'U1|E1|cici', idUjian: 'U1', idRombel: 'E1', rombel: '12A', mapel: 'Informatika', nama: 'Cici', nisn: '', jenis: 'Susulan', nilai: null, kkm: 70 },
      { kunci: 'U2|E1|ani', idUjian: 'U2', idRombel: 'E1', rombel: '12A', mapel: 'Matematika', nama: 'Ani', nisn: '', jenis: 'Remedial', nilai: 40, kkm: 70 }] });
    g.muJadwalMasa_ = () => [{ idUjian: 'U1', idMapel: 'M-INF' }, { idUjian: 'U2', idMapel: 'M-MTK' }];
    g.rrPetaSim_ = () => ({ 'M-INF': 'R1|INF', 'M-MTK': 'R1|MTK' });
    g.nilKelasBoleh_ = () => [{ idRombel: 'R1', kodeMapel: 'INF', namaMapel: 'Informatika', namaRombel: '12A' }];
    g.absKelasCek_ = (l, r, k) => l.filter((x) => x.idRombel === r && x.kodeMapel === k)[0] || null;
    g.absWbRombel_ = () => [{ id: 'W1', nama: 'Ani' }, { id: 'W2', nama: 'Budi' }, { id: 'W3', nama: 'Cici' }];
    g.ubWbNilai_ = (p, k, w) => w;
    g.ubPetaSiswa_ = () => ({ W1: { unit: 'LSR' } }); g.ubPetaUnit_ = () => ({ LSR: { nama: 'Losari' }, SMP: { nama: 'Sampiran' } }); g.ubUtama_ = () => 'SMP';
    g.jadBacaPm_ = () => ({ data: [{ aktif: true, idRombel: 'R1', kodeMapel: 'INF', unit: 'LSR', mulai: '08:00', selesai: '09:30', teksLokasi: 'Ruang 1' }] });
    g.jadLengkapi_ = (l) => l; g.jadBerlaku_ = (x, tg) => tg === '2026-12-19';
    const cabut = [], ajuUbah = [];
    const AJU = [{ 'Jenis': 'Remedial', 'Status': 'Menunggu Tutor', 'ID Ujian': 'U1', 'ID Rombel': 'E1', 'Nama Siswa': 'Budi', 'Alasan': 'mohon remedial', _baris: 3 },
      { 'Jenis': 'Remedial', 'Status': 'Menunggu Tutor', 'ID Ujian': 'U1', 'ID Rombel': 'E1', 'Nama Siswa': 'Cici', _baris: 4 }];
    g.ujBaca_ = (k) => (k === 'AJU' ? AJU : [{ 'ID Ujian': 'U1', 'ID Rombel': 'E1', 'Nama Siswa': 'Ani', 'Status': 'Terbuka', 'ID Permohonan': 'ANALISIS-1', _baris: 5 }]);
    g.ujUbah_ = (k, b, o) => ajuUbah.push([k, b, o.Status]);
    g.amuStatusAkses_ = (b, st) => { cabut.push([b.slice(), st]); return b.length; };
    g.sbWbSiswa_ = (r, n) => ({ id: { Ani: 'W1', Budi: 'W2' }[n] });
    const notif = []; g.npKirim_ = (j, o) => notif.push([j, o]); g.catat_ = () => {};
    const lupa = []; g.brdLupakanSiswa_ = (r, n) => lupa.push(n); g.ujsBasiBanyak_ = () => {};
    const EKA = { id: 'U-EKA', nama: 'Eka', peran: 'Tutor' };
    g.stafDariToken_ = () => EKA;
    // data: hanya kelas yang diampu, hanya remedial; tanggal tatap muka per unit
    const d = g.waStafRemedialData('T', {});
    sama(d.kelas[0].siswa.map((s) => !!s.aju), [false, true], 'pengajuan Budi tampil');
    sama([d.kelas.length, d.kelas[0].siswa.map((s) => s.nama + ':' + s.unit), d.kelas[0].tatapMuka.LSR.map((x) => x.tanggal + ' ' + x.jam), d.kelas[0].tatapMuka.SMP.length],
      [1, ['Ani:LSR', 'Budi:SMP'], ['2026-12-19 08:00–09:30'], 0]);
    // tanggal unit Sampiran wajib
    const dasar = { idMasa: 'M1', idUjian: 'U1', idRombel: 'E1', siswa: ['Ani', 'Budi'], bentuk: 'tugas', judul: 'Makalah keamanan data', instruksi: 'Tulis makalah 3 halaman tentang keamanan data pribadi.', cara: 'Dicetak, dikumpulkan saat tatap muka' };
    let galat = ''; try { g.waStafRemedialSimpan('T', Object.assign({}, dasar, { jadwal: { LSR: { tanggal: '2026-12-19', jam: '08:00–09:30' } } })); } catch (e) { galat = e.message; }
    sama(/Sampiran/.test(galat), true, 'unit tanpa tanggal ditolak');
    const r = g.waStafRemedialSimpan('T', Object.assign({}, dasar, { jadwal: { LSR: { tanggal: '2026-12-19', jam: '08:00–09:30', lokasi: 'Ruang 1' }, SMP: { tanggal: '2026-12-20' } } }));
    sama([r.jumlah, v.length - 1, v[1][h.STATUS], v[1][h.TANGGAL], v[2][h.TANGGAL], v[1][h.ROMBEL] + '|' + v[1][h.MAPEL], v[1][h.JENIS], v[1][h['WARGA BELAJAR']]],
      [2, 2, 'Aktif', '2026-12-19', '2026-12-20', 'R1|INF', 'UAS', 'W1']);
    sama([cabut[0][0], cabut[0][1]], [[5], 'Dicabut'], 'akses tertulis Ani yang masih terbuka dibatalkan');
    sama([ajuUbah, r.dialihkan], [[['AJU', 3, 'Dialihkan']], 1], 'pengajuan Budi dialihkan, Cici (bukan remedial di kelas ini) tidak');
    sama([g.rrRencanaSiswa_('U1', 'E1', 'ani').bentuk, g.rrRencanaSiswa_('U1', 'E1', 'Cici'), g.rrRencanaSiswa_('U2', 'E1', 'Ani')], ['tugas', null, null]);
    sama([notif[0][0], notif[0][1].siswa.sort(), notif[0][1].aksi], ['remedial_rencana', ['W1', 'W2'], 'beranda']);
    const kA = g.rrKartuSiswa_({ idRombel: 'E1', nama: 'Ani' });
    sama([kA.rr.length, kA.rr[0].bentuk, kA.rr[0].teksTanggal, kA.item[0].n], [1, 'tugas', 'Sabtu, 19 Desember 2026', '19 Des']);
    sama(g.rrKartuSiswa_({ idRombel: 'E1', nama: 'Cici' }), null, 'siswa yang tidak dicentang tidak menerima');
    // ubah: hanya Budi -> Ani batal (diberi tahu), Budi diganti baris baru
    const idLama = v[1][h.RENCANA];
    g.waStafRemedialSimpan('T', Object.assign({}, dasar, { siswa: ['Budi'], ganti: idLama, jadwal: { SMP: { tanggal: '2026-12-21' } } }));
    sama([v[1][h.STATUS], v[2][h.STATUS], v[3][h.STATUS], v[3][h.TANGGAL]], ['Batal', 'Diganti', 'Aktif', '2026-12-21']);
    sama([notif[notif.length - 1][1].siswa, /dibatalkan/.test(notif[notif.length - 1][1].judul)], [['W1'], true]);
    sama(g.rrKartuSiswa_({ idRombel: 'E1', nama: 'Ani' }), null, 'kartu Ani hilang');
    // admin remedial massal melihat rencana tugas aktif
    sama(Object.keys(g.rrTugasAktif_()), ['U1|E1|budi']);
    // nilai UAS Budi diisi -> Dinilai, kartu hilang; jenis lain / siswa lain tidak
    g.rrSetelahNilai_({ idRombel: 'R1', kodeMapel: 'INF' }, 'UTS', { W2: '80' });
    sama(v[3][h.STATUS], 'Aktif');
    g.rrSetelahNilai_({ idRombel: 'R1', kodeMapel: 'INF' }, 'UAS', { W2: '80' });
    sama([v[3][h.STATUS], g.rrKartuSiswa_({ idRombel: 'E1', nama: 'Budi' })], ['Dinilai', null]);
    // batal: rencana tidak aktif lagi
    galat = ''; try { g.waStafRemedialBatal('T', v[3][h.RENCANA], 'salah kelas'); } catch (e) { galat = e.message; }
    sama(/tidak aktif/.test(galat), true);
    // tutor bukan pengampu tidak melihat kelas
    g.nilKelasBoleh_ = () => [];
    sama(g.waStafRemedialData('T', {}).kelas.length, 0);
    // bentuk ujian: akses remedial tertulis dibuat
    g.nilKelasBoleh_ = () => [{ idRombel: 'R1', kodeMapel: 'INF', namaMapel: 'Informatika', namaRombel: '12A' }];
    const ak = []; g.ujTabel_ = () => ({ getLastRow: () => 9, getRange: () => ({ setNumberFormat() {}, setValues: (rows) => rows.forEach((x) => ak.push(x)) }) });
    g.waStafRemedialSimpan('T', { idMasa: 'M1', idUjian: 'U1', idRombel: 'E1', siswa: ['Ani'], bentuk: 'ujian', mulaiTanggal: '2027-01-05', mulaiJam: '08:00', selesaiTanggal: '2027-01-06', selesaiJam: '20:00' });
    // pengajuan remedial Ani tetap disetujui (akses tertulis) -> rencananya dibatalkan
    sama([g.rrBatalSiswa_('U1', 'E1', 'Ani', 'disetujui'), v[v.length - 1][h.STATUS], g.rrRencanaSiswa_('U1', 'E1', 'Ani')], [1, 'Batal', null]);
    const iJ = g.UJ.H.AKSES.indexOf('Jenis'), iP = g.UJ.H.AKSES.indexOf('ID Permohonan'), iN = g.UJ.H.AKSES.indexOf('Nama Siswa');
    sama([ak.length, ak[0][iJ], ak[0][iN], ak[0][iP], v[v.length - 1][h.BENTUK], v[v.length - 1][h['AKSES MULAI']]], [1, 'Remedial', 'Ani', v[v.length - 1][h.RENCANA], 'ujian', g.ujFmt_(g.ujMs_('2027-01-05', '08:00'), 'yyyy-MM-dd HH:mm')]);
  } finally { sv.forEach((k) => { g[k] = simpan[k]; }); g.RR_MEMO_ = null; }
});

tes('bayar gabungan: jadwal ujian per siswa, prioritas 1-5, alokasi sebagian, lunasi seluruhnya membuat tagihan ujian di muka', () => {
  const sv = ['taBaca_', 'muSemua_', 'absHariIni_', 'siswaDariSesi_', 'ksWb_', 'keuTagSemua_', 'keuBayarPeta_', 'ksTfBaca_', 'rfAturan_', 'keuSimpanBukti_', 'absBaca_',
    'rfKategori_', 'npKirim_', 'catat_', 'absLupakan_', 'aqrTagihan_', 'absWaktu_', 'bsAturan_', 'SpreadsheetApp'];
  const simpan = {}; sv.forEach((k) => { simpan[k] = g[k]; });
  try {
    g.taBaca_ = () => ({ label: '2026/2027', mulai: '2026-07-27', sesiPerSemester: 18, uts: 9, uas: 18, upk: 0, jumlahSemester: 2 });
    g.muSemua_ = () => [{ status: 'Ditetapkan', jenis: 'UTS', smt: 2, dari: '2027-01-20' }];
    g.absHariIni_ = () => '2026-12-14'; g.absWaktu_ = () => '2026-12-14 10:00';
    g.bsAturan_ = () => JSON.parse(JSON.stringify(g.BS.BAWAAN));
    // kelas X daftar Desember: UTS/UAS semester 1 sudah lewat; XI 4 ujian; XII 4 ujian + UPK
    const j = g.bpJadwalUjian_({ kelas: 10, akhir: 12, hari: '2026-12-14', a: g.bsAturan_() });
    sama([j.length, j.reduce((s, u) => s + u.jumlah, 0), j[0].jenis, j[0].tanggal, j[0].perkiraan, j[j.length - 1].jenis], [11, 300000, 'UTS', '2027-01-20', false, 'UPK']);
    sama([j[2].tahun, j[2].perkiraan], ['2027/2028', true]);
    // prioritas
    const P = (kategori, nama, jatuhTempo) => g.bpPrioritas_({ kategori, nama, jatuhTempo }, '2026-12-14');
    sama([P('DAF', 'Biaya Pendaftaran (DAF-1)', '2026-12-21'), P('AQR', 'Aktivasi QR ID Card', ''), P('DIK', 'Biaya Pendidikan (DAF-1)', '2027-02-01'), P('BPMCO', 'Biaya pendidikan non cut off', ''),
      P('ASM', 'ASAS 1 2026/2027', '2026-12-08'), P('BSUTS', 'Biaya UTS Semester 2 2026/2027', '2027-01-20'), P('LAIN', 'Seragam', '2027-05-01')], [1, 2, 3, 3, 4, 5, 6]);
    // data siswa: 4 tagihan (satu sedang diperiksa), lunasi seluruhnya
    const w = { id: 'W1', nama: 'Ani', namaRombel: 'Kelas 10', idRombel: 'R10', program: 'Paket C', aktif: true };
    const tags = [
      { id: 'T-UJ', nama: 'ASAS 1 2026/2027', kategori: 'ASM', jumlah: 25000, sasaran: 'Semua', jatuhTempo: '2026-12-08', aktif: true, tahun: '2026/2027' },
      { id: 'T-DIK', nama: 'Biaya Pendidikan (DAF-1)', kategori: 'DIK', jumlah: 1500000, sasaran: 'Siswa', nilaiSasaran: 'W1', jatuhTempo: '2027-02-01', aktif: true },
      { id: 'T-AQR', nama: 'Aktivasi QR ID Card', kategori: 'AQR', jumlah: 20000, sasaran: 'Semua', jatuhTempo: '', aktif: true },
      { id: 'T-UTS2', nama: 'Biaya UTS Semester 2 2026/2027', kategori: 'BSUTS', jumlah: 25000, sasaran: 'Siswa', nilaiSasaran: 'W1', jatuhTempo: '2027-01-20', aktif: true, tahun: '2026/2027', keterangan: 'UJ|UTS|2026/2027|2|M|' },
      { id: 'T-DAF', nama: 'Biaya Pendaftaran (DAF-1)', kategori: 'DAF', jumlah: 200000, sasaran: 'Siswa', nilaiSasaran: 'W1', jatuhTempo: '2026-12-21', aktif: true }
    ];
    g.keuTagSemua_ = () => ({ data: tags });
    g.keuBayarPeta_ = () => ({ bayar: { 'T-DAF|W1': 50000 }, ker: {} });
    const tf = [];
    g.ksTfBaca_ = () => ({ data: tf });
    const o = g.bpSiswa_(w);
    sama(o.tagihan.map((t) => [t.id, t.prioritas, t.sisa]), [['T-DAF', 1, 150000], ['T-AQR', 2, 20000], ['T-DIK', 3, 1500000], ['T-UJ', 4, 25000], ['T-UTS2', 5, 25000]]);
    sama([o.muka.length, o.muka[0].nama, o.totalSekarang, o.totalSemua], [10, 'Biaya UAS Semester 2 2026/2027', 1720000, 1720000 + 275000]);
    // alokasi sebagian 400rb: pendaftaran, QR, lalu pendidikan
    sama(g.bpAlokasi_(o.tagihan, 400000).rincian.map((r) => [r.id, r.jumlah]), [['T-DAF', 150000], ['T-AQR', 20000], ['T-DIK', 230000]]);
    // endpoint: lunasi seluruhnya -> 10 tagihan ujian di muka + 15 baris transfer
    const rowsTag = [], rowsTf = [];
    const lembar = (rows) => ({ getLastRow: () => 1, getRange: () => ({ setValues: (r) => r.forEach((x) => rows.push(x)) }), appendRow: (r) => rows.push(r) });
    g.absBaca_ = (nama, hdr) => ({ sh: lembar(nama === g.KS.TAB_TF ? rowsTf : rowsTag), h: Object.fromEntries(hdr.map((k, i) => [k, i])), v: [hdr] });
    g.siswaDariSesi_ = () => ({ nama: 'Ani', idRombel: 'E1' }); g.ksWb_ = () => w;
    g.rfAturan_ = () => ({ rekening: [{ bank: 'BRI', nomor: '1', atasNama: 'PKBM' }] });
    g.keuSimpanBukti_ = () => 'F1'; g.rfKategori_ = () => {}; g.npKirim_ = () => {}; g.catat_ = () => {}; g.absLupakan_ = () => {}; g.aqrTagihan_ = () => null;
    g.SpreadsheetApp = { flush() {} };
    let galat = '';
    try { g.waSiswaBayarGabungan('T', { lunasSemua: true, jumlah: 1720000, bukti: 'x' }); } catch (e) { galat = e.message; }
    sama(/berubah/.test(galat), true, 'total lunas harus sama');
    const r = g.waSiswaBayarGabungan('T', { lunasSemua: true, jumlah: 1995000, bukti: 'x' });
    sama([r.rincian.length, r.tagihanBaru, rowsTag.length, rowsTf.length], [15, 10, 10, 15]);
    const hT = g.KEU.HDR_TAG, hF = g.KS.HDR_TF;
    const tg0 = rowsTag[0];
    sama([tg0[hT.indexOf('KATEGORI')], tg0[hT.indexOf('NILAI SASARAN')], tg0[hT.indexOf('TAHUN PELAJARAN')], /\|2026\/2027\|2\|/.test(tg0[hT.indexOf('KETERANGAN')])], ['BSUAS', 'W1', '2026/2027', true]);
    // tagihan di muka dikenali Biaya Standar sebagai sejenis -> tidak ditagih ulang
    const baru = { id: 'X', kategori: 'BSUAS', nama: tg0[hT.indexOf('NAMA')], keterangan: tg0[hT.indexOf('KETERANGAN')], tahun: '2026/2027', sasaran: 'Siswa', nilaiSasaran: 'W1', aktif: true };
    sama(g.bsTagihanSejenis_([baru], 'UAS', '2026/2027', 2, '2027-03-29').length, 1);
    sama([rowsTf[0][hF.indexOf('TAGIHAN')], rowsTf[0][hF.indexOf('JUMLAH')], rowsTf[14][hF.indexOf('JUMLAH')], rowsTf[0][hF.indexOf('BUKTI')], /lunasi seluruhnya/.test(rowsTf[0][hF.indexOf('CATATAN SISWA')])],
      ['T-DAF', 150000, 50000, 'F1', true]);
    // sebagian dengan tagihan yang sedang diperiksa: tagihan terkunci dilewati
    tf.push({ status: 'Menunggu', idWb: 'W1', idTagihan: 'T-DAF', jumlah: 150000 });
    rowsTf.length = 0;
    const r2 = g.waSiswaBayarGabungan('T', { jumlah: 30000, bukti: 'x' });
    sama(r2.rincian.map((x) => x.nama), ['Aktivasi QR ID Card', 'Biaya Pendidikan (DAF-1)']);
  } finally { sv.forEach((k) => { g[k] = simpan[k]; }); }
});

tes('rincian biaya pendaftar: waktu bayar per item sampai kelas akhir + pilihan pembayaran', () => {
  const sv = ['taBaca_', 'muSemua_', 'absHariIni_', 'rlTagihanRinci_', 'aqrTagihan_', 'bsAturan_'];
  const simpan = {}; sv.forEach((k) => { simpan[k] = g[k]; });
  try {
    g.taBaca_ = () => ({ label: '2026/2027', mulai: '2026-07-27', sesiPerSemester: 18, uts: 9, uas: 18, upk: 0, jumlahSemester: 2 });
    g.muSemua_ = () => []; g.absHariIni_ = () => '2026-12-14'; g.aqrTagihan_ = () => ({ jumlah: 20000 });
    g.bsAturan_ = () => JSON.parse(JSON.stringify(g.BS.BAWAAN));
    g.rlTagihanRinci_ = () => [{ jenis: 'daftar', jumlah: 200000, jatuhTempo: '2026-12-21' }, { jenis: 'pendidikan', jumlah: 1500000, jatuhTempo: '2027-01-15' }];
    const j = g.bpJadwalPendaftar_({ 'KELAS TUJUAN': '10', PROGRAM: 'Paket C' });
    sama([j.item.length, j.total, j.item[0].prioritas, j.item[1].uraian, j.item[2].prioritas], [14, 2020000, 1, 'Aktivasi QR ID Card', 3]);
    const teks = g.bpTeksJadwal_(j);
    sama([/1\. Biaya pendaftaran .*Paling lambat 21 Desember 2026/.test(teks), /Biaya UTS Semester 2 2026\/2027 \(kelas 10\)/.test(teks), /Total seluruhnya sampai kelas akhir: Rp ?2\.020\.000/.test(teks)], [true, true, true]);
    sama(/1\. Biaya pendaftaran, 2\. Aktivasi QR ID Card, 3\. Biaya pendidikan, 4\. Biaya ujian yang sudah terlewati, 5\. Biaya ujian yang akan datang/.test(g.bpTeksPilihan_()), true);
  } finally { sv.forEach((k) => { g[k] = simpan[k]; }); }
});

tes('anti tagihan ujian dobel: tagihan umum ujian yang sama tidak mengenai siswa bertagihan pribadi (kecuali sudah dibayar)', () => {
  const simpan = { keuBayarPeta_: g.keuBayarPeta_ };
  try {
    const W1 = { id: 'W1', aktif: true }, W2 = { id: 'W2', aktif: true };
    const mk = () => [
      { id: 'T-UMUM', nama: 'Biaya UAS Semester 2 2026/2027', kategori: 'UJN', sasaran: 'Semua', jatuhTempo: '2027-03-29', aktif: true, tahun: '2026/2027' },
      { id: 'T-ASAS1', nama: 'ASAS 1 2026/2027', kategori: 'ASM', sasaran: 'Semua', jatuhTempo: '2026-12-08', aktif: true, tahun: '2026/2027' },
      { id: 'T-SERAGAM', nama: 'Seragam', kategori: 'LAIN', sasaran: 'Semua', aktif: true },
      { id: 'M-W1', nama: 'Biaya UAS Semester 2 2026/2027', kategori: 'BSUAS', sasaran: 'Siswa', nilaiSasaran: 'W1', jatuhTempo: '2027-03-29', aktif: true, tahun: '2026/2027',
        keterangan: 'Dilunasi di muka oleh siswa · UJ|UAS|2026/2027|2|MUKA|' }
    ];
    g.keuBayarPeta_ = () => ({ bayar: {}, ker: {} });
    let tags = g.bpKecualiPasang_(mk());
    const K = (id, w) => g.keuKena_(tags.find((t) => t.id === id), w);
    sama([K('T-UMUM', W1), K('T-UMUM', W2), K('M-W1', W1), K('T-ASAS1', W1), K('T-SERAGAM', W1)], [false, true, true, true, true]);
    // sudah membayar tagihan umum -> tagihan pribadi yang dikecualikan
    g.keuBayarPeta_ = () => ({ bayar: { 'T-UMUM|W1': 25000 }, ker: {} });
    tags = g.bpKecualiPasang_(mk());
    sama([K('T-UMUM', W1), K('M-W1', W1)], [true, false]);
    // salinan Supabase membawa daftar kecuali
    g.keuBayarPeta_ = () => ({ bayar: {}, ker: {} });
    tags = g.bpKecualiPasang_(mk());
    sama(g.ksbKecualiBaris_(tags), [['T-UMUM', 'W1']]);
  } finally { Object.assign(g, simpan); }
});

tes('penyesuaian kelas oleh promotor: kelas 12 -> 11 wajib alasan, dalam paket sama, surat terpisah', () => {
  const sv = ['rfAkun_', 'rfCari_', 'rlAturan_', 'rfSbPersen_', 'rlTagihanRinci_', 'rfSimpanBerkas_', 'rfUbah_', 'npKirim_', 'catat_', 'absHariIni_', 'kwKop_'], simpan = {};
  sv.forEach((k) => { simpan[k] = g[k]; });
  try {
    const dasar = { ID: 'DAF-1', SUMBER: 'Link', TAHAP: 'Menunggu Promotor', NAMA: 'PUTRI CONTOH', PROGRAM: 'Paket C', 'KELAS TUJUAN': '12', 'PROMOTOR KUNCI': 'P1',
      'PROMOTOR NAMA': 'Promotor A', WAKTU: '2026-12-14 09:00', DATA: JSON.stringify({ nama: 'PUTRI CONTOH', tanggalLahir: '2008-05-01', sekolahAsal: 'SMA X' }), KONFIRMASI: '[]', _baris: 7 };
    let x = Object.assign({}, dasar);
    const ubah = [], notif = [];
    g.rfAkun_ = () => ({ kunci: 'P1', nama: 'Promotor A', peran: 'Promotor' }); g.rfCari_ = () => x;
    g.rlAturan_ = () => ({ resmiDaftar: 200000, didik: { A: 1000000, B: 1300000, C: 1500000 }, cashback: 50000 });
    g.rfSbPersen_ = () => 10; g.rlTagihanRinci_ = () => []; g.rfSimpanBerkas_ = () => 'F-TTD'; g.catat_ = () => {};
    g.rfUbah_ = (k, b, o) => { ubah.push(o); Object.assign(x, o); }; g.npKirim_ = (k, o) => notif.push(o); g.absHariIni_ = () => '2026-12-14';
    const t = g.waRefTinjau('T', 'DAF-1');
    sama([t.kelasPilihan, t.kelasDipilih], [[10, 11, 12], '12']);
    const kirim = (d) => { try { g.waRefTinjauKirim('T', 'DAF-1', Object.assign({ biayaDaftar: 200000, biayaPendidikan: 1500000, jadwalPendidikan: '2027-01-15', ttd: 'x' }, d)); return ''; } catch (e) { return e.message; } };
    sama(/alasan penyesuaian kelas/.test(kirim({ kelas: 11, alasanKelas: 'rapor' })), true, 'alasan wajib');
    sama(/tidak tersedia/.test(kirim({ kelas: 9, alasanKelas: 'belum lulus paket B sama sekali' })), true, 'paket lain ditolak');
    sama(kirim({ kelas: 11, alasanKelas: 'Rapor terakhir baru semester 2 kelas 10, perlu menyelesaikan kelas 11.' }), '');
    sama([x['KELAS TUJUAN'], x['KELAS AWAL'], x.TAHAP, /12 → 11/.test(notif[0].isi)], ['11', '12', 'Menunggu Persetujuan', true]);
    const r = g.rlRingkas_(x, false);
    sama([r.kelas, r.kelasAwal, /semester 2 kelas 10/.test(r.alasanKelas)], ['11', '12', true]);
    sama(g.waRefTinjau('T', 'DAF-1').kelasDipilih, '12', 'pilihan pendaftar tetap terlihat');
    g.kwKop_ = () => ({ nama: 'PKBM Contoh', kepala: '' });
    const h = g.rlHtmlPenyesuaianKelas_(x, { nama: 'Admin', peran: 'Admin' });
    sama([/SURAT KETERANGAN PENYESUAIAN KELAS/.test(h), /<b>Kelas 12<\/b>/.test(h), /<b>Kelas 11<\/b>/.test(h), /perlu menyelesaikan kelas 11/.test(h)], [true, true, true, true]);
    // kembali ke kelas pilihan -> penyesuaian hilang
    x.TAHAP = 'Menunggu Promotor';
    sama(kirim({ kelas: 12 }), '');
    sama([x['KELAS TUJUAN'], x['KELAS AWAL'], g.rlKelasBeda_(x)], ['12', '', false]);
  } finally { sv.forEach((k) => { g[k] = simpan[k]; }); }
});

tes('penawaran kerja sama mitra lembaga: validasi, nomor, PDF 3 bagian dari aturan referral, email ke lembaga', () => {
  const sv = ['stafDariToken_', 'pmBaca_', 'pmTab_', 'rlAturan_', 'rfAturan_', 'rfSbPersen_', 'kwKop_', 'rlPdf_', 'rfFolder_', 'MailApp', 'catat_', 'absHariIni_', 'SpreadsheetApp', 'ttdKsNama_'], simpan = {};
  sv.forEach((k) => { simpan[k] = g[k]; });
  try {
    g.stafDariToken_ = () => ({ id: 'S1', nama: 'Bendahara A', peran: 'Bendahara' });
    const rows = [];
    g.pmBaca_ = () => rows.map((r, i) => Object.assign({ _baris: i + 2 }, Object.fromEntries(g.PM.HDR.map((h, j) => [h, String(r[j])]))));
    const sel = [];
    g.pmTab_ = () => ({ getLastRow: () => rows.length + 1, getRange: (r, c) => ({ setNumberFormat() { return this; }, setValues: (v) => rows.push(v[0].slice()), setValue: (val) => { sel.push([r, c, val]); rows[r - 2][c - 1] = val; } }) });
    g.rlAturan_ = () => ({ resmiDaftar: 200000, didik: { A: 1000000, B: 1300000, C: 1500000 }, cashback: 50000 });
    g.rfAturan_ = () => ({ minTarik: 150000 }); g.rfSbPersen_ = () => 10;
    g.kwKop_ = () => ({ nama: 'PKBM Contoh', kepala: 'Kepala Contoh', kota: 'Cirebon', baris: ['Jl. Contoh No. 1'] });
    g.ttdKsNama_ = (h) => h;
    let html = '';
    g.rlPdf_ = (h, nama) => { html = h; return { getBytes: () => [1, 2], getName: () => nama + '.pdf' }; };
    g.rfFolder_ = () => ({ createFile: () => ({ getId: () => 'FILE-1' }) });
    const mail = []; g.MailApp = { sendEmail: (...a) => mail.push(a) };
    g.catat_ = () => {}; g.absHariIni_ = () => '2026-12-15'; g.SpreadsheetApp = { flush() {} };
    const dasar = { jenis: 'Pondok Pesantren', lembaga: 'Pondok Pesantren Contoh', alamat: 'Jl. Pesantren No. 5, Desa Contoh', pimpinan: 'K.H. Contoh', jabatan: 'Pengasuh',
      email: 'ponpes@contoh.id', masa: 12 };
    const galat = (d) => { try { g.waStafMouKirim('T', d); return ''; } catch (e) { return e.message; } };
    sama(/jenis lembaga/.test(galat(Object.assign({}, dasar, { jenis: 'Perorangan' }))), true, 'harus lembaga');
    sama(/email/.test(galat(Object.assign({}, dasar, { email: 'salah' }))), true);
    // pratinjau: tidak tersimpan / tidak terkirim
    const pv = g.waStafMouKirim('T', Object.assign({ pratinjau: true }, dasar));
    sama([pv.mime, rows.length, mail.length], ['application/pdf', 0, 0]);
    const r = g.waStafMouKirim('T', dasar);
    sama([r.nomor, rows.length, mail.length, mail[0][0], rows[0][g.PM.HDR.indexOf('STATUS')], rows[0][g.PM.HDR.indexOf('BERKAS')]],
      ['001/PKS-MITRA/XII/2026', 1, 1, 'ponpes@contoh.id', 'Terkirim', 'FILE-1']);
    sama(mail[0][3].attachments.length, 1);
    // tiga bagian + skema dari aturan + konteks pesantren
    sama([/Perihal<\/td><td class="tt">:<\/td><td><b>Penawaran Kerja Sama/.test(html), /NOTA KESEPAHAMAN/.test(html), /HAK DAN KEWAJIBAN PIHAK PERTAMA/.test(html), /HAK DAN KEWAJIBAN PIHAK KEDUA/.test(html),
      /SKEMA PENDAPATAN MITRA PROMOTOR/.test(html), /Rp50\.000 \/ peserta/.test(html), /10% × pembayaran/.test(html), /Rp150\.000/.test(html), /santri/.test(html),
      /tidak diperkenankan menerima pembayaran tunai/.test(html), /Rp200\.000<\/b>/.test(html), /class="hal"/.test(html)], Array(12).fill(true));
    // contoh 2: 50.000 + 10% x 1.500.000 = 200.000; contoh 3: 50.000 + 50.000 + 250.000 = 350.000
    sama(g.pmContoh_(g.pmSkema_()).map((c) => c.jumlah), [50000, 200000, 350000]);
    // nomor berikutnya
    sama(g.waStafMouKirim('T', Object.assign({}, dasar, { jenis: 'LPK / P3MI (PJTKI)', lembaga: 'LPK Contoh' })).nomor, '002/PKS-MITRA/XII/2026');
    sama(/calon Pekerja Migran Indonesia/.test(html), true);
    // email gagal -> tercatat Gagal kirim, galat jelas
    g.MailApp = { sendEmail: () => { throw new Error('kuota habis'); } };
    sama(/email gagal dikirim/.test(galat(dasar)), true);
    sama(rows[2][g.PM.HDR.indexOf('STATUS')], 'Gagal kirim');
  } finally { sv.forEach((k) => { g[k] = simpan[k]; }); }
});

tes('unduh nilai ujian & templat diskusi per rombel: zip satu xlsx per mapel, kode format sama dengan per mapel, izin', () => {
  const sv = ['stafDariToken_', 'nuKoord_', 'nilPeran_', 'nilKelasBoleh_', 'nilPeriode_', 'absBaca_', 'nxlWb_', 'nuCatatanXlsx_', 'catat_',
    'dtKelasBoleh_', 'dtItem_', 'dtSiswa_', 'getSheet', 'kmCatat_'], simpan = {}, uSimpan = { newBlob: Utilities.newBlob, zip: Utilities.zip };
  sv.forEach((k) => { simpan[k] = g[k]; });
  const blob = (isi, tipe, nama) => ({ isi, nama, getName() { return this.nama; }, setName(n) { this.nama = n; return this; }, getBytes: () => Buffer.from(String(isi)) });
  Utilities.newBlob = blob;
  Utilities.zip = (bs, nama) => Object.assign(blob('zip', 'application/zip', nama), { berkas: bs.map((b) => b.nama), isiBerkas: bs });
  let zipTerakhir = null;
  const zipAsli = Utilities.zip;
  Utilities.zip = (bs, nama) => { const z = zipAsli(bs, nama); if (/\.zip$/.test(nama)) zipTerakhir = z; return z; };
  try {
    g.stafDariToken_ = () => ({ id: 'S1', nama: 'Tutor A', peran: 'Tutor' });
    g.nuKoord_ = () => false;
    g.nilPeran_ = () => ({ input: true });
    const per = { tahun: '2026/2027', semester: 'Ganjil' };
    g.nilPeriode_ = () => per;
    const kelas = [
      { idRombel: 'R1', namaRombel: 'C12 A', kodeMapel: 'MTK', namaMapel: 'Matematika' },
      { idRombel: 'R1', namaRombel: 'C12 A', kodeMapel: 'BIN', namaMapel: 'Bahasa Indonesia' },
      { idRombel: 'R2', namaRombel: 'C11 A', kodeMapel: 'MTK', namaMapel: 'Matematika' },
    ];
    g.nilKelasBoleh_ = () => kelas;
    let bacaNilai = 0;
    g.absBaca_ = () => { bacaNilai++; return { h: {}, v: [[]] }; };
    g.nxlWb_ = () => [{ id: 'WB-1', nisn: '1', nama: 'Siti' }];
    g.nuCatatanXlsx_ = () => ({}); g.catat_ = () => {};
    const r = g.waStafNilaiFormatRombel('T', { idRombel: 'R1', jenis: 'UTS' });
    sama([r.mapel, r.nama, bacaNilai], [2, 'Nilai_UTS_C12_A_SemuaMapel_Ganjil_2026-2027.zip', 1]);
    sama(zipTerakhir.berkas, ['Nilai_UTS_Bahasa_Indonesia_C12_A_Ganjil_2026-2027.xlsx', 'Nilai_UTS_Matematika_C12_A_Ganjil_2026-2027.xlsx']);
    // kode format di tiap file = kode unduh per mapel -> unggah per mapel tetap sah
    const sheet = (z, i) => z.isiBerkas[i].isi;
    sama(zipTerakhir.isiBerkas.map((x) => x.nama), zipTerakhir.berkas);
    const kodeMtk = g.nxlKode_('UTS', kelas[0], per);
    const satu = g.nxlFormatBuat_(g.stafDariToken_(), kelas[0], 'UTS', per);
    sama([satu.nama, /zip/.test(sheet(zipTerakhir, 1))], ['Nilai_UTS_Matematika_C12_A_Ganjil_2026-2027.xlsx', true]);
    sama(kodeMtk.split('|').slice(0, 4), ['NILAIv1', 'UTS', 'R1', 'MTK']);
    let galat = '';
    try { g.waStafNilaiFormatRombel('T', { idRombel: 'R9', jenis: 'UAS' }); } catch (e) { galat = e.message; }
    sama(/Tidak ada mapel di rombel ini/.test(galat), true);
    galat = '';
    try { g.waStafNilaiFormatRombel('T', { idRombel: 'R1', jenis: 'PTS' }); } catch (e) { galat = e.message; }
    sama(/Jenis nilai/.test(galat), true);

    // diskusi: mapel tanpa diskusi berjalan dilewati, tab jawaban dibaca sekali
    g.dtKelasBoleh_ = () => [
      { idMapel: 'M1', namaMapel: 'Matematika', idRombel: 'E1', namaRombel: 'C12 A' },
      { idMapel: 'M2', namaMapel: 'Sejarah', idRombel: 'E1', namaRombel: 'C12 A' },
      { idMapel: 'M3', namaMapel: 'Fisika', idRombel: 'E2', namaRombel: 'C11 A' },
    ];
    g.dtItem_ = (id) => ({ tahun: '2026/2027', item: id === 'M2' ? [] : [{ id: 'D-' + id, smt: 1, n: 1, label: 'Sesi 1 · Smt 1' }] });
    g.dtSiswa_ = () => [{ nama: 'Siti', k: 'siti', nisn: '1' }];
    let bacaJawab = 0;
    g.getSheet = () => ({ getDataRange: () => ({ getValues: () => { bacaJawab++; return [['h']]; } }) });
    g.kmCatat_ = () => {};
    const d = g.waStafDiskusiTemplatUnduhRombel('T', 'E1');
    sama([d.mapel, d.lewat, bacaJawab, d.nama], [1, ['Sejarah'], 1, 'Nilai_Diskusi_C12_A_SemuaMapel_2026_2027.zip']);
    sama(zipTerakhir.berkas, ['Nilai_Diskusi_Matematika_C12_A_2026_2027.xlsx']);
    g.dtItem_ = (id) => ({ tahun: '2026/2027', item: [] });
    galat = '';
    try { g.waStafDiskusiTemplatUnduhRombel('T', 'E1'); } catch (e) { galat = e.message; }
    sama(/semua mapel di rombel ini/.test(galat), true);

    // izin: fitur sama dengan unduh per mapel, cukup izin lihat (seperti waStafNilaiFormat)
    sama([g.izFitur_('waStafNilaiFormatRombel'), g.izFitur_('waStafNilaiUnitFormatRombel'), g.izFitur_('waStafDiskusiTemplatUnduhRombel')], ['nilaiRapor', 'nilaiUnit', 'nilai']);
    sama([g.izAksi_('waStafNilaiFormatRombel'), g.izAksi_('waStafNilaiUnitFormatRombel'), g.izAksi_('waStafDiskusiTemplatUnduhRombel')], ['lihat', 'lihat', g.izAksi_('waStafDiskusiTemplatUnduh')]);
  } finally { sv.forEach((k) => { g[k] = simpan[k]; }); Utilities.newBlob = uSimpan.newBlob; Utilities.zip = uSimpan.zip; }
});

tes('penawaran -> mitra promotor lembaga: hanya Admin/KS, email + sandi awal, wajib buat PIN, sandi awal gugur', () => {
  const sv = ['stafDariToken_', 'pmBaca_', 'pmTab_', 'eutPemilik_', 'mtrBaca_', 'mtrTab_', 'mtrUbah_', 'mtAktif_', 'rfWaktu_', 'catat_', 'rlKodeUntuk_', 'rfRekening_', 'rfNotif_', 'MailApp',
    'SpreadsheetApp', 'pepper_', 'kwKop_', 'hitung_', 'bacaHitung_', 'rlPdf_', 'rfFolder_', 'absHariIni_', 'ttdKsNama_'], simpan = {};
  sv.forEach((k) => { simpan[k] = g[k]; });
  try {
    let peran = 'Bendahara';
    g.stafDariToken_ = () => ({ id: 'S1', nama: 'Petugas', peran });
    const pRows = [Object.fromEntries(g.PM.HDR.map((h) => [h, '']))];
    Object.assign(pRows[0], { _baris: 2, 'ID': 'PKS-1', 'NOMOR': '001/PKS-MITRA/XII/2026', 'NAMA LEMBAGA': 'LPK Contoh', 'JENIS LEMBAGA': 'LPK / P3MI (PJTKI)',
      'ALAMAT': 'Jl. Contoh No. 1', 'PIMPINAN': 'Budi', 'JABATAN': 'Direktur', 'EMAIL': 'Info@LPK-Contoh.id', 'HP': '0812 3456 7890', 'STATUS': 'Terkirim',
      'WAKTU': '2026-12-01 09:00', 'MASA (BULAN)': '12', 'SKEMA': JSON.stringify({ cashback: 75000, resmiDaftar: 200000, persen: 10, didik: { A: 1, B: 2, C: 3 }, minTarik: 150000, usia: 21, bulanBatas: 8 }) });
    const pdf = []; g.rlPdf_ = (html, nama) => { pdf.push({ html, nama }); return { nama, getName: () => nama + '.pdf', getBytes: () => [] }; };
    g.rfFolder_ = () => ({ createFile: () => ({ getId: () => 'FILE-SAH-' + pdf.length }) });
    g.absHariIni_ = () => '2026-12-15'; g.ttdKsNama_ = (h) => h;
    g.pmBaca_ = () => pRows.map((r) => Object.assign({}, r));
    g.pmTab_ = () => ({ getRange: (b, c) => ({ setValue: (v) => { pRows[b - 2][g.PM.HDR[c - 1]] = v; } }) });
    let milik = { nama: 'Siswa Lain', jenis: 'akun siswa' }; g.eutPemilik_ = () => milik;
    const mRows = [];
    g.mtrBaca_ = () => mRows.map((r, i) => Object.assign({ _baris: i + 2 }, r));
    g.mtrTab_ = () => ({ getLastRow: () => mRows.length + 1, getRange: () => ({ setNumberFormat() { return this; }, setValues: (v) => mRows.push(Object.fromEntries(g.MTR.HDR.map((h, j) => [h, String(v[0][j])]))) }) });
    g.mtrUbah_ = (b, o) => Object.assign(mRows[b - 2], o);
    g.mtAktif_ = () => false; g.rfWaktu_ = () => '2026-12-15 10:00'; g.catat_ = () => {}; g.pepper_ = () => 'lada';
    const kode = []; g.rlKodeUntuk_ = (o) => kode.push(o.kunci); g.rfRekening_ = () => null; g.rfNotif_ = () => {};
    const mail = []; g.MailApp = { sendEmail: (...a) => mail.push(a) };
    g.SpreadsheetApp = { flush() {} }; g.kwKop_ = () => ({ nama: 'PKBM Contoh' });
    const hit = {}; g.hitung_ = (k) => (hit[k] = (hit[k] || 0) + 1); g.bacaHitung_ = (k) => hit[k] || 0;
    const galat = (fn) => { try { fn(); return ''; } catch (e) { return e.message; } };
    const d = { setuju: true, cara: 'Chat WhatsApp' };
    // Bendahara boleh membuat penawaran tetapi tidak memutuskan kemitraan
    sama(/hanya untuk Admin dan Kepala Sekolah/.test(galat(() => g.waStafMouTetapkanMitra('T', 'PKS-1', d))), true);
    sama(g.waStafMouData('T').bolehMitra, false);
    peran = 'Kepala Sekolah';
    sama(g.waStafMouData('T').bolehMitra, true);
    sama(/bersedia/.test(galat(() => g.waStafMouTetapkanMitra('T', 'PKS-1', { cara: 'Lisan' }))), true);
    sama(/keterangan/.test(galat(() => g.waStafMouTetapkanMitra('T', 'PKS-1', { setuju: true, cara: 'Lainnya' }))), true);
    sama([/sudah dipakai Siswa Lain \(akun siswa\)/.test(galat(() => g.waStafMouTetapkanMitra('T', 'PKS-1', d))), mRows.length], [true, 0], 'email milik akun lain ditolak');   // v1.193.1
    milik = null;
    const r = g.waStafMouTetapkanMitra('T', 'PKS-1', d);
    const m = mRows[0];
    sama([r.username, r.sandi, r.emailTerkirim, m['STATUS'], m['JENIS'], m['SANDI AWAL'], m['EMAIL'], m['HP'], m['NAMA'], m['ID PENAWARAN'], kode.length, pRows[0]['STATUS']],
      ['info@lpk-contoh.id', '123456', true, 'Aktif', 'Lembaga', 'Ya', 'info@lpk-contoh.id', '6281234567890', 'LPK Contoh', 'PKS-1', 1, 'Menjadi mitra']);
    sama([mail[0][0], /Sandi awal: 123456/.test(mail[0][2]), /WAJIB membuat PIN/.test(mail[0][2]), /\?mitra=masuk/.test(mail[0][2])], ['info@lpk-contoh.id', true, true, true]);
    // v1.147.0: draft MoU otomatis jadi Nota Kesepahaman SAH bertanggal saat diklik
    const h = pdf[0].html;
    sama([r.mouSah, r.tanggalSah, pRows[0]['MOU SAH'], pRows[0]['TANGGAL SAH'], pRows[0]['CARA SETUJU'], mail[0][3].attachments.length, /MoU yang telah SAH/.test(mail[0][2])],
      [true, '2026-12-15', 'FILE-SAH-1', '2026-12-15', 'Chat WhatsApp', 1, true]);
    sama([/\(DRAFT\)/.test(h), /Perihal/.test(h), /Pada hari ini <b>Selasa<\/b> tanggal <b>lima belas<\/b> bulan <b>Desember<\/b> tahun <b>dua ribu dua puluh enam<\/b> \(15 Desember 2026\)/.test(h),
      /sejak tanggal 15 Desember 2026 sampai dengan tanggal 14 Desember 2027/.test(h), /melalui chat WhatsApp/.test(h), /Informasi dan Transaksi Elektronik/.test(h),
      /Rp75\.000 \/ peserta/.test(h), /ketentuan PIHAK PERTAMA pada tanggal 1 Desember 2026 sebagaimana tercantum dalam draft/.test(h), /NOTA KESEPAHAMAN SAH · berlaku 15 Desember 2026 s\.d\. 14 Desember 2027/.test(h)],
      [false, false, true, true, true, true, true, true, true]);
    sama([g.pmTglAkhir_('2027-01-31', 1), g.pmTglAkhir_('2026-03-01', 6), g.pmHariIndo_('2027-01-01'), g.pmTerbilang_(2031), g.pmTerbilang_(11)], ['2027-02-27', '2026-08-31', 'Jumat', 'dua ribu tiga puluh satu', 'sebelas']);
    sama(g.waStafMouData('T').riwayat[0].mouSah, true);
    // terbitkan ulang (mitra lama sebelum v1.147.0): tanggal = tanggal dijadikan mitra
    sama(/sudah diterbitkan/.test(galat(() => g.waStafMouTerbitkanSah('T', 'PKS-1'))), true);
    pRows[0]['MOU SAH'] = ''; g.absHariIni_ = () => '2027-01-10';
    const t = g.waStafMouTerbitkanSah('T', 'PKS-1');
    sama([t.tanggalSah, pRows[0]['MOU SAH'], /Pada hari ini <b>Selasa<\/b>/.test(pdf[1].html), mail[1][3].attachments.length], ['2026-12-15', 'FILE-SAH-2', true, 1]);
    peran = 'Bendahara';
    sama(/hanya untuk Admin dan Kepala Sekolah/.test(galat(() => g.waStafMouTerbitkanSah('T', 'PKS-1'))), true);
    peran = 'Kepala Sekolah';
    sama(g.waStafMouData('T').riwayat[0].mitra.belumPin, true);
    // tidak dobel
    pRows[0]['STATUS'] = 'Terkirim';
    sama(/sudah terdaftar sebagai mitra/.test(galat(() => g.waStafMouTetapkanMitra('T', 'PKS-1', d))), true);
    // masuk pertama: email + sandi awal -> belum ada sesi, wajib buat PIN
    const a = g.waMitraMasuk(' INFO@lpk-contoh.id ', '123456');
    sama([a.sukses, a.wajibPin, !!a.tokenPin, a.token], [true, true, true, undefined]);
    sama(/terlalu mudah/.test(galat(() => g.waMitraBuatPin(a.tokenPin, '123456'))), true);
    sama(/Waktu membuat PIN habis/.test(galat(() => g.waMitraBuatPin('palsu', '481937'))), true);
    const b = g.waMitraBuatPin(a.tokenPin, '481937');
    sama([b.sukses, !!b.token, b.profil.nama, mRows[0]['SANDI AWAL']], [true, true, 'LPK Contoh', '']);
    sama(g.mitraDariToken_(b.token).id, m['ID']);
    sama(/habis|tidak berlaku/.test(galat(() => g.waMitraBuatPin(a.tokenPin, '592846'))), true);   // token sekali pakai
    // sandi awal tidak berlaku lagi; PIN baru berlaku lewat email maupun HP
    sama(g.waMitraMasuk('info@lpk-contoh.id', '123456').sukses, false);
    const c = g.waMitraMasuk('info@lpk-contoh.id', '481937');
    sama([c.sukses, c.wajibPin, !!c.token], [true, undefined, true]);
    sama(g.waMitraMasuk('081234567890', '481937').sukses, true);
  } finally { sv.forEach((k) => { g[k] = simpan[k]; }); }
});

tes('MoU: identitas PKBM dipisah (alamat, izin, akta, SK), titik dua sejajar, watermark tiap halaman, logo = assets/logo_kop.png', () => {
  const k = { nama: 'PKBM Tunas Harapan', kepala: 'Kepala Contoh', baris: ['Ijin Ops. 400.3.3.1/ 1990/Opr.PKBM/BPNF', 'Akta Notaris Saleh Bafadal, SH. No 37 Tanggal 30 Januari 2026, SK KEMENKUMHAM NOMOR AHU-0006604.AH.01.04.Tahun 2016',
    'Sekretariat : Keandra Living Sampiran, Jl. Living Raya No 63, Sampiran, Talun, Kab. Cirebon 45171', 'eMail : akademik@contoh.id'] };
  sama(g.pmIdentitasPkbm_(k), [
    ['Alamat', 'Keandra Living Sampiran, Jl. Living Raya No 63, Sampiran, Talun, Kab. Cirebon 45171'],
    ['Izin operasional', '400.3.3.1/ 1990/Opr.PKBM/BPNF'],
    ['Akta notaris', 'Saleh Bafadal, SH. No 37 Tanggal 30 Januari 2026'],
    ['SK Kemenkumham', 'Nomor AHU-0006604.AH.01.04.Tahun 2016']]);
  sama(g.pmIdentitasPkbm_({ baris: ['Jl. Merdeka 1, Kota Contoh'] }), [['Alamat', 'Jl. Merdeka 1, Kota Contoh']]);
  const sv = ['kwKop_', 'ttdKsNama_', 'rlKopHtml_'], simpan = {};
  sv.forEach((x) => { simpan[x] = g[x]; });
  try {
    g.kwKop_ = () => k; g.ttdKsNama_ = (h) => h; g.rlKopHtml_ = () => '<div>KOP</div>';
    const x = { nomor: '001/PKS-MITRA/XII/2026', tanggal: '2026-12-01', jenis: 'LPK / P3MI (PJTKI)', lembaga: 'LPK Contoh', legalitas: 'AHU 011332.01.30.tahun 2025',
      alamat: 'Jl raya contoh', pimpinan: 'Budi', jabatan: 'Ketua', masa: 12, catatan: '' };
    const s = { cashback: 50000, resmiDaftar: 200000, persen: 10, didik: { A: 1, B: 2, C: 3 }, minTarik: 150000, usia: 21, bulanBatas: 8 };
    for (const h of [g.pmHtml_(x, s, { nama: '', hp: '' }), g.pmHtml_(x, s, { nama: '', hp: '' }, { tanggal: '2026-12-15', cara: 'Lisan', ket: '' })]) {
      sama([/<td>: /.test(h), /<td class="lb">Izin operasional<\/td><td class="tt">:<\/td><td>400\.3\.3\.1/.test(h), /<td class="lb">Legalitas<\/td><td class="tt">:<\/td><td>AHU 011332/.test(h),
        /<body><div class="wm"><img src="data:image\/png;base64,iVBOR/.test(h), /\.wm\{position:fixed/.test(h)], [false, true, true, true, true]);
    }
  } finally { sv.forEach((x) => { g[x] = simpan[x]; }); }
  sama(g.LOGO_KOP_B64 === fs.readFileSync(path.join(akar, 'assets', 'logo_kop.png')).toString('base64'), true, 'LogoKop.gs tidak sama dengan assets/logo_kop.png: jalankan node tool/buat_logo_gs.js');
});

tes('kop surat: LOGO KOP kosong -> logo lembaga bawaan, proporsional (max 22 mm), teks kop tetap di tengah', () => {
  const simpan = g.kwKop_;
  try {
    g.kwKop_ = () => ({ nama: 'PKBM Contoh', baris: ['Jl. Contoh', 'x'.repeat(130)] });
    const a = g.rlKopHtml_();
    sama([a.indexOf(g.LOGO_KOP_B64) > 0, /max-width:22mm;max-height:22mm;width:auto;height:auto/.test(a), (a.match(/width:24mm/g) || []).length,
      /font-size:8\.5pt;white-space:nowrap">Jl\. Contoh/.test(a), /font-size:6\.5pt">x{130}/.test(a)], [true, true, 2, true, true]);
    g.kwKop_ = () => ({ nama: 'PKBM Contoh', baris: [], logo: 'QUJD' });
    const b = g.rlKopHtml_();
    sama([/base64,QUJD"/.test(b), b.indexOf(g.LOGO_KOP_B64) < 0, g.kluLogoBawaan_() === g.LOGO_KOP_B64], [true, true, true]);
  } finally { g.kwKop_ = simpan; }
});

tes('format nilai PER SISWA (1 siswa x banyak mapel): ujian UTS/UAS/Lainnya + diskusi, pratinjau -> terapkan per mapel, koordinator unit, izin', () => {
  const sv = ['stafDariToken_', 'nuKoord_', 'nilPeran_', 'nilKelasBoleh_', 'nuKelasKu_', 'nuUnitKu_', 'nuSemua_', 'nilPeriode_', 'absBaca_', 'nxlWb_', 'nxlZip_', 'catat_',
    'nxsBacaXlsx_', 'nilAturan_', 'nilDisBaca_', 'nilInputInti_', 'nuSimpanBukti_', 'nuKirimInti_', 'dtKelasBoleh_', 'dtItem_', 'dtSiswa_', 'dtNilaiAda_', 'getSheet',
    'kmCatat_', 'dtTulis_', 'nxlOnlineKtx_', 'nxlOnline_'], simpan = {};
  sv.forEach((k) => { simpan[k] = g[k]; });
  const galat = (fn) => { try { fn(); return ''; } catch (e) { return e.message; } };
  try {
    g.nilAturan_ = () => ({ blokir: false, kkm: 75 }); g.nxlOnlineKtx_ = () => ({});
    g.stafDariToken_ = () => ({ id: 'S1', nama: 'Tutor A', peran: 'Tutor' });
    let koord = false;
    g.nuKoord_ = () => koord;
    g.nilPeran_ = () => ({ input: true });
    const per = { tahun: '2026/2027', semester: 'Ganjil' };
    g.nilPeriode_ = () => per;
    const kelas = [
      { idRombel: 'R1', namaRombel: 'C12 A', kodeMapel: 'MTK', namaMapel: 'Matematika', namaTutor: 'Tutor A' },
      { idRombel: 'R1', namaRombel: 'C12 A', kodeMapel: 'BIN', namaMapel: 'Bahasa Indonesia', namaTutor: 'Tutor A' },
      { idRombel: 'R1', namaRombel: 'C12 A', kodeMapel: 'IPA', namaMapel: 'IPA', namaTutor: 'Tutor B' },
      { idRombel: 'R2', namaRombel: 'C11 A', kodeMapel: 'MTK', namaMapel: 'Matematika' },
    ];
    g.nilKelasBoleh_ = () => kelas; g.nuKelasKu_ = () => kelas.slice(0, 2);
    g.nuUnitKu_ = () => ({ nama: 'Losari' }); g.nuSemua_ = () => ({ data: [] });
    const siti = { id: 'WB-1', nisn: '11', nama: 'Siti' }, budi = { id: 'WB-2', nisn: '22', nama: 'Budi' };
    g.nxlWb_ = (p, k) => (k.kodeMapel === 'IPA' ? [budi] : [budi, siti]);
    const H = g.NIL.HDR_NILAI, baris = (o) => H.map((h) => (o[h] === undefined ? '' : o[h]));
    const tab = { h: Object.fromEntries(H.map((h, i) => [h, i])), v: [H,
      baris({ 'ROMBEL': 'R1', 'MAPEL': 'MTK', 'JENIS ASESMEN': 'UTS', 'WARGA BELAJAR': 'WB-1', 'NILAI': '70', 'TAHUN PELAJARAN': '2026/2027', 'SEMESTER': 'Ganjil' }),
      baris({ 'ROMBEL': 'R1', 'MAPEL': 'MTK', 'JENIS ASESMEN': 'UAS', 'WARGA BELAJAR': 'WB-2', 'NILAI': '90', 'TAHUN PELAJARAN': '2026/2027', 'SEMESTER': 'Ganjil' }),
      baris({ 'ROMBEL': 'R1', 'MAPEL': 'BIN', 'JENIS ASESMEN': 'UAS', 'WARGA BELAJAR': 'WB-1', 'NILAI': '60', 'TAHUN PELAJARAN': '2025/2026', 'SEMESTER': 'Genap' })] };
    g.absBaca_ = () => tab;
    let xml = '';
    g.nxlZip_ = (lembar, sheet, gaya, nama) => { xml = sheet; return { getBytes: () => [1] }; };
    g.catat_ = () => {};
    // daftar siswa rombel (gabungan semua mapel yang boleh dinilai)
    const ds = g.waStafNilaiSiswaDaftar('T', { idRombel: 'R1' });
    sama([ds.siswa.map((x) => x.nama + ':' + x.mapel), ds.mapel], [['Budi:3', 'Siti:2'], 3]);
    // unduh: baris = mapel siswa itu (urut nama), nilai lama terisi, hanya semester berjalan
    const f = g.waStafNilaiSiswaFormat('T', { idRombel: 'R1', idWb: 'WB-1' });
    sama([f.nama, f.mapel], ['Nilai_Ujian_Siswa_Siti_C12_A_Ganjil_2026-2027.xlsx', 2]);
    const isi = g.dpkBacaSheet_(xml, []);
    sama(isi[7], ['NO', 'KODE MAPEL', 'MATA PELAJARAN', 'NILAI UTS', 'KET. UTS', 'NILAI UAS', 'KET. UAS', 'NILAI UJIAN LAINNYA', 'KET. LAINNYA', 'TUTOR']);
    sama([isi[8][1], isi[8][3], isi[8][5], isi[9][1], isi[9][3], isi[9][5]], ['BIN', '', '', 'MTK', '70', '']);
    sama(isi[3][1].split('|').slice(0, 5), ['NILAISv1', 'R1', 'WB-1', '2026/2027', 'Ganjil']);
    sama(/bukan siswa aktif|tidak punya mapel/.test(galat(() => g.waStafNilaiSiswaFormat('T', { idRombel: 'R1', idWb: 'WB-9' }))), true);
    // unggah: ubah UAS MTK, UTS MTK sama, UTS BIN tidak sah, IPA (bukan mapel siswa) ditolak
    const ubahIsi = isi.map((r) => r.slice());
    ubahIsi[9][5] = '85,5'; ubahIsi[9][6] = 'remedial'; ubahIsi[8][3] = '120'; ubahIsi[8][7] = '77';
    ubahIsi.push(['3', 'IPA', 'IPA', '80']);
    g.nxsBacaXlsx_ = () => ubahIsi;
    g.nilDisBaca_ = () => [];
    const pv = g.waStafNilaiSiswaPratinjau('T', { idRombel: 'R1', idWb: 'WB-1', b64: 'x' });
    sama([pv.ubah.map((u) => u.nama + '=' + u.baru), pv.sama, pv.mapel, pv.ditolak.length], [['Bahasa Indonesia · Ujian Lainnya=77', 'Matematika · UAS=85.5'], 1, 2, 2]);
    sama([/Bahasa Indonesia \(UTS\)/.test(pv.ditolak[0]), /IPA bukan mapel siswa/.test(pv.ditolak[1])], [true, true]);
    // salah siswa / kode diubah / file per mapel
    sama(/siswa lain/.test(galat(() => g.waStafNilaiSiswaPratinjau('T', { idRombel: 'R1', idWb: 'WB-2', b64: 'x' }))), true);
    const palsu = ubahIsi.map((r) => r.slice()); palsu[3][1] = palsu[3][1].replace('WB-1', 'WB-2');
    g.nxsBacaXlsx_ = () => palsu;
    sama(/tidak sah/.test(galat(() => g.waStafNilaiSiswaPratinjau('T', { idRombel: 'R1', b64: 'x' }))), true);
    palsu[3][1] = g.nxlKode_('UTS', kelas[0], per);
    sama(/PER MAPEL/.test(galat(() => g.waStafNilaiSiswaPratinjau('T', { idRombel: 'R1', b64: 'x' }))), true);
    // terapkan: satu nilInputInti_ per (mapel x jenis); pratinjau sekali pakai
    const input = [];
    g.nilInputInti_ = (p, d) => { input.push(d); return { tersimpan: d.nilai.length, ditolak: [] }; };
    const tr = g.waStafNilaiSiswaTerapkan('T', pv.kunci);
    sama([tr.tersimpan, input.map((d) => d.kodeMapel + '/' + d.jenis + '/' + d.nilai[0].idWb + '/' + d.nilai[0].nilai + '/' + d.nilai[0].ket)],
      [2, ['BIN/Lainnya/WB-1/77/', 'MTK/UAS/WB-1/85.5/remedial']]);
    sama(/kedaluwarsa/.test(galat(() => g.waStafNilaiSiswaTerapkan('T', pv.kunci))), true);
    // koordinator unit: tidak langsung tersimpan; dikirim per (mapel x jenis) dengan satu bukti
    koord = true;
    g.stafDariToken_ = () => ({ id: 'K1', nama: 'Koord Losari', peran: 'Koordinator Unit' });
    g.nxsBacaXlsx_ = () => ubahIsi;
    const pk = g.waStafNilaiUnitSiswaPratinjau('T', { idRombel: 'R1', idWb: 'WB-1', b64: 'x' });
    sama([pk.ku, pk.ubah.length], [true, 2]);
    sama(/tutor pengampu/.test(galat(() => g.waStafNilaiSiswaTerapkan('T', pk.kunci))), true);
    sama(/catatan/.test(galat(() => g.waStafNilaiUnitSiswaKirim('T', pk.kunci, { catatan: 'x' }))), true);
    let bukti = 0; const kirim = [];
    g.nuSimpanBukti_ = () => { bukti++; return 'F1'; };
    g.nuKirimInti_ = (p, d, cat, b) => { kirim.push([d.kodeMapel, d.jenis, cat, b].join('/')); return { terkirim: d.ubah.length, batch: 'NU-' + kirim.length }; };
    const kk = g.waStafNilaiUnitSiswaKirim('T', pk.kunci, { catatan: 'Remedial tugas nyata', bukti: 'data:image/jpeg;base64,AA' });
    sama([kk.terkirim, bukti, kirim], [2, 1, ['BIN/Lainnya/Remedial tugas nyata/F1', 'MTK/UAS/Remedial tugas nyata/F1']]);
    g.stafDariToken_ = () => ({ id: 'S1', nama: 'Tutor A', peran: 'Tutor' }); koord = false;
    sama(/hanya untuk Koordinator Unit/.test(galat(() => g.waStafNilaiUnitSiswaFormat('T', { idRombel: 'R1', idWb: 'WB-1' }))), true);

    // ---- diskusi per siswa ----
    g.dtKelasBoleh_ = () => [
      { idMapel: 'M1', namaMapel: 'Matematika', idRombel: 'E1', namaRombel: 'C12 A' },
      { idMapel: 'M2', namaMapel: 'Sejarah', idRombel: 'E1', namaRombel: 'C12 A' },
      { idMapel: 'M3', namaMapel: 'Fisika', idRombel: 'E1', namaRombel: 'C12 A' },
    ];
    const item = {
      M1: [{ id: 'D11', smt: 1, n: 1, label: 'Sesi 1 · Smt 1', judul: 'a' }, { id: 'D12', smt: 1, n: 2, label: 'Sesi 2 · Smt 1', judul: 'b' }],
      M2: [{ id: 'D22', smt: 1, n: 2, label: 'Sesi 2 · Smt 1', judul: 'c' }, { id: 'D23', smt: 1, n: 3, label: 'Sesi 3 · Smt 1', judul: 'd' }],
      M3: [],
    };
    g.dtItem_ = (id) => ({ tahun: '2026/2027', item: item[id] });
    g.dtSiswa_ = (r) => (r.m.idMapel === 'M2' ? [{ nama: 'Siti', k: 'siti', nisn: '11' }] : [{ nama: 'Siti', k: 'siti', nisn: '11' }, { nama: 'Budi', k: 'budi', nisn: '' }]);
    g.dtNilaiAda_ = (id) => (id === 'M1' ? { 'D11|siti': { baris: 5, nilai: '80' } } : {});
    g.getSheet = () => ({ getDataRange: () => ({ getValues: () => [['h']] }) });
    g.kmCatat_ = () => {};
    const dd = g.waStafDiskusiSiswaDaftar('T', 'E1');
    sama(dd.siswa.map((x) => x.nama + ':' + x.mapel), ['Budi:2', 'Siti:3']);
    const du = g.waStafDiskusiSiswaUnduh('T', 'E1', 'Siti');
    sama([du.nama, du.mapel, du.diskusi, du.lewat], ['Nilai_Diskusi_Siswa_Siti_C12_A_2026_2027.xlsx', 2, 3, ['Fisika']]);
    const di = g.dpkBacaSheet_(xml, []);
    sama(di[7], ['NO', 'MATA PELAJARAN', 'Sesi 1 · Smt 1', 'Sesi 2 · Smt 1', 'Sesi 3 · Smt 1', 'ID MAPEL', 'ID DISKUSI']);
    sama([di[8].slice(1), di[9].slice(1)], [['Matematika', '80', '', '–', 'M1', 'D11,D12,'], ['Sejarah', '–', '', '', 'M2', ',D22,D23']]);
    const du2 = di.map((r) => r.slice());
    du2[8][2] = '80'; du2[8][3] = '75'; du2[9][4] = '101'; du2[9][2] = '50';
    g.nxsBacaXlsx_ = () => du2;
    const dp = g.waStafDiskusiSiswaPratinjau('T', 'E1', 'x');
    sama([dp.ubah.map((u) => u.label + '=' + u.baru), dp.sama, dp.ditolak.length], [['Matematika · Sesi 2 · Smt 1=75'], 1, 1]);
    const ditulis = [];
    g.dtTulis_ = (p, grup) => { ditulis.push(grup.map((x) => x.m.idMapel + ':' + x.ubah.map((u) => u.idMateri + '=' + u.baru).join(','))); return { tersimpan: 1 }; };
    sama(/rombel lain/.test(galat(() => g.waStafDiskusiSiswaTerapkan('T', 'E2', dp.kunci))), true);
    sama([g.waStafDiskusiSiswaTerapkan('T', 'E1', dp.kunci).tersimpan, ditulis], [1, [['M1:D12=75']]]);
    // nama siswa / kolom ID diubah -> ditolak
    const du3 = di.map((r) => r.slice()); du3[1][1] = 'Budi';
    g.nxsBacaXlsx_ = () => du3;
    sama(/sudah diubah/.test(galat(() => g.waStafDiskusiSiswaPratinjau('T', 'E1', 'x'))), true);
    const du4 = di.map((r) => r.slice()); du4[8][6] = 'D12,D11,';
    g.nxsBacaXlsx_ = () => du4;
    sama(/sudah diubah/.test(galat(() => g.waStafDiskusiSiswaPratinjau('T', 'E1', 'x'))), true);

    // izin: fitur sama dengan format per mapel; unduh/pratinjau cukup lihat, terapkan/kirim = ubah
    sama(['waStafNilaiSiswaDaftar', 'waStafNilaiSiswaFormat', 'waStafNilaiSiswaPratinjau', 'waStafNilaiSiswaTerapkan', 'waStafNilaiUnitSiswaFormat', 'waStafNilaiUnitSiswaKirim',
      'waStafDiskusiSiswaDaftar', 'waStafDiskusiSiswaUnduh', 'waStafDiskusiSiswaPratinjau', 'waStafDiskusiSiswaTerapkan'].map((f) => g.izFitur_(f) + ':' + g.izAksi_(f)),
    ['nilaiRapor:lihat', 'nilaiRapor:lihat', 'nilaiRapor:lihat', 'nilaiRapor:ubah', 'nilaiUnit:lihat', 'nilaiUnit:ubah',
      'nilai:lihat', 'nilai:' + g.izAksi_('waStafDiskusiTemplatUnduh'), 'nilai:lihat', 'nilai:ubah']);
    sama([g.SHEET_MEMO_TULIS.test('waStafNilaiSiswaTerapkan'), g.SHEET_MEMO_TULIS.test('waStafNilaiUnitSiswaKirim'), g.SHEET_MEMO_TULIS.test('waStafDiskusiSiswaTerapkan')], [true, true, true]);
  } finally { sv.forEach((k) => { g[k] = simpan[k]; }); }
});

tes('format nilai PER ROMBEL (banyak siswa x banyak mapel): leger ujian per jenis + diskusi daftar siswa x mapel, keterangan lama tetap, cache besar', () => {
  const sv = ['stafDariToken_', 'nuKoord_', 'nilPeran_', 'nilKelasBoleh_', 'nuKelasKu_', 'nuUnitKu_', 'nuSemua_', 'nilPeriode_', 'absBaca_', 'nxlWb_', 'nxlZip_', 'catat_',
    'nxsBacaXlsx_', 'nilAturan_', 'nilDisBaca_', 'nilInputInti_', 'nuSimpanBukti_', 'nuKirimInti_', 'dtKelasBoleh_', 'dtItem_', 'dtSiswa_', 'dtNilaiAda_', 'getSheet',
    'kmCatat_', 'dtTulis_', 'nxlOnlineKtx_', 'nxlOnline_'], simpan = {};
  sv.forEach((k) => { simpan[k] = g[k]; });
  const galat = (fn) => { try { fn(); return ''; } catch (e) { return e.message; } };
  try {
    g.nilAturan_ = () => ({ blokir: false, kkm: 75 }); g.nxlOnlineKtx_ = () => ({});
    g.stafDariToken_ = () => ({ id: 'S1', nama: 'Tutor A', peran: 'Tutor' });
    let koord = false;
    g.nuKoord_ = () => koord;
    g.nilPeran_ = () => ({ input: true });
    const per = { tahun: '2026/2027', semester: 'Ganjil' };
    g.nilPeriode_ = () => per;
    const kelas = [
      { idRombel: 'R1', namaRombel: 'C12 A', kodeMapel: 'MTK', namaMapel: 'Matematika' },
      { idRombel: 'R1', namaRombel: 'C12 A', kodeMapel: 'BIN', namaMapel: 'Bahasa Indonesia' },
      { idRombel: 'R1', namaRombel: 'C12 A', kodeMapel: 'IPA', namaMapel: 'IPA' },
    ];
    g.nilKelasBoleh_ = () => kelas; g.nuKelasKu_ = () => kelas;
    g.nuUnitKu_ = () => ({ nama: 'Losari' }); g.nuSemua_ = () => ({ data: [] });
    const siti = { id: 'WB-1', nisn: '11', nama: 'Siti' }, budi = { id: 'WB-2', nisn: '22', nama: 'Budi' };
    g.nxlWb_ = (p, k) => (k.kodeMapel === 'IPA' ? [budi] : [budi, siti]);
    const H = g.NIL.HDR_NILAI, baris = (o) => H.map((h) => (o[h] === undefined ? '' : o[h]));
    const dasar = { 'ROMBEL': 'R1', 'TAHUN PELAJARAN': '2026/2027', 'SEMESTER': 'Ganjil', 'JENIS ASESMEN': 'UTS' };
    g.absBaca_ = () => ({ h: Object.fromEntries(H.map((h, i) => [h, i])), v: [H,
      baris(Object.assign({}, dasar, { 'MAPEL': 'MTK', 'WARGA BELAJAR': 'WB-1', 'NILAI': '70' })),
      baris(Object.assign({}, dasar, { 'MAPEL': 'MTK', 'WARGA BELAJAR': 'WB-2', 'NILAI': '60', 'KETERANGAN': 'susulan' })),
      baris(Object.assign({}, dasar, { 'MAPEL': 'MTK', 'WARGA BELAJAR': 'WB-2', 'NILAI': '99', 'JENIS ASESMEN': 'UAS' }))] });
    let xml = '';
    g.nxlZip_ = (lembar, sheet, gaya, nama) => { xml = sheet; return { getBytes: () => [1] }; };
    g.catat_ = () => {};
    const f = g.waStafNilaiLegerFormat('T', { idRombel: 'R1', jenis: 'UTS' });
    sama([f.nama, f.siswa, f.mapel], ['Leger_UTS_C12_A_Ganjil_2026-2027.xlsx', 2, 3]);
    const isi = g.dpkBacaSheet_(xml, []);
    sama([isi[6].slice(4), isi[7].slice(3)], [['BIN', 'IPA', 'MTK'], ['NAMA', 'Bahasa Indonesia', 'IPA', 'Matematika']]);
    sama([isi[8].slice(3), isi[9].slice(3)], [['Budi', '', '', '60'], ['Siti', '', '–', '70']]);
    const ub = isi.map((r) => r.slice());
    ub[8][5] = '90'; ub[8][6] = '88'; ub[9][4] = 'abc'; ub[9][5] = '80';
    g.nxsBacaXlsx_ = () => ub;
    g.nilDisBaca_ = () => [];
    const pv = g.waStafNilaiLegerPratinjau('T', { idRombel: 'R1', jenis: 'UTS', b64: 'x' });
    sama([pv.ubah.map((u) => u.nama + '=' + u.baru), pv.jumlah, pv.sama, pv.mapel], [['Budi · IPA=90', 'Budi · Matematika=88'], 2, 1, 2]);
    sama([pv.ditolak.length, /Siti · Bahasa Indonesia: "abc"/.test(pv.ditolak[0]), /Siti · IPA: siswa ini tidak dapat Anda nilai/.test(pv.ditolak[1])], [2, true, true]);
    sama(/SALAH JENIS/.test(galat(() => g.waStafNilaiLegerPratinjau('T', { idRombel: 'R1', jenis: 'UAS', b64: 'x' }))), true);
    const tukar = ub.map((r) => r.slice()); tukar[6][4] = 'MTK'; tukar[6][6] = 'BIN';
    g.nxsBacaXlsx_ = () => tukar;
    sama(/urutan kolom mapel/.test(galat(() => g.waStafNilaiLegerPratinjau('T', { idRombel: 'R1', jenis: 'UTS', b64: 'x' }))), true);
    const input = [];
    g.nilInputInti_ = (p, d) => { input.push(d.kodeMapel + '/' + d.jenis + '/' + d.nilai.map((n) => n.idWb + '=' + n.nilai + ':' + n.ket).join(',')); return { tersimpan: d.nilai.length, ditolak: [] }; };
    sama([g.waStafNilaiLegerTerapkan('T', pv.kunci).tersimpan, input], [2, ['IPA/UTS/WB-2=90:', 'MTK/UTS/WB-2=88:susulan']]);
    // koordinator unit: kirim per mapel
    koord = true; g.stafDariToken_ = () => ({ id: 'K1', nama: 'Koord', peran: 'Koordinator Unit' });
    g.nxsBacaXlsx_ = () => ub;
    const pk = g.waStafNilaiUnitLegerPratinjau('T', { idRombel: 'R1', jenis: 'UTS', b64: 'x' });
    sama(/tutor pengampu/.test(galat(() => g.waStafNilaiLegerTerapkan('T', pk.kunci))), true);
    const kirim = []; g.nuSimpanBukti_ = () => 'F1';
    g.nuKirimInti_ = (p, d) => { kirim.push(d.kodeMapel); return { terkirim: d.ubah.length, batch: 'B' + kirim.length }; };
    sama([g.waStafNilaiUnitLegerKirim('T', pk.kunci, { catatan: 'Remedial nyata', bukti: 'data:image/jpeg;base64,AA' }).terkirim, kirim], [2, ['IPA', 'MTK']]);
    koord = false; g.stafDariToken_ = () => ({ id: 'S1', nama: 'Tutor A', peran: 'Tutor' });

    // ---- diskusi per rombel ----
    g.dtKelasBoleh_ = () => [
      { idMapel: 'M1', namaMapel: 'Matematika', idRombel: 'E1', namaRombel: 'C12 A' },
      { idMapel: 'M2', namaMapel: 'Sejarah', idRombel: 'E1', namaRombel: 'C12 A' },
      { idMapel: 'M3', namaMapel: 'Fisika', idRombel: 'E1', namaRombel: 'C12 A' },
    ];
    const item = {
      M1: [{ id: 'D11', smt: 1, n: 1, label: 'Sesi 1 · Smt 1', judul: 'a' }, { id: 'D12', smt: 1, n: 2, label: 'Sesi 2 · Smt 1', judul: 'b' }],
      M2: [{ id: 'D22', smt: 1, n: 2, label: 'Sesi 2 · Smt 1', judul: 'c' }, { id: 'D23', smt: 1, n: 3, label: 'Sesi 3 · Smt 1', judul: 'd' }],
      M3: [],
    };
    g.dtItem_ = (id) => ({ tahun: '2026/2027', item: item[id] });
    g.dtSiswa_ = (r) => (r.m.idMapel === 'M2' ? [{ nama: 'Siti', k: 'siti', nisn: '11' }] : [{ nama: 'Siti', k: 'siti', nisn: '11' }, { nama: 'Budi', k: 'budi', nisn: '' }]);
    g.dtNilaiAda_ = (id) => (id === 'M1' ? { 'D11|siti': { baris: 5, nilai: '80' } } : {});
    g.getSheet = () => ({ getDataRange: () => ({ getValues: () => [['h']] }) });
    g.kmCatat_ = () => {};
    const du = g.waStafDiskusiRombelUnduh('T', 'E1');
    sama([du.nama, du.siswa, du.mapel, du.baris, du.lewat], ['Nilai_Diskusi_Rombel_C12_A_2026_2027.xlsx', 2, 2, 3, ['Fisika']]);
    const di = g.dpkBacaSheet_(xml, []);
    sama(di[7], ['NO', 'NAMA SISWA', 'MATA PELAJARAN', 'Sesi 1 · Smt 1', 'Sesi 2 · Smt 1', 'Sesi 3 · Smt 1', 'ID MAPEL', 'ID DISKUSI']);
    sama([di[8].slice(1, 6), di[9].slice(1, 6), di[10].slice(1, 6)], [['Budi', 'Matematika', '', '', '–'], ['Siti', 'Matematika', '80', '', '–'], ['Siti', 'Sejarah', '–', '', '']]);
    const d2 = di.map((r) => r.slice()); d2[8][3] = '65'; d2[10][5] = '70'; d2[9][3] = '80';
    const urut = [d2[0], d2[1], d2[2], d2[3], d2[4], d2[5], d2[6], d2[7], d2[10], d2[8], d2[9]];   // diurutkan ulang di Excel: tetap sah
    g.nxsBacaXlsx_ = () => urut;
    const dp = g.waStafDiskusiRombelPratinjau('T', 'E1', 'x');
    sama([dp.ubah.map((u) => u.label + '=' + u.baru), dp.sama, dp.jumlah], [['Siti · Sejarah · Sesi 3 · Smt 1=70', 'Budi · Matematika · Sesi 1 · Smt 1=65'], 1, 2]);
    const ditulis = [];
    g.dtTulis_ = (p, grup) => { ditulis.push(grup.map((x) => x.m.idMapel + ':' + x.ubah.map((u) => u.nama + '/' + u.idMateri + '=' + u.baru).join(','))); return { tersimpan: 2 }; };
    sama([g.waStafDiskusiRombelTerapkan('T', 'E1', dp.kunci).tersimpan, ditulis], [2, [['M2:Siti/D23=70', 'M1:Budi/D11=65']]]);
    const d3 = di.map((r) => r.slice()); d3[10][7] = ',D23,D22';
    g.nxsBacaXlsx_ = () => d3;
    sama(/sudah diubah/.test(galat(() => g.waStafDiskusiRombelPratinjau('T', 'E1', 'x'))), true);
    g.nxsBacaXlsx_ = () => di;
    sama(/per siswa|per mapel|bukan templat/.test(galat(() => g.waStafDiskusiRombelPratinjau('T', 'E2', 'x'))), false);
    sama(/rombel lain/.test(galat(() => g.waStafDiskusiRombelPratinjau('T', 'E2', 'x'))), true);

    // cache besar dipotong per 90.000 karakter
    const besar = { a: 'x'.repeat(250000) };
    g.nxsCachePut_('uji_besar', besar, 60);
    sama([g.CacheService.getScriptCache().get('uji_besar'), JSON.parse(g.nxsCacheGet_('uji_besar')).a.length], ['3', 250000]);
    // izin
    sama(['waStafNilaiLegerFormat', 'waStafNilaiLegerPratinjau', 'waStafNilaiLegerTerapkan', 'waStafNilaiUnitLegerFormat', 'waStafNilaiUnitLegerKirim',
      'waStafDiskusiRombelUnduh', 'waStafDiskusiRombelPratinjau', 'waStafDiskusiRombelTerapkan'].map((fn) => g.izFitur_(fn) + ':' + g.izAksi_(fn)),
    ['nilaiRapor:lihat', 'nilaiRapor:lihat', 'nilaiRapor:ubah', 'nilaiUnit:lihat', 'nilaiUnit:ubah', 'nilai:' + g.izAksi_('waStafDiskusiTemplatUnduh'), 'nilai:lihat', 'nilai:ubah']);
  } finally { sv.forEach((k) => { g[k] = simpan[k]; }); }
});

tes('v1.151.1 format nilai: nilai tercatat (manual / ujian TH.E-Course) >= KKM terkunci & tetap dipakai, kosong / di bawah KKM boleh diisi; ujian & diskusi', () => {
  const sv = ['stafDariToken_', 'nuKoord_', 'nilPeran_', 'nilKelasBoleh_', 'nilPeriode_', 'absBaca_', 'absWbRombel_', 'nxlWb_', 'nxlZip_', 'catat_', 'nuCatatanXlsx_', 'nxsBacaXlsx_',
    'nilAturan_', 'nilDisBaca_', 'nilInputInti_', 'waStafNilaiInput', 'nxlOnlineKtx_', 'nxlOnline_', 'dpkSharedStrings_', 'dtKelasBoleh_', 'dtItem_', 'dtSiswa_', 'dtNilaiAda_',
    'getSheet', 'kmCatat_', 'dtTulis_'], simpan = {};
  sv.forEach((k) => { simpan[k] = g[k]; });
  const galat = (fn) => { try { fn(); return ''; } catch (e) { return e.message; } };
  try {
    g.stafDariToken_ = () => ({ id: 'S1', nama: 'Tutor A', peran: 'Tutor' });
    g.nuKoord_ = () => false; g.nilPeran_ = () => ({ input: true });
    const per = { tahun: '2026/2027', semester: 'Ganjil', smt: 1 };
    g.nilPeriode_ = () => per;
    g.nilAturan_ = () => ({ blokir: false, kkm: 75 }); g.nilDisBaca_ = () => [];
    const kelas = { idRombel: 'R1', namaRombel: 'C12 A', kodeMapel: 'MTK', namaMapel: 'Matematika' };
    g.nilKelasBoleh_ = () => [kelas];
    const wb = [{ id: 'WB-1', nisn: '1', nama: 'Ani' }, { id: 'WB-2', nisn: '2', nama: 'Budi' }, { id: 'WB-3', nisn: '3', nama: 'Cici' }, { id: 'WB-4', nisn: '4', nama: 'Dodi' }];
    g.nxlWb_ = () => wb; g.absWbRombel_ = () => wb;
    const H = g.NIL.HDR_NILAI, baris = (o) => H.map((h) => (o[h] === undefined ? '' : o[h]));
    const dasar = { 'ROMBEL': 'R1', 'MAPEL': 'MTK', 'JENIS ASESMEN': 'UAS', 'TAHUN PELAJARAN': '2026/2027', 'SEMESTER': 'Ganjil' };
    g.absBaca_ = () => ({ h: Object.fromEntries(H.map((h, i) => [h, i])), v: [H,
      baris(Object.assign({}, dasar, { 'WARGA BELAJAR': 'WB-1', 'NILAI': '90', 'KETERANGAN': 'manual' })),     // manual >= KKM
      baris(Object.assign({}, dasar, { 'WARGA BELAJAR': 'WB-2', 'NILAI': '60' }))] });                          // manual < KKM
    // hasil ujian online (masa serentak): Cici 85 (>= KKM), Dodi 50 (< KKM), Ani 40 (kalah oleh manual)
    g.nxlOnlineKtx_ = () => ({ ada: true });
    g.nxlOnline_ = (ktx, k, jenis, wbs) => (jenis === 'UAS' ? Object.fromEntries([['WB-1', 40], ['WB-3', 85], ['WB-4', 50]].filter(([id]) => wbs.some((w) => w.id === id))) : {});
    let xml = '';
    g.nxlZip_ = (lembar, sheet) => { xml = sheet; return { getBytes: () => [1] }; };
    g.catat_ = () => {}; g.nuCatatanXlsx_ = () => ({});
    const f = g.nxlFormatBuat_(g.stafDariToken_(), kelas, 'UAS', per);
    const isi = g.dpkBacaSheet_(xml, []);
    sama(isi.slice(8, 12).map((r) => r[3] + '=' + r[4]), ['Ani=90', 'Budi=60', 'Cici=85', 'Dodi=50']);
    // gaya sel: >= KKM terkunci (s=4), < KKM kuning (s=7)
    const gaya = ['E9', 'E10', 'E11', 'E12'].map((ref) => (new RegExp('<c r="' + ref + '" s="(\\d)"').exec(xml) || [])[1]);
    sama([gaya, f.tercatat], [['4', '7', '4', '7'], 4]);
    sama([/Tercatat: nilai tercatat/.test(isi[8][6]), /Di bawah KKM/.test(isi[9][6]), /Tercatat: hasil ujian TH\.E-Course/.test(isi[10][6])], [true, true, true]);
    // unggah: semua diisi angka baru -> hanya Budi & Dodi (di bawah KKM) yang berubah; Ani & Cici tetap nilai resmi
    const ub = isi.map((r) => r.slice());
    ub[8][4] = '70'; ub[9][4] = '80'; ub[10][4] = '85'; ub[11][4] = '78';
    g.nxsBacaXlsx_ = () => ub;
    const uAsli = { base64Decode: Utilities.base64Decode, unzip: Utilities.unzip, newBlob: Utilities.newBlob };
    Object.assign(Utilities, { base64Decode: () => [1], newBlob: () => ({}), unzip: () => [{ getName: () => 'xl/worksheets/sheet1.xml', getDataAsString: () => '' }] });
    const asliBaca = g.dpkBacaSheet_;
    g.dpkBacaSheet_ = () => ub;
    let pv;
    try { pv = g.waStafNilaiUnggahPratinjau('T', { idRombel: 'R1', kodeMapel: 'MTK', jenis: 'UAS', b64: 'x' }); } finally { g.dpkBacaSheet_ = asliBaca; Object.assign(Utilities, uAsli); }
    sama([pv.ubah.map((u) => u.nama + ':' + u.lama + '>' + u.baru), pv.tercatat, pv.ditolak.length, /Ani: sudah tercatat 90/.test(pv.ditolak[0])], [['Budi:60>80', 'Dodi:50>78'], 1, 1, true]);
    // terapkan: yang ternyata sudah >= KKM sejak pratinjau dilewati
    const input = [];
    g.waStafNilaiInput = (t, d) => { input.push(d.nilai.map((n) => n.idWb + '=' + n.nilai).join(',')); return { tersimpan: d.nilai.length, ditolak: [] }; };
    g.nxlOnline_ = (ktx, k, jenis, wbs) => (jenis === 'UAS' ? Object.fromEntries([['WB-3', 85], ['WB-4', 88]].filter(([id]) => wbs.some((w) => w.id === id))) : {});
    const tr = g.waStafNilaiUnggahTerapkan('T', pv.kunci);
    sama([input, tr.ditolak.length, /Dodi \(sudah tercatat 88/.test(tr.ditolak[0])], [['WB-2=80'], 1, true]);

    // diskusi: nilai >= KKM terkunci di templat & tidak diubah; di bawah KKM boleh
    sama([g.dtSel_({ nilai: '80' }, 75).s, g.dtSel_({ nilai: '60' }, 75).s, g.dtSel_(null, 75).s, g.nxlTerkunci_('75', 75), g.nxlTerkunci_('74,9', 75)], [4, 7, 7, true, false]);
    g.dtKelasBoleh_ = () => [{ idMapel: 'M1', namaMapel: 'Matematika', idRombel: 'E1', namaRombel: 'C12 A' }];
    g.dtItem_ = () => ({ tahun: '2026/2027', item: [{ id: 'D1', smt: 1, n: 1, label: 'Sesi 1 · Smt 1', judul: 'a' }, { id: 'D2', smt: 1, n: 2, label: 'Sesi 2 · Smt 1', judul: 'b' }] });
    g.dtSiswa_ = () => [{ nama: 'Siti', k: 'siti', nisn: '11' }];
    g.dtNilaiAda_ = () => ({ 'D1|siti': { baris: 5, nilai: '80' }, 'D2|siti': { baris: 6, nilai: '60' } });
    g.getSheet = () => ({ getDataRange: () => ({ getValues: () => [['h']] }) });
    g.kmCatat_ = () => {};
    g.waStafDiskusiRombelUnduh('T', 'E1');
    const di = g.dpkBacaSheet_(xml, []);
    sama(di[8].slice(1, 5), ['Siti', 'Matematika', '80', '60']);
    const d2 = di.map((r) => r.slice()); d2[8][3] = '95'; d2[8][4] = '85';
    g.nxsBacaXlsx_ = () => d2;
    const dp = g.waStafDiskusiRombelPratinjau('T', 'E1', 'x');
    sama([dp.ubah.map((u) => u.label + ':' + u.lama + '>' + u.baru), dp.ditolak.length, /sudah dinilai 80 \(mencapai KKM\)/.test(dp.ditolak[0])], [['Siti · Matematika · Sesi 2 · Smt 1:60>85'], 1, true]);
  } finally { sv.forEach((k) => { g[k] = simpan[k]; }); }
});

tes('referral: pendaftar yang sudah ada di Data Induk (impor Dapodik) dipakai ulang, bukan baris ganda', () => {
  const g = konteks, sv = ['absBaca_', 'absNilai_', 'absTgl_', 'honProgramRombel_'], simpan = {};
  sv.forEach((k) => { simpan[k] = g[k]; });
  const kol = ['ID WB', 'NAMA WB', 'NIK', 'NISN', 'TANGGAL LAHIR', 'ROMBEL', 'STATUS'];
  g.absBaca_ = () => ({ v: [kol,
    ['WB-A', 'DINDA SAPUTRI', '3503045206090005', '3090275073', '2009-06-12', 'R1', 'Aktif'],
    ['WB-B', 'Budi Santoso', '', '', '2008-01-02', '', 'Nonaktif']] });
  g.absNilai_ = (t, r, k) => r[kol.indexOf(k)];
  g.absTgl_ = (v) => String(v);
  g.honProgramRombel_ = () => ({ R1: { nama: 'C10', program: 'PKT-C' } });
  try {
    const a = g.rlWbAda_({ nik: '3503045206090005', nama: 'Dinda S', tanggalLahir: '2001-01-01' });
    const b = g.rlWbAda_({ nik: '1111111111111111', nisn: '3090275073', nama: 'x' });
    const c = g.rlWbAda_({ nik: '2222222222222222', nama: 'budi  santoso', tanggalLahir: '2008-01-02' });
    const d = g.rlWbAda_({ nik: '3333333333333333', nama: 'Dinda Saputri', tanggalLahir: '2010-01-01' });
    sama([a && a.id, a && a.namaRombel, b && b.id, c && c.id, c && c.status, d], ['WB-A', 'C10', 'WB-A', 'WB-B', 'Nonaktif', null]);
    // isi kolom kosong saja; Aktif tetap, selain itu jadi Calon
    const tulis = [];
    const sh = { getRange: (r, c) => ({ setNumberFormat() { return this; }, setValue: (v) => tulis.push(r + ':' + c + '=' + v) }) };
    const t = { sh, v: [['ID WB', 'NAMA WB', 'NIK', 'EMAIL', 'STATUS'], ['WB-A', 'DINDA', '', '', 'Aktif']], h: {} };
    const asliCol = g.absCol_;
    g.absCol_ = (tt, k) => ['ID WB', 'NAMA WB', 'NIK', 'EMAIL', 'STATUS'].indexOf(k);
    try {
      g.rlWbPakai_(t, { baris: 2, status: 'Aktif' }, { 'NAMA WB': 'Dinda S', 'NIK': '123', 'EMAIL': 'a@b.c' });
      g.rlWbPakai_(t, { baris: 2, status: 'Nonaktif' }, {});
    } finally { g.absCol_ = asliCol; }
    sama(tulis, ['2:3=123', '2:4=a@b.c', '2:5=Calon']);
  } finally { sv.forEach((k) => { g[k] = simpan[k]; }); }
});

tes('referral: email pendaftar berformat (header, lencana, lampiran, tanpa rincian)', () => {
  const g = konteks;
  const h = g.rlSurelHtml_({ judul: 'Pendaftaran Anda DITERIMA', kepala: 'Selamat', nama: 'A <b>', isi: 'Satu.\nDua.', kode: 'DAF-1', tautan: 'https://x/?p=1', lampiran: ['Rincian_Biaya.pdf'] },
    { nama: 'PKBM Tunas Harapan', yayasan: 'YAYASAN SEKAR ARUM', baris: ['Ijin Ops', 'Sekretariat : Jl. Living', 'eMail : a@b.c'] }, true);
  sama([/PENDAFTARAN DITERIMA/.test(h), /cid:logo/.test(h), /Rincian_Biaya\.pdf/.test(h), /A &lt;b&gt;/.test(h), (h.match(/<p style/g) || []).length, /Jl\. Living<br>a@b\.c/.test(h), /Ijin Ops/.test(h)],
    [true, true, true, true, 3, true, false]);
  const kw = g.rlSurelHtml_({ judul: 'x', nama: 'n', isi: 'i', kode: 'k', lampiran: [] }, { nama: 'L', npsn: 'P99', wa: '0812-3456-789', alamat: 'Jl. A', baris: [] }, false);
  sama([/NPSN P99/.test(kw), /wa\.me\/628123456789/.test(kw), /Jl\. A/.test(kw)], [true, true, true]);
  sama([g.indNoWa_(' 0812-3456 789 '), g.indNoWa_('+6281234567'), g.indNoWa_('')], ['08123456789', '+6281234567', '']);
  let salahWa = ''; try { g.indNoWa_('12ab'); } catch (e) { salahWa = e.message; }
  sama(/9–15 angka/.test(salahWa), true);
  sama(g.LOGO_SUREL_B64 === fs.readFileSync(path.join(akar, 'assets', 'logo_surel.png')).toString('base64'), true, 'LogoSurel.gs tidak sama dengan assets/logo_surel.png: jalankan node tool/buat_logo_gs.js');
  sama([g.rlSurelGaya_('Pembayaran pendaftaran diterima')[0], g.rlSurelGaya_('Pendaftaran dibatalkan')[0], g.rlSurelGaya_('Konfirmasi pembayaran perlu diperbaiki')[0], g.rlSurelGaya_('Pendaftaran tidak dapat diterima')[0]],
    ['PEMBAYARAN DITERIMA', 'PENDAFTARAN DIBATALKAN', 'PERLU TINDAKAN', 'PENDAFTARAN TIDAK DITERIMA']);
  const tanpa = g.rlSurelHtml_({ judul: 'x', nama: 'n', isi: 'i', kode: 'k', lampiran: [] }, {}, false);
  sama([/Lampiran/.test(tanpa), /cid:logo/.test(tanpa)], [false, false]);
});

tes('tahap 5 tulis: antrean Supabase memakai fungsi inti, putusan ulang tidak galat', () => {
  const g = konteks;
  const sv = ['indSimpanInti_', 'pdmPutusInti_', 'pdmBaca_', 'itsTulisSesudah_', 'itsTulisGagal_'];
  const simpan = {}; sv.forEach((k) => { simpan[k] = g[k]; });
  try {
    const panggil = [];
    g.itsTulisSesudah_ = (t) => panggil.push('sesudah:' + t);
    g.itsTulisGagal_ = (j) => panggil.push('gagal:' + j);
    g.indSimpanInti_ = (p, k, d) => { panggil.push([p.nama, p.peran, k, d._idBaru].join('|')); return { sukses: true }; };
    g.itsIndSimpan_({ tabel: 'wb', d: { _idBaru: 'WB-1' }, oleh: 'Ani', peran: 'Admin' });
    g.indSimpanInti_ = () => { throw new Error('x'); };
    g.itsIndSimpan_({ tabel: 'rombel', d: {} });
    sama(panggil, ['Ani|Admin|wb|WB-1', 'sesudah:wb', 'gagal:simpan data induk']);
    g.pdmPutusInti_ = simpan.pdmPutusInti_;
    g.pdmBaca_ = () => [{ ID: 'P1', STATUS: 'Disetujui', _baris: 2 }];
    sama(g.pdmPutusInti_({ nama: 'A' }, 'P1', { setuju: true, antrean: true }), { sukses: true, sudah: true });
    let salah = ''; try { g.pdmPutusInti_({ nama: 'A' }, 'P1', { setuju: true }); } catch (e) { salah = e.message; }
    sama(/sudah Disetujui/.test(salah), true);
    const src = fs.readFileSync(path.join(akar, 'apps_script', 'Belajar.gs'), 'utf8');
    sama(['ind_simpan', 'ind_nonaktif', 'pdm_putus'].every((j) => src.includes("x.jenis === '" + j + "'")), true);
  } finally { sv.forEach((k) => { g[k] = simpan[k]; }); }
});

tes('fase 0.5 antrean: galat per butir dikirim, butir mati dilaporkan ke Log Galat', () => {
  const g = konteks;
  const sv = ['bljRpc_', 'pmlCatatGalat_', 'bljSalinJawaban_', 'absWbSalinBanyak_'];
  const simpan = {}; sv.forEach((k) => { simpan[k] = g[k]; });
  try {
    const rpc = [], log = [];
    g.pmlCatatGalat_ = (s, f, p, d) => log.push([f, p, d].join('|'));
    g.bljSalinJawaban_ = (d) => { if (d.rusak) throw new Error('tab hilang'); };
    g.absWbSalinBanyak_ = () => { throw new Error('kunci sibuk'); };
    let ambil = 0;
    g.bljRpc_ = (fn, isi) => {
      rpc.push(fn + ':' + JSON.stringify(isi));
      if (fn === 'bl_antrean_ambil') return ambil++ ? { kode: 200, data: [] } : { kode: 200, data: [
        { id: 1, jenis: 'jawaban', data: {} }, { id: 2, jenis: 'jawaban', data: { rusak: 1 } }, { id: 3, jenis: 'absen_wb', data: {} }] };
      if (fn === 'bl_antrean_mati_lapor') return { kode: 200, data: [{ id: 9, jenis: 'nilai', percobaan: 8, galat: 'nilai: x', dibuat: 't', ringkas: '{}' }] };
      return { kode: 200, data: 1 };
    };
    sama(g.bljAntreanProses0_(), 1);
    sama(rpc.filter((x) => /selesai|galat/.test(x)), ['bl_antrean_selesai:{"p_ids":[1]}',
      'bl_antrean_galat:{"p_galat":[{"id":2,"galat":"jawaban: tab hilang"},{"id":3,"galat":"absen_wb: kunci sibuk"}]}']);
    sama(g.bljAntreanMatiLapor_(), 1);
    sama(/antrean mati\|Butir antrean #9 \(nilai\) gagal 8 kali.*bljAntreanUlang\(\[9\]\)/.test(log[log.length - 1]), true);
    let salah = ''; try { g.bljAntreanUlang([]); } catch (e) { salah = e.message; }
    sama(/Isi id/.test(salah), true);
    g.bljAntreanUlang(['5']);
    sama(rpc[rpc.length - 1], 'bl_antrean_ulang:{"p_ids":[5]}');
  } finally { sv.forEach((k) => { g[k] = simpan[k]; }); }
});

tes('fase 0.7 webhook Midtrans: status dibaca ulang di dalam kunci, notifikasi ganda tidak mencatat ulang', () => {
  const g = konteks;
  const sv = ['rfAturan_', 'gwCari_', 'rfBaca_', 'rfUbah_', 'rfCatatBayarAman_', 'rfSelesaikan_', 'rfCari_', 'LockService', 'SpreadsheetApp'];
  const simpan = {}; sv.forEach((k) => { simpan[k] = g[k]; });
  try {
    const jejak = [], baris = { ID: 'R1', 'ORDER GATEWAY': 'R1-x', 'STATUS BAYAR': 'Belum', _baris: 2 };
    g.LockService = { getScriptLock: () => ({ waitLock: () => jejak.push('kunci'), releaseLock: () => jejak.push('lepas') }) };
    g.SpreadsheetApp = { flush: () => jejak.push('flush') };
    g.rfAturan_ = () => ({ gateway: { serverKey: 'K' } });
    g.gwCari_ = () => null;
    g.rfBaca_ = () => { jejak.push('baca'); return [Object.assign({}, baris)]; };
    g.rfUbah_ = (t, b, o) => { Object.assign(baris, o); };
    g.rfCari_ = () => baris;
    g.rfCatatBayarAman_ = () => jejak.push('catat');
    g.rfSelesaikan_ = () => {};
    const sig = crypto.createHash('sha512').update('R1-x' + '200' + '150000.00' + 'K').digest('hex');
    const body = { order_id: 'R1-x', status_code: '200', gross_amount: '150000.00', signature_key: sig, transaction_status: 'settlement' };
    g.refWebhook_(body); g.refWebhook_(body);
    sama(jejak, ['kunci', 'baca', 'catat', 'flush', 'lepas', 'kunci', 'baca', 'flush', 'lepas']);
    sama(baris['STATUS BAYAR'], 'Lunas');
  } finally { sv.forEach((k) => { g[k] = simpan[k]; }); }
});

tes('fase 0.6 kunci idempoten keuangan: ulang dengan kunci sama tidak mencatat dua kali', () => {
  const g = konteks;
  let n = 0;
  const p = { id: 'U1', nama: 'Ani' };
  const kerja = () => ({ sukses: true, id: 'TRX-' + (++n) });
  const a = g.keuIdem_(p, { kunci: 'abc-1' }, kerja);
  const b = g.keuIdem_(p, { kunci: 'abc-1' }, kerja);
  sama([a.id, b.id, b.ulang, n], ['TRX-1', 'TRX-1', true, 1]);
  sama(g.keuIdem_({ id: 'U2' }, { kunci: 'abc-1' }, kerja).id, 'TRX-2');   // staf lain, kunci sama -> terpisah
  sama(g.keuIdem_(p, {}, kerja).id, 'TRX-3');   // tanpa kunci -> seperti dulu
  let salah = ''; try { g.keuIdem_(p, { kunci: 'gagal' }, () => { throw new Error('jaringan'); }); } catch (e) { salah = e.message; }
  sama([salah, g.keuIdem_(p, { kunci: 'gagal' }, kerja).id], ['jaringan', 'TRX-4']);   // galat -> boleh diulang
  cache.put('keu_idem_U1_sibuk', '{"proses":true}');
  salah = ''; try { g.keuIdem_(p, { kunci: 'sibuk' }, kerja); } catch (e) { salah = e.message; }
  sama([/sedang diproses/.test(salah), n], [true, 4]);
});

tes('fase 0.4 telemetri pemicu: agregat ke cache, dikirim ke ops_catat paling sering tiap 10 menit', () => {
  const g = konteks;
  const sv = ['UrlFetchApp', 'MailApp'];
  const simpan = {}; sv.forEach((k) => { simpan[k] = g[k]; });
  try {
    const kirim = [];
    g.UrlFetchApp = { fetch: (u, o) => { kirim.push([u, JSON.parse(o.payload)]); return { getResponseCode: () => 200, getContentText: () => '1' }; },
      fetchAll: (rs) => rs.map((r) => { kirim.push([r.url, JSON.parse(r.payload)]); return { getResponseCode: () => 200, getContentText: () => '1' }; }) };
    g.MailApp = { getRemainingDailyQuota: () => 95 };
    cache.remove('ops_agg'); cache.remove('ops_kirim_akhir');
    g.opsCatat_('pemicu', 'bljPemicu', 7000); g.opsCatat_('pemicu', 'bljPemicu', 1000); g.opsSimpan_();
    g.opsCatat_('pemicu', 'bljPemicu', 2000);
    sama(g.opsKirim_() > 0, true);
    const b = kirim[0][1].p_isi.b;
    sama([/rpc\/ops_catat$/.test(kirim[0][0]), kirim[0][1].p_isi.pf], [true, 'gas']);
    sama(b.find((x) => x[1] === 'bljPemicu'), ['pemicu', 'bljPemicu', '', 3, 10000, 7000, 1]);
    sama(b.find((x) => x[1] === 'email_sisa').slice(3, 5), [1, 95]);
    g.opsCatat_('pemicu', 'bljPemicu', 5); sama(g.opsKirim_(), 0);   // < 10 menit: ditahan di cache
    sama([kirim.length, /bljPemicu/.test(cache.get('ops_agg'))], [1, true]);
  } finally { sv.forEach((k) => { g[k] = simpan[k]; }); }
});

tes('v1.158.2 Data Induk ganda: deteksi NIK / NISN / nama + tgl lahir, Nonaktif & NIK berbeda tidak dihitung', () => {
  const g = konteks;
  const wb = [
    { baris: 2, id: 'WB-82a6ecc7', nik: '3503045206090005', nisn: '3090275073', nama: 'DINDA SAPUTRI', tgl: '2009-06-12', status: 'Aktif', hp: '0822' },
    { baris: 3, id: 'WB-533AFF76', nik: '3503045206090005', nisn: '3090275073', nama: 'Dinda Saputri', tgl: '2009-06-12', status: 'Aktif', email: 'd@x.id' },
    { baris: 4, id: 'WB-ad4778f5', nik: '', nisn: '', nama: 'DINDA SAPUTRI', tgl: '2009-06-12', status: 'Aktif' },
    { baris: 5, id: 'WB-K1', nik: '1111111111111111', nisn: '', nama: 'Hasan Husen', tgl: '2010-01-01', status: 'Aktif' },
    { baris: 6, id: 'WB-K2', nik: '2222222222222222', nisn: '', nama: 'Hasan Husen', tgl: '2010-01-01', status: 'Aktif' },   // NIK beda = orang lain
    { baris: 7, id: 'WB-L1', nik: '', nisn: '', nama: 'Rina', tgl: '2011-02-02', status: 'Aktif' },
    { baris: 8, id: 'WB-L2', nik: '', nisn: '', nama: 'Rina', tgl: '2011-02-02', status: 'Nonaktif' },   // sudah digabung / keluar
    { baris: 9, id: 'WB-M1', nik: '', nisn: '', nama: 'Muhamad Febri Khoirudin', tgl: '2008-05-05', status: 'Aktif' },
    { baris: 10, id: 'WB-M2', nik: '', nisn: '', nama: 'Muhammad Febri Khoirudin', tgl: '2008-05-06', status: 'Calon' },
  ];
  const k = g.gdiKelompok_(wb, []);
  sama(k.map((x) => x.baris.map((w) => w.id).join(',')), ['WB-82a6ecc7,WB-533AFF76,WB-ad4778f5', 'WB-M1,WB-M2']);
  sama(k[0].alasan.sort(), ['NIK sama', 'NISN sama', 'Nama dan tanggal lahir sama'].sort());
  sama(k[1].alasan, ['Nama mirip, tanggal lahir selisih 1 hari']);
  sama(g.gdiKelompok_(wb, [k[0].kunci]).length, 1);   // "Bukan ganda" -> tidak muncul lagi
  // calon baru (Kirim ke Data Induk / pendaftaran online): yang Aktif didahulukan, Nonaktif tetap terdeteksi
  sama(g.gdiCariSama_(wb, { nama: 'Rina', tgl: '2011-02-02' }).map((w) => w.id), ['WB-L1', 'WB-L2']);
  sama(g.gdiCariSama_(wb, { nama: 'Siswa Baru', tgl: '2011-02-02', nisn: '' }).length, 0);
  sama(g.gdiCariSama_(wb, { nama: 'Orang Lain', nisn: '3090275073' }).length, 2);
});

tes('v1.158.2 gabung saling melengkapi: nilai akhir per kolom & ganti ID di sel', () => {
  const g = konteks;
  sama(g.gdiNilaiAkhir_('NO HP', '', ['0822', '0831']), '0822');            // kosong -> diisi
  sama(g.gdiNilaiAkhir_('NO HP', '0831', ['0822']), '0831');                // terisi -> tetap
  sama(g.gdiNilaiAkhir_('NO HP', '0831', ['0822'], '0822'), '0822');        // pilihan admin
  sama(g.gdiNilaiAkhir_('STATUS', 'Calon', ['Nonaktif', 'Aktif']), 'Aktif');
  sama(g.gdiNilaiAkhir_('KETERANGAN', 'Referral DAF-1', ['', 'Impor Dapodik', 'Referral DAF-1']), 'Referral DAF-1 | Impor Dapodik');
  sama(g.gdiNilaiAkhir_('QR AKTIF', false, [true]), true);
  sama([g.gdiGantiId_('WB-ab12', 'WB-ab12', 'WB-X'), g.gdiGantiId_('WB-ab12, WB-cd34', 'WB-ab12', 'WB-X'), g.gdiGantiId_('WB-ab123', 'WB-ab12', 'WB-X'),
    g.gdiGantiId_('saya:WB-ab12', 'WB-ab12', 'WB-X')], ['WB-X', 'WB-X, WB-cd34', null, 'saya:WB-X']);
  sama(g.gdiSaran_([{ id: 'A', status: 'Aktif', nik: '1' }, { id: 'B', status: 'Aktif' }], { A: {}, B: { TRANSAKSI: 2 } }), 'B');
});

tes('v1.158.2 gabung Data Induk: lengkapi, pindah transaksi/tagihan/biodata, cadangkan & hapus baris ganda', () => {
  const g = konteks, sv = ['sswBacaMenu_', 'SpreadsheetApp', 'absLupakan_', 'absWaktu_'], simpan = {};
  sv.forEach((x) => { simpan[x] = g[x]; });
  const sheets = {};
  const buat = (nama, v) => {
    const sh = {
      v, getName: () => nama, getParent: () => ss, getLastRow: () => v.length,
      getDataRange: () => ({ getValues: () => v.map((b) => b.slice()) }),
      getRange: (r, c, nr = 1, nc = 1) => ({
        setNumberFormat() { return this; }, setFontWeight() { return this; },
        setValues(x) { for (let i = 0; i < nr; i++) { while (v.length < r + i) v.push([]); for (let j = 0; j < nc; j++) v[r + i - 1][c + j - 1] = x[i][j]; } return this; },
        setValue(x) { v[r - 1][c - 1] = x; return this; },
      }),
      deleteRow: (r) => { v.splice(r - 1, 1); },
    };
    sheets[nama] = sh; return sh;
  };
  const ss = {
    getSheetByName: (n) => sheets[n] || null, insertSheet: (n) => buat(n, []),
    createTextFinder: (teks) => ({ matchCase() { return this; }, findAll: () => {
      const out = [];
      Object.values(sheets).forEach((sh) => sh.v.forEach((b, i) => b.forEach((x, j) => {
        if (String(x).includes(teks)) out.push({ getSheet: () => sh, getFormula: () => '', getValue: () => sh.v[i][j], setValue: (y) => { sh.v[i][j] = y; } });
      })));
      return out;
    } }),
  };
  const H = ['ID WB', 'NISN', 'NIK', 'NAMA WB', 'TANGGAL LAHIR', 'ROMBEL', 'NO HP', 'STATUS', 'EMAIL', 'KETERANGAN'];
  const induk = buat('WARGA BELAJAR', [H,
    ['WB-82a6ecc7', '3090275073', '3503045206090005', 'DINDA SAPUTRI', '2009-06-12', 'R10', '082252351020', 'Aktif', '', ''],
    ['WB-533AFF76', '3090275073', '3503045206090005', 'Dinda Saputri', '2009-06-12', 'R10', '083193971052', 'Aktif', 'put@x.id', 'Pendaftaran referral DAF-1'],
    ['WB-ad4778f5', '', '', 'DINDA SAPUTRI', '2009-06-12', 'R10', '', 'Aktif', '', ''],
    ['WB-lain', '', '', 'BUDI', '2009-01-01', 'R10', '', 'Aktif', '', '']]);
  buat('TRANSAKSI', [['ID TRANSAKSI', 'WARGA BELAJAR', 'JUMLAH'], ['T1', 'WB-533AFF76', 500000], ['T2', 'WB-533AFF76', 500000], ['T3', 'WB-lain', 1]]);
  buat('TAGIHAN', [['ID TAGIHAN', 'NILAI SASARAN'], ['TAG-1', 'WB-533AFF76'], ['TAG-2', 'WB-82a6ecc7, WB-lain']]);
  buat('BIODATA WB', [['ID WB', 'NAMA', 'AGAMA', 'ALAMAT'], ['WB-82a6ecc7', 'DINDA', 'Islam', ''], ['WB-533AFF76', 'Dinda', '', 'Jl. Mawar']]);
  buat('PRESENSI HARIAN', [['ID', 'WARGA BELAJAR'], ['P1', 'WB-82a6ecc7'], ['P2', 'WB-ad4778f5']]);
  buat('Log Aktivitas', [['Waktu', 'Detail'], ['x', 'WB-82a6ecc7']]);
  g.SpreadsheetApp = { flush() {} };
  g.absLupakan_ = () => {};
  g.absWaktu_ = () => '2026-12-17 21:00:00';
  g.sswBacaMenu_ = () => {
    const v = induk.v, K = { id: 0, nisn: 1, nik: 2, nama: 3, tgl: 4, rombel: 5, hp: 6, status: 7, email: 8 };
    return { sh: induk, head: H, K, rombel: { R10: 'C10' }, wb: v.slice(1).map((r, i) => ({ baris: i + 2, id: r[0], nisn: r[1], nik: r[2], nama: r[3], tgl: r[4], idRombel: r[5], namaRombel: 'C10', hp: r[6], status: r[7], email: r[8] })) };
  };
  try {
    // ID dari referral dipertahankan; HP dipilih dari baris Dapodik (indeks 0)
    const h = g.gdiGabung_('WB-533AFF76', ['WB-82a6ecc7', 'WB-533AFF76', 'WB-ad4778f5'], { 'NO HP': 0 }, 'Admin');
    sama(induk.v.map((r) => r[0]), ['ID WB', 'WB-533AFF76', 'WB-lain']);
    sama(induk.v[1], ['WB-533AFF76', '3090275073', '3503045206090005', 'Dinda Saputri', '2009-06-12', 'R10', '082252351020', 'Aktif', 'put@x.id', 'Pendaftaran referral DAF-1']);
    sama(sheets.TRANSAKSI.v.map((r) => r[1]), ['WARGA BELAJAR', 'WB-533AFF76', 'WB-533AFF76', 'WB-lain']);
    sama(sheets.TAGIHAN.v[2][1], 'WB-533AFF76, WB-lain');
    sama(sheets['BIODATA WB'].v, [['ID WB', 'NAMA', 'AGAMA', 'ALAMAT'], ['WB-533AFF76', 'Dinda', 'Islam', 'Jl. Mawar']]);
    sama(sheets['PRESENSI HARIAN'].v.map((r) => r[1]), ['WARGA BELAJAR', 'WB-533AFF76', 'WB-533AFF76']);
    sama(sheets['Log Aktivitas'].v[1][1], 'WB-82a6ecc7');   // log riwayat tidak diubah
    sama(sheets['CADANGAN GABUNG INDUK'].v.slice(1).map((r) => [r[1], r[3]]), [['WB-533AFF76', 'WB-82a6ecc7'], ['WB-533AFF76', 'WB-ad4778f5']]);
    sama([h.lain, h.diisi], [['WB-82a6ecc7', 'WB-ad4778f5'], []]);
    sama(h.pindah, { 'BIODATA WB': 2, TAGIHAN: 1, 'PRESENSI HARIAN': 2 });
    // sesudah gabung tidak ada lagi kelompok ganda
    sama(g.gdiKelompok_(g.sswBacaMenu_().wb, []).length, 0);
  } finally { sv.forEach((x) => { g[x] = simpan[x]; }); }
});

tes('v1.158.2 urutan Dapodik & referral mana pun: tetap satu Data Induk', () => {
  const g = konteks;
  // referral disetujui dulu (Calon), lalu Dapodik menarik mutasi -> baris referral diperbarui, bukan ditambah
  const sim = [{ baris: 2, id: 'WB-REF1', nik: '3503045206090005', nisn: '', nama: 'Dinda Saputri', jk: 'P', tempat: '', tgl: '2009-06-12', rombel: '', hp: '', status: 'Calon' }];
  const pd = [{ nik: '3503045206090005', nisn: '3090275073', nama: 'DINDA SAPUTRI', jk: 'P', tempat: 'Malang', tgl: '2009-06-12', rombel: 'C10', hp: '' }];
  const h = g.dpkBandingkan_(pd, sim, { R10: 'C10' });
  sama([h.baru.length, h.berubah.length, h.berubah[0] && h.berubah[0].id, h.hilang.length], [0, 1, 'WB-REF1', 0]);
  // Dapodik dulu, referral menyusul: sudah diuji pada rlWbAda_; bila dua baris cocok, yang Aktif didahulukan
  const sv = ['absBaca_', 'absNilai_', 'absTgl_', 'honProgramRombel_'], simpan = {};
  sv.forEach((k) => { simpan[k] = g[k]; });
  const kol = ['ID WB', 'NAMA WB', 'NIK', 'NISN', 'TANGGAL LAHIR', 'ROMBEL', 'STATUS'];
  g.absBaca_ = () => ({ v: [kol, ['WB-OLD', 'DINDA SAPUTRI', '3503045206090005', '', '2009-06-12', 'R10', 'Nonaktif'], ['WB-DPK', 'DINDA SAPUTRI', '3503045206090005', '', '2009-06-12', 'R10', 'Aktif']] });
  g.absNilai_ = (t, r, k) => r[kol.indexOf(k)];
  g.absTgl_ = (v) => String(v);
  g.honProgramRombel_ = () => ({});
  try { sama(g.rlWbAda_({ nik: '3503045206090005', nama: 'Dinda Saputri', tanggalLahir: '2009-06-12' }).id, 'WB-DPK'); }
  finally { sv.forEach((k) => { g[k] = simpan[k]; }); }
});

tes('Rancangan 01 tahap 1: bayangan Data Induk -> Supabase (normalisasi, kirim bila berubah, galat aturan, uji kesamaan)', () => {
  const g = konteks, sv = ['absBaca_', 'bioBaca_', 'bljRpc_', 'bljKunci_', 'pmlCatatGalat_', 'absHariIni_'], simpan = {};
  sv.forEach((k) => { simpan[k] = g[k]; });
  const H = ['ID WB', 'NISN', 'NIK', 'NAMA WB', 'JENIS KELAMIN', 'TEMPAT LAHIR', 'TANGGAL LAHIR', 'ROMBEL', 'NO HP', 'STATUS', 'EMAIL'];
  const HB = g.BIO.HDR;
  const tab = (h, v) => ({ v: [h].concat(v), h: Object.fromEntries(h.map((x, i) => [x, i])) });
  const wbV = [
    ['WB-1', 82372364, 3209151804080004, '  ADI   DARMADI ', 'l', 'CIREBON', '2008-4-18', 'R1', '', '', 'a@b.id'],
    ['WB-2', '', '', 'BUDI', '', '', '', 'R1', '', 'Nonaktif', ''],
    ['WB-1', '', '', 'DUPLIKAT ID', '', '', '', '', '', '', ''],
    ['', '', '', 'TANPA ID', '', '', '', '', '', '', ''],
  ];
  const bioV = [['WB-1', 'ADI', 'Islam', 'Jl. Mawar', '001'].concat(new Array(HB.length - 5).fill(''))];
  const rpc = [];
  let sb = null;
  g.absBaca_ = (n) => (n === 'WARGA BELAJAR' ? tab(H, wbV) : null);
  g.bioBaca_ = () => tab(HB, bioV);
  g.bljKunci_ = () => 'k';
  g.absHariIni_ = () => '2026-12-18';
  const galatLog = [];
  g.pmlCatatGalat_ = (a, fn, pesan) => galatLog.push(fn + ':' + pesan);
  g.bljRpc_ = (fn, isi) => {
    rpc.push(fn);
    if (fn === 'wb_bayangan_set') { sb = JSON.parse(JSON.stringify({ wb: isi.p_wb, bio: isi.p_bio })); return { kode: 200, data: { wb: 2, bio: 1, galat: [{ id: 'WB-2', nama: 'BUDI', galat: 'uji' }] } }; }
    if (fn === 'wb_semua') return { kode: 200, data: sb };
    if (fn === 'wb_paritas_catat') return { kode: 200, data: 1 };
    return { kode: 0 };
  };
  try {
    const d = g.wbbData_();
    sama(d.wb.map((x) => x.id), ['WB-1', 'WB-2']);   // ID ganda & tanpa ID tidak dikirim dua kali
    sama(d.wb[0], { id: 'WB-1', nisn: '0082372364', nik: '3209151804080004', nama: 'ADI DARMADI', jk: 'L', tempat: 'CIREBON', tgl: '2008-04-18',
      rombel: 'R1', hp: '', email: 'a@b.id', status: 'Aktif', ket: '' });
    sama([d.wb[1].status, d.bio[0].rt, d.bio[0].id], ['Nonaktif', '001', 'WB-1']);
    sama(g.wbbKirim_(false), { wb: 2, bio: 1, galat: 1 });
    sama(g.wbbKirim_(false), 'sama');   // isi tidak berubah -> tidak dikirim lagi
    sama(galatLog.length, 1);
    g.wbbKirim_(true); sama(galatLog.length, 1);   // galat sama di hari yang sama -> tidak dilapor ulang
    let p = g.wbbParitas_();
    sama([p.cocok, p.selisih], [3, 0]);
    sb.wb[0].hp = '0811'; sb.wb.push({ id: 'WB-9', nama: 'HANTU' }); sb.bio = [];
    p = g.wbbParitas_();
    sama([p.cocok, p.selisih], [1, 3]);
    sama(p.contoh.map((c) => c.jenis + ' ' + c.id + ' ' + c.beda[0]), ['wb WB-1 hp: "" ≠ "0811"', 'bio WB-1 tidak ada di Supabase', 'wb WB-9 tidak ada di Sheet']);
    sama(rpc.filter((x) => x === 'wb_paritas_catat').length, 2);
  } finally { sv.forEach((k) => { g[k] = simpan[k]; }); }
});

tes('Rancangan 01 tahap 2: Supabase utama Data Induk (tabel maya, lembar tiruan -> wb_tulis, antrean, darurat hanya-baca, salinan Sheet)', () => {
  const g = konteks, sv = ['bljRpc_', 'bljKunci_', 'pmlCatatGalat_', 'simSs_', 'absId_', 'absBaca_', 'absLupakan_', 'absBaris_', 'absCol_', 'bioBaca_', 'simTab_'], simpan = {};
  sv.forEach((k) => { simpan[k] = g[k]; });
  // tes lain mengganti fungsi-fungsi ini: muat ulang definisi asli dari berkasnya
  [['ApiFlutter.gs', ['absBaca_', 'absLupakan_', 'absBaris_', 'absCol_']], ['Biodata.gs', ['bioBaca_']], ['SumberData.gs', ['simTab_']]].forEach(([f, fns]) => {
    const src = fs.readFileSync(path.join(dir, f), 'utf8');
    fns.forEach((fn) => {
      const i = src.indexOf('function ' + fn + '('), j = src.indexOf('\n}', i);
      const satuBaris = src.indexOf('\n', i);
      const akhir = src.slice(i, satuBaris).trim().endsWith('}') ? satuBaris : j + 2;
      vm.runInContext(src.slice(i, akhir), konteks);
    });
  });
  // ---- Supabase tiruan ----
  let db = { wb: [
    { id: 'WB-A', nisn: '0012345678', nik: '3201010101010001', nama: 'ADI', jk: 'L', tempat: 'BOGOR', tgl: '2008-01-02', rombel: 'R1', hp: '0811', email: '', status: 'Aktif', ket: '' },
    { id: 'WB-B', nisn: '', nik: '', nama: 'BUDI', jk: '', tempat: '', tgl: '', rombel: 'R1', hp: '', email: '', status: 'Calon', ket: '' },
  ], bio: [{ id: 'WB-A', nama: 'ADI', agama: 'Islam', alamat: '' }, { id: 'WB-B', nama: 'BUDI', agama: '', alamat: 'Jl. Melati' }] };
  let mode = 'supabase', semuaGagal = false;
  const rpc = [], oleh = [];
  const salinIsi = (o) => JSON.parse(JSON.stringify(o));
  g.bljKunci_ = () => 'k';
  g.absId_ = () => 'abcd1234';
  const galatLog = [];
  g.pmlCatatGalat_ = (a, fn, pesan) => galatLog.push(fn + ':' + pesan);
  g.bljRpc_ = (fn, isi) => {
    rpc.push(fn);
    if (fn === 'wb_sumber') return { kode: 200, data: mode };
    if (fn === 'wb_semua') return semuaGagal ? { kode: 0 } : { kode: 200, data: salinIsi({ sumber: mode, wb: db.wb, bio: db.bio }) };
    if (fn === 'wb_tulis') {
      oleh.push(isi.p_oleh);
      return { kode: 200, data: isi.p_item.map((op) => {
        const ada = db.wb.find((x) => x.id === (op.id || op.simpan));
        if (op.aksi === 'simpan') {
          if (op.isi.nik && db.wb.some((x) => x.nik === op.isi.nik && x.id !== op.id)) return { ok: false, id: op.id, galat: 'NIK ' + op.isi.nik + ' sudah dipakai' };
          if (ada) Object.assign(ada, op.isi); else db.wb.push(Object.assign({ id: op.id, nisn: '', nik: '', nama: '', jk: '', tempat: '', tgl: '', rombel: '', hp: '', email: '', status: 'Aktif', ket: '' }, op.isi));
          return { ok: true, id: op.id };
        }
        if (op.aksi === 'hapus') { db.wb = db.wb.filter((x) => x.id !== op.id); db.bio = db.bio.filter((x) => x.id !== op.id); return { ok: true, id: op.id }; }
        if (op.aksi === 'bio') { if (!ada) return { ok: false, id: op.id, galat: 'tidak ditemukan' }; const b = db.bio.find((x) => x.id === op.id); if (b) Object.assign(b, op.isi); else db.bio.push(Object.assign({ id: op.id }, op.isi)); return { ok: true, id: op.id }; }
        if (op.aksi === 'gabung') {
          db.wb = db.wb.filter((x) => op.hapus.indexOf(x.id) < 0); db.bio = db.bio.filter((x) => op.hapus.indexOf(x.id) < 0);
          Object.assign(db.wb.find((x) => x.id === op.simpan), op.isi);
          if (op.bio) { db.bio = db.bio.filter((x) => x.id !== op.simpan); db.bio.push(Object.assign({ id: op.simpan }, op.bio)); }
          return { ok: true, id: op.simpan };
        }
        return { ok: false, galat: 'aksi?' };
      }) };
    }
    return { kode: 0 };
  };
  // ---- Sheet tiruan (salinan) ----
  const lembar = {};
  const buatLembar = (nama, v) => {
    const sh = { v: v, getName: () => nama, getLastRow: () => sh.v.length, getLastColumn: () => sh.v.reduce((m, r) => Math.max(m, r.length), 0),
      getDataRange: () => sh.getRange(1, 1, Math.max(1, sh.v.length), Math.max(1, sh.getLastColumn())), setFrozenRows: () => sh,
      getRange: (r, c, nr, nc) => { nr = nr || 1; nc = nc || 1; const rg = {
        getValues: () => Array.from({ length: nr }, (_, i) => Array.from({ length: nc }, (_, j) => ((sh.v[r - 1 + i] || [])[c - 1 + j] ?? ''))),
        setValues: (vals) => { vals.forEach((row, i) => { while (sh.v.length < r + i) sh.v.push([]); row.forEach((x, j) => { sh.v[r - 1 + i][c - 1 + j] = x; }); }); return rg; },
        clearContent: () => { for (let i = 0; i < nr; i++) for (let j = 0; j < nc; j++) if (sh.v[r - 1 + i]) sh.v[r - 1 + i][c - 1 + j] = ''; while (sh.v.length && sh.v[sh.v.length - 1].every((x) => x === '')) sh.v.pop(); return rg; },
        setNumberFormat: () => rg, setFontWeight: () => rg }; return rg; } };
    lembar[nama] = sh; return sh;
  };
  buatLembar('WARGA BELAJAR', [g.WBU.HDR_WB.slice(0, 11)]);
  buatLembar('BIODATA WB', [g.BIO.HDR.slice()]);
  g.simSs_ = () => ({ getSheetByName: (n) => lembar[n] || null, insertSheet: (n) => buatLembar(n, []), getSpreadsheetTimeZone: () => 'Asia/Jakarta' });
  const ulang = () => { g.WBU_MEMO_.mode = null; g.WBU_MEMO_.wb = null; g.WBU_MEMO_.bio = null; g.WBU_MEMO_.tunda = null; g.ABS_MEMO_.tab = {}; cache.remove('wbu_mode'); };
  try {
    ulang();
    // 1. sakelar
    sama(g.wbUtama_(), true);
    sama(props.getProperty('WBU_MODE'), 'supabase');
    // 2. baca: tabel maya + simTab_ = lembar tiruan yang sama
    let t = g.absBaca_('WARGA BELAJAR');
    sama([t.v.length, t.v[0].length, t.v[1][g.absCol_(t, 'NISN')], t.v[1][g.absCol_(t, 'KETERANGAN')]], [3, 12, '0012345678', '']);
    sama(g.simTab_('WARGA BELAJAR') === t.sh, true);
    sama(g.bioBaca_().v[2][g.BIO.HDR.indexOf('ALAMAT')], 'Jl. Melati');
    const m = g.sswBacaMenu_();   // Analisa Ganda / Sinkron dua arah membaca lewat simTab_
    sama([m.wb.length, m.wb[0].nisn, m.wb[0].tgl, m.wb[1].status, m.sh === t.sh, m.K.email >= 0], [2, '0012345678', '2008-01-02', 'Calon', true, true]);
    // 3. ubah satu sel -> hanya kolom itu yang dikirim
    rpc.length = 0;
    t.sh.getRange(2, g.absCol_(t, 'NO HP') + 1).setNumberFormat('@').setValue('0822');
    sama(db.wb[0].hp, '0822'); sama(rpc, ['wb_tulis']);
    t.sh.getRange(2, g.absCol_(t, 'NO HP') + 1).setValue('0822');   // tidak berubah -> tidak dikirim
    sama(rpc, ['wb_tulis']);
    // 4. tambah baris: ID dibuat, angka NISN dinormalkan
    t.sh.appendRow(g.absBaris_(t, { 'NAMA WB': 'CICI', 'NISN': 12345, 'TANGGAL LAHIR': '2009-5-6', 'ROMBEL': 'R2', 'JENIS KELAMIN': 'perempuan' }));
    const cici = db.wb.find((x) => x.nama === 'CICI');
    sama([cici.id, cici.nisn, cici.tgl, cici.jk, cici.status], ['WB-ABCD1234', '0000012345', '2009-05-06', 'P', 'Aktif']);
    sama(t.v[3][0], 'WB-ABCD1234');
    // 5. aturan Supabase menolak -> galat dilempar, tabel maya tidak berubah
    let pesan = '';
    try { t.sh.getRange(3, g.absCol_(t, 'NIK') + 1).setValue('3201010101010001'); } catch (e) { pesan = e.message; }
    sama([/NIK 3201010101010001 sudah dipakai/.test(pesan), t.v[2][g.absCol_(t, 'NIK')]], [true, '']);
    // 6. ID tidak boleh diubah; judul tidak boleh diubah
    pesan = ''; try { t.sh.getRange(2, 1).setValue('WB-X'); } catch (e) { pesan = e.message; } sama(pesan, 'ID WB tidak bisa diubah.');
    pesan = ''; try { t.sh.getRange(1, 1).setValue('KODE'); } catch (e) { pesan = e.message; } sama(pesan, 'Judul kolom Data Induk tidak bisa diubah.');
    // 7. antrean: tambah + lengkapi baris yang sama = satu operasi, satu permintaan
    rpc.length = 0; g.wbuTunda_(); g.wbuOleh_('Admin Uji');
    t.sh.appendRow(g.absBaris_(t, { 'ID WB': 'WB-DPK1', 'NAMA WB': 'DEDE', 'STATUS': 'Aktif' }));
    t.sh.getRange(t.sh.getLastRow(), g.absCol_(t, 'NIK') + 1).setValue('3201010101010009');
    t.sh.getRange(2, g.absCol_(t, 'STATUS') + 1).setValue('Nonaktif');
    sama(rpc, []);
    sama(g.wbuKirim_(), 2);
    sama([rpc, db.wb.find((x) => x.id === 'WB-DPK1').nik, db.wb[0].status, oleh[oleh.length - 1]], [['wb_tulis'], '3201010101010009', 'Nonaktif', 'Admin Uji']);
    // 7b. absLupakan_ di tengah antrean: antrean terkirim, mode antrean tetap
    rpc.length = 0; g.wbuTunda_();
    t.sh.getRange(2, g.absCol_(t, 'EMAIL') + 1).setValue('adi@x.id');
    g.absLupakan_(); t = g.absBaca_('WARGA BELAJAR');
    t.sh.getRange(2, g.absCol_(t, 'EMAIL') + 1).setValue('adi2@x.id');
    sama([rpc, db.wb[0].email, g.WBU_MEMO_.tunda.length], [['wb_tulis', 'wb_semua'], 'adi@x.id', 1]);
    g.wbuKirim_(); sama(db.wb[0].email, 'adi2@x.id');
    // 8. hapus baris -> hapus di Supabase (biodata ikut)
    g.absLupakan_('WARGA BELAJAR'); t = g.absBaca_('WARGA BELAJAR');
    const iB = t.v.findIndex((r) => r[0] === 'WB-B');
    t.sh.deleteRow(iB + 1);
    sama([db.wb.some((x) => x.id === 'WB-B'), db.bio.some((x) => x.id === 'WB-B'), t.v.some((r) => r[0] === 'WB-B')], [false, false, false]);
    // 9. biodata baru lewat lembar tiruan
    const b = g.bioBaca_();
    b.sh.getRange(b.sh.getLastRow() + 1, 1, 1, b.v[0].length).setValues([g.absBaris_(b, { 'ID WB': 'WB-DPK1', 'NAMA': 'DEDE', 'AGAMA': 'Islam' })]);
    sama(db.bio.find((x) => x.id === 'WB-DPK1').agama, 'Islam');
    // 10. gabung: hapus lain lalu lengkapi + biodata digabung
    db.wb.push({ id: 'WB-C2', nisn: '', nik: '', nama: 'CICI', jk: 'P', tempat: 'BEKASI', tgl: '2009-05-06', rombel: 'R2', hp: '0899', email: '', status: 'Aktif', ket: '' });
    db.bio.push({ id: 'WB-C2', nama: 'CICI', agama: 'Kristen', alamat: 'Jl. Kenari' });
    g.absLupakan_(); t = g.absBaca_('WARGA BELAJAR');
    const rC = t.v.find((r) => r[0] === 'WB-ABCD1234').slice(); rC[g.absCol_(t, 'TEMPAT LAHIR')] = 'BEKASI'; rC[g.absCol_(t, 'NO HP')] = '0899';
    g.wbuGabung_('WB-ABCD1234', ['WB-C2'], rC);
    const cc = db.wb.filter((x) => x.nama === 'CICI');
    sama([cc.length, cc[0].tempat, cc[0].hp, db.bio.find((x) => x.id === 'WB-ABCD1234').agama, db.bio.some((x) => x.id === 'WB-C2')], [1, 'BEKASI', '0899', 'Kristen', false]);
    // 11. salinan Sheet: tulis ulang, lalu 'sama'; ubah langsung di Sheet -> dicatat & ditimpa
    let s = g.wbuSalin_(false);
    sama([s.wb, lembar['WARGA BELAJAR'].v[0].length, lembar['WARGA BELAJAR'].v.length - 1], [db.wb.length, 12, db.wb.length]);
    sama(lembar['WARGA BELAJAR'].v.find((r) => r[0] === 'WB-A')[1], '0012345678');
    sama(g.wbuSalin_(false), 'sama');
    lembar['WARGA BELAJAR'].v.find((r) => r[0] === 'WB-A')[3] = 'ADI DIUBAH';
    props.deleteProperty('WBU_SALIN_CEK');
    const nGalat = galatLog.length;
    s = g.wbuSalin_(false);
    sama([s.editLangsung, galatLog.length - nGalat, lembar['WARGA BELAJAR'].v.find((r) => r[0] === 'WB-A')[3]], [1, 1, 'ADI']);
    // 12. tahap 1 berhenti di mode utama
    sama(g.wbbKirim_(false), 'utama');
    // 13. Supabase tidak terjangkau: baca salinan Sheet, tulis ditolak
    ulang(); semuaGagal = true;
    t = g.absBaca_('WARGA BELAJAR');
    sama(t.v.length - 1, db.wb.length);
    pesan = ''; try { t.sh.getRange(2, 4).setValue('X'); } catch (e) { pesan = e.message; } sama(pesan, g.WBU.PESAN_RO);
    // 14. sakelar mati: semua kembali ke Sheet (tidak ada lembar tiruan)
    semuaGagal = false; mode = 'sheet'; ulang();
    sama([g.wbUtama_(), g.wbuSalin_(false)], [false, null]);
  } finally { sv.forEach((k) => { g[k] = simpan[k]; }); ulang(); props.deleteProperty('WBU_MODE'); }
});

tes('Rancangan 02: rombel/tutor/mapel/enroll/program (bayangan, tabel maya, lembar tiruan -> induk2_tulis, relasi, salinan, darurat)', () => {
  const g = konteks, sv = ['bljRpc_', 'bljKunci_', 'pmlCatatGalat_', 'simSs_', 'absId_', 'absBaca_', 'absLupakan_', 'absBaris_', 'absCol_', 'simTab_', 'absHariIni_'], simpan = {};
  sv.forEach((k) => { simpan[k] = g[k]; });
  [['ApiFlutter.gs', ['absBaca_', 'absLupakan_', 'absBaris_', 'absCol_']], ['SumberData.gs', ['simTab_']]].forEach(([f, fns]) => {
    const src = fs.readFileSync(path.join(dir, f), 'utf8');
    fns.forEach((fn) => {
      const i = src.indexOf('function ' + fn + '('), satuBaris = src.indexOf('\n', i);
      vm.runInContext(src.slice(i, src.slice(i, satuBaris).trim().endsWith('}') ? satuBaris : src.indexOf('\n}', i) + 2), konteks);
    });
  });
  // ---- Sheet tiruan ----
  const lembar = {};
  const buatLembar = (nama, v) => {
    const sh = { v: v, getName: () => nama, getLastRow: () => sh.v.length, getLastColumn: () => sh.v.reduce((m, r) => Math.max(m, r.length), 0),
      getDataRange: () => sh.getRange(1, 1, Math.max(1, sh.v.length), Math.max(1, sh.getLastColumn())), setFrozenRows: () => sh,
      getRange: (r, c, nr, nc) => { nr = nr || 1; nc = nc || 1; const rg = {
        getValues: () => Array.from({ length: nr }, (_, i) => Array.from({ length: nc }, (_, j) => ((sh.v[r - 1 + i] || [])[c - 1 + j] ?? ''))),
        setValues: (vals) => { vals.forEach((row, i) => { while (sh.v.length < r + i) sh.v.push([]); row.forEach((x, j) => { sh.v[r - 1 + i][c - 1 + j] = x; }); }); return rg; },
        setValue: (x) => rg.setValues([[x]]),
        clearContent: () => { for (let i = 0; i < nr; i++) for (let j = 0; j < nc; j++) if (sh.v[r - 1 + i]) sh.v[r - 1 + i][c - 1 + j] = ''; while (sh.v.length && sh.v[sh.v.length - 1].every((x) => x === '')) sh.v.pop(); return rg; },
        setNumberFormat: () => rg, setFontWeight: () => rg }; return rg; } };
    lembar[nama] = sh; return sh;
  };
  buatLembar('PROGRAM', [['KODE PROGRAM', 'NAMA PROGRAM', 'SETARA'], ['PKT-A', 'Paket A', 'SD/MI']]);
  buatLembar('TUTOR', [g.in2Hdr_('tutor'), ['TT-1', '', 'Budi', 'b@x.id', '', true, '', '', '', 'BCA', 8180085654, 'TRUE', 'Budi'], ['TT-2', '', 'Ani', '', '', 'FALSE', '', '', '', '', '', true, '']]);
  buatLembar('SIM MAPEL', [g.in2Hdr_('mapel'), ['MTK', 'Matematika', 'Umum', 'A, B, C'], ['IPA', 'IPA', 'Umum', 'B']]);
  buatLembar('SIM ROMBEL', [g.in2Hdr_('rombel'), ['R1', 'A4', 'PKT-A', 2, '', 'TRUE'], ['', '', '', '', '', '']]);
  buatLembar('ENROLL MAPEL', [g.in2Hdr_('enroll'), ['E1', 'R1', 'MTK', 'TT-1', 'true', '2026-10-13 17:17', 'Disetujui', ''], ['E1', 'R1', 'MTK', 'TT-1', 'true', 'GANDA ID', 'Disetujui', '']]);
  ['unit', 'ruang', 'pengaturan', 'pengguna', 'peran', 'izin', 'tugas', 'kat', 'tag', 'ker', 'tf', 'trx'].forEach((j) => buatLembar(g.IN2.TABEL[j].tab, [g.in2Hdr_(j)]));   // 02b/02c/02d: kosong di tes ini
  g.simSs_ = () => ({ getSheetByName: (n) => lembar[n] || null, insertSheet: (n) => buatLembar(n, []) });
  // ---- Supabase tiruan ----
  let db = null, mode = 'sheet', semuaGagal = false;
  const rpc = [], galatLog = [];
  const kunci = { program: 'kode', tutor: 'id', mapel: 'kode', rombel: 'id', enroll: 'id' };
  const cek = (n, x) => {   // relasi & unik sederhana
    if (n === 'rombel' && x.tutor && !db.tutor.some((y) => y.id === x.tutor)) return 'Tutor tidak ditemukan.';
    if (n === 'enroll') {
      if (!db.rombel.some((y) => y.id === x.rombel)) return 'Rombel tidak ditemukan.';
      if (x.tutor && !db.tutor.some((y) => y.id === x.tutor)) return 'Tutor tidak ditemukan.';
      if (x.aktif && db.enroll.some((y) => y.id !== x.id && y.aktif && y.rombel === x.rombel && y.mapel === x.mapel)) return 'Mapel ini sudah aktif di rombel tersebut.';
    }
    return '';
  };
  const dipakai = (n, id) => (n === 'tutor' && (db.rombel.some((y) => y.tutor === id) || db.enroll.some((y) => y.tutor === id))) || (n === 'rombel' && db.enroll.some((y) => y.rombel === id));
  g.bljKunci_ = () => 'k';
  g.absId_ = () => 'abcd1234';
  g.absHariIni_ = () => '2026-12-18';
  g.pmlCatatGalat_ = (a, fn, pesan) => galatLog.push(fn + ':' + pesan);
  g.bljRpc_ = (fn, isi) => {
    rpc.push(fn);
    if (fn === 'induk2_mode') return { kode: 200, data: { sumber: mode, utama: mode === 'supabase' ? ['program', 'tutor', 'mapel', 'rombel', 'enroll'] : [] } };
    if (fn === 'induk2_bayangan_set') { db = Object.assign(db || {}, JSON.parse(JSON.stringify(isi.p_data))); return { kode: 200, data: { jumlah: {}, galat: [], dilewati: [] } }; }
    if (fn === 'induk2_semua') return semuaGagal ? { kode: 0 } : { kode: 200, data: Object.assign({ sumber: mode }, JSON.parse(JSON.stringify(db))) };
    if (fn === 'induk2_paritas_catat') return { kode: 200, data: 1 };
    if (fn === 'induk2_tulis') return { kode: 200, data: isi.p_item.map((op) => {
      const arr = db[op.tabel], i = arr.findIndex((x) => x[kunci[op.tabel]] === op.id);
      if (op.aksi === 'hapus') { if (dipakai(op.tabel, op.id)) return { ok: false, id: op.id, galat: 'Data masih dipakai di tabel lain; nonaktifkan saja.' }; if (i >= 0) arr.splice(i, 1); return { ok: true, id: op.id }; }
      const baru = Object.assign(i >= 0 ? {} : { aktif: true, status: 'Disetujui' }, i >= 0 ? arr[i] : {}, op.isi, { [kunci[op.tabel]]: op.id });
      const salah = cek(op.tabel, baru);
      if (salah) return { ok: false, id: op.id, galat: salah };
      if (i >= 0) arr[i] = baru; else arr.push(baru);
      return { ok: true, id: op.id };
    }) };
    return { kode: 0 };
  };
  const ulang = () => { g.IN2_MEMO_.mode = null; g.IN2_MEMO_.data = null; g.IN2_MEMO_.tunda = null; g.ABS_MEMO_.tab = {}; g.ABS_MEMO_.ss = null; cache.remove('in2_mode2'); };
  try {
    ulang();
    // 1. sakelar mati: bayangan dinormalkan (boolean, angka -> teks, baris kosong / ID ganda tidak dikirim)
    sama(g.in2Utama_(), false);
    let k = g.in2Kirim_(false);
    sama([db.tutor[0].aktif, db.tutor[0].rekening, db.tutor[0].pribadi, db.tutor[1].aktif, db.rombel.length, db.rombel[0].tingkat, db.enroll.length, db.enroll[0].aktif],
      [true, '8180085654', true, false, 1, '2', 1, true]);
    sama(g.in2Kirim_(false), 'sama');
    let p = g.in2Paritas_();
    sama([p.selisih, p.jumlahSheet, p.jumlahSb], [0, 7, 7]);
    // 2. sakelar hidup: tabel maya + simTab_ (nama SIM ROMBEL) = lembar yang sama
    mode = 'supabase'; ulang();
    const t = g.absBaca_('ROMBEL');
    sama([t.v.length, t.v[1][g.absCol_(t, 'AKTIF')], t.sh.getName(), g.simTab_('ROMBEL') === t.sh], [2, true, 'SIM ROMBEL', true]);
    // 3. ubah wali kelas: tutor harus ada (relasi), galat tampil, tabel maya tidak berubah
    let pesan = '';
    try { t.sh.getRange(2, g.absCol_(t, 'TUTOR') + 1).setValue('TT-9'); } catch (e) { pesan = e.message; }
    sama([pesan, t.v[1][g.absCol_(t, 'TUTOR')]], ['Tutor tidak ditemukan.', '']);
    rpc.length = 0;
    t.sh.getRange(2, g.absCol_(t, 'TUTOR') + 1).setValue('TT-1');
    sama([db.rombel[0].tutor, rpc], ['TT-1', ['induk2_tulis']]);
    // 4. tutor baru lewat appendRow: ID TT- dibuat, AKTIF boolean
    const tt = g.absBaca_('TUTOR');
    tt.sh.appendRow(g.absBaris_(tt, { 'NAMA TUTOR': 'Citra', 'AKTIF': 'TRUE', 'EMAIL': 'c@x.id' }));
    sama(db.tutor.find((x) => x.nama === 'Citra'), { aktif: true, status: 'Disetujui', nama: 'Citra', email: 'c@x.id', id: 'TT-abcd1234' });
    // 5. hapus tutor yang masih dipakai ditolak; mapel tanpa kode ditolak
    pesan = ''; try { tt.sh.deleteRow(2); } catch (e) { pesan = e.message; } sama(pesan, 'Data masih dipakai di tabel lain; nonaktifkan saja.');
    const tm = g.absBaca_('MAPEL');
    pesan = ''; try { tm.sh.appendRow(['', 'Fisika', '', '']); } catch (e) { pesan = e.message; } sama(pesan, 'KODE MAPEL wajib diisi.');
    // 6. antrean: lepas enroll lama + aktifkan yang baru = satu permintaan, urutan dijaga
    const te = g.absBaca_('ENROLL MAPEL');
    rpc.length = 0; g.in2Tunda_();
    te.sh.getRange(2, g.absCol_(te, 'AKTIF') + 1).setValue(false);
    te.sh.appendRow(g.absBaris_(te, { 'ID ENROLL': 'E2', 'ROMBEL': 'R1', 'MAPEL': 'MTK', 'TUTOR': 'TT-abcd1234', 'AKTIF': true }));
    sama([rpc.slice(), g.in2Kirim2_(), rpc], [[], 2, ['induk2_tulis']]);
    sama([db.enroll.find((x) => x.id === 'E1').aktif, db.enroll.find((x) => x.id === 'E2').tutor], [false, 'TT-abcd1234']);
    // 7. salinan Sheet: tulis ulang (boolean tetap boolean), lalu 'sama'; ubahan langsung -> dicatat & ditimpa
    let s = g.in2Salin_(false);
    sama([s.jumlah.tutor, lembar['SIM ROMBEL'].v.length, lembar['SIM ROMBEL'].v[1][4], lembar['TUTOR'].v[1][5]], [3, 2, 'TT-1', true]);
    sama(g.in2Salin_(false), 'sama');
    lembar['SIM MAPEL'].v[1][1] = 'DIUBAH LANGSUNG';
    props.deleteProperty('IN2_SALIN_CEK');
    const nG = galatLog.length;
    s = g.in2Salin_(false);
    sama([s.editLangsung, galatLog.length - nG, lembar['SIM MAPEL'].v[1][1]], [1, 1, 'Matematika']);
    rpc.length = 0;   // 02b: tiga jenis lain masih bayangan -> hanya mereka yang dikirim
    const kb = g.in2Kirim_(false);
    sama([typeof kb, rpc, Object.keys(db).length], ['object', ['induk2_impor', 'induk2_impor', 'induk2_impor', 'induk2_impor', 'induk2_impor', 'induk2_impor', 'induk2_impor', 'induk2_impor', 'induk2_impor', 'induk2_impor', 'induk2_impor', 'induk2_impor', 'induk2_impor', 'induk2_impor', 'induk2_impor', 'induk2_impor', 'induk2_impor', 'induk2_impor', 'induk2_impor', 'induk2_impor', 'induk2_impor', 'induk2_impor', 'induk2_impor', 'induk2_impor', 'induk2_bayangan_set'], 40]);
    // 8. Supabase tidak terjangkau: salinan Sheet, tulis ditolak
    ulang(); semuaGagal = true;
    const t2 = g.absBaca_('ROMBEL');
    sama(t2.v.length, 2);
    pesan = ''; try { t2.sh.getRange(2, 2).setValue('X'); } catch (e) { pesan = e.message; } sama(pesan, g.IN2.PESAN_RO);
    // 9. tab lain tidak tersentuh
    sama(g.in2Jenis_('WARGA BELAJAR'), '');
  } finally { sv.forEach((k2) => { g[k2] = simpan[k2]; }); ulang(); props.deleteProperty('IN2_MODE2'); }
});

tes('Rancangan 02b: unit/ruang/pengaturan (sakelar per jenis, jam/angka/Ya-Tidak/teks berbaris, relasi unit, salinan)', () => {
  const g = konteks, sv = ['bljRpc_', 'bljKunci_', 'pmlCatatGalat_', 'simSs_', 'absId_', 'absBaca_', 'absLupakan_', 'absBaris_', 'absCol_', 'simTab_', 'absHariIni_', 'absSimBaca_'], simpan = {};
  sv.forEach((k) => { simpan[k] = g[k]; });
  [['ApiFlutter.gs', ['absBaca_', 'absLupakan_', 'absBaris_', 'absCol_', 'absSimBaca_']], ['SumberData.gs', ['simTab_']]].forEach(([f, fns]) => {
    const src = fs.readFileSync(path.join(dir, f), 'utf8');
    fns.forEach((fn) => {
      const i = src.indexOf('function ' + fn + '('), satuBaris = src.indexOf('\n', i);
      vm.runInContext(src.slice(i, src.slice(i, satuBaris).trim().endsWith('}') ? satuBaris : src.indexOf('\n}', i) + 2), konteks);
    });
  });
  // ---- Sheet tiruan (getDisplayValues: jam Sheet = tanggal 1899 -> "09:00:00", angka -> "62,500") ----
  const lembar = {}, tampil = (x) => x instanceof Date ? String(x.getUTCHours()).padStart(2, '0') + ':' + String(x.getUTCMinutes()).padStart(2, '0') + ':00'
    : (typeof x === 'number' ? x.toLocaleString('en-US') : String(x));
  const buatLembar = (nama, v) => {
    const sh = { v: v, getName: () => nama, getLastRow: () => sh.v.length, getLastColumn: () => sh.v.reduce((m, r) => Math.max(m, r.length), 0),
      getDataRange: () => sh.getRange(1, 1, Math.max(1, sh.v.length), Math.max(1, sh.getLastColumn())), setFrozenRows: () => sh,
      getRange: (r, c, nr, nc) => { nr = nr || 1; nc = nc || 1; const rg = {
        getValues: () => Array.from({ length: nr }, (_, i) => Array.from({ length: nc }, (_, j) => ((sh.v[r - 1 + i] || [])[c - 1 + j] ?? ''))),
        getDisplayValues: () => rg.getValues().map((row) => row.map(tampil)),
        setValues: (vals) => { vals.forEach((row, i) => { while (sh.v.length < r + i) sh.v.push([]); row.forEach((x, j) => { sh.v[r - 1 + i][c - 1 + j] = x; }); }); return rg; },
        setValue: (x) => rg.setValues([[x]]),
        clearContent: () => { for (let i = 0; i < nr; i++) for (let j = 0; j < nc; j++) if (sh.v[r - 1 + i]) sh.v[r - 1 + i][c - 1 + j] = ''; while (sh.v.length && sh.v[sh.v.length - 1].every((x) => x === '')) sh.v.pop(); return rg; },
        setNumberFormat: () => rg, setFontWeight: () => rg }; return rg; } };
    lembar[nama] = sh; return sh;
  };
  ['program', 'tutor', 'mapel', 'rombel', 'enroll'].forEach((j) => buatLembar(g.simNamaTab_(g.IN2.TABEL[j].tab), [g.in2Hdr_(j)]));
  buatLembar('UNIT BELAJAR', [g.in2Hdr_('unit'),
    ['UNIT-A', 'Unit Losari', '', '', 'Ya', 'Admin', '2026-12-01 21:08:33', 'USR-1', ''],
    ['UNIT-B', 'Unit Sampiran', 'Jl. Living\nNo 63', 'Kantor Pusat', 'Ya', 'Admin', '2026-11-12 9:50:45', '', 'Ya'],
    ['UNIT-C', 'Unit Lama', '', '', 'Tidak', '', '', '', '']]);
  buatLembar('RUANG BELAJAR', [g.in2Hdr_('ruang'), ['RK01', 'Ruang Kelas 01', 'UNIT-B', '15', '', 'TRUE'], ['RTR', 'Ruang Tutor', 'UNIT-B', 8, '', 'FALSE']]);
  buatLembar('PENGATURAN', [g.in2Hdr_('pengaturan'), ['PKBM', 'PKBM Tunas', 'P99', 'Kab. Cirebon', 'ATIN', '2026/2027', 'Ganjil', 'PENGATURAN_Images/x.png', 62500, '',
    new Date(Date.UTC(1899, 11, 30, 9, 0)), new Date(Date.UTC(1899, 11, 30, 18, 0)), '', 'YAYASAN', 'Ijin Ops\nAkta Notaris', '', '0812']]);
  ['pengguna', 'peran', 'izin', 'tugas', 'kat', 'tag', 'ker', 'tf', 'trx'].forEach((j) => buatLembar(g.IN2.TABEL[j].tab, [g.in2Hdr_(j)]));   // 02c/02d: kosong di tes ini
  g.simSs_ = () => ({ getSheetByName: (n) => lembar[n] || null, insertSheet: (n) => buatLembar(n, []) });
  // ---- Supabase tiruan (tipe kolom seperti database: angka -> integer, kosong -> null) ----
  let db = {}, utama = ['program', 'tutor', 'mapel', 'rombel', 'enroll'], kiriman = null;
  const rpc = [], galatLog = [], kunci = { unit: 'id', ruang: 'kode', pengaturan: 'id' };
  const tipe = (n, x) => { ['honor_per_hadir', 'kapasitas'].forEach((k) => { if (k in x) x[k] = x[k] === '' || x[k] === null ? null : Number(x[k]); }); return x; };
  g.bljKunci_ = () => 'k';
  g.absId_ = () => 'abcd1234';
  g.absHariIni_ = () => '2026-12-18';
  g.pmlCatatGalat_ = (a, fn, pesan) => galatLog.push(fn + ':' + pesan);
  g.bljRpc_ = (fn, isi) => {
    rpc.push(fn);
    if (fn === 'induk2_mode') return { kode: 200, data: { sumber: 'supabase', utama: utama.slice() } };
    if (fn === 'induk2_bayangan_set') {
      kiriman = JSON.parse(JSON.stringify(isi.p_data));
      Object.keys(kiriman).forEach((n) => { db[n] = kiriman[n].map((x) => tipe(n, Object.assign({}, x))); });
      return { kode: 200, data: { jumlah: {}, galat: [], dilewati: [] } };
    }
    if (fn === 'induk2_semua') return { kode: 200, data: Object.assign(Object.fromEntries(utama.map((j) => [j, []])), { sumber: 'supabase', utama: utama, program: [], tutor: [], mapel: [], rombel: [], enroll: [] }, JSON.parse(JSON.stringify(db))) };
    if (fn === 'induk2_paritas_catat') return { kode: 200, data: 1 };
    if (fn === 'induk2_tulis') return { kode: 200, data: isi.p_item.map((op) => {
      const arr = db[op.tabel], i = arr.findIndex((x) => x[kunci[op.tabel]] === op.id);
      const baru = tipe(op.tabel, Object.assign(i >= 0 ? {} : { aktif: true }, i >= 0 ? arr[i] : {}, JSON.parse(JSON.stringify(op.isi)), { [kunci[op.tabel]]: op.id }));
      if (op.tabel === 'ruang' && !db.unit.some((u) => u.id === baru.unit)) return { ok: false, id: op.id, galat: 'Unit belajar tidak ditemukan.' };
      if (op.tabel === 'unit' && baru.utama) db.unit.forEach((u) => { if (u.id !== op.id) u.utama = false; });
      if (i >= 0) arr[i] = baru; else arr.push(baru);
      return { ok: true, id: op.id };
    }) };
    return { kode: 0 };
  };
  const ulang = () => { g.IN2_MEMO_.mode = null; g.IN2_MEMO_.data = null; g.IN2_MEMO_.tunda = null; g.ABS_MEMO_.tab = {}; g.ABS_MEMO_.ss = null; cache.remove('in2_mode2'); };
  try {
    ulang();
    // 1. Rancangan 02 utama, 02b bayangan: hanya tiga jenis baru yang dikirim, dinormalkan
    sama([g.in2Utama_('rombel'), g.in2Utama_('pengaturan'), g.in2Utama_(), g.in2Daftar_(false)], [true, false, true, ['unit', 'ruang', 'pengaturan', 'pengguna', 'peran', 'izin', 'tugas', 'kat', 'tag', 'ker', 'tf', 'trx', 'hon', 'hbyr', 'slip', 'kw', 'va', 'gw', 'aqr', 'bs', 'dis', 'rfd', 'rfs', 'rft', 'rfp', 'rfn', 'rfk', 'pdm', 'prb', 'mtr', 'pmw', 'sis', 'spin', 'prof', 'snon', 'nil', 'nu', 'ndis', 'rr', 'knk', 'ujj', 'uja', 'ujp', 'ujk', 'ujh', 'muj', 'slu', 'jun', 'pwu', 'twu', 'plu', 'bau', 'pcu', 'slj', 'sbl', 'pwb', 'pks', 'kdd', 'ahr']]);
    g.in2Kirim_(false);
    const pg = kiriman.pengaturan[0];
    sama(Object.keys(kiriman), ['unit', 'ruang', 'pengaturan', 'pengguna', 'peran', 'izin', 'tugas', 'kat', 'tag', 'ker', 'tf', 'trx', 'hon', 'hbyr', 'slip', 'kw', 'va', 'gw', 'aqr', 'bs', 'dis', 'rfd', 'rfs', 'rft', 'rfp', 'rfn', 'rfk', 'pdm', 'prb', 'mtr', 'pmw', 'sis', 'spin', 'prof', 'snon']);
    sama([pg.jam_buka, pg.jam_tutup, pg.honor_per_hadir, pg.absensi_aktif, pg.kop_kwitansi, pg.tahun_pelajaran], ['09:00', '18:00', '62500', true, 'Ijin Ops\nAkta Notaris', '2026/2027']);
    sama(kiriman.unit.map((u) => [u.id, u.aktif, u.utama]), [['UNIT-A', true, false], ['UNIT-B', true, true], ['UNIT-C', false, false]]);
    sama([kiriman.unit[1].alamat, kiriman.ruang.map((r) => [r.kapasitas, r.aktif])], ['Jl. Living\nNo 63', [['15', true], ['8', false]]]);
    // 2. paritas: Supabase mengembalikan integer -> tetap cocok
    const p = g.in2Paritas_();
    sama([p.jenis, p.selisih, p.jumlahSheet, p.jumlahSb], [['unit', 'ruang', 'pengaturan', 'pengguna', 'peran', 'izin', 'tugas', 'kat', 'tag', 'ker', 'tf', 'trx', 'hon', 'hbyr', 'slip', 'kw', 'va', 'gw', 'aqr', 'bs', 'dis', 'rfd', 'rfs', 'rft', 'rfp', 'rfn', 'rfk', 'pdm', 'prb', 'mtr', 'pmw', 'sis', 'spin', 'prof', 'snon', 'nil', 'nu', 'ndis', 'rr', 'knk', 'ujj', 'uja', 'ujp', 'ujk', 'ujh', 'muj', 'slu', 'jun', 'pwu', 'twu', 'plu', 'bau', 'pcu', 'slj', 'sbl', 'pwb', 'pks', 'kdd', 'ahr'], 0, 6, 6]);
    // 3. sakelar per jenis dihidupkan: pembaca lama (getDisplayValues) mendapat nilai yang sama
    utama = g.IN2.URUT.slice(); ulang();
    const sim = g.absSimBaca_();
    sama([sim.tahun, sim.semester, sim.jamBuka, sim.jamTutup, sim.aktif, sim.lembaga], ['2026/2027', 'Ganjil', '09:00', '18:00', true, 'PKBM Tunas']);
    const tp = g.absBaca_('PENGATURAN');
    sama([tp.sh.getName(), g.simTab_('PENGATURAN') === tp.sh, tp.sh.getRange(1, 1, 2, tp.v[0].length).getDisplayValues()[1][14]], ['PENGATURAN', true, 'Ijin Ops\nAkta Notaris']);
    // 4. ganti semester otomatis (setValue satu sel) -> satu kolom saja yang dikirim
    rpc.length = 0;
    const lamaTulis = g.bljRpc_; let opTulis = null;
    g.bljRpc_ = (fn, isi) => { if (fn === 'induk2_tulis') opTulis = isi.p_item; return lamaTulis(fn, isi); };
    tp.sh.getRange(2, g.absCol_(tp, 'SEMESTER') + 1).setValue('Genap');
    sama([opTulis, db.pengaturan[0].semester], [[{ tabel: 'pengaturan', aksi: 'simpan', id: 'PKBM', isi: { semester: 'Genap' } }], 'Genap']);
    // 5. unit utama pindah; ruang ke unit yang tidak ada ditolak; ruang tanpa kode ditolak
    const tu = g.absBaca_('UNIT BELAJAR');
    tu.sh.getRange(2, g.absCol_(tu, 'UTAMA') + 1).setValue('Ya');
    sama([opTulis[0].isi, db.unit.map((u) => u.utama)], [{ utama: true }, [true, false, false]]);
    const tr = g.absBaca_('RUANG BELAJAR', g.IND.ruang.hdr);
    let pesan = ''; try { tr.sh.appendRow(g.absBaris_(tr, { 'KODE RUANG': 'LAB', 'NAMA RUANG': 'Lab', 'UNIT': 'UNIT-X', 'AKTIF': true })); } catch (e) { pesan = e.message; }
    sama([pesan, tr.v.length], ['Unit belajar tidak ditemukan.', 3]);
    pesan = ''; try { tr.sh.appendRow(['', 'Tanpa Kode', 'UNIT-A', '', '', true]); } catch (e) { pesan = e.message; }
    sama(pesan, 'KODE RUANG wajib diisi.');
    tr.sh.appendRow(g.absBaris_(tr, { 'KODE RUANG': 'LAB', 'NAMA RUANG': 'Lab', 'UNIT': 'UNIT-A', 'KAPASITAS': '12', 'AKTIF': true }));
    sama(db.ruang.find((r) => r.kode === 'LAB'), { aktif: true, nama: 'Lab', unit: 'UNIT-A', kapasitas: 12, kode: 'LAB' });
    // 6. salinan Sheet: Ya/Tidak tetap, angka tetap angka, jam teks; lalu 'sama'
    const s = g.in2Salin_(false);
    sama([s.jumlah.unit, s.jumlah.ruang, s.jumlah.pengaturan, s.jumlah.rombel], [3, 3, 1, 0]);
    sama([lembar['UNIT BELAJAR'].v[1].slice(4, 9), lembar['UNIT BELAJAR'].v[3][4]], [['Ya', 'Admin', '2026-12-01 21:08:33', 'USR-1', 'Ya'], 'Tidak']);
    const lp = lembar['PENGATURAN'].v[1];
    sama([lp[6], lp[8], lp[10], lp[12], lp[14], lembar['RUANG BELAJAR'].v[1][3]], ['Genap', 62500, '09:00', true, 'Ijin Ops\nAkta Notaris', 15]);
    sama([g.in2Salin_(false), galatLog], ['sama', []]);   // peralihan jenis: tanpa laporan palsu
    lembar['PENGATURAN'].v[1][6] = 'Ganjil';   // ubahan langsung di Sheet -> dicatat lalu ditimpa
    props.deleteProperty('IN2_SALIN_CEK');
    const s2 = g.in2Salin_(false);
    sama([s2.editLangsung, galatLog.length, lembar['PENGATURAN'].v[1][6]], [1, 1, 'Genap']);
    sama(g.in2Kirim_(false), 'utama');
  } finally { sv.forEach((k2) => { g[k2] = simpan[k2]; }); ulang(); props.deleteProperty('IN2_MODE2'); }
});

tes('Rancangan 02c: Pengguna di Supabase (kode hanya hash, login hash + st2, reset/akun baru, salinan login staf seketika)', () => {
  const g = konteks, sv = ['bljRpc_', 'bljKunci_', 'pmlCatatGalat_', 'simSs_', 'absId_', 'absBaca_', 'absLupakan_', 'absBaris_', 'absCol_', 'simTab_', 'absHariIni_',
    'getSheet', 'getSheetData', 'getSheetMentah_', 'SpreadsheetApp', 'catat_', 'mtAktif_', 'pastikanSheetPeran_', 'wajibAdmin_', 'hapusEnrollmentPengguna_',
    'segarkanNamaEnrollment_', 'indukSelarasTutor_', 'perfHapusCache_', 'izPeranKustom_', 'SHEET_MEMO_'], simpan = {};
  sv.forEach((k) => { simpan[k] = g[k]; });
  const uBlob = Utilities.newBlob;
  Utilities.newBlob = (x) => ({ getBytes: () => Array.from(Buffer.from(String(x), 'utf8')).map((b) => (b > 127 ? b - 256 : b)),
    getDataAsString: () => Buffer.from(x.map((b) => b & 255)).toString('utf8') });
  [['ApiFlutter.gs', ['absBaca_', 'absLupakan_', 'absBaris_', 'absCol_']], ['SumberData.gs', ['simTab_']]].forEach(([f, fns]) => {
    const src = fs.readFileSync(path.join(dir, f), 'utf8');
    fns.forEach((fn) => {
      const i = src.indexOf('function ' + fn + '('), satuBaris = src.indexOf('\n', i);
      vm.runInContext(src.slice(i, src.slice(i, satuBaris).trim().endsWith('}') ? satuBaris : src.indexOf('\n}', i) + 2), konteks);
    });
  });
  vm.runInContext(fs.readFileSync(path.join(dir, 'SheetUtils.gs'), 'utf8'), konteks);
  // ---- Sheet tiruan ----
  const lembar = {};
  const buatLembar = (nama, v) => {
    const sh = { v: v, getName: () => nama, getLastRow: () => sh.v.length, getLastColumn: () => sh.v.reduce((m, r) => Math.max(m, r.length), 0),
      getMaxRows: () => 1000, getDataRange: () => sh.getRange(1, 1, Math.max(1, sh.v.length), Math.max(1, sh.getLastColumn())), setFrozenRows: () => sh,
      getRange: (r, c, nr, nc) => { nr = nr || 1; nc = nc || 1; const rg = {
        getValues: () => Array.from({ length: nr }, (_, i) => Array.from({ length: nc }, (_, j) => ((sh.v[r - 1 + i] || [])[c - 1 + j] ?? ''))),
        setValues: (vals) => { vals.forEach((row, i) => { while (sh.v.length < r + i) sh.v.push([]); row.forEach((x, j) => { sh.v[r - 1 + i][c - 1 + j] = x; }); }); return rg; },
        setValue: (x) => rg.setValues([[x]]),
        clearContent: () => { for (let i = 0; i < nr; i++) for (let j = 0; j < nc; j++) if (sh.v[r - 1 + i]) sh.v[r - 1 + i][c - 1 + j] = ''; while (sh.v.length && sh.v[sh.v.length - 1].every((x) => x === '')) sh.v.pop(); return rg; },
        setNumberFormat: () => rg, setFontWeight: () => rg, setDataValidation: () => rg }; return rg; } };
    lembar[nama] = sh; return sh;
  };
  ['program', 'tutor', 'mapel', 'rombel', 'enroll', 'unit', 'ruang', 'pengaturan', 'peran', 'izin', 'tugas', 'kat', 'tag', 'ker', 'tf', 'trx'].forEach((j) => buatLembar(g.simNamaTab_(g.IN2.TABEL[j].tab), [g.in2Hdr_(j)]));
  buatLembar('Pengguna', [g.PERAN.HEADERS_PENGGUNA.slice(),
    ['USR-A', 'Admin Satu', 'Admin', 'abcd2345', '', 'Aktif', '2025-01-01 08:00:00'],
    ['USR-B', 'Tutor  Dua', 'Tutor', 'QWER2345', '0812', 'Aktif', '2025-01-02 08:00:00'],
    ['USR-C', 'Lama', 'Tutor', '', '', 'Nonaktif', '']]);
  const ss = { getSheetByName: (n) => lembar[n] || null, insertSheet: (n) => buatLembar(n, []) };
  g.simSs_ = () => ss;
  g.SpreadsheetApp = { getActiveSpreadsheet: () => ss, flush() {}, newDataValidation: () => { throw new Error('tidak di tes'); } };
  g.SHEET_MEMO_ = null;
  // ---- Supabase tiruan ----
  let db = {}, utama = ['program', 'tutor', 'mapel', 'rombel', 'enroll', 'unit', 'ruang', 'pengaturan'], kiriman = null, stafSet = [];
  const ops = [];
  g.bljKunci_ = () => 'kunci-uji';
  g.absId_ = () => 'abcd1234';
  g.absHariIni_ = () => '2026-12-18';
  g.pmlCatatGalat_ = () => {};
  g.catat_ = () => {}; g.mtAktif_ = () => false; g.pastikanSheetPeran_ = () => {}; g.perfHapusCache_ = () => {};
  g.wajibAdmin_ = () => ({ id: 'USR-A', nama: 'Admin Satu', peran: 'Admin' });
  g.hapusEnrollmentPengguna_ = () => {}; g.segarkanNamaEnrollment_ = () => {}; g.indukSelarasTutor_ = () => {}; g.izPeranKustom_ = () => null;
  g.bljRpc_ = (fn, isi) => {
    if (fn === 'induk2_mode') return { kode: 200, data: { sumber: 'supabase', utama: utama.slice() } };
    if (fn === 'induk2_bayangan_set') { kiriman = JSON.parse(JSON.stringify(isi.p_data)); Object.keys(kiriman).forEach((n) => { db[n] = kiriman[n]; }); return { kode: 200, data: { jumlah: {}, galat: [], dilewati: [] } }; }
    if (fn === 'induk2_semua') return { kode: 200, data: Object.assign(Object.fromEntries(utama.map((j) => [j, []])), { sumber: 'supabase', utama: utama, program: [], tutor: [], mapel: [], rombel: [], enroll: [], unit: [], ruang: [], pengaturan: [] }, JSON.parse(JSON.stringify(db))) };
    if (fn === 'induk2_paritas_catat') return { kode: 200, data: 1 };
    if (fn === 'induk_set') { stafSet.push(JSON.parse(JSON.stringify(isi.p_baris))); return { kode: 200, data: 1 }; }
    if (fn === 'induk2_tulis') return { kode: 200, data: isi.p_item.map((op) => {
      ops.push(JSON.parse(JSON.stringify(op)));
      const arr = db[op.tabel], i = arr.findIndex((x) => x.id === op.id);
      const baru = Object.assign(i >= 0 ? {} : { status: 'Aktif', kode_hash: '' }, i >= 0 ? arr[i] : {}, op.isi, { id: op.id });
      if (baru.kode_hash && !/^[0-9a-f]{64}$/.test(baru.kode_hash)) return { ok: false, id: op.id, galat: 'Kode akses hanya boleh disimpan sebagai hash.' };
      if (i >= 0) arr[i] = baru; else arr.push(baru);
      return { ok: true, id: op.id };
    }) };
    return { kode: 0 };
  };
  const h = (id, kode) => g.sha256_(g.pepper_() + ':staf:' + id + ':' + kode.toUpperCase());
  const ulang = () => { g.IN2_MEMO_.mode = null; g.IN2_MEMO_.data = null; g.IN2_MEMO_.tunda = null; g.ABS_MEMO_.tab = {}; g.ABS_MEMO_.ss = null; cache.remove('in2_mode2'); };
  const login = (nama, kode) => { cache.remove('gagal_' + g.normNama_(nama).replace(/[^a-z0-9]/g, '')); return g.waStafLogin(nama, kode); };
  try {
    ulang();
    // 1. bayangan: hanya hash yang dikirim (sama dengan hash login staf_masuk), teks biasa tidak pernah keluar
    g.in2Kirim_(true);
    const kp = kiriman.pengguna;
    sama(kp.map((x) => [x.id, x.kode_hash, x.status]), [['USR-A', h('USR-A', 'ABCD2345'), 'Aktif'], ['USR-B', h('USR-B', 'QWER2345'), 'Aktif'], ['USR-C', '', 'Nonaktif']]);
    sama([/abcd2345|QWER2345/i.test(JSON.stringify(kiriman)), kp[1].nama, kp[1].kontak], [false, 'Tutor Dua', '0812']);
    sama(g.iksStaf_().map((x) => x.h), [h('USR-A', 'ABCD2345'), h('USR-B', 'QWER2345'), '']);
    const p = g.in2Paritas_();
    sama([p.jenis, p.selisih, p.cocok], [['pengguna', 'peran', 'izin', 'tugas', 'kat', 'tag', 'ker', 'tf', 'trx', 'hon', 'hbyr', 'slip', 'kw', 'va', 'gw', 'aqr', 'bs', 'dis', 'rfd', 'rfs', 'rft', 'rfp', 'rfn', 'rfk', 'pdm', 'prb', 'mtr', 'pmw', 'sis', 'spin', 'prof', 'snon', 'nil', 'nu', 'ndis', 'rr', 'knk', 'ujj', 'uja', 'ujp', 'ujk', 'ujh', 'muj', 'slu', 'jun', 'pwu', 'twu', 'plu', 'bau', 'pcu', 'slj', 'sbl', 'pwb', 'pks', 'kdd', 'ahr'], 0, 3]);
    // 2. login cadangan saat Sheet masih teks biasa: tetap jalan, tanda st2 yang bisa diperiksa
    const r1 = login('admin satu', 'ABCD2345');
    sama([r1.sukses, String(r1.token).split('.')[0], g.iksTandaSt2_(r1.token)], [true, 'st2', 'USR-A']);
    sama(login('Admin Satu', 'SALAH999').sukses, false);
    // 3. sakelar hidup: salinan Sheet berisi hash, tabel Pengguna dibaca dari Supabase lewat getSheet/getSheetData
    utama = g.IN2.URUT.slice(); ulang();
    g.in2Salin_(true);
    sama([lembar.Pengguna.v[0][3], lembar.Pengguna.v[1][3], lembar.Pengguna.v[3][3], /abcd2345|QWER2345/i.test(JSON.stringify(lembar.Pengguna.v))],
      ['Kode Akses', h('USR-A', 'ABCD2345'), '', false]);
    ulang();
    sama([g.getSheet('Pengguna')._in2, g.getSheetData('Pengguna').length, g.bacaPengguna_()[1].kode], ['pengguna', 4, h('USR-B', 'QWER2345')]);
    sama([login('Tutor Dua', 'qwer2345').sukses, login('Tutor Dua', 'h' + h('USR-B', 'QWER2345')).sukses, login('Tutor Dua', h('USR-B', 'QWER2345')).sukses], [true, false, false]);
    // 4. Reset Kode: kode baru tampil sekali, yang terkirim hanya hash; salinan login staf dikirim seketika
    stafSet.length = 0; ops.length = 0;
    const kb = g.waAdminResetKode('t', 'USR-B');
    sama([ops, kb.length], [[{ tabel: 'pengguna', aksi: 'simpan', id: 'USR-B', isi: { kode_hash: h('USR-B', kb) } }], 8]);
    sama([stafSet.length, stafSet[0] && stafSet[0][1].h], [1, h('USR-B', kb)]);
    ulang();
    sama([login('Tutor Dua', kb).sukses, login('Tutor Dua', 'QWER2345').sukses], [true, false]);
    // 5. akun baru: kode dikembalikan sekali ke Admin, hash memakai ID yang dibuat
    ops.length = 0;
    const rb = g.waAdminSimpanPengguna('t', { nama: 'Bendahara Baru', peran: 'Bendahara', hp: '', status: 'Aktif' });
    const op = ops[0];
    sama([rb.sukses, rb.kode.length, op.aksi, /^USR-/.test(op.id), op.isi.kode_hash === h(op.id, rb.kode), JSON.stringify(ops).indexOf(rb.kode)], [true, 8, 'simpan', true, true, -1]);
    ulang();
    sama([login('Bendahara Baru', rb.kode).sukses, g.waAdminSimpanPengguna('t', { id: op.id, nama: 'Bendahara Baru', peran: 'Bendahara', hp: '0813', status: 'Aktif' })], [true, true]);
    // 6. tanda st2 dari Apps Script diperiksa sama oleh stafDariToken_; keluar = dicabut
    const t2 = login('Bendahara Baru', rb.kode).token;
    g.waStafKeluar(t2);
    sama(g.iksTandaSt2_(t2), '');
  } finally {
    sv.forEach((k2) => { g[k2] = simpan[k2]; }); Utilities.newBlob = uBlob; ulang(); props.deleteProperty('IN2_MODE2');
  }
});

tes('Rancangan 02d: Peran, Izin Peran, Tugas Tambahan (kunci turunan, ganti nama = hapus + simpan, simpan utuh, cache izin)', () => {
  const g = konteks, sv = ['bljRpc_', 'bljKunci_', 'pmlCatatGalat_', 'simSs_', 'absId_', 'absBaca_', 'absLupakan_', 'absBaris_', 'absCol_', 'simTab_', 'absHariIni_',
    'getSheet', 'getSheetData', 'getSheetMentah_', 'SpreadsheetApp', 'catat_', 'wajibAdmin_', 'perfHapusCache_', 'SHEET_MEMO_', 'absSs_', 'absTab_'], simpan = {};
  sv.forEach((k) => { simpan[k] = g[k]; });
  [['ApiFlutter.gs', ['absBaca_', 'absLupakan_', 'absBaris_', 'absCol_', 'absTab_']], ['SumberData.gs', ['simTab_']]].forEach(([f, fns]) => {
    const src = fs.readFileSync(path.join(dir, f), 'utf8');
    fns.forEach((fn) => {
      const i = src.indexOf('function ' + fn + '('), satuBaris = src.indexOf('\n', i);
      vm.runInContext(src.slice(i, src.slice(i, satuBaris).trim().endsWith('}') ? satuBaris : src.indexOf('\n}', i) + 2), konteks);
    });
  });
  vm.runInContext(fs.readFileSync(path.join(dir, 'SheetUtils.gs'), 'utf8'), konteks);
  const lembar = {};
  const buatLembar = (nama, v) => {
    const sh = { v: v, getName: () => nama, getLastRow: () => sh.v.length, getLastColumn: () => sh.v.reduce((m, r) => Math.max(m, r.length), 0),
      getMaxRows: () => 1000, getDataRange: () => sh.getRange(1, 1, Math.max(1, sh.v.length), Math.max(1, sh.getLastColumn())), setFrozenRows: () => sh,
      deleteRow: (n) => { sh.v.splice(n - 1, 1); return sh; }, appendRow: (row) => { sh.v.push(row.slice()); return sh; },
      getRange: (r, c, nr, nc) => { nr = nr || 1; nc = nc || 1; const rg = {
        getValues: () => Array.from({ length: nr }, (_, i) => Array.from({ length: nc }, (_, j) => ((sh.v[r - 1 + i] || [])[c - 1 + j] ?? ''))),
        setValues: (vals) => { vals.forEach((row, i) => { while (sh.v.length < r + i) sh.v.push([]); row.forEach((x, j) => { sh.v[r - 1 + i][c - 1 + j] = x; }); }); return rg; },
        setValue: (x) => rg.setValues([[x]]),
        clearContent: () => { for (let i = 0; i < nr; i++) for (let j = 0; j < nc; j++) if (sh.v[r - 1 + i]) sh.v[r - 1 + i][c - 1 + j] = ''; while (sh.v.length && sh.v[sh.v.length - 1].every((x) => x === '')) sh.v.pop(); return rg; },
        setNumberFormat: () => rg, setFontWeight: () => rg, setDataValidation: () => rg }; return rg; } };
    lembar[nama] = sh; return sh;
  };
  ['program', 'tutor', 'mapel', 'rombel', 'enroll', 'unit', 'ruang', 'pengaturan', 'kat', 'tag', 'ker', 'tf', 'trx'].forEach((j) => buatLembar(g.simNamaTab_(g.IN2.TABEL[j].tab), [g.in2Hdr_(j)]));
  buatLembar('Pengguna', [g.PERAN.HEADERS_PENGGUNA.slice(),
    ['USR-A', 'Admin Satu', 'Admin', '', '', 'Aktif', '2025-01-01'],
    ['USR-K', 'Koor Unit', 'Koordinator Unit', '', '', 'Aktif', '2025-01-02'],
    ['USR-W', 'Wali Satu', 'Wali Kelas', '', '', 'Aktif', '2025-01-03']]);
  buatLembar('Peran', [g.IZN.HDR_PERAN.slice(), ['Wali Kelas', 'Tutor', 'Wali rombel', 'Aktif', 'Admin', '2026-11-01 10:00', '']]);
  buatLembar('Izin Peran', [g.IZN.HDR_IZIN.slice(), ['Tutor', 'otoNilai', 'ubah', 'W', '2026-11-13 17:28:39'], ['Tutor', 'rpp', 'lihat', 'W', '2026-11-13 17:28:39'],
    ['Wali Kelas', 'rpp', 'lihat', 'W', '2026-11-14 4:01:14']]);
  buatLembar('TUGAS TAMBAHAN', [g.TG.HDR.slice(), ['USR-K', 'Koor Unit', 'Tutor', true, 'Admin', '2026-11-20 08:00']]);
  const ss = { getSheetByName: (n) => lembar[n] || null, insertSheet: (n) => buatLembar(n, []) };
  g.simSs_ = () => ss; g.absSs_ = () => ss;
  g.SpreadsheetApp = { getActiveSpreadsheet: () => ss, flush() {}, newDataValidation: () => { throw new Error('tidak di tes'); } };
  g.SHEET_MEMO_ = null;
  let db = {}, utama = ['program', 'tutor', 'mapel', 'rombel', 'enroll', 'unit', 'ruang', 'pengaturan'], kiriman = null, gagalkan = '';
  const panggil = [];
  g.bljKunci_ = () => 'k'; g.absId_ = () => 'abcd1234'; g.absHariIni_ = () => '2026-12-18'; g.pmlCatatGalat_ = () => {};
  g.catat_ = () => {}; g.perfHapusCache_ = () => {};
  g.wajibAdmin_ = () => ({ id: 'USR-A', nama: 'Admin Satu', peran: 'Admin' });
  const terap = (op) => {
    const arr = db[op.tabel] = db[op.tabel] || [], i = arr.findIndex((x) => x.id === op.id);
    if (op.aksi === 'hapus') { if (i >= 0) arr.splice(i, 1); return { ok: true, id: op.id }; }
    const baru = Object.assign(i >= 0 ? {} : { aktif: true, status: 'Aktif' }, i >= 0 ? arr[i] : {}, op.isi, { id: op.id });
    if (op.tabel === 'izin' && (baru.tingkat === gagalkan || baru.id !== (baru.peran + '|' + baru.fitur).toLowerCase())) return { ok: false, id: op.id, galat: 'tolak' };
    if (op.tabel === 'peran' && baru.id !== baru.nama.toLowerCase()) return { ok: false, id: op.id, galat: 'kunci' };
    if (i >= 0) arr[i] = baru; else arr.push(baru);
    return { ok: true, id: op.id };
  };
  g.bljRpc_ = (fn, isi) => {
    if (fn === 'induk2_mode') return { kode: 200, data: { sumber: 'supabase', utama: utama.slice() } };
    if (fn === 'induk2_bayangan_set') { kiriman = JSON.parse(JSON.stringify(isi.p_data)); Object.keys(kiriman).forEach((n) => { db[n] = kiriman[n]; }); return { kode: 200, data: { jumlah: {}, galat: [], dilewati: [] } }; }
    if (fn === 'induk2_semua') return { kode: 200, data: Object.assign(Object.fromEntries(utama.map((j) => [j, []])), { sumber: 'supabase', utama: utama, program: [], tutor: [], mapel: [], rombel: [], enroll: [], unit: [], ruang: [], pengaturan: [] }, JSON.parse(JSON.stringify(db))) };
    if (fn === 'induk2_paritas_catat') return { kode: 200, data: 1 };
    if (fn === 'induk2_tulis' || fn === 'induk2_tulis_utuh') {
      panggil.push({ fn, ops: JSON.parse(JSON.stringify(isi.p_item)) });
      const cadangan = JSON.parse(JSON.stringify(db)), hasil = isi.p_item.map(terap);
      if (fn === 'induk2_tulis_utuh' && hasil.some((h) => !h.ok)) { db = cadangan; return { kode: 400, data: { message: 'Tidak ada yang disimpan: tolak' } }; }
      return { kode: 200, data: hasil };
    }
    return { kode: 0 };
  };
  const ulang = () => { g.IN2_MEMO_.mode = null; g.IN2_MEMO_.data = null; g.IN2_MEMO_.tunda = null; g.ABS_MEMO_.tab = {}; g.ABS_MEMO_.ss = null; cache.remove('in2_mode2'); g.izHapusCache_(); g.TG_MEMO_ = null; cache.remove('tg_peta'); };
  try {
    ulang();
    // 1. bayangan: kunci turunan dihitung (huruf kecil untuk peran/izin), tanpa kolom ID di Sheet
    g.in2Kirim_(true);
    sama([kiriman.peran.map((x) => [x.id, x.dasar]), kiriman.izin.map((x) => x.id), kiriman.tugas.map((x) => [x.id, x.aktif])],
      [[['wali kelas', 'Tutor']], ['tutor|otonilai', 'tutor|rpp', 'wali kelas|rpp'], [['USR-K|Tutor', true]]]);
    const p = g.in2Paritas_();
    sama([p.selisih, p.cocok], [0, 8]);
    // 2. sakelar hidup: pembaca lama (izData_, tgPeta_, getSheet Pengguna) membaca tabel maya
    utama = g.IN2.URUT.slice(); ulang();
    const d = g.izData_();
    sama([d.peran['wali kelas'].dasar, d.izin.Tutor, g.tgPeta_()], ['Tutor', { otoNilai: 'ubah', rpp: 'lihat' }, { 'USR-K': true }]);
    // 3. ganti nama peran + izin: SATU kiriman utuh (hapus lama + simpan baru, Pengguna ikut)
    panggil.length = 0;
    g.waAdminPeranSimpan('t', { namaLama: 'Wali Kelas', nama: 'Wali Rombel', dasar: 'Tutor', deskripsi: 'Wali', status: 'Aktif', izin: { rpp: 'tidak', kinerja: 'lihat' } });
    sama([panggil.length, panggil[0].fn], [1, 'induk2_tulis_utuh']);
    const ops = panggil[0].ops.map((o) => o.tabel + ':' + o.aksi + ':' + o.id);
    sama([ops.includes('peran:hapus:wali kelas'), ops.includes('peran:simpan:wali rombel'), ops.includes('izin:hapus:wali kelas|rpp'), ops.includes('pengguna:simpan:USR-W')], [true, true, true, true]);
    sama([db.peran.map((x) => x.nama), db.izin.filter((x) => x.peran === 'Wali Rombel').map((x) => x.id + '=' + x.tingkat).sort(),
      db.izin.some((x) => x.peran === 'Wali Kelas'), db.pengguna.find((x) => x.id === 'USR-W').peran],
      [['Wali Rombel'], ['wali rombel|kinerja=lihat', 'wali rombel|rpp=tidak'], false, 'Wali Rombel']);
    ulang();
    sama([g.izData_().peran['wali rombel'].deskripsi, g.izPeranKustom_('Wali Rombel').dasar], ['Wali', 'Tutor']);
    // 4. satu operasi ditolak -> tidak ada yang tersimpan, galat sampai ke Admin
    const sebelum = JSON.stringify(db); gagalkan = 'lihat'; ulang();
    let pesan = '';
    try { g.waAdminPeranSimpan('t', { namaLama: 'Wali Rombel', nama: 'Wali Rombel', dasar: 'Tutor', deskripsi: 'Baru', status: 'Aktif', izin: { rpp: 'lihat', kinerja: 'tidak' } }); } catch (e) { pesan = e.message; }
    sama([/Tidak ada yang disimpan/.test(pesan), JSON.stringify(db) === sebelum, g.IN2_MEMO_.tunda], [true, true, null]);
    gagalkan = ''; ulang();
    // 5. hapus peran (tidak dipakai lagi setelah USR-W dipindah)
    g.getSheet('Pengguna').getRange(4, 3).setValue('Tutor');
    panggil.length = 0; ulang();
    g.waAdminPeranHapus('t', 'Wali Rombel');
    sama([panggil.length, panggil[0].fn, db.peran.length, db.izin.map((x) => x.id)], [1, 'induk2_tulis_utuh', 0, ['tutor|otonilai', 'tutor|rpp']]);
    // 6. tugas tambahan dicabut: satu baris, kunci tetap
    ulang();
    g.waAdminTugasTambahan('t', 'USR-K', false);
    ulang();
    sama([db.tugas.map((x) => [x.id, x.aktif]), g.tgPeta_()], [[['USR-K|Tutor', false]], {}]);
    // 7. salinan Supabase -> Sheet: tab tanpa kolom ID tetap sama bentuknya
    g.in2Salin_(true);
    sama([lembar['Izin Peran'].v[0], lembar['Izin Peran'].v.length, lembar.Peran.v.length, lembar['TUGAS TAMBAHAN'].v[1].slice(0, 4)],
      [['PERAN', 'FITUR', 'TINGKAT', 'DIUBAH OLEH', 'DIUBAH PADA'], 3, 1, ['USR-K', 'Koor Unit', 'Tutor', false]]);
  } finally {
    sv.forEach((k2) => { g[k2] = simpan[k2]; }); ulang(); props.deleteProperty('IN2_MODE2');
  }
});

tes('Rancangan 03a: keuangan inti di Supabase (desimal/tanggal/waktu, kirim sekaligus per fungsi, gagal = tidak ada yang tersimpan, salinan per tab)', () => {
  const g = konteks, sv = ['bljRpc_', 'bljKunci_', 'pmlCatatGalat_', 'simSs_', 'absId_', 'absBaca_', 'absLupakan_', 'absBaris_', 'absCol_', 'simTab_', 'absHariIni_',
    'getSheet', 'getSheetData', 'getSheetMentah_', 'SpreadsheetApp', 'catat_', 'perfHapusCache_', 'SHEET_MEMO_', 'absSs_', 'absTab_'], simpan = {};
  sv.forEach((k) => { simpan[k] = g[k]; });
  [['ApiFlutter.gs', ['absBaca_', 'absLupakan_', 'absBaris_', 'absCol_', 'absTab_']], ['SumberData.gs', ['simTab_']]].forEach(([f, fns]) => {
    const src = fs.readFileSync(path.join(dir, f), 'utf8');
    fns.forEach((fn) => {
      const i = src.indexOf('function ' + fn + '('), satuBaris = src.indexOf('\n', i);
      vm.runInContext(src.slice(i, src.slice(i, satuBaris).trim().endsWith('}') ? satuBaris : src.indexOf('\n}', i) + 2), konteks);
    });
  });
  vm.runInContext(fs.readFileSync(path.join(dir, 'SheetUtils.gs'), 'utf8'), konteks);
  const lembar = {}, tulisTab = {};
  const buatLembar = (nama, v) => {
    const sh = { v: v, getName: () => nama, getLastRow: () => sh.v.length, getLastColumn: () => sh.v.reduce((m, r) => Math.max(m, r.length), 0),
      getMaxRows: () => 1000, getDataRange: () => sh.getRange(1, 1, Math.max(1, sh.v.length), Math.max(1, sh.getLastColumn())), setFrozenRows: () => sh,
      deleteRow: (n) => { sh.v.splice(n - 1, 1); return sh; }, appendRow: (row) => { sh.v.push(row.slice()); return sh; },
      getRange: (r, c, nr, nc) => { nr = nr || 1; nc = nc || 1; const rg = {
        getValues: () => Array.from({ length: nr }, (_, i) => Array.from({ length: nc }, (_, j) => ((sh.v[r - 1 + i] || [])[c - 1 + j] ?? ''))),
        setValues: (vals) => { tulisTab[nama] = (tulisTab[nama] || 0) + 1; vals.forEach((row, i) => { while (sh.v.length < r + i) sh.v.push([]); row.forEach((x, j) => { sh.v[r - 1 + i][c - 1 + j] = x; }); }); return rg; },
        setValue: (x) => rg.setValues([[x]]),
        clearContent: () => { for (let i = 0; i < nr; i++) for (let j = 0; j < nc; j++) if (sh.v[r - 1 + i]) sh.v[r - 1 + i][c - 1 + j] = ''; while (sh.v.length && sh.v[sh.v.length - 1].every((x) => x === '')) sh.v.pop(); return rg; },
        setNumberFormat: () => rg, setFontWeight: () => rg, setDataValidation: () => rg }; return rg; } };
    lembar[nama] = sh; return sh;
  };
  ['program', 'tutor', 'mapel', 'rombel', 'enroll', 'unit', 'ruang', 'pengaturan', 'peran', 'izin', 'tugas'].forEach((j) => buatLembar(g.simNamaTab_(g.IN2.TABEL[j].tab), [g.in2Hdr_(j)]));
  buatLembar('Pengguna', [g.PERAN.HEADERS_PENGGUNA.slice()]);
  const TglVm = vm.runInContext('Date', konteks), wib = (x) => new TglVm(x + '+07:00');   // Date milik konteks GAS (instanceof)
  buatLembar('KATEGORI KEUANGAN', [['KODE KATEGORI', 'NAMA KATEGORI', 'JENIS'], ['IUR', 'Iuran', 'Pemasukan'], ['ATK', 'Alat Tulis', 'Pengeluaran']]);
  buatLembar('TAGIHAN', [g.KEU.HDR_TAG.slice(), ['TAG-1', 'Iuran Des', 'IUR', 20000, 'Semua', '', wib('2026-12-05T00:00:00'), 'Baris 1\nBaris 2', '2026/2027', true, 'Bendahara', wib('2026-11-11T20:12:25')]]);
  buatLembar('KERINGANAN TAGIHAN', [g.KEU.HDR_KER.slice(), ['K-1', 'TAG-1', 'WB-1', '5000', 'Yatim', 'Bendahara', '2026-12-04 21:42:14']]);
  buatLembar('TAGIHAN TRANSFER', [g.KS.HDR_TF.slice(), ['TF-1', wib('2026-11-20T04:56:07'), 'TAG-1', 'WB-2', 'Budi', 20000, 'BRI', 'berkas', '', 'Menunggu', '', '', '', '']]);
  const hTrx = g.IN2.TABEL.trx.kol.map((k) => k[0]), trx1 = hTrx.map(() => '');
  Object.assign(trx1, { 0: 'TRX-1', 1: '2026-11-12', 2: 'Pemasukan', 3: 'IUR', 4: 'WB-3', 5: 'Bayar', 6: 'Rp 1.500.000', 10: 'Disetujui', 16: wib('2026-11-12T20:17:42'), 22: 2.5 });
  buatLembar('TRANSAKSI', [hTrx, trx1]);
  const ss = { getSheetByName: (n) => lembar[n] || null, insertSheet: (n) => buatLembar(n, []) };
  g.simSs_ = () => ss; g.absSs_ = () => ss;
  g.SpreadsheetApp = { getActiveSpreadsheet: () => ss, flush() {} };
  g.SHEET_MEMO_ = null;
  let db = {}, utama = ['program', 'tutor', 'mapel', 'rombel', 'enroll', 'unit', 'ruang', 'pengaturan', 'pengguna', 'peran', 'izin', 'tugas'], kiriman = null;
  const panggil = [], semua = [];
  g.bljKunci_ = () => 'k'; g.absId_ = () => 'abcd1234'; g.absHariIni_ = () => '2026-12-18'; g.pmlCatatGalat_ = () => {};
  g.catat_ = () => {}; g.perfHapusCache_ = () => {};
  const terap = (op) => {
    const arr = db[op.tabel] = db[op.tabel] || [], kunci = op.tabel === 'kat' ? 'kode' : 'id', i = arr.findIndex((x) => x[kunci] === op.id);
    if (op.aksi === 'hapus') { if (op.tabel === 'trx') return { ok: false, id: op.id, galat: 'Transaksi tidak bisa dihapus; batalkan saja.' }; if (i >= 0) arr.splice(i, 1); return { ok: true, id: op.id }; }
    const baru = Object.assign({}, i >= 0 ? arr[i] : {}, op.isi, { [kunci]: op.id });
    if (op.tabel === 'tf' && i >= 0 && arr[i].status !== 'Menunggu' && baru.status !== arr[i].status) return { ok: false, id: op.id, galat: 'sudah ' + arr[i].status };
    if (baru.uraian === 'GAGAL') return { ok: false, id: op.id, galat: 'tolak' };
    if (i >= 0) arr[i] = baru; else arr.push(baru);
    return { ok: true, id: op.id };
  };
  g.bljRpc_ = (fn, isi) => {
    if (fn === 'induk2_mode') return { kode: 200, data: { sumber: 'supabase', utama: utama.slice() } };
    if (fn === 'induk2_bayangan_set') { kiriman = JSON.parse(JSON.stringify(isi.p_data)); Object.keys(kiriman).forEach((n) => { db[n] = kiriman[n]; }); return { kode: 200, data: { jumlah: {}, galat: [], dilewati: [] } }; }
    if (fn === 'induk2_semua') {
      semua.push(isi.p_jenis ? isi.p_jenis.join(',') : '*');
      const d = { sumber: 'supabase', utama: utama };
      g.IN2.URUT.forEach((j) => { if (!isi.p_jenis || isi.p_jenis.includes(j)) d[j] = JSON.parse(JSON.stringify(db[j] || [])); });
      return { kode: 200, data: d };
    }
    if (fn === 'induk2_paritas_catat') return { kode: 200, data: 1 };
    if (fn === 'induk2_tulis' || fn === 'induk2_tulis_utuh') {
      panggil.push({ fn, ops: JSON.parse(JSON.stringify(isi.p_item)) });
      const cadangan = JSON.parse(JSON.stringify(db)), hasil = isi.p_item.map(terap);
      if (fn === 'induk2_tulis_utuh' && hasil.some((h) => !h.ok)) { db = cadangan; return { kode: 400, data: { message: 'Tidak ada yang disimpan: ' + hasil.filter((h) => !h.ok).map((h) => h.galat).join(' · ') } }; }
      return { kode: 200, data: hasil };
    }
    return { kode: 0 };
  };
  const ulang = () => { g.IN2_MEMO_.mode = null; g.IN2_MEMO_.data = null; g.IN2_MEMO_.tunda = null; g.IN2_MEMO_.tundaKeu = null; g.ABS_MEMO_.tab = {}; g.ABS_MEMO_.ss = null; cache.remove('in2_mode2'); };
  // satu "fungsi aplikasi": terima bukti transfer = transaksi baru + status pengajuan (seperti keuTfPutusInti_)
  const terimaTf = (idTf, idTrx, uraian) => {
    const t = g.keuTrxTab_();
    t.sh.appendRow(g.absBaris_(t, { 'ID TRANSAKSI': idTrx, 'TANGGAL': '2026-12-18', 'JENIS': 'Pemasukan', 'KATEGORI KEUANGAN': 'IUR', 'TAGIHAN': 'TAG-1', 'WARGA BELAJAR': 'WB-2',
      'URAIAN': uraian, 'JUMLAH': 20000, 'STATUS': 'Disetujui', 'DICATAT PADA': wib('2026-12-18T09:10:11') }));
    const f = g.ksTfBaca_().data.filter((x) => x.id === idTf)[0], tf = g.absBaca_(g.KS.TAB_TF, g.KS.HDR_TF);
    tf.sh.getRange(f.baris, g.absCol_(tf, 'STATUS') + 1).setValue('Diterima');
    tf.sh.getRange(f.baris, g.absCol_(tf, 'ID TRANSAKSI') + 1).setValue(idTrx);
    return g.keuSemua_().length;
  };
  try {
    ulang();
    // 1. bayangan: angka baku, tanggal & waktu sampai detik, teks berbaris dijaga
    g.in2Kirim_(true);
    sama([kiriman.trx[0].jumlah, kiriman.trx[0].tarif_ppn, kiriman.trx[0].dicatat_pada, kiriman.trx[0].dpp, kiriman.tag[0].jatuh_tempo, kiriman.tag[0].dibuat_pada,
      kiriman.tag[0].keterangan, kiriman.tag[0].aktif, kiriman.tf[0].waktu, kiriman.ker[0].jumlah, kiriman.kat.map((x) => x.kode)],
      ['1500000', '2.5', '2026-11-12 20:17:42', '', '2026-12-05', '2026-11-11 20:12:25', 'Baris 1\nBaris 2', true, '2026-11-20 04:56:07', '5000', ['IUR', 'ATK']]);
    sama([g.in2Desimal_('1.500'), g.in2Desimal_('2,5'), g.in2Desimal_(' 20000 '), g.in2Desimal_('abc'), g.in2Desimal_(0)], ['1500', '2.5', '20000', 'abc', '0']);
    const p = g.in2Paritas_();
    sama([p.selisih, p.cocok], [0, 6]);
    // 2. sakelar hidup: data induk & keuangan dimuat terpisah; pembaca lama membaca tabel maya
    utama = g.IN2.URUT.slice(); ulang(); semua.length = 0;
    g.absBaca_('ROMBEL'); g.absBaca_('ROMBEL');
    const trx = g.keuSemua_();
    sama([semua.length, semua[0].indexOf('trx') < 0, semua[1], trx.length, trx[0].jumlah, trx[0].tarifPpn, g.ksTfBaca_().data[0].waktu],
      [2, true, 'kat,tag,ker,tf,trx,hon,hbyr,slip,kw,va,gw,aqr,bs,dis', 1, 1500000, 2.5, '2026-11-20 04:56:07']);
    // 3. satu fungsi = satu kiriman utuh; yang ditulis langsung terbaca di fungsi itu (juga setelah absLupakan_)
    panggil.length = 0; ulang();
    const n = g.in2KeuAtomik_(() => { const k = terimaTf('TF-1', 'TRX-2', 'Terima transfer'); g.absLupakan_('TRANSAKSI'); g.absLupakan_(); return [k, panggil.length, g.keuSemua_().length]; });
    sama([n, panggil.length, panggil[0].fn, panggil[0].ops.map((o) => o.tabel + ':' + o.id + ':' + Object.keys(o.isi).sort().join('+'))],
      [[2, 0, 2], 1, 'induk2_tulis_utuh', ['trx:TRX-2:dicatat_pada+jenis+jumlah+kategori+status+tagihan+tanggal+uraian+wb', 'tf:TF-1:id_transaksi+status']]);
    sama([db.trx.find((x) => x.id === 'TRX-2').dicatat_pada, db.tf[0].status, db.tf[0].id_transaksi], ['2026-12-18 09:10:11', 'Diterima', 'TRX-2']);
    // 4. diterima dua kali (petugas lain, data lama) -> ditolak Supabase, transaksi kedua TIDAK tersimpan
    db.tf[0].status = 'Diterima'; ulang();
    const kotorTf = g.absBaca_('TAGIHAN TRANSFER'); kotorTf.v[1][g.absCol_(kotorTf, 'STATUS')] = 'Menunggu';   // seolah dibaca sebelum petugas pertama
    let pesan = '';
    try { g.in2KeuAtomik_(() => { const t = g.keuTrxTab_(); t.sh.appendRow(g.absBaris_(t, { 'ID TRANSAKSI': 'TRX-3', 'JUMLAH': 20000 })); kotorTf.sh.getRange(2, g.absCol_(kotorTf, 'STATUS') + 1).setValue('Ditolak'); }); } catch (e) { pesan = e.message; }
    sama([/Tidak ada yang disimpan: sudah Diterima/.test(pesan), db.trx.some((x) => x.id === 'TRX-3'), g.IN2_MEMO_.tundaKeu, g.keuSemua_().some((x) => x.id === 'TRX-3')], [true, false, null, false]);
    // 5. fungsi gagal di tengah -> tidak ada yang dikirim
    panggil.length = 0; ulang(); pesan = '';
    try { g.in2KeuAtomik_(() => { const t = g.keuTrxTab_(); t.sh.appendRow(g.absBaris_(t, { 'ID TRANSAKSI': 'TRX-4', 'JUMLAH': 1 })); throw new Error('saldo kurang'); }); } catch (e) { pesan = e.message; }
    sama([pesan, panggil.length, g.keuSemua_().some((x) => x.id === 'TRX-4')], ['saldo kurang', 0, false]);
    // 6. antrean K3 (sendiri): butir gagal tidak ikut terkirim; tulisan luar sebelumnya tetap terkirim
    panggil.length = 0; ulang();
    g.in2KeuAtomik_(() => {
      const t = g.keuTrxTab_(); t.sh.appendRow(g.absBaris_(t, { 'ID TRANSAKSI': 'TRX-5', 'JUMLAH': 5, 'URAIAN': 'luar' }));
      try { g.in2KeuAtomik_(() => { const t2 = g.keuTrxTab_(); t2.sh.appendRow(g.absBaris_(t2, { 'ID TRANSAKSI': 'TRX-6', 'JUMLAH': 6, 'URAIAN': 'GAGAL' })); }, true); } catch (e) {}
      g.in2KeuAtomik_(() => { const t3 = g.keuTrxTab_(); t3.sh.appendRow(g.absBaris_(t3, { 'ID TRANSAKSI': 'TRX-7', 'JUMLAH': 7, 'URAIAN': 'butir' })); }, true);
    });
    sama([panggil.map((x) => x.ops.map((o) => o.id).join(',')), db.trx.map((x) => x.id)], [['TRX-5', 'TRX-6', 'TRX-7'], ['TRX-1', 'TRX-2', 'TRX-5', 'TRX-7']]);
    // 7. transaksi tidak bisa dihapus; tagihan bisa
    ulang(); pesan = '';
    try { g.in2KeuAtomik_(() => { g.keuTrxTab_().sh.deleteRow(2); }); } catch (e) { pesan = e.message; }
    sama([/tidak bisa dihapus/.test(pesan), db.trx.length], [true, 4]);
    // 8. di luar fungsi aplikasi (pemicu/editor): langsung terkirim seperti biasa
    panggil.length = 0; ulang();
    g.absBaca_('KATEGORI KEUANGAN').sh.appendRow(['DON', 'Donasi', 'Pemasukan']);
    sama([panggil.length, panggil[0].fn, db.kat.map((x) => x.kode)], [1, 'induk2_tulis', ['IUR', 'ATK', 'DON']]);
    // 9. salinan ke Sheet: angka sebagai Number; hanya tab yang berubah ditulis ulang
    const h1 = g.in2Salin_(true);
    sama([lembar.TRANSAKSI.v.length, lembar.TRANSAKSI.v[1][6], lembar.TRANSAKSI.v[1][22], lembar.TRANSAKSI.v[1][16], Object.keys(h1.jumlah).includes('trx')], [5, 1500000, 2.5, '2026-11-12 20:17:42', true]);
    sama(g.in2Salin_(false), 'sama');
    Object.keys(tulisTab).forEach((k) => { delete tulisTab[k]; });
    db.kat.push({ kode: 'ZZ', nama: 'Baru', jenis: '' }); cache.put('in2_kotor', '1');
    const h2 = g.in2Salin_(false);
    sama([Object.keys(h2.jumlah), h2.editLangsung, Object.keys(tulisTab)], [['kat'], 0, ['KATEGORI KEUANGAN']]);
  } finally {
    sv.forEach((k2) => { g[k2] = simpan[k2]; }); ulang(); props.deleteProperty('IN2_MODE2'); props.deleteProperty('IN2_SALIN_SB'); props.deleteProperty('IN2_SALIN_SHEET');
  }
});


tes('Rancangan 03b: keuangan lanjutan (kunci turunan biaya standar, gateway & dispensasi lewat lembar tiruan, nomor kwitansi dari keu_nomor, kunci = baca segar + simpan sekaligus)', () => {
  const g = konteks, sv = ['bljRpc_', 'bljKunci_', 'pmlCatatGalat_', 'simSs_', 'absId_', 'absBaca_', 'absLupakan_', 'absBaris_', 'absCol_', 'simTab_', 'absHariIni_', 'absWaktu_',
    'SpreadsheetApp', 'catat_', 'perfHapusCache_', 'SHEET_MEMO_', 'absSs_', 'absTab_', 'gwCatatTagihan_', 'gwCfgOrder_', 'gwNamaOrder_', 'gwNamaKanal_', 'gwBiaya_',
    'rfWaktu_', 'honRp_', 'LockService', 'kwPenerbitBaru_', 'sswBacaMenu_'], simpan = {};
  sv.forEach((k) => { simpan[k] = g[k]; });
  [['ApiFlutter.gs', ['absBaca_', 'absLupakan_', 'absBaris_', 'absCol_', 'absTab_']], ['SumberData.gs', ['simTab_']]].forEach(([f, fns]) => {
    const src = fs.readFileSync(path.join(dir, f), 'utf8');
    fns.forEach((fn) => {
      const i = src.indexOf('function ' + fn + '('), satuBaris = src.indexOf('\n', i);
      vm.runInContext(src.slice(i, src.slice(i, satuBaris).trim().endsWith('}') ? satuBaris : src.indexOf('\n}', i) + 2), konteks);
    });
  });
  const lembar = {};
  const buatLembar = (nama, v) => {
    const sh = { v: v, getName: () => nama, getLastRow: () => sh.v.length, getLastColumn: () => sh.v.reduce((m, r) => Math.max(m, r.length), 0),
      getMaxRows: () => 1000, getDataRange: () => sh.getRange(1, 1, Math.max(1, sh.v.length), Math.max(1, sh.getLastColumn())), setFrozenRows: () => sh,
      appendRow: (row) => { sh.v.push(row.slice()); return sh; },
      getRange: (r, c, nr, nc) => { nr = nr || 1; nc = nc || 1; const rg = {
        getValues: () => Array.from({ length: nr }, (_, i) => Array.from({ length: nc }, (_, j) => ((sh.v[r - 1 + i] || [])[c - 1 + j] ?? ''))),
        setValues: (vals) => { vals.forEach((row, i) => { while (sh.v.length < r + i) sh.v.push([]); row.forEach((x, j) => { sh.v[r - 1 + i][c - 1 + j] = x; }); }); return rg; },
        setValue: (x) => rg.setValues([[x]]),
        clearContent: () => { for (let i = 0; i < nr; i++) for (let j = 0; j < nc; j++) if (sh.v[r - 1 + i]) sh.v[r - 1 + i][c - 1 + j] = ''; while (sh.v.length && sh.v[sh.v.length - 1].every((x) => x === '')) sh.v.pop(); return rg; },
        setNumberFormat: () => rg, setFontWeight: () => rg, setDataValidation: () => rg }; return rg; } };
    lembar[nama] = sh; return sh;
  };
  g.IN2.URUT.filter((j) => j !== 'pengguna' && j !== 'slip').forEach((j) => buatLembar(g.simNamaTab_(g.IN2.TABEL[j].tab), [g.in2Hdr_(j)]));   // SLIP HONOR belum ada
  buatLembar('Pengguna', [g.PERAN.HEADERS_PENGGUNA.slice()]);
  lembar['BIAYA STANDAR'].v.push(['', 'LAMA', 'WB-1', '', '', '2026-12-04 21:45:39', ''], ['', 'DAF', 'WB-2', '', '', '2026-12-08 06:31:06', 'sudah ada'],
    ['', 'DIK', 'WB-2', '', '', '2026-12-08 06:31:06', 'sudah ada'], ['M1|WB-1', 'UJIAN', 'WB-1', 'TAG-U', 50000, '2026-12-09 10:00:00', ''], ['', 'LAMA', 'WB-1', '', '', '', 'ganda']);
  lembar.KWITANSI.v.push(['KW-M/2026/0002', 'TRX-1', 'KODE1', 'Pemasukan', '20000', '2026-11-12 21:34:29', 'Eva', 'Administrasi', '2026-11-13 6:23:12', '2', 'Eva', 'Administrasi']);
  lembar['GATEWAY ORDER'].v.push(g.GW.HDR.map((h) => ({ INVOICE: 'INV-1', WAKTU: '2026-12-18 09:00', JENIS: 'Tagihan', REF: 'TAG-1', 'ID WB': 'WB-1', NAMA: 'Ani', JUMLAH: '24000',
    STATUS: 'Menunggu', POKOK: '20000', 'BIAYA ADMIN': '4000', KADALUARSA: '2026-12-19 09:00' })[h] || ''));
  lembar['AKTIVASI QR'].v.push(['WB-9', 'Budi', true, 'Tunai', 'TRX-9', 'Admin', '2026-11-12 20:17:43']);
  lembar['REKAP HONOR'].v.push(['beb6bd19', '2026-11', 'TT-1', '3', 'Bulanan Rp250.000, potong Rp63.000 x 1', '187000', 'Draft', 'catatan', 'Bayu', '2026-11-27 14:30:33']);
  const ss = { getSheetByName: (n) => lembar[n] || null, insertSheet: (n) => buatLembar(n, []),
    createTextFinder: () => ({ matchCase() { return this; }, findAll: () => [] }) };
  g.simSs_ = () => ss; g.absSs_ = () => ss;
  g.SpreadsheetApp = { getActiveSpreadsheet: () => ss, flush() {} };
  g.SHEET_MEMO_ = null;
  let db = {}, nomor = {}, utama = [], kiriman = null, sebelumTulis = null;
  const panggil = [], semua = [], jejak = [];
  g.bljKunci_ = () => 'k'; g.absId_ = () => 'abcd1234'; g.absHariIni_ = () => '2026-12-18'; g.absWaktu_ = () => '2026-12-18 10:11:12'; g.pmlCatatGalat_ = () => {};
  g.catat_ = () => {}; g.perfHapusCache_ = () => {}; g.rfWaktu_ = () => '2026-12-18 10:11'; g.honRp_ = (x) => 'Rp' + x;
  g.LockService = { getScriptLock: () => ({ waitLock: () => jejak.push('kunci'), releaseLock: () => jejak.push('lepas') }) };
  const terap = (op) => {
    const arr = db[op.tabel] = db[op.tabel] || [], kunci = g.in2Kunci_(op.tabel), i = arr.findIndex((x) => x[kunci] === op.id);
    if (op.aksi === 'hapus') { if (i >= 0) arr.splice(i, 1); return { ok: true, id: op.id }; }
    const lama = i >= 0 ? arr[i] : null, baru = Object.assign({}, lama || {}, op.isi, { [kunci]: op.id });
    if (op.tabel === 'kw' && lama && lama.id_transaksi && baru.id_transaksi !== lama.id_transaksi) return { ok: false, id: op.id, galat: 'Kwitansi nomor ' + op.id + ' sudah dipakai. Cetak lagi untuk mendapat nomor baru.' };
    if (op.tabel === 'gw' && lama && lama.status === 'Lunas' && (baru.status !== 'Lunas' || baru.id_transaksi !== lama.id_transaksi)) return { ok: false, id: op.id, galat: 'Pesanan ' + op.id + ' sudah lunas.' };
    if (lama) arr[i] = baru; else arr.push(baru);
    const m = op.tabel === 'kw' && /^(.+)\/(\d+)$/.exec(op.id);
    if (m) nomor[m[1]] = Math.max(nomor[m[1]] || 0, Number(m[2]));
    return { ok: true, id: op.id };
  };
  g.bljRpc_ = (fn, isi) => {
    if (fn === 'induk2_mode') return { kode: 200, data: { sumber: 'supabase', utama: utama.slice() } };
    if (fn === 'induk2_bayangan_set') { kiriman = JSON.parse(JSON.stringify(isi.p_data)); Object.keys(kiriman).forEach((n) => { db[n] = kiriman[n]; }); return { kode: 200, data: { jumlah: {}, galat: [], dilewati: [] } }; }
    if (fn === 'induk2_semua') {
      semua.push(isi.p_jenis ? isi.p_jenis.join(',') : '*');
      const d = { sumber: 'supabase', utama: utama };
      g.IN2.URUT.forEach((j) => { if (!isi.p_jenis || isi.p_jenis.includes(j)) d[j] = JSON.parse(JSON.stringify(db[j] || [])); });
      if (!isi.p_jenis || isi.p_jenis.includes('kw')) d._nomor = Object.assign({}, nomor);
      return { kode: 200, data: d };
    }
    if (fn === 'induk2_paritas_catat') return { kode: 200, data: 1 };
    if (fn === 'induk2_tulis' || fn === 'induk2_tulis_utuh') {
      panggil.push({ fn, ops: JSON.parse(JSON.stringify(isi.p_item)) }); jejak.push(fn);
      if (sebelumTulis) { const f = sebelumTulis; sebelumTulis = null; f(); }
      const cadangan = JSON.parse(JSON.stringify(db)), cadNo = Object.assign({}, nomor), hasil = isi.p_item.map(terap);
      if (fn === 'induk2_tulis_utuh' && hasil.some((h) => !h.ok)) { db = cadangan; nomor = cadNo; return { kode: 400, data: { message: 'Tidak ada yang disimpan: ' + hasil.filter((h) => !h.ok).map((h) => h.galat).join(' · ') } }; }
      return { kode: 200, data: hasil };
    }
    return { kode: 0 };
  };
  const ulang = () => { g.IN2_MEMO_.mode = null; g.IN2_MEMO_.data = null; g.IN2_MEMO_.tunda = null; g.IN2_MEMO_.tundaKeu = null; g.IN2_MEMO_.nomor = null; g.ABS_MEMO_.tab = {}; g.ABS_MEMO_.ss = null; cache.remove('in2_mode2'); };
  try {
    ulang();
    // 1. bayangan: kunci turunan BIAYA STANDAR (KUNCI kosong -> JENIS|ID WB), baris ganda dilewati; SLIP HONOR belum ada = kosong
    g.in2Kirim_(true);
    sama([kiriman.bs.map((x) => x.id), kiriman.bs[3].jumlah, kiriman.slip, kiriman.kw[0].nomor, kiriman.kw[0].jumlah_cetak, kiriman.aqr[0].qr_aktif, kiriman.hon[0].total, kiriman.gw[0].biaya_admin],
      [['LAMA|WB-1', 'DAF|WB-2', 'DIK|WB-2', 'UJIAN|M1|WB-1'], '50000', [], 'KW-M/2026/0002', '2', true, '187000', '4000']);
    sama(g.in2Paritas_().selisih, 0);
    nomor = { 'KW-M/2026': 9 };   // kwitansi lama (0003-0009) sudah terarsip: hanya ada di keu_nomor
    // 2. sakelar hidup: gwTab_ & muTab_ = lembar tiruan; pembaca lama tidak berubah
    utama = g.IN2.URUT.slice(); ulang();
    sama([g.gwCari_('INV-1').STATUS, g.gwBaca_().length, g.bsCatatan_().lama['WB-1'], g.bsCatatan_().ujian['M1|WB-1'].idTagihan], ['Menunggu', 1, true, 'TAG-U']);
    // 3. dispensasi bayar ujian lewat muTab_ -> induk2_tulis (di luar fungsi aplikasi: langsung)
    panggil.length = 0;
    const shD = g.muTab_(g.SB.TAB_DIS, g.SB.HDR_DIS);
    shD.getRange(shD.getLastRow() + 1, 1, 1, g.SB.HDR_DIS.length).setNumberFormat('@').setValues([['DSB-1', 'M1', 'WB-1', 'Ani', 'izin KS', 'KS', '2026-12-18 10:00:00', 'TRUE']]);
    sama([panggil.length, db.dis[0].aktif, g.muBacaLangsung_(g.SB.TAB_DIS, g.SB.HDR_DIS)[0].AKTIF.toUpperCase()], [1, true, 'TRUE']);
    // 4. kwitansi baru: nomor melanjutkan keu_nomor (0010), bukan isi tab (0002); tersimpan sebelum kunci dilepas
    ulang(); jejak.length = 0;
    g.kwPenerbitBaru_ = () => ({ nama: 'Eva', jabatan: 'Administrasi' });
    const kw = g.in2KeuAtomik_(() => g.kwTerbitkanInti_([{ id: 'TRX-2', jenis: 'Pemasukan', jumlah: 20000 }], { nama: 'Eva', jabatan: 'Administrasi' }, null));
    sama([kw[0].nomor, db.kw.map((x) => x.nomor), jejak], ['KW-M/2026/0010', ['KW-M/2026/0002', 'KW-M/2026/0010'], ['kunci', 'induk2_tulis_utuh', 'lepas']]);
    // 5. dua petugas: tabel maya lama (sebelum kunci) tidak dipakai di dalam kunci -> nomor berikutnya 0011, bukan 0010 lagi
    ulang(); g.absBaca_('KWITANSI');   // dimuat sebelum petugas lain mencetak
    db.kw.push({ nomor: 'KW-M/2026/0011', id_transaksi: 'TRX-3', kode: 'K3' }); nomor['KW-M/2026'] = 11;
    const kw2 = g.in2KeuAtomik_(() => g.kwTerbitkanInti_([{ id: 'TRX-4', jenis: 'Pemasukan', jumlah: 5000 }], null, null));
    sama(kw2[0].nomor, 'KW-M/2026/0012');
    // 6. petugas lain menyimpan nomor yang sama tepat sebelum kiriman ini -> ditolak Supabase, tidak ada yang tersimpan
    let pesan = '';
    ulang();
    sebelumTulis = () => { db.kw.push({ nomor: 'KW-M/2026/0013', id_transaksi: 'TRX-Y', kode: 'KY' }); };
    try { g.in2KeuAtomik_(() => g.kwTerbitkanInti_([{ id: 'TRX-6', jenis: 'Pemasukan', jumlah: 1 }], null, null)); } catch (e) { pesan = e.message; }
    sama([/sudah dipakai/.test(pesan), db.kw.some((x) => x.id_transaksi === 'TRX-6'), g.IN2_MEMO_.tundaKeu, g.IN2_KUNCI_.length], [true, false, null, 0]);
    ulang();
    sama(g.in2KeuAtomik_(() => g.kwTerbitkanInti_([{ id: 'TRX-6', jenis: 'Pemasukan', jumlah: 1 }], null, null))[0].nomor, 'KW-M/2026/0014');   // cetak lagi
    // 7. pembayaran online lunas: pesanan Lunas + transaksi + QR = SATU kiriman di dalam kunci
    ulang(); panggil.length = 0; jejak.length = 0;
    g.gwCfgOrder_ = () => ({}); g.gwNamaOrder_ = () => 'DOKU'; g.gwNamaKanal_ = () => 'QRIS'; g.gwBiaya_ = () => ({ biaya: 0 });
    g.gwCatatTagihan_ = (x, bayar) => {
      const t = g.keuTrxTab_(); t.sh.appendRow(g.absBaris_(t, { 'ID TRANSAKSI': 'TRX-GW', 'JENIS': 'Pemasukan', 'JUMLAH': bayar, 'URAIAN': 'invoice ' + x.INVOICE, 'STATUS': 'Disetujui' }));
      g.aqrTulis_({ id: 'WB-1', nama: 'Ani' }, { 'QR AKTIF': true, 'CARA': 'Online', 'ID TRANSAKSI': 'TRX-GW' });
      return 'TRX-GW';
    };
    const r1 = g.in2KeuAtomik_(() => g.gwSelesai_({ INVOICE: 'INV-1' }, 24000, 'QRIS'));
    sama([r1.status, panggil.length, panggil[0].fn, panggil[0].ops.map((o) => o.tabel).sort(), db.gw[0].status, jejak], ['Lunas', 1, 'induk2_tulis_utuh', ['aqr', 'gw', 'trx'], 'Lunas', ['kunci', 'induk2_tulis_utuh', 'lepas']]);
    // 8. notifikasi kedua (data lama sebelum kunci): di dalam kunci terbaca Lunas -> tidak dicatat ulang
    ulang(); panggil.length = 0;
    const kotor = g.absBaca_('GATEWAY ORDER'); kotor.v[1][g.GW.HDR.indexOf('STATUS')] = 'Menunggu';
    const r2 = g.in2KeuAtomik_(() => g.gwSelesai_({ INVOICE: 'INV-1' }, 24000, 'QRIS'));
    sama([r2.status, r2.idTransaksi, panggil.length, db.trx.filter((x) => x.id === 'TRX-GW').length], ['Lunas', 'TRX-GW', 0, 1]);
    // 9. bagian berkunci (pemicu, di luar fungsi aplikasi): satu kiriman saat kunci dilepas; galat -> tidak ada yang tersimpan
    ulang(); panggil.length = 0; jejak.length = 0;
    const kunciUji = (gagal) => {
      const kunci = g.LockService.getScriptLock(); kunci.waitLock(1000);
      try {
        g.in2KunciMulai_();
        g.bsCatat_([{ jenis: 'LAMA', idWb: 'WB-7' }, { jenis: 'UJIAN', kunci: 'M2|WB-7', idWb: 'WB-7', idTagihan: 'TAG-V' }]);
        if (gagal) throw new Error('gagal');
      } catch (eKunci) { g.in2KunciGagal_(); throw eKunci; } finally { try { g.in2KunciSelesai_(); } finally { kunci.releaseLock(); } }
    };
    kunciUji(false);
    sama([jejak, panggil[0].ops.map((o) => o.id), g.IN2_MEMO_.tundaKeu, g.IN2_KUNCI_.length], [['kunci', 'induk2_tulis_utuh', 'lepas'], ['LAMA|WB-7', 'UJIAN|M2|WB-7'], null, 0]);
    db.bs = db.bs.filter((x) => !/WB-7/.test(x.id)); ulang(); panggil.length = 0;
    try { kunciUji(true); } catch (e) { pesan = e.message; }
    sama([pesan, panggil.length, db.bs.some((x) => /WB-7/.test(x.id)), g.IN2_KUNCI_.length, g.IN2_MEMO_.tundaKeu], ['gagal', 0, false, 0, null]);
    // 11. gabung Data Induk ganda: ID lama di tabel keuangan Supabase diganti lewat lembar tiruan (bukan sel salinan Sheet), sekaligus
    db.trx.push({ id: 'TRX-W', wb: 'WB-OLD', jumlah: '1', status: 'Disetujui' });
    db.aqr.push({ id_wb: 'WB-OLD', nama: 'Lama', qr_aktif: true, cara: 'Tunai' });
    db.bs.push({ id: 'LAMA|WB-OLD', jenis: 'LAMA', id_wb: 'WB-OLD', kunci: '' });
    db.tag.push({ id: 'TAG-S', sasaran: 'Siswa', nilai_sasaran: 'WB-OLD, WB-1' });
    const H = ['ID WB', 'NISN', 'NIK', 'NAMA WB', 'TANGGAL LAHIR', 'ROMBEL', 'NO HP', 'STATUS', 'EMAIL', 'KETERANGAN'];
    const induk = buatLembar('WARGA BELAJAR', [H, ['WB-NEW', '', '1', 'Ani', '', 'R1', '', 'Aktif', '', ''], ['WB-OLD', '', '1', 'ANI', '', 'R1', '08', 'Aktif', '', '']]);
    induk.getParent = () => ss; induk.deleteRow = (n) => { induk.v.splice(n - 1, 1); return induk; };
    g.sswBacaMenu_ = () => ({ sh: induk, head: H, K: { id: 0, nisn: 1, nik: 2, nama: 3, tgl: 4, rombel: 5, hp: 6, status: 7, email: 8 }, rombel: {},
      wb: induk.v.slice(1).map((r, i) => ({ baris: i + 2, id: r[0], nik: r[2], nama: r[3], status: r[7] })) });
    ulang(); panggil.length = 0;
    const hg = g.in2KeuAtomik_(() => g.gdiGabung_('WB-NEW', ['WB-NEW', 'WB-OLD'], {}, 'Admin'));
    sama([db.trx.find((x) => x.id === 'TRX-W').wb, db.aqr.map((x) => x.id_wb).sort(), db.aqr.find((x) => x.id_wb === 'WB-NEW').qr_aktif, db.bs.some((x) => x.id === 'LAMA|WB-NEW'),
      db.bs.some((x) => /WB-OLD/.test(x.id)), db.tag.find((x) => x.id === 'TAG-S').nilai_sasaran, panggil.length, panggil[0].fn, hg.pindah.TRANSAKSI],
      ['WB-NEW', ['WB-1', 'WB-9', 'WB-NEW'], true, true, false, 'WB-NEW, WB-1', 1, 'induk2_tulis_utuh', 1]);
    // 10. salinan ke Sheet: tab SLIP HONOR dibuat; biaya standar tanpa kolom ID
    db.slip = [{ nomor: 'SH/2026/0001', id_rekap: 'beb6bd19', kode: 'S1', bersih: 187000 }];
    const h = g.in2Salin_(true);
    sama([!!lembar['SLIP HONOR'], lembar['SLIP HONOR'].v[1][0], lembar['SLIP HONOR'].v[1][5], lembar['BIAYA STANDAR'].v[0].length, h.editLangsung], [true, 'SH/2026/0001', 187000, 7, 0]);
  } finally {
    sv.forEach((k2) => { g[k2] = simpan[k2]; }); ulang(); props.deleteProperty('IN2_MODE2'); props.deleteProperty('IN2_SALIN_SB'); props.deleteProperty('IN2_SALIN_SHEET');
  }
});

tes('Rancangan 03c: cermin K1 pensiun (tanpa keu_cermin_set), pengecualian tagihan dikirim bila berubah, kredit referral ditarik tiap putaran', () => {
  const g = konteks, sv = ['bljRpc_', 'pmlCatatGalat_', 'ksbAntrean_', 'aqrTagihan_', 'ksKonteks_', 'keuWbSemua_', 'ksbTampilKirim_', 'ksbKerId_', 'rfSbSinkron_', 'ksbParitas_'], simpan = {};
  sv.forEach((k) => { simpan[k] = g[k]; });
  const props = g.PropertiesService.getScriptProperties();
  try {
    const rpc = [], ref = [], kirim = [];
    let tags = [{ id: 'T-UMUM', kecuali: { W2: true, W1: true } }, { id: 'T-LAIN' }];
    g.bljRpc_ = (fn, isi) => { rpc.push([fn, isi]); return { kode: 200, data: { ok: true } }; };
    g.pmlCatatGalat_ = () => {}; g.ksbAntrean_ = () => 0; g.aqrTagihan_ = () => {};
    g.ksKonteks_ = () => ({ tags, trx: [], tf: [] }); g.keuWbSemua_ = () => [];
    g.ksbKerId_ = () => ['k1'];
    g.ksbTampilKirim_ = (c, mulai, paksa, ker) => { kirim.push(ker); return 5; };
    g.rfSbSinkron_ = (b) => { ref.push(b); return {}; };
    props.deleteProperty('KSB_KECUALI_SIDIK');
    const h1 = g.ksbSinkron_(false);
    const h2 = g.ksbSinkron_(false);
    sama([h1.kecuali, h2.kecuali, h1.tampil, rpc.map((x) => x[0]), rpc[0][1].p_baris, kirim, ref],
      [2, 'sama', 5, ['keu_kecuali_set'], [['T-UMUM', 'W1'], ['T-UMUM', 'W2']], [['k1'], ['k1']], [true, true]]);
    // pengecualian berubah -> dikirim lagi (daftar lengkap, juga bila kosong)
    tags = [{ id: 'T-UMUM' }];
    const h3 = g.ksbSinkron_(false);
    sama([h3.kecuali, rpc.length, rpc[1][1].p_baris], [0, 2, []]);
    // pemicu harian: pengecualian gagal dikirim -> uji kesamaan ditunda ke putaran berikutnya
    g.bljRpc_ = (fn) => { rpc.push([fn]); return { kode: 500, data: {} }; };
    tags = [{ id: 'T-UMUM', kecuali: { W3: true } }];
    let uji = 0; g.ksbParitas_ = () => { uji++; return { selisih: 0 }; };
    props.setProperty('KSB_AKHIR_MS', '0'); props.deleteProperty('KSB_PARITAS_TGL');
    const asliRahasia = g.pndRahasia_; g.pndRahasia_ = () => 'x';
    try { g.ksbPemicu_(Date.now(), 10); } finally { g.pndRahasia_ = asliRahasia; }
    sama([uji, props.getProperty('KSB_PARITAS_TGL')], [0, null]);
  } finally {
    sv.forEach((k2) => { g[k2] = simpan[k2]; }); props.deleteProperty('KSB_KECUALI_SIDIK'); props.deleteProperty('KSB_AKHIR_MS'); props.deleteProperty('KSB_PARITAS_TGL');
  }
});

tes('Rancangan 04: referral & pendaftaran di Supabase (kaitan enam pintu, teks dijaga apa adanya, kunci turunan notif, ikut kiriman atomik keuangan, kunci = baca segar + simpan sebelum dilepas, baca-saja)', () => {
  const g = konteks, sv = ['bljRpc_', 'bljKunci_', 'pmlCatatGalat_', 'simSs_', 'absId_', 'absBaca_', 'absLupakan_', 'absBaris_', 'absCol_', 'simTab_', 'absHariIni_', 'absWaktu_',
    'SpreadsheetApp', 'catat_', 'perfHapusCache_', 'SHEET_MEMO_', 'absSs_', 'absTab_', 'rfWaktu_', 'LockService', 'sswBacaMenu_', 'pndKirim_', 'getSheet', 'getSheetMentah_', 'getSheetData'], simpan = {};
  sv.forEach((k) => { simpan[k] = g[k]; });
  [['ApiFlutter.gs', ['absBaca_', 'absLupakan_', 'absBaris_', 'absCol_', 'absTab_']], ['SumberData.gs', ['simTab_']], ['SheetUtils.gs', ['getSheet', 'getSheetMentah_', 'getSheetData']]].forEach(([f, fns]) => {
    const src = fs.readFileSync(path.join(dir, f), 'utf8');
    fns.forEach((fn) => {
      const i = src.indexOf('function ' + fn + '('), satuBaris = src.indexOf('\n', i);
      vm.runInContext(src.slice(i, src.slice(i, satuBaris).trim().endsWith('}') ? satuBaris : src.indexOf('\n}', i) + 2), konteks);
    });
  });
  const lembar = {};
  const buatLembar = (nama, v) => {
    const sh = { v: v, getName: () => nama, getLastRow: () => sh.v.length, getLastColumn: () => sh.v.reduce((m, r) => Math.max(m, r.length), 0),
      getMaxRows: () => 1000, getDataRange: () => sh.getRange(1, 1, Math.max(1, sh.v.length), Math.max(1, sh.getLastColumn())), setFrozenRows: () => sh,
      appendRow: (row) => { sh.v.push(row.slice()); return sh; },
      getRange: (r, c, nr, nc) => { nr = nr || 1; nc = nc || 1; const rg = {
        getValues: () => Array.from({ length: nr }, (_, i) => Array.from({ length: nc }, (_, j) => ((sh.v[r - 1 + i] || [])[c - 1 + j] ?? ''))),
        setValues: (vals) => { vals.forEach((row, i) => { while (sh.v.length < r + i) sh.v.push([]); row.forEach((x, j) => { sh.v[r - 1 + i][c - 1 + j] = x; }); }); return rg; },
        setValue: (x) => rg.setValues([[x]]),
        clearContent: () => { for (let i = 0; i < nr; i++) for (let j = 0; j < nc; j++) if (sh.v[r - 1 + i]) sh.v[r - 1 + i][c - 1 + j] = ''; while (sh.v.length && sh.v[sh.v.length - 1].every((x) => x === '')) sh.v.pop(); return rg; },
        setNumberFormat: () => rg, setFontWeight: () => rg, setDataValidation: () => rg }; return rg; } };
    lembar[nama] = sh; return sh;
  };
  g.IN2.URUT.filter((j) => j !== 'pengguna' && j !== 'slip').forEach((j) => buatLembar(g.simNamaTab_(g.IN2.TABEL[j].tab), [g.in2Hdr_(j)]));
  buatLembar('Pengguna', [g.PERAN.HEADERS_PENGGUNA.slice()]);
  // isi Sheet sebelum pindah: urutan kolom sama dengan RF.TAB / PDM.HDR / MTR.HDR / PM.HDR / PEND.HEADERS_BUKA
  sama([g.in2Hdr_('rfd'), g.in2Hdr_('rfs'), g.in2Hdr_('rft'), g.in2Hdr_('rfp'), g.in2Hdr_('rfn'), g.in2Hdr_('rfk'), g.in2Hdr_('pdm'), g.in2Hdr_('prb'), g.in2Hdr_('mtr'), g.in2Hdr_('pmw')],
    [g.RF.TAB.DAFTAR, g.RF.TAB.SALDO, g.RF.TAB.TARIK, g.RF.TAB.PROMOTOR, g.RF.TAB.NOTIF, g.RL.HDR_KODE, g.PDM.HDR, g.PEND.HEADERS_BUKA, g.MTR.HDR, g.PM.HDR]);
  const daf = (o) => g.RF.TAB.DAFTAR.map((h) => (o[h] === undefined ? '' : o[h]));
  lembar['REFERRAL DAFTAR'].v.push(daf({ ID: 'DAF-1', NAMA: 'Dinda  Saputri', DATA: '{"nama": "Dinda",\n "nik": "0012"}', 'STATUS BAYAR': 'Menunggu', 'PROMOTOR KUNCI': 'staf|U1', 'JUMLAH BAYAR': 200000 }));
  lembar['REFERRAL NOTIF'].v.push([1796270486543, 'staf|U1', 'Judul', 'Pesan']);
  lembar['REFERRAL KODE'].v.push(['D4TE3A', 'staf|U1', 'Ani', 'Admin', '2026-12-01 10:00']);
  lembar['REFERRAL SALDO'].v.push(['S1', '2026-12-01 10:00', 'staf|U1', 'Ani', 'Bonus', '50000', 'DAF-1', 'cashback']);
  lembar['Pendaftaran Rombel'].v.push(['ROM-A', 'Kelas A', 'Dibuka', '2026-10-07 19:18']);
  const ss = { getSheetByName: (n) => lembar[n] || null, insertSheet: (n) => buatLembar(n, []),
    createTextFinder: () => ({ matchCase() { return this; }, findAll: () => [] }) };
  g.simSs_ = () => ss; g.absSs_ = () => ss;
  g.SpreadsheetApp = { getActiveSpreadsheet: () => ss, flush() {} };
  g.SHEET_MEMO_ = null;
  let db = {}, utama = [], kiriman = null, sebelumTulis = null, mati = false;
  const panggil = [], jejak = [];
  g.bljKunci_ = () => 'k'; g.absId_ = () => 'abcd1234'; g.absHariIni_ = () => '2026-12-18'; g.absWaktu_ = () => '2026-12-18 10:11:12'; g.pmlCatatGalat_ = () => {};
  g.catat_ = () => {}; g.perfHapusCache_ = () => {}; g.rfWaktu_ = () => '2026-12-18 10:11'; g.pndKirim_ = () => {};
  g.LockService = { getScriptLock: () => ({ waitLock: () => jejak.push('kunci'), tryLock: () => { jejak.push('kunci'); return true; }, releaseLock: () => jejak.push('lepas') }) };
  const terap = (op) => {
    const arr = db[op.tabel] = db[op.tabel] || [], kunci = g.in2Kunci_(op.tabel), i = arr.findIndex((x) => x[kunci] === op.id);
    if (op.aksi === 'hapus') { if (i >= 0) arr.splice(i, 1); return { ok: true, id: op.id }; }
    if (i < 0 && op.tabel === 'rfk' && arr.some((x) => x.kode === op.id)) return { ok: false, id: op.id, galat: 'Kode/ID sudah dipakai.' };
    const baru = Object.assign({}, i >= 0 ? arr[i] : {}, op.isi, { [kunci]: op.id });
    if (i >= 0) arr[i] = baru; else arr.push(baru);
    return { ok: true, id: op.id };
  };
  g.bljRpc_ = (fn, isi) => {
    if (fn === 'induk2_mode') return { kode: 200, data: { sumber: 'supabase', utama: utama.slice() } };
    if (fn === 'induk2_bayangan_set') { kiriman = JSON.parse(JSON.stringify(isi.p_data)); Object.keys(kiriman).forEach((n) => { db[n] = kiriman[n]; }); return { kode: 200, data: { jumlah: {}, galat: [], dilewati: [] } }; }
    if (fn === 'induk2_semua') {
      if (mati) return { kode: 0 };
      jejak.push('semua:' + (isi.p_jenis ? isi.p_jenis.join(',') : '*'));
      const d = { sumber: 'supabase', utama: utama };
      g.IN2.URUT.forEach((j) => { if (!isi.p_jenis || isi.p_jenis.includes(j)) d[j] = JSON.parse(JSON.stringify(db[j] || [])); });
      return { kode: 200, data: d };
    }
    if (fn === 'induk2_paritas_catat') return { kode: 200, data: 1 };
    if (fn === 'induk2_tulis' || fn === 'induk2_tulis_utuh') {
      panggil.push({ fn, ops: JSON.parse(JSON.stringify(isi.p_item)) }); jejak.push(fn);
      if (sebelumTulis) { const f = sebelumTulis; sebelumTulis = null; f(); }
      const cadangan = JSON.parse(JSON.stringify(db)), hasil = isi.p_item.map(terap);
      if (fn === 'induk2_tulis_utuh' && hasil.some((h) => !h.ok)) { db = cadangan; return { kode: 400, data: { message: 'Tidak ada yang disimpan: ' + hasil.filter((h) => !h.ok).map((h) => h.galat).join(' · ') } }; }
      return { kode: 200, data: hasil };
    }
    return { kode: 0 };
  };
  const ulang = () => { g.IN2_MEMO_.mode = null; g.IN2_MEMO_.data = null; g.IN2_MEMO_.tunda = null; g.IN2_MEMO_.tundaKeu = null; g.IN2_MEMO_.nomor = null; g.ABS_MEMO_.tab = {}; g.ABS_MEMO_.ss = null; cache.remove('in2_mode2'); };
  try {
    ulang();
    // 1. bayangan: teks (JSON, baris baru, spasi ganda) dikirim apa adanya; notif berkunci WAKTU MS|KUNCI; Pendaftaran Rombel berjudul huruf biasa
    g.in2Kirim_(true);
    sama([kiriman.rfd[0].data, kiriman.rfd[0].nama, kiriman.rfd[0].jumlah_bayar, kiriman.rfn[0].id, kiriman.prb[0], kiriman.rfk[0].kode],
      ['{"nama": "Dinda",\n "nik": "0012"}', 'Dinda  Saputri', '200000', '1796270486543|staf|U1', { id_rombel: 'ROM-A', nama_rombel: 'Kelas A', status: 'Dibuka', diperbarui: '2026-10-07 19:18' }, 'D4TE3A']);
    sama(g.in2Paritas_().selisih, 0);
    // 2. sakelar hidup: enam pintu = lembar tiruan; pembaca lama tidak berubah; referral dimuat per jenis (tanpa tabel keuangan)
    utama = g.IN2.URUT.slice(); ulang(); jejak.length = 0;
    const x = g.rfCari_('DAF-1');
    sama([g.rfTab_('DAFTAR')._in2, x.DATA, x['STATUS BAYAR'], jejak], ['rfd', '{"nama": "Dinda",\n "nik": "0012"}', 'Menunggu', ['semua:rfd']]);
    sama([g.rlTabKode_()._in2, g.pdmTab_()._in2, g.mtrTab_()._in2, g.pmTab_()._in2, g.getSheet('Pendaftaran Rombel')._in2, g.rombelTerbuka_ ? 'ada' : ''],
      ['rfk', 'pdm', 'mtr', 'pmw', 'prb', 'ada']);
    sama(g.bacaStatusDaftar_().map((k) => [k.idRombel, k.terbuka]), [['ROM-A', true]]);
    sama(g.rlKodeSemua_().map((k) => k.kode), ['D4TE3A']);
    // 3. di luar fungsi aplikasi: notif langsung tersimpan (induk2_tulis), kunci turunan
    panggil.length = 0;
    g.rfNotif_('staf|U1', 'Baru', 'isi');
    sama([panggil.length, panggil[0].fn, panggil[0].ops[0].tabel, /\|staf\|U1$/.test(panggil[0].ops[0].id)], [1, 'induk2_tulis', 'rfn', true]);
    // 4. satu fungsi aplikasi (doPost): REFERRAL DAFTAR + TAGIHAN dalam SATU kiriman utuh
    ulang(); panggil.length = 0;
    g.in2KeuAtomik_(() => {
      const r = g.rfCari_('DAF-1');
      g.rfUbah_('DAFTAR', r._baris, { 'STATUS BAYAR': 'Lunas', 'ID TAG DAFTAR': 'TAG-D1' });
      const tt = g.absBaca_(g.KEU.TAB_TAG, g.KEU.HDR_TAG);
      tt.sh.appendRow(g.absBaris_(tt, { 'ID TAGIHAN': 'TAG-D1', 'NAMA': 'Biaya Pendaftaran (DAF-1)', 'KATEGORI': 'DAF', 'JUMLAH': 200000, 'AKTIF': true }));
    });
    sama([panggil.length, panggil[0].fn, panggil[0].ops.map((o) => o.tabel).sort(), db.rfd[0].status_bayar], [1, 'induk2_tulis_utuh', ['rfd', 'tag'], 'Lunas']);
    // gagal di tengah -> tidak ada yang tersimpan (referral ikut dibatalkan)
    ulang(); panggil.length = 0;
    let galat = '';
    try { g.in2KeuAtomik_(() => { g.rfUbah_('DAFTAR', g.rfCari_('DAF-1')._baris, { 'CATATAN BAYAR': 'x' }); throw new Error('gagal tengah'); }); } catch (e) { galat = e.message; }
    sama([galat, panggil.length, db.rfd[0].catatan_bayar || ''], ['gagal tengah', 0, '']);
    // 5. bagian berkunci (kode promotor): dibaca segar SETELAH kunci didapat, tersimpan sebelum kunci dilepas
    ulang(); jejak.length = 0;
    g.rlKodeSemua_();   // dimuat sebelum kunci
    db.rfk.push({ kode: 'ZZZZZZ', promotor_kunci: 'staf|U2', nama: 'Budi', peran: 'Tutor', dibuat: '' });   // petugas lain menyimpan kode U2 lebih dulu
    sama(g.rlKodeUntuk_({ kunci: 'staf|U2', nama: 'Budi', peran: 'Tutor' }), 'ZZZZZZ');   // tidak membuat kode kedua
    const kode = g.rlKodeUntuk_({ kunci: 'staf|U3', nama: 'Cici', peran: 'Tutor' });
    sama([kode.length, jejak.filter((j) => !/^semua/.test(j)).slice(-3), db.rfk.length], [6, ['kunci', 'induk2_tulis_utuh', 'lepas'], 3]);
    // 6. Supabase tidak terjangkau: baca salinan Sheet, tulis ditolak dengan pesan pendaftaran
    ulang(); mati = true;
    let ro = '';
    try { g.rfUbah_('DAFTAR', 2, { 'CATATAN BAYAR': 'y' }); } catch (e) { ro = e.message; }
    sama([g.rfBaca_('DAFTAR')[0].ID, ro], ['DAF-1', g.IN2.PESAN_RO_REF]);
  } finally {
    sv.forEach((k2) => { g[k2] = simpan[k2]; });
    ulang();
  }
});

tes('Rancangan 04b: akun siswa di Supabase (kaitan Siswa/PIN/Profil/Nonaktif, kunci turunan rombel|nama, ganti nama = hapus + simpan, nonaktif atomik, kunci, baca-saja)', () => {
  const g = konteks, sv = ['bljRpc_', 'bljKunci_', 'pmlCatatGalat_', 'simSs_', 'absId_', 'absBaca_', 'absLupakan_', 'absBaris_', 'absCol_', 'simTab_', 'absHariIni_', 'absWaktu_',
    'SpreadsheetApp', 'catat_', 'perfHapusCache_', 'SHEET_MEMO_', 'absSs_', 'absTab_', 'rfWaktu_', 'LockService', 'sswBacaMenu_', 'pndKirim_', 'getSheet', 'getSheetMentah_', 'getSheetData', 'wajibAdmin_', 'bljKredSinkron_', 'brsKotor_', 'bljKotor_', 'pmlBuangMasalah_', 'pinSheet_', 'pinPeta_', 'pinTulis_', 'profilSheet_', 'profilCari_', 'waAdminCekDataTindak', 'pmlSiswaCari_', 'waktuSekarang_'], simpan = {};
  sv.forEach((k) => { simpan[k] = g[k]; });
  [['ApiFlutter.gs', ['absBaca_', 'absLupakan_', 'absBaris_', 'absCol_', 'absTab_']], ['SumberData.gs', ['simTab_']], ['SheetUtils.gs', ['getSheet', 'getSheetMentah_', 'getSheetData']], ['PinSiswa.gs', ['pinSheet_', 'pinPeta_', 'pinTulis_']],
    ['ApiFlutter.gs', ['profilSheet_', 'profilCari_']], ['Pemeliharaan.gs', ['waAdminCekDataTindak', 'pmlSiswaCari_']]].forEach(([f, fns]) => {
    const src = fs.readFileSync(path.join(dir, f), 'utf8');
    fns.forEach((fn) => {
      const i = src.indexOf('function ' + fn + '('), satuBaris = src.indexOf('\n', i);
      vm.runInContext(src.slice(i, src.slice(i, satuBaris).trim().endsWith('}') ? satuBaris : src.indexOf('\n}', i) + 2), konteks);
    });
  });
  const lembar = {};
  const buatLembar = (nama, v) => {
    const sh = { v: v, getName: () => nama, getLastRow: () => sh.v.length, getLastColumn: () => sh.v.reduce((m, r) => Math.max(m, r.length), 0),
      getMaxRows: () => 1000, getDataRange: () => sh.getRange(1, 1, Math.max(1, sh.v.length), Math.max(1, sh.getLastColumn())), setFrozenRows: () => sh,
      appendRow: (row) => { sh.v.push(row.slice()); return sh; },
      getRange: (r, c, nr, nc) => { nr = nr || 1; nc = nc || 1; const rg = {
        getValues: () => Array.from({ length: nr }, (_, i) => Array.from({ length: nc }, (_, j) => ((sh.v[r - 1 + i] || [])[c - 1 + j] ?? ''))),
        setValues: (vals) => { vals.forEach((row, i) => { while (sh.v.length < r + i) sh.v.push([]); row.forEach((x, j) => { sh.v[r - 1 + i][c - 1 + j] = x; }); }); return rg; },
        setValue: (x) => rg.setValues([[x]]),
        clearContent: () => { for (let i = 0; i < nr; i++) for (let j = 0; j < nc; j++) if (sh.v[r - 1 + i]) sh.v[r - 1 + i][c - 1 + j] = ''; while (sh.v.length && sh.v[sh.v.length - 1].every((x) => x === '')) sh.v.pop(); return rg; },
        setNumberFormat: () => rg, setFontWeight: () => rg, setDataValidation: () => rg }; return rg; } };
    lembar[nama] = sh; return sh;
  };
  g.IN2.URUT.filter((j) => j !== 'pengguna' && j !== 'slip').forEach((j) => buatLembar(g.simNamaTab_(g.IN2.TABEL[j].tab), [g.in2Hdr_(j)]));
  buatLembar('Pengguna', [g.PERAN.HEADERS_PENGGUNA.slice()]);
  sama([g.in2Hdr_('sis').slice(0, 6), g.in2Hdr_('spin'), g.in2Hdr_('prof').slice(0, 7), g.in2Hdr_('snon').slice(2, 8)],
    [g.CONFIG.HEADERS.SISWA, g.PIN.H, g.PROFIL.HEADERS, g.CONFIG.HEADERS.SISWA]);
  lembar['Siswa'].v.push(['ROM-A', 'Budi  Santoso', vm.runInContext('new Date(2008, 0, 2)', konteks), 'KODE01', '', '2026-11-18 20:06', '0082372364']);
  lembar['Siswa'].v.push(['ROM-B', 'Ani', '2009-06-12', 'KODE02', 'ani@x.id', '', '']);
  lembar['PIN Siswa'].v.push(['budi santoso|2008-01-02', 'Budi  Santoso', 'ROM-A', '2008-01-02', 'h1', 'g1', 'Aktif', '', '2026-11-10 20:25:35', '2026-11-10 20:25:35', '', '']);
  lembar['Profil Akun'].v.push(['S|ROM-A|budi santoso', 'Siswa', 'Budi  Santoso', 'b@x.id', '', 'data:image/png;base64,AAAA', '2026-12-01 10:00', '2026-12-08']);
  const ss = { getSheetByName: (n) => lembar[n] || null, insertSheet: (n) => buatLembar(n, []),
    createTextFinder: () => ({ matchCase() { return this; }, findAll: () => [] }) };
  g.simSs_ = () => ss; g.absSs_ = () => ss;
  g.SpreadsheetApp = { getActiveSpreadsheet: () => ss, flush() {} };
  g.SHEET_MEMO_ = null;
  let db = {}, utama = [], kiriman = null, sebelumTulis = null, mati = false;
  const panggil = [], jejak = [];
  g.bljKunci_ = () => 'k'; g.absId_ = () => 'abcd1234'; g.absHariIni_ = () => '2026-12-18'; g.absWaktu_ = () => '2026-12-18 10:11:12'; g.pmlCatatGalat_ = () => {};
  g.catat_ = () => {}; g.perfHapusCache_ = () => {}; g.rfWaktu_ = () => '2026-12-18 10:11'; g.pndKirim_ = () => {};
  g.wajibAdmin_ = () => ({ nama: 'Admin', peran: 'Admin', id: 'U1' }); g.bljKredSinkron_ = () => 0; g.brsKotor_ = () => {}; g.bljKotor_ = () => {}; g.pmlBuangMasalah_ = () => 0; g.waktuSekarang_ = () => '2026-12-18 10:11';
  g.LockService = { getScriptLock: () => ({ waitLock: () => jejak.push('kunci'), tryLock: () => { jejak.push('kunci'); return true; }, releaseLock: () => jejak.push('lepas') }) };
  const terap = (op) => {
    const arr = db[op.tabel] = db[op.tabel] || [], kunci = g.in2Kunci_(op.tabel), i = arr.findIndex((x) => x[kunci] === op.id);
    if (op.aksi === 'hapus') { if (i >= 0) arr.splice(i, 1); return { ok: true, id: op.id }; }
    if (i < 0 && op.tabel === 'rfk' && arr.some((x) => x.kode === op.id)) return { ok: false, id: op.id, galat: 'Kode/ID sudah dipakai.' };
    const baru = Object.assign({}, i >= 0 ? arr[i] : {}, op.isi, { [kunci]: op.id });
    if (i >= 0) arr[i] = baru; else arr.push(baru);
    return { ok: true, id: op.id };
  };
  g.bljRpc_ = (fn, isi) => {
    if (fn === 'induk2_mode') return { kode: 200, data: { sumber: 'supabase', utama: utama.slice() } };
    if (fn === 'induk2_bayangan_set') { kiriman = JSON.parse(JSON.stringify(isi.p_data)); Object.keys(kiriman).forEach((n) => { db[n] = kiriman[n]; }); return { kode: 200, data: { jumlah: {}, galat: [], dilewati: [] } }; }
    if (fn === 'induk2_semua') {
      if (mati) return { kode: 0 };
      jejak.push('semua:' + (isi.p_jenis ? isi.p_jenis.join(',') : '*'));
      const d = { sumber: 'supabase', utama: utama };
      g.IN2.URUT.forEach((j) => { if (!isi.p_jenis || isi.p_jenis.includes(j)) d[j] = JSON.parse(JSON.stringify(db[j] || [])); });
      return { kode: 200, data: d };
    }
    if (fn === 'induk2_paritas_catat') return { kode: 200, data: 1 };
    if (fn === 'induk2_tulis' || fn === 'induk2_tulis_utuh') {
      panggil.push({ fn, ops: JSON.parse(JSON.stringify(isi.p_item)) }); jejak.push(fn);
      if (sebelumTulis) { const f = sebelumTulis; sebelumTulis = null; f(); }
      const cadangan = JSON.parse(JSON.stringify(db)), hasil = isi.p_item.map(terap);
      if (fn === 'induk2_tulis_utuh' && hasil.some((h) => !h.ok)) { db = cadangan; return { kode: 400, data: { message: 'Tidak ada yang disimpan: ' + hasil.filter((h) => !h.ok).map((h) => h.galat).join(' · ') } }; }
      return { kode: 200, data: hasil };
    }
    return { kode: 0 };
  };
  const ulang = () => { g.IN2_MEMO_.mode = null; g.IN2_MEMO_.data = null; g.IN2_MEMO_.tunda = null; g.IN2_MEMO_.tundaKeu = null; g.IN2_MEMO_.nomor = null; g.ABS_MEMO_.tab = {}; g.ABS_MEMO_.ss = null; cache.remove('in2_mode2'); cache.remove('pin_peta_v1'); };
  try {
    ulang();
    // 1. bayangan: kunci turunan huruf kecil rombel|nama, tanggal lahir Date -> yyyy-MM-dd, NISN nol di depan, foto apa adanya
    g.in2Kirim_(true);
    sama([kiriman.sis.map((r) => r.id), kiriman.sis[0].tanggal_lahir, kiriman.sis[0].nisn, kiriman.sis[0].kode_akses, kiriman.spin[0].kunci, kiriman.prof[0].foto, kiriman.snon.length],
      [['rom-a|budi  santoso', 'rom-b|ani'], '2008-01-02', '0082372364', 'KODE01', 'budi santoso|2008-01-02', 'data:image/png;base64,AAAA', 0]);
    sama(g.in2Paritas_().selisih, 0);
    // 2. sakelar hidup: pintu Siswa / PIN / Profil / Nonaktif = lembar tiruan; pembaca lama tidak berubah
    utama = g.IN2.URUT.slice(); ulang(); jejak.length = 0;
    sama([g.getSheet('Siswa')._in2, g.pinSheet_()._in2, g.profilSheet_()._in2, g.getSheet('Siswa Nonaktif')._in2],
      ['sis', 'spin', 'prof', 'snon']);
    sama(g.getSheetData(g.CONFIG.SHEETS.SISWA).slice(1).map((r) => [r[0], r[1], r[2], r[6]]), [['ROM-A', 'Budi  Santoso', '2008-01-02', '0082372364'], ['ROM-B', 'Ani', '2009-06-12', '']]);
    sama([g.pinPeta_()['budi santoso|2008-01-02'].status, g.profilCari_('S|ROM-A|budi santoso').email], ['Aktif', 'b@x.id']);
    // 3. PIN baru di bagian berkunci: dibaca segar, tersimpan sebelum kunci dilepas; kunci sama tidak menambah baris ganda
    ulang(); jejak.length = 0;
    g.pinTulis_('ani|2009-06-12', { nama: 'Ani', idRombel: 'ROM-B', tgl: '2009-06-12', status: 'Belum' });
    sama([jejak.filter((j) => !/^semua/.test(j)).slice(-3), db.spin.length], [['kunci', 'induk2_tulis_utuh', 'lepas'], 2]);
    ulang(); g.pinTulis_('ani|2009-06-12', { status: 'Aktif', hash: 'h2', garam: 'g2' });
    sama([db.spin.length, db.spin[1].status, db.spin[1].dibuat], [2, 'Aktif', '2026-12-18 10:11:12']);
    // 4. ganti nama siswa = hapus kunci lama + simpan kunci baru dalam satu kiriman
    ulang(); panggil.length = 0;
    g.in2KeuAtomik_(() => { g.getSheet('Siswa').getRange(3, 2).setValue('Ani Lestari'); });
    sama([panggil.length, panggil[0].ops.map((o) => o.aksi + ':' + o.id), db.sis.map((r) => r.id)], [1, ['hapus:rom-b|ani', 'simpan:rom-b|ani lestari'], ['rom-a|budi  santoso', 'rom-b|ani lestari']]);
    // 5. nonaktifkan akun (Pemeliharaan): Siswa dihapus + Siswa Nonaktif ditambah dalam SATU kiriman
    ulang(); panggil.length = 0; jejak.length = 0;
    const h = g.waAdminCekDataTindak('t', 'el|ROM-B|Ani Lestari', 'nonaktifEl', {});
    sama([!!h, panggil.length, panggil[0].ops.map((o) => o.tabel + ':' + o.aksi).sort(), db.sis.length, db.snon[0].id, db.snon[0].kode_akses],
      [true, 1, ['sis:hapus', 'snon:simpan'], 1, '2026-12-18 10:11|ROM-B|Ani Lestari', 'KODE02']);
    // 6. Supabase tidak terjangkau: baca salinan Sheet, tulis ditolak dengan pesan akun siswa
    ulang(); mati = true;
    let ro = '';
    try { g.getSheet('Siswa').getRange(2, 5).setValue('x@y.id'); } catch (e) { ro = e.message; }
    sama([g.getSheetData('Siswa')[1][1], ro], ['Budi  Santoso', g.IN2.PESAN_RO_SIS]);
  } finally {
    sv.forEach((k2) => { g[k2] = simpan[k2]; });
    ulang();
  }
});
tes('Rancangan 06a: nilai di Supabase (impor bertahap + laporan baris tanpa ID, tabel maya NILAI, tulis sekaligus per fungsi, kunci turunan kenaikan, baca-saja)', () => {
  const g = konteks, sv = ['bljRpc_', 'bljKunci_', 'pmlCatatGalat_', 'simSs_', 'absId_', 'absBaca_', 'absLupakan_', 'absBaris_', 'absCol_', 'simTab_', 'absHariIni_', 'absWaktu_',
    'SpreadsheetApp', 'catat_', 'perfHapusCache_', 'SHEET_MEMO_', 'absSs_', 'absTab_', 'rfWaktu_', 'LockService', 'sswBacaMenu_', 'pndKirim_', 'getSheet', 'getSheetMentah_', 'getSheetData', 'wajibAdmin_', 'bljKredSinkron_', 'brsKotor_', 'bljKotor_', 'pmlBuangMasalah_', 'pinSheet_', 'pinPeta_', 'pinTulis_', 'profilSheet_', 'profilCari_', 'waAdminCekDataTindak', 'pmlSiswaCari_', 'waktuSekarang_'], simpan = {};
  sv.forEach((k) => { simpan[k] = g[k]; });
  [['ApiFlutter.gs', ['absBaca_', 'absLupakan_', 'absBaris_', 'absCol_', 'absTab_']], ['SumberData.gs', ['simTab_']], ['SheetUtils.gs', ['getSheet', 'getSheetMentah_', 'getSheetData']], ['PinSiswa.gs', ['pinSheet_', 'pinPeta_', 'pinTulis_']],
    ['ApiFlutter.gs', ['profilSheet_', 'profilCari_']], ['Pemeliharaan.gs', ['waAdminCekDataTindak', 'pmlSiswaCari_']]].forEach(([f, fns]) => {
    const src = fs.readFileSync(path.join(dir, f), 'utf8');
    fns.forEach((fn) => {
      const i = src.indexOf('function ' + fn + '('), satuBaris = src.indexOf('\n', i);
      vm.runInContext(src.slice(i, src.slice(i, satuBaris).trim().endsWith('}') ? satuBaris : src.indexOf('\n}', i) + 2), konteks);
    });
  });
  const lembar = {};
  const buatLembar = (nama, v) => {
    const sh = { v: v, getName: () => nama, getLastRow: () => sh.v.length, getLastColumn: () => sh.v.reduce((m, r) => Math.max(m, r.length), 0),
      getMaxRows: () => 1000, getDataRange: () => sh.getRange(1, 1, Math.max(1, sh.v.length), Math.max(1, sh.getLastColumn())), setFrozenRows: () => sh,
      appendRow: (row) => { sh.v.push(row.slice()); return sh; },
      getRange: (r, c, nr, nc) => { nr = nr || 1; nc = nc || 1; const rg = {
        getValues: () => Array.from({ length: nr }, (_, i) => Array.from({ length: nc }, (_, j) => ((sh.v[r - 1 + i] || [])[c - 1 + j] ?? ''))),
        setValues: (vals) => { vals.forEach((row, i) => { while (sh.v.length < r + i) sh.v.push([]); row.forEach((x, j) => { sh.v[r - 1 + i][c - 1 + j] = x; }); }); return rg; },
        setValue: (x) => rg.setValues([[x]]),
        clearContent: () => { for (let i = 0; i < nr; i++) for (let j = 0; j < nc; j++) if (sh.v[r - 1 + i]) sh.v[r - 1 + i][c - 1 + j] = ''; while (sh.v.length && sh.v[sh.v.length - 1].every((x) => x === '')) sh.v.pop(); return rg; },
        setNumberFormat: () => rg, setFontWeight: () => rg, setDataValidation: () => rg }; return rg; } };
    lembar[nama] = sh; return sh;
  };
  g.IN2.URUT.filter((j) => j !== 'pengguna' && j !== 'slip').forEach((j) => buatLembar(g.simNamaTab_(g.IN2.TABEL[j].tab), [g.in2Hdr_(j)]));
  buatLembar('Pengguna', [g.PERAN.HEADERS_PENGGUNA.slice()]);
  const ss = { getSheetByName: (n) => lembar[n] || null, insertSheet: (n) => buatLembar(n, []),
    createTextFinder: () => ({ matchCase() { return this; }, findAll: () => [] }) };
  g.simSs_ = () => ss; g.absSs_ = () => ss;
  g.SpreadsheetApp = { getActiveSpreadsheet: () => ss, flush() {} };
  g.SHEET_MEMO_ = null;
  let db = {}, utama = [], kiriman = null, sebelumTulis = null, mati = false;
  const panggil = [], jejak = [];
  g.bljKunci_ = () => 'k'; g.absId_ = () => 'abcd1234'; g.absHariIni_ = () => '2026-12-18'; g.absWaktu_ = () => '2026-12-18 10:11:12'; g.pmlCatatGalat_ = () => {};
  g.catat_ = () => {}; g.perfHapusCache_ = () => {}; g.rfWaktu_ = () => '2026-12-18 10:11'; g.pndKirim_ = () => {};
  g.wajibAdmin_ = () => ({ nama: 'Admin', peran: 'Admin', id: 'U1' }); g.bljKredSinkron_ = () => 0; g.brsKotor_ = () => {}; g.bljKotor_ = () => {}; g.pmlBuangMasalah_ = () => 0; g.waktuSekarang_ = () => '2026-12-18 10:11';
  g.LockService = { getScriptLock: () => ({ waitLock: () => jejak.push('kunci'), tryLock: () => { jejak.push('kunci'); return true; }, releaseLock: () => jejak.push('lepas') }) };
  const terap = (op) => {
    const arr = db[op.tabel] = db[op.tabel] || [], kunci = g.in2Kunci_(op.tabel), i = arr.findIndex((x) => x[kunci] === op.id);
    if (op.aksi === 'hapus') { if (i >= 0) arr.splice(i, 1); return { ok: true, id: op.id }; }
    if (i < 0 && op.tabel === 'rfk' && arr.some((x) => x.kode === op.id)) return { ok: false, id: op.id, galat: 'Kode/ID sudah dipakai.' };
    const baru = Object.assign({}, i >= 0 ? arr[i] : {}, op.isi, { [kunci]: op.id });
    if (i >= 0) arr[i] = baru; else arr.push(baru);
    return { ok: true, id: op.id };
  };
  g.bljRpc_ = (fn, isi) => {
    if (fn === 'induk2_mode') return { kode: 200, data: { sumber: 'supabase', utama: utama.slice() } };
    if (fn === 'induk2_bayangan_set') { kiriman = JSON.parse(JSON.stringify(isi.p_data)); Object.keys(kiriman).forEach((n) => { db[n] = kiriman[n]; }); return { kode: 200, data: { jumlah: {}, galat: [], dilewati: [] } }; }
    if (fn === 'induk2_semua') {
      if (mati) return { kode: 0 };
      jejak.push('semua:' + (isi.p_jenis ? isi.p_jenis.join(',') : '*'));
      const d = { sumber: 'supabase', utama: utama };
      g.IN2.URUT.forEach((j) => { if (!isi.p_jenis || isi.p_jenis.includes(j)) d[j] = JSON.parse(JSON.stringify(db[j] || [])); });
      return { kode: 200, data: d };
    }
    if (fn === 'induk2_paritas_catat') return { kode: 200, data: 1 };
    if (fn === 'induk2_tulis' || fn === 'induk2_tulis_utuh') {
      panggil.push({ fn, ops: JSON.parse(JSON.stringify(isi.p_item)) }); jejak.push(fn);
      if (sebelumTulis) { const f = sebelumTulis; sebelumTulis = null; f(); }
      const cadangan = JSON.parse(JSON.stringify(db)), hasil = isi.p_item.map(terap);
      if (fn === 'induk2_tulis_utuh' && hasil.some((h) => !h.ok)) { db = cadangan; return { kode: 400, data: { message: 'Tidak ada yang disimpan: ' + hasil.filter((h) => !h.ok).map((h) => h.galat).join(' · ') } }; }
      return { kode: 200, data: hasil };
    }
    return { kode: 0 };
  };
  const ulang = () => { g.IN2_MEMO_.mode = null; g.IN2_MEMO_.data = null; g.IN2_MEMO_.tunda = null; g.IN2_MEMO_.tundaKeu = null; g.IN2_MEMO_.nomor = null; g.ABS_MEMO_.tab = {}; g.ABS_MEMO_.ss = null; cache.remove('in2_mode2'); cache.remove('pin_peta_v1'); };
  try {
    const NH = g.in2Hdr_('nil');
    sama(NH, g.NIL.HDR_NILAI);
    sama([g.in2Hdr_('nu'), g.in2Hdr_('rr'), g.in2Hdr_('knk'), g.in2Hdr_('ndis')], [g.NU.HDR, g.RR.HDR, g.KNK.HDR, g.NIL.HDR_DIS]);
    lembar['NILAI'].v.push(['n1', vm.runInContext('new Date(2026, 10, 11)', konteks), 'R1', 'PAI', 'UTS', 'WB-1', 81, 'ket', 'TT-1', '2026/2027', 'Ganjil', 'Admin']);
    lembar['NILAI'].v.push(['n2', '2026-11-12', 'R1', 'PAI', 'UAS', 'WB-1', '70', '', 'TT-1', '2026/2027', 'Ganjil', 'Admin']);
    lembar['NILAI'].v.push(['', '2026-11-12', 'R1', 'PAI', 'UAS', 'WB-2', '75', '', 'TT-1', '2026/2027', 'Ganjil', 'Admin']);
    lembar['NILAI'].v.push(['n3', '2026-11-12', 'R1', 'MTK', 'UAS', 'WB-2', '90', '', 'TT-1', '2026/2027', 'Ganjil', 'Admin']);
    lembar['KENAIKAN KELAS'].v.push(['2026/2027', 'R1', '', 'Budi', 'Naik', 'Admin', '2026-12-01 10:00:00']);
    const impor = [], galat = [];
    g.pmlCatatGalat_ = (a, b, c) => galat.push(c);
    const rpcLama = g.bljRpc_;
    g.bljRpc_ = (fn, isi) => {
      if (fn === 'induk2_impor') { impor.push([isi.p_n, isi.p_baris.length, isi.p_reset]); if (isi.p_reset) db[isi.p_n] = []; db[isi.p_n] = (db[isi.p_n] || []).concat(JSON.parse(JSON.stringify(isi.p_baris))); return { kode: 200, data: { masuk: isi.p_baris.length } }; }
      return rpcLama(fn, isi);
    };
    g.IN2.IMPOR_BAGIAN = 2;
    ulang();
    // 1. bayangan nilai: impor bertahap (reset di bagian pertama), bukan induk2_bayangan_set; baris tanpa ID dilaporkan
    g.in2Kirim_(true);
    sama([impor.filter((x) => x[0] === 'nil'), db.nil.map((r) => [r.id, r.tanggal, r.nilai]), Object.keys(kiriman || {}).some((k) => g.IN2.NIL.includes(k))],
      [[['nil', 2, true], ['nil', 1, false]], [['n1', '2026-11-11', '81'], ['n2', '2026-11-12', '70'], ['n3', '2026-11-12', '90']], false]);
    sama([db.knk[0].id, galat.some((x) => /1 baris NILAI tanpa ID/.test(x))], ['2026/2027|R1|Budi', true]);
    impor.length = 0; ulang(); g.in2Kirim_(false);
    sama(impor.length, 0);
    // 2. sakelar hidup: absBaca_('NILAI') = tabel maya; tulisan satu fungsi dikirim sekaligus (induk2_tulis_utuh)
    utama = g.IN2.URUT.slice(); ulang(); panggil.length = 0;
    g.in2KeuAtomik_(() => {
      const t = g.absBaca_(g.NIL.TAB_NILAI, g.NIL.HDR_NILAI);
      sama([t.v.length, t.v[1][6]], [4, '81']);
      t.sh.getRange(2, 7, 2, 1).setValues([['85'], ['70']]);
      t.sh.getRange(t.sh.getLastRow() + 1, 1, 1, NH.length).setValues([g.absBaris_(t, { 'ID NILAI': 'n4', 'MAPEL': 'IPA', 'WARGA BELAJAR': 'WB-3', 'NILAI': '60' })]);
      sama(panggil.length, 0);
    });
    sama([panggil.length, panggil[0].fn, panggil[0].ops.map((o) => o.tabel + ':' + o.id), db.nil.find((r) => r.id === 'n1').nilai],
      [1, 'induk2_tulis_utuh', ['nil:n1', 'nil:n4'], '85']);
    // 3. kenaikan: kunci turunan, ID WB kosong -> NAMA
    ulang(); panggil.length = 0;
    g.in2KeuAtomik_(() => { const t = g.absBaca_(g.KNK.TAB, g.KNK.HDR); t.sh.appendRow(['2026/2027', 'R1', 'WB-9', 'Ani', 'Tinggal', 'Admin', '']); });
    sama(panggil[0].ops.map((o) => o.id), ['2026/2027|R1|WB-9']);
    // 4. Supabase tidak terjangkau: baca salinan Sheet, tulis ditolak dengan pesan nilai
    ulang(); mati = true;
    let ro = '';
    try { g.absBaca_(g.NIL.TAB_NILAI, g.NIL.HDR_NILAI).sh.getRange(2, 7).setValue('1'); } catch (e) { ro = e.message; }
    sama(ro, g.IN2.PESAN_RO_NIL);
  } finally {
    g.IN2.IMPOR_BAGIAN = 1000;
    sv.forEach((k2) => { g[k2] = simpan[k2]; });
    ulang();
  }
});

tes('v1.159.0 Surat Keterangan Sekolah: jenis Aktif (hanya siswa aktif berombel, nomor & riwayat & cetak ulang terpisah dari surat diterima)', () => {
  const g = konteks, sv = ['stafDariToken_', 'honProgramRombel_', 'keuWbSemua_', 'absBaca_', 'bioBaca_', 'LockService', 'catat_', 'kwKop_', 'skdGambarB64_', 'nilPeriode_',
    'absHariIni_', 'absWaktu_', 'PropertiesService', 'bljRpc0_'], simpan = {};
  sv.forEach((k) => { simpan[k] = g[k]; });
  // v1.169.0: nomor dari Agenda Surat (Supabase) -> tiruan srt_agenda_* di memori
  const agenda = [];
  const mkTab = (v) => { const t = { v, h: {} }; v[0].forEach((x, i) => { t.h[String(x).trim().toUpperCase()] = i; });
    t.sh = { getLastRow: () => t.v.length, getRange: (r) => { const rg = { setNumberFormat: () => rg, setValues: (vals) => { t.v[r - 1] = vals[0].slice(); } }; return rg; } }; return t; };
  const skd = mkTab([g.SKD.HDR.slice()]);
  const wb = mkTab([['ID WB', 'NAMA WB', 'NISN', 'JENIS KELAMIN', 'TEMPAT LAHIR', 'TANGGAL LAHIR', 'ALAMAT', 'NAMA AYAH', 'NAMA IBU'],
    ['WB-1', 'Dinda Saputri', '0091', 'P', 'Cirebon', '2009-06-12', 'Talun', 'Ayah', 'Ibu'], ['WB-2', 'Calon Baru', '', 'L', '', '', '', '', '']]);
  const prop = {};
  try {
    g.stafDariToken_ = () => ({ nama: 'Admin', peran: 'Admin' });
    g.honProgramRombel_ = () => ({ 'ROM-C10': { nama: 'Kelas 10', program: 'PKT-C' } });
    g.keuWbSemua_ = () => [{ id: 'WB-1', nama: 'Dinda Saputri', idRombel: 'ROM-C10', namaRombel: 'Kelas 10', aktif: true, calon: false },
      { id: 'WB-2', nama: 'Calon Baru', idRombel: '', aktif: false, calon: true }, { id: 'WB-3', nama: 'Tanpa Rombel', idRombel: '', aktif: true, calon: false }];
    const srtTab = mkTab([g.SRT.HDR.slice()]);
    g.absBaca_ = (n) => (n === g.SKD.TAB ? skd : n === g.SRT.TAB ? srtTab : wb);
    g.bioBaca_ = () => mkTab([['ID WB']]);
    g.bljRpc0_ = (fn, isi) => {
      if (fn === 'srt_agenda_daftar') return { kode: 200, data: agenda.filter((x) => x.register === isi.p_register && x.tahun === isi.p_tahun) };
      const p = isi.p, ada = p.ref && agenda.find((x) => x.ref === p.ref);
      if (ada) return { kode: 200, data: ada };
      const th = Number(p.tanggal.slice(0, 4)), u = agenda.filter((x) => x.register === p.register && x.tahun === th && x.kode_jenis === p.kode_jenis).length + 1;
      const x = Object.assign({}, p, { id: agenda.length + 1, tahun: th, urut: u, dibuat: new Date().toISOString(), dibuat_oleh: p.oleh,
        nomor: String(u).padStart(3, '0') + '/' + p.kode_jenis + '/' + p.register + '/' + g.SKD.ROMAWI[Number(p.tanggal.slice(5, 7)) - 1] + '/' + th });
      agenda.push(x);
      return { kode: 200, data: x };
    };
    g.LockService = { getScriptLock: () => ({ waitLock() {}, releaseLock() {} }) };
    g.catat_ = () => {}; g.kwKop_ = () => ({ nama: 'PKBM Tunas Harapan', kota: 'Cirebon', kepala: 'Kepala' }); g.skdGambarB64_ = () => '';
    g.nilPeriode_ = () => ({ tahun: '2026/2027' }); g.absHariIni_ = () => '2026-12-18'; g.absWaktu_ = () => '2026-12-18 10:00:00';
    g.PropertiesService = { getScriptProperties: () => ({ getProperty: (k) => prop[k] || null, setProperty: (k, v) => { prop[k] = v; } }) };
    const d = g.waStafSuratAktifDaftar('t');
    sama([d.jenis, d.siswa.map((x) => x.id), d.nomorBerikut], ['Aktif', ['WB-1'], '001/SKet/PKBM-TH/XII/2026']);
    sama(g.waStafSuratDiterimaDaftar('t').siswa.map((x) => x.id).sort(), ['WB-1', 'WB-2', 'WB-3']);
    const a = g.waStafSuratAktif('t', { idWb: 'WB-1', idRombel: 'ROM-C10', jenis: 'Diterima' });
    sama([a.jenis, a.nomor, a.rombel, a.siswa.nama], ['Aktif', '001/SKet/PKBM-TH/XII/2026', { id: 'ROM-C10', nama: 'Kelas 10', program: 'Paket C' }, 'Dinda Saputri']);
    const b = g.waStafSuratDiterima('t', { idWb: 'WB-1', idRombel: 'ROM-C10' });
    const a2 = g.waStafSuratAktif('t', { idWb: 'WB-1', idRombel: 'ROM-C10' });
    sama([b.jenis, b.nomor, a2.nomor, skd.v.slice(1).map((r) => r[g.SKD.HDR.indexOf('JENIS')])],
      ['Diterima', '002/SKet/PKBM-TH/XII/2026', '001/SKet/PKBM-TH/XII/2026', ['Aktif', 'Diterima', 'Aktif']]);
    sama([g.waStafSuratAktifDaftar('t').riwayat.length, g.waStafSuratDiterimaDaftar('t').riwayat.map((x) => x.nomor)], [2, ['002/SKet/PKBM-TH/XII/2026']]);
    sama(g.skdTerakhir_('WB-1').nomor, '002/SKet/PKBM-TH/XII/2026');   // unduh mandiri surat diterima tidak memakai surat sekolah
    let galat = '';
    try { g.waStafSuratAktif('t', { idWb: 'WB-1', idRombel: 'X' }); } catch (e) { galat = e.message; }
    sama(galat, 'Pilih rombel siswa.');
    sama([agenda.length, srtTab.v.length - 1, agenda[1].perihal], [2, 2, 'SURAT KETERANGAN DITERIMA Dinda Saputri']);   // tercatat di agenda + cadangan
  } finally {
    sv.forEach((k2) => { g[k2] = simpan[k2]; });
  }
});

tes('v1.161.0 satu nilai acuan: kejadian terakhir (sitting online / nilai tercatat) menggantikan untuk status, remedial & susulan', () => {
  const sv = ['ujBaca_', 'NA_MEMO_', 'ujJadwalPeta_'], simpan = {};
  sv.forEach((k) => { simpan[k] = g[k]; });
  try {
    g.ujBaca_ = (n) => (n === 'HASIL' ? [{ 'ID Ujian': 'U1', 'ID Rombel': 'R1', 'Nama Siswa': 'Ani', Persen: '40', Nilai: '4', Maks: '10', Ronde: '0', Jenis: 'Utama' }] : []);
    g.ujSamaSiswa_ = g.ujSamaSiswa_ || ((h, u, r, n) => h['ID Ujian'] === u && h['ID Rombel'] === r && g.normNama_(h['Nama Siswa']) === g.normNama_(n));
    g.NA_MEMO_ = {};
    sama(g.ujHasilSiswa_('U1', 'R1', 'Ani').terbaik.persen, 40);   // tanpa nilai tercatat: hasil online
    const bar = (p) => ({ 'ID Ujian': 'U3', 'ID Rombel': 'R1', 'Nama Siswa': 'Ani', Persen: String(p), Nilai: String(p), Maks: '100', Ronde: '0', Jenis: 'Remedial' });
    const baca0 = g.ujBaca_;
    g.ujBaca_ = (n) => (n === 'HASIL' ? [bar(90), bar(60)] : []);
    sama(g.ujHasilSiswa_('U3', 'R1', 'Ani').terbaik.persen, 60);   // sitting terakhir menggantikan, bukan tertinggi
    g.ujBaca_ = baca0;
    sama([g.naManualMenang_('2026-12-02', '2026-12-01'), g.naManualMenang_('2026-12-01', '2026-12-01'), g.naManualMenang_('2026-11-30', '2026-12-01'), g.naManualMenang_('', '')],
      [true, true, false, true]);
    g.NA_MEMO_ = { ['U1|R1|' + g.normNama_('Ani')]: 85, ['U2|R1|' + g.normNama_('Ani')]: 60 };
    const h = g.ujHasilSiswa_('U1', 'R1', 'Ani');
    sama([h.ada, h.terbaik.persen, h.terbaik.manual], [true, 85, true]);
    sama(g.ujHasilSiswa_('U2', 'R1', 'Ani').ada, true);   // belum ikut ujian online tetapi sudah ada nilai -> bukan susulan
    sama(g.naSiswa_('R1', 'Ani'), { U1: 85, U2: 60 });
    const jp = { U1: { kkm: 75 }, U2: { kkm: 75 } };
    sama([g.naAjuTuntas_({ Jenis: 'Remedial', 'ID Ujian': 'U1', 'ID Rombel': 'R1', 'Nama Siswa': 'Ani' }, jp),
      g.naAjuTuntas_({ Jenis: 'Remedial', 'ID Ujian': 'U2', 'ID Rombel': 'R1', 'Nama Siswa': 'Ani' }, jp),
      g.naAjuTuntas_({ Jenis: 'Susulan', 'ID Ujian': 'U1', 'ID Rombel': 'R1', 'Nama Siswa': 'Ani' }, jp)], [true, false, false]);
  } finally {
    sv.forEach((k) => { g[k] = simpan[k]; });
  }
});

tes('v1.188.0 cek nilai terbaru: pengajuan remedial yang sudah >= KKM selesai otomatis, sisanya tetap menunggu', () => {
  const sv = ['ujBaca_', 'ujUbah_', 'ujJadwalPeta_', 'NA_MEMO_', 'UJS_MEMO_', 'ujNow_', 'npKirim_', 'sbWbSiswa_', 'ujtPetaMapel_', 'catat_', 'stafDariToken_', 'ujMapelTutor_', 'kmKunciUnik_', 'naPeta_'], simpan = {};
  sv.forEach((k) => { simpan[k] = g[k]; });
  try {
    const aju = (n, u, m, nama, x) => Object.assign({ _baris: n, ID: 'A' + n, Jenis: 'Remedial', Status: 'Menunggu Tutor', 'ID Ujian': u, 'ID Mapel': m, 'ID Rombel': 'R1', 'Nama Siswa': nama, 'Jenis Ujian': 'UAS' }, x);
    const hasil = (u, nama, p) => ({ 'ID Ujian': u, 'ID Rombel': 'R1', 'Nama Siswa': nama, Persen: String(p), Nilai: String(p), Maks: '100', Ronde: '0', Jenis: 'Awal' });
    const AJU = [aju(2, 'U1', 'M1', 'Ani'), aju(3, 'U1', 'M1', 'Budi'), aju(4, 'U1', 'M1', 'Cici', { Status: 'Ditolak Tutor' }), aju(5, 'U1', 'M1', 'Dedi', { Jenis: 'Susulan' }),
      aju(6, 'U2', 'M2', 'Ani'), aju(7, 'U3', 'M1', 'Ani'), aju(8, 'U1', 'M1', 'Eka', { 'ID Rombel': 'R2' }),
      aju(9, 'U1', 'M1', 'Fani', { Jenis: 'Susulan' }), aju(10, 'U1', 'M1', 'Gita', { Jenis: 'Susulan' }), aju(11, 'U1', 'M1', 'Hana', { Jenis: 'Susulan', Status: 'Diteruskan' })];
    const HASIL = [hasil('U1', 'Ani', 40), hasil('U1', 'Budi', 90), hasil('U1', 'Budi', 50), hasil('U1', 'Cici', 90), hasil('U1', 'Dedi', 90), hasil('U2', 'Ani', 70), hasil('U3', 'Ani', 99), hasil('U1', 'Gita', 30), hasil('U1', 'Hana', 95)];
    const ubah = [], notif = [];
    g.ujBaca_ = (k) => (k === 'AJU' ? AJU : k === 'HASIL' ? HASIL : []);
    g.ujUbah_ = (k, b, o) => { ubah.push([k, b, o.Status, o.Tutor, o['Catatan Tutor']]); AJU.filter((a) => a._baris === b).forEach((a) => Object.assign(a, o)); };
    g.ujJadwalPeta_ = () => ({ U1: { kkm: 70 }, U2: { kkm: 70 } });   // U3: jadwal / KKM tidak diketahui
    const man = { ['U1|R1|' + g.normNama_('Ani')]: 85 };   // nilai tercatat tutor
    g.naPeta_ = () => man;
    g.ujNow_ = () => '2026-12-25 15:00:00'; g.catat_ = () => {}; g.ujtPetaMapel_ = () => ({ M1: { namaMapel: 'Sosiologi' } });
    g.sbWbSiswa_ = (r, n) => ({ id: 'WB-' + n }); g.npKirim_ = (j, o) => notif.push([j, o.siswa[0], o.judul]);
    g.kmKunciUnik_ = () => ({ waitLock() {}, releaseLock() {} });
    g.stafDariToken_ = () => ({ id: 'T1', nama: 'Eko', peran: 'Koordinator Unit' });
    let galat = ''; try { g.waStafAjuCekNilai('t'); } catch (e) { galat = e.message; }
    sama([/Hanya tutor pengampu/.test(galat), ubah.length], [true, 0]);
    g.stafDariToken_ = () => ({ id: 'T1', nama: 'Eko', peran: 'Tutor' }); g.ujMapelTutor_ = () => ({ M1: true });
    const r = g.waStafAjuCekNilai('t');   // hanya mapel yang diampu; nilai terakhir yang dipakai, bukan tertinggi
    sama([r.diperiksa, r.selesai.map((x) => [x.nama, x.nilai, x.kkm]), r.sisa.map((x) => [x.nama, x.nilai])], [6, [['Ani', 85, 70], ['Dedi', 90, 70]], [['Budi', 50], ['Eka', null], ['Fani', null], ['Gita', 30]]]);
    sama(ubah, [['AJU', 2, 'Selesai', 'Eko', 'Nilai terbaru 85 sudah memenuhi KKM 70; remedial tidak diperlukan.'],
      ['AJU', 5, 'Selesai', 'Eko', 'Nilai terbaru 90 sudah memenuhi KKM 70; susulan tidak diperlukan.']]);
    sama(notif, [['remedial_diputus', 'WB-Ani', 'Pengajuan remedial selesai'], ['remedial_diputus', 'WB-Dedi', 'Pengajuan susulan selesai']]);
    sama([g.naSelesaikanAju_({ idRombelBm: ['R2'] }).diperiksa, ubah.length], [1, 2]);
    const s = g.naSelesaikanAju_();   // pemicu per jam: semua mapel; yang sudah selesai tidak diproses / diberi tahu lagi
    sama([s.selesai.map((x) => x.id), ubah[2][3], g.naSelesaikanAju_().selesai.length, notif.length], [['A6'], 'Sistem', 0, 3]);
    sama(AJU.filter((a) => a.Status === 'Menunggu Tutor').map((a) => a._baris), [3, 7, 8, 9, 10]);
  } finally {
    sv.forEach((k) => { g[k] = simpan[k]; });
  }
});

tes('Rancangan 06b: lima tab ujian (judul = UJ.H, kunci turunan Hasil Ujian, tulisan langsung tanpa antrean, RangeList jadi satu RPC)', () => {
  const g = konteks;
  sama(['ujj', 'uja', 'ujp', 'ujk', 'ujh'].map((j) => g.in2Jenis_(g.IN2.TABEL[j].tab)), ['ujj', 'uja', 'ujp', 'ujk', 'ujh']);
  sama([g.in2Hdr_('ujj'), g.in2Hdr_('uja'), g.in2Hdr_('ujp'), g.in2Hdr_('ujk'), g.in2Hdr_('ujh')], [g.UJ.H.JADWAL, g.UJ.H.AJU, g.UJ.H.PERM, g.UJ.H.AKSES, g.UJ.H.HASIL]);
  // bagian 2: judul tab masa ujian & Percobaan/Soal = header kode
  sama([g.in2Hdr_('muj'), g.in2Hdr_('slu'), g.in2Hdr_('jun'), g.in2Hdr_('pwu'), g.in2Hdr_('twu'), g.in2Hdr_('plu'), g.in2Hdr_('bau'), g.in2Hdr_('pcu'), g.in2Hdr_('slj')],
    [g.MU.HDR, g.MU.HDR_SLOT, g.MUN.HDR, g.PW.HDR, g.PW.HDR_TW, g.PW.HDR_LG, g.PW.HDR_BA, g.CONFIG.HEADERS.PERCOBAAN_UJIAN, g.CONFIG.HEADERS.SOAL_UJIAN]);
  sama([g.in2Jenis_('MASA UJIAN'), g.in2Jenis_('Percobaan Ujian'), g.in2Atom_('pcu'), g.in2Nilai_('pcu', 'terkunci', 'TRUE')], ['muj', 'pcu', false, true]);
  // 05a: kehadiran
  sama([g.in2Hdr_('pks'), g.in2Hdr_('kdd'), g.in2Jenis_('SESI BELAJAR'), g.in2Jenis_('PRESENSI WB'), g.in2Atom_('pwb'), g.in2Uj_('sbl'), g.in2Nil_('kdd')], [g.ABS.HDR_KS, g.ABS.HDR_KODE, 'sbl', 'pwb', false, true, true]);
  // 05b: absen harian
  sama([g.in2Hdr_('ahr'), g.in2Jenis_('PRESENSI HARIAN'), g.in2Atom_('ahr'), g.in2Uj_('ahr'), g.in2Nil_('ahr')], [g.AH.HDR, 'ahr', false, true, true]);
  sama([g.in2Atom_('ujk'), g.in2Atom_('nil'), g.in2Nil_('ujh'), g.in2AtomSemua_().indexOf('ujj'), g.in2Kunci_('ujh'), g.in2Kunci_('ujj')], [false, true, true, -1, 'id', 'id']);
  const o = { id_ujian: 'MTR-1', id_rombel: 'ROM-A', nama_siswa: 'Budi', ronde: '0', jenis: 'Awal', waktu: '2026-11-26 13:09:49' };
  sama(g.in2IdTurunan_('ujh', o) !== '' && g.in2IdTurunan_('ujh', Object.assign({}, o, { ronde: '1' })) !== g.in2IdTurunan_('ujh', o), true);
  const simpan = g.IN2_MEMO_.ujSekaligus;
  g.IN2_MEMO_.ujSekaligus = [];
  sama(g.in2AntreanUntuk_('ujk') === g.IN2_MEMO_.ujSekaligus, true);
  g.IN2_MEMO_.ujSekaligus = null;
  sama(g.in2AntreanUntuk_('ujk'), null);
  g.IN2_MEMO_.ujSekaligus = simpan;
});

tes('Rancangan 05c: Absensi dari bl_absensi (lembar tiruan: tulis = upsert, ganti kunci = hapus + tulis, kosongkan = p_semua, sinkron Sheet berhenti)', () => {
  const g = konteks, asli = { rpc: g.bljRpc_, mode: g.in2Mode_, nm: g.getNamaMapel_ }, panggil = [];
  const db = [['R1', 'M1', 1, 2, 'Budi', 'Hadir', '2026-12-01 08:00:00', '', 'budi'], ['R1', 'M2', 1, 3, 'Sari', 'Hadir', '2026-12-02 09:00:00', 'Dibuka tutor', 'sari']];
  try {
    g.in2Mode_ = () => ({ abo: true });
    g.getNamaMapel_ = (id) => 'Mapel ' + id;
    g.bljRpc_ = (fn, isi) => {
      panggil.push([fn, JSON.parse(JSON.stringify(isi))]);
      if (fn === 'ab_baca_bagian') return { kode: 200, data: db.filter((x, i) => i % isi.p_dari === isi.p_bagian) };
      if (fn === 'ab_baca') return { kode: 200, data: isi.p_mapel ? db.filter((x) => x[1] === isi.p_mapel) : db };
      return { kode: 200, data: {} };
    };
    g.abLupakan_();
    sama([g.abUtama_(), g.abBaca_('M2').map((r) => [r.nama, r.n, r.kunciNama, r.catatan]), panggil[0][1].p_mapel], [true, [['Sari', 3, 'sari', 'Dibuka tutor']], 'M2']);
    const sh = g.abSheet_();
    sama([sh._abo, sh.getLastRow(), sh.getDataRange().getValues()[1][2], g.in2LembarUntuk_('Absensi') === sh], [true, 3, 'Mapel M1', true]);
    panggil.length = 0;
    const r0 = sh.getLastRow() + 1;
    sh.getRange(r0, 8, 1, 1).setNumberFormat('@');
    sh.getRange(r0, 1, 1, 9).setValues([['R2', 'M1', 'x', 1, 4, 'Andi ', 'Hadir', '2026-12-03 10:00:00', '']]);
    sama([panggil.length, panggil[0][0], panggil[0][1].p_tulis[0].k, panggil[0][1].p_tulis[0].nama, panggil[0][1].p_hapus.length], [1, 'ab_ubah', g.normNama_('Andi'), 'Andi', 0]);
    panggil.length = 0;
    sh.getRange(2, 6).setValue('Budi Santoso');   // ganti nama = hapus kunci lama + tulis kunci baru
    sama([panggil[0][1].p_hapus[0].k, panggil[0][1].p_tulis[0].k], ['budi', g.normNama_('Budi Santoso')]);
    panggil.length = 0;
    sh.deleteRows(3, 1);
    sama([panggil[0][1].p_hapus[0].m, panggil[0][1].p_semua, sh.getLastRow()], ['M2', false, 3]);
    panggil.length = 0;
    sh.deleteRows(2, sh.getLastRow() - 1);
    sama([panggil[0][1].p_semua, sh.getLastRow()], [true, 1]);
    // sinkron Sheet -> Supabase tidak lagi membawa absensi
    sama(/abUtama_\(\)\)\) abBaca_\(null\)/.test(fs.readFileSync(path.join(dir, 'Belajar.gs'), 'utf8')), true);
  } finally {
    g.bljRpc_ = asli.rpc; g.in2Mode_ = asli.mode; g.getNamaMapel_ = asli.nm; g.abLupakan_();
  }
});

tes('v1.176.1 akun aktif: pendaftar lewat tautan promotor diberi tahu sekali saat akun siswanya dibuat', () => {
  const g = konteks, asli = { baca: g.rfBaca_, email: g.rlEmail_, notif: g.rfNotif_ }, kirim = [];
  try {
    g.rfBaca_ = () => [{ ID: 'DAF-1', 'ID WB': 'WB-1', NAMA: 'Budi', TAHAP: 'Diterima', 'PROMOTOR KUNCI': 'staf|U1' }, { ID: 'DAF-2', 'ID WB': 'WB-2', NAMA: 'Sari', TAHAP: 'Dibatalkan' }];
    g.rlEmail_ = (x, judul, isi) => kirim.push([x.ID, judul, /Kata sandi: \S+/.test(isi), /Kelas: B9/.test(isi)]);
    g.rfNotif_ = () => {};
    const baru = [{ idWb: 'WB-1', nama: 'Budi', tgl: '2010-05-04', namaRombel: 'B9' }, { idWb: 'WB-2', nama: 'Sari', tgl: '2011-01-02', namaRombel: 'B9' }, { idWb: '', nama: 'X', tgl: '2010-01-01' }];
    sama([g.rlKabarAkunAktif_(baru), g.rlKabarAkunAktif_(baru)], [1, 0], 'kedua kalinya tidak dikirim ulang; dibatalkan dilewati');
    sama(kirim, [['DAF-1', 'Akun Anda sudah aktif', true, true]]);
  } finally { g.rfBaca_ = asli.baca; g.rlEmail_ = asli.email; g.rfNotif_ = asli.notif; }
});

tes('Rancangan 06c: nilai diskusi dari bl_jawaban (sakelar nld), cadangan tab Jawaban + pembanding; sakelar abo/nld tidak dibuang in2Mode_', () => {
  const g = konteks, asli = { rpc: g.bljRpc_, kunci: g.bljKunci_, sd: g.getSheetData, galat: g.pmlCatatGalat_ }, galat = [];
  const sb = [['M1', 'Budi  Santoso', 170, 2], ['M1', 'budi santoso', 90, 1], ['M2', 'Sari', 80, 1]];
  try {
    g.bljKunci_ = () => true;
    g.pmlCatatGalat_ = (s, f, p) => galat.push(f + ':' + p);
    let utama = ['nl', 'abo', 'nld', 'bukan'];
    g.bljRpc_ = (fn, isi) => fn === 'induk2_mode' ? { kode: 200, data: { utama } } : fn === 'nl_diskusi' ? { kode: 200, data: sb, isi } : { kode: 200, data: {} };
    const ulang = () => { g.IN2_MEMO_.mode = null; cache.remove('in2_mode2'); cache.remove('nld_banding'); };
    ulang();
    sama(Object.keys(g.in2Mode_()).filter((x) => ['abo', 'nld', 'bukan'].includes(x)), ['abo', 'nld']);
    const per = { tahun: '2026/2027', semester: 'Ganjil', dari: '2026-07-01', sampai: '2026-12-31' };
    sama(g.nilDiskusi_(per), { 'M1|budi santoso': { sum: 260, jml: 3 }, 'M2|sari': { sum: 80, jml: 1 } }, 'sakelar menyala: dari Supabase, nama dinormalkan & digabung');
    g.getSheetData = () => [['ID Mapel', 'Jenis', 'Nama Siswa', 'Nilai', 'Waktu Kirim'],
      ['M1', 'Diskusi', 'Budi Santoso', '85', '2026-08-01'], ['M1', 'Diskusi', 'Budi Santoso', '8,5', '2026-08-02'], ['M1', 'Tugas', 'Budi Santoso', '90', ''],
      ['M2', 'Diskusi', 'Sari', '', ''], ['M2', 'Diskusi', 'Sari', '70', '2025-01-01']];
    utama = ['nl']; ulang();
    sama(g.nilDiskusi_(per), { 'M1|budi santoso': { sum: 93.5, jml: 2 } }, 'sakelar mati: tab Jawaban seperti dulu');
    sama([galat.length, /2 kunci beda/.test(galat[0])], [1, true], 'pembanding mencatat selisih');
    g.nilDiskusi_(per);
    sama(galat.length, 1, 'pembanding paling sering 30 menit sekali');
  } finally { g.bljRpc_ = asli.rpc; g.bljKunci_ = asli.kunci; g.getSheetData = asli.sd; g.pmlCatatGalat_ = asli.galat; g.IN2_MEMO_.mode = null; cache.remove('in2_mode2'); }
});

tes('06c bagian 2: waktu materi pertama tiap mapel cukup membaca dua kolom tab Materi', () => {
  const g = konteks, asli = g.kmMateri_, baca = [];
  const kol = { 2: ['M1', 'M1', 'M2', ''], 5: ['2026-08-03 10:00', '2026-08-01 09:00', '2026-01-01', '2026-09-01'] };
  try {
    g.kmMateri_ = () => ({ c: { idMapel: 2, dibuatPada: 5 }, sheet: { getLastRow: () => 5, getDataRange: () => { throw new Error('jangan baca utuh'); },
      getRange: (r, c, n, w) => { baca.push([r, c, n, w]); return { getValues: () => kol[c].slice(0, n).map((x) => [x]) }; } } });
    g.HDR_MEMO_ = {};
    const out = g.hdrMulaiMapel_(new Date(2026, 6, 1).getTime());
    sama([Object.keys(out), out.M1 === new Date(2026, 7, 1, 9, 0).getTime(), baca], [['M1'], true, [[2, 2, 4, 1], [2, 5, 4, 1]]]);
  } finally { g.kmMateri_ = asli; g.HDR_MEMO_ = {}; }
});

tes('06c bagian 3: absTgl_ menghitung tanggal WIB sendiri, sama dengan formatDate; di luar rentang/zona lain tetap formatDate', () => {
  const g = konteks, asli = g.Utilities.formatDate, tz = g.ABS_TZ_;
  const tgl = (ms) => vm.runInContext('new Date(' + ms + ')', g);   // Date milik konteks Apps Script (instanceof)
  let panggil = 0;
  try {
    g.ABS_TZ_ = '';
    const uji = [0, Date.UTC(2026, 11, 31, 16, 59, 59, 999), Date.UTC(2026, 11, 31, 17), Date.UTC(2028, 1, 28, 17), Date.UTC(2010, 4, 3, 17), Date.UTC(2099, 11, 31, 23)];
    for (let i = 0; i < 400; i++) uji.push(Date.UTC(2026, 0, 1) + i * 79199999);
    const harap = uji.map((ms) => asli(new Date(ms), 'Asia/Jakarta', 'yyyy-MM-dd'));
    g.Utilities.formatDate = (d, z, f) => { panggil++; return z + '|' + f; };
    sama(uji.map((ms) => g.absTgl_(tgl(ms))), harap);
    sama(panggil, 0, 'tanpa layanan Google per baris');
    sama(harap.slice(1, 3), ['2026-12-31', '2027-01-01'], 'batas hari pukul 00.00 WIB');
    sama([g.absTgl_(tgl(-1)), panggil], ['Asia/Jakarta|yyyy-MM-dd', 1], 'sebelum 1970 (offset WIB pernah berbeda)');
    g.absTgl_(tgl(NaN)); sama(panggil, 2, 'tanggal tidak sah: perilaku lama');
    g.ABS_TZ_ = 'Asia/Makassar';
    sama(g.absTgl_(tgl(0)), 'Asia/Makassar|yyyy-MM-dd');
    sama([g.absTgl_('2026-8-1'), g.absTgl_('8/1/2026'), g.absTgl_('')], ['2026-08-01', '2026-08-01', ''], 'teks seperti dulu');
  } finally { g.Utilities.formatDate = asli; g.ABS_TZ_ = tz; }
});

tes('06c bagian 3: semua sumber telemetri di apps_script diterima daftar ops_catat (yang tidak terdaftar dibuang diam-diam)', () => {
  const rancangan = path.join(akar, 'supabase', 'rancangan');
  const sql = fs.readdirSync(rancangan).filter((f) => f.endsWith('.sql')).sort().map((f) => fs.readFileSync(path.join(rancangan, f), 'utf8'))
    .filter((s) => /create or replace function public\.ops_catat\(/i.test(s)).pop();
  const daftar = /where s in \(([^)]*)\)/.exec(sql)[1].match(/[a-z]+/g), pakai = new Set();
  berkas.forEach((f) => { for (const m of fs.readFileSync(path.join(dir, f), 'utf8').matchAll(/opsCatat_\('([^']+)'/g)) pakai.add(m[1]); });
  sama([...pakai].filter((s) => !daftar.includes(s)), []);
  sama([pakai.has('banding'), daftar.includes('gas'), daftar.includes('sb')], [true, true, true]);
});

tes('06c bagian 3: hitungan nilai diskusi & pembanding ikut tercatat di telemetri', () => {
  const g = konteks, asli = { sd: g.getSheetData, rpc: g.bljRpc_, catat: g.opsCatat_, mode: g.in2Mode_ }, catat = [];
  try {
    g.in2Mode_ = () => ({});
    g.opsCatat_ = (s, f, n, k) => catat.push([s, k || f]);
    g.getSheetData = () => [['ID Mapel', 'Jenis', 'Nama Siswa', 'Nilai', 'Waktu Kirim'], ['M1', 'Diskusi', 'Budi', '80', vm.runInContext('new Date(1785500000000)', g)]];
    g.bljRpc_ = () => ({ kode: 200, data: [['M1', 'Budi', 80, 1]] });
    cache.remove('nld_banding');
    sama(g.nilDiskusi_({ tahun: '2026/2027', semester: 'Ganjil', dari: '2026-07-01', sampai: '2026-12-31' }), { 'M1|budi': { sum: 80, jml: 1 } });
    sama(catat, [['rinci', 'h:diskusi'], ['banding', 'nld_sama']]);
  } finally { g.getSheetData = asli.sd; g.bljRpc_ = asli.rpc; g.opsCatat_ = asli.catat; g.in2Mode_ = asli.mode; cache.remove('nld_banding'); }
});

tes('impor Dapodik: isian biodata yang kosong atau tidak ada di file tidak menghapus isi lama; yang terisi menimpa', () => {
  const g = konteks, nama = ['dpkDataSim_', 'bioBaca_', 'wbuTunda_', 'wbuKirim_'], asli = {}, tulis = [];
  nama.forEach((n) => { asli[n] = g[n]; });
  const hdr = g.BIO.HDR.slice(), lama = hdr.map((k) => k === 'ID WB' ? 'WB-1' : 'lama ' + k);
  const rentang = (r) => { const o = { setNumberFormat: () => o, setValues: (v) => { tulis.push([r, v]); return o; } }; return o; };
  const jalan = (baris) => { tulis.length = 0; const pd = g.dpkPesertaDidik_(baris); g.bioSimpanDariDapodik_(JSON.parse(JSON.stringify(pd))); return (k) => tulis[0][1][0][hdr.indexOf(k)]; };
  try {
    g.dpkDataSim_ = () => ({ sim: [{ baris: 2, id: 'WB-1', nisn: '001', nik: '', nama: 'Budi', tgl: '2010-05-04', status: 'Aktif' }] });
    g.bioBaca_ = () => ({ v: [hdr, lama.slice()], h: Object.fromEntries(hdr.map((k, i) => [k, i])), sh: { getRange: rentang, getLastRow: () => 2 } });
    g.wbuTunda_ = g.wbuKirim_ = () => {};
    let x = jalan([['No', 'Nama', 'NISN', 'Rombel Saat Ini', 'Agama', 'Data Ayah'], ['', '', '', '', '', 'Nama'], ['1', 'Budi', '001', 'B9', '', 'Ayah Baru']]);
    sama([tulis[0][0], x('ALAMAT'), x('HP'), x('NAMA IBU'), x('PEKERJAAN AYAH')], [2, 'lama ALAMAT', 'lama HP', 'lama NAMA IBU', 'lama PEKERJAAN AYAH'], 'tidak ada di file');
    sama([x('AGAMA'), x('NAMA AYAH'), x('NAMA'), x('ID WB')], ['lama AGAMA', 'Ayah Baru', 'Budi', 'WB-1'], 'ada di file');
    sama(x('DIPERBARUI') !== 'lama DIPERBARUI', true, 'waktu diperbarui');
    x = jalan([['No', 'Nama', 'NISN', 'Rombel Saat Ini', 'Alamat', 'Telepon'], [], ['1', 'Budi', '001', 'B9', '', '0812']]);
    sama([x('ALAMAT'), x('HP')], ['lama ALAMAT', '0812'], 'telepon cukup sebagai pengganti HP');
    lama[hdr.indexOf('AGAMA')] = '';
    x = jalan([['No', 'Nama', 'NISN', 'Rombel Saat Ini', 'Agama'], [], ['1', 'Budi', '001', 'B9', 'Islam']]);
    sama([x('AGAMA'), x('ALAMAT')], ['Islam', 'lama ALAMAT'], 'mengisi yang masih kosong');
    // warga belajar yang belum punya biodata: baris baru, isian kosong tetap kosong
    g.bioBaca_ = () => ({ v: [hdr], h: Object.fromEntries(hdr.map((k, i) => [k, i])), sh: { getRange: rentang, getLastRow: () => 1 } });
    x = jalan([['No', 'Nama', 'NISN', 'Rombel Saat Ini', 'Agama'], [], ['1', 'Budi', '001', 'B9', '']]);
    sama([tulis[0][0], x('ID WB'), x('AGAMA'), x('ALAMAT')], [2, 'WB-1', '', ''], 'biodata baru');
  } finally { nama.forEach((n) => { g[n] = asli[n]; }); }
});

tes('kiriman Dapodik: kunci hanya bisa mengirim, kiriman disimpan tanpa mengubah data induk, lalu dipakai pratinjau & laporan', () => {
  const g = konteks, nama = ['dpkBacaXlsx_', 'dpkDataSim_', 'dpkRencanaElearning_', 'wajibAdmin_', 'catat_', 'bioBaca_', 'dlXlsx_', 'DriveApp'], asli = {};
  nama.forEach((n) => { asli[n] = g[n]; });
  const gagal = (f, pola) => { let e = ''; try { f(); } catch (x) { e = x.message; } if (!pola.test(e)) throw new Error('galat ' + pola + ', didapat "' + e + '"'); };
  const berkas = {}; let baca = 0, buang = true, jejak = '';
  const siswa = (n) => ({ nama: n, nisn: '00' + n.length, nik: '', tgl: '2010-05-04', rombel: 'B9', jk: '', tempat: '', hp: '' });
  try {
    props.deleteProperty(g.DPKK.PROP);
    g.catat_ = (...a) => { jejak += JSON.stringify(a); };
    g.wajibAdmin_ = (t) => { if (t !== 'ADM') throw new Error('Fitur ini khusus admin.'); return { id: 'U1', nama: 'Admin Uji', peran: 'Admin' }; };
    g.dpkBacaXlsx_ = (b) => { baca++; if (!b) throw new Error('File kosong.'); return b.split(',').map(siswa); };
    g.dpkDataSim_ = () => ({ t: { v: [] }, sim: [{ baris: 2, id: 'WB-1', nisn: '004', nik: '', nama: 'Budi', tgl: '2010-05-04', rombel: 'R9', hp: '', status: 'Aktif' }], rombelSim: { R9: 'B9' } });
    g.dpkRencanaElearning_ = () => [];
    g.bioBaca_ = () => ({ v: [[]] });
    g.dlXlsx_ = () => ({ getName: () => 'x.xlsx', getBytes: () => [1] });
    g.DriveApp = {
      createFile: (n, isi) => { const id = 'F' + (Object.keys(berkas).length + 1), f = berkas[id] = { isi, sampah: false, getId: () => id, isTrashed: () => f.sampah, setContent: (x) => { f.isi = x; },
        setTrashed: (x) => { if (!buang) throw new Error('drive'); f.sampah = x; }, getBlob: () => ({ getDataAsString: () => f.isi }) }; return f; },
      getFileById: (id) => { if (!berkas[id]) throw new Error('tidak ada'); return berkas[id]; },
    };
    sama(g.API_FLUTTER.TAMBAHAN.waDapodikKirim, true);
    gagal(() => g.waDapodikKirim('', 'Budi'), /tidak berlaku/);
    gagal(() => g.waDapodikKirim(undefined, 'Budi'), /tidak berlaku/);
    ['waAdminDapodikTerkirim', 'waAdminDapodikKunciBuat', 'waAdminDapodikKunciCabut'].forEach((f) => gagal(() => g[f]('SISWA'), /khusus admin/));
    const h = g.waAdminDapodikKunciBuat('ADM'), k = h.kunci;
    sama([g.DPKK.POLA.test(k), h.kunciAktif, h.ada], [true, true, false]);
    sama(props.getProperty(g.DPKK.PROP).includes(k), false, 'kunci asli tidak disimpan');
    sama('kunci' in g.waAdminDapodikTerkirim('ADM'), false, 'kunci hanya tampil sekali');
    gagal(() => g.waDapodikKirim('dpk1_' + '0'.repeat(64), 'Budi'), /tidak berlaku/);
    sama(baca, 0, 'kunci salah: isi tidak dibaca');
    gagal(() => g.waAdminDapodikTerkirim(k), /khusus admin/);
    gagal(() => g.waAdminDapodikPratinjau('ADM', null, ''), /Belum ada kiriman/);
    gagal(() => g.waDapodikKirim(k, 'x'.repeat(12 * 1048576)), /terlalu besar/);
    sama(g.waDapodikKirim(k, 'Budi,Siti Aminah').jumlah, 2);
    sama(g.waDapodikKirim(k, 'Budi,Siti Aminah,Joko Susilo').jumlah, 3);
    sama(Object.keys(berkas), ['F1'], 'berkas ditimpa, tidak menumpuk');
    gagal(() => g.waDapodikKirim(k, ''), /File kosong/);
    const info = g.waAdminDapodikTerkirim('ADM');
    sama([info.ada, info.jumlah], [true, 3], 'kiriman rusak tidak menimpa yang lama');
    const p = g.waAdminDapodikPratinjau('ADM', null, '');
    sama([p.jumlahDapodik, p.sama, p.jumlah.baru, p.namaFile], [3, 1, 2, 'Kiriman Dapodik ' + info.waktu]);
    sama(g.dpkCacheAmbil_(p.idPratinjau).pd.length, 3, 'pratinjau siap diterapkan');
    const l = g.waAdminDapodikLaporan('ADM', null, '');
    sama([l.ringkas.dapodik, l.ringkas.hanyaDapodik, l.namaFile], [3, 2, 'Kiriman Dapodik ' + info.waktu]);
    sama([g.waAdminDapodikPratinjau('ADM', 'Budi', 'a.xlsx').jumlahDapodik, g.waAdminDapodikLaporan('ADM', 'Budi', 'a.xlsx').namaFile], [1, 'a.xlsx'], 'unggah manual tetap jalan');
    gagal(() => g.waAdminDapodikPratinjau('ADM', '', 'a.xlsx'), /File kosong/);
    const k2 = g.waAdminDapodikKunciBuat('ADM');
    sama([k2.ada, k2.jumlah], [true, 3], 'ganti kunci tidak membuang kiriman');
    gagal(() => g.waDapodikKirim(k, 'Budi'), /tidak berlaku/);
    sama(g.waDapodikKirim(k2.kunci, 'Budi').jumlah, 1);
    const c = g.waAdminDapodikKunciCabut('ADM');
    sama([c.kunciAktif, c.ada, c.gagalBuang, berkas.F1.sampah], [false, false, undefined, true]);
    gagal(() => g.waDapodikKirim(k2.kunci, 'Budi'), /tidak berlaku/);
    gagal(() => g.waAdminDapodikPratinjau('ADM', null, ''), /Belum ada kiriman/);
    g.waDapodikKirim(g.waAdminDapodikKunciBuat('ADM').kunci, 'Budi'); buang = false;
    sama([g.waAdminDapodikKunciCabut('ADM').gagalBuang, g.waAdminDapodikTerkirim('ADM').kunciAktif], [g.DPKK.NAMA, false], 'kunci tetap mati walau berkas gagal dibuang');
    sama(/dpk1_|Siti/.test(jejak), false, 'log tanpa kunci dan nama siswa');
  } finally { nama.forEach((n) => { g[n] = asli[n]; }); props.deleteProperty(g.DPKK.PROP); }
});

tes('kirim nilai Dapodik: paket berisi semua nilai akhir yang cocok (termasuk sementara), sekali ambil dengan kunci, laporan hanya jumlah', () => {
  const g = konteks, asli = {}, ganti = (o) => Object.keys(o).forEach((k) => { asli[k] = g[k]; g[k] = o[k]; });
  const gagal = (f, pola) => { let e = ''; try { f(); } catch (x) { e = x.message; } if (!pola.test(e)) throw new Error('galat ' + pola + ', didapat "' + e + '"'); };
  const kls = (kode, nama) => ({ idRombel: 'RC11', namaRombel: 'C11', program: 'PKT-C', kodeMapel: kode, namaMapel: nama, namaTutor: 'T' });
  const kelas = [kls('MTK', 'Matematika'), kls('EKO', 'Ekonomi'), kls('SEJ', 'Sejarah')];
  const sis = (n, nama, rombel, status) => ({ baris: n + 1, id: 'W' + n, nama, nisn: '9' + n, nik: '', tgl: '', rombel, status });
  let kini = 'Ganjil', pd = null, jejak = '';
  const mp = { semester: '20261', rombel: [{ id: 'r1', nama: 'C11', jenis: 'Kelas', mapel: [{ id: 'p1', kode: '401000000', nama: 'Matematika (Umum)' }] },
    { id: 'r2', nama: 'C11-EKO', jenis: 'Matapelajaran Pilihan', mapel: [{ id: 'p2', kode: '401250100', nama: 'Ekonomi' }] }] };
  try {
    props.deleteProperty(g.DPKK.PROP); props.deleteProperty(g.DPN.PROP); props.deleteProperty(g.DPM.PROP);
    pd = [{ nama: 'ANI', nisn: '91', tgl: '2010-01-01', rombel: 'C11' }, { nama: 'BUDI', nisn: '92', rombel: 'C 11' }, { nama: 'CICI', nisn: '93', rombel: 'C10' }, { nama: 'DODI', nisn: '94', rombel: 'C11' }];
    ganti({
      catat_: (...a) => { jejak += JSON.stringify(a); }, wajibAdmin_: (t) => { if (t !== 'ADM') throw new Error('Fitur ini khusus admin.'); return { id: 'U1', nama: 'Admin Uji', peran: 'Admin' }; },
      absKelas_: () => kelas, nilKelasRapor_: () => kelas, nilPeriode_: () => ({ tahun: '2026/2027', semester: kini, smt: kini === 'Genap' ? 2 : 1, dari: '2026-07-01', sampai: '2026-12-31' }), nilKtx_: (per) => ({ per }), dpmKiriman_: () => ({ pd, mp }),
      dpkDataSim_: () => ({ sim: [sis(1, 'Ani', 'RC11', 'Aktif'), sis(2, 'Budi', 'RC11', 'Aktif'), sis(3, 'Cici', 'RC11', 'Aktif'), sis(4, 'Dodi', 'RC11', 'Keluar'), sis(5, 'Eka', 'RC10', 'Aktif')], rombelSim: { RC11: 'C11' } }),
      waStafLeger: () => ({ aturan: { kkm: 70 }, wb: [{ idWb: 'W1', nilai: { MTK: 0, EKO: 80, SEJ: 70 } }, { idWb: 'W2', nilai: { MTK: 90, EKO: null } }, { idWb: 'W3', nilai: { MTK: 75, EKO: 75 } }] }),
      nilRekapKelas_: (k, kl) => (kl.kodeMapel === 'EKO' ? [{ idWb: 'W1', akhir: 80, lengkap: false }] : [{ idWb: 'W1', akhir: 0, lengkap: true }, { idWb: 'W2', akhir: 90, lengkap: !!(k.per.smt && k.per.dari && k.per.sampai) }]),   // W2: UAS hanya online, terbaca bila periodenya utuh
    });
    gagal(() => g.waAdminDapodikNilaiSiapkan('SISWA', 'RC11', ['MTK']), /khusus admin/);
    gagal(() => g.waAdminDapodikNilaiBaca('SISWA'), /khusus admin/);
    gagal(() => g.waAdminDapodikNilaiSiapkan('ADM', 'RC11', ['MTK']), /Kunci pengiriman/);
    const kunci = g.waAdminDapodikKunciBuat('ADM').kunci;
    sama(g.waDapodikNilaiAmbil(kunci), { ada: false }, 'belum ada yang disiapkan');
    gagal(() => g.waAdminDapodikNilaiSiapkan('ADM', 'RX', ['MTK']), /tidak ditemukan/);
    gagal(() => g.waAdminDapodikNilaiSiapkan('ADM', 'RC11', ['SEJ']), /Tidak ada mapel/);
    { const e = g.waAdminDapodikNilaiSiapkan('ADM', 'RC11', ['EKO']); sama([e.nilai, e.mapel[0].sementara], [1, 1], 'nilai sementara ikut dan diberitahukan'); g.waDapodikNilaiAmbil(kunci); }
    const h = g.waAdminDapodikNilaiSiapkan('ADM', 'RC11', ['MTK', 'EKO', 'SEJ']);
    sama([h.nilai, h.siswa, h.tanpaDapodik, h.mapel.map((m) => [m.kode, m.rombel, m.siap, m.kosong, m.sementara].join(' '))], [3, 2, ['Cici'], ['MTK C11 2 0 0', 'EKO C11-EKO 1 1 1']]);
    gagal(() => g.waDapodikNilaiAmbil('dpk1_' + '0'.repeat(64)), /tidak berlaku/);
    const p = g.waDapodikNilaiAmbil(kunci);
    sama([p.id === h.id, p.semester, p.rombel, p.kkm], [true, '20261', 'C11', 70]);
    sama(p.mapel.map((m) => [m.kode, m.rombelId, m.pembelajaranId, m.kodeDapodik].join(' ')), ['MTK r1 p1 401000000', 'EKO r2 p2 401250100']);
    sama(p.siswa, [{ nisn: '91', nama: 'ANI', tgl: '2010-01-01', n: [0, 80] }, { nisn: '92', nama: 'BUDI', tgl: '', n: [90, null] }], 'nama & NISN versi Dapodik, nilai 0 ikut');
    sama(g.waDapodikNilaiAmbil(kunci), { ada: false }, 'hanya sekali ambil');
    gagal(() => g.waDapodikNilaiLapor('x', h.id, {}), /tidak berlaku/);
    gagal(() => g.waDapodikNilaiLapor(kunci, 'lain', {}), /tidak dikenali/);
    g.waDapodikNilaiLapor(kunci, h.id, { batal: false, pesan: 'x'.repeat(999), mapel: [{ kode: 'MTK', baru: 1, ubah: 1, sama: 0, gagal: -5, lewat: 'a' }, { kode: 'LAIN', baru: 9 }] });
    const b = g.waAdminDapodikNilaiBaca('ADM').RC11;
    sama([b.id === h.id, b.mapel, b.baru, b.ubah, b.gagal, b.lewat, b.batal, b.pesan.length], [true, 1, 1, 1, 0, 0, false, 200]);
    gagal(() => g.waDapodikNilaiLapor(kunci, h.id, {}), /tidak dikenali/);
    // mapel setara: nilai MTK juga mengisi mapel yang hanya ada di Dapodik
    mp.rombel[0].mapel.push({ id: 'p9', kode: '700201090', nama: 'Hitung Terapan' });
    ganti({ dpkKirimBerkas_: () => null });
    let r11 = () => g.dpmBanding_(kelas, mp.rombel, g.dpmPasangan_()).rombel[0];
    sama([r11().setara, r11().sisa.map((x) => x.kode)], [[], ['700201090']]);
    gagal(() => g.waAdminDapodikMapelSetara('SISWA', 'PKT-C', '700201090', 'MTK'), /khusus admin/);
    gagal(() => g.waAdminDapodikMapelSetara('ADM', 'PKT-C', '700201090', 'XXX'), /tidak ditemukan/);
    gagal(() => g.waAdminDapodikMapelSetara('ADM', 'PKT-C', 'abc', 'MTK'), /tidak dikenali/);
    const u = g.waAdminDapodikMapelSetara('ADM', 'PKT-C', '700201090', 'MTK').rombel[0];
    sama([u.setara.map((x) => [x.kode, x.namaSumber, x.dapodik.id, x.dapodik.rombelId].join(' ')), u.sisa, u.mapel[0].dapodik.kode], [['MTK+700201090 Matematika p9 r1'], [], '401000000'], 'pasangan utama tetap');
    sama(g.waAdminDapodikNilaiSiapkan('ADM', 'RC11', ['MTK']).mapel.length, 1, 'setara hanya ikut bila dipilih');
    const st = g.waAdminDapodikNilaiSiapkan('ADM', 'RC11', ['MTK', 'MTK+700201090']), ps = g.waDapodikNilaiAmbil(kunci);
    sama([st.nilai, ps.mapel.map((m) => [m.kode, m.pembelajaranId, m.kodeDapodik].join(' ')), ps.siswa.map((x) => x.n)], [4, ['MTK p1 401000000', 'MTK+700201090 p9 700201090'], [[0, 0], [90, 90]]]);
    g.waDapodikNilaiLapor(kunci, st.id, { mapel: [{ kode: 'MTK+700201090', baru: 2 }] });
    sama(g.waAdminDapodikNilaiBaca('ADM').RC11.baru, 2);
    g.waAdminDapodikMapelPasang('ADM', 'PKT-C', 'SEJ', '700201090');
    sama([r11().setara, r11().mapel[2].status], [[], 'cocok'], 'pasangan langsung didahulukan');
    g.waAdminDapodikMapelPasang('ADM', 'PKT-C', 'SEJ', '');
    g.waAdminDapodikMapelSetara('ADM', 'PKT-C', '700201090', '');
    sama([r11().setara, r11().sisa.length, g.izAksi_('waAdminDapodikMapelSetara')], [[], 1, 'ubah']);
    kini = 'Genap';
    sama(g.waAdminDapodikNilaiSiapkan('ADM', 'RC11', ['EKO']).nilai, 1, 'semester yang sudah lewat tetap bisa dikirim');
    pd.push({ nama: 'ANI', nisn: '91', rombel: 'C11' });
    sama(g.waAdminDapodikNilaiSiapkan('ADM', 'RC11', ['MTK']).tanpaDapodik, ['Ani', 'Cici'], 'siswa ganda di Dapodik tidak ditebak');
    sama(/dpk1_|ANI|BUDI/.test(jejak), false, 'log tanpa kunci dan nama siswa');
    sama([g.API_FLUTTER.TAMBAHAN.waDapodikNilaiAmbil, g.API_FLUTTER.TAMBAHAN.waDapodikNilaiLapor, g.izAksi_('waAdminDapodikNilaiSiapkan'), g.izAksi_('waAdminDapodikNilaiBaca')], [true, true, 'ubah', 'lihat']);
  } finally { Object.keys(asli).forEach((n) => { g[n] = asli[n]; }); props.deleteProperty(g.DPKK.PROP); props.deleteProperty(g.DPN.PROP); props.deleteProperty(g.DPM.PROP); }
});

tes('mapel vs Dapodik: cocok otomatis, pasangan diingat, kiriman tanpa mapel tidak menghapus daftar lama', () => {
  const g = konteks, asli = {}, ganti = (o) => Object.keys(o).forEach((k) => { asli[k] = g[k]; g[k] = o[k]; });
  const gagal = (f, pola) => { let e = ''; try { f(); } catch (x) { e = x.message; } if (!pola.test(e)) throw new Error('galat ' + pola + ', didapat "' + e + '"'); };
  const U = g.Utilities, uLama = { b: U.newBlob, d: U.base64Decode };
  const b64 = (o) => Buffer.from(JSON.stringify(o)).toString('base64');
  const kls = (r, prog, kode, nama) => ({ idRombel: 'R' + r, namaRombel: r, program: prog, kodeMapel: kode, namaMapel: nama, namaTutor: 'T' });
  const kelas = [kls('C10', 'PKT-C', 'MTK', 'Matematika'), kls('C10', 'PKT-C', 'EKO', 'Ekonomi'), kls('C10', 'PKT-C', 'INF', 'Informatika'), kls('C10', 'PKT-C', 'SOS', 'Sosiologi'),
    kls('C11', 'PKT-C', 'INF', 'Informatika'), kls('A4', 'PKT-A', 'PAI', 'Pendidikan Agama Islam dan Budi Pekerti')];
  const mp = { semester: '20261', rombel: [
    { id: 'x', nama: 'C 10', jenis: 'Kelas', mapel: [{ id: 'p1', kode: '401000000', nama: 'Matematika (Umum)', guru: 'Guru', jam: '2' }, { id: 'p2', kode: 700201090, nama: 'Komputer Aplikasi Perkantoran', jam: '' }, { id: 'p3', kode: '400300000', nama: 'EKONOMI', jam: 2 }] },
    { id: 'y', nama: 'C11', mapel: [] }, { id: 'z', nama: 'Pilihan 1', jenis: 'Matpel Pilihan', mapel: [] }, { nama: '' }, null] };
  let berkas = null, leger = null;
  const sis = (id, nama, rombel, status) => ({ baris: Number(id.slice(1)) + 1, id, nama, nisn: '9' + id.slice(1), nik: '', tgl: '', rombel, status });
  try {
    props.deleteProperty(g.DPKK.PROP); props.deleteProperty(g.DPM.PROP);
    U.base64Decode = (s) => Array.from(Buffer.from(s, 'base64')); U.newBlob = (b) => ({ getDataAsString: () => Buffer.from(b).toString('utf8') });
    ganti({
      catat_: () => {}, wajibAdmin_: (t) => { if (t !== 'ADM') throw new Error('Fitur ini khusus admin.'); return { id: 'U1', nama: 'Admin Uji', peran: 'Admin' }; },
      absKelas_: () => kelas, nilPeriode_: () => ({ tahun: '2026/2027', semester: 'Ganjil' }),
      dpkBacaXlsx_: () => [{ nama: 'Ani', nisn: '91', rombel: 'C10' }, { nama: 'Budi', nisn: '92', rombel: 'C11' }, { nama: 'Cici', nisn: '93', rombel: 'C10' }, { nama: 'Tamu', nisn: '999', rombel: 'C10' }],
      dpkDataSim_: () => ({ sim: [sis('W1', 'Ani', 'RC10', 'Aktif'), sis('W2', 'Budi', 'RC10', 'Aktif'), sis('W3', 'Cici', 'RC11', 'Aktif'), sis('W4', 'Dodi', 'RC10', 'Aktif'), sis('W5', 'Eka', 'RC10', 'Keluar')], rombelSim: { RC10: 'C10', RC11: 'C11' } }),
      waStafLeger: (t, q) => { leger = q; return { wb: [{ nama: 'Ani', nilai: { MTK: 80, EKO: null, INF: 0 } }, { nama: 'Budi', nilai: { MTK: 90, EKO: 70 } }] }; },
      DriveApp: { createFile: (n, isi) => (berkas = { isi, getId: () => 'F1', isTrashed: () => false, setContent: (x) => { berkas.isi = x; }, getBlob: () => ({ getDataAsString: () => berkas.isi }) }), getFileById: () => berkas },
    });
    const k = g.waAdminDapodikKunciBuat('ADM').kunci;
    ['waAdminDapodikMapelBaca', 'waAdminDapodikMapelPasang', 'waAdminDapodikMapelRinci'].forEach((f) => gagal(() => g[f]('SISWA', 'x', 'y', 'z'), /khusus admin/));
    sama(g.waAdminDapodikMapelBaca('ADM'), { ada: false, adaSiswa: false });
    sama(g.waDapodikKirim(k, 'x').rombelMapel, 0, 'alat lama tetap diterima');
    sama(g.waAdminDapodikMapelBaca('ADM'), { ada: false, adaSiswa: true });
    gagal(() => g.waDapodikKirim(k, 'x', b64({ rombel: 'a' })), /tidak bisa dibaca/);
    sama(g.waDapodikKirim(k, 'x', b64(mp)).rombelMapel, 3);
    g.waDapodikKirim(k, 'x', '');
    sama(g.waAdminDapodikTerkirim('ADM').mapelRombel, 3, 'mapel lama dipertahankan');
    let d = g.waAdminDapodikMapelBaca('ADM');
    const st = (r) => d.rombel.find((x) => x.nama === r).mapel.map((m) => m.kode + ':' + m.status).join(' ');
    sama([d.periode.semester, d.semesterBeda, d.rombel.map((r) => r.nama + r.adaDapodik), d.rombelLain.map((r) => r.nama)], ['Ganjil', '', ['A4false', 'C10true', 'C11true'], ['Pilihan 1']]);
    sama([st('C10'), st('C11'), st('A4')], ['MTK:cocok EKO:cocok INF:belum SOS:belum', 'INF:belum', 'PAI:belum']);
    sama(d.rombel[1].sisa.map((x) => x.kode), ['700201090']);
    d = g.waAdminDapodikMapelPasang('ADM', 'PKT-C', 'INF', '700201090');
    sama([st('C10'), st('C11'), d.rombel[1].sisa], ['MTK:cocok EKO:cocok INF:cocok SOS:belum', 'INF:belum', []]);
    gagal(() => g.waAdminDapodikMapelPasang('ADM', 'PKT-C', 'SOS', '700201090'), /sudah dipasangkan dengan INF/);
    gagal(() => g.waAdminDapodikMapelPasang('ADM', 'PKT-C', 'XXX', '-'), /tidak ditemukan/);
    gagal(() => g.waAdminDapodikMapelPasang('ADM', 'PKT-C', 'SOS', '<b>'), /tidak dikenali/);
    d = g.waAdminDapodikMapelPasang('ADM', 'PKT-C', 'SOS', '400300000');   // pilihan admin mengalahkan cocok otomatis
    sama([st('C10'), d.rombel[1].mapel[1].bentrok], ['MTK:cocok EKO:belum INF:cocok SOS:cocok', 'Sosiologi']);
    // tidak dikirim: per rombel, pasangan satu program tidak ikut berubah
    gagal(() => g.waAdminDapodikMapelLewati('SISWA', 'RC10', 'SOS', true), /khusus admin/);
    gagal(() => g.waAdminDapodikMapelLewati('ADM', 'RC11', 'SOS', true), /tidak ditemukan/);
    gagal(() => g.waAdminDapodikMapelPasang('ADM', 'PKT-C', 'SOS', '-'), /per rombel/);
    d = g.waAdminDapodikMapelLewati('ADM', 'RC11', 'INF', true);
    sama([st('C10'), st('C11'), d.rombel[2].mapel[0].pilihan, d.bedaNama.some((x) => x.kode === 'INF')], ['MTK:cocok EKO:belum INF:cocok SOS:cocok', 'INF:lewati', '-', true], 'C10 tidak ikut dilewati');
    d = g.waAdminDapodikMapelLewati('ADM', 'RC11', 'INF', false);
    sama([st('C11'), d.rombel[2].mapel[0].pilihan], ['INF:belum', '700201090'], 'kembali ke pasangan programnya');
    g.waAdminDapodikMapelPasang('ADM', 'PKT-C', 'SOS', '');
    d = g.waAdminDapodikMapelLewati('ADM', 'RC10', 'SOS', true);
    sama(st('C10'), 'MTK:cocok EKO:cocok INF:cocok SOS:lewati');
    const lama = g.dpmBanding_(kelas, [{ nama: 'C10', jenis: 'Kelas', mapel: [{ id: 'q', kode: '401000000', nama: 'Matematika' }] }], { 'PKT-C|MTK': '-', 'PKT-C|EKO': '-' });
    sama(lama.rombel.find((x) => x.nama === 'C10').mapel.slice(0, 2).map((x) => x.status + x.pilihan), ['cocok', 'belum'], 'pilihan lama per program diabaikan');
    const r = g.waAdminDapodikMapelRinci('ADM', 'RC10');
    sama([leger.idRombel, leger.tahun, leger.semester], ['RC10', '2026/2027', 'Ganjil']);
    sama([r.siswa, r.siswaCocok, r.siswaMasalah.map((x) => x.nama + '=' + x.sebab)], [3, 1, ['Budi=Di Dapodik rombelnya C11', 'Cici=Di TH.E-Course rombelnya C11', 'Dodi=Belum ada di Dapodik', 'Tamu=Ada di Dapodik, tidak ada di Data Induk']]);
    sama(r.nilaiKosong.map((x) => x.mapel + ':' + x.jumlah + ':' + x.nama), ['Ekonomi:1:Ani', 'Informatika:1:Budi'], 'nilai 0 bukan kosong, mapel yang dilewati tidak diperiksa');
    // mapel pilihan (rombel tersendiri "C11-...") ikut rombel induknya, termasuk saat namanya diberi spasi
    const pil = g.dpmBanding_(kelas, [{ nama: 'C11', jenis: 'Kelas', mapel: [] }, { nama: 'C11-TIK', jenis: 'Matapelajaran Pilihan', mapel: [{ id: 'q', kode: '700106100', nama: 'Informatika', jam: 5 }] },
      { nama: 'C 10 - EKO', jenis: 'Matapelajaran Pilihan', mapel: [{ id: 'r', kode: '401250100', nama: 'Ekonomi' }] }, { nama: 'C11-X', jenis: 'Kelas', mapel: [] }], {});
    const c11 = pil.rombel.find((r) => r.nama === 'C11').mapel[0];
    sama([c11.status, c11.dapodik.rombel, c11.dapodik.id, pil.rombel.find((r) => r.nama === 'C10').adaDapodik, pil.rombelLain.map((r) => r.nama)], ['cocok', 'C11-TIK', 'q', false, ['C 10 - EKO', 'C11-X']]);
    // acuan & penyamaan nama
    g.waAdminDapodikMapelLewati('ADM', 'RC10', 'SOS', false);
    d = g.waAdminDapodikMapelBaca('ADM');
    sama(d.acuan.length, 19, '17 tetap + 2 mapel baru dari kiriman');
    sama(d.bedaNama.map((x) => [x.kode, x.namaDapodik, x.aman, x.sebab].join('|')), ['EKO|EKONOMI|true|', 'MTK|Matematika (Umum)|true|', 'INF|Komputer Aplikasi Perkantoran|false|sambungan']);
    const simpan = []; ganti({ indSimpanInti_: (p, t, x) => { simpan.push([t, x._id, x['NAMA MAPEL']]); kelas.forEach((k) => { if (k.kodeMapel === x._id) k.namaMapel = x['NAMA MAPEL']; }); } });
    gagal(() => g.waAdminDapodikMapelSamakan('SISWA', ['MTK']), /khusus admin/);
    gagal(() => g.waAdminDapodikMapelSamakan('ADM', ['INF', 'PAI']), /Tidak ada nama/);
    d = g.waAdminDapodikMapelSamakan('ADM', ['MTK', 'INF']);
    sama([simpan, d.disamakan, d.bedaNama.map((x) => x.kode)], [[['mapel', 'MTK', 'Matematika (Umum)']], 1, ['EKO', 'INF']]);
    sama(st('C10').slice(0, 9), 'MTK:cocok');
    Object.keys(g.DPM.KODE).forEach((k) => { if (!g.DPM.NAMA[g.DPM.KODE[k]]) throw new Error('tanpa nama resmi: ' + k); });
    sama([g.izAksi_('waAdminDapodikMapelSamakan'), g.memoBolehFn_('waAdminDapodikMapelSamakan'), g.PERF.TANPA_HAPUS.waAdminDapodikMapelSamakan], ['ubah', false, undefined], 'dijalankan sebagai fungsi tulis');
    g.waStafLeger = () => { throw new Error('belum berjalan'); };
    sama(g.waAdminDapodikMapelRinci('ADM', 'RC10').galatNilai, 'belum berjalan');
    gagal(() => g.waAdminDapodikMapelRinci('ADM', 'R-LAIN'), /tidak ditemukan/);
    g.nilPeriode_ = () => ({ tahun: '2026/2027', semester: 'Genap' });
    sama(g.waAdminDapodikMapelBaca('ADM').semesterBeda, 'Genap 2026/2027');
    sama([g.izAksi_('waAdminDapodikMapelBaca'), g.izAksi_('waAdminDapodikMapelRinci'), g.izAksi_('waAdminDapodikMapelPasang'), g.izAksi_('waAdminDapodikMapelLewati')], ['lihat', 'lihat', 'ubah', 'ubah']);
  } finally {
    Object.keys(asli).forEach((n) => { g[n] = asli[n]; }); U.newBlob = uLama.b; U.base64Decode = uLama.d; props.deleteProperty(g.DPKK.PROP); props.deleteProperty(g.DPM.PROP);
  }
});

// v1.180.0: leger per rombel ikut disalin ke Supabase oleh putaran salinan nilai (NilaiSupabase.gs)
tes('nsbData_: leger tiap rombel sama persis dengan waStafLeger, rekap kelas hanya dihitung sekali', () => {
  const asli = {}, ganti = (o) => Object.keys(o).forEach((k) => { asli[k] = g[k]; g[k] = o[k]; });
  const wb = { R1: [{ id: 'W1', nisn: '1', nama: 'Budi' }, { id: 'W2', nisn: '2', nama: 'Ani' }, { id: 'W3', nisn: '3', nama: 'Cici' }], R2: [{ id: 'W4', nisn: '4', nama: 'Dodi' }] };
  const nilai = { 'W1|IPA': 80, 'W1|MTK': 60, 'W2|IPA': 90, 'W2|MTK': 90, 'W4|IPA': 75 };
  const kelas = [['R1', 'IPA'], ['R1', 'MTK'], ['R2', 'IPA']].map(([r, m]) => ({ idRombel: r, namaRombel: 'Kelas ' + r, program: 'B', kodeMapel: m, namaMapel: m, namaTutor: 'T' }));
  let ktx = 0, rekap = 0, lembaga = 0, rusak = '';
  try {
    ganti({
      nsbStafDaftar_: () => [{ id: 'ADM' }, { id: 'WALI' }, { id: 'TU' }],
      nilKelasData_: (p) => {
        if (p.id === 'TU') throw new Error('tidak berhak');
        const tutor = p.id === 'WALI';
        return { kelas: tutor ? [kelas[0]] : kelas, rombelRapor: (tutor ? ['R1'] : ['R1', 'R2', 'R3']).map((id) => ({ id })), peran: { tutor, lihatSemua: !tutor } };
      },
      nilRekapData_: (p, q) => { const kr = q.idRombel + '|' + q.kodeMapel, m = g.NSB_MEMO_; if (!m.k) m.k = g.nilKtx_({}); if (!m.rk[kr]) m.rk[kr] = g.nilRekapKelas_(m.k, q); return { wb: m.rk[kr] }; },
      nilKtx_: () => { ktx++; return { at: { kkm: 70 }, wb: {}, rekapHadir: { W1: { Hadir: 3, Izin: 0, Sakit: 1, Alpa: 0 } } }; },
      nilRekapKelas_: (k, kl) => { rekap++; return wb[kl.idRombel].map((w) => { const n = nilai[w.id + '|' + kl.kodeMapel]; return { idWb: w.id, akhir: n === undefined ? null : n, predikat: n ? 'B' : '', tuntas: n >= 70 }; }); },
      nilWbRombelK_: (k, id) => wb[id],
      nilKelasRapor_: (id) => { if (id === rusak) throw new Error('rusak'); return kelas.filter((k) => k.idRombel === id); },
      nilPeriode_: () => ({ tahun: '2026/2027', semester: 'Ganjil', smt: 1 }),
      nilLembaga_: () => { lembaga++; return { nama: 'PKBM' }; },
      nilWaliPeta_: () => ({ R1: 'T1' }), absPetaTutor_: () => ({ T1: { nama: 'Wali Satu' } }),
      ubPetaSiswa_: () => ({}), ubPetaUnit_: () => ({ U1: { nama: 'Pusat' } }), ubUnitEf_: () => 'U1',
    });
    const d = g.nsbData_();
    sama([ktx, rekap, lembaga], [1, 3, 1], 'tanpa hitungan tambahan');
    sama(Object.keys(d).filter((k) => /^leger:/.test(k)), ['leger:R1', 'leger:R2'], 'rombel tanpa mapel dilewati');
    sama(g.NSB_MEMO_, null);
    ['R1', 'R2'].forEach((id) => sama(d['leger:' + id], g.nilLegerUnit_(g.nilLegerKini_(id, { idRombel: id })), 'sama dengan jalur Apps Script'));
    const b = d['leger:R1'];
    sama(b.wb.map((w) => [w.nama, w.rata, w.peringkat, w.belumTuntas, w.unit]), [['Ani', 90, 1, 0, 'U1'], ['Budi', 70, 2, 1, 'U1'], ['Cici', null, undefined, 0, 'U1']]);
    sama([b.wali.nama, b.wb[1].kehadiran.Hadir], ['Wali Satu', 3]);
    rusak = 'R1';
    sama(Object.keys(g.nsbData_()).filter((k) => /^leger:|^kelas:/.test(k)), ['kelas:ADM', 'kelas:WALI', 'leger:R2'], 'satu rombel galat tidak menggagalkan yang lain');
  } finally { Object.keys(asli).forEach((k) => { g[k] = asli[k]; }); }
  const kotor = (f) => g.NSB.POLA_DOMAIN.test(f) && g.NSB.POLA_TULIS.test(f);
  sama(['waStafNilaiInput', 'waStafNilaiLegerTerapkan', 'waStafDiskusiSimpanNilai', 'waStafDiskusiRombelTerapkan', 'waAdminOfflineTerapkan', 'waAdminDapodikTerapkan', 'waStafKenaikanSimpan'].filter((f) => !kotor(f)), []);
  sama(['waStafLeger', 'waStafNilaiRekap', 'waAdminDapodikPratinjau', 'waStafKenaikanDaftar', 'waStafDiskusiJawaban'].filter(kotor), []);
});

tes('Masuk Google lewat tiket: kunci hanya dari Script Properties, kunci lama ditolak', () => {
  const kunci = 'kunci-uji-'.repeat(5), nama = ['ssoCariDiSim_', 'pastikanSheetPeran_', 'ssoSelaraskan_', 'ssoSelarasEnroll_', 'mtAktif_', 'stafTandaBaru_', 'catat_'], asli = {};
  nama.forEach((k) => { asli[k] = g[k]; });
  const U = g.Utilities, uji = { newBlob: U.newBlob, base64DecodeWebSafe: U.base64DecodeWebSafe }, sidik = g.SSO.SIDIK_LAMA;
  let token = 0, no = 0;
  const tiket = (k, umur, nonce) => {
    const isi = ['admin@contoh.id', Date.now() + umur, nonce || 'n' + (++no)].join('|');
    return U.base64EncodeWebSafe(Buffer.from(isi)) + '.' + U.base64EncodeWebSafe(U.computeHmacSha256Signature(isi, k));
  };
  const masuk = (t) => g.waStafMasukSso(t).sukses;
  try {
    U.base64DecodeWebSafe = (t) => Buffer.from(t, 'base64url');
    U.newBlob = (b) => ({ getDataAsString: () => Buffer.from(b).toString('utf8') });
    Object.assign(g, { ssoCariDiSim_: () => ({ nama: 'Admin', peran: 'Admin' }), pastikanSheetPeran_: () => {}, ssoSelarasEnroll_: () => 0, mtAktif_: () => false, catat_: () => {},
      ssoSelaraskan_: () => ({ id: 'A1', nama: 'Admin', peran: 'Admin', status: 'Aktif' }), stafTandaBaru_: () => 'T' + (++token) });
    props.deleteProperty('SSO_RAHASIA');
    sama([masuk(tiket('', 60000)), masuk(tiket(kunci, 60000))], [false, false], 'belum diisi = mati');
    props.setProperty('SSO_RAHASIA', 'pendek');
    sama(masuk(tiket('pendek', 60000)), false, 'kunci pendek ditolak');
    props.setProperty('SSO_RAHASIA', kunci);
    g.SSO.SIDIK_LAMA = g.sha256_(kunci);
    sama(masuk(tiket(kunci, 60000)), false, 'kunci lama yang terbuka ditolak');
    g.SSO.SIDIK_LAMA = sidik;
    sama(token, 0, 'belum ada sesi dibuat');
    const sah = tiket(kunci, 120000);
    sama(masuk(sah), true, 'tiket sah');
    sama(masuk(sah), false, 'tiket hanya sekali pakai');
    sama([masuk(tiket('x'.repeat(48), 60000)), masuk(tiket(kunci, -1)), masuk(tiket(kunci, 3600000)), masuk(sah.slice(0, -2)), masuk('')], [false, false, false, false, false], 'palsu, kedaluwarsa, terlalu lama, terpotong, kosong');
    sama(token, 1);
    sama(berkas.filter((b) => /SSO_RAHASIA\s*=\s*['"]/.test(fs.readFileSync(path.join(dir, b), 'utf8'))), [], 'kunci tidak boleh tertulis di kode');
  } finally {
    nama.forEach((k) => { g[k] = asli[k]; }); Object.assign(U, uji); g.SSO.SIDIK_LAMA = sidik; props.deleteProperty('SSO_RAHASIA');
  }
});

tes('waNotifDaftar: mengulang dengan kunci usulan yang sama tidak menambah baris perangkat', () => {
  const nama = ['bcSheet_', 'stafDariToken_', 'siswaDariSesi_', 'bcPeranKini_', 'pinPengingat_', 'ntProfilKirim_'], asli = {};
  nama.forEach((k) => { asli[k] = g[k]; });
  const baris = [g.BC.H_PR.slice()], salin = [];
  const sh = {
    getLastRow: () => baris.length,
    getRange: (r, c, n, m) => ({
      setNumberFormat() {}, setValues: (v) => { v.forEach((x, i) => { baris[r - 1 + i] = x.slice(); }); },
      getValues: () => baris.slice(r - 1, r - 1 + n).map((x) => x.slice(c - 1, c - 1 + m)),
      createTextFinder: (t) => ({ matchEntireCell: () => ({ findNext: () => { const i = baris.findIndex((x) => x[0] === t); return i < 0 ? null : { getRow: () => i + 1 }; } }) }),
    }),
  };
  try {
    Object.assign(g, { bcSheet_: () => sh, bcPeranKini_: (a) => a, pinPengingat_: () => null, ntProfilKirim_: (k, a, p, paksa) => { salin.push([k, paksa]); },
      stafDariToken_: (t) => ({ id: t, nama: 'Staf ' + t, peran: 'Tutor' }), siswaDariSesi_: () => ({ nama: 'Siswa Uji', idRombel: 'R1' }) });
    const u = 'ab'.repeat(32);
    sama([g.waNotifDaftar('staf', 'S1', 'web', u).kunci, g.waNotifDaftar('staf', 'S1', 'web', u).kunci, baris.length], [u, u, 2], 'diulang = satu baris');
    sama(salin, [[u, true], [u, true]], 'profil disalin supaya nt_cek mengenalinya');
    const lain = g.waNotifDaftar('staf', 'S2', 'web', u).kunci;
    sama([lain !== u, lain.length, baris.length], [true, 64, 3], 'kunci milik akun lain tidak dipakai');
    const w = 'cd'.repeat(32);
    sama([g.waNotifDaftar('siswa', 'x', 'android', w).kunci, g.waNotifDaftar('siswa', 'x', 'android', w).kunci, baris.length], [w, w, 4], 'siswa');
    salin.length = 0;
    ['', undefined, 'pendek', 'Z'.repeat(64)].forEach((x) => sama(/^[0-9a-f]{64}$/.test(g.waNotifDaftar('staf', 'S1', 'web', x).kunci), true, 'aplikasi lama'));
    sama([baris.length, salin.length], [8, 0], 'aplikasi lama tetap seperti semula');
  } finally { nama.forEach((k) => { g[k] = asli[k]; }); }
});

tes('cover & biodata per unit: siswa aktif lintas rombel, hanya Admin & KS', () => {
  const nama = ['stafDariToken_', 'keuWbSemua_', 'ubUnit_', 'ubPetaSiswa_'], asli = {};
  nama.forEach((k) => { asli[k] = g[k]; });
  let orang = { id: 'A', peran: 'Admin' };
  const wb = (id, nm, r, aktif = true) => ({ id, nisn: 'N' + id, nama: nm, idRombel: 'R' + r, namaRombel: r, program: '', aktif });
  try {
    Object.assign(g, { stafDariToken_: () => orang,
      ubUnit_: () => [{ id: 'U2', nama: 'Losari', aktif: true }, { id: 'U1', nama: 'Sampiran', aktif: true, utama: true }, { id: 'U3', nama: 'Kosong', aktif: true }],
      ubPetaSiswa_: () => ({ 1: { unit: 'U2' }, 2: { unit: 'U2' }, 3: { unit: 'U2' }, 5: { unit: 'U2' } }),
      keuWbSemua_: () => [wb('1', 'Zaki', 'C10'), wb('2', 'Budi', 'B9'), wb('3', 'Ani', 'C10'), wb('4', 'Tanpa Label', 'B9'), wb('5', 'Keluar', 'B9', false)] });
    const r = g.waStafRaporUnitDaftar('T');
    sama(r.unit, [{ id: 'U2', nama: 'Losari', jumlah: 3 }, { id: 'U1', nama: 'Sampiran', jumlah: 1 }], 'unit yang punya siswa');
    sama(r.siswa.filter((s) => s.unit === 'U2').map((s) => s.idWb), ['2', '3', '1'], 'urut rombel lalu nama, tanpa yang nonaktif');
    sama(r.siswa.filter((s) => s.unit === 'U1').map((s) => s.idWb), ['4'], 'tanpa label = unit utama');
    orang = { id: 'K', peran: 'Kepala Sekolah' }; sama(g.waStafRaporUnitDaftar('T').siswa.length, 4, 'KS');
    ['Tutor', 'Front Office', 'Dinas Pendidikan', 'Koordinator Unit'].forEach((p) => {
      orang = { id: 'X', peran: p }; let galat = ''; try { g.waStafRaporUnitDaftar('T'); } catch (e) { galat = e.message; }
      sama(/hanya untuk Admin/.test(galat), true, p);
    });
    sama([g.izFitur_('waStafRaporUnitDaftar'), g.izAksi_('waStafRaporUnitDaftar')], ['nilaiRapor', 'lihat'], 'izin');
  } finally { nama.forEach((k) => { g[k] = asli[k]; }); }
});

tes('cap & ttd KS: HTML dari aplikasi hanya dicap untuk staf berizin, siswa tidak pernah', () => {
  const nama = ['tksGambar_', 'nilLembaga_', 'getIdentitasSekolah_', 'catat_', 'stafDariToken_', 'siswaDariSesi_', 'izData_'], asli = {};
  nama.forEach((k) => { asli[k] = g[k]; });
  const U = g.Utilities, blob = U.newBlob; let orang = null, pdf = '', log = [];
  const dok = '<html><head><style>b{color:red}</style></head><body><p>Surat Keterangan Uji Coba Panjang</p>' + g.ttdKsNama_('<b><u>Kepala Uji, S.Pd</u></b>') + '</body></html>';
  const cetak = (p) => { orang = p; pdf = ''; const r = g.waStafHtmlPdf('T', dok); return [r.tanpaCap, /class="tks-cap"/.test(pdf), /Kepala Uji/.test(pdf), /data-ttdks/.test(pdf)]; };
  const dicap = [false, true, true, false], kosong = [true, false, true, false];
  try {
    Object.assign(g, { tksGambar_: () => ({ cap: 'QQ==', ttd: '', capU: { w: 100, h: 100 } }), nilLembaga_: () => ({ kepala: 'Kepala Uji, S.Pd' }), getIdentitasSekolah_: () => ({}),
      catat_: (...a) => { log.push(a); }, stafDariToken_: () => orang, siswaDariSesi_: () => ({}), izData_: () => ({ peran: {}, izin: {} }) });
    U.newBlob = (h) => { pdf = h; return { getAs: () => ({ getBytes: () => [1] }) }; };
    ['Admin', 'Superadmin', 'Kepala Sekolah'].forEach((r) => sama(cetak({ id: 'X', nama: 'N', peran: r }), dicap, r));
    sama([log.length, log[0][3], /^surat keterangan uji coba panjang kepala uji, s\.pd · sidik [0-9a-f]{12}$/.test(log[0][4])], [3, 'Cetak dengan cap & ttd KS', true], 'tercatat');
    ['Tutor', 'Koordinator Kurikulum', 'Front Office', 'Bendahara', 'Koordinator Unit', 'Dinas Pendidikan'].forEach((r) => sama(cetak({ id: 'X', nama: 'N', peran: r }), kosong, r));
    sama(cetak({ id: 'X', nama: 'N', peran: 'Kepala Sekolah', peranDasarAsli: 'Tutor', peranKustom: 'Tutor' }), kosong, 'peran pelaksana tidak dihitung');
    sama(cetak({ id: 'X', nama: 'N', peran: 'Tutor', peranKustom: '', peranUtama: 'Admin' }), kosong, 'mode Tutor');
    sama(log.length, 3, 'tanpa cap tidak dicatat');
    g.izData_ = () => ({ peran: { 'wali kelas': { nama: 'Wali Kelas', dasar: 'Tutor', status: 'Aktif' } }, izin: { 'Wali Kelas': { capKs: 'ubah' }, 'Bendahara': { capKs: 'lihat' }, 'Dinas Pendidikan': { capKs: 'ubah' }, 'Kepala Sekolah': { capKs: 'tidak' } } });
    sama(cetak({ id: 'X', nama: 'N', peran: 'Tutor', peranKustom: 'Wali Kelas' }), dicap, 'diberi izin');
    sama(cetak({ id: 'X', nama: 'N', peran: 'Tutor' }), kosong, 'Tutor biasa tetap tidak');
    sama([cetak({ peran: 'Bendahara' }), cetak({ peran: 'Dinas Pendidikan' }), cetak({ peran: 'Kepala Sekolah' })], [kosong, kosong, kosong], 'lihat tidak cukup, Dinas tidak bisa, izin bisa dicabut');
    pdf = ''; g.waSiswaHtmlPdf('S', dok);
    sama([/tks-cap/.test(pdf), /data-ttdks/.test(pdf), /Kepala Uji/.test(pdf)], [false, false, true], 'siswa');
    orang = { peran: 'Tutor' }; sama(g.waStafHtmlPdf('T', '<p>dokumen biasa tanpa tanda tangan kepala sekolah</p>').tanpaCap, false, 'dokumen tanpa penanda');
    const langsung = berkas.filter((b) => /^function wa\w+\([^)]*\bhtml\b[^)]*\)[^]*?^}/gm.test(fs.readFileSync(path.join(dir, b), 'utf8'))
      && (fs.readFileSync(path.join(dir, b), 'utf8').match(/^function wa\w+\([^)]*\bhtml\b[^)]*\)[^]*?^}/gm) || []).some((f) => /ttdKsSisip_\(/.test(f)));
    sama(langsung, [], 'fungsi publik penerima html tidak boleh memakai ttdKsSisip_ langsung');
  } finally { nama.forEach((k) => { g[k] = asli[k]; }); U.newBlob = blob; }
});

tes('satu email satu akun: ditolak bila milik orang lain, data lama dan orang yang sama tetap boleh', () => {
  const nama = ['profilSheet_', 'getSheetData', 'bacaPengguna_', 'ssoCariDiSim_', 'absBaca_', 'pdmBaca_', 'siswaDariSesi_', 'profilTulis_', 'profilSiswaData_', 'profilBarisSiswa_',
    'mtrBaca_', 'getSheet', 'catat_', 'brsKotor_', 'apoKirim_', 'apoPeriksa_', 'indSkema_', 'indPastikanKolom_', 'indSegarkan_', 'wbuOleh_', 'in2Oleh_'], asli = {};
  nama.forEach((k) => { asli[k] = g[k]; });
  const profil = [['S|A4|umar sidik', 'Siswa', 'UMAR SIDIK', 'baru@x.id'], ['S|A2|sudah pindah', 'Siswa', 'Sudah Pindah', 'basi@x.id'], ['P|U1', 'Tutor', 'Patimah', 'Guru@x.id']];
  const siswa = [['h'], ['A4', 'Umar Sidik', '2009-01-02', '', 'lama@x.id'], ['A4', 'Ikman', '2008-01-01', '', 'dua@x.id'], ['A4', 'Deka', '', '', 'Bersama@x.id'], ['A4', 'Budi', '', '', '0812']];
  const wb = [['NAMA WB', 'EMAIL', 'ID WB'], ['UMAR SIDIK', 'lama@x.id', 'W1'], ['BUDI', 'budi@x.id', 'W2'], ['TINA', 'bersama@x.id', 'W3']];
  let tulis = 0, kirim = 0, baris = 0;
  try {
    Object.assign(g, { profilSheet_: () => ({ getLastRow: () => profil.length + 1, getRange: () => ({ getValues: () => profil }) }), getSheetData: () => siswa,
      bacaPengguna_: () => [{ id: 'U1', nama: 'Patimah', hp: '' }, { id: 'U2', nama: 'Ikman', hp: 'ikman@x.id' }],
      ssoCariDiSim_: (e) => (e === 'tutor@x.id' ? { nama: 'Sari, S.Pd', peran: 'Tutor' } : null), mtrBaca_: () => [{ ID: 'M1', NAMA: 'Mitra A', EMAIL: 'Mitra@x.id', STATUS: 'Aktif' }, { ID: 'M2', NAMA: 'Mitra B', EMAIL: 'gagal@x.id', STATUS: 'Ditolak' }],
      absBaca_: (tab) => (tab === 'TUTOR' ? { v: [['NAMA TUTOR', 'EMAIL'], ['Rina, S.Pd', 'rina@x.id']], h: { 'NAMA TUTOR': 0, EMAIL: 1 } } : { v: wb, h: { 'NAMA WB': 0, EMAIL: 1, 'ID WB': 2 }, sh: { appendRow: () => { baris++; }, getRange: () => ({ setValues: () => { baris++; } }) } }),
      pdmBaca_: () => [{ NAMA: 'Calon Satu', EMAIL: 'calon@x.id', STATUS: 'Menunggu' }, { NAMA: 'Calon Dua', EMAIL: 'tolak@x.id', STATUS: 'Ditolak' }] });
    const milik = (e, d) => { const p = g.eutPemilik_(e, d); return p ? p.nama : ''; }, S = (nama, tgl) => ({ jenis: 'siswa', nama, tgl }), T = (nama, id) => ({ jenis: 'staf', nama, id });
    ['siswa', 'staf', 'mitra'].forEach((jenis) => sama(['BARU@x.id ', 'bersama@x.id', 'guru@x.id', 'ikman@x.id', 'tutor@x.id', 'rina@x.id', 'mitra@x.id', 'budi@x.id', 'calon@x.id'].map((e) => milik(e, { jenis, nama: 'Lain' })),
      ['Umar Sidik', 'Deka', 'Patimah', 'Ikman', 'Sari, S.Pd', 'Rina, S.Pd', 'Mitra A', 'BUDI', 'Calon Satu'], 'milik akun lain: ' + jenis));
    sama([milik('baru@x.id', S('UMAR  SIDIK')), milik('baru@x.id', S('Umar Sidik', '2009-01-02')), milik('budi@x.id', S('Budi')), milik('calon@x.id', S('calon satu')), milik('guru@x.id', T('Patimah', 'U1')), milik('ikman@x.id', T('Ikman, S.Pd')),
      milik('tutor@x.id', T(['', 'Sari'])), milik('rina@x.id', T('Rina')), milik('mitra@x.id', { jenis: 'mitra', id: 'M1' })], ['', '', '', '', '', '', '', '', ''], 'akun yang sama');
    sama([milik('ikman@x.id', S('Ikman')), milik('dua@x.id', T('Ikman', 'U2')), milik('mitra@x.id', T('Mitra A')), milik('budi@x.id', T('Budi')), milik('guru@x.id', T('Patimah', 'U9')), milik('baru@x.id', S('Umar Sidik', '2010-05-05'))],
      ['Ikman', 'Ikman', 'Mitra A', 'BUDI', 'Patimah', 'Umar Sidik'], 'orang/nama sama tetapi akun berbeda');
    sama([milik('lama@x.id', S('Lain')), milik('basi@x.id', S('Lain')), milik('tolak@x.id', S('Lain')), milik('gagal@x.id', S('Lain')), milik('bebas@x.id', S('Lain')), milik('', S('Lain')), milik('0812', S('Lain'))], ['', '', '', '', '', '', ''], 'bebas dipakai');
    const galat = (f) => { try { f(); return ''; } catch (e) { return e.message; } };
    sama(galat(() => g.eutPastikan_('Bersama@x.id', 'bersama@x.id', S('Lain'))), '', 'email lama tidak berubah');
    sama([/Deka/.test(galat(() => g.eutPastikan_('bersama@x.id', '', S('Lain'), true))), galat(() => g.eutPastikan_('bersama@x.id', '', S('Lain')))], [true, g.EUT.PESAN], 'nama hanya untuk admin');
    // jalur siswa
    Object.assign(g, { siswaDariSesi_: () => ({ nama: 'Budi', idRombel: 'A4' }), profilSiswaData_: () => ({ email: 'guru@x.id' }), profilBarisSiswa_: () => [], getSheet: () => ({}), catat_: () => {}, brsKotor_: () => {},
      profilTulis_: (k, j, n, d) => { tulis++; return d; }, apoKirim_: () => { kirim++; return { sukses: true }; }, apoPeriksa_: () => ({ d: { nama: 'Budi', idRombel: 'A4', email: 'bersama@x.id' } }) });
    sama([galat(() => g.waProfilSiswaSimpan('T', { email: 'bersama@x.id' })), tulis], [g.EUT.PESAN, 0], 'ubah profil ditolak');
    sama([g.waProfilSiswaSimpan('T', { email: 'guru@x.id', hp: '081234567890' }).sukses, tulis], [true, 1], 'ganti HP saja tetap bisa');
    sama([g.waSiswaEmailKirim('T', 'bersama@x.id').sukses, kirim, g.waSiswaEmailKirim('T', 'bebas@x.id').sukses, kirim], [false, 0, true, 1], 'kirim kode');
    sama([g.waSiswaEmailVerifikasi('T', 's', '1').sukses, tulis], [false, 1], 'verifikasi');
    // jalur Admin (Data Induk)
    Object.assign(g, { indSkema_: () => ({ tab: 'WARGA BELAJAR', kunci: 'ID WB', label: 'NAMA WB', judul: 'WB', wajib: [] }), indPastikanKolom_: () => {}, indSegarkan_: () => ({}), wbuOleh_: () => {}, in2Oleh_: () => {} });
    const simpan = (d) => galat(() => g.indSimpanInti_({ nama: 'Adm', peran: 'Admin' }, 'wb', d));
    sama([/sudah dipakai Deka/.test(simpan({ _id: 'W2', EMAIL: 'bersama@x.id' })), /sudah dipakai Deka/.test(simpan({ 'NAMA WB': 'Baru', EMAIL: 'bersama@x.id' })), baris], [true, true, 0], 'Data Induk ditolak');
    sama([simpan({ _id: 'W3', 'NAMA WB': 'TINA A', EMAIL: 'bersama@x.id' }), simpan({ _id: 'W2', EMAIL: 'bebas@x.id' }), simpan({ _id: 'W2', EMAIL: '' }), baris], ['', '', '', 3], 'Data Induk diterima');
  } finally { nama.forEach((k) => { g[k] = asli[k]; }); }
});

// v1.194.0: fungsi siswa lama hanya menerima tanda masuk milik siswa yang disebut
tes('jaga siswa: tanda sah/habis/palsu/milik siswa lain, mode catat dan mode wajib, ujian berkode akses tidak terputus', () => {
  const nama = ['bljKunci_', 'opsCatat_', 'opsSimpan_', 'riwayatCache_', 'taDibukaUntuk_', '__API_SIS', '__API_FN', '__API_V', '__INTIP', 'HtmlService', 'mtAktif_', 'pastikanSemuaSheetAda'], asli = {};
  nama.forEach((k) => { asli[k] = g[k]; });
  const blobAsli = Utilities.newBlob, wajibAsli = g.SJG.WAJIB, catat = [];
  const galat = (f) => { try { f(); return ''; } catch (e) { return String(e.message); } };
  try {
    Utilities.newBlob = (x) => { const b = Buffer.from(x); return { getBytes: () => Array.from(b).map((n) => (n > 127 ? n - 256 : n)), getDataAsString: () => b.toString('utf8') }; };
    Object.assign(g, { bljKunci_: () => 'kunci-uji', opsCatat_: (s, f, ms, k) => { catat.push(f + '|' + k); }, opsSimpan_: () => { catat.push('simpan'); },
      riwayatCache_: () => ({}), taDibukaUntuk_: () => [], __API_FN: 'x', __API_V: '1.194.0', __INTIP: false });
    const ani = g.bljTanda_('Ani Ñ', 'R1'), sesi = 'S'.repeat(72);
    cache.put('sis_' + sesi, JSON.stringify({ nama: 'Ani Ñ', idRombel: 'R1' }));
    const habis = (() => { const p = 'v2.' + (Date.now() - 1000) + '.' + ani.split('.').slice(2, 4).join('.'); return p + '.' + g.bljHex_(Utilities.computeHmacSha256Signature(p, 'kunci-uji')); })();
    const h = (sis, n, r) => { g.__API_SIS = sis; return g.sjgHasil_(n, r); };
    sama([h({ t: ani }, 'ani  ñ', 'R1'), h({ s: sesi }, 'Ani Ñ', 'R1'), h({ t: habis, s: sesi }, 'Ani Ñ', 'R1'), h({ t: ani }, undefined)], ['ok', 'ok', 'ok', 'ok'], 'sah');
    sama([h({ t: ani }, 'Budi', 'R1'), h({ s: sesi }, 'Ani Ñ', 'R2'), h({ t: ani }, '', 'R1')], ['beda', 'beda', 'beda'], 'milik siswa lain');
    sama([h({ t: habis }, 'Ani Ñ', 'R1'), h({ t: ani.slice(0, -1) + (ani.endsWith('0') ? '1' : '0') }, 'Ani Ñ', 'R1'), h({ s: '', t: '' }, 'Ani Ñ', 'R1'), h({ s: 'S'.repeat(50) }, 'Ani Ñ', 'R1')], Array(4).fill('basi'), 'habis / palsu');
    sama([h(null, 'Ani Ñ', 'R1'), h('teks', 'Ani Ñ', 'R1')], ['kosong', 'kosong'], 'tanpa tanda');
    // mode catat: tidak menolak
    g.SJG.WAJIB = false; g.__API_SIS = null; catat.length = 0;
    sama([typeof g.waGetRiwayatJawaban('MP1', 'Ani Ñ'), catat], ['object', ['waGetRiwayatJawaban|sjg:kosong v1.194.0']], 'mode catat');
    g.__API_FN = ''; g.__API_V = ''; catat.length = 0; g.sjgPeriksa_('waGetMateri');
    sama(catat, ['waGetMateri|sjg:kosong vweb', 'simpan'], 'halaman web lama tercatat');
    // mode wajib
    g.SJG.WAJIB = true; g.__API_FN = 'x';
    const baca = (sis, n) => galat(() => { g.__API_SIS = sis; g.waGetRiwayatJawaban('MP1', n); });
    sama([baca({ t: ani }, 'Ani Ñ'), baca({ t: ani }, 'Budi'), baca({ t: habis }, 'Ani Ñ'), /versi lama/.test(baca(null, 'Ani Ñ'))], ['', 'SESI_HABIS', 'SESI_HABIS', true], 'mode wajib');
    g.__API_SIS = null;
    sama(Object.keys(g.SJG.KODE_AKSES).map((f) => galat(() => g.sjgPeriksa_(f, 'Ani Ñ', 'R1'))), ['', '', '', ''], 'ujian berkode akses tidak terputus');
    g.__INTIP = { jenis: 'siswa' };
    sama(baca(null, 'Ani Ñ'), '', 'mode lihat');
    g.__INTIP = false;
    let isi = ''; const keluar = { setTitle: () => keluar, addMetaTag: () => keluar, isi: () => isi };
    Object.assign(g, { mtAktif_: () => false, pastikanSemuaSheetAda: () => {}, HtmlService: { createHtmlOutput: (x) => { isi = x; return keluar; }, createTemplateFromFile: () => { throw new Error('halaman lama terbuka'); } } });
    g.doGet({ parameter: {} });
    sama(/href="https:\/\/pkbm-tunasharapan\.github\.io\/elearning-pkbmth\/"/.test(isi), true, 'halaman lama diarahkan');
  } finally { nama.forEach((k) => { g[k] = asli[k]; }); g.SJG.WAJIB = wajibAsli; Utilities.newBlob = blobAsli; }
});
tes('jaga siswa: daftar di aplikasi sama dengan fungsi yang memeriksa di server', () => {
  const src = berkas.map((f) => fs.readFileSync(path.join(dir, f), 'utf8')).join('\n').replace(/\r/g, '');
  const server = [...src.matchAll(/function (wa\w+)\([^)]*\) \{\n(?:  payload = payload \|\| \{\};\n)?  sjgPeriksa_\('(wa\w+)'/g)];
  server.forEach((m) => sama(m[1], m[2], 'nama fungsi'));
  sama(server.length, (src.match(/^  sjgPeriksa_\(/gm) || []).length, 'semua di baris pertama');
  const blok = /fnTandaSiswa = \{([^}]*)\}/.exec(fs.readFileSync(path.join(akar, 'lib', 'api.dart'), 'utf8'))[1];
  const app = [...blok.matchAll(/'(wa\w+)'/g)].map((m) => m[1]);
  // waKirimChat & waPollRombel hanya dipakai halaman web lama
  sama(server.map((m) => m[1]).filter((f) => f !== 'waKirimChat' && f !== 'waPollRombel').sort(), app.sort());
});
tes('v1.195.1 bljRpcBaca_: HTTP 5xx diulang sekali, jawaban lain tidak; hanya dipakai RPC pembaca', () => {
  const asli = g.bljRpc_, tidur = Utilities.sleep;
  try {
    let n = 0, urut = []; Utilities.sleep = () => {};
    g.bljRpc_ = () => ({ kode: urut[Math.min(n++, urut.length - 1)] });
    const jalan = (u) => { n = 0; urut = u; return [g.bljRpcBaca_('x', {}).kode, n]; };
    sama([jalan([500, 200]), jalan([200]), jalan([500, 500, 200]), jalan([401]), jalan([0])], [[200, 2], [200, 1], [500, 2], [401, 1], [0, 1]]);
    const src = berkas.map((f) => fs.readFileSync(path.join(dir, f), 'utf8')).join('\n');
    sama([...new Set([...src.matchAll(/bljRpcBaca_\('(\w+)'/g)].map((m) => m[1]))].sort(), ['induk2_semua', 'nl_diskusi']);
  } finally { g.bljRpc_ = asli; Utilities.sleep = tidur; }
});
tes('v1.200.2 nilIkutRombel_: nilai semester berjalan ikut ke rombel baru, tanpa menimpa dan tanpa menyentuh kenaikan kelas', () => {
  const H = g.NIL.HDR_NILAI, i = (k) => H.indexOf(k), log = [], basi = [];
  let v, hari = '2026-12-29', smt = 'Ganjil', gagalTulis = false, urut = [];
  const n = (id, rb, mp, jn, wb, th, sm) => { const r = H.map(() => ''); Object.assign(r, { [i('ID NILAI')]: id, [i('ROMBEL')]: rb, [i('MAPEL')]: mp, [i('JENIS ASESMEN')]: jn, [i('WARGA BELAJAR')]: wb, [i('NILAI')]: '80', [i('TUTOR')]: 'T4', [i('TAHUN PELAJARAN')]: th || '2026/2027', [i('SEMESTER')]: sm || smt }); return r; };
  const tab = (hdr, isi) => { const h = {}; hdr.forEach((k, x) => { h[k] = x; }); return { v: [hdr].concat(isi), h, sh: 'NILAI' }; };
  const isi = () => { v = [n('1', 'A4', 'MTK', 'UTS', 'W1'), n('2', 'A4', 'MTK', 'UAS', 'W1'), n('3', 'A4', 'SBD', 'UTS', 'W1'), n('4', 'A5', 'MTK', 'UAS', 'W1'),
    n('5', 'A4', 'MTK', 'UTS', 'W1', '2025/2026'), n('6', 'A5', 'MTK', 'UTS', 'W2'), n('7', 'A4', 'MTK', 'UTS', 'W3')]; log.length = 0; basi.length = 0; };
  const rb = () => v.map((r) => r[i('ROMBEL')] + r[i('TUTOR')]).join(' ');
  const awal = 'A4T4 A4T4 A4T4 A5T4 A4T4 A5T4 A4T4';
  gantiG({ absSim_: () => ({ tahun: '2026/2027', semester: smt }), absHariIni_: () => hari, absLupakan_: () => {}, catat_: (a, b, c, d, e) => { log.push(e); }, nilVersiGanti_: () => { log.push('versi'); },
    naBasiRombel_: (x) => { basi.push(x); }, pmlCatatGalat_: (a, b, m) => { log.push('galat ' + m); }, in2KunciMulai_: () => { urut.push('mulai'); }, in2KunciGagal_: () => { urut.push('gagal'); }, in2KunciSelesai_: () => { urut.push('selesai'); },
    absKelas_: () => [{ idRombel: 'A5', kodeMapel: 'MTK', idTutor: 'T5' }, { idRombel: 'C11', kodeMapel: 'MTK', idTutor: 'T9' }, { idRombel: 'A4', kodeMapel: 'MTK', idTutor: 'T4' }],
    absBaca_: (x) => (x === 'NILAI' ? tab(H, v) : x === 'ROMBEL' ? tab(['ID ROMBEL', 'NAMA ROMBEL', 'PROGRAM'], [['A4', 'A4', 'PKT-A'], ['A5', 'A5', 'PKT-A'], ['C11', 'C11', 'PKT-C']])
      : tab(['ID WB', 'NAMA WB', 'ROMBEL'], [['W1', 'Ani', 'A5'], ['W2', 'Budi', 'C11'], ['W3', 'Cici', 'A4']])),
    tulisSelSekaligus_: (sh, ed) => { if (gagalTulis) throw new Error('putus'); ed.forEach((e) => { v[e.r - 2][e.c - 1] = e.v; }); } }, () => {
    isi();
    // UTS MTK pindah; UAS sudah ada di A5, SBD tidak ada di A5, tahun lalu, beda paket, dan siswa lain tetap
    sama([g.nilIkutRombel_(['W1', 'W1', 'W2', 'W3'], 'Admin'), rb()], [1, 'A5T5 A4T4 A4T4 A5T4 A4T4 A5T4 A4T4']);
    sama([log, basi.sort()], [['Ani: A4 ke A5, 1 nilai Ganjil 2026/2027', 'versi'], ['A4', 'A5']]);
    log.length = 0;
    sama([g.nilIkutRombel_(['W1'], 'Admin'), log], [0, []], 'diulang: tidak ada yang berubah');
    isi(); sama([g.nilIkutRombel_(['W1', 'a', 'b', 'c', 'd', 'e'], 'Admin'), g.nilIkutRombel_([], 'Admin'), rb()], [0, 0, awal], 'pindah massal dilewati');
    smt = 'Genap'; hari = '2027-06-10'; isi(); sama([g.nilIkutRombel_(['W1'], 'Admin'), rb()], [0, awal], 'masa kenaikan kelas');
    hari = '2027-03-10'; sama(g.nilIkutRombel_(['W1'], 'Admin'), 1, 'Genap sebelum Juni');
    smt = 'Ganjil'; hari = '2026-12-29'; isi(); gagalTulis = true; urut = [];
    sama([g.nilIkutRombel_(['W1'], 'Admin'), log, urut], [0, ['galat putus'], ['mulai', 'gagal', 'selesai']], 'galat dicatat, tidak dilempar');
  });
});
tes('v1.200.2 rombel berubah di Data Induk memanggil nilIkutRombel_ (satuan, antrean Supabase, massal)', () => {
  const kena = [], baris = [['WB1', 'Ani', 'A4'], ['WB2', 'Budi', 'A5']], hdr = ['ID WB', 'NAMA WB', 'ROMBEL'], h = { 'ID WB': 0, 'NAMA WB': 1, ROMBEL: 2 };
  gantiG({ nilIkutRombel_: (ids) => { if (ids.length) kena.push(ids.join()); return 0; }, wbuOleh_: () => {}, in2Oleh_: () => {}, indPastikanKolom_: () => {}, catat_: () => {}, indSegarkan_: () => ({}), eutPastikan_: () => {}, absLupakan_: () => {},
    indWajib_: () => ({ nama: 'Admin', peran: 'Admin' }), indRef_: () => ({ rombel: [{ id: 'A4' }, { id: 'A5' }] }),
    absBaca_: () => ({ v: [hdr].concat(baris.map((r) => r.slice())), h, sh: { getRange: () => ({ setValues() {} }) } }) }, () => {
    const s = (p, d) => g.indSimpanInti_(Object.assign({ nama: 'Admin', peran: 'Admin' }, p), 'wb', d);
    s({}, { _id: 'WB1', ROMBEL: 'A5' }); s({}, { _id: 'WB2', ROMBEL: 'A5' }); s({}, { _id: 'WB1', 'NAMA WB': 'Ani B' });
    sama(kena, ['WB1'], 'hanya bila rombel berubah');
    s(g.itsTulisStaf_({ oleh: 'Admin' }), { _id: 'WB2', ROMBEL: 'A5' });
    sama(kena, ['WB1', 'WB2'], 'antrean selalu diperiksa');
    g.waStafIndukSimpanBanyak('T', 'wb', [{ _id: 'WB1', ROMBEL: 'A5' }, { _id: 'WB2', ROMBEL: 'A4' }]);
    sama([kena[2], kena.length, g.NPR_TUNDA_], ['WB1,WB2', 3, []], 'massal: sekali di akhir');
  });
  const src = fs.readFileSync(path.join(dir, 'Dapodik.gs'), 'utf8');
  sama([/pindahRb\.push\(b\.id\)/.test(src), src.indexOf('nilIkutRombel_(pindahRb') > src.indexOf('kunci.releaseLock();', src.indexOf('function waAdminDapodikTerapkan'))], [true, true], 'Impor Dapodik: sesudah kunci dilepas');
});

// v1.201.0: tutor menangani siswa menurut label unit
const UTU_UNIT = [{ id: 'SMP', nama: 'Sampiran', aktif: true, utama: true }, { id: 'ONL', nama: 'Online', aktif: true }, { id: 'KJL', nama: 'Karangjalak', aktif: true }, { id: 'LSR', nama: 'Losari', aktif: true }];
const utuDunia = (f) => gantiG({
  absTutorSaya_: () => ({ id: 'T1' }), ubUnit_: () => UTU_UNIT, ubUtama_: () => 'SMP',
  ubPetaSiswa_: () => ({ W1: { unit: 'SMP', layanan: 'Reguler' }, W2: { unit: 'SMP', layanan: 'Flexi' }, W3: { unit: 'LSR', layanan: 'Reguler' }, W4: { unit: 'KJL', layanan: 'Flexi' } }),
  nilPetaBm_: () => ({ rombel: {}, kelas: { 'R1|MTK': [{ idMapel: 'M1' }], 'R1|IPA': [{ idMapel: 'M2' }], 'R1|PKN': [{ idMapel: 'M3' }] } }),
  pgoPeta_: () => ({ 'R1|MTK': { semua: '', unit: { SMP: 'T1', KJL: 'T1', LSR: 'T2' }, ada: true }, 'R1|IPA': { semua: 'T2', unit: {}, ada: true }, 'R1|PKN': { semua: 'T1', unit: {}, ada: true } }),
  jadBacaPm_: () => ({ data: [{ aktif: true, idTutor: 'T1', idRombel: 'R1', kodeMapel: 'IPA', unit: 'LSR', sampai: '' }] }), absHariIni_: () => '2026-12-30',
  sbWbSiswa_: (r, n) => ({ Ani: { id: 'W1' }, Budi: { id: 'W2' }, Cici: { id: 'W3' }, Dodi: { id: 'W4' }, Eka: { id: 'W5' } })[n] || null,
  mapelAktifSemua_: () => ['M1', 'M2', 'M3'].map((m) => ({ idMapel: m, idRombel: 'BR', namaMapel: m })) }, f);
tes('v1.201.0 saringan unit: multi unit, Reguler & Flexi ikut, tanpa label = unit utama, tatap muka menurut jadwal, pimpinan tidak disaring', () => utuDunia(() => {
  const semua = ['Ani', 'Budi', 'Cici', 'Dodi', 'Eka', 'TakDikenal'], tutor = { id: 'P1', peran: 'Tutor' };
  const lihat = (p, m) => g.utuPilih_(p, { idMapel: m, idRombel: 'BR' }, semua);
  sama(lihat(tutor, 'M1'), ['Ani', 'Budi', 'Dodi', 'Eka'], 'Sampiran + Karangjalak');
  sama(lihat(tutor, 'M2'), ['Cici'], 'hanya tatap muka di Losari');
  sama([lihat(tutor, 'M3').length, lihat({ id: 'A', peran: 'Admin' }, 'M1').length], [6, 6], 'semua unit / admin');
  const l = g.utuLintas_(tutor);
  sama([l('M1', 'Cici'), l('M1', 'Budi'), l('M2', 'Cici'), l('LAIN', 'Cici'), g.utuLintas_()('M1', 'Cici')], [false, true, true, true, true]);
  gantiG({ absPeran_: (p) => ({ tutor: p.peran === 'Tutor' }) }, () => {
    const r = g.utuRombel_(tutor, [{ idRombel: 'R1', kodeMapel: 'MTK' }]), a = g.utuRombel_({ peran: 'Admin' }, []);
    sama([r('R1', 'W2'), r('R1', 'W3'), r('R1', 'W5', 'MTK'), r('R1', 'W1', 'IPA'), a('R1', 'W3')], [true, false, true, false, true]);
  });
  let pesan = '';
  try { g.utuWajibSiswa_(tutor, { idMapel: 'M1', idRombel: 'BR' }, 'Cici'); } catch (e) { pesan = e.message; }
  sama(/bukan di unit yang Anda pegang/.test(pesan), true);
}));
tes('v1.201.0 daftar siswa, kode akses, buka sesi, dan tunggakan honor mengikuti unit tutor', () => utuDunia(() => {
  const ctx = { p: { id: 'P1', nama: 'Tutor', peran: 'Tutor' }, m: { idMapel: 'M1', idRombel: 'BR' } };
  const sis = [['r'], ['BR', 'Ani', '', 'AAA'], ['BR', 'Cici', '', 'CCC'], ['BR', 'Dodi', '', '']], diset = [];
  const jw = [['ID Mapel', 'Jenis', 'Jawaban', 'Nilai', 'Waktu Kirim', 'Nama Siswa'], ['M1', 'Diskusi', 'x', '', '', 'Ani'], ['M1', 'Diskusi', 'x', '', '', 'Cici'], ['M1', 'Diskusi', 'x', '', '', 'Budi']];
  gantiG({ wajibMapel_: () => ctx, getSheetData: () => sis, kmKunciUnik_: () => ({ waitLock() {}, releaseLock() {} }), in2KunciMulai_: () => {}, in2KunciSelesai_: () => {}, in2KunciGagal_: () => {}, kmCatat_: () => {}, ulKodeKirim_: () => {},
    bacaEnrollment_: () => [{ idPengguna: 'P1', idMapel: 'M1' }],
    getSheet: (n) => (n === g.CONFIG.SHEETS.JAWABAN ? { getDataRange: () => ({ getValues: () => jw }) } : { getDataRange: () => ({ getValues: () => sis }), getRange: (r) => ({ setValue: () => diset.push(sis[r - 1][1]) }) }) }, () => {
    sama([g.waStafSiswa('T', 'M1'), g.waStafKodeAksesDaftar('T', 'M1').siswa.map((x) => x.nama), g.taSiswaMapel_(ctx)], [['Ani', 'Dodi'], ['Ani', 'Dodi'], ['Ani', 'Dodi']]);
    sama([g.waStafKodeAksesGenerate('T', 'M1', { semua: true }).diubah, diset], [2, ['Ani', 'Dodi']], 'kode siswa unit lain tidak berubah');
    let galat = '';
    try { g.waStafKodeAksesGenerate('T', 'M1', { nama: 'Cici' }); } catch (e) { galat = e.message; }
    sama(/tidak ditemukan/.test(galat), true);
    sama(g.honTunggakan_([ctx.p], { cekDiskusi: true, batasDiskusiHari: 0 }).diskusi, 2, 'diskusi siswa Losari tidak menahan honor');
  });
}));
tes('v1.201.0 unit per tutor: bawaan dipecah, tutor lain dibiarkan/diambil alih, pengganti, dan kelas tanpa tutor dilaporkan', () => {
  const U = ['SMP', 'ONL', 'KJL', 'LSR'], kelas = ['MTK', 'IPA', 'PKN'].map((m) => ({ idRombel: 'R1', kodeMapel: m, namaRombel: 'C10', namaMapel: m })), jml = { R1: { SMP: 5, ONL: 7, LSR: 5 } };
  const peta = { 'R1|MTK': { semua: 'T1', unit: { LSR: 'T2' } }, 'R1|IPA': { semua: 'T3', unit: { SMP: 'T1', ONL: 'T1' } }, 'R1|PKN': { semua: 'T3', unit: {} } };
  const hitung = (unit, lain) => g.utuRencana_(Object.assign({ idTutor: 'T1', unit, ambilAlih: false, pengganti: '' }, lain), JSON.parse(JSON.stringify(peta)), U, kelas, jml);
  const akhir = (r) => { const p = JSON.parse(JSON.stringify(peta)); r.baris.forEach((b) => { const o = p[b.idRombel + '|' + b.kodeMapel]; if (!b.unit) o.semua = b.idTutor; else if (b.idTutor) o.unit[b.unit] = b.idTutor; else delete o.unit[b.unit]; });
    return Object.keys(p).map((k) => U.map((u) => p[k].unit[u] || p[k].semua || '-').join(' ')); };
  const a = hitung(['SMP']);
  sama([a.kelas, akhir(a), a.kosong.map((x) => x.kodeMapel + x.unit), a.tetapLain], [2, ['T1 - - T2', 'T1 T3 T3 T3', 'T3 T3 T3 T3'], ['MTKONL'], []], 'hanya Sampiran');
  sama(akhir(hitung(['SMP'], { pengganti: 'T4' })), ['T1 T4 T4 T2', 'T1 T4 T3 T3', 'T3 T3 T3 T3'], 'pengganti hanya untuk unit yang dilepas');
  const b = hitung(['SMP', 'KJL', 'LSR']);
  sama([akhir(b), b.tetapLain.map((x) => x.kodeMapel + x.unit + x.lama)], [['T1 - T1 T2', 'T1 T3 T3 T3', 'T3 T3 T3 T3'], ['MTKLSRT2', 'IPALSRT3']], 'milik tutor lain dibiarkan');
  sama(akhir(hitung(['SMP', 'KJL', 'LSR'], { ambilAlih: true })), ['T1 - T1 T1', 'T1 T3 T1 T1', 'T3 T3 T3 T3'], 'ambil alih; kelas yang bukan miliknya tidak tersentuh');
  const c = g.utuRencana_({ idTutor: 'T1', unit: ['SMP', 'ONL', 'KJL'], ambilAlih: false, pengganti: '' }, { 'R1|MTK': peta['R1|MTK'] }, U, kelas, jml);
  sama([c.baris, c.ubah], [[], []], 'sudah sesuai: tidak ada yang ditulis');
});

// v1.202.0: pengunduran diri tutor & rencana pengampu
function lembarSel(isi) {   // seperti lembarKerja, tetapi bisa menulis sebagian kolom
  const v = isi.map((r) => r.slice());
  return { getLastRow: () => v.length, getLastColumn: () => v[0].length, getDataRange: () => ({ getValues: () => v.map((r) => r.slice()) }),
    getRange: (r, c, nr, nc) => ({ setNumberFormat() { return this; }, setValue(x) { v[r - 1][c - 1] = x; return this; },
      getValues: () => v.slice(r - 1, r - 1 + nr).map((b) => b.slice(c - 1, c - 1 + nc)),
      setValues(x) { x.forEach((b, i) => { const y = v[r - 1 + i] || (v[r - 1 + i] = v[0].map(() => '')); b.forEach((s, j) => { y[c - 1 + j] = s; }); }); return this; } }) };
}
const pdrDunia = (f) => {
  const catatan = [], tab = lembarSel([g.PDR.HDR.slice()]), user = [
    { id: 'P1', nama: 'Bu Tutor', peran: 'Tutor', status: 'Aktif', baris: 2, hp: 'tutor@x.id' }, { id: 'KS', nama: 'Kepala', peran: 'Kepala Sekolah', status: 'Aktif', baris: 3 },
    { id: 'AD', nama: 'Admin', peran: 'Admin', status: 'Aktif', baris: 4 }, { id: 'KU', nama: 'Koor', peran: 'Koordinator Unit', status: 'Aktif', baris: 5 }];
  const peran = { KU: 'Tutor' }, dunia = { user, tab, catatan, tunggakan: { diskusi: 0, ujian: 0, diskusiMapel: [], ujianMapel: [] }, unit: [] };
  g.PDR_MEMO_ = {};
  return gantiG({
    stafDariToken_: (t) => { const u = user.find((x) => x.id === t); return Object.assign({}, u, { peran: peran[t] || u.peran }); }, bacaPengguna_: () => user, absTutorSaya_: (p) => (p.id === 'P1' ? { id: 'T1' } : null),
    absBaca_: (n) => { const isi = n === g.PDR.TAB ? tab : dunia[n]; const v = isi.getDataRange().getValues(), h = {}; v[0].forEach((x, i) => { h[x] = i; }); return { sh: isi, v, h }; }, absLupakan_: () => {},
    honTunggakan_: (u, o) => { sama(o.batasDiskusiHari, 0, 'semua jawaban, bukan hanya yang lewat batas honor'); return dunia.tunggakan; }, ujBaca_: () => [], nilPeriode_: () => ({}), nuSemua_: () => ({ data: dunia.unit }), nuHak_: () => ({ putus: true }),
    pgoPasangan_: () => [{ idRombel: 'R1', kodeMapel: 'MTK', namaMapel: 'MTK', namaRombel: 'C10' }], pgoSemuaTutor_: () => ['T1'], pgoPeta_: () => ({ 'R1|MTK': { semua: '', unit: { SMP: 'T1', LSR: 'T2' } } }),
    jadBacaPm_: () => ({ data: [{ aktif: true, idTutor: 'T1', sampai: '' }, { aktif: true, idTutor: 'T1', sampai: '2020-01-01' }] }), catat_: (...a) => catatan.push(a[3]), npKirim_: (k) => catatan.push(k),
    pgoTulis_: (b) => { dunia.lepas = b; }, pgoTulisInduk_: (k, fn) => { dunia.induk = k.filter(fn); }, pgoSelaraskanEnroll_: () => {}, pgoLupakan_: () => {}, perfHapusCache_: () => {}, hapusEnrollmentPengguna_: () => { dunia.enroll = true; },
    getSheet: () => ({ getRange: (r, c) => ({ setValue: (x) => { sama(c, 6); user.find((u) => u.baris === r).status = x; } }) }), in2KunciMulai_: () => {}, in2KunciSelesai_: () => {}, in2KunciGagal_: () => {}, bljKunci_: () => '',
    SpreadsheetApp: { flush() {} }, ROMBEL_: 0,
  }, () => { dunia.TUTOR = lembarSel([['ID TUTOR', 'NAMA TUTOR', 'AKTIF'], ['T1', 'Bu Tutor', true], ['T2', 'Lain', true]]); dunia.ROMBEL = lembarSel([['NAMA ROMBEL', 'TUTOR', 'AKTIF'], ['B7', 'T1', true]]); return f(dunia); });
};
const PDR_OK = { alasan: 'Saya pindah domisili ke luar kota mengikuti keluarga.', ttd: 'data:image/png;base64,AAAA' };
tes('v1.202.0 pengunduran diri: tertahan selama ada tugas online, alasan & tanda tangan wajib, hanya akun tutor', () => pdrDunia((d) => {
  d.tunggakan = { diskusi: 3, ujian: 0, diskusiMapel: [], ujianMapel: [] };
  sama(/dinilai: 3/.test(galatDari(() => g.waStafPengunduranAjukan('P1', PDR_OK))), true);
  d.tunggakan = { diskusi: 0, ujian: 0 }; d.unit = [{ STATUS: 'Menunggu', 'NAMA MAPEL': 'MTK', 'NAMA ROMBEL': 'C10' }];
  sama(/dikonfirmasi: 1/.test(galatDari(() => g.waStafPengunduranAjukan('P1', PDR_OK))), true, 'nilai unit ikut menahan');
  d.unit = [];
  sama([/alasan/.test(galatDari(() => g.waStafPengunduranAjukan('P1', { alasan: 'capek', ttd: PDR_OK.ttd }))), /Tanda tangan/.test(galatDari(() => g.waStafPengunduranAjukan('P1', { alasan: PDR_OK.alasan }))),
    /hubungi admin/.test(galatDari(() => g.waStafPengunduranStatus('KU'))), /hanya untuk tutor/.test(galatDari(() => g.waStafPengunduranStatus('AD')))], [true, true, true, true]);
  sama(g.waStafPengunduranAjukan('P1', PDR_OK).pengajuan.status, 'Menunggu');
  sama(/sudah diajukan/.test(galatDari(() => g.waStafPengunduranAjukan('P1', PDR_OK))), true);
  sama([g.waStafPengunduranBatal('P1').pengajuan.status, g.waStafPengunduranAjukan('P1', PDR_OK).pengajuan.status], ['Dibatalkan', 'Menunggu'], 'boleh diajukan lagi');
}));
tes('v1.202.0 pengunduran diri: hanya Kepala Sekolah memutuskan; disetujui -> akun nonaktif, kelas online dilepas, tutor lain tetap', () => pdrDunia((d) => {
  g.waStafPengunduranAjukan('P1', PDR_OK);
  const l = g.waStafPengunduranDaftar('AD'), id = l.data[0].id;
  sama([l.putus, l.data[0].tanggungan.online, l.data[0].tanggungan.jadwal, l.data[0].tanggungan.wali, 'ttd' in l.data[0]], [false, 1, 1, ['B7'], false]);
  sama([/Kepala Sekolah/.test(galatDari(() => g.waStafPengunduranPutus('AD', { id, setuju: true }))), /penolakan/.test(galatDari(() => g.waStafPengunduranPutus('KS', { id, setuju: false }))),
    /Kepala Sekolah dan Admin/.test(galatDari(() => g.waStafPengunduranDaftar('P1')))], [true, true, true]);
  sama(g.pdrMantan_('P1'), false);
  g.PDR_MEMO_ = {};
  g.waStafPengunduranPutus('KS', { id, setuju: true });
  sama([d.user[0].status, d.TUTOR.getDataRange().getValues().map((r) => r[2]), d.lepas, d.induk, d.enroll, g.pdrMantan_('P1')],
    ['Nonaktif', ['AKTIF', false, true], [{ idRombel: 'R1', kodeMapel: 'MTK', unit: 'SMP', idTutor: '' }], [], true, true]);
  sama(/sudah diputuskan/.test(galatDari(() => g.waStafPengunduranPutus('KS', { id, setuju: true }))), true);
}));
tes('v1.202.0 pengunduran diri: surat memuat alasan yang di-escape; orang lain tidak bisa membukanya', () => pdrDunia(() => gantiG({ kwKop_: () => ({ nama: 'PKBM X', kepala: 'Kepala', kota: 'Cirebon', baris: [], logo: 'A' }) }, () => {
  const id = g.waStafPengunduranAjukan('P1', Object.assign({}, PDR_OK, { alasan: '<script>x</script> ' + PDR_OK.alasan })).pengajuan.id, h = g.waStafPengunduranSurat('P1', id).html;
  sama([h.includes('<script>x'), h.includes('&lt;script&gt;x'), h.includes('Menunggu keputusan'), h.includes('data-ttdks'), /<div class="hal"/.test(h), h.includes('<body>')], [false, true, true, false, true, true]);
  sama(/tidak ditemukan/.test(galatDari(() => g.waStafPengunduranSurat('KU', id))), true);
  g.waStafPengunduranPutus('KS', { id, setuju: true });
  const j = g.waStafPengunduranSurat('KS', id).html;
  sama([j.includes('data-ttdks="1"'), /tks-(cap|ttdw)/.test(j), j.includes('@@KS')], [true, false, false], 'cap ditempel saat cetak, bukan di HTML');
})));
tes('v1.202.0 mantan tutor: tokennya hanya diterima fungsi biodata; nonaktif biasa tetap ditolak', () => {
  const user = [{ id: 'P1', nama: 'A', peran: 'Tutor', status: 'Nonaktif' }, { id: 'P2', nama: 'B', peran: 'Tutor', status: 'Nonaktif' }], fn0 = g.API_FN_SAAT_INI_;
  const src = fs.readFileSync(path.join(dir, 'Peran.gs'), 'utf8').replace(/\r\n/g, '\n');
  const blok = /  \/\/ v1\.202\.0: tutor yang[\s\S]*?\n  }\n  throw new Error\('SESI_HABIS'\);/.exec(src)[0];
  const coba = vm.runInContext('(function(id, daftar) {\n' + blok + '\n})', konteks);
  gantiG({ pdrMantan_: (id) => id === 'P1', mtAktif_: () => false }, () => {
    try {
      const hasil = (fn, id) => { g.API_FN_SAAT_INI_ = fn; try { return coba(id, user).mantan; } catch (e) { return e.message; } };
      sama(['waStafProfil', 'waStafProfilAkun', 'waStafProfilAkunSimpan', 'waStafBeranda', 'waStafPengunduranStatus', 'waStafHtmlPdf', ''].map((f) => hasil(f, 'P1')), [true, true, true, 'SESI_HABIS', 'SESI_HABIS', 'SESI_HABIS', 'SESI_HABIS']);
      sama(hasil('waStafProfil', 'P2'), 'SESI_HABIS');
    } finally { g.API_FN_SAAT_INI_ = fn0; }
  });
  sama(user[0].mantan, undefined, 'daftar pengguna di cache tidak ikut berubah');
});
const PM_HDR = ['ID PEMETAAN', 'ROMBEL', 'MAPEL', 'TUTOR', 'HARI', 'JAM MULAI', 'JAM SELESAI', 'TANGGAL MULAI', 'TANGGAL SELESAI', 'AKTIF', 'SESI', 'PAKET', 'UNIT', 'MINGGU KE', 'RUANG', 'LOKASI'];
const rpgDunia = (f) => {
  const d = { tutup: false, prop: {}, tab: lembarSel([g.RPG.HDR.slice()]), peta: { 'R1|MTK': { semua: 'T1', unit: {} }, 'R1|IPA': { semua: 'T2', unit: {} } }, kini: { tahun: '2026/2027', semester: 'Ganjil' } };
  const T = { T1: { id: 'T1', nama: 'Satu', aktif: true }, T2: { id: 'T2', nama: 'Dua', aktif: true }, T3: { id: 'T3', nama: 'Tiga', aktif: false } };
  const lama = (m, u, t) => g.PGO.HDR.map((h) => ({ ID: m + u + t, ROMBEL: 'R1', MAPEL: m, UNIT: u, TUTOR: t, AKTIF: true })[h] || '');
  d.online = lembarSel([g.PGO.HDR.slice(), lama('MTK', '', 'T1'), lama('IPA', '', 'T2')]);
  return gantiG({
    nilPeriode_: (x) => x || d.kini, tsTutup_: (per) => d.tutup && per.semester === 'Ganjil', tsBaca_: () => JSON.parse(JSON.stringify(d.prop)), tsTulis_: (k, o) => { d.prop = o; }, absPetaTutor_: () => T,
    utuJumlah_: () => ({ R1: { SMP: 5 } }), pgoPeta_: () => d.peta, ubUnit_: () => [{ id: 'SMP', nama: 'Sampiran', aktif: true }], ubUtama_: () => 'SMP',
    pgoPasangan_: () => ['MTK', 'IPA'].map((m) => ({ idRombel: 'R1', kodeMapel: m, namaRombel: 'C10', namaMapel: m })), jadPeran_: () => ({ kelola: true, lihatSemua: true }), stafDariToken_: () => ({ nama: 'Admin', peran: 'Admin' }),
    pgoWajib_: () => ({ nama: 'Admin', peran: 'Admin' }), absBaca_: (n) => { const s = n === g.RPG.TAB ? d.tab : d.online, v = s.getDataRange().getValues(), h = {}; v[0].forEach((x, i) => { h[x] = i; }); return { sh: s, v, h }; }, absLupakan_: () => {},
    catat_: () => {}, pgoTutorUnit_: (k) => d.peta[k].semua, pgoTulisInduk_: (k, fn) => { d.kosong = k.filter(fn); }, pgoSelaraskanEnroll_: () => ({ tanpaAkun: [] }), pgoLupakan_: () => {}, nilVersiGanti_: () => {},
    in2KunciMulai_: () => {}, in2KunciSelesai_: () => {}, in2KunciGagal_: () => {}, SpreadsheetApp: { flush() {} }, rpgJadwal_: (m) => { d.jadwal = m; },
    absHariIni_: () => '2027-01-04', jadLengkapi_: (l) => l.forEach((x) => { x.namaMapel = x.kodeMapel; x.namaRombel = x.idRombel; }), jadBacaPm_: () => {
      const t = d.pm || (d.pm = lembarSel([PM_HDR.slice()])), v = t.getDataRange().getValues(), h = {};
      v[0].forEach((x, i) => { h[x] = i; });
      const n = (r, k) => r[h[k]];
      return { t: { sh: t, v, h }, data: v.slice(1).map((r, i) => ({ baris: i + 2, id: n(r, 'ID PEMETAAN'), idRombel: n(r, 'ROMBEL'), kodeMapel: n(r, 'MAPEL'), idTutor: n(r, 'TUTOR'), hari: n(r, 'HARI'), mulai: n(r, 'JAM MULAI'), selesai: n(r, 'JAM SELESAI'),
        dari: n(r, 'TANGGAL MULAI') || '', sampai: n(r, 'TANGGAL SELESAI') || '', aktif: n(r, 'AKTIF') === true, unit: n(r, 'UNIT') || '', minggu: n(r, 'MINGGU KE') || '', slot: 'Sesi 1', paket: 'PKT-C', ruang: '', lokasi: '' })) };
    },
  }, () => f(d));
};
tes('v1.202.0 rencana pengampu: terkunci sampai semester ditutup, mulai kosong, semester lalu tampil, berlaku saat semester berganti', () => rpgDunia((d) => {
  const P = '2026/2027|Genap', simpan = (m, t) => g.waStafRencanaPengampuSimpan('T', { periode: P, baris: [{ idRombel: 'R1', kodeMapel: m, unit: 'SMP', idTutor: t }] });
  sama([g.waStafRencanaPengampu('T').terbuka, /belum ditutup/.test(galatDari(() => simpan('MTK', 'T2')))], [false, true]);
  d.tutup = true;
  const a = g.waStafRencanaPengampu('T');
  sama([a.ubah, a.total, a.kosong, a.item.map((x) => [x.unit[0].lama, x.unit[0].baru])], [true, 2, 2, [['T1', ''], ['T2', '']]], 'reset, ampuan lama jadi acuan');
  sama(/nonaktif/.test(galatDari(() => simpan('MTK', 'T3'))), true);
  sama(simpan('MTK', 'T2').kosong, 1);
  sama(/berubah/.test(galatDari(() => g.waStafRencanaPengampuTetapkan('T', { periode: P, kosong: 0 }))), true, 'jumlah kosong harus yang dilihat pengguna');
  sama([g.waStafRencanaPengampuTetapkan('T', { periode: P, kosong: 1 }).ubah, d.jadwal, g.rpgJatuhTempo_()], [true, undefined, null], 'belum berlaku sebelum semester berganti');
  sama([simpan('IPA', 'T1').kosong, simpan('IPA', '').kosong, !!g.waStafRencanaPengampu('T').tetap], [0, 1, true], 'setelah ditetapkan tetap bisa diubah langsung');
  d.kini = { tahun: '2026/2027', semester: 'Genap' };
  const t = g.rpgJatuhTempo_();
  g.rpgTerapkan_(t);
  const aktif = () => d.online.getDataRange().getValues().slice(1).map((r) => g.PGO.HDR.reduce((o, h, i) => Object.assign(o, { [h]: r[i] }), {})).filter((r) => r.AKTIF === true).map((r) => r.MAPEL + r.UNIT + r.TUTOR);
  sama([aktif(), d.kosong, g.rpgJatuhTempo_()], [['MTKSMPT2'], ['R1|IPA'], null], 'kelas yang tidak dipetakan kehilangan tutor');
  g.rpgTerapkan_(t);
  sama([aktif(), d.tab.getDataRange().getValues().filter((r) => r[1] === 'Riwayat').length], [['MTKSMPT2'], 2], 'diulang: tidak ganda');
  const ganjil = { tahun: '2026/2027', semester: 'Ganjil' };
  sama([g.rpgTutorPer_('R1|MTK', 'SMP', ganjil), g.rpgTutorPer_('R1|MTK', 'SMP', d.kini)], ['T1', null], 'leger semester lama tetap memakai tutor lama');
}));

tes('v1.206.0 pengampu: satu daftar untuk semester berjalan; tutor bawaan diurai per unit, yang dilepas benar-benar kosong', () => rpgDunia((d) => {
  const K = '2026/2027|Ganjil', s = g.waStafRencanaPengampu('T', { jenis: 'auto' });
  sama([s.jenis, s.ubah, s.pilihan.length, s.kosong, s.item.map((x) => x.unit[0].baru)], ['kini', true, 1, 0, ['T1', 'T2']]);
  const b = g.rpgBarisKini_([{ idRombel: 'R1', kodeMapel: 'MTK', unit: 'LSR', idTutor: 'T2' }, { idRombel: 'R1', kodeMapel: 'IPA', unit: 'SMP', idTutor: '' }, { idRombel: 'R1', kodeMapel: 'IPA', unit: 'LSR', idTutor: '' }], d.peta, ['SMP', 'LSR']);
  sama(b.baris.map((x) => x.kodeMapel + x.unit + ':' + x.idTutor), ['MTK:', 'MTKSMP:T1', 'MTKLSR:T2', 'IPA:']);
  sama(b.kosong, { 'R1|IPA': true });
  g.waStafRencanaPengampuSimpan('T', { periode: K, jenis: 'kini', baris: [{ idRombel: 'R1', kodeMapel: 'MTK', unit: 'SMP', idTutor: 'T2' }] });
  const aktif = d.online.getDataRange().getValues().slice(1).filter((r) => r[5] === true).map((r) => r[2] + r[3] + r[4]);
  sama(aktif, ['IPAT2', 'MTKSMPT2']);
  sama(/sudah berganti/.test(galatDari(() => g.waStafRencanaPengampuSimpan('T', { periode: '2026/2027|Genap', jenis: 'kini', baris: [{ idRombel: 'R1', kodeMapel: 'MTK', unit: 'SMP', idTutor: 'T1' }] }))), true);
  d.tutup = true;
  sama(g.waStafRencanaPengampu('T', { jenis: 'auto' }).pilihan.map((x) => x.jenis), ['lanjut', 'kini'], 'semester ditutup: yang dibuka semester berikutnya');
  sama([g.waStafRencanaPengampu('T', { jenis: 'auto' }).jenis, g.waStafRencanaPengampu('T', { jenis: 'kini' }).jenis, g.waStafRencanaPengampu('T').jenis], ['lanjut', 'kini', 'lanjut']);
}));
tes('v1.206.0 tatap muka: dari jadwal sampai diatur; mengubah tutor memindahkan jadwal mulai hari ini, riwayat tetap, bentrok tidak dipindah', () => rpgDunia((d) => {
  const K = '2026/2027|Ganjil', pm = (id, m, t, jam, x) => PM_HDR.map((h) => Object.assign({ 'ID PEMETAAN': id, ROMBEL: 'R1', MAPEL: m, TUTOR: t, HARI: 'Jumat', 'JAM MULAI': jam, 'JAM SELESAI': jam.slice(0, 2) + ':59', 'TANGGAL MULAI': '2026-11-20', 'TANGGAL SELESAI': '', AKTIF: true, UNIT: 'SMP' }, x)[h] || '');
  d.pm = lembarSel([PM_HDR.slice(), pm('P1', 'MTK', 'T1', '15:00'), pm('P2', 'IPA', 'T1', '16:00'), pm('P3', 'IPA', 'T2', '16:00', { 'TANGGAL MULAI': '2026-12-04', 'TANGGAL SELESAI': '2026-12-04' })]);
  const tm = (o) => o.item.map((x) => x.unit[0].tatap + (x.unit[0].jam ? '*' : '')), simpan = (m, t) => g.waStafRencanaPengampuSimpan('T', { periode: K, jenis: 'kini', baris: [{ idRombel: 'R1', kodeMapel: m, unit: 'SMP', tatap: t }] });
  const isi = () => d.pm.getDataRange().getValues().slice(1).map((r) => [r[2], r[3], r[7], r[8], r[9]].join(' '));
  sama(tm(g.waStafRencanaPengampu('T', { jenis: 'kini' })), ['T1*', 'T1*']);
  const a = simpan('MTK', 'T2');
  sama([a.jadwal.pindah, tm(a), a.item[0].unit[0].baru], [1, ['T2*', 'T1*'], 'T1'], 'tutor online tidak ikut berubah');
  sama(isi(), ['MTK T1 2026-11-20 2027-01-03 true', 'IPA T1 2026-11-20  true', 'IPA T2 2026-12-04 2026-12-04 true', 'MTK T2 2027-01-04  true']);
  const b = simpan('MTK', '');
  sama([b.jadwal.henti, tm(b), isi()[3]], [1, ['', 'T1*'], 'MTK T2 2027-01-04  false']);
  sama(tm(simpan('MTK', 'T1')), ['T1', 'T1*'], 'tatap muka tanpa jam');
  sama(g.rpgTatapForm_().belum, [{ idRombel: 'R1', kodeMapel: 'MTK', unit: 'SMP', idTutor: 'T1' }]);
  const p9 = pm('P9', 'BIN', 'T2', '16:30', { ROMBEL: 'R9' });
  d.pm.getRange(d.pm.getLastRow() + 1, 1, 1, p9.length).setValues([p9]);
  const c = simpan('IPA', 'T2');
  sama([c.jadwal.pindah, c.jadwal.gagal.length, /sudah mengajar BIN/.test(c.jadwal.gagal[0])], [0, 1, true]);
  // semester berikutnya: disimpan sebagai rencana, jadwal baru berpindah saat semester berganti
  d.tutup = true;
  g.waStafRencanaPengampuSimpan('T', { periode: '2026/2027|Genap', baris: [{ idRombel: 'R1', kodeMapel: 'MTK', unit: 'SMP', idTutor: 'T2', tatap: 'T2' }] });
  sama(g.rpgJadwalIkut_({ tahun: '2026/2027', semester: 'Genap' }).filter((x) => x.id === 'P1').map((x) => x.idTutor), ['T2'], 'kontrak memakai daftar baru');
}));
tes('v1.206.0 tatap muka: satu jadwal untuk beberapa unit terbagi bila tutornya berbeda', () => {
  const x = { idRombel: 'R1', kodeMapel: 'MTK', idTutor: 'T1', unit: 'LSR,SMP' };
  sama(g.rpgTatapBagi_(x, { 'R1|MTK': { LSR: 'T2' } }, {}), { T2: 'LSR', T1: 'SMP' });
  sama(g.rpgTatapBagi_(Object.assign({}, x, { unit: '' }), { 'R1|MTK': { LSR: 'T2', SMP: 'T2' } }, { LSR: 3, SMP: 1 }), { T2: '' });
  sama(g.rpgTatapBagi_(x, {}, {}), { T1: 'LSR,SMP' });
});

tes('v1.206.1 tanggal ganti semester: sama dengan pergantian otomatis, kosong bila bukan Ganjil atau tahun ajaran lain', () => {
  gantiG({ taBaca_: () => ({ label: '2026/2027' }), taJadwal_: () => ({ 2: [{ a: '2027-01-11' }] }), taIsoLokal_: (d) => d }, () => {
    sama([['Ganjil', '2026/2027'], ['Genap', '2026/2027'], ['Ganjil', '2027/2028']].map((x) => g.taGantiPada_({ semester: x[0], tahun: x[1] })), ['2027-01-11', '', '']);
  });
  rpgDunia((d) => gantiG({ taGantiPada_: (per) => per.semester + '!' }, () => {
    d.tutup = true;
    sama(['lanjut', 'kini'].map((j) => g.waStafRencanaPengampu('T', { jenis: j }).mulai), ['Ganjil!', '']);
  }));
});

tes('v1.207.0 ganti tutor: semester berikutnya, wali terjadwal dan wali semester lama; bentrok hanya disimulasikan', () => rpgDunia((d) => {
  const P = '2026/2027|Genap', wali = { R1: 'T1', R2: 'T1', R3: 'T2' }, pg = [{ SLOT: 'S1', ROMBEL: 'R1', RUANG: '', 'ID PENGAWAS': 'U1' }, { SLOT: 'S1', ROMBEL: 'R2', RUANG: 'A', 'ID PENGAWAS': 'U9' }];
  const pm = (id, m, t, jam, x) => PM_HDR.map((h) => Object.assign({ 'ID PEMETAAN': id, ROMBEL: 'R1', MAPEL: m, TUTOR: t, HARI: 'Jumat', 'JAM MULAI': jam, 'JAM SELESAI': jam.slice(0, 2) + ':59', 'TANGGAL MULAI': '2026-11-20', 'TANGGAL SELESAI': '', AKTIF: true, UNIT: 'SMP' }, x)[h] || '');
  d.pm = lembarSel([PM_HDR.slice(), pm('P1', 'MTK', 'T1', '15:00'), pm('P2', 'IPA', 'T1', '16:00'), pm('P9', 'BIN', 'T2', '16:30', { ROMBEL: 'R9' })]);
  const rb = lembarSel([['ID ROMBEL', 'NAMA ROMBEL', 'AKTIF', 'TUTOR'], ['R1', 'B7', true, 'T1'], ['R2', 'B8', true, 'T1'], ['R3', 'B9', true, 'T2'], ['R4', 'Lama', false, 'T1']]), baca = g.absBaca_;
  const waliKini = () => rb.getDataRange().getValues().slice(1).reduce((o, r) => Object.assign(o, { [r[0]]: r[3] }), {}), pw = [];
  gantiG({ absBaca_: (n) => { if (n !== 'ROMBEL') return baca(n); const v = rb.getDataRange().getValues(), h = {}; v[0].forEach((x, i) => { h[x] = i; }); return { sh: rb, v, h }; },
    taGantiPada_: () => '2027-01-11', itsTandai_: () => {}, nsbTandai_: () => {}, pgoAkunTutor_: () => ({ T1: [{ id: 'U1' }], T2: [{ id: 'U2' }] }),
    muSemua_: () => [{ id: 'M1', dari: '2027-03-01' }, { id: 'M0', dari: '2027-01-05' }], pwTugasMasa_: () => pg, pwTugasTulis_: (p, m, t) => pw.push([m.id, t.map((x) => x.idPengawas).join()]),
    jadTabUsulan_: () => ({ v: [[], 1] }), jadUsulanObj_: () => ({ tutor: 'T1', status: 'Menunggu' }), ktrBaca_: () => ({ data: [] }) }, () => {
    d.tutup = true;
    g.waStafRencanaPengampuSimpan('T', { periode: P, baris: [{ idRombel: 'R1', kodeMapel: 'MTK', unit: 'SMP', idTutor: 'T1' }, { idRombel: 'R1', kodeMapel: 'IPA', unit: 'SMP', idTutor: 'T2' }] });
    sama(g.waStafPengampuGantiPeriksa('T', {}).pilihan.map((x) => [x.jenis, x.mulai]), [['lanjut', '2027-01-11'], ['kini', '2027-01-04']]);
    const x = { dari: 'T1', ke: 'T2', mulai: 'lanjut' }, h = g.waStafPengampuGantiPeriksa('T', x).hasil;
    sama([h.online.map((r) => r.mapel), h.tatap.map((r) => r.mapel), h.wali, h.pengawas, h.bentrok.length, h.sisa.length], [['MTK'], ['MTK', 'IPA'], ['B7', 'B8'], 1, 1, 1]);
    sama(d.pm.getLastRow(), 4, 'simulasi tidak menulis jadwal');
    sama(/Periksa lagi/.test(galatDari(() => g.waStafPengampuGanti('T', Object.assign({ jumlah: 1 }, x)))), true);
    g.waStafPengampuGanti('T', Object.assign({ jumlah: h.jumlah }, x));
    const tab = (j) => d.tab.getDataRange().getValues().filter((r) => r[1] === j).map((r) => [r[0].split('|')[1], r[2], r[3], r[5]].join(' '));
    sama([tab('Rencana'), tab('Tatap'), tab('Wali')], [['Genap R1 MTK T2', 'Genap R1 IPA T2'], ['Genap R1 MTK T2', 'Genap R1 IPA T2'], ['Genap R1 T1 T2', 'Genap R2 T1 T2']]);
    sama([waliKini(), pw], [{ R1: 'T1', R2: 'T1', R3: 'T2', R4: 'T1' }, [['M1', 'U2,U9']]], 'wali belum berganti sebelum semester berganti');
    sama(g.waStafPengampuGantiPeriksa('T', x).hasil.wali, [], 'diulang: wali tidak dijadwalkan dua kali');
    rb.getRange(3, 4).setValue('T2');   // R2 diganti manual ke T2, R3 tidak dijadwalkan
    g.waStafRencanaPengampuTetapkan('T', { periode: P, kosong: 0 });
    d.kini = { tahun: '2026/2027', semester: 'Genap' };
    const t = g.rpgJatuhTempo_();
    g.rpgTerapkan_(t); g.rpgTerapkan_(t);
    sama([waliKini(), tab('WaliLama')], [{ R1: 'T2', R2: 'T2', R3: 'T2', R4: 'T1' }, ['Ganjil R1  T1', 'Ganjil R2  T2', 'Ganjil R3  T2', 'Ganjil R4  T1']]);
    sama([g.nilWaliPeta_({ tahun: '2026/2027', semester: 'Ganjil' }).R1, g.nilWaliPeta_(d.kini).R1, g.nilWaliPeta_().R1], ['T1', 'T2', 'T2'], 'rapor semester lama tetap wali lama');
  });
}));
tes('v1.207.0 ganti tutor mulai hari ini: penugasan berjalan, jadwal, wali, dan semester yang disiapkan', () => rpgDunia((d) => {
  const rb = lembarSel([['ID ROMBEL', 'NAMA ROMBEL', 'AKTIF', 'TUTOR'], ['R1', 'B7', true, 'T1']]), baca = g.absBaca_;
  const pm = PM_HDR.map((h) => ({ 'ID PEMETAAN': 'P1', ROMBEL: 'R1', MAPEL: 'MTK', TUTOR: 'T1', HARI: 'Jumat', 'JAM MULAI': '15:00', 'JAM SELESAI': '15:59', 'TANGGAL MULAI': '2026-11-20', AKTIF: true, UNIT: 'SMP' })[h] || '');
  d.pm = lembarSel([PM_HDR.slice(), pm]);
  gantiG({ absBaca_: (n) => { if (n !== 'ROMBEL') return baca(n); const v = rb.getDataRange().getValues(), h = {}; v[0].forEach((x, i) => { h[x] = i; }); return { sh: rb, v, h }; },
    taGantiPada_: () => '2027-01-11', itsTandai_: () => {}, nsbTandai_: () => {}, pgoAkunTutor_: () => ({}), muSemua_: () => [], jadTabUsulan_: () => ({ v: [[]] }), ktrBaca_: () => ({ data: [] }) }, () => {
    d.tutup = true;
    g.waStafRencanaPengampuSimpan('T', { periode: '2026/2027|Genap', baris: [{ idRombel: 'R1', kodeMapel: 'MTK', unit: 'SMP', idTutor: 'T1' }] });
    const x = { dari: 'T1', ke: 'T2', mulai: 'kini' }, h = g.waStafPengampuGantiPeriksa('T', x).hasil;
    sama([h.online.length, h.tatap.length, h.wali, h.rencana, h.tanpaAkun], [1, 1, ['B7'], 1, true]);
    g.waStafPengampuGanti('T', Object.assign({ jumlah: h.jumlah }, x));
    const on = d.online.getDataRange().getValues().slice(1).filter((r) => r[5] === true).map((r) => r[2] + r[3] + r[4]);
    sama([on, d.pm.getDataRange().getValues().slice(1).map((r) => r[3] + ' ' + r[8]), rb.getDataRange().getValues()[1][3]], [['IPAT2', 'MTKSMPT2'], ['T1 2027-01-03', 'T2 '], 'T2']);
    sama(d.tab.getDataRange().getValues().filter((r) => r[0] === '2026/2027|Genap' && r[5] === 'T1').length, 0);
    d.peta = { 'R1|MTK': { semua: '', unit: { SMP: 'T2' } } };
    sama(g.waStafPengampuGantiPeriksa('T', x).hasil.jumlah, 0, 'aman diulang');
  });
}));

tes('v1.207.1 jadwal: semester berikutnya yang ditetapkan tampil mulai hari ganti, PEMETAAN tidak disentuh', () => rpgDunia((d) => gantiG({ taGantiPada_: () => '2027-01-11' }, () => {
  const x = (id, o) => Object.assign({ id, idRombel: 'R1', kodeMapel: 'MTK', idTutor: 'T1', unit: 'SMP', aktif: true, dari: '2026-11-20', sampai: '' }, o);
  const data = [x('A'), x('B', { kodeMapel: 'IPA' }), x('C', { dari: '2027-01-08', sampai: '2027-01-08' }), x('D', { sampai: '2027-01-09' })];
  d.tutup = true;
  g.waStafRencanaPengampuSimpan('T', { periode: '2026/2027|Genap', baris: [{ idRombel: 'R1', kodeMapel: 'MTK', unit: 'SMP', idTutor: 'T2', tatap: 'T2' }] });
  sama(g.rpgMenunggu_(), null, 'belum ditetapkan');
  g.waStafRencanaPengampuTetapkan('T', { periode: '2026/2027|Genap', kosong: 1 });
  const w = g.rpgMenunggu_(), isi = (l) => l.map((y) => [y.id, y.idTutor, y.dari, y.sampai].join(' '));
  sama([w.mulai, isi(g.jadDenganRencana_(data, w))], ['2027-01-11', ['A T1 2026-11-20 2027-01-10', 'A T2 2027-01-11 ', 'B T1 2026-11-20 ', 'C T1 2027-01-08 2027-01-08', 'D T1 2026-11-20 2027-01-09']]);
  sama(data[0].sampai, '');
  d.kini = { tahun: '2026/2027', semester: 'Genap' };
  sama(g.rpgMenunggu_(), null, 'sudah berganti');
})));

tes('v1.208.0 hari & jam dari Pengampu: kelas harus milik tutor, jadwal lama ditutup, gabungan boleh, bentrok ditolak', () => rpgDunia((d) => {
  const pm = (id, m, t, jam, x) => PM_HDR.map((h) => Object.assign({ 'ID PEMETAAN': id, ROMBEL: 'R1', MAPEL: m, TUTOR: t, HARI: 'Jumat', 'JAM MULAI': jam, 'JAM SELESAI': jam.slice(0, 2) + ':59', 'TANGGAL MULAI': '2026-11-20', 'TANGGAL SELESAI': '', AKTIF: true, UNIT: 'SMP' }, x)[h] || '');
  d.pm = lembarSel([PM_HDR.slice(), pm('P1', 'MTK', 'T1', '15:00'), pm('P2', 'IPA', 'T2', '16:00')]);
  const baca = g.absBaca_, isi = () => d.pm.getDataRange().getValues().slice(1).map((r) => [r[2], r[3], r[4], r[5], r[7], r[8], r[9]].join(' '));
  let hadir = false;
  gantiG({ absBaca_: (n) => { if (n !== g.JAD.TAB_PM) return baca(n); const v = d.pm.getDataRange().getValues(), h = {}; v[0].forEach((x, i) => { h[x] = i; }); return { sh: d.pm, v, h }; }, ubPastikanKolom_: () => {}, ubKunciSah_: (x) => g.ubKunci_(x),
    absKelas_: () => [], absKelasCek_: (l, r, m) => ({ idRombel: r, kodeMapel: m, namaRombel: r, namaMapel: m, program: 'PKT-C' }), jadAturan_: () => ({ slot: [{ id: 'S1', nama: 'Sesi 1', mulai: '13:00', selesai: '14:30' }, { id: 'S3', nama: 'Sesi 3', mulai: '16:00', selesai: '17:30' }] }),
    jadLokasiSah_: () => ({ ruang: '', lokasi: '' }), jadKelasAktif_: () => ({ 'R1|MTK': true, 'R1|IPA': true }), absSesiCari_: () => (hadir ? { r: [] } : null), absNilai_: (t, r, k) => (k === 'STATUS' ? 'Hadir' : r[t.h[k]]) }, () => {
    const simpan = (o) => g.waStafPemetaanJamSimpan('T', Object.assign({ id: ['P1'], idTutor: 'T1', kodeMapel: 'MTK', rombel: ['R1'], unit: ['SMP'], hari: 'Sabtu', slot: 'S1', mulai: '2027-01-11' }, o));
    sama([/bukan kelas tatap muka/.test(galatDari(() => simpan({ idTutor: 'T2' }))), /Bentrok/.test(galatDari(() => simpan({ hari: 'Jumat', slot: 'S3' }))), /sebelum hari ini/.test(galatDari(() => simpan({ mulai: '2027-01-01' }))), /sudah berubah/.test(galatDari(() => simpan({ id: ['X'] })))], [true, true, true, true]);
    sama(isi().length, 2, 'galat tidak menulis apa pun');
    simpan({});
    sama(isi(), ['MTK T1 Jumat 15:00 2026-11-20 2027-01-10 true', 'IPA T2 Jumat 16:00 2026-11-20  true', 'MTK T1 Sabtu 13:00 2027-01-11  true']);
    const baru = d.pm.getDataRange().getValues()[3][0];
    simpan({ id: [baru], slot: 'S3' });
    sama(isi().slice(2), ['MTK T1 Sabtu 13:00 2027-01-11  false', 'MTK T1 Sabtu 16:00 2027-01-11  true'], 'belum berjalan: diganti, tidak ditutup mundur');
    simpan({ id: [d.pm.getDataRange().getValues()[4][0]], rombel: [], mulai: '2027-02-01' });
    sama(isi()[3], 'MTK T1 Sabtu 16:00 2027-01-11 2027-01-31 true', 'dihentikan');
    // pengganti satu tanggal (2027-01-08 = Jumat)
    const ganti = (id, t) => g.waStafPemetaanPenggantiSimpan('T', { id: [id], tanggal: '2027-01-08', idTutor: t });
    hadir = true; sama(/sudah absen/.test(galatDari(() => ganti('P2', 'T1'))), true); hadir = false;
    ganti('P2', 'T1');
    sama([isi()[1]].concat(isi().slice(4)), ['IPA T2 Jumat 16:00 2026-11-20 2027-01-07 true', 'IPA T1 Jumat 16:00 2027-01-08 2027-01-08 true', 'IPA T2 Jumat 16:00 2027-01-09  true']);
    ganti(d.pm.getDataRange().getValues()[5][0], '');
    sama([isi()[4], isi().length], ['IPA T1 Jumat 16:00 2027-01-08 2027-01-08 false', 6], 'pertemuan pengganti ditiadakan');
  });
}));

tes('v1.210.0 kode server baru: salinan ditandai lalu dihitung ulang sekali, kode lama tidak berpengaruh', () => {
  const props = {}, jejak = [], lama = g.KODE_DIPASANG;
  const jalan = (r) => { g.KODE_DIPASANG = r; return g.salRilisBaru_(); };
  gantiG({ PropertiesService: { getScriptProperties: () => ({ getProperty: (k) => props[k] || null, setProperty: (k, v) => { props[k] = v; } }) }, bljKunci_: () => true, perfHapusCache_: () => jejak.push('cache'),
    itsTandai_: () => jejak.push('its!'), nsbTandai_: () => jejak.push('nsb!'), itsPemicu_: (p) => jejak.push('its ' + p), nsbPemicu_: (p) => jejak.push('nsb ' + p),
    bljRpc_: (f, d) => { jejak.push(f + ' ' + d.p_tugas.join(',') + ' ' + d.p_semua + ' ' + (d.p_jenis.indexOf('kartu') >= 0)); return { kode: 200 }; } }, () => {
    try {
      sama([jalan(0), jejak.length], [false, 0], 'bukan pemasangan dari GitHub');
      sama([jalan(200), jejak], [true, ['cache', 'its!', 'nsb!', 'salinan_tandai bdn,induk,materi,belajar true true', 'its true', 'nsb true']]);
      sama([jalan(200), jalan(100), jejak.length, props.SAL_RILIS], [false, false, 6, '200'], 'sekali saja, hanya maju');
    } finally { g.KODE_DIPASANG = lama; }
  });
});

tes('v1.211.0 baca per bagian: semua bagian digabung, yang gagal diulang, gagal terus = tidak ada hasil setengah jadi; baris ganda bukan perbedaan', () => {
  const sekali = [], ulang = [];
  let rusak = 0;
  gantiG({ bljRpcBanyak_: (fn, d) => { sekali.push(d.length); return d.map((x) => (x.p_bagian === 4 ? { kode: 500 } : { kode: 200, data: [[fn, x.p_bagian, x.p_dari, x.p_potong]] })); },
    bljRpcBaca_: (fn, x) => { ulang.push(x.p_bagian); return rusak ? { kode: 500 } : { kode: 200, data: [['ulang', x.p_bagian]] }; } }, () => {
    const h = g.bljRpcBagian_('f', { p_potong: 200 }, 7);
    sama([h.length, h[0], h[4], sekali, ulang], [7, ['f', 0, 7, 200], ['ulang', 4], [3, 3, 1], [4]]);
    rusak = 1; sama(g.bljRpcBagian_('f', {}, 7), null);
    let pesan = ''; try { g.jwBaca_({ penuh: true }); } catch (e) { pesan = e.message; }
    sama(/tidak dapat dibaca/.test(pesan), true);
  });
  // urutan: tanpa waktu dulu, lalu waktu, ID materi, nama
  const b = (id, nama, w) => ['R', 'M', '', id, '', 'Diskusi', nama, 'x', '80', w, '', '', ''];
  gantiG({ bljRpcBagian_: () => [b('T2', 'B', 5), b('T1', 'B', 5), b('T1', 'A', 5), b('T9', 'Z', 0)] }, () => sama(g.jwBaca_({}).map((x) => x[3] + x[6]), ['T9Z', 'T1A', 'T1B', 'T2B']));
  // diskusi tercatat dua kali di Spreadsheet
  const v = [['ID Mapel', 'ID Materi', 'Jenis', 'Nama Siswa', 'Nilai', 'Waktu Kirim'], ['M', 'T1', 'Diskusi', 'Ani', '85', ''], ['M', 'T1', 'Diskusi', 'Ani', '77', ''], ['M', 'T2', 'Diskusi', 'Ani', '70', '']], ops = [];
  let sb = { 'M|ani': { sum: 147, jml: 2 } };
  gantiG({ getSheetData: () => v, CacheService: { getScriptCache: () => ({ get: () => null, put: () => {} }) }, nilDiskusiSb_: () => sb, opsCatat_: (x, y, n) => { if (x === 'banding') ops.push([y, n]); }, pmlCatatGalat_: () => {} }, () => {
    const per = { dari: '', sampai: '' }, d = g.nilDiskusiSheet_(per);
    sama(d, { 'M|ani': { sum: 232, jml: 3 } }, 'hitungan nilai tidak berubah');
    g.nilDiskusiBanding_(per, d); sb = { 'M|ani': { sum: 140, jml: 2 } }; g.nilDiskusiBanding_(per, d);
    sama(ops, [['nld_sama', 0], ['nld_beda', 1]]);
  });
});

// v1.203.0: kontrak kerja tutor per semester
const KTR_SESI = ['01-11 01-17', '01-18 01-24', '01-25 01-31', '02-01 02-07', '02-15 02-21', '02-22 02-28', '03-01 03-07', '03-22 03-28', '03-29 04-04', '04-05 04-11', '04-12 04-18', '04-19 04-25', '04-26 05-02', '05-03 05-09',
  '05-10 05-16', '05-17 05-23', '05-24 05-30', '06-07 06-13'].map((s, i) => ({ n: i + 1, a: new Date('2027-' + s.slice(0, 5) + 'T00:00:00'), b: new Date('2027-' + s.slice(6) + 'T00:00:00') }));
const KTR_G = 'data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==';
const ktrDunia = (f) => {
  const d = { tab: lembarSel([g.KTR.HDR.slice()]), honor: 250000, kepala: 'Kepala Satu, M.Pd', kabar: [], agenda: {}, per: { tahun: '2026/2027', semester: 'Genap' }, siap: true };
  const user = { P1: { id: 'P1', nama: 'Bu Tutor', peran: 'Tutor' }, P2: { id: 'P2', nama: 'Pak Dua', peran: 'Tutor' }, KS: { id: 'KS', nama: 'Kepala Satu, M.Pd', peran: 'Kepala Sekolah' }, AD: { id: 'AD', nama: 'Admin', peran: 'Admin' }, KU: { id: 'KU', nama: 'Koor', peran: 'Koordinator Unit' } };
  const unit = [{ id: 'SMP', nama: 'Sampiran', aktif: true, utama: true }, { id: 'LSR', nama: 'Losari', aktif: true }];
  d.peta = { 'R1|MTK': { SMP: 'T1', LSR: 'T1' }, 'R2|MTK': { SMP: 'T1', LSR: 'T1' }, 'R1|IPA': { SMP: 'T1', LSR: 'T2' } };
  const pm = (id, m, h) => ({ aktif: true, idTutor: id, idRombel: 'R1', kodeMapel: m, hari: h, mulai: m === 'MTK' ? '13:00' : '14:30', selesai: m === 'MTK' ? '14:30' : '16:00', unit: '', minggu: '', dari: '', sampai: '' });
  g.KTR_KUNCI_MEMO_ = null; props.deleteProperty('KTR_KUNCI');
  return gantiG({
    stafDariToken_: (t) => { const u = Object.assign({}, user[t]); g.ktrJaga_(u); return u; }, absTutorSaya_: (p) => ({ P1: { id: 'T1' }, P2: { id: 'T2' } }[p.id] || null), honPetaPengguna_: () => ({ T1: [user.P1], T2: [user.P2] }),
    absPetaTutor_: () => ({ T1: { nama: 'Bu <Tutor>', aktif: true }, T2: { nama: 'Pak Dua', aktif: true }, T3: { nama: 'Kosong', aktif: true }, T4: { nama: 'Lama', aktif: false } }),
    absBaca_: (n) => { const s = n === 'TUTOR' ? lembarSel([['ID TUTOR', 'NIK'], ['T1', "3209000000000001"], ['T2', '']]) : d.tab, v = s.getDataRange().getValues(), h = {}; v[0].forEach((x, i) => { h[x] = i; }); return { sh: s, v, h }; }, absLupakan_: () => {},
    nilPeriode_: () => d.per, tsBaca_: () => ({ [g.arsKunciPer_(d.per)]: { berlaku: true } }), tsTutup_: () => false, pgoPeta_: () => Object.keys(d.peta).reduce((o, k) => Object.assign(o, { [k]: { semua: '', unit: d.peta[k] } }), {}),
    pgoPasangan_: () => [['R1', 'MTK', 'C10', 'Matematika'], ['R2', 'MTK', 'C11', 'Matematika'], ['R1', 'IPA', 'C10', 'IPA']].map((r) => ({ idRombel: r[0], kodeMapel: r[1], namaRombel: r[2], namaMapel: r[3] })), utuJumlah_: () => ({}), ubUnit_: () => unit, ubUtama_: () => 'SMP',
    honAturan_: () => ({ mode: 'bulanan', honorBulanan: d.honor, honorTutor: {}, tanggalBayar: 5 }), taBaca_: () => ({ label: '2026/2027', uts: 9, uas: 18, upk: 17, kaldik: { s2: { libur: [{ dari: '2027-02-08', sampai: '2027-02-14', nama: 'Awal Ramadan' }, { dari: '2027-03-08', sampai: '2027-03-21', nama: 'Idul Fitri' }] } } }),
    taJadwal_: () => ({ 2: KTR_SESI }), jadBacaPm_: () => ({ data: [pm('T1', 'MTK', 'Sabtu'), pm('T1', 'IPA', 'Sabtu')].concat(d.pm || []) }), jadBerlakuDasar_: (x, t) => x.hari === g.jadHariDari_(t), agLiburPm_: (x, t) => (t === '2027-05-01' ? { nama: 'Hari Buruh' } : t === (d.libur || '') ? { nama: 'Libur' } : null),
    kwKop_: () => ({ nama: 'PKBM Tunas Harapan', yayasan: 'Yayasan', kepala: d.kepala, kota: 'Cirebon', alamat: 'Jl. Contoh 1', logo: 'AAAA', baris: ['Izin Operasional 400.3/123/Disdik • NPSN 1'] }), kluDok_: (c, h) => '<html><head><style></style></head><body>' + h.map((x) => (typeof x === 'string' ? x : x.html)).join('<hr>') + '</body></html>',
    kluPdf_: (h, nama) => { d.html = h; return { nama, b64: 'x' }; }, catat_: () => {}, npKirim_: (k, o) => { d.kabar.push([k, o.ref, (o.tutor || []).join()]); }, SpreadsheetApp: { flush() {} },
    srtTambah_: (o) => { d.agenda[o.ref] = d.agenda[o.ref] || (Object.keys(d.agenda).length + 1) + '/' + g.SRT.JENIS.find((j) => j[0] === o.jenis)[1]; return { nomor: d.agenda[o.ref] }; },
  }, () => { const fn0 = g.API_FN_SAAT_INI_; try { return f(d); } finally { g.API_FN_SAAT_INI_ = fn0; g.KTR_KUNCI_MEMO_ = null; props.deleteProperty('KTR_KUNCI'); } });
};
const ktrTtd = () => g.waStafKontrakTtdSimpan('KS', { sidik: g.waStafKontrakData('KS').sidik, paraf: KTR_G });
const ktrDi = (fn, ...a) => { g.API_FN_SAAT_INI_ = fn; g.KTR_KUNCI_MEMO_ = null; return g[fn](...a); };
tes('v1.203.0 kontrak: kewajiban per bulan dari kalender & jadwal (sesi + TTM, minggu UAS 3 tugas, tanpa TTM di jeda, libur, dan UAS)', () => ktrDunia(() => {
  const o = g.ktrBahan_(g.ktrPeriode_()), a = o.T1.d;
  sama([a.kelas, a.mapel.map((m) => [m.mapel, m.rombel.join(), m.unit])], [3, [['IPA', 'C10', 'Sampiran'], ['Matematika', 'C10,C11', 'Losari, Sampiran']]]);
  sama([a.ttm.length, a.libur, a.jadwal, a.tempat], [16, { 13: 'Hari Buruh' }, ['Sabtu 13.00–16.00'], ['Sampiran']], 'dua kelas pada tanggal sama = satu TTM');
  sama(a.bulan.map((b) => [b.b.slice(5), b.sesi.length, b.ttm.length, b.q, b.per]), [['01', 3, 3, 6, 42000], ['02', 3, 3, 6, 42000], ['03', 3, 2, 5, 50000], ['04', 4, 4, 8, 31000], ['05', 4, 4, 8, 31000], ['06', 1, 0, 3, 83000]]);
  sama(a.jeda.map((j) => [j.a, j.b, j.ket]), [['2027-02-08', '2027-02-14', 'Awal Ramadan'], ['2027-03-08', '2027-03-21', 'Idul Fitri'], ['2027-05-31', '2027-06-06', '']]);
  sama([o.T2.kurang, o.T3.kurang, 'T4' in o], [[], ['belum punya mapel semester ini', 'belum punya akun Tutor yang aktif'], false]);
}));
tes('v1.203.0 kontrak: hanya KS menandatangani; terkirim hanya ke tutor yang siap; aplikasi tutor terkunci sampai disetujui, SK & ST terbit sekali', () => ktrDunia((d) => {
  sama(g.waStafKontrakData('AD').tutor.map((t) => t.siap), [false, false, false], 'belum ditandatangani KS');
  sama([/Kepala Sekolah/.test(galatDari(() => g.waStafKontrakTtdSimpan('AD', {}))), /Muat ulang/.test(galatDari(() => g.waStafKontrakTtdSimpan('KS', { sidik: 'x', paraf: KTR_G }))), /diatur/.test(galatDari(() => g.waStafKontrakData('KU')))], [true, true, true]);
  ktrTtd();
  const r = g.waStafKontrakKirim('AD', { tutor: ['T1', 'T3'] });
  sama([r.hasil.baru, r.hasil.lewat, d.kabar.length], [1, ['Kosong'], 1]);
  const id = r.tutor.find((t) => t.id === 'T1').idKontrak, kunci = (t) => /KONTRAK_BELUM/.test(galatDari(() => ktrDi('waStafKontrakSaya', t) && ((g.API_FN_SAAT_INI_ = 'waStafBeranda'), g.stafDariToken_(t))));
  sama([kunci('P1'), kunci('P2')], [true, false]);
  const isi = { id, setuju: true, nik: '3209000000000001', alamat: 'Desa Sampiran RT 1 RW 2', ttd: KTR_G, paraf: KTR_G }, setuju = (x) => ktrDi('waStafKontrakSetujui', 'P1', Object.assign({}, isi, x));
  sama(/baca dulu/.test(galatDari(() => setuju({}))), true);
  sama(/tidak ditemukan/.test(galatDari(() => ktrDi('waStafKontrakPdf', 'P2', { id }))), true, 'milik tutor lain');
  sama([ktrDi('waStafKontrakPdf', 'P1', { id }).kaki.paraf1 === KTR_G, g.waStafKontrakData('AD').tutor[0].status], [true, 'Dibaca']);
  sama([/&lt;Tutor&gt;/.test(d.html), /<Tutor>/.test(d.html), /\{\{|undefined|NaN/.test(d.html), /data-wm/.test(d.html), /data-ttdks/.test(d.html)], [true, false, false, true, true]);
  sama([/Centang/.test(galatDari(() => setuju({ setuju: false }))), /16 angka/.test(galatDari(() => setuju({ nik: '12' }))), /alamat/.test(galatDari(() => setuju({ alamat: 'x' }))), /Tanda tangan/.test(galatDari(() => setuju({ ttd: '' }))), /Paraf/.test(galatDari(() => setuju({ paraf: 'x' }))),
    /terbit setelah/.test(galatDari(() => ktrDi('waStafKontrakPdf', 'P1', { id, jenis: 'sk' })))], [true, true, true, true, true, true]);
  const s = setuju({}).data[0];
  sama([s.status, s.nomorSk, s.nomorSt, kunci('P1')], ['Disetujui', '2/SK', '3/ST', false]);
  setuju({ alamat: 'Alamat lain yang tidak boleh masuk' });
  sama([Object.keys(d.agenda).length, ktrDi('waStafKontrakSaya', 'P1').alamat], [3, isi.alamat], 'menyetujui dua kali tidak mengubah apa pun');
  d.kepala = 'Kepala Dua, S.Pd';
  ['sk', 'st', 'kontrak'].forEach((j) => { ktrDi('waStafKontrakPdf', 'P1', { id, jenis: j }); sama([/Kepala Satu/.test(d.html), /Kepala Dua/.test(d.html), /\{\{|undefined|NaN/.test(d.html)], [true, false, false], j + ': kepala saat kontrak dibuat'); });
  sama(g.waStafKontrakData('AD').tutor.map((t) => t.siap), [false, false, false], 'kepala baru harus menandatangani lagi');
}));
tes('v1.203.0 kontrak: keberatan membuka kunci sampai dijawab; ditarik; isi berubah atau TTM bertambah -> kontrak pengganti, libur baru tidak', () => ktrDunia((d) => {
  ktrTtd(); g.waStafKontrakKirim('AD', { tutor: ['T1'] });
  const baris = () => g.waStafKontrakData('AD').tutor.find((t) => t.id === 'T1'), id = baris().idKontrak, terkunci = () => { g.KTR_KUNCI_MEMO_ = null; return g.ktrTerkunci_({ id: 'P1', peran: 'Tutor' }); };
  ktrDi('waStafKontrakKeberatanAjukan', 'P1', { id, alasan: 'Unit Losari terlalu jauh dari rumah saya.' });
  sama([terkunci(), /belum dijawab/.test(galatDari(() => ktrDi('waStafKontrakSetujui', 'P1', { id, setuju: true, nik: '3209000000000001', alamat: 'Desa Sampiran RT 1', ttd: KTR_G, paraf: KTR_G })))], [false, true]);
  ktrDi('waStafKontrakJawabSimpan', 'AD', { id, jawaban: 'Losari hanya daring, tidak perlu datang.' });
  sama([terkunci(), baris().status, baris().jawaban.length > 5], [true, 'Terkirim', true]);
  d.libur = '2027-01-16';
  sama([baris().beda, baris().ttm], [false, 15], 'TTM berkurang karena libur: tanpa adendum');
  d.libur = ''; d.honor = 300000;
  sama([baris().beda, baris().siap], [true, false], 'honor berubah: KS menandatangani lagi');
  ktrTtd(); g.waStafKontrakKirim('AD', { tutor: ['T1'] });
  const b2 = baris();
  sama([b2.beda, b2.idKontrak === id, ktrDi('waStafKontrakSaya', 'P1').data.length], [false, false, 1], 'hanya kontrak pengganti yang berlaku');
  sama(/diganti/.test(galatDari(() => ktrDi('waStafKontrakSetujui', 'P1', { id, setuju: true, nik: '3209000000000001', alamat: 'Desa Sampiran RT 1', ttd: KTR_G, paraf: KTR_G }))), true);
  d.pm = [{ aktif: true, idTutor: 'T1', idRombel: 'R1', kodeMapel: 'MTK', hari: 'Minggu', mulai: '09:00', selesai: '10:00', unit: 'LSR' }];
  sama([baris().beda, baris().siap], [true, true]);
  g.waStafKontrakBatal('AD', b2.idKontrak);
  sama([baris().status, terkunci()], ['', false]);
}));
tes('v1.203.0 kontrak: pengingat harian sekali sehari, berhenti sesudah semester berakhir', () => ktrDunia((d) => {
  ktrTtd(); g.waStafKontrakKirim('AD', { tutor: ['T1', 'T2'] }); d.kabar.length = 0;
  sama(g.ktrIngat_(), 0, 'hari pengiriman tidak diingatkan lagi');
  gantiG({ absHariIni_: () => '2027-01-05' }, () => { sama([g.ktrIngat_(), d.kabar.map((k) => /2027-01-05$/.test(k[1]) && k[2])], [2, ['T1', 'T2']]); });
  gantiG({ absHariIni_: () => '2027-07-01' }, () => { sama([g.ktrIngat_(), g.ktrTerkunci_({ id: 'P1', peran: 'Tutor' })], [0, false]); });
}));

// v1.204.0: kewajiban tutor (sesi + TTM)
const kwjDunia = (f) => ktrDunia((d) => {
  const H = { JWB: ['ID Rombel', 'ID Mapel', 'Nama Mapel', 'ID Materi', 'Judul Materi', 'Jenis', 'Nama Siswa', 'Jawaban', 'Nilai', 'Waktu Kirim', 'Komentar Tutor', 'Dinilai Oleh', 'Waktu Dinilai'], SB: ['ID SESI', 'TANGGAL', 'ROMBEL', 'MAPEL', 'TUTOR', 'KEGIATAN', 'STATUS', 'JAM HADIR', 'KETERANGAN', 'JADWAL', 'UNIT', 'DICATAT OLEH'] };
  Object.assign(d, { hari: '2027-01-16', kwj: lembarSel([g.KWJ.HDR.slice()]), sb: lembarSel([H.SB.slice()]), rekap: lembarSel([['ID REKAP', 'BULAN', 'TUTOR', 'STATUS', 'JUMLAH HADIR', 'HONOR PER HADIR', 'TOTAL HONOR', 'CATATAN', 'DIBUAT OLEH', 'DIBUAT PADA']]), rinci: lembarSel([g.HOK.HDR.slice()]), byr: lembarSel([['ID BAYAR', 'REKAP HONOR', 'TANGGAL', 'JUMLAH', 'METODE', 'REKENING TUJUAN', 'BUKTI', 'ID TRANSAKSI', 'DIBATALKAN']]), trx: lembarSel([['ID TRANSAKSI', 'JUMLAH', 'BUKTI', 'URAIAN']]), aw: lembarSel([['ID PENGAWAS', 'TANGGAL', 'JAM ABSEN']]), jwb: [H.JWB.slice()], log: [['Waktu']], aju: [], tolak: '', no: 0 });
  [d.sb, d.rekap, d.byr, d.trx].forEach((s) => { s.appendRow = (r) => { s.getRange(s.getLastRow() + 1, 1, 1, r.length).setValues([r]); }; });
  g.HOK_MEMO_ = null;
  const tab = (n) => ({ [g.KWJ.TAB]: d.kwj, 'SESI BELAJAR': d.sb, [g.HON.TAB_REKAP]: d.rekap, [g.APW.TAB]: d.aw, [g.HOK.TAB]: d.rinci, [g.HON.TAB_BAYAR]: d.byr }[n] || lembarSel([['X']]));
  const unitSiswa = { Ani: 'SMP', Budi: 'LSR' }, pm = g.jadBacaPm_().data;
  // [idMapel, sesi, siswa, nilai, penilai, waktu dinilai, waktu kirim]
  d.jawab = (m, n, siswa, nilai, oleh, dinilai, kirim) => d.jwb.push(['BR1', m, '', 'S' + n, '', 'Diskusi', siswa, 'jawaban', nilai === undefined ? '' : nilai, kirim || '2027-01-13 09:00:00', '', oleh || '', dinilai || '']);
  return gantiG({
    absBaca_: (n) => { const s = tab(n), v = s.getDataRange().getValues(), h = {}; v[0].forEach((x, i) => { h[x] = i; }); return { sh: s, v, h }; }, absId_: () => 'K' + (++d.no),
    absPetaTutor_: () => ({ T1: { id: 'T1', nama: 'Bu Tutor', aktif: true }, T2: { id: 'T2', nama: 'Pak Dua', aktif: true }, T4: { id: 'T4', nama: 'Lama', aktif: false } }),
    absHariIni_: () => d.hari, absWaktu_: () => d.hari + ' 13:05:00', absJamKini_: () => '13:05:00', kwjKini_: () => new Date(d.hari + 'T13:05:00').getTime(), absSim_: () => ({ aktif: true, jamBuka: '', jamTutup: '', kodeBuka: '', tahun: d.per.tahun, semester: d.per.semester }),
    jadTutorHari_: (id, t) => pm.concat(d.pm || []).filter((x) => x.idTutor === id && x.hari === g.jadHariDari_(t) && t !== d.libur).map((x) => Object.assign({ id: 'J' + x.kodeMapel }, x)),
    apwTolakTatapMuka_: () => d.tolak, honProgramRombel_: () => ({ R1: { nama: 'C10' } }), honNamaMapel_: () => ({ MTK: 'Matematika', IPA: 'IPA' }), absKodeCek_: (k) => { if (k !== 'OKE') throw new Error('Kode approval salah.'); return {}; }, absKodeTandai_: () => {},
    nilPetaBm_: () => ({ kelas: { 'R1|MTK': [{ idMapel: 'M1', idRombel: 'BR1', aktif: true }], 'R2|MTK': [{ idMapel: 'M2', idRombel: 'BR2', aktif: true }], 'R1|IPA': [{ idMapel: 'M3', idRombel: 'BR1', aktif: true }] } }),
    pgoFnUnit_: (kunci) => (nama) => String(kunci).split(',').indexOf(unitSiswa[nama]) >= 0, absWbRombel_: () => [{ id: 'W1' }, { id: 'W2' }], ubUnitEf_: (w) => (w === 'W1' ? 'SMP' : 'LSR'),
    kwjMateriSesi_: () => ({ S1: 1, S2: 2, S3: 3 }), getSheetData: () => d.jwb, ndSheetLog_: () => ({ getDataRange: () => ({ getValues: () => d.log }) }), ujBaca_: () => d.aju,
    npKirim_: (k, o) => { d.kabar.push([k, o.ref, (o.tutor || o.siswa || []).join(), o.isi]); },
  }, () => { try { return f(d); } finally { g.HOK_MEMO_ = null; } });
});
const kwjTtm = (id, t) => g.kwjStatus_([id]).tutor[0].ttm.find((x) => x.t === t), kwjSesi = (id, n) => g.kwjStatus_([id]).tutor[0].sesi.find((x) => x.n === n);
tes('v1.204.0 TTM: satu pindaian KS untuk semua kelas hari itu; admin tidak bisa memindai; FO wajib kode; diulang tidak ganda', () => kwjDunia((d) => {
  sama([/Absensi manual/.test(galatDari(() => g.waStafAbsenTutorTtmCatat('AD', { idTutor: 'T1' }))), /tidak dikenali/.test(galatDari(() => g.waStafAbsenTutorTtmCatat('KS', { idTutor: 'X' }))), /Admin|Kepala|Front/.test(galatDari(() => g.waStafAbsenTutorHariData('P1')))], [true, true, true]);
  sama([g.waStafKewajibanInfo('P1').ttm.hadir, kwjTtm('T1', '2027-01-16').status], [false, 'Hari ini']);
  const r = g.waStafAbsenTutorTtmCatat('KS', { idTutor: 'T1' });
  sama([r.sukses, r.kelas.map((k) => k.mapel)], [true, ['Matematika', 'IPA']]);
  sama(d.sb.getDataRange().getValues().slice(1).map((x) => [x[1], x[3], x[4], x[6], x[9]]), [['2027-01-16', 'MTK', 'T1', 'Hadir', 'PM:JMTK'], ['2027-01-16', 'IPA', 'T1', 'Hadir', 'PM:JIPA']], 'dua kelas ikut tercatat');
  sama([g.waStafAbsenTutorTtmCatat('KS', { idTutor: 'T1' }).sudah, d.kwj.getDataRange().getValues().length, d.sb.getDataRange().getValues().length], [true, 2, 3]);
  sama([kwjTtm('T1', '2027-01-16').status, kwjTtm('T1', '2027-01-16').jam, g.waStafKewajibanInfo('P1').ttm.hadir], ['Hadir', '13:05', true]);
  d.hari = '2027-01-23';
  gantiG({ stafDariToken_: () => ({ id: 'FO', nama: 'Petugas', peran: 'Front Office' }) }, () => {
    sama([/salah/.test(galatDari(() => g.waStafAbsenTutorTtmCatat('FO', { idTutor: 'T1' }))), g.waStafAbsenTutorTtmCatat('FO', { idTutor: 'T1', kodeDarurat: 'OKE' }).sukses], [true, true]);
  });
  sama([kwjTtm('T1', '2027-01-23').cara, kwjTtm('T1', '2027-01-30').status], ['Kode darurat', 'Mendatang']);
  d.libur = '2027-01-16';
  const x = kwjTtm('T1', '2027-01-16');
  sama([x.status, x.ditiadakan], ['Hadir', true], 'jadwal ditiadakan sesudah tutor hadir');
}));
tes('v1.204.0 TTM: pengganti hanya untuk TTM bulan yang sama yang belum dihadiri; hari mengawas ujian ditolak dan dihitung dari absen pengawas', () => kwjDunia((d) => {
  d.hari = '2027-01-19';
  sama(kwjTtm('T1', '2027-01-16').status, 'Tidak hadir');
  const r = g.waStafAbsenTutorTtmCatat('KS', { idTutor: 'T1' });
  sama([r.perluGanti, r.pilihan, d.sb.getDataRange().getValues().length], [true, ['2027-01-16', '2027-01-23', '2027-01-30'], 1]);
  sama(/tidak bisa digantikan/.test(galatDari(() => g.waStafAbsenTutorTtmCatat('KS', { idTutor: 'T1', ganti: '2027-02-06' }))), true);
  g.waStafAbsenTutorTtmCatat('KS', { idTutor: 'T1', ganti: '2027-01-16' });
  const x = kwjTtm('T1', '2027-01-16');
  sama([x.status, x.pengganti, d.sb.getDataRange().getValues()[1][1]], ['Hadir', '2027-01-19', '2027-01-19']);
  sama(/tidak punya jadwal/.test(galatDari(() => g.waStafAbsenTutorTtmCatat('KS', { idTutor: 'T2' }))), true);
  d.hari = '2027-01-23'; d.tolak = 'Bertugas sebagai pengawas';
  sama(/pengawas/.test(galatDari(() => g.waStafAbsenTutorTtmCatat('KS', { idTutor: 'T1' }))), true);
  d.aw = lembarSel([['ID PENGAWAS', 'TANGGAL', 'JAM ABSEN'], ['P1', '2027-01-23', '08:10']]);
  sama([kwjTtm('T1', '2027-01-23').status, kwjTtm('T1', '2027-01-23').cara], ['Hadir', 'Pengawas ujian']);
}));
tes('v1.204.0 TTM: absensi manual admin menunggu KS, ditolak bisa diulang, KS langsung berlaku, tanda tangan & alasan wajib', () => kwjDunia((d) => {
  const isi = (x) => Object.assign({ idTutor: 'T1', tanggal: '2027-01-16', alasan: 'Kamera HP Kepala Sekolah rusak.', ttd: KTR_G }, x);
  d.hari = '2027-01-18';
  sama([/Tanda tangan/.test(galatDari(() => g.waStafAbsenTutorManualSimpan('AD', isi({ ttd: '' })))), /minimal 10/.test(galatDari(() => g.waStafAbsenTutorManualSimpan('AD', isi({ alasan: 'rusak' })))), /hari ke belakang/.test(galatDari(() => g.waStafAbsenTutorManualSimpan('AD', isi({ tanggal: '2027-01-09' })))),
    /hari ke belakang/.test(galatDari(() => g.waStafAbsenTutorManualSimpan('AD', isi({ tanggal: '2027-01-23' }))))], [true, true, true, true]);
  sama(g.waStafAbsenTutorHariData('AD').tutor.find((t) => t.id === 'T1').manual, ['2027-01-16']);
  sama([g.waStafAbsenTutorManualSimpan('AD', isi()).menunggu, d.kabar.map((k) => k[0]), kwjTtm('T1', '2027-01-16').status, d.sb.getDataRange().getValues().length], [true, ['kewajiban_admin'], 'Menunggu', 1], 'belum tercatat hadir');
  sama(/menunggu persetujuan/.test(galatDari(() => g.waStafAbsenTutorManualSimpan('AD', isi()))), true);
  const a = g.waStafKewajibanData('KS').menunggu[0];
  sama([a.jenis, a.ttd === KTR_G, /Hanya Kepala/.test(galatDari(() => g.waStafKewajibanPutus('AD', { id: a.id, setuju: true }))), /penolakan/.test(galatDari(() => g.waStafKewajibanPutus('KS', { id: a.id })))], ['TTM', true, true, true]);
  g.waStafKewajibanPutus('KS', { id: a.id, catatan: 'Tidak ada di lokasi.' });
  sama([kwjTtm('T1', '2027-01-16').status, kwjTtm('T1', '2027-01-16').catatan, /sudah diputuskan/.test(galatDari(() => g.waStafKewajibanPutus('KS', { id: a.id, setuju: true })))], ['Tidak hadir', 'Tidak ada di lokasi.', true]);
  g.waStafAbsenTutorManualSimpan('AD', isi());
  sama([g.waStafKewajibanPutus('KS', { id: g.waStafKewajibanData('KS').menunggu[0].id, setuju: true }).menunggu, kwjTtm('T1', '2027-01-16').status, d.sb.getDataRange().getValues().length], [[], 'Hadir', 3]);
  d.hari = '2027-01-23';
  sama([g.waStafAbsenTutorManualSimpan('KS', isi({ tanggal: '' })).menunggu, kwjTtm('T1', '2027-01-23').status], [false, 'Hadir']);
}));
tes('v1.204.0 sesi: Mulai sesi sekali per minggu sesi untuk semua kelas; pesan hanya ke siswa unitnya; sebelum Genap 2026/2027 belum berlaku', () => kwjDunia((d) => {
  const mulai = (n, pesan) => g.waStafKewajibanMulaiSimpan('P2', { n, pesan: pesan || 'Selamat belajar, baca materinya dulu ya.' });
  sama([/minimal 20/.test(galatDari(() => mulai(1, 'Halo'))), /Sesi 1/.test(galatDari(() => mulai(2))), g.waStafKewajibanInfo('P2').sesi.dibuka], [true, true, '']);
  sama([mulai(1).sesi.dibuka, d.kabar[0].slice(0, 1).concat(d.kabar[0][2])], ['2027-01-16 13:05', ['sesi_dibuka', 'W2']], 'T2 hanya memegang Losari');
  mulai(1, 'Pesan kedua yang tidak boleh tersimpan.');
  sama([d.kwj.getDataRange().getValues().length, d.kabar.length, kwjSesi('T2', 1).coba, kwjSesi('T2', 1).status], [2, 1, true, 'Berjalan']);
  d.hari = '2027-02-10';
  sama([/Tidak ada sesi/.test(galatDari(() => mulai(4))), g.waStafKewajibanInfo('P2').sesi, kwjSesi('T2', 1).status, kwjSesi('T2', 3).status, kwjSesi('T2', 3).coba], [true, null, 'Selesai', 'Tidak terlaksana', false], 'kelas tanpa jawaban selesai bila sesinya dibuka');
  d.per = { tahun: '2026/2027', semester: 'Ganjil' };
  sama([g.waStafKewajibanInfo('P1').berlaku, g.waStafKewajibanSaya('P1').saya, g.kwjIngat_(), /semester Genap/.test(galatDari(() => mulai(1)))], [false, null, 0, true]);
}));
tes('v1.204.0 sesi: dinilai tutor sendiri paling lambat 7 hari; akun lain & terlambat tidak dihitung; nilai yang ditimpa admin dibaca dari log', () => kwjDunia((d) => {
  d.jawab('M1', 1, 'Ani', 80, 'Bu Tutor', '2027-01-24 20:00:00'); d.jawab('M1', 1, 'Budi', 80, 'Admin', '2027-01-25 08:00:00'); d.jawab('M2', 1, 'Ani', 80, 'Admin', '2027-01-18 08:00:00'); d.jawab('M3', 1, 'Budi');   // Budi (Losari) di IPA milik T2
  d.log.push(['2027-01-20 10:00:00', 'M1', 'S1', 'Budi', '', 75, '', 'Bu Tutor'], ['2027-01-25 08:00:00', 'M1', 'S1', 'Budi', '', 80, '', 'Admin']);
  d.hari = '2027-01-20';
  sama([kwjSesi('T2', 1).status, kwjSesi('T2', 1).proses, kwjSesi('T2', 1).batas], ['Masa penilaian', 1, '2027-01-24']);
  d.hari = '2027-01-25';
  const s = kwjSesi('T1', 1);
  sama(s.kelas.map((k) => [k.kelas, k.jawaban, k.lain, k.belum, k.selesai]), [['IPA C10', 0, 0, 0, false], ['Matematika C10', 2, 0, 0, true], ['Matematika C11', 1, 1, 0, false]]);
  sama([s.status, s.beres, kwjSesi('T2', 1).status, kwjSesi('T2', 1).kelas[0].belum], ['Sebagian', 1, 'Tidak terlaksana', 1]);
  // jawaban susulan: 7 hari sejak dikirim; dinilai terlambat tidak dihitung
  d.jwb.length = 1; d.jawab('M3', 1, 'Budi', undefined, '', '', '2027-01-28 09:00:00');
  d.hari = '2027-02-02';
  sama([kwjSesi('T2', 1).status, kwjSesi('T2', 1).batas], ['Masa penilaian', '2027-02-04']);
  Object.assign(d.jwb[1], { 8: 70, 11: 'Pak Dua', 12: '2027-02-04 08:00:00' }); d.hari = '2027-02-06';
  sama(kwjSesi('T2', 1).status, 'Selesai');
  d.jwb[1][12] = '2027-02-05 08:00:00';
  sama([kwjSesi('T2', 1).status, kwjSesi('T2', 1).kelas[0].telat], ['Tidak terlaksana', 1]);
  // pengajuan ujian masuk ke sesi saat diajukan
  d.jwb.length = 1;
  const aju = { 'ID Mapel': 'M3', Semester: '2', Waktu: '2027-01-19 08:00:00', 'Nama Siswa': 'Budi', Status: 'Menunggu Tutor', Tutor: '', 'Waktu Tutor': '' };
  d.aju = [aju];
  sama([kwjSesi('T2', 2).kelas[0].belum, kwjSesi('T1', 2).kelas[0].jawaban], [1, 0]);
  Object.assign(aju, { Status: 'Selesai', Tutor: 'Pak Dua', 'Waktu Tutor': '2027-01-21 08:00:00' });
  sama(kwjSesi('T2', 2).status, 'Selesai');
  aju.Tutor = 'Admin';
  sama(kwjSesi('T2', 2).kelas[0].lain, 1);
}));
tes('v1.204.0 koreksi: diajukan tutor, diputuskan KS, tidak bisa setelah honor bulan itu disetujui', () => kwjDunia((d) => {
  const al = 'Saya hadir, HP Kepala Sekolah mati.';
  d.hari = '2027-01-26';
  sama([/minimal 15/.test(galatDari(() => g.waStafKewajibanKoreksiAjukan('P1', { n: 1, alasan: 'x' }))), /belum perlu/.test(galatDari(() => g.waStafKewajibanKoreksiAjukan('P1', { n: 3, alasan: al }))), /belum perlu/.test(galatDari(() => g.waStafKewajibanKoreksiAjukan('P1', { tanggal: '2027-01-30', alasan: al })))], [true, true, true]);
  sama(g.waStafKewajibanKoreksiAjukan('P1', { tanggal: '2027-01-16', alasan: al }).saya.ttm[0].koreksi.status, 'Menunggu');
  g.waStafKewajibanKoreksiAjukan('P1', { n: 1, alasan: al });
  sama([/sudah diajukan/.test(galatDari(() => g.waStafKewajibanKoreksiAjukan('P1', { n: 1, alasan: al }))), d.kabar.length], [true, 2]);
  const m = g.waStafKewajibanData('KS').menunggu;
  m.forEach((x) => g.waStafKewajibanPutus('KS', { id: x.id, setuju: true }));
  sama([m.length, kwjTtm('T1', '2027-01-16').status, kwjSesi('T1', 1).status, kwjSesi('T1', 1).beres], [2, 'Hadir', 'Selesai', 3]);
  d.rekap = lembarSel([['ID REKAP', 'BULAN', 'TUTOR', 'STATUS'], ['H1', '2027-01', 'T1', 'Disetujui']]);
  sama(/tidak bisa dikoreksi/.test(galatDari(() => g.waStafKewajibanKoreksiAjukan('P1', { tanggal: '2027-01-23', alasan: al }))), true);
}));
tes('v1.204.0 pengingat: hari pertama sesi, dua hari terakhir bila belum dibuka, dan menjelang batas penilaian', () => kwjDunia((d) => {
  const ingat = (hari) => { d.hari = hari; d.kabar.length = 0; g.kwjIngat_(); return d.kabar.map((k) => k[1].split('|')[0] + k[2]).sort(); };
  sama([ingat('2027-01-11'), ingat('2027-01-13'), ingat('2027-01-16')], [['kwjaT1', 'kwjaT2'], [], ['kwjbT1', 'kwjbT2']]);
  g.waStafKewajibanMulaiSimpan('P1', { n: 1, pesan: 'Selamat belajar, baca materinya dulu ya.' });
  sama(ingat('2027-01-17'), ['kwjbT2']);
  d.jawab('M3', 1, 'Budi');
  sama(ingat('2027-01-22'), ['kwjnT2']);
}));

// v1.205.0: honor menurut kontrak
const hokDunia = (f) => kwjDunia((d) => gantiG({
  getSheetData: () => d.jwb, absHariIni_: () => { g.HOK_MEMO_ = null; return d.hari; }, honBulanIni_: () => d.hari.slice(0, 7), stafDariToken_: (t) => ({ KY: { id: 'KY', nama: 'Ketua', peran: 'Superadmin' }, AD: { id: 'AD', nama: 'Admin', peran: 'Admin' }, KS: { id: 'KS', nama: 'Kepala Satu, M.Pd', peran: 'Kepala Sekolah' }, P1: { id: 'P1', nama: 'Bu Tutor', peran: 'Tutor' }, P2: { id: 'P2', nama: 'Pak Dua', peran: 'Tutor' } }[t]),
  in2KunciMulai_: () => {}, in2KunciSelesai_: () => {}, in2KunciGagal_: () => {}, honKehadiran_: (b, a) => { const o = {}; g.hokGabung_(b, a, o); return o; },
  honRekening_: () => ({ bank: 'BRI', nomor: '1', atasNama: 'T' }), honTunggakan_: () => { throw new Error('tunggakan tidak boleh diperiksa'); }, kalCekSaldo_: () => {}, kalAkunSah_: (x) => x, kalAkunBawaan_: () => 'TUNAI', keuTrxTab_: () => g.absBaca_('TRX'),
  honFolder_: () => ({ createFile: (b) => { (d.berkas = d.berkas || []).push(b.nama); return { getId: () => 'F' + d.berkas.length }; } }),
  Utilities: Object.assign({}, g.Utilities, { newBlob: (b, m, nama) => ({ nama }), base64Decode: () => [1], formatDate: () => '20270205_100000' }),
}, () => { const baca = g.absBaca_; return gantiG({ absBaca_: (n) => { if (n !== 'TRX') return baca(n); const v = d.trx.getDataRange().getValues(), h = {}; v[0].forEach((x, i) => { h[x] = i; }); return { sh: d.trx, v, h }; } }, () => f(d)); }));
const hokBaris = (s) => { const v = s.getDataRange().getValues(); return v.slice(1).map((r) => v[0].reduce((o, h, i) => Object.assign(o, { [h]: r[i] }), {})); };
const hokBuka = (d, id, n, hari) => { const k = d.hari; d.hari = hari; g.waStafKewajibanMulaiSimpan(id === 'T1' ? 'P1' : 'P2', { n, pesan: 'Selamat datang di sesi minggu ini.' }); d.hari = k; };
const hokHadir = (d, t) => { const k = d.hari; d.hari = t; g.waStafAbsenTutorTtmCatat('KS', { idTutor: 'T1' }); d.hari = k; };
tes('v1.205.0 honor: Januari = 3 sesi + 3 TTM; percobaan tidak dipotong, TTM alpa satu nilai, sesi berjalan belum dipotong; Desember tetap cara lama', () => hokDunia((d) => {
  d.hari = '2027-01-31';
  hokHadir(d, '2027-01-16'); hokHadir(d, '2027-01-30');
  const a = g.honAturan_(), o = g.hokHitung_('2027-01', a).T1;
  sama([g.hokKontrak_('2026-12', a), g.hokKontrak_('2027-01', a), g.hokKontrak_('2027-07', a), g.hokKontrak_('2027-01', { mode: 'kehadiran' })], [false, true, true, false]);
  sama([o.q, o.per, o.potongan, o.total], [6, 42000, 42000, 208000], JSON.stringify(o.sesi.map((s) => [s.n, s.status, s.potong])));
  sama([o.sesi.map((s) => [s.coba, s.potong]), o.tunda.map((x) => x.n)], [[[true, 0], [true, 0], [false, 0]], [3]]);
  sama(g.hokTampil_(o).tidakHadir, ['2027-01-23']);
  sama(g.hokSlip_(o).map((x) => x.label.slice(0, 30)), ['Honor bulanan', 'Kewajiban (nilai per kewajiban', 'Potongan TTM tidak dihadiri: 2']);
  sama(Object.keys(g.hokHitung_('2027-07', a)), [], 'semester berikutnya belum ada');
}));
tes('v1.205.0 honor: hanya sebagian kelas selesai dipotong sebanding; semua gagal = Rp0; tanpa kewajiban = penuh; honor dari kontrak yang disetujui', () => hokDunia((d) => {
  const s = (n, beres, kelas, status) => ({ n, beres, kelas, status: status || 'Sebagian' }), t = (x) => ({ t: '2027-02-06', status: x }), hit = (x) => g.hokSusun_(Object.assign({ honor: 250000, sesi: [], ttm: [], tugas: [], susulan: [] }, x));
  sama([hit({ sesi: [s(4, 1, 3)], ttm: [t('Hadir')] }).potongan, hit({ sesi: [s(4, 0, 3, 'Tidak terlaksana')], ttm: [t('Tidak hadir'), t('Tidak hadir')] }).total, hit({}).total], [83000, 0, 250000]);
  sama(hit({ sesi: [s(4, 3, 3, 'Selesai')], susulan: [{ potong: 400000 }] }).total, 0, 'tidak pernah minus');
  gantiG({ ktrBaca_: () => ({ data: [{ PERIODE: g.arsKunciPer_(d.per), 'ID TUTOR': 'T1', STATUS: 'Disetujui', 'DISETUJUI PADA': 'x', ISI: '{"honor":300000}' }, { PERIODE: g.arsKunciPer_(d.per), 'ID TUTOR': 'T2', STATUS: 'Terkirim', 'DISETUJUI PADA': '', ISI: '{"honor":900000}' }] }) }, () => {
    const h = g.hokHitung_('2027-02', g.honAturan_());
    sama([h.T1.honor, h.T2.honor], [300000, 250000]);
  });
}));
tes('v1.205.0 honor: ditolak sebelum bulannya berakhir atau ada yang menunggu KS; setelah disetujui terkunci; sesi yang kemudian gagal dipotong bulan berikutnya, sekali', () => hokDunia((d) => {
  d.hari = '2027-01-31';
  ['2027-01-16', '2027-01-23', '2027-01-30'].forEach((t) => hokHadir(d, t));
  g.waStafHonorHitung('AD', '2027-01');
  const id = (b) => hokBaris(d.rekap).find((r) => r.TUTOR === 'T1' && r.BULAN === b)['ID REKAP'];
  sama([hokBaris(d.rekap).map((r) => r.STATUS), /belum berakhir/.test(galatDari(() => g.waStafHonorSetujui('KY', id('2027-01'))))], [['Draft', 'Draft'], true]);
  d.hari = '2027-02-02';
  g.waStafHonorHitung('AD', '2027-01');
  d.kwj.getRange(d.kwj.getLastRow() + 1, 1, 1, g.KWJ.HDR.length).setValues([g.KWJ.HDR.map((h) => ({ ID: 'Z', JENIS: 'KOREKSI', PERIODE: g.kwjPeriode_(d.per), 'ID TUTOR': 'T1', SESI: '1', STATUS: 'Menunggu' }[h] || ''))]);
  g.HOK_MEMO_ = null;
  sama(/menunggu keputusan/.test(galatDari(() => g.waStafHonorSetujui('KY', id('2027-01')))), true);
  d.kwj.getRange(d.kwj.getLastRow(), g.KWJ.HDR.indexOf('STATUS') + 1).setValue('Ditolak'); g.HOK_MEMO_ = null;
  g.waStafHonorSetujui('KY', id('2027-01'));
  sama([hokBaris(d.rekap).find((r) => r.TUTOR === 'T1').STATUS, g.hokBaca_().HONOR['2027-01|T1'].o.total, g.hokBaca_().HONOR['2027-01|T1'].o.tunda.map((x) => x.n)], ['Disetujui', 250000, [3]]);
  sama([g.hokKoreksiTutup_('T1', 1, '2027-01'), g.hokKoreksiTutup_('T1', 3, '2027-01'), g.hokKoreksiTutup_('T1', 0, '2027-01'), g.hokKoreksiTutup_('T2', 1, '2027-01')], [true, false, true, false]);
  d.hari = '2027-03-01'; g.HOK_MEMO_ = null;
  const f = g.hokHitung_('2027-02', g.honAturan_()).T1, mar = g.hokHitung_('2027-03', g.honAturan_()).T1;
  sama([f.susulan, f.tuntas, mar.susulan], [[{ n: 3, bulan: '2027-01', beres: 0, kelas: 3, potong: 42000 }], [3], []], 'Maret tidak ikut menagih selama Februari terbuka');
  g.waStafHonorHitung('AD', '2027-02'); g.waStafHonorHitung('AD', '2027-02');
  sama(hokBaris(d.rekap).filter((r) => r.TUTOR === 'T1').length, 2, 'dihitung dua kali tidak ganda');
  d.rekap.getRange(hokBaris(d.rekap).findIndex((r) => r.TUTOR === 'T1' && r.BULAN === '2027-02') + 2, 4).setValue('Disetujui');
  sama([g.hokHitung_('2027-03', g.honAturan_()).T1.susulan, g.hokKoreksiTutup_('T1', 3, '2027-01')], [[], true], 'sudah ditagih di Februari');
}));
tes('v1.205.0 honor: tugas UAS diperiksa KS per kelas dan menahan persetujuan sampai diperiksa; rincian tersimpan dipakai setelah semester berganti atau tutor berhenti', () => hokDunia((d) => {
  sama([/Kepala Sekolah/.test(galatDari(() => g.waStafKewajibanTugasPutus('AD', { idTutor: 'T1' }))), /belum dimulai/.test(galatDari(() => g.waStafKewajibanTugasPutus('KS', { idTutor: 'T1', kode: 'KOREKSI UAS' })))], [true, true]);
  const uas = g.ktrSesi_(d.per).find((s) => s.jenis === 'UAS'), b = uas.a.slice(0, 7);
  d.hari = uas.a;
  let o = g.hokHitung_(b, g.honAturan_()).T1;
  sama([o.q, o.per, o.tugas.map((t) => t.diperiksa), g.hokHalangan_(b, o).some((x) => /belum diperiksa/.test(x))], [3, 83000, [false, false], true]);
  sama(/belum selesai/.test(galatDari(() => g.waStafKewajibanTugasPutus('KS', { idTutor: 'T1', kode: 'KOREKSI UAS', belum: ['IPA C10'] }))), true);
  g.waStafKewajibanTugasPutus('KS', { idTutor: 'T1', kode: 'KOREKSI UAS', belum: ['IPA C10', 'bukan kelasnya'], catatan: 'Belum dikoreksi' });
  g.waStafKewajibanTugasPutus('KS', { idTutor: 'T1', kode: 'NILAI RAPOR' });
  o = g.hokHitung_(b, g.honAturan_()).T1;
  sama([o.tugas.map((t) => [t.diperiksa, t.potong]), o.potongan], [[[true, 28000], [true, 0]], 28000]);
  sama([g.hokBekukan_() > 0, g.hokBekukan_()], [true, 0], 'yang sama tidak ditulis ulang');
  const peta = d.peta; d.peta = { 'R1|IPA': { LSR: 'T2' } }; g.HOK_MEMO_ = null;
  const k = g.hokHitung_(b, g.honAturan_()).T1;
  sama([k.berhenti, k.sesi[0].status, k.potongan], [true, 'Tidak terlaksana', 111000], 'berhenti di minggu UAS: hanya yang dikerjakan');
  d.peta = peta; g.HOK_MEMO_ = null;
  sama(gantiG({ taBaca_: () => ({ label: '2027/2028' }) }, () => g.hokHitung_(b, g.honAturan_()).T1.arsip), true, 'kalender tahun ajaran berikutnya sudah dipasang');
  sama(/gangguan/.test(galatDari(() => gantiG({ kwjStatus_: () => { throw new Error('gangguan'); } }, () => g.hokHitung_(b, g.honAturan_())))), true, 'gangguan baca tidak diam-diam memakai rincian lama');
  d.per = { tahun: '2027/2028', semester: 'Ganjil' };
  sama([g.hokHitung_(b, g.honAturan_()).T1.total, g.hokHitung_(b, g.honAturan_()).T1.arsip], [222000, true]);
}));
tes('v1.205.0 bayar: tunai wajib tanda tangan (rekening kosong), transfer wajib bukti; honor sebelum kontrak tetap seperti dulu', () => hokDunia((d) => {
  [['H1', '2027-01', 'T1'], ['H2', '2027-01', 'T2'], ['H0', '2026-12', 'T1']].forEach((r) => d.rekap.appendRow([r[0], r[1], r[2], 'Disetujui', 3, '', 250000, '', '', '']));
  sama([/tanda tangan/.test(galatDari(() => g.waStafHonorBayar('AD', 'H1', { metode: 'Tunai' }))), /bukti transfer/.test(galatDari(() => g.waStafHonorBayar('AD', 'H1', { metode: 'Transfer' }))), hokBaris(d.byr).length], [true, true, 0]);
  sama(g.waStafHonorBayar('AD', 'H1', { metode: 'Tunai', ttd: KTR_G }).lunas, true);
  const b = hokBaris(d.byr)[0];
  sama([b.METODE, b['REKENING TUJUAN'], b.BUKTI, /^TTD_2027-01_T1/.test(d.berkas[0]), /tunai/.test(d.kabar.slice(-1)[0][3]), hokBaris(d.rekap)[0].STATUS], ['Tunai', '', 'F1', true, true, 'Dibayar']);
  g.waStafHonorBayar('AD', 'H2', { metode: 'Transfer', bukti: 'data:image/png;base64,AAAA' });
  g.waStafHonorBayar('AD', 'H0', { metode: 'Transfer' });
  sama(hokBaris(d.byr).map((x) => x.BUKTI), ['F1', 'F2', '']);
}));
tes('v1.205.0 kuitansi honor: memuat tanda tangan penerima tunai; tutor hanya miliknya; yang dibatalkan ditolak', () => hokDunia((d) => {
  d.rekap.appendRow(['H1', '2027-01', 'T1', 'Dibayar', 3, '', 250000, '', '', '']);
  [['B1', 'H1', '2027-02-05', 250000, 'Tunai', '', 'F1', 'X1', ''], ['B2', 'H1', '2027-02-05', 1000, 'Transfer', 'BRI', 'F2', 'X1', 'salah']].forEach((r) => d.byr.appendRow(r));
  gantiG({ keuSemua_: () => [{ id: 'X1', jenis: 'Pengeluaran', jumlah: 250000, pihak: 'Bu Tutor' }], keuSah_: () => true, kwTerbitkan_: () => [{ nomor: 'KW-1', kode: 'K', ttd: {} }], kwKonteks_: () => ({ kat: {}, wb: {}, akun: {}, lembaga: {} }), kwIsi_: (x, no) => ({ nomor: no.nomor, cara: 'Kas' }),
    DriveApp: { getFileById: () => ({ getName: () => 'TTD_2027-01_T1.png', getBlob: () => ({ getBytes: () => [1] }) }) }, Utilities: Object.assign({}, g.Utilities, { base64Encode: () => 'AQ==' }) }, () => {
    sama(g.waStafHonorKuitansi('P1', 'B1').kwitansi, [{ nomor: 'KW-1', cara: 'Tunai', penerima: { nama: 'Bu Tutor', gambar: 'AQ==' } }]);
    sama([/tidak tersedia/.test(galatDari(() => g.waStafHonorKuitansi('P2', 'B1'))), /dibatalkan/.test(galatDari(() => g.waStafHonorKuitansi('AD', 'B2')))], [true, true]);
  });
}));
tes('v1.205.0 jadwal: pertama kali diam, libur baru dikabarkan sekali beserta kewajibannya, yang sudah lewat tidak', () => hokDunia((d) => {
  d.hari = '2027-01-20';
  sama([g.hokJadwalKabar_(''), hokBaris(d.rinci).filter((r) => r.JENIS === 'JADWAL').length], [[], 2]);
  d.libur = '2027-01-30';
  sama(g.hokKabari_('Rapat dinas'), ['T1']);
  const k = d.kabar.filter((x) => x[0] === 'jadwal_tutor');
  sama([k.length, k[0][2], /TTM ditiadakan: .*30/.test(k[0][3]), /Januari dari 6 menjadi 5/.test(k[0][3]), /Honor bulanan tidak berubah/.test(k[0][3])], [1, 'T1', true, true, true], k[0][3]);
  sama([g.hokKabari_('lagi'), d.kabar.filter((x) => x[0] === 'jadwal_tutor').length], [[], 1]);
  d.libur = '2027-01-16';
  sama([g.hokKabari_('').length, /TTM baru/.test(d.kabar.slice(-1)[0][3]), /16 Januari/.test(d.kabar.slice(-1)[0][3])], [1, true, false], 'tanggal lewat tidak disebut');
  const s = g.ktrSesi_(d.per), x = { sesi: s, ttm: [] }, y = { sesi: s.map((q) => (q.n > 5 ? Object.assign({}, q, { a: g.ujtTambahHari_(q.a, 7), b: g.ujtTambahHari_(q.b, 7) }) : q)), ttm: [] };
  sama(/^Sesi 6 sampai \d+ bergeser/.test(g.hokBeda_(x, y, d.hari)[0]), true);
  d.per = { tahun: '2026/2027', semester: 'Ganjil' };
  sama(g.hokKabari_('x'), [], 'sebelum kontrak memakai pesan lama');
}));
tes('v1.212.0 kelola pengguna: status terkirim; ampuan semester berjalan dan rencana semester berikutnya per akun', () => rpgDunia((d) => {
  const akun = { T1: [{ id: 'U1' }], T2: [{ id: 'U2' }] };
  gantiG({ pgoAkunTutor_: () => akun, taGantiPada_: () => '2027-01-11', wajibAdmin_: () => ({}), ssoSelaraskanSemua_: () => {}, mapelAktifSemua_: () => [], izRingkasPeran_: () => [], tgTambahanTutor_: () => false,
    bacaEnrollment_: () => [{ idPengguna: 'U1', idMapel: 'M1' }], bacaPengguna_: () => [{ id: 'U1', nama: 'Satu', peran: 'Tutor', status: 'Aktif', hp: '', kode: 'X' }, { id: 'U3', nama: 'Tiga', peran: 'Tutor', status: 'Nonaktif', hp: '', kode: 'X' }] }, () => {
    const a = g.waAdminDaftar('T');
    sama(a.pengguna.map((p) => [p.status, p.jumlahMapel, p.kode]), [['Aktif', 1, ''], ['Nonaktif', 0, '']]);
    sama(a.ampuSemester, { kini: 'Semester Ganjil 2026/2027', lanjut: null }, 'belum ditutup: tidak ada rencana');
    d.tutup = true;
    const P = '2026/2027|Genap', simpan = (m, t) => g.waStafRencanaPengampuSimpan('T', { periode: P, baris: [{ idRombel: 'R1', kodeMapel: m, unit: 'SMP', idTutor: t }] });
    simpan('MTK', 'T2'); simpan('IPA', 'T2');
    sama(g.rpgAmpuPengguna_(), { kini: 'Semester Ganjil 2026/2027', lanjut: { nama: 'Semester Genap 2026/2027', mulai: '2027-01-11', tetap: false, isi: { U2: [{ nama: 'IPA', n: 1 }, { nama: 'MTK', n: 1 }] } } });
    g.waStafRencanaPengampuTetapkan('T', { periode: P, kosong: 0 });
    d.kini = { tahun: '2026/2027', semester: 'Genap' };
    const b = g.rpgAmpuPengguna_();
    sama([b.kini, b.lanjut.tetap, b.lanjut.mulai], ['Semester Ganjil 2026/2027', true, ''], 'semester berganti, pengampu belum diterapkan');
    g.rpgTerapkan_(g.rpgJatuhTempo_());
    sama(g.rpgAmpuPengguna_(), { kini: 'Semester Genap 2026/2027', lanjut: null });
  });
}));
tes('v1.213.0 data diri tutor: wajib sampai NIK dan alamat lengkap, tersimpan di Data Induk, NIK tutor lain ditolak', () => {
  const H = ['ID TUTOR', 'NIK', 'NAMA TUTOR', 'ALAMAT'], s = lembarSel([H, ['T1', '', 'A', ''], ['T2', '3209000000000002', 'B', 'Desa Losari RT 1 RW 1']]), log = [];
  const user = { P1: { id: 'P1', nama: 'A', peran: 'Tutor' }, P2: { id: 'P2', nama: 'B', peran: 'Tutor' }, AD: { id: 'AD', nama: 'Admin', peran: 'Admin' } };
  let hdr = null;
  gantiG({ stafDariToken_: (t) => user[t], absTutorSaya_: (p) => ({ P1: { id: 'T1' }, P2: { id: 'T2' } }[p.id] || null), absLupakan_: () => {}, in2Oleh_: () => {}, catat_: (...a) => log.push(a.join(' ')),
    absBaca_: () => { const v = s.getDataRange().getValues().map((r) => r.slice()), h = {}; (hdr || v[0]).forEach((x, i) => { h[x] = i; }); return { sh: s, v, h }; } }, () => {
    sama([g.dtdKurang_(user.P1), g.dtdKurang_(user.P2), g.dtdKurang_(user.AD)], [true, false, false]);
    const simpan = (nik, alamat) => galatDari(() => g.waStafDataDiriSimpan('P1', { nik, alamat })), al = 'Desa Sampiran RT 1 RW 2';
    sama([/16 angka/.test(simpan('12', al)), /16 angka/.test(simpan('1111111111111111', al)), /alamat/.test(simpan('3209000000000001', 'x')), /tutor lain/.test(simpan('3209000000000002', al))], [true, true, true, true]);
    sama(g.dtdKurang_(user.P1), true, 'yang ditolak tidak tersimpan');
    sama(g.waStafDataDiriSimpan('P1', { nik: '3209 0000 0000 0001', alamat: ' Desa  Sampiran RT 1 RW 2 ' }).wajib, false);
    sama([g.waStafDataDiri('P1'), g.dtdKurang_(user.P1)], [{ nama: 'A', nik: '3209000000000001', alamat: al, wajib: false }, false]);
    sama([s.getDataRange().getValues()[2][1], log.length, /3209|Sampiran/.test(log[0])], ['3209000000000002', 1, false], 'baris lain utuh, log tanpa isi data');
    sama(/hanya untuk tutor/.test(galatDari(() => g.waStafDataDiri('AD'))), true);
    hdr = ['ID TUTOR', 'NIK', 'NAMA TUTOR'];
    sama(g.dtdKurang_(user.P1), false, 'kolom belum ada: tidak mengunci');
    sama(gantiG({ absBaca_: () => { throw new Error('gangguan'); } }, () => g.dtdKurang_(user.P1)), false);
  });
});

console.log('\n' + lulus + ' lulus, ' + gagal + ' gagal');
process.exit(gagal ? 1 : 0);
