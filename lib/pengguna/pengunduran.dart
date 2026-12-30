import 'package:flutter/material.dart';

import '../absensi/umum.dart' show mintaTeks;
import '../api.dart';
import '../berkas.dart';
import '../profil.dart';
import '../referral/referral.dart' show PadTandaTangan;
import '../session.dart';
import '../widgets.dart';

String? get _t => Sesi.instance.token;

/// v1.202.0: tutor mengajukan pengunduran diri; Kepala Sekolah memutuskan, Admin melihat.
class PengunduranScreen extends StatelessWidget {
  const PengunduranScreen({super.key});

  @override
  Widget build(BuildContext context) => Sesi.instance.isTutor ? const _PengunduranTutor() : const _PengunduranDaftar();
}

Future<void> _bukaSurat(BuildContext context, Map<String, dynamic> x) async {
  final r = await jalankan(context, () async => peta(await Api.instance('waStafPengunduranSurat', [_t, teks(x['id'])], const Duration(minutes: 2))), teksProses: 'Menyiapkan surat...');
  if (!r.ok || r.data == null || !context.mounted) return;
  await htmlKePdf(context, nama: 'Pengunduran_Diri_${teks(x['nama']).replaceAll(RegExp(r'[^A-Za-z0-9]+'), '_')}.pdf', args: [_t, teks(r.data!['html'])]);
}

Color _warna(String s) => switch (s) { 'Disetujui' => Colors.green, 'Ditolak' => Colors.red, 'Menunggu' => Colors.orange, _ => Colors.grey };

class _DaftarTugas extends StatelessWidget {
  const _DaftarTugas(this.tugas);
  final Map<String, dynamic> tugas;

  @override
  Widget build(BuildContext context) => Column(children: [
        for (final b in daftar(tugas['butir']).map(peta))
          ListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            leading: Icon(angka(b['jumlah']) == 0 ? Icons.check_circle_rounded : Icons.error_outline_rounded, color: angka(b['jumlah']) == 0 ? Colors.green : Theme.of(context).colorScheme.error),
            title: Text('${teks(b['nama'])}: ${angka(b['jumlah'])}', style: const TextStyle(fontWeight: FontWeight.w700)),
            subtitle: angka(b['jumlah']) == 0 ? null : Text(daftar(b['mapel']).map(peta).map((m) => '${teks(m['mapel'])} (${angka(m['jumlah'])})').join(', ')),
          ),
      ]);
}

class _PengunduranTutor extends StatefulWidget {
  const _PengunduranTutor();

  @override
  State<_PengunduranTutor> createState() => _PengunduranTutorState();
}

class _PengunduranTutorState extends State<_PengunduranTutor> {
  final _alasan = TextEditingController();
  Map<String, dynamic>? _d;
  String _galat = '';
  bool _periksa = false;

  @override
  void initState() {
    super.initState();
    _muat();
  }

  @override
  void dispose() {
    _alasan.dispose();
    super.dispose();
  }

  Future<void> _muat() async {
    setState(() => _periksa = true);
    try {
      final r = peta(await Api.instance('waStafPengunduranStatus', [_t], const Duration(minutes: 2)));
      if (mounted) {
        setState(() {
          _d = r;
          _galat = '';
        });
      }
    } on ApiException catch (e) {
      if (mounted) setState(() => _galat = e.ramah);
    } finally {
      if (mounted) setState(() => _periksa = false);
    }
  }

  Future<void> _ajukan() async {
    if (!await konfirmasi(
            context,
            'Ajukan pengunduran diri?',
            'Permohonan dikirim ke Kepala Sekolah. Setelah disetujui, akun Anda langsung nonaktif dan hanya bisa membuka biodata. Selama menunggu, Anda tetap bertugas seperti biasa.',
            ya: 'Lanjut tanda tangan') ||
        !mounted) return;
    final ttd = await Navigator.of(context).push<String>(MaterialPageRoute(builder: (_) => const PadTandaTangan(judul: 'Tanda tangan')));
    if (ttd == null || !mounted) return;
    final r = await jalankan(context, () async => peta(await Api.instance('waStafPengunduranAjukan', [_t, {'alasan': _alasan.text.trim(), 'ttd': ttd}], const Duration(minutes: 3))),
        teksProses: 'Memeriksa tugas lalu mengirim...');
    if (!mounted) return;
    if (r.ok && r.data != null) {
      setState(() => _d = r.data);
      kabar(context, 'Permohonan terkirim. Anda akan diberi tahu setelah diputuskan.');
    } else {
      await _muat();
    }
  }

