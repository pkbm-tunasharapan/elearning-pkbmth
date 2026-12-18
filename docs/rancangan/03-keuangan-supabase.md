# Rancangan 03: Keuangan ke Supabase

Status: **disetujui 18 Des 2026** (keenam keputusan §7). Pelaksanaan 03a: §8.

## 1. Tujuan

- Supabase menjadi sumber utama data keuangan inti: **TRANSAKSI**, **TAGIHAN**, **KERINGANAN TAGIHAN**,
  **KATEGORI KEUANGAN**, dan **TAGIHAN TRANSFER** (bukti transfer siswa). Sheet menjadi salinan.
- Caranya sama dengan Rancangan 02–02d (mesin IN2): lembar tiruan menerjemahkan tulisan Apps Script menjadi operasi
  Supabase. Akibatnya **fungsi keuangan yang ada tidak perlu ditulis ulang** dan alurnya tetap sama: notifikasi,
  kwitansi, pajak, aktivasi QR, referral, dan webhook pembayaran.
- Semua yang berurusan dengan penyimpanan tetap di Google: berkas bukti (foto transfer, nota) tetap di Drive
  (`TH_KEU_FOLDER`), dan kolom BUKTI hanya menyimpan tautan atau ID berkas.

## 2. Kondisi sekarang (hasil pemeriksaan 18 Des 2026)

**Isi data**

| Tab | Kolom | Isi |
|---|---|---|
| TRANSAKSI | 30 kolom: ID TRANSAKSI … TAHUN PELAJARAN, DICATAT OLEH/PADA, TAGIHAN, AKUN KAS, AKUN TUJUAN, 9 kolom pajak (DPP … NTPN), PENGGUNA | 131 baris (12 Nov–18 Des 2026): 114 Disetujui, 17 Dibatalkan; ID unik |
| TAGIHAN | 12 kolom (ID TAGIHAN … DIBUAT PADA) | 24 baris |
| KERINGANAN TAGIHAN | ID, TAGIHAN, WARGA BELAJAR, JUMLAH, ALASAN, DICATAT OLEH, DICATAT PADA | 1 baris |
| KATEGORI KEUANGAN | KODE, NAMA, JENIS | 22 baris |
| TAGIHAN TRANSFER | 14 kolom (ID … ID TRANSAKSI) | 37 baris |

Semua data berasal dari semester berjalan (2026/2027 Ganjil), jadi belum ada yang perlu diarsipkan.

**Yang sudah ada di Supabase (K1/K2/K3, sejak v1.105)**

- **K1, cermin:** `keu_wb`, `keu_tagihan`, `keu_transaksi`, `keu_keringanan` disalin utuh dari Sheet (`keu_cermin_set`)
  setiap kali isinya berubah. Kesamaan hitungan dengan Apps Script diuji harian (`keu_paritas`).
- **K2, tampilan jadi:** `keu_tampil` berisi Tagihan Saya, daftar dan rincian tagihan, buku pajak, akun kas, arus, honor,
  dan VA. Semuanya dihitung Apps Script lalu disalin. Aplikasi membacanya lewat RPC (`keu_tagihan_saya`,
  `keu_trx_daftar`, …) selama salinannya segar, dan kembali ke Apps Script bila tidak.
- **K3, antrean tulis:** aplikasi staf menulis lewat `keu_tulis`/`keu_trx_tulis` (dengan kunci idempoten Fase 0).
  Supabase hanya mencatat ke `keu_antrean`, lalu Apps Script menerapkannya ke Sheet dengan fungsi yang sama
  (`ksbTerapkan_`). Isi antrean sampai sekarang: 6 bayar, 12 terima transfer, 1 tolak transfer, semuanya selesai.

Artinya Supabase sudah **melayani baca dan menerima tulis**, tetapi Sheet masih sumber kebenaran: transaksi baru
dianggap sah setelah masuk Sheet.

**Kode**

- Semua penulis keuangan membaca dan menulis lewat `absBaca_(KEU.TAB_…)` → `t.sh.appendRow / getRange().setValue(s) /
  deleteRow`. Jalur ini sudah dibelokkan ke lembar tiruan IN2 bila jenisnya utama. Tidak ada `getSheetByName` langsung
  untuk tab ini.
