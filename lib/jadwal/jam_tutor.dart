import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../absensi/umum.dart';
import '../api.dart';
import '../session.dart';
import '../widgets.dart';
import 'jadwal.dart' show hariMinggu, pilihanMinggu, teksMinggu, unikKelas;

String? get _t => Sesi.instance.token;

/// Kelas tatap muka satu tutor pada hari & jam yang sama (rombelnya digabung). [hari] kosong = belum ada hari & jam.
class KelompokJadwal {
  KelompokJadwal(this.data, {required this.idTutor, required this.tutor, this.ids = const [], required this.rombel});
  final Map<String, dynamic> data;
  final String idTutor, tutor;
  final List<String> ids;

  /// idRombel -> nama rombel
  final Map<String, String> rombel;
  String get kodeMapel => teks(data['kodeMapel']);
  String get mapel => teks(data['namaMapel'], kodeMapel);
  String get unit => teks(data['unit']);
  String get namaUnit => teks(data['namaUnit'], 'Semua unit');
  String get hari => teks(data['hari']);
  String get jam => '${teks(data['mulai'])}–${teks(data['selesai'])}';
  String get namaRombel => (rombel.values.toList()..sort()).join(', ');
}

/// Jadwal mingguan & kelas yang belum punya jam, per tutor. [lanjut] = menurut daftar Pengampu semester yang disiapkan.
/// [tutor] kosong = semua tutor.
List<KelompokJadwal> kelompokJadwal(Map<String, dynamic> d, {String tutor = '', bool lanjut = false}) {
  final ganti = teks(d['ganti']), nama = {for (final t in daftar(d['tutor']).map(peta)) teks(t['id']): teks(t['nama'])};
  final kelas = {for (final k in unikKelas(daftar(d['kelas']).map(peta))) '${teks(k['idRombel'])}|${teks(k['kodeMapel'])}': k};
  final unit = {for (final u in daftar(d['unit']).map(peta)) teks(u['id']): teks(u['nama'])};
  final out = <String, KelompokJadwal>{};
  void tambah(Map<String, dynamic> x, String id, String namaTutor) {
    if (tutor.isNotEmpty && id != tutor) return;
    final kunci = [id, for (final k in const ['kodeMapel', 'unit', 'hari', 'mulai', 'selesai', 'minggu', 'ruang', 'lokasi', 'sampai']) teks(x[k])].join('|');
    final g = out.putIfAbsent(kunci, () => KelompokJadwal(x, idTutor: id, tutor: namaTutor, ids: [], rombel: {}));
    if (teks(x['id']).isNotEmpty) g.ids.add(teks(x['id']));
    g.rombel[teks(x['idRombel'])] = teks(x['namaRombel']);
  }

  for (final x in daftar(d['pemetaan']).map(peta)) {
    final dari = teks(x['dari']), sampai = teks(x['sampai']);
    if (sampai.isNotEmpty && dari == sampai) continue; // satu tanggal: diatur di Per tanggal
    if (lanjut && ganti.isNotEmpty) {
      if (sampai.isNotEmpty && sampai.compareTo(ganti) < 0) continue;
      for (final id in x['idBerikut'] == null ? [teks(x['idTutor'])] : daftar(x['idBerikut']).map((e) => teks(e))) {
        tambah(x, id, nama[id] ?? id);
      }
    } else if (ganti.isEmpty || dari.compareTo(ganti) < 0) {
      tambah(x, teks(x['idTutor']), teks(x['namaTutor']));
    }
  }
  // kelas tanpa jam dihitung server untuk semester yang disiapkan bila ada
  if (lanjut || teks(d['belumMulai']).isEmpty) {
    for (final b in daftar(d['belumJadwal']).map(peta)) {
      final k = kelas['${teks(b['idRombel'])}|${teks(b['kodeMapel'])}'], id = teks(b['idTutor']), u = teks(b['unit']);
      if (k == null || !nama.containsKey(id) || !unit.containsKey(u)) continue;
      tambah({...b, 'namaMapel': teks(k['namaMapel']), 'namaRombel': teks(k['namaRombel']), 'namaUnit': unit[u]}, id, nama[id]!);
    }
  }
  int urut(KelompokJadwal g) => hariMinggu.indexOf(g.hari); // belum ada hari = -1, tampil dulu
  return out.values.toList()
    ..sort((a, b) => urut(a) != urut(b) ? urut(a).compareTo(urut(b)) : '${a.jam}${a.mapel}${a.namaUnit}'.compareTo('${b.jam}${b.mapel}${b.namaUnit}'));
}

