import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;

import '../api.dart';
import '../berkas.dart';
import '../penanda.dart' show keuBaca;
import '../session.dart';
import '../widgets.dart';
import '../zip_sederhana.dart';
import 'cover_rapor.dart';
import 'opsi_rapor.dart';

String? get _t => Sesi.instance.token;

/// v1.181.0 (Admin & Kepala Sekolah): cover & biodata satu unit, semua rombel, dalam satu ZIP:
/// folder rombel > folder siswa > Cover_*.pdf dan Biodata_*.pdf.
void bukaZipCoverUnit(BuildContext context) =>
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => const ZipCoverUnitScreen()));

/// Nama folder/berkas yang aman di Windows, Android, dan macOS (tanpa titik/spasi di ujung).
String namaBerkasAman(String s) {
  final x = s.replaceAll(RegExp(r'[\\/:*?"<>|\x00-\x1f]+'), '_').replaceAll(RegExp(r'\s+'), ' ').trim().replaceAll(RegExp(r'[. ]+$'), '');
  return x.isEmpty ? '_' : x;
}

/// Folder tiap siswa di dalam ZIP (kunci idWb). Nomor urut dihitung per rombel sehingga nama kembar tidak bertabrakan.
Map<String, String> folderCoverUnit(List<Map<String, dynamic>> siswa) {
  final no = <String, int>{}, out = <String, String>{};
  for (final s in siswa) {
    final rombel = namaBerkasAman(teks(s['namaRombel'], 'Tanpa rombel'));
    final n = no[rombel] = (no[rombel] ?? 0) + 1;
    final nisn = teks(s['nisn']);
    out[teks(s['idWb'])] = '$rombel/${n.toString().padLeft(2, '0')}_${namaBerkasAman('${teks(s['nama'])}${nisn.isEmpty ? '' : '_$nisn'}')}';
  }
  return out;
}

class ZipCoverUnitScreen extends StatelessWidget {
  const ZipCoverUnitScreen({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Cover & biodata per unit')),
        body: Muatan<Map<String, dynamic>>(
          muat: () async => peta(await Api.instance('waStafRaporUnitDaftar', [_t], const Duration(minutes: 2))),
          bangun: (_, d, __) => PilihCoverUnit(
            d: d,
            unduh: (siswa, unit, cap, tanggal) => _unduh(context, siswa, unit, cap, tanggal),
          ),
        ),
      );
}

/// Pilih unit (bawaan Losari), lalu centang per rombel atau per siswa.
class PilihCoverUnit extends StatefulWidget {
  const PilihCoverUnit({super.key, required this.d, required this.unduh});
  final Map<String, dynamic> d;
  final void Function(List<Map<String, dynamic>> siswa, String unit, bool cap, String tanggal) unduh;

  @override
  State<PilihCoverUnit> createState() => _PilihCoverUnitState();
}

class _PilihCoverUnitState extends State<PilihCoverUnit> {
  late final List<Map<String, dynamic>> _siswa = daftar(widget.d['siswa']).map(peta).toList();
  late final List<Map<String, dynamic>> _unitPil = daftar(widget.d['unit']).map(peta).toList();
  String _unit = '';
  bool _cap = true;
  DateTime? _tgl;
  final Set<String> _pilih = {};

  List<Map<String, dynamic>> get _tampil => _siswa.where((s) => teks(s['unit']) == _unit).toList();

  @override
  void initState() {
    super.initState();
    if (_unitPil.isNotEmpty) {
      _unit = teks(_unitPil.firstWhere((u) => teks(u['nama']).toLowerCase().contains('losari'), orElse: () => _unitPil.first)['id']);
    }
    _atur(_tampil, true);
  }

  void _atur(List<Map<String, dynamic>> s, bool ya) {
    final id = s.map((x) => teks(x['idWb']));
    ya ? _pilih.addAll(id) : _pilih.removeAll(id);
  }

  int _n(List<Map<String, dynamic>> s) => s.where((x) => _pilih.contains(teks(x['idWb']))).length;

  Widget _centangGrup(String judul, List<Map<String, dynamic>> s) {
    final n = _n(s);
    return CheckboxListTile(
      tristate: true,
      value: n == 0 ? false : (n == s.length ? true : null),
      onChanged: (_) => setState(() => _atur(s, n != s.length)),
      title: Text('$judul ($n dari ${s.length} siswa)', style: const TextStyle(fontWeight: FontWeight.w700)),
      controlAffinity: ListTileControlAffinity.leading,
    );
  }

