import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../api.dart';
import '../penanda.dart';
import '../session.dart';
import '../widgets.dart';

String? get _t => Sesi.instance.token;

/// v1.137.0: dasbor pemantauan susulan & remedial satu masa ujian (pengelola ujian).
/// Data dasar (ujian, mapel, durasi) dari Apps Script sekali; status siswa langsung dari Supabase (ss_pantau) tiap 15 detik.
/// Salinan Supabase tidak tersedia -> status dihitung Apps Script dari spreadsheet (tiap 60 detik).
class PantauSusulanScreen extends StatefulWidget {
  const PantauSusulanScreen({super.key, required this.idMasa, this.namaMasa = ''});
  final String idMasa;
  final String namaMasa;

  @override
  State<PantauSusulanScreen> createState() => _PantauSusulanScreenState();
}

const _urutStatus = ['Terkunci', 'Terputus', 'Mengerjakan', 'Waktu habis', 'Belum mulai', 'Terjadwal', 'Selesai', 'Tidak dikerjakan'];

Color _warna(BuildContext c, String st) => switch (st) {
      'Terkunci' => Theme.of(c).colorScheme.error,
      'Terputus' => Colors.orange.shade800,
      'Mengerjakan' => Colors.blue.shade700,
      'Waktu habis' => Colors.deepOrange,
      'Selesai' => Colors.green.shade700,
      'Tidak dikerjakan' => Colors.grey.shade700,
      _ => Theme.of(c).colorScheme.outline,
    };

class _PantauSusulanScreenState extends State<PantauSusulanScreen> {
  Map<String, dynamic>? _dasar;
  List<Map<String, dynamic>> _siswa = [];
  String _sumber = '';
  String? _galat;
  int _sekarang = 0;
  int _selisih = 0;
  bool _sibuk = false;
  Timer? _ulang;
  DateTime _terakhirApps = DateTime.fromMillisecondsSinceEpoch(0);
  // saringan
  String _status = '';
  String _jenis = '';
  String _mapel = '';
  String _rombel = '';
  final _cari = TextEditingController();
  // peringatan pelanggaran baru
  final Map<String, int> _pelLama = {};
  bool _awal = true;

  @override
  void initState() {
    super.initState();
    _muat();
    _ulang = Timer.periodic(const Duration(seconds: 15), (_) => _muat(diam: true));
  }

  @override
  void dispose() {
    _ulang?.cancel();
    _cari.dispose();
    super.dispose();
  }

  Map<String, Map<String, dynamic>> get _ujian => {for (final u in daftar(_dasar?['ujian']).map(peta)) teks(u['u']): u};

  Future<void> _muat({bool diam = false, bool paksa = false}) async {
    if (_sibuk && !paksa) return;
    _sibuk = true;
    try {
      _dasar ??= peta(await Api.instance('waStafMasaPantauSusulan', [_t, widget.idMasa, false], const Duration(seconds: 90)));
      final uj = daftar(_dasar!['ujian']).map(peta).map((u) => {'u': teks(u['u']), 'd': angka(u['d']).toInt()}).toList();
      Map<String, dynamic>? d = uj.isEmpty ? {'siswa': [], 'sekarangMs': DateTime.now().millisecondsSinceEpoch, 'sumber': 'supabase'} : await keuBaca(_t, 'ss_pantau', {'p_ujian': uj});
      if (d != null && teks(d['galat']).isNotEmpty) throw ApiException(teks(d['galat']));
      if (d == null || d['siswa'] is! List) {
        // cadangan Apps Script (lebih berat: paling sering tiap 60 detik)
        if (diam && DateTime.now().difference(_terakhirApps).inSeconds < 60) return;
        _terakhirApps = DateTime.now();
        d = peta(await Api.instance('waStafMasaPantauSusulan', [_t, widget.idMasa, true], const Duration(minutes: 2)));
      }
      if (!mounted) return;
      var siswa = daftar(d['siswa']).map(peta).toList();
      // v1.142.1: hanya peserta masa ini (masa per unit berbagi ID ujian dengan masa unit lain)
      if (_dasar!['peserta'] is List) {
        final ikut = daftar(_dasar!['peserta']).map((x) => teks(x)).toSet();
        siswa = siswa.where((s) => ikut.contains(teks(s['nama']).toLowerCase().replaceAll(RegExp(r'\s+'), ' ').trim())).toList();
      }
      _periksaBaru(siswa);
      final srv = angka(d['sekarangMs']).toInt();
      setState(() {
        _siswa = siswa;
        _sumber = teks(d!['sumber']);
        _galat = null;
        if (srv > 0) { _sekarang = srv; _selisih = srv - DateTime.now().millisecondsSinceEpoch; }
      });
    } on ApiException catch (e) {
      if (mounted && (!diam || _dasar == null)) setState(() => _galat = e.ramah);
    } catch (_) {
    } finally {
      _sibuk = false;
    }
  }

