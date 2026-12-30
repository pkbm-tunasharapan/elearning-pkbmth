import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart';

import '../absensi/umum.dart' show mintaTeks;
import '../api.dart';
import '../berkas.dart';
import '../honor/honor.dart' show rp;
import '../referral/referral.dart' show PadTandaTangan;
import '../session.dart';
import '../widgets.dart';
import 'pengunduran.dart';

String? get _t => Sesi.instance.token;

/// Lebar kotak goresan: cukup jelas di cetakan dan tetap kecil untuk disimpan di server.
const double _lebarPad = 480;

/// Kontrak yang boleh dicentang admin: siap dan belum disetujui, atau isinya berubah sehingga perlu kontrak pengganti.
bool bisaDikirim(Map<String, dynamic> t) => t['siap'] == true && (t['beda'] == true || const {'', 'Terkirim', 'Dibaca'}.contains(teks(t['status'])));

/// Keterangan satu baris kontrak di daftar admin.
String statusKontrak(Map<String, dynamic> t) {
  final s = teks(t['status']);
  if (t['beda'] == true) return 'Isi berubah, perlu kirim ulang';
  return switch (s) { '' => 'Belum dikirim', 'Dibaca' => 'Sudah dibaca', _ => s };
}

Color _warna(String s) => switch (s) {
      'Disetujui' => Colors.green,
      'Keberatan' || 'Isi berubah, perlu kirim ulang' => Colors.red,
      'Sudah dibaca' || 'Dibaca' => Colors.blue,
      'Terkirim' => Colors.orange,
      _ => Colors.grey,
    };

/// Menambah kaki kontrak di setiap halaman: judul, nomor halaman, dan dua kotak paraf.
Future<List<int>> kakiKontrak(List<int> pdf, Map<String, dynamic> kaki) async {
  PdfBitmap? gambar(Object? uri) {
    final s = teks(uri), i = s.indexOf('base64,');
    if (i < 0) return null;
    try {
      return PdfBitmap(base64Decode(s.substring(i + 7)));
    } catch (_) {
      return null;
    }
  }

  final d = PdfDocument(inputBytes: pdf), huruf = PdfStandardFont(PdfFontFamily.helvetica, 7.5), garis = PdfPen(PdfColor(120, 120, 120), width: 0.6);
  final paraf = [gambar(kaki['paraf1']), gambar(kaki['paraf2'])], n = d.pages.count;
  for (var i = 0; i < n; i++) {
    final h = d.pages[i], g = h.graphics, w = h.size.width, y = h.size.height - 60;
    g.drawString('${teks(kaki['teks'])}\nHalaman ${i + 1} dari $n', huruf, bounds: Rect.fromLTWH(46, y + 10, w - 230, 26));
    for (var k = 0; k < 2; k++) {
      final x = w - 46 - 60.0 * (2 - k);
      g.drawRectangle(pen: garis, bounds: Rect.fromLTWH(x, y, 60, 38));
      g.drawString(k == 0 ? 'Paraf Pihak I' : 'Paraf Pihak II', huruf, bounds: Rect.fromLTWH(x + 3, y + 1, 56, 10));
      final p = paraf[k];
      if (p == null || p.width == 0 || p.height == 0) continue;
      final skala = [54 / p.width, 25 / p.height].reduce((a, b) => a < b ? a : b), pw = p.width * skala, ph = p.height * skala;
      g.drawImage(p, Rect.fromLTWH(x + (60 - pw) / 2, y + 12 + (25 - ph) / 2, pw, ph));
    }
  }
  final hasil = await d.save();
  d.dispose();
  return hasil;
}

/// Membuka PDF kontrak, SK, atau surat tugas. [q]: {id, jenis} atau {idTutor} (pratinjau sebelum dikirim).
Future<bool> bukaKontrak(BuildContext context, Map<String, dynamic> q) async {
  final r = await jalankan(context, () async {
    final p = peta(await Api.instance('waStafKontrakPdf', [_t, q], const Duration(minutes: 3)));
    final isi = base64Decode(teks(p['b64'])), kaki = peta(p['kaki']);
    return (nama: teks(p['nama']), isi: kaki.isEmpty ? isi : await kakiKontrak(isi, kaki));
  }, teksProses: 'Menyiapkan dokumen...');
  if (!r.ok || r.data == null || !context.mounted) return false;
  await bukaPdfBytes(context, r.data!.isi, r.data!.nama);
  return true;
}

