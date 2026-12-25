import 'dart:convert';

import '../api.dart' show teks, angka, peta, daftar;

/// v1.184.0 - Sesi Interaktif: bentuk isi empat langkah (cerita & tebakan, pelajari, latihan, penutup), pemeriksaannya, dan kemajuan siswa. Tanpa widget agar mudah diuji.
/// Isi (jsonb di Supabase): masalah, tebak, jelajah, coba, putus, simpul, diskusi, + gambar, takaran, tutor.
const langkahSesi = ['Cerita', 'Pelajari', 'Latihan', 'Penutup'];
const jenisJelajah = {'takaran': 'Geser takaran', 'gambar': 'Buka bagian satu per satu'};
const jenisCoba = {'takaran': 'Hitung takaran', 'urut': 'Susun urutan', 'kelompok': 'Kelompokkan'};
const hasilPutus = {'tepat': 'Menyelesaikan masalah', 'belum': 'Belum menyelesaikan', 'terbuka': 'Tidak ada benar atau salah'};

List<String> daftarTeks(dynamic v) => daftar(v).map((x) => teks(x).trim()).where((x) => x.isNotEmpty).toList();
int hitungKata(String t) => t.trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).length;
Map<String, dynamic> salinIsi(Map<String, dynamic> m) => Map<String, dynamic>.from(jsonDecode(jsonEncode(m)) as Map);

/// Dua besaran dengan rasio acuan (mis. 2 sirup : 6 air).
class Takaran {
  Takaran(Map<String, dynamic> m)
      : namaA = teks(m['namaA'], 'A'),
        namaB = teks(m['namaB'], 'B'),
        satuan = teks(m['satuan']),
        acuanA = angka(m['acuanA']),
        acuanB = angka(m['acuanB']),
        awalA = angka(m['awalA']),
        awalB = angka(m['awalB']),
        maksA = angka(m['maksA']),
        maksB = angka(m['maksB']),
        labelAcuan = teks(m['labelAcuan'], 'Acuan'),
        labelAwal = teks(m['labelAwal'], 'Sekarang'),
        lebih = teks(m['lebih'], '${teks(m['namaA'], 'A')} terlalu banyak'),
        kurang = teks(m['kurang'], '${teks(m['namaA'], 'A')} terlalu sedikit'),
        sama = teks(m['sama'], 'Sama dengan acuan');
  final String namaA, namaB, satuan, labelAcuan, labelAwal, lebih, kurang, sama;
  final int acuanA, acuanB, awalA, awalB, maksA, maksB;

  /// > 0: A lebih banyak daripada acuan; < 0: lebih sedikit; 0: rasionya sama.
  int banding(int a, int b) => (a * acuanB).compareTo(b * acuanA);

  /// Temuan pada langkah Jelajahi; '' bila persis acuan (belum dianggap menemukan apa pun).
  String temuan(int a, int b) {
    final c = banding(a, b);
    return c > 0 ? 'lebih' : (c < 0 ? 'kurang' : (a == acuanA ? '' : 'sama'));
  }

  String label(String temuan) => temuan == 'lebih' ? lebih : (temuan == 'kurang' ? kurang : sama);
  bool get bisaSama => [for (var a = 1; a <= maksA; a++) if (a != acuanA && a * acuanB % acuanA == 0 && a * acuanB ~/ acuanA <= maksB) a].isNotEmpty;

  /// Pesanan: {'a': 3} = A diketahui, dicari B; {'b': 24} = sebaliknya. 0 bila tidak bulat.
  int jawaban(Map<String, dynamic> p) {
    final a = angka(p['a']), b = angka(p['b']);
    if (a > 0) return a * acuanB % acuanA == 0 ? a * acuanB ~/ acuanA : 0;
    return b > 0 && b * acuanA % acuanB == 0 ? b * acuanA ~/ acuanB : 0;
  }
}

