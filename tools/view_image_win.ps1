# Native Windows UI viewer (WPF) for TokenVector.Vision.
# Models the Windows Photos look (dark chrome, fit/zoom/pan, channel/compare/boxes).
# Rendering pipeline is delegated to tools\view_image.ps1 (pure TKV or Windows WIC, no fallback);
# this script only provides the desktop window. No .cs/.py files are added.
# Run: powershell -NoProfile -ExecutionPolicy Bypass -File tools\view_image_win.ps1 -Path <image>

$ErrorActionPreference = 'Stop'

# ---------- arg parsing ----------
$argsList = $args
$Path = ''
$OutDir = 'dist\preview'
$Channel = 'all'
$Width = 0
$Height = 0
$Compare = ''
$Boxes = ''
$i = 0
while ($i -lt $argsList.Count) {
    $a = [string]$argsList[$i]
    $name = ''; $val = $null
    if ($a -match '^(--|-)([A-Za-z]+)=(.*)$') { $name = $matches[2]; $val = $matches[3] }
    elseif ($a -match '^(--|-)([A-Za-z]+)$') { $name = $matches[2] }
    if ($name -ne '') {
        $switches = @('open')
        if ($switches -contains $name.ToLower() -and $val -eq $null) { $val = $true }
        elseif ($val -eq $null) { $i++; if ($i -ge $argsList.Count) { throw "missing value for $a" }; $val = $argsList[$i] }
        switch ($name.ToLower()) {
            'path' { $Path = [string]$val }
            'outdir' { $OutDir = [string]$val }
            'channel' { $Channel = [string]$val }
            'width' { $Width = [int]$val }
            'height' { $Height = [int]$val }
            'compare' { $Compare = [string]$val }
            'boxes' { $Boxes = [string]$val }
        }
    } else {
        if ([string]::IsNullOrEmpty($Path)) { $Path = $a } else { throw "unknown arg $a" }
    }
    $i++
}

$root = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
if (-not [System.IO.Path]::IsPathRooted($OutDir)) { $OutDir = Join-Path $root $OutDir }
if (-not (Test-Path -LiteralPath $OutDir)) { New-Item -ItemType Directory -Path $OutDir -Force | Out-Null }

if ([string]::IsNullOrEmpty($Path)) {
    $default = Join-Path $env:USERPROFILE 'Pictures\Hinh soi nhieu mau-test TokenVector.Vision.jpg'
    if (Test-Path -LiteralPath $default) { $Path = $default }
    else { $Path = Join-Path $root 'preview_real_640.png' }
}
if (-not (Test-Path -LiteralPath $Path)) {
    $cand = Join-Path $root $Path
    if (Test-Path -LiteralPath $cand) { $Path = $cand } else { throw "input not found: $Path" }
}
$Path = (Resolve-Path -LiteralPath $Path).Path

Add-Type -AssemblyName PresentationCore, PresentationFramework, WindowsBase

# ---------- render via the pipeline ----------
function Invoke-Render {
    param([string]$InPath, [string]$Chan, [int]$W, [int]$H, [string]$Cmp, [string]$Bxs)
    $viewer = Join-Path $root 'tools\view_image.ps1'
    $argList = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $viewer,
                 '-Path', $InPath, '-OutDir', $OutDir, '-Channel', $Chan)
    if ($W -gt 0 -and $H -gt 0) { $argList += @('-Width', "$W", '-Height', "$H") }
    if ($Cmp) { $argList += @('-Compare', $Cmp) }
    if ($Bxs) { $argList += @('-Boxes', $Bxs) }
    $quoted = ($argList | ForEach-Object { '"' + ($_ -replace '"', '\"') + '"' }) -join ' '
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = 'powershell.exe'
    $psi.Arguments = $quoted
    $psi.UseShellExecute = $false
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.CreateNoWindow = $true
    $p = [System.Diagnostics.Process]::Start($psi)
    $out = $p.StandardOutput.ReadToEnd()
    $err = $p.StandardError.ReadToEnd()
    $p.WaitForExit()
    return @{ Exit = $p.ExitCode; Out = $out; Err = $err }
}

