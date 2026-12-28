# Penghubung TH.E-Course dengan Web Service resmi aplikasi Dapodik di komputer ini: menarik peserta didik & mapel, dan mengirim nilai.
# Hasil: dikirim ke TH.E-Course (bila kunci pengiriman sudah diisi), atau berkas .xlsx berformat "Daftar Peserta Didik"
# untuk menu Impor Dapodik / Laporan Data Induk vs Dapodik.
# - Tarikan biasa hanya memanggil GET getPesertaDidik dan getRombonganBelajar. Tidak menyentuh database Dapodik.
# - Menulis ke Dapodik hanya bila admin sudah menyiapkan nilai di web DAN operator menekan tombol Kirim (atau mengetik KIRIM) di alat ini (Invoke-KirimNilai).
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
  [switch]$Nilai,      # hanya mengirim nilai yang sudah disiapkan di web
  [switch]$Cek,        # hanya membaca: memeriksa layanan nilai Dapodik, tanpa nama siswa
  [switch]$Jendela,    # tampil sebagai jendela Windows, bukan teks (dipakai tombol web dan berkas .wsf)
  [switch]$Terpasang,  # dari pasang.ps1: mengabarkan alat sudah terpasang; token dan kunci diminta bila belum ada, tanpa menarik data
  [switch]$TanpaBuka
)
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version 2

function Stop-Pesan([string]$Pesan) { throw (New-Object System.InvalidOperationException $Pesan) }

$RAHASIA = Join-Path $HOME '.thecourse-dapodik'

