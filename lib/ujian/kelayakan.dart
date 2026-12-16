import 'package:flutter/material.dart';

import '../absensi/umum.dart';
import '../api.dart';
import '../honor/honor.dart' show rp;
import '../penanda.dart';
import '../session.dart';
import '../siswa/sesi_siswa.dart';
import '../widgets.dart';
import 'dispensasi_langsung.dart';
import 'laporan_kelayakan.dart';

/// v1.70.0: Analisa Kelayakan Ujian (UTS, UAS, dan UPK untuk kelas akhir).
/// Akademik: ketuntasan sesi & absensi (online + 10% x tatap muka) minimal sesuai syarat; keuangan: tagihan jatuh tempo lunas.
/// Permohonan: siswa (tombol saat Belum layak) / form orang tua oleh petugas -> rekomendasi bagian -> keputusan KS.

String? get _t => Sesi.instance.token;

Color warnaKelayakan(BuildContext c, String s) => switch (s) {
      'Layak' => Colors.green,
      'Layak dengan catatan' => const Color(0xFFE9A23B),
      'Belum layak' => Theme.of(c).colorScheme.error,
      _ => Theme.of(c).colorScheme.outline,
    };

String _pct(dynamic v) => v == null ? '–' : '${v is num ? (v == v.roundToDouble() ? v.round() : v) : v}%';

// ───────────────────────── tampilan bersama ─────────────────────────

/// Kartu satu jenis ujian (UTS / UAS / UPK) untuk satu siswa.
class KartuKelayakan extends StatelessWidget {
  const KartuKelayakan({super.key, required this.u, this.keu, this.syarat = 80, this.rinci = false, this.aksi = const []});
  final Map<String, dynamic> u;
  final Map<String, dynamic>? keu;
  final num syarat;
  final bool rinci;
  final List<Widget> aksi;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final st = teks(u['status']);
    final mapel = daftar(u['mapel']).map(peta).toList();
    final upk = teks(u['ujian']) == 'UPK';
    final aktif = peta(u['aktif']);
    final terakhir = peta(u['terakhir']);
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Text(upk ? 'UPK (kelas akhir)' : teks(u['ujian']), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
            const Spacer(),
            Lencana(st, warna: warnaKelayakan(context, st)),
          ]),
          if (upk) Text('Hanya menilai keuangan.', style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant)),
          for (final c in daftar(u['catatan']))
            Padding(padding: const EdgeInsets.only(top: 4), child: Text('Catatan · ${teks(c)}', style: const TextStyle(fontSize: 12.5, fontStyle: FontStyle.italic))),
          if (mapel.isNotEmpty) ...[
            const SizedBox(height: 8),
            for (final m in mapel) _BarisMapel(m: m, syarat: syarat, rinci: rinci),
          ],
          if (keu != null) ...[
            const Divider(height: 18),
            Row(children: [
              Icon(keu!['ok'] == true ? Icons.check_circle_rounded : Icons.error_outline_rounded, size: 18, color: keu!['ok'] == true ? Colors.green : cs.error),
              const SizedBox(width: 6),
              Expanded(child: Text(keu!['ok'] == true ? 'Tagihan jatuh tempo lunas' : 'Sisa tagihan ${rp(keu!['sisa'])}', style: const TextStyle(fontWeight: FontWeight.w600))),
              if (u['izinKeu'] == true && keu!['ok'] != true) const Text('(izin KS)', style: TextStyle(fontSize: 12)),
            ]),
            if (rinci)
              for (final tg in daftar(keu!['tagihan']).map(peta))
                Padding(
                  padding: const EdgeInsets.only(left: 24, top: 2),
                  child: Text('${teks(tg['nama'])} · sisa ${rp(tg['sisa'])}${teks(tg['jatuhTempo']).isEmpty ? '' : ' · jatuh tempo ${tglIndo(teks(tg['jatuhTempo']))}'}',
                      style: const TextStyle(fontSize: 12.5)),
                ),
          ],
          if (aktif.isNotEmpty) _InfoAju(x: aktif, judul: 'Permohonan sedang diproses'),
          if (aktif.isEmpty && terakhir.isNotEmpty && teks(terakhir['status']) != 'Disetujui') _InfoAju(x: terakhir, judul: 'Permohonan terakhir'),
          // v1.80.0: permohonan hanya 1x; dibuka kembali hanya oleh Admin
          if (aktif.isEmpty && st == 'Belum layak' && u['sudahAju'] == true)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text('Permohonan ${teks(u['ujian'])} sudah pernah diajukan. Permohonan hanya bisa diajukan 1 kali; hubungi admin bila perlu mengajukan kembali.',
                  style: TextStyle(fontSize: 12.5, color: cs.error)),
            ),
          if (teks(terakhir['bukaUlang']).isNotEmpty && u['bolehAju'] == true)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text('Dibuka kembali oleh admin: ${teks(terakhir['bukaUlang'])}', style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant)),
            ),
          if (aksi.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 8), child: Wrap(spacing: 8, runSpacing: 6, children: aksi)),
        ]),
      ),
    );
  }
}

class _BarisMapel extends StatelessWidget {
  const _BarisMapel({required this.m, required this.syarat, required this.rinci});
  final Map<String, dynamic> m;
  final num syarat;
  final bool rinci;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final t = peta(m['tuntas']), a = peta(m['absen']), on = peta(a['online']), tm = peta(a['tatapMuka']);
    final ok = m['ok'] == true;
    final kurang = daftar(t['kurang']).map(peta).toList();
    Widget nilai(String label, dynamic v, bool baik) =>
        Text('$label ${_pct(v)}', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: v == null ? cs.onSurfaceVariant : (baik ? Colors.green.shade700 : cs.error)));
    final isi = Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(ok ? Icons.check_circle_outline_rounded : Icons.cancel_outlined, size: 18, color: ok ? Colors.green : cs.error),
        const SizedBox(width: 6),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(teks(m['nama']), style: const TextStyle(fontWeight: FontWeight.w600)),
            Wrap(spacing: 12, children: [
              nilai('Tuntas', t['persen'], m['okTuntas'] == true),
              nilai('Absensi', a['persen'], m['okAbsen'] == true),
            ]),
            if (rinci)
              Text(
                  'Sesi ${angka(t['done'])}/${angka(t['total'])} item · online ${angka(on['hadir'])}/${angka(on['total'])}'
                  '${angka(tm['total']) > 0 ? ' · tatap muka ${angka(tm['hadir'])}/${angka(tm['total'])} (+${_pct(tm['persen'] is num ? (tm['persen'] as num) / 10 : null)})' : ''}',
                  style: TextStyle(fontSize: 11.5, color: cs.onSurfaceVariant)),
          ]),
        ),
      ]),
    );
    if (!rinci || kurang.isEmpty) return isi;
    return Theme(
      data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
      child: ExpansionTile(
        tilePadding: EdgeInsets.zero,
        childrenPadding: const EdgeInsets.only(left: 24, bottom: 6),
        title: isi,
        subtitle: Text('${kurang.length} item belum dikerjakan · ketuk untuk melihat', style: TextStyle(fontSize: 11.5, color: cs.error)),
        children: [
          for (final k in kurang)
            Align(
              alignment: Alignment.centerLeft,
              child: Text('Sesi ${angka(k['sesi'])} · ${teks(k['jenis']) == 'Materi' ? 'baca' : (teks(k['jenis']) == 'Diskusi' ? 'tanggapi diskusi' : 'kerjakan')}: ${teks(k['judul'])}',
                  style: const TextStyle(fontSize: 12.5)),
            ),
        ],
      ),
    );
  }
}

