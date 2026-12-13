import 'package:flutter_test/flutter_test.dart';
import 'package:elearning_staf/ingat_ujian.dart';

void main() {
  const m = 60000;
  final kini = DateTime(2026, 12, 20, 7).millisecondsSinceEpoch;
  final ms = DateTime(2026, 12, 20, 8).millisecondsSinceEpoch;

  test('ujian satu jam digabung (-5), +10 per ujian online saja', () {
    final r = IngatUjian.susun([
      {'id': 'j|U1', 'ms': ms, 'masukMs': ms + 15 * m, 'judul': 'UAS IPA', 'uj': 'U1', 'kertas': false, 'jenis': 'jadwal'},
      {'id': 'j|U2', 'ms': ms, 'masukMs': ms + 15 * m, 'judul': 'UAS IPS', 'uj': 'U2', 'kertas': true, 'jenis': 'jadwal'},
    ], kini);
    expect(r.map((x) => x['ms']), [ms - 5 * m, ms + 10 * m]);
    expect(r[0]['judul'], 'Ujian dimulai 5 menit lagi');
    expect(r[0]['isi'], contains('UAS IPA, UAS IPS'));
    expect(r[0]['cek'], false);
    expect([r[1]['id'], r[1]['uj'], r[1]['cek'], r[1]['dasar']], ['i10|j|U1', 'U1', true, ms]);
  });

  test('yang sudah lewat tidak dijadwalkan; +10 dilewati bila batas masuk sudah habis', () {
    final r = IngatUjian.susun([
      {'id': 'j|U1', 'ms': ms, 'masukMs': ms + 8 * m, 'judul': 'UAS IPA', 'uj': 'U1', 'jenis': 'jadwal'},
    ], ms - 2 * m);
    expect(r, isEmpty);
  });

  test('akses susulan: judul akses dan batas akses', () {
    final r = IngatUjian.susun([
      {'id': 'a|AK1', 'ms': ms, 'masukMs': ms + 24 * 60 * m, 'judul': 'Susulan IPA', 'uj': 'U3', 'jenis': 'akses'},
    ], kini);
    expect(r.length, 2);
    expect(r[0]['judul'], 'Akses ujian dibuka 5 menit lagi');
    expect(r[1]['isi'], contains('21 Des 08:00'));
  });
}
