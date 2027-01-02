import 'package:flutter/material.dart';

import '../absensi/umum.dart';
import '../api.dart';
import '../session.dart';
import '../theme.dart';
import '../widgets.dart';
import 'cetak_jadwal.dart';
import 'jadwal_impor.dart';
import 'pengampu.dart';

String? get _t => Sesi.instance.token;
/// Satu entri per rombel·mapel (data kelas bisa ganda dari SIM & e-Learning).
List<Map<String, dynamic>> unikKelas(Iterable<Map<String, dynamic>> l) {
  final m = <String, Map<String, dynamic>>{};
  for (final k in l) {
    final key = '${teks(k['idRombel'])}|${teks(k['kodeMapel'])}';
    if (!m.containsKey(key) || (teks(m[key]!['idTutor']).isEmpty && teks(k['idTutor']).isNotEmpty)) m[key] = k;
  }
  return m.values.toList()..sort((a, b) => '${teks(a['namaRombel'])}${teks(a['namaMapel'])}'.compareTo('${teks(b['namaRombel'])}${teks(b['namaMapel'])}'));
}

const hariMinggu = ['Senin', 'Selasa', 'Rabu', 'Kamis', 'Jumat', 'Sabtu', 'Minggu'];

/// v1.76.0: pola minggu dalam bulan ('' = setiap minggu, '1,3', '2,4'). Minggu ke-5 (tgl 29–31) ikut minggu 1 & 3.
const pilihanMinggu = [('', 'Setiap minggu'), ('1,3', 'Minggu ke-1 & 3'), ('2,4', 'Minggu ke-2 & 4')];
String teksMinggu(String m) => m.isEmpty ? '' : 'minggu ke-${m.replaceAll(',', ' & ')}';

/// Jadwal tatap muka: hari ini (dengan status absen tutor) dan pemetaan mingguan.
class JadwalScreen extends StatefulWidget {
  const JadwalScreen({super.key});

  @override
  State<JadwalScreen> createState() => _JadwalScreenState();
}

class _JadwalScreenState extends State<JadwalScreen> {
  int _tab = 0;
  static const _peranPengampu = ['Admin', 'Kepala Sekolah', 'Superadmin', 'Front Office', 'Koordinator Kurikulum'];
  bool get _lihatPengampu => _peranPengampu.contains(Sesi.instance.peran);
  String _tgl = tglIso(DateTime.now());
  int _v = 0;
  bool _pilihMode = false;   // v1.70.2: batalkan beberapa jadwal sekaligus
  final Set<String> _pilih = {};

  /// v1.206.0: kelas tatap muka dari daftar Pengampu yang belum punya hari & jam, digabung per tutor, mapel, dan unit.
  List<Map<String, dynamic>> _belumJadwal(Map<String, dynamic> d) {
    final kelas = {for (final k in daftar(d['kelas']).map(peta)) '${teks(k['idRombel'])}|${teks(k['kodeMapel'])}': k};
    final tutor = {for (final t in daftar(d['tutor']).map(peta)) teks(t['id']): teks(t['nama'])};
    final unit = {for (final u in daftar(d['unit']).map(peta)) teks(u['id']): teks(u['nama'])};
    final out = <String, Map<String, dynamic>>{};
    for (final b in daftar(d['belumJadwal']).map(peta)) {
      final k = kelas['${teks(b['idRombel'])}|${teks(b['kodeMapel'])}'], t = teks(b['idTutor']), u = teks(b['unit']);
      if (k == null || !tutor.containsKey(t) || !unit.containsKey(u)) continue;
      final g = out.putIfAbsent('$t|${teks(b['kodeMapel'])}|$u', () => {
            'idTutor': t, 'kodeMapel': teks(b['kodeMapel']), 'unit': u, 'rombel': <String>[], 'namaRombel': <String>[],
            'judul': '${teks(k['namaMapel'])} · ${unit[u]}', 'tutor': tutor[t],
          });
      (g['rombel'] as List<String>).add(teks(b['idRombel']));
      (g['namaRombel'] as List<String>).add(teks(k['namaRombel']));
    }
    return out.values.toList();
  }

