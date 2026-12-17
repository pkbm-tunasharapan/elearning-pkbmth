import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../api.dart';
import '../penanda.dart' show keuBaca, rpcTulisStaf;
import '../session.dart';
import '../widgets.dart';

/// Pendaftaran siswa mandiri: buka/tutup pendaftaran per rombel + tautan pendaftaran.
class PendaftaranScreen extends StatefulWidget {
  const PendaftaranScreen({super.key});

  @override
  State<PendaftaranScreen> createState() => _PendaftaranScreenState();
}

class _PendaftaranScreenState extends State<PendaftaranScreen> {
  int _versi = 0;
  String? get _t => Sesi.instance.token;

  Future<void> _atur(String idRombel, String aksi) async {
    final r = await jalankan(context, () => Api.instance('waAdminAturDaftar', [_t, idRombel, aksi]), teksProses: 'Menyimpan...');
    if (r.ok && mounted) setState(() => _versi++);
  }

  @override
  Widget build(BuildContext context) {
    return Muatan<List<dynamic>>(
      key: ValueKey(_versi),
      muat: () async {
        final hasil = await Future.wait([
          Api.instance('waAdminDaftarPendaftaran', [_t]),
          Api.instance('waUrlStaf', []),
        ]);
        return hasil;
      },
      bangun: (context, d, segarkan) {
        final rombel = daftar(peta(d[0])['rombel']).map(peta).toList();
        final url = teks(peta(d[1])['daftar']);
        final dibuka = rombel.where((r) => r['terbuka'] == true).length;
        return ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
          children: [
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('Pendaftaran Siswa Mandiri', style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                  const SizedBox(height: 4),
                  const Text(
                      'Siswa mendaftar sendiri dengan nama, tanggal lahir, email (OTP sekali), dan memilih rombel. Hanya rombel yang DIBUKA yang muncul di pilihan siswa. Masuk berikutnya memakai nama + kata sandi TH-ddmmyyyy.'),
                  const SizedBox(height: 10),
                  Text('Tautan pendaftaran', style: Theme.of(context).textTheme.labelLarge),
                  SelectableText(url.isEmpty ? '-' : url, style: const TextStyle(fontSize: 12.5)),
                  const SizedBox(height: 6),
                  Wrap(spacing: 8, runSpacing: 8, children: [
                    OutlinedButton.icon(
                      onPressed: url.isEmpty
                          ? null
                          : () async {
                              await Clipboard.setData(ClipboardData(text: url));
                              if (context.mounted) kabar(context, 'Tautan pendaftaran disalin.');
                            },
                      icon: const Icon(Icons.copy),
                      label: const Text('Salin tautan'),
                    ),
                    FilledButton.tonal(onPressed: () => _atur('', 'bukaSemua'), child: const Text('Buka semua')),
                    OutlinedButton(onPressed: () => _atur('', 'tutupSemua'), child: const Text('Tutup semua')),
                  ]),
                ]),
              ),
            ),
            JudulBagian('Rombel', sub: '$dibuka dari ${rombel.length} rombel dibuka'),
            if (rombel.isEmpty) const Kosong(pesan: 'Belum ada rombel aktif.'),
            Card(
              child: Column(children: [
                for (final r in rombel)
                  SwitchListTile(
                    title: Text(teks(r['nama'])),
                    subtitle: Text('${angka(r['jumlahSiswa'])} siswa · ${angka(r['jumlahMandiri'])} daftar mandiri'),
                    value: r['terbuka'] == true,
                    onChanged: (v) => _atur(teks(r['idRombel']), v ? 'buka' : 'tutup'),
                  ),
              ]),
            ),
          ],
        );
      },
    );
  }
}

/// v1.123.0: persetujuan pendaftaran mandiri siswa baru (Admin / Kepala Sekolah).
/// Siswa baru yang mendaftar sendiri belum aktif sampai disetujui; layar ini menampilkan kemungkinan data ganda
/// (Data Induk & pendaftaran referral) agar tidak terjadi dua data untuk satu orang.
class PersetujuanDaftarScreen extends StatefulWidget {
  const PersetujuanDaftarScreen({super.key});

  @override
  State<PersetujuanDaftarScreen> createState() => _PersetujuanDaftarScreenState();
}

class _PersetujuanDaftarScreenState extends State<PersetujuanDaftarScreen> {
  int _versi = 0;
  bool _semua = false;
  String? get _t => Sesi.instance.token;