/// Kesalahan isi dalam bahasa yang bisa ditindaklanjuti tutor. Kosong = siap diterbitkan.
List<String> periksaIsi(Map<String, dynamic> isi) {
  final g = <String>[];
  void wajib(String bagian, String kunci, String label) {
    if (teks(peta(isi[bagian])[kunci]).trim().isEmpty) g.add('$label belum diisi.');
  }

  wajib('masalah', 'judul', 'Judul cerita');
  if (daftarTeks(peta(isi['masalah'])['isi']).isEmpty) g.add('Cerita belum diisi.');
  wajib('tebak', 'tanya', 'Pertanyaan tebakan');
  wajib('tebak', 'jawab', 'Penjelasan sesudah menebak');
  if (daftarTeks(peta(isi['tebak'])['pilihan']).length < 2) g.add('Tebakan perlu paling sedikit 2 pilihan.');

  final j = peta(isi['jelajah']), c = peta(isi['coba']);
  wajib('jelajah', 'judul', 'Judul langkah Pelajari');
  wajib('coba', 'judul', 'Judul langkah Latihan');
  if (!jenisJelajah.containsKey(teks(j['jenis']))) g.add('Jenis kegiatan Pelajari belum dipilih.');
  if (!jenisCoba.containsKey(teks(c['jenis']))) g.add('Jenis kegiatan Latihan belum dipilih.');
  if (teks(j['jenis']) == 'gambar') {
    final t = daftar(j['titik']).map(peta).toList();
    if (t.length < 2) g.add('Pelajari perlu paling sedikit 2 kartu.');
    if (t.any((x) => teks(x['nama']).trim().isEmpty || teks(x['isi']).trim().isEmpty)) g.add('Setiap kartu perlu nama dan penjelasan.');
    if (t.map((x) => teks(x['id'])).toSet().length != t.length) g.add('Ada dua kartu yang memakai titik gambar yang sama.');
  }
  if (teks(j['jenis']) == 'takaran' || teks(c['jenis']) == 'takaran') {
    final t = Takaran(peta(isi['takaran']));
    if ([t.acuanA, t.acuanB, t.awalA, t.awalB, t.maksA, t.maksB].any((x) => x < 1) || t.maksA > 100 || t.maksB > 100) {
      g.add('Angka takaran harus 1 sampai 100.');
    } else {
      if (t.awalA > t.maksA || t.awalB > t.maksB) g.add('Takaran awal melebihi batas geseran.');
      if (!t.bisaSama) g.add('Dengan batas geseran ini, siswa tidak bisa menemukan takaran lain yang rasionya sama. Naikkan batasnya.');
      if (teks(c['jenis']) == 'takaran') {
        final p = daftar(c['pesanan']).map(peta).toList();
        if (p.isEmpty) g.add('Latihan perlu paling sedikit 1 soal takaran.');
        if (p.any((x) => t.jawaban(x) < 1)) g.add('Ada soal takaran yang jawabannya bukan bilangan bulat.');
      }
    }
  }
  if (teks(c['jenis']) == 'urut' && daftarTeks(c['urutan']).length < 3) g.add('Susun urutan perlu paling sedikit 3 kejadian.');
  if (teks(c['jenis']) == 'kelompok') {
    final k = daftarTeks(c['kelompok']), b = daftar(c['benda']).map(peta).toList();
    if (k.length < 2) g.add('Kelompokkan perlu paling sedikit 2 kelompok.');
    if (b.length < 3) g.add('Kelompokkan perlu paling sedikit 3 benda.');
    if (b.any((x) => teks(x['nama']).trim().isEmpty || !k.contains(teks(x['kelompok']).trim()))) g.add('Setiap benda perlu nama dan kelompok yang tersedia.');
    if (b.any((x) => teks(x['alasan']).trim().isEmpty)) g.add('Setiap benda perlu alasan jawabannya.');
  }

  wajib('putus', 'judul', 'Pertanyaan penutup');
  final p = daftar(peta(isi['putus'])['pilihan']).map(peta).toList();
  if (p.length < 2) g.add('Penutup perlu paling sedikit 2 tindakan.');
  if (p.any((x) => teks(x['teks']).trim().isEmpty || teks(x['akibat']).trim().isEmpty)) g.add('Setiap tindakan perlu nama dan akibat.');
  if (p.isNotEmpty && !p.any((x) => teks(x['hasil']) == 'tepat' || teks(x['hasil']) == 'terbuka')) g.add('Paling sedikit satu tindakan harus menyelesaikan masalah.');
  if (daftarTeks(peta(isi['simpul'])['rangkuman']).isEmpty) g.add('Rangkuman belum diisi.');
  wajib('diskusi', 'tanya', 'Pertanyaan diskusi');
  return g;
}