/// v1.208.0: hari, jam, minggu, dan ruang kelas tatap muka. Dibuka dari Pengampu; tutor, mapel, dan unit mengikuti daftar Pengampu.
class JamTutorScreen extends StatefulWidget {
  const JamTutorScreen({super.key, this.idTutor = '', this.nama = '', this.lanjut = false});
  final String idTutor, nama;
  final bool lanjut;

  @override
  State<JamTutorScreen> createState() => _JamTutorScreenState();
}

class _JamTutorScreenState extends State<JamTutorScreen> {
  int _v = 0;
  static bool get _sentuh => defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS;
  bool? _papan; // null = papan di layar lebar, daftar di ponsel

  Future<void> _atur(Map<String, dynamic> d, KelompokJadwal g, {String hari = '', String slot = ''}) async {
    final ok = await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => _FormJam(data: d, g: g, lanjut: widget.lanjut, hari: hari, slot: slot)));
    if (ok == true && mounted) setState(() => _v++);
  }

  Widget _kartu(Map<String, dynamic> d, KelompokJadwal g, {double? lebar}) {
    final cs = Theme.of(context).colorScheme, mg = teks(g.data['minggu']);
    Widget isi(bool melayang) => Material(
          color: g.hari.isEmpty ? cs.errorContainer : cs.secondaryContainer,
          elevation: melayang ? 6 : 0,
          borderRadius: BorderRadius.circular(8),
          child: Container(
            width: melayang ? 150 : lebar,
            padding: const EdgeInsets.all(7),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
              Text('${g.mapel} · ${g.namaRombel}', style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800)),
              if (widget.idTutor.isEmpty) Text(g.tutor, style: const TextStyle(fontSize: 11.5)),
              Text([g.namaUnit, if (mg.isNotEmpty) 'mg ${mg.replaceAll(',', ' & ')}'].join(' · '), style: const TextStyle(fontSize: 11.5)),
            ]),
          ),
        );
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      // mouse langsung menyeret; layar sentuh menahan dulu supaya halaman tetap bisa digulir
      child: _sentuh
          ? LongPressDraggable<KelompokJadwal>(
              data: g,
              delay: const Duration(milliseconds: 250),
              dragAnchorStrategy: pointerDragAnchorStrategy,
              feedback: isi(true),
              childWhenDragging: Opacity(opacity: .35, child: isi(false)),
              child: InkWell(onTap: () => _atur(d, g), child: isi(false)),
            )
          : Draggable<KelompokJadwal>(
              data: g,
              dragAnchorStrategy: pointerDragAnchorStrategy,
              feedback: isi(true),
              childWhenDragging: Opacity(opacity: .35, child: isi(false)),
              child: InkWell(onTap: () => _atur(d, g), child: isi(false)),
            ),
    );
  }

  /// Papan hari x sesi: kartu kelas diseret ke kotak tujuannya, lalu minggu, ruang, dan tanggal mulai dikonfirmasi.
  Widget _papanJam(ColorScheme cs, Map<String, dynamic> d, List<KelompokJadwal> semua) {
    final slot = daftar(peta(d['aturan'])['slot']).map(peta).toList();
    bool cocok(KelompokJadwal g, Map<String, dynamic> s) => teks(g.data['mulai']) == teks(s['mulai']) && teks(g.data['selesai']) == teks(s['selesai']);
    final lain = semua.where((g) => g.hari.isNotEmpty && !slot.any((s) => cocok(g, s))).toList();
    Widget sel(String h, Map<String, dynamic> s) => DragTarget<KelompokJadwal>(
          onWillAcceptWithDetails: (x) => x.data.hari != h || !cocok(x.data, s),
          onAcceptWithDetails: (x) => _atur(d, x.data, hari: h, slot: teks(s['id'])),
          builder: (context, calon, _) => Container(
            width: 150,
            constraints: const BoxConstraints(minHeight: 64),
            margin: const EdgeInsets.all(2),
            padding: const EdgeInsets.fromLTRB(4, 4, 4, 0),
            decoration: BoxDecoration(
              color: calon.isNotEmpty ? cs.primaryContainer : cs.surfaceContainerLowest,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: calon.isNotEmpty ? cs.primary : cs.outlineVariant, width: calon.isNotEmpty ? 2 : 1),
            ),
            child: Column(mainAxisSize: MainAxisSize.min, children: [for (final g in semua.where((g) => g.hari == h && cocok(g, s))) _kartu(d, g, lebar: 140)]),
          ),
        );
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      if (lain.isNotEmpty) ...[
        const JudulBagian('Jam di luar daftar sesi'),
        Wrap(spacing: 8, runSpacing: 4, children: [for (final g in lain) _kartu(d, g, lebar: 170)]),
      ],
      const SizedBox(height: 10),
      SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Table(
          defaultColumnWidth: const IntrinsicColumnWidth(),
          defaultVerticalAlignment: TableCellVerticalAlignment.top,
          children: [
            TableRow(children: [
              const SizedBox(width: 80),
              for (final h in hariMinggu) Padding(padding: const EdgeInsets.all(6), child: Text(h, style: const TextStyle(fontWeight: FontWeight.w800))),
            ]),
            for (final s in slot)
              TableRow(children: [
                SizedBox(
                  width: 80,
                  child: Padding(padding: const EdgeInsets.all(6), child: Text('${teks(s['nama'])}\n${teks(s['mulai'])}–${teks(s['selesai'])}', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700))),
                ),
                for (final h in hariMinggu) sel(h, s),
              ]),
          ],
        ),
      ),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme, papan = _papan ?? MediaQuery.sizeOf(context).width >= 700;
    return Scaffold(
      appBar: AppBar(title: Text(widget.nama.isEmpty ? 'Hari & jam tatap muka' : 'Hari & jam · ${widget.nama}')),
      body: Muatan<Map<String, dynamic>>(
        key: ValueKey(_v),
        muat: () async => peta(await Api.instance('waStafPemetaanDaftar', [_t], const Duration(minutes: 2))),
        bangun: (context, d, segarkan) {
          final semua = kelompokJadwal(d, tutor: widget.idTutor, lanjut: widget.lanjut);
          final belum = semua.where((g) => g.hari.isEmpty).toList();
          Widget baris(KelompokJadwal g) => ListTile(
                title: Text('${g.mapel} · ${g.namaRombel}', style: const TextStyle(fontWeight: FontWeight.w700)),
                subtitle: Text([
                  if (g.hari.isNotEmpty) g.jam,
                  if (widget.idTutor.isEmpty) g.tutor,
                  g.namaUnit,
                  if (teks(g.data['minggu']).isNotEmpty) teksMinggu(teks(g.data['minggu'])),
                  if (teks(g.data['teksLokasi']).isNotEmpty) teks(g.data['teksLokasi']),
                  if (teks(g.data['sampai']).isNotEmpty) 's.d. ${tglIndo(teks(g.data['sampai']))}',
                ].join(' · ')),
                trailing: Icon(g.hari.isEmpty ? Icons.add_rounded : Icons.edit_rounded, size: 20),
                onTap: () => _atur(d, g),
              );
          return RefreshIndicator(
            onRefresh: segarkan,
            child: ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 32), children: [
              Text(papan
                  ? 'Seret kartu kelas ke hari dan jamnya, atau ketuk kartu untuk mengatur ruang dan minggunya.${_sentuh ? ' Tahan kartunya sebentar, lalu geser.' : ''}'
                  : 'Ketuk kelas untuk mengatur hari, jam, dan ruangnya. Tutor, mapel, dan rombel mengikuti daftar Pengampu.'),
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerLeft,
                child: SegmentedButton<bool>(
                  segments: const [ButtonSegment(value: true, label: Text('Papan')), ButtonSegment(value: false, label: Text('Daftar'))],
                  selected: {papan},
                  onSelectionChanged: (s) => setState(() => _papan = s.first),
                ),
              ),
              const SizedBox(height: 8),
              if (semua.isEmpty) const Kosong(pesan: 'Belum ada kelas tatap muka. Pilih bentuk Tatap muka atau Keduanya di daftar Pengampu.', ikon: Icons.event_note_rounded),
              if (belum.isNotEmpty) ...[
                JudulBagian('Belum ada hari & jam', sub: '${belum.length} kelompok kelas'),
                if (papan)
                  Wrap(spacing: 8, runSpacing: 4, children: [for (final g in belum) _kartu(d, g, lebar: 170)])
                else
                  Card(color: cs.errorContainer.withValues(alpha: .35), child: Column(children: [for (final g in belum) baris(g)])),
              ],
              if (papan && semua.isNotEmpty) _papanJam(cs, d, semua),
              for (final h in papan ? const <String>[] : hariMinggu)
                if (semua.any((g) => g.hari == h)) ...[
                  JudulBagian(h),
                  Card(child: Column(children: [for (final g in semua.where((g) => g.hari == h)) baris(g)])),
                ],
            ]),
          );
        },
      ),
    );
  }
}

