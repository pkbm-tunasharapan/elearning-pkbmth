import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart' show LatLng;

import '../api.dart';
import '../penanda.dart';
import '../session.dart';

/// v1.153.0: peta sebaran peserta didik realtime (Admin, Kepala Sekolah, Bendahara, Koordinator Kurikulum).
/// Sumber: lokasi terakhir yang dikirim aplikasi siswa saat dibuka (Supabase lokasi_peta), diperbarui tiap 15 detik.
const kPeranPetaSebaran = {'Admin', 'Kepala Sekolah', 'Bendahara', 'Koordinator Kurikulum'};

class PetaSebaranScreen extends StatefulWidget {
  const PetaSebaranScreen({super.key});

  @override
  State<PetaSebaranScreen> createState() => _PetaSebaranScreenState();
}

enum _Status { online, baru, lama }

class _Titik {
  _Titik(Map<String, dynamic> m)
      : nama = teks(m['nama'], '-'),
        rombel = teks(m['rombel']),
        idRombel = teks(m['idRombel']),
        platform = teks(m['platform']),
        akurasi = (m['akurasi'] is num) ? (m['akurasi'] as num).toDouble() : null,
        umurMs = (m['umurMs'] is num) ? (m['umurMs'] as num).toInt() : 0,
        titik = LatLng((m['lat'] as num).toDouble(), (m['lng'] as num).toDouble());
  final String nama, rombel, idRombel, platform;
  final double? akurasi;
  final int umurMs;
  final LatLng titik;
  String get kunci => '$idRombel|$nama';
  _Status get status => umurMs <= 5 * 60000 ? _Status.online : (umurMs <= 60 * 60000 ? _Status.baru : _Status.lama);
}

class _PetaSebaranScreenState extends State<PetaSebaranScreen> {
  final _peta = MapController();
  final _cari = TextEditingController();
  final _lembar = DraggableScrollableController();
  Timer? _jam;
  List<_Titik> _data = [];
  String? _galat;
  bool _muat = true, _pasCamera = false, _siap = false;
  String _rombel = '', _q = '', _pilih = '';
  _Status? _saringStatus;
  DateTime? _diperbarui;

  static const _awal = LatLng(-6.9175, 107.6191); // Jawa Barat (bila belum ada data)

  @override
  void initState() {
    super.initState();
    _ambil();
    _jam = Timer.periodic(const Duration(seconds: 15), (_) => _ambil());
  }

  @override
  void dispose() {
    _jam?.cancel();
    _cari.dispose();
    _lembar.dispose();
    super.dispose();
  }

  Future<void> _ambil() async {
    try {
      final tanda = await TandaStaf.ambil(Sesi.instance.token);
      final r = await rpcBelajar('lokasi_peta', {'p_tanda': tanda});
      if (!mounted) return;
      if (r == null) {
        setState(() {
          _galat ??= 'Peta belum dapat dimuat. Periksa koneksi lalu coba lagi.';
          _muat = false;
        });
        return;
      }
      if (r['sukses'] != true) {
        setState(() {
          _galat = teks(r['pesan'], 'Anda tidak berhak membuka peta ini.');
          _muat = false;
        });
        return;
      }
      final d = <_Titik>[];
      for (final x in daftar(r['data'])) {
        final m = peta(x);
        if (m['lat'] is num && m['lng'] is num) d.add(_Titik(m));
      }
      setState(() {
        _data = d;
        _galat = null;
        _muat = false;
        _diperbarui = DateTime.now();
      });
      if (!_pasCamera && _siap) _pasSemua();
    } catch (_) {
      if (mounted) setState(() => _muat = false);
    }
  }

  List<_Titik> get _tampil {
    final q = _q.toLowerCase();
    return _data.where((t) {
      if (_rombel.isNotEmpty && t.idRombel != _rombel) return false;
      if (_saringStatus != null && t.status != _saringStatus) return false;
      if (q.isNotEmpty && !'${t.nama} ${t.rombel}'.toLowerCase().contains(q)) return false;
      return true;
    }).toList();
  }