class _InfoAju extends StatelessWidget {
  const _InfoAju({required this.x, required this.judul});
  final Map<String, dynamic> x;
  final String judul;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final baris = <String>[
      '${teks(x['jenis'])} · ${teks(x['status'])} · ${teks(x['waktu']).split(' ').first}${teks(x['sumber']).isEmpty ? '' : ' · ${teks(x['sumber'])}'}',
      if (teks(x['alasan']).isNotEmpty) 'Alasan: ${teks(x['alasan'])}',
      if (teks(x['janjiTanggal']).isNotEmpty) 'Janji bayar ${rp(x['janjiNominal'])} sampai ${tglIndo(teks(x['janjiTanggal']))}',
      if (teks(x['pernyataan']).isNotEmpty) 'Pernyataan orang tua: ${teks(x['pernyataan'])}',
      if (teks(x['rekAkademik']).isNotEmpty) 'Akademik: ${teks(x['rekAkademik'])} – ${teks(x['rekAkademikCatatan'])} (${teks(x['rekAkademikOleh'])})',
      if (teks(x['rekKeuangan']).isNotEmpty) 'Keuangan: ${teks(x['rekKeuangan'])} – ${teks(x['rekKeuanganCatatan'])} (${teks(x['rekKeuanganOleh'])})',
      if (teks(x['ksCatatan']).isNotEmpty) 'Kepala Sekolah: ${teks(x['ksCatatan'])} (${teks(x['ksOleh'])})',
      if (teks(x['panggilan']).isNotEmpty) 'Panggilan:\n${teks(x['panggilan'])}',
      if (teks(x['catatanSistem']).isNotEmpty) teks(x['catatanSistem']),
      if (teks(x['nilaiDibuka']).isNotEmpty) 'Nilai dibuka: ${teks(x['nilaiDibuka'])}',
    ];
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(color: cs.surfaceContainerHighest.withValues(alpha: 0.6), borderRadius: BorderRadius.circular(10)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(judul, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5)),
        for (final b in baris) Padding(padding: const EdgeInsets.only(top: 2), child: Text(b, style: const TextStyle(fontSize: 12.5))),
      ]),
    );
  }
}

Future<String?> _isiTeks(BuildContext context, String judul, {String label = 'Catatan', String awal = '', String? keterangan, int minimal = 5}) async {
  final ctl = TextEditingController(text: awal);
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text(judul),
      content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (keterangan != null) Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(keterangan, style: const TextStyle(fontSize: 13))),
        TextField(controller: ctl, minLines: 2, maxLines: 5, maxLength: 450, decoration: InputDecoration(labelText: label)),
      ]),
      actions: [TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Batal')), FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Kirim'))],
    ),
  );
  final v = ctl.text.trim();
  ctl.dispose();
  if (ok != true) return null;
  if (v.length < minimal) {
    if (context.mounted) kabar(context, '$label minimal $minimal huruf.', galat: true);
    return null;
  }
  return v;
}

/// Dialog setuju / tidak + catatan. Hasil: (setuju, catatan) atau null.
Future<(bool, String)?> _pilihPutusan(BuildContext context, String judul, {String ya = 'Rekomendasikan', String tidak = 'Tidak direkomendasikan', String? keterangan}) async {
  final ctl = TextEditingController();
  final r = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text(judul),
      content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (keterangan != null) Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(keterangan, style: const TextStyle(fontSize: 13))),
        TextField(controller: ctl, minLines: 2, maxLines: 5, maxLength: 400, decoration: const InputDecoration(labelText: 'Catatan')),
      ]),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c), child: const Text('Batal')),
        OutlinedButton(onPressed: () => Navigator.pop(c, false), child: Text(tidak)),
        FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(ya)),
      ],
    ),
  );
  final v = ctl.text.trim();
  ctl.dispose();
  if (r == null) return null;
  if (v.length < 5) {
    if (context.mounted) kabar(context, 'Isi catatan minimal 5 huruf.', galat: true);
    return null;
  }
  return (r, v);
}

Future<({String tanggal, int nominal})?> _isiJanji(BuildContext context, num sisa, {String judul = 'Janji bayar'}) async {
  final nom = TextEditingController();
  var tgl = '';
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, atur) => AlertDialog(
        title: Text(judul),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Sisa tagihan jatuh tempo ${rp(sisa)}. Tentukan kapan dan berapa yang akan dibayar.', style: const TextStyle(fontSize: 13)),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: () async {
              final n = DateTime.now();
              final p = await showDatePicker(context: c, firstDate: n, lastDate: DateTime(n.year + 1), initialDate: n);
              if (p != null) atur(() => tgl = tglIso(p));
            },
            icon: const Icon(Icons.event_rounded),
            label: Text(tgl.isEmpty ? 'Pilih tanggal bayar' : tglIndo(tgl)),
          ),
          const SizedBox(height: 8),
          TextField(controller: nom, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Nominal yang akan dibayar', prefixText: 'Rp ')),
        ]),
        actions: [TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Batal')), FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Lanjut'))],
      ),
    ),
  );
  final n = int.tryParse(nom.text.replaceAll(RegExp(r'[^0-9]'), '')) ?? 0;
  nom.dispose();
  if (ok != true) return null;
  if (tgl.isEmpty || n <= 0) {
    if (context.mounted) kabar(context, 'Isi tanggal dan nominal janji bayar.', galat: true);
    return null;
  }
  return (tanggal: tgl, nominal: n);
}

// ───────────────────────── petugas ─────────────────────────

class KelayakanScreen extends StatefulWidget {
  const KelayakanScreen({super.key});

  @override
  State<KelayakanScreen> createState() => _KelayakanScreenState();
}

class _KelayakanScreenState extends State<KelayakanScreen> {
  String _rombel = '';
  String _ujian = ''; // v1.93.0: '' = bawaan server (semester aktif)
  String _tab = 'siswa';
  bool _hanyaBelum = false;
  int _v = 0;

