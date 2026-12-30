import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../api.dart';
import '../pengguna/kewajiban_tutor.dart' show KewajibanTutorScreen;
import '../pengguna/kontrak_tutor.dart' show goresTandaTangan;
import '../session.dart';
import '../theme.dart';
import '../widgets.dart';
import 'umum.dart';

String? get _t => Sesi.instance.token;

/// Absen tutor tatap muka (v1.204.0): sekali pindai berlaku untuk semua kelas tutor itu hari ini.
/// Kepala Sekolah memindai QR; Front Office hanya dengan kode approval; Admin mengisi absensi manual bila QR bermasalah.
class AbsenTutorScreen extends StatefulWidget {
  const AbsenTutorScreen({super.key});

  @override
  State<AbsenTutorScreen> createState() => _AbsenTutorScreenState();
}

class _AbsenTutorScreenState extends State<AbsenTutorScreen> {
  int _v = 0;
  String _kodeBuka = '';

  Future<String?> _pilihGanti(String nama, List<String> pilihan) => showModalBottomSheet<String>(
        context: context,
        showDragHandle: true,
        isScrollControlled: true,
        builder: (c) => SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: MediaQuery.of(c).size.height * 0.75),
            child: ListView(shrinkWrap: true, padding: const EdgeInsets.fromLTRB(16, 0, 16, 16), children: [
              Text('$nama tidak terjadwal pada tanggal ini', style: Theme.of(c).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
              const SizedBox(height: 4),
              const Text('Pilih tatap muka yang digantikan:'),
              for (final t in pilihan) ListTile(contentPadding: EdgeInsets.zero, leading: const Icon(Icons.event_repeat_rounded), title: Text(tglIndo(t)), onTap: () => Navigator.pop(c, t)),
            ]),
          ),
        ),
      );

  Future<void> _pindai(bool darurat) async {
    final kode = await pindaiSekali(context, judul: 'Pindai QR kartu tutor');
    if (kode == null || !mounted) return;
    var kodeDarurat = '', ganti = '';
    if (darurat) {
      final k = await mintaTeks(context, 'Kode approval darurat', label: 'Kode dari Kepala Sekolah untuk tutor ini', huruf: true);
      if (k == null || k.trim().isEmpty || !mounted) return;
      kodeDarurat = k.trim().toUpperCase();
    }
    while (mounted) {
      try {
        final x = peta(await Api.instance('waStafAbsenTutorTtmCatat', [_t, {'idTutor': kode.trim(), 'ganti': ganti, 'kodeDarurat': kodeDarurat, 'kodeBuka': _kodeBuka}]));
        if (!mounted) return;
        if (x['perluGanti'] == true) {
          final g = await _pilihGanti(teks(x['nama']), daftar(x['pilihan']).map(teks).toList());
          if (g == null) return;
          ganti = g;
          continue;
        }
        setState(() => _v++);
        await _hasil(x);
        return;
      } on ApiException catch (e) {
        if (!mounted) return;
        if (e.pesan.contains('Kode Buka')) {
          final k = await mintaTeks(context, 'Di luar jam absensi', label: 'Kode Buka dari admin', huruf: true);
          if (k == null || k.isEmpty) return;
          _kodeBuka = k;
          continue;
        }
        kabar(context, e.ramah, galat: true);
        return;
      }
    }
  }

  Future<void> _hasil(Map<String, dynamic> x) => showDialog<void>(
        context: context,
        builder: (c) => AlertDialog(
          icon: const Icon(Icons.check_circle_rounded, color: Colors.green, size: 44),
          title: Text(teks(x['nama'])),
          content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${x['sudah'] == true ? 'Sudah tercatat hadir hari ini' : 'Hadir'}${teks(x['jam']).isEmpty ? '' : ', pukul ${teks(x['jam'])}'}.${teks(x['ganti']).isEmpty ? '' : ' Menggantikan TTM ${tglIndo(teks(x['ganti']))}.'}'),
            const SizedBox(height: 8),
            for (final k in daftar(x['kelas']).map(peta)) Text('${teks(k['jam'])}  ${teks(k['mapel'])} ${teks(k['rombel'])}'),
          ]),
          actions: [FilledButton(onPressed: () => Navigator.pop(c), child: const Text('Tutup'))],
        ),
      );

  Future<void> _manual(Map<String, dynamic> d) async {
    final isi = await Navigator.of(context).push<Map<String, dynamic>>(MaterialPageRoute(builder: (_) => AbsenManualScreen(data: d)));
    if (isi == null || !mounted) return;
    var kirim = isi;
    while (mounted) {
      final r = await jalankan(context, () async => peta(await Api.instance('waStafAbsenTutorManualSimpan', [_t, kirim], const Duration(minutes: 2))), teksProses: 'Menyimpan absensi manual...');
      if (!mounted || !r.ok || r.data == null) return;
      if (r.data!['perluGanti'] == true) {
        final g = await _pilihGanti(teks(r.data!['nama']), daftar(r.data!['pilihan']).map(teks).toList());
        if (g == null || !mounted) return;
        kirim = {...kirim, 'ganti': g};
        continue;
      }
      kabar(context, r.data!['menunggu'] == true ? 'Absensi manual tersimpan, menunggu persetujuan Kepala Sekolah.' : '${teks(r.data!['nama'])} tercatat hadir.');
      setState(() => _v++);
      return;
    }
  }

  Widget _tutor(Map<String, dynamic> t) {
    final h = peta(t['hadir']), sah = h['sah'] == true, kelas = daftar(t['kelas']).map(peta).map((k) => '${teks(k['jam'])} ${teks(k['mapel'])} ${teks(k['rombel'])}').join('\n');
    final warna = h.isEmpty ? Colors.grey : (sah ? Colors.green : Colors.orange);
    return ListTile(
      leading: Icon(sah ? Icons.check_circle_rounded : (h.isEmpty ? Icons.radio_button_unchecked_rounded : Icons.hourglass_top_rounded), color: warna),
      title: Text(teks(t['nama']), style: const TextStyle(fontWeight: FontWeight.w700)),
      subtitle: Text([if (kelas.isNotEmpty) kelas, if (teks(h['ganti']).isNotEmpty) 'Pengganti TTM ${tglIndo(teks(h['ganti']))}'].join('\n')),
      trailing: Lencana(h.isEmpty ? 'Belum' : (sah ? 'Hadir${teks(h['jam']).isEmpty ? '' : ' ${teks(h['jam'])}'}' : 'Menunggu KS'), warna: warna),
    );
  }

  @override
  Widget build(BuildContext context) => Muatan<Map<String, dynamic>>(
        key: ValueKey(_v),
        muat: () async => peta(await Api.instance('waStafAbsenTutorHariData', [_t])),
        bangun: (context, d, segarkan) {
          final darurat = d['darurat'] == true, tutor = daftar(d['tutor']).map(peta).where((t) => daftar(t['kelas']).isNotEmpty || peta(t['hadir']).isNotEmpty).toList(), tunggu = angka(d['menunggu']);
          return RefreshIndicator(
            onRefresh: segarkan,
            child: ListView(padding: const EdgeInsets.fromLTRB(16, 16, 16, 32), children: [
              if (darurat)
                const Card(
                  color: Color(0xFFFFF4DB),
                  child: Padding(
                    padding: EdgeInsets.all(14),
                    child: Text(
                        'Mode DARURAT, hanya bila Kepala Sekolah berhalangan. Minta kode approval ke Kepala Sekolah: satu kode untuk satu tutor, sekali pakai. Absen darurat ditandai di laporan.',
                        style: TextStyle(color: Colors.black87)),
                  ),
                ),
              if (d['pindai'] == true) ...[
                FilledButton.icon(
                  style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(56)),
                  onPressed: () => _pindai(darurat),
                  icon: const Icon(Icons.qr_code_scanner_rounded),
                  label: const Text('Pindai QR kartu tutor', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                ),
                const Padding(padding: EdgeInsets.fromLTRB(4, 8, 4, 0), child: Text('Cukup sekali pindai untuk semua kelas tutor itu hari ini.')),
              ] else
                const Text('QR tutor dipindai Kepala Sekolah. Bila QR bermasalah, isi absensi manual di sini.'),
              if (d['bolehManual'] == true) ...[
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                  onPressed: () => _manual(d),
                  icon: const Icon(Icons.draw_rounded),
                  label: Text(d['pindai'] == true ? 'QR bermasalah: absensi manual' : 'Isi absensi manual'),
                ),
              ],
              if (tunggu > 0)
                Card(
                  margin: const EdgeInsets.only(top: 12),
                  child: ListTile(
                    leading: const Icon(Icons.pending_actions_rounded, color: Colors.orange),
                    title: Text('$tunggu pengajuan tutor menunggu keputusan Anda'),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () async {
                      await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => Scaffold(appBar: AppBar(title: const Text('Kewajiban Tutor')), body: const KewajibanTutorScreen())));
                      if (mounted) setState(() => _v++);
                    },
                  ),
                ),
              JudulBagian('Tatap muka ${tglIndo(teks(d['tanggal']))}'),
              if (tutor.isEmpty) const Kosong(pesan: 'Tidak ada tutor yang terjadwal tatap muka hari ini.', ikon: Icons.event_available_rounded) else Card(child: Column(children: [for (final t in tutor) _tutor(t)])),
            ]),
          );
        },
      );
}

