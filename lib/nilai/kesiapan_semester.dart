import 'dart:async';

import 'package:flutter/material.dart';

import '../api.dart';
import '../penanda.dart' show keuBaca, muatBelumDinilai;
import '../screens/belum_dinilai.dart';
import '../screens/mapel_detail.dart';
import '../screens/tahun_ajaran.dart';
import '../screens/ujian.dart' show KotakUjianScreen, muatKotakUjian;
import '../session.dart';
import '../theme.dart';
import '../widgets.dart';
import 'nilai.dart';
import 'nilai_unit.dart';

// v1.186.0: Kesiapan Semester. Satu halaman untuk hal yang belum tuntas di semester berjalan dan persiapan semester berikutnya;
// tiap baris membuka layar tempat menuntaskannya. Pemeriksaan yang gagal dimuat tidak pernah ditampilkan sebagai tuntas.

String? get _t => Sesi.instance.token;

const _bulan = ['Januari', 'Februari', 'Maret', 'April', 'Mei', 'Juni', 'Juli', 'Agustus', 'September', 'Oktober', 'November', 'Desember'];
String tanggalPanjang(String iso) {
  final d = DateTime.tryParse(iso);
  return d == null ? iso : '${d.day} ${_bulan[d.month - 1]} ${d.year}';
}

/// Ringkasan semester dari Supabase; null bila tidak tersedia.
Future<Map<String, dynamic>?> muatSemester() => keuBaca(_t, 'nl_staf_semester', {});

/// Satu baris di dalam pemeriksaan. [kelas] -> leger mapel; [idMapel] -> konten mapel.
class BarisHal {
  const BarisHal(this.judul, this.ket, {this.angkaTeks = '', this.kelas, this.idMapel = '', this.namaMapel = '', this.namaRombel = ''});
  final String judul, ket, angkaTeks, idMapel, namaMapel, namaRombel;
  final Map<String, dynamic>? kelas;
}

enum StatusHal { memuat, gagal, tuntas, belum, periksa }

/// Satu pemeriksaan. [jumlah] null = belum/tidak bisa diperiksa.
class HalSemester {
  const HalSemester(this.id, this.judul, this.ikon,
      {required this.jumlah, this.satuan = '', this.saran = '', this.baris = const [], this.wajib = true, this.berikut = false, this.memuat = false, this.tujuan = ''});
  final String id, judul, satuan, saran;
  final IconData ikon;
  final int? jumlah;
  final List<BarisHal> baris;

  /// false = mungkin memang wajar (mis. mapel tatap muka), cukup diperiksa.
  final bool wajib;

  /// true = persiapan semester berikutnya.
  final bool berikut;
  final bool memuat;

  /// Layar yang dibuka tombolnya bila tidak punya baris.
  final String tujuan;

  StatusHal get status => memuat
      ? StatusHal.memuat
      : jumlah == null
          ? StatusHal.gagal
          : jumlah == 0
              ? StatusHal.tuntas
              : (wajib ? StatusHal.belum : StatusHal.periksa);
}

/// "Ani, Budi, Cici dan 4 lainnya"; semua siswa kelas -> "Semua siswa (18)".
String namaRingkas(List<String> nama, int siswa) {
  if (siswa > 1 && nama.length >= siswa) return 'Semua siswa ($siswa)';
  if (nama.length <= 5) return nama.join(', ');
  return '${nama.take(4).join(', ')} dan ${nama.length - 4} lainnya';
}

