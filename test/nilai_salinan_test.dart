import 'dart:async';
import 'dart:convert';

import 'package:elearning_staf/api.dart';
import 'package:elearning_staf/nilai/nilai.dart';
import 'package:elearning_staf/penanda.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  /// Memanggil nilaiSalinan dengan server tiruan; [zona] = pembukaan pertama layar (Muatan).
  Future<({Map<String, dynamic>? data, List<String> pakai, List<Map> kirim})> coba(Map<String, dynamic> jawab, {bool zona = true, bool bolehBasi = true}) async {
    final kirim = <Map>[], pakai = <String>[];
    Map<String, dynamic>? data;
    Future<void> isi() async => data = await nilaiSalinan('st2.uji', 'nl_staf_leger', {'idRombel': 'R1'}, bolehBasi: bolehBasi);
    await http.runWithClient(
        () => zona ? runZoned(isi, zoneValues: {Api.zonaMode: 'cache', Api.zonaPakai: pakai}) : isi(),
        () => MockClient((q) async {
              if (q.url.path.endsWith('/nl_staf_leger')) kirim.add((jsonDecode(q.body) as Map)['p_q'] as Map);
              return http.Response(jsonEncode(jawab), 200, headers: {'content-type': 'application/json; charset=utf-8'});
            }));
    return (data: data, pakai: pakai, kirim: kirim);
  }

  test('salinan segar dipakai tanpa hitung ulang', () async {
    final h = await coba({'wb': <dynamic>[], 'basi': false, 'dihitung': 1});
    expect(h.data, isNotNull);
    expect(h.pakai, isEmpty);
    expect(h.kirim.single, {'idRombel': 'R1', 'basi': true});
  });

  test('salinan basi tampil dulu dan diperbarui di belakang layar', () async {
    final h = await coba({'wb': <dynamic>[], 'basi': true, 'dihitung': 1});
    expect(h.data?['basi'], true);
    expect(h.pakai, ['nl_staf_leger']);
  });

  test('di luar pembukaan pertama atau sesudah menyimpan, salinan basi tidak diminta dan tidak dipakai', () async {
    for (final h in [await coba({'basi': true}, zona: false), await coba({'basi': true}, bolehBasi: false)]) {
      expect(h.kirim.single, {'idRombel': 'R1'});
      expect(h.data, isNull);
      expect(h.pakai, isEmpty);
    }
  });

  test('tidak ada salinan -> Apps Script', () async => expect((await coba({'lama': true})).data, isNull));

  testWidgets('keterangan jam data: basi menyebut data terbaru sedang diambil', (t) async {
    Future<void> pasang(Map<String, dynamic> d) => t.pumpWidget(MaterialApp(home: Scaffold(body: InfoSalinan(d))));
    final kini = DateTime.now().millisecondsSinceEpoch;
    await pasang({'dihitung': kini, 'basi': false});
    expect(find.textContaining('Data per'), findsOneWidget);
    expect(find.textContaining('sedang diambil'), findsNothing);
    await pasang({'dihitung': kini, 'basi': true});
    expect(find.textContaining('sedang diambil'), findsOneWidget);
    await pasang({'wb': <dynamic>[]});
    expect(find.byType(Text), findsNothing);
  });
}
