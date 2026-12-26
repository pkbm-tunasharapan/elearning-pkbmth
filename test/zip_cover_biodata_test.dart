import 'package:elearning_staf/nilai/cover_rapor.dart';
import 'package:elearning_staf/nilai/opsi_rapor.dart';
import 'package:elearning_staf/nilai/zip_cover_biodata.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> _s(String id, String nama, String rombel, String unit, {String nisn = ''}) =>
    {'idWb': id, 'nama': nama, 'nisn': nisn, 'idRombel': 'R$rombel', 'namaRombel': rombel, 'unit': unit};

void main() {
  test('folder: rombel > siswa, nomor per rombel, nama aman', () {
    final f = folderCoverUnit([_s('1', 'Ani', 'B9', 'U2', nisn: '001'), _s('2', 'Ani', 'B9', 'U2'), _s('3', 'M/Budi Jr.', 'C10', 'U2')]);
    expect(f, {'1': 'B9/01_Ani_001', '2': 'B9/02_Ani', '3': 'C10/01_M_Budi Jr'});
  });

  test('cover dan biodata dapat dibuat terpisah', () {
    final d = {'rombel': {'nama': 'C10', 'program': 'PKT-C'}, 'lembaga': {'kepala': 'Kepala Uji'}};
    final s = [{'nama': 'Ani', 'nisn': '001'}];
    final c = coverBiodataHtml(d, s, 'QQ==', biodata: false), b = coverBiodataHtml(d, s, 'QQ==', cover: false);
    expect([c.contains('LAPORAN<br>'), c.contains('KETERANGAN TENTANG DIRI')], [true, false]);
    expect([b.contains('LAPORAN<br>'), b.contains('KETERANGAN TENTANG DIRI')], [false, true]);
    final semua = coverBiodataHtml(d, s, 'QQ==');
    expect([semua.contains('LAPORAN<br>'), semua.contains('KETERANGAN TENTANG DIRI')], [true, true]);
  });

  test('tanggal biodata mengikuti pilihan; kosong = hari ini', () {
    final d = {'rombel': {'nama': 'C10', 'program': 'PKT-C'}, 'lembaga': {'kepala': 'Kepala Uji'}};
    final s = [{'nama': 'Ani', 'nisn': '001'}];
    final kini = tglPanjang(DateTime.now());
    final pilih = coverBiodataHtml(d, s, 'QQ==', tanggal: '20 Desember 2019');
    expect([pilih.contains('20 Desember 2019<br>Kepala'), pilih.contains('$kini<br>Kepala')], [true, false]);
    expect(coverBiodataHtml(d, s, 'QQ=='), contains('$kini<br>Kepala'));
  });

  testWidgets('dialog cover: tanggal dapat dipilih dan dikembalikan ke hari ini', (t) async {
    ({String prog, bool capTtd, String tanggal})? hasil;
    await t.pumpWidget(MaterialApp(
      home: Builder(builder: (c) => TextButton(onPressed: () async => hasil = await pilihJenjangCover(c, 'PKT-B'), child: const Text('buka'))),
    ));
    Future<void> pilihTanggal() async {
      await t.ensureVisible(find.textContaining('Tanggal biodata:'));
      await t.tap(find.textContaining('Tanggal biodata:'));
      await t.pumpAndSettle();
      await t.tap(find.text('OK'));
      await t.pumpAndSettle();
    }

    await t.tap(find.text('buka'));
    await t.pumpAndSettle();
    expect(find.text('Tanggal biodata: hari ini'), findsOneWidget);
    await pilihTanggal();
    await t.ensureVisible(find.text('Pakai tanggal hari ini'));
    await t.tap(find.text('Pakai tanggal hari ini'));
    await t.pumpAndSettle();
    expect(find.text('Tanggal biodata: hari ini'), findsOneWidget);
    await pilihTanggal();
    await t.tap(find.text('Cetak'));
    await t.pumpAndSettle();
    expect(hasil, (prog: 'PKT-B', capTtd: true, tanggal: tglPanjang(DateTime.now())));
  });

  testWidgets('bawaan unit Losari; centang per rombel dan per siswa', (t) async {
    t.view.physicalSize = const Size(1000, 2400);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    List<String>? id;
    String? unit;
    await t.pumpWidget(MaterialApp(
      home: Scaffold(
        body: PilihCoverUnit(
          d: {
            'unit': [{'id': 'U1', 'nama': 'Sampiran'}, {'id': 'U2', 'nama': 'Losari'}],
            'siswa': [_s('1', 'Ani', 'B9', 'U2'), _s('2', 'Budi', 'B9', 'U2'), _s('3', 'Citra', 'C10', 'U2'), _s('4', 'Dodi', 'C10', 'U1')],
          },
          unduh: (s, u, _, tgl) {
            expect(tgl, '');
            id = [for (final x in s) '${x['idWb']}'];
            unit = u;
          },
        ),
      ),
    ));
    expect(find.text('Dodi'), findsNothing);
    expect(find.text('Unduh ZIP (3 siswa)'), findsOneWidget);
    await t.tap(find.text('Budi'));
    await t.pump();
    expect(find.text('Rombel B9 (1 dari 2 siswa)'), findsOneWidget);
    await t.tap(find.text('Rombel C10 (1 dari 1 siswa)'));
    await t.pump();
    await t.tap(find.text('Unduh ZIP (1 siswa)'));
    expect([id, unit], [['1'], 'Losari']);
    await t.tap(find.text('Sampiran'));
    await t.pump();
    expect(find.text('Dodi'), findsOneWidget);
    expect(find.text('Unduh ZIP (1 siswa)'), findsOneWidget);
  });
}
