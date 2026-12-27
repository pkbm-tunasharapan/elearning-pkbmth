import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../api.dart';
import '../penanda.dart';
import '../pengguna/lihat_sebagai.dart';

/// Sesi siswa (login nama + kata sandi TH-ddmmyyyy). Terpisah dari sesi staf.
class SesiSiswa extends ChangeNotifier {
  SesiSiswa._();
  static final SesiSiswa instance = SesiSiswa._();

  static const _kunci = 'siswaSesi';

  Map<String, dynamic> data = {};
  bool siap = false;

  bool get masuk => teks(data['nama']).isNotEmpty && teks(data['idRombel']).isNotEmpty;
  String get nama => teks(data['nama']);
  String get idRombel => teks(data['idRombel']);
  String get namaRombel => teks(data['namaRombel']);
  String get token => teks(data['sesi']);
  List<Map<String, dynamic>> get mapel => daftar(data['daftarMapel']).map(peta).toList();

  /// v1.39.0: status PIN dari server {ada, perlu, wajib, reset, tenggat, sisaHari}.
  Map<String, dynamic> get pin => peta(data['pin']);
  bool get punyaPin => pin['ada'] == true;
  bool get wajibPin => pin['wajib'] == true;

  /// Membuat / mengganti PIN. Mengembalikan pesan galat, atau null bila berhasil.
  Future<String?> buatPin(String pinBaru, String pinLama) async {
    final r = peta(await Api.instance('waSiswaPinBuat', [token, pinBaru, pinLama]));
    if (r['sukses'] != true) return teks(r['pesan'], 'PIN belum tersimpan. Coba lagi.');
    data = {...data, 'pin': peta(r['pin'])};
    final sp = await SharedPreferences.getInstance();
    await sp.setString(_kunci, jsonEncode(data));
    notifyListeners();
    return null;
  }

  /// v1.114.0: status email akun {ada, perlu, wajib, sisaHari, emailMasked}. Diperiksa saat aplikasi dibuka / masuk
  /// (bukan di tengah pemakaian, agar layar wajib email tidak muncul saat ujian berjalan). Bila email sudah ada,
  /// tidak diperiksa lagi.
  Map<String, dynamic> email = {};
  bool get wajibEmail => email['wajib'] == true;
  bool get perluEmail => email['perlu'] == true;
  bool _cekEmail = false;

  String get _kunciEmail => 'siswaEmail|$idRombel|${nama.toLowerCase()}';

  Future<void> cekEmail() async {
    if (_cekEmail || !masuk || ModeLihat.instance.aktif) return;
    _cekEmail = true;
    try {
      final sp = await SharedPreferences.getInstance();
      final simpan = sp.getString(_kunciEmail);
      if (simpan != null) {
        final lama = peta(jsonDecode(simpan));
        if (lama['ada'] == true) {
          email = lama;
          return;
        }
      }
      if (token.isEmpty) await _ambilTokenAps();
      if (token.isEmpty) return;
      final r = peta(await Api.instance('waSiswaEmailStatus', [token]));
      if (r.isEmpty || !masuk) return;
      email = r;
      await sp.setString(_kunciEmail, jsonEncode(r));
      notifyListeners();
    } catch (_) {
    } finally {
      _cekEmail = false;
    }
  }

  /// Dipanggil setelah email diverifikasi OTP.
  Future<void> emailTerverifikasi(Map<String, dynamic> r) async {
    email = {...r, 'ada': true, 'perlu': false, 'wajib': false};
    final sp = await SharedPreferences.getInstance();
    await sp.setString(_kunciEmail, jsonEncode(email));
    notifyListeners();
  }

  /// Kode akses ujian disimpan di HP agar tidak perlu diketik ulang tiap ujian.
  String kodeAkses = '';

