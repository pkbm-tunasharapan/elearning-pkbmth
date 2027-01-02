# Analisis & Rencana Migrasi TH.E-Course ke Supabase

## Kondisi sekarang (12 Des 2026)

| Bagian | Ukuran |
|---|---|
| Backend Apps Script (`apps_script/`) | 118 file, ±56.800 baris, ±2.500 fungsi, **582 endpoint `wa…`** lewat `doPost` |
| Aplikasi Flutter (`lib/`) | ±51.900 baris |
| Database utama | Spreadsheet Standalone, ±60 tab (WARGA BELAJAR, ROMBEL, NILAI, TAGIHAN, TRANSAKSI, PRESENSI *, UJIAN *, HONOR *, …) |
| Layanan Google lain | 21 file memakai Drive/Gmail/UrlFetch/Docs (PDF, unggah berkas, cadangan, gateway DOKU, Gemini) |
| Pemicu | `bljPemicu`, `sinkronSimSetara`, `pemicuGatewayDoku`, rilis APK, cadangan |

Supabase `th-ecourse-beta` (`illiooqaguxfrsvtzntd`) sudah menampung **cermin/tampilan baca** (bukan sumber utama):

- Belajar: `bl_*` (absensi 12k, jawaban 13k, materi 5k, mapel, siswa, staf, sesi, izin)
- Beranda: `br_*`; Ujian: `uj_*`; Pengawas: `pw_*`
- Keuangan: `keu_*` (cermin + `keu_tampil`, antrean tulis K3); Referral `rf_*`; Notif `nt_*`; `app_info`, `penanda`

Polanya: Spreadsheet = sumber kebenaran → disalin ke Supabase → aplikasi membaca Supabase bila segar,
jatuh kembali ke Apps Script bila tidak. Penulisan hampir semuanya masih lewat Apps Script.

## Kenapa tidak dipindah sekaligus

582 endpoint dengan logika bisnis (perhitungan tagihan, nilai, kelayakan ujian, honor) harus ditulis ulang
sebagai SQL/RPC atau Edge Function dan diuji kesamaannya. Memindah semuanya sekali jalan pada sistem yang
sedang dipakai siswa berisiko besar (data ganda/hilang, aplikasi lama putus). Cara hemat & aman: **per domain**,
memakai pola yang sudah terbukti di keuangan (cermin → uji paritas → Supabase jadi sumber utama → tab Sheet jadi arsip).

## Fase (urut dari dampak terbesar / risiko terkecil)

| Fase | Domain | Isi | Prasyarat |
|---|---|---|---|
| 0 | Fondasi | Auth Supabase (login nama+kode → JWT via RPC), tabel master `wb`, `rombel`, `staf`, `peran`, RLS per peran; klien `supabase` di `lib/api.dart` | — |
| 1 | Belajar & ujian | `bl_*`/`uj_*` jadi sumber utama (sudah ada data); tulis jawaban/absensi langsung ke Supabase | Fase 0 |
| 2 | Keuangan | Lanjutkan K1–K3: setelah `keu_paritas` selisih 0, balik arah (Supabase utama, Sheet cermin) | Fase 0 |
| 3 | Akademik | NILAI, PEMETAAN, UNIT BELAJAR/SISWA, KENAIKAN, rapor | Fase 0–1 |
| 4 | Presensi & honor | PRESENSI *, KINERJA TUTOR, REKAP/SLIP HONOR | Fase 3 |
| 5 | Pendaftaran & induk | PENDAFTARAN MANDIRI, BIODATA, Dapodik, surat | Fase 0 |
| 6 | Layanan Google | PDF/berkas → Supabase Storage + Edge Function; DOKU, Gemini, notif → Edge Function; pemicu → `pg_cron` | semua |
| 7 | Pensiun Apps Script | `doPost` hanya meneruskan, lalu dimatikan; Sheet jadi ekspor harian | semua |

Tiap fase: (1) migrasi skema + impor data dari Sheet, (2) RPC/RLS, (3) endpoint Flutter dipindah dengan
fallback, (4) uji paritas beberapa hari, (5) Apps Script untuk domain itu dimatikan.

## Status Tahap 0 (v1.126.0)

Sudah diterapkan di Supabase (migrasi `tahap0_induk_dan_login_staf`):

- Tabel `m_rombel`, `m_wb`, `m_staf` (RLS aktif, tanpa akses langsung) + `private.staf_kred` (hash kode akses berpepper).
- RPC `induk_set` (Apps Script, dengan rahasia), `staf_masuk`, `staf_keluar`, `induk_baca`; helper `private.sesi(tanda)`
  untuk RLS/RPC tahap berikutnya (staf `st1`/`st2`, siswa `v1`/`v2`).

Kode:

- `apps_script/IndukSupabase.gs`: salin induk dari `bljPemicu` (hanya bila berubah), verifikasi tanda `st2`, cabut saat keluar.
- `stafDariToken_` menerima `st2` (12 jam, tidak diperpanjang), jadi semua endpoint lama tetap jalan.
- Flutter `masukKode`: `staf_masuk` dulu, jatuh ke `waStafLogin` bila Supabase menjawab `lama`.

Langkah aktifkan: `clasp push`, jalankan `iksUji()` sekali di editor, `clasp deploy -i <ID deployment tetap>`, lalu rilis aplikasi.
Selama pemeliharaan aktif, hanya Admin yang login lewat Supabase; selebihnya lewat Apps Script seperti biasa.

## Status Tahap 1 (v1.126.0, bagian 1)

Temuan: sisi **siswa** belajar & ujian sudah Supabase-dulu (login, materi, jawaban/draf diskusi, absensi, mulai/kirim/detak
ujian, status); Spreadsheet hanya menerima salinan lewat `bl_antrean`. Sisi **staf** baru sebagian (penilaian diskusi,
daftar jawaban diskusi, belum dinilai, beranda, pengawas).

Diterapkan (migrasi `tahap1_tanda_staf_terima_st2`):

- `private.tanda_staf` menerima tanda login `st2`, jadi semua RPC `bl_*`, `uj_*`, `pw_*`, `ruang_*`, `br_staf_*` langsung sah
  dengan token login staf (termasuk pencabutan saat keluar).
- Flutter `TandaStaf.ambil`: token `st2` dipakai langsung, tanpa panggilan `waStafTandaBelajar` ke Apps Script.

Sisa Tahap 1 (masih Apps Script, butuh tabel cermin baru atau logika kalender `taInfo_` di SQL):

| Kelompok | Endpoint | Yang dibutuhkan di Supabase |
|---|---|---|
| Kelola materi | `waStafMateriLengkap/Simpan/Hapus/Status`, `waStafMateriHapusMassal` | kolom lengkap materi + soal (tabel `bl_materi` diperluas, `bl_soal`) |
| Absensi & sesi | `waStafAbsensi`, `waStafSesiBaca`, `waStafBukaSesi*` | konfigurasi tahun ajaran (`TA_KONFIG`) + fungsi `ta_info` di SQL |
| Nilai | `waStafNilai*`, `waStafCatatanNilai`, `waAdminNilaiOtomatis`, `OtoNilai` | tab NILAI + aturan nilai (bersinggungan Tahap 3) |
| Ujian (staf) | `waStafUjian*`, `waStafUjt*`, `waAdminUjian*`, `waPimpinanUjianPutusan` | jadwal/slot/masa ujian (`uj_paket` sudah ada) |
| Diskusi templat & AI | `waStafDiskusiTemplat*`, `waStafDiskusiNilaiAi` | Edge Function (Gemini) — Tahap 6 |

### Bagian 2: sesi tahun ajaran + absensi staf (migrasi `tahap1_ta_sesi_dan_absensi_staf`)

- `ta_konfig` + `ta_sesi`: jadwal sesi dihitung Apps Script (`taPaket_`, termasuk kalender akademik/libur) dan disalin
  lewat `induk_set('ta')` dari `bljPemicu` serta segera setelah admin menyimpan tahun ajaran/kaldik.
  Status sesi (mendatang/berjalan/lewat), sesi sekarang & terdekat dihitung di SQL: `private.ta_paket(now)`,
  `private.ta_info(sesi, now)`, RPC `ta_paket_baca(tanda)`.
- `bl_staf_absensi(tanda, idMapel)` = `waStafAbsensi` (rekap kehadiran per siswa, sesi wajib tanpa UTS/UAS) dari
  `bl_absensi` + `bl_siswa` + `bl_izin`. Flutter (Mapel > Absensi) memakai Supabase dulu, Apps Script bila `lama`.

### Bagian 3: kelola materi - baca (migrasi `tahap1_kelola_materi_baca`)

- `km_materi` (isi lengkap materi per mapel: konten, YouTube, berkas, status, sesi, durasi, batas, jumlah soal, terjadwal)
  + `km_pengampu`; disalin per mapel hanya bila berubah (`km_set`), paralel, tiap +-25 menit dari `bljPemicu`, dan
  **seketika** setelah staf menyimpan/menghapus/mengubah status materi, soal, ujian, atau menerapkan templat diskusi
  lewat aplikasi (`iksMateriSesudah_` di `doPost`).
- `km_staf_materi(tanda, idMapel)` = `waStafMateriLengkap` (sesiKey/jenisSesi dihitung `private.ta_parse`, `sesiPaket`
  dari `ta_paket`). Ditolak (`lama`) bila salinan mapel > 45 menit, jadi aplikasi kembali ke Apps Script.
- Flutter (Mapel > daftar materi) memakai Supabase dulu.
- Penulisan materi/soal masih di Apps Script (Spreadsheet tetap sumber utama); dipindah setelah pembacaan stabil.

### Bagian 4: sesi baca & buka sesi (migrasi `tahap1_sesi_baca_dan_buka_sesi`)

- `bl_baca` (tab Baca Materi): tanda baca siswa masuk seketika (pemicu SQL pada `bl_baca_antre`); tab disalin +-25 menit
  (`bl_salin_set('baca')`, digabung, angka terbesar menang). `bl_staf_sesi_baca` = `waStafSesiBaca`.
- `bl_buka` (tab Buka Sesi): disalin tiap putaran bila berubah. `bl_staf_buka_daftar` = `waStafBukaSesiDaftar`.
- **Penulisan pertama yang Supabase-dulu untuk staf**: `bl_staf_buka_sesi` / `bl_staf_buka_cabut` menulis `bl_buka` +
  `buka_siswa` (gerbang siswa langsung terbuka/tertutup), lalu `bl_antrean` -> `iksBukaSalin_` menambah/menandai baris di
  tab Buka Sesi + Log Aktivitas (idempoten). Setiap penolakan validasi -> `lama`, Apps Script memberi pesan galat yang sama.

### Bagian 5: tulis materi & soal (migrasi `tahap1_kelola_materi_tulis`)

- `km_soal` (tab Soal Ujian) ikut disalin per mapel bersama `km_materi`.
- Supabase-dulu untuk staf penyusun (Admin/KS/Koordinator Kurikulum): `km_staf_simpan` (Materi & Diskusi),
  `km_staf_status` (semua jenis, termasuk cek kesiapan soal ujian & kunci jadwal ujian non-admin), `km_staf_hapus`
  (Materi & Diskusi), `km_staf_soal_daftar/simpan/hapus`. Lalu `bl_antrean` `km_tulis` -> `iksKmTulis_` menerapkan ke tab
  Materi / Soal Ujian + Log Aktivitas; mapel disalin ulang sekali per putaran antrean.
- Tetap Apps Script: simpan/hapus item Ujian (penjaga jadwal ujian), Tutor (bukan penyusun), hapus massal, templat diskusi.

## Migrasi data utuh (Spreadsheet -> Supabase)

Atas permintaan: seluruh isi Spreadsheet (+-120 tab) disalin utuh ke Supabase sebelum fungsi lain dipindah.

- Skema `sh` (tidak dibuka ke API publik): satu tabel per tab, `sh.t_<nama_tab>`, kolom = judul baris 1 (teks),
  `_baris` = nomor baris asli. Daftar tab & jumlah baris: `sh._tab`.
- RPC `sh_mulai` / `sh_tambah` / `sh_selesai` (dengan rahasia), migrasi `impor_seluruh_spreadsheet`.
- `apps_script/ImporSupabase.gs`: `shImporSemua()` sekali dari editor; berlanjut sendiri tiap menit sampai selesai.
  `shImporStatus()` untuk memantau. Menjalankan ulang = salin ulang semua tab (isi Spreadsheet terkini).
- Langkah berikutnya: dari tabel `sh.*` dibuat tabel bertipe (kunci, tanggal, angka) per domain, lalu fungsi dipindah
  dan Supabase menjadi sumber utama.

### Hasil impor (12 Des 2026) + tabel bertipe

- 122 tab, 87.943 baris di `sh.*` (teks mentah). Jumlah baris tab besar cocok dengan Spreadsheet.
- Skema `data` (tidak dibuka ke API): tabel bertipe otomatis per tab, `data.t_<nama_tab>`. Tipe kolom ditebak dari
  seluruh isinya (bigint/numeric/boolean/date/time/timestamptz WIB/teks); kolom penanda (id, NIK, NISN, HP, kode, ...)
  selalu teks. Kunci primer = kolom `id*` pertama yang unik (56 tab), selain itu `_baris`. Ringkasan: `data._tab`.
  Dibangun ulang otomatis setiap tab selesai diimpor (`sh_selesai` -> `private.data_bangun`).
- `shImporHarian` (pemicu tiap +-01.00, dipasang otomatis): salin ulang hanya tab yang berubah (sidik MD5 per tab).
- `.github/workflows/apps-script.yml`: perubahan `apps_script/` di `main` -> tes -> `clasp push` + `clasp deploy` ke ID
  deployment tetap. Butuh Secret `CLASPRC_JSON` (sekali).

## Status Tahap 2 — Keuangan (v1.127.0)

Sudah ada sebelumnya (K1–K4): cermin `keu_*`, baca tagihan/transaksi/laporan/pajak/arus/VA dari Supabase, tulis
`keu_tulis` (bayar tagihan, keringanan, terima/tolak bukti transfer). Uji paritas harian `keu_paritas`: selisih 0
selama ≥ 11 hari berturut-turut (255/255 pasang tagihan-siswa).

Baru di Tahap 2:
- `keu_trx_tulis(p_tanda, 'trx', isi)`: catat transaksi umum baru (Pemasukan/Pengeluaran) tanpa bukti foto & tanpa
  PPN/PPh. Validasi kategori (bukan HON/PJK, jenis cocok), akun kas, sumber dana, pihak siswa/staf dari `keu_tampil`.
- `keu_trx_tulis(p_tanda, 'batal', {id, alasan})`: batal transaksi 2 bulan terakhir (bukan honor/pajak, tanpa PPh).
  ID antrean `batal:<ID>`; Apps Script menandai termuat setelah status di Sheet = Dibatalkan.
- Apps Script: `keuSimpanInti_` / `keuBatalInti_` dipisah dari `waStafKeuSimpan` / `waStafKeuBatal`; `ksbTerapkan_`
  menerapkan jenis `trx` & `batal` (aman diulang).
- Pengaman: Supabase hanya menerima jenis yang diumumkan Apps Script di `keu_tampil.konfig.antreanJenis`, jadi sebelum
  file Apps Script baru terpasang aplikasi otomatis memakai jalur lama.
- Selain itu (ubah transaksi, bukti foto, pajak, mutasi, persetujuan pengeluaran yang butuh cek saldo) tetap Apps Script.

Aktivasi: ganti `ApiFlutter.gs` dan `KeuSupabase.gs` di proyek Apps Script dengan versi GitHub, jalankan
`keuSupabaseUji`, lalu perbarui deployment yang sama (ID tetap).

## Status Tahap 3 — Akademik: nilai (v1.128.0)

- Tabel `nl_tampil` (kunci → JSON) + `nl_sinkron`. `apps_script/NilaiSupabase.gs` menghitung tampilan yang sama dengan
  `waStafNilaiKelas` (`kelas:<idStaf>`) dan `waStafNilaiRekap` (`rekap:<rombel>|<mapel>` untuk non-tutor,
  `rekap:<rombel>|<mapel>:<idStaf>` khusus tutor/unit), lalu mengirim baris yang berubah saja (`nl_sidik`, `nl_set`).
- Pemicu: `bljPemicu` → `nsbPemicu_` tiap ~25 menit (05–22 WIB) atau segera bila nilai/kehadiran/pemetaan diubah lewat
  jalur lama (`nsbSesudah_` di doPost → `nl_kotor`). Salinan dianggap segar ≤ 45 menit dan lebih baru dari tanda kotor.
- Aplikasi: Nilai & Rapor (daftar kelas) dan rekap kelas dibaca dari Supabase (`nl_staf_kelas`, `nl_staf_rekap`);
  pilihan unit / semester lain tetap Apps Script.
- Input nilai UTS/UAS: `nl_staf_input` memeriksa hak, kelas, siswa unit, rentang 0–100 → `bl_antrean` (`nl_input`) →
  `nsbInput_` → `nilInputInti_` (fungsi inti yang sama) → hitung ulang salinan. UPK/Lainnya & unggah xlsx tetap Apps Script.
- Staf dengan tugas tambahan Tutor (ganti mode) tidak disalin → selalu Apps Script.
- Catatan: kehadiran & nilai ujian online yang berubah dari sisi siswa tampil di salinan paling lambat ~25 menit.

Aktivasi: ganti `ApiFlutter.gs`, `Belajar.gs`, tambah `NilaiSupabase.gs`, jalankan `nsbUji`, perbarui deployment yang sama.

## Status Tahap 4 — Presensi & honor (v1.129.0)

Sudah ada sebelumnya: honor (`hon_saya`, `hon_rekap`, `hon_tunggakan`) dan absensi WB per mapel (`abs_wb_baca/tulis`) dari Supabase.

