import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';
import 'package:url_launcher/url_launcher.dart';
import '../absensi/umum.dart' show lokasiAkurat;

import '../alarm_ujian.dart';
import '../ingat_ujian.dart';
import '../api.dart';
import '../buku_sumber.dart';
import '../penanda.dart';
import '../theme.dart';
import '../ujian_aman.dart';
import '../ujian/jaga_web_stub.dart' if (dart.library.js_interop) '../ujian/jaga_web_web.dart';
import '../widgets.dart';
import '../ruang.dart';
import '../sesi/isi_sesi.dart';
import '../sesi/sesi_siswa_layar.dart';
import '../sesi/sesi_view.dart' show GerbangSesi, JejakSesi;
import 'bukti_hadir.dart';
import 'pakta_integritas.dart';
import 'sesi_siswa.dart';
import 'tagihan_siswa.dart';

SesiSiswa get _s => SesiSiswa.instance;

String _teksHtml(String s) => s
    .replaceAll(RegExp(r'<br\s*/?>|</p>|</div>|</li>|</h\d>', caseSensitive: false), '\n')
    .replaceAll(RegExp(r'<li[^>]*>', caseSensitive: false), '• ')
    .replaceAll(RegExp(r'<[^>]+>'), '')
    .replaceAll('&nbsp;', ' ')
    .replaceAll('&amp;', '&')
    .replaceAll('&lt;', '<')
    .replaceAll('&gt;', '>')
    .replaceAll('&quot;', '"')
    .replaceAll(RegExp(r'\n{3,}'), '\n\n')
    .trim();

IconData _ikon(String j) => switch (j) {
      'Diskusi' => Icons.forum_rounded,
      'Ujian' => Icons.quiz_rounded,
      'Absensi' => Icons.how_to_reg_rounded,
      _ => Icons.article_rounded,
    };

Color _warna(String j) => switch (j) {
      'Diskusi' => const Color(0xFF2F9E8F),
      'Ujian' => const Color(0xFFE9A23B),
      'Absensi' => const Color(0xFFE0789B),
      _ => const Color(0xFF3B82F6),
    };

Future<void> _buka(String url) async {
  if (url.isEmpty) return;
  await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
}

/// Isi satu mata pelajaran untuk siswa, dikelompokkan per sesi.
class MapelSiswaScreen extends StatefulWidget {
  const MapelSiswaScreen({super.key, required this.idMapel, required this.namaMapel, this.tutor = '', this.bukaUjian = ''});
  final String idMapel;
  final String namaMapel;
  final String tutor;
  /// v1.93.1: ID ujian yang langsung dibuka setelah daftar materi dimuat (dari agenda beranda).
  final String bukaUjian;

  @override
  State<MapelSiswaScreen> createState() => _MapelSiswaScreenState();
}

class _MapelSiswaScreenState extends State<MapelSiswaScreen> {
  int _versi = 0;
  bool _sudahBukaUjian = false;

  /// v1.185.0: materi yang Sesi Interaktifnya terbuka -> sudah selesai. Diskusi pada sesi yang sama menjadi langkah terakhirnya.
  /// Null = belum diketahui (server lama atau tidak menjawab).
  Map<String, bool>? _interaktif;

  @override
  void initState() {
    super.initState();
    _muatInteraktif();
  }

  Future<void> _muatInteraktif() async {
    final d = await daftarSesiSiswa(widget.idMapel);
    if (mounted && d != null) setState(() => _interaktif = d);
  }

  bool _bagianSesi(Map<String, dynamic> diskusi, List<Map<String, dynamic>> semua) => _interaktif != null && materiPasangan(diskusi, semua, _interaktif).isNotEmpty;

  void _muatUlang() => setState(() => _versi++);

  Future<bool> _buka(Map<String, dynamic> item, Map<String, dynamic> riwayat, [List<Map<String, dynamic>> semua = const []]) async {
    final jenis = teks(item['jenis']);
    final rw = riwayat[teks(item['id'])] == null ? null : peta(riwayat[teks(item['id'])]);
    Widget layar;
    final buka = peta(riwayat['__buka'])[teks(item['sesiKey'])] != null;
    final terkunci = item['terkunciSesi'] == true && !buka;
    if ((jenis == 'Diskusi' || jenis == 'Ujian') && terkunci && rw == null) {
      layar = SesiTerkunciScreen(item: item);
    } else if (jenis == 'Diskusi') {
      layar = DiskusiSiswaScreen(idMapel: widget.idMapel, item: item, riwayat: rw, terkunci: terkunci, materi: materiPasangan(item, semua, _interaktif));
    } else if (jenis == 'Ujian') {
      layar = UjianSiswaScreen(idMapel: widget.idMapel, item: item, namaMapel: widget.namaMapel);
    } else if (jenis == 'Absensi') {
      layar = AbsensiSiswaScreen(idMapel: widget.idMapel, item: {...item, 'namaMapel': widget.namaMapel}, riwayat: rw, dibuka: buka);
    } else {
      // v1.182.0: Sesi Interaktif berakhir di diskusi pada sesi yang sama
      final diskusi = semua.where((x) => teks(x['jenis']) == 'Diskusi' && teks(x['sesiKey']).isNotEmpty && teks(x['sesiKey']) == teks(item['sesiKey'])).toList();
      layar = MateriSiswaScreen(idMapel: widget.idMapel, item: item,
          bukaDiskusi: diskusi.isEmpty ? null : () => _buka(diskusi.first, riwayat, semua), sudahDiskusi: diskusi.isNotEmpty && riwayat[teks(diskusi.first['id'])] != null);
    }
    final ubah = await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => layar));
    if (ubah == true && mounted) _muatUlang();
    if (jenis == 'Materi' || jenis == 'Diskusi') unawaited(_muatInteraktif());
    return ubah == true;
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(widget.namaMapel, overflow: TextOverflow.ellipsis),
          if (widget.tutor.isNotEmpty) Text('Tutor: ${widget.tutor}', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w500, color: cs.onSurfaceVariant)),
        ]),
        actions: [
          IconButton(
            tooltip: 'Obrolan mapel',
            onPressed: () => bukaChatSiswa(Navigator.of(context), 'MAPEL:${widget.idMapel}'),
            icon: const Icon(Icons.chat_rounded),
          ),
        ],
      ),
      body: Muatan<List<dynamic>>(
        key: ValueKey(_versi),
        muat: () => Future.wait([
          // v1.92.0: snapshot Supabase dulu (cepat); bila belum ada/basi -> Apps Script
          ambilMateriSiswa(widget.idMapel, () => Api.instance('waGetMateri', [widget.idMapel])),
          ambilRiwayatSiswa(widget.idMapel, teks(_s.data['tandaBelajar']), () => Api.instance('waGetRiwayatJawaban', [widget.idMapel, _s.nama])),
        ]),
        bangun: (context, d, _) {
          final items = daftar(d[0]).map(peta).toList();
          final riwayat = peta(d[1]);
          if (!_sudahBukaUjian && widget.bukaUjian.isNotEmpty) {
            _sudahBukaUjian = true;
            final ujian = items.where((x) => teks(x['id']) == widget.bukaUjian).toList();
            if (ujian.isNotEmpty) {
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (mounted) _buka(ujian.first, riwayat);
              });
            }
          }
          final grup = <String, List<Map<String, dynamic>>>{};
          for (final x in items) {
            grup.putIfAbsent(teks(x['sesi'], 'Sesi 1'), () => []).add(x);
          }
          final sesi = grup.keys.toList();
          final selesai = items.where((x) => riwayat[teks(x['id'])] != null).length;
          final tugas = items.where((x) => teks(x['jenis']) != 'Materi').length;
          // v1.92.0 (desain ulang): progres datar, sesi berjalan terbuka, sesi lain dilipat; isi & logika sama.
          Widget baris(Map<String, dynamic> x) {
            final j = teks(x['jenis']);
            final rw = riwayat[teks(x['id'])] == null ? null : peta(riwayat[teks(x['id'])]);
            final nilai = rw == null ? '' : teks(rw['nilai']);
            final dibuka = peta(riwayat['__buka'])[teks(x['sesiKey'])] != null;
            final tutup = x['terkunciSesi'] == true && !dibuka;
            Widget belum;
            if (j == 'Materi') {
              belum = Icon(Icons.chevron_right_rounded, color: cs.outline);
            } else if (j == 'Absensi') {
              belum = (absBerjalan(x) || dibuka) ? const Lencana('Isi sekarang', warna: Color(0xFFB4651A)) : Lencana('Tidak terisi', warna: cs.error);
            } else if (tutup) {
              belum = Lencana('Ditutup', warna: cs.error);
            } else {
              belum = const Lencana('Belum', warna: Color(0xFFB4651A));
            }
            return ListTile(
              onTap: () => _buka(x, riwayat, items),
              leading: IkonBulat(_ikon(j), warna: cs.primary, ukuran: 40, sudut: 12),
              title: Text(teks(x['judul']), maxLines: 2, overflow: TextOverflow.ellipsis),
              subtitle: Text([
                if (j == 'Diskusi' && _bagianSesi(x, items)) 'Langkah terakhir Sesi Interaktif' else j,
                if (_interaktif?[teks(x['id'])] case final bool tuntas) tuntas ? 'Sesi Interaktif selesai' : 'Sesi Interaktif',
                if (teks(x['batasWaktu']).isNotEmpty) 'batas ${teks(x['batasWaktu'])}',
              ].join(' · ')),
              trailing: rw == null
                  ? belum
                  : (nilai.isNotEmpty ? Lencana('Nilai $nilai', warna: Colors.green) : const Lencana('Selesai', warna: Colors.green)),
            );
          }

          final persen = tugas == 0 ? 0.0 : (selesai / tugas).clamp(0.0, 1.0);
          return ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 32), children: [
            if (items.isNotEmpty)
              Container(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
                decoration: BoxDecoration(color: cs.primary.withValues(alpha: 0.08), borderRadius: BorderRadius.circular(Gaya.radius)),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                    Text('$selesai/$tugas', style: TextStyle(color: cs.primary, fontWeight: FontWeight.w800, fontSize: 26, height: 1)),
                    const SizedBox(width: 10),
                    Expanded(child: Text('tugas selesai', style: TextStyle(color: cs.onSurfaceVariant))),
                  ]),
                  const SizedBox(height: 10),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(99),
                    child: LinearProgressIndicator(value: persen, minHeight: 6, backgroundColor: cs.primary.withValues(alpha: 0.12)),
                  ),
                ]),
              ),
            KartuBukuSiswa(idMapel: widget.idMapel),
            if (items.isEmpty) const Kosong(pesan: 'Belum ada materi untuk mata pelajaran ini.', ikon: Icons.menu_book_outlined),
            for (final sn in sesi)
              Builder(builder: (context) {
                final isi = grup[sn]!;
                final jumlahTugas = isi.where((x) => teks(x['jenis']) != 'Materi').length;
                final jumlahSelesai = isi.where((x) => teks(x['jenis']) != 'Materi' && riwayat[teks(x['id'])] != null).length;
                final berjalan = sn.contains('berjalan');
                return Container(
                  margin: const EdgeInsets.only(top: 12),
                  decoration: BoxDecoration(
                    color: cs.surfaceContainerLowest,
                    borderRadius: BorderRadius.circular(Gaya.radius),
                    border: Border.all(color: Gaya.garis(context)),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: Theme(
                    data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
                    child: ExpansionTile(
                      initiallyExpanded: berjalan || sesi.length == 1,
                      shape: const RoundedRectangleBorder(),
                      collapsedShape: const RoundedRectangleBorder(),
                      title: Text(sn, style: const TextStyle(fontWeight: FontWeight.w700)),
                      subtitle: jumlahTugas == 0 ? null : Text('$jumlahSelesai dari $jumlahTugas tugas selesai', style: TextStyle(color: cs.onSurfaceVariant, fontSize: 13)),
                      children: [
                        for (var i = 0; i < isi.length; i++) ...[
                          if (i > 0) Divider(height: 1, indent: 72, color: Gaya.garis(context)),
                          baris(isi[i]),
                        ],
                      ],
                    ),
                  ),
                );
              }),
          ]);
        },
      ),
    );
  }
}

