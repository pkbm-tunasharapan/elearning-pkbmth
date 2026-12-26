import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import 'api.dart';
import 'berkas.dart';
import 'buku_templat.dart';
import 'penanda.dart';
import 'session.dart';
import 'simpan_lokal.dart';
import 'siswa/sesi_siswa.dart';
import 'widgets.dart';

/// v1.191.0 - Buku Sumber: buku acuan (judul + tautan) tiap mapel per rombel, supaya siswa bisa membaca bukunya secara utuh.
/// Disimpan di Supabase (buku_sumber); hak ubah diputuskan server.

/// Situs buku resmi (SIBI, Kemendikdasmen).
const urlSibi = 'https://buku.kemendikdasmen.go.id/';

/// Alamat yang disalin orang sering tanpa "https://"; dirapikan supaya tidak ditolak.
String rapikanUrlBuku(String s) {
  final t = s.trim();
  if (t.isEmpty) return '';
  if (RegExp(r'^http://', caseSensitive: false).hasMatch(t)) return 'https://${t.substring(7)}';
  return RegExp(r'^[a-z][a-z0-9+.-]*:', caseSensitive: false).hasMatch(t) ? t : 'https://$t';
}

/// '' bila sah (aturannya sama dengan bs_staf_simpan).
String periksaUrlBuku(String s) {
  final t = rapikanUrlBuku(s);
  if (t.isEmpty) return 'Tempel tautan bukunya.';
  return t.length <= 1000 && RegExp(r'''^https://[^\s/?#"'<>\\@]+\.[^\s"'<>\\]+$''', caseSensitive: false).hasMatch(t) ? '' : 'Tautan tidak sah. Salin alamat lengkap bukunya.';
}

/// Rentang halaman seperti "6-11" pernah diubah Spreadsheet menjadi tanggal ("2026-06-11 00:00"); dikembalikan ke bentuk asalnya.
String perbaikiHalaman(String s) =>
    s.replaceAllMapped(RegExp(r'(halaman\s+)20\d\d-(\d\d)-(\d\d) 00:00'), (m) => '${m[1]}${int.parse(m[2]!)}-${int.parse(m[3]!)}');

/// Halaman buku yang dibahas sebuah materi, dari baris "Rujukan: ..., halaman 91-93." ('' bila tidak ada).
String halamanRujukan(String konten) =>
    RegExp(r'Rujukan:[^\n]*?\shalaman\s+(\d+(?:\s*[-–,]\s*\d+)*)').firstMatch(perbaikiHalaman(konten))?.group(1)?.trim() ?? '';

Future<void> bukaBuku(BuildContext context, String url) async {
  final u = Uri.tryParse(url);
  final ok = u != null && u.isScheme('https') && await launchUrl(u, mode: LaunchMode.externalApplication).catchError((_) => false);
  if (!ok && context.mounted) kabar(context, 'Tautan buku tidak dapat dibuka.', galat: true);
}

// ───────────────────────── siswa ─────────────────────────

/// Buku satu mapel untuk siswa. Simpanan di HP dipakai saat server tidak menjawab.
Future<List<Map<String, dynamic>>> muatBukuSiswa(String idMapel) async {
  final s = SesiSiswa.instance, kunci = 'bs|${s.idRombel}|$idMapel';
  final r = await rpcBelajar('bs_siswa', {'p_tanda': teks(s.data['tandaBelajar']), 'p_nama': s.nama, 'p_id_mapel': idMapel});
  if (r != null) SimpanLokal.tulis(kunci, {'buku': r['buku']});
  return daftar((r ?? SimpanLokal.baca(kunci))?['buku']).map(peta).toList();
}

/// Kartu buku untuk siswa. Tidak tampil bila mapelnya belum punya buku. [halaman] = halaman yang dibahas materi yang sedang dibuka.
class KartuBukuSiswa extends StatefulWidget {
  const KartuBukuSiswa({super.key, required this.idMapel, this.halaman = '', this.muat});
  final String idMapel, halaman;

  /// Pengganti pemuat data (untuk tes).
  final Future<List<Map<String, dynamic>>> Function()? muat;

