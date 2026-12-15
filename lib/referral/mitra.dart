import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../absensi/umum.dart' show ambilFoto, mintaTeks;
import '../api.dart';
import '../session.dart';
import '../theme.dart';
import '../widgets.dart';
import 'referral.dart' show ReferralScreen, PadTandaTangan, lihatBerkasRef, rpRef;
import 'sesi_mitra.dart';

/// v1.104.0: Mitra Promotor: orang luar (bukan tutor/staf/siswa) yang menjadi promotor referral.
/// Daftar sendiri -> disetujui Admin/Kepala Sekolah -> masuk dengan nomor HP + PIN -> hanya menu Referral.

bool mitraDaftarDariUrl() => Uri.base.queryParameters['mitra']?.trim().toLowerCase() == 'daftar';
bool mitraMasukDariUrl() => Uri.base.queryParameters['mitra']?.trim().toLowerCase() == 'masuk';   // v1.146.0: link di email mitra lembaga

const _ketentuan = [
  'Mitra promotor bukan pegawai atau tutor lembaga; hubungannya sebatas kemitraan referral.',
  'Menyampaikan informasi program dan biaya dengan benar. Biaya tidak boleh di bawah biaya resmi.',
  'Tidak menerima uang tunai dari pendaftar. Semua pembayaran ditransfer langsung ke rekening lembaga.',
  'Cashback dan selisih biaya masuk saldo setelah pembayaran pendaftar lunas, dan dicairkan hanya ke rekening atas nama sendiri.',
  'Data dan berkas pendaftar bersifat rahasia dan hanya dipakai untuk pendaftaran.',
  'Lembaga berhak menonaktifkan akun mitra bila ketentuan ini dilanggar.',
];

// ───────────────────────── masuk ─────────────────────────

class MitraMasukScreen extends StatefulWidget {
  const MitraMasukScreen({super.key});

  @override
  State<MitraMasukScreen> createState() => _MitraMasukScreenState();
}

class _MitraMasukScreenState extends State<MitraMasukScreen> {
  final _hp = TextEditingController();
  final _pin = TextEditingController();
  bool _sibuk = false, _lihat = false;
  String? _galat;

  @override
  void initState() {
    super.initState();
    _galat = SesiMitra.instance.pesanKeluar;
  }

  @override
  void dispose() {
    _hp.dispose();
    _pin.dispose();
    super.dispose();
  }

  Future<void> _masuk() async {
    if (_hp.text.trim().isEmpty || _pin.text.trim().length != 6) return setState(() => _galat = 'Isi nomor HP / email dan PIN (6 angka).');
    setState(() {
      _sibuk = true;
      _galat = null;
    });
    String? g;
    try {
      g = await SesiMitra.instance.masukPin(_hp.text, _pin.text);
    } catch (e) {
      g = e is ApiException ? e.ramah : '$e';
    }
    if (!mounted) return;
    if (g == SesiMitra.perluPin) {
      // v1.146.0: masuk pertama dengan sandi awal -> wajib buat PIN (tidak bisa dilewati)
      setState(() => _sibuk = false);
      _pin.clear();
      final ok = await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => const BuatPinMitraScreen()));
      if (!mounted) return;
      if (ok == true) Navigator.of(context).popUntil((r) => r.isFirst);
      return;
    }
    if (g == null) {
      Navigator.of(context).popUntil((r) => r.isFirst);
      return;
    }
    setState(() {
      _sibuk = false;
      _galat = g;
    });
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Mitra Promotor')),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Icon(Icons.handshake_rounded, size: 64, color: cs.primary),
              const SizedBox(height: 8),
              const Text('Masuk Mitra Promotor', textAlign: TextAlign.center, style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
              const SizedBox(height: 4),
              Text('Untuk mitra yang sudah disetujui admin.', textAlign: TextAlign.center, style: TextStyle(color: cs.onSurfaceVariant)),
              const SizedBox(height: 20),
              TextField(
                controller: _hp,
                keyboardType: TextInputType.emailAddress,
                autocorrect: false,
                textInputAction: TextInputAction.next,
                decoration: const InputDecoration(hintText: 'Nomor HP / WhatsApp atau email lembaga', prefixIcon: Icon(Icons.person_rounded)),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _pin,
                obscureText: !_lihat,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(6)],
                onSubmitted: (_) => _masuk(),
                decoration: InputDecoration(
                  hintText: 'PIN 6 angka (atau sandi awal)',
                  prefixIcon: const Icon(Icons.key_rounded),
                  suffixIcon: IconButton(onPressed: () => setState(() => _lihat = !_lihat), icon: Icon(_lihat ? Icons.visibility_off_rounded : Icons.visibility_rounded)),
                ),
              ),
              if (_galat != null)
                Container(
                  margin: const EdgeInsets.only(top: 12),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(color: cs.errorContainer, borderRadius: BorderRadius.circular(14)),
                  child: Text(_galat!, style: TextStyle(color: cs.onErrorContainer)),
                ),
              const SizedBox(height: 18),
              FilledButton(
                onPressed: _sibuk ? null : _masuk,
                style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
                child: _sibuk ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5)) : const Text('Masuk'),
              ),
              const SizedBox(height: 10),
              TextButton.icon(
                onPressed: _sibuk ? null : () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const DaftarMitraScreen())),
                icon: const Icon(Icons.person_add_alt_1_rounded),
                label: const Text('Belum terdaftar? Daftar jadi Mitra Promotor'),
              ),
              const SizedBox(height: 6),
              Text('Lupa PIN? Hubungi admin untuk reset PIN.', textAlign: TextAlign.center, style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant)),
            ]),
          ),
        ),
      ),
    );
  }
}

