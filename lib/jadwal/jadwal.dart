import 'package:flutter/material.dart';

import '../absensi/umum.dart';
import '../api.dart';
import '../session.dart';
import '../theme.dart';
import '../widgets.dart';
import 'cetak_jadwal.dart';
import 'jam_tutor.dart';
import 'pengampu.dart';

String? get _t => Sesi.instance.token;
/// Satu entri per rombel·mapel (data kelas bisa ganda dari SIM & e-Learning).
List<Map<String, dynamic>> unikKelas(Iterable<Map<String, dynamic>> l) {
  final m = <String, Map<String, dynamic>>{};
  for (final k in l) {
    final key = '${teks(k['idRombel'])}|${teks(k['kodeMapel'])}';
    if (!m.containsKey(key) || (teks(m[key]!['idTutor']).isEmpty && teks(k['idTutor']).isNotEmpty)) m[key] = k;
  }
  return m.values.toList()..sort((a, b) => '${teks(a['namaRombel'])}${teks(a['namaMapel'])}'.compareTo('${teks(b['namaRombel'])}${teks(b['namaMapel'])}'));
}

const hariMinggu = ['Senin', 'Selasa', 'Rabu', 'Kamis', 'Jumat', 'Sabtu', 'Minggu'];

/// v1.76.0: pola minggu dalam bulan ('' = setiap minggu, '1,3', '2,4'). Minggu ke-5 (tgl 29–31) ikut minggu 1 & 3.
const pilihanMinggu = [('', 'Setiap minggu'), ('1,3', 'Minggu ke-1 & 3'), ('2,4', 'Minggu ke-2 & 4')];
String teksMinggu(String m) => m.isEmpty ? '' : 'minggu ke-${m.replaceAll(',', ' & ')}';

/// Jadwal tatap muka: hari ini (dengan status absen tutor) dan pemetaan mingguan.
class JadwalScreen extends StatefulWidget {
  const JadwalScreen({super.key});

  @override
  State<JadwalScreen> createState() => _JadwalScreenState();
}

