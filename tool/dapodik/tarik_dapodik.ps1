# Penarik data peserta didik dari Web Service resmi aplikasi Dapodik di komputer ini (BACA SAJA).
# Hasil: berkas .xlsx berformat "Daftar Peserta Didik" untuk menu Impor Dapodik / Laporan Data Induk vs Dapodik.
# - Hanya memanggil GET /WebService/getPesertaDidik. Tidak menyentuh database Dapodik dan tidak mengirim data ke internet.
# - Alamat dibatasi ke komputer ini (localhost), pengalihan alamat dan proxy dimatikan, supaya token tidak terkirim ke tempat lain.
# - Token disimpan terenkripsi (DPAPI): hanya bisa dibuka oleh pengguna Windows yang sama di komputer yang sama.
# Berkas ini sengaja ASCII saja: Windows PowerShell 5.1 salah membaca UTF-8 tanpa BOM.
param(
  [string]$Npsn = 'P9908207',
  [string]$Alamat = 'http://localhost:5774',
  [string]$Folder = (Join-Path $HOME 'Dapodik TH.E-Course'),
  [switch]$GantiToken,
  [switch]$TanpaBuka
)
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version 2

function Stop-Pesan([string]$Pesan) { throw (New-Object System.InvalidOperationException $Pesan) }

function Get-TokenDapodik {
  if ($env:DAPODIK_TOKEN) { return $env:DAPODIK_TOKEN }
  $dir = Join-Path $HOME '.thecourse-dapodik'
  $berkas = Join-Path $dir 'token.txt'
  if ((Test-Path -LiteralPath $berkas) -and -not $GantiToken) {
    try { $aman = (Get-Content -LiteralPath $berkas -Raw).Trim() | ConvertTo-SecureString }
    catch { Stop-Pesan 'Token tersimpan tidak bisa dibuka. Jalankan lagi dengan -GantiToken.' }
  } else {
    Write-Host 'Token dibuat di aplikasi Dapodik, menu Pengaturan > Web Service.'
    $aman = Read-Host 'Tempel token Web Service Dapodik (tidak ditampilkan)' -AsSecureString
    if ($aman.Length -eq 0) { Stop-Pesan 'Token kosong.' }
    if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir | Out-Null }
    ConvertFrom-SecureString $aman | Set-Content -LiteralPath $berkas -Encoding ASCII
  }
  return (New-Object System.Net.NetworkCredential('', $aman)).Password
}

function Get-DataDapodik([string]$Token) {
  $uri = [Uri]$Alamat
  if (-not $uri.IsLoopback -or $uri.Scheme -ne 'http') { Stop-Pesan 'Alamat Dapodik harus di komputer ini, mis. http://localhost:5774' }
  $url = '{0}/WebService/getPesertaDidik?npsn={1}' -f $Alamat.TrimEnd('/'), [Uri]::EscapeDataString($Npsn)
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
  if ($null -eq $data -or -not ($data.PSObject.Properties.Name -contains 'rows')) { Stop-Pesan 'Jawaban Dapodik tidak berisi daftar peserta didik. Periksa token dan NPSN.' }
  $baris = @($data.rows | Where-Object { $null -ne $_ })
  if (-not $baris.Count) { Stop-Pesan 'Dapodik mengembalikan 0 peserta didik. Tidak ada berkas yang dibuat.' }
  if (($data.PSObject.Properties.Name -contains 'results') -and [int]$data.results -gt $baris.Count) {
    Stop-Pesan ('Data tidak lengkap: Dapodik menyebut {0} peserta didik tetapi hanya mengirim {1}. Tidak ada berkas yang dibuat.' -f $data.results, $baris.Count)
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

try {
  $token = Get-TokenDapodik
  Write-Host 'Mengambil data peserta didik dari Dapodik...'
  $baris = Get-DataDapodik $token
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

  if (-not (Test-Path -LiteralPath $Folder)) { New-Item -ItemType Directory -Path $Folder | Out-Null }
  $berkas = Join-Path $Folder ('Peserta_Didik_Dapodik_{0}.xlsx' -f (Get-Date -Format 'yyyy-MM-dd_HHmmss'))
  Save-Xlsx $berkas $tabel

  Write-Host ''
  Write-Host ('Selesai: {0} peserta didik, {1} rombel.' -f ($tabel.Count - 2), $perRombel.Count)
  foreach ($x in ($perRombel.Keys | Sort-Object)) { Write-Host ('  {0}: {1}' -f $x, $perRombel[$x]) }
  foreach ($x in $kosong.Keys) { if ($kosong[$x]) { Write-Host ('Perhatian: {0} peserta didik tanpa {1}.' -f $kosong[$x], $x) } }
  $dobel = @($nisn.Keys | Where-Object { $nisn[$_] -gt 1 }).Count
  if ($dobel) { Write-Host ('Perhatian: {0} NISN dipakai lebih dari satu peserta didik.' -f $dobel) }
  if ($ganda) { Write-Host ('Perhatian: {0} baris berulang untuk peserta didik yang sama dilewati (rombel pertama yang dipakai).' -f $ganda) }
  if ($tanpaNama) { Write-Host ('Perhatian: {0} baris tanpa nama dilewati.' -f $tanpaNama) }
  if ($tanpa.Count) { Write-Host ('Tidak disediakan Web Service, jadi tidak ada di berkas: ' + ($tanpa -join ', ') + '.') }
  Write-Host ('Berkas: ' + $berkas)
  Write-Host 'Berkas ini berisi NIK dan data pribadi. Hapus setelah selesai dipakai.'
  if (-not $TanpaBuka) { Start-Process explorer.exe -ArgumentList ('/select,"{0}"' -f $berkas) }
  exit 0
} catch {
  Write-Host ('GAGAL: ' + $_.Exception.Message)
  exit 1
}
