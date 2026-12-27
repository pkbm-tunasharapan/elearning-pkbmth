import 'dart:async';
import 'dart:convert';

import 'package:elearning_staf/api.dart';
import 'package:elearning_staf/siswa/pakta_integritas.dart';
import 'package:elearning_staf/siswa/sesi_siswa.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _jam = 3600000;

Map<String, dynamic> _sesi(String token, {Map<String, dynamic>? pin}) => {
      'sukses': true, 'nama': 'Siswa Uji', 'idRombel': 'R1', 'namaRombel': 'Rombel Uji', 'sesi': token,
      'tandaBelajar': 'v2.uji', 'daftarMapel': <dynamic>[], 'pin': pin ?? {'ada': true, 'perlu': false, 'wajib': false},
    };

/// Server tiruan: token [sah] diterima, selain itu SESI_HABIS.
class _Server {
  String sah = 'BARU';
  bool pulihBerhasil = true;
  Completer<void>? tahan;
  Map<String, dynamic> sb = {'lama': true};
  final panggilan = <String>[];
  final tanda = <String, dynamic>{};

  Future<http.Response> jawab(http.Request q) async {
    http.Response j(Object o) => http.Response(jsonEncode(o), 200, headers: {'content-type': 'application/json; charset=utf-8'});
    if (q.url.path.contains('/rpc/')) {
      final fn = q.url.pathSegments.last;
      panggilan.add(fn);
      return j(fn == 'br_sesi_pulih' ? sb : {'lama': true});
    }
    final b = jsonDecode(q.body) as Map, fn = '${b['fn']}', args = b['args'] as List;
    panggilan.add('$fn:${args.isEmpty ? '' : args.first}');
    Object ok(Object d) => {'ok': true, 'data': d};
    tanda[fn] = b['sis'];
    if (Api.fnTandaSiswa.contains(fn)) return j(peta(b['sis'])['s'] == sah ? ok({'nilai': 7}) : {'ok': false, 'error': 'SESI_HABIS'});
    switch (fn) {
      case 'waPulihSesiSiswa':
        await tahan?.future;
        return j(ok(pulihBerhasil ? _sesi(sah) : {'sukses': false}));
      case 'waSesiDariTanda':
        return j(ok({'sukses': true, 'sesi': sah}));
      case 'waSiswaEmailStatus':
        return j(ok({'ada': true}));
    }
    if (args.first != sah) return j({'ok': false, 'error': 'SESI_HABIS'});
    return j(ok(fn == 'waSiswaPaktaCek' ? {'wajib': true, 'sudah': true} : {'nilai': 7}));
  }

  int jumlah(String fn) => panggilan.where((x) => x == fn || x.startsWith('$fn:')).length;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final s = SesiSiswa.instance;

  Future<void> buka(_Server sv, String token, int umurMs, Future<void> Function() isi) => http.runWithClient(() async {
        SharedPreferences.setMockInitialValues({
          'siswaSesi': jsonEncode(_sesi(token)),
          'siswaPulihAps': DateTime.now().millisecondsSinceEpoch - umurMs,
        });
        Api.instance.bersihkanCache();
        Api.instance.onSesiHabis = null;
        s.data = {};
        s.siap = false;
        await s.muat();
        await isi();
        await pumpEventQueue(times: 200);
      }, () => MockClient(sv.jawab));

  test('layar siap tanpa menunggu server; token habis: permintaan menunggu token baru', () async {
    final sv = _Server()..tahan = Completer<void>();
    await buka(sv, 'HABIS1', 10 * _jam, () async {
      expect(s.siap, true);
      expect(s.masuk, true);
      expect(s.token, 'HABIS1');
      final h = Api.instance('waProfilSiswa', ['HABIS1']);
      await pumpEventQueue(times: 50);
      expect(sv.jumlah('waProfilSiswa'), 0);
      sv.tahan!.complete();
      expect((await h as Map)['nilai'], 7);
      expect(sv.panggilan, contains('waProfilSiswa:BARU'));
      expect(sv.jumlah('waPulihSesiSiswa'), 1);
      expect(s.token, 'BARU');
    });
  });

  test('token masih segar: tidak memanggil waPulihSesiSiswa, data dari Supabase, PIN lokal tidak mundur', () async {
    final sv = _Server()..sah = 'SEGAR';
    sv.sb = {'sukses': true, 'namaRombel': 'Rombel Baru', 'pin': {'ada': false, 'perlu': true, 'wajib': true, 'reset': false}};
    await buka(sv, 'SEGAR', _jam, () async {
      await pumpEventQueue(times: 200);
      expect(sv.jumlah('waPulihSesiSiswa'), 0);
      expect(s.namaRombel, 'Rombel Baru');
      expect(s.wajibPin, false);
      expect(s.token, 'SEGAR');
    });
  });

  test('server menjawab sesi habis: token diperbarui dan permintaan diulang sekali', () async {
    final sv = _Server()..sah = 'BARU2';
    await buka(sv, 'DICABUT', _jam, () async {
      expect((await Api.instance('waProfilSiswa', ['DICABUT']) as Map)['nilai'], 7);
      expect(sv.jumlah('waProfilSiswa'), 2);
      // layar yang masih memegang token lama tetap berhasil
      expect((await Api.instance('waKartuSiswa', ['DICABUT']) as Map)['nilai'], 7);
      expect(sv.panggilan, contains('waKartuSiswa:BARU2'));
    });
  });

  test('tanpa kunci perangkat: token baru dari tanda belajar', () async {
    final sv = _Server()..sah = 'TANDA'..pulihBerhasil = false;
    await buka(sv, 'HABIS2', 10 * _jam, () async {
      expect((await Api.instance('waProfilSiswa', ['HABIS2']) as Map)['nilai'], 7);
      expect(s.token, 'TANDA');
    });
  });

  test('sesi yang tidak bisa dipulihkan tetap galat, tanpa pengulangan terus-menerus', () async {
    final sv = _Server()..pulihBerhasil = false;
    await buka(sv, 'MATI', _jam, () async {
      s.data = {...s.data, 'tandaBelajar': ''};
      await expectLater(Api.instance('waProfilSiswa', ['MATI']), throwsA(isA<ApiException>()));
      expect(sv.jumlah('waProfilSiswa'), 1);
    });
  });

  test('fungsi bernama siswa menyertakan tanda masuk; ditolak server: tanda diperbarui dan diulang sekali', () async {
    final sv = _Server()..sah = 'BARU4';
    await buka(sv, 'DICABUT4', _jam, () async {
      expect((await Api.instance('waStatusUjian', ['U1', 'R1', 'M1', 'Siswa Uji']) as Map)['nilai'], 7);
      expect(sv.jumlah('waStatusUjian'), 2);
      expect(sv.tanda['waStatusUjian'], {'s': 'BARU4', 't': 'v2.uji'});
      await Api.instance('waProfilSiswa', ['BARU4']);
      expect(sv.tanda['waProfilSiswa'], isNull);
    });
  });

  test('pakta yang sudah ditandatangani hanya ditanyakan sekali', () async {
    final sv = _Server()..sah = 'SEGAR3';
    await buka(sv, 'SEGAR3', _jam, () async {
      expect((await cekPakta('U1'))['sudah'], true);
      expect((await cekPakta('U1'))['sudah'], true);
      expect(sv.jumlah('waSiswaPaktaCek'), 1);
      await cekPakta('U2');
      expect(sv.jumlah('waSiswaPaktaCek'), 2);
    });
  });
}
