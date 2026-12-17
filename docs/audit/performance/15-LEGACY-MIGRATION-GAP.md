# 15 — Analisis Celah Migrasi

## 1. Verifikasi inventaris yang dilaporkan

Status diperiksa langsung dari kode aplikasi (`lib/`), Apps Script (`apps_script/`) dan daftar fungsi Supabase (187 fungsi `public`).

| Modul / fitur (dari permintaan) | Status sebenarnya | Bukti |
|---|---|---|
| Buat, ubah, nonaktifkan siswa | **Bergeser.** Satu baris lewat Supabase sejak PR #61 (aktif 17 Des); simpan/nonaktif **banyak** tetap AS | `ind_staf_simpan`, `ind_staf_nonaktif`; `waStafIndukSimpanBanyak` |
| Buat, ubah, nonaktifkan tutor | sama dengan siswa (tabel `tutor` di Data Induk) | `ind_staf_simpan` p_tabel |
| Kelola rombel | sama (tabel `rombel`) | idem |
| Pengaturan lembaga | sama (tabel `pengaturan`, bentuk tunggal) | `ind_staf_simpan` mendukung `tunggal` |
| Impor Dapodik | **AS** | `waAdminDapodikTerapkan` |
| Setujui/tolak pendaftaran mandiri | **Bergeser ke Supabase** (PR #61) | `pdm_staf_putus` |
| Setujui/tolak pendaftaran referral | **AS** | `waStafRefVerifLinkPutus` |
| Biodata | baca SB, tulis **AS** | `bio_staf_rombel`; `waStafBiodata*` |
| Wali kelas | **AS** | `waStafWaliSimpan` |
| Butir soal ujian | **Campuran:** simpan/hapus soal lewat SB (`km_staf_soal_*`); impor dan migrasi AS | `km_staf_soal_simpan` |
| Jadwal ujian, masa ujian | **AS** (baca sebagian dari salinan `staf_simpan`) | `waStafMasa*`, `waStafUjt*` |
| Kelayakan siswa | **AS** | `waStafKelayakan*` |
| Susulan, remedial | **AS** (pengajuan sebagian SB: `uj_ajukan`, `uj_aju_proses`) | `waUjianAjukan`, `waStafRemedial*` |
| Putusan manajemen | **AS** | `waPimpinanUjianPutusan` |
| UPK dan nilai lain | **AS** | `waStafNilaiUnit*` |
| Impor nilai Excel | **AS** | `NilaiSiswaXlsx.gs`, `waStafNilaiUnggah*` |
| Nilai unit | **AS** | `waStafNilaiUnit*` |
| Kenaikan kelas | **AS** | `waStafKenaikanSimpan` |
| Rapor | **AS** (siswa membaca salinan `br_menu`) | `waSiswaPencapaian`, `waStafLeger`, `waStafTranskrip` |
| Ubah transaksi | **AS** | `keu_trx_tulis` menjawab `lama` bila ada `id` |
| Unggah bukti foto | **AS + Drive** | idem bila ada `bukti` |
| PPN dan PPh | **AS** | idem bila `ppn.aktif`/`pph` |
| Mutasi keuangan | **AS** | `waStafKeuMutasi`, `waStafTagihanMutasi*` |
| Persetujuan pengeluaran | **AS** | `waStafKeuPutus` |
| Honor tutor, slip honor | baca SB (`hon_*`), tulis **AS** | `waStafHonor*`, `waStafHonorSlip` |
| Absensi tutor | **AS** | `waStafAbsenTutorCatat` |
| Kinerja tutor | **AS** | `waStafKinerja*` |
| Riwayat absensi | baca SB/AS | `bl_staf_absensi`, `waStafAbsenWbDaftar` |
| Pindai absen di luar jadwal | **AS** | `LUAR_JADWAL` di `waStafAbsenTutorCatat` |
| Materi tutor reguler | **Sudah SB-first** untuk simpan/hapus satu materi | `km_staf_simpan`, `km_staf_hapus` |
| Hapus massal | **AS** | `waStafMateriHapusMassal`, `waStafMediaAjarMassal` |
| Templat diskusi | **AS** | `waStafDiskusiTemplat*` |

**Koreksi terhadap inventaris yang dilaporkan:**
- **Sudah tidak sepenuhnya di AS:** materi tutor reguler (simpan/hapus satu materi), butir soal, pendaftaran mandiri, dan simpan satu baris Data Induk (PR #61, aktif 17 Des).
- **Sudah di Supabase sejak awal dan tidak perlu dimigrasi lagi:** transaksi keuangan sederhana, pembayaran tagihan, keringanan, putusan transfer, input nilai UTS/UAS, absensi harian, presensi WB, absensi siswa, jawaban, serta mulai/kirim/detak ujian. Semuanya Supabase-first.

## 2. Operasi lama tambahan (tidak ada di daftar)

| Kelompok | Fungsi tulis AS (contoh) | Jumlah fungsi tulis terdeteksi |
|---|---|---|
| Referral, mitra, MOU, penarikan saldo, promosi | `waStafMou*`, `waStafRefTarik*`, `waStafMitra*`, `waRefBayar`, `waAdminPromosiSimpan` | 23 |
| Jadwal, pemetaan, pengampu, agenda, usulan | `waStafPemetaan*`, `waStafPengampu*`, `waStafAgenda*`, `waStafUsulan*` | 16 |
| Kurikulum, RPP, media ajar, kerangka, AI Gemini | `waStafKurikulum*`, `waStafRppSimpan`, `waStafMediaAjar*`, `waAdminKerangka*`, `waStafAi*` | ±15 |
| Pengguna, peran, izin, sinkron SIM | `waAdminSimpanPengguna`, `waAdminPeran*`, `sinkronSimSetara` | ±6 |
| Tagihan (buat, hapus, impor, biaya standar, VA, link bayar) | `waStafTagihan*`, `waStafVaCustom*`, `waStafTagihanBiayaStandar*` | ±14 |
| Pembayaran siswa dan gateway | `waSiswaBayarOnline/Transfer/Gabungan`, `dokuNotif_`, `refWebhook_`, `gwRekonsiliasi_` | ±6 |
| PIN, email, verifikasi akun siswa | `waSiswaPinBuat`, `waSiswaLupaPin*`, `waSiswaEmail*`, `waDaftarVerifikasi` | 7 |
| Pakta integritas | `waSiswaPakta`, `waSiswaPaktaCek` (baca) | 2 |
| Arsip semester, tahun ajaran, kaldik | `Arsip.gs`, `waAdminTa*` | ±8 |
| Broadcast, notifikasi | `waAdminBroadcastKirim/Tarik` | 2 |
| Pemeliharaan, rilis, galat | `waAdminRilis*`, `waStafMaintenanceAtur`, `waAdminCekDataTindak`, `waAdminGandaGabung` | ±8 |
| Dokumen dan PDF | `waStafHtmlPdf`, `waStafIndukCetak`, `waStafKelulusanCetak`, `waStafTagihanCetak`, kwitansi, surat keterangan | ±10 |
| Unit belajar, data offline, aktivasi QR | `waStafUnit*`, `waAdminOfflineTerapkan`, `waStafAqrAtur*` | ±8 |
| Pemicu latar belakang | `bljPemicu` (±21 sub-pemicu), `sinkronSimSetara`, rekonsiliasi gateway, otomatis nilai, cadangan mingguan, arsip harian, notifikasi harian | 11 pemicu |

**Total terdeteksi di aplikasi:**
- ±238 fungsi tulis AS. Hanya ±36 yang punya jalur Supabase di layar yang sama (heuristik nama fungsi + pola `??`).
- ±366 fungsi baca AS. Sebagian besar baca siswa yang sering sudah punya salinan Supabase.

## 3. Celah per kategori

| Kategori | Celah | Bukti |
|---|---|---|
| API backend | Tidak ada RPC untuk: kelola ujian staf (masa, slot, jadwal, kelayakan, susulan, remedial, putusan), leger/impor nilai, rapor/transkrip, mutasi/pajak/bukti keuangan, honor (tulis), absensi tutor, referral link, pakta, jadwal/pemetaan, kurikulum/media ajar | daftar 187 fungsi `public` |
| Tabel database | Tidak ada tabel **sumber** di Supabase. Semua tabel adalah salinan (`*_tampil`, `m_*`, `keu_*` cermin) atau antrean. Tidak ada tabel normal untuk transaksi, tagihan, nilai, absensi tutor, jadwal, atau referral dengan kunci asing | `keu_transaksi.tanggal` bertipe `text`; salinan JSON per kunci di `ind_tampil`/`keu_tampil`/`nl_tampil` |
| Logika bisnis | Perhitungan rapor/nilai akhir/kehadiran (`nilRaporWb_`), kelayakan ujian, honor, pajak dan rekap hanya ada di JavaScript AS | `ApiFlutter.gs`, `Kelayakan.gs`, `Honor*` |
| Aturan validasi | **Terduplikasi** (JS dan PL/pgSQL) untuk Data Induk, pendaftaran mandiri, transaksi, dan mulai ujian; tidak ada uji kesetaraan otomatis antara keduanya | PR #61, `keu_trx_tulis`, `uj_mulai` |
| Kontrol otorisasi | RPC memeriksa peran lewat `private.tanda_staf`/`ind_staf` (peran Admin/Superadmin/KS); **peran khusus (izin per fitur)** belum didukung di Supabase → `lama` | `private.ind_staf`: "tanpa peran khusus" |
| Operasi transaksional | Langkah multi-tab di AS tidak atomik: referral link (WB + tagihan + transaksi + PDF + email), mutasi tagihan, impor Dapodik. Supabase transaksional, tetapi penerapan ke Sheets tidak | `waStafRefVerifLinkPutus`, `gwSelesai_` |
| Penyimpanan berkas | Hanya Google Drive; belum ada Supabase Storage atau object storage. Bukti transfer, foto dan PDF dibuat/disimpan AS | 66 rujukan `DriveApp` |
| Pekerja latar belakang | Satu-satunya pekerja adalah Apps Script (`waSbAntrean`, `bljPemicu`). Tidak ada pekerja untuk impor/ekspor/PDF di luar AS. Tidak ada antrean mati (*dead-letter*) atau batas percobaan | `bl_antrean_ambil` |
| Uji otomatis | Ada: `tes_backend.js` (178 uji, AS dengan tiruan), `tes_referral_link.js` (35), `flutter test` (29). **Tidak ada uji RPC SQL** (pgTAP atau sejenis), dan tidak ada uji kesetaraan AS↔SB | `tool/`, tidak ada berkas `.sql` |
| Skema dalam kontrol versi | **108 migrasi** tercatat di Supabase (17 Nov – 17 Des 2026), tetapi **0 berkas SQL di repositori** | `supabase_migrations.schema_migrations` |
| Ketergantungan lama tersisa | Token sesi AS tetap wajib (siswa memperpanjang tiap 4 jam); webhook pembayaran ke AS; email lewat MailApp (kuota konsumen ±100 penerima/hari); PDF lewat Drive | `waPulihSesiSiswa`, `refWebhook_`, `MailApp` |

## 4. Matriks migrasi

**Skala**
- Dampak kinerja dan risiko bisnis: T = tinggi, S = sedang, R = rendah.
- Prioritas: P1 (paling dulu) sampai P4.
- Upaya: perkiraan hari kerja satu pengembang yang memahami sistem, termasuk uji.

| # | Modul | Fitur | Baca kini | Tulis kini | Target | Status | Ketergantungan | Dampak kinerja | Risiko bisnis | Prioritas | Upaya |
|---|---|---|---|---|---|---|---|---|---|---|---|
| 1 | Ujian (siswa) | Cek pakta integritas | AS | AS | RPC SB + salinan pakta | belum | salinan PAKTA INTEGRITAS, tanda siswa | **T** (setiap mulai ujian, E102 saat puncak) | T (siswa tertahan masuk ujian) | **P1** | 2–3 |
| 2 | Ujian (siswa) | Kurangi cadangan `waMulaiUjian`/`waStatusUjian` | SB → AS | SB → AS | Pesan penolakan langsung dari `uj_mulai`/`uj_status`; AS hanya untuk kasus yang benar-benar butuh | sebagian | catat `alasan` dulu; teks pesan galat setara | **T** (±⅓ mulai ujian, 10–25 dtk) | T | **P1** | 3–5 |
| 3 | Platform | Pemantauan pemicu dan kuota | — | — | Catat lama `bljPemicu`, `sinkronSimSetara`, `waSbAntrean` (kerja vs tunggu), UrlFetch/email per hari | belum | — | tidak langsung | **T** (kuota 90 menit pemicu bisa habis tanpa tanda) | **P1** | 1–2 |
| 4 | Antrean | Batas percobaan + antrean mati + alasan cadangan | — | — | kolom `percobaan`, `galat_terakhir`; berhenti mengulang sesudah N kali; laporan | belum | — | S | T (butir beracun diulang tanpa henti) | **P1** | 1–2 |
| 5 | Keuangan | Kunci idempoten transaksi | SB | SB/AS | `p_kunci` dari klien (UUID per form), unik di antrean + TRANSAKSI | belum | aplikasi + `keu_trx_tulis` + AS | R | **T** (transaksi ganda saat E105) | **P1** | 1–2 |
| 6 | Keuangan | Kunci pada webhook Midtrans pendaftaran | — | AS | `LockService` + cek ulang di dalam kunci, seperti `gwSelesai_` | belum | — | R | T (catat kas ganda) | **P1** | 0,5 |
| 7 | Nilai | Rapor/pencapaian/transkrip/leger | SB `br_menu` / AS | — | Hitung di Postgres dari tabel nilai & absensi semester berjalan (fungsi/MV) | belum | tabel nilai & absensi normal di SB; aturan nilai | **T** (30–270 dtk) | S | **P2** | 8–12 |
| 8 | Ujian (staf) | Masa, slot, jadwal, kelayakan, susulan, remedial, putusan | AS (+ `staf_simpan`) | AS | RPC SB + antrean | belum | model data ujian di SB (sebagian ada: `uj_*`) | S–T (8–80 dtk) | T (masa ujian) | **P2** | 15–25 |
| 9 | Platform | Kunci per sumber daya (bukan satu kunci skrip) | — | AS | Kunci per modul (CacheService mutex atau `getDocumentLock` per spreadsheet) atau pindahkan tulis ke SB | belum | — | S–T saat puncak | S | **P2** | 3–5 |
| 10 | Sinkronisasi | Salinan inkremental untuk tab besar (Baca Materi, Jawaban, Absensi) | — | — | kirim per perubahan (antrean) bukan seluruh tabel | sebagian | — | S (statement timeout) | R | P2 | 2–4 |
| 11 | Pendaftaran | Persetujuan referral link | AS | AS | SB untuk keputusan + antrean untuk tagihan/PDF/email | belum | salinan REFERRAL DAFTAR; PDF & email tetap AS | S (21–24 dtk, jarang) | T (uang + akun) | P3 | 5–8 |
| 12 | Keuangan | Ubah transaksi, mutasi, persetujuan pengeluaran, pajak | SB | AS | SB + antrean; bukti ke Storage | belum | aturan pajak di SB; penyimpanan berkas | R–S | **T** | P3 | 8–12 |
| 13 | Honor | Hitung, setujui, bayar, slip | SB / AS | AS | SB + antrean; PDF tetap AS | belum | rekap honor dari absensi tutor | S | T | P3 | 6–10 |
| 14 | Absensi | Absensi tutor, kinerja, di luar jadwal | AS | AS | SB + antrean (pola `ah_staf_*`) | belum | jadwal & pemetaan di SB | R–S | S | P3 | 4–6 |
| 15 | Nilai | Leger/impor Excel/nilai unit/diskusi/kenaikan | AS | AS | parsing Excel di klien atau pekerja; tulis batch lewat SB | belum | #7 | S (30–84 dtk) | S | P3 | 6–10 |
| 16 | Data Induk | Impor Dapodik, simpan/nonaktif banyak | AS | AS | SB batch + antrean | sebagian (satu baris di PR #61) | PR #61 | R | S | P4 | 3–5 |
| 17 | Pembelajaran | Hapus massal, media ajar, templat diskusi, kurikulum | AS | AS + Drive | SB + Storage | belum | penyimpanan berkas | R | R | P4 | 6–10 |
| 18 | Jadwal | Pemetaan, pengampu, agenda, usulan | AS | AS | SB + antrean | belum | — | R | S | P4 | 5–8 |
| 19 | Referral, mitra | MOU, penarikan, promosi | AS | AS | tetap AS (jarang dipakai) | — | — | R | S | P4 | — |
| 20 | Dokumen | PDF, email | AS + Drive/MailApp | AS | **tetap AS** (otomasi non-kritis) atau layanan email transaksional bila kuota menjadi masalah | — | — | R | S | — | — |
| 21 | Repositori | Skema & fungsi Supabase dalam kontrol versi | — | — | `supabase/migrations/*.sql` dari skema produksi (`pg_dump --schema-only`) | belum | — | — | **T** (pemulihan bencana) | **P1** | 1 |
| 22 | Uji | Uji RPC SQL + uji kesetaraan AS↔SB untuk validasi terduplikasi | — | — | pgTAP atau skrip SQL dalam transaksi rollback di CI | belum | #21 | — | T | P2 | 3–5 |
