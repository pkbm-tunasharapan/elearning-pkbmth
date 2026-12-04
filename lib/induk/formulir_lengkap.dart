import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart';

import '../api.dart';
import '../berkas.dart';
import '../session.dart';
import '../ujian/laporan_dinas.dart' show gabungPdf;
import '../widgets.dart';

/// v1.102.2: satu halaman A4 berisi judul lampiran + gambar (dipaskan, rasio tetap).
Future<List<int>> pdfDariGambar(List<int> gambar, String judul) async {
  final doc = PdfDocument();
  doc.pageSettings.size = PdfPageSize.a4;
  doc.pageSettings.margins.all = 0;
  final hal = doc.pages.add();
  final g = hal.graphics;
  final ukuran = hal.getClientSize();
  const tepi = 28.0;
  g.drawString('Lampiran: $judul', PdfStandardFont(PdfFontFamily.helvetica, 12, style: PdfFontStyle.bold), bounds: Rect.fromLTWH(tepi, tepi, ukuran.width - tepi * 2, 20));
  final bm = PdfBitmap(gambar);
  final maksW = ukuran.width - tepi * 2, maksH = ukuran.height - tepi * 2 - 28;
  final skala = [maksW / bm.width, maksH / bm.height].reduce((a, b) => a < b ? a : b);
  final w = bm.width * skala, h = bm.height * skala;
  g.drawImage(bm, Rect.fromLTWH(tepi + (maksW - w) / 2, tepi + 28, w, h));
  final hasil = await doc.save();
  doc.dispose();
  return hasil;
}

/// Formulir pendaftaran + semua lampiran (ijazah, KK, KTP/akta, rapor) dalam satu PDF.
Future<void> cetakFormulirLengkap(BuildContext context, String idWb) async {
  final r = await jalankan(context, () async {
    final d = peta(await Api.instance('waStafIndukCetak', [Sesi.instance.token, idWb, 'lengkap'], const Duration(minutes: 4)));
    final bagian = <List<int>>[base64Decode(teks(d['b64']))];
    final gagal = <String>[];
    for (final l in daftar(d['lampiran']).map(peta)) {
      try {
        final b = base64Decode(teks(l['b64']));
        bagian.add(teks(l['mime']) == 'application/pdf' ? b : await pdfDariGambar(b, teks(l['judul'])));
      } catch (_) {
        gagal.add(teks(l['judul']));
      }
    }
    return (nama: teks(d['nama'], 'Formulir_Lengkap.pdf'), pdf: await gabungPdf(bagian), lampiran: bagian.length - 1, gagal: gagal);
  }, teksProses: 'Menyusun formulir & lampiran...');
  if (!r.ok || !context.mounted) return;
  final h = r.data!;
  if (h.lampiran == 0) kabar(context, 'Lampiran tidak ditemukan; hanya formulir yang dicetak.');
  if (h.gagal.isNotEmpty) kabar(context, 'Lampiran tidak bisa digabung: ${h.gagal.join(', ')}', galat: true);
  await bukaPdfBytes(context, h.pdf, h.nama);
}
