import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../api.dart';
import '../session.dart';
import '../widgets.dart';
import 'kiriman_dapodik.dart';
import 'nilai_dapodik.dart';

String? get _t => Sesi.instance.token;

/// v1.195.0: mapel tiap rombel di TH.E-Course dibandingkan dengan Pembelajaran di Dapodik (server: DapodikMapel.gs).
/// Yang disimpan hanya pasangan mapel, dan nama mapel di Data Induk bila admin menyamakannya.
/// v1.196.0: nilai akhir bisa dikirim ke Dapodik per rombel (nilai_dapodik.dart).
class MapelDapodikScreen extends StatefulWidget {
  const MapelDapodikScreen({super.key});

  @override
  State<MapelDapodikScreen> createState() => _MapelDapodikScreenState();
}

/// Daftar mapel yang perlu diisi di Dapodik, untuk disalin operator.
String daftarMapelKurang(Map<String, dynamic> d) {
  final b = StringBuffer('Mapel yang belum ada di Dapodik\n');
  for (final r in daftar(d['rombel']).map(peta)) {
    if (r['adaDapodik'] != true) {
      b.write('\n${teks(r['nama'])}: rombel belum ada di Dapodik\n');
      continue;
    }
    final kurang = daftar(r['mapel']).map(peta).where((m) => teks(m['status']) == 'belum').map((m) => teks(m['nama'])).toList();
    if (kurang.isNotEmpty) b.write('\n${teks(r['nama'])}: ${kurang.join('; ')}\n');
  }
  return b.toString();
}

class _MapelDapodikScreenState extends State<MapelDapodikScreen> {
  Map<String, dynamic>? _d;
  String? _galat;

  @override
  void initState() {
    super.initState();
    _muat();
  }

  Future<void> _muat() async {
    try {
      final d = peta(await Api.instance('waAdminDapodikMapelBaca', [_t]));
      if (mounted) {
        setState(() {
          _d = d;
          _galat = null;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _galat = e is ApiException ? e.ramah : 'Daftar mapel tidak bisa dimuat.');
    }
  }

  Future<void> _pasang(Map<String, dynamic> r, Map<String, dynamic> m) async {
    final pilihan = teks(m['pilihan']), program = teks(r['program']), rombel = teks(r['nama']), sisa = pilihan == '-' ? <Map<String, dynamic>>[] : daftar(r['sisa']).map(peta).toList();
    final kode = await showDialog<String>(
      context: context,
      builder: (c) => SimpleDialog(
        title: Text('Pasangan ${teks(m['nama'])} di Dapodik'),
        children: [
          if (sisa.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
              child: Text('Pasangan mapel berlaku untuk semua rombel $program dan diingat untuk tarikan berikutnya.', style: const TextStyle(fontSize: 12.5)),
            ),
          for (final s in sisa)
            SimpleDialogOption(onPressed: () => Navigator.pop(c, teks(s['kode'])), child: Text('${teks(s['nama'])} (${teks(s['kode'])})')),
          if (pilihan != '-') SimpleDialogOption(onPressed: () => Navigator.pop(c, '-'), child: Text('Tidak dikirim ke Dapodik (hanya $rombel)')),
          if (pilihan == '-') SimpleDialogOption(onPressed: () => Navigator.pop(c, '+'), child: Text('Kirim lagi untuk $rombel')),
          if (pilihan.isNotEmpty && pilihan != '-') SimpleDialogOption(onPressed: () => Navigator.pop(c, ''), child: const Text('Hapus pilihan, cocokkan otomatis')),
          SimpleDialogOption(onPressed: () => Navigator.pop(c), child: const Text('Batal')),
        ],
      ),
    );
    if (kode == null || !mounted) return;
    // '-' dan '+' hanya untuk rombel ini (v1.198.1); selain itu pasangan satu program
    final h = await jalankan(
        context,
        () async => peta(kode == '-' || kode == '+'
            ? await Api.instance('waAdminDapodikMapelLewati', [_t, teks(r['id']), teks(m['kode']), kode == '-'])
            : await Api.instance('waAdminDapodikMapelPasang', [_t, program, teks(m['kode']), kode])),
        teksProses: 'Menyimpan pasangan...');
    if (h.ok && mounted) setState(() => _d = h.data);
  }

  /// Mapel yang hanya ada di Dapodik mengambil nilai mapel TH.E-Course yang setara; pasangan utama mapel itu tidak berubah.
  Future<void> _setara(Map<String, dynamic> r, String kodeDapodik, String namaDapodik, String sekarang) async {
    final program = teks(r['program']);
    final kode = await showDialog<String>(
      context: context,
      builder: (c) => SimpleDialog(
        title: Text('Ambil nilai untuk $namaDapodik'),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
            child: Text('Pilih mapel TH.E-Course yang setara. Nilai akhirnya juga diisikan ke mapel ini saat nilai dikirim. Berlaku untuk semua rombel $program.',
                style: const TextStyle(fontSize: 12.5)),
          ),
          for (final m in daftar(r['mapel']).map(peta))
            SimpleDialogOption(onPressed: () => Navigator.pop(c, teks(m['kode'])), child: Text('${teks(m['nama'])}${teks(m['kode']) == sekarang ? ' (dipakai sekarang)' : ''}')),
          if (sekarang.isNotEmpty) SimpleDialogOption(onPressed: () => Navigator.pop(c, ''), child: const Text('Jangan ambil nilai')),
          SimpleDialogOption(onPressed: () => Navigator.pop(c), child: const Text('Batal')),
        ],
      ),
    );
    if (kode == null || kode == sekarang || !mounted) return;
    final h = await jalankan(context, () async => peta(await Api.instance('waAdminDapodikMapelSetara', [_t, program, kodeDapodik, kode])), teksProses: 'Menyimpan mapel setara...');
    if (h.ok && mounted) setState(() => _d = h.data);
  }

