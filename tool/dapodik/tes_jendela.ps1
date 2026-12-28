# Dipakai tes_tarik.js: menekan tombol di jendela alat (-Jendela) lewat UI Automation, seperti operator.
# -Langkah: Ya | Tidak | Silang | Isi:<teks>, dipisah koma. Sebelum tiap langkah, isi jendela dicetak.
param([int]$Proses, [string]$Langkah, [string]$Foto)
$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [Text.Encoding]::UTF8
Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes, System.Drawing, System.Windows.Forms
$A = [System.Windows.Automation.AutomationElement]; $semua = [System.Windows.Automation.Condition]::TrueCondition
$no = 0
foreach ($l in $Langkah -split ',') {
  $no++; $habis = (Get-Date).AddSeconds(40); $w = $null; $t = $null
  while (-not $t) {
    if ((Get-Date) -gt $habis) { Write-Output ('HABIS WAKTU menunggu ' + $l); exit 1 }
    Start-Sleep -Milliseconds 150
    $w = $A::RootElement.FindFirst('Children', (New-Object System.Windows.Automation.PropertyCondition $A::ProcessIdProperty, $Proses))
    if (-not $w) { continue }
    $t = $w.FindFirst('Descendants', (New-Object System.Windows.Automation.PropertyCondition $A::AutomationIdProperty, 'Tidak'))
    if ($t -and $t.Current.IsOffscreen) { $t = $null }
  }
  Start-Sleep -Milliseconds 300
  Write-Output ('[' + $no + '] ' + (@($w.FindAll('Descendants', $semua) | Where-Object { $_.Current.Name } | ForEach-Object { $_.Current.Name }) -join ' | '))
  if ($Foto) {
    $r = $w.Current.BoundingRectangle; $b = New-Object Drawing.Bitmap ([int]$r.Width), ([int]$r.Height); $g = [Drawing.Graphics]::FromImage($b)
    $g.CopyFromScreen([int]$r.X, [int]$r.Y, 0, 0, $b.Size); $b.Save(('{0}-{1}.png' -f $Foto, $no)); $g.Dispose(); $b.Dispose()
  }
  if ($l -eq 'Silang') { $w.GetCurrentPattern([System.Windows.Automation.WindowPattern]::Pattern).Close() }
  else {
    $id = $l
    if ($l -like 'Isi:*') {
      $w.FindFirst('Descendants', (New-Object System.Windows.Automation.PropertyCondition $A::AutomationIdProperty, 'Rahasia')).GetCurrentPattern([System.Windows.Automation.ValuePattern]::Pattern).SetValue($l.Substring(4)); $id = 'Ya'
    }
    $w.FindFirst('Descendants', (New-Object System.Windows.Automation.PropertyCondition $A::AutomationIdProperty, $id)).GetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern).Invoke()
  }
  Start-Sleep -Milliseconds 300
}
