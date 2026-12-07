import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../api.dart';
import '../widgets.dart';
import 'sesi_siswa.dart';

/// v1.114.0: kotak pesan galat seragam untuk layar OTP.
Widget _kotakGalat(BuildContext context, String? pesan) {
  if (pesan == null) return const SizedBox.shrink();
  final cs = Theme.of(context).colorScheme;
  return Container(
    margin: const EdgeInsets.only(top: 12),
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(color: cs.errorContainer, borderRadius: BorderRadius.circular(14)),
    child: Text(pesan, style: TextStyle(color: cs.onErrorContainer)),
  );
}

TextField _kolomAngka(TextEditingController c, String label, {int panjang = 6, bool rahasia = false, bool fokus = false, String? bantu}) => TextField(
      controller: c,
      autofocus: fokus,
      obscureText: rahasia,
      keyboardType: TextInputType.number,
      inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(panjang)],
      style: const TextStyle(fontSize: 20, letterSpacing: 6, fontWeight: FontWeight.w800),
      decoration: InputDecoration(labelText: label, helperText: bantu, helperMaxLines: 2, counterText: ''),
    );

/// Lupa PIN mandiri: nama + tanggal lahir -> kode OTP ke email akun -> kode + PIN baru.
/// Mengembalikan nama siswa (untuk diisi di layar masuk) bila PIN baru tersimpan.
class LupaPinScreen extends StatefulWidget {
  const LupaPinScreen({super.key, this.nama = ''});
  final String nama;

  @override
  State<LupaPinScreen> createState() => _LupaPinScreenState();
}

class _LupaPinScreenState extends State<LupaPinScreen> {
  late final _nama = TextEditingController(text: widget.nama);
  final _tgl = TextEditingController();
  final _kode = TextEditingController();
  final _pin = TextEditingController();
  final _ulang = TextEditingController();
  String _sesi = '', _emailMasked = '';
  bool _sibuk = false, _lihat = false;

  /// v1.114.1: true = diverifikasi lewat tanggal lahir (tanpa kode email).
  bool _lewatTgl = false;

  /// v1.114.2: tombol verifikasi tanggal lahir hanya muncul setelah server melaporkan kuota email habis.
  bool _bolehTgl = false;
  String? _galat;

