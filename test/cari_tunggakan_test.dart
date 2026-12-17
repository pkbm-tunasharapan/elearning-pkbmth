import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:elearning_staf/keuangan/keuangan.dart';

void main() {
  final siswa = [
    {'id': 'WB-1', 'nama': 'ADINDA SAPUTRI', 'ket': 'B9'},
    {'id': 'WB-2', 'nama': 'Putri Ayu', 'ket': 'C10'},
    {'id': 'WB-3', 'nama': 'Budi Santoso', 'ket': 'B7'},
  ];

  Future<void> pasang(WidgetTester t) => t.pumpWidget(MaterialApp(home: Scaffold(body: SingleChildScrollView(child: CariTunggakan(siswa: siswa)))));

  testWidgets('pilihan muncul sesudah 4 huruf, cocok di bagian mana pun dari nama', (t) async {
    await pasang(t);
    await t.enterText(find.byType(TextField), 'put');
    await t.pump();
    expect(find.text('ADINDA SAPUTRI'), findsNothing);
    expect(find.text('Ketik 1 huruf lagi...'), findsOneWidget);

    await t.enterText(find.byType(TextField), 'PUTRI');
    await t.pump();
    expect(find.text('ADINDA SAPUTRI'), findsOneWidget);
    expect(find.text('Putri Ayu'), findsOneWidget);
    expect(find.text('Budi Santoso'), findsNothing);
  });

  testWidgets('nama tidak ditemukan', (t) async {
    await pasang(t);
    await t.enterText(find.byType(TextField), 'zzzz');
    await t.pump();
    expect(find.textContaining('Tidak ada siswa'), findsOneWidget);
  });
}
