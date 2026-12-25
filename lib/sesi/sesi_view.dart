import 'package:flutter/material.dart';

import '../api.dart' show teks, angka, peta;
import '../theme.dart';
import 'gambar_sesi.dart';
import 'isi_sesi.dart';

/// Siswa: kemajuan disimpan. Pratinjau: persis seperti siswa, tidak disimpan. Kelas: untuk proyektor, semua langkah terbuka,
/// huruf besar, dan catatan tutor tampil.
enum ModeSesi { siswa, pratinjau, kelas }

const _panduanTutor = [
  'Bacakan ceritanya, lalu diam sebentar. Tanyakan siapa yang pernah mengalami hal serupa.',
  'Minta semua siswa memilih, juga yang ragu. Hitung suaranya dan jangan sebutkan jawabannya.',
  'Minta siswa bergantian menentukan apa yang disentuh atau digeser.',
  'Kerjakan berpasangan. Bila salah, tanyakan alasannya sebelum mencoba lagi.',
  'Minta siswa mengangkat tangan untuk tiap pilihan, lalu buka akibatnya satu per satu.',
  'Beri waktu sekitar 3 menit untuk menulis. Baru sesudah itu buka rangkumannya.',
  'Mulai dari siswa yang pilihannya berbeda.',
];

/// Tujuh langkah Sesi Interaktif. [onUbah] dipanggil setiap kali kemajuan berubah (langkah = true bila pindah langkah).
class SesiView extends StatefulWidget {
  const SesiView({super.key, required this.keadaan, required this.mode, this.onUbah, this.onDiskusi, this.status});
  final KeadaanSesi keadaan;
  final ModeSesi mode;
  final void Function(bool langkah)? onUbah;
  final VoidCallback? onDiskusi;

  /// Keterangan kecil di bawah langkah, mis. "Tersimpan".
  final Widget? status;

  @override
  State<SesiView> createState() => _SesiViewState();
}

class _SesiViewState extends State<SesiView> {
  final _gulir = ScrollController();
  late final _simpulan = TextEditingController(text: k.simpulan);
  late List<TextEditingController> _takar = _buatTakar();

  KeadaanSesi get k => widget.keadaan;
  Map<String, dynamic> get isi => k.isi;
  bool get _kelas => widget.mode == ModeSesi.kelas;

  List<TextEditingController> _buatTakar() => [for (final n in k.takar) TextEditingController(text: n > 0 ? '$n' : '')];

  @override
  void didUpdateWidget(SesiView lama) {
    super.didUpdateWidget(lama);
    if (identical(lama.keadaan, widget.keadaan)) return;
    for (final c in _takar) {
      c.dispose();
    }
    _takar = _buatTakar();
    _simpulan.text = k.simpulan;
  }

  @override
  void dispose() {
    _gulir.dispose();
    _simpulan.dispose();
    for (final c in _takar) {
      c.dispose();
    }
    super.dispose();
  }

  void _ubah(VoidCallback f) {
    setState(f);
    widget.onUbah?.call(false);
  }

  void _ke(int s) {
    setState(() => k.ke(s));
    if (_gulir.hasClients) _gulir.jumpTo(0);
    widget.onUbah?.call(true);
  }

