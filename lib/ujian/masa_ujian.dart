import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../absensi/umum.dart';
import '../api.dart';
import '../berkas.dart';
import '../penanda.dart' show stafSimpan, umurSimpanTeks;
import '../session.dart';
import '../widgets.dart';
import '../zip_sederhana.dart';
import 'analisis_masa.dart';
import 'naskah_siswa.dart';
import 'cetak_masa.dart';
import 'daftar_periksa.dart';
import 'kartu_ujian.dart';
import 'kisi_kisi.dart';
import 'laporan_dinas.dart';
import 'laporan_kesiapan.dart';
import 'pantau_susulan.dart';
import 'pengawas.dart';
import 'rekap_nilai_masa.dart';
import 'tinjauan.dart';

String? get _t => Sesi.instance.token;

// v1.124.2: warna lencana status masa ujian menurut fase (server: fase = akan / berlangsung / selesai)
Color _warnaMasa(Map<String, dynamic> m) {
  if (teks(m['status'], 'Draft') == 'Draft') return Colors.orange.shade800;
  return switch (teks(m['fase'])) {
    'berlangsung' => Colors.blue.shade700,
    'selesai' => Colors.blueGrey.shade600,
    _ => Colors.green.shade700,
  };
}

const _namaJenis = {'UTS': 'UTS', 'UAS': 'UAS', 'UPK': 'UPK (kelulusan)', 'LAIN': 'Ujian Lainnya', 'TRYOUT': 'Tryout'};
const _hariNama = ['Senin', 'Selasa', 'Rabu', 'Kamis', 'Jumat', 'Sabtu', 'Minggu'];

String _hari(String iso) {
  final d = DateTime.tryParse(iso);
  return d == null ? '' : _hariNama[d.weekday - 1];
}

Future<String?> _pilihTgl(BuildContext context, String awal, {String? dari, String? sampai}) async {
  final n = DateTime.now();
  final a = DateTime.tryParse(dari ?? '') ?? DateTime(n.year - 1);
  final b = DateTime.tryParse(sampai ?? '') ?? DateTime(n.year + 2);
  var i = DateTime.tryParse(awal) ?? n;
  if (i.isBefore(a)) i = a;
  if (i.isAfter(b)) i = b;
  final d = await showDatePicker(context: context, firstDate: a, lastDate: b, initialDate: i);
  return d == null ? null : tglIso(d);
}

Future<String?> _pilihJam(BuildContext context, String awal) async {
  final p = awal.split(':');
  final t = await showTimePicker(
    context: context,
    initialTime: TimeOfDay(hour: int.tryParse(p.first) ?? 7, minute: p.length > 1 ? int.tryParse(p[1]) ?? 30 : 30),
    builder: (c, w) => MediaQuery(data: MediaQuery.of(c).copyWith(alwaysUse24HourFormat: true), child: w!),
  );
  return t == null ? null : '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
}

// v1.118.0: jendela waktu slot. Batas masuk biasa = 15 menit pertama (UJ.MASUK_MENIT di server).
const int _masukMenit = 15;
int _menit(String j) {
  final p = j.split(':');
  return p.length < 2 ? -1 : (int.tryParse(p[0]) ?? 0) * 60 + (int.tryParse(p[1]) ?? 0);
}
String _jamDari(int n) => '${(n ~/ 60).toString().padLeft(2, '0')}:${(n % 60).toString().padLeft(2, '0')}';
/// Pesan galat bila jam tutup terlalu cepat; null bila sah / kosong.
String? _cekTutup(String jam, int durasi, String tutup) {
  if (tutup.isEmpty) return null;
  final min = _menit(jam) + durasi + _masukMenit;
  return _menit(tutup) < min ? 'Jam tutup paling cepat ${_jamDari(min)} (jam mulai + durasi + $_masukMenit menit).' : null;
}

String _pesertaTeks(Map<String, dynamic> m) {
  final ps = peta(m['peserta']);
  switch (teks(ps['mode'])) {
    case 'rombel':
      return '${daftar(ps['rombel']).length} rombel';
    case 'siswa':
      return '${daftar(ps['siswa']).length} siswa tertentu';
    case 'unit':
      return '${daftar(ps['unit']).length} unit';
    default:
      return 'Semua siswa & rombel';
  }
}

/// v1.52.0: Masa Ujian serentak (UTS / UAS / Ujian Lainnya / Tryout) dengan tanggal bebas, peserta pilihan,
/// dan slot harian yang berlaku bersamaan untuk semua rombel peserta (tatap muka maupun full online, di APK).
class MasaUjianScreen extends StatefulWidget {
  const MasaUjianScreen({super.key});

  @override
  State<MasaUjianScreen> createState() => _MasaUjianScreenState();
}

class _MasaUjianScreenState extends State<MasaUjianScreen> {
  int _ulang = 0;
  bool _awal = true;

  Future<Map<String, dynamic>> _muat() async {
    // v1.113.0: pembukaan pertama dari simpanan Supabase (bila segar); sesudah perubahan -> Apps Script
    if (_awal) {
      _awal = false;
      final a = await stafSimpan(_t, 'waStafMasaDaftar', const []);
      if (a != null && a.data is Map) {
        final d = peta(a.data);
        try {
          final dr = await stafSimpan(_t, 'waStafMasaDraf', const []);
          d['_draf'] = dr != null && dr.data is Map ? peta(dr.data) : peta(await Api.instance('waStafMasaDraf', [_t]));
        } catch (_) {}
        return d;
      }
    }
    final d = peta(await Api.instance('waStafMasaDaftar', [_t], const Duration(seconds: 90)));
    try {
      d['_draf'] = peta(await Api.instance('waStafMasaDraf', [_t]));
    } catch (_) {}
    return d;
  }

  Future<void> _form(Map<String, dynamic> d, [Map<String, dynamic>? m, Map<String, dynamic>? awal]) async {
    final id = await Navigator.of(context).push<String>(MaterialPageRoute(builder: (_) => _FormMasa(data: d, masa: m, awal: awal)));
    if (id == null || !mounted) return;
    setState(() => _ulang++);
    if (m == null) await _buka(id);
  }

  // v1.63.0: setujui draf dari kalender akademik apa adanya
  Future<void> _setujuiDraf(Map<String, dynamic> d, Map<String, dynamic> x) async {
    if (!await konfirmasi(context, 'Setujui ${teks(x['nama'])}?', 'Masa ujian dibuat untuk ${teks(x['rentang'])} (online). Setelah itu atur mapel per hari, rombel, dan pengawas.', ya: 'Setujui')) return;
    if (!mounted) return;
    final kkm = angka(peta(d['_draf'])['kkm'], 70);
    final r = await jalankan(context, () async => peta(await Api.instance('waStafMasaSimpan', [
          _t,
          {'nama': x['nama'], 'jenis': x['jenis'], 'smt': x['smt'], 'dari': x['dari'], 'sampai': x['sampai'], 'kkm': kkm, 'cakupan': 'UAS', 'mode': 'Online', 'peserta': x['peserta']}
        ])), teksProses: 'Membuat masa ujian...');
    if (!r.ok || !mounted) return;
    setState(() => _ulang++);
    await _buka(teks(r.data!['id']));
  }

  Widget _kartuDraf(Map<String, dynamic> d, Map<String, dynamic> x) {
    final sudah = teks(x['sudah']);
    return Card(
      color: Theme.of(context).colorScheme.secondaryContainer.withValues(alpha: 0.5),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 8),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(child: Text(teks(x['nama']), style: const TextStyle(fontWeight: FontWeight.w800))),
            Lencana(sudah.isEmpty ? 'Draf kalender' : 'Sudah dibuat', warna: sudah.isEmpty ? Colors.indigo : Colors.green.shade700),
          ]),
          const SizedBox(height: 4),
          Text('Sesi ${x['sesi']} · ${teks(x['rentang'])}', style: const TextStyle(fontSize: 13)),
          Text(teks(x['cakupanTeks']), style: const TextStyle(fontSize: 12.5)),
          const SizedBox(height: 6),
          if (sudah.isEmpty)
            Wrap(spacing: 8, children: [
              FilledButton.tonal(onPressed: () => _setujuiDraf(d, x), child: const Text('Setujui')),
              OutlinedButton(
                onPressed: () => _form(d, null, {'nama': x['nama'], 'jenis': x['jenis'], 'smt': x['smt'], 'dari': x['dari'], 'sampai': x['sampai'], 'peserta': x['peserta']}),
                child: const Text('Ubah dulu'),
              ),
            ])
          else
            TextButton(onPressed: () => _buka(sudah), child: const Text('Buka masa ujian')),
        ]),
      ),
    );
  }

  Future<void> _buka(String id) async {
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => MasaRinciScreen(id: id)));
    if (mounted) setState(() => _ulang++);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Masa Ujian Serentak'), actions: [
        IconButton(tooltip: 'Buat kode akses semua siswa', icon: const Icon(Icons.vpn_key_outlined), onPressed: () => generateKodeAksesMassal(context)),
        IconButton(
          tooltip: 'Laporan Dinas (SK, jadwal, naskah soal, lembar jawaban)',
          icon: const Icon(Icons.assignment_outlined),
          onPressed: () async {
            final j = await showDialog<String>(
              context: context,
              builder: (c) => SimpleDialog(title: const Text('Laporan Dinas untuk'), children: [
                for (final x in const [('UAS', 'Asesmen Sumatif Akhir Semester (ASAS)'), ('UTS', 'Asesmen Sumatif Tengah Semester'), ('UPK', 'Ujian Pendidikan Kesetaraan')])
                  SimpleDialogOption(onPressed: () => Navigator.pop(c, x.$1), child: Text(x.$2)),
              ]),
            );
            if (j != null && context.mounted) Navigator.of(context).push(MaterialPageRoute(builder: (_) => LaporanDinasScreen(jenis: j)));
          },
        ),
        IconButton(
          tooltip: 'Tinjauan pelanggaran berat',
          icon: const Icon(Icons.gavel_rounded),
          onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const TinjauanPelanggaranScreen())),
        ),
        IconButton(
          tooltip: 'Aturan sanksi',
          icon: const Icon(Icons.rule_rounded),
          onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const AturanSanksiScreen())),
        ),
      ]),
      body: Muatan<Map<String, dynamic>>(
        key: ValueKey('mu$_ulang'),
        muat: _muat,
        bangun: (c, d, segar) {
          final masa = daftar(d['masa']).map(peta).toList();
          final dr = peta(d['_draf']);
          final draf = daftar(dr['draf']).map(peta).toList();
          return Stack(children: [
            RefreshIndicator(
              onRefresh: segar,
              child: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 96), children: [
                const Text(
                    'Semua ujian (UTS, UAS, UPK, Ujian Lainnya, Tryout) diatur di sini. Kalender akademik memberi draf waktu pelaksanaan; '
                    'setujui atau ubah dulu tanggalnya, lalu atur mapel per hari, rombel, mode online/offline, dan pengawas. Soal dari bank soal kurikulum.',
                    style: TextStyle(fontSize: 12.5)),
                const SizedBox(height: 12),
                if (draf.isNotEmpty) ...[
                  const JudulBagian('Draf dari kalender akademik', sub: 'Setujui untuk membuat masa ujian, atau ubah tanggalnya dulu.'),
                  for (final x in draf) _kartuDraf(d, x),
                  const SizedBox(height: 8),
                ],
                if (dr.isNotEmpty && dr['upkDiatur'] != true)
                  const Padding(
                    padding: EdgeInsets.only(bottom: 8),
                    child: Text('Sesi UPK belum diatur. Atur di menu Tahun Ajaran agar draf UPK kelas akhir muncul.', style: TextStyle(fontSize: 12)),
                  ),
                if (masa.isNotEmpty) const JudulBagian('Masa ujian'),
                if (masa.isEmpty) const Kosong(pesan: 'Belum ada masa ujian. Tekan "Masa ujian baru".', ikon: Icons.event_available_outlined),
                for (final m in masa)
                  Card(
                    child: ListTile(
                      onTap: () => _buka(teks(m['id'])),
                      title: Text(teks(m['nama']), style: const TextStyle(fontWeight: FontWeight.w700)),
                      subtitle: Text('${_namaJenis[teks(m['jenis'])] ?? teks(m['jenis'])} · Semester ${m['smt']} · ${teks(m['mode'], 'Online')} · ${teks(m['dari'])} s.d. ${teks(m['sampai'])}\n'
                          '${_pesertaTeks(m)} · ${m['jumlahSlot'] ?? 0} slot · ${m['jumlahJadwal'] ?? 0} jadwal kelas'),
                      isThreeLine: true,
                      trailing: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 140), child: Lencana(teks(m['status'], 'Draft'), warna: _warnaMasa(m))),
                    ),
                  ),
              ]),
            ),
            Positioned(
              right: 16,
              bottom: 16,
              child: FloatingActionButton.extended(onPressed: () => _form(d), icon: const Icon(Icons.add_rounded), label: const Text('Masa ujian baru')),
            ),
          ]);
        },
      ),
    );
  }
}

// ---------------------------------------------------------------- form masa
class _FormMasa extends StatefulWidget {
  const _FormMasa({required this.data, this.masa, this.awal});
  final Map<String, dynamic> data;
  final Map<String, dynamic>? masa;
  final Map<String, dynamic>? awal; // v1.63.0: isian awal dari draf kalender (masa baru)

