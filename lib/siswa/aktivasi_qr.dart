import 'package:flutter/material.dart';

import '../api.dart';
import '../honor/honor.dart' show rp;
import '../session.dart';
import '../widgets.dart';

String? get _t => Sesi.instance.token;

/// v1.67.0: Aktivasi QR kartu siswa. QR baru dapat dipakai absen setelah biaya aktivasi dibayar.
/// Admin & Kepala Sekolah mencentang "QR Aktif" (tunai tercatat ke Arus Keuangan bila tagihan belum lunas).
/// Front Office hanya melaporkan bahwa pembayaran sudah diterima. Pembayaran VA dari aplikasi siswa mengaktifkan otomatis.
class AktivasiQrScreen extends StatefulWidget {
  const AktivasiQrScreen({super.key, this.dariNotif = false});

  /// v1.97.2: dibuka dari notifikasi "menunggu persetujuan" -> hanya yang dilaporkan FO, sudah tercentang.
  final bool dariNotif;

  @override
  State<AktivasiQrScreen> createState() => _AktivasiQrScreenState();
}

class _AktivasiQrScreenState extends State<AktivasiQrScreen> {
  final _cari = TextEditingController();
  String _saring = '';
  String _rombel = '';
  bool _aktif = false;
  int _v = 0;
  // v1.97.2: aktivasi massal - siswa terpilih (ID WB) di tab "Belum aktif"
  final Set<String> _pilih = {};
  late bool _hanyaLapor = widget.dariNotif;
  bool _praPilih = false;

  @override
  void dispose() {
    _cari.dispose();
    super.dispose();
  }

  Future<Map<String, dynamic>> _muat() async => peta(await Api.instance('waStafAqrDaftar', [_t], const Duration(seconds: 120)));

  Future<void> _atur(Map<String, dynamic> s, bool aktif) async {
    final nama = teks(s['nama']);
    final sisa = (s['sisa'] is num ? s['sisa'] as num : num.tryParse('${s['sisa']}') ?? 0);
    final isi = !aktif
        ? 'QR $nama akan dikunci lagi. Catatan keuangan yang sudah ada tidak berubah.'
        : sisa > 0
            ? 'Pembayaran tunai ${rp(sisa)} dari $nama akan dicatat ke Arus Keuangan (Kas Tunai), lalu QR diaktifkan.\n\nPastikan uangnya sudah diterima.'
            : 'Tagihan aktivasi $nama sudah lunas. QR akan diaktifkan.';
    if (!await konfirmasi(context, aktif ? 'Aktifkan QR?' : 'Nonaktifkan QR?', isi, ya: aktif ? 'Aktifkan' : 'Nonaktifkan')) return;
    if (!mounted) return;
    final h = await jalankan(context, () => Api.instance('waStafAqrAtur', [_t, {'idWb': teks(s['id']), 'aktif': aktif}]));
    if (!h.ok || !mounted) return;
    final j = peta(h.data)['jumlah'];
    kabar(context, aktif ? 'QR $nama aktif${j is num && j > 0 ? ' · ${rp(j)} tercatat' : ''}.' : 'QR $nama dinonaktifkan.');
    setState(() => _v++);
  }

