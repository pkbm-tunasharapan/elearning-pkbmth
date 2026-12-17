# 12 — Audit Kinerja Google Apps Script

Tanggal audit: 17 Desember 2026.
Kode yang diperiksa: `main` sesudah PR #61 (v1.157.0, di-deploy 17 Des 2026 ±10.30 UTC). Angka kinerja Apps Script diambil sebelum deploy itu.
Sifat: hanya membaca. Tidak ada kode, data produksi, pemicu, atau deployment yang diubah.

## 1. Sumber bukti

| Bukti | Lokasi | Cakupan |
|---|---|---|
| Lama proses tiap fungsi API | Tab **KINERJA SERVER**, diisi `perfSetelah_` di `Performa.gs` | 17 Nov – 17 Des 2026, per hari |
| Lama fungsi ujian per jam | Tab **KINERJA UJIAN**, diisi `kuCatat_` | 12 Nov – 17 Des 2026 |
| Galat aplikasi dan server | Tab **Log Galat** | sampel 8–17 Des 2026 (±290 baris) |
| Statistik kueri Postgres | `pg_stat_statements` Supabase | 30,4 hari sejak 17 Nov 2026 |
| Antrean tulis Supabase → Spreadsheet | `public.bl_antrean`, `public.keu_antrean` | 10–17 Des 2026 |
| Ukuran Spreadsheet | metadata Sheets API | saat audit |
| Kode | `apps_script/*.gs` (140 berkas, 47.408 baris), `lib/**/*.dart` (164 berkas) | saat audit |

### Batas bukti (penting saat membaca angka)

- **Hanya waktu di dalam `doPost`.**
  - `KINERJA SERVER` mengukur dari awal sampai akhir `doPost`.
  - Yang **tidak** termasuk: waktu antre Google, inisialisasi proyek (*cold start*), pengalihan `script.googleusercontent.com`, dan jaringan HP.
  - Waktu yang dirasakan pengguna selalu lebih lama dari angka ini.
- **Sampel.** Panggilan cepat (< 1,5 detik) dicatat 1 dari 4 lalu dikalikan 4, jadi jumlah panggilannya perkiraan. Panggilan lambat (≥ 1,5 detik) selalu dicatat.
- **Penghitung bisa hilang sedikit.** Penghitung disimpan di CacheService tanpa kunci (baca-ubah-tulis). Pada beban tinggi sebagian hitungan bisa hilang, jadi angkanya batas bawah.
- **Pemicu waktu tidak dicatat sama sekali.** `bljPemicu` (tiap 10 menit), `sinkronSimSetara` (tiap 15 menit) dan pemicu lain tidak masuk tab ini. Lama dan beban kuotanya **belum terukur**.
- **Klien tidak mengukur.** Aplikasi Flutter tidak mencatat lama ujung-ke-ujung: tidak ada `Stopwatch` di `lib/`.
- **Uji jaringan langsung tidak dilakukan.** Lingkungan audit tidak diizinkan menghubungi `script.google.com`. Hasilnya juga tidak akan mewakili jaringan HP siswa di Indonesia.

## 2. Ringkasan temuan terukur

### 2.1 Beban harian Apps Script dibanding Supabase

| | Apps Script (web app) | Supabase (RPC lewat PostgREST) |
|---|---|---|
| Panggilan per hari | ±715 (perkiraan, 16 Des) | ±6.200 (rata-rata 30 hari) |
| Total waktu eksekusi per hari | ±5.800 detik (±97 menit, 16 Des) | ±156 detik (rata-rata 30 hari) |
| Rata-rata per panggilan | ±8 detik (condong ke fungsi berat) | 25 milidetik |
| Fungsi paling berat | `waSiswaPencapaian`: rata-rata 55,8 dtk, terlama 268 dtk | `bdn_baca`: rata-rata 1,07 dtk, terlama 3,0 dtk |

**Kesimpulan:** Supabase sudah melayani ±9× lebih banyak panggilan dengan ±1/37 waktu komputasi. Sisa waktu tunggu yang besar ada di jalur Apps Script.

### 2.2 Fungsi Apps Script terlambat (rata-rata per panggilan, 12–17 Des)

