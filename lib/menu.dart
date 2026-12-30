import 'package:flutter/material.dart';

import 'absensi/bukti_harian.dart';
import 'absensi/absen_ks.dart';
import 'absensi/absen_tutor.dart';
import 'absensi/absen_harian.dart';
import 'absensi/atur.dart';
import 'absensi/laporan.dart';
import 'honor/honor.dart';
import 'induk/impor_dapodik.dart';
import 'induk/induk.dart';
import 'induk/pantauan_unit.dart';
import 'induk/unit_belajar.dart';
import 'jadwal/agenda_lembaga.dart';
import 'surat/agenda_surat.dart';
import 'jadwal/jadwal.dart';
import 'referral/referral.dart';
import 'referral/penawaran_mitra.dart';
import 'referral/referral_admin.dart';
import 'ujian/masa_ujian.dart';
import 'ujian/kelayakan.dart';
import 'ujian/pengawas.dart';
import 'keuangan/biaya_standar.dart';
import 'keuangan/simulasi_biaya.dart';
import 'keuangan/keuangan.dart';
import 'keuangan/kwitansi.dart';
import 'keuangan/va_custom.dart';
import 'nilai/kesiapan_semester.dart';
import 'nilai/laporan_kelulusan.dart';
import 'nilai/nilai.dart';
import 'nilai/nilai_unit.dart';
import 'nilai/rencana_remedial.dart';
import 'kalender.dart';
import 'lokasi/peta_sebaran.dart';
import 'ruang.dart';
import 'screens/admin_lain.dart';
import 'screens/belum_dinilai.dart';
import 'screens/broadcast.dart';
import 'screens/dokumen_rpp.dart';
import 'screens/kerangka.dart';
import 'screens/ganda.dart';
import 'screens/kelola_mapel.dart';
import 'screens/kinerja.dart';
import 'screens/oto_nilai.dart';
import 'screens/log.dart';
import 'screens/mapel.dart';
import 'screens/pendaftaran.dart';
import 'screens/pengguna.dart';
import 'screens/progres.dart';
import 'screens/reset.dart';
import 'screens/siswa_rombel.dart';
import 'screens/susulan.dart';
import 'screens/tahun_ajaran.dart';
import 'screens/ujian.dart';
import 'screens/web_menu.dart';
import 'arsip/arsip.dart';
import 'pengguna/lihat_sebagai.dart';
import 'pengguna/notif_aturan.dart';
import 'pengguna/peran_izin.dart';
import 'pemeliharaan/sistem.dart';
import 'api.dart';
import 'induk/laporan_dapodik.dart';
import 'induk/mapel_dapodik.dart';
import 'induk/lengkapi_pemutakhiran.dart';
import 'nilai/diskusi_templat.dart';
import 'screens/penyelesaian_admin.dart';
import 'session.dart';
import 'buku_sumber.dart';
import 'siswa/aktivasi_qr.dart';
import 'siswa/kartu_qr_massal.dart';
import 'siswa/surat_diterima.dart';
import 'pengguna/kewajiban_tutor.dart';
import 'pengguna/kontrak_tutor.dart';
import 'pengguna/pengunduran.dart';

/// Satu menu aplikasi. Bila [native] null, menu dibuka lewat versi web staf
/// (sudah mobile-friendly) di dalam aplikasi, langsung ke tab [tabWeb].
class MenuApp {
  const MenuApp({required this.id, required this.judul, required this.ikon, required this.peran, this.native, this.tabWeb, this.utama = false});

  final String id;
  final String judul;
  final IconData ikon;
  final Set<String> peran;
  final Widget Function()? native;
  final String? tabWeb;
  final bool utama;

  bool get isNative => native != null;

  Widget halamanSaja() => native != null ? native!() : WebMenu(judul: judul, tab: tabWeb);

  /// Satu fungsi satu tempat: menu utama membawa pintasan ke submenunya (lihat [indukMenu]).
  Widget halaman() {
    final sub = subMenu(Sesi.instance, id);
    return sub.isEmpty ? halamanSaja() : MenuDenganSub(utama: halamanSaja(), sub: sub);
  }
}

/// Menu yang fungsinya sama dengan menu lain dijadikan submenu: tidak tampil di daftar menu bila menu utamanya
/// bisa dibuka pengguna itu, dan dibuka dari baris "Terkait" di bawah layar menu utama.
const Map<String, String> indukMenu = {
  'usulanJadwal': 'jadwal', 'aturJadwal': 'jadwal',
  'nilaiUnit': 'nilaiRapor', 'templatDiskusi': 'nilaiRapor',
  'rencanaRemedial': 'masaUjian', 'susulan': 'masaUjian',
  'imporDapodik': 'dataInduk', 'laporanDapodik': 'dataInduk', 'mapelDapodik': 'nilaiRapor', 'lengkapiPemutakhiran': 'dataInduk',
  'kwitansi': 'keuangan', 'vaCustom': 'keuangan',
  'daftarSetuju': 'daftar',
  'referral': 'referralAdmin', 'promosi': 'referralAdmin',
};

/// Layar anak yang bergantung pada Scaffold beranda; dibungkus saat dibuka dari "Terkait".
const _tanpaScaffold = {'usulanJadwal', 'aturJadwal', 'imporDapodik', 'kwitansi', 'referral', 'promosi'};

List<MenuApp> subMenu(Sesi s, String idInduk) =>
    menuSemuaPeran(s).where((m) => indukMenu[m.id] == idInduk).toList();