/// Susun pemeriksaan dari ringkasan [d] dan tiga pemeriksaan tambahan (null = gagal, kecuali namanya ada di [memuat]).
List<HalSemester> susunHal(Map<String, dynamic> d,
    {Map<String, dynamic>? belumDinilai, Map<String, dynamic>? nilaiUnit, Map<String, dynamic>? kotak, Set<String> memuat = const {}, Map<String, String> namaRombel = const {}}) {
  final nilai = daftar(d['nilai']).map(peta).toList();
  List<String> nama(Object? v) => daftar(v).map((x) => teks(x)).toList();

  HalSemester perKelas(String id, String kunci, String judul, IconData ikon, String satuan, String saran, {bool wajib = true}) {
    var n = 0;
    final baris = <BarisHal>[];
    for (final k in nilai) {
      final siswa = nama(k[kunci]);
      if (siswa.isEmpty) continue;
      n += siswa.length;
      final kelas = peta(k['kelas']);
      final tutor = teks(kelas['namaTutor']);
      baris.add(BarisHal('${teks(kelas['namaRombel'])} · ${teks(kelas['namaMapel'])}', '${namaRingkas(siswa, angka(k['siswa']))}${tutor.isEmpty ? '' : '\nTutor: $tutor'}',
          angkaTeks: '${siswa.length}', kelas: kelas));
    }
    return HalSemester(id, judul, ikon, jumlah: n, satuan: satuan, saran: saran, baris: baris, wajib: wajib);
  }

  final gagal = daftar(d['gagal']).map(peta).toList();
  final wali = nama(d['wali']);
  final hBdn = belumDinilai == null ? null : angka(belumDinilai['total']);
  final unit = nilaiUnit == null ? null : daftar(nilaiUnit['data']).length;
  final h = peta(kotak?['hitung']);
  final ujian = kotak == null ? null : daftar(kotak['remedial']).length + angka(h['menungguAdmin']) + angka(h['siapDibuka']) + angka(h['menungguPutusan']);
  final mulai = teks(d['mulaiBerikut']);
  final ganjil = teks(peta(d['periode'])['semester']) != 'Genap';
  final materi = daftar(d['materi']).map(peta).toList();

  return [
    HalSemester('gagal', 'Input nilai yang gagal tersimpan', Icons.sync_problem_rounded,
        jumlah: gagal.fold<int>(0, (a, g) => a + daftar(g['siswa']).length),
        satuan: 'nilai',
        wajib: gagal.any((g) => daftar(g['siswa']).any((x) => peta(x)['kini'] == null)),
        saran: 'Tutor pernah mengisi nilai ini, tetapi gagal tersimpan. Cocokkan dengan tutornya, lalu isi lagi. Bila nilai yang tercatat sekarang sudah benar, abaikan.',
        baris: [
          for (final g in gagal)
            BarisHal('${teks(peta(g['kelas'])['namaRombel'])} · ${teks(peta(g['kelas'])['namaMapel'])} · ${teks(g['jenis'])}',
                '${daftar(g['siswa']).map(peta).map((x) => '${teks(x['nama'])}: diisi ${teks(x['nilai'])}, tercatat ${x['kini'] == null ? 'kosong' : teks(x['kini'])}').join('\n')}\nDiisi ${tanggalPanjang(teks(g['tanggal']))}',
                angkaTeks: '${daftar(g['siswa']).length}', kelas: peta(g['kelas'])),
        ]),
    perKelas('uas', 'uas', 'Nilai UAS kosong', Icons.edit_note_rounded, 'nilai', 'Buka kelasnya, lalu ketuk Input UAS.'),
    perKelas('uts', 'uts', 'Nilai UTS kosong', Icons.edit_note_rounded, 'nilai', 'Buka kelasnya, lalu ketuk Input UTS.'),
    HalSemester('bdn', 'Jawaban diskusi belum dinilai', Icons.rate_review_outlined,
        jumlah: hBdn, satuan: 'jawaban', memuat: memuat.contains('bdn'), saran: 'Dinilai tutor, atau oleh Admin lewat nilai otomatis.', tujuan: 'bdn'),
    HalSemester('unit', 'Nilai unit menunggu konfirmasi', Icons.assignment_turned_in_outlined,
        jumlah: unit, satuan: 'unggahan', memuat: memuat.contains('unit'), saran: 'Belum masuk rapor sebelum dikonfirmasi.', tujuan: 'unit'),
    HalSemester('ujian', 'Remedial dan permohonan ujian', Icons.assignment_late_outlined,
        jumlah: ujian, satuan: 'menunggu', memuat: memuat.contains('ujian'), saran: 'Putuskan sebelum semester berganti.', tujuan: 'ujian'),
    HalSemester('wali', 'Rombel tanpa wali kelas', Icons.supervisor_account_outlined,
        jumlah: wali.length, satuan: 'rombel', saran: 'Nama wali kelas dicetak di rapor: ${wali.join(', ')}.', tujuan: 'wali'),
    perKelas('diskusi', 'diskusi', 'Siswa tanpa nilai diskusi', Icons.forum_outlined, 'nilai',
        'Nilai akhirnya masih sementara, dihitung dari UTS dan UAS saja. Wajar untuk mapel yang memang tanpa diskusi online.',
        wajib: false),
    perKelas('kkm', 'kkm', 'Nilai akhir di bawah KKM', Icons.trending_down_rounded, 'nilai', 'Pastikan sudah diberi remedial sebelum rapor dicetak.', wajib: false),
    if (ganjil) ...[
      HalSemester('kalender', 'Kalender semester berikutnya', Icons.event_note_outlined,
          berikut: true, jumlah: mulai.isEmpty ? 1 : 0, satuan: 'belum diisi', saran: 'Tanggal sesi semester berikutnya belum ada.', tujuan: 'ta'),
      HalSemester('materi', 'Mapel tanpa materi semester berikutnya', Icons.menu_book_outlined,
          berikut: true,
          wajib: false,
          jumlah: materi.length,
          satuan: 'mapel',
          saran: 'Lewati bila mapel itu memang hanya tatap muka.',
          baris: [
            for (final m in materi)
              () {
                final r = namaRombel[teks(m['idRombel'])] ?? teks(m['idRombel']).replaceFirst('ROM-', '').replaceFirst('KELAS', '');
                return BarisHal('$r · ${teks(m['namaMapel'])}', '', idMapel: teks(m['idMapel']), namaMapel: teks(m['namaMapel']), namaRombel: r);
              }(),
          ]),
    ],
  ];
}

