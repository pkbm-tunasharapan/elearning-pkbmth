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

Disetujui semua (urutan 05a → 05b → 05c, `bl_absensi` jadi utama di 05c, sakelar 05c di luar jam belajar).

## 5. Catatan pelaksanaan 05a
- Tabel `khd_sesi` (SESI BELAJAR), `khd_presensi` (PRESENSI WB), `khd_ks` (PRESENSI KS), `khd_kode` (KODE DARURAT); migrasi
  `rancangan05a_kehadiran` (`supabase/rancangan/17_kehadiran05a.sql`). Jenis IN2 `sbl/pwb/pks/kdd` (IN2.HADIR: tulisan langsung,
  impor bertahap seperti 06a/06b).
- Tab **Kehadiran** (status online chat lama, ditulis tiap poll) **tidak** dipindah: bukan data kehadiran, dan tulisannya terlalu sering.
- Sakelar: `update private.konfig set nilai = nilai || ',sbl,pwb,pks,kdd' where kunci='induk2_sumber_tabel'`.
- Sakelar 05a dinyalakan 23 Des 13:05 WIB (di luar sesi belajar); cek 13:25: tanpa galat, jumlah baris cocok.

## 6. Catatan pelaksanaan 05b
- Tabel `khd_harian` (PRESENSI HARIAN, jenis IN2 `ahr`, kunci ID); migrasi `rancangan05b_harian`
  (`supabase/rancangan/18_kehadiran05b.sql`). Masuk IN2.HADIR (tulisan langsung, impor bertahap).
- `ah_hadir` tetap jalur cepat hari ini. Antrean `ah_tulis` **dipertahankan**: penanganannya (`ahsTerapkan_`) kini menulis lewat lembar
  tiruan langsung ke `khd_harian`, sehingga tidak ada lagi salinan ke Sheet di jalur itu. Fungsi SQL pindai/catat tidak diubah (risiko
  lebih kecil; antrean juga menjaga uid pindaian agar tidak tercatat ganda).
- Arsip semester (`arsBacaTab_`): tab yang sudah utama dibaca & dibersihkan lewat lembar tiruan, sehingga baris semester lama juga
  terhapus dari Supabase (berlaku juga untuk 05a dan 06).
- Sakelar: `update private.konfig set nilai = nilai || ',ahr' where kunci='induk2_sumber_tabel'`.

## 7. Catatan pelaksanaan 05c (disetujui: jalur khusus, bukan mesin IN2)
- Alasan: `bl_absensi` ditulis siswa setiap saat (impor bayangan IN2 mengosongkan tabel dulu), dan lembar tiruan IN2 memuat
  seluruh ±21,6 rb baris di setiap pembacaan.
- RPC `ab_baca(p_mapel)` (semua / satu mapel) dan `ab_ubah(p_tulis, p_hapus, p_semua)` (satu transaksi, upsert asal `supabase`);
  migrasi `rancangan05c_absensi` (`supabase/rancangan/19_absensi05c.sql`).
- `AbsensiSupabase.gs`: `abBaca_` → `abBacaSb_`; `abSheet_` dan `in2LembarUntuk_('Absensi')` → `abTiruan_` (lembar tiruan:
  setValues/appendRow/deleteRows/clearContent jadi satu `ab_ubah`; ganti nama/rombel = hapus kunci lama + tulis kunci baru;
  kosongkan semua = `p_semua`). Penulis staf, ganti nama siswa, reset data dan arsip semester ikut lewat jalur ini.
- Sinkron dua arah berhenti: `bljMentah_` tidak membaca Absensi, `bl_sinkron` melewati bagian absensi bila `abo` utama.
- Cadangan: `abSalin_` dari pemicu menulis ulang tab Absensi (kolom Nama Mapel diisi saat menyalin) bila isinya berubah.
- Sebelum sakelar: jalankan `abCocokkan` dari editor (kunci yang hanya ada di Sheet / hanya di Supabase harus 0).
- Sakelar (malam, di luar jam belajar): `update private.konfig set nilai = nilai || ',abo' where kunci='induk2_sumber_tabel'`.
