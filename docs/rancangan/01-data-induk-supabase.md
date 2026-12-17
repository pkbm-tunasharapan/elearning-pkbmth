# Rancangan 01 — Data Induk: Supabase sebagai sumber utama

Status: **Disetujui 17 Des 2026. Tahap 1 (bayangan) berjalan.** Lihat juga `00-peta-migrasi.md` (sasaran akhir: data & logika di Supabase, layanan Google tetap di Apps Script).

## 1. Tujuan

- Data Induk warga belajar (tab `WARGA BELAJAR` + `BIODATA WB`) disimpan **pertama kali di Supabase**.
- Spreadsheet berubah peran menjadi **salinan / backup** yang diperbarui dari Supabase (satu arah).
- Aturan yang selama ini hanya "diusahakan" oleh kode (tidak boleh ganda, format NIK/NISN, status sah) dipasang
  **di database**, sehingga tidak mungkin dilanggar dari jalur mana pun (aplikasi, Dapodik, referral, pemutakhiran).

## 2. Kondisi sekarang (hasil pemeriksaan)

| Hal | Kondisi |
|---|---|
| Sumber utama | Spreadsheet (`WARGA BELAJAR`, 11 kolom; `BIODATA WB`, 20 kolom) |
| Supabase | `m_wb` = salinan ringkas (id, nisn, nama, rombel, aktif, calon), **dihapus lalu diisi ulang penuh** oleh `induk_set` tiap ada perubahan |
| Simpan dari layar Data Induk | v1.157.0: `ind_staf_simpan` menulis ke blok JSON `ind_tampil`, lalu antrean `ind_simpan` menulis ke Sheet. Sheet tetap kebenaran |
| Jumlah data | 132 warga belajar (122 aktif), 12 rombel. Database 120 MB |
| Pembaca | 147 titik baca di 47 file Apps Script (lewat `absBaca_('WARGA BELAJAR')`, `keuWbSemua_`, `sswBacaMenu_`, `absWbRombel_`) |
| Penulis | Layar Data Induk (simpan, simpan banyak, nonaktif), Impor Dapodik, persetujuan & pembatalan referral (`waStafRefVerifLinkPutus`, `rlWbPakai_`, `rlWbStatus_`, `rfSelesaikan_`), Pemutakhiran (lengkapi + calon), Sinkron Siswa (lengkapi + Kirim ke Data Induk + pendaftaran online), Gabung Data Induk ganda (v1.158.2), Samakan Induk |
| Data yang melanggar aturan baru | Hanya Dinda Saputri (NIK & NISN sama di 2 baris). **Harus digabung dulu** sebelum aturan unik dipasang |
| Catatan | Email & No HP **tidak boleh unik**: ada kakak-adik memakai email orang tua yang sama |

## 3. Bentuk data di Supabase

### 3.1 Tabel `public.wb` (utama)

| Kolom | Tipe | Aturan |
|---|---|---|
| `id` | text PK | format lama dipertahankan (`WB-xxxxxxxx`), ID lama tidak berubah |
| `nisn` | text | kosong atau 10 angka; **unik bila terisi** |
| `nik` | text | kosong atau 16 angka; **unik bila terisi** |
| `nama` | text | wajib |
| `kunci_nama` | text (otomatis) | huruf kecil tanpa spasi/tanda, untuk pencarian & deteksi ganda |
| `jk` | text | `L` / `P` / kosong |
| `tempat_lahir` | text | |
| `tgl_lahir` | date | boleh kosong |
| `id_rombel` | text | harus ada di daftar rombel (dicek di RPC; rombel masih dari Sheet sampai Rancangan 02) |
| `no_hp`, `email` | text | format dicek, tidak unik |
| `status` | text | `Aktif`, `Calon`, `Nonaktif`, `Lulus`, `Keluar` |
| `keterangan` | text | |
| `versi` | int | naik tiap ubah; simpan ditolak bila versi di layar sudah usang (dua admin mengedit bersamaan) |
| `dibuat`, `diubah`, `diubah_oleh` | | jejak |

Pengaman ganda tambahan (tidak bisa dengan indeks unik karena nama + tanggal lahir kembar memang mungkin):
RPC menolak data baru yang **nama + tanggal lahirnya sama** dengan warga belajar lain, kecuali admin menekan
"Tetap simpan (orang berbeda)". Pilihan itu tercatat.

### 3.2 Tabel `public.wb_biodata` (1 baris per warga belajar)

Kolom sama dengan tab `BIODATA WB` (agama, alamat, RT/RW, dusun, kelurahan, kecamatan, kode pos, HP, anak ke,
sekolah asal, orang tua/wali + pekerjaan). `id_wb` = PK + foreign key ke `wb.id`.

### 3.3 Tabel `public.wb_riwayat` (jejak perubahan)

Setiap tambah / ubah / ganti status / gabung: waktu, oleh, aksi, nilai lama & baru (jsonb). Dipakai untuk
menelusuri kasus seperti Dinda dan untuk membatalkan kesalahan.

