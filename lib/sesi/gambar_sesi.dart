import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../api.dart' show teks, angka;
import 'isi_sesi.dart';

/// Titik pada gambar 400 x 300. [w] > 0 = bidang yang disorot; 0 = titik peta dengan label.
class TitikGambar {
  const TitikGambar(this.id, this.nama, this.x, this.y, {this.w = 0, this.h = 0, this.label = 'atas'});
  final String id, nama, label;
  final double x, y, w, h;
}

class GambarSesi {
  const GambarSesi(this.nama, this.langit, this.dasar, this.benih, {this.titik = const []});
  final String nama;
  final Color langit, dasar, benih;
  final List<TitikGambar> titik;
}

/// Gambar yang tersedia. Menambah gambar baru = satu entri di sini + satu cabang di [svgSesi].
const gambarSesi = <String, GambarSesi>{
  'sirup': GambarSesi('Dua teko (takaran)', Color(0xFFFFD3C4), Color(0xFFA90F38), Color(0xFFA90F38)),
  'rempah': GambarSesi('Jalur rempah', Color(0xFFF6B26B), Color(0xFF0B5962), Color(0xFF0B5962), titik: [
    TitikGambar('banda', 'Banda', 362, 226),
    TitikGambar('gresik', 'Gresik', 292, 252, label: 'bawah'),
    TitikGambar('malaka', 'Malaka', 252, 196, label: 'kiri'),
    TitikGambar('kalikut', 'Kalikut', 186, 162),
    TitikGambar('iskandariyah', 'Iskandariyah', 104, 112, label: 'kanan'),
    TitikGambar('venesia', 'Venesia', 62, 48, label: 'kanan'),
  ]),
  'komputer': GambarSesi('Komputer kasir', Color(0xFFFFD23F), Color(0xFF1D3DA8), Color(0xFF1D3DA8), titik: [
    TitikGambar('keyboard', 'Keyboard', 128, 268, w: 216, h: 40),
    TitikGambar('prosesor', 'Prosesor', 297, 85, w: 62, h: 58),
    TitikGambar('ram', 'RAM', 357, 94, w: 34, h: 76),
    TitikGambar('ssd', 'SSD', 320, 163, w: 108, h: 34),
    TitikGambar('layar', 'Layar', 124, 142, w: 204, h: 116),
    TitikGambar('sistem', 'Sistem operasi', 124, 86, w: 162, h: 24),
  ]),
};

bool petaRempah(KeadaanSesi k) => k.st == 1 || k.st == 2;

String _campur(int a, int b, int acA, int acB) {
  // 0..1; acuan jatuh di tengah sehingga lebih pekat/encer terlihat jelas
  final r = (a / (a + b)) / (acA / (acA + acB)) * 0.475;
  final t = r.clamp(0.0, 1.0);
  int c(int x, int y) => (x + (y - x) * t).round();
  return 'rgb(${c(255, 222)},${c(238, 0)},${c(240, 60)})';
}

String _aman(String s) => s.replaceAll('&', '&amp;').replaceAll('<', '&lt;').replaceAll('>', '&gt;');

String _teko(int x, int a, int b, String judul, Takaran t, {bool rahasia = false}) {
  final penuh = t.maksA + t.maksB < 24 ? 24 : t.maksA + t.maksB;
  final h = ((a + b) / penuh).clamp(0.0, 1.0) * 128 + 14, y = 228 - h;
  final w = rahasia ? '#cbb9b0' : _campur(a, b, t.acuanA, t.acuanB);
  return '<path d="M${x + 58} 112q42 4 38 48t-42 40" fill="none" stroke="#fff" stroke-width="11"/>'
      '<path d="M${x - 58} 78h116l-9 156h-98z" fill="#fff" fill-opacity=".55"/><defs><clipPath id="k$x"><path d="M${x - 54} 82h108l-9 148h-90z"/></clipPath></defs>'
      '<g clip-path="url(#k$x)"><rect x="${x - 60}" y="$y" width="120" height="${h + 4}" fill="$w"/><rect x="${x - 42}" y="90" width="9" height="136" fill="#fff" fill-opacity=".4"/></g>'
      '${rahasia ? '<text x="$x" y="200" font-size="44" font-weight="700" text-anchor="middle" fill="#5b2c1f">?</text>' : ''}'
      '<text x="$x" y="52" font-size="17" font-weight="700" text-anchor="middle" fill="#4a1520">${_aman(judul)}</text>'
      '<text x="$x" y="268" font-size="15" font-weight="600" text-anchor="middle" fill="#fff">${_aman('$a ${t.namaA.toLowerCase()} : $b ${t.namaB.toLowerCase()}')}</text>';
}

