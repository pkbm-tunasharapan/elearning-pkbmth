import 'package:elearning_staf/pengguna/data_diri.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('NIK 16 angka dan alamat lengkap wajib', () {
    expect(galatDataDiri('3209', 'Desa Sampiran RT 1 RW 2'), contains('16 angka'));
    expect(galatDataDiri('1111111111111111', 'Desa Sampiran RT 1 RW 2'), contains('16 angka'));
    expect(galatDataDiri('3209000000000001', 'Desa      '), contains('alamat'));
    expect(galatDataDiri('3209000000000001', 'Desa Sampiran RT 1 RW 2'), isNull);
  });
}
