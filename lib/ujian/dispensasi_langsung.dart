import 'package:flutter/material.dart';

import '../api.dart';
import '../session.dart';
import '../widgets.dart';

/// v1.104.6: dispensasi langsung oleh Admin / Kepala Sekolah tanpa menunggu siswa mengajukan.
/// Tercatat sebagai permohonan kelayakan berstatus Disetujui: kartu peserta tercetak (bertanda DISPENSASI), kode akses
/// tampil, siswa boleh memulai ujian, dan nilai ujian itu tidak ditampilkan kepada siswa.
bool bolehDispensasiLangsung() => Sesi.instance.peran == 'Admin' || Sesi.instance.peran == 'Kepala Sekolah';

/// [siswa]: [{id, nama, rombel, akademik: bool, keuangan: bool}] (yang belum layak). True bila ada yang diberi.
Future<bool> dispensasiLangsung(BuildContext context, {required String ujian, required String label, required List<Map<String, dynamic>> siswa}) async {
  if (siswa.isEmpty) return false;
  final pilih = {for (final s in siswa) teks(s['id'])};
  var bagian = 'keduanya';
  final catatan = TextEditingController();
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, setD) => AlertDialog(
        title: Text('Dispensasi langsung · $label'),
        content: SizedBox(
          width: 460,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const Text('Siswa terpilih langsung berstatus Layak dengan catatan: kartu peserta tercetak, kode akses tampil, dan boleh '
                'memulai ujian. Nilai ujian ini tidak ditampilkan kepada siswa.', style: TextStyle(fontSize: 12.5)),
            const SizedBox(height: 10),
            SegmentedButton<String>(
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(value: 'keduanya', label: Text('Semua kekurangan')),
                ButtonSegment(value: 'akademik', label: Text('Akademik')),
                ButtonSegment(value: 'keuangan', label: Text('Keuangan')),
              ],
              selected: {bagian},
              onSelectionChanged: (v) => setD(() => bagian = v.first),
            ),
            const SizedBox(height: 10),
            TextField(controller: catatan, maxLines: 2, decoration: const InputDecoration(labelText: 'Alasan dispensasi', isDense: true)),
            const SizedBox(height: 6),
            Row(children: [
              Expanded(child: Text('${pilih.length} dari ${siswa.length} siswa dipilih', style: const TextStyle(fontWeight: FontWeight.w600))),
              TextButton(
                onPressed: () => setD(() => pilih.length == siswa.length ? pilih.clear() : pilih.addAll(siswa.map((s) => teks(s['id'])))),
                child: Text(pilih.length == siswa.length ? 'Kosongkan' : 'Pilih semua'),
              ),
            ]),
            Flexible(
              child: ListView(shrinkWrap: true, children: [
                for (final s in siswa)
                  CheckboxListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    value: pilih.contains(teks(s['id'])),
                    onChanged: (v) => setD(() => v == true ? pilih.add(teks(s['id'])) : pilih.remove(teks(s['id']))),
                    title: Text(teks(s['nama'])),
                    subtitle: Text([
                      teks(s['rombel']),
                      if (s['akademik'] == true) 'akademik',
                      if (s['keuangan'] == true) 'keuangan',
                    ].where((x) => x.isNotEmpty).join(' · ')),
                  ),
              ]),
            ),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Batal')),
          FilledButton(onPressed: pilih.isEmpty ? null : () => Navigator.pop(c, true), child: const Text('Beri dispensasi')),
        ],
      ),
    ),
  );
  if (ok != true || !context.mounted) return false;
  if (catatan.text.trim().length < 5) {
    kabar(context, 'Tulis alasan dispensasi (minimal 5 huruf).', galat: true);
    return false;
  }
  final r = await jalankan(
      context,
      () async => peta(await Api.instance('waStafKelayakanDispensasi', [
            Sesi.instance.token,
            {'idWb': pilih.toList(), 'ujian': ujian, 'bagian': bagian, 'catatan': catatan.text.trim()}
          ], const Duration(minutes: 5))),
      teksProses: 'Memberi dispensasi ${pilih.length} siswa...');
  if (!r.ok || !context.mounted) return false;
  final d = r.data!;
  final diberi = daftar(d['diberi']).length, sudah = daftar(d['sudahLayak']).length;
  final lewati = daftar(d['lewati']).map(peta).toList();
  kabar(context, 'Dispensasi diberikan kepada $diberi siswa.'
      '${sudah > 0 ? ' $sudah sudah layak.' : ''}'
      '${lewati.isNotEmpty ? ' Dilewati: ${lewati.take(5).map((x) => '${teks(x['nama'])} (${teks(x['alasan'])})').join(', ')}${lewati.length > 5 ? ', …' : ''}.' : ''}');
  return diberi > 0;
}