- Penulis TRANSAKSI (21 fungsi): catat/ubah/batal transaksi, bayar tagihan, putus bukti transfer, putus pengeluaran,
  mutasi kas, atur akun, pajak (pungut/setor), honor (bayar/batal), VA Custom, gateway (Midtrans/DOKU), aktivasi QR,
  dan referral (pengembalian).
- Penulis TAGIHAN: simpan/aktif/hapus tagihan, templat unggah, biaya standar, syarat bayar, bayar prioritas (uang
  muka), aktivasi QR, VA Custom, dan referral link.
- `keuTrxTab_` menambah kolom pajak/akun ke Sheet bila belum ada. Di lembar tiruan semua kolom sudah ada, jadi langkah
  itu tidak berbuat apa-apa.
- Hapus baris hanya terjadi di TAGIHAN (`waStafTagihanHapus`). Transaksi tidak pernah dihapus; pembatalan mengubah
  STATUS menjadi Dibatalkan.
- Arsip semester (`Arsip.gs`) belum mencakup tab keuangan.

## 3. Bentuk data di Supabase

Lima tabel baru dengan pola yang sama seperti 02–02d: RLS hidup, tertutup untuk anon/authenticated, hanya diakses
lewat RPC `induk2_*`, dan setiap perubahan dicatat di `induk2_riwayat`.

| Tabel | Kunci | Aturan yang dijaga database |
|---|---|---|
| `keu_trx` | `id` (ID TRANSAKSI) | jenis ∈ Pemasukan/Pengeluaran; jumlah ≥ 0; status ∈ Menunggu/Disetujui/Ditolak/Dibatalkan; tanggal `YYYY-MM-DD`; **tidak boleh dihapus** (keputusan 2) |
| `keu_tag` | `id` (ID TAGIHAN) | sasaran ∈ Semua/Program/Rombel/Siswa; jumlah ≥ 0 |
| `keu_ker` | `id` | jumlah > 0; tagihan harus ada (FK ke `keu_tag`, `on update cascade`) |
| `keu_kat` | `kode` | jenis ∈ Pemasukan/Pengeluaran/''; kode tidak boleh diubah bila sudah dipakai transaksi |
| `keu_tf` | `id` | status ∈ Menunggu/Diterima/Ditolak |

- Nama `keu_trx`/`keu_tag`/… sengaja berbeda dari tabel cermin K1 (`keu_transaksi`, `keu_tagihan`) supaya K1/K2/K3
  tetap berjalan tanpa diubah selama masa peralihan (keputusan 4).
- Kolom pajak dan kolom yang jarang dipakai disimpan sebagai kolom biasa, bukan JSON, agar mudah dihitung di SQL nanti.
- Waktu (DICATAT PADA, DIPROSES PADA, TANGGAL KEPUTUSAN) disimpan **lengkap sampai detik**. Pada 02d, DIUBAH PADA
  kehilangan detik saat disalin; untuk keuangan hal ini diperbaiki di mesin (format waktu dengan detik).
- Riwayat keuangan memakai jejak yang sama (`induk2_riwayat`, nilai lama dan baru per baris). Ini menjadi buku audit:
  siapa mengubah apa dan kapan.

## 4. Cara kerja

1. **Tulis.** Fungsi keuangan berjalan seperti biasa. Lembar tiruan mengumpulkan semua tulisan satu panggilan
   (misalnya bayar tagihan = baris TRANSAKSI + status TAGIHAN TRANSFER) lalu mengirimnya **sekaligus dan atomik**
   (`induk2_tulis_utuh`) di akhir fungsi (keputusan 3). Bila Supabase menolak, tidak ada yang tersimpan dan staf
   melihat pesan galat. Bila berkas bukti sudah terunggah ke Drive, berkas itu tertinggal tanpa transaksi; ini dicatat
   di Log Galat.
2. **Baca.** `absBaca_` mengambil data dari Supabase (`induk2_semua`). Bila Supabase tidak terjangkau, keuangan menjadi
   **hanya-baca** dari salinan Sheet, sama seperti data induk.
3. **Salinan ke Sheet.** Sheet disalin ulang dari Supabase saat berubah, termasuk deteksi bila ada yang menyunting Sheet
   langsung (dilaporkan, tidak ditimpa diam-diam).
4. **Paritas.** `in2Uji` dan uji harian membandingkan Supabase dengan Sheet per tab. Sakelar per jenis baru dihidupkan
   setelah selisih 0.
