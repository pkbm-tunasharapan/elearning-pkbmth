import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;

import '../api.dart';
import '../penanda.dart';
import '../session.dart';
import '../widgets.dart';
import 'buat_sesi_ai.dart';
import 'isi_sesi.dart';
import 'penyunting_sesi.dart';
import 'sesi_view.dart';

String? get _t => Sesi.instance.token;

Future<Map<String, dynamic>> _panggil(String fn, Map<String, dynamic> arg) async {
  final r = await rpcTulisStaf(_t, fn, arg);
  if (r == null) throw ApiException('Sesi Interaktif sedang tidak dapat diakses. Periksa jaringan, lalu coba lagi.', kode: 'E300', fn: fn);
  if (r['sukses'] == false) throw ApiException(teks(r['pesan'], 'Permintaan ditolak.'), kode: 'E300', fn: fn);
  return r;
}

/// Contoh siap pakai (assets/sesi/contoh.json).
Future<List<Map<String, dynamic>>> muatContohSesi() async => daftar(jsonDecode(await rootBundle.loadString('assets/sesi/contoh.json'))).map(peta).toList();

/// Pengelolaan Sesi Interaktif satu materi: sakelar mapel, pratinjau, mode kelas, ubah, terbit, hasil siswa.
class SesiStafScreen extends StatefulWidget {
  const SesiStafScreen({super.key, required this.idMapel, required this.item});
  final String idMapel;
  final Map<String, dynamic> item;

  @override
  State<SesiStafScreen> createState() => _SesiStafScreenState();
}

class _SesiStafScreenState extends State<SesiStafScreen> {
  int _v = 0;
  Map<String, dynamic> get _arg => {'p_id_mapel': widget.idMapel, 'p_id_materi': teks(widget.item['id'])};

  Future<void> _aksi(String fn, Map<String, dynamic> arg, String proses, String selesai) async {
    final r = await jalankan(context, () => _panggil(fn, arg), teksProses: proses);
    if (!mounted) return;
    if (r.ok) kabar(context, selesai);
    setState(() => _v++);
  }

  /// Hasil AI langsung disimpan sebagai draf supaya tidak hilang, lalu dibuka di penyunting. Yang sudah terbit tidak berubah.
  Future<void> _buatAi(int ubahKe) async {
    if (ubahKe > 0 && !await konfirmasi(context, 'Buat ulang draf?', 'Draf yang sekarang akan diganti. Isi yang sudah terbit tidak berubah sampai Anda menerbitkannya lagi.', ya: 'Buat ulang')) return;
    if (!mounted) return;
    final h = await Navigator.of(context).push<Map<String, dynamic>>(MaterialPageRoute(builder: (_) => BuatSesiAiScreen(idMapel: widget.idMapel, item: widget.item)));
    if (h == null || !mounted) return;
    final isi = peta(h['isi']);
    final r = await jalankan(context, () => _panggil('si_staf_simpan', {..._arg, 'p_isi': isi, 'p_ubah_ke': ubahKe}), teksProses: 'Menyimpan draf...');
    if (!mounted) return;
    // Gagal menyimpan (mis. jaringan): tetap buka di penyunting supaya hasilnya bisa disimpan lagi.
    await _sunting(isi, r.ok ? angka(peta(r.data)['ubahKe']) : ubahKe, periksa: daftarTeks(h['periksa']), belumTersimpan: !r.ok);
  }