  @override
  State<_FormMasa> createState() => _FormMasaState();
}

class _FormMasaState extends State<_FormMasa> {
  final _nama = TextEditingController();
  final _kkm = TextEditingController();
  final _catatan = TextEditingController();
  String _jenis = 'UTS', _mode = 'semua', _cakupan = 'UAS', _cara = 'Online';
  bool _pisahUnit = false;
  int _smt = 1;
  String _dari = '', _sampai = '';
  final Set<String> _rombel = {};
  final Set<String> _siswa = {};
  final Set<String> _unit = {};   // v1.83.0
  String _tempat = '';   // v1.87.1: 'Full online' | 'Di unit' ('' = belum ditentukan)
  final Set<String> _unitTempat = {};
  String _perangkat = 'APK';   // v1.114.0: 'APK' | 'APK+Web'

  @override
  void initState() {
    super.initState();
    final m = widget.masa ?? widget.awal;
    final b = peta(widget.data['bawaan']);
    _kkm.text = '${b['kkm'] ?? 70}';
    if (m != null) {
      _nama.text = teks(m['nama']);
      _kkm.text = teks(m['kkm'], _kkm.text);
      _catatan.text = teks(m['catatan']);
      _jenis = teks(m['jenis'], 'UTS');
      _smt = angka(m['smt'], 1);
      _dari = teks(m['dari']);
      _sampai = teks(m['sampai']);
      _cakupan = teks(m['cakupan'], 'UAS');
      _cara = teks(m['mode'], 'Online');
      _pisahUnit = m['pisahUnit'] == true;
      final ps = peta(m['peserta']);
      _mode = teks(ps['mode'], 'semua');
      _rombel.addAll(daftar(ps['rombel']).map((e) => '$e'));
      _siswa.addAll(daftar(ps['siswa']).map((e) => '$e'));
      _unit.addAll(daftar(ps['unit']).map((e) => '$e'));
      _tempat = teks(m['tempat']);
      _unitTempat.addAll(daftar(m['unitTempat']).map((e) => '$e'));
      _perangkat = teks(m['perangkat']) == 'APK+Web' ? 'APK+Web' : 'APK';
    }
  }

  @override
  void dispose() {
    for (final c in [_nama, _kkm, _catatan]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _pilihSiswa() async {
    final wb = daftar(widget.data['wb']).map(peta).toList();
    final hasil = await showDialog<Set<String>>(context: context, builder: (_) => _DialogSiswa(wb: wb, awal: _siswa));
    if (hasil != null) setState(() => _siswa..clear()..addAll(hasil));
  }

  Future<void> _simpan() async {
    if (_dari.isEmpty || _sampai.isEmpty) return kabar(context, 'Pilih tanggal mulai dan selesai.', galat: true);
    final r = await jalankan(context, () async => peta(await Api.instance('waStafMasaSimpan', [
          _t,
          {
            if (widget.masa != null) 'id': widget.masa!['id'],
            'nama': _nama.text.trim(),
            'jenis': _jenis,
            'smt': _smt,
            'dari': _dari,
            'sampai': _sampai,
            'cakupan': _cakupan,
            'kkm': num.tryParse(_kkm.text.trim().replaceAll(',', '.')) ?? 70,
            'catatan': _catatan.text.trim(),
            'mode': _cara,
            'pisahUnit': _pisahUnit,
            'tempat': _cara == 'Offline' ? 'Di unit' : _tempat,
            'unitTempat': _unitTempat.toList(),
            'perangkat': _perangkat,
            'peserta': {'mode': _mode, 'rombel': _rombel.toList(), 'siswa': _siswa.toList(), 'unit': _unit.toList()},
          }
        ])), teksProses: 'Menyimpan masa ujian...');
    if (!r.ok || !mounted) return;
    Navigator.of(context).pop(teks(r.data!['id']));
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.data;
    final rombel = daftar(d['rombel']).map(peta).toList();
    final maksSmt = angka(d['jumlahSemester'], 2);
    final lain = _jenis == 'LAIN' || _jenis == 'TRYOUT' || _jenis == 'UPK';
    return Scaffold(
      appBar: AppBar(title: Text(widget.masa == null ? 'Masa ujian baru' : 'Ubah masa ujian')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        const Text('Jenis ujian', style: TextStyle(fontWeight: FontWeight.w700)),
        const SizedBox(height: 6),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final j in _namaJenis.entries)
            ChoiceChip(label: Text(j.value), selected: _jenis == j.key, onSelected: (_) => setState(() => _jenis = j.key)),
        ]),
        if (_jenis == 'TRYOUT')
          const Padding(
            padding: EdgeInsets.only(top: 6),
            child: Text('Tryout untuk menguji kesiapan sistem, kelancaran, dan pengamanan ujian. Nilainya tidak masuk rapor dan tidak memakai syarat kehadiran.',
                style: TextStyle(fontSize: 12)),
          ),
        if (_jenis == 'UPK')
          const Padding(
            padding: EdgeInsets.only(top: 6),
            child: Text('UPK (Ujian Pendidikan Kesetaraan) untuk kelas akhir (6, 9, 12). Peserta "Semua" otomatis berarti semua rombel kelas akhir. Nilai tidak masuk rapor.',
                style: TextStyle(fontSize: 12)),
          ),
        const SizedBox(height: 14),
        const Text('Pelaksanaan (bawaan untuk semua jadwal)', style: TextStyle(fontWeight: FontWeight.w700)),
        const SizedBox(height: 6),
        SegmentedButton<String>(
          segments: const [
            ButtonSegment(value: 'Online', label: Text('Online (aplikasi)'), icon: Icon(Icons.phone_android_rounded)),
            ButtonSegment(value: 'Offline', label: Text('Offline (tulis)'), icon: Icon(Icons.description_outlined)),
          ],
          selected: {_cara},
          onSelectionChanged: (v) => setState(() => _cara = v.first),
        ),
        const Padding(
          padding: EdgeInsets.only(top: 4),
          child: Text('Offline: naskah & kunci dicetak dari bank soal, nilai diinput tutor di menu Nilai. Tiap jadwal mapel bisa diubah sendiri.', style: TextStyle(fontSize: 12)),
        ),
        const SizedBox(height: 12),
        const Text('Tempat pelaksanaan', style: TextStyle(fontWeight: FontWeight.w700)),
        const SizedBox(height: 6),
        if (_cara == 'Online')
          SegmentedButton<String>(
            segments: const [
              ButtonSegment(value: 'Full online', label: Text('Full online'), icon: Icon(Icons.public_rounded)),
              ButtonSegment(value: 'Di unit', label: Text('Online di unit'), icon: Icon(Icons.apartment_rounded)),
            ],
            emptySelectionAllowed: true,
            selected: {if (_tempat.isNotEmpty) _tempat},
            onSelectionChanged: (v) => setState(() => _tempat = v.isEmpty ? '' : v.first),
          ),
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text(
              _cara == 'Offline'
                  ? 'Ujian tulis selalu dikerjakan di unit. Pilih unitnya (kosong = unit belajar masing-masing).'
                  : _tempat == 'Full online'
                      ? 'Siswa mengerjakan lewat aplikasi dari mana saja, tidak perlu datang ke unit.'
                      : _tempat == 'Di unit'
                          ? 'Siswa mengerjakan lewat aplikasi di unit terpilih bersama pengawas (kosong = unit belajar masing-masing).'
                          : 'Pilih tempat pelaksanaan. Keterangannya tampil di item ujian, agenda siswa, dan sebagai pengganti tatap muka.',
              style: const TextStyle(fontSize: 12)),
        ),
        if (_cara == 'Offline' || _tempat == 'Di unit')
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Wrap(spacing: 6, runSpacing: 6, children: [
              for (final u in daftar(widget.data['unit']).map(peta))
                FilterChip(
                  label: Text(teks(u['nama'])),
                  selected: _unitTempat.contains(teks(u['id'])),
                  onSelected: (v) => setState(() => v ? _unitTempat.add(teks(u['id'])) : _unitTempat.remove(teks(u['id']))),
                ),
            ]),
          ),
        if (_cara == 'Online') ...[
          const SizedBox(height: 12),
          const Text('Perangkat ujian online', style: TextStyle(fontWeight: FontWeight.w700)),
          const SizedBox(height: 6),
          PilihPerangkatUjian(nilai: _perangkat, ubah: (v) => setState(() => _perangkat = v)),
        ],
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          value: _pisahUnit,
          onChanged: (v) => setState(() => _pisahUnit = v),
          title: const Text('Pisah ruang per unit belajar'),
          subtitle: const Text('Pengawas, daftar hadir, dan berita acara dibuat per rombel × unit.'),
        ),
        const SizedBox(height: 8),
        TextField(controller: _nama, decoration: InputDecoration(labelText: 'Nama masa ujian', hintText: '${_namaJenis[_jenis]} Semester $_smt 2026/2027')),
        const SizedBox(height: 14),
        SegmentedButton<int>(
          segments: [for (var s = 1; s <= maksSmt; s++) ButtonSegment(value: s, label: Text('Semester $s'))],
          selected: {_smt},
          onSelectionChanged: (v) => setState(() => _smt = v.first),
        ),
        const SizedBox(height: 14),
        Row(children: [
          Expanded(
            child: OutlinedButton.icon(
              icon: const Icon(Icons.event_rounded),
              label: Text(_dari.isEmpty ? 'Tanggal mulai' : '${_hari(_dari)}, $_dari'),
              onPressed: () async {
                final t = await _pilihTgl(context, _dari);
                if (t != null) setState(() { _dari = t; if (_sampai.isEmpty || _sampai.compareTo(t) < 0) _sampai = t; });
              },
            ),
          ),
          const Padding(padding: EdgeInsets.symmetric(horizontal: 8), child: Text('s.d.')),
          Expanded(
            child: OutlinedButton.icon(
              icon: const Icon(Icons.event_rounded),
              label: Text(_sampai.isEmpty ? 'Tanggal selesai' : '${_hari(_sampai)}, $_sampai'),
              onPressed: () async {
                final t = await _pilihTgl(context, _sampai.isEmpty ? _dari : _sampai, dari: _dari.isEmpty ? null : _dari);
                if (t != null) setState(() => _sampai = t);
              },
            ),
          ),
        ]),
        if (lain) ...[
          const SizedBox(height: 14),
          const Text('Cakupan bank soal', style: TextStyle(fontWeight: FontWeight.w700)),
          const SizedBox(height: 6),
          SegmentedButton<String>(
            segments: const [ButtonSegment(value: 'UTS', label: Text('Sesi sebelum UTS')), ButtonSegment(value: 'UAS', label: Text('Seluruh semester'))],
            selected: {_cakupan},
            onSelectionChanged: (v) => setState(() => _cakupan = v.first),
          ),
        ],
        const SizedBox(height: 14),
        TextField(controller: _kkm, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'KKM')),
        const SizedBox(height: 18),
        const Text('Peserta', style: TextStyle(fontWeight: FontWeight.w700)),
        const SizedBox(height: 6),
        SegmentedButton<String>(
          segments: const [
            ButtonSegment(value: 'semua', label: Text('Semua')),
            ButtonSegment(value: 'rombel', label: Text('Rombel')),
            ButtonSegment(value: 'siswa', label: Text('Siswa')),
            ButtonSegment(value: 'unit', label: Text('Unit')),
          ],
          selected: {_mode},
          onSelectionChanged: (v) => setState(() => _mode = v.first),
        ),
        const SizedBox(height: 8),
        if (_mode == 'semua') const Text('Semua siswa aktif di semua rombel yang punya mapel di slot jadwal.', style: TextStyle(fontSize: 12.5)),
        if (_mode == 'rombel')
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (final r in rombel)
              FilterChip(
                label: Text(teks(r['nama'])),
                selected: _rombel.contains(teks(r['id'])),
                onSelected: (v) => setState(() => v ? _rombel.add(teks(r['id'])) : _rombel.remove(teks(r['id']))),
              ),
          ]),
        if (_mode == 'unit') ...[
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (final u in daftar(d['unit']).map(peta))
              FilterChip(
                label: Text(teks(u['nama'])),
                selected: _unit.contains(teks(u['id'])),
                onSelected: (v) => setState(() => v ? _unit.add(teks(u['id'])) : _unit.remove(teks(u['id']))),
              ),
          ]),
          const SizedBox(height: 4),
          const Text('Hanya siswa unit terpilih yang bisa mulai ujian di masa ini. Unit lain bisa dibuatkan masa sendiri dengan tanggal, jam, '
              'mode, dan pengawas berbeda; mapel yang sama memakai ujian yang sama (nilai & rapor tetap satu).', style: TextStyle(fontSize: 12.5)),
        ],
        if (_mode == 'siswa')
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.people_alt_outlined),
            title: Text('${_siswa.length} siswa dipilih'),
            subtitle: const Text('Ujian dibuat untuk rombel mereka, tetapi hanya siswa terpilih yang bisa mulai.'),
            trailing: OutlinedButton(onPressed: _pilihSiswa, child: const Text('Pilih')),
          ),
        const SizedBox(height: 14),
        TextField(controller: _catatan, maxLines: 2, decoration: const InputDecoration(labelText: 'Catatan (opsional)')),
        const SizedBox(height: 20),
        FilledButton.icon(onPressed: _simpan, icon: const Icon(Icons.save_rounded), label: const Text('Simpan')),
      ]),
    );
  }
}

