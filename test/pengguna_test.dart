import 'package:elearning_staf/screens/pengguna.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final s = <String, dynamic>{
    'kini': 'Semester Ganjil 2026/2027',
    'lanjut': {
      'nama': 'Semester Genap 2026/2027',
      'mulai': '',
      'tetap': true,
      'isi': {
        'U2': [
          {'nama': 'Informatika', 'n': 6},
        ],
      },
    },
  };

  test('ampuan disebut per semester', () {
    expect(ampuPerSemester('Mengampu 3 mapel', s, 'U1'), 'Semester Ganjil 2026/2027: Mengampu 3 mapel\nSemester Genap 2026/2027: Tidak mengampu mapel');
    expect(ampuPerSemester('Mengampu 3 mapel', s, 'U2').split('\n').last, 'Semester Genap 2026/2027: Mengampu 1 mapel: Informatika (6 rombel)');
  });

  test('tanpa data semester, keterangan lama dipakai', () {
    expect(ampuPerSemester('Mengampu 3 mapel', const {}, 'U1'), 'Mengampu 3 mapel');
  });
}