  Future<void> _ubah(Map<String, dynamic> data, [Map<String, dynamic>? x, Map<String, dynamic>? awal]) async {
    final ok = await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => FormPemetaan(data: data, x: x, awal: awal)));
    if (ok == true && mounted) setState(() => _v++);
  }

  /// v1.70.2: batalkan satu / beberapa jadwal mulai tanggal tertentu. Riwayat absensi & honor yang sudah tercatat tetap aman.
  Future<void> _batal(List<Map<String, dynamic>> xs) async {
    if (xs.isEmpty) return;
    final kini = DateTime.now();
    var mulai = DateTime(kini.year, kini.month, kini.day);
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, atur) => AlertDialog(
          title: Text(xs.length == 1 ? 'Batalkan jadwal?' : 'Batalkan ${xs.length} jadwal?'),
          content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            for (final x in xs.take(6))
              Text('• ${teks(x['namaMapel'])} · ${teks(x['namaRombel'])} · ${teks(x['hari'])} ${teks(x['mulai'])}', style: const TextStyle(fontSize: 13)),
            if (xs.length > 6) Text('… dan ${xs.length - 6} lainnya', style: const TextStyle(fontSize: 13)),
            const SizedBox(height: 12),
            const Text('Berlaku mulai', style: TextStyle(fontWeight: FontWeight.w700)),
            OutlinedButton.icon(
              onPressed: () async {
                final p = await showDatePicker(context: c, firstDate: DateTime(kini.year, kini.month, kini.day), lastDate: DateTime(kini.year + 1, 12, 31), initialDate: mulai);
                if (p != null) atur(() => mulai = p);
              },
              icon: const Icon(Icons.event_rounded),
              label: Text(tglIso(mulai) == tglIso(kini) ? 'Hari ini (${tglIndo(tglIso(mulai))})' : tglIndo(tglIso(mulai))),
            ),
            const SizedBox(height: 8),
            Text('Jadwal tetap berjalan sampai sehari sebelum tanggal itu. Absensi, sesi, dan honor yang sudah tercatat tidak berubah.',
                style: TextStyle(fontSize: 12, color: Theme.of(c).colorScheme.onSurfaceVariant)),
          ]),
          actions: [TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Kembali')), FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Batalkan jadwal'))],
        ),
      ),
    );
    if (ok != true || !mounted) return;
    final r = await jalankan(context, () => Api.instance('waStafPemetaanBatal', [_t, {'id': xs.map((x) => teks(x['id'])).toList(), 'mulai': tglIso(mulai)}]), teksProses: 'Membatalkan...');
    if (r.ok && mounted) {
      final h = peta(r.data);
      final lewat = angka(h['dilewati']);
      kabar(context, '${angka(h['jumlah'])} jadwal dibatalkan mulai ${tglIndo(teks(h['mulai']))}.${lewat > 0 ? ' $lewat dilewati (sudah berakhir).' : ''}');
      setState(() {
        _pilih.clear();
        _pilihMode = false;
        _v++;
      });
    }
  }

  /// v1.76.3: status centang sekelompok jadwal (true semua, false tidak ada, null sebagian) & pembaliknya.
  bool? _centang(List<Map<String, dynamic>> xs) {
    final n = xs.where((x) => _pilih.contains(teks(x['id']))).length;
    return n == 0 ? false : (n == xs.length ? true : null);
  }

  void _ganti(List<Map<String, dynamic>> xs) {
    final ids = xs.map((x) => teks(x['id']));
    if (_centang(xs) == true) {
      _pilih.removeAll(ids);
    } else {
      _pilih.addAll(ids);
    }
  }

  Widget _item(Map<String, dynamic> x, {bool status = false, bool kelola = false, Map<String, dynamic>? data}) {
    final cs = Theme.of(context).colorScheme;
    final id = teks(x['id']);
    final pilih = _pilihMode && kelola && !status;
    return ListTile(
      onTap: pilih ? () => setState(() => _pilih.contains(id) ? _pilih.remove(id) : _pilih.add(id)) : null,
      leading: Container(
        width: 62,
        padding: const EdgeInsets.symmetric(vertical: 6),
        decoration: BoxDecoration(color: Gaya.ungu.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(12)),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(teks(x['mulai']), style: const TextStyle(fontWeight: FontWeight.w800)),
          Text(teks(x['selesai']), style: TextStyle(fontSize: 11.5, color: cs.onSurfaceVariant)),
        ]),
      ),
      title: Text('${teks(x['namaMapel'])} · ${teks(x['namaRombel'])}', maxLines: 2, overflow: TextOverflow.ellipsis),
      subtitle: Text([teks(x['namaTutor']), if (teks(x['namaUnit']).isNotEmpty) teks(x['namaUnit']), if (teks(x['slot']).isNotEmpty) teks(x['slot']),
        if (!status && teks(x['minggu']).isNotEmpty) teksMinggu(teks(x['minggu'])),
        if (teks(x['teksLokasi']).isNotEmpty) '📍 ${teks(x['teksLokasi'])}', if (!status && teks(x['dari']).compareTo(tglIso(DateTime.now())) > 0) 'mulai ${tglIndo(teks(x['dari']))}',
        if (!status && teks(x['sampai']).isNotEmpty) 's.d. ${tglIndo(teks(x['sampai']))}', if (!status && teks(x['berikut']).isNotEmpty) 'mulai ${tglIndo(teks(data?['ganti']))}: ${teks(x['berikut'])}'].join(' · ')),
      trailing: pilih
          ? Checkbox(value: _pilih.contains(id), onChanged: (v) => setState(() => v == true ? _pilih.add(id) : _pilih.remove(id)))
          : status
          ? Lencana(x['hadir'] == true ? 'Hadir ${teks(x['jamHadir'])}' : 'Belum absen', warna: x['hadir'] == true ? Colors.green : cs.outline)
          : (kelola
              ? PopupMenuButton<String>(
                  onSelected: (v) => v == 'ubah' ? _ubah(data!, x) : _batal([x]),
                  itemBuilder: (_) => const [PopupMenuItem(value: 'ubah', child: Text('Ubah')), PopupMenuItem(value: 'batal', child: Text('Batalkan'))],
                )
              : null),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Column(children: [
      Container(
        color: cs.surfaceContainerLowest,
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
        child: SegmentedButton<int>(
          segments: [
            const ButtonSegment(value: 0, label: Text('Per tanggal'), icon: Icon(Icons.today_rounded)),
            const ButtonSegment(value: 1, label: Text('Jadwal mingguan'), icon: Icon(Icons.view_week_rounded)),
            // v1.206.0: satu daftar pengampu (Admin, KS, Superadmin, FO, Koordinator Kurikulum)
            if (_lihatPengampu) const ButtonSegment(value: 2, label: Text('Pengampu'), icon: Icon(Icons.cast_for_education_rounded)),
          ],
          selected: {_tab},
          onSelectionChanged: (s) => setState(() => _tab = s.first),
        ),
      ),
      Expanded(
        child: _tab == 2
            ? const PengampuTab()
            : _tab == 0
            ? Muatan<Map<String, dynamic>>(
                key: ValueKey('h|$_tgl|$_v'),
                muat: () async => peta(await Api.instance('waStafJadwalHari', [_t, _tgl])),
                bangun: (context, d, _) {
                  final j = daftar(d['jadwal']).map(peta).toList();
                  return ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 32), children: [
                    Row(children: [
                      IconButton(onPressed: () => setState(() => _tgl = tglIso(DateTime.parse(_tgl).subtract(const Duration(days: 1)))), icon: const Icon(Icons.chevron_left_rounded)),
                      Expanded(
                        child: TextButton(
                          onPressed: () async {
                            final n = DateTime.now();
                            final p = await showDatePicker(context: context, firstDate: DateTime(n.year - 1), lastDate: DateTime(n.year + 1), initialDate: DateTime.parse(_tgl));
                            if (p != null) setState(() => _tgl = tglIso(p));
                          },
                          child: Text('${teks(d['hari'])}, ${tglIndo(_tgl)}', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
                        ),
                      ),
                      IconButton(onPressed: () => setState(() => _tgl = tglIso(DateTime.parse(_tgl).add(const Duration(days: 1)))), icon: const Icon(Icons.chevron_right_rounded)),
                    ]),
                    if (j.isEmpty) const Kosong(pesan: 'Tidak ada jadwal tatap muka pada tanggal ini.', ikon: Icons.event_available_rounded),
                    if (j.isNotEmpty) Card(child: Column(children: [for (final x in j) _item(x, status: true)])),
                  ]);
                },
              )
            : Muatan<Map<String, dynamic>>(
                key: ValueKey('m|$_v'),
                muat: () async => peta(await Api.instance('waStafPemetaanDaftar', [_t])),
                bangun: (context, d, _) {
                  final pm = daftar(d['pemetaan']).map(peta).toList();
                  final kelola = d['kelola'] == true;
                  final belum = kelola ? _belumJadwal(d) : const <Map<String, dynamic>>[];
                  return Stack(children: [
                    ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 100), children: [
                      if (belum.isNotEmpty && !_pilihMode)
                        Card(
                          clipBehavior: Clip.antiAlias,
                          child: ExpansionTile(
                            initiallyExpanded: belum.length <= 5,
                            title: const Text('Belum ada hari & jam', style: TextStyle(fontWeight: FontWeight.w800)),
                            subtitle: Text('${belum.length} kelas tatap muka di daftar Pengampu ${teks(d['tatapNama'])}'),
                            children: [
                              for (final b in belum)
                                ListTile(
                                  dense: true,
                                  title: Text(teks(b['judul'])),
                                  subtitle: Text('${teks(b['tutor'])} · ${(b['namaRombel'] as List<String>).join(', ')}'),
                                  trailing: const Icon(Icons.add_rounded),
                                  onTap: () => _ubah(d, null, b),
                                ),
                            ],
                          ),
                        ),
                      // v1.70.5: buat jadwal massal lewat Excel
                      if (kelola && !_pilihMode)
                        Card(
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              const Text('Buat banyak jadwal sekaligus', style: TextStyle(fontWeight: FontWeight.w700)),
                              const Text('Unduh templat Excel, isi satu baris per jadwal (pilih dari daftar), lalu unggah.', style: TextStyle(fontSize: 12.5)),
                              const SizedBox(height: 6),
                              Wrap(spacing: 8, runSpacing: 6, children: [
                                OutlinedButton.icon(onPressed: () => unduhTemplatJadwal(context), icon: const Icon(Icons.download_rounded, size: 18), label: const Text('Unduh templat')),
                                FilledButton.icon(
                                  onPressed: () async {
                                    if (await unggahJadwal(context) && mounted) setState(() => _v++);
                                  },
                                  icon: const Icon(Icons.upload_file_rounded, size: 18),
                                  label: const Text('Unggah jadwal'),
                                ),
                              ]),
                            ]),
                          ),
                        ),
                      // v1.76.0: cetak jadwal mingguan (semua peran yang bisa melihat jadwal)
                      if (pm.isNotEmpty && !_pilihMode)
                        Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: OutlinedButton.icon(
                            onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const CetakJadwalScreen())),
                            icon: const Icon(Icons.print_rounded, size: 18),
                            label: const Text('Cetak jadwal (PDF / Excel)'),
                          ),
                        ),
                      if (kelola && pm.isNotEmpty)
                        Align(
                          alignment: Alignment.centerRight,
                          child: TextButton.icon(
                            onPressed: () => setState(() {
                              _pilihMode = !_pilihMode;
                              _pilih.clear();
                            }),
                            icon: Icon(_pilihMode ? Icons.close_rounded : Icons.checklist_rounded),
                            label: Text(_pilihMode ? 'Selesai memilih' : 'Pilih beberapa untuk dibatalkan'),
                          ),
                        ),
                      if (pm.isEmpty) Kosong(pesan: kelola ? 'Belum ada pemetaan jadwal. Ketuk "Tambah jadwal" atau unggah templat Excel.' : 'Belum ada jadwal tatap muka untuk Anda.', ikon: Icons.event_note_rounded),
                      // v1.76.3: pilih semua jadwal sekaligus (mode pembatalan)
                      if (kelola && _pilihMode && pm.isNotEmpty)
                        CheckboxListTile(
                          contentPadding: EdgeInsets.zero,
                          controlAffinity: ListTileControlAffinity.leading,
                          tristate: true,
                          value: _centang(pm),
                          onChanged: (_) => setState(() => _ganti(pm)),
                          title: Text('Pilih semua jadwal (${_pilih.length}/${pm.length})', style: const TextStyle(fontWeight: FontWeight.w700)),
                          subtitle: const Text('Atau centang per hari di bawah.', style: TextStyle(fontSize: 12)),
                        ),
                      for (final h in hariMinggu)
                        if (pm.any((x) => x['hari'] == h)) ...[
                          if (kelola && _pilihMode)
                            CheckboxListTile(
                              contentPadding: EdgeInsets.zero,
                              controlAffinity: ListTileControlAffinity.leading,
                              tristate: true,
                              value: _centang(pm.where((x) => x['hari'] == h).toList()),
                              onChanged: (_) => setState(() => _ganti(pm.where((x) => x['hari'] == h).toList())),
                              title: Text('$h · ${pm.where((x) => x['hari'] == h).length} jadwal', style: const TextStyle(fontWeight: FontWeight.w800)),
                            )
                          else
                            JudulBagian(h, sub: '${pm.where((x) => x['hari'] == h).length} jadwal'),
                          Card(child: Column(children: [for (final x in pm.where((x) => x['hari'] == h)) _item(x, kelola: kelola, data: d)])),
                        ],
                    ]),
                    if (kelola && !_pilihMode)
                      Positioned(
                        right: 16,
                        bottom: 16,
                        child: FloatingActionButton.extended(heroTag: 'tambahJadwal', onPressed: () => _ubah(d), icon: const Icon(Icons.add_rounded), label: const Text('Tambah jadwal')),
                      ),
                    if (kelola && _pilihMode)
                      Positioned(
                        left: 16,
                        right: 16,
                        bottom: 16,
                        child: FilledButton.icon(
                          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50), backgroundColor: Theme.of(context).colorScheme.error),
                          onPressed: _pilih.isEmpty ? null : () => _batal(pm.where((x) => _pilih.contains(teks(x['id']))).toList()),
                          icon: const Icon(Icons.event_busy_rounded),
                          label: Text(_pilih.isEmpty ? 'Centang jadwal yang akan dibatalkan' : 'Batalkan terpilih (${_pilih.length})'),
                        ),
                      ),
                  ]);
                },
              ),
      ),
    ]);
  }
}

