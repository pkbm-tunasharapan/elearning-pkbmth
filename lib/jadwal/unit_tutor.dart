import 'package:flutter/material.dart';

import '../api.dart';
import '../session.dart';
import '../widgets.dart';

String? get _t => Sesi.instance.token;

/// v1.201.0: unit yang dipegang tiap tutor (boleh lebih dari satu). Siswa Reguler maupun Flexi berlabel unit itu menjadi tanggung jawabnya.
/// [data] = hasil waStafPengampuDaftar. Mengembalikan true bila ada penugasan yang diubah.
class UnitTutorScreen extends StatefulWidget {
  const UnitTutorScreen({super.key, required this.data});
  final Map<String, dynamic> data;

  @override
  State<UnitTutorScreen> createState() => _UnitTutorScreenState();
}

class _UnitTutorScreenState extends State<UnitTutorScreen> {
  late Map<String, dynamic> _d = widget.data;
  bool _berubah = false;
  String _cari = '';

  /// idTutor -> idUnit -> jumlah kelas yang dipegang (hanya unit yang ada siswanya).
  Map<String, Map<String, int>> _hitung() {
    final out = <String, Map<String, int>>{};
    for (final k in daftar(_d['item']).map(peta)) {
      for (final u in daftar(k['unit']).map(peta)) {
        final t = teks(u['idOnline']);
        if (t.isEmpty || u['adaSiswa'] != true) continue;
        final m = out.putIfAbsent(t, () => {});
        m[teks(u['unit'])] = (m[teks(u['unit'])] ?? 0) + 1;
      }
    }
    return out;
  }

  Future<void> _atur(Map<String, dynamic> tutor, Set<String> kini) async {
    final ok = await Navigator.of(context).push<bool>(MaterialPageRoute(
      builder: (_) => _AturUnitTutor(
        tutor: tutor,
        kini: kini,
        unit: daftar(_d['unit']).map(peta).toList(),
        semuaTutor: daftar(_d['tutor']).map(peta).toList(),
      ),
    ));
    if (ok != true || !mounted) return;
    _berubah = true;
    final r = await jalankan(context, () async => peta(await Api.instance('waStafPengampuDaftar', [_t], const Duration(minutes: 2))), teksProses: 'Memuat penugasan...');
    if (r.ok && r.data != null && mounted) setState(() => _d = r.data!);
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final unit = daftar(_d['unit']).map(peta).toList();
    final hitung = _hitung();
    final q = _cari.toLowerCase();
    final tutor = daftar(_d['tutor']).map(peta).where((t) => hitung.containsKey(teks(t['id'])) && teks(t['nama']).toLowerCase().contains(q)).toList();
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (keluar, _) {
        if (!keluar) Navigator.of(context).pop(_berubah);
      },
      child: Scaffold(
        appBar: AppBar(title: const Text('Unit per tutor')),
        body: ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 32), children: [
          const Card(
            child: Padding(
              padding: EdgeInsets.all(14),
              child: Text(
                  'Tutor hanya melihat dan menilai siswa berlabel unit yang dipegangnya, baik Reguler maupun Flexi. Satu tutor boleh memegang beberapa unit. '
                  'Label unit siswa diatur di menu Unit Belajar. Jadwal tatap muka diatur terpisah di tab Pemetaan.',
                  style: TextStyle(fontSize: 12.5)),
            ),
          ),
          const SizedBox(height: 6),
          TextField(
            decoration: const InputDecoration(prefixIcon: Icon(Icons.search_rounded), hintText: 'Cari tutor', isDense: true),
            onChanged: (v) => setState(() => _cari = v.trim()),
          ),
          const SizedBox(height: 6),
          if (tutor.isEmpty) const Kosong(pesan: 'Belum ada tutor yang ditugaskan.', ikon: Icons.person_search_rounded),
          for (final t in tutor)
            Card(
              child: ListTile(
                leading: const Icon(Icons.person_rounded),
                title: Text(teks(t['nama']), style: const TextStyle(fontWeight: FontWeight.w800)),
                subtitle: Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Wrap(spacing: 6, runSpacing: 4, children: [
                    for (final u in unit)
                      if ((hitung[teks(t['id'])]![teks(u['id'])] ?? 0) > 0)
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(color: cs.secondaryContainer, borderRadius: BorderRadius.circular(8)),
                          child: Text('${teks(u['nama'])} · ${hitung[teks(t['id'])]![teks(u['id'])]} kelas', style: TextStyle(fontSize: 11.5, color: cs.onSecondaryContainer)),
                        ),
                  ]),
                ),
                trailing: _d['ubah'] == true ? const Icon(Icons.edit_rounded, size: 18) : null,
                onTap: _d['ubah'] == true ? () => _atur(t, hitung[teks(t['id'])]!.keys.toSet()) : null,
              ),
            ),
        ]),
      ),
    );
  }
}

class _AturUnitTutor extends StatefulWidget {
  const _AturUnitTutor({required this.tutor, required this.kini, required this.unit, required this.semuaTutor});
  final Map<String, dynamic> tutor;
  final Set<String> kini;
  final List<Map<String, dynamic>> unit;
  final List<Map<String, dynamic>> semuaTutor;

  @override
  State<_AturUnitTutor> createState() => _AturUnitTutorState();
}

class _AturUnitTutorState extends State<_AturUnitTutor> {
  late final Set<String> _pilih = {...widget.kini};
  bool _ambil = false;
  String _pengganti = '';
  Map<String, dynamic>? _p;

  Map<String, dynamic> get _isi => {'idTutor': teks(widget.tutor['id']), 'unit': _pilih.toList(), 'ambilAlih': _ambil, 'pengganti': _pengganti};

