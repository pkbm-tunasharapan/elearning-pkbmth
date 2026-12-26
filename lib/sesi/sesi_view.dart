import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../api.dart' show teks, angka, peta;
import '../theme.dart';
import 'gambar_sesi.dart';
import 'gambar_unggah.dart';
import 'isi_sesi.dart';

/// Siswa: kemajuan disimpan. Pratinjau: persis seperti siswa, tidak disimpan. Kelas: untuk proyektor, semua langkah terbuka,
/// huruf besar, dan catatan tutor tampil.
enum ModeSesi { siswa, pratinjau, kelas }

const _panduanTutor = [
  'Bacakan ceritanya, lalu minta semua siswa memilih, juga yang ragu. Hitung suaranya dan jangan sebutkan jawabannya.',
  'Buka kartunya satu per satu. Sebelum membuka, tanyakan apa yang siswa ketahui tentang namanya.',
  'Kerjakan berpasangan. Bila salah, tanyakan alasannya sebelum mencoba lagi.',
  'Minta siswa mengangkat tangan untuk tiap pilihan, lalu buka akibatnya satu per satu. Mulai diskusi dari siswa yang pilihannya berbeda.',
];

/// Empat langkah Sesi Interaktif. [onUbah] dipanggil setiap kali kemajuan berubah (langkah = true bila pindah langkah).
class SesiView extends StatefulWidget {
  const SesiView({super.key, required this.keadaan, required this.mode, this.onUbah, this.onDiskusi, this.onSelesai, this.sudahDiskusi = false, this.status});
  final KeadaanSesi keadaan;
  final ModeSesi mode;
  final void Function(bool langkah)? onUbah;
  final VoidCallback? onDiskusi;

  /// Menutup sesi dari langkah terakhir. Selalu ada tombolnya, supaya siswa tahu pekerjaannya sudah selesai.
  final VoidCallback? onSelesai;
  final bool sudahDiskusi;

  /// Keterangan kecil di bawah langkah, mis. "Tersimpan".
  final Widget? status;

  @override
  State<SesiView> createState() => _SesiViewState();
}

class _SesiViewState extends State<SesiView> {
  final _gulir = ScrollController();
  final _kunciAkibat = GlobalKey();
  late List<TextEditingController> _takar = _buatTakar();

  KeadaanSesi get k => widget.keadaan;
  Map<String, dynamic> get isi => k.isi;
  bool get _kelas => widget.mode == ModeSesi.kelas;

  /// Gambar unggahan; null selama belum terambil, dan sesi berjalan tanpa gambar.
  Uint8List? _unggahan;

  @override
  void initState() {
    super.initState();
    _muatGambar();
  }

  void _muatGambar() {
    final g = teks(isi['gambar']);
    _unggahan = gambarTeringat(g);
    if (_unggahan != null || !gambarUnggahan(g)) return;
    unawaited(ambilGambar(g).then((b) {
      if (b != null && mounted && teks(isi['gambar']) == g) setState(() => _unggahan = b);
    }));
  }

  List<TextEditingController> _buatTakar() => [for (final n in k.takar) TextEditingController(text: n > 0 ? '$n' : '')];

  @override
  void didUpdateWidget(SesiView lama) {
    super.didUpdateWidget(lama);
    if (identical(lama.keadaan, widget.keadaan)) return;
    for (final c in _takar) {
      c.dispose();
    }
    _takar = _buatTakar();
    if (teks(lama.keadaan.isi['gambar']) != teks(isi['gambar'])) _muatGambar();
  }

  @override
  void dispose() {
    _gulir.dispose();
    for (final c in _takar) {
      c.dispose();
    }
    super.dispose();
  }

  void _ubah(VoidCallback f) {
    setState(f);
    widget.onUbah?.call(false);
  }

