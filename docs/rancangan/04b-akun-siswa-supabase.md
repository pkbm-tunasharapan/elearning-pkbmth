# Rancangan 04b: Akun siswa ke Supabase

Status: **disetujui 18 Des 2026** (keputusan: 1 = A polos-terkunci, 2 = PIN ganda diarsipkan, 3 = cakupan empat tab). Catatan pelaksanaan di §8.

## 1. Tujuan

Memindahkan data akun warga belajar dari Sheet ke Supabase dengan mesin yang sama seperti 02–04 (IN2: tabel utuh, lembar tiruan, salinan ke Sheet sebagai cadangan). Arahnya tetap "Supabase utama, spreadsheet cadangan". Kode Apps Script yang membaca dan menulis tidak perlu ditulis ulang.

## 2. Kondisi sekarang (hasil pemeriksaan 18 Des 2026)

| Tab | Baris | Kolom | Kunci efektif | Catatan |
|---|---|---|---|---|
| `Siswa` | 120 | ID Rombel, Nama Siswa, Tanggal Lahir, Kode Akses, Email/No. HP, Terdaftar Pada, NISN | ID Rombel + nama ternormalisasi | Tidak ada kolom ID. **Kode Akses disimpan polos.** |
| `PIN Siswa` | 65 | Kunci, Nama, ID Rombel, Tanggal Lahir, Hash, Garam, Status, Tenggat, Dibuat, Diubah, Reset Oleh, Reset Waktu | `Kunci` = nama ternormalisasi \| tgl lahir | PIN hanya hash + garam. Ada **2 kunci ganda** (lihat 2.2). |
| `Profil Akun` | ±45 | Kunci, Jenis, Nama, Email, No HP, Foto, Diperbarui, Tenggat Email | `Kunci` (`P\|USR-…` staf, `S\|ROM-…\|nama` siswa) | Foto berupa base64, maksimal 48 KB. |
| `Siswa Nonaktif` | 3 | Dinonaktifkan pada, Oleh, + 7 kolom Siswa | – | Arsip akun yang dinonaktifkan (Pemeliharaan.gs). |
| `Sinkron Siswa` | ±105 | Waktu, Arah, Nama, Kolom, Nilai lama, Nilai baru, Oleh | – | Log perubahan sinkron dua arah. |

### 2.1 Siapa yang memakai

- **`Siswa`** dipakai di ±26 berkas. Hampir semuanya lewat `getSheet` / `getSheetData` / `getSheetMentah_`, jadi satu kaitan di `getSheetMentah_` sudah menangkap semuanya.
  - Pengecualian 1: `TahunAjaran.gs:684` memakai `ss.getSheetByName` langsung.
  - Pengecualian 2: `ImporMaster`, `SinkronSiswa`, `Pendaftaran` dan `Pemeliharaan` memakai `sh.getParent()` untuk membuat tab cadangan. Lembar tiruan sudah punya `getParent`.
- **Pembaca Kode Akses polos:**
  - `cekKodeAksesSiswa_`: hanya membandingkan.
  - `KartuUjian.gs:45`: dicetak di kartu ujian.
  - `Peran.gs:884` `waStafKodeAksesDaftar`: tutor melihat kode.
  - `UjianSumber.gs` `ulKodeKirim_` → `uj_kode`. Kode yang dibuat di Supabase disalin balik lewat `ulCerminKode_`.
- **`PIN Siswa`** hanya diakses lewat `pinSheet_()` di PinSiswa.gs (`getSheetByName` langsung).
- **`Profil Akun`** diakses lewat:
  - `profilSheet_()` di ApiFlutter.gs;
  - `getSheetByName` langsung di `Arsip.gs:413` dan `IdentitasSiswa.gs:110`.
- **`Siswa Nonaktif`** hanya ditulis di `Pemeliharaan.gs:361`.