/// Pilihan ruang atau keterangan lokasi. Nilai '__lain__' = keterangan bebas di [lokasi].
class PilihRuang extends StatelessWidget {
  const PilihRuang({super.key, required this.daftarRuang, required this.ruang, required this.lokasi, required this.ganti});
  final List<Map<String, dynamic>> daftarRuang;
  final String ruang;
  final TextEditingController lokasi;
  final ValueChanged<String> ganti;

  static Map<String, String> isi(String ruang, String lokasi) => ruang == '__lain__' ? {'ruang': '', 'lokasi': lokasi.trim()} : {'ruang': ruang, 'lokasi': ''};

  @override
  Widget build(BuildContext context) => Column(children: [
        DropdownButtonFormField<String>(
          isExpanded: true,
          initialValue: ruang == '__lain__' || daftarRuang.any((r) => teks(r['kode']) == ruang) ? ruang : '',
          decoration: const InputDecoration(labelText: 'Ruang atau lokasi (opsional)'),
          items: [
            const DropdownMenuItem(value: '', child: Text('Tidak diisi')),
            for (final r in daftarRuang) DropdownMenuItem(value: teks(r['kode']), child: Text('${teks(r['nama'])} · ${teks(r['namaUnit'])}', overflow: TextOverflow.ellipsis)),
            const DropdownMenuItem(value: '__lain__', child: Text('Lainnya (tulis keterangan)')),
          ],
          onChanged: (v) => ganti(v ?? ''),
        ),
        if (ruang == '__lain__')
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: TextField(controller: lokasi, maxLength: 80, decoration: const InputDecoration(labelText: 'Keterangan lokasi', hintText: 'mis. Aula Balai Desa')),
          ),
      ]);
}