// ───────────────────────── MATERI ─────────────────────────

class MateriSiswaScreen extends StatefulWidget {
  const MateriSiswaScreen({super.key, required this.idMapel, required this.item, this.bukaDiskusi, this.sudahDiskusi = false});
  final String idMapel;
  final Map<String, dynamic> item;
  final Future<bool> Function()? bukaDiskusi;
  final bool sudahDiskusi;

  @override
  State<MateriSiswaScreen> createState() => _MateriSiswaScreenState();
}

class _MateriSiswaScreenState extends State<MateriSiswaScreen> {
  late final Future<dynamic> _media = Api.instance('waMediaAjarSiswa', [_s.nama, _s.idRombel, widget.idMapel, teks(widget.item['id'])]).catchError((_) => null);
  late Future<Map<String, dynamic>?> _sesi = muatSesiSiswa(teks(widget.item['id']));

  Future<void> _mulaiSesi(Map<String, dynamic> data) async {
    final selesai = await Navigator.of(context).push<bool>(MaterialPageRoute(
      builder: (_) => SesiSiswaLayar(idMateri: teks(widget.item['id']), judul: teks(widget.item['judul']), data: data, bukaDiskusi: widget.bukaDiskusi, sudahDiskusi: widget.sudahDiskusi),
    ));
    if (!mounted) return;
    if (selesai == true) return Navigator.pop(context, true);
    setState(() => _sesi = muatSesiSiswa(teks(widget.item['id'])));
  }

  @override
  void initState() {
    super.initState();
    // Catat bahwa siswa membuka materi (untuk laporan "siapa yang sudah membaca").
    // v1.92.8: tanda dibuka ke Supabase (disalin ke tab Baca Materi tiap 10 menit); Apps Script bila gagal
    rpcBelajar('bl_baca_tandai', {'p_tanda': teks(_s.data['tandaBelajar']), 'p_nama': _s.nama, 'p_id_mapel': widget.idMapel, 'p_id_materi': teks(widget.item['id'])})
        .then<dynamic>((sb) => sb ?? Api.instance('waTandaiBaca', [_s.idRombel, widget.idMapel, _s.nama, teks(widget.item['id'])]))
        .catchError((_) => null);
  }

  @override
  Widget build(BuildContext context) {
    final it = widget.item;
    final yt = teks(it['youtube']);
    final file = teks(it['file']);
    return Scaffold(
      appBar: AppBar(title: Text(teks(it['judul']), overflow: TextOverflow.ellipsis)),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 32), children: [
        Text(teks(it['judul']), style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800)),
        const SizedBox(height: 4),
        Text(teks(it['sesi']), style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant)),
        const SizedBox(height: 16),
        FutureBuilder<Map<String, dynamic>?>(
          future: _sesi,
          builder: (context, snap) {
            final d = snap.data;
            if (d == null) return const SizedBox.shrink();
            final cs = Theme.of(context).colorScheme;
            final k = KeadaanSesi.dari(peta(d['isi']), peta(d['keadaan']));
            final mulai = k.maju > 0 || k.tebak >= 0;
            return Card(
              margin: const EdgeInsets.only(bottom: 16),
              color: cs.primaryContainer,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('Sesi Interaktif', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: cs.onPrimaryContainer)),
                  const SizedBox(height: 4),
                  Text(teks(peta(k.isi['masalah'])['judul']), style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800, color: cs.onPrimaryContainer)),
                  const SizedBox(height: 4),
                  Text(k.selesai ? 'Sudah Anda selesaikan.' : (mulai ? 'Anda sampai di langkah ${k.maju + 1} dari 4.' : 'Empat langkah singkat, lalu diskusi.'), style: TextStyle(color: cs.onPrimaryContainer)),
                  const SizedBox(height: 12),
                  FilledButton.icon(
                    onPressed: () => _mulaiSesi(d),
                    icon: Icon(k.selesai ? Icons.replay_rounded : Icons.play_arrow_rounded),
                    label: Text(k.selesai ? 'Buka lagi' : (mulai ? 'Lanjutkan' : 'Mulai')),
                  ),
                ]),
              ),
            );
          },
        ),
        if (yt.isNotEmpty || file.isNotEmpty)
          Wrap(spacing: 8, runSpacing: 8, children: [
            if (yt.isNotEmpty) FilledButton.icon(onPressed: () => _buka(yt), icon: const Icon(Icons.smart_display_rounded), label: const Text('Tonton video')),
            if (file.isNotEmpty) OutlinedButton.icon(onPressed: () => _buka(file), icon: const Icon(Icons.description_rounded), label: const Text('Buka file')),
          ]),
        if (teks(it['konten']).isNotEmpty) ...[
          const SizedBox(height: 16),
          Card(child: Padding(padding: const EdgeInsets.all(16), child: SelectableText(_teksHtml(perbaikiHalaman(teks(it['konten']))), style: const TextStyle(height: 1.55, fontSize: 15)))),
        ],
        KartuBukuSiswa(idMapel: widget.idMapel, halaman: halamanRujukan(teks(it['konten']))),
        FutureBuilder<dynamic>(
          future: _media,
          builder: (context, snap) {
            final media = daftar(peta(snap.data)['media']).map(peta).toList();
            if (media.isEmpty) return const SizedBox.shrink();
            final cs = Theme.of(context).colorScheme;
            return Card(
              margin: const EdgeInsets.only(top: 16),
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    Icon(Icons.collections_rounded, color: cs.primary),
                    const SizedBox(width: 8),
                    const Text('Media ajar', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
                  ]),
                  const SizedBox(height: 4),
                  Text('Unduh untuk belajar dengan cara yang lebih menarik.', style: TextStyle(fontSize: 12.5, color: cs.onSurfaceVariant)),
                  const SizedBox(height: 10),
                  Wrap(spacing: 8, runSpacing: 8, children: [
                    for (final m in media)
                      FilledButton.tonalIcon(
                        onPressed: () => _buka(teks(m['url'])),
                        icon: Icon(switch (teks(m['jenis'])) {
                          'mindmap' => Icons.account_tree_rounded,
                          'infografis' => Icons.insert_chart_rounded,
                          'lks' => Icons.edit_note_rounded,
                          _ => Icons.summarize_rounded,
                        }),
                        label: Text('${teks(m['label'])} (PDF)'),
                      ),
                  ]),
                ]),
              ),
            );
          },
        ),
      ]),
    );
  }
}

// ───────────────────────── ATURAN (sama dengan web) ─────────────────────────

/// Syarat tanggapan diskusi, sama persis dengan halaman web siswa.
const syaratDiskusiKata = 150;
const syaratDiskusiTautan = 3;
const syaratDiskusiPenanda = 'Sumber berita:';

int hitungKataDiskusi(String teks) {
  final t = teks.replaceAll(RegExp(r'''https?://[^\s<>"')\]]+''', caseSensitive: false), ' ');
  return t.split(RegExp(r'\s+')).where((w) => RegExp(r'[A-Za-z0-9À-ɏ]').hasMatch(w)).length;
}

bool tautanSahDiskusi(String u) => RegExp(r'^https?://[^\s/?#]+\.[^\s/?#]+[^\s]*$', caseSensitive: false).hasMatch(u.trim());

/// Memisahkan uraian dan daftar tautan dari jawaban tersimpan ("... Sumber berita: 1. https://...").
({String uraian, List<String> tautan}) pisahJawabanDiskusi(String teks) {
  final i = teks.toLowerCase().lastIndexOf(syaratDiskusiPenanda.toLowerCase());
  final uraian = i >= 0 ? teks.substring(0, i) : teks;
  final sisa = i >= 0 ? teks.substring(i) : '';
  final tautan = RegExp(r'''https?://[^\s<>"')\]]+''', caseSensitive: false).allMatches(sisa).map((m) => m.group(0)!).toList();
  return (uraian: uraian.trim(), tautan: tautan);
}

/// Absensi masih bisa diisi (sesi berjalan), sama dengan absBerjalan_ di web.
bool absBerjalan(Map<String, dynamic> m) {
  final a = peta(m['absen']);
  return teks(a['status']) == 'berjalan' && DateTime.now().millisecondsSinceEpoch <= angka(a['selesaiMs']);
}

String _tglMs(dynamic ms) {
  final n = angka(ms);
  if (n <= 0) return '';
  final d = DateTime.fromMillisecondsSinceEpoch(n);
  const b = ['Januari', 'Februari', 'Maret', 'April', 'Mei', 'Juni', 'Juli', 'Agustus', 'September', 'Oktober', 'November', 'Desember'];
  return '${d.day} ${b[d.month - 1]} ${d.year}';
}

/// Diskusi/ujian pada sesi yang sudah berakhir dan belum dikerjakan (sama dengan renderKunciSesi_ di web).
class SesiTerkunciScreen extends StatelessWidget {
  const SesiTerkunciScreen({super.key, required this.item});
  final Map<String, dynamic> item;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final jenis = teks(item['jenis']);
    final selesai = _tglMs(item['sesiBerakhirMs']);
    return Scaffold(
      appBar: AppBar(title: Text(teks(item['judul']), overflow: TextOverflow.ellipsis)),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        if (teks(item['konten']).isNotEmpty)
          Card(child: Padding(padding: const EdgeInsets.all(16), child: Text(_teksHtml(teks(item['konten'])), style: const TextStyle(height: 1.5)))),
        const SizedBox(height: 12),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(children: [
              IkonBulat(Icons.lock_rounded, warna: cs.error, ukuran: 72),
              const SizedBox(height: 12),
              Text('Sesi ini sudah berakhir${selesai.isNotEmpty ? ' ($selesai)' : ''}',
                  textAlign: TextAlign.center, style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
              const SizedBox(height: 8),
              Text(
                'Pengerjaan ${jenis == 'Ujian' ? 'ujian' : 'diskusi'} ini sudah ditutup. Jika Anda berhalangan, misalnya sakit atau terkendala jaringan, '
                'hubungi tutor pengampu agar sesi ini dibukakan untuk Anda.',
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 16),
              OutlinedButton.icon(
                onPressed: () => Navigator.pop(context, true),
                icon: const Icon(Icons.refresh_rounded),
                label: const Text('Sudah dibukakan tutor? Periksa lagi'),
              ),
            ]),
          ),
        ),
      ]),
    );
  }
}

