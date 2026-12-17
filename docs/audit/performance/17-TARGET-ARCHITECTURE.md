# 17 — Arsitektur Target (dan Penilaian Redis)

## 1. Batasan yang harus dihormati

Kebijakan pemilik yang sudah ditetapkan:
- Spreadsheet adalah data utama dan arsip ("sumber big data").
- Supabase hanya memegang semester berjalan.
- Arsip hanya dibaca dan tidak ditulis balik ke Supabase.

Permintaan audit ini meminta mengevaluasi "database transaksional sebagai sumber kebenaran". Keduanya tidak harus bertentangan **bila sumber kebenaran dibagi menurut waktu**:

| Data | Sumber kebenaran usulan | Spreadsheet |
|---|---|---|
| Operasional semester berjalan (tulis harian: ujian, absensi, nilai, keuangan, Data Induk aktif) | **Postgres** | salinan yang ditulis antrean (seperti sekarang), dipakai Apps Script dan dibaca manusia |
| Semester lalu (arsip) | **Spreadsheet arsip** | tidak berubah, hanya dibaca |
| Data induk jangka panjang (WB, tutor, lembaga) | Postgres untuk baris aktif, Spreadsheet untuk catatan lengkap | disalin dua arah dengan aturan jelas (lihat 5) |

> **Keputusan yang dibutuhkan dari pemilik:** apakah untuk semester berjalan "data utama" boleh berarti Postgres, dengan Spreadsheet sebagai salinan lengkap yang selalu tersusul dalam hitungan detik? Selama jawabannya "belum", rekomendasi di bawah tetap berlaku, tetapi butir 4.2 ditunda.

## 2. Prinsip

1. **Tanpa layanan mikro dan tanpa server baru.** Supabase (Postgres + PostgREST + bila perlu Edge Functions) sudah menjadi backend API. Apps Script tetap sebagai pekerja Google.
2. **Jalur panas tidak boleh menyentuh Apps Script:** mulai ujian, pakta, status, beranda, login, absensi, nilai.
3. **Apps Script menjadi pekerja asinkron** untuk hal yang memang butuh Google: menulis/mengarsip ke Sheets, PDF di Drive, email, webhook pembayaran (sementara), dan impor Excel/Dapodik.
4. **Setiap tulis punya kunci idempoten.** Setiap antrean punya batas percobaan dan antrean mati.
5. **Ukur dulu, baru pindahkan.** Telemetri ujung-ke-ujung menjadi syarat setiap tahap.

## 3. Gambaran target

```
 Aplikasi Flutter ──RPC──▶ Supabase Postgres (semester berjalan)
      │                     ├─ tabel operasional + fungsi RPC (validasi, hak akses, transaksi)
      │                     ├─ view / materialized view untuk beranda, rekap, rapor
      │                     ├─ audit_log (pemicu sebelum/sesudah)
      │                     ├─ antrean keluar (idempoten, percobaan, antrean mati)
      │                     └─ telemetri (lama klien, alasan cadangan)
      │                              │ pg_net / pemicu waktu
      │ (hanya fitur jarang          ▼
      │  yang belum pindah)   Apps Script = pekerja Google
      └──doPost──────────────▶ ├─ tulis antrean → Sheets (salinan lengkap)
                               ├─ PDF/Drive, email, arsip semester
                               ├─ impor Excel/Dapodik → kirim hasil ke Supabase
                               └─ webhook DOKU/Midtrans (atau Edge Function)
                                        ▼
                               Google Sheets (arsip + salinan), Drive (berkas)
```

## 4. Komponen yang dievaluasi

| Komponen | Rekomendasi | Alasan |
|---|---|---|
| **4.1 API backend terpusat** | Ya, **Supabase RPC sebagai satu-satunya API untuk jalur panas**; Apps Script berhenti dipanggil langsung untuk alur siswa | sudah terbukti 25 ms rata-rata vs 8 dtk |
| **4.2 DB transaksional sebagai sumber kebenaran** | **Bertahap, per modul, semester berjalan saja**: ujian (sudah de facto), absensi, nilai, keuangan, lalu Data Induk | menghapus jalur cadangan & dual write; butuh keputusan di bagian 1 |
| **4.3 Redis/Valkey** | **Tidak** (lihat 6) | beban kecil; hambatan ada di Apps Script, bukan di DB |
| **4.4 Pekerja latar belakang** | Tetap Apps Script + antrean Postgres; tambah `percobaan`, `galat_terakhir`, `berikutnya_pada`, antrean mati, sewa > lama pekerja; opsional `pg_cron` untuk pekerjaan murni SQL (rekap, pembersihan) | tidak menambah infrastruktur |
| **4.5 Object storage** | Opsional: Supabase Storage untuk unggahan baru (bukti transfer, foto); PDF resmi tetap Drive | hanya bila unggahan lewat AS terbukti lambat; Drive masih memenuhi |
| **4.6 Autentikasi & otorisasi terpusat** | Satu "tanda" dari Supabase untuk siswa dan staf; Apps Script memverifikasi tanda lewat RPC; peran khusus (izin per fitur) dibawa ke `private` | menghapus `waPulihSesiSiswa` tiap 4 jam dan token ganda |
| **4.7 Log terstruktur** | Tabel `ops_log` di Postgres: fungsi, durasi, kode, alasan `lama`, versi aplikasi; Apps Script menulis ringkasan pemicu ke sana | menggantikan KINERJA SERVER berbasis CacheService |
| **4.8 Pemantauan kinerja** | Klien Flutter mengukur waktu tiap panggilan (`Stopwatch`) dan mengirim ringkasan sampel; dasbor admin dari `ops_log` + `pg_stat_statements` | saat ini waktu ujung-ke-ujung tidak diketahui |
| **4.9 Jejak audit** | Pemicu Postgres `audit_log` (tabel, kunci, sebelum, sesudah, pelaku dari tanda, waktu) untuk keuangan, nilai, Data Induk, ujian | jejak sebelum/sesudah belum ada |
| **4.10 Rekonsiliasi** | Pekerjaan harian: bandingkan jumlah baris + sidik per tabel/per baris antara Postgres dan Sheets; laporan selisih ke admin; tanpa perbaikan otomatis untuk keuangan | menangkap kegagalan antrean diam-diam |

