# 18 — Peta Jalan Migrasi, Keamanan Migrasi, dan Putusan Akhir

> **Status: usulan, menunggu persetujuan.** Tidak ada perubahan kode, data, infrastruktur atau fungsi lama yang dilakukan dalam audit ini.

## 1. Tahapan

Perkiraan upaya memakai satuan hari kerja satu pengembang yang memahami sistem, termasuk uji. Rincian per fitur ada di laporan 15.

### Fase 0 — Ukur dan amankan (±1–2 minggu, tanpa perubahan perilaku bagi pengguna)

| # | Pekerjaan | Hasil terukur |
|---|---|---|
| 0.1 | Simpan skema & fungsi Supabase ke repositori (`supabase/migrations`, hasil `pg_dump --schema-only`) | 108 migrasi produksi terlacak di git |
| 0.2 | Telemetri klien: lama tiap panggilan AS/RPC, sampel, kirim ringkasan ke tabel `ops_log` | p50/p95 ujung-ke-ujung per fungsi tersedia |
| 0.3 | Catat `alasan` setiap `{lama:true}` (terutama `uj_mulai`, `uj_status`, `ind_*`, `keu_*`) | porsi & penyebab jalur cadangan diketahui |
| 0.4 | Catat lama tiap pemicu (`bljPemicu`, `sinkronSimSetara`, `waSbAntrean` kerja vs tunggu), hitungan UrlFetch & email per hari | sisa kuota harian terlihat |
| 0.5 | Antrean: kolom `percobaan`, `galat_terakhir`; berhenti mengulang sesudah N kali → antrean mati + pemberitahuan admin; sewa > lama pekerja | tidak ada lagi butir beracun yang diulang tanpa henti |
| 0.6 | Kunci idempoten transaksi keuangan (klien membuat UUID per formulir; RPC & AS menolak kunci yang sama) | transaksi ganda karena E105 tidak mungkin terjadi |
| 0.7 | `LockService` + cek ulang di dalam kunci pada `refWebhook_` | kas pendaftaran tidak tercatat ganda |
| 0.8 | Tinjauan manusia: 2 pasang kandidat transaksi kembar, 1 akun siswa tanpa Data Induk | dikonfirmasi atau dibetulkan oleh bendahara/admin |

### Fase 1 — Jalur panas ujian (±1–2 minggu, sebelum masa ujian berikutnya)

| # | Pekerjaan | Kriteria terima |
|---|---|---|
| 1.1 | Cek pakta integritas lewat RPC + salinan PAKTA | 0 panggilan `waSiswaPaktaCek` pada jam ujian; p95 < 1 dtk |
| 1.2 | `uj_mulai`/`uj_status` mengembalikan pesan penolakan final untuk alasan yang sudah pasti (kode/PIN/token/jadwal/selesai) tanpa ke AS | porsi `waMulaiUjian` < 5% dari mulai ujian |
| 1.3 | Invalidasi cache lebih sempit (AS `perfHapusCache_` per domain; klien tidak menghapus semua cache tiap tulis) | penurunan panggilan baca ulang sesudah tulis |
| 1.4 | Uji beban ringan di luar jam sekolah (simulasi 40–60 siswa mulai ujian bersamaan, memakai akun uji) | tidak ada E102/503/504 |

### Fase 2 — Baca berat dan kelola ujian staf (±4–6 minggu)

| # | Pekerjaan | Kriteria terima |
|---|---|---|
| 2.1 | Model nilai & absensi semester berjalan di Postgres (tabel normal, bukan JSON salinan) diisi dari antrean yang sudah ada | jumlah baris & sidik sama dengan Sheets selama 2 minggu |
| 2.2 | Rapor/pencapaian/transkrip/leger dihitung di Postgres (fungsi + MV) | hasil identik dengan AS untuk seluruh siswa (uji paritas); p95 < 2 dtk |
| 2.3 | Kelola masa ujian, slot, jadwal, kelayakan, susulan, remedial, putusan lewat RPC + antrean | fungsi `waStafMasa*` turun ke ~0 |
| 2.4 | Kunci per domain di AS untuk tulis yang tersisa | tidak ada galat "Batas waktu penguncian habis" |
| 2.5 | Salinan inkremental tab besar (Baca Materi, Jawaban, Absensi) | tidak ada *statement timeout* `bl_salin_set` |

### Fase 3 — Keuangan sisa, honor, absensi tutor, referral (±4–6 minggu)

| # | Pekerjaan |
|---|---|
| 3.1 | Ubah transaksi, mutasi, persetujuan pengeluaran, PPN/PPh di RPC; bukti foto ke Storage (opsional) |
| 3.2 | Honor: hitung/setujui/bayar di RPC; slip PDF tetap AS dari antrean |
| 3.3 | Absensi tutor & kinerja, termasuk "di luar jadwal" |
| 3.4 | Putusan referral link di RPC; tagihan/PDF/email dikerjakan AS dari antrean (idempoten per ID pendaftaran) |
| 3.5 | `audit_log` sebelum/sesudah untuk keuangan, nilai, Data Induk |