// ───────────────────────── DISKUSI ─────────────────────────

class DiskusiSiswaScreen extends StatefulWidget {
  const DiskusiSiswaScreen({super.key, required this.idMapel, required this.item, this.riwayat, this.terkunci = false, this.materi = const []});
  final String idMapel;
  final Map<String, dynamic> item;
  final Map<String, dynamic>? riwayat;
  final bool terkunci;

  /// Materi pada sesi yang sama ([materiPasangan]). Bila Sesi Interaktifnya terbuka, sesi itu dikerjakan dulu; diskusi ini langkah terakhirnya.
  final List<Map<String, dynamic>> materi;

  @override
  State<DiskusiSiswaScreen> createState() => _DiskusiSiswaScreenState();
}

class _DiskusiSiswaScreenState extends State<DiskusiSiswaScreen> {
  final _uraian = TextEditingController();
  final List<TextEditingController> _tautan = [];
  bool _sibuk = false;
  bool _edit = false;

  /// v1.182.0: terisi bila siswa sudah menjalani Sesi Interaktif pada sesi ini. Syaratnya lebih ringan dan pertanyaannya memakai pilihan siswa.
  KeadaanSesi? _sesi;
  int _minKata = syaratDiskusiKata;

  /// v1.185.0: Sesi Interaktif yang belum diselesaikan siswa (materi, data), supaya satu sesi hanya punya satu pertanyaan diskusi.
  (Map<String, dynamic>, Map<String, dynamic>)? _wajib;
  late bool _memeriksa = _perluSesi;
  bool get _perluSesi => widget.materi.isNotEmpty && !_terkirim && !widget.terkunci;
  int get _minTautan => _sesi == null ? syaratDiskusiTautan : 0;

  String get _idMateri => teks(widget.item['id']);
  bool get _sudahDinilai => teks(widget.riwayat?['nilai']).isNotEmpty;
  bool get _terkirim => widget.riwayat != null;
  bool get _bolehTulis => !_sudahDinilai && !widget.terkunci && (!_terkirim || _edit);

  @override
  void initState() {
    super.initState();
    unawaited(_periksaSesi());
    if (_terkirim) {
      _isi(teks(widget.riwayat?['jawaban']));
    } else {
      _isi('');
      // v1.92.6: draf di Supabase; bila tidak tersedia -> Apps Script
      rpcBelajar('bl_draf_baca', {'p_tanda': teks(_s.data['tandaBelajar']), 'p_nama': _s.nama, 'p_id_materi': _idMateri})
          .then((r) => r ?? Api.instance('waGetDraftDiskusi', [_s.idRombel, widget.idMapel, _idMateri, _s.nama]))
          .then((r) {
        final d = peta(r);
        if (mounted && d['ada'] == true && _uraian.text.isEmpty) setState(() => _isi(teks(d['teks'])));
      }).catchError((_) {});
    }
  }

  /// Sudah menjalani sesinya: pertanyaan dan syarat Sesi Interaktif. Belum: arahkan ke sesinya. Tidak ada sesi terbuka, atau server
  /// tidak menjawab: diskusi biasa, supaya siswa tidak pernah terhalang.
  Future<void> _periksaSesi() async {
    final r = await rpcBelajar('si_diskusi', {'p_tanda': teks(_s.data['tandaBelajar']), 'p_nama': _s.nama, 'p_id_materi': _idMateri});
    (Map<String, dynamic>, Map<String, dynamic>)? wajib;
    if (r?['ringan'] != true && _perluSesi) {
      for (final m in widget.materi) {
        final d = await muatSesiSiswa(teks(m['id']));
        if (d == null) continue;
        wajib = (m, d);
        break;
      }
    }
    if (!mounted) return;
    setState(() {
      _memeriksa = false;
      _wajib = wajib;
      if (r?['ringan'] == true) {
        _sesi = KeadaanSesi.dari(peta(r!['isi']), peta(r['keadaan']));
        _minKata = angka(r['minKata'], syaratDiskusiKata);
        _rapikanTautan();
      }
    });
  }

  Future<void> _kerjakanSesi() async {
    final (m, d) = _wajib!;
    await Navigator.of(context).push<bool>(MaterialPageRoute(
      builder: (_) => SesiSiswaLayar(idMateri: teks(m['id']), judul: teks(m['judul']), data: d, bukaDiskusi: () async => true),
    ));
    if (!mounted) return;
    setState(() => _memeriksa = true);
    await _periksaSesi();
  }

  /// Sesudah Sesi Interaktif tautan tidak wajib: kolom kosong tidak ditampilkan, siswa menambah sendiri bila perlu.
  void _rapikanTautan() {
    if (_sesi == null) return;
    for (final c in _tautan.where((c) => c.text.trim().isEmpty).toList()) {
      _tautan.remove(c);
      // dibuang sesudah kolomnya hilang dari layar
      WidgetsBinding.instance.addPostFrameCallback((_) => c.dispose());
    }
  }

  void _isi(String teksJawaban) {
    final p = pisahJawabanDiskusi(teksJawaban);
    _uraian.text = p.uraian;
    for (final c in _tautan) {
      c.dispose();
    }
    _tautan.clear();
    final n = p.tautan.length > syaratDiskusiTautan ? p.tautan.length : syaratDiskusiTautan;
    for (var i = 0; i < n; i++) {
      _tautan.add(TextEditingController(text: i < p.tautan.length ? p.tautan[i] : ''));
    }
    _rapikanTautan();
  }

  List<String> _ambilTautan() {
    final unik = <String>{};
    final out = <String>[];
    for (final c in _tautan) {
      final v = c.text.trim();
      if (v.isEmpty || !tautanSahDiskusi(v)) continue;
      final k = v.toLowerCase().replaceAll(RegExp(r'/+$'), '');
      if (unik.add(k)) out.add(v);
    }
    return out;
  }

  String _gabung(String uraian, List<String> tautan) =>
      '$uraian\n\n$syaratDiskusiPenanda\n${[for (var i = 0; i < tautan.length; i++) '${i + 1}. ${tautan[i]}'].join('\n')}';

  Map<String, dynamic> get _dasar => {'idRombel': _s.idRombel, 'idMapel': widget.idMapel, 'idMateri': _idMateri, 'nama': _s.nama};
  Map<String, dynamic> get _argSb =>
      {'p_tanda': teks(_s.data['tandaBelajar']), 'p_nama': _s.nama, 'p_id_mapel': widget.idMapel, 'p_id_materi': _idMateri};

  Future<void> _draft() async {
    final t = _ambilTautan();
    final teksDraft = t.isEmpty ? _uraian.text : _gabung(_uraian.text.trim(), t);
    final r = await jalankan(
        context,
        () => tulisBelajar('bl_draf_simpan', {..._argSb, 'p_teks': teksDraft}, () => Api.instance('waSimpanDraftDiskusi', [{..._dasar, 'teks': teksDraft}])),
        teksProses: 'Menyimpan draft...');
    if (r.ok && mounted) {
      final d = peta(r.data);
      kabar(context, d['sukses'] == true ? 'Draft tersimpan.' : teks(d['pesan']), galat: d['sukses'] != true);
    }
  }