## 5. Arah sinkronisasi target

| Data | Tulis | Ke Sheets | Dari Sheets |
|---|---|---|---|
| Modul yang sudah dipindah | Postgres | antrean (detik) | tidak, kecuali impor resmi |
| Modul yang belum dipindah | Apps Script → Sheets | — | salinan bersidik ke Postgres (seperti sekarang), sebaiknya per perubahan untuk tab besar |
| Penyuntingan manual langsung di Sheets | **dilarang untuk modul yang sudah dipindah** (lindungi rentang/tab), atau dideteksi oleh rekonsiliasi | — | — |

## 6. Penilaian Redis/Valkey

### 6.1 Fakta beban

| Fakta | Nilai |
|---|---|
| Panggilan RPC Postgres per hari | ±6.200 |
| Rata-rata waktu eksekusi RPC | 25 ms |
| Ukuran tabel terbesar | 25 MB (`uj_paket`); seluruh data muat di memori Postgres |
| Siswa aktif / akun | 131 WB / 119 akun |
| RPC paling mahal | `bdn_baca` ±1 dtk, `ss_pantau` ±1 dtk, `km_set` 0,57 dtk |
| Jalur lambat sebenarnya | Apps Script 2–270 dtk + galat platform 503/504 saat puncak |

### 6.2 Beban kerja yang ditanyakan

| Beban kerja | Redis membantu? | Pilihan yang lebih tepat |
|---|---|---|
| Data induk siswa & tutor | Tidak | sudah di Postgres (`m_wb`, `ind_tampil`) dengan waktu baca puluhan ms |
| Pengaturan lembaga | Tidak | salinan Postgres / CacheService (AS) |
| Rombel | Tidak | idem |
| Hak akses pengguna | Tidak, malah **berisiko** (izin basi) | tabel `private` + pemeriksaan per RPC |
| Statistik beranda | Tidak | materialized view / tabel ringkasan (`br_beranda` sudah), disegarkan saat data berubah |
| Data akademik yang sering dibaca | Tidak | indeks + MV; rapor dihitung di Postgres |
| Jadwal ujian | Tidak | tabel `uj_*` sudah ada |
| Manajemen sesi | Tidak | token di Postgres; volume kecil |
| Data referensi | Tidak | Postgres / cache lokal aplikasi |
| Koordinasi pekerjaan latar belakang | Tidak | antrean Postgres `FOR UPDATE SKIP LOCKED` sudah ada; tambah percobaan/antrean mati |

### 6.3 Pembanding

| Opsi | Untuk masalah apa | Cocok di sini? |
|---|---|---|
| CacheService (AS) | mengurangi baca Sheets berulang di AS | sudah dipakai; perbaiki invalidasi kasar (hapus semua cache tiap tulis admin) |
| Cache aplikasi (Flutter) | tampil seketika, kurangi panggilan | sudah ada (`api_cache_v1`, salinan); perbaiki "hapus semua cache tiap tulis" |
| Optimasi kueri, indeks | RPC 0,5–1 dtk | ya, untuk `bdn_baca`, `ss_pantau`, `km_set`, `bl_sinkron` |
| Materialized view | rekap/beranda/rapor | **ya**, pengganti hitung berat di AS |
| Pemrosesan asinkron | menjauhkan tulis Sheets dari waktu tunggu | **ya**, pola antrean yang sudah ada |
| Migrasi penuh dari Sheets | menghapus dua sumber kebenaran | ya, bertahap per modul (laporan 18) |
| **Redis/Valkey** | cache kunci-nilai di depan DB yang **lambat** atau beban baca **sangat tinggi** | **tidak**: DB tidak lambat, beban kecil. Redis tidak bisa mempercepat Apps Script/Sheets kecuali ada server yang memanggilnya, padahal arsitektur ini tidak punya server. Redis juga menambah satu penyimpanan lagi yang harus disinkronkan dan diamankan |

### 6.4 Kesimpulan Redis

**Redis tidak akan mempercepat secara berarti.**
- **Yang bisa diselesaikan Redis:** waktu baca DB. Saat ini waktu baca DB tidak menjadi masalah (25 ms).
- **Yang tidak bisa diselesaikan Redis:**
  - perhitungan berat di Apps Script;
  - antre dan batas eksekusi bersamaan Apps Script;
  - kunci skrip global;
  - jalur cadangan `{lama:true}`;
  - dua sumber kebenaran.

  Semua ini masalah arsitektur, dan diselesaikan dengan memindahkan jalur panas ke Postgres dan merapikan antrean.

## 7. Yang sengaja tidak direkomendasikan

- **Server aplikasi baru** (Node/Go/Laravel) di antara aplikasi dan Supabase. Ini hanya menambah satu hop dan satu biaya operasional.
- **Layanan mikro, Kafka, dan Redis.**
- **Memindahkan arsip semester lalu ke Postgres.** Ini bertentangan dengan kebijakan pemilik dan tidak memberi manfaat kinerja.
- **Mematikan Apps Script.** Apps Script tetap berguna untuk Sheets, Drive, email dan impor.
