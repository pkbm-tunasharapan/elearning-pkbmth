import 'package:flutter/material.dart';

import '../absensi/umum.dart';
import '../api.dart';
import '../berkas.dart';
import '../honor/honor.dart' show rp;
import '../session.dart';
import '../widgets.dart';

String? get _t => Sesi.instance.token;

num _n(dynamic v) => v is num ? v : num.tryParse('$v') ?? 0;

/// Buka layar mutasi tagihan satu siswa (dipakai Data Induk, rincian tagihan, cek tunggakan QR).
Future<void> bukaMutasiTagihan(BuildContext context, String idWb, {String nama = ''}) => Navigator.of(context).push(MaterialPageRoute(builder: (_) => MutasiTagihanScreen(idWb: idWb, nama: nama)));

String _tgl(dynamic s) => teks(s).isEmpty ? '-' : tglIndo(teks(s));

String _periodeMutasi(Map<String, dynamic> d) =>
    teks(d['dari']).isEmpty && teks(d['sampai']).isEmpty ? 'Seluruh periode' : '${_tgl(d['dari'])} s.d. ${teks(d['sampai']).isEmpty ? _tgl(d['tanggal']) : _tgl(d['sampai'])}';

String _kopMutasi(Map<String, dynamic> l, {bool baru = false}) =>
    '<div class="${baru ? 'hal ' : ''}kop"><div class="lb">${escHtml(teks(l['nama'], 'PKBM'))}</div><div>NPSN ${escHtml(teks(l['npsn']))} · ${escHtml(teks(l['alamat']))}</div></div>';

/// Satu siswa: kop + identitas + A. data tagihan + B. mutasi + TTD. [baru] = mulai di halaman baru.
/// Keperluan cetak (tampil di kepala dokumen).
const kKeperluanMutasi = ['', 'Pengambilan ijazah', 'Pembagian rapor', 'Mengikuti ujian', 'Pindah sekolah', 'Arsip / pemeriksaan'];

String _rincianBayar(Map<String, dynamic> t) => daftar(t['bayar'])
    .map(peta)
    .map((x) => '${escHtml(_tgl(x['tanggal']))} ${teks(x['jenis']) == 'Keringanan' ? 'keringanan' : 'bayar'} ${rp(x['jumlah'])}'
        '${teks(x['cara']).isEmpty ? '' : ' (${escHtml(teks(x['cara']))})'} <span class="ref">${escHtml(teks(x['ref']))}</span>')
    .join('<br>');

String _namaTagihanHtml(Map<String, dynamic> t) => '<b>${escHtml(teks(t['nama']))}</b>'
    '${teks(t['kategori']).isEmpty && teks(t['keterangan']).isEmpty ? '' : '<br><span class="ket">${escHtml([
        teks(t['kategori']),
        teks(t['keterangan'])
      ].where((x) => x.isNotEmpty).join(' · '))}</span>'}';

