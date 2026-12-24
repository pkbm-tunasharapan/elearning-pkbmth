import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:http/http.dart' as http;

import 'api.dart';
import 'config.dart';
import 'simpan_lokal.dart';
import 'telemetri.dart';

/// v1.92.0 (migrasi Modul 1): penanda "ada yang baru?" di Supabase.
/// Sebelum memanggil waRuangCek / waStafRuangCek / waNotifCek ke Apps Script, aplikasi membaca penanda waktu
/// (chat, nv, bc, np, rf) dari Supabase. Bila semua penanda lebih lama dari titik pemeriksaan terakhir, panggilan
/// ke Apps Script dilewati. Penanda tidak berisi data pribadi. Bila Supabase gagal, aplikasi kembali ke cara lama.
class Penanda {
  Penanda._();
  static final Penanda instance = Penanda._();

  Map<String, int> _nilai = const {};
  Map<String, int> get semua => _nilai;

  /// Ambil penanda terbaru; false bila gagal (pemanggil memakai jalur lama).
  Future<bool> segarkan() async {
    if (kSupabaseUrl.isEmpty || kSupabaseKunciPublik.isEmpty) return false;
    try {
      final r = await http
          .post(Uri.parse('$kSupabaseUrl/rest/v1/rpc/penanda_baca'), headers: {'apikey': kSupabaseKunciPublik, 'Content-Type': 'application/json'}, body: '{}')
          .timeout(const Duration(seconds: 6));
      if (r.statusCode != 200) return false;
      final j = jsonDecode(r.body);
      if (j is! Map || j['penanda'] is! Map) return false;
      _nilai = {
        for (final e in (j['penanda'] as Map).entries) '${e.key}': (e.value is num) ? (e.value as num).toInt() : 0,
      };
      return true;
    } catch (_) {
      return false;
    }
  }
}

/// v1.92.0 (Modul 2a): snapshot materi per mapel dari Supabase (hasil waGetMateri yang disimpan server).
/// Mengembalikan null bila snapshot belum ada/basi/gagal -> pemanggil memakai Apps Script seperti biasa.
class SnapshotMateri {
  SnapshotMateri._();
  static final SnapshotMateri instance = SnapshotMateri._();

  final Map<String, ({int versi, List<dynamic> data})> _simpan = {};

  /// true bila panggilan ambil() terakhir untuk mapel ini memperoleh snapshot basi dan pemanggil ini yang
  /// ditunjuk server (satu per mapel per 60 detik) untuk menyegarkannya lewat Apps Script di latar belakang.
  final Set<String> _segarkan = {};
  bool perluSegar(String idMapel) => _segarkan.remove(idMapel);

  Future<List<dynamic>?> ambil(String idMapel) async {
    if (kSupabaseUrl.isEmpty || kSupabaseKunciPublik.isEmpty || idMapel.isEmpty) return null;
    final lama = _simpan[idMapel];
    try {
      final r = await http
          .post(Uri.parse('$kSupabaseUrl/rest/v1/rpc/materi_snapshot_baca2'),
              headers: {'apikey': kSupabaseKunciPublik, 'Content-Type': 'application/json'}, body: jsonEncode({'p_id_mapel': idMapel, 'p_versi_klien': lama?.versi ?? 0}))
          .timeout(const Duration(seconds: 8));
      if (r.statusCode != 200) return null;
      final j = jsonDecode(r.body);
      if (j is! Map || j['sah'] != true) return null;
      if (j['segarkan'] == true) _segarkan.add(idMapel);
      if (j['sama'] == true && lama != null) return lama.data;
      final data = j['data'], versi = j['versi'];
      if (data is! List || versi is! num) return null;
      _simpan[idMapel] = (versi: versi.toInt(), data: data);
      return data;
    } catch (_) {
      return null;
    }
  }
}

/// Materi mapel untuk siswa: snapshot Supabase bila sah, selain itu Apps Script (jalur lama).
/// Snapshot basi (hari yang sama) tetap ditampilkan; bila server menunjuk aplikasi ini, Apps Script dipanggil di latar
/// belakang untuk menulis snapshot baru (jadi hanya satu siswa per mapel per menit yang memanggil Apps Script).
Future<dynamic> ambilMateriSiswa(String idMapel, Future<dynamic> Function() jalurLama) async {
  final d = await SnapshotMateri.instance.ambil(idMapel);
  if (d == null) return await jalurLama();
  if (SnapshotMateri.instance.perluSegar(idMapel)) {
    unawaited(jalurLama().catchError((_) => null));
  }
  return d;
}

