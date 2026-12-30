import 'package:flutter/material.dart';

import '../api.dart';
import '../session.dart';
import '../widgets.dart';

String? get _t => Sesi.instance.token;

/// Satu kelas di satu unit pada rencana pengampu.
class BarisRencana {
  BarisRencana(Map<String, dynamic> k, Map<String, dynamic> u)
      : idRombel = teks(k['idRombel']),
        kodeMapel = teks(k['kodeMapel']),
        mapel = teks(k['namaMapel']),
        rombel = teks(k['namaRombel']),
        unit = teks(u['unit']),
        namaUnit = teks(u['namaUnit']),
        siswa = angka(u['siswa']),
        lama = teks(u['lama']),
        baru = teks(u['baru']),
        tatapMuka = daftar(u['tatapMuka']).map((e) => teks(e)).toList();
  final String idRombel, kodeMapel, mapel, rombel, unit, namaUnit, lama, baru;
  final int siswa;
  final List<String> tatapMuka;
  String get kunci => '$idRombel|$kodeMapel|$unit';
  String get judul => '$mapel · $rombel';
  Map<String, dynamic> isi(String idTutor) => {'idRombel': idRombel, 'kodeMapel': kodeMapel, 'unit': unit, 'idTutor': idTutor};
}

List<BarisRencana> barisRencana(Map<String, dynamic> d) => [
      for (final k in daftar(d['item']).map(peta))
        for (final u in daftar(k['unit']).map(peta)) BarisRencana(k, u),
    ];

/// Perubahan yang dikirim saat pilihan seorang tutor disimpan: yang dicentang menjadi miliknya, yang dilepas dikosongkan.
List<Map<String, dynamic>> ubahanTutor(List<BarisRencana> semua, String idTutor, Set<String> pilih) => [
      for (final b in semua)
        if (pilih.contains(b.kunci) && b.baru != idTutor) b.isi(idTutor) else if (!pilih.contains(b.kunci) && b.baru == idTutor) b.isi(''),
    ];

/// v1.202.0: pemetaan ulang pengampu untuk semester berikutnya, terbuka setelah semester berjalan ditutup.
class RencanaPengampuScreen extends StatefulWidget {
  const RencanaPengampuScreen({super.key});

  @override
  State<RencanaPengampuScreen> createState() => _RencanaPengampuScreenState();
}

class _RencanaPengampuScreenState extends State<RencanaPengampuScreen> {
  Map<String, dynamic>? _d;
  String _galat = '', _cari = '';
  bool _perKelas = false, _hanyaKosong = false;

  @override
  void initState() {
    super.initState();
    _muat();
  }

  Future<void> _muat() async {
    try {
      final r = peta(await Api.instance('waStafRencanaPengampu', [_t], const Duration(minutes: 2)));
      if (mounted) {
        setState(() {
          _d = r;
          _galat = '';
        });
      }
    } on ApiException catch (e) {
      if (mounted) setState(() => _galat = e.ramah);
    }
  }

  String get _periode => '${teks(peta(_d?['periode'])['tahun'])}|${teks(peta(_d?['periode'])['semester'])}';
  String _smt(Object? p) => 'Semester ${teks(peta(p)['semester'])} ${teks(peta(p)['tahun'])}';
  String _nama(String id) => id.isEmpty ? 'belum ada' : teks(peta(_d?['nama'])[id], id);

  Future<bool> _simpan(List<Map<String, dynamic>> baris, String pesan) async {
    if (baris.isEmpty) return true;
    final r = await jalankan(context, () async => peta(await Api.instance('waStafRencanaPengampuSimpan', [_t, {'periode': _periode, 'baris': baris}], const Duration(minutes: 3))),
        teksProses: 'Menyimpan pemetaan...');
    if (!r.ok || r.data == null || !mounted) return false;
    setState(() => _d = r.data);
    kabar(context, pesan);
    return true;
  }

  Future<void> _aturTutor(Map<String, dynamic> t) async {
    final pilih = await Navigator.of(context).push<Set<String>>(MaterialPageRoute(
        builder: (_) => _PilihKelasTutor(id: teks(t['id']), nama: teks(t['nama']), baris: barisRencana(_d!), namaTutor: _nama, asal: _smt(_d!['asal']))));
    if (pilih == null || !mounted) return;
    await _simpan(ubahanTutor(barisRencana(_d!), teks(t['id']), pilih), 'Pengampu ${teks(t['nama'])} disimpan.');
  }