  @override
  Widget build(BuildContext context) {
    return Muatan<Map<String, dynamic>>(
      key: ValueKey('$_v|$_rombel|$_ujian'),
      muat: () async => peta(await Api.instance(
          'waStafKelayakanDaftar',
          [
            _t,
            {'idRombel': _rombel, 'ujian': _ujian}
          ],
          const Duration(minutes: 3))),
      bangun: (context, d, segarkan) {
        final cs = Theme.of(context).colorScheme;
        final pr = peta(d['peran']);
        final rombel = daftar(d['rombel']).map(peta).toList();
        final idR = teks(d['idRombel']);
        final siswa = daftar(d['siswa']).map(peta).toList();
        bool belum(Map<String, dynamic> s) => peta(s['ujian']).values.any((u) => teks(peta(u)['status']) == 'Belum layak');
        final tampil = _hanyaBelum ? siswa.where(belum).toList() : siswa;
        final bolehAju = pr['keu'] == true || pr['aka'] == true; // v1.94.0: koordinator unit & pengampu merekomendasikan
        final kodeUjian = teks(d['ujian']);
        final pilihan = daftar(d['pilihan']).map(peta).where((o) => pr['keu'] == true || teks(o['kode']) != 'UPK').toList();
        return ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 32), children: [
          Card(
            color: cs.primaryContainer,
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Text('${teks(d['ujianLabel'])} · periode ${teks(d['periode'])}. ${teks(d['rentang'])}\n'
                  'Syarat: ketuntasan sesi & absensi minimal ${_pct(d['syarat'])} (absensi = online + ${_pct(d['tambahTm'])} × persen tatap muka)'
                  '${pr['keu'] == true ? '; keuangan: tagihan jatuh tempo lunas.' : '.'}'
                  '${d['periodeAktif'] == false ? '\nSemester ini bukan semester berjalan: hanya analisa, tanpa permohonan.' : ''}'
                  '${pr['tutor'] == true ? '\nSebagai acuan pembinaan (tanpa keuangan).' : ''}'),
            ),
          ),
          if (bolehAju)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: SegmentedButton<String>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(value: 'siswa', label: Text('Analisa siswa'), icon: Icon(Icons.fact_check_outlined)),
                  ButtonSegment(value: 'aju', label: Text('Permohonan'), icon: Icon(Icons.inbox_outlined)),
                ],
                selected: {_tab},
                onSelectionChanged: (v) => setState(() => _tab = v.first),
              ),
            ),
          if (_tab == 'aju' && bolehAju)
            _AntreanPermohonan(onBerubah: () => setState(() => _v++))
          else ...[
            Row(children: [
              Expanded(
                child: DropdownButtonFormField<String>(
                  key: ValueKey('uj$kodeUjian'),
                  isExpanded: true,
                  initialValue: pilihan.any((o) => teks(o['kode']) == kodeUjian) ? kodeUjian : null,
                  decoration: const InputDecoration(labelText: 'Jenis ujian', isDense: true),
                  items: [for (final o in pilihan) DropdownMenuItem(value: teks(o['kode']), child: Text(teks(o['label'])))],
                  onChanged: (v) => setState(() {
                    _ujian = v ?? '';
                    _rombel = '';
                  }),
                ),
              ),
              const SizedBox(width: 8),
              FilledButton.tonalIcon(
                onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => LaporanKelayakanScreen(ujian: kodeUjian))),
                icon: const Icon(Icons.table_chart_outlined, size: 18),
                label: const Text('Laporan'),
              ),
            ]),
            const SizedBox(height: 10),
            DropdownButtonFormField<String>(
              key: ValueKey('rb$idR'),
              isExpanded: true,
              initialValue: rombel.any((r) => teks(r['id']) == idR) ? idR : null,
              decoration: const InputDecoration(labelText: 'Rombel', isDense: true),
              items: [
                for (final r in rombel)
                  DropdownMenuItem(value: teks(r['id']), child: Text('${teks(r['nama'])} (${angka(r['jumlah'])})${r['akhir'] == true ? ' · kelas akhir' : ''}', overflow: TextOverflow.ellipsis)),
              ],
              onChanged: (v) => setState(() => _rombel = v ?? ''),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              value: _hanyaBelum,
              onChanged: (v) => setState(() => _hanyaBelum = v),
              title: Text('Hanya yang belum layak (${siswa.where(belum).length} dari ${siswa.length})'),
            ),
            if (bolehDispensasiLangsung() && d['periodeAktif'] != false && siswa.any(belum))
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: OutlinedButton.icon(
                  onPressed: () async {
                    final daftarBelum = [
                      for (final s in siswa)
                        for (final u in peta(s['ujian']).values.map(peta).where((u) => teks(u['status']) == 'Belum layak'))
                          {
                            'id': teks(s['id']),
                            'nama': teks(s['nama']),
                            'rombel': teks(s['rombel']),
                            'akademik': u['akaOk'] != true && u['izinAka'] != true,
                            'keuangan': u['keuOk'] != true && u['izinKeu'] != true
                          },
                    ];
                    if (await dispensasiLangsung(context, ujian: kodeUjian, label: teks(d['ujianLabel']), siswa: daftarBelum) && mounted) setState(() => _v++);
                  },
                  icon: const Icon(Icons.verified_user_outlined, size: 18),
                  label: Text('Dispensasi langsung (${siswa.where(belum).length} belum layak)'),
                ),
              ),
            if (Sesi.instance.isAdmin && d['periodeAktif'] != false && (kodeUjian.startsWith('UTS') || kodeUjian.startsWith('UAS')))
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: OutlinedButton.icon(
                  onPressed: () async {
                    final ok = await Navigator.of(context).push<bool>(MaterialPageRoute(
                        builder: (_) => _TugasTambahanMassalScreen(
                            ujian: kodeUjian.substring(0, 3),
                            label: teks(d['ujianLabel']),
                            idRombel: idR,
                            namaRombel: teks(rombel.firstWhere((r) => teks(r['id']) == idR, orElse: () => const {})['nama']))));
                    if (ok == true && mounted) setState(() => _v++);
                  },
                  icon: const Icon(Icons.assignment_turned_in_outlined, size: 18),
                  label: const Text('Tugas tambahan selesai (massal)'),
                ),
              ),
            if (tampil.isEmpty) const Kosong(pesan: 'Tidak ada siswa di sini.', ikon: Icons.fact_check_outlined),
            for (final s in tampil)
              Card(
                child: ListTile(
                  title: Text(teks(s['nama']), style: const TextStyle(fontWeight: FontWeight.w700)),
                  subtitle: Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Wrap(spacing: 6, runSpacing: 4, children: [
                      for (final e in peta(s['ujian']).entries)
                        Lencana('${teks(d['ujianLabel'], e.key)}: ${teks(peta(e.value)['status'])}', warna: warnaKelayakan(context, teks(peta(e.value)['status']))),
                    ]),
                  ),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () async {
                    await Navigator.of(context)
                        .push(MaterialPageRoute(builder: (_) => KelayakanSiswaStafScreen(idWb: teks(s['id']), nama: teks(s['nama']), peran: pr, pernyataan: teks(d['pernyataan']), ujian: kodeUjian)));
                    if (mounted) setState(() => _v++);
                  },
                ),
              ),
          ],
        ]);
      },
    );
  }
}

/// v1.153.5: "Tugas tambahan selesai" massal (Admin) - semua siswa yang kriteria akademiknya belum terpenuhi.
/// Kekurangan per siswa diambil dari kriteria Analisa Kelayakan (sama seperti versi per siswa); Admin bisa membatalkan centang.
class _TugasTambahanMassalScreen extends StatefulWidget {
  const _TugasTambahanMassalScreen({required this.ujian, required this.label, required this.idRombel, required this.namaRombel});
  final String ujian, label, idRombel, namaRombel;

  @override
  State<_TugasTambahanMassalScreen> createState() => _TugasTambahanMassalScreenState();
}

class _TugasTambahanMassalScreenState extends State<_TugasTambahanMassalScreen> {
  bool _semuaRombel = true;
  bool _muat = true;
  String? _galat;
  Map<String, dynamic> _d = const {};
  final Set<String> _pilih = {};

  @override
  void initState() {
    super.initState();
    _ambil();
  }