  /// Pratinjau nama lama -> nama Dapodik. Nama yang akan memutus sambungan ke e-learning hanya ditampilkan.
  Future<void> _samakan(List<Map<String, dynamic>> beda) async {
    final pilih = {for (final x in beda) if (x['aman'] == true) teks(x['kode'])};
    final ya = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, ubah) => AlertDialog(
          title: const Text('Samakan nama mapel'),
          content: SizedBox(
            width: 520,
            child: SingleChildScrollView(
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('Nama di Data Induk diganti dengan nama resmi Dapodik, termasuk di leger dan rapor. Kode mapel, nilai, materi, dan jadwal tidak berubah.'),
                const SizedBox(height: 8),
                for (final x in beda)
                  if (x['aman'] == true)
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      controlAffinity: ListTileControlAffinity.leading,
                      value: pilih.contains(teks(x['kode'])),
                      onChanged: (v) => ubah(() => v == true ? pilih.add(teks(x['kode'])) : pilih.remove(teks(x['kode']))),
                      title: Text(teks(x['namaDapodik'])),
                      subtitle: Text('Sekarang: ${teks(x['nama'])}'),
                    )
                  else
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.link_rounded),
                      title: Text('${teks(x['nama'])} tetap'),
                      subtitle: Text(teks(x['sebab']) == 'program'
                          ? 'Pasangannya berbeda di tiap program: ${teks(x['namaDapodik'])}'
                          : 'Di Dapodik: ${teks(x['namaDapodik'])}. Namanya tidak diganti supaya sambungan ke nilai diskusi dan ujian tidak putus. Pasangannya tetap dipakai.'),
                    ),
              ]),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Batal')),
            FilledButton(onPressed: pilih.isEmpty ? null : () => Navigator.pop(c, true), child: Text('Ganti ${pilih.length} nama')),
          ],
        ),
      ),
    );
    if (ya != true || !mounted) return;
    final h = await jalankan(context, () async => peta(await Api.instance('waAdminDapodikMapelSamakan', [_t, pilih.toList()], const Duration(minutes: 3))), teksProses: 'Mengganti nama mapel...');
    if (!h.ok || !mounted) return;
    setState(() => _d = h.data);
    kabar(context, '${angka(h.data!['disamakan'])} nama mapel disamakan dengan Dapodik.');
  }

  void _acuan(List<Map<String, dynamic>> l) => showDialog<void>(
        context: context,
        builder: (c) => AlertDialog(
          title: Text('Acuan mapel Dapodik (${l.length})'),
          content: SizedBox(
            width: 520,
            child: ListView(shrinkWrap: true, children: [
              const Text('Disusun dari semua rombel yang ditarik, ditambah mapel umum yang sudah dikenal.', style: TextStyle(fontSize: 12.5)),
              for (final x in l) ListTile(dense: true, contentPadding: EdgeInsets.zero, title: Text(teks(x['nama'])), trailing: Text(teks(x['kode']))),
            ]),
          ),
          actions: [FilledButton(onPressed: () => Navigator.pop(c), child: const Text('Tutup'))],
        ),
      );

  Future<void> _periksa(Map<String, dynamic> r) async {
    final h = await jalankan(context, () async => peta(await Api.instance('waAdminDapodikMapelRinci', [_t, teks(r['id'])], const Duration(minutes: 4))),
        teksProses: 'Memeriksa siswa dan nilai ${teks(r['nama'])}...');
    if (!h.ok || !mounted) return;
    final x = h.data!, siswa = daftar(x['siswaMasalah']).map(peta).toList(), kosong = daftar(x['nilaiKosong']).map(peta).toList();
    const tebal = TextStyle(fontWeight: FontWeight.w800);
    await showDialog<void>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('Pemeriksaan ${teks(x['nama'])}'),
        content: SizedBox(
          width: 520,
          child: SingleChildScrollView(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
              Text('${angka(x['siswaCocok'])} dari ${angka(x['siswa'])} siswa cocok dengan Dapodik.'),
              if (siswa.isNotEmpty) ...[
                const SizedBox(height: 12),
                Text('Siswa yang perlu diperiksa (${siswa.length})', style: tebal),
                for (final s in siswa) Text('${teks(s['nama'])}: ${teks(s['sebab'])}'),
              ],
              const SizedBox(height: 12),
              const Text('Nilai akhir yang masih kosong', style: tebal),
              if (teks(x['galatNilai']).isNotEmpty)
                Text('Nilai tidak bisa diperiksa: ${teks(x['galatNilai'])}', style: TextStyle(color: Theme.of(c).colorScheme.error))
              else if (kosong.isEmpty)
                const Text('Tidak ada. Semua siswa sudah punya nilai akhir.'),
              for (final k in kosong)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text('${teks(k['mapel'])}: ${angka(k['jumlah'])} dari ${angka(k['dari'])} siswa'
                      '${angka(k['jumlah']) < angka(k['dari']) ? ' (${daftar(k['nama']).join(', ')})' : ''}'),
                ),
            ]),
          ),
        ),
        actions: [FilledButton(onPressed: () => Navigator.pop(c), child: const Text('Tutup'))],
      ),
    );
  }

  Future<void> _kirimNilai(Map<String, dynamic> r) async {
    await KirimNilaiDapodik.buka(context, r);
    if (mounted) await _muat();
  }

  Widget _barisMapel(Map<String, dynamic> r, Map<String, dynamic> m) {
    final cs = Theme.of(context).colorScheme;
    final st = teks(m['status']), dp = peta(m['dapodik']);
    final bisaPilih = teks(m['pilihan']).isNotEmpty || (r['adaDapodik'] == true && st == 'belum');
    final (IconData ikon, Color warna, String ket) = switch (st) {
      'cocok' => (
          Icons.check_circle_rounded,
          Colors.green.shade700,
          [teks(dp['nama']), if (teks(dp['rombel']).isNotEmpty) 'rombel ${teks(dp['rombel'])}', if (teks(dp['guru']).isNotEmpty) teks(dp['guru']), angka(dp['jam']) > 0 ? '${angka(dp['jam'])} jam' : 'jam masih 0'].join(' · ')
        ),
      'lewati' => (Icons.remove_circle_outline_rounded, cs.outline, 'Tidak dikirim ke Dapodik untuk rombel ini'),
      _ => (
          Icons.error_outline_rounded,
          cs.error,
          teks(m['bentrok']).isNotEmpty ? 'Pasangannya sudah dipakai ${teks(m['bentrok'])}' : 'Belum ada di Pembelajaran rombel ini'
        ),
    };
    return ListTile(
      dense: true,
      leading: Icon(ikon, color: warna),
      title: Text(teks(m['nama'])),
      subtitle: Text(ket),
      trailing: bisaPilih ? TextButton(onPressed: () => _pasang(r, m), child: Text(teks(m['pilihan']).isEmpty ? 'Pilih' : 'Ubah')) : null,
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final d = _d, rombel = daftar(d?['rombel']).map(peta).toList(), lain = daftar(d?['rombelLain']).map(peta).toList();
    final per = peta(d?['periode']), beda = daftar(d?['bedaNama']).map(peta).toList(), acuan = daftar(d?['acuan']).map(peta).toList();
    return Scaffold(
      appBar: AppBar(title: const Text('Mapel vs Dapodik'), actions: [
        if (d?['ada'] == true)
          IconButton(
            tooltip: 'Salin daftar mapel yang kurang',
            onPressed: () {
              Clipboard.setData(ClipboardData(text: daftarMapelKurang(d!)));
              kabar(context, 'Daftar mapel yang belum ada di Dapodik disalin.');
            },
            icon: const Icon(Icons.copy_rounded),
          ),
      ]),
      body: ListView(padding: const EdgeInsets.fromLTRB(12, 12, 12, 32), children: [
        Card(
          color: cs.primaryContainer,
          child: const Padding(
            padding: EdgeInsets.all(14),
            child: Text('Mapel tiap rombel dibandingkan dengan menu Rombongan Belajar > Pembelajaran di Dapodik. '
                'Mapel yang belum ada di sana perlu diisi dulu supaya nilainya punya tempat. Nilai baru ditulis ke Dapodik lewat Kirim nilai, setelah dikonfirmasi di komputer Dapodik.'),
          ),
        ),
        const SizedBox(height: 8),
        KartuKirimanDapodik(onPakai: _muat),
        if (_galat != null) PesanGalat(pesan: _galat!, ulangi: _muat),
        if (d == null && _galat == null) const Padding(padding: EdgeInsets.all(32), child: Center(child: CircularProgressIndicator())),
        if (d != null && d['ada'] != true)
          Padding(
            padding: const EdgeInsets.all(16),
            child: Text(d['adaSiswa'] == true
                ? 'Kiriman terakhir belum memuat mapel. Alat di komputer Dapodik perlu diperbarui: tekan Unduh alat, ekstrak ZIP-nya, klik dua kali Pasang-Alat-Dapodik.cmd, lalu tarik lagi.'
                : 'Belum ada data. Tarik dari Dapodik di komputer sekolah.'),
          ),
        if (d?['ada'] == true) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 8, 8, 4),
            child: Text('Mapel Dapodik ${per.isEmpty ? '' : 'semester ${teks(per['semester'])} ${teks(per['tahun'])}, '}ditarik ${teks(d!['waktu'])}',
                style: TextStyle(color: cs.onSurfaceVariant)),
          ),
          if (teks(d['semesterBeda']).isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 0, 8, 4),
              child: Text('Semester berjalan di TH.E-Course: ${teks(d['semesterBeda'])}. Nilai kosong diperiksa pada semester Dapodik di atas.', style: TextStyle(color: cs.error)),
            ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            child: Wrap(spacing: 8, runSpacing: 4, children: [
              if (beda.isNotEmpty)
                OutlinedButton.icon(onPressed: () => _samakan(beda), icon: const Icon(Icons.drive_file_rename_outline_rounded, size: 18), label: Text('Nama berbeda (${beda.length})')),
              TextButton.icon(onPressed: () => _acuan(acuan), icon: const Icon(Icons.menu_book_outlined, size: 18), label: const Text('Acuan mapel Dapodik')),
            ]),
          ),
          for (final r in rombel)
            Card(
              margin: const EdgeInsets.symmetric(vertical: 4),
              child: ExpansionTile(
                key: PageStorageKey('mapel-dapodik-${teks(r['id'])}'),
                title: Text(teks(r['nama']), style: const TextStyle(fontWeight: FontWeight.w800)),
                subtitle: Text(r['adaDapodik'] != true
                    ? 'Rombel belum ada di Dapodik'
                    : [
                        '${angka(peta(r['jumlah'])['cocok'])} cocok',
                        if (angka(peta(r['jumlah'])['belum']) > 0) '${angka(peta(r['jumlah'])['belum'])} belum ada',
                        if (daftar(r['setara']).isNotEmpty) '${daftar(r['setara']).length} setara',
                        if (angka(peta(r['jumlah'])['lewati']) > 0) '${angka(peta(r['jumlah'])['lewati'])} tidak dikirim',
                      ].join(' · ')),
                children: [
                  for (final m in daftar(r['mapel']).map(peta)) _barisMapel(r, m),
                  if (peta(peta(d['nilaiTerkirim'])[teks(r['id'])]).isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
                      child: Text(ringkasNilaiDapodik(peta(peta(d['nilaiTerkirim'])[teks(r['id'])])), style: TextStyle(color: cs.onSurfaceVariant, fontSize: 12.5)),
                    ),
                  for (final m in daftar(r['setara']).map(peta))
                    ListTile(
                      dense: true,
                      leading: Icon(Icons.link_rounded, color: Colors.green.shade700),
                      title: Text(teks(m['nama'])),
                      subtitle: Text(['Nilai dari ${teks(m['namaSumber'])}', if (teks(peta(m['dapodik'])['rombel']).isNotEmpty) 'rombel ${teks(peta(m['dapodik'])['rombel'])}'].join(' · ')),
                      trailing: TextButton(onPressed: () => _setara(r, teks(peta(m['dapodik'])['kode']), teks(m['nama']), teks(m['sumber'])), child: const Text('Ubah')),
                    ),
                  if (daftar(r['sisa']).isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
                      child: Text('Hanya ada di Dapodik', style: TextStyle(color: cs.onSurfaceVariant, fontSize: 12.5)),
                    ),
                  for (final x in daftar(r['sisa']).map(peta))
                    ListTile(
                      dense: true,
                      leading: Icon(Icons.help_outline_rounded, color: cs.outline),
                      title: Text(teks(x['nama'])),
                      subtitle: const Text('Belum menerima nilai'),
                      trailing: TextButton(onPressed: () => _setara(r, teks(x['kode']), teks(x['nama']), ''), child: const Text('Ambil nilai dari...')),
                    ),
                  Align(
                    alignment: Alignment.centerRight,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                      child: Wrap(spacing: 8, runSpacing: 4, alignment: WrapAlignment.end, children: [
                        OutlinedButton.icon(onPressed: () => _periksa(r), icon: const Icon(Icons.fact_check_outlined, size: 18), label: const Text('Periksa siswa & nilai')),
                        if (KirimNilaiDapodik.bisa && angka(peta(r['jumlah'])['cocok']) > 0)
                          FilledButton.tonalIcon(onPressed: () => _kirimNilai(r), icon: const Icon(Icons.upload_rounded, size: 18), label: const Text('Kirim nilai')),
                      ]),
                    ),
                  ),
                ],
              ),
            ),
          if (lain.isNotEmpty)
            Padding(
              padding: const EdgeInsets.all(8),
              child: Text('Rombel Dapodik lain: ${lain.map((x) => '${teks(x['nama'])} (${teks(x['jenis'], '-')}, ${angka(x['mapel'])} mapel)').join('; ')}',
                  style: TextStyle(color: cs.onSurfaceVariant, fontSize: 12.5)),
            ),
        ],
      ]),
    );
  }
}
