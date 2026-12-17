# Rancangan 02c: Pengguna dan login staf ke Supabase

Status: **usulan, menunggu persetujuan**. Belum ada yang diubah.

## 1. Tujuan

- Supabase menjadi sumber utama akun staf (tab **Pengguna**); Sheet menjadi salinan.
- Kode akses staf **tidak lagi tersimpan sebagai teks biasa** di mana pun. Yang disimpan hanya hash-nya.
- Semua login staf menghasilkan satu jenis tanda sesi (`st2`, ditandatangani). Sesi bisa dicabut dari satu tempat.

Login Google tetap memakai layanan Google di Apps Script (verifikasi token Google), sesuai arahan "layanan Google
tetap di Apps Script". Hanya data akunnya yang pindah.

## 2. Kondisi sekarang (hasil pemeriksaan 18 Des 2026)

**Tab Pengguna**

- 18 akun: Admin, Superadmin, Kepala Sekolah, Bendahara, Front Office, Koordinator Unit, Dinas, Tutor.
- Kolom: ID (`USR-…`), Nama, Peran, **Kode Akses (teks biasa)**, Email/No. HP, Status, Dibuat Pada.

**Login dengan nama + kode**

- Aplikasi memanggil `staf_masuk` di Supabase lebih dulu.
- Supabase mencocokkan hash kode (`private.staf_kred`, ber-*pepper*) dan menerbitkan tanda `st2` (berlaku 12 jam).
- Bila Supabase belum punya salinannya, aplikasi jatuh ke `waStafLogin` di Apps Script. Fungsi ini membandingkan kode
  **teks biasa** dari Sheet, lalu menerbitkan tanda cache (6 jam, diperpanjang tiap ada aktivitas).
- Salinan di Supabase (`m_staf` + `staf_kred`) dikirim ulang seluruhnya dari Sheet oleh pemicu (`induk_set 'staf'`).

**Login Google**

- Email dicari di tab **SIM PENGGUNA** (6 email) dan TUTOR.
- `ssoSelaraskan_` lalu membuat atau memperbarui akun di tab Pengguna.
- Tanda yang dihasilkan: tanda cache.

**Kelola Pengguna di aplikasi**

- Daftar akun mengirim **kode akses teks biasa** ke aplikasi. Admin bisa menekan "tampilkan" untuk melihatnya.
- Reset Kode membuat kode baru dan menampilkannya satu kali.

**Penulis tab Pengguna**

- `waAdminSimpanPengguna`, `waAdminResetKode` (Kelola Pengguna);
- `ssoSelaraskan_` (login Google pertama kali);
- pendaftaran tutor dari pengajuan (`PengajuanUjian.gs`);
- ubah kontak di profil (`waStafProfilAkunSimpan`).

Semuanya lewat `getSheet('Pengguna')` atau `getSheetData('Pengguna')`.

**Pembaca**

- `bacaPengguna_` / `penggunaCache_`, dipanggil di 30 berkas: peran, izin, honor, laporan, dan lain-lain.
- `stafDariToken_` memeriksa ulang akun dan perannya **pada setiap permintaan**.

## 3. Bentuk data di Supabase

```
pengguna (id PK 'USR-…', nama wajib, peran (teks), kontak, status ('Aktif'|'Nonaktif'), dibuat,
          kode_hash (hanya hash; tidak pernah dikirim ke aplikasi))
```

- Nama aktif tidak boleh kembar (unik pada nama yang dinormalkan). Aturan ini sekarang dijaga kode.
- Selalu ada minimal satu Admin aktif. Aturan ini juga sekarang dijaga kode.
- `m_staf` dan `private.staf_kred` (dipakai `staf_masuk` dan semua RPC ber-tanda staf) diisi **otomatis oleh trigger**
  dari `pengguna`. Tidak lagi dikirim ulang dari Sheet, sehingga tidak ada jeda antara simpan dan bisa login.
- Tabel tertutup (hanya lewat RPC ber-rahasia) dan perubahan tercatat di `induk2_riwayat`, sama seperti Rancangan 02.

## 4. Cara kerja

