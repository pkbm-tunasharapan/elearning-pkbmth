import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../api.dart';
import '../berkas.dart';
import '../session.dart';
import '../widgets.dart';
import 'nilai_siswa.dart';

String? get _t => Sesi.instance.token;

/// v1.98.0: templat nilai diskusi per rombel x mapel (hanya tutor pengampu).
/// Berisi daftar siswa rombel + satu kolom per diskusi pada sesi berjalan / sudah lewat ("Sesi N · Smt S").
class DiskusiTemplatScreen extends StatefulWidget {
  const DiskusiTemplatScreen({super.key});

  @override
  State<DiskusiTemplatScreen> createState() => _DiskusiTemplatScreenState();
}

class _DiskusiTemplatScreenState extends State<DiskusiTemplatScreen> {
  String _rombel = '';

  Future<void> _unduh(Map<String, dynamic> k) async {
    final r = await jalankan(context, () async => peta(await Api.instance('waStafDiskusiTemplatUnduh', [_t, teks(k['idMapel'])], const Duration(minutes: 2))), teksProses: 'Menyiapkan templat...');
    if (!r.ok || r.data == null || !mounted) return;
    await bagikanXlsx(context, base64Decode(teks(r.data!['b64'])), teks(r.data!['nama'], 'Nilai_Diskusi.xlsx'));
  }

  /// v1.145.0: templat semua mapel rombel ini sekaligus (.zip, satu .xlsx per mapel; unggah tetap per mapel).
  Future<void> _unduhRombel(String idRombel, String namaRombel) async {
    final r = await jalankan(context, () async => peta(await Api.instance('waStafDiskusiTemplatUnduhRombel', [_t, idRombel], const Duration(minutes: 5))),
        teksProses: 'Menyiapkan templat semua mapel $namaRombel...');
    if (!r.ok || r.data == null || !mounted) return;
    await bagikanZip(context, base64Decode(teks(r.data!['b64'])), teks(r.data!['nama'], 'Nilai_Diskusi_$namaRombel.zip'));
    if (!mounted) return;
    final lewat = daftar(r.data!['lewat']).map(teks).toList();
    kabar(
        context,
        '${teks(r.data!['mapel'])} templat mapel diunduh dalam satu .zip. Ekstrak dulu, lalu unggah per mapel.'
        '${lewat.isEmpty ? '' : ' Belum ada diskusi berjalan/lewat: ${lewat.join(', ')}.'}');
  }

