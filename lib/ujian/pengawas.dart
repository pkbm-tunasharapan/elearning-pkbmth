import 'dart:async';
import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../absensi/umum.dart' as umum;
import '../api.dart';
import '../berkas.dart';
import '../config.dart';
import '../penanda.dart';
import '../session.dart';
import 'hitung_mundur.dart';
import '../widgets.dart';
import 'panduan_pengawas.dart';

String? get _t => Sesi.instance.token;

// v1.115.0: daftar tugas & pantau ruang dibaca dari Supabase (cepat); salinan basi / gagal -> Apps Script seperti dulu.
Future<Map<String, dynamic>> _tugasPengawas() async {
  // v1.116.0: satu kartu per slot per pengawas (semua rombel yang diawasinya di slot itu)
  final sb2 = await keuBaca(_t, 'pw_tugas2', {});
  if (sb2 != null && sb2['tugas'] is List) return sb2;
  final sb = await keuBaca(_t, 'pw_tugas', {});
  if (sb != null && sb['tugas'] is List) return sb;
  return peta(await Api.instance('waStafPengawasTugas', [_t], const Duration(seconds: 90)));
}

/// v1.115.0 (tahap 2): tindakan pengawas di Supabase; {galat} -> pesan ke pengawas; salinan basi -> Apps Script.
Future<dynamic> _pwAksi(String aksi, String idSlot, String idRuang, String fnAppsScript, List<Object?> argsAppsScript,
    {Map<String, dynamic>? s, String alasan = '', int menit = 0}) async {
  final sb = await keuBaca(_t, 'pw_aksi', {
    'p_aksi': aksi, 'p_slot': idSlot, 'p_ruang': idRuang, 'p_id_ujian': teks(s?['idUjian']), 'p_id_rombel': teks(s?['idRombel']),
    'p_nama': teks(s?['nama']), 'p_alasan': alasan, 'p_menit': menit,
  });
  if (sb != null) {
    if (teks(sb['galat']).isNotEmpty) throw ApiException(teks(sb['galat']));
    return sb;
  }
  return Api.instance(fnAppsScript, argsAppsScript);
}

Future<Map<String, dynamic>> _pantauRuang(String idSlot, String idRuang) async {
  final sb = await keuBaca(_t, 'pw_pantau', {'p_slot': idSlot, 'p_ruang': idRuang});
  if (sb != null && sb['siswa'] is List) return sb;
  return peta(await Api.instance('waStafPengawasPantau', [_t, idSlot, idRuang], const Duration(seconds: 60)));
}

// ─────────── v1.116.0: pemantauan per slot (gabungan beberapa rombel satu pengawas) ───────────

/// Gabungkan hasil per rombel (jalur cadangan) menjadi satu bentuk yang sama dengan pw_pantau2 / pw_ba_baca2.
Map<String, dynamic> _gabung(List<Map<String, dynamic>> bagian, List<Map<String, dynamic>> rombel, String kelompok) {
  final out = <String, dynamic>{...bagian.first};
  final siswa = <Map<String, dynamic>>[];
  final kej = <Map<String, dynamic>>[];
  final rk = <String, int>{};
  final dr = <Map<String, dynamic>>[];
  final baRombel = <Map<String, dynamic>>[];
  final nama = <String>[];
  final fisik = <String>[];
  Map<String, dynamic> baTerakhir = {};
  for (var i = 0; i < bagian.length && i < rombel.length; i++) {
    final b = bagian[i];
    final id = teks(rombel[i]['rombel']);
    final nr = teks(b['namaRombel'], teks(rombel[i]['namaRombel']));
    for (final s in daftar(b['siswa']).map(peta)) {
      siswa.add({...s, 'ruangId': id, 'namaRombel': nr});
    }
    for (final k in daftar(b['kejadian']).map(peta)) {
      kej.add({...k, 'ruangId': id, 'namaRombel': nr});
    }
    final r = peta(b['ringkas']);
    r.forEach((k, v) => rk[k] = (rk[k] ?? 0) + angka(v));
    dr.add({'rombel': id, 'namaRombel': nr, 'ruang': teks(b['ruang']), 'jumlah': daftar(b['siswa']).length, 'ringkas': r});
    final ba = peta(b['beritaAcara']);
    baRombel.add({'rombel': id, 'namaRombel': nr, 'waktu': teks(ba['waktu']), 'pengawas': teks(ba['pengawas'])});
    if (ba.isNotEmpty && teks(ba['waktu']).compareTo(teks(baTerakhir['waktu'])) > 0) baTerakhir = ba;
    nama.add(nr);
    final f = teks(b['ruang']);
    if (f.isNotEmpty && !fisik.contains(f)) fisik.add(f);
  }
  kej.sort((a, b) => teks(a['waktu']).compareTo(teks(b['waktu'])));
  out
    ..['siswa'] = siswa
    ..['kejadian'] = kej
    ..['ringkas'] = rk
    ..['daftarRombel'] = dr
    ..['baRombel'] = baRombel
    ..['jumlahBa'] = baRombel.where((x) => teks(x['waktu']).isNotEmpty).length
    ..['beritaAcara'] = baTerakhir.isEmpty ? null : baTerakhir
    ..['kelompok'] = kelompok
    ..['namaRombel'] = nama.join(', ')
    ..['ruang'] = fisik.join(', ')
    ..['rombel'] = rombel.isEmpty ? '' : teks(rombel.first['rombel']);
  return out;
}

Future<Map<String, dynamic>> _pantauKelompok(String idSlot, String kelompok, List<Map<String, dynamic>> rombel) async {
  final sb = await keuBaca(_t, 'pw_pantau2', {'p_slot': idSlot, 'p_kelompok': kelompok});
  if (sb != null) {
    if (teks(sb['galat']).isNotEmpty) throw ApiException(teks(sb['galat']));
    if (sb['siswa'] is List) return sb;
  }
  if (rombel.isEmpty) throw ApiException('Data ruang belum tersedia. Muat ulang daftar tugas.');
  final bagian = await Future.wait([for (final r in rombel) _pantauRuang(idSlot, teks(r['rombel']))]);
  return _gabung(bagian, rombel, kelompok);
}

Future<Map<String, dynamic>> _baRuang(String idSlot, String idRuang) async {
  final sb = await keuBaca(_t, 'pw_ba_baca', {'p_slot': idSlot, 'p_ruang': idRuang});   // v1.115.0
  if (sb != null && sb['siswa'] is List) return sb;
  return peta(await Api.instance('waStafPengawasBeritaAcara', [_t, idSlot, idRuang], const Duration(seconds: 90)));
}

Future<dynamic> _baSimpanRuang(String idSlot, String idRuang, String ket, String ttd) async {
  // v1.115.0: simpan di Supabase; salinan basi -> Apps Script
  final sb = await keuBaca(_t, 'pw_ba_simpan', {'p_slot': idSlot, 'p_ruang': idRuang, 'p_keterangan': ket, 'p_ttd': ttd});
  if (sb != null) {
    if (teks(sb['galat']).isNotEmpty) throw ApiException(teks(sb['galat']));
    return sb;
  }
  return Api.instance('waStafPengawasBeritaAcaraSimpan', [_t, idSlot, idRuang, {'keterangan': ket, 'ttd': ttd}]);
}

/// Salinan data gabungan yang hanya berisi satu rombel (untuk cetak per rombel).
Map<String, dynamic> _hanyaRombel(Map<String, dynamic> d, String idRuang) {
  final r = daftar(d['daftarRombel']).map(peta).firstWhere((x) => teks(x['rombel']) == idRuang, orElse: () => <String, dynamic>{});
  return {
    ...d,
    'siswa': daftar(d['siswa']).map(peta).where((s) => teks(s['ruangId']) == idRuang).toList(),
    'kejadian': daftar(d['kejadian']).map(peta).where((k) => teks(k['ruangId']) == idRuang).toList(),
    'daftarRombel': [if (r.isNotEmpty) r],
    'namaRombel': teks(r['namaRombel'], teks(d['namaRombel'])),
    'ruang': teks(r['ruang'], teks(d['ruang'])),
    'rombel': idRuang,
  };
}

/// Pilih satu rombel dari kelompok; null bila batal.
Future<Map<String, dynamic>?> _pilihRombel(BuildContext context, List<Map<String, dynamic>> rombel, String judul) {
  return showDialog<Map<String, dynamic>>(
    context: context,
    builder: (d) => SimpleDialog(title: Text(judul), children: [
      for (final r in rombel)
        SimpleDialogOption(
          onPressed: () => Navigator.pop(d, r),
          child: Text('${teks(r['namaRombel'])}${r['jumlah'] == null ? '' : ' · ${angka(r['jumlah'])} peserta'}'),
        ),
    ]),
  );
}

const _bulan = ['Januari', 'Februari', 'Maret', 'April', 'Mei', 'Juni', 'Juli', 'Agustus', 'September', 'Oktober', 'November', 'Desember'];
const _hariNama = ['Senin', 'Selasa', 'Rabu', 'Kamis', 'Jumat', 'Sabtu', 'Minggu'];
const _namaJenis = {'UTS': 'Ujian Tengah Semester', 'UAS': 'Ujian Akhir Semester', 'LAIN': 'Ujian Lainnya', 'TRYOUT': 'Tryout'};

String _hari(String iso) {
  final d = DateTime.tryParse(iso);
  return d == null ? '' : _hariNama[d.weekday - 1];
}

String _tglPanjang(String iso) {
  final d = DateTime.tryParse(iso);
  return d == null ? iso : '${d.day} ${_bulan[d.month - 1]} ${d.year}';
}

String _jamDari(int ms) {
  if (ms <= 0) return '';
  final d = DateTime.fromMillisecondsSinceEpoch(ms);
  return '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
}

Color _warnaStatus(String s) => switch (s) {
      'Mengerjakan' => Colors.blue.shade700,
      'Selesai' => Colors.green.shade700,
      'Terkunci' => Colors.red.shade700,
      'Terputus' => Colors.orange.shade800,
      'Waktu habis' => Colors.brown,
      _ => Colors.grey.shade700,
    };

// ═════════════════════════ DAFTAR TUGAS PENGAWAS ═════════════════════════

/// v1.53.0: daftar ruang yang diawasi pengguna ini (pengelola ujian melihat semua ruang).
class PengawasScreen extends StatefulWidget {
  const PengawasScreen({super.key});

  @override
  State<PengawasScreen> createState() => _PengawasScreenState();
}