/// v1.92.0 (F2): riwayat jawaban siswa dibaca langsung dari Supabase (fungsi riwayat_baca) dengan
/// "tanda belajar" dari respons login. Sesudah siswa sendiri mengirim jawaban/absensi/ujian, jalur lama
/// (Apps Script) dipakai selama 5 menit karena salinan di Supabase baru disinkron dalam hitungan menit.
class RiwayatBelajar {
  RiwayatBelajar._();
  static final RiwayatBelajar instance = RiwayatBelajar._();

  DateTime? _tulisTerakhir;
  void catatTulis() => _tulisTerakhir = DateTime.now();

  Future<Map<String, dynamic>?> ambil(String idMapel, String tanda) async {
    if (kSupabaseUrl.isEmpty || kSupabaseKunciPublik.isEmpty || idMapel.isEmpty || tanda.isEmpty) return null;
    final t = _tulisTerakhir;
    if (t != null && DateTime.now().difference(t) < const Duration(minutes: 5)) return null;
    try {
      final r = await http
          .post(Uri.parse('$kSupabaseUrl/rest/v1/rpc/riwayat_baca'),
              headers: {'apikey': kSupabaseKunciPublik, 'Content-Type': 'application/json'}, body: jsonEncode({'p_id_mapel': idMapel, 'p_tanda': tanda}))
          .timeout(const Duration(seconds: 8));
      if (r.statusCode != 200) return null;
      final j = jsonDecode(r.body);
      if (j is! Map || j['sah'] != true || j['data'] is! Map) return null;
      return Map<String, dynamic>.from(j['data'] as Map);
    } catch (_) {
      return null;
    }
  }
}

/// v1.92.6 (B2): tulis siswa di domain belajar (kirim diskusi, absensi, draf) langsung ke Supabase. Supabase menjawab
/// `{lama: true}` untuk kasus yang masih ditangani Apps Script (mis. ujian, masa ujian), dan bila Supabase tidak
/// terjangkau `jalurLama` dipakai. Sesudah tulis lewat Supabase, cache baca aplikasi dikosongkan (sama dengan jalur lama).
Future<dynamic> tulisBelajar(String fn, Map<String, dynamic> args, Future<dynamic> Function() jalurLama) async {
  final r = await rpcBelajar(fn, args);
  if (r != null && r['lama'] != true) {
    Api.instance.bersihkanCache();
    return r;
  }
  RiwayatBelajar.instance.catatTulis(); // jalur lama: salinan di Supabase menyusul lewat sinkron
  return jalurLama();
}

/// v1.92.7 (B3): tanda staf untuk penilaian diskusi di Supabase, diambil sekali per token sesi staf.
class TandaStaf {
  static String _token = '', _tanda = '';
  static Future<String> ambil(String? token) async {
    if (token == null || token.isEmpty) return '';
    if (token == _token && _tanda.isNotEmpty) return _tanda;
    // Tahap 1 migrasi: token login dari Supabase (st2) sudah sah untuk RPC belajar/ujian, tanpa Apps Script.
    if (token.startsWith('st2.')) return token;
    // v1.104.3: tanda tersimpan di HP dipakai selama masih berlaku > 1 hari (st1.<kedaluwarsa ms>....),
    // jadi beranda tidak menunggu satu panggilan Apps Script lagi setiap aplikasi dibuka.
    final simpan = SimpanLokal.baca('tandaStaf');
    if (simpan != null && simpan['token'] == token && _masihBerlaku(teks(simpan['tanda']))) {
      _token = token;
      _tanda = teks(simpan['tanda']);
      return _tanda;
    }
    try {
      final r = peta(await Api.instance('waStafTandaBelajar', [token]));
      _token = token;
      _tanda = teks(r['tanda']);
      if (_tanda.isNotEmpty) SimpanLokal.tulis('tandaStaf', {'token': token, 'tanda': _tanda});
    } catch (_) {
      _tanda = '';
    }
    return _tanda;
  }

  static bool _masihBerlaku(String tanda) {
    final b = tanda.split('.');
    if (b.length < 4 || b[0] != 'st1') return false;
    final exp = int.tryParse(b[1]) ?? 0;
    return exp - DateTime.now().millisecondsSinceEpoch > const Duration(days: 1).inMilliseconds;
  }
}