class MenuDenganSub extends StatelessWidget {
  const MenuDenganSub({super.key, required this.utama, required this.sub});
  final Widget utama;
  final List<MenuApp> sub;

  @override
  Widget build(BuildContext context) {
    final w = Theme.of(context).colorScheme;
    return Column(children: [
      Expanded(child: utama),
      Material(
        color: w.surfaceContainerHigh,
        child: SafeArea(
          top: false,
          child: SizedBox(
            height: 52,
            child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8), children: [
              Padding(padding: const EdgeInsets.only(right: 6, top: 8), child: Text('Terkait:', style: TextStyle(fontSize: 12, color: w.onSurfaceVariant))),
              for (final m in sub)
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: ActionChip(
                    avatar: Icon(m.ikon, size: 16),
                    label: Text(m.judul, style: const TextStyle(fontSize: 12)),
                    onPressed: () => Navigator.of(context).push(MaterialPageRoute(
                        builder: (_) => _tanpaScaffold.contains(m.id)
                            ? Scaffold(appBar: AppBar(title: Text(m.judul)), body: m.halamanSaja())
                            : m.halamanSaja())),
                  ),
                ),
            ]),
          ),
        ),
      ),
    ]);
  }
}

const _admin = {'Admin'};
const _pimpinan = {'Admin', 'Kepala Sekolah', 'Koordinator Kurikulum'};
const _semua = {'Admin', 'Tutor', 'Kepala Sekolah', 'Koordinator Kurikulum'};
const _pengampu = {'Admin', 'Tutor'};
const _lihatSemua = {'Kepala Sekolah', 'Koordinator Kurikulum', 'Superadmin', 'Dinas Pendidikan'};
const _absWb = {'Admin', 'Tutor', 'Kepala Sekolah'};
const _lapHadir = {'Admin', 'Superadmin', 'Kepala Sekolah', 'Koordinator Kurikulum', 'Tutor', 'Front Office'};