class _DialogSiswa extends StatefulWidget {
  const _DialogSiswa({required this.wb, required this.awal});
  final List<Map<String, dynamic>> wb;
  final Set<String> awal;

  @override
  State<_DialogSiswa> createState() => _DialogSiswaState();
}

class _DialogSiswaState extends State<_DialogSiswa> {
  late final Set<String> _pilih = {...widget.awal};
  String _cari = '';

  @override
  Widget build(BuildContext context) {
    final q = _cari.toLowerCase();
    final isi = widget.wb.where((w) => q.isEmpty || '${w['nama']} ${w['rombel']}'.toLowerCase().contains(q)).toList();
    return AlertDialog(
      title: Text('Pilih siswa (${_pilih.length})'),
      content: SizedBox(
        width: 480,
        height: 480,
        child: Column(children: [
          TextField(decoration: const InputDecoration(prefixIcon: Icon(Icons.search_rounded), hintText: 'Cari nama atau rombel'), onChanged: (v) => setState(() => _cari = v)),
          Expanded(
            child: ListView(children: [
              for (final w in isi)
                CheckboxListTile(
                  dense: true,
                  value: _pilih.contains(teks(w['id'])),
                  title: Text(teks(w['nama'])),
                  subtitle: Text(teks(w['rombel'])),
                  onChanged: (v) => setState(() => v == true ? _pilih.add(teks(w['id'])) : _pilih.remove(teks(w['id']))),
                ),
            ]),
          ),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Batal')),
        FilledButton(onPressed: () => Navigator.pop(context, _pilih), child: const Text('Pakai')),
      ],
    );
  }
}

// ---------------------------------------------------------------- rinci masa + slot
class MasaRinciScreen extends StatefulWidget {
  const MasaRinciScreen({super.key, required this.id});
  final String id;

  @override
  State<MasaRinciScreen> createState() => _MasaRinciScreenState();
}

class _MasaRinciScreenState extends State<MasaRinciScreen> {
  Map<String, dynamic>? _d, _daftar;
  String? _galat;
  List<Map<String, dynamic>> _slot = [];
  bool _berubah = false;

  @override
  void initState() {
    super.initState();
    _muat(awal: true);
  }

  Future<void> _muat({bool awal = false}) async {
    setState(() => _galat = null);
    try {
      // v1.113.0: pembukaan pertama dari simpanan Supabase (bila segar)
      final sb = awal ? await stafSimpan(_t, 'waStafMasaRinci', [widget.id]) : null;
      final d = sb != null && sb.data is Map
          ? peta(sb.data)
          : peta(await Api.instance('waStafMasaRinci', [_t, widget.id], const Duration(seconds: 90)));
      if (!mounted) return;
      setState(() {
        _d = d;
        _slot = daftar(d['slot']).map(peta).map((s) {
          final k = peta(s['komposisi']);
          return {...s, 'mudah': k['mudah'], 'sedang': k['sedang'], 'sulit': k['sulit']};
        }).toList();
        _berubah = false;
      });
    } on ApiException catch (e) {
      if (mounted) setState(() => _galat = e.ramah);
    }
  }

  Map<String, dynamic> get _masa => peta(_d?['masa']);
  bool get _draft => teks(_masa['status'], 'Draft') == 'Draft';
  List<Map<String, dynamic>> get _mapel => daftar(_d?['mapel']).map(peta).toList();

  void _urut() => _slot.sort((a, b) => '${a['tanggal']}${a['jam']}'.compareTo('${b['tanggal']}${b['jam']}'));

  Future<void> _ubahSlot([Map<String, dynamic>? s]) async {
    final hasil = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (_) => _DialogSlot(slot: s, mapel: _mapel, masa: _masa),
    );
    if (hasil == null) return;
    setState(() {
      if (s == null) {
        _slot.add(hasil);
      } else {
        s..clear()..addAll(hasil);
      }
      _urut();
      _berubah = true;
    });
  }

  Future<void> _usulan() async {
    final q = await showDialog<Map<String, dynamic>>(context: context, builder: (_) => const _DialogUsulan());
    if (q == null || !mounted) return;
    if (_slot.isNotEmpty && !await konfirmasi(context, 'Ganti slot yang ada?', 'Usulan otomatis menggantikan ${_slot.length} slot yang sedang disusun.', ya: 'Ganti')) return;
    if (!mounted) return;
    final r = await jalankan(context, () async => peta(await Api.instance('waStafMasaUsulan', [_t, widget.id, q], const Duration(seconds: 90))), teksProses: 'Menyusun usulan...');
    if (!r.ok || !mounted) return;
    setState(() {
      _slot = daftar(r.data!['slot']).map(peta).map((s) {
        final k = peta(s['komposisi']);
        return {...s, 'mudah': k['mudah'], 'sedang': k['sedang'], 'sulit': k['sulit']};
      }).toList();
      _berubah = true;
    });
    final sisa = daftar(r.data!['sisa']);
    if (sisa.isNotEmpty) kabar(context, '${sisa.length} mapel belum dapat hari: ${sisa.join(', ')}. Tambah jam per hari atau perpanjang masa.', galat: true);
  }

  // v1.82.0: templat Excel slot (berisi slot yang ada + pilihan mapel/rombel/mode)
  Future<void> _unduhTemplat() async {
    if (_berubah && !await _simpanSlot()) return;
    if (!mounted) return;
    final r = await jalankan(context, () async => peta(await Api.instance('waStafMasaSlotTemplat', [_t, widget.id], const Duration(minutes: 3))), teksProses: 'Menyiapkan templat...');
    if (!r.ok || r.data == null || !mounted) return;
    await bagikanXlsx(context, base64Decode(teks(r.data!['b64'])), teks(r.data!['nama'], 'Templat_Slot.xlsx'));
  }

  Future<void> _unggahTemplat() async {
    final f = await FilePicker.platform.pickFiles(type: FileType.custom, allowedExtensions: const ['xlsx'], withData: true);
    if (f == null || f.files.isEmpty || !mounted) return;
    final x = f.files.first;
    if (x.size > 4 * 1048576) return kabar(context, 'File terlalu besar (maksimal 4 MB).', galat: true);
    final Uint8List b = x.bytes ?? (x.path != null ? await File(x.path!).readAsBytes() : Uint8List(0));
    if (!mounted) return;
    final h = await jalankan(context, () async => peta(await Api.instance('waStafMasaSlotImporPratinjau', [_t, widget.id, {'b64': base64Encode(b)}], const Duration(minutes: 3))),
        teksProses: 'Memeriksa slot...');
    if (!h.ok || h.data == null || !mounted) return;
    final slot = daftar(h.data!['slot']).map(peta).toList();
    final galat = daftar(h.data!['galat']).map(peta).toList();
    final pakai = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('${slot.length} slot siap${galat.isEmpty ? '' : ' · ${galat.length} baris bermasalah'}'),
        content: SizedBox(
          width: 480,
          child: ListView(shrinkWrap: true, children: [
            if (slot.isNotEmpty) ...[
              Text('Disimpan langsung: ${slot.length} slot menggantikan seluruh slot masa ini${h.data!['adaPengawas'] == true ? ', dan penugasan pengawas diganti sesuai berkas' : ' (kolom pengawas kosong: penugasan pengawas tidak diubah)'}.',
                  style: const TextStyle(fontSize: 13)),
              const SizedBox(height: 6),
              for (final x in slot)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                      '${teks(x['tanggal'])} ${teks(x['jam'])}${teks(x['tutup']).isEmpty ? '' : '–${teks(x['tutup'])} (jendela)'} · ${teks(x['namaMapel'])} · ${teks(x['teksRombel'], 'Semua rombel')}'
                      '${teks(x['namaPengawas']).isEmpty ? '' : ' · ${teks(x['namaPengawas'])}'}${teks(x['ruang']).isEmpty ? '' : ' · ${teks(x['ruang'])}'}',
                      style: const TextStyle(fontSize: 12.5)),
                ),
            ],
            if (daftar(h.data!['rapat']).isNotEmpty) ...[
              const SizedBox(height: 10),
              _PeringatanRapat(daftar(h.data!['rapat']).map(peta).toList()),
            ],
            if (galat.isNotEmpty) ...[
              const SizedBox(height: 10),
              Text(slot.isEmpty ? 'Tidak ada slot yang bisa dipakai. Perbaiki baris berikut lalu unggah ulang:' : 'Baris berikut tidak dipakai (perbaiki lalu unggah ulang bila perlu):',
                  style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
              for (final g in galat) Padding(padding: const EdgeInsets.only(top: 4), child: Text('Baris ${teks(g['baris'])}: ${teks(g['pesan'])}', style: const TextStyle(fontSize: 12.5))),
            ],
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(slot.isEmpty ? 'Tutup' : 'Batal')),
          if (slot.isNotEmpty) FilledButton(onPressed: () => Navigator.pop(c, true), child: Text('Simpan ${slot.length} slot')),
        ],
      ),
    );
    if (pakai != true || !mounted) return;
    final t = await jalankan(context, () async => peta(await Api.instance('waStafMasaSlotImporTerapkan', [_t, widget.id, teks(h.data!['kunci'])], const Duration(minutes: 3))),
        teksProses: 'Menyimpan slot & pengawas...');
    if (!t.ok || t.data == null || !mounted) return;
    kabar(context, '${angka(t.data!['slot'])} slot disimpan${t.data!['pengawas'] == null ? '' : ' · ${angka(t.data!['pengawas'])} penugasan pengawas'}.');
    await _muat();
  }

  // v1.118.0: jendela waktu massal - semua slot (atau slot satu tanggal) dibuka serentak, mis. 10:00-22:00.
  Future<void> _jendelaMassal() async {
    final tgl = {for (final s in _slot) teks(s['tanggal'])}.toList()..sort();
    final h = await showDialog<Map<String, String>>(context: context, builder: (_) => _DialogJendela(tanggal: tgl));
    if (h == null || !mounted) return;
    final kena = _slot.where((s) => h['tanggal']!.isEmpty || teks(s['tanggal']) == h['tanggal']).toList();
    if (h['tutup']!.isNotEmpty) {
      for (final s in kena) {
        final g = _cekTutup(h['jam']!, angka(s['durasi']).toInt(), h['tutup']!);
        if (g != null) return kabar(context, '${teks(s['namaMapel'], teks(s['kode']))} (${s['durasi']} menit): $g', galat: true);
      }
    }
    setState(() {
      for (final s in kena) {
        if (h['tutup']!.isNotEmpty) s['jam'] = h['jam'];
        s['tutup'] = h['tutup'];
      }
      _urut();
      _berubah = true;
    });
    kabar(context, h['tutup']!.isEmpty
        ? 'Jendela waktu dihapus dari ${kena.length} slot. Tekan "Simpan slot".'
        : '${kena.length} slot dibuka ${h['jam']}–${h['tutup']}. Tekan "Simpan slot".');
  }

  Future<bool> _simpanSlot() async {
    final r = await jalankan(context, () => Api.instance('waStafMasaSlotSimpan', [
          _t,
          widget.id,
          _slot
              .map((s) => {
                    'tanggal': s['tanggal'], 'jam': s['jam'], 'durasi': s['durasi'], 'kode': s['kode'], 'jumlah': s['jumlah'], 'mudah': s['mudah'], 'sedang': s['sedang'], 'sulit': s['sulit'],
                    'rombel': daftar(s['rombel']), 'mode': teks(s['mode']), 'tutup': teks(s['tutup']),
                  })
              .toList(),
        ], const Duration(seconds: 90)), teksProses: 'Menyimpan slot...');
    if (!r.ok || !mounted) return false;
    kabar(context, 'Slot jadwal disimpan.');
    await _muat();
    return true;
  }

  Future<void> _kesiapan() async {
    if (_berubah && !await _simpanSlot()) return;
    if (!mounted) return;
    // v1.113.0: hasil pemeriksaan terakhir (<= 30 menit, tanpa perubahan data sesudahnya) dari Supabase; "Periksa ulang" -> Apps Script
    final sb = _berubah ? null : await stafSimpan(_t, 'waStafMasaKesiapan', [widget.id]);
    if (!mounted) return;
    if (sb != null && sb.data is Map) {
      await Navigator.of(context).push(MaterialPageRoute(builder: (_) => _KesiapanScreen(data: peta(sb.data), idMasa: widget.id, umurMs: sb.umurMs)));
      return;
    }
    await _kesiapanBaru(context, widget.id);
  }

  Future<void> _tetapkan() async {
    if (_berubah && !await _simpanSlot()) return;
    if (!mounted) return;
    if (_slot.isEmpty) return kabar(context, 'Tambahkan slot jadwal dulu.', galat: true);
    if (!await konfirmasi(context, 'Tetapkan ${teks(_masa['nama'])}?',
        '${_slot.length} slot akan dibuat untuk setiap rombel peserta yang punya mapel itu, pada tanggal dan jam yang sama. Siswa melihatnya di aplikasi; '
        'masa ujian terkunci sampai penetapan dibatalkan. Sebaiknya cek kesiapan ujian dulu.',
        ya: 'Tetapkan')) {
      return;
    }
    if (!mounted) return;
    final r = await jalankan(context, () async => peta(await Api.instance('waStafMasaTetapkan', [_t, widget.id], const Duration(minutes: 6))), teksProses: 'Menetapkan jadwal serentak...');
    if (!r.ok || !mounted) return;
    final ok = daftar(r.data!['ditetapkan']).length;
    final lewat = daftar(r.data!['lewat']).map(peta).toList();
    final info = daftar(r.data!['info']).map(teks).where((x) => x.isNotEmpty).toList();
    await showDialog<void>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('$ok jadwal kelas ditetapkan'),
        content: SizedBox(
          width: 480,
          child: ListView(shrinkWrap: true, children: [
            if (lewat.isEmpty) const Text('Semua jadwal berhasil ditetapkan.'),
            if (lewat.isNotEmpty) Text('${lewat.length} dilewati:', style: const TextStyle(fontWeight: FontWeight.w700)),
            for (final l in lewat) Text('• ${teks(l['nama'])}: ${teks(l['alasan'])}', style: const TextStyle(fontSize: 13)),
            if (info.isNotEmpty) ...[
              const SizedBox(height: 10),
              const Text('Penyesuaian otomatis:', style: TextStyle(fontWeight: FontWeight.w700)),
              for (final x in info) Text('• $x', style: const TextStyle(fontSize: 13)),
            ],
          ]),
        ),
        actions: [FilledButton(onPressed: () => Navigator.pop(c), child: const Text('OK'))],
      ),
    );
    _muat();
  }

  Future<void> _batal() async {
    final alasan = TextEditingController();
    final ya = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Batalkan penetapan?'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          const Text('Semua jadwal kelas dari masa ini dihapus dan item ujiannya dinonaktifkan. Sesi materi yang dinonaktifkan dan ujian kalender akademik yang diganti diaktifkan kembali. '
              'Hanya bisa selama belum ada siswa yang mengerjakan.'),
          const SizedBox(height: 10),
          TextField(controller: alasan, decoration: const InputDecoration(labelText: 'Alasan')),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Tidak')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Batalkan penetapan')),
        ],
      ),
    );
    final a = alasan.text.trim();
    alasan.dispose();
    if (ya != true || !mounted) return;
    final r = await jalankan(context, () => Api.instance('waStafMasaBatal', [_t, widget.id, a], const Duration(minutes: 3)), teksProses: 'Membatalkan...');
    if (r.ok && mounted) _muat();
  }

  String _namaRombelSlot(Map<String, dynamic> s) {
    final ids = daftar(s['rombel']).map((e) => '$e').toSet();
    final nama = <String>{};
    for (final m in _mapel) {
      for (final r in daftar(m['rombelId']).map(peta)) {
        if (ids.contains(teks(r['id']))) nama.add(teks(r['nama']));
      }
    }
    return 'Rombel: ${nama.isEmpty ? ids.join(', ') : (nama.toList()..sort()).join(', ')}';
  }

  Future<void> _kelengkapan() async {
    final daftarR = await jalankan(context, () async => peta(await Api.instance('waStafMasaKelengkapan', [_t, widget.id, ''], const Duration(minutes: 3))),
        teksProses: 'Menyiapkan daftar berkas...');
    if (!daftarR.ok || !mounted) return;
    final berkas = daftar(daftarR.data!['berkas']).map(peta).toList();
    if (berkas.isEmpty) return kabar(context, 'Tidak ada berkas kelengkapan.', galat: true);
    final hasil = <({String nama, List<int> isi})>[];
    final gagal = <String>[];
    final r = await jalankan(context, () async {
      // empat berkas sekaligus agar cepat; tiap berkas dibuat terpisah di server (hindari batas waktu)
      for (var i = 0; i < berkas.length; i += 4) {
        final potong = berkas.sublist(i, i + 4 > berkas.length ? berkas.length : i + 4);
        final isi = await Future.wait(potong.map((b) async {
          try {
            final x = peta(await Api.instance('waStafMasaKelengkapan', [_t, widget.id, teks(b['kode'])], const Duration(minutes: 5)));
            return (nama: teks(b['nama']), isi: base64Decode(teks(x['b64'])) as List<int>);
          } catch (_) {
            gagal.add(teks(b['nama']));
            return null;
          }
        }));
        for (final x in isi) {
          if (x != null) hasil.add(x);
        }
      }
      return true;
    }, teksProses: 'Menyusun ${berkas.length} berkas kelengkapan ujian... (bisa beberapa menit)');
    if (!r.ok || !mounted) return;
    if (hasil.isEmpty) return kabar(context, 'Berkas gagal dibuat. Coba lagi.', galat: true);
    final nama = teks(daftarR.data!['zip'], 'Kelengkapan_${teks(_masa['nama']).replaceAll(RegExp(r'[^A-Za-z0-9]+'), '_')}.zip');
    await bagikanZip(context, buatZip(hasil), nama);
    if (gagal.isNotEmpty && mounted) kabar(context, '${gagal.length} berkas gagal dibuat: ${gagal.take(3).join(', ')}${gagal.length > 3 ? ', ...' : ''}', galat: true);
  }

  Future<void> _naskah(String idUjian, bool kunci) async {
    final r = await jalankan(context, () async => peta(await Api.instance('waStafUjtNaskah', [_t, idUjian, kunci], const Duration(minutes: 2))),
        teksProses: kunci ? 'Menyusun kunci jawaban...' : 'Menyusun naskah ujian...');
    if (!r.ok || !mounted) return;
    await bukaPdfB64(context, teks(r.data!['b64']), teks(r.data!['nama'], 'naskah.pdf'));
  }

  Future<void> _ubahMasa() async {
    final r = await jalankan(context, () async => peta(await Api.instance('waStafMasaDaftar', [_t])), teksProses: 'Memuat...');
    if (!r.ok || !mounted) return;
    final id = await Navigator.of(context).push<String>(MaterialPageRoute(builder: (_) => _FormMasa(data: r.data!, masa: _masa)));
    if (id != null) _muat();
  }

  // v1.114.0: perangkat ujian (APK saja / APK + web), bisa diubah kapan saja
  Future<void> _ubahPerangkat() async {
    var pilih = teks(_masa['perangkat']) == 'APK+Web' ? 'APK+Web' : 'APK';
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, atur) => AlertDialog(
          title: const Text('Perangkat ujian'),
          content: SizedBox(width: 420, child: PilihPerangkatUjian(nilai: pilih, ubah: (v) => atur(() => pilih = v))),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Batal')),
            FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Simpan')),
          ],
        ),
      ),
    );
    if (ok != true || !mounted) return;
    final r = await jalankan(context, () => Api.instance('waStafMasaPerangkatSimpan', [_t, widget.id, pilih]), teksProses: 'Menyimpan...');
    if (!r.ok || !mounted) return;
    kabar(context, teks(peta(r.data)['pesan'], 'Perangkat ujian tersimpan.'));
    _muat();
  }

  // v1.131.0: verifikasi lokasi (GPS) saat mulai ujian; bisa diubah kapan saja
  Future<void> _ubahLokasi() async {
    const bawaan = {'lat': -6.767109753436235, 'lng': 108.51956775767269, 'radius': 30, 'nama': 'Kantor utama (Unit Sampiran)'};
    final l = peta(_masa['lokasi']);
    var aktif = l['aktif'] == true;
    final cLat = TextEditingController(text: teks(l['lat'], '${bawaan['lat']}'));
    final cLng = TextEditingController(text: teks(l['lng'], '${bawaan['lng']}'));
    final cRad = TextEditingController(text: teks(l['radius'], '${bawaan['radius']}'));
    final cNama = TextEditingController(text: teks(l['nama'], '${bawaan['nama']}'));
    var info = '';
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, atur) => AlertDialog(
          title: const Text('Verifikasi lokasi ujian'),
          content: SizedBox(
            width: 420,
            child: SingleChildScrollView(
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  value: aktif,
                  onChanged: (v) => atur(() => aktif = v == true),
                  title: const Text('Gunakan titik koordinat sebagai syarat ujian'),
                  subtitle: const Text('Siswa wajib menekan "Cek lokasi" (GPS) sebelum mulai. Fake GPS / mock location ditolak dan dicatat.'),
                ),
                if (aktif) ...[
                  TextField(controller: cNama, decoration: const InputDecoration(labelText: 'Nama lokasi')),
                  TextField(controller: cLat, keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true), decoration: const InputDecoration(labelText: 'Lintang (latitude)')),
                  TextField(controller: cLng, keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true), decoration: const InputDecoration(labelText: 'Bujur (longitude)')),
                  TextField(controller: cRad, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Toleransi jarak (meter)')),
                  const SizedBox(height: 8),
                  Wrap(spacing: 8, children: [
                    TextButton.icon(
                      onPressed: () async {
                        atur(() => info = 'Membaca lokasi...');
                        try {
                          final p = await lokasiAkurat(info: (m) => atur(() => info = m));
                          atur(() {
                            cLat.text = '${p.latitude}';
                            cLng.text = '${p.longitude}';
                            info = 'Lokasi Anda (akurasi ${p.accuracy.round()} m)${p.isMocked ? ' - PERINGATAN: lokasi palsu terdeteksi' : ''}.';
                          });
                        } catch (e) {
                          atur(() => info = e is ApiException ? e.ramah : 'Lokasi tidak terbaca.');
                        }
                      },
                      icon: const Icon(Icons.my_location_rounded),
                      label: const Text('Pakai lokasi saya'),
                    ),
                    TextButton(
                      onPressed: () => atur(() {
                        cLat.text = '${bawaan['lat']}';
                        cLng.text = '${bawaan['lng']}';
                        cRad.text = '${bawaan['radius']}';
                        cNama.text = '${bawaan['nama']}';
                        info = '';
                      }),
                      child: const Text('Kantor utama'),
                    ),
                  ]),
                  if (info.isNotEmpty) Text(info, style: const TextStyle(fontSize: 12)),
                ],
              ]),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Batal')),
            FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Simpan')),
          ],
        ),
      ),
    );
    final d = {
      'aktif': aktif,
      'lat': double.tryParse(cLat.text.trim().replaceAll(',', '.')),
      'lng': double.tryParse(cLng.text.trim().replaceAll(',', '.')),
      'radius': int.tryParse(cRad.text.trim()),
      'nama': cNama.text.trim(),
    };
    for (final x in [cLat, cLng, cRad, cNama]) {
      x.dispose();
    }
    if (ok != true || !mounted) return;
    final r = await jalankan(context, () => Api.instance('waStafMasaLokasiSimpan', [_t, widget.id, d]), teksProses: 'Menyimpan...');
    if (!r.ok || !mounted) return;
    kabar(context, teks(peta(r.data)['pesan'], 'Pengaturan lokasi tersimpan.'));
    _muat();
  }

  @override
  Widget build(BuildContext context) {
    if (_galat != null) return Scaffold(appBar: AppBar(title: const Text('Masa ujian')), body: PesanGalat(pesan: _galat!, ulangi: _muat));
    if (_d == null) return Scaffold(appBar: AppBar(title: const Text('Masa ujian')), body: const Center(child: CircularProgressIndicator()));
    final m = _masa;
    final draft = _draft;
    final perHari = <String, List<Map<String, dynamic>>>{};
    for (final s in _slot) {
      perHari.putIfAbsent(teks(s['tanggal']), () => []).add(s);
    }
    final terpakai = _slot.map((s) => teks(s['kode'])).toSet();
    final kertas = daftar(_d!['kertas']).map(peta).toList();
    final belum = _mapel.where((x) => !terpakai.contains(teks(x['kode']))).toList();
    return PopScope(
      canPop: !_berubah,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        final buang = await konfirmasi(context, 'Slot belum disimpan', 'Perubahan slot belum disimpan. Keluar tanpa menyimpan?', ya: 'Keluar');
        if (buang && context.mounted) {
          setState(() => _berubah = false);
          Navigator.of(context).pop();
        }
      },
      child: Scaffold(
        appBar: AppBar(title: Text(teks(m['nama'])), actions: [
          if (draft) IconButton(tooltip: 'Ubah masa ujian', onPressed: _ubahMasa, icon: const Icon(Icons.edit_outlined)),
          if (!draft) IconButton(tooltip: 'Cetak kartu peserta (PDF)', onPressed: () => cetakKartuMasa(context, widget.id), icon: const Icon(Icons.badge_outlined)),
          IconButton(tooltip: 'Muat ulang', onPressed: _muat, icon: const Icon(Icons.refresh_rounded)),
        ]),
        body: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 32), children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Expanded(child: Text('${_namaJenis[teks(m['jenis'])] ?? teks(m['jenis'])} · Semester ${m['smt']}', style: const TextStyle(fontWeight: FontWeight.w700))),
                  Flexible(child: Lencana(teks(m['status'], 'Draft'), warna: _warnaMasa(m))),
                ]),
                const SizedBox(height: 4),
                Text('${_hari(teks(m['dari']))}, ${teks(m['dari'])} s.d. ${_hari(teks(m['sampai']))}, ${teks(m['sampai'])}'),
                Text('Peserta: ${_pesertaTeks(m)} · KKM ${m['kkm']}${teks(m['cakupan']).isEmpty ? '' : ' · Cakupan ${teks(m['cakupan']) == 'UTS' ? 'sesi sebelum UTS' : 'seluruh semester'}'}'),
                if (!draft) Text('${_d!['jumlahJadwal'] ?? 0} jadwal kelas · ditetapkan ${teks(m['ditetapkanOleh'])} ${teks(m['ditetapkanPada'])}', style: const TextStyle(fontSize: 12.5)),
                if (teks(m['catatan']).isNotEmpty) Text(teks(m['catatan']), style: const TextStyle(fontSize: 12.5, fontStyle: FontStyle.italic)),
                // v1.114.0: perangkat ujian online, bisa diubah kapan saja (juga setelah ditetapkan)
                if (teks(m['mode'], 'Online') == 'Online')
                  Row(children: [
                    Icon(teks(m['perangkat']) == 'APK+Web' ? Icons.devices_rounded : Icons.phone_android_rounded, size: 18),
                    const SizedBox(width: 6),
                    Expanded(child: Text(teks(m['perangkat']) == 'APK+Web' ? 'Perangkat: aplikasi Android + browser (web)' : 'Perangkat: aplikasi Android saja')),
                    TextButton(onPressed: _ubahPerangkat, child: const Text('Ubah')),
                  ]),
                // v1.131.0: verifikasi lokasi GPS
                if (teks(m['mode'], 'Online') == 'Online')
                  Row(children: [
                    Icon(peta(m['lokasi'])['aktif'] == true ? Icons.where_to_vote_rounded : Icons.location_off_outlined, size: 18),
                    const SizedBox(width: 6),
                    Expanded(
                        child: Text(peta(m['lokasi'])['aktif'] == true
                            ? 'Cek lokasi wajib: ${teks(peta(m['lokasi'])['nama'])}, radius ${teks(peta(m['lokasi'])['radius'])} m'
                            : 'Cek lokasi: tidak diwajibkan')),
                    TextButton(onPressed: _ubahLokasi, child: const Text('Ubah')),
                  ]),
              ]),
            ),
          ),
          const SizedBox(height: 8),
          Wrap(spacing: 8, runSpacing: 8, children: [
            if (draft) OutlinedButton.icon(onPressed: _usulan, icon: const Icon(Icons.auto_awesome_outlined), label: const Text('Usulkan jadwal')),
            if (draft) OutlinedButton.icon(onPressed: () => _ubahSlot(), icon: const Icon(Icons.add_rounded), label: const Text('Tambah slot')),
            if (draft && _slot.isNotEmpty) OutlinedButton.icon(onPressed: _jendelaMassal, icon: const Icon(Icons.schedule_rounded), label: const Text('Atur jendela waktu')),
            if (draft) OutlinedButton.icon(onPressed: _unduhTemplat, icon: const Icon(Icons.download_rounded), label: const Text('Unduh templat slot & pengawas')),
            if (draft) OutlinedButton.icon(onPressed: _unggahTemplat, icon: const Icon(Icons.upload_file_rounded), label: const Text('Unggah templat slot & pengawas')),
            OutlinedButton.icon(onPressed: _kesiapan, icon: const Icon(Icons.fact_check_outlined), label: const Text('Cek kesiapan ujian')),
            // v1.83.0: cetak jadwal ujian & jadwal pengawasan
            OutlinedButton.icon(onPressed: () async { if (_berubah && !await _simpanSlot()) return; if (context.mounted) await cetakJadwalUjian(context, widget.id); },
                icon: const Icon(Icons.print_outlined), label: const Text('Cetak jadwal ujian')),
            OutlinedButton.icon(onPressed: () async { if (_berubah && !await _simpanSlot()) return; if (context.mounted) await cetakJadwalPengawas(context, widget.id); },
                icon: const Icon(Icons.assignment_ind_outlined), label: const Text('Cetak jadwal pengawas')),
            // v1.85.0: kisi-kisi per rombel (konteks masa ini)
            OutlinedButton.icon(onPressed: () async { if (_berubah && !await _simpanSlot()) return; if (context.mounted) await cetakKisiMasa(context, widget.id); },
                icon: const Icon(Icons.checklist_rounded), label: const Text('Cetak kisi-kisi')),
            OutlinedButton.icon(
              onPressed: () async {
                if (_berubah && !await _simpanSlot()) return;
                if (!context.mounted) return;
                await Navigator.of(context).push(MaterialPageRoute(builder: (_) => PenugasanPengawasScreen(idMasa: widget.id)));
              },
              icon: const Icon(Icons.badge_outlined),
              label: const Text('Atur pengawas'),
            ),
            OutlinedButton.icon(
              onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => KehadiranPesertaScreen(idMasa: widget.id))),
              icon: const Icon(Icons.how_to_reg_outlined),
              label: const Text('Syarat ujian'),
            ),
            if (!draft)
              OutlinedButton.icon(
                onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => LaporanKesiapanScreen(idMasa: widget.id))),
                icon: const Icon(Icons.assessment_outlined),
                label: const Text('Laporan kesiapan'),
              ),
            // v1.98.0: rekap nilai masa (termasuk tryout)
            if (!draft)
              OutlinedButton.icon(
                onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => RekapNilaiMasaScreen(idMasa: widget.id))),
                icon: const Icon(Icons.table_chart_outlined),
                label: const Text('Rekap nilai'),
              ),
            // v1.131.0: ujian tulis soal unik per siswa (pindai kartu -> cetak)
            if (_slot.any((s) => (teks(s['mode']).isEmpty ? teks(m['mode'], 'Online') : teks(s['mode'])) == 'Offline'))
              OutlinedButton.icon(
                onPressed: () async {
                  if (_berubah && !await _simpanSlot()) return;
                  if (!context.mounted) return;
                  await Navigator.of(context).push(MaterialPageRoute(builder: (_) => NaskahSiswaScreen(idMasa: widget.id)));
                },
                icon: const Icon(Icons.qr_code_scanner_rounded),
                label: const Text('Naskah tulis per siswa'),
              ),
            // v1.131.0: analisis hasil -> susulan & remedial massal (Admin & Kepala Sekolah)
            if (!draft && (Sesi.instance.peran == 'Admin' || Sesi.instance.peran == 'Kepala Sekolah'))
              OutlinedButton.icon(
                onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => AnalisisMasaScreen(idMasa: widget.id))),
                icon: const Icon(Icons.rule_rounded),
                label: const Text('Susulan & remedial'),
              ),
            // v1.137.0: dasbor pemantauan susulan & remedial (pengelola ujian)
            if (!draft && const ['Admin', 'Superadmin', 'Kepala Sekolah', 'Koordinator Kurikulum'].contains(Sesi.instance.peran))
              OutlinedButton.icon(
                onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => PantauSusulanScreen(idMasa: widget.id, namaMasa: teks(m['nama'])))),
                icon: const Icon(Icons.monitor_heart_rounded),
                label: const Text('Pantau susulan & remedial'),
              ),
          ]),
          const SizedBox(height: 8),
          JudulBagian('Slot jadwal (${_slot.length})', sub: draft ? 'Setiap slot berlaku serentak untuk semua rombel peserta.' : 'Terkunci. Batalkan penetapan untuk mengubah.'),
          if (_slot.isEmpty) const Kosong(pesan: 'Belum ada slot. Tekan "Usulkan jadwal" atau "Tambah slot".', ikon: Icons.event_busy_outlined),
          // v1.83.2: peringatan jeda antar-slot terlalu rapat (dihitung dari slot tersimpan)
          if (!_berubah && daftar(_d!['rapat']).isNotEmpty) _PeringatanRapat(daftar(_d!['rapat']).map(peta).toList()),
          for (final h in perHari.entries) ...[
            Padding(padding: const EdgeInsets.only(top: 8, bottom: 2), child: Text('${_hari(h.key)}, ${h.key}', style: const TextStyle(fontWeight: FontWeight.w700))),
            for (final s in h.value)
              Card(
                margin: const EdgeInsets.symmetric(vertical: 3),
                child: ListTile(
                  dense: true,
                  leading: Text(teks(s['tutup']).isEmpty ? teks(s['jam']) : '${teks(s['jam'])}\n–${teks(s['tutup'])}',
                      textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w800)),
                  title: Text(teks(s['namaMapel'], teks(s['kode']))),
                  subtitle: Text('${s['durasi']} menit · ${s['jumlah']} soal (${s['mudah'] ?? '-'}/${s['sedang'] ?? '-'}/${s['sulit'] ?? '-'})'
                      ' · ${teks(s['mode']).isEmpty ? teks(m['mode'], 'Online') : teks(s['mode'])}'
                      '${teks(s['tutup']).isEmpty ? '' : '\nJendela waktu: mulai kapan saja ${teks(s['jam'])}–${_jamDari(_menit(teks(s['tutup'])) - angka(s['durasi']).toInt())}, selesai paling lambat ${teks(s['tutup'])}'}'
                      '${daftar(s['rombel']).isEmpty ? '' : '\n${_namaRombelSlot(s)}'}'),
                  onTap: draft ? () => _ubahSlot(s) : null,
                  trailing: draft
                      ? IconButton(
                          tooltip: 'Hapus slot',
                          icon: const Icon(Icons.delete_outline_rounded),
                          onPressed: () => setState(() { _slot.remove(s); _berubah = true; }),
                        )
                      : _HitungMundurSlot(tanggal: teks(s['tanggal']), jam: teks(s['jam']), tutup: teks(s['tutup']), durasi: angka(s['durasi']).toInt()),
                ),
              ),
          ],
          if (draft && belum.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Text('Mapel peserta yang belum dijadwalkan (${belum.length}): ${belum.map((x) => teks(x['nama'])).join(', ')}', style: const TextStyle(fontSize: 12.5)),
            ),
          const SizedBox(height: 16),
          if (draft && _berubah) FilledButton.tonalIcon(onPressed: _simpanSlot, icon: const Icon(Icons.save_rounded), label: const Text('Simpan slot')),
          if (draft) ...[
            const SizedBox(height: 8),
            FilledButton.icon(onPressed: _tetapkan, icon: const Icon(Icons.verified_rounded), label: const Text('Tetapkan masa ujian')),
          ],
          if (!draft && kertas.isNotEmpty) ...[
            JudulBagian('Ujian tulis (offline) · ${kertas.length} jadwal kelas', sub: 'Cetak naskah untuk peserta dan kunci jawaban untuk tutor. Nilai diinput di menu Nilai.'),
            // v1.101.0: paket kelengkapan ujian tulis (ZIP)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: FilledButton.icon(
                onPressed: _kelengkapan,
                icon: const Icon(Icons.folder_zip_rounded),
                label: const Text('Unduh kelengkapan ujian (ZIP)'),
              ),
            ),
            const Text('Berisi daftar hadir peserta, daftar hadir pengawas, berita acara pelaksanaan, berita acara serah terima soal, naskah soal, dan kunci jawaban.',
                style: TextStyle(fontSize: 12)),
            const SizedBox(height: 6),
            for (final x in kertas)
              Card(
                margin: const EdgeInsets.symmetric(vertical: 3),
                child: ListTile(
                  dense: true,
                  leading: const Icon(Icons.description_outlined),
                  title: Text('${teks(x['namaMapel'])} · ${teks(x['namaRombel'])}'),
                  subtitle: Text('${_hari(teks(x['tanggal']))}, ${teks(x['tanggal'])} · ${teks(x['jam'])}'),
                  trailing: PopupMenuButton<String>(
                    onSelected: (v) => _naskah(teks(x['idUjian']), v == 'kunci'),
                    itemBuilder: (_) => const [
                      PopupMenuItem(value: 'naskah', child: Text('Cetak naskah soal (PDF)')),
                      PopupMenuItem(value: 'kunci', child: Text('Cetak kunci jawaban (PDF)')),
                    ],
                  ),
                ),
              ),
            const SizedBox(height: 12),
          ],
          if (!draft) OutlinedButton.icon(onPressed: _batal, icon: const Icon(Icons.undo_rounded), label: const Text('Batalkan penetapan')),
        ]),
      ),
    );
  }
}