  @override
  Widget build(BuildContext context) {
    final tampil = _tampil;
    final n = _n(tampil);
    final rombel = <String, List<Map<String, dynamic>>>{};
    for (final s in tampil) {
      rombel.putIfAbsent(teks(s['namaRombel'], 'Tanpa rombel'), () => []).add(s);
    }
    final namaUnit = teks(_unitPil.firstWhere((u) => teks(u['id']) == _unit, orElse: () => const {})['nama']);
    return Column(children: [
      Expanded(
        child: ListView(padding: const EdgeInsets.all(12), children: [
          const Text('Centang siswa yang cover dan biodatanya diunduh. Isi ZIP: folder rombel, lalu folder siswa berisi PDF cover dan PDF biodata.',
              style: TextStyle(fontSize: 12.5)),
          const SizedBox(height: 8),
          Wrap(spacing: 6, runSpacing: 4, children: [
            for (final u in _unitPil)
              ChoiceChip(
                label: Text(teks(u['nama'])),
                selected: _unit == teks(u['id']),
                onSelected: (_) => setState(() {
                  _unit = teks(u['id']);
                  _pilih.clear();
                  _atur(_tampil, true);
                }),
              ),
          ]),
          if (tampil.isEmpty)
            const Kosong(pesan: 'Belum ada siswa aktif di unit ini.')
          else
            _centangGrup('Pilih semua', tampil),
          for (final r in rombel.entries) ...[
            const Divider(height: 1),
            _centangGrup('Rombel ${r.key}', r.value),
            for (final s in r.value)
              Padding(
                padding: const EdgeInsets.only(left: 24),
                child: CheckboxListTile(
                  value: _pilih.contains(teks(s['idWb'])),
                  onChanged: (v) => setState(() => _atur([s], v == true)),
                  title: Text(teks(s['nama'])),
                  subtitle: teks(s['nisn']).isEmpty ? null : Text('NISN ${teks(s['nisn'])}', style: const TextStyle(fontSize: 12)),
                  controlAffinity: ListTileControlAffinity.leading,
                  dense: true,
                ),
              ),
          ],
        ]),
      ),
      const Divider(height: 1),
      CheckboxListTile(
        value: _cap,
        onChanged: (v) => setState(() => _cap = v ?? true),
        title: const Text('Cetak cap & tanda tangan Kepala di biodata'),
        subtitle: const Text('Hapus centang bila akan ditandatangani basah.'),
        controlAffinity: ListTileControlAffinity.leading,
        dense: true,
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
        child: Align(
          alignment: Alignment.centerLeft,
          child: PilihTanggalCetak(label: 'Tanggal biodata', tgl: _tgl, ubah: (d) => setState(() => _tgl = d)),
        ),
      ),
      SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
          child: SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: n == 0 ? null : () => widget.unduh(tampil.where((s) => _pilih.contains(teks(s['idWb']))).toList(), namaUnit, _cap, _tgl == null ? '' : tglPanjang(_tgl!)),
              icon: const Icon(Icons.folder_zip_outlined),
              label: Text('Unduh ZIP ($n siswa)'),
            ),
          ),
        ),
      ),
    ]);
  }
}

/// Biodata satu rombel: salinan Supabase bila memuat semua siswa yang diminta, selain itu Apps Script.
Future<Map<String, dynamic>> _biodata(String idRombel, Set<String> perlu) async {
  final sb = await keuBaca(_t, 'bio_staf_rombel', {'p_rombel': idRombel});
  if (sb != null && daftar(sb['siswa']).map((s) => teks(peta(s)['idWb'])).toSet().containsAll(perlu)) return sb;
  return peta(await Api.instance('waStafBiodataRombel', [_t, idRombel], const Duration(minutes: 2)));
}