/// Formulir absensi manual, diisi di HP Admin atau Kepala Sekolah dan ditandatangani tutornya.
class AbsenManualScreen extends StatefulWidget {
  const AbsenManualScreen({super.key, required this.data});
  final Map<String, dynamic> data;

  @override
  State<AbsenManualScreen> createState() => _AbsenManualScreenState();
}

class _AbsenManualScreenState extends State<AbsenManualScreen> {
  final _alasan = TextEditingController();
  String? _tutor, _tanggal;

  @override
  void dispose() {
    _alasan.dispose();
    super.dispose();
  }

  Future<void> _lanjut() async {
    final ttd = await goresTandaTangan(context, 'Tanda tangan tutor');
    if (ttd == null || !mounted) return;
    Navigator.pop(context, <String, dynamic>{'idTutor': _tutor, 'tanggal': _tanggal, 'alasan': _alasan.text.trim(), 'ttd': ttd});
  }

  @override
  Widget build(BuildContext context) {
    final hari = teks(widget.data['tanggal']), tutor = daftar(widget.data['tutor']).map(peta).toList();
    final t = tutor.where((x) => teks(x['id']) == _tutor).firstOrNull ?? <String, dynamic>{}, tgl = daftar(t['manual']).map(teks).toList(), ganti = _tutor != null && daftar(t['kelas']).isEmpty && peta(t['hadir']).isEmpty;
    final sah = _tutor != null && _tanggal != null && _alasan.text.trim().length >= 10;
    return Scaffold(
      appBar: AppBar(title: const Text('Absensi manual tutor')),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 32), children: [
        const Text('Dipakai bila QR tutor tidak bisa dipindai. Tutor menandatangani di layar ini.'),
        const SizedBox(height: 16),
        DropdownButtonFormField<String>(
          initialValue: _tutor,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Tutor', border: OutlineInputBorder()),
          items: [for (final x in tutor) DropdownMenuItem(value: teks(x['id']), child: Text(teks(x['nama']), overflow: TextOverflow.ellipsis))],
          onChanged: (v) => setState(() {
            _tutor = v;
            final m = daftar(peta(tutor.firstWhere((x) => teks(x['id']) == v))['manual']).map(teks).toList();
            _tanggal = m.length == 1 ? m.first : null;
          }),
        ),
        const SizedBox(height: 14),
        if (_tutor != null) ...[
          const Text('Tanggal tatap muka', style: TextStyle(fontWeight: FontWeight.w700)),
          const SizedBox(height: 6),
          if (tgl.isEmpty && !ganti) const Text('Semua tatap muka 7 hari terakhir sudah terisi.'),
          Wrap(spacing: 8, runSpacing: 6, children: [
            for (final x in tgl) ChoiceChip(label: Text(x == hari ? 'Hari ini' : tglIndo(x)), selected: _tanggal == x, onSelected: (_) => setState(() => _tanggal = x)),
            if (ganti) ChoiceChip(label: const Text('Hari ini, sebagai pengganti'), selected: _tanggal == hari, onSelected: (_) => setState(() => _tanggal = hari)),
          ]),
          const SizedBox(height: 14),
        ],
        TextField(
          controller: _alasan,
          minLines: 2,
          maxLines: 4,
          maxLength: 300,
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(labelText: 'Mengapa QR tidak bisa dipindai', border: OutlineInputBorder(), helperText: 'Minimal 10 huruf'),
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: 12),
        FilledButton.icon(style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)), onPressed: sah ? _lanjut : null, icon: const Icon(Icons.draw_rounded), label: const Text('Lanjut tanda tangan tutor')),
        const SizedBox(height: 8),
        Text(widget.data['langsung'] == true ? 'Karena Anda Kepala Sekolah, absensi langsung berlaku.' : 'Absensi berlaku setelah disetujui Kepala Sekolah.', style: const TextStyle(fontSize: 12.5)),
      ]),
    );
  }
}