class _PengawasScreenState extends State<PengawasScreen> {
  int _v = 0;
  bool _semua = false;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Pengawas Ujian'), actions: [
        // v1.83.0: panduan pengawasan
        IconButton(tooltip: 'Panduan pengawas', onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const PanduanPengawasScreen())),
            icon: const Icon(Icons.help_outline_rounded)),
      ]),
      body: Muatan<Map<String, dynamic>>(
        key: ValueKey('pw$_v'),
        muat: _tugasPengawas,
        bangun: (c, d, segar) {
          final kelola = d['kelola'] == true;
          final semua = daftar(d['tugas']).map(peta).toList();
          final isi = semua.where((x) => !kelola || _semua || x['milik'] == true).toList();
          final perHari = <String, List<Map<String, dynamic>>>{};
          for (final x in isi) {
            perHari.putIfAbsent(teks(x['tanggal']), () => []).add(x);
          }
          return RefreshIndicator(
            onRefresh: segar,
            child: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 32), children: [
              const Text('Buka jadwal yang Anda awasi untuk melihat token ujian, memantau siswa secara langsung, membuka kunci, menambah waktu, '
                  'serta membuat daftar hadir dan berita acara. Semua rombel yang Anda awasi pada jam yang sama tampil dalam satu layar.',
                  style: TextStyle(fontSize: 12.5)),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const PanduanPengawasScreen())),
                  icon: const Icon(Icons.menu_book_rounded, size: 18),
                  label: const Text('Baca panduan pengawas'),
                ),
              ),
              if (kelola)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.how_to_reg_rounded),
                  title: const Text('Rekap absen pengawas'),
                  subtitle: const Text('Selfie & lokasi pengawas per sesi, dan yang belum absen.'),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const RekapAbsenPengawasScreen())),
                ),
              if (kelola)
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: _semua,
                  onChanged: (v) => setState(() => _semua = v),
                  title: const Text('Tampilkan semua ruang'),
                  subtitle: const Text('Sebagai pengelola ujian, Anda bisa membuka ruang mana pun.'),
                ),
              const SizedBox(height: 8),
              if (isi.isEmpty) const Kosong(pesan: 'Belum ada tugas mengawas ujian.', ikon: Icons.badge_outlined),
              for (final h in perHari.entries) ...[
                Padding(padding: const EdgeInsets.only(top: 10, bottom: 4), child: Text('${_hari(h.key)}, ${_tglPanjang(h.key)}', style: const TextStyle(fontWeight: FontWeight.w800))),
                for (final x in h.value)
                  Builder(builder: (_) {
                    final mulai = angka(x['mulaiMs']), akhir = angka(x['akhirMs']);
                    // v1.116.0: kartu per slot per pengawas (kelompok) atau per rombel (jalur lama)
                    final kel = teks(x['kelompok']);
                    final rombel = daftar(x['daftarRombel']).map(peta).toList();
                    final n = angka(x['jumlahRombel'], rombel.length);
                    final ba = teks(x['beritaAcara']);
                    final teksBa = ba.isEmpty
                        ? ''
                        : (kel.isEmpty || ba == 'lengkap' ? ' · berita acara dibuat' : ' · berita acara $ba rombel');
                    return Card(
                      margin: const EdgeInsets.symmetric(vertical: 3),
                      child: ListTile(
                        onTap: () async {
                          await Navigator.of(context).push(MaterialPageRoute(
                              builder: (_) => PantauRuangScreen(
                                    idSlot: teks(x['slot']),
                                    idRombel: teks(x['rombel']),
                                    kelompok: kel.isEmpty ? null : kel,
                                    rombel: rombel,
                                  )));
                          if (mounted) setState(() => _v++);
                        },
                        leading: Text(teks(x['jam']), style: const TextStyle(fontWeight: FontWeight.w800)),
                        title: Text('${teks(x['mapel'])} · ${teks(x['namaRombel'])}'),
                        subtitle: Text('${teks(x['namaMasa'])} · ${x['durasi']} menit${n > 1 ? ' · $n rombel' : ''}${teks(x['ruang']).isEmpty ? '' : ' · ${teks(x['ruang'])}'}\n'
                            'Pengawas: ${teks(x['pengawas'], 'belum ditentukan')}$teksBa'),
                        isThreeLine: true,
                        trailing: LencanaWaktuUjian(mulaiMs: mulai.toInt(), akhirMs: (akhir + 15 * 60000).toInt()),   // v1.124.4
                      ),
                    );
                  }),
              ],
            ]),
          );
        },
      ),
    );
  }
}

// ═════════════════════════ PANTAUAN RUANG ═════════════════════════

class PantauRuangScreen extends StatefulWidget {
  const PantauRuangScreen({super.key, required this.idSlot, required this.idRombel, this.kelompok, this.rombel = const []});
  final String idSlot;
  final String idRombel;
  /// v1.116.0: kelompok slot ('pw:<id pengawas>' atau kunci ruang) -> semua rombel pengawas di slot ini dalam satu layar.
  final String? kelompok;
  final List<Map<String, dynamic>> rombel;

  @override
  State<PantauRuangScreen> createState() => _PantauRuangScreenState();
}

class _PantauRuangScreenState extends State<PantauRuangScreen> {
  Map<String, dynamic>? _d;
  String? _galat;
  Timer? _ulang;
  bool _sibuk = false;
  String _saring = '';
  String _saringRombel = '';   // v1.116.0: '' = semua rombel
  // v1.93.2: jam server dihitung berjalan (selisih jam HP saat data diterima), jadi token terbuka tepat waktu
  // walau pemuatan berkala sedang gagal; pengawas juga bisa membuka token lebih awal secara manual.
  int _selisihJam = 0;
  bool _tokenManual = false;
  Timer? _detik;

  @override
  void initState() {
    super.initState();
    _muat();
    _ulang = Timer.periodic(const Duration(seconds: 15), (_) => _muat(diam: true));
    _detik = Timer.periodic(const Duration(seconds: 5), (_) {
      if (mounted && _d != null) setState(() {});
    });
  }

  @override
  void dispose() {
    _ulang?.cancel();
    _detik?.cancel();
    super.dispose();
  }

  // v1.93.3: nomor pemuatan; hasil pemuatan yang dimulai sebelum token diganti dibuang (tidak menimpa token baru)
  int _muatKe = 0;

  // v1.136.0: absen pengawas (selfie + GPS di lokasi ujian) sebelum token & tindakan terbuka
  String? _infoAbsen;
  bool _absenSibuk = false;

  Future<void> _absen() async {
    setState(() { _absenSibuk = true; _infoAbsen = 'Menyiapkan...'; });
    try {
      final pos = await umum.lokasiAkurat(info: (s) { if (mounted) setState(() => _infoAbsen = s); });
      if (!mounted) return;
      setState(() => _infoAbsen = 'Lokasi ±${pos.accuracy.round()} m. Ambil selfie di ruang ujian.');
      final foto = await umum.ambilFoto(selfie: true);
      if (foto == null) { if (mounted) setState(() => _infoAbsen = 'Dibatalkan.'); return; }
      if (mounted) setState(() => _infoAbsen = 'Mengirim absen...');
      final r = peta(await Api.instance('waStafPengawasAbsen', [
        _t, widget.idSlot, {'lat': pos.latitude, 'lng': pos.longitude, 'akurasi': pos.accuracy, 'mock': pos.isMocked, 'foto': foto}
      ], const Duration(minutes: 3)));
      if (!mounted) return;
      kabar(context, teks(r['pesan'], 'Absen pengawas tercatat.'));
      setState(() => _infoAbsen = null);
      await _muat(paksa: true);
    } on ApiException catch (e) {
      if (mounted) setState(() => _infoAbsen = e.ramah);
    } catch (e) {
      if (mounted) setState(() => _infoAbsen = '$e');
    } finally {
      if (mounted) setState(() => _absenSibuk = false);
    }
  }

