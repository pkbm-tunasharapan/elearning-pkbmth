import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../absensi/umum.dart';
import '../api.dart';
import '../berkas.dart';
import '../honor/honor.dart' show rp;
import '../session.dart';
import '../widgets.dart';

String? get _t => Sesi.instance.token;

/// v1.156.0: simulasi biaya pendidikan untuk calon siswa yang BELUM mendaftar (estimasi sampai lulus).
/// Kriteria biaya pendidikan sama dengan pendaftaran (usia & bulan daftar); nominal bisa disesuaikan khusus
/// untuk simulasi ini (pengaturan lembaga tidak berubah). Server: SimulasiBiaya.gs.
class SimulasiBiayaScreen extends StatefulWidget {
  const SimulasiBiayaScreen({super.key});

  @override
  State<SimulasiBiayaScreen> createState() => _SimulasiBiayaScreenState();
}

class _SimulasiBiayaScreenState extends State<SimulasiBiayaScreen> {
  final _nama = TextEditingController();
  String _jalur = 'link';
  int _kelas = 10;
  DateTime? _lahir;
  bool _pakaiUsia = false;
  final _usia = TextEditingController();
  DateTime _daftar = DateTime.now();
  String _wajibDidik = 'otomatis';
  final _ubah = {for (final k in _kolom) k.$1: TextEditingController()};
  Map<String, dynamic>? _hasil;

  static const _kolom = [
    ('daftar', 'Biaya pendaftaran'),
    ('aqr', 'Aktivasi QR ID Card'),
    ('didik', 'Biaya pendidikan (paket ini)'),
    ('uts', 'Biaya UTS (per ujian)'),
    ('uas', 'Biaya UAS (per ujian)'),
    ('upk', 'Biaya UPK'),
    ('potongan', 'Potongan biaya pendidikan'),
  ];

  @override
  void dispose() {
    _nama.dispose();
    _usia.dispose();
    for (final c in _ubah.values) {
      c.dispose();
    }
    super.dispose();
  }

  String _paket(int k) => k <= 6 ? 'A' : (k <= 9 ? 'B' : 'C');

  Map<String, dynamic> _isian() => {
        'nama': _nama.text.trim(),
        'jalur': _jalur,
        'kelas': _kelas,
        'tglLahir': _pakaiUsia || _lahir == null ? '' : tglIso(_lahir!),
        'usiaKini': _pakaiUsia ? _usia.text.trim() : '',
        'tglDaftar': tglIso(_daftar),
        'ubah': {
          for (final e in _ubah.entries)
            if (e.value.text.trim().isNotEmpty) e.key: e.value.text.replaceAll(RegExp(r'[^0-9]'), ''),
          'wajibDidik': _wajibDidik,
        },
      };