### 3.4 `m_wb` tidak dibuang

`m_wb` diganti menjadi **view** di atas `wb` dengan kolom yang sama. Semua fungsi Supabase yang sudah memakai
`m_wb` (login siswa, keuangan, absensi, notifikasi) tetap jalan tanpa diubah.

## 4. Cara menulis

Semua penulisan lewat fungsi database (RPC), tidak ada tulis langsung ke tabel:

| RPC | Dipakai oleh | Isi |
|---|---|---|
| `wb_simpan(tanda, data, versi, paksa)` | Layar Data Induk (aplikasi) | tambah / ubah satu warga belajar, validasi lengkap, cek ganda |
| `wb_simpan_banyak(tanda, daftar)` | Simpan banyak | sama, satu transaksi |
| `wb_status(tanda, ids, status)` | Nonaktifkan, aktifkan, lulus | |
| `wb_gabung(tanda, simpan, ids, pilihan)` | Gabung Data Induk ganda | gabung saling melengkapi di database + memindah ID di tabel Supabase lain; tab Sheet yang belum pindah (TRANSAKSI, TAGIHAN, ...) dipindah lewat antrean |
| `wb_tulis_sistem(rahasia, aksi, data)` | Apps Script: Dapodik, referral, pemutakhiran, sinkron siswa, pendaftaran online | jalur sistem dengan aturan yang SAMA |
| `wb_cari_sama(data)` | Sebelum simpan / kirim | daftar kemungkinan ganda (NIK, NISN, nama + tgl lahir) |

## 5. Salinan ke Spreadsheet (backup)

1. Setiap perubahan di `wb` / `wb_biodata` -> pemicu database menaruh tugas `wb_salin` di `bl_antrean`.
2. `bljPemicu` (Apps Script) menyalin baris itu ke tab `WARGA BELAJAR` / `BIODATA WB` **berdasarkan ID**
   (ubah baris yang ada atau tambah baris baru). Urutan baris di Sheet tidak penting lagi.
3. Sekali sehari: cocokkan seluruh isi (sidik per baris). Bila Sheet berbeda (mis. ada yang mengedit Sheet
   langsung), **Supabase yang menang**, Sheet ditimpa, dan perbedaannya dicatat di Log Galat + notifikasi admin.
4. Sheet tetap terbaca manusia seperti sekarang (kolom sama), jadi laporan & arsip semester tidak berubah.

## 6. Cara Apps Script membaca

`absBaca_('WARGA BELAJAR')` dan `bioBaca_()` diarahkan ke Supabase (`wb_semua(rahasia)`): **satu** permintaan per
eksekusi (disimpan di memori selama eksekusi), bentuk hasilnya sama persis dengan membaca Sheet, jadi 147 titik
baca tidak perlu diubah satu per satu. Bila Supabase tidak terjangkau: baca dari salinan Sheet (mode darurat,
baca saja) dan penulisan ditolak dengan pesan jelas, supaya tidak ada dua versi data.

## 7. Tahapan (setiap tahap = 1 PR, bisa dibatalkan)

| Tahap | Isi | Dampak ke pengguna |
|---|---|---|
| **0. Bersihkan** | Gabung data Dinda (fitur v1.158.2). Saya jalankan pemeriksaan: tidak ada NIK/NISN ganda tersisa | – |
| **1. Bayangan** ✅ dibuat | Buat tabel `wb`, `wb_biodata`, `wb_riwayat`, RPC, view `m_wb`. Isi awal dari Sheet. Setiap penulisan lama (Sheet) juga disalin ke `wb`. Uji kesamaan harian Sheet vs `wb` | Tidak ada; aplikasi masih memakai Sheet |
| **2. Balik arah** | Semua penulis (tabel di §2) memakai RPC; salinan ke Sheet lewat antrean; pembaca Apps Script membaca Supabase; layar Data Induk membaca `wb` langsung | Simpan Data Induk lebih cepat; **edit langsung di Sheet tidak berlaku lagi** |
| **3. Pantau** | ±1 minggu sekolah: uji kesamaan harian harus nol selisih, Log Galat bersih | – |
| **4. Bersih-bersih** | Hapus jalur lama (`ind_tampil` untuk wb, `itsIndSimpan_` wb, `induk_set` wb, `gdiGabung_` versi Sheet) | – |

Kembali ke cara lama (bila tahap 2 bermasalah): matikan sakelar `wb_sumber` di `private.konfig` (lihat §11) ->
penulis & pembaca kembali ke Sheet (Sheet sudah lengkap karena salinan berjalan terus).

## 8. Yang belum termasuk (rancangan berikutnya)