  Future<void> _sunting(Map<String, dynamic> isi, int ubahKe, {List<String> periksa = const [], bool belumTersimpan = false}) async {
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => PenyuntingSesiScreen(
        judul: teks(widget.item['judul']),
        isi: isi,
        baru: ubahKe == 0 || belumTersimpan,
        periksa: periksa,
        simpan: (d, ke) async => angka((await _panggil('si_staf_simpan', {..._arg, 'p_isi': d, 'p_ubah_ke': ke}))['ubahKe']),
        unggah: (b) async => 'u:${teks((await _panggil('si_staf_gambar', {'p_id_mapel': widget.idMapel, 'p_b64': base64Encode(b)}))['id'])}',
        ubahKe: ubahKe,
      ),
    ));
    if (mounted) setState(() => _v++);
  }

  Future<void> _terbitkan(Map<String, dynamic> d) async {
    final galat = periksaIsi(peta(d['draf']));
    if (galat.isNotEmpty) {
      await showDialog<void>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('Belum bisa diterbitkan'),
          content: SingleChildScrollView(child: Text(galat.map((x) => '• $x').join('\n'))),
          actions: [FilledButton(onPressed: () => Navigator.pop(c), child: const Text('Perbaiki'))],
        ),
      );
      return;
    }
    final aktif = d['aktif'] == true;
    final ok = await konfirmasi(
      context,
      'Terbitkan sesi ini?',
      aktif ? 'Siswa di kelas ini langsung bisa menjalani isi yang baru.' : 'Sakelar mapel ini masih mati, jadi siswa belum melihatnya sampai sakelar dinyalakan.',
      ya: 'Terbitkan',
    );
    if (ok && mounted) await _aksi('si_staf_terbit', {..._arg, 'p_terbit': true, 'p_ubah_ke': angka(d['ubahKe'])}, 'Menerbitkan...', 'Sesi Interaktif diterbitkan.');
  }

  Future<void> _tarik(Map<String, dynamic> d) async {
    final ok = await konfirmasi(context, 'Tarik sesi ini?', 'Siswa kembali melihat materi biasa. Kemajuan mereka tetap tersimpan.', ya: 'Tarik');
    if (ok && mounted) await _aksi('si_staf_terbit', {..._arg, 'p_terbit': false, 'p_ubah_ke': angka(d['ubahKe'])}, 'Menarik...', 'Sesi Interaktif ditarik.');
  }

  void _buka(Map<String, dynamic> isi, ModeSesi mode) => Navigator.of(context).push(MaterialPageRoute(builder: (_) => PratinjauSesiScreen(isi: isi, mode: mode, judul: teks(widget.item['judul']))));

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Sesi Interaktif')),
      body: Muatan<Map<String, dynamic>>(
        key: ValueKey(_v),
        muat: () => _panggil('si_staf_baca', _arg),
        bangun: (context, d, _) {
          final cs = Theme.of(context).colorScheme;
          final ada = d['ada'] == true, ubah = d['ubah'] == true, aktif = d['aktif'] == true;
          final draf = peta(d['draf']), terbit = d['terbit'] is Map;
          final beda = terbit && jsonEncode(d['terbit']) != jsonEncode(d['draf']);
          return Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 720),
              child: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 32), children: [
                Text(teks(widget.item['judul']), style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
                const SizedBox(height: 12),
                Card(
                  child: SwitchListTile(
                    value: aktif,
                    onChanged: d['atur'] == true
                        ? (v) => _aksi('si_staf_sakelar', {'p_id_mapel': widget.idMapel, 'p_aktif': v}, 'Menyimpan...', v ? 'Sesi Interaktif dinyalakan untuk mapel ini.' : 'Sesi Interaktif dimatikan. Siswa melihat materi biasa.')
                        : null,
                    title: const Text('Tampilkan kepada siswa'),
                    subtitle: Text('Berlaku untuk semua sesi mapel ini di kelas ini.${d['atur'] == true ? '' : ' Diatur oleh Admin, Kepala Sekolah, atau Koordinator Kurikulum.'}'),
                  ),
                ),
                if (!ada) ..._mulai(ubah) else ...[
                  const SizedBox(height: 8),
                  Wrap(spacing: 8, runSpacing: 6, children: [
                    Lencana(terbit ? 'Terbit' : 'Draf', warna: terbit ? Colors.green : cs.outline),
                    if (beda) const Lencana('Ada perubahan yang belum terbit', warna: Color(0xFFB4651A)),
                  ]),
                  if (teks(d['oleh']).isNotEmpty) Padding(padding: const EdgeInsets.only(top: 6), child: Text('Terakhir diubah ${teks(d['oleh'])}${terbit ? ' · diterbitkan ${teks(d['penerbit'])}' : ''}', style: TextStyle(fontSize: 13, color: cs.onSurfaceVariant))),
                  const SizedBox(height: 12),
                  Card(
                    child: Column(children: [
                      ListTile(
                        leading: const Icon(Icons.phone_android_rounded),
                        title: const Text('Pratinjau seperti siswa'),
                        subtitle: Text(beda ? 'Menampilkan perubahan yang belum terbit' : 'Hasilnya tidak disimpan'),
                        onTap: () => _buka(draf, ModeSesi.pratinjau),
                      ),
                      ListTile(
                        leading: const Icon(Icons.cast_for_education_rounded),
                        title: const Text('Mode kelas'),
                        subtitle: const Text('Untuk proyektor: huruf besar, semua langkah terbuka, ada catatan tutor'),
                        onTap: () => _buka(terbit ? peta(d['terbit']) : draf, ModeSesi.kelas),
                      ),
                      ListTile(
                        leading: const Icon(Icons.groups_rounded),
                        title: const Text('Hasil siswa'),
                        onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => HasilSesiScreen(arg: _arg))),
                      ),
                      if (ubah) ListTile(leading: const Icon(Icons.edit_rounded), title: const Text('Ubah isi'), onTap: () => _sunting(draf, angka(d['ubahKe']))),
                      if (ubah) ListTile(leading: const Icon(Icons.auto_awesome_rounded), title: const Text('Buat ulang draf dengan AI'), onTap: () => _buatAi(angka(d['ubahKe']))),
                    ]),
                  ),
                  if (ubah) ...[
                    const SizedBox(height: 12),
                    Wrap(spacing: 10, runSpacing: 10, children: [
                      if (!terbit || beda) FilledButton.icon(onPressed: () => _terbitkan(d), icon: const Icon(Icons.publish_rounded), label: Text(beda ? 'Terbitkan perubahan' : 'Terbitkan')),
                      if (terbit) OutlinedButton.icon(onPressed: () => _tarik(d), icon: const Icon(Icons.undo_rounded), label: const Text('Tarik dari siswa')),
                    ]),
                  ],
                ],
              ]),
            ),
          );
        },
      ),
    );
  }

  List<Widget> _mulai(bool ubah) => [
        const SizedBox(height: 16),
        if (!ubah)
          const Kosong(pesan: 'Sesi ini belum dibuat. Tutor pengampu atau penyusun materi dapat membuatnya.', ikon: Icons.touch_app_rounded)
        else ...[
          const JudulBagian('Dengan AI', sub: 'Otomatis, atau lewat Gemini langsung bila otomatis gagal.'),
          Card(
            child: ListTile(
              leading: const Icon(Icons.auto_awesome_rounded),
              title: const Text('Buat draf dengan AI'),
              subtitle: const Text('Disusun dari bacaan sesi ini, lalu Anda periksa'),
              onTap: () => _buatAi(0),
            ),
          ),
          const JudulBagian('Manual', sub: 'Pilih contoh yang kegiatannya paling dekat, lalu ganti isinya sesuai materi ini.'),
          FutureBuilder<List<Map<String, dynamic>>>(
            future: _contoh,
            builder: (context, s) => Card(
              child: Column(children: [
                for (final x in s.data ?? const <Map<String, dynamic>>[])
                  ListTile(
                    leading: const Icon(Icons.auto_stories_rounded),
                    title: Text(teks(x['nama'])),
                    subtitle: Text('${jenisJelajah[teks(peta(peta(x['isi'])['jelajah'])['jenis'])]} · ${jenisCoba[teks(peta(peta(x['isi'])['coba'])['jenis'])]}'),
                    trailing: IconButton(tooltip: 'Pratinjau', icon: const Icon(Icons.visibility_rounded), onPressed: () => _buka(peta(x['isi']), ModeSesi.pratinjau)),
                    onTap: () => _sunting(salinIsi(peta(x['isi'])), 0),
                  ),
                ListTile(leading: const Icon(Icons.note_add_rounded), title: const Text('Kerangka kosong'), onTap: () => _sunting(kerangkaSesi(), 0)),
              ]),
            ),
          ),
        ],
      ];
  late final Future<List<Map<String, dynamic>>> _contoh = muatContohSesi();
}