  Future<void> _kirim() async {
    final uraian = _uraian.text.trim();
    if (uraian.isEmpty) return kabar(context, 'Jawaban tidak boleh kosong.', galat: true);
    final k = hitungKataDiskusi(uraian);
    if (k < _minKata) {
      return kabar(context, 'Tanggapan baru $k kata. Minimal $_minKata kata (tautan tidak dihitung).', galat: true);
    }
    for (var j = 0; j < _tautan.length; j++) {
      final v = _tautan[j].text.trim();
      if (v.isNotEmpty && !tautanSahDiskusi(v)) {
        return kabar(context, 'Tautan ke-${j + 1} tidak valid. Awali dengan http:// atau https://.', galat: true);
      }
    }
    final tautan = _ambilTautan();
    if (tautan.length < _minTautan) {
      return kabar(context, 'Baru ${tautan.length} tautan sumber berita yang berbeda. Minimal $_minTautan tautan.', galat: true);
    }
    setState(() => _sibuk = true);
    try {
      final isi = tautan.isEmpty ? uraian : _gabung(uraian, tautan);
      // v1.92.6: langsung ke Supabase (aturan sama dengan server); jalur lama bila Supabase tidak menanganinya
      final d = peta(await tulisBelajar('bl_jawaban_kirim', {..._argSb, 'p_jawaban': isi}, () => Api.instance('waSubmitJawaban', [{..._dasar, 'jawaban': isi}])));
      if (!mounted) return;
      if (d['sukses'] == true) {
        kabar(context, teks(d['pesan'], 'Tanggapan terkirim.'));
        Navigator.pop(context, true);
      } else {
        kabar(context, teks(d['pesan'], 'Gagal mengirim.'), galat: true);
      }
    } on ApiException catch (e) {
      if (mounted) kabar(context, e.ramah, galat: true);
    } finally {
      if (mounted) setState(() => _sibuk = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final rw = widget.riwayat;
    final kata = hitungKataDiskusi(_uraian.text);
    final jmlTautan = _ambilTautan().length;
    final cukup = kata >= _minKata && jmlTautan >= _minTautan;
    if (_memeriksa || _wajib != null) {
      return Scaffold(
        appBar: AppBar(title: Text(teks(widget.item['judul']), overflow: TextOverflow.ellipsis)),
        body: _memeriksa
            ? const Center(child: CircularProgressIndicator())
            : ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 32), children: [
                GerbangSesi(
                  keadaan: KeadaanSesi.dari(peta(_wajib!.$2['isi']), peta(_wajib!.$2['keadaan'])),
                  batas: teks(widget.item['batasWaktu']),
                  onMulai: _kerjakanSesi,
                ),
              ]),
      );
    }
    return Scaffold(
      appBar: AppBar(title: Text(teks(widget.item['judul']), overflow: TextOverflow.ellipsis)),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 32), children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                IkonBulat(Icons.forum_rounded, warna: _warna('Diskusi'), ukuran: 34, sudut: 10),
                const SizedBox(width: 10),
                const Text('Pertanyaan diskusi', style: TextStyle(fontWeight: FontWeight.w800)),
              ]),
              const SizedBox(height: 10),
              if (_sesi != null) ...[
                SelectableText(_sesi!.pertanyaanDiskusi, style: const TextStyle(height: 1.5)),
                const SizedBox(height: 12),
                JejakSesi(jejak: _sesi!.jejak, judul: 'Jejak Anda di Sesi Interaktif'),
              ] else
                SelectableText(_teksHtml(teks(widget.item['konten'])), style: const TextStyle(height: 1.5)),
              if (teks(widget.item['batasWaktu']).isNotEmpty) ...[
                const SizedBox(height: 8),
                Text('Batas: ${teks(widget.item['batasWaktu'])}', style: TextStyle(fontSize: 12.5, color: cs.error)),
              ],
            ]),
          ),
        ),
        _KartuStatusDiskusi(riwayat: rw, terkunci: widget.terkunci),
        if (!_bolehTulis && _terkirim) ...[
          const SizedBox(height: 14),
          _JawabanTerkirim(teksJawaban: teks(rw?['jawaban']), waktu: teks(rw?['waktu'])),
          const SizedBox(height: 12),
          if (_terkirim && !_edit && !_sudahDinilai && !widget.terkunci)
            OutlinedButton.icon(onPressed: () => setState(() => _edit = true), icon: const Icon(Icons.edit_rounded), label: const Text('Ubah tanggapan')),
        ] else ...[
        const SizedBox(height: 14),
        Text(rw == null ? 'Tanggapan Anda' : 'Tanggapan Anda (terkirim ${teks(rw['waktu'])})', style: const TextStyle(fontWeight: FontWeight.w800)),
        const SizedBox(height: 8),
        TextField(
          controller: _uraian,
          minLines: 6,
          maxLines: 16,
          readOnly: !_bolehTulis,
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(hintText: _bolehTulis ? 'Tulis pendapat Anda dengan kalimat sendiri (minimal $_minKata kata)...' : ''),
        ),
        if (_bolehTulis)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(_sesi == null ? '$kata / $_minKata kata · $jmlTautan / $_minTautan tautan' : '$kata / $_minKata kata',
                style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13, color: cukup ? Colors.green.shade700 : const Color(0xFFB45309))),
          ),
        const SizedBox(height: 14),
        Text(_sesi == null ? 'Sumber berita (minimal $_minTautan tautan berbeda)' : 'Sumber (tidak wajib)', style: const TextStyle(fontWeight: FontWeight.w800)),
        if (_bolehTulis)
          Text(_sesi == null ? 'Cantumkan tautan berita yang relevan dengan topik. Boleh menambah lebih dari $_minTautan.' : 'Cantumkan tautan bila Anda memakai informasi dari sumber lain.',
              style: TextStyle(fontSize: 12.5, color: cs.onSurfaceVariant)),
        const SizedBox(height: 6),
        for (var i = 0; i < _tautan.length; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: TextField(
              controller: _tautan[i],
              readOnly: !_bolehTulis,
              keyboardType: TextInputType.url,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                hintText: 'https://...',
                prefixIcon: const Icon(Icons.link_rounded),
                suffixIcon: _tautan[i].text.trim().isEmpty
                    ? null
                    : (tautanSahDiskusi(_tautan[i].text)
                        ? const Icon(Icons.check_circle_rounded, color: Colors.green)
                        : Icon(Icons.error_rounded, color: cs.error)),
              ),
            ),
          ),
        if (_bolehTulis)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: () => setState(() => _tautan.add(TextEditingController())),
              icon: const Icon(Icons.add_rounded),
              label: const Text('Tambah tautan'),
            ),
          ),
        const SizedBox(height: 12),
        if (widget.terkunci && !_sudahDinilai)
          Text('Sesi ini sudah berakhir, jawaban tidak dapat diubah. Hubungi tutor pengampu bila perlu.', style: TextStyle(color: cs.error)),
        if (_terkirim && !_edit && !_sudahDinilai && !widget.terkunci)
          OutlinedButton.icon(onPressed: () => setState(() => _edit = true), icon: const Icon(Icons.edit_rounded), label: const Text('Ubah tanggapan')),
        if (_bolehTulis)
          Row(children: [
            if (!_terkirim) Expanded(child: OutlinedButton.icon(onPressed: _sibuk ? null : _draft, icon: const Icon(Icons.save_outlined), label: const Text('Simpan draft'))),
            if (!_terkirim) const SizedBox(width: 10),
            Expanded(
              child: FilledButton.icon(
                onPressed: _sibuk ? null : _kirim,
                icon: _sibuk ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.send_rounded),
                label: Text(_terkirim ? 'Kirim perubahan' : 'Kirim'),
              ),
            ),
          ]),
        ],
      ]),
    );
  }
}

/// Ringkasan status diskusi untuk siswa: terbuka/ditutup, terkirim, dan nilai (bila sudah dinilai).
class _KartuStatusDiskusi extends StatelessWidget {
  const _KartuStatusDiskusi({required this.riwayat, required this.terkunci});
  final Map<String, dynamic>? riwayat;
  final bool terkunci;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final rw = riwayat;
    final nilai = teks(rw?['nilai']);
    final dinilai = nilai.isNotEmpty;
    final terkirim = rw != null;
    final status = dinilai ? 'Sudah dinilai' : (terkirim ? 'Terkirim · menunggu penilaian tutor' : (terkunci ? 'Ditutup' : 'Belum dikerjakan'));
    final warna = dinilai ? Colors.green : (terkirim ? const Color(0xFF3B82F6) : (terkunci ? cs.error : cs.outline));
    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: warna.withValues(alpha: 0.09), borderRadius: BorderRadius.circular(16), border: Border.all(color: warna.withValues(alpha: 0.35))),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Wrap(spacing: 6, runSpacing: 6, children: [
              Lencana(status, warna: warna),
              Lencana(terkunci ? 'Diskusi ditutup' : 'Diskusi dibuka', warna: terkunci ? cs.outline : Colors.green),
            ]),
            if (terkirim && teks(rw?['waktu']).isNotEmpty) ...[
              const SizedBox(height: 6),
              Text('Dikirim ${teks(rw?['waktu'])}', style: TextStyle(fontSize: 12.5, color: cs.onSurfaceVariant)),
            ],
            if (dinilai && teks(rw?['komentar']).isNotEmpty) ...[
              const SizedBox(height: 8),
              Text('"${teks(rw?['komentar'])}"', style: const TextStyle(fontStyle: FontStyle.italic)),
            ],
            if (dinilai && teks(rw?['penilai']).isNotEmpty)
              Text('— ${teks(rw?['penilai'])}', style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant)),
            if (terkunci && !terkirim)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text('Sesi sudah berakhir. Hubungi tutor pengampu bila perlu dibukakan.', style: TextStyle(fontSize: 12.5, color: cs.error)),
              ),
          ]),
        ),
        if (dinilai)
          Container(
            margin: const EdgeInsets.only(left: 12),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            decoration: BoxDecoration(color: Colors.green, borderRadius: BorderRadius.circular(14)),
            child: Column(children: [
              const Text('Nilai', style: TextStyle(color: Colors.white, fontSize: 11.5)),
              Text(nilai, style: const TextStyle(color: Colors.white, fontSize: 24, fontWeight: FontWeight.w900)),
            ]),
          ),
      ]),
    );
  }
}

/// Jawaban diskusi yang sudah dikirim (tampil walaupun diskusi sudah ditutup).
class _JawabanTerkirim extends StatelessWidget {
  const _JawabanTerkirim({required this.teksJawaban, required this.waktu});
  final String teksJawaban;
  final String waktu;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final p = pisahJawabanDiskusi(teksJawaban);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Jawaban yang Anda kirim', style: TextStyle(fontWeight: FontWeight.w800)),
          const SizedBox(height: 8),
          SelectableText(p.uraian.isEmpty ? '(kosong)' : p.uraian, style: const TextStyle(height: 1.5)),
          if (p.tautan.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text(syaratDiskusiPenanda, style: const TextStyle(fontWeight: FontWeight.w700)),
            for (var i = 0; i < p.tautan.length; i++)
              InkWell(
                onTap: () => _buka(p.tautan[i]),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Text('${i + 1}. ${p.tautan[i]}', style: TextStyle(color: cs.primary, decoration: TextDecoration.underline)),
                ),
              ),
          ],
        ]),
      ),
    );
  }
}

// ───────────────────────── ABSENSI ─────────────────────────

class AbsensiSiswaScreen extends StatefulWidget {
  const AbsensiSiswaScreen({super.key, required this.idMapel, required this.item, this.riwayat, this.dibuka = false});
  final String idMapel;
  final Map<String, dynamic> item;
  final Map<String, dynamic>? riwayat;
  final bool dibuka;

  @override
  State<AbsensiSiswaScreen> createState() => _AbsensiSiswaScreenState();
}

class _AbsensiSiswaScreenState extends State<AbsensiSiswaScreen> {
  Map<String, dynamic>? _tercatat;

  @override
  void initState() {
    super.initState();
    _tercatat = widget.riwayat;
  }

