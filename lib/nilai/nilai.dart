import 'dart:async';
import 'dart:convert';
import 'dart:ui' as ui;

import 'package:archive/archive.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:qr_flutter/qr_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../absensi/umum.dart';
import '../api.dart';
import '../berkas.dart';
import '../penanda.dart' show keuBaca, keuTulisNilai, nilaiSalinan;
import '../session.dart';
import '../theme.dart';
import '../widgets.dart';
import 'cover_rapor.dart';
import 'zip_cover_biodata.dart';
import 'dokumen_akhir.dart';
import 'nilai_siswa.dart';
import 'nilai_xlsx.dart';
import 'opsi_rapor.dart';
import '../pratinjau/pratinjau_html.dart';

String? get _t => Sesi.instance.token;

double? nilN(dynamic v) {
  if (v == null) return null;
  if (v is num) return v.toDouble();
  final s = '$v'.trim().replaceAll(',', '.');
  return s.isEmpty ? null : double.tryParse(s);
}

String nilT(dynamic v) {
  final n = nilN(v);
  if (n == null) return '–';
  return n == n.roundToDouble() ? n.toInt().toString() : n.toStringAsFixed(1);
}

Color warnaSyarat(BuildContext c, String s) => switch (s) {
      'Memenuhi' => Colors.green,
      'Dispensasi' => const Color(0xFF3B82F6),
      'Kurang' => Theme.of(c).colorScheme.error,
      _ => Theme.of(c).colorScheme.outline,
    };

Color warnaPredikat(BuildContext c, String p) => switch (p) {
      'A' => Colors.green,
      'B' => const Color(0xFF3B82F6),
      'C' => const Color(0xFFE9A23B),
      'D' => Theme.of(c).colorScheme.error,
      _ => Theme.of(c).colorScheme.outline,
    };

String namaProgram(String p) => switch (p.toUpperCase()) {
      'PKT-A' => 'Paket A (setara SD)',
      'PKT-B' => 'Paket B (setara SMP)',
      'PKT-C' => 'Paket C (setara SMA)',
      _ => p,
    };

String _periodeTeks(Map<String, dynamic> p) => 'Semester ${teks(p['semester'])} ${teks(p['tahun'])}';

// ───────────────────────── daftar kelas ─────────────────────────

/// Menu "Nilai & Rapor": pilih kelas → rekap nilai; per rombel → leger, rapor, kartu peserta.
class NilaiRaporScreen extends StatefulWidget {
  const NilaiRaporScreen({super.key});

  @override
  State<NilaiRaporScreen> createState() => _NilaiRaporScreenState();
}

/// Daftar semester untuk dipilih: semester berjalan lalu seluruh semester
/// 2 tahun ajaran sebelumnya (Ganjil berjalan → 5 pilihan, Genap berjalan → 6 pilihan).
List<Map<String, String>> daftarSemester(Map<String, dynamic> kini) {
  final m = RegExp(r'(\d{4})\s*/\s*(\d{4})').firstMatch(teks(kini['tahun']));
  var y1 = m == null ? DateTime.now().year : int.parse(m.group(1)!);
  var genap = teks(kini['semester']) == 'Genap';
  final jumlah = genap ? 6 : 5;
  final out = <Map<String, String>>[];
  for (var i = 0; i < jumlah; i++) {
    out.add({'tahun': '$y1/${y1 + 1}', 'semester': genap ? 'Genap' : 'Ganjil'});
    if (genap) {
      genap = false;
    } else {
      genap = true;
      y1--;
    }
  }
  return out;
}

class _NilaiRaporScreenState extends State<NilaiRaporScreen> {
  String _cari = '';
  Map<String, String>? _per; // null = semester berjalan

  @override
  Widget build(BuildContext context) {
    return Muatan<Map<String, dynamic>>(
      muat: () async => await keuBaca(_t, 'nl_staf_kelas', {}) ?? peta(await Api.instance('waStafNilaiKelas', [_t])), // Tahap 3
      bangun: (context, d, segarkan) {
        final kelas = daftar(d['kelas']).map(peta).where((k) => _cari.isEmpty || '${teks(k['namaRombel'])} ${teks(k['namaMapel'])}'.toLowerCase().contains(_cari)).toList();
        final rapor = daftar(d['rombelRapor']).map(peta).toList();
        final peran = peta(d['peran']);
        final at = peta(d['aturan']);
        // v1.39.1: Dinas Pendidikan hanya melihat semester berjalan
        final semuaSemester = daftarSemester(peta(d['periode']));
        final semester = Sesi.instance.isDinas ? semuaSemester.take(1).toList() : semuaSemester;
        final pilihan = _per ?? semester.first;
        final kini = _per == null || (_per!['tahun'] == semester.first['tahun'] && _per!['semester'] == semester.first['semester']);
        final rombel = <String, List<Map<String, dynamic>>>{};
        for (final k in kelas) {
          rombel.putIfAbsent(teks(k['idRombel']), () => []).add(k);
        }
        final ids = rombel.keys.toList()..sort((a, b) => teks(rombel[a]!.first['namaRombel']).compareTo(teks(rombel[b]!.first['namaRombel'])));
        final b = peta(at['bobot']);
        return RefreshIndicator(
          onRefresh: segarkan,
          child: ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 32), children: [
            DropdownButtonFormField<int>(
              initialValue: semester.indexWhere((x) => x['tahun'] == pilihan['tahun'] && x['semester'] == pilihan['semester']).clamp(0, semester.length - 1).toInt(),
              decoration: const InputDecoration(labelText: 'Semester', prefixIcon: Icon(Icons.date_range_rounded)),
              items: [for (var i = 0; i < semester.length; i++) DropdownMenuItem(value: i, child: Text('${semester[i]['semester']} ${semester[i]['tahun']}${i == 0 ? ' (berjalan)' : ''}'))],
              onChanged: (i) => setState(() => _per = i == null || i == 0 ? null : semester[i]),
            ),
            const SizedBox(height: 6),
            Text('Nilai akhir = Diskusi ${nilT(b['diskusi'])}% · UTS ${nilT(b['uts'])}% · UAS ${nilT(b['uas'])}% · KKM ${nilT(at['kkm'])} · syarat hadir ≥ ${nilT(at['syaratHadir'])}%',
                style: const TextStyle(fontSize: 12.5)),
            if (rapor.isNotEmpty) ...[
              JudulBagian('Rapor', sub: peran['tutor'] == true ? 'Rombel yang Anda walikan' : 'Semua mapel per rombel'),
              // v1.181.0: cover & biodata per unit (lintas rombel)
              if (_bolehZipRapor)
                Card(
                  child: ListTile(
                    leading: const Icon(Icons.folder_zip_outlined, color: Gaya.ungu),
                    title: const Text('Unduh cover & biodata per unit (ZIP)'),
                    subtitle: const Text('Semua rombel satu unit sekaligus, siswa bisa dipilih'),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () => bukaZipCoverUnit(context),
                  ),
                ),
              Card(
                child: Column(children: [
                  for (final r in rapor)
                    ListTile(
                      leading: const Icon(Icons.assignment_ind_rounded, color: Gaya.ungu),
                      title: Text('Rapor ${teks(r['nama'])}'),
                      subtitle: Text(namaProgram(teks(r['program']))),
                      trailing: peran['kartu'] == true
                          ? IconButton(tooltip: 'Kartu peserta ujian', icon: const Icon(Icons.badge_outlined), onPressed: () => cetakKartuPeserta(context, teks(r['id'])))
                          : const Icon(Icons.chevron_right_rounded),
                      onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => RaporRombelScreen(idRombel: teks(r['id']), nama: teks(r['nama']), per: _per))),
                    ),
                ]),
              ),
            ],
            JudulBagian('Leger nilai mapel', sub: peran['tutor'] == true ? 'Mapel yang Anda ampu' : 'Semua mapel'),
            TextField(
              decoration: const InputDecoration(prefixIcon: Icon(Icons.search_rounded), hintText: 'Cari rombel atau mapel', isDense: true),
              onChanged: (v) => setState(() => _cari = v.trim().toLowerCase()),
            ),
            if (ids.isEmpty) const Kosong(pesan: 'Belum ada mapel yang Anda ampu.', ikon: Icons.grading_rounded),
            for (final id in ids) ...[
              JudulBagian(
                teks(rombel[id]!.first['namaRombel']),
                sub: namaProgram(teks(rombel[id]!.first['program'])),
                // v1.145.0: unduh format semua mapel rombel ini (.zip, satu .xlsx per mapel)
                // v1.150.0: format per siswa (1 siswa x banyak mapel: UTS, UAS, Ujian Lainnya)
                aksi: peran['input'] == true && kini
                    ? PopupMenuButton<String>(
                        tooltip: 'Format nilai rombel ini',
                        icon: const Icon(Icons.table_view_rounded),
                        onSelected: (v) async {
                          final nama = teks(rombel[id]!.first['namaRombel']);
                          if (v == 'zip') {
                            unduhFormatNilaiRombel(context, id, nama);
                          } else {
                            final kodeUnit = await pilihUnitNilai(context);   // v1.164.0
                            if (kodeUnit == null || !context.mounted) return;
                            Navigator.of(context)
                                .push(MaterialPageRoute(builder: (_) => NilaiPerSiswaScreen(jenis: FormatSiswa.ujian, idRombel: id, namaRombel: nama, kodeUnit: kodeUnit)));
                          }
                        },
                        itemBuilder: (_) => [
                          if (bolehUnduh && rombel[id]!.length > 1)
                            const PopupMenuItem(value: 'zip', child: ListTile(dense: true, leading: Icon(Icons.folder_zip_outlined), title: Text('Unduh format semua mapel (.zip)'))),
                          const PopupMenuItem(value: 'siswa', child: ListTile(dense: true, leading: Icon(Icons.person_outline_rounded), title: Text('Format per siswa / semua siswa (leger)'))),
                        ],
                      )
                    : null,
              ),
              Card(
                child: Column(children: [
                  for (final k in rombel[id]!)
                    ListTile(
                      dense: true,
                      leading: const Icon(Icons.menu_book_rounded, color: Gaya.ungu),
                      title: Text(teks(k['namaMapel'])),
                      subtitle: teks(k['namaTutor']).isEmpty ? null : Text(teks(k['namaTutor'])),
                      trailing: const Icon(Icons.chevron_right_rounded),
                      onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => RekapNilaiScreen(kelas: k, peran: peran, per: kini ? null : _per))),
                    ),
                ]),
              ),
            ],
          ]),
        );
      },
    );
  }
}

/// v1.180.0: jam hitungan salinan nilai. Salinan basi: cetak & input menunggu data terbaru (rapor tidak boleh memakai nilai lama).
class InfoSalinan extends StatelessWidget {
  const InfoSalinan(this.d, {super.key});
  final Map<String, dynamic> d;

  @override
  Widget build(BuildContext context) {
    final ms = d['dihitung'];
    if (ms is! num) return const SizedBox.shrink();
    final w = DateTime.fromMillisecondsSinceEpoch(ms.toInt()), kini = DateTime.now();
    String dua(int n) => n.toString().padLeft(2, '0');
    final hari = w.year == kini.year && w.month == kini.month && w.day == kini.day ? '' : '${dua(w.day)}/${dua(w.month)} ';
    final basi = d['basi'] == true;
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Text(
          'Data per $hari${dua(w.hour)}.${dua(w.minute)}'
          '${basi ? ' · yang terbaru sedang diambil. Cetak dan input aktif sesudahnya; bila lama tidak berganti, tarik layar ke bawah.' : ''}',
          style: TextStyle(fontSize: 12, color: basi ? Theme.of(context).colorScheme.error : Theme.of(context).colorScheme.onSurfaceVariant)),
    );
  }
}

// ───────────────────────── rekap nilai per kelas ─────────────────────────

class RekapNilaiScreen extends StatefulWidget {
  const RekapNilaiScreen({super.key, required this.kelas, required this.peran, this.per});
  final Map<String, dynamic> kelas;
  final Map<String, dynamic> peran;
  final Map<String, String>? per;

  @override
  State<RekapNilaiScreen> createState() => _RekapNilaiScreenState();
}

class _RekapNilaiScreenState extends State<RekapNilaiScreen> {
  int _v = 0;
  Map<String, dynamic>? _data;
  String _unit = ''; // v1.73.0: leger per unit (staf); tutor otomatis unit penugasannya

  Future<void> _ekspor(bool excel) async {
    final d = _data;
    if (d == null || d['basi'] == true) return kabar(context, 'Tunggu data terbaru selesai dimuat.');
    final k = widget.kelas;
    final nama = 'Leger_${teks(k['namaMapel'])}_${teks(k['namaRombel'])}'.replaceAll(RegExp(r'[^A-Za-z0-9_]+'), '_');
    final pilihan = await _pilihTtd(d);
    if (pilihan == null || !mounted) return;
    if (excel) {
      await bagikanExcel(context, legerMapelHtml(d, excel: true, ttd: pilihan), '$nama.xls');
    } else {
      await htmlKePdf(context, nama: '$nama.pdf', args: [_t, legerMapelHtml(d, ttd: pilihan)]);
    }
  }