/// v1.83.2: daftar slot berurutan yang terlalu rapat untuk rombel yang sama (hanya peringatan).
class _PeringatanRapat extends StatelessWidget {
  const _PeringatanRapat(this.l);
  final List<Map<String, dynamic>> l;

  @override
  Widget build(BuildContext context) {
    return Card(
      color: Colors.orange.withValues(alpha: 0.12),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Icon(Icons.schedule_rounded, color: Colors.orange.shade800, size: 20),
            const SizedBox(width: 6),
            Expanded(child: Text('Jeda antar-ujian terlalu rapat (${l.length})', style: TextStyle(fontWeight: FontWeight.w800, color: Colors.orange.shade900))),
          ]),
          const SizedBox(height: 4),
          const Text('Siswa yang mulai di akhir batas masuk (15 menit) atau mendapat tambahan waktu bisa terlewat ujian berikutnya. Slot tetap bisa dipakai.',
              style: TextStyle(fontSize: 12)),
          for (final x in l.take(12)) Padding(padding: const EdgeInsets.only(top: 4), child: Text('• ${teks(x['pesan'])}', style: const TextStyle(fontSize: 12.5))),
          if (l.length > 12) Text('… dan ${l.length - 12} lainnya.', style: const TextStyle(fontSize: 12)),
        ]),
      ),
    );
  }
}