/// Menu siswa yang dihitung Apps Script +-9 detik (kalender, kelayakan, pencapaian, kisi): hasil terakhir dari Supabase
/// (br_menu) ditampilkan seketika; bila sudah > 10 menit, Apps Script menghitung ulang di latar belakang (hasilnya
/// disimpan server untuk pembukaan berikutnya). Tanpa simpanan -> Apps Script seperti biasa.
Future<dynamic> muatMenuSiswa(String jenis, String tanda, Future<dynamic> Function() jalurLama) async {
  final sb = await rpcBelajar('br_menu_baca', {'p_tanda': tanda, 'p_jenis': jenis});
  if (sb == null || sb['data'] is! Map) return await jalurLama();
  if (angka(sb['umurMs']) > 10 * 60000) unawaited(jalurLama().catchError((_) => null));
  return sb['data'];
}

/// v1.104.9: "belum dinilai" dari Supabase (bdn_baca, dihitung langsung dari bl_jawaban);
/// {lama} / gagal / sesi lihat-sebagai (tanpa tanda) -> Apps Script.
Future<Map<String, dynamic>> muatBelumDinilai(String? token) async {
  final tanda = await TandaStaf.ambil(token);
  if (tanda.isNotEmpty) {
    final sb = await rpcBelajar('bdn_baca', {'p_tanda': tanda});
    if (sb != null && sb['diskusi'] is List) return sb;
  }
  return peta(await Api.instance('waStafBelumDinilai', [token]));
}

/// v1.105.0 (K2): tagihan (Tagihan Saya, daftar & rincian tagihan staf) dari salinan Supabase - hanya untuk pembukaan
/// pertama layar. Server menolak ({lama}) bila salinan belum memuat penulisan keuangan terakhir; null -> Apps Script.
Future<Map<String, dynamic>?> keuSupabase(String fn, Map<String, dynamic> args, String kunciDaftar) async {
  if (teks(args['p_tanda']).isEmpty) return null;
  final sb = await rpcBelajar(fn, args);
  return sb != null && sb[kunciDaftar] is List ? sb : null;
}

