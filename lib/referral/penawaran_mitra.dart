import 'package:flutter/material.dart';

import '../api.dart';
import '../session.dart';
import '../honor/honor.dart' show rp;
import '../widgets.dart';
import 'referral.dart' show lihatBerkasRef;

String? get _t => Sesi.instance.token;

/// v1.144.0: Penawaran kerja sama mitra LEMBAGA (pondok pesantren, LPK / P3MI, dst.).
/// Satu PDF: surat penawaran + draft MoU (hak & kewajiban) + lampiran skema pendapatan promotor,
/// dikirim otomatis ke email lembaga. Admin, Superadmin, Kepala Sekolah, Bendahara.
class PenawaranMitraScreen extends StatefulWidget {
  const PenawaranMitraScreen({super.key});

  @override
  State<PenawaranMitraScreen> createState() => _PenawaranMitraScreenState();
}

class _PenawaranMitraScreenState extends State<PenawaranMitraScreen> {
  int _v = 0;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Penawaran Kerja Sama Mitra')),
      body: Muatan<Map<String, dynamic>>(
        key: ValueKey(_v),
        muat: () async => peta(await Api.instance('waStafMouData', [_t], const Duration(minutes: 1))),
        bangun: (context, d, segarkan) {
          final riwayat = daftar(d['riwayat']).map(peta).toList();
          return Stack(children: [
            RefreshIndicator(
              onRefresh: segarkan,
              child: ListView(padding: const EdgeInsets.fromLTRB(12, 8, 12, 96), children: [
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Text(
                      'Buat penawaran kemitraan untuk lembaga (pondok pesantren, LPK / P3MI, yayasan, perusahaan). '
                      'Sistem menyusun satu PDF berisi surat penawaran resmi, draft MoU, dan lampiran skema pendapatan '
                      '(mengikuti aturan referral yang berlaku), lalu mengirimkannya ke email lembaga.',
                      style: TextStyle(fontSize: 13, color: cs.onSurfaceVariant, height: 1.4),
                    ),
                  ),
                ),
                const JudulBagian('Riwayat penawaran'),
                if (riwayat.isEmpty) const Kosong(pesan: 'Belum ada penawaran.', ikon: Icons.handshake_outlined),
                for (final r in riwayat)
                  Card(
                    child: ListTile(
                      leading: Icon(Icons.handshake_rounded, color: teks(r['status']) == 'Terkirim' ? Colors.green : cs.error),
                      title: Text(teks(r['lembaga']), style: const TextStyle(fontWeight: FontWeight.w700)),
                      subtitle: Text([
                        '${teks(r['nomor'])} · ${teks(r['jenis'])}',
                        '${teks(r['jabatan'])} ${teks(r['pimpinan'])} · ${teks(r['email'])}',
                        '${teks(r['status'])} · ${teks(r['waktu'])} · oleh ${teks(r['oleh'])}',
                        if (teks(r['keterangan']).isNotEmpty) teks(r['keterangan']),
                      ].join('\n')),
                      isThreeLine: true,
                      trailing: r['adaBerkas'] == true
                          ? IconButton(
                              tooltip: 'Unduh PDF',
                              icon: const Icon(Icons.picture_as_pdf_rounded),
                              onPressed: () => lihatBerkasRef(context, () => Api.instance('waStafMouUnduh', [_t, teks(r['id'])], const Duration(minutes: 2))),
                            )
                          : null,
                    ),
                  ),
              ]),
            ),
            Positioned(
              right: 16,
              bottom: 16,
              child: FloatingActionButton.extended(
                onPressed: () async {
                  final ok = await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => _FormPenawaran(dasar: d)));
                  if (ok == true && mounted) setState(() => _v++);
                },
                icon: const Icon(Icons.add_rounded),
                label: const Text('Buat penawaran'),
              ),
            ),
          ]);
        },
      ),
    );
  }
}

class _FormPenawaran extends StatefulWidget {
  const _FormPenawaran({required this.dasar});
  final Map<String, dynamic> dasar;

  @override
  State<_FormPenawaran> createState() => _FormPenawaranState();
}

class _FormPenawaranState extends State<_FormPenawaran> {
  final _lembaga = TextEditingController(), _legalitas = TextEditingController(), _alamat = TextEditingController(), _pimpinan = TextEditingController(),
      _jabatan = TextEditingController(), _email = TextEditingController(), _hp = TextEditingController(), _catatan = TextEditingController(),
      _hpPengirim = TextEditingController();
  String _jenis = '';
  int _masa = 12;

  @override
  void dispose() {
    for (final c in [_lembaga, _legalitas, _alamat, _pimpinan, _jabatan, _email, _hp, _catatan, _hpPengirim]) {
      c.dispose();
    }
    super.dispose();
  }

  Map<String, dynamic> _data({bool pratinjau = false}) => {
        'jenis': _jenis, 'lembaga': _lembaga.text.trim(), 'legalitas': _legalitas.text.trim(), 'alamat': _alamat.text.trim(), 'pimpinan': _pimpinan.text.trim(),
        'jabatan': _jabatan.text.trim(), 'email': _email.text.trim(), 'hp': _hp.text.trim(), 'masa': _masa, 'catatan': _catatan.text.trim(),
        'hpPengirim': _hpPengirim.text.trim(), 'pratinjau': pratinjau,
      };

