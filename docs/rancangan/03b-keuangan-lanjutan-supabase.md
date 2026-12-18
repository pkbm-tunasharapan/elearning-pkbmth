# Rancangan 03b: Keuangan lanjutan ke Supabase

Status: **usulan, menunggu persetujuan** (enam keputusan di §7). Belum ada kode yang diubah.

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
| `keu_hon_bayar` | id | FK ke `keu_hon`; jumlah ≥ 0 |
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