# ---------- jendela (-Jendela) ----------
# Jendela WPF berjalan di utasnya sendiri; bagian utama hanya menaruh isi di $script:JD dan menunggu jawaban, jadi tidak macet saat membaca Dapodik.
# Menulis ke Dapodik tetap butuh satu klik tombol Kirim. Tombol bawaan (Enter/Esc) dan tanda silang = batal.
$script:JD = $null; $script:CATATAN = @()
$UTAS_JENDELA = {
  param($D)
  try {
    Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase
    $w = [Windows.Markup.XamlReader]::Parse(@'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
  Title="TH.E-Course - Dapodik" Width="600" SizeToContent="Height" MaxHeight="720" ResizeMode="CanMinimize" WindowStartupLocation="CenterScreen"
  Background="#F7F6FB" FontFamily="Segoe UI" FontSize="14" Foreground="#23212B" UseLayoutRounding="True" TextOptions.TextFormattingMode="Display">
  <Window.Resources>
    <Style TargetType="Button">
      <Setter Property="MinWidth" Value="110"/><Setter Property="Height" Value="38"/><Setter Property="Margin" Value="10,0,0,0"/><Setter Property="Padding" Value="18,0"/>
      <Setter Property="Background" Value="#FFFFFF"/><Setter Property="Foreground" Value="#4B3FA8"/><Setter Property="BorderBrush" Value="#C9C4E4"/><Setter Property="FontWeight" Value="SemiBold"/><Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="Button">
        <Border x:Name="b" CornerRadius="8" Background="{TemplateBinding Background}" BorderBrush="{TemplateBinding BorderBrush}" BorderThickness="1" Padding="{TemplateBinding Padding}">
          <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/></Border>
        <ControlTemplate.Triggers>
          <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="b" Property="Opacity" Value="0.88"/></Trigger>
          <Trigger Property="IsKeyboardFocused" Value="True"><Setter TargetName="b" Property="BorderBrush" Value="#23212B"/></Trigger>
        </ControlTemplate.Triggers></ControlTemplate></Setter.Value></Setter>
    </Style>
  </Window.Resources>
  <DockPanel>
    <Border DockPanel.Dock="Top" Background="#5B45C9" Padding="24,18">
      <StackPanel><TextBlock x:Name="Judul" Foreground="White" FontSize="20" FontWeight="SemiBold" TextWrapping="Wrap"/>
        <TextBlock x:Name="Sub" Foreground="#E3DEFA" Margin="0,3,0,0" TextWrapping="Wrap"/></StackPanel>
    </Border>
    <StackPanel DockPanel.Dock="Bottom" Orientation="Horizontal" HorizontalAlignment="Right" Margin="24,0,24,20" x:Name="Tombol">
      <Button x:Name="Tidak"/><Button x:Name="Ya" Background="#5B45C9" BorderBrush="#5B45C9" Foreground="White"/>
    </StackPanel>
    <StackPanel Margin="24,18,24,18">
      <TextBlock x:Name="Teks" TextWrapping="Wrap" FontSize="15" LineHeight="22"/>
      <ProgressBar x:Name="Maju" Height="6" Margin="0,14,0,4" Foreground="#5B45C9" Background="#E3DEFA" BorderThickness="0"/>
      <PasswordBox x:Name="Rahasia" Height="36" Margin="0,12,0,0" Padding="8,0" VerticalContentAlignment="Center"/>
      <Border x:Name="Kartu" Background="White" BorderBrush="#E4E1F0" BorderThickness="1" CornerRadius="10" Margin="0,14,0,0" Padding="14,8">
        <ScrollViewer MaxHeight="290" VerticalScrollBarVisibility="Auto"><Grid x:Name="Tabel"/></ScrollViewer></Border>
      <Border x:Name="KotakAwas" Background="#FFF3DC" CornerRadius="8" Margin="0,12,0,0" Padding="12,9"><TextBlock x:Name="Awas" Foreground="#7A4B00" TextWrapping="Wrap"/></Border>
      <ScrollViewer x:Name="KotakCatatan" MaxHeight="110" Margin="0,12,0,0" VerticalScrollBarVisibility="Auto"><TextBlock x:Name="Catatan" Foreground="#5E5A6E" FontSize="12.5" TextWrapping="Wrap"/></ScrollViewer>
    </StackPanel>
  </DockPanel>
</Window>
'@)
    $u = @{}; foreach ($n in 'Judul', 'Sub', 'Teks', 'Maju', 'Rahasia', 'Kartu', 'Tabel', 'KotakAwas', 'Awas', 'KotakCatatan', 'Catatan', 'Tombol', 'Ya', 'Tidak') { $u[$n] = $w.FindName($n) }
    $kuas = { param($h) (New-Object Windows.Media.BrushConverter).ConvertFromString($h) }
    # ikon kecil di bilah tugas, menggantikan ikon PowerShell
    $dv = New-Object Windows.Media.DrawingVisual; $dc = $dv.RenderOpen()
    $dc.DrawRoundedRectangle((& $kuas '#5B45C9'), $null, (New-Object Windows.Rect 0, 0, 32, 32), 7, 7)
    $dc.DrawGeometry($null, (New-Object Windows.Media.Pen ([Windows.Media.Brushes]::White), 3.5), [Windows.Media.Geometry]::Parse('M8,17 L14,23 L24,10')); $dc.Close()
    $bmp = New-Object Windows.Media.Imaging.RenderTargetBitmap 32, 32, 96, 96, ([Windows.Media.PixelFormats]::Pbgra32); $bmp.Render($dv); $w.Icon = $bmp

    $tampil = { param($o, $v) $o.Visibility = $(if ($v) { 'Visible' } else { 'Collapsed' }) }
    $isi = {
      $u.Judul.Text = $D.judul; $u.Sub.Text = $D.sub; & $tampil $u.Sub $D.sub
      $u.Teks.Text = $D.teks; $u.Teks.Foreground = & $kuas $(switch ($D.nada) { 'baik' { '#1E7B34' } 'buruk' { '#B3261E' } default { '#23212B' } })
      $u.Teks.FontWeight = $(if ($D.nada) { 'SemiBold' } else { 'Normal' })
      & $tampil $u.Maju ($D.mode -eq 'kerja'); $u.Maju.IsIndeterminate = $D.persen -lt 0; if ($D.persen -ge 0) { $u.Maju.Value = $D.persen }
      & $tampil $u.Rahasia ($D.mode -eq 'rahasia')
      & $tampil $u.KotakAwas $D.awas; $u.Awas.Text = $D.awas
      & $tampil $u.KotakCatatan $D.catatan; $u.Catatan.Text = $D.catatan
      & $tampil $u.Tombol ($D.mode -ne 'kerja'); & $tampil $u.Ya $D.ya; $u.Ya.Content = $D.ya; $u.Tidak.Content = $D.tidak
      & $tampil $u.Kartu @($D.tabel).Count
      $u.Tabel.Children.Clear(); $u.Tabel.RowDefinitions.Clear(); $u.Tabel.ColumnDefinitions.Clear()
      $r = 0
      foreach ($b in @($D.tabel)) {
        $u.Tabel.RowDefinitions.Add((New-Object Windows.Controls.RowDefinition))
        for ($c = 0; $c -lt $b.Count; $c++) {
          if ($r -eq 0) { $k = New-Object Windows.Controls.ColumnDefinition; $k.Width = $(if ($c) { New-Object Windows.GridLength 68 } else { New-Object Windows.GridLength 1, 'Star' }); $u.Tabel.ColumnDefinitions.Add($k) }
          $t = New-Object Windows.Controls.TextBlock; $t.Text = [string]$b[$c]; $t.Margin = '0,5,0,5'; $t.TextWrapping = 'Wrap'
          if ($c) { $t.TextAlignment = 'Right' }
          if ($r -eq 0) { $t.FontSize = 12; $t.Foreground = & $kuas '#6F6A82' }
          elseif ($c -and $t.Text -eq '0') { $t.Foreground = & $kuas '#B9B5C9' }
          elseif ($c) { $t.FontWeight = 'SemiBold'; if ($b[0] -and $D.tabel[0][$c] -eq 'Gagal') { $t.Foreground = & $kuas '#B3261E' } }
          [Windows.Controls.Grid]::SetRow($t, $r); [Windows.Controls.Grid]::SetColumn($t, $c); [void]$u.Tabel.Children.Add($t)
        }
        $r++
      }
      if ($D.mode -eq 'rahasia') { $u.Rahasia.Clear(); [void]$u.Rahasia.Focus() } elseif ($D.mode -ne 'kerja') { [void]$u.Tidak.Focus() }
      $u.Ya.IsDefault = $D.mode -eq 'rahasia'; $u.Tidak.IsCancel = $true
    }
    $jawab = {
      param($j)
      if ($D.mode -eq 'kerja') { return }
      if ($j -eq 'ya' -and $D.mode -eq 'rahasia') { if (-not $u.Rahasia.SecurePassword.Length) { return }; $D.isian = $u.Rahasia.SecurePassword.Copy(); $u.Rahasia.Clear() }
      $selesai = $D.mode -eq 'selesai'; $D.mode = 'kerja'
      if ($selesai) { $D.tutup = $true; $D.jawab = $j; $w.Close(); return }
      $D.teks = 'Memproses...'; $D.tabel = @(); $D.awas = ''; $D.catatan = ''; & $isi
      $D.jawab = $j
    }
    # isi bertambah -> jendela tetap utuh di atas bilah tugas
    $layar = [Windows.SystemParameters]::WorkArea; $w.MaxHeight = [Math]::Min(720, $layar.Height)
    $w.Add_SizeChanged({ if ($w.Top + $w.ActualHeight -gt $layar.Bottom) { $w.Top = [Math]::Max($layar.Top, $layar.Bottom - $w.ActualHeight) } })
    $u.Ya.Add_Click({ & $jawab 'ya' }); $u.Tidak.Add_Click({ & $jawab 'tidak' })
    # selama bekerja jendela tidak bisa ditutup, supaya pengiriman tidak terputus di tengah
    $w.Add_Closing({ param($s, $e) if (-not $D.tutup) { if ($D.mode -eq 'kerja') { $e.Cancel = $true } else { $D.tutup = $true; $D.jawab = 'tidak' } } })
    $lihat = @{ v = -1 }
    $jam = New-Object Windows.Threading.DispatcherTimer; $jam.Interval = [TimeSpan]::FromMilliseconds(80)
    $jam.Add_Tick({
      try {
        if ($D.tutup) { $jam.Stop(); $w.Close(); return }
        if ($D.batas -and (Get-Date) -gt $D.batas) { & $jawab 'tidak'; return }
        if ($lihat.v -ne $D.versi) {
          $lihat.v = $D.versi; $m = $D.mode; & $isi
          if ($m -ne 'kerja' -and $m -ne $lihat.m) { $w.Topmost = $true; [void]$w.Activate(); $w.Topmost = $false }
          $lihat.m = $m
        }
      } catch { $D.galat = $_.Exception.Message; $D.tutup = $true; $D.jawab = 'tidak' }
    })
    $w.Add_ContentRendered({ $D.siap = $true; $w.Topmost = $true; [void]$w.Activate(); $w.Topmost = $false })
    & $isi; $jam.Start()
    [void]$w.ShowDialog()
  } catch { $D.galat = $_.Exception.Message } finally { $D.tutup = $true; if (-not $D.jawab) { $D.jawab = 'tidak' } }
}
function Open-Jendela {
  $script:JD = [hashtable]::Synchronized(@{ versi = 0; mode = 'kerja'; judul = 'Alat Dapodik'; sub = ''; teks = 'Menyiapkan...'; nada = ''; tabel = @(); awas = ''; catatan = ''; ya = ''; tidak = 'Tutup'
      persen = -1; batas = $null; jawab = $null; isian = $null; siap = $false; tutup = $false; galat = '' })
  $rs = [RunspaceFactory]::CreateRunspace(); $rs.ApartmentState = 'STA'; $rs.ThreadOptions = 'ReuseThread'; $rs.Open()
  $p = [PowerShell]::Create(); $p.Runspace = $rs; [void]$p.AddScript($UTAS_JENDELA.ToString()).AddArgument($script:JD); [void]$p.BeginInvoke()
  $habis = (Get-Date).AddSeconds(30)
  while (-not $script:JD.siap -and -not $script:JD.tutup -and (Get-Date) -lt $habis) { Start-Sleep -Milliseconds 50 }
  if (-not $script:JD.siap) { $g = $script:JD.galat; $script:JD = $null; Stop-Pesan ('Jendela alat tidak bisa dibuka. ' + $g) }
}
# Tanpa -Jendela tidak berbuat apa-apa. Isian yang tidak disebut kembali ke bawaan, kecuali judul dan sub.
function Set-Jendela([hashtable]$Isi) {
  $d = $script:JD; if (-not $d) { return }
  $b = @{ mode = 'kerja'; teks = ''; nada = ''; tabel = @(); awas = ''; catatan = ''; ya = ''; tidak = 'Tutup'; persen = -1; batas = $null; jawab = $null; isian = $null }
  foreach ($k in $Isi.Keys) { $b[$k] = $Isi[$k] }
  foreach ($k in $b.Keys) { if ($k -ne 'mode') { $d[$k] = $b[$k] } }
  $d.mode = $b.mode; $d.versi++
}
function Wait-Jendela { while ($null -eq $script:JD.jawab -and -not $script:JD.tutup) { Start-Sleep -Milliseconds 80 }; return [string]$script:JD.jawab }
function Read-Rahasia([string]$Penjelasan, [string]$Minta, [string]$Tidak) {
  if (-not $script:JD) { Write-Host $Penjelasan; return (Read-Host $Minta -AsSecureString) }
  Set-Jendela @{ mode = 'rahasia'; teks = $Penjelasan; ya = 'Simpan'; tidak = $Tidak }
  if ((Wait-Jendela) -eq 'ya') { $a = $script:JD.isian; $script:JD.isian = $null; Set-Jendela @{ teks = 'Menyiapkan...' }; return $a }
  return (New-Object System.Security.SecureString)
}
function Write-Catatan([string]$Teks) { Write-Host $Teks; $script:CATATAN += $Teks.Trim() }
function Get-TabelNilai($Rencana) {
  $gagal = @($Rencana | Where-Object { $_.gagal }).Count
  $t = @(, (@('Mapel', 'Baru', 'Diganti', 'Sama', 'Dilewati') + $(if ($gagal) { 'Gagal' } else { @() })))
  foreach ($x in $Rencana) { $t += , (@($x.nama, $x.baru, $x.ubah, $x.sama, $x.lewat) + $(if ($gagal) { $x.gagal } else { @() })) }
  return , $t
}
function Get-NamaSemester([string]$S) { return $(if ($S[4] -eq '1') { 'Ganjil' } else { 'Genap' }) + ' ' + $S.Substring(0, 4) + '/' + ([int]$S.Substring(0, 4) + 1) }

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
  if ($Otomatis) { Stop-Pesan 'Token Dapodik belum diisi. Jalankan Tarik-Dapodik.wsf sekali secara manual.' }
  $aman = Read-Rahasia 'Tempel token Web Service Dapodik. Token dibuat di aplikasi Dapodik, menu Pengaturan > Web Service.' 'Token (tidak ditampilkan)' 'Batal'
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
  if ($Otomatis) { Stop-Pesan 'Kunci pengiriman belum diisi. Jalankan Tarik-Dapodik.wsf sekali secara manual.' }
  $aman = Read-Rahasia 'Tempel kunci pengiriman. Kunci dibuat admin di TH.E-Course, menu Impor Dapodik.' 'Kunci (tidak ditampilkan), atau Enter untuk membuat Excel saja' 'Buat Excel saja'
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
function Invoke-Course([string]$Fungsi, [string]$Isian) {
  $uri = [Uri]$Server
  if (-not (Test-AlamatServer $uri)) { Stop-Pesan 'Alamat server TH.E-Course tidak dikenali. Data tidak dikirim.' }
  [System.Net.ServicePointManager]::SecurityProtocol = [System.Net.ServicePointManager]::SecurityProtocol -bor [System.Net.SecurityProtocolType]::Tls12
  $isi = [System.Text.Encoding]::UTF8.GetBytes('{"fn":"' + $Fungsi + '","args":' + $Isian + '}')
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
  return $j.data
}
function Send-KeCourse([string]$Kunci, [string]$Berkas, [int]$Jumlah, [string]$Mapel) {
  # base64 dan kunci hanya berisi huruf aman, jadi JSON cukup dirangkai
  $d = Invoke-Course 'waDapodikKirim' ('["' + $Kunci + '","' + [Convert]::ToBase64String([System.IO.File]::ReadAllBytes($Berkas)) + '","' + $Mapel + '"]')
  if ([int]$d.jumlah -ne $Jumlah) { Stop-Pesan ('Server mencatat {0} peserta didik, seharusnya {1}.' -f $d.jumlah, $Jumlah) }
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

# $Fungsi: nama layanan Web Service; $Apa: sebutannya di pesan; $Tambahan: isian alamat lain (&a=b); $BolehKosong: 0 baris bukan galat
function Get-DataDapodik([string]$Token, [string]$Fungsi = 'getPesertaDidik', [string]$Apa = 'peserta didik', [string]$Tambahan = '', [bool]$BolehKosong = $false) {
  $uri = [Uri]$Alamat
  if (-not $uri.IsLoopback -or $uri.Scheme -ne 'http') { Stop-Pesan 'Alamat Dapodik harus di komputer ini, mis. http://localhost:5774' }
  $url = '{0}/WebService/{1}?npsn={2}' -f $Alamat.TrimEnd('/'), $Fungsi, [Uri]::EscapeDataString($Npsn)
  $url += $Tambahan
  $req = [System.Net.HttpWebRequest][System.Net.WebRequest]::Create($url)
  $req.Method = 'GET'; $req.Timeout = 180000; $req.ReadWriteTimeout = 180000
  $req.AllowAutoRedirect = $false; $req.Proxy = $null; $req.Accept = 'application/json'
  $req.Headers.Add('Authorization', 'Bearer ' + $Token)
  try { $res = $req.GetResponse() }
  catch [System.Net.WebException] {
    $r = $_.Exception.Response
    if ($r) {
      $kode = [int]$r.StatusCode; $alasan = ''
      try { $alasan = ((((Read-Jawaban $r) -replace '<[^>]*>', ' ') -replace '\s+', ' ').Trim()).Replace($Token, '***') } catch { } finally { $r.Close() }
      # untuk mata evaluasi, Dapodik menjawab 400 "Template tidak ditemukan" bila datanya memang 0 baris
      if ($BolehKosong -and $kode -eq 400 -and $alasan -match '"success"\s*:\s*false' -and $alasan -match 'tidak ditemukan') { return ,@() }
      if ($alasan.Length -gt 200) { $alasan = $alasan.Substring(0, 200) }
      Stop-Pesan ('Dapodik menolak permintaan {0} (HTTP {1}). {2}' -f $Fungsi, $kode, $(if ($alasan) { 'Alasannya: ' + $alasan } else { 'Periksa token dan NPSN.' }))
    }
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
  if (-not $baris.Count -and -not $BolehKosong) { Stop-Pesan ('Dapodik mengembalikan 0 {0}. Tidak ada berkas yang dibuat.' -f $Apa) }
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

# ---------- kirim nilai (paket disiapkan admin di web, server: DapodikNilai.gs) ----------
# Satu-satunya bagian yang MENULIS ke Dapodik, lewat Web Service resmi: postMatevRapor (mata evaluasi, bila belum ada) dan postNilai.
# Tidak ada yang ditulis sebelum operator menekan Kirim (atau mengetik KIRIM). Setelah menulis, nilai dibaca ulang; hanya yang terbukti tersimpan dihitung berhasil.
function Get-Angka($Baris, [string]$Nama) {
  $s = Get-Nilai $Baris @($Nama); $n = [decimal]0
  if ($s -and [decimal]::TryParse($s.Replace(',', '.'), [System.Globalization.NumberStyles]::Number, [System.Globalization.CultureInfo]::InvariantCulture, [ref]$n)) { return $n }
  return $null
}

function Send-KeDapodik([string]$Token, [string]$Fungsi, [string]$Semester, $Data) {
  $url = '{0}/WebService/{1}npsn={2}&semester_id={3}' -f $Alamat.TrimEnd('/'), $Fungsi, [Uri]::EscapeDataString($Npsn), $Semester
  $uri = [Uri]$url
  if (-not $uri.IsLoopback -or $uri.Scheme -ne 'http') { Stop-Pesan 'Alamat Dapodik harus di komputer ini, mis. http://localhost:5774' }
  $isi = [System.Text.Encoding]::UTF8.GetBytes((ConvertTo-Json -InputObject $Data -Depth 3 -Compress))
  $pesan = ''
  for ($i = 0; $i -lt 2; $i++) {
    if ($i) { Start-Sleep -Milliseconds 1500 }
    $res = $null; $teks = ''; $kode = 0
    try {
      $req = [System.Net.HttpWebRequest][System.Net.WebRequest]::Create($uri)
      $req.Method = 'POST'; $req.ContentType = 'application/json'; $req.Timeout = 60000; $req.ReadWriteTimeout = 60000
      $req.AllowAutoRedirect = $false; $req.Proxy = $null; $req.Accept = 'application/json'; $req.ContentLength = $isi.Length
      $req.Headers.Add('Authorization', 'Bearer ' + $Token)
      $s = $req.GetRequestStream(); try { $s.Write($isi, 0, $isi.Length) } finally { $s.Dispose() }
      try { $res = $req.GetResponse() } catch [System.Net.WebException] { $res = $_.Exception.Response; if (-not $res) { throw } }
      $kode = [int]$res.StatusCode; $teks = Read-Jawaban $res
    } catch { $pesan = 'Dapodik tidak menjawab.'; continue } finally { if ($res) { $res.Close() } }
    # jawabannya bisa JSON atau teks bergaya {'success' : true, ...}
    if ($kode -eq 200 -and $teks -match '["'']success["'']\s*:\s*"?true') { return '' }
    $pesan = 'HTTP {0}: {1}' -f $kode, (($teks -replace '<[^>]*>', ' ') -replace '\s+', ' ').Trim()
    if ($pesan.Length -gt 180) { $pesan = $pesan.Substring(0, 180) }
    # penolakan yang jelas tidak diulang; gangguan sementara diulang sekali (nilai_id sama, jadi tidak dobel)
    if ($kode -lt 500 -and $teks -match '["'']success["'']') { break }
  }
  return $pesan
}

# Nilai rapor yang sudah ada untuk satu mata evaluasi: @{ anggota_rombel_id = baris }
function Get-NilaiDapodik([string]$Token, [string]$Semester, [string]$IdEvaluasi) {
  $peta = @{}
  foreach ($r in (Get-DataDapodik $Token 'getNilai' 'nilai' ('&semester_id=' + $Semester + '&table=rapor&id_evaluasi=' + $IdEvaluasi) $true)) {
    if ((Get-Nilai $r @('soft_delete')) -eq '1') { continue }
    # bila penyaring diabaikan server, baris mata evaluasi lain tidak ikut terbaca
    $e = Get-Nilai $r @('id_evaluasi'); if ($e -and $e -ne $IdEvaluasi) { continue }
    $a = Get-Nilai $r @('anggota_rombel_id'); if ($a -and -not $peta.ContainsKey($a)) { $peta[$a] = $r }
  }
  return $peta
}

# Akun Dapodik yang dicatat sebagai pengubah: sama dengan mata evaluasi yang sudah ada, atau satu-satunya Operator Sekolah.
function Get-Pengubah([string]$Token, [string]$Semester, $Matev) {
  foreach ($m in $Matev) { $u = Get-Nilai $m @('updater_id'); if ($u) { return $u } }
  $op = @{}
  foreach ($p in (Get-DataDapodik $Token 'getPengguna' 'pengguna' ('&semester_id=' + $Semester))) {
    $u = Get-Nilai $p @('pengguna_id')
    if ($u -and (Get-Nilai $p @('peran_id_str')) -match 'operator sekolah') { $op[$u] = $true }
  }
  if ($op.Count -eq 1) { return @($op.Keys)[0] }
  Stop-Pesan 'Akun pengubah tidak bisa ditentukan. Buat satu mata evaluasi rapor lewat menu Nilai di Dapodik, lalu siapkan nilai lagi.'
}

function Invoke-KirimNilai([string]$Token, [string]$Kunci, $Paket) {
  $id = Get-Nilai $Paket @('id'); $smt = Get-Nilai $Paket @('semester'); $kkm = Get-Angka $Paket 'kkm'
  if ($smt -notmatch '^\d{5}$' -or $id -notmatch '^[0-9A-Za-z-]{8,64}$') { Stop-Pesan 'Paket nilai tidak dikenali.' }
  $lapor = [ordered]@{ batal = $false; pesan = ''; mapel = @() }
  $kirimLapor = { [void](Invoke-Course 'waDapodikNilaiLapor' ('["' + $Kunci + '","' + $id + '",' + (ConvertTo-Json -InputObject $lapor -Depth 4 -Compress) + ']')) }
  try {
    Write-Host ('KIRIM NILAI {0} ke Dapodik, semester {1}. Disiapkan oleh {2}.' -f (Get-Nilai $Paket @('rombel')), $smt, (Get-Nilai $Paket @('oleh')))
    Write-Host 'Nilai akhir diisikan sama ke Pengetahuan dan Keterampilan.'
    Write-Host 'Membaca Dapodik...'
    if ($script:JD) { $script:JD.judul = 'Kirim nilai ' + (Get-Nilai $Paket @('rombel')) + ' ke Dapodik'; $script:JD.sub = 'Semester ' + (Get-NamaSemester $smt) + ', disiapkan oleh ' + (Get-Nilai $Paket @('oleh')) }
    Set-Jendela @{ teks = 'Membaca Dapodik dan membandingkan nilainya...' }
    $rombel = @{}
    foreach ($r in (Get-DataDapodik $Token 'getRombonganBelajar' 'rombel')) { if ((Get-Nilai $r @('semester_id')) -eq $smt) { $rombel[(Get-Nilai $r @('rombongan_belajar_id'))] = $r } }
    $perNisn = @{}; $perNama = @{}
    foreach ($r in (Get-DataDapodik $Token)) {
      $pd = Get-Nilai $r @('peserta_didik_id'); if (-not $pd) { continue }
      $n = Get-Nilai $r @('nisn'); if ($n) { if (-not $perNisn.ContainsKey($n)) { $perNisn[$n] = @{} }; $perNisn[$n][$pd] = $true }
      $k = ((Get-Nilai $r @('nama')) -replace '\s+', ' ').ToLowerInvariant() + '|' + (Get-Nilai $r @('tanggal_lahir'))
      if (-not $perNama.ContainsKey($k)) { $perNama[$k] = @{} }; $perNama[$k][$pd] = $true
    }
    # mata evaluasi yang dibuat dari template maupun tidak
    $matev = @{}
    foreach ($t in 1, 0) {
      foreach ($m in (Get-DataDapodik $Token 'getMatevNilai' 'mata evaluasi' ('&semester_id=' + $smt + '&a_dari_template=' + $t) $true)) {
        if ((Get-Nilai $m @('soft_delete')) -ne '1') { $matev[(Get-Nilai $m @('id_evaluasi'))] = $m }
      }
    }

    $siswa = @($Paket.siswa); $rencana = @(); $jumlah = @{ baru = 0; ubah = 0 }; $i = -1
    Write-Host ''
    foreach ($m in @($Paket.mapel)) {
      $i++
      $x = @{ kode = (Get-Nilai $m @('kode')); nama = (Get-Nilai $m @('nama')); evaluasi = ''; buat = $null; tulis = @(); baru = 0; ubah = 0; sama = 0; gagal = 0; lewat = 0; sebab = '' }
      $rencana += $x
      $adaNilai = @($siswa | Where-Object { $null -ne @($_.n)[$i] })
      $rbId = Get-Nilai $m @('rombelId'); $pbId = Get-Nilai $m @('pembelajaranId'); $kd = Get-Nilai $m @('kodeDapodik')
      $r = $rombel[$rbId]; $pb = $null; $anggota = @{}
      if ($r) {
        if ($r.PSObject.Properties['pembelajaran']) { $pb = @($r.pembelajaran | Where-Object { $_ -and (Get-Nilai $_ @('pembelajaran_id')) -eq $pbId -and (Get-Nilai $_ @('mata_pelajaran_id')) -eq $kd })[0] }
        if ($r.PSObject.Properties['anggota_rombel']) { foreach ($a in @($r.anggota_rombel)) { if ($a) { $anggota[(Get-Nilai $a @('peserta_didik_id'))] = Get-Nilai $a @('anggota_rombel_id') } } }
      }
      $milik = @($matev.Values | Where-Object { (Get-Nilai $_ @('rombongan_belajar_id')) -eq $rbId -and ((Get-Nilai $_ @('pembelajaran_id')) -eq $pbId -or (Get-Nilai $_ @('mata_pelajaran_id')) -eq $kd) })
      if (-not $pb) { $x.sebab = 'mapel ini sudah berubah di Dapodik, tarik lagi datanya' }
      elseif (-not $anggota.Count) { $x.sebab = 'anggota rombel tidak terbaca' }
      elseif ($milik.Count -gt 1) { $x.sebab = 'ada lebih dari satu mata evaluasi untuk mapel ini di Dapodik' }
      if ($x.sebab) { $x.lewat = $adaNilai.Count; Write-Catatan ('  {0}: DILEWATI, {1}' -f $x.nama, $x.sebab); continue }
      $lama = @{}
      if ($milik.Count) { $x.evaluasi = Get-Nilai $milik[0] @('id_evaluasi'); $lama = Get-NilaiDapodik $Token $smt $x.evaluasi }
      else {
        $x.evaluasi = [Guid]::NewGuid().ToString(); $nama = Get-Nilai $pb @('mata_pelajaran_id_str', 'nama_mata_pelajaran')
        if (-not $nama) { $nama = $x.nama }; if ($nama.Length -gt 50) { $nama = $nama.Substring(0, 50) }
        $urut = 0; foreach ($e in $matev.Values) { if ((Get-Nilai $e @('rombongan_belajar_id')) -eq $rbId) { $u = Get-Angka $e 'no_urut'; if ($null -ne $u -and $u -gt $urut) { $urut = [int]$u } } }
        foreach ($e in $rencana) { if ($e.buat -and $e.buat.rombongan_belajar_id -eq $rbId -and $e.buat.no_urut -gt $urut) { $urut = $e.buat.no_urut } }
        $x.buat = [ordered]@{ id_evaluasi = $x.evaluasi; nm_mata_evaluasi = $nama; a_dari_template = 1; no_urut = $urut + 1; kkm_kognitif = $kkm; kkm_psikomotorik = $kkm
          rombongan_belajar_id = $rbId; mata_pelajaran_id = $kd; pembelajaran_id = $pbId }
      }
      $tanpa = @()
      foreach ($s in $adaNilai) {
        $v = [decimal]@($s.n)[$i]; $pd = $null; $n = Get-Nilai $s @('nisn')
        $calon = if ($n) { $perNisn[$n] } else { $perNama[((Get-Nilai $s @('nama')) -replace '\s+', ' ').ToLowerInvariant() + '|' + (Get-Nilai $s @('tgl'))] }
        if ($calon -and $calon.Count -eq 1) { $pd = @($calon.Keys)[0] }
        $ag = if ($pd) { $anggota[$pd] } else { '' }
        if (-not $ag) { $x.lewat++; $tanpa += (Get-Nilai $s @('nama')); continue }
        $l = $lama[$ag]
        if ($l) {
          if ((Get-Angka $l 'nilai_kognitif_angka') -eq $v -and (Get-Angka $l 'nilai_psim_angka') -eq $v) { $x.sama++; continue }
          # nilai yang dibekukan di Dapodik tidak diganti
          if ((Get-Angka $l 'a_beku') -eq 1) { $x.lewat++; $tanpa += ((Get-Nilai $s @('nama')) + ' (nilai dibekukan)'); continue }
          $x.ubah++; $nid = Get-Nilai $l @('nilai_id'); $ke = Get-Angka $l 'rapor_ke'
        } else { $x.baru++; $nid = [Guid]::NewGuid().ToString(); $ke = 0 }
        if ($null -eq $ke) { $ke = 0 }   # 0 = sama dengan nilai yang diisi lewat aplikasi Dapodik
        $x.tulis += ,@{ id = $nid; anggota = $ag; v = $v; ke = $ke; lama = [bool]$l }
      }
      $jumlah.baru += $x.baru; $jumlah.ubah += $x.ubah
      Write-Host ('  {0}: {1} baru, {2} diganti, {3} sudah sama, {4} dilewati{5}' -f $x.nama, $x.baru, $x.ubah, $x.sama, $x.lewat, $(if ($x.buat -and $x.tulis.Count) { ' (mata evaluasi dibuat)' } else { '' }))
      if ($tanpa.Count) { Write-Host ('    Dilewati (tidak ada di rombel ini di Dapodik, kecuali disebut lain): ' + ($tanpa -join ', ')); $script:CATATAN += ('{0}: dilewati karena tidak ada di rombel ini di Dapodik, kecuali disebut lain: {1}' -f $x.nama, ($tanpa -join ', ')) }
    }
    Write-Host ''

    $total = $jumlah.baru + $jumlah.ubah
    if ($total) {
      $pengubah = Get-Pengubah $Token $smt $matev.Values
      if ($jumlah.ubah) { Write-Host ('PERHATIAN: {0} nilai yang sudah ada di Dapodik akan DIGANTI.' -f $jumlah.ubah) }
      if ($script:JD) {
        Set-Jendela @{ mode = 'tanya'; teks = ('{0} nilai siap ditulis ke Dapodik. Nilai akhir diisikan sama ke Pengetahuan dan Keterampilan.' -f $total); tabel = (Get-TabelNilai $rencana); catatan = ($script:CATATAN -join "`n")
          awas = $(if ($jumlah.ubah) { '{0} nilai yang sudah ada di Dapodik akan diganti.' -f $jumlah.ubah } else { '' }); ya = ('Kirim {0} nilai' -f $total); tidak = 'Batal' }
        $setuju = (Wait-Jendela) -ceq 'ya'
      } else { $setuju = "$(Read-Host ('Ketik KIRIM untuk menulis {0} nilai ke Dapodik, atau Enter untuk membatalkan' -f $total))".Trim() -ceq 'KIRIM' }
      if (-not $setuju) {
        $lapor.batal = $true; & $kirimLapor
        Write-Host 'DIBATALKAN. Tidak ada yang diubah di Dapodik.'
        Set-Jendela @{ mode = 'selesai'; teks = 'Dibatalkan. Tidak ada yang diubah di Dapodik.'; batas = (Get-Date).AddSeconds(5) }
        return $true
      }
    } else { Write-Host 'Tidak ada nilai baru untuk ditulis.' }

    $henti = ''; $sudah = 0
    foreach ($x in $rencana) {
      if (-not $x.tulis.Count) { continue }
      $rencanaBaru = $x.baru; $rencanaUbah = $x.ubah; $x.baru = 0; $x.ubah = 0
      if ($henti) { $x.gagal = $rencanaBaru + $rencanaUbah; continue }
      Write-Host ('Mengirim {0}...' -f $x.nama)
      $kini = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss', [System.Globalization.CultureInfo]::InvariantCulture)
      # last_sync lama: ditandai belum tersinkron, supaya ikut terkirim saat operator menekan Sinkronisasi
      $jejak = [ordered]@{ create_date = $kini; last_update = $kini; soft_delete = 0; last_sync = '1901-01-01 00:00:00'; updater_id = $pengubah }
      $galat = ''
      if ($x.buat) {
        foreach ($k in $jejak.Keys) { $x.buat[$k] = $jejak[$k] }
        $galat = Send-KeDapodik $Token 'postMatevRapor?' $smt $x.buat
      }
      if (-not $galat) {
        $beruntun = 0
        foreach ($t in $x.tulis) {
          Set-Jendela @{ teks = ('Mengirim {0}...' -f $x.nama); persen = [int](100 * $sudah / $total) }; $sudah++
          $b = [ordered]@{ nilai_id = $t.id; id_evaluasi = $x.evaluasi; anggota_rombel_id = $t.anggota; nilai_kognitif_angka = $t.v; nilai_psim_angka = $t.v; a_beku = 0; rapor_ke = $t.ke }
          foreach ($k in $jejak.Keys) { if ($k -ne 'create_date' -or -not $t.lama) { $b[$k] = $jejak[$k] } }
          $g = Send-KeDapodik $Token 'postNilai?table=rapor&' $smt $b
          if ($g) { if (-not $galat) { $galat = $g }; $beruntun++; if ($beruntun -ge 3) { break } } else { $beruntun = 0 }
        }
      }
      # bukti: dibaca ulang dari Dapodik
      $isi = @{}; $terbaca = $true
      try { $isi = Get-NilaiDapodik $Token $smt $x.evaluasi } catch { $terbaca = $false; if (-not $galat) { $galat = 'hasil tidak bisa dibaca ulang: ' + $_.Exception.Message } }
      $separuh = 0
      foreach ($t in $x.tulis) {
        $l = $isi[$t.anggota]
        $kog = $l -and (Get-Angka $l 'nilai_kognitif_angka') -eq $t.v; $psi = $l -and (Get-Angka $l 'nilai_psim_angka') -eq $t.v
        if ($kog -and $psi) { if ($t.lama) { $x.ubah++ } else { $x.baru++ } } else { $x.gagal++; if ($kog) { $separuh++ } }
      }
      if ($separuh) { $galat = ('{0} nilai hanya tersimpan di Pengetahuan, Keterampilan tidak. ' -f $separuh) + $galat }
      if ($x.gagal) {
        if (-not $galat) { $galat = 'nilai tidak ditemukan saat dibaca ulang' }
        $henti = $x.nama + ': ' + $galat
        Write-Host ('  {0} tersimpan, {1} GAGAL. {2}' -f ($x.baru + $x.ubah), $x.gagal, $galat)
      } else { Write-Host ('  {0} nilai tersimpan dan sudah dibaca ulang.' -f ($x.baru + $x.ubah)) }
    }
    if ($henti) { $lapor.pesan = $henti }
    $lapor.mapel = @($rencana | ForEach-Object { [ordered]@{ kode = $_.kode; baru = $_.baru; ubah = $_.ubah; sama = $_.sama; gagal = $_.gagal; lewat = $_.lewat } })
    try { & $kirimLapor } catch { Write-Catatan ('Perhatian: hasil tidak terkirim ke TH.E-Course. ' + $_.Exception.Message) }
    $h = @{ baru = 0; ubah = 0; sama = 0; gagal = 0; lewat = 0 }
    foreach ($x in $rencana) { foreach ($k in @($h.Keys)) { $h[$k] += $x[$k] } }
    Write-Host ''
    Write-Host ('Ringkasan: {0} baru, {1} diganti, {2} sudah sama, {3} dilewati, {4} gagal.' -f $h.baru, $h.ubah, $h.sama, $h.lewat, $h.gagal)
    $akhir = if ($henti) { 'Pengiriman berhenti. ' + $henti + '. Aman diulang: nilai yang sudah tersimpan tidak dobel.' } elseif (-not $total) { 'Tidak ada nilai baru untuk ditulis. Dapodik sudah sesuai.' }
      else { '{0} nilai tersimpan dan sudah dibaca ulang dari Dapodik. Periksa di menu Nilai, lalu lakukan Sinkronisasi seperti biasa.' -f ($h.baru + $h.ubah) }
    Set-Jendela @{ mode = 'selesai'; nada = $(if ($henti) { 'buruk' } else { 'baik' }); teks = $akhir; tabel = (Get-TabelNilai $rencana); catatan = ($script:CATATAN -join "`n") }
    if ($henti) { Write-Host 'Pengiriman dihentikan di mapel yang gagal. Aman diulang: nilai yang sudah tersimpan tidak dobel.'; return $false }
    Write-Host 'NILAI SELESAI. Periksa di Dapodik menu Nilai, lalu lakukan Sinkronisasi seperti biasa.'
    return $true
  } catch {
    if (-not $lapor.pesan) { $lapor.pesan = 'Berhenti: ' + $_.Exception.Message; try { & $kirimLapor } catch { } }
    throw
  }
}

# Pemeriksaan layanan nilai (baca saja). Yang dicetak hanya jumlah baris, nama isian, dan pesan Dapodik.
function Show-CekNilai([string]$Token) {
  $coba = {
    param([string]$Fungsi, [string]$Tambahan)
    Write-Host ('{0} {1}' -f $Fungsi, $Tambahan)
    try {
      $b = Get-DataDapodik $Token $Fungsi 'baris' $Tambahan $true
      Write-Host ('  {0} baris. Isian: {1}' -f $b.Count, $(if ($b.Count) { @($b[0].PSObject.Properties.Name) -join ', ' } else { '-' }))
      return ,$b
    } catch { Write-Host ('  ' + $_.Exception.Message); return ,@() }
  }
  $rb = & $coba 'getRombonganBelajar' ''
  $smt = ''; foreach ($r in $rb) { $x = Get-Nilai $r @('semester_id'); if ([string]::CompareOrdinal($x, $smt) -gt 0) { $smt = $x } }
  $q = '&semester_id=' + $smt; $m = @()
  foreach ($t in '', ($q), ($q + '&a_dari_template=1'), ($q + '&a_dari_template=0')) { $h = & $coba 'getMatevNilai' $t; if (-not $m.Count) { $m = $h } }
  $sebaran = { param($Baris, [string[]]$Nama) foreach ($k in $Nama) { Write-Host ('  {0}: {1}' -f $k, (@($Baris | ForEach-Object { $v = Get-Nilai $_ @($k); if ($v) { $v } else { '(kosong)' } } | Group-Object | Select-Object -First 20 | ForEach-Object { '{0} x{1}' -f $_.Name, $_.Count }) -join '; ')) } }
  & $sebaran $m @('nm_mata_evaluasi', 'a_dari_template', 'no_urut', 'kkm_kognitif', 'kkm_psikomotorik', 'soft_delete', 'last_sync')
  foreach ($x in $m) { if (-not (Get-Angka $x 'kkm_kognitif') -or -not (Get-Angka $x 'kkm_psikomotorik')) { Write-Host ('  KKM masih 0: ' + (Get-Nilai $x @('nm_mata_evaluasi'))) } }
  $nama = @{}; foreach ($r in $rb) { $nama[(Get-Nilai $r @('rombongan_belajar_id'))] = Get-Nilai $r @('nama') }
  foreach ($x in ($m | Group-Object { $nama[(Get-Nilai $_ @('rombongan_belajar_id'))] })) { Write-Host ('  {0}: {1} mata evaluasi' -f $x.Name, $x.Count) }
  if ($m.Count) {
    $e = '&id_evaluasi=' + (Get-Nilai $m[0] @('id_evaluasi'))
    foreach ($t in ($q + '&table=rapor' + $e), ($q + '&table=rapor&id_evaluasi=' + [Guid]::NewGuid().ToString())) {
      $n = & $coba 'getNilai' $t
      if ($n.Count) {
        foreach ($k in 'nilai_kognitif_angka', 'nilai_kognitif_huruf', 'ket_kognitif', 'nilai_psim_angka', 'nilai_psim_huruf', 'ket_psim', 'nilai_afektif_angka') { Write-Host ('  {0}: {1} terisi' -f $k, @($n | Where-Object { Get-Nilai $_ @($k) }).Count) }
        & $sebaran $n @('a_beku', 'rapor_ke', 'soft_delete', 'last_sync')
      }
    }
  }
  # tiap mata evaluasi: anggota rombel, nilai terisi, dan apakah Pengetahuan = Keterampilan
  $anggota = @{}; $mapel = @{}
  foreach ($r in $rb) {
    $i = Get-Nilai $r @('rombongan_belajar_id'); $anggota[$i] = @{}
    if ($r.PSObject.Properties['anggota_rombel']) { foreach ($x in @($r.anggota_rombel)) { if ($x) { $anggota[$i][(Get-Nilai $x @('anggota_rombel_id'))] = $true } } }
    if ($r.PSObject.Properties['pembelajaran']) { foreach ($x in @($r.pembelajaran)) { if ($x) { $mapel[(Get-Nilai $x @('pembelajaran_id'))] = @($nama[$i], (Get-Nilai $x @('mata_pelajaran_id_str', 'nama_mata_pelajaran'))) } } }
  }
  Write-Host 'Isi nilai per mata evaluasi:'
  foreach ($x in ($m | Sort-Object { $nama[(Get-Nilai $_ @('rombongan_belajar_id'))] }, { Get-Angka $_ 'no_urut' })) {
    $i = Get-Nilai $x @('rombongan_belajar_id'); $mapel.Remove((Get-Nilai $x @('pembelajaran_id')))
    try {
      $n = @(Get-DataDapodik $Token 'getNilai' 'nilai' ($q + '&table=rapor&id_evaluasi=' + (Get-Nilai $x @('id_evaluasi'))) $true | ForEach-Object { $_ })
      $angka = @($n | ForEach-Object { Get-Angka $_ 'nilai_kognitif_angka' } | Where-Object { $null -ne $_ } | Sort-Object)
      Write-Host ('  {0} | {1} | KKM {2}/{3} | anggota {4} | nilai {5} | P=K {6} | bukan anggota {7} | ganda {8} | rentang {9}' -f $nama[$i], (Get-Nilai $x @('nm_mata_evaluasi')), (Get-Angka $x 'kkm_kognitif'), (Get-Angka $x 'kkm_psikomotorik'), $anggota[$i].Count, $n.Count,
        @($n | Where-Object { $v = Get-Angka $_ 'nilai_kognitif_angka'; $null -ne $v -and $v -eq (Get-Angka $_ 'nilai_psim_angka') }).Count, @($n | Where-Object { -not $anggota[$i].ContainsKey((Get-Nilai $_ @('anggota_rombel_id'))) }).Count,
        ($n.Count - @($n | ForEach-Object { Get-Nilai $_ @('anggota_rombel_id') } | Sort-Object -Unique).Count), $(if ($angka.Count) { '{0}-{1}' -f $angka[0], $angka[-1] } else { '-' }))
    } catch { Write-Host ('  {0} | {1} | {2}' -f $nama[$i], (Get-Nilai $x @('nm_mata_evaluasi')), $_.Exception.Message) }
  }
  Write-Host 'Mapel yang belum punya mata evaluasi:'
  foreach ($x in ($mapel.Values | Group-Object { $_[0] } | Sort-Object Name)) { Write-Host ('  {0}: {1}' -f $x.Name, (@($x.Group | ForEach-Object { $_[1] }) -join '; ')) }
  $p = & $coba 'getPengguna' $q
  Write-Host ('  peran: ' + (@($p | ForEach-Object { Get-Nilai $_ @('peran_id_str') } | Group-Object | ForEach-Object { '{0} x{1}' -f $_.Name, $_.Count }) -join '; '))
}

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
  if ($script:JD) { [void](Wait-Jendela); return }
  if (-not $DariWeb) { return }
  if ($Berhasil) { Start-Sleep -Seconds 4 } else { [void](Read-Host 'Tekan Enter untuk menutup') }
}

$satu = $null
try {
  if ($DariWeb) {
    $baru = $false
    # server tiruan (tes) memakai penjaga sendiri, supaya tidak terkunci oleh alat asli yang sedang terbuka
    $satu = New-Object System.Threading.Mutex($true, ('Local\TheCourseDapodik' + $(if (([Uri]$Server).IsLoopback) { ([Uri]$Server).Port })), [ref]$baru)
    if (-not $baru) {
      Write-Host 'Tarikan lain masih berjalan.'
      if ($Jendela) { [void](New-Object -ComObject WScript.Shell).Popup('Jendela alat Dapodik masih terbuka. Selesaikan atau tutup dulu jendela itu.', 8, 'TH.E-Course - Dapodik', 4144) } else { Start-Sleep -Seconds 2 }
      exit 1
    }
  }
  if ($Jendela -and -not $Otomatis -and -not $Cek) { Open-Jendela }
  $token = Get-TokenDapodik
  if ($Cek) { Show-CekNilai $token; exit 0 }
  $kunci = Get-KunciKirim
  if ($Terpasang) {
    $ada = [bool]$kunci; $token = $null; $kunci = $null
    Set-Jendela @{ mode = 'selesai'; nada = 'baik'; teks = 'Alat Dapodik terpasang. Tombol "Tarik dari Dapodik" dan "Kirim nilai" di web sudah bisa dipakai di komputer ini.'
      catatan = $(if ($ada) { '' } else { 'Kunci pengiriman belum diisi, jadi tarikan hanya membuat berkas Excel dan nilai belum bisa dikirim.' }) }
    Wait-Baca $true
    exit 0
  }
  # tombol web yang sama dipakai untuk tarikan dan kirim nilai: nilai didahulukan bila admin baru saja menyiapkannya
  if ($kunci -and ($Nilai -or $DariWeb)) {
    $paket = $null
    try { $paket = Invoke-Course 'waDapodikNilaiAmbil' ('["' + $kunci + '"]') } catch { if ($Nilai) { throw } }
    if ($paket -and (Get-Nilai $paket @('ada')) -eq 'True') {
      $beres = Invoke-KirimNilai $token $kunci $paket
      $token = $null; $kunci = $null
      if ($script:JD) { [void](Wait-Jendela) } elseif ($DariWeb) { [void](Read-Host 'Tekan Enter untuk menutup') }
      if ($beres) { exit 0 } else { exit 1 }
    }
  }
  if ($Nilai) { Stop-Pesan 'Belum ada nilai yang disiapkan. Di web TH.E-Course buka Mapel vs Dapodik, pilih rombel, lalu tekan Kirim nilai.' }
  Write-Host 'Mengambil data peserta didik dari Dapodik...'
  if ($script:JD) { $script:JD.judul = 'Tarik data dari Dapodik'; $script:JD.sub = 'Dapodik hanya dibaca, tidak diubah' }
  Set-Jendela @{ teks = 'Mengambil data peserta didik...' }
  $baris = Get-DataDapodik $token
  # mapel hanya untuk pengiriman langsung; bila gagal, data siswa tetap dikirim
  $mapel = $null; $galatMapel = ''
  if ($kunci) {
    Write-Host 'Mengambil mapel per rombel dari Dapodik...'
    Set-Jendela @{ teks = 'Mengambil mapel per rombel...' }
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
    Set-Jendela @{ teks = 'Mengirim ke TH.E-Course...' }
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
  foreach ($x in $kosong.Keys) { if ($kosong[$x]) { Write-Catatan ('Perhatian: {0} peserta didik tanpa {1}.' -f $kosong[$x], $x) } }
  $dobel = @($nisn.Keys | Where-Object { $nisn[$_] -gt 1 }).Count
  if ($dobel) { Write-Catatan ('Perhatian: {0} NISN dipakai lebih dari satu peserta didik.' -f $dobel) }
  if ($ganda) { Write-Catatan ('Perhatian: {0} baris berulang untuk peserta didik yang sama dilewati (rombel pertama yang dipakai).' -f $ganda) }
  if ($tanpaNama) { Write-Catatan ('Perhatian: {0} baris tanpa nama dilewati.' -f $tanpaNama) }
  if ($tanpa.Count) { Write-Host ('Tidak disediakan Web Service, jadi tidak disertakan: ' + ($tanpa -join ', ') + '.') }
  if ($mapel) { Write-Host ('Mapel di Dapodik: {0} mapel di {1} rombel.' -f $mapel.mapel, $mapel.rombel) }
  if ($galatMapel) { Write-Catatan ('Perhatian: daftar mapel tidak ikut terkirim. ' + $galatMapel) }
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
  Set-Jendela @{ mode = 'selesai'; nada = 'baik'; catatan = ($script:CATATAN -join "`n"); batas = $(if ($berkas -or $script:CATATAN.Count) { $null } else { (Get-Date).AddSeconds(6) })
    teks = $(if ($berkas) { 'Berkas Excel dibuat: ' + $berkas + '. Isinya NIK dan data pribadi, hapus setelah dipakai.' } else { '{0} peserta didik dari {1} rombel terkirim. Data Induk belum berubah sampai Anda menekan Terapkan di web.' -f $jumlah, $perRombel.Count }) }
  Wait-Baca (-not $berkas)
  exit 0
} catch {
  Write-Host ('GAGAL: ' + $_.Exception.Message)
  Write-Log ('GAGAL: ' + $_.Exception.Message)
  if ($Jendela -and -not $script:JD) { [void](New-Object -ComObject WScript.Shell).Popup($_.Exception.Message, 0, 'TH.E-Course - Dapodik', 4144) }
  Set-Jendela @{ mode = 'selesai'; nada = 'buruk'; teks = $(if ($Terpasang) { 'Alat sudah terpasang, tetapi belum siap dipakai. ' } else { 'Gagal. ' }) + $_.Exception.Message; catatan = ($script:CATATAN -join "`n") }
  Wait-Baca $false
  exit 1
}