  Widget _kartuAbsen(Map<String, dynamic> ab, int now) {
    final cs = Theme.of(context).colorScheme;
    if (ab['wajib'] != true) return const SizedBox.shrink();
    if (ab['sudah'] == true) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: Row(children: [
          const Icon(Icons.verified_rounded, color: Colors.green, size: 18),
          const SizedBox(width: 6),
          Expanded(child: Text('Anda sudah absen pengawas${teks(ab['jam']).isEmpty ? '' : ' pukul ${teks(ab['jam'])}'}.', style: const TextStyle(fontSize: 12.5))),
        ]),
      );
    }
    final buka = angka(ab['bukaMs']);
    final belumBuka = buka > 0 && now < buka;
    return Card(
      color: cs.errorContainer,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('ABSEN PENGAWAS', style: TextStyle(fontWeight: FontWeight.w800, letterSpacing: 1, color: cs.onErrorContainer)),
          const SizedBox(height: 4),
          Text('Token ujian dan tindakan pengawas terbuka setelah Anda absen: selfie langsung dari kamera di ${teks(ab['lokasi'], 'lokasi ujian')} '
              '(GPS dalam radius ${angka(ab['radius'], 30)} m). Absen ini menggantikan absen tatap muka hari ini.',
              style: TextStyle(fontSize: 12.5, color: cs.onErrorContainer)),
          const SizedBox(height: 8),
          FilledButton.icon(
            onPressed: _absenSibuk || belumBuka ? null : _absen,
            icon: _absenSibuk
                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.camera_front_rounded),
            label: Text(belumBuka ? 'Absen dibuka pukul ${_jamDari(buka)}' : 'Absen sekarang (selfie + lokasi)'),
          ),
          if (_infoAbsen != null) Padding(padding: const EdgeInsets.only(top: 6), child: Text(_infoAbsen!, style: TextStyle(fontSize: 12.5, color: cs.onErrorContainer))),
        ]),
      ),
    );
  }

  Future<void> _muat({bool diam = false, bool paksa = false}) async {
    if (_sibuk && !paksa) return;
    _sibuk = true;
    final ke = ++_muatKe;
    try {
      final kel = widget.kelompok;
      final d = kel == null ? await _pantauRuang(widget.idSlot, widget.idRombel) : await _pantauKelompok(widget.idSlot, kel, widget.rombel);
      if (!mounted || ke != _muatKe) return;
      _periksaBaru(d);
      final srv = angka(d['sekarangMs']);
      setState(() { _d = d; _galat = null; if (srv > 0) _selisihJam = (srv - DateTime.now().millisecondsSinceEpoch).toInt(); });
    } on ApiException catch (e) {
      if (mounted && (!diam || _d == null)) setState(() => _galat = e.ramah);
    } catch (_) {
    } finally {
      _sibuk = false;
    }
  }

  // v1.55.0: peringatan pelanggaran baru (getar + pemberitahuan) dibanding pemuatan sebelumnya.
  final Map<String, int> _pelLama = {};
  final Map<String, String> _stLama = {};
  bool _awal = true;

  void _periksaBaru(Map<String, dynamic> d) {
    final baru = <String>[];
    for (final s in daftar(d['siswa']).map(peta)) {
      final k = '${teks(s['idUjian'])}|${teks(s['nama'])}';
      final n = angka(s['pelanggaran']);
      final st = teks(s['status']);
      if (!_awal) {
        if (n > (_pelLama[k] ?? 0)) {
          baru.add('${_namaSiswa(s)}: ${teks(s['pelanggaranTerakhir'], 'pelanggaran')} (${angka(s['percobaan'])}/${angka(peta(d['sanksi'])['batasKeluar'], 3)})'
              '${_jamDari(angka(s['pelanggaranTerakhirMs'])).isEmpty ? '' : ' · ${_jamDari(angka(s['pelanggaranTerakhirMs']))}'}');
        } else if (st == 'Terputus' && _stLama[k] != 'Terputus') {
          baru.add('${_namaSiswa(s)}: aplikasi terputus');
        }
      }
      _pelLama[k] = n;
      _stLama[k] = st;
    }
    _awal = false;
    if (baru.isEmpty) return;
    HapticFeedback.vibrate();
    Future<void>.delayed(const Duration(milliseconds: 350), HapticFeedback.heavyImpact);
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        backgroundColor: Colors.red.shade800,
        duration: const Duration(seconds: 8),
        content: Text(baru.take(4).join('\n') + (baru.length > 4 ? '\n+${baru.length - 4} lainnya' : '')),
      ));
  }

  // urutan perhatian: pelanggaran berat / terkunci, terputus, baru melanggar (10 menit), lainnya
  int _bobot(Map<String, dynamic> s, int now) {
    if (s['berat'] == true || s['terkunci'] == true) return 0;
    if (teks(s['status']) == 'Terputus') return 1;
    final t = angka(s['pelanggaranTerakhirMs']);
    if (t > 0 && now - t < 10 * 60000) return 2;
    return 3;
  }

  /// v1.116.0: kunci ruang (rombel) milik siswa ini; layar per rombel memakai ruang layar.
  String _ruang(Map<String, dynamic> s) => teks(s['ruangId'], widget.idRombel);

  String _namaSiswa(Map<String, dynamic> s) =>
      widget.kelompok == null || teks(s['namaRombel']).isEmpty ? teks(s['nama']) : '${teks(s['nama'])} (${teks(s['namaRombel'])})';

  Future<void> _mintaPimpinan(Map<String, dynamic> s) async {
    final a = await _mintaAlasan('Minta pimpinan membuka kunci ${_namaSiswa(s)}?',
        'Ini kunci ke-${angka(s['kunciKe'])}. Koordinator Kurikulum, Kepala Sekolah, dan Admin akan menerima notifikasi untuk membukanya.');
    if (a == null || !mounted) return;
    final r = await jalankan(context, () => _pwAksi('minta', widget.idSlot, _ruang(s), 'waStafPengawasMintaBuka', [_t, widget.idSlot, _ruang(s), s['idUjian'], s['idRombel'], s['nama'], a], s: s, alasan: a),
        teksProses: 'Mengirim permintaan...');
    if (r.ok && mounted) { kabar(context, 'Permintaan terkirim ke pimpinan.'); _muat(); }
  }

  Future<String?> _mintaAlasan(String judul, String isi, {bool menit = false, void Function(int)? padaMenit}) async {
    final c = TextEditingController();
    var n = 10;
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => StatefulBuilder(
        builder: (d, set) => AlertDialog(
          title: Text(judul),
          content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(isi, style: const TextStyle(fontSize: 13)),
            if (menit) ...[
              const SizedBox(height: 10),
              Wrap(spacing: 6, children: [
                for (final m in [5, 10, 15, 20, 30]) ChoiceChip(label: Text('+$m menit'), selected: n == m, onSelected: (_) => set(() => n = m)),
              ]),
            ],
            const SizedBox(height: 10),
            TextField(controller: c, maxLines: 2, decoration: const InputDecoration(labelText: 'Alasan (dicatat di berita acara)')),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Batal')),
            FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('Lanjut')),
          ],
        ),
      ),
    );
    final a = c.text.trim();
    c.dispose();
    if (ok != true) return null;
    if (a.length < 5) {
      if (mounted) kabar(context, 'Tulis alasan minimal 5 huruf.', galat: true);
      return null;
    }
    padaMenit?.call(n);
    return a;
  }

  Future<void> _bukaKunci(Map<String, dynamic> s) async {
    final a = await _mintaAlasan('Buka kunci ${_namaSiswa(s)}?', 'Siswa bisa melanjutkan ujian dengan sisa waktunya. Hitungan pelanggaran kembali ke 0, tetapi riwayatnya tetap tercatat.');
    if (a == null || !mounted) return;
    final r = await jalankan(context, () => _pwAksi('buka', widget.idSlot, _ruang(s), 'waStafPengawasBukaKunci', [_t, widget.idSlot, _ruang(s), s['idUjian'], s['idRombel'], s['nama'], a], s: s, alasan: a), teksProses: 'Membuka kunci...');
    if (r.ok && mounted) { kabar(context, 'Kunci dibuka. Minta siswa menekan "Lanjutkan ujian".'); _muat(); }
  }

  Future<void> _tambahWaktu(Map<String, dynamic> s) async {
    var menit = 10;
    final a = await _mintaAlasan('Tambah waktu ${_namaSiswa(s)}', 'Waktu tambahan langsung diterima aplikasi siswa dalam ±1 menit. Total tambahan maksimal 60 menit.',
        menit: true, padaMenit: (n) => menit = n);
    if (a == null || !mounted) return;
    final r = await jalankan(context, () => _pwAksi('tambah', widget.idSlot, _ruang(s), 'waStafPengawasTambahWaktu', [_t, widget.idSlot, _ruang(s), s['idUjian'], s['idRombel'], s['nama'], menit, a], s: s, alasan: a, menit: menit),
        teksProses: 'Menambah waktu...');
    if (r.ok && mounted) { kabar(context, 'Waktu ditambah $menit menit.'); _muat(); }
  }

  Future<void> _izinPerangkat(Map<String, dynamic> s) async {
    final a = await _mintaAlasan('Izinkan perangkat baru untuk ${_namaSiswa(s)}?',
        'Perangkat terdaftar (${teks(s['perangkat'], '-')}) dilepas. Perangkat berikutnya yang dipakai siswa untuk melanjutkan ujian akan terdaftar. Gunakan hanya bila ponsel siswa rusak, mati, atau bermasalah.');
    if (a == null || !mounted) return;
    final r = await jalankan(context, () => _pwAksi('perangkat', widget.idSlot, _ruang(s), 'waStafPengawasIzinPerangkat', [_t, widget.idSlot, _ruang(s), s['idUjian'], s['idRombel'], s['nama'], a], s: s, alasan: a),
        teksProses: 'Mengizinkan perangkat baru...');
    if (r.ok && mounted) { kabar(context, 'Siswa bisa melanjutkan dari perangkat baru.'); _muat(); }
  }

  Future<void> _gantiToken() async {
    if (!await konfirmasi(context, 'Ganti token?', 'Token lama tidak berlaku lagi untuk siswa yang belum mulai. Siswa yang sedang mengerjakan tidak terpengaruh. Token berlaku untuk semua ruang di slot ini.',
        ya: 'Ganti')) {
      return;
    }
    if (!mounted) return;
    final r = await jalankan(context, () async => peta(await _pwAksi('token', widget.idSlot, widget.idRombel, 'waStafPengawasToken', [_t, widget.idSlot, widget.idRombel])), teksProses: 'Membuat token baru...');
    if (!r.ok || !mounted) return;
    final baru = teks(r.data!['token']);
    final d = _d;
    if (baru.isNotEmpty && d != null) {
      _muatKe++;   // buang hasil pemuatan berkala yang masih berjalan (berisi token lama)
      setState(() => d['slot'] = {...peta(d['slot']), 'token': baru});
      kabar(context, 'Token baru: $baru');
    }
    _muat(paksa: true);
  }

  void _rinci(Map<String, dynamic> s) {
    final log = daftar(s['log']).map(peta).toList();
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (c) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.of(c).size.height * 0.8),
          child: ListView(shrinkWrap: true, padding: const EdgeInsets.fromLTRB(16, 0, 16, 16), children: [
            Text(_namaSiswa(s), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
            Text('Status: ${teks(s['status'])}${teks(s['mulai']).isEmpty ? '' : ' · mulai ${teks(s['mulai'])}'}${teks(s['selesai']).isEmpty ? '' : ' · selesai ${teks(s['selesai'])}'}'
                '${s['sisaMenit'] == null ? '' : ' · sisa ${s['sisaMenit']} menit'}${angka(s['tambahMenit']) > 0 ? ' · tambahan ${s['tambahMenit']} menit' : ''}'
                '${teks(s['detak']).isEmpty ? '' : ' · tersambung terakhir ${teks(s['detak'])}'}'
                '${teks(s['perangkat']).isEmpty ? '' : ' · perangkat ${teks(s['perangkat'])}'}'),
            const SizedBox(height: 10),
            if (angka(s['kunciKe']) > 0 || s['berat'] == true)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(color: Colors.red.shade50, borderRadius: BorderRadius.circular(10)),
                  child: Text(
                    s['berat'] == true
                        ? 'PELANGGARAN BERAT: terkunci ${angka(s['kunciKe'])} kali. Jawaban dikirim otomatis apa adanya dan menunggu keputusan Kepala Sekolah (nilai tetap, susulan, atau dibatalkan).'
                        : 'Sudah terkunci ${angka(s['kunciKe'])} kali.${s['perluPimpinan'] == true ? ' Kunci ini hanya dapat dibuka pimpinan.' : ''}'
                            '${s['minta'] == true ? ' Permintaan buka sudah dikirim ke pimpinan.' : ''}',
                    style: TextStyle(color: Colors.red.shade900, fontSize: 13, fontWeight: FontWeight.w600),
                  ),
                ),
              ),
            const SizedBox(height: 10),
            Wrap(spacing: 8, runSpacing: 8, children: [
              if (s['terkunci'] == true && s['berat'] != true && (s['perluPimpinan'] != true || _d?['pimpinan'] == true))
                FilledButton.icon(onPressed: () { Navigator.pop(c); _bukaKunci(s); }, icon: const Icon(Icons.lock_open_rounded), label: const Text('Buka kunci')),
              if (s['terkunci'] == true && s['berat'] != true && s['perluPimpinan'] == true && _d?['pimpinan'] != true)
                FilledButton.icon(
                  onPressed: () { Navigator.pop(c); _mintaPimpinan(s); },
                  icon: const Icon(Icons.support_agent_rounded),
                  label: Text(s['minta'] == true ? 'Kirim ulang permintaan' : 'Minta pimpinan membuka'),
                ),
              if (teks(s['status']) == 'Mengerjakan' || teks(s['status']) == 'Terputus' || s['terkunci'] == true)
                OutlinedButton.icon(onPressed: () { Navigator.pop(c); _tambahWaktu(s); }, icon: const Icon(Icons.more_time_rounded), label: const Text('Tambah waktu')),
              if (teks(s['perangkat']).isNotEmpty && teks(s['status']) != 'Selesai')
                OutlinedButton.icon(onPressed: () { Navigator.pop(c); _izinPerangkat(s); }, icon: const Icon(Icons.phonelink_setup_rounded), label: const Text('Izinkan perangkat baru')),
            ]),
            const SizedBox(height: 12),
            const Text('Riwayat kejadian', style: TextStyle(fontWeight: FontWeight.w700)),
            if (log.isEmpty) const Text('Tidak ada kejadian tercatat.', style: TextStyle(fontSize: 13)),
            for (final l in log)
              ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                leading: Icon(teks(l['oleh']) == 'Sistem' ? Icons.warning_amber_rounded : Icons.person_outline_rounded,
                    color: teks(l['oleh']) == 'Sistem' ? Colors.orange.shade800 : null),
                title: Text(teks(l['jenis'])),
                subtitle: Text('${teks(l['waktu']).length >= 16 ? teks(l['waktu']).substring(11, 16) : teks(l['waktu'])} · ${teks(l['detail'])}'
                    '${teks(l['oleh']) == 'Sistem' ? '' : ' · oleh ${teks(l['oleh'])}'}'),
              ),
          ]),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final d = _d;
    if (d == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Pantau ruang')),
        body: _galat != null ? PesanGalat(pesan: _galat!, ulangi: _muat) : const Center(child: CircularProgressIndicator()),
      );
    }
    final sl = peta(d['slot']), ms = peta(d['masa']);
    final siswa = daftar(d['siswa']).map(peta).toList();
    // v1.116.0: mode gabungan per slot -> saring per rombel; hitungan status dari daftar yang sedang ditampilkan
    final dr = daftar(d['daftarRombel']).map(peta).toList();
    final multi = widget.kelompok != null && dr.length > 1;
    final saringRombel = multi && dr.any((r) => teks(r['rombel']) == _saringRombel) ? _saringRombel : '';
    final dasar = saringRombel.isEmpty ? siswa : siswa.where((s) => teks(s['ruangId']) == saringRombel).toList();
    final rk = <String, int>{};
    for (final s in dasar) {
      final st = teks(s['status']);
      rk[st] = (rk[st] ?? 0) + 1;
    }
    final now = DateTime.now().millisecondsSinceEpoch + _selisihJam;   // jam server, berjalan
    final dibuka = _tokenManual || angka(sl['mulaiMs']) <= 0 || now >= angka(sl['mulaiMs']) - 30 * 60000;
    final tampil = (_saring.isEmpty ? [...dasar] : dasar.where((s) => teks(s['status']) == _saring).toList())
      ..sort((a, b) {
        final x = _bobot(a, now).compareTo(_bobot(b, now));
        if (x != 0) return x;
        final y = multi ? teks(a['namaRombel']).compareTo(teks(b['namaRombel'])) : 0;
        return y != 0 ? y : teks(a['nama']).compareTo(teks(b['nama']));
      });
    final perhatian = siswa.where((s) => _bobot(s, now) < 3).length;
    final idSatu = teks(d['rombel'], widget.idRombel);
    return Scaffold(
      appBar: AppBar(
        title: Text('${teks(sl['mapel'])} · ${teks(d['namaRombel'])}', overflow: TextOverflow.ellipsis),
        actions: [
          IconButton(tooltip: 'Muat ulang', onPressed: _muat, icon: const Icon(Icons.refresh_rounded)),
          PopupMenuButton<String>(
            onSelected: (v) async {
              if (v == 'hadir') await cetakDaftarHadir(context, d);
              if (v == 'hadir1' && context.mounted) {
                final r = await _pilihRombel(context, dr, 'Daftar hadir rombel');
                if (r != null && context.mounted) await cetakDaftarHadir(context, _hanyaRombel(d, teks(r['rombel'])));
              }
              if (v == 'ba' && context.mounted) {
                await Navigator.of(context).push(MaterialPageRoute(
                    builder: (_) => multi
                        ? BeritaAcaraUjianScreen(idSlot: widget.idSlot, idRombel: idSatu, kelompok: widget.kelompok, rombel: dr)
                        : BeritaAcaraUjianScreen(idSlot: widget.idSlot, idRombel: idSatu)));
              }
              if (v == 'ba1' && context.mounted) {
                final r = await _pilihRombel(context, dr, 'Berita acara rombel');
                if (r != null && context.mounted) {
                  await Navigator.of(context).push(MaterialPageRoute(builder: (_) => BeritaAcaraUjianScreen(idSlot: widget.idSlot, idRombel: teks(r['rombel']))));
                }
              }
            },
            itemBuilder: (_) => [
              PopupMenuItem(value: 'hadir', child: Text(multi ? 'Cetak daftar hadir (semua rombel)' : 'Cetak daftar hadir')),
              if (multi) const PopupMenuItem(value: 'hadir1', child: Text('Cetak daftar hadir per rombel')),
              PopupMenuItem(value: 'ba', child: Text(multi ? 'Berita acara gabungan (semua rombel)' : 'Berita acara')),
              if (multi) const PopupMenuItem(value: 'ba1', child: Text('Berita acara per rombel')),
            ],
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _muat,
        child: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 32), children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(teks(ms['nama']), style: const TextStyle(fontWeight: FontWeight.w800)),
                Text('${_hari(teks(sl['tanggal']))}, ${_tglPanjang(teks(sl['tanggal']))} · ${teks(sl['jam'])}–${_jamDari(angka(sl['akhirMs']))} · ${sl['durasi']} menit'),
                Text('Ruang: ${teks(d['ruang'], '-')} · Pengawas: ${teks(d['pengawas'], 'belum ditentukan')}'),
                if (multi) Text('${dr.length} rombel · ${siswa.length} peserta: ${teks(d['namaRombel'])}', style: const TextStyle(fontSize: 12.5)),
                if (angka(sl['masukSampaiMs']) > 0) Text('Batas masuk ${_jamDari(angka(sl['masukSampaiMs']))}', style: const TextStyle(fontSize: 12.5)),
              ]),
            ),
          ),
          _kartuAbsen(peta(d['absen']), now.toInt()),
          if (teks(sl['token']).isEmpty && sl['tokenTertahan'] == true)
            const Card(
              child: ListTile(
                leading: Icon(Icons.lock_rounded),
                title: Text('Token ujian terkunci'),
                subtitle: Text('Absen pengawas dulu untuk melihat token.'),
              ),
            ),
          if (teks(sl['token']).isNotEmpty)
            Card(
              color: Theme.of(context).colorScheme.primaryContainer,
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Row(children: [
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      const Text('TOKEN UJIAN', style: TextStyle(fontWeight: FontWeight.w700, letterSpacing: 1)),
                      Text(dibuka ? teks(sl['token']) : '••••••', style: const TextStyle(fontSize: 34, fontWeight: FontWeight.w900, letterSpacing: 6)),
                      Text(dibuka ? 'Umumkan kepada siswa saat ujian dimulai.' : 'Token tampil otomatis 30 menit sebelum ujian.', style: const TextStyle(fontSize: 12)),
                      if (!dibuka)
                        TextButton.icon(
                          style: TextButton.styleFrom(padding: EdgeInsets.zero, visualDensity: VisualDensity.compact),
                          onPressed: () async {
                            if (await konfirmasi(context, 'Tampilkan token sekarang?', 'Jangan umumkan token sebelum siswa siap di ruang ujian.', ya: 'Tampilkan') && mounted) {
                              setState(() => _tokenManual = true);
                            }
                          },
                          icon: const Icon(Icons.visibility_rounded, size: 18),
                          label: const Text('Tampilkan sekarang'),
                        ),
                    ]),
                  ),
                  // v1.93.3: salin token untuk ditempel ke grup WhatsApp / papan pengumuman
                  if (dibuka)
                    IconButton(
                      tooltip: 'Salin token',
                      onPressed: () async {
                        await Clipboard.setData(ClipboardData(text: teks(sl['token'])));
                        if (context.mounted) kabar(context, 'Token ${teks(sl['token'])} disalin.');
                      },
                      icon: const Icon(Icons.copy_rounded),
                    ),
                  if (dibuka) IconButton(tooltip: 'Ganti token', onPressed: _gantiToken, icon: const Icon(Icons.autorenew_rounded)),
                ]),
              ),
            ),
          const SizedBox(height: 6),
          if (multi) ...[
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(children: [
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: ChoiceChip(
                      avatar: const Icon(Icons.groups_rounded, size: 18),
                      label: Text('Semua rombel ${siswa.length}'),
                      selected: saringRombel.isEmpty,
                      onSelected: (_) => setState(() => _saringRombel = '')),
                ),
                for (final r in dr)
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ChoiceChip(
                      label: Text('${teks(r['namaRombel'])} ${angka(r['jumlah'])}'),
                      selected: saringRombel == teks(r['rombel']),
                      onSelected: (_) => setState(() => _saringRombel = saringRombel == teks(r['rombel']) ? '' : teks(r['rombel'])),
                    ),
                  ),
              ]),
            ),
            const SizedBox(height: 6),
          ],
          Wrap(spacing: 6, runSpacing: 6, children: [
            ChoiceChip(label: Text('Semua ${dasar.length}'), selected: _saring.isEmpty, onSelected: (_) => setState(() => _saring = '')),
            for (final s in ['Belum hadir', 'Mengerjakan', 'Terputus', 'Terkunci', 'Selesai', 'Waktu habis'])
              if ((rk[s] ?? 0) != 0)
                ChoiceChip(label: Text('$s ${rk[s]}'), selected: _saring == s, onSelected: (_) => setState(() => _saring = _saring == s ? '' : s)),
          ]),
          const SizedBox(height: 6),
          if (perhatian > 0)
            Card(
              color: Colors.red.shade50,
              child: ListTile(
                dense: true,
                leading: Icon(Icons.notification_important_rounded, color: Colors.red.shade800),
                title: Text('Perlu perhatian: $perhatian siswa${saringRombel.isEmpty ? '' : ' (semua rombel)'}',
                    style: TextStyle(fontWeight: FontWeight.w800, color: Colors.red.shade900)),
                subtitle: const Text('Terkunci, terputus, atau baru melanggar dalam 10 menit terakhir. Ditampilkan paling atas.'),
              ),
            ),
          if (dasar.isEmpty) const Kosong(pesan: 'Tidak ada peserta di ruang ini.'),
          for (final s in tampil)
            Card(
              margin: const EdgeInsets.symmetric(vertical: 3),
              color: switch (_bobot(s, now)) {
                0 => Colors.red.withValues(alpha: 0.10),
                1 => Colors.orange.withValues(alpha: 0.10),
                2 => Colors.amber.withValues(alpha: 0.12),
                _ => null,
              },
              shape: _bobot(s, now) == 0 ? RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: BorderSide(color: Colors.red.shade400, width: 1.5)) : null,
              child: ListTile(
                dense: true,
                onTap: () => _rinci(s),
                title: Text(teks(s['nama']), style: TextStyle(fontWeight: _bobot(s, now) < 3 ? FontWeight.w800 : FontWeight.w500)),
                subtitle: Text([
                  if (multi && teks(s['namaRombel']).isNotEmpty) teks(s['namaRombel']),
                  if (s['berat'] == true) 'PELANGGARAN BERAT',
                  if (s['kurangHadir'] != null) 'kehadiran ${peta(s['kurangHadir'])['persen']}%: perlu persetujuan KS',
                  if (angka(s['kunciKe']) > 0 && s['berat'] != true) 'kunci ke-${s['kunciKe']}${s['perluPimpinan'] == true ? ' (pimpinan)' : ''}',
                  if (_bobot(s, now) == 2 && teks(s['pelanggaranTerakhir']).isNotEmpty) '${teks(s['pelanggaranTerakhir'])} ${_jamDari(angka(s['pelanggaranTerakhirMs']))}',
                  if (teks(s['mulai']).isNotEmpty) 'mulai ${teks(s['mulai'])}',
                  if (s['sisaMenit'] != null) 'sisa ${s['sisaMenit']} mnt',
                  if (teks(s['selesai']).isNotEmpty) 'selesai ${teks(s['selesai'])}',
                  if (angka(s['tambahMenit']) > 0) '+${s['tambahMenit']} mnt',
                  if (angka(s['pelanggaran']) > 0) '${s['pelanggaran']} pelanggaran',
                ].join(' · ')),
                trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                  if (angka(s['pelanggaran']) > 0) Padding(padding: const EdgeInsets.only(right: 6), child: Icon(Icons.warning_amber_rounded, color: Colors.orange.shade800, size: 20)),
                  Lencana(teks(s['status']), warna: _warnaStatus(teks(s['status']))),
                ]),
              ),
            ),
          const SizedBox(height: 10),
          Text('Diperbarui otomatis tiap 15 detik; ponsel bergetar saat ada pelanggaran baru. "Terputus" = aplikasi siswa tidak tersambung lebih dari 3 menit saat mengerjakan.',
              style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.onSurfaceVariant)),
        ]),
      ),
    );
  }
}