  Future<void> _ambil() async {
    setState(() {
      _muat = true;
      _galat = null;
    });
    try {
      final d = peta(await Api.instance(
          'waStafKelayakanTugasTambahanMassal',
          [
            _t,
            {'ujian': widget.ujian, 'pratinjau': true, if (!_semuaRombel) 'idRombel': widget.idRombel}
          ],
          const Duration(minutes: 5)));
      if (!mounted) return;
      setState(() {
        _d = d;
        _pilih
          ..clear()
          ..addAll(daftar(d['siswa']).map((x) => teks(peta(x)['id'])));
        _muat = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _galat = e is ApiException ? e.pesan : '$e';
        _muat = false;
      });
    }
  }

  Future<void> _catat() async {
    final siswa = daftar(_d['siswa']).map(peta).where((x) => _pilih.contains(teks(x['id']))).toList();
    if (siswa.isEmpty) return;
    final c = await _isiTeks(context, 'Tugas tambahan selesai · ${widget.ujian}',
        label: 'Keterangan tugas tambahan',
        keterangan: '${siswa.length} siswa akan dicatat. Pada setiap mapel yang belum memenuhi syarat: absensi terlewat dicatat Hadir, '
            'materi dibaca, diskusi tuntas tanpa nilai. Kuis sesi tidak diisi. Semua ditandai "Diselesaikan Admin: Tugas tambahan" dan tercatat di riwayat.');
    if (c == null || !mounted) return;
    final maks = angka(_d['maks']) > 0 ? angka(_d['maks']).toInt() : 40;
    final ids = siswa.map((x) => teks(x['id'])).toList();
    final h = await jalankan(context, () async {
      var n = 0, abs = 0, mat = 0, dis = 0;
      for (var i = 0; i < ids.length; i += maks) {
        final r = peta(await Api.instance(
            'waStafKelayakanTugasTambahanMassal',
            [
              _t,
              {'ujian': widget.ujian, 'idWbs': ids.sublist(i, i + maks > ids.length ? ids.length : i + maks), 'catatan': c}
            ],
            const Duration(minutes: 6)));
        final t = peta(r['total']);
        n += daftar(r['siswa']).length;
        abs += angka(t['absensi']).toInt();
        mat += angka(t['materi']).toInt();
        dis += angka(t['diskusi']).toInt();
      }
      return (n, abs, mat, dis);
    }, teksProses: 'Mencatat ${ids.length} siswa...');
    if (!h.ok || !mounted) return;
    final (n, abs, mat, dis) = h.data as (int, int, int, int);
    kabar(context, 'Tercatat untuk $n siswa: absensi $abs, materi $mat, diskusi $dis.');
    Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final siswa = daftar(_d['siswa']).map(peta).toList();
    final kuis = daftar(_d['hanyaKuis']).map(peta).toList();
    final semua = siswa.isNotEmpty && _pilih.length == siswa.length;
    String rinci(Map<String, dynamic> x) => [
          if (angka(x['absensi']) > 0) 'absensi ${x['absensi']}',
          if (angka(x['materi']) > 0) 'materi ${x['materi']}',
          if (angka(x['diskusi']) > 0) 'diskusi ${x['diskusi']}',
          if (angka(x['kuis']) > 0) 'kuis ${x['kuis']} (dikerjakan siswa)',
        ].join(', ');
    return Scaffold(
      appBar: AppBar(title: Text('Tugas tambahan · ${widget.ujian}')),
      bottomNavigationBar: siswa.isEmpty
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                child: FilledButton.icon(
                  onPressed: _pilih.isEmpty ? null : _catat,
                  icon: const Icon(Icons.assignment_turned_in_outlined),
                  label: Text('Catat ${_pilih.length} siswa'),
                ),
              ),
            ),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 24), children: [
        Card(
          color: cs.primaryContainer,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Text('${widget.label}: siswa yang kriteria akademiknya belum terpenuhi. Kekurangan diambil dari Analisa Kelayakan, '
                'hanya mapel yang kurang dan sesi sampai batas ${widget.ujian}. Hilangkan centang siswa yang belum menyelesaikan tugas tambahan.'),
          ),
        ),
        if (widget.idRombel.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: SegmentedButton<bool>(
              showSelectedIcon: false,
              segments: [
                const ButtonSegment(value: true, label: Text('Semua rombel')),
                ButtonSegment(value: false, label: Text(widget.namaRombel.isEmpty ? 'Rombel ini' : widget.namaRombel, overflow: TextOverflow.ellipsis)),
              ],
              selected: {_semuaRombel},
              onSelectionChanged: _muat
                  ? null
                  : (v) {
                      _semuaRombel = v.first;
                      _ambil();
                    },
            ),
          ),
        if (_muat)
          const Padding(padding: EdgeInsets.all(32), child: Center(child: CircularProgressIndicator()))
        else if (_galat != null)
          Kosong(pesan: _galat!, ikon: Icons.error_outline)
        else ...[
          if (siswa.isEmpty) const Kosong(pesan: 'Tidak ada siswa yang perlu dilengkapi.', ikon: Icons.fact_check_outlined),
          if (siswa.isNotEmpty)
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              value: semua,
              onChanged: (v) => setState(() {
                _pilih.clear();
                if (v == true) _pilih.addAll(siswa.map((x) => teks(x['id'])));
              }),
              title: Text('Pilih semua (${_pilih.length} dari ${siswa.length})', style: const TextStyle(fontWeight: FontWeight.w700)),
            ),
          for (final x in siswa)
            Card(
              child: CheckboxListTile(
                value: _pilih.contains(teks(x['id'])),
                onChanged: (v) => setState(() => v == true ? _pilih.add(teks(x['id'])) : _pilih.remove(teks(x['id']))),
                title: Text(teks(x['nama']), style: const TextStyle(fontWeight: FontWeight.w700)),
                subtitle: Text('${teks(x['rombel'])} · ${teks(x['mapel'])}\n${rinci(x)}', style: const TextStyle(fontSize: 12.5)),
                isThreeLine: true,
              ),
            ),
          if (kuis.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text('Hanya tersisa kuis sesi (${kuis.length} siswa, tidak bisa dilengkapi otomatis):', style: const TextStyle(fontWeight: FontWeight.w700)),
            for (final x in kuis) Text('• ${teks(x['nama'])} · ${teks(x['rombel'])}: ${x['kuis']} kuis', style: const TextStyle(fontSize: 12.5)),
          ],
        ],
      ]),
    );
  }
}

/// Rincian satu siswa untuk petugas + tindakan (panggil, form orang tua).
class KelayakanSiswaStafScreen extends StatefulWidget {
  const KelayakanSiswaStafScreen({super.key, required this.idWb, required this.nama, required this.peran, this.pernyataan = '', this.ujian = ''});
  final String idWb;
  final String ujian; // v1.93.0: kode pilihan ujian (UTS1/UAS1/UTS2/UAS2/UPK); '' = semester aktif, semua ujian
  final String nama;
  final Map<String, dynamic> peran;
  final String pernyataan;

  @override
  State<KelayakanSiswaStafScreen> createState() => _KelayakanSiswaStafScreenState();
}

class _KelayakanSiswaStafScreenState extends State<KelayakanSiswaStafScreen> {
  int _v = 0;

