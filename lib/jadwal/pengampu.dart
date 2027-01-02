import 'package:flutter/material.dart';

import '../api.dart';
import '../nilai/kesiapan_semester.dart' show tanggalPanjang;
import '../session.dart';
import '../widgets.dart';
import 'ganti_tutor.dart';
import 'jadwal_impor.dart';
import 'jam_tutor.dart';
import 'papan_pengampu.dart';
import 'pengampu_impor.dart';

String? get _t => Sesi.instance.token;

/// Bentuk mengampu: online = menilai diskusi & ujian; tatap muka = mengajar di jadwal mingguan.
enum Bentuk {
  online('Online', Icons.cloud_rounded),
  tatap('Tatap muka', Icons.groups_rounded),
  keduanya('Keduanya', Icons.done_all_rounded);

  const Bentuk(this.label, this.ikon);
  final String label;
  final IconData ikon;
  bool get adaOnline => this != Bentuk.tatap;
  bool get adaTatap => this != Bentuk.online;
}

/// Satu kelas (rombel x mapel) di satu unit: tutor online ([baru]) dan tutor tatap muka ([tatap]).
class BarisAmpuan {
  BarisAmpuan(Map<String, dynamic> k, Map<String, dynamic> u)
      : idRombel = teks(k['idRombel']),
        kodeMapel = teks(k['kodeMapel']),
        mapel = teks(k['namaMapel']),
        rombel = teks(k['namaRombel']),
        unit = teks(u['unit']),
        namaUnit = teks(u['namaUnit']).replaceFirst(RegExp(r'^Unit Belajar\s+', caseSensitive: false), ''),
        siswa = angka(u['siswa']),
        lama = teks(u['lama']),
        baru = teks(u['baru']),
        tatap = teks(u['tatap']),
        jam = u['jam'] == true;
  final String idRombel, kodeMapel, mapel, rombel, unit, namaUnit, lama, baru, tatap;
  final int siswa;

  /// Sudah punya hari & jam di jadwal mingguan.
  final bool jam;
  String get kunci => '$idRombel|$kodeMapel|$unit';
  String get judul => '$mapel · $rombel';
  Map<String, dynamic> isi({String? online, String? tatapMuka}) =>
      {'idRombel': idRombel, 'kodeMapel': kodeMapel, 'unit': unit, if (online != null) 'idTutor': online, if (tatapMuka != null) 'tatap': tatapMuka};

  Bentuk? bentuk(String id) => baru == id ? (tatap == id ? Bentuk.keduanya : Bentuk.online) : (tatap == id ? Bentuk.tatap : null);

  /// Tatap muka dipegang orang lain daripada tutor onlinenya.
  bool get beda => baru.isNotEmpty && tatap.isNotEmpty && baru != tatap;
}

List<BarisAmpuan> barisAmpuan(Map<String, dynamic> d) => [
      for (final k in daftar(d['item']).map(peta))
        for (final u in daftar(k['unit']).map(peta)) BarisAmpuan(k, u),
    ];

/// Perubahan yang dikirim saat pilihan seorang tutor disimpan. Yang dilepas dikosongkan, milik tutor lain tidak disentuh.
List<Map<String, dynamic>> ubahanTutor(List<BarisAmpuan> semua, String id, Map<String, Bentuk> pilih) {
  String? nilai(bool ingin, String kini) => ingin ? (kini == id ? null : id) : (kini == id ? '' : null);
  final out = <Map<String, dynamic>>[];
  for (final b in semua) {
    final p = pilih[b.kunci];
    final on = nilai(p?.adaOnline ?? false, b.baru), tm = nilai(p?.adaTatap ?? false, b.tatap);
    if (on != null || tm != null) out.add(b.isi(online: on, tatapMuka: tm));
  }
  return out;
}