  /// v1.92.0: nama yang dicetak: pengampu utama (bawaan) atau koordinator unit (bila leger dicetak per unit).
  /// Pilihan terakhir diingat di perangkat ini.
  Future<String?> _pilihTtd(Map<String, dynamic> d) async {
    if (teks(d['koordinatorUnit']).isEmpty) return 'utama';
    var awal = 'utama';
    try {
      awal = (await SharedPreferences.getInstance()).getString('legerTtd') ?? 'utama';
    } catch (_) {}
    if (!mounted) return null;
    final p = await showDialog<String>(
      context: context,
      builder: (c) => SimpleDialog(title: const Text('Nama yang dicetak'), children: [
        for (final o in [('utama', 'Pengampu utama', teks(d['pengampuUtama'], teks(peta(d['kelas'])['namaTutor'], '-'))), ('koordinator', 'Koordinator unit', teks(d['koordinatorUnit']))])
          ListTile(
            leading: Icon(o.$1 == awal ? Icons.radio_button_checked_rounded : Icons.radio_button_off_rounded),
            title: Text(o.$2),
            subtitle: Text(o.$3),
            onTap: () => Navigator.pop(c, o.$1),
          ),
      ]),
    );
    if (p != null) {
      try {
        await (await SharedPreferences.getInstance()).setString('legerTtd', p);
      } catch (_) {}
    }
    return p;
  }

  Future<void> _input(Map<String, dynamic> d, String jenis) async {
    final ok = await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => InputNilaiScreen(data: d, jenis: jenis, per: widget.per)));
    if (ok == true && mounted) setState(() => _v++);
  }

  Future<void> _detail(Map<String, dynamic> d, Map<String, dynamic> w) async {
    final at = peta(d['aturan']);
    final boleh = d['bolehDispensasi'] == true;
    final dis = peta(w['dispensasi']);
    final aksi = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (c) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(teks(w['nama']), style: Theme.of(c).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
            Text('NISN ${teks(w['nisn'], '-')}${w['terhubung'] == true ? '' : ' · belum terhubung ke akun e-Learning'}', style: const TextStyle(fontSize: 12.5)),
            const SizedBox(height: 10),
            _baris(
                'Kehadiran',
                '${angka(w['hadir'])} / ${angka(w['totalSesi'])} sesi (${w['persen'] == null ? '–' : '${nilT(w['persen'])}%'})'
                    '\nTH.E-Course ${angka(peta(w['hadirOnline'])['hadir'])}/${angka(peta(w['hadirOnline'])['total'])}'
                    '${angka(peta(w['hadirTatapMuka'])['total']) > 0 ? ' · tatap muka ${angka(peta(w['hadirTatapMuka'])['hadir'])}/${angka(peta(w['hadirTatapMuka'])['total'])}' : ''}'),
            _baris('Syarat ujian', teks(w['syarat']) + (dis.isEmpty ? '' : ' — ${teks(dis['alasan'])} (${teks(dis['oleh'])})')),
            _baris('Rata-rata diskusi', '${nilT(w['diskusi'])} (${angka(w['jmlDiskusi'])} jawaban dinilai)'),
            for (final j in ['uts', 'uas'])
              _baris(j.toUpperCase(), () {
                final x = peta(w[j]);
                final parts = <String>[nilT(x['nilai'])];
                if (x['manual'] != null) parts.add('input tutor');
                if (x['online'] != null) parts.add('online ${nilT(x['online'])}');
                return parts.join(' · ');
              }()),
            _baris('Nilai akhir', '${nilT(w['akhir'])} ${teks(w['predikat'])}${w['lengkap'] == true ? '' : ' (sementara)'} · KKM ${nilT(at['kkm'])}'),
            const SizedBox(height: 12),
            if (boleh && teks(w['syarat']) == 'Kurang')
              FilledButton.icon(onPressed: () => Navigator.pop(c, 'beri'), icon: const Icon(Icons.verified_user_outlined), label: const Text('Beri dispensasi ujian')),
            if (boleh && dis.isNotEmpty) OutlinedButton.icon(onPressed: () => Navigator.pop(c, 'cabut'), icon: const Icon(Icons.remove_moderator_outlined), label: const Text('Cabut dispensasi')),
          ]),
        ),
      ),
    );
    if (!mounted || aksi == null) return;
    if (aksi == 'beri') {
      final alasan = await mintaTeks(context, 'Dispensasi ujian ${teks(w['nama'])}', label: 'Alasan (mis. sakit dengan surat dokter)');
      if (alasan == null || !mounted) return;
      final r = await jalankan(
          context,
          () => Api.instance('waStafDispensasiBeri', [
                _t,
                {'idWb': teks(w['idWb']), 'idRombel': teks(widget.kelas['idRombel']), 'kodeMapel': teks(widget.kelas['kodeMapel']), 'jenis': '', 'alasan': alasan, ...?widget.per}
              ]),
          teksProses: 'Menyimpan dispensasi...');
      if (r.ok && mounted) setState(() => _v++);
    } else if (aksi == 'cabut') {
      final r = await jalankan(context, () => Api.instance('waStafDispensasiCabut', [_t, teks(dis['id'])]), teksProses: 'Mencabut...');
      if (r.ok && mounted) setState(() => _v++);
    }
  }

  Widget _baris(String a, String b) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(width: 130, child: Text(a, style: const TextStyle(fontWeight: FontWeight.w600))),
          Expanded(child: Text(b)),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final k = widget.kelas;
    return Scaffold(
      appBar: AppBar(title: Text('Leger ${teks(k['namaMapel'])} · ${teks(k['namaRombel'])}'), actions: [
        if (bolehUnduh) ...[
          IconButton(tooltip: 'PDF', icon: const Icon(Icons.picture_as_pdf_outlined), onPressed: () => _ekspor(false)),
          IconButton(tooltip: 'Excel', icon: const Icon(Icons.grid_on_rounded), onPressed: () => _ekspor(true)),
        ],
      ]),
      body: Muatan<Map<String, dynamic>>(
        key: ValueKey('$_v|$_unit'),
        muat: () async {
          final q = {'idRombel': teks(k['idRombel']), 'kodeMapel': teks(k['kodeMapel']), if (_unit.isNotEmpty) 'unit': _unit, ...?widget.per};
          // sesudah menyimpan (_v > 0) salinan lama tidak ditampilkan: akan tampak seperti gagal tersimpan
          final d = await nilaiSalinan(_t, 'nl_staf_rekap', q, bolehBasi: _v == 0) ?? peta(await Api.instance('waStafNilaiRekap', [_t, q])); // Tahap 3
          _data = d;
          return d;
        },
        bangun: (context, d, segarkan) {
          final wb = daftar(d['wb']).map(peta).toList();
          final at = peta(d['aturan']);
          final cs = Theme.of(context).colorScheme;
          final kurang = wb.where((w) => w['syarat'] == 'Kurang').length;
          return RefreshIndicator(
            onRefresh: segarkan,
            child: ListView(padding: const EdgeInsets.fromLTRB(12, 12, 12, 32), children: [
              Text(_periodeTeks(peta(d['periode'])), style: const TextStyle(fontWeight: FontWeight.w700)),
              InfoSalinan(d),
              if (daftar(d['unitPilihan']).length > 1)
                Wrap(spacing: 6, children: [
                  ChoiceChip(label: const Text('Semua unit'), selected: _unit.isEmpty, onSelected: (_) => setState(() => _unit = '')),
                  for (final u in daftar(d['unitPilihan']).map(peta))
                    ChoiceChip(label: Text(teks(u['nama'])), selected: _unit == teks(u['id']), onSelected: (_) => setState(() => _unit = teks(u['id']))),
                ]),
              if (teks(d['namaUnit']).isNotEmpty) Text('Unit ${teks(d['namaUnit'])} · Tutor Online: ${teks(peta(d['kelas'])['namaTutor'], '-')}', style: const TextStyle(fontSize: 12.5)),
              if (d['terhubungElearning'] != true)
                const Padding(
                    padding: EdgeInsets.only(top: 6), child: Text('Mapel ini belum terhubung ke e-Learning, jadi nilai diskusi dan ujian online belum terbaca.', style: TextStyle(fontSize: 12.5))),
              if (kurang > 0)
                Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text('$kurang warga belajar belum memenuhi syarat kehadiran ${nilT(at['syaratHadir'])}%.', style: TextStyle(color: cs.error, fontSize: 12.5))),
              if (d['bolehInput'] == true && (widget.per == null || d['terbuka'] == true) && d['basi'] != true) ...[
                const SizedBox(height: 8),
                Row(children: [
                  Expanded(child: FilledButton.tonalIcon(onPressed: () => _input(d, 'UTS'), icon: const Icon(Icons.edit_note_rounded), label: const Text('Input UTS'))),
                  const SizedBox(width: 8),
                  Expanded(child: FilledButton.tonalIcon(onPressed: () => _input(d, 'UAS'), icon: const Icon(Icons.edit_note_rounded), label: const Text('Input UAS'))),
                ]),
                // v1.63.0: nilai UPK (ujian kelulusan kelas akhir 6/9/12) bila dilaksanakan offline
                if (RegExp(r'(?:^|\D)(6|9|12)\s*$').hasMatch(teks(peta(d['kelas'])['namaRombel']).trim())) ...[
                  const SizedBox(height: 8),
                  FilledButton.tonalIcon(onPressed: () => _input(d, 'UPK'), icon: const Icon(Icons.school_outlined), label: const Text('Input nilai UPK (ujian tulis)')),
                ],
                if (bolehUnduh && widget.per == null) ...[
                  const SizedBox(height: 8),
                  Row(children: [
                    Expanded(child: OutlinedButton.icon(onPressed: () => unduhFormatNilai(context, widget.kelas), icon: const Icon(Icons.download_rounded), label: const Text('Unduh format .xlsx'))),
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () async {
                          if (await unggahNilaiXlsx(context, widget.kelas) && mounted) setState(() => _v++);
                        },
                        icon: const Icon(Icons.upload_file_rounded),
                        label: const Text('Unggah nilai .xlsx'),
                      ),
                    ),
                  ]),
                ],
              ],
              const SizedBox(height: 8),
              if (wb.isEmpty) const Kosong(pesan: 'Belum ada warga belajar aktif di rombel ini.'),
              Card(
                child: Column(children: [
                  for (final w in wb)
                    ListTile(
                      onTap: () => _detail(d, w),
                      title: Text(teks(w['nama']), maxLines: 1, overflow: TextOverflow.ellipsis),
                      subtitle: Wrap(spacing: 6, runSpacing: 2, crossAxisAlignment: WrapCrossAlignment.center, children: [
                        Lencana('${w['persen'] == null ? '–' : '${nilT(w['persen'])}%'} ${teks(w['syarat']) == 'Belum ada sesi' ? '' : teks(w['syarat'])}'.trim(),
                            warna: warnaSyarat(context, teks(w['syarat']))),
                        Text('D ${nilT(w['diskusi'])} · UTS ${nilT(peta(w['uts'])['nilai'])} · UAS ${nilT(peta(w['uas'])['nilai'])}', style: const TextStyle(fontSize: 12)),
                      ]),
                      trailing: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                        Text(nilT(w['akhir']), style: TextStyle(fontWeight: FontWeight.w800, fontSize: 18, color: warnaPredikat(context, teks(w['predikat'])))),
                        Text(w['akhir'] == null ? '' : '${teks(w['predikat'])}${w['lengkap'] == true ? '' : '*'}', style: const TextStyle(fontSize: 11)),
                      ]),
                    ),
                ]),
              ),
              const Padding(padding: EdgeInsets.only(top: 6), child: Text('* nilai sementara (komponen belum lengkap). Ketuk nama untuk rincian.', style: TextStyle(fontSize: 11.5))),
            ]),
          );
        },
      ),
    );
  }
}

// ───────────────────────── input nilai UTS/UAS ─────────────────────────

class InputNilaiScreen extends StatefulWidget {
  const InputNilaiScreen({super.key, required this.data, required this.jenis, this.per});
  final Map<String, dynamic> data;
  final String jenis;

  /// v1.187.0: semester lama yang belum ditutup; null = semester berjalan.
  final Map<String, String>? per;

  @override
  State<InputNilaiScreen> createState() => _InputNilaiScreenState();
}

class _InputNilaiScreenState extends State<InputNilaiScreen> {
  final _c = <String, TextEditingController>{};
  final _awal = <String, String>{};
  late final List<Map<String, dynamic>> _wb;

  @override
  void initState() {
    super.initState();
    _wb = daftar(widget.data['wb']).map(peta).toList();
    for (final w in _wb) {
      final x = peta(w[widget.jenis.toLowerCase()]);
      final v = x['manual'] == null ? '' : nilT(x['manual']);
      _awal[teks(w['idWb'])] = v;
      _c[teks(w['idWb'])] = TextEditingController(text: v);
    }
  }