class _FormJam extends StatefulWidget {
  const _FormJam({required this.data, required this.g, required this.lanjut, this.hari = '', this.slot = ''});
  final Map<String, dynamic> data;
  final KelompokJadwal g;
  final bool lanjut;

  /// Tujuan saat kartu diseret di papan.
  final String hari, slot;

  @override
  State<_FormJam> createState() => _FormJamState();
}

class _FormJamState extends State<_FormJam> {
  late final List<Map<String, dynamic>> _slotList = daftar(peta(widget.data['aturan'])['slot']).map(peta).toList();
  late final Set<String> _rombel = {...g.rombel.keys};
  late final Set<String> _unit = {...g.unit.split(',').where((u) => u.isNotEmpty)};
  late String _hari = widget.hari.isNotEmpty ? widget.hari : g.hari, _slot = widget.slot.isNotEmpty ? widget.slot : _slotAwal(), _minggu = teks(g.data['minggu']);
  late String _ruang = teks(g.data['ruang']).isNotEmpty ? teks(g.data['ruang']) : (teks(g.data['lokasi']).isNotEmpty ? '__lain__' : '');
  late final _lokasi = TextEditingController(text: teks(g.data['lokasi']));
  late final String _paling = _tanggalAwal();
  late String _mulai = _paling;

