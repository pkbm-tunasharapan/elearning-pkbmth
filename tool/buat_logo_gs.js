// Membuat apps_script/LogoKop.gs dari assets/logo_kop.png (logo yang sama dengan watermark cetakan aplikasi).
// Jalankan ulang bila logo diganti:  node tool/buat_logo_gs.js
// (tes backend gagal bila LogoKop.gs tidak sama dengan assets/logo_kop.png)
'use strict';
const fs = require('fs');
const path = require('path');
const akar = path.resolve(__dirname, '..');
const b64 = fs.readFileSync(path.join(akar, 'assets', 'logo_kop.png')).toString('base64');
const isi = '// DIBUAT OTOMATIS oleh tool/buat_logo_gs.js dari assets/logo_kop.png - jangan diubah manual.\n' +
  '// v1.148.0: watermark logo lembaga di setiap halaman PDF yang dibuat server (penawaran & Nota Kesepahaman mitra).\n' +
  'var LOGO_KOP_B64 = \'' + b64 + '\';\n';
fs.writeFileSync(path.join(akar, 'apps_script', 'LogoKop.gs'), isi);
console.log('apps_script/LogoKop.gs ditulis (' + b64.length + ' karakter base64).');

// v1.156.3: logo berwarna berlatar transparan (dari assets/logo_rapor.jpg) untuk header email pendaftar.
const b64s = fs.readFileSync(path.join(akar, 'assets', 'logo_surel.png')).toString('base64');
fs.writeFileSync(path.join(akar, 'apps_script', 'LogoSurel.gs'),
  '// DIBUAT OTOMATIS oleh tool/buat_logo_gs.js dari assets/logo_surel.png - jangan diubah manual.\n' +
  '// v1.156.3: logo berwarna (sampul rapor) berlatar transparan untuk header email pendaftar referral.\n' +
  'var LOGO_SUREL_B64 = \'' + b64s + '\';\n');
console.log('apps_script/LogoSurel.gs ditulis (' + b64s.length + ' karakter base64).');