  @override
  void dispose() {
    for (final c in _c.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _simpan() async {
    final ubah = [
      for (final w in _wb)
        if (_c[teks(w['idWb'])]!.text.trim() != _awal[teks(w['idWb'])]) {'idWb': teks(w['idWb']), 'nilai': _c[teks(w['idWb'])]!.text.trim()}
    ];
    if (ubah.isEmpty) return kabar(context, 'Tidak ada perubahan.');
    final k = peta(widget.data['kelas']);
    final isi = {'idRombel': teks(k['idRombel']), 'kodeMapel': teks(k['kodeMapel']), 'jenis': widget.jenis, 'nilai': ubah, ...?widget.per};
    final r = await jalankan(context, () async {
      // Tahap 3: Supabase dulu (UTS/UAS), Apps Script bila ditolak
      // semester lama: langsung Apps Script (salinan Supabase hanya semester berjalan)
      final sb = widget.per == null ? await keuTulisNilai(_t, isi) : null;
      return sb ?? peta(await Api.instance('waStafNilaiInput', [_t, isi]));
    }, teksProses: 'Menyimpan nilai...');
    if (!r.ok || !mounted) return;
    final x = peta(r.data);
    final tolak = daftar(x['ditolak']).map((e) => teks(e)).toList();
    if (tolak.isNotEmpty) {
      await showDialog<void>(
        context: context,
        builder: (c) => AlertDialog(
          title: Text('${angka(x['tersimpan'])} nilai tersimpan'),
          content: Text('Tidak disimpan:\n• ${tolak.join('\n• ')}'),
          actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('OK'))],
        ),
      );
    } else {
      kabar(context, '${angka(x['tersimpan'])} nilai ${widget.jenis} tersimpan.');
    }
    if (mounted) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: Text('Input nilai ${widget.jenis}'), actions: [TextButton(onPressed: _simpan, child: const Text('Simpan'))]),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 32), children: [
        Text('Isi untuk ujian kertas / tatap muka (0–100). Nilai yang diisi di sini menggantikan nilai ujian online. Kosongkan untuk memakai nilai online.',
            style: TextStyle(fontSize: 12.5, color: cs.onSurfaceVariant)),
        const SizedBox(height: 8),
        for (final w in _wb)
          Builder(builder: (context) {
            final x = peta(w[widget.jenis.toLowerCase()]);
            final boleh = x['boleh'] != false;
            return Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(teks(w['nama']), style: const TextStyle(fontWeight: FontWeight.w600)),
                    Text(
                      [if (x['online'] != null) 'online ${nilT(x['online'])}', if (!boleh) 'kehadiran ${nilT(w['persen'])}% — belum memenuhi syarat'].join(' · '),
                      style: TextStyle(fontSize: 11.5, color: boleh ? cs.onSurfaceVariant : cs.error),
                    ),
                  ]),
                ),
                SizedBox(
                  width: 84,
                  child: TextField(
                    controller: _c[teks(w['idWb'])],
                    enabled: boleh,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    textAlign: TextAlign.center,
                    decoration: InputDecoration(isDense: true, hintText: x['online'] == null ? '' : nilT(x['online'])),
                  ),
                ),
              ]),
            );
          }),
        const SizedBox(height: 16),
        FilledButton(style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)), onPressed: _simpan, child: const Text('Simpan nilai')),
      ]),
    );
  }
}

// ───────────────────────── leger & rapor ─────────────────────────

/// Cetak rapor: tanya dulu kepala sekolah penanda tangan & tanggal rapor, lalu buat PDF.
Future<void> _cetakRapor(BuildContext context, Map<String, dynamic> d, List<Map<String, dynamic>> wbs, String namaBerkas) async {
  final o = await opsiCetakRapor(context, d);
  if (o == null || !context.mounted) return;
  final s = await _siapkanRapor(context, d, wbs, o);
  if (s == null || !context.mounted) return;
  final data = s.data, siswa = s.siswa;
  // nama berkas memuat semester yang benar-benar dicetak (mis. Rapor_Nama_Genap_2025-2026.pdf)
  final pc = peta(data['periode']);
  final akhiran = '_${teks(pc['semester'])}_${teks(pc['tahun']).replaceAll('/', '-')}';
  final nama = namaBerkas.toLowerCase().endsWith('.pdf') ? '${namaBerkas.substring(0, namaBerkas.length - 4)}$akhiran.pdf' : '$namaBerkas$akhiran.pdf';
  await htmlKePdf(context, nama: nama, args: [_t, raporHtml(data, siswa, opsi: o, watermark: await _watermarkRapor())]);
  if (context.mounted) kabar(context, 'Rapor ${_periodeTeks(pc)} (${teks(peta(data['rombel'])['nama'])}) dibuat.');
}

/// Leger untuk semester pilihan [o] (dimuat ulang bila bukan semester leger [d]) dan siswa [wbs] di dalamnya. null = batal/gagal.
Future<({Map<String, dynamic> data, List<Map<String, dynamic>> siswa})?> _siapkanRapor(
    BuildContext context, Map<String, dynamic> d, List<Map<String, dynamic>> wbs, OpsiRapor o) async {
  var data = d;
  var siswa = wbs;
  final per = peta(d['periode']);
  // semester lain dipilih di dialog: ambil leger periode itu dulu
  if (o.tahun.isNotEmpty && (o.tahun != teks(per['tahun']) || o.semester != teks(per['semester']))) {
    final idRombel = _idRombelKini(d);
    final h = await jalankan<Map<String, dynamic>>(context, () async {
      final x = peta(await Api.instance(
          'waStafLeger',
          [
            _t,
            {'idRombel': idRombel, 'tahun': o.tahun, 'semester': o.semester}
          ],
          const Duration(minutes: 3)));
      if (o.semester == 'Genap' && x['kenaikan'] == null) {
        try {
          x['kenaikan'] = peta(await Api.instance('waStafKenaikanDaftar', [
            _t,
            {'idRombel': idRombel, 'tahun': o.tahun}
          ]));
        } catch (_) {}
      }
      return x;
    }, teksProses: 'Memuat nilai Semester ${o.semester} ${o.tahun}...');
    if (!h.ok || h.data == null || !context.mounted) return null;
    data = h.data!;
    // v1.39.2: admin ditawari mengisi otomatis nilai yang masih kosong (acak KKM–85)
    final terisi = await _tawarIsiOtomatis(context, data);
    if (terisi == null || !context.mounted) return null;
    data = terisi;
    final ids = wbs.map((w) => teks(w['idWb'])).toSet();
    siswa = daftar(data['wb']).map(peta).where((w) => ids.contains(teks(w['idWb']))).toList();
    if (siswa.isEmpty) {
      kabar(context, 'Data warga belajar ini tidak ditemukan pada Semester ${o.semester} ${o.tahun}.', galat: true);
      return null;
    }
  }
  return (data: data, siswa: siswa);
}

bool get _bolehZipRapor => bolehUnduh && (Sesi.instance.isAdmin || Sesi.instance.peran == 'Kepala Sekolah');

String _namaAman(String s) => s.trim().replaceAll(RegExp(r'[\\/:*?"<>|]+'), '_').replaceAll(RegExp(r'\s+'), ' ');

/// v1.176.0 (Admin & Kepala Sekolah): rapor per siswa dalam satu ZIP, satu folder per siswa, disaring per unit.
Future<void> _unduhZipRapor(BuildContext context, Map<String, dynamic> d, String namaRombel) async {
  final pil = await Navigator.of(context).push<({List<Map<String, dynamic>> wb, String unit})>(
      MaterialPageRoute(builder: (_) => _PilihZipRaporScreen(d: d, namaRombel: namaRombel)));
  if (pil == null || pil.wb.isEmpty || !context.mounted) return;
  final o = await opsiCetakRapor(context, d);
  if (o == null || !context.mounted) return;
  final s = await _siapkanRapor(context, d, pil.wb, o);
  if (s == null || !context.mounted) return;
  final pc = peta(s.data['periode']);
  final per = '${teks(pc['semester'])} ${teks(pc['tahun']).replaceAll('/', '-')}';
  final wm = await _watermarkRapor();
  if (!context.mounted) return;
  final maju = ValueNotifier<int>(0), batal = ValueNotifier<bool>(false);
  final total = s.siswa.length;
  showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (c) => PopScope(
      canPop: false,
      child: AlertDialog(
        title: const Text('Membuat rapor'),
        content: ValueListenableBuilder<int>(
          valueListenable: maju,
          builder: (_, n, __) => Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            LinearProgressIndicator(value: total == 0 ? null : n / total),
            const SizedBox(height: 10),
            Text('$n dari $total siswa'),
          ]),
        ),
        actions: [
          ValueListenableBuilder<bool>(
              valueListenable: batal,
              builder: (_, b, __) => TextButton(onPressed: b ? null : () => batal.value = true, child: Text(b ? 'Menghentikan...' : 'Batal'))),
        ],
      ),
    ),
  );
  final arsip = Archive();
  final gagal = <String>[];
  for (var i = 0; i < total && !batal.value; i++) {
    final w = s.siswa[i];
    final nm = _namaAman(teks(w['nama']));
    try {
      final r = peta(await Api.instance('waStafRaporPdf', [_t, raporHtml(s.data, [w], opsi: o, watermark: wm)], const Duration(minutes: 3)));
      final b = base64Decode(teks(r['b64']));
      final folder = '${(i + 1).toString().padLeft(2, '0')}_$nm${teks(w['nisn']).isEmpty ? '' : '_${teks(w['nisn'])}'}';
      arsip.addFile(ArchiveFile('$folder/Rapor_${nm}_$per.pdf', b.length, b));
    } catch (_) {
      gagal.add(teks(w['nama']));
    }
    maju.value = i + 1;
  }
  if (context.mounted) Navigator.of(context, rootNavigator: true).pop();
  if (!context.mounted) return;
  if (batal.value) {
    kabar(context, 'Pembuatan ZIP rapor dibatalkan.');
    return;
  }
  if (arsip.isEmpty) {
    kabar(context, 'Rapor tidak dapat dibuat. Coba lagi.', galat: true);
    return;
  }
  final zip = ZipEncoder().encode(arsip);
  final unit = pil.unit.isEmpty ? '' : '_${_namaAman(pil.unit)}';
  await bukaZipBytes(context, zip, 'Rapor_${_namaAman(teks(peta(s.data['rombel'])['nama'], namaRombel))}${unit}_${per.replaceAll(' ', '_')}.zip');
  if (context.mounted) {
    kabar(context, gagal.isEmpty ? 'ZIP berisi rapor ${arsip.length} siswa.' : 'ZIP berisi ${arsip.length} rapor. Gagal dibuat: ${gagal.join(', ')}.', galat: gagal.isNotEmpty);
  }
}

class _PilihZipRaporScreen extends StatefulWidget {
  const _PilihZipRaporScreen({required this.d, required this.namaRombel});
  final Map<String, dynamic> d;
  final String namaRombel;
  @override
  State<_PilihZipRaporScreen> createState() => _PilihZipRaporScreenState();
}

class _PilihZipRaporScreenState extends State<_PilihZipRaporScreen> {
  late final List<Map<String, dynamic>> _wb = daftar(widget.d['wb']).map(peta).toList();
  late final List<Map<String, dynamic>> _unitPil = daftar(widget.d['unitPilihan']).map(peta).toList();
  String _unit = '';
  final Set<String> _pilih = {};

  List<Map<String, dynamic>> get _tampil => _unit.isEmpty ? _wb : _wb.where((w) => teks(w['unit']) == _unit).toList();

  @override
  void initState() {
    super.initState();
    _pilihSemua(true);
  }

  void _pilihSemua(bool ya) {
    _pilih.clear();
    if (ya) _pilih.addAll(_tampil.map((w) => teks(w['idWb'])));
  }

  @override
  Widget build(BuildContext context) {
    final tampil = _tampil;
    final n = tampil.where((w) => _pilih.contains(teks(w['idWb']))).length;
    final namaUnit = _unit.isEmpty ? '' : teks(_unitPil.firstWhere((u) => teks(u['id']) == _unit, orElse: () => const {})['nama'], _unit);
    return Scaffold(
      appBar: AppBar(title: Text('Unduh rapor ZIP · ${widget.namaRombel}')),
      body: ListView(padding: const EdgeInsets.fromLTRB(12, 12, 12, 96), children: [
        const Text('Pilih unit, lalu centang siswa yang rapornya diunduh. Setiap siswa mendapat satu folder di dalam ZIP.', style: TextStyle(fontSize: 12.5)),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
              onPressed: () => bukaZipCoverUnit(context), icon: const Icon(Icons.badge_outlined), label: const Text('Cover & biodata per unit (semua rombel)')),
        ),
        const SizedBox(height: 8),
        Wrap(spacing: 6, runSpacing: 4, children: [
          ChoiceChip(label: const Text('Semua unit'), selected: _unit.isEmpty, onSelected: (_) => setState(() { _unit = ''; _pilihSemua(true); })),
          for (final u in _unitPil)
            ChoiceChip(label: Text(teks(u['nama'])), selected: _unit == teks(u['id']), onSelected: (_) => setState(() { _unit = teks(u['id']); _pilihSemua(true); })),
        ]),
        const SizedBox(height: 4),
        CheckboxListTile(
          tristate: true,
          value: n == 0 ? false : (n == tampil.length ? true : null),
          onChanged: (_) => setState(() => _pilihSemua(n != tampil.length)),
          title: Text('Pilih semua (${tampil.length} siswa${namaUnit.isEmpty ? '' : ' · $namaUnit'})', style: const TextStyle(fontWeight: FontWeight.w700)),
          controlAffinity: ListTileControlAffinity.leading,
        ),
        const Divider(height: 1),
        for (final w in tampil)
          CheckboxListTile(
            value: _pilih.contains(teks(w['idWb'])),
            onChanged: (v) => setState(() => v == true ? _pilih.add(teks(w['idWb'])) : _pilih.remove(teks(w['idWb']))),
            title: Text(teks(w['nama'])),
            subtitle: Text([teks(w['namaUnit']), if (teks(w['nisn']).isNotEmpty) 'NISN ${teks(w['nisn'])}'].where((x) => x.isNotEmpty).join(' · '),
                style: const TextStyle(fontSize: 12)),
            controlAffinity: ListTileControlAffinity.leading,
            dense: true,
          ),
      ]),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: n == 0 ? null : () => Navigator.pop(context, (wb: tampil.where((w) => _pilih.contains(teks(w['idWb']))).toList(), unit: namaUnit)),
        icon: const Icon(Icons.folder_zip_outlined),
        label: Text('Unduh ZIP ($n siswa)'),
      ),
    );
  }
}