  KelompokJadwal get g => widget.g;
  bool get _baru => g.hari.isEmpty;

  /// '' = jam di luar daftar sesi, dibiarkan apa adanya.
  String _slotAwal() {
    if (_baru) return _slotList.isEmpty ? '' : teks(_slotList.first['id']);
    for (final s in _slotList) {
      if (teks(s['mulai']) == teks(g.data['mulai']) && teks(s['selesai']) == teks(g.data['selesai'])) return teks(s['id']);
    }
    return '';
  }

  /// Semester yang disiapkan baru berlaku saat semester berganti.
  String _tanggalAwal() {
    final kini = tglIso(DateTime.now());
    final ganti = teks(widget.data['ganti'], teks(widget.data['belumMulai'])), dari = teks(g.data['dari']);
    var m = widget.lanjut && ganti.compareTo(kini) > 0 ? ganti : kini;
    if (dari.compareTo(m) > 0) m = dari;
    return m;
  }

  @override
  void dispose() {
    _lokasi.dispose();
    super.dispose();
  }

  /// Rombel lain pada mapel yang sama yang juga dipegang tutor ini di unit terpilih.
  Map<String, String> get _pilihanRombel {
    final out = {...g.rombel};
    final sesuai = widget.lanjut || teks(widget.data['belumMulai']).isEmpty;
    for (final k in sesuai ? unikKelas(daftar(widget.data['kelas']).map(peta)) : const <Map<String, dynamic>>[]) {
      final m = peta(k['tatap']);
      if (teks(k['kodeMapel']) == g.kodeMapel && m.entries.any((e) => teks(e.value) == g.idTutor && (_unit.isEmpty || _unit.contains(e.key)))) out[teks(k['idRombel'])] = teks(k['namaRombel']);
    }
    return Map.fromEntries(out.entries.toList()..sort((a, b) => a.value.compareTo(b.value)));
  }

  /// Unit tempat tutor ini mengajar mapel ini.
  List<Map<String, dynamic>> get _pilihanUnit {
    final ada = {
      ..._unit,
      for (final k in daftar(widget.data['kelas']).map(peta))
        if (teks(k['kodeMapel']) == g.kodeMapel)
          for (final e in peta(k['tatap']).entries)
            if (teks(e.value) == g.idTutor) e.key,
    };
    return daftar(widget.data['unit']).map(peta).where((u) => ada.contains(teks(u['id']))).toList();
  }

  Future<void> _kirim(Set<String> rombel, String pesan) async {
    final r = await jalankan(
        context,
        () => Api.instance('waStafPemetaanJamSimpan', [
              _t,
              {
                'id': g.ids, 'idTutor': g.idTutor, 'kodeMapel': g.kodeMapel, 'rombel': rombel.toList(), 'unit': _unit.toList(), 'hari': _hari, 'minggu': _minggu, 'mulai': _mulai,
                if (_slot.isNotEmpty) 'slot': _slot else ...{'jamMulai': teks(g.data['mulai']), 'jamSelesai': teks(g.data['selesai'])},
                ...PilihRuang.isi(_ruang, _lokasi.text),
              }
            ], const Duration(minutes: 2)),
        teksProses: 'Menyimpan & memeriksa bentrok...');
    if (!r.ok || !mounted) return;
    kabar(context, pesan);
    Navigator.pop(context, true);
  }

  Future<void> _simpan() async {
    final rombel = _rombel.where(_pilihanRombel.containsKey).toSet();
    if (_hari.isEmpty) return kabar(context, 'Pilih harinya.', galat: true);
    if (rombel.isEmpty) return kabar(context, 'Pilih minimal satu rombel.', galat: true);
    await _kirim(rombel, 'Jadwal ${g.mapel} disimpan, berlaku mulai ${tglIndo(_mulai)}.');
  }

  Future<void> _henti() async {
    final ok = await konfirmasi(context, 'Hentikan jadwal?',
        '${g.mapel} ${g.namaRombel}, ${g.hari} ${g.jam}, berhenti mulai ${tglIndo(_mulai)}. Kelasnya tetap di daftar Pengampu sebagai belum ada hari & jam.', ya: 'Hentikan');
    if (ok && mounted) await _kirim({}, 'Jadwal ${g.mapel} dihentikan mulai ${tglIndo(_mulai)}.');
  }

