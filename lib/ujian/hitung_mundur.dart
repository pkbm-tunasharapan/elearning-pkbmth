import 'dart:async';

import 'package:flutter/material.dart';

import '../widgets.dart';

/// v1.124.4: status waktu ujian yang hidup (selaras dengan slot Masa Ujian):
/// hari H sebelum mulai -> "Dibuka dalam Hj MMm SSd" (hijau), lalu "Berlangsung" (biru), "Selesai" (abu);
/// hari lain sebelum mulai -> "Akan datang".
class LencanaWaktuUjian extends StatefulWidget {
  const LencanaWaktuUjian({super.key, required this.mulaiMs, required this.akhirMs});
  final int mulaiMs, akhirMs;

  @override
  State<LencanaWaktuUjian> createState() => _LencanaWaktuUjianState();
}

class _LencanaWaktuUjianState extends State<LencanaWaktuUjian> {
  Timer? _t;

  @override
  void initState() {
    super.initState();
    _t = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _t?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final kini = DateTime.now();
    final mulai = DateTime.fromMillisecondsSinceEpoch(widget.mulaiMs);
    final ms = kini.millisecondsSinceEpoch;
    String label;
    Color warna;
    if (ms > widget.akhirMs) {
      label = 'Selesai';
      warna = Colors.blueGrey.shade600;
      _t?.cancel();
    } else if (ms >= widget.mulaiMs) {
      label = 'Berlangsung';
      warna = Colors.blue.shade700;
    } else if (kini.year == mulai.year && kini.month == mulai.month && kini.day == mulai.day) {
      final s = (widget.mulaiMs - ms) ~/ 1000;
      String d2(int v) => v.toString().padLeft(2, '0');
      label = 'Dibuka dalam ${s ~/ 3600}j ${d2(s % 3600 ~/ 60)}m ${d2(s % 60)}d';
      warna = Colors.green.shade700;
    } else {
      label = 'Akan datang';
      warna = Colors.grey.shade700;
    }
    return ConstrainedBox(constraints: const BoxConstraints(maxWidth: 130), child: Lencana(label, warna: warna));
  }
}
