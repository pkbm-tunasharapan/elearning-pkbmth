import 'dart:async';

import 'package:app_links/app_links.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';

import 'absensi/antrean_absen_wb.dart';
import 'absensi/antrean_pindai.dart';
import 'api.dart';
import 'config.dart';
import 'lokasi/izin_lokasi.dart';
import 'notif.dart';
import 'pengguna/lihat_sebagai.dart';
import 'pengguna/data_diri.dart';
import 'pengguna/kontrak_tutor.dart';
import 'pengguna/pengunduran.dart';
import 'pemberitahuan.dart';
import 'pemeliharaan/sistem.dart';
import 'profil.dart';
import 'promosi.dart';
import 'referral/daftar_link.dart';
import 'referral/mitra.dart';
import 'referral/sesi_mitra.dart';
import 'ruang.dart';
import 'screens/mapel_detail.dart';
import 'siswa/mapel_siswa.dart';
import 'screens/home.dart';
import 'screens/login.dart';
import 'session.dart';
import 'siswa/beranda_siswa.dart';
import 'siswa/pin_siswa.dart';
import 'siswa/akun_otp.dart';
import 'siswa/sesi_siswa.dart';
import 'theme.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  pasangPelaporGalat();
  Api.instance.muatCache(); // v1.65.0: cache jawaban baca dari HP
  Sesi.instance.muat();
  SesiSiswa.instance.muat();
  SesiMitra.instance.muat(); // v1.104.0
  runApp(const AplikasiStaf());
}

class AplikasiStaf extends StatefulWidget {
  const AplikasiStaf({super.key});

  @override
  State<AplikasiStaf> createState() => _AplikasiStafState();
}

class _AplikasiStafState extends State<AplikasiStaf> {
  StreamSubscription<Uri>? _langgananTautan;
  GlobalKey<ScaffoldMessengerState> get _kunciPesan => Notif.instance.kunciPesan;

