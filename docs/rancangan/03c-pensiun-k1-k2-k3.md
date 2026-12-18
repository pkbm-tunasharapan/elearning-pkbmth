# Rancangan 03c: Pensiun K1/K2/K3 keuangan

Status: **usulan 18 Des 2026**, menunggu persetujuan (keputusan di §7).

## 1. Tujuan

K1, K2, dan K3 dibangun pada v1.105, ketika Sheet masih sumber utama data keuangan. Sejak 03a dan 03b, sumber utamanya
adalah tabel Supabase (`keu_trx`, `keu_tag`, `keu_ker`, `keu_tf`, dan lainnya), jadi sebagian lapisan lama itu kini hanya
menyalin Supabase ke Supabase.

03c membuang yang sudah tidak perlu dan membuat sisanya membaca tabel utama. Aplikasi Flutter tidak berubah: nama dan
bentuk RPC tetap sama.

## 2. Kondisi sekarang (hasil pemeriksaan 18 Des 2026)

**K1, cermin**

- Empat tabel:
  - `keu_wb` (130 baris);
  - `keu_tagihan` (24);
  - `keu_transaksi` (131);
  - `keu_keringanan` (1).
- Pemicu Apps Script mengisinya lewat `keu_cermin_set` dengan cara hapus semua lalu isi ulang.
- Isinya sekarang **sama persis** dengan tabel utama:
  - `wb` + `rombel` → `keu_wb`;
  - `keu_tag` → `keu_tagihan`;
  - `keu_trx` → `keu_transaksi`;
  - `keu_ker` → `keu_keringanan`.

  Pemeriksaan per baris menemukan 0 perbedaan.
- Aplikasi tidak membaca K1. Pemakainya hanya tiga, semuanya di database:
  - view `private.keu_rinci`: sisa per tagihan per siswa, dipakai uji kesamaan harian `keu_paritas_cek`;
  - `private.keu_kena`: siapa terkena tagihan;
  - `private.rf_hitung`: kredit promotor referral.
- Kredit referral dihitung oleh pemicu database pada `keu_sinkron`, yaitu setelah cermin disalin. Akibatnya kredit
  promotor menunggu putaran pemicu Apps Script berikutnya.
- Ada satu kolom yang tidak ada di tabel utama: `keu_tagihan.kecuali`. Isinya daftar siswa yang tidak terkena tagihan
  ujian umum karena sudah punya tagihan ujian pribadi. Nilainya dihitung Apps Script (`bpKecualiPasang_`) dan sekarang
  kosong untuk semua tagihan.

**K2, tampilan jadi**

- `keu_tampil` berisi 311 kunci (±1 MB):
  - Tagihan Saya per siswa (120);
  - tunggakan per siswa (130);
  - rincian per tagihan (24);
  - daftar transaksi dan laporan bulan ini dan bulan lalu;
  - arus, pajak, akun kas, dan kwitansi saya;
  - VA dan honor;
  - hak keuangan per staf.
- Semuanya dihitung Apps Script dengan fungsi yang sama seperti jalur Apps Script, lalu disalin. Lima belas RPC aplikasi
  membacanya selama salinannya segar. Bila tidak segar, aplikasi kembali ke Apps Script.
- Kesegaran dijaga oleh penanda "kotor", yang diberi Apps Script dalam dua cara:
  - setelah fungsi yang namanya cocok dengan pola `KSB.POLA_KOTOR`;
  - dari beberapa tempat lain (gateway, biaya standar).

  Penulis yang namanya tidak cocok pola tidak memberi penanda. Ini celah yang bisa membuat aplikasi menampilkan data
  basi.

**K3, antrean tulis**

- Ada dua RPC:
  - `keu_tulis`: bayar, keringanan, terima/tolak transfer;
  - `keu_trx_tulis`: catat dan batal transaksi.
- Alurnya:
  1. Supabase memeriksa hak dan sisa tagihan **dari `keu_tampil`**.
  2. Supabase mencatat ke `keu_antrean` dan langsung menjawab sukses.
  3. Apps Script menerapkan antrean dengan fungsi yang sama, termasuk notifikasi, aktivasi QR, referral, dan catatan
     aktivitas.
- Riwayat sejauh ini: 19 butir (6 bayar, 12 terima transfer, 1 tolak), tidak ada yang gagal.
- Kelemahannya: karena pemeriksaan membaca salinan K2, setiap penulisan membuat salinan basi sampai pemicu menyalin
  ulang. Selama itu `keu_tulis` menjawab "lama" dan aplikasi memakai Apps Script, yang lebih lambat (±15 detik).