class KesiapanSemesterScreen extends StatefulWidget {
  const KesiapanSemesterScreen({super.key});

  @override
  State<KesiapanSemesterScreen> createState() => _KesiapanSemesterScreenState();
}

class _KesiapanSemesterScreenState extends State<KesiapanSemesterScreen> {
  Map<String, dynamic>? _d, _bdn, _unit, _kotak;
  bool _muat = true;
  Set<String> _memuat = {};
  int _urut = 0;

  @override
  void initState() {
    super.initState();
    unawaited(_periksa());
  }

  Future<void> _periksa() async {
    final no = ++_urut;
    setState(() {
      _muat = true;
      _memuat = {'bdn', 'unit', 'ujian'};
    });
    Future<void> ambil(String id, Future<Map<String, dynamic>> Function() f, void Function(Map<String, dynamic>?) simpan) async {
      Map<String, dynamic>? h;
      try {
        h = await f();
      } catch (_) {
        h = null; // tampil "belum bisa diperiksa"
      }
      if (!mounted || no != _urut) return;
      setState(() {
        simpan(h);
        _memuat.remove(id);
      });
    }

    await Future.wait([
      () async {
        final d = await muatSemester();
        if (!mounted || no != _urut) return;
        setState(() {
          _d = d;
          _muat = false;
        });
      }(),
      ambil('bdn', () => muatBelumDinilai(_t), (h) => _bdn = h),
      ambil('unit', () async => peta(await Api.instance('waStafNilaiUnitDaftar', [_t, <String, dynamic>{}])), (h) => _unit = h),
      ambil('ujian', muatKotakUjian, (h) => _kotak = h),
    ]);
  }