  Future<void> _batal() async {
    if (!await konfirmasi(context, 'Batalkan permohonan?', 'Anda tetap bertugas sebagai tutor.', ya: 'Batalkan permohonan') || !mounted) return;
    final r = await jalankan(context, () async => peta(await Api.instance('waStafPengunduranBatal', [_t], const Duration(minutes: 2))), teksProses: 'Membatalkan...');
    if (r.ok && r.data != null && mounted) setState(() => _d = r.data);
  }

  @override
  Widget build(BuildContext context) {
    final d = _d;
    Widget isi;
    if (d == null) {
      isi = _galat.isEmpty ? const Center(child: CircularProgressIndicator()) : PesanGalat(pesan: _galat, ulangi: _muat);
    } else {
      final x = peta(d['pengajuan']), status = teks(x['status']), tugas = peta(d['tugas']), tuntas = angka(tugas['sisa']) == 0, min = angka(d['minAlasan']);
      final n = _alasan.text.trim().length;
      isi = ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 32), children: [
        if (x.isNotEmpty)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Expanded(child: Text('Diajukan ${teks(x['diajukan'])}', style: const TextStyle(fontWeight: FontWeight.w700))),
                  Lencana(status, warna: _warna(status)),
                ]),
                const SizedBox(height: 8),
                Text(teks(x['alasan'])),
                if (teks(x['catatan']).isNotEmpty) ...[const SizedBox(height: 8), Text('Catatan Kepala Sekolah: ${teks(x['catatan'])}')],
                const SizedBox(height: 8),
                Wrap(spacing: 8, children: [
                  OutlinedButton.icon(onPressed: () => _bukaSurat(context, x), icon: const Icon(Icons.picture_as_pdf_rounded, size: 18), label: const Text('Buka surat')),
                  if (status == 'Menunggu') TextButton(onPressed: _batal, child: const Text('Batalkan permohonan')),
                ]),
              ]),
            ),
          ),
        if (status != 'Menunggu') ...[
          JudulBagian('1. Tugas online sampai saat ini',
              aksi: _periksa
                  ? const Padding(padding: EdgeInsets.all(10), child: SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)))
                  : TextButton(onPressed: _muat, child: const Text('Periksa ulang'))),
          Card(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 14),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                _DaftarTugas(tugas),
                Text(tuntas
                    ? 'Semua tugas online Anda sudah selesai.'
                    : 'Selesaikan dulu semua tugas di atas. Bila baru saja diselesaikan, tunggu beberapa menit lalu periksa ulang.'),
              ]),
            ),
          ),
          const JudulBagian('2. Alasan pengunduran diri'),
          TextField(
            controller: _alasan,
            enabled: tuntas,
            minLines: 5,
            maxLines: 12,
            maxLength: 1500,
            decoration: InputDecoration(hintText: 'Tulis alasan Anda dengan jelas (wajib)', helperText: n < min ? 'Minimal $min huruf' : null, border: const OutlineInputBorder()),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
            onPressed: tuntas && n >= min && !_periksa ? _ajukan : null,
            icon: const Icon(Icons.draw_rounded),
            label: const Text('Tanda tangani dan ajukan'),
          ),
        ],
      ]);
    }
    return Scaffold(appBar: AppBar(title: const Text('Pengunduran Diri')), body: isi);
  }
}

class _PengunduranDaftar extends StatefulWidget {
  const _PengunduranDaftar();

  @override
  State<_PengunduranDaftar> createState() => _PengunduranDaftarState();
}

class _PengunduranDaftarState extends State<_PengunduranDaftar> {
  int _v = 0;