Baru — absensi harian warga belajar (tab PRESENSI HARIAN):
- `ah_konteks` (jam buka/tutup, acuan jam masuk hari ini dari jadwal tatap muka, rombel, siswa + unit + aktivasi QR),
  `ah_hadir` (catatan hari ini, Supabase = sumber selama hari berjalan), `ah_uid` (pindaian ganda).
- RPC `ah_staf_konteks`, `ah_staf_daftar` (hari ini, kategori Tepat waktu/Terlambat/Tidak absen pulang),
  `ah_staf_pindai` (= PindaiBanyak: datang/pulang, jeda 5 menit, uid), `ah_staf_catat` (Hadir/Izin/Sakit/Alpa hari ini).
  Hanya Admin/Kepala Sekolah (tanpa peran kustom). Tulis → `bl_antrean` `ah_tulis` → `ahsTerapkan_` (baris akhir ke Sheet).
- `apps_script/AbsenSupabase.gs`: `ahsPemicu_` tiap ~10 menit & setelah ganti hari; `ahsSesudah_` setelah absensi/pengaturan
  jam/aktivasi QR lewat jalur lama. Baris yang diubah Supabase / masih antre tidak ditimpa salinan Sheet.
- Tetap Apps Script: tanggal lain, pindai di luar jam (Kode Buka), siswa/QR yang belum dikenal salinan, absen tutor,
  kinerja tutor, slip honor.

Aktivasi: ganti `ApiFlutter.gs`, `Belajar.gs`, tambah `AbsenSupabase.gs`, jalankan `ahsUji`, perbarui deployment yang sama.

## Status Tahap 5 — Pendaftaran & induk (v1.130.0)

- `ind_tampil` + `ind_sinkron`; `apps_script/IndukTampilSupabase.gs` menghitung: Data Induk per tabel (`ind:wb`, `ind:tutor`,
  `ind:rombel`, `ind:mapel`, `ind:enroll`, `ind:ruang`, `ind:pengaturan` = `indDaftarData_`), pendaftaran mandiri
  (`pdm:menunggu`, `pdm:semua` = `pdmDaftarData_`), biodata rapor per rombel aktif (`bio:<id>` = `bioRombelData_`) dan
  wali kelas yang boleh membukanya (`bioakses`).
- Aplikasi membaca dari Supabase (`ind_staf_daftar`, `pdm_staf_daftar`, `bio_staf_rombel`) bila salinan ≤ 60 menit dan
  tidak ditandai basi; peran: Admin/Superadmin/KS (induk & pendaftaran), Admin/KS/wali kelas (biodata). Peran kustom → Apps Script.
- Penyimpanan (simpan/nonaktif data induk, setujui/tolak pendaftaran, verifikasi pendaftar baru, wali kelas, biodata)
  tetap Apps Script; `itsSesudah_` menandai salinan basi (`ind_kotor`) dan pemicu berikutnya menghitung ulang.
- Pemicu: tiap ~30 menit siang hari, ≤ 3 jam malam hari, atau segera setelah ada perubahan.

Aktivasi: ganti `ApiFlutter.gs`, `Belajar.gs`, `Biodata.gs`, `PendaftaranPersetujuan.gs`, tambah `IndukTampilSupabase.gs`,
jalankan `itsUji`, perbarui deployment yang sama.

## Prinsip data (keputusan pemilik, 12 Des 2026)

- **Spreadsheet = sumber data utama dan arsip semua semester.** Supabase hanya memegang data **semester berjalan**
  yang dipakai aplikasi. Arsip semester lalu dibaca langsung dari Spreadsheet (Apps Script) bila perlu, hanya baca,
  dan tidak pernah dimasukkan kembali ke Supabase.
- Tahap 6 (layanan Google → Edge Functions/Storage) dan Tahap 7 (pensiun Apps Script) **tidak dikerjakan**:
  Apps Script tetap menjadi backend layanan Google, penyalin ke Spreadsheet, dan cadangan semua jalur Supabase.
- Salinan lengkap harian seluruh Spreadsheet (skema `sh`/`data`, `ImporSupabase.gs`) **dihapus**; `ImporSupabase.gs`
  kini hanya menghapus pemicu lamanya.

## Fitur ujian v1.131.0 (di luar tahap migrasi)

- **Kehadiran dihitung sejak materi pertama mapel.** `hdrMulaiMapel_()` (ApiFlutter.gs) membaca waktu `Dibuat Pada`
  materi paling awal tiap mapel (materi sebelum 60 hari sebelum Sesi 1 semester diabaikan). Sesi online yang berakhir
  sebelum mapel punya materi tidak lagi menjadi pembagi kehadiran. Mapel tanpa catatan waktu materi: perilaku lama.
- **Buka akses massal per mapel** (`waStafMasaHadirBukaMapel`, Admin & Kepala Sekolah): semua siswa satu mapel di bawah
  syarat kehadiran diberi dispensasi sekaligus (baris `DISPENSASI UJIAN`, alasan wajib, tercatat di Log).
- **Susulan & remedial massal** (`AnalisisMasaUjian.gs`: `waStafMasaAnalisis`, `waStafMasaAnalisisBuka`; layar
  `lib/ujian/analisis_masa.dart`): Susulan = belum punya hasil setelah waktu masuk lewat; Remedial = nilai terbaik di
  bawah KKM (dicentang otomatis, bisa diubah). Semua terpilih diberi baris `Akses Ujian` dengan satu rentang waktu.
  Semua data tetap di Spreadsheet; status ujian siswa di Supabase ditandai basi (`ujsBasi_`) lalu dihitung ulang.
- **Verifikasi lokasi GPS saat mulai ujian** (per masa ujian, kolom `LOKASI` di tab MASA UJIAN; bawaan kantor utama
  Unit Sampiran -6.767109753436235, 108.51956775767269, toleransi 30 m, nonaktif). Bila dicentang, siswa melihat
  tombol "Cek lokasi"; tombol Mulai aktif setelah lokasi lolos. Server memeriksa ulang: Supabase `uj_mulai(..., p_lokasi)`
  (bahan `lokasi`, fungsi `private.jarak_m`) dan Apps Script `waMulaiUjian(..., lokasi)` → `muCekLokasi_`.
  Fake GPS (`Position.isMocked`) ditolak dan dicatat ke log pengawas (`Lokasi palsu`, `waUjianLokasiPalsu`).
  Ujian yang sedang berlangsung (lanjut) tidak dicek ulang.

## Ujian tulis soal unik per siswa (v1.132.0)

- Benih acak naskah per siswa = `masa|slot|mapel|KERTAS|ID WB` (`ujtNaskahBagian_`, UjianTerpusat.gs): soal & urutan
  pilihan tiap siswa berbeda, dan sama persis bila dicetak ulang. Kode naskah 6 huruf (`ujtKodeNaskah_`) tercetak di
  lembar siswa dan di daftar kunci.
- `waStafMasaNaskahSlot` (daftar slot offline), `waStafMasaNaskahSiswa(idMasa, idSlot|'*', kodeQr)` (pindai kartu
  siswa → PDF; '*' = semua ujian tulis siswa itu dalam satu PDF), `waStafMasaKunciSiswa(idMasa, idSlot, idMapel)`
  (kunci semua siswa satu rombel). Layar: Masa ujian → **Naskah tulis per siswa**; kunci: Cek kesiapan ujian →
  ikon unduh → **Kunci per siswa**. Naskah bersama (satu versi per rombel) tetap tersedia.

## v1.133.0 — Buka nilai siswa berdispensasi (Admin / Kepala Sekolah)

- Siswa yang ikut ujian lewat dispensasi kelayakan **Akademik** atau **Keduanya** sebelumnya tidak pernah melihat nilainya (`**`).
- Menu **Kelayakan Ujian → Permohonan → Dispensasi · buka nilai**: Admin / Kepala Sekolah membuka nilai per siswa atau
  banyak sekaligus (wajib alasan). Fungsi `waStafKelayakanBukaNilai`; kolom baru `NILAI DIBUKA` di tab PERMOHONAN KELAYAKAN
  (dibuat otomatis, isi: waktu · oleh · alasan) dan Log Aktivitas.
- `sbTertahan_` tidak lagi menahan bagian akademik bila `NILAI DIBUKA` terisi. Bagian keuangan tetap: belum lunas = `**`.
- Sesudah dibuka: status ujian siswa di Supabase ditandai basi (`ujsBasiBanyak_`), beranda rombel basi (`br_basi_rombel`),
  siswa menerima notifikasi.

## v1.134.0 — Batalkan akses susulan / remedial

- **Masa Ujian → Susulan & remedial → Akses dibuka**: daftar akses susulan/remedial masa itu per pembukaan (rentang waktu,
  pembuka). Admin / Kepala Sekolah membatalkan satu pembukaan sekaligus atau siswa terpilih (wajib alasan).
- `waStafMasaAksesDaftar`, `waStafMasaAksesBatal`: Status baris Akses Ujian menjadi `Dicabut` (ditulis sekaligus lewat RangeList).
  Akses yang sudah dipakai (siswa mulai mengerjakan) atau sudah berakhir tidak dibatalkan. Status ujian siswa di Supabase basi,
  siswa diberi notifikasi, tercatat di Log Aktivitas.
- Pencabutan akses lama saat membuka akses massal kini juga ditulis sekaligus (sebelumnya satu sel per baris).

## v1.135.0 — Batalkan pendaftaran lewat link yang belum dibayar

- **Referral → Pendaftaran lewat link → detail**: tombol "Batalkan pendaftaran (belum dibayar)" untuk Admin / Kepala Sekolah
  pada tahap `Menunggu Pembayaran` atau `Konfirmasi Bayar` (wajib alasan). Fungsi `waStafRefVerifLinkBatal`.
- Ditolak bila: tahap `Verifikasi Bayar` / ada bukti transfer menunggu (tolak buktinya dulu), atau tagihan pendaftar sudah dibayar sebagian/lunas.
- Akibat: TAHAP `Dibatalkan` (alasan di CATATAN PUTUSAN), tagihan pendaftaran & pendidikan pendaftar `AKTIF = false`
  (tidak dihapus, keterangan diberi catatan), peserta berstatus Calon di Data Induk → `Nonaktif`, promotor dinotifikasi,
  pendaftar dikirimi email, tercatat di Log Aktivitas. Data keuangan Supabase disegarkan otomatis (pola `RefVerif`).
- NIK pendaftaran yang dibatalkan boleh mendaftar lagi. Daftar pendaftaran punya filter `Dibatalkan`.

## v1.136.0 — Absen pengawas menggantikan absen tatap muka pada hari ujian serentak

- **Pengawas Ujian → buka sesi**: kartu "Absen pengawas". Pengawas ruang itu absen per sesi (slot) dengan **selfie langsung dari
  kamera** dan **GPS dalam radius 30 m** dari koordinat lokasi masa ujian (Masa Ujian → Lokasi; bawaan Kantor utama / Unit Sampiran).
  Akurasi GPS maks ±50 m, lokasi palsu ditolak. Absen dibuka 2 jam sebelum sesi sampai sesi berakhir. Fungsi `waStafPengawasAbsen`.
- Sebelum absen: token disembunyikan (`slot.tokenTertahan`), tindakan pengawas (ganti token, buka kunci, tambah waktu, izin perangkat,
  minta pimpinan) ditolak (`apwWajib_`). Pengelola ujian yang hanya memantau (bukan pengawas ruang) tidak wajib absen.
- Tab baru **ABSEN PENGAWAS** (spreadsheet MENU): tanggal, masa, sesi, pengawas, ruang, jam absen, lat/lng, akurasi, jarak, foto (Drive, folder
  Foto Absensi). Rekap untuk pengelola: Pengawas Ujian → Rekap absen pengawas (`waStafPengawasAbsenDaftar`, `waStafPengawasAbsenFoto`),
  termasuk daftar pengawas yang belum absen untuk sesi yang sudah mulai.
- Absen tatap muka (pindai QR) untuk tutor yang hari itu bertugas mengawas ditolak dengan arahan absen di ruang pengawas
  (`apwTolakTatapMuka_`, dicocokkan lewat nama pengawas). Susulan & remedial tidak memakai pengawas → tidak terkena.
- Supabase: tabel `pw_hadir (slot, id_pengawas, jam, ms)`, RPC `pw_hadir_set(p_hadir, p_rahasia, p_aktif)`; `pw_pantau_inti` menambah
  `absen` dan menyembunyikan token, `pw_aksi_inti` menolak tindakan sebelum absen. Gerbang di Supabase aktif hanya setelah penanda
  `pw_meta.absen_pw` dinyalakan Apps Script v1.136.0 (dikirim bersama salinan ruang pengawas, `apwSbSemua_`).
- Honor tidak berubah (absen pengawas hanya dicatat).

## v1.137.0 — Dasbor pemantauan susulan & remedial

- **Masa Ujian → (masa ditetapkan) → Pantau susulan & remedial** (juga ikon di layar Susulan & remedial). Untuk Admin, Superadmin,
  Kepala Sekolah, Koordinator Kurikulum. Status per siswa: Terjadwal, Belum mulai, Mengerjakan, Terputus, Terkunci, Waktu habis,
  Selesai (dengan nilai), Tidak dikerjakan (akses berakhir). Saring per status / jenis / mapel / rombel / nama; peringatan pelanggaran baru.
- Tindakan (alasan wajib, tercatat di log pelanggaran): buka kunci, tambah waktu (maks 60 menit total), izinkan perangkat baru.
- Data: `waStafMasaPantauSusulan` (data dasar: ujian, durasi, mapel, rombel) sekali; status langsung dari Supabase
  `ss_pantau(p_tanda, p_ujian)` tiap 15 detik (uj_akses terbaru per siswa + uj_status + uj_detak + uj_tambah + uj_perangkat + pw_log + uj_hasil).
  Tindakan: `ss_aksi` (salinan ke spreadsheet lewat antrean `ujian_pw`). Cadangan bila Supabase tidak tersedia:
  `waStafMasaPantauSusulan(..., penuh=true)` (status dari spreadsheet, tiap 60 detik) dan `waStafMasaSusulanAksi`.
- Hak: `pw_staf.kelola` di Supabase; `ujtKelola_` di Apps Script.

## v1.138.0 — Pengingat ujian otomatis untuk siswa (−5 & +10 menit)

- **Apps Script** `brdIngatUjian_` (ApiFlutter.gs) menambahkan daftar `ingat` ke data beranda siswa: ujian 14 hari ke depan untuk mapel siswa (UTS/UAS serentak, ujian unit, sesi khusus lewat `ujJadwalSiswa_`), ditambah akses susulan/remedial berstatus *Terbuka*. Ujian yang sudah ada HASIL-nya atau ditolak `muGerbang_` dilewati. Daftar ikut tersalin ke Supabase lewat `br_set` (seluruh objek beranda), jadi tidak perlu tabel/RPC baru.
- **Aplikasi (Android)** `lib/ingat_ujian.dart` menyusun alarm lokal setiap kali beranda siswa dimuat:
  - **−5 menit**: "Ujian dimulai 5 menit lagi" (ujian pada jam yang sama digabung satu notifikasi).
  - **+10 menit**: "Anda belum memulai …" per ujian, hanya ujian online yang batas masuknya belum lewat; tidak muncul bila siswa sudah memulai ujian itu di HP tersebut (`uj_mulai|<idUjian>` dicatat saat mulai ujian).
- **Native** (`tool/android/MainActivity.kt`): `IngatUjian` menjadwalkan AlarmManager *exact* (izin `USE_EXACT_ALARM`/`SCHEDULE_EXACT_ALARM`), `IngatUjianReceiver` menampilkan notifikasi, `IngatBootReceiver` memasang ulang setelah HP dinyalakan ulang/aplikasi diperbarui.
- Batasan: pengingat terpasang setelah siswa membuka aplikasi minimal sekali (beranda termuat) sejak jadwal dibuat; versi web tidak mendapat pengingat terjadwal.

## v1.138.1 — Dasbor susulan & remedial: pelanggaran hanya sejak akses dibuka

- Sebelumnya dasbor menghitung semua catatan `pw_log` untuk ujian & siswa itu, termasuk catatan dari ujian utama (mis. "Token salah" saat UAS serentak). Akibatnya siswa remedial/susulan tampak punya pelanggaran token padahal susulan/remedial tidak memakai token.
- `public.ss_pantau` (Supabase, sudah diterapkan) dan cadangan `pssStatusLembar_` (Apps Script) kini hanya menghitung catatan dengan waktu ≥ mulai akses. Jumlah "kunci ke-" dan tanda pelanggaran berat juga dihitung dari rentang yang sama. Data log tidak diubah.

## v1.139.0 — Saklar "Buka nilai semua siswa" per masa ujian

- Letak: **Masa Ujian → pilih masa → Syarat ujian → bagian "Nilai siswa"**. Bisa dibuka dan ditutup kembali; hanya Admin, Superadmin, dan Kepala Sekolah (peran lain melihat saklar dalam keadaan nonaktif).
- Disimpan di satu tempat saja: kolom baru `NILAI TERBUKA` pada tab masa ujian (isi "waktu · oleh" = terbuka, kosong = tertutup). Tidak ada tabel Supabase baru.
- Saat terbuka, `sbTertahan_` tidak menahan nilai mana pun pada masa itu: dispensasi akademik, dispensasi keuangan, maupun biaya ujian yang belum lunas. Syarat bayar, tagihan, dan dispensasi tidak berubah.
- Setelah saklar diubah: status ujian siswa di Supabase (`uj_status`) ditandai basi untuk semua ujian masa itu, dan riwayat nilai siswa disinkron penuh pada pemicu berikutnya (beberapa menit).

## v1.139.1 — Kode akses siswa: nama tidak lagi peka huruf besar/kecil

