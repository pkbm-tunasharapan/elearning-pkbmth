import 'package:flutter/material.dart';

import '../api.dart';
import '../session.dart';
import '../widgets.dart';
import 'pengampu.dart' show kapanBerlaku;

String? get _t => Sesi.instance.token;

/// "Bahasa Inggris B7, B8 (Sampiran)" per mapel dan unit, dari daftar {mapel, rombel, unit}.
List<String> ringkasPindah(Iterable<Map<String, dynamic>> baris) {
  final u = <String, List<String>>{};
  for (final b in baris) {
    u.putIfAbsent('${teks(b['mapel'])}|${teks(b['unit']).replaceFirst(RegExp(r'^Unit Belajar\s+', caseSensitive: false), '')}', () => []).add(teks(b['rombel']));
  }
  return [for (final e in u.entries) '${e.key.split('|').first} ${e.value.join(', ')} (${e.key.split('|').last})'];
}

/// v1.207.0: semua tugas seorang tutor dipindahkan ke penggantinya dalam satu kali simpan.
/// Mengembalikan true bila ada yang dipindahkan.
class GantiTutorScreen extends StatefulWidget {
  const GantiTutorScreen({super.key, this.dari = ''});
  final String dari;

  @override
  State<GantiTutorScreen> createState() => _GantiTutorScreenState();
}

class _GantiTutorScreenState extends State<GantiTutorScreen> {
  Map<String, dynamic>? _d, _hasil;
  late String _dari = widget.dari;
  String _ke = '', _mulai = '', _galat = '';
  bool _periksa = false;
  int _urut = 0;

  @override
  void initState() {
    super.initState();
    _muat();
  }

  Future<void> _muat() async {
    final no = ++_urut, lengkap = _dari.isNotEmpty && _ke.isNotEmpty;
    setState(() {
      _galat = '';
      _hasil = null;
      _periksa = lengkap;
    });
    try {
      final r = peta(await Api.instance('waStafPengampuGantiPeriksa', [_t, if (lengkap) {'dari': _dari, 'ke': _ke, 'mulai': _mulai} else {}], const Duration(minutes: 2)));
      if (!mounted || no != _urut) return;
      setState(() {
        _d = r;
        _periksa = false;
        if (_mulai.isEmpty) _mulai = teks(peta(daftar(r['pilihan']).firstOrNull)['jenis']);
        if (r['hasil'] != null) _hasil = peta(r['hasil']);
      });
    } on ApiException catch (e) {
      if (!mounted || no != _urut) return;
      setState(() {
        _galat = e.ramah;
        _periksa = false;
      });
    }
  }

  String _nama(String id) => teks(peta(daftar(_d?['tutor']).map(peta).where((t) => teks(t['id']) == id).firstOrNull)['nama']);

  Future<void> _ganti() async {
    final r = await jalankan(
        context,
        () async => peta(await Api.instance('waStafPengampuGanti', [_t, {'dari': _dari, 'ke': _ke, 'mulai': _mulai, 'jumlah': angka(_hasil!['jumlah'])}], const Duration(minutes: 5))),
        teksProses: 'Memindahkan tugas...');
    if (!mounted) return;
    if (!r.ok || r.data == null) return _muat();
    kabar(context, 'Tugas ${_nama(_dari)} dipindahkan ke ${_nama(_ke)}.');
    Navigator.pop(context, true);
  }

  Widget _pilih(String label, String nilai, Iterable<Map<String, dynamic>> tutor, ValueChanged<String> ubah) => DropdownButtonFormField<String>(
        key: ValueKey('$label|$nilai'),
        isExpanded: true,
        initialValue: tutor.any((t) => teks(t['id']) == nilai) ? nilai : null,
        decoration: InputDecoration(labelText: label),
        items: [for (final t in tutor) DropdownMenuItem(value: teks(t['id']), child: Text('${teks(t['nama'])}${t['aktif'] == true ? '' : ' (nonaktif)'}', overflow: TextOverflow.ellipsis))],
        onChanged: (v) {
          ubah(v ?? '');
          _muat();
        },
      );

