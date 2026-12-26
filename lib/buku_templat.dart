import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';

import 'api.dart';
import 'buku_sumber.dart';

/// v1.191.0 - Templat Excel Buku Sumber: satu lembar per jenjang (Paket A/B/C), satu baris per buku.
/// Dibuat dan dibaca di perangkat; tidak lewat Apps Script.

const _kepala = ['Rombel', 'Mata Pelajaran', 'Judul di materi (info)', 'Judul Buku', 'Tautan', 'Keterangan', 'Khusus Tutor'];
const _lebar = [10, 34, 46, 50, 60, 28, 14];

String _esc(String s) =>
    s.replaceAll(RegExp(r'[\x00-\x08\x0B\x0C\x0E-\x1F]'), '').replaceAll('&', '&amp;').replaceAll('<', '&lt;').replaceAll('>', '&gt;').replaceAll('"', '&quot;');

String _buka(String s) => s
    .replaceAllMapped(RegExp(r'&#(x?)([0-9a-fA-F]+);'), (m) => String.fromCharCode(int.parse(m[2]!, radix: m[1] == 'x' ? 16 : 10)))
    .replaceAll('&lt;', '<')
    .replaceAll('&gt;', '>')
    .replaceAll('&quot;', '"')
    .replaceAll('&apos;', "'")
    .replaceAll('&amp;', '&');

/// Nama rombel/mapel disamakan tanpa membedakan huruf besar, spasi, tanda baca, dan kata "Kelas".
String kunciBuku(String rombel, String mapel) {
  String n(String s) => s.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
  return '${n(rombel).replaceFirst('kelas', '')}|${n(mapel)}';
}

String _jenjang(String rombel) {
  final h = RegExp(r'([ABC])\d', caseSensitive: false).firstMatch(rombel)?.group(1)?.toUpperCase();
  return h == null ? 'Lainnya' : 'Paket $h';
}

String _urut(String s) => s.replaceFirst(RegExp(r'^kelas\s+', caseSensitive: false), '').replaceAllMapped(RegExp(r'\d+'), (m) => m[0]!.padLeft(4, '0'));

