# Rancangan 04: Referral & pendaftaran ke Supabase

Status: **disetujui 18 Des 2026** (keenam keputusan §7). Pelaksanaan: §8.

## 1. Tujuan

- Memindahkan data referral, link pendaftaran, pendaftaran mandiri, mitra promotor, dan penawaran mitra ke
  Supabase sebagai sumber utama. Sheet menjadi salinan (backup), sama seperti 02 dan 03.
- Memakai mesin yang sudah terbukti (IN2, `IndukDua.gs`: tabel maya + lembar tiruan + sakelar per jenis), jadi
  fungsi Apps Script lama tetap berjalan tanpa ditulis ulang.
- Berkas (KTP, KK, foto, ijazah, tanda tangan, bukti bayar, PDF MoU, surat diterima) **tetap di Drive**. Email OTP dan
  surel pendaftaran **tetap di Apps Script**.

## 2. Kondisi sekarang (hasil pemeriksaan 18 Des 2026)

**Isi data**

| Tab | Kunci | Isi | Diakses lewat | Penulis utama |
|---|---|---|---|---|
| REFERRAL DAFTAR | ID | 7 (52 kolom: 29 dasar + 23 `RL.KOLOM`) | `rfTab_` (langsung `getSheetByName`) | `waRefDaftar`, `waRlDaftar`, verifikasi staf, webhook Midtrans `refWebhook_` |
| REFERRAL SALDO | ID | 6 | `rfTab_` | `rfSbCermin_` (kredit dari `rf_kredit`), penarikan |
| REFERRAL TARIK | ID | 0 | `rfTab_` | `waRefTarik`, `waStafRefTarik*` |
| REFERRAL PROMOTOR | KUNCI | 2 (data rekening) | `rfTab_` | `waRefRekening` |
| REFERRAL NOTIF | **tidak ada** (WAKTU MS + KUNCI) | 23 | `rfTab_` | `rfNotif_` |
| REFERRAL KODE | KODE | 3 | `rlTabKode_` (langsung, `appendRow`) | `rlKodeUntuk_` |
| PENDAFTARAN MANDIRI | ID | 0 | `pdmTab_` (langsung) | pendaftaran OTP, `waStafDaftarMandiriPutus` |
| Pendaftaran Rombel | ID Rombel | 9 | `getSheet`/`getSheetData` | buka/tutup pendaftaran per rombel |
| MITRA PROMOTOR | ID | 0 (berisi NIK, rekening, SALT + hash PIN) | `mtrTab_` (langsung) | daftar mitra, masuk HP + PIN |
| PENAWARAN MITRA | ID | 1 | `pmTab_` (langsung) | penawaran MoU, jadikan mitra |

Total ±53 baris: kecil, jadi pemindahan dan uji kesamaan cepat.

**Yang sudah ada di Supabase**

- `rf_aturan` (aturan referral publik, dibaca/diubah aplikasi), `rf_daftar` (ringkasan pendaftaran lewat link,
  dikirim `rfSbSinkron_` dari Sheet), `rf_kredit` (kredit promotor, dihitung SQL dari `keu_trx`/`keu_ker` sejak 03c).
- `pdm_staf_daftar` / `pdm_staf_putus` (v1.157.0) membaca **tampilan siap pakai** `ind_tampil 'pdm:*'` yang dihitung
  Apps Script, lalu menaruh putusan di antrean `bl_antrean` (`pdm_putus`) yang dijalankan Apps Script ke Sheet.
- Rahasia gateway (`serverKey`, `clientKey`) ada di Script Properties `TH_REFERRAL_ATURAN` dan **tidak dipindah**.

**Temuan penting**