String _kapal(num x, num y, num s, String layar) => '<g transform="translate($x $y) scale($s)"><path d="M-46 0h92l-14 24h-62z" fill="#6b3a1e"/>'
    '<path d="M-46 0h92l-3 6h-86z" fill="#93552d"/><path d="M-3 -74h5v74h-5z" fill="#3f2412"/><path d="M4 -70q42 24 34 62H4z" fill="$layar"/>'
    '<path d="M-5 -60q-34 22 -30 52h30z" fill="$layar" fill-opacity=".82"/></g>';

String _tulis(num x, num y, String t, {String warna = '#14204d', num ukuran = 13}) =>
    '<text x="$x" y="$y" text-anchor="middle" font-size="$ukuran" font-weight="600" fill="$warna">$t</text>';

/// SVG adegan menurut kemajuan siswa; '' bila sesi ini tanpa gambar.
String svgSesi(String gambar, KeadaanSesi k) {
  const buka = '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 400 300">';
  switch (gambar) {
    case 'sirup':
      final t = k.takaran;
      if (t.acuanA < 1 || t.acuanB < 1) return '';
      var a = t.awalA, b = t.awalB, judul = t.labelAwal;
      if (k.st == 1 && k.jelajah == 'takaran') {
        a = k.a;
        b = k.b;
        judul = 'Racikan Anda';
      } else if (k.st == 2 && k.pesanan.isNotEmpty) {
        final p = k.pesanan[k.baris], n = k.takar[k.baris] < 1 ? 1 : k.takar[k.baris];
        a = angka(p['a']) > 0 ? angka(p['a']) : n;
        b = angka(p['a']) > 0 ? n : angka(p['b']);
        judul = 'Pesanan ${k.baris + 1}';
      } else if (k.st >= 3 && k.p >= 0) {
        final p = k.pilihanPutus[k.p];
        if (angka(p['jadiA']) > 0 && angka(p['jadiB']) > 0) {
          a = angka(p['jadiA']);
          b = angka(p['jadiB']);
        }
      }
      if (a < 1 || b < 1) return '';
      return '$buka<rect width="400" height="235" fill="#ffd3c4"/><circle cx="330" cy="90" r="88" fill="#ffe4d9"/><rect y="234" width="400" height="66" fill="#a90f38"/>'
          '<rect y="234" width="400" height="8" fill="#d2335c"/>${_teko(98, t.acuanA, t.acuanB, t.labelAcuan, t)}${_teko(286, a, b, judul, t, rahasia: k.st < 1)}</svg>';
    case 'rempah':
      if (petaRempah(k)) {
        const jalur = ['M362 226Q335 262 292 252', 'M292 252Q282 218 252 196', 'M252 196Q222 206 186 162', 'M186 162Q150 196 128 158T104 112', 'M104 112Q92 76 62 48'];
        final n = k.st == 2 ? k.urut.length : k.buka.toSet().length;
        return '$buka<rect width="400" height="300" fill="#12727b"/><g fill="#d9c98f"><path d="M0 0h150q-20 40 -50 44T88 84q44 6 62 30t-34 40 -24 60 -44 86H0z"/>'
            '<path d="M130 0h270v110q-60 26 -100 40t-46 34 -28 -54 -26 44 -30 -66 -42 -26 -8 -40z"/>'
            '<path d="M206 206q28 14 44 44l-12 4q-26 -24 -36 -44zM246 262q34 -6 66 8l-4 8q-34 -2 -62 -8zM288 186q30 -12 44 10t-22 32 -22 -42zM344 200q16 2 10 22t-12 -6zM352 238q10 -6 22 0t-10 8z"/></g>'
            '${[for (var i = 0; i < 5; i++) '<path d="${jalur[i]}" fill="none" stroke="${i < n - 1 ? '#ffb020' : '#ffffff'}" stroke-width="${i < n - 1 ? 5 : 2}"/>'].join()}</svg>';
      }
      final p = k.st >= 3 ? k.p : -1;
      final pohon = [for (final (i, x) in [300, 336, 372].indexed) '<path d="M${x - 3} ${160 - i * 2}q4 -22 0 -34h6q3 14 1 34z" fill="#4b2d18"/><circle cx="$x" cy="${120 - i * 2}" r="19" fill="#3c8a5a"/>'
          '<circle cx="${x - 7}" cy="${116 - i * 2}" r="4" fill="#ffb020"/><circle cx="${x + 7}" cy="${126 - i * 2}" r="4" fill="#ffb020"/>'].join();
      return '$buka<rect width="400" height="150" fill="#f6b26b"/><circle cx="118" cy="120" r="44" fill="#ffe9b0"/><path d="M190 150q60 -96 118 -70t92 70z" fill="#2e6b4f"/>'
          '<path d="M262 150q34 -58 78 -46t60 46z" fill="#1f5340"/><rect y="150" width="400" height="150" fill="#12727b"/><path d="M250 172q70 -34 150 -20v30q-90 14 -150 -10z" fill="#e8cf95"/>$pohon'
          '${p == 0 ? '<path d="M262 168v-34h8v7h8v-7h8v7h8v-7h8v34z" fill="#8d8375"/><path d="M281 134v-26l20 7 -20 7" fill="#c8323c" stroke="#3f2412" stroke-width="2"/>' : ''}'
          '${p == 1 ? _kapal(222, 196, .5, '#f3d27a') + _kapal(300, 236, .6, '#e9e2d0') + _kapal(350, 206, .42, '#d98a6a') : ''}${p == 2 ? _kapal(330, 216, .42, '#b9a98a') : ''}'
          '${_kapal(k.st >= 3 ? 150 : 112, k.st >= 3 ? 226 : 222, 1.15, '#fff6e0')}<path d="M0 262q50 -14 100 0t100 0 100 0 100 0v38H0z" fill="#0b5962"/></svg>';
    case 'komputer':
      final nyala = k.st == 1 || k.st == 2 || (k.st >= 3 && k.p >= 0 && teks(k.pilihanPutus[k.p]['hasil']) == 'tepat');
      const g = 'stroke="#14204d" stroke-width="2.5"';
      return '$buka<rect width="400" height="236" fill="#ffd23f"/><rect y="236" width="400" height="64" fill="#1d3da8"/><rect y="236" width="400" height="7" fill="#4b6be0"/>'
          '<path d="M112 196h24v34h-24z" fill="#8a93b5"/><path d="M84 228h80v10H84z" fill="#6d769a"/>'
          '<rect x="22" y="52" width="204" height="148" rx="9" fill="#2a3157" $g/><rect x="33" y="63" width="182" height="116" fill="${nyala ? '#dfe9ff' : '#090c1a'}"/>${_tulis(124, 195, 'Layar', warna: '#ffffff')}'
          '${nyala ? '<rect x="43" y="74" width="162" height="24" rx="4" fill="#9db4ff"/>${_tulis(124, 91, 'Sistem operasi')}${_tulis(98, 122, 'Total belanja')}${_tulis(118, 154, 'Rp47.500', ukuran: 27)}' : '<circle cx="124" cy="121" r="3" fill="#2f3a63"/>'}'
          '<rect x="254" y="42" width="130" height="196" rx="8" fill="#eef1fb" $g/><circle cx="366" cy="226" r="5" fill="#16a75c"/>'
          '<rect x="266" y="56" width="62" height="58" rx="5" fill="#ffb3a1" $g/>${_tulis(297, 90, 'Prosesor', ukuran: 12)}<rect x="340" y="56" width="34" height="76" rx="4" fill="#9ce0b8" $g/>${_tulis(357, 98, 'RAM', ukuran: 12)}'
          '<rect x="266" y="146" width="108" height="34" rx="5" fill="#c9d3f5" $g/>${_tulis(320, 168, 'SSD')}<circle cx="290" cy="209" r="17" fill="#c4cbe3" stroke="#14204d" stroke-width="2"/>'
          '<path d="M290 195v28M276 209h28" stroke="#14204d" stroke-width="4"/>${_tulis(334, 214, 'Kipas')}<path d="M34 250h188l14 36H20z" fill="#ffffff" $g/>'
          '<path d="M44 258h168M40 266h176" stroke="#aeb7d6" stroke-width="4"/>${_tulis(128, 282, 'Keyboard')}</svg>';
  }
  return '';
}