/// Templat berisi mapel yang boleh diubah pengguna ini, lengkap dengan buku yang sudah tersimpan.
List<int> buatTemplatBuku(List<Map<String, dynamic>> mapel) {
  final lembar = <String, List<List<String>>>{};
  final m2 = [...mapel]..sort((a, b) => '${_urut(teks(a['namaRombel']))}|${teks(a['namaMapel'])}'.compareTo('${_urut(teks(b['namaRombel']))}|${teks(b['namaMapel'])}'));
  for (final m in m2) {
    final baris = lembar.putIfAbsent(_jenjang(teks(m['namaRombel'])), () => [_kepala]);
    final buku = daftar(m['buku']).map(peta).toList(), rujukan = teks(m['rujukan']);
    for (final b in buku.isEmpty ? [<String, dynamic>{'judul': rujukan}] : buku) {
      baris.add([teks(m['namaRombel']), teks(m['namaMapel']), rujukan, teks(b['judul']), teks(b['url']), teks(b['ket']), b['tutorSaja'] == true ? 'Ya' : '']);
    }
  }
  final nama = lembar.keys.toList()..sort();
  final zip = Archive();
  void isi(String path, String s) {
    final b = utf8.encode(s);
    zip.addFile(ArchiveFile(path, b.length, b));
  }

  const x = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n';
  const ns = 'http://schemas.openxmlformats.org/spreadsheetml/2006/main', rel = 'http://schemas.openxmlformats.org/officeDocument/2006/relationships';
  isi('[Content_Types].xml',
      '$x<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/><Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/><Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/>${[for (var i = 1; i <= nama.length; i++) '<Override PartName="/xl/worksheets/sheet$i.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>'].join()}</Types>');
  isi('_rels/.rels', '$x<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="$rel/officeDocument" Target="xl/workbook.xml"/></Relationships>');
  isi('xl/workbook.xml',
      '$x<workbook xmlns="$ns" xmlns:r="$rel"><sheets>${[for (var i = 0; i < nama.length; i++) '<sheet name="${_esc(nama[i])}" sheetId="${i + 1}" r:id="rId${i + 1}"/>'].join()}</sheets></workbook>');
  isi('xl/_rels/workbook.xml.rels',
      '$x<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">${[for (var i = 1; i <= nama.length; i++) '<Relationship Id="rId$i" Type="$rel/worksheet" Target="worksheets/sheet$i.xml"/>'].join()}<Relationship Id="rId${nama.length + 1}" Type="$rel/styles" Target="styles.xml"/></Relationships>');
  isi('xl/styles.xml',
      '$x<styleSheet xmlns="$ns"><fonts count="2"><font><sz val="11"/><name val="Calibri"/></font><font><b/><sz val="11"/><color rgb="FFFFFFFF"/><name val="Calibri"/></font></fonts><fills count="3"><fill><patternFill patternType="none"/></fill><fill><patternFill patternType="gray125"/></fill><fill><patternFill patternType="solid"><fgColor rgb="FF4F46B8"/></patternFill></fill></fills><borders count="1"><border/></borders><cellStyleXfs count="1"><xf/></cellStyleXfs><cellXfs count="2"><xf xfId="0" applyAlignment="1"><alignment vertical="top" wrapText="1"/></xf><xf fontId="1" fillId="2" xfId="0" applyFont="1" applyFill="1"/></cellXfs></styleSheet>');
  for (var i = 0; i < nama.length; i++) {
    final b = lembar[nama[i]]!;
    isi('xl/worksheets/sheet${i + 1}.xml',
        '$x<worksheet xmlns="$ns"><sheetViews><sheetView workbookViewId="0"><pane xSplit="2" ySplit="1" topLeftCell="C2" activePane="bottomRight" state="frozen"/></sheetView></sheetViews><cols>${[for (var k = 0; k < _lebar.length; k++) '<col min="${k + 1}" max="${k + 1}" width="${_lebar[k]}" customWidth="1"/>'].join()}</cols><sheetData>${[
      for (var r = 0; r < b.length; r++)
        '<row r="${r + 1}">${[
          for (var k = 0; k < b[r].length; k++) '<c r="${String.fromCharCode(65 + k)}${r + 1}" s="${r == 0 ? 1 : 0}" t="inlineStr"><is><t xml:space="preserve">${_esc(b[r][k])}</t></is></c>'
        ].join()}</row>'
    ].join()}</sheetData></worksheet>');
  }
  return ZipEncoder().encode(zip);
}

/// Semua lembar sebagai baris teks. Melempar FormatException bila bukan .xlsx.
List<List<List<String>>> _bacaXlsx(Uint8List b) {
  final Map<String, String> file;
  try {
    file = {
      for (final f in ZipDecoder().decodeBytes(b).files)
        if (f.isFile && f.name.startsWith('xl/') && f.name.endsWith('.xml')) f.name: utf8.decode(f.content as List<int>, allowMalformed: true)
    };
  } catch (_) {
    throw const FormatException('File ini bukan Excel .xlsx.');
  }
  final lembar = file.keys.where((n) => RegExp(r'^xl/worksheets/sheet\d+\.xml$').hasMatch(n)).toList()..sort((a, b) => _urut(a).compareTo(_urut(b)));
  if (lembar.isEmpty) throw const FormatException('File ini bukan Excel .xlsx.');
  String teksT(String s) => RegExp(r'<t(?:\s[^>]*)?>([\s\S]*?)</t>').allMatches(s.replaceAll(RegExp(r'<rPh[\s\S]*?</rPh>'), '')).map((m) => _buka(m[1]!)).join();
  final bersama = [for (final m in RegExp(r'<si>([\s\S]*?)</si>|<si/>').allMatches(file['xl/sharedStrings.xml'] ?? '')) teksT(m[1] ?? '')];
  return [
    for (final n in lembar)
      [
        for (final r in RegExp(r'<row(?:\s[^>]*[^/])?>([\s\S]*?)</row>').allMatches(file[n]!))
          () {
            final sel = <String>[];
            for (final c in RegExp(r'<c\s([^>]*?)(?:/>|>([\s\S]*?)</c>)').allMatches(r[1]!)) {
              final a = c[1]!, isi = c[2] ?? '';
              final huruf = RegExp(r'\br="([A-Z]+)').firstMatch(a)?.group(1) ?? '';
              final k = huruf.isEmpty ? sel.length : huruf.codeUnits.fold<int>(0, (h, u) => h * 26 + u - 64) - 1;
              if (k > 50) continue;
              final jenis = RegExp(r'\bt="(\w+)"').firstMatch(a)?.group(1) ?? '';
              final v = RegExp(r'<v(?:\s[^>]*)?>([\s\S]*?)</v>').firstMatch(isi)?.group(1) ?? '';
              final i = int.tryParse(v) ?? -1;
              while (sel.length <= k) {
                sel.add('');
              }
              sel[k] = (jenis == 'inlineStr' ? teksT(isi) : (jenis == 's' ? (i >= 0 && i < bersama.length ? bersama[i] : '') : _buka(v))).trim();
            }
            return sel;
          }()
      ]
  ];
}