**Tabel Supabase yang sudah ada.** Semua ini cermin turunan yang sekarang diisi dari Sheet, dan tetap seperti itu di 04b:

| Tabel | Isi | Diisi oleh |
|---|---|---|
| `uj_kode` | 120 baris, kode polos | `ulKodeKirim_` |
| `private.siswa_kred` | tgl lahir ter-hash + hash/garam PIN | `bljKredSinkron_` |
| `bl_siswa` | daftar siswa | – |
| `br_profil` | profil | `br_profil_set` |
| `br_siswa` | beranda siswa | – |

### 2.2 Kunci ganda di PIN Siswa

| Kunci | Baris | Status | Yang berlaku sekarang |
|---|---|---|---|
| `ari setiawan\|1999-06-13` | 8 dan 9 | Belum (10:11:20), Aktif (10:11:21) | baris 9 (Aktif) |
| `didin\|1990-08-13` | 29 dan 30 | Belum, Belum (selisih 1 detik) | baris 30 |

`pinPeta_` memakai baris **terakhir** untuk tiap kunci, jadi baris 8 dan 29 sudah tidak pernah dibaca.

Penyebabnya adalah perlombaan:
1. `pinPeta_` dipanggil di luar kunci, misalnya dari `pinStatusTgl_`, dan dapat menaruh peta lama ke cache.
2. Penulis kedua lalu tidak melihat baris yang baru ditambahkan.
3. Penulis kedua menambah baris lagi.

Di Supabase, kunci utama `kunci` membuat ganda seperti ini mustahil.

Ada juga 3 baris yang namanya tidak ada di tab Siswa: `uji layak`, `muhamad kusna`, `suci rahmawati`. Ketiganya dibiarkan, karena arsip tidak dihapus.

## 3. Usulan

### 3.1 Tabel baru (semua kolom `text not null default ''` + `urut`, pola 04)

| Jenis IN2 | Tabel | Tab | Kunci |
|---|---|---|---|
| `sis` | `siswa` | Siswa | turunan `id_rombel` + `nama` (huruf kecil) |
| `spin` | `siswa_pin` | PIN Siswa | `kunci` |
| `prof` | `profil_akun` | Profil Akun | `kunci` |
| `snon` | `siswa_nonaktif` | Siswa Nonaktif | turunan `dinonaktifkan_pada` + `id_rombel` + `nama` |

Setiap tabel mendapat:
- RLS menyala, dan `anon`/`authenticated` dicabut haknya;
- pemicu `_urut` dan `_jejak` (riwayat).

Ganti nama siswa atau pindah rombel = kunci berubah, yang sudah ditangani `in2OperasiTurunan_` (hapus lama + simpan baru, tercatat di riwayat).

**`Sinkron Siswa` tetap di Sheet.** Tab ini log, bukan data induk, sama seperti Log Galat dan Log Aktivitas.

### 3.2 Apps Script

- **Mesin IN2.** Tambahkan 4 entri `IN2.TABEL`:
  - `sis` dengan `tanggal_lahir: 'tanggal'`;
  - `spin` dengan semua kolom teks;
  - `prof` dengan `foto: 'panjang'`;
  - `snon`.
- **Kaitan di 6 pintu masuk:**
  - `getSheetMentah_`: tab `Siswa` dan `Siswa Nonaktif`;
  - `pinSheet_`;
  - `profilSheet_`;
  - `Arsip.gs:413`, `IdentitasSiswa.gs:110` dan `TahunAjaran.gs:684` diubah agar memakai `getSheet` / `profilSheet_`;
  - `Pemeliharaan.gs:361` memakai `getSheet`.
