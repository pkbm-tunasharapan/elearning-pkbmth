// Tes ujung ke ujung tarik_dapodik.ps1 (Windows): server Dapodik tiruan -> .xlsx -> pembaca impor asli (apps_script/Dapodik.gs).
//   node tool/dapodik/tes_tarik.js [powershell|pwsh] [tarik|nilai|jendela]   (tanpa pilihan: semuanya; bagian boleh dijalankan bersamaan)
'use strict';
const fs = require('fs'), os = require('os'), path = require('path'), vm = require('vm'), http = require('http'), zlib = require('zlib');
const { spawn, spawnSync } = require('child_process');

const g = vm.createContext({});
vm.runInContext(fs.readFileSync(path.join(__dirname, '../../apps_script/Dapodik.gs'), 'utf8'), g);

function unzip(b) {   // cukup untuk arsip kecil: baca direktori pusat
  const out = {}; let e = b.length - 22;
  while (b.readUInt32LE(e) !== 0x06054b50) e--;
  let p = b.readUInt32LE(e + 16);
  for (let i = b.readUInt16LE(e + 10); i > 0; i--) {
    const cara = b.readUInt16LE(p + 10), uk = b.readUInt32LE(p + 20), n = b.readUInt16LE(p + 28), lok = b.readUInt32LE(p + 42);
    const awal = lok + 30 + b.readUInt16LE(lok + 26) + b.readUInt16LE(lok + 28), isi = b.subarray(awal, awal + uk);
    out[b.toString('utf8', p + 46, p + 46 + n)] = (cara ? zlib.inflateRawSync(isi) : isi).toString('utf8');
    p += 46 + n + b.readUInt16LE(p + 30) + b.readUInt16LE(p + 32);
  }
  return out;
}
const TOKEN = 'token-uji';
const siswa = (i, x) => Object.assign({ peserta_didik_id: 'pd-' + i, nama: 'Siswa ' + i, nipd: String(i), jenis_kelamin: i % 2 ? 'L' : 'P', nisn: '00' + (10000000 + i),
  nik: '32090' + (10000000000 + i), tempat_lahir: 'Cirebon', tanggal_lahir: '2010-05-04', agama_id_str: 'Islam', nomor_telepon_seluler: '081200000001', nomor_telepon_rumah: null,
  nama_ayah: 'Ayah', pekerjaan_ayah_id_str: 'Petani', nama_ibu: 'Ibu', pekerjaan_ibu_id_str: '', nama_wali: null, pekerjaan_wali_id_str: null, sekolah_asal: 'SDN 1', anak_keberapa: 2, nama_rombel: 'B 9' }, x || {});
const KUNCI = 'dpk1_' + 'ab'.repeat(32);
let dpk = null;   // Dapodik tiruan yang menyimpan nilai (tes kirim nilai)
let jawab, jawabMapel, minta, terima, balas;   // balas: jawaban server TH.E-Course tiruan
const srv = http.createServer((q, r) => {
  if (q.url.startsWith('/exec') || q.url.startsWith('/hasil')) {
    let b = ''; q.on('data', (d) => { b += d; }); q.on('end', () => { terima.push([q.method, q.url, b, q.headers.authorization]); balas(q, r, b); });
    return;
  }
  minta.push([q.method, q.url, q.headers.authorization]);
  if (dpk) { let b = ''; q.on('data', (d) => { b += d; }); q.on('end', () => dpk(q, r, b)); return; }
  (q.url.startsWith('/WebService/getRombonganBelajar') ? jawabMapel : jawab)(q, r);
});
// seperti Apps Script: POST -> 302 -> GET jawaban
const course = (isi) => (q, r) => { if (q.method === 'POST') { r.statusCode = 302; r.setHeader('Location', '/hasil?x=1'); r.end(); } else r.end(JSON.stringify(isi)); };
const belajar = (i, x) => Object.assign({ pembelajaran_id: 'pb-' + i, mata_pelajaran_id: 300110000 + i, mata_pelajaran_id_str: 'Mapel ' + i, nama_mata_pelajaran: 'Lokal ' + i, ptk_id_str: 'Guru \u00e9', jam_mengajar_per_minggu: '4' }, x || {});
const ROMBEL = [{ rombongan_belajar_id: 'rb-1', nama: 'B 9', semester_id: '20261', tingkat_pendidikan_id_str: 'Kelas 9', jenis_rombel_str: 'Kelas', pembelajaran: [belajar(1), belajar(2, { jam_mengajar_per_minggu: null })] },
  { rombongan_belajar_id: 'rb-2', nama: 'B 8', semester_id: '20261', pembelajaran: [belajar(3)] }, { rombongan_belajar_id: 'rb-3', nama: 'B 7', semester_id: '20261', pembelajaran: [] },
  { rombongan_belajar_id: 'rb-0', nama: 'B 9', semester_id: '20252', pembelajaran: [belajar(9)] }];
