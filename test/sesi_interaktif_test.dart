import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:elearning_staf/api.dart' show teks, peta, daftar;
import 'package:elearning_staf/api.dart' show ApiException;
import 'package:elearning_staf/sesi/buat_sesi_ai.dart';
import 'package:elearning_staf/sesi/gambar_sesi.dart';
import 'package:elearning_staf/sesi/gambar_unggah.dart';
import 'package:elearning_staf/sesi/isi_sesi.dart';
import 'package:elearning_staf/sesi/penyunting_sesi.dart';
import 'package:elearning_staf/sesi/sesi_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';

final contoh = daftar(jsonDecode(File('assets/sesi/contoh.json').readAsStringSync())).map((x) => peta(peta(x)['isi'])).toList();

/// Jawaban benar untuk satu langkah, langsung pada model.
void kerjakan(KeadaanSesi k) {
  switch (k.st) {
    case 0:
      k.tebak = 0;
    case 1:
      if (k.jelajah == 'takaran') {
        k.geser(a: 4, b: 4);
        k.geser(a: 1, b: 24);
        k.geser(a: 1, b: 3);
      } else {
        for (final t in k.titik) {
          k.bukaTitik(teks(t['id']));
        }
      }
    case 2:
      for (var i = 0; i < k.pesanan.length; i++) {
        k.isiTakar(i, k.takaran.jawaban(k.pesanan[i]));
      }
      k.cek = true;
      for (var i = 0; i < k.urutan.length; i++) {
        k.pilihUrut(i);
      }
      while (k.benda < k.bendaBenda.length) {
        k.pilihKelompok(teks(k.bendaBenda[k.benda]['kelompok']));
        k.soalBerikut();
      }
    case 3:
      k.putuskan(k.pilihanPutus.indexWhere((x) => teks(x['hasil']) != 'belum'));
  }
}

