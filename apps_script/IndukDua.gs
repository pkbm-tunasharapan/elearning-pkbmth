// ============================================================================
// Rancangan 02: rombel, tutor, mapel, enroll mapel, program di Supabase (public.rombel, tutor, mapel,
// enroll_mapel, program). Rancangan 02b: unit belajar, ruang belajar, pengaturan lembaga (unit_belajar,
// ruang_belajar, pengaturan). Rancangan 02d: Peran, Izin Peran, TUGAS TAMBAHAN (kunci turunan, in2IdTurunan_). Rancangan 02c: akun staf, tab Pengguna (public.pengguna; kode akses HANYA hash,
// in2KodeHash_; kaitan di getSheetMentah_, sehingga getSheet/getSheetData('Pengguna') membaca tabel maya).
// Rancangan 03b: REKAP/PEMBAYARAN/SLIP HONOR, KWITANSI, VA CUSTOM, GATEWAY ORDER (kaitan gwTab_), AKTIVASI QR, BIAYA STANDAR,
// DISPENSASI BAYAR UJIAN (kaitan muTab_) -> keu_hon/hon_bayar/slip/kw/va/gw/aqr/bs/dis; nomor kwitansi/slip dari keu_nomor
// (in2NomorTerakhir_); pekerjaan berkunci membaca segar & menyimpan sebelum kunci dilepas (in2KeuDalamKunci_).
// Rancangan 04: REFERRAL DAFTAR/SALDO/TARIK/PROMOTOR/NOTIF/KODE, PENDAFTARAN MANDIRI, Pendaftaran Rombel, MITRA PROMOTOR, PENAWARAN MITRA
// -> ref_*/pdm/pend_rombel/mitra/mitra_tawar (IN2.REF; kaitan rfTab_, rlTabKode_, pdmTab_, mtrTab_, pmTab_, getSheetMentah_).
// Rancangan 04b: Siswa, PIN Siswa, Profil Akun, Siswa Nonaktif -> siswa/siswa_pin/profil_akun/siswa_nonaktif (IN2.SIS; kaitan
// getSheetMentah_, pinSheet_, profilSheet_).
// Rancangan 03a: keuangan inti (KATEGORI KEUANGAN, TAGIHAN, KERINGANAN TAGIHAN, TAGIHAN TRANSFER, TRANSAKSI -> keu_kat/tag/ker/tf/trx);
// dimuat terpisah dari data induk; tulisan satu fungsi aplikasi dikirim sekaligus (in2KeuAtomik_ dari doPost & antrean K3). Sakelar PER JENIS: private.konfig 'induk2_sumber' = 'supabase' dan
// 'induk2_sumber_tabel' = daftar jenis yang utama (RPC induk2_mode, cache 60 detik). Jenis lain tetap bayangan.
//
// Sakelar mati (BAYANGAN, Sheet utama):
// - in2Kirim_: isi lima tab dikirim ke induk2_bayangan_set bila sidiknya berubah (pemicu + sesudah simpan
//   Data Induk). Baris yang melanggar aturan (relasi, unik) dilaporkan ke Log Galat sekali sehari.
// - in2Paritas_: sekali sehari Sheet dibandingkan dengan Supabase per kolom -> induk2_paritas.
// Sakelar hidup (UTAMA, Supabase utama) - sama dengan Data Induk WB (IndukWbUtama.gs):
// - absBaca_/simTab_ untuk kelima tab = TABEL MAYA dari induk2_semua; t.sh = LEMBAR TIRUAN yang
//   menerjemahkan setValue(s)/appendRow/deleteRow menjadi induk2_tulis (hanya kolom yang berubah).
// - Supabase tidak terjangkau: baca salinan Sheet, tulis ditolak.
// - in2Salin_ (pemicu): Sheet ditulis ulang dari Supabase; ubahan langsung di Sheet dicatat lalu ditimpa.
// Editor: in2Uji() = daftar jenis utama + salin paksa (jenis utama) + kirim/paritas (jenis bayangan).
// ============================================================================
var IN2 = {
  TABEL: {
    program: { tab: 'PROGRAM', kol: [['KODE PROGRAM', 'kode'], ['NAMA PROGRAM', 'nama'], ['SETARA', 'setara']] },
    tutor: { tab: 'TUTOR', awalan: 'TT-', bool: { aktif: 1, pribadi: 1 },
      kol: [['ID TUTOR', 'id'], ['NIK', 'nik'], ['NAMA TUTOR', 'nama'], ['EMAIL', 'email'], ['NO HP', 'hp'], ['AKTIF', 'aktif'],
        ['METODE PEMBAYARAN', 'metode'], ['E-WALLET', 'ewallet'], ['NOMOR E-WALLET', 'no_ewallet'], ['NAMA BANK', 'bank'],
        ['NOMOR REKENING', 'rekening'], ['ATAS NAMA PRIBADI', 'pribadi'], ['ATAS NAMA', 'atas_nama'], ['ALAMAT', 'alamat']] },   // ALAMAT: v1.213.0
    mapel: { tab: 'MAPEL', kol: [['KODE MAPEL', 'kode'], ['NAMA MAPEL', 'nama'], ['KELOMPOK', 'kelompok'], ['JENJANG', 'jenjang']] },
    rombel: { tab: 'ROMBEL', awalan: '', bool: { aktif: 1 },
      kol: [['ID ROMBEL', 'id'], ['NAMA ROMBEL', 'nama'], ['PROGRAM', 'program'], ['TINGKAT', 'tingkat'], ['TUTOR', 'tutor'], ['AKTIF', 'aktif']] },
    enroll: { tab: 'ENROLL MAPEL', awalan: '', bool: { aktif: 1 },
      kol: [['ID ENROLL', 'id'], ['ROMBEL', 'rombel'], ['MAPEL', 'mapel'], ['TUTOR', 'tutor'], ['AKTIF', 'aktif'], ['DICATAT PADA', 'dicatat'],
        ['STATUS', 'status'], ['DIAJUKAN OLEH', 'diajukan']] },
    // Rancangan 02b. jenis: angka (bilangan bulat), jam (HH:mm), panjang (teks berbaris, baris baru dijaga).
    // boolTeks: tulisan di salinan Sheet [benar, salah]; boolKosong: sel kosong dibaca sebagai nilai ini.
    unit: { tab: 'UNIT BELAJAR', awalan: 'UNIT-', bool: { aktif: 1, utama: 1 }, boolTeks: { aktif: ['Ya', 'Tidak'], utama: ['Ya', ''] },
      jenis: { alamat: 'panjang', keterangan: 'panjang' },
      kol: [['ID UNIT', 'id'], ['NAMA UNIT', 'nama'], ['ALAMAT', 'alamat'], ['KETERANGAN', 'keterangan'], ['AKTIF', 'aktif'],
        ['DIUBAH OLEH', 'diubah_oleh'], ['DIUBAH PADA', 'diubah_pada'], ['KOORDINATOR', 'koordinator'], ['UTAMA', 'utama']] },
    ruang: { tab: 'RUANG BELAJAR', bool: { aktif: 1 }, jenis: { kapasitas: 'angka', keterangan: 'panjang' },
      kol: [['KODE RUANG', 'kode'], ['NAMA RUANG', 'nama'], ['UNIT', 'unit'], ['KAPASITAS', 'kapasitas'], ['KETERANGAN', 'keterangan'], ['AKTIF', 'aktif']] },
    pengaturan: { tab: 'PENGATURAN', bool: { absensi_aktif: 1 }, boolKosong: { absensi_aktif: true },
      jenis: { alamat: 'panjang', honor_per_hadir: 'angka', jam_buka: 'jam', jam_tutup: 'jam', kop_kwitansi: 'panjang' },
      kol: [['ID', 'id'], ['NAMA LEMBAGA', 'nama_lembaga'], ['NPSN', 'npsn'], ['ALAMAT', 'alamat'], ['KEPALA PKBM', 'kepala_pkbm'],
        ['TAHUN PELAJARAN', 'tahun_pelajaran'], ['SEMESTER', 'semester'], ['LOGO', 'logo'], ['HONOR PER HADIR', 'honor_per_hadir'],
        ['KODE BUKA', 'kode_buka'], ['JAM BUKA GLOBAL', 'jam_buka'], ['JAM TUTUP GLOBAL', 'jam_tutup'], ['ABSENSI AKTIF', 'absensi_aktif'],
        ['NAMA YAYASAN', 'nama_yayasan'], ['KOP KWITANSI', 'kop_kwitansi'], ['LOGO KOP', 'logo_kop'], ['NO WA', 'no_wa']] },
    // Rancangan 02c. Kolom ketiga = judul di salinan Sheet (PERAN.HEADERS_PENGGUNA). Kode akses: lihat in2KodeHash_.
    pengguna: { tab: 'Pengguna', awalan: 'USR-', hash: { kode_hash: 1 },
      kol: [['ID PENGGUNA', 'id', 'ID Pengguna'], ['NAMA', 'nama', 'Nama'], ['PERAN (ADMIN/TUTOR)', 'peran', 'Peran (Admin/Tutor)'],
        ['KODE AKSES', 'kode_hash', 'Kode Akses'], ['EMAIL/NO. HP (OPSIONAL)', 'kontak', 'Email/No. HP (opsional)'], ['STATUS', 'status', 'Status'],
        ['DIBUAT PADA', 'dibuat', 'Dibuat Pada']] },
    // Rancangan 02d. turunan: kunci 'id' dihitung dari kolom (tidak ada kolom ID di Sheet); kecil = huruf kecil.
    // Isi kolom kunci berubah (mis. ganti nama peran) -> hapus lama + simpan baru dalam satu kiriman.
    peran: { tab: 'Peran', turunan: { kol: ['nama'], kecil: true }, jenis: { deskripsi: 'panjang' },
      kol: [['NAMA', 'nama'], ['PERAN DASAR', 'dasar'], ['DESKRIPSI', 'deskripsi'], ['STATUS', 'status'], ['DIUBAH OLEH', 'diubah_oleh'],
        ['DIUBAH PADA', 'diubah_pada'], ['CAKUPAN', 'cakupan']] },
    izin: { tab: 'Izin Peran', turunan: { kol: ['peran', 'fitur'], kecil: true },
      kol: [['PERAN', 'peran'], ['FITUR', 'fitur'], ['TINGKAT', 'tingkat'], ['DIUBAH OLEH', 'diubah_oleh'], ['DIUBAH PADA', 'diubah_pada']] },
    tugas: { tab: 'TUGAS TAMBAHAN', turunan: { kol: ['id_pengguna', 'tugas'] }, bool: { aktif: 1 },
      kol: [['ID PENGGUNA', 'id_pengguna'], ['NAMA', 'nama'], ['TUGAS', 'tugas'], ['AKTIF', 'aktif'], ['DIUBAH OLEH', 'diubah_oleh'], ['DIUBAH PADA', 'diubah_pada']] },
    // Rancangan 03a: keuangan inti. jenis: desimal (numeric, boleh pecahan), tanggal (yyyy-MM-dd), waktu (yyyy-MM-dd HH:mm:ss).
    // Penulisan keuangan dalam satu panggilan aplikasi dikirim sekaligus (in2KeuAtomik_). Transaksi tidak bisa dihapus (Supabase).
    kat: { tab: 'KATEGORI KEUANGAN', kol: [['KODE KATEGORI', 'kode'], ['NAMA KATEGORI', 'nama'], ['JENIS', 'jenis']] },
    tag: { tab: 'TAGIHAN', awalan: 'TAG-', bool: { aktif: 1 },
      jenis: { jumlah: 'desimal', jatuh_tempo: 'tanggal', keterangan: 'panjang', dibuat_pada: 'waktu' },
      kol: [['ID TAGIHAN', 'id'], ['NAMA', 'nama'], ['KATEGORI', 'kategori'], ['JUMLAH', 'jumlah'], ['SASARAN', 'sasaran'], ['NILAI SASARAN', 'nilai_sasaran'],
        ['JATUH TEMPO', 'jatuh_tempo'], ['KETERANGAN', 'keterangan'], ['TAHUN PELAJARAN', 'tahun'], ['AKTIF', 'aktif'], ['DIBUAT OLEH', 'dibuat_oleh'], ['DIBUAT PADA', 'dibuat_pada']] },
    ker: { tab: 'KERINGANAN TAGIHAN', awalan: '', jenis: { jumlah: 'desimal', alasan: 'panjang', dicatat_pada: 'waktu' },
      kol: [['ID', 'id'], ['TAGIHAN', 'tagihan'], ['WARGA BELAJAR', 'wb'], ['JUMLAH', 'jumlah'], ['ALASAN', 'alasan'], ['DICATAT OLEH', 'dicatat_oleh'], ['DICATAT PADA', 'dicatat_pada']] },
    tf: { tab: 'TAGIHAN TRANSFER', awalan: 'TF-', jenis: { waktu: 'waktu', jumlah: 'desimal', catatan_siswa: 'panjang', diproses_pada: 'waktu', catatan: 'panjang' },
      kol: [['ID', 'id'], ['WAKTU', 'waktu'], ['TAGIHAN', 'tagihan'], ['ID WB', 'id_wb'], ['NAMA', 'nama'], ['JUMLAH', 'jumlah'], ['REKENING TUJUAN', 'rekening'],
        ['BUKTI', 'bukti'], ['CATATAN SISWA', 'catatan_siswa'], ['STATUS', 'status'], ['DIPROSES OLEH', 'diproses_oleh'], ['DIPROSES PADA', 'diproses_pada'],
        ['CATATAN', 'catatan'], ['ID TRANSAKSI', 'id_transaksi']] },
    trx: { tab: 'TRANSAKSI', awalan: 'TRX-',
      jenis: { tanggal: 'tanggal', uraian: 'panjang', jumlah: 'desimal', tgl_putus: 'waktu', catatan_putus: 'panjang', dicatat_pada: 'waktu',
        dpp: 'desimal', ppn: 'desimal', tarif_ppn: 'desimal', tarif_pph: 'desimal', pph: 'desimal' },
      kol: [['ID TRANSAKSI', 'id'], ['TANGGAL', 'tanggal'], ['JENIS', 'jenis'], ['KATEGORI KEUANGAN', 'kategori'], ['WARGA BELAJAR', 'wb'], ['URAIAN', 'uraian'],
        ['JUMLAH', 'jumlah'], ['SUMBER DANA', 'sumber'], ['PIHAK TERKAIT', 'pihak'], ['BUKTI', 'bukti'], ['STATUS', 'status'], ['DIPUTUS OLEH', 'diputus_oleh'],
        ['TANGGAL KEPUTUSAN', 'tgl_putus'], ['CATATAN KEPUTUSAN', 'catatan_putus'], ['TAHUN PELAJARAN', 'tahun'], ['DICATAT OLEH', 'dicatat_oleh'],
        ['DICATAT PADA', 'dicatat_pada'], ['TAGIHAN', 'tagihan'], ['AKUN KAS', 'akun'], ['AKUN TUJUAN', 'akun_tujuan'], ['DPP', 'dpp'], ['PPN', 'ppn'],
        ['TARIF PPN', 'tarif_ppn'], ['PPH JENIS', 'pph_jenis'], ['TARIF PPH', 'tarif_pph'], ['PPH', 'pph'], ['INDUK', 'induk'], ['DISETOR', 'disetor'],
        ['NTPN', 'ntpn'], ['PENGGUNA', 'pengguna']] },
    // Rancangan 03b: keuangan lanjutan. bulan = yyyy-MM. Nomor kwitansi/slip: lihat in2NomorTerakhir_.
    hon: { tab: 'REKAP HONOR', awalan: '', jenis: { bulan: 'bulan', jumlah_hadir: 'desimal', total: 'desimal', catatan: 'panjang', dibuat_pada: 'waktu' },
      kol: [['ID REKAP', 'id'], ['BULAN', 'bulan'], ['TUTOR', 'tutor'], ['JUMLAH HADIR', 'jumlah_hadir'], ['HONOR PER HADIR', 'honor_per_hadir'],
        ['TOTAL HONOR', 'total'], ['STATUS', 'status'], ['CATATAN', 'catatan'], ['DIBUAT OLEH', 'dibuat_oleh'], ['DIBUAT PADA', 'dibuat_pada']] },
    hbyr: { tab: 'PEMBAYARAN HONOR', awalan: '', jenis: { tanggal: 'tanggal', jumlah: 'desimal', catatan: 'panjang', dicatat_pada: 'waktu' },
      kol: [['ID BAYAR', 'id'], ['REKAP HONOR', 'rekap'], ['TANGGAL', 'tanggal'], ['JUMLAH', 'jumlah'], ['METODE', 'metode'], ['REKENING TUJUAN', 'rekening'],
        ['BUKTI', 'bukti'], ['CATATAN', 'catatan'], ['ID TRANSAKSI', 'id_transaksi'], ['DIBAYAR OLEH', 'dibayar_oleh'], ['DICATAT PADA', 'dicatat_pada'],
        ['SUMBER DANA', 'sumber'], ['DIBATALKAN', 'dibatalkan']] },
    slip: { tab: 'SLIP HONOR', jenis: { bulan: 'bulan', bersih: 'desimal', diterbitkan_pada: 'waktu', cetak_pada: 'waktu', keperluan: 'panjang', jumlah_cetak: 'desimal' },
      kol: [['NOMOR', 'nomor'], ['ID REKAP', 'id_rekap'], ['KODE', 'kode'], ['TUTOR', 'tutor'], ['BULAN', 'bulan'], ['BERSIH', 'bersih'], ['BENDAHARA', 'bendahara'],
        ['DITERBITKAN PADA', 'diterbitkan_pada'], ['CETAK TERAKHIR OLEH', 'cetak_oleh'], ['CETAK TERAKHIR PADA', 'cetak_pada'], ['KEPERLUAN TERAKHIR', 'keperluan'],
        ['JUMLAH CETAK', 'jumlah_cetak']] },
    kw: { tab: 'KWITANSI', jenis: { jumlah: 'desimal', dibuat_pada: 'waktu', cetak_pada: 'waktu', jumlah_cetak: 'desimal' },
      kol: [['NOMOR', 'nomor'], ['ID TRANSAKSI', 'id_transaksi'], ['KODE', 'kode'], ['JENIS', 'jenis'], ['JUMLAH', 'jumlah'], ['DIBUAT PADA', 'dibuat_pada'],
        ['CETAK TERAKHIR OLEH', 'cetak_oleh'], ['JABATAN', 'jabatan'], ['CETAK TERAKHIR PADA', 'cetak_pada'], ['JUMLAH CETAK', 'jumlah_cetak'],
        ['PENERBIT', 'penerbit'], ['JABATAN PENERBIT', 'jabatan_penerbit']] },
    va: { tab: 'VA CUSTOM', awalan: 'VA-', jenis: { dibuat_pada: 'waktu', pokok: 'desimal', keterangan: 'panjang', catatan: 'panjang' },
      kol: [['ID VA', 'id'], ['DIBUAT PADA', 'dibuat_pada'], ['KATEGORI', 'kategori'], ['PEMBAYAR', 'pembayar'], ['ID WB', 'id_wb'], ['HP', 'hp'], ['POKOK', 'pokok'],
        ['KETERANGAN', 'keterangan'], ['CATATAN', 'catatan'], ['ID TAGIHAN', 'id_tagihan'], ['INVOICE', 'invoice'], ['STATUS', 'status'],
        ['ID TRANSAKSI', 'id_transaksi'], ['DIBAYAR PADA', 'dibayar_pada'], ['DIBUAT OLEH', 'dibuat_oleh']] },
    // GATEWAY ORDER: waktu ditulis 'yyyy-MM-dd HH:mm' (teks, dibaca gwBaca_) -> dibiarkan teks.
    gw: { tab: 'GATEWAY ORDER', jenis: { uraian: 'panjang', jumlah: 'desimal', catatan: 'panjang', pokok: 'desimal', biaya_admin: 'desimal', info_bayar: 'panjang' },
      kol: [['INVOICE', 'invoice'], ['WAKTU', 'waktu'], ['JENIS', 'jenis'], ['REF', 'ref'], ['ID WB', 'id_wb'], ['NAMA', 'nama'], ['URAIAN', 'uraian'], ['JUMLAH', 'jumlah'],
        ['STATUS', 'status'], ['URL', 'url'], ['KADALUARSA', 'kadaluarsa'], ['KANAL', 'kanal'], ['DIBAYAR PADA', 'dibayar_pada'], ['ID TRANSAKSI', 'id_transaksi'],
        ['CATATAN', 'catatan'], ['PENYEDIA', 'penyedia'], ['DIBUAT OLEH', 'dibuat_oleh'], ['POKOK', 'pokok'], ['BIAYA ADMIN', 'biaya_admin'], ['METODE', 'metode'],
        ['INFO BAYAR', 'info_bayar']] },
    aqr: { tab: 'AKTIVASI QR', bool: { qr_aktif: 1 }, jenis: { diaktifkan_pada: 'waktu', laporan_fo: 'panjang', laporan_pada: 'waktu' },
      kol: [['ID WB', 'id_wb'], ['NAMA', 'nama'], ['QR AKTIF', 'qr_aktif'], ['CARA', 'cara'], ['ID TRANSAKSI', 'id_transaksi'], ['DIAKTIFKAN OLEH', 'diaktifkan_oleh'],
        ['DIAKTIFKAN PADA', 'diaktifkan_pada'], ['LAPORAN FO', 'laporan_fo'], ['LAPORAN OLEH', 'laporan_oleh'], ['LAPORAN PADA', 'laporan_pada']] },
    // BIAYA STANDAR tidak punya kolom ID: kunci = JENIS|KUNCI (UJIAN) atau JENIS|ID WB (KUNCI kosong; lihat in2IdTurunan_).
    bs: { tab: 'BIAYA STANDAR', turunan: { kol: ['jenis', 'kunci'], cadangan: { kunci: 'id_wb' } }, jenis: { jumlah: 'desimal', waktu: 'waktu', keterangan: 'panjang' },
      kol: [['KUNCI', 'kunci'], ['JENIS', 'jenis'], ['ID WB', 'id_wb'], ['ID TAGIHAN', 'id_tagihan'], ['JUMLAH', 'jumlah'], ['WAKTU', 'waktu'], ['KETERANGAN', 'keterangan']] },
    dis: { tab: 'DISPENSASI BAYAR UJIAN', awalan: 'DSB-', bool: { aktif: 1 }, jenis: { alasan: 'panjang', diberi_pada: 'waktu' },
      kol: [['ID', 'id'], ['MASA', 'masa'], ['WARGA BELAJAR', 'wb'], ['NAMA WB', 'nama_wb'], ['ALASAN', 'alasan'], ['DIBERI OLEH', 'diberi_oleh'],
        ['DIBERI PADA', 'diberi_pada'], ['AKTIF', 'aktif']] },
    // Rancangan 04: referral & pendaftaran. Semua kolom teks (jenisBawaan 'panjang': isi dijaga apa adanya, termasuk JSON & baris baru).
    // Urutan kolom = urutan di Sheet (rfBaca_/pdmBaca_/mtrBaca_/pmBaca_ membaca menurut posisi). Kaitan: rfTab_, rlTabKode_, pdmTab_,
    // mtrTab_, pmTab_, getSheetMentah_ ('Pendaftaran Rombel'). Tulisan ikut antrean atomik keuangan (in2Atom_).
    rfd: { tab: 'REFERRAL DAFTAR', jenisBawaan: 'panjang',
      kol: [['ID', 'id'], ['WAKTU', 'waktu'], ['PROMOTOR KUNCI', 'promotor_kunci'], ['PROMOTOR NAMA', 'promotor_nama'], ['PROMOTOR PERAN', 'promotor_peran'],
        ['PROMOTOR INFO', 'promotor_info'], ['NAMA', 'nama'], ['NIK', 'nik'], ['PROGRAM', 'program'], ['HP', 'hp'], ['DATA', 'data'], ['BERKAS', 'berkas'],
        ['STATUS BERKAS', 'status_berkas'], ['CATATAN BERKAS', 'catatan_berkas'], ['VERIF BERKAS OLEH', 'verif_berkas_oleh'], ['VERIF BERKAS PADA', 'verif_berkas_pada'],
        ['METODE BAYAR', 'metode_bayar'], ['BUKTI BAYAR', 'bukti_bayar'], ['STATUS BAYAR', 'status_bayar'], ['CATATAN BAYAR', 'catatan_bayar'],
        ['VERIF BAYAR OLEH', 'verif_bayar_oleh'], ['VERIF BAYAR PADA', 'verif_bayar_pada'], ['JUMLAH BAYAR', 'jumlah_bayar'], ['ID WB', 'id_wb'], ['CASHBACK', 'cashback'],
        ['ORDER GATEWAY', 'order_gateway'], ['DIPERBARUI', 'diperbarui'], ['ID TRANSAKSI', 'id_transaksi'], ['ID TRX KEMBALI', 'id_trx_kembali'],
        ['SUMBER', 'sumber'], ['KODE PROMOTOR', 'kode_promotor'], ['KODE STATUS', 'kode_status'], ['EMAIL', 'email'], ['KELAS TUJUAN', 'kelas_tujuan'], ['TAHAP', 'tahap'],
        ['BIAYA DAFTAR', 'biaya_daftar'], ['BIAYA PENDIDIKAN', 'biaya_pendidikan'], ['WAJIB PENDIDIKAN', 'wajib_pendidikan'], ['JADWAL PENDIDIKAN', 'jadwal_pendidikan'],
        ['CATATAN PROMOTOR', 'catatan_promotor'], ['TTD PROMOTOR', 'ttd_promotor'], ['DITINJAU PADA', 'ditinjau_pada'], ['PUTUSAN OLEH', 'putusan_oleh'],
        ['PUTUSAN PADA', 'putusan_pada'], ['CATATAN PUTUSAN', 'catatan_putusan'], ['ID TAG DAFTAR', 'id_tag_daftar'], ['ID TAG PENDIDIKAN', 'id_tag_pendidikan'],
        ['KONFIRMASI', 'konfirmasi'], ['DOKUMEN', 'dokumen'], ['SALDO DIKREDIT', 'saldo_dikredit'], ['KELAS AWAL', 'kelas_awal'], ['ALASAN KELAS', 'alasan_kelas']] },
    rfs: { tab: 'REFERRAL SALDO', jenisBawaan: 'panjang',
      kol: [['ID', 'id'], ['WAKTU', 'waktu'], ['PROMOTOR KUNCI', 'promotor_kunci'], ['PROMOTOR NAMA', 'promotor_nama'], ['JENIS', 'jenis'], ['JUMLAH', 'jumlah'],
        ['REF', 'ref'], ['KETERANGAN', 'keterangan']] },
    rft: { tab: 'REFERRAL TARIK', jenisBawaan: 'panjang',
      kol: [['ID', 'id'], ['WAKTU', 'waktu'], ['PROMOTOR KUNCI', 'promotor_kunci'], ['PROMOTOR NAMA', 'promotor_nama'], ['PROMOTOR PERAN', 'promotor_peran'],
        ['JUMLAH', 'jumlah'], ['REKENING', 'rekening'], ['STATUS', 'status'], ['DIPROSES OLEH', 'diproses_oleh'], ['DIPROSES PADA', 'diproses_pada'], ['BUKTI', 'bukti'],
        ['CATATAN', 'catatan'], ['ID TRANSAKSI', 'id_transaksi'], ['DISETUJUI OLEH', 'disetujui_oleh'], ['DISETUJUI PADA', 'disetujui_pada']] },
    rfp: { tab: 'REFERRAL PROMOTOR', jenisBawaan: 'panjang',
      kol: [['KUNCI', 'kunci'], ['NAMA', 'nama'], ['PERAN', 'peran'], ['METODE', 'metode'], ['BANK', 'bank'], ['NOMOR', 'nomor'], ['ATAS NAMA', 'atas_nama'],
        ['HP', 'hp'], ['DIPERBARUI', 'diperbarui']] },
    // REFERRAL NOTIF tidak punya kolom ID: kunci = WAKTU MS|KUNCI
    rfn: { tab: 'REFERRAL NOTIF', jenisBawaan: 'panjang', turunan: { kol: ['waktu_ms', 'kunci'] },
      kol: [['WAKTU MS', 'waktu_ms'], ['KUNCI', 'kunci'], ['JUDUL', 'judul'], ['PESAN', 'pesan']] },
    rfk: { tab: 'REFERRAL KODE', jenisBawaan: 'panjang',
      kol: [['KODE', 'kode'], ['PROMOTOR KUNCI', 'promotor_kunci'], ['NAMA', 'nama'], ['PERAN', 'peran'], ['DIBUAT', 'dibuat']] },
    pdm: { tab: 'PENDAFTARAN MANDIRI', jenisBawaan: 'panjang', jenis: { tanggal_lahir: 'tanggal' },
      kol: [['ID', 'id'], ['WAKTU', 'waktu'], ['NAMA', 'nama'], ['TANGGAL LAHIR', 'tanggal_lahir'], ['EMAIL', 'email'], ['ID ROMBEL', 'id_rombel'],
        ['NAMA ROMBEL', 'nama_rombel'], ['NISN', 'nisn'], ['STATUS', 'status'], ['DIPUTUS OLEH', 'diputus_oleh'], ['DIPUTUS PADA', 'diputus_pada'],
        ['CATATAN', 'catatan'], ['ID WB', 'id_wb']] },
    prb: { tab: 'Pendaftaran Rombel', jenisBawaan: 'panjang',
      kol: [['ID ROMBEL', 'id_rombel', 'ID Rombel'], ['NAMA ROMBEL', 'nama_rombel', 'Nama Rombel'], ['STATUS', 'status', 'Status'], ['DIPERBARUI', 'diperbarui', 'Diperbarui']] },
    // MITRA PROMOTOR: SALT + PIN sudah berupa hash (mtrHashPin_); SANDI AWAL hanya penanda "Ya".
    mtr: { tab: 'MITRA PROMOTOR', jenisBawaan: 'panjang',
      kol: [['ID', 'id'], ['WAKTU', 'waktu'], ['NAMA', 'nama'], ['HP', 'hp'], ['EMAIL', 'email'], ['NIK', 'nik'], ['ALAMAT', 'alamat'], ['PEKERJAAN', 'pekerjaan'],
        ['INFO', 'info'], ['KTP', 'ktp'], ['FOTO', 'foto'], ['TTD', 'ttd'], ['BANK', 'bank'], ['NOMOR', 'nomor'], ['ATAS NAMA', 'atas_nama'], ['STATUS', 'status'],
        ['SALT', 'salt'], ['PIN', 'pin'], ['CATATAN', 'catatan'], ['DIPROSES OLEH', 'diproses_oleh'], ['DIPROSES PADA', 'diproses_pada'],
        ['TERAKHIR MASUK', 'terakhir_masuk'], ['JENIS', 'jenis'], ['SANDI AWAL', 'sandi_awal'], ['ID PENAWARAN', 'id_penawaran']] },
    pmw: { tab: 'PENAWARAN MITRA', jenisBawaan: 'panjang',
      kol: [['ID', 'id'], ['NOMOR', 'nomor'], ['WAKTU', 'waktu'], ['JENIS LEMBAGA', 'jenis_lembaga'], ['NAMA LEMBAGA', 'nama_lembaga'], ['LEGALITAS', 'legalitas'],
        ['ALAMAT', 'alamat'], ['PIMPINAN', 'pimpinan'], ['JABATAN', 'jabatan'], ['EMAIL', 'email'], ['HP', 'hp'], ['MASA (BULAN)', 'masa'], ['CATATAN', 'catatan'],
        ['SKEMA', 'skema'], ['STATUS', 'status'], ['BERKAS', 'berkas'], ['DIBUAT OLEH', 'dibuat_oleh'], ['PERAN', 'peran'], ['KETERANGAN', 'keterangan'],
        ['MOU SAH', 'mou_sah'], ['TANGGAL SAH', 'tanggal_sah'], ['CARA SETUJU', 'cara_setuju']] },
    // Rancangan 04b: akun siswa. Kolom ketiga = judul di salinan Sheet. Kode Akses polos (keputusan 04b-A; tabel tertutup seperti uj_kode).
    // Siswa tidak punya kolom ID: kunci = huruf kecil "ID Rombel|Nama Siswa" (ganti nama/pindah rombel -> hapus lama + simpan baru).
    // Kaitan: getSheetMentah_ ('Siswa', 'Siswa Nonaktif'), pinSheet_, profilSheet_. Tulisan ikut antrean atomik (IN2.SIS).
    sis: { tab: 'Siswa', jenisBawaan: 'panjang', jenis: { tanggal_lahir: 'tanggal' }, turunan: { kol: ['id_rombel', 'nama'], kecil: true },
      kol: [['ID ROMBEL', 'id_rombel', 'ID Rombel'], ['NAMA SISWA', 'nama', 'Nama Siswa'], ['TANGGAL LAHIR', 'tanggal_lahir', 'Tanggal Lahir'],
        ['KODE AKSES', 'kode_akses', 'Kode Akses'], ['EMAIL/NO. HP (OPSIONAL)', 'kontak', 'Email/No. HP (opsional)'], ['TERDAFTAR PADA', 'terdaftar', 'Terdaftar Pada'],
        ['NISN', 'nisn', 'NISN']] },
    // PIN Siswa: HASH + GARAM sudah hash (pinHash_). Kunci = nama ternormalisasi|tgl lahir (pinKunci_).
    spin: { tab: 'PIN Siswa', jenisBawaan: 'panjang',
      kol: [['KUNCI', 'kunci', 'Kunci'], ['NAMA', 'nama', 'Nama'], ['ID ROMBEL', 'id_rombel', 'ID Rombel'], ['TANGGAL LAHIR', 'tanggal_lahir', 'Tanggal Lahir'],
        ['HASH', 'hash', 'Hash'], ['GARAM', 'garam', 'Garam'], ['STATUS', 'status', 'Status'], ['TENGGAT', 'tenggat', 'Tenggat'], ['DIBUAT', 'dibuat', 'Dibuat'],
        ['DIUBAH', 'diubah', 'Diubah'], ['RESET OLEH', 'reset_oleh', 'Reset Oleh'], ['RESET WAKTU', 'reset_waktu', 'Reset Waktu']] },
    prof: { tab: 'Profil Akun', jenisBawaan: 'panjang',
      kol: [['KUNCI', 'kunci', 'Kunci'], ['JENIS', 'jenis', 'Jenis'], ['NAMA', 'nama', 'Nama'], ['EMAIL', 'email', 'Email'], ['NO HP', 'hp', 'No HP'],
        ['FOTO', 'foto', 'Foto'], ['DIPERBARUI', 'diperbarui', 'Diperbarui'], ['TENGGAT EMAIL', 'tenggat_email', 'Tenggat Email']] },
    // Siswa Nonaktif: kunci = "Dinonaktifkan pada|ID Rombel|Nama Siswa"
    snon: { tab: 'Siswa Nonaktif', jenisBawaan: 'panjang', turunan: { kol: ['dinonaktifkan', 'id_rombel', 'nama'] },
      kol: [['DINONAKTIFKAN PADA', 'dinonaktifkan', 'Dinonaktifkan pada'], ['OLEH', 'oleh', 'Oleh'], ['ID ROMBEL', 'id_rombel', 'ID Rombel'],
        ['NAMA SISWA', 'nama', 'Nama Siswa'], ['TANGGAL LAHIR', 'tanggal_lahir', 'Tanggal Lahir'], ['KODE AKSES', 'kode_akses', 'Kode Akses'],
        ['EMAIL/NO. HP (OPSIONAL)', 'kontak', 'Email/No. HP (opsional)'], ['TERDAFTAR PADA', 'terdaftar', 'Terdaftar Pada'], ['NISN', 'nisn', 'NISN']] },
    // Rancangan 06a: data nilai (IN2.NIL). Semua kolom teks apa adanya; dimuat per jenis; tulisan ikut antrean atomik.
    // Isi bayangan lewat induk2_impor bertahap (in2ImporNil_), bukan induk2_bayangan_set (NILAI ±5 ribu baris).
    nil: { tab: 'NILAI', awalan: '', jenisBawaan: 'panjang', jenis: { tanggal: 'tanggal' },
      kol: [['ID NILAI', 'id'], ['TANGGAL', 'tanggal'], ['ROMBEL', 'rombel'], ['MAPEL', 'mapel'], ['JENIS ASESMEN', 'jenis'], ['WARGA BELAJAR', 'wb'], ['NILAI', 'nilai'], ['KETERANGAN', 'keterangan'], ['TUTOR', 'tutor'], ['TAHUN PELAJARAN', 'tahun'], ['SEMESTER', 'semester'], ['DICATAT OLEH', 'dicatat_oleh']] },
    nu: { tab: 'NILAI UNIT', awalan: 'NU-', jenisBawaan: 'panjang', jenis: { waktu: 'waktu', diputus_pada: 'waktu' },
      kol: [['ID', 'id'], ['BATCH', 'batch'], ['WAKTU', 'waktu'], ['TAHUN PELAJARAN', 'tahun'], ['SEMESTER', 'semester'], ['ROMBEL', 'rombel'], ['NAMA ROMBEL', 'nama_rombel'], ['MAPEL', 'mapel'], ['NAMA MAPEL', 'nama_mapel'], ['JENIS', 'jenis'], ['UNIT', 'unit'], ['NAMA UNIT', 'nama_unit'], ['WARGA BELAJAR', 'wb'], ['NAMA WB', 'nama_wb'], ['NILAI', 'nilai'], ['NILAI LAMA', 'nilai_lama'], ['KETERANGAN', 'keterangan'], ['DIISI OLEH', 'diisi_oleh'], ['ID PENGISI', 'id_pengisi'], ['BUKTI', 'bukti'], ['CATATAN', 'catatan'], ['PENGAMPU', 'pengampu'], ['STATUS', 'status'], ['DIPUTUS OLEH', 'diputus_oleh'], ['DIPUTUS PADA', 'diputus_pada'], ['CATATAN PUTUSAN', 'catatan_putusan']] },
    ndis: { tab: 'DISPENSASI UJIAN', awalan: '', jenisBawaan: 'panjang', bool: { aktif: 1 }, jenis: { diberi_pada: 'waktu' },
      kol: [['ID', 'id'], ['WARGA BELAJAR', 'wb'], ['NAMA WB', 'nama_wb'], ['ROMBEL', 'rombel'], ['MAPEL', 'mapel'], ['JENIS', 'jenis'], ['TAHUN PELAJARAN', 'tahun'], ['SEMESTER', 'semester'], ['ALASAN', 'alasan'], ['AKTIF', 'aktif'], ['DIBERI OLEH', 'diberi_oleh'], ['DIBERI PADA', 'diberi_pada']] },
    rr: { tab: 'RENCANA REMEDIAL', awalan: 'RR-', jenisBawaan: 'panjang', jenis: { waktu: 'waktu', diubah_pada: 'waktu' },
      kol: [['ID', 'id'], ['RENCANA', 'rencana'], ['WAKTU', 'waktu'], ['TAHUN PELAJARAN', 'tahun'], ['SEMESTER', 'semester'], ['MASA', 'masa'], ['NAMA MASA', 'nama_masa'], ['JENIS', 'jenis'], ['ID UJIAN', 'id_ujian'], ['ID ROMBEL', 'id_rombel'], ['ROMBEL', 'rombel'], ['NAMA ROMBEL', 'nama_rombel'], ['MAPEL', 'mapel'], ['NAMA MAPEL', 'nama_mapel'], ['NAMA SISWA', 'nama_siswa'], ['WARGA BELAJAR', 'wb'], ['UNIT', 'unit'], ['NAMA UNIT', 'nama_unit'], ['NILAI', 'nilai'], ['KKM', 'kkm'], ['BENTUK', 'bentuk'], ['JUDUL', 'judul'], ['INSTRUKSI', 'instruksi'], ['CARA', 'cara'], ['TANGGAL', 'tanggal'], ['JAM', 'jam'], ['LOKASI', 'lokasi'], ['AKSES MULAI', 'akses_mulai'], ['AKSES SELESAI', 'akses_selesai'], ['TUTOR', 'tutor'], ['ID TUTOR', 'id_tutor'], ['STATUS', 'status'], ['DIUBAH PADA', 'diubah_pada'], ['CATATAN STATUS', 'catatan_status']] },
    // KENAIKAN KELAS tidak punya kolom ID: kunci = TAHUN|ID ROMBEL|ID WB (ID WB kosong -> NAMA)
    knk: { tab: 'KENAIKAN KELAS', jenisBawaan: 'panjang', turunan: { kol: ['tahun', 'id_rombel', 'id_wb'], cadangan: { id_wb: 'nama' } }, jenis: { diubah_pada: 'waktu' },
      kol: [['TAHUN', 'tahun'], ['ID ROMBEL', 'id_rombel'], ['ID WB', 'id_wb'], ['NAMA', 'nama'], ['KEPUTUSAN', 'keputusan'], ['DIUBAH OLEH', 'diubah_oleh'], ['DIUBAH PADA', 'diubah_pada']] },
    // Rancangan 06b: tab ujian (ujTabel_; judul asli huruf besar-kecil di kolom ketiga). Diperlakukan seperti nilai (IN2.UJ).
    ujj: { tab: 'Jadwal Ujian', awalan: 'UJJ-', jenisBawaan: 'panjang', kol: [['KUNCI', 'id', 'Kunci'], ['ID MAPEL', 'id_mapel', 'ID Mapel'], ['SEMESTER', 'semester', 'Semester'], ['JENIS', 'jenis', 'Jenis'], ['ID UJIAN', 'id_ujian', 'ID Ujian'], ['TANGGAL', 'tanggal', 'Tanggal'], ['JAM MULAI', 'jam_mulai', 'Jam Mulai'], ['DURASI MENIT', 'durasi_menit', 'Durasi Menit'], ['KKM', 'kkm', 'KKM'], ['JUMLAH SOAL', 'jumlah_soal', 'Jumlah Soal'], ['MUDAH', 'mudah', 'Mudah'], ['SEDANG', 'sedang', 'Sedang'], ['SULIT', 'sulit', 'Sulit'], ['DIBUAT OLEH', 'dibuat_oleh', 'Dibuat Oleh'], ['DIBUAT PADA', 'dibuat_pada', 'Dibuat Pada'], ['DIUBAH OLEH', 'diubah_oleh', 'Diubah Oleh'], ['DIUBAH PADA', 'diubah_pada', 'Diubah Pada'], ['CATATAN', 'catatan', 'Catatan'], ['MODE', 'mode', 'Mode'], ['TERPUSAT', 'terpusat', 'Terpusat'], ['JUDUL', 'judul', 'Judul'], ['MASA', 'masa', 'Masa'], ['CAKUPAN', 'cakupan', 'Cakupan'], ['SLOT', 'slot', 'Slot']] },
    uja: { tab: 'Pengajuan Ujian', awalan: 'AJU-', jenisBawaan: 'panjang', kol: [['ID', 'id', 'ID'], ['WAKTU', 'waktu', 'Waktu'], ['JENIS', 'jenis', 'Jenis'], ['ID MAPEL', 'id_mapel', 'ID Mapel'], ['SEMESTER', 'semester', 'Semester'], ['JENIS UJIAN', 'jenis_ujian', 'Jenis Ujian'], ['ID UJIAN', 'id_ujian', 'ID Ujian'], ['ID ROMBEL', 'id_rombel', 'ID Rombel'], ['NAMA SISWA', 'nama_siswa', 'Nama Siswa'], ['ALASAN', 'alasan', 'Alasan'], ['STATUS', 'status', 'Status'], ['TUTOR', 'tutor', 'Tutor'], ['WAKTU TUTOR', 'waktu_tutor', 'Waktu Tutor'], ['CATATAN TUTOR', 'catatan_tutor', 'Catatan Tutor'], ['ID PERMOHONAN', 'id_permohonan', 'ID Permohonan']] },
    ujp: { tab: 'Permohonan Ujian', awalan: 'PRM-', jenisBawaan: 'panjang', kol: [['ID', 'id', 'ID'], ['WAKTU', 'waktu', 'Waktu'], ['JENIS', 'jenis', 'Jenis'], ['ID MAPEL', 'id_mapel', 'ID Mapel'], ['SEMESTER', 'semester', 'Semester'], ['JENIS UJIAN', 'jenis_ujian', 'Jenis Ujian'], ['ID UJIAN', 'id_ujian', 'ID Ujian'], ['DIAJUKAN OLEH', 'diajukan_oleh', 'Diajukan Oleh'], ['SISWA', 'siswa', 'Siswa'], ['ALASAN', 'alasan', 'Alasan'], ['USULAN TANGGAL', 'usulan_tanggal', 'Usulan Tanggal'], ['USULAN JAM', 'usulan_jam', 'Usulan Jam'], ['STATUS', 'status', 'Status'], ['TUJUAN', 'tujuan', 'Tujuan'], ['WAKTU DISPOSISI', 'waktu_disposisi', 'Waktu Disposisi'], ['PUTUSAN', 'putusan', 'Putusan'], ['PEMUTUS', 'pemutus', 'Pemutus'], ['WAKTU PUTUSAN', 'waktu_putusan', 'Waktu Putusan'], ['CATATAN PUTUSAN', 'catatan_putusan', 'Catatan Putusan'], ['AKSES MULAI', 'akses_mulai', 'Akses Mulai'], ['AKSES SELESAI', 'akses_selesai', 'Akses Selesai'], ['DIBUKA OLEH', 'dibuka_oleh', 'Dibuka Oleh'], ['WAKTU DIBUKA', 'waktu_dibuka', 'Waktu Dibuka'], ['CATATAN ADMIN', 'catatan_admin', 'Catatan Admin']] },
    ujk: { tab: 'Akses Ujian', awalan: 'AKS-', jenisBawaan: 'panjang', kol: [['ID', 'id', 'ID'], ['ID UJIAN', 'id_ujian', 'ID Ujian'], ['ID ROMBEL', 'id_rombel', 'ID Rombel'], ['NAMA SISWA', 'nama_siswa', 'Nama Siswa'], ['JENIS', 'jenis', 'Jenis'], ['MULAI', 'mulai', 'Mulai'], ['SELESAI', 'selesai', 'Selesai'], ['STATUS', 'status', 'Status'], ['ID PERMOHONAN', 'id_permohonan', 'ID Permohonan'], ['DIBUKA OLEH', 'dibuka_oleh', 'Dibuka Oleh'], ['WAKTU DIBUKA', 'waktu_dibuka', 'Waktu Dibuka'], ['RONDE', 'ronde', 'Ronde']] },
    // Hasil Ujian tidak punya kolom ID: kunci = ID Ujian|ID Rombel|Nama Siswa|Ronde|Jenis|Waktu
    ujh: { tab: 'Hasil Ujian', jenisBawaan: 'panjang', turunan: { kol: ['id_ujian', 'id_rombel', 'nama_siswa', 'ronde', 'jenis', 'waktu'] }, kol: [['ID UJIAN', 'id_ujian', 'ID Ujian'], ['ID ROMBEL', 'id_rombel', 'ID Rombel'], ['NAMA SISWA', 'nama_siswa', 'Nama Siswa'], ['RONDE', 'ronde', 'Ronde'], ['JENIS', 'jenis', 'Jenis'], ['NILAI', 'nilai', 'Nilai'], ['MAKS', 'maks', 'Maks'], ['PERSEN', 'persen', 'Persen'], ['BENAR', 'benar', 'Benar'], ['TOTAL', 'total', 'Total'], ['WAKTU', 'waktu', 'Waktu']] },
    // Rancangan 06b bagian 2: tab masa ujian (muTab_) + Percobaan/Soal Ujian. Tulisan langsung (IN2.UJ).
    muj: { tab: 'MASA UJIAN', jenisBawaan: 'panjang',
      kol: [['ID', 'id'], ['NAMA', 'nama'], ['JENIS', 'jenis'], ['SEMESTER', 'semester'], ['DARI', 'dari'], ['SAMPAI', 'sampai'], ['PESERTA', 'peserta'], ['CAKUPAN', 'cakupan'], ['KKM', 'kkm'], ['STATUS', 'status'], ['DIBUAT OLEH', 'dibuat_oleh'], ['DIBUAT PADA', 'dibuat_pada'], ['DITETAPKAN OLEH', 'ditetapkan_oleh'], ['DITETAPKAN PADA', 'ditetapkan_pada'], ['CATATAN', 'catatan'], ['SYARAT BAYAR', 'syarat_bayar'], ['KATEGORI BAYAR', 'kategori_bayar'], ['ID TAGIHAN', 'id_tagihan'], ['MODE', 'mode'], ['PISAH UNIT', 'pisah_unit'], ['TEMPAT', 'tempat'], ['UNIT TEMPAT', 'unit_tempat'], ['SESI NONAKTIF', 'sesi_nonaktif'], ['PERANGKAT', 'perangkat'], ['LOKASI', 'lokasi'], ['NILAI TERBUKA', 'nilai_terbuka']] },
    slu: { tab: 'SLOT UJIAN', jenisBawaan: 'panjang',
      kol: [['ID', 'id'], ['MASA', 'masa'], ['TANGGAL', 'tanggal'], ['JAM', 'jam'], ['DURASI', 'durasi'], ['KODE MAPEL', 'kode_mapel'], ['NAMA MAPEL', 'nama_mapel'], ['JUMLAH SOAL', 'jumlah_soal'], ['MUDAH', 'mudah'], ['SEDANG', 'sedang'], ['SULIT', 'sulit'], ['CATATAN', 'catatan'], ['TOKEN', 'token'], ['ROMBEL', 'rombel'], ['MODE', 'mode'], ['TUTUP', 'tutup']] },
    jun: { tab: 'JADWAL UNIT UJIAN', jenisBawaan: 'panjang',
      kol: [['ID', 'id'], ['ID UJIAN', 'id_ujian'], ['MASA', 'masa'], ['SLOT', 'slot'], ['UNIT', 'unit'], ['TANGGAL', 'tanggal'], ['JAM', 'jam'], ['DURASI', 'durasi'], ['MODE', 'mode'], ['DIBUAT OLEH', 'dibuat_oleh'], ['DIBUAT PADA', 'dibuat_pada']] },
    pwu: { tab: 'PENGAWAS UJIAN', jenisBawaan: 'panjang',
      kol: [['ID', 'id'], ['MASA', 'masa'], ['SLOT', 'slot'], ['ROMBEL', 'rombel'], ['RUANG', 'ruang'], ['ID PENGAWAS', 'id_pengawas'], ['NAMA PENGAWAS', 'nama_pengawas'], ['DIUBAH OLEH', 'diubah_oleh'], ['DIUBAH PADA', 'diubah_pada']] },
    twu: { tab: 'TAMBAH WAKTU UJIAN', jenisBawaan: 'panjang', turunan: { kol: ['waktu',  'id_ujian',  'id_rombel',  'nama_siswa'] },
      kol: [['WAKTU', 'waktu'], ['ID UJIAN', 'id_ujian'], ['ID ROMBEL', 'id_rombel'], ['NAMA SISWA', 'nama_siswa'], ['MENIT', 'menit'], ['ALASAN', 'alasan'], ['OLEH', 'oleh']] },
    plu: { tab: 'PELANGGARAN UJIAN', jenisBawaan: 'panjang', turunan: { kol: ['waktu',  'id_ujian',  'id_rombel',  'nama_siswa',  'jenis'] },
      kol: [['WAKTU', 'waktu'], ['ID UJIAN', 'id_ujian'], ['ID ROMBEL', 'id_rombel'], ['NAMA SISWA', 'nama_siswa'], ['JENIS', 'jenis'], ['DETAIL', 'detail'], ['OLEH', 'oleh']] },
    bau: { tab: 'BERITA ACARA UJIAN', jenisBawaan: 'panjang',
      kol: [['ID', 'id'], ['MASA', 'masa'], ['SLOT', 'slot'], ['ROMBEL', 'rombel'], ['ID PENGAWAS', 'id_pengawas'], ['NAMA PENGAWAS', 'nama_pengawas'], ['WAKTU', 'waktu'], ['TERDAFTAR', 'terdaftar'], ['HADIR', 'hadir'], ['TIDAK HADIR', 'tidak_hadir'], ['PELANGGARAN', 'pelanggaran'], ['KETERANGAN', 'keterangan'], ['TTD', 'ttd']] },
    pcu: { tab: 'Percobaan Ujian', jenisBawaan: 'panjang', turunan: { kol: ['id_ujian',  'id_rombel',  'nama_siswa'] }, bool: { terkunci: 1 }, jenis: { waktu_mulai: 'waktu', waktu_selesai: 'waktu' },
      kol: [['ID UJIAN', 'id_ujian', 'ID Ujian'], ['ID ROMBEL', 'id_rombel', 'ID Rombel'], ['NAMA SISWA', 'nama_siswa', 'Nama Siswa'], ['STATUS', 'status', 'Status'], ['PERCOBAAN PINDAH TAB', 'percobaan_pindah_tab', 'Percobaan Pindah Tab'], ['TERKUNCI', 'terkunci', 'Terkunci'], ['NILAI TOTAL', 'nilai_total', 'Nilai Total'], ['WAKTU MULAI', 'waktu_mulai', 'Waktu Mulai'], ['WAKTU SELESAI', 'waktu_selesai', 'Waktu Selesai']] },
    slj: { tab: 'Soal Ujian', jenisBawaan: 'panjang',
      kol: [['ID SOAL', 'id', 'ID Soal'], ['ID UJIAN', 'id_ujian', 'ID Ujian'], ['PERTANYAAN', 'pertanyaan', 'Pertanyaan'], ['OPSI A', 'opsi_a', 'Opsi A'], ['OPSI B', 'opsi_b', 'Opsi B'], ['OPSI C', 'opsi_c', 'Opsi C'], ['OPSI D', 'opsi_d', 'Opsi D'], ['OPSI E', 'opsi_e', 'Opsi E'], ['KUNCI JAWABAN (A/B/C/D/E)', 'kunci_jawaban', 'Kunci Jawaban (A/B/C/D/E)'], ['POIN', 'poin', 'Poin']] },
    // Rancangan 05a: kehadiran tatap muka & presensi KS (lewat absBaca_). Tulisan langsung (IN2.HADIR).
    sbl: { tab: 'SESI BELAJAR', jenisBawaan: 'panjang', jenis: { tanggal: 'tanggal', dicatat_pada: 'waktu', jam_hadir: 'jam' },
      kol: [['ID SESI', 'id'], ['TANGGAL', 'tanggal'], ['ROMBEL', 'rombel'], ['MAPEL', 'mapel'], ['TUTOR', 'tutor'], ['KEGIATAN', 'kegiatan'], ['JENIS ASESMEN', 'jenis_asesmen'], ['MATERI', 'materi'], ['TAHUN PELAJARAN', 'tahun_pelajaran'], ['SEMESTER', 'semester'], ['DICATAT OLEH', 'dicatat_oleh'], ['DICATAT PADA', 'dicatat_pada'], ['JADWAL', 'jadwal'], ['STATUS', 'status'], ['JAM HADIR', 'jam_hadir'], ['KETERANGAN', 'keterangan'], ['LAMPIRAN', 'lampiran'], ['UNIT', 'unit']] },
    pwb: { tab: 'PRESENSI WB', jenisBawaan: 'panjang', jenis: { jam: 'jam' },
      kol: [['ID PRESENSI', 'id'], ['JADWAL', 'jadwal'], ['WARGA BELAJAR', 'warga_belajar'], ['STATUS', 'status'], ['KETERANGAN', 'keterangan'], ['JAM', 'jam'], ['DICATAT OLEH', 'dicatat_oleh'], ['LAMPIRAN', 'lampiran']] },
    pks: { tab: 'PRESENSI KS', jenisBawaan: 'panjang', jenis: { tanggal: 'tanggal', jam: 'jam', tgl_mulai: 'tanggal', tgl_selesai: 'tanggal', diputus_pada: 'waktu', dicatat_pada: 'waktu' },
      kol: [['ID', 'id'], ['TANGGAL', 'tanggal'], ['JENIS', 'jenis'], ['JAM', 'jam'], ['PENGGUNA', 'pengguna'], ['NAMA', 'nama'], ['LAT', 'lat'], ['LNG', 'lng'], ['AKURASI', 'akurasi'], ['JARAK', 'jarak'], ['FOTO', 'foto'], ['CEK AI', 'cek_ai'], ['TGL MULAI', 'tgl_mulai'], ['TGL SELESAI', 'tgl_selesai'], ['TUJUAN', 'tujuan'], ['KETERANGAN', 'keterangan'], ['STATUS', 'status'], ['DIPUTUS OLEH', 'diputus_oleh'], ['DIPUTUS PADA', 'diputus_pada'], ['CATATAN', 'catatan'], ['DICATAT PADA', 'dicatat_pada']] },
    kdd: { tab: 'KODE DARURAT', jenisBawaan: 'panjang', jenis: { tanggal: 'tanggal', dibuat_pada: 'waktu', dipakai_pada: 'waktu' },
      kol: [['ID', 'id'], ['KODE', 'kode'], ['TUTOR', 'tutor'], ['NAMA TUTOR', 'nama_tutor'], ['TANGGAL', 'tanggal'], ['BERLAKU SAMPAI', 'berlaku_sampai'], ['DIBUAT OLEH', 'dibuat_oleh'], ['DIBUAT PADA', 'dibuat_pada'], ['DIPAKAI OLEH', 'dipakai_oleh'], ['DIPAKAI PADA', 'dipakai_pada'], ['SESI', 'sesi']] },
    // Rancangan 05b: absen harian (riwayat semester berjalan). ah_hadir tetap jalur cepat hari ini; antrean ah_tulis menulis ke sini.
    ahr: { tab: 'PRESENSI HARIAN', jenisBawaan: 'panjang', jenis: { tanggal: 'tanggal', jam_datang: 'jam', jam_pulang: 'jam', diubah_pada: 'waktu' },
      kol: [['ID', 'id'], ['TANGGAL', 'tanggal'], ['WARGA BELAJAR', 'warga_belajar'], ['NAMA', 'nama'], ['ROMBEL', 'rombel'], ['STATUS', 'status'], ['JAM DATANG', 'jam_datang'],
        ['JAM PULANG', 'jam_pulang'], ['KETERANGAN', 'keterangan'], ['DICATAT OLEH', 'dicatat_oleh'], ['DIUBAH PADA', 'diubah_pada']] }
  },
  URUT: ['program', 'tutor', 'mapel', 'rombel', 'enroll', 'unit', 'ruang', 'pengaturan', 'pengguna', 'peran', 'izin', 'tugas', 'kat', 'tag', 'ker', 'tf', 'trx',
    'hon', 'hbyr', 'slip', 'kw', 'va', 'gw', 'aqr', 'bs', 'dis', 'rfd', 'rfs', 'rft', 'rfp', 'rfn', 'rfk', 'pdm', 'prb', 'mtr', 'pmw',
    'sis', 'spin', 'prof', 'snon', 'nil', 'nu', 'ndis', 'rr', 'knk', 'ujj', 'uja', 'ujp', 'ujk', 'ujh', 'muj', 'slu', 'jun', 'pwu', 'twu', 'plu', 'bau', 'pcu', 'slj', 'sbl', 'pwb', 'pks', 'kdd', 'ahr'],
  // Rancangan 03a/03b: dimuat terpisah dari data induk (induk2_semua p_jenis)
  KEU: ['kat', 'tag', 'ker', 'tf', 'trx', 'hon', 'hbyr', 'slip', 'kw', 'va', 'gw', 'aqr', 'bs', 'dis'],
  // Rancangan 04: referral & pendaftaran. Dimuat per jenis (tabel-tabelnya saling lepas); tulisannya ikut antrean atomik keuangan,
  // sehingga mis. tagihan + REFERRAL DAFTAR pada putusan link pendaftaran tersimpan dalam satu kiriman.
  REF: ['rfd', 'rfs', 'rft', 'rfp', 'rfn', 'rfk', 'pdm', 'prb', 'mtr', 'pmw'],
  // Rancangan 04b: akun siswa. Diperlakukan seperti REF (dimuat per jenis, antrean atomik), sehingga mis. persetujuan pendaftaran
  // (PENDAFTARAN MANDIRI + Siswa) atau nonaktifkan akun (Siswa -> Siswa Nonaktif) tersimpan dalam satu kiriman.
  SIS: ['sis', 'spin', 'prof', 'snon'],
  NIL: ['nil', 'nu', 'ndis', 'rr', 'knk'],   // Rancangan 06a
  UJ: ['ujj', 'uja', 'ujp', 'ujk', 'ujh', 'muj', 'slu', 'jun', 'pwu', 'twu', 'plu', 'bau', 'pcu', 'slj'],   // Rancangan 06b (bagian 1 + 2)
  HADIR: ['sbl', 'pwb', 'pks', 'kdd', 'ahr'],   // Rancangan 05a + 05b
  PROP_SIDIK_NIL: 'IN2_SIDIK_NIL', IMPOR_BAGIAN: 1000,
  LAMA: ['program', 'tutor', 'mapel', 'rombel', 'enroll'],   // jenis utama bila Supabase belum pernah menjawab induk2_mode
  CACHE_MODE: 'in2_mode2', PROP_MODE: 'IN2_MODE2', PROP_MODE_LAMA: 'IN2_MODE', DETIK_MODE: 60,
  PROP_SIDIK: 'IN2_SIDIK', PROP_GALAT: 'IN2_GALAT_SIDIK', PROP_UJI: 'IN2_UJI_TGL',
  PROP_SALIN_SB: 'IN2_SALIN_SB', PROP_SALIN_SHEET: 'IN2_SALIN_SHEET', PROP_SALIN_CEK: 'IN2_SALIN_CEK', CACHE_KOTOR: 'in2_kotor', MENIT_CEK_SHEET: 15,
  PESAN_RO: 'Data induk sedang tidak bisa diubah: Supabase tidak terjangkau. Coba lagi beberapa menit lagi.',
  PESAN_RO_KEU: 'Data keuangan sedang tidak bisa diubah: Supabase tidak terjangkau. Coba lagi beberapa menit lagi.',
  PESAN_RO_REF: 'Data pendaftaran sedang tidak bisa diubah: server data tidak terjangkau. Coba lagi beberapa menit lagi.',
  PESAN_RO_SIS: 'Data akun siswa sedang tidak bisa diubah: server data tidak terjangkau. Coba lagi beberapa menit lagi.',
  PESAN_RO_NIL: 'Data nilai sedang tidak bisa diubah: server data tidak terjangkau. Coba lagi beberapa menit lagi.',
  PESAN_RO_UJ: 'Data ujian sedang tidak bisa diubah: server data tidak terjangkau. Coba lagi beberapa menit lagi.'
};
var IN2_MEMO_ = { semua: false, mode: null, data: null, tunda: null, tundaKeu: null, oleh: '', nomor: null };