// Dapodik tiruan: menyimpan mata evaluasi & nilai seperti Web Service asli (balasan bergaya teks PHP)
function dapodikTiruan(o) {
  const st = { matev: o.matev || [], nilai: o.nilai || [], post: [] };
  const rombel = [{ rombongan_belajar_id: 'rb-11', nama: 'C11', semester_id: '20261', pembelajaran: [{ pembelajaran_id: 'pb-mtk', mata_pelajaran_id: 401000000, mata_pelajaran_id_str: 'Matematika (Umum)' }, { pembelajaran_id: 'pb-bin', mata_pelajaran_id: 300110000, mata_pelajaran_id_str: 'Bahasa Indonesia' }],
    anggota_rombel: [1, 2, 3].map((i) => ({ anggota_rombel_id: 'ag-' + i, peserta_didik_id: 'pd-' + i })) },
  { rombongan_belajar_id: 'rb-eko', nama: 'C11-EKO', semester_id: '20261', pembelajaran: [{ pembelajaran_id: 'pb-eko', mata_pelajaran_id: 401250100, mata_pelajaran_id_str: 'Ekonomi' }], anggota_rombel: [{ anggota_rombel_id: 'ae-1', peserta_didik_id: 'pd-1' }] }];
  st.fungsi = (q, r, b) => {
    const u = new URL(q.url, 'http://x'), fn = u.pathname.split('/').pop(), p = u.searchParams, kirim = (rows) => r.end(JSON.stringify({ results: rows.length, rows }));
    if (q.headers.authorization !== 'Bearer ' + TOKEN || p.get('npsn') !== 'P9908207') return r.end('Access denied');
    if (fn === 'getPesertaDidik') return kirim([1, 2, 3, 4].map((i) => siswa(i, { nama_rombel: 'C11' })));
    if (fn === 'getRombonganBelajar') return kirim(rombel);
    if (fn === 'getPengguna') return kirim(o.pengguna || [{ pengguna_id: 'op-1', peran_id_str: 'Operator Sekolah', password: 'RAHASIA' }, { pengguna_id: 'ks', peran_id_str: 'Kepala Sekolah' }]);
    if (p.get('semester_id') !== '20261') return r.end('{"success":false}');
    if (o.rusak === fn) { r.statusCode = 400; return r.end('{"success":false,"message":"Token ' + TOKEN + ' bermasalah"}'); }
    if (fn === 'getMatevNilai') {   // seperti Dapodik asli: 0 baris dijawab HTTP 400
      const m = st.matev.filter((x) => !p.get('a_dari_template') || String(x.a_dari_template) === p.get('a_dari_template'));
      if (m.length) return kirim(m);
      r.statusCode = 400; return r.end('{"success":false,"http_code":400,"status_code":"Bad Request","message":"Template tidak ditemukan"}');
    }
    if (fn === 'getNilai') return kirim(st.nilai.filter((n) => p.get('table') === 'rapor' && n.id_evaluasi === p.get('id_evaluasi')));
    const d = JSON.parse(b); st.post.push([fn, d]);
    if (o.tolak && o.tolak(fn, d, st)) { r.statusCode = 200; return r.end("{'success' : false, 'message' : 'ditolak uji'}"); }
    if (fn === 'postMatevRapor') st.matev.push(d);
    else if (fn === 'postNilai' && p.get('table') === 'rapor') {
      const x = Object.assign({}, d); if (o.tanpaPsim) delete x.nilai_psim_angka;
      x.nilai_kognitif_angka = Number(d.nilai_kognitif_angka).toFixed(2);
      const ada = st.nilai.find((n) => n.nilai_id === d.nilai_id); if (ada) Object.assign(ada, x); else st.nilai.push(x);
    } else { r.statusCode = 404; return r.end('x'); }
    r.end("{'success' : true, 'message' : 'ok'}");
  };
  return st;
}
const PAKET = { ada: true, id: 'paket-uji-0001', semester: '20261', rombel: 'C11', oleh: 'Admin', kkm: 70,
  mapel: [{ kode: 'MTK', nama: 'Matematika', rombelId: 'rb-11', pembelajaranId: 'pb-mtk', kodeDapodik: '401000000' }, { kode: 'BIND', nama: 'Bahasa Indonesia', rombelId: 'rb-11', pembelajaranId: 'pb-bin', kodeDapodik: '300110000' },
    { kode: 'EKO', nama: 'Ekonomi', rombelId: 'rb-eko', pembelajaranId: 'pb-eko', kodeDapodik: '401250100' }],
  siswa: [{ nisn: '0010000001', nama: 'Siswa 1', tgl: '2010-05-04', n: [80, 0, 91] }, { nisn: '', nama: 'siswa  2', tgl: '2010-05-04', n: [75, null, 60] }, { nisn: '0010000003', nama: 'Siswa 3', tgl: '2010-05-04', n: [88, 90, null] },
    { nisn: '0010000004', nama: 'Siswa 4', tgl: '2010-05-04', n: [70, null, null] }] };