- Kasus: siswa yang nama sesinya di aplikasi berbeda huruf besar/kecil dengan tab Siswa (mis. "Nama" vs "NAMA") gagal memulai ujian dengan pesan "Kode akses salah". `cekKodeAksesSiswa_` dan `ujsBahanMulai_` (kodeHash untuk `uj_status` Supabase) mencocokkan nama secara persis, sehingga kodeHash kosong (Supabase menolak dengan alasan "gerbang") dan cadangan Apps Script menolak kode.
- Kini dicocokkan persis lebih dulu, lalu dengan `normNama_` (huruf besar/kecil & spasi) bila tidak ada yang persis.

## v1.140.0 — Nilai Unit: Koordinator Unit mengunggah, Tutor Pengampu mengonfirmasi

- Menu baru **Nilai Unit** (grup Nilai & Rapor) untuk Koordinator Unit, Tutor, Admin, Superadmin, KS, dan Koordinator Kurikulum.
- **Koordinator Unit** mengunduh format nilai .xlsx (UTS / UAS / Lainnya) per rombel × mapel yang **hanya berisi siswa unitnya**, mengisinya (mis. remedial tugas nyata tatap muka), lalu mengunggah dengan **foto bukti** dan catatan. Nilai **belum sah**: tersimpan di tab baru `NILAI UNIT` (database Data Induk) berstatus *Menunggu*.
- **Tutor Pengampu** (Tutor Online mapel itu untuk unit siswa, menurut Penugasan Online) mendapat notifikasi, memeriksa bukti, lalu **Konfirmasi** (nilai ditulis ke tab NILAI lewat jalur input biasa, `DICATAT OLEH` = "koordinator · dikonfirmasi pengampu") atau **Kembalikan** (alasan wajib). Koordinator diberi tahu hasilnya. Admin / Superadmin / KS / Koordinator Kurikulum dapat mengonfirmasi sebagai cadangan.
- **Format .xlsx tutor** kini punya kolom **CATATAN UNIT**: unit siswa (dan apakah unit itu punya Koordinator Unit) serta unggahan koordinator terakhir dan statusnya. Bila pengampu mengisi langsung nilai siswa yang unggahannya masih menunggu, unggahan itu menjadi *Diganti pengampu* dan koordinator diberi tahu (juga bila nilai yang sudah dikonfirmasi diubah).
- Status: Menunggu, Dikonfirmasi, Dikembalikan, Diganti (unggahan baru koordinator), Diganti pengampu. Foto bukti di folder Drive "TH.E-Course - Bukti Nilai Unit".
- Izin: fitur `nilaiUnit` (`waStafNilaiUnit*`). Notifikasi: `nilai_unit_tunggu` (ke tutor), `nilai_unit_putus` (ke koordinator). Tidak ada tabel Supabase baru.

## v1.141.0 — Rencana Remedial: tutor menentukan bentuk remedial (tugas / ujian tertulis)
- Menu baru **Rencana Remedial** (Tutor, Admin, Superadmin, KS, Koordinator Kurikulum). Pilih masa ujian (UTS/UAS) dan kelas
  yang diampu; siswa dengan nilai terbaik di bawah KKM dicentang otomatis (bisa diubah). Tutor hanya melihat siswa unit yang diampunya.
- Bentuk **tugas (non-tulis)**: judul, instruksi, cara pengumpulan, dan tanggal pengumpulan per unit, dipilih dari jadwal tatap muka
  unit itu (45 hari ke depan; mapel itu dulu, bila tidak ada tatap muka rombel mapel lain) atau tanggal lain dari kalender.
  Akses remedial tertulis yang masih terbuka untuk siswa itu dibatalkan (tidak dobel).
- Bentuk **ujian tertulis**: baris Akses Ujian jenis Remedial (ID Permohonan = ID rencana), sama seperti remedial massal.
- Siswa terpilih (bukan seluruh rombel) melihat kartu **Informasi remedial** paling atas di beranda + notifikasi `remedial_rencana`.
  Kartu hilang setelah nilai UTS/UAS siswa itu diisi (input nilai, .xlsx, atau konfirmasi Nilai Unit), setelah akses ujian berakhir,
  atau 7 hari setelah tanggal pengumpulan. Rencana bisa diubah (siswa yang dikeluarkan diberi tahu) atau dibatalkan (alasan wajib).
- Remedial massal Admin/KS (Analisis susulan & remedial) melewati siswa yang sudah punya rencana tugas dari tutor.
- Data: tab baru **RENCANA REMEDIAL** di database Data Induk (satu baris per siswa; status Aktif / Dinilai / Diganti / Batal).
  Tidak ada tabel Supabase baru; kartu beranda ikut tersimpan di `br_beranda` lewat `brdSiswa_` seperti kartu lain.

## v1.141.1 — Pengajuan remedial siswa terkunci dengan Rencana Remedial
- Selama siswa punya rencana remedial aktif untuk suatu ujian, tombol **Ajukan remedial** diganti keterangan "Remedial sudah ditentukan
  tutor ... lihat beranda" (`ujStatus_` menambah `rencanaRemedial` dan bahan `rencana`). Pengajuan langsung ditolak dengan pesan yang sama.
- Supabase (migrasi `uj_rencana_remedial_kunci_tombol`): `uj_status` menyembunyikan tombol remedial bila `bahan.rencana` true;
  `uj_ajukan` mengembalikan pesan rencana tutor. Kompatibel mundur (bahan lama tanpa kunci `rencana` tidak berubah).
- Saat tutor menyimpan rencana, pengajuan remedial siswa terpilih yang masih **Menunggu Tutor** menjadi **Dialihkan** (tidak lagi
  muncul di Kotak Ujian dan tidak memicu pengingat 2 hari). Layar Rencana Remedial menandai siswa yang mengajukan beserta alasannya.
- Bila pengajuan remedial tetap disetujui (akses tertulis dibuka, lewat Apps Script atau Supabase), rencana aktif siswa itu dibatalkan.
- Rencana dibatalkan / siswa dikeluarkan -> tombol Ajukan remedial kembali muncul.

## v1.142.0 — Waktu bayar per item & pembayaran gabungan berprioritas
- Berkas baru `apps_script/BayarPrioritas.gs`.
- **Rincian Biaya** (PDF lampiran email "Pendaftaran Anda DITERIMA") dan isi email kini memuat SELURUH biaya sampai kelas akhir,
  masing-masing dengan waktu bayarnya: pendaftaran (paling lambat H+7), aktivasi QR ID Card (setelah akun aktif, sebelum kartu dipakai
  absensi), biaya pendidikan (rencana bayar), tiap UTS/UAS (ditagih H-6, paling lambat hari pertama ujian) dan UPK di kelas akhir.
  Tanggal ujian tahun berjalan dari masa ujian yang ditetapkan / draft kalender akademik; tahun berikutnya bertanda *perkiraan*.
  Disertai pilihan pembayaran: lunasi seluruhnya, atau sebagian dengan urutan prioritas.
- **Tagihan Saya → Bayar sekaligus** (`waSiswaTagihanAlokasi`, `waSiswaBayarGabungan`): satu bukti transfer untuk beberapa tagihan.
  - *Lunasi seluruhnya*: tagihan ujian yang belum terbit sampai kelas akhir dibuat atas nama siswa (kategori BSUTS/BSUAS/BSUPK,
    keterangan `UJ|jenis|tahun|semester|MUKA|`) sehingga Biaya Standar otomatis tidak menagih ulang.
  - *Sebagian*: dibagi otomatis: 1 pendaftaran, 2 aktivasi QR, 3 biaya pendidikan, 4 ujian yang sudah terlewati (dan tagihan lain
    yang sudah jatuh tempo), 5 ujian yang akan datang, lalu tagihan lain. Tagihan yang sedang diperiksa bendahara dilewati.
  - Tercatat satu baris TAGIHAN TRANSFER per tagihan (bukti sama, kode `GB-…` di catatan); bendahara memverifikasi seperti biasa.
- Pembagian bawaan konfirmasi pembayaran pendaftar referral memakai urutan prioritas yang sama.
- **Anti tagihan ujian dobel** (`bpKecualiPasang_`, dipanggil `keuTagSemua_`, dibaca `keuKena_`): siswa yang sudah punya tagihan ujian
  PRIBADI (kategori BSUTS/BSUAS/BSUPK, sasaran Siswa — lunasi di muka atau Biaya Standar otomatis) tidak terkena tagihan ujian UMUM
  (manual: Semua / Rombel / Program / daftar siswa) untuk ujian yang sama (jenis, tahun pelajaran, semester; aturan `bsTagihanSejenis_`).
  Berlaku di Tagihan Saya, rincian & daftar tagihan staf, notifikasi tagihan baru, dan Biaya Standar. Bila siswa sudah membayar tagihan
  umum itu (dan belum membayar yang pribadi), justru tagihan pribadi yang dikecualikan — pembayaran tidak pernah tersembunyi.
- Supabase (migrasi `keu_tagihan_kecuali_anti_dobel`): kolom `keu_tagihan.kecuali` (ID WB dipisah koma, dihitung Apps Script dan disalin
  lewat `keu_cermin_set`); `private.keu_kena` mengecualikan siswa itu sehingga uji kesamaan harian tetap nol. Kompatibel mundur.
- Penulisan menandai salinan keuangan "kotor" (`ksbKotor_`) seperti pembayaran lain.

## v1.142.1 — Pantau Susulan & Remedial: siswa tidak tercampur antarmasa unit
- Masa per unit (mis. UAS Unit Sampiran & UAS Unit Losari) memakai ID ujian yang sama dengan jadwal khusus unit. Dasbor membaca status dari
  Supabase `ss_pantau` yang hanya menyaring per ID ujian, sehingga akses susulan/remedial siswa unit lain ikut tampil.
- `waStafMasaPantauSusulan` kini mengirim `peserta` (nama ternormalisasi peserta masa; null untuk masa per rombel) dan aplikasi
  menyaring hasil `ss_pantau` dengan daftar itu (sama dengan jalur cadangan Apps Script `amuAksesMasa_`). Tanpa perubahan Supabase.

## v1.143.0 — Promotor menyesuaikan kelas pendaftar beserta alasannya
- Tinjauan promotor (`waRefTinjau` / `waRefTinjauKirim`): pilihan **Kelas yang ditetapkan** (kelas dalam paket yang sama dengan
  program, mis. Paket C: 10–12). Bila berbeda dari pilihan pendaftar, **alasan wajib** (min. 15 huruf).
- Kolom baru di tab REFERRAL DAFTAR (ditambahkan otomatis di kanan): `KELAS AWAL` (pilihan pendaftar) dan `ALASAN KELAS`.
  `KELAS TUJUAN` berisi kelas yang ditetapkan -> Surat Diterima, Data Induk (keterangan kelas tujuan), Rincian Biaya (jadwal ujian) ikut kelas baru.
- Pimpinan melihat "Kelas disesuaikan: kelas 12 → kelas 11 · Alasan" sebelum menyetujui.
- Saat disetujui, email "Pendaftaran Anda DITERIMA" menyebut penyesuaian kelas dan melampirkan lembar terpisah
  **Surat Keterangan Penyesuaian Kelas** (nomor `DAF-…/KLS`, berisi kelas pilihan, kelas ditetapkan, alasan, TTD Kepala). Dokumen juga
  dapat diunduh di halaman status pendaftaran (dokumen `kelas`), yang menampilkan kartu penyesuaian kelas.
- Tidak ada perubahan Supabase.

## v1.144.0 — Penawaran Kerja Sama Mitra Lembaga (MoU) otomatis
- Menu baru **Penawaran Kerja Sama Mitra** (Admin, Superadmin, Kepala Sekolah, Bendahara; izin `penawaranMitra`, fungsi `waStafMou*`,
  berkas `apps_script/PenawaranMitra.gs`, layar `lib/referral/penawaran_mitra.dart`).
- Tujuan selalu **lembaga**: Pondok Pesantren, LPK / P3MI (PJTKI), Yayasan / Lembaga Sosial, Perusahaan, Lembaga Lainnya. Isian: nama,
  legalitas (opsional), alamat, pimpinan & jabatan, email (wajib), HP, jangka waktu (6/12/24/36 bulan), paragraf tambahan.
- Satu PDF: (1) surat resmi penawaran bernomor `NNN/PKS-MITRA/<bulan romawi>/<tahun>` dengan TTD Kepala; (2) draft Nota Kesepahaman
  13 pasal (maksud & tujuan, ruang lingkup, hak & kewajiban PIHAK PERTAMA dan PIHAK KEDUA, tata cara pendaftaran & pembayaran — tanpa
  tunai, imbalan, larangan, pelindungan data pribadi (UU 27/2022), jangka waktu, evaluasi & pengakhiran, keadaan kahar, perselisihan,
  penutup; kolom meterai); (3) lampiran skema pendapatan mitra promotor + contoh perhitungan.
- Skema diambil dari aturan referral yang berlaku (cashback, biaya resmi pendaftaran, biaya pendidikan bawaan per paket, persen bagi
  hasil dari Supabase `rf_persen`, minimal penarikan) — sama dengan perhitungan saldo promotor di aplikasi.
- Pratinjau PDF tanpa menyimpan; Kirim -> nomor surat, PDF disimpan di folder referral, dikirim ke email lembaga (lampiran), tercatat di
  tab baru **PENAWARAN MITRA** (status Terkirim / Gagal kirim). Riwayat dapat mengunduh ulang PDF. Tidak ada perubahan Supabase.

## v1.145.0 — Unduh format nilai ujian & templat nilai diskusi per rombel
- Selain unduh per mapel, kini ada unduh **semua mapel satu rombel sekaligus**: satu `.zip` berisi satu `.xlsx` per mapel.
  Isi & kode format tiap file sama persis dengan unduh per mapel, jadi **unggah tetap per mapel** (tidak ada perubahan cara unggah).
- Nilai ujian (UTS / UAS / Ujian Lainnya): `waStafNilaiFormatRombel` (Nilai & Rapor, tombol "Unduh semua mapel" di judul tiap rombel,
  semester berjalan) dan `waStafNilaiUnitFormatRombel` (Koordinator Unit, hanya siswa unitnya). Tab NILAI dibaca sekali untuk semua mapel.
- Nilai diskusi: `waStafDiskusiTemplatUnduhRombel` (Templat Nilai Diskusi). Mapel yang belum punya diskusi berjalan/lewat dilewati dan
  disebutkan. Tab jawaban dibaca sekali.
- Izin sama dengan unduh per mapel (fitur nilaiRapor / nilaiUnit / nilai). Tidak ada perubahan Supabase.
- Perbaikan: surat penawaran mitra (v1.144.0) — kolom Nomor / Lampiran / Perihal kini rata (titik dua di kolom sendiri, baris lanjutan sejajar).

## v1.146.0 — Penawaran MoU langsung menjadi Mitra Promotor (lembaga)
- Di riwayat **Penawaran Kerja Sama Mitra**, penawaran berstatus Terkirim / Gagal kirim punya tombol **Jadikan Mitra Promotor**.
  Keputusan hanya oleh **Admin / Kepala Sekolah** (`waStafMouTetapkanMitra` memakai `mtrPetugas_`); Bendahara tetap bisa membuat & mengirim penawaran.
- Wajib: centang "lembaga sudah bersedia" + cara menyatakan bersedia (Lisan / Chat WhatsApp / Balasan email / Lainnya + keterangan). Tercatat di CATATAN mitra
  dan KETERANGAN penawaran (status penawaran -> "Menjadi mitra").
- Akun tab MITRA PROMOTOR dibuat langsung **Aktif** dari data penawaran (tanpa KTP/selfie): NAMA = nama lembaga, EMAIL = email lembaga (username),
  HP dari penawaran bila belum dipakai mitra lain, kolom baru `JENIS` = Lembaga, `SANDI AWAL` = Ya, `ID PENAWARAN`. Kode/link referral langsung dibuat;
  rekening pencairan (atas nama lembaga) diisi mitra sendiri di menu Referral. Email petunjuk masuk dikirim ke lembaga (+ tombol salin pesan WhatsApp).
- Sandi awal **123456** hanya bisa dipakai untuk membuat PIN: `waMitraMasuk` (kini menerima nomor HP **atau email**) mengembalikan `wajibPin` + token sekali pakai
  (15 menit), bukan sesi. `waMitraBuatPin` menyimpan PIN baru (tidak boleh mudah ditebak / sama dengan sandi awal), mengosongkan `SANDI AWAL`, lalu membuka sesi.
  Setelah itu sandi awal tidak berlaku. Reset PIN oleh admin juga mengosongkan `SANDI AWAL`.
- Link `?mitra=masuk` (web) langsung membuka halaman masuk mitra. Tidak ada perubahan Supabase.

## v1.147.0 — Draft MoU otomatis menjadi Nota Kesepahaman SAH saat "Jadikan Mitra Promotor"
- Saat Admin / Kepala Sekolah menekan **Jadikan Mitra Promotor**, sistem langsung menerbitkan PDF **Nota Kesepahaman sah** bertanggal hari itu
  (`pmSahkan_`): isi pasal & lampiran skema sama dengan draft yang dikirim (skema diambil dari kolom SKEMA penawaran = yang disetujui lembaga,
  bukan aturan terbaru), tanpa surat penawaran dan tanpa tanda DRAFT.
- "Pada hari ini <hari> tanggal <terbilang> bulan <bulan> tahun <terbilang>" diisi otomatis; jangka waktu ditulis "sejak <tanggal sah> sampai dengan <tanggal akhir>"
  (+ masa bulan − 1 hari); Pasal Penutup memuat dasar pengesahan (pernyataan kesediaan PIHAK KEDUA melalui lisan / chat WhatsApp / balasan email, tercatat di sistem,
  UU ITE) dan opsi tanda tangan basah bermeterai tanpa mengubah tanggal berlaku. Kolom PIHAK KEDUA: cap "Menyatakan bersedia melalui ... <tanggal>"; PIHAK PERTAMA: TTD digital Kepala.
- PDF disimpan di folder referral; tab PENAWARAN MITRA mendapat kolom baru `MOU SAH`, `TANGGAL SAH`, `CARA SETUJU` (ditambahkan otomatis).
  MoU sah dilampirkan pada email akun mitra. Riwayat: tombol **MoU sah · <tanggal>** (unduh, `waStafMouUnduh(token, id, 'sah')`).
