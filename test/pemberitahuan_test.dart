import 'dart:convert';

import 'package:elearning_staf/api.dart';
import 'package:elearning_staf/pemberitahuan.dart';
import 'package:elearning_staf/siswa/sesi_siswa.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Server tiruan: pendaftaran selalu tercatat; [hilang] = jawabannya tidak sampai ke perangkat.
class _Server {
  bool hilang = true, dikenalSupabase = false;
  final usul = <String>[], keluar = <String>[];

  Future<http.Response> jawab(http.Request q) async {
    http.Response j(Object o) => http.Response(jsonEncode(o), 200, headers: {'content-type': 'application/json; charset=utf-8'});
    if (q.url.path.contains('/rpc/')) {
      return j(q.url.pathSegments.last == 'nt_cek' && dikenalSupabase ? {'sah': true, 'pesan': <dynamic>[], 'sekarangMs': 1} : {'lama': true});
    }
    final b = jsonDecode(q.body) as Map, args = b['args'] as List;
    if (b['fn'] == 'waNotifDaftar') {
      usul.add('${args[3]}');
      if (hilang) throw http.ClientException('Connection closed');
      return j({'ok': true, 'data': {'kunci': args[3]}});
    }
    if (b['fn'] == 'waNotifKeluar') keluar.add('${args.first}');
    return j({'ok': true, 'data': {'sukses': true}});
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final p = Pemberitahuan.instance;

  Future<void> buka(_Server sv, String nama, Future<void> Function(SharedPreferences sp) isi) => http.runWithClient(() async {
        SharedPreferences.setMockInitialValues({});
        Api.instance.siapkanArgs = null;
        Api.instance.pulihkanArgs = null;
        SesiSiswa.instance.data = {'sukses': true, 'nama': nama, 'idRombel': 'R1', 'sesi': 'TOKEN'};
        await isi(await SharedPreferences.getInstance());
      }, () => MockClient(sv.jawab));

  test('jawaban hilang: tidak diulang selama jeda, lalu mengulang dengan kunci yang sama', () async {
    final sv = _Server();
    await buka(sv, 'Siswa Satu', (sp) async {
      await p.mulai();
      await p.mulai();
      expect(sv.usul.length, 1);
      expect(sv.usul.first, matches(RegExp(r'^[0-9a-f]{64}$')));
      expect(sp.getString('bc_kunci'), isNull);
      sv.hilang = false;
      await p.mulai(paksa: true);
      expect(sv.usul, [sv.usul.first, sv.usul.first]);
      expect(sp.getString('bc_kunci'), sv.usul.first);
      expect(sp.getString('bc_usul'), isNull);
      await p.mulai();
      expect(sv.usul.length, 2);
    });
  });

  test('jawaban hilang tetapi Supabase mengenali kuncinya: perangkat dianggap terdaftar', () async {
    final sv = _Server()..dikenalSupabase = true;
    await buka(sv, 'Siswa Dua', (sp) async {
      await p.mulai();
      expect(sv.usul.length, 1);
      expect(sp.getString('bc_kunci'), sv.usul.first);
    });
  });

  test('keluar saat pendaftaran belum pasti: kunci usulan ikut dihapus dari server', () async {
    final sv = _Server();
    await buka(sv, 'Siswa Tiga', (sp) async {
      await p.mulai();
      await p.keluar();
      expect(sv.keluar, sv.usul);
      expect(sp.getString('bc_usul'), isNull);
    });
  });
}