/// v1.146.0: mitra lembaga (dibuat dari penawaran MoU) pertama kali masuk dengan sandi awal -> wajib membuat PIN.
/// Setelah PIN dibuat, sandi awal tidak berlaku lagi.
class BuatPinMitraScreen extends StatefulWidget {
  const BuatPinMitraScreen({super.key});

  @override
  State<BuatPinMitraScreen> createState() => _BuatPinMitraScreenState();
}

class _BuatPinMitraScreenState extends State<BuatPinMitraScreen> {
  final _pin = TextEditingController();
  final _ulang = TextEditingController();
  bool _sibuk = false, _lihat = false;
  String? _galat;

  @override
  void dispose() {
    _pin.dispose();
    _ulang.dispose();
    super.dispose();
  }

  Future<void> _simpan() async {
    final a = _pin.text.trim(), b = _ulang.text.trim();
    if (a.length != 6) return setState(() => _galat = 'PIN harus 6 angka.');
    if (a != b) return setState(() => _galat = 'Ulangi PIN belum sama.');
    if (a == '123456') return setState(() => _galat = 'PIN tidak boleh sama dengan sandi awal.');
    setState(() {
      _sibuk = true;
      _galat = null;
    });
    try {
      await SesiMitra.instance.buatPinPertama(a);
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _sibuk = false;
        _galat = e is ApiException ? e.ramah : (e is StateError ? e.message : '$e');
      });
    }
  }

  Widget _f(TextEditingController c, String hint, {bool akhir = false}) => TextField(
        controller: c,
        obscureText: !_lihat,
        keyboardType: TextInputType.number,
        inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(6)],
        textInputAction: akhir ? TextInputAction.done : TextInputAction.next,
        onSubmitted: akhir ? (_) => _simpan() : null,
        decoration: InputDecoration(
          hintText: hint,
          prefixIcon: const Icon(Icons.key_rounded),
          suffixIcon: IconButton(onPressed: () => setState(() => _lihat = !_lihat), icon: Icon(_lihat ? Icons.visibility_off_rounded : Icons.visibility_rounded)),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return PopScope(
      canPop: !_sibuk,
      child: Scaffold(
        appBar: AppBar(title: const Text('Buat PIN')),
        body: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Icon(Icons.lock_reset_rounded, size: 64, color: cs.primary),
                const SizedBox(height: 8),
                Text('Selamat datang${SesiMitra.instance.namaBuatPin.isEmpty ? '' : ', ${SesiMitra.instance.namaBuatPin}'}',
                    textAlign: TextAlign.center, style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800)),
                const SizedBox(height: 6),
                Text('Ini pertama kali Anda masuk. Buat PIN rahasia 6 angka (wajib). Setelah PIN dibuat, sandi awal tidak berlaku lagi; '
                    'selanjutnya masuk dengan email/nomor HP dan PIN ini.',
                    textAlign: TextAlign.center, style: TextStyle(color: cs.onSurfaceVariant)),
                const SizedBox(height: 18),
                _f(_pin, 'PIN baru (6 angka)'),
                const SizedBox(height: 12),
                _f(_ulang, 'Ulangi PIN', akhir: true),
                const SizedBox(height: 6),
                Text('Hindari angka kembar (111111) atau berurutan (123456).', style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant)),
                if (_galat != null)
                  Container(
                    margin: const EdgeInsets.only(top: 12),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(color: cs.errorContainer, borderRadius: BorderRadius.circular(14)),
                    child: Text(_galat!, style: TextStyle(color: cs.onErrorContainer)),
                  ),
                const SizedBox(height: 18),
                FilledButton(
                  onPressed: _sibuk ? null : _simpan,
                  style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
                  child: _sibuk ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5)) : const Text('Simpan PIN & masuk'),
                ),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