/// Gambar + titik yang bisa disentuh pada langkah Jelajahi. Tombol bernama di bawahnya tetap ada (layar sempit, pembaca layar).
class PanggungSesi extends StatelessWidget {
  const PanggungSesi({super.key, required this.gambar, required this.keadaan, this.onTitik});
  final String gambar;
  final KeadaanSesi keadaan;
  final void Function(String id)? onTitik;

  @override
  Widget build(BuildContext context) {
    final k = keadaan, g = gambarSesi[gambar], svg = svgSesi(gambar, k);
    if (g == null || svg.isEmpty) return const SizedBox.shrink();
    final ada = {for (final t in k.titik) teks(t['id']): teks(t['nama'])};
    final peta = gambar == 'rempah' && petaRempah(k);
    final jelajah = k.st == 1 && k.jelajah == 'gambar';
    final titik = peta || jelajah ? g.titik.where((t) => ada.containsKey(t.id)).toList() : const <TitikGambar>[];
    return AspectRatio(
      aspectRatio: 4 / 3,
      child: LayoutBuilder(builder: (context, c) {
        final s = c.maxWidth / 400;
        return Stack(clipBehavior: Clip.hardEdge, children: [
          Positioned.fill(child: ExcludeSemantics(child: SvgPicture.string(svg, fit: BoxFit.fill))),
          for (final (i, t) in titik.indexed) ...[
            if (t.w == 0) _label(t, ada[t.id]!, s, c.maxWidth),
            _tombol(t, s, terbuka: k.st == 2 ? i < k.urut.length : k.buka.contains(t.id), kini: jelajah && k.buka.isNotEmpty && k.buka.last == t.id, aktif: jelajah),
          ],
        ]);
      }),
    );
  }