// ═════════════════════════ CETAK ═════════════════════════

const _css = '.kop{text-align:center;border-bottom:3px double #333;padding-bottom:6px;margin-bottom:10px}.lb{font-size:15pt;font-weight:bold}'
    'h2{text-align:center;font-size:13pt;margin:10px 0 2px;text-decoration:underline}.sub{text-align:center;margin-bottom:12px}'
    'table{border-collapse:collapse;width:100%}th,td{border:1px solid #555;padding:4px 6px;font-size:10pt;vertical-align:top}th{font-weight:bold}.c{text-align:center}'
    '.id td{border:none;padding:2px 4px;font-size:10.5pt}.isi{font-size:10.5pt;line-height:1.6;text-align:justify}'
    '.ttd{width:100%;margin-top:18px}.ttd td{border:none;text-align:center;vertical-align:top;font-size:10.5pt}.ttd img{height:22mm}';

String _kop(Map<String, dynamic> sk) => '<div class="kop"><div class="lb">${escHtml(teks(sk['nama'], kNamaSekolah).toUpperCase())}</div>'
    '<div>NPSN ${escHtml(kNpsn)} · ${escHtml(teks(sk['alamat'], kAlamatLembaga))}</div></div>';

String _identitas(Map<String, dynamic> d) {
  final sl = peta(d['slot']), ms = peta(d['masa']);
  final baris = [
    ['Jenis ujian', '${_namaJenis[teks(ms['jenis'])] ?? teks(ms['jenis'])} · ${teks(ms['nama'])}'],
    ['Semester', teks(ms['smt'])],
    ['Mata pelajaran', teks(sl['mapel'])],
    ['Rombel / ruang', '${teks(d['namaRombel'])}${teks(d['ruang']).isEmpty ? '' : ' / ${teks(d['ruang'])}'}'],
    ['Hari, tanggal', '${_hari(teks(sl['tanggal']))}, ${_tglPanjang(teks(sl['tanggal']))}'],
    ['Waktu', '${teks(sl['jam'])} – ${_jamDari(angka(sl['akhirMs']))} WIB (${sl['durasi']} menit)'],
  ];
  return '<table class="id">${baris.map((b) => '<tr><td style="width:32%">${escHtml(b[0])}</td><td>: ${escHtml(b[1])}</td></tr>').join()}</table>';
}