class _DialogSlot extends StatefulWidget {
  const _DialogSlot({this.slot, required this.mapel, required this.masa});
  final Map<String, dynamic>? slot;
  final List<Map<String, dynamic>> mapel;
  final Map<String, dynamic> masa;

  @override
  State<_DialogSlot> createState() => _DialogSlotState();
}

class _DialogSlotState extends State<_DialogSlot> {
  late String _kode = teks(widget.slot?['kode']);
  late String _tgl = teks(widget.slot?['tanggal'], teks(widget.masa['dari']));
  late String _jam = teks(widget.slot?['jam'], '07:30');
  late final _durasi = TextEditingController(text: teks(widget.slot?['durasi'], '90'));
  late final _jumlah = TextEditingController(text: teks(widget.slot?['jumlah'], '40'));
  // v1.63.0: rombel slot (kosong = semua rombel peserta yang punya mapel) & mode ('' = ikut masa)
  late final Set<String> _rombelSlot = {for (final r in daftar(widget.slot?['rombel'])) '$r'};
  late String _modeSlot = teks(widget.slot?['mode']);
  late String _tutup = teks(widget.slot?['tutup']);   // v1.118.0: '' = tanpa jendela waktu

  @override
  void dispose() {
    _durasi.dispose();
    _jumlah.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final mapel = [...widget.mapel];
    if (_kode.isNotEmpty && !mapel.any((m) => teks(m['kode']) == _kode)) mapel.insert(0, {'kode': _kode, 'nama': teks(widget.slot?['namaMapel'], _kode)});
    return AlertDialog(
      title: Text(widget.slot == null ? 'Tambah slot' : 'Ubah slot'),
      content: SizedBox(
        width: 440,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          DropdownButtonFormField<String>(
            initialValue: _kode.isEmpty ? null : _kode,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Mapel'),
            items: [for (final m in mapel) DropdownMenuItem(value: teks(m['kode']), child: Text(teks(m['nama']), overflow: TextOverflow.ellipsis))],
            onChanged: (v) => setState(() => _kode = v ?? ''),
          ),
          if (_kode.isNotEmpty)
            Builder(builder: (_) {
              final m = mapel.firstWhere((x) => teks(x['kode']) == _kode, orElse: () => {});
              final rb = daftar(m['rombelId']).map(peta).toList();
              if (rb.isEmpty) return const SizedBox.shrink();
              return Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(_rombelSlot.isEmpty ? 'Rombel: semua (${rb.length}). Pilih bila hanya sebagian rombel.' : 'Rombel terpilih: ${_rombelSlot.length}',
                      style: const TextStyle(fontSize: 12)),
                  const SizedBox(height: 4),
                  Wrap(spacing: 4, runSpacing: 4, children: [
                    for (final r in rb)
                      FilterChip(
                        visualDensity: VisualDensity.compact,
                        label: Text(teks(r['nama']), style: const TextStyle(fontSize: 12)),
                        selected: _rombelSlot.contains(teks(r['id'])),
                        onSelected: (v) => setState(() => v ? _rombelSlot.add(teks(r['id'])) : _rombelSlot.remove(teks(r['id']))),
                      ),
                  ]),
                ]),
              );
            }),
          const SizedBox(height: 8),
          SegmentedButton<String>(
            segments: [
              ButtonSegment(value: '', label: Text('Ikut masa (${teks(widget.masa['mode'], 'Online')})')),
              const ButtonSegment(value: 'Online', label: Text('Online')),
              const ButtonSegment(value: 'Offline', label: Text('Offline')),
            ],
            selected: {_modeSlot},
            onSelectionChanged: (v) => setState(() => _modeSlot = v.first),
          ),
          const SizedBox(height: 10),
          Row(children: [
            Expanded(
              child: OutlinedButton(
                onPressed: () async {
                  final t = await _pilihTgl(context, _tgl, dari: teks(widget.masa['dari']), sampai: teks(widget.masa['sampai']));
                  if (t != null) setState(() => _tgl = t);
                },
                child: Text('${_hari(_tgl)}, $_tgl'),
              ),
            ),
            const SizedBox(width: 8),
            OutlinedButton(
              onPressed: () async {
                final j = await _pilihJam(context, _jam);
                if (j != null) setState(() => _jam = j);
              },
              child: Text(_jam),
            ),
          ]),
          const SizedBox(height: 10),
          Row(children: [
            Expanded(child: TextField(controller: _durasi, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Durasi (menit)'))),
            const SizedBox(width: 8),
            Expanded(child: TextField(controller: _jumlah, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Jumlah soal'))),
          ]),
          const SizedBox(height: 6),
          const Text('Komposisi mudah/sedang/sulit memakai aturan bawaan.', style: TextStyle(fontSize: 12)),
          const SizedBox(height: 10),
          Row(children: [
            Expanded(
              child: Text(_tutup.isEmpty ? 'Jendela waktu: tidak (siswa masuk $_masukMenit menit pertama)' : 'Jendela waktu: $_jam – $_tutup',
                  style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
            ),
            OutlinedButton(
              onPressed: () async {
                final dur = int.tryParse(_durasi.text.trim()) ?? 90;
                final j = await _pilihJam(context, _tutup.isEmpty ? _jamDari((_menit(_jam) + dur + 60).clamp(0, 1439).toInt()) : _tutup);
                if (j != null) setState(() => _tutup = j);
              },
              child: Text(_tutup.isEmpty ? 'Atur jam tutup' : _tutup),
            ),
            if (_tutup.isNotEmpty) IconButton(tooltip: 'Tanpa jendela waktu', icon: const Icon(Icons.close_rounded), onPressed: () => setState(() => _tutup = '')),
          ]),
          const Text('Opsional. Dengan jam tutup, siswa boleh mulai kapan saja dari jam mulai sampai (jam tutup − durasi) dan semua selesai paling lambat jam tutup. '
              'Slot berjendela boleh tumpang tindih jamnya; siswa mengerjakan bergantian.', style: TextStyle(fontSize: 11.5)),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Batal')),
        FilledButton(
          onPressed: () {
            if (_kode.isEmpty) return kabar(context, 'Pilih mapel.', galat: true);
            final m = mapel.firstWhere((x) => teks(x['kode']) == _kode, orElse: () => {});
            final jml = int.tryParse(_jumlah.text.trim()) ?? 40;
            final sama = widget.slot != null && angka(widget.slot!['jumlah']) == jml;
            final gT = _cekTutup(_jam, int.tryParse(_durasi.text.trim()) ?? 90, _tutup);
            if (gT != null) return kabar(context, gT, galat: true);
            Navigator.pop(context, {
              'tanggal': _tgl,
              'jam': _jam,
              'durasi': int.tryParse(_durasi.text.trim()) ?? 90,
              'jumlah': jml,
              'kode': _kode,
              'namaMapel': teks(m['nama'], _kode),
              'rombel': _rombelSlot.toList(),
              'mode': _modeSlot,
              'tutup': _tutup,
              // komposisi lama hanya dipakai bila jumlah soal tidak berubah
              if (sama) ...{'mudah': widget.slot!['mudah'], 'sedang': widget.slot!['sedang'], 'sulit': widget.slot!['sulit']},
            });
          },
          child: const Text('Pakai'),
        ),
      ],
    );
  }
}

class _DialogJendela extends StatefulWidget {
  const _DialogJendela({required this.tanggal});
  final List<String> tanggal;

  @override
  State<_DialogJendela> createState() => _DialogJendelaState();
}

class _DialogJendelaState extends State<_DialogJendela> {
  String _tgl = '';
  String _jam = '10:00';
  String _tutup = '22:00';

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Atur jendela waktu'),
      content: SizedBox(
        width: 420,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Semua mapel dibuka serentak dalam satu rentang. Siswa boleh mulai tiap mapel kapan saja selama sisa waktunya cukup untuk durasi mapel itu, '
              'dan semua selesai paling lambat jam tutup. Aturan biasa tetap berlaku untuk slot tanpa jendela waktu.', style: TextStyle(fontSize: 12.5)),
          const SizedBox(height: 10),
          DropdownButtonFormField<String>(
            initialValue: _tgl,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Berlaku untuk'),
            items: [
              const DropdownMenuItem(value: '', child: Text('Semua slot')),
              for (final t in widget.tanggal) DropdownMenuItem(value: t, child: Text('Slot tanggal ${_hari(t)}, $t')),
            ],
            onChanged: (v) => setState(() => _tgl = v ?? ''),
          ),
          const SizedBox(height: 10),
          Row(children: [
            const Text('Buka '),
            OutlinedButton(onPressed: () async { final j = await _pilihJam(context, _jam); if (j != null) setState(() => _jam = j); }, child: Text(_jam)),
            const Text('  tutup '),
            OutlinedButton(onPressed: () async { final j = await _pilihJam(context, _tutup); if (j != null) setState(() => _tutup = j); }, child: Text(_tutup)),
          ]),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, {'tanggal': _tgl, 'jam': '', 'tutup': ''}), child: const Text('Hapus jendela')),
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Batal')),
        FilledButton(
          onPressed: () {
            if (_menit(_tutup) <= _menit(_jam)) return kabar(context, 'Jam tutup harus setelah jam buka.', galat: true);
            Navigator.pop(context, {'tanggal': _tgl, 'jam': _jam, 'tutup': _tutup});
          },
          child: const Text('Terapkan'),
        ),
      ],
    );
  }
}