// Rancangan 04: kaitan untuk tab yang dibuka langsung (getSheetByName). Jenis utama -> lembar tiruan; selain itu null (pakai Sheet).
function in2LembarUntuk_(nama) {
  if (nama === 'Absensi' && typeof abUtama_ === 'function' && abUtama_()) return abTiruan_();   // Rancangan 05c
  if (nama === 'Jawaban' && typeof jwUtama_ === 'function' && jwUtama_()) return jwSheetSemua_(true);   // Rancangan 07 (teks utuh)
  var j = in2Jenis_(nama);
  return j && in2Utama_(j) ? in2Baca_(nama).sh : null;
}

// 06b: tab Sheet atau lembar tiruan (jenis utama) untuk kode yang memakai ss.getSheetByName langsung.
function in2SheetAtau_(ss, nama) { var t = in2LembarUntuk_(nama); return t || ss.getSheetByName(nama); }

// Nama tab (seperti dipakai absBaca_/simTab_) -> jenis ('rombel', ...) atau ''.
function in2Jenis_(nama) {
  for (var j in IN2.TABEL) if (IN2.TABEL[j].tab === nama) return j;
  return '';
}
function in2Hdr_(j) { return IN2.TABEL[j].kol.map(function(k) { return k[2] || k[0]; }); }
function in2Kunci_(j) { return IN2.TABEL[j].turunan ? 'id' : IN2.TABEL[j].kol[0][1]; }
// Rancangan 02d: kunci turunan dari objek (bentuk in2Objek_); '' bila salah satu bagiannya kosong.
function in2IdTurunan_(j, o) {
  var tr = IN2.TABEL[j].turunan, teks = function(k) { return String(o[k] === undefined || o[k] === null ? '' : o[k]); };
  // Rancangan 03b: cadangan {kolom: kolom pengganti} dipakai bila kolom itu kosong (BIAYA STANDAR: KUNCI kosong -> ID WB)
  var bag = tr.kol.map(function(k) { var v = teks(k); return v === '' && tr.cadangan && tr.cadangan[k] ? teks(tr.cadangan[k]) : v; });
  if (bag.some(function(x) { return x === ''; })) return '';
  var id = bag.join('|');
  return tr.kecil ? id.toLowerCase() : id;
}
function in2Keu_(j) { return IN2.KEU.indexOf(j) >= 0; }
function in2Ref_(j) { return IN2.REF.indexOf(j) >= 0 || IN2.SIS.indexOf(j) >= 0 || in2Nil_(j); }   // 04b/06a/06b: akun siswa, nilai & ujian diperlakukan sama
// 06a/06b: tabel besar (impor bertahap, dimuat per jenis)
function in2Nil_(j) { return IN2.NIL.indexOf(j) >= 0 || IN2.UJ.indexOf(j) >= 0 || IN2.HADIR.indexOf(j) >= 0; }
// Rancangan 04: jenis yang tulisannya ikut antrean atomik (keuangan + referral/pendaftaran)
// 06b: tab ujian TIDAK ikut antrean atomik: tiap tulisan langsung terkirim (satu RPC), sehingga aman di dalam ±47 bagian LockService
// kode ujian (kunci dilepas setelah data sudah di database) tanpa perlu in2KunciMulai_ di setiap tempat.
function in2Uj_(j) { return IN2.UJ.indexOf(j) >= 0 || IN2.HADIR.indexOf(j) >= 0; }   // 05a: kehadiran juga langsung
function in2Atom_(j) { return (in2Keu_(j) || in2Ref_(j)) && !in2Uj_(j); }
function in2AtomSemua_() { return IN2.KEU.concat(IN2.REF, IN2.SIS, IN2.NIL); }
function in2PesanRo_(j) { return in2Keu_(j) ? IN2.PESAN_RO_KEU : (IN2.UJ.indexOf(j) >= 0 ? IN2.PESAN_RO_UJ : in2Nil_(j) ? IN2.PESAN_RO_NIL : IN2.SIS.indexOf(j) >= 0 ? IN2.PESAN_RO_SIS : (in2Ref_(j) ? IN2.PESAN_RO_REF : IN2.PESAN_RO)); }
function in2Judul_(j, k) { var x = IN2.TABEL[j].kol.filter(function(q) { return q[1] === k; })[0]; return x ? (x[2] || x[0]) : k; }

