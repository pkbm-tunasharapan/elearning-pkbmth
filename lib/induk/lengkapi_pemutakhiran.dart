import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../api.dart';
import '../session.dart';
import '../widgets.dart';

String? get _t => Sesi.instance.token;

/// v1.98.3: lengkapi Data Induk & Biodata dari spreadsheet "Pemutakhiran Data Peserta Didik" (lembar SISWA).
/// Hanya mengisi kolom yang masih kosong; isian tidak wajar ditolak; pratinjau dulu.
class LengkapiPemutakhiranScreen extends StatefulWidget {
  const LengkapiPemutakhiranScreen({super.key});

  @override
  State<LengkapiPemutakhiranScreen> createState() => _LengkapiPemutakhiranScreenState();
}

class _LengkapiPemutakhiranScreenState extends State<LengkapiPemutakhiranScreen> {
  final _url = TextEditingController();
  Map<String, dynamic>? _p;

  @override
  void dispose() {
    _url.dispose();
    super.dispose();
  }

  Future<void> _pratinjau() async {
    if (_url.text.trim().isEmpty) {
      kabar(context, 'Tempel tautan spreadsheet pemutakhiran data.', galat: true);
      return;
    }
    final h = await jalankan(context, () async => peta(await Api.instance('waAdminImporPemutakhiranPratinjau', [_t, _url.text.trim()], const Duration(minutes: 3))),
        teksProses: 'Membaca & mencocokkan data...');
    if (!h.ok || !mounted) return;
    setState(() => _p = h.data);
  }

  Future<void> _terapkan() async {
    final p = _p;
    if (p == null) return;
    if (!await konfirmasi(context, 'Lengkapi data?',
        '${angka(p['kolom'])} kolom kosong pada ${angka(p['siswa'])} siswa akan diisi. Data yang sudah ada tidak diubah.', ya: 'Lengkapi')) {
      return;
    }
    if (!mounted) return;
    final h = await jalankan(context, () async => peta(await Api.instance('waAdminImporPemutakhiranTerapkan', [_t, teks(p['kunci'])], const Duration(minutes: 3))),
        teksProses: 'Menyimpan...');
    if (!h.ok || !mounted) return;
    kabar(context, 'Selesai: ${h.data!['dataInduk']} kolom Data Induk, ${h.data!['biodata']} kolom biodata.');
    setState(() => _p = null);
  }

  // v1.98.3: baris lembar SISWA yang belum ada di Data Induk -> warga belajar status Calon
  Future<void> _daftarkan(Map<String, dynamic> c) async {
    if (!await konfirmasi(context, 'Daftarkan sebagai Calon?',
        '${teks(c['nama'])} (${teks(c['namaRombel'], teks(c['program'], '-'))}) akan ditambahkan ke Data Induk dengan status Calon, '
        'memakai data dari form. Akun belajar dibuat setelah Admin mengaktifkannya di Data Induk.', ya: 'Daftarkan')) {
      return;
    }
    if (!mounted) return;
    final h = await jalankan(context, () async => peta(await Api.instance('waAdminImporPemutakhiranCalon', [_t, _url.text.trim(), [teks(c['idForm'])]], const Duration(minutes: 3))),
        teksProses: 'Mendaftarkan...');
    if (!h.ok || !mounted) return;
    final d = daftar(h.data!['didaftarkan']);
    kabar(context, d.isEmpty ? 'Tidak ada yang didaftarkan (NIK sudah ada di Data Induk).' : '${teks(c['nama'])} didaftarkan sebagai Calon.');
    await _pratinjau();
  }