- Mitra yang dibuat sebelum versi ini: tombol **Terbitkan MoU sah** (`waStafMouTerbitkanSah`, Admin / Kepala Sekolah) — tanggal = tanggal dijadikan mitra.
- Tidak ada perubahan Supabase.

## v1.148.0 — Rapikan identitas para pihak di MoU + watermark lembaga tiap halaman
- Identitas PIHAK PERTAMA di Nota Kesepahaman (draft & sah) dipisah per baris: **Alamat**, **Izin operasional**, **Akta notaris**, **SK Kemenkumham**
  (diurai otomatis dari baris kop PENGATURAN > KOP KWITANSI, `pmIdentitasPkbm_`; bila tidak terurai -> satu baris Alamat). PIHAK KEDUA: **Legalitas** baris sendiri.
- Titik dua di kolom tersendiri sehingga isi yang turun baris sejajar dengan baris pertama (MoU, surat diterima, surat penyesuaian kelas, rincian biaya).
- **Watermark logo lembaga** samar di tengah setiap halaman PDF penawaran & MoU (Google membuat PDF dengan Chromium: `position:fixed` diulang per halaman).
  Logo = `assets/logo_kop.png` (sama dengan watermark cetakan aplikasi), disalin ke `apps_script/LogoKop.gs` oleh `node tool/buat_logo_gs.js`;
  tes backend gagal bila keduanya berbeda. Tidak ada perubahan Supabase.

## v1.149.0 — Logo kop otomatis & proporsional
- Kop surat dokumen server (`rlKopHtml_`: penawaran mitra, MoU, surat diterima, penyesuaian kelas, rincian biaya): bila PENGATURAN > LOGO KOP kosong
  atau gagal dibaca, memakai logo lembaga bawaan (`LOGO_KOP_B64` = `assets/logo_kop.png`).
- Logo di kotak 22 mm dengan rasio asli (`max-width/max-height`, tidak ditarik/gepeng, logo lebar maupun tegak tetap proporsional);
  kop berupa tabel 3 kolom simetris (24 mm | teks | 24 mm) sehingga teks kop tetap di tengah halaman.
- Baris keterangan kop diperkecil seperlunya (8,5 -> min 6,5 pt) agar muat satu baris; lebih panjang lagi boleh terlipat.
- `kluLogoBawaan_` (dokumen ujian/kelulusan) memakai logo bawaan yang sama tanpa mengunduh. Tidak ada perubahan Supabase.

## v1.150.0 — Format nilai per siswa (1 siswa × banyak mapel)
- Pelengkap format per mapel: satu file untuk **satu siswa**, berisi semua mapelnya. Dua file terpisah (`apps_script/NilaiSiswaXlsx.gs`):
  - **Nilai ujian per siswa**: baris = mapel siswa itu yang boleh dinilai pengunduh; kolom NILAI UTS | KET. UTS | NILAI UAS | KET. UAS |
    NILAI UJIAN LAINNYA | KET. LAINNYA (+ TUTOR). Kode format `NILAISv1|rombel|ID WB|tahun|semester|HMAC`. File per mapel yang diunggah di menu ini ditolak dengan pesan jelas.
    Endpoint: `waStafNilaiSiswaDaftar`, `waStafNilaiSiswaFormat`, `waStafNilaiSiswaPratinjau`, `waStafNilaiSiswaTerapkan` (satu `nilInputInti_` per mapel × jenis,
    aturan & penolakan sama dengan input tutor; kehadiran di bawah syarat tetap disimpan dan disembunyikan dari siswa).
  - **Koordinator Unit**: `waStafNilaiUnitSiswa{Daftar,Format,Pratinjau,Kirim}` — hanya siswa unitnya; satu foto bukti + catatan, lalu dikirim sebagai
    satu batch NILAI UNIT (Menunggu) per mapel × jenis (`nuKirimInti_`, inti yang sama dengan kirim per mapel) agar tutor pengampu tiap mapel mengonfirmasi miliknya.
  - **Nilai diskusi per siswa**: baris = mapel e-learning, kolom = gabungan "Sesi N · Smt S" semua mapel; sel mapel yang tidak punya diskusi pada sesi itu
    dikunci ("–"). Kolom ID MAPEL / ID DISKUSI + nama siswa ikut ditandatangani (`DSISv1`). Endpoint `waStafDiskusiSiswa{Daftar,Unduh,Pratinjau,Terapkan}`;
    hak per mapel = `ndBolehNilai_` (sama dengan templat per mapel), penulisan lewat `dtTulis_` (satu kali baca + tulis tab jawaban untuk semua mapel).
- Aplikasi: Nilai & Rapor > ikon format di judul rombel > **Format per siswa**; Nilai Unit > **Format per siswa**; Templat nilai diskusi > **Templat per siswa**.
  Layar daftar siswa (cari nama/NISN) dengan tombol unduh & unggah per siswa; unggah = pratinjau (mapel · jenis/sesi, lama → baru) lalu simpan.
- Izin: fitur nilaiRapor / nilaiUnit / nilai (sama dengan format per mapel). Tidak ada perubahan Supabase (nilai tetap ditulis ke spreadsheet).

## v1.151.0 — Format nilai per rombel (banyak siswa × banyak mapel)
- **Leger nilai ujian per jenis** (`waStafNilaiLeger{Format,Pratinjau,Terapkan}`, Koordinator Unit `waStafNilaiUnitLeger{Format,Pratinjau,Kirim}`):
  satu file per jenis (UTS / UAS / Ujian Lainnya, pilih saat unduh & unggah; beda jenis ditolak), baris = siswa, kolom = mapel.
  Sel siswa yang tidak dapat dinilai pengunduh pada mapel itu dikunci "–". Tanpa kolom keterangan: keterangan nilai yang sudah ada dipertahankan.
  Kode `NILAILv1|jenis|rombel|tahun|semester|HMAC` ikut menandatangani urutan baris KODE MAPEL (kolom tidak bisa ditukar).
  Simpan = satu `nilInputInti_` per mapel; Koordinator Unit = satu batch NILAI UNIT per mapel dengan satu foto bukti.
- **Nilai diskusi per rombel** (`waStafDiskusiRombel{Unduh,Pratinjau,Terapkan}`): satu baris per siswa × mapel (urut per siswa), kolom = gabungan sesi;
  pasangan ID MAPEL → ID DISKUSI ditandatangani (`DSISv1R`), baris boleh difilter/diurutkan di Excel. Simpan lewat `dtTulis_` (sekali tulis).
- Cache pratinjau dipotong per 90.000 karakter (`nxsCachePut_` / `nxsCacheGet_`) karena pratinjau satu rombel bisa ribuan nilai (batas CacheService 100 KB);
  pratinjau ke aplikasi dibatasi 400 baris (`jumlah` = total yang disimpan).
- Aplikasi: layar format per siswa kini punya kartu **Semua siswa <rombel> (satu file)** dengan Unduh / Unggah leger (ujian) atau templat rombel (diskusi).
  Tidak ada perubahan Supabase.

## v1.151.1 — Format nilai: tampilkan nilai tercatat (termasuk hasil ujian online), kunci yang ≥ KKM
- Masalah: format/template UAS kosong padahal siswa sudah ikut UAS masa serentak. Hasil ujian online ada di tab Hasil Ujian TH.E-Course
  (dipakai leger), sedangkan format hanya membaca tab NILAI (nilai manual).
- Kini semua format ujian (per mapel, per rombel .zip, per siswa, leger rombel) menampilkan **nilai tercatat**: nilai manual tab NILAI, lalu nilai
  ujian online TH.E-Course (sama dengan leger: nilai terbaik ujian jadwal semester berjalan) bila belum ada nilai manual (`nxlCtx_`, `nxlTercatat_`).
- Aturan (KKM dari menu **Aturan Nilai**, `nilAturan_().kkm`, sama dengan leger/rapor):
  - nilai tercatat **≥ KKM** → sel terkunci, nilai resmi tetap dipakai; unggahan yang berisi angka lain ditolak per sel (dijelaskan di pratinjau);
  - **kosong atau di bawah KKM** → boleh diisi / diperbarui (remedial).
  - Diperiksa ulang saat menyimpan (`nxlSaringKosong_`, juga kirim Koordinator Unit) agar nilai yang mencapai KKM sejak pratinjau tidak tertimpa.
- Berlaku juga untuk nilai **diskusi per sesi** (templat per mapel, per siswa, per rombel): nilai ≥ KKM terkunci (`dtSel_`), dan `dtTulis_` melewati
  baris yang sudah ≥ KKM. Koreksi nilai yang sudah mencapai KKM tetap bisa lewat input di aplikasi (leger / penilaian diskusi). Tidak ada perubahan Supabase.

## v1.152.0 — Saklar buka nilai dispensasi (ON/OFF, siswa tertentu atau semua)

- Menu Kelayakan Ujian → Permohonan → **Dispensasi · buka nilai** (Admin / Kepala Sekolah).
- Tiap siswa dispensasi (semua jenis: Akademik, Keuangan, Keduanya) punya saklar **Buka nilai ON/OFF**.
  - **ON**: semua nilai ujian itu tampil ke siswa walaupun kelayakan dari semua aspek (akademik maupun biaya ujian) belum terpenuhi. Wajib alasan.
  - **OFF**: kelayakan kembali menjadi penentu (nilai `**` bila kriteria akademik / biaya belum terpenuhi).
  - Status kelayakan / dispensasi **tidak dihapus** dalam kedua posisi.
- Bisa untuk **siswa tertentu** (saklar per siswa, atau pilih beberapa → ON/OFF terpilih) atau **semua siswa dispensasi** semester berjalan (opsional per ujian UTS/UAS/UPK).
- Data tetap satu kolom `NILAI DIBUKA` di tab permohonan kelayakan (spreadsheet); kosong = OFF. Cache Supabase siswa terkait ditandai basi agar nilai dihitung ulang.
- Saklar "Buka nilai semua siswa" per masa ujian (v1.139.0) tetap ada dan tetap membuka semua siswa peserta masa itu.

## v1.152.0 (Apps Script) — Rekap nilai masa ujian membaca nilai upload

- Rekap nilai masa (UTS / UAS) sebelumnya hanya membaca tab Hasil Ujian (ujian online), sehingga nilai hasil upload format / input Nilai & Rapor tidak muncul.
- Kini juga membaca tab NILAI (semester masa itu), dengan urutan sama seperti rapor: nilai di NILAI dipakai lebih dulu, bila tidak ada → hasil ujian online.
- Nilai dari upload / input diberi tanda **U** (layar & PDF; aplikasi yang ada sudah menampilkannya, tidak perlu APK baru). Statistik tertinggi/terendah/rata-rata ikut menghitungnya.
- Nilai kiriman Koordinator Unit yang masih Menunggu belum dihitung sampai disetujui.

## v1.153.0 — Izin lokasi wajib & peta sebaran peserta didik (realtime)

- **Izin lokasi wajib** (APK & web) untuk semua akun yang masuk (staf & siswa): `GerbangLokasi` menahan beranda sampai izin lokasi diberikan dan GPS aktif. Mode "Lihat Sebagai" tidak tertahan.
- **Siswa**: selama aplikasi terbuka, lokasi terakhir dikirim ke Supabase `lokasi_kirim` (saat berpindah ≥ 25 m, paling cepat 20 dtk sekali, minimal tiap 2 menit). Berhenti saat aplikasi ditutup / di latar belakang. Layar izin menjelaskan bahwa lokasi dibagikan ke sekolah.
- **Supabase** (migrasi `lokasi_siswa_peta_sebaran`):
  - tabel `lokasi_siswa` (PK id_rombel + kunci_nama): hanya posisi TERAKHIR, tanpa riwayat; RLS aktif tanpa kebijakan (tidak terbaca langsung); baris > 7 hari dibersihkan.
  - `lokasi_kirim(p_tanda, p_nama, p_lat, p_lng, p_akurasi, p_platform)`: tanda siswa v2 + nama harus cocok; ≤ 1 tulis / 15 dtk per siswa.
  - `lokasi_peta(p_tanda)`: hanya staf berperan Admin, Kepala Sekolah, Bendahara, Koordinator Kurikulum; nama rombel dari `m_rombel`.
- Data lokasi bersifat operasional sesaat (bukan data akademik), sehingga tidak diarsipkan ke spreadsheet.
- **Menu "Peta Sebaran Peserta Didik"** (grup Warga Belajar; Admin, KS, Bendahara, Koordinator Kurikulum): peta (flutter_map + ubin CARTO Voyager/OSM) bergaya aplikasi ojek online: pin bulat berinisial (hijau = online ≤ 5 mnt, oranye ≤ 1 jam, abu lebih lama), kolom cari melayang, chip saring status & rombel, lembar bawah yang bisa ditarik berisi daftar siswa, kartu detail (waktu, akurasi ± m, platform) dengan lingkaran akurasi, tombol tampilkan semua & segarkan, pembaruan otomatis tiap 15 detik.

## v1.153.1 — Ubin peta sebaran: OpenStreetMap

- Ubin CARTO kini mewajibkan API key (peta tampil "API KEY REQUIRED"). Peta sebaran memakai ubin resmi OpenStreetMap (`tile.openstreetmap.org`, tanpa key, User-Agent paket aplikasi, atribusi tampil di atas lembar bawah).

## v1.153.2 — Kartu Pencapaian Studi: "Belum lunas" & tombol Bayar hanya bila memang ada tunggakan

- Nilai yang ditahan karena dispensasi **akademik** (tanpa tunggakan biaya ujian) sebelumnya tetap berlencana "Belum lunas" dan bertombol "Bayar".
- Kini lencana & tombol mengikuti alasan penahanan (`tertahan.bayar` dari `sbTertahan_`): ada sisa biaya ujian → "Belum lunas" + Bayar; selain itu → "Ditahan", tanpa tombol Bayar. Pesan alasan tetap sesuai status kelayakan.
- Apps Script: status ujian `Ditahan` (bukan `Tertahan`) bila alasannya bukan biaya, sehingga aplikasi lama pun tidak lagi menulis "Belum lunas".

## v1.153.3 — Ketuntasan: materi terlambat diunggah, dispensasi mengikuti kelayakan terkini, tombol hitung ulang

- **Item terlambat diunggah tutor** (kolom `Dibuat Pada` MATERI lebih akhir dari berakhirnya sesi itu) tidak lagi merugikan siswa: hanya dihitung bila sudah dibuka / dikerjakan, sama seperti item sesi yang masih berjalan. Nilai diskusi yang diunggah lewat templat (baris JAWABAN) tetap dihitung tuntas.
- **Nilai dispensasi akademik mengikuti kelayakan terkini** (`klAkaLive_`, semester berjalan): bila kini akademik terpenuhi, nilai tidak ditahan; bila belum, alasan memakai kekurangan terkini (bukan `MAPEL KURANG` saat dispensasi). Bagian biaya tetap seperti sebelumnya. Saklar Buka nilai ON tetap membuka semuanya.
- Upload nilai diskusi (`dtTulis_`) menandai sinkron Supabase penuh berikutnya agar penahanan nilai dihitung ulang.
- **Tombol "Hitung ulang nilai tertahan"** (Kelayakan Ujian → Permohonan → Dispensasi · buka nilai, Admin / Kepala Sekolah; `waStafKelayakanHitungUlang`): kelayakan akademik setiap dispensasi semester ini dihitung ulang dari data terkini, simpanan status ujian & beranda siswa di Supabase ditandai basi, lalu ditampilkan daftar siswa yang kini terpenuhi (nilai tampil) dan yang masih kurang beserta kekurangannya. Tidak mengubah permohonan, dispensasi, maupun saklar buka nilai.

## v1.153.4 — "Tugas tambahan selesai" dari kriteria Analisa Kelayakan (Admin)

- Rincian siswa di Analisa Kelayakan Ujian → tombol **Tugas tambahan selesai** (UTS / UAS semester berjalan, kriteria akademik belum terpenuhi, khusus Admin; `waStafKelayakanTugasTambahan`).
- Kekurangan diambil langsung dari kriteria kelayakan, hanya pada mapel yang belum memenuhi syarat dan hanya sesi sampai batas ujian:
  - ketuntasan kurang → materi yang belum dibuka dicatat dibaca (tab Baca Materi), diskusi yang belum ditanggapi dicatat tuntas TANPA nilai (tab Jawaban);
  - absensi kurang → sesi wajib absensi yang terlewat dicatat **Hadir** (tab Absensi).
  - Kuis/ujian sesi tidak diisi otomatis (ditampilkan sebagai sisa). Item yang terlambat diunggah tutor tidak diisi (sudah tidak dihitung).
- Pratinjau per mapel sebelum dicatat; keterangan wajib. Catatan bertanda "Diselesaikan Admin: Tugas tambahan <ujian>: <keterangan>" dan tercatat di tab PENYELESAIAN ADMIN + Log Aktivitas (sama seperti menu Penyelesaian oleh Admin).
- Sesudahnya simpanan nilai siswa di Supabase disegarkan, sehingga nilai dispensasi yang kini memenuhi kriteria langsung tampil.

## v1.153.5 — Tugas tambahan selesai (massal)

- Endpoint baru `waStafKelayakanTugasTambahanMassal(token, q)` (Admin/Superadmin, semester berjalan):
  - Pratinjau `{ujian, idRombel?, pratinjau: true}` → semua siswa aktif yang kriteria akademik UTS/UAS-nya belum terpenuhi (seluruh rombel, atau satu rombel), dengan jumlah absensi/materi/diskusi yang bisa dilengkapi; siswa yang hanya tersisa kuis sesi dipisah (`hanyaKuis`).
  - Catat `{ujian, idWbs: [...], catatan}` (maks 40 siswa per panggilan; aplikasi mengirim bertahap) → satu kunci, satu batch per tab (Absensi, BACA, JAWABAN, PENYELESAIAN ADMIN), lalu penyegaran cache/Supabase sekali.