  Future<void> _buka(Widget layar, [String judulBungkus = '']) async {
    await Navigator.of(context)
        .push(MaterialPageRoute(builder: (_) => judulBungkus.isEmpty ? layar : Scaffold(appBar: AppBar(title: Text(judulBungkus)), body: layar)));
    if (mounted) await _periksa(); // yang baru dituntaskan langsung hilang dari daftar
  }

  void _bukaBaris(BarisHal b) {
    final k = b.kelas;
    if (k != null) {
      _buka(RekapNilaiScreen(kelas: k, peran: peta(_d?['peran'])));
    } else {
      _buka(MapelDetailScreen(idMapel: b.idMapel, namaMapel: b.namaMapel, namaRombel: b.namaRombel));
    }
  }

  void _bukaTujuan(String t) {
    switch (t) {
      case 'bdn':
        _buka(const BelumDinilaiScreen(), 'Belum Dinilai');
      case 'unit':
        _buka(const NilaiUnitScreen());
      case 'ujian':
        _buka(const KotakUjianScreen(), 'Kotak Ujian');
      case 'wali':
        _buka(const WaliKelasScreen(), 'Wali Kelas');
      case 'ta':
        _buka(const TahunAjaranScreen(), 'Tahun Ajaran');
      case 'rapor':
        _buka(const NilaiRaporScreen(), 'Nilai & Rapor');
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = _d;
    if (d == null) {
      return _muat
          ? const Center(child: CircularProgressIndicator())
          : ListView(padding: const EdgeInsets.all(16), children: [
              const Kosong(pesan: 'Data semester belum bisa diperiksa. Periksa koneksi, atau coba beberapa menit lagi.', ikon: Icons.cloud_off_rounded),
              Center(child: FilledButton.tonalIcon(onPressed: _periksa, icon: const Icon(Icons.refresh_rounded), label: const Text('Coba lagi'))),
            ]);
    }
    final hal = susunHal(d,
        belumDinilai: _bdn,
        nilaiUnit: _unit,
        kotak: _kotak,
        memuat: _memuat,
        namaRombel: {for (final m in Sesi.instance.mapel) teks(m['idRombel']): teks(m['namaRombel'])});
    return RefreshIndicator(
      onRefresh: _periksa,
      child: DaftarHalSemester(
        d: d,
        hal: hal,
        memeriksa: _muat || _memuat.isNotEmpty,
        bolehKalender: Sesi.instance.isAdmin,
        onUlang: _periksa,
        onBaris: _bukaBaris,
        onTujuan: _bukaTujuan,
      ),
    );
  }
}

/// Tampilan hasil pemeriksaan (tanpa akses server, supaya bisa diuji).
class DaftarHalSemester extends StatelessWidget {
  const DaftarHalSemester(
      {super.key, required this.d, required this.hal, required this.onBaris, required this.onTujuan, required this.onUlang, this.memeriksa = false, this.bolehKalender = true});
  final Map<String, dynamic> d;
  final List<HalSemester> hal;
  final bool memeriksa, bolehKalender;
  final VoidCallback onUlang;
  final void Function(BarisHal) onBaris;
  final void Function(String) onTujuan;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final per = peta(d['periode']);
    final genap = teks(per['semester']) == 'Genap';
    final mulai = teks(d['mulaiBerikut']);
    final hari = d['hariLagi'] == null ? null : angka(d['hariLagi']);
    int n(StatusHal s) => hal.where((h) => h.status == s).length;
    final belum = n(StatusHal.belum), periksa = n(StatusHal.periksa), gagal = n(StatusHal.gagal), memuat = n(StatusHal.memuat);
    final beres = belum + periksa + gagal + memuat == 0;
    final kini = hal.where((h) => !h.berikut).toList(), berikut = hal.where((h) => h.berikut).toList();
    final w = DateTime.fromMillisecondsSinceEpoch(angka(d['dihitung']));
    String dua(int x) => x.toString().padLeft(2, '0');

