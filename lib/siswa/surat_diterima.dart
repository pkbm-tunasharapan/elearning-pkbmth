import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;

import '../api.dart';
import '../berkas.dart';
import '../kop_berwarna_pdf.dart';
import '../session.dart';
import '../widgets.dart';
import 'surat_diterima_pdf.dart';

String? get _t => Sesi.instance.token;

bool _bolehAturGambar() => const {'Admin', 'Superadmin', 'Kepala Sekolah'}.contains(Sesi.instance.peran);

Future<Uint8List?> _logoKop(Map<String, dynamic> kop) async {
  try {
    if (teks(kop['logo']).isNotEmpty) return base64Decode(teks(kop['logo']));
    return (await rootBundle.load(kAsetLogoKopWarna)).buffer.asUint8List();   // v1.159.1: logo berwarna
  } catch (_) {
    return null;
  }
}

Uint8List? _b64(Object? v) {
  final s = teks(v);
  if (s.isEmpty) return null;
  try {
    return base64Decode(s);
  } catch (_) {
    return null;
  }
}

/// Cetak surat dari server (nomor diterbitkan / dipakai ulang) lalu buka PDF.
/// v1.159.0: [aktif] = Surat Keterangan Sekolah (siswa aktif di rombel), selain itu Surat Keterangan Diterima.
Future<void> cetakSuratDiterima(BuildContext context, Map<String, dynamic> q, {bool aktif = false}) =>
    unduhSuratDiterima(context, () => Api.instance(aktif ? 'waStafSuratAktif' : 'waStafSuratDiterima', [_t, q], const Duration(minutes: 2)));

/// v1.99.1: [ambil] memanggil server (staf / siswa / halaman status pendaftaran) dan mengembalikan isi surat.
Future<void> unduhSuratDiterima(BuildContext context, Future<dynamic> Function() ambil) async {
  final r = await jalankan(context, () async {
    final d = peta(await ambil());
    final pdf = pdfSuratDiterima(d, logo: await _logoKop(peta(d['kop'])), cap: _b64(d['cap']), ttd: _b64(d['ttd']));
    return (pdf: pdf, d: d);
  }, teksProses: 'Menyusun surat...');
  if (!r.ok || r.data == null || !context.mounted) return;
  final nama = teks(peta(r.data!.d['siswa'])['nama']).replaceAll(RegExp(r'[^A-Za-z0-9]+'), '_');
  await bukaPdfBytes(context, r.data!.pdf, '${teks(r.data!.d['jenis']) == 'Aktif' ? 'Suket_Sekolah' : 'Suket_Diterima'}_$nama.pdf');
}

/// v1.99.0: Surat Keterangan Diterima. Pilih siswa -> rombel (bawaan = rombel saat ini, bisa diganti) -> cetak.
/// v1.159.0: [aktif] = Surat Keterangan Sekolah: siswa aktif -> rombel saat ini -> cetak (nomor, kop, cap & TTD KS sama).
class SuratDiterimaScreen extends StatefulWidget {
  const SuratDiterimaScreen({super.key, this.aktif = false});

  final bool aktif;

  @override
  State<SuratDiterimaScreen> createState() => _SuratDiterimaScreenState();
}

class _SuratDiterimaScreenState extends State<SuratDiterimaScreen> {
  var _v = 0;
  final _cari = TextEditingController();
  final _nomor = TextEditingController();
  final _tempat = TextEditingController();
  final _ta = TextEditingController();
  Map<String, dynamic>? _siswa;
  String? _idRombel;
  DateTime _tgl = DateTime.now();
  var _awal = false;

  @override
  void dispose() {
    _cari.dispose();
    _nomor.dispose();
    _tempat.dispose();
    _ta.dispose();
    super.dispose();
  }

  bool get _aktif => widget.aktif;

  Future<Map<String, dynamic>> _muat() async =>
      peta(await Api.instance(_aktif ? 'waStafSuratAktifDaftar' : 'waStafSuratDiterimaDaftar', [_t], const Duration(minutes: 2)));