/// Pratinjau siswa atau mode kelas; tidak ada yang disimpan.
class PratinjauSesiScreen extends StatefulWidget {
  const PratinjauSesiScreen({super.key, required this.isi, required this.mode, required this.judul});
  final Map<String, dynamic> isi;
  final ModeSesi mode;
  final String judul;

  @override
  State<PratinjauSesiScreen> createState() => _PratinjauSesiScreenState();
}

class _PratinjauSesiScreenState extends State<PratinjauSesiScreen> {
  late KeadaanSesi _k = KeadaanSesi(widget.isi);

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          title: Text(widget.mode == ModeSesi.kelas ? widget.judul : 'Pratinjau: ${widget.judul}', overflow: TextOverflow.ellipsis),
          actions: [IconButton(tooltip: 'Ulangi dari awal', icon: const Icon(Icons.replay_rounded), onPressed: () => setState(() => _k = KeadaanSesi(widget.isi)))],
        ),
        body: SafeArea(child: SesiView(keadaan: _k, mode: widget.mode, onSelesai: () => Navigator.pop(context))),
      );
}

/// Sampai mana tiap siswa, beserta tebakan dan keputusannya.
class HasilSesiScreen extends StatelessWidget {
  const HasilSesiScreen({super.key, required this.arg});
  final Map<String, dynamic> arg;

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Hasil siswa')),
        body: Muatan<Map<String, dynamic>>(
          muat: () => _panggil('si_staf_hasil', arg),
          bangun: (context, d, _) {
            final isi = peta(d['isi']), siswa = daftar(d['siswa']).map(peta).toList();
            final selesai = siswa.where((s) => s['selesai'] == true).length, mulai = siswa.where((s) => s['mulai'] == true).length;
            return ListView(padding: const EdgeInsets.all(16), children: [
              Text('$selesai dari ${siswa.length} siswa menyelesaikan', style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
              Text('${mulai - selesai} sedang berjalan · ${siswa.length - mulai} belum mulai. Hasil ini tidak masuk nilai.'),
              const SizedBox(height: 12),
              Card(
                clipBehavior: Clip.antiAlias,
                child: Column(children: [
                  for (final s in siswa)
                    if (s['mulai'] != true)
                      ListTile(title: Text(teks(s['nama'])), subtitle: const Text('Belum mulai'))
                    else
                      Builder(builder: (context) {
                        final jejak = KeadaanSesi.dari(isi, peta(s['keadaan'])).jejak;
                        return ExpansionTile(
                          title: Text(teks(s['nama'])),
                          subtitle: Text('${s['selesai'] == true ? 'Selesai' : 'Langkah ${angka(s['maju']) + 1} dari 4'} · ${teks(s['waktu'])}'),
                          childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                          children: [jejak.isEmpty ? const Text('Belum ada pilihan yang diambil.') : JejakSesi(jejak: jejak, judul: '')],
                        );
                      }),
                ]),
              ),
            ]);
          },
        ),
      );
}
