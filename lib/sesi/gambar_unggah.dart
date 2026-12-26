import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:http/http.dart' as http;
import 'package:image/image.dart' as img;

import '../api.dart' show teks, peta, daftar;
import '../config.dart';
import 'isi_sesi.dart';

/// Gambar unggahan ditulis di isi sesi sebagai "u:<id>"; berkasnya di tabel si_gambar.
bool gambarUnggahan(String gambar) => gambar.startsWith('u:');

const _lebar = 800, _tinggi = 600, _batasByte = 60 * 1024, _batasTolak = 120 * 1024;

/// Mengecilkan ke paling besar 800 x 600 (tanpa memotong) dan menyimpannya sebagai JPEG sekitar 60 KB, supaya ruang
/// penyimpanan cukup untuk semua materi. Melempar bila berkas tidak terbaca.
Future<Uint8List> kecilkanGambar(Uint8List asal) async {
  final codec = await ui.instantiateImageCodec(asal);
  final g = (await codec.getNextFrame()).image;
  final skala = [1.0, _lebar / g.width, _tinggi / g.height].reduce((a, b) => a < b ? a : b);
  final w = (g.width * skala).round().clamp(1, _lebar), h = (g.height * skala).round().clamp(1, _tinggi);
  final rekam = ui.PictureRecorder();
  final kotak = ui.Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble());
  ui.Canvas(rekam)
    ..drawRect(kotak, ui.Paint()..color = const ui.Color(0xFFFFFFFF))
    ..drawImageRect(g, ui.Rect.fromLTWH(0, 0, g.width.toDouble(), g.height.toDouble()), kotak, ui.Paint()..filterQuality = ui.FilterQuality.medium);
  final gambar = rekam.endRecording();
  final kecil = await gambar.toImage(w, h);
  final data = await kecil.toByteData(format: ui.ImageByteFormat.rawRgba);
  for (final x in [g, kecil]) {
    x.dispose();
  }
  gambar.dispose();
  codec.dispose();
  final mentah = img.Image.fromBytes(width: w, height: h, bytes: data!.buffer, numChannels: 4);
  var hasil = Uint8List(0);
  for (final mutu in const [82, 72, 62, 50, 38]) {
    hasil = img.encodeJpg(mentah, quality: mutu);
    if (hasil.length <= _batasByte) break;
  }
  if (hasil.length > _batasTolak) throw const FormatException('Gambar terlalu rumit');
  return hasil;
}

final _ingat = <String, Uint8List>{};

/// Dipakai penyunting sesudah mengunggah, supaya gambarnya langsung tampil.
void ingatGambar(String gambar, Uint8List isi) => _ingat[gambar] = isi;
Uint8List? gambarTeringat(String gambar) => _ingat[gambar];

/// Isi gambar unggahan, atau null bila tidak ada atau jaringan putus (sesi tetap berjalan tanpa gambar).
Future<Uint8List?> ambilGambar(String gambar) async {
  final ada = _ingat[gambar];
  if (ada != null) return ada;
  if (kSupabaseUrl.isEmpty || kSupabaseKunciPublik.isEmpty) return null;
  try {
    final r = await http
        .get(Uri.parse('$kSupabaseUrl/rest/v1/rpc/si_gambar_baca').replace(queryParameters: {'p_id': gambar.substring(2)}), headers: {'apikey': kSupabaseKunciPublik})
        .timeout(const Duration(seconds: 20));
    if (r.statusCode != 200) return null;
    final j = peta(jsonDecode(r.body));
    if (j['ada'] != true) return null;
    return _ingat[gambar] = base64Decode(teks(j['b64']));
  } catch (_) {
    return null;
  }
}

/// Prompt gambar untuk Gemini, disusun dari isi sesi. Kosong bila ceritanya belum ditulis.
String promptGambarSesi(Map<String, dynamic> isi, String judulMateri) {
  final m = peta(isi['masalah']);
  final cerita = daftarTeks(m['isi']).map((x) => x.trim()).where((x) => x.isNotEmpty).toList();
  if (cerita.isEmpty) return '';
  final tanya = teks(peta(isi['tebak'])['tanya']).trim();
  final kartu = [for (final t in daftar(peta(isi['jelajah'])['titik'])) teks(peta(t)['nama']).trim()].where((x) => x.isNotEmpty).join(', ');
  return 'Buatkan SATU GAMBAR ilustrasi mendatar, rasio 4:3, untuk pembuka materi "$judulMateri".\n\n'
      'Baca cerita ini, lalu gambarkan saat masalahnya muncul:\n'
      '"""\n${[teks(m['judul']).trim(), ...cerita].where((x) => x.isNotEmpty).join('\n')}\n"""\n\n'
      '${kartu.isEmpty ? '' : 'Yang akan dipelajari sesudahnya: $kartu. Ini hanya konteks supaya gambarnya sejalan; jangan digambar sebagai diagram.\n\n'}'
      'Tampilkan tokoh, tempat, dan benda yang disebut dalam cerita saja. Suasana Indonesia sehari-hari.\n\n'
      'Gaya: ilustrasi datar (flat) modern, garis bersih, warna hangat dan cerah, latar sederhana. '
      'Tokoh berpakaian sopan, wajah ramah, cocok untuk pelajar dewasa.\n\n'
      'Aturan:\n'
      '- Jangan ada tulisan, angka, huruf, logo, atau balon kata. Bila ada buku, papan, atau layar, isinya cukup garis coretan.\n'
      '- Jangan menggambarkan penyelesaian masalahnya.\n'
      '${tanya.isEmpty ? '' : '- Siswa akan menebak jawaban pertanyaan ini: "$tanya" Jangan memberi petunjuk jawabannya.\n'}'
      '- Tokoh dan benda penting berada di tengah, jangan terpotong di tepi.\n'
      '- Gambar tetap jelas saat dilihat kecil di layar HP.';
}
