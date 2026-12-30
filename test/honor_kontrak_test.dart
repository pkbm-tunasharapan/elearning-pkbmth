import 'dart:convert';

import 'package:elearning_staf/honor/honor.dart';
import 'package:elearning_staf/keuangan/kwitansi.dart';
import 'package:elearning_staf/pengguna/kewajiban_tutor.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final b = <String, dynamic>{
    'kontrak': true, 'honor': 250000, 'q': 6, 'per': 42000, 'potongan': 56000, 'tanggalBayar': '2027-03-05', //
    'sesi': [
      {'n': 2, 'status': 'Tidak terlaksana', 'coba': true, 'beres': 0, 'kelas': 3, 'potong': 0, 'batas': '2027-01-31'},
      {'n': 4, 'status': 'Sebagian', 'coba': false, 'beres': 2, 'kelas': 3, 'potong': 14000, 'batas': '2027-02-14'},
      {'n': 5, 'status': 'Masa penilaian', 'coba': false, 'beres': 0, 'kelas': 3, 'potong': 0, 'batas': '2027-03-07'},
    ],
    'ttm': [
      {'t': '2027-02-06', 'status': 'Hadir', 'potong': 0},
      {'t': '2027-02-20', 'status': 'Tidak hadir', 'potong': 42000},
      {'t': '2027-02-27', 'status': 'Menunggu', 'potong': 0},
    ],
    'tugas': <dynamic>[],
    'susulan': <dynamic>[],
  };

  test('butir honor: yang dipotong dan yang belum pasti saja', () {
    expect([for (final x in butirHonorKontrak(b)) x.$2], [0, 14000, 0, 42000, 0]);
    expect(butirHonorKontrak(b)[1].$1, 'Sesi 4: 2 dari 3 kelas selesai');
    expect(butirHonorKontrak(b)[2].$1, contains('masih dinilai'));
  });

  testWidgets('rincian honor muat di layar kecil', (t) async {
    t.view.physicalSize = const Size(320, 900);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(home: Scaffold(body: ListView(children: [RincianHonorKontrak(b: b, halangan: const ['Februari 2027 belum berakhir'])]))));
    expect(find.text('Rp194.000'), findsOneWidget);
    expect(find.text('3 sesi, 3 TTM'), findsOneWidget);
    expect(find.textContaining('Belum bisa disetujui'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('periksa tugas UAS: kelas yang belum selesai wajib disertai keterangan', (t) async {
    Map<String, dynamic>? hasil;
    await t.pumpWidget(MaterialApp(
        home: Builder(
            builder: (c) => TextButton(
                onPressed: () async => hasil = await showDialog<Map<String, dynamic>>(
                    context: c, builder: (_) => const PeriksaTugas(tugas: {'nama': 'Koreksi UAS', 'belum': <dynamic>[], 'catatan': ''}, kelas: ['IPA C10', 'Matematika C10'])),
                child: const Text('buka')))));
    await t.tap(find.text('buka'));
    await t.pumpAndSettle();
    await t.tap(find.text('IPA C10'));
    await t.pumpAndSettle();
    expect(t.widget<FilledButton>(find.widgetWithText(FilledButton, 'Simpan')).onPressed, isNull);
    await t.enterText(find.byType(TextField), 'Belum dikoreksi');
    await t.pumpAndSettle();
    await t.tap(find.text('Simpan'));
    await t.pumpAndSettle();
    expect(hasil, {'belum': ['IPA C10'], 'catatan': 'Belum dikoreksi'});
  });

  testWidgets('kuitansi tunai dengan tanda tangan penerima tersusun', (t) async {
    const png = 'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==';
    await t.runAsync(() async {
      final pdf = await pdfKwitansi([
        {'id': 'X1', 'nomor': 'KW-1', 'url': 'https://contoh.id', 'jenis': 'Pengeluaran', 'tanggal': '2027-02-05', 'pihak': 'Bu Tutor', 'jumlah': 250000, 'terbilang': 'dua ratus lima puluh ribu rupiah', 'uraian': 'Honor Januari', 'kategori': 'HON', 'cara': 'Tunai', 'ttd': {'nama': 'Admin', 'jabatan': 'Admin'}, 'penerima': {'nama': 'Bu Tutor', 'gambar': png}},
      ]);
      expect(ascii.decode(pdf.take(4).toList()), '%PDF');
    });
  });
}