// {jenis: true} untuk jenis yang utama (Supabase). Supabase tidak menjawab -> jawaban terakhir yang tersimpan.
// Sakelar di daftar induk2_sumber_tabel yang bukan tabel IN2 (jalur khusus): abo = Absensi (05c), nld = nilai diskusi (06c), jwb = tab Jawaban (07).
var IN2_SAKELAR_LAIN_ = { abo: true, nld: true, jwb: true };
function in2Mode_() {
  if (IN2_MEMO_.mode !== null) return IN2_MEMO_.mode;
  var c = CacheService.getScriptCache(), daftar = null;
  try { daftar = JSON.parse(c.get(IN2.CACHE_MODE) || 'null'); } catch (e) {}
  if (!Array.isArray(daftar)) {
    var sp = PropertiesService.getScriptProperties();
    if (!bljKunci_()) daftar = [];
    else {
      var r = bljRpc_('induk2_mode', {});
      if (r && r.kode === 200 && r.data && Array.isArray(r.data.utama)) {
        daftar = r.data.utama;
        try { sp.setProperty(IN2.PROP_MODE, JSON.stringify(daftar)); } catch (eP) {}
      } else {
        try { daftar = JSON.parse(sp.getProperty(IN2.PROP_MODE) || 'null'); } catch (eJ) {}
        if (!Array.isArray(daftar)) daftar = sp.getProperty(IN2.PROP_MODE_LAMA) === 'supabase' ? IN2.LAMA.slice() : [];
      }
    }
    try { c.put(IN2.CACHE_MODE, JSON.stringify(daftar), IN2.DETIK_MODE); } catch (eC) {}
  }
  var m = {};
  daftar.forEach(function(j) { if (IN2.TABEL[j] || IN2_SAKELAR_LAIN_[j]) m[j] = true; });
  IN2_MEMO_.mode = m;
  return m;
}
// in2Utama_(jenis): jenis itu utama? Tanpa jenis: ada jenis yang utama?
function in2Utama_(j) {
  var m = in2Mode_();
  if (j === undefined) return IN2.URUT.some(function(x) { return !!m[x]; });
  return !!m[j];
}
// Jenis (urut induk -> anak) yang utama (true) atau masih bayangan (false)
function in2Daftar_(utama) { var m = in2Mode_(); return IN2.URUT.filter(function(j) { return !!m[j] === utama; }); }
function in2Oleh_(nama) { IN2_MEMO_.oleh = String(nama || '').slice(0, 100); }