- Logika per siswa sama persis dengan versi per siswa (v1.153.4); keduanya kini memakai `klTtRencana_` + `klTtTulis_`.
- Aplikasi: Analisa Kelayakan → (UTS/UAS semester berjalan, akun Admin) tombol **Tugas tambahan selesai (massal)** → daftar centang (bawaan semua tercentang; pilih Semua rombel / rombel ini) → keterangan → dicatat.

## v1.154.0 — Cetak tagihan (per siswa / per tagihan)

- Endpoint baru `waStafTagihanCetak(token, q)` (peran keuangan: lihat). Membaca spreadsheet (sumber utama) dan mengembalikan baris tagihan × siswa (`namaTagihan, jatuhTempo, nama, nisn, namaRombel, tagihan, dibayar, keringanan, sisa, status`) + daftar tagihan & rombel. Filter q: `status` (belum/lunas/semua), `idRombel`, `idTagihan[]`, `nonaktif`.
- Aplikasi: Tagihan Warga Belajar → ikon cetak → pilih **Per nama siswa** (opsi satu halaman per siswa berkop + TTD bendahara) atau **Per nama tagihan** (rincian nama siswa), status, rombel, dan tagihan → PDF (F4) dengan subtotal dan jumlah seluruhnya.

## v1.154.1 — Mutasi tagihan siswa (rekening koran)

- Endpoint baru `waStafTagihanMutasi(token, {idWb, dari?, sampai?})` (peran keuangan: lihat), membaca spreadsheet: ringkasan tagihan aktif siswa, lalu mutasi berurutan tanggal — debit = tagihan terbit (kolom DIBUAT PADA; cadangan jatuh tempo), kredit = pembayaran sah (TRANSAKSI) & keringanan (KERINGANAN TAGIHAN) — dengan saldo tunggakan berjalan, saldo awal (bila ada rentang) dan saldo akhir (= sisa tagihan).
- `keuTagObj_` kini juga membawa `dibuatPada`.
- Aplikasi: layar Mutasi tagihan + Cetak PDF (A. Data tagihan, B. Mutasi, TTD Bendahara). Dibuka dari Data Induk (menu cetak), rincian tagihan (ketuk siswa), dan cek tunggakan (pindai kartu).

## v1.154.2 — Mutasi tagihan semua siswa (global)

- Perhitungan mutasi dipisah: `keuMutasiKonteks_()` (sekali baca TAGIHAN, TRANSAKSI, KERINGANAN TAGIHAN) + `keuMutasiWb_(w, c, dari, sampai)`; `waStafTagihanMutasi` memakainya.
- Endpoint baru `waStafTagihanMutasiMassal(token, {idRombel?, dari?, sampai?, hanyaTunggakan?})`: mutasi semua siswa aktif yang bertagihan (urut rombel, nama).
- Aplikasi: Tagihan Warga Belajar → ikon mutasi → pilih rombel (atau global PKBM), hanya yang menunggak, periode, isi PDF (ringkasan saja / ringkasan + mutasi tiap siswa di halaman tersendiri). Ringkasan: per rombel (siswa, menunggak, total tagihan, dibayar, keringanan, sisa) + daftar siswa + TTD Kepala & Bendahara.

## v1.154.3 — Rincian tagihan sudah / belum terbayar di semua cetak mutasi

- `keuMutasiWb_` kini menyertakan per tagihan: `keterangan`, `bayar` (rincian pembayaran & keringanan: tanggal, jumlah, cara/alasan, referensi) dan `lunasPada`.
- Cetak mutasi per siswa (satu siswa maupun bagian per siswa di cetak massal): kotak STATUS (LUNAS / BELUM LUNAS + total yang harus dibayar), A. tagihan yang belum terbayar (beserta pembayaran sebelumnya), B. tagihan yang sudah lunas (tanggal lunas + rincian pembayaran), C. mutasi rekening koran. Pilihan "Keperluan cetak" (pengambilan ijazah, pembagian rapor, mengikuti ujian, pindah sekolah, arsip) tercantum di kepala dokumen.
- Ringkasan massal: daftar siswa memuat rincian nama tagihan (nominal, sisa / lunas) + bagian C. ringkasan per nama tagihan.
- Rekap global (Mutasi tagihan semua siswa): bagian **Ikhtisar** (siswa bertagihan / lunas semua / menunggak, total diterbitkan, terbayar, keringanan, belum terbayar, persentase tertagih) dan **D. Rincian per tagihan**: untuk tiap tagihan, daftar siswa yang belum lunas (dibayar, sisa) dan yang sudah lunas (tanggal lunas). Bisa dimatikan lewat sakelar; untuk laporan rapat/yayasan pilih "Ringkasan saja" dan matikan "hanya yang menunggak".

## v1.155.0 — Cetak daftar siswa remedial (per mapel / per rombel)

- Rencana Remedial → **Cetak daftar remedial**: PDF dari data `waStafRemedialData` (siswa di bawah KKM satu masa ujian, dalam wewenang pengguna) — tidak ada pembacaan data baru. `waStafRemedialData` kini menyertakan `lembaga` untuk kop.
- Pengelompokan per mapel (untuk tutor pengampu) atau per rombel (untuk wali kelas); penyaring mapel, rombel, hanya yang belum selesai; ringkasan jumlah (belum ada rencana / sedang remedial / sudah dinilai); opsi satu halaman per kelompok dan kolom kosong "Nilai remedial" & "Paraf".

## v1.155.1 — Rapikan dokumen kelulusan & tabel cetakan bening (Apps Script)

- Kelulusan (Berita Acara, SK, Daftar lulusan): ruang cap & tanda tangan 32 mm; "Ketua Yayasan" sejajar "Kepala PKBM"
  (jabatan & nama sebaris); SK memakai butir gantung (Menimbang/Mengingat), "MEMUTUSKAN:", Menetapkan berisi judul lengkap,
  diktum KESATU/KEDUA/KETIGA, blok "Ditetapkan di / Pada tanggal" rata kiri.
- Semua HTML -> PDF di server (`waStafHtmlPdf`, `kluPdf_`, arsip, laporan nilai, kisi-kisi, RPP, ujian terpusat, MoU) disisipi
  `pdfBening_`: `table,thead,tbody,tfoot,tr,th,td{background-color:transparent!important}` sehingga watermark/tanda air (z-index:-1)
  tidak terpotong header berwarna/putih. Berlaku juga untuk cetakan aplikasi tanpa APK baru; CSS header berwarna di sumber Flutter ikut dihapus.

## v1.155.2 — Ruang cap & tanda tangan seragam di semua cetakan (Apps Script)

- `pdfRuangTtd_` (dipanggil dari `pdfBening_`, jadi berlaku di setiap HTML -> PDF server, termasuk cetakan aplikasi lewat
  `waStafHtmlPdf`): pola "Jabatan<br>x3-6 Nama" diganti jarak tetap `TKS.RUANG_MM` (32 mm). Tanpa APK baru.
- Cap & tanda tangan sebanding ruang: `TKS.TTD_MM` 25, `TKS.CAP_MM` 33 (sebelumnya 19/29 untuk ruang ~20 mm); lebar dibatasi
  (`TTD_MAKS_LEBAR` 62 mm, `CAP_MAKS_LEBAR` 42 mm) dengan rasio gambar tetap. Kelulusan memakai `TKS.RUANG_MM` yang sama.

## v1.155.3 — Perbaikan cetak tagihan per siswa berkop (E210 "Dokumen terlalu besar")

- Penyebab: mode berkop per siswa = satu `<div class="hal">` per siswa, dan `sisipWatermark` menempel salinan PNG watermark
  (~60-100 KB base64) di setiap halaman; 30+ siswa melewati batas 3 MB `waStafHtmlPdf`.
- Server (`pdfGambarSekali_`, dipanggil di `waStafHtmlPdf`/`waSiswaHtmlPdf` sebelum cek ukuran): PNG data-URI berulang disimpan sekali
  sebagai latar CSS, tiap halaman memakai kelasnya (rasio dari header PNG). Langsung berlaku tanpa APK.
- Aplikasi (`sisipWatermark`): watermark per halaman juga dikirim sekali (kelas `.wmh`), sehingga unggahan kecil.
- `cetak_tagihan.dart`: halaman siswa pertama kini juga `class="hal"` (sebelumnya tanpa watermark).

## v1.156.0 — Simulasi biaya pendidikan calon siswa

- Menu Keuangan > Simulasi Biaya Pendidikan (juga tombol di Biaya Standar). Estimasi sejak mendaftar sampai kelas akhir untuk calon
  yang BELUM mendaftar; tidak ada data yang ditulis.
- Server `SimulasiBiaya.gs`: `waStafTagihanSimulasiBiaya` (data) & `waStafTagihanSimulasiBiayaCetak` (PDF berkop), izin `keuWajib_ lihat`.
  Kriteria biaya pendidikan sama dengan pendaftaran: jalur link (rlAturan_, RL.USIA/BULAN_BATAS) atau langsung (bsAturan_).
  Ujian dari `bpJadwalUjian_` (kalender/masa ujian), urutan prioritas sama dengan Rincian Biaya pendaftar.
- Nominal bisa disesuaikan khusus simulasi (`ubah`: daftar, aqr, didik, uts, uas, upk, potongan, wajibDidik otomatis/ya/tidak);
  pengaturan lembaga tidak berubah, nominal yang diubah dicantumkan di PDF.
- Konstanta bernama `SIMB` (nama `SB` sudah dipakai SyaratBayar.gs).

## v1.156.1 — Simulasi biaya: usia wajib (tanggal lahir atau usia saat ini)

- Kriteria usia selalu diperhitungkan: `sbSimulasi_` menolak bila tanggal lahir DAN `usiaKini` kosong.
- `usiaKini` (usia saat ini): tahun lahir = tahun ini - usia; usia pada tahun daftar dihitung otomatis. Bila hasilnya tepat di batas,
  ada catatan bahwa usia bisa +1 bila ulang tahun tahun ini belum lewat (pastikan dengan tanggal lahir).
- Aplikasi: pilihan "Tanggal lahir" / "Usia saat ini"; Hitung/Cetak meminta usia diisi dulu.

## v1.156.2 — PDF simulasi biaya untuk calon siswa: tanpa catatan internal (Apps Script)

- Dihapus dari PDF: teks pilihan pembayaran, daftar nominal yang disesuaikan, dan "Simulasi ini bukan tagihan" (nominal yang diubah tetap tampil di layar aplikasi untuk petugas).
- Bila biaya pendidikan ditetapkan/dibebaskan petugas, PDF menulis "sesuai ketetapan lembaga" (`didik.alasanCalon`), dan saran usia/bulan daftar tidak dicetak agar tidak bertentangan.
- v1.156.3: waktu bayar biaya pendidikan di simulasi tidak lagi menyebut "boleh dicicil" ("Setelah biaya pendaftaran lunas, sesuai ketentuan lembaga").
- v1.156.4: saran "bila mendaftar Januari–akhir bulan batas tahun depan, biaya pendidikan tidak dikenakan" dihapus dari simulasi (layar & PDF).
- v1.156.4: catatan simulasi hanya "Tanggal ujian bertanda (perkiraan) ..."; catatan biaya pendidikan tidak dikenakan & peringatan ulang tahun dihapus.

### Impor Dapodik → salinan siswa segera
- `waAdminDapodikTerapkan` kini memanggil `iksIndukSegera_()` sesudah kunci dilepas (hanya bila ada siswa/rombel yang ditambah, diperbarui, atau dinonaktifkan): tabel `rombel` dan `wb` langsung dikirim ke `induk_set` (tetap memakai sidik, jadi tidak mengirim bila tidak berubah). Hasil `supabase: true/false` ikut dikembalikan; galat dicatat di Log Galat tanpa menggagalkan impor, dan `bljPemicu` tetap mengulang ±10 menit kemudian.
- `waAdminDapodikTerapkan` juga menandai salinan data induk (ITS) dan keuangan (KSB) basi, supaya pemicu berikutnya menghitung ulang.
- `iksKirimInduk_` (satu tabel) dipakai bersama oleh `iksPemicu_` dan `iksIndukSegera_`.

### Pendaftaran referral tidak membuat data ganda (v1.156.2)
- `rlWbAda_(d)` mencari pendaftar di WARGA BELAJAR: NIK (16 angka), lalu NISN, lalu nama + tanggal lahir.
- Persetujuan link (`waStafRefVerifLinkPutus`) dan penyelesaian referral promotor (`rfSelesaikan_`) memakai ID WB yang sudah ada bila cocok: hanya kolom kosong yang diisi (`rlWbPakai_`), status Aktif tidak diturunkan (selain Aktif menjadi Calon / Aktif sesuai jalur). Tagihan dibuat atas ID WB itu.
- Detail pendaftaran menampilkan kartu "Sudah ada di Data Induk" sebelum petugas menyetujui. Pembatalan hanya menonaktifkan WB berstatus Calon, jadi siswa Aktif hasil Dapodik aman.

### Email pendaftar referral berformat
- `rlEmail_` memakai `rlSurelHtml_`: header (logo lewat `inlineImages` cid:logo, nama yayasan & lembaga dari `kwKop_`), lencana status (`rlSurelGaya_` menurut judul), isi singkat, kotak daftar lampiran, tombol halaman status, kode pendaftaran, kaki berisi baris Sekretariat/eMail dari KOP KWITANSI.
- Email "Pendaftaran Anda DITERIMA" tidak lagi menuliskan rincian biaya/jadwal di badan email; cukup mengarahkan ke lampiran (Rincian Biaya, Surat Pernyataan Diterima, Surat Penyesuaian Kelas bila ada).
- Pengaturan Lembaga punya kolom **NO WA** (label "NO WA SEKRETARIAT"; `IND.pengaturan.kolomTambah`, dibuat otomatis oleh `indPastikanKolom_` saat Pengaturan Lembaga dibuka/disimpan, format teks agar 0 di depan tidak hilang, divalidasi `indNoWa_` 9–15 angka). `kwKop_` kini juga mengembalikan `npsn`, `alamat`, `wa`.
- Kaki email pendaftar: nama lembaga · NPSN / alamat sekretariat / email · WA (tautan wa.me).

## v1.157.0 — Tahap 5 (tulis): simpan Data Induk & persetujuan pendaftaran mandiri

Migrasi Supabase: `tahap5_tulis_induk_dan_pdm` (sudah diterapkan).

| Aksi di aplikasi | RPC Supabase | Antrean `bl_antrean` | Diterapkan Apps Script oleh |
|---|---|---|---|
| Simpan Data Induk (semua tabel) | `ind_staf_simpan(p_tanda, p_tabel, p_d)` | `ind_simpan` | `itsIndSimpan_` → `indSimpanInti_` |
| Nonaktifkan Data Induk | `ind_staf_nonaktif(p_tanda, p_tabel, p_id)` | `ind_nonaktif` | `itsIndNonaktif_` → `indNonaktifInti_` |
| Setujui / tolak pendaftaran mandiri | `pdm_staf_putus(p_tanda, p_id, p_d)` | `pdm_putus` | `itsPdmPutus_` → `pdmPutusInti_` |

Alur:
- Supabase memeriksa hak dan isian dengan aturan yang sama seperti Apps Script.
- Supabase lalu memperbarui salinan tampilan (`ind:*`, `pdm:*`) seketika dan menaruh antrean.
- Trigger antrean membangunkan `waSbAntrean`, yang menulis ke Spreadsheet. Spreadsheet tetap sumber utama.

Pengaman:
- **Bendera aktivasi.**
  - Salinan `ind:*` harus memuat kunci `manual`, dan salinan `pdm:*` harus memuat `tulisSb`.
  - Keduanya hanya dikirim oleh Apps Script versi ini.
  - Sebelum deploy Apps Script, RPC menjawab `{lama:true}` dan aplikasi memakai jalur Apps Script lama. Dengan begitu antrean jenis baru tidak pernah sampai ke kode lama, yang akan membuangnya.
- **Jalur lama untuk kasus khusus.** Semua isian yang tidak lolos pemeriksaan dijawab `{lama:true}`, sehingga Apps Script yang menampilkan pesan galatnya. Ini juga berlaku untuk persetujuan yang punya kemiripan dengan "Data Induk".
- **Id baris baru.** Id dibuat di Supabase dan dikirim sebagai `_idBaru`. Bila antrean terproses dua kali, `indSimpanInti_` mengenali id yang sudah ada dan tidak menambah baris ganda.
- **Putusan pendaftaran yang terulang.** Bila status sudah bukan Menunggu, `pdmPutusInti_` dengan `antrean:true` menjawab `sudah` dan tidak galat.
- **Pemicu tidak menimpa tulisan baru.** `private.ind_tulis` mencatat kunci yang baru ditulis. `ind_set(..., p_awal)` dari pemicu `itsPemicu_` tidak menyisipkan atau menghapus kunci yang ditulis sesudah pemicu mulai membaca Spreadsheet.
- **Bila penerapan gagal.** Galat dicatat di Log Galat dan di log aktivitas (GAGAL), lalu salinan ditandai basi (`ind_kotor`). Setelah itu aplikasi kembali membaca isi Spreadsheet.

Tetap di Apps Script:
- **Persetujuan pendaftaran lewat link referral** (`waStafRefVerifLinkPutus`). Daftarnya belum disalin ke Supabase, dan satu langkah ini sekaligus membuat tagihan, PDF rincian biaya dan email berlampiran.
- **Impor Dapodik, cetak dokumen dan simpan banyak.**

## v1.158.0 — Fase 0 audit kinerja: ukur dan amankan

Rincian lengkap: `docs/audit/performance/18-MIGRATION-ROADMAP.md` bagian "Fase 0 — hasil pelaksanaan".