  Future<void> _aturKelas(BarisRencana b) async {
    final tutor = daftar(_d!['tutor']).map(peta).toList();
    final id = await showDialog<String>(
      context: context,
      builder: (c) => SimpleDialog(title: Text('${b.judul} · ${b.namaUnit}', style: const TextStyle(fontSize: 17)), children: [
        if (b.baru.isNotEmpty) SimpleDialogOption(onPressed: () => Navigator.pop(c, ''), child: const Text('Kosongkan')),
        for (final t in [...tutor.where((t) => teks(t['id']) == b.lama), ...tutor.where((t) => teks(t['id']) != b.lama)])
          SimpleDialogOption(
              onPressed: () => Navigator.pop(c, teks(t['id'])), child: Text('${teks(t['nama'])}${teks(t['id']) == b.lama ? ' (semester lalu)' : ''}')),
      ]),
    );
    if (id == null || id == b.baru || !mounted) return;
    await _simpan([b.isi(id)], 'Pengampu ${b.judul} disimpan.');
  }

  Future<void> _tetapkan() async {
    final kosong = angka(_d!['kosong']), langsung = _d!['langsung'] == true, smt = _smt(_d!['periode']);
    final ok = await konfirmasi(
        context,
        'Tetapkan pengampu $smt?',
        '${kosong > 0 ? '$kosong kelas belum punya tutor. Diskusi dan ujian siswanya belum ada yang menilai sampai diisi.\n\n' : ''}'
            '${langsung ? 'Pengampu baru berlaku dalam beberapa menit dan menggantikan pengampu semester lalu.' : 'Pengampu sekarang tetap bertugas sampai semester berganti. Setelah itu pengampu baru berlaku otomatis.'}',
        ya: 'Tetapkan');
    if (!ok || !mounted) return;
    final r = await jalankan(context, () async => peta(await Api.instance('waStafRencanaPengampuTetapkan', [_t, {'periode': _periode, 'kosong': kosong}], const Duration(minutes: 3))),
        teksProses: 'Menetapkan pengampu...');
    if (r.ok && r.data != null && mounted) setState(() => _d = r.data);
  }

  Future<void> _bukaLagi() async {
    final r = await jalankan(context, () async => peta(await Api.instance('waStafRencanaPengampuBukaLagi', [_t, {'periode': _periode}], const Duration(minutes: 2))), teksProses: 'Membuka lagi...');
    if (r.ok && r.data != null && mounted) setState(() => _d = r.data);
  }