class _DialogUsulan extends StatefulWidget {
  const _DialogUsulan();

  @override
  State<_DialogUsulan> createState() => _DialogUsulanState();
}

class _DialogUsulanState extends State<_DialogUsulan> {
  final List<String> _jam = ['07:30', '09:30'];
  final _durasi = TextEditingController(text: '90');
  final _jumlah = TextEditingController(text: '40');

  @override
  void dispose() {
    _durasi.dispose();
    _jumlah.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Usulkan jadwal otomatis'),
      content: SizedBox(
        width: 420,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Mapel peserta dibagi ke hari-hari dalam masa ujian (Minggu dilewati), sesuai jam mulai di bawah. Hasilnya bisa diubah sebelum disimpan.',
              style: TextStyle(fontSize: 12.5)),
          const SizedBox(height: 10),
          const Text('Jam mulai per hari', style: TextStyle(fontWeight: FontWeight.w700)),
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (final j in [..._jam])
              InputChip(label: Text(j), onDeleted: _jam.length > 1 ? () => setState(() => _jam.remove(j)) : null),
            ActionChip(
              avatar: const Icon(Icons.add_rounded, size: 18),
              label: const Text('Jam'),
              onPressed: () async {
                final j = await _pilihJam(context, '13:00');
                if (j != null && !_jam.contains(j)) setState(() => _jam..add(j)..sort());
              },
            ),
          ]),
          const SizedBox(height: 10),
          Row(children: [
            Expanded(child: TextField(controller: _durasi, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Durasi (menit)'))),
            const SizedBox(width: 8),
            Expanded(child: TextField(controller: _jumlah, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Jumlah soal'))),
          ]),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Batal')),
        FilledButton(
          onPressed: () => Navigator.pop(context, {'jam': _jam, 'durasi': int.tryParse(_durasi.text.trim()) ?? 90, 'jumlah': int.tryParse(_jumlah.text.trim()) ?? 40}),
          child: const Text('Usulkan'),
        ),
      ],
    );
  }
}

/// Periksa kesiapan lewat Apps Script lalu buka layarnya (ganti layar lama bila [ganti]).
Future<void> _kesiapanBaru(BuildContext context, String idMasa, {bool ganti = false}) async {
  final r = await jalankan(context, () async => peta(await Api.instance('waStafMasaKesiapan', [_t, idMasa], const Duration(minutes: 3))), teksProses: 'Memeriksa kesiapan ujian...');
  if (!r.ok || !context.mounted) return;
  final rute = MaterialPageRoute<void>(builder: (_) => _KesiapanScreen(data: r.data!, idMasa: idMasa));
  if (ganti) {
    await Navigator.of(context).pushReplacement(rute);
  } else {
    await Navigator.of(context).push(rute);
  }
}

class _KesiapanScreen extends StatelessWidget {
  const _KesiapanScreen({required this.data, required this.idMasa, this.umurMs});
  final Map<String, dynamic> data;
  final String idMasa;
  final int? umurMs;   // v1.113.0: diisi bila dari simpanan Supabase

  Color _warna(String s) => switch (s) {
        'Siap' => Colors.green.shade700,
        'Sebagian' => Colors.blue.shade700,
        'Kurang' => Colors.orange.shade800,
        _ => Colors.red.shade700,
      };

  // v1.131.0: kunci jawaban semua siswa (soal unik per siswa) untuk satu slot x mapel rombel
  Future<void> _unduhKunciSiswa(BuildContext context, Map<String, dynamic> x) async {
    final r = await jalankan(context,
        () async => peta(await Api.instance('waStafMasaKunciSiswa', [_t, idMasa, teks(x['slot']), teks(x['idMapel'])], const Duration(minutes: 4))),
        teksProses: 'Menyusun kunci per siswa...');
    if (!r.ok || !context.mounted) return;
    await bukaPdfB64(context, teks(r.data!['b64']), teks(r.data!['nama'], 'kunci.pdf'));
  }

