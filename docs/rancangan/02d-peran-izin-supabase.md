# Rancangan 02d: Peran & Izin dan Tugas Tambahan ke Supabase

Status: **disetujui 18 Des 2026** (keempat keputusan §7). Pelaksanaan: §8.

## 1. Tujuan

- Supabase menjadi sumber utama tiga tab: **Peran** (peran kustom), **Izin Peran** (izin per fitur), dan
  **TUGAS TAMBAHAN** (akun yang boleh beralih ke mode Tutor). Sheet menjadi salinan.
- Setelah ini, semua data yang menentukan *siapa boleh apa* (akun 02c, peran, izin, tugas tambahan) tersimpan di satu
  tempat dengan aturan yang dijaga database.

## 2. Kondisi sekarang (hasil pemeriksaan 18 Des 2026)

**Isi data**

| Tab | Kolom | Isi |
|---|---|---|
| Peran | NAMA, PERAN DASAR, DESKRIPSI, STATUS, DIUBAH OLEH, DIUBAH PADA, CAKUPAN | 0 baris (belum ada peran kustom) |
| Izin Peran | PERAN, FITUR, TINGKAT, DIUBAH OLEH, DIUBAH PADA | 11 baris (Tutor 3, Front Office 8) |
| TUGAS TAMBAHAN | ID PENGGUNA, NAMA, TUGAS, AKTIF, DIUBAH OLEH, DIUBAH PADA | 0 baris |

**Kode**

- Daftar fitur (`IZN.FITUR`: id fitur, peran bawaan, pola fungsi) ada di kode `PeranIzin.gs`, bukan di Sheet. Daftar
  itu tetap di kode.
- Pembaca:
  - `izData_`: dibaca setiap permintaan staf lewat `stafDariToken_` → `izPeriksa_`, dengan cache 10 menit;
  - `tgPeta_`: cache 10 menit;
  - `pnValidasiPeran_`.
- Penulis:
  - `waAdminPeranSimpan`: tulis baris peran, **hapus semua baris izin peran itu lalu tulis ulang**;
  - `waAdminPeranHapus`;
  - `izGantiNamaPeran_`: ganti nama ikut mengubah tab Pengguna dan Izin Peran;
  - `waAdminTugasTambahan`.
- Semuanya lewat `absBaca_`. Kaitan mesin induk2 di `absBaca_` sudah ada, jadi penulis dan pembaca tidak perlu diubah
  satu per satu.
- Simpan izin sekarang tidak atomik: bila terputus di tengah (setelah hapus, sebelum tulis ulang), izin peran itu
  kembali ke bawaan.

**Masalah teknis**

- Izin Peran dan TUGAS TAMBAHAN **tidak punya kolom ID**. Kuncinya gabungan (peran + fitur, ID pengguna + tugas).
- Peran berkunci NAMA, dan nama bisa diganti.
- Mesin induk2 sekarang memerlukan satu kolom ID yang tidak berubah.

## 3. Bentuk data di Supabase

```
peran       (kunci = nama huruf kecil; nama, dasar, deskripsi, status, diubah_oleh, diubah_pada, cakupan)
izin_peran  (kunci = 'peran|fitur' huruf kecil; peran, fitur, tingkat, diubah_oleh, diubah_pada)
tugas_tambahan (kunci = 'id_pengguna|tugas'; id_pengguna → pengguna, nama, tugas, aktif, diubah_oleh, diubah_pada)
```

Aturan yang dijaga database:

- `dasar` harus salah satu dari 9 peran bawaan. Nama peran kustom tidak boleh sama dengan peran bawaan dan tidak boleh
  kembar (huruf besar/kecil dianggap sama).
- `tingkat` ∈ tidak / lihat / ubah. `status` ∈ Aktif / Nonaktif. `cakupan` ∈ '' / semua.
- Peran Admin tidak bisa diberi baris izin (Admin selalu penuh).
- Tugas tambahan hanya untuk akun yang ada di `pengguna`. Saat ini tugasnya hanya `Tutor`.
- Tabel tertutup (hanya lewat RPC ber-rahasia). Riwayat tercatat di `induk2_riwayat`.

## 4. Cara kerja

1. **Mesin**: jenis baru `peran`, `izin`, `tugas` di `IndukDua.gs`, dengan sakelar per jenis seperti 02b dan 02c.
2. **Kunci turunan** (perluasan mesin):
   - Kunci dihitung dari kolom lain (`nama`; `peran|fitur`; `id_pengguna|tugas`). **Tidak ada kolom baru di Sheet.**
   - Bila isi kolom kunci berubah, misalnya peran diganti nama, lembar tiruan mengirimnya sebagai *hapus lama +
     simpan baru* dalam satu kiriman.
3. **Simpan atomik**:
   - `waAdminPeranSimpan`, `waAdminPeranHapus`, dan ganti nama dijalankan dalam mode antrean (`in2Tunda_`), sehingga
     seluruh perubahan satu peran terkirim dalam **satu** panggilan `induk2_tulis`.
   - Jalur Sheet lama tidak bisa begini.
