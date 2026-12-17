import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:elearning_staf/screens/ganda.dart';

void main() {
  testWidgets('kartu ganda Data Induk menampilkan alasan, semua baris, dan saran', (t) async {
    final k = {
      'kunci': 'induk:WB-1~WB-2',
      'alasan': ['NIK sama', 'Nama dan tanggal lahir sama'],
      'saran': 'WB-2',
      'baris': [
        {'id': 'WB-1', 'nama': 'DINDA SAPUTRI', 'namaRombel': 'C10', 'tgl': '2009-06-12', 'nik': '3503045206090005', 'status': 'Aktif'},
        {'id': 'WB-2', 'nama': 'Dinda Saputri', 'namaRombel': 'C10', 'tgl': '2009-06-12', 'email': 'd@x.id', 'status': 'Aktif'},
      ],
    };
    await t.pumpWidget(MaterialApp(home: Scaffold(body: SingleChildScrollView(child: KartuGandaInduk(k: k, onBerubah: () {})))));
    expect(find.text('NIK sama'), findsOneWidget);
    expect(find.text('DINDA SAPUTRI'), findsOneWidget);
    expect(find.text('Dinda Saputri'), findsOneWidget);
    expect(find.textContaining('WB-2 · Aktif · disarankan dipertahankan'), findsOneWidget);
    expect(find.text('Gabungkan…'), findsOneWidget);
  });
}
