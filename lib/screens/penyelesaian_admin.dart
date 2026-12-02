import 'package:flutter/material.dart';

import '../api.dart';
import '../session.dart';
import '../widgets.dart';

String? get _t => Sesi.instance.token;

/// v1.98.0: Penyelesaian oleh Admin. Pilih siswa dulu, lalu pilih aksi (absensi sesi, baca materi, diskusi).
/// Hanya sesi yang sudah lewat. Semua catatan ditandai "Diselesaikan Admin" + alasan dan tercatat di tab audit.
class PenyelesaianAdminScreen extends StatefulWidget {
  const PenyelesaianAdminScreen({super.key});

  @override
  State<PenyelesaianAdminScreen> createState() => _PenyelesaianAdminScreenState();
}

class _PenyelesaianAdminScreenState extends State<PenyelesaianAdminScreen> {
  final _cari = TextEditingController();
  final Set<String> _pilih = {};
  String _saring = '';
  String _rombel = '';
  String _unit = '';   // v1.101.3: saring per unit belajar
  int _v = 0;

  @override
  void dispose() {
    _cari.dispose();
    super.dispose();
  }

  String _kunci(Map<String, dynamic> s) => '${teks(s['idRombel'])}|${teks(s['nama'])}';

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Penyelesaian oleh Admin'), actions: [
        IconButton(
          tooltip: 'Riwayat penyelesaian',
          icon: const Icon(Icons.history_rounded),
          onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const _RiwayatScreen())),
        ),
      ]),
      body: Muatan<Map<String, dynamic>>(
        key: ValueKey(_v),
        muat: () async => peta(await Api.instance('waAdminPaSiswa', [_t], const Duration(seconds: 90))),
        bangun: (context, d, segarkan) {
          final semua = daftar(d['siswa']).map(peta).toList();
          final maks = angka(d['maks'], 40);
          final unit = <String, String>{};
          for (final s in semua) {
            if (teks(s['unit']).isNotEmpty) unit[teks(s['unit'])] = teks(s['namaUnit'], teks(s['unit']));
          }
          if (_unit.isNotEmpty && !unit.containsKey(_unit)) _unit = '';
          final rombel = <String, String>{};
          for (final s in semua) {
            if (_unit.isEmpty || teks(s['unit']) == _unit) rombel[teks(s['idRombel'])] = teks(s['rombel']);
          }
          if (_rombel.isNotEmpty && !rombel.containsKey(_rombel)) _rombel = '';
          final q = _saring.toLowerCase();
          final tampil = semua
              .where((s) => (_unit.isEmpty || teks(s['unit']) == _unit) && (_rombel.isEmpty || teks(s['idRombel']) == _rombel) && (q.isEmpty || teks(s['nama']).toLowerCase().contains(q)))
              .toList();
          final kunciTampil = tampil.map(_kunci).toSet();
          final semuaDipilih = tampil.isNotEmpty && kunciTampil.every(_pilih.contains);
          final terpilih = semua.where((s) => _pilih.contains(_kunci(s))).toList();
          return Column(children: [
            Expanded(
              child: ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 16), children: [
                Card(
                  color: Theme.of(context).colorScheme.primaryContainer,
                  child: const Padding(
                    padding: EdgeInsets.all(14),
                    child: Text('Untuk siswa yang belajar di luar aplikasi (tatap muka, modul cetak, kendala perangkat, data menyusul). '
                        'Langkah 1: pilih siswa. Langkah 2: pilih aksi (absensi, baca materi, diskusi). Hanya sesi yang sudah lewat yang diproses.\n\n'
                        'Semua catatan ditandai "Diselesaikan Admin" beserta alasannya dan tercatat di riwayat. Diskusi tidak diberi nilai; '
                        'nilai UTS/UAS/UPK tetap lewat template unggah nilai.'),
                  ),
                ),
                const SizedBox(height: 8),
                if (unit.isNotEmpty) ...[
                  DropdownButtonFormField<String>(
                    key: ValueKey('unit$_unit'),
                    isExpanded: true,
                    initialValue: _unit,
                    decoration: const InputDecoration(labelText: 'Unit', isDense: true),
                    items: [
                      DropdownMenuItem(value: '', child: Text('Semua unit (${semua.length} siswa)')),
                      for (final e in (unit.entries.toList()..sort((a, b) => a.value.compareTo(b.value))))
                        DropdownMenuItem(value: e.key, child: Text('${e.value} (${semua.where((s) => teks(s['unit']) == e.key).length} siswa)')),
                    ],
                    onChanged: (v) => setState(() {
                      _unit = v ?? '';
                      _rombel = '';
                    }),
                  ),
                  const SizedBox(height: 8),
                ],
                DropdownButtonFormField<String>(
                  key: ValueKey('rombel$_unit$_rombel'),
                  isExpanded: true,
                  initialValue: _rombel,
                  decoration: const InputDecoration(labelText: 'Rombel', isDense: true),
                  items: [
                    const DropdownMenuItem(value: '', child: Text('Semua rombel')),
                    for (final e in (rombel.entries.toList()..sort((a, b) => a.value.compareTo(b.value)))) DropdownMenuItem(value: e.key, child: Text(e.value)),
                  ],
                  onChanged: (v) => setState(() => _rombel = v ?? ''),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _cari,
                  decoration: const InputDecoration(prefixIcon: Icon(Icons.search_rounded), hintText: 'Cari nama siswa', isDense: true),
                  onChanged: (v) => setState(() => _saring = v.trim()),
                ),
                const SizedBox(height: 8),
                Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
                  OutlinedButton.icon(
                    onPressed: tampil.isEmpty
                        ? null
                        : () => setState(() {
                              if (semuaDipilih) {
                                _pilih.removeAll(kunciTampil);
                              } else {
                                _pilih.addAll(kunciTampil);
                              }
                            }),
                    icon: Icon(semuaDipilih ? Icons.deselect : Icons.select_all_rounded),
                    label: Text(semuaDipilih ? 'Batal pilih (${tampil.length})' : 'Pilih semua yang tampil (${tampil.length})'),
                  ),
                  if (_pilih.isNotEmpty) TextButton(onPressed: () => setState(_pilih.clear), child: const Text('Kosongkan pilihan')),
                ]),
                const SizedBox(height: 6),
                if (tampil.isEmpty) const Kosong(pesan: 'Tidak ada siswa yang cocok.'),
                if (tampil.isNotEmpty)
                  Card(
                    child: Column(children: [
                      for (final s in tampil)
                        CheckboxListTile(
                          dense: true,
                          value: _pilih.contains(_kunci(s)),
                          onChanged: (v) => setState(() {
                            if (v == true) {
                              _pilih.add(_kunci(s));
                            } else {
                              _pilih.remove(_kunci(s));
                            }
                          }),
                          title: Text(teks(s['nama'])),
                          subtitle: Text('${teks(s['rombel'])}${teks(s['namaUnit']).isEmpty ? '' : ' · ${teks(s['namaUnit'])}'}${teks(s['nisn']).isEmpty ? '' : ' · NISN ${teks(s['nisn'])}'}'),
                          controlAffinity: ListTileControlAffinity.leading,
                        ),
                    ]),
                  ),
              ]),
            ),
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                child: SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: terpilih.isEmpty || terpilih.length > maks
                        ? null
                        : () async {
                            final ok = await Navigator.of(context).push<bool>(MaterialPageRoute(
                              builder: (_) => _AksiScreen(siswa: terpilih, alasan: daftar(d['alasan']).map((e) => teks(e)).toList()),
                            ));
                            if (ok == true && mounted) {
                              setState(() {
                                _pilih.clear();
                                _v++;
                              });
                            }
                          },
                    icon: const Icon(Icons.arrow_forward_rounded),
                    label: Text(terpilih.length > maks ? 'Maksimal $maks siswa sekali proses (${terpilih.length} dipilih)' : 'Lanjut: pilih aksi (${terpilih.length} siswa)'),
                  ),
                ),
              ),
            ),
          ]);
        },
      ),
    );
  }
}

