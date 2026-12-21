import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../api.dart';
import '../berkas.dart';
import '../session.dart';
import '../widgets.dart';
import 'nilai_xlsx.dart' show kirimNilaiUnit, pilihJenisNilai;

String? get _t => Sesi.instance.token;

/// Jenis format per siswa (v1.150.0).
enum FormatSiswa { ujian, diskusi }

/// v1.150.0: format nilai PER SISWA (1 siswa x banyak mapel) untuk satu rombel.
/// - [FormatSiswa.ujian]: baris = mapel siswa itu, kolom = UTS | UAS | Ujian Lainnya (+ keterangan masing-masing).
///   [unit] = Koordinator Unit: siswa unitnya saja; nilai dikirim ke tutor pengampu untuk dikonfirmasi.
/// - [FormatSiswa.diskusi]: baris = mapel, kolom = "Sesi N · Smt S" (gabungan semua mapel).
class NilaiPerSiswaScreen extends StatefulWidget {
  const NilaiPerSiswaScreen({super.key, required this.jenis, required this.idRombel, required this.namaRombel, this.unit = false, this.kodeUnit = ''});
  final FormatSiswa jenis;
  final String idRombel;
  final String namaRombel;
  final bool unit;

  /// v1.164.0: ID unit pilihan admin / pimpinan ('' = semua siswa rombel).
  final String kodeUnit;

  @override
  State<NilaiPerSiswaScreen> createState() => _NilaiPerSiswaScreenState();
}

class _NilaiPerSiswaScreenState extends State<NilaiPerSiswaScreen> {
  late Future<Map<String, dynamic>> _data = _muat();
  final _cari = TextEditingController();

  bool get _ujian => widget.jenis == FormatSiswa.ujian;
  String get _awal => _ujian ? (widget.unit ? 'waStafNilaiUnitSiswa' : 'waStafNilaiSiswa') : 'waStafDiskusiSiswa';

  Future<Map<String, dynamic>> _muat() async {
    final args = _ujian
        ? [
            _t,
            {'idRombel': widget.idRombel, if (widget.kodeUnit.isNotEmpty) 'unit': widget.kodeUnit}
          ]
        : [_t, widget.idRombel];
    return peta(await Api.instance('${_awal}Daftar', args, const Duration(minutes: 2)));
  }

  @override
  void dispose() {
    _cari.dispose();
    super.dispose();
  }

  /// Fungsi + argumen server. [s] = siswa, atau null untuk seluruh rombel (v1.151.0). [jenis] hanya untuk leger ujian.
  String get _leger => widget.unit ? 'waStafNilaiUnitLeger' : 'waStafNilaiLeger';

  Future<String?> _jenisLeger(String judul) =>
      pilihJenisNilai(context, judul, 'Leger berisi semua siswa (baris) × semua mapel (kolom) untuk SATU jenis nilai. Saat mengunggah, pilih jenis yang sama dengan file.');

  Future<void> _unduh(Map<String, dynamic>? s) async {
    String? jenis;
    if (s == null && _ujian) {
      jenis = await _jenisLeger('Unduh leger ${widget.namaRombel}');
      if (jenis == null || !mounted) return;
    }
    final String fungsi;
    final List<dynamic> args;
    if (s == null) {
      fungsi = _ujian ? '${_leger}Format' : 'waStafDiskusiRombelUnduh';
      args = _ujian
          ? [
              _t,
              {'idRombel': widget.idRombel, 'jenis': jenis, if (widget.kodeUnit.isNotEmpty) 'unit': widget.kodeUnit}
            ]
          : [_t, widget.idRombel];
    } else {
      fungsi = _ujian ? '${_awal}Format' : 'waStafDiskusiSiswaUnduh';
      args = _ujian
          ? [
              _t,
              {'idRombel': widget.idRombel, 'idWb': teks(s['id']), if (widget.kodeUnit.isNotEmpty) 'unit': widget.kodeUnit}
            ]
          : [_t, widget.idRombel, teks(s['k'])];
    }
    final r = await jalankan(context, () async => peta(await Api.instance(fungsi, args, const Duration(minutes: 5))),
        teksProses: s == null ? 'Menyiapkan format semua siswa ${widget.namaRombel}...' : 'Menyiapkan format ${teks(s['nama'])}...');
    if (!r.ok || r.data == null || !mounted) return;
    await bagikanXlsx(context, base64Decode(teks(r.data!['b64'])), teks(r.data!['nama'], 'Nilai.xlsx'));
    if (!mounted) return;
    final lewat = daftar(r.data!['lewat']).map(teks).toList();
    if (lewat.isNotEmpty) kabar(context, 'Belum ada diskusi berjalan/lewat: ${lewat.join(', ')}.');
  }