  Future<void> _putus(Map<String, dynamic> x, bool setuju) async {
    String? catatan = '';
    if (setuju) {
      final g = peta(x['tanggungan']), sisa = angka(peta(x['tugas'])['sisa']);
      final ok = await konfirmasi(
          context,
          'Setujui pengunduran diri ${teks(x['nama'])}?',
          'Akunnya langsung nonaktif dan hanya bisa membuka biodata. Ia dilepas dari ${angka(g['online'])} kelas online.'
              '${sisa > 0 ? ' Masih ada $sisa tugas online baru yang belum selesai.' : ''}'
              '${angka(g['jadwal']) > 0 ? ' ${angka(g['jadwal'])} jadwal tatap mukanya perlu Anda ganti tutornya.' : ''}'
              '${daftar(g['wali']).isNotEmpty ? ' Wali kelas ${daftar(g['wali']).join(', ')} juga perlu diganti.' : ''}',
          ya: 'Setujui');
      if (!ok) return;
    } else {
      catatan = await mintaTeks(context, 'Tolak pengunduran diri', label: 'Alasan penolakan');
      if (catatan == null || catatan.trim().isEmpty) return;
    }
    if (!mounted) return;
    final r = await jalankan(context, () => Api.instance('waStafPengunduranPutus', [_t, {'id': teks(x['id']), 'setuju': setuju, 'catatan': catatan!.trim()}], const Duration(minutes: 4)),
        teksProses: setuju ? 'Menonaktifkan akun dan melepas kelas...' : 'Menyimpan...');
    if (!mounted) return;
    if (r.ok) kabar(context, setuju ? 'Pengunduran diri ${teks(x['nama'])} disetujui. Tetapkan tutor penggantinya di tab Pengampu.' : 'Pengunduran diri ditolak.');
    setState(() => _v++);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: Navigator.of(context).canPop() ? AppBar(title: const Text('Pengunduran Diri Tutor')) : null,
        body: Muatan<Map<String, dynamic>>(
          key: ValueKey('pdr|$_v'),
          muat: () async => peta(await Api.instance('waStafPengunduranDaftar', [_t], const Duration(minutes: 2))),
          bangun: (context, d, segarkan) {
            final list = daftar(d['data']).map(peta).toList();
            return RefreshIndicator(
              onRefresh: segarkan,
              child: ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 32), children: [
                if (list.isEmpty) const Kosong(pesan: 'Belum ada tutor yang mengajukan pengunduran diri.', ikon: Icons.how_to_reg_rounded),
                for (final x in list)
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Row(children: [
                          Expanded(child: Text(teks(x['nama']), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800))),
                          Lencana(teks(x['status']), warna: _warna(teks(x['status']))),
                        ]),
                        Text('Diajukan ${teks(x['diajukan'])}', style: const TextStyle(fontSize: 12.5)),
                        const SizedBox(height: 8),
                        Text(teks(x['alasan'])),
                        if (teks(x['mapel']).isNotEmpty) Padding(padding: const EdgeInsets.only(top: 6), child: Text('Mengampu: ${teks(x['mapel'])}', style: const TextStyle(fontSize: 12.5))),
                        if (peta(x['tugas']).isNotEmpty) _DaftarTugas(peta(x['tugas'])),
                        if (teks(x['oleh']).isNotEmpty)
                          Padding(
                              padding: const EdgeInsets.only(top: 6),
                              child: Text('Oleh ${teks(x['oleh'])}, ${teks(x['pada'])}${teks(x['catatan']).isEmpty ? '' : '. ${teks(x['catatan'])}'}', style: const TextStyle(fontSize: 12.5))),
                        const SizedBox(height: 10),
                        Wrap(spacing: 8, runSpacing: 6, children: [
                          if (teks(x['status']) == 'Menunggu' && d['putus'] == true) ...[
                            FilledButton(onPressed: () => _putus(x, true), child: const Text('Setujui')),
                            OutlinedButton(onPressed: () => _putus(x, false), child: const Text('Tolak')),
                          ],
                          OutlinedButton.icon(onPressed: () => _bukaSurat(context, x), icon: const Icon(Icons.picture_as_pdf_rounded, size: 18), label: const Text('Surat')),
                        ]),
                        if (teks(x['status']) == 'Menunggu' && d['putus'] != true)
                          const Padding(padding: EdgeInsets.only(top: 6), child: Text('Menunggu keputusan Kepala Sekolah.', style: TextStyle(fontSize: 12.5))),
                      ]),
                    ),
                  ),
              ]),
            );
          },
        ),
      );
}

/// Satu-satunya layar untuk tutor yang pengunduran dirinya sudah disetujui: biodata akunnya.
class MantanTutorScreen extends StatelessWidget {
  const MantanTutorScreen({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
        body: Column(children: [
          Expanded(child: ProfilScreen(denganAppBar: false, onKeluar: () => Sesi.instance.keluar())),
          SafeArea(
            top: false,
            child: Container(
              width: double.infinity,
              color: Theme.of(context).colorScheme.surfaceContainerHighest,
              padding: const EdgeInsets.all(12),
              child: const Text('Anda sudah tidak bertugas sebagai tutor. Akun ini hanya bisa membuka biodata.', textAlign: TextAlign.center),
            ),
          ),
        ]),
      );
}
