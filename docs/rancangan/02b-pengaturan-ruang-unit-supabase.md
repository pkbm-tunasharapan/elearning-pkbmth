# Rancangan 02b: Pengaturan lembaga dan ruang belajar (+ unit belajar) ke Supabase

Status: **disetujui 17 Des 2026** (ketiga keputusan §7: ya). Migrasi sudah diterapkan; Apps Script lewat PR. Lihat §8.

## 1. Tujuan

Melanjutkan Rancangan 02 dengan mesin yang sama (`IndukDua.gs`, sakelar `induk2_sumber`):

- pengaturan lembaga;
- ruang belajar;
- unit belajar, yang menjadi induk setiap ruang belajar.

Supabase menjadi sumber utama dan Sheet menjadi salinan. Logo dan berkas lain tetap di Google Drive. Supabase hanya menyimpan
alamat atau ID berkasnya, sesuai arahan bahwa semua yang berurusan dengan penyimpanan tetap di Google.

## 2. Kondisi sekarang (hasil pemeriksaan 17 Des 2026)

| Tab | Baris | Kolom | Catatan |
|---|---|---|---|
| PENGATURAN | 1 (ID `PKBM`) | 17 | Lihat rincian di bawah tabel. |
| RUANG BELAJAR | 5 | 6 | KODE, NAMA, UNIT (→ UNIT BELAJAR), KAPASITAS, KETERANGAN, AKTIF. |
| UNIT BELAJAR | 3 | 9 | AKTIF/UTAMA berisi `Ya`/`Tidak`. KOORDINATOR = daftar ID pengguna (`USR-…`) dipisah koma. |

Rincian PENGATURAN:

- Kolom: identitas lembaga, tahun pelajaran/semester, jam absensi global, honor per hadir, kop kwitansi, LOGO/LOGO KOP, NO WA.
- LOGO berisi jalur gambar AppSheet. LOGO KOP berisi ID berkas Drive.

Datanya bersih: semua UNIT di ruang belajar menunjuk unit yang ada, dan tidak ada kode ganda.

Pembaca dan penulis yang ditemukan:

- **Pembaca PENGATURAN** (semuanya lewat `simTab_('PENGATURAN')` + `getDisplayValues`):
  - `absSimBaca_` (jam absensi, semester, honor; disimpan sementara oleh `absSimCache_`);
  - `nilLembaga_` (cetak nilai/rapor);
  - `kwKop_` (kop kwitansi dan surat, juga dipakai PenawaranMitra);
  - perhitungan semester di laporan.
- **Penulis PENGATURAN**:
  - Data Induk → Pengaturan Lembaga (`indSimpanInti_`, baris tunggal);
  - `taSelaraskanSemester_`, yang mengganti semester Ganjil → Genap otomatis sesuai kalender akademik.
- **Ruang belajar**:
  - dibaca `jadRuangPeta_` (lokasi jadwal tatap muka) dan Kesiapan Cek;
  - ditulis Data Induk → Ruang Belajar (`indSimpanInti_`).
- **Unit belajar**:
  - dibaca `ubUnit_`, yang dipakai fitur unit, pengawas ujian dan ruang;
  - ditulis `waStafUnitSimpan`, yang juga memastikan hanya satu unit UTAMA.

Aplikasi Flutter tidak membaca ketiga tab ini langsung dari Supabase; semuanya lewat Apps Script. Karena itu tampilan
aplikasi tidak perlu diubah dan **tidak perlu APK baru**.

## 3. Bentuk data di Supabase

```
unit_belajar (id PK 'UNIT-…', nama wajib, alamat, keterangan, aktif bool, utama bool,
              koordinator text, diubah_oleh, diubah_pada)
ruang_belajar (kode PK, nama wajib, unit → unit_belajar (ON UPDATE CASCADE), kapasitas int ≥ 0,
               keterangan, aktif bool)
pengaturan (id PK = 'PKBM', satu baris saja, kolom per isian:
            nama_lembaga, npsn, alamat, kepala_pkbm, tahun_pelajaran, semester ('Ganjil'|'Genap'),
            logo, honor_per_hadir int ≥ 0, kode_buka, jam_buka teks 'HH:mm', jam_tutup teks 'HH:mm', absensi_aktif bool,
            nama_yayasan, kop_kwitansi, logo_kop, no_wa)
```

Aturan yang dijaga database:

- Ruang harus menunjuk unit yang ada. Unit yang masih dipakai ruang tidak bisa dihapus, cukup dinonaktifkan.
- Hanya satu unit `utama` (unik sebagian).
- `pengaturan` hanya satu baris. Semester hanya Ganjil/Genap. Tahun pelajaran berbentuk `2026/2027`. Honor dan kapasitas
  berupa angka.

Ketiga tabel tertutup seperti tabel Rancangan 02: hanya bisa diakses lewat RPC ber-rahasia. Perubahan tercatat di
`induk2_riwayat` dan kesamaan data diperiksa lewat `induk2_paritas`.

KOORDINATOR tetap berupa teks (daftar ID pengguna), belum berelasi, karena tabel pengguna belum pindah. Relasinya
menyusul di rancangan pengguna/login.

## 4. Cara kerja

Memakai mesin `IndukDua.gs` tanpa mesin baru. Tiga jenis ditambahkan ke `IN2.TABEL`: `pengaturan`, `unit`, `ruang`.

