import 'dart:convert';

import 'package:flutter/material.dart';

import '../absensi/umum.dart' show mintaTeks, tglIndo;
import '../api.dart';
import '../session.dart';
import '../widgets.dart';

String? get _t => Sesi.instance.token;

Color warnaKewajiban(String s) => switch (s) {
      'Hadir' || 'Selesai' || 'Disetujui' => Colors.green,
      'Berjalan' || 'Masa penilaian' || 'Hari ini' => Colors.blue,
      'Menunggu' || 'Sebagian' => Colors.orange,
      'Tidak hadir' || 'Tidak terlaksana' || 'Ditolak' => Colors.red,
      _ => Colors.grey,
    };

/// Penjelasan satu kelas pada satu sesi; kosong bila tidak ada yang kurang.
String kurangKelas(Map<String, dynamic> k) {
  final a = <String>[
    if (angka(k['proses']) > 0) '${angka(k['proses'])} belum diproses',
    if (angka(k['belum']) > 0) '${angka(k['belum'])} tidak diproses sampai lewat batas',
    if (angka(k['telat']) > 0) '${angka(k['telat'])} dinilai lewat batas',
    if (angka(k['lain']) > 0) '${angka(k['lain'])} dinilai akun lain',
    if (angka(k['jawaban']) == 0 && k['selesai'] != true) 'tidak ada jawaban, sesi belum dibuka',
  ];
  return a.join(', ');
}

/// Hitungan yang ditampilkan di daftar tutor: sesi selesai dan TTM dihadiri dari yang sudah lewat.
({int sesi, int sesiSemua, int ttm, int ttmSemua}) ringkasKewajiban(Map<String, dynamic> t) {
  final s = daftar(t['sesi']).map(peta).where((x) => !const {'Berjalan', 'Masa penilaian'}.contains(teks(x['status']))).toList();
  final m = daftar(t['ttm']).map(peta).where((x) => !const {'Mendatang', 'Hari ini'}.contains(teks(x['status']))).toList();
  return (sesi: s.where((x) => x['status'] == 'Selesai').length, sesiSemua: s.length, ttm: m.where((x) => x['status'] == 'Hadir').length, ttmSemua: m.length);
}

/// Menu "Kewajiban Tutor": tutor melihat miliknya, pimpinan melihat semua tutor.
class KewajibanScreen extends StatelessWidget {
  const KewajibanScreen({super.key});

  @override
  Widget build(BuildContext context) => Sesi.instance.peran == 'Tutor' ? const KewajibanSayaScreen() : const KewajibanTutorScreen();
}

class _BelumBerlaku extends StatelessWidget {
  const _BelumBerlaku();

  @override
  Widget build(BuildContext context) =>
      ListView(children: const [Kosong(pesan: 'Catatan sesi dan tatap muka dimulai pada semester Genap 2026/2027.', ikon: Icons.event_note_rounded)]);
}

/// Rincian sesi dan TTM satu tutor. [onKoreksi] hanya diisi untuk tutor yang bersangkutan.
class RincianKewajiban extends StatelessWidget {
  const RincianKewajiban({super.key, required this.data, this.onKoreksi, this.onTugas});
  final Map<String, dynamic> data;

  /// Hanya untuk Kepala Sekolah: memeriksa koreksi UAS dan nilai rapor.
  final void Function(Map<String, dynamic> tugas)? onTugas;
  final void Function(Map<String, dynamic> isi, String judul)? onKoreksi;