Migrasi Supabase (sudah diterapkan): `fase0_antrean_batas_percobaan`, `fase0_keu_kunci_idempoten`, `fase0_ops_telemetri`.

- **Antrean `bl_antrean`**: batas 8 percobaan, antrean mati dilaporkan ke Log Galat, sewa 7 menit. `bljAntreanUlang([id])` menghidupkan lagi butir mati.
- **Kunci idempoten keuangan**: `p_isi.kunci` / `d.kunci` pada transaksi baru, catat bayar, keringanan. Kompatibel: tanpa kunci perilakunya sama seperti dulu.
- **Telemetri** `ops_harian` (RPC `ops_catat`, anon, tanpa data pribadi): waktu panggilan dari aplikasi, alasan jalur cadangan, durasi pemicu, UrlFetch, sisa kuota email.
- **Webhook Midtrans** `refWebhook_` memakai kunci skrip.
- **Skema Supabase ke git**: workflow `skema-supabase.yml` (butuh secret `SUPABASE_DB_URL`).

## v1.180.0 — Leger/rapor dari salinan Supabase

SQL: `supabase/rancangan/22_leger_salinan.sql` (diterapkan 24 Des 2026) lalu `23_antrean_mati.sql` (input nilai yang mati tidak menahan salinan). Terapkan **sebelum** aplikasi 1.180.0 terbit: SQL lama menolak kunci `basi`, sehingga rekap kelas selalu jatuh ke Apps Script.

- `nsbData_` ikut menyimpan `leger:<idRombel>` (semester berjalan) ke `nl_tampil`. Rekap kelas dari putaran yang sama dipakai lagi, jadi rumusnya sama dengan `waStafLeger`.
- `nl_staf_leger(p_tanda, {idRombel, basi?})`: hanya untuk rombel di `rombelRapor` staf itu (Wali Kelas, Kepala Sekolah, Admin).
- `basi: true` (hanya pembukaan pertama layar): salinan basi sampai 12 jam boleh tampil dulu, lalu aplikasi mengambil yang terbaru. Cetak dan input dikunci sampai data terbaru datang. Aplikasi lama tidak terpengaruh.
- Salinan segar bisa tertinggal sampai 45 menit untuk nilai ujian online dan penilaian diskusi lewat Supabase. Layar menampilkan "Data per jam"; tarik ke bawah pada leger menghitung ulang di Apps Script.
- Semester lampau tetap Apps Script, kini disimpan di cache 30 menit.
- Tanda basi kini juga dipasang oleh impor diskusi (rombel/siswa/templat), nilai offline, Dapodik dan kenaikan kelas.

## v1.185.0 — Sesi Interaktif: satu sesi, satu diskusi

SQL: `supabase/rancangan/25_satu_diskusi.sql` (satu fungsi baca baru, `si_siswa_daftar`). Boleh diterapkan sebelum atau sesudah aplikasi terbit; tanpa fungsi ini hanya tanda di daftar sesi yang tidak tampil.

- Bila Sesi Interaktif sebuah sesi terbuka, siswa yang membuka Diskusi diarahkan menyelesaikan sesinya dulu. Pertanyaan dan syaratnya (50 kata) dari Sesi Interaktif.
- Aturan ini di aplikasi, bukan di server: aplikasi lama masih menampilkan diskusi biasa (150 kata, 3 tautan), dan server tetap menerimanya.
- Mematikan sakelar mapel mengembalikan diskusi biasa. Bila server tidak menjawab, diskusi biasa yang tampil supaya siswa tidak terhalang.

## v1.186.0 — Kesiapan Semester

SQL: `supabase/rancangan/26_kesiapan_semester.sql` (satu fungsi baca baru, `nl_staf_semester`). **Terapkan sebelum aplikasi terbit**; tanpa fungsi ini halamannya hanya menampilkan "belum bisa diperiksa".

- Menu Nilai & Rapor > Kesiapan Semester (Admin, Kepala Sekolah), dan kartu di beranda 30 hari menjelang semester berikutnya.
- Nilai kosong, input gagal, dan nilai di bawah KKM dihitung dari salinan nilai (`nl_tampil`), sama dengan leger. Diskusi belum dinilai, nilai unit, dan permohonan ujian memakai pemeriksaan yang sudah ada.
- Pemeriksaan yang gagal dimuat tampil "Belum bisa diperiksa", tidak pernah "Tuntas".

## v1.187.0 — Tutup Semester

Tanpa SQL. Server: `apps_script/TutupSemester.gs`, `Arsip.gs`.

- Kesiapan Semester menjadi tiga tahap: tuntaskan semester, siapkan semester berikutnya, lalu Tutup Semester (Admin). Server menghitung ulang nilai, wali, unit, kalender, dan materi saat menutup; tiga hitungan lain (input gagal, diskusi belum dinilai, permohonan ujian) dikirim aplikasi.
- Hal yang wajar ditandai "sudah diperiksa" beserta alasannya; tandanya gugur bila jumlahnya bertambah.
- Semester tetap berganti menurut kalender. Semester lama yang belum ditutup tidak diarsipkan dan tidak dihapus; UTS/UAS dan dispensasinya masih bisa diisi dari Kesiapan Semester (ke semester itu, lewat Apps Script).
- Penutupan bisa dibuka lagi selama datanya belum mulai dipindahkan. Status di Script Properties `TS_TUTUP` dan `TS_KECUALI`. Jeda tutup ke penghapusan: `TS.JEDA_HARI` (0).
- Arsip: baris dicocokkan isinya sebelum dihapus, salinan tidak pernah ditulis ulang dari database yang sudah dibersihkan, dan nilai yang gagal dibekukan menghentikan proses.

## v1.188.0 — Cek nilai terbaru pada pengajuan remedial

Tanpa SQL. Server: `naSelesaikanAju_` dan `waStafAjuCekNilai` di `apps_script/NilaiAcuan.gs`.

- Pengajuan remedial "Menunggu Tutor" yang nilai acuannya sudah >= KKM menjadi "Selesai" (catatan: nilai dan KKM-nya); siswa diberi tahu. Yang masih di bawah KKM, belum ada nilainya, atau KKM-nya tidak diketahui tetap menunggu tutor.
- Berjalan lewat tombol "Cek nilai terbaru" di Kotak Ujian, setelah nilai rombel disimpan, dan sekali per jam oleh pemicu.
- Sebabnya: daftar dari Supabase (`uj_staf_kotak`) memakai nilai ujian online saja, tidak mengenal nilai yang diinput tutor.
- v1.188.1: berlaku juga untuk pengajuan susulan. Susulan yang belum ada nilainya atau nilainya di bawah KKM tetap menunggu tutor.

## v1.189.0 — Kesiapan Semester: rombel siswa tidak cocok

Tanpa SQL. Server: `tsRombelBeda_`, `waStafSemesterRombel` di `apps_script/TutupSemester.gs`.

- Menandai siswa yang rombel akun belajarnya berbeda dari Data Induk, dan siswa yang absensi terakhirnya (dilakukan sendiri) ada di mapel rombel lain. Isian massal jam 00:01:00 diabaikan.
- Juga menandai siswa yang absensi atau diskusinya masih tercatat di rombel lama. Admin memindahkannya dengan mengetuk namanya (`waAdminSemesterRiwayat`); nilai tidak ikut dipindah.
- Impor Dapodik kini memindahkan riwayat saat membetulkan rombel akun, paling banyak 5 siswa per impor (`DPK_PINDAH_MAKS`). Pindah massal seperti kenaikan kelas tidak memindahkan riwayat.
- Pengajuan yang selesai otomatis lewat pemicu per jam kini langsung disalin ke Supabase (`ulKirim_` sesudah `naSelesaikanAju_`); sebelumnya baru tersalin pada salinan penuh dini hari.
- Dihitung ulang saat Tutup Semester; harus nol atau ditandai sudah diperiksa.

## v1.190.0 — Tanggal cover & biodata dapat dipilih

Tanpa SQL, tanpa perubahan server.

- Tanggal di atas tanda tangan Kepala pada halaman biodata dipilih sebelum mencetak, sama seperti rapor (`PilihTanggalCetak` di `lib/nilai/opsi_rapor.dart`). Tidak dipilih = hari ini.
- Berlaku untuk cetak per siswa, per rombel, dan ZIP per unit. Halaman cover memang tidak memuat tanggal.

## v1.190.1 — Mapel e-learning tidak lagi ganda

Tanpa SQL; perubahan di Apps Script (`ditRencana_`, `DataIndukTunggal.gs`).

- Rombel yang diaktifkan lagi (A2, 23 Des 2026) dibuatkan mapel baru berakhiran `-2`, karena peta mapel melewati rombel yang masih nonaktif. Kini mapel lama dicari dahulu menurut rombel dan nama.
- Mapel yang terlanjur ganda dirapikan saat sinkron: hanya satu yang aktif (materi terbanyak, lalu yang sedang aktif, lalu yang paling lama). Baris lain dinonaktifkan, tidak dihapus.
- Build v1.190.0 gagal karena tes agenda memakai tanggal contoh yang berakhir 25 Des 2026; jam `tool/tes_backend.js` kini dikunci. Isi v1.190.0 ikut terbit di versi ini.

## v1.191.0 — Buku Sumber

SQL: `supabase/rancangan/27_buku_sumber.sql` (satu tabel `buku_sumber`, lima fungsi `bs_*`; tidak ada yang lama berubah). Diterapkan sebelum rilis.

- Judul dan tautan buku acuan per mapel per rombel, paling banyak 10. Diisi dari menu **Buku Sumber** (semua mapel) atau menu titik tiga di halaman mapel. Hak ubah sama dengan Sesi Interaktif (`private.si_hak`).
- Templat Excel (`lib/buku_templat.dart`, satu lembar per jenjang) dapat diunduh dan diunggah; mapel dikenali dari nama rombel dan nama mapel. Baris tanpa tautan dilewati, tidak ada buku yang dihapus.
- Judul buku pertama ditawarkan dari baris "Rujukan:" yang paling sering muncul di materi mapel itu.
- Siswa melihatnya di halaman mapel dan di setiap materi, beserta halaman yang dibahas. Buku bertanda khusus tutor tidak dikirim ke siswa. RPP mencantumkan tautannya.
- Rentang halaman yang diubah Spreadsheet menjadi tanggal ("6-11" menjadi "2026-06-11 00:00", 220 materi) ditampilkan benar lagi: `perbaikiHalaman` di aplikasi, `kurHalaman_` di Apps Script. Isi materi yang tersimpan tidak diubah.

## v1.192.0 — Gambar sendiri di Sesi Interaktif

SQL: `supabase/rancangan/28_gambar_sesi.sql` (tabel `si_gambar`, fungsi `si_staf_gambar` dan `si_gambar_baca`; tidak ada yang lama berubah). Diterapkan sebelum rilis.

- Penyunting sesi punya tombol **Salin prompt gambar** (disusun dari cerita sesi itu, `promptGambarSesi`), **Buka Gemini**, dan **Unggah gambar**. Isi sesi menyimpan `gambar: "u:<id>"`, jadi gambar baru dilihat siswa setelah sesi diterbitkan. Aplikasi versi lama menampilkan sesi tanpa gambar.
- Gambar dikecilkan di perangkat menjadi paling besar 800 x 600, JPEG sekitar 60 KB. Gambar yang sama tidak disimpan dua kali, dan yang tidak lagi dipakai dibuang sesudah dua hari.
- Penjaga ruang: unggahan ditolak bila gambar sudah 150 MB atau basis data 400 MB (paket gratis 500 MB; 124 MB pada 26 Des 2026). Pindah penyimpanan cukup mengubah `ambilGambar` dan `unggah`.

## v1.192.1 — Hasil Gemini yang sedikit rusak tetap terbaca

Tanpa SQL; perubahan di `Kurikulum.gs` dan layar "Susun lewat Gemini langsung".

- Nama kolom yang terpotong (`anyaan`) atau tersisip kutip (`"pert"anyaan"`) dibetulkan (`kurRapiKolom_`, `kurKutipKunci_`). Salinan dengan spasi khusus, `\_`, atau kutip keriting dicoba lagi sesudah dinormalkan (`kurNormalSalinan_`).
- Bila tetap tidak terbaca, pesannya menyebut tulisan di sekitar kerusakan dan tampil di bawah tombol Periksa hasil, bukan di langkah 1.
- Ringkasan menyebut soal yang dibuang per sesi beserta alasannya.

## v1.192.2 — Tab Konten: draf langsung tampil, pilihan semester

Tanpa SQL; perubahan di `IndukSupabase.gs` dan tab Konten.

- Draf dari **Buat Draft**, ujian rakitan, dan AI kini dikirim ke Supabase saat itu juga (`IKS_KM.POLA_TULIS`); dahulu menunggu salinan berkala. Tab Konten yang sudah terbuka ikut memuat ulang (`KontenBerubah`).
- Pemilih Semester 1 / Semester 2. Awalnya semester yang berjalan atau terdekat. Jumlah, saringan jenis, dan "Post semua yang pending" hanya untuk semester yang tampil.

## v1.193.0 — Satu email satu akun, daftar mapel langsung tampil

Tanpa SQL; aturan baru di `apps_script/EmailTunggal.gs`.

- Email yang sudah dipakai siswa, staf, atau pendaftar lain ditolak saat pendaftaran, tambah email, ubah profil, serta simpan Data Induk (warga belajar, tutor) dan Pengguna oleh Admin. Hanya diperiksa bila emailnya baru atau berubah; data lama tidak dihapus.
- Orang yang sama dikenali dari namanya, jadi siswa yang juga staf boleh memakai satu email. Nama pemilik email hanya disebut kepada Admin.
- Calon dari form pemutakhiran tetap didaftarkan, tetapi email yang sudah dipakai dikosongkan dan dicatat di KETERANGAN.
- Daftar Mata Pelajaran menampilkan daftar yang tersimpan di perangkat dahulu, lalu diperbarui dari server di belakang layar. Dahulu menunggu `waStafProfil` (rata-rata sekitar 10 detik, paling lama 46 detik).

## v1.193.1 — Satu email satu akun untuk semua jenis akun

Tanpa SQL; perubahan di `apps_script/EmailTunggal.gs`.

- Berlaku lintas jenis akun: siswa, tutor/staf, dan mitra promotor. Orang yang punya akun siswa sekaligus akun staf kini harus memakai dua email.
- Dua siswa bernama sama tetapi tanggal lahirnya berbeda dianggap dua akun. Dua akun staf dibedakan dari ID-nya.
- Diperiksa juga saat mitra mendaftar, penawaran dijadikan mitra, dan pendaftaran lewat link referral. Email calon yang sejak itu dipakai akun lain dikosongkan saat pendaftarannya disetujui.

## v1.194.0 — Tanda masuk untuk fungsi siswa lama

Tanpa SQL; pemeriksaan di `apps_script/JagaSiswa.gs`.

- Pada 23 fungsi siswa di Apps Script, aplikasi kini menyertakan tanda masuk siswa (`sis`: token sesi dan tanda belajar) dan server memeriksa bahwa tanda itu milik siswa yang disebut.
- `SJG.WAJIB = false`: hanya dicatat, belum ada yang ditolak, karena APK lama belum mengirim tanda. Pantau `ops_harian` sumber `rinci`, kode `sjg:<hasil> v<versi>` (`vweb` = halaman web siswa lama).
- Bila `sjg:kosong` sudah tidak ada pada hari belajar biasa, ubah menjadi `true` lalu rilis. Halaman web siswa lama ikut diarahkan ke aplikasi web. Fungsi ujian yang sudah meminta kode akses tetap hanya dicatat.

## v1.194.1 — Penggolongan izin lihat dan ubah dilengkapi

Tanpa SQL; perubahan di `apps_script/PeranIzin.gs` (`IZN.TULIS_PAKSA`).

- 13 fungsi yang menyimpan data kini tergolong izin **ubah**: buka/tutup pendaftaran, reset data, setujui semua kerangka, putusan pendaftaran mandiri, aturan pajak, isian SK laporan, terbitkan semua media ajar, verifikasi berkas referral, penerbitan Surat Keterangan Sekolah, buka/tutup tagihan, serta penyusunan rencana, bacaan, dan bank soal kurikulum.
- Izin bawaan tiap peran tidak berubah. Peran yang tingkat fiturnya diatur ke **lihat** tetap dapat membuka layarnya. Cetak ulang Surat Keterangan Sekolah memerlukan izin **ubah**, sama dengan Surat Keterangan Diterima, karena tiap cetakan dicatat di riwayat.
- Fungsi baru yang mengubah data tetapi namanya berakhiran seperti fungsi baca (misalnya `...Aktif`, `...Semua`, `...Soal`) ditambahkan ke `IZN.TULIS_PAKSA`. `tool/tes_backend.js` memeriksanya dari nama dan isi fungsi.

## Rancangan 07 (2 Januari 2027): jawaban & nilai diskusi langsung di Supabase (sakelar `jwb`, masih mati)

- Modul `JawabanSupabase.gs`, SQL `35_jawaban_utama.sql` (`jw_baca`, `jw_ubah`, `jw_pindah`, dan `bl_sinkron` yang melewati `bl_jawaban` bila `jwb` utama).
- Bila menyala, `getSheet('Jawaban')` menjadi lembar tiruan. Tulisan hanya membawa kolom yang berubah dan kuncinya ID Materi + Nama Siswa, jadi tidak menimpa kiriman siswa pada saat yang sama. Nilai banyak siswa disimpan dalam satu transaksi.
- Teks jawaban di lembar ringkas dipotong 200 huruf. Yang perlu teks utuh memakai `jwSheet_(idMapel, nama)`; arsip, tahun ajaran baru, dan reset memakai `in2LembarUntuk_`.
- Nilai ujian yang harus ditahan dimasukkan ke `bl_tahan` dalam transaksi yang sama.
- Ganti nama/rombel: jawaban yang materinya sudah dijawab identitas tujuan dibiarkan pada nama lama.
- Tab Jawaban menjadi cadangan harian. Yang diketik langsung di tab itu TIDAK dipakai dan akan tertimpa.
- Syarat menyalakan: SQL 35 terpasang, `jwb_sama` tercatat di `ops_harian` sesudah sinkron penuh, di luar jam belajar. Nyalakan: `update private.konfig set nilai = nilai || ',jwb' where kunci = 'induk2_sumber_tabel'`.
- Mengembalikan ke Spreadsheet: jalankan `jwSalinSekarang` dari editor dulu selagi sakelar menyala, baru hapus `jwb` dari daftar.
- Nilai diskusi rapor ikut dari Supabase lewat sakelar ini. Selisih `nld_beda` 1 Januari (2 kunci) tampak berasal dari baris ganda di tab Jawaban; `jwBanding_` memastikannya.

