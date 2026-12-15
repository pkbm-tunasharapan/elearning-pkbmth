import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../api.dart';
import '../session.dart';
import '../honor/honor.dart' show rp;
import '../widgets.dart';
import '../absensi/umum.dart' show tglIndo, tglIso;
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

  /// v1.147.0: mitra yang dibuat sebelum MoU sah otomatis -> terbitkan (tanggal = saat dijadikan mitra).
  Future<void> _terbitkanSah(Map<String, dynamic> r) async {
    if (!await konfirmasi(context, 'Terbitkan MoU sah?', '${teks(r['lembaga'])}\nNota Kesepahaman sah diberi tanggal saat lembaga ini dijadikan Mitra Promotor, lalu dikirim ke ${teks(r['email'])}.',
        ya: 'Terbitkan')) {
      return;
    }
    if (!mounted) return;
    final h = await jalankan(context, () async => peta(await Api.instance('waStafMouTerbitkanSah', [_t, teks(r['id'])], const Duration(minutes: 2))), teksProses: 'Menerbitkan MoU sah...');
    if (!h.ok || h.data == null || !mounted) return;
    kabar(context, teks(h.data!['pesan']));
    setState(() => _v++);
  }

  /// v1.146.0: lembaga sudah bersedia (lisan / chat / balasan email) -> langsung jadi Mitra Promotor. Admin / Kepala Sekolah.
  Future<void> _jadikanMitra(Map<String, dynamic> r) async {
    var setuju = false;
    var cara = '';
    final ket = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, ubah) => AlertDialog(
          title: const Text('Jadikan Mitra Promotor'),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(teks(r['lembaga']), style: const TextStyle(fontWeight: FontWeight.w800)),
              Text('${teks(r['nomor'])} · ${teks(r['jenis'])}', style: const TextStyle(fontSize: 12.5)),
              const SizedBox(height: 10),
              Text(
                  'Akun mitra langsung aktif tanpa formulir pendaftaran.\n• Username: ${teks(r['email'])}\n• Sandi awal: 123456\n'
                  'Saat pertama masuk, mitra wajib membuat PIN; setelah itu sandi awal tidak berlaku.\n'
                  'Draft MoU otomatis menjadi Nota Kesepahaman SAH bertanggal hari ini (${tglIndo(tglIso(DateTime.now()))}). '
                  'MoU sah dan petunjuk masuk dikirim ke email lembaga.',
                  style: const TextStyle(fontSize: 13, height: 1.4)),
              const SizedBox(height: 12),
              const Text('Lembaga menyatakan bersedia melalui:', style: TextStyle(fontWeight: FontWeight.w700)),
              const SizedBox(height: 6),
              Wrap(spacing: 6, runSpacing: 6, children: [
                for (final x in const ['Lisan', 'Chat WhatsApp', 'Balasan email', 'Lainnya']) ChoiceChip(label: Text(x), selected: cara == x, onSelected: (_) => ubah(() => cara = x)),
              ]),
              const SizedBox(height: 8),
              TextField(
                controller: ket,
                maxLength: 300,
                decoration: InputDecoration(
                  labelText: cara == 'Lainnya' ? 'Keterangan (wajib)' : 'Keterangan (opsional)',
                  hintText: 'mis. disampaikan Bpk. Budi via WA 15/12',
                  isDense: true,
                ),
              ),
              CheckboxListTile(
                value: setuju,
                onChanged: (v) => ubah(() => setuju = v == true),
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                title: const Text('Saya memastikan lembaga ini sudah bersedia menjadi mitra.', style: TextStyle(fontSize: 13)),
              ),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Batal')),
            FilledButton(
              onPressed: setuju && cara.isNotEmpty && (cara != 'Lainnya' || ket.text.trim().length >= 5) ? () => Navigator.pop(c, true) : null,
              child: const Text('Jadikan mitra'),
            ),
          ],
        ),
      ),
    );
    if (ok != true || !mounted) return;
    final h = await jalankan(
        context,
        () async => peta(await Api.instance('waStafMouTetapkanMitra', [
              _t,
              teks(r['id']),
              {'setuju': true, 'cara': cara, 'keterangan': ket.text.trim()}
            ])),
        teksProses: 'Membuat akun mitra...');
    if (!h.ok || h.data == null || !mounted) return;
    final x = h.data!;
    final salin = 'Akun Mitra Promotor ${teks(x['nama'])} sudah aktif.\nMasuk: ${teks(x['link'])}\nUsername: ${teks(x['username'])}\nSandi awal: ${teks(x['sandi'])}\n'
        'Saat pertama masuk, wajib membuat PIN 6 angka; setelah itu sandi awal tidak berlaku.';
    await showDialog<void>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Mitra aktif'),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(teks(x['pesan'])),
          const SizedBox(height: 10),
          SelectableText('Username: ${teks(x['username'])}\nSandi awal: ${teks(x['sandi'])}', style: const TextStyle(fontWeight: FontWeight.w700)),
        ]),
        actions: [
          TextButton.icon(
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: salin));
              if (c.mounted) kabar(c, 'Pesan disalin. Tempel di WhatsApp lembaga.');
            },
            icon: const Icon(Icons.copy_rounded),
            label: const Text('Salin pesan'),
          ),
          FilledButton(onPressed: () => Navigator.pop(c), child: const Text('Selesai')),
        ],
      ),
    );
    if (mounted) setState(() => _v++);
  }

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
          final bolehMitra = d['bolehMitra'] == true;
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
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      ListTile(
                        leading: Icon(Icons.handshake_rounded, color: const {'Terkirim', 'Menjadi mitra'}.contains(teks(r['status'])) ? Colors.green : cs.error),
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
                      // v1.146.0: status akun mitra / tombol jadikan mitra (Admin & Kepala Sekolah)
                      if (r['mitra'] is Map)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text(
                              'Mitra Promotor ${teks(peta(r['mitra'])['status'])}${peta(r['mitra'])['belumPin'] == true ? ' · belum masuk / belum membuat PIN' : ' · terakhir masuk ${teks(peta(r['mitra'])['terakhirMasuk'], '-')}'}',
                              style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: Colors.green),
                            ),
                            const SizedBox(height: 6),
                            // v1.147.0: Nota Kesepahaman sah (tanggal = saat dijadikan mitra)
                            if (r['mouSah'] == true)
                              OutlinedButton.icon(
                                onPressed: () => lihatBerkasRef(context, () => Api.instance('waStafMouUnduh', [_t, teks(r['id']), 'sah'], const Duration(minutes: 2))),
                                icon: const Icon(Icons.verified_rounded, color: Colors.green),
                                label: Text('MoU sah · ${tglIndo(teks(r['tanggalSah']))}'),
                              )
                            else if (bolehMitra)
                              FilledButton.tonalIcon(
                                onPressed: () => _terbitkanSah(r),
                                icon: const Icon(Icons.verified_outlined),
                                label: const Text('Terbitkan MoU sah'),
                              ),
                          ]),
                        )
                      else if (bolehMitra && const {'Terkirim', 'Gagal kirim'}.contains(teks(r['status'])))
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: FilledButton.tonalIcon(
                              onPressed: () => _jadikanMitra(r),
                              icon: const Icon(Icons.verified_user_outlined),
                              label: const Text('Jadikan Mitra Promotor'),
                            ),
                          ),
                        ),
                    ]),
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
  final _lembaga = TextEditingController(),
      _legalitas = TextEditingController(),
      _alamat = TextEditingController(),
      _pimpinan = TextEditingController(),
      _jabatan = TextEditingController(),
      _email = TextEditingController(),
      _hp = TextEditingController(),
      _catatan = TextEditingController(),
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
        'jenis': _jenis,
        'lembaga': _lembaga.text.trim(),
        'legalitas': _legalitas.text.trim(),
        'alamat': _alamat.text.trim(),
        'pimpinan': _pimpinan.text.trim(),
        'jabatan': _jabatan.text.trim(),
        'email': _email.text.trim(),
        'hp': _hp.text.trim(),
        'masa': _masa,
        'catatan': _catatan.text.trim(),
        'hpPengirim': _hpPengirim.text.trim(),
        'pratinjau': pratinjau,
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
    if (!await konfirmasi(
        context, 'Kirim penawaran?', 'Surat penawaran, draft MoU, dan lampiran skema pendapatan dikirim ke ${_email.text.trim()} (${_lembaga.text.trim()}). Nomor surat diberikan otomatis.',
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