5. **K1/K2/K3 tetap jalan.** Cermin K1 tetap diisi dari `absBaca_`, yang setelah sakelar membaca Supabase, jadi isinya
   sama. Tampilan K2 dan antrean K3 tidak berubah. Uji kesamaan K1 (`keu_paritas`) menjadi pengaman tambahan.
6. **Webhook pembayaran** (Midtrans/DOKU) tetap diterima Apps Script dengan kunci yang sudah ada (Fase 0). Tulisannya
   masuk Supabase lewat lembar tiruan yang sama.

## 5. Tahapan

| Tahap | Isi | Catatan |
|---|---|---|
| **03a** (usulan ini) | 5 tab inti di atas | satu PR; sakelar per jenis |
| 03b | REKAP HONOR, PEMBAYARAN HONOR, KWITANSI (nomor urut atomik), VA CUSTOM, GATEWAY ORDER, DISPENSASI BAYAR UJIAN, BIAYA STANDAR, AKTIVASI QR | rancangan terpisah setelah 03a stabil |
| 03c | Pensiun K1/K2/K3: RPC aplikasi membaca `keu_trx`/`keu_tag` langsung; `keu_tulis` menulis langsung (bukan antrean); `keu_cermin_set` dihapus | baru setelah 03a+03b berjalan beberapa hari tanpa selisih |
| 04 | Referral (REFERRAL *) dan pendaftaran | sesuai peta migrasi |

Urutan pelaksanaan 03a:

1. SQL (`supabase/rancangan/07_keu03a.sql`): tabel, pemicu jejak, larangan hapus transaksi, perluasan `induk2_tabel`,
   `urut`, `pesan`, dan `semua`. Diuji dulu dengan pola *begin … rollback* sebelum diterapkan.
2. Apps Script: jenis baru di `IndukDua.gs` (`trx`, `tag`, `ker`, `kat`, `tf`), pembungkus tunda/kirim per fungsi
   keuangan, dan format waktu dengan detik.
3. Tes `tool/tes_backend.js`: bayar, transfer diterima/ditolak, batal, ubah, hapus tagihan, dan atomik gagal.
4. PR → merge → `in2Uji` → paritas → sakelar dihidupkan per jenis, mulai dari KATEGORI, lalu TAGIHAN/KERINGANAN,
   lalu TRANSFER, terakhir TRANSAKSI.

## 6. Tidak termasuk

- Berkas bukti dan PDF (kwitansi, slip honor) tetap di Google (Drive dan Apps Script).
- Tidak ada perubahan aplikasi Flutter. Aplikasi tetap memakai RPC K2/K3 yang sama, jadi versi aplikasi tidak naik.
- Arsip semester keuangan dirancang sendiri (lihat keputusan 5). Belum diperlukan karena semua data masih semester
  berjalan.
- Penegakan izin per fitur di dalam RPC Supabase (tetap diperiksa Apps Script seperti sekarang).

## 7. Keputusan yang diminta

1. **Lingkup 03a** cukup lima tab inti (TRANSAKSI, TAGIHAN, KERINGANAN, KATEGORI, TAGIHAN TRANSFER), sedangkan honor,
   kwitansi, VA, gateway, dan lainnya masuk 03b?
2. **Transaksi tidak boleh dihapus** di database (hanya dibatalkan lewat STATUS), dan setiap perubahan tercatat di
   riwayat?
3. **Atomik per fungsi:** semua tulisan satu fungsi keuangan dikirim sekaligus di akhir, dan gagal satu berarti gagal
   semua?
4. **K1/K2/K3 dibiarkan berjalan** selama 03a dan 03b, lalu dipensiunkan di 03c?
5. **Arsip semester keuangan (prinsip):** saat semester ditutup, transaksi semester itu disalin ke spreadsheet arsip dan
   dihapus dari Supabase. Pengecualiannya tagihan yang **belum lunas** beserta pembayarannya, yang tetap di Supabase
   sampai lunas atau dinonaktifkan. Arsip hanya dibaca. Rinciannya dibuat sebagai rancangan tersendiri sebelum akhir
   semester.
6. Seperti sebelumnya: **satu PR**, dan sakelar dihidupkan per jenis setelah selisih 0?

## 8. Pelaksanaan 03a (catatan)

