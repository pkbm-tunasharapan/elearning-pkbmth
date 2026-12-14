import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../absensi/umum.dart';
import '../api.dart';
import '../honor/honor.dart' show rp;
import '../theme.dart';
import '../widgets.dart';
import 'sesi_siswa.dart';

String? get _t => SesiSiswa.instance.token;

/// v1.142.0: satu transfer untuk beberapa tagihan.
/// - Lunasi seluruhnya: semua tagihan + biaya ujian yang akan datang sampai kelas akhir.
/// - Bayar sebagian: dibagi otomatis menurut prioritas (pendaftaran, aktivasi QR, biaya pendidikan,
///   ujian yang sudah terlewati, ujian yang akan datang).
class BayarGabunganScreen extends StatefulWidget {
  const BayarGabunganScreen({super.key});

  @override
  State<BayarGabunganScreen> createState() => _BayarGabunganScreenState();
}

class _BayarGabunganScreenState extends State<BayarGabunganScreen> {
  bool _lunas = true;
  final _jumlah = TextEditingController();
  final _catatan = TextEditingController();
  int _rek = 0;
  String? _bukti;

  @override
  void dispose() {
    _jumlah.dispose();
    _catatan.dispose();
    super.dispose();
  }

  int get _nominal => int.tryParse(_jumlah.text.replaceAll(RegExp(r'[^0-9]'), '')) ?? 0;

  /// Sama dengan bpAlokasi_ di server: urut prioritas, isi sisa tiap tagihan sampai uang habis.
  List<(Map<String, dynamic>, num)> _alokasi(List<Map<String, dynamic>> daftarTagihan, num jumlah) {
    final out = <(Map<String, dynamic>, num)>[];
    var sisa = jumlah;
    for (final t in daftarTagihan) {
      if (sisa <= 0) break;
      final j = sisa < angka(t['sisa']) ? sisa : angka(t['sisa']);
      if (j > 0) {
        out.add((t, j));
        sisa -= j;
      }
    }
    return out;
  }