  bool _usiaSiap() {
    if (_pakaiUsia ? _usia.text.trim().isNotEmpty : _lahir != null) return true;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(_pakaiUsia ? 'Isi usia calon dulu.' : 'Pilih tanggal lahir calon dulu (atau pakai "Usia saat ini").')));
    return false;
  }

  Future<void> _hitung() async {
    if (!_usiaSiap()) return;
    final r = await jalankan(context, () async => peta(await Api.instance('waStafTagihanSimulasiBiaya', [_t, _isian()], const Duration(minutes: 2))), teksProses: 'Menghitung simulasi...');
    if (!r.ok || !mounted) return;
    setState(() => _hasil = r.data);
  }

  Future<void> _cetak() async {
    if (!_usiaSiap()) return;
    final r = await jalankan(context, () async => peta(await Api.instance('waStafTagihanSimulasiBiayaCetak', [_t, _isian()], const Duration(minutes: 3))), teksProses: 'Menyusun PDF...');
    if (!r.ok || !mounted) return;
    await bukaPdfB64(context, teks(r.data!['b64']), teks(r.data!['nama'], 'Simulasi_Biaya.pdf'));
  }

  Future<void> _pilihTgl(bool lahir) async {
    final kini = DateTime.now();
    final p = await showDatePicker(
      context: context,
      firstDate: lahir ? DateTime(kini.year - 80) : DateTime(kini.year, kini.month, kini.day),
      lastDate: lahir ? kini : kini.add(const Duration(days: 395)),
      initialDate: lahir ? (_lahir ?? DateTime(kini.year - 16)) : _daftar,
      initialDatePickerMode: lahir && _lahir == null ? DatePickerMode.year : DatePickerMode.day,
    );
    if (p == null) return;
    setState(() {
      if (lahir) {
        _lahir = p;
      } else {
        _daftar = p;
      }
      _hasil = null;
    });
  }

  void _berubah() => setState(() => _hasil = null);

  String _bawaan(String k) {
    final a = peta(_hasil?['aturan']);
    if (a.isEmpty) return 'Kosongkan = nominal bawaan lembaga';
    final v = switch (k) { 'didik' => a['didikPaket'], 'potongan' => 0, _ => a[k] };
    return 'Bawaan: ${rp(v)}';
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Simulasi biaya pendidikan')),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 32), children: [
        Text(
            'Estimasi biaya sejak mendaftar sampai lulus untuk calon siswa, tanpa harus mendaftar lebih dulu. '
            'Kriteria biaya pendidikan sama dengan pendaftaran (usia dan bulan daftar). Tidak ada data yang disimpan.',
            style: TextStyle(color: cs.onSurfaceVariant)),
        const SizedBox(height: 12),
        TextField(controller: _nama, decoration: const InputDecoration(labelText: 'Nama calon (opsional)', isDense: true)),
        const SizedBox(height: 12),
        const Text('Jalur pendaftaran', style: TextStyle(fontWeight: FontWeight.w700)),
        const SizedBox(height: 6),
        SegmentedButton<String>(
          showSelectedIcon: false,
          segments: const [
            ButtonSegment(value: 'link', label: Text('Link / referral'), icon: Icon(Icons.link)),
            ButtonSegment(value: 'standar', label: Text('Langsung'), icon: Icon(Icons.how_to_reg_outlined)),
          ],
          selected: {_jalur},
          onSelectionChanged: (v) => setState(() {
            _jalur = v.first;
            _hasil = null;
          }),
        ),
        const SizedBox(height: 12),
        DropdownButtonFormField<int>(
          initialValue: _kelas,
          decoration: const InputDecoration(labelText: 'Kelas tujuan', isDense: true),
          items: [for (var k = 1; k <= 12; k++) DropdownMenuItem(value: k, child: Text('Kelas $k · Paket ${_paket(k)}'))],
          onChanged: (v) => setState(() {
            _kelas = v ?? _kelas;
            _hasil = null;
          }),
        ),
        const SizedBox(height: 8),
        // v1.156.1: usia wajib (kriteria pendaftaran): tanggal lahir, atau angka usia bila tanggal lahir belum diketahui
        const Text('Usia calon (wajib, kriteria biaya pendidikan)', style: TextStyle(fontWeight: FontWeight.w700)),
        const SizedBox(height: 6),
        SegmentedButton<bool>(
          showSelectedIcon: false,
          segments: const [
            ButtonSegment(value: false, label: Text('Tanggal lahir'), icon: Icon(Icons.cake_outlined)),
            ButtonSegment(value: true, label: Text('Usia saat ini'), icon: Icon(Icons.pin_outlined)),
          ],
          selected: {_pakaiUsia},
          onSelectionChanged: (v) => setState(() {
            _pakaiUsia = v.first;
            _hasil = null;
          }),
        ),
        if (_pakaiUsia)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: TextField(
              controller: _usia,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(2)],
              onChanged: (_) => _berubah(),
              decoration: InputDecoration(labelText: 'Usia saat ini', helperText: 'Usia pada tahun daftar (${_daftar.year}) dihitung otomatis', suffixText: 'tahun', isDense: true),
            ),
          )
        else
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.cake_outlined),
            title: const Text('Tanggal lahir'),
            subtitle: Text(_lahir == null ? 'Ketuk untuk memilih' : '${tglIndo(tglIso(_lahir!))} · usia ${_daftar.year - _lahir!.year} tahun pada ${_daftar.year}'),
            onTap: () => _pilihTgl(true),
          ),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.event_outlined),
          title: const Text('Rencana tanggal daftar'),
          subtitle: Text(tglIndo(tglIso(_daftar))),
          onTap: () => _pilihTgl(false),
        ),
        ExpansionTile(
          tilePadding: EdgeInsets.zero,
          title: const Text('Sesuaikan nominal', style: TextStyle(fontWeight: FontWeight.w700)),
          subtitle: const Text('Hanya untuk simulasi ini; pengaturan lembaga tidak berubah'),
          children: [
            DropdownButtonFormField<String>(
              initialValue: _wajibDidik,
              decoration: const InputDecoration(labelText: 'Biaya pendidikan', isDense: true),
              items: const [
                DropdownMenuItem(value: 'otomatis', child: Text('Otomatis sesuai kriteria pendaftaran')),
                DropdownMenuItem(value: 'ya', child: Text('Dikenakan')),
                DropdownMenuItem(value: 'tidak', child: Text('Tidak dikenakan (dibebaskan)')),
              ],
              onChanged: (v) => setState(() {
                _wajibDidik = v ?? 'otomatis';
                _hasil = null;
              }),
            ),
            for (final k in _kolom)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: TextField(
                  controller: _ubah[k.$1],
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  onChanged: (_) => _berubah(),
                  decoration: InputDecoration(labelText: k.$2, prefixText: 'Rp ', helperText: _bawaan(k.$1), isDense: true),
                ),
              ),
            const SizedBox(height: 8),
          ],
        ),
        const SizedBox(height: 12),
        Row(children: [
          Expanded(child: FilledButton.icon(onPressed: _hitung, icon: const Icon(Icons.calculate_outlined), label: const Text('Hitung'))),
          const SizedBox(width: 8),
          Expanded(child: OutlinedButton.icon(onPressed: _cetak, icon: const Icon(Icons.print_outlined), label: const Text('Cetak PDF'))),
        ]),
        if (_hasil != null) ..._tampilHasil(_hasil!, cs),
      ]),
    );
  }

  List<Widget> _tampilHasil(Map<String, dynamic> d, ColorScheme cs) {
    final c = peta(d['calon']), didik = peta(d['didik']);
    final item = daftar(d['item']).map(peta).toList();
    final awal = item.where((t) => teks(t['kelompok']) == 'awal').toList();
    final perTahun = daftar(d['perTahun']).map(peta).toList();
    Widget baris(String a, dynamic b, {bool tebal = false}) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(child: Text(a, style: TextStyle(fontWeight: tebal ? FontWeight.w800 : null))),
            Text(rp(b), style: TextStyle(fontWeight: tebal ? FontWeight.w800 : FontWeight.w600)),
          ]),
        );
    return [
      const SizedBox(height: 16),
      Card(
        color: cs.primaryContainer,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Total perkiraan sampai lulus: ${rp(d['total'])}', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
            const SizedBox(height: 4),
            Text('Kelas ${c['kelas']} sampai kelas ${c['kelasAkhir']} · Paket ${teks(c['paket'])} · ${c['lamaTahun']} tahun pelajaran · ${teks(d['namaJalur'])}'),
          ]),
        ),
      ),
      Card(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('Kriteria biaya pendidikan', style: TextStyle(fontWeight: FontWeight.w800)),
            for (final k in daftar(d['kriteria']).map(peta))
              ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                leading: Icon(k['ok'] == null ? Icons.help_outline : (k['ok'] == true ? Icons.check_circle : Icons.cancel),
                    color: k['ok'] == true ? Colors.green : (k['ok'] == false ? cs.error : cs.outline)),
                title: Text(teks(k['teks'])),
                subtitle: Text(teks(k['ket'])),
              ),
            Text('Biaya pendidikan ${didik['wajib'] == true ? 'DIKENAKAN' : 'TIDAK dikenakan'} · ${teks(didik['alasan'])}', style: const TextStyle(fontWeight: FontWeight.w700)),
          ]),
        ),
      ),
      Card(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('A. Biaya saat mendaftar', style: TextStyle(fontWeight: FontWeight.w800)),
            for (final t in awal) baris(teks(t['uraian']), t['jumlah']),
            const Divider(),
            baris('Jumlah A', d['totalAwal'], tebal: true),
            const SizedBox(height: 10),
            const Text('B. Biaya ujian sampai kelas akhir', style: TextStyle(fontWeight: FontWeight.w800)),
            for (final t in perTahun) baris('${teks(t['tahun'])} · kelas ${t['kelas']} (${daftar(t['rincian']).join(', ')})', t['jumlah']),
            const Divider(),
            baris('Jumlah B', d['totalUjian'], tebal: true),
          ]),
        ),
      ),
      if (daftar(d['saran']).isNotEmpty || daftar(d['ubahan']).isNotEmpty)
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('Catatan', style: TextStyle(fontWeight: FontWeight.w800)),
              for (final s in daftar(d['saran'])) Padding(padding: const EdgeInsets.only(top: 4), child: Text('• ${teks(s)}')),
              for (final u in daftar(d['ubahan']).map(peta))
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text('• Disesuaikan: ${teks(u['label'])} ${teks(u['kunci']) == 'potongan' ? rp(u['jadi']) : '${rp(u['asli'])} → ${rp(u['jadi'])}'}'),
                ),
            ]),
          ),
        ),
    ];
  }
}