  String _iso(DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  Future<void> _cetak() async {
    final s = _siswa;
    if (s == null) return;
    if ((_idRombel ?? '').isEmpty) {
      kabar(context, _aktif ? 'Pilih rombel siswa.' : 'Pilih rombel tujuan.', galat: true);
      return;
    }
    await cetakSuratDiterima(context, {
      'idWb': teks(s['id']), 'idRombel': _idRombel, 'tanggal': _iso(_tgl), 'tahunAjaran': _ta.text.trim(), 'tempat': _tempat.text.trim(), 'nomor': _nomor.text.trim(),
    }, aktif: _aktif);
    if (mounted) setState(() => _v++);
  }

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: Text(_aktif ? 'Surat Keterangan Sekolah' : 'Surat Keterangan Diterima'),
          actions: [
            if (_bolehAturGambar())
              IconButton(
                tooltip: 'Cap & tanda tangan',
                icon: const Icon(Icons.approval_rounded),
                onPressed: () async {
                  await Navigator.of(context).push(MaterialPageRoute(builder: (_) => const AturSuratScreen()));
                  if (mounted) setState(() => _v++);
                },
              ),
          ],
          bottom: const TabBar(tabs: [Tab(text: 'Buat surat'), Tab(text: 'Riwayat')]),
        ),
        body: Muatan<Map<String, dynamic>>(
          key: ValueKey(_v),
          muat: _muat,
          bangun: (context, d, segarkan) {
            if (!_awal) {
              _awal = true;
              _tempat.text = teks(d['tempat']);
              _ta.text = teks(d['tahunAjaran']);
            }
            return TabBarView(children: [_buat(context, d), _riwayat(context, d)]);
          },
        ),
      ),
    );
  }

  Widget _buat(BuildContext context, Map<String, dynamic> d) {
    final cs = Theme.of(context).colorScheme;
    final siswa = daftar(d['siswa']).map(peta).toList();
    final rombel = daftar(d['rombel']).map(peta).toList();
    final s = _siswa;
    if (s == null) {
      final q = _cari.text.trim().toLowerCase();
      final hasil = q.isEmpty
          ? siswa.take(40).toList()
          : siswa.where((x) => teks(x['nama']).toLowerCase().contains(q) || teks(x['nisn']).contains(q)).take(60).toList();
      return ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 32), children: [
        TextField(
          controller: _cari,
          onChanged: (_) => setState(() {}),
          decoration: const InputDecoration(labelText: 'Cari siswa (nama / NISN)', prefixIcon: Icon(Icons.search_rounded), isDense: true),
        ),
        const SizedBox(height: 8),
        if (hasil.isEmpty) const Kosong(pesan: 'Siswa tidak ditemukan.'),
        for (final x in hasil)
          Card(
            margin: const EdgeInsets.symmetric(vertical: 3),
            child: ListTile(
              dense: true,
              title: Text(teks(x['nama'])),
              subtitle: Text([teks(x['namaRombel'], 'Belum ada rombel'), if (teks(x['nisn']).isNotEmpty) 'NISN ${teks(x['nisn'])}'].join(' · ')),
              trailing: x['calon'] == true ? const Lencana('Calon') : null,
              onTap: () => setState(() {
                _siswa = x;
                final id = teks(x['idRombel']);
                _idRombel = rombel.any((r) => teks(r['id']) == id) ? id : null;
                _nomor.clear();
              }),
            ),
          ),
      ]);
    }
    return ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 32), children: [
      if (d['adaCap'] != true || d['adaTtd'] != true)
        Card(
          color: cs.tertiaryContainer,
          child: ListTile(
            leading: const Icon(Icons.info_outline_rounded),
            title: Text('${d['adaCap'] != true ? 'Cap' : ''}${d['adaCap'] != true && d['adaTtd'] != true ? ' & ' : ''}${d['adaTtd'] != true ? 'tanda tangan' : ''} belum diatur'),
            subtitle: Text(_bolehAturGambar() ? 'Ketuk untuk mengunggah; surat tetap bisa dicetak tanpa gambar.' : 'Minta Admin / Kepala Sekolah mengaturnya.'),
            onTap: _bolehAturGambar()
                ? () async {
                    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => const AturSuratScreen()));
                    if (mounted) setState(() => _v++);
                  }
                : null,
          ),
        ),
      Card(
        child: ListTile(
          title: Text(teks(s['nama']), style: const TextStyle(fontWeight: FontWeight.w700)),
          subtitle: Text('Rombel saat ini: ${teks(s['namaRombel'], '-')}${teks(s['nisn']).isNotEmpty ? ' · NISN ${teks(s['nisn'])}' : ''}'),
          trailing: TextButton(onPressed: () => setState(() => _siswa = null), child: const Text('Ganti')),
        ),
      ),
      const SizedBox(height: 10),
      DropdownButtonFormField<String>(
        key: ValueKey('rb-${teks(s['id'])}'),
        initialValue: _idRombel,
        isExpanded: true,
        decoration: InputDecoration(labelText: _aktif ? 'Duduk di rombel' : 'Diterima di rombel', isDense: true),
        items: [for (final r in rombel) DropdownMenuItem(value: teks(r['id']), child: Text('${teks(r['nama'])}  ·  ${teks(r['program'])}'))],
        onChanged: (v) => setState(() => _idRombel = v),
      ),
      const SizedBox(height: 10),
      Row(children: [
        Expanded(child: TextField(controller: _ta, decoration: const InputDecoration(labelText: 'Tahun ajaran', isDense: true))),
        const SizedBox(width: 10),
        Expanded(
          child: InkWell(
            onTap: () async {
              final p = await showDatePicker(context: context, initialDate: _tgl, firstDate: DateTime(2020), lastDate: DateTime(2100));
              if (p != null) setState(() => _tgl = p);
            },
            child: InputDecorator(decoration: const InputDecoration(labelText: 'Tanggal surat', isDense: true), child: Text(tglPanjang(_iso(_tgl)))),
          ),
        ),
      ]),
      const SizedBox(height: 10),
      TextField(controller: _tempat, decoration: const InputDecoration(labelText: 'Ditetapkan di', isDense: true)),
      const SizedBox(height: 10),
      TextField(
        controller: _nomor,
        decoration: InputDecoration(
          labelText: 'Nomor surat (kosongkan = otomatis)',
          helperText: 'Berikutnya: ${teks(d['nomorBerikut'])}. Cetak ulang siswa & rombel yang sama memakai nomor lama.',
          helperMaxLines: 2,
          isDense: true,
        ),
      ),
      const SizedBox(height: 16),
      FilledButton.icon(
          onPressed: _cetak, icon: const Icon(Icons.picture_as_pdf_rounded), label: Text(_aktif ? 'Cetak surat keterangan sekolah' : 'Cetak surat')),
    ]);
  }

  Widget _riwayat(BuildContext context, Map<String, dynamic> d) {
    final r = daftar(d['riwayat']).map(peta).toList();
    if (r.isEmpty) return const Kosong(pesan: 'Belum ada surat yang dicetak.');
    return ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 32), children: [
      for (final x in r)
        Card(
          margin: const EdgeInsets.symmetric(vertical: 3),
          child: ListTile(
            dense: true,
            title: Text('${teks(x['nama'])} · ${teks(x['rombel'])}'),
            subtitle: Text('${teks(x['nomor'])}\n${tglPanjang(teks(x['tanggal']))} · ${teks(x['tahunAjaran'])} · oleh ${teks(x['oleh'], '-')}'),
            isThreeLine: true,
            trailing: IconButton(
              tooltip: 'Cetak ulang',
              icon: const Icon(Icons.print_rounded),
              onPressed: () => cetakSuratDiterima(
                  context,
                  {
                    'idWb': teks(x['idWb']), 'idRombel': teks(x['idRombel']), 'tanggal': teks(x['tanggal']), 'tahunAjaran': teks(x['tahunAjaran']),
                    'tempat': _tempat.text.trim(), 'nomor': teks(x['nomor']),
                  },
                  aktif: _aktif),
            ),
          ),
        ),
    ]);
  }
}