  String _teksRek(Map<String, dynamic> r) => [teks(r['bank']), teks(r['nomor']), 'a.n. ${teks(r['atasNama'])}'].join(' · ');

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Bayar sekaligus')),
      body: Muatan<Map<String, dynamic>>(
        muat: () async => peta(await Api.instance('waSiswaTagihanAlokasi', [_t], const Duration(minutes: 2))),
        bangun: (context, d, segarkan) {
          final semua = daftar(d['tagihan']).map(peta).toList();
          final bisa = semua.where((t) => t['terkunci'] != true).toList();
          final muka = daftar(d['muka']).map(peta).toList();
          final rek = daftar(d['rekening']).map(peta).toList();
          final totalSekarang = angka(d['totalSekarang']), totalSemua = angka(d['totalSemua']);
          final urutan = [...bisa, if (_lunas) ...muka]
            ..sort((a, b) => angka(a['prioritas']).compareTo(angka(b['prioritas'])) != 0
                ? angka(a['prioritas']).compareTo(angka(b['prioritas']))
                : teks(a['jatuhTempo'], '9').compareTo(teks(b['jatuhTempo'], '9')));
          final jumlah = _lunas ? totalSemua : _nominal;
          final rinci = _alokasi(urutan, jumlah);
          if (totalSemua <= 0) {
            return const Kosong(pesan: 'Tidak ada tagihan yang perlu dibayar.', ikon: Icons.verified_rounded);
          }
          return ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 32), children: [
            if (angka(d['terkunci']) > 0)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Text('${angka(d['terkunci'])} tagihan sedang menunggu pemeriksaan bendahara dan tidak ikut dibayar sekarang.',
                    style: TextStyle(fontSize: 13, color: cs.onSurfaceVariant)),
              ),
            _Pilihan(
              pilih: _lunas,
              judul: 'Lunasi seluruhnya',
              nominal: rp(totalSemua),
              keterangan: muka.isEmpty
                  ? 'Semua tagihan yang ada sekarang.'
                  : 'Semua tagihan sekarang + ${muka.length} biaya ujian yang akan datang sampai kelas akhir.',
              onTap: () => setState(() => _lunas = true),
            ),
            const SizedBox(height: 8),
            _Pilihan(
              pilih: !_lunas,
              judul: 'Bayar sebagian',
              nominal: 'maks. ${rp(totalSekarang)}',
              keterangan: 'Dibagi otomatis: ${daftar(d['prioritas']).asMap().entries.map((e) => '${e.key + 1}. ${teks(e.value)}').join(', ')}.',
              onTap: totalSekarang > 0 ? () => setState(() => _lunas = false) : null,
            ),
            if (!_lunas) ...[
              const SizedBox(height: 12),
              TextField(
                controller: _jumlah,
                keyboardType: TextInputType.number,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(labelText: 'Jumlah yang ditransfer', prefixText: 'Rp ', helperText: '1 s.d. ${rp(totalSekarang)}'),
              ),
            ],
            const JudulBagian('Pembagian pembayaran'),
            if (rinci.isEmpty) Text('Isi jumlah yang ditransfer.', style: TextStyle(color: cs.onSurfaceVariant)),
            for (final (t, j) in rinci)
              ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                leading: CircleAvatar(radius: 13, child: Text('${angka(t['prioritas']) > 5 ? '–' : angka(t['prioritas'])}', style: const TextStyle(fontSize: 12))),
                title: Text(teks(t['nama'])),
                subtitle: Text([
                  teks(t['label']),
                  if (teks(t['jatuhTempo']).isNotEmpty) '${t['muka'] == true ? 'Ujian' : 'Jatuh tempo'} ${tglIndo(teks(t['jatuhTempo']))}${t['perkiraan'] == true ? ' (perkiraan)' : ''}',
                  if (t['muka'] == true) 'Tagihan dibuat saat dikirim',
                ].join(' · ')),
                trailing: Text(rp(j), style: TextStyle(fontWeight: FontWeight.w700, color: j < angka(t['sisa']) ? const Color(0xFFB7791F) : null)),
              ),
            const Divider(),
            Row(children: [
              const Expanded(child: Text('Total transfer', style: TextStyle(fontWeight: FontWeight.w800))),
              Text(rp(jumlah), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 18)),
            ]),
            const JudulBagian('Transfer ke rekening lembaga'),
            if (rek.isEmpty) const Text('Rekening lembaga belum diatur. Hubungi sekretariat.'),
            for (var i = 0; i < rek.length; i++)
              Card(
                child: ListTile(
                  leading: Icon(i == _rek ? Icons.radio_button_checked_rounded : Icons.radio_button_off_rounded),
                  title: Text('${teks(rek[i]['bank'])} · ${teks(rek[i]['nomor'])}', style: const TextStyle(fontWeight: FontWeight.w700)),
                  subtitle: Text('a.n. ${teks(rek[i]['atasNama'])}'),
                  onTap: () => setState(() => _rek = i),
                  trailing: IconButton(
                    tooltip: 'Salin nomor',
                    icon: const Icon(Icons.copy_rounded),
                    onPressed: () {
                      Clipboard.setData(ClipboardData(text: teks(rek[i]['nomor'])));
                      kabar(context, 'Nomor rekening disalin.');
                    },
                  ),
                ),
              ),
            const SizedBox(height: 8),
            TextField(controller: _catatan, decoration: const InputDecoration(labelText: 'Catatan (opsional)', hintText: 'mis. transfer dari rekening ibu')),
            const SizedBox(height: 10),
            OutlinedButton.icon(
              onPressed: () async {
                final f = await ambilFoto(bolehGaleri: true, context: context);
                if (f != null) setState(() => _bukti = f);
              },
              icon: Icon(_bukti == null ? Icons.add_a_photo_outlined : Icons.check_circle_rounded, color: _bukti == null ? null : Colors.green),
              label: Text(_bukti == null ? 'Foto bukti transfer' : 'Bukti terlampir — ganti'),
            ),
            const SizedBox(height: 20),
            FilledButton(
              style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
              onPressed: rek.isEmpty
                  ? null
                  : () async {
                      if (jumlah <= 0 || (!_lunas && jumlah > totalSekarang)) return kabar(context, 'Jumlah transfer 1 s.d. ${rp(totalSekarang)}.', galat: true);
                      if (_bukti == null) return kabar(context, 'Unggah foto bukti transfer.', galat: true);
                      final r = await jalankan(
                          context,
                          () async => peta(await Api.instance('waSiswaBayarGabungan', [
                                _t,
                                {'lunasSemua': _lunas, 'jumlah': jumlah, 'rekening': _teksRek(rek[_rek]), 'bukti': _bukti, 'catatan': _catatan.text}
                              ], const Duration(minutes: 3))),
                          teksProses: 'Mengirim bukti...');
                      if (r.ok && context.mounted) {
                        kabar(context, teks(r.data!['pesan'], 'Bukti terkirim.'));
                        Navigator.pop(context, true);
                      }
                    },
              child: Text('Kirim bukti transfer ${rp(jumlah)}'),
            ),
          ]);
        },
      ),
    );
  }
}

class _Pilihan extends StatelessWidget {
  const _Pilihan({required this.pilih, required this.judul, required this.nominal, required this.keterangan, required this.onTap});
  final bool pilih;
  final String judul, nominal, keterangan;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return InkWell(
      borderRadius: BorderRadius.circular(Gaya.radius),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(Gaya.radius),
          border: Border.all(color: pilih ? cs.primary : Gaya.garis(context), width: pilih ? 2 : 1),
          color: pilih ? cs.primary.withValues(alpha: 0.05) : null,
        ),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(pilih ? Icons.radio_button_checked_rounded : Icons.radio_button_off_rounded, color: onTap == null ? cs.outline : cs.primary),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Expanded(child: Text(judul, style: const TextStyle(fontWeight: FontWeight.w800))),
                Text(nominal, style: const TextStyle(fontWeight: FontWeight.w700)),
              ]),
              const SizedBox(height: 4),
              Text(keterangan, style: TextStyle(fontSize: 12.5, color: cs.onSurfaceVariant, height: 1.35)),
            ]),
          ),
        ]),
      ),
    );
  }
}