String _namaJenjang(String p) {
  final m = RegExp(r'([ABC])\s*$', caseSensitive: false).firstMatch(p.trim());
  return m != null ? 'Paket ${m.group(1)!.toUpperCase()}' : (p.trim().isEmpty ? 'Lainnya' : p.trim());
}

const _namaBulanJ = ['Januari', 'Februari', 'Maret', 'April', 'Mei', 'Juni', 'Juli', 'Agustus', 'September', 'Oktober', 'November', 'Desember'];

/// Form tambah/ubah pemetaan (Admin & Kepala Sekolah).
/// Urutan: tutor → mapel yang diampu → rombel (per jenjang atau per rombel) → hari → sesi → berulang/satu tanggal.
class FormPemetaan extends StatefulWidget {
  const FormPemetaan({super.key, required this.data, this.x, this.awal});
  final Map<String, dynamic> data;
  final Map<String, dynamic>? x;

  /// v1.206.0: isian awal dari daftar Pengampu {idTutor, kodeMapel, rombel, unit}.
  final Map<String, dynamic>? awal;

  @override
  State<FormPemetaan> createState() => _FormPemetaanState();
}

class _FormPemetaanState extends State<FormPemetaan> {
  String? _tutor;
  String? _mapel;
  bool _luarDaftar = false;   // tutor pengganti satu tanggal, atau mengubah jadwal di luar daftar Pengampu
  bool _perJenjang = false;
  final Set<String> _jenjang = {};
  final Set<String> _rombel = {};
  String _hari = 'Sabtu';
  String? _slot;
  String _minggu = '';   // v1.76.0
  // v1.79.0: lokasi: '' = tidak diisi, '__lain__' = keterangan bebas, selain itu kode ruang
  String _ruang = '';
  final _lokasi = TextEditingController();
  List<Map<String, dynamic>> get _ruangList => daftar(widget.data['ruang']).map(peta).toList();
  bool _berulang = true;
  String _periode = 'ini'; // ini | depan | custom
  int _tahun = DateTime.now().year;
  int _bulanDari = DateTime.now().month;
  int _bulanSampai = 12;
  String _tanggal = tglIso(DateTime.now());
  // mode ubah (satu jadwal)
  late String _dari;
  String _sampai = '';
  // v1.62.0: unit belajar (kosong = semua siswa rombel)
  final Set<String> _unitPilih = {};
  List<Map<String, dynamic>> get _semuaUnit => daftar(widget.data['unit']).map(peta).toList();
  bool _ampu(Map<String, dynamic> k, String unit) => teks(peta(k['tatap'])[unit]) == _tutor;