// ---------- normalisasi ----------
function in2Nilai_(j, k, v) {
  var s = IN2.TABEL[j];
  if ((s.bool || {})[k]) {
    if ((v === '' || v === null || v === undefined) && (s.boolKosong || {})[k] !== undefined) return s.boolKosong[k];
    return absBenar_(v);
  }
  var jn = (s.jenis || {})[k] || s.jenisBawaan;
  if (jn === 'angka') {
    if (typeof v === 'number') return isFinite(v) ? String(Math.round(v)) : '';
    return String(v === null || v === undefined ? '' : v).replace(/\D/g, '').replace(/^0+(?=\d)/, '');
  }
  if (jn === 'jam') {
    if (v instanceof Date) return Utilities.formatDate(v, absTz_(), 'HH:mm');
    var m = /^\s*(\d{1,2})[.:](\d{2})/.exec(String(v === null || v === undefined ? '' : v));
    return m ? ('0' + m[1]).slice(-2) + ':' + m[2] : wbbTeks_(v);
  }
  if (jn === 'panjang') return String(v === null || v === undefined ? '' : (v instanceof Date ? sTeks_(v) : v)).replace(/\r\n?/g, '\n').trim();
  if (jn === 'desimal') return in2Desimal_(v);
  if (jn === 'tanggal' && v instanceof Date) return Utilities.formatDate(v, absTz_(), 'yyyy-MM-dd');
  if (jn === 'bulan' && v instanceof Date) return Utilities.formatDate(v, absTz_(), 'yyyy-MM');
  if (jn === 'waktu' && v instanceof Date) return Utilities.formatDate(v, absTz_(), 'yyyy-MM-dd HH:mm:ss');
  return wbbTeks_(v);
}
// Rancangan 03a: angka uang/tarif -> teks angka baku ("20000", "2.5"). Tulisan seperti "Rp 1.500.000" / "2,5" dibaca seperti keuAngka_;
// isi yang bukan angka dibiarkan (Supabase menolaknya: "Isian angka tidak sah").
function in2Desimal_(v) {
  if (v === null || v === undefined || v === '') return '';
  if (typeof v === 'number') return isFinite(v) ? String(Math.round(v * 1e6) / 1e6) : '';
  var s = String(v).trim();
  if (!s) return '';
  if (/^-?\d+(\.\d+)?$/.test(s) && !/^-?\d{1,3}(\.\d{3})+$/.test(s)) return String(Number(s));
  if (/^(rp\.?\s*)?-?[\d.,]+$/i.test(s) && /\d/.test(s)) return String(Math.round(keuAngka_(s) * 1e6) / 1e6);
  return s;
}
// Rancangan 02c: kode akses staf -> hash sha256(pepper:staf:ID:KODE) (sama dengan iksData_ / staf_masuk).
// Sel berisi hash (64 hex) dibiarkan; kosong tetap kosong. Teks biasa tidak pernah dikirim ke Supabase.
function in2KodeHash_(id, v) {
  var s = String(v === null || v === undefined ? '' : v).trim();
  if (!s || /^[0-9a-f]{64}$/.test(s)) return s;
  return sha256_(pepper_() + ':staf:' + String(id || '').trim() + ':' + s.toUpperCase());
}
function in2HashKah_(s) { return /^[0-9a-f]{64}$/.test(String(s || '')); }
// Baris tabel (Sheet atau maya) -> objek {kolom: nilai} (kolom yang tidak ada di tab tidak diisi).
function in2Objek_(j, t, row) {
  var o = {}, s = IN2.TABEL[j];
  s.kol.forEach(function(k) { var i = t.h[k[0]]; if (i !== undefined) o[k[1]] = in2Nilai_(j, k[1], row[i]); });
  if (s.hash) Object.keys(s.hash).forEach(function(k) { if (o[k] !== undefined) o[k] = in2KodeHash_(o[in2Kunci_(j)], o[k]); });
  if (s.turunan) o.id = in2IdTurunan_(j, o);
  return o;
}
// Sel kode di baris (lembar tiruan) diganti hash-nya: tabel maya tidak pernah menyimpan kode teks biasa.
function in2HashSel_(j, t, row, o) {
  var s = IN2.TABEL[j];
  if (s.hash) s.kol.forEach(function(k) { if (s.hash[k[1]] && t.h[k[0]] !== undefined && o[k[1]] !== undefined) row[t.h[k[0]]] = o[k[1]]; });
}
// Isi tab dalam bentuk kiriman (tanpa baris kosong / ID ganda). tabel = {jenis: t} opsional; js = jenis (bawaan semua).
// Kolom jam dibaca dari tampilan sel (nilai jam di Sheet = tanggal 1899 yang zona waktunya tidak bisa dipercaya).
function in2Data_(tabel, js) {
  var out = {};
  (js || IN2.URUT).forEach(function(j) {
    var t = (tabel && tabel[j]) || in2BacaSheet_(j), kunci = in2Kunci_(j), ada = {}, baris = [];
    var kolJam = IN2.TABEL[j].kol.filter(function(k) { return (IN2.TABEL[j].jenis || {})[k[1]] === 'jam' && t.h[k[0]] !== undefined; });
    var tampil = kolJam.length && t.v.length > 1 ? t.sh.getRange(1, 1, t.v.length, t.v[0].length).getDisplayValues() : null;
    for (var i = 1; i < t.v.length; i++) {
      var row = t.v[i];
      if (tampil) { row = row.slice(); kolJam.forEach(function(k) { row[t.h[k[0]]] = tampil[i][t.h[k[0]]]; }); }
      var o = in2Objek_(j, t, row);
      if (!o[kunci] || ada[o[kunci]]) continue;
      ada[o[kunci]] = true;
      baris.push(o);
    }
    out[j] = baris;
  });
  return out;
}
// Tab Sheet (absBaca_); Rancangan 03b: tab yang belum pernah dibuat (mis. SLIP HONOR) = tabel kosong.
function in2BacaSheet_(j) {
  try { return absBaca_(IN2.TABEL[j].tab); } catch (e) {
    if (simSs_().getSheetByName(simNamaTab_(IN2.TABEL[j].tab))) throw e;
    var hdr = in2Hdr_(j), t = { v: [hdr], h: {}, sh: null };
    hdr.forEach(function(x, i) { t.h[String(x).trim().toUpperCase()] = i; });
    return t;
  }
}
// Isi induk2_semua -> bentuk yang sama dengan in2Data_.
function in2Normal_(d, js) {
  var out = {};
  (js || IN2.URUT).forEach(function(j) {
    out[j] = (d[j] || []).map(function(x) {
      var o = {};
      IN2.TABEL[j].kol.forEach(function(k) { var v = x[k[1]]; o[k[1]] = (IN2.TABEL[j].bool || {})[k[1]] ? v === true : in2Nilai_(j, k[1], wbuIsi_(v)); });
      if (IN2.TABEL[j].turunan) o.id = in2IdTurunan_(j, o);
      return o;
    });
  });
  return out;
}
// Bandingkan per kolom. Hasil {cocok, selisih, contoh}
function in2Banding_(a, b, js) {
  var cocok = 0, selisih = 0, contoh = [];
  var catat = function(j, id, nama, beda) { selisih++; if (contoh.length < 20) contoh.push({ jenis: j, id: id, nama: nama || '', beda: beda.slice(0, 5) }); };
  (js || IN2.URUT).forEach(function(j) {
    var kunci = in2Kunci_(j), peta = {};
    (b[j] || []).forEach(function(x) { peta[x[kunci]] = x; });
    (a[j] || []).forEach(function(x) {
      var y = peta[x[kunci]], beda = [];
      if (!y) beda.push('tidak ada di Supabase');
      else IN2.TABEL[j].kol.forEach(function(k) { if (String(x[k[1]]) !== String(y[k[1]])) beda.push(k[1] + ': "' + x[k[1]] + '" ≠ "' + y[k[1]] + '"'); });
      if (y) delete peta[x[kunci]];
      if (beda.length) catat(j, x[kunci], x.nama, beda); else cocok++;
    });
    Object.keys(peta).forEach(function(id) { catat(j, id, peta[id].nama, ['tidak ada di Sheet']); });
  });
  return { cocok: cocok, selisih: selisih, contoh: contoh };
}
function in2Jumlah_(d) { return Object.keys(d).reduce(function(n, j) { return n + (d[j] || []).length; }, 0); }