1. Semua tab di atas dibaca/ditulis **langsung** (`getSheetByName`), bukan lewat `absBaca_`. Jadi perlu kaitan di
   enam pintu (`rfTab_`, `rlTabKode_`, `pdmTab_`, `mtrTab_`, `pmTab_`, `getSheetMentah_` untuk Pendaftaran Rombel),
   persis seperti `gwTab_`/`muTab_` di 03b. Lembar tiruan IN2 sudah mendukung `getRange/setValue(s)/appendRow/
   deleteRow` yang dipakai di sini.
2. **Putusan link pendaftaran** (`waStafRefVerifLinkPutus`) menulis tiga tempat: Data Induk (WB, lewat RPC `wb_tulis`),
   TAGIHAN (IN2 keu), dan REFERRAL DAFTAR. Setelah 04, TAGIHAN dan REFERRAL DAFTAR sama-sama di Supabase; WB tetap
   kiriman terpisah. Celah "WB sudah dibuat, tagihan gagal" tidak memburuk, tetapi juga belum tertutup sepenuhnya
   (lihat keputusan 5).
3. **Webhook Midtrans referral** (`refWebhook_`, lewat `doPost`) ikut menulis REFERRAL DAFTAR. Bila Supabase tidak
   terjangkau, tulis ditolak (mode baca saja) dan webhook menjawab galat, sehingga Midtrans mengirim ulang. Ini lebih
   aman daripada menulis ke Sheet yang lalu berbeda dengan Supabase.
4. **Data pribadi**: NIK, nomor rekening, berkas ID Drive, SALT + hash PIN mitra. `SANDI AWAL` hanya penanda
   ("Ya"/kosong), bukan sandi. Semuanya disimpan apa adanya (PIN sudah berupa hash), tabel ditutup untuk `anon` dan
   `authenticated`, hanya bisa disentuh lewat RPC berahasia, sama seperti `wb_biodata` (NIK) yang sudah ada.
5. **Tab Siswa (akun login siswa, 120 baris, kode akses)** disentuh 26 file Apps Script (login, belajar, ujian, kartu,
   sinkron siswa, PIN Siswa). Ini terlalu luas untuk digabung di sini; diusulkan rancangan sendiri (keputusan 1).
6. **Pemutakhiran data** (`PemutakhiranData.gs`) hanya membaca spreadsheet luar dan menulis ke Data Induk lewat jalur
   Rancangan 01. Tidak perlu perubahan.

## 3. Usulan

### 3.1 Tabel baru (semua `ref_*`, agar tidak tertukar dengan `rf_daftar`/`rf_kredit` yang sudah ada)

| Jenis IN2 | Tabel | Dari tab | Catatan |
|---|---|---|---|
| `rfd` | `ref_daftar` | REFERRAL DAFTAR | kolom `data`, `berkas`, `konfirmasi`, `dokumen` = JSON teks panjang; jumlah = desimal |
| `rfs` | `ref_saldo` | REFERRAL SALDO | |
| `rft` | `ref_tarik` | REFERRAL TARIK | |
| `rfp` | `ref_promotor` | REFERRAL PROMOTOR | data rekening |
| `rfn` | `ref_notif` | REFERRAL NOTIF | kunci turunan (`waktu_ms` + `kunci`), seperti `peran`/`izin` di 02d |
| `rfk` | `ref_kode` | REFERRAL KODE | |
| `pdm` | `pdm` | PENDAFTARAN MANDIRI | |
| `prb` | `pend_rombel` | Pendaftaran Rombel | |
| `mtr` | `mitra` | MITRA PROMOTOR | SALT + hash PIN apa adanya |
| `pmw` | `mitra_tawar` | PENAWARAN MITRA | |

Semua lewat `induk2_tulis`/`induk2_tulis_utuh` yang sudah ada (riwayat di `induk2_riwayat`, paritas di
`induk2_paritas`, salinan ke Sheet oleh Apps Script).

### 3.2 Apps Script

