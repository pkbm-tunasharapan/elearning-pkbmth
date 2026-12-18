# Rancangan 03b: Keuangan lanjutan ke Supabase

Status: **disetujui 18 Des 2026** (keenam keputusan §7). Pelaksanaan: §8.

## 1. Tujuan

- Menyelesaikan pemindahan keuangan yang dimulai di 03a. Sembilan tab sisanya pindah ke Supabase sebagai sumber utama
  dan Sheet menjadi salinan: honor, kwitansi, slip honor, VA Custom, pesanan pembayaran online, aktivasi QR, biaya
  standar, dan dispensasi bayar ujian.
- Setelah 03b, satu pembayaran (misalnya pembayaran online yang lunas) tersimpan **dalam satu kiriman atomik**: pesanan,
  transaksi, VA, dan aktivasi QR sekaligus. Celah "Sheet sudah berubah tetapi transaksi gagal" yang dicatat di 03a §8
  tertutup.
- Berkas tetap di Google: bukti bayar honor, PDF kwitansi, dan slip honor.

## 2. Kondisi sekarang (hasil pemeriksaan 18 Des 2026)

**Status 03a:** sakelar hidup sejak 08:57 WIB. Paritas 215/215 cocok. **Belum ada penulisan keuangan sungguhan sejak
itu**, jadi kiriman atomik di produksi belum terbukti (lihat keputusan 6).

**Isi data**

| Tab | Kunci | Isi | Cara dibaca/ditulis sekarang |
|---|---|---|---|
| REKAP HONOR | ID REKAP | 6 | `absBaca_` (12 tempat) |
| PEMBAYARAN HONOR | ID BAYAR | 0 | `absBaca_` |
| SLIP HONOR | NOMOR | tab belum ada | `absBaca_` (dibuat saat slip pertama) |
| KWITANSI | NOMOR (+ ID TRANSAKSI unik) | 27 | `absBaca_` |
| VA CUSTOM | ID VA | 0 | `absBaca_` |
| GATEWAY ORDER | INVOICE | 3 | **langsung** `getSheetByName` (`gwTab_`/`gwBaca_`/`gwTambah_`/`gwUbah_`) |
| AKTIVASI QR | ID WB | 37 | `absBaca_` |
| BIAYA STANDAR | **tidak ada** (kolom KUNCI kosong kecuali jenis UJIAN) | ±136 (127 penanda LAMA, sisanya DAF/DIK) | `absBaca_` |
| DISPENSASI BAYAR UJIAN | ID | 0 | **lewat** `muBaca_`/`muTab_` (`bcSheet_`) |

**Temuan penting**

- **Nomor kwitansi** (`KW-M/2026/0001`, `KW-K/…`) dan **nomor slip honor** dihitung dari nomor terbesar di tab, per
  tahun. Ada dua masalah setelah pindah:
  1. Dua petugas yang mencetak bersamaan bisa mendapat nomor yang sama, karena pemeriksaan di dalam kunci membaca
     tabel maya yang sudah dimuat.
  2. Arsip semester akan mengeluarkan baris semester lalu dari Supabase, sehingga urutan bisa mulai lagi dari 1 di
     tahun yang sama.
- **GATEWAY ORDER** dan **DISPENSASI** tidak lewat `absBaca_`, jadi kaitan ke lembar tiruan harus dipasang di `gwTab_`
  dan `muTab_`/`muBaca_`, seperti `getSheetMentah_` untuk Pengguna di 02c.
- `gwSelesai_` (03a) sudah menyimpan transaksi di dalam kunci sebelum pesanan ditandai Lunas. Setelah GATEWAY ORDER
  pindah, keduanya masuk **satu kiriman**.
- Pengaturan yang disimpan di Script Properties (aturan honor, biaya standar, pajak, akun kas, tagihan aktivasi QR)
  bukan tab, jadi **tidak termasuk** 03b.

## 3. Bentuk data di Supabase

Polanya sama dengan 03a: RLS hidup, akses hanya lewat RPC `induk2_*`, setiap perubahan dicatat di `induk2_riwayat`, dan
kolom `urut` menjaga urutan baris di Sheet.

| Tabel | Kunci | Penjaga |
|---|---|---|
| `keu_hon` (REKAP HONOR) | id | status ∈ status honor yang dipakai sekarang |
| `keu_hon_bayar` | id | jumlah ≥ 0 (tanpa FK ke rekap, lihat §8) |
| `keu_kw` (KWITANSI) | nomor | **unik `id_transaksi`**; nomor berbentuk `KW-[MK]/tttt/nnnn` |
| `keu_slip` (SLIP HONOR) | nomor | unik (id_rekap, kode) |
| `keu_va` (VA CUSTOM) | id | status ∈ status VA |
| `keu_gw` (GATEWAY ORDER) | invoice | status Lunas tidak bisa kembali ke Menunggu |
| `keu_aqr` (AKTIVASI QR) | id_wb | — |
| `keu_bs` (BIAYA STANDAR) | **kunci turunan** `JENIS\|ID WB` (atau `UJIAN\|KUNCI`) | — |
| `keu_dis` (DISPENSASI BAYAR UJIAN) | id | — |