// ───────────────────────── pengaturan cap & tanda tangan ─────────────────────────

/// Gambar pilihan -> latar transparan (PNG), maks. 1000 px.
Future<Uint8List?> _olahGambar(Uint8List src) async {
  final kodek = await ui.instantiateImageCodec(src);
  final img0 = (await kodek.getNextFrame()).image;
  final skala = math.min(1.0, 1000 / math.max(img0.width, img0.height));
  final w = math.max(1, (img0.width * skala).round()), h = math.max(1, (img0.height * skala).round());
  final rec = ui.PictureRecorder();
  Canvas(rec).drawImageRect(img0, Rect.fromLTWH(0, 0, img0.width.toDouble(), img0.height.toDouble()), Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()),
      Paint()..filterQuality = FilterQuality.high);
  final img = await rec.endRecording().toImage(w, h);
  final bd = await img.toByteData(format: ui.ImageByteFormat.rawStraightRgba);
  if (bd == null) return null;
  final r = latarTransparan(bd.buffer.asUint8List(), w, h);
  final c = Completer<ui.Image>();
  ui.decodeImageFromPixels(r.rgba, r.w, r.h, ui.PixelFormat.rgba8888, c.complete);
  final hasil = await (await c.future).toByteData(format: ui.ImageByteFormat.png);
  return hasil?.buffer.asUint8List();
}