final List<MenuApp> semuaMenu = [
  MenuApp(id: 'pengguna', judul: 'Kelola Pengguna', ikon: Icons.groups_outlined, peran: _admin, native: () => const PenggunaScreen(), utama: true),
  MenuApp(id: 'lihatSebagai', judul: 'Lihat Sebagai', ikon: Icons.visibility_outlined, peran: _admin, native: () => const LihatSebagaiScreen()),
  MenuApp(id: 'mapelSaya', judul: 'Mata Pelajaran', ikon: Icons.menu_book_outlined, peran: {..._semua, 'Superadmin', 'Dinas Pendidikan'}, native: () => const MapelScreen(), utama: true),
  MenuApp(id: 'absensi', judul: 'Absensi Warga Belajar', ikon: Icons.how_to_reg_outlined, peran: _absWb, native: () => const AbsensiMenuScreen(), utama: true),
  // v1.97.0: bukti kehadiran (selfie, GPS, perangkat) absensi sesi online & pakta integritas ujian
  MenuApp(
      id: 'buktiHadir',
      judul: 'Bukti Kehadiran',
      ikon: Icons.fact_check_outlined,
      peran: {'Admin', 'Superadmin', 'Kepala Sekolah', 'Koordinator Kurikulum', 'Koordinator Unit', 'Tutor'},
      native: () => const BuktiHarianScreen()),
  MenuApp(id: 'absenTutor', judul: 'Absen Tutor', ikon: Icons.badge_outlined, peran: {'Admin', 'Kepala Sekolah', 'Front Office'}, native: () => const AbsenTutorScreen(), utama: true),
  MenuApp(id: 'absenSaya', judul: 'Absen Saya', ikon: Icons.camera_front_outlined, peran: {'Kepala Sekolah'}, native: () => const AbsenSayaScreen(), utama: true),
  MenuApp(id: 'persetujuanKs', judul: 'Persetujuan Kehadiran KS', ikon: Icons.fact_check_outlined, peran: {'Superadmin'}, native: () => const PersetujuanKsScreen(), utama: true),
  MenuApp(id: 'laporanHadir', judul: 'Laporan Kehadiran', ikon: Icons.summarize_outlined, peran: {..._lapHadir, 'Dinas Pendidikan'}, native: () => const LaporanHadirScreen(), utama: true),
  MenuApp(
      id: 'jadwal',
      judul: 'Jadwal',
      ikon: Icons.event_note_outlined,
      peran: {'Admin', 'Superadmin', 'Kepala Sekolah', 'Koordinator Kurikulum', 'Tutor', 'Front Office', 'Dinas Pendidikan'},
      native: () => const JadwalScreen(),
      utama: true),
  MenuApp(id: 'usulanJadwal', judul: 'Usulan Jadwal', ikon: Icons.edit_calendar_outlined, peran: {'Admin', 'Kepala Sekolah', 'Tutor'}, native: () => const UsulanJadwalScreen()),
  MenuApp(id: 'aturJadwal', judul: 'Pengaturan Jadwal', ikon: Icons.schedule_rounded, peran: {'Admin'}, native: () => const AturJadwalScreen()),
  MenuApp(
      id: 'kelulusan',
      judul: 'Laporan Kelulusan',
      ikon: Icons.workspace_premium_outlined,
      peran: {'Admin', 'Superadmin', 'Kepala Sekolah', 'Koordinator Kurikulum'},
      native: () => const LaporanKelulusanScreen()),
  MenuApp(id: 'nilaiRapor', judul: 'Nilai & Rapor', ikon: Icons.grading_rounded, peran: {'Admin', 'Kepala Sekolah', 'Tutor', 'Dinas Pendidikan'}, native: () => const NilaiRaporScreen()),
  // v1.186.0: hal yang belum tuntas sebelum semester berganti, tiap baris membuka layarnya
  MenuApp(id: 'kesiapanSemester', judul: 'Kesiapan Semester', ikon: Icons.event_available_rounded, peran: {'Admin', 'Kepala Sekolah'}, native: () => const KesiapanSemesterScreen()),
  // v1.140.0: nilai manual Koordinator Unit (siswa unitnya) + konfirmasi Tutor Pengampu
  MenuApp(
      id: 'nilaiUnit',
      judul: 'Nilai Unit',
      ikon: Icons.assignment_turned_in_outlined,
      peran: {'Admin', 'Superadmin', 'Kepala Sekolah', 'Koordinator Kurikulum', 'Tutor', 'Koordinator Unit'},
      native: () => const NilaiUnitScreen()),
  MenuApp(
      id: 'rencanaRemedial',
      judul: 'Rencana Remedial',
      ikon: Icons.assignment_late_outlined,
      peran: {'Admin', 'Superadmin', 'Kepala Sekolah', 'Koordinator Kurikulum', 'Tutor'},
      native: () => const RencanaRemedialScreen()),
  MenuApp(id: 'waliKelas', judul: 'Wali Kelas', ikon: Icons.supervisor_account_outlined, peran: {'Admin', 'Kepala Sekolah'}, native: () => const WaliKelasScreen()),
  // v1.63.0: menu Asesmen Tatap Muka & Ujian Kertas Tatap Muka disembunyikan; semua ujian lewat Masa Ujian Serentak
  // (data lamanya tetap dibaca rapor, kalender, dan nilai).
  MenuApp(
      id: 'masaUjian', judul: 'Masa Ujian Serentak', ikon: Icons.date_range_rounded, peran: {'Admin', 'Superadmin', 'Kepala Sekolah', 'Koordinator Kurikulum'}, native: () => const MasaUjianScreen()),
  MenuApp(
      id: 'pengawasUjian',
      judul: 'Pengawas Ujian',
      ikon: Icons.badge_outlined,
      peran: {'Admin', 'Superadmin', 'Kepala Sekolah', 'Koordinator Kurikulum', 'Tutor', 'Front Office', 'Bendahara', 'Koordinator Unit'},
      native: () => const PengawasScreen()),
  MenuApp(
      id: 'referral',
      judul: 'Referral Pendaftaran',
      ikon: Icons.campaign_outlined,
      peran: {'Admin', 'Superadmin', 'Tutor', 'Kepala Sekolah', 'Koordinator Kurikulum', 'Front Office', 'Bendahara', 'Koordinator Unit'},
      native: () => ReferralScreen(token: Sesi.instance.token ?? '')),
  MenuApp(
      id: 'penawaranMitra',
      judul: 'Penawaran Kerja Sama Mitra',
      ikon: Icons.handshake_outlined,
      peran: {'Admin', 'Superadmin', 'Kepala Sekolah', 'Bendahara'},
      native: () => const PenawaranMitraScreen()),
  MenuApp(
      id: 'referralAdmin',
      judul: 'Kelola Referral & Pendaftaran',
      ikon: Icons.how_to_reg_outlined,
      peran: {'Admin', 'Superadmin', 'Kepala Sekolah', 'Front Office', 'Bendahara'},
      native: () => const ReferralAdminScreen()),
  MenuApp(id: 'broadcast', judul: 'Broadcast Pemberitahuan', ikon: Icons.notifications_active_outlined, peran: _admin, native: () => const BroadcastScreen()),
  MenuApp(id: 'promosi', judul: 'Popup Promosi', ikon: Icons.campaign_rounded, peran: {'Admin'}, native: () => const PromosiAdminScreen()),
  MenuApp(
      id: 'kelayakanUjian',
      judul: 'Analisa Kelayakan Ujian',
      ikon: Icons.fact_check_outlined,
      peran: {'Admin', 'Kepala Sekolah', 'Koordinator Kurikulum', 'Bendahara', 'Tutor', 'Koordinator Unit'},
      native: () => const KelayakanScreen()),
  MenuApp(
      id: 'dispensasi',
      judul: 'Dispensasi Ujian',
      ikon: Icons.verified_user_outlined,
      peran: {'Admin', 'Superadmin', 'Kepala Sekolah', 'Koordinator Kurikulum'},
      native: () => const DispensasiScreen()),
  MenuApp(id: 'otoNilai', judul: 'Penilaian Otomatis', ikon: Icons.auto_fix_high_rounded, peran: {'Admin', 'Superadmin'}, native: () => const OtoNilaiScreen()),
  MenuApp(
      id: 'templatDiskusi',
      judul: 'Templat Nilai Diskusi',
      ikon: Icons.table_view_rounded,
      peran: {'Admin', 'Tutor', 'Kepala Sekolah', 'Koordinator Kurikulum'},
      native: () => const DiskusiTemplatScreen()),
  MenuApp(
      id: 'kinerja',
      judul: 'Kinerja Tutor',
      ikon: Icons.leaderboard_outlined,
      peran: {'Admin', 'Superadmin', 'Kepala Sekolah', 'Koordinator Kurikulum', 'Tutor'},
      native: () => const KinerjaTutorScreen()),
  MenuApp(id: 'aturNilai', judul: 'Aturan Nilai', ikon: Icons.rule_rounded, peran: {'Admin'}, native: () => const AturNilaiScreen()),
  MenuApp(id: 'honorSaya', judul: 'Saldo Honor', ikon: Icons.account_balance_wallet_outlined, peran: {'Tutor'}, native: () => const HonorSayaScreen(), utama: true),
  MenuApp(id: 'kewajiban', judul: 'Kewajiban Tutor', ikon: Icons.checklist_rounded, peran: {'Tutor', 'Admin', 'Superadmin', 'Kepala Sekolah'}, native: () => const KewajibanScreen()), // v1.204.0
  MenuApp(id: 'kontrakTutor', judul: 'Kontrak Tutor', ikon: Icons.handshake_outlined, peran: {'Admin', 'Superadmin', 'Kepala Sekolah'}, native: () => const KontrakTutorScreen()), // v1.203.0; tutor lewat Profil
  MenuApp(id: 'pengunduran', judul: 'Pengunduran Diri Tutor', ikon: Icons.assignment_return_outlined, peran: {'Admin', 'Superadmin', 'Kepala Sekolah'}, native: () => const PengunduranScreen()), // v1.202.0; tutor lewat Profil
  MenuApp(id: 'dataInduk', judul: 'Data Induk', ikon: Icons.storage_rounded, peran: {'Admin', 'Superadmin', 'Kepala Sekolah'}, native: () => const DataIndukScreen()),
  MenuApp(id: 'keuangan', judul: 'Keuangan', ikon: Icons.account_balance_outlined, peran: {'Admin', 'Bendahara', 'Superadmin', 'Kepala Sekolah'}, native: () => const KeuanganScreen(), utama: true),
  MenuApp(id: 'biayaStandar', judul: 'Biaya Standar', ikon: Icons.price_change_outlined, peran: {'Admin', 'Bendahara', 'Superadmin', 'Kepala Sekolah'}, native: () => const BiayaStandarScreen()),
  MenuApp(
      id: 'simulasiBiaya',
      judul: 'Simulasi Biaya Pendidikan',
      ikon: Icons.calculate_outlined,
      peran: {'Admin', 'Bendahara', 'Superadmin', 'Kepala Sekolah'},
      native: () => const SimulasiBiayaScreen()),
  MenuApp(
      id: 'kwitansiSaya',
      judul: 'Kwitansi Saya',
      ikon: Icons.receipt_long_outlined,
      peran: {'Admin', 'Superadmin', 'Kepala Sekolah', 'Koordinator Kurikulum', 'Tutor', 'Front Office', 'Bendahara', 'Koordinator Unit'},
      native: () => const KwitansiSayaScreen()),
  MenuApp(id: 'kwitansi', judul: 'Kwitansi', ikon: Icons.receipt_outlined, peran: {'Admin', 'Bendahara', 'Kepala Sekolah', 'Front Office'}, native: () => const KwitansiScreen()),
  MenuApp(id: 'vaCustom', judul: 'Custom Transaction', ikon: Icons.request_quote_outlined, peran: {'Admin', 'Kepala Sekolah', 'Front Office', 'Bendahara'}, native: () => const VaCustomScreen()),
  MenuApp(id: 'rekapHonor', judul: 'Rekap Honor', ikon: Icons.payments_outlined, peran: {'Admin', 'Superadmin', 'Kepala Sekolah', 'Bendahara'}, native: () => const RekapHonorScreen(), utama: true),
  MenuApp(id: 'aturHonor', judul: 'Aturan Honor', ikon: Icons.tune_rounded, peran: {'Admin'}, native: () => const AturanHonorScreen()),
  MenuApp(id: 'kodeDarurat', judul: 'Kode Darurat FO', ikon: Icons.password_rounded, peran: {'Kepala Sekolah'}, native: () => const KodeDaruratScreen()),
  MenuApp(id: 'aturAbsensi', judul: 'Pengaturan Absensi', ikon: Icons.share_location_outlined, peran: {'Admin'}, native: () => const AturAbsensiScreen()),
  MenuApp(id: 'rpp', judul: 'Dokumen RPP', ikon: Icons.description_outlined, peran: _lihatSemua, native: () => const DokumenRppScreen()),
  MenuApp(id: 'rppSemua', judul: 'Dokumen RPP', ikon: Icons.description_outlined, peran: _pengampu, native: () => const DokumenRppScreen()),
  MenuApp(id: 'progres', judul: 'Progres Kelas', ikon: Icons.insights_outlined, peran: {..._pimpinan, 'Dinas Pendidikan'}, native: () => const ProgresScreen(), utama: true),
  MenuApp(id: 'nilai', judul: 'Belum Dinilai', ikon: Icons.rate_review_outlined, peran: {..._semua, 'Dinas Pendidikan'}, native: () => const BelumDinilaiScreen(), utama: true),
  MenuApp(id: 'kotakUjian', judul: 'Kotak Ujian', ikon: Icons.assignment_turned_in_outlined, peran: _semua, native: () => const KotakUjianScreen()),
  // v1.153.0: peta sebaran peserta didik realtime
  MenuApp(id: 'petaSebaran', judul: 'Peta Sebaran Peserta Didik', ikon: Icons.map_rounded, peran: kPeranPetaSebaran, native: () => const PetaSebaranScreen(), utama: true),
  MenuApp(
      id: 'pantauanUnit',
      judul: 'Pantauan Unit',
      ikon: Icons.share_location_outlined,
      peran: {'Koordinator Unit', 'Admin', 'Superadmin', 'Kepala Sekolah', 'Koordinator Kurikulum'},
      native: () => const PantauanUnitScreen(),
      utama: true),
  MenuApp(id: 'unitBelajar', judul: 'Unit Belajar', ikon: Icons.place_outlined, peran: {'Admin', 'Superadmin'}, native: () => const UnitBelajarScreen()),
  MenuApp(id: 'siswaRombel', judul: 'Siswa per Rombel', ikon: Icons.school_outlined, peran: {..._semua, 'Dinas Pendidikan'}, native: () => const SiswaRombelScreen()),
  MenuApp(id: 'kelolaMapel', judul: 'Kelola Mata Pelajaran', ikon: Icons.library_books_outlined, peran: _admin, native: () => const KelolaMapelScreen()),
  MenuApp(id: 'bukuSumber', judul: 'Buku Sumber', ikon: Icons.auto_stories_outlined, peran: _semua, native: () => const BukuSumberScreen()), // v1.191.0
  MenuApp(id: 'imporDapodik', judul: 'Impor Dapodik', ikon: Icons.cloud_upload_outlined, peran: _admin, native: () => const ImporDapodikScreen()),
  MenuApp(id: 'laporanDapodik', judul: 'Laporan Data Induk vs Dapodik', ikon: Icons.compare_arrows_rounded, peran: _admin, native: () => const LaporanDapodikScreen()),
  MenuApp(id: 'mapelDapodik', judul: 'Mapel vs Dapodik', ikon: Icons.rule_rounded, peran: _admin, native: () => const MapelDapodikScreen()), // v1.195.0
  MenuApp(id: 'lengkapiPemutakhiran', judul: 'Lengkapi dari Pemutakhiran', ikon: Icons.playlist_add_check_rounded, peran: _admin, native: () => const LengkapiPemutakhiranScreen()),
  MenuApp(
      id: 'suratDiterima',
      judul: 'Surat Keterangan Diterima',
      ikon: Icons.mark_email_read_outlined,
      peran: {'Admin', 'Superadmin', 'Kepala Sekolah', 'Front Office'},
      native: () => const SuratDiterimaScreen()),
  MenuApp(
      id: 'suratAktif',
      judul: 'Surat Keterangan Sekolah',
      ikon: Icons.badge_outlined,
      peran: {'Admin', 'Superadmin', 'Kepala Sekolah', 'Front Office'},
      native: () => const SuratDiterimaScreen(aktif: true)), // v1.159.0
  MenuApp(id: 'agendaSurat', judul: 'Agenda Surat', ikon: Icons.format_list_numbered_rounded, peran: {'Admin', 'Superadmin', 'Kepala Sekolah'}, native: () => const AgendaSuratScreen()), // v1.169.0
  MenuApp(id: 'aturSurat', judul: 'Cap & Tanda Tangan Surat', ikon: Icons.approval_rounded, peran: {'Admin', 'Superadmin', 'Kepala Sekolah'}, native: () => const AturSuratScreen()),
  MenuApp(id: 'kartuQr', judul: 'Kartu QR Siswa (ID Card)', ikon: Icons.qr_code_2_rounded, peran: {'Admin', 'Front Office'}, native: () => const KartuQrMassalScreen()),
  MenuApp(id: 'aktivasiQr', judul: 'Aktivasi QR Siswa', ikon: Icons.qr_code_scanner_rounded, peran: {'Admin', 'Kepala Sekolah', 'Front Office'}, native: () => const AktivasiQrScreen()),
  MenuApp(id: 'daftar', judul: 'Pendaftaran Siswa', ikon: Icons.how_to_reg_outlined, peran: _admin, native: () => const PendaftaranScreen()),
  MenuApp(
      id: 'daftarSetuju',
      judul: 'Persetujuan Pendaftaran Mandiri',
      ikon: Icons.fact_check_outlined,
      peran: {'Admin', 'Superadmin', 'Kepala Sekolah'},
      native: () => const PersetujuanDaftarScreen()), // v1.123.0
  MenuApp(id: 'ganda', judul: 'Sinkron & Data Ganda', ikon: Icons.sync_alt, peran: _admin, native: () => const GandaScreen()),
  MenuApp(id: 'susulan', judul: 'Buka Susulan Massal', ikon: Icons.lock_open_rounded, peran: _admin, native: () => const SusulanMassalScreen()),
  MenuApp(id: 'penyelesaianAdmin', judul: 'Penyelesaian oleh Admin', ikon: Icons.task_alt_rounded, peran: {'Admin', 'Superadmin'}, native: () => const PenyelesaianAdminScreen()),
  MenuApp(id: 'ta', judul: 'Tahun Ajaran', ikon: Icons.event_note_outlined, peran: _admin, native: () => const TahunAjaranScreen()),
  MenuApp(id: 'log', judul: 'Log Aktivitas', ikon: Icons.receipt_long_outlined, peran: _admin, native: () => const LogScreen()),
  MenuApp(id: 'reset', judul: 'Reset Data', ikon: Icons.cleaning_services_outlined, peran: _admin, native: () => const ResetScreen()),
  MenuApp(
      id: 'agendaLembaga',
      judul: 'Agenda Lembaga',
      ikon: Icons.campaign_outlined,
      peran: {'Admin', 'Kepala Sekolah', 'Superadmin', 'Koordinator Kurikulum'},
      native: () => const AgendaLembagaScreen()),
  MenuApp(id: 'kalender', judul: 'Kalender Akademik', ikon: Icons.calendar_month_outlined, peran: {..._pimpinan, 'Koordinator Unit', 'Dinas Pendidikan'}, native: () => const KalenderStafScreen()),
  MenuApp(id: 'ruangStaf', judul: 'Ruang Staf', ikon: Icons.forum_outlined, peran: _semua, native: () => const RuangStafScreen()),
  MenuApp(id: 'pengajuanTutor', judul: 'Pengajuan Tutor', ikon: Icons.assignment_ind_outlined, peran: _admin, native: () => const PengajuanTutorScreen()),
  MenuApp(id: 'ai', judul: 'Pengaturan AI', ikon: Icons.smart_toy_outlined, peran: _admin, native: () => const PengaturanAiScreen()),
  MenuApp(id: 'arsip', judul: 'Arsip Data', ikon: Icons.inventory_2_outlined, peran: {'Admin', 'Kepala Sekolah'}, native: () => const ArsipScreen()),
  MenuApp(id: 'peranIzin', judul: 'Peran & Izin', ikon: Icons.admin_panel_settings_outlined, peran: _admin, native: () => const PeranIzinScreen()),
  MenuApp(id: 'aturNotif', judul: 'Pengaturan Notifikasi', ikon: Icons.notifications_active_outlined, peran: _admin, native: () => const NotifAturanScreen()),
  MenuApp(id: 'pemeliharaan', judul: 'Pemeliharaan Sistem', ikon: Icons.health_and_safety_outlined, peran: _admin, native: () => const PemeliharaanScreen()),
  MenuApp(id: 'maintenance', judul: 'Mode Maintenance', ikon: Icons.construction_outlined, peran: _admin, native: () => const MaintenanceScreen()),
  MenuApp(id: 'cp', judul: 'CP · TP · ATP', ikon: Icons.account_tree_outlined, peran: _admin, native: () => const KerangkaScreen()),
];