/// Hal yang tidak menghalangi penerbitan tetapi biasanya membuat siswa bingung. Ditampilkan kepada tutor dan dikirim ke AI saat memeriksa ulang.
List<String> saranIsi(Map<String, dynamic> isi) {
  final g = <String>[];
  for (final (i, t) in daftarTeks(peta(isi['masalah'])['isi']).indexed) {
    if (hitungKata(t) > 60) g.add('Paragraf ${i + 1} pada cerita terlalu panjang (${hitungKata(t)} kata). Pendekkan sampai 60 kata.');
  }
  final c = peta(isi['coba']);
  if (teks(c['jenis']) == 'kelompok') {
    for (final x in daftar(c['benda']).map(peta)) {
      final a = teks(x['alasan']).trim(), nama = teks(x['nama']);
      if (a.contains('?') || RegExp(r'^(perhatikan|pikirkan|cek|lihat|nilai|pertimbangkan|coba)\b', caseSensitive: false).hasMatch(a)) {
        g.add('Alasan untuk "$nama" masih berupa petunjuk. Tulis penjelasan mengapa jawabannya benar.');
      }
      if (teks(x['petunjuk']).trim().isEmpty) g.add('"$nama" belum punya petunjuk untuk siswa yang salah menjawab.');
    }
  }
  if (teks(peta(isi['jelajah'])['jenis']) == 'gambar') {
    for (final x in daftar(peta(isi['jelajah'])['titik']).map(peta)) {
      if (teks(x['catatan']).trim().isEmpty) g.add('Kartu "${teks(x['nama'])}" belum punya contoh.');
    }
  }
  return g;
}

/// Kemajuan satu siswa pada satu sesi.
class KeadaanSesi {
  KeadaanSesi(this.isi) {
    final t = Takaran(peta(isi['takaran']));
    a = t.awalA < 1 ? 1 : t.awalA;
    b = t.awalB < 1 ? 1 : t.awalB;
    takar = List.filled(pesanan.length, 0);
  }

  final Map<String, dynamic> isi;
  int st = 0, maju = 0, tebak = -1, a = 1, b = 1, baris = 0, benda = 0, p = -1, p1 = -1;
  Set<String> temu = {};
  List<String> buka = [];
  List<int> takar = [], urut = [];
  bool cek = false;

  /// Latihan mengelompokkan: soal ini sudah dijawab benar, alasannya sedang tampil.
  bool terjawab = false;

  /// Pernah menyelesaikan masalah di Penutup. Tidak kembali false bila siswa mencoba tindakan lain sesudahnya.
  bool selesai = false;

  /// Nilai kemajuan untuk server: 6 = selesai (membuka diskusi dengan syarat ringan), selain itu langkah terjauh 0-3.
  int get majuServer => selesai ? 6 : maju;

  /// Umpan balik sesaat, tidak disimpan. Diawali '+' bila benar dan '-' bila belum.
  String pesan = '';

  Map<String, dynamic> get _coba => peta(isi['coba']);
  String get jelajah => teks(peta(isi['jelajah'])['jenis']);
  String get coba => teks(_coba['jenis']);
  Takaran get takaran => Takaran(peta(isi['takaran']));
  List<Map<String, dynamic>> get titik => daftar(peta(isi['jelajah'])['titik']).map(peta).toList();
  List<Map<String, dynamic>> get pesanan => coba == 'takaran' ? daftar(_coba['pesanan']).map(peta).toList() : const [];
  List<String> get urutan => daftarTeks(_coba['urutan']);
  List<String> get kelompok => daftarTeks(_coba['kelompok']);
  List<Map<String, dynamic>> get bendaBenda => coba == 'kelompok' ? daftar(_coba['benda']).map(peta).toList() : const [];
  List<String> get pilihanTebak => daftarTeks(peta(isi['tebak'])['pilihan']);
  List<Map<String, dynamic>> get pilihanPutus => daftar(peta(isi['putus'])['pilihan']).map(peta).toList();

