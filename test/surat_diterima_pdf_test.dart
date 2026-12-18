import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:elearning_staf/kop_berwarna_pdf.dart';
import 'package:elearning_staf/siswa/surat_diterima_pdf.dart';

/// v1.99.0: uji latar transparan & PDF surat keterangan diterima.
/// Berkas contoh cap/ttd (RGBA mentah) dibaca dari env SKD_DIR bila ada; tanpa itu hanya PDF tanpa gambar.
void main() {
  test('pecahBarisKop memotong di batas koma / bulatan, bukan di tengah frasa', () {
    bool muat60(String t) => t.length <= 64;
    expect(pecahBarisKop('NPSN P9908207  •  Izin Operasional 400', muat60), ['NPSN P9908207  •  Izin Operasional 400']);
    expect(pecahBarisKop('Akta Notaris Saleh Bafadal, SH. No 37 Tanggal 30 Januari 2026, SK KEMENKUMHAM NOMOR AHU-0006604', muat60),
        ['Akta Notaris Saleh Bafadal, SH. No 37 Tanggal 30 Januari 2026,', 'SK KEMENKUMHAM NOMOR AHU-0006604']);
    expect(pecahBarisKop('Jl. Living Raya No 63, Sampiran, Talun, Kab. Cirebon 45171  •  akademik.pkbmtunasharapan@gmail.com', muat60),
        ['Jl. Living Raya No 63, Sampiran, Talun, Kab. Cirebon 45171', 'akademik.pkbmtunasharapan@gmail.com']);
  });

  test('latarTransparan membuat latar putih transparan & memangkas', () {
    const w = 40, h = 20;
    final px = Uint8List(w * h * 4);
    for (var i = 0; i < w * h; i++) {
      px[i * 4] = 245;
      px[i * 4 + 1] = 245;
      px[i * 4 + 2] = 245;
      px[i * 4 + 3] = 255;
    }
    for (var x = 10; x < 30; x++) {
      final i = (10 * w + x) * 4;
      px[i] = 20;
      px[i + 1] = 30;
      px[i + 2] = 160;
    }
    final r = latarTransparan(px, w, h);
    expect(r.w < w, true);
    expect(r.rgba[3], 0);   // pojok transparan
    var adaTinta = false;
    for (var i = 0; i < r.rgba.length; i += 4) {
      if (r.rgba[i + 3] > 200 && r.rgba[i + 2] > r.rgba[i]) adaTinta = true;
    }
    expect(adaTinta, true);
  });

  test('pdf surat diterima', () {
    final dir = Platform.environment['SKD_DIR'];
    Uint8List? baca(String n) {
      if (dir == null) return null;
      final f = File('$dir/$n.png');
      return f.existsSync() ? f.readAsBytesSync() : null;
    }

    if (dir != null) {
      for (final n in ['cap', 'ttd']) {
        final raw = File('$dir/$n.raw');
        if (!raw.existsSync()) continue;
        final dim = File('$dir/$n.dim').readAsStringSync().split(' ').map(int.parse).toList();
        final r = latarTransparan(raw.readAsBytesSync(), dim[0], dim[1]);
        File('$dir/$n.out.raw').writeAsBytesSync(r.rgba);
        File('$dir/$n.out.dim').writeAsStringSync('${r.w} ${r.h}');
      }
    }
    final d = {
      'nomor': '015/SKet/PKBM-TH/XII/2026',
      'tanggal': '2026-12-01',
      'tempat': 'Sampiran, Talun, Kabupaten Cirebon',
      'tahunAjaran': '2026/2027',
      'kepala': 'Atin Rohyatin, S.Pd.I.',
      'siswa': {
        'nama': 'Gilbert Ebenezer Susanto', 'nisn': '3186324795', 'tempatLahir': 'Salatiga', 'tglLahir': '2018-10-23', 'jk': 'L',
        'ortu': 'Andi Susanto', 'alamat': 'Perumahan Bumi Sampiran Indah B4 no. 5 sampiran, talun, kab. Cirebon'
      },
      'rombel': {'nama': 'Kelas A1', 'program': 'Paket A'},
      'kop': {
        'nama': 'PKBM TUNAS HARAPAN',
        'baris': ['Ijin Operasional : 421.10/1491/Opr.PKBM/PNF, NPSN : P9908207', 'Keandra Living Sampiran, Jl. Living Raya No 63, Talun, Kabupaten Cirebon', '+6285163602316, pkbmtunasharapankotacirebon@gmail.com']
      },
    };
    final out = pdfSuratDiterima(d, logo: File('assets/logo_kop.png').readAsBytesSync(), cap: baca('cap'), ttd: baca('ttd'));
    expect(out.length > 1000, true);
    if (dir != null) File('$dir/surat.pdf').writeAsBytesSync(out);
    // v1.159.0: surat keterangan sekolah (jenis Aktif) memakai kop, identitas, cap & ttd yang sama
    final sekolah = pdfSuratDiterima({...d, 'jenis': 'Aktif', 'rombel': {'nama': 'Kelas 10', 'program': 'Paket C'}},
        logo: File('assets/logo_kop.png').readAsBytesSync(), cap: baca('cap'), ttd: baca('ttd'));
    expect(sekolah.length > 1000, true);
    if (dir != null) File('$dir/surat_sekolah.pdf').writeAsBytesSync(sekolah);
  });
}