// ---------- bayangan (sakelar mati) ----------
function in2Kirim_(paksa) {
  if (!bljKunci_()) return null;
  var js = in2Daftar_(false), jsNil = js.filter(in2Nil_), nil = null;
  if (!js.length) return 'utama';
  if (jsNil.length) nil = in2ImporNil_(jsNil, paksa);   // Rancangan 06a
  js = js.filter(function(j) { return !in2Nil_(j); });
  if (!js.length) return { nilai: nil };
  var sp = PropertiesService.getScriptProperties(), d = in2Data_(null, js), sd = aisSidik_(JSON.stringify(d));
  if (!paksa && sp.getProperty(IN2.PROP_SIDIK) === sd) return 'sama';
  var r = bljRpc_('induk2_bayangan_set', { p_data: d });
  if (!r || r.kode !== 200 || !r.data) {
    try { pmlCatatGalat_('pemicu', 'in2Kirim_', 'HTTP ' + (r && r.kode) + ' ' + JSON.stringify(r && r.data).slice(0, 300), '', '', ''); } catch (eL) {}
    return 'gagal';
  }
  if (r.data.utama) return 'utama';
  sp.setProperty(IN2.PROP_SIDIK, sd);
  var galat = r.data.galat || [];
  if (galat.length) {
    var sg = aisSidik_(JSON.stringify(galat)) + '|' + absHariIni_();
    if (sp.getProperty(IN2.PROP_GALAT) !== sg) {
      sp.setProperty(IN2.PROP_GALAT, sg);
      try {
        pmlCatatGalat_('pemicu', 'in2Kirim_', galat.length + ' baris data induk (' + js.join('/') + ') tidak bisa masuk Supabase (aturan relasi / unik / format)',
          galat.slice(0, 10).map(function(g) { return g.tabel + ' ' + g.id + (g.nama ? ' ' + g.nama : '') + ': ' + g.galat; }).join('\n'), '', '');
      } catch (eG) {}
    }
  }
  return { jumlah: r.data.jumlah, galat: galat.length, dilewati: r.data.dilewati };
}
function in2Paritas_(d, js) {
  js = js || in2Daftar_(false);
  if (!js.length) return null;
  var r = bljRpc_('induk2_semua', {});
  if (!r || r.kode !== 200 || !r.data) return null;
  d = d || in2Data_(null, js);
  var sb = in2Normal_(r.data, js), b = in2Banding_(d, sb, js);
  var hasil = { jenis: js, jumlahSheet: in2Jumlah_(d), jumlahSb: in2Jumlah_(sb), cocok: b.cocok, selisih: b.selisih, contoh: b.contoh };
  bljRpc_('induk2_paritas_catat', { p_isi: hasil });
  return hasil;
}
// Rancangan 06a: bayangan tabel nilai = isi ulang bertahap (induk2_impor; reset di bagian pertama) bila isi tab berubah.
// Baris tanpa ID / ID ganda tidak terkirim (in2Data_) dan dilaporkan ke Log Galat agar tidak hilang saat sakelar dinyalakan.
function in2ImporNil_(js, paksa) {
  var sp = PropertiesService.getScriptProperties(), peta = in2PetaProp_(sp, IN2.PROP_SIDIK_NIL), hasil = {};
  js.forEach(function(j) {
    var t = in2BacaSheet_(j), d = in2Data_({ [j]: t }, [j])[j], sd = aisSidik_(JSON.stringify(d));
    if (!paksa && peta[j] === sd) { hasil[j] = 'sama'; return; }
    var isi = 0;
    for (var i = 1; i < t.v.length; i++) if (t.v[i].some(function(x) { return String(x === null || x === undefined ? '' : x).trim() !== ''; })) isi++;
    for (var k = 0; k === 0 || k < d.length; k += IN2.IMPOR_BAGIAN) {
      var r = bljRpc_('induk2_impor', { p_n: j, p_baris: d.slice(k, k + IN2.IMPOR_BAGIAN), p_reset: k === 0 });
      if (!r || r.kode !== 200) {
        try { pmlCatatGalat_('pemicu', 'in2ImporNil_', IN2.TABEL[j].tab + ' gagal diimpor (HTTP ' + (r && r.kode) + '): ' + JSON.stringify(r && r.data).slice(0, 300), '', '', ''); } catch (eL) {}
        hasil[j] = 'gagal';
        return;
      }
    }
    if (isi > d.length) {
      try { pmlCatatGalat_('pemicu', 'in2ImporNil_', (isi - d.length) + ' baris ' + IN2.TABEL[j].tab + ' tanpa ID / ID ganda tidak ikut ke Supabase', '', '', ''); } catch (eL2) {}
    }
    peta[j] = sd;
    sp.setProperty(IN2.PROP_SIDIK_NIL, JSON.stringify(peta));
    hasil[j] = { baris: d.length, terlewat: Math.max(0, isi - d.length) };
  });
  return hasil;
}