  @override
  Widget build(BuildContext context) {
    final gambar = teks(isi['gambar']), g = gambarSesi[gambar];
    final ada = g != null && svgSesi(gambar, k).isNotEmpty;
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
              Widget panggung() => PanggungSesi(gambar: gambar, keadaan: k, onTitik: (id) => _ubah(() => k.bukaTitik(id)));
              Widget latar(Widget anak) => DecoratedBox(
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
                if (ada) SizedBox(height: tinggi, child: latar(SizedBox(width: tinggi / .75, child: panggung()))),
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
        for (var i = 0; i < 7; i++)
          Expanded(
            child: Padding(
              padding: EdgeInsets.only(right: i < 6 ? 4 : 0),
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
                        child: Text('${i + 1}', textScaler: TextScaler.noScaling, style: TextStyle(fontWeight: FontWeight.w700, color: i == s ? cs.onPrimary : cs.onSurface.withValues(alpha: i <= k.maju || _kelas ? 1 : .45))),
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
        Expanded(child: Text('Langkah ${s + 1} dari 7: ${langkahSesi[s]}', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: cs.onSurfaceVariant))),
        if (widget.status != null) widget.status!,
      ]),
      const SizedBox(height: 4),
      ...switch (s) { 0 => _masalah(context), 1 => _tebak(context), 2 => _jelajah(context), 3 => _coba(context), 4 => _putuskan(context), 5 => _simpul(context), _ => _diskusi(context) },
      const SizedBox(height: 20),
      if (kurang.isNotEmpty) Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(kurang, style: TextStyle(fontSize: 13.5, color: cs.onSurfaceVariant))),
      Wrap(spacing: 10, runSpacing: 10, children: [
        if (s > 0) OutlinedButton(key: const ValueKey('kembali'), onPressed: () => _ke(s - 1), child: const Text('Kembali')),
        if (s < 6)
          FilledButton(
            key: const ValueKey('lanjut'),
            onPressed: kurang.isEmpty ? () => _ke(s + 1) : null,
            child: Text(const ['Lihat pilihannya', 'Buktikan', 'Lanjut berlatih', 'Hadapi masalahnya', 'Simpulkan', 'Lanjut ke diskusi'][s]),
          )
        else if (widget.onDiskusi != null)
          FilledButton.icon(key: const ValueKey('diskusi'), onPressed: widget.onDiskusi, icon: const Icon(Icons.forum_rounded), label: const Text('Tulis tanggapan diskusi')),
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

  Widget _pilihan(BuildContext context, String kunci, String t, bool dipilih, VoidCallback tekan) {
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
        if (k.tebak >= 0) Text('Tebakan awal Anda: ${k.pilihanTebak[k.tebak]}', style: const TextStyle(fontWeight: FontWeight.w700)),
        Text(teks(peta(isi['tebak'])['jawab'])),
      ]);

  // ---------- tujuh langkah ----------
  List<Widget> _masalah(BuildContext context) => [_judul(context, teks(peta(isi['masalah'])['judul'])), for (final p in daftarTeks(peta(isi['masalah'])['isi'])) _par(p)];

  List<Widget> _tebak(BuildContext context) => [
        _judul(context, teks(peta(isi['tebak'])['tanya'])),
        _par('Pilih yang paling masuk akal bagi Anda. Tebakan tidak dinilai.'),
        for (final (i, t) in k.pilihanTebak.indexed) _pilihan(context, 'tebak$i', t, k.tebak == i, () => _ubah(() => k.tebak = i)),
      ];

  List<Widget> _jelajah(BuildContext context) {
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
    final titik = k.titik, dibuka = k.buka.toSet();
    final kini = k.buka.isEmpty ? null : titik.where((t) => teks(t['id']) == k.buka.last).firstOrNull;
    return [
      ...awal,
      Text('Terbuka ${dibuka.length} dari ${titik.length}', style: TextStyle(fontSize: 13.5, color: cs.onSurfaceVariant)),
      const SizedBox(height: 8),
      Wrap(spacing: 8, runSpacing: 6, children: [
        for (final t in titik)
          ChoiceChip(
            key: ValueKey('titik-${teks(t['id'])}'),
            label: Text(teks(t['nama'])),
            avatar: dibuka.contains(teks(t['id'])) && kini != t ? Icon(Icons.check_rounded, size: 18, color: cs.primary) : null,
            showCheckmark: false,
            selected: kini != null && teks(kini['id']) == teks(t['id']),
            onSelected: (_) => _ubah(() => k.bukaTitik(teks(t['id']))),
          ),
      ]),
      if (kini != null)
        Semantics(
          liveRegion: true,
          child: _kartu(context, [
            Text([teks(kini['nama']), teks(kini['judul'])].where((x) => x.isNotEmpty).join(': '), style: const TextStyle(fontWeight: FontWeight.w800)),
            Text(teks(kini['isi'])),
            if (teks(kini['catatan']).isNotEmpty) Text(teks(kini['catatan']), style: TextStyle(color: cs.onSurfaceVariant)),
          ]),
        ),
      if (dibuka.length == titik.length) _jawabTebakan(context),
    ];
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

  List<Widget> _coba(BuildContext context) {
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
        return [
          ...awal,
          if (k.benda < n) ...[
            Text('${k.benda + 1} dari $n', style: TextStyle(fontSize: 13.5, color: cs.onSurfaceVariant)),
            const SizedBox(height: 4),
            Text(teks(k.bendaBenda[k.benda]['nama']), style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
            const SizedBox(height: 12),
            for (final (i, x) in k.kelompok.indexed) _pilihan(context, 'kelompok$i', x, false, () => _ubah(() => k.pilihKelompok(x))),
          ],
          if (k.pesan.isNotEmpty) _balikan(context, k.pesan.substring(1), k.pesan.startsWith('+')),
          if (k.benda >= n) _balikan(context, teks(c['selesai'], 'Semuanya sudah dikelompokkan.'), true),
        ];
    }
  }

  List<Widget> _putuskan(BuildContext context) {
    final p = peta(isi['putus']), pilih = k.pilihanPutus;
    final hasil = k.p < 0 ? '' : teks(pilih[k.p]['hasil']);
    return [
      _judul(context, teks(p['judul'])),
      if (teks(p['isi']).isNotEmpty) _par(teks(p['isi'])),
      for (final (i, x) in pilih.indexed) _pilihan(context, 'putus$i', teks(x['teks']), k.p == i, () => _ubah(() => k.putuskan(i))),
      if (k.p >= 0)
        Semantics(
          liveRegion: true,
          child: _kartu(context, [
            Text(teks(pilih[k.p]['akibat'])),
            if (hasil == 'terbuka')
              const Text('Tidak ada pilihan yang bebas risiko. Buka juga akibat dari pilihan lain.')
            else
              _balikan(context, hasil == 'tepat' ? 'Masalah selesai.' : 'Masalah belum selesai. Coba tindakan lain.', hasil == 'tepat'),
          ]),
        ),
    ];
  }

  List<Widget> _simpul(BuildContext context) {
    final s = peta(isi['simpul']);
    return [
      _judul(context, 'Jelaskan dengan kata-kata Anda'),
      _par(teks(s['perintah'])),
      TextField(
        key: const ValueKey('simpulan'),
        controller: _simpulan,
        minLines: 3,
        maxLines: 8,
        maxLength: 1500,
        onChanged: (v) => _ubah(() => k.simpulan = v),
        decoration: const InputDecoration(hintText: 'Satu atau dua kalimat sudah cukup.'),
      ),
      if (!k.banding && !_kelas)
        FilledButton.tonal(
          key: const ValueKey('bandingkan'),
          onPressed: hitungKata(k.simpulan) < 5 ? null : () => _ubah(() => k.banding = true),
          child: const Text('Bandingkan dengan rangkuman'),
        )
      else
        _kartu(context, [
          const Text('Bandingkan dengan rangkuman ini', style: TextStyle(fontWeight: FontWeight.w800)),
          for (final x in daftarTeks(s['rangkuman'])) Row(crossAxisAlignment: CrossAxisAlignment.start, children: [const Text('•  '), Expanded(child: Text(x))]),
          if (!_kelas) const Text('Ada yang belum Anda sebut? Tambahkan pada tulisan di atas.'),
        ]),
    ];
  }

  List<Widget> _diskusi(BuildContext context) => [
        _judul(context, 'Bawa ke diskusi'),
        if (k.jejak.isNotEmpty) JejakSesi(jejak: k.jejak),
        const SizedBox(height: 14),
        _par(k.pertanyaanDiskusi),
        if (widget.mode == ModeSesi.siswa && widget.onDiskusi == null) _par('Diskusi sesi ini belum dibuka tutor. Hasil Anda sudah tersimpan.'),
      ];
}

/// Tebakan, keputusan, dan simpulan siswa. Dipakai juga di layar diskusi dan hasil untuk tutor.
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
