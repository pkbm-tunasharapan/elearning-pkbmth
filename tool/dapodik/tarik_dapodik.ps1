# Penarik data peserta didik dari Web Service resmi aplikasi Dapodik di komputer ini (BACA SAJA).
# Hasil: dikirim ke TH.E-Course (bila kunci pengiriman sudah diisi), atau berkas .xlsx berformat "Daftar Peserta Didik"
# untuk menu Impor Dapodik / Laporan Data Induk vs Dapodik.
# - Dari Dapodik hanya memanggil GET /WebService/getPesertaDidik dan getRombonganBelajar (mapel per rombel). Tidak menyentuh database Dapodik.
# - Data hanya dikirim ke server TH.E-Course lewat HTTPS. Server menyimpannya; Data Induk baru berubah setelah admin menekan Terapkan.
# - Alamat Dapodik dibatasi ke komputer ini (localhost), pengalihan alamat dan proxy dimatikan, supaya token tidak terkirim ke tempat lain.
# - Token dan kunci pengiriman disimpan terenkripsi (DPAPI): hanya bisa dibuka oleh pengguna Windows yang sama di komputer yang sama.
# Berkas ini sengaja ASCII saja: Windows PowerShell 5.1 salah membaca UTF-8 tanpa BOM.
param(
  [string]$Npsn = 'P9908207',
  [string]$Alamat = 'http://localhost:5774',
  [string]$Folder = (Join-Path $HOME 'Dapodik TH.E-Course'),
  [string]$Server = 'https://script.google.com/macros/s/AKfycbyNaVNpk4IJ4d-JrZbIGlP0vaYB2Fh1uRwvWgUK7u18eusfWmh7u_xVBNyi3YFoD-_1xg/exec',
  [switch]$GantiToken,
  [switch]$GantiKunci,
  [switch]$Excel,      # hanya membuat berkas, tidak mengirim
  [switch]$Otomatis,   # untuk Penjadwal Tugas: tidak bertanya, wajib terkirim, hasil dicatat di log.txt
  [switch]$DariWeb,    # dibuka tombol "Tarik dari Dapodik" di web (pasang.ps1)
  [switch]$TanpaBuka
)
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version 2

function Stop-Pesan([string]$Pesan) { throw (New-Object System.InvalidOperationException $Pesan) }

$RAHASIA = Join-Path $HOME '.thecourse-dapodik'

function Get-TeksRahasia($Aman) { return (New-Object System.Net.NetworkCredential('', $Aman)).Password }
function Get-Tersimpan([string]$Nama, [string]$Ganti) {
  $berkas = Join-Path $RAHASIA $Nama
  if (-not (Test-Path -LiteralPath $berkas)) { return '' }
  try { return Get-TeksRahasia ((Get-Content -LiteralPath $berkas -Raw).Trim() | ConvertTo-SecureString) }
  catch { Stop-Pesan ('{0} tidak bisa dibuka. Jalankan lagi dengan {1}.' -f $Nama, $Ganti) }
}
function Save-Rahasia([string]$Nama, $Aman) {
  if (-not (Test-Path -LiteralPath $RAHASIA)) { New-Item -ItemType Directory -Path $RAHASIA | Out-Null }
  ConvertFrom-SecureString $Aman | Set-Content -LiteralPath (Join-Path $RAHASIA $Nama) -Encoding ASCII
}

function Get-TokenDapodik {
  if ($env:DAPODIK_TOKEN) { return $env:DAPODIK_TOKEN }
  if (-not $GantiToken) { $t = Get-Tersimpan 'token.txt' '-GantiToken'; if ($t) { return $t } }
  if ($Otomatis) { Stop-Pesan 'Token Dapodik belum diisi. Jalankan Tarik-Dapodik.cmd sekali secara manual.' }
  Write-Host 'Token dibuat di aplikasi Dapodik, menu Pengaturan > Web Service.'
  $aman = Read-Host 'Tempel token Web Service Dapodik (tidak ditampilkan)' -AsSecureString
  if ($aman.Length -eq 0) { Stop-Pesan 'Token kosong.' }
  Save-Rahasia 'token.txt' $aman
  return Get-TeksRahasia $aman
}