## 3. Usulan

### 3a. K1 dipensiunkan sepenuhnya

- `keu_rinci`, `keu_kena`, dan `rf_hitung` membaca tabel utama secara langsung:
  - data siswa dari `wb` + `rombel`:
    - aktif bila status kosong atau Aktif;
    - calon bila status Calon;
    - program dan nama rombel diambil dari `rombel`;
  - tagihan dari `keu_tag`;
  - pembayaran dari `keu_trx` (Pemasukan, Disetujui);
  - keringanan dari `keu_ker`.
- Data "kecuali" disimpan di tabel kecil `keu_tag_kecuali (id_tagihan, id_wb)`. Apps Script mengirimnya hanya bila hasil
  `bpKecualiPasang_` berubah (dibandingkan lewat sidik). Inilah satu-satunya data turunan yang masih dikirim Apps Script.
- Kredit referral dihitung saat transaksi atau keringanan tersimpan: pemicunya pindah ke `keu_trx` dan `keu_ker`, satu
  kali per pernyataan. Kredit tidak lagi menunggu putaran pemicu.
- Apps Script berhenti mengirim cermin. Bagian cermin di `ksbData_`/`ksbSinkron_` dihapus, sehingga pemicu harian lebih
  ringan.
- `rfSbSinkron_` tidak lagi bergantung pada sinyal "cermin berubah". Kredit ditarik setiap 30 menit (aturan yang sudah
  ada) dan juga bila Supabase mencatat kredit yang belum ditarik (aturan baru).
- Uji kesamaan harian (`keu_paritas_cek`) tetap berjalan. Ia membandingkan rumus Apps Script (`keuRinci_`) dengan rumus
  SQL yang kini membaca tabel utama. Uji ini penting karena K3 (§3c) akan memakai rumus SQL itu.
- `keu_cermin_set`, `keu_sidik`, dan keempat tabel cermin dihapus dalam dua langkah (lihat §5) agar Apps Script lama
  tidak galat di masa peralihan.

### 3b. K2 tetap, dengan penanda basi otomatis

- `keu_tampil` tetap dihitung Apps Script. Memindahkan kelima belas tampilan ke SQL berarti menulis ulang perhitungan
  keuangan:
  - rincian tagihan dan Tagihan Saya, termasuk status transfer dan surat keterangan;
  - arus kas, pajak, akun kas;
  - honor dan VA.

  Pekerjaan itu perlu rancangan dan uji kesamaan per tampilan sendiri, jadi diusulkan menjadi 03d.
- Penanda basi diberi oleh **pemicu database**, bukan oleh Apps Script:
  - perubahan pada 14 tabel keuangan 03a/03b, `wb`, dan `rombel` menandai `kotor`;
  - perubahan pada `pengguna`, `peran`, dan `izin_peran` menandai `kotor_staf`.

  Dengan begitu semua penulis tertangkap, termasuk webhook, pemicu, dan fungsi yang namanya tidak cocok pola.
- `keu_segar` memeriksa kedua penanda.
- Apps Script tidak lagi memanggil `keu_kotor` untuk penulisan keuangan, sehingga hemat satu panggilan jaringan per
  fungsi tulis.
- `ksbKotorHon_` tetap dipakai, karena honor juga bergantung pada absensi dan jadwal yang masih tersimpan di Sheet.

### 3c. K3 memeriksa dari tabel utama

- Pemeriksaan pindah ke tabel utama:
  - sisa tagihan dari `keu_rinci`, dikurangi butir antrean yang belum diterapkan (status antre dan ID-nya belum ada di
    `keu_trx`/`keu_ker`);
  - pengajuan transfer dari `keu_tf` (status Menunggu);
  - transaksi yang akan dibatalkan dari `keu_trx`;
  - kategori dari `keu_kat`;
  - siswa dari `wb`.
- Beberapa hal tetap dibaca dari `keu_tampil` karena dihitung Apps Script dari izin per fitur:
  - hak keuangan staf;
  - daftar akun kas;
  - daftar pihak staf.

  Syaratnya, salinan harus dibuat setelah perubahan pengguna, peran, atau izin terakhir (`kotor_staf`). Penulisan
  keuangan tidak lagi membuatnya basi.
- Akibatnya, setelah satu penulisan, penulisan berikutnya tetap lewat Supabase yang cepat, tanpa menunggu pemicu.
- Penerapan ke tabel utama tetap dilakukan Apps Script lewat antrean. Alasannya, efek sampingnya ada di Apps Script:
  - notifikasi;
  - aktivasi QR;
  - referral;
  - catatan aktivitas;
  - akun kas bawaan.