  Widget _tombol(TitikGambar t, double s, {required bool terbuka, required bool kini, required bool aktif}) {
    final w = t.w == 0 ? 44.0 : t.w * s, h = t.w == 0 ? 44.0 : t.h * s;
    return Positioned(
      left: t.x * s - w / 2,
      top: t.y * s - h / 2,
      width: w,
      height: h,
      child: ExcludeSemantics(
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: aktif && onTitik != null ? () => onTitik!(t.id) : null,
          child: t.w == 0
              ? Center(
                  child: Container(
                    width: kini ? 24 : 18,
                    height: kini ? 24 : 18,
                    decoration: BoxDecoration(color: terbuka ? const Color(0xFFFFB020) : Colors.white, shape: BoxShape.circle, border: Border.all(color: const Color(0xFF062F34), width: 3)),
                  ),
                )
              : (kini ? DecoratedBox(decoration: BoxDecoration(borderRadius: BorderRadius.circular(8), border: Border.all(color: const Color(0xFFE0245E), width: 4))) : null),
        ),
      ),
    );
  }

  Widget _label(TitikGambar t, String nama, double s, double lebar) {
    const w = 110.0;
    final x = t.x * s, y = t.y * s;
    final kiri = switch (t.label) { 'kiri' => x - w - 12, 'kanan' => x + 12, _ => (x - w / 2).clamp(0.0, lebar - w).toDouble() };
    final atas = switch (t.label) { 'bawah' => y + 10, 'atas' => y - 30, _ => y - 10 };
    return Positioned(
      left: kiri,
      top: atas,
      width: w,
      child: Align(
        alignment: switch (t.label) { 'kiri' => Alignment.centerRight, 'kanan' => Alignment.centerLeft, _ => x - w / 2 > lebar - w ? Alignment.centerRight : Alignment.center },
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
          decoration: BoxDecoration(color: const Color(0xE6F4ECD0), borderRadius: BorderRadius.circular(5)),
          child: Text(nama, maxLines: 1, overflow: TextOverflow.ellipsis, textScaler: TextScaler.noScaling, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: Color(0xFF062F34))),
        ),
      ),
    );
  }
}