class AturSuratScreen extends StatefulWidget {
  const AturSuratScreen({super.key});

  @override
  State<AturSuratScreen> createState() => _AturSuratScreenState();
}

class _AturSuratScreenState extends State<AturSuratScreen> {
  var _v = 0;

  Future<Map<String, dynamic>> _muat() async => peta(await Api.instance('waAdminSuratGambar', [_t], const Duration(minutes: 2)));

  Future<void> _ganti(String jenis) async {
    final f = await FilePicker.platform.pickFiles(type: FileType.custom, allowedExtensions: const ['png', 'jpg', 'jpeg'], withData: true);
    final b = f?.files.firstOrNull?.bytes;
    if (b == null || !mounted) return;
    final olah = await jalankan(context, () async => await _olahGambar(b), teksProses: 'Menghapus latar...');
    if (!olah.ok || olah.data == null || !mounted) return;
    final png = olah.data!;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(jenis == 'cap' ? 'Simpan cap?' : 'Simpan tanda tangan?'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          const Text('Latar sudah dibuat transparan. Pastikan hasilnya bersih.'),
          const SizedBox(height: 10),
          _Pratinjau(png: png, tinggi: 180),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Batal')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Simpan')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final h = await jalankan(context, () => Api.instance('waAdminSuratGambarSimpan', [_t, {'jenis': jenis, 'png': base64Encode(png)}], const Duration(minutes: 2)),
        teksProses: 'Menyimpan...');
    if (!h.ok || !mounted) return;
    kabar(context, jenis == 'cap' ? 'Cap disimpan.' : 'Tanda tangan disimpan.');
    setState(() => _v++);
  }

  Future<void> _hapus(String jenis) async {
    if (!await konfirmasi(context, 'Hapus ${jenis == 'cap' ? 'cap' : 'tanda tangan'}?', 'Surat berikutnya dicetak tanpa gambar ini.', ya: 'Hapus')) return;
    if (!mounted) return;
    final h = await jalankan(context, () => Api.instance('waAdminSuratGambarSimpan', [_t, {'jenis': jenis, 'png': ''}]));
    if (!h.ok || !mounted) return;
    setState(() => _v++);
  }

