# Rancangan 02: Rombel, tutor, mapel (+ enroll mapel, program) ke Supabase

Status: **usulan, menunggu persetujuan**. Belum ada yang diubah.

## 1. Tujuan

Supabase menjadi sumber utama data akademik inti: rombel, tutor, mapel, beserta dua tabel yang mengikatnya
(ENROLL MAPEL = siapa mengajar apa di rombel mana, PROGRAM = Paket A/B/C). Spreadsheet menjadi salinan.
Caranya sama dengan Rancangan 01 (Data Induk warga belajar) yang sudah berjalan.

## 2. Kondisi sekarang (hasil pemeriksaan 17 Des 2026)

| Tab (Sheet) | Baris | Kunci | Kolom |
|---|---|---|---|
| SIM ROMBEL | 12 (9 aktif) | ID ROMBEL (8 hex) | NAMA ROMBEL, PROGRAM, TINGKAT, TUTOR (wali kelas), AKTIF |
| TUTOR | 8 (7 aktif) | ID TUTOR (`TT-` + 8 hex) | NIK, NAMA, EMAIL, NO HP, AKTIF, METODE PEMBAYARAN, E-WALLET, NOMOR E-WALLET, NAMA BANK, NOMOR REKENING, ATAS NAMA PRIBADI, ATAS NAMA |
| SIM MAPEL | 36 | KODE MAPEL (ketik manual) | NAMA MAPEL, KELOMPOK, JENJANG |
| ENROLL MAPEL | 141 | ID ENROLL | ROMBEL, MAPEL, TUTOR, AKTIF, DICATAT PADA, STATUS, DIAJUKAN OLEH |
| PROGRAM | 3 | KODE PROGRAM | NAMA PROGRAM, SETARA |

- **Mutu data baik**: semua ROMBEL/MAPEL/TUTOR yang dipakai ENROLL MAPEL ada di tabel induknya.
  Tidak ada rombel × mapel yang punya dua baris enroll aktif. Satu-satunya kerapian: kolom AKTIF bercampur
  `true`/`TRUE` (teks) → di Supabase menjadi boolean.
- **Pembaca**: ±45 pemanggilan langsung di 12 berkas (ditambah pembaca tidak langsung lewat fungsi bantu) (`absBaca_('ROMBEL'|'TUTOR'|'MAPEL'|'ENROLL MAPEL')`, `simTab_`),
  termasuk jalur ramai: daftar kelas tutor, presensi, nilai, honor, rapor.
- **Penulis**: semuanya memakai pola `absBaca_` + `t.sh` yang sama dengan Data Induk WB:
  Data Induk (simpan/nonaktif satuan & massal), Wali kelas (`waStafWaliSimpan`), Impor Dapodik (rombel baru),
  tulis-tembus tutor dari e-learning (`itPastikanTutor_`, `itSelarasEnroll_`), Pengampu online (`pgoTulisInduk_`),
  dan beberapa fungsi lama di Peran.gs yang sudah tidak aktif.
- Supabase sekarang hanya punya **salinan** `m_rombel` (untuk login/keuangan) dan `ind_tampil` (layar Data Induk aplikasi).
- **Bukan** bagian rancangan ini: tab e-learning `Rombel`/`Mapel` (LMS). Keduanya mengikuti Data Induk lewat
  `ditSelaraskan_` dan akan pindah bersama e-learning (Rancangan 07).

## 3. Bentuk data di Supabase

```
program      (kode PK, nama, setara)
rombel       (id PK, nama, kode_program → program, tingkat, id_tutor_wali → tutor (boleh kosong), aktif bool)
tutor        (id PK 'TT-…', nik, nama, email, no_hp, aktif bool, + kolom pembayaran honor)
mapel        (kode PK, nama, kelompok, jenjang)
enroll_mapel (id PK, id_rombel → rombel, kode_mapel → mapel, id_tutor → tutor (boleh kosong),
              aktif bool, status, dicatat_pada, diajukan_oleh)
induk2_riwayat (jejak perubahan: tabel, id, sebelum, sesudah, oleh, waktu)
```

- **Relasi dijaga database** (foreign key, `ON UPDATE CASCADE`): enroll tidak bisa menunjuk rombel/mapel/tutor
  yang tidak ada, dan rombel/mapel/tutor yang masih dipakai tidak bisa dihapus (cukup dinonaktifkan, seperti sekarang).
- Satu kombinasi rombel × mapel hanya boleh punya **satu baris enroll aktif** (unik sebagian). Ini aturan
  yang selama ini dijaga kode; sekarang dijaga database.
- Data rekening/e-wallet tutor: tabel tertutup (hanya lewat RPC ber-rahasia), sama seperti `wb`.
- Kolom Sheet yang tidak dikenal tidak disimpan. Pemeriksaan 17 Des: kelima tab tidak punya kolom tambahan.

## 4. Cara kerja (memakai ulang mesin Rancangan 01)

Mesin di `IndukWbUtama.gs` dijadikan umum (satu konfigurasi per tab):

