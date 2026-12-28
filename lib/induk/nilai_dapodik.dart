import 'package:flutter/foundation.dart' show defaultTargetPlatform, kIsWeb, TargetPlatform;
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../api.dart';
import '../session.dart';
import '../widgets.dart';

/// Ringkasan hasil pengiriman nilai terakhir satu rombel (server: DapodikNilai.gs).
String ringkasNilaiDapodik(Map<String, dynamic> h) {
  if (h.isEmpty) return '';
  final waktu = teks(h['waktu']);
  if (h['batal'] == true) return 'Kirim nilai dibatalkan $waktu';
  final isi = [
    if (angka(h['baru']) > 0) '${angka(h['baru'])} baru',
    if (angka(h['ubah']) > 0) '${angka(h['ubah'])} diganti',
    if (angka(h['sama']) > 0) '${angka(h['sama'])} sudah sama',
    if (angka(h['lewat']) > 0) '${angka(h['lewat'])} dilewati',
    if (angka(h['gagal']) > 0) '${angka(h['gagal'])} GAGAL',
  ];
  final pesan = teks(h['pesan']);
  return 'Nilai dikirim $waktu: ${isi.isEmpty ? 'tidak ada yang ditulis' : isi.join(', ')}${pesan.isEmpty ? '' : '. $pesan'}';
}

/// v1.196.0: menyiapkan nilai akhir satu rombel lalu membuka alat di komputer Dapodik, yang menulisnya setelah operator menekan tombol Kirim.
class KirimNilaiDapodik extends StatefulWidget {
  const KirimNilaiDapodik({super.key, required this.rombel});

  /// Satu rombel dari waAdminDapodikMapelBaca.
  final Map<String, dynamic> rombel;

  /// Alatnya hanya ada di komputer Windows tempat Dapodik terpasang.
  static bool get bisa => kIsWeb && defaultTargetPlatform == TargetPlatform.windows;

  static Future<void> buka(BuildContext context, Map<String, dynamic> rombel) =>
      showDialog<void>(context: context, barrierDismissible: false, builder: (_) => KirimNilaiDapodik(rombel: rombel));

  @override
  State<KirimNilaiDapodik> createState() => _KirimNilaiDapodikState();
}

class _KirimNilaiDapodikState extends State<KirimNilaiDapodik> {
  late final List<Map<String, dynamic>> _mapel = [
    ...daftar(widget.rombel['mapel']).map(peta).where((m) => teks(m['status']) == 'cocok'),
    ...daftar(widget.rombel['setara']).map(peta),
  ];
  late final Set<String> _pilih = {for (final m in _mapel) teks(m['kode'])};
  Map<String, dynamic>? _siap, _hasil;
  bool _menunggu = false, _takKunjung = false;

  Future<void> _siapkan() async {
    final h = await jalankan(
      context,
      () async => peta(await Api.instance('waAdminDapodikNilaiSiapkan', [Sesi.instance.token, teks(widget.rombel['id']), _pilih.toList()], const Duration(minutes: 5))),
      teksProses: 'Menyiapkan nilai ${teks(widget.rombel['nama'])}...',
    );
    if (h.ok && mounted) setState(() => _siap = h.data);
  }

  Future<void> _bukaAlat() async {
    setState(() {
      _menunggu = true;
      _takKunjung = false;
    });
    try {
      // dipanggil sebelum jeda apa pun, supaya browser menganggapnya hasil klik
      await launchUrl(Uri.parse('thecourse-dapodik://tarik'), webOnlyWindowName: '_self');
    } catch (_) {}
    final id = teks(_siap?['id']), batas = DateTime.now().add(const Duration(minutes: 20));
    while (DateTime.now().isBefore(batas)) {
      await Future<void>.delayed(const Duration(seconds: 8));
      if (!mounted) return;
      try {
        final x = peta(peta(await Api.instance('waAdminDapodikNilaiBaca', [Sesi.instance.token]))[teks(widget.rombel['id'])]);
        if (!mounted) return;
        if (teks(x['id']) == id) {
          setState(() {
            _hasil = x;
            _menunggu = false;
          });
          return;
        }
      } catch (_) {
        // jaringan terputus sebentar: dicoba lagi di putaran berikutnya
      }
    }
    if (mounted) {
      setState(() {
        _menunggu = false;
        _takKunjung = true;
      });
    }
  }