/// Akibat perubahan yang perlu diketahui sebelum disimpan.
List<String> akibatUbahan(List<BarisAmpuan> semua, List<Map<String, dynamic>> ubah, String Function(String id) nama) {
  final m = {for (final b in semua) b.kunci: b};
  final ambil = <String, int>{};
  var henti = 0, pindah = 0;
  for (final x in ubah) {
    final b = m['${x['idRombel']}|${x['kodeMapel']}|${x['unit']}'];
    if (b == null) continue;
    final on = teks(x['idTutor']), tm = teks(x['tatap']);
    final dari = {if (on.isNotEmpty) b.baru, if (tm.isNotEmpty) b.tatap}..remove('');
    for (final id in dari) {
      ambil[id] = (ambil[id] ?? 0) + 1;
    }
    if (b.jam && x.containsKey('tatap')) {
      if (tm.isEmpty) {
        henti++;
      } else {
        pindah++;
      }
    }
  }
  return [
    for (final e in ambil.entries) '${e.value} kelas diambil alih dari ${nama(e.key)}.',
    if (pindah > 0) 'Jadwal mingguan $pindah kelas ikut berganti tutor.',
    if (henti > 0) 'Jadwal mingguan $henti kelas dihentikan karena tatap mukanya dilepas.',
  ];
}

/// Per unit: "Sampiran: Matematika B7, B8; Geografi C10". Lebih dari 3 mapel diringkas menjadi jumlahnya.
String ringkasAmpuan(Iterable<BarisAmpuan> baris) {
  final u = <String, Map<String, List<String>>>{};
  for (final b in baris) {
    u.putIfAbsent(b.namaUnit, () => {}).putIfAbsent(b.mapel, () => []).add(b.rombel);
  }
  return u.entries.map((e) {
    final n = e.value.values.fold<int>(0, (a, l) => a + l.length);
    return '${e.key}: ${e.value.length > 3 ? '${e.value.length} mapel, $n kelas' : e.value.entries.map((m) => '${m.key} ${m.value.join(', ')}').join('; ')}';
  }).join('\n');
}

/// v1.206.0: satu daftar pengampu. Tutor mana, mapel & rombel apa, di unit mana, online dan/atau tatap muka.
/// Setelah semester ditutup, yang dibuka adalah semester berikutnya. Jadwal mingguan mengambil tutornya dari sini.
/// v1.206.1: kapan pengampu yang disiapkan mulai berlaku. [mulai] = tanggal ganti semester di kalender akademik; kosong = belum diisi.
String kapanBerlaku(String mulai) => mulai.isEmpty ? 'begitu semester berganti' : 'mulai ${tanggalPanjang(mulai)}';

class PengampuTab extends StatefulWidget {
  const PengampuTab({super.key});

  @override
  State<PengampuTab> createState() => _PengampuTabState();
}

class _PengampuTabState extends State<PengampuTab> {
  Map<String, dynamic>? _d;
  String _galat = '', _cari = '', _jenis = 'auto';
  bool _perKelas = false, _hanyaKosong = false;

  @override
  void initState() {
    super.initState();
    _muat();
  }

  Future<void> _muat() async {
    final jenis = _jenis;
    try {
      final r = peta(await Api.instance('waStafRencanaPengampu', [_t, {'jenis': jenis}], const Duration(minutes: 2)));
      if (mounted && jenis == _jenis) {
        setState(() {
          _d = r;
          _galat = '';
        });
      }
    } on ApiException catch (e) {
      if (mounted && jenis == _jenis) setState(() => _galat = e.ramah);
    }
  }

  void _ganti(String jenis) {
    setState(() {
      _jenis = jenis;
      _d = null;
      _galat = '';
    });
    _muat();
  }

  bool get _kini => teks(_d?['jenis']) == 'kini';
  String get _periode => '${teks(peta(_d?['periode'])['tahun'])}|${teks(peta(_d?['periode'])['semester'])}';
  String _smt(Object? p) => 'Semester ${teks(peta(p)['semester'])} ${teks(peta(p)['tahun'])}';
  String _nama(String id) => id.isEmpty ? 'belum ada' : teks(peta(_d?['nama'])[id], id);
  List<Map<String, dynamic>> get _tutor => daftar(_d?['tutor']).map(peta).toList();