**Supabase** (`supabase/rancangan/07_keu03a.sql`, migrasi `rancangan03a_keu`, diterapkan 18 Des 2026 setelah uji *begin … rollback*)

- Tabel `keu_kat`, `keu_tag`, `keu_ker` (FK ke `keu_tag`), `keu_tf`, `keu_trx`. Kolom angka `numeric` (kosong = NULL).
- Kolom `urut` (urutan baris Sheet, tetap saat baris diubah) dipakai `induk2_semua` agar salinan Sheet berurutan sama.
- Penjaga:
  - transaksi tidak bisa dihapus;
  - status Dibatalkan/Ditolak (transaksi) dan Diterima/Ditolak (transfer) tidak bisa berubah lagi. Bila dua petugas
    memutus pengajuan yang sama, kiriman kedua ditolak utuh, jadi transaksi gandanya juga tidak tersimpan.
- Hanya boleh satu pengajuan transfer berstatus Menunggu per siswa per tagihan (indeks unik `keu_tf_menunggu`, migrasi
  `rancangan03a_keu_tf_menunggu`). Pemeriksaan ulang di dalam kunci Apps Script membaca tabel maya yang sudah dimuat,
  jadi penjaga yang sebenarnya ada di database.
- Jenis transaksi ternyata juga **Mutasi** (pemindahan kas), jadi pemeriksaan `jenis` menerimanya.
- `induk2_semua(p_rahasia, p_jenis)`: parameter kedua opsional. Panggilan lama tetap berjalan.
- Jejak `induk2_riwayat` untuk kelima tabel.

**Apps Script**

- `IndukDua.gs`:
  - jenis `kat`, `tag`, `ker`, `tf`, `trx`;
  - normalisasi `desimal` (angka uang/tarif, membaca "Rp 1.500.000" / "2,5" seperti `keuAngka_`), `tanggal`, dan
    `waktu` (sampai detik);
  - data induk dan keuangan dimuat terpisah (`in2Muat_` per kelompok);
  - salinan Sheet per tab: hanya tab yang berubah yang ditulis ulang;
  - `in2KeuAtomik_`: antrean keuangan terpisah dari antrean data induk; tabel maya keuangan yang memuat tulisan belum
    terkirim tidak dibuang oleh `absLupakan_`.
- `ApiFlutter.gs` `doPost`: setiap fungsi tulis aplikasi, webhook Midtrans, dan notifikasi DOKU dibungkus
  `in2KeuAtomik_`.
- `KeuSupabase.gs` `ksbAntrean_`: setiap butir antrean K3 dikirim sendiri-sendiri. Butir yang gagal tidak ikut
  tersimpan; butir lain tetap.
- Di luar fungsi aplikasi (pemicu, editor), tulisan langsung terkirim per baris seperti data induk.
- Sebelum sakelar dihidupkan tidak ada yang berubah: keuangan masih dibaca dan ditulis di Sheet, hanya disalin
  (bayangan) ke Supabase oleh pemicu dan diuji kesamaannya.

**Catatan risiko**

- Tulisan dikirim di akhir fungsi, setelah kunci `LockService` dilepas. Celah singkat ini dijaga oleh:
  - kunci idempoten (Fase 0) untuk catat/bayar;
  - penjaga status di Supabase (putus ganda ditolak);
  - pembayaran online (`gwSelesai_`): transaksi dikirim ke Supabase **di dalam kunci**, sebelum GATEWAY ORDER ditandai
    Lunas (`in2KeuSimpanSekarang_`). Bila gagal, pesanan tetap Menunggu dan bisa diproses ulang.
- Sampai 03b, tab yang belum pindah (GATEWAY ORDER, VA CUSTOM, AKTIVASI QR, honor, KWITANSI, REFERRAL) tetap ditulis
  langsung ke Sheet. Bila kiriman keuangan di akhir fungsi gagal, tab itu bisa sudah berubah tanpa transaksinya.
  Kejadian ini tercatat di Log Galat untuk diperiksa.
- Bila kiriman ditolak setelah berkas bukti terunggah ke Drive, berkas itu tertinggal. Notifikasi yang sudah terkirim
  juga tidak bisa ditarik. Keduanya tercatat di Log Galat (`in2KirimOp_`).

**Sakelar** (setelah merge dan `in2Uji` dengan selisih 0): `private.konfig 'induk2_sumber_tabel'` ditambah
`kat,tag,ker,tf,trx`.