  /// Unit yang dipegang tutor ini di rombel terpilih.
  List<Map<String, dynamic>> get _unitList {
    if (_luarDaftar) return _semuaUnit;
    final k = _rombelList.where((k) => _rombelTerpilih.contains(teks(k['idRombel']))).toList();
    return _semuaUnit.where((u) => k.any((x) => _ampu(x, teks(u['id'])))).toList();
  }

  void _isiUnit() {
    _unitPilih.clear();
    if (_luarDaftar) return;
    final k = _rombelList.where((k) => _rombelTerpilih.contains(teks(k['idRombel']))).toList();
    _unitPilih.addAll(_unitList.map((u) => teks(u['id'])).where((u) => k.every((x) => _ampu(x, u))));
  }

  bool get _ubah => widget.x != null;
  List<Map<String, dynamic>> get _kelas => unikKelas(daftar(widget.data['kelas']).map(peta));
  List<Map<String, dynamic>> get _daftarTutor {
    final ada = {for (final k in _kelas) ...peta(k['tatap']).values.map((x) => teks(x))};
    return daftar(widget.data['tutor']).map(peta).where((t) => _luarDaftar || ada.contains(teks(t['id']))).toList();
  }
  List<Map<String, dynamic>> get _slotList => daftar(peta(widget.data['aturan'])['slot']).map(peta).toList();

  /// v1.206.0: kelas tatap muka tutor ini menurut daftar Pengampu.
  List<Map<String, dynamic>> get _kelasTutor => _kelas.where((k) => _luarDaftar || peta(k['tatap']).values.any((x) => teks(x) == _tutor)).toList();

  List<(String, String)> get _mapelList {
    final m = <String, String>{};
    for (final k in _kelasTutor) {
      m[teks(k['kodeMapel'])] = teks(k['namaMapel']);
    }
    final l = m.entries.map((e) => (e.key, e.value)).toList()..sort((a, b) => a.$2.compareTo(b.$2));
    return l;
  }

  List<Map<String, dynamic>> get _rombelList => _kelasTutor.where((k) => teks(k['kodeMapel']) == _mapel).toList()
    ..sort((a, b) => teks(a['namaRombel']).compareTo(teks(b['namaRombel'])));

  List<String> get _jenjangList => {for (final k in _rombelList) _namaJenjang(teks(k['program']))}.toList()..sort();

  Set<String> get _rombelTerpilih => _perJenjang
      ? {for (final k in _rombelList) if (_jenjang.contains(_namaJenjang(teks(k['program'])))) teks(k['idRombel'])}
      : _rombel.where((r) => _rombelList.any((k) => teks(k['idRombel']) == r)).toSet();

  @override
  void initState() {
    super.initState();
    final x = widget.x;
    _dari = tglIso(DateTime.now());
    if (x != null) {
      _tutor = teks(x['idTutor']);
      _mapel = teks(x['kodeMapel']);
      _rombel.add(teks(x['idRombel']));
      _hari = teks(x['hari'], 'Sabtu');
      _slot = _slotList.where((s) => teks(s['nama']) == teks(x['slot'])).map((s) => teks(s['id'])).firstOrNull;
      _dari = teks(x['dari'], _dari);
      _sampai = teks(x['sampai']);
      _minggu = teks(x['minggu']);
      _ruang = teks(x['ruang']).isNotEmpty ? teks(x['ruang']) : (teks(x['lokasi']).isNotEmpty ? '__lain__' : '');
      _lokasi.text = teks(x['lokasi']);
      _unitPilih.addAll(teks(x['unit']).split(',').where((u) => u.isNotEmpty));
      if (!_kelasTutor.any((k) => teks(k['kodeMapel']) == _mapel && teks(k['idRombel']) == teks(x['idRombel']) &&
          (_unitPilih.isEmpty ? _semuaUnit.map((u) => teks(u['id'])).any((u) => _ampu(k, u)) : _unitPilih.every((u) => _ampu(k, u))))) {
        _luarDaftar = true;
      }
    }
    final a = widget.awal;
    if (a != null) {
      _tutor = teks(a['idTutor']);
      _mapel = teks(a['kodeMapel']);
      _rombel.addAll(daftar(a['rombel']).map((r) => teks(r)));
      _unitPilih.add(teks(a['unit']));
    }
    _slot ??= _slotList.isEmpty ? null : teks(_slotList.first['id']);
  }

  (String, String) _rentang() {
    final n = DateTime.now();
    String akhirBulan(int y, int m) => tglIso(DateTime(y, m + 1, 0));
    switch (_periode) {
      case 'ini':
        return (tglIso(DateTime(n.year, n.month, 1)), akhirBulan(n.year, n.month));
      case 'depan':
        final d = DateTime(n.year, n.month + 1, 1);
        return (tglIso(d), akhirBulan(d.year, d.month));
      default:
        return (tglIso(DateTime(_tahun, _bulanDari, 1)), akhirBulan(_tahun, _bulanSampai));
    }
  }

  String _hariDari(String iso) => hariMinggu[DateTime.parse(iso).weekday - 1];