  /// Urutan tampil yang acak tetapi tetap (sama setiap dibuka), dan tidak pernah sudah benar dari awal.
  List<int> get acak {
    final n = urutan.length;
    var langkah = n ~/ 2 + 1;
    while (n > 2 && langkah.gcd(n) != 1) {
      langkah++;
    }
    return [for (var i = 0; i < n; i++) (i * langkah + n ~/ 2) % n];
  }

  Map<String, dynamic> toJson() => {
        'st': st, 'maju': maju, 'tebak': tebak, 'a': a, 'b': b, 'temu': temu.toList(), 'buka': buka, 'takar': takar, 'cek': cek,
        'baris': baris, 'urut': urut, 'benda': benda, 'p': p, 'p1': p1, 'selesai': selesai,
      };

  /// Membaca simpanan. Nilai yang tidak cocok lagi dengan isi (mis. tutor mengubah jumlah pilihan) dikosongkan, sisanya dipertahankan.
  factory KeadaanSesi.dari(Map<String, dynamic> isi, Map<String, dynamic> d) {
    final k = KeadaanSesi(isi);
    if (d.isEmpty) return k;
    int indeks(dynamic v, int n) => v is num && v >= 0 && v < n ? v.toInt() : -1;
    k.maju = angka(d['maju']).clamp(0, 3);
    k.st = angka(d['st']).clamp(0, k.maju);
    k.tebak = indeks(d['tebak'], k.pilihanTebak.length);
    final t = k.takaran;
    if (angka(d['a']) >= 1 && angka(d['a']) <= t.maksA) k.a = angka(d['a']);
    if (angka(d['b']) >= 1 && angka(d['b']) <= t.maksB) k.b = angka(d['b']);
    k.temu = daftarTeks(d['temu']).where((x) => const {'lebih', 'kurang', 'sama'}.contains(x)).toSet();
    final id = k.titik.map((x) => teks(x['id'])).toSet();
    k.buka = daftarTeks(d['buka']).where(id.contains).toList();
    final tk = daftar(d['takar']).map(angka).toList();
    if (tk.length == k.takar.length) {
      k.takar = tk;
      k.cek = d['cek'] == true;
      k.baris = tk.isEmpty ? 0 : angka(d['baris']).clamp(0, tk.length - 1);
    }
    final u = daftar(d['urut']).map(angka).toList();
    if (u.length <= k.urutan.length) k.urut = [for (var i = 0; i < u.length; i++) i];
    k.benda = angka(d['benda']).clamp(0, k.bendaBenda.length);
    k.p = indeks(d['p'], k.pilihanPutus.length);
    k.p1 = indeks(d['p1'], k.pilihanPutus.length);
    k.selesai = d['selesai'] == true;
    return k;
  }

  /// Yang masih harus dikerjakan di langkah [s]; '' bila boleh lanjut.
  String kurang(int s) => switch (s) {
        0 => tebak < 0 ? 'Pilih satu jawaban dulu. Tidak apa-apa bila keliru.' : '',
        1 => jelajah == 'takaran' ? (temu.length < 3 ? 'Temukan ketiga rasa atau keadaan di atas dulu.' : '') : (buka.toSet().length < titik.length ? 'Buka semua kartu dulu.' : ''),
        2 => switch (coba) {
            'takaran' => cek && [for (var i = 0; i < pesanan.length; i++) i].every(takarBenar) ? '' : 'Isi semua takaran sampai tepat.',
            'urut' => urut.length < urutan.length ? 'Selesaikan dulu urutannya.' : '',
            _ => benda < bendaBenda.length ? 'Jawab semua soal dulu.' : '',
          },
        _ => selesai ? '' : (p < 0 ? 'Pilih satu tindakan.' : 'Masalahnya belum selesai. Coba tindakan lain.'),
      };

  bool takarBenar(int i) => takar[i] > 0 && takar[i] == takaran.jawaban(pesanan[i]);