// ───────────────────────── pendaftaran ─────────────────────────

class DaftarMitraScreen extends StatefulWidget {
  const DaftarMitraScreen({super.key});

  @override
  State<DaftarMitraScreen> createState() => _DaftarMitraScreenState();
}

class _DaftarMitraScreenState extends State<DaftarMitraScreen> {
  final _c = {for (final k in ['nama', 'hp', 'email', 'nik', 'alamat', 'pekerjaan', 'info', 'bank', 'nomor', 'atasNama', 'pin', 'pin2']) k: TextEditingController()};
  final _berkas = <String, String>{};
  bool _setuju = false, _selesai = false;

  @override
  void dispose() {
    for (final c in _c.values) {
      c.dispose();
    }
    super.dispose();
  }

  String _v(String k) => _c[k]!.text.trim();

  Future<void> _ambil(String k) async {
    String? b;
    if (k == 'ttd') {
      b = await Navigator.of(context).push<String>(MaterialPageRoute(builder: (_) => const PadTandaTangan(judul: 'Tanda tangan mitra promotor')));
    } else {
      b = await ambilFoto(selfie: k == 'foto', bolehGaleri: k == 'ktp', context: context);
    }
    if (b != null && mounted) setState(() => _berkas[k] = b!);
  }

  Future<void> _kirim() async {
    String? g;
    if (_v('nama').length < 3) {
      g = 'Isi nama lengkap sesuai KTP.';
    } else if (_v('hp').replaceAll(RegExp(r'\D'), '').length < 9) {
      g = 'Isi nomor HP/WhatsApp.';
    } else if (_v('nik').replaceAll(RegExp(r'\D'), '').length != 16) {
      g = 'NIK harus 16 angka.';
    } else if (_v('alamat').length < 5) {
      g = 'Isi alamat lengkap.';
    } else if (_v('bank').isEmpty || _v('nomor').length < 6 || _v('atasNama').length < 3) {
      g = 'Lengkapi rekening pencairan.';
    } else if (_v('pin').length != 6) {
      g = 'Buat PIN 6 angka.';
    } else if (_v('pin') != _v('pin2')) {
      g = 'Ulangi PIN belum sama.';
    } else if (!_berkas.containsKey('ktp') || !_berkas.containsKey('foto') || !_berkas.containsKey('ttd')) {
      g = 'Lengkapi foto KTP, foto selfie, dan tanda tangan.';
    } else if (!_setuju) {
      g = 'Centang persetujuan ketentuan mitra.';
    }
    if (g != null) return kabar(context, g, galat: true);
    final d = {for (final k in _c.keys.where((k) => k != 'pin2')) k: _v(k), 'setuju': _setuju};
    final r = await jalankan(context, () async => peta(await Api.instance('waMitraDaftar', [d, _berkas], const Duration(minutes: 3))), teksProses: 'Mengirim pendaftaran...');
    if (r.ok && mounted) setState(() => _selesai = true);
  }