/// Hasil pemeriksaan file: [kirim] siap disimpan, [salah] baris yang ditolak beserta alasannya.
class HasilTemplatBuku {
  final kirim = <Map<String, dynamic>>[];
  final salah = <String>[];
  int baru = 0, berubah = 0, sama = 0, tanpaTautan = 0;
}

/// Mencocokkan isi file dengan mapel yang boleh diubah. Baris tanpa tautan dilewati; tidak ada buku yang dihapus.
/// Buku yang sama dikenali dari tautan, lalu dari judulnya (aturan yang sama dengan bs_staf_unggah).
HasilTemplatBuku bacaTemplatBuku(Uint8List b, List<Map<String, dynamic>> mapel) {
  final h = HasilTemplatBuku(), cari = {for (final m in mapel) kunciBuku(teks(m['namaRombel']), teks(m['namaMapel'])): m};
  final sudah = <String>{};
  var adaKepala = false;
  for (final lembar in _bacaXlsx(b)) {
    if (lembar.isEmpty) continue;
    final kep = lembar.first.map((x) => x.toLowerCase()).toList();
    final k = [for (final x in const ['rombel', 'mata pelajaran', 'judul buku', 'tautan', 'keterangan', 'khusus tutor']) kep.indexOf(x)];
    if (k.take(4).any((i) => i < 0)) continue;
    adaKepala = true;
    for (final r in lembar.skip(1)) {
      String s(int i) => k[i] >= 0 && k[i] < r.length ? r[k[i]] : '';
      if (s(0).isEmpty && s(1).isEmpty) continue;
      if (s(3).isEmpty) {
        h.tanpaTautan++;
        continue;
      }
      final nama = '${s(0)} ${s(1)}', m = cari[kunciBuku(s(0), s(1))], url = rapikanUrlBuku(s(3));
      final galat = m == null
          ? 'mapel tidak ditemukan atau bukan mapel Anda'
          : s(2).isEmpty
              ? 'judul buku kosong'
              : s(2).length > 200
                  ? 'judul lebih dari 200 huruf'
                  : periksaUrlBuku(url);
      if (galat.isNotEmpty) {
        h.salah.add('$nama: $galat');
        continue;
      }
      final id = teks(m!['idMapel']);
      if (!sudah.add('$id|$url')) continue;
      final ket = s(4).length > 200 ? s(4).substring(0, 200) : s(4), tutor = const {'ya', 'y', '1', 'true'}.contains(s(5).toLowerCase());
      final buku = daftar(m['buku']).map(peta).toList();
      final lama = buku.where((x) => teks(x['url']) == url).firstOrNull ?? buku.where((x) => teks(x['judul']).toLowerCase() == s(2).toLowerCase()).firstOrNull;
      if (lama != null && teks(lama['url']) == url && teks(lama['judul']) == s(2) && teks(lama['ket']) == ket && (lama['tutorSaja'] == true) == tutor) {
        h.sama++;
        continue;
      }
      lama == null ? h.baru++ : h.berubah++;
      h.kirim.add({'idMapel': id, 'nama': nama, 'judul': s(2), 'url': url, 'ket': ket, 'tutorSaja': tutor});
    }
  }
  if (!adaKepala) throw const FormatException('Ini bukan templat Buku Sumber: kolom Rombel, Mata Pelajaran, Judul Buku, dan Tautan tidak ditemukan.');
  return h;
}