  Future<void> _simpan(List<Map<String, dynamic>> baris, String pesan) async {
    if (baris.isEmpty) return;
    final r = await jalankan(
        context,
        () async => peta(await Api.instance('waStafRencanaPengampuSimpan', [_t, {'periode': _periode, 'jenis': teks(_d!['jenis']), 'baris': baris}], const Duration(minutes: 3))),
        teksProses: 'Menyimpan pengampu...');
    if (!r.ok || r.data == null || !mounted) return;
    final d = r.data!, j = peta(d['jadwal']), gagal = daftar(j['gagal']).map((e) => teks(e)).toList(), tanpa = daftar(d['tanpaAkun']).map((e) => teks(e)).toList();
    setState(() => _d = d);
    kabar(context, [
      pesan,
      if (angka(j['pindah']) > 0) '${angka(j['pindah'])} jadwal mingguan berganti tutor mulai hari ini.',
      if (angka(j['henti']) > 0) '${angka(j['henti'])} jadwal mingguan dihentikan.',
      if (tanpa.isNotEmpty) 'Belum punya akun Tutor aktif: ${tanpa.join(', ')}.',
    ].join(' '));
    if (gagal.isEmpty) return;
    await showDialog<void>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Jadwal yang bentrok'),
        content: SingleChildScrollView(child: Text('Pengampu sudah disimpan, tetapi jadwal mingguan ini masih atas nama tutor lama karena bentrok. Ubah harinya lewat Hari & jam.\n\n${gagal.map((g) => '• $g').join('\n')}')),
        actions: [FilledButton(onPressed: () => Navigator.pop(c), child: const Text('Mengerti'))],
      ),
    );
  }

  Future<void> _aturTutor(Map<String, dynamic> t) async {
    final semua = barisAmpuan(_d!), id = teks(t['id']);
    final ubah = await Navigator.of(context).push<List<Map<String, dynamic>>>(
        MaterialPageRoute(builder: (_) => _AturTutor(id: id, nama: teks(t['nama']), semester: _smt(_d!['periode']), baris: semua, namaTutor: _nama, ganti: () => _gantiTutor(id))));
    if (ubah == null || !mounted) return;
    await _simpan(ubah, 'Pengampu ${teks(t['nama'])} disimpan.');
    if (mounted) await _isiJam(ubah, id);
  }

  /// v1.208.0: kelas tatap muka yang baru dipetakan dan belum punya jadwal langsung diisi hari & jamnya.
  Future<void> _isiJam(List<Map<String, dynamic>> ubah, [String id = '']) async {
    final kunci = {for (final x in ubah) if (teks(x['tatap']).isNotEmpty && (id.isEmpty || teks(x['tatap']) == id)) '${teks(x['idRombel'])}|${teks(x['kodeMapel'])}|${teks(x['unit'])}'};
    if (barisAmpuan(_d!).any((b) => b.tatap.isNotEmpty && !b.jam && kunci.contains(b.kunci))) await _jam(id);
  }

  Future<void> _papan() async {
    final ubah = await Navigator.of(context).push<List<Map<String, dynamic>>>(
        MaterialPageRoute(builder: (_) => PapanPengampuScreen(semester: _smt(_d!['periode']), baris: barisAmpuan(_d!), tutor: _tutor, namaTutor: _nama)));
    if (ubah == null || !mounted) return;
    await _simpan(ubah, '${ubah.length} kelas disimpan.');
    if (mounted) await _isiJam(ubah);
  }

  Future<void> _jam([String id = '']) async {
    await Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) => JamTutorScreen(idTutor: id, nama: id.isEmpty ? '' : _nama(id), lanjut: !_kini)));
    if (mounted) await _muat();
  }

  Future<void> _gantiTutor([String dari = '']) async {
    final ok = await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => GantiTutorScreen(dari: dari)));
    if (ok == true && mounted) await _muat();
  }

  Future<void> _aturKelas(BarisAmpuan b) async {
    var bentuk = b.baru.isNotEmpty && b.baru == b.tatap ? Bentuk.keduanya : Bentuk.online;
    final id = await showDialog<String>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, atur) => SimpleDialog(title: Text('${b.judul} · ${b.namaUnit}', style: const TextStyle(fontSize: 17)), children: [
          Padding(padding: const EdgeInsets.fromLTRB(16, 0, 16, 8), child: _PilihBentuk(nilai: bentuk, ganti: (x) => atur(() => bentuk = x))),
          SimpleDialogOption(onPressed: () => Navigator.pop(c, ''), child: const Text('Kosongkan')),
          for (final t in _tutor)
            SimpleDialogOption(
                onPressed: () => Navigator.pop(c, teks(t['id'])),
                child: Text('${teks(t['nama'])}${[if (b.baru == teks(t['id'])) 'online', if (b.tatap == teks(t['id'])) 'tatap muka', if (b.lama == teks(t['id'])) 'semester lalu'].map((x) => ' · $x').join()}')),
        ]),
      ),
    );
    if (id == null || !mounted) return;
    final isi = b.isi(online: bentuk.adaOnline && id != b.baru ? id : null, tatapMuka: bentuk.adaTatap && id != b.tatap ? id : null);
    if (isi.length == 3) return;
    await _simpan([isi], 'Pengampu ${b.judul} disimpan.');
    if (mounted && id.isNotEmpty) await _isiJam([isi], id);
  }

  Future<void> _semesterLalu(List<BarisAmpuan> isi) async {
    final ok = await konfirmasi(context, 'Pakai pengampu semester lalu?', '${isi.length} kelas yang masih kosong diisi dengan tutor ${_smt(_d!['asal'])}. Yang sudah dipetakan tidak berubah.', ya: 'Isi');
    if (!ok || !mounted) return;
    await _simpan([for (final b in isi) b.isi(online: b.lama)], '${isi.length} kelas diisi.');
  }

  Future<void> _samakan(List<BarisAmpuan> beda) async {
    final ok = await konfirmasi(context, 'Samakan tutor tatap muka?',
        '${beda.length} kelas: tutor tatap mukanya menjadi sama dengan tutor onlinenya. ${_kini ? 'Jadwal mingguannya berganti tutor mulai hari ini; absensi dan honor yang sudah tercatat tidak berubah.' : 'Jadwal mingguannya berganti tutor ${kapanBerlaku(teks(_d!['mulai']))}.'}',
        ya: 'Samakan');
    if (!ok || !mounted) return;
    await _simpan([for (final b in beda) b.isi(tatapMuka: b.baru)], '${beda.length} kelas disamakan.');
  }

  Future<void> _tetapkan() async {
    final kosong = angka(_d!['kosong']), langsung = _d!['langsung'] == true;
    final ok = await konfirmasi(
        context,
        'Tetapkan pengampu ${_smt(_d!['periode'])}?',
        '${kosong > 0 ? '$kosong kelas belum punya tutor online. Diskusi dan ujian siswanya belum ada yang menilai sampai diisi.\n\n' : ''}'
            '${langsung ? 'Pengampu baru berlaku dalam beberapa menit dan menggantikan pengampu semester lalu.' : 'Pengampu sekarang tetap bertugas sampai semester berganti. Pengampu baru berlaku otomatis ${kapanBerlaku(teks(_d!['mulai']))}.'}',
        ya: 'Tetapkan');
    if (!ok || !mounted) return;
    final r = await jalankan(context, () async => peta(await Api.instance('waStafRencanaPengampuTetapkan', [_t, {'periode': _periode, 'kosong': kosong}], const Duration(minutes: 3))),
        teksProses: 'Menetapkan pengampu...');
    if (r.ok && r.data != null && mounted) setState(() => _d = r.data);
  }

  Widget _kepala(ColorScheme cs, List<BarisAmpuan> semua) {
    final d = _d!, tetap = peta(d['tetap']), total = angka(d['total']), isi = total - angka(d['kosong']), galat = teks(d['galat']);
    final ubah = d['ubah'] == true, pilihan = daftar(d['pilihan']).map(peta).toList(), beda = semua.where((b) => b.beda).toList(), tanpaJam = semua.where((b) => b.tatap.isNotEmpty && !b.jam).length;
    final aktif = {for (final t in _tutor) teks(t['id'])};
    final lalu = semua.where((b) => b.baru.isEmpty && b.siswa > 0 && aktif.contains(b.lama)).toList();
    final status = _kini
        ? (d['tutup'] == true ? 'Semester ini sudah ditutup. Perubahan di sini tidak terbawa ke semester berikutnya.' : 'Semester berjalan. Perubahan langsung berlaku.')
        : galat.isNotEmpty
            ? 'Pengampu belum berhasil diberlakukan: $galat'
            : tetap.isEmpty
                ? 'Sedang disiapkan. Belum berlaku sampai ditetapkan.'
                : 'Ditetapkan oleh ${teks(tetap['oleh'])}, ${teks(tetap['pada'])}. ${d['langsung'] == true ? 'Sedang diberlakukan, biasanya selesai dalam beberapa menit.' : 'Berlaku otomatis ${kapanBerlaku(teks(d['mulai']))}. Masih bisa diubah.'}';
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(
              child: pilihan.length < 2
                  ? Text(_smt(d['periode']), style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800))
                  : Wrap(spacing: 6, runSpacing: 4, children: [
                      for (final x in pilihan)
                        ChoiceChip(
                            label: Text(teks(x['nama'])),
                            selected: teks(x['jenis']) == teks(d['jenis']),
                            onSelected: (_) {
                              if (teks(x['jenis']) != teks(d['jenis'])) _ganti(teks(x['jenis']));
                            }),
                    ]),
            ),
            if (ubah)
              PopupMenuButton<String>(
                tooltip: 'Excel',
                onSelected: (v) async {
                  if (v == 'unduh') return unduhTemplatPengampu(context);
                  if (v == 'unduhJam') return unduhTemplatJadwal(context);
                  if (await (v == 'unggah' ? unggahPengampu(context) : unggahJadwal(context)) && mounted) await _muat();
                },
                itemBuilder: (_) => [
                  if (_kini) const PopupMenuItem(value: 'unduh', child: Text('Unduh templat pengampu')),
                  if (_kini) const PopupMenuItem(value: 'unggah', child: Text('Unggah templat pengampu')),
                  const PopupMenuItem(value: 'unduhJam', child: Text('Unduh templat hari & jam')),
                  const PopupMenuItem(value: 'unggahJam', child: Text('Unggah templat hari & jam')),
                ],
              ),
          ]),
          const SizedBox(height: 6),
          Text(status),
          if (!_kini && teks(d['mulai']).isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text('Saat ini masih ${_smt(d['asal'])}. Berganti otomatis pada ${tanggalPanjang(teks(d['mulai']))}.', style: const TextStyle(fontWeight: FontWeight.w700)),
            ),
          const SizedBox(height: 10),
          LinearProgressIndicator(value: total == 0 ? 0 : isi / total),
          const SizedBox(height: 6),
          Text('$isi dari $total kelas per unit sudah ada tutor onlinenya', style: const TextStyle(fontWeight: FontWeight.w700)),
          if (ubah) ...[
            const SizedBox(height: 8),
            Wrap(spacing: 8, runSpacing: 6, children: [
              if (!_kini && (tetap.isEmpty || galat.isNotEmpty))
                FilledButton.icon(onPressed: isi == 0 ? null : _tetapkan, icon: const Icon(Icons.check_circle_rounded, size: 18), label: Text(galat.isEmpty ? 'Tetapkan pengampu' : 'Coba lagi')),
              FilledButton.tonalIcon(onPressed: _papan, icon: const Icon(Icons.pan_tool_alt_rounded, size: 18), label: const Text('Papan seret & lepas')),
              OutlinedButton.icon(onPressed: () => _jam(), icon: const Icon(Icons.schedule_rounded, size: 18), label: const Text('Hari & jam tatap muka')),
              OutlinedButton.icon(onPressed: () => _gantiTutor(), icon: const Icon(Icons.swap_horiz_rounded, size: 18), label: const Text('Ganti tutor')),
              if (lalu.isNotEmpty) OutlinedButton(onPressed: () => _semesterLalu(lalu), child: const Text('Pakai pengampu semester lalu')),
            ]),
          ],
          if (tanpaJam > 0) Padding(padding: const EdgeInsets.only(top: 8), child: Text('$tanpaJam kelas tatap muka belum ada hari & jam.', style: TextStyle(color: cs.error))),
          if (beda.isNotEmpty) ...[
            const Divider(height: 24),
            Text('${beda.length} kelas: tatap muka masih atas nama ${beda.map((b) => _nama(b.tatap)).toSet().join(', ')}, sedangkan tutor onlinenya ${beda.map((b) => _nama(b.baru)).toSet().join(', ')}.',
                style: TextStyle(color: cs.error)),
            if (ubah) Padding(padding: const EdgeInsets.only(top: 6), child: OutlinedButton(onPressed: () => _samakan(beda), child: const Text('Samakan dengan tutor online'))),
          ],
        ]),
      ),
    );
  }

  Widget _kartuTutor(ColorScheme cs, Map<String, dynamic> t, List<BarisAmpuan> semua, bool ubah) {
    final id = teks(t['id']), online = semua.where((b) => b.baru == id).toList(), tatap = semua.where((b) => b.tatap == id).toList();
    final lama = semua.where((b) => b.lama == id).toList();
    final ada = online.isNotEmpty || tatap.isNotEmpty;
    Widget bagian(Bentuk x, List<BarisAmpuan> l) => Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(x.ikon, size: 16, color: cs.primary),
            const SizedBox(width: 6),
            Expanded(child: Text('${x.label} · ${l.length} kelas\n${ringkasAmpuan(l)}')),
          ]),
        );
    return Card(
      child: ListTile(
        leading: Icon(Icons.person_rounded, color: ada ? Colors.green : cs.outline),
        title: Text(teks(t['nama']), style: const TextStyle(fontWeight: FontWeight.w800)),
        subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (online.isNotEmpty) bagian(Bentuk.online, online),
          if (tatap.isNotEmpty) bagian(Bentuk.tatap, tatap),
          if (tatap.isNotEmpty && ubah)
            TextButton.icon(
              onPressed: () => _jam(id),
              icon: const Icon(Icons.schedule_rounded, size: 18),
              label: Text(tatap.any((b) => !b.jam) ? 'Hari & jam (${tatap.where((b) => !b.jam).length} kelas belum)' : 'Hari & jam'),
            ),
          if (!ada) Text(lama.isEmpty ? 'Belum mengampu' : 'Belum dipetakan. Semester lalu:\n${ringkasAmpuan(lama)}'),
        ]),
        trailing: ubah ? const Icon(Icons.chevron_right_rounded) : null,
        onTap: ubah ? () => _aturTutor(t) : null,
      ),
    );
  }

  Widget _kartuKelas(ColorScheme cs, BarisAmpuan b, bool ubah) => Card(
        child: ListTile(
          title: Text('${b.judul} · ${b.namaUnit}', style: const TextStyle(fontWeight: FontWeight.w700)),
          subtitle: Text('Online: ${_nama(b.baru)}\nTatap muka: ${b.tatap.isEmpty ? 'tidak ada' : '${_nama(b.tatap)}${b.jam ? '' : ' (belum ada hari & jam)'}'}\n${b.siswa} siswa'),
          leading: Icon(b.baru.isEmpty ? Icons.person_off_outlined : Icons.check_circle_rounded, color: b.baru.isEmpty ? (b.siswa > 0 ? cs.error : cs.outline) : Colors.green),
          trailing: ubah ? const Icon(Icons.edit_rounded, size: 18) : null,
          onTap: ubah ? () => _aturKelas(b) : null,
        ),
      );

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme, d = _d;
    if (d == null) return _galat.isEmpty ? const Center(child: CircularProgressIndicator()) : PesanGalat(pesan: _galat, ulangi: _muat);
    final semua = barisAmpuan(d), ubah = d['ubah'] == true, q = _cari.toLowerCase();
    final punya = {for (final b in semua) ...[b.lama, b.baru, b.tatap]};
    final cocok = _tutor.where((t) => teks(t['nama']).toLowerCase().contains(q)).toList();
    final tutor = [...cocok.where((t) => punya.contains(teks(t['id']))), ...cocok.where((t) => !punya.contains(teks(t['id'])))];
    final kelas = semua
        .where((b) => (!_hanyaKosong || (b.baru.isEmpty && b.siswa > 0)) && '${b.judul} ${b.namaUnit} ${_nama(b.baru)} ${_nama(b.tatap)}'.toLowerCase().contains(q))
        .toList();
    return RefreshIndicator(
      onRefresh: _muat,
      child: CustomScrollView(slivers: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          sliver: SliverList.list(children: [
            _kepala(cs, semua),
            const SizedBox(height: 8),
            SegmentedButton<bool>(
              segments: const [ButtonSegment(value: false, label: Text('Per tutor')), ButtonSegment(value: true, label: Text('Per kelas'))],
              selected: {_perKelas},
              onSelectionChanged: (s) => setState(() => _perKelas = s.first),
            ),
            const SizedBox(height: 8),
            TextField(
              decoration: InputDecoration(prefixIcon: const Icon(Icons.search_rounded), hintText: _perKelas ? 'Cari mapel, rombel, unit, atau tutor' : 'Cari tutor', isDense: true),
              onChanged: (v) => setState(() => _cari = v.trim()),
            ),
            if (_perKelas)
              Align(
                alignment: Alignment.centerLeft,
                child: FilterChip(label: const Text('Belum ada tutor'), selected: _hanyaKosong, onSelected: (v) => setState(() => _hanyaKosong = v)),
              ),
            const SizedBox(height: 6),
            if (_perKelas ? kelas.isEmpty : tutor.isEmpty) const Kosong(pesan: 'Tidak ada yang cocok.', ikon: Icons.search_off_rounded),
          ]),
        ),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
          sliver: _perKelas
              ? SliverList.builder(itemCount: kelas.length, itemBuilder: (_, i) => _kartuKelas(cs, kelas[i], ubah))
              : SliverList.builder(itemCount: tutor.length, itemBuilder: (_, i) => _kartuTutor(cs, tutor[i], semua, ubah)),
        ),
      ]),
    );
  }
}