  /// v1.179.0: sesi tersimpan langsung dipakai (dulu layar pembuka menunggu waPulihSesiSiswa +-8 detik); data sesi
  /// diperbarui dari Supabase dan token Apps Script diperpanjang di belakang layar.
  Future<void> muat() async {
    Api.instance.siapkanArgs = _siapkanArgs;
    Api.instance.pulihkanArgs = _pulihkanArgs;
    Api.instance.tandaSiswa = () => {'s': token, 't': teks(data['tandaBelajar'])};
    try {
      final sp = await SharedPreferences.getInstance();
      kodeAkses = sp.getString('siswaKode') ?? '';
      _apsMs = sp.getInt(_kunciAps) ?? 0;
      final mentah = sp.getString(_kunci);
      if (mentah != null) data = peta(jsonDecode(mentah));
    } finally {
      siap = true;
      notifyListeners();
    }
    if (masuk) unawaited(_perbaruiSaatBuka());
  }

  Future<void> _perbaruiSaatBuka() async {
    if (ModeLihat.instance.aktif) return;
    _terakhirSegar = DateTime.now();
    final perlu = token.isEmpty || _umurToken >= _tokenPerpanjang;
    final aps = perlu ? _perpanjang() : Future<void>.value();
    await _segarkanSb(lewati: () => perlu && _perpanjangJalan == null);   // token selesai lebih dulu = datanya lebih baru
    await aps;
    await cekEmail();   // v1.114.0
  }

  DateTime? _terakhirSegar;

  // ---------- token sesi Apps Script (berlaku 6 jam sejak terakhir diperpanjang) ----------
  static const _kunciAps = 'siswaPulihAps';
  static const _tokenPerpanjang = 4 * 3600000, _tokenHabis = 6 * 3600000 - 5 * 60000;
  static const _tanpaPulih = {'waPulihSesiSiswa', 'waSesiDariTanda', 'waKeluarSiswa', 'waLogin'};
  int _apsMs = 0;
  final Set<String> _tokenLama = {};
  Future<void>? _perpanjangJalan;
  DateTime? _perpanjangTerakhir;

  /// Umur token (ms). Jam HP yang mundur dianggap habis agar token diperiksa ulang.
  int get _umurToken {
    final u = DateTime.now().millisecondsSinceEpoch - _apsMs;
    return u < 0 ? _tokenHabis : u;
  }

  /// Penanda akun yang sedang masuk (tetap sama walau token diperbarui).
  String get akun => '$idRombel|$nama';

  Future<void> _catatAps(SharedPreferences sp) async {
    _apsMs = DateTime.now().millisecondsSinceEpoch;
    await sp.setInt(_kunciAps, _apsMs);
  }

  Future<void> _pasangData(Map<String, dynamic> d) async {
    final lama = token;
    data = d;
    if (lama.isNotEmpty && lama != token) _tokenLama.add(lama);
    final sp = await SharedPreferences.getInstance();
    await sp.setString(_kunci, jsonEncode(d));
    notifyListeners();
  }

  /// Data sesi & daftar mapel dari Supabase; false bila tidak tersedia.
  Future<bool> _segarkanSb({bool Function()? lewati}) async {
    final awal = akun;
    final sb = await rpcBelajar('br_sesi_pulih', {'p_tanda': teks(data['tandaBelajar']), 'p_nama': nama});
    if (sb == null || sb['sukses'] != true) return false;
    if (!masuk || awal != akun || ModeLihat.instance.aktif || (lewati?.call() ?? false)) return true;
    // Salinan bisa berumur beberapa jam: PIN yang baru dibuat di HP ini jangan dianggap belum ada (kecuali direset admin).
    final pinSb = peta(sb['pin']);
    if (punyaPin && pinSb['ada'] != true && pinSb['reset'] != true) sb.remove('pin');
    await _pasangData({...data, ...sb});
    return true;
  }

  /// Perpanjang / terbitkan ulang token Apps Script. Panggilan bersamaan memakai satu permintaan yang sama.
  Future<void> _perpanjang() => _perpanjangJalan ??= _perpanjang0().whenComplete(() {
        _perpanjangJalan = null;
        _perpanjangTerakhir = DateTime.now();
      });