  void _putuskan(int i) {
    final sudah = k.selesai;
    _ubah(() => k.putuskan(i));
    if (sudah || !k.selesai) return;
    // Tanda selesai muncul di bawah pilihan; di HP bisa di luar layar.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final c = _kunciAkibat.currentContext;
      if (c != null && c.mounted) unawaited(Scrollable.ensureVisible(c, alignment: .05, duration: const Duration(milliseconds: 300)));
    });
  }

  void _ke(int s) {
    setState(() => k.ke(s));
    if (_gulir.hasClients) _gulir.jumpTo(0);
    widget.onUbah?.call(true);
  }

  @override
  Widget build(BuildContext context) {
    final gambar = teks(isi['gambar']), g = gambarSesi[gambar];
    final unggahan = _unggahan;
    final ada = unggahan != null || (g != null && svgSesi(gambar, k).isNotEmpty);
    final dasar = Theme.of(context);
    final tema = g == null
        ? dasar
        : dasar.copyWith(colorScheme: ColorScheme.fromSeed(seedColor: g.benih, brightness: dasar.brightness, dynamicSchemeVariant: DynamicSchemeVariant.fidelity));
    final mq = MediaQuery.of(context);
    return Theme(
      data: tema,
      child: MediaQuery(
        data: _kelas ? mq.copyWith(textScaler: const TextScaler.linear(1.25)) : mq,
        child: Builder(builder: (context) => LayoutBuilder(builder: (context, c) {
              final lebar = c.maxWidth >= 820;
              Widget panggung() => unggahan != null
                  ? Image.memory(unggahan, fit: BoxFit.contain, gaplessPlayback: true, semanticLabel: 'Gambar cerita ${teks(peta(isi['masalah'])['judul'])}', errorBuilder: (_, __, ___) => const SizedBox.shrink())
                  : PanggungSesi(gambar: gambar, keadaan: k, onTitik: (id) => _ubah(() => k.bukaTitik(id)));
              Widget latar(Widget anak) => unggahan != null
                  ? ColoredBox(color: Theme.of(context).colorScheme.surfaceContainerHighest.withValues(alpha: .5), child: Center(child: anak))
                  : DecoratedBox(
                    decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [
                      petaRempah(k) && gambar == 'rempah' ? const Color(0xFFD9C98F) : g!.langit,
                      petaRempah(k) && gambar == 'rempah' ? const Color(0xFFD9C98F) : g!.langit,
                      petaRempah(k) && gambar == 'rempah' ? const Color(0xFF12727B) : g!.dasar,
                      petaRempah(k) && gambar == 'rempah' ? const Color(0xFF12727B) : g!.dasar,
                    ], stops: const [0, .5, .5, 1])),
                    child: Center(child: anak),
                  );
              final isiLangkah = Padding(
                padding: EdgeInsets.fromLTRB(lebar ? 28 : 16, 14, lebar ? 28 : 16, 32),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: _langkah(context)),
              );
              if (lebar && ada) {
                return Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Expanded(child: latar(panggung())),
                  Expanded(child: SingleChildScrollView(controller: _gulir, child: isiLangkah)),
                ]);
              }
              // Layar sempit: gambar tetap terlihat sementara isinya digulir, asal tidak memakan lebih dari 38% tinggi layar.
              final tinggi = (c.maxWidth * .75).clamp(0.0, c.maxHeight * .38).toDouble();
              return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                // Gambar unggahan menggambarkan ceritanya, jadi di layar sempit cukup tampil pada langkah Cerita.
                if (ada && (unggahan == null || k.st == 0)) SizedBox(height: tinggi, child: latar(SizedBox(width: tinggi / .75, child: panggung()))),
                Expanded(
                  child: SingleChildScrollView(
                    controller: _gulir,
                    child: Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 720), child: isiLangkah)),
                  ),
                ),
              ]);
            })),
      ),
    );
  }

  List<Widget> _langkah(BuildContext context) {
    final cs = Theme.of(context).colorScheme, s = k.st;
    final kurang = _kelas ? '' : k.kurang(s);
    return [
      Row(children: [
        for (var i = 0; i < 4; i++)
          Expanded(
            child: Padding(
              padding: EdgeInsets.only(right: i < 3 ? 4 : 0),
              child: Semantics(
                button: true,
                selected: i == s,
                label: 'Langkah ${i + 1}, ${langkahSesi[i]}',
                excludeSemantics: true,
                child: Material(
                  color: i == s ? cs.primary : (i <= k.maju || _kelas ? cs.primaryContainer.withValues(alpha: .55) : cs.surfaceContainerHighest.withValues(alpha: .5)),
                  borderRadius: BorderRadius.circular(8),
                  child: InkWell(
                    key: ValueKey('langkah$i'),
                    borderRadius: BorderRadius.circular(8),
                    onTap: i <= k.maju || _kelas ? () => _ke(i) : null,
                    child: SizedBox(
                      height: 44,
                      child: Center(
                        child: Text('${i + 1}. ${langkahSesi[i]}', maxLines: 1, overflow: TextOverflow.ellipsis, textScaler: TextScaler.noScaling, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: i == s ? cs.onPrimary : cs.onSurface.withValues(alpha: i <= k.maju || _kelas ? 1 : .45))),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
      ]),
      const SizedBox(height: 10),
      Row(children: [
        Expanded(child: Text(s == 3 && k.selesai ? 'Semua langkah selesai' : 'Langkah ${s + 1} dari 4', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: cs.onSurfaceVariant))),
        if (widget.status != null) widget.status!,
      ]),
      const SizedBox(height: 4),
      ...switch (s) { 0 => _cerita(context), 1 => _pelajari(context), 2 => _latihan(context), _ => _penutup(context) },
      const SizedBox(height: 20),
      if (kurang.isNotEmpty) Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(kurang, style: TextStyle(fontSize: 13.5, color: cs.onSurfaceVariant))),
      Wrap(spacing: 10, runSpacing: 10, children: [
        if (s > 0 && !(s == 3 && k.selesai)) OutlinedButton(key: const ValueKey('kembali'), onPressed: () => _ke(s - 1), child: const Text('Kembali')),
        // Tombol lanjut baru muncul sesudah langkahnya selesai, jadi hanya ada satu hal yang harus dikerjakan di layar.
        if (s < 3 && kurang.isEmpty)
          FilledButton(key: const ValueKey('lanjut'), onPressed: () => _ke(s + 1), child: Text(const ['Lanjut: pelajari', 'Lanjut: latihan', 'Lanjut: penutup'][s]))
        else if (s == 3 && kurang.isEmpty) ...[
          if (widget.onDiskusi != null) FilledButton.icon(key: const ValueKey('diskusi'), onPressed: widget.onDiskusi, icon: const Icon(Icons.forum_rounded), label: Text(widget.sudahDiskusi ? 'Lihat tanggapan diskusi' : 'Tulis tanggapan diskusi')),
          if (widget.onSelesai != null)
            widget.onDiskusi != null
                ? OutlinedButton(key: const ValueKey('selesai'), onPressed: widget.onSelesai, child: Text(widget.sudahDiskusi ? 'Selesai' : 'Nanti saja'))
                : FilledButton.icon(key: const ValueKey('selesai'), onPressed: widget.onSelesai, icon: const Icon(Icons.check_rounded), label: const Text('Selesai')),
        ],
      ]),
      if (_kelas) ...[
        const SizedBox(height: 20),
        _kartu(context, [
          const Text('Untuk tutor', style: TextStyle(fontWeight: FontWeight.w800)),
          Text(_panduanTutor[s]),
          if (teks(isi['tutor']).trim().isNotEmpty) Text(teks(isi['tutor']).trim()),
        ], tepi: true),
      ],
    ];
  }

  // ---------- potongan bersama ----------
  Widget _judul(BuildContext context, String t) => Padding(
        padding: const EdgeInsets.only(top: 2, bottom: 10),
        child: Semantics(header: true, child: Text(t, style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800, height: 1.15))),
      );
  Widget _par(String t) => Padding(padding: const EdgeInsets.only(bottom: 10), child: Text(t, style: const TextStyle(fontSize: 16, height: 1.55)));

  Widget _kartu(BuildContext context, List<Widget> anak, {bool tepi = false}) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: tepi ? null : cs.primaryContainer.withValues(alpha: .35),
        borderRadius: BorderRadius.circular(Gaya.radius),
        border: tepi ? Border.all(color: cs.primary, width: 1.5) : null,
      ),
      child: DefaultTextStyle.merge(
        style: const TextStyle(fontSize: 15.5, height: 1.5),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          for (final (i, w) in anak.indexed) ...[if (i > 0) const SizedBox(height: 8), w],
        ]),
      ),
    );
  }

  Widget _pilihan(BuildContext context, String kunci, String t, bool dipilih, VoidCallback? tekan) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Semantics(
        selected: dipilih,
        button: true,
        child: Material(
          color: dipilih ? cs.primaryContainer.withValues(alpha: .6) : cs.surface,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: BorderSide(color: dipilih ? cs.primary : cs.outlineVariant, width: dipilih ? 2 : 1.3)),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            key: ValueKey(kunci),
            onTap: tekan,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48, minWidth: double.infinity),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                child: Text(t, style: TextStyle(fontSize: 15.5, height: 1.35, fontWeight: dipilih ? FontWeight.w700 : FontWeight.w500)),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Color _benar(BuildContext c) => Theme.of(c).brightness == Brightness.dark ? const Color(0xFF7FDCA6) : const Color(0xFF0B6B3A);
  Color _belum(BuildContext c) => Theme.of(c).brightness == Brightness.dark ? const Color(0xFFFFB486) : const Color(0xFF9A3B00);

  Widget _balikan(BuildContext context, String t, bool benar) => Semantics(
        liveRegion: true,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(benar ? Icons.check_circle_rounded : Icons.lightbulb_rounded, size: 20, color: benar ? _benar(context) : _belum(context)),
            const SizedBox(width: 8),
            Expanded(child: Text(t, style: TextStyle(fontSize: 15, height: 1.45, fontWeight: FontWeight.w600, color: benar ? _benar(context) : _belum(context)))),
          ]),
        ),
      );

  Widget _jawabTebakan(BuildContext context) => _kartu(context, [
        Text('Kembali ke cerita: ${teks(peta(isi['tebak'])['tanya'])}', style: const TextStyle(fontWeight: FontWeight.w800)),
        if (k.tebak >= 0) Text('Tebakan Anda: ${k.pilihanTebak[k.tebak]}'),
        Text(teks(peta(isi['tebak'])['jawab'])),
      ], tepi: true);

  // ---------- empat langkah ----------
  List<Widget> _cerita(BuildContext context) => [
        _judul(context, teks(peta(isi['masalah'])['judul'])),
        for (final p in daftarTeks(peta(isi['masalah'])['isi'])) _par(p),
        const SizedBox(height: 8),
        Text(teks(peta(isi['tebak'])['tanya']), style: const TextStyle(fontSize: 17, height: 1.35, fontWeight: FontWeight.w800)),
        const SizedBox(height: 10),
        for (final (i, t) in k.pilihanTebak.indexed) _pilihan(context, 'tebak$i', t, k.tebak == i, () => _ubah(() => k.tebak = i)),
      ];

  List<Widget> _pelajari(BuildContext context) {
    final j = peta(isi['jelajah']), cs = Theme.of(context).colorScheme;
    final awal = [_judul(context, teks(j['judul'])), if (teks(j['petunjuk']).isNotEmpty) _par(teks(j['petunjuk']))];
    if (k.jelajah == 'takaran') {
      final t = k.takaran, c = t.banding(k.a, k.b);
      Widget geser(String nama, int nilai, int maks, void Function(int) ubah, String kunci) => Row(children: [
            SizedBox(width: 72, child: Text(nama, style: const TextStyle(fontWeight: FontWeight.w600))),
            Expanded(
              child: maks < 2
                  ? const SizedBox(height: 48)
                  : Slider(
                      key: ValueKey(kunci),
                      value: nilai.clamp(1, maks).toDouble(),
                      min: 1,
                      max: maks.toDouble(),
                      divisions: maks - 1,
                      semanticFormatterCallback: (v) => '${v.round()} ${t.satuan} $nama',
                      onChanged: (v) => _ubah(() => ubah(v.round())),
                    ),
            ),
            SizedBox(width: 72, child: Text('$nilai ${t.satuan}'.trim(), textAlign: TextAlign.end)),
          ]);
      return [
        ...awal,
        geser(t.namaA, k.a, t.maksA, (n) => k.geser(a: n), 'geserA'),
        geser(t.namaB, k.b, t.maksB, (n) => k.geser(b: n), 'geserB'),
        const SizedBox(height: 8),
        _batang(context, t.labelAcuan, t.acuanA, t.acuanB),
        _batang(context, 'Racikan Anda', k.a, k.b),
        _kartu(context, [
          Text('${k.a} : ${k.b}${_sederhana(k.a, k.b)}. ${t.label(c > 0 ? 'lebih' : (c < 0 ? 'kurang' : 'sama'))}.', style: const TextStyle(fontWeight: FontWeight.w700)),
          for (final x in const ['lebih', 'kurang', 'sama'])
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Icon(k.temu.contains(x) ? Icons.check_circle_rounded : Icons.radio_button_unchecked, size: 20, color: k.temu.contains(x) ? _benar(context) : cs.outline),
              const SizedBox(width: 8),
              Expanded(child: Text(x == 'sama' ? '${t.sama}, dengan takaran yang berbeda' : t.label(x))),
            ]),
        ]),
        if (k.temu.length == 3) _jawabTebakan(context),
      ];
    }
    final titik = k.titik;
    return [
      ...awal,
      for (final (i, t) in titik.indexed) _kartuBuka(context, i, t),
      if (titik.every((t) => k.buka.contains(teks(t['id'])))) _jawabTebakan(context),
    ];
  }

  /// Kartu yang sudah dibuka tetap terbuka, supaya isinya bisa dibandingkan.
  Widget _kartuBuka(BuildContext context, int i, Map<String, dynamic> t) {
    final cs = Theme.of(context).colorScheme, id = teks(t['id']), terbuka = k.buka.contains(id);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Semantics(
        button: !terbuka,
        child: Material(
          color: terbuka ? cs.primaryContainer.withValues(alpha: .35) : cs.surface,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: BorderSide(color: terbuka ? cs.primary.withValues(alpha: .4) : cs.outlineVariant, width: 1.3)),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            key: ValueKey('titik-$id'),
            onTap: terbuka ? null : () => _ubah(() => k.bukaTitik(id)),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(teks(t['nama']), style: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.w800)),
                    if (!terbuka)
                      Text('Ketuk untuk membuka', style: TextStyle(fontSize: 13.5, color: cs.onSurfaceVariant))
                    else ...[
                      if (teks(t['judul']).isNotEmpty) Text(teks(t['judul']), style: TextStyle(fontSize: 14, color: cs.onSurfaceVariant)),
                      const SizedBox(height: 6),
                      Text(teks(t['isi']), style: const TextStyle(fontSize: 15.5, height: 1.5)),
                      if (teks(t['catatan']).isNotEmpty) ...[const SizedBox(height: 6), Text(teks(t['catatan']), style: const TextStyle(fontSize: 15, height: 1.45, fontWeight: FontWeight.w600))],
                    ],
                  ]),
                ),
                if (!terbuka) Icon(Icons.expand_more_rounded, color: cs.primary),
              ]),
            ),
          ),
        ),
      ),
    );
  }

  String _sederhana(int a, int b) {
    final f = a.gcd(b);
    return f > 1 ? ' = ${a ~/ f} : ${b ~/ f}' : '';
  }

  /// Perbandingan sebagai batang, supaya kegiatan takaran tetap terlihat pada mapel yang tidak memakai gambar.
  Widget _batang(BuildContext context, String nama, int a, int b) {
    final cs = Theme.of(context).colorScheme;
    if (a < 1 || b < 1) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(children: [
        SizedBox(width: 104, child: Text(nama, style: const TextStyle(fontSize: 13.5))),
        Expanded(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: SizedBox(height: 16, child: Row(children: [Expanded(flex: a, child: ColoredBox(color: cs.primary, child: const SizedBox.expand())), Expanded(flex: b, child: ColoredBox(color: cs.primaryContainer, child: const SizedBox.expand()))])),
          ),
        ),
      ]),
    );
  }

  List<Widget> _latihan(BuildContext context) {
    final c = peta(isi['coba']), cs = Theme.of(context).colorScheme;
    final awal = [_judul(context, teks(c['judul'])), if (teks(c['petunjuk']).isNotEmpty) _par(teks(c['petunjuk']))];
    switch (k.coba) {
      case 'takaran':
        final t = k.takaran;
        void isiAngka(int i, int n) {
          _ubah(() => k.isiTakar(i, n));
          final s = k.takar[i] > 0 ? '${k.takar[i]}' : '';
          if (_takar[i].text != s) _takar[i].text = s;
        }
        return [
          ...awal,
          for (final (i, p) in k.pesanan.indexed) ...[
            Text(
              angka(p['a']) > 0
                  ? '${angka(p['a'])} ${t.satuan} ${t.namaA.toLowerCase()}, berapa ${t.satuan} ${t.namaB.toLowerCase()}?'.replaceAll('  ', ' ')
                  : '${angka(p['b'])} ${t.satuan} ${t.namaB.toLowerCase()}, berapa ${t.satuan} ${t.namaA.toLowerCase()}?'.replaceAll('  ', ' '),
              style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 6),
            Row(children: [
              IconButton.outlined(tooltip: 'Kurangi', onPressed: k.takar[i] < 1 ? null : () => isiAngka(i, k.takar[i] - 1), icon: const Icon(Icons.remove_rounded)),
              const SizedBox(width: 6),
              SizedBox(
                width: 84,
                child: TextField(
                  key: ValueKey('takar$i'),
                  controller: _takar[i],
                  keyboardType: TextInputType.number,
                  textAlign: TextAlign.center,
                  onTap: () => _ubah(() => k.baris = i),
                  onChanged: (v) => _ubah(() => k.isiTakar(i, int.tryParse(v.replaceAll(RegExp(r'\D'), '')) ?? 0)),
                ),
              ),
              const SizedBox(width: 6),
              IconButton.outlined(key: ValueKey('tambah$i'), tooltip: 'Tambah', onPressed: () => isiAngka(i, k.takar[i] + 1), icon: const Icon(Icons.add_rounded)),
            ]),
            if (k.cek) _balikan(context, k.takarBenar(i) ? 'Tepat. Rasionya sama dengan ${t.acuanA} : ${t.acuanB}.' : k.petunjukTakar(i), k.takarBenar(i)),
            Divider(height: 22, color: Gaya.garis(context)),
          ],
          FilledButton.tonal(key: const ValueKey('periksa'), onPressed: () => _ubah(() => k.cek = true), child: const Text('Periksa takaran')),
        ];
      case 'urut':
        return [
          ...awal,
          for (final i in k.urut)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                SizedBox(width: 26, child: Text('${i + 1}.', style: TextStyle(fontWeight: FontWeight.w800, color: cs.primary))),
                Expanded(child: Text(k.urutan[i], style: const TextStyle(fontSize: 15.5, height: 1.4))),
              ]),
            ),
          if (k.pesan.isNotEmpty) _balikan(context, k.pesan.substring(1), k.pesan.startsWith('+')),
          if (k.urut.length == k.urutan.length) _balikan(context, teks(c['selesai'], 'Urutannya lengkap.'), true),
          const SizedBox(height: 6),
          for (final i in k.acak)
            if (!k.urut.contains(i)) _pilihan(context, 'urut$i', k.urutan[i], false, () => _ubah(() => k.pilihUrut(i))),
        ];
      default:
        final n = k.bendaBenda.length;
        if (k.benda >= n) return [_judul(context, 'Latihan selesai'), _balikan(context, teks(c['selesai'], 'Semua contoh sudah dikelompokkan dengan benar.'), true)];
        final x = k.bendaBenda[k.benda], jawab = teks(x['kelompok']).trim();
        return [
          if (k.benda == 0 && !k.terjawab) ...awal,
          Text('Soal ${k.benda + 1} dari $n', style: TextStyle(fontSize: 13.5, color: cs.onSurfaceVariant)),
          const SizedBox(height: 4),
          Text(teks(x['nama']), style: const TextStyle(fontSize: 21, height: 1.25, fontWeight: FontWeight.w800)),
          const SizedBox(height: 4),
          const Text('Termasuk yang mana?', style: TextStyle(fontSize: 15)),
          const SizedBox(height: 10),
          for (final (i, x) in k.kelompok.indexed)
            if (!k.terjawab || x == jawab) _pilihan(context, 'kelompok$i', x, k.terjawab, k.terjawab ? null : () => _ubah(() => k.pilihKelompok(x))),
          if (k.pesan.isNotEmpty) _balikan(context, k.terjawab ? 'Betul. ${k.pesan.substring(1)}' : k.pesan.substring(1), k.terjawab),
          if (k.terjawab) ...[
            const SizedBox(height: 8),
            FilledButton(key: const ValueKey('soalBerikut'), onPressed: () => _ubah(k.soalBerikut), child: Text(k.benda + 1 < n ? 'Soal berikutnya' : 'Selesai latihan')),
          ],
        ];
    }
  }

  List<Widget> _penutup(BuildContext context) {
    final p = peta(isi['putus']), pilih = k.pilihanPutus;
    final hasil = k.p < 0 ? '' : teks(pilih[k.p]['hasil']);
    return [
      _judul(context, teks(p['judul'])),
      if (teks(p['isi']).isNotEmpty) _par(teks(p['isi'])),
      for (final (i, x) in pilih.indexed) _pilihan(context, 'putus$i', teks(x['teks']), k.p == i, () => _putuskan(i)),
      if (k.p >= 0) ...[
        Semantics(key: _kunciAkibat, liveRegion: true, child: _par(teks(pilih[k.p]['akibat']))),
        if (hasil == 'terbuka') _par('Tidak ada pilihan yang bebas risiko. Anda boleh membuka akibat dari pilihan lain.') else if (hasil == 'tepat') _balikan(context, 'Masalahnya selesai.', true),
      ],
      if (k.selesai || _kelas) ...[
        _kartu(context, [
          const Text('Yang perlu diingat', style: TextStyle(fontWeight: FontWeight.w800)),
          for (final x in daftarTeks(peta(isi['simpul'])['rangkuman'])) Row(crossAxisAlignment: CrossAxisAlignment.start, children: [const Text('•  '), Expanded(child: Text(x))]),
        ]),
        _kartu(context, [
          const Text('Untuk diskusi', style: TextStyle(fontWeight: FontWeight.w800)),
          Text(k.pertanyaanDiskusi),
        ]),
      ],
      if (k.selesai) _tandaSelesai(context),
    ];
  }

  Widget _tandaSelesai(BuildContext context) => _kartu(context, [
        Row(children: [
          Icon(Icons.check_circle_rounded, size: 28, color: _benar(context)),
          const SizedBox(width: 10),
          Expanded(child: Text('Sesi ini selesai', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: _benar(context)))),
        ]),
        Text(switch (widget.mode) {
          ModeSesi.siswa when widget.sudahDiskusi => 'Tanggapan diskusi Anda juga sudah terkirim.',
          ModeSesi.siswa => widget.onDiskusi != null
              ? 'Tinggal satu hal lagi: jawab pertanyaan diskusi di atas.'
              : 'Anda sudah mengerjakan semua langkah. Diskusinya belum dibuka tutor, jadi tidak ada lagi yang perlu dikerjakan sekarang.',
          ModeSesi.pratinjau => 'Ini pratinjau. Bila diskusi sudah dibuka, siswa melihat tombol "Tulis tanggapan diskusi" di sini.',
          ModeSesi.kelas => 'Lanjutkan dengan diskusi kelas.',
        }),
      ], tepi: true);
}