/// Kotak tanda tangan layar penuh; hasilnya PNG kecil (data URI), null bila dibatalkan.
Future<String?> goresTandaTangan(BuildContext context, String judul) =>
    Navigator.of(context).push<String>(MaterialPageRoute(builder: (_) => PadTandaTangan(judul: judul, lebarMaks: _lebarPad, tombol: 'Gunakan')));

/// Kontrak kerja milik tutor. [wajib]: satu-satunya layar sampai kontraknya disetujui atau diajukan keberatan.
class KontrakSayaScreen extends StatefulWidget {
  const KontrakSayaScreen({super.key, this.wajib = false});
  final bool wajib;

  @override
  State<KontrakSayaScreen> createState() => _KontrakSayaScreenState();
}

class _KontrakSayaScreenState extends State<KontrakSayaScreen> {
  final _nik = TextEditingController(), _alamat = TextEditingController();
  Map<String, dynamic>? _d;
  String _galat = '';
  bool _setuju = false;

  @override
  void initState() {
    super.initState();
    _muat();
  }

  @override
  void dispose() {
    _nik.dispose();
    _alamat.dispose();
    super.dispose();
  }

  void _pasang(Map<String, dynamic> r) {
    if (_nik.text.isEmpty) _nik.text = teks(r['nik']);
    if (_alamat.text.isEmpty) _alamat.text = teks(r['alamat']);
    setState(() {
      _d = r;
      _galat = '';
    });
    Sesi.instance.aturKontrakWajib(r['wajib'] == true);
  }

  Future<void> _muat() async {
    try {
      final r = peta(await Api.instance('waStafKontrakSaya', [_t], const Duration(minutes: 2)));
      if (mounted) _pasang(r);
    } on ApiException catch (e) {
      if (mounted) setState(() => _galat = e.ramah);
    }
  }

  Future<void> _buka(Map<String, dynamic> x, String jenis) async {
    final ok = await bukaKontrak(context, {'id': teks(x['id']), 'jenis': jenis});
    if (ok && mounted && teks(x['dibaca']).isEmpty) await _muat();
  }

  Future<void> _kirim(Map<String, dynamic> x) async {
    final ttd = await goresTandaTangan(context, 'Tanda tangan');
    if (ttd == null || !mounted) return;
    final paraf = await goresTandaTangan(context, 'Paraf untuk setiap halaman');
    if (paraf == null || !mounted) return;
    final isi = {'id': teks(x['id']), 'setuju': _setuju, 'nik': _nik.text.trim(), 'alamat': _alamat.text.trim(), 'ttd': ttd, 'paraf': paraf};
    final r = await jalankan(context, () async => peta(await Api.instance('waStafKontrakSetujui', [_t, isi], const Duration(minutes: 3))), teksProses: 'Menyimpan persetujuan...');
    if (!mounted) return;
    if (!r.ok || r.data == null) return _muat();
    kabar(context, 'Kontrak disetujui. SK Pengangkatan dan Surat Tugas sudah terbit, lihat di Profil > Kontrak kerja saya.');
    _pasang(r.data!);
  }

  Future<void> _keberatan(Map<String, dynamic> x) async {
    final al = await mintaTeks(context, 'Ajukan keberatan', label: 'Bagian yang tidak sesuai dan alasannya');
    if (al == null || al.trim().isEmpty || !mounted) return;
    final r = await jalankan(context, () async => peta(await Api.instance('waStafKontrakKeberatanAjukan', [_t, {'id': teks(x['id']), 'alasan': al.trim()}], const Duration(minutes: 2))),
        teksProses: 'Mengirim keberatan...');
    if (!mounted || !r.ok || r.data == null) return;
    kabar(context, 'Keberatan terkirim. Anda akan diberi tahu setelah dijawab.');
    _pasang(r.data!);
  }