  Widget _kepala(ColorScheme cs) {
    final d = _d!, tetap = peta(d['tetap']), total = angka(d['total']), isi = total - angka(d['kosong']), langsung = d['langsung'] == true, galat = teks(d['galat']);
    final kelola = d['kelola'] == true;
    return Card(
      color: tetap.isNotEmpty && galat.isEmpty ? cs.primaryContainer : null,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(_smt(d['periode']), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
          const SizedBox(height: 4),
          if (d['terbuka'] != true)
            Text('${_smt(d['asal'])} belum ditutup. Tutup dulu di Kesiapan Semester, lalu pengampu bisa dipetakan ulang di sini.')
          else ...[
            Text(galat.isNotEmpty
                ? 'Pengampu belum berhasil diberlakukan: $galat'
                : tetap.isNotEmpty
                    ? 'Ditetapkan oleh ${teks(tetap['oleh'])}, ${teks(tetap['pada'])}. ${langsung ? 'Sedang diberlakukan, biasanya selesai dalam beberapa menit.' : 'Berlaku otomatis begitu semester berganti.'}'
                    : 'Pemetaan dimulai dari kosong. Pengampu ${_smt(d['asal'])} ditampilkan sebagai acuan. Jadwal tatap muka diatur terpisah di tab Pemetaan.'),
            const SizedBox(height: 10),
            LinearProgressIndicator(value: total == 0 ? 0 : isi / total),
            const SizedBox(height: 6),
            Text('$isi dari $total kelas per unit sudah ada tutornya', style: const TextStyle(fontWeight: FontWeight.w700)),
            if (kelola) ...[
              const SizedBox(height: 10),
              Wrap(spacing: 8, runSpacing: 6, children: [
                if (tetap.isEmpty || galat.isNotEmpty)
                  FilledButton.icon(onPressed: isi == 0 ? null : _tetapkan, icon: const Icon(Icons.check_circle_rounded, size: 18), label: Text(galat.isEmpty ? 'Tetapkan pengampu' : 'Coba lagi')),
                if (tetap.isNotEmpty) OutlinedButton(onPressed: _bukaLagi, child: const Text('Ubah lagi')),
              ]),
            ],
          ],
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme, d = _d;
    Widget isi;
    if (d == null) {
      isi = _galat.isEmpty ? const Center(child: CircularProgressIndicator()) : PesanGalat(pesan: _galat, ulangi: _muat);
    } else {
      final semua = barisRencana(d), ubah = d['ubah'] == true, q = _cari.toLowerCase();
      final tutor = daftar(d['tutor']).map(peta).where((t) => teks(t['nama']).toLowerCase().contains(q)).toList()
        ..sort((a, b) {
          int n(Map<String, dynamic> t) => semua.any((x) => x.lama == teks(t['id']) || x.baru == teks(t['id'])) ? 0 : 1;
          return n(a) - n(b);
        });
      final kelas = semua
          .where((b) => (!_hanyaKosong || (b.baru.isEmpty && b.siswa > 0)) && '${b.judul} ${b.namaUnit} ${_nama(b.lama)} ${_nama(b.baru)}'.toLowerCase().contains(q))
          .toList();
      isi = RefreshIndicator(
        onRefresh: _muat,
        child: CustomScrollView(slivers: [
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            sliver: SliverList.list(children: [
              _kepala(cs),
              const SizedBox(height: 8),
              SegmentedButton<bool>(
                segments: const [ButtonSegment(value: false, label: Text('Per tutor')), ButtonSegment(value: true, label: Text('Per kelas'))],
                selected: {_perKelas},
                onSelectionChanged: (s) => setState(() => _perKelas = s.first),
              ),
              const SizedBox(height: 8),
              TextField(
                decoration: InputDecoration(prefixIcon: const Icon(Icons.search_rounded), hintText: _perKelas ? 'Cari mapel, rombel, unit, atau tutor' : 'Cari tutor', isDense: true),
                onChanged: (v) => setState(() => _cari = v.trim()),
              ),
              if (_perKelas)
                Align(
                  alignment: Alignment.centerLeft,
                  child: FilterChip(label: const Text('Belum ada tutor'), selected: _hanyaKosong, onSelected: (v) => setState(() => _hanyaKosong = v)),
                ),
              const SizedBox(height: 6),
              if (_perKelas ? kelas.isEmpty : tutor.isEmpty) const Kosong(pesan: 'Tidak ada yang cocok.', ikon: Icons.search_off_rounded),
            ]),
          ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
            sliver: _perKelas
                ? SliverList.builder(
                    itemCount: kelas.length,
                    itemBuilder: (_, i) {
                      final b = kelas[i];
                      return Card(
                        child: ListTile(
                          title: Text('${b.judul} · ${b.namaUnit}', style: const TextStyle(fontWeight: FontWeight.w700)),
                          subtitle: Text('Pengampu: ${_nama(b.baru)}\nSemester lalu: ${_nama(b.lama)} · ${b.siswa} siswa${b.tatapMuka.isEmpty ? '' : '\nTatap muka: ${b.tatapMuka.map(_nama).join(', ')}'}'),
                          leading: Icon(b.baru.isEmpty ? Icons.person_off_outlined : Icons.check_circle_rounded, color: b.baru.isEmpty ? (b.siswa > 0 ? cs.error : cs.outline) : Colors.green),
                          trailing: ubah ? const Icon(Icons.edit_rounded, size: 18) : null,
                          onTap: ubah ? () => _aturKelas(b) : null,
                        ),
                      );
                    })
                : SliverList.builder(
                    itemCount: tutor.length,
                    itemBuilder: (_, i) {
                      final t = tutor[i], id = teks(t['id']);
                      final lama = semua.where((b) => b.lama == id).toList(), baru = semua.where((b) => b.baru == id).length;
                      return Card(
                        child: ListTile(
                          leading: Icon(Icons.person_rounded, color: baru > 0 ? Colors.green : cs.outline),
                          title: Text(teks(t['nama']), style: const TextStyle(fontWeight: FontWeight.w800)),
                          subtitle: Text('${baru == 0 ? 'Belum dipetakan' : '$baru kelas dipetakan'}\n${lama.isEmpty ? 'Tidak mengampu semester lalu' : 'Semester lalu: ${ringkasAmpuan(lama)}'}'),
                          trailing: ubah ? const Icon(Icons.chevron_right_rounded) : null,
                          onTap: ubah ? () => _aturTutor(t) : null,
                        ),
                      );
                    }),
          ),
        ]),
      );
    }
    return Scaffold(appBar: AppBar(title: const Text('Pengampu Semester Berikutnya')), body: isi);
  }
}

/// "Matematika B7, B8 (Sampiran); Geografi C10 (Sampiran, Losari)".
String ringkasAmpuan(List<BarisRencana> baris) {
  final m = <String, (Set<String>, Set<String>)>{};
  for (final b in baris) {
    final x = m.putIfAbsent(b.mapel, () => (<String>{}, <String>{}));
    x.$1.add(b.rombel);
    x.$2.add(b.namaUnit);
  }
  return m.entries.map((e) => '${e.key} ${e.value.$1.join(', ')} (${e.value.$2.join(', ')})').join('; ');
}

class _PilihKelasTutor extends StatefulWidget {
  const _PilihKelasTutor({required this.id, required this.nama, required this.baris, required this.namaTutor, required this.asal});
  final String id, nama, asal;
  final List<BarisRencana> baris;
  final String Function(String id) namaTutor;