/// Satu siswa: kop + identitas + status + A. belum terbayar + B. sudah lunas + C. mutasi + TTD. [baru] = mulai di halaman baru.
String mutasiSiswaHtml(Map<String, dynamic> d, Map<String, dynamic> l, String periode, {bool baru = false, String keperluan = ''}) {
  final w = peta(d['wb']);
  final tag = daftar(d['tagihan']).map(peta).toList(), mut = daftar(d['mutasi']).map(peta).toList();
  final belum = tag.where((t) => _n(t['sisa']) > 0).toList(), lunas = tag.where((t) => _n(t['sisa']) <= 0).toList();
  final sisa = belum.fold<num>(0, (a, t) => a + _n(t['sisa']));
  String r(dynamic v) => '<td class="r">${_n(v) == 0 ? '-' : rp(v)}</td>';
  final b = StringBuffer('${_kopMutasi(l, baru: baru)}'
      '<h2>RINCIAN &amp; MUTASI TAGIHAN WARGA BELAJAR</h2>'
      '<table class="ring"><tr><td>Nama</td><td>: <b>${escHtml(teks(w['nama']))}</b></td><td>Periode mutasi</td><td>: ${escHtml(periode)}</td></tr>'
      '<tr><td>Rombel</td><td>: ${escHtml(teks(w['rombel'], '-'))}</td><td>Dicetak</td><td>: ${tanggalIni()}</td></tr>'
      '<tr><td>NISN</td><td>: ${escHtml(teks(w['nisn'], '-'))}</td><td>${keperluan.isEmpty ? '' : 'Keperluan'}</td><td>${keperluan.isEmpty ? '' : ': <b>${escHtml(keperluan)}</b>'}</td></tr></table>');
  b.write(belum.isEmpty
      ? '<div class="status ok">STATUS: LUNAS — tidak ada tagihan yang belum terbayar${tag.isEmpty ? ' (tidak ada tagihan aktif)' : ' (${lunas.length} tagihan lunas)'}.</div>'
      : '<div class="status nok">STATUS: BELUM LUNAS — ${belum.length} tagihan belum terbayar, total yang harus dibayar <b>${rp(sisa)}</b>.</div>');
  // A. belum terbayar
  b.write('<h3>A. Tagihan yang belum terbayar</h3>');
  if (belum.isEmpty) {
    b.write('<p class="info">Tidak ada.</p>');
  } else {
    b.write(
        '<table><thead><tr><th>No</th><th>Nama tagihan</th><th>Jatuh tempo</th><th>Jumlah</th><th>Sudah dibayar</th><th>Keringanan</th><th>Sisa</th><th>Pembayaran sebelumnya</th></tr></thead><tbody>');
    num tj = 0, td = 0, tk = 0;
    for (var i = 0; i < belum.length; i++) {
      final t = belum[i];
      tj += _n(t['jumlah']);
      td += _n(t['dibayar']);
      tk += _n(t['keringanan']);
      final rb = _rincianBayar(t);
      b.write('<tr><td class="c">${i + 1}</td><td>${_namaTagihanHtml(t)}</td><td class="c">${escHtml(_tgl(t['jatuhTempo']))}</td>'
          '${r(t['jumlah'])}${r(t['dibayar'])}${r(t['keringanan'])}<td class="r"><b>${rp(t['sisa'])}</b></td><td class="rinci">${rb.isEmpty ? 'Belum ada' : rb}</td></tr>');
    }
    b.write('<tr class="sub"><td colspan="3">Total yang belum terbayar</td>${r(tj)}${r(td)}${r(tk)}${r(sisa)}<td></td></tr></tbody></table>');
  }
  // B. sudah lunas
  b.write('<h3>B. Tagihan yang sudah lunas</h3>');
  if (lunas.isEmpty) {
    b.write('<p class="info">Belum ada.</p>');
  } else {
    b.write('<table><thead><tr><th>No</th><th>Nama tagihan</th><th>Jumlah</th><th>Dibayar</th><th>Keringanan</th><th>Lunas tanggal</th><th>Rincian pembayaran</th></tr></thead><tbody>');
    num tj = 0, td = 0, tk = 0;
    for (var i = 0; i < lunas.length; i++) {
      final t = lunas[i];
      tj += _n(t['jumlah']);
      td += _n(t['dibayar']);
      tk += _n(t['keringanan']);
      final rb = _rincianBayar(t);
      b.write('<tr><td class="c">${i + 1}</td><td>${_namaTagihanHtml(t)}</td>${r(t['jumlah'])}${r(t['dibayar'])}${r(t['keringanan'])}'
          '<td class="c">${escHtml(_tgl(t['lunasPada']))}</td><td class="rinci">${rb.isEmpty ? '-' : rb}</td></tr>');
    }
    b.write('<tr class="sub"><td colspan="2">Total yang sudah lunas</td>${r(tj)}${r(td)}${r(tk)}<td></td><td></td></tr></tbody></table>');
  }
  b.write(
      '<h3>C. Mutasi (rekening koran)</h3><table><thead><tr><th>No</th><th>Tanggal</th><th>Keterangan</th><th>Referensi</th><th>Tagihan (debit)</th><th>Bayar / keringanan (kredit)</th><th>Saldo tunggakan</th></tr></thead><tbody>'
      '<tr class="sub"><td colspan="6">Saldo awal</td><td class="r">${rp(d['saldoAwal'])}</td></tr>');
  for (var i = 0; i < mut.length; i++) {
    final m = mut[i];
    b.write('<tr><td class="c">${i + 1}</td><td class="c">${escHtml(_tgl(m['tanggal']))}</td><td>${escHtml(teks(m['uraian']))}</td><td class="ref">${escHtml(teks(m['ref']))}</td>'
        '${r(m['debit'])}${r(m['kredit'])}<td class="r">${rp(m['saldo'])}</td></tr>');
  }
  if (mut.isEmpty) b.write('<tr><td colspan="7" class="c">Tidak ada mutasi pada periode ini.</td></tr>');
  final tot = peta(d['total']);
  b.write('<tr class="sub"><td colspan="4">Jumlah mutasi</td>${r(tot['debit'])}${r(tot['kredit'])}<td></td></tr>'
      '<tr class="sub"><td colspan="6">Saldo akhir (tunggakan)</td><td class="r">${rp(d['saldoAkhir'])}</td></tr></tbody></table>');
  b.write('<p class="info">Debit = tagihan yang diterbitkan; kredit = pembayaran sah dan keringanan. Hanya tagihan aktif yang dihitung. '
      'Pembayaran yang masih menunggu pemeriksaan belum tercatat.</p>'
      '<table class="ttd"><tr><td></td><td>${tanggalIni()}<br>Bendahara<br><br><br><br>(..............................)</td></tr></table>');
  return b.toString();
}