| Fungsi | Rata-rata | Terlama | Pengguna menunggu? | Catatan |
|---|---|---|---|---|
| `waStafTranskrip` | 51–99 dtk | 98,6 dtk | ya (staf) | transkrip dihitung dari NILAI dan Absensi |
| `waStafMasaKesiapan` | 81 dtk | 81 dtk | ya (staf) | jarang dipakai |
| `waStafMasaAnalisisBuka` | 76 dtk | 203,5 dtk | ya (staf) | mendekati batas 6 menit |
| `waSiswaPencapaian` | 29–56 dtk | 268 dtk | **sebagian**, lihat 3.1 | 28% beban harian 16 Des |
| `waSbAntrean` | 35–43 dtk | 91,8 dtk | **tidak** | lama karena sengaja menunggu, lihat 3.2 |
| `waStafDiskusiRombelTerapkan` | 39,8 dtk | 63,9 dtk | ya | tulis massal nilai diskusi |
| `waStafNilaiLegerTerapkan` | 32,6 dtk | 84,3 dtk | ya | tulis massal leger |
| `waStafNilaiRekap` | 24–34 dtk | 38,2 dtk | ya | |
| `waStafKelayakanTugasTambahanMassal` | 28,2 dtk | 62,5 dtk | ya | |
| `waStatusUjian` | 20–26 dtk | 31,7 dtk | ya (siswa) | jalur cadangan bila `uj_status` menolak |
| `waStafRefVerifLinkPutus` | 21–24 dtk | 24,2 dtk | ya | WB + tagihan + PDF + email sekaligus |
| `waSiswaBeranda` | 16–21 dtk | 41,9 dtk | sebagian (ada salinan `br_beranda`) | |
| `waMulaiUjian` | 10–17 dtk (jam ujian) | 36,1 dtk | **ya, saat ujian** | jalur cadangan `uj_mulai`, lihat 3.3 |
| `waStafBeranda` | 8–12 dtk | 29,3 dtk | sebagian | |
| `waGetRiwayatJawaban` | ±7 dtk | 34,3 dtk | cadangan bila `riwayat_baca` gagal | |
| `waGetMateri` | ±5 dtk | 10,3 dtk | umumnya tidak (penyegaran latar belakang `materi_snapshot`) | |
| `waSiswaPaktaCek` | ±1,8 dtk | 3,6 dtk | **ya, sebelum ujian** | tanpa jalur Supabase |
| `waNotifCek` | ±2 dtk | ±11 dtk | tidak langsung | 110–155 panggilan per hari |
| `waPulihSesiSiswa` | ±2,5 dtk | 30,8 dtk | ya (buka aplikasi) | |

**Batas bawah biaya platform:** fungsi yang hampir tidak membaca apa pun, seperti `waDaftarTutorStatus` dan `waStafTandaBelajar`, tetap tercatat 110–330 ms di dalam `doPost`. Ini belum termasuk antre Google dan pengalihan.

### 2.3 Galat platform saat beban puncak (Log Galat)

**Puncak ujian, 10 Des 2026 pukul 14.00–16.30.**
- Ada ±70 galat **E102 "Server belum menjawab"**, beberapa **E103 status 503/500**, dan beberapa **E105**.
- Galat ini mengenai hampir semua fungsi siswa sekaligus: `waSiswaPaktaCek`, `waGetMateri`, `waGetRiwayatJawaban`, `waRuangCek`, `waMulaiUjian`, `waStatusUjian`, `waPulihSesiSiswa`, `waSiswaPinBuat`, `waSiswaLupaPinSimpan`, dan lainnya.
- E105 berarti server sudah memproses permintaan tetapi jawabannya tidak sampai ke HP.

**Gelombang E103 status 504** pada 9 Des 19.19, 11 Des 20.18–20.24, 14 Des 20.24–21.41 dan 17 Des 02.31.
- Fungsi yang kena antara lain `waDaftarTutorStatus` (±0,1 dtk di server), `waDaftarRombel`, `waStafVersiApp` dan `waStafPromosi`.
- Fungsi seringan ini tidak mungkin habis waktu karena kodenya sendiri. Jadi **504 berasal dari lapisan platform Apps Script**: antre eksekusi atau batas eksekusi bersamaan, bukan dari kode fungsi.