  @override
  State<_PilihKelasTutor> createState() => _PilihKelasTutorState();
}

class _PilihKelasTutorState extends State<_PilihKelasTutor> {
  late final Set<String> _pilih = {for (final b in widget.baris) if (b.baru == widget.id) b.kunci};
  String _cari = '';
  bool _terisi = false;

  Widget _baris(BarisRencana b) => CheckboxListTile(
        dense: true,
        value: _pilih.contains(b.kunci),
        title: Text('${b.judul} · ${b.namaUnit}'),
        subtitle: Text(b.baru.isNotEmpty && b.baru != widget.id ? 'Sudah dipetakan ke ${widget.namaTutor(b.baru)}. Mencentang akan memindahkannya.' : '${b.siswa} siswa'),
        onChanged: (v) => setState(() => v == true ? _pilih.add(b.kunci) : _pilih.remove(b.kunci)),
      );

  Widget _semua(List<BarisRencana> l) {
    final penuh = l.every((b) => _pilih.contains(b.kunci));
    return TextButton(
        onPressed: () => setState(() => penuh ? _pilih.removeAll(l.map((b) => b.kunci)) : _pilih.addAll(l.map((b) => b.kunci))), child: Text(penuh ? 'Kosongkan' : 'Pilih semua'));
  }

  @override
  Widget build(BuildContext context) {
    final q = _cari.toLowerCase();
    bool cocok(BarisRencana b) => '${b.judul} ${b.namaUnit}'.toLowerCase().contains(q);
    final lama = widget.baris.where((b) => b.lama == widget.id && cocok(b)).toList();
    final lain = widget.baris.where((b) => b.lama != widget.id && cocok(b) && (_terisi || b.baru.isEmpty || b.baru == widget.id || _pilih.contains(b.kunci))).toList();
    final ubah = ubahanTutor(widget.baris, widget.id, _pilih).length;
    return Scaffold(
      appBar: AppBar(title: Text(widget.nama)),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 32), children: [
        TextField(
          decoration: const InputDecoration(prefixIcon: Icon(Icons.search_rounded), hintText: 'Cari mapel, rombel, atau unit', isDense: true),
          onChanged: (v) => setState(() => _cari = v.trim()),
        ),
        JudulBagian('Ampuan ${widget.asal}', aksi: lama.isEmpty ? null : _semua(lama)),
        if (lama.isEmpty) const Text('Tidak ada.') else Card(child: Column(children: [for (final b in lama) _baris(b)])),
        JudulBagian('Kelas lain', aksi: lain.isEmpty || q.isEmpty ? null : _semua(lain)),
        SwitchListTile(
            dense: true, value: _terisi, title: const Text('Tampilkan yang sudah dipetakan ke tutor lain'), onChanged: (v) => setState(() => _terisi = v)),
        if (lain.isEmpty) const Text('Tidak ada kelas yang cocok.') else Card(child: Column(children: [for (final b in lain) _baris(b)])),
      ]),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: FilledButton.icon(
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
            onPressed: ubah == 0 ? null : () => Navigator.pop(context, _pilih),
            icon: const Icon(Icons.save_rounded),
            label: Text(ubah == 0 ? 'Tidak ada perubahan' : 'Simpan ${_pilih.length} kelas'),
          ),
        ),
      ),
    );
  }
}
