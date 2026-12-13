import 'package:flutter/material.dart';

import '../api.dart';
import '../screens/ujian.dart' show pilihWaktu;
import '../session.dart';
import '../widgets.dart';
import 'pantau_susulan.dart';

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
      appBar: AppBar(title: const Text('Susulan & remedial'), actions: [
        // v1.137.0: dasbor pemantauan
        IconButton(
          tooltip: 'Pantau pelaksanaan',
          onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => PantauSusulanScreen(idMasa: widget.idMasa))),
          icon: const Icon(Icons.monitor_heart_rounded),
        ),
        // v1.134.0: daftar akses yang sudah dibuka + pembatalan
        TextButton.icon(
          onPressed: () async {
            final berubah = await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => AksesMasaScreen(idMasa: widget.idMasa)));
            if (berubah == true && mounted) setState(() => _v++);
          },
          icon: const Icon(Icons.event_busy_rounded),
          label: const Text('Akses dibuka'),
        ),
      ]),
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
          // v1.134.1: tombol Buka akses hanya mengirim siswa tercentang yang sedang TAMPIL (filter jenis & pencarian);
          // centang yang tersembunyi filter tidak ikut terkirim.
          final nPilih = isi.where((x) => _pilih.contains(teks(x['kunci']))).length;
          final nSembunyi = semua.where((x) => _pilih.contains(teks(x['kunci']))).length - nPilih;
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
                  if (nSembunyi > 0)
                    Expanded(
                      child: Text('$nSembunyi tercentang di luar filter, tidak ikut dibuka',
                          style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.onSurfaceVariant), textAlign: TextAlign.end),
                    )
                  else
                    const Spacer(),
                  const SizedBox(width: 8),
                  FilledButton.icon(
                    onPressed: nPilih == 0 ? null : () => _buka(isi),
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
    final rr = x['rencana'] == null ? null : peta(x['rencana']);   // v1.141.0: rencana remedial tugas dari tutor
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
            '${ak == null ? '' : '\nAkses ${teks(ak['jenis'])} ${teks(ak['status']).toLowerCase()} ${teks(ak['mulai'])} s/d ${teks(ak['selesai'])}'}'
            '${rr == null ? '' : '\nRemedial tugas dari ${teks(rr['tutor'])}: ${teks(rr['judul'])} (tidak dibuka tertulis)'}'),
        secondary: Lencana(teks(x['jenis']), warna: rem ? Colors.orange.shade800 : Colors.blue.shade700),
      ),
    );
  }
}


/// v1.134.0: akses susulan / remedial yang sudah dibuka untuk masa ini (per pembukaan), dan pembatalannya.
/// Akses yang sudah dipakai siswa (sudah mulai mengerjakan) atau sudah berakhir tidak bisa dibatalkan.
class AksesMasaScreen extends StatefulWidget {
  const AksesMasaScreen({super.key, required this.idMasa});
  final String idMasa;

  @override
  State<AksesMasaScreen> createState() => _AksesMasaScreenState();
}

class _AksesMasaScreenState extends State<AksesMasaScreen> {
  final Set<String> _pilih = {};
  final Set<String> _buka = {};
  String _jenis = 'Semua';
  String _cari = '';
  int _v = 0;
  bool _berubah = false;

  bool _bisa(Map<String, dynamic> x) => teks(x['status']) == 'Terbuka' && x['lewat'] != true;