class _AksiScreen extends StatefulWidget {
  const _AksiScreen({required this.siswa, required this.alasan});
  final List<Map<String, dynamic>> siswa;
  final List<String> alasan;

  @override
  State<_AksiScreen> createState() => _AksiScreenState();
}

class _AksiScreenState extends State<_AksiScreen> {
  bool _absensi = true, _materi = true, _diskusi = true;
  String _alasan = '';
  final _lain = TextEditingController();
  Map<String, dynamic>? _pratinjau;

  @override
  void dispose() {
    _lain.dispose();
    super.dispose();
  }

  Map<String, dynamic> get _payload => {
        'siswa': widget.siswa.map((s) => {'idRombel': teks(s['idRombel']), 'nama': teks(s['nama'])}).toList(),
        'aksi': {'absensi': _absensi, 'materi': _materi, 'diskusi': _diskusi},
      };

  String get _alasanFinal => _alasan == '__lain' ? _lain.text.trim() : _alasan;

  Future<void> _cek() async {
    final h = await jalankan(context, () async => peta(await Api.instance('waAdminPaPratinjau', [_t, _payload], const Duration(minutes: 3))),
        teksProses: 'Menghitung yang belum lengkap...');
    if (!h.ok || !mounted) return;
    setState(() => _pratinjau = h.data);
  }

