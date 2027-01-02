import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../api.dart';
import '../session.dart';
import '../widgets.dart';

/// Kekurangan isian data diri; null = sudah bisa disimpan.
String? galatDataDiri(String nik, String alamat) {
  if (nik.length != 16 || RegExp(r'^(\d)\1+$').hasMatch(nik)) return 'NIK harus 16 angka sesuai KTP.';
  if (alamat.trim().replaceAll(RegExp(r'\s+'), ' ').length < 10) return 'Tulis alamat lengkap sesuai KTP.';
  return null;
}

/// NIK dan alamat tutor (Data Induk). [wajib]: satu-satunya layar sampai diisi.
class DataDiriScreen extends StatefulWidget {
  const DataDiriScreen({super.key, this.wajib = false});
  final bool wajib;

  @override
  State<DataDiriScreen> createState() => _DataDiriScreenState();
}

class _DataDiriScreenState extends State<DataDiriScreen> {
  final _nik = TextEditingController(), _alamat = TextEditingController();
  bool _siap = false;
  String _galat = '';

  @override
  void initState() {
    super.initState();
    _muat();
  }

  @override
  void dispose() {
    _nik.dispose();
    _alamat.dispose();
    super.dispose();
  }

  Future<void> _muat() async {
    setState(() => _galat = '');
    try {
      final r = peta(await Api.instance('waStafDataDiri', [Sesi.instance.token], const Duration(minutes: 2)));
      if (!mounted) return;
      _nik.text = teks(r['nik']);
      _alamat.text = teks(r['alamat']);
      setState(() => _siap = true);
      Sesi.instance.aturDataDiriWajib(r['wajib'] == true);
    } on ApiException catch (e) {
      if (mounted) setState(() => _galat = e.ramah);
    }
  }

  Future<void> _simpan() async {
    final isi = {'nik': _nik.text.trim(), 'alamat': _alamat.text.trim()};
    final r = await jalankan(context, () async => peta(await Api.instance('waStafDataDiriSimpan', [Sesi.instance.token, isi], const Duration(minutes: 2))), teksProses: 'Menyimpan data diri...');
    if (!mounted || !r.ok || r.data == null) return;
    kabar(context, 'NIK dan alamat tersimpan.');
    if (!widget.wajib) Navigator.of(context).pop();
    Sesi.instance.aturDataDiriWajib(r.data!['wajib'] == true);
  }

  @override
  Widget build(BuildContext context) {
    final kurang = galatDataDiri(_nik.text.trim(), _alamat.text);
    return Scaffold(
      appBar: AppBar(title: const Text('NIK dan Alamat'), actions: [
        if (widget.wajib) TextButton(onPressed: () => Sesi.instance.keluar(), child: const Text('Keluar akun')),
      ]),
      body: !_siap
          ? (_galat.isEmpty ? const Center(child: CircularProgressIndicator()) : PesanGalat(pesan: _galat, ulangi: _muat))
          : ListView(padding: const EdgeInsets.all(16), children: [
              Text(widget.wajib
                  ? 'Isi NIK dan alamat Anda untuk melanjutkan. Menu lain terbuka lagi setelah disimpan.'
                  : 'Dipakai untuk kontrak kerja, SK Pengangkatan, dan Surat Tugas. Kontrak yang sudah disetujui tidak berubah.'),
              const SizedBox(height: 16),
              TextField(
                controller: _nik,
                keyboardType: TextInputType.number,
                maxLength: 16,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                decoration: const InputDecoration(labelText: 'NIK (16 angka)', border: OutlineInputBorder()),
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _alamat,
                minLines: 2,
                maxLines: 4,
                maxLength: 300,
                decoration: const InputDecoration(labelText: 'Alamat lengkap', hintText: 'Jalan/blok, RT/RW, desa, kecamatan, kabupaten', border: OutlineInputBorder()),
                onChanged: (_) => setState(() {}),
              ),
              if (kurang != null) Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(kurang)),
              FilledButton.icon(
                style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
                onPressed: kurang == null ? _simpan : null,
                icon: const Icon(Icons.save_outlined),
                label: const Text('Simpan'),
              ),
            ]),
    );
  }
}