class _JadwalScreenState extends State<JadwalScreen> {
  int _tab = 0;
  static const _peranPengampu = ['Admin', 'Kepala Sekolah', 'Superadmin', 'Front Office', 'Koordinator Kurikulum'];
  bool get _lihatPengampu => _peranPengampu.contains(Sesi.instance.peran);
  String _tgl = tglIso(DateTime.now());
  int _v = 0;
  /// v1.208.0: jadwal diatur di Pengampu. Ketuk jadwal = buka hari & jam tutornya; jadwal satu tanggal dibuka di Per tanggal.
  Future<void> _buka(Map<String, dynamic> d, Map<String, dynamic> x) async {
    final dari = teks(x['dari']);
    if (dari.isNotEmpty && dari == teks(x['sampai'])) {
      return setState(() {
        _tgl = dari;
        _tab = 0;
      });
    }
    final berikut = daftar(x['idBerikut']).map((e) => teks(e)).toList(), nanti = teks(d['ganti']).isNotEmpty;
    final id = berikut.isNotEmpty ? berikut.first : teks(x['idTutor']);
    final nama = teks(daftar(d['tutor']).map(peta).where((t) => teks(t['id']) == id).firstOrNull?['nama'], teks(x['namaTutor']));
    await Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) => JamTutorScreen(idTutor: id, nama: nama, lanjut: nanti)));
    if (mounted) setState(() => _v++);
  }

  /// Tutor pengganti untuk satu tanggal, atau pertemuannya ditiadakan. Rombel yang digabung ikut semua.
  Future<void> _pengganti(Map<String, dynamic> d, Map<String, dynamic> x) async {
    final sama = daftar(d['jadwal']).map(peta).where((y) => const ['idTutor', 'kodeMapel', 'mulai', 'selesai', 'unit'].every((k) => teks(y[k]) == teks(x[k]))).toList();
    final judul = '${teks(x['namaMapel'])} · ${sama.map((y) => teks(y['namaRombel'])).join(', ')}';
    final id = await showDialog<String>(
      context: context,
      builder: (c) => SimpleDialog(title: Text('$judul\n${teks(d['hari'])}, ${tglIndo(_tgl)}', style: const TextStyle(fontSize: 17)), children: [
        const Padding(padding: EdgeInsets.fromLTRB(24, 0, 24, 8), child: Text('Pilih tutor pengganti. Hanya berlaku untuk tanggal ini.')),
        for (final t in daftar(d['tutor']).map(peta))
          if (teks(t['id']) != teks(x['idTutor'])) SimpleDialogOption(onPressed: () => Navigator.pop(c, teks(t['id'])), child: Text(teks(t['nama']))),
        SimpleDialogOption(onPressed: () => Navigator.pop(c, ''), child: Text('Tiadakan pertemuan ini', style: TextStyle(color: Theme.of(c).colorScheme.error))),
      ]),
    );
    if (id == null || !mounted) return;
    if (id.isEmpty && !await konfirmasi(context, 'Tiadakan pertemuan?', '$judul pada ${tglIndo(_tgl)} tidak diadakan. Pertemuan lainnya tetap.', ya: 'Tiadakan')) return;
    if (!mounted) return;
    final r = await jalankan(context, () => Api.instance('waStafPemetaanPenggantiSimpan', [_t, {'id': {for (final y in sama) teks(y['id'])}.toList(), 'tanggal': _tgl, 'idTutor': id}], const Duration(minutes: 2)),
        teksProses: 'Menyimpan & memeriksa bentrok...');
    if (!r.ok || !mounted) return;
    kabar(context, id.isEmpty ? 'Pertemuan ditiadakan.' : 'Tutor pengganti disimpan.');
    setState(() => _v++);
  }

  Future<void> _tambahPertemuan() async {
    final r = await jalankan(context, () async => peta(await Api.instance('waStafPemetaanDaftar', [_t], const Duration(minutes: 2))), teksProses: 'Menyiapkan formulir...');
    if (!r.ok || r.data == null || !mounted) return;
    final ok = await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => FormPertemuan(data: r.data!, tanggal: _tgl)));
    if (ok == true && mounted) setState(() => _v++);
  }

  Widget _item(Map<String, dynamic> x, {bool status = false, Map<String, dynamic>? data, VoidCallback? ketuk}) {
    final cs = Theme.of(context).colorScheme;
    return ListTile(
      onTap: ketuk,
      leading: Container(
        width: 62,
        padding: const EdgeInsets.symmetric(vertical: 6),
        decoration: BoxDecoration(color: Gaya.ungu.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(12)),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(teks(x['mulai']), style: const TextStyle(fontWeight: FontWeight.w800)),
          Text(teks(x['selesai']), style: TextStyle(fontSize: 11.5, color: cs.onSurfaceVariant)),
        ]),
      ),
      title: Text('${teks(x['namaMapel'])} · ${teks(x['namaRombel'])}', maxLines: 2, overflow: TextOverflow.ellipsis),
      subtitle: Text([teks(x['namaTutor']), if (teks(x['namaUnit']).isNotEmpty) teks(x['namaUnit']), if (teks(x['slot']).isNotEmpty) teks(x['slot']),
        if (!status && teks(x['minggu']).isNotEmpty) teksMinggu(teks(x['minggu'])),
        if (teks(x['teksLokasi']).isNotEmpty) '📍 ${teks(x['teksLokasi'])}', if (!status && teks(x['dari']).compareTo(tglIso(DateTime.now())) > 0) 'mulai ${tglIndo(teks(x['dari']))}',
        if (!status && teks(x['sampai']).isNotEmpty) 's.d. ${tglIndo(teks(x['sampai']))}', if (!status && teks(x['berikut']).isNotEmpty) 'mulai ${tglIndo(teks(data?['ganti']))}: ${teks(x['berikut'])}'].join(' · ')),
      trailing: status
          ? Wrap(crossAxisAlignment: WrapCrossAlignment.center, children: [
              Lencana(x['hadir'] == true ? 'Hadir ${teks(x['jamHadir'])}' : 'Belum absen', warna: x['hadir'] == true ? Colors.green : cs.outline),
              if (ketuk != null) const Icon(Icons.chevron_right_rounded),
            ])
          : (ketuk == null ? null : const Icon(Icons.chevron_right_rounded)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Column(children: [
      Container(
        color: cs.surfaceContainerLowest,
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
        child: SegmentedButton<int>(
          segments: [
            const ButtonSegment(value: 0, label: Text('Per tanggal'), icon: Icon(Icons.today_rounded)),
            const ButtonSegment(value: 1, label: Text('Jadwal mingguan'), icon: Icon(Icons.view_week_rounded)),
            // v1.206.0: satu daftar pengampu (Admin, KS, Superadmin, FO, Koordinator Kurikulum)
            if (_lihatPengampu) const ButtonSegment(value: 2, label: Text('Pengampu'), icon: Icon(Icons.cast_for_education_rounded)),
          ],
          selected: {_tab},
          onSelectionChanged: (s) => setState(() => _tab = s.first),
        ),
      ),
      Expanded(
        child: _tab == 2
            ? const PengampuTab()
            : _tab == 0
            ? Muatan<Map<String, dynamic>>(
                key: ValueKey('h|$_tgl|$_v'),
                muat: () async => peta(await Api.instance('waStafJadwalHari', [_t, _tgl])),
                bangun: (context, d, _) {
                  final j = daftar(d['jadwal']).map(peta).toList();
                  return ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 32), children: [
                    Row(children: [
                      IconButton(onPressed: () => setState(() => _tgl = tglIso(DateTime.parse(_tgl).subtract(const Duration(days: 1)))), icon: const Icon(Icons.chevron_left_rounded)),
                      Expanded(
                        child: TextButton(
                          onPressed: () async {
                            final n = DateTime.now();
                            final p = await showDatePicker(context: context, firstDate: DateTime(n.year - 1), lastDate: DateTime(n.year + 1), initialDate: DateTime.parse(_tgl));
                            if (p != null) setState(() => _tgl = tglIso(p));
                          },
                          child: Text('${teks(d['hari'])}, ${tglIndo(_tgl)}', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
                        ),
                      ),
                      IconButton(onPressed: () => setState(() => _tgl = tglIso(DateTime.parse(_tgl).add(const Duration(days: 1)))), icon: const Icon(Icons.chevron_right_rounded)),
                    ]),
                    if (j.isEmpty) const Kosong(pesan: 'Tidak ada jadwal tatap muka pada tanggal ini.', ikon: Icons.event_available_rounded),
                    if (j.isNotEmpty)
                      Card(child: Column(children: [for (final x in j) _item(x, status: true, ketuk: d['kelola'] == true && x['hadir'] != true ? () => _pengganti(d, x) : null)])),
                    if (d['kelola'] == true) ...[
                      if (j.isNotEmpty) const Padding(padding: EdgeInsets.only(top: 6), child: Text('Ketuk jadwal untuk memilih tutor pengganti atau meniadakan pertemuan tanggal ini.')),
                      const SizedBox(height: 10),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: OutlinedButton.icon(onPressed: _tambahPertemuan, icon: const Icon(Icons.add_rounded, size: 18), label: const Text('Tambah pertemuan tanggal ini')),
                      ),
                    ],
                  ]);
                },
              )
            : Muatan<Map<String, dynamic>>(
                key: ValueKey('m|$_v'),
                muat: () async => peta(await Api.instance('waStafPemetaanDaftar', [_t])),
                bangun: (context, d, _) {
                  final pm = daftar(d['pemetaan']).map(peta).toList();
                  final kelola = d['kelola'] == true;
                  return ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 32), children: [
                    if (kelola)
                      Card(
                        child: ListTile(
                          leading: const Icon(Icons.info_outline_rounded),
                          title: const Text('Jadwal diatur di Pengampu'),
                          subtitle: const Text('Halaman ini untuk melihat dan mencetak. Ketuk jadwal untuk mengubah hari, jam, atau ruangnya.'),
                          trailing: TextButton(onPressed: () => setState(() => _tab = 2), child: const Text('Buka Pengampu')),
                        ),
                      ),
                    if (pm.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: OutlinedButton.icon(
                          onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const CetakJadwalScreen())),
                          icon: const Icon(Icons.print_rounded, size: 18),
                          label: const Text('Cetak jadwal (PDF / Excel)'),
                        ),
                      ),
                    if (pm.isEmpty) Kosong(pesan: kelola ? 'Belum ada jadwal tatap muka. Atur di Pengampu.' : 'Belum ada jadwal tatap muka untuk Anda.', ikon: Icons.event_note_rounded),
                    for (final h in hariMinggu)
                      if (pm.any((x) => x['hari'] == h)) ...[
                        JudulBagian(h, sub: '${pm.where((x) => x['hari'] == h).length} jadwal'),
                        Card(child: Column(children: [for (final x in pm.where((x) => x['hari'] == h)) _item(x, data: d, ketuk: kelola ? () => _buka(d, x) : null)])),
                      ],
                  ]);
                },
              ),
      ),
    ]);
  }
}