Future<void> _unduh(BuildContext context, List<Map<String, dynamic>> siswa, String unit, bool cap, String tanggal) async {
  final perRombel = <String, Set<String>>{};
  for (final s in siswa) {
    perRombel.putIfAbsent(teks(s['idRombel']), () => {}).add(teks(s['idWb']));
  }
  final siap = await jalankan(context, () async {
    final logo = base64Encode((await rootBundle.load('assets/logo_rapor.jpg')).buffer.asUint8List());
    final isi = await Future.wait(perRombel.entries.map((e) => _biodata(e.key, e.value)));
    return (logo: logo, bio: Map.fromIterables(perRombel.keys, isi));
  }, teksProses: 'Menyiapkan biodata ${perRombel.length} rombel...');
  if (!siap.ok || siap.data == null || !context.mounted) return;

  final folder = folderCoverUnit(siswa);
  final gagal = <String>{};
  var kurang = 0, tanpaCap = false;
  final tugas = <({String berkas, String nama, String html, bool wm})>[];
  for (final s in siswa) {
    final d = siap.data!.bio[teks(s['idRombel'])]!;
    final b = daftar(d['siswa']).map(peta).where((x) => teks(x['idWb']) == teks(s['idWb'])).toList();
    final nama = teks(s['nama']);
    if (b.isEmpty) {
      gagal.add(nama);
      continue;
    }
    if (b.first['adaBiodata'] != true) kurang++;
    final f = folder[teks(s['idWb'])]!, nm = namaBerkasAman(nama);
    tugas.add((berkas: '$f/Cover_$nm.pdf', nama: nama, html: coverBiodataHtml(d, b, siap.data!.logo, biodata: false), wm: false));
    tugas.add((berkas: '$f/Biodata_$nm.pdf', nama: nama, html: coverBiodataHtml(d, b, siap.data!.logo, capTtd: cap, cover: false, tanggal: tanggal), wm: true));
  }

  final maju = ValueNotifier<int>(0), batal = ValueNotifier<bool>(false);
  showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => PopScope(
      canPop: false,
      child: AlertDialog(
        title: const Text('Membuat cover & biodata'),
        content: ValueListenableBuilder<int>(
          valueListenable: maju,
          builder: (_, n, __) => Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            LinearProgressIndicator(value: tugas.isEmpty ? null : n / tugas.length),
            const SizedBox(height: 10),
            Text('$n dari ${tugas.length} berkas PDF'),
          ]),
        ),
        actions: [
          ValueListenableBuilder<bool>(
              valueListenable: batal,
              builder: (_, b, __) => TextButton(onPressed: b ? null : () => batal.value = true, child: Text(b ? 'Menghentikan...' : 'Batal'))),
        ],
      ),
    ),
  );
  // tiga PDF sekaligus; urutan di ZIP tetap mengikuti daftar
  final hasil = List<List<int>?>.filled(tugas.length, null);
  var berikut = 0;
  Future<void> pekerja() async {
    while (!batal.value && berikut < tugas.length) {
      final i = berikut++;
      final t = tugas[i];
      for (var coba = 1; coba <= 2 && hasil[i] == null && !batal.value; coba++) {
        try {
          final html = t.wm ? await sisipWatermark(t.html) : t.html;
          final r = peta(await Api.instance('waStafRaporPdf', [_t, html], const Duration(minutes: 3)));
          hasil[i] = base64Decode(teks(r['b64']));
          if (r['tanpaCap'] == true) tanpaCap = true;
        } catch (_) {
          if (coba == 2) gagal.add(t.nama);
        }
      }
      maju.value++;
    }
  }

  await Future.wait([pekerja(), pekerja(), pekerja()]);
  if (!context.mounted) return;
  Navigator.of(context, rootNavigator: true).pop();
  if (batal.value) {
    kabar(context, 'Pembuatan ZIP cover & biodata dibatalkan.');
    return;
  }
  final berkas = [
    for (var i = 0; i < tugas.length; i++)
      if (hasil[i] != null) (nama: tugas[i].berkas, isi: hasil[i]!),
  ];
  if (berkas.isEmpty) {
    kabar(context, 'Cover & biodata tidak dapat dibuat. Coba lagi.', galat: true);
    return;
  }
  await bukaZipBytes(context, buatZip(berkas), 'Cover_Biodata_${namaBerkasAman(unit).replaceAll(' ', '_')}_${tanggalBerkas()}.zip');
  if (!context.mounted) return;
  kabar(
      context,
      [
        if (gagal.isEmpty) 'ZIP berisi cover & biodata ${siswa.length} siswa.' else 'ZIP belum lengkap. Gagal dibuat: ${gagal.join(', ')}.',
        if (kurang > 0) '$kurang siswa belum punya biodata lengkap; kolom kosong dicetak bergaris titik.',
        if (tanpaCap) pesanTanpaCap,
      ].join(' '),
      galat: gagal.isNotEmpty);
}