**Lainnya:**
- Satu galat kunci: **"Batas waktu penguncian habis"** pada `waSiswaPakta`, 11 Des 16.01, di jam ujian.
- Dua galat pemicu `iksSalin_`: `bl_salin_set` tabel `baca` gagal dengan **statement timeout Postgres** (13 Des 18.14 dan 17 Des 05.24). Penyebabnya, seluruh tab Baca Materi (±11.800 baris) dikirim ulang dalam satu RPC.

### 2.4 Beban ujian per jam (KINERJA UJIAN)

| Jam | Fungsi | Panggilan | Total waktu server |
|---|---|---|---|
| 26 Nov 13.00 | `waStafPengawasPantau` | 209 | 1.111 dtk dalam 1 jam (rata-rata 5,3 dtk) |
| 6 Des 20.00 | `waStafPengawasPantau` | 234 | 800 dtk |
| 6 Des 20.00 | `waMulaiUjian` | 31 | 153 dtk (terlama 14,3 dtk) |
| 11 Des 15.00 | `waMulaiUjian` | 34 | 364 dtk (rata-rata 10,7 dtk, terlama 25,6 dtk) |
| 12 Des 15.00 | `waMulaiUjian` | 22 | 244 dtk |

- Pantauan pengawas sudah pindah ke Supabase (`pw_pantau2`, rata-rata 65 ms), dan sejak 7 Des tidak lagi muncul sebagai beban utama.
- **`waMulaiUjian` masih menjadi beban utama di jam ujian.**

## 3. Analisis penyebab fungsi lambat

### 3.1 `waSiswaPencapaian` (Kartu Pencapaian Studi)

Rantai perhitungan di `ApiFlutter.gs:3363`:
`nilPetaBm_` → `sbUjianSiswa_` → `nilSiswaBm_` → `absWbRombel_` → `nilWbDetail_` → `nilRaporWb_`.

- Rapor dihitung langsung dari tab NILAI (4.570 baris), Absensi (21.427 baris) dan data ujian.
- CacheService menyimpan hasilnya 10 menit, tetapi kuncinya bergantung pada status ujian (`uj.kunci`), sehingga sering tidak cocok.
- Aplikasi memakai salinan Supabase `br_menu` lebih dulu (`muatMenuSiswa`). Apps Script hanya dipanggil bila:
  - salinannya belum ada;
  - salinannya berumur lebih dari 10 menit (dipanggil di latar belakang, siswa tidak menunggu); atau
  - siswa memilih semester lain atau menyegarkan layar (siswa **menunggu**).
- **Akibatnya:** sebagian besar 1.618 detik per hari itu adalah penyegaran di latar belakang. Namun pilih semester, segarkan layar, dan pembukaan pertama tetap menunggu 30–60 detik, bahkan sampai 268 detik.

### 3.2 `waSbAntrean` (pekerja antrean)

Kode di `Belajar.gs:483`:
- Setiap putaran mengambil maksimal 50 butir antrean.
- Bila kosong, pekerja tidur 8 detik dan mencoba lagi sampai 3 kali.
- Seluruh eksekusi dibatasi 4 menit.

Jadi rata-rata 40 detik sebagian besar adalah **menunggu dengan sengaja**, bukan kerja. Dampak nyatanya:
- satu slot eksekusi bersamaan terpakai;
- kunci skrip global dipegang setiap kali menulis;
- `KINERJA SERVER` terlihat lebih buruk dari kenyataan.

Waktu yang dirasakan pengguna (dari antrean dibuat sampai tertulis di Spreadsheet):

| Jenis | Median | p95 | Maksimum |
|---|---|---|---|
| `ujian_kirim` | 19 dtk | 65 dtk | 126 dtk |
| `ujian_mulai` | 11 dtk | 49 dtk | 133 dtk |
| `ujian_lapor` | 8 dtk | 33 dtk | 88 dtk |
| `absen_wb` | 7 dtk | 29 dtk | 40 dtk |
| `masuk` | 5 dtk | 29 dtk | 66 dtk |
| keuangan (`keu_antrean`) | 12 dtk | 19 dtk | 20 dtk |

