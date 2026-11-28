import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter/foundation.dart' show kIsWeb, defaultTargetPlatform, TargetPlatform;
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../absensi/umum.dart' show lokasiAkurat;
import '../api.dart';
import '../config.dart';
import '../widgets.dart';
import 'sesi_siswa.dart';

/// v1.97.0: BUKTI KEHADIRAN untuk Dinas - selfie (kamera depan), lokasi GPS, dan info perangkat
/// dikirim sebelum absensi sesi tercatat (mulai Semester 2 / tanggal yang diatur server).
/// Selfie cukup sekali per hari (dipakai ulang bila belum 3 jam); GPS & perangkat direkam setiap absensi.

/// ID instalasi aplikasi (acak, tetap di HP ini) untuk mendeteksi satu HP dipakai beberapa siswa.
Future<String> idInstalasi() async {
  final sp = await SharedPreferences.getInstance();
  var id = sp.getString('id_instalasi') ?? '';
  if (id.isEmpty) {
    final r = math.Random.secure();
    id = List.generate(16, (_) => r.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
    await sp.setString('id_instalasi', id);
  }
  return id;
}

/// Info perangkat: model, OS, versi aplikasi, ID instalasi, platform.
Future<Map<String, dynamic>> infoPerangkat() async {
  final o = <String, dynamic>{'versi': kVersi, 'idInstalasi': await idInstalasi()};
  try {
    final di = DeviceInfoPlugin();
    if (kIsWeb) {
      final w = await di.webBrowserInfo;
      o['model'] = '${w.browserName.name} (web)';
      o['os'] = w.platform ?? '';
      o['platform'] = 'web';
    } else if (defaultTargetPlatform == TargetPlatform.android) {
      final a = await di.androidInfo;
      o['model'] = '${a.manufacturer} ${a.model}';
      o['os'] = 'Android ${a.version.release} (SDK ${a.version.sdkInt})';
      o['platform'] = 'android';
    } else if (defaultTargetPlatform == TargetPlatform.iOS) {
      final i = await di.iosInfo;
      o['model'] = i.utsname.machine;
      o['os'] = '${i.systemName} ${i.systemVersion}';
      o['platform'] = 'ios';
    }
  } catch (_) {}
  return o;
}

/// Gambar kecil (lebar [lebar] px, PNG) dari foto, base64 - untuk daftar rekap staf.
Future<String> fotoKecil(Uint8List b, {int lebar = 96}) async {
  try {
    final codec = await ui.instantiateImageCodec(b, targetWidth: lebar);
    final img = (await codec.getNextFrame()).image;
    final bd = await img.toByteData(format: ui.ImageByteFormat.png);
    return bd == null ? '' : base64Encode(bd.buffer.asUint8List());
  } catch (_) {
    return '';
  }
}

/// Kirim bukti kehadiran sebelum absensi. true = boleh lanjut mencatat absensi.
Future<bool> kirimBuktiHadir(BuildContext context, {required String idMapel, required String idItem, String mapel = '', String sesi = ''}) async {
  final s = SesiSiswa.instance;
  Map<String, dynamic> cek;
  try {
    cek = peta(await Api.instance('waSiswaBuktiCek', [s.token], const Duration(seconds: 40)));
  } on ApiException catch (e) {
    if (context.mounted) kabar(context, e.ramah, galat: true);
    return false;
  }
  if (cek['aktif'] != true) return true;   // belum berlaku (sebelum Semester 2)
  if (!context.mounted) return false;
  final perluFoto = cek['perluFoto'] == true;
  final setuju = await konfirmasi(
      context,
      'Bukti kehadiran',
      'Untuk pembuktian kehadiran ke Dinas Pendidikan, aplikasi ${perluFoto ? 'mengambil foto wajah Anda (selfie), ' : ''}'
          'membaca lokasi GPS, dan mencatat info perangkat Anda. Data hanya dapat dilihat pihak lembaga yang berwenang dan dihapus setelah 1 tahun ajaran.'
          '${perluFoto ? '\n\nPastikan wajah terlihat jelas dan tidak memakai masker.' : '\n\nFoto selfie hari ini masih berlaku, cukup lokasi.'}',
      ya: perluFoto ? 'Ambil selfie' : 'Lanjut');
  if (!setuju || !context.mounted) return false;
  String? foto, thumb;
  if (perluFoto) {
    final f = await ImagePicker().pickImage(source: ImageSource.camera, preferredCameraDevice: CameraDevice.front, maxWidth: 480, maxHeight: 640, imageQuality: 60);
    if (f == null) {
      if (context.mounted) kabar(context, 'Absensi membutuhkan foto selfie.', galat: true);
      return false;
    }
    final b = await f.readAsBytes();
    foto = base64Encode(b);
    thumb = await fotoKecil(b);
  }
  if (!context.mounted) return false;
  final info = ValueNotifier<String>('Membaca lokasi GPS...');
  showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => PopScope(
      canPop: false,
      child: AlertDialog(
        content: ValueListenableBuilder<String>(
          valueListenable: info,
          builder: (_, t, __) => Row(children: [const CircularProgressIndicator(), const SizedBox(width: 16), Expanded(child: Text(t))]),
        ),
      ),
    ),
  );
  String? gagal;
  try {
    final pos = await lokasiAkurat(info: (t) => info.value = t, cukup: 30);
    info.value = 'Mengirim bukti kehadiran...';
    final pr = await infoPerangkat();
    await Api.instance('waSiswaBuktiHadir', [
      s.token,
      {
        'idMapel': idMapel, 'idItem': idItem, 'mapel': mapel, 'sesi': sesi,
        if (foto != null) 'foto': foto, if (thumb != null) 'thumb': thumb,
        'lat': pos.latitude, 'lng': pos.longitude, 'akurasi': pos.accuracy, ...pr,
      }
    ], const Duration(minutes: 2));
  } on ApiException catch (e) {
    gagal = e.ramah;
  } catch (e) {
    gagal = '$e';
  }
  if (context.mounted) Navigator.of(context, rootNavigator: true).pop();
  if (gagal != null) {
    if (context.mounted) kabar(context, gagal, galat: true);
    return false;
  }
  return true;
}
