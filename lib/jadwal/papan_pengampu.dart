import 'package:flutter/material.dart';

import '../widgets.dart';
import 'pengampu.dart';

/// Tutor online dan tutor tatap muka satu kelas ('' = kosong).
typedef IsiKelas = ({String online, String tatap});

/// Kelas [kini] setelah tutor [id] diletakkan dengan [bentuk]. [id] kosong = dilepas.
IsiKelas letakkanTutor(IsiKelas kini, String id, Bentuk bentuk) => (online: bentuk.adaOnline ? id : kini.online, tatap: bentuk.adaTatap ? id : kini.tatap);

/// Baris yang dikirim saat papan disimpan: hanya yang berbeda dari data semula.
List<Map<String, dynamic>> ubahanPapan(List<BarisAmpuan> semua, Map<String, IsiKelas> isi) => [
      for (final b in semua)
        if (isi[b.kunci] case final x? when x.online != b.baru || x.tatap != b.tatap)
          b.isi(online: x.online != b.baru ? x.online : null, tatapMuka: x.tatap != b.tatap ? x.tatap : null),
    ];

const _warna = [Color(0xFF4F46E5), Color(0xFF0D9488), Color(0xFFC2410C), Color(0xFFBE185D), Color(0xFF15803D), Color(0xFF1D4ED8), Color(0xFF7E22CE), Color(0xFFA16207), Color(0xFF0E7490), Color(0xFFB91C1C)];

/// v1.208.0: papan pemetaan. Seret tutor ke kotak kelas, ke nama mapel (semua rombel), atau ke nama rombel (semua mapel).
/// Mengembalikan baris perubahan untuk disimpan.
class PapanPengampuScreen extends StatefulWidget {
  const PapanPengampuScreen({super.key, required this.semester, required this.baris, required this.tutor, required this.namaTutor});
  final String semester;
  final List<BarisAmpuan> baris;
  final List<Map<String, dynamic>> tutor;
  final String Function(String id) namaTutor;

  @override
  State<PapanPengampuScreen> createState() => _PapanPengampuScreenState();
}

class _PapanPengampuScreenState extends State<PapanPengampuScreen> {
  late final Map<String, String> _unitNama = {for (final b in widget.baris) b.unit: b.namaUnit};
  late String _unit = _unitNama.keys.firstOrNull ?? '';
  late Map<String, IsiKelas> _isi = {for (final b in widget.baris) b.kunci: (online: b.baru, tatap: b.tatap)};
  final List<Map<String, IsiKelas>> _riwayat = [];
  Bentuk _bentuk = Bentuk.online;
  String _paket = '';
  String? _pegang; // tutor yang dipilih dengan ketukan; '' = lepas

  Color _w(String id) {
    final i = widget.tutor.indexWhere((t) => teks(t['id']) == id);
    return i < 0 ? Colors.grey.shade700 : _warna[i % _warna.length];
  }

  /// Nama depan; bila ada yang sama ditambah huruf awal kata berikutnya. Inisial pendek seperti "M." dilewati.
  String _pendek(String id) {
    final k = widget.namaTutor(id).split(RegExp(r'\s+')).where((x) => x.replaceAll('.', '').length > 1).toList();
    return k.isEmpty ? widget.namaTutor(id) : k.first;
  }

  void _taruh(Iterable<BarisAmpuan> kelas, String id) {
    final baru = {..._isi};
    for (final b in kelas) {
      baru[b.kunci] = letakkanTutor(baru[b.kunci]!, id, _bentuk);
    }
    if (kelas.every((b) => baru[b.kunci] == _isi[b.kunci])) return;
    setState(() {
      _riwayat.add(_isi);
      _isi = baru;
    });
  }

