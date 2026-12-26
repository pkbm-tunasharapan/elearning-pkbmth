import 'package:elearning_staf/screens/mapel.dart';
import 'package:elearning_staf/session.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('daftar mapel yang tersimpan tampil tanpa menunggu server', (t) async {
    Sesi.instance.profil = {
      'nama': 'Uji',
      'peran': 'Admin',
      'mapel': [
        {'idMapel': 'M1', 'namaMapel': 'Bahasa Indonesia', 'idRombel': 'A2', 'namaRombel': 'A2'},
      ],
    };
    addTearDown(() => Sesi.instance.profil = {});
    await t.pumpWidget(const MaterialApp(home: Scaffold(body: MapelScreen())));
    await t.pump();
    expect(find.text('Bahasa Indonesia'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    await t.pump(const Duration(seconds: 1));
    expect(find.text('Bahasa Indonesia'), findsOneWidget);
  });
}