/// Fase 0.6: kunci idempoten per niat simpan keuangan (mis. 'bayar|tagihan|wb|jumlah').
/// Kunci yang sama dipakai lagi selama niat itu belum berhasil (klik ulang sesudah koneksi putus), sehingga
/// Supabase / Apps Script mengembalikan hasil pertama alih-alih mencatat dua kali. Lepas sesudah berhasil.
final Map<String, String> _kunciNiat = {};
String kunciNiat(String niat) => _kunciNiat.putIfAbsent(niat, () {
      final r = Random.secure();
      return List.generate(16, (_) => r.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
    });
void kunciNiatSelesai(String niat) => _kunciNiat.remove(niat);

/// v1.106.0 (K3): penulisan keuangan staf lewat Supabase (keu_tulis: catat bayar, keringanan, putus bukti transfer).
/// Supabase memeriksa hak & sisa tagihan dari salinan terbaru + antrean; Apps Script menyalin ke Spreadsheet (antrean).
/// null = Supabase menolak dengan aman ({lama} / galat server, tidak ada yang tersimpan) -> pakai jalur Apps Script.
/// Koneksi putus setelah terkirim = tidak pasti tersimpan -> galat (JANGAN dicoba lewat Apps Script, bisa tercatat dua kali).
Future<Map<String, dynamic>?> keuTulis(String? token, String jenis, Map<String, dynamic> isi, {String fn = 'keu_tulis'}) async {
  if (kSupabaseUrl.isEmpty || kSupabaseKunciPublik.isEmpty) return null;
  final tanda = await TandaStaf.ambil(token);
  if (tanda.isEmpty) return null;
  http.Response r;
  final jam = Stopwatch()..start();
  try {
    r = await http
        .post(Uri.parse('$kSupabaseUrl/rest/v1/rpc/$fn'),
            headers: {'apikey': kSupabaseKunciPublik, 'Content-Type': 'application/json'}, body: jsonEncode({'p_tanda': tanda, 'p_jenis': jenis, 'p_isi': isi}))
        .timeout(const Duration(seconds: 20));
  } catch (e) {
    Telemetri.catat('sb', fn, jam.elapsedMilliseconds, kode: 'E105');
    throw ApiException('Koneksi terputus saat menyimpan. Muat ulang daftar dan periksa apakah sudah tercatat sebelum mencoba lagi.', kode: 'E105', fn: fn, detail: '$e');
  }
  Telemetri.catat('sb', fn, jam.elapsedMilliseconds, kode: r.statusCode == 200 ? '' : 'HTTP${r.statusCode}');
  if (r.statusCode != 200) return null;
  final j = jsonDecode(r.body);
  if (j is Map && j['sukses'] != true) Telemetri.cadangan(fn, j['alasan']);
  if (j is! Map || j['sukses'] != true) return null;
  unawaited(Api.instance('waStafKeuAntreanProses', [token]).then((_) => null, onError: (_) => null));
  return Map<String, dynamic>.from(j);
}

/// Tahap 3/4: penulisan staf lewat Supabase (fn = nl_staf_input, ah_staf_pindai, ah_staf_catat, ...).
/// null = Supabase menolak dengan aman ({lama} / galat server, tidak ada yang tersimpan) -> pakai Apps Script.
/// Koneksi putus setelah terkirim -> galat (JANGAN diulang lewat Apps Script, bisa tercatat dua kali).
Future<Map<String, dynamic>?> rpcTulisStaf(String? token, String fn, Map<String, dynamic> args) async {
  if (kSupabaseUrl.isEmpty || kSupabaseKunciPublik.isEmpty) return null;
  final tanda = await TandaStaf.ambil(token);
  if (tanda.isEmpty) return null;
  http.Response r;
  final jam = Stopwatch()..start();
  try {
    r = await http
        .post(Uri.parse('$kSupabaseUrl/rest/v1/rpc/$fn'), headers: {'apikey': kSupabaseKunciPublik, 'Content-Type': 'application/json'}, body: jsonEncode({'p_tanda': tanda, ...args}))
        .timeout(const Duration(seconds: 20));
  } catch (e) {
    Telemetri.catat('sb', fn, jam.elapsedMilliseconds, kode: 'E105');
    throw ApiException('Koneksi terputus saat menyimpan. Muat ulang lalu periksa apakah sudah tersimpan sebelum mencoba lagi.', kode: 'E105', fn: fn, detail: '$e');
  }
  Telemetri.catat('sb', fn, jam.elapsedMilliseconds, kode: r.statusCode == 200 ? '' : 'HTTP${r.statusCode}');
  if (r.statusCode != 200) return null;
  final j = jsonDecode(r.body);
  if (j is Map && j['lama'] == true) Telemetri.cadangan(fn, j['alasan']);
  if (j is! Map || j['lama'] == true) return null;
  return Map<String, dynamic>.from(j);
}

/// Tahap 3: input nilai UTS/UAS (nl_staf_input -> bl_antrean -> tab NILAI). null -> Apps Script.
Future<Map<String, dynamic>?> keuTulisNilai(String? token, Map<String, dynamic> isi) async {
  final j = await rpcTulisStaf(token, 'nl_staf_input', {'p_d': isi});
  return j != null && j['sukses'] == true ? j : null;
}

/// v1.107.0 (K4): ringkasan, daftar transaksi & buku kas dari salinan Supabase; null -> Apps Script.
Future<Map<String, dynamic>?> keuBaca(String? token, String fn, Map<String, dynamic> args) async {
  final tanda = await TandaStaf.ambil(token);
  if (tanda.isEmpty) return null;
  return rpcBelajar(fn, {'p_tanda': tanda, ...args});
}

/// v1.180.0: rekap kelas / leger rombel dari salinan Supabase. Pada pembukaan pertama layar (zona cache Muatan) salinan
/// yang sudah basi boleh tampil dulu (`basi: true`); Muatan lalu mengambil yang terbaru di belakang layar.
/// null -> Apps Script.
Future<Map<String, dynamic>?> nilaiSalinan(String? token, String fn, Map<String, dynamic> q, {bool bolehBasi = true}) async {
  final pakai = Zone.current[Api.zonaPakai];
  final basi = bolehBasi && Zone.current[Api.zonaMode] == 'cache' && pakai is List;
  final d = await keuBaca(token, fn, {
    'p_q': {...q, if (basi) 'basi': true}
  });
  if (d?['basi'] == true) {
    if (!basi) return null;
    pakai.add(fn);
  }
  return d;
}

/// Panggil RPC Supabase tanpa tanda (mis. login siswa); null bila gagal atau `{lama: true}`.
Future<Map<String, dynamic>?> rpcTanpaTanda(String fn, Map<String, dynamic> args) async {
  if (kSupabaseUrl.isEmpty || kSupabaseKunciPublik.isEmpty) return null;
  final jam = Stopwatch()..start();
  try {
    final r = await http
        .post(Uri.parse('$kSupabaseUrl/rest/v1/rpc/$fn'), headers: {'apikey': kSupabaseKunciPublik, 'Content-Type': 'application/json'}, body: jsonEncode(args))
        .timeout(const Duration(seconds: 15));
    Telemetri.catat('sb', fn, jam.elapsedMilliseconds, kode: r.statusCode == 200 ? '' : 'HTTP${r.statusCode}');
    if (r.statusCode != 200) return null;
    final j = jsonDecode(r.body);
    if (j is Map && j['lama'] == true) Telemetri.cadangan(fn, j['alasan']);
    if (j is! Map || j['lama'] == true) return null;
    return Map<String, dynamic>.from(j);
  } catch (_) {
    Telemetri.catat('sb', fn, jam.elapsedMilliseconds, kode: 'galat');
    return null;
  }
}

/// Baca dari Supabase (mis. draf); null bila gagal atau `{lama: true}`.
Future<Map<String, dynamic>?> rpcBelajar(String fn, Map<String, dynamic> args) async {
  if (kSupabaseUrl.isEmpty || kSupabaseKunciPublik.isEmpty || teks(args['p_tanda']).isEmpty) return null;
  final jam = Stopwatch()..start();
  try {
    final r = await http
        .post(Uri.parse('$kSupabaseUrl/rest/v1/rpc/$fn'), headers: {'apikey': kSupabaseKunciPublik, 'Content-Type': 'application/json'}, body: jsonEncode(args))
        .timeout(const Duration(seconds: 15));
    Telemetri.catat('sb', fn, jam.elapsedMilliseconds, kode: r.statusCode == 200 ? '' : 'HTTP${r.statusCode}');
    if (r.statusCode != 200) return null;
    final j = jsonDecode(r.body);
    if (j is Map && j['lama'] == true) Telemetri.cadangan(fn, j['alasan']);
    if (j is! Map || j['lama'] == true) return null;
    return Map<String, dynamic>.from(j);
  } catch (_) {
    Telemetri.catat('sb', fn, jam.elapsedMilliseconds, kode: 'galat');
    return null;
  }
}

/// Riwayat jawaban siswa satu mapel: Supabase bila sah, selain itu Apps Script (jalur lama).
Future<dynamic> ambilRiwayatSiswa(String idMapel, String tanda, Future<dynamic> Function() jalurLama) async => (await RiwayatBelajar.instance.ambil(idMapel, tanda)) ?? await jalurLama();

/// True bila PASTI tidak ada yang baru: setiap penanda dikenal (> 0), titik sejak dikenal (> 0),
/// dan penanda lebih lama dari titik sejaknya (sama dengan jalur cepat server kcpTakAdaBaru_).
bool takAdaBaru(Map<String, int> penanda, Map<String, int> syarat) {
  if (syarat.isEmpty) return false;
  for (final e in syarat.entries) {
    final p = penanda[e.key] ?? 0;
    if (p <= 0 || e.value <= 0 || p >= e.value) return false;
  }
  return true;
}

/// v1.112.0: profil staf dari salinan Supabase (staf_profil, ditulis Apps Script sesudah waStafProfil / waStafProfilAkun).
/// jenis 'utama' (profil & menu, bukan mode Tutor) atau 'akun' (email, HP, foto). Null bila tidak ada/basi/gagal -> Apps Script.
Future<Map<String, dynamic>?> profilStafSb(String? token, String jenis) async {
  final r = await keuBaca(token, 'staf_profil_baca', {'p_jenis': jenis});
  final d = r?['data'];
  return d is Map ? Map<String, dynamic>.from(d) : null;
}

/// v1.113.0: hasil layar staf yang lambat (masa ujian) yang disimpan bersama di Supabase (staf_simpan).
/// Kunci = argumen sesudah token, sama dengan Apps Script. Null bila tidak ada/basi/tidak berhak/gagal -> Apps Script.
Future<({dynamic data, int umurMs})?> stafSimpan(String? token, String fn, List<Object?> args, {int maksUmurMs = 0}) async {
  final r = await keuBaca(token, 'staf_simpan_baca', {'p_fn': fn, 'p_kunci': args.map((x) => x == null ? '' : '$x').join('|')});
  if (r == null || r['data'] == null) return null;
  final umur = (r['umurMs'] is num) ? (r['umurMs'] as num).toInt() : 0;
  if (maksUmurMs > 0 && umur > maksUmurMs) return null;
  return (data: r['data'], umurMs: umur);
}

/// Teks "N menit lalu" untuk umur simpanan.
String umurSimpanTeks(int ms) {
  final m = (ms / 60000).floor();
  return m < 1
      ? 'baru saja'
      : m < 60
          ? '$m menit lalu'
          : '${(m / 60).floor()} jam lalu';
}