  Future<void> _simpan() async {
    if (_tutor == null || _mapel == null || _slot == null) return kabar(context, 'Pilih tutor, mapel, dan sesi.', galat: true);
    final rombel = _rombelTerpilih;
    if (rombel.isEmpty) return kabar(context, 'Pilih minimal satu rombel.', galat: true);
    if (!_luarDaftar && !_ubah && _unitPilih.isEmpty) return kabar(context, 'Pilih minimal satu unit.', galat: true);
    if (_ubah) {
      final r = await jalankan(context, () => Api.instance('waStafPemetaanSimpan', [
            _t,
            {'id': teks(widget.x!['id']), 'idRombel': rombel.first, 'kodeMapel': _mapel, 'idTutor': _tutor, 'hari': _hari, 'slot': _slot, 'dari': _dari, 'sampai': _sampai, 'unit': _unitPilih.toList(), 'minggu': _minggu, ..._isiLokasi()}
          ]), teksProses: 'Menyimpan & memeriksa bentrok...');
      if (r.ok && mounted) {
        kabar(context, 'Jadwal tersimpan.');
        Navigator.pop(context, true);
      }
      return;
    }
    if (_berulang && _periode == 'custom' && _bulanSampai < _bulanDari) return kabar(context, 'Bulan akhir tidak boleh sebelum bulan awal.', galat: true);
    final rg = _rentang();
    final r = await jalankan(context, () => Api.instance('waStafPemetaanSimpanBanyak', [
          _t,
          {
            'idTutor': _tutor,
            'kodeMapel': _mapel,
            'rombel': rombel.toList(),
            'hari': _hari,
            'slot': _slot,
            'unit': _unitPilih.toList(),
            'tunggal': !_berulang,
            'minggu': _berulang ? _minggu : '',
            ..._isiLokasi(),
            'dari': _berulang ? rg.$1 : _tanggal,
            'sampai': _berulang ? rg.$2 : _tanggal,
          }
        ]), teksProses: 'Menyimpan ${rombel.length} jadwal & memeriksa bentrok...');
    if (r.ok && mounted) {
      final d = peta(r.data);
      kabar(context, '${d['jumlah']} jadwal tersimpan (${teks(d['hari'])}, ${tglIndo(teks(d['dari']))} – ${tglIndo(teks(d['sampai']))}).');
      Navigator.pop(context, true);
    }
  }

  Map<String, String> _isiLokasi() => _ruang == '__lain__'
      ? {'ruang': '', 'lokasi': _lokasi.text.trim()}
      : {'ruang': _ruang, 'lokasi': ''};

  @override
  void dispose() {
    _lokasi.dispose();
    super.dispose();
  }

