import 'package:flutter/material.dart';

import '../api.dart';
import '../screens/ujian.dart' show pilihWaktu;
import '../session.dart';
import '../theme.dart';
import '../widgets.dart';
import 'cetak_remedial.dart';

String? get _t => Sesi.instance.token;

const _bulan = ['Jan', 'Feb', 'Mar', 'Apr', 'Mei', 'Jun', 'Jul', 'Agu', 'Sep', 'Okt', 'Nov', 'Des'];
const _hari = ['Sen', 'Sel', 'Rab', 'Kam', 'Jum', 'Sab', 'Min'];

/// "2026-12-20" -> "Sab, 20 Des 2026"
String tglRemedial(String iso) {
  final m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})').firstMatch(iso);
  if (m == null) return iso;
  final d = DateTime(int.parse(m.group(1)!), int.parse(m.group(2)!), int.parse(m.group(3)!));
  return '${_hari[d.weekday - 1]}, ${d.day} ${_bulan[d.month - 1]} ${d.year}';
}

String _iso(DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

String _angka(dynamic v) {
  if (v == null || teks(v).isEmpty) return '-';
  final n = num.tryParse(teks(v));
  if (n == null) return teks(v);
  return n == n.roundToDouble() ? n.toInt().toString() : n.toStringAsFixed(1);
}

/// v1.141.0: Rencana Remedial. Tutor pengampu memilih masa ujian (UTS/UAS) dan kelasnya, mencentang siswa di bawah KKM,
/// lalu menentukan bentuk remedial: tugas non-tulis (judul, instruksi, cara & tanggal pengumpulan per unit dari jadwal
/// tatap muka) atau ujian tertulis di aplikasi. Siswa terpilih langsung melihat informasinya di beranda + notifikasi.
class RencanaRemedialScreen extends StatefulWidget {
  const RencanaRemedialScreen({super.key});

  @override
  State<RencanaRemedialScreen> createState() => _RencanaRemedialScreenState();
}

class _RencanaRemedialScreenState extends State<RencanaRemedialScreen> {
  int _v = 0;
  String _idMasa = '';
  final _cari = TextEditingController();

  @override
  void dispose() {
    _cari.dispose();
    super.dispose();
  }

  Future<void> _buka(Map<String, dynamic> masa, Map<String, dynamic> kelas, [Map<String, dynamic>? lama]) async {
    final ok = await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => FormRencanaRemedial(masa: masa, kelas: kelas, lama: lama)));
    if (ok == true && mounted) setState(() => _v++);
  }

  Future<void> _batal(Map<String, dynamic> r) async {
    final c = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => StatefulBuilder(
        builder: (d, setD) => AlertDialog(
          title: const Text('Batalkan rencana remedial?'),
          content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${teks(r['judul'])} · ${angka(r['aktif'])} siswa. Kartu remedial di beranda siswa hilang dan siswa diberi tahu.', style: const TextStyle(fontSize: 13)),
            const SizedBox(height: 10),
            TextField(controller: c, maxLines: 2, onChanged: (_) => setD(() {}), decoration: const InputDecoration(labelText: 'Alasan (wajib)', border: OutlineInputBorder())),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Tutup')),
            FilledButton(onPressed: c.text.trim().length < 5 ? null : () => Navigator.pop(d, true), child: const Text('Batalkan rencana')),
          ],
        ),
      ),
    );
    final alasan = c.text;
    c.dispose();
    if (ok != true || !mounted) return;
    final r2 = await jalankan(context, () async => peta(await Api.instance('waStafRemedialBatal', [_t, teks(r['id']), alasan], const Duration(minutes: 2))), teksProses: 'Membatalkan...');
    if (!r2.ok || !mounted) return;
    kabar(context, teks(r2.data?['pesan'], 'Rencana dibatalkan.'));
    setState(() => _v++);
  }

  Widget _rencana(Map<String, dynamic> masa, Map<String, dynamic> k, Map<String, dynamic> r) {
    final tugas = teks(r['bentuk']) == 'tugas';
    final jd = peta(r['jadwal']);
    final aktif = angka(r['aktif']);
    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(border: Border.all(color: Gaya.garis(context)), borderRadius: BorderRadius.circular(10)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Lencana(tugas ? 'Tugas' : 'Ujian tertulis', warna: tugas ? Colors.teal.shade700 : Colors.indigo.shade600),
          const SizedBox(width: 8),
          Expanded(child: Text(teks(r['judul']), style: const TextStyle(fontWeight: FontWeight.w700))),
        ]),
        const SizedBox(height: 4),
        if (tugas)
          for (final e in jd.entries)
            Text(
                '${teks(peta(e.value)['unit']).isEmpty ? '' : 'Unit ${teks(peta(e.value)['unit'])}: '}${tglRemedial(teks(peta(e.value)['tanggal']))}'
                '${teks(peta(e.value)['jam']).isEmpty ? '' : ' · ${teks(peta(e.value)['jam'])}'}',
                style: const TextStyle(fontSize: 12.5))
        else
          Text('Akses ${teks(r['aksesMulai'])} s/d ${teks(r['aksesSelesai'])}', style: const TextStyle(fontSize: 12.5)),
        Text('$aktif siswa menunggu nilai${angka(r['dinilai']) > 0 ? ' · ${angka(r['dinilai'])} sudah dinilai' : ''} · oleh ${teks(r['tutor'])} · ${teks(r['waktu'])}',
            style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.onSurfaceVariant)),
        if (aktif > 0)
          Wrap(spacing: 8, children: [
            TextButton.icon(onPressed: () => _buka(masa, k, r), icon: const Icon(Icons.edit_outlined, size: 18), label: const Text('Ubah')),
            TextButton.icon(onPressed: () => _batal(r), icon: const Icon(Icons.cancel_outlined, size: 18), label: const Text('Batalkan')),
          ]),
      ]),
    );
  }

  Widget _kelas(Map<String, dynamic> masa, Map<String, dynamic> k) {
    final siswa = daftar(k['siswa']).map(peta).toList();
    final punya = siswa.where((s) => s['rencana'] != null && teks(peta(s['rencana'])['status']) == 'Aktif').length;
    final rencana = daftar(k['rencana']).map(peta).toList();
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 4),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('${teks(k['mapel'])} · ${teks(k['rombel'])}', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
          const SizedBox(height: 2),
          Text(
              '${siswa.length} siswa di bawah KKM ${_angka(k['kkm'])}${punya > 0 ? ' · $punya sudah punya rencana' : ''}'
              '${siswa.any((s) => s['aju'] is Map) ? ' · ${siswa.where((s) => s['aju'] is Map).length} mengajukan remedial' : ''}',
              style: TextStyle(fontSize: 12.5, color: Theme.of(context).colorScheme.onSurfaceVariant)),
          for (final r in rencana) _rencana(masa, k, r),
          const SizedBox(height: 6),
          Align(
            alignment: Alignment.centerLeft,
            child: FilledButton.tonalIcon(
              onPressed: () => _buka(masa, k),
              icon: const Icon(Icons.add_task_rounded, size: 18),
              label: Text(punya >= siswa.length && siswa.isNotEmpty ? 'Buat rencana baru' : 'Tentukan remedial'),
            ),
          ),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Rencana Remedial')),
      body: Muatan<Map<String, dynamic>>(
        key: ValueKey('$_v|$_idMasa'),
        muat: () async => peta(await Api.instance(
            'waStafRemedialData',
            [
              _t,
              {'idMasa': _idMasa}
            ],
            const Duration(minutes: 3))),
        bangun: (c, d, segar) {
          final daftarMasa = daftar(d['daftarMasa']).map(peta).toList();
          final masa = d['masa'] == null ? null : peta(d['masa']);
          final q = _cari.text.trim().toLowerCase();
          final kelas = daftar(d['kelas']).map(peta).where((k) => q.isEmpty || '${teks(k['mapel'])} ${teks(k['rombel'])}'.toLowerCase().contains(q)).toList();
          return RefreshIndicator(
            onRefresh: segar,
            child: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 32), children: [
              const Text(
                  'Pilih masa ujian, lalu tentukan bentuk remedial tiap kelas: tugas (mis. makalah dicetak, dikumpulkan saat tatap muka) atau ujian '
                  'tertulis di aplikasi. Siswa yang dicentang langsung melihat informasinya di beranda masing-masing. Cukup umumkan di grup WhatsApp: '
                  '"Informasi remedial silakan cek di beranda masing-masing."',
                  style: TextStyle(fontSize: 12.5)),
              const SizedBox(height: 10),
              if (daftarMasa.isNotEmpty)
                DropdownButtonFormField<String>(
                  initialValue: masa == null ? null : teks(masa['id']),
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Masa ujian', border: OutlineInputBorder(), isDense: true),
                  items: [for (final m in daftarMasa) DropdownMenuItem(value: teks(m['id']), child: Text(teks(m['nama']), overflow: TextOverflow.ellipsis))],
                  onChanged: (v) => setState(() => _idMasa = v ?? ''),
                ),
              const SizedBox(height: 8),
              TextField(
                controller: _cari,
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(prefixIcon: Icon(Icons.search_rounded), hintText: 'Cari mapel / rombel', isDense: true, border: OutlineInputBorder()),
              ),
              if (masa != null && daftar(d['kelas']).isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: OutlinedButton.icon(
                    onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => CetakRemedialScreen(data: d))),
                    icon: const Icon(Icons.print_outlined, size: 18),
                    label: const Text('Cetak daftar remedial (per mapel / per rombel)'),
                  ),
                ),
              const JudulBagian('Kelas dengan siswa remedial'),
              if (masa == null)
                const Kosong(pesan: 'Belum ada masa ujian.')
              else if (kelas.isEmpty)
                const Kosong(pesan: 'Tidak ada siswa di bawah KKM pada kelas yang Anda ampu di masa ujian ini.')
              else
                for (final k in kelas) _kelas(masa, k),
            ]),
          );
        },
      ),
    );
  }
}