  @override
  void dispose() {
    for (final c in [_nama, _tgl, _kode, _pin, _ulang]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _kirim({bool lewatTgl = false}) async {
    final tgl = _tgl.text.replaceAll(RegExp(r'\D'), '');
    if (_nama.text.trim().isEmpty || tgl.length != 8) {
      setState(() => _galat = 'Isi nama lengkap dan tanggal lahir 8 angka (ddmmyyyy), contoh 03032009.');
      return;
    }
    setState(() {
      _sibuk = true;
      _galat = null;
    });
    try {
      final r = peta(await Api.instance('waSiswaLupaPinKirim', [_nama.text.trim(), tgl, lewatTgl ? 'tgl' : 'email']));
      if (!mounted) return;
      if (r['sukses'] != true) {
        setState(() {
          _galat = teks(r['pesan'], lewatTgl ? 'Verifikasi belum berhasil. Coba lagi.' : 'Kode belum bisa dikirim. Coba lagi.');
          if (r.containsKey('bolehTgl')) _bolehTgl = r['bolehTgl'] == true;
          if (_bolehTgl && !lewatTgl) _sesi = '';   // kirim ulang gagal karena kuota habis -> kembali ke langkah 1
        });
        return;
      }
      setState(() {
        _sesi = teks(r['sesi']);
        _lewatTgl = teks(r['metode']) == 'tgl';
        _emailMasked = teks(r['emailMasked']);
        _kode.clear();
      });
    } on ApiException catch (e) {
      if (mounted) setState(() => _galat = e.ramah);
    } finally {
      if (mounted) setState(() => _sibuk = false);
    }
  }

  Future<void> _simpan() async {
    final kode = _kode.text.trim(), pin = _pin.text.trim();
    String? g;
    if (!_lewatTgl && kode.length != 6) g = 'Isi kode 6 angka dari email.';
    if (g == null && pin.length != 6) g = 'PIN baru harus 6 angka.';
    if (g == null && pin != _ulang.text.trim()) g = 'Ulangi PIN tidak sama. Ketik ulang dengan teliti.';
    if (g != null) {
      setState(() => _galat = g);
      return;
    }
    setState(() {
      _sibuk = true;
      _galat = null;
    });
    try {
      final r = peta(await Api.instance('waSiswaLupaPinSimpan', [_sesi, kode, pin]));
      if (!mounted) return;
      if (r['sukses'] != true) {
        final pesan = teks(r['pesan'], 'PIN belum tersimpan. Coba lagi.');
        setState(() {
          _galat = pesan;
          // kode kedaluwarsa / terlalu banyak salah -> kembali ke langkah minta kode
          if (r['pinLemah'] != true && (pesan.contains('kedaluwarsa') || pesan.contains('Minta kode baru'))) {
            _sesi = '';
            _lewatTgl = false;
          }
        });
        return;
      }
      kabar(context, teks(r['pesan'], 'PIN baru tersimpan.'));
      Navigator.of(context).pop(teks(r['nama'], _nama.text.trim()));
    } on ApiException catch (e) {
      if (mounted) setState(() => _galat = e.ramah);
    } finally {
      if (mounted) setState(() => _sibuk = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final langkah2 = _sesi.isNotEmpty;
    return Scaffold(
      appBar: AppBar(title: const Text('Lupa PIN')),
      body: ListView(padding: const EdgeInsets.fromLTRB(20, 16, 20, 32), children: [
        Icon(_lewatTgl ? Icons.cake_rounded : Icons.mark_email_read_rounded, size: 56, color: cs.primary),
        const SizedBox(height: 12),
        Text(
          !langkah2
              ? 'Reset PIN'
              : _lewatTgl
                  ? 'Tanggal lahir cocok'
                  : 'Kode dikirim ke $_emailMasked',
          textAlign: TextAlign.center,
          style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
        ),
        const SizedBox(height: 8),
        Text(
          !langkah2
              ? 'Isi nama lengkap dan tanggal lahir. Kode verifikasi dikirim ke email yang terdaftar di akun Anda. '
                  'Bila pengiriman email sedang penuh, tersedia verifikasi tanggal lahir.'
              : _lewatTgl
                  ? 'Buat PIN baru dalam 10 menit.'
                  : 'Buka email Anda (periksa juga folder Spam), lalu masukkan kode 6 angka dan PIN baru. Kode berlaku 10 menit.',
          textAlign: TextAlign.center,
          style: TextStyle(color: cs.onSurfaceVariant, fontSize: 13),
        ),
        const SizedBox(height: 20),
        if (!langkah2) ...[
          TextField(
            controller: _nama,
            textInputAction: TextInputAction.next,
            decoration: const InputDecoration(labelText: 'Nama lengkap (sesuai data sekolah)', prefixIcon: Icon(Icons.person_rounded)),
          ),
          const SizedBox(height: 12),
          _kolomAngka(_tgl, 'Tanggal lahir (ddmmyyyy)', panjang: 8, bantu: 'Contoh lahir 3 Maret 2009: 03032009'),
        ] else ...[
          if (!_lewatTgl) ...[
            _kolomAngka(_kode, 'Kode dari email (6 angka)', fokus: true),
            const SizedBox(height: 12),
          ],
          _kolomAngka(_pin, 'PIN baru (6 angka)', rahasia: !_lihat, fokus: _lewatTgl),
          const SizedBox(height: 12),
          _kolomAngka(_ulang, 'Ulangi PIN baru', rahasia: !_lihat),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: () => setState(() => _lihat = !_lihat),
              icon: Icon(_lihat ? Icons.visibility_off_rounded : Icons.visibility_rounded, size: 18),
              label: Text(_lihat ? 'Sembunyikan PIN' : 'Lihat PIN'),
            ),
          ),
          Text('Hindari PIN mudah ditebak seperti 123456, 111111, atau tanggal lahir.', style: TextStyle(fontSize: 12, color: cs.outline)),
        ],
        _kotakGalat(context, _galat),
        const SizedBox(height: 18),
        FilledButton.icon(
          onPressed: _sibuk ? null : (langkah2 ? _simpan : _kirim),
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
          icon: _sibuk
              ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
              : Icon(langkah2 ? Icons.check_rounded : Icons.send_rounded),
          label: Text(langkah2 ? 'Simpan PIN baru' : 'Kirim kode ke email'),
        ),
        if (!langkah2 && _bolehTgl) ...[
          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: _sibuk ? null : () => _kirim(lewatTgl: true),
            style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
            icon: const Icon(Icons.cake_rounded),
            label: const Text('Verifikasi tanggal lahir (tanpa email)'),
          ),
        ],
        if (langkah2 && !_lewatTgl)
          TextButton(
            onPressed: _sibuk ? null : _kirim,
            child: const Text('Tidak menerima kode? Kirim ulang'),
          ),
      ]),
    );
  }
}

/// Tambah email akun (diverifikasi OTP). [wajib] = true: masa tenggang habis; layar tidak bisa ditutup.
class EmailAkunScreen extends StatefulWidget {
  const EmailAkunScreen({super.key, this.wajib = false});
  final bool wajib;