**Nomor urut** (keputusan 2): tabel `keu_nomor(awalan, terakhir)` dinaikkan oleh pemicu setiap kali kwitansi/slip
dibuat, dan tidak ikut terarsip. Apps Script menghitung nomor baru dari nilai terbesar di antara tabel maya dan
`keu_nomor`. Indeks unik pada nomor menjadi penjaga terakhir: dua petugas mencetak bersamaan, maka yang kedua ditolak
utuh dan cukup mencetak ulang.

## 4. Cara kerja

1. Sembilan jenis baru di `IndukDua.gs`, dalam kelompok keuangan (dimuat bersama `kat`/`tag`/`ker`/`tf`/`trx`).
2. `gwTab_` dan `muTab_`/`muBaca_` (khusus DISPENSASI BAYAR UJIAN) mengembalikan lembar tiruan bila jenisnya utama.
   Pembaca dan penulis lain tidak berubah.
3. Kirim sekaligus tetap seperti 03a (`in2KeuAtomik_`). `gwSelesai_` mengirim antrean **setelah** pesanan ditandai
   Lunas, masih di dalam kunci, sehingga pesanan, transaksi, VA, dan QR tersimpan dalam satu kiriman.
4. Salinan ke Sheet, paritas, dan sakelar per jenis sama dengan 03a.
5. Tampilan jadi K2 (honor, VA) tetap dihitung Apps Script dari tabel maya sampai 03c.

## 5. Tahapan

1. SQL `supabase/rancangan/08_keu03b.sql`, diuji dulu dengan *begin … rollback*.
2. Apps Script: jenis baru, kaitan `gwTab_`/`muTab_`, nomor kwitansi/slip memakai `keu_nomor`, dan urutan kirim di
   `gwSelesai_`.
3. Tes: nomor kwitansi bersamaan, pembayaran online lunas dalam satu kiriman, bayar honor, VA Custom, aktivasi QR, dan
   biaya standar dengan kunci turunan.
4. PR, merge, `in2Uji`, paritas, lalu sakelar per jenis. Usulan urutan: AQR dan BS lebih dulu (paling sering berubah
   otomatis), lalu KW/slip, lalu honor, lalu VA/GW.

## 6. Tidak termasuk

- REFERRAL * dan pendaftaran (Rancangan 04).
- Pengaturan di Script Properties (aturan honor, biaya standar, pajak, akun kas).
- Pensiun K1/K2/K3 (03c).
- PDF dan berkas Drive.

## 7. Keputusan yang diminta

1. **Lingkup:** kesembilan tab dalam satu PR, dengan sakelar per jenis? Alternatifnya dua PR: (a) pembayaran = GW, VA,
   AQR, KW; (b) honor, slip, BS, DIS.
2. **Nomor kwitansi/slip** memakai tabel `keu_nomor` yang tidak ikut terarsip, ditambah indeks unik. Bila dua petugas
   mencetak bersamaan, yang kedua mendapat pesan "coba cetak lagi".
3. **BIAYA STANDAR** memakai kunci turunan `JENIS|ID WB` (jenis UJIAN: `UJIAN|KUNCI`) tanpa menambah kolom ID di
   Sheet?
4. **Pembayaran online** (`gwSelesai_`): pesanan Lunas, transaksi, VA, dan QR masuk satu kiriman di dalam kunci. Bila
   gagal, pesanan tetap Menunggu dan diproses ulang oleh pengecekan berikutnya.
5. **DISPENSASI BAYAR UJIAN** (0 baris, dibaca lewat jalur Masa Ujian) ikut 03b, atau ditunda ke rancangan masa ujian?
6. **Waktu:** pelaksanaan mulai sekarang, tetapi sakelar 03b baru dihidupkan setelah 03a terbukti dengan transaksi
   nyata (minimal satu bayar/verifikasi transfer tanpa galat).

## 8. Pelaksanaan (18 Des 2026)

**Supabase** (migrasi `rancangan03b_keu`, berkas `supabase/rancangan/08_keu03b.sql`)

- Sembilan tabel `keu_hon`, `keu_hon_bayar`, `keu_slip`, `keu_kw`, `keu_va`, `keu_gw`, `keu_aqr`, `keu_bs`, `keu_dis`. Semuanya:
  - RLS hidup dan tertutup untuk anon/authenticated;
  - kolom `urut` dan jejak `induk2_riwayat`;
  - didaftarkan di `induk2_tabel` dan `induk2_urut` (26 jenis).
- `keu_nomor(awalan, terakhir)` dinaikkan pemicu setiap kwitansi/slip tersimpan. Nilainya tidak turun walau barisnya dihapus
  (arsip). `induk2_semua` mengirimnya sebagai `_nomor` bila kwitansi/slip ikut diminta.