  Widget _koreksi(BuildContext context, Map<String, dynamic> x, Map<String, dynamic> isi, String judul, bool boleh) {
    final k = peta(x['koreksi']), status = teks(k['status']);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      if (status.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text('Koreksi ${status == 'Menunggu' ? 'menunggu Kepala Sekolah' : status.toLowerCase()}: ${teks(k['alasan'])}${teks(k['catatan']).isEmpty ? '' : '\nCatatan: ${teks(k['catatan'])}'}',
              style: const TextStyle(fontSize: 12.5)),
        ),
      if (boleh && onKoreksi != null && status != 'Menunggu' && status != 'Disetujui')
        TextButton(style: TextButton.styleFrom(padding: EdgeInsets.zero, minimumSize: const Size(48, 36)), onPressed: () => onKoreksi!(isi, judul), child: const Text('Ajukan koreksi')),
    ]);
  }

  Widget _sesi(BuildContext context, Map<String, dynamic> s) {
    final kelas = daftar(s['kelas']).map(peta).toList(), status = teks(s['status']), n = angka(s['n']), proses = angka(s['proses']);
    return ExpansionTile(
      shape: const Border(),
      title: Wrap(spacing: 8, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
        Text('Sesi $n${teks(s['jenis']).isEmpty ? '' : ' · ${teks(s['jenis'])}'}', style: const TextStyle(fontWeight: FontWeight.w700)),
        Lencana(status, warna: warnaKewajiban(status)),
        if (s['coba'] == true) const Lencana('Percobaan', warna: Colors.grey),
      ]),
      subtitle: Text('${tglIndo(teks(s['a']))} – ${tglIndo(teks(s['b']))} · ${angka(s['beres'])} dari ${kelas.length} kelas selesai'
          '${proses > 0 ? '\n$proses belum diproses, batas terdekat ${tglIndo(teks(s['batas']))}' : ''}'),
      childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      expandedCrossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(teks(s['dibuka']).isEmpty ? 'Sesi tidak dibuka dengan tombol Mulai sesi.' : 'Dibuka ${teks(s['dibuka'])}: "${teks(s['pesan'])}"', style: const TextStyle(fontSize: 13)),
        const SizedBox(height: 6),
        for (final k in kelas)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Icon(k['selesai'] == true ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded, size: 18, color: k['selesai'] == true ? Colors.green : Colors.grey),
              const SizedBox(width: 8),
              Expanded(child: Text('${teks(k['kelas'])}: ${kurangKelas(k).isEmpty ? '${angka(k['jawaban'])} jawaban' : kurangKelas(k)}', style: const TextStyle(fontSize: 13))),
            ]),
          ),
        _koreksi(context, s, {'n': n}, 'Sesi $n', const {'Sebagian', 'Tidak terlaksana', 'Masa penilaian'}.contains(status)),
      ],
    );
  }

  Widget _ttm(BuildContext context, Map<String, dynamic> x) {
    final status = teks(x['status']), t = teks(x['t']), cara = teks(x['cara']), jam = teks(x['jam']);
    final ket = [
      if (angka(x['n']) > 0) 'Sesi ${angka(x['n'])}',
      if (cara.isNotEmpty) cara,
      if (jam.isNotEmpty) 'pukul $jam',
      if (teks(x['pengganti']).isNotEmpty) 'diganti ${tglIndo(teks(x['pengganti']))}',
      if (x['ditiadakan'] == true) 'jadwal ditiadakan, tetap dihitung hadir',
      if (teks(x['catatan']).isNotEmpty) 'absensi manual ditolak: ${teks(x['catatan'])}',
    ].join(' · ');
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: Text(tglIndo(t), style: const TextStyle(fontWeight: FontWeight.w700))),
          Lencana(status, warna: warnaKewajiban(status)),
        ]),
        if (ket.isNotEmpty) Text(ket, style: const TextStyle(fontSize: 12.5)),
        _koreksi(context, x, {'tanggal': t}, 'TTM ${tglIndo(t)}', status == 'Tidak hadir'),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final sesi = daftar(data['sesi']).map(peta).toList().reversed.toList(), ttm = daftar(data['ttm']).map(peta).toList(), tugas = daftar(data['tugas']).map(peta).toList();
    final lewat = ttm.where((x) => teks(x['status']) != 'Mendatang').toList().reversed.toList(), depan = ttm.where((x) => teks(x['status']) == 'Mendatang').toList();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const JudulBagian('Sesi'),
      Card(child: sesi.isEmpty ? const Padding(padding: EdgeInsets.all(16), child: Text('Belum ada sesi yang dimulai.')) : Column(children: [for (final s in sesi) _sesi(context, s)])),
      if (tugas.isNotEmpty) ...[
        const JudulBagian('Tugas minggu UAS'),
        Card(
          child: Column(children: [
            for (final t in tugas)
              ListTile(
                title: Text(teks(t['nama']), style: const TextStyle(fontWeight: FontWeight.w700)),
                subtitle: Text(t['diperiksa'] != true
                    ? 'Belum diperiksa Kepala Sekolah'
                    : (daftar(t['belum']).isEmpty ? 'Selesai' : 'Belum selesai: ${daftar(t['belum']).map(teks).join(', ')}${teks(t['catatan']).isEmpty ? '' : '\n${teks(t['catatan'])}'}')),
                trailing: onTugas == null ? null : TextButton(onPressed: () => onTugas!(t), child: Text(t['diperiksa'] == true ? 'Ubah' : 'Periksa')),
              ),
          ]),
        ),
      ],
      const JudulBagian('Tatap muka (TTM)'),
      Card(
        child: Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (ttm.isEmpty) const Padding(padding: EdgeInsets.fromLTRB(16, 16, 16, 8), child: Text('Tidak ada jadwal tatap muka.')),
            for (final x in lewat) _ttm(context, x),
            if (depan.isNotEmpty)
              ExpansionTile(shape: const Border(), title: Text('${depan.length} TTM berikutnya'), subtitle: Text('Terdekat ${tglIndo(teks(depan.first['t']))}'), children: [for (final x in depan) _ttm(context, x)]),
          ]),
        ),
      ),
    ]);
  }
}