// v1.41.0: menu juga mengikuti izin per fitur (menu Peran & Izin). Menu yang memakai fitur lain: lihat _aliasFitur.
const _aliasFitur = {'rppSemua': 'rpp'};
// v1.102.1: menu yang memakai izin fitur lain TANPA dianggap menu ganda (beda dengan _aliasFitur)
const _izinMenu = {'bukuSumber': 'mapelSaya', 'biayaStandar': 'keuangan', 'simulasiBiaya': 'keuangan'};
String _fiturIzin(String id) => _izinMenu[id] ?? _aliasFitur[id] ?? id;
bool izinkanMenu(Sesi s, String id) {
  if (id == 'peranIzin' && s.peranKustom.isNotEmpty) return false; // hanya Admin utama
  return teks(s.izin[_fiturIzin(id)]) != 'tidak';
}

/// v1.41.1 (Tahap 2): fitur di luar peran dasar muncul bila admin memberikannya (izin 'lihat' / 'ubah').
bool fiturTambahan(Sesi s, String id) => s.peranKustom.isNotEmpty || s.peran != 'Admin' ? const {'lihat', 'ubah'}.contains(teks(s.izin[_fiturIzin(id)])) : false;

List<MenuApp> menuUntuk(Sesi s) {
  final semua = menuSemuaPeran(s), ada = {for (final m in semua) m.id};
  return semua.where((m) => !ada.contains(indukMenu[m.id])).toList();
}