# Kunci pengiriman TH.E-Course; '' = hanya membuat berkas Excel.
function Get-KunciKirim {
  if ($Excel) { return '' }
  $pola = '^dpk1_[0-9a-f]{64}$'
  $k = $env:DAPODIK_KUNCI_KIRIM
  if (-not $k -and -not $GantiKunci) { $k = Get-Tersimpan 'kunci-kirim.txt' '-GantiKunci' }
  if ($k) {
    if ($k -cnotmatch $pola) { Stop-Pesan 'Kunci pengiriman tersimpan tidak dikenali. Jalankan lagi dengan -GantiKunci.' }
    return $k
  }
  if ($Otomatis) { Stop-Pesan 'Kunci pengiriman belum diisi. Jalankan Tarik-Dapodik.cmd sekali secara manual.' }
  Write-Host 'Kunci pengiriman dibuat admin di TH.E-Course, menu Impor Dapodik.'
  $aman = Read-Host 'Tempel kunci pengiriman (tidak ditampilkan), atau Enter untuk membuat Excel saja' -AsSecureString
  if ($aman.Length -eq 0) { return '' }
  $k = (Get-TeksRahasia $aman).Trim()
  if ($k -cnotmatch $pola) { Stop-Pesan 'Itu bukan kunci pengiriman TH.E-Course (harus diawali dpk1_).' }
  Save-Rahasia 'kunci-kirim.txt' (ConvertTo-SecureString $k -AsPlainText -Force)
  return $k
}

# HTTPS ke Google saja; http hanya untuk komputer ini (tes).
function Test-AlamatServer([Uri]$U) {
  if ($U.IsLoopback) { return $U.Scheme -eq 'http' }
  return $U.Scheme -eq 'https' -and ($U.Host -eq 'script.google.com' -or $U.Host -eq 'script.googleusercontent.com')
}
function Read-Jawaban($Res) {
  $baca = New-Object System.IO.StreamReader($Res.GetResponseStream(), [System.Text.Encoding]::UTF8)
  try { return $baca.ReadToEnd() } finally { $baca.Dispose() }
}

# Apps Script memproses POST lalu mengalihkan ke alamat jawaban; alamat itu diambil dengan GET tanpa kunci maupun data.
function Send-KeCourse([string]$Kunci, [string]$Berkas, [int]$Jumlah, [string]$Mapel) {
  $uri = [Uri]$Server
  if (-not (Test-AlamatServer $uri)) { Stop-Pesan 'Alamat server TH.E-Course tidak dikenali. Data tidak dikirim.' }
  [System.Net.ServicePointManager]::SecurityProtocol = [System.Net.ServicePointManager]::SecurityProtocol -bor [System.Net.SecurityProtocolType]::Tls12
  # base64 dan kunci hanya berisi huruf aman, jadi JSON cukup dirangkai
  $isi = [System.Text.Encoding]::ASCII.GetBytes('{"fn":"waDapodikKirim","args":["' + $Kunci + '","' + [Convert]::ToBase64String([System.IO.File]::ReadAllBytes($Berkas)) + '","' + $Mapel + '"]}')
  $res = $null
  try {
    for ($i = 0; $i -le 5; $i++) {
      $req = [System.Net.HttpWebRequest][System.Net.WebRequest]::Create($uri)
      $req.Timeout = 300000; $req.ReadWriteTimeout = 300000; $req.AllowAutoRedirect = $false
      if ($i -eq 0) {
        $req.Method = 'POST'; $req.ContentType = 'text/plain;charset=utf-8'; $req.ContentLength = $isi.Length
        $s = $req.GetRequestStream(); try { $s.Write($isi, 0, $isi.Length) } finally { $s.Dispose() }
      }
      $res = $req.GetResponse()
      $kode = [int]$res.StatusCode
      if ($kode -lt 300) { break }
      $lokasi = $res.Headers['Location']; $res.Close(); $res = $null
      if (-not $lokasi) { Stop-Pesan ('Jawaban server tidak sesuai (HTTP {0}).' -f $kode) }
      $uri = New-Object System.Uri($uri, $lokasi)
      if (-not (Test-AlamatServer $uri)) { Stop-Pesan 'Server mengalihkan ke alamat yang tidak dikenali.' }
    }
    if (-not $res) { Stop-Pesan 'Server terlalu banyak mengalihkan.' }
    $teks = Read-Jawaban $res
  } catch [System.Net.WebException] {
    if ($_.Exception.Response) { Stop-Pesan ('Server TH.E-Course menjawab HTTP {0}.' -f [int]$_.Exception.Response.StatusCode) }
    Stop-Pesan 'Server TH.E-Course tidak bisa dihubungi. Periksa koneksi internet.'
  } finally { if ($res) { $res.Close() } }
  try { $j = $teks | ConvertFrom-Json } catch { Stop-Pesan 'Jawaban server TH.E-Course tidak dikenali.' }
  if ($null -eq $j -or -not ($j.PSObject.Properties.Name -contains 'ok')) { Stop-Pesan 'Jawaban server TH.E-Course tidak dikenali.' }
  if ($j.ok -ne $true) {
    if ("$($j.error)" -match 'Fungsi tidak diizinkan') { Stop-Pesan 'Server TH.E-Course belum mendukung pengiriman langsung.' }
    Stop-Pesan ('Server TH.E-Course menolak: {0}' -f $j.error)
  }
  if ([int]$j.data.jumlah -ne $Jumlah) { Stop-Pesan ('Server mencatat {0} peserta didik, seharusnya {1}.' -f $j.data.jumlah, $Jumlah) }
}