  Widget _isian(String k, String label, {TextInputType? jenis, int baris = 1, bool rahasia = false, int? maks, String? bantu}) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: TextField(
          controller: _c[k],
          keyboardType: jenis,
          maxLines: baris,
          obscureText: rahasia,
          inputFormatters: maks == null ? null : [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(maks)],
          decoration: InputDecoration(labelText: label, helperText: bantu, isDense: true),
        ),
      );

  Widget _kartuBerkas(String k, String judul, String sub, IconData ikon) => Card(
        child: ListTile(
          leading: Icon(_berkas.containsKey(k) ? Icons.check_circle_rounded : ikon, color: _berkas.containsKey(k) ? Colors.green : null),
          title: Text(judul),
          subtitle: Text(_berkas.containsKey(k) ? 'Sudah diambil · ketuk untuk mengganti' : sub),
          onTap: () => _ambil(k),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final bisaKembali = Navigator.of(context).canPop();
    if (_selesai) {
      return Scaffold(
        appBar: AppBar(title: const Text('Daftar Mitra Promotor'), automaticallyImplyLeading: bisaKembali),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              const Icon(Icons.mark_email_read_rounded, size: 72, color: Colors.green),
              const SizedBox(height: 12),
              const Text('Pendaftaran terkirim', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
              const SizedBox(height: 8),
              const Text('Admin akan memeriksa data Anda. Setelah disetujui, buka aplikasi lalu pilih "Mitra promotor? Masuk" dan masuk dengan nomor HP serta PIN yang Anda buat.',
                  textAlign: TextAlign.center),
              if (bisaKembali) ...[
                const SizedBox(height: 18),
                FilledButton(onPressed: () => Navigator.pop(context), child: const Text('Kembali')),
              ],
            ]),
          ),
        ),
      );
    }
    return Scaffold(
      appBar: AppBar(title: const Text('Daftar Mitra Promotor'), automaticallyImplyLeading: bisaKembali),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 620),
          child: ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 40), children: [
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(gradient: Gaya.gradasi, borderRadius: BorderRadius.circular(Gaya.radius)),
              child: const Text(
                'Bantu kami mengajak calon peserta didik dan dapatkan cashback untuk setiap pendaftar yang lunas. '
                'Mitra mendapat link pendaftaran pribadi dan memantau pendaftarnya dari aplikasi.',
                style: TextStyle(color: Colors.white),
              ),
            ),
            const JudulBagian('Data diri'),
            _isian('nama', 'Nama lengkap (sesuai KTP) *'),
            _isian('hp', 'Nomor HP / WhatsApp *', jenis: TextInputType.phone, bantu: 'Dipakai untuk masuk aplikasi.'),
            _isian('nik', 'NIK (16 angka) *', jenis: TextInputType.number, maks: 16),
            _isian('email', 'Email (opsional)', jenis: TextInputType.emailAddress),
            _isian('alamat', 'Alamat lengkap *', baris: 2),
            _isian('pekerjaan', 'Pekerjaan (opsional)'),
            _isian('info', 'Rencana promosi / dari mana mengenal kami (opsional)', baris: 2),
            const JudulBagian('Rekening pencairan cashback', sub: 'Wajib atas nama Anda sendiri.'),
            _isian('bank', 'Nama bank / e-wallet *'),
            _isian('nomor', 'Nomor rekening / e-wallet *', jenis: TextInputType.number, maks: 30),
            _isian('atasNama', 'Atas nama *'),
            const JudulBagian('Berkas'),
            _kartuBerkas('ktp', 'Foto KTP *', 'Kamera atau galeri', Icons.badge_rounded),
            _kartuBerkas('foto', 'Foto selfie *', 'Wajah terlihat jelas', Icons.face_rounded),
            _kartuBerkas('ttd', 'Tanda tangan *', 'Sesuai KTP', Icons.draw_rounded),
            const JudulBagian('PIN masuk', sub: 'PIN rahasia 6 angka buatan Anda sendiri. Jangan beri tahu siapa pun.'),
            _isian('pin', 'Buat PIN 6 angka *', jenis: TextInputType.number, rahasia: true, maks: 6),
            _isian('pin2', 'Ulangi PIN *', jenis: TextInputType.number, rahasia: true, maks: 6),
            const JudulBagian('Ketentuan mitra promotor'),
            for (var i = 0; i < _ketentuan.length; i++)
              Padding(padding: const EdgeInsets.only(bottom: 4), child: Text('${i + 1}. ${_ketentuan[i]}', style: const TextStyle(fontSize: 13))),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              value: _setuju,
              onChanged: (v) => setState(() => _setuju = v == true),
              title: const Text('Saya sudah membaca dan menyetujui ketentuan di atas.'),
            ),
            const SizedBox(height: 8),
            FilledButton.icon(
              onPressed: _kirim,
              style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
              icon: const Icon(Icons.send_rounded),
              label: const Text('Kirim pendaftaran'),
            ),
          ]),
        ),
      ),
    );
  }
}

