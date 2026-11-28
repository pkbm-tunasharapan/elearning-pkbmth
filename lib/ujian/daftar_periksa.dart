import 'package:flutter/material.dart';

import '../api.dart';
import '../berkas.dart';
import '../widgets.dart';

/// v1.97.1: daftar periksa kesiapan pelaksanaan ujian (server: muKesiapanCek_).
/// Butir: {kode, judul, status: ok|peringatan|masalah, ringkas, rinci: [teks], jumlahRinci}.

Color warnaPeriksa(String s) => switch (s) {
      'ok' => Colors.green.shade700,
      'peringatan' => Colors.orange.shade800,
      _ => Colors.red.shade700,
    };

IconData _ikon(String s) => switch (s) {
      'ok' => Icons.check_circle_rounded,
      'peringatan' => Icons.warning_amber_rounded,
      _ => Icons.error_rounded,
    };

const _label = {'ok': 'Aman', 'peringatan': 'Perhatian', 'masalah': 'Masalah'};

class DaftarPeriksaKesiapan extends StatelessWidget {
  const DaftarPeriksaKesiapan({super.key, required this.cek});
  final Map<String, dynamic> cek;

  @override
  Widget build(BuildContext context) {
    if (teks(cek['galat']).isNotEmpty) {
      return Card(child: ListTile(leading: const Icon(Icons.error_outline), title: const Text('Daftar periksa gagal dimuat'), subtitle: Text(teks(cek['galat']))));
    }
    final butir = daftar(cek['butir']).map(peta).toList();
    if (butir.isEmpty) return const SizedBox.shrink();
    final urut = daftar(cek['urut']).map((e) => teks(e)).toList();
    butir.sort((a, b) => urut.indexOf(teks(a['kode'])).compareTo(urut.indexOf(teks(b['kode']))));
    final h = peta(cek['hitung']);
    final siap = cek['siap'] == true;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Card(
        color: (siap ? Colors.green : Colors.red).withValues(alpha: 0.08),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(siap ? 'Siap dilaksanakan' : 'Belum siap dilaksanakan',
                style: TextStyle(fontWeight: FontWeight.w900, fontSize: 16, color: siap ? Colors.green.shade800 : Colors.red.shade800)),
            const SizedBox(height: 6),
            Wrap(spacing: 8, runSpacing: 6, children: [
              for (final s in ['masalah', 'peringatan', 'ok']) Lencana('${_label[s]}: ${h[s] ?? 0}', warna: warnaPeriksa(s)),
            ]),
          ]),
        ),
      ),
      for (final x in butir)
        Card(
          margin: const EdgeInsets.symmetric(vertical: 3),
          child: daftar(x['rinci']).isEmpty
              ? ListTile(
                  dense: true,
                  leading: Icon(_ikon(teks(x['status'])), color: warnaPeriksa(teks(x['status']))),
                  title: Text(teks(x['judul']), style: const TextStyle(fontWeight: FontWeight.w700)),
                  subtitle: Text(teks(x['ringkas'])),
                )
              : ExpansionTile(
                  dense: true,
                  leading: Icon(_ikon(teks(x['status'])), color: warnaPeriksa(teks(x['status']))),
                  title: Text(teks(x['judul']), style: const TextStyle(fontWeight: FontWeight.w700)),
                  subtitle: Text(teks(x['ringkas'])),
                  childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                  expandedCrossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (final r in daftar(x['rinci'])) Padding(padding: const EdgeInsets.only(top: 3), child: Text('• ${teks(r)}', style: const TextStyle(fontSize: 12.5))),
                    if (angka(x['jumlahRinci']) > daftar(x['rinci']).length)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text('... dan ${angka(x['jumlahRinci']) - daftar(x['rinci']).length} lainnya', style: const TextStyle(fontSize: 12, fontStyle: FontStyle.italic)),
                      ),
                  ],
                ),
        ),
    ]);
  }
}

/// Bagian HTML (untuk PDF) daftar periksa.
String htmlDaftarPeriksa(Map<String, dynamic> cek, {String judul = 'Daftar periksa pelaksanaan'}) {
  final butir = daftar(cek['butir']).map(peta).toList();
  if (butir.isEmpty) return '';
  final urut = daftar(cek['urut']).map((e) => teks(e)).toList();
  butir.sort((a, b) => urut.indexOf(teks(a['kode'])).compareTo(urut.indexOf(teks(b['kode']))));
  const w = {'ok': '#15803d', 'peringatan': '#c2410c', 'masalah': '#b91c1c'};
  final b = StringBuffer('<h3>${escHtml(judul)}: ${cek['siap'] == true ? 'SIAP' : 'BELUM SIAP'}</h3>');
  b.write('<table class="g"><tr><th style="width:24px">No</th><th style="width:150px">Butir</th><th style="width:70px">Status</th><th>Keterangan</th></tr>');
  var no = 0;
  for (final x in butir) {
    no++;
    final st = teks(x['status']);
    final rinci = daftar(x['rinci']).map((r) => escHtml(teks(r))).toList();
    final lebih = angka(x['jumlahRinci']) - rinci.length;
    b.write('<tr><td style="text-align:center">$no</td><td>${escHtml(teks(x['judul']))}</td>'
        '<td><b style="color:${w[st] ?? '#111'}">${escHtml(_label[st] ?? st)}</b></td><td>${escHtml(teks(x['ringkas']))}'
        '${rinci.isEmpty ? '' : '<div style="font-size:8.5pt;margin-top:2px">${rinci.join('; ')}${lebih > 0 ? '; ... dan $lebih lainnya' : ''}</div>'}</td></tr>');
  }
  b.write('</table>');
  return b.toString();
}
