import 'package:elearning_staf/api.dart';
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
    expect(_hal(l, 'diskusi').status, StatusHal.belum);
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

  test('rombel tidak cocok: akun tertinggal dan aktivitas di rombel lain', () {
    expect(_hal(susunHal(_data()), 'rombel').status, StatusHal.gagal);
    expect(_hal(susunHal(_data(), memuat: {'rombel'}), 'rombel').status, StatusHal.memuat);
    final r = {
      'data': [
        {'nama': 'Ani', 'induk': 'C11', 'akun': 'Kelas A5', 'bedaAkun': true, 'aktif': 'Kelas C11', 'jumlahAktif': 21},
        {'nama': 'Budi', 'induk': 'B8', 'akun': 'Kelas B8', 'bedaAkun': false, 'aktif': 'Kelas B7', 'jumlahAktif': 17, 'sini': {'absensi': 0, 'diskusi': 0}, 'sana': {'absensi': 17, 'diskusi': 8}},
        {'nama': 'Cici', 'induk': 'B7', 'akun': 'Kelas B7', 'bedaAkun': false, 'riwayat': [{'rombel': 'R-B8', 'nama': 'Kelas B8', 'jumlah': 320}]},
      ]
    };
    final h = _hal(susunHal(_data(), rombel: r), 'rombel');
    expect(h.jumlah, 3);
    expect(h.baris.last.ket, 'Data Induk B7, akun belajar Kelas B7\n320 absensi dan diskusi masih tercatat di Kelas B8');
    expect(h.baris.first.ket, 'Data Induk C11, akun belajar Kelas A5\nTerakhir belajar di mapel Kelas C11 (21 absensi)');
    expect(h.baris[1].ket, 'Data Induk B8, akun belajar Kelas B8\nDi mapel Kelas B8: 0 absensi, 0 nilai diskusi. Di mapel Kelas B7: 17 absensi, 8 nilai diskusi');
    expect(h.baris.map((b) => b.tujuan), ['ganda', 'induk', 'riwayat']);
    expect(_hal(susunHal({..._data(), 'rombel': <dynamic>[]}, rombel: r), 'rombel').status, StatusHal.tuntas);
  });

  test('tanda sudah diperiksa berlaku sampai jumlahnya bertambah', () {
    HalSemester h(int n) => _hal(susunHal(_satu, kecuali: {'diskusi': {'alasan': 'Tatap muka', 'jumlah': n, 'oleh': 'Admin'}}), 'diskusi');
    expect(h(3).status, StatusHal.ditandai);
    expect(h(3).beres, isTrue);
    expect(h(2).status, StatusHal.belum);
  });

  test('nilai unit dari server semester lama dipakai walau daftarnya gagal dimuat', () {
    expect(_hal(susunHal({..._data(), 'unit': 2}, memuat: {'unit'}), 'unit').jumlah, 2);
  });

  test('input gagal: kosong dan koreksi yang hilang sama-sama tampil', () {
    HalSemester g(Object? kini) => _hal(
        susunHal(_data(gagal: [
          {'kelas': _kelas('C10', 'BIND'), 'jenis': 'UAS', 'tanggal': '2026-12-22', 'siswa': [{'nama': 'Ani', 'nilai': '79', 'kini': kini}]}
        ])),
        'gagal');
    expect(g(null).status, StatusHal.belum);
    expect(g('75').status, StatusHal.belum);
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
    expect(KartuKesiapanSemester.isi(_satu), 'Semester Genap mulai 17 hari lagi. Sedikitnya 2 hal belum tuntas.');
    for (final d in [
      null,
      {..._satu, 'hariLagi': 31},
      {..._satu, 'hariLagi': -1},
      {..._satu, 'hariLagi': null},
    ]) {
      expect(KartuKesiapanSemester.isi(d), '');
    }
    expect(KartuKesiapanSemester.isi(_data()), contains('Semester Ganjil 2026/2027 belum ditutup'));
    expect(KartuKesiapanSemester.isi(_satu, {'tutup': {'oleh': 'Admin'}}), '');
    expect(KartuKesiapanSemester.isi(null, {'lampau': true, 'periode': {'semester': 'Ganjil', 'tahun': '2026/2027'}}), startsWith('Semester Ganjil 2026/2027 belum ditutup'));
  });

  testWidgets('tombol tutup: terkunci dengan alasan selama nilai masih dihitung', (t) async {
    t.view.physicalSize = const Size(400, 2400);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    Future<FilledButton> pasang(bool basi) async {
      final d = {..._data(), 'basi': basi};
      final hal = susunHal(d, belumDinilai: {'total': 0}, nilaiUnit: {'data': <dynamic>[]}, kotak: {'remedial': <dynamic>[], 'hitung': <String, dynamic>{}}, rombel: {'data': <dynamic>[]});
      await t.pumpWidget(MaterialApp(
          home: Scaffold(body: DaftarHalSemester(d: d, hal: hal, status: const {'kecuali': <String, dynamic>{}}, onTutup: () {}, onUlang: () {}, onBaris: (_) {}, onTujuan: (_) {}))));
      return t.widget<FilledButton>(find.byWidgetPredicate((w) => w is FilledButton));
    }

    expect((await pasang(true)).onPressed, isNull);
    expect(find.textContaining('masih dihitung'), findsOneWidget);
    expect(find.text('Nilai terakhir sedang dihitung'), findsOneWidget);
    expect((await pasang(false)).onPressed, isNotNull);
    expect(find.text('Semester Ganjil 2026/2027 siap ditutup'), findsOneWidget);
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
    expect(find.text('Semester Ganjil 2026/2027 belum tuntas'), findsOneWidget);
    expect(find.text('Menunggu tahap 1'), findsOneWidget);
    expect(t.widget<FilledButton>(find.byWidgetPredicate((w) => w is FilledButton)).onPressed, isNull);
    expect(find.textContaining('17 hari lagi (11 Januari 2027)'), findsOneWidget);
    expect(find.text('Belum bisa diperiksa'), findsNWidgets(3));
    await t.tap(find.text('Nilai UAS kosong'));
    await t.pumpAndSettle();
    await t.tap(find.text('B8 · Seni'));
    expect(baris?.kelas?['idRombel'], 'B8');
    await t.tap(find.text('Jawaban diskusi belum dinilai'));
    expect(tujuan, 'bdn');
    expect(t.takeException(), isNull);
  });

  testWidgets('Tutup Semester aktif hanya bila tahap 1 dan 2 beres, status termuat, dan yang membuka Admin', (t) async {
    t.view.physicalSize = const Size(400, 3200);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    var ditutup = 0;
    HalSemester? ditandai;
    final d = _data(materi: [
      {'idMapel': 'M1', 'namaMapel': 'Seni', 'idRombel': 'ROM-A4'}
    ]);
    Future<void> tampil({Map<String, dynamic>? status, bool admin = true}) async {
      await t.pumpWidget(MaterialApp(
          home: Scaffold(
              body: DaftarHalSemester(
                  d: d,
                  hal: susunHal(d, belumDinilai: {'total': 0}, nilaiUnit: {'data': <dynamic>[]}, kotak: {'remedial': <dynamic>[]}, rombel: {'data': <dynamic>[]}, kecuali: peta(status?['kecuali'])),
                  admin: admin,
                  status: status,
                  onUlang: () {},
                  onBaris: (_) {},
                  onTujuan: (_) {},
                  onTandai: (h, _) => ditandai = h,
                  onTutup: () => ditutup++))));
      await t.pumpAndSettle();
    }

    bool aktif() => t.widget<FilledButton>(find.byWidgetPredicate((w) => w is FilledButton)).onPressed != null;
    final tanda = {
      'kecuali': {
        'materi': {'alasan': 'Tatap muka', 'jumlah': 1, 'oleh': 'Admin'}
      }
    };
    await tampil(status: {'kecuali': <String, dynamic>{}});
    expect(find.text('Semester berikutnya belum siap'), findsOneWidget);
    expect(aktif(), isFalse);
    await t.tap(find.text('Mapel tanpa materi semester berikutnya'));
    await t.pumpAndSettle();
    await t.tap(find.text('Tandai sudah diperiksa'));
    expect(ditandai?.id, 'materi');
    await tampil(status: tanda, admin: false);
    expect(aktif(), isFalse);
    await tampil(status: null);
    expect(aktif(), isFalse);
    await tampil(status: tanda);
    expect(find.text('Semester Ganjil 2026/2027 siap ditutup'), findsOneWidget);
    expect(aktif(), isTrue);
    await t.tap(find.text('Tutup Semester Ganjil 2026/2027'));
    expect(ditutup, 1);
    await tampil(status: {...tanda, 'tutup': {'oleh': 'Admin', 'pada': '2026-12-28 09:00:00'}});
    expect(find.text('Semester Ganjil 2026/2027 sudah ditutup'), findsOneWidget);
    expect(find.text('3. Tutup semester'), findsNothing);
    expect(t.takeException(), isNull);
  });
}
