import 'package:elearning_staf/screens/mapel_detail.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('semester dari nama sesi', () {
    expect(semesterSesi('Semester 1 - Sesi 12'), 1);
    expect(semesterSesi('Semester 2 - UAS'), 2);
    expect(semesterSesi('Sesi 1'), 0);
    expect(semesterSesi(''), 0);
  });

  test('semester awal: berjalan, terdekat, lalu yang ada isinya', () {
    const s1 = ['Semester 1 - Sesi 1'], s2 = ['Semester 2 - Sesi 1'];
    expect(semesterAwal({'sekarang': 'Semester 1 - Sesi 3', 'terdekat': 'Semester 2 - Sesi 1'}, [...s1, ...s2]), 1);
    expect(semesterAwal({'sekarang': '', 'terdekat': 'Semester 2 - Sesi 1'}, [...s1, ...s2]), 2);
    expect(semesterAwal({'terdekat': 'Semester 2 - Sesi 1'}, s1), 1); // semester 2 masih kosong
    expect(semesterAwal({}, const []), 1);
  });
}
