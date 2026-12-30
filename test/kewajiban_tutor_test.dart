import 'package:elearning_staf/pengguna/kewajiban_tutor.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> _sesi(int n, String status, {String dibuka = '', Map<String, dynamic>? koreksi}) => {
      'n': n, 'a': '2027-01-11', 'b': '2027-01-17', 'jenis': '', 'coba': n < 3, 'dibuka': dibuka, 'pesan': 'Selamat belajar', 'beres': 1, 'proses': 0, 'batas': '', 'status': status, 'koreksi': koreksi, //
      'kelas': [
        {'kelas': 'Matematika C10', 'jawaban': 2, 'proses': 0, 'belum': 0, 'telat': 0, 'lain': 0, 'selesai': true},
        {'kelas': 'IPA C10', 'jawaban': 3, 'proses': 0, 'belum': 1, 'telat': 0, 'lain': 2, 'selesai': false},
      ],
    };

void main() {
  final data = <String, dynamic>{
    'nama': 'Bu Tutor',
    'sesi': [_sesi(1, 'Selesai', dibuka: '2027-01-11 08:00'), _sesi(2, 'Sebagian'), _sesi(3, 'Berjalan')],
    'ttm': [
      {'t': '2027-01-16', 'n': 1, 'status': 'Hadir', 'cara': 'QR', 'jam': '13:05'},
      {'t': '2027-01-23', 'n': 2, 'status': 'Tidak hadir', 'cara': '', 'jam': ''},
      {'t': '2027-01-30', 'n': 3, 'status': 'Mendatang', 'cara': '', 'jam': ''},
    ],
  };

  test('ringkasan hanya menghitung yang sudah lewat; kekurangan kelas disebut satu per satu', () {
    expect(ringkasKewajiban(data), (sesi: 1, sesiSemua: 2, ttm: 1, ttmSemua: 2));
    final kelas = (_sesi(2, 'Sebagian')['kelas'] as List).cast<Map<String, dynamic>>();
    expect([for (final k in kelas) kurangKelas(k)], ['', '1 tidak diproses sampai lewat batas, 2 dinilai akun lain']);
    expect(kurangKelas({'jawaban': 0, 'selesai': false}), 'tidak ada jawaban, sesi belum dibuka');
  });

  testWidgets('koreksi hanya ditawarkan ke tutornya, untuk catatan yang kurang dan belum diajukan', (t) async {
    final kirim = <Map<String, dynamic>>[];
    Widget layar(Map<String, dynamic> d, {bool tutor = true}) => MaterialApp(home: Scaffold(body: ListView(children: [RincianKewajiban(data: d, onKoreksi: tutor ? (isi, _) => kirim.add(isi) : null)])));
    t.view.physicalSize = const Size(400 * 3, 2400 * 3);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    await t.pumpWidget(layar(data));
    expect(find.text('Ajukan koreksi'), findsOneWidget);   // TTM 23 Jan
    await t.tap(find.text('Sesi 2').first);
    await t.pumpAndSettle();
    expect(find.text('Ajukan koreksi'), findsNWidgets(2));
    await t.tap(find.text('Ajukan koreksi').first);
    await t.tap(find.text('Ajukan koreksi').last);
    expect(kirim, [{'n': 2}, {'tanggal': '2027-01-23'}]);
    await t.pumpWidget(layar(data, tutor: false));
    await t.pumpAndSettle();
    expect(find.text('Ajukan koreksi'), findsNothing);
    expect(t.takeException(), isNull);
  });

  testWidgets('pesan pembuka minimal 20 huruf', (t) async {
    await t.pumpWidget(const MaterialApp(home: Scaffold(body: PesanPembuka(sesi: 1, kelas: 3))));
    FilledButton tombol() => t.widget<FilledButton>(find.byType(FilledButton));
    await t.enterText(find.byType(TextField), 'Halo semua');
    await t.pump();
    expect(tombol().onPressed, isNull);
    await t.enterText(find.byType(TextField), 'Selamat belajar, baca materinya dulu ya.');
    await t.pump();
    expect(tombol().onPressed, isNotNull);
  });
}
