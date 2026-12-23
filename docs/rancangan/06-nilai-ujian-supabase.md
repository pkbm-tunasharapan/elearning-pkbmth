# Rancangan 06: Nilai & Ujian ke Supabase

Status: **rancangan, menunggu persetujuan** (23 Des 2026). Belum ada yang dikerjakan.

## 1. Tujuan

1. Data nilai & ujian semester berjalan **utama di Supabase**. Spreadsheet = salinan satu arah + arsip semester (baca saja).
2. Hitungan berat (Leger, Rekap Nilai, Rapor, status ujian, Pencapaian siswa) dikerjakan **di database**, bukan Apps Script.
   Sekarang rata-rata 39–62 detik. Sasaran di bawah 3 detik, tanpa bergantung cache.

## 2. Kondisi sekarang (hasil pemeriksaan)

| Kelompok | Tab | Jalan masuk di Apps Script | Sudah di Supabase |
|---|---|---|---|
| Nilai | NILAI (±5.250 baris), NILAI UNIT, CATATAN NILAI INTERNAL, DISPENSASI UJIAN, RENCANA REMEDIAL, KENAIKAN KELAS | `absBaca_` (35 rujukan, 13 file); tulis lewat `absBaris_` + `setValues` di 7 tempat (`nilInputInti_`, unggah xlsx, offline, riwayat rapor, arsip, nilai unit, remedial) | salinan tampilan `nl_tampil` (Tahap 3), input UTS/UAS lewat antrean |
| Ujian | Jadwal / Akses / Hasil / Pengajuan / Permohonan Ujian | `ujTabel_` + `ujBaca_` (Untitled.gs; 12 penulis) | pelaksanaan ujian sudah di Supabase: `uj_sesi`, `uj_hasil`, `uj_akses`, `uj_status`, `uj_paket`, … lalu disalin balik ke tab |
| Soal & percobaan | Soal Ujian, Percobaan Ujian | `getSheet(CONFIG.SHEETS…)` | `uj_paket` (salinan soal) |
| Masa ujian | MASA UJIAN, SLOT UJIAN, PENGAWAS UJIAN, JADWAL UNIT UJIAN, BERITA ACARA, PELANGGARAN, PERANGKAT, TAMBAH WAKTU | `muTab_` (sudah berkait IN2) dan `getSheetByName` | `pw_*` (pengawas), `uj_perangkat`, `uj_tambah` |
| Kelayakan | PERMOHONAN KELAYAKAN, Penilaian Diskusi | `absBaca_` / `getSheet` | — |

Temuan penting:
- Jalan masuknya sedikit dan terpusat (`absBaca_`, `ujTabel_`, `getSheetMentah_`, `muTab_`). Jadi **mesin IN2** yang
  dipakai di Rancangan 02–04 (lembar tiruan + tulis atomik ke Supabase di akhir permintaan) bisa dipakai ulang tanpa
  mengubah ±40 fungsi pembaca.
- Pindah data saja **tidak membuat Leger cepat**, karena hitungannya tetap di Apps Script. Percepatan baru terasa setelah
  hitungan pindah ke SQL (tahap 06c).
- Hitungan Leger/Rapor juga memakai **kehadiran** (Absensi, PRESENSI WB, SESI BELAJAR) yang masih di spreadsheet
  (Rancangan 05). Karena itu 06c membutuhkan data kehadiran sudah di Supabase.

## 3. Usulan tahapan

### 06a — Data nilai (±1–2 PR)
- Tabel `nl_nilai`, `nl_unit`, `nl_catatan`, `nl_dispensasi`, `nl_remedial`, `nl_kenaikan` (pola 04: kolom teks + `urut`,
  kunci `ID NILAI` dst.), masuk `IN2.TABEL`. Kaitan di `absBaca0_` sudah generik (`in2Jenis_`), jadi cukup didaftarkan.
- Bagian berkunci `nilInputInti_` dan unggah leger/xlsx diberi pola `in2KunciMulai_` / `in2KunciSelesai_`. Satu unggahan
  berhasil semua atau gagal semua.