  @override
  State<EmailAkunScreen> createState() => _EmailAkunScreenState();
}

class _EmailAkunScreenState extends State<EmailAkunScreen> {
  final _email = TextEditingController();
  final _kode = TextEditingController();
  String _sesi = '', _emailMasked = '';
  bool _sibuk = false;
  String? _galat;

  @override
  void dispose() {
    _email.dispose();
    _kode.dispose();
    super.dispose();
  }

  Future<void> _kirim() async {
    final e = _email.text.trim();
    if (!RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]{2,}$').hasMatch(e)) {
      setState(() => _galat = 'Alamat email belum benar. Contoh: nama@gmail.com');
      return;
    }
    setState(() {
      _sibuk = true;
      _galat = null;
    });
    try {
      final r = peta(await Api.instance('waSiswaEmailKirim', [SesiSiswa.instance.token, e]));
      if (!mounted) return;
      if (r['sukses'] != true) {
        setState(() => _galat = teks(r['pesan'], 'Kode belum bisa dikirim. Coba lagi.'));
        return;
      }
      setState(() {
        _sesi = teks(r['sesi']);
        _emailMasked = teks(r['emailMasked']);
        _kode.clear();
      });
    } on ApiException catch (e) {
      if (mounted) setState(() => _galat = e.ramah);
    } finally {
      if (mounted) setState(() => _sibuk = false);
    }
  }

