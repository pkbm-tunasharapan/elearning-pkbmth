import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../api.dart';
import '../session.dart';
import '../widgets.dart';

String? get _t => Sesi.instance.token;

/// v1.169.0: Agenda Surat Yayasan & Lembaga. Nomor dihitung server (urut per register, tahun & jenis surat).
class AgendaSuratScreen extends StatefulWidget {
  const AgendaSuratScreen({super.key});

  @override
  State<AgendaSuratScreen> createState() => _AgendaSuratScreenState();
}

class _AgendaSuratScreenState extends State<AgendaSuratScreen> {
  String _reg = 'PKBM-TH';
  int _tahun = DateTime.now().year;
  Map<String, dynamic>? _d;
  String? _galat;
  String _cari = '';

  @override
  void initState() {
    super.initState();
    _muat();
  }

  Future<void> _muat() async {
    setState(() { _d = null; _galat = null; });
    try {
      final r = peta(await Api.instance('waStafRegSuratDaftar', [_t, {'register': _reg, 'tahun': _tahun}]));
      if (mounted) setState(() => _d = r);
    } catch (e) {
      if (mounted) setState(() => _galat = keGalat(e).ramah);
    }
  }

  Future<void> _form([Map<String, dynamic>? lama]) async {
    final d = _d;
    if (d == null) return;
    final jenis = daftar(d['jenis']).map(peta).toList();
    final bagian = daftar(d['bagian']).map(peta).where((b) {
      final k = teks(b['kode']);
      return _reg == 'YSA' ? k != 'PKBM-TH' : k != 'YSA';
    }).toList();
    String j = teks(lama?['jenis'], teks(jenis.first['nama']));
    String bg = teks(lama?['bagian'], _reg == 'YSA' ? 'Yayasan (Umum)' : 'Lembaga (PKBM)');
    DateTime tgl = DateTime.tryParse(teks(lama?['tanggal'])) ?? DateTime.now();
    final perihal = TextEditingController(text: teks(lama?['perihal']));
    final tujuan = TextEditingController(text: teks(lama?['tujuan']));
    final nomor = TextEditingController();
    var khusus = false;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, ss) => AlertDialog(
          title: Text(lama == null ? 'Surat baru · ${_reg == 'YSA' ? 'Yayasan' : 'Lembaga'}' : teks(lama['nomor'])),
          content: SizedBox(
            width: 460,
            child: SingleChildScrollView(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                if (lama == null) ...[
                  DropdownButtonFormField<String>(
                    initialValue: j,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Jenis surat'),
                    items: [for (final x in jenis) DropdownMenuItem(value: teks(x['nama']), child: Text('${teks(x['nama'])} (${teks(x['kode'])})'))],
                    onChanged: (v) => ss(() => j = v ?? j),
                  ),
                  DropdownButtonFormField<String>(
                    initialValue: bg,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Bagian'),
                    items: [for (final x in bagian) DropdownMenuItem(value: teks(x['nama']), child: Text('${teks(x['nama'])} (${teks(x['kode'])})'))],
                    onChanged: (v) => ss(() => bg = v ?? bg),
                  ),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Tanggal surat'),
                    subtitle: Text('${tgl.day}/${tgl.month}/${tgl.year}'),
                    trailing: const Icon(Icons.calendar_month_outlined),
                    onTap: () async {
                      final p = await showDatePicker(context: c, initialDate: tgl, firstDate: DateTime(tgl.year - 1), lastDate: DateTime(tgl.year + 1, 12, 31));
                      if (p != null) ss(() => tgl = p);
                    },
                  ),
                ],
                if (lama == null) ...[
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    value: khusus,
                    title: const Text('Nomor khusus (format sendiri)'),
                    subtitle: const Text('Mis. 433.3.3.1/SKet/PKBM-TH/VI/2026. Tetap dicatat & dicek tidak kembar; urutan otomatis tidak bergeser.'),
                    onChanged: (v) => ss(() => khusus = v),
                  ),
                  if (khusus) TextField(controller: nomor, decoration: const InputDecoration(labelText: 'Nomor surat')),
                ],
                TextField(controller: perihal, maxLines: 3, minLines: 1, decoration: const InputDecoration(labelText: 'Perihal')),
                TextField(controller: tujuan, maxLines: 2, minLines: 1, decoration: const InputDecoration(labelText: 'Tujuan')),
                if (lama == null)
                  const Padding(
                    padding: EdgeInsets.only(top: 10),
                    child: Text('Tanpa nomor khusus, nomor dibuat otomatis saat disimpan. Nomor tidak bisa diubah setelah disimpan.', style: TextStyle(fontSize: 12)),
                  ),
              ]),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Batal')),
            FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(lama == null ? 'Simpan & catat nomor' : 'Simpan')),
          ],
        ),
      ),
    );
    if (ok != true || !mounted) return;
    try {
      final tg = '${tgl.year}-${tgl.month.toString().padLeft(2, '0')}-${tgl.day.toString().padLeft(2, '0')}';
      final r = peta(lama == null
          ? await Api.instance('waStafRegSuratTambah', [_t, {'register': _reg, 'tanggal': tg, 'jenis': j, 'bagian': bg, 'perihal': perihal.text, 'tujuan': tujuan.text, if (khusus) 'nomor': nomor.text.trim()}])
          : await Api.instance('waStafRegSuratUbah', [_t, {'id': lama['id'], 'perihal': perihal.text, 'tujuan': tujuan.text}]));
      if (!mounted) return;
      if (lama == null) {
        await Clipboard.setData(ClipboardData(text: teks(r['nomor'])));
        if (!mounted) return;
        await showDialog<void>(
          context: context,
          builder: (c) => AlertDialog(
            title: const Text('Nomor surat'),
            content: SelectableText(teks(r['nomor']), style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
            actions: [FilledButton(onPressed: () => Navigator.pop(c), child: const Text('Tutup (sudah disalin)'))],
          ),
        );
      }
      if (tgl.year != _tahun && lama == null) _tahun = tgl.year;
      _muat();
    } catch (e) {
      if (mounted) kabar(context, keGalat(e).ramah, galat: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final semua = daftar(_d?['surat']).map(peta).toList().reversed.toList();
    final q = _cari.toLowerCase();
    final surat = q.isEmpty
        ? semua
        : semua.where((s) => '${s['nomor']} ${s['perihal']} ${s['tujuan']} ${s['jenis']}'.toLowerCase().contains(q)).toList();
    return Scaffold(
      appBar: AppBar(title: const Text('Agenda Surat'), actions: [IconButton(onPressed: _muat, icon: const Icon(Icons.refresh))]),
      floatingActionButton: _d == null ? null : FloatingActionButton.extended(onPressed: () => _form(), icon: const Icon(Icons.add), label: const Text('Surat baru')),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
          child: Wrap(spacing: 10, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
            SegmentedButton<String>(
              segments: const [ButtonSegment(value: 'PKBM-TH', label: Text('Lembaga')), ButtonSegment(value: 'YSA', label: Text('Yayasan'))],
              selected: {_reg},
              onSelectionChanged: (s) { _reg = s.first; _muat(); },
            ),
            DropdownButton<int>(
              value: _tahun,
              items: [for (var y = DateTime.now().year + 1; y >= 2025; y--) DropdownMenuItem(value: y, child: Text('$y'))],
              onChanged: (v) { if (v != null) { _tahun = v; _muat(); } },
            ),
            SizedBox(
              width: 260,
              child: TextField(
                decoration: const InputDecoration(isDense: true, prefixIcon: Icon(Icons.search), hintText: 'Cari nomor / perihal / tujuan'),
                onChanged: (v) => setState(() => _cari = v),
              ),
            ),
          ]),
        ),
        Expanded(
          child: _galat != null
              ? Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(_galat!, textAlign: TextAlign.center)))
              : _d == null
                  ? const Center(child: CircularProgressIndicator())
                  : surat.isEmpty
                      ? const Center(child: Text('Belum ada surat.'))
                      : ListView.separated(
                          padding: const EdgeInsets.only(bottom: 90),
                          itemCount: surat.length,
                          separatorBuilder: (c, i) => const Divider(height: 1),
                          itemBuilder: (_, i) {
                            final s = surat[i];
                            return ListTile(
                              title: SelectableText(teks(s['nomor']), style: const TextStyle(fontWeight: FontWeight.w600)),
                              subtitle: Text('${teks(s['tanggal'])} · ${teks(s['jenis'])}\n${teks(s['perihal'])}'
                                  '${teks(s['tujuan']).isEmpty ? '' : '\nKepada: ${teks(s['tujuan'])}'}'),
                              isThreeLine: true,
                              trailing: IconButton(tooltip: 'Ubah perihal/tujuan', icon: const Icon(Icons.edit_outlined), onPressed: () => _form(s)),
                              onLongPress: () {
                                Clipboard.setData(ClipboardData(text: teks(s['nomor'])));
                                kabar(context, 'Nomor disalin');
                              },
                            );
                          },
                        ),
        ),
      ]),
    );
  }
}