  Future<void> _panggil() async {
    final p = await _isiTeks(context, 'Panggil ${widget.nama}',
        label: 'Isi panggilan', minimal: 10, keterangan: 'Siswa menerima notifikasi berisi pesan ini, mis. waktu dan tempat menghadap untuk klarifikasi.');
    if (p == null || !mounted) return;
    final h = await jalankan(
        context,
        () => Api.instance('waStafKelayakanPanggil', [
              _t,
              {'idWb': widget.idWb, 'pesan': p}
            ]));
    if (h.ok && mounted) kabar(context, 'Panggilan terkirim ke ${widget.nama}.');
  }

  // v1.153.4: tugas tambahan selesai (Admin) - kekurangan akademik diambil dari kriteria analisa kelayakan
  Future<void> _tugasTambahan(String ujian) async {
    final p = await jalankan(
        context,
        () => Api.instance(
            'waStafKelayakanTugasTambahan',
            [
              _t,
              {'idWb': widget.idWb, 'ujian': ujian, 'pratinjau': true}
            ],
            const Duration(minutes: 2)),
        teksProses: 'Membaca kekurangan...');
    if (!p.ok || !mounted) return;
    final d = peta(p.data), tot = peta(d['total']);
    final mapel = daftar(d['mapel']).map(peta).toList();
    if (angka(tot['absensi']) + angka(tot['materi']) + angka(tot['diskusi']) == 0) {
      kabar(
          context,
          d['akaOk'] == true
              ? 'Kriteria akademik $ujian sudah terpenuhi.'
              : 'Tidak ada absensi / materi / diskusi yang dapat dilengkapi.${angka(tot['kuis']) > 0 ? ' Sisa ${tot['kuis']} kuis sesi harus dikerjakan siswa.' : ''}');
      return;
    }
    final rinci = mapel
        .map((m) => '• ${teks(m['mapel'])}: '
            '${[
              if (angka(m['absensi']) > 0) 'absensi ${m['absensi']} sesi (${teks(m['sesiAbsensi'])})',
              if (angka(m['materi']) > 0) 'materi ${m['materi']}',
              if (angka(m['diskusi']) > 0) 'diskusi ${m['diskusi']}',
              if (angka(m['kuis']) > 0) 'kuis ${m['kuis']} (tidak diisi otomatis)',
            ].join(', ')}')
        .join('\n');
    final c = await _isiTeks(context, 'Tugas tambahan selesai · $ujian',
        label: 'Keterangan tugas tambahan',
        keterangan: 'Diambil dari kriteria Analisa Kelayakan ($ujian), hanya mapel yang belum memenuhi syarat:\n$rinci\n\n'
            'Absensi dicatat Hadir, materi dibaca, diskusi tuntas tanpa nilai. Semua ditandai "Diselesaikan Admin: Tugas tambahan" dan tercatat di riwayat.');
    if (c == null || !mounted) return;
    final h = await jalankan(
        context,
        () => Api.instance(
            'waStafKelayakanTugasTambahan',
            [
              _t,
              {'idWb': widget.idWb, 'ujian': ujian, 'catatan': c}
            ],
            const Duration(minutes: 3)),
        teksProses: 'Mencatat...');
    if (!h.ok || !mounted) return;
    final t = peta(peta(h.data)['total']);
    kabar(context, 'Tercatat: absensi ${t['absensi']}, materi ${t['materi']}, diskusi ${t['diskusi']}.${angka(t['kuis']) > 0 ? ' Sisa ${t['kuis']} kuis sesi.' : ''}');
    setState(() => _v++);
  }

  Future<void> _bukaUlang(String ujian) async {
    final ok = await konfirmasi(context, 'Izinkan ajukan ulang $ujian?', '${widget.nama} akan bisa menekan tombol permohonan $ujian sekali lagi. Siswa diberi tahu lewat notifikasi.');
    if (!ok || !mounted) return;
    final h = await jalankan(
        context,
        () => Api.instance('waStafKelayakanBukaUlang', [
              _t,
              {'idWb': widget.idWb, 'ujian': ujian}
            ]));
    if (h.ok && mounted) {
      kabar(context, 'Tombol permohonan $ujian dibuka kembali untuk ${widget.nama}.');
      setState(() => _v++);
    }
  }

  Future<void> _ortu(String ujian, String bagian, num sisa) async {
    final args = <String, dynamic>{'idWb': widget.idWb, 'ujian': ujian, 'bagian': bagian};
    if (bagian == 'akademik') {
      final p = await _isiTeks(context, 'Pernyataan orang tua',
          label: 'Isi pernyataan',
          awal: widget.pernyataan,
          minimal: 20,
          keterangan: 'Orang tua/wali menghadap koordinator unit / pengampu mapel. Intinya: siap menjaga agar kejadian ini tidak terulang.');
      if (p == null || !mounted) return;
      args['pernyataan'] = p;
    } else {
      final j = await _isiJanji(context, sisa, judul: 'Janji bayar orang tua');
      if (j == null || !mounted) return;
      args['janjiTanggal'] = j.tanggal;
      args['janjiNominal'] = j.nominal;
    }
    if (!mounted) return;
    final r = await _pilihPutusan(context, 'Rekomendasi ${bagian == 'akademik' ? 'akademik' : 'keuangan'} · $ujian', keterangan: 'Permohonan diteruskan ke Kepala Sekolah untuk diputuskan.');
    if (r == null || !mounted) return;
    args['setuju'] = r.$1;
    args['catatan'] = r.$2;
    final h = await jalankan(context, () => Api.instance('waStafKelayakanOrtu', [_t, args]));
    if (h.ok && mounted) {
      kabar(context, 'Form orang tua tersimpan · ${teks(peta(h.data)['status'])}.');
      setState(() => _v++);
    }
  }

  @override
  Widget build(BuildContext context) {
    final pr = widget.peran;
    return Scaffold(
      appBar: AppBar(title: Text(widget.nama), actions: [
        if (pr['panggil'] == true) IconButton(tooltip: 'Panggil siswa', onPressed: _panggil, icon: const Icon(Icons.campaign_outlined)),
      ]),
      body: Muatan<Map<String, dynamic>>(
        key: ValueKey(_v),
        muat: () async => peta(await Api.instance('waStafKelayakanSiswa', [_t, widget.idWb, if (widget.ujian.isNotEmpty) widget.ujian], const Duration(minutes: 2))),
        bangun: (context, d, segarkan) {
          final keu = d['keu'] == null ? null : peta(d['keu']);
          final riwayat = daftar(d['riwayat']).map(peta).toList();
          final aktif = d['periodeAktif'] != false;
          return ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 32), children: [
            Text('${teks(d['rombel'])}${d['akhir'] == true ? ' · kelas akhir' : ''}', style: const TextStyle(fontWeight: FontWeight.w600)),
            if (teks(d['rentang']).isNotEmpty)
              Text('${teks(d['ujianLabel'])} · ${teks(d['rentang'])}${aktif ? '' : ' Bukan semester berjalan: tanpa permohonan.'}', style: const TextStyle(fontSize: 12.5)),
            const SizedBox(height: 6),
            for (final e in peta(d['ujian']).entries)
              Builder(builder: (context) {
                final u = peta(e.value);
                final belum = aktif && teks(u['status']) == 'Belum layak';
                final aka = u['akaOk'] != true && u['izinAka'] != true, kurangKeu = u['keuOk'] != true && u['izinKeu'] != true;
                return KartuKelayakan(u: u, keu: keu, syarat: angka(d['syarat'], 80), rinci: true, aksi: [
                  if (belum && aka && pr['aka'] == true)
                    OutlinedButton.icon(onPressed: () => _ortu(e.key, 'akademik', 0), icon: const Icon(Icons.family_restroom_rounded, size: 18), label: const Text('Orang tua menghadap (akademik)')),
                  if (belum && kurangKeu && pr['keuAksi'] == true)
                    OutlinedButton.icon(
                        onPressed: () => _ortu(e.key, 'keuangan', keu?['sisa'] ?? 0), icon: const Icon(Icons.family_restroom_rounded, size: 18), label: const Text('Orang tua menghadap (keuangan)')),
                  if (belum && bolehDispensasiLangsung())
                    FilledButton.tonalIcon(
                      onPressed: () async {
                        final ok = await dispensasiLangsung(context, ujian: widget.ujian.isNotEmpty ? widget.ujian : e.key, label: e.key, siswa: [
                          {'id': widget.idWb, 'nama': widget.nama, 'rombel': teks(d['rombel']), 'akademik': aka, 'keuangan': kurangKeu}
                        ]);
                        if (ok && mounted) setState(() => _v++);
                      },
                      icon: const Icon(Icons.verified_user_outlined, size: 18),
                      label: const Text('Beri dispensasi langsung'),
                    ),
                  if (aktif && Sesi.instance.isAdmin && (e.key == 'UTS' || e.key == 'UAS') && u['akaOk'] != true)
                    FilledButton.tonalIcon(onPressed: () => _tugasTambahan(e.key), icon: const Icon(Icons.assignment_turned_in_outlined, size: 18), label: const Text('Tugas tambahan selesai')),
                  if (aktif && Sesi.instance.isAdmin && u['sudahAju'] == true && peta(u['aktif']).isEmpty)
                    OutlinedButton.icon(onPressed: () => _bukaUlang(e.key), icon: const Icon(Icons.lock_open_rounded, size: 18), label: const Text('Izinkan ajukan ulang')),
                ]);
              }),
            if (riwayat.isNotEmpty) ...[
              const JudulBagian('Riwayat permohonan'),
              for (final x in riwayat) _InfoAju(x: x, judul: '${teks(x['ujian'])} · ${teks(x['id'])}'),
            ],
          ]);
        },
      ),
    );
  }
}