  Future<void> _pilihTgl(void Function(String) set, String awal) async {
    final n = DateTime.now();
    final d = await showDatePicker(context: context, firstDate: DateTime(n.year - 1), lastDate: DateTime(n.year + 2), initialDate: DateTime.tryParse(awal) ?? n);
    if (d != null) setState(() => set(tglIso(d)));
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tutor = _daftarTutor;
    final mapel = _mapelList;
    final rombel = _rombelList;
    final jenjang = _jenjangList;
    final terpilih = _rombelTerpilih;
    final n = DateTime.now();
    final rg = _rentang();
    Widget langkah(String no, String judul) => Padding(
          padding: const EdgeInsets.only(top: 16, bottom: 6),
          child: Row(children: [
            CircleAvatar(radius: 11, backgroundColor: Gaya.ungu, child: Text(no, style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w800))),
            const SizedBox(width: 8),
            Text(judul, style: const TextStyle(fontWeight: FontWeight.w800)),
          ]),
        );
    return Scaffold(
      appBar: AppBar(title: Text(_ubah ? 'Ubah jadwal' : 'Tambah jadwal')),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 32), children: [
        langkah('1', 'Tutor'),
        if (tutor.isEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text('Belum ada tutor tatap muka. Atur dulu di tab Pengampu dengan bentuk Tatap muka atau Keduanya.', style: TextStyle(color: cs.error)),
          ),
        DropdownButtonFormField<String>(
          isExpanded: true,
          key: ValueKey('tutor|$_luarDaftar'),
          initialValue: tutor.any((t) => teks(t['id']) == _tutor) ? _tutor : null,
          decoration: const InputDecoration(labelText: 'Pilih tutor'),
          items: [for (final t in tutor) DropdownMenuItem(value: teks(t['id']), child: Text(teks(t['nama'])))],
          onChanged: (v) => setState(() {
            _tutor = v;
            _mapel = null;
            _rombel.clear();
            _jenjang.clear();
            _unitPilih.clear();
          }),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          dense: true,
          value: _luarDaftar,
          onChanged: (v) => setState(() {
            _luarDaftar = v;
            _berulang = !v;
            _tutor = null;
            _mapel = null;
            _rombel.clear();
            _jenjang.clear();
            _unitPilih.clear();
          }),
          title: Text(_ubah ? 'Pilih di luar daftar Pengampu' : 'Tutor pengganti untuk satu tanggal'),
          subtitle: const Text('Selain itu, tutor, mapel, dan unit mengikuti tab Pengampu.'),
        ),
        if (_tutor != null) ...[
          langkah('2', 'Mapel yang diampu'),
          if (mapel.isEmpty)
            Text('Tutor ini belum punya kelas tatap muka di tab Pengampu.', style: TextStyle(fontSize: 12.5, color: cs.error)),
          if (mapel.isNotEmpty)
            DropdownButtonFormField<String>(
              key: ValueKey('mapel|$_tutor|$_luarDaftar'),
              isExpanded: true,
              initialValue: mapel.any((m) => m.$1 == _mapel) ? _mapel : null,
              decoration: const InputDecoration(labelText: 'Pilih mapel'),
              items: [for (final m in mapel) DropdownMenuItem(value: m.$1, child: Text(m.$2, overflow: TextOverflow.ellipsis))],
              onChanged: (v) => setState(() {
                _mapel = v;
                _rombel.clear();
                _jenjang.clear();
                _unitPilih.clear();
              }),
            ),
        ],
        if (_mapel != null) ...[
          langkah('3', 'Rombel'),
          if (!_ubah)
            SegmentedButton<bool>(
              segments: const [ButtonSegment(value: true, label: Text('Per jenjang')), ButtonSegment(value: false, label: Text('Per rombel'))],
              selected: {_perJenjang},
              onSelectionChanged: (s) => setState(() {
                _perJenjang = s.first;
                _isiUnit();
              }),
            ),
          const SizedBox(height: 8),
          if (rombel.isEmpty) Text('Tidak ada rombel untuk mapel ini.', style: TextStyle(color: cs.error)),
          if (_perJenjang && !_ubah)
            Wrap(spacing: 8, runSpacing: 6, children: [
              for (final j in jenjang)
                FilterChip(
                  label: Text('$j (${rombel.where((k) => _namaJenjang(teks(k['program'])) == j).length} rombel)'),
                  selected: _jenjang.contains(j),
                  onSelected: (v) => setState(() {
                    if (v) {
                      _jenjang.add(j);
                    } else {
                      _jenjang.remove(j);
                    }
                    _isiUnit();
                  }),
                ),
            ])
          else
            Wrap(spacing: 8, runSpacing: 6, children: [
              for (final k in rombel)
                FilterChip(
                  label: Text(teks(k['namaRombel'])),
                  selected: _rombel.contains(teks(k['idRombel'])),
                  onSelected: (v) => setState(() {
                    final id = teks(k['idRombel']);
                    if (_ubah) _rombel.clear();
                    if (v) {
                      _rombel.add(id);
                    } else {
                      _rombel.remove(id);
                    }
                    _isiUnit();
                  }),
                ),
            ]),
          if (terpilih.length > 1)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text('${terpilih.length} rombel dipilih: dijadwalkan sebagai kelas gabungan pada hari & sesi yang sama.',
                  style: TextStyle(fontSize: 12.5, color: cs.onSurfaceVariant)),
            ),
          if (_unitList.isNotEmpty) ...[
            Padding(
              padding: const EdgeInsets.only(top: 14, bottom: 6),
              child: Text('Unit belajar', style: TextStyle(fontWeight: FontWeight.w700, color: cs.onSurface)),
            ),
            Wrap(spacing: 6, runSpacing: 6, children: [
              for (final u in _unitList)
                FilterChip(
                  label: Text(teks(u['nama'])),
                  selected: _unitPilih.contains(teks(u['id'])),
                  onSelected: (v) => setState(() => v ? _unitPilih.add(teks(u['id'])) : _unitPilih.remove(teks(u['id']))),
                ),
            ]),
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                  !_luarDaftar
                      ? 'Unit tutor ini menurut tab Pengampu.'
                      : _unitPilih.isEmpty
                      ? 'Tidak dipilih = untuk semua siswa rombel. Pilih unit bila tutor ini hanya mengajar siswa unit tertentu (kelas Flexi boleh beberapa unit).'
                      : 'Tutor hanya menangani siswa dari unit terpilih. Rombel & mapel yang sama boleh dijadwalkan untuk unit lain pada jam yang sama.',
                  style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant)),
            ),
          ],
          langkah('4', 'Hari & sesi'),
          if (_berulang || _ubah)
            DropdownButtonFormField<String>(
              initialValue: _hari,
              decoration: const InputDecoration(labelText: 'Hari'),
              items: [for (final h in hariMinggu) DropdownMenuItem(value: h, child: Text(h))],
              onChanged: (v) => setState(() => _hari = v ?? _hari),
            )
          else
            Text('Hari mengikuti tanggal: ${_hariDari(_tanggal)}', style: const TextStyle(fontWeight: FontWeight.w600)),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            initialValue: _slot,
            decoration: const InputDecoration(labelText: 'Sesi'),
            items: [for (final s in _slotList) DropdownMenuItem(value: teks(s['id']), child: Text('${teks(s['nama'])} (${teks(s['mulai'])}–${teks(s['selesai'])})'))],
            onChanged: (v) => setState(() => _slot = v),
          ),
          if (_berulang || _ubah) ...[
            const SizedBox(height: 12),
            const Text('Minggu ke', style: TextStyle(fontWeight: FontWeight.w700)),
            const SizedBox(height: 6),
            Wrap(spacing: 8, runSpacing: 6, children: [
              for (final m in pilihanMinggu)
                ChoiceChip(label: Text(m.$2), selected: _minggu == m.$1, onSelected: (_) => setState(() => _minggu = m.$1)),
            ]),
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                  _minggu.isEmpty
                      ? 'Berlaku setiap $_hari.'
                      : 'Berlaku $_hari ${teksMinggu(_minggu)} tiap bulan (tanggal ${_minggu == '1,3' ? '1–7, 15–21, dan 29–31' : '8–14 dan 22–28'}). '
                          'Jadwal "1 & 3" dan "2 & 4" boleh di jam yang sama untuk tutor yang sama.',
                  style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant)),
            ),
          ],
          // v1.79.0: lokasi / ruang (tidak wajib)
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            isExpanded: true,
            initialValue: _ruang == '__lain__' || _ruang.isEmpty || _ruangList.any((r) => teks(r['kode']) == _ruang) ? _ruang : '',
            decoration: const InputDecoration(labelText: 'Ruang / lokasi (opsional)'),
            items: [
              const DropdownMenuItem(value: '', child: Text('Tidak diisi')),
              for (final r in _ruangList)
                DropdownMenuItem(value: teks(r['kode']), child: Text('${teks(r['nama'])} · ${teks(r['namaUnit'])}${teks(r['kapasitas']).isEmpty ? '' : ' · ${teks(r['kapasitas'])} org'}', overflow: TextOverflow.ellipsis)),
              const DropdownMenuItem(value: '__lain__', child: Text('Lainnya (tulis keterangan)')),
            ],
            onChanged: (v) => setState(() => _ruang = v ?? ''),
          ),
          if (_ruang == '__lain__')
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: TextField(controller: _lokasi, maxLength: 80, decoration: const InputDecoration(labelText: 'Keterangan lokasi', hintText: 'mis. Aula Balai Desa')),
            ),
          if (_ruangList.isEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text('Belum ada ruang terdaftar. Tambahkan di Data Induk → Ruang Belajar.', style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant)),
            ),
          langkah('5', 'Periode'),
          if (_ubah) ...[
            Row(children: [
              Expanded(child: OutlinedButton(onPressed: () => _pilihTgl((v) => _dari = v, _dari), child: Text('Mulai ${tglIndo(_dari)}'))),
              const SizedBox(width: 8),
              Expanded(child: OutlinedButton(onPressed: () => _pilihTgl((v) => _sampai = v, _sampai.isEmpty ? _dari : _sampai), child: Text(_sampai.isEmpty ? 'Sampai: tanpa batas' : 'Sampai ${tglIndo(_sampai)}'))),
            ]),
            if (_sampai.isNotEmpty) Align(alignment: Alignment.centerRight, child: TextButton(onPressed: () => setState(() => _sampai = ''), child: const Text('Tanpa batas'))),
          ] else ...[
            if (!_luarDaftar) CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              value: _berulang,
              onChanged: (v) => setState(() => _berulang = v ?? true),
              title: const Text('Lakukan berulang'),
              subtitle: Text(_berulang ? 'Setiap $_hari${_minggu.isEmpty ? '' : ' ${teksMinggu(_minggu)}'} pada periode yang dipilih' : 'Hanya satu tanggal (mis. pertemuan pengganti)'),
            ),
            if (_berulang) ...[
              Wrap(spacing: 8, runSpacing: 6, children: [
                ChoiceChip(label: Text('Bulan ini (${_namaBulanJ[n.month - 1]})'), selected: _periode == 'ini', onSelected: (_) => setState(() => _periode = 'ini')),
                ChoiceChip(label: Text('Bulan depan (${_namaBulanJ[DateTime(n.year, n.month + 1).month - 1]})'), selected: _periode == 'depan', onSelected: (_) => setState(() => _periode = 'depan')),
                ChoiceChip(label: const Text('Pilih bulan'), selected: _periode == 'custom', onSelected: (_) => setState(() => _periode = 'custom')),
              ]),
              if (_periode == 'custom') ...[
                const SizedBox(height: 10),
                Row(children: [
                  Expanded(
                    child: DropdownButtonFormField<int>(
                      initialValue: _tahun,
                      decoration: const InputDecoration(labelText: 'Tahun', isDense: true),
                      items: [for (var y = n.year - 1; y <= n.year + 2; y++) DropdownMenuItem(value: y, child: Text('$y'))],
                      onChanged: (v) => setState(() => _tahun = v ?? _tahun),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: DropdownButtonFormField<int>(
                      initialValue: _bulanDari,
                      decoration: const InputDecoration(labelText: 'Dari bulan', isDense: true),
                      items: [for (var b = 1; b <= 12; b++) DropdownMenuItem(value: b, child: Text(_namaBulanJ[b - 1]))],
                      onChanged: (v) => setState(() => _bulanDari = v ?? _bulanDari),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: DropdownButtonFormField<int>(
                      initialValue: _bulanSampai,
                      decoration: const InputDecoration(labelText: 'Sampai bulan', isDense: true),
                      items: [for (var b = 1; b <= 12; b++) DropdownMenuItem(value: b, child: Text(_namaBulanJ[b - 1]))],
                      onChanged: (v) => setState(() => _bulanSampai = v ?? _bulanSampai),
                    ),
                  ),
                ]),
              ],
              const SizedBox(height: 6),
              Text('Berlaku ${tglIndo(rg.$1)} – ${tglIndo(rg.$2)}', style: TextStyle(fontSize: 12.5, color: cs.onSurfaceVariant)),
            ] else
              OutlinedButton.icon(
                onPressed: () => _pilihTgl((v) => _tanggal = v, _tanggal),
                icon: const Icon(Icons.event_rounded),
                label: Text('Tanggal ${_hariDari(_tanggal)}, ${tglIndo(_tanggal)}'),
              ),
          ],
          const SizedBox(height: 20),
          FilledButton(
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
            onPressed: _simpan,
            child: Text(_ubah ? 'Simpan jadwal' : (terpilih.length > 1 ? 'Simpan ${terpilih.length} jadwal' : 'Simpan jadwal')),
          ),
          const SizedBox(height: 8),
          const Text('Jadwal yang bentrok otomatis ditolak: rombel yang sama pada jam beririsan, atau tutor mengajar mapel lain pada jam yang sama. '
              'Mapel yang sama untuk beberapa rombel di jam yang sama dianggap kelas gabungan.', style: TextStyle(fontSize: 12)),
        ],
      ]),
    );
  }
}