## 4. Tidak termasuk (usulan 03d)

Rancangan 03 §5 menulis bahwa 03c juga mencakup "RPC aplikasi membaca langsung" dan "`keu_tulis` menulis langsung".
Dua hal itu diusulkan **dipisah ke 03d** karena keduanya berarti menulis ulang logika Apps Script di SQL:

- **Tulis langsung.** `keu_tulis` menyimpan transaksi sendiri, dan Apps Script hanya menjalankan efek samping.
  - Untungnya: tidak ada jeda antara jawaban "sukses" dan data benar-benar tersimpan, dan tidak ada butir antrean yang
    gagal diterapkan.
  - Biayanya: isi baris transaksi (uraian, sumber dana, tahun pelajaran, akun bawaan, kolom pajak) dan pembaruan
    `keu_tf` harus dibuat di SQL dan dijaga tetap sama dengan Apps Script.
- **Tampilan dari SQL.** Contohnya daftar transaksi untuk rentang tanggal apa pun, tunggakan, dan Tagihan Saya.

Juga tidak termasuk:

- arsip semester keuangan;
- perubahan aplikasi Flutter (tidak ada; versi aplikasi tidak naik).

## 5. Pelaksanaan (satu PR)

1. **SQL** (`supabase/rancangan/09_keu03c.sql`), diuji dulu dengan pola *begin … rollback*:
   - `keu_tag_kecuali`;
   - `keu_rinci`, `keu_kena`, dan `rf_hitung` membaca tabel utama;
   - pemicu kredit referral di `keu_trx`/`keu_ker`;
   - pemicu penanda `kotor` dan `kotor_staf`;
   - `keu_segar`, `keu_tertunda`, `keu_ada_tertunda`, `keu_tulis0`, dan `keu_trx_tulis0` diperbarui;
   - `keu_cermin_set` dibiarkan ada tetapi tidak berbuat apa-apa, agar Apps Script lama tetap berjalan sampai versi baru
     terunggah.

   Sebelum diterapkan, hasil `keu_rinci` baru dibandingkan dengan yang lama dan harus 0 beda.
2. **Apps Script:**
   - cermin tidak dikirim lagi;
   - "kecuali" dikirim bila berubah;
   - panggilan `ksbKotor_` keuangan dihapus;
   - `rfSbSinkron_` disesuaikan.
3. **Tes** `tool/tes_backend.js`:
   - bayar dua kali berturut-turut lewat Supabase tanpa jatuh ke "lama";
   - sisa memperhitungkan antrean;
   - pengecualian tagihan;
   - kredit referral terhitung saat transaksi masuk;
   - perubahan izin membuat hak basi.
4. **Setelah merge dan unggah:** migrasi kedua menghapus `keu_cermin_set`, `keu_sidik`, dan keempat tabel cermin.

## 6. Risiko

- Rumus SQL `keu_rinci` menjadi penentu sisa tagihan di K3. Ada dua pengaman:
  - uji kesamaan harian;
  - pemeriksaan ulang oleh Apps Script saat menerapkan antrean. Bila jumlah melebihi sisa, butir ditandai gagal dan
    dicatat dengan status PERIKSA, sama seperti sekarang.
- Tabel cermin yang sudah dihapus tidak kembali, tetapi isinya bisa dibuat ulang kapan saja dari tabel utama.
- Penanda `kotor` memakai jam database, sedangkan waktu salinan memakai jam Apps Script. Ini sama seperti sekarang, dan
  selisih jam ditutup oleh jeda 5 detik di `keu_segar`.

## 7. Keputusan yang diminta

1. **Lingkup 03c** adalah:
   - K1 dihapus;
   - K2 tetap dihitung Apps Script dengan penanda basi otomatis dari database;
   - K3 tetap memakai antrean tetapi memeriksa dari tabel utama.

   Tulis langsung dan tampilan SQL ditunda ke 03d. Ini mengubah rencana di Rancangan 03 §5.
2. **Pengecualian tagihan** disimpan di tabel kecil `keu_tag_kecuali`, dikirim Apps Script hanya bila berubah?
3. **Kredit referral** dihitung langsung saat transaksi atau keringanan tersimpan?
4. **Waktu:** dikerjakan sekarang, tetapi migrasi penghapusan tabel cermin (langkah 4) baru dijalankan setelah
   transaksi nyata pertama sejak 03a/03b terverifikasi?
5. Seperti sebelumnya: **satu PR**, dan uji 0 beda sebelum diterapkan?
