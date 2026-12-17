import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../absensi/umum.dart' show tglIndo;
import '../api.dart';
import '../berkas.dart';
import '../honor/honor.dart' show rp;
import '../session.dart';
import '../widgets.dart';
import 'simulasi_biaya.dart';

String? get _t => Sesi.instance.token;

/// v1.102.0: Biaya Standar otomatis - pengaturan nominal & aturan, pratinjau tagihan (jadwal H-N, siswa baru),
/// potongan biaya pendidikan (keringanan), dan proses manual. Server: BiayaStandar.gs.
class BiayaStandarScreen extends StatefulWidget {
  const BiayaStandarScreen({super.key});

  @override
  State<BiayaStandarScreen> createState() => _BiayaStandarScreenState();
}

class _BiayaStandarScreenState extends State<BiayaStandarScreen> {
  int _v = 0;
  final _c = <String, TextEditingController>{};
  bool? _aktif;
  bool _berubah = false;

  static const _angka = [
    ('daftar', 'Biaya pendaftaran'),
    ('aqr', 'Aktivasi QR ID Card'),
    ('uts', 'Biaya UTS (per ujian)'),
    ('uas', 'Biaya UAS (per ujian)'),
    ('upk', 'Biaya UPK (kelas akhir)'),
    ('didikA', 'Biaya pendidikan Paket A'),
    ('didikB', 'Biaya pendidikan Paket B'),
    ('didikC', 'Biaya pendidikan Paket C'),
    ('utsPerTahun', 'Jumlah UTS per tahun (0-2)'),
    ('uasPerTahun', 'Jumlah UAS per tahun (0-2)'),
    ('usia', 'Batas usia belajar (tahun)'),
    ('bulanBatas', 'Bulan batas pendaftaran (1-12)'),
    ('hariSebelum', 'Tagihan ujian muncul H- (hari)'),
    ('tempoDaftarHari', 'Jatuh tempo pendaftaran (hari)'),
  ];

  @override
  void dispose() {
    for (final c in _c.values) {
      c.dispose();
    }
    super.dispose();
  }

  void _isi(Map<String, dynamic> a) {
    final didik = peta(a['didik']);
    final nilai = {
      for (final k in _angka.map((e) => e.$1)) k: k.startsWith('didik') ? didik[k.substring(5)] : a[k],
    };
    for (final e in nilai.entries) {
      (_c[e.key] ??= TextEditingController()).text = '${angka(e.value)}';
    }
    _aktif ??= a['aktif'] == true;
  }

  Future<void> _simpan({bool? aktif}) async {
    int n(String k) => int.tryParse(_c[k]!.text.replaceAll(RegExp(r'[^0-9]'), '')) ?? 0;
    final d = <String, dynamic>{
      for (final k in _angka.map((e) => e.$1).where((k) => !k.startsWith('didik'))) k: n(k),
      'didik': {'A': n('didikA'), 'B': n('didikB'), 'C': n('didikC')},
      if (aktif != null) 'aktif': aktif,
    };
    final r = await jalankan(context, () => Api.instance('waStafTagihanBiayaStandarSimpan', [_t, d], const Duration(minutes: 2)), teksProses: 'Menyimpan...');
    if (!r.ok || !mounted) return;
    kabar(context, aktif == null ? 'Pengaturan disimpan.' : (aktif ? 'Biaya standar otomatis diaktifkan.' : 'Biaya standar otomatis dimatikan.'));
    setState(() {
      _berubah = false;
      if (aktif != null) _aktif = aktif;
      _v++;
    });
  }

  Future<void> _aktifkan(bool v, Map<String, dynamic> d) async {
    if (v) {
      final siap = daftar(d['ujian']).map(peta).where((g) => teks(g['status']) == 'Waktunya ditagih').toList();
      final jml = siap.fold<num>(0, (s, g) => s + angka(g['akanDitagih']));
      if (!await konfirmasi(
          context,
          'Aktifkan biaya standar otomatis?',
          'Siswa yang sudah ada saat ini dicatat sebagai siswa lama (tidak dikenai pendaftaran/biaya pendidikan otomatis). '
              'Tagihan ujian dibuat otomatis tiap hari mulai H-${_c['hariSebelum']?.text}.\n\n'
              '${siap.isEmpty ? 'Saat ini belum ada jadwal ujian yang waktunya ditagih.' : 'Sudah waktunya ditagih sekarang: ${siap.length} jadwal, $jml siswa (dibuat pada proses berikutnya atau saat Anda menekan Proses sekarang).'}',
          ya: 'Aktifkan')) {
        return;
      }
    }
    await _simpan(aktif: v);
  }