/// Formulir satu rencana remedial (baru atau mengubah [lama]).
class FormRencanaRemedial extends StatefulWidget {
  const FormRencanaRemedial({super.key, required this.masa, required this.kelas, this.lama});
  final Map<String, dynamic> masa;
  final Map<String, dynamic> kelas;
  final Map<String, dynamic>? lama;

  @override
  State<FormRencanaRemedial> createState() => _FormRencanaRemedialState();
}

class _FormRencanaRemedialState extends State<FormRencanaRemedial> {
  final _pilih = <String>{};
  String _bentuk = 'tugas';
  final _judul = TextEditingController();
  final _instruksi = TextEditingController();
  final _cara = TextEditingController(text: 'Dicetak, lalu dikumpulkan kepada tutor saat tatap muka.');

  /// unit ('-' = tanpa unit) -> {tanggal, jam, lokasi}
  final _jadwal = <String, Map<String, String>>{};
  (String, String)? _mulai, _selesai;

  List<Map<String, dynamic>> get _siswa => daftar(widget.kelas['siswa']).map(peta).toList();

  @override
  void initState() {
    super.initState();
    final l = widget.lama;
    if (l != null) {
      _bentuk = teks(l['bentuk']) == 'ujian' ? 'ujian' : 'tugas';
      _judul.text = teks(l['judul']);
      _instruksi.text = teks(l['instruksi']);
      if (teks(l['cara']).isNotEmpty) _cara.text = teks(l['cara']);
      peta(l['jadwal']).forEach((u, v) {
        final x = peta(v);
        _jadwal[u] = {'tanggal': teks(x['tanggal']), 'jam': teks(x['jam']), 'lokasi': teks(x['lokasi'])};
      });
      final ms = RegExp(r'^(\S+) (\S+)').firstMatch(teks(l['aksesMulai']));
      final ss = RegExp(r'^(\S+) (\S+)').firstMatch(teks(l['aksesSelesai']));
      if (ms != null) _mulai = (ms.group(1)!, ms.group(2)!);
      if (ss != null) _selesai = (ss.group(1)!, ss.group(2)!);
      for (final s in daftar(l['siswa']).map(peta)) {
        if (teks(s['status']) == 'Aktif') _pilih.add(teks(s['nama']));
      }
    } else {
      // dicentang otomatis: siswa di bawah KKM yang belum punya rencana aktif
      for (final s in _siswa) {
        final r = s['rencana'] == null ? null : peta(s['rencana']);
        if (r == null || teks(r['status']) != 'Aktif') _pilih.add(teks(s['nama']));
      }
    }
  }