  @override
  Widget build(BuildContext context) {
    final rombel = _pilihanRombel, unit = _pilihanUnit;
    Widget judul(String s) => Padding(padding: const EdgeInsets.only(top: 16, bottom: 6), child: Text(s, style: const TextStyle(fontWeight: FontWeight.w800)));
    return Scaffold(
      appBar: AppBar(title: Text('${g.mapel} · ${g.tutor}')),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 32), children: [
        judul('Rombel'),
        Wrap(spacing: 8, runSpacing: 6, children: [
          for (final r in rombel.entries)
            FilterChip(label: Text(r.value), selected: _rombel.contains(r.key), onSelected: (v) => setState(() => v ? _rombel.add(r.key) : _rombel.remove(r.key))),
        ]),
        if (_rombel.length > 1) const Padding(padding: EdgeInsets.only(top: 6), child: Text('Rombel yang dipilih belajar bersama pada hari dan jam yang sama.')),
        judul('Unit'),
        if (g.unit.isEmpty && !_baru || unit.length < 2)
          Text(g.namaUnit)
        else
          Wrap(spacing: 8, runSpacing: 6, children: [
            for (final u in unit)
              FilterChip(
                label: Text(teks(u['nama'])),
                selected: _unit.contains(teks(u['id'])),
                onSelected: (v) => setState(() {
                  if (v) {
                    _unit.add(teks(u['id']));
                  } else if (_unit.length > 1) {
                    _unit.remove(teks(u['id']));
                  }
                }),
              ),
          ]),
        judul('Hari'),
        Wrap(spacing: 8, runSpacing: 6, children: [for (final h in hariMinggu) ChoiceChip(label: Text(h), selected: _hari == h, onSelected: (_) => setState(() => _hari = h))]),
        judul('Jam'),
        Wrap(spacing: 8, runSpacing: 6, children: [
          for (final s in _slotList)
            ChoiceChip(label: Text('${teks(s['nama'])} (${teks(s['mulai'])}–${teks(s['selesai'])})'), selected: _slot == teks(s['id']), onSelected: (_) => setState(() => _slot = teks(s['id']))),
          if (!_baru && _slotAwal().isEmpty) ChoiceChip(label: Text('Tetap ${g.jam}'), selected: _slot.isEmpty, onSelected: (_) => setState(() => _slot = '')),
        ]),
        judul('Minggu'),
        Wrap(spacing: 8, runSpacing: 6, children: [for (final m in pilihanMinggu) ChoiceChip(label: Text(m.$2), selected: _minggu == m.$1, onSelected: (_) => setState(() => _minggu = m.$1))]),
        const SizedBox(height: 16),
        PilihRuang(daftarRuang: daftar(widget.data['ruang']).map(peta).toList(), ruang: _ruang, lokasi: _lokasi, ganti: (v) => setState(() => _ruang = v)),
        judul('Berlaku mulai'),
        Align(
          alignment: Alignment.centerLeft,
          child: OutlinedButton.icon(
            onPressed: () async {
              final awal = DateTime.parse(_paling);
              final p = await showDatePicker(context: context, firstDate: awal, lastDate: DateTime(awal.year + 1, 12, 31), initialDate: DateTime.parse(_mulai));
              if (p != null) setState(() => _mulai = tglIso(p));
            },
            icon: const Icon(Icons.event_rounded),
            label: Text(tglIndo(_mulai)),
          ),
        ),
        if (!_baru) const Padding(padding: EdgeInsets.only(top: 4), child: Text('Jadwal lama tetap berjalan sampai sehari sebelumnya. Absensi dan honor yang sudah tercatat tidak berubah.')),
        const SizedBox(height: 20),
        FilledButton(style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)), onPressed: _simpan, child: const Text('Simpan')),
        if (!_baru) Padding(padding: const EdgeInsets.only(top: 8), child: TextButton(onPressed: _henti, child: Text('Hentikan jadwal ini', style: TextStyle(color: Theme.of(context).colorScheme.error)))),
      ]),
    );
  }
}