    return ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 32), children: [
      Card(
        color: belum > 0 ? cs.errorContainer : cs.primaryContainer,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(
                belum > 0
                    ? '$belum hal belum tuntas'
                    : memuat > 0
                        ? 'Sedang memeriksa...'
                        : beres
                            ? 'Semua sudah tuntas'
                            : 'Tidak ada yang wajib dituntaskan',
                style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800)),
            const SizedBox(height: 4),
            Text([
              'Semester ${teks(per['semester'])} ${teks(per['tahun'])}',
              if (periksa > 0) '$periksa hal perlu diperiksa',
              if (gagal > 0) '$gagal pemeriksaan belum berhasil',
            ].join(' · ')),
            if (hari != null) ...[
              const SizedBox(height: 8),
              Text(hari > 0 ? 'Semester Genap mulai $hari hari lagi (${tanggalPanjang(mulai)}).' : 'Semester Genap mulai ${tanggalPanjang(mulai)}.', style: const TextStyle(fontWeight: FontWeight.w700)),
              const SizedBox(height: 2),
              const Text('Sejak hari itu semester ini diarsipkan otomatis, dan UTS/UAS-nya tidak bisa lagi diisi lewat tombol Input di Nilai & Rapor.', style: TextStyle(fontSize: 12.5)),
            ],
          ]),
        ),
      ),
      Row(children: [
        Expanded(
          child: Text('Nilai per ${dua(w.day)}/${dua(w.month)} ${dua(w.hour)}.${dua(w.minute)}${d['basi'] == true ? ' · perubahan terakhir sedang dihitung, periksa lagi beberapa menit' : ''}',
              style: TextStyle(fontSize: 12, color: d['basi'] == true ? cs.error : cs.onSurfaceVariant)),
        ),
        memeriksa
            ? const Padding(padding: EdgeInsets.all(14), child: SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)))
            : TextButton.icon(onPressed: onUlang, icon: const Icon(Icons.refresh_rounded, size: 18), label: const Text('Periksa ulang')),
      ]),
      JudulBagian('Tuntaskan Semester ${teks(per['semester'])}', sub: 'Ketuk satu baris untuk membuka tempat menyelesaikannya'),
      for (final h in kini) _kartu(context, h),
      JudulBagian(genap ? 'Siapkan tahun ajaran baru' : 'Siapkan Semester Genap'),
      for (final h in berikut) _kartu(context, h),
      if (genap)
        Card(
          child: Column(children: [
            ListTile(
              leading: const Icon(Icons.trending_up_rounded, color: Gaya.ungu),
              title: const Text('Kenaikan kelas dan kelulusan'),
              subtitle: const Text('Ditetapkan dari layar rapor tiap rombel'),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: () => onTujuan('rapor'),
            ),
            if (bolehKalender)
              ListTile(
                leading: const Icon(Icons.event_note_outlined, color: Gaya.ungu),
                title: const Text('Kalender tahun ajaran baru'),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: () => onTujuan('ta'),
              ),
          ]),
        ),
    ]);
  }

  Widget _kartu(BuildContext context, HalSemester h) {
    final cs = Theme.of(context).colorScheme;
    final (warna, label) = switch (h.status) {
      StatusHal.tuntas => (Colors.green, 'Tuntas'),
      StatusHal.belum => (cs.error, '${h.jumlah} ${h.satuan}'),
      StatusHal.periksa => (const Color(0xFFB87400), '${h.jumlah} ${h.satuan}'),
      StatusHal.gagal => (cs.outline, 'Belum bisa diperiksa'),
      StatusHal.memuat => (cs.outline, 'Memeriksa...'),
    };
    final ikon = Icon(h.status == StatusHal.tuntas ? Icons.check_circle_rounded : h.ikon, color: warna);
    final judul = Text(h.judul, style: const TextStyle(fontWeight: FontWeight.w700));
    final lencana = Align(alignment: Alignment.centerLeft, child: Padding(padding: const EdgeInsets.only(top: 4), child: Lencana(label, warna: warna)));
    final adaIsi = h.status == StatusHal.belum || h.status == StatusHal.periksa;
    final boleh = h.tujuan.isNotEmpty && (h.tujuan != 'ta' || bolehKalender);

    if (adaIsi && h.baris.isNotEmpty) {
      return Card(
        clipBehavior: Clip.antiAlias,
        child: ExpansionTile(
          key: PageStorageKey('hal-${h.id}'),
          leading: ikon,
          title: judul,
          subtitle: lencana,
          shape: const Border(),
          children: [
            Padding(padding: const EdgeInsets.fromLTRB(16, 0, 16, 8), child: Align(alignment: Alignment.centerLeft, child: Text(h.saran, style: const TextStyle(fontSize: 12.5)))),
            for (final b in h.baris)
              ListTile(
                dense: true,
                title: Text(b.judul, style: const TextStyle(fontWeight: FontWeight.w600)),
                subtitle: b.ket.isEmpty ? null : Text(b.ket),
                trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                  if (b.angkaTeks.isNotEmpty) Text(b.angkaTeks, style: TextStyle(fontWeight: FontWeight.w800, color: warna)),
                  const Icon(Icons.chevron_right_rounded),
                ]),
                onTap: () => onBaris(b),
              ),
          ],
        ),
      );
    }
    return Card(
      child: ListTile(
        leading: ikon,
        title: judul,
        subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          lencana,
          if (adaIsi && h.saran.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 4), child: Text(h.saran, style: const TextStyle(fontSize: 12.5))),
        ]),
        // gagal diperiksa: layarnya tetap bisa dibuka
        trailing: boleh && h.status != StatusHal.tuntas ? const Icon(Icons.chevron_right_rounded) : null,
        onTap: boleh && h.status != StatusHal.tuntas ? () => onTujuan(h.tujuan) : null,
      ),
    );
  }
}