# Log tanpa data pribadi, hanya untuk -Otomatis
function Write-Log([string]$Teks) {
  if (-not $Otomatis) { return }
  try {
    if (-not (Test-Path -LiteralPath $RAHASIA)) { New-Item -ItemType Directory -Path $RAHASIA | Out-Null }
    $log = Join-Path $RAHASIA 'log.txt'
    $lama = @(); if (Test-Path -LiteralPath $log) { $lama = @(Get-Content -LiteralPath $log -Tail 199) }
    ($lama + ('{0}  {1}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $Teks)) | Set-Content -LiteralPath $log -Encoding ASCII
  } catch { }
}

# $Fungsi: nama layanan Web Service; $Apa: sebutannya di pesan
function Get-DataDapodik([string]$Token, [string]$Fungsi = 'getPesertaDidik', [string]$Apa = 'peserta didik') {
  $uri = [Uri]$Alamat
  if (-not $uri.IsLoopback -or $uri.Scheme -ne 'http') { Stop-Pesan 'Alamat Dapodik harus di komputer ini, mis. http://localhost:5774' }
  $url = '{0}/WebService/{1}?npsn={2}' -f $Alamat.TrimEnd('/'), $Fungsi, [Uri]::EscapeDataString($Npsn)
  $req = [System.Net.HttpWebRequest][System.Net.WebRequest]::Create($url)
  $req.Method = 'GET'; $req.Timeout = 180000; $req.ReadWriteTimeout = 180000
  $req.AllowAutoRedirect = $false; $req.Proxy = $null; $req.Accept = 'application/json'
  $req.Headers.Add('Authorization', 'Bearer ' + $Token)
  try { $res = $req.GetResponse() }
  catch [System.Net.WebException] {
    if ($_.Exception.Response) { Stop-Pesan ('Dapodik menolak permintaan (HTTP {0}). Periksa token dan NPSN.' -f [int]$_.Exception.Response.StatusCode) }
    Stop-Pesan 'Dapodik tidak bisa dihubungi. Pastikan aplikasi Dapodik terpasang dan layanannya berjalan.'
  }
  try {
    if ([int]$res.StatusCode -ne 200) { Stop-Pesan ('Jawaban Dapodik tidak sesuai (HTTP {0}).' -f [int]$res.StatusCode) }
    $baca = New-Object System.IO.StreamReader($res.GetResponseStream(), [System.Text.Encoding]::UTF8)
    $teks = $baca.ReadToEnd()
  } finally { $res.Close() }
  # Dapodik menjawab penolakan sebagai teks biasa dengan HTTP 200
  if ($teks -match '^\s*Access denied') { Stop-Pesan 'Dapodik menolak akses. Periksa token, NPSN, dan izin alamat IP di menu Web Service, lalu jalankan dengan -GantiToken.' }
  try { $data = $teks | ConvertFrom-Json } catch { Stop-Pesan 'Jawaban Dapodik bukan data yang dikenali.' }
  if ($null -eq $data -or -not ($data.PSObject.Properties.Name -contains 'rows')) { Stop-Pesan ('Jawaban Dapodik tidak berisi daftar {0}. Periksa token dan NPSN.' -f $Apa) }
  $baris = @($data.rows | Where-Object { $null -ne $_ })
  if (-not $baris.Count) { Stop-Pesan ('Dapodik mengembalikan 0 {0}. Tidak ada berkas yang dibuat.' -f $Apa) }
  if (($data.PSObject.Properties.Name -contains 'results') -and [int]$data.results -gt $baris.Count) {
    Stop-Pesan ('Data tidak lengkap: Dapodik menyebut {0} {2} tetapi hanya mengirim {1}. Tidak ada berkas yang dibuat.' -f $data.results, $baris.Count, $Apa)
  }
  return ,$baris
}

function Get-Nilai($Baris, [string[]]$Nama) {
  foreach ($n in $Nama) {
    $p = $Baris.PSObject.Properties[$n]
    if ($p -and $null -ne $p.Value) {
      if ($p.Value -is [datetime]) { return $p.Value.ToString('yyyy-MM-dd') }
      $s = ([string]$p.Value).Trim()
      if ($s) { return $s }
    }
  }
  return ''
}

# Mapel (pembelajaran) per rombel, semester terbaru saja. Hasil: @{ b64; rombel; mapel }
function Get-MapelDapodik([string]$Token) {
  $baris = Get-DataDapodik $Token 'getRombonganBelajar' 'rombel'
  $smt = ''
  foreach ($r in $baris) { $s = Get-Nilai $r @('semester_id'); if ([string]::CompareOrdinal($s, $smt) -gt 0) { $smt = $s } }
  $rombel = New-Object System.Collections.ArrayList; $n = 0; $adaIsian = $false
  foreach ($r in $baris) {
    if ((Get-Nilai $r @('semester_id')) -ne $smt) { continue }
    $isi = New-Object System.Collections.ArrayList
    $p = $r.PSObject.Properties['pembelajaran']
    if ($p) {
      $adaIsian = $true
      foreach ($m in @($p.Value)) {
        if ($null -eq $m) { continue }
        [void]$isi.Add([ordered]@{ id = (Get-Nilai $m @('pembelajaran_id')); kode = (Get-Nilai $m @('mata_pelajaran_id')); nama = (Get-Nilai $m @('mata_pelajaran_id_str', 'nama_mata_pelajaran'))
          lokal = (Get-Nilai $m @('nama_mata_pelajaran')); guru = (Get-Nilai $m @('ptk_id_str', 'ptk_terdaftar_id_str')); jam = (Get-Nilai $m @('jam_mengajar_per_minggu')) })
        $n++
      }
    }
    [void]$rombel.Add([ordered]@{ id = (Get-Nilai $r @('rombongan_belajar_id')); nama = (Get-Nilai $r @('nama')); tingkat = (Get-Nilai $r @('tingkat_pendidikan_id_str', 'tingkat_pendidikan_id'))
      jenis = (Get-Nilai $r @('jenis_rombel_str', 'jenis_rombel')); mapel = $isi.ToArray() })
  }
  if (-not $adaIsian) { Stop-Pesan 'Web Service tidak menyediakan mapel per rombel (isian "pembelajaran").' }
  $teks = ConvertTo-Json -InputObject ([ordered]@{ semester = $smt; rombel = $rombel.ToArray() }) -Depth 6 -Compress
  return @{ b64 = [Convert]::ToBase64String([System.Text.Encoding]::UTF8.GetBytes($teks)); rombel = $rombel.Count; mapel = $n }
}

# Judul (tingkat 1), subjudul (tingkat 2), nama isian Web Service, wajib ada
$KOLOM = @(
  @('Nama', '', @('nama'), $true), @('NIPD', '', @('nipd'), $false), @('JK', '', @('jenis_kelamin'), $true), @('NISN', '', @('nisn'), $true),
  @('Tempat Lahir', '', @('tempat_lahir'), $true), @('Tanggal Lahir', '', @('tanggal_lahir'), $true), @('NIK', '', @('nik'), $true),
  @('Agama', '', @('agama_id_str'), $false), @('Alamat', '', @('alamat_jalan', 'alamat'), $false), @('RT', '', @('rt'), $false), @('RW', '', @('rw'), $false),
  @('Dusun', '', @('nama_dusun', 'dusun'), $false), @('Kelurahan', '', @('desa_kelurahan', 'kelurahan'), $false), @('Kecamatan', '', @('kecamatan'), $false),
  @('Kode Pos', '', @('kode_pos'), $false), @('Telepon', '', @('nomor_telepon_rumah'), $false), @('HP', '', @('nomor_telepon_seluler'), $false),
  @('Data Ayah', 'Nama', @('nama_ayah'), $false), @('Data Ayah', 'Pekerjaan', @('pekerjaan_ayah_id_str'), $false),
  @('Data Ibu', 'Nama', @('nama_ibu', 'nama_ibu_kandung'), $false), @('Data Ibu', 'Pekerjaan', @('pekerjaan_ibu_id_str'), $false),
  @('Data Wali', 'Nama', @('nama_wali'), $false), @('Data Wali', 'Pekerjaan', @('pekerjaan_wali_id_str'), $false),
  @('Rombel Saat Ini', '', @('nama_rombel'), $true), @('Sekolah Asal', '', @('sekolah_asal'), $false), @('Anak ke-berapa', '', @('anak_keberapa'), $false)
)

function Get-HurufKolom([int]$N) { $s = ''; while ($N -gt 0) { $r = ($N - 1) % 26; $s = [string][char](65 + $r) + $s; $N = [int](($N - 1 - $r) / 26) }; return $s }
function Get-TeksXml([string]$S) { return [System.Security.SecurityElement]::Escape(($S -replace '[\x00-\x08\x0B\x0C\x0E-\x1F\uD800-\uDFFF\uFFFE\uFFFF]', '')) }

function Save-Xlsx([string]$Berkas, $Tabel) {
  Add-Type -AssemblyName System.IO.Compression
  $sb = New-Object System.Text.StringBuilder
  [void]$sb.Append('<?xml version="1.0" encoding="UTF-8" standalone="yes"?><worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"><sheetData>')
  for ($i = 0; $i -lt $Tabel.Count; $i++) {
    [void]$sb.Append('<row r="' + ($i + 1) + '">')
    $sel = $Tabel[$i]
    for ($k = 0; $k -lt $sel.Count; $k++) {
      # semua sel berupa teks, supaya NIK/NISN tidak berubah menjadi angka
      if ($sel[$k] -ne '') { [void]$sb.Append('<c r="' + (Get-HurufKolom ($k + 1)) + ($i + 1) + '" t="inlineStr"><is><t xml:space="preserve">' + (Get-TeksXml $sel[$k]) + '</t></is></c>') }
    }
    [void]$sb.Append('</row>')
  }
  [void]$sb.Append('</sheetData></worksheet>')
  $kepala = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
  $isi = [ordered]@{
    '[Content_Types].xml' = $kepala + '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/><Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/><Override PartName="/xl/worksheets/sheet1.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/></Types>'
    '_rels/.rels' = $kepala + '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/></Relationships>'
    'xl/workbook.xml' = $kepala + '<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships"><sheets><sheet name="Daftar Peserta Didik" sheetId="1" r:id="rId1"/></sheets></workbook>'
    'xl/_rels/workbook.xml.rels' = $kepala + '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet1.xml"/></Relationships>'
    'xl/worksheets/sheet1.xml' = $sb.ToString()
  }
  $utf8 = New-Object System.Text.UTF8Encoding $false
  $fs = [System.IO.File]::Open($Berkas, [System.IO.FileMode]::CreateNew)
  try {
    $zip = New-Object System.IO.Compression.ZipArchive($fs, [System.IO.Compression.ZipArchiveMode]::Create)
    try {
      foreach ($n in $isi.Keys) {
        $s = $zip.CreateEntry($n).Open()
        try { $b = $utf8.GetBytes($isi[$n]); $s.Write($b, 0, $b.Length) } finally { $s.Dispose() }
      }
    } finally { $zip.Dispose() }
  } finally { $fs.Dispose() }
}

# Tombol web: jendela menutup sendiri bila berhasil, dan menunggu dibaca bila gagal
function Wait-Baca([bool]$Berhasil) {
  if (-not $DariWeb) { return }
  if ($Berhasil) { Start-Sleep -Seconds 4 } else { [void](Read-Host 'Tekan Enter untuk menutup') }
}

$satu = $null
try {
  if ($DariWeb) {
    $baru = $false
    $satu = New-Object System.Threading.Mutex($true, 'Local\TheCourseDapodik', [ref]$baru)
    if (-not $baru) { Write-Host 'Tarikan lain masih berjalan.'; Start-Sleep -Seconds 2; exit 1 }
  }
  $token = Get-TokenDapodik
  $kunci = Get-KunciKirim
  Write-Host 'Mengambil data peserta didik dari Dapodik...'
  $baris = Get-DataDapodik $token
  # mapel hanya untuk pengiriman langsung; bila gagal, data siswa tetap dikirim
  $mapel = $null; $galatMapel = ''
  if ($kunci) {
    Write-Host 'Mengambil mapel per rombel dari Dapodik...'
    try { $mapel = Get-MapelDapodik $token } catch { $galatMapel = $_.Exception.Message }
  }
  $token = $null

  # kolom yang tidak disediakan Web Service TIDAK ditulis, supaya impor tidak menganggapnya kosong
  $ada = @{}
  foreach ($r in $baris) { foreach ($p in $r.PSObject.Properties) { $ada[$p.Name] = $true } }
  $pakai = @(); $tanpa = @()
  foreach ($k in $KOLOM) {
    $judul = ($k[0] + ' ' + $k[1]).Trim()
    if (@($k[2] | Where-Object { $ada.ContainsKey($_) }).Count) { $pakai += ,$k }
    elseif ($k[3]) { Stop-Pesan ('Web Service tidak menyediakan isian wajib "{0}". Tidak ada berkas yang dibuat.' -f $judul) }
    else { $tanpa += $judul }
  }

  $atas = @('No'); $bawah = @(''); $lalu = ''
  foreach ($k in $pakai) {
    if ($k[1] -and $k[0] -eq $lalu) { $atas += '' } else { $atas += $k[0] }
    $bawah += $k[1]; $lalu = $k[0]
  }
  $tabel = New-Object System.Collections.ArrayList
  [void]$tabel.Add([string[]]$atas); [void]$tabel.Add([string[]]$bawah)

  $terlihat = @{}; $ganda = 0; $tanpaNama = 0; $perRombel = @{}; $nisn = @{}
  $kosong = [ordered]@{ NISN = 0; NIK = 0; Rombel = 0 }
  foreach ($r in $baris) {
    if (-not (Get-Nilai $r @('nama'))) { $tanpaNama++; continue }
    $id = Get-Nilai $r @('peserta_didik_id')
    if ($id) { if ($terlihat.ContainsKey($id)) { $ganda++; continue }; $terlihat[$id] = $true }
    $sel = @([string]($tabel.Count - 1))
    foreach ($k in $pakai) { $sel += (Get-Nilai $r $k[2]) }
    [void]$tabel.Add([string[]]$sel)
    $n = Get-Nilai $r @('nisn'); $rb = Get-Nilai $r @('nama_rombel')
    if ($n) { $nisn[$n] = 1 + [int]$nisn[$n] } else { $kosong.NISN++ }
    if (-not (Get-Nilai $r @('nik'))) { $kosong.NIK++ }
    if ($rb) { $perRombel[$rb] = 1 + [int]$perRombel[$rb] } else { $kosong.Rombel++ }
  }
  if ($tabel.Count -lt 3) { Stop-Pesan 'Tidak ada peserta didik yang bisa ditulis.' }

  $jumlah = $tabel.Count - 2
  $berkas = $null; $galatKirim = ''; $kirim = [bool]$kunci
  if ($kunci) {
    Write-Host 'Mengirim ke TH.E-Course...'
    $sementara = Join-Path ([System.IO.Path]::GetTempPath()) ('dapodik-' + [Guid]::NewGuid().ToString('N') + '.xlsx')
    try { Save-Xlsx $sementara $tabel; Send-KeCourse $kunci $sementara $jumlah $(if ($mapel) { $mapel.b64 } else { '' }) }
    catch { $galatKirim = $_.Exception.Message }
    finally { if (Test-Path -LiteralPath $sementara) { Remove-Item -LiteralPath $sementara -Force } }
    $kunci = $null
  }
  # berkas dibuat bila tidak mengirim, atau sebagai cadangan saat pengiriman manual gagal
  if (-not $kirim -or ($galatKirim -and -not $Otomatis)) {
    if (-not (Test-Path -LiteralPath $Folder)) { New-Item -ItemType Directory -Path $Folder | Out-Null }
    $berkas = Join-Path $Folder ('Peserta_Didik_Dapodik_{0}.xlsx' -f (Get-Date -Format 'yyyy-MM-dd_HHmmss'))
    Save-Xlsx $berkas $tabel
  }

  Write-Host ''
  Write-Host ('Ditarik dari Dapodik: {0} peserta didik, {1} rombel.' -f $jumlah, $perRombel.Count)
  foreach ($x in ($perRombel.Keys | Sort-Object)) { Write-Host ('  {0}: {1}' -f $x, $perRombel[$x]) }
  foreach ($x in $kosong.Keys) { if ($kosong[$x]) { Write-Host ('Perhatian: {0} peserta didik tanpa {1}.' -f $kosong[$x], $x) } }
  $dobel = @($nisn.Keys | Where-Object { $nisn[$_] -gt 1 }).Count
  if ($dobel) { Write-Host ('Perhatian: {0} NISN dipakai lebih dari satu peserta didik.' -f $dobel) }
  if ($ganda) { Write-Host ('Perhatian: {0} baris berulang untuk peserta didik yang sama dilewati (rombel pertama yang dipakai).' -f $ganda) }
  if ($tanpaNama) { Write-Host ('Perhatian: {0} baris tanpa nama dilewati.' -f $tanpaNama) }
  if ($tanpa.Count) { Write-Host ('Tidak disediakan Web Service, jadi tidak disertakan: ' + ($tanpa -join ', ') + '.') }
  if ($mapel) { Write-Host ('Mapel di Dapodik: {0} mapel di {1} rombel.' -f $mapel.mapel, $mapel.rombel) }
  if ($galatMapel) { Write-Host ('Perhatian: daftar mapel tidak ikut terkirim. ' + $galatMapel) }
  if ($berkas) {
    Write-Host ('Berkas: ' + $berkas)
    Write-Host 'Berkas ini berisi NIK dan data pribadi. Hapus setelah selesai dipakai.'
    if (-not $TanpaBuka) { Start-Process explorer.exe -ArgumentList ('/select,"{0}"' -f $berkas) }
  }
  Write-Host ''
  if ($galatKirim) {
    if ($berkas) { $galatKirim += ' Berkas di atas bisa diunggah manual.' }
    Stop-Pesan ('Pengiriman tidak berhasil dipastikan. ' + $galatKirim)
  }
  if (-not $berkas) {
    Write-Host 'TERKIRIM ke TH.E-Course. Data Induk belum berubah: buka menu Laporan atau Impor Dapodik untuk memeriksa dan menerapkan.'
    Write-Log ('Terkirim: {0} peserta didik.' -f $jumlah)
  }
  Wait-Baca (-not $berkas)
  exit 0
} catch {
  Write-Host ('GAGAL: ' + $_.Exception.Message)
  Write-Log ('GAGAL: ' + $_.Exception.Message)
  Wait-Baca $false
  exit 1
}