  /// Petunjuk untuk takaran yang belum tepat; menunjukkan letak kekeliruan tanpa memberi jawabannya.
  String petunjukTakar(int i) {
    if (takar[i] < 1) return 'Belum diisi.';
    final t = takaran, x = pesanan[i], a = angka(x['a']);
    final selisih = t.acuanB - t.acuanA;
    if ((a > 0 && takar[i] == a + selisih) || (a < 1 && takar[i] == angka(x['b']) - selisih)) {
      return 'Anda memakai selisih yang sama seperti ${t.acuanA} dan ${t.acuanB}. Selisih sama belum tentu rasionya sama. Untuk 1 bagian ${t.namaA.toLowerCase()}, berapa bagian ${t.namaB.toLowerCase()}?';
    }
    final c = a > 0 ? t.banding(a, takar[i]) : t.banding(takar[i], angka(x['b']));
    return '${t.label(c > 0 ? 'lebih' : 'kurang')}. Bandingkan lagi dengan ${t.acuanA} : ${t.acuanB}.';
  }

  void geser({int? a, int? b}) {
    this.a = a ?? this.a;
    this.b = b ?? this.b;
    final t = takaran.temuan(this.a, this.b);
    if (t.isNotEmpty) temu.add(t);
  }

  void bukaTitik(String id) {
    // yang terakhir dibuka ada di ujung (ditandai pada gambar)
    buka.remove(id);
    buka.add(id);
  }

  void isiTakar(int i, int n) {
    takar[i] = n.clamp(0, 999);
    baris = i;
    cek = false;
  }

  void pilihUrut(int i) {
    if (i == urut.length) {
      urut.add(i);
      pesan = '';
    } else {
      pesan = urut.isEmpty ? '-Belum. Mana yang harus terjadi paling awal?' : '-Belum. Apa yang terjadi tepat sesudah kejadian terakhir di atas?';
    }
  }

  void pilihKelompok(String nama) {
    if (terjawab || benda >= bendaBenda.length) return;
    final x = bendaBenda[benda], petunjuk = teks(x['petunjuk']).trim();
    terjawab = teks(x['kelompok']).trim() == nama;
    pesan = terjawab ? '+${teks(x['alasan'])}' : '-${petunjuk.isEmpty ? 'Belum tepat. Coba pilihan lain.' : 'Belum tepat. $petunjuk'}';
  }

  /// Soal berikutnya; hanya sesudah soal ini benar, supaya alasannya sempat dibaca.
  void soalBerikut() {
    if (!terjawab) return;
    benda++;
    terjawab = false;
    pesan = '';
  }

  void putuskan(int i) {
    p = i;
    if (p1 < 0) p1 = i;
    if (teks(pilihanPutus[i]['hasil']) != 'belum') selesai = true;
  }

  void ke(int s) {
    st = s.clamp(0, 3);
    if (st > maju) maju = st;
    pesan = '';
    terjawab = false;
  }

  /// Ringkasan pilihan siswa, dipakai di layar diskusi, dan hasil untuk tutor.
  List<(String, String)> get jejak => [
        if (tebak >= 0) ('Tebakan awal', pilihanTebak[tebak]),
        if (p1 >= 0) ('Keputusan pertama', teks(pilihanPutus[p1]['teks'])),
      ];

  String get pertanyaanDiskusi => teks(peta(isi['diskusi'])['tanya']);
}

/// Materi pada sesi yang sama dengan sebuah diskusi, yang mungkin punya Sesi Interaktif. [terbuka] = hasil daftarSesiSiswa; bila null
/// (server lama atau tidak menjawab) semua materi sesi itu dikembalikan dan layar diskusi yang memeriksanya.
List<Map<String, dynamic>> materiPasangan(Map<String, dynamic> diskusi, List<Map<String, dynamic>> semua, Map<String, bool>? terbuka) {
  final kunci = teks(diskusi['sesiKey']);
  if (kunci.isEmpty) return const [];
  return semua.where((x) => teks(x['jenis']) == 'Materi' && teks(x['sesiKey']) == kunci && (terbuka == null || terbuka.containsKey(teks(x['id'])))).toList()
    ..sort((a, b) => teks(a['id']).compareTo(teks(b['id'])));
}

/// Memilih antara kemajuan di server dan yang tersimpan di HP (bila jaringan sempat putus). Yang lebih maju menang.
Map<String, dynamic> pilihKeadaan(Map<String, dynamic> server, Map<String, dynamic> lokal, {required bool lokalBelumTerkirim}) =>
    lokalBelumTerkirim && lokal.isNotEmpty && angka(lokal['maju']) >= angka(server['maju']) ? lokal : server;