// Dipanggil iksPemicu_
function in2Pemicu_() {
  var h = {};
  if (in2Utama_()) {
    try { h.salin = in2Salin_(false); } catch (eS) { try { pmlCatatGalat_('pemicu', 'in2Salin_', String(eS && eS.message || eS), eS && eS.stack, '', ''); } catch (eL) {} h.salin = 'gagal'; }
  }
  // Rancangan 05c: cadangan tab Absensi dari bl_absensi
  if (typeof abSalin_ === 'function') { try { h.absensi = abSalin_(); } catch (eA) { try { pmlCatatGalat_('pemicu', 'abSalin_', String(eA && eA.message || eA), eA && eA.stack, '', ''); } catch (eL2) {} } }
  if (!in2Daftar_(false).length) return h;
  h.kirim = in2Kirim_(false);
  try {
    var sp = PropertiesService.getScriptProperties(), hari = absHariIni_();
    if (h.kirim !== 'gagal' && h.kirim !== null && sp.getProperty(IN2.PROP_UJI) !== hari && Number(Utilities.formatDate(new Date(), 'Asia/Jakarta', 'H')) >= 1) {
      var p = in2Paritas_();
      if (p) { sp.setProperty(IN2.PROP_UJI, hari); h.paritas = { cocok: p.cocok, selisih: p.selisih }; }
    }
  } catch (eP) { try { pmlCatatGalat_('pemicu', 'in2Paritas_', String(eP && eP.message || eP), eP && eP.stack, '', ''); } catch (eL2) {} }
  return h;
}

// ---------- baca (sakelar hidup) ----------
function in2Baca_(nama) {
  var j = in2Jenis_(nama);
  if (!IN2_MEMO_.data || !IN2_MEMO_.data[j]) in2Muat_(j);
  return IN2_MEMO_.data[j];
}
// Rancangan 03a: data induk dan keuangan dimuat terpisah (kelompok jenis j), agar baca rombel tidak ikut membawa transaksi.
// Rancangan 04: referral/pendaftaran dimuat per jenis.
function in2Muat_(jenis) {
  var keu = in2Keu_(jenis), js = in2Ref_(jenis) ? [jenis] : in2Daftar_(true).filter(function(j) { return in2Keu_(j) === keu && !in2Ref_(j); });
  // v1.166.0: di pemicu (IN2_MEMO_.semua) semua jenis yang belum dimuat diambil sekaligus: satu RPC per putaran, bukan ~7
  if (IN2_MEMO_.semua) {
    var ada = IN2_MEMO_.data || {};
    js = in2Daftar_(true).filter(function(j) { return !ada[j]; });
    if (js.indexOf(jenis) < 0) js.push(jenis);
  }
  var r = bljRpcBaca_('induk2_semua', { p_jenis: js }), data = IN2_MEMO_.data || {};
  if (r && r.kode === 200 && r.data && js.every(function(j) { return Array.isArray(r.data[j]); })) {
    in2IsiMemo_(r.data, js);
    return;
  } else {
    try { pmlCatatGalat_('server', 'in2Muat_', 'induk2_semua gagal (HTTP ' + (r && r.kode) + '): ' + (keu ? 'keuangan' : IN2.UJ.indexOf(jenis) >= 0 ? 'ujian' : in2Nil_(jenis) ? 'nilai' : (IN2.SIS.indexOf(jenis) >= 0 ? 'akun siswa' : (in2Ref_(jenis) ? 'referral/pendaftaran' : 'data induk'))) + ' (' + js.join('/') + ') dibaca dari salinan Sheet, penulisan ditolak', '', '', ''); } catch (eL) {}
    js.forEach(function(j) { data[j] = in2DariSheet_(j, true); });
  }
  IN2_MEMO_.data = data;
}
// Isi memo baca dari hasil induk2_semua (mentah) untuk jenis js.
function in2IsiMemo_(mentah, js) {
  var sb = in2Normal_(mentah, js), data = IN2_MEMO_.data || {};
  js.forEach(function(j) {
    data[j] = in2Tabel_(j, in2Hdr_(j), sb[j].map(function(x) { return IN2.TABEL[j].kol.map(function(k) { return x[k[1]]; }); }), false);
  });
  if (mentah._nomor && typeof mentah._nomor === 'object') IN2_MEMO_.nomor = mentah._nomor;
  IN2_MEMO_.data = data;
}
function in2Tabel_(j, hdr, rows, ro) {
  var t = { v: [hdr.slice()].concat(rows), h: {} };
  hdr.forEach(function(x, i) { t.h[String(x).trim().toUpperCase()] = i; });
  t.sh = in2Lembar_(j, t, ro);
  return t;
}
function in2DariSheet_(j, ro) {
  var sh = simSs_().getSheetByName(simNamaTab_(IN2.TABEL[j].tab));
  var v = sh && sh.getLastRow() >= 1 ? sh.getDataRange().getValues() : [in2Hdr_(j)];
  return in2Tabel_(j, v[0].map(function(x) { return String(x).trim(); }), v.slice(1), ro);
}