  Future<void> _unggah(Map<String, dynamic>? s) async {
    String? jenis;
    if (s == null && _ujian) {
      jenis = await _jenisLeger('Unggah leger ${widget.namaRombel}');
      if (jenis == null || !mounted) return;
    }
    final f = await FilePicker.platform.pickFiles(type: FileType.custom, allowedExtensions: const ['xlsx'], withData: true);
    if (f == null || f.files.isEmpty || !mounted) return;
    final x = f.files.first;
    if (x.size > 4 * 1048576) {
      kabar(context, 'File terlalu besar (maksimal 4 MB).', galat: true);
      return;
    }
    final Uint8List b = x.bytes ?? (x.path != null ? await File(x.path!).readAsBytes() : Uint8List(0));
    if (!mounted) return;
    if (b.isEmpty) {
      kabar(context, 'File tidak bisa dibaca.', galat: true);
      return;
    }
    final String fungsi;
    final List<dynamic> args;
    if (s == null) {
      fungsi = _ujian ? '${_leger}Pratinjau' : 'waStafDiskusiRombelPratinjau';
      args = _ujian
          ? [
              _t,
              {'idRombel': widget.idRombel, 'jenis': jenis, 'b64': base64Encode(b)}
            ]
          : [_t, widget.idRombel, base64Encode(b)];
    } else {
      fungsi = '${_awal}Pratinjau';
      args = _ujian
          ? [
              _t,
              {'idRombel': widget.idRombel, 'idWb': teks(s['id']), 'b64': base64Encode(b)}
            ]
          : [_t, widget.idRombel, base64Encode(b)];
    }
    final h = await jalankan(context, () async => peta(await Api.instance(fungsi, args, const Duration(minutes: 5))), teksProses: 'Memeriksa file...');
    if (!h.ok || h.data == null || !mounted) return;
    final p = h.data!;
    final ubah = daftar(p['ubah']).map(peta).toList();
    final ditolak = daftar(p['ditolak']).map(teks).toList();
    final nama = s == null ? 'semua siswa ${widget.namaRombel}' : teks(p['siswa'], teks(s['nama']));
    if (ubah.isEmpty) {
      await showDialog<void>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('Tidak ada nilai yang berubah'),
          content: SingleChildScrollView(
            child: Text([
              '${angka(p['sama'])} nilai sama dengan yang tersimpan, ${angka(p['kosong'])} dibiarkan kosong.${angka(p['tercatat']) > 0 ? ' ${angka(p['tercatat'])} nilai tercatat (≥ KKM) tetap dipakai.' : ''}',
              if (ditolak.isNotEmpty) 'Ditolak:\n• ${ditolak.join('\n• ')}',
            ].join('\n\n')),
          ),
          actions: [FilledButton(onPressed: () => Navigator.pop(c), child: const Text('Tutup'))],
        ),
      );
      return;
    }
    final judulUjian = s == null ? 'LEGER ${teks(p['label']).toUpperCase()} · ${widget.namaRombel}' : 'NILAI UJIAN · $nama';
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => _DialogPratinjauSiswa(
          kolom: _ujian ? 'nama' : 'label',
          judul: _ujian ? judulUjian : 'NILAI DISKUSI · ${s == null ? widget.namaRombel : nama}',
          sub: '${s == null ? 'Semua siswa × semua mapel' : widget.namaRombel}${teks(p['periode']).isEmpty ? '' : ' · ${teks(p['periode'])}'}',
          p: p,
          ubah: ubah,
          ditolak: ditolak,
          warna: _ujian ? const Color(0xFF0F766E) : const Color(0xFF7C3AED)),
    );
    if (ok != true || !mounted) return;
    if (_ujian && p['ku'] == true) {
      await kirimNilaiUnit(context, teks(p['kunci']), s == null ? 'leger ${widget.namaRombel}' : 'per siswa $nama', fungsi: s == null ? 'waStafNilaiUnitLegerKirim' : 'waStafNilaiUnitSiswaKirim');
      return;
    }
    final String fTerapkan = _ujian ? (s == null ? 'waStafNilaiLegerTerapkan' : 'waStafNilaiSiswaTerapkan') : (s == null ? 'waStafDiskusiRombelTerapkan' : 'waStafDiskusiSiswaTerapkan');
    final r = await jalankan(
      context,
      () async => peta(await Api.instance(fTerapkan, _ujian ? [_t, teks(p['kunci'])] : [_t, widget.idRombel, teks(p['kunci'])], const Duration(minutes: 6))),
      teksProses: 'Menyimpan nilai $nama...',
    );
    if (!r.ok || r.data == null || !mounted) return;
    final tolak2 = daftar(r.data!['ditolak']).map(teks).toList();
    kabar(context, '${angka(r.data!['tersimpan'])} nilai $nama tersimpan.${tolak2.isEmpty ? '' : ' ${tolak2.length} ditolak: ${tolak2.take(3).join('; ')}'}');
  }

  @override
  Widget build(BuildContext context) {
    final judul = _ujian ? 'Format nilai ujian · ${widget.namaRombel}' : 'Templat nilai diskusi · ${widget.namaRombel}';
    return Scaffold(
      appBar: AppBar(title: Text(judul)),
      body: FutureBuilder<Map<String, dynamic>>(
        future: _data,
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
          if (snap.hasError) {
            final e = keGalat(snap.error!);
            return PesanGalat(pesan: e.ramah, kode: e.kodeLengkap, judul: e.judul, ulangi: () => setState(() => _data = _muat()));
          }
          final siswa = daftar(snap.data!['siswa']).map(peta).toList();
          final q = _cari.text.trim().toLowerCase();
          final tampil = siswa.where((s) => q.isEmpty || '${teks(s['nama'])} ${teks(s['nisn'])}'.toLowerCase().contains(q)).toList();
          return RefreshIndicator(
            onRefresh: () async {
              setState(() => _data = _muat());
              await _data;
            },
            child: ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 32), children: [
              Card(
                color: Theme.of(context).colorScheme.primaryContainer,
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Text(_ujian
                      ? 'Satu file untuk satu siswa: baris = mapel siswa itu${widget.unit ? '' : ' yang dapat Anda nilai'}, kolom = NILAI UTS, NILAI UAS, dan NILAI UJIAN LAINNYA '
                          '(masing-masing dengan keterangan). Isi sel kuning, lalu unggah kembali. Pratinjau menampilkan setiap perubahan sebelum disimpan.'
                          '${widget.unit ? ' Nilai dari Koordinator Unit baru sah setelah dikonfirmasi tutor pengampu.' : ''}'
                      : 'Satu file untuk satu siswa: baris = mapel, kolom = setiap diskusi (Sesi · Semester) yang sedang berjalan atau sudah lewat. '
                          'Sel "–" berarti mapel itu tidak punya diskusi pada sesi tersebut. Isi nilai 0–100, lalu unggah kembali.'),
                ),
              ),
              const SizedBox(height: 8),
              // v1.151.0: seluruh rombel dalam satu file (banyak siswa × banyak mapel)
              Card(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('Semua siswa ${widget.namaRombel} (satu file)', style: const TextStyle(fontWeight: FontWeight.w800)),
                    const SizedBox(height: 4),
                    Text(
                        _ujian
                            ? 'Leger per jenis nilai: baris = siswa, kolom = mapel. Tanpa kolom keterangan (keterangan yang sudah ada tetap tersimpan).'
                            : 'Satu baris per siswa × mapel (urut per siswa), kolom = setiap sesi diskusi. Boleh difilter atau diurutkan di Excel.',
                        style: const TextStyle(fontSize: 12.5)),
                    const SizedBox(height: 8),
                    Wrap(spacing: 8, runSpacing: 8, children: [
                      if (bolehUnduh) OutlinedButton.icon(onPressed: () => _unduh(null), icon: const Icon(Icons.download_rounded), label: Text(_ujian ? 'Unduh leger' : 'Unduh templat rombel')),
                      FilledButton.icon(onPressed: () => _unggah(null), icon: const Icon(Icons.upload_file_rounded), label: Text(_ujian ? 'Unggah leger' : 'Unggah templat rombel')),
                    ]),
                  ]),
                ),
              ),
              const SizedBox(height: 8),
              Text('Per siswa · ${siswa.length} siswa · ${angka(snap.data!['mapel'])} mapel', style: const TextStyle(fontWeight: FontWeight.w700)),
              const SizedBox(height: 8),
              TextField(
                controller: _cari,
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(prefixIcon: Icon(Icons.search_rounded), hintText: 'Cari nama atau NISN', isDense: true, border: OutlineInputBorder()),
              ),
              const SizedBox(height: 6),
              if (tampil.isEmpty) const Kosong(pesan: 'Tidak ada siswa.', ikon: Icons.person_search_rounded),
              for (final s in tampil)
                Card(
                  margin: const EdgeInsets.symmetric(vertical: 3),
                  child: ListTile(
                    title: Text(teks(s['nama'])),
                    subtitle: Text('${teks(s['nisn']).isEmpty ? '' : 'NISN ${teks(s['nisn'])} · '}${angka(s['mapel'])} mapel'),
                    trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                      if (bolehUnduh) IconButton(tooltip: 'Unduh format', icon: const Icon(Icons.download_rounded), onPressed: () => _unduh(s)),
                      IconButton(tooltip: 'Unggah nilai', icon: const Icon(Icons.upload_file_rounded), onPressed: () => _unggah(s)),
                    ]),
                  ),
                ),
            ]),
          );
        },
      ),
    );
  }
}

