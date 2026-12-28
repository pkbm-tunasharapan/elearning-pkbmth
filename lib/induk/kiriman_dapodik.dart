import 'package:flutter/foundation.dart' show defaultTargetPlatform, kIsWeb, TargetPlatform;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../api.dart';
import '../config.dart';
import '../session.dart';
import '../widgets.dart';

/// Kiriman terakhir dari alat Tarik-Dapodik di komputer Dapodik (server: DapodikKirim.gs).
/// Kiriman hanya tersimpan; data induk baru berubah setelah admin menekan Terapkan di Impor Dapodik.
class KartuKirimanDapodik extends StatefulWidget {
  const KartuKirimanDapodik({super.key, required this.onPakai, this.aturKunci = false});

  final VoidCallback onPakai;

  /// Tampilkan pembuatan & pencabutan kunci pengiriman (menu Impor Dapodik).
  final bool aturKunci;

  @override
  State<KartuKirimanDapodik> createState() => _KartuKirimanDapodikState();
}

class _KartuKirimanDapodikState extends State<KartuKirimanDapodik> {
  Map<String, dynamic>? _d;
  String _galat = '';
  bool _menunggu = false, _takKunjung = false;
  int _urut = 0;

  /// Tombol tarik hanya berguna di web pada komputer Windows (tempat Dapodik terpasang).
  static bool get _komputer => kIsWeb && defaultTargetPlatform == TargetPlatform.windows;

  @override
  void initState() {
    super.initState();
    _muat();
  }

  /// Membuka alat lewat tautan thecourse-dapodik: (tool/dapodik/pasang.ps1), lalu menunggu kirimannya sampai di server.
  Future<void> _tarik() async {
    final no = ++_urut, sebelum = teks(_d?['waktu']);
    setState(() {
      _menunggu = true;
      _takKunjung = false;
    });
    try {
      // dipanggil sebelum jeda apa pun, supaya browser menganggapnya hasil klik
      await launchUrl(Uri.parse('thecourse-dapodik://tarik'), webOnlyWindowName: '_self');
    } catch (_) {}
    final batas = DateTime.now().add(const Duration(minutes: 3));
    while (DateTime.now().isBefore(batas)) {
      await Future<void>.delayed(const Duration(seconds: 6));
      if (!mounted || no != _urut) return;
      await _muat();
      if (!mounted || no != _urut) return;
      final waktu = teks(_d?['waktu']);
      if (waktu.isNotEmpty && waktu != sebelum) {
        setState(() => _menunggu = false);
        kabar(context, 'Kiriman baru dari Dapodik diterima.');
        widget.onPakai();
        return;
      }
    }
    setState(() {
      _menunggu = false;
      _takKunjung = true;
    });
  }

  void _batalTunggu() {
    _urut++;
    setState(() => _menunggu = false);
  }

  Future<void> _unduhAlat() => launchUrl(Uri.base.resolve('alat-dapodik.zip?v=$kVersi'), webOnlyWindowName: '_blank');

  Future<void> _muat() async {
    try {
      final d = peta(await Api.instance('waAdminDapodikTerkirim', [Sesi.instance.token]));
      if (mounted) {
        setState(() {
          _d = d;
          _galat = '';
        });
      }
    } catch (e) {
      if (mounted) setState(() => _galat = e is ApiException ? e.ramah : 'Kiriman Dapodik tidak bisa dimuat.');
    }
  }