  Future<void> _isi() async {
    final ok = await konfirmasi(context, 'Catat kehadiran Anda sekarang?', 'Setelah dikirim, absensi tidak dapat diubah.', ya: 'Ya, saya hadir');
    if (!ok || !mounted) return;
    final idItem = teks(widget.item['id']);
    // v1.97.0: bukti kehadiran (selfie, GPS, perangkat) sebelum absensi tercatat - mulai Semester 2
    if (!await kirimBuktiHadir(context, idMapel: widget.idMapel, idItem: idItem, mapel: teks(widget.item['namaMapel']), sesi: teks(widget.item['judul']))) return;
    if (!mounted) return;
    // v1.92.6: langsung ke Supabase; jalur lama bila Supabase tidak menanganinya (mis. sesi masa ujian)
    final r = await jalankan(
        context,
        () => tulisBelajar(
            'bl_absen_isi',
            {'p_tanda': teks(_s.data['tandaBelajar']), 'p_nama': _s.nama, 'p_id_mapel': widget.idMapel, 'p_id_item': idItem},
            () => Api.instance('waAbsenIsi', [
                  {'idRombel': _s.idRombel, 'idMapel': widget.idMapel, 'nama': _s.nama, 'idMateri': idItem}
                ])),
        teksProses: 'Mencatat kehadiran...');
    if (!r.ok || !mounted) return;
    final d = peta(r.data);
    if (d['sukses'] == true) {
      setState(() => _tercatat = {'jawaban': 'Hadir', 'waktu': teks(d['waktu'])});
      if (d['sudah'] == true) kabar(context, teks(d['pesan']));
    } else {
      final pesan = teks(d['pesan'], 'Absensi gagal dicatat.');
      if (pesan.contains('sudah tidak aktif untuk kelas Anda')) {
        // v1.38.7: mapel sudah dinonaktifkan sekolah -> perbarui daftar mapel lalu kembali ke beranda
        kabar(context, pesan);
        await SesiSiswa.instance.segarkan(paksa: true);
        if (mounted) Navigator.of(context).popUntil((r) => r.isFirst);
        return;
      }
      kabar(context, pesan, galat: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final it = widget.item;
    final absen = peta(it['absen']);
    final berjalan = absBerjalan(it);
    final bisaIsi = _tercatat == null && (berjalan || widget.dibuka);
    final ditutup = _tercatat == null && !bisaIsi;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) Navigator.pop(context, _tercatat != null && widget.riwayat == null);
      },
      child: Scaffold(
        appBar: AppBar(title: Text(teks(it['judul'], 'Absensi'))),
        body: ListView(padding: const EdgeInsets.all(20), children: [
          Center(
            child: IkonBulat(
              _tercatat != null ? Icons.verified_rounded : (ditutup ? Icons.block_rounded : Icons.how_to_reg_rounded),
              warna: _tercatat != null ? Colors.green : (ditutup ? cs.error : _warna('Absensi')),
              ukuran: 96,
            ),
          ),
          const SizedBox(height: 16),
          Text(teks(it['judul'], 'Absensi'), textAlign: TextAlign.center, style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
          if (teks(absen['rentang']).isNotEmpty)
            Padding(padding: const EdgeInsets.only(top: 4), child: Text(teks(absen['rentang']), textAlign: TextAlign.center, style: TextStyle(color: cs.onSurfaceVariant))),
          const SizedBox(height: 20),
          if (_tercatat != null) ...[
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(color: Colors.green.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(16)),
              child: Text('Kehadiran Anda tercatat\n${teks(_tercatat!['waktu'])}${teks(_tercatat!['catatan']).isNotEmpty ? ' · ${teks(_tercatat!['catatan'])}' : ''}',
                  textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w700)),
            ),
            const SizedBox(height: 10),
            Text('Absensi hanya diisi satu kali untuk setiap sesi dan tidak dapat diubah.', textAlign: TextAlign.center, style: TextStyle(color: cs.onSurfaceVariant)),
          ] else if (bisaIsi) ...[
            Text(
              'Setiap sesi, Anda wajib mengisi absensi. Absensi hanya dapat diisi satu kali, selama sesi berjalan'
              '${angka(absen['selesaiMs']) > 0 ? ' (sampai ${_tglMs(absen['selesaiMs'])} pukul 23:59)' : ''}. Kehadiran dihitung dalam penilaian.'
              '${widget.dibuka && !berjalan ? ' Sesi ini sudah berakhir tetapi dibukakan tutor untuk Anda.' : ''}',
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 20),
            FilledButton.icon(
              style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(54)),
              onPressed: _isi,
              icon: const Icon(Icons.check_rounded),
              label: const Text('Saya hadir di sesi ini'),
            ),
          ] else ...[
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(color: cs.errorContainer, borderRadius: BorderRadius.circular(16)),
              child: Text(
                'Absensi sesi ini tidak terisi\nSesi berakhir pada ${_tglMs(absen['selesaiMs'])}. Bila Anda berhalangan, misalnya sakit atau terkendala jaringan, '
                'hubungi tutor pengampu agar sesi ini dibukakan untuk Anda.',
                textAlign: TextAlign.center,
                style: TextStyle(color: cs.onErrorContainer),
              ),
            ),
            const SizedBox(height: 16),
            const FilledButton(onPressed: null, child: Text('Saya hadir di sesi ini')),
            const SizedBox(height: 10),
            OutlinedButton.icon(
              onPressed: () => Navigator.pop(context, true),
              icon: const Icon(Icons.refresh_rounded),
              label: const Text('Sudah dibukakan tutor? Periksa lagi'),
            ),
          ],
        ]),
      ),
    );
  }
}

// ───────────────────────── UJIAN ─────────────────────────

class UjianSiswaScreen extends StatefulWidget {
  const UjianSiswaScreen({super.key, required this.idMapel, required this.item, this.namaMapel = ''});
  final String idMapel;
  final Map<String, dynamic> item;
  final String namaMapel;

  @override
  State<UjianSiswaScreen> createState() => _UjianSiswaScreenState();
}

class _UjianSiswaScreenState extends State<UjianSiswaScreen> {
  int _versi = 0;
  // v1.97.0: pakta integritas wajib sebelum masuk ruang ujian terjadwal
  Map<String, dynamic>? _pakta;

  @override
  void initState() {
    super.initState();
    cekPakta(teks(widget.item['id'])).then((v) {
      if (mounted) setState(() => _pakta = v);
    });
  }

  bool _berubah = false;
  // v1.93.2: halaman dibuka sebelum ujian dibuka -> muat ulang otomatis tepat saat dibuka (tanpa keluar-masuk)
  Timer? _tungguBuka;
  int _targetBuka = 0;

  void _jadwalkanBuka(Map<String, dynamic> uj) {
    final mulai = angka(uj['mulaiMs']), kini = angka(uj['sekarangMs']);
    if (teks(uj['fase']) != 'belum' || mulai <= 0 || kini <= 0) return;
    if (_targetBuka == mulai && _tungguBuka != null) return;
    _targetBuka = mulai.toInt();
    _tungguBuka?.cancel();
    // tunggu sampai jam buka (jam server), maks. 60 detik sekali agar tetap sinkron bila HP tertidur
    final sisa = (mulai - kini).toInt() + 1500;
    final jeda = Duration(milliseconds: sisa.clamp(1000, 60000));
    _tungguBuka = Timer(jeda, () {
      _tungguBuka = null;
      if (mounted) setState(() => _versi++);
    });
  }

  @override
  void dispose() {
    _tungguBuka?.cancel();
    super.dispose();
  }

  String get _idUjian => teks(widget.item['id']);

  String _pin = '';
  // v1.53.0: token slot dari pengawas (Masa Ujian serentak)
  bool _perluToken = false;
  String _token = '';
  // v1.114.0: masa ujian 'APK+Web' -> boleh dikerjakan lewat browser
  bool _bolehWeb = false;
  // v1.131.0: verifikasi lokasi GPS (hanya bila masa ujian mewajibkan; null = tombol tidak ditampilkan)
  Map<String, dynamic>? _lokasiWajib;
  Map<String, dynamic>? _lokasi;

  /// Baca GPS, deteksi lokasi palsu (mock location), hitung jarak ke titik ujian. Hasil disimpan ke [_lokasi].
  Future<String> _cekLokasi(void Function(String) info) async {
    final t = _lokasiWajib!;
    final p = await lokasiAkurat(info: info);
    final palsu = p.isMocked;
    final jarak = Geolocator.distanceBetween(p.latitude, p.longitude, double.tryParse('${t['lat']}') ?? 0, double.tryParse('${t['lng']}') ?? 0);
    _lokasi = {'lat': p.latitude, 'lng': p.longitude, 'akurasi': p.accuracy, 'palsu': palsu, 'jarak': jarak, if (palsu) 'sumber': 'isMocked'};
    final radius = angka(t['radius'], 30);
    if (palsu) {
      unawaited(Api.instance('waUjianLokasiPalsu', [_idUjian, _s.idRombel, _s.nama, 'isMocked']).then((_) {}, onError: (_) {}));
    }
    if (palsu) return 'Lokasi palsu terdeteksi (fake GPS / mock location). Matikan aplikasinya dulu.';
    if (p.accuracy > 100) return 'Sinyal GPS lemah (akurasi ${p.accuracy.round()} m). Pindah ke area terbuka lalu cek lagi.';
    if (jarak > radius) return 'Anda ${jarak.round()} m dari ${teks(t['nama'], 'lokasi ujian')} (maks. $radius m).';
    return '';
  }