const _cssMutasi = 'h2{text-align:center;font-size:13pt;margin:4px 0 8px}h3{font-size:10.5pt;margin:12px 0 4px}table{border-collapse:collapse;width:100%}'
    'th,td{border:1px solid #555;padding:3px 5px;font-size:9pt}th{font-weight:bold;background:#eee}tr{page-break-inside:avoid}thead{display:table-header-group}'
    '.r{text-align:right;white-space:nowrap}.c{text-align:center;white-space:nowrap}.ref{font-size:7.5pt;color:#444}.sub td{font-weight:bold;background:#f5f5f5}'
    '.kop{text-align:center;border-bottom:2px solid #333;padding-bottom:6px;margin-bottom:8px}.lb{font-size:14pt;font-weight:bold}.info{font-size:8.5pt;margin:6px 0}'
    '.ring td{border:none;padding:2px 4px;font-size:10pt}.ttd{width:100%;margin-top:18px}.ttd td{border:none;text-align:center;vertical-align:top;font-size:10pt}.hal{page-break-before:always}.ket{font-size:8pt;color:#444}.rinci{font-size:8.5pt}.status{border:1.5px solid #333;padding:6px 8px;margin:8px 0;font-size:10.5pt;font-weight:bold}.ok{background:#e8f5e9}.nok{background:#fdecea}h4{font-size:10pt;margin:10px 0 3px;page-break-after:avoid}.sd{margin-top:4px}.nokh{background:#fdecea}.okh{background:#e8f5e9}.ikh td{font-size:9.5pt}';

/// v1.154.1: mutasi tagihan siswa ala rekening koran: ringkasan tagihan, lalu mutasi (debit = tagihan terbit,
/// kredit = pembayaran / keringanan) dengan saldo tunggakan berjalan; bisa dibatasi rentang tanggal & dicetak PDF.
class MutasiTagihanScreen extends StatefulWidget {
  const MutasiTagihanScreen({super.key, required this.idWb, this.nama = ''});
  final String idWb, nama;

  @override
  State<MutasiTagihanScreen> createState() => _MutasiTagihanScreenState();
}

class _MutasiTagihanScreenState extends State<MutasiTagihanScreen> {
  DateTimeRange? _rentang;
  String _keperluan = '';

  String _html(Map<String, dynamic> d) => dokumenA4(mutasiSiswaHtml(d, peta(d['lembaga']), _periodeMutasi(d), keperluan: _keperluan), _cssMutasi);