/// Kelas akhir (A6/B9/C12) dan rapor yang dibuka adalah rombel itu sendiri (bukan riwayat kelas lebih rendah).
bool _kelasAkhirKini(Map<String, dynamic> d) => d['lampau'] != true && kelasAkhir(teks(peta(d['rombel'])['nama']));

String _idRombelKini(Map<String, dynamic> d) => teks(peta(d['rombelKini'])['id'], teks(peta(d['rombel'])['id']));

/// v1.39.2 (khusus Admin): semester di luar semester berjalan yang masih punya nilai kosong ditawari diisi otomatis
/// (acak dari KKM sampai 85). Mengembalikan leger terbaru, leger semula (lewati), atau null (batal).
Future<Map<String, dynamic>?> _tawarIsiOtomatis(BuildContext context, Map<String, dynamic> d, {bool paksaTanya = false}) async {
  final kosong = angka(d['kosong']);
  if (!Sesi.instance.isAdmin || d['lampau'] != true || kosong <= 0) return d;
  final at = peta(d['aturan']);
  final kkm = angka(at['kkm']);
  final pilih = await showDialog<String>(
    context: context,
    builder: (c) => AlertDialog(
      icon: const Icon(Icons.auto_fix_high_rounded),
      title: Text('$kosong nilai masih kosong'),
      content: Text('${_periodeTeks(peta(d['periode']))} · ${teks(peta(d['rombel'])['nama'])}\n\n'
          'Isi otomatis nilai UTS/UAS yang kosong dengan angka acak dari KKM ($kkm) sampai ${kkm > 85 ? kkm : 85}? '
          'Nilai yang sudah ada tidak diubah. Hasilnya tersimpan dan tercatat sebagai "Nilai otomatis (admin)".'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c), child: const Text('Batal')),
        if (!paksaTanya) TextButton(onPressed: () => Navigator.pop(c, 'lewati'), child: const Text('Cetak tanpa mengisi')),
        FilledButton(onPressed: () => Navigator.pop(c, 'isi'), child: const Text('Isi otomatis')),
      ],
    ),
  );
  if (pilih == null || !context.mounted) return null;
  if (pilih == 'lewati') return d;
  final per = peta(d['periode']);
  final q = {'idRombel': _idRombelKini(d), 'tahun': teks(per['tahun']), 'semester': teks(per['semester'])};
  final h = await jalankan<Map<String, dynamic>>(context, () async {
    await Api.instance('waAdminNilaiOtomatis', [_t, q, true], const Duration(minutes: 3));
    return peta(await Api.instance('waStafLeger', [_t, q], const Duration(minutes: 3)));
  }, teksProses: 'Mengisi nilai otomatis...');
  if (!h.ok || h.data == null || !context.mounted) return null;
  kabar(context, '$kosong nilai terisi otomatis.');
  return h.data!;
}

/// v1.39.1: pratinjau rapor tanpa unduh/cetak (akun Dinas Pendidikan), semester berjalan saja.
void _pratinjauRapor(BuildContext context, Map<String, dynamic> d, List<Map<String, dynamic>> wbs, String judul) {
  final l = peta(d['lembaga']);
  final html = raporHtml(d, wbs, opsi: OpsiRapor(kepala: teks(l['kepala'])));
  Navigator.of(context)
      .push(MaterialPageRoute(builder: (_) => PratinjauHtmlScreen(judul: judul, html: html, catatan: 'Pratinjau rapor ${_periodeTeks(peta(d['periode']))}: tidak dapat diunduh atau dicetak.')));
}

/// Pilihan cetak untuk satu warga belajar: rapor nilai atau cover & biodata.
Future<void> _pilihCetakWb(BuildContext context, String idRombel, String namaRombel, Map<String, dynamic> d, Map<String, dynamic> w) async {
  if (!bolehUnduh) return;
  final nm = teks(w['nama']);
  final p = await showModalBottomSheet<String>(
    context: context,
    showDragHandle: true,
    builder: (c) => SafeArea(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Padding(padding: const EdgeInsets.fromLTRB(16, 0, 16, 8), child: Text(nm, style: const TextStyle(fontWeight: FontWeight.w800))),
        ListTile(leading: const Icon(Icons.print_rounded), title: const Text('Rapor nilai'), onTap: () => Navigator.pop(c, 'rapor')),
        ListTile(leading: const Icon(Icons.badge_outlined), title: const Text('Cover & biodata'), onTap: () => Navigator.pop(c, 'cover')),
        if (_kelasAkhirKini(d) && teks(peta(d['periode'])['semester']) == 'Genap' && teks(peta(peta(d['kenaikan'])['keputusan'])[teks(w['idWb'])]) == 'Lulus')
          ListTile(leading: const Icon(Icons.verified_outlined), title: const Text('Surat Keterangan Lulus'), onTap: () => Navigator.pop(c, 'skl')),
        if (_kelasAkhirKini(d)) ListTile(leading: const Icon(Icons.list_alt_rounded), title: const Text('Transkrip nilai akhir'), onTap: () => Navigator.pop(c, 'transkrip')),
        const SizedBox(height: 8),
      ]),
    ),
  );
  if (p == null || !context.mounted) return;
  if (p == 'rapor') {
    await _cetakRapor(context, d, [w], 'Rapor_$nm.pdf');
  } else if (p == 'skl') {
    await cetakSkl(context, d, _idRombelKini(d), hanya: [w]);
  } else if (p == 'transkrip') {
    await cetakTranskrip(context, _idRombelKini(d), hanyaIdWb: teks(w['idWb']));
  } else {
    await cetakCoverBiodata(context, idRombel: idRombel, namaRombel: namaRombel, idWb: teks(w['idWb']), nisn: teks(w['nisn']), namaWb: nm);
  }
}

class RaporRombelScreen extends StatelessWidget {
  const RaporRombelScreen({super.key, required this.idRombel, required this.nama, this.per});
  final String idRombel;
  final String nama;
  final Map<String, String>? per;

  void _pilihCetak(BuildContext context, Map<String, dynamic> d, Map<String, dynamic> w) =>
      bolehUnduh ? _pilihCetakWb(context, idRombel, nama, d, w) : _pratinjauRapor(context, d, [w], 'Rapor ${teks(w['nama'])}');

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text('Rapor $nama')),
      body: Muatan<Map<String, dynamic>>(
        muat: () async {
          // v1.180.0: pembukaan pertama dari salinan Supabase; tarik-untuk-segarkan selalu menghitung ulang di Apps Script
          final sb = per == null && Zone.current[Api.zonaMode] == 'cache' ? await nilaiSalinan(_t, 'nl_staf_leger', {'idRombel': idRombel}) : null;
          final d = sb ??
              peta(await Api.instance(
                  'waStafLeger',
                  [
                    _t,
                    {'idRombel': idRombel, ...?per}
                  ],
                  const Duration(minutes: 3)));
          final pr = peta(d['periode']);
          if (teks(pr['semester']) == 'Genap' && d['kenaikan'] == null) {
            try {
              d['kenaikan'] = peta(await Api.instance('waStafKenaikanDaftar', [
                _t,
                {'idRombel': idRombel, 'tahun': teks(pr['tahun'])}
              ]));
            } catch (_) {}
          }
          return d;
        },
        bangun: (context, d, segarkan) {
          final mapel = daftar(d['mapel']).map(peta).toList();
          final wb = daftar(d['wb']).map(peta).toList();
          final at = peta(d['aturan']);
          final wali = teks(peta(d['wali'])['nama']);
          final basi = d['basi'] == true;
          return ListView(padding: const EdgeInsets.fromLTRB(12, 12, 12, 32), children: [
            Text('${_periodeTeks(peta(d['periode']))} · ${namaProgram(teks(peta(d['rombel'])['program']))} · KKM ${nilT(at['kkm'])}', style: const TextStyle(fontWeight: FontWeight.w700)),
            Text('Wali kelas: ${wali.isEmpty ? 'belum ditetapkan' : wali}', style: const TextStyle(fontSize: 12.5)),
            InfoSalinan(d),
            // v1.39.2: semester lampau memakai kelas pada semester itu
            if (d['lampau'] == true)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text('Kelas pada semester ini: ${teks(peta(d['rombel'])['nama'])} (sekarang ${teks(peta(d['rombelKini'])['nama'])}). Rapor dicetak sebagai rapor kelas tersebut.',
                    style: TextStyle(fontSize: 12.5, color: Theme.of(context).colorScheme.primary, fontWeight: FontWeight.w600)),
              ),
            // v1.40.0: data semester ini dari hardcopy (sebelum sistem diterapkan)
            if (teks(d['catatanOffline']).isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Icon(Icons.description_outlined, size: 16),
                  const SizedBox(width: 6),
                  Expanded(child: Text(teks(d['catatanOffline']), style: const TextStyle(fontSize: 12.5))),
                ]),
              ),
            if (daftar(d['tanpaKelas']).isNotEmpty)
              Text('Kelas tidak dapat ditentukan untuk: ${daftar(d['tanpaKelas']).join(', ')}', style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.error)),
            if (Sesi.instance.isAdmin && d['lampau'] == true && angka(d['kosong']) > 0)
              Card(
                margin: const EdgeInsets.only(top: 8),
                color: Theme.of(context).colorScheme.tertiaryContainer,
                child: ListTile(
                  leading: const Icon(Icons.auto_fix_high_rounded),
                  title: Text('${angka(d['kosong'])} nilai UTS/UAS masih kosong'),
                  subtitle: const Text('Khusus admin: isi otomatis acak dari KKM sampai 85.'),
                  trailing: FilledButton(
                    onPressed: () async {
                      final x = await _tawarIsiOtomatis(context, d, paksaTanya: true);
                      if (x != null && !identical(x, d)) await segarkan();
                    },
                    child: const Text('Isi'),
                  ),
                ),
              ),
            const SizedBox(height: 8),
            if (!basi) Wrap(spacing: 8, runSpacing: 6, children: [
              if (bolehUnduh) ...[
                FilledButton.icon(onPressed: () => _cetakRapor(context, d, wb, 'Rapor_${nama}_${tanggalBerkas()}.pdf'), icon: const Icon(Icons.print_rounded), label: const Text('Cetak rapor semua')),
                FilledButton.tonalIcon(
                    onPressed: () => htmlKePdf(context, nama: 'Rekap_Nilai_${nama}_${tanggalBerkas()}.pdf', args: [_t, legerHtml(d)]),
                    icon: const Icon(Icons.picture_as_pdf_outlined),
                    label: const Text('Rekap PDF')),
                FilledButton.tonalIcon(
                    onPressed: () => bagikanExcel(context, legerHtml(d, excel: true), 'Rekap_Nilai_${nama}_${tanggalBerkas()}.xls'),
                    icon: const Icon(Icons.grid_on_rounded),
                    label: const Text('Rekap Excel')),
                if (_bolehZipRapor)
                  FilledButton.tonalIcon(onPressed: () => _unduhZipRapor(context, d, nama), icon: const Icon(Icons.folder_zip_outlined), label: const Text('Unduh rapor ZIP')),
                FilledButton.tonalIcon(onPressed: () => cetakCoverBiodata(context, idRombel: idRombel, namaRombel: nama), icon: const Icon(Icons.badge_outlined), label: const Text('Cover & biodata')),
                FilledButton.tonalIcon(onPressed: () => cetakBeritaAcara(context, d, _idRombelKini(d)), icon: const Icon(Icons.description_outlined), label: const Text('Berita acara')),
                FilledButton.tonalIcon(onPressed: () => cetakDaftarSerah(context, d, _idRombelKini(d), akhir: _kelasAkhirKini(d)), icon: const Icon(Icons.how_to_reg_outlined), label: const Text('Daftar hadir & serah terima')),
                if (_kelasAkhirKini(d) && teks(peta(d['periode'])['semester']) == 'Genap')
                  FilledButton.tonalIcon(onPressed: () => cetakSkl(context, d, _idRombelKini(d)), icon: const Icon(Icons.verified_outlined), label: const Text('SKL')),
                if (_kelasAkhirKini(d))
                  FilledButton.tonalIcon(onPressed: () => cetakTranskrip(context, _idRombelKini(d)), icon: const Icon(Icons.list_alt_rounded), label: const Text('Transkrip nilai')),
              ],
              if (!bolehUnduh)
                FilledButton.icon(onPressed: () => _pratinjauRapor(context, d, wb, 'Rapor $nama'), icon: const Icon(Icons.visibility_rounded), label: const Text('Pratinjau rapor semua')),
              if (d['kenaikan'] != null && !Sesi.instance.isDinas && d['lampau'] != true)
                FilledButton.tonalIcon(
                  onPressed: () async {
                    final ubah = await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => KenaikanScreen(idRombel: idRombel, namaRombel: nama, leger: d)));
                    if (ubah == true) await segarkan();
                  },
                  icon: Icon(peta(peta(d['kenaikan'])['info'])['akhir'] == true ? Icons.school_rounded : Icons.trending_up_rounded),
                  label: Text(peta(peta(d['kenaikan'])['info'])['akhir'] == true ? 'Kelulusan' : 'Kenaikan kelas'),
                ),
            ]),
            const SizedBox(height: 10),
            Card(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: DataTable(
                  showCheckboxColumn: false,
                  columnSpacing: 14,
                  headingRowHeight: 40,
                  dataRowMinHeight: 36,
                  dataRowMaxHeight: 44,
                  columns: [
                    const DataColumn(label: Text('Nama')),
                    for (final m in mapel) DataColumn(numeric: true, label: Tooltip(message: teks(m['nama']), child: Text(teks(m['kode'])))),
                    const DataColumn(numeric: true, label: Text('Rata')),
                    const DataColumn(numeric: true, label: Text('Rank')),
                  ],
                  rows: [
                    for (final w in wb)
                      DataRow(
                        onSelectChanged: basi ? null : (_) => _pilihCetak(context, d, w),
                        cells: [
                          DataCell(SizedBox(width: 150, child: Text(teks(w['nama']), overflow: TextOverflow.ellipsis))),
                          for (final m in mapel)
                            DataCell(Text(nilT(peta(w['nilai'])[teks(m['kode'])]),
                                style: TextStyle(color: (nilN(peta(w['nilai'])[teks(m['kode'])]) ?? 100) < (nilN(at['kkm']) ?? 0) ? Theme.of(context).colorScheme.error : null))),
                          DataCell(Text(nilT(w['rata']), style: const TextStyle(fontWeight: FontWeight.w700))),
                          DataCell(Text(w['peringkat'] == null ? '–' : '${w['peringkat']}')),
                        ],
                      ),
                  ],
                ),
              ),
            ),
            Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(bolehUnduh ? 'Ketuk baris untuk mencetak rapor satu warga belajar.' : 'Ketuk baris untuk melihat rapor satu warga belajar.', style: const TextStyle(fontSize: 11.5))),
          ]);
        },
      ),
    );
  }
}