  @override
  Widget build(BuildContext context) {
    final p = _p;
    final cs = Theme.of(context).colorScheme;
    final hitung = peta(p?['hitung']);
    final rencana = daftar(p?['rencana']).map(peta).toList();
    final ditolak = daftar(p?['ditolak']).map(teks).toList();
    final calon = daftar(p?['calon']).map(peta).toList();
    return Scaffold(
      appBar: AppBar(title: const Text('Lengkapi dari Pemutakhiran')),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 32), children: [
        Card(
          color: cs.primaryContainer,
          child: const Padding(
            padding: EdgeInsets.all(14),
            child: Text('Mengisi kolom yang masih KOSONG di Data Induk (NIK, NISN, tempat lahir, jenis kelamin, No HP) dan Biodata '
                '(agama, alamat, sekolah asal, orang tua) dari lembar SISWA spreadsheet pemutakhiran data. '
                'Data yang sudah ada tidak pernah ditimpa; isian tidak wajar (tanggal/NIK/nama janggal) ditolak.'),
          ),
        ),
        const SizedBox(height: 8),
        TextField(controller: _url, decoration: const InputDecoration(labelText: 'Tautan Google Spreadsheet pemutakhiran', isDense: true)),
        const SizedBox(height: 8),
        FilledButton.icon(onPressed: _pratinjau, icon: const Icon(Icons.preview_rounded), label: const Text('Pratinjau')),
        if (p != null) ...[
          const SizedBox(height: 12),
          Text('${angka(p['baris'])} baris dibaca · ${angka(p['siswa'])} siswa akan dilengkapi (${angka(p['kolom'])} kolom)',
              style: const TextStyle(fontWeight: FontWeight.w800)),
          const SizedBox(height: 6),
          Wrap(spacing: 6, runSpacing: 6, children: [for (final e in hitung.entries) Lencana('${e.key}: ${e.value}')]),
          const SizedBox(height: 8),
          if (rencana.isNotEmpty) FilledButton.icon(onPressed: _terapkan, icon: const Icon(Icons.done_all_rounded), label: Text('Lengkapi ${angka(p['kolom'])} kolom')),
          const JudulBagian('Yang akan diisi'),
          if (rencana.isEmpty) const Kosong(pesan: 'Tidak ada kolom kosong yang bisa dilengkapi.'),
          for (final x in rencana)
            Card(
              margin: const EdgeInsets.symmetric(vertical: 3),
              child: ExpansionTile(
                dense: true,
                title: Text('${teks(x['nama'])} · ${teks(x['rombel'])}'),
                subtitle: Text(daftar(x['isi']).map(peta).map((u) => teks(u['label'])).join(', ')),
                childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                expandedCrossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final u in daftar(x['isi']).map(peta)) Text('${teks(u['label'])}: ${teks(u['nilai'])}', style: const TextStyle(fontSize: 12.5)),
                ],
              ),
            ),
          if (ditolak.isNotEmpty) ...[
            JudulBagian('Ditolak / dilewati (${ditolak.length})', sub: 'Periksa manual; tidak ada yang diubah.'),
            for (final s in ditolak) Padding(padding: const EdgeInsets.only(bottom: 2), child: Text('• $s', style: const TextStyle(fontSize: 12.5))),
          ],
          if (calon.isNotEmpty) ...[
            JudulBagian('Calon pendaftar: belum ada di Data Induk (${calon.length})', sub: 'Pendaftar lewat form lama. Periksa lalu daftarkan satu per satu.'),
            for (final c in calon)
              Card(
                margin: const EdgeInsets.symmetric(vertical: 3),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('${teks(c['nama'])} · ${teks(c['namaRombel'], teks(c['program'], '-'))}', style: const TextStyle(fontWeight: FontWeight.w700)),
                    Text(
                        [
                          'lahir ${teks(c['tgl'], '-')}',
                          if (teks(c['jk']).isNotEmpty) teks(c['jk']),
                          'NIK ${teks(c['nik']).isEmpty ? '-' : 'ada'}',
                          'NISN ${teks(c['nisn']).isEmpty ? '-' : 'ada'}',
                          if (teks(c['diisi']).isNotEmpty) 'mengisi ${teks(c['diisi'])}',
                        ].join(' · '),
                        style: const TextStyle(fontSize: 12.5)),
                    const SizedBox(height: 4),
                    Row(children: [
                      Icon(c['lampiran'] == null ? Icons.attach_file_rounded : Icons.verified_rounded,
                          size: 16, color: c['lampiran'] == null ? cs.outline : (teks(peta(c['lampiran'])['status']) == 'Terverifikasi' ? Colors.green.shade700 : Colors.orange.shade800)),
                      const SizedBox(width: 4),
                      Expanded(
                          child: Text(c['lampiran'] == null ? 'Tanpa lampiran' : 'Lampiran: ${teks(peta(c['lampiran'])['status'], '-')}', style: const TextStyle(fontSize: 12.5))),
                      if (c['lampiran'] != null && teks(peta(c['lampiran'])['url']).isNotEmpty)
                        TextButton(
                          onPressed: () => launchUrl(Uri.parse(teks(peta(c['lampiran'])['url'])), mode: LaunchMode.externalApplication),
                          child: const Text('Buka berkas'),
                        ),
                    ]),
                    const SizedBox(height: 4),
                    FilledButton.tonalIcon(onPressed: () => _daftarkan(c), icon: const Icon(Icons.person_add_alt_1_rounded), label: const Text('Daftarkan sebagai Calon')),
                  ]),
                ),
              ),
          ],
        ],
      ]),
    );
  }
}
