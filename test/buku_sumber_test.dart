import 'dart:io';
import 'dart:typed_data';

import 'package:elearning_staf/buku_sumber.dart';
import 'package:elearning_staf/buku_templat.dart';
import 'package:elearning_staf/screens/rpp.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _app(Widget w) => MaterialApp(home: Scaffold(body: w));

void main() {
  test('tautan buku dirapikan dan diperiksa', () {
    expect(rapikanUrlBuku(' buku.kemendikdasmen.go.id/katalog/x '), 'https://buku.kemendikdasmen.go.id/katalog/x');
    expect(rapikanUrlBuku('http://contoh.id/a'), 'https://contoh.id/a');
    expect(periksaUrlBuku('https://drive.google.com/file/d/abc/view?usp=sharing'), '');
    for (final x in ['', 'buku saya', 'javascript:alert(1)', 'https://', 'ftp://a.id/b', 'https://a.id/"x']) {
      expect(periksaUrlBuku(x), isNotEmpty, reason: x);
    }
  });

  test('halaman yang berubah menjadi tanggal dikembalikan', () {
    expect(perbaikiHalaman('Rujukan: IPA Kelas VII, halaman 2026-06-11 00:00.'), 'Rujukan: IPA Kelas VII, halaman 6-11.');
    expect(perbaikiHalaman('Pada 2026-06-11 00:00 dimulai'), 'Pada 2026-06-11 00:00 dimulai');
    expect(halamanRujukan('Pengantar.\n\nRujukan: PAI, 2022, halaman 91-93.\n\nTUJUAN'), '91-93');
    expect(halamanRujukan('Rujukan: IPA, halaman 2026-06-11 00:00.'), '6-11');
    expect(halamanRujukan('Tanpa rujukan, halaman 5'), '');
  });

  test('RPP mencantumkan tautan buku hanya bila ada', () {
    final x = {'smt': 1, 'minggu': 1, 'n': 1, 'rpp': <String, dynamic>{}};
    expect(rppHtmlSatu({'namaMapel': 'IPA'}, x), isNot(contains('Tautan Buku Sumber')));
    expect(rppHtmlSatu({'namaMapel': 'IPA', 'buku': [{'judul': 'IPA VII', 'url': 'https://contoh.id/a'}]}, x), contains('IPA VII: https://contoh.id/a'));
  });

  final mapelUji = <Map<String, dynamic>>[
    {'idMapel': 'M1', 'namaMapel': 'Seni & Budaya', 'namaRombel': 'Kelas B7', 'rujukan': 'Seni <VII>', 'buku': []},
    {'idMapel': 'M2', 'namaMapel': 'Matematika', 'namaRombel': 'A2', 'rujukan': '', 'buku': [{'id': 1, 'judul': 'MTK II', 'url': 'https://contoh.id/a?x=1&y=2', 'ket': '', 'tutorSaja': true}]},
  ];

  test('templat: hasil unduhan dapat diunggah kembali tanpa perubahan', () {
    final h = bacaTemplatBuku(Uint8List.fromList(buatTemplatBuku(mapelUji)), mapelUji);
    expect([h.kirim.length, h.sama, h.tanpaTautan, h.salah.length], [0, 1, 1, 0]);
    // Belum ada bukunya di aplikasi: baris yang sama menjadi buku baru, lengkap dengan tanda khusus tutor.
    final baru = bacaTemplatBuku(Uint8List.fromList(buatTemplatBuku(mapelUji)), [for (final m in mapelUji) {...m, 'buku': []}]);
    expect(baru.kirim.single, {'idMapel': 'M2', 'nama': 'A2 Matematika', 'judul': 'MTK II', 'url': 'https://contoh.id/a?x=1&y=2', 'ket': '', 'tutorSaja': true});
    expect(bacaTemplatBuku(Uint8List.fromList(buatTemplatBuku(mapelUji)), [mapelUji.first]).salah.single, contains('mapel tidak ditemukan'));
    expect(() => bacaTemplatBuku(Uint8List.fromList([1, 2, 3]), mapelUji), throwsFormatException);
  });

  test('templat dari Excel (sharedStrings, sel kosong, tautan aktif) terbaca', () {
    final h = bacaTemplatBuku(File('test/data/templat_buku.xlsx').readAsBytesSync(), mapelUji);
    expect(h.kirim.map((x) => [x['idMapel'], x['judul'], x['url'], x['tutorSaja']]), [
      ['M1', 'Seni Budaya "VII" & lainnya', 'https://contoh.id/s?a=1&b=2', false],
      ['M2', 'MTK II', 'https://contoh.id/baru', true],
    ]);
    expect([h.baru, h.berubah, h.tanpaTautan], [1, 1, 1]);
    expect(h.salah.single, contains('Tautan tidak sah'));
  });

  testWidgets('kartu siswa: tampil dengan halaman, hilang bila belum ada buku', (t) async {
    await t.pumpWidget(_app(KartuBukuSiswa(idMapel: 'M1', halaman: '6-11', muat: () async => [{'judul': 'IPA VII', 'url': 'https://contoh.id/a', 'ket': 'Edisi revisi'}])));
    await t.pumpAndSettle();
    expect(find.text('IPA VII'), findsOneWidget);
    expect(find.text('Materi ini membahas halaman 6-11.'), findsOneWidget);
    await t.pumpWidget(_app(KartuBukuSiswa(key: UniqueKey(), idMapel: 'M2', muat: () async => [])));
    await t.pumpAndSettle();
    expect(find.text('Buku sumber'), findsNothing);
  });

  testWidgets('layar staf: jumlah, urutan rombel, saring, hak ubah, judul ditawarkan', (t) async {
    t.view.physicalSize = const Size(1000, 2400);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    Map<String, dynamic> m(String id, String nama, String rombel, bool ubah, List<dynamic> buku) =>
        {'idMapel': id, 'namaMapel': nama, 'namaRombel': rombel, 'ubah': ubah, 'rujukan': 'Buku $nama', 'buku': buku};
    await t.pumpWidget(_app(BukuSumberScreen(muat: () async => [
          m('1', 'Ekonomi', 'Kelas C10', true, []),
          m('2', 'IPA', 'Kelas B7', false, [{'id': 1, 'judul': 'IPA VII', 'url': 'https://contoh.id/a', 'ket': '', 'tutorSaja': false}]),
          m('3', 'Matematika', 'A2', false, [{'id': 2, 'judul': 'Panduan', 'url': 'https://contoh.id/b', 'ket': '', 'tutorSaja': true}]),
        ])));
    await t.pumpAndSettle();
    expect(find.text('1 dari 3 mapel sudah punya buku untuk siswa'), findsOneWidget);
    expect(t.getTopLeft(find.text('A2')).dy < t.getTopLeft(find.text('Kelas B7')).dy, isTrue);
    expect(t.getTopLeft(find.text('Kelas B7')).dy < t.getTopLeft(find.text('Kelas C10')).dy, isTrue);
    expect(find.text('Tambah tautan buku'), findsOneWidget);
    expect(find.byIcon(Icons.edit_rounded), findsNothing);
    await t.tap(find.text('Belum ada'));
    await t.pumpAndSettle();
    expect(find.text('IPA VII'), findsNothing);
    await t.tap(find.text('Tambah tautan buku'));
    await t.pumpAndSettle();
    expect(find.widgetWithText(TextField, 'Buku Ekonomi'), findsOneWidget);
    await t.tap(find.text('Simpan'));
    await t.pumpAndSettle();
    expect(find.text('Tempel tautan bukunya.'), findsOneWidget);
  });
}