// server TH.E-Course tiruan untuk paket nilai; laporan disimpan di st.lapor
const courseNilai = (st, paket) => { let isi; return (q, r, b) => {
  if (q.method !== 'POST') return r.end(JSON.stringify(isi));
  const d = JSON.parse(b);
  if (d.fn === 'waDapodikNilaiAmbil') isi = { ok: true, data: d.args[0] === KUNCI && paket ? paket : { ada: false } };
  else if (d.fn === 'waDapodikNilaiLapor') { st.lapor = d.args; isi = { ok: true, data: { diterima: true } }; }
  else isi = { ok: true, data: { jumlah: 30 } };
  r.statusCode = 302; r.setHeader('Location', '/hasil?x=1'); r.end();
}; };

const json = (rows, hasil) => (q, r) => { r.setHeader('Content-Type', 'application/json'); r.end(JSON.stringify({ results: hasil === undefined ? rows.length : hasil, rows })); };

function jalan(exe, folder, alamat, kirim, masuk, klik, env) {
  return new Promise((ok, tolak) => {
    const c = spawn(exe, ['-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', path.join(__dirname, 'tarik_dapodik.ps1'), '-Alamat', alamat || 'http://localhost:' + srv.address().port, '-Folder', folder, '-TanpaBuka'].concat(kirim || ['-Excel']),
      { env: Object.assign({}, process.env, { DAPODIK_TOKEN: TOKEN, DAPODIK_KUNCI_KIRIM: KUNCI, TEMP: sementara, TMP: sementara }, env) });
    let t = ''; c.stdout.on('data', (d) => { t += d; }); c.stderr.on('data', (d) => { t += d; });
    if (masuk !== undefined) c.stdin.end(masuk);
    let ui = '', uiSelesai = Promise.resolve();   // klik: langkah di jendela alat (tes_jendela.ps1)
    if (klik) uiSelesai = new Promise((beres) => {
      const u = spawn('powershell', ['-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', path.join(__dirname, 'tes_jendela.ps1'), '-Proses', c.pid, '-Langkah', klik].concat(process.env.FOTO ? ['-Foto', path.join(process.env.FOTO, exe + '-' + (++foto))] : []));
      u.stdout.on('data', (d) => { ui += d; }); u.stderr.on('data', (d) => { ui += d; }); u.on('close', (k) => { if (k) c.kill(); beres(); });
    });
    c.on('error', tolak); c.on('close', async (kode) => { await uiSelesai; ok({ kode, t, ui, berkas: fs.existsSync(folder) ? fs.readdirSync(folder) : [] }); });
  });
}
let gagal = 0, foto = 0, sementara = os.tmpdir();
const cek = (nama, benar, info) => { if (!benar) gagal++; console.log((benar ? '  ok    ' : '  GAGAL ') + nama + (benar ? '' : ' -> ' + JSON.stringify(info))); };