  @override
  State<KartuBukuSiswa> createState() => _KartuBukuSiswaState();
}

class _KartuBukuSiswaState extends State<KartuBukuSiswa> {
  late final Future<List<Map<String, dynamic>>> _buku = (widget.muat ?? () => muatBukuSiswa(widget.idMapel))();

  @override
  Widget build(BuildContext context) => FutureBuilder<List<Map<String, dynamic>>>(
        future: _buku,
        builder: (context, snap) {
          final buku = snap.data ?? const <Map<String, dynamic>>[];
          if (buku.isEmpty) return const SizedBox.shrink();
          final cs = Theme.of(context).colorScheme;
          return Card(
            margin: const EdgeInsets.only(top: 12),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    const Text('Buku sumber', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
                    const SizedBox(height: 2),
                    Text(widget.halaman.isEmpty ? 'Materi mapel ini disusun dari buku berikut.' : 'Materi ini membahas halaman ${widget.halaman}.',
                        style: TextStyle(fontSize: 13, color: cs.onSurfaceVariant)),
                  ]),
                ),
                for (final b in buku)
                  ListTile(
                    leading: IkonBulat(Icons.auto_stories_rounded, warna: cs.primary, ukuran: 40, sudut: 12),
                    title: Text(teks(b['judul'])),
                    subtitle: teks(b['ket']).isEmpty ? null : Text(teks(b['ket'])),
                    trailing: const Icon(Icons.open_in_new_rounded, size: 20),
                    onTap: () => bukaBuku(context, teks(b['url'])),
                  ),
              ]),
            ),
          );
        },
      );
}

// ───────────────────────── staf ─────────────────────────

/// Mapel yang boleh dibuka staf ini beserta bukunya. Null bila server tidak menjawab.
Future<List<Map<String, dynamic>>?> muatBukuStaf([String? idMapel]) async {
  final r = await rpcBelajar('bs_staf_daftar', {'p_tanda': await TandaStaf.ambil(Sesi.instance.token), 'p_id_mapel': idMapel});
  return r == null ? null : daftar(r['mapel']).map(peta).toList();
}

/// Buku satu mapel untuk dicetak di RPP; [] bila belum ada atau server tidak menjawab.
Future<List<Map<String, dynamic>>> bukuUntukRpp(String idMapel) async {
  try {
    final m = await muatBukuStaf(idMapel);
    return m == null || m.isEmpty ? const [] : daftar(m.first['buku']).map(peta).toList();
  } catch (_) {
    return const [];
  }
}

Future<Map<String, dynamic>> _panggil(String fn, Map<String, dynamic> arg) async {
  final r = await rpcTulisStaf(Sesi.instance.token, fn, arg);
  if (r == null) throw ApiException('Buku sumber sedang tidak dapat disimpan. Coba lagi sebentar lagi.', kode: 'E300', fn: fn);
  if (r['sukses'] != true) throw ApiException(teks(r['pesan'], 'Permintaan ditolak.'), kode: 'E300', fn: fn);
  return r;
}

/// Pengelolaan buku sumber. [idMapel] kosong = semua mapel per rombel.
class BukuSumberScreen extends StatefulWidget {
  const BukuSumberScreen({super.key, this.idMapel = '', this.judul = '', this.muat});
  final String idMapel, judul;

  /// Pengganti pemuat data (untuk tes).
  final Future<List<Map<String, dynamic>>?> Function()? muat;

  @override
  State<BukuSumberScreen> createState() => _BukuSumberScreenState();
}

class _BukuSumberScreenState extends State<BukuSumberScreen> {
  int _v = 0;
  bool _kosongSaja = false;
  bool get _satu => widget.idMapel.isNotEmpty;