  Future<void> _batalkan(List<Map<String, dynamic>> xs) async {
    final ids = xs.where(_bisa).map((x) => teks(x['id'])).toList();
    if (ids.isEmpty) return kabar(context, 'Tidak ada akses yang bisa dibatalkan.', galat: true);
    final ns = xs.where((x) => _bisa(x) && teks(x['jenis']) != 'Remedial').length;
    final c = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (dl) => AlertDialog(
        title: const Text('Batalkan akses ujian'),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('${ids.length} akses: $ns susulan, ${ids.length - ns} remedial.'),
          const SizedBox(height: 4),
          const Text('Siswa tidak bisa lagi mengerjakan lewat akses ini dan menerima pemberitahuan. '
              'Akses yang sudah dipakai atau sudah berakhir tidak ikut dibatalkan.', style: TextStyle(fontSize: 12)),
          const SizedBox(height: 8),
          TextField(controller: c, maxLines: 2, decoration: const InputDecoration(labelText: 'Alasan (wajib)', border: OutlineInputBorder())),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dl, false), child: const Text('Kembali')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Theme.of(dl).colorScheme.error),
            onPressed: () => Navigator.pop(dl, true),
            child: const Text('Batalkan akses'),
          ),
        ],
      ),
    );
    final alasan = c.text.trim();
    c.dispose();
    if (ok != true || !mounted) return;
    if (alasan.length < 5) return kabar(context, 'Alasan minimal 5 huruf.', galat: true);
    final r = await jalankan(context, () => Api.instance('waStafMasaAksesBatal', [_t, widget.idMasa, ids, alasan], const Duration(minutes: 3)),
        teksProses: 'Membatalkan akses...');
    if (!r.ok || !mounted) return;
    kabar(context, teks(peta(r.data)['pesan'], 'Akses dibatalkan.'));
    setState(() {
      _pilih.clear();
      _berubah = true;
      _v++;
    });
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) Navigator.of(context).pop(_berubah);
      },
      child: Scaffold(
        appBar: AppBar(title: const Text('Akses susulan & remedial')),
        body: Muatan<Map<String, dynamic>>(
          key: ValueKey('ak$_v'),
          muat: () async => peta(await Api.instance('waStafMasaAksesDaftar', [_t, widget.idMasa], const Duration(minutes: 2))),
          bangun: (c, d, segar) {
            final q = _cari.toLowerCase();
            bool cocok(Map<String, dynamic> x) =>
                (_jenis == 'Semua' || teks(x['jenis']) == _jenis) &&
                (q.isEmpty || '${teks(x['nama'])} ${teks(x['rombel'])} ${teks(x['mapel'])}'.toLowerCase().contains(q));
            final grup = daftar(d['grup']).map(peta).toList();
            final semua = [for (final g in grup) ...daftar(g['item']).map(peta)];
            final nPilih = semua.where((x) => _pilih.contains(teks(x['id'])) && _bisa(x)).length;
            return Column(children: [
              Expanded(
                child: RefreshIndicator(
                  onRefresh: segar,
                  child: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 16), children: [
                    Text('${teks(peta(d['masa'])['nama'])} · akses susulan & remedial yang sudah dibuka, per pembukaan. '
                        'Akses yang sudah dipakai siswa atau sudah berakhir tidak bisa dibatalkan.',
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
                    if (grup.isEmpty) const Kosong(pesan: 'Belum ada akses susulan atau remedial untuk masa ini.', ikon: Icons.event_available_rounded),
                    for (final g in grup) _kartuGrup(g, daftar(g['item']).map(peta).where(cocok).toList()),
                  ]),
                ),
              ),
              SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                  child: Row(children: [
                    if (nPilih > 0) TextButton(onPressed: () => setState(_pilih.clear), child: const Text('Batal pilih')),
                    const Spacer(),
                    FilledButton.icon(
                      style: FilledButton.styleFrom(backgroundColor: Theme.of(context).colorScheme.error),
                      onPressed: nPilih == 0 ? null : () => _batalkan(semua.where((x) => _pilih.contains(teks(x['id']))).toList()),
                      icon: const Icon(Icons.event_busy_rounded),
                      label: Text('Batalkan terpilih ($nPilih)'),
                    ),
                  ]),
                ),
              ),
            ]);
          },
        ),
      ),
    );
  }

  Widget _kartuGrup(Map<String, dynamic> g, List<Map<String, dynamic>> isi) {
    if (isi.isEmpty) return const SizedBox.shrink();
    final k = teks(g['kunci']);
    final terbuka = _buka.contains(k);
    final bisa = isi.where(_bisa).toList();
    final semuaDipilih = bisa.isNotEmpty && bisa.every((x) => _pilih.contains(teks(x['id'])));
    final idP = teks(g['idPermohonan']);
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 4),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        ListTile(
          onTap: () => setState(() => terbuka ? _buka.remove(k) : _buka.add(k)),
          title: Text('${teks(g['mulai'])} s/d ${teks(g['selesai'])}', style: const TextStyle(fontWeight: FontWeight.w700)),
          subtitle: Text('${g['susulan'] ?? 0} susulan · ${g['remedial'] ?? 0} remedial · bisa dibatalkan ${bisa.length}'
              '\nDibuka ${teks(g['oleh'], '-')} ${teks(g['waktu'])}${g['massal'] == true ? ' (massal)' : (idP.isEmpty ? '' : ' · $idP')}'),
          isThreeLine: true,
          trailing: Icon(terbuka ? Icons.expand_less_rounded : Icons.expand_more_rounded),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
          child: Wrap(spacing: 8, runSpacing: 4, children: [
            if (bisa.isNotEmpty)
              OutlinedButton(
                onPressed: () => setState(() {
                  final ids = bisa.map((x) => teks(x['id']));
                  semuaDipilih ? _pilih.removeAll(ids) : _pilih.addAll(ids);
                }),
                child: Text(semuaDipilih ? 'Batal pilih' : 'Pilih semua (${bisa.length})'),
              ),
            if (bisa.isNotEmpty)
              TextButton.icon(
                style: TextButton.styleFrom(foregroundColor: Theme.of(context).colorScheme.error),
                onPressed: () => _batalkan(bisa),
                icon: const Icon(Icons.event_busy_rounded, size: 18),
                label: Text('Batalkan semua (${bisa.length})'),
              ),
          ]),
        ),
        if (terbuka)
          for (final x in isi)
            CheckboxListTile(
              dense: true,
              value: _pilih.contains(teks(x['id'])),
              onChanged: _bisa(x) ? (v) => setState(() => v == true ? _pilih.add(teks(x['id'])) : _pilih.remove(teks(x['id']))) : null,
              title: Text(teks(x['nama'])),
              subtitle: Text('${teks(x['mapel'])} · ${teks(x['rombel'])}'),
              secondary: Lencana(
                _bisa(x) ? teks(x['jenis']) : (x['lewat'] == true && teks(x['status']) == 'Terbuka' ? 'Berakhir' : teks(x['status'])),
                warna: !_bisa(x) ? Colors.grey.shade600 : (teks(x['jenis']) == 'Remedial' ? Colors.orange.shade800 : Colors.blue.shade700),
              ),
            ),
      ]),
    );
  }
}
