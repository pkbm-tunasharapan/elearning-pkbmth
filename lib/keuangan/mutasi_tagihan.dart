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

  String _tgl(dynamic s) => teks(s).isEmpty ? '-' : tglIndo(teks(s));

  String _html(Map<String, dynamic> d) {
    final l = peta(d['lembaga']), w = peta(d['wb']);
    final tag = daftar(d['tagihan']).map(peta).toList(), mut = daftar(d['mutasi']).map(peta).toList();
    String r(dynamic v) => '<td class="r">${_n(v) == 0 ? '-' : rp(v)}</td>';
    final periode = teks(d['dari']).isEmpty && teks(d['sampai']).isEmpty ? 'Seluruh periode' : '${_tgl(d['dari'])} s.d. ${teks(d['sampai']).isEmpty ? _tgl(d['tanggal']) : _tgl(d['sampai'])}';
    final b = StringBuffer('<div class="kop"><div class="lb">${escHtml(teks(l['nama'], 'PKBM'))}</div><div>NPSN ${escHtml(teks(l['npsn']))} · ${escHtml(teks(l['alamat']))}</div></div>'
        '<h2>MUTASI TAGIHAN WARGA BELAJAR</h2>'
        '<table class="ring"><tr><td>Nama</td><td>: <b>${escHtml(teks(w['nama']))}</b></td><td>Periode</td><td>: ${escHtml(periode)}</td></tr>'
        '<tr><td>Rombel</td><td>: ${escHtml(teks(w['rombel'], '-'))}</td><td>Dicetak</td><td>: ${tanggalIni()}</td></tr>'
        '<tr><td>NISN</td><td>: ${escHtml(teks(w['nisn'], '-'))}</td><td>Sisa tagihan</td><td>: <b>${rp(d['sisaTagihan'])}</b></td></tr></table>');
    b.write(
        '<h3>A. Data tagihan</h3><table><thead><tr><th>No</th><th>Nama tagihan</th><th>Terbit</th><th>Jatuh tempo</th><th>Jumlah</th><th>Dibayar</th><th>Keringanan</th><th>Sisa</th><th>Status</th></tr></thead><tbody>');
    num tj = 0, td = 0, tk = 0, ts = 0;
    for (var i = 0; i < tag.length; i++) {
      final t = tag[i];
      tj += _n(t['jumlah']);
      td += _n(t['dibayar']);
      tk += _n(t['keringanan']);
      ts += _n(t['sisa']);
      b.write('<tr><td class="c">${i + 1}</td><td>${escHtml(teks(t['nama']))}</td><td class="c">${escHtml(_tgl(t['terbit']))}</td><td class="c">${escHtml(_tgl(t['jatuhTempo']))}</td>'
          '${r(t['jumlah'])}${r(t['dibayar'])}${r(t['keringanan'])}${r(t['sisa'])}<td>${escHtml(teks(t['status']))}</td></tr>');
    }
    if (tag.isEmpty) b.write('<tr><td colspan="9" class="c">Tidak ada tagihan aktif.</td></tr>');
    b.write('<tr class="sub"><td colspan="4">Jumlah</td>${r(tj)}${r(td)}${r(tk)}${r(ts)}<td></td></tr></tbody></table>');
    b.write(
        '<h3>B. Mutasi</h3><table><thead><tr><th>No</th><th>Tanggal</th><th>Keterangan</th><th>Referensi</th><th>Tagihan (debit)</th><th>Bayar / keringanan (kredit)</th><th>Saldo tunggakan</th></tr></thead><tbody>'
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
    const css = 'h2{text-align:center;font-size:13pt;margin:4px 0 8px}h3{font-size:10.5pt;margin:12px 0 4px}table{border-collapse:collapse;width:100%}'
        'th,td{border:1px solid #555;padding:3px 5px;font-size:9pt}th{font-weight:bold;background:#eee}tr{page-break-inside:avoid}thead{display:table-header-group}'
        '.r{text-align:right;white-space:nowrap}.c{text-align:center;white-space:nowrap}.ref{font-size:7.5pt;color:#444}.sub td{font-weight:bold;background:#f5f5f5}'
        '.kop{text-align:center;border-bottom:2px solid #333;padding-bottom:6px;margin-bottom:8px}.lb{font-size:14pt;font-weight:bold}.info{font-size:8.5pt;margin:6px 0}'
        '.ring td{border:none;padding:2px 4px;font-size:10pt}.ttd{width:100%;margin-top:18px}.ttd td{border:none;text-align:center;vertical-align:top;font-size:10pt}';
    return dokumenA4(b.toString(), css);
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
              const JudulBagian('Data tagihan'),
              if (tag.isEmpty) const Kosong(pesan: 'Tidak ada tagihan aktif.'),
              if (tag.isNotEmpty)
                Card(
                  child: Column(children: [
                    for (final t in tag)
                      ListTile(
                        dense: true,
                        title: Text(teks(t['nama'])),
                        subtitle: Text('${rp(t['jumlah'])} · dibayar ${rp(t['dibayar'])}${_n(t['keringanan']) > 0 ? ' · keringanan ${rp(t['keringanan'])}' : ''}'
                            '${teks(t['jatuhTempo']).isEmpty ? '' : ' · tempo ${tglIndo(teks(t['jatuhTempo']))}'}'),
                        trailing: Lencana(teks(t['status']) == 'Lunas' ? 'Lunas' : 'Sisa ${rp(t['sisa'])}', warna: teks(t['status']) == 'Lunas' ? Colors.green : cs.error),
                      ),
                  ]),
                ),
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