// ───────────────────────── beranda mitra ─────────────────────────

class BerandaMitra extends StatelessWidget {
  const BerandaMitra({super.key});

  Future<void> _gantiPin(BuildContext context) async {
    final ok = await showDialog<bool>(context: context, builder: (_) => _DialogGantiPin(token: SesiMitra.instance.token ?? ''));
    if (ok == true && context.mounted) kabar(context, 'PIN berhasil diganti.');
  }

  @override
  Widget build(BuildContext context) {
    final s = SesiMitra.instance;
    return Scaffold(
      appBar: AppBar(
        title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Mitra Promotor'),
          Text(s.nama, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w400)),
        ]),
        actions: [
          PopupMenuButton<String>(
            onSelected: (v) async {
              if (v == 'pin') {
                await _gantiPin(context);
              } else if (v == 'keluar' && await konfirmasi(context, 'Keluar?', 'Anda perlu memasukkan nomor HP dan PIN lagi untuk masuk.', ya: 'Keluar')) {
                await s.keluar();
              }
            },
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'pin', child: ListTile(leading: Icon(Icons.password_rounded), title: Text('Ganti PIN'))),
              PopupMenuItem(value: 'keluar', child: ListTile(leading: Icon(Icons.logout_rounded), title: Text('Keluar'))),
            ],
          ),
        ],
      ),
      body: ReferralScreen(token: s.token ?? ''),
    );
  }
}

class _DialogGantiPin extends StatefulWidget {
  const _DialogGantiPin({required this.token});
  final String token;

  @override
  State<_DialogGantiPin> createState() => _DialogGantiPinState();
}

class _DialogGantiPinState extends State<_DialogGantiPin> {
  final _lama = TextEditingController(), _baru = TextEditingController(), _ulang = TextEditingController();

  @override
  void dispose() {
    _lama.dispose();
    _baru.dispose();
    _ulang.dispose();
    super.dispose();
  }

  Widget _f(TextEditingController c, String l) => TextField(
        controller: c,
        obscureText: true,
        keyboardType: TextInputType.number,
        inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(6)],
        decoration: InputDecoration(labelText: l, isDense: true),
      );

  Future<void> _simpan() async {
    if (_baru.text.length != 6 || _baru.text != _ulang.text) return kabar(context, 'PIN baru harus 6 angka dan sama dengan ulangannya.', galat: true);
    final r = await jalankan(context, () => Api.instance('waMitraGantiPin', [widget.token, _lama.text, _baru.text]), teksProses: 'Menyimpan PIN...');
    if (r.ok && mounted) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('Ganti PIN'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [_f(_lama, 'PIN lama'), const SizedBox(height: 8), _f(_baru, 'PIN baru'), const SizedBox(height: 8), _f(_ulang, 'Ulangi PIN baru')]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Batal')),
          FilledButton(onPressed: _simpan, child: const Text('Simpan')),
        ],
      );
}

// ───────────────────────── petugas: kelola mitra ─────────────────────────

class AdminMitraScreen extends StatefulWidget {
  const AdminMitraScreen({super.key});

  @override
  State<AdminMitraScreen> createState() => _AdminMitraScreenState();
}

class _AdminMitraScreenState extends State<AdminMitraScreen> {
  int _v = 0;
  String get _t => Sesi.instance.token ?? '';

  Color _warna(BuildContext c, String s) => switch (s) {
        'Aktif' => Colors.green,
        'Menunggu' => const Color(0xFFD08A1E),
        'Ditolak' => Theme.of(c).colorScheme.error,
        _ => Theme.of(c).colorScheme.outline,
      };