4. **Cache**: `izData_` dan `tgPeta_` tetap memakai cache 10 menit.
   - Konsistensi tidak berubah: cache tetap dibuang saat Admin menyimpan (`izHapusCache_`, `tg_peta`).
   - Saat salinan Supabase → Sheet menemukan perubahan langsung di Sheet, cache juga dibuang.
5. **Bayangan → utama**, sama seperti sebelumnya: kirim + paritas, selisih 0, lalu tiga jenis masuk
   `induk2_sumber_tabel`.

## 5. Tahapan

| Langkah | Isi | Perilaku aplikasi |
|---|---|---|
| 1. PR | 3 tabel + aturan, kunci turunan di mesin, simpan atomik, tes | Tidak berubah |
| 2. Bayangan | Kirim + paritas (11 baris izin) | Tidak berubah |
| 3. Sakelar | `peran`, `izin`, `tugas` utama | Sama; data dari Supabase |

- Tidak ada perubahan aplikasi (APK).
- Kembali ke cara lama: keluarkan ketiga jenis dari daftar sakelar.

## 6. Tidak termasuk

- **Penegakan izin di RPC Supabase.** Sekarang RPC Supabase menolak akun berperan kustom, lalu aplikasi jatuh ke Apps
  Script, yang memeriksa izin. Itu tetap. Setelah data izin ada di Supabase, penegakan di Supabase bisa menjadi
  rancangan tersendiri.
- Daftar fitur `IZN.FITUR` tetap di kode.
- Mode Tutor yang sedang aktif per sesi (cache 6 jam) tetap di Apps Script.

## 7. Keputusan yang diminta

1. Tiga tab (Peran, Izin Peran, TUGAS TAMBAHAN) sekaligus dalam satu PR?
2. Memakai **kunci turunan** (tanpa kolom baru di Sheet)? Alternatifnya menambah kolom ID ke dua tab: lebih sederhana di
   mesin, tetapi mengubah struktur Sheet.
3. Simpan Peran & Izin dikirim sebagai satu paket (atomik)?
4. Seperti sebelumnya: satu PR, sakelar dihidupkan setelah selisih 0?

## 8. Pelaksanaan (catatan)

**Supabase** (`supabase/rancangan/06_induk2d.sql`, migrasi `rancangan02d_induk2d` + `rancangan02d_tulis_utuh`)

- Tabel `peran`, `izin_peran`, `tugas_tambahan`.
  - Kunci turunan dijaga check (`peran_kunci`, `izin_peran_kunci`, `tugas_tambahan_kunci`).
  - Peran dasar harus salah satu peran bawaan (`private.peran_bawaan()`); nama peran kustom tidak boleh sama dengan
    peran bawaan.
  - Tingkat izin hanya tidak / lihat / ubah. Peran Admin tidak bisa diberi baris izin.
  - Tugas tambahan terkait ke `pengguna`.
- **Penyesuaian:** `induk2_tulis` menangani setiap operasi sendiri-sendiri, sehingga satu operasi yang gagal tidak
  membatalkan yang lain. Karena itu ditambah RPC `induk2_tulis_utuh`: satu galat membatalkan seluruh kiriman ("Tidak
  ada yang disimpan: …").
- Uji rollback lulus:
  - peran bawaan, peran dasar salah, kunci tidak sesuai, izin Admin, tingkat salah, dan pengguna tak dikenal semuanya
    ditolak;
  - ganti nama (hapus + simpan) berhasil;
  - kiriman utuh dengan satu galat tidak menyimpan apa pun.

**Apps Script**

- `IndukDua.gs`:
  - jenis `peran`, `izin`, `tugas` dengan `turunan` (`in2IdTurunan_`);
  - `in2OperasiTurunan_`: kunci berubah → `[hapus lama, simpan baru]`, baris dikosongkan → hapus;
  - `in2Kirim2_(lunak, utuh)` / `in2KirimOp_(ops, utuh)`;
  - salinan Supabase → Sheet membuang cache izin/peran/tugas bila isinya berubah (`in2BuangCacheIzin_`).
- `PeranIzin.gs`: `waAdminPeranSimpan` dan `waAdminPeranHapus` memakai mode antrean dan kiriman utuh (`izTunda_`,
  `izKirim_`, `izBatal_`). Ganti nama di tab Pengguna ikut dalam kiriman yang sama.
- Tes `tool/tes_backend.js`: 192 lulus. Tes baru "Rancangan 02d" mencakup:
  - kunci turunan pada bayangan dan paritas;
  - pembaca lama lewat tabel maya;
  - ganti nama peran + izin + Pengguna dalam satu kiriman utuh;
  - penolakan satu operasi = tidak ada yang tersimpan;
  - hapus peran;
  - cabut tugas tambahan;
  - salinan Sheet tanpa kolom ID.