  String _ket(Map<String, dynamic> m) => [
        if (teks(m['namaSumber']).isNotEmpty) 'Nilai dari ${teks(m['namaSumber'])}',
        if (teks(peta(m['dapodik'])['rombel']).isNotEmpty) 'Masuk ke rombel ${teks(peta(m['dapodik'])['rombel'])}',
      ].join(' · ');

  List<Widget> _isiPilih() => [
        const Text('Nilai akhir diisikan sama ke Pengetahuan dan Keterampilan. Untuk percobaan pertama, pilih satu mapel saja.'),
        const SizedBox(height: 4),
        Wrap(spacing: 8, children: [
          TextButton(onPressed: () => setState(() => _pilih.addAll(_mapel.map((m) => teks(m['kode'])))), child: const Text('Pilih semua')),
          TextButton(onPressed: () => setState(_pilih.clear), child: const Text('Kosongkan')),
        ]),
        for (final m in _mapel)
          CheckboxListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            value: _pilih.contains(teks(m['kode'])),
            onChanged: (v) => setState(() => v == true ? _pilih.add(teks(m['kode'])) : _pilih.remove(teks(m['kode']))),
            title: Text(teks(m['nama'])),
            subtitle: _ket(m).isEmpty ? null : Text(_ket(m)),
          ),
      ];

  List<Widget> _isiSiap(Map<String, dynamic> s) {
    final cs = Theme.of(context).colorScheme, per = peta(s['periode']), tanpa = daftar(s['tanpaDapodik']);
    return [
      Text('${angka(s['nilai'])} nilai dari ${angka(s['siswa'])} siswa siap dikirim untuk semester ${teks(per['semester'])} ${teks(per['tahun'])}.',
          style: const TextStyle(fontWeight: FontWeight.w800)),
      const SizedBox(height: 8),
      for (final m in daftar(s['mapel']).map(peta))
        Text([
          '${teks(m['nama'])}: ${angka(m['siap'])} siap',
          if (angka(m['kosong']) > 0) '${angka(m['kosong'])} belum ada nilai',
          if (angka(m['sementara']) > 0) '${angka(m['sementara'])} di antaranya masih sementara (komponen belum lengkap) dan tetap dikirim',
        ].join(', ')),
      if (tanpa.isNotEmpty) ...[
        const SizedBox(height: 8),
        Text('Tidak ikut karena tidak ada di rombel ini di Dapodik: ${tanpa.join(', ')}', style: TextStyle(color: cs.error)),
      ],
      const SizedBox(height: 12),
      if (_hasil != null)
        Text(ringkasNilaiDapodik(_hasil!), style: TextStyle(fontWeight: FontWeight.w700, color: angka(_hasil!['gagal']) > 0 || teks(_hasil!['pesan']).isNotEmpty ? cs.error : null))
      else if (_menunggu) ...[
        const LinearProgressIndicator(),
        const SizedBox(height: 6),
        const Text('Lanjutkan di jendela alat Dapodik: baca ringkasannya, lalu tekan Kirim. Dapodik baru ditulis setelah itu.'),
      ] else if (_takKunjung)
        Text('Hasil belum diterima. Bila jendela alat tidak terbuka, unduh dan pasang ulang alatnya, lalu siapkan nilai lagi.', style: TextStyle(color: cs.error))
      else
        const Text('Berikutnya, alat Dapodik menampilkan nilai yang baru dan yang akan diganti. Dapodik belum ditulis sebelum Anda menekan Kirim di jendela itu. '
            'Nilai yang disiapkan berlaku 30 menit.'),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final s = _siap;
    return AlertDialog(
      title: Text('Kirim nilai ${teks(widget.rombel['nama'])} ke Dapodik'),
      content: SizedBox(
        width: 520,
        child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: s == null ? _isiPilih() : _isiSiap(s))),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(s == null ? 'Batal' : 'Tutup')),
        if (s == null)
          FilledButton(onPressed: _pilih.isEmpty ? null : _siapkan, child: Text('Siapkan ${_pilih.length} mapel'))
        else if (_hasil == null && !_menunggu && !_takKunjung)
          FilledButton.icon(onPressed: _bukaAlat, icon: const Icon(Icons.open_in_new_rounded, size: 18), label: const Text('Buka alat Dapodik')),
      ],
    );
  }
}
