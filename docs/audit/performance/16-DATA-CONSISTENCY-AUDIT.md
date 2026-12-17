# 16 — Audit Konsistensi Data

Semua pemeriksaan data dilakukan dengan kueri **baca saja** (Supabase `execute_sql` SELECT, Sheets `get_values`). Tidak ada data yang diubah.

**Label keyakinan**
- **Terbukti:** terlihat di data atau log.
- **Pasti dari kode:** perilaku yang jelas dari kode.
- **Mungkin:** jalur kode memungkinkan, tetapi belum terlihat terjadi.

## 1. Sumber kebenaran ganda

| Data | Sumber kebenaran | Salinan | Penghubung | Keyakinan |
|---|---|---|---|---|
| Hampir semua modul | Sheets | Supabase (`*_tampil`, `m_*`, `keu_*`, `uj_*`, `bl_*`) | sidik per tabel tiap 10 menit + antrean | pasti dari kode |
| Status ujian yang berlangsung | **Supabase** (`uj_status`) | Sheets (Percobaan Ujian, Hasil Ujian) lewat antrean | antrean `ujian_*` | pasti dari kode ("status di Supabase sudah benar") |
| Siswa | Sheets **WARGA BELAJAR** (Data Induk) **dan** Sheets **Siswa** (akun e-learning) | `m_wb`, `bl_siswa`, `private.siswa_kred` | **nama yang dinormalkan (`normNama_`) + tanggal lahir**, bukan ID tetap | pasti dari kode |
| Rombel, mapel, pengguna | Sheets **SIM ROMBEL/SIM MAPEL/SIM PENGGUNA** dan **Rombel/Mapel/Pengguna** | — | `sinkronSimSetara` (pemicu 15 menit, satu arah) | pasti dari kode |

**Bukti ketidakcocokan siswa (terbukti):**
- Log Galat 8–17 Des mencatat 3 kali `waStafAbsenWbCatat` menolak: *"… tercatat di rombel C10 menurut Data Induk, bukan A4"* (juga C12 vs A4, dan C10 vs C12).
- Rombel seorang siswa di data e-learning berbeda dengan Data Induk. Sistem menangkapnya dan meminta staf memilih, sehingga tidak ada kerusakan data. Namun ini bukti langsung bahwa dua representasi siswa bisa berbeda.

## 2. Catatan ganda

| Pemeriksaan | Hasil | Keyakinan |
|---|---|---|
| NISN ganda di antara WB aktif (`m_wb`, 131 baris) | 0 | terbukti |
| Nama (kunci) ganda di antara WB aktif | 0 | terbukti |
| Akun login siswa (`bl_siswa`, 119) tanpa pasangan Data Induk (nama kunci) | **1**: akun "Muhamad Febri Khoirudin" (C12); Data Induk "Muhammad Febri Khoirudin" (C12, aktif). Beda ejaan "Muhamad"/"Muhammad" | terbukti (Fase 0.8). Admin menyamakan ejaan di salah satu tab |
| ID transaksi ganda (`keu_transaksi`, 124) | 0 | terbukti |
| Transaksi kembar (tanggal, jenis, kategori, WB, jumlah, tagihan, uraian sama, tidak dibatalkan) | **0** sesudah ditinjau (Fase 0.8). Dua "pasang" kandidat (28 Nov: TRX-49B5336C & TRX-1C327A1E; 30 Nov: TRX-9EB067A5 & TRX-A57F33D0) ternyata berbeda **pihak terkait** (Yusup dan Caridi): dua tukang, masing-masing dibayar per periode | terbukti **sah**, bukan ganda. Pemeriksaan awal tidak memasukkan kolom pihak |
| Referral: WB dobel dari pendaftaran yang sudah ada di Data Induk | sudah diperbaiki (rilis sebelumnya: `rlWbAda_`) | — |

## 3. Dual write dan sinkronisasi tertunda

