import 'dart:convert';

import 'package:flutter/material.dart';

import '../absensi/umum.dart' show tglIndo, tglIso;
import '../api.dart';
import '../berkas.dart';
import '../induk/formulir_lengkap.dart' show pdfDariGambar;
import '../session.dart';
import '../ujian/laporan_dinas.dart' show gabungPdf;
import '../widgets.dart';

String? get _t => Sesi.instance.token;

/// v1.103.0: Laporan Kelulusan jenjang akhir, terpisah Paket A / B / C:
/// Berita Acara rapat dewan guru, SK penetapan kelulusan, daftar lulusan + nilai UPK, biodata lulusan (+ KK, ijazah, rapor).
/// Analisa calon lulusan: keputusan kelulusan, nilai UPK, dan lampiran yang belum ada.
class LaporanKelulusanScreen extends StatefulWidget {
  const LaporanKelulusanScreen({super.key});

  @override
  State<LaporanKelulusanScreen> createState() => _LaporanKelulusanScreenState();
}

class _LaporanKelulusanScreenState extends State<LaporanKelulusanScreen> {
  String _paket = 'C';
  int _v = 0;
  String _tgl = tglIso(DateTime.now());
  final _tempat = TextEditingController();
  final _nomor = TextEditingController();
  final _ketua = TextEditingController();
  String _paketKetua = '';

  @override
  void dispose() {
    _tempat.dispose();
    _nomor.dispose();
    _ketua.dispose();
    super.dispose();
  }

  Map<String, dynamic> _q(Map<String, dynamic> d, String jenis) => {
        'paket': _paket,
        'tahun': teks(d['tahun']),
        'jenis': jenis,
        'tanggal': _tgl,
        'tempat': _tempat.text.trim(),
        'nomor': _nomor.text.trim(),
        'ketuaYayasan': _ketua.text.trim(),
      };

  Future<void> _cetak(Map<String, dynamic> d, String jenis) async {
    final r = await jalankan(context, () async => peta(await Api.instance('waStafKelulusanCetak', [_t, _q(d, jenis)], const Duration(minutes: 3))), teksProses: 'Menyusun dokumen...');
    if (!r.ok || !mounted) return;
    await bukaPdfB64(context, teks(r.data!['b64']), teks(r.data!['nama'], 'Kelulusan.pdf'));
  }

  Future<void> _biodata(List<Map<String, dynamic>> lulus) async {
    if (lulus.isEmpty) return kabar(context, 'Belum ada siswa yang ditetapkan lulus.', galat: true);
    final kurang = lulus.where((s) => daftar(s['kurang']).isNotEmpty).toList();
    if (kurang.isNotEmpty &&
        !await konfirmasi(
            context,
            'Lampiran belum lengkap',
            '${kurang.length} lulusan belum punya lampiran:\n${kurang.take(15).map((s) => '• ${teks(s['nama'])}: ${daftar(s['kurang']).map(teks).join(', ')}').join('\n')}'
                '${kurang.length > 15 ? '\n• ...' : ''}\n\nMinta berkasnya kepada siswa dulu, atau lanjut cetak dengan lampiran yang ada.',
            ya: 'Lanjut cetak')) {
      return;
    }
    if (!mounted) return;
    final r = await jalankan(context, () async {
      final bagian = <List<int>>[];
      for (final s in lulus) {
        final d = peta(await Api.instance('waStafIndukCetak', [_t, teks(s['id']), 'biodataLulus'], const Duration(minutes: 3)));
        bagian.add(base64Decode(teks(d['b64'])));
        for (final l in daftar(d['lampiran']).map(peta)) {
          try {
            final b = base64Decode(teks(l['b64']));
            bagian.add(teks(l['mime']) == 'application/pdf' ? b : await pdfDariGambar(b, '${teks(l['judul'])} - ${teks(s['nama'])}'));
          } catch (_) {}
        }
      }
      return gabungPdf(bagian);
    }, teksProses: 'Menyusun biodata ${lulus.length} lulusan... (bisa beberapa menit)');
    if (!r.ok || !mounted) return;
    await bukaPdfBytes(context, r.data!, 'Biodata_Lulusan_Paket_$_paket.pdf');
  }

