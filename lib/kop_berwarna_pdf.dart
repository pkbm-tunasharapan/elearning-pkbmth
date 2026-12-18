import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

import 'package:syncfusion_flutter_pdf/pdf.dart';

/// v1.159.2: SATU pola kop surat BERWARNA untuk semua dokumen ber-kop warna (Surat Keterangan Sekolah,
/// Surat Keterangan Diterima, dan kop warna berikutnya). Kop hitam-putih (kwitansi, rapor, kartu ujian, dst.) tidak memakai ini.
///
/// Pola: logo berwarna di kiri (±70% tinggi blok tulisan, rasio asli, ditengahkan tegak) | garis tegak biru |
/// "PUSAT KEGIATAN BELAJAR MASYARAKAT (PKBM)" biru, nama lembaga jingga, lalu baris keterangan abu-abu dari
/// PENGATURAN > KOP KWITANSI. Baris yang terlalu panjang dipotong di batas koma / "•", bukan di tengah frasa.
/// Logo bawaan: assets/logo_kop_warna.png (dipakai bila PENGATURAN 'LOGO KOP' kosong).
const String kAsetLogoKopWarna = 'assets/logo_kop_warna.png';

/// Pecah satu baris keterangan kop agar setiap potongan [muat]; batas potong hanya setelah koma atau sebelum "•".
List<String> pecahBarisKop(String b, bool Function(String) muat) {
  String rapi(String t) => t.trim().replaceFirst(RegExp(r'\s*•$'), '').trim();
  if (muat(b.trim())) return [b.trim()];
  final seg = RegExp(r'[^,•]+,?|•').allMatches(b).map((m) => m.group(0)!).toList();
  final hasil = <String>[];
  var cur = '';
  for (final sg in seg) {
    final coba = cur + sg;
    if (rapi(cur).isNotEmpty && sg != '•' && !muat(rapi(coba))) {
      hasil.add(rapi(cur));
      cur = sg.trimLeft();
    } else {
      cur = coba;
    }
  }
  if (rapi(cur).isNotEmpty) hasil.add(rapi(cur));
  return hasil;
}

/// Gambar kop berwarna di [g]; kembalikan koordinat y bawah kop (termasuk garis biru).
double gambarKopBerwarna(PdfGraphics g,
    {required double lebar, required String namaPendek, List<String> baris = const [], Uint8List? logo, double kiri = 62, double atas = 36, double kanan = 40}) {
  PdfFont f(double s, {bool b = false}) => PdfStandardFont(PdfFontFamily.helvetica, s, multiStyle: [b ? PdfFontStyle.bold : PdfFontStyle.regular]);
  final biru = PdfSolidBrush(PdfColor(31, 84, 166));
  final jingga = PdfSolidBrush(PdfColor(232, 128, 36));
  final abu = PdfSolidBrush(PdfColor(60, 60, 60));
  final kiriFmt = PdfStringFormat(alignment: PdfTextAlignment.left, lineAlignment: PdfVerticalAlignment.top, wordWrap: PdfWordWrapType.word, lineSpacing: 2.5);
  final fJudul = f(13.5, b: true), fNama = f(18, b: true), fBaris = f(8.6);
  const judul = 'PUSAT KEGIATAN BELAJAR MASYARAKAT (PKBM)';
  final nama = namaPendek.toUpperCase();
  final barisAsli = baris.map((e) => e.trim()).where((e) => e.isNotEmpty).toList();

  double ukur(String t, PdfFont ft, double w) => ft.measureString(t, layoutArea: Size(w, 0), format: kiriFmt).height;
  List<String> barisUntuk(double wT) => [for (final b in barisAsli) ...pecahBarisKop(b, (t) => fBaris.measureString(t).width <= wT - 4)];
  double tinggiTeks(double xT) {
    final wT = lebar - xT - kanan;
    var h = ukur(judul, fJudul, wT) + ukur(nama, fNama, wT) - 1;
    for (final b in barisUntuk(wT)) {
      h += ukur(b, fBaris, wT);
    }
    return h;
  }

  double tulis(String t, PdfFont ft, double x, double y, double w, PdfBrush br) {
    final h = ft.measureString(t, layoutArea: Size(w, 0), format: kiriFmt).height;
    g.drawString(t, ft, brush: br, bounds: Rect.fromLTWH(x, y, w, h + 2), format: kiriFmt);
    return h;
  }

  PdfBitmap? bm;
  if (logo != null) {
    try {
      bm = PdfBitmap(logo);
    } catch (_) {}
  }
  final rasio = bm == null || bm.height == 0 ? 1.0 : bm.width / bm.height;
  // lebar teks bergantung lebar logo -> beberapa putaran sampai stabil; logo ±70% tinggi tulisan (56–82 pt)
  var tLogo = 70.0, hTeks = 0.0;
  for (var i = 0; i < 3; i++) {
    hTeks = tinggiTeks(kiri + tLogo * rasio + 14);
    tLogo = (hTeks * 0.7).clamp(56.0, 82.0).toDouble();
  }
  final lLogo = bm == null ? 70.0 : tLogo * rasio;
  final yLogo = atas - 1 + math.max(0.0, (hTeks - tLogo) / 2);
  if (bm != null) {
    try {
      g.drawImage(bm, Rect.fromLTWH(kiri, yLogo, lLogo, tLogo));
    } catch (_) {}
  }
  final xT = kiri + lLogo + 14;
  final wT = lebar - xT - kanan;
  var yk = atas - 2;
  yk += tulis(judul, fJudul, xT + 7, yk, wT, biru);
  yk += tulis(nama, fNama, xT + 7, yk - 1, wT, jingga) - 1;
  for (final b in barisUntuk(wT)) {
    yk += tulis(b, fBaris, xT + 7, yk, wT, abu);
  }
  final yBawah = math.max(yLogo + (bm == null ? 0 : tLogo), yk + 2);
  g.drawRectangle(brush: biru, bounds: Rect.fromLTWH(xT, atas - 1, 3, yBawah - atas + 1));
  return yBawah;
}
