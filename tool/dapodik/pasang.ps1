# Memasang alat Dapodik untuk pengguna Windows ini (tanpa hak administrator), supaya tombol "Tarik dari Dapodik" di web bisa membukanya.
# - Menyalin tarik_dapodik.ps1 ke folder pengguna dan mendaftarkan tautan thecourse-dapodik: di HKCU.
# - Isi tautan TIDAK diteruskan ke alat: situs mana pun yang memanggilnya hanya bisa memicu tarikan biasa, atau membuka
#   pengiriman nilai yang baru disiapkan admin (tetap menunggu operator menekan tombol Kirim).
# Mencopot: Pasang-Alat-Dapodik.wsf -Copot (token dan kunci ikut dihapus).
# Berkas ini sengaja ASCII saja: Windows PowerShell 5.1 salah membaca UTF-8 tanpa BOM.
param(
  [string]$Folder = (Join-Path $HOME '.thecourse-dapodik'),
  [string]$Registri = 'HKCU:\Software\Classes',
  [switch]$Copot,
  [switch]$Jendela,    # hasil tampil sebagai dialog, bukan teks (dipakai Pasang-Alat-Dapodik.wsf)
  [switch]$TanpaTarik
)
$ErrorActionPreference = 'Stop'
# 4096 = di depan jendela lain
function Show-Kabar([string]$Teks, [int]$Ikon) {
  Write-Host $Teks
  if ($Jendela) { [void](New-Object -ComObject WScript.Shell).Popup($Teks, 0, 'TH.E-Course - Dapodik', 4096 + $Ikon) }
}
$kunci = Join-Path $Registri 'thecourse-dapodik'
$alat = Join-Path $Folder 'tarik_dapodik.ps1'
try {
  if ($Copot) {
    if (Test-Path -LiteralPath $kunci) { Remove-Item -LiteralPath $kunci -Recurse -Force }
    foreach ($n in 'tarik_dapodik.ps1', 'token.txt', 'kunci-kirim.txt', 'log.txt') {
      $b = Join-Path $Folder $n
      if (Test-Path -LiteralPath $b) { Remove-Item -LiteralPath $b -Force }
    }
    Show-Kabar 'Alat Dapodik sudah dicopot dari komputer ini.' 64
    exit 0
  }
  $asal = Join-Path $PSScriptRoot 'tarik_dapodik.ps1'
  if (-not (Test-Path -LiteralPath $asal)) { throw 'tarik_dapodik.ps1 tidak ada. Ekstrak dulu semua isi ZIP ke satu folder, lalu jalankan lagi.' }
  if (-not (Test-Path -LiteralPath $Folder)) { New-Item -ItemType Directory -Path $Folder | Out-Null }
  Copy-Item -LiteralPath $asal -Destination $alat -Force
  Unblock-File -LiteralPath $alat

  $ps = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
  $buka = Join-Path $kunci 'shell\open\command'
  New-Item -Path $buka -Force | Out-Null
  Set-Item -LiteralPath $kunci -Value 'URL:Tarik Dapodik TH.E-Course'
  New-ItemProperty -LiteralPath $kunci -Name 'URL Protocol' -Value '' -Force | Out-Null
  # sengaja tanpa %1. conhost --headless: tidak ada jendela konsol sama sekali, yang tampil hanya jendela alat.
  $conhost = Join-Path $env:SystemRoot 'System32\conhost.exe'
  Set-Item -LiteralPath $buka -Value ('"{0}" --headless "{1}" -NoProfile -ExecutionPolicy Bypass -File "{2}" -DariWeb -Jendela' -f $conhost, $ps, $alat)
  Write-Host 'Alat Dapodik terpasang. Tombol "Tarik dari Dapodik" di web sudah bisa dipakai di komputer ini.'
} catch {
  Show-Kabar ('GAGAL memasang: ' + $_.Exception.Message) 16
  exit 1
}
if ($TanpaTarik) { exit 0 }
if ($Jendela) { & $alat -Jendela -Terpasang; exit $LASTEXITCODE }
Write-Host ''
Write-Host 'Tarikan pertama (sekaligus mengisi token dan kunci):'
& $alat
exit $LASTEXITCODE
