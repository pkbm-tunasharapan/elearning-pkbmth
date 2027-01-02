import 'dart:async';

import 'package:flutter/material.dart';

import '../absensi/umum.dart' show mintaTeks;
import '../api.dart';
import '../penanda.dart' show keuBaca, muatBelumDinilai;
import '../induk/induk.dart' show DataIndukScreen;
import '../jadwal/pengampu.dart';
import '../screens/belum_dinilai.dart';
import '../screens/ganda.dart' show GandaScreen;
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
// v1.187.0: tiga tahap berurutan: tuntaskan semester -> siapkan semester berikutnya -> Tutup Semester. Hal yang memang wajar
// (mis. mapel tatap muka tanpa diskusi) ditandai Admin "sudah diperiksa" beserta alasannya. Selama semester lama belum ditutup,
// halaman ini tetap memeriksa semester itu walau semester berikutnya sudah berjalan.
// v1.205.2: selama nilai yang baru disimpan masih dihitung ulang (basi), alasannya ditulis di tombol dan halaman memeriksa sendiri sampai selesai.

String? get _t => Sesi.instance.token;

const _bulan = ['Januari', 'Februari', 'Maret', 'April', 'Mei', 'Juni', 'Juli', 'Agustus', 'September', 'Oktober', 'November', 'Desember'];
String tanggalPanjang(String iso) {
  final d = DateTime.tryParse(iso);
  return d == null ? iso : '${d.day} ${_bulan[d.month - 1]} ${d.year}';
}

/// Ringkasan semester dari Supabase; null bila tidak tersedia.
Future<Map<String, dynamic>?> muatSemester() => keuBaca(_t, 'nl_staf_semester', {});

/// Semester yang harus ditutup, tanda "sudah diperiksa", dan keadaan arsipnya (TutupSemester.gs).
Future<Map<String, dynamic>> muatStatusSemester() async => peta(await Api.instance('waStafSemesterStatus', [_t]));

/// Semester Genap 2026/2027 -> "Semester Genap 2026/2027".
String namaSemester(Object? per) => 'Semester ${teks(peta(per)['semester'])} ${teks(peta(per)['tahun'])}';

String _isiRombel(dynamic x) => '${angka(peta(x)['absensi'])} absensi, ${angka(peta(x)['diskusi'])} nilai diskusi';

/// Satu baris di dalam pemeriksaan. [kelas] -> leger mapel; [idMapel] -> konten mapel; [tujuan] -> layar lain.
class BarisHal {
  const BarisHal(this.judul, this.ket, {this.angkaTeks = '', this.kelas, this.idMapel = '', this.namaMapel = '', this.namaRombel = '', this.tujuan = '', this.data = const {}});
  final Map<String, dynamic> data;
  final String judul, ket, tujuan, angkaTeks, idMapel, namaMapel, namaRombel;
  final Map<String, dynamic>? kelas;
}

enum StatusHal { memuat, gagal, tuntas, belum, ditandai }

/// Satu pemeriksaan. [jumlah] null = belum/tidak bisa diperiksa.
class HalSemester {
  const HalSemester(this.id, this.judul, this.ikon,
      {required this.jumlah, this.satuan = '', this.saran = '', this.baris = const [], this.tanda = const {}, this.berikut = false, this.memuat = false, this.tujuan = ''});
  final String id, judul, satuan, saran;
  final IconData ikon;
  final int? jumlah;
  final List<BarisHal> baris;

  /// Tanda "sudah diperiksa" dari Admin: {alasan, jumlah, oleh}. Gugur bila jumlahnya bertambah.
  final Map<String, dynamic> tanda;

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
              : (tanda.isNotEmpty && jumlah! <= angka(tanda['jumlah']) ? StatusHal.ditandai : StatusHal.belum);
  bool get beres => status == StatusHal.tuntas || status == StatusHal.ditandai;
}

/// "Ani, Budi, Cici dan 4 lainnya"; semua siswa kelas -> "Semua siswa (18)".
String namaRingkas(List<String> nama, int siswa) {
  if (siswa > 1 && nama.length >= siswa) return 'Semua siswa ($siswa)';
  if (nama.length <= 5) return nama.join(', ');
  return '${nama.take(4).join(', ')} dan ${nama.length - 4} lainnya';
}