  Future<void> _putus(Map<String, dynamic> x, List<Map<String, dynamic>> rombel, bool setuju) async {
    final catatan = TextEditingController();
    String idRombel = teks(x['idRombel']);
    final mirip = daftar(x['mirip']).map(peta).toList();
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, setD) => AlertDialog(
          title: Text(setuju ? 'Setujui pendaftaran?' : 'Tolak pendaftaran?'),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${teks(x['nama'])} · lahir ${teks(x['tanggalLahir'])}', style: const TextStyle(fontWeight: FontWeight.w700)),
              if (setuju && mirip.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text('Perhatian: ada ${mirip.length} kemungkinan data ganda. Bila orangnya sama, sebaiknya TOLAK pendaftaran ini.',
                      style: TextStyle(color: Theme.of(c).colorScheme.error, fontSize: 13)),
                ),
              if (setuju) ...[
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  initialValue: rombel.any((r) => teks(r['idRombel']) == idRombel) ? idRombel : null,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Kelas', isDense: true),
                  items: [for (final r in rombel) DropdownMenuItem(value: teks(r['idRombel']), child: Text(teks(r['nama'])))],
                  onChanged: (v) => setD(() => idRombel = v ?? idRombel),
                ),
              ],
              const SizedBox(height: 10),
              TextField(
                controller: catatan,
                maxLines: 2,
                decoration: InputDecoration(labelText: setuju ? 'Catatan (opsional)' : 'Alasan penolakan (dikirim ke email pendaftar) *', isDense: true),
              ),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Batal')),
            FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(setuju ? 'Setujui' : 'Tolak')),
          ],
        ),
      ),
    );
    final isiCatatan = catatan.text.trim();
    catatan.dispose();
    if (ok != true || !mounted) return;
    final isi = {'setuju': setuju, 'catatan': isiCatatan, if (setuju) 'idRombel': idRombel};
    // v1.157.0: putusan lewat Supabase (akun & email diproses antrean); null -> Apps Script
    final r = await jalankan(
        context, () async => await rpcTulisStaf(_t, 'pdm_staf_putus', {'p_id': teks(x['id']), 'p_d': isi}) ?? peta(await Api.instance('waStafDaftarMandiriPutus', [_t, teks(x['id']), isi])),
        teksProses: setuju ? 'Mengaktifkan akun...' : 'Menolak...');
    if (r.ok && mounted) {
      final viaSb = teks(peta(r.data)['sumber']) == 'supabase';
      kabar(
          context,
          viaSb
              ? (setuju ? 'Disetujui. Akun diaktifkan dan kode akses dikirim ke email pendaftar dalam beberapa saat.' : 'Ditolak. Alasan dikirim ke email pendaftar dalam beberapa saat.')
              : (setuju ? 'Disetujui. Akun aktif; kode akses dikirim ke email pendaftar.' : 'Ditolak. Alasan dikirim ke email pendaftar.'));
      setState(() => _versi++);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Persetujuan Pendaftaran Mandiri'), actions: [
        IconButton(
          tooltip: _semua ? 'Hanya yang menunggu' : 'Tampilkan riwayat',
          onPressed: () => setState(() {
            _semua = !_semua;
            _versi++;
          }),
          icon: Icon(_semua ? Icons.filter_alt_rounded : Icons.history_rounded),
        ),
      ]),
      body: Muatan<Map<String, dynamic>>(
        key: ValueKey('$_versi$_semua'),
        muat: () async {
          // Tahap 5
          final q = {'status': _semua ? 'semua' : 'Menunggu'};
          return await keuBaca(_t, 'pdm_staf_daftar', {'p_q': q}) ?? peta(await Api.instance('waStafDaftarMandiri', [_t, q]));
        },
        bangun: (context, d, segarkan) {
          final data = daftar(d['data']).map(peta).toList();
          final rombel = daftar(d['rombel']).map(peta).toList();
          return ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 24), children: [
            const Text(
                'Siswa baru yang mendaftar sendiri belum aktif sampai disetujui. Selama menunggu, saat masuk aplikasi siswa hanya '
                'melihat pemberitahuan bahwa akunnya belum aktif. Periksa kemungkinan data ganda sebelum menyetujui.',
                style: TextStyle(fontSize: 12.5)),
            const SizedBox(height: 8),
            if (data.isEmpty) Kosong(pesan: _semua ? 'Belum ada pendaftaran mandiri.' : 'Tidak ada pendaftaran yang menunggu persetujuan.'),
            for (final x in data)
              Card(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [
                      Expanded(child: Text(teks(x['nama']), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15))),
                      Lencana(teks(x['status']), warna: teks(x['status']) == 'Disetujui' ? Colors.green : (teks(x['status']) == 'Ditolak' ? cs.error : const Color(0xFFD08A1E))),
                    ]),
                    Text('Lahir ${teks(x['tanggalLahir'])} · ${teks(x['namaRombel'])} · ${teks(x['email'])}\nMendaftar ${teks(x['waktu'])}',
                        style: TextStyle(fontSize: 12.5, color: cs.onSurfaceVariant)),
                    if (teks(x['diputusOleh']).isNotEmpty)
                      Text('Diputus ${teks(x['diputusOleh'])} · ${teks(x['diputusPada'])}${teks(x['catatan']).isEmpty ? '' : ' · ${teks(x['catatan'])}'}', style: const TextStyle(fontSize: 12.5)),
                    for (final m in daftar(x['mirip']).map(peta))
                      Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Icon(Icons.warning_amber_rounded, size: 18, color: cs.error),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text('Mungkin data ganda (${teks(m['sumber'])}): ${teks(m['nama'])} · ${teks(m['id'])} · ${teks(m['ket'])}', style: TextStyle(fontSize: 12.5, color: cs.error)),
                          ),
                        ]),
                      ),
                    if (teks(x['status']) == 'Menunggu') ...[
                      const SizedBox(height: 8),
                      Row(children: [
                        Expanded(child: OutlinedButton.icon(onPressed: () => _putus(x, rombel, false), icon: const Icon(Icons.close_rounded), label: const Text('Tolak'))),
                        const SizedBox(width: 10),
                        Expanded(child: FilledButton.icon(onPressed: () => _putus(x, rombel, true), icon: const Icon(Icons.check_rounded), label: const Text('Setujui'))),
                      ]),
                    ],
                  ]),
                ),
              ),
          ]);
        },
      ),
    );
  }
}