/// v1.208.0: pertemuan tambahan untuk satu tanggal (Admin & Kepala Sekolah). Jadwal tetap diatur di Pengampu.
class FormPertemuan extends StatefulWidget {
  const FormPertemuan({super.key, required this.data, required this.tanggal});
  final Map<String, dynamic> data;
  final String tanggal;

  @override
  State<FormPertemuan> createState() => _FormPertemuanState();
}

class _FormPertemuanState extends State<FormPertemuan> {
  String? _tutor, _mapel;
  late final List<Map<String, dynamic>> _slotList = daftar(peta(widget.data['aturan'])['slot']).map(peta).toList();
  late String? _slot = _slotList.isEmpty ? null : teks(_slotList.first['id']);
  final Set<String> _rombel = {}, _unit = {};
  String _ruang = '';
  final _lokasi = TextEditingController();

  @override
  void dispose() {
    _lokasi.dispose();
    super.dispose();
  }

  Future<void> _simpan() async {
    if (_tutor == null || _mapel == null || _slot == null || _rombel.isEmpty) return kabar(context, 'Pilih tutor, mapel, rombel, dan jam.', galat: true);
    final r = await jalankan(
        context,
        () => Api.instance('waStafPemetaanSimpanBanyak', [
              _t,
              {
                'idTutor': _tutor, 'kodeMapel': _mapel, 'rombel': _rombel.toList(), 'slot': _slot, 'unit': _unit.toList(), 'tunggal': true, 'minggu': '',
                'dari': widget.tanggal, 'sampai': widget.tanggal, ...PilihRuang.isi(_ruang, _lokasi.text),
              }
            ]),
        teksProses: 'Menyimpan & memeriksa bentrok...');
    if (!r.ok || !mounted) return;
    kabar(context, 'Pertemuan ${tglIndo(widget.tanggal)} ditambahkan.');
    Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final kelas = unikKelas(daftar(widget.data['kelas']).map(peta));
    final mapel = {for (final k in kelas) teks(k['kodeMapel']): teks(k['namaMapel'])}.entries.toList()..sort((a, b) => a.value.compareTo(b.value));
    Widget judul(String s) => Padding(padding: const EdgeInsets.only(top: 16, bottom: 6), child: Text(s, style: const TextStyle(fontWeight: FontWeight.w800)));
    return Scaffold(
      appBar: AppBar(title: Text('Tambah pertemuan · ${tglIndo(widget.tanggal)}')),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 16, 16, 32), children: [
        DropdownButtonFormField<String>(
          isExpanded: true,
          initialValue: _tutor,
          decoration: const InputDecoration(labelText: 'Tutor'),
          items: [for (final t in daftar(widget.data['tutor']).map(peta)) DropdownMenuItem(value: teks(t['id']), child: Text(teks(t['nama'])))],
          onChanged: (v) => setState(() => _tutor = v),
        ),
        const SizedBox(height: 12),
        DropdownButtonFormField<String>(
          isExpanded: true,
          initialValue: _mapel,
          decoration: const InputDecoration(labelText: 'Mapel'),
          items: [for (final m in mapel) DropdownMenuItem(value: m.key, child: Text(m.value, overflow: TextOverflow.ellipsis))],
          onChanged: (v) => setState(() {
            _mapel = v;
            _rombel.clear();
          }),
        ),
        if (_mapel != null) ...[
          judul('Rombel'),
          Wrap(spacing: 8, runSpacing: 6, children: [
            for (final k in kelas.where((k) => teks(k['kodeMapel']) == _mapel))
              FilterChip(
                label: Text(teks(k['namaRombel'])),
                selected: _rombel.contains(teks(k['idRombel'])),
                onSelected: (v) => setState(() => v ? _rombel.add(teks(k['idRombel'])) : _rombel.remove(teks(k['idRombel']))),
              ),
          ]),
        ],
        judul('Unit'),
        Wrap(spacing: 8, runSpacing: 6, children: [
          for (final u in daftar(widget.data['unit']).map(peta))
            FilterChip(label: Text(teks(u['nama'])), selected: _unit.contains(teks(u['id'])), onSelected: (v) => setState(() => v ? _unit.add(teks(u['id'])) : _unit.remove(teks(u['id'])))),
        ]),
        if (_unit.isEmpty) const Padding(padding: EdgeInsets.only(top: 4), child: Text('Tidak dipilih berarti semua siswa rombel.')),
        judul('Jam'),
        Wrap(spacing: 8, runSpacing: 6, children: [
          for (final s in _slotList)
            ChoiceChip(label: Text('${teks(s['nama'])} (${teks(s['mulai'])}–${teks(s['selesai'])})'), selected: _slot == teks(s['id']), onSelected: (_) => setState(() => _slot = teks(s['id']))),
        ]),
        const SizedBox(height: 16),
        PilihRuang(daftarRuang: daftar(widget.data['ruang']).map(peta).toList(), ruang: _ruang, lokasi: _lokasi, ganti: (v) => setState(() => _ruang = v)),
        const SizedBox(height: 20),
        FilledButton(style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)), onPressed: _simpan, child: const Text('Simpan')),
      ]),
    );
  }
}

