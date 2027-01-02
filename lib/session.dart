import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'api.dart';
import 'penanda.dart' show profilStafSb, rpcTanpaTanda;
import 'pengguna/lihat_sebagai.dart';
import 'referral/sesi_mitra.dart';
import 'simpan_lokal.dart';
import 'siswa/sesi_siswa.dart';

/// Menyimpan token sesi staf dan profil (nama, peran, daftar mapel).
class Sesi extends ChangeNotifier {
  Sesi._();
  static final Sesi instance = Sesi._();

  static const _kunciToken = 'stafToken';
  static const _kunciProfil = 'stafProfil';   // v1.104.3: profil terakhir -> layar pembuka tidak menunggu server

  String? token;
  Map<String, dynamic> profil = {};
  bool siap = false;
  String? pesanKeluar;

  String get nama => teks(profil['nama'], '-');
  String get peran => teks(profil['peran'], '-');

  /// v1.41.0: nama peran kustom (menu Peran & Izin); kosong = peran bawaan. [peran] tetap peran dasarnya.
  String get peranKustom => teks(profil['peranKustom']);
  String get namaPeran => peranKustom.isNotEmpty ? peranKustom : peran;

  /// Izin per fitur dari server: 'tidak' | 'lihat' | 'ubah' (fitur yang tidak ada = aturan lama).
  Map<String, dynamic> get izin => peta(profil['izin']);
  bool get isAdmin => peran == 'Admin';

  /// Kepala Sekolah / Koordinator Kurikulum: melihat semua mapel tanpa mengubah.
  bool get hanyaLihat => lihatMapelIni || peran == 'Kepala Sekolah' || peran == 'Koordinator Kurikulum' || peran == 'Superadmin' || peran == 'Koordinator Unit' || isDinas;

  /// v1.73.0: tutor tatap muka membuka mapel yang bukan ampuannya (Tutor Online orang lain) -> hanya lihat.
  /// Dipasang saat membuka mapel itu dan dilepas saat kembali.
  bool lihatMapelIni = false;
  bool get isDinas => peran == 'Dinas Pendidikan';
  bool get isPimpinan => peran == 'Kepala Sekolah' || peran == 'Koordinator Kurikulum';
  bool get isTutor => peran == 'Tutor';

  /// v1.202.0: tutor yang pengunduran dirinya disetujui; server hanya melayani biodatanya.
  bool get mantan => profil['mantan'] == true;

  /// v1.203.0: kontrak kerja menunggu persetujuan; server hanya melayani kontrak dan profil.
  bool get kontrakWajib => profil['kontrakWajib'] == true;
  void aturKontrakWajib(bool v) {
    if (v == kontrakWajib || ModeLihat.instance.aktif) return;
    profil = {...profil, 'kontrakWajib': v};
    unawaited(_simpanProfil());
    notifyListeners();
  }

  /// v1.213.0: NIK dan alamat tutor belum lengkap di Data Induk.
  bool get dataDiriWajib => profil['dataDiriWajib'] == true;
  void aturDataDiriWajib(bool v) {
    if (v == dataDiriWajib || ModeLihat.instance.aktif) return;
    profil = {...profil, 'dataDiriWajib': v};
    unawaited(_simpanProfil());
    notifyListeners();
  }

  /// v1.73.0: materi, tugas, soal, kurikulum, dan jadwal ujian disusun Admin, Kepala Sekolah, Koordinator Kurikulum.
  /// Tutor (online & tatap muka) hanya melihat; Tutor Online menilai siswa unit penugasannya.
  bool get bolehSusunMateri => isAdmin || peran == 'Kepala Sekolah' || peran == 'Koordinator Kurikulum';
  bool get kontenHanyaLihat => !bolehSusunMateri;

  /// v1.200.1: media ajar (mindmap, infografis, poster, LKPD) juga dibuat tutor pengampu mapel yang sedang dibuka.
  bool get bolehMediaAjar => bolehSusunMateri || (isTutor && !lihatMapelIni);

