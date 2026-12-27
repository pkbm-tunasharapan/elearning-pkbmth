import 'package:elearning_staf/induk/mapel_dapodik.dart';
import 'package:elearning_staf/induk/nilai_dapodik.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('ringkasan kirim nilai: hanya jumlah yang ada, batal dan gagal terlihat', () {
    expect(ringkasNilaiDapodik({}), '');
    expect(ringkasNilaiDapodik({'waktu': 'W', 'batal': true}), 'Kirim nilai dibatalkan W');
    expect(ringkasNilaiDapodik({'waktu': 'W', 'baru': 3, 'gagal': 1, 'pesan': 'MTK: ditolak'}), 'Nilai dikirim W: 3 baru, 1 GAGAL. MTK: ditolak');
    expect(ringkasNilaiDapodik({'waktu': 'W'}), 'Nilai dikirim W: tidak ada yang ditulis');
  });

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
