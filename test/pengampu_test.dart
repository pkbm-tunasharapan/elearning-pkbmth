import 'package:elearning_staf/jadwal/cetak_jadwal.dart';
import 'package:elearning_staf/jadwal/ganti_tutor.dart';
import 'package:elearning_staf/jadwal/jam_tutor.dart';
import 'package:elearning_staf/jadwal/papan_pengampu.dart';
import 'package:elearning_staf/jadwal/pengampu.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> _k(String r, String m, List<Map<String, dynamic>> unit) => {'idRombel': r, 'kodeMapel': m, 'namaRombel': r, 'namaMapel': m, 'unit': unit};
Map<String, dynamic> _u(String id, String online, String tatap, {bool jam = false}) =>
    {'unit': id, 'namaUnit': 'Unit Belajar $id', 'siswa': 4, 'lama': '', 'baru': online, 'tatap': tatap, 'jam': jam};

void main() {
  final semua = barisAmpuan({
    'item': [
      _k('B7', 'MTK', [_u('Sampiran', 'T1', 'T1', jam: true), _u('Losari', 'T2', '')]),
      _k('B8', 'MTK', [_u('Sampiran', '', 'T2', jam: true)]),
    ],
  });
  String ringkas(Map<String, dynamic> x) => '${x['idRombel']} ${x['unit']} online=${x['idTutor'] ?? '-'} tatap=${x['tatap'] ?? '-'}';

  test('bentuk dibaca dari tutor online dan tatap muka', () {
    expect(semua.map((b) => b.bentuk('T1')), [Bentuk.keduanya, null, null]);
    expect(semua.map((b) => b.bentuk('T2')), [null, Bentuk.online, Bentuk.tatap]);
  });

  test('hanya bentuk yang berubah yang dikirim', () {
    final awal = {for (final b in semua) if (b.bentuk('T1') != null) b.kunci: b.bentuk('T1')!};
    expect(ubahanTutor(semua, 'T1', awal), isEmpty);
    expect(ubahanTutor(semua, 'T1', {'B7|MTK|Sampiran': Bentuk.online, 'B8|MTK|Sampiran': Bentuk.keduanya}).map(ringkas),
        ['B7 Sampiran online=- tatap=', 'B8 Sampiran online=T1 tatap=T1']);
  });

  test('melepas pilihan tidak mengosongkan kelas milik tutor lain', () {
    expect(ubahanTutor(semua, 'T3', {}), isEmpty);
  });

  test('akibat: diambil alih, jadwal berganti tutor, jadwal dihentikan', () {
    final ubah = ubahanTutor(semua, 'T1', {'B7|MTK|Losari': Bentuk.online, 'B8|MTK|Sampiran': Bentuk.keduanya});
    expect(akibatUbahan(semua, ubah, (id) => id), [
      '2 kelas diambil alih dari T2.',
      'Jadwal mingguan 1 kelas ikut berganti tutor.',
      'Jadwal mingguan 1 kelas dihentikan karena tatap mukanya dilepas.',
    ]);
  });

  test('tanggal mulai berlaku', () {
    expect([kapanBerlaku('2027-01-11'), kapanBerlaku('')], ['mulai 11 Januari 2027', 'begitu semester berganti']);
  });

  test('ganti tutor: ringkasan per mapel dan unit', () {
    Map<String, dynamic> b(String m, String r, String u) => {'mapel': m, 'rombel': r, 'unit': 'Unit Belajar $u'};
    expect(ringkasPindah([b('IPA', 'B7', 'Losari'), b('IPA', 'B8', 'Losari'), b('IPA', 'B7', 'Sampiran')]), ['IPA B7, B8 (Losari)', 'IPA B7 (Sampiran)']);
  });

  test('cetak mingguan: satu semester saja', () {
    final l = [{'dari': '2026-11-20', 'sampai': '2027-01-10'}, {'dari': '2027-01-11', 'sampai': ''}, {'dari': '2026-11-20', 'sampai': ''}];
    List<bool> cek(String ganti, bool lama) => [for (final x in l) jadwalSemester(x, ganti, lama)];
    expect([cek('2027-01-11', false), cek('2027-01-11', true), cek('', false)], [[false, true, true], [true, false, true], [true, true, true]]);
  });

  test('papan: hanya bentuk terpilih yang berganti, hanya yang berbeda yang dikirim', () {
    final isi = {for (final b in semua) b.kunci: (online: b.baru, tatap: b.tatap)};
    expect(ubahanPapan(semua, isi), isEmpty);
    isi['B7|MTK|Sampiran'] = letakkanTutor(isi['B7|MTK|Sampiran']!, 'T2', Bentuk.online);
    isi['B8|MTK|Sampiran'] = letakkanTutor(isi['B8|MTK|Sampiran']!, '', Bentuk.keduanya);
    expect(ubahanPapan(semua, isi).map(ringkas), ['B7 Sampiran online=T2 tatap=-', 'B8 Sampiran online=- tatap=']);
  });

  testWidgets('papan: seret tutor ke kotak, ke nama mapel, lalu urungkan', (t) async {
    t.view.physicalSize = const Size(1400, 1000);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(
        home: PapanPengampuScreen(semester: 'S', baris: semua, tutor: const [{'id': 'T1', 'nama': 'Ani'}, {'id': 'T2', 'nama': 'Budi'}], namaTutor: (id) => id == 'T1' ? 'Ani' : 'Budi')));
    Future<void> seret(Finder dari, Finder ke) async {
      final g = await t.startGesture(t.getCenter(dari));
      await g.moveTo(t.getCenter(dari) + const Offset(20, 20));
      await t.pump();
      await g.moveTo(t.getCenter(ke));
      await t.pump();
      await g.up();
      await t.pumpAndSettle();
    }

    await seret(find.text('Ani').first, find.text('MTK'));
    expect(find.text('Simpan 1 perubahan'), findsOneWidget); // B8 yang kosong terisi, B7 memang sudah Ani
    await seret(find.text('Budi').first, find.text('B7'));
    expect(find.text('Simpan 2 perubahan'), findsOneWidget);
    await t.tap(find.text('Urungkan'));
    await t.pumpAndSettle();
    expect(find.text('Simpan 1 perubahan'), findsOneWidget);
  });

  test('hari & jam: rombel digabung, yang belum berjam tampil dulu, semester berikut memakai tutor baru', () {
    Map<String, dynamic> j(String id, String r, String t, {List<String>? nanti, String sampai = '', String dari = '2026-11-20'}) => {
          'id': id, 'idRombel': r, 'namaRombel': r, 'kodeMapel': 'BING', 'namaMapel': 'BING', 'idTutor': t, 'namaTutor': t, 'unit': 'SMP', 'hari': 'Jumat', 'mulai': '15:00', 'selesai': '16:00', 'dari': dari, 'sampai': sampai, 'idBerikut': nanti};
    final d = {
      'ganti': '2027-01-11', 'belumMulai': '2027-01-11',
      'tutor': [{'id': 'A', 'nama': 'Ade'}, {'id': 'E', 'nama': 'Eka'}], 'unit': [{'id': 'SMP', 'nama': 'Sampiran'}],
      'kelas': [{'idRombel': 'B9', 'kodeMapel': 'IPA', 'namaRombel': 'B9', 'namaMapel': 'IPA', 'tatap': {'SMP': 'A'}}],
      'belumJadwal': [{'idRombel': 'B9', 'kodeMapel': 'IPA', 'unit': 'SMP', 'idTutor': 'A'}],
      'pemetaan': [j('1', 'B7', 'E', nanti: ['A']), j('2', 'B8', 'E', nanti: ['A']), j('3', 'B7', 'E', dari: '2027-01-08', sampai: '2027-01-08')],
    };
    String s(KelompokJadwal g) => '${g.mapel} ${g.namaRombel} ${g.hari} ${g.ids.join(',')}';
    expect(kelompokJadwal(d, tutor: 'A', lanjut: true).map(s), ['IPA B9  ', 'BING B7, B8 Jumat 1,2']);
    expect(kelompokJadwal(d, tutor: 'E', lanjut: true), isEmpty);
    expect(kelompokJadwal(d, tutor: 'E').map(s), ['BING B7, B8 Jumat 1,2']);
  });

  test('ringkasan per unit', () {
    expect(ringkasAmpuan(semua), 'Sampiran: MTK B7, B8\nLosari: MTK B7');
  });
}