  void _ganti(VoidCallback f) => setState(() {
        f();
        _p = null;   // pratinjau lama tidak berlaku lagi
      });

  Future<void> _periksa() async {
    final r = await jalankan(context, () async => peta(await Api.instance('waStafPengampuUnitPratinjau', [_t, _isi], const Duration(minutes: 2))), teksProses: 'Memeriksa penugasan...');
    if (r.ok && r.data != null && mounted) setState(() => _p = r.data);
  }

  Future<void> _simpan() async {
    final kosong = daftar(_p!['kosong']).length;
    if (kosong > 0 &&
        !await konfirmasi(context, 'Ada kelas tanpa tutor', '$kosong kelas di unit yang dilepas belum punya tutor, jadi siswanya belum ada yang menilai. Tetap simpan?', ya: 'Tetap simpan')) {
      return;
    }
    if (!mounted) return;
    final r = await jalankan(context, () async => peta(await Api.instance('waStafPengampuUnitTerapkan', [_t, _isi, teks(_p!['sidik'])], const Duration(minutes: 3))),
        teksProses: 'Menyimpan penugasan...');
    if (!r.ok || !mounted) return;
    final tanpa = daftar(r.data?['tanpaAkun']).map((e) => teks(e)).toList();
    kabar(context, 'Unit ${teks(widget.tutor['nama'])} diperbarui.${tanpa.isEmpty ? '' : ' Belum punya akun Tutor: ${tanpa.join(', ')}.'}');
    Navigator.of(context).pop(true);
  }

  Widget _bagian(String judul, String sub, List<Map<String, dynamic>> isi, IconData ikon, Color warna, String Function(Map<String, dynamic>) ket) =>
      Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        JudulBagian(judul, sub: sub),
        Card(
          child: Column(children: [
            for (final x in isi)
              ListTile(dense: true, leading: Icon(ikon, color: warna), title: Text('${teks(x['kelas'])} · ${teks(x['unit'])}'), subtitle: Text('${ket(x)} · ${angka(x['siswa'])} siswa')),
          ]),
        ),
      ]);

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final p = _p;
    final ubah = daftar(p?['ubah']).map(peta).toList();
    final tetap = daftar(p?['tetapLain']).map(peta).toList();
    final kosong = daftar(p?['kosong']).map(peta).toList();
    final lain = widget.semuaTutor.where((t) => teks(t['id']) != teks(widget.tutor['id'])).toList();
    return Scaffold(
      appBar: AppBar(title: Text(teks(widget.tutor['nama']))),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 100), children: [
        JudulBagian('Unit yang dipegang', sub: 'boleh lebih dari satu'),
        Card(
          child: Column(children: [
            for (final u in widget.unit)
              CheckboxListTile(
                value: _pilih.contains(teks(u['id'])),
                title: Text(teks(u['nama'])),
                onChanged: (v) => _ganti(() => v == true ? _pilih.add(teks(u['id'])) : _pilih.remove(teks(u['id']))),
              ),
          ]),
        ),
        SwitchListTile(
          value: _ambil,
          title: const Text('Ambil alih dari tutor lain'),
          subtitle: const Text('Mati: unit yang sudah dipegang tutor lain di sebuah kelas dibiarkan.'),
          onChanged: (v) => _ganti(() => _ambil = v),
        ),
        const SizedBox(height: 6),
        DropdownButtonFormField<String>(
          initialValue: _pengganti,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Tutor pengganti untuk unit yang dilepas'),
          items: [
            const DropdownMenuItem(value: '', child: Text('Belum ditentukan')),
            for (final t in lain) DropdownMenuItem(value: teks(t['id']), child: Text(teks(t['nama']), overflow: TextOverflow.ellipsis)),
          ],
          onChanged: (v) => _ganti(() => _pengganti = v ?? ''),
        ),
        if (p != null) ...[
          const SizedBox(height: 10),
          Card(
            color: kosong.isEmpty ? cs.primaryContainer : cs.errorContainer,
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Text(
                  ubah.isEmpty
                      ? 'Tidak ada perubahan pada ${angka(p['kelas'])} kelas tutor ini.'
                      : '${ubah.length} penugasan berubah di ${angka(p['kelas'])} kelas${kosong.isEmpty ? '.' : ' · ${kosong.length} belum ada tutornya.'}',
                  style: const TextStyle(fontWeight: FontWeight.w700)),
            ),
          ),
          if (kosong.isNotEmpty)
            _bagian('Belum ada tutor', 'pilih tutor pengganti di atas', kosong, Icons.person_off_rounded, cs.error, (x) => 'Sebelumnya ${teks(x['lama'], 'kosong')}'),
          if (ubah.isNotEmpty)
            _bagian('Akan diubah', '${ubah.length} penugasan', ubah, Icons.swap_horiz_rounded, Colors.green, (x) => '${teks(x['lama'], 'kosong')} → ${teks(x['baru'], 'belum ada')}'),
          if (tetap.isNotEmpty)
            _bagian('Tetap dipegang tutor lain', 'nyalakan "Ambil alih" untuk memindahkan', tetap, Icons.person_rounded, cs.outline, (x) => teks(x['lama'])),
        ],
      ]),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: FilledButton.icon(
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
            onPressed: _pilih.isEmpty || (p != null && ubah.isEmpty) ? null : (p == null ? _periksa : _simpan),
            icon: Icon(p == null ? Icons.fact_check_rounded : Icons.save_rounded),
            label: Text(_pilih.isEmpty ? 'Pilih minimal satu unit' : (p == null ? 'Periksa perubahan' : (ubah.isEmpty ? 'Tidak ada perubahan' : 'Simpan ${ubah.length} perubahan'))),
          ),
        ),
      ),
    );
  }
}