class _DialogPratinjauSiswa extends StatefulWidget {
  const _DialogPratinjauSiswa({required this.kolom, required this.judul, required this.sub, required this.p, required this.ubah, required this.ditolak, required this.warna});
  final String kolom;
  final String judul;
  final String sub;
  final Map<String, dynamic> p;
  final List<Map<String, dynamic>> ubah;
  final List<String> ditolak;
  final Color warna;

  @override
  State<_DialogPratinjauSiswa> createState() => _DialogPratinjauSiswaState();
}

class _DialogPratinjauSiswaState extends State<_DialogPratinjauSiswa> {
  bool _yakin = false;
  int get _jumlah => widget.p['jumlah'] == null ? widget.ubah.length : angka(widget.p['jumlah']);

  @override
  Widget build(BuildContext context) {
    final p = widget.p;
    final timpa = angka(p['timpa']);
    final barisBaru = angka(p['barisBaru']);
    return AlertDialog(
      titlePadding: EdgeInsets.zero,
      title: Container(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 14),
        decoration: BoxDecoration(color: widget.warna, borderRadius: const BorderRadius.vertical(top: Radius.circular(28))),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(widget.judul, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 17)),
          Text(widget.sub, style: const TextStyle(color: Colors.white, fontSize: 12.5)),
        ]),
      ),
      content: SizedBox(
        width: double.maxFinite,
        child: ListView(shrinkWrap: true, children: [
          Text('$_jumlah nilai akan disimpan${timpa > 0 ? ', $timpa di antaranya MENGGANTI nilai lama' : ''}'
              '${barisBaru > 0 ? ', $barisBaru dari diskusi tatap muka' : ''}. ${angka(p['sama'])} sama, ${angka(p['kosong'])} dibiarkan kosong.${angka(p['tercatat']) > 0 ? ' ${angka(p['tercatat'])} nilai tercatat (≥ KKM) tetap dipakai.' : ''}'),
          const SizedBox(height: 8),
          if (_jumlah > widget.ubah.length)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Text('Ditampilkan ${widget.ubah.length} pertama; ${_jumlah - widget.ubah.length} lainnya tetap ikut disimpan.', style: const TextStyle(fontSize: 12, fontStyle: FontStyle.italic)),
            ),
          for (final u in widget.ubah)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Row(children: [
                Expanded(child: Text(teks(u[widget.kolom]), maxLines: 2, overflow: TextOverflow.ellipsis)),
                Text(teks(u['lama']).isEmpty ? '–' : teks(u['lama']), style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant)),
                const Icon(Icons.arrow_right_alt_rounded, size: 18),
                Text(teks(u['baru']), style: const TextStyle(fontWeight: FontWeight.w800)),
              ]),
            ),
          if (widget.ditolak.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text('Tidak disimpan (${widget.ditolak.length}):', style: TextStyle(color: Theme.of(context).colorScheme.error, fontWeight: FontWeight.w700)),
            for (final t in widget.ditolak) Text('• $t', style: const TextStyle(fontSize: 12.5)),
          ],
          const SizedBox(height: 8),
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            value: _yakin,
            onChanged: (v) => setState(() => _yakin = v ?? false),
            title: const Text('Saya sudah memeriksa mapel dan kolomnya', style: TextStyle(fontWeight: FontWeight.w700)),
          ),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Batal')),
        FilledButton(onPressed: _yakin ? () => Navigator.pop(context, true) : null, child: Text('Simpan $_jumlah nilai')),
      ],
    );
  }
}