  @override
  void dispose() {
    _judul.dispose();
    _instruksi.dispose();
    _cara.dispose();
    super.dispose();
  }

  /// Unit siswa yang dicentang: kunci -> nama
  Map<String, String> get _unitTerpilih {
    final o = <String, String>{};
    for (final s in _siswa) {
      if (!_pilih.contains(teks(s['nama']))) continue;
      final u = teks(s['unit']).isEmpty ? '-' : teks(s['unit']);
      o[u] = teks(s['namaUnit']).isEmpty ? 'Tanpa unit' : teks(s['namaUnit']);
    }
    return o;
  }

  Future<void> _tanggalLain(String unit) async {
    final n = DateTime.now();
    final t = await showDatePicker(context: context, firstDate: DateTime(n.year, n.month, n.day), lastDate: n.add(const Duration(days: 120)), helpText: 'Tanggal pengumpulan');
    if (t == null || !mounted) return;
    setState(() => _jadwal[unit] = {'tanggal': _iso(t), 'jam': '', 'lokasi': ''});
  }

  Widget _pilihTanggal(String unit, String namaUnit) {
    final opsi = daftar(peta(widget.kelas['tatapMuka'])[unit]).map(peta).toList();
    final kini = _jadwal[unit];
    String kunci(Map<String, dynamic> o) => '${teks(o['tanggal'])}|${teks(o['jam'])}';
    final nilai = kini == null ? null : '${kini['tanggal']}|${kini['jam']}';
    final ada = opsi.any((o) => kunci(o) == nilai);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        DropdownButtonFormField<String>(
          key: ValueKey('tgl|$unit|$nilai'),
          initialValue: ada ? nilai : (kini == null ? null : 'lain'),
          isExpanded: true,
          decoration: InputDecoration(labelText: 'Tanggal pengumpulan · unit $namaUnit', border: const OutlineInputBorder(), isDense: true),
          items: [
            for (final o in opsi)
              DropdownMenuItem(
                value: kunci(o),
                child: Text(
                    '${tglRemedial(teks(o['tanggal']))} · ${teks(o['jam'])}${teks(o['mapel']).isEmpty ? '' : ' (${teks(o['mapel'])})'}'
                    '${teks(o['lokasi']).isEmpty ? '' : ' · ${teks(o['lokasi'])}'}',
                    overflow: TextOverflow.ellipsis),
              ),
            DropdownMenuItem(value: 'lain', child: Text(!ada && kini != null ? 'Tanggal lain: ${tglRemedial(kini['tanggal']!)}' : 'Tanggal lain (pilih di kalender)...')),
          ],
          onChanged: (v) {
            if (v == null) return;
            if (v == 'lain') {
              _tanggalLain(unit);
              return;
            }
            final o = opsi.firstWhere((x) => kunci(x) == v);
            setState(() => _jadwal[unit] = {'tanggal': teks(o['tanggal']), 'jam': teks(o['jam']), 'lokasi': teks(o['lokasi'])});
          },
        ),
        if (opsi.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child:
                Text('Belum ada jadwal tatap muka unit ini dalam 45 hari ke depan: pilih tanggal di kalender.', style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.onSurfaceVariant)),
          ),
      ]),
    );
  }

  Future<void> _waktuUjian() async {
    final a = await pilihWaktu(context, judul: 'Akses ujian remedial dibuka');
    if (a == null || !mounted) return;
    final b = await pilihWaktu(context, mulai: DateTime.tryParse(a.$1), judul: 'Akses ujian remedial ditutup');
    if (b == null || !mounted) return;
    setState(() {
      _mulai = a;
      _selesai = b;
    });
  }

  Future<void> _simpan() async {
    if (_pilih.isEmpty) return kabar(context, 'Centang minimal satu siswa.', galat: true);
    final unit = _unitTerpilih;
    if (_bentuk == 'tugas') {
      final kurang = unit.entries.where((e) => _jadwal[e.key] == null).map((e) => e.value).toList();
      if (kurang.isNotEmpty) return kabar(context, 'Pilih tanggal pengumpulan untuk unit ${kurang.join(', ')}.', galat: true);
    } else if (_mulai == null || _selesai == null) {
      return kabar(context, 'Pilih waktu akses ujian remedial.', galat: true);
    }
    final d = <String, dynamic>{
      'idMasa': teks(widget.masa['id']),
      'idUjian': teks(widget.kelas['idUjian']),
      'idRombel': teks(widget.kelas['idRombel']),
      'siswa': _pilih.toList(),
      'bentuk': _bentuk,
      'judul': _bentuk == 'tugas' ? _judul.text : '',
      'instruksi': _instruksi.text,
      'cara': _bentuk == 'tugas' ? _cara.text : '',
      'jadwal': {for (final u in unit.keys) u: _jadwal[u]},
      if (_bentuk == 'ujian') ...{'mulaiTanggal': _mulai!.$1, 'mulaiJam': _mulai!.$2, 'selesaiTanggal': _selesai!.$1, 'selesaiJam': _selesai!.$2},
      if (widget.lama != null) 'ganti': teks(widget.lama!['id']),
    };
    final r = await jalankan(context, () async => peta(await Api.instance('waStafRemedialSimpan', [_t, d], const Duration(minutes: 3))), teksProses: 'Menyimpan rencana...');
    if (!r.ok || !mounted) return;
    kabar(context, teks(r.data?['pesan'], 'Rencana remedial tersimpan.'));
    Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final k = widget.kelas;
    final cs = Theme.of(context).colorScheme;
    final unit = _unitTerpilih;
    return Scaffold(
      appBar: AppBar(title: Text(widget.lama == null ? 'Tentukan remedial' : 'Ubah rencana remedial')),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 32), children: [
        Text('${teks(k['mapel'])} · ${teks(k['rombel'])}', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
        Text('${teks(widget.masa['nama'])} · KKM ${_angka(k['kkm'])}', style: TextStyle(color: cs.onSurfaceVariant, fontSize: 12.5)),
        JudulBagian('Siswa remedial (${_pilih.length} dari ${_siswa.length})',
            aksi: TextButton(
                onPressed: () => setState(() => _pilih.length == _siswa.length ? _pilih.clear() : _pilih.addAll(_siswa.map((s) => teks(s['nama'])))),
                child: Text(_pilih.length == _siswa.length ? 'Kosongkan' : 'Pilih semua'))),
        for (final s in _siswa)
          CheckboxListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            value: _pilih.contains(teks(s['nama'])),
            onChanged: (v) => setState(() => v == true ? _pilih.add(teks(s['nama'])) : _pilih.remove(teks(s['nama']))),
            title: Text(teks(s['nama'])),
            subtitle: Text([
              'Nilai ${_angka(s['nilai'])}',
              if (s['aju'] is Map) 'MENGAJUKAN remedial${teks(peta(s['aju'])['alasan']).isEmpty ? '' : ': "${teks(peta(s['aju'])['alasan'])}"'} (dialihkan ke rencana ini)',
              if (teks(s['namaUnit']).isNotEmpty) 'Unit ${teks(s['namaUnit'])}',
              if (s['akses'] != null && peta(s['akses'])['aktif'] == true) 'akses tertulis terbuka (akan dibatalkan bila bentuknya tugas)',
              if (s['rencana'] != null && teks(peta(s['rencana'])['status']) == 'Aktif' && teks(peta(s['rencana'])['id']) != teks(widget.lama?['id']))
                'sudah punya rencana: ${teks(peta(s['rencana'])['judul'])} (akan diganti)',
              if (s['rencana'] != null && teks(peta(s['rencana'])['status']) == 'Dinilai') 'remedial sebelumnya sudah dinilai',
            ].join(' · ')),
          ),
        const JudulBagian('Bentuk remedial'),
        SegmentedButton<String>(
          segments: const [
            ButtonSegment(value: 'tugas', icon: Icon(Icons.description_outlined), label: Text('Tugas (non-tulis)')),
            ButtonSegment(value: 'ujian', icon: Icon(Icons.edit_note_rounded), label: Text('Ujian tertulis')),
          ],
          selected: {_bentuk},
          onSelectionChanged: (v) => setState(() => _bentuk = v.first),
        ),
        const SizedBox(height: 12),
        if (_bentuk == 'tugas') ...[
          TextField(controller: _judul, decoration: const InputDecoration(labelText: 'Judul tugas', hintText: 'mis. Makalah: Keamanan Data Pribadi', border: OutlineInputBorder())),
          const SizedBox(height: 10),
          TextField(
              controller: _instruksi,
              minLines: 3,
              maxLines: 8,
              decoration: const InputDecoration(labelText: 'Instruksi', hintText: 'Apa yang dikerjakan, format, jumlah halaman, sumber, dll.', border: OutlineInputBorder(), alignLabelWithHint: true)),
          const SizedBox(height: 10),
          TextField(controller: _cara, decoration: const InputDecoration(labelText: 'Cara pengumpulan', border: OutlineInputBorder())),
          const SizedBox(height: 12),
          if (unit.isEmpty) const Text('Centang siswa dulu untuk memilih tanggal pengumpulan.'),
          for (final e in unit.entries) _pilihTanggal(e.key, e.value),
        ] else ...[
          Text('Siswa terpilih mendapat akses ujian remedial tertulis (soal ujian yang sama di aplikasi). Akses terbuka lama milik siswa itu diganti.',
              style: TextStyle(fontSize: 12.5, color: cs.onSurfaceVariant)),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: _waktuUjian,
            icon: const Icon(Icons.schedule_rounded),
            label: Text(_mulai == null || _selesai == null ? 'Pilih waktu akses' : '${_mulai!.$1} ${_mulai!.$2} s/d ${_selesai!.$1} ${_selesai!.$2}'),
          ),
          const SizedBox(height: 10),
          TextField(
              controller: _instruksi, minLines: 2, maxLines: 5, decoration: const InputDecoration(labelText: 'Catatan untuk siswa (opsional)', border: OutlineInputBorder(), alignLabelWithHint: true)),
        ],
        const SizedBox(height: 16),
        FilledButton.icon(
          onPressed: _simpan,
          icon: const Icon(Icons.send_rounded),
          label: Text('Simpan & kirim ke ${_pilih.length} siswa'),
        ),
        const SizedBox(height: 6),
        Text('Nilai remedial diisi seperti biasa (format .xlsx nilai ${teks(widget.masa['jenis'])} atau Nilai Unit). Setelah nilainya diisi, kartu remedial di beranda siswa hilang sendiri.',
            style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant)),
      ]),
    );
  }
}