  Future<void> _aktifkanTerpilih(List<Map<String, dynamic>> terpilih) async {
    if (terpilih.isEmpty) return;
    num tunai = 0;
    var nTunai = 0;
    for (final s in terpilih) {
      final sisa = (s['sisa'] is num ? s['sisa'] as num : num.tryParse('${s['sisa']}') ?? 0);
      if (sisa > 0) {
        tunai += sisa;
        nTunai++;
      }
    }
    final lunas = terpilih.length - nTunai;
    final isi = 'QR ${terpilih.length} siswa akan diaktifkan.\n\n'
        '${nTunai > 0 ? '• $nTunai siswa belum bayar: pembayaran tunai ${rp(tunai)} dicatat ke Arus Keuangan (Kas Tunai).\n' : ''}'
        '${lunas > 0 ? '• $lunas siswa tagihannya sudah lunas.\n' : ''}'
        '${nTunai > 0 ? '\nPastikan uang tunai ${rp(tunai)} sudah diterima.' : ''}';
    if (!await konfirmasi(context, 'Aktifkan ${terpilih.length} QR?', isi, ya: 'Aktifkan semua')) return;
    if (!mounted) return;
    final h = await jalankan(
      context,
      () => Api.instance('waStafAqrAturMassal', [_t, {'ids': terpilih.map((s) => teks(s['id'])).toList()}], const Duration(minutes: 5)),
      teksProses: 'Mengaktifkan ${terpilih.length} QR...',
    );
    if (!h.ok || !mounted) return;
    final d = peta(h.data);
    final j = d['jumlah'];
    final gagal = daftar(d['gagal']);
    kabar(context, '${d['aktif'] ?? 0} QR aktif${j is num && j > 0 ? ' · ${rp(j)} tercatat' : ''}'
        '${angka(d['sudah']) > 0 ? ' · ${d['sudah']} sudah aktif sebelumnya' : ''}${gagal.isNotEmpty ? ' · ${gagal.length} gagal' : ''}.');
    setState(() {
      _pilih.clear();
      _v++;
    });
  }