  /// v1.73.0: tugas tambahan Tutor (mis. Koordinator Unit) -> bisa beralih ke mode Tutor.
  bool get tambahanTutor => profil['tambahanTutor'] == true;
  bool get modeTutor => profil['modeTutor'] == true;
  String get peranUtama => teks(profil['peranUtama']);
  List<Map<String, dynamic>> get mapel => daftar(profil['mapel']).map(peta).toList();

  /// Jumlah mapel berdasarkan NAMA (mapel bernama sama di beberapa rombel dihitung satu).
  int get jumlahMapel => mapel.map((m) => teks(m['namaMapel']).trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ')).where((n) => n.isNotEmpty).toSet().length;

  /// Jumlah rombel yang dicakup oleh mapel-mapel di atas.
  int get jumlahRombel => mapel.map((m) => teks(m['idRombel'], teks(m['namaRombel']))).where((n) => n.isNotEmpty).toSet().length;
  bool get masuk => token != null && profil.isNotEmpty;

  Future<void> muat() async {
    Api.instance.onKontrakBelum = () => aturKontrakWajib(true);
    Api.instance.onSesiHabis = () {
      // v1.81.0: sesi mode lihat habis -> kembali ke akun Admin (bukan keluar)
      if (ModeLihat.instance.aktif) {
        ModeLihat.instance.akhiri(pesan: 'Mode lihat sudah berakhir.');
        return;
      }
      // v1.38.7: siswa -> perbarui sesi diam-diam (kunci perangkat); staf -> masuk kembali seperti biasa
      if (SesiSiswa.instance.masuk && token == null) {
        SesiSiswa.instance.segarkan(paksa: true);
        return;
      }
      // v1.104.0: mitra promotor -> masuk lagi dengan nomor HP + PIN
      if (SesiMitra.instance.masuk && token == null) {
        SesiMitra.instance.keluar(lokal: true, pesan: 'Sesi berakhir. Silakan masuk kembali.');
        return;
      }
      keluar(lokal: true, pesan: 'Sesi berakhir. Silakan masuk kembali.');
    };
    var periksaNanti = false;
    try {
      await SimpanLokal.siapkan();
      final sp = await SharedPreferences.getInstance();
      token = sp.getString(_kunciToken);
      if (token != null) {
        // v1.104.3: profil tersimpan langsung dipakai (beranda tampil seketika); kebenarannya diperiksa di belakang.
        Map<String, dynamic> simpan = {};
        try {
          simpan = peta(jsonDecode(sp.getString(_kunciProfil) ?? '{}'));
        } catch (_) {}
        if (teks(simpan['nama']).isNotEmpty && teks(simpan['peran']).isNotEmpty) {
          profil = simpan;
          periksaNanti = true;
        } else {
          try {
            profil = peta(await Api.instance('waStafProfil', [token]));
            await _simpanProfil();
          } catch (_) {
            token = null;
            profil = {};
            await sp.remove(_kunciToken);
          }
        }
      }
    } finally {
      siap = true;
      notifyListeners();
    }
    if (periksaNanti) unawaited(_periksaProfil());
  }

  /// Profil dari server menggantikan profil tersimpan. Sesi habis -> keluar; tidak ada jaringan -> tetap pakai simpanan.
  Future<void> _periksaProfil() async {
    final t = token;
    if (t == null) return;
    try {
      // v1.112.0: salinan profil di Supabase (bukan mode Tutor); basi/tidak ada -> Apps Script seperti dulu.
      // Sesi Apps Script yang habis tetap ketahuan pada panggilan Apps Script berikutnya (beranda).
      final sb = profil['modeTutor'] == true ? null : await profilStafSb(t, 'utama');
      final p = (sb != null && teks(sb['nama']).isNotEmpty && teks(sb['peran']).isNotEmpty)
          ? sb
          : peta(await Api.instance('waStafProfil', [t]));
      if (token != t || ModeLihat.instance.aktif) return;
      if (teks(p['nama']).isEmpty) return;
      profil = p;
      await _simpanProfil();
      notifyListeners();
    } on ApiException catch (e) {
      if (e.sesiHabis && token == t) await keluar(lokal: true, pesan: 'Sesi berakhir. Silakan masuk kembali.');
    } catch (_) {}
  }

  Future<void> _simpanProfil() async {
    if (token == null || profil.isEmpty || ModeLihat.instance.aktif) return;
    try {
      final sp = await SharedPreferences.getInstance();
      await sp.setString(_kunciProfil, jsonEncode(profil));
    } catch (_) {}
  }

  /// Masuk dengan nama + kode akses. Mengembalikan pesan galat, atau null bila berhasil.
  Future<String?> masukKode(String nama, String kode) async {
    // Tahap 0 migrasi: login lewat Supabase dulu (tanda st2, diterima Apps Script); null -> jalur lama Apps Script.
    final r = await rpcTanpaTanda('staf_masuk', {'p_nama': nama.trim(), 'p_kode': kode.trim()}) ??
        peta(await Api.instance('waStafLogin', [nama.trim(), kode.trim()]));
    if (r['sukses'] != true || teks(r['token']).isEmpty) {
      return teks(r['pesan'], 'Nama atau kode akses tidak cocok.');
    }
    token = teks(r['token']);
    profil = peta(await Api.instance('waStafProfil', [token]));
    final sp = await SharedPreferences.getInstance();
    await sp.setString(_kunciToken, token!);
    await SimpanLokal.hapusSemua();   // v1.104.3: simpanan tampilan akun sebelumnya
    await _simpanProfil();
    pesanKeluar = null;
    notifyListeners();
    return null;
  }

  /// Masuk dengan tiket SSO Google (dari halaman web, diteruskan ke aplikasi lewat bmstaf://sso?tiket=...).
  Future<String?> masukSso(String tiket) async {
    final r = peta(await Api.instance('waStafMasukSso', [tiket]));
    if (r['sukses'] != true || teks(r['token']).isEmpty) {
      return teks(r['pesan'], 'Login Google gagal. Coba lagi.');
    }
    token = teks(r['token']);
    profil = peta(await Api.instance('waStafProfil', [token]));
    final sp = await SharedPreferences.getInstance();
    await sp.setString(_kunciToken, token!);
    await SimpanLokal.hapusSemua();   // v1.104.3: simpanan tampilan akun sebelumnya
    await _simpanProfil();
    pesanKeluar = null;
    notifyListeners();
    return null;
  }

  /// Masuk dengan ID token Google yang didapat langsung di aplikasi (tanpa halaman web).
  Future<String?> masukGoogle(String idToken) async {
    final r = peta(await Api.instance('waStafMasukGoogle', [idToken]));
    if (r['sukses'] != true || teks(r['token']).isEmpty) {
      return teks(r['pesan'], 'Login Google gagal. Coba lagi.');
    }
    token = teks(r['token']);
    profil = peta(await Api.instance('waStafProfil', [token]));
    final sp = await SharedPreferences.getInstance();
    await sp.setString(_kunciToken, token!);
    await SimpanLokal.hapusSemua();   // v1.104.3: simpanan tampilan akun sebelumnya
    await _simpanProfil();
    pesanKeluar = null;
    notifyListeners();
    return null;
  }

  /// v1.81.0: ganti sesi di memori saja (mode Lihat sebagai), tanpa menyimpan ke HP.
  void gantiSementara(String? tokenBaru, Map<String, dynamic> profilBaru) {
    token = tokenBaru;
    profil = profilBaru;
    notifyListeners();
  }

  Future<void> segarkanProfil() async {
    if (token == null) return;
    profil = peta(await Api.instance('waStafProfil', [token]));
    await _simpanProfil();
    notifyListeners();
  }

  Future<void> keluar({bool lokal = false, String? pesan}) async {
    if (ModeLihat.instance.aktif) {   // v1.81.0: "Keluar" saat mode lihat = kembali ke akun Admin
      await ModeLihat.instance.akhiri();
      return;
    }
    final t = token;
    Api.instance.bersihkanCache();   // v1.65.0
    token = null;
    profil = {};
    pesanKeluar = pesan;
    final sp = await SharedPreferences.getInstance();
    await sp.remove(_kunciToken);
    await sp.remove(_kunciProfil);
    await SimpanLokal.hapusSemua();
    notifyListeners();
    if (!lokal && t != null) {
      try {
        await Api.instance('waStafKeluar', [t]);
      } catch (_) {}
    }
  }
}