List<MenuApp> menuSemuaPeran(Sesi s) {
  final hasil = semuaMenu.where((m) => m.peran.contains(s.peran) ? izinkanMenu(s, m.id) : (m.id != 'peranIzin' && fiturTambahan(s, m.id))).toList();
  // v1.92.11: satu fitur cukup satu menu (mis. Tutor punya 'rppSemua' bawaan + izin tambahan 'rpp' -> "Dokumen RPP" ganda).
  // Menu bawaan peran diutamakan; menu dari izin tambahan dengan fitur sama dibuang.
  final bawaan = {
    for (final m in hasil)
      if (m.peran.contains(s.peran)) _aliasFitur[m.id] ?? m.id
  };
  final dipakai = <String>{};
  return hasil.where((m) {
    final f = _aliasFitur[m.id] ?? m.id;
    if (!m.peran.contains(s.peran) && bawaan.contains(f)) return false;
    return dipakai.add('$f|${m.peran.contains(s.peran)}');
  }).toList();
}

// ───────────────────────── pengelompokan & pencarian menu ─────────────────────────

/// Urutan grup menu di laci, beranda, dan pencarian.
const urutanGrup = ['Pembelajaran', 'Ujian', 'Nilai & Rapor', 'Kehadiran', 'Jadwal & Kalender', 'Warga Belajar', 'Keuangan', 'Pengguna', 'Komunikasi', 'Sistem'];