  // v1.97.2: FO melaporkan banyak pembayaran sekaligus -> satu notifikasi persetujuan ke Admin & KS
  Future<void> _laporTerpilih(List<Map<String, dynamic>> terpilih) async {
    if (terpilih.isEmpty) return;
    final ctl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('Laporkan ${terpilih.length} pembayaran'),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Pembayaran aktivasi QR dari ${terpilih.length} siswa sudah diterima. Admin / Kepala Sekolah menerima satu notifikasi '
              'berisi daftar ini untuk langsung diaktifkan.'),
          const SizedBox(height: 12),
          TextField(controller: ctl, maxLength: 150, decoration: const InputDecoration(labelText: 'Catatan (opsional)', isDense: true)),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Batal')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Laporkan')),
        ],
      ),
    );
    final catatan = ctl.text.trim();
    ctl.dispose();
    if (ok != true || !mounted) return;
    final h = await jalankan(
      context,
      () => Api.instance('waStafAqrLaporMassal', [_t, {'ids': terpilih.map((s) => teks(s['id'])).toList(), 'catatan': catatan}], const Duration(minutes: 3)),
      teksProses: 'Melaporkan ${terpilih.length} pembayaran...',
    );
    if (!h.ok || !mounted) return;
    kabar(context, '${peta(h.data)['jumlah'] ?? terpilih.length} pembayaran dilaporkan ke Admin dan Kepala Sekolah.');
    setState(() {
      _pilih.clear();
      _v++;
    });
  }

  Future<void> _lapor(Map<String, dynamic> s) async {
    final ctl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Laporkan pembayaran'),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Pembayaran aktivasi QR dari ${teks(s['nama'])} sudah diterima. Admin / Kepala Sekolah akan diberi tahu untuk mengaktifkan QR.'),
          const SizedBox(height: 12),
          TextField(controller: ctl, maxLength: 150, decoration: const InputDecoration(labelText: 'Catatan (opsional)', isDense: true)),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Batal')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Laporkan')),
        ],
      ),
    );
    final catatan = ctl.text.trim();
    ctl.dispose();
    if (ok != true || !mounted) return;
    final h = await jalankan(context, () => Api.instance('waStafAqrLapor', [_t, {'idWb': teks(s['id']), 'catatan': catatan}]));
    if (!h.ok || !mounted) return;
    kabar(context, 'Laporan terkirim ke Admin dan Kepala Sekolah.');
    setState(() => _v++);
  }

  @override
  Widget build(BuildContext context) {
    return Muatan<Map<String, dynamic>>(
      key: ValueKey(_v),
      muat: _muat,
      bangun: (context, d, segarkan) {
        final cs = Theme.of(context).colorScheme;
        final boleh = d['bolehAtur'] == true;
        final semua = daftar(d['siswa']).map(peta).toList();
        final rombel = <String, String>{};
        for (final s in semua) {
          if (teks(s['idRombel']).isNotEmpty) rombel[teks(s['idRombel'])] = teks(s['rombel']);
        }
        final q = _saring.toLowerCase();
        final dicari = semua
            .where((s) => (_rombel.isEmpty || teks(s['idRombel']) == _rombel) && (q.isEmpty || teks(s['nama']).toLowerCase().contains(q)))
            .toList();
        final belumSemua = dicari.where((s) => s['aktif'] != true).toList();
        final sudah = dicari.where((s) => s['aktif'] == true).toList();
        // v1.97.2: yang dilaporkan FO (pembayaran diterima, menunggu persetujuan)
        final dilapor = belumSemua.where((s) => teks(s['lapor']).isNotEmpty).toList();
        if (widget.dariNotif && !_praPilih) {
          _praPilih = true;
          if (boleh) _pilih.addAll(dilapor.map((s) => teks(s['id'])));
        }
        final belum = _hanyaLapor ? dilapor : belumSemua;
        final tampil = _aktif ? sudah : belum;
        final idBelum = belum.map((s) => teks(s['id'])).toSet();
        final terpilih = belum.where((s) => _pilih.contains(teks(s['id']))).toList();
        final massal = !_aktif && belum.isNotEmpty;
        final semuaDipilih = massal && idBelum.every(_pilih.contains);
        return ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 32), children: [
            Card(
              color: cs.primaryContainer,
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Text(
                    'QR kartu siswa terkunci sampai biaya aktivasi ${rp(d['biaya'])} dibayar. Siswa bisa membayar lewat VA di menu Tagihan Saya '
                    '(QR aktif otomatis setelah lunas), atau tunai di bagian akademik.\n\n'
                    '${boleh ? 'Centang siswa yang uang tunainya sudah diterima, lalu ketuk "Aktifkan terpilih" (atau ketuk nama siswa untuk mengaktifkan satu per satu). Pembayaran otomatis tercatat ke Arus Keuangan.' : 'Setelah menerima uang tunai, centang siswanya lalu ketuk "Laporkan terpilih" (atau "Lapor bayar" per siswa). Admin / Kepala Sekolah menerima satu notifikasi untuk mengaktifkan semuanya.'}'),
              ),
            ),
            const SizedBox(height: 8),
            DropdownButtonFormField<String>(
              isExpanded: true,
              initialValue: _rombel,
              decoration: const InputDecoration(labelText: 'Rombel', isDense: true),
              items: [
                const DropdownMenuItem(value: '', child: Text('Semua rombel')),
                for (final e in (rombel.entries.toList()..sort((a, b) => a.value.compareTo(b.value)))) DropdownMenuItem(value: e.key, child: Text(e.value)),
              ],
              onChanged: (v) => setState(() => _rombel = v ?? ''),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _cari,
              decoration: const InputDecoration(prefixIcon: Icon(Icons.search_rounded), hintText: 'Cari nama siswa', isDense: true),
              onChanged: (v) => setState(() => _saring = v.trim()),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: SegmentedButton<bool>(
                showSelectedIcon: false,
                segments: [
                  ButtonSegment(value: false, label: Text('Belum aktif (${belumSemua.length})'), icon: const Icon(Icons.lock_outline_rounded, size: 18)),
                  ButtonSegment(value: true, label: Text('Aktif (${sudah.length})'), icon: const Icon(Icons.qr_code_2_rounded, size: 18)),
                ],
                selected: {_aktif},
                onSelectionChanged: (v) => setState(() => _aktif = v.first),
              ),
            ),
            // v1.97.2: menunggu persetujuan (dilaporkan FO)
            if (!_aktif && (dilapor.isNotEmpty || _hanyaLapor))
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
                  FilterChip(
                    selected: _hanyaLapor,
                    avatar: const Icon(Icons.pending_actions_rounded, size: 18),
                    label: Text('Dilaporkan FO, menunggu persetujuan (${dilapor.length})'),
                    onSelected: (v) => setState(() => _hanyaLapor = v),
                  ),
                  if (boleh && dilapor.isNotEmpty && !dilapor.every((s) => _pilih.contains(teks(s['id']))))
                    TextButton.icon(
                      onPressed: () => setState(() => _pilih.addAll(dilapor.map((s) => teks(s['id'])))),
                      icon: const Icon(Icons.playlist_add_check_rounded),
                      label: const Text('Pilih semua yang dilaporkan'),
                    ),
                ]),
              ),
            // v1.97.2: aktivasi / lapor massal
            if (massal)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
                  OutlinedButton.icon(
                    onPressed: () => setState(() {
                      if (semuaDipilih) {
                        _pilih.removeAll(idBelum);
                      } else {
                        _pilih.addAll(idBelum);
                      }
                    }),
                    icon: Icon(semuaDipilih ? Icons.deselect : Icons.select_all_rounded),
                    label: Text(semuaDipilih ? 'Batal pilih semua' : 'Pilih semua (${belum.length})'),
                  ),
                  if (boleh)
                    FilledButton.icon(
                      onPressed: terpilih.isEmpty ? null : () => _aktifkanTerpilih(terpilih),
                      icon: const Icon(Icons.qr_code_2_rounded),
                      label: Text('Aktifkan terpilih (${terpilih.length})'),
                    )
                  else
                    FilledButton.icon(
                      onPressed: terpilih.isEmpty ? null : () => _laporTerpilih(terpilih),
                      icon: const Icon(Icons.send_rounded),
                      label: Text('Laporkan terpilih (${terpilih.length})'),
                    ),
                ]),
              ),
            if (tampil.isEmpty) Kosong(pesan: _aktif ? 'Belum ada QR yang aktif.' : (_hanyaLapor ? 'Tidak ada laporan pembayaran yang menunggu.' : 'Semua QR siswa sudah aktif.'), ikon: Icons.qr_code_2_rounded),
            if (tampil.isNotEmpty)
              Card(
                child: Column(children: [
                  for (final s in tampil) _baris(context, s, boleh),
                ]),
              ),
          ]);
      },
    );
  }

  Widget _baris(BuildContext context, Map<String, dynamic> s, bool boleh) {
    final cs = Theme.of(context).colorScheme;
    final aktif = s['aktif'] == true;
    final sisa = (s['sisa'] is num ? s['sisa'] as num : num.tryParse('${s['sisa']}') ?? 0);
    final ket = <String>[
      teks(s['rombel']),
      if (aktif) 'Aktif${teks(s['cara']).isEmpty ? '' : ' (${teks(s['cara'])})'}${teks(s['oleh']).isEmpty ? '' : ' · ${teks(s['oleh'])}'}',
      if (!aktif) sisa <= 0 ? 'Tagihan lunas' : 'Belum bayar ${rp(sisa)}',
    ].join(' · ');
    final lapor = !aktif && teks(s['lapor']).isNotEmpty;
    return ListTile(
      leading: !aktif
          ? Checkbox(
              value: _pilih.contains(teks(s['id'])),
              onChanged: (v) => setState(() {
                if (v == true) {
                  _pilih.add(teks(s['id']));
                } else {
                  _pilih.remove(teks(s['id']));
                }
              }),
            )
          : boleh
          ? Checkbox(value: aktif, onChanged: (v) => _atur(s, v == true))
          : Icon(aktif ? Icons.qr_code_2_rounded : Icons.lock_outline_rounded, color: aktif ? cs.primary : cs.onSurfaceVariant),
      title: Text(teks(s['nama'])),
      subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(ket),
        if (lapor)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Lencana('Dilaporkan ${teks(s['laporOleh'])} · ${teks(s['laporPada']).split(' ').first}', warna: cs.tertiary),
          ),
      ]),
      trailing: !boleh && !aktif && !lapor ? TextButton(onPressed: () => _lapor(s), child: const Text('Lapor bayar')) : null,
      onTap: boleh ? () => _atur(s, !aktif) : null,
    );
  }
}