## Server 1 Januari 2027: absensi & nilai diskusi langsung terkirim

- Dulu: tulisan staf ke tab Absensi/Jawaban menunggu pemicu 10 menit, lalu sinkron lengkap (rata-rata 2 menit). Penyelesaian Admin yang hanya berisi absensi dan pemindahan riwayat bahkan tidak menandai apa pun.
- Sekarang: `bljKotor_` -> `salSesudah_` -> tugas `belajar` di `bl_antrean` -> `bljSinkronCepat_`, yang hanya mengirim pasang siswa-mapel yang berubah. Pembayaran dan dispensasi ikut memicunya.
- Label rombel ikut dihitung dalam sidik pasang, jadi riwayat yang dipindah rombel langsung terkirim.
- Sinkron lengkap tetap ada sebagai cadangan. Sesudah sinkron penuh malam hari, `abBanding_` mencatat `abo_sama`/`abo_beda` di `ops_harian`; bila sama, sakelar `abo` (Absensi langsung di Supabase, rancangan 05c) bisa dinyalakan.
- Batas: perubahan yang diketik langsung di Spreadsheet tetap menunggu pemicu (paling lama 10 menit), karena pemicu sederhana tidak boleh memanggil Supabase.

## v1.213.0: NIK dan alamat tutor wajib diisi (SQL 37)

- Kolom baru `tutor.alamat` (tab TUTOR: ALAMAT, ditambahkan sendiri oleh `in2Salin_`). Server `DataDiriTutor.gs`, layar `lib/pengguna/data_diri.dart` (Profil > NIK dan alamat).
- `waStafProfil.dataDiriWajib`: aplikasi tutor hanya menampilkan isian itu sampai lengkap. Server tidak memblokir fungsi lain, jadi aplikasi lama tetap jalan tetapi tidak dipaksa.
- Formulir kontrak terisi dari sini; NIK dan alamat saat menyetujui kontrak ditulis balik. Kontrak yang sudah disetujui tidak berubah.
- Kelola Pengguna menandai tutor aktif yang belum mengisi.

## v1.212.0: Kelola Pengguna menyebut semester ampuan

- Keterangan "Mengampu ..." berasal dari tab Enrollment Tutor, yaitu semester yang sedang berjalan. Kini disebut semesternya, dan rencana semester berikutnya ditulis di baris kedua (`rpgAmpuPengguna_`).
- Perbaikan: sejak v1.158.3 `status` dan `jumlahMapel` tidak terkirim oleh `waAdminDaftar` karena ikut menjadi komentar. Akibatnya semua akun tampak Nonaktif, dan menyimpan dari dialog Ubah bisa menonaktifkan akun.

## v1.211.0: jawaban dan absensi dibaca per bagian (SQL 36)

- Peran `anon` dibatasi 3 detik per permintaan, sedangkan membaca seluruh `bl_jawaban` utuh butuh sampai 8 detik. Karena itu `jwBanding_` selalu gagal tanpa jejak, dan sakelar `jwb` belum aman.
- SQL `36_baca_per_bagian.sql`: `jw_baca_bagian` dan `ab_baca_bagian` (hanya baca). `bljRpcBagian_` mengambil 3 bagian sekaligus; bagian yang gagal diulang, dan bila tetap gagal seluruh pembacaan dibatalkan.
- Pembanding yang gagal kini tercatat di Log Galat. Baris ganda di Spreadsheet tidak lagi dihitung sebagai perbedaan (`abBanding_`, `nilDiskusiBanding_`).
- Sakelar `abo` dan `jwb` tetap mati sampai pembandingnya menulis `abo_sama` dan `jwb_sama`.

## v1.210.0: salinan disegarkan begitu kode server baru terpasang

- Alur "Unggah Apps Script" menulis waktu pemasangan ke `KodeDipasang.gs` (`KODE_DIPASANG`), lalu memanggil `ping`. `salRilisBaru_` (SalinanSegar.gs) menandai semua salinan basi dan langsung menghitungnya ulang: data induk, nilai, menu, beranda, materi.
- Sekali per pemasangan (properti `SAL_RILIS`, hanya maju). Bila `ping` gagal, `bljPemicu` berikutnya yang mengerjakan.
- Sebelumnya perubahan bentuk layar (kolom dikunci / disembunyikan) menunggu giliran berkala 30-40 menit.

## v1.209.0: tahun pelajaran & semester berganti sendiri, honor per hadir dilepas

- **Tahun Pelajaran dan Semester** di Pengaturan Lembaga hanya bisa dilihat (`ro`), dengan keterangan kapan berganti (`taKetGanti_`). Keduanya hanya berubah lewat `taSelaraskanSemester_` (pemicu harian). Bila perlu dikoreksi: langsung di tab PENGATURAN.
- **Genap ke Ganjil tahun berikutnya otomatis** (`taGanti_`): pada Sesi 1 Semester 1 kalender tahun baru, setelah Tahun ajaran baru dijalankan. Hanya maju satu semester; kalender dengan tanggal tahun lama diabaikan. Tahun dan semester ditulis sekaligus.
- **HONOR PER HADIR** tidak lagi tampil dan tidak dibaca; kolomnya tetap ada di spreadsheet dan Supabase. Cara honor "per kehadiran" wajib mengisi tarifnya di aturan honor.

## v1.208.0: satu pintu pemetaan, papan seret dan lepas

- **Semua pengaturan jadwal di Pengampu.** Hari, jam, minggu, dan ruang kelas tatap muka diatur lewat "Hari & jam" (`lib/jadwal/jam_tutor.dart`); tutor, mapel, unit selalu dari daftar Pengampu dan diperiksa server (`JadwalJam.gs`, `waStafPemetaanJamSimpan`). Perubahan berlaku mulai satu tanggal: jadwal lama ditutup, yang baru ditulis sebagai baris sendiri.
- **Jadwal mingguan** tinggal untuk melihat dan mencetak. Tutor pengganti, meniadakan pertemuan, dan pertemuan tambahan satu tanggal ada di tab Per tanggal (`waStafPemetaanPenggantiSimpan`). Templat Excel jadwal pindah ke menu Excel di Pengampu. Fungsi lama (`waStafPemetaanSimpan`, `...Batal`) tetap ada untuk aplikasi versi lama.
- **Papan seret dan lepas:** tutor ke kelas / mapel / rombel (`papan_pengampu.dart`), dan kartu kelas ke hari x sesi (di "Hari & jam"). Semua perubahan papan tutor disimpan sekali, bisa diurungkan sebelum disimpan.

## v1.207.1: jadwal semester berikutnya bisa dicetak sebelum berlaku

- Setelah pengampu semester berikutnya ditetapkan, Cetak Jadwal (mingguan) menawarkan dua semester; bawaannya semester berikutnya. Cetak bulanan dan tab Per tanggal memakai tutor baru sejak hari ganti semester. Jadwal mingguan menulis nama tutor berikutnya di tiap jadwal.
- `jadDenganRencana_` (`AmpuanTatap.gs`) hanya memecah jadwal untuk ditampilkan; tab PEMETAAN tetap baru berubah saat semester berganti.

## v1.207.0: ganti tutor sekali simpan

- Jadwal > Pengampu > **Ganti tutor** (juga di halaman tiap tutor): pilih tutor lama, pengganti, dan waktunya. Ringkasan tampil dulu, lalu satu tombol memindahkan kelas online, tatap muka + jadwal mingguan, wali kelas, dan pengawas ujian yang belum dimulai. Tidak perlu pengajuan pengunduran diri; akun tutor lama tetap aktif.
- Waktu: semester yang disiapkan (bawaan) atau hari ini. "Hari ini" ikut mengganti semester yang sudah disiapkan. Absensi, nilai, honor, dan kontrak yang sudah tercatat tidak diubah; jadwal yang bentrok dilaporkan sebelum disimpan.
- **Wali kelas per semester** (`GantiTutor.gs`): tab RENCANA PENGAMPU, JENIS `Wali` = wali yang dijadwalkan (kolom MAPEL = wali yang digantikan; batal bila wali sudah diganti manual), `WaliLama` = wali semester yang sudah lewat, disimpan saat semester berganti dan dipakai rapor semester itu.

## v1.206.1: tanggal mulai semester berikutnya tertulis

- Menutup semester tidak mengganti semester; pergantian mengikuti Sesi 1 Semester 2 di kalender akademik (`taSelaraskanSemester_`). Layar Pengampu dan Kesiapan Semester kini menulis tanggalnya dan semester yang masih berjalan.
- Server: `taGantiPada_`; `rpgData_` mengirim `mulai`.

## v1.206.0: satu daftar pengampu (tutor, mapel, unit, bentuk)

Sebelumnya tugas tutor diatur di empat tempat yang tidak saling terhubung: tab Pengampu, Unit per tutor, Pengampu Semester Berikutnya, dan jadwal mingguan.

- **Satu layar** Jadwal > Pengampu: pilih tutor, pilih bentuk (Online / Tatap muka / Keduanya), lalu ketuk rombel per mapel di tiap unit. Layar Unit per tutor dan Pengampu Semester Berikutnya dihapus; templat Excel pindah ke menu titik tiga.
- **Semester tertulis jelas.** Setelah semester ditutup yang dibuka adalah semester berikutnya; semester berjalan lewat pilihan di atas. Pengampu yang sudah ditetapkan tetap bisa diubah langsung, tanpa "Ubah lagi".
- **Tatap muka ikut daftar ini** (`AmpuanTatap.gs`): disimpan di tab RENCANA PENGAMPU, JENIS `Tatap` (`-` = tidak ada). Kelas yang belum pernah diatur memakai tutor di jadwal mingguan.
- **Jadwal mingguan hanya hari, jam, ruang.** Tutor, mapel, dan unit di form diambil dari daftar. Mengganti tutor tatap muka semester berjalan menutup jadwal lama kemarin dan melanjutkannya atas nama tutor baru mulai hari ini; riwayat absensi & honor tetap. Yang bentrok tidak dipindah dan disebutkan. Untuk semester berikutnya jadwal berpindah saat semester berganti.
- Kontrak semester yang disiapkan menghitung tatap muka menurut daftar baru, bukan tutor jadwal lama.
- Fungsi server lama (`waStafPengampu*`, `waStafRencanaPengampuBukaLagi`) tetap ada untuk aplikasi versi lama.

## v1.205.2: Tutup Semester menjelaskan tombol yang terkunci

- Gejala (1 Jan 2027): semua pemeriksaan tuntas, tertulis "Semua sudah siap", tetapi tombol Tutup Semester mati.
- Sebab: nilai UTS baru disimpan, salinan nilai belum selesai dihitung ulang (`basi`, sampai 5 menit), dan halaman tidak memeriksa lagi sendiri.
- Sekarang alasannya ditulis di kartu, ringkasan dibaca lagi tiap 20 detik, dan tombol terbuka sendiri. Pemeriksaan server saat menutup tidak berubah.

## v1.205.1: tanda "Rombel siswa tidak cocok" menurut data

- `tsRombelBeda_` membandingkan jumlah absensi dan nilai diskusi di mapel rombel sekarang dengan mapel rombel lain. Tertandai hanya bila di rombel lain lebih banyak. Dulu memakai absensi terakhir, sehingga siswa pindahan yang datanya sudah dilengkapi tertandai terus.
- Layar menampilkan kedua jumlah itu (`sini`, `sana`).
- SQL 34: `bl_sinkron` ikut memperbarui `id_rombel` dan `nama` di `bl_absensi`. Dulu hanya baris baru yang membawa label rombel, jadi riwayat yang dipindahkan di Sheet tetap berlabel lama di Supabase.

## Server 31 Desember 2026: prompt Sesi Interaktif mengikuti mapel

- `SI_MAPEL` di `apps_script/SesiInteraktif.gs`: bahan cerita, bahan latihan, dan contoh per mapel. Dulu satu aturan untuk semua mapel (rumah, pasar, sawah, bengkel) dengan contoh takaran, sehingga hasilnya berulang: warung/bengkel dan menghitung catatan.
- Gagasan pokok harus terjadi di dalam cerita (UJI CERITA), bukan perumpamaan. Materi yang menyebut jumlah tertentu harus lengkap kartunya (sampai 8).
- Kunci baru `tebak.benar` hanya dipakai untuk memeriksa: bila tidak ada di pilihan, muncul di "Perlu diperiksa". Tidak disimpan.
- Sesi yang sudah ada tidak berubah.

## v1.205.0: honor menurut kontrak, kuitansi tunai, dan pemberitahuan jadwal (kontrak tutor tahap 4)

Server `apps_script/HonorKontrak.gs`, tab baru `RINCIAN HONOR` (JENIS HONOR / JADWAL). Tanpa perubahan SQL: salinan honor di Supabase menyimpan JSON jadi, rincian baru ikut terbawa.

- **Berlaku** untuk bulan mulai Januari 2027 (Genap 2026/2027) pada mode honor bulanan. Desember 2026 dan sebelumnya tetap `honBulanan_`.
- **Hitungan**: nilai per kewajiban = honor / (sesi + TTM bulan itu; minggu UAS + 2 tugas), dibulatkan ke ribuan. TTM alpa = 1 nilai; sesi = nilai x kelas yang belum selesai / kelas; sesi percobaan tidak dipotong. Honor diambil dari kontrak yang disetujui tutor.
- **Susulan**: sesi yang masih dinilai saat honor disetujui dianggap terlaksana; bila kemudian gagal dipotong di bulan terbuka berikutnya, sekali. Koreksinya tetap bisa diajukan sampai saat itu. Bulan terakhir semester (Juni/Desember) baru bisa disetujui setelah batas penilaiannya lewat.
- **Persetujuan** ditolak bila bulannya belum berakhir, ada absensi manual/koreksi menunggu KS, atau tugas UAS belum diperiksa KS (`waStafKewajibanTugasPutus`). Honor kontrak tidak lagi berstatus Ditahan.
- **Rincian tersimpan** tiap dihitung, disetujui, dan tiap pagi (`hokBekukan_`), dipakai setelah semester berganti atau tutor berhenti.
- **Pembayaran**: tunai wajib tanda tangan tutor (berkas `TTD_` di folder bukti), transfer wajib bukti. Aplikasi lama tidak punya kotak tanda tangan honor, jadi pembayaran tunai perlu versi ini. Kuitansi: `waStafHonorKuitansi`.
- **Perubahan jadwal**: `hokJadwalKabar_` membandingkan rencana sesi & TTM dengan yang terakhir diketahui tutor (awalnya lampiran kontrak) setelah agenda/kalender berubah dan tiap pukul 06.00. Pemberitahuan `jadwal_tutor`.

## v1.204.0: absensi TTM tutor, Mulai sesi, dan status kewajiban (kontrak tutor tahap 3)

Server `apps_script/KewajibanTutor.gs`, tab `KEWAJIBAN TUTOR` (JENIS SESI / TTM / KOREKSI). Tanpa perubahan SQL. Aturannya mengikuti Lampiran 2 bagian D kontrak kerja.

- **TTM**: Kepala Sekolah memindai QR tutor sekali (`waStafAbsenTutorTtmCatat`), berlaku untuk semua kelasnya hari itu. Front Office tetap wajib kode darurat. Admin tidak memindai: absensi manual bertanda tangan (`waStafAbsenTutorManualSimpan`, sampai 7 hari ke belakang) berlaku setelah disetujui KS. Tidak terjadwal hari itu = pengganti TTM bulan yang sama. `SESI BELAJAR` tetap diisi per kelas, jadi laporan kehadiran dan honor cara lama tidak berubah.
- **Hari mengawas ujian**: pindai ditolak seperti sebelumnya; absen pengawas dihitung sebagai TTM.
- **Sesi**: `waStafKewajibanMulaiSimpan` sekali per tutor per sesi, hanya dalam minggu sesi; pesannya menjadi notifikasi `sesi_dibuka` untuk siswa di unitnya. Penilaian dihitung per kelas dari tab Jawaban, log Penilaian Diskusi (penilaian pertama tutor tetap diakui walau ditimpa akun lain), dan Pengajuan Ujian. Nilai dari akun Admin atau penilaian otomatis tidak dihitung.
- **Kelas selesai** = semua jawaban dan pengajuannya diproses tutor tepat waktu; tanpa jawaban = sesinya dibuka.
- **Koreksi** diajukan tutor, diputuskan KS, tertutup setelah rekap honor bulan itu Disetujui/Dibayar.
- Berlaku mulai Genap 2026/2027 (`KWJ.MULAI`); Sesi 1 dan 2 ditandai percobaan. Pengingat harian `kwjIngat_`.

## v1.203.0 — Kontrak kerja tutor per semester

Tanpa SQL. Server `KontrakTutor.gs` (alur), `KontrakNaskah.gs` (naskah kontrak, SK, surat tugas), tab KONTRAK TUTOR; layar `lib/pengguna/kontrak_tutor.dart`.