- Daftarkan sepuluh jenis di `IN2.TABEL` + `IN2.URUT`; pesan baca-saja khusus referral/pendaftaran.
- Kaitan satu baris di awal `rfTab_`, `rlTabKode_`, `pdmTab_`, `mtrTab_`, `pmTab_`, dan `getSheetMentah_`
  (`'Pendaftaran Rombel'`): bila jenisnya utama, kembalikan lembar tiruan. Pembaca & penulis lain **tidak berubah**.
- `rfSbSinkron_` (pengisi `rf_daftar`) tetap berjalan; ia membaca lewat `rfBaca_` sehingga otomatis memakai tabel baru.
- `ind_tampil 'pdm:*'` + antrean `pdm_putus` tetap; dihitung dari tabel baru lewat jalur yang sama.

### 3.3 Langkah (pola sama dengan 02–03)

1. **Bayangan**: migrasi SQL (tabel + penjaga), kirim isi Sheet ke Supabase, `in2Uji` → `induk2_paritas` selisih 0.
2. **Sakelar** `private.konfig 'induk2_sumber_tabel'` dihidupkan per jenis setelah selisih 0.
3. **Pantau** pendaftaran/verifikasi sungguhan pertama (Log Galat, `induk2_riwayat`, salinan Sheet).
4. **Kemudian (04b/04c, rancangan terpisah)**: `rf_daftar` dan `ind_tampil 'pdm:*'` dihitung langsung di SQL dari
   tabel utama (pensiun cermin, seperti 03c); akun siswa (tab Siswa).

## 4. Yang tidak berubah

- Alur aplikasi, layar, dan nama fungsi `wa*` sama; tidak ada perubahan `lib/` (versi aplikasi tidak naik).
- OTP email, surel, PDF (surat diterima, rincian biaya, MoU), unggah/unduh berkas tetap Apps Script + Drive.
- Rahasia gateway tetap di Script Properties.
- Batas laju (OTP, pendaftaran per kode, gagal masuk) tetap di `CacheService`.

## 5. Risiko & penanganan

| Risiko | Penanganan |
|---|---|
| Supabase tidak terjangkau saat calon siswa mendaftar | tulis ditolak dengan pesan jelas (mode baca saja), tidak ada data setengah jadi; sakelar bisa dimatikan per jenis |
| Webhook referral gagal tulis | Midtrans mengirim ulang; `refWebhook_` sudah idempoten pada status bayar |
| Kolom REFERRAL DAFTAR bertambah di versi mendatang (`RL.KOLOM`) | lembar tiruan menolak tambah kolom; kolom baru = migrasi SQL + daftar kolom IN2 (sama seperti tab lain) |
| Data pribadi di database | RLS hidup, `revoke` anon/authenticated, RPC `SECURITY DEFINER` + `rahasia_sah`; tidak ada tampilan publik baru |
| NOTIF tanpa kunci unik | kunci turunan `waktu_ms + kunci`; bila ada kembar saat uji bayangan, dilaporkan sebelum sakelar |

## 6. Uji

- `node tool/tes_backend.js` + tes baru: kaitan enam pintu, `appendRow` REFERRAL KODE, `rfUbah_` lewat lembar tiruan,
  baca-saja menolak tulis.
- Uji SQL bergulir-balik (`raise exception` di akhir) untuk penjaga tabel.
- `in2Uji` sesudah bayangan: selisih 0 untuk sepuluh jenis.

## 7. Keputusan yang diminta

1. **Cakupan 04**: sepuluh tab di §3.1. Akun siswa (tab Siswa, PIN Siswa, Profil Akun) dikerjakan di rancangan
   terpisah. *Usulan: setuju.*
2. **Data pribadi** (NIK, rekening, SALT + hash PIN mitra) disimpan di Supabase dengan perlindungan §5. *Usulan: setuju.*
3. **Rahasia gateway** tetap di Script Properties, tidak masuk database. *Usulan: setuju.*
4. **Webhook referral** tetap di Apps Script sampai Rancangan 08; bila Supabase tidak terjangkau, webhook gagal dan
   Midtrans mengirim ulang. *Usulan: setuju.*