### Fase 4 — Sisa dan pensiun endpoint (berkelanjutan)

- Impor massal (Dapodik, Excel nilai) memakai pola "AS mengurai → kirim batch ke RPC".
- Jadwal/pemetaan, konten belajar, dan hapus massal.
- Pensiunkan endpoint AS yang sudah tidak dipanggil (lihat 2.9).

## 2. Keamanan migrasi (berlaku di setiap fase)

1. **Cadangan.**
   - Sebelum setiap fase: salinan penuh Spreadsheet (fungsi `pemicuCadanganMingguan`, jalankan manual) dan ekspor skema + data Supabase (`pg_dump`).
   - Simpan minimal sampai fase berikutnya selesai.
   - Saat ini RPO Sheets ≤7 hari (cadangan mingguan) + riwayat versi Google. Paket cadangan Supabase **belum diverifikasi** dan perlu dicek.
2. **Pemetaan data.** Satu dokumen per modul memetakan kolom Sheets ↔ kolom Postgres: tipe, format tanggal (Sheets `Date` vs `text`), aturan nama (`normNama_`), dan ID.
3. **Validasi.** Aturan validasi ditulis di satu tempat (RPC). Apps Script memanggil RPC yang sama atau memakai uji paritas otomatis sampai jalur AS dipensiunkan.
4. **Rekonsiliasi.**
   - Pekerjaan harian membandingkan jumlah baris + sidik per baris Postgres ↔ Sheets untuk modul yang dipindah.
   - Selisih dilaporkan ke admin.
   - Keuangan **tidak** diperbaiki otomatis.
5. **Uji paritas fungsional.** Untuk setiap fungsi yang dipindah, panggil AS dan RPC dengan masukan yang sama di transaksi rollback / data uji, lalu bandingkan keluaran. Pola ini sudah dipakai untuk PR #61.
6. **Uji regresi.**
   - `tool/tes_backend.js`, `tool/tes_referral_link.js` dan `flutter test` tetap wajib di CI.
   - Tambah uji SQL (pgTAP atau skrip rollback) untuk setiap RPC tulis.
7. **Riwayat.**
   - Arsip semester tetap di Spreadsheet arsip, hanya dibaca. Tidak ada impor balik ke Supabase.
   - Data Postgres semester berjalan diarsipkan ke Sheets saat tutup semester (proses `Arsip.gs` yang sudah ada).