class _PilihBentuk extends StatelessWidget {
  const _PilihBentuk({required this.nilai, required this.ganti});
  final Bentuk nilai;
  final ValueChanged<Bentuk> ganti;

  @override
  Widget build(BuildContext context) => Wrap(spacing: 6, runSpacing: 4, children: [
        for (final x in Bentuk.values)
          ChoiceChip(showCheckmark: false, avatar: Icon(x.ikon, size: 16), label: Text(x.label), selected: nilai == x, onSelected: (_) => ganti(x)),
      ]);
}

/// Semua ampuan satu tutor: pilih bentuk, lalu ketuk rombel pada mapel di unitnya.
class _AturTutor extends StatefulWidget {
  const _AturTutor({required this.id, required this.nama, required this.semester, required this.baris, required this.namaTutor, required this.ganti});
  final String id, nama, semester;
  final List<BarisAmpuan> baris;
  final String Function(String id) namaTutor;
  final VoidCallback ganti;

  @override
  State<_AturTutor> createState() => _AturTutorState();
}

class _AturTutorState extends State<_AturTutor> {
  late final Map<String, Bentuk> _pilih = {for (final b in widget.baris) if (b.bentuk(widget.id) != null) b.kunci: b.bentuk(widget.id)!};
  late final Set<String> _unitAwal = {for (final b in widget.baris) if (b.bentuk(widget.id) != null) b.unit};
  Bentuk _bentuk = Bentuk.online;