/// Usulan jadwal: tutor mengajukan, Kepala Sekolah menyetujui/menolak.
class UsulanJadwalScreen extends StatefulWidget {
  const UsulanJadwalScreen({super.key});

  @override
  State<UsulanJadwalScreen> createState() => _UsulanJadwalScreenState();
}

class _UsulanJadwalScreenState extends State<UsulanJadwalScreen> {
  int _v = 0;
  bool get _tutor => Sesi.instance.peran == 'Tutor';

  Future<void> _ajukan() async {
    final ok = await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => const _FormUsulan()));
    if (ok == true && mounted) setState(() => _v++);
  }

  Future<void> _putus(Map<String, dynamic> u, bool setuju) async {
    final cat = await mintaTeks(context, setuju ? 'Setujui usulan?' : 'Tolak usulan?', label: 'Catatan (opsional)');
    if (cat == null || !mounted) return;
    final r = await jalankan(context, () => Api.instance('waStafUsulanPutus', [_t, teks(u['id']), setuju, cat]), teksProses: setuju ? 'Menyetujui & membuat jadwal...' : 'Menolak...');
    if (r.ok && mounted) setState(() => _v++);
  }

  @override
  Widget build(BuildContext context) {
    return Muatan<Map<String, dynamic>>(
      key: ValueKey(_v),
      muat: () async => peta(await Api.instance('waStafUsulanDaftar', [_t])),
      bangun: (context, d, _) {
        final us = daftar(d['usulan']).map(peta).toList();
        final boleh = d['bolehPutus'] == true;
        return Stack(children: [
          ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 100), children: [
            if (us.isEmpty) Kosong(pesan: _tutor ? 'Belum ada usulan. Ketuk "Usulkan jadwal".' : 'Belum ada usulan jadwal dari tutor.', ikon: Icons.edit_calendar_rounded),
            for (final u in us)
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [
                      Expanded(child: Text('${teks(u['namaMapel'])} · ${teks(u['namaRombel'])}', style: const TextStyle(fontWeight: FontWeight.w800))),
                      Lencana(teks(u['status']), warna: warnaStatusHadir(context, teks(u['status']))),
                    ]),
                    Text('${teks(u['hari'])} · ${teks(u['slot'])}${_tutor ? '' : ' · ${teks(u['namaTutor'])}'}'),
                    if (teks(u['catatan']).isNotEmpty) Text(teks(u['catatan']), style: const TextStyle(fontSize: 12.5)),
                    Text('Diajukan ${teks(u['diajukan'])}${teks(u['diputusOleh']).isNotEmpty ? ' · diputus ${teks(u['diputusOleh'])}' : ''}', style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.onSurfaceVariant)),
                    if (boleh && teks(u['status']) == 'Menunggu')
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Wrap(spacing: 8, children: [
                          FilledButton.tonal(onPressed: () => _putus(u, true), child: const Text('Setujui')),
                          OutlinedButton(onPressed: () => _putus(u, false), child: const Text('Tolak')),
                        ]),
                      ),
                  ]),
                ),
              ),
          ]),
          if (_tutor)
            Positioned(right: 16, bottom: 16, child: FloatingActionButton.extended(heroTag: 'usulJadwal', onPressed: _ajukan, icon: const Icon(Icons.add_rounded), label: const Text('Usulkan jadwal'))),
        ]);
      },
    );
  }
}

class _FormUsulan extends StatefulWidget {
  const _FormUsulan();

  @override
  State<_FormUsulan> createState() => _FormUsulanState();
}

