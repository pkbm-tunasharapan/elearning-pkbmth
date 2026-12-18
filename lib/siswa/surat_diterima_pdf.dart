import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

import 'package:syncfusion_flutter_pdf/pdf.dart';

/// v1.99.0: PDF "Surat Keterangan Diterima" (A4) + pengolah latar transparan cap / tanda tangan.
/// v1.159.0: d['jenis'] == 'Aktif' -> "Surat Keterangan Sekolah" (benar siswa PKBM, saat ini duduk di rombel ...).
/// Murni Dart (tanpa widget) agar bisa diuji.

const _bulan = ['Januari', 'Februari', 'Maret', 'April', 'Mei', 'Juni', 'Juli', 'Agustus', 'September', 'Oktober', 'November', 'Desember'];

String tglPanjang(String iso) {
  final p = iso.split('-');
  if (p.length != 3) return iso;
  final b = int.tryParse(p[1]) ?? 0;
  return '${int.tryParse(p[2]) ?? p[2]} ${b >= 1 && b <= 12 ? _bulan[b - 1] : p[1]} ${p[0]}';
}

String _s(Object? v) => v == null ? '' : v.toString().trim();

/// "ATIN ROHYATIN, S.Pd.I." : nama kapital, gelar dibiarkan.
String namaPejabat(String n) {
  final i = n.indexOf(',');
  return i < 0 ? n.toUpperCase() : n.substring(0, i).toUpperCase() + n.substring(i);
}

String _jk(String jk) {
  final j = jk.trim().toUpperCase();
  if (j.startsWith('L')) return 'Laki - Laki';
  if (j.startsWith('P')) return 'Perempuan';
  return jk;
}