  Future<String?> _mintaKode() async {
    final c = TextEditingController(text: _s.kodeAkses);
    final cPin = TextEditingController();
    final cTok = TextEditingController();
    final perluPin = _s.punyaPin;
    final perluToken = _perluToken;
    final perluLokasi = _lokasiWajib != null;
    _lokasi = null;
    var lokTeks = '', lokOk = false, lokJalan = false;
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => StatefulBuilder(builder: (d, setD) => AlertDialog(
        title: const Text('Kode akses ujian'),
        content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller: c, autofocus: !perluPin || c.text.isEmpty, textCapitalization: TextCapitalization.characters, decoration: const InputDecoration(labelText: 'Kode akses dari tutor')),
          // v1.39.0: PIN diminta lagi sebelum ujian
          if (perluPin)
            TextField(
              controller: cPin,
              autofocus: c.text.isNotEmpty,
              obscureText: true,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(6)],
              decoration: const InputDecoration(labelText: 'PIN Anda (6 angka)'),
            ),
          if (perluToken)
            TextField(
              controller: cTok,
              textCapitalization: TextCapitalization.characters,
              inputFormatters: [LengthLimitingTextInputFormatter(6)],
              decoration: const InputDecoration(labelText: 'Token ujian dari pengawas', helperText: '6 huruf/angka yang diumumkan pengawas ruang'),
            ),
          // v1.131.0: tombol cek lokasi hanya bila masa ujian mewajibkan
          if (perluLokasi) ...[
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: lokJalan
                    ? null
                    : () async {
                        setD(() { lokJalan = true; lokTeks = 'Membaca lokasi GPS...'; });
                        String hasil;
                        try {
                          hasil = await _cekLokasi((m) => setD(() => lokTeks = m));
                        } catch (e) {
                          _lokasi = null;
                          hasil = e is ApiException ? e.ramah : 'Lokasi tidak terbaca. Pastikan GPS aktif lalu ulangi.';
                        }
                        setD(() {
                          lokJalan = false;
                          lokOk = hasil.isEmpty;
                          lokTeks = hasil.isEmpty ? 'Lokasi sesuai (${(_lokasi?['jarak'] as double? ?? 0).round()} m dari titik ujian).' : hasil;
                        });
                      },
                icon: Icon(lokOk ? Icons.where_to_vote_rounded : Icons.my_location_rounded, color: lokOk ? Colors.green.shade700 : null),
                label: Text(lokOk ? 'Lokasi terverifikasi' : 'Cek lokasi'),
              ),
            ),
            if (lokTeks.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(lokTeks, style: TextStyle(fontSize: 12, color: lokOk ? Colors.green.shade800 : (lokJalan ? null : Colors.red.shade700))),
              ),
          ],
          const SizedBox(height: 12),
          Text(
              kIsWeb
                  ? 'Selama ujian tetap di layar penuh dan jangan pindah tab, membuka jendela lain, atau memperkecil browser. Setiap kejadian tercatat sebagai pelanggaran.'
                  : 'Selama ujian jangan keluar dari aplikasi. Setiap kali keluar, alarm akan berbunyi keras (juga saat ponsel senyap) dan tercatat sebagai pelanggaran.',
              style: const TextStyle(fontSize: 12.5)),
        ])),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Batal')),
          FilledButton(onPressed: perluLokasi && !lokOk ? null : () => Navigator.pop(d, true), child: const Text('Mulai')),
        ],
      )),
    );
    if (ok != true || c.text.trim().isEmpty) return null;
    if (perluPin && cPin.text.trim().length != 6) {
      if (mounted) kabar(context, 'Isi PIN 6 angka untuk memulai ujian.', galat: true);
      return null;
    }
    if (perluToken && cTok.text.trim().isEmpty) {
      if (mounted) kabar(context, 'Isi token ujian dari pengawas.', galat: true);
      return null;
    }
    _token = cTok.text.trim().toUpperCase();
    _pin = cPin.text.trim();
    await _s.simpanKode(c.text);
    return _s.kodeAkses;
  }

  /// v1.114.0: aturan ujian lewat web; tombol lanjut sekaligus meminta layar penuh (harus dari ketukan pengguna).
  Future<bool> _aturanWeb() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        icon: const Icon(Icons.language_rounded, size: 36),
        title: const Text('Ujian lewat browser'),
        content: const SingleChildScrollView(
          child: Text('Aturan selama ujian:\n'
              '• Ujian berjalan di layar penuh. Jangan keluar dari layar penuh.\n'
              '• Jangan pindah tab, membuka aplikasi/jendela lain, atau memperkecil browser.\n'
              '• Salin teks, klik kanan, dan cetak dinonaktifkan.\n'
              '• Satu perangkat/browser untuk satu ujian. Jangan menghapus data browser selama ujian.\n\n'
              'Setiap pelanggaran tercatat dan dilaporkan ke pengawas; pelanggaran berulang mengunci ujian, sama seperti di aplikasi Android.'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Batal')),
          FilledButton.icon(
            onPressed: () {
              JagaWeb.mintaLayarPenuh();
              Navigator.pop(d, true);
            },
            icon: const Icon(Icons.fullscreen_rounded),
            label: const Text('Setuju, layar penuh'),
          ),
        ],
      ),
    );
    return ok == true;
  }

  Future<void> _mulai() async {
    if (kIsWeb && _bolehWeb) {
      if (!await _aturanWeb() || !mounted) return;
    } else if (kIsWeb) {
      await showDialog<void>(
        context: context,
        builder: (d) => AlertDialog(
          icon: const Icon(Icons.phone_android_rounded, size: 36),
          title: const Text('Ujian hanya lewat aplikasi Android'),
          content: const Text('Demi kejujuran ujian, ujian hanya dapat dikerjakan melalui aplikasi TH.E-Course di ponsel Android. '
              'Silakan buka aplikasi di ponsel Anda, lalu mulai ujian dari sana.'),
          actions: [FilledButton(onPressed: () => Navigator.pop(d), child: const Text('Mengerti'))],
        ),
      );
      return;
    }
    final kode = await _mintaKode();
    if (kode == null || !mounted) return;
    final pd = await UjianAman.perangkat();   // v1.54.0: satu perangkat per siswa per ujian
    if (!mounted) return;
    // v1.92.8 (E3a): mulai lewat Supabase bila paket siswa siap; selain itu (atau bila ditolak) Apps Script
    final r = await jalankan(context, () async {
      final sb = await rpcBelajar('uj_mulai', {
        'p_tanda': teks(_s.data['tandaBelajar']), 'p_nama': _s.nama, 'p_id_ujian': _idUjian, 'p_id_mapel': widget.idMapel,
        'p_kode': kode, 'p_pin': _pin, 'p_token': _token, 'p_perangkat': pd, if (_lokasi != null) 'p_lokasi': _lokasi,
      });
      return sb ?? await Api.instance('waMulaiUjian', [_idUjian, _s.idRombel, widget.idMapel, _s.nama, kode, _pin, _token, pd, _lokasi]);
    }, teksProses: 'Menyiapkan soal...');
    if (!r.ok || !mounted) return;
    final d = peta(r.data);
    if (d['sukses'] != true) {
      kabar(context, teks(d['pesan'], 'Ujian belum bisa dimulai.'), galat: true);
      return;
    }
    unawaited(IngatUjian.tandaiMulai(_idUjian));   // v1.138.0: pengingat "+10 menit belum memulai" tidak muncul
    final hasil = await Navigator.of(context).push<Map<String, dynamic>>(MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) => KerjakanUjianScreen(idMapel: widget.idMapel, idUjian: _idUjian, judul: teks(widget.item['judul']), kode: kode, data: d),
    ));
    _berubah = true;
    if (hasil != null && mounted) {
      await showDialog<void>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('Ujian selesai'),
          content: Text(hasil['sukses'] == true && hasil['nilaiTertahan'] != null
              ? 'Jawaban terkirim.\n\n${teks(peta(hasil['nilaiTertahan'])['pesan'], 'Nilai terbuka setelah biaya ujian dilunasi.')}${peta(hasil['nilaiTertahan'])['dispensasi'] == true ? '' : ' Lunasi lewat menu Tagihan.'}'
              : hasil['sukses'] == true
              ? 'Nilai Anda: ${teks(hasil['nilaiTotal'])} dari ${teks(hasil['nilaiMaks'], '100')}\n${teks(hasil['jumlahBenar'])} dari ${teks(hasil['totalSoal'])} soal benar.'
                  '${hasil['pelanggaranBerat'] == true ? '\n\nKarena pelanggaran berat, nilai ini akan ditinjau Kepala Sekolah: bisa tetap, diulang lewat susulan, atau dibatalkan.' : ''}'
              : teks(hasil['pesan'], 'Jawaban belum terkirim.')),
          actions: [FilledButton(onPressed: () => Navigator.pop(c), child: const Text('OK'))],
        ),
      );
    }
    if (mounted) setState(() => _versi++);
  }

  Future<void> _ajukan(String jenis) async {
    final c = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text('Ajukan $jenis'),
        content: TextField(controller: c, maxLines: 3, decoration: const InputDecoration(labelText: 'Alasan')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Batal')),
          FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('Kirim')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final r = await jalankan(context, () async {
          // v1.120.0: pengajuan langsung di Supabase; belum siap -> Apps Script
          final sb = await rpcBelajar('uj_ajukan', {'p_tanda': teks(_s.data['tandaBelajar']), 'p_nama': _s.nama, 'p_id_ujian': _idUjian, 'p_id_mapel': widget.idMapel, 'p_alasan': c.text});
          if (sb != null) {
            if (teks(sb['galat']).isNotEmpty) throw ApiException(teks(sb['galat']));
            return sb;
          }
          return Api.instance('waUjianAjukan', [_s.idRombel, _s.nama, _idUjian, c.text]);
        }, teksProses: 'Mengirim pengajuan...');
    if (r.ok && mounted) {
      kabar(context, 'Pengajuan ${teks(peta(r.data)['jenis']).toLowerCase()} dikirim ke tutor.');
      setState(() => _versi++);
    }
  }

  /// Keterangan jadwal dari status ujian (jam buka, batas masuk, akses susulan/remedial, kunci, KKM).
  String _jadwalUjian(Map<String, dynamic> uj) {
    if (uj.isEmpty) return '';
    String jam(dynamic ms) {
      final n = angka(ms);
      if (n <= 0) return '';
      final w = DateTime.fromMillisecondsSinceEpoch(n);
      return '${w.hour.toString().padLeft(2, '0')}.${w.minute.toString().padLeft(2, '0')}';
    }

    final baris = <String>[];
    final akses = peta(uj['akses']), nanti = peta(uj['aksesNanti']);
    if (uj['terkunci'] == true) {
      baris.add('Ujian terkunci. Lapor ke pengawas untuk dibukakan.');
    } else if (uj['berlangsung'] == true) {
      baris.add('Ujian sedang berlangsung. Lanjutkan sebelum waktunya habis.');
    } else if (akses.isNotEmpty) {
      baris.add('Akses ${teks(akses['jenis'], 'ujian').toLowerCase()} dibuka ${teks(akses['mulai'])} s.d. ${teks(akses['selesai'])}.');
    } else if (nanti.isNotEmpty) {
      baris.add('Akses ${teks(nanti['jenis'], 'ujian').toLowerCase()} dibuka ${teks(nanti['mulai'])} s.d. ${teks(nanti['selesai'])}.');
    } else {
      final mulai = teks(uj['teksMulai']), batas = jam(uj['masukSampaiMs']);
      switch (teks(uj['fase'])) {
        case 'belum':
          if (mulai.isNotEmpty) baris.add('Ujian dibuka $mulai.${batas.isNotEmpty ? ' Masuk paling lambat pukul $batas.' : ''}');
        case 'masuk':
          baris.add(batas.isNotEmpty ? 'Ujian sudah dibuka. Masuk paling lambat pukul $batas.' : 'Ujian sudah dibuka.');
        case 'tutup':
          if (uj['sudahMengerjakan'] != true) baris.add('Waktu masuk ujian sudah ditutup${mulai.isNotEmpty ? ' (dibuka $mulai)' : ''}.');
      }
    }
    final aju = peta(uj['pengajuan']);
    if (teks(aju['teks']).isNotEmpty) baris.add(teks(aju['teks']));
    if (angka(uj['kkm']) > 0) baris.add('KKM ${angka(uj['kkm'])}.');
    return baris.join('\n');
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) Navigator.pop(context, _berubah);
      },
      child: Scaffold(
        appBar: AppBar(title: Text(teks(widget.item['judul']), overflow: TextOverflow.ellipsis)),
        body: Muatan<Map<String, dynamic>>(
          key: ValueKey(_versi),
          // v1.92.8 (E2): status dari Supabase bila sudah dihitung & masih segar; selain itu Apps Script
          muat: () async =>
              await rpcBelajar('uj_status', {'p_tanda': teks(_s.data['tandaBelajar']), 'p_nama': _s.nama, 'p_id_ujian': _idUjian, 'p_id_mapel': widget.idMapel}) ??
              peta(await Api.instance('waStatusUjian', [_idUjian, _s.idRombel, widget.idMapel, _s.nama])),
          bangun: (context, d, segarkan) {
            final uj = peta(d['uj']);
            _perluToken = uj['perluToken'] == true;
            _bolehWeb = uj['bolehWeb'] == true;
            _lokasiWajib = uj['lokasi'] is Map ? peta(uj['lokasi']) : null;
            _jadwalkanBuka(uj);
            final selesai = d['selesai'] == true;
            final pk = _pakta;
            if (!selesai && pk == null) return const Center(child: CircularProgressIndicator());
            if (!selesai && pk != null && pk['wajib'] == true && pk['sudah'] != true) {
              return PaktaIntegritas(
                idUjian: _idUjian,
                idMapel: widget.idMapel,
                mapel: widget.namaMapel,
                judul: teks(widget.item['judul']),
                teks: teks(pk['teks']),
                selesai: () => setState(() => _pakta = {...pk, 'sudah': true}),
              );
            }
            final tombol = teks(uj['tombol']);
            final info = [teks(uj['pesan']), teks(uj['teks']), teks(uj['info']), teks(d['pesan']), if (!selesai) _jadwalUjian(uj)]
                .where((x) => x.isNotEmpty)
                .toSet()
                .join('\n');
            final adaNilai = teks(d['nilaiTotal']).isNotEmpty;
            final menunggu = !selesai && teks(uj['fase']) == 'belum';
            return RefreshIndicator(
              onRefresh: segarkan,
              child: ListView(padding: const EdgeInsets.all(20), physics: const AlwaysScrollableScrollPhysics(), children: [
              Center(child: IkonBulat(Icons.quiz_rounded, warna: _warna('Ujian'), ukuran: 92)),
              const SizedBox(height: 16),
              Text(teks(widget.item['judul']), textAlign: TextAlign.center, style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
              const SizedBox(height: 6),
              Text(
                [
                  if (angka(d['jumlahSoal'] ?? widget.item['jumlahSoal']) > 0) '${angka(d['jumlahSoal'] ?? widget.item['jumlahSoal'])} soal',
                  if (angka(widget.item['durasiMenit']) > 0) '${angka(widget.item['durasiMenit'])} menit',
                ].join(' · '),
                textAlign: TextAlign.center,
                style: TextStyle(color: cs.onSurfaceVariant),
              ),
              const SizedBox(height: 20),
              // v1.57.0: nilai ditahan sampai biaya ujian dilunasi
              if (d['nilaiTertahan'] != null)
                Container(
                  padding: const EdgeInsets.all(18),
                  decoration: BoxDecoration(color: Colors.orange.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(Gaya.radius)),
                  child: Column(children: [
                    const Text('Nilai Anda', style: TextStyle(fontWeight: FontWeight.w600)),
                    const Text('**', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 40)),
                    Text(teks(peta(d['nilaiTertahan'])['pesan'], 'Nilai terbuka setelah biaya ujian dilunasi.'), textAlign: TextAlign.center),
                    const SizedBox(height: 8),
                    // v1.124.9: tombol bayar hanya bila memang ada biaya ujian yang belum lunas
                    if (peta(d['nilaiTertahan'])['bayar'] != false) FilledButton.icon(
                      onPressed: () async {
                        await Navigator.of(context).push(MaterialPageRoute(builder: (_) => const TagihanSiswaScreen()));
                        if (mounted) setState(() => _versi++);
                      },
                      icon: const Icon(Icons.payments_outlined),
                      label: const Text('Bayar biaya ujian'),
                    ),
                  ]),
                )
              else if (adaNilai)
                Container(
                  padding: const EdgeInsets.all(18),
                  decoration: BoxDecoration(color: cs.primary.withValues(alpha: 0.08), borderRadius: BorderRadius.circular(Gaya.radius)),
                  child: Column(children: [
                    Text('Nilai Anda', style: TextStyle(color: cs.onSurfaceVariant)),
                    Text('${d['nilaiTotal'] ?? '-'}', style: TextStyle(color: cs.primary, fontWeight: FontWeight.w800, fontSize: 40)),
                    Text('dari ${d['nilaiMaks'] ?? 100}', style: TextStyle(color: cs.onSurfaceVariant)),
                  ]),
                ),
              if (info.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 16), child: Text(info, textAlign: TextAlign.center)),
              if (menunggu)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                    const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)),
                    const SizedBox(width: 8),
                    Flexible(child: Text('Tetap di halaman ini. Tombol "Mulai ujian" muncul otomatis saat ujian dibuka.',
                        textAlign: TextAlign.center, style: TextStyle(fontSize: 12.5, color: cs.primary, fontWeight: FontWeight.w600))),
                  ]),
                ),
              const SizedBox(height: 20),
              if (!selesai && (uj.isEmpty || uj['bolehMulai'] == true || uj['berlangsung'] == true))
                FilledButton.icon(
                  style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(54)),
                  onPressed: _mulai,
                  icon: const Icon(Icons.play_arrow_rounded),
                  label: Text(uj['berlangsung'] == true ? 'Lanjutkan ujian' : 'Mulai ujian'),
                ),
              // v1.141.1: remedial sudah ditentukan tutor -> keterangan, bukan tombol ajukan
              if (tombol.isEmpty && uj['rencanaRemedial'] is Map) ...[
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(color: const Color(0xFFD97706).withValues(alpha: 0.10), borderRadius: BorderRadius.circular(14)),
                  child: Row(children: [
                    const Icon(Icons.assignment_late_rounded, color: Color(0xFFD97706)),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                          'Remedial sudah ditentukan tutor: ${teks(peta(uj['rencanaRemedial'])['bentuk']) == 'tugas' ? 'tugas "${teks(peta(uj['rencanaRemedial'])['judul'])}"' : 'ujian tertulis di aplikasi'}'
                          '${teks(peta(uj['rencanaRemedial'])['teksTanggal']).isEmpty ? '' : ', dikumpulkan ${teks(peta(uj['rencanaRemedial'])['teksTanggal'])}'}. Lihat rinciannya di beranda.',
                          style: const TextStyle(fontSize: 13)),
                    ),
                  ]),
                ),
              ],
              if (tombol.isNotEmpty) ...[
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(50)),
                  onPressed: () => _ajukan(tombol.startsWith('remedial') ? 'remedial' : 'susulan'),
                  icon: const Icon(Icons.assignment_late_rounded),
                  label: Text(tombol.startsWith('remedial') ? 'Ajukan remedial' : 'Ajukan susulan'),
                ),
              ],
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(color: const Color(0xFFE9A23B).withValues(alpha: 0.12), borderRadius: BorderRadius.circular(14)),
                child: Row(children: [
                  const Icon(Icons.info_rounded, color: Color(0xFFE9A23B)),
                  const SizedBox(width: 10),
                  Expanded(child: Text(kIsWeb && _bolehWeb
                      ? 'Ujian ini boleh lewat browser: tetap di layar penuh, jangan pindah tab atau membuka jendela lain. Pelanggaran dicatat dan bisa mengunci ujian.'
                      : kIsWeb
                          ? 'Ujian ini hanya lewat aplikasi TH.E-Course di ponsel Android.'
                          : 'Selama ujian jangan keluar dari aplikasi. Berpindah aplikasi dicatat dan bisa mengunci ujian.', style: const TextStyle(fontSize: 12.5))),
                ]),
              ),
            ]),
            );
          },
        ),
      ),
    );
  }
}