/// Usulan jadwal: tutor mengajukan, Kepala Sekolah menyetujui/menolak.
class UsulanJadwalScreen extends StatefulWidget {
  const UsulanJadwalScreen({super.key});

  @override
  State<UsulanJadwalScreen> createState() => _UsulanJadwalScreenState();
}

class _UsulanJadwalScreenState extends State<UsulanJadwalScreen> {
  int _v = 0;
  bool get _tutor => Sesi.instance.peran == 'Tutor';

  Future<void> _ajukan() async {
    final ok = await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => const _FormUsulan()));
    if (ok == true && mounted) setState(() => _v++);
  }

  Future<void> _putus(Map<String, dynamic> u, bool setuju) async {
    final cat = await mintaTeks(context, setuju ? 'Setujui usulan?' : 'Tolak usulan?', label: 'Catatan (opsional)');
    if (cat == null || !mounted) return;
    final r = await jalankan(context, () => Api.instance('waStafUsulanPutus', [_t, teks(u['id']), setuju, cat]), teksProses: setuju ? 'Menyetujui & membuat jadwal...' : 'Menolak...');
    if (r.ok && mounted) setState(() => _v++);
  }

  @override
  Widget build(BuildContext context) {
    return Muatan<Map<String, dynamic>>(
      key: ValueKey(_v),
      muat: () async => peta(await Api.instance('waStafUsulanDaftar', [_t])),
      bangun: (context, d, _) {
        final us = daftar(d['usulan']).map(peta).toList();
        final boleh = d['bolehPutus'] == true;
        return Stack(children: [
          ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 100), children: [
            if (us.isEmpty) Kosong(pesan: _tutor ? 'Belum ada usulan. Ketuk "Usulkan jadwal".' : 'Belum ada usulan jadwal dari tutor.', ikon: Icons.edit_calendar_rounded),
            for (final u in us)
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [
                      Expanded(child: Text('${teks(u['namaMapel'])} · ${teks(u['namaRombel'])}', style: const TextStyle(fontWeight: FontWeight.w800))),
                      Lencana(teks(u['status']), warna: warnaStatusHadir(context, teks(u['status']))),
                    ]),
                    Text('${teks(u['hari'])} · ${teks(u['slot'])}${_tutor ? '' : ' · ${teks(u['namaTutor'])}'}'),
                    if (teks(u['catatan']).isNotEmpty) Text(teks(u['catatan']), style: const TextStyle(fontSize: 12.5)),
                    Text('Diajukan ${teks(u['diajukan'])}${teks(u['diputusOleh']).isNotEmpty ? ' · diputus ${teks(u['diputusOleh'])}' : ''}', style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.onSurfaceVariant)),
                    if (boleh && teks(u['status']) == 'Menunggu')
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Wrap(spacing: 8, children: [
                          FilledButton.tonal(onPressed: () => _putus(u, true), child: const Text('Setujui')),
                          OutlinedButton(onPressed: () => _putus(u, false), child: const Text('Tolak')),
                        ]),
                      ),
                  ]),
                ),
              ),
          ]),
          if (_tutor)
            Positioned(right: 16, bottom: 16, child: FloatingActionButton.extended(heroTag: 'usulJadwal', onPressed: _ajukan, icon: const Icon(Icons.add_rounded), label: const Text('Usulkan jadwal'))),
        ]);
      },
    );
  }
}