/// [d] = hasil waStafSuratDiterima: {nomor, tanggal, tempat, tahunAjaran, siswa{}, rombel{}, kop{}, kepala}.
/// [logo], [cap], [ttd] = bytes gambar (PNG/JPG); cap & ttd sebaiknya PNG latar transparan.
List<int> pdfSuratDiterima(Map<String, dynamic> d, {Uint8List? logo, Uint8List? cap, Uint8List? ttd}) {
  final doc = PdfDocument();
  doc.pageSettings.size = PdfPageSize.a4;
  doc.pageSettings.margins.all = 0;
  final g = doc.pages.add().graphics;
  final lebar = doc.pageSettings.size.width;

  PdfFont f(double s, {bool b = false}) => PdfStandardFont(PdfFontFamily.helvetica, s, multiStyle: [b ? PdfFontStyle.bold : PdfFontStyle.regular]);
  final hitam = PdfSolidBrush(PdfColor(25, 25, 25));
  final biru = PdfSolidBrush(PdfColor(31, 84, 166));
  final jingga = PdfSolidBrush(PdfColor(232, 128, 36));
  final abu = PdfSolidBrush(PdfColor(60, 60, 60));
  final kiriFmt = PdfStringFormat(alignment: PdfTextAlignment.left, lineAlignment: PdfVerticalAlignment.top, wordWrap: PdfWordWrapType.word, lineSpacing: 2.5);
  final rata = PdfStringFormat(alignment: PdfTextAlignment.justify, lineAlignment: PdfVerticalAlignment.top, wordWrap: PdfWordWrapType.word, lineSpacing: 3.5);
  final tengah = PdfStringFormat(alignment: PdfTextAlignment.center, lineAlignment: PdfVerticalAlignment.top);

  /// tulis teks terbungkus; kembalikan tinggi
  double tulis(String t, PdfFont ft, double x, double y, double w, {PdfBrush? br, PdfStringFormat? fmt}) {
    final fm = fmt ?? kiriFmt;
    final h = ft.measureString(t, layoutArea: Size(w, 0), format: fm).height;
    g.drawString(t, ft, brush: br ?? hitam, bounds: Rect.fromLTWH(x, y, w, h + 2), format: fm);
    return h;
  }

  final kop = (d['kop'] as Map?)?.cast<String, dynamic>() ?? const {};
  final siswa = (d['siswa'] as Map?)?.cast<String, dynamic>() ?? const {};
  final rombel = (d['rombel'] as Map?)?.cast<String, dynamic>() ?? const {};
  final namaLembaga = _s(kop['nama']).isEmpty ? 'PKBM Tunas Harapan' : _s(kop['nama']);
  final namaPendek = namaLembaga.replaceFirst(RegExp(r'^\s*PKBM\s+', caseSensitive: false), '');
  final namaRapi = namaLembaga.toUpperCase().startsWith('PKBM')
      ? 'PKBM ${namaPendek.split(RegExp(r'\s+')).map((w) => w.isEmpty ? w : w[0].toUpperCase() + w.substring(1).toLowerCase()).join(' ')}'
      : namaLembaga;

  // ── kop: logo kiri, garis tegak biru, teks ──
  // v1.159.1: logo berwarna, ukuran mengikuti blok tulisan kop di sebelahnya (rasio asli dijaga)
  const mx = 62.0;
  var y = 36.0;
  final fJudulKop = f(13.5, b: true), fNamaKop = f(18, b: true), fBarisKop = f(8.6);
  final barisAsli = ((kop['baris'] as List?) ?? const []).map(_s).where((e) => e.isNotEmpty).toList();
  // v1.159.1: baris kop yang terlalu panjang dipotong di batas koma (mis. "SK KEMENKUMHAM NOMOR AHU-…" turun utuh
  // ke baris berikutnya), bukan terpotong di tengah frasa
  List<String> pecahKoma(String b, double w) {
    if (fBarisKop.measureString(b).width <= w) return [b];
    final seg = b.split(RegExp(r',\s*'));
    final hasil = <String>[];
    var cur = '';
    for (final sg in seg) {
      final coba = cur.isEmpty ? sg : '$cur, $sg';
      if (cur.isNotEmpty && fBarisKop.measureString(coba).width > w) {
        hasil.add('$cur,');
        cur = sg;
      } else {
        cur = coba;
      }
    }
    if (cur.isNotEmpty) hasil.add(cur);
    return hasil;
  }

  List<String> barisUntuk(double wT) => [for (final b in barisAsli) ...pecahKoma(b, wT - 4)];
  double ukur(String t, PdfFont ft, double w) => ft.measureString(t, layoutArea: Size(w, 0), format: kiriFmt).height;
  double tinggiTeks(double xT) {
    final wT = lebar - xT - 40;
    var h = ukur('PUSAT KEGIATAN BELAJAR MASYARAKAT (PKBM)', fJudulKop, wT) + ukur(namaPendek.toUpperCase(), fNamaKop, wT) - 1;
    for (final b in barisUntuk(wT)) {
      h += ukur(b, fBarisKop, wT);
    }
    return h;
  }

  PdfBitmap? bmLogo;
  if (logo != null) {
    try {
      bmLogo = PdfBitmap(logo);
    } catch (_) {}
  }
  final rasioLogo = bmLogo == null || bmLogo.height == 0 ? 1.0 : bmLogo.width / bmLogo.height;
  // lebar teks bergantung lebar logo -> beberapa putaran sampai stabil
  // v1.159.2: logo ~70% tinggi blok tulisan (setinggi penuh terlalu dominan), di tengah secara tegak
  var tLogo = 70.0, hTeks = 0.0;
  for (var i = 0; i < 3; i++) {
    hTeks = tinggiTeks(mx + tLogo * rasioLogo + 14);
    tLogo = (hTeks * 0.7).clamp(56.0, 82.0).toDouble();
  }
  final lLogo = bmLogo == null ? 70.0 : tLogo * rasioLogo;
  final yLogo = y - 1 + math.max(0.0, (hTeks - tLogo) / 2);
  if (bmLogo != null) {
    try {
      g.drawImage(bmLogo, Rect.fromLTWH(mx, yLogo, lLogo, tLogo));
    } catch (_) {}
  }
  final xT = mx + lLogo + 14;
  final wT = lebar - xT - 40;
  var yk = y - 2;
  yk += tulis('PUSAT KEGIATAN BELAJAR MASYARAKAT (PKBM)', fJudulKop, xT + 7, yk, wT, br: biru);
  yk += tulis(namaPendek.toUpperCase(), fNamaKop, xT + 7, yk - 1, wT, br: jingga) - 1;
  for (final b in barisUntuk(wT)) {
    yk += tulis(b, fBarisKop, xT + 7, yk, wT, br: abu);
  }
  final yBawahKop = math.max(yLogo + (bmLogo == null ? 0 : tLogo), yk + 2);
  g.drawRectangle(brush: biru, bounds: Rect.fromLTWH(xT, y - 1, 3, yBawahKop - y + 1));
  y = yBawahKop + 30;

  // ── judul ──
  final aktif = _s(d['jenis']) == 'Aktif';
  const kiri = 72.0;
  final wIsi = lebar - kiri - 66;
  y += tulis(aktif ? 'SURAT KETERANGAN SEKOLAH' : 'SURAT KETERANGAN DITERIMA', f(12.5, b: true), kiri, y, wIsi, fmt: tengah);
  y += tulis('Nomor : ${_s(d['nomor'])}', f(10.5), kiri, y + 1, wIsi, fmt: tengah) + 22;

  y += tulis('Yang bertanda tangan di bawah ini, Kepala $namaRapi menerangkan bahwa:', f(10.5), kiri, y, wIsi) + 14;

  // ── identitas ──
  const xL = kiri + 24, xC = kiri + 140, xV = xC + 8;
  final wV = lebar - xV - 66;
  final ttl = [_s(siswa['tempatLahir']), if (_s(siswa['tglLahir']).isNotEmpty) tglPanjang(_s(siswa['tglLahir']))].where((e) => e.isNotEmpty).join(', ');
  final isian = [
    ['Nama Lengkap', _s(siswa['nama'])],
    ['NISN', _s(siswa['nisn'])],
    ['Tempat, Tanggal Lahir', ttl],
    ['Jenis Kelamin', _jk(_s(siswa['jk']))],
    ['Nama Orang Tua/Wali', _s(siswa['ortu'])],
    ['Alamat', _s(siswa['alamat'])],
  ];
  for (final r in isian) {
    tulis(r[0], f(10.5, b: true), xL, y, xC - xL - 4);
    tulis(':', f(10.5, b: true), xC, y, 8);
    y += math.max(tulis(r[1].isEmpty ? '-' : r[1], f(10.5), xV, y, wV), 13.0) + 3;
  }
  y += 14;
  // baris berhuruf tebal sebagian: [[teks, tebal], ...]
  void campur(List<List<Object>> seg) {
    var x = kiri;
    for (final s in seg) {
      final ft = f(10.5, b: s[1] as bool);
      final t = s[0] as String;
      // v1.159.1: measureString membuang spasi di tepi -> "siswaPKBM"; hitung lebar spasi sendiri
      final spasi = ft.measureString('a a').width - ft.measureString('aa').width;
      final awal = t.length - t.trimLeft().length, akhir = t.length - t.trimRight().length;
      final inti = t.trim();
      x += awal * spasi;
      final w = inti.isEmpty ? 0.0 : ft.measureString(inti).width;
      if (inti.isNotEmpty) g.drawString(inti, ft, brush: hitam, bounds: Rect.fromLTWH(x, y, w + 4, 16));
      x += w + akhir * spasi;
    }
  }

  if (aktif) {
    // "adalah benar siswa **PKBM Tunas Harapan** dan saat ini duduk di:"
    campur([
      ['adalah benar siswa ', false],
      [namaRapi, true],
      [' dan saat ini duduk di:', false]
    ]);
  } else {
    y += tulis('Berdasarkan informasi, hasil seleksi administrasi dan verifikasi berkas pendaftaran, siswa tersebut di atas dinyatakan:',
            f(10.5), kiri, y, wIsi, fmt: rata) +
        18;
    y += tulis('-----------------DITERIMA-----------------', f(10.5, b: true), kiri, y, wIsi, fmt: tengah) + 22;

    // "Sebagai siswa baru di **PKBM Tunas Harapan** pada program pendidikan:"
    campur([
      ['Sebagai siswa baru di ', false],
      [namaRapi, true],
      [' pada program pendidikan:', false]
    ]);
  }
  y += 24;
  final poin = [
    ['Program', _s(rombel['program'])],
    [aktif ? 'Rombel' : 'Kelas', _s(rombel['nama'])],
    ['Tahun Ajaran', _s(d['tahunAjaran'])],
  ];
  for (final p in poin) {
    g.drawEllipse(Rect.fromLTWH(kiri + 18, y + 3.6, 4.6, 4.6), brush: hitam);
    tulis(p[0], f(10.5, b: true), kiri + 36, y, 80);
    tulis(': ', f(10.5, b: true), kiri + 112, y, 10);
    tulis(p[1].isEmpty ? '-' : p[1], f(10.5), kiri + 120, y, wIsi - 120);
    y += 17;
  }
  y += 14;
  y += tulis(
          aktif
              ? 'Demikian surat keterangan ini dibuat dengan sebenarnya untuk dapat dipergunakan sebagaimana mestinya.'
              : 'Demikian surat keterangan ini dibuat untuk dapat dipergunakan sebagaimana mestinya. Atas perhatian dan kerjasamanya, kami ucapkan terima kasih.',
          f(10.5), kiri, y, wIsi, fmt: PdfStringFormat(alignment: PdfTextAlignment.justify, wordWrap: PdfWordWrapType.word, lineSpacing: 9)) +
      26;

  // ── tempat, tanggal, tanda tangan ──
  const x0 = 270.0;
  tulis('Ditetapkan di', f(10.5), x0, y, 72);
  tulis(': ${_s(d['tempat'])}', f(10.5), x0 + 72, y, lebar - x0 - 72 - 50);
  y += 15;
  tulis('Pada tanggal', f(10.5), x0, y, 72);
  tulis(': ${tglPanjang(_s(d['tanggal']))}', f(10.5), x0 + 72, y, 200);
  y += 30;
  final yJab = y;
  y += tulis('KEPALA SATUAN PENDIDIKAN', f(10.5, b: true), x0, y, 260);
  y += tulis(namaRapi.toUpperCase(), f(10.5, b: true), x0, y, 260);
  final yNama = y + 64;
  final kepala = _s(d['kepala']).isEmpty ? _s(kop['kepala']) : _s(d['kepala']);
  tulis(kepala.isEmpty ? '..............................' : namaPejabat(kepala), f(10.5, b: true), x0, yNama, 260);

  // cap: lingkaran ±112 pt, sedikit miring, menumpang di awal blok jabatan (seperti dicap tangan)
  if (cap != null) {
    try {
      final bm = PdfBitmap(cap);
      const dCap = 112.0;
      final cw = bm.width >= bm.height ? dCap : dCap * bm.width / bm.height, ch = bm.width >= bm.height ? dCap * bm.height / bm.width : dCap;
      final cx = x0 - 6, cy = (yJab + yNama + 12) / 2 + 2;
      g.save();
      g.setTransparency(0.9, mode: PdfBlendMode.multiply);
      g.translateTransform(cx, cy);
      g.rotateTransform(-8);
      g.drawImage(bm, Rect.fromLTWH(-cw / 2, -ch / 2, cw, ch));
      g.restore();
    } catch (_) {}
  }
  // tanda tangan: di antara jabatan dan nama, sedikit menimpa nama
  if (ttd != null) {
    try {
      final bm = PdfBitmap(ttd);
      var tw = 150.0, th = tw * bm.height / bm.width;
      if (th > 84) {
        th = 84;
        tw = th * bm.width / bm.height;
      }
      final tx = x0 + 18, ty = yNama + 10 - th;
      g.save();
      g.setTransparency(1, mode: PdfBlendMode.multiply);
      g.drawImage(bm, Rect.fromLTWH(tx, ty, tw, th));
      g.restore();
    } catch (_) {}
  }

  final out = doc.saveSync();
  doc.dispose();
  return out;
}