- Tampilan Sheet dijaga seperti sekarang, supaya pembaca lama dan pengisian langsung tetap jalan:
  - UNIT: `Ya`/`Tidak`;
  - jam: `09:00`;
  - honor: angka.
  Pembaca memakai `getDisplayValues`, dan lembar tiruan sudah mendukungnya.
- Sakelar: memakai sakelar **yang sama** (`induk2_sumber`), yang sudah hidup.
  - Supaya ketiga tab ini tidak langsung beralih tanpa melewati bayangan, setiap jenis mendapat **daftar sakelar**:
    `induk2_sumber_tabel` berisi jenis yang sudah utama.
  - Isi awalnya kelima tabel Rancangan 02. Ketiga tabel baru masuk ke daftar setelah selisihnya 0.
- Selama ketiganya belum utama, pemicu mengirim bayangan dan memeriksa kesamaan seperti Rancangan 02.
- `taSelaraskanSemester_` dan `waStafUnitSimpan` menulis lewat lembar tiruan, jadi tidak perlu diubah.
  - Aturan "hanya satu unit utama" berjalan dalam satu antrean (lepas utama lama + pasang utama baru), supaya tidak
    melanggar aturan unik di tengah jalan.
- Cache `absSimCache_` tetap dibersihkan saat ada simpanan, seperti sekarang.

## 5. Tahapan

| Langkah | Isi | Perilaku aplikasi |
|---|---|---|
| 1. PR | Tabel + RPC (migrasi), sakelar per tabel, 3 jenis baru di mesin, tes | Tidak berubah |
| 2. Bayangan | Kirim otomatis + paritas; perbaiki data bila ada galat | Tidak berubah |
| 3. Sakelar | Ketiga jenis masuk `induk2_sumber_tabel` setelah selisih 0 | Sama, data dari Supabase |

Kembali ke cara lama: keluarkan jenisnya dari `induk2_sumber_tabel`.

## 6. Tidak termasuk

- Pengaturan yang tersimpan di Script Properties Apps Script (rekening bank, email, WA gateway, kunci API), karena
  sebagian berisi rahasia. Rancangan terpisah bila diperlukan; yang rahasia tetap di luar database.
- UNIT SISWA dan RIWAYAT UNIT SISWA (penempatan siswa per unit): data per siswa, ikut rancangan data siswa berikutnya.
- Pengguna dan login staf: rancangan sendiri.
- Berkas logo: tetap di Google Drive.

## 7. Keputusan yang diminta

1. Cakupan: pengaturan lembaga dan ruang belajar, **ditambah UNIT BELAJAR** (induk setiap ruang belajar)?
2. Sakelar per tabel (`induk2_sumber_tabel`), supaya tabel baru melewati bayangan dulu walau sakelar Rancangan 02 sudah
   hidup?
3. Seperti 02: satu PR, sakelar ketiga tabel dihidupkan setelah selisih 0?

## 8. Catatan pelaksanaan

- SQL: `supabase/rancangan/04_induk2b.sql`. Sudah diterapkan sebagai migrasi `rancangan02b_induk2b`; diuji dulu dalam
  transaksi yang dibatalkan.
  - Tabel: `unit_belajar`, `ruang_belajar`, `pengaturan`.
  - Sakelar per jenis:
    - `private.induk2_utama(jenis)`, `private.induk2_utama_daftar()`;
    - RPC `induk2_mode` → `{sumber, utama: [jenis]}`;
    - `private.konfig 'induk2_sumber_tabel'` berisi awal `program,tutor,mapel,rombel,enroll`.
  - `induk2_bayangan_set` hanya memproses jenis yang **ada di kiriman** dan **belum utama**. Jenis lain tidak disentuh.
  - `induk2_simpan`:
    - kosong pada kolom yang boleh null (relasi opsional, angka) disimpan sebagai `null`;
    - unit yang dijadikan utama otomatis melepas unit utama lama.
  - `ind_staf_simpan`/`ind_staf_nonaktif` memakai `induk2_utama(p_tabel)`.
- Jam disimpan sebagai teks `HH:mm`, tidak memakai tipe `time`, supaya sama persis dengan tampilan yang dibaca
  `absSimBaca_`. Database menolak format lain ("Jam harus seperti 09:00").
- Apps Script (`IndukDua.gs`):
  - Tiga jenis baru ditambahkan.
  - Jenis kolom baru:
    - `angka`: bilangan bulat; di salinan Sheet tetap angka.
    - `jam`: dibaca dari tampilan sel, karena nilai jam di Sheet berupa tanggal 1899 yang zona waktunya tidak bisa
      dipercaya.
    - `panjang`: baris baru dijaga, misalnya kop kwitansi dan alamat.
  - `boolTeks`: unit tetap ditulis `Ya`/`Tidak` di salinan Sheet.
  - `boolKosong`: ABSENSI AKTIF yang kosong tetap berarti aktif, seperti di `absSimBaca_`.
  - `in2Utama_(jenis)` per jenis; `in2Pemicu_` menyalin jenis utama sekaligus mengirim bayangan jenis lain.
- Sidik salinan Sheet diawali daftar jenis utama. Saat sebuah jenis beralih ke utama, salinan pertama tidak
  melaporkan "perubahan langsung" palsu.
- Uji di editor: `in2Uji()` → `{utama, bayangan, salin, kirim, paritas}`.
- Sakelar ketiga jenis baru, setelah paritas selisih 0:
  `update private.konfig set nilai = 'program,tutor,mapel,rombel,enroll,unit,ruang,pengaturan' where kunci = 'induk2_sumber_tabel'`.
  Kembali: hapus jenis itu dari daftar.
