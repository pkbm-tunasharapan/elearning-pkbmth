import 'dart:convert';
import 'dart:typed_data';

/// v1.101.0: penyusun berkas ZIP tanpa kompresi (metode STORE). Cukup untuk PDF yang sudah terkompresi,
/// tanpa tambahan paket. Nama berkas UTF-8; folder cukup ditulis di nama ("05_Naskah/a.pdf").
Uint8List buatZip(List<({String nama, List<int> isi})> berkas) {
  final keluar = BytesBuilder();
  final pusat = BytesBuilder();
  final now = DateTime.now();
  final waktu = (now.hour << 11) | (now.minute << 5) | (now.second ~/ 2);
  final tanggal = ((now.year - 1980) << 9) | (now.month << 5) | now.day;
  var jumlah = 0;
  for (final b in berkas) {
    final nama = utf8.encode(b.nama);
    final isi = b.isi is Uint8List ? b.isi as Uint8List : Uint8List.fromList(b.isi);
    final crc = _crc32(isi);
    final offset = keluar.length;
    // local file header
    keluar.add(_u32(0x04034b50));
    keluar.add(_u16(20));
    keluar.add(_u16(0x0800)); // UTF-8
    keluar.add(_u16(0)); // store
    keluar.add(_u16(waktu));
    keluar.add(_u16(tanggal));
    keluar.add(_u32(crc));
    keluar.add(_u32(isi.length));
    keluar.add(_u32(isi.length));
    keluar.add(_u16(nama.length));
    keluar.add(_u16(0));
    keluar.add(nama);
    keluar.add(isi);
    // central directory
    pusat.add(_u32(0x02014b50));
    pusat.add(_u16(20));
    pusat.add(_u16(20));
    pusat.add(_u16(0x0800));
    pusat.add(_u16(0));
    pusat.add(_u16(waktu));
    pusat.add(_u16(tanggal));
    pusat.add(_u32(crc));
    pusat.add(_u32(isi.length));
    pusat.add(_u32(isi.length));
    pusat.add(_u16(nama.length));
    pusat.add(_u16(0));
    pusat.add(_u16(0));
    pusat.add(_u16(0));
    pusat.add(_u16(0));
    pusat.add(_u32(0));
    pusat.add(_u32(offset));
    pusat.add(nama);
    jumlah++;
  }
  final awalPusat = keluar.length;
  final p = pusat.takeBytes();
  keluar.add(p);
  keluar.add(_u32(0x06054b50));
  keluar.add(_u16(0));
  keluar.add(_u16(0));
  keluar.add(_u16(jumlah));
  keluar.add(_u16(jumlah));
  keluar.add(_u32(p.length));
  keluar.add(_u32(awalPusat));
  keluar.add(_u16(0));
  return keluar.takeBytes();
}

Uint8List _u16(int v) => Uint8List(2)..buffer.asByteData().setUint16(0, v & 0xFFFF, Endian.little);
Uint8List _u32(int v) => Uint8List(4)..buffer.asByteData().setUint32(0, v & 0xFFFFFFFF, Endian.little);

final List<int> _tabel = List<int>.generate(256, (n) {
  var c = n;
  for (var k = 0; k < 8; k++) {
    c = (c & 1) != 0 ? 0xEDB88320 ^ (c >> 1) : c >> 1;
  }
  return c;
});

int _crc32(Uint8List data) {
  var c = 0xFFFFFFFF;
  for (final b in data) {
    c = _tabel[(c ^ b) & 0xFF] ^ (c >> 8);
  }
  return (c ^ 0xFFFFFFFF) & 0xFFFFFFFF;
}