  Future<void> _unduhNaskah(BuildContext context, Map<String, dynamic> x, bool kunci) async {
    final r = await jalankan(context,
        () async => peta(await Api.instance('waStafMasaNaskah', [_t, idMasa, teks(x['slot']), teks(x['idMapel']), kunci], const Duration(minutes: 2))),
        teksProses: kunci ? 'Menyusun kunci jawaban...' : 'Menyusun naskah soal...');
    if (!r.ok || !context.mounted) return;
    await bukaPdfB64(context, teks(r.data!['b64']), teks(r.data!['nama'], 'naskah.pdf'));
  }

  @override
  Widget build(BuildContext context) {
    final isi = daftar(data['kesiapan']).map(peta).toList();
    final rk = peta(data['ringkas']);
    return Scaffold(
      appBar: AppBar(title: const Text('Kesiapan ujian'), actions: [
        // v1.83.5: cetak hasil pengecekan bank soal
        IconButton(tooltip: 'Cetak PDF', onPressed: isi.isEmpty && data['cek'] is! Map ? null : () => cetakKesiapanBank(context, idMasa, data), icon: const Icon(Icons.print_rounded)),
      ]),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        if (umurMs != null)
          Card(
            child: ListTile(
              leading: const Icon(Icons.history_rounded),
              title: Text('Hasil pemeriksaan ${umurSimpanTeks(umurMs!)}'),
              subtitle: const Text('Belum ada perubahan data ujian sejak itu.'),
              trailing: TextButton(onPressed: () => _kesiapanBaru(context, idMasa, ganti: true), child: const Text('Periksa ulang')),
            ),
          ),
        // v1.97.1: daftar periksa pelaksanaan (jadwal, token, pengawas, kode akses, login, PIN, kelayakan)
        if (data['cek'] is Map) ...[
          const JudulBagian('Daftar periksa pelaksanaan'),
          DaftarPeriksaKesiapan(cek: peta(data['cek'])),
          const SizedBox(height: 8),
        ],
        const JudulBagian('Bank soal per jadwal'),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final s in ['Siap', 'Sebagian', 'Kurang', 'Kosong']) Lencana('$s: ${rk[s] ?? 0}', warna: _warna(s)),
        ]),
        const SizedBox(height: 8),
        const Text(
            'Siap = bank soal cukup. Sebagian = ada sesi tanpa bank soal (soal diambil dari sesi lain). Kurang = soal di bank lebih sedikit dari jumlah soal ujian. '
            'Kosong = belum ada soal; siswa tidak bisa mulai. Minta tutor melengkapi bank soal di tab Kurikulum.',
            style: TextStyle(fontSize: 12.5)),
        const SizedBox(height: 10),
        if (isi.isEmpty) const Kosong(pesan: 'Belum ada slot yang cocok dengan rombel peserta.'),
        for (final x in isi)
          Card(
            margin: const EdgeInsets.symmetric(vertical: 3),
            child: ListTile(
              dense: true,
              title: Text('${teks(x['mapel'])} · ${teks(x['rombel'])}'),
              subtitle: Text('${_hari(teks(x['tanggal']))}, ${teks(x['tanggal'])} ${teks(x['jam'])} · ${x['peserta']} peserta · bank ${x['bank']} soal / perlu ${x['perlu']}'
                  '${daftar(x['tanpaBank']).isEmpty ? '' : '\nSesi tanpa bank soal: ${daftar(x['tanpaBank']).join(', ')}'}'),
              trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                Lencana(teks(x['status']), warna: _warna(teks(x['status']))),
                // v1.100.2: ujian tulis + bank soal siap -> unduh naskah / kunci langsung di samping mapel
                if (teks(x['mode']) == 'Offline' && (teks(x['status']) == 'Siap' || teks(x['status']) == 'Sebagian'))
                  PopupMenuButton<String>(
                    tooltip: 'Unduh soal',
                    icon: const Icon(Icons.download_rounded),
                    onSelected: (v) => v == 'kunciSiswa' ? _unduhKunciSiswa(context, x) : _unduhNaskah(context, x, v == 'kunci'),
                    itemBuilder: (_) => const [
                      PopupMenuItem(value: 'naskah', child: Text('Unduh naskah soal (PDF)')),
                      PopupMenuItem(value: 'kunci', child: Text('Unduh kunci jawaban (PDF)')),
                      PopupMenuItem(value: 'kunciSiswa', child: Text('Kunci per siswa (naskah unik, PDF)')),
                    ],
                  ),
              ]),
            ),
          ),
      ]),
    );
  }
}

// ---------------------------------------------------------------- syarat ujian (v1.56.0 kehadiran, v1.57.0 pembayaran)
/// Syarat ikut ujian: kehadiran (>= syarat, bawaan 80%) dan, bila dicentang Admin, pembayaran biaya ujian (tagihan di Keuangan).
/// Yang belum memenuhi perlu persetujuan (dispensasi) Kepala Sekolah.
class KehadiranPesertaScreen extends StatefulWidget {
  const KehadiranPesertaScreen({super.key, required this.idMasa});
  final String idMasa;

  @override
  State<KehadiranPesertaScreen> createState() => _KehadiranPesertaScreenState();
}

class _KehadiranPesertaScreenState extends State<KehadiranPesertaScreen> {
  int _v = 0;
  final Set<String> _pilih = {};
  final Set<String> _pilihBayar = {};
  final _nominal = TextEditingController();
  bool? _bayarAktif;
  String? _kategori;

  @override
  void dispose() {
    _nominal.dispose();
    super.dispose();
  }

  String _kunci(Map<String, dynamic> x) => '${teks(x['idRombelSim'])}|${teks(x['idWb'])}|${teks(x['kode'])}';

