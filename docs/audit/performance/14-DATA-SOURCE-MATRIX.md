# 14 — Matriks Sumber Data

**Singkatan**
- **AS** = Apps Script.
- **SB** = Supabase.
- **Sheets** = spreadsheet utama. Semua tab ada di satu file; tab Data Induk dan tab e-learning hidup berdampingan.
- **Antrean** = `bl_antrean`/`keu_antrean` → `waSbAntrean`.
- **Pemicu** = `bljPemicu` tiap 10 menit.

**Catatan umum**
- Sumber kebenaran untuk **semua** modul adalah Sheets. Satu-satunya pengecualian adalah status ujian yang sedang berlangsung: di sana Supabase memimpin dan Sheets menyusul.
- "Cadangan AS" berarti aplikasi memanggil AS bila RPC menjawab `{lama:true}`, gagal, atau salinannya basi.

## 1. Data Induk dan akun

| Fitur | Baca | Tulis | RPC Supabase | Fungsi AS | Tab Sheets / tabel SB | Sinkron/asinkron | Sinkronisasi | Galat & ulang |
|---|---|---|---|---|---|---|---|---|
| Daftar WB/tutor/rombel/mapel/pengaturan | SB → cadangan AS | — | `ind_staf_daftar` | `waStafIndukDaftar` | WARGA BELAJAR, TUTOR, SIM ROMBEL, SIM MAPEL, PROGRAM, PENGATURAN / `ind_tampil` | — | `itsPemicu_` (sidik) | basi → AS |
| Simpan/nonaktif satu baris | SB | SB → antrean → Sheets (PR #61, aktif sejak 17 Des: bendera `manual` sudah ada di salinan) | `ind_staf_simpan`, `ind_staf_nonaktif` | `waStafIndukSimpan` (cadangan), `itsIndSimpan_` | sama | asinkron | antrean; `ind_tulis` melindungi dari pemicu | gagal → Log Galat + `ind_kotor`; jenis baru dijaga bendera `manual` |
| Simpan banyak / nonaktif banyak | AS | AS | — | `waStafIndukSimpanBanyak`, `waStafIndukNonaktifBanyak` | sama | sinkron | sesudah tulis → salinan | galat ke pengguna |
| Impor Dapodik | AS | AS | — | `waAdminDapodikPratinjau/Terapkan` | WARGA BELAJAR, SIM ROMBEL | sinkron (±8 dtk) | `iksIndukSegera_` | galat ke pengguna |
| Impor pemutakhiran data | AS | AS | — | `waAdminImporPemutakhiran*` | WARGA BELAJAR (+ spreadsheet luar `openById`) | sinkron | sesudah tulis | — |
| Data Induk → data e-learning | — | AS | — | `sinkronSimSetara` (pemicu 15 menit), `waAdminSinkronSiswa*` | SIM * → Rombel, Mapel, Siswa, Pengguna | asinkron | **salinan satu arah di dalam Sheets** | `tryLock`; dilewati bila kunci sibuk |
| Unit belajar | AS | AS | — | `waStafUnit*` | UNIT BELAJAR, UNIT SISWA, RIWAYAT UNIT SISWA | sinkron | — | — |
| Login siswa | SB → cadangan AS | log via antrean | `siswa_masuk`, `br_sesi_pulih` | `waLogin`, `waPulihSesiSiswa` | Siswa / `private.siswa_kred`, `bl_siswa` | — | `siswa_kred_sinkron` | — |
| Login staf | SB → cadangan AS | log via antrean | `staf_masuk` | `waStafLogin`, `waStafMasukGoogle` | Pengguna, SIM PENGGUNA / `penanda` | — | — | — |
| Pengguna, peran, izin | AS | AS | — | `waAdminSimpanPengguna`, `waAdminPeran*` | Pengguna, Peran, Izin Peran | sinkron | `ntBasiSemua_` | menghapus semua cache AS |
| Biodata WB | SB (`bio_staf_rombel`) / AS | AS | `bio_staf_rombel` | `waStafBiodata*` | BIODATA WB | sinkron | — | — |
| Wali kelas | AS | AS | — | `waStafWaliSimpan` | SIM ROMBEL | sinkron | — | — |

## 2. Pendaftaran

| Fitur | Baca | Tulis | RPC | Fungsi AS | Tab | Sinkron? | Sinkronisasi | Galat |
|---|---|---|---|---|---|---|---|---|
| Pendaftaran mandiri: daftar | SB → AS | — | `pdm_staf_daftar` | `waStafDaftarMandiri` | PENDAFTARAN MANDIRI / `ind_tampil` `pdm:*` | — | `itsPemicu_` | basi → AS |
| Pendaftaran mandiri: setujui/tolak | SB | SB → antrean → AS (akun, email) | `pdm_staf_putus` | `waStafDaftarMandiriPutus` (cadangan), `itsPdmPutus_` | PENDAFTARAN MANDIRI, Siswa | asinkron | antrean | putusan ulang = `sudah`; gagal → Log Galat |
| Pendaftaran referral: verifikasi link | AS | AS | — | `waStafRefVerifLink*` | REFERRAL DAFTAR (52 kolom), WARGA BELAJAR, TAGIHAN, TRANSAKSI + PDF Drive + email | **sinkron 21–24 dtk** | sesudah tulis | galat ke pengguna; langkah tidak transaksional |
| Pembayaran pendaftaran (QRIS) | — | AS (webhook) | — | `refWebhook_` | REFERRAL DAFTAR, TRANSAKSI | sinkron | `ksbKotor_` | cek-lalu-tulis **tanpa kunci** |
| Mitra, promotor, MOU, penarikan saldo | AS | AS | `rf_*` (aturan, kredit) | `waStafMou*`, `waStafRefTarik*`, `waStafMitra*` | REFERRAL *, MITRA PROMOTOR, PENAWARAN MITRA | sinkron | — | — |

## 3. Ujian

| Fitur | Baca | Tulis | RPC | Fungsi AS | Tab / tabel | Sinkron? | Sinkronisasi | Galat |
|---|---|---|---|---|---|---|---|---|
| Status ujian siswa | SB → cadangan AS (20–26 dtk) | — | `uj_status` | `waStatusUjian` | Materi, Soal Ujian, Hasil Ujian / `uj_status` | — | `ujsPemicu_`, `uj_status_set` | basi → AS |
| Mulai ujian | SB → cadangan AS (10–25 dtk) | SB → antrean | `uj_mulai` | `waMulaiUjian`, `ujsCerminMulai_` | Percobaan Ujian, Akses Ujian, PERANGKAT UJIAN / `uj_status`, `uj_paket`, `uj_perangkat` | asinkron | antrean (median 11 dtk) | `{lama, alasan}` → AS; alasan tidak dicatat |
| Detak, lapor pelanggaran | SB | SB → antrean | `uj_detak`, `uj_lapor` | `waUjianDetak` (cadangan) | PELANGGARAN UJIAN / `uj_detak` | asinkron | antrean | — |
| Kirim jawaban ujian | SB | SB → antrean | `uj_kirim` | `waSubmitUjian` (cadangan), `ujsCerminKirim_` | Hasil Ujian / `uj_hasil` | asinkron | antrean (median 19 dtk, p95 65 dtk) | ulang tiap 3 menit tanpa batas |
| Pakta integritas | **AS saja** | AS | — | `waSiswaPaktaCek`, `waSiswaPakta` | PAKTA INTEGRITAS | sinkron | — | E102 saat puncak |
| Kartu ujian, kisi, kelayakan (siswa) | SB `br_menu` → AS | — | `br_menu_baca` | `waSiswaKartuUjian`, `waSiswaKisi`, `waSiswaKelayakan` | banyak tab | — | `bmSimpan_` sesudah AS | basi → AS latar belakang |
| Pengawas: pantau, berita acara, penugasan | SB | SB → antrean / AS | `pw_pantau2`, `pw_ba_*`, `pw_penugasan_*`, `ss_pantau` | `waStafPengawas*` | ABSEN PENGAWAS, BERITA ACARA UJIAN, PENUGASAN ONLINE / `pw_*` | campuran | antrean `ujian_pw` | — |
| Masa ujian, slot, jadwal unit, sanksi, lokasi, perangkat | AS (+ salinan `staf_simpan`) | AS | `staf_simpan_baca`, `uj_sanksi_*` | `waStafMasa*` (±20 fungsi) | MASA UJIAN, SLOT UJIAN, JADWAL UNIT UJIAN | sinkron | `ssSimpan_` | — |
| Kelayakan, tugas tambahan | AS | AS | — | `waStafKelayakan*` | PERMOHONAN KELAYAKAN, TUGAS TAMBAHAN | sinkron (≤62 dtk) | `bmSetelahFn_` | — |
| Susulan / remedial / pengajuan | AS | AS | `uj_aju_proses`, `uj_ajukan` (sebagian) | `waUjianAjukan`, `waStafRemedial*`, `waStafUjt*` | Pengajuan Ujian, Permohonan Ujian, RENCANA REMEDIAL | sinkron | — | — |
| Putusan pimpinan | AS | AS | — | `waPimpinanUjianPutusan`, `waAdminTutorKeputusan` | Pengajuan Ujian | sinkron | — | — |
| Kode ujian, token | SB/AS | SB | `uj_kode_*`, `uj_token_set` | `waStafKodeDaruratBuat` | KODE DARURAT / `uj_kode`, `uj_token` | campuran | — | — |

## 4. Nilai

| Fitur | Baca | Tulis | RPC | Fungsi AS | Tab | Sinkron? | Sinkronisasi | Galat |
|---|---|---|---|---|---|---|---|---|
| Input nilai UTS/UAS | SB (`nl_staf_kelas`) | SB → antrean | `nl_staf_input` | `waStafNilaiInput` (cadangan), `nsbInput_` | NILAI / `nl_tampil` | asinkron | antrean | — |
| Rekap nilai | SB → AS | — | `nl_staf_rekap` | `waStafNilaiRekap` (24–34 dtk) | NILAI, ASESMEN, Absensi | — | `nsbPemicu_` | basi → AS |
| Leger, impor Excel, unggah | AS | AS | — | `waStafNilaiLeger*`, `waStafNilaiUnggah*` (`NilaiSiswaXlsx.gs`) | NILAI | sinkron (≤84 dtk) | `nsbSesudah_` | — |
| Nilai unit, UPK | AS | AS | — | `waStafNilaiUnit*` | NILAI UNIT | sinkron | — | — |
| Nilai diskusi, templat | AS | AS | `bdn_baca` (belum dinilai) | `waStafDiskusi*` | Penilaian Diskusi, Jawaban | sinkron (≤64 dtk) | — | — |
| Kenaikan kelas | AS | AS | — | `waStafKenaikanSimpan` | KENAIKAN KELAS | sinkron | — | — |
| Rapor, transkrip, pencapaian | SB `br_menu` (siswa) / AS | — (PDF) | `br_menu_baca` | `waSiswaPencapaian` (≤268 dtk), `waStafTranskrip` (≤99 dtk), `waStafLeger` | NILAI, Absensi, ujian + Drive | — | `bmSimpan_` | E101/E102 di jalur lambat |
| Aturan nilai, asesmen, catatan internal | AS | AS | — | `waAdminNilaiAturanSimpan`, `waStafAsesmen*`, `waStafCatatanNilai` | JENIS ASESMEN, ASESMEN, CATATAN NILAI INTERNAL | sinkron | — | — |

## 5. Keuangan dan honor

| Fitur | Baca | Tulis | RPC | Fungsi AS | Tab | Sinkron? | Sinkronisasi | Galat |
|---|---|---|---|---|---|---|---|---|
| Ringkasan, transaksi, buku kas, laporan, pajak (baca) | SB → AS | — | `keu_trx_daftar`, `keu_laporan`, `keu_pajak`, `keu_arus`, `keu_akun_kas` | `waStafKeu*` | TRANSAKSI, KATEGORI KEUANGAN / `keu_tampil`, `keu_transaksi` | — | `ksbPemicu_` (sidik) | basi → AS |
| Transaksi baru (tanpa bukti/pajak) | SB | SB → antrean | `keu_trx_tulis` | `waStafKeuSimpan` (cadangan) | TRANSAKSI | asinkron (median 12 dtk) | `keu_antrean` | **tanpa kunci idempoten klien** |
| Ubah transaksi, bukti foto, PPN/PPh | AS | AS + Drive | — (`keu_trx_tulis` menjawab lama) | `waStafKeuSimpan`, `waStafKeuPajakAturan` | TRANSAKSI + Drive | sinkron | `ksbKotor_` | — |
| Bayar tagihan, keringanan, putus transfer | SB | SB → antrean | `keu_tulis` | `waStafTagihanBayar`, `waStafTagihanTransferPutus` (cadangan) | TAGIHAN, KERINGANAN TAGIHAN, TAGIHAN TRANSFER | asinkron | `keu_antrean` | — |
| Mutasi, batal, setujui pengeluaran, akun | AS | AS | — | `waStafKeuMutasi`, `waStafKeuPutus`, `waStafKeuBatal`, `waStafKeuAkunSimpan` | TRANSAKSI | sinkron | — | — |
| Tagihan (buat, hapus, impor, biaya standar, VA) | AS | AS | `keu_tagihan_*` (baca) | `waStafTagihan*`, `waStafVaCustom*` | TAGIHAN, BIAYA STANDAR, VA CUSTOM, GATEWAY ORDER | sinkron | — | — |
| Bayar online siswa (DOKU/Midtrans) | AS | AS + webhook | `keu_tagihan_saya` (baca) | `waSiswaBayar*`, `dokuNotif_`, `gwSelesai_`, `gwRekonsiliasi_` (pemicu jam) | GATEWAY ORDER, TRANSAKSI | sinkron | rekonsiliasi tiap jam | DOKU: kunci + cek invoice ganda |
| Kwitansi | SB/AS | AS (+ Drive PDF) | `keu_kwitansi_saya` | `waStafKwitansi*`, `kwTerbitkanInti_` | KWITANSI | sinkron | — | — |
| Honor tutor, slip | SB (`hon_*`) / AS | AS | `hon_rekap`, `hon_saya`, `hon_tunggakan` | `waStafHonor*`, `waStafHonorSlip` | REKAP HONOR, PEMBAYARAN HONOR | sinkron | `keu_kotor_hon` | — |

## 6. Absensi

| Fitur | Baca | Tulis | RPC | Fungsi AS | Tab | Sinkron? | Sinkronisasi | Galat |
|---|---|---|---|---|---|---|---|---|
| Absensi siswa per materi | SB | SB → antrean | `bl_absen_isi` | `waAbsenIsi` (cadangan), `bljSalinAbsensi_` | Absensi (21k baris) | asinkron | antrean | cek ganda sebelum tulis |
| Presensi WB (QR/manual) | SB | SB → antrean | `abs_wb_baca`, `abs_wb_tulis` | `waStafAbsenWbCatat` (cadangan), `absWbSalinBanyak_` | PRESENSI WB | asinkron (median 7 dtk) | antrean | — |
| Absensi harian staf | SB | SB → antrean | `ah_staf_*` | `waStafAbsenHarian*` | PRESENSI HARIAN | asinkron | antrean | — |
| Absensi tutor, di luar jadwal | AS | AS | — | `waStafAbsenTutorCatat` | Kehadiran, BUKTI ABSENSI | sinkron | — | `LUAR_JADWAL` → minta alasan |
| Kinerja tutor | AS | AS | — | `waStafKinerja*` | KINERJA TUTOR | sinkron | — | — |
| Kepala sekolah, izin | AS | AS | — | `waStafKs*` | PRESENSI KS | sinkron | — | — |
| Riwayat kehadiran | SB/AS | — | `bl_staf_absensi` | `waStafAbsenWbDaftar` | Absensi, PRESENSI WB | — | — | — |

## 7. Pembelajaran

| Fitur | Baca | Tulis | RPC | Fungsi AS | Tab | Sinkron? | Sinkronisasi | Galat |
|---|---|---|---|---|---|---|---|---|
| Materi siswa | SB snapshot → AS latar belakang | — | `materi_snapshot_baca2` | `waGetMateri` | Materi, Soal Ujian / `materi_snapshot`, `km_materi` | — | `iksMateriSesudah_` | — |
| Kirim jawaban/diskusi siswa | SB | SB → antrean | `bl_jawaban_kirim` | `waSubmitJawaban` (cadangan), `bljSalinJawaban_` | Jawaban (21k baris) | asinkron | antrean | upsert berdasarkan (materi, nama) |
| Simpan/hapus materi & soal | SB → AS | SB → antrean | `km_staf_simpan`, `km_staf_soal_*`, `km_staf_hapus` | `waStafMateriSimpan`, `waStafSoalSimpan` (cadangan) | Materi, Soal Ujian | asinkron | antrean `km_tulis` | — |
| Hapus massal, media ajar, kurikulum, RPP, AI | AS | AS + Drive + Gemini | — | `waStafMateriHapusMassal`, `waStafMediaAjar*`, `waStafKurikulum*`, `waStafRppSimpan`, `waStafAi*` | MEDIA AJAR, Kurikulum, RPP, Kerangka Kurikulum | sinkron | — | — |
| Templat diskusi | AS | AS | — | `waStafDiskusiTemplat*` | Draft Diskusi, Penilaian Diskusi | sinkron (≤43 dtk) | — | — |
| Buka sesi siswa | SB | SB → antrean | `bl_staf_buka_*` | `iksBukaSalin_` | Buka Sesi | asinkron | antrean | idempoten (ID) |
| Pemetaan, jadwal, pengampu, agenda, usulan | AS | AS | `km_pengampu` (baca) | `waStafPemetaan*`, `waStafJadwal*`, `waStafPengampu*`, `waStafAgenda*`, `waStafUsulan*` | PEMETAAN, JADWAL, ENROLL MAPEL, AGENDA LEMBAGA, USULAN JADWAL | sinkron | — | — |

## 8. Lain-lain

| Fitur | Baca | Tulis | Fungsi | Catatan |
|---|---|---|---|---|
| Notifikasi | `nt_cek` → `waNotifCek` | AS | `waAdminBroadcastKirim` | Notifikasi (24k baris), Broadcast; polling |
| Ruang belajar / chat | `ruang_*` → `waRuangCek` | SB + AS | `ruang_pesan_tambah` | RUANG BELAJAR, Chat |
| Beranda siswa/staf | `br_beranda`, `br_staf_beranda` → AS | — | `waSiswaBeranda`, `waStafBeranda` | salinan dihitung AS |
| Arsip semester | AS | AS | `Arsip.gs` | spreadsheet arsip terpisah (`openById`); hanya dibaca |
| Kinerja, galat, log | — | AS | `perfSetelah_`, `pmlCatatGalat_`, `catat_` | KINERJA SERVER, Log Galat, Log Aktivitas (18,5k baris) |
| Rilis & pemeliharaan | AS | AS | `waAdminRilis*`, `waStafMaintenanceAtur` | GitHub API, `app_info` |