// ───────────────────────── tutor ─────────────────────────

class KewajibanSayaScreen extends StatefulWidget {
  const KewajibanSayaScreen({super.key});

  @override
  State<KewajibanSayaScreen> createState() => _KewajibanSayaScreenState();
}

class _KewajibanSayaScreenState extends State<KewajibanSayaScreen> {
  int _v = 0;

  Future<void> _koreksi(Map<String, dynamic> isi, String judul) async {
    final al = await mintaTeks(context, 'Koreksi $judul', label: 'Apa yang keliru dan buktinya');
    if (al == null || al.trim().isEmpty || !mounted) return;
    final r = await jalankan(context, () async => peta(await Api.instance('waStafKewajibanKoreksiAjukan', [_t, {...isi, 'alasan': al.trim()}], const Duration(minutes: 3))), teksProses: 'Mengirim koreksi...');
    if (!mounted || !r.ok) return;
    kabar(context, 'Koreksi terkirim ke Kepala Sekolah. Anda diberi tahu setelah diputuskan.');
    setState(() => _v++);
  }

  @override
  Widget build(BuildContext context) => Muatan<Map<String, dynamic>>(
        key: ValueKey(_v),
        muat: () async => peta(await Api.instance('waStafKewajibanSaya', [_t], const Duration(minutes: 3))),
        bangun: (context, d, segarkan) => RefreshIndicator(
          onRefresh: () {
            KartuMulaiSesi.segar.value++;
            return segarkan();
          },
          child: d['berlaku'] != true
              ? const _BelumBerlaku()
              : ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 32), children: [
                  KartuMulaiSesi(selaluTampil: true, onBerubah: segarkan),
                  if (peta(d['saya']).isEmpty) const Kosong(pesan: 'Anda belum mengampu kelas pada semester ini.') else RincianKewajiban(data: peta(d['saya']), onKoreksi: _koreksi),
                  const Padding(
                    padding: EdgeInsets.fromLTRB(4, 14, 4, 0),
                    child: Text('Jawaban diskusi dan pengajuan ujian dihitung bila Anda sendiri yang memprosesnya, paling lambat 7 hari setelah sesi berakhir. Jawaban yang dikirim setelah sesi berakhir: 7 hari sejak dikirim.',
                        style: TextStyle(fontSize: 12.5)),
                  ),
                ]),
        ),
      );
}

/// Kartu di beranda tutor: tombol Mulai sesi minggu ini dan absensi tatap muka hari ini. Kosong bila tidak ada keduanya.
class KartuMulaiSesi extends StatefulWidget {
  const KartuMulaiSesi({super.key, this.selaluTampil = false, this.onBerubah});

  /// Tetap menampilkan sesi yang sudah dibuka (di layar Kewajiban Tutor).
  final bool selaluTampil;
  final VoidCallback? onBerubah;

  /// Dinaikkan saat layar ditarik untuk menyegarkan.
  static final segar = ValueNotifier<int>(0);

  @override
  State<KartuMulaiSesi> createState() => _KartuMulaiSesiState();
}

class _KartuMulaiSesiState extends State<KartuMulaiSesi> {
  Map<String, dynamic> _d = {};

  @override
  void initState() {
    super.initState();
    KartuMulaiSesi.segar.addListener(_muat);
    _muat();
  }

  @override
  void dispose() {
    KartuMulaiSesi.segar.removeListener(_muat);
    super.dispose();
  }

  Future<void> _muat() async {
    try {
      final r = peta(await Api.instance('waStafKewajibanInfo', [_t]));
      if (mounted) setState(() => _d = r);
    } on ApiException {
      // kartu beranda: tidak menampilkan galat, layar Kewajiban Tutor menampilkannya
    }
  }