Pengguna **tidak** menunggu jeda ini, karena Supabase sudah menjawab. Jeda ini adalah **jendela tidak sinkron** antara Supabase dan Spreadsheet (lihat laporan 16).

### 3.3 `waMulaiUjian` dan `waStatusUjian` (jalur cadangan)

`lib/siswa/mapel_siswa.dart:1081`:
```dart
final sb = await rpcBelajar('uj_mulai', {...});
return sb ?? await Api.instance('waMulaiUjian', [...]);
```

`uj_mulai` menjawab `{lama:true, alasan}` untuk **setiap** penolakan: tanda sesi, kode salah, PIN salah, jadwal, token, lokasi, perangkat, atau ujian kertas. Aplikasi lalu memanggil Apps Script, yang mengulang seluruh pemeriksaan (10–25 detik) sebagian besar hanya untuk menampilkan pesan galat.

- **Perkiraan porsi cadangan:** ±229 panggilan `waMulaiUjian` di Desember dibanding 627 panggilan `uj_mulai` dalam 30 hari, kira-kira **⅓ mulai ujian berakhir di Apps Script**.
- Angka ini perkiraan karena jendela waktunya berbeda. Alasan penolakan tidak dicatat, jadi pembagian per alasan belum diketahui.
- `waStatusUjian` sama: `uj_status` dicoba dulu, dan bila salinannya basi atau belum ada, Apps Script menghitung 20–26 detik.

### 3.4 Penulisan massal (`*Terapkan`)

- `waStafNilaiLegerTerapkan`, `waStafDiskusiRombelTerapkan` dan `waStafKelayakanTugasTambahanMassal` membaca seluruh tab, lalu menulis per baris di dalam perulangan.
- Pemindaian statis menemukan **207 panggilan API Spreadsheet di dalam perulangan, tersebar di 112 fungsi** (heuristik). Terbanyak: `sswTerapkan_` (11), `idsPindahJejak_` (8), `waStafDiskusiSimpanNilai` (7), `waAdminOfflineTerapkan` (6), `waStafKurikulumImporManual` (6).

## 4. Daftar periksa pola Apps Script (diverifikasi)

| Pola | Ada? | Bukti | Dampak |
|---|---|---|---|
| Panggilan `getRange`/`setValue` berulang | **Ya** | 651 `getRange(`, 282 `setValue(`, 11 `getValue()` | sedang; sebagian besar sel tunggal di luar perulangan |
| Tidak menulis secara batch | **Sebagian** | 207 panggilan di dalam perulangan (112 fungsi) | tinggi pada fungsi `*Terapkan`/impor |
| Memindai seluruh tab | **Ya, dominan** | `getDataRange().getValues()` 155×, `getSheetData` 101× | tinggi: tiap tulis membaca seluruh tab (Absensi 21k, Jawaban 21k baris) |
| Pencarian baris linear | **Ya** | `jwbCariBaris_`, `abBaca_(...).some(...)`, `.filter(...)[0]`; TextFinder hanya 3× | sedang; O(n) per tulis |
| Operasi Spreadsheet di dalam perulangan | **Ya** | lihat 3.4 | tinggi pada operasi massal |
| `SpreadsheetApp.flush()` berlebihan | **Tidak signifikan** | 45 panggilan, umumnya sebelum membuat PDF atau melepas kunci | rendah |
| Persaingan LockService | **Ya** | 129 `getScriptLock` (satu kunci global), 1 `getDocumentLock`; `waitLock` 15–30 dtk; 1 galat "Batas waktu penguncian habis" | tinggi saat puncak: semua tulis lintas modul antre di satu kunci |
| UrlFetchApp berlebihan | **Sedang** | 24 `fetch`, 1 `fetchAll`; tiap `doPost` bisa memanggil beberapa RPC Supabase sesudahnya (`bmSimpan_`, `spSimpan_`, `ssSimpan_`, `ulKirim_`, `bstKotor_`) | menambah 0,1–1 dtk per panggilan tulis |
| Operasi Google Drive lambat | **Ya (fungsi PDF/berkas)** | 66 rujukan `DriveApp`; `waStafHtmlPdf`, `waStafIndukCetak` (13 dtk), `waStafTagihanSimulasiBiayaCetak` (6,6 dtk), `waStafRefVerifLinkPutus` (PDF + email) | sedang |
| Rumus mahal / hitung ulang | **Tidak ditemukan** | 0 `setFormula`; tab ditulis sebagai nilai | — |
| Pemicu tidak efisien | **Belum terukur, berisiko** | `bljPemicu` tiap 10 menit (144×/hari) memanggil ±21 sub-pemicu; komentar kode: "kuota pemicu 90 mnt/hari" (akun konsumen) | lihat 5 |
| Transformasi data besar | **Ya** | `getSheetData` menyalin setiap baris (`r.slice()`) tiap akses; rapor/transkrip dihitung penuh di JS | tinggi pada rapor/transkrip |
| Overhead otorisasi berulang | **Rendah** | `executeAs: USER_DEPLOYING`; sesi staf dicek dengan cache pengguna 10 menit (`PERF.CACHE_PENGGUNA`) | rendah |
| Tidak memakai CacheService | **Tidak, justru dipakai luas** | 220 rujukan `CacheService` | masalahnya invalidasi kasar: setiap fungsi `waAdmin*`/Simpan/Hapus yang sukses menghapus **semua** cache (`perfHapusCache_`), dan aplikasi menghapus **seluruh** cache lokal pada setiap tulis (`Api.bersihkanCache`) |
| Badai ulang / eksekusi ganda | **Terkendali, ada celah** | klien mengulang hanya galat sebelum terkirim; `waSbAntrean` dicegah ganda lewat cache `blj_antrean`; antrean tanpa batas percobaan (lihat 16) | sedang |