  Widget _baris(String k, String v) => Padding(
        padding: const EdgeInsets.only(top: 6),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [SizedBox(width: 96, child: Text(k)), Expanded(child: Text(v, style: const TextStyle(fontWeight: FontWeight.w600)))]),
      );

  Widget _kartu(Map<String, dynamic> x) {
    final status = teks(x['status']), per = peta(x['periode']), tunggu = status == 'Terkirim' || status == 'Dibaca', dibaca = teks(x['dibaca']).isNotEmpty, ganti = peta(x['ganti']);
    final nikSah = _nik.text.trim().length == 16, alamatSah = _alamat.text.trim().length >= 10;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(child: Text('Semester ${teks(per['semester'])} ${teks(per['tahun'])}', style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800))),
            Lencana(tunggu ? 'Menunggu Anda' : status, warna: tunggu ? Colors.orange : _warna(status)),
          ]),
          Text(teks(x['nomor'])),
          if (ganti.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 6), child: Text('Menggantikan kontrak ${teks(ganti['nomor'])}.')),
          _baris('Masa kerja', '${teks(x['mulai'])} s.d. ${teks(x['akhir'])}'),
          _baris('Honor', '${rp(x['honor'])} per bulan'),
          _baris('Kewajiban', '${angka(x['sesi'])} sesi${angka(x['ttm']) > 0 ? ' dan ${angka(x['ttm'])} tatap muka' : ''}'),
          _baris('Mengampu', daftar(x['mapel']).map(peta).map((m) => '${teks(m['mapel'])} ${daftar(m['rombel']).join(', ')} (${teks(m['unit'])})').join('\n')),
          if (teks(x['keberatan']).isNotEmpty) _baris('Keberatan', teks(x['keberatan'])),
          if (teks(x['jawaban']).isNotEmpty) _baris('Jawaban', teks(x['jawaban'])),
          const SizedBox(height: 12),
          Wrap(spacing: 8, runSpacing: 6, children: [
            tunggu && !dibaca
                ? FilledButton.icon(onPressed: () => _buka(x, 'kontrak'), icon: const Icon(Icons.menu_book_rounded, size: 18), label: const Text('Baca kontrak'))
                : OutlinedButton.icon(onPressed: () => _buka(x, 'kontrak'), icon: const Icon(Icons.description_outlined, size: 18), label: const Text('Kontrak')),
            if (teks(x['nomorSk']).isNotEmpty) OutlinedButton.icon(onPressed: () => _buka(x, 'sk'), icon: const Icon(Icons.verified_outlined, size: 18), label: const Text('SK Pengangkatan')),
            if (teks(x['nomorSt']).isNotEmpty) OutlinedButton.icon(onPressed: () => _buka(x, 'st'), icon: const Icon(Icons.assignment_ind_outlined, size: 18), label: const Text('Surat Tugas')),
          ]),
          if (status == 'Keberatan') const Padding(padding: EdgeInsets.only(top: 10), child: Text('Keberatan Anda sedang ditinjau. Sementara itu aplikasi bisa dipakai seperti biasa.')),
          if (tunggu && !dibaca) const Padding(padding: EdgeInsets.only(top: 10), child: Text('Baca kontraknya dulu. Setelah itu formulir persetujuan muncul di sini.')),
          if (tunggu && dibaca) ...[
            const Divider(height: 28),
            TextField(
              controller: _nik,
              keyboardType: TextInputType.number,
              maxLength: 16,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              decoration: const InputDecoration(labelText: 'NIK (16 angka)', border: OutlineInputBorder()),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _alamat,
              minLines: 2,
              maxLines: 4,
              maxLength: 300,
              decoration: const InputDecoration(labelText: 'Alamat lengkap', border: OutlineInputBorder()),
              onChanged: (_) => setState(() {}),
            ),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              value: _setuju,
              onChanged: (v) => setState(() => _setuju = v == true),
              title: const Text('Saya telah membaca, memahami, dan menyetujui seluruh isi kontrak ini beserta lampirannya.'),
            ),
            const SizedBox(height: 8),
            FilledButton.icon(
              style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
              onPressed: _setuju && nikSah && alamatSah ? () => _kirim(x) : null,
              icon: const Icon(Icons.draw_rounded),
              label: const Text('Tanda tangani dan setujui'),
            ),
            const SizedBox(height: 6),
            OutlinedButton(style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(46)), onPressed: () => _keberatan(x), child: const Text('Ajukan keberatan')),
          ],
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final d = _d, list = daftar(d?['data']).map(peta).toList();
    return Scaffold(
      appBar: AppBar(title: const Text('Kontrak Kerja Saya'), actions: [
        if (widget.wajib)
          PopupMenuButton<String>(
            onSelected: (v) {
              if (v == 'keluar') {
                Sesi.instance.keluar();
              } else {
                Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const PengunduranScreen()));
              }
            },
            itemBuilder: (_) => const [PopupMenuItem(value: 'mundur', child: Text('Ajukan pengunduran diri')), PopupMenuItem(value: 'keluar', child: Text('Keluar akun'))],
          ),
      ]),
      body: d == null
          ? (_galat.isEmpty ? const Center(child: CircularProgressIndicator()) : PesanGalat(pesan: _galat, ulangi: _muat))
          : RefreshIndicator(
              onRefresh: _muat,
              child: ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 32), children: [
                if (widget.wajib)
                  const Padding(padding: EdgeInsets.fromLTRB(4, 0, 4, 10), child: Text('Setujui kontrak kerja Anda untuk melanjutkan. Menu lain terbuka lagi setelah kontrak disetujui.')),
                if (list.isEmpty) const Kosong(pesan: 'Belum ada kontrak kerja untuk Anda.', ikon: Icons.description_outlined),
                for (final x in list) _kartu(x),
              ]),
            ),
    );
  }
}