  Future<void> _mulai(Map<String, dynamic> s) async {
    final n = angka(s['n']);
    final pesan = await showDialog<String>(context: context, builder: (_) => PesanPembuka(sesi: n, kelas: angka(s['kelas'])));
    if (pesan == null || !mounted) return;
    final r = await jalankan(context, () async => peta(await Api.instance('waStafKewajibanMulaiSimpan', [_t, {'n': n, 'pesan': pesan}], const Duration(minutes: 2))), teksProses: 'Membuka sesi...');
    if (!mounted || !r.ok || r.data == null) return;
    setState(() => _d = r.data!);
    kabar(context, 'Sesi $n dibuka. Pesan Anda terkirim ke siswa.');
    widget.onBerubah?.call();
  }

  @override
  Widget build(BuildContext context) {
    final s = peta(_d['sesi']), m = peta(_d['ttm']), dibuka = teks(s['dibuka']).isNotEmpty, tampilSesi = s.isNotEmpty && (!dibuka || widget.selaluTampil);
    if (!tampilSesi && m.isEmpty) return const SizedBox.shrink();
    final kelas = daftar(m['kelas']).map(peta).map((k) => '${teks(k['jam'])} ${teks(k['mapel'])} ${teks(k['rombel'])}').join('\n');
    return Card(
      margin: const EdgeInsets.only(bottom: 14),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (tampilSesi) ...[
            Text('Sesi ${angka(s['n'])}${teks(s['jenis']).isEmpty ? '' : ' · ${teks(s['jenis'])}'}', style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
            Text('${tglIndo(teks(s['a']))} – ${tglIndo(teks(s['b']))}'),
            const SizedBox(height: 8),
            if (dibuka)
              Row(children: [const Icon(Icons.check_circle_rounded, color: Colors.green, size: 20), const SizedBox(width: 8), Expanded(child: Text('Anda membuka sesi ini ${teks(s['dibuka'])}.'))])
            else ...[
              Text('Buka sesi sekali untuk ${angka(s['kelas'])} kelas Anda, sebelum ${tglIndo(teks(s['b']))} berakhir.'),
              const SizedBox(height: 10),
              FilledButton.icon(style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)), onPressed: () => _mulai(s), icon: const Icon(Icons.play_arrow_rounded), label: const Text('Mulai sesi')),
            ],
          ],
          if (tampilSesi && m.isNotEmpty) const Divider(height: 26),
          if (m.isNotEmpty) ...[
            Row(children: [
              const Expanded(child: Text('Tatap muka hari ini', style: TextStyle(fontWeight: FontWeight.w800))),
              Lencana(m['hadir'] == true ? 'Hadir${teks(m['jam']).isEmpty ? '' : ' ${teks(m['jam'])}'}' : (m['menunggu'] == true ? 'Menunggu Kepala Sekolah' : 'Belum diabsen'),
                  warna: m['hadir'] == true ? Colors.green : (m['menunggu'] == true ? Colors.orange : Colors.grey)),
            ]),
            if (kelas.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 4), child: Text(kelas)),
            if (m['hadir'] != true && m['menunggu'] != true) const Padding(padding: EdgeInsets.only(top: 6), child: Text('Tunjukkan kartu QR Anda ke Kepala Sekolah. Cukup sekali untuk semua kelas hari ini.', style: TextStyle(fontSize: 12.5))),
          ],
        ]),
      ),
    );
  }
}

class PesanPembuka extends StatefulWidget {
  const PesanPembuka({super.key, required this.sesi, required this.kelas});
  final int sesi, kelas;

  @override
  State<PesanPembuka> createState() => _PesanPembukaState();
}

class _PesanPembukaState extends State<PesanPembuka> {
  final _c = TextEditingController();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final sah = _c.text.trim().length >= 20;
    return AlertDialog(
      title: Text('Mulai Sesi ${widget.sesi}'),
      content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('Pesan ini dikirim ke siswa di ${widget.kelas} kelas Anda.'),
        const SizedBox(height: 12),
        TextField(
          controller: _c,
          autofocus: true,
          minLines: 3,
          maxLines: 6,
          maxLength: 500,
          textCapitalization: TextCapitalization.sentences,
          decoration: InputDecoration(labelText: 'Pesan pembuka', hintText: 'Apa yang dipelajari dan dikerjakan minggu ini', border: const OutlineInputBorder(), helperText: sah ? null : 'Minimal 20 huruf'),
          onChanged: (_) => setState(() {}),
        ),
      ]),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Batal')),
        FilledButton(onPressed: sah ? () => Navigator.pop(context, _c.text.trim()) : null, child: const Text('Mulai sesi')),
      ],
    );
  }
}

