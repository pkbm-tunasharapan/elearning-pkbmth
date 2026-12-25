import 'package:elearning_staf/screens/ujian.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('ringkasan Cek nilai terbaru menyebut yang selesai dan yang masih menunggu', () {
    List<Map<String, dynamic>> n(int k) => List.generate(k, (i) => {'id': 'A$i'});
    expect(teksCekNilai({'selesai': n(0), 'sisa': n(0)}), 'Tidak ada pengajuan remedial atau susulan yang menunggu.');
    expect(teksCekNilai({'selesai': n(0), 'sisa': n(2)}), 'Belum ada yang nilainya memenuhi KKM. 2 pengajuan tetap menunggu.');
    expect(teksCekNilai({'selesai': n(8), 'sisa': n(0)}), '8 pengajuan selesai karena nilainya sudah memenuhi KKM.');
    expect(teksCekNilai({'selesai': n(3), 'sisa': n(1)}), '3 pengajuan selesai karena nilainya sudah memenuhi KKM; 1 tetap menunggu.');
  });
}