/// Pengingat di beranda Admin & Kepala Sekolah: 30 hari menjelang semester berikutnya, hanya bila ada yang wajib dituntaskan.
class KartuKesiapanSemester extends StatefulWidget {
  const KartuKesiapanSemester({super.key, required this.onBuka});
  final VoidCallback onBuka;

  static bool boleh(String peran) => peran == 'Admin' || peran == 'Kepala Sekolah';

  /// Teks pengingat; kosong = tidak perlu tampil.
  static String isi(Map<String, dynamic>? d) {
    if (d == null || d['hariLagi'] == null) return '';
    final hari = angka(d['hariLagi']);
    if (hari < 0 || hari > 30) return '';
    // tiga pemeriksaan lain hanya dimuat di halamannya
    final n = susunHal(d).where((h) => h.status == StatusHal.belum).length;
    if (n == 0) return '';
    return '${hari == 0 ? 'Semester Genap mulai hari ini' : 'Semester Genap mulai $hari hari lagi'}. Sedikitnya $n hal belum tuntas.';
  }

  @override
  State<KartuKesiapanSemester> createState() => _KartuKesiapanSemesterState();
}

class _KartuKesiapanSemesterState extends State<KartuKesiapanSemester> {
  String _teks = '';

  @override
  void initState() {
    super.initState();
    unawaited(() async {
      final t = KartuKesiapanSemester.isi(await muatSemester());
      if (mounted && t.isNotEmpty) setState(() => _teks = t);
    }());
  }

  @override
  Widget build(BuildContext context) {
    if (_teks.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Card(
        color: Theme.of(context).colorScheme.errorContainer,
        child: ListTile(
          leading: const Icon(Icons.event_available_rounded),
          title: const Text('Kesiapan Semester', style: TextStyle(fontWeight: FontWeight.w800)),
          subtitle: Text(_teks),
          trailing: const Icon(Icons.chevron_right_rounded),
          onTap: widget.onBuka,
        ),
      ),
    );
  }
}
