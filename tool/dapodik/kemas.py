"""Mengemas alat Dapodik menjadi satu ZIP untuk diunduh dari web admin. Pemakaian: python kemas.py <tujuan.zip>"""
import pathlib
import sys
import zipfile

BERKAS = ['Pasang-Alat-Dapodik.cmd', 'pasang.ps1', 'Tarik-Dapodik.cmd', 'tarik_dapodik.ps1']


def kemas(tujuan):
    sini = pathlib.Path(__file__).resolve().parent
    with zipfile.ZipFile(tujuan, 'w', zipfile.ZIP_DEFLATED) as z:
        for n in BERKAS:
            isi = (sini / n).read_bytes()
            isi.decode('ascii')  # PowerShell 5.1 dan cmd salah membaca selain ASCII
            # checkout di Linux memakai LF, sedangkan cmd.exe memerlukan CRLF
            z.writestr('Alat-Dapodik/' + n, isi.replace(b'\r\n', b'\n').replace(b'\n', b'\r\n'))


if __name__ == '__main__':
    kemas(sys.argv[1])