class _FormUsulan extends StatefulWidget {
  const _FormUsulan();

  @override
  State<_FormUsulan> createState() => _FormUsulanState();
}

class _FormUsulanState extends State<_FormUsulan> {
  String? _kelas;
  String _hari = 'Senin';
  String? _slot;
  final _catatan = TextEditingController();

  @override
  void dispose() {
    _catatan.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Usulkan jadwal')),
      body: Muatan<Map<String, dynamic>>(
        muat: () async => peta(await Api.instance('waStafPemetaanDaftar', [_t])),
        bangun: (context, d, _) {
          final kelas = unikKelas(daftar(d['kelas']).map(peta));
          final slot = daftar(peta(d['aturan'])['slot']).map(peta).toList();
          _slot ??= slot.isEmpty ? null : teks(slot.first['id']);
          if (kelas.isEmpty) return const Kosong(pesan: 'Anda belum mengampu kelas apa pun.');
          return ListView(padding: const EdgeInsets.all(16), children: [
            DropdownButtonFormField<String>(
              isExpanded: true,
              initialValue: _kelas,
              decoration: const InputDecoration(labelText: 'Rombel · Mapel'),
              items: [for (final k in kelas) DropdownMenuItem(value: '${teks(k['idRombel'])}|${teks(k['kodeMapel'])}', child: Text('${teks(k['namaRombel'])} · ${teks(k['namaMapel'])}', overflow: TextOverflow.ellipsis))],
              onChanged: (v) => setState(() => _kelas = v),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              initialValue: _hari,
              decoration: const InputDecoration(labelText: 'Hari'),
              items: [for (final h in hariMinggu) DropdownMenuItem(value: h, child: Text(h))],
              onChanged: (v) => setState(() => _hari = v ?? _hari),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              initialValue: _slot,
              decoration: const InputDecoration(labelText: 'Slot sesi'),
              items: [for (final s in slot) DropdownMenuItem(value: teks(s['id']), child: Text('${teks(s['nama'])} (${teks(s['mulai'])}–${teks(s['selesai'])})'))],
              onChanged: (v) => setState(() => _slot = v),
            ),
            const SizedBox(height: 12),
            TextField(controller: _catatan, decoration: const InputDecoration(labelText: 'Catatan untuk Kepala Sekolah (opsional)')),
            const SizedBox(height: 20),
            FilledButton(
              style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
              onPressed: () async {
                if (_kelas == null || _slot == null) return kabar(context, 'Pilih kelas dan slot.', galat: true);
                final p = _kelas!.split('|');
                final r = await jalankan(context, () => Api.instance('waStafUsulanAjukan', [_t, {'idRombel': p[0], 'kodeMapel': p[1], 'hari': _hari, 'slot': _slot, 'catatan': _catatan.text}]), teksProses: 'Mengirim usulan...');
                if (r.ok && context.mounted) {
                  kabar(context, 'Usulan terkirim ke Kepala Sekolah.');
                  Navigator.pop(context, true);
                }
              },
              child: const Text('Kirim usulan'),
            ),
          ]);
        },
      ),
    );
  }
}

