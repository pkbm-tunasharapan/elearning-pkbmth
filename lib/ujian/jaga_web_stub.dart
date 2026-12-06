/// v1.114.0: penjaga ujian lewat browser. Versi non-web: tidak melakukan apa pun.
class JagaWeb {
  JagaWeb._();
  static bool get layarPenuh => true;
  static Future<void> mintaLayarPenuh() async {}
  static Future<void> keluarLayarPenuh() async {}
  static void mulai(void Function(String jenis) lapor) {}
  static void henti() {}
  static String namaBrowser() => '';
}