  Future<void> _pilihRentang() async {
    final kini = DateTime.now();
    final r = await showDateRangePicker(
      context: context,
      firstDate: DateTime(kini.year - 6),
      lastDate: DateTime(kini.year + 1, 12, 31),
      initialDateRange: _rentang ?? DateTimeRange(start: DateTime(kini.year, kini.month - 5, 1), end: kini),
      helpText: 'Periode mutasi',
    );
    if (r != null && mounted) setState(() => _rentang = r);
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: Text(widget.nama.isEmpty ? 'Mutasi tagihan' : 'Mutasi · ${widget.nama}')),
      body: Muatan<Map<String, dynamic>>(
        key: ValueKey(_rentang),
        muat: () async => peta(await Api.instance(
            'waStafTagihanMutasi',
            [
              _t,
              {'idWb': widget.idWb, if (_rentang != null) 'dari': tglIso(_rentang!.start), if (_rentang != null) 'sampai': tglIso(_rentang!.end)}
            ],
            const Duration(minutes: 3))),
        bangun: (context, d, segarkan) {
          final w = peta(d['wb']);
          final tag = daftar(d['tagihan']).map(peta).toList();
          final mut = daftar(d['mutasi']).map(peta).toList();
          return RefreshIndicator(
            onRefresh: segarkan,
            child: ListView(padding: const EdgeInsets.fromLTRB(12, 8, 12, 32), children: [
              Card(
                color: cs.primaryContainer,
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(teks(w['nama']), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 17)),
                    Text('${teks(w['rombel'], '-')} · NISN ${teks(w['nisn'], '-')}'),
                    const SizedBox(height: 6),
                    Text('Sisa tagihan: ${rp(d['sisaTagihan'])}', style: TextStyle(fontWeight: FontWeight.w800, color: _n(d['sisaTagihan']) > 0 ? cs.error : Colors.green)),
                  ]),
                ),
              ),
              DropdownButtonFormField<String>(
                isExpanded: true,
                initialValue: _keperluan,
                decoration: const InputDecoration(labelText: 'Keperluan cetak (opsional)', isDense: true),
                items: [for (final k in kKeperluanMutasi) DropdownMenuItem(value: k, child: Text(k.isEmpty ? '— tidak dicantumkan —' : k))],
                onChanged: (v) => setState(() => _keperluan = v ?? ''),
              ),
              const SizedBox(height: 8),
              Wrap(spacing: 8, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
                ChoiceChip(label: const Text('Seluruh periode'), selected: _rentang == null, onSelected: (_) => setState(() => _rentang = null)),
                ChoiceChip(
                  label: Text(_rentang == null ? 'Pilih tanggal' : '${tglIndo(tglIso(_rentang!.start))} – ${tglIndo(tglIso(_rentang!.end))}'),
                  selected: _rentang != null,
                  onSelected: (_) => _pilihRentang(),
                ),
                FilledButton.icon(
                  onPressed: () => htmlKePdf(context, nama: 'Mutasi_Tagihan_${teks(w['nama']).replaceAll(RegExp(r'[^A-Za-z0-9]+'), '_')}.pdf', args: [_t, _html(d)]),
                  icon: const Icon(Icons.print_outlined, size: 18),
                  label: const Text('Cetak PDF'),
                ),
              ]),
              const SizedBox(height: 8),
              for (final bagian in [true, false]) ...[
                JudulBagian(bagian ? 'Belum terbayar' : 'Sudah lunas'),
                if (!tag.any((t) => (_n(t['sisa']) > 0) == bagian)) Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(bagian ? 'Tidak ada.' : 'Belum ada.')),
                if (tag.any((t) => (_n(t['sisa']) > 0) == bagian))
                  Card(
                    child: Column(children: [
                      for (final t in tag.where((t) => (_n(t['sisa']) > 0) == bagian))
                        ListTile(
                          dense: true,
                          title: Text(teks(t['nama']), style: const TextStyle(fontWeight: FontWeight.w700)),
                          subtitle: Text([
                            '${rp(t['jumlah'])} · dibayar ${rp(t['dibayar'])}${_n(t['keringanan']) > 0 ? ' · keringanan ${rp(t['keringanan'])}' : ''}'
                                '${teks(t['jatuhTempo']).isEmpty ? '' : ' · tempo ${tglIndo(teks(t['jatuhTempo']))}'}',
                            if (teks(t['keterangan']).isNotEmpty) teks(t['keterangan']),
                            for (final x in daftar(t['bayar']).map(peta))
                              '• ${_tgl(x['tanggal'])} ${teks(x['jenis']) == 'Keringanan' ? 'keringanan' : 'bayar'} ${rp(x['jumlah'])}${teks(x['cara']).isEmpty ? '' : ' (${teks(x['cara'])})'}',
                          ].join('\n')),
                          trailing: Lencana(bagian ? 'Sisa ${rp(t['sisa'])}' : 'Lunas', warna: bagian ? cs.error : Colors.green),
                        ),
                    ]),
                  ),
                const SizedBox(height: 8),
              ],
              const SizedBox(height: 8),
              const JudulBagian('Mutasi'),
              Card(
                child: Column(children: [
                  ListTile(dense: true, title: const Text('Saldo awal', style: TextStyle(fontWeight: FontWeight.w700)), trailing: Text(rp(d['saldoAwal']))),
                  for (final m in mut)
                    ListTile(
                      dense: true,
                      leading: Icon(
                        _n(m['debit']) > 0 ? Icons.add_circle_outline : Icons.remove_circle_outline,
                        color: _n(m['debit']) > 0 ? cs.error : Colors.green,
                      ),
                      title: Text(teks(m['uraian'])),
                      subtitle: Text('${_tgl(m['tanggal'])} · ${teks(m['ref'])}'),
                      trailing: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [
                        Text(_n(m['debit']) > 0 ? '+${rp(m['debit'])}' : '−${rp(m['kredit'])}', style: TextStyle(fontWeight: FontWeight.w700, color: _n(m['debit']) > 0 ? cs.error : Colors.green)),
                        Text('saldo ${rp(m['saldo'])}', style: const TextStyle(fontSize: 11.5)),
                      ]),
                    ),
                  if (mut.isEmpty) const ListTile(dense: true, title: Text('Tidak ada mutasi pada periode ini.')),
                  ListTile(
                      dense: true,
                      title: const Text('Saldo akhir (tunggakan)', style: TextStyle(fontWeight: FontWeight.w800)),
                      trailing: Text(rp(d['saldoAkhir']), style: const TextStyle(fontWeight: FontWeight.w800))),
                ]),
              ),
            ]),
          );
        },
      ),
    );
  }
}

/// v1.154.2: mutasi tagihan banyak siswa sekaligus: ringkasan global PKBM (per rombel & per siswa),
/// lalu (opsional) mutasi tiap siswa di halaman tersendiri. Satu PDF.
class MutasiMassalScreen extends StatefulWidget {
  const MutasiMassalScreen({super.key});

  @override
  State<MutasiMassalScreen> createState() => _MutasiMassalScreenState();
}