- **Atomik.** `sis`, `spin`, `prof` dan `snon` masuk kelompok atomik bersama keuangan dan referral (`IN2.REF`). Persetujuan pendaftaran (tulis `pdm` + `Siswa`) dan nonaktifkan akun (hapus `Siswa` + tambah `Siswa Nonaktif`) jadi berhasil semua atau gagal semua.
- **Bagian berkunci.** Bagian berkunci yang menulis Siswa/PIN/Profil mendapat pola `in2KunciMulai_` / `in2KunciGagal_` / `in2KunciSelesai_` seperti di 04:
  - `kmKunciUnik_`;
  - `pinTulis_`;
  - nonaktifkan;
  - gabung ganda;
  - sinkron terapkan;
  - impor master.
- **Cermin lama tetap diisi seperti sekarang**, karena pembacanya kini membaca Supabase lewat lembar tiruan: `uj_kode`, `siswa_kred`, `bl_siswa` dan `br_profil`. Menghitungnya langsung di SQL (tanpa Apps Script) masuk rancangan 04c.

### 3.3 Langkah (pola sama dengan 02–04)

1. Migrasi SQL dan uji rollback: urutan, kunci turunan, anon tidak bisa baca, riwayat tercatat.
2. PR → Anda merge → bayangan terkirim → hitungan dicocokkan.
3. `in2Uji` → paritas selisih 0 → sakelar dinyalakan per jenis → `in2Uji` lagi → periksa salinan Sheet dan Log Galat.

## 4. Kode Akses siswa: polos atau hash? (keputusan utama)

Staf (02c) di-hash karena kodenya tidak pernah perlu ditampilkan. Kode siswa **perlu ditampilkan**: dicetak di kartu ujian dan dilihat tutor. Salinan polosnya juga sudah ada di `uj_kode` di Supabase.

- **A. Polos, dengan akses dikunci (disarankan untuk 04b).** Perilakunya sama persis dengan sekarang. Tabel `siswa` tidak bisa dibaca anon (sama seperti `uj_kode`). Risikonya tidak bertambah, karena kode sudah ada polos di Sheet dan di `uj_kode`.
- **B. Hash, kode ditampilkan sekali saat dibuat.** Lebih aman, tetapi kartu ujian dan layar kode tutor harus diubah (kode lama tidak bisa dicetak ulang, hanya dibuat ulang). Ini perubahan perilaku untuk tutor dan siswa, jadi lebih baik menjadi rancangan terpisah setelah 04b berjalan.

PIN siswa sudah hash + garam; tidak ada yang berubah.

## 5. Yang tidak berubah

- Cara masuk siswa: nama + `TH-ddmmyyyy` / PIN, OTP lupa PIN, tenggat PIN.
- Layar Flutter. **Tidak ada perubahan `lib/`, tidak ada build APK baru.**
- Deployment Apps Script tetap.
- Arsip semester tetap di Spreadsheet. Supabase hanya memegang semester berjalan, dan salinan Sheet tetap ada sebagai cadangan.

## 6. Risiko dan penanganan

| Risiko | Penanganan |
|---|---|
| Satu dari 26 berkas memakai metode Sheet yang tidak ada di lembar tiruan | Sudah diperiksa: `getLastColumn`, `getMaxColumns`, `getParent` dan `setNumberFormat` tersedia. Tes `tes_backend.js` menjalankan jalur utama (pendaftaran, nonaktif, PIN, profil) pada lembar tiruan. |
| Dua siswa bernama sama di rombel yang sama | Kunci utama menolak. Saat ini tidak ada (sudah diperiksa); pesan galat menjelaskan "nama sudah ada di rombel ini". |
| Foto profil 48 KB × 45 baris memperlambat `induk2_semua` | ±2 MB. Bila terasa lambat, `prof` dimuat terpisah seperti ref. |
| Kunci ganda PIN | Lihat keputusan 2: baris mati dipindah ke tab arsip sebelum bayangan dikirim. |
| Tab Siswa diedit langsung di Sheet setelah sakelar menyala | Sama dengan 02–04: edit langsung terdeteksi dan ditimpa salinan Supabase, dengan catatan di Log Galat. |

## 7. Keputusan yang diminta