// ---------- lembar tiruan ----------
function in2Lembar_(j, t, ro) {
  var nama = simNamaTab_(IN2.TABEL[j].tab);
  var lebar = function() { return t.v[0].length; };
  var sh = {
    _in2: j,
    getName: function() { return nama; },
    getParent: function() { return simSs_(); },
    getLastRow: function() { return t.v.length; },
    getLastColumn: lebar, getMaxColumns: lebar,
    getMaxRows: function() { return t.v.length + 1000; },
    getFrozenRows: function() { return 1; },
    setFrozenRows: function() { return sh; }, autoResizeColumns: function() { return sh; }, setColumnWidth: function() { return sh; },
    getDataRange: function() { return rentang(1, 1, t.v.length, lebar()); },
    getRange: function(a, b, c, d) {
      if (typeof a !== 'number') throw new Error('Data induk (Supabase): getRange hanya menerima nomor baris/kolom.');
      return rentang(a, b, c || 1, d || 1);
    },
    appendRow: function(row) { in2Tulis_(j, t, ro, t.v.length + 1, 1, [row]); return sh; },
    deleteRow: function(n) { in2Hapus_(j, t, ro, [n]); return sh; },
    // 06b: RangeList sel A1 (mis. ['H12', 'H15']) -> setValue per sel
    getRangeList: function(daftar) {
      return { setValue: function(x) {
        var q = IN2_MEMO_.ujSekaligus = [];   // semua sel -> satu RPC
        try {
          (daftar || []).forEach(function(a1) {
            var m = /^([A-Z]+)(\d+)$/.exec(String(a1)), c = 0;
            if (!m) throw new Error('RangeList: hanya sel tunggal A1.');
            for (var i = 0; i < m[1].length; i++) c = c * 26 + (m[1].charCodeAt(i) - 64);
            in2Tulis_(j, t, ro, Number(m[2]), c, [[x]]);
          });
        } finally { IN2_MEMO_.ujSekaligus = null; }
        var galat = q.length ? in2KirimOp_(q).filter(function(h) { return !h.ok; }).map(function(h) { return h.galat || 'gagal'; }) : [];
        if (galat.length) { IN2_MEMO_.data && delete IN2_MEMO_.data[j]; throw new Error(galat.join(' · ')); }
        return this;
      } };
    },
    deleteRows: function(n, k) { var a = []; for (var i = 0; i < k; i++) a.push(n + i); in2Hapus_(j, t, ro, a); return sh; },
    insertColumnAfter: function() { throw new Error('Kolom ' + nama + ' tidak bisa ditambah: data tersimpan di Supabase.'); },
    clear: function() { throw new Error(nama + ' tidak bisa dikosongkan.'); }
  };
  sh.clearContents = sh.clear;
  function rentang(r, c, nr, nc) {
    var g = {
      getRow: function() { return r; }, getColumn: function() { return c; }, getNumRows: function() { return nr; }, getNumColumns: function() { return nc; },
      getLastRow: function() { return r + nr - 1; }, getSheet: function() { return sh; },
      getValues: function() {
        var out = [];
        for (var i = 0; i < nr; i++) {
          var row = t.v[r - 1 + i] || [], o = [];
          for (var k = 0; k < nc; k++) { var x = row[c - 1 + k]; o.push(x === undefined ? '' : x); }
          out.push(o);
        }
        return out;
      },
      getValue: function() { return g.getValues()[0][0]; },
      getDisplayValues: function() { return g.getValues().map(function(row) { return row.map(function(x) { return x === true ? 'TRUE' : (x === false ? 'FALSE' : (x instanceof Date ? sTeks_(x) : String(x))); }); }); },
      getDisplayValue: function() { return g.getDisplayValues()[0][0]; },
      setValues: function(vals) { in2Tulis_(j, t, ro, r, c, vals); return g; },
      setValue: function(x) { in2Tulis_(j, t, ro, r, c, [[x]]); return g; },
      clearContent: function() {
        var vals = [];
        for (var i = 0; i < nr; i++) { var o = []; for (var k = 0; k < nc; k++) o.push(''); vals.push(o); }
        in2Tulis_(j, t, ro, r, c, vals);
        return g;
      }
    };
    ['setNumberFormat', 'setNumberFormats', 'setFontWeight', 'setFontWeights', 'setBackground', 'setHorizontalAlignment', 'setWrap', 'setFontColor', 'insertCheckboxes',
      'setDataValidation', 'setDataValidations', 'clearDataValidations']
      .forEach(function(k) { g[k] = function() { return g; }; });
    return g;
  }
  return sh;
}

// Isi baris BARU: sel kosong (termasuk boolean) tidak dikirim -> nilai bawaan Supabase
function in2IsiBaru_(j, t, row, o) {
  var sel = {}, isi = {};
  IN2.TABEL[j].kol.forEach(function(kv) { var i = t.h[kv[0]]; sel[kv[1]] = i === undefined ? '' : row[i]; });
  Object.keys(o).forEach(function(k) { if (o[k] !== '' && !(sel[k] === '' || sel[k] === null || sel[k] === undefined)) isi[k] = o[k]; });
  return isi;
}
// Rancangan 02d: tabel berkunci turunan. Kunci berubah -> [hapus lama, simpan baru]; baris dikosongkan -> hapus.
function in2OperasiTurunan_(j, t, lama, row) {
  var o = in2Objek_(j, t, row), idB = o.id, idL = lama ? in2Objek_(j, t, lama).id : '';
  delete o.id;
  if (lama && idL && idB === idL) {
    var a = in2Objek_(j, t, lama), isi = {};
    Object.keys(o).forEach(function(k) { if (a[k] !== o[k]) isi[k] = o[k]; });
    return Object.keys(isi).length ? { tabel: j, aksi: 'simpan', id: idL, isi: isi } : null;
  }
  var adaIsi = Object.keys(o).some(function(k) { return o[k] !== '' && o[k] !== false; });
  var hapus = lama && idL ? { tabel: j, aksi: 'hapus', id: idL } : null;
  if (!adaIsi) return hapus;
  if (!idB) throw new Error(IN2.TABEL[j].turunan.kol.map(function(k) { return in2Judul_(j, k); }).join(' dan ') + ' wajib diisi.');
  var baru = { tabel: j, aksi: 'simpan', id: idB, isi: in2IsiBaru_(j, t, row, o) };
  return hapus ? [hapus, baru] : baru;
}
// Satu baris (lama -> baru) menjadi satu operasi induk2_tulis (atau daftar operasi). null = tidak berubah.
function in2Operasi_(j, t, lama, row) {
  if (IN2.TABEL[j].turunan) return in2OperasiTurunan_(j, t, lama, row);
  var kunci = in2Kunci_(j), iId = t.h[IN2.TABEL[j].kol[0][0]], o = in2Objek_(j, t, row), isi = {};
  delete o[kunci];
  if (!lama) {
    var adaIsi = Object.keys(o).some(function(k) { return o[k] !== '' && o[k] !== false; });
    var id = wbbTeks_(row[iId]);
    if (!adaIsi && !id) return null;
    if (!id) {
      if (IN2.TABEL[j].awalan === undefined) throw new Error(IN2.TABEL[j].kol[0][0] + ' wajib diisi.');
      id = IN2.TABEL[j].awalan + absId_();
      row[iId] = id;
      if (IN2.TABEL[j].hash) { o = in2Objek_(j, t, row); delete o[kunci]; }   // hash kode memakai ID
    }
    in2HashSel_(j, t, row, o);
    return { tabel: j, aksi: 'simpan', id: id, isi: in2IsiBaru_(j, t, row, o) };
  }
  var idL = wbbTeks_(lama[iId]);
  if (wbbTeks_(row[iId]) !== idL) throw new Error(IN2.TABEL[j].kol[0][0] + ' tidak bisa diubah.');
  in2HashSel_(j, t, row, o);
  var a = in2Objek_(j, t, lama);
  Object.keys(o).forEach(function(k) { if (a[k] !== o[k]) isi[k] = o[k]; });
  if (!Object.keys(isi).length) return null;
  return { tabel: j, aksi: 'simpan', id: idL, isi: isi };
}
// Antrean untuk jenis j: keuangan -> antrean keuangan (in2KeuAtomik_) bila aktif; selain itu antrean data induk (in2Tunda_).
function in2AntreanUntuk_(j) {
  if (in2Uj_(j)) return IN2_MEMO_.ujSekaligus || null;   // 06b: langsung (kecuali RangeList: dikumpulkan)
  if (IN2_MEMO_.tundaKeu && in2Atom_(j)) return IN2_MEMO_.tundaKeu;
  return IN2_MEMO_.tunda || null;
}
function in2Tulis_(j, t, ro, r, c, vals) {
  if (ro) throw new Error(in2PesanRo_(j));
  var kerja = [];
  (vals || []).forEach(function(nilai, i) {
    var b = r + i;
    if (b === 1) {
      var beda = (nilai || []).some(function(x, k) { return String(x).trim().toUpperCase() !== String(t.v[0][c - 1 + k] === undefined ? '' : t.v[0][c - 1 + k]).trim().toUpperCase(); });
      if (beda) throw new Error('Judul kolom ' + IN2.TABEL[j].tab + ' tidak bisa diubah.');
      return;
    }
    var lama = b <= t.v.length ? t.v[b - 1] : null, row = lama ? lama.slice() : t.v[0].map(function() { return ''; });
    (nilai || []).forEach(function(x, k) { if (c - 1 + k < row.length) row[c - 1 + k] = x; });   // Date: in2Nilai_ (waktu = sampai detik)
    var op = in2Operasi_(j, t, lama, row);
    if (op) kerja.push({ b: b, row: row, ops: [].concat(op) });
  });
  if (!kerja.length) return;
  var terapkan = function(k) {
    var rapi = k.row.map(function(x, i) { var kol = IN2.TABEL[j].kol.filter(function(q) { return t.h[q[0]] === i; })[0]; return kol ? in2Nilai_(j, kol[1], x) : x; });
    if (k.b <= t.v.length) t.v[k.b - 1] = rapi; else t.v.push(rapi);
  };
  var q = in2AntreanUntuk_(j);
  if (q) { kerja.forEach(function(k) { terapkan(k); k.ops.forEach(function(op) { in2Antre_(op, q); }); }); return; }
  var semua = [];
  kerja.forEach(function(k) { k.ops.forEach(function(op) { semua.push(op); }); });
  var hasil = in2KirimOp_(semua), galat = [], n = 0, berhasil = 0;
  kerja.forEach(function(k) {
    var ok = true;
    k.ops.forEach(function() { var h = hasil[n++] || {}; if (!h.ok) { ok = false; galat.push(h.galat || 'gagal'); } });
    if (ok) { terapkan(k); berhasil++; }
  });
  if (j === 'pengguna' && berhasil) in2StafSegera_();
  if (galat.length) throw new Error(galat.join(' · '));
}
function in2Hapus_(j, t, ro, daftar) {
  if (ro) throw new Error(in2PesanRo_(j));
  var iId = t.h[IN2.TABEL[j].kol[0][0]], ops = [], baris = [];
  daftar.forEach(function(b) {
    if (b < 2 || b > t.v.length) return;
    baris.push(b);
    var id = IN2.TABEL[j].turunan ? in2Objek_(j, t, t.v[b - 1]).id : wbbTeks_(t.v[b - 1][iId]);
    if (id) ops.push({ tabel: j, aksi: 'hapus', id: id });
  });
  var q = in2AntreanUntuk_(j);
  if (ops.length) {
    if (q) ops.forEach(function(op) { in2Antre_(op, q); });
    else {
      var galat = in2KirimOp_(ops).filter(function(h) { return !h.ok; }).map(function(h) { return h.galat || 'gagal'; });
      if (galat.length) throw new Error(galat.join(' · '));
    }
  }
  baris.sort(function(a, b) { return b - a; }).forEach(function(b) { t.v.splice(b - 1, 1); });
  if (j === 'pengguna' && ops.length && !q) in2StafSegera_();
}

// ---------- kirim ----------
// utuh = true: induk2_tulis_utuh (satu operasi gagal -> tidak ada yang tersimpan; galat dilempar)
function in2KirimOp_(ops, utuh) {
  var r = bljRpc_(utuh ? 'induk2_tulis_utuh' : 'induk2_tulis', { p_oleh: IN2_MEMO_.oleh || 'Apps Script', p_item: ops });
  if (!r || r.kode !== 200 || !Array.isArray(r.data)) {
    var pesan = r && r.data && (r.data.message || r.data.hint) ? String(r.data.message || r.data.hint) : 'HTTP ' + (r && r.kode);
    try { pmlCatatGalat_('server', 'in2KirimOp_', 'induk2_tulis gagal: ' + pesan, JSON.stringify(ops).slice(0, 500), '', ''); } catch (eL) {}
    throw new Error('Data tidak tersimpan (Supabase: ' + pesan + '). Coba lagi.');
  }
  try { CacheService.getScriptCache().put(IN2.CACHE_KOTOR, '1', 21600); } catch (eC) {}
  ops.forEach(function(o) { salUbah_(o.tabel, o); });
  return r.data;
}
// Rancangan 02c: akun staf berubah -> salinan login (m_staf + staf_kred, induk_set 'staf') dikirim SEKARANG,
// agar akun/kode baru langsung bisa dipakai di staf_masuk. Galat tidak menggagalkan simpanan (pemicu mengulang).
function in2StafSegera_() {
  try {
    if (typeof perfHapusCache_ === 'function') perfHapusCache_();
    if (typeof iksStaf_ === 'function' && bljKunci_()) iksKirimInduk_(PropertiesService.getScriptProperties(), 'staf', iksStaf_(), false);
  } catch (e) { try { pmlCatatGalat_('server', 'in2StafSegera_', String(e && e.message || e), e && e.stack, '', ''); } catch (eL) {} }
}
function in2BuangCacheIzin_(js) {
  try {
    if (!js.some(function(j) { return j === 'peran' || j === 'izin' || j === 'tugas' || j === 'pengguna'; })) return;
    if (typeof izHapusCache_ === 'function') izHapusCache_();
    if (typeof TG_MEMO_ !== 'undefined') TG_MEMO_ = null;
    CacheService.getScriptCache().remove('tg_peta');
  } catch (e) {}
}
function in2Tunda_() { if (!IN2_MEMO_.tunda) IN2_MEMO_.tunda = []; }
// Buang tabel maya; tabel keuangan yang memuat tulisan belum terkirim (antrean keuangan aktif) dipertahankan.
function in2BuangInduk_() {
  var simpan = null;
  if (IN2_MEMO_.tundaKeu && IN2_MEMO_.data) { simpan = {}; in2AtomSemua_().forEach(function(k) { if (IN2_MEMO_.data[k]) simpan[k] = IN2_MEMO_.data[k]; }); }
  IN2_MEMO_.data = simpan;
}
function in2Antre_(op, q) {
  q = q || IN2_MEMO_.tunda;
  var akhir = null;
  for (var i = q.length - 1; i >= 0; i--) if (q[i].tabel === op.tabel && q[i].id === op.id) { akhir = q[i]; break; }
  if (akhir && akhir.aksi === 'simpan' && op.aksi === 'simpan') { Object.keys(op.isi).forEach(function(k) { akhir.isi[k] = op.isi[k]; }); return; }
  q.push(op);
}
// Kirim antrean. lunak=true: penolakan dicatat ke Log Galat, tidak dilempar. utuh=true: satu kiriman, semua atau tidak sama sekali.
function in2Kirim2_(lunak, utuh) {
  var q = IN2_MEMO_.tunda;
  IN2_MEMO_.tunda = null;
  if (!q || !q.length) return 0;
  var galat = [], staf = q.some(function(op) { return op.tabel === 'pengguna'; });
  var ukuran = utuh ? q.length : 200;
  for (var i = 0; i < q.length; i += ukuran) {
    var bagian = q.slice(i, i + ukuran), hasil;
    try { hasil = in2KirimOp_(bagian, utuh); } catch (e) { in2BuangInduk_(); throw e; }
    hasil.forEach(function(h, k) { if (!h.ok) galat.push(bagian[k].tabel + ' ' + (h.id || bagian[k].id) + ': ' + (h.galat || 'gagal')); });
  }
  if (staf) { in2BuangInduk_(); in2StafSegera_(); }
  if (galat.length) {
    in2BuangInduk_();
    if (lunak) {
      try { pmlCatatGalat_('pemicu', 'in2Kirim2_', galat.length + ' perubahan rombel/tutor/mapel ditolak Supabase', galat.slice(0, 10).join('\n'), '', ''); } catch (eL) {}
      return q.length - galat.length;
    }
    throw new Error(galat.length + ' perubahan ditolak: ' + galat.slice(0, 5).join(' · ') + (galat.length > 5 ? ' …' : ''));
  }
  return q.length;
}
function in2Batal_() { if (IN2_MEMO_.tunda) { IN2_MEMO_.tunda = null; in2BuangInduk_(); } }
// absLupakan_: kirim antrean yang tertinggal lalu buang tabel maya (mode antrean tetap).
// Rancangan 03a: selama antrean keuangan aktif, tabel maya keuangan memuat tulisan yang belum terkirim -> tidak dibuang.
function in2Lupakan_(nama) {
  var j = nama ? in2Jenis_(nama) : '';
  if (nama && !j) return;
  var keu = !!IN2_MEMO_.tundaKeu;
  if (keu && j && in2Atom_(j)) return;
  var antre = !!IN2_MEMO_.tunda;
  try { in2Kirim2_(); } finally {
    in2BuangInduk_();
    if (antre) IN2_MEMO_.tunda = [];
  }
}