function Load-ImageFile {
    param([string]$File)
    $bytes = [System.IO.File]::ReadAllBytes($File)
    $ms = New-Object System.IO.MemoryStream
    $ms.Write($bytes, 0, $bytes.Length)
    $ms.Position = 0
    $bi = New-Object System.Windows.Media.Imaging.BitmapImage
    $bi.BeginInit()
    $bi.CacheOption = [System.Windows.Media.Imaging.BitmapCacheOption]::OnLoad
    $bi.StreamSource = $ms
    $bi.EndInit()
    $bi.Freeze()
    return $bi
}

# ---------- WPF window ----------
[xml]$xaml = @"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="TokenVector Photo" Height="760" Width="1120"
        Background="#1F1F1F" WindowStartupLocation="CenterScreen"
        SnapsToDevicePixels="True" UseLayoutRounding="True">
  <DockPanel>
    <ToolBar DockPanel.Dock="Top" Background="#2D2D2D">
      <Button x:Name="BtnOpen" Content="Open" Margin="4" Padding="10,2"/>
      <Separator/>
      <Button x:Name="BtnFit" Content="Fit" Margin="4" Padding="10,2"/>
      <Button x:Name="BtnActual" Content="1:1" Margin="4" Padding="10,2"/>
      <Button x:Name="BtnZoomIn" Content="+" Margin="4" Padding="10,2"/>
      <Button x:Name="BtnZoomOut" Content="-" Margin="4" Padding="10,2"/>
      <Separator/>
      <TextBlock Text="Channel:" VerticalAlignment="Center" Foreground="#DDD" Margin="6,0,2,0"/>
      <ComboBox x:Name="CmbChannel" Width="72" Margin="2,4">
        <ComboBoxItem Content="all" IsSelected="True"/>
        <ComboBoxItem Content="R"/>
        <ComboBoxItem Content="G"/>
        <ComboBoxItem Content="B"/>
      </ComboBox>
      <Separator/>
      <Button x:Name="BtnCompare" Content="Compare..." Margin="4" Padding="8,2"/>
      <Button x:Name="BtnBoxes" Content="Boxes..." Margin="4" Padding="8,2"/>
    </ToolBar>
    <StatusBar DockPanel.Dock="Bottom" Background="#2D2D2D">
      <StatusBarItem><TextBlock x:Name="StatusLeft" Foreground="#DDD" Text="Ready"/></StatusBarItem>
      <StatusBarItem HorizontalAlignment="Right">
        <TextBlock x:Name="StatusRight" Foreground="#AAA" Text=""/>
      </StatusBarItem>
    </StatusBar>
    <Grid x:Name="Viewport" Background="#1F1F1F" ClipToBounds="True">
      <Grid x:Name="ImageHost" HorizontalAlignment="Center" VerticalAlignment="Center">
        <Image x:Name="Img" Stretch="None" RenderOptions.BitmapScalingMode="HighQuality"
               RenderTransformOrigin="0.5,0.5">
          <Image.RenderTransform>
            <TransformGroup>
              <ScaleTransform x:Name="Scale" ScaleX="1" ScaleY="1"/>
              <TranslateTransform x:Name="Pan" X="0" Y="0"/>
            </TransformGroup>
          </Image.RenderTransform>
        </Image>
      </Grid>
    </Grid>
  </DockPanel>
</Window>
"@

$reader = New-Object System.Xml.XmlNodeReader $xaml
$window = [System.Windows.Markup.XamlReader]::Load($reader)

$btnOpen    = $window.FindName('BtnOpen')
$btnFit     = $window.FindName('BtnFit')
$btnActual  = $window.FindName('BtnActual')
$btnZoomIn  = $window.FindName('BtnZoomIn')
$btnZoomOut = $window.FindName('BtnZoomOut')
$cmbChannel = $window.FindName('CmbChannel')
$btnCompare = $window.FindName('BtnCompare')
$btnBoxes   = $window.FindName('BtnBoxes')
$img        = $window.FindName('Img')
$viewport   = $window.FindName('Viewport')
$imageHost  = $window.FindName('ImageHost')
$statusL    = $window.FindName('StatusLeft')
$statusR    = $window.FindName('StatusRight')
$scale      = $window.FindName('Scale')
$pan        = $window.FindName('Pan')