/// Admin: slot sesi dan aturan absen sesuai jadwal.
class AturJadwalScreen extends StatefulWidget {
  const AturJadwalScreen({super.key});

  @override
  State<AturJadwalScreen> createState() => _AturJadwalScreenState();
}

class _AturJadwalScreenState extends State<AturJadwalScreen> {
  List<Map<String, TextEditingController>>? _slot;
  bool _wajib = true;
  String? _galat;

  @override
  void initState() {
    super.initState();
    _muat();
  }

  Future<void> _muat() async {
    try {
      final d = peta(await Api.instance('waStafJadwalAturan', [_t]));
      final a = peta(d['aturan']);
      if (!mounted) return;
      setState(() {
        _wajib = a['wajibJadwal'] != false;
        _slot = daftar(a['slot']).map(peta).map((s) => {
              'id': TextEditingController(text: teks(s['id'])),
              'nama': TextEditingController(text: teks(s['nama'])),
              'mulai': TextEditingController(text: teks(s['mulai'])),
              'selesai': TextEditingController(text: teks(s['selesai'])),
            }).toList();
      });
    } on ApiException catch (e) {
      if (mounted) setState(() => _galat = e.ramah);
    }
  }

  Future<void> _simpan() async {
    final r = await jalankan(context, () => Api.instance('waAdminJadwalAturanSimpan', [
          _t,
          {
            'wajibJadwal': _wajib,
            'slot': [for (final s in _slot!) {'id': s['id']!.text, 'nama': s['nama']!.text, 'mulai': s['mulai']!.text, 'selesai': s['selesai']!.text}],
          }
        ]), teksProses: 'Menyimpan...');
    if (r.ok && mounted) { kabar(context, 'Pengaturan jadwal tersimpan.'); _muat(); }
  }

