import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../api.dart';
import '../berkas.dart';
import '../session.dart';
import '../widgets.dart';

String? get _t => Sesi.instance.token;

/// Tutor online semester berjalan lewat Excel (v1.73.0).
Future<void> unduhTemplatPengampu(BuildContext context) async {
  final r = await jalankan(context, () async => peta(await Api.instance('waStafPengampuTemplat', [_t], const Duration(minutes: 3))), teksProses: 'Menyiapkan templat...');
  if (!r.ok || r.data == null || !context.mounted) return;
  await bagikanXlsx(context, base64Decode(teks(r.data!['b64'])), teks(r.data!['nama'], 'Templat_Penugasan_Online.xlsx'));
}

/// true bila ada yang tersimpan.
Future<bool> unggahPengampu(BuildContext context) async {
  final f = await FilePicker.platform.pickFiles(type: FileType.custom, allowedExtensions: const ['xlsx'], withData: true);
  if (f == null || f.files.isEmpty || !context.mounted) return false;
  final x = f.files.first;
  if (x.size > 4 * 1048576) {
    kabar(context, 'File terlalu besar (maksimal 4 MB).', galat: true);
    return false;
  }
  final Uint8List b = x.bytes ?? (x.path != null ? await File(x.path!).readAsBytes() : Uint8List(0));
  if (!context.mounted) return false;
  final h = await jalankan(context, () async => peta(await Api.instance('waStafPengampuImporPratinjau', [_t, {'b64': base64Encode(b)}], const Duration(minutes: 3))),
      teksProses: 'Memeriksa berkas...');
  if (!h.ok || h.data == null || !context.mounted) return false;
  final ok = await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => _PratinjauPengampu(p: h.data!)));
  if (ok != true || !context.mounted) return false;
  final s = await jalankan(context, () async => peta(await Api.instance('waStafPengampuImporTerapkan', [_t, teks(h.data!['kunci'])], const Duration(minutes: 3))),
      teksProses: 'Menyimpan penugasan...');
  if (!s.ok || !context.mounted) return false;
  final tanpa = daftar(s.data!['tanpaAkun']).map((e) => teks(e)).toList();
  kabar(context, '${angka(s.data!['diubah'])} penugasan diperbarui.${tanpa.isEmpty ? '' : ' Belum punya akun Tutor: ${tanpa.join(', ')}.'}');
  return true;
}

class _PratinjauPengampu extends StatelessWidget {
  const _PratinjauPengampu({required this.p});
  final Map<String, dynamic> p;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final j = peta(p['jumlah']);
    final item = daftar(p['item']).map(peta).toList();
    final galat = daftar(p['galat']).map(peta).toList();
    return Scaffold(
      appBar: AppBar(title: const Text('Pratinjau penugasan online')),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 100), children: [
        Card(
          color: galat.isEmpty ? cs.primaryContainer : cs.errorContainer,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Text('${angka(j['siap'])} kelas berubah · ${angka(j['sama'])} tetap · ${angka(j['galat'])} baris bermasalah (dilewati)',
                style: const TextStyle(fontWeight: FontWeight.w700)),
          ),
        ),
        if (galat.isNotEmpty) ...[
          JudulBagian('Baris bermasalah'),
          Card(
            child: Column(children: [
              for (final g in galat)
                ListTile(dense: true, leading: Icon(Icons.error_outline_rounded, color: cs.error), title: Text('Baris ${angka(g['baris'])}'), subtitle: Text(teks(g['alasan']))),
            ]),
          ),
        ],
        if (item.isNotEmpty) ...[
          JudulBagian('Akan diubah', sub: '${item.length} kelas'),
          Card(
            child: Column(children: [
              for (final x in item)
                ListTile(
                  dense: true,
                  leading: const Icon(Icons.swap_horiz_rounded, color: Colors.green),
                  title: Text('${teks(x['namaMapel'])} · ${teks(x['namaRombel'])} · ${teks(x['namaUnit'])}'),
                  subtitle: Text('${teks(x['lama'], 'kosong')} → ${teks(x['baru'], 'kosong')}'),
                ),
            ]),
          ),
        ],
      ]),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: FilledButton.icon(
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
            onPressed: item.isEmpty ? null : () => Navigator.pop(context, true),
            icon: const Icon(Icons.save_rounded),
            label: Text(item.isEmpty ? 'Tidak ada perubahan' : 'Simpan ${item.length} perubahan'),
          ),
        ),
      ),
    );
  }
}