  Future<String?> _alasan(String judul) async {
    final c = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (dl) => AlertDialog(
        title: Text(judul),
        content: TextField(controller: c, maxLines: 3, decoration: const InputDecoration(labelText: 'Alasan (wajib, dicatat)', border: OutlineInputBorder())),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dl, false), child: const Text('Batal')),
          FilledButton(onPressed: () => Navigator.pop(dl, true), child: const Text('Kirim')),
        ],
      ),
    );
    final a = c.text.trim();
    c.dispose();
    if (ok != true || !mounted) return null;
    if (a.length < 5) {
      kabar(context, 'Tulis alasan minimal 5 huruf.', galat: true);
      return null;
    }
    return a;
  }

  Future<void> _aksi(Map<String, dynamic> d, bool setuju) async {
    final item = daftar(d['daftar']).map(peta).where((x) => _pilih.contains(_kunci(x))).map((x) => {'idRombelSim': x['idRombelSim'], 'idWb': x['idWb'], 'kode': x['kode']}).toList();
    if (item.isEmpty) return kabar(context, 'Centang siswa dulu.', galat: true);
    final a = await _alasan(setuju ? 'Setujui ${item.length} siswa ikut ujian (kehadiran kurang)?' : 'Ajukan ${item.length} siswa ke Kepala Sekolah?');
    if (a == null || !mounted) return;
    final r = await jalankan(context, () => Api.instance(setuju ? 'waStafMasaHadirSetujui' : 'waStafMasaHadirAjukan', [_t, widget.idMasa, item, a]),
        teksProses: setuju ? 'Menyimpan persetujuan...' : 'Mengirim pengajuan...');
    if (!r.ok || !mounted) return;
    kabar(context, setuju ? '${peta(r.data)['jumlah']} siswa disetujui ikut ujian.' : 'Pengajuan terkirim ke Kepala Sekolah.');
    setState(() { _pilih.clear(); _v++; });
  }

  // v1.131.0: Admin / KS membuka akses semua siswa satu mapel sekaligus.
  Future<void> _bukaMapel(String kode, String mapel, int n) async {
    final a = await _alasan('Buka akses ujian $n siswa $mapel?');
    if (a == null || !mounted) return;
    final r = await jalankan(context, () => Api.instance('waStafMasaHadirBukaMapel', [_t, widget.idMasa, kode, a]), teksProses: 'Membuka akses...');
    if (!r.ok || !mounted) return;
    kabar(context, teks(peta(r.data)['pesan'], '${peta(r.data)['jumlah']} siswa dibuka aksesnya.'));
    setState(() { _pilih.clear(); _v++; });
  }

  Future<void> _aksiBayar(bool setuju) async {
    final ids = _pilihBayar.toList();
    if (ids.isEmpty) return kabar(context, 'Centang siswa dulu.', galat: true);
    final a = await _alasan(setuju ? 'Beri dispensasi pembayaran untuk ${ids.length} siswa?' : 'Ajukan dispensasi pembayaran ${ids.length} siswa ke Kepala Sekolah?');
    if (a == null || !mounted) return;
    final r = await jalankan(context, () => Api.instance(setuju ? 'waStafMasaBayarSetujui' : 'waStafMasaBayarAjukan', [_t, widget.idMasa, ids, a]),
        teksProses: setuju ? 'Menyimpan dispensasi...' : 'Mengirim pengajuan...');
    if (!r.ok || !mounted) return;
    kabar(context, setuju ? 'Dispensasi pembayaran diberikan. Nilai siswa tetap ** sampai biaya dilunasi.' : 'Pengajuan terkirim ke Kepala Sekolah.');
    setState(() { _pilihBayar.clear(); _v++; });
  }

  Future<void> _simpanBayar() async {
    final aktif = _bayarAktif == true;
    final n = int.tryParse(_nominal.text.replaceAll(RegExp(r'[^0-9]'), '')) ?? 0;
    if (aktif && n <= 0) return kabar(context, 'Isi nominal biaya ujian.', galat: true);
    if (!await konfirmasi(
        context,
        aktif ? 'Simpan syarat pembayaran?' : 'Matikan syarat pembayaran?',
        aktif
            ? 'Tagihan "Biaya Ujian" Rp$n dibuat / diperbarui di Keuangan untuk semua peserta masa ini dan muncul di menu Tagihan siswa. '
                'Pembayaran lewat payment gateway, transfer, atau dicatat Bendahara sama-sama dihitung.'
            : 'Tagihan biaya ujian dinonaktifkan (pembayaran yang sudah masuk tetap tercatat). Pembayaran tidak lagi menjadi syarat ujian.',
        ya: 'Simpan')) {
      return;
    }
    if (!mounted) return;
    final r = await jalankan(context, () => Api.instance('waStafMasaBayarSimpan', [_t, widget.idMasa, {'aktif': aktif, 'nominal': n, 'kategori': _kategori}]),
        teksProses: 'Menyimpan...');
    if (r.ok && mounted) {
      kabar(context, aktif ? 'Syarat pembayaran disimpan dan tagihan dibuat.' : 'Syarat pembayaran dimatikan.');
      setState(() { _bayarAktif = null; _v++; });
    }
  }

  // v1.139.0: saklar buka / tutup nilai semua siswa (Admin, Superadmin, Kepala Sekolah)
  Future<void> _aturNilaiTerbuka(bool buka) async {
    if (!await konfirmasi(
        context,
        buka ? 'Buka nilai semua siswa?' : 'Tutup kembali nilai?',
        buka
            ? 'Semua siswa pada masa ujian ini dapat melihat nilainya, termasuk yang ikut ujian dengan dispensasi (akademik/keuangan) '
                'atau biaya ujiannya belum lunas. Tagihan, syarat bayar, dan dispensasi tidak berubah.'
            : 'Nilai kembali mengikuti syarat: siswa yang ikut dengan dispensasi atau belum melunasi biaya ujian tidak melihat nilainya.',
        ya: buka ? 'Buka nilai' : 'Tutup nilai')) {
      return;
    }
    if (!mounted) return;
    final r = await jalankan(context, () => Api.instance('waStafMasaNilaiTerbuka', [_t, widget.idMasa, buka]), teksProses: 'Menyimpan...');
    if (r.ok && mounted) {
      kabar(context, teks(peta(r.data)['pesan'], buka ? 'Nilai dibuka.' : 'Nilai ditutup.'));
      setState(() => _v++);
    }
  }

  Widget _kartuNilaiTerbuka(Map<String, dynamic> d) {
    final terbuka = teks(d['nilaiTerbuka']).isNotEmpty;
    final bisa = d['bisaBukaNilai'] == true;
    return Card(
      color: terbuka ? Colors.green.shade50 : null,
      child: SwitchListTile(
        value: terbuka,
        onChanged: bisa ? _aturNilaiTerbuka : null,
        secondary: Icon(terbuka ? Icons.lock_open_rounded : Icons.lock_outline_rounded, color: terbuka ? Colors.green.shade700 : null),
        title: const Text('Buka nilai semua siswa', style: TextStyle(fontWeight: FontWeight.w700)),
        subtitle: Text(terbuka
            ? 'Terbuka sejak ${teks(d['nilaiTerbuka'])}. Semua siswa melihat nilainya, termasuk yang dispensasi / belum lunas.'
            : 'Tertutup: siswa dispensasi / belum lunas tidak melihat nilainya.${bisa ? '' : ' Diatur Admin atau Kepala Sekolah.'}'),
      ),
    );
  }

  void _awalBayar(Map<String, dynamic> d) {
    if (_bayarAktif != null) return;
    final b = peta(d['bayar']);
    final kat = daftar(d['kategori']).map(peta).toList();
    _bayarAktif = b['aktif'] == true;
    _nominal.text = angka(b['nominal']) > 0 ? '${angka(b['nominal'])}' : '';
    final k = teks(b['kategori'], teks(d['kategoriBawaan']));
    _kategori = kat.any((x) => teks(x['kode']) == k) ? k : (kat.isEmpty ? null : teks(kat.first['kode']));
  }

  Widget _kartuBayar(Map<String, dynamic> d) {
    final b = peta(d['bayar']);
    final bisa = d['bisaAturBayar'] == true;
    final kat = daftar(d['kategori']).map(peta).toList();
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            value: _bayarAktif == true,
            onChanged: bisa ? (v) => setState(() => _bayarAktif = v == true) : null,
            title: const Text('Tambahkan syarat pembayaran biaya ujian', style: TextStyle(fontWeight: FontWeight.w700)),
            subtitle: Text(bisa ? 'Tagihan otomatis di Keuangan; lunas = boleh ujian.' : 'Diatur Admin atau Superadmin.'),
          ),
          if (_bayarAktif == true) ...[
            TextField(
              controller: _nominal,
              enabled: bisa,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'Nominal biaya ujian (Rp)', prefixText: 'Rp '),
            ),
            const SizedBox(height: 8),
            if (kat.isNotEmpty)
              DropdownButtonFormField<String>(
                initialValue: _kategori,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Kategori pemasukan'),
                items: [for (final k in kat) DropdownMenuItem(value: teks(k['kode']), child: Text(teks(k['nama'])))],
                onChanged: bisa ? (v) => setState(() => _kategori = v) : null,
              ),
          ],
          if (teks(b['idTagihan']).isNotEmpty && b['aktif'] == true)
            Padding(padding: const EdgeInsets.only(top: 6), child: Text('Tagihan aktif: ${teks(b['idTagihan'])}', style: const TextStyle(fontSize: 12))),
          if (bisa) ...[
            const SizedBox(height: 8),
            Align(alignment: Alignment.centerRight, child: FilledButton.icon(onPressed: _simpanBayar, icon: const Icon(Icons.save_rounded), label: const Text('Simpan syarat'))),
          ],
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Syarat ujian')),
      body: Muatan<Map<String, dynamic>>(
        key: ValueKey('kh$_v'),
        muat: () async {
          final d = peta(await Api.instance('waStafMasaHadir', [_t, widget.idMasa], const Duration(minutes: 3)));
          _awalBayar(d);
          return d;
        },
        bangun: (c, d, segar) {
          final isi = daftar(d['daftar']).map(peta).toList();
          final bisa = d['bisaSetuju'] == true;
          final terbuka = isi.where((x) => x['dispensasi'] == null).toList();
          final bayar = daftar(d['bayarDaftar']).map(peta).toList();
          final bayarTerbuka = bayar.where((x) => x['dispensasi'] == null).toList();
          return RefreshIndicator(
            onRefresh: segar,
            child: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 32), children: [
              const Text('Siswa yang memenuhi semua syarat otomatis boleh ujian. Yang belum memenuhi perlu persetujuan (dispensasi) Kepala Sekolah.',
                  style: TextStyle(fontSize: 12.5)),
              const SizedBox(height: 8),
              // ---------------- v1.139.0: buka nilai semua siswa
              const JudulBagian('Nilai siswa'),
              _kartuNilaiTerbuka(d),
              // ---------------- pembayaran
              const JudulBagian('Syarat pembayaran'),
              _kartuBayar(d),
              if (peta(d['bayar'])['aktif'] == true) ...[
                Text(
                    'Belum lunas: ${bayar.length} siswa.${teks(d['nilaiTerbuka']).isEmpty ? ' Siswa yang ikut ujian karena dispensasi pembayaran tetap melihat nilainya sebagai ** sampai biaya dilunasi.' : ''}',
                    style: const TextStyle(fontSize: 12.5)),
                for (final x in bayar)
                  Card(
                    margin: const EdgeInsets.symmetric(vertical: 3),
                    child: CheckboxListTile(
                      dense: true,
                      value: _pilihBayar.contains(teks(x['idWb'])),
                      onChanged: x['dispensasi'] != null ? null : (v) => setState(() => v == true ? _pilihBayar.add(teks(x['idWb'])) : _pilihBayar.remove(teks(x['idWb']))),
                      title: Text('${teks(x['nama'])} · ${teks(x['rombel'])}'),
                      subtitle: Text('Sisa Rp${angka(x['sisa'])}${angka(x['dibayar']) > 0 ? ' (sudah bayar Rp${angka(x['dibayar'])})' : ''}'
                          '${x['dispensasi'] != null ? '\nDispensasi ${teks(peta(x['dispensasi'])['oleh'])} ${teks(peta(x['dispensasi'])['pada'])}' : ''}'),
                      secondary: Lencana(x['dispensasi'] != null ? 'Dispensasi KS' : 'Belum lunas',
                          warna: x['dispensasi'] != null ? Colors.green.shade700 : Colors.red.shade700),
                    ),
                  ),
                if (bayarTerbuka.isNotEmpty)
                  Wrap(spacing: 8, children: [
                    TextButton(
                      onPressed: () => setState(() {
                        if (bayarTerbuka.every((x) => _pilihBayar.contains(teks(x['idWb'])))) {
                          _pilihBayar.clear();
                        } else {
                          _pilihBayar.addAll(bayarTerbuka.map((x) => teks(x['idWb'])));
                        }
                      }),
                      child: Text('Pilih semua (${bayarTerbuka.length})'),
                    ),
                    FilledButton.tonalIcon(
                      onPressed: () => _aksiBayar(bisa),
                      icon: Icon(bisa ? Icons.verified_rounded : Icons.send_rounded),
                      label: Text(bisa ? 'Beri dispensasi (${_pilihBayar.length})' : 'Ajukan ke KS (${_pilihBayar.length})'),
                    ),
                  ]),
              ],
              const SizedBox(height: 16),
              // ---------------- kehadiran
              const JudulBagian('Syarat kehadiran'),
              Text(
                  d['tryout'] == true
                      ? 'Tryout tidak memakai syarat kehadiran: semua peserta boleh ikut.'
                      : d['blokir'] != true
                          ? 'Pemblokiran karena kehadiran sedang dimatikan di Aturan Nilai.'
                          : 'Kehadiran gabungan (absensi TH.E-Course + tatap muka) per mapel semester ini. ${d['syarat']}% ke atas otomatis boleh ujian; '
                              'di bawah ${d['syarat']}% perlu persetujuan Kepala Sekolah.',
                  style: const TextStyle(fontSize: 12.5)),
              const SizedBox(height: 6),
              if (isi.isEmpty) const Kosong(pesan: 'Semua peserta memenuhi syarat kehadiran.', ikon: Icons.verified_rounded),
              if (d['bisaBukaMapel'] == true && terbuka.isNotEmpty) ...[
                const Text('Buka akses per mapel (mis. materi & bank soal mapel diunggah terlambat):', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
                Wrap(spacing: 8, runSpacing: 4, children: [
                  for (final g in () {
                    final m = <String, List<Map<String, dynamic>>>{};
                    for (final x in terbuka) {
                      (m[teks(x['kode'])] ??= []).add(x);
                    }
                    return m.entries.toList();
                  }())
                    OutlinedButton.icon(
                      onPressed: () => _bukaMapel(g.key, teks(g.value.first['mapel']), g.value.length),
                      icon: const Icon(Icons.lock_open_rounded, size: 18),
                      label: Text('${teks(g.value.first['mapel'])} (${g.value.length})'),
                    ),
                ]),
                const SizedBox(height: 6),
              ],
              for (final x in isi)
                Card(
                  margin: const EdgeInsets.symmetric(vertical: 3),
                  child: CheckboxListTile(
                    dense: true,
                    value: _pilih.contains(_kunci(x)),
                    onChanged: x['dispensasi'] != null ? null : (v) => setState(() => v == true ? _pilih.add(_kunci(x)) : _pilih.remove(_kunci(x))),
                    title: Text('${teks(x['nama'])} · ${teks(x['rombel'])}'),
                    subtitle: Text('${teks(x['mapel'])} · hadir ${x['hadir']}/${x['total']} = ${x['persen']}%'
                        '${x['dispensasi'] != null ? '\nDisetujui ${teks(peta(x['dispensasi'])['oleh'])} ${teks(peta(x['dispensasi'])['pada'])}' : (teks(x['diajukan']).isNotEmpty ? '\nDiajukan ${teks(x['diajukan'])}' : '')}'),
                    secondary: Lencana(
                      x['dispensasi'] != null ? 'Disetujui KS' : (teks(x['diajukan']).isNotEmpty ? 'Diajukan' : 'Perlu KS'),
                      warna: x['dispensasi'] != null ? Colors.green.shade700 : (teks(x['diajukan']).isNotEmpty ? Colors.orange.shade800 : Colors.red.shade700),
                    ),
                  ),
                ),
              if (terbuka.isNotEmpty)
                Wrap(spacing: 8, children: [
                  TextButton(
                    onPressed: () => setState(() {
                      if (terbuka.every((x) => _pilih.contains(_kunci(x)))) {
                        _pilih.clear();
                      } else {
                        _pilih.addAll(terbuka.map(_kunci));
                      }
                    }),
                    child: Text('Pilih semua (${terbuka.length})'),
                  ),
                  FilledButton.tonalIcon(
                    onPressed: () => _aksi(d, bisa),
                    icon: Icon(bisa ? Icons.verified_rounded : Icons.send_rounded),
                    label: Text(bisa ? 'Setujui terpilih (${_pilih.length})' : 'Ajukan ke KS (${_pilih.length})'),
                  ),
                ]),
            ]),
          );
        },
      ),
    );
  }
}


/// v1.114.0: pilihan perangkat ujian online (APK saja / APK + web) beserta penjelasan aturan pengamanannya.
class PilihPerangkatUjian extends StatelessWidget {
  const PilihPerangkatUjian({super.key, required this.nilai, required this.ubah});
  final String nilai;
  final ValueChanged<String> ubah;

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        SegmentedButton<String>(
          segments: const [
            ButtonSegment(value: 'APK', label: Text('APK saja'), icon: Icon(Icons.phone_android_rounded)),
            ButtonSegment(value: 'APK+Web', label: Text('APK + Web'), icon: Icon(Icons.devices_rounded)),
          ],
          selected: {nilai},
          onSelectionChanged: (v) => ubah(v.first),
        ),
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text(
              nilai == 'APK+Web'
                  ? 'Siswa boleh mengerjakan lewat aplikasi Android atau browser (laptop/HP). Di browser: wajib layar penuh; pindah tab, '
                      'jendela lain, keluar layar penuh, dan memperkecil jendela dicatat sebagai pelanggaran dengan sanksi yang sama. '
                      'Browser tidak bisa mencegah tangkapan layar, jadi pengawasan langsung tetap dianjurkan.'
                  : 'Paling aman: hanya aplikasi Android (layar ujian tidak bisa di-screenshot, keluar aplikasi membunyikan alarm).',
              style: const TextStyle(fontSize: 12)),
        ),
      ]);
}


/// v1.124.3: slot masa ujian yang sudah ditetapkan: hitung mundur pada hari pelaksanaan, lalu "Berlangsung" / "Selesai".
class _HitungMundurSlot extends StatefulWidget {
  const _HitungMundurSlot({required this.tanggal, required this.jam, required this.tutup, required this.durasi});
  final String tanggal, jam, tutup;
  final int durasi;

  @override
  State<_HitungMundurSlot> createState() => _HitungMundurSlotState();
}

class _HitungMundurSlotState extends State<_HitungMundurSlot> {
  Timer? _t;

  DateTime? _waktu(String jam) {
    final m = RegExp(r'^(\d{1,2})[:.](\d{2})').firstMatch(jam.trim());
    final d = DateTime.tryParse(widget.tanggal);
    if (m == null || d == null) return null;
    return DateTime(d.year, d.month, d.day, int.parse(m.group(1)!), int.parse(m.group(2)!));
  }

  @override
  void initState() {
    super.initState();
    _t = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _t?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final mulai = _waktu(widget.jam);
    if (mulai == null) return const SizedBox.shrink();
    final akhir = _waktu(widget.tutup) ?? mulai.add(Duration(minutes: widget.durasi > 0 ? widget.durasi : 90));
    final kini = DateTime.now();
    final hariIni = kini.year == mulai.year && kini.month == mulai.month && kini.day == mulai.day;
    String label;
    Color warna;
    if (kini.isAfter(akhir)) {
      label = 'Selesai';
      warna = Colors.blueGrey.shade600;
    } else if (!kini.isBefore(mulai)) {
      label = 'Berlangsung';
      warna = Colors.blue.shade700;
    } else if (hariIni) {
      final s = mulai.difference(kini).inSeconds;
      String d2(int v) => v.toString().padLeft(2, '0');
      label = 'Dibuka dalam\n${s ~/ 3600}j ${d2(s % 3600 ~/ 60)}m ${d2(s % 60)}d';
      warna = Colors.green.shade700;
    } else {
      _t?.cancel();
      return const SizedBox.shrink();
    }
    if (label == 'Selesai') _t?.cancel();
    return Text(label, textAlign: TextAlign.center, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: warna));
  }
}