- Alur: pengampu ditetapkan, Kepala Sekolah menandatangani sekaligus, Admin mengirim per tutor atau semua, tutor membaca lalu menyetujui (NIK, alamat, tanda tangan, paraf). SK Pengangkatan dan Surat Tugas terbit saat itu.
- Nomor dari Agenda Surat (`ref` = `ktr|`, `ktrsk|`, `ktrst|` + ID kontrak), jadi pengulangan tidak menghabiskan nomor. Isi kontrak dibekukan di kolom ISI, termasuk nama Kepala Sekolah.
- Selama menunggu persetujuan, tutor hanya dilayani `KTR.BOLEH` (`ktrJaga_` di `stafDariToken_`) dan aplikasinya hanya membuka layar kontrak. Keberatan membuka kunci sampai dijawab. Pembacaan langsung ke Supabase tidak ikut dikunci di server.
- Pengingat harian lewat `pemicuNotifHarian`, berhenti setelah semester berakhir.
- Kontrak pengganti hanya perlu bila honor, mapel, rombel, unit, nama, atau masa kerja berubah, atau TTM bertambah (`ktrBeda_`). Libur baru tidak mengubah kontrak.
- TTM dihitung pada tanggal di dalam minggu sesi, selain minggu UAS. Perhitungan honor yang sebenarnya masih memakai cara lama sampai tahap honor selesai.
- Mengubah kata-kata naskah: naikkan `KTR.VERSI` dan pertahankan naskah versi lama untuk kontrak yang sudah disetujui.

## v1.202.0 — Pengampu semester berikutnya & pengunduran diri tutor

SQL `33_tanda_staf_nonaktif.sql` (tanpa mengubah data; boleh diterapkan sebelum atau sesudah aplikasi).

- **Rencana pengampu** (`RencanaPengampu.gs`, tab RENCANA PENGAMPU): terbuka setelah Admin menutup semester, mulai kosong, ampuan semester sebelumnya jadi acuan.
  Setelah ditetapkan, pengampu lama tetap bertugas sampai semester berganti, lalu diterapkan pemicu `pemicuRencanaPengampu`. Kelas yang tidak dipetakan kehilangan Tutor Online-nya.
  Jadwal tatap muka tidak disentuh. Pengampu lama tersimpan sebagai "Riwayat" untuk leger semester lama.
- **Pengunduran diri** (`Pengunduran.gs`, tab PENGUNDURAN DIRI): tutor mengajukan dari Profil dengan alasan dan tanda tangan, hanya bila diskusi, pengajuan ujian, dan nilai unit
  sudah tuntas. Kepala Sekolah memutuskan. Disetujui: akun dan TUTOR nonaktif, kelas online dilepas; jadwal tatap muka dan wali kelas dilaporkan untuk diganti.
- Mantan tutor masih bisa masuk tetapi hanya dilayani `PDR.BOLEH` (biodata). Sinkron Data Induk tidak mengaktifkannya lagi; untuk membatalkan, aktifkan di Kelola Pengguna dan Data Induk.

## v1.201.0 — Tutor menangani siswa menurut label unit

SQL `32_tutor_per_unit.sql` (tanpa mengubah data; boleh diterapkan sebelum atau sesudah aplikasi).

- Dasarnya tetap PENUGASAN ONLINE (rombel × mapel × unit). Layar baru **Jadwal > Pengampu > Unit per tutor** mengatur satu atau beberapa unit per tutor sekaligus
  untuk semua kelasnya (`UnitTutor.gs`, `utuRencana_`): pratinjau dulu, unit milik tutor lain dibiarkan kecuali "Ambil alih", unit yang dilepas dapat diberi tutor pengganti.
- Siswa Reguler dan Flexi berlabel unit itu sama-sama ikut; siswa tanpa label = unit utama.
- Semua layar tutor yang memuat siswa kini disaring (`utuSaring_`, `utuLintas_`, `utuRombel_`; di Supabase `private.staf_lihat_siswa` dari `bl_izin.saring`): daftar siswa,
  Siswa per Rombel, nilai, tanggapan & belum dinilai, notifikasi, kode akses, ujian terkunci, buka sesi, sudah/belum membaca, absensi sesi, laporan kehadiran. Admin & pimpinan tidak disaring.
- Tutor yang hanya tatap muka disaring menurut unit di jadwalnya.
- Tunggakan honor hanya menghitung diskusi siswa unit tutor itu; sebelumnya diskusi unit lain ikut menahan honor.

## v1.200.2 — Nilai ikut saat rombel siswa dibetulkan

- Tanpa SQL. Nilai tersimpan per rombel, jadi siswa yang dibetulkan dari A4 ke A5 dulu tidak punya nilai di leger A5 dan tidak ikut Kirim nilai ke Dapodik.
- Impor Dapodik dan Data Induk (satuan, massal, antrean Supabase) kini memindahkan nilai semester berjalan ke rombel baru (`NilaiPindahRombel.gs`).
- Hanya sepaket, hanya mapel yang ada di rombel baru, dan nilai yang sudah ada di sana tidak ditimpa. Kenaikan kelas tidak ikut: lebih dari 5 siswa
  sekaligus, atau Juni ke atas pada semester Genap.

## v1.200.1 — Tutor: semua templat nilai terbuka, penyusunan materi tertutup di semua jalur

- **Templat nilai.** Tutor pengampu dapat mengunduh dan mengunggah semua templat nilai: diskusi (per mapel, per siswa, per rombel) dan ujian
  (per mapel, per siswa, leger). Sebelumnya unduh, pratinjau, dan terapkan templat diskusi PER MAPEL ditolak karena tidak tercantum di `PGO_NILAI_`.
- **Media ajar & Sesi Interaktif.** Tutor pengampu dapat membuat, mengunggah, dan menerbitkan mindmap, infografis, poster, LKPD, serta draf Sesi
  Interaktif dengan AI (`PGO_KARYA_`), juga chat kelas dan usulan perubahan jadwal ujian. Sejak v1.73.0 semuanya ikut tertolak tanpa sengaja.
- **Penyusunan.** `wajibSusun_` menolak peran Tutor di setiap fungsi yang menyusun materi, soal, kurikulum, dan
  jadwal ujian. Dulu penolakan hanya mengandalkan nama fungsi dari `doPost`, sehingga terlewati di halaman web staf lama (`?halaman=staf`).
  Izin RPP (`rppAkses_`) juga memakai tingkat dari Peran & Izin. Fungsi penyusun baru wajib memakai `wajibSusun_` (dijaga uji backend).

## v1.200.0 — Semua salinan mengikuti perubahan seketika

SQL `31_salinan_realtime.sql` (diterapkan lebih dulu). Aturan umum sekarang: **penanda basi dipasang dari tempat menulis**, bukan dari daftar nama fungsi.

- Gejala: siswa yang didaftarkan dari form pemutakhiran tidak tampil di Data Induk sampai ±30 menit. Penanda lama memakai daftar nama fungsi, dan ±80 fungsi simpan (termasuk bayar tagihan, bayar honor, buka sesi, dispensasi) tidak membuang cache apa pun.
- `wbuKirimOp_` / `in2KirimOp_` / `brsKotor_` mencatat tabel, ID, dan siswa yang disentuh. `salSesudah_` (`SalinanSegar.gs`, akhir `doPost` dan akhir putaran antrean) menandai semua salinan terkait sekali per permintaan lewat `salinan_tandai`. Tabel yang ditulis terus-menerus oleh siswa saat ujian tidak menandai salinan umum.
- Salinan yang basi:
  - Data Induk, nilai, sesi/profil/login siswa, lingkup "belum dinilai": langsung dibaca dari Apps Script.
  - Beranda siswa/staf dan dasbor (hitungannya 3–14 detik): salinan lama tampil dulu dengan `basi: true`, lalu aplikasi mengambil yang terbaru; hasilnya sekaligus menggantikan salinan.
- Salinan tanpa jalur cadangan (login, daftar siswa/mapel/materi, izin menilai, sesi yang dibuka, konteks absensi) disegarkan tugas `segar` di `bl_antrean`: menyisipkan baris membangunkan `waSbAntrean` dalam hitungan detik. Pemicu 10 menit tetap menjadi cadangan.
- Sasaran penandaan beranda dicari dari ID yang disentuh (siswa, rombel, mapel, materi), supaya satu simpanan tidak membuat beranda semua siswa dihitung ulang.

## v1.199.0 — Kesiapan Semester langsung mengikuti Enroll Mapel

SQL `30_kesiapan_realtime.sql`; SQL dan aplikasi boleh diterapkan dalam urutan apa pun.

- Gejala: mapel yang baru dinonaktifkan masih tampil di Kesiapan Semester, karena layar itu membaca salinan nilai (dihitung tiap ±25 menit) dan `bl_mapel` (sinkron belajar, tiap 10 menit bila ada tanda kotor).
- `nl_staf_semester` melewati rekap yang mapelnya sudah nonaktif di `enroll_mapel`. `ditSelaraskan_` mengirim status mapel e-learning lewat `bl_mapel_status`.
- Menyimpan Enroll Mapel atau Rombel menandai salinan nilai basi. Mapel yang baru diaktifkan muncul setelah dihitung ulang (pemicu 10 menit); selama itu layar menulis "perubahan terakhir sedang dihitung" dan Tutup Semester terkunci.

## v1.198.2 — Alat Dapodik tanpa jendela hitam

Alat `tool/dapodik` perlu diunduh dan dipasang ulang sekali; tautan di Windows ikut berubah.

- Tombol web, `Pasang-Alat-Dapodik.wsf`, dan `Tarik-Dapodik.wsf` menjalankan PowerShell lewat `conhost.exe --headless`, jadi yang tampil hanya dialog alat. Berkas `.cmd` diganti `.wsf` karena `.cmd` selalu membuka jendela Terminal sesaat.
- Pemasang mengabarkan hasilnya di dialog dan tidak lagi menarik data; token dan kunci diminta hanya bila belum ada.

## v1.198.1 — "Tidak dikirim ke Dapodik" per rombel

- Pilihan ini sekarang hanya berlaku untuk rombel yang dibuka (`DAPODIK_PASANGAN`: `"#<id rombel>|BING": "-"`, fungsi `waAdminDapodikMapelLewati`). Contoh: Bahasa Inggris belum ada di A2, tetapi sudah ada di A4 sampai A6.
- Pilihan lama yang tersimpan per program diabaikan dan perlu ditandai ulang di rombelnya. Pasangan mapel dan mapel setara tetap per program.

## v1.198.0 — Alat Dapodik tampil sebagai jendela

Alat `tool/dapodik` perlu diunduh dan dipasang ulang sekali; tautan di Windows ikut berubah.

- Tombol web membuka jendela Windows (WPF, `-Jendela`), bukan layar PowerShell: tabel per mapel, tombol Kirim/Batal, kemajuan, dan hasil. Token dan kunci pertama kali juga diminta di jendela itu.
- Aturan menulis tidak berubah: Dapodik baru ditulis setelah tombol Kirim ditekan. Tombol bawaan adalah Batal, dan jendela tidak bisa ditutup di tengah pengiriman.
- `Tarik-Dapodik.cmd` dan `-Otomatis` tetap memakai teks.

## v1.197.1 — Semua nilai akhir ikut terkirim ke Dapodik

- Nilai yang masih sementara (komponen belum lengkap) sekarang ikut dikirim, keputusan 28 Des 2026. Jumlahnya ditampilkan sebelum pengiriman. Bila nilainya berubah nanti, kirim ulang mapel itu untuk menggantinya.
- Siswa yang UTS/UAS-nya hanya dari ujian online dianggap "masih sementara" sehingga nilainya tertinggal. Penyebabnya periode dari Dapodik hanya berisi tahun dan semester; sekarang dipakai periode utuh dari `nilPeriode_`.
- Percobaan pertama di Dapodik asli (C11 Bahasa Indonesia, 28 Des 2026): 10 nilai tersimpan, Pengetahuan = Keterampilan, sama dengan leger. Dua siswa tertinggal karena galat di atas; kirim ulang mapel itu, nilai yang sudah sama tidak ditulis lagi.
- `tarik_dapodik.ps1 -Cek` menampilkan isi nilai per mata evaluasi (jumlah saja, tanpa nama siswa). Alat tidak wajib dipasang ulang.

## v1.197.0 — Mapel setara untuk Dapodik

- Mapel yang hanya ada di Dapodik (misalnya Keterampilan Komputer Aplikasi) bisa mengambil nilai mapel TH.E-Course yang setara (Informatika), walau mapel itu sudah punya pasangan sendiri.
  Dipilih admin di Mapel vs Dapodik, sekali per program (`DAPODIK_PASANGAN`: `"PKT-C|+<kode Dapodik>": "<kode mapel>"`). Pasangan langsung selalu didahulukan.
- Di paket nilai, kodenya gabungan `INF+<kode Dapodik>`, jadi bisa dikirim terpisah dari mapel sumbernya. Alat di komputer Dapodik tidak berubah.

## v1.196.1 — Daftar mata evaluasi kosong di Dapodik

Hanya alat `tool/dapodik`; perlu diunduh dan dipasang ulang.

- `getMatevNilai` di Dapodik 2027 menjawab HTTP 400 `Template tidak ditemukan` bila hasilnya 0 baris. Alat menganggapnya penolakan dan berhenti sebelum menulis. Sekarang dibaca sebagai kosong; penolakan lain tetap menghentikan alat dan alasannya ditampilkan.
- Nilai yang diisi lewat aplikasi Dapodik memakai `rapor_ke` 0 dan `a_beku` 0; alat mengikutinya.
- `Tarik-Dapodik.cmd -Cek` memeriksa layanan nilai tanpa menulis dan tanpa menampilkan nama siswa.

## v1.196.0 — Kirim nilai ke Dapodik

Tanpa SQL; server `apps_script/DapodikNilai.gs`, layar `lib/induk/nilai_dapodik.dart`, alat `tool/dapodik`. Alat di komputer Dapodik harus diunduh dan dipasang ulang sekali.

- Alur: Mapel vs Dapodik > rombel > **Kirim nilai** > pilih mapel > alat terbuka, membaca Dapodik, menampilkan jumlah baru/diganti/sama/dilewati > operator mengetik `KIRIM`.
- Nilai akhir diisikan sama ke Pengetahuan (`nilai_kognitif_angka`) dan Keterampilan (`nilai_psim_angka`), keputusan 28 Des 2026. Nilai yang komponennya belum lengkap tidak ikut (berubah di v1.197.1: ikut dikirim).
- Ditulis lewat Web Service resmi `postMatevRapor` (mata evaluasi, bila belum ada; KKM dari aturan nilai) dan `postNilai?table=rapor`, satu nilai per panggilan, bentuk datanya mengikuti e-Rapor.
  Tidak ada dokumentasi resminya; penyimpanan Keterampilan lewat layanan ini belum pernah dipastikan. Karena itu tiap mapel dibaca ulang (`getNilai`), dan pengiriman berhenti bila ada yang tidak tersimpan.
- Mengulang aman: baris nilai yang sudah ada dipakai lagi, yang sama tidak ditulis, yang dibekukan (`a_beku`) tidak diganti.
- Paket disimpan di cache server 30 menit dan dihapus begitu diambil. Laporan balik hanya berisi jumlah (Script Property `DAPODIK_NILAI`).

## v1.195.2 — Mapel pilihan Dapodik

- Kiriman pertama: 17 rombel = 9 rombel biasa + 8 rombel "Matapelajaran Pilihan" (C11/C12 × EKO, GEO, SOS, TIK). Rombel pilihan digabung ke rombel induknya
  (bagian nama sebelum `-`); nama rombelnya disimpan di `dapodik.rombel` karena nilai mapel itu kelak masuk ke rombel tersebut.

## v1.195.1 — Pembacaan Supabase yang melewati batas waktu

- Gejala: `in2Muat_: induk2_semua gagal (HTTP 500)`, `canceling statement due to statement timeout` (batas 3 detik peran anon), terutama saat sepi.
- Sebab 1: `induk2_semua` menyalin ulang seluruh hasil (3 MB) di setiap tabel. `29_induk2_cepat.sql` menggabung sekali di akhir: 580-926 ms menjadi 85-91 ms.
- Sebab 2: setelah lama sepi, sentuhan pertama ke halaman data 3-30x lebih lambat walau tercatat `shared hit` (diduga memori server dipindah ke swap).
  `bljRpcBaca_` mengulang sekali RPC yang hanya membaca (`induk2_semua`, `nl_diskusi`) bila HTTP 5xx.
- SQL 29 dan aplikasi boleh diterapkan dalam urutan apa pun.

## v1.195.0 — Mapel vs Dapodik

Tanpa SQL; server `apps_script/DapodikMapel.gs`, layar `lib/induk/mapel_dapodik.dart`, alat `tool/dapodik`. Alat di komputer Dapodik harus diunduh dan dipasang ulang sekali.

- Alat Tarik-Dapodik ikut mengambil mapel per rombel (`getRombonganBelajar`, isian `pembelajaran`) dan menyertakannya di kiriman yang sama. Alat lama tetap diterima; daftar mapel dari kiriman sebelumnya dipertahankan.
- Rombel dicocokkan dari nama, mapel dari kode referensi Dapodik atau nama. Sisanya dipilih admin sekali per program (Script Property `DAPODIK_PASANGAN`, `-` = tidak dikirim; sejak v1.198.1 per rombel).
- **Periksa siswa & nilai** menampilkan siswa yang tidak cocok dan nilai akhir yang kosong pada semester Dapodik yang ditarik.
- **Acuan mapel** disusun dari semua rombel yang ditarik ditambah daftar tetap di `DPM.NAMA`. **Nama berbeda** menyamakan NAMA MAPEL Data Induk dengan nama resmi setelah pratinjau; kode mapel tetap.
  Data Induk dan e-learning dihubungkan lewat nama (`absNormNama_`, `kunciMapel_`), jadi nama yang kuncinya berubah ditolak dan cukup dipasangkan.
- Tidak mengubah Dapodik atau nilai. Pengiriman nilai ke Dapodik belum ada: layanan tulis Web Service dan aturan pembagian nilai Pengetahuan/Keterampilan belum dipastikan.
