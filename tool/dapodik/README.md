# Penarik data siswa Dapodik

Mengambil daftar peserta didik dari **Web Service resmi Dapodik** di komputer yang sama, lalu membuat `.xlsx` untuk menu
*Impor Dapodik* dan *Laporan Data Induk vs Dapodik* di TH.E-Course. Hanya membaca: Dapodik tidak diubah.

## Pemakaian

1. Di Dapodik, buka **Pengaturan > Web Service**, lalu buat akses untuk aplikasi ini dan salin tokennya.
2. Klik dua kali `Tarik-Dapodik.cmd`. Saat pertama kali, tempel token (tidak ditampilkan). Jangan kirim token lewat chat.
3. Berkas tersimpan di folder `Dapodik TH.E-Course` di folder pengguna Windows.
4. Mulai dari menu **Laporan Data Induk vs Dapodik** (tidak mengubah data). Bila cocok, pakai **Impor Dapodik** dan periksa pratinjaunya.
5. Hapus berkasnya setelah selesai, karena berisi NIK dan data pribadi.

Mengganti token: `Tarik-Dapodik.cmd -GantiToken`. NPSN lain: `Tarik-Dapodik.cmd -Npsn 12345678`.

## Pengaman

- Token disimpan terenkripsi di `.thecourse-dapodik` (folder pengguna), hanya terbaca oleh pengguna Windows yang sama.
- Alamat selain komputer ini ditolak. Bila data tidak lengkap atau isian wajib tidak ada, berkas tidak dibuat.
- Kolom yang tidak disediakan Web Service tidak ditulis. Saat impor biodata, isian yang kosong atau tidak ada di berkas tidak menghapus
  isi lama (`bioSimpanDariDapodik_`); hanya nilai yang terisi yang menimpa.

Sudah dicoba dengan Dapodik 2027 asli (23 Desember 2026): RT, RW, dusun, kelurahan, kecamatan, dan kode pos tidak disediakan.
Tes: `node tool/dapodik/tes_tarik.js`.
