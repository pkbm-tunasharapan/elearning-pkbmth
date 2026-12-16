import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';

import '../api.dart';
import '../pengguna/lihat_sebagai.dart';
import '../penanda.dart';
import '../siswa/sesi_siswa.dart';
import '../theme.dart';

/// v1.153.0: izin lokasi (GPS) WAJIB untuk semua akun yang masuk, di APK maupun versi web.
/// Siswa: selama aplikasi dibuka, lokasi terakhir dikirim ke sekolah (peta sebaran peserta didik).
enum StatusLokasi { memeriksa, aktif, gpsMati, ditolak, ditolakTetap, tidakDidukung }

Future<StatusLokasi> cekIzinLokasi() async {
  try {
    if (!kIsWeb && !await Geolocator.isLocationServiceEnabled()) return StatusLokasi.gpsMati;
    final z = await Geolocator.checkPermission();
    if (z == LocationPermission.always || z == LocationPermission.whileInUse) return StatusLokasi.aktif;
    if (z == LocationPermission.deniedForever) return StatusLokasi.ditolakTetap;
    if (z == LocationPermission.unableToDetermine) return StatusLokasi.ditolak;
    return StatusLokasi.ditolak;
  } catch (_) {
    return kIsWeb ? StatusLokasi.ditolak : StatusLokasi.tidakDidukung;
  }
}

Future<StatusLokasi> mintaIzinLokasi() async {
  try {
    if (!kIsWeb && !await Geolocator.isLocationServiceEnabled()) return StatusLokasi.gpsMati;
    var z = await Geolocator.requestPermission();
    if (kIsWeb && (z == LocationPermission.denied || z == LocationPermission.unableToDetermine)) {
      // beberapa browser (mis. Safari) baru menampilkan dialog izin saat posisi diminta
      try {
        await Geolocator.getCurrentPosition(locationSettings: const LocationSettings(accuracy: LocationAccuracy.medium, timeLimit: Duration(seconds: 20)));
        z = LocationPermission.whileInUse;
      } catch (_) {}
    }
    if (z == LocationPermission.always || z == LocationPermission.whileInUse) return StatusLokasi.aktif;
    if (z == LocationPermission.deniedForever) return StatusLokasi.ditolakTetap;
    return StatusLokasi.ditolak;
  } catch (_) {
    return cekIzinLokasi();
  }
}

/// Membungkus beranda: bila izin lokasi belum diberikan / GPS mati, aplikasi berhenti di layar permintaan izin.
/// Saat aktif & yang masuk siswa, [PengirimLokasi] berjalan.
class GerbangLokasi extends StatefulWidget {
  const GerbangLokasi({super.key, required this.child, this.siswa = false});
  final Widget child;
  final bool siswa;

  @override
  State<GerbangLokasi> createState() => _GerbangLokasiState();
}