String _kotaDari(String alamat) {
  final bag = alamat.split(',').map((e) => e.trim()).where((e) => e.isNotEmpty).toList();
  if (bag.isEmpty) return '';
  // v1.124.6: pakai bagian "Kab./Kota ..." bila ada (alamat bisa diakhiri provinsi, mis. "Jawa Barat.")
  final kab = bag.lastWhere((e) => RegExp(r'^(Kab\.?|Kabupaten|Kota)\s', caseSensitive: false).hasMatch(e), orElse: () => bag.last);
  return kab.replaceAll(RegExp(r'[.\s]+$'), '').replaceFirst(RegExp(r'^(Kab\.?|Kabupaten|Kota)\s*', caseSensitive: false), '');
}

String _kop(Map<String, dynamic> l, String judul) =>
    '<div class="kop"><div class="lb">${escHtml(teks(l['nama'], 'PKBM'))}</div><div>NPSN ${escHtml(teks(l['npsn']))} · ${escHtml(teks(l['alamat']))}</div></div><h2>$judul</h2>';

const _cssDok = '.kop{text-align:center;border-bottom:2px solid #333;padding-bottom:6px;margin-bottom:8px}.lb{font-size:15pt;font-weight:bold}'
    'h2{text-align:center;font-size:12pt;margin:6px 0 10px}table{border-collapse:collapse;width:100%}th,td{border:1px solid #555;padding:4px 5px;font-size:9.5pt}'
    'th{font-weight:bold}.c{text-align:center}.id td{border:none;padding:1px 4px}.ttd{width:100%;margin-top:24px}.ttd td{border:none;text-align:center;vertical-align:top;font-size:10pt}'
    '.hal{position:relative;page-break-after:always}.hal:last-child{page-break-after:auto}.kecil{font-size:8.5pt;color:#444}';