class _AntreanPermohonan extends StatefulWidget {
  const _AntreanPermohonan({required this.onBerubah});
  final VoidCallback onBerubah;

  @override
  State<_AntreanPermohonan> createState() => _AntreanPermohonanState();
}

class _AntreanPermohonanState extends State<_AntreanPermohonan> {
  String _saring = 'aktif'; // aktif | dispensasi | semua
  final Set<String> _pilih = {};
  int _v = 0;

  String _ujianSemua = ''; // '' = semua ujian | UTS | UAS | UPK

  // v1.152.0: saklar buka nilai dispensasi ON/OFF, untuk siswa tertentu atau semua siswa (Admin / Kepala Sekolah).
  // ON: semua nilai tampil walau kelayakan dari semua aspek belum terpenuhi. OFF: kelayakan kembali menentukan.
  // Status kelayakan / dispensasi tidak dihapus.
  // v1.153.3: hitung ulang kelayakan akademik siswa dispensasi dari data terkini & segarkan simpanan nilai siswa
  Future<void> _hitungUlang() async {
    final uj = _ujianSemua == 'UPK' ? '' : _ujianSemua;
    final h = await jalankan(
        context,
        () => Api.instance(
            'waStafKelayakanHitungUlang',
            [
              _t,
              {'ujian': uj}
            ],
            const Duration(minutes: 5)),
        teksProses: 'Menghitung ulang kelayakan...');
    if (!h.ok || !mounted) return;
    final d = peta(h.data);
    final ok = daftar(d['terpenuhi']).map(peta).toList(), kurang = daftar(d['kurang']).map(peta).toList();
    await showDialog<void>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Hasil hitung ulang'),
        content: SizedBox(
          width: 460,
          child: SingleChildScrollView(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
              Text('${angka(d['total'])} dispensasi diperiksa${angka(d['dibuka']) > 0 ? ' · ${angka(d['dibuka'])} dengan saklar buka nilai ON' : ''}.'),
              const SizedBox(height: 10),
              Text('Akademik kini terpenuhi, nilai tampil (${ok.length})', style: TextStyle(fontWeight: FontWeight.w800, color: Colors.green.shade800)),
              if (ok.isEmpty) const Text('-', style: TextStyle(fontSize: 12.5)),
              for (final x in ok) Text('• ${teks(x['nama'])} · ${teks(x['rombel'])} · ${teks(x['ujian'])}', style: const TextStyle(fontSize: 12.5)),
              const SizedBox(height: 10),
              Text('Masih belum terpenuhi (${kurang.length})', style: TextStyle(fontWeight: FontWeight.w800, color: Colors.orange.shade900)),
              if (kurang.isEmpty) const Text('-', style: TextStyle(fontSize: 12.5)),
              for (final x in kurang) Text('• ${teks(x['nama'])} · ${teks(x['ujian'])}: ${teks(x['kurang'])}', style: const TextStyle(fontSize: 12.5)),
              const SizedBox(height: 10),
              const Text('Nilai biaya ujian yang belum lunas tetap mengikuti pelunasan. Tampilan siswa diperbarui dalam beberapa menit.', style: TextStyle(fontSize: 12, fontStyle: FontStyle.italic)),
            ]),
          ),
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('Tutup'))],
      ),
    );
    if (mounted) setState(() => _v++);
  }

  Future<void> _saklarNilai({List<Map<String, dynamic>> xs = const [], bool semua = false, required bool buka}) async {
    if (!semua && xs.isEmpty) return;
    final siapa = semua
        ? 'semua siswa dispensasi${_ujianSemua.isEmpty ? '' : ' $_ujianSemua'}'
        : xs.length == 1
            ? '${teks(xs.first['nama'])} (${teks(xs.first['ujian'])})'
            : '${xs.length} siswa';
    String? c = '';
    if (buka) {
      c = await _isiTeks(context, 'Buka nilai · $siapa',
          label: 'Alasan',
          keterangan: 'Saklar ON: siswa melihat semua nilai ujian yang diikutinya dengan dispensasi, walaupun kelayakan akademik maupun '
              'keuangan belum terpenuhi. Status kelayakan tetap tercatat. Tindakan ini dicatat beserta nama Anda.');
    } else if (!await konfirmasi(context, 'Tutup nilai · $siapa?', 'Saklar OFF: kelayakan kembali menjadi penentu. Nilai ditahan lagi bila kriteria akademik atau biaya ujian belum terpenuhi.',
        ya: 'Tutup nilai')) {
      c = null;
    }
    if (c == null || !mounted) return;
    final q = <String, dynamic>{'buka': buka, 'catatan': c};
    if (semua) {
      q['semua'] = true;
      if (_ujianSemua.isNotEmpty) q['ujian'] = _ujianSemua;
    } else {
      q['id'] = xs.map((x) => teks(x['id'])).toList();
    }
    final h = await jalankan(context, () => Api.instance('waStafKelayakanBukaNilai', [_t, q], const Duration(minutes: 3)), teksProses: buka ? 'Membuka nilai...' : 'Menutup nilai...');
    if (!h.ok || !mounted) return;
    final d = peta(h.data);
    final n = daftar(d[buka ? 'dibuka' : 'ditutup']).length, lewat = daftar(d['lewati']).map(peta).toList();
    kabar(
        context,
        'Nilai $n siswa ${buka ? 'dibuka' : 'ditutup'}.'
        '${lewat.isEmpty ? '' : ' Dilewati ${lewat.length}: ${lewat.take(5).map((x) => '${teks(x['nama'])} (${teks(x['alasan'])})').join(', ')}${lewat.length > 5 ? ', ...' : ''}.'}');
    setState(() {
      _pilih.clear();
      _v++;
    });
  }

  Future<void> _rek(Map<String, dynamic> x, String bagian) async {
    final r = await _pilihPutusan(context, 'Rekomendasi ${bagian == 'akademik' ? 'akademik' : 'keuangan'} · ${teks(x['nama'])}');
    if (r == null || !mounted) return;
    final h = await jalankan(
        context,
        () => Api.instance('waStafKelayakanRekomendasi', [
              _t,
              {'id': teks(x['id']), 'bagian': bagian, 'setuju': r.$1, 'catatan': r.$2}
            ]));
    if (h.ok && mounted) {
      kabar(context, 'Rekomendasi tersimpan · ${teks(peta(h.data)['status'])}.');
      setState(() => _v++);
    }
  }

  Future<void> _putus(Map<String, dynamic> x) async {
    final r = await _pilihPutusan(context, 'Keputusan · ${teks(x['nama'])} (${teks(x['ujian'])})',
        ya: 'Setujui', tidak: 'Tolak', keterangan: 'Disetujui = status menjadi Layak dengan catatan untuk ${teks(x['ujian'])}. Catatan ini tampil di semua layar.');
    if (r == null || !mounted) return;
    final h = await jalankan(
        context,
        () => Api.instance('waStafKelayakanPutus', [
              _t,
              {'id': teks(x['id']), 'setuju': r.$1, 'catatan': r.$2}
            ]));
    if (h.ok && mounted) {
      kabar(context, 'Permohonan ${r.$1 ? 'disetujui' : 'ditolak'}.');
      setState(() => _v++);
      widget.onBerubah();
    }
  }

  Future<void> _panggil(Map<String, dynamic> x) async {
    final p = await _isiTeks(context, 'Panggil ${teks(x['nama'])}', label: 'Isi panggilan', minimal: 10);
    if (p == null || !mounted) return;
    final h = await jalankan(
        context,
        () => Api.instance('waStafKelayakanPanggil', [
              _t,
              {'idWb': teks(x['idWb']), 'pesan': p}
            ]));
    if (h.ok && mounted) {
      kabar(context, 'Panggilan terkirim.');
      setState(() => _v++);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Muatan<Map<String, dynamic>>(
      key: ValueKey('$_v|$_saring'),
      muat: () async => peta(await Api.instance(
          'waStafKelayakanPermohonan',
          [
            _t,
            {'status': _saring}
          ],
          const Duration(minutes: 2))),
      bangun: (context, d, segarkan) {
        final pr = peta(d['peran']);
        final data = daftar(d['data']).map(peta).toList();
        final bisaSaklar = data.where((x) => x['saklarNilai'] == true).toList();
        final terpilih = bisaSaklar.where((x) => _pilih.contains(teks(x['id']))).toList();
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Wrap(spacing: 8, runSpacing: 4, children: [
            for (final e in [
              ('aktif', 'Menunggu proses'),
              if (pr['bukaNilai'] == true) ('dispensasi', 'Dispensasi · buka nilai'),
              ('semua', 'Semua'),
            ])
              ChoiceChip(
                label: Text(e.$2),
                selected: _saring == e.$1,
                onSelected: (_) => setState(() {
                  _saring = e.$1;
                  _pilih.clear();
                }),
              ),
          ]),
          if (_saring == 'dispensasi')
            const Padding(
              padding: EdgeInsets.only(top: 6),
              child: Text(
                  'Saklar buka nilai: ON = siswa melihat semua nilainya walaupun kelayakan dari semua aspek (akademik / keuangan) '
                  'belum terpenuhi; OFF = kelayakan yang menentukan. Status kelayakan tidak dihapus.',
                  style: TextStyle(fontSize: 12.5)),
            ),
          if (_saring == 'dispensasi' && pr['bukaNilai'] == true)
            Card(
              margin: const EdgeInsets.only(top: 8),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Text('Semua siswa dispensasi', style: TextStyle(fontWeight: FontWeight.w800)),
                  const SizedBox(height: 6),
                  Wrap(spacing: 8, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
                    DropdownButton<String>(
                      value: _ujianSemua,
                      items: const [
                        DropdownMenuItem(value: '', child: Text('Semua ujian')),
                        DropdownMenuItem(value: 'UTS', child: Text('UTS')),
                        DropdownMenuItem(value: 'UAS', child: Text('UAS')),
                        DropdownMenuItem(value: 'UPK', child: Text('UPK')),
                      ],
                      onChanged: (v) => setState(() => _ujianSemua = v ?? ''),
                    ),
                    FilledButton.icon(
                      onPressed: () => _saklarNilai(semua: true, buka: true),
                      icon: const Icon(Icons.lock_open_rounded, size: 18),
                      label: const Text('ON semua'),
                    ),
                    OutlinedButton.icon(
                      onPressed: () => _saklarNilai(semua: true, buka: false),
                      icon: const Icon(Icons.lock_outline_rounded, size: 18),
                      label: const Text('OFF semua'),
                    ),
                  ]),
                  const Divider(height: 18),
                  const Text(
                      'Ada materi tutor yang terlambat diunggah atau nilai diskusi diunggah belakangan? Hitung ulang agar nilai siswa '
                      'yang kini memenuhi kriteria akademik langsung tampil.',
                      style: TextStyle(fontSize: 12.5)),
                  const SizedBox(height: 6),
                  FilledButton.tonalIcon(
                    onPressed: _hitungUlang,
                    icon: const Icon(Icons.restart_alt_rounded, size: 18),
                    label: const Text('Hitung ulang nilai tertahan'),
                  ),
                ]),
              ),
            ),
          if (bisaSaklar.length > 1)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Wrap(spacing: 8, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
                TextButton(
                  onPressed: () => setState(() {
                    if (terpilih.length == bisaSaklar.length) {
                      _pilih.clear();
                    } else {
                      _pilih.addAll(bisaSaklar.map((x) => teks(x['id'])));
                    }
                  }),
                  child: Text(terpilih.length == bisaSaklar.length ? 'Batal pilih' : 'Pilih semua (${bisaSaklar.length})'),
                ),
                FilledButton.tonalIcon(
                  onPressed: terpilih.isEmpty ? null : () => _saklarNilai(xs: terpilih, buka: true),
                  icon: const Icon(Icons.lock_open_rounded, size: 18),
                  label: Text('ON terpilih (${terpilih.length})'),
                ),
                OutlinedButton.icon(
                  onPressed: terpilih.isEmpty ? null : () => _saklarNilai(xs: terpilih, buka: false),
                  icon: const Icon(Icons.lock_outline_rounded, size: 18),
                  label: Text('OFF terpilih (${terpilih.length})'),
                ),
              ]),
            ),
          if (data.isEmpty) Kosong(pesan: _saring == 'dispensasi' ? 'Tidak ada dispensasi yang disetujui semester ini.' : 'Tidak ada permohonan.', ikon: Icons.inbox_outlined),
          for (final x in data)
            Card(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    if (x['saklarNilai'] == true && bisaSaklar.length > 1)
                      Checkbox(
                        value: _pilih.contains(teks(x['id'])),
                        onChanged: (v) => setState(() => v == true ? _pilih.add(teks(x['id'])) : _pilih.remove(teks(x['id']))),
                      ),
                    Expanded(child: Text('${teks(x['nama'])} · ${teks(x['rombel'])}', style: const TextStyle(fontWeight: FontWeight.w800))),
                    if (teks(x['status']) == 'Disetujui')
                      Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: Lencana(teks(x['nilaiDibuka']).isNotEmpty ? 'Nilai dibuka' : 'Nilai ditahan', warna: teks(x['nilaiDibuka']).isNotEmpty ? Colors.green.shade700 : Colors.orange.shade800),
                      ),
                    Lencana(teks(x['ujian']), warna: Theme.of(context).colorScheme.primary),
                  ]),
                  if (teks(x['mapelKurang']).isNotEmpty) Text('Kurang: ${teks(x['mapelKurang'])}', style: const TextStyle(fontSize: 12.5)),
                  if (x['sisaSaatAju'] is num && x['sisaSaatAju'] > 0) Text('Sisa tagihan saat mengajukan ${rp(x['sisaSaatAju'])}', style: const TextStyle(fontSize: 12.5)),
                  _InfoAju(x: x, judul: 'Permohonan'),
                  const SizedBox(height: 6),
                  Wrap(spacing: 8, runSpacing: 6, children: [
                    if (x['bolehRekAka'] == true)
                      OutlinedButton(onPressed: () => _rek(x, 'akademik'), child: Text(teks(x['rekAkademik']).isEmpty ? 'Rekomendasi akademik' : 'Ubah rekomendasi akademik')),
                    if (x['bolehRekKeu'] == true)
                      OutlinedButton(onPressed: () => _rek(x, 'keuangan'), child: Text(teks(x['rekKeuangan']).isEmpty ? 'Rekomendasi keuangan' : 'Ubah rekomendasi keuangan')),
                    if (x['bolehPutus'] == true) FilledButton(onPressed: () => _putus(x), child: const Text('Putuskan')),
                    if (x['saklarNilai'] == true)
                      Row(mainAxisSize: MainAxisSize.min, children: [
                        Switch(value: teks(x['nilaiDibuka']).isNotEmpty, onChanged: (v) => _saklarNilai(xs: [x], buka: v)),
                        Text(teks(x['nilaiDibuka']).isNotEmpty ? 'Buka nilai: ON' : 'Buka nilai: OFF'),
                      ]),
                    if (pr['panggil'] == true && teks(x['status']).startsWith('Menunggu'))
                      TextButton.icon(onPressed: () => _panggil(x), icon: const Icon(Icons.campaign_outlined, size: 18), label: const Text('Panggil')),
                  ]),
                ]),
              ),
            ),
        ]);
      },
    );
  }
}