  Future<void> _proses() async {
    final tot = peta(_pratinjau?['total']);
    final jml = angka(tot['absensi']) + angka(tot['materi']) + angka(tot['diskusi']);
    if (jml == 0) {
      kabar(context, 'Tidak ada yang perlu diselesaikan.');
      return;
    }
    if (_alasanFinal.isEmpty) {
      kabar(context, 'Pilih atau tulis alasan terlebih dahulu.');
      return;
    }
    final isi = '${widget.siswa.length} siswa akan diselesaikan:\n'
        '${_absensi ? '• Absensi sesi: ${tot['absensi']}\n' : ''}'
        '${_materi ? '• Baca materi: ${tot['materi']}\n' : ''}'
        '${_diskusi ? '• Diskusi (tanpa nilai): ${tot['diskusi']}\n' : ''}'
        '\nAlasan: $_alasanFinal\n\nSemua ditandai "Diselesaikan Admin" dan tercatat di riwayat.';
    if (!await konfirmasi(context, 'Proses penyelesaian?', isi, ya: 'Proses')) return;
    if (!mounted) return;
    final h = await jalankan(context, () async => peta(await Api.instance('waAdminPaProses', [_t, {..._payload, 'alasan': _alasanFinal}], const Duration(minutes: 6))),
        teksProses: 'Memproses...');
    if (!h.ok || !mounted) return;
    final t = peta(h.data?['total']);
    kabar(context, 'Selesai: absensi ${t['absensi'] ?? 0}, materi ${t['materi'] ?? 0}, diskusi ${t['diskusi'] ?? 0}.');
    Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final p = _pratinjau;
    final tot = peta(p?['total']);
    return Scaffold(
      appBar: AppBar(title: const Text('Pilih aksi')),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 32), children: [
        Text('${widget.siswa.length} siswa dipilih', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
        Text(widget.siswa.take(6).map((s) => teks(s['nama'])).join(', ') + (widget.siswa.length > 6 ? ', dan lainnya' : ''),
            style: const TextStyle(fontSize: 12.5)),
        const JudulBagian('Aksi (hanya sesi yang sudah lewat)'),
        CheckboxListTile(
          value: _absensi,
          onChanged: (v) => setState(() {
            _absensi = v == true;
            _pratinjau = null;
          }),
          title: const Text('Absensi sesi'),
          subtitle: const Text('Sesi materi yang belum ada absensinya (bukan sesi UTS/UAS).'),
        ),
        CheckboxListTile(
          value: _materi,
          onChanged: (v) => setState(() {
            _materi = v == true;
            _pratinjau = null;
          }),
          title: const Text('Baca materi'),
          subtitle: const Text('Materi yang belum dibuka.'),
        ),
        CheckboxListTile(
          value: _diskusi,
          onChanged: (v) => setState(() {
            _diskusi = v == true;
            _pratinjau = null;
          }),
          title: const Text('Diskusi'),
          subtitle: const Text('Dihitung tuntas tanpa jawaban dan tanpa nilai. Nilai diskusi bisa diunggah tutor lewat template.'),
        ),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          onPressed: !_absensi && !_materi && !_diskusi ? null : _cek,
          icon: const Icon(Icons.preview_rounded),
          label: const Text('Pratinjau'),
        ),
        if (p != null) ...[
          const JudulBagian('Pratinjau'),
          Wrap(spacing: 8, runSpacing: 8, children: [
            if (_absensi) Lencana('Absensi: ${tot['absensi'] ?? 0}'),
            if (_materi) Lencana('Materi: ${tot['materi'] ?? 0}'),
            if (_diskusi) Lencana('Diskusi: ${tot['diskusi'] ?? 0}'),
          ]),
          const SizedBox(height: 6),
          for (final s in daftar(p['siswa']).map(peta))
            Card(
              margin: const EdgeInsets.symmetric(vertical: 3),
              child: ExpansionTile(
                dense: true,
                title: Text(teks(s['nama'])),
                subtitle: Text([
                  if (_absensi) 'absensi ${s['absensi']}',
                  if (_materi) 'materi ${s['materi']}',
                  if (_diskusi) 'diskusi ${s['diskusi']}',
                ].join(' · ')),
                childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                expandedCrossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final j in ['absensi', 'materi', 'diskusi'])
                    if (teks(peta(s['rinci'])[j]).isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 3),
                        child: Text('${j[0].toUpperCase()}${j.substring(1)}: ${teks(peta(s['rinci'])[j])}', style: const TextStyle(fontSize: 12.5)),
                      ),
                ],
              ),
            ),
          const JudulBagian('Alasan'),
          RadioGroup<String>(
            groupValue: _alasan,
            onChanged: (v) => setState(() => _alasan = v ?? ''),
            child: Column(children: [
              for (final a in widget.alasan) RadioListTile<String>(dense: true, value: a, title: Text(a)),
              const RadioListTile<String>(dense: true, value: '__lain', title: Text('Lainnya')),
            ]),
          ),
          if (_alasan == '__lain')
            TextField(controller: _lain, maxLength: 150, decoration: const InputDecoration(labelText: 'Tulis alasan', isDense: true), onChanged: (_) => setState(() {})),
          const SizedBox(height: 8),
          FilledButton.icon(onPressed: _proses, icon: const Icon(Icons.task_alt_rounded), label: const Text('Proses penyelesaian')),
        ],
      ]),
    );
  }
}

class _RiwayatScreen extends StatelessWidget {
  const _RiwayatScreen();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Riwayat penyelesaian')),
      body: Muatan<Map<String, dynamic>>(
        muat: () async => peta(await Api.instance('waAdminPaRiwayat', [_t], const Duration(seconds: 90))),
        bangun: (context, d, segarkan) {
          final r = daftar(d['riwayat']).map(peta).toList();
          if (r.isEmpty) return const Kosong(pesan: 'Belum ada penyelesaian oleh Admin.');
          return ListView(padding: const EdgeInsets.all(12), children: [
            for (final x in r)
              Card(
                margin: const EdgeInsets.symmetric(vertical: 3),
                child: ListTile(
                  dense: true,
                  title: Text('${teks(x['nama'])} · ${teks(x['rombel'])}'),
                  subtitle: Text('${teks(x['jenis'])} ${x['jumlah']} · ${teks(x['mapel'])}\n${teks(x['sesi'])}\n${teks(x['alasan'])} · ${teks(x['oleh'])}, ${teks(x['waktu'])}'),
                  isThreeLine: true,
                ),
              ),
          ]);
        },
      ),
    );
  }
}