/// Dasbor Kepala Sekolah: buat kode approval darurat untuk Front Office.
class KodeDaruratScreen extends StatefulWidget {
  const KodeDaruratScreen({super.key});

  @override
  State<KodeDaruratScreen> createState() => _KodeDaruratScreenState();
}

class _KodeDaruratScreenState extends State<KodeDaruratScreen> {
  int _v = 0;

  Future<void> _buat(Map<String, dynamic> t) async {
    if (!await konfirmasi(context, 'Buat kode untuk ${teks(t['nama'])}?', 'Kode lama tutor ini yang belum dipakai otomatis dibatalkan.', ya: 'Buat kode')) return;
    if (!mounted) return;
    final r = await jalankan(context, () async => peta(await Api.instance('waStafKodeDaruratBuat', [_t, teks(t['id'])])), teksProses: 'Membuat kode...');
    if (!r.ok || !mounted) return;
    final d = r.data!;
    setState(() => _v++);
    await showDialog<void>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('Kode untuk ${teks(peta(d['tutor'])['nama'])}'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          SelectableText(teks(d['kode']), style: const TextStyle(fontSize: 38, fontWeight: FontWeight.w900, letterSpacing: 6)),
          const SizedBox(height: 8),
          Text('Berlaku sampai pukul ${teks(d['berlakuSampai'])}, sekali pakai. Berikan hanya kepada petugas Front Office.', textAlign: TextAlign.center),
        ]),
        actions: [
          TextButton(
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: teks(d['kode'])));
              if (c.mounted) Navigator.pop(c);
            },
            child: const Text('Salin & tutup'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Muatan<Map<String, dynamic>>(
      key: ValueKey(_v),
      muat: () async => peta(await Api.instance('waStafKodeDaruratDaftar', [_t])),
      bangun: (context, d, _) {
        final tutor = daftar(d['tutor']).map(peta).toList()..sort((a, b) => teks(a['nama']).compareTo(teks(b['nama'])));
        final kode = daftar(d['kode']).map(peta).toList();
        return ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 32), children: [
          Card(
            color: Theme.of(context).colorScheme.primaryContainer,
            child: const Padding(
              padding: EdgeInsets.all(14),
              child: Text('Gunakan hanya bila Anda tidak dapat mengabsen tutor secara langsung. Kode berlaku untuk satu tutor, sekali pakai, dan terbatas waktunya.'),
            ),
          ),
          const JudulBagian('Buat kode untuk tutor'),
          Card(
            child: Column(children: [
              for (final t in tutor)
                ListTile(
                  leading: const Icon(Icons.person_rounded),
                  title: Text(teks(t['nama'])),
                  subtitle: Text(teks(t['id'])),
                  trailing: FilledButton.tonal(onPressed: () => _buat(t), child: const Text('Buat kode')),
                ),
            ]),
          ),
          if (kode.isNotEmpty) ...[
            const JudulBagian('Riwayat kode'),
            Card(
              child: Column(children: [
                for (final k in kode)
                  ListTile(
                    dense: true,
                    title: Text('${teks(k['kode'])} · ${teks(k['tutor'])}', style: const TextStyle(fontWeight: FontWeight.w700, letterSpacing: 1)),
                    subtitle: Text('${tglIndo(teks(k['tanggal']))} · ${teks(k['status'])}'),
                  ),
              ]),
            ),
          ],
        ]);
      },
    );
  }
}
