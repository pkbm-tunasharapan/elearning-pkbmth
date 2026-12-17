# 13 — Audit Arsitektur Hibrida

## 1. Komponen yang benar-benar ada

| Komponen | Wujud nyata | Catatan |
|---|---|---|
| Frontend | Aplikasi Flutter `elearning_staf` (APK Android + web) | satu basis kode untuk siswa dan staf |
| "Backend API baru" | **Supabase PostgREST + ±187 fungsi PL/pgSQL `SECURITY DEFINER`** | tidak ada server aplikasi terpisah: logika bisnis baru ditulis sebagai fungsi SQL |
| Backend lama | Google Apps Script web app, satu pintu `doPost` (`ApiFlutter.gs:35`), ±649 fungsi `wa*` | deployment tetap `AKfycbyNaV…` |
| Penyimpanan lama | Google Sheets utama: 127 tab, ±6,17 juta sel (62% batas 10 juta); spreadsheet arsip per semester; spreadsheet impor/menu terpisah (`openById`) | **sumber kebenaran utama** |
| Penyimpanan berkas | Google Drive (`DriveApp`, 66 rujukan): PDF rapor/kwitansi/rincian biaya, bukti transfer, foto | belum ada object storage lain |
| Database baru | Postgres Supabase: 84 tabel `public` (RLS aktif semua, tanpa kebijakan → tertutup), beberapa tabel `private` | berisi **salinan semester berjalan** + antrean |
| Autentikasi | **Kustom, bukan Supabase Auth.** Siswa: `siswa_masuk` (kredensial di `private.siswa_kred`) → "tanda belajar"; staf: `staf_masuk` / `waStafLogin` / `waStafMasukGoogle` → token Apps Script + "tanda staf" | dua token paralel (Apps Script & Supabase) |
| Integrasi luar | DOKU & Midtrans (pembayaran; webhook ke `doPost`), Gemini (AI), GitHub API (rilis APK), Gmail/MailApp (email), Google OAuth (masuk Google) | semua lewat Apps Script |
| Notifikasi | **Tarik (polling)**: `nt_cek` (Supabase) lalu `waNotifCek` (Apps Script) | tidak ada FCM/push |

**Frontend berbicara langsung ke keduanya.** Tidak ada lapisan perantara:
- **ke Apps Script:** `Api.call` → `POST script.google.com/.../exec`, mengikuti pengalihan ke `googleusercontent`;
- **ke Supabase:** `rpcBelajar`, `keuBaca`, `rpcTulisStaf` → `POST <proyek>.supabase.co/rest/v1/rpc/<fn>` dengan kunci publik dan token kustom di argumen.

## 2. Alur data

```
                         ┌───────────────────────────── baca cepat (25 ms) ───────────────┐
                         │                                                                 ▼
 ┌──────────────┐  RPC   │  ┌────────────────────────┐  pg_net (bangunkan ≤1×/20 dtk) ┌────────────────────┐
 │ Aplikasi     │────────┴─▶│ Supabase Postgres       │───────────────────────────────▶│ Apps Script        │
 │ Flutter      │           │ - salinan *_tampil      │◀── RPC rahasia (p_rahasia) ────│ doPost / pemicu    │
 │ (siswa/staf) │──────────▶│ - antrean bl/keu_antrean│   ambil antrean, kirim salinan │ (LockService global)│
 └──────────────┘  doPost   └────────────────────────┘                                 └─────────┬──────────┘
        │  (1–60 dtk)                                                                            │ SpreadsheetApp
        └──────────────────────────────────────────────────────────────────────────────────────▶│ DriveApp, MailApp
                                                                                                  ▼
                                                                                     Google Sheets (sumber utama)
                                                                                     Google Drive (berkas)
 Webhook DOKU/Midtrans ──────────────────────────────────────────────────────────────▶ doPost
```

### Empat pola integrasi yang dipakai bersamaan

1. **Langsung ke Apps Script (sinkron).**
   - Aplikasi menunggu sampai Apps Script selesai membaca/menulis Spreadsheet.
   - Masih dipakai oleh ±228 dari ±238 fungsi tulis yang terdeteksi di aplikasi (heuristik nama fungsi), dan oleh sebagian besar fungsi baca staf.
2. **Baca salinan Supabase, cadangan Apps Script.**
   - Pola `rpc(...) ?? Api.instance(...)`, contohnya `keu_*`, `nl_*`, `ind_staf_daftar`, `pdm_staf_daftar`, `uj_status`, `riwayat_baca`, `materi_snapshot_baca2`, `br_beranda`, `br_menu_baca`.
   - Salinan diisi Apps Script: sesudah setiap tulis (`*Sesudah_`) dan oleh pemicu 10 menit yang membandingkan sidik (hash).
3. **Tulis ke Supabase, antre ke Spreadsheet (asinkron).**
   - Contoh: `bl_jawaban_kirim`, `abs_wb_tulis`, `uj_mulai`/`uj_kirim`, `nl_staf_input`, `ah_staf_catat`, `km_staf_simpan`, `keu_tulis`/`keu_trx_tulis`, dan sejak PR #61 `ind_staf_simpan`/`ind_staf_nonaktif`/`pdm_staf_putus`.
   - Supabase menjawab seketika. Apps Script menulis ke Spreadsheet 5–130 detik kemudian.
4. **Tulis-lalu-salin (dual write di Apps Script).**
   - Setelah fungsi tulis sukses, `doPost` sendiri mengirim RPC ke Supabase (`bmSimpan_`, `spSimpan_`, `ssSimpan_`, `iksMateriSesudah_`, `nsbSesudah_`, `ahsSesudah_`, `itsSesudah_`, `bstKotor_`, `ulKirim_`).
   - Dikerjakan di dalam permintaan yang sama, sehingga **menambah waktu tunggu pengguna**.

