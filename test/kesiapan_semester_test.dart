import 'package:elearning_staf/nilai/kesiapan_semester.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> _kelas(String r, String m) => {'idRombel': r, 'kodeMapel': m, 'namaRombel': r, 'namaMapel': m, 'namaTutor': 'Bu Tutor'};
Map<String, dynamic> _data({List<dynamic> nilai = const [], List<dynamic> gagal = const [], List<dynamic> wali = const [], Object? hari = 17, List<dynamic>? materi = const [], String semester = 'Ganjil'}) => {
      'periode': {'semester': semester, 'tahun': '2026/2027'},
      'peran': <String, dynamic>{},
      'dihitung': 1798181075000,
      'basi': false,
      'mulaiBerikut': hari == null ? null : '2027-01-11',
      'hariLagi': hari,
      'nilai': nilai,
      'gagal': gagal,
      'wali': wali,
      'materi': materi,
    };
final _satu = _data(nilai: [
  {'kelas': _kelas('B8', 'Seni'), 'siswa': 3, 'uts': <String>[], 'uas': ['Ani'], 'diskusi': ['Ani', 'Budi', 'Cici'], 'kkm': <String>[]},
]);
HalSemester _hal(List<HalSemester> l, String id) => l.firstWhere((h) => h.id == id);

void main() {
  test('nilai kosong dihitung per kelas dan membawa kelasnya', () {
    final l = susunHal(_satu);
    expect(_hal(l, 'uas').jumlah, 1);
    expect(_hal(l, 'uas').baris.single.kelas?['kodeMapel'], 'Seni');
    expect(_hal(l, 'uts').status, StatusHal.tuntas);
    expect(_hal(l, 'diskusi').status, StatusHal.periksa);
    expect(_hal(l, 'diskusi').baris.single.ket, startsWith('Semua siswa (3)'));
  });

  test('pemeriksaan yang gagal atau masih dimuat tidak dianggap tuntas', () {
    final l = susunHal(_data(), memuat: {'unit'});
    expect(_hal(l, 'bdn').status, StatusHal.gagal);
    expect(_hal(l, 'unit').status, StatusHal.memuat);
    final m = susunHal(_data(), belumDinilai: {'total': 4}, nilaiUnit: {'data': <dynamic>[]}, kotak: {
      'remedial': [1, 2],
      'hitung': {'menungguAdmin': 1}
    });
    expect(_hal(m, 'bdn').jumlah, 4);
    expect(_hal(m, 'unit').status, StatusHal.tuntas);
    expect(_hal(m, 'ujian').jumlah, 3);
  });

  test('input gagal: kosong wajib, koreksi yang hilang perlu diperiksa', () {
    HalSemester g(Object? kini) => _hal(
        susunHal(_data(gagal: [
          {'kelas': _kelas('C10', 'BIND'), 'jenis': 'UAS', 'tanggal': '2026-12-22', 'siswa': [{'nama': 'Ani', 'nilai': '79', 'kini': kini}]}
        ])),
        'gagal');
    expect(g(null).status, StatusHal.belum);
    expect(g('75').status, StatusHal.periksa);
    expect(g('75').baris.single.ket, 'Ani: diisi 79, tercatat 75\nDiisi 22 Desember 2026');
  });

  test('persiapan semester berikutnya hanya pada semester ganjil', () {
    final l = susunHal(
        _data(hari: null, materi: [
          {'idMapel': 'M1', 'namaMapel': 'Seni', 'idRombel': 'ROM-KELASA4'},
          {'idMapel': 'M2', 'namaMapel': 'IPA', 'idRombel': 'ROM-A2'}
        ]),
        namaRombel: {'ROM-A2': 'Kelas A2'});
    expect(_hal(l, 'kalender').status, StatusHal.belum);
    expect(_hal(l, 'materi').baris.map((b) => b.judul), ['A4 · Seni', 'Kelas A2 · IPA']);
    expect(susunHal(_data(semester: 'Genap', hari: null, materi: null)).any((h) => h.berikut), isFalse);
  });

  test('nama panjang diringkas', () {
    expect(namaRingkas(['A', 'B', 'C', 'D', 'E', 'F'], 40), 'A, B, C, D dan 2 lainnya');
    expect(namaRingkas(['A'], 1), 'A');
  });

  test('pengingat beranda: hanya 30 hari menjelang dan bila ada yang wajib', () {
    expect(KartuKesiapanSemester.isi(_satu), 'Semester Genap mulai 17 hari lagi. Sedikitnya 1 hal belum tuntas.');
    for (final d in [
      null,
      _data(),
      {..._satu, 'hariLagi': 31},
      {..._satu, 'hariLagi': -1},
      {..._satu, 'hariLagi': null},
    ]) {
      expect(KartuKesiapanSemester.isi(d), '');
    }
  });

  testWidgets('halaman: baris membuka kelasnya, kartu membuka layarnya', (t) async {
    t.view.physicalSize = const Size(400, 2400);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    BarisHal? baris;
    String tujuan = '';
    await t.pumpWidget(MaterialApp(
        home: Scaffold(
            body: DaftarHalSemester(
                d: _satu, hal: susunHal(_satu, belumDinilai: {'total': 2}), onUlang: () {}, onBaris: (b) => baris = b, onTujuan: (x) => tujuan = x))));
    expect(find.text('2 hal belum tuntas'), findsOneWidget);
    expect(find.textContaining('17 hari lagi (11 Januari 2027)'), findsOneWidget);
    expect(find.text('Belum bisa diperiksa'), findsNWidgets(2));
    await t.tap(find.text('Nilai UAS kosong'));
    await t.pumpAndSettle();
    await t.tap(find.text('B8 · Seni'));
    expect(baris?.kelas?['idRombel'], 'B8');
    await t.tap(find.text('Jawaban diskusi belum dinilai'));
    expect(tujuan, 'bdn');
    expect(t.takeException(), isNull);
  });
}