  Future<void> _buatKunci() async {
    if (_d?['kunciAktif'] == true &&
        !await konfirmasi(context, 'Buat kunci baru?', 'Kunci yang sekarang langsung tidak berlaku. Komputer Dapodik harus diisi kunci baru.', ya: 'Buat')) {
      return;
    }
    if (!mounted) return;
    final h = await jalankan(context, () async => peta(await Api.instance('waAdminDapodikKunciBuat', [Sesi.instance.token])), teksProses: 'Membuat kunci...');
    if (!h.ok || !mounted) return;
    final kunci = teks(h.data!['kunci']);
    setState(() => _d = {...h.data!}..remove('kunci'));
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (c) => AlertDialog(
        title: const Text('Kunci pengiriman Dapodik'),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('Kunci ini hanya tampil sekali. Di komputer Dapodik, tempel kunci ini saat diminta alat Dapodik. '
                'Kunci hanya bisa mengirim data Dapodik dan mengambil nilai yang baru Anda siapkan untuk Dapodik, tidak bisa mengubah data lain.'),
            const SizedBox(height: 12),
            SelectableText(kunci, style: const TextStyle(fontFamily: 'monospace', fontSize: 13)),
          ]),
        ),
        actions: [
          TextButton.icon(
            onPressed: () {
              Clipboard.setData(ClipboardData(text: kunci));
              kabar(c, 'Kunci disalin.');
            },
            icon: const Icon(Icons.copy_rounded, size: 18),
            label: const Text('Salin'),
          ),
          FilledButton(onPressed: () => Navigator.pop(c), child: const Text('Selesai')),
        ],
      ),
    );
  }

  Future<void> _cabut() async {
    if (!await konfirmasi(context, 'Cabut kunci pengiriman?', 'Komputer Dapodik tidak bisa mengirim lagi dan kiriman terakhir dibuang. Data induk tidak berubah.', ya: 'Cabut')) return;
    if (!mounted) return;
    final h = await jalankan(context, () async => peta(await Api.instance('waAdminDapodikKunciCabut', [Sesi.instance.token])), teksProses: 'Mencabut kunci...');
    if (!h.ok || !mounted) return;
    setState(() => _d = h.data);
    final sisa = teks(h.data!['gagalBuang']);
    if (sisa.isEmpty) {
      kabar(context, 'Kunci dicabut dan kiriman terakhir dibuang.');
    } else {
      kabar(context, 'Kunci dicabut, tetapi berkas "$sisa" di Google Drive perlu dihapus sendiri.', galat: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final d = _d;
    final ada = d?['ada'] == true, kunci = d?['kunciAktif'] == true;
    final String isi;
    if (d == null) {
      isi = _galat.isEmpty ? 'Memeriksa kiriman...' : _galat;
    } else if (ada) {
      isi = '${angka(d['jumlah'])} peserta didik, diterima ${teks(d['waktu'])}'
          '${angka(d['mapelRombel']) > 0 ? '. Mapel ${angka(d['mapelRombel'])} rombel, diterima ${teks(d['mapelWaktu'])}' : ''}';
    } else if (kunci) {
      isi = 'Belum ada kiriman. Tarik data dari komputer Dapodik.';
    } else {
      isi = widget.aturKunci
          ? 'Belum diaktifkan. Buat kunci pengiriman, lalu tempel di alat Dapodik.'
          : 'Belum diaktifkan. Buat kunci pengiriman di menu Impor Dapodik.';
    }
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            const Expanded(child: Text('Kiriman dari komputer Dapodik', style: TextStyle(fontWeight: FontWeight.w800))),
            IconButton(tooltip: 'Periksa lagi', onPressed: _muat, icon: const Icon(Icons.refresh_rounded)),
          ]),
          Text(isi, style: TextStyle(color: cs.onSurfaceVariant)),
          if (d != null && _galat.isNotEmpty) Text(_galat, style: TextStyle(color: cs.error, fontSize: 12.5)),
          const SizedBox(height: 8),
          Wrap(spacing: 8, runSpacing: 4, children: [
            if (_komputer && kunci && !_menunggu)
              FilledButton.icon(onPressed: _tarik, icon: const Icon(Icons.sync_rounded), label: const Text('Tarik dari Dapodik')),
            if (ada && !_menunggu)
              OutlinedButton.icon(onPressed: widget.onPakai, icon: const Icon(Icons.cloud_done_outlined), label: const Text('Pakai kiriman terakhir')),
            if (_komputer && kunci && !_menunggu)
              TextButton.icon(onPressed: _unduhAlat, icon: const Icon(Icons.download_rounded, size: 18), label: const Text('Unduh alat')),
            if (d != null && widget.aturKunci) ...[
              TextButton.icon(onPressed: _buatKunci, icon: const Icon(Icons.key_rounded, size: 18), label: Text(kunci ? 'Ganti kunci' : 'Buat kunci')),
              if (kunci || ada) TextButton.icon(onPressed: _cabut, icon: const Icon(Icons.key_off_rounded, size: 18), label: const Text('Cabut')),
            ],
          ]),
          if (_menunggu)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const LinearProgressIndicator(),
                const SizedBox(height: 6),
                const Text('Bila browser bertanya, izinkan membuka alat Dapodik (Windows PowerShell). Menunggu kiriman...'),
                TextButton(onPressed: _batalTunggu, child: const Text('Berhenti menunggu')),
              ]),
            ),
          if (_takKunjung)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                'Kiriman belum diterima. Bila jendela alat menampilkan GAGAL, ikuti pesannya. Bila tidak ada jendela yang terbuka, alat belum terpasang di komputer ini: '
                'tekan Unduh alat, ekstrak ZIP-nya di komputer Dapodik, lalu klik dua kali Pasang-Alat-Dapodik.wsf (cukup sekali).',
                style: TextStyle(color: cs.error, fontSize: 12.5),
              ),
            ),
          if (widget.aturKunci && kunci)
            Text('Kunci dibuat ${teks(d?['kunciDibuat'])} oleh ${teks(d?['kunciOleh'], '-')}', style: TextStyle(color: cs.onSurfaceVariant, fontSize: 12)),
        ]),
      ),
    );
  }
}