8. **Peralihan.**
   - Per modul memakai **bendera di salinan** (pola `manual`/`tulisSb` di PR #61): jalur baru aktif hanya setelah AS yang mengenalnya ter-deploy.
   - Lakukan di luar jam ujian dan di awal minggu.
9. **Pengembalian.**
   - Matikan bendera, dan aplikasi otomatis kembali ke jalur AS karena Sheets tetap lengkap.
   - Antrean yang tersisa diproses AS seperti biasa.
   - Untuk modul yang Postgres-nya sudah memimpin, rekonsiliasi dijalankan dulu sebelum pengembalian.
10. **Pensiun endpoint lama.** Endpoint AS dihapus hanya bila memenuhi semua syarat:
    - `ops_log` menunjukkan 0 panggilan selama ≥4 minggu, termasuk satu masa ujian;
    - versi aplikasi minimum sudah dinaikkan (`waAdminVersiAppAtur`);
    - fungsi pengganti lulus uji paritas.

    **Jangan mematikan fungsi Apps Script sebelum pengganti tervalidasi.**
11. **Kriteria terima umum.**
    - p95 ujung-ke-ujung < 1 dtk untuk alur siswa saat ujian, dan < 2 dtk untuk layar staf yang dipindah.
    - 0 E102/503/504 pada jam ujian.
    - Antrean p95 < 60 dtk.
    - 0 butir antrean mati yang tidak ditangani > 24 jam.
    - Rekonsiliasi 0 selisih selama 2 minggu.

## 3. Putusan akhir

**1. Apakah Google Apps Script hambatan kinerja utama?**
**Ya, untuk jalur yang masih memakainya. Ada dua sebab, dan bukan hanya karena kodenya.**
- Apps Script memakai ±5.800 detik komputasi per hari untuk ±715 panggilan, rata-rata ±8 detik.
- Supabase memakai ±156 detik untuk ±6.200 panggilan, rata-rata 25 ms.
- Saat puncak ujian, platform Apps Script sendiri menolak atau terlambat menjawab (E102, 503, 504), bahkan untuk fungsi 0,1 detik.
- Postgres bukan hambatan.

**2. Fungsi lama mana yang paling lambat?**
- `waSiswaPencapaian` (rata-rata 30–56 dtk, terlama 268 dtk).
- `waStafTranskrip` (51–99 dtk), `waStafMasaAnalisisBuka` (76 dtk, terlama 204 dtk), `waStafMasaKesiapan` (81 dtk).
- `waStafDiskusiRombelTerapkan` (40 dtk), `waStafNilaiLegerTerapkan` (33 dtk), `waStafNilaiRekap` (24–34 dtk), `waStatusUjian` (20–26 dtk), `waStafRefVerifLinkPutus` (21–24 dtk), `waSiswaBeranda` (16–21 dtk).
- Yang paling berdampak bagi siswa: `waMulaiUjian` (10–25 dtk pada ±⅓ mulai ujian) dan `waSiswaPaktaCek` (tanpa jalur Supabase).
- `waSbAntrean` (40 dtk) bukan lambat, melainkan menunggu dengan sengaja.

**3. Apakah Google Sheets dipakai sebagai database transaksional?**
**Ya.**
- Ada 127 tab, ±6,2 juta sel (62% batas).
- Penulisan diserialkan dengan satu kunci skrip global, tanpa transaksi multi-tab, tanpa kunci asing, pencarian linear dan ID 8 karakter acak.
- Untuk modul Supabase-first pun, Sheets tetap tujuan akhir setiap tulis.

**4. Apakah database baru dimanfaatkan dengan baik?**
**Sebagian.**
- Sangat baik sebagai **lapisan baca cepat dan penampung tulis** (antrean): 187 RPC, RLS tertutup, 25 ms.
- Namun belum sebagai **sistem pencatatan**:
  - tabelnya salinan JSON per kunci;
  - logika berat (rapor, kelayakan, honor, pajak) masih di Apps Script;
  - skemanya belum ada di repositori;
  - belum ada jejak audit.

**5. Apakah ada dual write yang tidak perlu?**
**Ya, ada tiga bentuk.**
1. Apps Script menulis Sheets lalu langsung mengirim RPC salinan di dalam permintaan yang sama. Ini menambah waktu tunggu dan tumpang tindih dengan pemicu 10 menit.
2. Data Induk disalin ke tab e-learning tiap 15 menit di dalam Spreadsheet yang sama (Siswa vs WARGA BELAJAR, Rombel vs SIM ROMBEL, …), dihubungkan dengan nama, bukan ID. Ketidakcocokan rombel terbukti 3 kali dalam 8 hari.
3. Validasi ditulis dua kali (JS dan SQL).

Dual write Supabase → antrean → Sheets **perlu** selama Sheets tetap sumber utama.

**6. Apakah sinkronisasi menyebabkan permintaan tertunda?**
- **Untuk jalur antrean: tidak.** Pengguna tidak menunggu, tetapi ada jendela tidak sinkron p95 ≤65 detik.
- **Untuk jalur Apps Script: ya, sedikit.** Pengiriman salinan sesudah tulis (`bmSimpan_`, `spSimpan_`, `ssSimpan_`, `ulKirim_`, dll.) berjalan sebelum jawaban dikirim.
- **Secara tidak langsung: ya.** Pekerja antrean dan pemicu memakai slot eksekusi dan kunci global yang sama dengan permintaan pengguna.

**7. Apakah Redis akan meningkatkan kinerja secara berarti?**
**Tidak.** Database sudah cepat dan beban kecil. Hambatan ada di Apps Script/Sheets dan arsitektur cadangan, yang tidak bisa dipercepat Redis tanpa server tambahan. Lihat laporan 17 bagian 6.

**8. Fungsi mana yang dipindah lebih dulu?**
1. Fase 0: ukur dan amankan (telemetri, alasan cadangan, batas percobaan antrean, idempotensi keuangan, kunci webhook Midtrans, skema ke repo).
2. **Cek pakta integritas** dan **pengurangan cadangan `waMulaiUjian`/`waStatusUjian`** sebelum masa ujian berikutnya.
3. Rapor/pencapaian/transkrip/rekap di Postgres.
4. Kelola ujian staf.
5. Sisa keuangan, honor, absensi tutor, referral.

**9. Bisakah Apps Script dipertahankan untuk otomasi non-kritis?**
**Ya, dan sebaiknya begitu.** Apps Script tetap untuk:
- menulis/mengarsip ke Sheets dari antrean;
- PDF di Drive dan email;
- impor Excel/Dapodik;
- cadangan mingguan;
- rekonsiliasi gateway;
- webhook pembayaran (sampai dipindah ke Edge Function bila perlu).

Syaratnya: tidak lagi berada di jalur tunggu siswa saat ujian, dan kuota harian dipantau.

**10. Pendekatan migrasi paling aman?**
**Bertahap per modul dengan pola yang sudah terbukti di proyek ini:**
- Supabase-first;
- antrean idempoten ke Sheets;
- bendera aktivasi di salinan;
- Apps Script sebagai cadangan otomatis.

Setiap modul juga disertai cadangan, uji paritas, rekonsiliasi harian, kriteria terima terukur, dan pengembalian dengan mematikan bendera. Endpoint lama baru dipensiunkan setelah 0 panggilan selama ≥4 minggu termasuk satu masa ujian.
