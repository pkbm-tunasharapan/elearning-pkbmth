import 'package:flutter/material.dart';

import '../absensi/umum.dart' show lihatFoto;
import '../api.dart';
import '../session.dart';
import '../widgets.dart';
import 'nilai_siswa.dart';
import 'nilai_xlsx.dart';

String? get _t => Sesi.instance.token;

/// v1.140.0: Nilai Unit.
/// - Koordinator Unit: unduh / unggah format nilai .xlsx khusus siswa unitnya (mis. remedial tugas nyata tatap muka),
///   dengan foto bukti. Nilai menunggu konfirmasi tutor pengampu.
/// - Tutor Pengampu: konfirmasi atau kembalikan unggahan koordinator untuk siswa yang diampunya.
/// - Admin, Superadmin, KS, Koordinator Kurikulum: memantau dan dapat mengonfirmasi sebagai cadangan.
class NilaiUnitScreen extends StatefulWidget {
  const NilaiUnitScreen({super.key});

  @override
  State<NilaiUnitScreen> createState() => _NilaiUnitScreenState();
}

class _NilaiUnitScreenState extends State<NilaiUnitScreen> {
  int _v = 0;
  String _status = 'Menunggu';
  final _cari = TextEditingController();

  @override
  void dispose() {
    _cari.dispose();
    super.dispose();
  }

  Color _warnaStatus(String s) => switch (s) {
        'Menunggu' => Colors.orange.shade800,
        'Dikonfirmasi' => Colors.green.shade700,
        'Dikembalikan' => Colors.red.shade700,
        _ => Colors.grey.shade700,
      };