  Future<void> _ubah(Map<String, dynamic> m, [Map<String, dynamic>? b]) async {
    // Judul ditawarkan dari rujukan materi hanya untuk buku pertama.
    final h = await showDialog<Map<String, dynamic>>(
        context: context, builder: (_) => FormBuku(buku: b, judulAwal: b == null && daftar(m['buku']).isEmpty ? teks(m['rujukan']) : ''));
    if (h == null || !mounted) return;
    if (h['hapus'] == true) {
      if (!await konfirmasi(context, 'Hapus buku ini?', '"${teks(b!['judul'])}" tidak lagi tampil di ${teks(m['namaMapel'])} ${teks(m['namaRombel'])}.', ya: 'Hapus') || !mounted) return;
      final r = await jalankan(context, () => _panggil('bs_staf_hapus', {'p_id_mapel': teks(m['idMapel']), 'p_id': b['id']}), teksProses: 'Menghapus...');
      if (r.ok && mounted) setState(() => _v++);
      return;
    }
    final r = await jalankan(context,
        () => _panggil('bs_staf_simpan', {'p_id_mapel': teks(m['idMapel']), 'p_id': b?['id'], 'p_judul': h['judul'], 'p_url': h['url'], 'p_ket': h['ket'], 'p_tutor_saja': h['tutorSaja']}),
        teksProses: 'Menyimpan...');
    if (!r.ok || !mounted) return;
    kabar(context, 'Buku sumber disimpan.');
    setState(() => _v++);
  }

  Future<void> _unduhTemplat(List<Map<String, dynamic>> semua) =>
      bagikanXlsx(context, buatTemplatBuku(semua.where((m) => m['ubah'] == true).toList()), 'Templat Buku Sumber.xlsx');