  Future<void> _verifikasi() async {
    if (_kode.text.trim().length != 6) {
      setState(() => _galat = 'Isi kode 6 angka dari email.');
      return;
    }
    setState(() {
      _sibuk = true;
      _galat = null;
    });
    try {
      final r = peta(await Api.instance('waSiswaEmailVerifikasi', [SesiSiswa.instance.token, _sesi, _kode.text.trim()]));
      if (!mounted) return;
      if (r['sukses'] != true) {
        final pesan = teks(r['pesan'], 'Kode belum cocok.');
        setState(() {
          _galat = pesan;
          if (pesan.contains('kedaluwarsa') || pesan.contains('Minta kode baru')) _sesi = '';
        });
        return;
      }
      kabar(context, 'Email ${teks(r['emailMasked'])} tersimpan. Bila lupa PIN, reset lewat email ini.');
      await SesiSiswa.instance.emailTerverifikasi(r);
      if (mounted && Navigator.of(context).canPop()) Navigator.of(context).pop(true);
    } on ApiException catch (e) {
      if (mounted) setState(() => _galat = e.ramah);
    } finally {
      if (mounted) setState(() => _sibuk = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final langkah2 = _sesi.isNotEmpty;
    return PopScope(
      canPop: !widget.wajib,
      child: Scaffold(
        appBar: AppBar(
          automaticallyImplyLeading: !widget.wajib,
          title: const Text('Email akun'),
          actions: [
            if (widget.wajib) TextButton(onPressed: _sibuk ? null : () => SesiSiswa.instance.keluar(), child: const Text('Keluar')),
          ],
        ),
        body: ListView(padding: const EdgeInsets.fromLTRB(20, 16, 20, 32), children: [
          Icon(Icons.alternate_email_rounded, size: 56, color: cs.primary),
          const SizedBox(height: 12),
          Text(
            langkah2
                ? 'Kode dikirim ke $_emailMasked'
                : widget.wajib
                    ? 'Tambahkan email untuk melanjutkan'
                    : 'Tambahkan email akun',
            textAlign: TextAlign.center,
            style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
          ),
          const SizedBox(height: 8),
          Text(
            langkah2
                ? 'Buka email Anda (periksa juga folder Spam), lalu masukkan kode 6 angka. Kode berlaku 10 menit.'
                : 'Setiap akun siswa wajib punya email aktif. Email dipakai untuk mereset PIN sendiri bila Anda lupa PIN. '
                    'Pakai email yang bisa Anda buka sekarang.',
            textAlign: TextAlign.center,
            style: TextStyle(color: cs.onSurfaceVariant, fontSize: 13),
          ),
          const SizedBox(height: 20),
          if (!langkah2)
            TextField(
              controller: _email,
              autofocus: true,
              keyboardType: TextInputType.emailAddress,
              autofillHints: const [AutofillHints.email],
              decoration: const InputDecoration(labelText: 'Alamat email', prefixIcon: Icon(Icons.mail_rounded)),
            )
          else
            _kolomAngka(_kode, 'Kode dari email (6 angka)', fokus: true),
          _kotakGalat(context, _galat),
          const SizedBox(height: 18),
          FilledButton.icon(
            onPressed: _sibuk ? null : (langkah2 ? _verifikasi : _kirim),
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
            icon: _sibuk
                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                : Icon(langkah2 ? Icons.verified_rounded : Icons.send_rounded),
            label: Text(langkah2 ? 'Verifikasi email' : 'Kirim kode verifikasi'),
          ),
          if (langkah2)
            TextButton(
              onPressed: _sibuk ? null : () => setState(() => _sesi = ''),
              child: const Text('Ganti alamat email / kirim ulang kode'),
            ),
        ]),
      ),
    );
  }
}

/// Spanduk di beranda siswa selama masa tenggang email.
class SpandukEmail extends StatelessWidget {
  const SpandukEmail({super.key});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: SesiSiswa.instance,
        builder: (context, _) {
          final st = SesiSiswa.instance.email;
          if (st['perlu'] != true || st['wajib'] == true) return const SizedBox.shrink();
          final sisa = angka(st['sisaHari']);
          return Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
            child: Material(
              color: const Color(0xFFE3F0FF),
              borderRadius: BorderRadius.circular(18),
              child: InkWell(
                borderRadius: BorderRadius.circular(18),
                onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const EmailAkunScreen())),
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Row(children: [
                    const Icon(Icons.alternate_email_rounded, color: Color(0xFF1D4E89), size: 30),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        const Text('Tambahkan email akun', style: TextStyle(fontWeight: FontWeight.w800)),
                        Text(
                          st['kuotaHabis'] == true
                              ? 'Email dipakai untuk reset PIN sendiri.'
                              : sisa > 0
                                  ? 'Wajib dalam $sisa hari. Email dipakai untuk reset PIN sendiri.'
                                  : 'Hari ini hari terakhir. Tambahkan email sekarang.',
                          style: const TextStyle(fontSize: 12.5),
                        ),
                      ]),
                    ),
                    const Icon(Icons.chevron_right_rounded),
                  ]),
                ),
              ),
            ),
          );
        },
      );
}