- Rombel, tutor, mapel, enroll (Rancangan 02) — dibaca dari Sheet dulu.
- Keuangan, referral, absensi, nilai, e-learning — masing-masing rancangan sendiri, memakai pola yang sama.
- Arsip semester: data Data Induk **tidak** diarsipkan per semester (warga belajar berlanjut antar semester);
  yang Lulus/Keluar tetap di `wb` (jumlahnya kecil). Arsip per semester berlaku untuk data transaksi
  (absensi, nilai, keuangan) pada rancangan masing-masing.

## 9. Keputusan yang diminta

1. Setuju bentuk tabel & aturan unik NIK/NISN (§3)?
2. Setuju "Supabase menang" bila Sheet diedit langsung (§5.3)?
3. Setuju mulai **Tahap 1 (bayangan)** — tidak mengubah perilaku aplikasi?

## 10. Catatan pelaksanaan Tahap 1

- Migrasi `rancangan01_wb_bayangan` (salinan di `supabase/rancangan/01_wb_bayangan.sql`): tabel `wb`, `wb_biodata`,
  `wb_riwayat`, `wb_paritas`, pemicu jejak, RPC `wb_bayangan_set`, `wb_semua`, `wb_paritas_catat`.
  Tabel tertutup untuk anon/authenticated (hanya lewat RPC ber-rahasia).
- `m_wb` **tetap tabel** selama Tahap 1 (belum diganti view) supaya tidak ada perubahan perilaku.
- Apps Script `IndukWbSupabase.gs`: `wbbKirim_` (dari `iksPemicu_` dan `iksIndukSegera_`, hanya bila isi berubah),
  `wbbParitas_` sekali sehari, `wbbUji()` untuk dijalankan manual di editor.
- Baris yang melanggar aturan (saat ini: Dinda Saputri, NIK/NISN ganda) dilewati dan dilaporkan ke Log Galat
  sampai digabung.
- Cek hasil: `select waktu, jumlah_sheet, jumlah_sb, cocok, selisih, contoh from wb_paritas order by id desc limit 5;`

## 11. Catatan pelaksanaan Tahap 2 (balik arah)

- Migrasi `rancangan01_wb_utama` (salinan di `supabase/rancangan/02_wb_utama.sql`): `wb_tulis` (simpan/status/hapus/bio/gabung,
  banyak operasi sekali kirim, pesan galat yang bisa dibaca admin), `wb_sumber`, `wb_semua` ikut melaporkan sumber.
  Saat sakelar hidup: `wb_bayangan_set` berhenti, `ind_staf_simpan`/`ind_staf_nonaktif` untuk wb menjawab `lama`
  (aplikasi memakai jalur Apps Script yang kini menulis ke Supabase).
- **Sakelar ada di Supabase**, bukan Script Properties: `private.konfig` kunci `wb_sumber` = `supabase`.
  Apps Script membacanya lewat `wb_sumber` (cache 60 detik). Kembali ke Sheet: hapus kunci itu
  (`delete from private.konfig where kunci = 'wb_sumber'`). Salinan Sheet sudah lengkap, jadi tidak ada data hilang;
  perubahan sesudah itu kembali dikirim ke bayangan oleh Tahap 1.
- Apps Script `IndukWbUtama.gs` — tidak ada penulis yang ditulis ulang satu per satu:
  - `absBaca_('WARGA BELAJAR' | 'BIODATA WB')` dan `simTab_(...)` mengembalikan **tabel maya** dari `wb_semua`
    (bentuk sama dengan tab Sheet, kolom KETERANGAN tersedia). Semua 47 berkas pembaca langsung ikut.
  - `t.sh` = **lembar tiruan**: `getRange().setValue(s)`, `appendRow`, `deleteRow` menjadi `wb_tulis` (hanya kolom
    yang berubah). Aturan Supabase (NIK/NISN unik, format) menolak dengan pesan yang tampil di aplikasi.
    Mengubah ID WB, judul kolom, menambah kolom, atau mengosongkan tab ditolak.
  - Penulisan massal (Impor Dapodik, biodata Dapodik, Lengkapi dari pemutakhiran, Sinkron dua arah) memakai antrean:
    `wbuTunda_()` … `wbuKirim_()` = satu permintaan.
  - Gabung data ganda memakai operasi `gabung` (baris lain dihapus dulu supaya NIK/NISN tidak bentrok; biodata digabung).
  - Supabase tidak terjangkau: tabel dibaca dari salinan Sheet, semua penulisan ditolak (dicatat di Log Galat).
  - Salinan: `wbuSalin_` (dari pemicu) menulis ulang WARGA BELAJAR + BIODATA WB bila isi Supabase berubah
    (NISN/NIK/HP/tanggal sebagai teks). Sheet dicek paling lambat 15 menit sekali; perubahan langsung di Sheet
    dicatat ke Log Galat lalu ditimpa. `wbuUji()` di editor = lihat mode + salin paksa.
- Syarat menghidupkan sakelar: PR tahap 2 sudah ter-deploy, Dinda Saputri sudah digabung, `wb_paritas` terakhir selisih 0.