class _MutasiMassalScreenState extends State<MutasiMassalScreen> {
  String _rombel = '';
  String _keperluan = '';
  bool _hanyaTunggakan = false;
  bool _lengkap = true;
  bool _rinciTagihan = true;
  DateTimeRange? _rentang;
  int _v = 0;

  Map<String, num> _jumlah(Map<String, dynamic> s) {
    num j = 0, db = 0, k = 0;
    for (final t in daftar(s['tagihan']).map(peta)) {
      j += _n(t['jumlah']);
      db += _n(t['dibayar']);
      k += _n(t['keringanan']);
    }
    return {'jumlah': j, 'dibayar': db, 'keringanan': k, 'sisa': _n(s['sisaTagihan'])};
  }

  String _html(Map<String, dynamic> d) {
    final l = peta(d['lembaga']);
    final siswa = daftar(d['siswa']).map(peta).toList();
    final periode = _periodeMutasi(d);
    String r(num v) => '<td class="r">${v == 0 ? '-' : rp(v)}</td>';
    final namaRombel = _rombel.isEmpty ? 'Semua rombel' : teks(daftar(d['rombel']).map(peta).firstWhere((x) => teks(x['id']) == _rombel, orElse: () => const {})['nama'], _rombel);
    final b = StringBuffer('${_kopMutasi(l)}<h2>REKAP GLOBAL TAGIHAN WARGA BELAJAR</h2>'
        '<p class="info">Rombel: ${escHtml(namaRombel)} · ${_hanyaTunggakan ? 'hanya siswa yang masih menunggak' : 'semua siswa bertagihan'} · '
        'periode mutasi: ${escHtml(periode)} · dicetak ${tanggalIni()}</p>');
    // per rombel
    final per = <String, Map<String, num>>{};
    for (final s in siswa) {
      final k = teks(peta(s['wb'])['rombel'], '-');
      final j = _jumlah(s);
      final p = per.putIfAbsent(k, () => {'siswa': 0, 'nunggak': 0, 'jumlah': 0, 'dibayar': 0, 'keringanan': 0, 'sisa': 0});
      p['siswa'] = p['siswa']! + 1;
      if (j['sisa']! > 0) p['nunggak'] = p['nunggak']! + 1;
      for (final f in ['jumlah', 'dibayar', 'keringanan', 'sisa']) {
        p[f] = p[f]! + j[f]!;
      }
    }
    final tot = {'siswa': 0, 'nunggak': 0, 'jumlah': 0, 'dibayar': 0, 'keringanan': 0, 'sisa': 0}.map((k, v) => MapEntry(k, per.values.fold<num>(0, (a, p) => a + p[k]!)));
    final lunasSemua = siswa.where((s) => _n(s['sisaTagihan']) <= 0).length;
    final pct = tot['jumlah']! > 0 ? ((tot['dibayar']! + tot['keringanan']!) * 100 / tot['jumlah']!) : 0;
    b.write('<h3>Ikhtisar</h3><table class="ikh"><tr><td>Siswa bertagihan</td><td class="r">${tot['siswa']}</td><td>Total tagihan diterbitkan</td><td class="r">${rp(tot['jumlah']!)}</td></tr>'
        '<tr><td>Siswa sudah lunas semua tagihan</td><td class="r">$lunasSemua</td><td>Sudah terbayar</td><td class="r">${rp(tot['dibayar']!)}</td></tr>'
        '<tr><td>Siswa masih menunggak</td><td class="r">${tot['nunggak']}</td><td>Keringanan</td><td class="r">${rp(tot['keringanan']!)}</td></tr>'
        '<tr><td>Persentase tertagih (bayar + keringanan)</td><td class="r">${pct.toStringAsFixed(1)}%</td><td><b>Belum terbayar</b></td><td class="r"><b>${rp(tot['sisa']!)}</b></td></tr></table>');
    b.write(
        '<h3>A. Ringkasan per rombel</h3><table><thead><tr><th>No</th><th>Rombel</th><th>Siswa</th><th>Menunggak</th><th>Total tagihan</th><th>Dibayar</th><th>Keringanan</th><th>Sisa</th></tr></thead><tbody>');
    var i = 0;
    for (final e in per.entries) {
      i++;
      b.write('<tr><td class="c">$i</td><td>${escHtml(e.key)}</td><td class="c">${e.value['siswa']}</td><td class="c">${e.value['nunggak']}</td>'
          '${r(e.value['jumlah']!)}${r(e.value['dibayar']!)}${r(e.value['keringanan']!)}${r(e.value['sisa']!)}</tr>');
    }
    b.write(
        '<tr class="sub"><td colspan="2">Jumlah</td><td class="c">${tot['siswa']}</td><td class="c">${tot['nunggak']}</td>${r(tot['jumlah']!)}${r(tot['dibayar']!)}${r(tot['keringanan']!)}${r(tot['sisa']!)}</tr></tbody></table>');
    b.write(
        '<h3>B. Daftar siswa</h3><table><thead><tr><th>No</th><th>Nama</th><th>Rombel</th><th>Rincian tagihan</th><th>Total tagihan</th><th>Dibayar</th><th>Keringanan</th><th>Sisa</th></tr></thead><tbody>');
    for (var k = 0; k < siswa.length; k++) {
      final s = siswa[k], w = peta(s['wb']), j = _jumlah(s);
      final rinci = daftar(s['tagihan'])
          .map(peta)
          .map((t) => '${escHtml(teks(t['nama']))} <span class="ket">(${rp(t['jumlah'])}${_n(t['sisa']) > 0 ? ', sisa ${rp(t['sisa'])}' : ', lunas'})</span>')
          .join('<br>');
      b.write('<tr><td class="c">${k + 1}</td><td>${escHtml(teks(w['nama']))}</td><td>${escHtml(teks(w['rombel'], '-'))}</td><td class="rinci">$rinci</td>'
          '${r(j['jumlah']!)}${r(j['dibayar']!)}${r(j['keringanan']!)}${r(j['sisa']!)}</tr>');
    }
    b.write('<tr class="sub"><td colspan="4">Jumlah</td>${r(tot['jumlah']!)}${r(tot['dibayar']!)}${r(tot['keringanan']!)}${r(tot['sisa']!)}</tr></tbody></table>');
    // C. per nama tagihan
    final pt = <String, Map<String, dynamic>>{};
    for (final s in siswa) {
      for (final t in daftar(s['tagihan']).map(peta)) {
        final p = pt.putIfAbsent(
            teks(t['id'], teks(t['nama'])),
            () => {
                  'nama': teks(t['nama']),
                  'kategori': teks(t['kategori']),
                  'nominal': _n(t['jumlah']),
                  'tempo': teks(t['jatuhTempo']),
                  'siswa': 0,
                  'lunas': 0,
                  'jumlah': 0,
                  'dibayar': 0,
                  'keringanan': 0,
                  'sisa': 0
                });
        p['siswa'] = (p['siswa'] as num) + 1;
        if (_n(t['sisa']) <= 0) p['lunas'] = (p['lunas'] as num) + 1;
        ((p['daftar'] ??= <Map<String, dynamic>>[]) as List<Map<String, dynamic>>).add({...t, 'siswa': peta(s['wb'])});
        for (final f in ['jumlah', 'dibayar', 'keringanan', 'sisa']) {
          p[f] = (p[f] as num) + _n(t[f]);
        }
      }
    }
    b.write('<h3>C. Ringkasan per nama tagihan</h3><table><thead><tr><th>No</th><th>Nama tagihan</th><th>Nominal / siswa</th><th>Jatuh tempo</th><th>Siswa</th><th>Lunas</th>'
        '<th>Total tagihan</th><th>Dibayar</th><th>Keringanan</th><th>Sisa</th></tr></thead><tbody>');
    var q = 0;
    for (final p in pt.values) {
      q++;
      b.write('<tr><td class="c">$q</td><td>${escHtml(p['nama'])}${teks(p['kategori']).isEmpty ? '' : '<br><span class="ket">${escHtml(p['kategori'])}</span>'}</td>'
          '${r(p['nominal'] as num)}<td class="c">${escHtml(_tgl(p['tempo']))}</td><td class="c">${p['siswa']}</td><td class="c">${p['lunas']}</td>'
          '${r(p['jumlah'] as num)}${r(p['dibayar'] as num)}${r(p['keringanan'] as num)}${r(p['sisa'] as num)}</tr>');
    }
    b.write('<tr class="sub"><td colspan="6">Jumlah</td>${r(tot['jumlah']!)}${r(tot['dibayar']!)}${r(tot['keringanan']!)}${r(tot['sisa']!)}</tr></tbody></table>');
    if (_rinciTagihan) {
      b.write('<h3 class="hal">D. Rincian per tagihan: siapa yang belum dan sudah membayar</h3>');
      var z = 0;
      for (final p in pt.values) {
        z++;
        final xs = (p['daftar'] as List<Map<String, dynamic>>?) ?? const [];
        final bl = xs.where((x) => _n(x['sisa']) > 0).toList(), sd = xs.where((x) => _n(x['sisa']) <= 0).toList();
        int urut(Map<String, dynamic> a, Map<String, dynamic> c) {
          final r0 = teks(peta(a['siswa'])['rombel']).compareTo(teks(peta(c['siswa'])['rombel']));
          return r0 != 0 ? r0 : teks(peta(a['siswa'])['nama']).compareTo(teks(peta(c['siswa'])['nama']));
        }

        bl.sort(urut);
        sd.sort(urut);
        b.write('<h4>$z. ${escHtml(p['nama'])} <span class="ket">· ${rp(p['nominal'] as num)} per siswa${teks(p['tempo']).isEmpty ? '' : ' · jatuh tempo ${escHtml(_tgl(p['tempo']))}'}'
            ' · ${xs.length} siswa: ${bl.length} belum lunas, ${sd.length} lunas</span></h4>');
        b.write('<table><thead><tr><th colspan="5" class="nokh">Belum lunas (${bl.length} siswa · sisa ${rp(p['sisa'] as num)})</th></tr>'
            '<tr><th>No</th><th>Nama</th><th>Rombel</th><th>Dibayar</th><th>Sisa</th></tr></thead><tbody>');
        for (var k = 0; k < bl.length; k++) {
          final x = bl[k], w = peta(x['siswa']);
          b.write('<tr><td class="c">${k + 1}</td><td>${escHtml(teks(w['nama']))}</td><td>${escHtml(teks(w['rombel'], '-'))}</td>${r(_n(x['dibayar']))}${r(_n(x['sisa']))}</tr>');
        }
        if (bl.isEmpty) b.write('<tr><td colspan="5" class="c">Semua sudah lunas.</td></tr>');
        b.write('</tbody></table>'
            '<table class="sd"><thead><tr><th colspan="5" class="okh">Sudah lunas (${sd.length} siswa)</th></tr>'
            '<tr><th>No</th><th>Nama</th><th>Rombel</th><th>Dibayar</th><th>Lunas tgl</th></tr></thead><tbody>');
        for (var k = 0; k < sd.length; k++) {
          final x = sd[k], w = peta(x['siswa']);
          b.write('<tr><td class="c">${k + 1}</td><td>${escHtml(teks(w['nama']))}${_n(x['keringanan']) > 0 ? ' <span class="ket">(keringanan ${rp(_n(x['keringanan']))})</span>' : ''}</td>'
              '<td>${escHtml(teks(w['rombel'], '-'))}</td>${r(_n(x['dibayar']))}<td class="c">${escHtml(_tgl(x['lunasPada']))}</td></tr>');
        }
        if (sd.isEmpty) b.write('<tr><td colspan="5" class="c">Belum ada.</td></tr>');
        b.write('</tbody></table>');
      }
      if (_hanyaTunggakan) b.write('<p class="info">Catatan: dicetak dengan pilihan "hanya siswa yang masih menunggak", sehingga siswa yang sudah lunas semua tagihannya tidak tercantum.</p>');
    }
    b.write('<table class="ttd"><tr><td>Mengetahui,<br>Kepala ${escHtml(teks(l['nama'], 'PKBM'))}<br><br><br><br><b><u>${escHtml(teks(l['kepala'], '..............................'))}</u></b></td>'
        '<td>${tanggalIni()}<br>Bendahara<br><br><br><br>(..............................)</td></tr></table>');
    if (_lengkap) {
      for (final s in siswa) {
        b.write(mutasiSiswaHtml(s, l, periode, baru: true, keperluan: _keperluan));
      }
    }
    return dokumenA4(b.toString(), _cssMutasi);
  }