  Widget _bagian(ColorScheme cs, IconData ikon, String judul, List<String> isi) => Padding(
        padding: const EdgeInsets.only(top: 10),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(ikon, size: 18, color: cs.primary),
          const SizedBox(width: 8),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(judul, style: const TextStyle(fontWeight: FontWeight.w700)),
              for (final x in isi) Text(x),
            ]),
          ),
        ]),
      );

  Widget _ringkasan(ColorScheme cs, Map<String, dynamic> h) {
    List<Map<String, dynamic>> baris(String k) => daftar(h[k]).map(peta).toList();
    List<String> kata(String k) => daftar(h[k]).map((e) => teks(e)).toList();
    final online = baris('online'), tatap = baris('tatap'), wali = kata('wali'), bentrok = kata('bentrok'), sisa = kata('sisa');
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Card(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(angka(h['jumlah']) == 0 ? 'Tidak ada tugas ${_nama(_dari)} yang perlu dipindahkan.' : 'Yang dipindahkan ke ${_nama(_ke)}', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
            if (online.isNotEmpty) _bagian(cs, Icons.cloud_rounded, 'Online · ${online.length} kelas', ringkasPindah(online)),
            if (tatap.isNotEmpty) _bagian(cs, Icons.groups_rounded, 'Tatap muka dan jadwalnya · ${tatap.length} kelas', ringkasPindah(tatap)),
            if (wali.isNotEmpty) _bagian(cs, Icons.badge_rounded, 'Wali kelas', [wali.join(', ')]),
            if (angka(h['pengawas']) > 0) _bagian(cs, Icons.visibility_rounded, 'Pengawas ujian mendatang', ['${angka(h['pengawas'])} tugas']),
            if (angka(h['rencana']) > 0) _bagian(cs, Icons.event_rounded, 'Semester berikutnya', ['${angka(h['rencana'])} kelas yang sudah disiapkan ikut berganti']),
            if (angka(h['jumlah']) > 0) ...[
              const Divider(height: 24),
              const Text('Absensi, nilai, dan honor yang sudah tercatat tidak berubah. Akun tutor lama tetap aktif.'),
            ],
            if (h['tanpaAkun'] == true) Padding(padding: const EdgeInsets.only(top: 6), child: Text('${_nama(_ke)} belum punya akun Tutor aktif. Buatkan dulu di Kelola Pengguna supaya bisa menilai.', style: TextStyle(color: cs.error))),
          ]),
        ),
      ),
      if (bentrok.isNotEmpty || sisa.isNotEmpty)
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Perlu diurus sendiri', style: TextStyle(fontWeight: FontWeight.w800, color: cs.error)),
              for (final x in bentrok) Text('• Jadwal bentrok, tetap atas nama tutor lama: $x'),
              for (final x in sisa) Text('• $x'),
            ]),
          ),
        ),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme, d = _d, h = _hasil;
    final tutor = daftar(d?['tutor']).map(peta).toList(), pilihan = daftar(d?['pilihan']).map(peta).toList();
    final waktu = pilihan.where((x) => teks(x['jenis']) == _mulai).firstOrNull;
    return Scaffold(
      appBar: AppBar(title: const Text('Ganti tutor')),
      body: d == null
          ? (_galat.isEmpty ? const Center(child: CircularProgressIndicator()) : PesanGalat(pesan: _galat, ulangi: _muat))
          : ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 32), children: [
              _pilih('Tutor yang diganti', _dari, tutor, (v) => _dari = v),
              const SizedBox(height: 10),
              _pilih('Tutor pengganti', _ke, tutor.where((t) => t['aktif'] == true && teks(t['id']) != _dari), (v) => _ke = v),
              const SizedBox(height: 14),
              const Text('Mulai berlaku', style: TextStyle(fontWeight: FontWeight.w700)),
              const SizedBox(height: 6),
              Wrap(spacing: 8, runSpacing: 6, children: [
                for (final x in pilihan)
                  ChoiceChip(
                    label: Text(teks(x['nama'])),
                    selected: teks(x['jenis']) == _mulai,
                    onSelected: (_) {
                      _mulai = teks(x['jenis']);
                      _muat();
                    },
                  ),
              ]),
              if (_mulai == 'lanjut') Padding(padding: const EdgeInsets.only(top: 6), child: Text('Berlaku otomatis ${kapanBerlaku(teks(waktu?['mulai']))}. Sampai saat itu tutor lama tetap bertugas.')),
              const SizedBox(height: 10),
              if (_periksa) const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator())),
              if (_galat.isNotEmpty) PesanGalat(pesan: _galat, ulangi: _muat),
              if (h != null) _ringkasan(cs, h),
            ]),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: FilledButton.icon(
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
            onPressed: h == null || angka(h['jumlah']) == 0 ? null : _ganti,
            icon: const Icon(Icons.swap_horiz_rounded),
            label: const Text('Ganti semuanya'),
          ),
        ),
      ),
    );
  }
}