class _GerbangLokasiState extends State<GerbangLokasi> with WidgetsBindingObserver {
  StatusLokasi _s = StatusLokasi.memeriksa;
  bool _proses = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _periksa();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    if (widget.siswa) PengirimLokasi.instance.henti();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _periksa();
    } else if (state == AppLifecycleState.paused || state == AppLifecycleState.detached) {
      PengirimLokasi.instance.henti();
    }
  }

  Future<void> _periksa() async {
    final s = await cekIzinLokasi();
    if (!mounted) return;
    setState(() => _s = s);
    _aturPengirim();
  }

  void _aturPengirim() {
    if (widget.siswa && _s == StatusLokasi.aktif && !ModeLihat.instance.aktif) {
      PengirimLokasi.instance.mulai();
    } else {
      PengirimLokasi.instance.henti();
    }
  }

  Future<void> _minta() async {
    setState(() => _proses = true);
    StatusLokasi s;
    if (_s == StatusLokasi.gpsMati) {
      await Geolocator.openLocationSettings();
      s = await cekIzinLokasi();
    } else if (_s == StatusLokasi.ditolakTetap && !kIsWeb) {
      await Geolocator.openAppSettings();
      s = await cekIzinLokasi();
    } else {
      s = await mintaIzinLokasi();
    }
    if (!mounted) return;
    setState(() {
      _s = s;
      _proses = false;
    });
    _aturPengirim();
  }

  @override
  Widget build(BuildContext context) {
    // tidak didukung perangkat (mis. platform tanpa layanan lokasi) -> jangan mengunci aplikasi
    if (_s == StatusLokasi.aktif || _s == StatusLokasi.tidakDidukung || ModeLihat.instance.aktif) return widget.child;
    if (_s == StatusLokasi.memeriksa) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    final (judul, isi, tombol) = switch (_s) {
      StatusLokasi.gpsMati => ('GPS belum aktif', 'Aktifkan Lokasi / GPS di perangkat Anda untuk melanjutkan.', 'Buka pengaturan lokasi'),
      StatusLokasi.ditolakTetap => (
          'Izin lokasi ditolak',
          kIsWeb
              ? 'Browser memblokir lokasi untuk situs ini. Ketuk ikon gembok / info di bilah alamat, ubah Lokasi menjadi Izinkan, lalu muat ulang halaman.'
              : 'Izin lokasi ditolak permanen. Buka pengaturan aplikasi → Izin → Lokasi, pilih "Izinkan saat aplikasi digunakan".',
          kIsWeb ? 'Coba lagi' : 'Buka pengaturan aplikasi'
        ),
      _ => ('Izinkan akses lokasi', 'Aplikasi TH.E-Course wajib diberi izin lokasi (GPS) untuk dapat digunakan.', 'Izinkan lokasi'),
    };
    return Scaffold(
      body: Container(
        decoration: const BoxDecoration(gradient: Gaya.gradasi),
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 440),
                child: Card(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(22, 26, 22, 20),
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      CircleAvatar(
                        radius: 38,
                        backgroundColor: Theme.of(context).colorScheme.primaryContainer,
                        child: Icon(_s == StatusLokasi.gpsMati ? Icons.location_off_rounded : Icons.location_on_rounded, size: 40, color: Theme.of(context).colorScheme.primary),
                      ),
                      const SizedBox(height: 16),
                      Text(judul, textAlign: TextAlign.center, style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800)),
                      const SizedBox(height: 10),
                      Text(isi, textAlign: TextAlign.center),
                      if (widget.siswa) ...[
                        const SizedBox(height: 12),
                        Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(color: Theme.of(context).colorScheme.surfaceContainerHighest, borderRadius: BorderRadius.circular(10)),
                          child: const Text(
                            'Selama aplikasi dibuka, lokasi terakhir Anda dibagikan kepada pihak sekolah (Admin, Kepala Sekolah, Bendahara, '
                            'Koordinator Kurikulum) untuk pemantauan peserta didik. Lokasi tidak dikirim saat aplikasi ditutup dan hanya posisi terakhir yang disimpan.',
                            style: TextStyle(fontSize: 12.5),
                          ),
                        ),
                      ],
                      const SizedBox(height: 18),
                      SizedBox(
                        width: double.infinity,
                        child: FilledButton.icon(
                          onPressed: _proses ? null : _minta,
                          icon: _proses ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.my_location_rounded),
                          label: Text(tombol),
                        ),
                      ),
                      TextButton(onPressed: _proses ? null : _periksa, child: const Text('Periksa ulang')),
                    ]),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Mengirim lokasi terakhir siswa ke Supabase (lokasi_kirim) selama aplikasi terbuka:
/// saat berpindah ≥ 25 m (paling cepat tiap 20 dtk) dan minimal tiap 2 menit.
class PengirimLokasi {
  PengirimLokasi._();
  static final PengirimLokasi instance = PengirimLokasi._();

  StreamSubscription<Position>? _aliran;
  Timer? _jam;
  DateTime _terakhir = DateTime.fromMillisecondsSinceEpoch(0);
  bool _kirim = false;

  void mulai() {
    if (_jam != null) return;
    _jam = Timer.periodic(const Duration(minutes: 2), (_) => _ambilSekali());
    _ambilSekali();
    try {
      _aliran = Geolocator.getPositionStream(locationSettings: const LocationSettings(accuracy: LocationAccuracy.high, distanceFilter: 25)).listen(
        (p) {
          if (DateTime.now().difference(_terakhir) >= const Duration(seconds: 20)) _kirimPosisi(p);
        },
        onError: (_) {},
      );
    } catch (_) {}
  }

  void henti() {
    _jam?.cancel();
    _jam = null;
    _aliran?.cancel();
    _aliran = null;
  }

  Future<void> _ambilSekali() async {
    try {
      final p = await Geolocator.getCurrentPosition(locationSettings: const LocationSettings(accuracy: LocationAccuracy.high, timeLimit: Duration(seconds: 20)));
      await _kirimPosisi(p);
    } catch (_) {
      try {
        final p = await Geolocator.getLastKnownPosition();
        if (p != null) await _kirimPosisi(p);
      } catch (_) {}
    }
  }

  Future<void> _kirimPosisi(Position p) async {
    final s = SesiSiswa.instance;
    final tanda = teks(s.data['tandaBelajar']);
    if (_kirim || !s.masuk || tanda.isEmpty || ModeLihat.instance.aktif) return;
    _kirim = true;
    try {
      _terakhir = DateTime.now();
      await rpcTanpaTanda('lokasi_kirim', {
        'p_tanda': tanda,
        'p_nama': s.nama,
        'p_lat': p.latitude,
        'p_lng': p.longitude,
        'p_akurasi': p.accuracy,
        'p_platform': kIsWeb ? 'web' : 'android',
      });
    } finally {
      _kirim = false;
    }
  }
}