- `naBasiRombel_` dan versi nilai (`nil_versi`, PR #96) tetap jalan, karena dipanggil dari fungsi yang sama.

### 06b — Data ujian (±2 PR)
- Lima tab `ujTabel_` + Soal/Percobaan Ujian + tab masa ujian yang belum IN2 → tabel `ujd_*`.
- Penyalinan balik `uj_hasil` → tab Hasil Ujian diganti tulis langsung ke `ujd_hasil` di database (lebih sedikit langkah
  pemicu, dan `ujsPemicu_` ±14 detik berkurang).
- Ujian serentak: tulisan banyak siswa bersamaan memakai kunci per baris di SQL, bukan LockService.

### 05 — Kehadiran (disisipkan di sini, rancangan terpisah)
- Prasyarat 06c. Absensi (±21 ribu baris), PRESENSI WB, SESI BELAJAR, PRESENSI HARIAN.

### 06c — Hitungan di database (±2–3 PR, bertahap per layar)
- RPC `nl_leger(rombel, periode)`, `nl_rekap(rombel, mapel)`, `nl_rapor(wb, periode)`, `nl_pencapaian(siswa, periode)`
  menghasilkan JSON yang **sama persis** dengan fungsi Apps Script sekarang.
- Uji kesamaan: selama ±1 minggu kedua jalur dihitung dan dibandingkan otomatis (selisih dicatat ke Log Galat).
  Pindah jalur per layar setelah selisih nol.
- Aplikasi tidak berubah (Apps Script memanggil RPC dan meneruskan hasilnya); tahap berikutnya aplikasi boleh memanggil
  RPC langsung.

## 4. Semester berjalan vs arsip (keputusan)

Sesuai prinsip data: Supabase hanya semester berjalan, semester lalu di spreadsheet arsip (baca saja).
Pembaca lintas semester (transkrip, kelulusan, riwayat rapor, Leger semester lalu) membaca **arsip spreadsheet + Supabase**.
Pergantian semester: `waStafTahunBaru*` menyalin semester yang selesai ke arsip, lalu membersihkannya dari Supabase
(Rancangan 09). Selama 06 belum ada penghapusan; semua baris NILAI disalin dulu agar paritas mudah dicek.

## 5. Sakelar & mundur

- Per tabel lewat Script Properties (`in2Utama_`), seperti 02–04. Mati = kembali membaca/menulis tab.
- Bayangan: tabel diisi dari tab dan dicocokkan (`in2Uji`) sebelum sakelar dinyalakan.

## 6. Risiko

| Risiko | Penanganan |
|---|---|
| Ujian serentak (puluhan siswa kirim bersamaan) | 06b memakai kunci per baris SQL; diuji di masa tanpa ujian; sakelar ujian dinyalakan di luar jadwal ujian |
| Hasil hitungan SQL berbeda dari Apps Script | jalur ganda + pembanding otomatis sebelum pindah (06c) |
| Ukuran database (paket gratis 500 MB) | NILAI ±5 ribu baris, ujian ±10 ribu: kecil. Jawaban/Notifikasi besar ada di tahap 07 |
| Unggah leger besar gagal di tengah | tulis atomik IN2: semua atau tidak sama sekali |

## 7. Keputusan yang diminta

1. Setuju tahapan **06a → 06b → 05 → 06c**?
2. Pembaca lintas semester menggabung arsip spreadsheet + Supabase (bagian 4)?
3. Sakelar ujian (06b) dinyalakan hanya di luar masa ujian?

## 8. Catatan pelaksanaan 06a (23 Des 2026)

Disetujui semua (urutan 06a → 06b → 05 → 06c, pembaca lintas semester = arsip + Supabase, sakelar ujian di luar masa ujian).

- **SQL** `supabase/rancangan/14_nilai06a.sql` (migrasi `rancangan06a_nilai`, sudah diterapkan): tabel `nilai`, `nilai_unit`,
  `nilai_dispensasi`, `nilai_remedial`, `nilai_kenaikan` (kunci turunan `TAHUN|ID ROMBEL|ID WB`, ID WB kosong → NAMA).
  Semua teks + `urut`, RLS tertutup. Jenis IN2 `nil/nu/ndis/rr/knk` didaftarkan di `induk2_tabel/urut/semua`.
- **Batas 3 detik anon**: `induk2_bayangan_set` (per baris) tidak sanggup ±5 ribu baris NILAI. Bayangan nilai memakai
  `induk2_impor` (sisip massal per 1.000 baris, reset di bagian pertama, tanpa riwayat). Uji: 300 simpan lewat
  `induk2_simpan` = ±0,55 detik, jadi unggah leger ratusan baris aman dalam satu `induk2_tulis_utuh`.
- **Apps Script** (`IndukDua.gs`): `IN2.NIL`; dimuat per jenis (bukan ikut data induk); tulisan ikut antrean atomik per
  fungsi (`in2KeuAtomik_` di doPost). `in2ImporNil_` mengirim ulang tab bila sidiknya berubah dan melaporkan baris tanpa
  ID/ID ganda ke Log Galat. Delapan bagian berkunci penulis nilai (input UTS/UAS, unggah offline, riwayat rapor ×2,
  nilai unit ×2, kenaikan, arsip) memakai `in2KunciMulai_/Gagal_/Selesai_`.
- CATATAN NILAI INTERNAL (tanpa ID, hanya `appendRow` dari OtoNilai) tetap di Sheet untuk sementara.

Langkah nyala: merge → pemicu mengisi bayangan → hitungan & `in2Paritas_` dicocokkan → `nil,nu,ndis,rr,knk`
ditambahkan ke `induk2_sumber_tabel` (di luar jam input nilai) → periksa salinan Sheet & Log Galat.

## 9. Catatan pelaksanaan 06b bagian 1 (lima tab ujTabel_)
- Tabel `ujd_jadwal` (kunci = kolom Kunci), `ujd_aju`, `ujd_perm`, `ujd_akses` (kunci ID), `ujd_hasil` (kunci turunan
  ID Ujian|ID Rombel|Nama Siswa|Ronde|Jenis|Waktu). Migrasi `rancangan06b_ujian` (`supabase/rancangan/15_ujian06b.sql`).
- Jenis IN2 `ujj/uja/ujp/ujk/ujh`. Bayangan diisi `induk2_impor` bertahap, sama seperti 06a.
- Tulisan ujian **tidak** ikut antrean atomik: tiap tulisan langsung satu RPC, jadi bagian ber-LockService (±47 tempat)
  tetap benar tanpa diubah. `getRangeList(...).setValue` dikumpulkan jadi satu RPC.
- Pintu yang memakai `ss.getSheetByName` langsung: `in2SheetAtau_` (ganti identitas siswa, arsip tahun ajaran, atur ulang).
- Sakelar: `update private.konfig set nilai = nilai || ',ujj,uja,ujp,ujk,ujh' where kunci='induk2_sumber_tabel'`,
  **hanya di luar masa ujian**. Batal: hapus `,ujj,uja,ujp,ujk,ujh`.
- Bagian 2 (berikutnya): Soal/Percobaan Ujian, tab masa ujian, `uj_hasil` ditulis langsung.

## 10. Catatan pelaksanaan 06b bagian 2
- Tabel `ujm_masa`, `ujm_slot`, `ujm_unit`, `ujm_pengawas`, `ujm_ba` (kunci ID); `ujm_tambah` (WAKTU|ID UJIAN|ID ROMBEL|NAMA SISWA),
  `ujm_langgar` (… + JENIS), `ujm_percobaan` (ID Ujian|ID Rombel|Nama Siswa; Terkunci boolean, Waktu Mulai/Selesai teks waktu),
  `ujm_soal` (ID Soal). Migrasi `rancangan06b2_ujian` (`supabase/rancangan/16_ujian06b2.sql`).
- Jenis IN2 `muj/slu/jun/pwu/twu/plu/bau/pcu/slj` (ikut IN2.UJ: tulisan langsung). Tab masa ujian sudah lewat `muTab_`;
  Percobaan/Soal Ujian lewat `getSheetMentah_`.
- `uj_hasil` → Hasil Ujian (ujsPemicu_) tetap seperti sekarang; setelah sakelar menyala tulisannya otomatis ke `ujd_hasil`.
  Penyederhanaan (tulis langsung tanpa pemicu) menyusul di 06c.
- Sakelar (di luar masa ujian): `update private.konfig set nilai = nilai || ',ujj,uja,ujp,ujk,ujh,muj,slu,jun,pwu,twu,plu,bau,pcu,slj' where kunci='induk2_sumber_tabel'`.

## 06c — jalur hemat (disetujui: bahan sekali ambil, rumus tetap di Apps Script)

Bagian 1 (v1.176.1): nilai diskusi untuk Leger, Rapor, dan Pencapaian.
- `public.nl_diskusi(p_rahasia, p_dari, p_sampai)` (`supabase/rancangan/20_nilai06c.sql`) mengembalikan `[id_mapel, nama, jumlah, banyak]`
  dari `bl_jawaban` (±1.300 baris, bukan 21 ribu baris tab Jawaban beserta teks jawabannya). Aturannya sama dengan `nilKtx_`.
- `nilDiskusi_(per)`: bila sakelar `nld` menyala, data diambil dari Supabase; bila gagal, kembali ke tab Jawaban dan dicatat ke Log Galat.
  Selama sakelar mati, tab Jawaban tetap dipakai dan paling sering 30 menit sekali dibandingkan dengan Supabase
  (selisih → Log Galat `nilDiskusiBanding_`, jumlahnya → ops `banding|nld_sama/nld_beda`).
- Sakelar dinyalakan setelah pembanding nol selisih beberapa hari:
  `update private.konfig set nilai = nilai || ',nld' where kunci='induk2_sumber_tabel'`.
- Perbaikan: `in2Mode_` dulu membuang token yang bukan tabel IN2, sehingga sakelar `abo` (05c) tidak pernah terbaca.
  Sekarang `abo` dan `nld` diteruskan (`IN2_SAKELAR_LAIN_`).
- Sumber lain di `nilKtx_` (sesi/presensi 05a, nilai 06a, ujian 06b, absensi 05c) sudah ikut sakelar masing-masing.

Bagian 2 (v1.176.2): ukur dulu, lalu pangkas.
- Ops rinci 7 hari: Leger tanpa cache ±40 detik, tetapi bacaan `absBaca_` yang tercatat hanya ±12 detik. Sisanya
  dari bacaan sheet utuh yang belum diukur (`getSheetData`: Jawaban, Absensi, Siswa) dan tab Materi.
- `getSheetData` kini mencatat `sh:<nama>` di ops rinci, sehingga sumber lambat berikutnya terlihat dengan data.
- `hdrMulaiMapel_` membaca dua kolom tab Materi (ID Mapel, Dibuat Pada), bukan seluruh tab beserta isi materinya.

Bagian 3 (tinjauan 23 Des 2026): pembanding tersimpan, RPC ringan, konversi tanggal.
- `ops_catat` membuang sumber `banding` karena tidak terdaftar, jadi `nld_sama`/`nld_beda` tidak pernah tersimpan. Diperbaiki di
  `supabase/rancangan/21_nilai06c_ukur.sql`. Hitungan hari pantau `nld` dimulai setelah SQL ini diterapkan.
- `nl_diskusi` ±2,1 detik lewat API (batas anon 3 detik), karena pola angka lengkap diperiksa di ±20,8 ribu baris. Kini bilangan bulat
  diperiksa dengan pola ringan dulu; hasil sama di 1.264 kelompok, waktu query ±1,5 detik menjadi ±0,1 detik.
- `absTgl_` menghitung tanggal WIB sendiri (sejak 1970), tidak lagi memanggil `Utilities.formatDate` per baris. Dugaan: ini bagian besar
  dari ±30 detik Leger yang tidak terukur. Dibuktikan lewat ukuran baru `h:diskusi`, `h:nilKtx`, `h:hdrOnline`, `h:rekapKelas`, `sh:Absensi`.
- SQL 21 sudah diterapkan 23 Des 2026 pukul 17.16 WIB (migrasi `rancangan06c_ukur`); Apps Script menyusul saat merge. Sakelar `nld` tetap mati sampai `nld_sama` bertambah beberapa hari sekolah tanpa `nld_beda`.