  /// Semua sudah berbentuk terpilih -> dilepas; selain itu semuanya dijadikan bentuk terpilih.
  void _ketuk(List<BarisAmpuan> l) => setState(() {
        final penuh = l.every((b) => _pilih[b.kunci] == _bentuk);
        for (final b in l) {
          if (penuh) {
            _pilih.remove(b.kunci);
          } else {
            _pilih[b.kunci] = _bentuk;
          }
        }
      });

  Widget _chip(ColorScheme cs, BarisAmpuan b) {
    final p = _pilih[b.kunci];
    final lain = {if (_bentuk.adaOnline) b.baru, if (_bentuk.adaTatap) b.tatap}..removeAll({'', widget.id});
    final pemilik = p == null && lain.isNotEmpty ? widget.namaTutor(lain.first).split(' ').first : '';
    return FilterChip(
      showCheckmark: false,
      avatar: p == null ? null : Icon(p.ikon, size: 16, color: cs.onSecondaryContainer),
      label: Text(pemilik.isEmpty ? b.rombel : '${b.rombel} · $pemilik', style: pemilik.isEmpty ? null : TextStyle(color: cs.onSurfaceVariant)),
      selected: p != null,
      tooltip: p?.label ?? (lain.isEmpty ? 'Belum ada tutor' : 'Sekarang ${lain.map(widget.namaTutor).join(', ')}'),
      onSelected: (_) => _ketuk([b]),
    );
  }