String legerHtml(Map<String, dynamic> d, {bool excel = false}) {
  final mapel = daftar(d['mapel']).map(peta).toList();
  final wb = daftar(d['wb']).map(peta).toList();
  final rb = peta(d['rombel']);
  final per = peta(d['periode']);
  final b = StringBuffer();
  if (!excel) b.write(_kop(peta(d['lembaga']), 'LEGER NILAI ${escHtml(teks(rb['nama']).toUpperCase())}'));
  b.write('<p>${escHtml(namaProgram(teks(rb['program'])))} · ${escHtml(_periodeTeks(per))} · KKM ${nilT(peta(d['aturan'])['kkm'])}</p>');
  b.write('<table><tr><th>No</th><th>NISN</th><th>Nama</th>');
  for (final m in mapel) {
    b.write('<th title="${escHtml(teks(m['nama']))}">${escHtml(teks(m['kode']))}</th>');
  }
  b.write('<th>Jumlah</th><th>Rata-rata</th><th>Peringkat</th></tr>');
  var i = 0;
  for (final w in wb) {
    i++;
    b.write('<tr><td class="c">$i</td><td>${excel ? '&#39;' : ''}${escHtml(teks(w['nisn']))}</td><td>${escHtml(teks(w['nama']))}</td>');
    for (final m in mapel) {
      b.write('<td class="c">${nilT(peta(w['nilai'])[teks(m['kode'])])}</td>');
    }
    b.write('<td class="c">${angka(w['n']) > 0 ? nilT(w['jumlah']) : '–'}</td><td class="c">${nilT(w['rata'])}</td><td class="c">${w['peringkat'] ?? '–'}</td></tr>');
  }
  b.write('</table><p class="kecil">Keterangan mapel: ${mapel.map((m) => '${escHtml(teks(m['kode']))} = ${escHtml(teks(m['nama']))}').join('; ')}</p>');
  if (excel) return '<html><head><meta charset="utf-8"></head><body>$b</body></html>';
  return dokumenA4(b.toString(), _cssDok, lanskap: true);
}

/// v1.92.0: nama & jabatan penanda tangan leger. [ttd] 'utama' = pengampu utama (bawaan), 'koordinator' = koordinator unit.
({String nama, String jabatan}) namaTtdLeger(Map<String, dynamic> d, String ttd) {
  final k = peta(d['kelas']);
  if (ttd == 'koordinator' && teks(d['koordinatorUnit']).isNotEmpty) return (nama: teks(d['koordinatorUnit']), jabatan: 'Koordinator Unit');
  return (nama: teks(d['pengampuUtama'], teks(k['namaTutor'])), jabatan: 'Tutor Mata Pelajaran');
}

/// Leger satu mapel (untuk tutor pengampu): komponen nilai tiap warga belajar.
String legerMapelHtml(Map<String, dynamic> d, {bool excel = false, String ttd = 'utama'}) {
  final k = peta(d['kelas']);
  final pt = namaTtdLeger(d, ttd);
  final per = peta(d['periode']);
  final at = peta(d['aturan']);
  final bb = peta(at['bobot']);
  final wb = daftar(d['wb']).map(peta).toList();
  final b = StringBuffer();
  if (!excel) b.write('<h2>LEGER NILAI ${escHtml(teks(k['namaMapel']).toUpperCase())}</h2>');
  b.write(
      '<p>Rombel ${escHtml(teks(k['namaRombel']))}${teks(d['namaUnit']).isEmpty ? '' : ' · Unit ${escHtml(teks(d['namaUnit']))}'} · ${escHtml(namaProgram(teks(k['program'])))} · ${escHtml(_periodeTeks(per))}<br>'
      'Tutor: ${escHtml(teks(d['pengampuUtama'], teks(k['namaTutor'], '-')))} · Bobot Diskusi ${nilT(bb['diskusi'])}%, UTS ${nilT(bb['uts'])}%, UAS ${nilT(bb['uas'])}% · KKM ${nilT(at['kkm'])}</p>');
  b.write('<table><tr><th>No</th><th>NISN</th><th>Nama</th><th>Hadir</th><th>Diskusi</th><th>UTS</th><th>UAS</th><th>Nilai Akhir</th><th>Predikat</th><th>Keterangan</th></tr>');
  var i = 0;
  for (final w in wb) {
    i++;
    final ket = w['akhir'] == null ? 'Belum ada nilai' : (w['lengkap'] != true ? 'Sementara' : (w['tuntas'] == true ? 'Tuntas' : 'Belum tuntas'));
    b.write('<tr><td class="c">$i</td><td>${excel ? '&#39;' : ''}${escHtml(teks(w['nisn']))}</td><td>${escHtml(teks(w['nama']))}</td>'
        '<td class="c">${w['persen'] == null ? '–' : '${nilT(w['persen'])}%'}</td><td class="c">${nilT(w['diskusi'])}</td><td class="c">${nilT(peta(w['uts'])['nilai'])}</td>'
        '<td class="c">${nilT(peta(w['uas'])['nilai'])}</td><td class="c"><b>${nilT(w['akhir'])}</b></td><td class="c">${escHtml(teks(w['predikat']))}</td><td>${escHtml(ket)}</td></tr>');
  }
  b.write('</table>');
  if (excel) return '<html><head><meta charset="utf-8"></head><body>$b</body></html>';
  b.write(
      '<table class="ttd"><tr><td></td><td>${tanggalIni()}<br>${pt.jabatan}<br><br><br><br><b><u>${escHtml(pt.nama.isEmpty ? '..............................' : pt.nama)}</u></b></td></tr></table>');
  return dokumenA4(b.toString(), _cssDok);
}

String _deskripsi(String nama, String p) => switch (p) {
      'A' => 'Menunjukkan penguasaan kompetensi $nama dengan sangat baik.',
      'B' => 'Menunjukkan penguasaan kompetensi $nama dengan baik.',
      'C' => 'Menunjukkan penguasaan kompetensi $nama dengan cukup.',
      'D' => 'Perlu bimbingan lebih lanjut dalam mencapai kompetensi $nama.',
      _ => 'Nilai belum lengkap.',
    };

/// Rapor (satu halaman per WB) dari data leger.
/// [opsi]: kepala sekolah penanda tangan & tanggal rapor (untuk rapor periode lalu); null = data saat ini.
/// v1.79.6: watermark logo samar di tengah setiap halaman rapor (logo kop lembaga).
Future<String> _watermarkRapor() async {
  try {
    final b = (await rootBundle.load('assets/logo_kop.png')).buffer.asUint8List();
    return await watermarkHtml('data:image/png;base64,${base64Encode(b)}', tetap: false);
  } catch (_) {
    return '';
  }
}

String raporHtml(Map<String, dynamic> d, List<Map<String, dynamic>> wbs, {OpsiRapor? opsi, String watermark = ''}) {
  final mapel = daftar(d['mapel']).map(peta).toList();
  final rb = peta(d['rombel']);
  final per = peta(d['periode']);
  final l = peta(d['lembaga']);
  if (opsi != null && opsi.alamat.trim().isNotEmpty) l['alamat'] = opsi.alamat.trim(); // v1.124.5: alamat lama untuk rapor lampau
  final at = peta(d['aturan']);
  final kota = _kotaDari(teks(l['alamat']));
  final kn = teks(per['semester']) == 'Genap' ? peta(d['kenaikan']) : <String, dynamic>{};
  final kepala = opsi != null && opsi.kepala.trim().isNotEmpty ? opsi.kepala.trim() : teks(l['kepala']);
  final nipKepala = opsi?.nip.trim() ?? '';
  final tglTtd = opsi != null && opsi.tanggal.isNotEmpty ? opsi.tanggal : tanggalIni();
  final b = StringBuffer();
  for (final w in wbs) {
    final h = peta(w['kehadiran']);
    // v1.124.8: rapor Genap memakai tata letak & ukuran yang sama dengan Ganjil; hanya kotak keputusan diletakkan di samping ketidakhadiran
    final rapat = kn.isNotEmpty;
    const sela = '<br>';
    b.write('<div class="hal">$watermark${_kop(l, 'LAPORAN HASIL BELAJAR')}');
    b.write('<table class="id"><tr><td>Nama</td><td>: <b>${escHtml(teks(w['nama']))}</b></td><td>Program</td><td>: ${escHtml(namaProgram(teks(rb['program'])))}</td></tr>'
        '<tr><td>NISN</td><td>: ${escHtml(teks(w['nisn'], '-'))}</td><td>Rombel</td><td>: ${escHtml(teks(rb['nama']))}</td></tr>'
        '<tr><td>Lembaga</td><td>: ${escHtml(teks(l['nama']))}</td><td>Semester</td><td>: ${escHtml(teks(per['semester']))} ${escHtml(teks(per['tahun']))}</td></tr></table>$sela');
    b.write('<table><tr><th>No</th><th>Mata Pelajaran</th><th>KKM</th><th>Nilai</th><th>Predikat</th><th>Deskripsi</th></tr>');
    var i = 0;
    for (final m in mapel) {
      i++;
      final n = peta(w['nilai'])[teks(m['kode'])];
      final p = teks(peta(w['predikat'])[teks(m['kode'])]);
      b.write(
          '<tr><td class="c">$i</td><td>${escHtml(teks(m['nama']))}</td><td class="c">${nilT(at['kkm'])}</td><td class="c"><b>${nilT(n)}</b></td><td class="c">${escHtml(p)}</td><td>${escHtml(_deskripsi(teks(m['nama']), p))}</td></tr>');
    }
    // v1.43.0: peringkat dapat disembunyikan (opsi cetak rapor)
    final denganPeringkat = opsi?.peringkat ?? true;
    b.write('<tr><td colspan="3" class="c"><b>Rata-rata</b></td><td class="c"><b>${nilT(w['rata'])}</b></td><td colspan="2">'
        '${denganPeringkat ? 'Peringkat ${w['peringkat'] ?? '–'} dari ${daftar(d['wb']).length}' : ''}</td></tr></table>$sela');
    final hadir = '<table style="width:${rapat ? '100' : '55'}%;margin:0"><tr><th colspan="2">Ketidakhadiran tatap muka</th></tr><tr><td>Sakit</td><td class="c">${angka(h['Sakit'])} hari</td></tr>'
        '<tr><td>Izin</td><td class="c">${angka(h['Izin'])} hari</td></tr><tr><td>Tanpa keterangan</td><td class="c">${angka(h['Alpa'])} hari</td></tr></table>';
    if (rapat) {
      // ketidakhadiran dan keputusan berdampingan (hemat tinggi halaman)
      b.write('<table style="width:100%;margin-top:0"><tr><td style="width:45%;border:none;vertical-align:top;padding:0 8px 0 0">$hadir</td>'
          '<td style="width:55%;border:none;vertical-align:top;padding:0">${_kotakKeputusan(peta(kn['info']), teks(peta(kn['keputusan'])[teks(w['idWb'])]))}</td></tr></table>');
    } else {
      b.write(hadir);
    }
    if (teks(d['catatanOffline']).isNotEmpty) b.write('<p class="kecil">${escHtml(teks(d['catatanOffline']))}</p>');
    // v1.167.3: Orang Tua & Wali Kelas di atas, Kepala di tengah bawah; jarak dirapatkan agar muat satu halaman
    final namaKs = '<b><u>${escHtml(kepala)}</u></b>';
    const pad = 'padding:1px 4px';
    b.write('<table class="ttd" style="page-break-inside:avoid;margin-top:4px"><tr><td style="width:50%;$pad"><br>Orang Tua/Wali<br><br><br>(..............................)</td>'
        '<td style="width:50%;$pad">${escHtml(kota)}${kota.isEmpty ? '' : ', '}${escHtml(tglTtd)}<br>Wali Kelas<br><br><br><b><u>${escHtml(teks(peta(d['wali'])['nama'], '..............................'))}</u></b></td></tr>'
        '<tr><td colspan="2" style="padding:2px 4px 0">Mengetahui,<br>Kepala ${escHtml(teks(l['nama'], 'PKBM'))}<br><br><br><br>${kepala.isEmpty ? '<b><u>..............................</u></b>' : ((opsi?.capTtd ?? true) ? ttdKs(namaKs) : namaKs)}'
        '${nipKepala.isEmpty ? '' : '<br>NIP. ${escHtml(nipKepala)}'}</td></tr></table></div>');
  }
  // v1.167.5: baris tabel rapor dirapatkan agar tanda tangan muat satu halaman di konverter PDF Google
  return dokumenA4(b.toString(), '$_cssDok th,td{padding:2px 5px}.ttd td{line-height:1.25}');
}

const _angkaKata = ['', 'satu', 'dua', 'tiga', 'empat', 'lima', 'enam', 'tujuh', 'delapan', 'sembilan', 'sepuluh', 'sebelas', 'dua belas'];

/// "Kelas 8 (delapan) - Tingkatan III"
String teksKelas(dynamic kelas, dynamic tingkatRomawi) {
  final k = angka(kelas);
  if (k <= 0) return '.........';
  final kata = k < _angkaKata.length ? ' (${_angkaKata[k]})' : '';
  final t = teks(tingkatRomawi);
  return 'kelas $k$kata${t.isEmpty ? '' : ' (Tingkatan $t)'}';
}

/// Kotak keputusan rapor semester Genap: naik/tinggal kelas, atau lulus/tidak lulus untuk kelas akhir.
String _kotakKeputusan(Map<String, dynamic> info, String keputusan) {
  final akhir = info['akhir'] == true;
  final ini = teksKelas(info['kelas'], info['tingkatRomawi']);
  final lanjut = teksKelas(info['kelasBerikut'], info['tingkatBerikutRomawi']);
  final String isi;
  if (akhir) {
    isi = switch (keputusan) {
      'Lulus' => '<b>LULUS</b>',
      'Tidak Lulus' => '<b>TIDAK LULUS</b>',
      _ => '<b>LULUS / TIDAK LULUS</b>*',
    };
  } else {
    isi = switch (keputusan) {
      'Naik' => '<b>NAIK</b> ke ${escHtml(lanjut)}',
      'Tinggal' => '<b>TINGGAL</b> di ${escHtml(ini)}',
      _ => '<b>NAIK</b> ke ${escHtml(lanjut)} / <b>TINGGAL</b> di ${escHtml(ini)}*',
    };
  }
  final belum = keputusan.isEmpty;
  return '<table style="width:100%;margin-top:0"><tr><th style="text-align:left">Keputusan</th></tr><tr><td style="padding:4px 6px;text-align:left">'
      'Berdasarkan pencapaian seluruh kompetensi, peserta didik dinyatakan:<br><span style="font-size:11.5pt">$isi</span>'
      '${belum ? '<br><span style="font-size:8pt">*coret yang tidak perlu</span>' : ''}</td></tr></table>';
}

/// Wali kelas mencentang siapa yang naik kelas (kelas akhir: lulus). Yang tidak dicentang = tinggal / tidak lulus.
class KenaikanScreen extends StatefulWidget {
  const KenaikanScreen({super.key, required this.idRombel, required this.namaRombel, required this.leger});
  final String idRombel;
  final String namaRombel;
  final Map<String, dynamic> leger;

  @override
  State<KenaikanScreen> createState() => _KenaikanScreenState();
}

class _KenaikanScreenState extends State<KenaikanScreen> {
  late final Map<String, dynamic> _kn = peta(widget.leger['kenaikan']);
  late final Map<String, dynamic> _info = peta(_kn['info']);
  late final List<Map<String, dynamic>> _wb = daftar(widget.leger['wb']).map(peta).where((w) => teks(w['idWb']).isNotEmpty).toList()..sort((a, b) => teks(a['nama']).compareTo(teks(b['nama'])));
  late final Set<String> _naik;
  late final bool _baru;

  bool get _akhir => _info['akhir'] == true;
  String get _ya => _akhir ? 'Lulus' : 'Naik';

  @override
  void initState() {
    super.initState();
    final kep = peta(_kn['keputusan']);
    _baru = kep.isEmpty;
    // Belum pernah disimpan: semua dicentang dulu, wali kelas tinggal menghapus centang yang tidak naik.
    _naik = {
      for (final w in _wb)
        if (_baru || teks(kep[teks(w['idWb'])]) == _ya) teks(w['idWb'])
    };
  }

  Future<void> _simpan() async {
    final n = _naik.length, t = _wb.length - n;
    final ok = await konfirmasi(
      context,
      _akhir ? 'Simpan kelulusan?' : 'Simpan kenaikan kelas?',
      _akhir ? '$n lulus, $t tidak lulus.' : '$n naik ke ${teksKelas(_info['kelasBerikut'], _info['tingkatBerikutRomawi'])}, $t tinggal di ${teksKelas(_info['kelas'], _info['tingkatRomawi'])}.',
      ya: 'Simpan',
    );
    if (!ok || !mounted) return;
    final r = await jalankan(
      context,
      () => Api.instance('waStafKenaikanSimpan', [
        _t,
        {
          'idRombel': widget.idRombel,
          'tahun': teks(_kn['tahun']),
          'daftar': [
            for (final w in _wb) {'idWb': teks(w['idWb']), 'nama': teks(w['nama']), 'naik': _naik.contains(teks(w['idWb']))}
          ],
        }
      ]),
      teksProses: 'Menyimpan...',
    );
    if (r.ok && mounted) {
      kabar(context, 'Keputusan tersimpan. Rapor semester Genap kini mencetaknya.');
      Navigator.pop(context, true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final semua = _naik.length == _wb.length;
    return Scaffold(
      appBar: AppBar(title: Text('${_akhir ? 'Kelulusan' : 'Kenaikan kelas'} ${widget.namaRombel}')),
      body: ListView(padding: const EdgeInsets.fromLTRB(12, 12, 12, 100), children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Tahun pelajaran ${teks(_kn['tahun'])} · ${teksKelas(_info['kelas'], _info['tingkatRomawi'])}', style: const TextStyle(fontWeight: FontWeight.w800)),
              const SizedBox(height: 4),
              Text(
                _akhir
                    ? 'Kelas akhir. Centang warga belajar yang LULUS; yang tidak dicentang dicetak TIDAK LULUS.'
                    : 'Centang warga belajar yang NAIK ke ${teksKelas(_info['kelasBerikut'], _info['tingkatBerikutRomawi'])}; yang tidak dicentang dicetak TINGGAL di kelas.',
                style: const TextStyle(fontSize: 12.5),
              ),
              if (angka(_info['kelas']) == 0)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text('Nama rombel tidak memuat kelas (mis. B8). Kelas di rapor dicetak bertitik.', style: TextStyle(fontSize: 12, color: cs.error)),
                ),
              if (_baru)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text('Belum pernah disimpan: semua dicentang sebagai awal.', style: TextStyle(fontSize: 12, color: cs.primary)),
                )
              else if (teks(_kn['oleh']).isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text('Terakhir disimpan oleh ${teks(_kn['oleh'])}', style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant)),
                ),
            ]),
          ),
        ),
        Row(children: [
          Expanded(child: Text('$_ya: ${_naik.length} dari ${_wb.length}', style: const TextStyle(fontWeight: FontWeight.w700))),
          TextButton.icon(
            onPressed: () => setState(() {
              if (semua) {
                _naik.clear();
              } else {
                _naik.addAll(_wb.map((w) => teks(w['idWb'])));
              }
            }),
            icon: Icon(semua ? Icons.remove_done_rounded : Icons.done_all_rounded),
            label: Text(semua ? 'Hapus semua centang' : 'Centang semua'),
          ),
        ]),
        if (_wb.isEmpty) const Kosong(pesan: 'Belum ada warga belajar di rombel ini.'),
        Card(
          child: Column(children: [
            for (final w in _wb)
              CheckboxListTile(
                value: _naik.contains(teks(w['idWb'])),
                onChanged: (v) => setState(() {
                  if (v == true) {
                    _naik.add(teks(w['idWb']));
                  } else {
                    _naik.remove(teks(w['idWb']));
                  }
                }),
                title: Text(teks(w['nama']), maxLines: 1, overflow: TextOverflow.ellipsis),
                subtitle: Text('Rata-rata ${nilT(w['rata'])} · ${_naik.contains(teks(w['idWb'])) ? _ya : (_akhir ? 'Tidak lulus' : 'Tinggal')}',
                    style: TextStyle(fontSize: 12, color: _naik.contains(teks(w['idWb'])) ? null : cs.error)),
              ),
          ]),
        ),
      ]),
      floatingActionButton: _wb.isEmpty || Sesi.instance.isDinas ? null : FloatingActionButton.extended(onPressed: _simpan, icon: const Icon(Icons.save_rounded), label: const Text('Simpan')),
    );
  }
}

// ───────────────────────── kartu peserta ujian ─────────────────────────

Future<String> qrPngB64(String data) async {
  final p = QrPainter(
    data: data,
    version: QrVersions.auto,
    gapless: true,
    eyeStyle: const QrEyeStyle(eyeShape: QrEyeShape.square, color: Colors.black),
    dataModuleStyle: const QrDataModuleStyle(dataModuleShape: QrDataModuleShape.square, color: Colors.black),
  );
  final bd = await p.toImageData(220, format: ui.ImageByteFormat.png);
  return bd == null ? '' : base64Encode(bd.buffer.asUint8List());
}

