import 'package:elearning_staf/kalender_cetak.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final d = <String, dynamic>{
    'namaRombel': 'C11',
    'sesi': [
      {'n': 1, 'smt': 1, 'jenis': 'Biasa', 'mulai': '2026-08-31', 'selesai': '2026-09-06'},
      {'n': 2, 'smt': 1, 'jenis': 'UTS', 'mulai': '2026-09-07', 'selesai': '2026-09-13'},
    ],
    'agenda': [
      {'nama': 'Rapat Orang Tua', 'jenis': 'Rapat', 'dari': '2026-09-30', 'sampai': '2026-10-01'},
      {'nama': 'Agenda Oktober', 'jenis': 'Rapat', 'dari': '2026-10-05', 'sampai': '2026-10-05'},
    ],
  };

  test('halaman yang menjadi tanggal dikembalikan', () {
    expect([halamanBuku('2026-07-10 00:00'), halamanBuku('2026-01-03'), halamanBuku('14-19'), halamanBuku(null)], ['7-10', '1-3', '14-19', '']);
  });

  test('baris yang mengulang topik tidak dicetak dua kali', () {
    expect(ringkasBagian(['Topik: Matriks (Bab 1)', 'Materi: Sesi 1: Matriks', 'Diskusi: Diskusi Sesi 1: Matriks', 'Materi: Sesi 1: Vektor'], 'Matriks'),
        ['Topik: Matriks (Bab 1)', 'Materi: Sesi 1: Vektor']);
  });

  test('daftar sesi: satu baris per mapel, bukan satu kolom', () {
    final h = htmlDaftarSesi(
        d,
        (s) => [
              for (var i = 1; i <= 12; i++)
                {'mapel': 'Mapel $i', 'topik': 'T$i', 'bagian': i == 12 ? <String>[] : ['Topik: T$i'], 'ujian': null, 'jadwal': <String>[], 'tatapMuka': <String>[]}
            ],
        (s) => 'rentang',
        (u) => '');
    expect(RegExp('<th').allMatches(h).length - RegExp('<thead').allMatches(h).length, 2);
    expect(RegExp(r'<td><b>Mapel \d+</b></td>').allMatches(h).length, 22);
    expect(h.contains('Belum ada rencana: Mapel 12'), isTrue);
  });

  test('kisi bulan: semua tanggal, sesi, ujian, tatap muka, agenda bulan itu saja', () {
    final h = htmlBulan(d, DateTime(2026, 9), 'September 2026', {
      '2026-09-08': [{'jenis': 'UTS', 'mapel': 'Matematika', 'jam': '08.00'}, {'jenis': 'UTS', 'mapel': 'IPA', 'jam': '10.00'}],
    }, {'2026-09-03': {'Geografi'}});
    expect(RegExp(r'<span class="t">').allMatches(h).length, 30);
    expect(RegExp(r'<td></td>').allMatches(h).length, 5); // 1 Sep 2026 = Selasa; 2 di awal, 3 di akhir
    expect(h.contains('UTS: 2 mapel') && h.contains('Tatap muka: 1 mapel') && h.contains('Rapat Orang Tua'), isTrue);
    expect(h.contains('Agenda Oktober'), isFalse);
  });
}
