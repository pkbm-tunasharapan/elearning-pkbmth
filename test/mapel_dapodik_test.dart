import 'package:elearning_staf/induk/mapel_dapodik.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('daftar mapel kurang: hanya yang belum ada, rombel tanpa Dapodik disebut', () {
    final t = daftarMapelKurang({
      'rombel': [
        {'nama': 'A4', 'adaDapodik': false, 'mapel': <dynamic>[]},
        {
          'nama': 'C10',
          'adaDapodik': true,
          'mapel': [
            {'nama': 'Matematika', 'status': 'cocok'},
            {'nama': 'Ekonomi', 'status': 'belum'},
            {'nama': 'Informatika', 'status': 'lewati'},
          ],
        },
        {
          'nama': 'C11',
          'adaDapodik': true,
          'mapel': [
            {'nama': 'Matematika', 'status': 'cocok'},
          ],
        },
      ],
    });
    expect(t, contains('A4: rombel belum ada di Dapodik'));
    expect(t, contains('C10: Ekonomi\n'));
    expect(t, isNot(contains('C11')));
  });
}