## 3. Mekanisme sinkronisasi

| Mekanisme | Arah | Pemicu | Jeda terukur | Penanganan galat |
|---|---|---|---|---|
| Antrean `bl_antrean` | Supabase → Sheets | trigger `bl_antrean_bangun` → `pg_net` → `waSbAntrean` (≤1×/20 dtk) + `bljPemicu` 10 menit | median 5–19 dtk, p95 ≤65 dtk, maks 133 dtk | butir gagal **tidak** ditandai selesai → diambil ulang tiap 3 menit **tanpa batas**; galat ke Log Galat; jenis tidak dikenal ditandai selesai (hilang) |
| Antrean `keu_antrean` | Supabase → Sheets | sama (keuangan) | median 12 dtk, maks 20 dtk (13 butir) | kolom `status`/`galat` tersedia |
| Salinan bersidik (`*_set`, `ind_set`, `nl_set`, `keu_tampil_set`, `induk_set`, `bl_salin_set`) | Sheets → Supabase | `bljPemicu` tiap 10 menit + sesudah tulis | ≤10 menit (saat audit semua < 10 menit) | `{lama:true}` bila salinan basi → aplikasi pakai Apps Script; galat ke Log Galat; **salinan penuh per tabel** (bukan inkremental) → `bl_salin_set` "baca" kena *statement timeout* 2× |
| Tandai basi (`*_kotor`) | Apps Script → Supabase | sesudah fungsi tulis yang cocok pola | seketika | bila gagal, salinan tetap dipakai sampai batas umur |
| Webhook pembayaran | DOKU/Midtrans → Apps Script | HTTP | sinkron | DOKU: kunci + pengaman catat ganda; Midtrans pendaftaran: **cek-lalu-tulis tanpa kunci** (lihat 16) |

## 4. Peta per modul (ringkas; rinci di laporan 14)

| Modul | Baca dari | Tulis ke | Sumber kebenaran | Sinkron/asinkron (tulis) |
|---|---|---|---|---|
| Data Induk (WB, tutor, rombel, pengaturan) | Supabase `ind_tampil` → cadangan AS | Supabase → antrean → Sheets (PR #61); impor Dapodik & simpan banyak: AS | Sheets | asinkron (baru) / sinkron |
| Pendaftaran mandiri | Supabase `pdm:*` | Supabase → antrean (PR #61) | Sheets | asinkron |
| Pendaftaran referral | AS | AS (WB + tagihan + PDF Drive + email) | Sheets | sinkron, 21–24 dtk |
| Ujian (siswa: mulai/kirim/detak/status) | Supabase `uj_*` → cadangan AS | Supabase → antrean | **selama ujian: Supabase**; sesudahnya Sheets | asinkron |
| Ujian (staf: masa, jadwal, kelayakan, susulan, remedial, putusan) | AS (sebagian salinan `staf_simpan`) | AS | Sheets | sinkron |
| Nilai | Supabase `nl_tampil` (rekap, kelas) → AS | input: Supabase→antrean; leger/diskusi/impor/rapor: AS | Sheets | campuran |
| Keuangan | Supabase `keu_*` | trx sederhana/bayar/keringanan/putus transfer: Supabase→antrean; ubah/bukti/pajak/mutasi/honor: AS | Sheets | campuran |
| Absensi siswa harian & WB | Supabase | Supabase → antrean | Sheets | asinkron |
| Absensi tutor & kinerja | AS | AS | Sheets | sinkron |
| Materi & soal | Supabase `materi_snapshot`/`km_*` | `km_staf_simpan` Supabase → antrean; hapus massal, media ajar, templat diskusi: AS | Sheets | campuran |
| Notifikasi | `nt_cek` → `waNotifCek` | AS | Sheets | sinkron |
| Login & sesi | Supabase `siswa_masuk`/`staf_masuk` + AS (token) | log masuk via antrean | Sheets + `siswa_kred` | campuran |

## 5. Penilaian arsitektur

- **Kekuatan.**
  - Pola "Supabase dulu, Apps Script cadangan" konsisten dan aman: bila Supabase menolak, perilaku lama tetap berjalan.
  - Pemeriksaan hak akses di setiap RPC memakai token kustom.
  - Semua tabel tertutup oleh RLS tanpa kebijakan, jadi akses hanya lewat fungsi.
- **Kelemahan struktural.**
  1. **Dua sumber kebenaran yang bergeser.** Selama ujian, status ujian benar di Supabase, sedangkan Sheets menyusul. Untuk data lain Sheets yang benar dan Supabase menyusul. Arah kebenaran berbeda per modul.
  2. **Logika bisnis terduplikasi.** Aturan validasi ditulis dua kali (JavaScript Apps Script dan PL/pgSQL) dan harus dijaga sama secara manual, misalnya validasi Data Induk di PR #61 dan `uj_mulai`.
  3. **Jalur cadangan menyembunyikan beban.** Setiap `{lama:true}` memindahkan beban ke Apps Script tanpa tercatat alasannya.
  4. **Salinan penuh, bukan perubahan.** Sinkron per tabel mengirim seluruh isi tabel. Ini aman, tetapi berat untuk tab besar.
  5. **Autentikasi ganda.** Token Apps Script dan tanda Supabase harus sama-sama hidup (siswa memperpanjang token Apps Script tiap 4 jam lewat `waPulihSesiSiswa`).
  6. **Tidak ada observabilitas ujung-ke-ujung.** Klien tidak mengukur, pemicu tidak mengukur, dan alasan cadangan tidak dicatat.