5. **Putusan link pendaftaran**: di 04 cukup TAGIHAN + REFERRAL DAFTAR dalam satu kiriman; menyatukan pembuatan WB ke
   kiriman yang sama ditunda ke 04b. *Usulan: setuju.*
6. **Sakelar** dihidupkan sekaligus untuk sepuluh jenis setelah selisih 0 (data kecil), bukan bertahap. *Usulan: setuju.*

## 8. Catatan pelaksanaan (18 Des 2026)

- **SQL** `supabase/rancangan/10_ref04.sql`, diterapkan sebagai migrasi `rancangan04_ref`: sepuluh tabel (`ref_daftar`,
  `ref_saldo`, `ref_tarik`, `ref_promotor`, `ref_notif`, `ref_kode`, `pdm`, `pend_rombel`, `mitra`, `mitra_tawar`), semua
  kolom teks, kolom `urut` (urutan baris sama dengan Sheet), riwayat `induk2_riwayat`, RLS hidup + tertutup untuk
  anon/authenticated. `induk2_tabel`/`induk2_urut`/`induk2_semua` mengenal jenis `rfd rfs rft rfp rfn rfk pdm prb mtr pmw`.
  Ubahan `ref_daftar` menandai tampilan K2 basi (`keu_tandai`). Uji bergulir-balik: urutan terjaga, JSON/spasi dijaga,
  kunci notif salah ditolak, anon tanpa akses.
- **Apps Script** (`IndukDua.gs`): sepuluh jenis di `IN2.TABEL` (`jenisBawaan: 'panjang'` = teks dijaga apa adanya,
  termasuk JSON dan baris baru; `TANGGAL LAHIR` pendaftaran mandiri = tanggal). Kelompok baru `IN2.REF`:
  - dimuat **per jenis** (membaca notifikasi tidak ikut memuat REFERRAL DAFTAR atau keuangan);
  - tulisannya **ikut antrean atomik keuangan** (`in2Atom_`): di dalam satu fungsi aplikasi, tagihan + REFERRAL DAFTAR
    tersimpan dalam satu `induk2_tulis_utuh` (keputusan 5); gagal di tengah = tidak ada yang tersimpan;
  - Supabase tidak terjangkau: baca salinan Sheet, tulis ditolak dengan pesan "Data pendaftaran sedang tidak bisa diubah".
- **Kaitan enam pintu**: `rfTab_`, `rlTabKode_`, `pdmTab_`, `mtrTab_`, `pmTab_` (lewat `in2LembarUntuk_`) dan
  `getSheetMentah_('Pendaftaran Rombel')`.
- **Bagian berkunci** (13 tempat: penarikan saldo, webhook referral, kode promotor, konfirmasi bayar, putusan/batal link
  pendaftaran, kredit saldo dari Supabase, buka/tutup pendaftaran, verifikasi OTP pendaftaran, putusan pendaftaran mandiri,
  daftar mitra, penawaran mitra, jadikan mitra) memakai pola 03b: `in2KunciMulai_` (baca segar setelah kunci didapat),
  `in2KunciGagal_`, `in2KunciSelesai_` (tersimpan sebelum kunci dilepas). Putusan/batal link pendaftaran menyimpan data
  **sebelum** surel dikirim.
- Penggabungan data ganda WB (`GandaInduk.gs` 4b) otomatis ikut mengganti ID WB di tabel 04 (semua jenis utama).
- **Belum**: tab Siswa (akun login siswa) dan pensiun cermin `rf_daftar` / `ind_tampil 'pdm:*'` (rancangan berikutnya).
- **Langkah setelah gabung**: jalankan `in2Uji` (bayangan) → `induk2_paritas` selisih 0 → tambahkan sepuluh jenis ke
  `private.konfig 'induk2_sumber_tabel'` sekaligus (keputusan 6) → `in2Uji` lagi untuk salinan Sheet.