/// Diskusi yang menjadi langkah terakhir Sesi Interaktif, dibuka sebelum sesinya selesai.
class GerbangSesi extends StatelessWidget {
  const GerbangSesi({super.key, required this.keadaan, required this.batas, required this.onMulai});
  final KeadaanSesi keadaan;
  final String batas;
  final VoidCallback onMulai;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final mulai = keadaan.maju > 0 || keadaan.tebak >= 0;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Kerjakan Sesi Interaktif dulu', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
          const SizedBox(height: 8),
          Text(
            'Diskusi ini adalah langkah terakhir dari Sesi Interaktif "${teks(peta(keadaan.isi['masalah'])['judul'])}". '
            'Setelah sesinya selesai, Anda menulis tanggapan di sini.',
            style: const TextStyle(height: 1.5),
          ),
          if (mulai) ...[
            const SizedBox(height: 8),
            Text(keadaan.selesai ? 'Semua langkah sudah selesai. Buka sesinya untuk lanjut ke diskusi.' : 'Anda sampai di langkah ${keadaan.maju + 1} dari 4.', style: TextStyle(color: cs.onSurfaceVariant)),
          ],
          if (batas.isNotEmpty) ...[const SizedBox(height: 8), Text('Batas: $batas', style: TextStyle(fontSize: 12.5, color: cs.error))],
          const SizedBox(height: 14),
          FilledButton.icon(
            key: const ValueKey('kerjakanSesi'),
            onPressed: onMulai,
            icon: const Icon(Icons.play_arrow_rounded),
            label: Text(mulai ? 'Lanjutkan Sesi Interaktif' : 'Kerjakan Sesi Interaktif'),
          ),
        ]),
      ),
    );
  }
}

/// Tebakan dan keputusan siswa. Dipakai juga di layar diskusi dan hasil untuk tutor.
class JejakSesi extends StatelessWidget {
  const JejakSesi({super.key, required this.jejak, this.judul = 'Jejak Anda'});
  final List<(String, String)> jejak;
  final String judul;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: cs.primaryContainer.withValues(alpha: .35), borderRadius: BorderRadius.circular(Gaya.radius)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (judul.isNotEmpty) Text(judul, style: const TextStyle(fontWeight: FontWeight.w800)),
        for (final (nama, isi) in jejak) ...[
          const SizedBox(height: 8),
          Text(nama, style: TextStyle(fontSize: 12.5, color: cs.onSurfaceVariant)),
          Text(isi, style: const TextStyle(height: 1.4)),
        ],
      ]),
    );
  }
}