  Widget _kartuUnit(ColorScheme cs, List<BarisAmpuan> l) {
    final mapel = <String, List<BarisAmpuan>>{};
    for (final b in l) {
      mapel.putIfAbsent(b.mapel, () => []).add(b);
    }
    final n = l.where((b) => _pilih.containsKey(b.kunci)).length;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: ExpansionTile(
        initiallyExpanded: _unitAwal.contains(l.first.unit),
        title: Text(l.first.namaUnit, style: const TextStyle(fontWeight: FontWeight.w800)),
        subtitle: Text(n == 0 ? 'Belum ada kelas dipilih' : '$n dari ${l.length} kelas dipilih'),
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        expandedCrossAxisAlignment: CrossAxisAlignment.start,
        children: [
          OutlinedButton(onPressed: () => _ketuk(l), child: Text(l.every((b) => _pilih[b.kunci] == _bentuk) ? 'Lepas semua kelas unit ini' : 'Semua kelas unit ini')),
          for (final m in mapel.entries) ...[
            InkWell(
              onTap: () => _ketuk(m.value),
              child: Padding(
                padding: const EdgeInsets.only(top: 12, bottom: 4),
                child: Row(children: [
                  Expanded(child: Text(m.key, style: const TextStyle(fontWeight: FontWeight.w700))),
                  Text(m.value.every((b) => _pilih[b.kunci] == _bentuk) ? 'Lepas' : 'Semua', style: TextStyle(color: cs.primary, fontWeight: FontWeight.w700, fontSize: 12.5)),
                ]),
              ),
            ),
            Wrap(spacing: 6, runSpacing: 4, children: [for (final b in m.value) _chip(cs, b)]),
          ],
        ],
      ),
    );
  }

  Future<void> _simpan(List<Map<String, dynamic>> ubah) async {
    final akibat = akibatUbahan(widget.baris, ubah, widget.namaTutor);
    if (akibat.isNotEmpty && !await konfirmasi(context, 'Simpan perubahan?', akibat.join('\n\n'), ya: 'Simpan')) return;
    if (mounted) Navigator.pop(context, ubah);
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme, unit = <String, List<BarisAmpuan>>{};
    for (final b in widget.baris) {
      unit.putIfAbsent(b.unit, () => []).add(b);
    }
    final ubah = ubahanTutor(widget.baris, widget.id, _pilih);
    return PopScope(
      canPop: ubah.isEmpty,
      onPopInvokedWithResult: (keluar, _) async {
        if (keluar) return;
        final nav = Navigator.of(context);
        if (await konfirmasi(context, 'Keluar tanpa menyimpan?', '${ubah.length} perubahan belum disimpan.', ya: 'Keluar') && mounted) nav.pop();
      },
      child: Scaffold(
      appBar: AppBar(title: Text(widget.nama), actions: [
        TextButton(
          onPressed: ubah.isNotEmpty
              ? null
              : () {
                  Navigator.pop(context);
                  widget.ganti();
                },
          child: const Text('Ganti tutor'),
        ),
      ]),
      body: Column(children: [
        Container(
          width: double.infinity,
          color: cs.surfaceContainerLowest,
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${widget.semester}. Pilih bentuknya, lalu ketuk rombel yang diampu.'),
            const SizedBox(height: 6),
            _PilihBentuk(nilai: _bentuk, ganti: (x) => setState(() => _bentuk = x)),
          ]),
        ),
        Expanded(child: ListView(padding: const EdgeInsets.fromLTRB(16, 10, 16, 32), children: [for (final l in unit.values) _kartuUnit(cs, l)])),
      ]),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: FilledButton.icon(
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
            onPressed: ubah.isEmpty ? null : () => _simpan(ubah),
            icon: const Icon(Icons.save_rounded),
            label: Text(ubah.isEmpty ? 'Tidak ada perubahan' : 'Simpan ${ubah.length} perubahan'),
          ),
        ),
      ),
      ),
    );
  }
}