  @override
  Widget build(BuildContext context) {
    if (_galat != null) return PesanGalat(pesan: _galat!, ulangi: _muat);
    final slot = _slot;
    if (slot == null) return const Center(child: CircularProgressIndicator());
    return ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 32), children: [
      const JudulBagian('Slot sesi tatap muka'),
      for (var i = 0; i < slot.length; i++)
        Card(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
            child: Row(children: [
              Expanded(flex: 3, child: TextField(controller: slot[i]['nama'], decoration: const InputDecoration(labelText: 'Nama', isDense: true))),
              const SizedBox(width: 6),
              Expanded(flex: 2, child: TextField(controller: slot[i]['mulai'], decoration: const InputDecoration(labelText: 'Mulai', hintText: '13:00', isDense: true))),
              const SizedBox(width: 6),
              Expanded(flex: 2, child: TextField(controller: slot[i]['selesai'], decoration: const InputDecoration(labelText: 'Selesai', hintText: '14:30', isDense: true))),
              IconButton(onPressed: slot.length <= 1 ? null : () => setState(() => slot.removeAt(i)), icon: const Icon(Icons.delete_outline_rounded)),
            ]),
          ),
        ),
      Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(
          onPressed: () => setState(() => slot.add({
                'id': TextEditingController(text: 'S${slot.length + 1}'),
                'nama': TextEditingController(text: 'Sesi ${slot.length + 1}'),
                'mulai': TextEditingController(),
                'selesai': TextEditingController(),
              })),
          icon: const Icon(Icons.add_rounded),
          label: const Text('Tambah slot'),
        ),
      ),
      const JudulBagian('Absensi tutor'),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        value: _wajib,
        onChanged: (v) => setState(() => _wajib = v),
        title: const Text('Absen tutor hanya untuk kelas yang terjadwal hari itu'),
        subtitle: const Text('Di luar jadwal tetap bisa, tetapi wajib mengisi alasan dan ditandai di laporan.'),
      ),
      const SizedBox(height: 16),
      FilledButton(style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)), onPressed: _simpan, child: const Text('Simpan')),
    ]);
  }
}