  Future<void> _unggahTemplat(List<Map<String, dynamic>> semua) async {
    final f = await FilePicker.platform.pickFiles(type: FileType.custom, allowedExtensions: const ['xlsx'], withData: true);
    if (f == null || f.files.isEmpty || !mounted) return;
    final x = f.files.first;
    if (x.size > 4 * 1048576) return kabar(context, 'File terlalu besar (maksimal 4 MB).', galat: true);
    final HasilTemplatBuku h;
    try {
      final b = x.bytes ?? (x.path != null ? await File(x.path!).readAsBytes() : Uint8List(0));
      h = bacaTemplatBuku(b, semua.where((m) => m['ubah'] == true).toList());
    } on FormatException catch (e) {
      if (mounted) kabar(context, e.message, galat: true);
      return;
    }
    if (!mounted) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(h.kirim.isEmpty ? 'Tidak ada buku yang berubah' : 'Simpan ${h.kirim.length} buku?'),
        content: SizedBox(
          width: 520,
          child: ListView(shrinkWrap: true, children: [
            Text('${h.baru} buku baru · ${h.berubah} diperbarui · ${h.sama} sudah sama · ${h.tanpaTautan} baris tanpa tautan dilewati.'),
            if (h.salah.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text('Tidak disimpan (${h.salah.length}):', style: TextStyle(color: Theme.of(c).colorScheme.error, fontWeight: FontWeight.w700)),
              for (final s in h.salah) Text('• $s', style: const TextStyle(fontSize: 13)),
            ],
            const SizedBox(height: 8),
            for (final b in h.kirim)
              Padding(padding: const EdgeInsets.symmetric(vertical: 2), child: Text('${b['nama']}: ${b['judul']}${b['tutorSaja'] == true ? ' (khusus tutor)' : ''}', style: const TextStyle(fontSize: 13))),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(h.kirim.isEmpty ? 'Tutup' : 'Batal')),
          if (h.kirim.isNotEmpty) FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Simpan')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final r = await jalankan(context, () => _panggil('bs_staf_unggah', {'p_isi': h.kirim}), teksProses: 'Menyimpan buku...');
    if (!r.ok || !mounted) return;
    final gagal = daftar(r.data!['gagal']).map(teks).toList();
    kabar(context, '${angka(r.data!['tersimpan'])} buku disimpan.${gagal.isEmpty ? '' : ' ${gagal.length} ditolak: ${gagal.take(3).join('; ')}'}', galat: gagal.isNotEmpty);
    setState(() => _v++);
  }

  Widget _mapel(Map<String, dynamic> m) {
    final cs = Theme.of(context).colorScheme;
    final buku = daftar(m['buku']).map(peta).toList(), ubah = m['ubah'] == true, rujukan = teks(m['rujukan']);
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(teks(m['namaMapel']), style: const TextStyle(fontWeight: FontWeight.w800)),
              if (buku.isEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(rujukan.isEmpty ? 'Belum ada buku.' : 'Belum ada tautan. Materinya merujuk: $rujukan', style: TextStyle(fontSize: 13, color: cs.onSurfaceVariant)),
                ),
            ]),
          ),
          for (final b in buku)
            ListTile(
              leading: IkonBulat(Icons.auto_stories_rounded, warna: cs.primary, ukuran: 40, sudut: 12),
              title: Text(teks(b['judul'])),
              subtitle: Text([if (teks(b['ket']).isNotEmpty) teks(b['ket']), b['tutorSaja'] == true ? 'Khusus tutor' : 'Tampil untuk siswa'].join(' · ')),
              trailing: ubah ? IconButton(tooltip: 'Ubah buku', onPressed: () => _ubah(m, b), icon: const Icon(Icons.edit_rounded)) : const Icon(Icons.open_in_new_rounded, size: 20),
              onTap: () => bukaBuku(context, teks(b['url'])),
            ),
          if (ubah)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: TextButton.icon(onPressed: () => _ubah(m), icon: const Icon(Icons.add_rounded), label: Text(buku.isEmpty ? 'Tambah tautan buku' : 'Tambah buku lain')),
            ),
        ]),
      ),
    );
  }

  Widget _isi(List<Map<String, dynamic>> semua, String q, Widget kolom) {
    bool kosong(Map<String, dynamic> m) => !daftar(m['buku']).any((b) => peta(b)['tutorSaja'] != true);
    final grup = <String, List<Map<String, dynamic>>>{};
    for (final m in semua) {
      if ((_kosongSaja && !kosong(m)) || !cocokCari({'a': m['namaMapel'], 'b': m['namaRombel'], 'c': m['rujukan'], 'd': m['buku']}, q)) continue;
      grup.putIfAbsent(teks(m['namaRombel']), () => []).add(m);
    }
    // "Kelas B7", "A2", "Kelas C10": diurutkan tanpa kata "Kelas" dan menurut angkanya.
    String k(String s) => s.replaceFirst(RegExp(r'^kelas\s+', caseSensitive: false), '').replaceAllMapped(RegExp(r'\d+'), (m) => m[0]!.padLeft(4, '0'));
    final rombel = grup.keys.toList()..sort((a, b) => k(a).compareTo(k(b)));
    final ada = semua.where((m) => !kosong(m)).length;
    return ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 32), children: [
      const Text('Siswa melihat buku ini di halaman mapel dan di setiap materi, supaya bisa membaca bukunya secara utuh.'),
      const SizedBox(height: 8),
      Wrap(spacing: 8, runSpacing: 8, children: [
        if (!_satu && semua.any((m) => m['ubah'] == true)) ...[
          OutlinedButton.icon(onPressed: () => _unduhTemplat(semua), icon: const Icon(Icons.download_rounded), label: const Text('Unduh templat')),
          OutlinedButton.icon(onPressed: () => _unggahTemplat(semua), icon: const Icon(Icons.upload_file_rounded), label: const Text('Unggah templat')),
        ],
        OutlinedButton.icon(onPressed: () => bukaBuku(context, urlSibi), icon: const Icon(Icons.travel_explore_rounded), label: const Text('Cari di situs buku resmi (SIBI)')),
      ]),
      if (!_satu) ...[
        kolom,
        Row(children: [
          Expanded(child: Text('$ada dari ${semua.length} mapel sudah punya buku untuk siswa', style: const TextStyle(fontWeight: FontWeight.w700))),
          FilterChip(label: const Text('Belum ada'), selected: _kosongSaja, onSelected: (v) => setState(() => _kosongSaja = v)),
        ]),
      ],
      if (grup.isEmpty)
        Kosong(pesan: semua.isEmpty ? 'Belum ada mata pelajaran yang dapat Anda buka.' : (_kosongSaja && q.isEmpty ? 'Semua mapel sudah punya buku.' : 'Tidak ada mapel yang cocok.'), ikon: Icons.auto_stories_outlined),
      for (final r in rombel) ...[JudulBagian(r, sub: '${grup[r]!.length} mapel'), for (final m in grup[r]!) _mapel(m)],
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final badan = Muatan<List<Map<String, dynamic>>>(
      key: ValueKey(_v),
      muat: () async =>
          await (widget.muat ?? () => muatBukuStaf(_satu ? widget.idMapel : null))() ??
          (throw ApiException('Buku sumber sedang tidak dapat dimuat. Periksa jaringan, lalu coba lagi.', kode: 'E300', fn: 'bs_staf_daftar')),
      bangun: (context, d, _) => DaftarDenganCari(petunjuk: 'Cari mapel, kelas, atau judul buku', isi: (context, q, kolom) => _isi(d, q, kolom)),
    );
    return _satu ? Scaffold(appBar: AppBar(title: Text('Buku sumber · ${widget.judul}', overflow: TextOverflow.ellipsis)), body: badan) : badan;
  }
}