// ---------- Rancangan 03a: penulisan keuangan atomik ----------
function in2KeuUtama_() { return in2AtomSemua_().some(function(j) { return in2Utama_(j); }); }
function in2KeuBuang_() {
  IN2_MEMO_.tundaKeu = null;
  if (IN2_MEMO_.data) in2AtomSemua_().forEach(function(j) { delete IN2_MEMO_.data[j]; });
}
// Kirim antrean keuangan sekaligus (induk2_tulis_utuh). Gagal -> tidak ada yang tersimpan, tabel maya keuangan dibuang, galat dilempar.
function in2KeuKirim_() {
  var q = IN2_MEMO_.tundaKeu;
  IN2_MEMO_.tundaKeu = null;
  if (!q || !q.length) return 0;
  try { in2KirimOp_(q, true); } catch (e) { in2KeuBuang_(); throw e; }
  return q.length;
}
// Kirim antrean keuangan SEKARANG (mis. sebelum kunci dilepas / sebelum status di tab Sheet lain ditandai selesai); antrean tetap aktif.
function in2KeuSimpanSekarang_() {
  if (!IN2_MEMO_.tundaKeu) return 0;
  var n = in2KeuKirim_();
  IN2_MEMO_.tundaKeu = [];
  return n;
}
// Jalankan kerja() dengan semua tulisan keuangannya dikumpulkan lalu dikirim sekaligus di akhir.
// sendiri=true (butir antrean K3): antrean luar yang sedang berjalan dikirim dulu, lalu butir ini berdiri sendiri.
// Sudah berada di dalam in2KeuAtomik_ lain (tanpa sendiri) -> ikut antrean luar.
function in2KeuAtomik_(kerja, sendiri) {
  if (!in2KeuUtama_()) return kerja();
  var luar = !!IN2_MEMO_.tundaKeu;
  if (luar && !sendiri) return kerja();
  if (luar) in2KeuKirim_();
  IN2_MEMO_.tundaKeu = [];
  var hasil;
  try {
    hasil = kerja();
    in2KeuKirim_();
  } catch (e) {
    in2KeuBuang_();
    if (luar) IN2_MEMO_.tundaKeu = [];
    throw e;
  }
  if (luar) IN2_MEMO_.tundaKeu = [];
  return hasil;
}

// ---------- Rancangan 03b: kunci (LockService) & nomor urut ----------
// Di dalam kunci: tulisan keuangan yang masih antre dikirim, lalu tabel maya keuangan dibuang agar pemeriksaan ulang
// di dalam kunci membaca Supabase (bukan salinan yang dimuat sebelum kunci didapat).
function in2KeuSegarkan_() {
  if (!in2KeuUtama_()) return;
  if (IN2_MEMO_.tundaKeu && IN2_MEMO_.tundaKeu.length) in2KeuSimpanSekarang_();
  if (IN2_MEMO_.data) in2AtomSemua_().forEach(function(j) { delete IN2_MEMO_.data[j]; });
  IN2_MEMO_.nomor = null;
}
// Pekerjaan keuangan di dalam kunci: baca segar, lalu semua tulisannya tersimpan sekaligus SEBELUM kunci dilepas.
// Gagal -> tidak ada yang tersimpan, galat dilempar.
function in2KeuDalamKunci_(kerja) {
  if (IN2_KUNCI_.some(Boolean) || !in2KeuUtama_()) return kerja();   // sudah di dalam bagian berkunci
  IN2_KUNCI_.push({ dalam: true });
  try {
    in2KeuSegarkan_();
    var hasil = in2KeuAtomik_(kerja);
    in2KeuSimpanSekarang_();   // sedang di dalam antrean luar (doPost): kirim sekarang, antrean luar tetap aktif
    return hasil;
  } finally { IN2_KUNCI_.pop(); }
}
// Bagian berkunci yang tersusun try/catch/finally (tanpa membungkus isinya):
//   kunci.waitLock(..); try { in2KunciMulai_(); ... } catch (e) { in2KunciGagal_(); throw e; } finally { try { in2KunciSelesai_(); } finally { kunci.releaseLock(); } }
// Mulai = baca segar (+ antrean sendiri bila tidak di dalam antrean doPost); Selesai = simpan sekaligus sebelum kunci dilepas;
// Gagal = tulisan bagian itu dibuang (tidak ada yang tersimpan).
// Bagian berkunci di dalam bagian berkunci lain (kunci yang sama sudah dipegang): ikut bagian luar.
var IN2_KUNCI_ = [];
function in2KunciMulai_() {
  if (IN2_KUNCI_.some(Boolean) || !in2KeuUtama_()) { IN2_KUNCI_.push(null); return; }
  var k = { sendiri: !IN2_MEMO_.tundaKeu, gagal: false };
  IN2_KUNCI_.push(k);
  in2KeuSegarkan_();
  if (k.sendiri) IN2_MEMO_.tundaKeu = [];
}
function in2KunciGagal_() { var k = IN2_KUNCI_[IN2_KUNCI_.length - 1]; if (k) k.gagal = true; }
function in2KunciSelesai_() {
  var k = IN2_KUNCI_.pop();
  if (!k || k.dalam) return;
  if (k.gagal) {
    in2KeuBuang_();   // antrean bagian ini (sudah kosong saat Mulai) + tabel maya keuangan yang memuat tulisannya dibuang
    if (!k.sendiri) IN2_MEMO_.tundaKeu = [];
    return;
  }
  if (k.sendiri) in2KeuKirim_(); else in2KeuSimpanSekarang_();
}
// Nomor terakhir per awalan ('KW-M/2026', 'SH/2026') dari Supabase (keu_nomor; tidak ikut terarsip). 0 = belum ada / jenis belum utama.
function in2NomorTerakhir_(awalan, jenis) {
  if (!in2Utama_(jenis)) return 0;
  if (!IN2_MEMO_.nomor) in2Baca_(IN2.TABEL[jenis].tab);
  return Number((IN2_MEMO_.nomor || {})[awalan]) || 0;
}

// ---------- salinan Supabase -> Sheet (sakelar hidup) ----------
// Rancangan 03a: sidik PER JENIS ({jenis: sidik}) -> hanya tab yang berubah yang ditulis ulang.
function in2SidikPeta_(d, js) { var o = {}; js.forEach(function(j) { o[j] = aisSidik_(JSON.stringify(d[j] || [])); }); return o; }
function in2SidikSheet_(js) {
  var tb = {};
  js.forEach(function(j) { tb[j] = in2DariSheet_(j, true); });
  return in2SidikPeta_(in2Data_(tb, js), js);
}
function in2PetaProp_(sp, kunci) {
  var o = null;
  try { o = JSON.parse(sp.getProperty(kunci) || 'null'); } catch (e) {}
  return o && typeof o === 'object' && !Array.isArray(o) ? o : {};   // bentuk lama (teks "jenis,...|sidik") -> salin ulang tanpa laporan
}
// Nilai (bentuk in2Normal_) -> isi sel salinan Sheet
function in2Sel_(j, k, v) {
  var s = IN2.TABEL[j];
  if ((s.bool || {})[k]) return (s.boolTeks || {})[k] ? s.boolTeks[k][v ? 0 : 1] : v === true;
  if ((s.jenis || {})[k] === 'angka' || (s.jenis || {})[k] === 'desimal') return v === '' ? '' : Number(v);
  return v;
}
function in2TulisSheet_(j, rows) {
  var ss = simSs_(), nama = simNamaTab_(IN2.TABEL[j].tab), sh = ss.getSheetByName(nama) || ss.insertSheet(nama), hdr = in2Hdr_(j);
  var lebar = Math.max(hdr.length, sh.getLastColumn()), n = sh.getLastRow();
  if (n > 1) sh.getRange(2, 1, n - 1, lebar).clearContent();
  if (sh.getLastColumn() > hdr.length) sh.getRange(1, hdr.length + 1, 1, sh.getLastColumn() - hdr.length).clearContent();
  sh.getRange(1, 1, 1, hdr.length).setValues([hdr]).setFontWeight('bold');
  if (rows.length) {
    IN2.TABEL[j].kol.forEach(function(k, i) {
      var jn = (IN2.TABEL[j].jenis || {})[k[1]];
      if (!(IN2.TABEL[j].bool || {})[k[1]] && jn !== 'angka' && jn !== 'desimal') sh.getRange(2, i + 1, rows.length, 1).setNumberFormat('@');
    });
    sh.getRange(2, 1, rows.length, hdr.length).setValues(rows);
  }
  try { sh.setFrozenRows(1); } catch (e) {}
}
function in2Salin_(paksa) {
  var js = in2Daftar_(true);
  if (!js.length) return null;
  var r = bljRpcBaca_('induk2_semua', { p_jenis: js });
  if (!r || r.kode !== 200 || !r.data || !js.every(function(j) { return Array.isArray(r.data[j]); })) return 'gagal';
  // v1.166.0: hasil yang sama dipakai untuk memo baca (pemicu tidak memanggil induk2_semua lagi)
  if (IN2_MEMO_.semua && !IN2_MEMO_.data) { try { in2IsiMemo_(r.data, js); } catch (eM) { IN2_MEMO_.data = null; } }
  var sp = PropertiesService.getScriptProperties(), sb = in2Normal_(r.data, js), sdSb = in2SidikPeta_(sb, js);
  var lamaSb = in2PetaProp_(sp, IN2.PROP_SALIN_SB), lamaSheet = in2PetaProp_(sp, IN2.PROP_SALIN_SHEET), cek = Number(sp.getProperty(IN2.PROP_SALIN_CEK) || 0), kini = Date.now();
  var kotor = null;
  try { kotor = CacheService.getScriptCache().get(IN2.CACHE_KOTOR); } catch (eC) {}
  var samaSb = js.every(function(j) { return lamaSb[j] === sdSb[j]; });
  if (!paksa && samaSb && !kotor && kini - cek < IN2.MENIT_CEK_SHEET * 60000) return 'sama';
  var tb = {};
  js.forEach(function(j) { tb[j] = in2DariSheet_(j, true); });
  var asli = in2Data_(tb, js), sdSheet = in2SidikPeta_(asli, js);
  sp.setProperty(IN2.PROP_SALIN_CEK, String(kini));
  var ubah = js.filter(function(j) { return paksa || lamaSb[j] !== sdSb[j] || lamaSheet[j] !== sdSheet[j]; });
  if (!ubah.length) { try { CacheService.getScriptCache().remove(IN2.CACHE_KOTOR); } catch (eR) {} return 'sama'; }
  // ubahan langsung: Sheet berbeda dari salinan terakhir yang ditulis (jenis yang baru menjadi utama tidak dilaporkan)
  var jsEdit = ubah.filter(function(j) { return lamaSheet[j] && lamaSheet[j] !== sdSheet[j]; }), edit = 0;
  if (jsEdit.length) {
    var beda = in2Banding_(asli, sb, jsEdit);
    edit = beda.selisih;
    if (edit) {
      try {
        pmlCatatGalat_('pemicu', 'in2Salin_', edit + ' perubahan langsung di tab ' + jsEdit.map(function(j) { return IN2.TABEL[j].tab; }).join('/') + ' ditimpa dari Supabase. Ubah lewat aplikasi.',
          beda.contoh.slice(0, 10).map(function(c) { return c.jenis + ' ' + c.id + ' ' + c.nama + ': ' + c.beda.join('; '); }).join('\n'), '', '');
      } catch (eL) {}
    }
  }
  ubah.forEach(function(j) { in2TulisSheet_(j, sb[j].map(function(x) { return IN2.TABEL[j].kol.map(function(k) { return in2Sel_(j, k[1], x[k[1]]); }); })); });
  try { SpreadsheetApp.flush(); } catch (eF) {}
  // Rancangan 02d: izin/peran/tugas tambahan di-cache 10 menit -> isi Supabase berubah (atau Sheet diubah langsung) = buang cache
  in2BuangCacheIzin_(ubah);
  var baru = in2SidikSheet_(ubah), petaSheet = {};
  js.forEach(function(j) { petaSheet[j] = baru[j] !== undefined ? baru[j] : sdSheet[j]; });
  sp.setProperty(IN2.PROP_SALIN_SB, JSON.stringify(sdSb));
  sp.setProperty(IN2.PROP_SALIN_SHEET, JSON.stringify(petaSheet));
  try { CacheService.getScriptCache().remove(IN2.CACHE_KOTOR); } catch (eR2) {}
  var n = {};
  ubah.forEach(function(j) { n[j] = sb[j].length; });
  return { jumlah: n, editLangsung: edit };
}

// Editor: sakelar mati -> kirim paksa + uji kesamaan; sakelar hidup -> salin paksa.
function in2Uji() {
  try { CacheService.getScriptCache().remove(IN2.CACHE_MODE); } catch (e) {}
  IN2_MEMO_.mode = null;
  var h = { utama: in2Daftar_(true), bayangan: in2Daftar_(false) };
  if (h.utama.length) h.salin = in2Salin_(true);
  if (h.bayangan.length) {
    h.kirim = in2Kirim_(true);
    var p = in2Paritas_();
    h.paritas = p && { jenis: p.jenis, jumlahSheet: p.jumlahSheet, jumlahSb: p.jumlahSb, cocok: p.cocok, selisih: p.selisih, contoh: p.contoh.slice(0, 5) };
  }
  Logger.log(JSON.stringify(h));
  return h;
}