Future<void> cetakKartuPeserta(BuildContext context, String idRombel) async {
  final r = await jalankan(context, () async => peta(await Api.instance('waStafKartuPeserta', [_t, idRombel])), teksProses: 'Menyiapkan kartu peserta...');
  if (!r.ok || !context.mounted) return;
  final d = r.data!;
  final rb = peta(d['rombel']);
  final per = peta(d['periode']);
  final l = peta(d['lembaga']);
  final jadwal = daftar(d['jadwal']).map(peta).toList();
  final wb = daftar(d['wb']).map(peta).toList();
  if (wb.isEmpty) return kabar(context, 'Rombel ini belum punya warga belajar aktif.', galat: true);
  final b = StringBuffer();
  final jt = StringBuffer('<table class="jd"><tr><th>Tanggal</th><th>Jam</th><th>Ujian</th><th>Tempat</th></tr>');
  for (final j in jadwal.take(12)) {
    jt.write(
        '<tr><td>${escHtml(tglIndo(teks(j['tanggal'])))}</td><td>${escHtml(teks(j['jam']))}</td><td>${escHtml(teks(j['jenis']))} ${escHtml(teks(j['mapel']))}</td><td>${escHtml(teks(j['ruang']))}</td></tr>');
  }
  jt.write('</table>');
  for (final w in wb) {
    final qr = await qrPngB64(teks(w['kode']));
    b.write('<div class="kartu"><div class="kh">KARTU PESERTA UJIAN<br><span>${escHtml(teks(l['nama']))} · ${escHtml(_periodeTeks(per))}</span></div>'
        '<table class="ki"><tr><td class="qr"><img src="data:image/png;base64,$qr"></td><td>'
        '<div class="nm">${escHtml(teks(w['nama']))}</div><div>NISN: ${escHtml(teks(w['nisn'], '-'))}</div><div>No. Peserta: ${escHtml(teks(w['idWb']))}</div>'
        '<div>Rombel: ${escHtml(teks(rb['nama']))} · ${escHtml(namaProgram(teks(rb['program'])))}</div></td></tr></table>'
        '${jadwal.isEmpty ? '<p class="kecil">Jadwal ujian diumumkan kemudian.</p>' : jt}'
        '<div class="ft">Tunjukkan kartu ini (QR) kepada pengawas saat ujian.</div></div>');
  }
  const css =
      '.kartu{border:1.5px solid #333;border-radius:6px;padding:7px;margin:0 0 8px;page-break-inside:avoid;width:48%;display:inline-block;vertical-align:top;margin-right:1.5%;box-sizing:border-box}'
      '.kh{text-align:center;font-weight:bold;font-size:10.5pt;border-bottom:1px solid #999;padding-bottom:3px;margin-bottom:4px}.kh span{font-weight:normal;font-size:8pt}'
      '.ki td{border:none;vertical-align:top;font-size:9pt}.qr img{width:80px;height:80px}.nm{font-weight:bold;font-size:10.5pt}'
      '.jd{border-collapse:collapse;width:100%;margin-top:4px}.jd th,.jd td{border:1px solid #888;font-size:7.5pt;padding:1px 3px}.jd th{font-weight:bold}'
      '.ft{font-size:7.5pt;color:#444;margin-top:3px;text-align:center}.kecil{font-size:8pt}';
  if (!context.mounted) return;
  await htmlKePdf(context, nama: 'Kartu_Peserta_${teks(rb['nama'])}.pdf', args: [_t, dokumenA4(b.toString(), css)]);
}

// ───────────────────────── asesmen tatap muka ─────────────────────────

class AsesmenScreen extends StatefulWidget {
  const AsesmenScreen({super.key});

  @override
  State<AsesmenScreen> createState() => _AsesmenScreenState();
}

class _AsesmenScreenState extends State<AsesmenScreen> {
  int _v = 0;

  Future<void> _ubah(Map<String, dynamic> d, [Map<String, dynamic>? a]) async {
    final ok = await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => FormAsesmen(data: d, a: a)));
    if (ok == true && mounted) setState(() => _v++);
  }

  Future<void> _hapus(Map<String, dynamic> a) async {
    if (!await konfirmasi(context, 'Hapus asesmen?', '${teks(a['jenis'])} ${teks(a['namaMapel'])} · ${teks(a['namaRombel'])} ${tglIndo(teks(a['tanggal']))}', ya: 'Hapus')) return;
    if (!mounted) return;
    final r = await jalankan(context, () => Api.instance('waStafAsesmenHapus', [_t, teks(a['id'])]), teksProses: 'Menghapus...');
    if (r.ok && mounted) setState(() => _v++);
  }

  @override
  Widget build(BuildContext context) {
    return Muatan<Map<String, dynamic>>(
      key: ValueKey(_v),
      muat: () async => peta(await Api.instance('waStafAsesmenDaftar', [_t, {}])),
      bangun: (context, d, segarkan) {
        final as = daftar(d['asesmen']).map(peta).toList();
        final kelola = d['kelola'] == true;
        final hari = tglIso(DateTime.now());
        return Stack(children: [
          RefreshIndicator(
            onRefresh: segarkan,
            child: ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 100), children: [
              Text('Asesmen tatap muka (kertas) · ${_periodeTeks(peta(d['periode']))}', style: const TextStyle(fontWeight: FontWeight.w700)),
              const Text('Ujian online tetap dijadwalkan tutor di menu mapel. Di sini untuk ujian di sekretariat: jadwal, ruang, pengawas dan presensi peserta (pindai kartu).',
                  style: TextStyle(fontSize: 12.5)),
              if (d['kartu'] == true && daftar(d['rombel']).isNotEmpty)
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: () async {
                      final rb = daftar(d['rombel']).map(peta).toList();
                      final id = await showModalBottomSheet<String>(
                        context: context,
                        showDragHandle: true,
                        builder: (c) => SafeArea(
                            child: ListView(shrinkWrap: true, children: [
                          const ListTile(title: Text('Cetak kartu peserta untuk rombel', style: TextStyle(fontWeight: FontWeight.w800))),
                          for (final r in rb) ListTile(title: Text(teks(r['nama'])), onTap: () => Navigator.pop(c, teks(r['id']))),
                        ])),
                      );
                      if (id != null && context.mounted) await cetakKartuPeserta(context, id);
                    },
                    icon: const Icon(Icons.badge_outlined),
                    label: const Text('Cetak kartu peserta ujian'),
                  ),
                ),
              const SizedBox(height: 8),
              if (as.isEmpty) Kosong(pesan: kelola ? 'Belum ada asesmen. Ketuk "Tambah asesmen".' : 'Belum ada asesmen tatap muka.', ikon: Icons.assignment_outlined),
              for (final a in as)
                Card(
                  child: ListTile(
                    onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => PesertaAsesmenScreen(id: teks(a['id'])))).then((_) {
                      if (mounted) setState(() => _v++);
                    }),
                    leading: CircleAvatar(
                      backgroundColor: (teks(a['tanggal']) == hari ? Colors.green : Gaya.ungu).withValues(alpha: 0.12),
                      child: Text(teks(a['jenis']).length > 3 ? teks(a['jenis']).substring(0, 3) : teks(a['jenis']), style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800)),
                    ),
                    title: Text('${teks(a['namaMapel'])} · ${teks(a['namaRombel'])}'),
                    subtitle: Text(
                        '${tglIndo(teks(a['tanggal']))} ${teks(a['mulai'])}–${teks(a['selesai'])}${teks(a['ruang']).isEmpty ? '' : ' · ${teks(a['ruang'])}'}${teks(a['pengawas']).isEmpty ? '' : '\nPengawas: ${teks(a['pengawas'])}'} · hadir ${angka(a['jumlahHadir'])}'),
                    isThreeLine: teks(a['pengawas']).isNotEmpty,
                    trailing: kelola
                        ? PopupMenuButton<String>(
                            onSelected: (v) => v == 'ubah' ? _ubah(d, a) : _hapus(a),
                            itemBuilder: (_) => const [PopupMenuItem(value: 'ubah', child: Text('Ubah')), PopupMenuItem(value: 'hapus', child: Text('Hapus'))],
                          )
                        : const Icon(Icons.chevron_right_rounded),
                  ),
                ),
            ]),
          ),
          if (kelola)
            Positioned(
                right: 16,
                bottom: 16,
                child: FloatingActionButton.extended(heroTag: 'tambahAsesmen', onPressed: () => _ubah(d), icon: const Icon(Icons.add_rounded), label: const Text('Tambah asesmen'))),
        ]);
      },
    );
  }
}

class FormAsesmen extends StatefulWidget {
  const FormAsesmen({super.key, required this.data, this.a});
  final Map<String, dynamic> data;
  final Map<String, dynamic>? a;

  @override
  State<FormAsesmen> createState() => _FormAsesmenState();
}

class _FormAsesmenState extends State<FormAsesmen> {
  String? _kelas;
  String _jenis = 'UTS';
  late String _tgl;
  final _mulai = TextEditingController(text: '08:00');
  final _selesai = TextEditingController(text: '09:30');
  final _ruang = TextEditingController(text: 'Sekretariat');
  final _pengawas = TextEditingController();
  final _catatan = TextEditingController();

  @override
  void initState() {
    super.initState();
    _tgl = tglIso(DateTime.now());
    final a = widget.a;
    if (a != null) {
      _kelas = '${teks(a['idRombel'])}|${teks(a['kodeMapel'])}';
      _jenis = teks(a['jenis'], 'UTS');
      _tgl = teks(a['tanggal'], _tgl);
      _mulai.text = teks(a['mulai']);
      _selesai.text = teks(a['selesai']);
      _ruang.text = teks(a['ruang']);
      _pengawas.text = teks(a['pengawas']);
      _catatan.text = teks(a['catatan']);
    }
  }

  @override
  void dispose() {
    for (final c in [_mulai, _selesai, _ruang, _pengawas, _catatan]) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final kelas = <String, Map<String, dynamic>>{};
    for (final k in daftar(widget.data['kelas']).map(peta)) {
      kelas.putIfAbsent('${teks(k['idRombel'])}|${teks(k['kodeMapel'])}', () => k);
    }
    final kunci = kelas.keys.toList()..sort((a, b) => '${teks(kelas[a]!['namaRombel'])}${teks(kelas[a]!['namaMapel'])}'.compareTo('${teks(kelas[b]!['namaRombel'])}${teks(kelas[b]!['namaMapel'])}'));
    final jenis = daftar(widget.data['jenis']).map((e) => teks(e)).toList();
    return Scaffold(
      appBar: AppBar(title: Text(widget.a == null ? 'Tambah asesmen' : 'Ubah asesmen')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        DropdownButtonFormField<String>(
          initialValue: jenis.contains(_jenis) ? _jenis : null,
          decoration: const InputDecoration(labelText: 'Jenis asesmen'),
          items: [for (final j in jenis) DropdownMenuItem(value: j, child: Text(j))],
          onChanged: (v) => setState(() => _jenis = v ?? _jenis),
        ),
        const SizedBox(height: 12),
        DropdownButtonFormField<String>(
          isExpanded: true,
          initialValue: kelas.containsKey(_kelas) ? _kelas : null,
          decoration: const InputDecoration(labelText: 'Rombel · Mapel'),
          items: [for (final k in kunci) DropdownMenuItem(value: k, child: Text('${teks(kelas[k]!['namaRombel'])} · ${teks(kelas[k]!['namaMapel'])}', overflow: TextOverflow.ellipsis))],
          onChanged: (v) => setState(() => _kelas = v),
        ),
        const SizedBox(height: 12),
        OutlinedButton.icon(
          onPressed: () async {
            final n = DateTime.now();
            final p = await showDatePicker(context: context, firstDate: DateTime(n.year - 1), lastDate: DateTime(n.year + 1), initialDate: DateTime.tryParse(_tgl) ?? n);
            if (p != null) setState(() => _tgl = tglIso(p));
          },
          icon: const Icon(Icons.event_rounded),
          label: Text(tglIndo(_tgl)),
        ),
        const SizedBox(height: 12),
        Row(children: [
          Expanded(child: TextField(controller: _mulai, decoration: const InputDecoration(labelText: 'Jam mulai', hintText: '08:00'))),
          const SizedBox(width: 8),
          Expanded(child: TextField(controller: _selesai, decoration: const InputDecoration(labelText: 'Jam selesai', hintText: '09:30'))),
        ]),
        const SizedBox(height: 12),
        TextField(controller: _ruang, decoration: const InputDecoration(labelText: 'Ruang')),
        const SizedBox(height: 12),
        TextField(controller: _pengawas, decoration: const InputDecoration(labelText: 'Pengawas')),
        const SizedBox(height: 12),
        TextField(controller: _catatan, decoration: const InputDecoration(labelText: 'Catatan (opsional)')),
        const SizedBox(height: 20),
        FilledButton(
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
          onPressed: () async {
            if (_kelas == null) return kabar(context, 'Pilih rombel dan mapel.', galat: true);
            final p = _kelas!.split('|');
            final r = await jalankan(
                context,
                () => Api.instance('waStafAsesmenSimpan', [
                      _t,
                      {
                        if (widget.a != null) 'id': teks(widget.a!['id']),
                        'jenis': _jenis,
                        'tanggal': _tgl,
                        'mulai': _mulai.text.trim(),
                        'selesai': _selesai.text.trim(),
                        'idRombel': p[0],
                        'kodeMapel': p[1],
                        'ruang': _ruang.text,
                        'pengawas': _pengawas.text,
                        'catatan': _catatan.text
                      }
                    ]),
                teksProses: 'Menyimpan...');
            if (r.ok && context.mounted) Navigator.pop(context, true);
          },
          child: const Text('Simpan'),
        ),
      ]),
    );
  }
}