# ---------- state ----------
$script:curPath    = $Path
$script:curCompare = $Compare
$script:curBoxes   = $Boxes
$script:curChannel = $Channel
$script:curW       = $Width
$script:curH       = $Height
$script:imgW       = 0
$script:imgH       = 0
$script:zoom       = 1.0
$script:panX       = 0.0
$script:panY       = 0.0
$script:backend    = ''
$script:ready      = $false
$script:fitMode    = $true
$script:fitting    = $false

function Apply-Transform {
    $scale.ScaleX = $script:zoom
    $scale.ScaleY = $script:zoom
    $pan.X = $script:panX
    $pan.Y = $script:panY
    $statusR.Text = ('{0:N0}%' -f ($script:zoom * 100))
}

function Fit-Image {
    if ($script:fitting) { return }
    $script:fitting = $true
    try {
        $vw = $viewport.ActualWidth
        $vh = $viewport.ActualHeight
        if ($vw -le 1 -or $vh -le 1) { $vw = $window.ActualWidth - 30; $vh = $window.ActualHeight - 110 }
        if ($vw -le 1 -or $vh -le 1 -or $script:imgW -le 0 -or $script:imgH -le 0) { return }
        $z = [Math]::Min($vw / $script:imgW, $vh / $script:imgH)
        if ($z -le 0) { $z = 1.0 }
        $script:zoom = $z
        $script:panX = 0.0
        $script:panY = 0.0
        $script:fitMode = $true
        Apply-Transform
    } finally {
        $script:fitting = $false
    }
}

function Refresh-View {
    $r = Invoke-Render -InPath $script:curPath -Chan $script:curChannel -W $script:curW -H $script:curH -Cmp $script:curCompare -Bxs $script:curBoxes
    if ($r.Exit -ne 0 -and $r.Exit -ne 5) {
        [System.Windows.MessageBox]::Show("Render failed (exit $($r.Exit))`n`n$($r.Err)$($r.Out)") | Out-Null
        return $false
    }
    $script:backend = ''
    foreach ($line in ($r.Out -split "`r?`n")) {
        if ($line -match '^backend=(.+)$') { $script:backend = $matches[1].Trim() }
    }
    $png = Join-Path $OutDir 'preview.png'
    if ($script:curCompare) {
        $cmp = Join-Path $OutDir 'preview_compare.png'
        if (Test-Path -LiteralPath $cmp) { $png = $cmp }
    }
    if (-not (Test-Path -LiteralPath $png)) {
        [System.Windows.MessageBox]::Show("Render produced no preview PNG:`n$png") | Out-Null
        return $false
    }
    $bmp = Load-ImageFile -File $png
    $script:imgW = $bmp.PixelWidth
    $script:imgH = $bmp.PixelHeight
    $img.Source = $bmp
    $name = [System.IO.Path]::GetFileName($script:curPath)
    $statusL.Text = "$name  |  backend: $($script:backend)  |  $($script:imgW)x$($script:imgH)  |  $($script:curChannel)"
    return $true
}

function Write-Ready {
    $info = [ordered]@{
        pid     = $PID
        title   = $window.Title
        input   = $script:curPath
        backend = $script:backend
        width   = $script:imgW
        height  = $script:imgH
        channel = $script:curChannel
        zoom    = [Math]::Round($script:zoom, 4)
        png     = (Join-Path $OutDir 'preview.png')
    }
    $json = $info | ConvertTo-Json -Compress
    [System.IO.File]::WriteAllText((Join-Path $OutDir 'viewer_ready.json'), $json, (New-Object System.Text.UTF8Encoding($false)))
}

