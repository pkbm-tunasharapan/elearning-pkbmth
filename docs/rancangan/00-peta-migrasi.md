# Rancangan 00: Peta migrasi ke Supabase

Arahan pemilik (17 Des 2026):
> Supabase utama, spreadsheet backup.
> Semua layanan Google tetap di Apps Script. PDF: jika bisa dibuat di luar Google, pindahkan; jika tidak, biarkan
> di Apps Script. Semua yang berurusan dengan storage tetap di Google.

Prinsip: **data & logika -> Supabase; layanan Google (Drive, email, Sheets, Docs) -> tetap Apps Script.**

## 1. Sasaran akhir

| Bagian | Sekarang | Sasaran |
|---|---|---|
| Data | Spreadsheet utama; Supabase sebagian salinan | **Postgres Supabase utama**. Spreadsheet = salinan satu arah (backup + arsip semester, baca saja) |
| Logika simpan / hitung | Apps Script (`wa*`, 652 fungsi API di 136 file, ±46 ribu baris) | Fungsi database (RPC) + **Supabase Edge Functions** |
| Pemicu berkala | `bljPemicu` (rata-rata 188 detik per putaran), `pemicuGatewayDoku`, `sinkronSimSetara` | `pg_cron` + Edge Functions |
| Webhook pembayaran (Midtrans / DOKU) | Apps Script `doPost` | Edge Function |
| Email (7 file) | MailApp / GmailApp | **tetap Apps Script** (layanan Google). Supabase menaruh tugas kirim di antrean, Apps Script yang mengirim |
| PDF (14 file: rapor, kwitansi, surat diterima, rincian biaya, MoU, kartu) | HTML → PDF lewat Drive | dinilai per dokumen: **dipindah** (aplikasi Flutter paket `pdf` / Edge Function) bila hasilnya bisa sama persis; **tetap Apps Script** bila bergantung layanan Google (mis. konversi Docs/Drive). Berkas PDF tetap disimpan di Drive |
| Berkas (17 file: bukti transfer, foto, lampiran, dokumen) | Drive lewat Apps Script | **tetap Drive lewat Apps Script** |
| Spreadsheet (backup + arsip semester) | sumber utama | **tetap Google, diisi Apps Script** dari Supabase (salinan satu arah) |
| Impor Dapodik (xlsx) | dibaca Apps Script | dibaca di aplikasi / Edge Function bila mudah; bila perlu konversi Google, tetap Apps Script. Hasilnya selalu lewat RPC |

Apps Script akhirnya hanya berisi **layanan Google**: Drive (unggah, unduh, folder), email, penyalin Supabase →
Spreadsheet (backup & arsip), dan PDF yang memang harus lewat Google. Tidak ada lagi data utama maupun aturan bisnis
di Apps Script: semua keputusan (validasi, hitung tagihan, status) di Supabase; Apps Script hanya menjalankan
tugas dari antrean Supabase.

## 2. Pola yang sama untuk setiap bagian

1. **Bayangan:** tabel Postgres dibuat dan diisi dari Sheet, aturan dipasang, uji kesamaan harian.
2. **Balik arah:** semua penulis memakai RPC; Sheet menjadi salinan lewat antrean; pembaca membaca Supabase.
3. **Pantau** sampai selisih nol ±1 minggu sekolah.
4. **Bersih-bersih:** fungsi Apps Script lama dihapus.

Sakelar kembali ke cara lama per bagian (Script Properties) selama tahap 2–3.

## 3. Urutan

| No | Bagian | Alasan urutan |
|---|---|---|
| 01 | **Data Induk warga belajar** (+ biodata) | fondasi: semua data memakai ID WB. *Tahap 1 sedang berjalan* |
| 02 | Rombel, tutor, mapel, enroll, ruang, pengaturan lembaga, pengguna & peran | sisa Data Induk; login staf |
| 03 | Keuangan (tagihan, transaksi, keringanan, VA, bukti transfer, honor) | 03a (5 tab inti) dan 03b (honor, kwitansi, slip, VA, gateway, aktivasi QR, biaya standar, dispensasi bayar) dikerjakan 18 Des 2026; 03c (pensiun K1, penanda basi dari database, K3 memeriksa tabel utama) 18 Des 2026; 03d tulis langsung & tampilan SQL |
| 04 | Referral & pendaftaran (link, mandiri, pemutakhiran) | 10 tab (referral, kode, pendaftaran mandiri & per rombel, mitra, penawaran) dikerjakan 18 Des 2026; 04b akun siswa (Siswa, PIN Siswa, Profil Akun, Siswa Nonaktif) dikerjakan 18 Des 2026; pensiun cermin `rf_daftar` menyusul (04c) |
| 05 | Absensi (harian, sesi, tutor) & kalender | absensi harian hari ini sudah di Supabase |
| 06 | Nilai, ujian, rapor, kelulusan, kenaikan | bergantung 01, 02, 05 |
| 07 | E-learning (materi, jawaban, diskusi, chat, notifikasi) | sebagian sudah dibaca dari Supabase |
| 08 | Webhook pembayaran & pemicu → Edge Functions / pg_cron; PDF yang bisa dibuat di luar Google | setelah datanya pindah |
| 09 | Arsip semester otomatis (Supabase → spreadsheet arsip, lalu dibersihkan) | menjaga database tetap kecil |
| 10 | Apps Script tinggal layanan Google (Drive, email, Sheets, PDF Google) | penutup |

## 4. Keputusan yang nanti diperlukan (bukan sekarang)

- **Paket Supabase.** Gratis: database 500 MB, Edge Functions 500 ribu panggilan/bulan, tanpa pemulihan ke titik
  waktu. Dengan arsip semester dan backup Sheet harian, paket gratis kemungkinan cukup; diukur di tiap tahap.
- **PDF di aplikasi atau di server**: tampilan harus sama dengan dokumen sekarang (kop, tanda tangan, watermark).

## 5. Perkiraan

Ini program besar (±46 ribu baris Apps Script). Setiap bagian 1–3 PR + masa pantau. Selama berjalan, aplikasi
tetap bekerja seperti biasa; tidak ada "hari besar" pindah sekaligus.
