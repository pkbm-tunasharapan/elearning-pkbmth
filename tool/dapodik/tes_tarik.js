// Tes ujung ke ujung tarik_dapodik.ps1 (Windows): server Dapodik tiruan -> .xlsx -> pembaca impor asli (apps_script/Dapodik.gs).
//   node tool/dapodik/tes_tarik.js [powershell|pwsh]   (tanpa pilihan: keduanya)
'use strict';
const fs = require('fs'), os = require('os'), path = require('path'), vm = require('vm'), http = require('http'), zlib = require('zlib');
const { spawn } = require('child_process');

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
let jawab, minta;
const srv = http.createServer((q, r) => { minta.push([q.method, q.url, q.headers.authorization]); jawab(q, r); });
const json = (rows, hasil) => (q, r) => { r.setHeader('Content-Type', 'application/json'); r.end(JSON.stringify({ results: hasil === undefined ? rows.length : hasil, rows })); };

function jalan(exe, folder, alamat) {
  return new Promise((ok, tolak) => {
    const c = spawn(exe, ['-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', path.join(__dirname, 'tarik_dapodik.ps1'), '-Alamat', alamat || 'http://localhost:' + srv.address().port, '-Folder', folder, '-TanpaBuka'],
      { env: Object.assign({}, process.env, { DAPODIK_TOKEN: TOKEN }) });
    let t = ''; c.stdout.on('data', (d) => { t += d; }); c.stderr.on('data', (d) => { t += d; });
    c.on('error', tolak); c.on('close', (kode) => ok({ kode, t, berkas: fs.existsSync(folder) ? fs.readdirSync(folder) : [] }));
  });
}
let gagal = 0;
const cek = (nama, benar, info) => { if (!benar) gagal++; console.log((benar ? '  ok    ' : '  GAGAL ') + nama + (benar ? '' : ' -> ' + JSON.stringify(info))); };

(async () => {
  await new Promise((ok) => srv.listen(0, 'localhost', ok));
  const dasar = fs.mkdtempSync(path.join(os.tmpdir(), 'dapodik-'));
  try {
    for (const exe of process.argv[2] ? [process.argv[2]] : ['powershell', 'pwsh']) {
      let n = 0; const folder = () => path.join(dasar, exe + (++n));
      const rows = Array.from({ length: 1500 }, (_, i) => siswa(i + 1));
      rows[0].nama = 'Nur\u2019aini <A> & "B" \u00e9'; rows[1].nisn = null; rows[2].nama_rombel = null; rows.push(siswa(1, { nama_rombel: 'B 8' }));
      minta = []; jawab = json(rows);
      let h;
      try { h = await jalan(exe, folder()); } catch (e) { console.log('  lewat ' + exe + ' tidak terpasang'); continue; }
      cek(exe + ': selesai, satu berkas', h.kode === 0 && h.berkas.length === 1, h);
      if (h.kode) continue;
      cek(exe + ': hanya satu GET dengan token Bearer', JSON.stringify(minta) === JSON.stringify([['GET', '/WebService/getPesertaDidik?npsn=P9908207', 'Bearer ' + TOKEN]]), minta);
      cek(exe + ': token tidak tercetak', !h.t.includes(TOKEN), h.t);
      const isi = unzip(fs.readFileSync(path.join(dasar, exe + n, h.berkas[0])));
      const pd = g.dpkPesertaDidik_(g.dpkBacaSheet_(isi['xl/worksheets/sheet1.xml'], []));
      const a = pd[0];
      cek(exe + ': jumlah tanpa baris berulang', pd.length === 1500, pd.length);
      cek(exe + ': isi terbaca utuh', JSON.stringify([a.nama, a.nisn, a.nik, a.tgl, a.jk, a.rombel, a.hp, a.ayah, a.kerjaAyah, a.ibu, a.kerjaIbu, a.anakKe, a.sekolahAsal]) ===
        JSON.stringify([rows[0].nama, rows[0].nisn, rows[0].nik, '2010-05-04', 'L', 'B9', '081200000001', 'Ayah', 'Petani', 'Ibu', '', '2', 'SDN 1']), a);
      cek(exe + ': kolom yang tidak disediakan tidak ada di berkas', a.alamat === '' && /Tidak disediakan Web Service[^\n]*Alamat/.test(h.t) && !isi['xl/worksheets/sheet1.xml'].includes('>Alamat<'), h.t.slice(-900));
      cek(exe + ': ringkasan memberi peringatan', /1 peserta didik tanpa NISN/.test(h.t) && /1 peserta didik tanpa Rombel/.test(h.t) && /1 baris berulang/.test(h.t), h.t.slice(-900));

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