  Widget _keping(ColorScheme cs, String id) {
    final lepas = id.isEmpty, w = lepas ? cs.error : _w(id), pilih = _pegang == id;
    Widget isi({bool melayang = false}) => Material(
          color: pilih || melayang ? w : w.withValues(alpha: .12),
          elevation: melayang ? 6 : 0,
          shape: StadiumBorder(side: BorderSide(color: w, width: 1.4)),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(lepas ? Icons.backspace_outlined : Icons.drag_indicator_rounded, size: 16, color: pilih || melayang ? Colors.white : w),
              const SizedBox(width: 4),
              Text(lepas ? 'Kosongkan' : widget.namaTutor(id), style: TextStyle(fontWeight: FontWeight.w700, color: pilih || melayang ? Colors.white : w)),
            ]),
          ),
        );
    return Draggable<String>(
      data: id,
      dragAnchorStrategy: pointerDragAnchorStrategy,
      feedback: isi(melayang: true),
      childWhenDragging: Opacity(opacity: .4, child: isi()),
      child: MouseRegion(
        cursor: SystemMouseCursors.grab,
        child: GestureDetector(onTap: () => setState(() => _pegang = pilih ? null : id), child: isi()),
      ),
    );
  }

  Widget _target(ColorScheme cs, List<BarisAmpuan> kelas, double lebar, double tinggi, Widget anak, {Color? dasar}) => DragTarget<String>(
        onWillAcceptWithDetails: (_) => kelas.isNotEmpty,
        onAcceptWithDetails: (d) => _taruh(kelas, d.data),
        builder: (context, calon, _) => InkWell(
          onTap: kelas.isEmpty || _pegang == null ? null : () => _taruh(kelas, _pegang!),
          child: Container(
            width: lebar,
            height: tinggi,
            margin: const EdgeInsets.all(1.5),
            padding: const EdgeInsets.symmetric(horizontal: 6),
            alignment: Alignment.centerLeft,
            decoration: BoxDecoration(
              color: calon.isNotEmpty ? cs.primaryContainer : dasar,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: calon.isNotEmpty ? cs.primary : cs.outlineVariant, width: calon.isNotEmpty ? 2 : 1),
            ),
            child: anak,
          ),
        ),
      );

  Widget _kotak(ColorScheme cs, BarisAmpuan? b) {
    if (b == null) return const SizedBox(width: 103, height: 47);
    final x = _isi[b.kunci]!, ubah = x.online != b.baru || x.tatap != b.tatap;
    Widget baris(IconData ikon, String id) => Row(children: [
          Icon(ikon, size: 13, color: _w(id)),
          const SizedBox(width: 3),
          Expanded(child: Text(_pendek(id), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: _w(id)))),
          if (ubah) Icon(Icons.circle, size: 7, color: cs.primary),
        ]);
    final Widget isi = x.online.isEmpty && x.tatap.isEmpty
        ? Row(children: [Expanded(child: Text(b.siswa > 0 ? 'kosong' : '–', style: TextStyle(fontSize: 12, color: b.siswa > 0 ? cs.error : cs.outline))), if (ubah) Icon(Icons.circle, size: 7, color: cs.primary)])
        : Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            if (x.online.isNotEmpty && x.online == x.tatap) baris(Bentuk.keduanya.ikon, x.online) else ...[
              if (x.online.isNotEmpty) baris(Bentuk.online.ikon, x.online),
              if (x.tatap.isNotEmpty) baris(Bentuk.tatap.ikon, x.tatap),
            ],
          ]);
    final w = x.online.isNotEmpty ? _w(x.online) : (x.tatap.isNotEmpty ? _w(x.tatap) : null);
    return Tooltip(
      message: '${b.judul}\nOnline: ${x.online.isEmpty ? 'belum ada' : widget.namaTutor(x.online)}\nTatap muka: ${x.tatap.isEmpty ? 'tidak ada' : widget.namaTutor(x.tatap)}\n${b.siswa} siswa',
      waitDuration: const Duration(milliseconds: 600),
      child: _target(cs, [b], 100, 44, isi, dasar: w?.withValues(alpha: .10)),
    );
  }

  Widget _papan(ColorScheme cs) {
    final baris = widget.baris.where((b) => b.unit == _unit && (_paket.isEmpty || b.rombel.startsWith(_paket))).toList();
    final rombel = {for (final b in baris) b.idRombel: b.rombel}.entries.toList()
      ..sort((a, b) => a.value.length != b.value.length && a.value[0] == b.value[0] ? a.value.length.compareTo(b.value.length) : a.value.compareTo(b.value));
    final mapel = {for (final b in baris) b.kodeMapel: b.mapel}.entries.toList()..sort((a, b) => a.value.compareTo(b.value));
    final ada = {for (final b in baris) '${b.idRombel}|${b.kodeMapel}': b};
    Text judul(String s) => Text(s, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800));
    if (baris.isEmpty) return const Kosong(pesan: 'Tidak ada kelas di unit ini.');
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 24),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Column(children: [
          _target(cs, baris, 130, 34, judul('Semua kelas'), dasar: cs.surfaceContainerHighest),
          for (final m in mapel) _target(cs, baris.where((b) => b.kodeMapel == m.key).toList(), 130, 44, judul(m.value), dasar: cs.surfaceContainerHigh),
        ]),
        Expanded(
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Column(children: [
              Row(children: [for (final r in rombel) _target(cs, baris.where((b) => b.idRombel == r.key).toList(), 100, 34, judul(r.value), dasar: cs.surfaceContainerHighest)]),
              for (final m in mapel) Row(children: [for (final r in rombel) _kotak(cs, ada['${r.key}|${m.key}'])]),
            ]),
          ),
        ),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme, ubah = ubahanPapan(widget.baris, _isi);
    final paket = {for (final b in widget.baris.where((b) => b.unit == _unit && b.rombel.isNotEmpty)) b.rombel[0]}.toList()..sort();
    return PopScope(
      canPop: ubah.isEmpty,
      onPopInvokedWithResult: (keluar, _) async {
        if (keluar) return;
        final nav = Navigator.of(context);
        if (await konfirmasi(context, 'Keluar tanpa menyimpan?', '${ubah.length} perubahan belum disimpan.', ya: 'Keluar') && mounted) nav.pop();
      },
      child: Scaffold(
        appBar: AppBar(title: const Text('Papan pemetaan'), actions: [
          TextButton.icon(
            onPressed: _riwayat.isEmpty ? null : () => setState(() => _isi = _riwayat.removeLast()),
            icon: const Icon(Icons.undo_rounded, size: 18),
            label: const Text('Urungkan'),
          ),
        ]),
        body: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Container(
            color: cs.surfaceContainerLowest,
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${widget.semester}. Seret tutor ke kotak kelas. Seret ke nama mapel atau nama rombel untuk mengisi semuanya sekaligus.', style: const TextStyle(fontSize: 12.5)),
              const SizedBox(height: 8),
              Wrap(spacing: 6, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
                for (final u in _unitNama.entries) ChoiceChip(label: Text(u.value), selected: _unit == u.key, onSelected: (_) => setState(() => _unit = u.key)),
                const SizedBox(width: 10),
                for (final x in Bentuk.values)
                  ChoiceChip(showCheckmark: false, avatar: Icon(x.ikon, size: 16), label: Text(x.label), selected: _bentuk == x, onSelected: (_) => setState(() => _bentuk = x)),
                const SizedBox(width: 10),
                if (paket.length > 1)
                  for (final p in ['', ...paket]) ChoiceChip(label: Text(p.isEmpty ? 'Semua paket' : 'Paket $p'), selected: _paket == p, onSelected: (_) => setState(() => _paket = p)),
              ]),
              const SizedBox(height: 10),
              Wrap(spacing: 8, runSpacing: 8, children: [for (final t in widget.tutor) _keping(cs, teks(t['id'])), _keping(cs, '')]),
              if (_pegang != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(_pegang!.isEmpty ? 'Ketuk kelas yang dikosongkan (${_bentuk.label.toLowerCase()}).' : 'Ketuk kelas untuk ${widget.namaTutor(_pegang!)} (${_bentuk.label.toLowerCase()}).',
                      style: TextStyle(fontWeight: FontWeight.w700, color: cs.primary)),
                ),
            ]),
          ),
          Expanded(child: _papan(cs)),
        ]),
        bottomNavigationBar: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
            child: FilledButton.icon(
              style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
              onPressed: ubah.isEmpty
                  ? null
                  : () async {
                      final akibat = akibatUbahan(widget.baris, ubah, widget.namaTutor);
                      if (akibat.isNotEmpty && !await konfirmasi(context, 'Simpan perubahan?', akibat.join('\n\n'), ya: 'Simpan')) return;
                      if (context.mounted) Navigator.pop(context, ubah);
                    },
              icon: const Icon(Icons.save_rounded),
              label: Text(ubah.isEmpty ? 'Tidak ada perubahan' : 'Simpan ${ubah.length} perubahan'),
            ),
          ),
        ),
      ),
    );
  }
}
