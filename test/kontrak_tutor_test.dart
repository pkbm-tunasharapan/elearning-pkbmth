import 'package:elearning_staf/pengguna/kontrak_tutor.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart';

void main() {
  test('hanya kontrak yang siap dan belum disetujui yang bisa dicentang', () {
    Map<String, dynamic> t(String status, {bool siap = true, bool beda = false}) => {'siap': siap, 'beda': beda, 'status': status};
    expect([for (final s in ['', 'Terkirim', 'Dibaca', 'Keberatan', 'Disetujui']) bisaDikirim(t(s))], [true, true, true, false, false]);
    expect(bisaDikirim(t('', siap: false)), isFalse);
    expect(bisaDikirim(t('Disetujui', beda: true)), isTrue);
    expect([statusKontrak(t('')), statusKontrak(t('Dibaca')), statusKontrak(t('Disetujui', beda: true))], ['Belum dikirim', 'Sudah dibaca', 'Isi berubah, perlu kirim ulang']);
  });

  test('kaki kontrak ditulis di setiap halaman, dengan atau tanpa paraf', () async {
    final asal = PdfDocument();
    asal.pages.add();
    asal.pages.add();
    final pdf = await asal.save();
    asal.dispose();
    const paraf = 'data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==';
    final d = PdfDocument(inputBytes: await kakiKontrak(pdf, {'teks': 'Kontrak Kerja Tutor', 'paraf1': paraf, 'paraf2': ''}));
    expect(d.pages.count, 2);
    final teks = PdfTextExtractor(d).extractText();
    expect(teks, contains('Halaman 1 dari 2'));
    expect(teks, contains('Halaman 2 dari 2'));
    expect(teks, contains('Paraf Pihak II'));
    d.dispose();
  });
}