// v1.91.0: menu dikelompokkan sesuai fungsinya (urusan uang di Keuangan, urusan akun di Pengguna).
const _grupMenu = <String, String>{
  'mapelSaya': 'Pembelajaran',
  'nilai': 'Pembelajaran',
  'progres': 'Pembelajaran',
  'rpp': 'Pembelajaran',
  'rppSemua': 'Pembelajaran',
  'cp': 'Pembelajaran',
  'kelolaMapel': 'Pembelajaran',
  'bukuSumber': 'Pembelajaran',
  'susulan': 'Pembelajaran',
  'penyelesaianAdmin': 'Pembelajaran',
  'masaUjian': 'Ujian',
  'kotakUjian': 'Ujian',
  'pengawasUjian': 'Ujian',
  'kelayakanUjian': 'Ujian',
  'dispensasi': 'Ujian',
  'asesmen': 'Ujian',
  'ujianTerpusat': 'Ujian',
  'nilaiRapor': 'Nilai & Rapor',
  'kesiapanSemester': 'Nilai & Rapor',
  'nilaiUnit': 'Nilai & Rapor',
  'rencanaRemedial': 'Nilai & Rapor',
  'kelulusan': 'Nilai & Rapor',
  'waliKelas': 'Nilai & Rapor',
  'aturNilai': 'Nilai & Rapor',
  'otoNilai': 'Nilai & Rapor',
  'templatDiskusi': 'Nilai & Rapor',
  'absensi': 'Kehadiran',
  'buktiHadir': 'Kehadiran',
  'absenTutor': 'Kehadiran',
  'absenSaya': 'Kehadiran',
  'persetujuanKs': 'Kehadiran',
  'laporanHadir': 'Kehadiran',
  'aturAbsensi': 'Kehadiran',
  'kodeDarurat': 'Kehadiran',
  'jadwal': 'Jadwal & Kalender',
  'usulanJadwal': 'Jadwal & Kalender',
  'aturJadwal': 'Jadwal & Kalender',
  'kalender': 'Jadwal & Kalender',
  'agendaLembaga': 'Jadwal & Kalender',
  'dataInduk': 'Warga Belajar',
  'siswaRombel': 'Warga Belajar',
  'daftar': 'Warga Belajar',
  'daftarSetuju': 'Warga Belajar',
  'imporDapodik': 'Warga Belajar',
  'laporanDapodik': 'Warga Belajar',
  'mapelDapodik': 'Warga Belajar',
  'lengkapiPemutakhiran': 'Warga Belajar',
  'suratDiterima': 'Warga Belajar',
  'suratAktif': 'Warga Belajar',
  'agendaSurat': 'Warga Belajar',
  'kartuQr': 'Warga Belajar',
  'ganda': 'Warga Belajar',
  'unitBelajar': 'Warga Belajar',
  'pantauanUnit': 'Warga Belajar',
  'petaSebaran': 'Warga Belajar',
  'keuangan': 'Keuangan',
  'biayaStandar': 'Keuangan',
  'simulasiBiaya': 'Keuangan',
  'kwitansiSaya': 'Keuangan',
  'vaCustom': 'Keuangan',
  'kwitansi': 'Keuangan',
  'aktivasiQr': 'Keuangan',
  'referral': 'Keuangan',
  'referralAdmin': 'Keuangan',
  'penawaranMitra': 'Keuangan',
  'rekapHonor': 'Keuangan',
  'aturHonor': 'Keuangan',
  'honorSaya': 'Keuangan',
  'pengguna': 'Pengguna',
  'peranIzin': 'Pengguna',
  'lihatSebagai': 'Pengguna',
  'pengajuanTutor': 'Pengguna',
  'kewajiban': 'Kehadiran',
  'kontrakTutor': 'Pengguna',
  'pengunduran': 'Pengguna',
  'kinerja': 'Pengguna',
  'broadcast': 'Komunikasi',
  'promosi': 'Komunikasi',
  'ruangStaf': 'Komunikasi',
  'aturNotif': 'Komunikasi',
  'aturSurat': 'Sistem',
  'ta': 'Sistem',
  'ai': 'Sistem',
  'arsip': 'Sistem',
  'log': 'Sistem',
  'pemeliharaan': 'Sistem',
  'maintenance': 'Sistem',
  'reset': 'Sistem',
};

