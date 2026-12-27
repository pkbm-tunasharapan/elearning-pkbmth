import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../api.dart';
import '../session.dart';
import '../widgets.dart';
import 'kiriman_dapodik.dart';

String? get _t => Sesi.instance.token;

/// v1.195.0: mapel tiap rombel di TH.E-Course dibandingkan dengan Pembelajaran di Dapodik (server: DapodikMapel.gs).
/// Hanya pasangan mapel yang disimpan. Dapodik, Data Induk, dan nilai tidak diubah.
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
    final pilihan = teks(m['pilihan']), program = teks(r['program']);
    final kode = await showDialog<String>(
      context: context,
      builder: (c) => SimpleDialog(
        title: Text('Pasangan ${teks(m['nama'])} di Dapodik'),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
            child: Text('Berlaku untuk semua rombel $program dan diingat untuk tarikan berikutnya.', style: const TextStyle(fontSize: 12.5)),
          ),
          for (final s in daftar(r['sisa']).map(peta))
            SimpleDialogOption(onPressed: () => Navigator.pop(c, teks(s['kode'])), child: Text('${teks(s['nama'])} (${teks(s['kode'])})')),
          if (pilihan != '-') SimpleDialogOption(onPressed: () => Navigator.pop(c, '-'), child: const Text('Tidak dikirim ke Dapodik')),
          if (pilihan.isNotEmpty) SimpleDialogOption(onPressed: () => Navigator.pop(c, ''), child: const Text('Hapus pilihan, cocokkan otomatis')),
          SimpleDialogOption(onPressed: () => Navigator.pop(c), child: const Text('Batal')),
        ],
      ),
    );
    if (kode == null || !mounted) return;
    final h = await jalankan(context, () async => peta(await Api.instance('waAdminDapodikMapelPasang', [_t, program, teks(m['kode']), kode])), teksProses: 'Menyimpan pasangan...');
    if (h.ok && mounted) setState(() => _d = h.data);
  }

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

  Widget _barisMapel(Map<String, dynamic> r, Map<String, dynamic> m) {
    final cs = Theme.of(context).colorScheme;
    final st = teks(m['status']), dp = peta(m['dapodik']);
    final bisaPilih = teks(m['pilihan']).isNotEmpty || (r['adaDapodik'] == true && st == 'belum');
    final (IconData ikon, Color warna, String ket) = switch (st) {
      'cocok' => (
          Icons.check_circle_rounded,
          Colors.green.shade700,
          [teks(dp['nama']), if (teks(dp['guru']).isNotEmpty) teks(dp['guru']), angka(dp['jam']) > 0 ? '${angka(dp['jam'])} jam' : 'jam masih 0'].join(' · ')
        ),
      'lewati' => (Icons.remove_circle_outline_rounded, cs.outline, 'Tidak dikirim ke Dapodik'),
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
    final per = peta(d?['periode']);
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
                'Mapel yang belum ada di sana perlu diisi dulu supaya nilainya punya tempat. Layar ini tidak mengubah Dapodik maupun nilai.'),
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
                        if (angka(peta(r['jumlah'])['lewati']) > 0) '${angka(peta(r['jumlah'])['lewati'])} tidak dikirim',
                      ].join(' · ')),
                children: [
                  for (final m in daftar(r['mapel']).map(peta)) _barisMapel(r, m),
                  if (daftar(r['sisa']).isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
                      child: Text('Hanya ada di Dapodik: ${daftar(r['sisa']).map((x) => teks(peta(x)['nama'])).join(', ')}', style: TextStyle(color: cs.onSurfaceVariant, fontSize: 12.5)),
                    ),
                  Align(
                    alignment: Alignment.centerRight,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                      child: OutlinedButton.icon(onPressed: () => _periksa(r), icon: const Icon(Icons.fact_check_outlined, size: 18), label: const Text('Periksa siswa & nilai')),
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