/// Daftar hadir peserta ujian satu ruang (F4), dari data sistem.
Future<void> cetakDaftarHadir(BuildContext context, Map<String, dynamic> d) async {
  final dr = daftar(d['daftarRombel']).map(peta).toList();
  final multi = dr.length > 1;   // v1.116.0: gabungan beberapa rombel -> kolom rombel, urut rombel lalu nama
  final siswa = daftar(d['siswa']).map(peta).toList();
  if (multi) {
    siswa.sort((a, b) {
      final x = teks(a['namaRombel']).compareTo(teks(b['namaRombel']));
      return x != 0 ? x : teks(a['nama']).compareTo(teks(b['nama']));
    });
  }
  final sl = peta(d['slot']);
  final b = StringBuffer()
    ..write(_kop(peta(d['sekolah'])))
    ..write('<h2>DAFTAR HADIR PESERTA UJIAN</h2><div class="sub">Pelaksanaan serentak melalui aplikasi TH.E-Course</div>')
    ..write(_identitas(d))
    ..write('<br><table><tr><th style="width:6%">No</th><th>Nama peserta</th>${multi ? '<th style="width:9%">Rombel</th>' : ''}<th style="width:15%">NISN</th><th style="width:14%">Kehadiran</th>'
        '<th style="width:11%">Mulai</th><th style="width:11%">Selesai</th><th style="width:12%">Pelanggaran</th></tr>');
  var no = 0, hadir = 0;
  for (final s in siswa) {
    no++;
    final h = teks(s['status']) != 'Belum hadir';
    if (h) hadir++;
    b.write('<tr><td class="c">$no</td><td>${escHtml(s['nama'])}</td>${multi ? '<td class="c">${escHtml(s['namaRombel'])}</td>' : ''}<td class="c">${escHtml(s['nisn'])}</td><td class="c">${h ? 'Hadir' : 'Tidak hadir'}</td>'
        '<td class="c">${escHtml(s['mulai'])}</td><td class="c">${escHtml(s['selesai'])}</td><td class="c">${angka(s['pelanggaran'])}</td></tr>');
  }
  b.write('</table><p class="isi">Jumlah peserta terdaftar $no orang, hadir $hadir orang, tidak hadir ${no - hadir} orang.');
  if (multi) {
    final per = <String>[];
    for (final r in dr) {
      final ss = siswa.where((s) => teks(s['ruangId']) == teks(r['rombel'])).toList();
      final hh = ss.where((s) => teks(s['status']) != 'Belum hadir').length;
      per.add('${escHtml(r['namaRombel'])}: ${ss.length} terdaftar, $hh hadir');
    }
    b.write('<br>Rincian per rombel: ${per.join('; ')}.');
  }
  b.write('</p>');
  b.write('<table class="ttd"><tr><td></td><td>${escHtml(_tglPanjang(teks(sl['tanggal'])))}<br>Pengawas<br><br><br><br><br><b><u>${escHtml(teks(d['pengawas'], '..............................'))}</u></b></td></tr></table>');
  final namaBerkas = multi ? '${dr.length}_rombel' : teks(d['namaRombel']);
  await htmlKePdf(context, nama: 'Daftar_Hadir_${teks(sl['mapel'])}_${namaBerkas}_${teks(sl['tanggal'])}.pdf'.replaceAll(' ', '_'), args: [_t, dokumenA4(b.toString(), _css)]);
}