/// Kepala Sekolah menandatangani, Admin mengirim kontrak kerja tutor satu semester.
class KontrakTutorScreen extends StatefulWidget {
  const KontrakTutorScreen({super.key});

  @override
  State<KontrakTutorScreen> createState() => _KontrakTutorScreenState();
}

class _KontrakTutorScreenState extends State<KontrakTutorScreen> {
  Map<String, dynamic>? _d;
  String _galat = '';
  final Set<String> _pilih = {};

  @override
  void initState() {
    super.initState();
    _muat();
  }

  List<Map<String, dynamic>> get _tutor => daftar(_d?['tutor']).map(peta).toList();

  void _pasang(Map<String, dynamic> r) => setState(() {
        _d = r;
        _galat = '';
        _pilih.retainAll(_tutor.where(bisaDikirim).map((t) => teks(t['id'])));
      });

  Future<void> _muat() async {
    try {
      final r = peta(await Api.instance('waStafKontrakData', [_t], const Duration(minutes: 3)));
      if (mounted) _pasang(r);
    } on ApiException catch (e) {
      if (mounted) setState(() => _galat = e.ramah);
    }
  }

  Future<Map<String, dynamic>?> _jalan(String fn, Object? isi, String proses) async {
    final r = await jalankan(context, () async => peta(await Api.instance(fn, [_t, isi], const Duration(minutes: 5))), teksProses: proses);
    if (!mounted || !r.ok || r.data == null) return null;
    _pasang(r.data!);
    return r.data;
  }

  Future<void> _ttd() async {
    final n = angka(_d!['belumTtd']);
    if (!await konfirmasi(context, 'Tanda tangani $n kontrak?',
            'Tanda tangan dan cap Anda dipasang di kontrak, SK Pengangkatan, dan Surat Tugas $n tutor. Bila honor atau mapelnya berubah setelah ini, Anda diminta menandatangani lagi.',
            ya: 'Lanjut paraf') ||
        !mounted) return;
    final paraf = await goresTandaTangan(context, 'Paraf Kepala Sekolah');
    if (paraf == null || !mounted) return;
    if (await _jalan('waStafKontrakTtdSimpan', {'sidik': teks(_d!['sidik']), 'paraf': paraf}, 'Menandatangani...') != null && mounted) kabar(context, 'Kontrak siap dikirim ke tutor.');
  }

