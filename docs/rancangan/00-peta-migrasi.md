# Rancangan 00: Peta migrasi ke Supabase

Arahan pemilik (17 Des 2026):
> Yang tersisa di Apps Script hanyalah penyimpanan Google Drive, sisanya pindahkan semua ke Supabase.
> Supabase utama, spreadsheet backup.

## 1. Sasaran akhir

| Bagian | Sekarang | Sasaran |
|---|---|---|
| Data | Spreadsheet utama; Supabase sebagian salinan | **Postgres Supabase utama**. Spreadsheet = salinan satu arah (backup + arsip semester, baca saja) |
| Logika simpan / hitung | Apps Script (`wa*`, 652 fungsi API di 136 file, ±46 ribu baris) | Fungsi database (RPC) + **Supabase Edge Functions** |
| Pemicu berkala | `bljPemicu` (rata-rata 188 detik per putaran), `pemicuGatewayDoku`, `sinkronSimSetara` | `pg_cron` + Edge Functions |
| Webhook pembayaran (Midtrans / DOKU) | Apps Script `doPost` | Edge Function |
| Email (7 file) | MailApp / GmailApp | Edge Function + layanan email (perlu dipilih & API key) |
| PDF (14 file: rapor, kwitansi, surat diterima, rincian biaya, MoU, kartu) | HTML → PDF lewat Drive | dibuat di aplikasi Flutter (paket `pdf`) atau Edge Function; **berkasnya tetap disimpan di Drive** |
| Berkas (17 file: bukti transfer, foto, lampiran, dokumen) | Drive lewat Apps Script | **tetap Drive lewat Apps Script**: satu-satunya fungsi yang tersisa (unggah, unduh, hapus, folder) |
| Impor Dapodik (xlsx) | dibaca Apps Script | dibaca di aplikasi / Edge Function, hasilnya ke RPC |

Apps Script akhirnya hanya berisi: `doPost/doGet` tipis untuk Drive (dengan tanda tangan token dari Supabase)
dan penyalin Supabase → Spreadsheet (backup), sampai penyalin itu juga dipindah ke Edge Function + Sheets API.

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
| 03 | Keuangan (tagihan, transaksi, keringanan, VA, bukti transfer, honor) | salinan + paritas sudah ada (K1/K2) |
| 04 | Referral & pendaftaran (link, mandiri, pemutakhiran) | bergantung 01 + 03 |
| 05 | Absensi (harian, sesi, tutor) & kalender | absensi harian hari ini sudah di Supabase |
| 06 | Nilai, ujian, rapor, kelulusan, kenaikan | bergantung 01, 02, 05 |
| 07 | E-learning (materi, jawaban, diskusi, chat, notifikasi) | sebagian sudah dibaca dari Supabase |
| 08 | Email, PDF, webhook, pemicu → Edge Functions / pg_cron | setelah datanya pindah |
| 09 | Arsip semester otomatis (Supabase → spreadsheet arsip, lalu dibersihkan) | menjaga database tetap kecil |
| 10 | Apps Script tinggal Drive | penutup |

## 4. Keputusan yang nanti diperlukan (bukan sekarang)

- **Layanan email** untuk Edge Function (mis. Resend / Brevo / SMTP Gmail lembaga). Butuh API key, disimpan sebagai
  secret Supabase, tidak pernah di repo.
- **Paket Supabase.** Gratis: database 500 MB, Edge Functions 500 ribu panggilan/bulan, tanpa pemulihan ke titik
  waktu. Dengan arsip semester dan backup Sheet harian, paket gratis kemungkinan cukup; diukur di tiap tahap.
- **PDF di aplikasi atau di server**: tampilan harus sama dengan dokumen sekarang (kop, tanda tangan, watermark).

## 5. Perkiraan

Ini program besar (±46 ribu baris Apps Script). Setiap bagian 1–3 PR + masa pantau. Selama berjalan, aplikasi
tetap bekerja seperti biasa; tidak ada "hari besar" pindah sekaligus.