/// Naskah berita acara (HTML F4). Redaksi baku + pelanggaran otomatis + tindakan pengawas + keterangan + tanda tangan.
String htmlBeritaAcara(Map<String, dynamic> d, {required String keterangan, required String ttd, required String pengawas, String waktuSimpan = ''}) {
  final siswa = daftar(d['siswa']).map(peta).toList();
  final sl = peta(d['slot']), ms = peta(d['masa']), sk = peta(d['sekolah']);
  final kej = daftar(d['kejadian']).map(peta).toList();
  final pel = kej.where((k) => k['sistem'] == true).toList();
  final tindak = kej.where((k) => k['sistem'] != true).toList();
  final tidak = siswa.where((s) => teks(s['status']) == 'Belum hadir').toList();
  final hadir = siswa.length - tidak.length;
  final jenisNama = _namaJenis[teks(ms['jenis'])] ?? teks(ms['jenis']);
  final dr = daftar(d['daftarRombel']).map(peta).toList();
  final multi = dr.length > 1;
  final b = StringBuffer()
    ..write(_kop(sk))
    ..write('<h2>BERITA ACARA PELAKSANAAN UJIAN</h2><div class="sub">${escHtml(jenisNama.toUpperCase())} · ${escHtml(teks(ms['nama']))}</div>')
    ..write('<p class="isi">Pada hari ini <b>${escHtml(_hari(teks(sl['tanggal'])))}</b>, tanggal <b>${escHtml(_tglPanjang(teks(sl['tanggal'])))}</b>, '
        'pukul ${escHtml(teks(sl['jam']))} sampai ${escHtml(_jamDari(angka(sl['akhirMs'])))} WIB, telah diselenggarakan ${escHtml(jenisNama)} '
        '(${escHtml(teks(ms['nama']))}) Semester ${escHtml(ms['smt'])} mata pelajaran <b>${escHtml(sl['mapel'])}</b> bagi peserta didik rombel '
        '<b>${escHtml(d['namaRombel'])}</b>${teks(d['ruang']).isEmpty ? '' : ' di ruang ${escHtml(d['ruang'])}'} pada ${escHtml(teks(sk['nama'], kNamaSekolah))}. '
        'Ujian dilaksanakan serentak melalui aplikasi TH.E-Course dengan token ujian, pengacakan soal dan jawaban per peserta, '
        'serta pencatatan otomatis setiap kali peserta keluar dari aplikasi.</p>')
    ..write(_identitas(d))
    ..write('<p class="isi"><b>A. Kehadiran.</b> Peserta terdaftar ${siswa.length} orang, hadir dan mengerjakan $hadir orang, tidak hadir ${tidak.length} orang'
        '${multi ? (tidak.isEmpty ? '.' : ', dengan rincian per rombel sebagai berikut:') : (tidak.isEmpty ? '.' : ', yaitu: ${tidak.map((s) => escHtml(s['nama'])).join(', ')}.')}</p>');
  // v1.116.0: berita acara gabungan beberapa rombel -> rekap kehadiran per rombel + kolom rombel di tabel kejadian
  if (multi) {
    b.write('<table><tr><th style="width:6%">No</th><th style="width:12%">Rombel</th><th style="width:11%">Terdaftar</th><th style="width:11%">Hadir</th>'
        '<th style="width:11%">Tidak hadir</th><th>Nama yang tidak hadir</th></tr>');
    var i = 0;
    for (final r in dr) {
      i++;
      final ss = siswa.where((s) => teks(s['ruangId']) == teks(r['rombel'])).toList();
      final tt = ss.where((s) => teks(s['status']) == 'Belum hadir').toList();
      b.write('<tr><td class="c">$i</td><td class="c">${escHtml(r['namaRombel'])}</td><td class="c">${ss.length}</td><td class="c">${ss.length - tt.length}</td>'
          '<td class="c">${tt.length}</td><td>${tt.isEmpty ? '-' : tt.map((s) => escHtml(s['nama'])).join(', ')}</td></tr>');
    }
    b.write('</table>');
  }
  b.write('<p class="isi"><b>B. Catatan aktivitas mencurigakan yang terekam sistem.</b> '
      '${pel.isEmpty ? 'Selama ujian berlangsung tidak terekam aktivitas mencurigakan.' : 'Selama ujian berlangsung terekam ${pel.length} kejadian sebagai berikut:'}</p>');
  if (pel.isNotEmpty) {
    b.write('<table><tr><th style="width:6%">No</th><th style="width:10%">Jam</th><th style="width:26%">Nama peserta</th>'
        '${multi ? '<th style="width:10%">Rombel</th>' : ''}<th style="width:20%">Mata pelajaran</th><th>Kejadian</th></tr>');
    var i = 0;
    for (final k in pel) {
      i++;
      b.write('<tr><td class="c">$i</td><td class="c">${escHtml(k['jam'])}</td><td>${escHtml(k['nama'])}</td>${multi ? '<td class="c">${escHtml(k['namaRombel'])}</td>' : ''}<td>${escHtml(sl['mapel'])}</td>'
          '<td>${escHtml(k['jenis'])}${teks(k['detail']).isEmpty ? '' : ' (${escHtml(k['detail'])})'}</td></tr>');
    }
    b.write('</table>');
  }
  b.write('<p class="isi"><b>C. Tindakan pengawas.</b> ${tindak.isEmpty ? 'Tidak ada tindakan khusus (buka kunci atau tambahan waktu).' : ''}</p>');
  if (tindak.isNotEmpty) {
    b.write('<table><tr><th style="width:6%">No</th><th style="width:10%">Jam</th><th style="width:26%">Nama peserta</th>'
        '${multi ? '<th style="width:10%">Rombel</th>' : ''}<th style="width:24%">Tindakan</th><th>Alasan</th></tr>');
    var i = 0;
    for (final k in tindak) {
      i++;
      b.write('<tr><td class="c">$i</td><td class="c">${escHtml(k['jam'])}</td><td>${escHtml(k['nama'])}</td>${multi ? '<td class="c">${escHtml(k['namaRombel'])}</td>' : ''}'
          '<td>${escHtml(k['jenis'])}</td><td>${escHtml(k['detail'])}</td></tr>');
    }
    b.write('</table>');
  }
  b.write('<p class="isi"><b>D. Keterangan pengawas.</b><br>${escHtml(keterangan).replaceAll('\n', '<br>')}</p>');
  b.write('<p class="isi">Demikian berita acara ini dibuat dengan sebenarnya untuk dapat dipergunakan sebagaimana mestinya.</p>');
  final kota = teks(sk['kota']);
  b.write('<table class="ttd"><tr><td>Mengetahui,<br>Kepala ${escHtml(teks(sk['nama'], kNamaSekolah))}<br><br><br><br><br>${teks(sk['kepala']).isEmpty ? '<b><u>..............................</u></b>' : ttdKs('<b><u>${escHtml(teks(sk['kepala']))}</u></b>')}</td>'
      '<td>${escHtml(kota)}${kota.isEmpty ? '' : ', '}${escHtml(_tglPanjang(teks(sl['tanggal'])))}<br>Pengawas<br>'
      '${ttd.isEmpty ? '<br><br><br><br>' : '<img src="$ttd">'}<br><b><u>${escHtml(pengawas.isEmpty ? '..............................' : pengawas)}</u></b>'
      '${waktuSimpan.isEmpty ? '' : '<br><span style="font-size:8pt;color:#555">Ditandatangani digital ${escHtml(waktuSimpan)}</span>'}</td></tr></table>');
  return b.toString();
}

// ═════════════════════════ BERITA ACARA ═════════════════════════

class BeritaAcaraUjianScreen extends StatefulWidget {
  const BeritaAcaraUjianScreen({super.key, required this.idSlot, required this.idRombel, this.kelompok, this.rombel = const []});
  final String idSlot;
  final String idRombel;
  /// v1.116.0: berita acara gabungan satu slot (isi per rombel); disimpan sebagai berita acara tiap rombel.
  final String? kelompok;
  final List<Map<String, dynamic>> rombel;

  @override
  State<BeritaAcaraUjianScreen> createState() => _BeritaAcaraUjianScreenState();
}

class _BeritaAcaraUjianScreenState extends State<BeritaAcaraUjianScreen> {
  Map<String, dynamic>? _d;
  String? _galat;
  final _ket = TextEditingController();
  final _pad = GlobalKey<_PadTandaTanganState>();
  String _ttdLama = '';

  @override
  void initState() {
    super.initState();
    _muat();
  }

  @override
  void dispose() {
    _ket.dispose();
    super.dispose();
  }

  Future<void> _muat() async {
    try {
      final kel = widget.kelompok;
      final Map<String, dynamic> d;
      if (kel == null) {
        d = await _baRuang(widget.idSlot, widget.idRombel);
      } else {
        final sb = await keuBaca(_t, 'pw_ba_baca2', {'p_slot': widget.idSlot, 'p_kelompok': kel});
        if (sb != null && teks(sb['galat']).isNotEmpty) throw ApiException(teks(sb['galat']));
        if (sb != null && sb['siswa'] is List) {
          d = sb;
        } else {
          if (widget.rombel.isEmpty) throw ApiException('Data ruang belum tersedia. Muat ulang daftar tugas.');
          final bagian = await Future.wait([for (final r in widget.rombel) _baRuang(widget.idSlot, teks(r['rombel']))]);
          d = _gabung(bagian, widget.rombel, kel);
        }
      }
      final ba = peta(d['beritaAcara']);
      if (!mounted) return;
      setState(() {
        _d = d;
        if (_ket.text.isEmpty) _ket.text = teks(ba['keterangan']);
        _ttdLama = teks(ba['ttd']);
        _galat = null;
      });
    } on ApiException catch (e) {
      if (mounted) setState(() => _galat = e.ramah);
    }
  }

  Future<String> _ttd() async {
    final p = _pad.currentState;
    if (p != null && p.ada) return await p.png();
    return _ttdLama;
  }

  Future<void> _simpan() async {
    final ket = _ket.text.trim();
    if (ket.length < 10) return kabar(context, 'Keterangan pengawas wajib diisi (minimal 10 huruf).', galat: true);
    final ttd = await _ttd();
    if (!mounted) return;
    if (ttd.isEmpty) return kabar(context, 'Bubuhkan tanda tangan di kotak tanda tangan.', galat: true);
    final kel = widget.kelompok;
    final rombel = daftar(_d?['daftarRombel']).map(peta).toList();
    final r = await jalankan(context, () async {
      if (kel == null) return _baSimpanRuang(widget.idSlot, widget.idRombel, ket, ttd);
      // v1.116.0: gabungan -> satu panggilan Supabase menyimpan berita acara semua rombel; basi -> per rombel
      final sb = await keuBaca(_t, 'pw_ba_simpan2', {'p_slot': widget.idSlot, 'p_kelompok': kel, 'p_keterangan': ket, 'p_ttd': ttd});
      if (sb != null) {
        if (teks(sb['galat']).isNotEmpty) throw ApiException(teks(sb['galat']));
        return sb;
      }
      final daftarSimpan = rombel.isNotEmpty ? rombel : widget.rombel;
      dynamic hasil;
      for (final x in daftarSimpan) {
        hasil = await _baSimpanRuang(widget.idSlot, teks(x['rombel']), ket, ttd);
      }
      return hasil;
    },
        teksProses: 'Menyimpan berita acara...');
    if (!r.ok || !mounted) return;
    kabar(context, 'Berita acara tersimpan.');
    _pad.currentState?.hapus();
    await _muat();
  }

  Future<void> _cetak() async {
    final d = _d!;
    final ba = peta(d['beritaAcara']);
    if (ba.isEmpty) return kabar(context, 'Simpan berita acara dulu, lalu cetak.', galat: true);
    final sl = peta(d['slot']);
    final n = daftar(d['daftarRombel']).length;
    final namaBerkas = n > 1 ? 'Gabungan_${n}_rombel' : teks(d['namaRombel']);
    await htmlKePdf(context,
        nama: 'Berita_Acara_${teks(sl['mapel'])}_${namaBerkas}_${teks(sl['tanggal'])}.pdf'.replaceAll(' ', '_'),
        args: [
          _t,
          dokumenA4(htmlBeritaAcara(d, keterangan: teks(ba['keterangan']), ttd: teks(ba['ttd']), pengawas: teks(ba['pengawas']), waktuSimpan: teks(ba['waktu'])), _css)
        ]);
  }