/// Layar mengerjakan ujian: soal pilihan ganda, penghitung waktu, deteksi keluar aplikasi.
class KerjakanUjianScreen extends StatefulWidget {
  const KerjakanUjianScreen({super.key, required this.idMapel, required this.idUjian, required this.judul, required this.kode, required this.data});
  final String idMapel;
  final String idUjian;
  final String judul;
  final String kode;
  final Map<String, dynamic> data;

  @override
  State<KerjakanUjianScreen> createState() => _KerjakanUjianScreenState();
}

class _KerjakanUjianScreenState extends State<KerjakanUjianScreen> with WidgetsBindingObserver {
  late final List<Map<String, dynamic>> _soal = daftar(widget.data['soal']).map(peta).toList();
  final Map<String, String> _jawab = {};
  final _halaman = PageController();
  int _idx = 0;
  Timer? _jam;
  Timer? _detak;
  int _sisaDetik = -1;
  int _akhirMs = 0;
  int _tambah = 0;
  bool _kirim = false;
  // v1.114.0: selisih jam server - jam HP (hitung mundur memakai jam server; jam HP yang disetel manual tidak berpengaruh)
  int _selisih = 0;
  bool _penuh = true;   // web: sedang layar penuh?
  int get _kiniMs => DateTime.now().millisecondsSinceEpoch + _selisih;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final durasi = angka(widget.data['durasiMenit']);
    final mulai = angka(widget.data['waktuMulaiMs']);
    final srv = angka(widget.data['sekarangMs']).toInt();
    if (srv > 0) _selisih = srv - DateTime.now().millisecondsSinceEpoch;
    _tambah = angka(widget.data['tambahMenit']);
    if (durasi > 0) {
      _akhirMs = (mulai > 0 ? mulai : _kiniMs) + durasi * 60000;
      _hitung(_akhirMs);
      _jam = Timer.periodic(const Duration(seconds: 1), (_) => _hitung(_akhirMs));
    }
    UjianAman.aman(true);   // v1.54.0: layar ujian tidak bisa di-screenshot / direkam
    // v1.86.0: layar terbagi seketika & jendela aplikasi lain di atas layar ujian
    UjianAman.pendengar = (jenis) {
      if (mounted && !_kirim && (jenis == 'layar_terbagi' || jenis == 'jendela_lain')) _laporPelanggaran(jenis);
    };
    // v1.114.0: ujian lewat browser -> penjaga web (pindah tab, fokus, layar penuh, ukuran jendela)
    if (kIsWeb) {
      _penuh = JagaWeb.layarPenuh;
      JagaWeb.mulai((jenis) {
        if (mounted && !_kirim) _laporPelanggaran(jenis);
      });
    }
    // v1.53.0: detak ke server (status tersambung di layar pengawas) + menerima tambahan waktu dari pengawas
    _kirimDetak();
    _detak = Timer.periodic(const Duration(seconds: 60), (_) => _kirimDetak());
  }

  Future<void> _kirimDetak() async {
    if (_kirim) return;
    try {
      final pd = await UjianAman.perangkat();
      // v1.92.8 (E1): detak langsung ke Supabase; Apps Script bila tidak tersedia
      final sb = await rpcBelajar('uj_detak', {
        'p_tanda': teks(SesiSiswa.instance.data['tandaBelajar']),
        'p_nama': SesiSiswa.instance.nama,
        'p_id_ujian': widget.idUjian,
        'p_perangkat': pd,
      });
      final d = sb ?? peta(await Api.instance('waUjianDetak', [widget.idUjian, SesiSiswa.instance.idRombel, SesiSiswa.instance.nama, widget.kode, pd], const Duration(seconds: 25)));
      if (!mounted || _kirim) return;
      if (d['perangkatLain'] == true) {
        _kirim = true;
        Navigator.pop(context, {'sukses': false, 'pesan': '${teks(d['pesan'], 'Ujian ini terdaftar di perangkat lain.')} Hubungi pengawas.'});
        return;
      }
      // v1.54.0: layar terbagi / jendela mengambang dihitung sebagai pelanggaran
      if (await UjianAman.layarTerbagi() && mounted && !_kirim) _laporPelanggaran('layar_terbagi');
      final t = angka(d['tambahMenit']);
      if (!mounted || d['sukses'] != true || _akhirMs == 0) return;
      if (t > _tambah) {
        _akhirMs += (t - _tambah) * 60000;
        kabar(context, 'Pengawas menambah waktu ${t - _tambah} menit.');
        _tambah = t;
      }
    } catch (_) {}
  }

  // v1.86.0: satu kejadian bisa memicu dua laporan (mis. layar terbagi di Android lama juga membuat aplikasi "pause").
  // Laporan dalam 5 detik setelah laporan sebelumnya tidak dihitung lagi.
  DateTime? _terakhirLapor;
  bool _baruDilapor() {
    final k = DateTime.now();
    final baru = _terakhirLapor != null && k.difference(_terakhirLapor!) < const Duration(seconds: 5);
    _terakhirLapor = k;
    return baru;
  }

  // v1.92.8 (E3b): laporan pelanggaran ke Supabase; Apps Script bila tidak tersedia / ditolak
  Future<dynamic> _lapor(String? jenis) async =>
      await rpcBelajar('uj_lapor', {
        'p_tanda': teks(SesiSiswa.instance.data['tandaBelajar']), 'p_nama': SesiSiswa.instance.nama, 'p_id_ujian': widget.idUjian,
        'p_id_mapel': widget.idMapel, 'p_kode': widget.kode, 'p_jenis': jenis ?? '',
      }) ??
      await Api.instance('waLaporPindahTab', [widget.idUjian, SesiSiswa.instance.idRombel, SesiSiswa.instance.nama, widget.kode, if (jenis != null) jenis]);

  void _laporPelanggaran(String jenis) {
    if (_baruDilapor()) return;
    AlarmUjian.mulai();
    Future<void>.delayed(const Duration(seconds: 1), AlarmUjian.henti);
    _lapor(jenis).then((r) {
      final d = peta(r);
      if (!mounted || _kirim) return;
      if (d['terkunci'] == true) {
        _tanganiKunci(d, 'Ujian terkunci karena pelanggaran berulang.');
      } else if (angka(d['percobaan']) > 0) {
        kabar(context, 'Peringatan: ${_namaPelanggaran(jenis)} '
            '(${angka(d['percobaan'])}/${angka(d['batasPercobaan'])}).${kIsWeb ? '' : ' Tutup aplikasi lain.'}', galat: true);
      }
    }).catchError((_) {});
  }

  String _namaPelanggaran(String jenis) => switch (jenis) {
        'jendela_lain' => 'jendela aplikasi lain terdeteksi di atas layar ujian',
        'layar_terbagi' => 'layar terbagi / jendela mengambang terdeteksi',
        'web_tab' => 'Anda pindah tab atau meninggalkan halaman ujian',
        'web_fokus' => 'jendela lain dibuka di atas halaman ujian',
        'web_layar_penuh' => 'Anda keluar dari layar penuh',
        'web_ukuran' => 'jendela browser diperkecil',
        _ => 'pelanggaran terdeteksi',
      };

  void _hitung(int akhirMs) {
    final s = ((akhirMs - _kiniMs) / 1000).floor();
    if (!mounted) return;
    setState(() {
      _sisaDetik = s < 0 ? 0 : s;
      if (kIsWeb) _penuh = JagaWeb.layarPenuh;
    });
    if (s <= 0 && !_kirim) _kirimJawaban(otomatis: true);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    AlarmUjian.henti(segera: true);
    UjianAman.aman(false);
    UjianAman.pendengar = null;
    if (kIsWeb) {
      JagaWeb.henti();
      JagaWeb.keluarLayarPenuh();
    }
    _jam?.cancel();
    _detak?.cancel();
    _halaman.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (kIsWeb) return;   // v1.114.0: di browser ditangani JagaWeb (visibilitychange/blur)
    if (state == AppLifecycleState.resumed) {
      AlarmUjian.henti();
      return;
    }
    if (state == AppLifecycleState.paused && !_kirim) {
      if (_baruDilapor()) return;
      AlarmUjian.mulai();
      _lapor(null).then((r) {
        final d = peta(r);
        if (!mounted) return;
        if (d['terkunci'] == true) {
          _tanganiKunci(d, 'Ujian terkunci karena Anda keluar dari aplikasi terlalu sering.');
        } else if (angka(d['percobaan']) > 0) {
          kabar(context, 'Peringatan: Anda keluar dari aplikasi (${angka(d['percobaan'])}/${angka(d['batasPercobaan'])}).', galat: true);
        }
      }).catchError((_) {});
    }
  }

  // v1.55.0: sanksi bertingkat. Pelanggaran berat -> jawaban dikirim otomatis apa adanya (ditinjau Kepala Sekolah).
  void _tanganiKunci(Map<String, dynamic> d, String dasar) {
    if (d['kirimOtomatis'] == true) {
      kabar(context, 'Pelanggaran berat: jawaban Anda dikirim otomatis dan akan ditinjau Kepala Sekolah.', galat: true);
      _kirimJawaban(otomatis: true, paksa: true);
      return;
    }
    _kirim = true;
    final ke = angka(d['kunciKe']);
    final pesan = d['perluPimpinan'] == true
        ? '$dasar Ini kunci ke-$ke, sehingga hanya bisa dibuka Koordinator Kurikulum, Kepala Sekolah, atau Admin. Lapor ke pengawas.'
        : '$dasar${ke > 0 ? ' (kunci ke-$ke)' : ''} Lapor ke pengawas untuk dibukakan.';
    Navigator.pop(context, {'sukses': false, 'pesan': pesan});
  }

  Future<void> _kirimJawaban({bool otomatis = false, bool paksa = false}) async {
    if (_kirim) return;
    if (!otomatis) {
      final kosong = _soal.length - _jawab.length;
      final ok = await konfirmasi(context, 'Kirim jawaban?', kosong > 0 ? 'Masih ada $kosong soal belum dijawab. Tetap kirim?' : 'Jawaban tidak bisa diubah setelah dikirim.', ya: 'Kirim');
      if (!ok || !mounted) return;
    }
    _kirim = true;
    _jam?.cancel();
    final pd = await UjianAman.perangkat();
    if (!mounted) return;
    RiwayatBelajar.instance.catatTulis();   // v1.92.0: riwayat sesudah ini dari jalur lama
    // v1.92.8 (E3a): kirim lewat Supabase bila sesi dimulai/tersedia di sana; selain itu (atau bila ditolak) Apps Script
    final r = await jalankan(context, () async => await rpcBelajar('uj_kirim', {
          'p_tanda': teks(SesiSiswa.instance.data['tandaBelajar']), 'p_nama': SesiSiswa.instance.nama, 'p_id_ujian': widget.idUjian,
          'p_id_mapel': widget.idMapel, 'p_kode': widget.kode, 'p_jawaban': _jawab, 'p_perangkat': pd, 'p_paksa': paksa,
        }) ?? await Api.instance('waSubmitUjian', [
          {
            'perangkat': pd,
            if (paksa) 'paksa': true,
            'idUjian': widget.idUjian,
            'idRombel': SesiSiswa.instance.idRombel,
            'idMapel': widget.idMapel,
            'nama': SesiSiswa.instance.nama,
            'kodeAkses': widget.kode,
            'jawaban': _jawab,
          }
        ]), teksProses: 'Mengirim jawaban...');
    if (!mounted) return;
    if (r.ok) {
      Navigator.pop(context, peta(r.data));
    } else {
      _kirim = false;
    }
  }

  String get _waktu {
    if (_sisaDetik < 0) return '';
    final m = _sisaDetik ~/ 60, d = _sisaDetik % 60;
    return '${m.toString().padLeft(2, '0')}:${d.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        if (await konfirmasi(context, 'Keluar dari ujian?', 'Jawaban belum terkirim. Anda bisa melanjutkan nanti selama waktu masih ada.', ya: 'Keluar') && context.mounted) {
          Navigator.pop(context);
        }
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(widget.judul, overflow: TextOverflow.ellipsis),
          actions: [
            if (_waktu.isNotEmpty)
              Container(
                margin: const EdgeInsets.only(right: 12),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                decoration: BoxDecoration(color: (_sisaDetik < 300 ? cs.error : cs.primary).withValues(alpha: 0.12), borderRadius: BorderRadius.circular(99)),
                child: Row(children: [
                  Icon(Icons.timer_rounded, size: 18, color: _sisaDetik < 300 ? cs.error : cs.primary),
                  const SizedBox(width: 4),
                  Text(_waktu, style: TextStyle(fontWeight: FontWeight.w800, color: _sisaDetik < 300 ? cs.error : cs.primary)),
                ]),
              ),
          ],
        ),
        body: Column(children: [
          // v1.114.0: ujian web di luar layar penuh -> ajakan kembali (permintaan layar penuh harus dari ketukan)
          if (kIsWeb && !_penuh)
            Material(
              color: cs.errorContainer,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
                child: Row(children: [
                  Icon(Icons.fullscreen_exit_rounded, color: cs.onErrorContainer),
                  const SizedBox(width: 10),
                  Expanded(child: Text('Ujian harus di layar penuh.', style: TextStyle(color: cs.onErrorContainer, fontWeight: FontWeight.w700))),
                  FilledButton(
                    onPressed: () {
                      JagaWeb.mintaLayarPenuh();
                      setState(() => _penuh = true);
                    },
                    child: const Text('Layar penuh'),
                  ),
                ]),
              ),
            ),
          SizedBox(
            height: 56,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              itemCount: _soal.length,
              separatorBuilder: (context, i) => const SizedBox(width: 6),
              itemBuilder: (context, i) {
                final dijawab = _jawab.containsKey(teks(_soal[i]['id']));
                return InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: () => _halaman.animateToPage(i, duration: const Duration(milliseconds: 250), curve: Curves.easeOut),
                  child: Container(
                    width: 40,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: i == _idx ? cs.primary : (dijawab ? cs.primary.withValues(alpha: 0.15) : cs.surfaceContainerLowest),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: i == _idx ? cs.primary : cs.outlineVariant),
                    ),
                    child: Text('${i + 1}', style: TextStyle(fontWeight: FontWeight.w800, color: i == _idx ? cs.onPrimary : null)),
                  ),
                );
              },
            ),
          ),
          Expanded(
            child: PageView.builder(
              controller: _halaman,
              itemCount: _soal.length,
              onPageChanged: (i) => setState(() => _idx = i),
              itemBuilder: (context, i) {
                final s = _soal[i];
                final id = teks(s['id']);
                final opsi = peta(s['opsi']);
                return ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 24), children: [
                  Text('Soal ${i + 1} dari ${_soal.length}', style: TextStyle(color: cs.onSurfaceVariant)),
                  const SizedBox(height: 8),
                  Text(_teksHtml(teks(s['pertanyaan'])), style: const TextStyle(fontSize: 16.5, height: 1.5, fontWeight: FontWeight.w600)),
                  const SizedBox(height: 16),
                  for (final e in opsi.entries)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Material(
                        color: _jawab[id] == e.key ? cs.primary.withValues(alpha: 0.12) : cs.surfaceContainerLowest,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: BorderSide(color: _jawab[id] == e.key ? cs.primary : cs.outlineVariant, width: _jawab[id] == e.key ? 2 : 1)),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(16),
                          onTap: () => setState(() => _jawab[id] = e.key),
                          child: Padding(
                            padding: const EdgeInsets.all(14),
                            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              CircleAvatar(
                                radius: 14,
                                backgroundColor: _jawab[id] == e.key ? cs.primary : cs.surfaceContainerHighest,
                                child: Text(e.key, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: _jawab[id] == e.key ? cs.onPrimary : cs.onSurface)),
                              ),
                              const SizedBox(width: 12),
                              Expanded(child: Text(_teksHtml('${e.value}'), style: const TextStyle(fontSize: 15, height: 1.4))),
                            ]),
                          ),
                        ),
                      ),
                    ),
                ]);
              },
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
              child: Row(children: [
                if (_idx > 0)
                  OutlinedButton.icon(
                    onPressed: () => _halaman.previousPage(duration: const Duration(milliseconds: 250), curve: Curves.easeOut),
                    icon: const Icon(Icons.chevron_left_rounded),
                    label: const Text('Sebelumnya'),
                  ),
                const Spacer(),
                if (_idx < _soal.length - 1)
                  FilledButton.icon(
                    onPressed: () => _halaman.nextPage(duration: const Duration(milliseconds: 250), curve: Curves.easeOut),
                    icon: const Icon(Icons.chevron_right_rounded),
                    label: const Text('Berikutnya'),
                  )
                else
                  FilledButton.icon(
                    style: FilledButton.styleFrom(backgroundColor: Colors.green),
                    onPressed: _kirim ? null : () => _kirimJawaban(),
                    icon: const Icon(Icons.send_rounded),
                    label: Text('Kirim (${_jawab.length}/${_soal.length})'),
                  ),
              ]),
            ),
          ),
        ]),
      ),
    );
  }
}