  @override
  void initState() {
    super.initState();
    final n = Notif.instance;
    n.bukaRuang = (kunci) {
      final nav = n.kunciNavigator.currentState;
      if (nav == null) return;
      if (SesiSiswa.instance.masuk) {
        bukaChatSiswa(nav, kunci);
      } else if (Sesi.instance.masuk) {
        final id = kunci.replaceFirst('MAPEL:', '');
        final m = Sesi.instance.mapel.where((x) => teks(x['idMapel']) == id).firstOrNull;
        bukaChatStaf(nav, kunci, namaRombel: m == null ? '' : teks(m['namaRombel']));
      }
    };
    n.bukaNilai = (x) {
      final nav = n.kunciNavigator.currentState;
      if (nav == null) return;
      final idMapel = teks(x['idMapel']);
      if (SesiSiswa.instance.masuk) {
        final m = SesiSiswa.instance.mapel.where((e) => teks(e['id']) == idMapel).firstOrNull;
        nav.push(MaterialPageRoute(
          builder: (_) => MapelSiswaScreen(idMapel: idMapel, namaMapel: teks(m?['nama'], teks(x['mapel'])), tutor: teks(m?['tutor'])),
        ));
      } else if (Sesi.instance.masuk) {
        nav.push(MaterialPageRoute(
          builder: (_) => DiskusiScreen(idMapel: idMapel, item: {'id': teks(x['idMateri']), 'judul': teks(x['judul']), 'jenis': 'Diskusi'}, bolehNilai: true),
        ));
      }
    };
    Sesi.instance.addListener(_aturNotif);
    SesiSiswa.instance.addListener(_aturNotif);
    _aturNotif();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      // Urutan popup saat aplikasi dibuka: 1) promosi, 2) pembaruan aplikasi.
      await tampilkanPromosi(Notif.instance.kunciNavigator);
      await cekVersiAplikasi(Notif.instance.kunciNavigator);
      // pindaian absensi yang belum terkirim (mis. aplikasi ditutup saat sinyal putus) dikirim ulang
      if (Sesi.instance.token != null) AntreanPindai.harian.muat();
      if (Sesi.instance.token != null) AntreanAbsenWb.i.muat();   // v1.160.0: absen WB luring yang belum terkirim
    });
    if (!kIsWeb) {
      // Login Google: halaman web mengembalikan tiket lewat bmstaf://sso?tiket=...
      _langgananTautan = AppLinks().uriLinkStream.listen(_terimaTautan, onError: (_) {});
    }
  }

  bool? _notifJalan;
  bool _kontrakWajib = false, _dataDiriWajib = false;

  void _aturNotif() {
    ProfilAkun.instance.pastikan();
    // v1.203.0: layar yang masih terbuka ditutup supaya layar kontrak terlihat
    if (_kontrakWajib != Sesi.instance.kontrakWajib) {
      _kontrakWajib = Sesi.instance.kontrakWajib;
      if (_kontrakWajib) WidgetsBinding.instance.addPostFrameCallback((_) => Notif.instance.kunciNavigator.currentState?.popUntil((r) => r.isFirst));
    }
    if (_dataDiriWajib != Sesi.instance.dataDiriWajib) {   // v1.213.0
      _dataDiriWajib = Sesi.instance.dataDiriWajib;
      if (_dataDiriWajib) WidgetsBinding.instance.addPostFrameCallback((_) => Notif.instance.kunciNavigator.currentState?.popUntil((r) => r.isFirst));
    }
    final masuk = (Sesi.instance.masuk && !Sesi.instance.mantan) || SesiSiswa.instance.masuk;
    if (masuk == _notifJalan) return;
    final sebelumnya = _notifJalan;
    _notifJalan = masuk;
    if (masuk) {
      Notif.instance.mulai();
    } else {
      Notif.instance.henti();
      // benar-benar keluar (bukan saat aplikasi baru dibuka): cabut pemberitahuan perangkat ini
      if (sebelumnya == true) Pemberitahuan.instance.keluar();
    }
  }

  @override
  void dispose() {
    Sesi.instance.removeListener(_aturNotif);
    SesiSiswa.instance.removeListener(_aturNotif);
    _langgananTautan?.cancel();
    super.dispose();
  }

  Future<void> _terimaTautan(Uri uri) async {
    if (uri.scheme != 'bmstaf' || uri.host != 'sso') return;
    final tiket = uri.queryParameters['tiket'] ?? '';
    if (tiket.isEmpty) return;
    _kunciPesan.currentState?.showSnackBar(const SnackBar(content: Text('Memproses login Google...')));
    String? galat;
    try {
      galat = await Sesi.instance.masukSso(tiket);
    } catch (e) {
      galat = '$e';
    }
    if (galat != null) {
      Sesi.instance.pesanKeluar = galat;
      _kunciPesan.currentState?.showSnackBar(SnackBar(content: Text(galat)));
    }
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      scaffoldMessengerKey: _kunciPesan,
      navigatorKey: Notif.instance.kunciNavigator,
      title: kNamaAplikasi,
      debugShowCheckedModeBanner: false,
      theme: Gaya.tema(Brightness.light),
      darkTheme: Gaya.tema(Brightness.dark),
      builder: (context, child) => PitaModeLihat(child: child ?? const SizedBox.shrink()), // v1.81.0
      home: ListenableBuilder(
        listenable: Listenable.merge([Sesi.instance, SesiSiswa.instance, SesiMitra.instance, ModeLihat.instance]),
        builder: (context, _) {
          // v1.93.0: halaman publik pendaftaran lewat link referral (web): ?daftar=KODE / ?pendaftaran=KODESTATUS
          if (kIsWeb) {
            final kd = kodeDaftarDariUrl(), ks = kodeStatusDariUrl();
            if (kd.isNotEmpty) return LinkPendaftaranScreen(kode: kd);
            if (ks.isNotEmpty) return StatusPendaftaranScreen(kodeStatus: ks);
            if (mitraDaftarDariUrl()) return const DaftarMitraScreen(); // v1.104.0: ?mitra=daftar
          }
          final s = Sesi.instance;
          final ss = SesiSiswa.instance;
          final sm = SesiMitra.instance;
          if (!s.siap || !ss.siap || !sm.siap) return const _Pembuka();
          // v1.146.0: ?mitra=masuk (link di email akun mitra lembaga) -> langsung ke halaman masuk mitra
          if (kIsWeb && !sm.masuk && mitraMasukDariUrl()) return const MitraMasukScreen();
          // v1.39.0: masa tenggang PIN habis / PIN di-reset -> wajib buat PIN dulu
          if (ss.masuk) {
            if (ss.wajibPin && !ModeLihat.instance.aktif) return const BuatPinScreen(wajib: true);
            // v1.114.0: masa tenggang email habis -> wajib menambahkan email (verifikasi OTP)
            if (ss.wajibEmail && !ModeLihat.instance.aktif) return const EmailAkunScreen(wajib: true);
            // v1.153.0: izin lokasi wajib (APK & web); siswa mengirim lokasi terakhir selama aplikasi dibuka
            // v1.179.0: kunci per akun, bukan token (token diperbarui di belakang layar; beranda tidak boleh dimuat ulang)
            return GerbangLokasi(key: ValueKey('gs${ss.akun}'), siswa: true, child: BerandaSiswa(key: ValueKey('s${ss.akun}')));
          }
          if (!s.masuk && sm.masuk) return BerandaMitra(key: ValueKey('m${sm.token}')); // v1.104.0
          if (s.masuk && s.mantan) return MantanTutorScreen(key: ValueKey('mt${s.token}')); // v1.202.0
          if (s.masuk && s.dataDiriWajib && !ModeLihat.instance.aktif) return DataDiriScreen(key: ValueKey('dd${s.token}'), wajib: true); // v1.213.0
          if (s.masuk && s.kontrakWajib && !ModeLihat.instance.aktif) return KontrakSayaScreen(key: ValueKey('kt${s.token}'), wajib: true); // v1.203.0
          return s.masuk ? GerbangLokasi(key: ValueKey('gh${s.token}'), child: HomeScreen(key: ValueKey('h${s.token}'))) : const LoginScreen(); // v1.83.1: ganti akun (mode lihat) -> beranda baru
        },
      ),
    );
  }
}

/// Layar pembuka singkat saat sesi dimuat.
class _Pembuka extends StatelessWidget {
  const _Pembuka();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Container(
        decoration: const BoxDecoration(gradient: Gaya.gradasi),
        child: Center(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Image.asset('assets/logo.png', width: 112, height: 112),
            const SizedBox(height: 18),
            const SizedBox(width: 26, height: 26, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2.6)),
          ]),
        ),
      ),
    );
  }
}
