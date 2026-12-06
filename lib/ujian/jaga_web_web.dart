import 'dart:async';
import 'dart:js_interop';

import 'package:flutter/services.dart';
import 'package:web/web.dart' as web;

/// v1.114.0: penjaga ujian lewat browser (masa ujian dengan perangkat 'APK+Web').
/// Menyesuaikan aturan APK dengan karakteristik web:
/// - pindah tab / meminimalkan browser / mengunci layar (visibilitychange)      -> 'web_tab'
/// - jendela lain mengambil fokus > 3 detik (blur tanpa pindah tab)              -> 'web_fokus'
/// - keluar dari layar penuh (fullscreenchange)                                  -> 'web_layar_penuh'
/// - jendela diperkecil > 25% lebarnya (layar terbagi / jendela berdampingan)     -> 'web_ukuran'
/// Salin teks, menu klik kanan, dan pintasan cetak/simpan diblokir selama ujian.
/// Browser tidak bisa mencegah tangkapan layar: itu batas yang disampaikan ke siswa.
class JagaWeb {
  JagaWeb._();
  static void Function(String jenis)? _lapor;
  static final List<void Function()> _lepas = [];
  static Timer? _tungguFokus;
  static double _lebarAwal = 0;
  static bool _aktif = false;

  static bool get layarPenuh => web.document.fullscreenElement != null;

  static Future<void> mintaLayarPenuh() async {
    if (layarPenuh) return;
    try {
      await web.document.documentElement?.requestFullscreen().toDart;
    } catch (_) {}
  }

  static Future<void> keluarLayarPenuh() async {
    if (!layarPenuh) return;
    try {
      await web.document.exitFullscreen().toDart;
    } catch (_) {}
  }

  static void _pasang(web.EventTarget t, String jenis, void Function(web.Event e) f) {
    final js = ((web.Event e) => f(e)).toJS;
    t.addEventListener(jenis, js);
    _lepas.add(() => t.removeEventListener(jenis, js));
  }

  static void mulai(void Function(String jenis) lapor) {
    henti();
    _aktif = true;
    _lapor = lapor;
    _lebarAwal = web.window.innerWidth.toDouble();
    try {
      BrowserContextMenu.disableContextMenu();
    } catch (_) {}
    _pasang(web.document, 'visibilitychange', (_) {
      if (_aktif && web.document.visibilityState == 'hidden') {
        _tungguFokus?.cancel();
        _lapor?.call('web_tab');
      }
    });
    _pasang(web.window, 'blur', (_) {
      _tungguFokus?.cancel();
      _tungguFokus = Timer(const Duration(seconds: 3), () {
        if (_aktif && web.document.visibilityState != 'hidden' && !web.document.hasFocus()) _lapor?.call('web_fokus');
      });
    });
    _pasang(web.window, 'focus', (_) => _tungguFokus?.cancel());
    _pasang(web.document, 'fullscreenchange', (_) {
      if (_aktif && !layarPenuh) _lapor?.call('web_layar_penuh');
    });
    _pasang(web.window, 'resize', (_) {
      final l = web.window.innerWidth.toDouble();
      if (l > _lebarAwal) _lebarAwal = l;   // diperbesar: jadikan acuan baru
      if (_aktif && _lebarAwal > 0 && l < _lebarAwal * 0.75) {
        _lebarAwal = l;   // satu laporan per kali diperkecil
        _lapor?.call('web_ukuran');
      }
    });
    for (final j in ['copy', 'cut', 'contextmenu', 'dragstart', 'selectstart']) {
      _pasang(web.document, j, (e) => e.preventDefault());
    }
    _pasang(web.document, 'keydown', (e) {
      final k = e as web.KeyboardEvent;
      final kunci = k.key.toLowerCase();
      // Ctrl/Cmd + P (cetak), S (simpan), U (sumber), C/X (salin); F12 / Ctrl+Shift+I (alat pengembang)
      if (((k.ctrlKey || k.metaKey) && ['p', 's', 'u', 'c', 'x'].contains(kunci)) || kunci == 'f12' || ((k.ctrlKey || k.metaKey) && k.shiftKey && ['i', 'j', 'c'].contains(kunci))) {
        e.preventDefault();
      }
    });
  }

  static void henti() {
    _aktif = false;
    _tungguFokus?.cancel();
    for (final f in _lepas) {
      f();
    }
    _lepas.clear();
    _lapor = null;
    try {
      BrowserContextMenu.enableContextMenu();
    } catch (_) {}
  }

  static String namaBrowser() {
    final ua = web.window.navigator.userAgent;
    String b = 'Browser';
    if (ua.contains('Edg/')) {
      b = 'Edge';
    } else if (ua.contains('OPR/')) {
      b = 'Opera';
    } else if (ua.contains('Chrome/')) {
      b = 'Chrome';
    } else if (ua.contains('Firefox/')) {
      b = 'Firefox';
    } else if (ua.contains('Safari/')) {
      b = 'Safari';
    }
    final os = ua.contains('Android')
        ? 'Android'
        : ua.contains('iPhone') || ua.contains('iPad')
            ? 'iOS'
            : ua.contains('Windows')
                ? 'Windows'
                : ua.contains('Mac OS')
                    ? 'macOS'
                    : ua.contains('Linux')
                        ? 'Linux'
                        : '';
    return 'Web $b${os.isEmpty ? '' : ' ($os)'}';
  }
}