/// Kata kunci tambahan agar pencarian menemukan menu dengan istilah sehari-hari.
const _kataKunci = <String, String>{
  'bukuSumber': 'link tautan buku siswa acuan paket referensi rujukan sibi',
  'nilaiRapor': 'raport leger cetak cover biodata kenaikan kelulusan naik kelas lulus',
  'nilaiUnit': 'koordinator unit remedial tugas nyata tatap muka konfirmasi pengampu unggah xlsx nilai manual bukti',
  'rencanaRemedial': 'remedial tugas makalah non tulis ujian tertulis bentuk tanggal pengumpulan tatap muka beranda siswa kkm',
  'broadcast': 'notifikasi pengumuman siaran pesan massal info kabar',
  'templatDiskusi': 'unggah upload excel xlsx nilai diskusi tatap muka format templat template',
  'penyelesaianAdmin': 'selesaikan tuntas absensi materi diskusi tatap muka modul cetak kendala perangkat siswa pindahan',
  'susulan': 'remedial tertinggal terlewat buka kunci sesi absensi diskusi ujian perbaikan',
  'absensi': 'presensi hadir qr scan datang pulang izin sakit alpa',
  'buktiHadir': 'bukti kehadiran selfie foto lokasi gps perangkat pakta integritas dinas',
  'dataInduk': 'siswa warga belajar wb nisn nik',
  'imporDapodik': 'import excel xlsx dapodik biodata',
  'lengkapiPemutakhiran': 'pemutakhiran lengkapi isi kosong nik nisn biodata orang tua alamat spreadsheet',
  'mapelDapodik': 'dapodik mata pelajaran pembelajaran rombel nilai rapor sinkron pasangan cocok',
  'laporanDapodik': 'dapodik selisih beda cocok perbaiki laporan data induk belum terdaftar',
  'suratDiterima': 'surat keterangan diterima suket pendaftaran siswa baru cetak nomor',
  'suratAktif': 'surat keterangan sekolah aktif siswa suket rombel kelas cetak nomor kop ttd kepala',
  'kewajiban': 'mulai sesi pesan pembuka ttm tatap muka absen tutor koreksi penilaian honor',
  'kontrakTutor': 'kontrak kerja sk pengangkatan surat tugas honor semester tanda tangan',
  'pengunduran': 'resign mundur berhenti keluar tutor nonaktif surat',
  'agendaSurat': 'agenda penomoran nomor surat keluar yayasan lembaga sk undangan surat tugas edaran permohonan',
  'aturSurat': 'cap stempel tanda tangan ttd surat pengaturan transparan',
  'kartuQr': 'id card kartu siswa cetak',
  'aktivasiQr': 'aktivasi qr kunci id card bayar 20000 lapor fo',
  'keuangan': 'kas uang spp pembayaran',
  'kelulusan': 'kelulusan lulus lulusan sk penetapan berita acara rapat dewan guru upk biodata ijazah kelas akhir',
  'kwitansiSaya': 'kwitansi saya bukti pembayaran honor tutor',
  'simulasiBiaya': 'simulasi estimasi biaya pendidikan sampai lulus calon siswa rincian pendaftaran perkiraan',
  'biayaStandar': 'biaya standar pendaftaran uts uas upk tagihan otomatis potongan biaya pendidikan dispensasi tawar',
  'kwitansi': 'kwitansi bukti bayar cetak struk nota tanda terima stempel',
  'vaCustom': 'va virtual account tagihan custom bayar pendaftaran qr umum orang tua',
  'rekapHonor': 'gaji bayar tutor',
  'pengguna': 'akun tutor enroll staf',
  'lihatSebagai': 'login sebagai tutor siswa intip tampilan hanya baca',
  'ruangStaf': 'chat obrolan pesan',
  'jadwal': 'jam pelajaran roster',
  'nilai': 'diskusi tugas koreksi',
  'kesiapanSemester': 'tutup semester akhir ganti semester analisa belum tuntas nilai kosong cek periksa persiapan',
  'kotakUjian': 'ujian soal pts pas',
  'referral': 'cashback promotor daftar siswa baru ajak teman saldo tarik',
  'daftarSetuju': 'persetujuan pendaftaran mandiri siswa baru daftar sendiri aktifkan akun data ganda',
  'promosi': 'iklan banner popup pengumuman promo',
  'referralAdmin': 'verifikasi pendaftaran berkas pembayaran penarikan cashback qris',
  'penawaranMitra': 'mou kerja sama mitra lembaga pondok pesantren lpk p3mi pjtki penawaran surat skema pendapatan promotor',
  'pengawasUjian': 'pengawas ujian token pantau berita acara daftar hadir ruang awas',
  'pantauanUnit': 'pantau unit koordinator kehadiran tunggakan siswa flexi reguler',
  'petaSebaran': 'peta maps lokasi gps sebaran siswa peserta didik realtime posisi',
  'agendaLembaga': 'agenda kegiatan tka libur khusus acara lembaga sasaran pengesahan',
  'unitBelajar': 'unit titik lokasi tempat belajar koordinator flexi reguler setara layanan klasifikasi siswa',
  'kelayakanUjian': 'kelayakan layak ujian uts uas upk syarat ketuntasan absensi tagihan permohonan dispensasi',
  'masaUjian': 'uts uas tryout ujian serentak masa jadwal online peserta bank soal',
  'ujianTerpusat': 'uts uas ujian jadwal tatap muka kertas naskah cetak pts pas asesmen',
  'pemeliharaan': 'versi update apk rilis galat',
  'arsip': 'arsip backup cadangan semester lampau data offline hardcopy kode akses',
  'peranIzin': 'peran role izin permission hak akses',
  'otoNilai': 'ajaib otomatis selesaikan penilaian belum dinilai kkm',
  'kinerja': 'poin minus penilaian kinerja tutor terlambat',
};

String grupMenu(MenuApp m) => _grupMenu[m.id] ?? 'Lainnya';

/// Menu dikelompokkan sesuai [urutanGrup] (grup kosong dilewati).
List<MapEntry<String, List<MenuApp>>> kelompokkanMenu(List<MenuApp> menu) {
  final peta = <String, List<MenuApp>>{};
  for (final m in menu) {
    (peta[grupMenu(m)] ??= []).add(m);
  }
  final urut = [...urutanGrup, ...peta.keys.where((g) => !urutanGrup.contains(g))];
  return [
    for (final g in urut)
      if (peta[g] != null) MapEntry(g, peta[g]!)
  ];
}

/// Pencarian sederhana tanpa membedakan huruf besar/kecil; semua kata harus cocok.
List<MenuApp> cariMenu(List<MenuApp> menu, String q) {
  final kata = q.toLowerCase().split(RegExp(r'\s+')).where((k) => k.isNotEmpty).toList();
  if (kata.isEmpty) return menu;
  return menu.where((m) {
    final t = '${m.judul} ${grupMenu(m)} ${_kataKunci[m.id] ?? ''}'.toLowerCase();
    return kata.every(t.contains);
  }).toList();
}