  void _periksaBaru(List<Map<String, dynamic>> siswa) {
    final baru = <String>[];
    for (final s in siswa) {
      final k = '${teks(s['idUjian'])}|${teks(s['idRombel'])}|${teks(s['nama'])}';
      final n = angka(s['pelanggaran']).toInt();
      if (!_awal && n > (_pelLama[k] ?? 0)) baru.add('${teks(s['nama'])} (${_namaMapel(s)}): ${teks(s['pelanggaranTerakhir'], 'pelanggaran')}');
      _pelLama[k] = n;
    }
    _awal = false;
    if (baru.isEmpty || !mounted) return;
    HapticFeedback.vibrate();
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        backgroundColor: Colors.red.shade800,
        duration: const Duration(seconds: 8),
        content: Text(baru.take(4).join('\n') + (baru.length > 4 ? '\n+${baru.length - 4} lainnya' : '')),
      ));
  }

  String _namaMapel(Map<String, dynamic> s) => teks(_ujian[teks(s['idUjian'])]?['mapel'], teks(s['idUjian']));
  String _namaRombel(Map<String, dynamic> s) => teks(_ujian[teks(s['idUjian'])]?['rombel'], teks(s['idRombel']));

  Future<void> _aksi(Map<String, dynamic> s, String aksi) async {
    final judul = switch (aksi) { 'buka' => 'Buka kunci', 'tambah' => 'Tambah waktu', _ => 'Izinkan perangkat baru' };
    final c = TextEditingController();
    var menit = 10;
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => StatefulBuilder(
        builder: (d, set) => AlertDialog(
          title: Text('$judul: ${teks(s['nama'])}'),
          content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${teks(s['jenis'])} · ${_namaMapel(s)} · ${_namaRombel(s)}', style: const TextStyle(fontSize: 13)),
            if (aksi == 'tambah') ...[
              const SizedBox(height: 10),
              Wrap(spacing: 6, children: [
                for (final m in [5, 10, 15, 20, 30]) ChoiceChip(label: Text('+$m menit'), selected: menit == m, onSelected: (_) => set(() => menit = m)),
              ]),
            ],
            const SizedBox(height: 10),
            TextField(controller: c, maxLines: 2, decoration: const InputDecoration(labelText: 'Alasan (wajib, dicatat)')),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Batal')),
            FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('Lanjut')),
          ],
        ),
      ),
    );
    final alasan = c.text.trim();
    c.dispose();
    if (ok != true || !mounted) return;
    if (alasan.length < 5) return kabar(context, 'Tulis alasan minimal 5 huruf.', galat: true);
    final r = await jalankan(context, () async {
      final sb = await keuBaca(_t, 'ss_aksi', {
        'p_aksi': aksi, 'p_id_ujian': teks(s['idUjian']), 'p_id_rombel': teks(s['idRombel']), 'p_nama': teks(s['nama']), 'p_alasan': alasan, 'p_menit': aksi == 'tambah' ? menit : 0,
      });
      if (sb != null) {
        if (teks(sb['galat']).isNotEmpty) throw ApiException(teks(sb['galat']));
        return sb;
      }
      return peta(await Api.instance('waStafMasaSusulanAksi',
          [_t, widget.idMasa, aksi, teks(s['idUjian']), teks(s['idRombel']), teks(s['nama']), alasan, aksi == 'tambah' ? menit : 0]));
    }, teksProses: '$judul...');
    if (r.ok && mounted) {
      kabar(context, switch (aksi) {
        'buka' => 'Kunci dibuka. Minta siswa menekan "Lanjutkan ujian".',
        'tambah' => 'Waktu ditambah $menit menit.',
        _ => 'Siswa bisa melanjutkan dari perangkat baru.',
      });
      _muat(paksa: true);
    }
  }

  void _rinci(Map<String, dynamic> s) {
    final st = teks(s['status']);
    final mulai = st != 'Belum mulai' && st != 'Terjadwal' && st != 'Tidak dikerjakan';
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (c) => SafeArea(
        child: ListView(shrinkWrap: true, padding: const EdgeInsets.fromLTRB(16, 0, 16, 16), children: [
          Text(teks(s['nama']), style: Theme.of(c).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
          Text('${teks(s['jenis'])} · ${_namaMapel(s)} · ${_namaRombel(s)}'),
          const SizedBox(height: 6),
          Lencana(st, warna: _warna(c, st)),
          const SizedBox(height: 6),
          Text('Akses: ${teks(s['mulaiAkses'])} s/d ${teks(s['selesaiAkses'])}'),
          if (teks(s['mulai']).isNotEmpty) Text('Mulai ${teks(s['mulai'])}${teks(s['detak']).isEmpty ? '' : ' · aktif terakhir ${teks(s['detak'])}'}'),
          if (s['sisaMenit'] != null) Text('Sisa waktu ${angka(s['sisaMenit'])} menit'),
          if (angka(s['tambahMenit']) > 0) Text('Tambahan waktu ${angka(s['tambahMenit'])} menit'),
          if (angka(s['pelanggaran']) > 0) Text('Pelanggaran ${angka(s['pelanggaran'])} (terakhir: ${teks(s['pelanggaranTerakhir'])}) · kunci ke-${angka(s['kunciKe'])}'),
          if (teks(s['perangkat']).isNotEmpty) Text('Perangkat: ${teks(s['perangkat'])}'),
          if (s['nilai'] != null) Text('Nilai: ${angka(s['nilai'])}', style: const TextStyle(fontWeight: FontWeight.w800)),
          if (s['berat'] == true) Text('Pelanggaran berat: keputusan di Tinjauan Pelanggaran Berat.', style: TextStyle(color: Theme.of(c).colorScheme.error)),
          const SizedBox(height: 10),
          if (mulai)
            Wrap(spacing: 8, runSpacing: 8, children: [
              if (s['terkunci'] == true && s['berat'] != true)
                FilledButton.icon(onPressed: () { Navigator.pop(c); _aksi(s, 'buka'); }, icon: const Icon(Icons.lock_open_rounded), label: const Text('Buka kunci')),
              if (st != 'Selesai')
                OutlinedButton.icon(onPressed: () { Navigator.pop(c); _aksi(s, 'tambah'); }, icon: const Icon(Icons.more_time_rounded), label: const Text('Tambah waktu')),
              if (st != 'Selesai')
                OutlinedButton.icon(onPressed: () { Navigator.pop(c); _aksi(s, 'perangkat'); }, icon: const Icon(Icons.phonelink_setup_rounded), label: const Text('Izinkan perangkat baru')),
            ]),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final judul = teks(peta(_dasar?['masa'])['nama'], widget.namaMasa);
    if (_dasar == null || (_siswa.isEmpty && _galat != null && _sumber.isEmpty)) {
      return Scaffold(
        appBar: AppBar(title: const Text('Pantau susulan & remedial')),
        body: _galat != null ? PesanGalat(pesan: _galat!, ulangi: _muat) : const Center(child: CircularProgressIndicator()),
      );
    }
    final now = DateTime.now().millisecondsSinceEpoch + _selisih;
    final dasar = _siswa.where((s) =>
        (_jenis.isEmpty || teks(s['jenis']) == _jenis) && (_mapel.isEmpty || _namaMapel(s) == _mapel) && (_rombel.isEmpty || _namaRombel(s) == _rombel) &&
        (_cari.text.trim().isEmpty || teks(s['nama']).toLowerCase().contains(_cari.text.trim().toLowerCase()))).toList();
    final hitung = <String, int>{};
    for (final s in dasar) {
      hitung[teks(s['status'])] = (hitung[teks(s['status'])] ?? 0) + 1;
    }
    final tampil = (_status.isEmpty ? [...dasar] : dasar.where((s) => teks(s['status']) == _status).toList())
      ..sort((a, b) {
        final x = _urutStatus.indexOf(teks(a['status'])).compareTo(_urutStatus.indexOf(teks(b['status'])));
        if (x != 0) return x;
        final y = _namaMapel(a).compareTo(_namaMapel(b));
        return y != 0 ? y : teks(a['nama']).compareTo(teks(b['nama']));
      });
    final mapel = {for (final s in _siswa) _namaMapel(s)}.toList()..sort();
    final rombel = {for (final s in _siswa) _namaRombel(s)}.toList()..sort();
    final nSus = _siswa.where((s) => teks(s['jenis']) != 'Remedial').length;
    final nRem = _siswa.length - nSus;
    return Scaffold(
      appBar: AppBar(
        title: Text(judul.isEmpty ? 'Pantau susulan & remedial' : 'Pantau · $judul', overflow: TextOverflow.ellipsis),
        actions: [IconButton(tooltip: 'Muat ulang', onPressed: () => _muat(paksa: true), icon: const Icon(Icons.refresh_rounded))],
      ),
      body: RefreshIndicator(
        onRefresh: () => _muat(paksa: true),
        child: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 32), children: [
          Text('${_siswa.length} akses ($nSus susulan, $nRem remedial) · diperbarui tiap 15 detik'
              '${_sumber == 'apps' ? ' · dari spreadsheet (salinan cepat belum tersedia)' : ''}'
              '${_sekarang > 0 ? ' · ${_jam(now)}' : ''}', style: const TextStyle(fontSize: 12.5)),
          if (_galat != null) Text(_galat!, style: TextStyle(color: Theme.of(context).colorScheme.error, fontSize: 12.5)),
          const SizedBox(height: 8),
          // ringkasan per status (ketuk = saring)
          Wrap(spacing: 6, runSpacing: 6, children: [
            ChoiceChip(label: Text('Semua ${dasar.length}'), selected: _status.isEmpty, onSelected: (_) => setState(() => _status = '')),
            for (final st in _urutStatus)
              if ((hitung[st] ?? 0) > 0)
                ChoiceChip(
                  avatar: CircleAvatar(backgroundColor: _warna(context, st), radius: 6),
                  label: Text('$st ${hitung[st]}'),
                  selected: _status == st,
                  onSelected: (_) => setState(() => _status = _status == st ? '' : st),
                ),
          ]),
          const SizedBox(height: 8),
          Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
            SegmentedButton<String>(
              segments: const [
                ButtonSegment(value: '', label: Text('Semua')),
                ButtonSegment(value: 'Susulan', label: Text('Susulan')),
                ButtonSegment(value: 'Remedial', label: Text('Remedial')),
              ],
              selected: {_jenis},
              onSelectionChanged: (v) => setState(() => _jenis = v.first),
            ),
            _Pilih(label: 'Mapel', nilai: _mapel, pilihan: mapel, ubah: (v) => setState(() => _mapel = v)),
            _Pilih(label: 'Rombel', nilai: _rombel, pilihan: rombel, ubah: (v) => setState(() => _rombel = v)),
          ]),
          const SizedBox(height: 8),
          TextField(
            controller: _cari,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(prefixIcon: Icon(Icons.search_rounded), hintText: 'Cari nama siswa', isDense: true, border: OutlineInputBorder()),
          ),
          const SizedBox(height: 8),
          if (tampil.isEmpty) const Kosong(pesan: 'Tidak ada siswa pada saringan ini.', ikon: Icons.fact_check_outlined),
          for (final s in tampil)
            Card(
              margin: const EdgeInsets.symmetric(vertical: 3),
              child: ListTile(
                onTap: () => _rinci(s),
                leading: CircleAvatar(
                  backgroundColor: _warna(context, teks(s['status'])).withValues(alpha: 0.15),
                  child: Icon(
                      switch (teks(s['status'])) {
                        'Terkunci' => Icons.lock_rounded,
                        'Terputus' => Icons.wifi_off_rounded,
                        'Mengerjakan' => Icons.edit_note_rounded,
                        'Selesai' => Icons.check_circle_rounded,
                        'Waktu habis' => Icons.timer_off_rounded,
                        'Tidak dikerjakan' => Icons.event_busy_rounded,
                        _ => Icons.schedule_rounded,
                      },
                      color: _warna(context, teks(s['status']))),
                ),
                title: Text(teks(s['nama'])),
                subtitle: Text('${teks(s['jenis'])} · ${_namaMapel(s)} · ${_namaRombel(s)}\n${_ringkas(s)}'),
                isThreeLine: true,
                trailing: angka(s['pelanggaran']) > 0
                    ? Badge(label: Text('${angka(s['pelanggaran'])}'), child: Icon(Icons.warning_amber_rounded, color: Colors.orange.shade800))
                    : null,
              ),
            ),
        ]),
      ),
    );
  }

  String _ringkas(Map<String, dynamic> s) {
    final st = teks(s['status']);
    return switch (st) {
      'Terjadwal' => 'Akses dibuka ${teks(s['mulaiAkses'])}',
      'Belum mulai' => 'Belum mulai · akses sampai ${teks(s['selesaiAkses'])}',
      'Tidak dikerjakan' => 'Akses berakhir ${teks(s['selesaiAkses'])} tanpa dikerjakan',
      'Selesai' => 'Selesai${s['nilai'] != null ? ' · nilai ${angka(s['nilai'])}' : ''}',
      _ => '$st · mulai ${teks(s['mulai'], '-')}${s['sisaMenit'] != null ? ' · sisa ${angka(s['sisaMenit'])} menit' : ''}',
    };
  }

  String _jam(int ms) {
    final d = DateTime.fromMillisecondsSinceEpoch(ms);
    return '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
  }
}

class _Pilih extends StatelessWidget {
  const _Pilih({required this.label, required this.nilai, required this.pilihan, required this.ubah});
  final String label;
  final String nilai;
  final List<String> pilihan;
  final void Function(String) ubah;

  @override
  Widget build(BuildContext context) => PopupMenuButton<String>(
        onSelected: ubah,
        itemBuilder: (_) => [
          PopupMenuItem(value: '', child: Text('Semua $label'.toLowerCase().replaceFirst('semua', 'Semua'))),
          for (final p in pilihan) PopupMenuItem(value: p, child: Text(p)),
        ],
        child: Chip(
          avatar: const Icon(Icons.filter_list_rounded, size: 18),
          label: Text(nilai.isEmpty ? label : nilai),
        ),
      );
}