  String? _periksa() {
    if (_jenis.isEmpty) return 'Pilih jenis lembaga.';
    if (_lembaga.text.trim().length < 3) return 'Isi nama lembaga.';
    if (_alamat.text.trim().length < 10) return 'Isi alamat lembaga dengan lengkap.';
    if (_pimpinan.text.trim().length < 3) return 'Isi nama pimpinan lembaga.';
    if (_jabatan.text.trim().length < 3) return 'Isi jabatan pimpinan.';
    if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(_email.text.trim())) return 'Isi email lembaga yang valid.';
    return null;
  }

  Future<void> _pratinjau() async {
    final g = _periksa();
    if (g != null) return kabar(context, g, galat: true);
    await lihatBerkasRef(context, () => Api.instance('waStafMouKirim', [_t, _data(pratinjau: true)], const Duration(minutes: 2)));
  }

  Future<void> _kirim() async {
    final g = _periksa();
    if (g != null) return kabar(context, g, galat: true);
    if (!await konfirmasi(context, 'Kirim penawaran?',
        'Surat penawaran, draft MoU, dan lampiran skema pendapatan dikirim ke ${_email.text.trim()} (${_lembaga.text.trim()}). Nomor surat diberikan otomatis.',
        ya: 'Kirim')) {
      return;
    }
    if (!mounted) return;
    final r = await jalankan(context, () async => peta(await Api.instance('waStafMouKirim', [_t, _data()], const Duration(minutes: 3))), teksProses: 'Menyusun PDF & mengirim email...');
    if (r.ok && mounted) {
      kabar(context, teks(r.data!['pesan'], 'Penawaran terkirim.'));
      Navigator.pop(context, true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final s = peta(widget.dasar['skema']);
    final didik = peta(s['didik']);
    final jenis = daftar(widget.dasar['jenis']).map((x) => teks(x)).toList();
    final masa = daftar(widget.dasar['masa']).map((x) => angka(x).toInt()).toList();
    InputDecoration dek(String label, {String? hint, String? bantu}) => InputDecoration(labelText: label, hintText: hint, helperText: bantu, isDense: true);
    return Scaffold(
      appBar: AppBar(title: const Text('Penawaran baru')),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 32), children: [
        const JudulBagian('Lembaga tujuan'),
        Wrap(spacing: 8, runSpacing: 4, children: [
          for (final j in jenis) ChoiceChip(label: Text(j), selected: _jenis == j, onSelected: (_) => setState(() => _jenis = j)),
        ]),
        const SizedBox(height: 10),
        TextField(controller: _lembaga, textCapitalization: TextCapitalization.words, decoration: dek('Nama lembaga *', hint: 'mis. Pondok Pesantren Al-Hikmah')),
        const SizedBox(height: 10),
        TextField(controller: _legalitas, decoration: dek('Legalitas (opsional)', hint: 'mis. NSPP 5100..., Izin LPK No. ..., SIP3MI No. ...')),
        const SizedBox(height: 10),
        TextField(controller: _alamat, maxLines: 2, decoration: dek('Alamat lembaga *')),
        const SizedBox(height: 10),
        Row(children: [
          Expanded(flex: 3, child: TextField(controller: _pimpinan, textCapitalization: TextCapitalization.words, decoration: dek('Nama pimpinan *'))),
          const SizedBox(width: 10),
          Expanded(flex: 2, child: TextField(controller: _jabatan, textCapitalization: TextCapitalization.words, decoration: dek('Jabatan *', hint: 'Pengasuh / Direktur'))),
        ]),
        const SizedBox(height: 10),
        TextField(controller: _email, keyboardType: TextInputType.emailAddress, decoration: dek('Email lembaga *', bantu: 'Penawaran dikirim otomatis ke email ini')),
        const SizedBox(height: 10),
        TextField(controller: _hp, keyboardType: TextInputType.phone, decoration: dek('No. HP lembaga (opsional)')),
        const JudulBagian('Isi penawaran'),
        DropdownButtonFormField<int>(
          initialValue: masa.contains(_masa) ? _masa : null,
          decoration: dek('Jangka waktu kerja sama'),
          items: [for (final m in masa) DropdownMenuItem(value: m, child: Text('$m bulan'))],
          onChanged: (v) => setState(() => _masa = v ?? 12),
        ),
        const SizedBox(height: 10),
        TextField(controller: _catatan, maxLines: 3, decoration: dek('Paragraf tambahan di surat (opsional)', hint: 'mis. rencana audiensi, jadwal pembelajaran khusus santri')),
        const SizedBox(height: 10),
        TextField(controller: _hpPengirim, keyboardType: TextInputType.phone, decoration: dek('No. HP narahubung lembaga kita (opsional)', bantu: 'Dicantumkan di surat & email')),
        const JudulBagian('Skema pendapatan (lampiran MoU)', sub: 'Mengikuti aturan referral yang berlaku saat ini'),
        Text(
          '• Cashback ${rp(s['cashback'])} per peserta yang biaya pendaftarannya lunas\n'
          '• Selisih bila biaya pendaftaran di atas resmi ${rp(s['resmiDaftar'])}\n'
          '• ${teks(s['persen'])}% dari setiap pembayaran biaya pendidikan bawaan (A ${rp(didik['A'])}, B ${rp(didik['B'])}, C ${rp(didik['C'])}), '
          'atau hanya selisih bila di atas bawaan\n'
          '• Penarikan minimal ${rp(s['minTarik'])}',
          style: TextStyle(fontSize: 13, height: 1.45, color: cs.onSurfaceVariant),
        ),
        const SizedBox(height: 20),
        Row(children: [
          Expanded(child: OutlinedButton.icon(onPressed: _pratinjau, icon: const Icon(Icons.visibility_rounded), label: const Text('Pratinjau PDF'))),
          const SizedBox(width: 10),
          Expanded(flex: 2, child: FilledButton.icon(onPressed: _kirim, icon: const Icon(Icons.send_rounded), label: const Text('Kirim ke email'))),
        ]),
        const SizedBox(height: 10),
        Text('PDF berisi draft MoU. Sebaiknya ditinjau pihak yang memahami hukum sebelum ditandatangani.', style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant)),
      ]),
    );
  }
}