/// Latar polos (putih/abu) jadi transparan, warna tinta dipertahankan ("color to alpha"), lalu dipangkas.
/// [rgba] = piksel RGBA w×h. Mengembalikan (rgba, w, h) baru. Gambar yang sudah transparan hanya dipangkas.
({Uint8List rgba, int w, int h}) latarTransparan(Uint8List rgba, int w, int h) {
  // perkiraan warna latar: rata-rata piksel tepi yang terang
  var n = 0, sr = 0.0, sg = 0.0, sb = 0.0, tembus = 0, tepi = 0;
  void ambil(int x, int y) {
    final i = (y * w + x) * 4;
    tepi++;
    if (rgba[i + 3] < 200) {
      tembus++;
      return;
    }
    final l = (rgba[i] + rgba[i + 1] + rgba[i + 2]) / 3;
    if (l < 150) return;
    sr += rgba[i];
    sg += rgba[i + 1];
    sb += rgba[i + 2];
    n++;
  }

  for (var x = 0; x < w; x += math.max(1, w ~/ 200)) {
    ambil(x, 0);
    ambil(x, h - 1);
  }
  for (var y = 0; y < h; y += math.max(1, h ~/ 200)) {
    ambil(0, y);
    ambil(w - 1, y);
  }
  final out = Uint8List.fromList(rgba);
  final sudahTembus = tepi > 0 && tembus / tepi > 0.3;
  if (!sudahTembus) {
    final br = n == 0 ? 255.0 : sr / n, bg = n == 0 ? 255.0 : sg / n, bb = n == 0 ? 255.0 : sb / n;
    double sm(double t) => t <= 0 ? 0 : (t >= 1 ? 1 : t * t * (3 - 2 * t));
    for (var i = 0; i < out.length; i += 4) {
      final r = rgba[i].toDouble(), gg = rgba[i + 1].toDouble(), b = rgba[i + 2].toDouble();
      final a0 = math.max(math.max(br > 0 ? (br - r) / br : 0.0, bg > 0 ? (bg - gg) / bg : 0.0), bb > 0 ? (bb - b) / bb : 0.0);
      if (a0 <= 0.06) {
        out[i + 3] = 0;
        continue;
      }
      // warna tinta murni: latar - (latar - piksel) / a0
      int tinta(double l, double p) => (l - (l - p) / a0).round().clamp(0, 255).toInt();
      out[i] = tinta(br, r);
      out[i + 1] = tinta(bg, gg);
      out[i + 2] = tinta(bb, b);
      out[i + 3] = (sm((a0 - 0.06) / (0.42 - 0.06)) * 255 * (rgba[i + 3] / 255)).round();
    }
  }
  // pangkas ke isi (+ ruang 2%)
  var x1 = w, y1 = h, x2 = -1, y2 = -1;
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      if (out[(y * w + x) * 4 + 3] > 12) {
        if (x < x1) x1 = x;
        if (x > x2) x2 = x;
        if (y < y1) y1 = y;
        if (y > y2) y2 = y;
      }
    }
  }
  if (x2 < 0) return (rgba: out, w: w, h: h);
  final pad = (math.max(w, h) * 0.02).round();
  x1 = math.max(0, x1 - pad);
  y1 = math.max(0, y1 - pad);
  x2 = math.min(w - 1, x2 + pad);
  y2 = math.min(h - 1, y2 + pad);
  final nw = x2 - x1 + 1, nh = y2 - y1 + 1;
  final hasil = Uint8List(nw * nh * 4);
  for (var y = 0; y < nh; y++) {
    hasil.setRange(y * nw * 4, (y + 1) * nw * 4, out, ((y + y1) * w + x1) * 4);
  }
  return (rgba: hasil, w: nw, h: nh);
}