/// Hasil: {judul, url, ket, tutorSaja} atau {hapus: true}; null = batal.
class FormBuku extends StatefulWidget {
  const FormBuku({super.key, this.buku, this.judulAwal = ''});
  final Map<String, dynamic>? buku;
  final String judulAwal;

  @override
  State<FormBuku> createState() => _FormBukuState();
}

class _FormBukuState extends State<FormBuku> {
  late final _judul = TextEditingController(text: teks(widget.buku?['judul'], widget.judulAwal));
  late final _url = TextEditingController(text: teks(widget.buku?['url']));
  late final _ket = TextEditingController(text: teks(widget.buku?['ket']));
  late bool _tutor = widget.buku?['tutorSaja'] == true;
  String? _galatJudul, _galatUrl;

  @override
  void dispose() {
    _judul.dispose();
    _url.dispose();
    _ket.dispose();
    super.dispose();
  }

  void _simpan() {
    final g = periksaUrlBuku(_url.text);
    setState(() {
      _galatJudul = _judul.text.trim().isEmpty ? 'Judul buku wajib diisi.' : null;
      _galatUrl = g.isEmpty ? null : g;
    });
    if (_galatJudul != null || _galatUrl != null) return;
    Navigator.pop(context, {'judul': _judul.text.trim(), 'url': rapikanUrlBuku(_url.text), 'ket': _ket.text.trim(), 'tutorSaja': _tutor});
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(widget.buku == null ? 'Tambah buku' : 'Ubah buku'),
        content: SizedBox(
          width: 460,
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              const SizedBox(height: 6),
              TextField(controller: _judul, maxLength: 200, maxLines: null, decoration: InputDecoration(labelText: 'Judul buku', errorText: _galatJudul)),
              TextField(
                controller: _url,
                keyboardType: TextInputType.url,
                autocorrect: false,
                decoration: InputDecoration(
                  labelText: 'Tautan buku',
                  hintText: 'https://...',
                  errorText: _galatUrl,
                  helperText: 'Dari Google Drive: atur izinnya ke "Siapa saja yang memiliki link".',
                  helperMaxLines: 2,
                ),
              ),
              const SizedBox(height: 12),
              TextField(controller: _ket, maxLength: 200, decoration: const InputDecoration(labelText: 'Keterangan (boleh kosong)', hintText: 'mis. Buku Siswa, edisi revisi 2023')),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                value: _tutor,
                onChanged: (v) => setState(() => _tutor = v == true),
                title: const Text('Khusus tutor'),
                subtitle: const Text('Tidak tampil untuk siswa, misalnya Panduan Guru.'),
              ),
            ]),
          ),
        ),
        actions: [
          if (widget.buku != null) TextButton(onPressed: () => Navigator.pop(context, {'hapus': true}), child: Text('Hapus', style: TextStyle(color: Theme.of(context).colorScheme.error))),
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Batal')),
          FilledButton(onPressed: _simpan, child: const Text('Simpan')),
        ],
      );
}
