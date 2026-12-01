import 'dart:convert';
import 'dart:typed_data';

import 'package:elearning_staf/zip_sederhana.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('ZIP: struktur, CRC32, dan direktori pusat', () {
    final z = buatZip([
      (nama: 'a.txt', isi: utf8.encode('123456789')),
      (nama: '05_Naskah/b.pdf', isi: <int>[1, 2, 3]),
    ]);
    final bd = ByteData.sublistView(z);
    expect(bd.getUint32(0, Endian.little), 0x04034b50);
    expect(bd.getUint32(14, Endian.little), 0xCBF43926); // CRC32 baku "123456789"
    final akhir = z.length - 22;
    expect(bd.getUint32(akhir, Endian.little), 0x06054b50);
    expect(bd.getUint16(akhir + 10, Endian.little), 2);
    final awalPusat = bd.getUint32(akhir + 16, Endian.little);
    expect(bd.getUint32(awalPusat, Endian.little), 0x02014b50);
  });
}