/// Susun pemeriksaan dari ringkasan [d] dan tiga pemeriksaan tambahan (null = gagal, kecuali namanya ada di [memuat]).
List<HalSemester> susunHal(Map<String, dynamic> d,
    {Map<String, dynamic>? belumDinilai, Map<String, dynamic>? nilaiUnit, Map<String, dynamic>? kotak, Map<String, dynamic>? rombel, Set<String> memuat = const {}, Map<String, String> namaRombel = const {}, Map<String, dynamic> kecuali = const {}}) {
  final nilai = daftar(d['nilai']).map(peta).toList();
  List<String> nama(Object? v) => daftar(v).map((x) => teks(x)).toList();

  HalSemester perKelas(String id, String kunci, String judul, IconData ikon, String satuan, String saran) {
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
    return HalSemester(id, judul, ikon, jumlah: n, satuan: satuan, saran: saran, baris: baris, tanda: peta(kecuali[id]));
  }

  final gagal = daftar(d['gagal']).map(peta).toList();
  final wali = nama(d['wali']);
  final hBdn = belumDinilai == null ? null : angka(belumDinilai['total']);
  final unit = d['unit'] != null
      ? angka(d['unit'])
      : nilaiUnit == null ? null : daftar(nilaiUnit['data']).length;
  final h = peta(kotak?['hitung']);
  final ujian = kotak == null ? null : daftar(kotak['remedial']).length + angka(h['menungguAdmin']) + angka(h['siapDibuka']) + angka(h['menungguPutusan']);
  final mulai = teks(d['mulaiBerikut']);
  final ganjil = teks(peta(d['periode'])['semester']) != 'Genap';
  final materi = daftar(d['materi']).map(peta).toList();
  // semester lama: sudah ikut di [d]; semester berjalan: dimuat terpisah
  final beda = d['rombel'] != null
      ? daftar(d['rombel']).map(peta).toList()
      : rombel == null ? null : daftar(rombel['data']).map(peta).toList();

  return [
    HalSemester('rombel', 'Rombel siswa tidak cocok', Icons.swap_horiz_rounded,
        jumlah: beda?.length,
        satuan: 'siswa',
        tanda: peta(kecuali['rombel']),
        memuat: d['rombel'] == null && memuat.contains('rombel'),
        saran: 'Pastikan rombel yang benar lebih dulu, karena nilai dan rapor mengikuti rombel. Bila akunnya yang tertinggal, tekan Samakan di Sinkron & Data Ganda. Bila riwayatnya yang tertinggal, ketuk namanya untuk memindahkan. Bila datanya masih di mapel rombel lain, lengkapi absensi dan nilai diskusi di mapel rombel sekarang, karena rapor hanya membaca mapel itu. Bila rombelnya memang benar, tandai sudah diperiksa.',
        baris: [
          for (final s in beda ?? const <Map<String, dynamic>>[])
            BarisHal(
                teks(s['nama']),
                [
                  'Data Induk ${teks(s['induk'])}, akun belajar ${teks(s['akun'])}',
                  for (final r in daftar(s['riwayat']).map(peta)) '${angka(r['jumlah'])} absensi dan diskusi masih tercatat di ${teks(r['nama'])}',
                  if (teks(s['aktif']).isNotEmpty)
                    s['sana'] == null
                        ? 'Terakhir belajar di mapel ${teks(s['aktif'])} (${angka(s['jumlahAktif'])} absensi)'
                        : 'Di mapel ${teks(s['akun'])}: ${_isiRombel(s['sini'])}. Di mapel ${teks(s['aktif'])}: ${_isiRombel(s['sana'])}',
                ].join('\n'),
                data: s,
                tujuan: s['bedaAkun'] == true ? 'ganda' : daftar(s['riwayat']).isNotEmpty ? 'riwayat' : 'induk'),
        ]),
    HalSemester('gagal', 'Input nilai yang gagal tersimpan', Icons.sync_problem_rounded,
        jumlah: gagal.fold<int>(0, (a, g) => a + daftar(g['siswa']).length),
        satuan: 'nilai',
        tanda: peta(kecuali['gagal']),
        saran: 'Tutor pernah mengisi nilai ini, tetapi gagal tersimpan. Cocokkan dengan tutornya, lalu isi lagi. Bila nilai yang tercatat sekarang sudah benar, tandai sudah diperiksa.',
        baris: [
          for (final g in gagal)
            BarisHal('${teks(peta(g['kelas'])['namaRombel'])} · ${teks(peta(g['kelas'])['namaMapel'])} · ${teks(g['jenis'])}',
                '${daftar(g['siswa']).map(peta).map((x) => '${teks(x['nama'])}: diisi ${teks(x['nilai'])}, tercatat ${x['kini'] == null ? 'kosong' : teks(x['kini'])}').join('\n')}\nDiisi ${tanggalPanjang(teks(g['tanggal']))}',
                angkaTeks: '${daftar(g['siswa']).length}', kelas: peta(g['kelas'])),
        ]),
    perKelas('uas', 'uas', 'Nilai UAS kosong', Icons.edit_note_rounded, 'nilai', 'Buka kelasnya, lalu ketuk Input UAS.'),
    perKelas('uts', 'uts', 'Nilai UTS kosong', Icons.edit_note_rounded, 'nilai', 'Buka kelasnya, lalu ketuk Input UTS.'),
    HalSemester('bdn', 'Jawaban diskusi belum dinilai', Icons.rate_review_outlined,
        jumlah: hBdn, satuan: 'jawaban', tanda: peta(kecuali['bdn']), memuat: memuat.contains('bdn'), saran: 'Dinilai tutor, atau oleh Admin lewat nilai otomatis.', tujuan: 'bdn'),
    HalSemester('unit', 'Nilai unit menunggu konfirmasi', Icons.assignment_turned_in_outlined,
        jumlah: unit, satuan: 'unggahan', tanda: peta(kecuali['unit']), memuat: d['unit'] == null && memuat.contains('unit'), saran: 'Belum masuk rapor sebelum dikonfirmasi.', tujuan: 'unit'),
    HalSemester('ujian', 'Remedial dan permohonan ujian', Icons.assignment_late_outlined,
        jumlah: ujian, satuan: 'menunggu', tanda: peta(kecuali['ujian']), memuat: memuat.contains('ujian'), saran: 'Putuskan sebelum semester berganti.', tujuan: 'ujian'),
    HalSemester('wali', 'Rombel tanpa wali kelas', Icons.supervisor_account_outlined,
        jumlah: wali.length, satuan: 'rombel', tanda: peta(kecuali['wali']), saran: 'Nama wali kelas dicetak di rapor: ${wali.join(', ')}.', tujuan: 'wali'),
    perKelas('diskusi', 'diskusi', 'Siswa tanpa nilai diskusi', Icons.forum_outlined, 'nilai',
        'Nilai akhirnya masih sementara, dihitung dari UTS dan UAS saja. Bila mapelnya memang tanpa diskusi online, tandai sudah diperiksa.'),
    perKelas('kkm', 'kkm', 'Nilai akhir di bawah KKM', Icons.trending_down_rounded, 'nilai', 'Beri remedial. Bila remedial sudah selesai dan nilainya memang tetap, tandai sudah diperiksa.'),
    if (ganjil) ...[
      HalSemester('kalender', 'Kalender semester berikutnya', Icons.event_note_outlined,
          berikut: true, jumlah: mulai.isEmpty ? 1 : 0, satuan: 'belum diisi', tanda: peta(kecuali['kalender']), saran: 'Tanggal sesi semester berikutnya belum ada.', tujuan: 'ta'),
      HalSemester('materi', 'Mapel tanpa materi semester berikutnya', Icons.menu_book_outlined,
          berikut: true,
          tanda: peta(kecuali['materi']),
          jumlah: materi.length,
          satuan: 'mapel',
          saran: 'Isi materinya. Bila mapel itu memang hanya tatap muka, tandai sudah diperiksa.',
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
  Map<String, dynamic>? _d, _bdn, _unit, _kotak, _rombel, _status;
  bool _muat = true;
  Set<String> _memuat = {};
  int _urut = 0;
  Timer? _tunggu;

  @override
  void initState() {
    super.initState();
    unawaited(_periksa());
  }

  @override
  void dispose() {
    _tunggu?.cancel();
    super.dispose();
  }

  /// Nilai masih dihitung ulang: baca lagi ringkasannya tiap 20 detik sampai selesai.
  void _jadwalTunggu(int no) {
    _tunggu?.cancel();
    if (_d?['basi'] != true || _status?['lampau'] == true) return;
    _tunggu = Timer(const Duration(seconds: 20), () async {
      Map<String, dynamic>? d;
      try {
        d = await muatSemester();
      } catch (_) {
        d = null; // dicoba lagi pada giliran berikutnya
      }
      if (!mounted || no != _urut) return;
      if (d != null) setState(() => _d = d);
      _jadwalTunggu(no);
    });
  }

  Future<void> _periksa() async {
    final no = ++_urut;
    _tunggu?.cancel();
    setState(() {
      _muat = true;
      _memuat = {'bdn', 'unit', 'ujian', 'rombel'};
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
        Map<String, dynamic>? s, d;
        final dF = muatSemester();
        try {
          s = await muatStatusSemester();
        } catch (_) {
          s = null; // pemeriksaan tetap tampil; tombol Tutup Semester tidak aktif
        }
        if (s?['lampau'] == true) {
          try {
            d = peta(await Api.instance('waStafSemesterPeriksa', [_t], const Duration(minutes: 4)));
          } catch (_) {
            d = null;
          }
        } else {
          d = await dF;
        }
        if (!mounted || no != _urut) return;
        setState(() {
          _status = s;
          _d = d;
          _muat = false;
        });
        _jadwalTunggu(no);
      }(),
      ambil('bdn', () => muatBelumDinilai(_t), (h) => _bdn = h),
      ambil('unit', () async => peta(await Api.instance('waStafNilaiUnitDaftar', [_t, <String, dynamic>{}])), (h) => _unit = h),
      ambil('ujian', muatKotakUjian, (h) => _kotak = h),
      ambil('rombel', () async => peta(await Api.instance('waStafSemesterRombel', [_t], const Duration(minutes: 2))), (h) => _rombel = h),
    ]);
  }

  Future<void> _buka(Widget layar, [String judulBungkus = '']) async {
    await Navigator.of(context)
        .push(MaterialPageRoute(builder: (_) => judulBungkus.isEmpty ? layar : Scaffold(appBar: AppBar(title: Text(judulBungkus)), body: layar)));
    if (mounted) await _periksa(); // yang baru dituntaskan langsung hilang dari daftar
  }

  void _bukaBaris(BarisHal b) {
    if (b.tujuan == 'riwayat' && Sesi.instance.isAdmin) {
      unawaited(_pindahRiwayat(b.data));
      return;
    }
    if (b.tujuan.isNotEmpty) return _bukaTujuan(b.tujuan);
    final k = b.kelas;
    if (k != null) {
      final per = peta(_d?['periode']);
      _buka(RekapNilaiScreen(
          kelas: k, peran: peta(_d?['peran']), per: _status?['lampau'] == true ? {'tahun': teks(per['tahun']), 'semester': teks(per['semester'])} : null));
    } else {
      _buka(MapelDetailScreen(idMapel: b.idMapel, namaMapel: b.namaMapel, namaRombel: b.namaRombel));
    }
  }

  Future<void> _pindahRiwayat(Map<String, dynamic> s) async {
    final nama = teks(s['nama']), dari = daftar(s['riwayat']).map((r) => teks(peta(r)['nama'])).join(', '), ke = teks(s['akun']);
    if (!await konfirmasi(context, 'Pindahkan riwayat $nama?', 'Absensi, diskusi, dan hasil ujian yang tercatat di $dari menjadi $ke. Nilai rapor tidak ikut dipindah.', ya: 'Pindahkan') || !mounted) return;
    final r = await jalankan(context, () => Api.instance('waAdminSemesterRiwayat', [_t, {'nama': nama, 'idRombel': teks(s['idRombel'])}], const Duration(minutes: 4)),
        teksProses: 'Memindahkan riwayat...');
    if (r.ok && mounted) {
      kabar(context, 'Riwayat $nama sudah dipindahkan ke $ke.');
      await _periksa();
    }
  }

  Map<String, dynamic> get _per => {'tahun': teks(peta(_d?['periode'])['tahun']), 'semester': teks(peta(_d?['periode'])['semester'])};

  Future<void> _tandai(HalSemester h, bool pasang) async {
    String? alasan = '';
    if (pasang) {
      alasan = await mintaTeks(context, h.judul, label: 'Alasan (mis. mapel tatap muka)');
      if (alasan == null || alasan.trim().isEmpty || !mounted) return;
    }
    final r = await jalankan(context, () => Api.instance('waAdminSemesterTandai', [_t, {..._per, 'hal': h.id, 'jumlah': h.jumlah, 'alasan': alasan!.trim()}]), teksProses: 'Menyimpan...');
    if (r.ok && mounted) setState(() => _status = {...?_status, ...peta(r.data)});
  }

  Future<void> _tutup(List<HalSemester> hal) async {
    final nama = namaSemester(_per), lampau = _status?['lampau'] == true;
    final ok = await konfirmasi(
        context,
        'Tutup $nama?',
        lampau
            ? 'Nilai $nama tidak bisa diubah lagi. Rapor dan seluruh datanya disalin ke arsip. Setelah salinannya dicocokkan, jawaban, absensi, hasil ujian, dan obrolan semester itu dihapus dari database utama dan hanya bisa dibaca di Arsip Data. Nilai dan rapor tetap tersedia.'
            : 'Penutupan dicatat sekarang. Nilai masih bisa dikoreksi sampai semester berganti. Setelah itu rapor dan seluruh data $nama disalin ke arsip, lalu jawaban, absensi, hasil ujian, dan obrolannya dihapus dari database utama dan hanya bisa dibaca di Arsip Data. Nilai dan rapor tetap tersedia.',
        ya: 'Tutup Semester');
    if (!ok || !mounted) return;
    final r = await jalankan(
        context,
        () => Api.instance('waAdminSemesterTutup', [
              _t,
              {
                ..._per,
                'jumlah': {for (final h in hal) if (h.jumlah != null) h.id: h.jumlah}
              }
            ], const Duration(minutes: 4)),
        teksProses: 'Memeriksa ulang lalu menutup $nama. Bisa memakan waktu beberapa menit...');
    if (r.ok && mounted) {
      kabar(context, '$nama sudah ditutup. Pengampu semester berikutnya sekarang bisa dipetakan ulang.');
      await _periksa();
    }
  }

  Future<void> _bukaLagi(Map<String, dynamic> per) async {
    if (!await konfirmasi(context, 'Buka lagi ${namaSemester(per)}?', 'Penutupannya dibatalkan. Arsip dan penghapusan datanya ditahan lagi sampai semester itu ditutup.', ya: 'Buka lagi') || !mounted) return;
    final r = await jalankan(context, () => Api.instance('waAdminSemesterBuka', [_t, {'tahun': teks(per['tahun']), 'semester': teks(per['semester'])}]), teksProses: 'Membuka lagi...');
    if (r.ok && mounted) await _periksa();
  }

  void _bukaTujuan(String t) {
    switch (t) {
      case 'bdn':
        _buka(const BelumDinilaiScreen(), 'Belum Dinilai');
      case 'unit':
        _buka(const NilaiUnitScreen());
      case 'ujian':
        _buka(const KotakUjianScreen(), 'Kotak Ujian');
      case 'ganda' when Sesi.instance.isAdmin:
        _buka(const GandaScreen(), 'Sinkron & Data Ganda');
      case 'ganda' || 'riwayat' || 'induk':
        _buka(const DataIndukScreen(), 'Data Induk');
      case 'wali':
        _buka(const WaliKelasScreen(), 'Wali Kelas');
      case 'ta':
        _buka(const TahunAjaranScreen(), 'Tahun Ajaran');
      case 'pengampu':
        _buka(const PengampuTab(), 'Pengampu');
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
        rombel: _rombel,
        memuat: _memuat,
        kecuali: peta(_status?['kecuali']),
        namaRombel: {for (final m in Sesi.instance.mapel) teks(m['idRombel']): teks(m['namaRombel'])});
    return RefreshIndicator(
      onRefresh: _periksa,
      child: DaftarHalSemester(
        d: d,
        hal: hal,
        memeriksa: _muat || _memuat.isNotEmpty,
        admin: Sesi.instance.isAdmin,
        status: _status,
        onTandai: _tandai,
        onTutup: () => _tutup(hal),
        onBukaLagi: _bukaLagi,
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
      {super.key,
      required this.d,
      required this.hal,
      required this.onBaris,
      required this.onTujuan,
      required this.onUlang,
      this.memeriksa = false,
      this.admin = true,
      this.status,
      this.onTandai,
      this.onTutup,
      this.onBukaLagi});
  final Map<String, dynamic> d;
  final List<HalSemester> hal;
  final bool memeriksa, admin;

  /// Jawaban waStafSemesterStatus; null = belum bisa dimuat (Tutup Semester tidak aktif).
  final Map<String, dynamic>? status;
  final void Function(HalSemester, bool pasang)? onTandai;
  final VoidCallback? onTutup;
  final void Function(Map<String, dynamic> per)? onBukaLagi;
  final VoidCallback onUlang;
  final void Function(BarisHal) onBaris;
  final void Function(String) onTujuan;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final per = peta(d['periode']), st = peta(status), lalu = peta(st['lalu']);
    final genap = teks(per['semester']) == 'Genap', lampau = st['lampau'] == true, tutup = peta(st['tutup']);
    final nama = namaSemester(per), mulai = teks(d['mulaiBerikut']);
    final hari = d['hariLagi'] == null ? null : angka(d['hariLagi']);
    final kini = hal.where((h) => !h.berikut).toList(), berikut = hal.where((h) => h.berikut).toList();
    int n(List<HalSemester> l, StatusHal s) => l.where((h) => h.status == s).length;
    final belum1 = n(kini, StatusHal.belum), belum2 = n(berikut, StatusHal.belum), gagal = n(hal, StatusHal.gagal), memuat = n(hal, StatusHal.memuat);
    final satu = kini.every((h) => h.beres), dua = berikut.every((h) => h.beres);
    final w = DateTime.fromMillisecondsSinceEpoch(angka(d['dihitung']));
    String dd(int x) => x.toString().padLeft(2, '0');

    return ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 32), children: [
      if (lalu.isNotEmpty) _kartuTutup(context, lalu),
      // v1.202.0: semester sudah ditutup -> pengampu semester berikutnya bisa dipetakan ulang
      if (lalu.isNotEmpty || tutup.isNotEmpty)
        Card(
          child: ListTile(
            leading: const Icon(Icons.event_repeat_rounded, color: Gaya.ungu),
            title: const Text('Pengampu semester berikutnya', style: TextStyle(fontWeight: FontWeight.w700)),
            subtitle: Text('Petakan ulang tutor per kelas, dengan ampuan semester sebelumnya sebagai acuan${tutup.isNotEmpty && mulai.isNotEmpty ? '. Mulai berlaku ${tanggalPanjang(mulai)}' : ''}'),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: () => onTujuan('pengampu'),
          ),
        ),
      Card(
        color: tutup.isEmpty && belum1 > 0 ? cs.errorContainer : cs.primaryContainer,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(
                tutup.isNotEmpty
                    ? '$nama sudah ditutup'
                    : belum1 > 0
                        ? '$nama belum tuntas'
                        : memuat > 0
                            ? 'Sedang memeriksa...'
                            : gagal > 0
                                ? '$gagal pemeriksaan belum berhasil'
                                : belum2 > 0
                                    ? 'Semester berikutnya belum siap'
                                    : d['basi'] == true
                                        ? 'Nilai terakhir sedang dihitung'
                                        : '$nama siap ditutup',
                style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800)),
            const SizedBox(height: 4),
            if (tutup.isNotEmpty)
              Text('Oleh ${teks(tutup['oleh'])}, ${teks(tutup['pada'])}. Datanya disalin ke arsip begitu semester berganti; sampai saat itu nilai masih bisa dikoreksi.')
            else
              Text([
                if (belum1 > 0) '$belum1 hal perlu dituntaskan',
                if (belum1 > 0 && gagal > 0) '$gagal pemeriksaan belum berhasil',
                if (belum1 == 0 && belum2 > 0) '$belum2 hal perlu disiapkan',
                if (lampau) 'Semester berikutnya sudah berjalan. Arsip dan penghapusan data $nama ditahan sampai semester ini ditutup.',
              ].join('. ')),
            if (!lampau && hari != null) ...[
              const SizedBox(height: 8),
              Text(hari > 0 ? 'Semester Genap mulai $hari hari lagi (${tanggalPanjang(mulai)}).' : 'Semester Genap mulai ${tanggalPanjang(mulai)}.', style: const TextStyle(fontWeight: FontWeight.w700)),
              const SizedBox(height: 2),
              Text(
                  tutup.isNotEmpty
                      ? 'Sampai tanggal itu semester yang berjalan masih $nama. Pergantiannya otomatis.'
                      : 'Semester tetap berganti pada tanggal itu. Bila semester ini belum ditutup, datanya belum diarsipkan dan nilainya masih bisa dilengkapi dari halaman ini.',
                  style: const TextStyle(fontSize: 12.5)),
            ],
            if (tutup.isNotEmpty && admin && onBukaLagi != null)
              Align(alignment: Alignment.centerRight, child: TextButton(onPressed: () => onBukaLagi!(per), child: const Text('Buka lagi'))),
          ]),
        ),
      ),
      Row(children: [
        Expanded(
          child: Text('Nilai per ${dd(w.day)}/${dd(w.month)} ${dd(w.hour)}.${dd(w.minute)}${d['basi'] == true ? ' · perubahan terakhir sedang dihitung' : ''}',
              style: TextStyle(fontSize: 12, color: d['basi'] == true ? cs.error : cs.onSurfaceVariant)),
        ),
        memeriksa
            ? const Padding(padding: EdgeInsets.all(14), child: SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)))
            : TextButton.icon(onPressed: onUlang, icon: const Icon(Icons.refresh_rounded, size: 18), label: const Text('Periksa ulang')),
      ]),
      JudulBagian('1. Tuntaskan $nama', sub: 'Ketuk satu baris untuk membuka tempat menyelesaikannya'),
      for (final h in kini) _kartu(context, h),
      JudulBagian(genap ? '2. Siapkan tahun ajaran baru' : '2. Siapkan semester berikutnya'),
      if (satu || genap)
        for (final h in berikut) _kartu(context, h)
      else
        Card(
          clipBehavior: Clip.antiAlias,
          child: ExpansionTile(
            key: const PageStorageKey('tahap2'),
            leading: Icon(Icons.lock_outline_rounded, color: cs.outline),
            title: const Text('Menunggu tahap 1', style: TextStyle(fontWeight: FontWeight.w700)),
            subtitle: Text(belum2 > 0 ? '$belum2 hal belum siap. Bisa dilihat lebih dulu.' : 'Bisa dilihat lebih dulu.'),
            shape: const Border(),
            children: [for (final h in berikut) _kartu(context, h)],
          ),
        ),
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
            if (admin)
              ListTile(
                leading: const Icon(Icons.event_note_outlined, color: Gaya.ungu),
                title: const Text('Kalender tahun ajaran baru'),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: () => onTujuan('ta'),
              ),
          ]),
        ),
      if (tutup.isEmpty) ...[
        const JudulBagian('3. Tutup semester'),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text(!admin
                  ? 'Dijalankan oleh Admin.'
                  : status == null
                      ? 'Status penutupan belum bisa dimuat. Ketuk Periksa ulang.'
                      : !satu
                          ? 'Bisa dijalankan setelah tahap 1 dan 2 selesai.'
                          : !dua
                              ? 'Bisa dijalankan setelah tahap 2 selesai.'
                              : d['basi'] == true
                                  ? 'Semua sudah siap, tetapi nilai yang baru disimpan masih dihitung. Tombol terbuka sendiri setelah selesai, biasanya dalam 5 menit.'
                                  : memeriksa
                                      ? 'Sedang memeriksa ulang...'
                                      : 'Semua sudah siap. Nilai dan rapor dikunci, lalu datanya disalin ke arsip.'),
              const SizedBox(height: 12),
              FilledButton.icon(
                onPressed: admin && status != null && satu && dua && !memeriksa && d['basi'] != true ? onTutup : null,
                icon: const Icon(Icons.lock_rounded),
                label: Text('Tutup $nama'),
              ),
            ]),
          ),
        ),
      ],
    ]);
  }

  /// Semester lalu yang sudah ditutup: keadaan arsipnya.
  Widget _kartuTutup(BuildContext context, Map<String, dynamic> lalu) {
    final a = peta(lalu['arsip']), tutup = peta(lalu['tutup']), per = peta(lalu['periode']);
    final arsip = a.isEmpty
        ? 'Arsip menunggu giliran dibuat malam ini.'
        : teks(a['status']) == 'Gagal'
            ? 'Arsip berhenti: ${teks(a['catatan'])}. Lanjutkan dari menu Arsip Data.'
            : teks(a['status']) == 'Proses'
                ? 'Arsip sedang dibuat: ${teks(a['progres'])}.'
                : teks(a['bersih']).isEmpty
                    ? 'Arsip selesai. Data di database utama belum dipindahkan.'
                    : 'Arsip selesai. Datanya bisa dibaca di menu Arsip Data.';
    return Card(
      child: ListTile(
        leading: Icon(teks(a['status']) == 'Gagal' ? Icons.error_outline_rounded : Icons.inventory_2_outlined, color: teks(a['status']) == 'Gagal' ? Theme.of(context).colorScheme.error : Gaya.ungu),
        title: Text('${namaSemester(per)} sudah ditutup', style: const TextStyle(fontWeight: FontWeight.w700)),
        subtitle: Text('Oleh ${teks(tutup['oleh'])}, ${teks(tutup['pada'])}. $arsip'),
        trailing: admin && lalu['bisaBuka'] == true && onBukaLagi != null ? TextButton(onPressed: () => onBukaLagi!(per), child: const Text('Buka lagi')) : null,
      ),
    );
  }

  /// Tombol tanda "sudah diperiksa" (Admin) atau keterangan tanda yang terpasang.
  Widget _tanda(BuildContext context, HalSemester h) {
    final boleh = admin && status != null && onTandai != null && peta(status?['tutup']).isEmpty;
    if (h.status == StatusHal.ditandai) {
      return Wrap(crossAxisAlignment: WrapCrossAlignment.center, children: [
        Text('${teks(h.tanda['alasan'])} (${teks(h.tanda['oleh'])})', style: const TextStyle(fontSize: 12.5)),
        if (boleh) TextButton(onPressed: () => onTandai!(h, false), child: const Text('Cabut tanda')),
      ]);
    }
    if (!boleh) return const SizedBox.shrink();
    return Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(onPressed: () => onTandai!(h, true), icon: const Icon(Icons.task_alt_rounded, size: 18), label: const Text('Tandai sudah diperiksa')));
  }

  Widget _kartu(BuildContext context, HalSemester h) {
    final cs = Theme.of(context).colorScheme;
    final (warna, label) = switch (h.status) {
      StatusHal.tuntas => (Colors.green, 'Tuntas'),
      StatusHal.belum => (cs.error, '${h.jumlah} ${h.satuan}'),
      StatusHal.ditandai => (Colors.green, 'Sudah diperiksa · ${h.jumlah} ${h.satuan}'),
      StatusHal.gagal => (cs.outline, 'Belum bisa diperiksa'),
      StatusHal.memuat => (cs.outline, 'Memeriksa...'),
    };
    final ikon = Icon(h.beres ? Icons.check_circle_rounded : h.ikon, color: warna);
    final judul = Text(h.judul, style: const TextStyle(fontWeight: FontWeight.w700));
    final lencana = Align(alignment: Alignment.centerLeft, child: Padding(padding: const EdgeInsets.only(top: 4), child: Lencana(label, warna: warna)));
    final adaIsi = h.status == StatusHal.belum || h.status == StatusHal.ditandai;
    final boleh = h.tujuan.isNotEmpty && (h.tujuan != 'ta' || admin);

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
            Padding(padding: const EdgeInsets.symmetric(horizontal: 16), child: Align(alignment: Alignment.centerLeft, child: _tanda(context, h))),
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
          if (adaIsi) _tanda(context, h),
        ]),
        // gagal diperiksa: layarnya tetap bisa dibuka
        trailing: boleh && h.status != StatusHal.tuntas ? const Icon(Icons.chevron_right_rounded) : null,
        onTap: boleh && h.status != StatusHal.tuntas ? () => onTujuan(h.tujuan) : null,
      ),
    );
  }
}

