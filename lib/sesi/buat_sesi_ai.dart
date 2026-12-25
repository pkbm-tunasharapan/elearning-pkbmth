import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../api.dart';
import '../berkas.dart' show batasAi;
import '../session.dart';
import '../widgets.dart';
import 'isi_sesi.dart';

String? get _t => Sesi.instance.token;

/// Draf Sesi Interaktif lewat AI: otomatis, atau lewat Gemini langsung (salin prompt, tempel hasil) saat otomatis gagal
/// atau kuotanya habis. Menutup layar dengan {isi, periksa}; penyimpanan dilakukan pemanggil.
class BuatSesiAiScreen extends StatefulWidget {
  const BuatSesiAiScreen({super.key, required this.idMapel, required this.item, this.panggil});
  final String idMapel;
  final Map<String, dynamic> item;

  /// Pengganti panggilan server untuk uji.
  final Future<dynamic> Function(String fn, List<dynamic> args)? panggil;

  @override
  State<BuatSesiAiScreen> createState() => _BuatSesiAiScreenState();
}

class _BuatSesiAiScreenState extends State<BuatSesiAiScreen> {
  final _catatan = TextEditingController(), _tempel = TextEditingController();
  Map<String, dynamic>? _status;
  String _proses = '', _galat = '', _prompt = '', _ketSalin = '', _galatTempel = '';

  Future<dynamic> _api(String fn, List<dynamic> args) => widget.panggil != null ? widget.panggil!(fn, args) : Api.instance(fn, args, batasAi);
  String get _idMateri => teks(widget.item['id']);

  @override
  void initState() {
    super.initState();
    _api('waStafAiStatus', [_t]).then((r) {
      if (mounted) setState(() => _status = peta(r));
    }).catchError((_) {});
  }

  @override
  void dispose() {
    _catatan.dispose();
    _tempel.dispose();
    super.dispose();
  }

  /// Draf pertama selalu diperiksa ulang satu kali oleh AI dari sudut pandang siswa. Bila pemeriksaannya gagal, draf pertama tetap dipakai.
  Future<void> _otomatis() async {
    FocusScope.of(context).unfocus();
    setState(() {
      _galat = '';
      _proses = 'AI sedang menyusun draf. Biasanya 1 sampai 3 menit; jangan tutup layar ini.';
    });
    try {
      var h = peta(await _api('waStafSesiDrafAi', [_t, widget.idMapel, _idMateri, {'catatan': _catatan.text}]));
      final galat = periksaIsi(peta(h['isi']));
      if (mounted) {
        setState(() => _proses = 'Draf pertama jadi. AI sedang memeriksanya sebagai siswa...');
        try {
          final u = peta(await _api('waStafSesiDrafAi', [_t, widget.idMapel, _idMateri, {'catatan': _catatan.text, 'isi': h['isi'], 'kurang': [...galat, ...saranIsi(peta(h['isi']))]}]));
          if (periksaIsi(peta(u['isi'])).length <= galat.length) h = u;
        } on ApiException {
          // draf pertama tetap bisa dilengkapi tutor
        }
      }
      if (!mounted) return;
      setState(() => _proses = '');
      Navigator.pop(context, h);
    } on ApiException catch (e) {
      if (mounted) {
        setState(() {
          _proses = '';
          _galat = e.ramah;
        });
      }
    }
  }

  Future<void> _salin() async {
    if (_prompt.isEmpty) {
      final r = await jalankan(context, () => _api('waStafSesiPromptBuat', [_t, widget.idMapel, _idMateri, _catatan.text]), teksProses: 'Menyiapkan prompt...');
      if (!r.ok || !mounted) return;
      setState(() => _prompt = teks(peta(r.data)['prompt']));
    }
    await Clipboard.setData(ClipboardData(text: _prompt));
    if (mounted) setState(() => _ketSalin = 'Prompt tersalin. Tempel di Gemini.');
  }

  Future<void> _pakai() async {
    FocusScope.of(context).unfocus();
    setState(() {
      _galatTempel = '';
      _proses = 'Memeriksa jawaban Gemini...';
    });
    try {
      final h = peta(await _api('waStafSesiTempelProses', [_t, widget.idMapel, _tempel.text]));
      if (!mounted) return;
      setState(() => _proses = '');
      Navigator.pop(context, h);
    } on ApiException catch (e) {
      if (mounted) {
        setState(() {
          _proses = '';
          _galatTempel = e.ramah;
        });
      }
    }
  }