// ───────────────────────── siswa ─────────────────────────

class KelayakanSiswaScreen extends StatefulWidget {
  const KelayakanSiswaScreen({super.key});

  @override
  State<KelayakanSiswaScreen> createState() => _KelayakanSiswaScreenState();
}

class _KelayakanSiswaScreenState extends State<KelayakanSiswaScreen> {
  int _v = 0;

  Future<void> _aju(String ujian, Map<String, dynamic> u, Map<String, dynamic> keu) async {
    final perluJanji = u['keuOk'] != true && u['izinKeu'] != true;
    final alasan = await _isiTeks(context, 'Permohonan kelayakan $ujian',
        label: 'Alasan',
        minimal: 10,
        keterangan:
            'Permohonan (dispensasi) direkomendasikan ${u['akaOk'] != true && perluJanji ? 'koordinator unit / pengampu mapel dan bagian keuangan' : (perluJanji ? 'bagian keuangan' : 'koordinator unit / pengampu mapel')}, '
            'lalu diputuskan Kepala Sekolah. Bila perlu klarifikasi, Anda akan dipanggil lewat notifikasi.\n\n'
            'Dispensasi hanya untuk MENGIKUTI ujian: bila disetujui, nilai dan hasil ujian $ujian tidak ditampilkan kepada Anda karena status kelayakan tidak terpenuhi, sampai dibuka oleh Admin atau Kepala Sekolah.\n\n'
            'PERHATIAN: permohonan $ujian hanya bisa diajukan 1 kali, apa pun hasilnya (disetujui atau ditolak). Pastikan alasan sudah lengkap.');
    if (alasan == null || !mounted) return;
    final args = <String, dynamic>{'ujian': ujian, 'alasan': alasan};
    if (perluJanji) {
      final j = await _isiJanji(context, keu['sisa'] ?? 0);
      if (j == null || !mounted) return;
      args['janjiTanggal'] = j.tanggal;
      args['janjiNominal'] = j.nominal;
    }
    if (!mounted) return;
    final h = await jalankan(context, () => Api.instance('waSiswaKelayakanAju', [SesiSiswa.instance.token, args]));
    if (h.ok && mounted) {
      kabar(context, teks(peta(h.data)['pesan'], 'Permohonan terkirim.'));
      setState(() => _v++);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Kelayakan Ujian')),
      body: Muatan<Map<String, dynamic>>(
        key: ValueKey(_v),
        muat: () async {
          Future<dynamic> lama() => Api.instance('waSiswaKelayakan', [SesiSiswa.instance.token], const Duration(minutes: 2));
          // sesudah mengajukan (_v > 0) selalu langsung server agar status permohonan terbaru tampil
          return peta(_v == 0 ? await muatMenuSiswa('kelayakan', teks(SesiSiswa.instance.data['tandaBelajar']), lama) : await lama());
        },
        bangun: (context, d, segarkan) {
          final keu = peta(d['keu']);
          final riwayat = daftar(d['riwayat']).map(peta).toList();
          return ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 32), children: [
            Card(
              color: Theme.of(context).colorScheme.primaryContainer,
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Text('${teks(d['nama'])} · ${teks(d['rombel'])}\nSyarat ikut ujian: ketuntasan sesi (materi dibaca, diskusi ditanggapi, tugas dikerjakan) dan absensi minimal '
                    '${_pct(d['syarat'])} (kehadiran tatap muka menambah ${_pct(d['tambahTm'])} × persentasenya), serta tagihan jatuh tempo lunas.'),
              ),
            ),
            for (final e in peta(d['ujian']).entries)
              Builder(builder: (context) {
                final u = peta(e.value);
                return KartuKelayakan(u: u, keu: keu, syarat: angka(d['syarat'], 80), rinci: true, aksi: [
                  if (u['bolehAju'] == true) ...[
                    FilledButton.icon(onPressed: () => _aju(e.key, u, keu), icon: const Icon(Icons.send_rounded, size: 18), label: const Text('Ajukan Permohonan')),
                    Text('⚠ Permohonan hanya bisa diajukan 1 kali.', style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.error)),
                  ],
                ]);
              }),
            if (riwayat.isNotEmpty) ...[
              const JudulBagian('Riwayat permohonan'),
              for (final x in riwayat) _InfoAju(x: x, judul: '${teks(x['ujian'])} · ${teks(x['status'])}'),
            ],
          ]);
        },
      ),
    );
  }
}