  Future<void> _perpanjang0() async {
    final awal = akun;
    bool berubah() => !masuk || awal != akun || ModeLihat.instance.aktif;
    try {
      final sp = await SharedPreferences.getInstance();
      final kunci = sp.getString('bc_kunci') ?? '';
      if (token.isEmpty) await _ambilTokenAps();   // login lewat Supabase: token Apps Script belum ada
      if (berubah()) return;
      final r = peta(await Api.instance('waPulihSesiSiswa', [token, kunci]));
      if (berubah()) return;
      if (r['sukses'] == true && teks(r['nama']).isNotEmpty) {
        await _pasangData(r);
        await _catatAps(sp);
      } else {
        await _ambilTokenAps(ganti: true);   // token habis dan perangkat tanpa kunci notifikasi: tukar tanda belajar
      }
    } catch (_) {}
  }

  static List<dynamic> _tukar(List<dynamic> args, int i, String baru) => [...args]..[i] = baru;

  int _posisiToken(List<dynamic> args) {
    final i = args.indexWhere((a) => a is String && a.isNotEmpty && (a == token || _tokenLama.contains(a)));
    return i >= 0 ? i : (args.isNotEmpty && args.first == '' && teks(data['tandaBelajar']).isNotEmpty ? 0 : -1);
  }

  Future<List<dynamic>> _siapkanArgs(String fn, List<dynamic> args) async {
    if (!masuk || ModeLihat.instance.aktif || _tanpaPulih.contains(fn)) return args;
    final i = _posisiToken(args);
    if (i < 0) return args;
    if (token.isNotEmpty && _umurToken >= _tokenHabis) {
      final t = _perpanjangTerakhir;   // gagal barusan (mis. tanpa sinyal): jangan menunggu lagi di setiap panggilan
      if (_perpanjangJalan != null || t == null || DateTime.now().difference(t) > const Duration(minutes: 1)) await _perpanjang();
    }
    return token.isEmpty || args[i] == token ? args : _tukar(args, i, token);
  }

  Future<List<dynamic>?> _pulihkanArgs(String fn, List<dynamic> args) async {
    if (!masuk || ModeLihat.instance.aktif || _tanpaPulih.contains(fn)) return null;
    final i = _posisiToken(args);
    if (i < 0) {
      // v1.194.0: tanda masuk ada di luar args; perbarui lalu kirim ulang permintaan yang sama
      if (!Api.fnTandaSiswa.contains(fn)) return null;
      final lama = '$token|${teks(data['tandaBelajar'])}';
      await _perpanjang();
      return !masuk || lama == '$token|${teks(data['tandaBelajar'])}' ? null : args;
    }
    if (args[i] == token) await _perpanjang();
    return !masuk || token.isEmpty || args[i] == token ? null : _tukar(args, i, token);
  }

  /// v1.38.7: perbarui sesi & daftar mapel dari server. Dipanggil setiap kembali ke depan (maks. sekali per 10 menit
  /// kecuali [paksa]). Bila token sesi 6 jam sudah habis, kunci perangkat jangka panjang (bc_kunci, dari pendaftaran
  /// notifikasi) atau tanda belajar dipakai untuk menerbitkan token baru tanpa login ulang.
  Future<void> segarkan({bool paksa = false}) async {
    if (!masuk || ModeLihat.instance.aktif) return;   // v1.81.0: sesi mode lihat tidak diperbarui/disimpan
    final kini = DateTime.now();
    if (!paksa && _terakhirSegar != null && kini.difference(_terakhirSegar!) < const Duration(minutes: 10)) return;
    _terakhirSegar = kini;
    // v1.92.8: data sesi dari Supabase; token Apps Script tetap diperpanjang lewat waPulihSesiSiswa tiap 4 jam
    try {
      if (!paksa && token.isNotEmpty && _umurToken < _tokenPerpanjang && await _segarkanSb()) return;
    } catch (_) {}
    await _perpanjang();
  }

  Future<void>? _ambilTokenJalan;

