# Alat Dapodik: tarik data siswa & mapel, kirim nilai

Mengambil daftar peserta didik dari **Web Service resmi Dapodik** di komputer yang sama, lalu mengirimnya ke TH.E-Course
(atau membuat `.xlsx`) untuk menu *Impor Dapodik* dan *Laporan Data Induk vs Dapodik*. Pengiriman langsung juga membawa mapel per rombel
(`getRombonganBelajar`) untuk menu *Mapel vs Dapodik*; bila mapel gagal diambil, data siswa tetap dikirim. Tarikan hanya membaca Dapodik.

## Pemakaian

1. Di Dapodik, buka **Pengaturan > Web Service**, lalu buat akses untuk aplikasi ini dan salin tokennya.
2. Di TH.E-Course, buka **Impor Dapodik > Buat kunci** (Admin), lalu salin kuncinya. Kunci hanya tampil sekali.
3. Klik dua kali `Tarik-Dapodik.wsf`. Saat pertama kali, tempel token lalu kunci (tidak ditampilkan). Jangan kirim keduanya lewat chat.
4. Buka **Laporan Data Induk vs Dapodik** atau **Impor Dapodik**, lalu tekan **Pakai kiriman terakhir**.
   Data Induk baru berubah setelah admin memeriksa pratinjau dan menekan **Terapkan**.

Tanpa kunci (tekan Enter) atau dengan `-Excel`, hasilnya berkas di folder `Dapodik TH.E-Course` untuk diunggah manual. Berkas yang sama
dibuat bila pengiriman gagal. Hapus berkasnya setelah selesai, karena berisi NIK dan data pribadi.

Pemeriksaan layanan nilai (hanya membaca, tampil sebagai teks): `powershell -ExecutionPolicy Bypass -File tarik_dapodik.ps1 -Cek`.
Pilihan lain untuk `Tarik-Dapodik.wsf`: `-GantiToken`, `-GantiKunci`, `-Npsn 12345678`.

## Tombol di web

1. Di web TH.E-Course (Admin, komputer Windows), buka **Impor Dapodik**, buat kunci, lalu tekan **Unduh alat**.
2. Di komputer Dapodik, ekstrak ZIP-nya dan klik dua kali `Pasang-Alat-Dapodik.wsf`. Cukup sekali per pengguna Windows, tanpa hak administrator.
   Windows bisa memperingatkan bahwa penerbitnya tidak dikenal karena alat ini tidak bertanda tangan digital.
3. Setelah itu tekan **Tarik dari Dapodik** di web dan izinkan browser membuka alatnya. Pratinjau terbuka sendiri setelah kiriman diterima.

Pemasang mendaftarkan tautan `thecourse-dapodik:` di HKCU. Isi tautan tidak diteruskan ke alat, jadi situs lain paling jauh hanya memicu
tarikan biasa atau membuka pengiriman nilai yang baru disiapkan admin (tetap menunggu tombol **Kirim** ditekan). Setelah alat diperbarui, unduh dan pasang lagi. Mencopot beserta token dan kuncinya: `Pasang-Alat-Dapodik.wsf -Copot`.

## Kirim nilai

1. Di web (Admin, komputer Dapodik), buka **Mapel vs Dapodik**, buka satu rombel, lalu tekan **Kirim nilai**. Pilih mapelnya dan tekan **Siapkan**.
2. Tekan **Buka alat Dapodik** (atau jalankan `Tarik-Dapodik.wsf -Nilai`). Alat membaca Dapodik dan menampilkan jumlah nilai yang baru, diganti, sama, dan dilewati.
3. Tekan **Kirim** untuk menulis. **Batal**, Enter, Esc, atau tanda silang membatalkan tanpa mengubah apa pun.
   `Tarik-Dapodik.wsf` memakai jendela yang sama.

Nilai akhir diisikan sama ke Pengetahuan dan Keterampilan. Mata evaluasi dibuat bila belum ada. Setelah ditulis, tiap mapel dibaca ulang;
bila ada yang tidak tersimpan, mapel berikutnya tidak dikirim. Buat cadangan (backup) Dapodik sebelum pengiriman pertama.

## Terjadwal

Jalankan sekali secara manual dulu supaya token dan kunci tersimpan, lalu buat tugas di **Penjadwal Tugas** Windows dengan pengguna yang sama:

- Program: `conhost.exe`
- Argumen: `--headless powershell.exe -NoProfile -ExecutionPolicy Bypass -File "<folder ini>\tarik_dapodik.ps1" -Otomatis`

`-Otomatis` tidak bertanya dan tidak membuat berkas Excel. Hasilnya dicatat di `.thecourse-dapodik\log.txt` tanpa data siswa.

## Pengaman

- Token dan kunci disimpan terenkripsi di `.thecourse-dapodik` (folder pengguna), hanya terbaca oleh pengguna Windows yang sama.
- Kunci hanya bisa mengirim data dan mengambil sekali nilai yang baru disiapkan admin (30 menit). Server menyimpan sidiknya saja; admin bisa mengganti atau mencabutnya di menu Impor Dapodik.
- Server menyimpan satu kiriman terakhir di Drive pemilik Apps Script (`DapodikKirim.gs`). Mencabut kunci memindahkannya ke Sampah Drive.
- Alamat Dapodik selain komputer ini dan alamat server selain Google Apps Script ditolak. Data tidak lengkap tidak dikirim.
- Kolom yang tidak disediakan Web Service tidak ditulis. Saat impor biodata, isian yang kosong atau tidak ada di berkas tidak menghapus
  isi lama (`bioSimpanDariDapodik_`); hanya nilai yang terisi yang menimpa.

Sudah dicoba dengan Dapodik 2027 asli (23 Desember 2026): RT, RW, dusun, kelurahan, kecamatan, dan kode pos tidak disediakan.
Tes: `node tool/dapodik/tes_tarik.js` (bagian `jendela` membuka jendela sungguhan dan menekan tombolnya lewat `tes_jendela.ps1`).