// ───────────────────────── Kepala Sekolah, Admin, Ketua Yayasan ─────────────────────────

class KewajibanTutorScreen extends StatefulWidget {
  const KewajibanTutorScreen({super.key});

  @override
  State<KewajibanTutorScreen> createState() => _KewajibanTutorScreenState();
}

class _KewajibanTutorScreenState extends State<KewajibanTutorScreen> {
  int _v = 0;

  Future<void> _putus(Map<String, dynamic> x, bool setuju) async {
    var catatan = '';
    if (!setuju) {
      final c = await mintaTeks(context, 'Tolak pengajuan ${teks(x['nama'])}', label: 'Alasan penolakan');
      if (c == null || c.trim().isEmpty || !mounted) return;
      catatan = c.trim();
    }
    final r = await jalankan(context, () async => peta(await Api.instance('waStafKewajibanPutus', [_t, {'id': teks(x['id']), 'setuju': setuju, 'catatan': catatan}], const Duration(minutes: 3))), teksProses: 'Menyimpan...');
    if (!mounted) return;
    if (r.ok) kabar(context, setuju ? 'Disetujui. ${teks(x['nama'])} diberi tahu.' : 'Ditolak. ${teks(x['nama'])} diberi tahu.');
    setState(() => _v++);
  }

  Future<void> _tugas(BuildContext layar, Map<String, dynamic> t, Map<String, dynamic> x) async {
    final sesi = daftar(t['sesi']).map(peta).toList(), kelas = sesi.isEmpty ? <String>[] : daftar(sesi.first['kelas']).map((k) => teks(peta(k)['kelas'])).toList();
    final isi = await showDialog<Map<String, dynamic>>(context: layar, builder: (_) => PeriksaTugas(tugas: x, kelas: kelas));
    if (isi == null || !layar.mounted) return;
    final r = await jalankan(layar, () async => peta(await Api.instance('waStafKewajibanTugasPutus', [_t, {'idTutor': teks(t['id']), 'kode': teks(x['kode']), ...isi}], const Duration(minutes: 3))), teksProses: 'Menyimpan...');
    if (!r.ok || !layar.mounted) return;
    kabar(layar, 'Tersimpan. ${teks(t['nama'])} diberi tahu.');
    Navigator.pop(layar);
    if (mounted) setState(() => _v++);
  }