  @override
  Widget build(BuildContext context) {
    final d = _d;
    if (d == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Berita acara')),
        body: _galat != null ? PesanGalat(pesan: _galat!, ulangi: _muat) : const Center(child: CircularProgressIndicator()),
      );
    }
    final kej = daftar(d['kejadian']).map(peta).toList();
    final pel = kej.where((k) => k['sistem'] == true).toList();
    final tindak = kej.where((k) => k['sistem'] != true).toList();
    final siswa = daftar(d['siswa']).map(peta).toList();
    final tidak = siswa.where((s) => teks(s['status']) == 'Belum hadir').toList();
    final ba = peta(d['beritaAcara']);
    final sl = peta(d['slot']);
    // v1.116.0: mode gabungan -> rekap per rombel + status berita acara tiap rombel
    final dr = daftar(d['daftarRombel']).map(peta).toList();
    final multi = widget.kelompok != null && dr.length > 1;
    final baRombel = daftar(d['baRombel']).map(peta).toList();
    final nBa = baRombel.where((x) => teks(x['waktu']).isNotEmpty).length;
    String rbl(Map<String, dynamic> k) => multi && teks(k['namaRombel']).isNotEmpty ? ' (${teks(k['namaRombel'])})' : '';
    return Scaffold(
      appBar: AppBar(title: Text(multi ? 'Berita acara gabungan' : 'Berita acara'), actions: [
        IconButton(tooltip: 'Cetak PDF', onPressed: ba.isEmpty ? null : _cetak, icon: const Icon(Icons.print_rounded)),
      ]),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 32), children: [
        Text('${teks(sl['mapel'])} · ${teks(d['namaRombel'])}', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
        Text('${_hari(teks(sl['tanggal']))}, ${_tglPanjang(teks(sl['tanggal']))} · ${teks(sl['jam'])}–${_jamDari(angka(sl['akhirMs']))}'),
        if (multi)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text('Satu berita acara untuk ${dr.length} rombel. Saat disimpan, berita acara tiap rombel ikut tersimpan dengan keterangan dan tanda tangan yang sama; '
                'isi kehadiran dan kejadian tetap dirinci per rombel.', style: const TextStyle(fontSize: 12.5)),
          ),
        if (ba.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Lencana(
                multi && nBa < dr.length
                    ? 'Tersimpan untuk $nBa dari ${dr.length} rombel · terakhir ${teks(ba['waktu'])}'
                    : 'Tersimpan ${teks(ba['waktu'])} oleh ${teks(ba['pengawas'])}',
                warna: multi && nBa < dr.length ? Colors.orange.shade800 : Colors.green.shade700),
          ),
        const SizedBox(height: 12),
        JudulBagian('A. Kehadiran', sub: '${siswa.length} terdaftar · ${siswa.length - tidak.length} hadir · ${tidak.length} tidak hadir'),
        if (multi) ...[
          for (final r in dr)
            Builder(builder: (_) {
              final ss = siswa.where((s) => teks(s['ruangId']) == teks(r['rombel'])).toList();
              final tt = ss.where((s) => teks(s['status']) == 'Belum hadir').toList();
              return Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text('${teks(r['namaRombel'])}: ${ss.length} terdaftar · ${ss.length - tt.length} hadir · ${tt.length} tidak hadir'
                    '${tt.isEmpty ? '' : ' (${tt.map((s) => teks(s['nama'])).join(', ')})'}', style: const TextStyle(fontSize: 13)),
              );
            }),
        ] else if (tidak.isNotEmpty)
          Text('Tidak hadir: ${tidak.map((s) => teks(s['nama'])).join(', ')}', style: const TextStyle(fontSize: 13)),
        const SizedBox(height: 8),
        JudulBagian('B. Aktivitas mencurigakan (otomatis)', sub: pel.isEmpty ? 'Tidak terekam aktivitas mencurigakan.' : '${pel.length} kejadian terekam sistem'),
        for (final k in pel)
          ListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            leading: Text(teks(k['jam']), style: const TextStyle(fontWeight: FontWeight.w700)),
            title: Text('${teks(k['nama'])}${rbl(k)}'),
            subtitle: Text('${teks(sl['mapel'])} · ${teks(k['jenis'])}${teks(k['detail']).isEmpty ? '' : ' (${teks(k['detail'])})'}'),
          ),
        const SizedBox(height: 8),
        JudulBagian('C. Tindakan pengawas', sub: tindak.isEmpty ? 'Tidak ada tindakan khusus.' : '${tindak.length} tindakan'),
        for (final k in tindak)
          ListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            leading: Text(teks(k['jam']), style: const TextStyle(fontWeight: FontWeight.w700)),
            title: Text('${teks(k['jenis'])} · ${teks(k['nama'])}${rbl(k)}'),
            subtitle: Text('${teks(k['detail'])} · oleh ${teks(k['oleh'])}'),
          ),
        const SizedBox(height: 8),
        const JudulBagian('D. Keterangan pengawas (wajib)'),
        TextField(
          controller: _ket,
          minLines: 3,
          maxLines: 8,
          maxLength: 2000,
          decoration: const InputDecoration(
            border: OutlineInputBorder(),
            hintText: 'Mis. ujian berjalan tertib; kendala jaringan pada 2 peserta pukul 08.10 dan sudah ditangani; tidak ada kecurangan lain yang terlihat.',
          ),
        ),
        const SizedBox(height: 8),
        const JudulBagian('Tanda tangan pengawas', sub: 'Tanda tangani di kotak di bawah dengan jari.'),
        if (_ttdLama.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Row(children: [
              const Text('Tersimpan: ', style: TextStyle(fontSize: 12.5)),
              Container(color: Colors.white, height: 50, child: Image.memory(base64Decode(_ttdLama.split(',').last), height: 50)),
              const SizedBox(width: 8),
              const Expanded(child: Text('Tanda tangani lagi untuk mengganti.', style: TextStyle(fontSize: 12))),
            ]),
          ),
        _PadTandaTangan(key: _pad),
        Align(alignment: Alignment.centerRight, child: TextButton.icon(onPressed: () => _pad.currentState?.hapus(), icon: const Icon(Icons.backspace_outlined), label: const Text('Hapus tanda tangan'))),
        const SizedBox(height: 8),
        FilledButton.icon(onPressed: _simpan, icon: const Icon(Icons.save_rounded), label: const Text('Simpan berita acara')),
        const SizedBox(height: 8),
        OutlinedButton.icon(
            onPressed: ba.isEmpty ? null : _cetak,
            icon: const Icon(Icons.picture_as_pdf_outlined),
            label: Text(multi ? 'Cetak PDF gabungan (F4)' : 'Cetak PDF (F4)')),
        if (multi) ...[
          const SizedBox(height: 16),
          const JudulBagian('Berita acara per rombel', sub: 'Buka untuk melihat, mengubah, atau mencetak berita acara satu rombel saja.'),
          for (final r in dr)
            Builder(builder: (_) {
              final x = baRombel.firstWhere((b) => teks(b['rombel']) == teks(r['rombel']), orElse: () => <String, dynamic>{});
              final w = teks(x['waktu']);
              return ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                leading: Icon(w.isEmpty ? Icons.description_outlined : Icons.task_rounded, color: w.isEmpty ? null : Colors.green.shade700),
                title: Text(teks(r['namaRombel'])),
                subtitle: Text(w.isEmpty ? 'Belum dibuat' : 'Tersimpan $w${teks(x['pengawas']).isEmpty ? '' : ' oleh ${teks(x['pengawas'])}'}'),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: () async {
                  await Navigator.of(context).push(MaterialPageRoute(builder: (_) => BeritaAcaraUjianScreen(idSlot: widget.idSlot, idRombel: teks(r['rombel']))));
                  if (mounted) _muat();
                },
              );
            }),
        ],
      ]),
    );
  }
}

/// Kotak tanda tangan di layar: digambar dengan jari, diekspor sebagai PNG (latar putih, garis hitam).
class _PadTandaTangan extends StatefulWidget {
  const _PadTandaTangan({super.key});

  @override
  State<_PadTandaTangan> createState() => _PadTandaTanganState();
}

class _PadTandaTanganState extends State<_PadTandaTangan> {
  final List<List<Offset>> _garis = [];
  Size _ukuran = const Size(320, 180);

  bool get ada => _garis.any((g) => g.length > 1);

  void hapus() => setState(_garis.clear);

  Future<String> png() async {
    final rec = ui.PictureRecorder();
    final c = Canvas(rec);
    c.drawRect(Offset.zero & _ukuran, Paint()..color = Colors.white);
    _LukisTtd.lukis(c, _garis);
    final img = await rec.endRecording().toImage(_ukuran.width.ceil(), _ukuran.height.ceil());
    final bd = await img.toByteData(format: ui.ImageByteFormat.png);
    if (bd == null) return '';
    return 'data:image/png;base64,${base64Encode(bd.buffer.asUint8List())}';
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (c, k) {
      _ukuran = Size(k.maxWidth.clamp(200, 520).toDouble(), 180);
      return Center(
        child: Container(
          width: _ukuran.width,
          height: _ukuran.height,
          decoration: BoxDecoration(color: Colors.white, border: Border.all(color: Colors.grey.shade500), borderRadius: BorderRadius.circular(8)),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: GestureDetector(
              onPanStart: (e) => setState(() => _garis.add([e.localPosition])),
              onPanUpdate: (e) {
                final p = e.localPosition;
                if (p.dx < 0 || p.dy < 0 || p.dx > _ukuran.width || p.dy > _ukuran.height) return;
                setState(() => _garis.last.add(p));
              },
              child: CustomPaint(painter: _LukisTtd(_garis, _garis.fold<int>(0, (a, g) => a + g.length)), size: _ukuran),
            ),
          ),
        ),
      );
    });
  }
}

class _LukisTtd extends CustomPainter {
  _LukisTtd(this.garis, this.versi);
  final List<List<Offset>> garis;
  final int versi;

  static void lukis(Canvas c, List<List<Offset>> garis) {
    final p = Paint()
      ..color = Colors.black
      ..strokeWidth = 2.4
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke;
    for (final g in garis) {
      if (g.length < 2) continue;
      final path = Path()..moveTo(g.first.dx, g.first.dy);
      for (final o in g.skip(1)) {
        path.lineTo(o.dx, o.dy);
      }
      c.drawPath(path, p);
    }
  }

  @override
  void paint(Canvas canvas, Size size) => lukis(canvas, garis);

  @override
  bool shouldRepaint(_LukisTtd old) => old.versi != versi || old.garis.length != garis.length;
}

// ═════════════════════════ PENUGASAN PENGAWAS (pengelola) ═════════════════════════

class PenugasanPengawasScreen extends StatefulWidget {
  const PenugasanPengawasScreen({super.key, required this.idMasa});
  final String idMasa;

  @override
  State<PenugasanPengawasScreen> createState() => _PenugasanPengawasScreenState();
}

class _PenugasanPengawasScreenState extends State<PenugasanPengawasScreen> {
  Map<String, dynamic>? _d;
  String? _galat;
  // rombel -> {ruang, pengawas, slot: {idSlot: idPengawas}}
  final Map<String, Map<String, dynamic>> _isi = {};
  final Map<String, TextEditingController> _ruang = {};
  final Map<String, String> _ruangSlot = {};   // v1.82.2: "rombel|slot" -> ruang khusus slot (dari templat)

  @override
  void initState() {
    super.initState();
    _muat();
  }