- Penjaga yang ditolak Supabase, termasuk pesannya:
  - Nomor kwitansi/slip yang sudah dipakai transaksi/rekap lain: "Kwitansi nomor … sudah dipakai. Cetak lagi untuk mendapat
    nomor baru."
  - Satu kwitansi per transaksi dan satu slip per rekap (indeks unik).
  - Pesanan gateway yang sudah Lunas tidak bisa berubah status atau ID transaksinya.
- `keu_bs` memakai kunci turunan dengan pemeriksaan `keu_bs_kunci`: `id = JENIS|KUNCI`, atau `JENIS|ID WB` bila KUNCI kosong.
- `keu_hon_bayar.rekap` **tanpa FK** ke `keu_hon`. Pembayaran selalu dibuat dari rekap yang ada, dan FK akan menghalangi
  pengarsipan rekap per semester.
- Uji *begin … rollback* lolos untuk: kwitansi timpa/ganda, nomor tetap setelah baris dihapus, slip, gateway Lunas ganda dalam
  kiriman utuh (transaksinya ikut batal), dan kunci biaya standar.

**Apps Script**

- `IndukDua.gs`: sembilan jenis baru masuk kelompok keuangan (`IN2.KEU`), dengan jenis kolom berikut:
  - `bulan` (yyyy-MM);
  - `waktu` untuk kolom yang ditulis `absWaktu_`;
  - kolom waktu GATEWAY ORDER tetap teks karena formatnya `yyyy-MM-dd HH:mm`.
  
  Perubahan lain di `IndukDua.gs`:
  - Kunci turunan sekarang mendukung `cadangan` (KUNCI kosong → ID WB).
  - `in2Data_` menganggap tab yang belum pernah dibuat (SLIP HONOR) sebagai tabel kosong.
- Kaitan lembar tiruan:
  - `gwTab_` (GATEWAY ORDER);
  - `muTab_` (DISPENSASI BAYAR UJIAN);
  - tab lain sudah lewat `absBaca_`.
- **Kunci = baca segar + simpan sekaligus.** Ini menutup risiko 03a "pemeriksaan ulang di dalam kunci membaca tabel maya lama,
  dan tulisan baru terkirim setelah kunci dilepas":
  - `in2KeuDalamKunci_` (dipakai `gwSelesai_`, `kwTerbitkanInti_`, slip honor):
    1. mengirim tulisan yang masih antre;
    2. membuang tabel maya keuangan sehingga data dibaca ulang dari Supabase;
    3. mengirim semua tulisan bagian itu dalam satu kiriman sebelum kunci dilepas.
  - `in2KunciMulai_` / `in2KunciGagal_` / `in2KunciSelesai_` melakukan hal yang sama untuk bagian berkunci lain, tanpa mengubah
    isinya: hitung, bayar, dan batal honor; mutasi kas; pengajuan pengembalian referral; batal VA Custom; aktivasi QR (5 bagian);
    biaya standar; gabung Data Induk ganda.
  - Bagian berkunci di dalam bagian berkunci lain ikut bagian luar.
- **Pembayaran online** (`gwSelesai_` → `gwSelesaiInti_`): pesanan Lunas, transaksi, VA, dan aktivasi QR tersimpan dalam satu
  kiriman. Selama GATEWAY ORDER belum utama, urutan 03a tetap dipakai (transaksi dulu, baru tanda Lunas di Sheet).
- **Nomor kwitansi/slip** = nilai terbesar dari tab (tabel maya) dan `keu_nomor`.
- **Gabung Data Induk ganda** (`GandaInduk.gs`; temuan saat pelaksanaan, juga berlaku untuk tab 03a):
  - Tab yang utama di Supabase tidak lagi diubah lewat sel salinan Sheet, karena perubahan itu akan ditimpa salinan berikutnya.
    ID lama diganti lewat lembar tiruan (`gdiIn2Daftar_`).
  - AKTIVASI QR yang berkunci ID WB ditulis sebagai baris baru lalu baris lama dihapus.
- Tes: `tool/tes_backend.js` "Rancangan 03b" mencakup bayangan, lembar tiruan, nomor dari `keu_nomor`, nomor bertabrakan ditolak
  utuh, gateway satu kiriman dan notifikasi kedua, bagian berkunci, salinan SLIP HONOR, dan gabung Data Induk. Hasil: 194 lulus.

**Catatan**

- Di dalam fungsi aplikasi (doPost), bagian berkunci mengirim tulisannya saat kunci dilepas. Tulisan sebelum kunci dikirim saat
  kunci didapat. Jadi satu fungsi bisa menjadi dua atau tiga kiriman, dan setiap kiriman tetap utuh. Ini disengaja: kebenaran di
  dalam kunci lebih penting daripada satu kiriman per fungsi.
- Tab yang belum pindah (REFERRAL *, pendaftaran) tetap ditulis langsung ke Sheet (Rancangan 04).
- Sakelar 03b per jenis baru dihidupkan setelah paritas `in2Uji` = 0 **dan** 03a terbukti dengan transaksi nyata (keputusan 6).
