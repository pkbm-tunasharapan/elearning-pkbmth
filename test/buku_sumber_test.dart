import 'package:elearning_staf/buku_sumber.dart';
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