  Future<void> _cetak(Map<String, dynamic> d) async {
    final n = daftar(d['siswa']).length;
    if (_lengkap &&
        n > 150 &&
        !await konfirmasi(context, 'Dokumen besar', '$n siswa dengan mutasi lengkap (±$n halaman) bisa lama dibuat. Lanjutkan, atau batalkan lalu pilih per rombel / ringkasan saja.',
            ya: 'Lanjutkan')) {
      return;
    }
    if (!mounted) return;
    await htmlKePdf(context, nama: 'Mutasi_Tagihan_${_lengkap ? 'lengkap' : 'ringkasan'}_${teks(d['tanggal'])}.pdf', args: [_t, _html(d)]);
  }

  Future<void> _pilihRentang() async {
    final kini = DateTime.now();
    final r = await showDateRangePicker(
      context: context,
      firstDate: DateTime(kini.year - 6),
      lastDate: DateTime(kini.year + 1, 12, 31),
      initialDateRange: _rentang ?? DateTimeRange(start: DateTime(kini.year, kini.month - 5, 1), end: kini),
      helpText: 'Periode mutasi',
    );
    if (r != null && mounted) {
      setState(() {
        _rentang = r;
        _v++;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Mutasi tagihan semua siswa')),
      body: Muatan<Map<String, dynamic>>(
        key: ValueKey('$_v|$_rombel|$_hanyaTunggakan'),
        muat: () async => peta(await Api.instance(
            'waStafTagihanMutasiMassal',
            [
              _t,
              {
                if (_rombel.isNotEmpty) 'idRombel': _rombel,
                if (_hanyaTunggakan) 'hanyaTunggakan': true,
                if (_rentang != null) 'dari': tglIso(_rentang!.start),
                if (_rentang != null) 'sampai': tglIso(_rentang!.end),
              }
            ],
            const Duration(minutes: 5))),
        bangun: (context, d, segarkan) {
          final siswa = daftar(d['siswa']).map(peta).toList();
          final rombel = daftar(d['rombel']).map(peta).toList();
          final sisa = siswa.fold<num>(0, (a, s) => a + _n(s['sisaTagihan']));
          final nunggak = siswa.where((s) => _n(s['sisaTagihan']) > 0).length;
          return ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 32), children: [
            DropdownButtonFormField<String>(
              isExpanded: true,
              initialValue: rombel.any((r) => teks(r['id']) == _rombel) ? _rombel : '',
              decoration: const InputDecoration(labelText: 'Rombel', isDense: true),
              items: [
                const DropdownMenuItem(value: '', child: Text('Semua rombel (global PKBM)')),
                for (final r in rombel) DropdownMenuItem(value: teks(r['id']), child: Text(teks(r['nama']), overflow: TextOverflow.ellipsis)),
              ],
              onChanged: (v) => setState(() => _rombel = v ?? ''),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: _hanyaTunggakan,
              onChanged: (v) => setState(() => _hanyaTunggakan = v),
              title: const Text('Hanya siswa yang masih menunggak'),
              subtitle: const Text('Matikan untuk laporan lengkap (termasuk siswa yang sudah lunas)'),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: _rinciTagihan,
              onChanged: (v) => setState(() => _rinciTagihan = v),
              title: const Text('Rincian per tagihan: siapa yang belum & sudah membayar'),
              subtitle: const Text('Untuk laporan rapat / yayasan'),
            ),
            Wrap(spacing: 8, runSpacing: 6, children: [
              ChoiceChip(
                  label: const Text('Seluruh periode'),
                  selected: _rentang == null,
                  onSelected: (_) => setState(() {
                        _rentang = null;
                        _v++;
                      })),
              ChoiceChip(
                label: Text(_rentang == null ? 'Pilih tanggal' : '${tglIndo(tglIso(_rentang!.start))} – ${tglIndo(tglIso(_rentang!.end))}'),
                selected: _rentang != null,
                onSelected: (_) => _pilihRentang(),
              ),
            ]),
            const SizedBox(height: 8),
            DropdownButtonFormField<String>(
              isExpanded: true,
              initialValue: _keperluan,
              decoration: const InputDecoration(labelText: 'Keperluan cetak (opsional)', isDense: true),
              items: [for (final k in kKeperluanMutasi) DropdownMenuItem(value: k, child: Text(k.isEmpty ? '— tidak dicantumkan —' : k))],
              onChanged: (v) => setState(() => _keperluan = v ?? ''),
            ),
            const SizedBox(height: 8),
            const Text('Isi PDF', style: TextStyle(fontWeight: FontWeight.w700)),
            const SizedBox(height: 6),
            SegmentedButton<bool>(
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(value: true, label: Text('Ringkasan + mutasi tiap siswa')),
                ButtonSegment(value: false, label: Text('Ringkasan saja')),
              ],
              selected: {_lengkap},
              onSelectionChanged: (v) => setState(() => _lengkap = v.first),
            ),
            const SizedBox(height: 12),
            Card(
              color: cs.primaryContainer,
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Text(siswa.isEmpty
                    ? 'Tidak ada siswa bertagihan sesuai pilihan.'
                    : '${siswa.length} siswa bertagihan · $nunggak masih menunggak · total sisa ${rp(sisa)}\n'
                        'PDF: ikhtisar, ringkasan per rombel, daftar siswa beserta rincian tagihannya, ringkasan per nama tagihan${_rinciTagihan ? ', rincian siapa yang belum & sudah membayar per tagihan' : ''}${_lengkap ? ', lalu mutasi tiap siswa di halaman tersendiri' : ''}.'),
              ),
            ),
            const SizedBox(height: 8),
            FilledButton.icon(onPressed: siswa.isEmpty ? null : () => _cetak(d), icon: const Icon(Icons.print_outlined), label: const Text('Cetak PDF')),
            const SizedBox(height: 12),
            for (final s in siswa.take(300))
              ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: Text(teks(peta(s['wb'])['nama'])),
                subtitle: Text('${teks(peta(s['wb'])['rombel'], '-')} · ${daftar(s['tagihan']).length} tagihan · ${daftar(s['mutasi']).length} mutasi'),
                trailing: Text(_n(s['sisaTagihan']) > 0 ? rp(s['sisaTagihan']) : 'Lunas', style: TextStyle(fontWeight: FontWeight.w700, color: _n(s['sisaTagihan']) > 0 ? cs.error : Colors.green)),
                onTap: () => bukaMutasiTagihan(context, teks(peta(s['wb'])['id']), nama: teks(peta(s['wb'])['nama'])),
              ),
            if (siswa.length > 300) Text('… dan ${siswa.length - 300} siswa lain (semua ikut tercetak).', style: const TextStyle(fontSize: 12.5)),
          ]);
        },
      ),
    );
  }
}