  Color _warnaKep(BuildContext c, String k) => switch (k) {
        'Lulus' => Colors.green.shade700,
        'Tidak Lulus' => Theme.of(c).colorScheme.error,
        _ => Colors.orange.shade800,
      };

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Laporan Kelulusan')),
      body: Muatan<Map<String, dynamic>>(
        key: ValueKey('$_paket$_v'),
        muat: () async => peta(await Api.instance(
            'waStafKelulusanData',
            [
              _t,
              {'paket': _paket}
            ],
            const Duration(minutes: 3))),
        bangun: (context, d, segarkan) {
          if (_paketKetua != _paket) {
            _paketKetua = _paket;
            if (_ketua.text.isEmpty) _ketua.text = teks(d['ketuaYayasan']);
          }
          final siswa = daftar(d['siswa']).map(peta).toList();
          final lulus = siswa.where((s) => teks(s['keputusan']) == 'Lulus').toList();
          final rk = peta(d['rekap']);
          final kurang = lulus.where((s) => daftar(s['kurang']).isNotEmpty).length;
          return ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 40), children: [
            SegmentedButton<String>(
              segments: const [
                ButtonSegment(value: 'SEMUA', label: Text('Semua')),
                ButtonSegment(value: 'A', label: Text('Paket A')),
                ButtonSegment(value: 'B', label: Text('Paket B')),
                ButtonSegment(value: 'C', label: Text('Paket C')),
              ],
              selected: {_paket},
              onSelectionChanged: (v) => setState(() => _paket = v.first),
            ),
            const SizedBox(height: 8),
            Text('${teks(d['namaPaket'])} · kelas ${d['kelasAkhir']} · Tahun Pelajaran ${teks(d['tahun'])}', style: const TextStyle(fontWeight: FontWeight.w700)),
            // v1.103.1: dikunci sampai UPK dilaksanakan; tetap bisa pratinjau DRAF
            if (d['upkSelesai'] != true)
              Card(
                color: Colors.orange.shade50,
                margin: const EdgeInsets.only(top: 8),
                child: ListTile(
                  leading: Icon(Icons.lock_clock_rounded, color: Colors.orange.shade800),
                  title: const Text('Belum aktif: UPK belum dilaksanakan', style: TextStyle(fontWeight: FontWeight.w700)),
                  subtitle: Text('${teks(d['statusUpk'])} Pratinjau tetap bisa dibuka: dicetak dengan tanda air DRAF, tanpa cap & tanda tangan.'),
                ),
              ),
            const SizedBox(height: 6),
            Wrap(spacing: 8, runSpacing: 8, children: [
              Lencana('Kelas akhir ${rk['total']} (L ${rk['l']}, P ${rk['p']})'),
              Lencana('Lulus ${rk['lulus']} (L ${rk['lulusL']}, P ${rk['lulusP']})', warna: Colors.green.shade700),
              if (angka(rk['tidak']) > 0) Lencana('Tidak lulus ${rk['tidak']}', warna: Theme.of(context).colorScheme.error),
              if (angka(rk['belum']) > 0) Lencana('Belum ditetapkan ${rk['belum']}', warna: Colors.orange.shade800),
              if (kurang > 0) Lencana('$kurang lulusan lampirannya belum lengkap', warna: Colors.orange.shade800),
            ]),
            if (angka(rk['belum']) > 0)
              const Padding(
                padding: EdgeInsets.only(top: 6),
                child: Text('Keputusan kelulusan diisi di rapor kelas akhir (Kenaikan Kelas & Kelulusan) oleh wali kelas / Kepala Sekolah.', style: TextStyle(fontSize: 12)),
              ),
            const JudulBagian('Data dokumen'),
            OutlinedButton.icon(
              onPressed: () async {
                final n = DateTime.now();
                final p = await showDatePicker(context: context, firstDate: DateTime(n.year - 2), lastDate: DateTime(n.year + 1), initialDate: DateTime.tryParse(_tgl) ?? n);
                if (p != null) setState(() => _tgl = tglIso(p));
              },
              icon: const Icon(Icons.event_rounded),
              label: Text('Tanggal rapat / penetapan: ${tglIndo(_tgl)}'),
            ),
            TextField(controller: _nomor, decoration: const InputDecoration(labelText: 'Nomor SK penetapan kelulusan', isDense: true)),
            TextField(controller: _tempat, decoration: const InputDecoration(labelText: 'Tempat rapat (kosong = ruang rapat lembaga)', isDense: true)),
            TextField(controller: _ketua, decoration: const InputDecoration(labelText: 'Nama Ketua Yayasan', isDense: true)),
            JudulBagian(d['upkSelesai'] == true ? 'Cetak' : 'Pratinjau draf', sub: _paket == 'SEMUA' ? 'Global: Paket A, B, C berurutan dalam satu PDF.' : null),
            Wrap(spacing: 8, runSpacing: 8, children: [
              FilledButton.icon(onPressed: () => _cetak(d, 'lengkap'), icon: const Icon(Icons.library_books_rounded), label: const Text('Lengkap (cover + 1-3)')),
              FilledButton.tonalIcon(onPressed: () => _cetak(d, 'cover'), icon: const Icon(Icons.auto_stories_rounded), label: const Text('Cover')),
              FilledButton.tonalIcon(onPressed: () => _cetak(d, 'ba'), icon: const Icon(Icons.groups_rounded), label: const Text('1. Berita acara rapat')),
              FilledButton.tonalIcon(onPressed: () => _cetak(d, 'sk'), icon: const Icon(Icons.gavel_rounded), label: const Text('2. SK penetapan kelulusan')),
              FilledButton.tonalIcon(onPressed: () => _cetak(d, 'daftar'), icon: const Icon(Icons.format_list_numbered_rounded), label: const Text('3. Daftar lulusan & nilai UPK')),
              FilledButton.tonalIcon(onPressed: () => _biodata(lulus), icon: const Icon(Icons.folder_shared_rounded), label: Text('4. Biodata lulusan (${lulus.length})')),
            ]),
            JudulBagian('Analisa calon lulusan (${siswa.length})', sub: 'Keputusan, nilai UPK, dan lampiran KK / ijazah terakhir / rapor terakhir.'),
            if (siswa.isEmpty) const Kosong(pesan: 'Belum ada siswa kelas akhir pada paket ini.'),
            if (siswa.isNotEmpty)
              DaftarDenganCari(
                  petunjuk: 'Cari siswa / rombel',
                  isi: (context, q, kolom) => Column(children: [
                        kolom,
                        for (final s in siswa.where((x) => cocokCari(x, q)))
                          Card(
                            margin: const EdgeInsets.symmetric(vertical: 3),
                            child: ListTile(
                              dense: true,
                              title: Row(children: [
                                Expanded(
                                    child: Text('${teks(s['nama'])} (${teks(s['jk'])})${teks(s['paket']).isEmpty ? '' : ' · Paket ${teks(s['paket'])}'}',
                                        style: const TextStyle(fontWeight: FontWeight.w700))),
                                Lencana(teks(s['keputusan'], 'Belum ditetapkan'), warna: _warnaKep(context, teks(s['keputusan']))),
                              ]),
                              subtitle: Text('${teks(s['rombel'])} · NISN ${teks(s['nisn'], '-')} · rata-rata UPK ${s['rataUpk'] ?? 'belum ada'}\n'
                                  '${daftar(s['kurang']).isEmpty ? 'Lampiran lengkap (KK, ijazah, rapor)' : 'Lampiran tidak ada: ${daftar(s['kurang']).map(teks).join(', ')}'}'),
                              isThreeLine: true,
                            ),
                          ),
                      ])),
          ]);
        },
      ),
    );
  }
}