1. **Sakelar** `induk2_sumber` di `private.konfig` (terpisah dari `wb_sumber`, bisa dimatikan sendiri).
2. Sakelar mati (**bayangan**): setiap perubahan Sheet dikirim ke Supabase (`induk2_bayangan_set`) +
   pemeriksaan kesamaan harian → `induk2_paritas`. Pelanggaran aturan (relasi/unik) dicatat ke Log Galat.
3. Sakelar hidup (**utama**): `absBaca_`/`simTab_` untuk kelima tab membaca tabel maya dari Supabase;
   `t.sh` = lembar tiruan → `induk2_tulis` (satu RPC umum: simpan / hapus, banyak operasi sekali kirim).
   Supabase tidak terjangkau → baca salinan Sheet, tulis ditolak. Salinan Supabase → Sheet dari pemicu,
   ubahan langsung di Sheet dicatat lalu ditimpa.
4. `m_rombel` dan `ind_tampil` tetap diisi seperti sekarang (dari tabel maya), jadi aplikasi tidak perlu diubah
   dan **tidak ada rilis APK baru**.

Karena mesinnya sudah teruji di Rancangan 01, bayangan dan utama dikirim dalam **satu PR** (sakelar mati).
Sakelar baru dihidupkan setelah pemeriksaan kesamaan selisih 0, dengan persetujuan Anda.

## 5. Tahapan

| Langkah | Isi | Perilaku aplikasi |
|---|---|---|
| 1. PR | Tabel + RPC (migrasi), mesin umum, bayangan, tes | Tidak berubah |
| 2. Bayangan jalan | Kirim otomatis + paritas harian; perbaiki data bila ada galat | Tidak berubah |
| 3. Sakelar hidup | Supabase utama, Sheet salinan | Sama, data dari Supabase |
| 4. Bersih-bersih (nanti) | Hapus jalur lama `ind_tampil`/`m_rombel` bila aplikasi sudah membaca tabel baru langsung | – |

Kembali ke cara lama: hapus `induk2_sumber` dari `private.konfig`.

## 6. Tidak termasuk (rancangan berikutnya)

- **Pengaturan lembaga** (1 baris) dan **ruang belajar**: kecil, bisa menyusul di mesin yang sama (02b).
- **Pengguna & peran / login staf** (SIM PENGGUNA): menyentuh keamanan login → rancangan sendiri.
- Honor tutor (rekap & pembayaran) → bersama keuangan (Rancangan 03).

## 7. Keputusan yang diminta

1. Cakupan: rombel, tutor, mapel **ditambah ENROLL MAPEL dan PROGRAM** (keduanya mengikat ketiga tabel itu)?
2. Relasi & aturan unik dijaga database (§3)?
3. Bayangan + utama dalam satu PR, sakelar dihidupkan setelah selisih 0 (§4)?

Disetujui 17 Des 2026: ketiganya **ya**.

## 8. Catatan pelaksanaan

- SQL: `supabase/rancangan/03_induk2.sql` (migrasi `rancangan02_induk2`, `_bawaan`, `_pesan`, sudah diterapkan).
  - Tabel: `program`, `tutor`, `mapel`, `rombel`, `enroll_mapel`, `induk2_riwayat`, `induk2_paritas`.
  - RPC: `induk2_sumber`, `induk2_semua`, `induk2_tulis`, `induk2_bayangan_set`, `induk2_paritas_catat`.
- Nama kolom memakai nama pendek: `rombel`/`mapel`/`tutor`, bukan `id_rombel`/`kode_mapel`/`id_tutor`.
- `induk2_tulis` menggabungkan isian dengan baris yang sudah ada (cukup kirim kolom yang berubah).
  - Baris baru memakai nilai bawaan kolom, termasuk sel kosong di Sheet, misalnya `pribadi = true`.
  - Sel PROGRAM/TUTOR kosong disimpan sebagai `null`.
- Pesan galat ramah:
  - "Tutor tidak ditemukan."
  - "Mapel ini sudah aktif di rombel tersebut."
  - "Data masih dipakai di tabel lain; nonaktifkan saja."
- `induk2_bayangan_set` melewatkan tabel yang kiriman barisnya kurang dari separuh isi sekarang (pengaman Sheet kosong/terpotong).
- Apps Script: `IndukDua.gs` (mesin umum IN2). Kaitannya:
  - `absBaca_`/`absLupakan_`/`indSimpanInti_`/`indNonaktifInti_` (ApiFlutter)
  - `simTab_` (SumberData)
  - `iksPemicu_`/`iksIndukSegera_` (IndukSupabase): bayangan saat sakelar mati, salinan saat hidup.
- Saat sakelar hidup, `ind_staf_simpan`/`ind_staf_nonaktif` untuk rombel/tutor/mapel/enroll tidak menulis cermin lama;
  penulisan lewat Apps Script → `induk2_tulis`.
- Uji di editor: jalankan `in2Uji()` (sumber, jumlah baris, hasil paritas).
- Sakelar: `insert into private.konfig (kunci, nilai) values ('induk2_sumber', 'supabase')`. Kembali: hapus baris itu.
