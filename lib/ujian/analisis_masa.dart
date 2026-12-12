import 'package:flutter/material.dart';

import '../api.dart';
import '../screens/ujian.dart' show pilihWaktu;
import '../session.dart';
import '../widgets.dart';

String? get _t => Sesi.instance.token;

String _angka(dynamic v) {
  final n = num.tryParse('$v');
  if (n == null) return '–';
  return n == n.roundToDouble() ? n.toInt().toString() : n.toStringAsFixed(1);
}

DateTime? _tgl(String s) => DateTime.tryParse(s);

/// v1.131.0: analisis hasil satu masa ujian -> pilih siswa Susulan (belum ada hasil) & Remedial (di bawah KKM),
/// lalu buka aksesnya sekaligus dengan satu rentang waktu. Admin & Kepala Sekolah.
class AnalisisMasaScreen extends StatefulWidget {
  const AnalisisMasaScreen({super.key, required this.idMasa});
  final String idMasa;

  @override
  State<AnalisisMasaScreen> createState() => _AnalisisMasaScreenState();
}

class _AnalisisMasaScreenState extends State<AnalisisMasaScreen> {
  final Set<String> _pilih = {};
  String _jenis = 'Semua';
  String _cari = '';
  int _v = 0;
  bool _awal = true;

  Future<void> _buka(List<Map<String, dynamic>> isi) async {
    final dipilih = isi.where((x) => _pilih.contains(teks(x['kunci']))).toList();
    if (dipilih.isEmpty) return kabar(context, 'Centang siswa dulu.', galat: true);
    final ns = dipilih.where((x) => teks(x['jenis']) == 'Susulan').length;
    final nr = dipilih.length - ns;
    final a = await pilihWaktu(context, judul: 'Akses dibuka mulai');
    if (a == null || !mounted) return;
    final b = await pilihWaktu(context, mulai: _tgl(a.$1), judul: 'Akses ditutup pada');
    if (b == null || !mounted) return;
    final c = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (dl) => AlertDialog(
        title: const Text('Buka akses ujian'),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('$ns susulan, $nr remedial\n${a.$1} ${a.$2} s/d ${b.$1} ${b.$2}'),
          const SizedBox(height: 4),
          const Text('Akses terbuka lama milik siswa terpilih dicabut dan diganti. Syarat kehadiran & pembayaran tetap berlaku.',
              style: TextStyle(fontSize: 12)),
          const SizedBox(height: 8),
          TextField(controller: c, maxLines: 2, decoration: const InputDecoration(labelText: 'Catatan (opsional)', border: OutlineInputBorder())),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dl, false), child: const Text('Batal')),
          FilledButton(onPressed: () => Navigator.pop(dl, true), child: const Text('Buka akses')),
        ],
      ),
    );
    final cat = c.text.trim();
    c.dispose();
    if (ok != true || !mounted) return;
    final r = await jalankan(
        context,
        () => Api.instance('waStafMasaAnalisisBuka', [
              _t,
              widget.idMasa,
              dipilih.map((x) => teks(x['kunci'])).toList(),
              {'mulaiTanggal': a.$1, 'mulaiJam': a.$2, 'selesaiTanggal': b.$1, 'selesaiJam': b.$2, 'catatan': cat},
            ]),
        teksProses: 'Membuka akses...');
    if (!r.ok || !mounted) return;
    kabar(context, teks(peta(r.data)['pesan'], 'Akses dibuka.'));
    setState(() { _pilih.clear(); _v++; });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Susulan & remedial')),
      body: Muatan<Map<String, dynamic>>(
        key: ValueKey('am$_v'),
        muat: () async {
          final d = peta(await Api.instance('waStafMasaAnalisis', [_t, widget.idMasa], const Duration(minutes: 3)));
          if (_awal) {
            _awal = false;
            // saran awal: semua kandidat tanpa akses aktif dicentang (remedial = di bawah KKM, susulan = belum ada hasil)
            _pilih.addAll(daftar(d['kandidat']).map(peta).where((x) => x['saran'] == true).map((x) => teks(x['kunci'])));
          }
          return d;
        },
        bangun: (c, d, segar) {
          final semua = daftar(d['kandidat']).map(peta).toList();
          final ring = peta(d['ringkas']);
          final q = _cari.toLowerCase();
          final isi = semua
              .where((x) => _jenis == 'Semua' || teks(x['jenis']) == _jenis)
              .where((x) => q.isEmpty || '${teks(x['nama'])} ${teks(x['rombel'])} ${teks(x['mapel'])}'.toLowerCase().contains(q))
              .toList();
          final grup = <String, List<Map<String, dynamic>>>{};
          for (final x in isi) {
            (grup['${teks(x['jenis'])} · ${teks(x['mapel'])} · ${teks(x['rombel'])}'] ??= []).add(x);
          }
          final nPilih = semua.where((x) => _pilih.contains(teks(x['kunci']))).length;
          return Column(children: [
            Expanded(
              child: RefreshIndicator(
                onRefresh: segar,
                child: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 16), children: [
                  Text('${teks(peta(d['masa'])['nama'])} · ${ring['ujian'] ?? 0} ujian online. '
                      'Susulan: belum punya hasil setelah waktu masuk ujian lewat (${ring['susulan'] ?? 0}). '
                      'Remedial: nilai terbaik di bawah KKM (${ring['remedial'] ?? 0}).'
                      '${angka(ring['belumLewat']) > 0 ? ' ${ring['belumLewat']} ujian belum lewat, siswanya belum dihitung susulan.' : ''}',
                      style: const TextStyle(fontSize: 12.5)),
                  const SizedBox(height: 8),
                  Wrap(spacing: 6, children: [
                    for (final j in const ['Semua', 'Susulan', 'Remedial'])
                      ChoiceChip(label: Text(j), selected: _jenis == j, onSelected: (_) => setState(() => _jenis = j)),
                  ]),
                  const SizedBox(height: 6),
                  TextField(
                    decoration: const InputDecoration(prefixIcon: Icon(Icons.search_rounded), hintText: 'Cari nama / rombel / mapel', isDense: true),
                    onChanged: (v) => setState(() => _cari = v.trim()),
                  ),
                  const SizedBox(height: 8),
                  if (isi.isEmpty) const Kosong(pesan: 'Tidak ada siswa untuk susulan atau remedial.', ikon: Icons.verified_rounded),
                  for (final g in grup.entries) ...[
                    Row(children: [
                      Expanded(child: Text(g.key, style: const TextStyle(fontWeight: FontWeight.w700))),
                      TextButton(
                        onPressed: () => setState(() {
                          final k = g.value.map((x) => teks(x['kunci']));
                          if (k.every(_pilih.contains)) {
                            _pilih.removeAll(k);
                          } else {
                            _pilih.addAll(k);
                          }
                        }),
                        child: Text('Pilih (${g.value.length})'),
                      ),
                    ]),
                    for (final x in g.value) _baris(x),
                    const SizedBox(height: 6),
                  ],
                ]),
              ),
            ),
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                child: Row(children: [
                  TextButton(
                    onPressed: () => setState(() {
                      final k = isi.map((x) => teks(x['kunci']));
                      if (k.isNotEmpty && k.every(_pilih.contains)) {
                        _pilih.removeAll(k);
                      } else {
                        _pilih.addAll(k);
                      }
                    }),
                    child: const Text('Pilih tampil'),
                  ),
                  const Spacer(),
                  FilledButton.icon(
                    onPressed: nPilih == 0 ? null : () => _buka(semua),
                    icon: const Icon(Icons.lock_open_rounded),
                    label: Text('Buka akses ($nPilih)'),
                  ),
                ]),
              ),
            ),
          ]);
        },
      ),
    );
  }

  Widget _baris(Map<String, dynamic> x) {
    final k = teks(x['kunci']);
    final ak = x['akses'] == null ? null : peta(x['akses']);
    final rem = teks(x['jenis']) == 'Remedial';
    final tanda = teks(x['tanda']);
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 2),
      child: CheckboxListTile(
        dense: true,
        value: _pilih.contains(k),
        onChanged: (v) => setState(() => v == true ? _pilih.add(k) : _pilih.remove(k)),
        title: Text(teks(x['nama'])),
        subtitle: Text(
            '${rem ? 'Nilai ${_angka(x['nilai'])}${tanda.isEmpty ? '' : ' ($tanda)'} < KKM ${_angka(x['kkm'])}' : 'Belum ada hasil'}'
            '${ak == null ? '' : '\nAkses ${teks(ak['jenis'])} ${teks(ak['status']).toLowerCase()} ${teks(ak['mulai'])} s/d ${teks(ak['selesai'])}'}'),
        secondary: Lencana(teks(x['jenis']), warna: rem ? Colors.orange.shade800 : Colors.blue.shade700),
      ),
    );
  }
}