/// Pengingat di beranda Admin & Kepala Sekolah: 30 hari menjelang semester berikutnya sampai semesternya ditutup.
class KartuKesiapanSemester extends StatefulWidget {
  const KartuKesiapanSemester({super.key, required this.onBuka});
  final VoidCallback onBuka;

  static bool boleh(String peran) => peran == 'Admin' || peran == 'Kepala Sekolah';

  /// Teks pengingat; kosong = tidak perlu tampil. [status] null = belum bisa dimuat.
  static String isi(Map<String, dynamic>? d, [Map<String, dynamic>? status]) {
    if (status?['lampau'] == true) return '${namaSemester(status!['periode'])} belum ditutup. Lengkapi yang belum tuntas, lalu tutup semesternya.';
    if (d == null || d['hariLagi'] == null || peta(status?['tutup']).isNotEmpty) return '';
    final hari = angka(d['hariLagi']);
    if (hari < 0 || hari > 30) return '';
    // empat pemeriksaan lain hanya dimuat di halamannya
    final n = susunHal(d, kecuali: peta(status?['kecuali'])).where((h) => h.status == StatusHal.belum).length;
    return '${hari == 0 ? 'Semester Genap mulai hari ini' : 'Semester Genap mulai $hari hari lagi'}. ${n == 0 ? '${namaSemester(d['periode'])} belum ditutup.' : 'Sedikitnya $n hal belum tuntas.'}';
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
      final d = await muatSemester();
      final hari = d?['hariLagi'] == null ? null : angka(d!['hariLagi']);
      if (hari != null && hari > 30) return;
      Map<String, dynamic>? st;
      try {
        st = await muatStatusSemester();
      } catch (_) {
        st = null;
      }
      final t = KartuKesiapanSemester.isi(d, st);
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