class PesertaAsesmenScreen extends StatefulWidget {
  const PesertaAsesmenScreen({super.key, required this.id});
  final String id;

  @override
  State<PesertaAsesmenScreen> createState() => _PesertaAsesmenScreenState();
}

class _PesertaAsesmenScreenState extends State<PesertaAsesmenScreen> {
  int _v = 0;

  Future<void> _pindai() async {
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => PemindaiQr(
        judul: 'Presensi ujian',
        petunjuk: 'Pindai QR kartu peserta / kartu siswa',
        onKode: (kode) async {
          final x = peta(await Api.instance('waStafAsesmenHadir', [_t, widget.id, kode]));
          if (x['sudah'] == true) return teks(x['pesan']);
          return '${teks(x['nama'])} hadir${teks(x['syarat']) == 'Memenuhi' ? '' : ' (${teks(x['syarat'])})'}';
        },
      ),
    ));
    if (mounted) setState(() => _v++);
  }

  Future<void> _catat(Map<String, dynamic> p) async {
    final r = await jalankan(context, () => Api.instance('waStafAsesmenHadir', [_t, widget.id, teks(p['idWb'])]), teksProses: 'Mencatat...');
    if (r.ok && mounted) setState(() => _v++);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Peserta asesmen')),
      body: Muatan<Map<String, dynamic>>(
        key: ValueKey(_v),
        muat: () async => peta(await Api.instance('waStafAsesmenPeserta', [_t, widget.id])),
        bangun: (context, d, segarkan) {
          final a = peta(d['asesmen']);
          final ps = daftar(d['peserta']).map(peta).toList();
          final boleh = d['presensi'] == true;
          final hadir = ps.where((p) => p['hadir'] == true).length;
          return RefreshIndicator(
            onRefresh: segarkan,
            child: ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 32), children: [
              Text('${teks(a['jenis'])} ${teks(a['namaMapel'])} · ${teks(a['namaRombel'])}', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
              Text('${tglIndo(teks(a['tanggal']))} ${teks(a['mulai'])}–${teks(a['selesai'])} · ${teks(a['ruang'])} · hadir $hadir/${ps.length}'),
              const SizedBox(height: 10),
              if (boleh)
                FilledButton.icon(
                    style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                    onPressed: _pindai,
                    icon: const Icon(Icons.qr_code_scanner_rounded),
                    label: const Text('Pindai kartu peserta')),
              const SizedBox(height: 8),
              Card(
                child: Column(children: [
                  for (final p in ps)
                    ListTile(
                      dense: true,
                      leading: Icon(p['hadir'] == true ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded,
                          color: p['hadir'] == true ? Colors.green : Theme.of(context).colorScheme.outline),
                      title: Text(teks(p['nama'])),
                      subtitle: Text('${p['persen'] == null ? 'Belum ada sesi' : 'Kehadiran ${nilT(p['persen'])}%'} · ${teks(p['syarat'])}${p['hadir'] == true ? ' · ${teks(p['jam'])}' : ''}',
                          style: TextStyle(color: p['boleh'] == true ? null : Theme.of(context).colorScheme.error)),
                      trailing: boleh && p['hadir'] != true && p['boleh'] == true ? TextButton(onPressed: () => _catat(p), child: const Text('Hadir')) : null,
                    ),
                ]),
              ),
            ]),
          );
        },
      ),
    );
  }
}

// ───────────────────────── dispensasi & aturan ─────────────────────────

class DispensasiScreen extends StatefulWidget {
  const DispensasiScreen({super.key});

  @override
  State<DispensasiScreen> createState() => _DispensasiScreenState();
}

class _DispensasiScreenState extends State<DispensasiScreen> {
  int _v = 0;

  @override
  Widget build(BuildContext context) {
    return Muatan<Map<String, dynamic>>(
      key: ValueKey(_v),
      muat: () async => peta(await Api.instance('waStafDispensasiDaftar', [_t])),
      bangun: (context, d, segarkan) {
        final ds = daftar(d['dispensasi']).map(peta).toList();
        final boleh = d['boleh'] == true;
        return RefreshIndicator(
          onRefresh: segarkan,
          child: ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 32), children: [
            Text('Dispensasi ujian · ${_periodeTeks(peta(d['periode']))}', style: const TextStyle(fontWeight: FontWeight.w700)),
            const Text('Untuk memberi dispensasi, buka Nilai & Rapor → kelas → ketuk nama warga belajar yang kehadirannya kurang.', style: TextStyle(fontSize: 12.5)),
            const SizedBox(height: 8),
            if (ds.isEmpty) const Kosong(pesan: 'Belum ada dispensasi pada semester ini.', ikon: Icons.verified_user_outlined),
            for (final x in ds)
              Card(
                child: ListTile(
                  title: Text('${teks(x['nama'])} · ${teks(x['namaRombel'])}'),
                  subtitle: Text('${teks(x['namaMapel'])} · ${teks(x['jenis']) == '*' ? 'UTS & UAS' : teks(x['jenis'])}\n${teks(x['alasan'])} — ${teks(x['oleh'])}'),
                  isThreeLine: true,
                  trailing: boleh
                      ? IconButton(
                          tooltip: 'Cabut',
                          icon: const Icon(Icons.remove_moderator_outlined),
                          onPressed: () async {
                            if (!await konfirmasi(context, 'Cabut dispensasi?', teks(x['nama']), ya: 'Cabut')) return;
                            if (!context.mounted) return;
                            final r = await jalankan(context, () => Api.instance('waStafDispensasiCabut', [_t, teks(x['id'])]), teksProses: 'Mencabut...');
                            if (r.ok && mounted) setState(() => _v++);
                          },
                        )
                      : null,
                ),
              ),
          ]),
        );
      },
    );
  }
}

class AturNilaiScreen extends StatefulWidget {
  const AturNilaiScreen({super.key});

  @override
  State<AturNilaiScreen> createState() => _AturNilaiScreenState();
}

class _AturNilaiScreenState extends State<AturNilaiScreen> {
  final _c = {
    for (final k in ['diskusi', 'uts', 'uas', 'kkm', 'syaratHadir', 'predikatA', 'predikatB']) k: TextEditingController()
  };
  bool _blokir = true;
  bool _siap = false;
  String? _galat;

  @override
  void initState() {
    super.initState();
    _muat();
  }

  @override
  void dispose() {
    for (final c in _c.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _muat() async {
    try {
      final a = peta(peta(await Api.instance('waStafNilaiAturan', [_t]))['aturan']);
      final b = peta(a['bobot']);
      if (!mounted) return;
      setState(() {
        for (final k in ['diskusi', 'uts', 'uas']) {
          _c[k]!.text = nilT(b[k]);
        }
        for (final k in ['kkm', 'syaratHadir', 'predikatA', 'predikatB']) {
          _c[k]!.text = nilT(a[k]);
        }
        _blokir = a['blokir'] != false;
        _siap = true;
      });
    } on ApiException catch (e) {
      if (mounted) setState(() => _galat = e.ramah);
    }
  }

  Widget _f(String k, String label, {String akhiran = ''}) => Expanded(
        child: TextField(controller: _c[k], keyboardType: TextInputType.number, decoration: InputDecoration(labelText: label, suffixText: akhiran, isDense: true)),
      );

  @override
  Widget build(BuildContext context) {
    if (_galat != null) return PesanGalat(pesan: _galat!, ulangi: _muat);
    if (!_siap) return const Center(child: CircularProgressIndicator());
    return ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 32), children: [
      const JudulBagian('Bobot nilai akhir', sub: 'Dalam persen; tidak harus berjumlah 100 (dinormalkan otomatis).'),
      Row(children: [_f('diskusi', 'Diskusi', akhiran: '%'), const SizedBox(width: 8), _f('uts', 'UTS', akhiran: '%'), const SizedBox(width: 8), _f('uas', 'UAS', akhiran: '%')]),
      const JudulBagian('Ketuntasan & predikat'),
      Row(children: [_f('kkm', 'KKM'), const SizedBox(width: 8), _f('predikatB', 'B mulai'), const SizedBox(width: 8), _f('predikatA', 'A mulai')]),
      const Padding(padding: EdgeInsets.only(top: 4), child: Text('C = KKM s.d. di bawah B; D = di bawah KKM.', style: TextStyle(fontSize: 12))),
      const JudulBagian('Syarat ujian'),
      Row(children: [_f('syaratHadir', 'Minimal kehadiran', akhiran: '%'), const Spacer()]),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        value: _blokir,
        onChanged: (v) => setState(() => _blokir = v),
        title: const Text('Blokir ujian bila kehadiran kurang'),
        subtitle: const Text('Ujian online, presensi ujian kertas dan input nilai UTS/UAS ditolak kecuali ada dispensasi Kepala Sekolah.'),
      ),
      const SizedBox(height: 16),
      FilledButton(
        style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
        onPressed: () async {
          double v(String k) => nilN(_c[k]!.text) ?? 0;
          final r = await jalankan(
              context,
              () => Api.instance('waAdminNilaiAturanSimpan', [
                    _t,
                    {
                      'bobot': {'diskusi': v('diskusi'), 'uts': v('uts'), 'uas': v('uas')},
                      'kkm': v('kkm'),
                      'syaratHadir': v('syaratHadir'),
                      'predikatA': v('predikatA'),
                      'predikatB': v('predikatB'),
                      'blokir': _blokir
                    }
                  ]),
              teksProses: 'Menyimpan...');
          if (r.ok && context.mounted) kabar(context, 'Aturan nilai tersimpan.');
        },
        child: const Text('Simpan'),
      ),
    ]);
  }
}

// ───────────────────────── wali kelas ─────────────────────────

class WaliKelasScreen extends StatefulWidget {
  const WaliKelasScreen({super.key});

  @override
  State<WaliKelasScreen> createState() => _WaliKelasScreenState();
}

class _WaliKelasScreenState extends State<WaliKelasScreen> {
  int _v = 0;

  @override
  Widget build(BuildContext context) {
    return Muatan<Map<String, dynamic>>(
      key: ValueKey(_v),
      muat: () async => peta(await Api.instance('waStafWaliDaftar', [_t])),
      bangun: (context, d, segarkan) {
        final rb = daftar(d['rombel']).map(peta).toList();
        final tutor = daftar(d['tutor']).map(peta).toList();
        return RefreshIndicator(
          onRefresh: segarkan,
          child: ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 32), children: [
            const Text('Wali kelas dapat membuka dan mencetak rapor rombelnya. Tutor biasa hanya melihat leger mapel yang diampu.', style: TextStyle(fontSize: 12.5)),
            const SizedBox(height: 8),
            if (rb.isEmpty) const Kosong(pesan: 'Belum ada rombel aktif.'),
            for (final r in rb)
              Card(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('${teks(r['nama'])} · ${namaProgram(teks(r['program']))}', style: const TextStyle(fontWeight: FontWeight.w800)),
                    const SizedBox(height: 6),
                    DropdownButtonFormField<String>(
                      isExpanded: true,
                      initialValue: teks(r['idWali']),
                      decoration: const InputDecoration(labelText: 'Wali kelas', isDense: true),
                      items: [
                        const DropdownMenuItem(value: '', child: Text('— belum ditetapkan —')),
                        for (final t in tutor) DropdownMenuItem(value: teks(t['id']), child: Text(teks(t['nama']))),
                        if (teks(r['idWali']).isNotEmpty && !tutor.any((t) => teks(t['id']) == teks(r['idWali'])))
                          DropdownMenuItem(value: teks(r['idWali']), child: Text(teks(r['namaWali'], teks(r['idWali'])))),
                      ],
                      onChanged: (v) async {
                        final res = await jalankan(context, () => Api.instance('waStafWaliSimpan', [_t, teks(r['id']), v ?? '']), teksProses: 'Menyimpan...');
                        if (!mounted) return;
                        if (res.ok) {
                          kabar(context, 'Wali kelas ${teks(r['nama'])} tersimpan.');
                        } else {
                          setState(() => _v++);
                        }
                      },
                    ),
                    if (teks(r['berikut']).isNotEmpty) Padding(padding: const EdgeInsets.only(top: 6), child: Text('${teks(r['berikut'])} (berganti otomatis)', style: const TextStyle(fontSize: 12.5))),
                  ]),
                ),
              ),
          ]),
        );
      },
    );
  }
}
