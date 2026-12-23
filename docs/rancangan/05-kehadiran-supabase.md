# Rancangan 05: Kehadiran ke Supabase

Status: **usulan, menunggu persetujuan**. Prasyarat 06c (hitungan rapor/leger memakai kehadiran).

## 1. Keadaan sekarang
| Tab | Isi | Di Supabase sekarang | Pembaca/penulis |
|---|---|---|---|
| Absensi (±21,6 rb baris) | absen siswa per sesi materi online | `bl_absensi` sudah memuat semua baris: siswa menulis ke Supabase, staf menulis ke Sheet, keduanya disinkronkan (asal sheet/supabase) | ±31 tempat |
| SESI BELAJAR | sesi tatap muka per jadwal (tutor hadir, materi, lampiran) | belum | ±12 tempat (`absBaca_`) |
| PRESENSI WB | kehadiran siswa per sesi tatap muka | `abs_wb_catat` hanya antrean tulis hari ini | ±8 tempat (`absBaca_`) |
| PRESENSI HARIAN | absen harian datang/pulang (QR) | `ah_hadir` hanya **hari ini** | `ahBaca_` |
| Kehadiran | waktu terakhir aktif siswa | belum | 3 tempat |

## 2. Usulan tahapan
### 05a: tatap muka (SESI BELAJAR, PRESENSI WB, Kehadiran)
- Jenis IN2 baru (mesin yang sama dengan 06a/06b): bayangan dulu, cocokkan, lalu sakelar.
- Semua pembaca sudah lewat `absBaca_`, jadi lembar tiruan bekerja tanpa mengubah kode pemanggil.
- Tulisan langsung (seperti ujian), aman di dalam LockService.

### 05b: absen harian (PRESENSI HARIAN)
- Seluruh riwayat semester berjalan ke tabel IN2 `ah_riwayat`. `ah_hadir` (hari ini, jalur cepat pindai QR) tetap,
  dan barisnya ditulis langsung ke `ah_riwayat`, tidak lagi lewat antrean salin ke Sheet.

### 05c: absensi sesi online (Absensi)
- `bl_absensi` dijadikan **utama**: tab Absensi dibaca lewat lembar tiruan dari `bl_absensi` (kunci
  ID Mapel|Semester|Sesi|Nama; kolom Nama Mapel ditambah). Sinkronisasi dua arah Sheet ⇄ `bl_absensi` dihapus,
  dan Sheet hanya menjadi salinan cadangan (pemicu).
- Paling berisiko (siswa menulis bersamaan; ±31 tempat), jadi dikerjakan terakhir dan sakelar dinyalakan di luar jam belajar.

## 3. Aturan yang tetap berlaku
- Supabase = semester berjalan; semester lama tetap di arsip Spreadsheet (hanya dibaca).
- Sheet tetap salinan cadangan (pemicu ±10 menit); sakelar per jenis bisa dimatikan kapan saja.

## 4. Pertanyaan
1. Setuju urutan **05a → 05b → 05c**?
2. Setuju `bl_absensi` dijadikan sumber utama Absensi di 05c (tanpa tabel baru)?
3. Sakelar 05a/05b dinyalakan langsung setelah salinan cocok; sakelar 05c di luar jam belajar (mis. malam)?