const bagian = process.argv[3], ikut = (b) => !bagian || bagian === b;
(async () => {
  await new Promise((ok) => srv.listen(0, 'localhost', ok));
  const dasar = fs.mkdtempSync(path.join(os.tmpdir(), 'dapodik-'));
  sementara = path.join(dasar, 'temp'); fs.mkdirSync(sementara);
  try {
    for (const exe of process.argv[2] ? [process.argv[2]] : ['powershell', 'pwsh']) {
      let n = 0; const folder = () => path.join(dasar, exe + (++n));
      const rows = Array.from({ length: 1500 }, (_, i) => siswa(i + 1));
      rows[0].nama = 'Nur\u2019aini <A> & "B" \u00e9'; rows[1].nisn = null; rows[2].nama_rombel = null; rows.push(siswa(1, { nama_rombel: 'B 8' }));
      minta = []; jawab = json(rows); jawabMapel = json(ROMBEL); terima = [];
      let h, k, u;
      const tujuan = ['-Server', 'http://localhost:' + srv.address().port + '/exec'];
      if (ikut('tarik')) {
      try { h = await jalan(exe, folder()); } catch (e) { console.log('  lewat ' + exe + ' tidak terpasang'); continue; }
      cek(exe + ': selesai, satu berkas', h.kode === 0 && h.berkas.length === 1, h);
      if (h.kode) continue;
      cek(exe + ': hanya satu GET dengan token Bearer', JSON.stringify(minta) === JSON.stringify([['GET', '/WebService/getPesertaDidik?npsn=P9908207', 'Bearer ' + TOKEN]]), minta);
      cek(exe + ': token tidak tercetak', !h.t.includes(TOKEN), h.t);
      cek(exe + ': -Excel tidak mengirim apa pun', !terima.length, terima.length);
      const isi = unzip(fs.readFileSync(path.join(dasar, exe + n, h.berkas[0])));
      const pd = g.dpkPesertaDidik_(g.dpkBacaSheet_(isi['xl/worksheets/sheet1.xml'], []));
      const a = pd[0];
      cek(exe + ': jumlah tanpa baris berulang', pd.length === 1500, pd.length);
      cek(exe + ': isi terbaca utuh', JSON.stringify([a.nama, a.nisn, a.nik, a.tgl, a.jk, a.rombel, a.hp, a.ayah, a.kerjaAyah, a.ibu, a.kerjaIbu, a.anakKe, a.sekolahAsal]) ===
        JSON.stringify([rows[0].nama, rows[0].nisn, rows[0].nik, '2010-05-04', 'L', 'B9', '081200000001', 'Ayah', 'Petani', 'Ibu', '', '2', 'SDN 1']), a);
      cek(exe + ': kolom yang tidak disediakan tidak ada di berkas', a.alamat === '' && /Tidak disediakan Web Service[^\n]*Alamat/.test(h.t) && !isi['xl/worksheets/sheet1.xml'].includes('>Alamat<'), h.t.slice(-900));
      cek(exe + ': ringkasan memberi peringatan', /1 peserta didik tanpa NISN/.test(h.t) && /1 peserta didik tanpa Rombel/.test(h.t) && /1 baris berulang/.test(h.t), h.t.slice(-900));

      // pengiriman langsung
      minta = []; terima = []; balas = course({ ok: true, data: { jumlah: 1500, waktu: '2026-12-24 08:00:00' } });
      h = await jalan(exe, folder(), null, tujuan);
      const kirim = JSON.parse((terima[0] || [, , '{}'])[2]);
      cek(exe + ': terkirim tanpa meninggalkan berkas', h.kode === 0 && /TERKIRIM/.test(h.t) && !h.berkas.length && !fs.readdirSync(sementara).filter((x) => /^dapodik-/.test(x)).length, h);
      cek(exe + ': satu POST berisi kunci, jawaban diambil dengan GET tanpa kunci', terima.length === 2 && terima[0][0] === 'POST' && kirim.fn === 'waDapodikKirim' && kirim.args[0] === KUNCI &&
        terima[1][0] === 'GET' && terima[1][2] === '' && !terima[1][1].includes(KUNCI), terima.map((x) => x.slice(0, 2)));
      cek(exe + ': token Dapodik tidak ikut terkirim; rahasia tidak tercetak', !JSON.stringify(terima).includes(TOKEN) && !h.t.includes(TOKEN) && !h.t.includes(KUNCI), h.t);
      const pk = g.dpkPesertaDidik_(g.dpkBacaSheet_(unzip(Buffer.from((kirim.args || [])[1] || '', 'base64'))['xl/worksheets/sheet1.xml'], []));
      cek(exe + ': isi kiriman sama dengan berkas Excel', JSON.stringify(pk) === JSON.stringify(pd), pk.length);
      const mp = JSON.parse(Buffer.from((kirim.args || [])[2] || '', 'base64').toString('utf8') || '{}');
      cek(exe + ': mapel semester terbaru ikut terkirim', kirim.args.length === 3 && minta.map((x) => x[1]).join() === '/WebService/getPesertaDidik?npsn=P9908207,/WebService/getRombonganBelajar?npsn=P9908207' &&
        JSON.stringify(mp) === JSON.stringify({ semester: '20261', rombel: [{ id: 'rb-1', nama: 'B 9', tingkat: 'Kelas 9', jenis: 'Kelas', mapel: [{ id: 'pb-1', kode: '300110001', nama: 'Mapel 1', lokal: 'Lokal 1', guru: 'Guru \u00e9', jam: '4' },
          { id: 'pb-2', kode: '300110002', nama: 'Mapel 2', lokal: 'Lokal 2', guru: 'Guru \u00e9', jam: '' }] },
        { id: 'rb-2', nama: 'B 8', tingkat: '', jenis: '', mapel: [{ id: 'pb-3', kode: '300110003', nama: 'Mapel 3', lokal: 'Lokal 3', guru: 'Guru \u00e9', jam: '4' }] }, { id: 'rb-3', nama: 'B 7', tingkat: '', jenis: '', mapel: [] }] }) &&
        /3 mapel di 3 rombel/.test(h.t), [mp, minta, h.t]);
      jawab = json(rows.slice(0, 30));   // cukup data kecil untuk sisanya
      balas = course({ ok: true, data: { jumlah: 30 } });
      for (const [nama, j] of [['ditolak', (q, r) => { r.statusCode = 404; r.end(); }], ['tanpa isian pembelajaran', json([{ nama: 'B 9', semester_id: '20261' }])]]) {
        terima = []; jawabMapel = j; h = await jalan(exe, folder(), null, tujuan);
        cek(exe + ': mapel ' + nama + ' -> siswa tetap terkirim, ada peringatan', h.kode === 0 && /TERKIRIM/.test(h.t) && /mapel tidak ikut terkirim/.test(h.t) && JSON.parse(terima[0][2]).args[2] === '', h);
      }
      jawabMapel = json(ROMBEL);
      const gagalKirim = [['kunci ditolak', course({ ok: false, error: 'Kunci pengiriman Dapodik tidak berlaku.' }), /tidak berlaku/], ['server lama', course({ ok: false, error: 'Fungsi tidak diizinkan: waDapodikKirim' }), /belum mendukung/],
        ['jumlah tidak cocok', course({ ok: true, data: { jumlah: 3 } }), /mencatat 3/], ['jawaban bukan JSON', (q, r) => r.end('<html>'), /tidak dikenali/],
        ['HTTP 500', (q, r) => { r.statusCode = 500; r.end(); }, /HTTP 500/], ['dialihkan ke luar', (q, r) => { r.statusCode = 302; r.setHeader('Location', 'https://contoh.test/x'); r.end(); }, /alamat yang tidak dikenali/]];
      for (const [nama, b, pola] of gagalKirim) {
        terima = []; balas = b; h = await jalan(exe, folder(), null, tujuan);
        cek(exe + ': kirim gagal (' + nama + ') -> kode 1, berkas cadangan ada', h.kode === 1 && h.berkas.length === 1 && pola.test(h.t) && !/TERKIRIM/.test(h.t) && terima.filter((x) => x[0] === 'POST').length === 1, [h, terima.length]);
      }
      for (const luar of ['http://script.google.com/exec', 'https://script.google.com.contoh.test/exec', 'https://contoh.test/exec']) {
        h = await jalan(exe, folder(), null, ['-Server', luar]);
        cek(exe + ': server ' + luar + ' ditolak', h.kode === 1 && /Alamat server/.test(h.t), h);
      }

      }
      jawab = json(rows.slice(0, 30)); jawabMapel = json(ROMBEL);
      if (ikut('nilai')) {
      // tombol web: pemasang mendaftarkan tautan tanpa meneruskan isinya, dan bisa dicopot
      const reg = 'HKCU:\\Software\\TheCourseUji-' + process.pid + '-' + exe, rumah = path.join(dasar, 'pasang ' + exe);
      const ps = (...a) => { const x = spawnSync(exe, ['-NoProfile', '-ExecutionPolicy', 'Bypass', ...a], { encoding: 'utf8' }); return { kode: x.status, t: (x.stdout || '') + (x.stderr || '') }; };
      const pasang = (...a) => ps('-File', path.join(__dirname, 'pasang.ps1'), '-Folder', rumah, '-Registri', reg, '-TanpaTarik', ...a);
      try {
        const p1 = pasang(), p2 = pasang();
        const isiReg = ps('-Command', `$k = Get-Item -LiteralPath '${reg}\\thecourse-dapodik'; $k.GetValue(''); $k.GetValueNames() -contains 'URL Protocol'; (Get-Item -LiteralPath '${reg}\\thecourse-dapodik\\shell\\open\\command').GetValue('')`).t.trim().split(/\r?\n/);
        cek(exe + ': alat terpasang (boleh diulang)', p1.kode === 0 && p2.kode === 0 && fs.existsSync(path.join(rumah, 'tarik_dapodik.ps1')) && /^URL:/.test(isiReg[0]) && isiReg[1] === 'True', [p1, p2, isiReg]);
        cek(exe + ': perintah tautan tetap, isi tautan tidak diteruskan', isiReg[2].endsWith('-File "' + path.join(rumah, 'tarik_dapodik.ps1') + '" -DariWeb -Jendela') && /conhost\.exe" --headless ".*powershell\.exe" /.test(isiReg[2]) && !isiReg[2].includes('%'), isiReg[2]);
        fs.writeFileSync(path.join(rumah, 'token.txt'), 'x'); fs.writeFileSync(path.join(rumah, 'milik-lain.txt'), 'x');
        const c = pasang('-Copot');
        cek(exe + ': pencopotan membuang alat dan token saja', c.kode === 0 && JSON.stringify(fs.readdirSync(rumah)) === '["milik-lain.txt"]' && /False/.test(ps('-Command', `Test-Path -LiteralPath '${reg}\\thecourse-dapodik'`).t), c);
      } finally { ps('-Command', `if (Test-Path -LiteralPath '${reg}') { Remove-Item -LiteralPath '${reg}' -Recurse -Force }`); }
      terima = []; balas = courseNilai({}, null);   // tidak ada nilai yang disiapkan -> tarikan biasa
      const dua = await Promise.all([jalan(exe, folder(), null, tujuan.concat('-DariWeb')), jalan(exe, folder(), null, tujuan.concat('-DariWeb'))]);
      cek(exe + ': dari web dibuka dua kali bersamaan -> hanya satu yang mengirim', dua.filter((x) => x.kode === 0 && /TERKIRIM/.test(x.t)).length === 1 && dua.filter((x) => x.kode === 1 && /Tarikan lain/.test(x.t)).length === 1 &&
        terima.filter((x) => /waDapodikKirim"/.test(x[2])).length === 1, dua);

      }
      // ---------- kirim nilai ----------
      const nilaiJalan = async (o, masuk, pilihan, paket, klik) => {
        const st = dapodikTiruan(o); dpk = st.fungsi; minta = []; terima = []; balas = courseNilai(st, paket === undefined ? PAKET : paket);
        try { st.h = await jalan(exe, folder(), null, tujuan.concat(pilihan || '-Nilai'), masuk, klik); } finally { dpk = null; }
        st.jml = (x) => { const m = ((st.lapor || [])[2] || {}).mapel || []; return m.map((k) => [k.kode, k.baru, k.ubah, k.sama, k.gagal, k.lewat].join(' ')).join('|'); };
        return st;
      };
      k = await nilaiJalan({}, 'KIRIM\n');
      const isiAwal = () => ({ matev: JSON.parse(JSON.stringify(k.matev)), nilai: JSON.parse(JSON.stringify(k.nilai)) });
      if (ikut('nilai')) {
      cek(exe + ': nilai terkirim, laporan benar', k.h.kode === 0 && /NILAI SELESAI/.test(k.h.t) && k.jml() === 'MTK 3 0 0 0 1|BIND 2 0 0 0 0|EKO 1 0 0 0 1' && k.lapor[1] === PAKET.id && k.lapor[2].batal === false, [k.h, k.lapor]);
      cek(exe + ': Pengetahuan = Keterampilan, nilai 0 ikut, kosong tidak', JSON.stringify(k.nilai.map((n) => [n.anggota_rombel_id, Number(n.nilai_kognitif_angka), n.nilai_psim_angka])) ===
        JSON.stringify([['ag-1', 80, 80], ['ag-2', 75, 75], ['ag-3', 88, 88], ['ag-1', 0, 0], ['ag-3', 90, 90], ['ae-1', 91, 91]]), k.nilai);
      cek(exe + ': mata evaluasi dibuat di rombel masing-masing atas nama operator', JSON.stringify(k.matev.map((m) => [m.nm_mata_evaluasi, m.rombongan_belajar_id, m.pembelajaran_id, m.no_urut, m.kkm_kognitif, m.kkm_psikomotorik, m.updater_id])) ===
        JSON.stringify([['Matematika (Umum)', 'rb-11', 'pb-mtk', 1, 70, 70, 'op-1'], ['Bahasa Indonesia', 'rb-11', 'pb-bin', 2, 70, 70, 'op-1'], ['Ekonomi', 'rb-eko', 'pb-eko', 1, 70, 70, 'op-1']]), k.matev);
      cek(exe + ': rapor_ke dan a_beku sama dengan isian aplikasi Dapodik', k.nilai.every((n) => n.rapor_ke === 0 && n.a_beku === 0), k.nilai);
      cek(exe + ': rahasia tidak tercetak, laporan tanpa nama siswa', !k.h.t.includes(TOKEN) && !k.h.t.includes(KUNCI) && !k.h.t.includes('RAHASIA') && !JSON.stringify(terima).includes(TOKEN) && !JSON.stringify(k.lapor).includes('Siswa'), k.h.t);
      u = await nilaiJalan(isiAwal(), '');
      cek(exe + ': diulang -> sudah sama, tidak menulis apa pun', u.h.kode === 0 && !u.post.length && u.jml() === 'MTK 0 0 3 0 1|BIND 0 0 2 0 0|EKO 0 0 1 0 1', [u.h, u.lapor]);
      const beda = isiAwal(); beda.nilai[0].nilai_psim_angka = 10; beda.nilai[1].nilai_kognitif_angka = '20'; beda.nilai[1].a_beku = 1; beda.matev[1].a_dari_template = 0;
      u = await nilaiJalan(beda, 'KIRIM\n');
      cek(exe + ': nilai lama yang beda diganti di baris yang sama, yang dibekukan tidak', /akan DIGANTI/.test(u.h.t) && u.post.length === 1 && u.post[0][1].nilai_id === k.nilai[0].nilai_id && u.nilai.length === 6 && u.jml() === 'MTK 0 1 1 0 2|BIND 0 0 2 0 0|EKO 0 0 1 0 1', [u.h, u.post, u.lapor]);
      for (const [nama, masuk] of [['Enter', '\n'], ['huruf kecil', 'kirim\n'], ['tanpa masukan', '']]) {
        u = await nilaiJalan({}, masuk);
        cek(exe + ': konfirmasi ' + nama + ' -> batal, Dapodik tidak ditulis', u.h.kode === 0 && !u.post.length && /DIBATALKAN/.test(u.h.t) && u.lapor[2].batal === true, [u.h, u.post, u.lapor]);
      }
      u = await nilaiJalan({ tanpaPsim: true }, 'KIRIM\n');
      cek(exe + ': Keterampilan tidak tersimpan -> ketahuan dan berhenti di mapel pertama', u.h.kode === 1 && /hanya tersimpan di Pengetahuan/.test(u.h.t) && u.post.length === 4 && u.jml() === 'MTK 0 0 0 3 1|BIND 0 0 0 2 0|EKO 0 0 0 1 1' && /Keterampilan tidak/.test(u.lapor[2].pesan), [u.h, u.lapor]);
      u = await nilaiJalan({ tolak: (fn) => fn === 'postMatevRapor' }, 'KIRIM\n');
      cek(exe + ': mata evaluasi ditolak -> nilai tidak dikirim, tidak diulang', u.h.kode === 1 && u.post.length === 1 && !u.nilai.length && /ditolak uji/.test(u.h.t), [u.h, u.post]);
      u = await nilaiJalan({ tolak: (fn, d) => d.anggota_rombel_id === 'ag-2' }, 'KIRIM\n');
      cek(exe + ': satu nilai ditolak -> yang lain di mapel itu tersimpan, mapel berikutnya ditahan', u.h.kode === 1 && u.jml() === 'MTK 2 0 0 1 1|BIND 0 0 0 2 0|EKO 0 0 0 1 1', [u.h, u.lapor]);
      u = await nilaiJalan({ pengguna: [{ pengguna_id: 'a', peran_id_str: 'Operator Sekolah' }, { pengguna_id: 'b', peran_id_str: 'Operator Sekolah' }] }, 'KIRIM\n');
      cek(exe + ': dua operator tanpa mata evaluasi -> tidak menebak', u.h.kode === 1 && !u.post.length && /Akun pengubah/.test(u.h.t) && /Akun pengubah/.test(u.lapor[2].pesan), u.h);
      for (const fn of ['getMatevNilai', 'getNilai']) {
        u = await nilaiJalan(Object.assign(isiAwal(), { rusak: fn }), 'KIRIM\n');
        cek(exe + ': ' + fn + ' ditolak dengan alasan lain -> berhenti, alasan tampil tanpa token', u.h.kode === 1 && !u.post.length && u.h.t.includes(fn + ' (HTTP 400). Alasannya: ') && /bermasalah/.test(u.h.t) && !u.h.t.includes(TOKEN) && !JSON.stringify(u.lapor).includes(TOKEN), [u.h, u.lapor]);
      }
      u = await nilaiJalan(isiAwal(), '', '-Cek');
      cek(exe + ': -Cek hanya membaca, tanpa nama siswa dan rahasia', u.h.kode === 0 && !u.post.length && !terima.length && minta.every((x) => x[0] === 'GET') && /C11: 2 mata evaluasi/.test(u.h.t) && !/Siswa \d|RAHASIA|Berkas:/.test(u.h.t) && !u.h.t.includes(TOKEN), u.h);
      const ganda = isiAwal(); ganda.matev.push(Object.assign({}, ganda.matev[0], { id_evaluasi: 'lain' }));
      const paketGeser = JSON.parse(JSON.stringify(PAKET)); paketGeser.mapel[1].pembelajaranId = 'pb-hilang';
      u = await nilaiJalan(ganda, '', '-Nilai', paketGeser);
      cek(exe + ': mata evaluasi ganda dan mapel yang berubah dilewati', u.h.kode === 0 && !u.post.length && u.jml() === 'MTK 0 0 0 0 4|BIND 0 0 0 0 2|EKO 0 0 1 0 1' && /lebih dari satu mata evaluasi/.test(u.h.t) && /sudah berubah/.test(u.h.t), [u.h, u.lapor]);
      u = await nilaiJalan({}, 'KIRIM\n\n', '-DariWeb');
      cek(exe + ': tombol web mendahulukan nilai yang disiapkan', u.h.kode === 0 && /NILAI SELESAI/.test(u.h.t) && !terima.some((x) => /waDapodikKirim"/.test(x[2])), u.h);
      u = await nilaiJalan({}, '', '-Nilai', null);
      cek(exe + ': -Nilai tanpa paket -> berhenti', u.h.kode === 1 && /Belum ada nilai yang disiapkan/.test(u.h.t) && !minta.length, u.h);
      }
      // ---------- jendela ----------
      if (ikut('jendela')) {
      const diJendela = (o, klik, paket) => nilaiJalan(o, '', ['-Nilai', '-Jendela'], paket, klik);
      u = await diJendela({}, 'Ya,Tidak');
      cek(exe + ': jendela -> tombol Kirim menulis, hasil tampil', u.h.kode === 0 && u.jml() === 'MTK 3 0 0 0 1|BIND 2 0 0 0 0|EKO 1 0 0 0 1' && /Kirim nilai C11 ke Dapodik \| Semester Ganjil 2026\/2027/.test(u.h.ui) && /Kirim 6 nilai/.test(u.h.ui) && /\[2\].*6 nilai tersimpan/.test(u.h.ui) && /Siswa 4/.test(u.h.ui), [u.h, u.lapor]);
      const ubah = isiAwal(); ubah.nilai[0].nilai_psim_angka = 10;
      for (const [nama, klik] of [['Batal', 'Tidak,Tidak'], ['tanda silang', 'Silang']]) {
        u = await diJendela(JSON.parse(JSON.stringify(ubah)), klik);
        cek(exe + ': jendela -> ' + nama + ' tidak menulis apa pun', u.h.kode === 0 && !u.post.length && u.lapor[2].batal === true && /1 nilai yang sudah ada di Dapodik akan diganti/.test(u.h.ui), [u.h, u.post, u.lapor]);
      }
      u = await diJendela({ tolak: (fn, d) => d.anggota_rombel_id === 'ag-2' }, 'Ya,Tidak');
      cek(exe + ': jendela -> kegagalan tampil', u.h.kode === 1 && /\[2\].*Pengiriman berhenti\. Matematika.*Gagal/.test(u.h.ui), [u.h, u.lapor]);
      terima = []; balas = course({ ok: false, error: 'Kunci pengiriman Dapodik tidak berlaku.' });
      h = await jalan(exe, folder(), null, tujuan.concat('-Jendela'), '', 'Tidak');
      cek(exe + ': jendela -> tarikan gagal tampil', h.kode === 1 && /Gagal\. .*tidak berlaku/.test(h.ui), h);
      // pertama kali: token dan kunci diminta di jendela, tersimpan terenkripsi; tarikan bersih menutup sendiri
      const rumahJ = path.join(dasar, 'rumah ' + exe); fs.mkdirSync(rumahJ);
      terima = []; jawab = json([siswa(1)]); jawabMapel = json(ROMBEL); balas = course({ ok: true, data: { jumlah: 1 } });
      h = await jalan(exe, folder(), null, tujuan.concat('-Jendela'), '', 'Isi:' + TOKEN + ',Isi:' + KUNCI,
        { DAPODIK_TOKEN: '', DAPODIK_KUNCI_KIRIM: '', PSModuleAnalysisCachePath: path.join(rumahJ, 'modul'), USERPROFILE: rumahJ, HOMEDRIVE: rumahJ.slice(0, 2), HOMEPATH: rumahJ.slice(2) });
      const simpan = ['token.txt', 'kunci-kirim.txt'].map((n) => { try { return fs.readFileSync(path.join(rumahJ, '.thecourse-dapodik', n), 'utf8'); } catch (e) { return ''; } });
      cek(exe + ': jendela -> token & kunci diminta, terenkripsi, lalu terkirim dan menutup sendiri', h.kode === 0 && /TERKIRIM/.test(h.t) && /\[1\].*Tempel token.*\[2\].*Tempel kunci/s.test(h.ui) && simpan.every((x) => x.length > 50 && !x.includes(TOKEN) && !x.includes(KUNCI)) &&
        !(h.t + h.ui).includes(TOKEN) && !(h.t + h.ui).includes(KUNCI), [h, simpan.map((x) => x.length)]);
      }

      // pemasang: kabar terpasang di jendela yang sama, tanpa menarik data
      if (ikut('jendela')) {
        terima = []; minta = [];
        h = await jalan(exe, folder(), null, tujuan.concat('-Jendela', '-Terpasang'), '', 'Tidak');
        cek(exe + ': jendela -> kabar terpasang, Dapodik dan server tidak dihubungi', h.kode === 0 && /Alat Dapodik terpasang\./.test(h.ui) && !terima.length && !minta.length, [h, terima, minta]);
      }

      if (!ikut('tarik')) continue;
      const tanpaNik = siswa(1); delete tanpaNik.nik;
      const tolak = [['akses ditolak', (q, r) => r.end('Access denied - You are not authorized'), /menolak akses/], ['data tidak lengkap', json([siswa(1)], 5), /tidak lengkap/],
        ['nol siswa', json([]), /0 peserta didik/], ['isian wajib hilang', json([tanpaNik]), /isian wajib "NIK"/], ['bukan data', (q, r) => r.end('<html>'), /bukan data/],
        ['HTTP 500', (q, r) => { r.statusCode = 500; r.end('x'); }, /HTTP 500/], ['dialihkan', (q, r) => { r.statusCode = 302; r.setHeader('Location', '/lain'); r.end(); }, /HTTP 302/]];
      for (const [nama, j, pola] of tolak) {
        minta = []; jawab = j; h = await jalan(exe, folder());
        cek(exe + ': ' + nama + ' -> tanpa berkas', h.kode === 1 && !h.berkas.length && pola.test(h.t) && minta.length === 1, [h, minta]);
      }
      minta = []; h = await jalan(exe, folder(), 'http://contoh.test:5774');
      cek(exe + ': alamat luar ditolak sebelum mengirim token', h.kode === 1 && /komputer ini/.test(h.t) && !minta.length, h);
    }
  } finally { srv.close(); fs.rmSync(dasar, { recursive: true, force: true }); }
  console.log(gagal ? gagal + ' gagal' : 'semua lulus');
  process.exit(gagal ? 1 : 0);
})();