  void _pasSemua() {
    final t = _tampil;
    if (t.isEmpty) return;
    _pasCamera = true;
    if (t.length == 1) {
      _peta.move(t.first.titik, 15);
    } else {
      _peta.fitCamera(CameraFit.coordinates(coordinates: t.map((x) => x.titik).toList(), padding: const EdgeInsets.fromLTRB(50, 170, 50, 260), maxZoom: 16));
    }
  }

  void _fokus(_Titik t) {
    setState(() => _pilih = t.kunci);
    _peta.move(t.titik, 16.5);
    if (_lembar.isAttached) _lembar.animateTo(0.22, duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
  }

  Color _warna(_Status s) => switch (s) { _Status.online => const Color(0xFF16A34A), _Status.baru => const Color(0xFFF59E0B), _Status.lama => const Color(0xFF94A3B8) };

  String _umur(int ms) {
    final m = (ms / 60000).floor();
    if (m < 1) return 'baru saja';
    if (m < 60) return '$m menit lalu';
    final j = (m / 60).floor();
    if (j < 24) return '$j jam lalu';
    return '${(j / 24).floor()} hari lalu';
  }

  String _inisial(String n) {
    final k = n.trim().split(RegExp(r'\s+')).where((x) => x.isNotEmpty).toList();
    if (k.isEmpty) return '?';
    return (k.first[0] + (k.length > 1 ? k[1][0] : '')).toUpperCase();
  }

  Widget _pin(_Titik t) {
    final w = _warna(t.status), dipilih = t.kunci == _pilih;
    return GestureDetector(
      onTap: () => _fokus(t),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        if (dipilih)
          Container(
            margin: const EdgeInsets.only(bottom: 2),
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(color: Colors.black87, borderRadius: BorderRadius.circular(10)),
            child: Text(t.nama, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w700)),
          ),
        Container(
          width: dipilih ? 44 : 36,
          height: dipilih ? 44 : 36,
          decoration: BoxDecoration(
            color: w,
            shape: BoxShape.circle,
            border: Border.all(color: Colors.white, width: 3),
            boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 6, offset: Offset(0, 2))],
          ),
          alignment: Alignment.center,
          child: Text(_inisial(t.nama), style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: dipilih ? 15 : 12.5)),
        ),
        CustomPaint(size: const Size(12, 7), painter: _Ekor(w)),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tampil = _tampil;
    final rombel = <String, String>{for (final t in _data) t.idRombel: t.rombel.isEmpty ? t.idRombel : t.rombel};
    final rombelUrut = rombel.entries.toList()..sort((a, b) => a.value.compareTo(b.value));
    final jml = {for (final s in _Status.values) s: _data.where((t) => t.status == s).length};
    final pilih = _data.where((t) => t.kunci == _pilih).firstOrNull;
    final urut = [...tampil]..sort((a, b) => a.umurMs.compareTo(b.umurMs));
    return Scaffold(
      body: Stack(children: [
        FlutterMap(
          mapController: _peta,
          options: MapOptions(
            initialCenter: _awal,
            initialZoom: 9,
            minZoom: 3,
            maxZoom: 19,
            onMapReady: () {
              _siap = true;
              if (!_pasCamera) _pasSemua();
            },
            onTap: (_, __) => setState(() => _pilih = ''),
          ),
          children: [
            TileLayer(
              // v1.153.1: ubin resmi OpenStreetMap (tanpa API key; CARTO kini mewajibkan API key)
              urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
              userAgentPackageName: 'id.pkbmtunasharapan.elearning_staf',
              maxZoom: 19,
            ),
            if (pilih?.akurasi != null && pilih!.akurasi! > 0)
              CircleLayer(circles: [
                CircleMarker(
                    point: pilih.titik, radius: pilih.akurasi!, useRadiusInMeter: true, color: _warna(pilih.status).withValues(alpha: 0.15), borderColor: _warna(pilih.status), borderStrokeWidth: 1),
              ]),
            MarkerLayer(
              markers: [
                for (final t in tampil.where((t) => t.kunci != _pilih)) Marker(point: t.titik, width: 120, height: 50, alignment: Alignment.topCenter, child: _pin(t)),
                if (pilih != null && tampil.contains(pilih)) Marker(point: pilih.titik, width: 160, height: 76, alignment: Alignment.topCenter, child: _pin(pilih)),
              ],
            ),
            Align(
              alignment: Alignment.bottomRight,
              child: Padding(
                padding: EdgeInsets.only(right: 6, bottom: MediaQuery.of(context).size.height * 0.28 + 4),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                  color: Colors.white70,
                  child: const Text('© OpenStreetMap contributors', style: TextStyle(fontSize: 10, color: Colors.black87)),
                ),
              ),
            ),
          ],
        ),
        // ---------- atas: cari + saring (gaya aplikasi ojek online)
        SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Material(
                elevation: 4,
                shadowColor: Colors.black38,
                borderRadius: BorderRadius.circular(28),
                color: cs.surface,
                child: Row(children: [
                  IconButton(icon: const Icon(Icons.arrow_back_rounded), onPressed: () => Navigator.of(context).maybePop()),
                  Expanded(
                    child: TextField(
                      controller: _cari,
                      onChanged: (v) => setState(() => _q = v.trim()),
                      decoration: const InputDecoration(hintText: 'Cari peserta didik / rombel', border: InputBorder.none, isDense: true, filled: false),
                    ),
                  ),
                  if (_q.isNotEmpty)
                    IconButton(
                      icon: const Icon(Icons.close_rounded),
                      onPressed: () => setState(() {
                        _cari.clear();
                        _q = '';
                      }),
                    ),
                  Padding(
                    padding: const EdgeInsets.only(right: 12),
                    child: _Langsung(diperbarui: _diperbarui, warna: _warna(_Status.online)),
                  ),
                ]),
              ),
              const SizedBox(height: 8),
              SizedBox(
                height: 38,
                child: ListView(scrollDirection: Axis.horizontal, children: [
                  _chip('Online ${jml[_Status.online]}', _saringStatus == _Status.online, _warna(_Status.online),
                      () => setState(() => _saringStatus = _saringStatus == _Status.online ? null : _Status.online)),
                  _chip('≤ 1 jam ${jml[_Status.baru]}', _saringStatus == _Status.baru, _warna(_Status.baru), () => setState(() => _saringStatus = _saringStatus == _Status.baru ? null : _Status.baru)),
                  _chip('Lebih lama ${jml[_Status.lama]}', _saringStatus == _Status.lama, _warna(_Status.lama),
                      () => setState(() => _saringStatus = _saringStatus == _Status.lama ? null : _Status.lama)),
                  _chip('Semua rombel', _rombel.isEmpty, cs.primary, () => setState(() => _rombel = '')),
                  for (final r in rombelUrut) _chip(r.value, _rombel == r.key, cs.primary, () => setState(() => _rombel = _rombel == r.key ? '' : r.key)),
                ]),
              ),
            ]),
          ),
        ),
        // ---------- tombol kanan
        Positioned(
          right: 14,
          bottom: MediaQuery.of(context).size.height * 0.3 + 12,
          child: Column(children: [
            FloatingActionButton.small(heroTag: 'pasSemua', tooltip: 'Tampilkan semua', onPressed: _pasSemua, child: const Icon(Icons.fit_screen_rounded)),
            const SizedBox(height: 8),
            FloatingActionButton.small(heroTag: 'segarkan', tooltip: 'Segarkan', onPressed: _ambil, child: const Icon(Icons.refresh_rounded)),
          ]),
        ),
        // ---------- lembar bawah: daftar peserta didik
        DraggableScrollableSheet(
          controller: _lembar,
          initialChildSize: 0.28,
          minChildSize: 0.12,
          maxChildSize: 0.85,
          builder: (context, sc) => Material(
            elevation: 12,
            color: cs.surface,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
            child: ListView(controller: sc, padding: EdgeInsets.zero, children: [
              Center(
                child: Container(margin: const EdgeInsets.only(top: 10, bottom: 8), width: 42, height: 5, decoration: BoxDecoration(color: cs.outlineVariant, borderRadius: BorderRadius.circular(3))),
              ),
              if (pilih != null) _kartuPilih(pilih, cs),
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 4, 18, 6),
                child: Text(
                  _muat ? 'Memuat peta sebaran...' : _galat ?? '${tampil.length} peserta didik di peta${_rombel.isEmpty && _saringStatus == null && _q.isEmpty ? '' : ' (tersaring)'}',
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15, color: _galat != null ? cs.error : null),
                ),
              ),
              if (!_muat && _galat == null && _data.isEmpty)
                const Padding(
                  padding: EdgeInsets.fromLTRB(18, 0, 18, 16),
                  child: Text('Belum ada lokasi. Lokasi muncul ketika peserta didik membuka aplikasi TH.E-Course (izin lokasi wajib).', style: TextStyle(fontSize: 12.5)),
                ),
              for (final t in urut)
                ListTile(
                  dense: true,
                  selected: t.kunci == _pilih,
                  leading: CircleAvatar(
                    radius: 18,
                    backgroundColor: _warna(t.status),
                    child: Text(_inisial(t.nama), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 12.5)),
                  ),
                  title: Text(t.nama, style: const TextStyle(fontWeight: FontWeight.w700)),
                  subtitle: Text('${t.rombel} · ${_umur(t.umurMs)}'),
                  trailing: Icon(Icons.near_me_rounded, color: cs.primary, size: 20),
                  onTap: () => _fokus(t),
                ),
              const SizedBox(height: 24),
            ]),
          ),
        ),
      ]),
    );
  }

  Widget _kartuPilih(_Titik t, ColorScheme cs) => Container(
        margin: const EdgeInsets.fromLTRB(14, 0, 14, 8),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: cs.primaryContainer.withValues(alpha: 0.5), borderRadius: BorderRadius.circular(16)),
        child: Row(children: [
          CircleAvatar(radius: 24, backgroundColor: _warna(t.status), child: Text(_inisial(t.nama), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800))),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(t.nama, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15.5)),
              Text(t.rombel, style: const TextStyle(fontSize: 12.5)),
              const SizedBox(height: 2),
              Row(children: [
                Icon(Icons.circle, size: 9, color: _warna(t.status)),
                const SizedBox(width: 4),
                Flexible(
                  child: Text(
                    '${t.status == _Status.online ? 'Online' : 'Terakhir'} ${_umur(t.umurMs)}'
                    '${t.akurasi != null ? ' · ±${t.akurasi!.round()} m' : ''}${t.platform.isEmpty ? '' : ' · ${t.platform}'}',
                    style: const TextStyle(fontSize: 12),
                  ),
                ),
              ]),
              Text('${t.titik.latitude.toStringAsFixed(5)}, ${t.titik.longitude.toStringAsFixed(5)}', style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant)),
            ]),
          ),
          IconButton(tooltip: 'Tutup', icon: const Icon(Icons.close_rounded), onPressed: () => setState(() => _pilih = '')),
        ]),
      );

  Widget _chip(String label, bool aktif, Color warna, VoidCallback ketuk) => Padding(
        padding: const EdgeInsets.only(right: 6),
        child: Material(
          elevation: 2,
          shadowColor: Colors.black26,
          color: aktif ? warna : Theme.of(context).colorScheme.surface,
          borderRadius: BorderRadius.circular(20),
          child: InkWell(
            borderRadius: BorderRadius.circular(20),
            onTap: ketuk,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              child: Text(label, style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5, color: aktif ? Colors.white : null)),
            ),
          ),
        ),
      );
}

/// Indikator "LANGSUNG" berkedip + jam pembaruan terakhir.
class _Langsung extends StatelessWidget {
  const _Langsung({required this.diperbarui, required this.warna});
  final DateTime? diperbarui;
  final Color warna;

  @override
  Widget build(BuildContext context) {
    final d = diperbarui;
    final jam = d == null ? '--:--' : '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}:${d.second.toString().padLeft(2, '0')}';
    return Tooltip(
      message: 'Diperbarui otomatis tiap 15 detik · terakhir $jam',
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(Icons.circle, size: 9, color: warna),
        const SizedBox(width: 4),
        Text('LANGSUNG', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: warna)),
      ]),
    );
  }
}

class _Ekor extends CustomPainter {
  _Ekor(this.warna);
  final Color warna;

  @override
  void paint(Canvas canvas, Size size) {
    final p = Path()
      ..moveTo(0, 0)
      ..lineTo(size.width, 0)
      ..lineTo(size.width / 2, size.height)
      ..close();
    canvas.drawPath(p, Paint()..color = warna);
  }

  @override
  bool shouldRepaint(_Ekor old) => old.warna != warna;
}
