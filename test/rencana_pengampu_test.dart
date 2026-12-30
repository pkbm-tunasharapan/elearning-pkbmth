import 'package:elearning_staf/jadwal/rencana_pengampu.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> _k(String r, String m, List<Map<String, dynamic>> unit) => {'idRombel': r, 'kodeMapel': m, 'namaRombel': r, 'namaMapel': m, 'unit': unit};
Map<String, dynamic> _u(String id, String lama, String baru) => {'unit': id, 'namaUnit': id, 'siswa': 4, 'lama': lama, 'baru': baru, 'tatapMuka': <String>[]};

void main() {
  final semua = barisRencana({
    'item': [
      _k('B7', 'MTK', [_u('SMP', 'T1', 'T1'), _u('LSR', 'T1', 'T2')]),
      _k('B8', 'MTK', [_u('SMP', 'T1', '')]),
    ],
  });

  test('menyimpan pilihan tutor hanya mengirim yang berubah', () {
    final u = ubahanTutor(semua, 'T1', {'B7|MTK|LSR', 'B8|MTK|SMP'});
    expect(u.map((x) => '${x['idRombel']}${x['unit']}:${x['idTutor']}'), ['B7SMP:', 'B7LSR:T1', 'B8SMP:T1']);
    expect(ubahanTutor(semua, 'T1', {'B7|MTK|SMP'}), isEmpty);
  });

  test('melepas centang tidak mengosongkan kelas milik tutor lain', () {
    expect(ubahanTutor(semua, 'T3', <String>{}), isEmpty);
  });

  test('ringkasan ampuan digabung per mapel', () {
    expect(ringkasAmpuan(semua), 'MTK B7, B8 (SMP, LSR)');
  });
}
