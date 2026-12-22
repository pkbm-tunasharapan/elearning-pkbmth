import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../api.dart';
import '../session.dart';
import '../widgets.dart';
import '../unduh/unduh_stub.dart' if (dart.library.js_interop) '../unduh/unduh_web.dart';

String? get _t => Sesi.instance.token;

String _mb(num b) => b >= 1073741824 ? '${(b / 1073741824).toStringAsFixed(2)} GB' : '${(b / 1048576).toStringAsFixed(1)} MB';

/// v1.167.0: unduh berkas terbesar Drive lembaga ke disk lokal, lalu hapus permanen dari Drive (hanya aplikasi desktop).
class ArsipDriveScreen extends StatefulWidget {
  const ArsipDriveScreen({super.key});

  @override
  State<ArsipDriveScreen> createState() => _ArsipDriveScreenState();
}

class _ArsipDriveScreenState extends State<ArsipDriveScreen> {
  Map<String, dynamic>? _d;
  String? _galat;
  final Set<String> _pilih = {};
  String _proses = '';

  @override
  void initState() {
    super.initState();
    _muat();
  }

  Future<void> _muat() async {
    setState(() { _d = null; _galat = null; _pilih.clear(); });
    try {
      final r = peta(await Api.instance('waAdminDriveBesar', [_t], const Duration(minutes: 2)));
      if (mounted) setState(() => _d = r);
    } catch (e) {
      if (mounted) setState(() => _galat = '$e');
    }
  }