# ---------- initial load ----------
$ok = Refresh-View
if (-not $ok) { throw "initial render failed" }

# ---------- events ----------
$window.Add_Loaded({
    Fit-Image
    $script:ready = $true
    Write-Ready
})

$viewport.Add_SizeChanged({
    if ($script:fitMode -and $script:ready) { Fit-Image }
})

$btnFit.Add_Click({ Fit-Image })
$btnActual.Add_Click({
    $script:zoom = 1.0
    $script:panX = 0.0
    $script:panY = 0.0
    $script:fitMode = $false
    Apply-Transform
})
$btnZoomIn.Add_Click({
    $script:zoom = [Math]::Min($script:zoom * 1.25, 32.0)
    $script:fitMode = $false
    Apply-Transform
})
$btnZoomOut.Add_Click({
    $script:zoom = [Math]::Max($script:zoom / 1.25, 0.02)
    $script:fitMode = $false
    Apply-Transform
})

# wheel zoom (centered on the image)
$viewport.Add_PreviewMouseWheel({
    param($s, $e)
    $factor = if ($e.Delta -gt 0) { 1.15 } else { 1.0 / 1.15 }
    $script:zoom = [Math]::Min([Math]::Max($script:zoom * $factor, 0.02), 32.0)
    $script:fitMode = $false
    Apply-Transform
    $e.Handled = $true
})

# drag to pan
$script:dragging = $false
$script:lastPt = $null
$viewport.Add_MouseLeftButtonDown({
    param($s, $e)
    $script:dragging = $true
    $script:lastPt = $e.GetPosition($viewport)
    $script:fitMode = $false
    $viewport.CaptureMouse() | Out-Null
})
$viewport.Add_MouseMove({
    param($s, $e)
    if ($script:dragging) {
        $pt = $e.GetPosition($viewport)
        $script:panX += ($pt.X - $script:lastPt.X)
        $script:panY += ($pt.Y - $script:lastPt.Y)
        $script:lastPt = $pt
        Apply-Transform
    }
})
$viewport.Add_MouseLeftButtonUp({
    param($s, $e)
    $script:dragging = $false
    $viewport.ReleaseMouseCapture()
})

# channel switch
$cmbChannel.Add_SelectionChanged({
    if (-not $script:ready) { return }
    $sel = $cmbChannel.SelectedItem
    if (-not $sel) { return }
    $newChannel = $sel.Content.ToString()
    if ($newChannel -eq $script:curChannel) { return }
    $script:curChannel = $newChannel
    if (Refresh-View) { Fit-Image }
})

# open file
$btnOpen.Add_Click({
    $dlg = New-Object Microsoft.Win32.OpenFileDialog
    $dlg.Filter = "Images|*.bmp;*.qoi;*.ppm;*.pgm;*.pbm;*.png;*.jpg;*.jpeg;*.jfif;*.gif;*.tif;*.tiff;*.webp;*.avif;*.ico|All files|*.*"
    if ($dlg.ShowDialog()) {
        $script:curPath = $dlg.FileName
        $script:curCompare = ''
        if (Refresh-View) { Fit-Image }
    }
})

# compare
$btnCompare.Add_Click({
    $dlg = New-Object Microsoft.Win32.OpenFileDialog
    $dlg.Filter = "Images|*.bmp;*.qoi;*.ppm;*.png;*.jpg;*.jpeg;*.jfif;*.gif;*.tif;*.tiff;*.webp;*.avif;*.ico|All files|*.*"
    if ($dlg.ShowDialog()) {
        $script:curCompare = $dlg.FileName
        if (Refresh-View) { Fit-Image }
    }
})

# boxes
$btnBoxes.Add_Click({
    $dlg = New-Object Microsoft.Win32.OpenFileDialog
    $dlg.Filter = "Boxes JSON/CSV|*.json;*.csv;*.txt|All files|*.*"
    if ($dlg.ShowDialog()) {
        $script:curBoxes = $dlg.FileName
        if (Refresh-View) { Fit-Image }
    }
})

$window.ShowDialog() | Out-Null