## 5. Kuota dan batas platform (yang relevan)

Komentar `Belajar.gs:24` menyebut kuota pemicu 90 menit/hari, yaitu **akun Google konsumen (bukan Workspace)**. Batas resmi akun konsumen yang relevan:

| Batas | Nilai konsumen | Status di sistem ini |
|---|---|---|
| Waktu eksekusi per eksekusi | 6 menit | `waSiswaPencapaian` terlama 268 dtk, `waStafMasaAnalisisBuka` 204 dtk: **mendekati** |
| Total waktu pemicu per hari | 90 menit | `bljPemicu` 144×/hari. **Belum terukur.** Bila rata-rata > 37 dtk, kuota habis |
| Eksekusi bersamaan | ±30 per pengguna (semua web app berjalan sebagai pemilik) | gelombang 503/504 dan E102 saat ujian **konsisten** dengan batas ini |
| URL Fetch per hari | 20.000 | belum terukur; antrean, salinan dan RPC Supabase memakainya |
| Penerima email per hari | 100 | belum terukur; email referral/pendaftaran memakainya |

## 6. Kesimpulan audit Apps Script

1. **Ada dua jenis lambat yang berbeda.**
   - **Kode:** fungsi hitung berat (rapor, transkrip, analisis masa ujian, leger) memindai tab besar dan menghitung semuanya di JavaScript.
   - **Platform:** antre eksekusi dan batas eksekusi bersamaan menyebabkan 503/504/E102 saat puncak, bahkan untuk fungsi 0,1 detik.
   - Memperbaiki kode hanya menyelesaikan jenis pertama.
2. **Apps Script masih menjadi jalur kritis pada beberapa alur siswa saat ujian.**
   - `waSiswaPaktaCek` (cek pakta integritas sebelum ujian) **selalu** ke Apps Script tanpa jalur Supabase: 50–64 panggilan per hari, dan termasuk fungsi yang paling sering E102 pada 10 Des.
   - Jalur cadangan `waMulaiUjian` dan `waStatusUjian`.
   - `waPulihSesiSiswa` (perpanjangan token tiap 4 jam).
   - `waGetMateri` dan `waGetRiwayatJawaban` umumnya hanya penyegaran latar belakang atau cadangan, karena salinan `materi_snapshot` dan `riwayat_baca` dipakai lebih dulu.
3. **Satu kunci skrip global** membuat semua penulisan lintas modul saling menunggu.
4. **Pemicu waktu dan kuota harian belum dipantau.** Ini titik buta paling berisiko.