  /// Tukar tanda belajar dengan token sesi Apps Script (dipakai menu yang masih di Apps Script).
  Future<void> _ambilTokenAps({bool ganti = false}) async {
    if (!masuk || (token.isNotEmpty && !ganti) || teks(data['tandaBelajar']).isEmpty) return;
    await (_ambilTokenJalan ??= _ambilTokenAps0().whenComplete(() => _ambilTokenJalan = null));
  }

  Future<void> _ambilTokenAps0() async {
    final awal = akun;
    try {
      final r = peta(await Api.instance('waSesiDariTanda', [teks(data['tandaBelajar'])]));
      if (r['sukses'] == true && teks(r['sesi']).isNotEmpty && masuk && awal == akun && !ModeLihat.instance.aktif) {
        await _pasangData({...data, 'sesi': teks(r['sesi'])});
        await _catatAps(await SharedPreferences.getInstance());
      }
    } catch (_) {}
  }

  /// v1.40.2: saran nama dari server bila nama salah ketik tetapi tanggal lahir cocok ("Maksud Anda: ...?").
  String saranNama = '';

  /// v1.123.0: pendaftaran mandiri belum disetujui / ditolak (login ditolak dengan pemberitahuan khusus).
  bool belumAktif = false;

  /// Mengembalikan pesan galat, atau null bila berhasil.
  Future<String?> masukSiswa(String nama, String kataSandi) async {
    saranNama = '';
    belumAktif = false;
    // Login di Supabase (cepat untuk ratusan siswa serentak). Hanya jalur berhasil; selain itu waLogin seperti biasa.
    final sb = await rpcTanpaTanda('siswa_masuk', {'p_nama': nama.trim(), 'p_sandi': kataSandi.trim().toUpperCase()});
    if (sb != null && sb['sukses'] == true && teks(sb['tandaBelajar']).isNotEmpty) {
      data = sb;
      final sp = await SharedPreferences.getInstance();
      await sp.setString(_kunci, jsonEncode(sb));
      await _catatAps(sp);
      notifyListeners();
      // token Apps Script (menu yang belum pindah) diambil di latar belakang, tersebar 0-60 detik agar login
      // serentak tidak menumpuk di Apps Script
      unawaited(Future<void>.delayed(Duration(milliseconds: Random().nextInt(60000)), _ambilTokenAps));
      unawaited(cekEmail());   // v1.114.0
      return null;
    }
    final r = peta(await Api.instance('waLogin', [nama.trim(), kataSandi.trim().toUpperCase()]));
    if (r['sukses'] != true) {
      belumAktif = r['menunggu'] == true;
      saranNama = teks(r['saran']);
      return teks(r['pesan'], 'Nama atau kata sandi tidak cocok.');
    }
    data = r;
    final sp = await SharedPreferences.getInstance();
    await sp.setString(_kunci, jsonEncode(r));
    await _catatAps(sp);   // token baru: perpanjangan berikutnya 4 jam lagi
    notifyListeners();
    unawaited(cekEmail());   // v1.114.0
    return null;
  }

  Future<void> simpanKode(String k) async {
    kodeAkses = k.trim().toUpperCase();
    final sp = await SharedPreferences.getInstance();
    await sp.setString('siswaKode', kodeAkses);
  }

  /// v1.81.0: ganti sesi siswa di memori saja (mode Lihat sebagai), tanpa menyimpan ke HP.
  void gantiSementara(Map<String, dynamic> d) {
    data = d;
    notifyListeners();
  }

  Future<void> keluar() async {
    if (ModeLihat.instance.aktif) {   // v1.81.0: "Keluar" saat mode lihat = kembali ke akun Admin
      await ModeLihat.instance.akhiri();
      return;
    }
    final t = token;
    Api.instance.bersihkanCache();   // v1.65.0
    data = {};
    email = {};
    _tokenLama.clear();
    final sp = await SharedPreferences.getInstance();
    await sp.remove(_kunci);
    notifyListeners();
    if (t.isNotEmpty) {
      try {
        await Api.instance('waKeluarSiswa', [t]);
      } catch (_) {}
    }
  }
}