/// Kartu remedial di beranda siswa (data `rr` dari kartu beranda "Remedial").
class KartuRemedialSiswa extends StatelessWidget {
  const KartuRemedialSiswa({super.key, required this.rr});
  final List<Map<String, dynamic>> rr;

  @override
  Widget build(BuildContext context) {
    const warna = Color(0xFFD97706);
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: warna.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(Gaya.radius),
          border: Border.all(color: warna),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const Row(children: [
            Icon(Icons.assignment_late_rounded, color: warna, size: 26),
            SizedBox(width: 10),
            Expanded(child: Text('Informasi remedial', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 15, color: warna))),
          ]),
          for (final x in rr) ...[
            const Divider(height: 20),
            Text('${teks(x['mapel'])} · ${teks(x['jenis'])}', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14.5)),
            Text('Nilai ${_angka(x['nilai'])} (KKM ${_angka(x['kkm'])}) · tutor ${teks(x['tutor'])}', style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant)),
            const SizedBox(height: 6),
            if (teks(x['bentuk']) == 'tugas') ...[
              _Baris(Icons.description_outlined, 'Tugas', teks(x['judul'])),
              if (teks(x['instruksi']).isNotEmpty) _Baris(Icons.list_alt_rounded, 'Instruksi', teks(x['instruksi'])),
              _Baris(Icons.inventory_2_outlined, 'Pengumpulan', teks(x['cara'])),
              _Baris(Icons.event_rounded, 'Tanggal',
                  '${teks(x['teksTanggal'], teks(x['tanggal']))}${teks(x['jam']).isEmpty ? '' : ' · ${teks(x['jam'])}'}${teks(x['lokasi']).isEmpty ? '' : ' · ${teks(x['lokasi'])}'}'),
            ] else ...[
              _Baris(Icons.edit_note_rounded, 'Bentuk', 'Ujian remedial tertulis di aplikasi (buka mapel ${teks(x['mapel'])} → Ujian)'),
              _Baris(Icons.schedule_rounded, 'Waktu', '${teks(x['aksesMulai'])} s/d ${teks(x['aksesSelesai'])}'),
              if (teks(x['instruksi']).isNotEmpty) _Baris(Icons.info_outline_rounded, 'Catatan', teks(x['instruksi'])),
            ],
          ],
        ]),
      ),
    );
  }
}

class _Baris extends StatelessWidget {
  const _Baris(this.ikon, this.label, this.isi);
  final IconData ikon;
  final String label;
  final String isi;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(ikon, size: 18, color: Theme.of(context).colorScheme.onSurfaceVariant),
          const SizedBox(width: 8),
          Expanded(
            child: Text.rich(
                TextSpan(children: [
                  TextSpan(text: '$label: ', style: const TextStyle(fontWeight: FontWeight.w700)),
                  TextSpan(text: isi),
                ]),
                style: const TextStyle(fontSize: 13)),
          ),
        ]),
      );
}
