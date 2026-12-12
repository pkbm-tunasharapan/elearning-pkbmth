import 'package:flutter/material.dart';

import '../absensi/umum.dart' show pindaiSekali;
import '../api.dart';
import '../berkas.dart';
import '../session.dart';
import '../widgets.dart';

String? get _t => Sesi.instance.token;

/// v1.131.0: ujian tulis dengan soal unik per siswa. Pilih slot (atau semua ujian tulis), pindai QR kartu siswa,
/// naskah khusus siswa itu dibuat (nama, NISN, kode naskah tercetak) lalu dibuka untuk dicetak / diunduh.
class NaskahSiswaScreen extends StatefulWidget {
  const NaskahSiswaScreen({super.key, required this.idMasa});
  final String idMasa;

  @override
  State<NaskahSiswaScreen> createState() => _NaskahSiswaScreenState();
}

class _NaskahSiswaScreenState extends State<NaskahSiswaScreen> {
  String _slot = '*';
  final _manual = TextEditingController();
  final List<Map<String, dynamic>> _riwayat = [];

  @override
  void dispose() {
    _manual.dispose();
    super.dispose();
  }

  Future<void> _cetak(String kode) async {
    kode = kode.trim();
    if (kode.isEmpty) return;
    final r = await jalankan(context, () async => peta(await Api.instance('waStafMasaNaskahSiswa', [_t, widget.idMasa, _slot, kode], const Duration(minutes: 3))),
        teksProses: 'Menyusun naskah siswa...');
    if (!r.ok || !mounted) return;
    final d = r.data!;
    setState(() => _riwayat.insert(0, {...peta(d['siswa']), 'bagian': d['bagian'], 'kodeQr': kode, 'b64': d['b64'], 'berkas': d['nama']}));
    await bukaPdfB64(context, teks(d['b64']), teks(d['nama'], 'naskah.pdf'));
  }

  Future<void> _pindai() async {
    final kode = await pindaiSekali(context, judul: 'Pindai kartu siswa');
    if (kode == null || !mounted) return;
    await _cetak(kode);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Naskah tulis per siswa')),
      body: Muatan<Map<String, dynamic>>(
        muat: () async => peta(await Api.instance('waStafMasaNaskahSlot', [_t, widget.idMasa])),
        bangun: (c, d, segar) {
          final slot = daftar(d['slot']).map(peta).toList();
          if (_slot != '*' && !slot.any((s) => teks(s['id']) == _slot)) _slot = '*';
          return ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 24), children: [
            Text('${teks(peta(d['masa'])['nama'])}. Soal dan urutan pilihan tiap siswa berbeda (diacak dari ID siswa), '
                'tetapi selalu sama bila dicetak ulang. Nama, NISN, dan kode naskah tercetak di lembar soal.',
                style: const TextStyle(fontSize: 12.5)),
            const SizedBox(height: 12),
            if (slot.isEmpty)
              const Kosong(pesan: 'Masa ujian ini tidak punya slot ujian tulis (offline).', ikon: Icons.edit_off_rounded)
            else ...[
              DropdownButtonFormField<String>(
                initialValue: _slot,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Ujian yang dicetak'),
                items: [
                  const DropdownMenuItem(value: '*', child: Text('Semua ujian tulis siswa (satu PDF)')),
                  for (final s in slot)
                    DropdownMenuItem(value: teks(s['id']), child: Text('${teks(s['tanggal'])} ${teks(s['jam'])} · ${teks(s['mapel'])}', overflow: TextOverflow.ellipsis)),
                ],
                onChanged: (v) => setState(() => _slot = v ?? '*'),
              ),
              const SizedBox(height: 12),
              FilledButton.icon(onPressed: _pindai, icon: const Icon(Icons.qr_code_scanner_rounded), label: const Text('Pindai kartu siswa & cetak')),
              const SizedBox(height: 8),
              Row(children: [
                Expanded(
                  child: TextField(
                    controller: _manual,
                    decoration: const InputDecoration(labelText: 'Atau ketik NISN / ID siswa', isDense: true),
                    onSubmitted: (v) => _cetak(v),
                  ),
                ),
                IconButton(tooltip: 'Cetak', onPressed: () => _cetak(_manual.text), icon: const Icon(Icons.print_rounded)),
              ]),
              const SizedBox(height: 16),
              if (_riwayat.isNotEmpty) JudulBagian('Sudah dibuat (${_riwayat.length})', sub: 'Ketuk untuk membuka lagi.'),
              for (final s in _riwayat)
                Card(
                  margin: const EdgeInsets.symmetric(vertical: 3),
                  child: ListTile(
                    dense: true,
                    leading: const Icon(Icons.picture_as_pdf_rounded),
                    title: Text('${teks(s['nama'])} · ${teks(s['rombel'])}'),
                    subtitle: Text(daftar(s['bagian']).map(peta).map((b) => '${teks(b['mapel'])} (kode ${teks(b['kodeNaskah'])})').join('\n')),
                    onTap: () => bukaPdfB64(context, teks(s['b64']), teks(s['berkas'], 'naskah.pdf')),
                  ),
                ),
            ],
          ]);
        },
      ),
    );
  }
}