1. **Tulis-lalu-salin di Apps Script (pola 4, laporan 13).**
   - Spreadsheet ditulis dulu, lalu RPC salinan dikirim.
   - Bila RPC gagal, salinan Supabase tertinggal sampai pemicu berikutnya (≤10 menit), atau sampai salinan ditandai basi.
   - Akibatnya **data basi terbatas**, bukan rusak. Aplikasi memakai `{lama:true}` saat salinan basi.
2. **Supabase-first lalu antrean (pola 3).**
   - Supabase menunjukkan perubahan seketika. Spreadsheet menyusul: median 5–19 detik, p95 sampai 65 detik, maksimum 133 detik.
   - Selama jendela itu, fungsi Apps Script yang membaca Spreadsheet melihat data lama.
3. **Di dalam Sheets sendiri.** Data Induk disalin ke tab e-learning tiap 15 menit, dan itu pun hanya bila kunci skrip kosong.

**Kesegaran saat audit (terbukti):** salinan `keu tampil`, `ind tampil` dan `nl tampil` berumur 0,5–10 menit.

## 4. Kondisi balapan

| Lokasi | Masalah | Keyakinan |
|---|---|---|
| Webhook Midtrans pendaftaran (`refWebhook_`, `Referral.gs:422`) | Cek `STATUS BAYAR` lalu tulis Lunas + `rfCatatBayar_` + `rfSelesaikan_` **tanpa `LockService`**. Notifikasi ganda/ulang dari Midtrans yang datang bersamaan bisa sama-sama lolos pemeriksaan, sehingga transaksi kas tercatat dua kali. Jalur DOKU (`gwSelesai_`) sudah memakai kunci + cek invoice di TRANSAKSI | **mungkin** |
| Sewa antrean vs lama pekerja | `bl_antrean_ambil` menganggap butir bebas lagi 3 menit sesudah diambil, sedangkan `waSbAntrean` boleh berjalan 4 menit dan `bljPemicu` juga memanggil `bljAntreanProses_`. Butir yang diproses lebih dari 3 menit bisa diambil pekerja kedua. Pencegah dobel antar pekerja memakai bendera CacheService (cek-lalu-pasang, tidak atomik) | mungkin |
| Pemicu vs tulis baru (Data Induk) | sudah dilindungi `ind_tulis` + `p_awal` (PR #61) | ditangani |
| Penghitung kinerja | baca-ubah-tulis CacheService tanpa kunci; hanya memengaruhi statistik | pasti dari kode, dampak rendah |
| Penulisan Spreadsheet | hampir semua tulis memakai **satu kunci skrip global**: aman terhadap balapan, tetapi menjadi titik antre (laporan 12) | pasti dari kode |

## 5. Kegagalan sebagian dan batas transaksi

**Supabase.** Setiap RPC adalah satu transaksi Postgres, jadi aman.

**Penerapan ke Sheets (Apps Script)** tidak transaksional. Contoh langkah berurutan tanpa pemulihan:

| Alur | Langkah | Bila gagal di tengah |
|---|---|---|
| `waStafRefVerifLinkPutus` | WB baru/dipakai ulang → tagihan → transaksi → PDF Drive → email → status | WB/tagihan bisa ada tanpa email/status; pengguna melihat galat, mengulang, lalu **bergantung pada pemeriksaan "sudah ada"** |
| `refWebhook_` | status Lunas → catat kas (`rfCatatBayarAman_` menelan galat ke Log Aktivitas) → selesaikan | status Lunas tanpa transaksi kas; ada pemulih `rfPulihkanKas_` |
| Penangan antrean `its*` (PR #61) | penangan menangkap galatnya sendiri, mencatat, menandai basi, **lalu butir ditandai selesai** | **perubahan yang sudah dikonfirmasi "Tersimpan" ke pengguna bisa hilang.** Hanya tercatat di Log Galat/Log Aktivitas (GAGAL), sementara salinan dihitung ulang dari Sheets. Pengguna tidak diberi tahu |
| Penangan antrean yang melempar galat (mis. `nsbInput_` "Staf tidak ditemukan / tidak aktif") | butir **tidak** ditandai selesai | diulang tiap 3 menit **tanpa batas** (butir beracun), sementara Log Galat terisi berulang |

## 6. Idempotensi

| Operasi | Idempoten? | Bukti |
|---|---|---|
| Jawaban siswa → Sheets | ya (upsert berdasarkan materi+nama) | `bljSalinJawaban_` |
| Absensi siswa → Sheets | ya (cek smt/n/nama) | `bljSalinAbsensi_` |
| Absensi harian → Sheets | ya (upsert tanggal+WB) | `ahsTerapkan_` |
| Buka sesi | ya (ID) | `iksBukaSalin_` |
| Data Induk baris baru (PR #61) | ya (`_idBaru`) | `indSimpanInti_` |
| Putusan pendaftaran mandiri (PR #61) | ya (`sudah`) | `pdmPutusInti_` |
| Pembayaran DOKU | ya (kunci + cek invoice) | `gwSelesai_` |
| **Transaksi keuangan baru (SB)** | **tidak**: ID acak baru tiap panggilan, tanpa kunci dari klien | `keu_trx_tulis`: `'TRX-' \|\| md5(random()…)` |
| **Semua tulis lewat Apps Script** | **tidak** secara umum: bila jawaban tidak sampai (E105), aplikasi hanya memperingatkan agar memeriksa dulu sebelum mengulang | `api.dart` E105; Log Galat mencatat E105 pada `waAdminBroadcastKirim`, `waMulaiUjian`, `waStafProfilAkun`, dll. |
| Log masuk (`masuk`) | tidak, tetapi dampaknya hanya baris log ganda | `catat_` |

**Risiko transaksi keuangan ganda:**
- Kemungkinannya nyata bila koneksi putus sesudah server menyimpan dan staf menekan simpan lagi.
- Dua pasang kandidat kembar di bagian 2 ternyata sah (pihak berbeda), jadi belum ada bukti kejadian. Risiko ini ditutup di Fase 0.6 (kunci idempoten).

## 7. Jejak audit

| Ada | Tidak ada |
|---|---|
| Log Aktivitas (18,5k baris): waktu, peran, kelas, nama, aksi, detail ≤300 huruf, OK/GAGAL | **nilai sebelum/sesudah** untuk perubahan nilai, transaksi, tagihan dan Data Induk |
| Kolom pencatat di TRANSAKSI/TAGIHAN (DICATAT OLEH/PADA, DIUBAH, DIPUTUS OLEH) | jejak audit di Supabase (tabel `audit` atau pemicu riwayat) |
| Riwayat versi Google Sheets + cadangan mingguan (8 salinan) | identitas pelaku yang tidak bisa dipalsukan untuk penangan antrean: `oleh`/`peran` dibawa sebagai data JSON |
| Log Galat (galat server, aplikasi, pemicu) | catatan alasan `{lama:true}` |

## 8. Area perhatian khusus

| Area | Status | Risiko utama |
|---|---|---|
| Transaksi keuangan | campuran SB/AS; cermin `keu_transaksi` lengkap (124) | tanpa idempotensi (SB dan AS); webhook Midtrans tanpa kunci; 0 kembar (kandidat ternyata sah). Ditutup di Fase 0.6/0.7 |
| Absensi | SB-first dengan dedupe; absensi tutor AS | rombel e-learning ≠ Data Induk (3 kejadian dalam 8 hari) |
| Nilai | input SB → antrean; leger/impor AS | butir antrean beracun bila staf nonaktif (`nsbInput_` melempar galat → diulang tanpa batas) |
| Hasil ujian | Supabase memimpin selama ujian | jendela sinkron p95 65 dtk; bila antrean macet, Sheets (rapor, kelayakan) tertinggal |