class _FormUsulanState extends State<_FormUsulan> {
  String? _kelas;
  String _hari = 'Senin';
  String? _slot;
  final _catatan = TextEditingController();

  @override
  void dispose() {
    _catatan.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Usulkan jadwal')),
      body: Muatan<Map<String, dynamic>>(
        muat: () async => peta(await Api.instance('waStafPemetaanDaftar', [_t])),
        bangun: (context, d, _) {
          final kelas = unikKelas(daftar(d['kelas']).map(peta));
          final slot = daftar(peta(d['aturan'])['slot']).map(peta).toList();
          _slot ??= slot.isEmpty ? null : teks(slot.first['id']);
          if (kelas.isEmpty) return const Kosong(pesan: 'Anda belum mengampu kelas apa pun.');
          return ListView(padding: const EdgeInsets.all(16), children: [
            DropdownButtonFormField<String>(
              isExpanded: true,
              initialValue: _kelas,
              decoration: const InputDecoration(labelText: 'Rombel · Mapel'),
              items: [for (final k in kelas) DropdownMenuItem(value: '${teks(k['idRombel'])}|${teks(k['kodeMapel'])}', child: Text('${teks(k['namaRombel'])} · ${teks(k['namaMapel'])}', overflow: TextOverflow.ellipsis))],
              onChanged: (v) => setState(() => _kelas = v),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              initialValue: _hari,
              decoration: const InputDecoration(labelText: 'Hari'),
              items: [for (final h in hariMinggu) DropdownMenuItem(value: h, child: Text(h))],
              onChanged: (v) => setState(() => _hari = v ?? _hari),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              initialValue: _slot,
              decoration: const InputDecoration(labelText: 'Slot sesi'),
              items: [for (final s in slot) DropdownMenuItem(value: teks(s['id']), child: Text('${teks(s['nama'])} (${teks(s['mulai'])}–${teks(s['selesai'])})'))],
              onChanged: (v) => setState(() => _slot = v),
            ),
            const SizedBox(height: 12),
            TextField(controller: _catatan, decoration: const InputDecoration(labelText: 'Catatan untuk Kepala Sekolah (opsional)')),
            const SizedBox(height: 20),
            FilledButton(
              style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
              onPressed: () async {
                if (_kelas == null || _slot == null) return kabar(context, 'Pilih kelas dan slot.', galat: true);
                final p = _kelas!.split('|');
                final r = await jalankan(context, () => Api.instance('waStafUsulanAjukan', [_t, {'idRombel': p[0], 'kodeMapel': p[1], 'hari': _hari, 'slot': _slot, 'catatan': _catatan.text}]), teksProses: 'Mengirim usulan...');
                if (r.ok && context.mounted) {
                  kabar(context, 'Usulan terkirim ke Kepala Sekolah.');
                  Navigator.pop(context, true);
                }
              },
              child: const Text('Kirim usulan'),
            ),
          ]);
        },
      ),
    );
  }
}

/// Admin: slot sesi dan aturan absen sesuai jadwal.
class AturJadwalScreen extends StatefulWidget {
  const AturJadwalScreen({super.key});

  @override
  State<AturJadwalScreen> createState() => _AturJadwalScreenState();
}

class _AturJadwalScreenState extends State<AturJadwalScreen> {
  List<Map<String, TextEditingController>>? _slot;
  bool _wajib = true;
  String? _galat;

  @override
  void initState() {
    super.initState();
    _muat();
  }

  Future<void> _muat() async {
    try {
      final d = peta(await Api.instance('waStafJadwalAturan', [_t]));
      final a = peta(d['aturan']);
      if (!mounted) return;
      setState(() {
        _wajib = a['wajibJadwal'] != false;
        _slot = daftar(a['slot']).map(peta).map((s) => {
              'id': TextEditingController(text: teks(s['id'])),
              'nama': TextEditingController(text: teks(s['nama'])),
              'mulai': TextEditingController(text: teks(s['mulai'])),
              'selesai': TextEditingController(text: teks(s['selesai'])),
            }).toList();
      });
    } on ApiException catch (e) {
      if (mounted) setState(() => _galat = e.ramah);
    }
  }

  Future<void> _simpan() async {
    final r = await jalankan(context, () => Api.instance('waAdminJadwalAturanSimpan', [
          _t,
          {
            'wajibJadwal': _wajib,
            'slot': [for (final s in _slot!) {'id': s['id']!.text, 'nama': s['nama']!.text, 'mulai': s['mulai']!.text, 'selesai': s['selesai']!.text}],
          }
        ]), teksProses: 'Menyimpan...');
    if (r.ok && mounted) { kabar(context, 'Pengaturan jadwal tersimpan.'); _muat(); }
  }

  @override
  Widget build(BuildContext context) {
    if (_galat != null) return PesanGalat(pesan: _galat!, ulangi: _muat);
    final slot = _slot;
    if (slot == null) return const Center(child: CircularProgressIndicator());
    return ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 32), children: [
      const JudulBagian('Slot sesi tatap muka'),
      for (var i = 0; i < slot.length; i++)
        Card(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
            child: Row(children: [
              Expanded(flex: 3, child: TextField(controller: slot[i]['nama'], decoration: const InputDecoration(labelText: 'Nama', isDense: true))),
              const SizedBox(width: 6),
              Expanded(flex: 2, child: TextField(controller: slot[i]['mulai'], decoration: const InputDecoration(labelText: 'Mulai', hintText: '13:00', isDense: true))),
              const SizedBox(width: 6),
              Expanded(flex: 2, child: TextField(controller: slot[i]['selesai'], decoration: const InputDecoration(labelText: 'Selesai', hintText: '14:30', isDense: true))),
              IconButton(onPressed: slot.length <= 1 ? null : () => setState(() => slot.removeAt(i)), icon: const Icon(Icons.delete_outline_rounded)),
            ]),
          ),
        ),
      Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(
          onPressed: () => setState(() => slot.add({
                'id': TextEditingController(text: 'S${slot.length + 1}'),
                'nama': TextEditingController(text: 'Sesi ${slot.length + 1}'),
                'mulai': TextEditingController(),
                'selesai': TextEditingController(),
              })),
          icon: const Icon(Icons.add_rounded),
          label: const Text('Tambah slot'),
        ),
      ),
      const JudulBagian('Absensi tutor'),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        value: _wajib,
        onChanged: (v) => setState(() => _wajib = v),
        title: const Text('Absen tutor hanya untuk kelas yang terjadwal hari itu'),
        subtitle: const Text('Di luar jadwal tetap bisa, tetapi wajib mengisi alasan dan ditandai di laporan.'),
      ),
      const SizedBox(height: 16),
      FilledButton(style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)), onPressed: _simpan, child: const Text('Simpan')),
    ]);
  }
}