void main() {
  test('tiga contoh sah dan kerangka kosong tidak bisa diterbitkan', () {
    expect(contoh.length, 3);
    for (final isi in contoh) {
      expect(periksaIsi(isi), isEmpty);
      expect(saranIsi(isi), isEmpty);
    }
    expect(periksaIsi(kerangkaSesi()).length, greaterThan(8));
    expect(periksaIsi({}), isNotEmpty);
  });

  test('pemeriksa menangkap isi yang membuat siswa buntu', () {
    final a = salinIsi(contoh[0]);
    (a['takaran'] as Map)['maksB'] = 6;
    (a['takaran'] as Map)['awalB'] = 6;
    (a['takaran'] as Map)['maksA'] = 2;
    (a['takaran'] as Map)['awalA'] = 2;
    (a['takaran'] as Map)['acuanB'] = 5;
    expect(periksaIsi(a).join(), allOf(contains('Naikkan batasnya'), contains('bukan bilangan bulat')));
    final b = salinIsi(contoh[2]);
    for (final p in (b['putus'] as Map)['pilihan'] as List) {
      (p as Map)['hasil'] = 'belum';
    }
    ((b['coba'] as Map)['benda'] as List).first['kelompok'] = 'Lain';
    expect(periksaIsi(b).join(), allOf(contains('menyelesaikan masalah'), contains('kelompok yang tersedia')));
  });

  test('setiap langkah terkunci sampai dikerjakan, lalu terbuka', () {
    for (final isi in contoh) {
      final k = KeadaanSesi(isi);
      for (var s = 0; s < 4; s++) {
        expect(k.kurang(s), isNotEmpty, reason: 'langkah $s');
        expect(k.majuServer, s);
        kerjakan(k);
        expect(k.kurang(s), '', reason: 'langkah $s');
        k.ke(s + 1);
      }
      expect([k.maju, k.majuServer, k.selesai], [3, 6, true]);
      expect(k.jejak.length, 2);
      // simpan -> baca kembali tidak mengubah apa pun
      final ulang = KeadaanSesi.dari(isi, peta(jsonDecode(jsonEncode(k.toJson()))));
      expect(ulang.toJson(), k.toJson());
    }
  });

  test('umpan balik menunjukkan kekeliruan selisih dan keputusan pertama dipertahankan', () {
    final k = KeadaanSesi(contoh[0])..isiTakar(0, 7);
    expect(k.takarBenar(0), isFalse);
    expect(k.petunjukTakar(0), contains('selisih'));
    k.isiTakar(0, 8);
    expect(k.petunjukTakar(0), contains('Lebih manis'));
    k.putuskan(0);
    expect(k.kurang(3), isNotEmpty);
    k.putuskan(1);
    expect(k.p1, 0);
    expect(k.kurang(3), '');
    k.putuskan(0); // melihat-lihat akibat lain tidak membatalkan
    expect(k.selesai, isTrue);
    final u = KeadaanSesi(contoh[1])..pilihUrut(3);
    expect(u.urut, isEmpty);
    expect(u.pesan, startsWith('-'));
    expect(u.acak.toSet().length, 6);
    expect(u.acak.first, isNot(0));
  });

  test('simpanan yang tidak cocok lagi dengan isi baru tidak merusak sesi', () {
    final isi = salinIsi(contoh[2]);
    (isi['tebak'] as Map)['pilihan'] = ['A', 'B'];
    ((isi['coba'] as Map)['benda'] as List).removeRange(3, 7);
    final k = KeadaanSesi.dari(isi, {'st': 9, 'maju': 5, 'tebak': 2, 'benda': 7, 'p': 8, 'buka': ['ram', 'hilang'], 'urut': [0, 1], 'takar': [1, 2], 'selesai': true});
    expect([k.st, k.maju, k.tebak, k.benda, k.p, k.buka.length, k.urut.length, k.takar.length], [3, 3, -1, 3, -1, 1, 0, 0]);
    expect(k.selesai, isTrue);
  });

  test('kemajuan di HP dipakai hanya bila belum terkirim dan tidak tertinggal', () {
    expect(pilihKeadaan({'maju': 2}, {'maju': 3}, lokalBelumTerkirim: true)['maju'], 3);
    expect(pilihKeadaan({'maju': 4}, {'maju': 3}, lokalBelumTerkirim: true)['maju'], 4);
    expect(pilihKeadaan({'maju': 2}, {'maju': 3}, lokalBelumTerkirim: false)['maju'], 2);
  });

  testWidgets('semua gambar pada semua keadaan dapat dibaca flutter_svg', (tester) async {
    await tester.runAsync(() async {
      for (final isi in contoh) {
        final k = KeadaanSesi(isi);
        for (var s = 0; s < 4; s++) {
          for (var p = 0; p < 3; p++) {
            if (s >= 3) k.p = p;
            final svg = svgSesi(teks(isi['gambar']), k);
            expect(svg, isNotEmpty);
            expect(svg, isNot(contains('NaN')));
            (await vg.loadPicture(SvgStringLoader(svg), null)).picture.dispose();
          }
          kerjakan(k);
          if (s < 3) k.ke(s + 1);
        }
      }
    });
  });

  for (final (nama, ukuran, skala) in const [('HP kecil', Size(320, 640), 1.0), ('HP huruf besar', Size(390, 800), 1.6), ('laptop', Size(1280, 720), 1.0)]) {
    testWidgets('empat langkah tampil tanpa meluber: $nama', (tester) async {
      tester.view.physicalSize = ukuran;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      for (final mode in ModeSesi.values) {
        for (final isi in contoh) {
          final k = KeadaanSesi(isi)..maju = 3; // semua langkah boleh dibuka
          await tester.pumpWidget(MaterialApp(
            key: UniqueKey(),
            home: MediaQuery(data: MediaQueryData(size: ukuran, textScaler: TextScaler.linear(skala)), child: Scaffold(body: SesiView(keadaan: k, mode: mode, onDiskusi: () {}, onSelesai: () {}))),
          ));
          for (var s = 0; s < 4; s++) {
            // sebelum dikerjakan, lalu sesudah (balikan & penjelasan tampil)
            for (final sudah in [false, true]) {
              if (sudah) kerjakan(k);
              await tester.tap(find.byKey(ValueKey('langkah$s')));
              await tester.pumpAndSettle();
              expect(k.st, s);
              expect(tester.takeException(), isNull, reason: '$nama $mode ${teks(isi['gambar'])} langkah $s sudah=$sudah');
            }
          }
          expect(find.byKey(const ValueKey('diskusi')), findsOneWidget);
        }
      }
    });
  }

  testWidgets('siswa menjalani Matematika lewat layar', (tester) async {
    tester.view.physicalSize = const Size(390, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final k = KeadaanSesi(contoh[0]);
    var pindah = 0;
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: SesiView(keadaan: k, mode: ModeSesi.siswa, onUbah: (l) => pindah += l ? 1 : 0))));
    Future<void> tekan(String kunci) async {
      final f = find.byKey(ValueKey(kunci));
      await tester.ensureVisible(f);
      await tester.pumpAndSettle();
      await tester.tap(f);
      await tester.pumpAndSettle();
    }

    expect(find.byKey(const ValueKey('lanjut')), findsNothing); // muncul sesudah menebak
    await tekan('tebak0');
    await tekan('lanjut');
    expect(k.st, 1);
    kerjakan(k);
    await tekan('langkah1');
    expect(find.textContaining('Kenyataannya lebih manis'), findsOneWidget);
    await tekan('lanjut');
    for (final (i, n) in ['7', '15', '8'].indexed) {
      await tester.ensureVisible(find.byKey(ValueKey('takar$i')));
      await tester.enterText(find.byKey(ValueKey('takar$i')), n);
      await tester.pumpAndSettle();
    }
    await tekan('periksa');
    expect(find.textContaining('selisih yang sama'), findsOneWidget);
    expect(find.byKey(const ValueKey('lanjut')), findsNothing);
    await tekan('tambah0');
    await tekan('tambah0');
    await tekan('periksa');
    await tekan('lanjut');
    expect(k.st, 3);
    expect(pindah, 4); // 3 langkah maju + menekan langkah 2 lagi
  });

  testWidgets('latihan: petunjuk saat salah, alasan saat benar, soal baru hanya sesudah ditekan; kartu tetap terbuka', (tester) async {
    tester.view.physicalSize = const Size(390, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final isi = salinIsi(contoh[2])..['gambar'] = '', k = KeadaanSesi(isi)..maju = 3;
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: SesiView(keadaan: k, mode: ModeSesi.siswa, onUbah: (_) {}))));
    Future<void> tekan(String kunci) async {
      await tester.ensureVisible(find.byKey(ValueKey(kunci)));
      await tester.tap(find.byKey(ValueKey(kunci)));
      await tester.pumpAndSettle();
    }

    await tekan('langkah1');
    await tekan('titik-keyboard');
    await tekan('titik-prosesor');
    expect(find.textContaining('Mengirim ketikan'), findsOneWidget);
    expect(find.textContaining('Menghitung dan menjalankan'), findsOneWidget);

    await tekan('langkah2');
    await tekan('kelompok1');
    expect(find.textContaining('Belum tepat. Alat ini mengirim sesuatu'), findsOneWidget);
    await tekan('kelompok0');
    expect(find.textContaining('Betul. Alat ini membaca kode barang'), findsOneWidget);
    expect(find.text('Pemindai barcode'), findsOneWidget); // soalnya belum berganti
    expect(find.text('Printer struk'), findsNothing);
    await tekan('soalBerikut');
    expect(find.text('Printer struk'), findsOneWidget);
    expect(find.textContaining('Betul.'), findsNothing); // alasan soal lama tidak terbawa
  });

  test('satu diskusi per sesi: materi pasangan diskusi', () {
    Map<String, dynamic> x(String id, String jenis, String sesi) => {'id': id, 'jenis': jenis, 'sesiKey': sesi};
    final semua = [x('B', 'Materi', 'S1'), x('A', 'Materi', 'S1'), x('D', 'Diskusi', 'S1'), x('C', 'Materi', 'S2')];
    List<String> id(Map<String, dynamic> d, Map<String, bool>? terbuka) => [for (final m in materiPasangan(d, semua, terbuka)) teks(m['id'])];
    expect(id(semua[2], null), ['A', 'B']); // daftar tidak tersedia: layar diskusi yang memeriksa
    expect(id(semua[2], {}), isEmpty);
    expect(id(semua[2], {'B': false}), ['B']);
    expect(id(semua[2], {'C': true}), isEmpty);
    expect(id(x('E', 'Diskusi', ''), null), isEmpty);
  });

  testWidgets('diskusi sebelum sesi selesai: hanya ada satu ajakan', (tester) async {
    var tekan = 0;
    final k = KeadaanSesi(salinIsi(contoh[2]));
    Future<void> tampil() => tester.pumpWidget(MaterialApp(home: Scaffold(body: GerbangSesi(key: UniqueKey(), keadaan: k, batas: '2027-01-17 23:59', onMulai: () => tekan++))));
    await tampil();
    expect(find.text('Kerjakan Sesi Interaktif'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
    await tester.tap(find.byKey(const ValueKey('kerjakanSesi')));
    expect(tekan, 1);
    k.maju = 2;
    await tampil();
    expect(find.text('Anda sampai di langkah 3 dari 4.'), findsOneWidget);
    expect(find.text('Lanjutkan Sesi Interaktif'), findsOneWidget);
  });

  testWidgets('akhir sesi: selalu ada tanda selesai dan tombol penutup', (tester) async {
    tester.view.physicalSize = const Size(390, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    for (final (mode, diskusi) in [(ModeSesi.siswa, true), (ModeSesi.siswa, false), (ModeSesi.pratinjau, false)]) {
      var tutup = 0;
      final k = KeadaanSesi(salinIsi(contoh[2]))
        ..maju = 3
        ..st = 3;
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(body: SesiView(key: UniqueKey(), keadaan: k, mode: mode, onUbah: (_) {}, onDiskusi: diskusi ? () {} : null, onSelesai: () => tutup++)),
      ));
      expect(find.byKey(const ValueKey('selesai')), findsNothing);
      final tepat = k.pilihanPutus.indexWhere((x) => teks(x['hasil']) != 'belum');
      await tester.ensureVisible(find.byKey(ValueKey('putus$tepat')));
      await tester.tap(find.byKey(ValueKey('putus$tepat')));
      await tester.pumpAndSettle();
      expect(find.text('Sesi ini selesai'), findsOneWidget);
      expect(find.text('Semua langkah selesai'), findsOneWidget);
      expect(find.byKey(const ValueKey('kembali')), findsNothing);
      expect(find.byKey(const ValueKey('diskusi')), diskusi ? findsOneWidget : findsNothing);
      await tester.ensureVisible(find.byKey(const ValueKey('selesai')));
      await tester.tap(find.byKey(const ValueKey('selesai')));
      expect(tutup, 1);
    }
  });

  testWidgets('AI: draf selalu diperiksa ulang sekali; otomatis gagal, lanjut dengan salin-tempel', (tester) async {
    tester.view.physicalSize = const Size(390, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final kurang = salinIsi(contoh[2])..['diskusi'] = {'tanya': ''};
    final panggilan = <String>[];
    var gagal = false;
    Map<String, dynamic>? hasil;
    Future<dynamic> server(String fn, List<dynamic> a) async {
      if (fn == 'waStafAiStatus') return {'siap': true};
      panggilan.add(fn);
      if (fn == 'waStafSesiDrafAi') {
        if (gagal) throw ApiException('Kuota AI habis.', kode: 'E300', fn: fn);
        return {'isi': peta(a[3]).containsKey('kurang') ? contoh[2] : kurang, 'periksa': ['Tahun 1500']};
      }
      return {'isi': contoh[1], 'periksa': []};
    }

    Future<void> buka() async {
      await tester.pumpWidget(MaterialApp(
        key: UniqueKey(),
        home: Builder(
          builder: (c) => TextButton(
            onPressed: () async => hasil = await Navigator.of(c).push<Map<String, dynamic>>(MaterialPageRoute(builder: (_) => BuatSesiAiScreen(idMapel: 'M', item: const {'id': 'X', 'judul': 'Uji'}, panggil: server))),
            child: const Text('buka'),
          ),
        ),
      ));
      await tester.tap(find.text('buka'));
      await tester.pumpAndSettle();
    }

    await buka();
    await tester.tap(find.text('Buat otomatis'));
    await tester.pumpAndSettle();
    expect(panggilan, ['waStafSesiDrafAi', 'waStafSesiDrafAi']);
    expect(periksaIsi(peta(hasil?['isi'])), isEmpty);

    gagal = true;
    hasil = null;
    panggilan.clear();
    await buka();
    await tester.tap(find.text('Buat otomatis'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Kuota AI habis'), findsOneWidget);
    expect(hasil, isNull);
    await tester.enterText(find.byKey(const ValueKey('tempel')), '{"masalah":{}}');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Pakai hasil ini'));
    await tester.pumpAndSettle();
    expect(panggilan.last, 'waStafSesiTempelProses');
    expect(teks(peta(peta(hasil?['isi'])['masalah'])['judul']), contains('Biji kecil'));
  });

  testWidgets('penyunting membuka contoh, mengubah, dan menyimpan', (tester) async {
    tester.view.physicalSize = const Size(390, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    for (final isi in [...contoh, kerangkaSesi()]) {
      Map<String, dynamic>? hasil;
      await tester.pumpWidget(MaterialApp(
        key: UniqueKey(),
        home: PenyuntingSesiScreen(judul: 'Uji', isi: isi, baru: false, ubahKe: 4, simpan: (d, ke) async {
          hasil = {'isi': d, 'ke': ke};
          return ke + 1;
        }),
      ));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.enterText(find.widgetWithText(TextFormField, 'Judul').first, 'Judul baru');
      await tester.pump();
      await tester.tap(find.text('Simpan'));
      await tester.pumpAndSettle();
      expect(hasil?['ke'], 4);
      expect(teks(peta(peta(hasil?['isi'])['masalah'])['judul']), 'Judul baru');
      expect(teks(peta(isi['masalah'])['judul']), isNot('Judul baru')); // isi asal tidak ikut berubah
    }
  });

  /// PNG [w] x [h] untuk uji.
  Future<Uint8List> png(int w, int h) async {
    final r = ui.PictureRecorder();
    ui.Canvas(r)
      ..drawColor(const Color(0xFFE8B04A), BlendMode.src)
      ..drawCircle(Offset(w / 2, h / 2), h / 4, Paint()..color = const Color(0xFF205090));
    final g = await r.endRecording().toImage(w, h);
    return (await g.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();
  }

  testWidgets('gambar unggahan dikecilkan tanpa dipotong dan menjadi JPEG kecil', (tester) async {
    await tester.runAsync(() async {
      for (final (w, h, lw, lh) in const [(1600, 900, 800, 450), (900, 1200, 450, 600), (200, 100, 200, 100)]) {
        final b = await kecilkanGambar(await png(w, h));
        expect(b.sublist(0, 3), [0xff, 0xd8, 0xff]);
        expect(b.length, lessThanOrEqualTo(60 * 1024));
        final g = (await (await ui.instantiateImageCodec(b)).getNextFrame()).image;
        expect((g.width, g.height), (lw, lh));
      }
      await expectLater(kecilkanGambar(Uint8List.fromList([1, 2, 3])), throwsA(anything));
    });
  });

  test('prompt gambar memakai cerita sesi dan tidak membocorkan jawaban', () {
    for (final isi in contoh) {
      final p = promptGambarSesi(isi, 'Judul Materi');
      expect(p, contains('Judul Materi'));
      for (final x in daftarTeks(peta(isi['masalah'])['isi'])) {
        expect(p, contains(x.trim()));
      }
      expect(p, isNot(contains(teks(peta(isi['tebak'])['jawab']))));
    }
    expect(promptGambarSesi(kerangkaSesi(), 'X'), isEmpty);
  });

  testWidgets('gambar unggahan: layar sempit hanya di langkah Cerita, layar lebar di semua langkah', (tester) async {
    ingatGambar('u:uji', (await tester.runAsync(() => png(80, 60)))!);
    addTearDown(tester.view.reset);
    tester.view.devicePixelRatio = 1;
    for (final (ukuran, sesudah) in const [(Size(320, 640), 0), (Size(1280, 720), 1)]) {
      tester.view.physicalSize = ukuran;
      final k = KeadaanSesi({...contoh.first, 'gambar': 'u:uji'})..maju = 3;
      await tester.pumpWidget(MaterialApp(key: UniqueKey(), home: Scaffold(body: SesiView(keadaan: k, mode: ModeSesi.pratinjau))));
      await tester.pumpAndSettle();
      expect(find.byType(Image), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('langkah1')));
      await tester.pumpAndSettle();
      expect(find.byType(Image), findsNWidgets(sesudah));
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('penyunting: salin prompt gambar dan gambar unggahan tetap terpilih', (tester) async {
    String? salinan;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (c) async {
      if (c.method == 'Clipboard.setData') salinan = teks(peta(c.arguments)['text']);
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
    ingatGambar('u:uji', (await tester.runAsync(() => png(80, 60)))!);
    await tester.pumpWidget(MaterialApp(
      home: PenyuntingSesiScreen(judul: 'Uji', isi: {...contoh.first, 'gambar': 'u:uji'}, baru: false, ubahKe: 1, unggah: (_) async => 'u:x', simpan: (_, ke) async => ke),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Gambar unggahan'), findsOneWidget);
    expect(find.text('Unggah gambar'), findsOneWidget);
    await tester.tap(find.text('Salin prompt gambar'));
    await tester.pump();
    expect(salinan, promptGambarSesi(contoh.first, 'Uji'));
    await tester.pumpAndSettle();
  });
}