1. **Kode Akses siswa:** A (polos, akses dikunci; disarankan) atau B (hash, rancangan terpisah)?
2. **PIN ganda:** setuju memindahkan 2 baris yang sudah tidak terbaca ke tab arsip `PIN Siswa Ganda (arsip)` (baris 8 `ari setiawan` "Belum" dan baris 29 `didin` "Belum")? Baris yang berlaku tidak disentuh.
3. **Cakupan:** Siswa, PIN Siswa, Profil Akun dan Siswa Nonaktif pindah; `Sinkron Siswa` (log) tetap di Sheet. Setuju?

## 8. Catatan pelaksanaan (18 Des 2026)

- **SQL:** `supabase/rancangan/11_siswa04b.sql`, diterapkan sebagai migrasi `rancangan04b_siswa`.
  - Tabel: `siswa`, `siswa_pin`, `profil_akun`, `siswa_nonaktif`.
  - Pengaman:
    - kunci turunan dijaga `check` (`siswa_kunci`, `siswa_nonaktif_kunci`);
    - RLS menyala, `anon`/`authenticated` dicabut haknya;
    - pemicu `_urut` dan `_jejak`.
  - `induk2_tabel`, `induk2_urut` dan `induk2_semua` diperbarui.
  - Uji rollback lulus:
    - kunci salah ditolak;
    - simpan dua kali pada kunci PIN yang sama tetap satu baris;
    - foto dan baris baru tersimpan utuh;
    - anon tidak bisa membaca;
    - riwayat tercatat.
- **Apps Script:**
  - 4 entri `IN2.TABEL` (`sis`, `spin`, `prof`, `snon`) dan daftar `IN2.SIS`. Daftar ini diperlakukan seperti `IN2.REF`: dimuat per jenis dan ikut antrean atomik. Pesan baca-saja: `PESAN_RO_SIS`.
  - **Kaitan:**
    - `getSheetMentah_` (`Siswa`, `Siswa Nonaktif`);
    - `pinSheet_`;
    - `profilSheet_`.
  - **Akses langsung diganti:**
    - `Arsip.gs` dan `IdentitasSiswa.gs` (Profil Akun) → `profilSheet_`;
    - `TahunAjaran.gs` `tbPindahSiswa_` → `getSheet`;
    - `Pemeliharaan.gs` (Siswa Nonaktif) → `getSheet`.
  - **Bagian berkunci yang mendapat pola `in2KunciMulai_` / `in2KunciGagal_` / `in2KunciSelesai_` (17):**

    | Berkas | Bagian |
    |---|---|
    | PinSiswa | `pinTulis_` |
    | Pemeliharaan | nonaktif/hapus |
    | SinkronSiswa | terapkan, kirim ke menu, gabung ganda |
    | ImporMaster | impor, siswa terapkan, satukan ganda |
    | IdentitasSiswa | samakan induk |
    | Dapodik | terapkan |
    | Peran | kode akses, sinkron, rapikan SIM |
    | UjianSumber | `ulCerminKode_` |
    | TahunAjaran | tahun baru |
    | SusulanMassal | mulai |
    | KartuUjian | kode akses masa |

- **Data (keputusan 2):** 2 baris PIN yang sudah tidak terbaca dipindah ke tab `PIN Siswa Ganda (arsip)`:
  - `ari setiawan` "Belum" 10:11:20;
  - `didin` "Belum" 17:32:45.

  Baris yang berlaku tidak berubah. Kini `PIN Siswa` berisi 63 baris tanpa kunci ganda.
- **Catatan perilaku:** menambah baris Siswa/PIN dengan kunci yang sudah ada akan menggabungkannya ke baris lama di Supabase (simpan = upsert), bukan membuat baris kedua. Inilah yang mencegah ganda PIN terulang.
- **Tes:** `tes_backend.js` 197 lulus (tes baru "Rancangan 04b"), `tes_referral_link.js` 35 lulus.