  @override
  void dispose() {
    for (final c in _ruang.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _muat() async {
    try {
      // v1.117.0: penugasan dibaca dari Supabase; salinan basi / belum ada -> Apps Script seperti dulu
      final sb = await keuBaca(_t, 'pw_penugasan_baca', {'p_masa': widget.idMasa});
      if (sb != null && teks(sb['galat']).isNotEmpty) throw ApiException(teks(sb['galat']));
      final d = sb != null && sb['rombel'] is List && sb['staf'] is List
          ? sb
          : peta(await Api.instance('waStafMasaPengawas', [_t, widget.idMasa], const Duration(seconds: 90)));
      _isi.clear();
      _ruangSlot.clear();
      for (final r in daftar(d['rombel']).map(peta)) {
        _isi[teks(r['id'])] = {'pengawas': '', 'slot': <String, String>{}};
      }
      for (final t in daftar(d['tugas']).map(peta)) {
        final o = _isi[teks(t['rombel'])];
        if (o == null) continue;
        if (teks(t['slot']) == '*') {
          o['pengawas'] = teks(t['idPengawas']);
          (_ruang[teks(t['rombel'])] ??= TextEditingController()).text = teks(t['ruang']);
        } else {
          (o['slot'] as Map<String, String>)[teks(t['slot'])] = teks(t['idPengawas']);
          if (teks(t['ruang']).isNotEmpty) _ruangSlot['${teks(t['rombel'])}|${teks(t['slot'])}'] = teks(t['ruang']);
        }
      }
      if (mounted) setState(() { _d = d; _galat = null; });
    } on ApiException catch (e) {
      if (mounted) setState(() => _galat = e.ramah);
    }
  }

  Future<void> _simpan() async {
    final tugas = <Map<String, dynamic>>[];
    _isi.forEach((r, o) {
      final ruang = _ruang[r]?.text.trim() ?? '';
      if (teks(o['pengawas']).isNotEmpty || ruang.isNotEmpty) tugas.add({'slot': '*', 'rombel': r, 'ruang': ruang, 'idPengawas': o['pengawas']});
      (o['slot'] as Map<String, String>).forEach((s, idP) {
        if (idP.isNotEmpty) tugas.add({'slot': s, 'rombel': r, 'ruang': _ruangSlot['$r|$s'] ?? '', 'idPengawas': idP});
      });
    });
    final r = await jalankan(context, () async {
      // v1.117.0: simpan di Supabase (langsung berlaku di daftar tugas pengawas); basi -> Apps Script
      final sb = await keuBaca(_t, 'pw_penugasan_simpan', {'p_masa': widget.idMasa, 'p_tugas': tugas});
      if (sb != null) {
        if (teks(sb['galat']).isNotEmpty) throw ApiException(teks(sb['galat']));
        return sb;
      }
      return Api.instance('waStafMasaPengawasSimpan', [_t, widget.idMasa, tugas]);
    }, teksProses: 'Menyimpan penugasan...');
    if (r.ok && mounted) {
      kabar(context, 'Penugasan pengawas disimpan.');
      Navigator.pop(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = _d;
    if (d == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Pengawas ujian')),
        body: _galat != null ? PesanGalat(pesan: _galat!, ulangi: _muat) : const Center(child: CircularProgressIndicator()),
      );
    }
    final staf = daftar(d['staf']).map(peta).toList();
    final slot = {for (final s in daftar(d['slot']).map(peta)) teks(s['id']): s};
    final rombel = daftar(d['rombel']).map(peta).toList();
    final idStaf = staf.map((u) => teks(u['id'])).toSet();
    String sah(String? v) => v != null && idStaf.contains(v) ? v : '';
    List<DropdownMenuItem<String>> pilihan(String kosong) => [
          DropdownMenuItem(value: '', child: Text(kosong)),
          for (final u in staf) DropdownMenuItem(value: teks(u['id']), child: Text('${teks(u['nama'])} (${teks(u['peran'])})', overflow: TextOverflow.ellipsis)),
        ];
    return Scaffold(
      appBar: AppBar(title: const Text('Pengawas ujian')),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 96), children: [
        Text(teks(peta(d['masa'])['nama']), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
        const Text('Tentukan pengawas dan ruang tiap rombel untuk seluruh slot. Bila pengawas berganti pada slot tertentu, atur di "Ganti per slot". Pengawas dari templat slot tersimpan per slot dan sudah berlaku; tidak perlu diatur ulang di sini.',
            style: TextStyle(fontSize: 12.5)),
        const SizedBox(height: 10),
        if (rombel.isEmpty) const Kosong(pesan: 'Belum ada slot jadwal dengan rombel peserta.'),
        for (final r in rombel)
          Builder(builder: (context) {
            final semuaSlot = daftar(r['slot']).map((e) => '$e').toList();
            final perSlot = (_isi[teks(r['id'])]!['slot'] as Map<String, String>);
            final nSlot = semuaSlot.where((s) => (perSlot[s] ?? '').isNotEmpty).length;
            final lengkap = nSlot > 0 && nSlot == semuaSlot.length;
            return Card(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(teks(r['nama']), style: const TextStyle(fontWeight: FontWeight.w700)),
                if (nSlot > 0)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(lengkap ? 'Pengawas sudah diatur per slot ($nSlot/${semuaSlot.length}), mis. dari templat. Lihat "Ganti per slot".'
                        : 'Pengawas diatur per slot: $nSlot dari ${semuaSlot.length} slot. Slot lain ikut "Pengawas (semua slot)".',
                        style: TextStyle(fontSize: 12, color: lengkap ? Colors.green.shade700 : Theme.of(context).colorScheme.onSurfaceVariant)),
                  ),
                const SizedBox(height: 6),
                Row(children: [
                  Expanded(
                    flex: 2,
                    child: DropdownButtonFormField<String>(
                      initialValue: sah(teks(_isi[teks(r['id'])]?['pengawas'])),
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'Pengawas (semua slot)'),
                      items: pilihan(lengkap ? 'Ikut pengaturan per slot' : 'Belum ditentukan'),
                      onChanged: (v) => setState(() => _isi[teks(r['id'])]!['pengawas'] = v ?? ''),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(controller: _ruang[teks(r['id'])] ??= TextEditingController(), decoration: const InputDecoration(labelText: 'Ruang')),
                  ),
                ]),
                ExpansionTile(
                  initiallyExpanded: nSlot > 0,
                  tilePadding: EdgeInsets.zero,
                  title: Text('Ganti per slot (${(_isi[teks(r['id'])]!['slot'] as Map).values.where((x) => '$x'.isNotEmpty).length})', style: const TextStyle(fontSize: 13.5)),
                  children: [
                    for (final idS in daftar(r['slot']).map((e) => '$e'))
                      Padding(
                        padding: const EdgeInsets.only(bottom: 6),
                        child: DropdownButtonFormField<String>(
                          initialValue: sah((_isi[teks(r['id'])]!['slot'] as Map<String, String>)[idS]),
                          isExpanded: true,
                          decoration: InputDecoration(
                            labelText: '${_hari(teks(slot[idS]?['tanggal']))} ${teks(slot[idS]?['tanggal'])} ${teks(slot[idS]?['jam'])} · ${teks(slot[idS]?['namaMapel'])}',
                          ),
                          items: pilihan('Ikut pengawas semua slot'),
                          onChanged: (v) => setState(() => (_isi[teks(r['id'])]!['slot'] as Map<String, String>)[idS] = v ?? ''),
                        ),
                      ),
                  ],
                ),
              ]),
            ),
          );
          }),
      ]),
      floatingActionButton: FloatingActionButton.extended(onPressed: _simpan, icon: const Icon(Icons.save_rounded), label: const Text('Simpan')),
    );
  }
}


// ═════════════════════════ v1.136.0: REKAP ABSEN PENGAWAS ═════════════════════════

class RekapAbsenPengawasScreen extends StatelessWidget {
  const RekapAbsenPengawasScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Rekap absen pengawas')),
      body: Muatan<Map<String, dynamic>>(
        muat: () async => peta(await Api.instance('waStafPengawasAbsenDaftar', [_t, <String, dynamic>{}], const Duration(seconds: 90))),
        bangun: (c, d, segar) {
          final data = daftar(d['data']).map(peta).toList();
          final belum = daftar(d['belum']).map(peta).toList();
          final cs = Theme.of(c).colorScheme;
          return RefreshIndicator(
            onRefresh: segar,
            child: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 32), children: [
              Text('Pada hari ujian serentak, pengawas absen per sesi dengan selfie dan GPS dalam radius ${angka(d['radius'], 30)} m dari lokasi ujian. '
                  'Absen ini menggantikan absen tatap muka tutor hari itu.', style: const TextStyle(fontSize: 12.5)),
              if (belum.isNotEmpty) ...[
                const SizedBox(height: 12),
                Text('Belum absen (${belum.length})', style: TextStyle(fontWeight: FontWeight.w800, color: cs.error)),
                for (final x in belum)
                  ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(Icons.person_off_rounded, color: cs.error),
                    title: Text(teks(x['pengawas'])),
                    subtitle: Text('${_hari(teks(x['tanggal']))}, ${_tglPanjang(teks(x['tanggal']))} · ${teks(x['jamSesi'])} ${teks(x['mapel'])} · ${teks(x['namaMasa'])}'),
                  ),
              ],
              const SizedBox(height: 12),
              Text('Sudah absen (${data.length})', style: const TextStyle(fontWeight: FontWeight.w800)),
              if (data.isEmpty) const Kosong(pesan: 'Belum ada absen pengawas.', ikon: Icons.how_to_reg_rounded),
              for (final x in data)
                Card(
                  margin: const EdgeInsets.symmetric(vertical: 3),
                  child: ListTile(
                    leading: const Icon(Icons.verified_rounded, color: Colors.green),
                    title: Text('${teks(x['pengawas'])} · ${teks(x['jam'])}'),
                    subtitle: Text('${_hari(teks(x['tanggal']))}, ${_tglPanjang(teks(x['tanggal']))} · sesi ${teks(x['jamSesi'])} ${teks(x['mapel'])}\n'
                        '${teks(x['ruang'])} · ${angka(x['jarak'])} m dari ${teks(x['lokasi'])} (GPS ±${angka(x['akurasi'])} m)'),
                    isThreeLine: true,
                    trailing: x['adaFoto'] == true
                        ? IconButton(
                            tooltip: 'Lihat selfie',
                            icon: const Icon(Icons.photo_rounded),
                            onPressed: () => umum.lihatFoto(c, () async => peta(await Api.instance('waStafPengawasAbsenFoto', [_t, teks(x['id'])], const Duration(seconds: 60)))),
                          )
                        : null,
                  ),
                ),
            ]),
          );
        },
      ),
    );
  }
}