  Widget _pengajuan(Map<String, dynamic> x, bool putus) {
    final manual = teks(x['jenis']) == 'TTM', ttd = teks(x['ttd']), i = ttd.indexOf('base64,');
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(teks(x['nama']), style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800)),
          Text('${manual ? 'Absensi manual' : 'Koreksi'} ${angka(x['sesi']) > 0 ? 'Sesi ${angka(x['sesi'])}' : 'TTM ${tglIndo(teks(x['tanggal']))}'}'
              '${teks(x['ganti']).isEmpty ? '' : ', pengganti ${tglIndo(teks(x['ganti']))}'}'),
          const SizedBox(height: 6),
          Text(teks(x['alasan'])),
          Text('${manual ? 'Dicatat ${teks(x['oleh'])}' : 'Diajukan'}, ${teks(x['pada'])}', style: const TextStyle(fontSize: 12.5)),
          if (i >= 0)
            Container(
                margin: const EdgeInsets.only(top: 8),
                color: Colors.white,
                child: Image.memory(base64Decode(ttd.substring(i + 7)), height: 90, semanticLabel: 'Tanda tangan ${teks(x['nama'])}', errorBuilder: (_, __, ___) => const SizedBox.shrink())),
          const SizedBox(height: 10),
          if (putus)
            Wrap(spacing: 8, runSpacing: 6, children: [
              FilledButton(onPressed: () => _putus(x, true), child: const Text('Setujui')),
              OutlinedButton(onPressed: () => _putus(x, false), child: const Text('Tolak')),
            ])
          else
            const Text('Menunggu keputusan Kepala Sekolah.'),
        ]),
      ),
    );
  }

  Widget _tutor(BuildContext context, Map<String, dynamic> t, bool putus) {
    final r = ringkasKewajiban(t), sesi = daftar(t['sesi']).map(peta).toList(), jalan = sesi.where((s) => teks(s['status']) == 'Berjalan').toList();
    final proses = sesi.fold<int>(0, (a, s) => a + angka(s['proses']));
    return ListTile(
      title: Text(teks(t['nama']), style: const TextStyle(fontWeight: FontWeight.w700)),
      subtitle: Text([
        'Sesi selesai ${r.sesi} dari ${r.sesiSemua} · TTM ${r.ttm} dari ${r.ttmSemua}',
        if (jalan.isNotEmpty) teks(jalan.first['dibuka']).isEmpty ? 'Sesi ${angka(jalan.first['n'])} belum dibuka' : 'Sesi ${angka(jalan.first['n'])} sudah dibuka',
        if (daftar(t['tugas']).map(peta).any((x) => x['diperiksa'] != true)) 'Tugas UAS belum diperiksa',
        if (proses > 0) '$proses jawaban atau pengajuan belum diproses',
      ].join('\n')),
      trailing: const Icon(Icons.chevron_right_rounded),
      onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
          builder: (c) => Scaffold(appBar: AppBar(title: Text(teks(t['nama']))), body: ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 32), children: [RincianKewajiban(data: t, onTugas: putus ? (x) => _tugas(c, t, x) : null)])))),
    );
  }

  @override
  Widget build(BuildContext context) => Muatan<Map<String, dynamic>>(
        key: ValueKey(_v),
        muat: () async => peta(await Api.instance('waStafKewajibanData', [_t], const Duration(minutes: 3))),
        bangun: (context, d, segarkan) {
          final tunggu = daftar(d['menunggu']).map(peta).toList(), tutor = daftar(d['tutor']).map(peta).toList(), per = peta(d['periode']);
          return RefreshIndicator(
            onRefresh: segarkan,
            child: d['berlaku'] != true && tunggu.isEmpty
                ? const _BelumBerlaku()
                : ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 32), children: [
                    if (tunggu.isNotEmpty) ...[
                      JudulBagian('Perlu diputuskan (${tunggu.length})'),
                      for (final x in tunggu) _pengajuan(x, d['putus'] == true),
                    ],
                    if (d['berlaku'] == true) ...[
                      JudulBagian('Semester ${teks(per['semester'])} ${teks(per['tahun'])}'),
                      if (tutor.isEmpty) const Kosong(pesan: 'Belum ada tutor pengampu pada semester ini.') else Card(child: Column(children: [for (final t in tutor) _tutor(context, t, d['putus'] == true)])),
                    ],
                  ]),
          );
        },
      );
}

/// Kepala Sekolah mencentang kelas yang tugasnya sudah selesai. Hasil: {belum: [...], catatan}.
class PeriksaTugas extends StatefulWidget {
  const PeriksaTugas({super.key, required this.tugas, required this.kelas});
  final Map<String, dynamic> tugas;
  final List<String> kelas;

  @override
  State<PeriksaTugas> createState() => _PeriksaTugasState();
}

class _PeriksaTugasState extends State<PeriksaTugas> {
  late final Set<String> _belum = daftar(widget.tugas['belum']).map(teks).toSet();
  late final _c = TextEditingController(text: teks(widget.tugas['catatan']));

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final sah = _belum.isEmpty || _c.text.trim().length >= 5;
    return AlertDialog(
      title: Text(teks(widget.tugas['nama'])),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const Text('Hapus centang pada kelas yang belum selesai. Honor dipotong menurut jumlah kelas yang belum selesai.'),
            for (final k in widget.kelas)
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                value: !_belum.contains(k),
                onChanged: (v) => setState(() {
                  if (v == true) {
                    _belum.remove(k);
                  } else {
                    _belum.add(k);
                  }
                }),
                title: Text(k),
              ),
            if (_belum.isNotEmpty)
              TextField(controller: _c, maxLength: 300, minLines: 1, maxLines: 3, onChanged: (_) => setState(() {}), decoration: const InputDecoration(labelText: 'Apa yang belum selesai')),
          ]),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Batal')),
        FilledButton(onPressed: sah ? () => Navigator.pop(context, {'belum': _belum.toList(), 'catatan': _belum.isEmpty ? '' : _c.text.trim()}) : null, child: const Text('Simpan')),
      ],
    );
  }
}