  Future<void> _proses() async {
    if (!await konfirmasi(context, 'Proses sekarang?', 'Membuat tagihan ujian yang sudah waktunya dan tagihan siswa baru sesuai pratinjau. Siswa yang sudah punya tagihan sejenis dilewati.',
        ya: 'Proses')) {
      return;
    }
    if (!mounted) return;
    final r = await jalankan(context, () async => peta(await Api.instance('waStafTagihanBiayaStandarProses', [_t], const Duration(minutes: 5))), teksProses: 'Membuat tagihan...');
    if (!r.ok || !mounted) return;
    final h = r.data!;
    kabar(context, 'Selesai: ${angka(h['ujian'])} tagihan ujian baru (${angka(h['siswaUjian'])} siswa), ${angka(h['daftar'])} pendaftaran, ${angka(h['didik'])} biaya pendidikan.');
    setState(() => _v++);
  }

  Future<void> _potongan(Map<String, dynamic> x) async {
    final jml = TextEditingController();
    final alasan = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('Potongan · ${teks(x['nama'])}'),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('${teks(x['tagihan'])}\nTagihan ${rp(x['jumlah'])} · potongan ${rp(x['potongan'])} · dibayar ${rp(x['dibayar'])} · sisa ${rp(x['sisa'])}', style: const TextStyle(fontSize: 12.5)),
          const SizedBox(height: 8),
          TextField(
              controller: jml, keyboardType: TextInputType.number, inputFormatters: [FilteringTextInputFormatter.digitsOnly], decoration: const InputDecoration(labelText: 'Besar potongan (Rp)')),
          TextField(controller: alasan, maxLength: 150, decoration: const InputDecoration(labelText: 'Alasan (mis. hasil kesepakatan dengan orang tua)')),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Batal')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Simpan potongan')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final r = await jalankan(
        context,
        () => Api.instance('waStafTagihanKeringanan', [
              _t,
              {'idTagihan': teks(x['idTagihan']), 'idWb': teks(x['idWb']), 'jumlah': int.tryParse(jml.text) ?? 0, 'alasan': alasan.text.trim()}
            ]),
        teksProses: 'Menyimpan potongan...');
    if (r.ok && mounted) {
      kabar(context, 'Potongan tersimpan.');
      setState(() => _v++);
    }
  }

  Color _warna(BuildContext c, String st) => switch (st) {
        'Waktunya ditagih' => Colors.orange.shade800,
        'Lewat' => Theme.of(c).colorScheme.outline,
        _ => Colors.blue.shade700,
      };

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Biaya Standar')),
      body: Muatan<Map<String, dynamic>>(
        key: ValueKey(_v),
        muat: () async => peta(await Api.instance('waStafTagihanBiayaStandar', [_t], const Duration(minutes: 3))),
        bangun: (context, d, segarkan) {
          final a = peta(d['aturan']);
          _isi(a);
          final catat = d['catat'] == true;
          final ujian = daftar(d['ujian']).map(peta).toList();
          final baru = daftar(d['baru']).map(peta).toList();
          final didik = daftar(d['didik']).map(peta).toList();
          final cs = Theme.of(context).colorScheme;
          return ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 40), children: [
            Card(
              color: cs.primaryContainer,
              child: const Padding(
                padding: EdgeInsets.all(14),
                child: Text('Siswa BARU: pendaftaran + biaya pendidikan sekali (bila usia di atas batas atau mendaftar setelah bulan batas). '
                    'SEMUA siswa aktif: UTS & UAS per semester, UPK untuk kelas akhir - tagihan muncul otomatis H-N sebelum ujian. '
                    'Tanggal ujian memakai masa ujian yang ditetapkan, selain itu draft kalender akademik. '
                    'Siswa yang sudah punya tagihan sejenis (termasuk tagihan manual seperti ASAS/ASTS) dilewati, jadi tidak dobel. '
                    'Aktivasi QR memakai tagihan AQR yang sudah ada.'),
              ),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: _aktif ?? false,
              onChanged: catat ? (v) => _aktifkan(v, d) : null,
              title: const Text('Biaya standar otomatis aktif', style: TextStyle(fontWeight: FontWeight.w800)),
              subtitle: Text(a['aktif'] == true ? 'Berjalan tiap hari (pukul ±06.00). Aktif sejak ${teks(a['mulai'], '-')}.' : 'Mati: hanya pratinjau, tidak ada tagihan yang dibuat.'),
            ),
            const JudulBagian('Nominal & aturan'),
            Wrap(spacing: 12, runSpacing: 4, children: [
              for (final f in _angka)
                SizedBox(
                  width: 250,
                  child: TextField(
                    controller: _c[f.$1],
                    enabled: catat,
                    keyboardType: TextInputType.number,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    decoration: InputDecoration(labelText: f.$2, isDense: true),
                    onChanged: (_) => setState(() => _berubah = true),
                  ),
                ),
            ]),
            const SizedBox(height: 4),
            const Text('Biaya Aktivasi QR berlaku untuk tagihan AQR yang baru dibuat; tagihan AQR yang sudah ada tidak berubah.', style: TextStyle(fontSize: 12)),
            const SizedBox(height: 8),
            if (catat)
              Wrap(spacing: 8, runSpacing: 8, children: [
                FilledButton.icon(onPressed: _berubah ? () => _simpan() : null, icon: const Icon(Icons.save_rounded), label: const Text('Simpan pengaturan')),
                OutlinedButton.icon(onPressed: a['aktif'] == true ? _proses : null, icon: const Icon(Icons.play_arrow_rounded), label: const Text('Proses sekarang')),
                OutlinedButton.icon(
                    onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const SimulasiBiayaScreen())),
                    icon: const Icon(Icons.calculate_outlined),
                    label: const Text('Simulasi calon siswa')),
              ]),
            JudulBagian('Jadwal tagihan ujian (${ujian.length})', sub: 'Pratinjau tahun pelajaran berjalan. "Akan ditagih" = siswa yang belum punya tagihan sejenis.'),
            if (ujian.isEmpty) const Kosong(pesan: 'Belum ada jadwal ujian.'),
            for (final g in ujian)
              Card(
                margin: const EdgeInsets.symmetric(vertical: 3),
                child: ListTile(
                  dense: true,
                  title: Text('${teks(g['jenis'])}${teks(g['jenis']) == 'UPK' ? '' : ' Semester ${g['smt']}'} · ${tglIndo(teks(g['tanggal']))} · ${rp(g['jumlah'])}',
                      style: const TextStyle(fontWeight: FontWeight.w700)),
                  subtitle: Text('${teks(g['sumber'])}\nMuncul ${tglIndo(teks(g['muncul']))} · ${g['siswa']} siswa · sudah ada tagihan ${g['sudahAda']} · akan ditagih ${g['akanDitagih']}'
                      '${g['tercatat'] == true ? ' · tagihan sistem sudah dibuat' : ''}'),
                  isThreeLine: true,
                  trailing: Lencana(teks(g['status']), warna: _warna(context, teks(g['status']))),
                ),
              ),
            JudulBagian('Siswa baru menunggu tagihan (${baru.length})', sub: a['aktif'] == true ? 'Diproses otomatis tiap hari.' : 'Terdeteksi setelah fitur diaktifkan.'),
            if (baru.isEmpty) Text(a['aktif'] == true ? 'Tidak ada.' : '-', style: const TextStyle(fontSize: 12.5)),
            for (final s in baru)
              Card(
                margin: const EdgeInsets.symmetric(vertical: 3),
                child: ListTile(
                  dense: true,
                  title: Text('${teks(s['nama'])} · ${teks(s['rombel'], '-')}'),
                  subtitle: Text('Pendaftaran: ${teks(s['daftar'], 'selesai')} · Biaya pendidikan: ${teks(s['didik'], 'selesai')}'
                      '${teks(s['didik']) == 'buat' ? ' (Paket ${teks(s['paket'])} ${rp(s['jumlahDidik'])})' : ''}\n${teks(s['alasanDidik'])}'),
                  isThreeLine: true,
                ),
              ),
            JudulBagian('Biaya pendidikan & potongan (${didik.length})', sub: 'Untuk siswa yang menawar: beri potongan (keringanan) per siswa dengan alasan; tercatat dan siswa diberi tahu.'),
            if (didik.isEmpty) const Text('Belum ada tagihan biaya pendidikan.', style: TextStyle(fontSize: 12.5)),
            for (final x in didik)
              Card(
                margin: const EdgeInsets.symmetric(vertical: 3),
                child: ListTile(
                  dense: true,
                  title: Text('${teks(x['nama'])} · ${teks(x['rombel'], '-')}'),
                  subtitle: Text('${teks(x['tagihan'])}\n${rp(x['jumlah'])} · potongan ${rp(x['potongan'])} · dibayar ${rp(x['dibayar'])} · sisa ${rp(x['sisa'])}'),
                  isThreeLine: true,
                  trailing: catat && angka(x['sisa']) > 0 ? TextButton(onPressed: () => _potongan(x), child: const Text('Potongan')) : Lencana(teks(x['status'])),
                ),
              ),
          ]);
        },
      ),
    );
  }
}

/// v1.125.0: PDF rekap seluruh tagihan satu siswa (jumlah, keringanan, terbayar, sisa) + riwayat pembayaran.
Future<void> cetakRekapTagihanSiswa(BuildContext context, String idWb) async {
  final r = await jalankan(context, () async => peta(await Api.instance('waStafTagihanSiswaCetak', [_t, idWb], const Duration(minutes: 3))), teksProses: 'Menyusun rekap tagihan...');
  if (!r.ok || !context.mounted) return;
  await bukaPdfB64(context, teks(r.data!['b64']), teks(r.data!['nama'], 'Rekap_Tagihan.pdf'));
}

/// Unduh PDF rincian biaya standar satu siswa (dipakai Data Induk).
Future<void> cetakRincianBiaya(BuildContext context, String idWb) async {
  final r = await jalankan(context, () async => peta(await Api.instance('waStafTagihanBiayaSiswa', [_t, idWb], const Duration(minutes: 2))), teksProses: 'Menyusun rincian biaya...');
  if (!r.ok || !context.mounted) return;
  await bukaPdfB64(context, teks(r.data!['b64']), teks(r.data!['nama'], 'Rincian_Biaya.pdf'));
}