  Widget _kotakGalat(String t) => Padding(
        padding: const EdgeInsets.only(top: 10),
        child: Text(t, style: TextStyle(color: Theme.of(context).colorScheme.error, fontWeight: FontWeight.w600)),
      );

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme, sibuk = _proses.isNotEmpty, siap = _status == null || _status!['siap'] == true;
    return PopScope(
      canPop: !sibuk,
      child: Scaffold(
        appBar: AppBar(title: const Text('Buat draf dengan AI')),
        body: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 720),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text(teks(widget.item['judul']), style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
                const SizedBox(height: 4),
                const Text('AI menyusun keempat langkah dari bacaan sesi ini. Hasilnya berupa draf: periksa dan ubah dulu, baru terbitkan.'),
                const SizedBox(height: 14),
                TextField(
                  controller: _catatan,
                  enabled: !sibuk,
                  maxLength: 500,
                  minLines: 2,
                  maxLines: 4,
                  onChanged: (_) => setState(() {
                    _prompt = ''; // catatan ikut di dalam prompt
                    _ketSalin = '';
                  }),
                  decoration: const InputDecoration(labelText: 'Catatan untuk AI (opsional)', hintText: 'mis. Pakai contoh pertanian; latihannya menyusun urutan.'),
                ),
                const JudulBagian('Otomatis', sub: 'Memakai kuota AI aplikasi.'),
                if (!siap)
                  Text(Sesi.instance.isAdmin
                      ? 'Fitur AI belum diaktifkan. Isi kunci Gemini di menu "Pengaturan AI", atau pakai "Lewat Gemini langsung" di bawah.'
                      : 'Pembuatan otomatis belum tersedia. Hubungi admin, atau pakai "Lewat Gemini langsung" di bawah.')
                else
                  FilledButton.icon(
                    style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
                    onPressed: sibuk ? null : _otomatis,
                    icon: const Icon(Icons.auto_awesome_rounded),
                    label: Text(_galat.isEmpty ? 'Buat otomatis' : 'Coba lagi'),
                  ),
                if (_galat.isNotEmpty) _kotakGalat('$_galat Anda juga bisa melanjutkan lewat Gemini langsung di bawah.'),
                if (sibuk) ...[const SizedBox(height: 12), const LinearProgressIndicator(), const SizedBox(height: 6), Text(_proses)],
                const SizedBox(height: 12),
                const JudulBagian('Lewat Gemini langsung', sub: 'Tanpa kuota aplikasi. Pakai cara ini saat otomatis gagal.'),
                const Text('1. Salin prompt. Bacaan sesi sudah ada di dalamnya, jadi tidak ada file yang perlu dilampirkan.'),
                const SizedBox(height: 8),
                Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
                  OutlinedButton.icon(onPressed: sibuk ? null : _salin, icon: const Icon(Icons.copy_rounded, size: 18), label: const Text('Salin prompt')),
                  if (_ketSalin.isNotEmpty) Text(_ketSalin, style: TextStyle(fontSize: 13, color: cs.onSurfaceVariant)),
                ]),
                const SizedBox(height: 12),
                const Text('2. Buka Gemini, tempel prompt di percakapan baru, lalu kirim. Sesudah selesai, salin jawabannya.'),
                const SizedBox(height: 8),
                Align(
                  alignment: Alignment.centerLeft,
                  child: OutlinedButton.icon(
                    onPressed: () => launchUrl(Uri.parse('https://gemini.google.com/app'), mode: LaunchMode.externalApplication),
                    icon: const Icon(Icons.open_in_new_rounded, size: 18),
                    label: const Text('Buka Gemini'),
                  ),
                ),
                const SizedBox(height: 12),
                const Text('3. Tempel jawabannya di sini.'),
                const SizedBox(height: 8),
                TextField(
                  key: const ValueKey('tempel'),
                  controller: _tempel,
                  enabled: !sibuk,
                  minLines: 4,
                  maxLines: 10,
                  onChanged: (_) => setState(() {}),
                  style: const TextStyle(fontSize: 12.5, fontFamily: 'monospace'),
                  decoration: const InputDecoration(hintText: 'Tempel jawaban Gemini'),
                ),
                if (_galatTempel.isNotEmpty) _kotakGalat(_galatTempel),
                const SizedBox(height: 10),
                Align(alignment: Alignment.centerLeft, child: FilledButton(onPressed: sibuk || _tempel.text.trim().isEmpty ? null : _pakai, child: const Text('Pakai hasil ini'))),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}