1. **Mesin**: memakai mesin `IndukDua.gs` dengan jenis baru `pengguna` dan sakelar per jenis (02b).
   - Kaitan ditambahkan di `getSheetMentah_('Pengguna')`, sehingga semua `getSheet`/`getSheetData('Pengguna')` membaca
     tabel maya.
   - Penulis dan pembaca yang ada tidak perlu diubah satu per satu.
2. **Kode akses**:
   - Kolom Kode Akses di tabel maya berisi `••••` bila kode ada dan kosong bila belum ada.
   - Bila penulis lama mengisi kode baru (Reset Kode, akun baru), lembar tiruan **mengubahnya menjadi hash** sebelum
     dikirim. Kode teks biasa hanya hidup sesaat di memori untuk ditampilkan sekali ke Admin.
   - `waStafLogin` (cadangan bila Supabase tidak terjangkau) membandingkan hash, bukan teks biasa.
   - Daftar Kelola Pengguna tidak lagi mengirim kode. Lihat keputusan 2.
3. **Pindah kode lama**:
   - Selama bayangan, Apps Script mengirim **hash** kode yang ada sekarang. Teks biasanya tidak pernah dikirim ke
     Supabase atau ditulis ke log.
   - Semua staf **tetap memakai kode yang sama**.
   - Setelah sakelar hidup dan selisih 0, kolom Kode Akses di Sheet dikosongkan. Sejak itu tidak ada lagi kode teks
     biasa yang tersimpan.
4. **Sesi**:
   - `waStafLogin` dan login Google menerbitkan tanda `st2` (Apps Script sudah memegang kunci tanda tangannya).
   - Tanda cache lama tetap diterima sampai habis masa berlakunya, paling lama 6 jam setelah rilis.
5. **Login Google**:
   - Verifikasi token Google tetap di Apps Script.
   - Pembuatan atau pembaruan akun lewat jalur baru, yaitu tabel maya → Supabase.
6. **Bayangan → utama**, sama seperti 02 dan 02b: paritas selisih 0, lalu `pengguna` masuk `induk2_sumber_tabel`.

## 5. Tahapan

| Langkah | Isi | Perilaku aplikasi |
|---|---|---|
| 1. PR | Tabel + trigger + RPC, jenis `pengguna`, hash di lembar tiruan, login cadangan pakai hash, tanda `st2`, tes | Tidak berubah |
| 2. Bayangan | Kirim (hash) + paritas | Tidak berubah |
| 3. Sakelar | `pengguna` utama; `induk_set 'staf'` berhenti | Sama; akun dari Supabase |
| 4. Bersih | Kolom Kode Akses di Sheet dikosongkan | Kode lama tetap berlaku |

Kembali ke cara lama sebelum langkah 4: keluarkan `pengguna` dari daftar sakelar. Sesudah langkah 4, tab Pengguna tidak
lagi memuat kode teks biasa, jadi kembali ke cara lama berarti setiap staf memakai kode baru dari Reset Kode.

## 6. Tidak termasuk

- **SIM PENGGUNA** (6 email untuk login Google) dan **Enrollment Tutor** (daftar lama, sudah digantikan ENROLL MAPEL):
  tetap di Sheet, hanya dibaca. Bisa dirapikan atau dihapus belakangan.
- Peran kustom & izin per fitur (Peran & Izin) dan Tugas Tambahan: rancangan berikutnya, memakai mesin yang sama.
- Login warga belajar (PIN/kode siswa): terpisah, ikut rancangan data siswa.

## 7. Keputusan yang diminta

1. **Kode akses hanya disimpan sebagai hash** (Supabase dan salinan Sheet), dengan kode lama tetap berlaku?
2. Di Kelola Pengguna, Admin **tidak bisa lagi melihat kode lama**, hanya Reset Kode yang menampilkan kode baru satu kali.
   - Tanpa APK baru, tombol "tampilkan" akan menampilkan "-".
   - Mau sekalian rilis APK kecil yang menyembunyikan tombol itu (naik versi)?
3. Semua login staf (kode dan Google) menerbitkan tanda `st2` yang bisa dicabut?
4. Seperti sebelumnya: satu PR, sakelar dihidupkan setelah selisih 0, lalu kolom Kode Akses di Sheet dikosongkan
   (langkah 4) dengan laporan sebelum/sesudah?
