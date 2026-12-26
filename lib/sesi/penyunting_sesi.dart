import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../api.dart' show ApiException, teks, angka, peta, daftar;
import '../widgets.dart';
import 'gambar_sesi.dart';
import 'gambar_unggah.dart';
import 'isi_sesi.dart';
import 'sesi_staf.dart' show PratinjauSesiScreen;
import 'sesi_view.dart' show ModeSesi;

Map<String, dynamic> kerangkaSesi() => salinIsi({
      'gambar': '',
      'masalah': {'judul': '', 'isi': ['']},
      'tebak': {'tanya': '', 'pilihan': ['', ''], 'jawab': ''},
      'jelajah': {'judul': '', 'petunjuk': '', 'jenis': 'gambar', 'titik': [{'id': 'b1'}, {'id': 'b2'}]},
      'coba': {'judul': '', 'petunjuk': '', 'jenis': 'urut', 'urutan': ['', '', '']},
      'putus': {'judul': '', 'isi': '', 'pilihan': [{'hasil': 'tepat'}, {'hasil': 'belum'}]},
      'simpul': {'rangkuman': ['']},
      'diskusi': {'tanya': ''},
      'tutor': '',
    });

/// Formulir isi empat langkah. [simpan] mengembalikan nomor perubahan yang baru.
class PenyuntingSesiScreen extends StatefulWidget {
  const PenyuntingSesiScreen({super.key, required this.judul, required this.isi, required this.baru, required this.simpan, required this.ubahKe, this.unggah, this.periksa = const []});
  final String judul;
  final Map<String, dynamic> isi;
  final bool baru;
  final int ubahKe;

  /// Fakta dari AI yang harus diperiksa tutor.
  final List<String> periksa;
  final Future<int> Function(Map<String, dynamic> isi, int ubahKe) simpan;

  /// Menyimpan gambar JPEG yang sudah dikecilkan dan mengembalikan rujukannya ("u:<id>").
  final Future<String> Function(Uint8List jpg)? unggah;

  @override
  State<PenyuntingSesiScreen> createState() => _PenyuntingSesiScreenState();
}

class _PenyuntingSesiScreenState extends State<PenyuntingSesiScreen> {
  late final Map<String, dynamic> _isi = salinIsi(widget.isi);
  late int _ke = widget.ubahKe;
  late bool _berubah = widget.baru;
  late final List<String> _awalKurang = widget.periksa.isEmpty ? const [] : [...periksaIsi(_isi), ...saranIsi(_isi)];

  /// Naik setiap susunan daftar berubah, supaya kolom isian dibuat ulang dengan nilai yang benar.
  int _susunan = 0;

  void _tandai() {
    if (!_berubah) setState(() => _berubah = true);
  }

  void _susun(VoidCallback f) => setState(() {
        f();
        _susunan++;
        _berubah = true;
      });

  Map<String, dynamic> _bagian(String k) {
    if (_isi[k] is! Map<String, dynamic>) _isi[k] = peta(_isi[k]);
    return _isi[k] as Map<String, dynamic>;
  }

  List<dynamic> _larik(Map<String, dynamic> m, String k) {
    if (m[k] is! List) m[k] = <dynamic>[];
    return m[k] as List<dynamic>;
  }

  Future<void> _simpan() async {
    FocusScope.of(context).unfocus();
    final r = await jalankan(context, () => widget.simpan(salinIsi(_isi), _ke), teksProses: 'Menyimpan...');
    if (!r.ok || !mounted) return;
    setState(() {
      _ke = r.data ?? _ke;
      _berubah = false;
    });
    final n = periksaIsi(_isi).length;
    kabar(context, n == 0 ? 'Draf tersimpan dan siap diterbitkan.' : 'Draf tersimpan. Masih ada $n hal yang perlu dilengkapi.');
  }

  // ---------- gambar ----------
  Future<void> _salinPrompt() async {
    final p = promptGambarSesi(_isi, widget.judul);
    if (p.isEmpty) return kabar(context, 'Tulis dulu paragraf di langkah Cerita. Prompt gambar disusun dari cerita itu.', galat: true);
    await Clipboard.setData(ClipboardData(text: p));
    if (mounted) kabar(context, 'Prompt gambar tersalin. Tempel di Gemini, unduh gambarnya, lalu unggah di sini.');
  }

