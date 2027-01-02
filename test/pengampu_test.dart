import 'package:elearning_staf/jadwal/cetak_jadwal.dart';
import 'package:elearning_staf/jadwal/ganti_tutor.dart';
import 'package:elearning_staf/jadwal/pengampu.dart';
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

  test('ringkasan per unit', () {
    expect(ringkasAmpuan(semua), 'Sampiran: MTK B7, B8\nLosari: MTK B7');
  });
}