  Future<void> _putus(Map<String, dynamic> m, String aksi) async {
    String catatan = '';
    if (aksi == 'tolak' || aksi == 'nonaktif') {
      final c = await mintaTeks(context, aksi == 'tolak' ? 'Tolak pendaftaran ${teks(m['nama'])}?' : 'Nonaktifkan ${teks(m['nama'])}?', label: aksi == 'tolak' ? 'Alasan penolakan' : 'Alasan (opsional)');
      if (c == null) return;
      catatan = c;
    } else if (!await konfirmasi(context, aksi == 'setujui' ? 'Setujui mitra?' : 'Aktifkan lagi?',
        '${teks(m['nama'])} akan bisa masuk dan membagikan link pendaftaran.${aksi == 'setujui' ? ' Pastikan KTP dan selfie sudah diperiksa.' : ''}',
        ya: aksi == 'setujui' ? 'Setujui' : 'Aktifkan')) {
      return;
    }
    if (!mounted) return;
    final r = await jalankan(context, () => Api.instance('waStafMitraPutus', [_t, teks(m['id']), aksi, catatan]), teksProses: 'Menyimpan...');
    if (r.ok && mounted) {
      Navigator.of(context).maybePop();
      setState(() => _v++);
    }
  }

  Future<void> _resetPin(Map<String, dynamic> m) async {
    if (!await konfirmasi(context, 'Reset PIN ${teks(m['nama'])}?', 'Sistem membuat PIN baru. Sampaikan PIN itu langsung kepada mitra (mis. lewat WhatsApp). Sesi lama mitra akan keluar.', ya: 'Reset')) return;
    if (!mounted) return;
    final r = await jalankan(context, () async => peta(await Api.instance('waStafMitraResetPin', [_t, teks(m['id'])])), teksProses: 'Membuat PIN baru...');
    if (!r.ok || !mounted) return;
    final pin = teks(r.data!['pin']);
    final pesan = 'Halo ${teks(r.data!['nama'])}, PIN baru akun Mitra Promotor Anda: $pin. Masuk dengan nomor HP ${teks(r.data!['hp'])} lalu segera ganti PIN di menu Ganti PIN.';
    await showDialog<void>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('PIN baru'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          SelectableText(pin, style: const TextStyle(fontSize: 32, fontWeight: FontWeight.w900, letterSpacing: 6)),
          const SizedBox(height: 8),
          const Text('PIN ini hanya ditampilkan sekali.', style: TextStyle(fontSize: 12)),
        ]),
        actions: [
          TextButton(
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: pesan));
              if (c.mounted) kabar(c, 'Pesan disalin.');
            },
            child: const Text('Salin pesan'),
          ),
          FilledButton(onPressed: () => Navigator.pop(c), child: const Text('Selesai')),
        ],
      ),
    );
  }

  Future<void> _detail(Map<String, dynamic> m) async {
    final rek = peta(m['rekening']);
    final berkas = daftar(m['berkas']).map(teks).toSet();
    final st = teks(m['status']);
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (c) => SafeArea(
        child: DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.8,
          maxChildSize: 0.95,
          builder: (c, sc) => ListView(controller: sc, padding: const EdgeInsets.fromLTRB(16, 0, 16, 24), children: [
            Row(children: [
              Expanded(child: Text(teks(m['nama']), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800))),
              Lencana(st, warna: _warna(context, st)),
            ]),
            const SizedBox(height: 8),
            for (final b in [
              ('ID', teks(m['id'])),
              ('Daftar', teks(m['waktu'])),
              ('HP', teks(m['hp'])),
              ('Email', teks(m['email'], '-')),
              ('NIK', teks(m['nik'])),
              ('Alamat', teks(m['alamat'])),
              ('Pekerjaan', teks(m['pekerjaan'], '-')),
              ('Keterangan', teks(m['info'], '-')),
              ('Rekening', '${teks(rek['bank'])} · ${teks(rek['nomor'])} a.n. ${teks(rek['atasNama'])}'),
              ('Pendaftar', '${angka(m['pendaftar'])} orang · saldo ${rpRef(m['saldo'])}'),
              if (teks(m['catatan']).isNotEmpty) ('Catatan', teks(m['catatan'])),
              if (teks(m['diprosesOleh']).isNotEmpty) ('Diproses', '${teks(m['diprosesOleh'])} · ${teks(m['diprosesPada'])}'),
              if (teks(m['terakhirMasuk']).isNotEmpty) ('Terakhir masuk', teks(m['terakhirMasuk'])),
            ])
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  SizedBox(width: 110, child: Text(b.$1, style: const TextStyle(fontWeight: FontWeight.w600))),
                  Expanded(child: SelectableText(b.$2)),
                ]),
              ),
            const SizedBox(height: 8),
            Wrap(spacing: 8, runSpacing: 6, children: [
              for (final b in [('ktp', 'KTP'), ('foto', 'Selfie'), ('ttd', 'Tanda tangan')])
                if (berkas.contains(b.$1))
                  OutlinedButton.icon(
                    onPressed: () => lihatBerkasRef(context, () => Api.instance('waStafMitraBerkas', [_t, teks(m['id']), b.$1], const Duration(minutes: 1))),
                    icon: const Icon(Icons.image_rounded, size: 18),
                    label: Text(b.$2),
                  ),
            ]),
            const SizedBox(height: 14),
            if (st == 'Menunggu')
              Row(children: [
                Expanded(child: OutlinedButton.icon(onPressed: () => _putus(m, 'tolak'), icon: const Icon(Icons.close_rounded), label: const Text('Tolak'))),
                const SizedBox(width: 10),
                Expanded(child: FilledButton.icon(onPressed: () => _putus(m, 'setujui'), icon: const Icon(Icons.check_rounded), label: const Text('Setujui'))),
              ]),
            if (st == 'Aktif')
              Wrap(spacing: 8, runSpacing: 6, children: [
                OutlinedButton.icon(onPressed: () => _resetPin(m), icon: const Icon(Icons.password_rounded), label: const Text('Reset PIN')),
                OutlinedButton.icon(onPressed: () => _putus(m, 'nonaktif'), icon: const Icon(Icons.block_rounded), label: const Text('Nonaktifkan')),
              ]),
            if (st == 'Nonaktif')
              Wrap(spacing: 8, runSpacing: 6, children: [
                FilledButton.icon(onPressed: () => _putus(m, 'aktifkan'), icon: const Icon(Icons.restart_alt_rounded), label: const Text('Aktifkan lagi')),
                OutlinedButton.icon(onPressed: () => _resetPin(m), icon: const Icon(Icons.password_rounded), label: const Text('Reset PIN')),
              ]),
          ]),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Muatan<Map<String, dynamic>>(
      key: ValueKey(_v),
      muat: () async => peta(await Api.instance('waStafMitraDaftar', [_t], const Duration(seconds: 90))),
      bangun: (context, d, _) {
        final list = daftar(d['mitra']).map(peta).toList();
        final menunggu = list.where((m) => teks(m['status']) == 'Menunggu').length;
        final link = teks(d['linkDaftar']);
        return ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 32), children: [
          Card(
            child: ListTile(
              leading: const Icon(Icons.handshake_rounded),
              title: const Text('Link pendaftaran mitra promotor'),
              subtitle: Text('Kirim ke calon mitra (bukan tutor/staf/siswa). Mereka juga bisa daftar dari layar masuk aplikasi.${link.isEmpty ? '' : '\n$link'}'),
              isThreeLine: true,
              trailing: link.isEmpty
                  ? null
                  : IconButton(
                      tooltip: 'Salin link',
                      icon: const Icon(Icons.copy_rounded),
                      onPressed: () async {
                        await Clipboard.setData(ClipboardData(text: link));
                        if (context.mounted) kabar(context, 'Link disalin.');
                      },
                    ),
            ),
          ),
          JudulBagian('Mitra promotor (${list.length})', sub: menunggu > 0 ? '$menunggu menunggu persetujuan' : null),
          if (list.isEmpty) const Kosong(pesan: 'Belum ada pendaftaran mitra promotor.', ikon: Icons.handshake_outlined),
          for (final m in list)
            Card(
              child: ListTile(
                title: Text(teks(m['nama']), style: const TextStyle(fontWeight: FontWeight.w800)),
                subtitle: Text('${teks(m['jenis']) == 'Lembaga' ? 'Lembaga · ${teks(m['email'])}' : teks(m['hp'])} · ${teks(m['pekerjaan'], 'mitra')} · daftar ${teks(m['waktu'])}\n'
                    '${angka(m['pendaftar'])} pendaftar · saldo ${rpRef(m['saldo'])}${m['belumPin'] == true ? ' · belum membuat PIN' : ''}'),
                isThreeLine: true,
                trailing: Lencana(teks(m['status']), warna: _warna(context, teks(m['status']))),
                onTap: () => _detail(m),
              ),
            ),
        ]);
      },
    );
  }
}
