import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../api.dart';
import '../berkas.dart';
import '../honor/honor.dart' show rp;
import '../session.dart';
import '../widgets.dart';

String? get _t => Sesi.instance.token;

/// v1.98.2: unduh templat tagihan siswa (.xlsx). d = data layar Tagihan (rombel, kategori).
Future<void> unduhTemplatTagihan(BuildContext context, Map<String, dynamic> d) async {
  final rombel = daftar(d['rombel']).map(peta).toList();
  final kategori = daftar(d['kategori']).map(peta).toList();
  var idRombel = '';
  String? kat;
  final nama = TextEditingController(), jumlah = TextEditingController(), tempo = TextEditingController();
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, setS) => AlertDialog(
        title: const Text('Unduh templat tagihan'),
        content: SizedBox(
          width: double.maxFinite,
          child: ListView(shrinkWrap: true, children: [
            const Text('Templat berisi daftar warga belajar aktif. Isian di bawah boleh dikosongkan; bila diisi, dipakai sebagai isian awal setiap baris.',
                style: TextStyle(fontSize: 12.5)),
            const SizedBox(height: 10),
            DropdownButtonFormField<String>(
              isExpanded: true,
              initialValue: idRombel,
              decoration: const InputDecoration(labelText: 'Siswa', isDense: true),
              items: [
                const DropdownMenuItem(value: '', child: Text('Semua warga belajar aktif')),
                for (final r in rombel) DropdownMenuItem(value: teks(r['id']), child: Text(teks(r['nama']))),
              ],
              onChanged: (v) => setS(() => idRombel = v ?? ''),
            ),
            const SizedBox(height: 8),
            TextField(controller: nama, decoration: const InputDecoration(labelText: 'Nama tagihan (opsional)', hintText: 'mis. Iuran Desember 2026', isDense: true)),
            const SizedBox(height: 8),
            DropdownButtonFormField<String>(
              isExpanded: true,
              initialValue: kat,
              decoration: const InputDecoration(labelText: 'Kategori (opsional)', isDense: true),
              items: [for (final k in kategori) DropdownMenuItem(value: teks(k['kode']), child: Text('${teks(k['kode'])} · ${teks(k['nama'])}'))],
              onChanged: (v) => setS(() => kat = v),
            ),
            const SizedBox(height: 8),
            TextField(controller: jumlah, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Jumlah (opsional)', prefixText: 'Rp ', isDense: true)),
            const SizedBox(height: 8),
            TextField(controller: tempo, decoration: const InputDecoration(labelText: 'Jatuh tempo (opsional, yyyy-mm-dd)', isDense: true)),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Batal')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Unduh')),
        ],
      ),
    ),
  );
  final isi = {'idRombel': idRombel, 'nama': nama.text.trim(), 'kategori': kat ?? '', 'jumlah': jumlah.text.trim(), 'jatuhTempo': tempo.text.trim()};
  nama.dispose();
  jumlah.dispose();
  tempo.dispose();
  if (ok != true || !context.mounted) return;
  final r = await jalankan(context, () async => peta(await Api.instance('waStafTagihanTemplat', [_t, isi], const Duration(minutes: 2))), teksProses: 'Menyiapkan templat...');
  if (!r.ok || r.data == null || !context.mounted) return;
  await bagikanXlsx(context, base64Decode(teks(r.data!['b64'])), teks(r.data!['nama'], 'Templat_Tagihan.xlsx'));
}

/// Unggah templat tagihan yang sudah diisi: pratinjau -> simpan. true bila ada tagihan dibuat.
Future<bool> unggahTemplatTagihan(BuildContext context) async {
  final f = await FilePicker.platform.pickFiles(type: FileType.custom, allowedExtensions: const ['xlsx'], withData: true);
  if (f == null || f.files.isEmpty || !context.mounted) return false;
  final x = f.files.first;
  final Uint8List b = x.bytes ?? (x.path != null ? await File(x.path!).readAsBytes() : Uint8List(0));
  if (!context.mounted) return false;
  if (b.isEmpty) {
    kabar(context, 'File tidak bisa dibaca.', galat: true);
    return false;
  }
  final h = await jalankan(context, () async => peta(await Api.instance('waStafTagihanUnggahPratinjau', [_t, base64Encode(b)], const Duration(minutes: 3))),
      teksProses: 'Memeriksa file...');
  if (!h.ok || h.data == null || !context.mounted) return false;
  final p = h.data!;
  final grup = daftar(p['grup']).map(peta).toList();
  final ditolak = daftar(p['ditolak']).map(teks).toList();
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text(grup.isEmpty ? 'Tidak ada tagihan yang bisa dibuat' : 'Buat ${grup.length} tagihan?'),
      content: SizedBox(
        width: double.maxFinite,
        child: ListView(shrinkWrap: true, children: [
          if (grup.isNotEmpty)
            Text('${angka(p['baris'])} baris siswa · total ${rp(p['total'])}${angka(p['lewati']) > 0 ? ' · ${p['lewati']} baris tanpa nama tagihan dilewati' : ''}',
                style: const TextStyle(fontWeight: FontWeight.w700)),
          const SizedBox(height: 8),
          for (final g in grup)
            Card(
              margin: const EdgeInsets.symmetric(vertical: 3),
              child: ListTile(
                dense: true,
                title: Text('${teks(g['nama'])} · ${rp(g['jumlah'])}', style: const TextStyle(fontWeight: FontWeight.w700)),
                subtitle: Text('${teks(g['kategori'])} · ${angka(g['siswa'])} siswa${teks(g['jatuhTempo']).isEmpty ? '' : ' · tempo ${teks(g['jatuhTempo'])}'}\n'
                    '${daftar(g['contoh']).map(teks).join(', ')}${angka(g['siswa']) > 5 ? ', ...' : ''}'),
                isThreeLine: true,
              ),
            ),
          if (ditolak.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text('Tidak dibuat (${angka(p['jumlahDitolak'])}):', style: TextStyle(color: Theme.of(c).colorScheme.error, fontWeight: FontWeight.w700)),
            for (final t in ditolak) Text('• $t', style: const TextStyle(fontSize: 12.5)),
          ],
          if (grup.isNotEmpty) ...[
            const SizedBox(height: 8),
            const Text('Siswa yang dituju akan menerima notifikasi tagihan dan dapat membayar lewat VA.', style: TextStyle(fontSize: 12.5)),
          ],
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: Text(grup.isEmpty ? 'Tutup' : 'Batal')),
        if (grup.isNotEmpty) FilledButton(onPressed: () => Navigator.pop(c, true), child: Text('Buat ${grup.length} tagihan')),
      ],
    ),
  );
  if (ok != true || !context.mounted) return false;
  final s = await jalankan(context, () async => peta(await Api.instance('waStafTagihanUnggahTerapkan', [_t, teks(p['kunci'])], const Duration(minutes: 3))),
      teksProses: 'Membuat tagihan...');
  if (!s.ok || s.data == null || !context.mounted) return false;
  kabar(context, '${angka(s.data!['tagihan'])} tagihan dibuat untuk ${angka(s.data!['siswa'])} siswa.');
  return angka(s.data!['tagihan']) > 0;
}