  Future<void> _jalankan() async {
    // web: berkas diunduh browser ke folder Unduhan; aplikasi: pilih folder
    final dir = kIsWeb ? 'folder Unduhan browser' : await FilePicker.platform.getDirectoryPath(dialogTitle: 'Pilih folder tujuan arsip');
    if (dir == null || !mounted) return;
    final berkas = daftar(_d?['berkas']).map(peta).where((b) => _pilih.contains(teks(b['id']))).toList();
    final total = berkas.fold<num>(0, (a, b) => a + angka(b['ukuran']));
    if (!await konfirmasi(context, 'Unduh lalu hapus permanen?',
        '${berkas.length} berkas (${_mb(total)}) diunduh ke:\n$dir\n\nSetiap berkas dihapus PERMANEN dari Drive setelah terunduh utuh${kIsWeb ? ' (pastikan browser tidak menanyakan lokasi simpan/memblokir unduhan ganda)' : ''}. Berkas yang dihapus tidak bisa dipulihkan dari Drive.',
        ya: 'Unduh & hapus')) {
      return;
    }
    var ok = 0;
    final gagal = <String>[];
    for (var i = 0; i < berkas.length; i++) {
      final b = berkas[i];
      final nama = teks(b['nama']);
      try {
        var mulai = 0;
        IOSink? out;
        File? f;
        final web = BytesBuilder(copy: false);
        var namaAkhir = nama;
        while (true) {
          if (mounted) setState(() => _proses = '${i + 1}/${berkas.length} · $nama · ${_mb(mulai)}');
          final p = peta(await Api.instance('waAdminDriveUnduh', [_t, teks(b['id']), mulai], const Duration(minutes: 4)));
          if (mulai == 0) namaAkhir = teks(p['nama'], nama).replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
          if (!kIsWeb && out == null) {
            f = File('$dir${Platform.pathSeparator}${teks(b['id']).substring(0, 6)}_$namaAkhir');
            out = f.openWrite();
          }
          final isi = base64Decode(teks(p['b64']));
          if (kIsWeb) {
            web.add(isi);
          } else {
            out!.add(isi);
          }
          mulai += isi.length;
          if (p['selesai'] == true) break;
        }
        int ukuran;
        if (kIsWeb) {
          ukuran = web.length;
          await unduhBerkasWeb(web.takeBytes(), namaAkhir, 'application/octet-stream');
          await Future<void>.delayed(const Duration(seconds: 2));   // beri waktu browser menyimpan
        } else {
          await out!.close();
          ukuran = await f!.length();
        }
        await Api.instance('waAdminDriveHapus', [_t, teks(b['id']), ukuran], const Duration(minutes: 1));
        ok++;
      } catch (e) {
        gagal.add('$nama: $e');
      }
    }
    if (!mounted) return;
    setState(() => _proses = '');
    await showDialog<void>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('$ok berkas diarsipkan'),
        content: SingleChildScrollView(child: Text(gagal.isEmpty ? 'Semua berkas tersimpan di $dir dan sudah dihapus dari Drive.' : 'Gagal (tidak dihapus dari Drive):\n• ${gagal.join('\n• ')}')),
        actions: [FilledButton(onPressed: () => Navigator.pop(c), child: const Text('Tutup'))],
      ),
    );
    _muat();
  }

  Future<void> _kosongkanSampah() async {
    if (!await konfirmasi(context, 'Kosongkan Sampah Drive?', 'Semua berkas di Sampah Drive akun lembaga dihapus permanen.', ya: 'Kosongkan')) return;
    if (!mounted) return;
    final r = await jalankan(context, () => Api.instance('waAdminDriveKosongkanSampah', [_t], const Duration(minutes: 2)), teksProses: 'Mengosongkan sampah...');
    if (r.ok) _muat();
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final k = peta(_d?['kuota']);
    final batas = angka(k['batas']), pakai = angka(k['terpakai']);
    final berkas = daftar(_d?['berkas']).map(peta).toList();
    return Scaffold(
      appBar: AppBar(title: const Text('Arsip Drive'), actions: [IconButton(onPressed: _proses.isEmpty ? _muat : null, icon: const Icon(Icons.refresh_rounded))]),
      body: _galat != null
              ? Kosong(pesan: _galat!)
              : _d == null
                  ? const Center(child: CircularProgressIndicator())
                  : Column(children: [
                      Card(
                        margin: const EdgeInsets.all(12),
                        child: ListTile(
                          leading: Icon(Icons.cloud_outlined, color: batas > 0 && pakai >= batas ? cs.error : cs.primary),
                          title: Text('Terpakai ${_mb(pakai)} dari ${batas > 0 ? _mb(batas) : '-'}'),
                          subtitle: Text('Di Sampah: ${_mb(angka(k['sampah']))}. Berkas bertanda merah masih dipakai aplikasi dan tidak bisa dipilih.'),
                          trailing: TextButton(onPressed: _proses.isEmpty ? _kosongkanSampah : null, child: const Text('Kosongkan sampah')),
                        ),
                      ),
                      if (_proses.isNotEmpty) Padding(padding: const EdgeInsets.all(8), child: Row(children: [const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)), const SizedBox(width: 10), Expanded(child: Text(_proses))])),
                      Builder(builder: (_) {
                        // v1.167.2: centang semua berkas yang boleh diarsipkan
                        final boleh = berkas.where((b) => teks(b['dipakai']).isEmpty).map((b) => teks(b['id'])).toList();
                        final semua = boleh.isNotEmpty && boleh.every(_pilih.contains);
                        final dipilih = berkas.where((b) => _pilih.contains(teks(b['id']))).fold<num>(0, (a, b) => a + angka(b['ukuran']));
                        return CheckboxListTile(
                          controlAffinity: ListTileControlAffinity.leading,
                          value: semua,
                          onChanged: boleh.isEmpty || _proses.isNotEmpty ? null : (v) => setState(() => v == true ? _pilih.addAll(boleh) : _pilih.clear()),
                          title: const Text('Centang semua', style: TextStyle(fontWeight: FontWeight.w700)),
                          subtitle: Text('${_pilih.length} dipilih · ${_mb(dipilih)}'),
                        );
                      }),
                      const Divider(height: 1),
                      Expanded(
                        child: ListView(children: [
                          for (final b in berkas)
                            CheckboxListTile(
                              value: _pilih.contains(teks(b['id'])),
                              onChanged: teks(b['dipakai']).isNotEmpty || _proses.isNotEmpty
                                  ? null
                                  : (v) => setState(() => v == true ? _pilih.add(teks(b['id'])) : _pilih.remove(teks(b['id']))),
                              title: Text(teks(b['nama']), maxLines: 1, overflow: TextOverflow.ellipsis),
                              subtitle: Text('${_mb(angka(b['ukuran']))} · ${teks(b['ubah'])}${teks(b['dipakai']).isEmpty ? '' : ' · ${teks(b['dipakai'])}'}',
                                  style: TextStyle(color: teks(b['dipakai']).isEmpty ? null : cs.error)),
                            ),
                        ]),
                      ),
                    ]),
      floatingActionButton: _pilih.isEmpty || _proses.isNotEmpty
          ? null
          : FloatingActionButton.extended(onPressed: _jalankan, icon: const Icon(Icons.download_rounded), label: Text('Unduh & hapus (${_pilih.length})')),
    );
  }
}