  Future<void> _unggahGambar() async {
    final f = (await FilePicker.platform.pickFiles(type: FileType.custom, allowedExtensions: const ['png', 'jpg', 'jpeg', 'webp'], withData: true))?.files.firstOrNull;
    final asal = f?.bytes;
    if (asal == null || !mounted) return;
    if (asal.length > 20 * 1024 * 1024) return kabar(context, 'Berkas terlalu besar (maks 20 MB).', galat: true);
    final r = await jalankan(context, () async {
      final Uint8List kecil;
      try {
        kecil = await kecilkanGambar(asal);
      } catch (_) {
        throw ApiException('Gambar tidak dapat dibaca. Pastikan berkasnya PNG, JPG, atau WEBP.', kode: 'E300', fn: 'kecilkanGambar');
      }
      final id = await widget.unggah!(kecil);
      ingatGambar(id, kecil);
      return id;
    }, teksProses: 'Mengecilkan dan mengunggah gambar...');
    if (!r.ok || !mounted) return;
    _susun(() => _isi['gambar'] = r.data);
    kabar(context, 'Gambar terpasang. Ketuk Simpan supaya tidak hilang.');
  }

  Widget _formGambar() {
    final gambar = teks(_isi['gambar']), cs = Theme.of(context).colorScheme;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      _pilih('Gambar', gambar.isEmpty ? '-' : gambar, {
        '-': 'Tanpa gambar',
        if (gambarUnggahan(gambar)) gambar: 'Gambar unggahan',
        for (final e in gambarSesi.entries) e.key: e.value.nama,
      }, (v) => _isi['gambar'] = v == '-' ? '' : v),
      if (gambarUnggahan(gambar))
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: FutureBuilder<Uint8List?>(
            key: ValueKey(gambar),
            future: ambilGambar(gambar),
            initialData: gambarTeringat(gambar),
            builder: (_, s) => s.data != null
                ? ClipRRect(borderRadius: BorderRadius.circular(10), child: Image.memory(s.data!, height: 180, fit: BoxFit.contain, semanticLabel: 'Gambar yang terpasang'))
                : Text(s.connectionState == ConnectionState.done ? 'Gambar belum dapat dimuat.' : 'Memuat gambar...', style: TextStyle(color: cs.onSurfaceVariant)),
          ),
        ),
      Text('Punya gambar sendiri? Salin promptnya ke Gemini, unduh hasilnya, lalu unggah. Promptnya disusun dari cerita sesi ini.', style: TextStyle(fontSize: 13, color: cs.onSurfaceVariant)),
      const SizedBox(height: 8),
      Wrap(spacing: 8, runSpacing: 8, children: [
        OutlinedButton.icon(onPressed: _salinPrompt, icon: const Icon(Icons.copy_rounded, size: 18), label: const Text('Salin prompt gambar')),
        OutlinedButton.icon(
          onPressed: () => launchUrl(Uri.parse('https://gemini.google.com/app'), mode: LaunchMode.externalApplication),
          icon: const Icon(Icons.open_in_new_rounded, size: 18),
          label: const Text('Buka Gemini'),
        ),
        if (widget.unggah != null) FilledButton.tonalIcon(onPressed: _unggahGambar, icon: const Icon(Icons.upload_rounded, size: 18), label: const Text('Unggah gambar')),
      ]),
      const SizedBox(height: 16),
    ]);
  }

  // ---------- kolom isian ----------
  Widget _kolom(Map<String, dynamic> m, String k, String label, {int baris = 1, bool bilangan = false, String? bantuan}) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: TextFormField(
          key: ValueKey('$_susunan|${identityHashCode(m)}|$k'),
          initialValue: bilangan && angka(m[k]) == 0 ? '' : teks(m[k]),
          minLines: baris,
          maxLines: baris == 1 ? 1 : baris + 6,
          keyboardType: bilangan ? TextInputType.number : (baris > 1 ? TextInputType.multiline : TextInputType.text),
          onChanged: (v) {
            m[k] = bilangan ? (int.tryParse(v.trim()) ?? 0) : v;
            _tandai();
          },
          decoration: InputDecoration(labelText: label, helperText: bantuan, helperMaxLines: 3, alignLabelWithHint: baris > 1),
        ),
      );

  Widget _pilih(String label, String nilai, Map<String, String> opsi, void Function(String) ubah) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: DropdownButtonFormField<String>(
          key: ValueKey('$_susunan|$label|$nilai'),
          initialValue: opsi.containsKey(nilai) ? nilai : null,
          isExpanded: true,
          decoration: InputDecoration(labelText: label),
          items: [for (final e in opsi.entries) DropdownMenuItem(value: e.key, child: Text(e.value, overflow: TextOverflow.ellipsis))],
          onChanged: (v) => _susun(() => ubah(v ?? '')),
        ),
      );

  Widget _daftarTeks(Map<String, dynamic> m, String k, String label, {int baris = 1, String? bantuan}) {
    final l = _larik(m, k);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      if (bantuan != null) Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(bantuan)),
      for (var i = 0; i < l.length; i++)
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(
              child: TextFormField(
                key: ValueKey('$_susunan|${identityHashCode(l)}|$i'),
                initialValue: teks(l[i]),
                minLines: baris,
                maxLines: baris + 5,
                onChanged: (v) {
                  l[i] = v;
                  _tandai();
                },
                decoration: InputDecoration(labelText: '$label ${i + 1}', alignLabelWithHint: true),
              ),
            ),
            IconButton(tooltip: 'Hapus $label ${i + 1}', onPressed: () => _susun(() => l.removeAt(i)), icon: const Icon(Icons.close_rounded)),
          ]),
        ),
      Align(alignment: Alignment.centerLeft, child: TextButton.icon(onPressed: () => _susun(() => l.add('')), icon: const Icon(Icons.add_rounded), label: Text('Tambah ${label.toLowerCase()}'))),
    ]);
  }

  Widget _daftarObjek(Map<String, dynamic> m, String k, String label, Map<String, dynamic> Function() baru, List<Widget> Function(Map<String, dynamic> x) isi) {
    final l = _larik(m, k);
    for (var i = 0; i < l.length; i++) {
      if (l[i] is! Map<String, dynamic>) l[i] = peta(l[i]);
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      for (var i = 0; i < l.length; i++)
        Card(
          margin: const EdgeInsets.only(bottom: 12),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 2),
            child: Column(children: [
              Row(children: [
                Expanded(child: Text('$label ${i + 1}', style: const TextStyle(fontWeight: FontWeight.w800))),
                IconButton(tooltip: 'Hapus $label ${i + 1}', onPressed: () => _susun(() => l.removeAt(i)), icon: const Icon(Icons.delete_outline_rounded)),
              ]),
              ...isi(l[i] as Map<String, dynamic>),
            ]),
          ),
        ),
      TextButton.icon(onPressed: () => _susun(() => l.add(baru())), icon: const Icon(Icons.add_rounded), label: Text('Tambah ${label.toLowerCase()}')),
    ]);
  }

  Widget _langkah(int i, String judul, String bantuan, List<Widget> anak) => Card(
        margin: const EdgeInsets.only(bottom: 10),
        clipBehavior: Clip.antiAlias,
        child: ExpansionTile(
          key: PageStorageKey('langkah$i'),
          maintainState: true,
          initiallyExpanded: i == 1,
          title: Text(judul, style: const TextStyle(fontWeight: FontWeight.w800)),
          subtitle: Text(bantuan),
          childrenPadding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          expandedCrossAxisAlignment: CrossAxisAlignment.start,
          children: anak,
        ),
      );

  List<Widget> _formTakaran() {
    final t = _bagian('takaran');
    Widget dua(Widget a, Widget b) => Row(crossAxisAlignment: CrossAxisAlignment.start, children: [Expanded(child: a), const SizedBox(width: 10), Expanded(child: b)]);
    return [
      dua(_kolom(t, 'namaA', 'Besaran pertama'), _kolom(t, 'namaB', 'Besaran kedua')),
      _kolom(t, 'satuan', 'Satuan, misalnya gelas'),
      dua(_kolom(t, 'acuanA', 'Acuan pertama', bilangan: true), _kolom(t, 'acuanB', 'Acuan kedua', bilangan: true)),
      dua(_kolom(t, 'awalA', 'Awal pertama', bilangan: true), _kolom(t, 'awalB', 'Awal kedua', bilangan: true)),
      dua(_kolom(t, 'maksA', 'Batas geser pertama', bilangan: true), _kolom(t, 'maksB', 'Batas geser kedua', bilangan: true)),
      dua(_kolom(t, 'labelAcuan', 'Nama takaran acuan'), _kolom(t, 'labelAwal', 'Nama takaran awal')),
      _kolom(t, 'lebih', 'Bila besaran pertama terlalu banyak', bantuan: 'Misalnya: Lebih manis dari kemarin'),
      _kolom(t, 'kurang', 'Bila besaran pertama terlalu sedikit'),
      _kolom(t, 'sama', 'Bila rasionya sama'),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final j = _bagian('jelajah'), c = _bagian('coba'), g = gambarSesi[teks(_isi['gambar'])];
    final jenisJ = teks(j['jenis']), jenisC = teks(c['jenis']);
    final kelompok = daftarTeks(c['kelompok']);
    return PopScope(
      canPop: !_berubah,
      onPopInvokedWithResult: (sudah, _) async {
        if (sudah) return;
        final nav = Navigator.of(context);
        if (await konfirmasi(context, 'Keluar tanpa menyimpan?', 'Perubahan yang belum disimpan akan hilang.', ya: 'Keluar')) {
          setState(() => _berubah = false);
          WidgetsBinding.instance.addPostFrameCallback((_) => nav.pop());
        }
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(widget.judul, overflow: TextOverflow.ellipsis),
          actions: [
            IconButton(
              tooltip: 'Pratinjau',
              icon: const Icon(Icons.visibility_rounded),
              onPressed: () {
                final x = periksaIsi(_isi);
                if (x.isNotEmpty) return kabar(context, 'Lengkapi dulu sebelum pratinjau:\n${x.take(5).map((e) => '• $e').join('\n')}', galat: true);
                Navigator.of(context).push(MaterialPageRoute(builder: (_) => PratinjauSesiScreen(isi: salinIsi(_isi), mode: ModeSesi.pratinjau, judul: widget.judul)));
              },
            ),
            Padding(padding: const EdgeInsets.only(right: 12), child: FilledButton(onPressed: _berubah ? _simpan : null, child: const Text('Simpan'))),
          ],
        ),
        body: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 40),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 760),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                if (widget.periksa.isNotEmpty)
                  Card(
                    margin: const EdgeInsets.only(bottom: 14),
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        const Text('Periksa dulu sebelum diterbitkan', style: TextStyle(fontWeight: FontWeight.w800)),
                        const SizedBox(height: 4),
                        const Text('Hal berikut tidak ada di bacaan atau diragukan AI. AI bisa keliru, jadi periksa juga hitungan dan urutannya.'),
                        for (final x in [...widget.periksa, ..._awalKurang]) Padding(padding: const EdgeInsets.only(top: 6), child: Text('• $x')),
                      ]),
                    ),
                  ),
                _formGambar(),
                _langkah(1, '1. Cerita', 'Satu tokoh, satu masalah, lalu satu tebakan', [
                  _kolom(_bagian('masalah'), 'judul', 'Judul'),
                  _daftarTeks(_bagian('masalah'), 'isi', 'Paragraf', baris: 3),
                  _kolom(_bagian('tebak'), 'tanya', 'Pertanyaan tebakan'),
                  _daftarTeks(_bagian('tebak'), 'pilihan', 'Pilihan'),
                  _kolom(_bagian('tebak'), 'jawab', 'Jawaban dan penjelasannya', baris: 2, bantuan: 'Muncul setelah semua kartu di langkah Pelajari dibuka.'),
                ]),
                _langkah(2, '2. Pelajari', 'Kartu penjelasan dan contoh', [
                  _kolom(j, 'judul', 'Judul'),
                  _kolom(j, 'petunjuk', 'Petunjuk', baris: 2),
                  _pilih('Kegiatan', jenisJ, jenisJelajah, (v) => j['jenis'] = v),
                  if (jenisJ == 'gambar')
                    _daftarObjek(j, 'titik', 'Kartu', () => {'id': 'b${DateTime.now().microsecondsSinceEpoch}'}, (x) => [
                          if (g != null && g.titik.isNotEmpty)
                            _pilih('Letak pada gambar', teks(x['id']), {for (final t in g.titik) t.id: t.nama, if (!g.titik.any((t) => t.id == teks(x['id']))) teks(x['id'], 'b'): 'Tidak ada di gambar'}, (v) => x['id'] = v),
                          _kolom(x, 'nama', 'Nama'),
                          _kolom(x, 'judul', 'Keterangan singkat (boleh kosong)'),
                          _kolom(x, 'isi', 'Penjelasan', baris: 2),
                          _kolom(x, 'catatan', 'Contoh', baris: 2),
                        ])
                  else if (jenisJ == 'takaran')
                    ..._formTakaran(),
                ]),
                _langkah(3, '3. Latihan', 'Tiap soal hanya punya satu jawaban yang benar', [
                  _kolom(c, 'judul', 'Judul'),
                  _kolom(c, 'petunjuk', 'Petunjuk', baris: 2),
                  _pilih('Kegiatan latihan', jenisC, jenisCoba, (v) => c['jenis'] = v),
                  if (jenisC == 'urut') _daftarTeks(c, 'urutan', 'Kejadian', bantuan: 'Tulis dalam urutan yang benar. Aplikasi yang mengacaknya untuk siswa.'),
                  if (jenisC == 'kelompok') ...[
                    _daftarTeks(c, 'kelompok', 'Kelompok'),
                    TextButton.icon(onPressed: () => _susun(() {}), icon: const Icon(Icons.refresh_rounded), label: const Text('Perbarui pilihan kelompok di bawah')),
                    _daftarObjek(c, 'benda', 'Benda', () => <String, dynamic>{}, (x) => [
                          _kolom(x, 'nama', 'Nama'),
                          _pilih('Termasuk kelompok', teks(x['kelompok']), {for (final k in kelompok) k: k}, (v) => x['kelompok'] = v),
                          _kolom(x, 'petunjuk', 'Petunjuk bila salah', baris: 2, bantuan: 'Arahkan siswa tanpa memberi tahu jawabannya.'),
                          _kolom(x, 'alasan', 'Alasan bila benar', baris: 2, bantuan: 'Jelaskan mengapa jawabannya benar.'),
                        ]),
                  ],
                  if (jenisC == 'takaran') ...[
                    if (jenisJ != 'takaran') ..._formTakaran(),
                    _daftarObjek(c, 'pesanan', 'Soal', () => {'a': 0, 'b': 0}, (x) => [
                          _kolom(x, 'a', 'Besaran pertama diketahui', bilangan: true),
                          _kolom(x, 'b', 'Atau besaran kedua diketahui', bilangan: true, bantuan: 'Isi salah satu saja.'),
                        ]),
                  ],
                  if (jenisC != 'takaran') _kolom(c, 'selesai', 'Kalimat penutup latihan', baris: 2),
                ]),
                _langkah(4, '4. Penutup', 'Selesaikan masalah di cerita, rangkuman, lalu diskusi', [
                  _kolom(_bagian('putus'), 'judul', 'Pertanyaan'),
                  _kolom(_bagian('putus'), 'isi', 'Keadaan', baris: 2),
                  _daftarObjek(_bagian('putus'), 'pilihan', 'Tindakan', () => {'hasil': 'belum'}, (x) => [
                        _kolom(x, 'teks', 'Tindakan'),
                        _kolom(x, 'akibat', 'Akibatnya', baris: 2),
                        _pilih('Hasil', teks(x['hasil']), hasilPutus, (v) => x['hasil'] = v),
                      ]),
                  _daftarTeks(_bagian('simpul'), 'rangkuman', 'Rangkuman', baris: 2),
                  _kolom(_bagian('diskusi'), 'tanya', 'Pertanyaan diskusi', baris: 3),
                ]),
                _langkah(5, 'Catatan tutor', 'Hanya tampil di mode kelas', [_kolom(_isi, 'tutor', 'Catatan', baris: 3)]),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}