  Future<void> _kirim() async {
    final ulang = _tutor.where((t) => _pilih.contains(teks(t['id'])) && t['beda'] != true && teks(t['status']).isNotEmpty).length, baru = _pilih.length - ulang;
    if (!await konfirmasi(
            context,
            'Kirim ke ${_pilih.length} tutor?',
            '${baru > 0 ? '$baru kontrak baru dikirim. Aplikasi tutornya hanya membuka kontrak sampai disetujui, dan mereka diingatkan setiap hari.' : ''}'
                '${baru > 0 && ulang > 0 ? '\n\n' : ''}${ulang > 0 ? '$ulang tutor yang belum menyetujui diingatkan lagi.' : ''}',
            ya: 'Kirim') ||
        !mounted) return;
    final r = await _jalan('waStafKontrakKirim', {'tutor': _pilih.toList()}, 'Mengirim kontrak...');
    if (r == null || !mounted) return;
    final h = peta(r['hasil']), lewat = daftar(h['lewat']);
    setState(_pilih.clear);
    kabar(context, '${angka(h['baru'])} kontrak terkirim, ${angka(h['ingat'])} tutor diingatkan.${lewat.isEmpty ? '' : ' Tidak terkirim: ${lewat.join(', ')}.'}', galat: lewat.isNotEmpty);
  }

  Future<void> _jawab(Map<String, dynamic> t) async {
    final jw = await mintaTeks(context, 'Jawab keberatan ${teks(t['nama'])}', label: 'Jawaban');
    if (jw == null || jw.trim().isEmpty || !mounted) return;
    if (await _jalan('waStafKontrakJawabSimpan', {'id': teks(t['idKontrak']), 'jawaban': jw.trim()}, 'Mengirim jawaban...') != null && mounted) kabar(context, 'Jawaban terkirim. Kontraknya kembali menunggu persetujuan tutor.');
  }

  Future<void> _tarik(Map<String, dynamic> t) async {
    if (!await konfirmasi(context, 'Tarik kontrak ${teks(t['nama'])}?', 'Kontrak ${teks(t['nomor'])} dibatalkan dan aplikasi tutor terbuka lagi. Nomornya tidak dipakai ulang.', ya: 'Tarik') || !mounted) return;
    await _jalan('waStafKontrakBatal', teks(t['idKontrak']), 'Menarik kontrak...');
  }