  Future<void> _unggah(Map<String, dynamic> k) async {
    final f = await FilePicker.platform.pickFiles(type: FileType.custom, allowedExtensions: const ['xlsx'], withData: true);
    if (f == null || f.files.isEmpty || !mounted) return;
    final x = f.files.first;
    if (x.size > 4 * 1048576) {
      kabar(context, 'File terlalu besar (maksimal 4 MB).', galat: true);
      return;
    }
    final Uint8List b = x.bytes ?? (x.path != null ? await File(x.path!).readAsBytes() : Uint8List(0));
    if (!mounted) return;
    if (b.isEmpty) {
      kabar(context, 'File tidak bisa dibaca.', galat: true);
      return;
    }
    final h = await jalankan(context, () async => peta(await Api.instance('waStafDiskusiTemplatPratinjau', [_t, teks(k['idMapel']), base64Encode(b)], const Duration(minutes: 3))),
        teksProses: 'Memeriksa file...');
    if (!h.ok || h.data == null || !mounted) return;
    final p = h.data!;
    final ubah = daftar(p['ubah']).map(peta).toList();
    final ditolak = daftar(p['ditolak']).map(teks).toList();
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(ubah.isEmpty ? 'Tidak ada nilai yang berubah' : 'Simpan ${ubah.length} nilai diskusi?'),
        content: SizedBox(
          width: double.maxFinite,
          child: ListView(shrinkWrap: true, children: [
            Text('${teks(p['mapel'])} · ${teks(p['rombel'])}', style: const TextStyle(fontWeight: FontWeight.w700)),
            const SizedBox(height: 6),
            Text('${angka(p['timpa'])} mengganti nilai lama · ${angka(p['barisBaru'])} siswa belum menjawab di aplikasi (dicatat dari diskusi tatap muka) · '
                '${angka(p['sama'])} sama · ${angka(p['kosong'])} kosong.'),
            const SizedBox(height: 8),
            for (final u in ubah)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Row(children: [
                  Expanded(child: Text('${teks(u['nama'])} · ${teks(u['label'])}', maxLines: 1, overflow: TextOverflow.ellipsis)),
                  Text(teks(u['lama']).isEmpty ? '–' : teks(u['lama'])),
                  const Icon(Icons.arrow_right_alt_rounded, size: 18),
                  Text(teks(u['baru']), style: const TextStyle(fontWeight: FontWeight.w800)),
                ]),
              ),
            if (ditolak.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text('Tidak disimpan (${ditolak.length}):', style: TextStyle(color: Theme.of(c).colorScheme.error, fontWeight: FontWeight.w700)),
              for (final t in ditolak) Text('• $t', style: const TextStyle(fontSize: 12.5)),
            ],
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(ubah.isEmpty ? 'Tutup' : 'Batal')),
          if (ubah.isNotEmpty) FilledButton(onPressed: () => Navigator.pop(c, true), child: Text('Simpan ${ubah.length} nilai')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final s = await jalankan(context, () async => peta(await Api.instance('waStafDiskusiTemplatTerapkan', [_t, teks(k['idMapel']), teks(p['kunci'])], const Duration(minutes: 3))),
        teksProses: 'Menyimpan nilai diskusi...');
    if (!s.ok || s.data == null || !mounted) return;
    kabar(context, '${angka(s.data!['tersimpan'])} nilai diskusi tersimpan.');
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Templat Nilai Diskusi')),
      body: Muatan<Map<String, dynamic>>(
        muat: () async => peta(await Api.instance('waStafDiskusiTemplatKelas', [_t], const Duration(seconds: 90))),
        bangun: (context, d, segarkan) {
          final kelas = daftar(d['kelas']).map(peta).toList();
          if (kelas.isEmpty) return const Kosong(pesan: 'Tidak ada mapel yang Anda ampu untuk dinilai.');
          final rombel = <String, String>{};
          for (final k in kelas) {
            rombel[teks(k['idRombel'])] = teks(k['namaRombel']);
          }
          final pilih = _rombel.isEmpty || !rombel.containsKey(_rombel) ? rombel.keys.first : _rombel;
          final mapel = kelas.where((k) => teks(k['idRombel']) == pilih).toList();
          return ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 32), children: [
            Card(
              color: Theme.of(context).colorScheme.primaryContainer,
              child: const Padding(
                padding: EdgeInsets.all(14),
                child: Text('Pilih rombel, lalu unduh templat per mapel atau semua mapel sekaligus (.zip). Templat sudah berisi daftar siswa dan satu kolom per diskusi '
                    '(Sesi · Semester) yang sedang berjalan atau sudah lewat. Isi nilai 0–100, lalu unggah kembali. '
                    'Siswa yang belum menjawab di aplikasi tetap bisa dinilai (dicatat sebagai diskusi tatap muka).'),
              ),
            ),
            const SizedBox(height: 8),
            DropdownButtonFormField<String>(
              isExpanded: true,
              initialValue: pilih,
              decoration: const InputDecoration(labelText: 'Rombel', isDense: true),
              items: [
                for (final e in (rombel.entries.toList()..sort((a, b) => a.value.compareTo(b.value)))) DropdownMenuItem(value: e.key, child: Text(e.value)),
              ],
              onChanged: (v) => setState(() => _rombel = v ?? ''),
            ),
            if (mapel.length > 1) ...[
              const SizedBox(height: 8),
              FilledButton.tonalIcon(
                onPressed: () => _unduhRombel(pilih, rombel[pilih]!),
                icon: const Icon(Icons.folder_zip_outlined),
                label: Text('Unduh templat semua mapel ${rombel[pilih]} (${mapel.length} mapel, .zip)'),
              ),
            ],
            // v1.150.0: templat per siswa (1 siswa x banyak mapel)
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => NilaiPerSiswaScreen(jenis: FormatSiswa.diskusi, idRombel: pilih, namaRombel: rombel[pilih]!))),
              icon: const Icon(Icons.person_outline_rounded),
              label: Text('Templat per siswa ${rombel[pilih]} (unduh / unggah)'),
            ),
            const SizedBox(height: 8),
            for (final k in mapel)
              Card(
                margin: const EdgeInsets.symmetric(vertical: 4),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(teks(k['namaMapel']), style: const TextStyle(fontWeight: FontWeight.w700)),
                    const SizedBox(height: 6),
                    Wrap(spacing: 8, runSpacing: 8, children: [
                      OutlinedButton.icon(onPressed: () => _unduh(k), icon: const Icon(Icons.download_rounded), label: const Text('Unduh templat')),
                      FilledButton.icon(onPressed: () => _unggah(k), icon: const Icon(Icons.upload_file_rounded), label: const Text('Unggah nilai')),
                    ]),
                  ]),
                ),
              ),
          ]);
        },
      ),
    );
  }
}