  Future<void> _putus(Map<String, dynamic> b, bool konfirmasi) async {
    final c = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => StatefulBuilder(
        builder: (d, setD) => AlertDialog(
          title: Text(konfirmasi ? 'Konfirmasi ${angka(b['menunggu'])} nilai?' : 'Kembalikan ke koordinator unit?'),
          content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(
                konfirmasi
                    ? 'Nilai ${teks(b['jenis'])} ${teks(b['mapel'])} · ${teks(b['rombel'])} dari ${teks(b['diisiOleh'])} menjadi nilai resmi dan tampil ke siswa.'
                    : 'Nilai tidak disimpan. Koordinator unit diberi tahu dan dapat mengunggah ulang.',
                style: const TextStyle(fontSize: 13)),
            const SizedBox(height: 10),
            TextField(
              controller: c,
              maxLines: 3,
              onChanged: (_) => setD(() {}),
              decoration: InputDecoration(labelText: konfirmasi ? 'Catatan (opsional)' : 'Alasan (wajib)', border: const OutlineInputBorder()),
            ),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Batal')),
            FilledButton(onPressed: !konfirmasi && c.text.trim().length < 5 ? null : () => Navigator.pop(d, true), child: Text(konfirmasi ? 'Konfirmasi' : 'Kembalikan')),
          ],
        ),
      ),
    );
    final catatan = c.text;
    c.dispose();
    if (ok != true || !mounted) return;
    final r = await jalankan(
        context, () async => peta(await Api.instance('waStafNilaiUnitPutus', [_t, teks(b['batch']), konfirmasi ? 'konfirmasi' : 'kembalikan', catatan], const Duration(minutes: 3))),
        teksProses: konfirmasi ? 'Menyimpan nilai...' : 'Mengembalikan...');
    if (!r.ok || r.data == null || !mounted) return;
    final tolak = daftar(r.data!['ditolak']).map(teks).toList();
    kabar(context, '${teks(r.data!['pesan'])}${tolak.isEmpty ? '' : ' Ditolak: ${tolak.take(3).join(', ')}'}');
    setState(() => _v++);
  }

  Widget _kartuBatch(Map<String, dynamic> b) {
    final siswa = daftar(b['siswa']).map(peta).toList();
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 4),
      child: ExpansionTile(
        title: Text('${teks(b['jenis'])} · ${teks(b['mapel'])} · ${teks(b['rombel'])}', style: const TextStyle(fontWeight: FontWeight.w700)),
        subtitle: Text('${teks(b['diisiOleh'])}${teks(b['unit']).isEmpty ? '' : ' · Unit ${teks(b['unit'])}'} · ${teks(b['waktu'])}\n${teks(b['ringkas'])}'),
        trailing: angka(b['menunggu']) > 0 ? Lencana('${angka(b['menunggu'])} menunggu', warna: Colors.orange.shade800) : null,
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        expandedCrossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (teks(b['catatan']).isNotEmpty) Text('Catatan: ${teks(b['catatan'])}', style: const TextStyle(fontSize: 13)),
          const SizedBox(height: 6),
          for (final s in siswa)
            ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              title: Text(teks(s['nama'])),
              subtitle: Text([
                'Nilai ${teks(s['nilai'])}${teks(s['lama']).isEmpty ? '' : ' (sebelumnya ${teks(s['lama'])})'}',
                if (teks(s['ket']).isNotEmpty) teks(s['ket']),
                if (teks(s['catatanPutusan']).isNotEmpty) '${teks(s['diputusOleh'])}: ${teks(s['catatanPutusan'])}',
              ].join(' · ')),
              trailing: Lencana(teks(s['status']), warna: _warnaStatus(teks(s['status']))),
            ),
          Wrap(spacing: 8, runSpacing: 4, children: [
            if (b['adaBukti'] == true)
              OutlinedButton.icon(
                onPressed: () => lihatFoto(context, () async => peta(await Api.instance('waStafNilaiUnitBukti', [_t, teks(b['batch'])]))),
                icon: const Icon(Icons.image_outlined, size: 18),
                label: const Text('Lihat bukti'),
              ),
            if (b['bolehPutus'] == true) ...[
              FilledButton.icon(onPressed: () => _putus(b, true), icon: const Icon(Icons.check_rounded, size: 18), label: const Text('Konfirmasi')),
              OutlinedButton.icon(onPressed: () => _putus(b, false), icon: const Icon(Icons.undo_rounded, size: 18), label: const Text('Kembalikan')),
            ],
          ]),
        ],
      ),
    );
  }

  Future<void> _unduhRombel(List<Map<String, dynamic>> kelas, {bool perSiswa = false}) async {
    final rombel = <String, String>{};
    final jumlah = <String, int>{};
    for (final k in kelas) {
      rombel[teks(k['idRombel'])] = teks(k['namaRombel']);
      jumlah[teks(k['idRombel'])] = (jumlah[teks(k['idRombel'])] ?? 0) + 1;
    }
    final urut = rombel.entries.toList()..sort((a, b) => a.value.compareTo(b.value));
    final id = await showDialog<String>(
      context: context,
      builder: (c) => SimpleDialog(
        title: const Text('Pilih rombel'),
        children: [
          for (final e in urut) SimpleDialogOption(onPressed: () => Navigator.pop(c, e.key), child: Text('${e.value} · ${jumlah[e.key]} mapel')),
        ],
      ),
    );
    if (id == null || !mounted) return;
    if (perSiswa) {
      await Navigator.of(context).push(MaterialPageRoute(builder: (_) => NilaiPerSiswaScreen(jenis: FormatSiswa.ujian, idRombel: id, namaRombel: rombel[id]!, unit: true)));
      return;
    }
    await unduhFormatNilaiRombel(context, id, rombel[id]!, unit: true);
  }

  Widget _kelasKoord(List<Map<String, dynamic>> kelas) {
    final q = _cari.text.trim().toLowerCase();
    final tampil = kelas.where((k) => q.isEmpty || '${teks(k['namaMapel'])} ${teks(k['namaRombel'])}'.toLowerCase().contains(q)).toList();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      TextField(
        controller: _cari,
        onChanged: (_) => setState(() {}),
        decoration: const InputDecoration(prefixIcon: Icon(Icons.search_rounded), hintText: 'Cari mapel / rombel', isDense: true, border: OutlineInputBorder()),
      ),
      const SizedBox(height: 6),
      // v1.145.0: satu .zip berisi format semua mapel satu rombel (satu .xlsx per mapel)
      // v1.150.0: format per siswa (1 siswa x banyak mapel)
      Wrap(spacing: 8, runSpacing: 6, children: [
        OutlinedButton.icon(onPressed: () => _unduhRombel(kelas), icon: const Icon(Icons.folder_zip_outlined), label: const Text('Unduh format semua mapel per rombel')),
        OutlinedButton.icon(onPressed: () => _unduhRombel(kelas, perSiswa: true), icon: const Icon(Icons.person_outline_rounded), label: const Text('Format per siswa / leger rombel')),
      ]),
      const SizedBox(height: 4),
      for (final k in tampil.take(60))
        Card(
          margin: const EdgeInsets.symmetric(vertical: 3),
          child: ListTile(
            title: Text('${teks(k['namaMapel'])} · ${teks(k['namaRombel'])}'),
            subtitle: Text('${angka(k['jumlahUnit'])} siswa unit Anda${teks(k['namaTutor']).isEmpty ? '' : ' · pengampu ${teks(k['namaTutor'])}'}'),
            trailing: Row(mainAxisSize: MainAxisSize.min, children: [
              IconButton(tooltip: 'Unduh format', icon: const Icon(Icons.download_rounded), onPressed: () => unduhFormatNilai(context, k, unit: true)),
              IconButton(
                tooltip: 'Unggah nilai',
                icon: const Icon(Icons.upload_file_rounded),
                onPressed: () async {
                  if (await unggahNilaiXlsx(context, k, unit: true) && mounted) setState(() => _v++);
                },
              ),
            ]),
          ),
        ),
      if (tampil.length > 60) Padding(padding: const EdgeInsets.all(8), child: Text('${tampil.length - 60} kelas lain: persempit pencarian.')),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Nilai Unit')),
      body: Muatan<Map<String, dynamic>>(
        key: ValueKey('$_v|$_status'),
        muat: () async => peta(await Api.instance(
            'waStafNilaiUnitDaftar',
            [
              _t,
              {'status': _status}
            ],
            const Duration(minutes: 2))),
        bangun: (c, d, segar) {
          final pr = peta(d['peran']);
          final koord = pr['koord'] == true;
          final data = daftar(d['data']).map(peta).toList();
          final kelas = daftar(d['kelas']).map(peta).toList();
          return RefreshIndicator(
            onRefresh: segar,
            child: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 32), children: [
              Text(
                  koord
                      ? 'Unit ${teks(d['unit'])} · ${teks(d['periode'])}. Unduh format, isi nilai siswa unit Anda (mis. remedial tugas nyata), lalu unggah dengan foto bukti. '
                          'Nilai sah setelah dikonfirmasi tutor pengampu mapelnya.'
                      : '${teks(d['periode'])}. Nilai yang diunggah Koordinator Unit untuk siswa yang Anda ampu. Periksa bukti, lalu konfirmasi atau kembalikan.',
                  style: const TextStyle(fontSize: 12.5)),
              const SizedBox(height: 8),
              Wrap(spacing: 8, children: [
                for (final e in const [('Menunggu', 'Menunggu konfirmasi'), ('semua', 'Semua')])
                  ChoiceChip(label: Text(e.$2), selected: _status == e.$1, onSelected: (_) => setState(() => _status = e.$1)),
              ]),
              const JudulBagian('Unggahan'),
              if (data.isEmpty)
                Kosong(pesan: _status == 'Menunggu' ? 'Tidak ada nilai unit yang menunggu konfirmasi.' : 'Belum ada unggahan nilai unit semester ini.')
              else
                for (final b in data) _kartuBatch(b),
              if (koord) ...[
                const JudulBagian('Unggah nilai siswa unit Anda'),
                if (kelas.isEmpty) const Kosong(pesan: 'Belum ada kelas dengan siswa unit Anda.') else _kelasKoord(kelas),
              ],
            ]),
          );
        },
      ),
    );
  }
}