  Widget _kepala() {
    final d = _d!, ttd = peta(d['ttd']), belum = angka(d['belumTtd']), per = peta(d['periode']), galat = teks(d['galat']);
    final setuju = _tutor.where((t) => teks(t['status']) == 'Disetujui' && t['beda'] != true).length, wajib = _tutor.where((t) => angka(t['kelas']) > 0).length;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Semester ${teks(per['semester'])} ${teks(per['tahun'])}', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
          const SizedBox(height: 4),
          if (galat.isNotEmpty)
            Text(galat)
          else ...[
            Text('$setuju dari $wajib tutor pengampu sudah menyetujui.'),
            const SizedBox(height: 4),
            if (belum == 0 && ttd.isNotEmpty)
              Text('Ditandatangani ${teks(ttd['oleh'])}, ${teks(ttd['pada'])}.')
            else if (belum > 0 && d['ks'] != true)
              Text('$belum kontrak menunggu tanda tangan Kepala Sekolah.')
            else if (belum > 0) ...[
              Text('$belum kontrak menunggu tanda tangan Anda. Periksa dulu lewat tombol Lihat kontrak.'),
              const SizedBox(height: 10),
              FilledButton.icon(onPressed: _ttd, icon: const Icon(Icons.draw_rounded), label: Text('Tanda tangani $belum kontrak')),
            ],
          ],
        ]),
      ),
    );
  }

  Widget _kartu(Map<String, dynamic> t) {
    final id = teks(t['id']), status = statusKontrak(t), asli = teks(t['status']), kirim = _d!['kirim'] == true, bisa = kirim && bisaDikirim(t), alasan = daftar(t['alasan']);
    final mapel = daftar(t['mapel']).map(peta).map((m) => '${teks(m['mapel'])} ${daftar(m['rombel']).join(', ')}').join('; ');
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(4, 8, 12, 10),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Checkbox(value: _pilih.contains(id), onChanged: bisa ? (v) => setState(() => v == true ? _pilih.add(id) : _pilih.remove(id)) : null),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const SizedBox(height: 8),
              Wrap(spacing: 8, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
                Text(teks(t['nama']), style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800)),
                Lencana(status, warna: _warna(status)),
              ]),
              if (mapel.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 4), child: Text('$mapel\n${angka(t['kelas'])} kelas · ${angka(t['ttm'])} tatap muka · ${rp(t['honor'])}/bulan', style: const TextStyle(fontSize: 12.5))),
              if (alasan.isNotEmpty && (asli.isEmpty || t['beda'] == true))
                Padding(padding: const EdgeInsets.only(top: 4), child: Text('Belum bisa dikirim: ${alasan.join('; ')}.', style: TextStyle(fontSize: 12.5, color: Theme.of(context).colorScheme.error))),
              if (asli == 'Disetujui') Padding(padding: const EdgeInsets.only(top: 4), child: Text('Disetujui ${teks(t['disetujui'])}', style: const TextStyle(fontSize: 12.5))),
              if (asli == 'Keberatan') Padding(padding: const EdgeInsets.only(top: 6), child: Text('Keberatan: ${teks(t['keberatan'])}')),
              Wrap(spacing: 4, children: [
                if (angka(t['kelas']) > 0)
                  TextButton(onPressed: () => bukaKontrak(context, asli.isEmpty || t['beda'] == true ? {'idTutor': id} : {'id': teks(t['idKontrak']), 'jenis': 'kontrak'}), child: const Text('Lihat kontrak')),
                if (teks(t['nomorSk']).isNotEmpty) ...[
                  TextButton(onPressed: () => bukaKontrak(context, {'id': teks(t['idKontrak']), 'jenis': 'sk'}), child: const Text('SK')),
                  TextButton(onPressed: () => bukaKontrak(context, {'id': teks(t['idKontrak']), 'jenis': 'st'}), child: const Text('Surat Tugas')),
                ],
                if (kirim && asli == 'Keberatan') TextButton(onPressed: () => _jawab(t), child: const Text('Jawab')),
                if (kirim && const {'Terkirim', 'Dibaca', 'Keberatan'}.contains(asli)) TextButton(onPressed: () => _tarik(t), child: const Text('Tarik')),
              ]),
            ]),
          ),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final d = _d;
    if (d == null) {
      return Scaffold(
        appBar: Navigator.of(context).canPop() ? AppBar(title: const Text('Kontrak Tutor')) : null,
        body: _galat.isEmpty ? const Center(child: CircularProgressIndicator()) : PesanGalat(pesan: _galat, ulangi: _muat),
      );
    }
    final list = _tutor, bisa = d['kirim'] == true ? list.where(bisaDikirim).map((t) => teks(t['id'])).toSet() : <String>{}, semua = bisa.isNotEmpty && _pilih.length == bisa.length;
    return Scaffold(
      appBar: Navigator.of(context).canPop() ? AppBar(title: const Text('Kontrak Tutor')) : null,
      body: RefreshIndicator(
        onRefresh: _muat,
        child: ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 32), children: [
          _kepala(),
          if (bisa.isNotEmpty)
            CheckboxListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 4),
              controlAffinity: ListTileControlAffinity.leading,
              tristate: true,
              value: semua ? true : (_pilih.isEmpty ? false : null),
              onChanged: (_) => setState(() => semua ? _pilih.clear() : _pilih.addAll(bisa)),
              title: Text('Pilih semua (${bisa.length})'),
            ),
          for (final t in list) _kartu(t),
        ]),
      ),
      bottomNavigationBar: _pilih.isEmpty
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                child: FilledButton.icon(style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)), onPressed: _kirim, icon: const Icon(Icons.send_rounded), label: Text('Kirim ke ${_pilih.length} tutor')),
              ),
            ),
    );
  }
}