  Future<void> _contoh(Map<String, dynamic> d) async {
    final r = await jalankan(context, () async {
      final kop = <String, dynamic>{'nama': 'PKBM Tunas Harapan'};
      return pdfSuratDiterima({
        'nomor': '001/SKet/PKBM-TH/I/2026', 'tanggal': '2026-01-05', 'tempat': teks(d['tempat'], 'Kabupaten Cirebon'), 'tahunAjaran': '2025/2026',
        'kepala': 'Nama Kepala, S.Pd.', 'kop': kop,
        'siswa': {'nama': 'Contoh Nama Siswa', 'nisn': '0000000000', 'tempatLahir': 'Cirebon', 'tglLahir': '2015-01-01', 'jk': 'L', 'ortu': 'Nama Orang Tua', 'alamat': 'Alamat siswa'},
        'rombel': {'nama': 'Kelas A1', 'program': 'Paket A'},
      }, logo: await _logoKop(kop), cap: _b64(d['cap']), ttd: _b64(d['ttd']));
    }, teksProses: 'Menyusun contoh...');
    if (!r.ok || r.data == null || !mounted) return;
    await bukaPdfBytes(context, r.data!, 'Contoh_Surat_Diterima.pdf');
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Cap & Tanda Tangan Surat')),
      body: Muatan<Map<String, dynamic>>(
        key: ValueKey(_v),
        muat: _muat,
        bangun: (context, d, segarkan) => ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 32), children: [
          const Text('Unggah foto/scan cap dan contoh tanda tangan (PNG/JPG, latar polos putih). Latar otomatis dibuat transparan '
              'dan gambar dipangkas, lalu ditempatkan menumpang di blok tanda tangan surat seperti dicap dan ditandatangani langsung.\n\n'
              'Cap & tanda tangan ini juga otomatis ditempel di SEMUA berkas PDF yang ditandatangani Kepala Sekolah (rapor, transkrip, SKL, '
              'berita acara, laporan keuangan, jadwal ujian, laporan kelayakan, dsb.) bila nama yang tercetak sama dengan Kepala Sekolah aktif.'),
          const SizedBox(height: 12),
          for (final j in const [('cap', 'Cap lembaga'), ('ttd', 'Tanda tangan Kepala')])
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(j.$2, style: const TextStyle(fontWeight: FontWeight.w800)),
                  const SizedBox(height: 8),
                  if (_b64(d[j.$1]) != null) _Pratinjau(png: _b64(d[j.$1])!, tinggi: 150) else const Text('Belum diatur.'),
                  const SizedBox(height: 8),
                  Wrap(spacing: 8, children: [
                    FilledButton.tonalIcon(onPressed: () => _ganti(j.$1), icon: const Icon(Icons.upload_rounded), label: Text(_b64(d[j.$1]) == null ? 'Unggah' : 'Ganti')),
                    if (_b64(d[j.$1]) != null) TextButton(onPressed: () => _hapus(j.$1), child: const Text('Hapus')),
                  ]),
                ]),
              ),
            ),
          const SizedBox(height: 8),
          OutlinedButton.icon(onPressed: () => _contoh(d), icon: const Icon(Icons.preview_rounded), label: const Text('Lihat contoh surat')),
        ]),
      ),
    );
  }
}

/// Gambar di atas pola kotak-kotak agar transparansi terlihat.
class _Pratinjau extends StatelessWidget {
  const _Pratinjau({required this.png, required this.tinggi});
  final Uint8List png;
  final double tinggi;

  @override
  Widget build(BuildContext context) => Container(
        height: tinggi,
        width: double.infinity,
        decoration: BoxDecoration(border: Border.all(color: Colors.black12), borderRadius: BorderRadius.circular(8)),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: CustomPaint(painter: _Kotak(), child: Padding(padding: const EdgeInsets.all(8), child: Image.memory(png, fit: BoxFit.contain))),
        ),
      );
}

class _Kotak extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = Colors.white);
    final p = Paint()..color = const Color(0xFFE6E6E6);
    const s = 10.0;
    for (var y = 0.0; y < size.height; y += s) {
      for (var x = ((y / s).floor().isEven ? 0.0 : s); x < size.width; x += 2 * s) {
        canvas.drawRect(Rect.fromLTWH(x, y, s, s), p);
      }
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
