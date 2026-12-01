# TokenVector - native Windows image viewer (WPF, PowerShell-hosted).
# A complete desktop app: menu + toolbar, folder filmstrip, fit/1:1/zoom/pan,
# channel view, compare, box overlay, slideshow, fullscreen, drag & drop,
# keyboard shortcuts and recent files.
#
# Rendering: lossless formats (BMP/QOI/PNM) and any ops go through the pure-TKV
# pipeline (tools\view_image.ps1); common formats use WIC directly for instant
# open. No .cs/.py files are added to the repo.
#
# Run: powershell -NoProfile -ExecutionPolicy Bypass -File tools\TokenVectorApp.ps1 [path]

$ErrorActionPreference = 'Stop'

# ---------------- arguments ----------------
$script:startPath = ''
$argv = $args
$ai = 0
while ($ai -lt $argv.Count) {
    $a = [string]$argv[$ai]
    if ($a -match '^(--|-)([A-Za-z]+)=(.*)$') {
        if ($matches[2].ToLower() -eq 'path') { $script:startPath = $matches[3] }
    } elseif ($a -match '^(--|-)([A-Za-z]+)$') {
        if ($matches[2].ToLower() -eq 'path') {
            $ai++; if ($ai -lt $argv.Count) { $script:startPath = [string]$argv[$ai] }
        }
    } elseif ([string]::IsNullOrEmpty($script:startPath)) {
        $script:startPath = $a
    }
    $ai++
}

$script:root = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$script:appDir = Join-Path $script:root 'dist\app'
$script:cacheDir = Join-Path $script:root 'dist\app_cache'
foreach ($d in @($script:appDir, $script:cacheDir)) {
    if (-not (Test-Path -LiteralPath $d)) { New-Item -ItemType Directory -Path $d -Force | Out-Null }
}
$script:recentFile = Join-Path $script:appDir 'recent.json'

Add-Type -AssemblyName PresentationCore, PresentationFramework, WindowsBase, System.Windows.Forms, System.Drawing

$script:exts = @('.bmp', '.qoi', '.pnm', '.ppm', '.pgm', '.pbm', '.png', '.jpg', '.jpeg',
                 '.jfif', '.gif', '.tif', '.tiff', '.webp', '.avif', '.ico')

# ---------------- window ----------------
[xml]$xaml = @"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="TokenVector - Image Viewer" Height="820" Width="1280" MinHeight="420" MinWidth="640"
        Background="#F3F3F3" WindowStartupLocation="CenterScreen"
        SnapsToDevicePixels="True" UseLayoutRounding="True">
  <DockPanel>
    <Menu DockPanel.Dock="Top" Background="#F3F3F3" Foreground="#1A1A1A">
      <MenuItem Header="_File" Foreground="#1A1A1A">
        <MenuItem x:Name="MiOpen" Header="_Open..." InputGestureText="Ctrl+O"/>
        <MenuItem x:Name="MiOpenFolder" Header="Open _Folder..."/>
        <MenuItem x:Name="MiRecent" Header="_Recent"/>
        <Separator/>
        <MenuItem x:Name="MiExit" Header="E_xit" InputGestureText="Alt+F4"/>
      </MenuItem>
      <MenuItem Header="_View" Foreground="#1A1A1A">
        <MenuItem x:Name="MiFit" Header="_Fit" InputGestureText="0"/>
        <MenuItem x:Name="MiActual" Header="_Actual size" InputGestureText="1"/>
        <MenuItem x:Name="MiZoomIn" Header="Zoom _In" InputGestureText="+"/>
        <MenuItem x:Name="MiZoomOut" Header="Zoom _Out" InputGestureText="-"/>
        <Separator/>
        <MenuItem x:Name="MiSidebar" Header="_Filmstrip" InputGestureText="Ctrl+B" IsCheckable="True" IsChecked="True"/>
        <MenuItem x:Name="MiFullscreen" Header="_Fullscreen" InputGestureText="F11"/>
        <MenuItem x:Name="MiSlideshow" Header="_Slideshow" InputGestureText="Space"/>
      </MenuItem>
      <MenuItem Header="_Tools" Foreground="#1A1A1A">
        <MenuItem x:Name="MiCompare" Header="_Compare..." InputGestureText="Ctrl+K"/>
        <MenuItem x:Name="MiBoxes" Header="_Boxes..." InputGestureText="Ctrl+L"/>
      </MenuItem>
      <MenuItem Header="_Help" Foreground="#1A1A1A">
        <MenuItem x:Name="MiAbout" Header="_About TokenVector"/>
      </MenuItem>
    </Menu>
    <ToolBarTray DockPanel.Dock="Top" Background="#F7F7F7">
      <ToolBar Background="#F7F7F7">
        <Button x:Name="BtnOpen" Content="Open" Margin="2" Padding="10,3" ToolTip="Open image (Ctrl+O)"/>
        <Button x:Name="BtnPrev" Content="&lt;" Margin="2" Padding="10,3" ToolTip="Previous (Left)"/>
        <Button x:Name="BtnNext" Content="&gt;" Margin="2" Padding="10,3" ToolTip="Next (Right)"/>
        <Separator/>
        <Button x:Name="BtnFit" Content="Fit" Margin="2" Padding="10,3" ToolTip="Fit to window (0)"/>
        <Button x:Name="BtnActual" Content="1:1" Margin="2" Padding="10,3" ToolTip="Actual size (1)"/>
        <Button x:Name="BtnZoomOut" Content="-" Margin="2" Padding="10,3" ToolTip="Zoom out (-)"/>
        <Button x:Name="BtnZoomIn" Content="+" Margin="2" Padding="10,3" ToolTip="Zoom in (+)"/>
        <Separator/>
        <TextBlock Text="Channel:" VerticalAlignment="Center" Foreground="#1A1A1A" Margin="6,0,2,0"/>
        <ComboBox x:Name="CmbChannel" Width="74" Margin="2,4" ToolTip="Channel view">
          <ComboBoxItem Content="all" IsSelected="True"/>
          <ComboBoxItem Content="R"/>
          <ComboBoxItem Content="G"/>
          <ComboBoxItem Content="B"/>
        </ComboBox>
        <Separator/>
        <Button x:Name="BtnCompare" Content="Compare..." Margin="2" Padding="8,3" ToolTip="Compare with another image (Ctrl+K)"/>
        <Button x:Name="BtnBoxes" Content="Boxes..." Margin="2" Padding="8,3" ToolTip="Overlay bounding boxes (Ctrl+L)"/>
        <Button x:Name="BtnSlideshow" Content="Slideshow" Margin="2" Padding="8,3" ToolTip="Toggle slideshow (Space)"/>
        <Button x:Name="BtnFullscreen" Content="Fullscreen" Margin="2" Padding="8,3" ToolTip="Toggle fullscreen (F11)"/>
      </ToolBar>
    </ToolBarTray>
    <StatusBar DockPanel.Dock="Bottom" Background="#F0F0F0">
      <StatusBarItem><TextBlock x:Name="StatusLeft" Foreground="#1A1A1A" Text="Ready"/></StatusBarItem>
      <StatusBarItem HorizontalAlignment="Right"><TextBlock x:Name="StatusRight" Foreground="#333333" Text=""/></StatusBarItem>
    </StatusBar>
    <Grid>
      <Grid.ColumnDefinitions>
        <ColumnDefinition x:Name="ColSidebar" Width="230"/>
        <ColumnDefinition Width="*"/>
      </Grid.ColumnDefinitions>
      <Border Grid.Column="0" Background="#FAFAFA" BorderBrush="#DDDDDD" BorderThickness="0,0,1,0">
        <DockPanel>
          <TextBlock x:Name="FolderLabel" DockPanel.Dock="Top" Text="No folder" Foreground="#333333"
                     Margin="8,6" TextTrimming="CharacterEllipsis" FontWeight="SemiBold"/>
          <ListBox x:Name="ThumbList" Background="#FAFAFA" BorderThickness="0"
                   ScrollViewer.HorizontalScrollBarVisibility="Disabled">
            <ListBox.ItemContainerStyle>
              <Style TargetType="ListBoxItem">
                <Setter Property="Padding" Value="3"/>
                <Setter Property="Margin" Value="2,1"/>
                <Setter Property="Foreground" Value="#1A1A1A"/>
                <Setter Property="HorizontalContentAlignment" Value="Stretch"/>
              </Style>
            </ListBox.ItemContainerStyle>
          </ListBox>
        </DockPanel>
      </Border>
      <Grid Grid.Column="1" x:Name="Viewport" Background="#E9E9E9" ClipToBounds="True" AllowDrop="True">
        <Canvas x:Name="ImageHost">
          <Image x:Name="Img" Stretch="None" RenderOptions.BitmapScalingMode="HighQuality"
                 RenderTransformOrigin="0,0">
            <Image.RenderTransform>
              <TransformGroup>
                <ScaleTransform x:Name="Scale" ScaleX="1" ScaleY="1"/>
                <TranslateTransform x:Name="Pan" X="0" Y="0"/>
              </TransformGroup>
            </Image.RenderTransform>
          </Image>
        </Canvas>
        <Border x:Name="InfoBox" HorizontalAlignment="Left" VerticalAlignment="Top" Margin="12"
                Background="#E6FFFFFF" CornerRadius="6" Padding="10,6" IsHitTestVisible="False">
          <TextBlock x:Name="InfoText" Foreground="#1A1A1A" FontSize="12" Text=""/>
        </Border>
        <Border x:Name="LoadingOverlay" Background="#CCFFFFFF" Visibility="Collapsed">
          <TextBlock Text="Loading..." Foreground="#1A1A1A" FontSize="22"
                     HorizontalAlignment="Center" VerticalAlignment="Center"/>
        </Border>
      </Grid>
    </Grid>
  </DockPanel>
</Window>
"@

$reader = New-Object System.Xml.XmlNodeReader $xaml
$window = [System.Windows.Markup.XamlReader]::Load($reader)

$ui = @{}
foreach ($n in @('MiOpen','MiOpenFolder','MiRecent','MiExit','MiFit','MiActual','MiZoomIn','MiZoomOut',
                 'MiSidebar','MiFullscreen','MiSlideshow','MiCompare','MiBoxes','MiAbout',
                 'BtnOpen','BtnPrev','BtnNext','BtnFit','BtnActual','BtnZoomOut','BtnZoomIn',
                 'BtnCompare','BtnBoxes','BtnSlideshow','BtnFullscreen',
                 'CmbChannel','StatusLeft','StatusRight','ColSidebar','FolderLabel','ThumbList',
                 'Viewport','ImageHost','Img','Scale','Pan','InfoText','InfoBox','LoadingOverlay')) {
    $ui[$n] = $window.FindName($n)
}

$iconPng = Join-Path $script:appDir 'tokenvector.png'
if (Test-Path -LiteralPath $iconPng) {
    try {
        $bytes = [System.IO.File]::ReadAllBytes($iconPng)
        $ms = New-Object System.IO.MemoryStream(, $bytes)
        $frame = [System.Windows.Media.Imaging.BitmapFrame]::Create(
            $ms,
            [System.Windows.Media.Imaging.BitmapCreateOptions]::None,
            [System.Windows.Media.Imaging.BitmapCacheOption]::OnLoad)
        $ms.Dispose()
        $frame.Freeze()
        $window.Icon = $frame
    } catch { }
}

# ---------------- state ----------------
$script:curPath = ''
$script:curDir = ''
$script:files = @()
$script:index = -1
$script:channel = 'all'
$script:curW = 0
$script:curH = 0
$script:curCompare = ''
$script:curBoxes = ''
$script:backend = ''
$script:imgW = 0
$script:imgH = 0
$script:zoom = 1.0
$script:panX = 0.0
$script:panY = 0.0
$script:fitMode = $true
$script:fitting = $false
$script:dragging = $false
$script:lastPt = $null
$script:suppressSelect = $false
$script:fullscreen = $false
$script:slideshow = $false
$script:thumbTimerIndex = 0
$script:ready = $false

# ---------------- helpers ----------------
function Load-WicBitmap([string]$File) {
    $fs = [System.IO.File]::OpenRead($File)
    try {
        $bi = New-Object System.Windows.Media.Imaging.BitmapImage
        $bi.BeginInit()
        $bi.CacheOption = [System.Windows.Media.Imaging.BitmapCacheOption]::OnLoad
        $bi.StreamSource = $fs
        $bi.EndInit()
        $bi.Freeze()
        return $bi
    } finally { $fs.Close() }
}

function Get-Thumbnail([string]$File) {
    try {
        $fs = [System.IO.File]::OpenRead($File)
        try {
            $bi = New-Object System.Windows.Media.Imaging.BitmapImage
            $bi.BeginInit()
            $bi.CacheOption = [System.Windows.Media.Imaging.BitmapCacheOption]::OnLoad
            $bi.DecodePixelWidth = 96
            $bi.StreamSource = $fs
            $bi.EndInit()
            $bi.Freeze()
            return $bi
        } finally { $fs.Close() }
    } catch { return $null }
}

function Invoke-Pipeline {
    $viewer = Join-Path $script:root 'tools\view_image.ps1'
    $argList = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $viewer,
                 '-Path', $script:curPath, '-OutDir', $script:cacheDir, '-Channel', $script:channel)
    if ($script:curW -gt 0 -and $script:curH -gt 0) { $argList += @('-Width', "$($script:curW)", '-Height', "$($script:curH)") }
    if ($script:curCompare) { $argList += @('-Compare', $script:curCompare) }
    if ($script:curBoxes) { $argList += @('-Boxes', $script:curBoxes) }
    $quoted = ($argList | ForEach-Object { '"' + ($_ -replace '"', '\"') + '"' }) -join ' '
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = 'powershell.exe'
    $psi.Arguments = $quoted
    $psi.UseShellExecute = $false
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.CreateNoWindow = $true
    $psi.WorkingDirectory = $script:root
    $p = [System.Diagnostics.Process]::Start($psi)
    $out = $p.StandardOutput.ReadToEnd()
    $err = $p.StandardError.ReadToEnd()
    $p.WaitForExit()
    return @{ Exit = $p.ExitCode; Out = $out; Err = $err }
}

function Update-Info {
    if ($script:imgW -le 0) { $ui.InfoText.Text = ''; return }
    $name = [System.IO.Path]::GetFileName($script:curPath)
    $mode = $script:channel
    if ($script:curCompare) { $mode += ' | compare' }
    if ($script:curBoxes) { $mode += ' | boxes' }
    $ui.InfoText.Text = "$name`n$($script:imgW) x $($script:imgH)  |  $($script:backend)  |  $mode"
    $ui.StatusLeft.Text = $script:curPath
    $ui.StatusRight.Text = ('{0:N0}%' -f ($script:zoom * 100))
}

function Apply-Transform {
    $vw = $ui.Viewport.ActualWidth
    $vh = $ui.Viewport.ActualHeight
    if ($vw -le 1) { $vw = [Math]::Max(1.0, $window.ActualWidth - 260) }
    if ($vh -le 1) { $vh = [Math]::Max(1.0, $window.ActualHeight - 140) }
    $w = $script:imgW * $script:zoom
    $h = $script:imgH * $script:zoom
    $ui.Scale.ScaleX = $script:zoom
    $ui.Scale.ScaleY = $script:zoom
    # Center the scaled image inside the viewport, then apply the user pan.
    # (Scaling about the top-left corner keeps this correct even when the
    # unscaled image is much larger than the viewport.)
    $ui.Pan.X = ($vw - $w) / 2 + $script:panX
    $ui.Pan.Y = ($vh - $h) / 2 + $script:panY
    $ui.StatusRight.Text = ('{0:N0}%' -f ($script:zoom * 100))
}

function Fit-Image {
    if ($script:fitting) { return }
    $script:fitting = $true
    try {
        $vw = $ui.Viewport.ActualWidth
        $vh = $ui.Viewport.ActualHeight
        if ($vw -le 1 -or $vh -le 1) { $vw = $window.ActualWidth - 260; $vh = $window.ActualHeight - 140 }
        if ($vw -le 1 -or $vh -le 1 -or $script:imgW -le 0 -or $script:imgH -le 0) { return }
        $z = [Math]::Min($vw / $script:imgW, $vh / $script:imgH)
        if ($z -le 0) { $z = 1.0 }
        $script:zoom = $z
        $script:panX = 0.0
        $script:panY = 0.0
        $script:fitMode = $true
        Apply-Transform
        Update-Info
    } finally {
        $script:fitting = $false
    }
}

function Set-Actual {
    $script:zoom = 1.0
    $script:panX = 0.0
    $script:panY = 0.0
    $script:fitMode = $false
    Apply-Transform
}

function Zoom-By([double]$Factor) {
    $script:zoom = [Math]::Min([Math]::Max($script:zoom * $Factor, 0.02), 32.0)
    $script:fitMode = $false
    Apply-Transform
}

function Show-Image([string]$File) {
    if (-not (Test-Path -LiteralPath $File)) { return $false }
    $script:curPath = (Resolve-Path -LiteralPath $File).Path
    $ui.LoadingOverlay.Visibility = 'Visible'
    $window.Dispatcher.Invoke([System.Windows.Threading.DispatcherPriority]::Render, [Action]{})

    $ext = [System.IO.Path]::GetExtension($File).ToLower()
    $needTkv = $script:exts[0..5] -contains $ext   # bmp/qoi/pnm/ppm/pgm/pbm
    $needOps = ($script:channel -ne 'all') -or ($script:curW -gt 0) -or ($script:curCompare) -or ($script:curBoxes)

    $bmp = $null
    if (-not $needTkv -and -not $needOps) {
        # Deterministic WIC path: no retry with another decoder. If WIC cannot
        # open the file we report the error instead of hiding it behind a
        # different backend.
        try {
            $bmp = Load-WicBitmap $script:curPath
            $script:backend = 'wic'
        } catch {
            $ui.LoadingOverlay.Visibility = 'Collapsed'
            [System.Windows.MessageBox]::Show("Windows WIC cannot open this image.`n`n$($_.Exception.Message)", 'TokenVector') | Out-Null
            return $false
        }
    } else {
        $r = Invoke-Pipeline
        if ($r.Exit -ne 0 -and $r.Exit -ne 5) {
            $ui.LoadingOverlay.Visibility = 'Collapsed'
            [System.Windows.MessageBox]::Show("Cannot open this image.`n`n$($r.Err)$($r.Out)", 'TokenVector') | Out-Null
            return $false
        }
        $script:backend = ''
        foreach ($line in ($r.Out -split "`r?`n")) {
            if ($line -match '^backend=(.+)$') { $script:backend = $matches[1].Trim() }
        }
        $png = Join-Path $script:cacheDir 'preview.png'
        if ($script:curCompare) {
            $cmp = Join-Path $script:cacheDir 'preview_compare.png'
            if (Test-Path -LiteralPath $cmp) { $png = $cmp }
        }
        if (-not (Test-Path -LiteralPath $png)) {
            $ui.LoadingOverlay.Visibility = 'Collapsed'
            [System.Windows.MessageBox]::Show("No preview produced for this image.", 'TokenVector') | Out-Null
            return $false
        }
        $bmp = Load-WicBitmap $png
    }

    $script:imgW = $bmp.PixelWidth
    $script:imgH = $bmp.PixelHeight
    $ui.Img.Source = $bmp
    $script:fitMode = $true
    Fit-Image
    Update-Info
    $ui.LoadingOverlay.Visibility = 'Collapsed'
    Write-Ready
    return $true
}

function Build-FileList([string]$Dir) {
    $script:curDir = $Dir
    $ui.FolderLabel.Text = (Split-Path -Leaf $Dir)
    $ui.ThumbList.Items.Clear()
    $script:files = @()
    try {
        $script:files = @(Get-ChildItem -LiteralPath $Dir -File -ErrorAction Stop |
            Where-Object { $script:exts -contains $_.Extension.ToLower() } |
            Sort-Object Name | ForEach-Object { $_.FullName })
    } catch {
        $script:files = @()
    }
    foreach ($f in $script:files) {
        $item = New-Object System.Windows.Controls.ListBoxItem
        $item.Tag = $f
        $panel = New-Object System.Windows.Controls.StackPanel
        $panel.Orientation = 'Horizontal'
        $thumb = New-Object System.Windows.Controls.Image
        $thumb.Width = 72; $thumb.Height = 54
        $thumb.Stretch = 'Uniform'
        $thumb.Margin = '0,0,6,0'
        $label = New-Object System.Windows.Controls.TextBlock
        $label.Text = [System.IO.Path]::GetFileName($f)
        $label.TextTrimming = 'CharacterEllipsis'
        $label.VerticalAlignment = 'Center'
        $label.Width = 130
        [void]$panel.Children.Add($thumb)
        [void]$panel.Children.Add($label)
        $item.Content = $panel
        [void]$ui.ThumbList.Items.Add($item)
    }
    $script:thumbTimerIndex = 0
    if ($script:files.Count -gt 0) { $script:thumbTimer.Start() } else { $script:thumbTimer.Stop() }
}

function Open-Path([string]$File) {
    if (-not (Test-Path -LiteralPath $File)) { return }
    $full = (Resolve-Path -LiteralPath $File).Path
    $dir = [System.IO.Path]::GetDirectoryName($full)
    if ($dir -ne $script:curDir) { Build-FileList $dir }
    $idx = -1
    for ($k = 0; $k -lt $script:files.Count; $k++) {
        if ([string]::Equals($script:files[$k], $full, [StringComparison]::OrdinalIgnoreCase)) { $idx = $k; break }
    }
    $script:index = $idx
    if ($idx -ge 0 -and $idx -lt $ui.ThumbList.Items.Count) {
        $script:suppressSelect = $true
        $ui.ThumbList.SelectedIndex = $idx
        $ui.ThumbList.ScrollIntoView($ui.ThumbList.Items[$idx])
        $script:suppressSelect = $false
    }
    if (Show-Image $full) { Add-Recent $full }
}

function Next-Image {
    if ($script:files.Count -eq 0) { return }
    $i = ($script:index + 1) % $script:files.Count
    Open-Path $script:files[$i]
}
function Prev-Image {
    if ($script:files.Count -eq 0) { return }
    $i = ($script:index - 1 + $script:files.Count) % $script:files.Count
    Open-Path $script:files[$i]
}

function Toggle-Fullscreen {
    if ($script:fullscreen) {
        $window.WindowStyle = 'SingleBorderWindow'
        $window.WindowState = 'Normal'
        $script:fullscreen = $false
    } else {
        $window.WindowStyle = 'None'
        $window.WindowState = 'Maximized'
        $script:fullscreen = $true
    }
}

function Toggle-Slideshow {
    if ($script:slideshow) { $script:slideshowTimer.Stop(); $script:slideshow = $false; $ui.BtnSlideshow.Content = 'Slideshow' }
    else { $script:slideshowTimer.Start(); $script:slideshow = $true; $ui.BtnSlideshow.Content = 'Stop' }
}

function Load-Recent {
    if (Test-Path -LiteralPath $script:recentFile) {
        try { return @(Get-Content -LiteralPath $script:recentFile -Raw | ConvertFrom-Json) } catch { return @() }
    }
    return @()
}
function Add-Recent([string]$File) {
    $list = @()
    foreach ($r in (Load-Recent)) { if ($r -and $r -ne $File) { $list += $r } }
    $list = @($File) + $list
    if ($list.Count -gt 8) { $list = $list[0..7] }
    try { [System.IO.File]::WriteAllText($script:recentFile, ($list | ConvertTo-Json -Compress)) } catch { }
    Rebuild-RecentMenu $list
}
function Rebuild-RecentMenu($List) {
    $ui.MiRecent.Items.Clear()
    if (-not $List -or $List.Count -eq 0) {
        $empty = New-Object System.Windows.Controls.MenuItem
        $empty.Header = '(none)'
        $empty.IsEnabled = $false
        [void]$ui.MiRecent.Items.Add($empty)
        return
    }
    foreach ($f in $List) {
        $mi = New-Object System.Windows.Controls.MenuItem
        $mi.Header = [System.IO.Path]::GetFileName($f)
        $mi.ToolTip = $f
        $target = $f
        $mi.Add_Click({ param($s, $e) Open-Path $target }.GetNewClosure())
        [void]$ui.MiRecent.Items.Add($mi)
    }
}

function Write-Ready {
    $info = [ordered]@{
        pid     = $PID
        title   = $window.Title
        input   = $script:curPath
        backend = $script:backend
        width   = $script:imgW
        height  = $script:imgH
        channel = $script:channel
        zoom    = [Math]::Round($script:zoom, 4)
        viewport_w = [Math]::Round($ui.Viewport.ActualWidth, 1)
        viewport_h = [Math]::Round($ui.Viewport.ActualHeight, 1)
        pan_x   = [Math]::Round($ui.Pan.X, 1)
        pan_y   = [Math]::Round($ui.Pan.Y, 1)
        files   = $script:files.Count
    }
    $json = $info | ConvertTo-Json -Compress
    [System.IO.File]::WriteAllText((Join-Path $script:appDir 'viewer_ready.json'), $json, (New-Object System.Text.UTF8Encoding($false)))
}

# ---------------- timers ----------------
$script:slideshowTimer = New-Object System.Windows.Threading.DispatcherTimer
$script:slideshowTimer.Interval = [TimeSpan]::FromSeconds(3)
$script:slideshowTimer.Add_Tick({ Next-Image })

$script:thumbTimer = New-Object System.Windows.Threading.DispatcherTimer
$script:thumbTimer.Interval = [TimeSpan]::FromMilliseconds(25)
$script:thumbTimer.Add_Tick({
    if ($script:thumbTimerIndex -ge $ui.ThumbList.Items.Count) { $script:thumbTimer.Stop(); return }
    $item = $ui.ThumbList.Items[$script:thumbTimerIndex]
    $script:thumbTimerIndex++
    try {
        $thumbCtl = $item.Content.Children[0]
        if (-not $thumbCtl.Source) {
            $t = Get-Thumbnail ([string]$item.Tag)
            if ($t) { $thumbCtl.Source = $t }
        }
    } catch { }
})

# ---------------- dialogs ----------------
function Open-Dialog {
    $dlg = New-Object Microsoft.Win32.OpenFileDialog
    $dlg.Filter = "Images|*.bmp;*.qoi;*.ppm;*.pgm;*.pbm;*.png;*.jpg;*.jpeg;*.jfif;*.gif;*.tif;*.tiff;*.webp;*.avif;*.ico|All files|*.*"
    if ($dlg.ShowDialog()) { Open-Path $dlg.FileName }
}
function OpenFolder-Dialog {
    $dlg = New-Object System.Windows.Forms.FolderBrowserDialog
    if ($dlg.ShowDialog() -eq 'OK') {
        $first = Get-ChildItem -LiteralPath $dlg.SelectedPath -File -ErrorAction SilentlyContinue |
            Where-Object { $script:exts -contains $_.Extension.ToLower() } |
            Sort-Object Name | Select-Object -First 1
        if ($first) { Open-Path $first.FullName } else { Build-FileList $dlg.SelectedPath }
    }
}
function Compare-Dialog {
    $dlg = New-Object Microsoft.Win32.OpenFileDialog
    $dlg.Filter = "Images|*.bmp;*.qoi;*.ppm;*.png;*.jpg;*.jpeg;*.jfif;*.gif;*.tif;*.tiff;*.webp;*.avif;*.ico|All files|*.*"
    if ($dlg.ShowDialog()) {
        $script:curCompare = $dlg.FileName
        if (Show-Image $script:curPath) { $script:fitMode = $true; Fit-Image }
    }
}
function Boxes-Dialog {
    $dlg = New-Object Microsoft.Win32.OpenFileDialog
    $dlg.Filter = "Boxes JSON/CSV|*.json;*.csv;*.txt|All files|*.*"
    if ($dlg.ShowDialog()) {
        $script:curBoxes = $dlg.FileName
        if (Show-Image $script:curPath) { $script:fitMode = $true; Fit-Image }
    }
}

# ---------------- events ----------------
$ui.ThumbList.Add_SelectionChanged({
    if ($script:suppressSelect) { return }
    $item = $ui.ThumbList.SelectedItem
    if ($item -and $item.Tag) { Open-Path ([string]$item.Tag) }
})

$ui.MiOpen.Add_Click({ Open-Dialog })
$ui.BtnOpen.Add_Click({ Open-Dialog })

$ui.MiOpenFolder.Add_Click({ OpenFolder-Dialog })

$ui.MiExit.Add_Click({ $window.Close() })
$ui.MiFit.Add_Click({ Fit-Image });    $ui.BtnFit.Add_Click({ Fit-Image })
$ui.MiActual.Add_Click({ Set-Actual }); $ui.BtnActual.Add_Click({ Set-Actual })
$ui.MiZoomIn.Add_Click({ Zoom-By 1.25 });  $ui.BtnZoomIn.Add_Click({ Zoom-By 1.25 })
$ui.MiZoomOut.Add_Click({ Zoom-By (1/1.25) }); $ui.BtnZoomOut.Add_Click({ Zoom-By (1/1.25) })
$ui.MiFullscreen.Add_Click({ Toggle-Fullscreen }); $ui.BtnFullscreen.Add_Click({ Toggle-Fullscreen })
$ui.MiSlideshow.Add_Click({ Toggle-Slideshow }); $ui.BtnSlideshow.Add_Click({ Toggle-Slideshow })
$ui.BtnPrev.Add_Click({ Prev-Image })
$ui.BtnNext.Add_Click({ Next-Image })

$ui.MiSidebar.Add_Click({
    if ($ui.MiSidebar.IsChecked) { $ui.ColSidebar.Width = New-Object System.Windows.GridLength(230) }
    else { $ui.ColSidebar.Width = New-Object System.Windows.GridLength(0) }
    $script:fitMode = $true
    Fit-Image
})

$ui.MiCompare.Add_Click({ Compare-Dialog })
$ui.BtnCompare.Add_Click({ Compare-Dialog })

$ui.MiBoxes.Add_Click({ Boxes-Dialog })
$ui.BtnBoxes.Add_Click({ Boxes-Dialog })

$ui.MiAbout.Add_Click({
    [System.Windows.MessageBox]::Show(
        "TokenVector - Image Viewer`n`nNative Windows (WPF) front-end.`n" +
        "Decoding: pure-TKV (BMP/QOI/PNM) or Windows WIC (other formats). No PIL fallback.`n" +
        "Fidelity-preserving; no silent resize/filter.`n`n" +
        "Shortcuts: Ctrl+O open | Left/Right prev/next | 0 fit | 1 actual`n" +
        "+/- zoom | F11 fullscreen | Space slideshow | Ctrl+B filmstrip",
        'About TokenVector') | Out-Null
})

$ui.CmbChannel.Add_SelectionChanged({
    if (-not $script:ready) { return }
    $sel = $ui.CmbChannel.SelectedItem
    if (-not $sel) { return }
    $newChannel = $sel.Content.ToString()
    if ($newChannel -eq $script:channel) { return }
    $script:channel = $newChannel
    if (Show-Image $script:curPath) { $script:fitMode = $true; Fit-Image }
})

$ui.Viewport.Add_SizeChanged({
    if ($script:fitMode -and $script:ready) { Fit-Image }
})

# wheel zoom
$ui.Viewport.Add_PreviewMouseWheel({
    param($s, $e)
    $factor = if ($e.Delta -gt 0) { 1.15 } else { 1.0 / 1.15 }
    Zoom-By $factor
    $e.Handled = $true
})

# drag pan
$ui.Viewport.Add_MouseLeftButtonDown({
    param($s, $e)
    $script:dragging = $true
    $script:lastPt = $e.GetPosition($ui.Viewport)
    $script:fitMode = $false
    $ui.Viewport.CaptureMouse() | Out-Null
})
$ui.Viewport.Add_MouseMove({
    param($s, $e)
    if ($script:dragging) {
        $pt = $e.GetPosition($ui.Viewport)
        $script:panX += ($pt.X - $script:lastPt.X)
        $script:panY += ($pt.Y - $script:lastPt.Y)
        $script:lastPt = $pt
        Apply-Transform
    }
})
$ui.Viewport.Add_MouseLeftButtonUp({
    param($s, $e)
    $script:dragging = $false
    $ui.Viewport.ReleaseMouseCapture()
})

# drag & drop files
$ui.Viewport.Add_DragOver({
    param($s, $e)
    if ($e.Data.GetDataPresent([System.Windows.DataFormats]::FileDrop)) { $e.Effects = 'Copy' } else { $e.Effects = 'None' }
    $e.Handled = $true
})
$ui.Viewport.Add_Drop({
    param($s, $e)
    $files = $e.Data.GetData([System.Windows.DataFormats]::FileDrop)
    if ($files -and $files.Count -gt 0) {
        $cand = $files | Where-Object { $script:exts -contains ([System.IO.Path]::GetExtension($_).ToLower()) } | Select-Object -First 1
        if ($cand) { Open-Path $cand }
    }
    $e.Handled = $true
})

# keyboard shortcuts
$window.Add_PreviewKeyDown({
    param($s, $e)
    $k = $e.Key
    if ($k -eq 'Left') { Prev-Image; $e.Handled = $true }
    elseif ($k -eq 'Right') { Next-Image; $e.Handled = $true }
    elseif ($k -eq 'Space') { Toggle-Slideshow; $e.Handled = $true }
    elseif ($k -eq 'F11') { Toggle-Fullscreen; $e.Handled = $true }
    elseif ($k -eq 'Escape' -and $script:fullscreen) { Toggle-Fullscreen; $e.Handled = $true }
    elseif ($k -eq 'D0' -or $k -eq 'NumPad0') { Fit-Image; $e.Handled = $true }
    elseif ($k -eq 'D1' -or $k -eq 'NumPad1') { Set-Actual; $e.Handled = $true }
    elseif ($k -eq 'OemPlus' -or $k -eq 'Add') { Zoom-By 1.25; $e.Handled = $true }
    elseif ($k -eq 'OemMinus' -or $k -eq 'Subtract') { Zoom-By (1/1.25); $e.Handled = $true }
    elseif ($k -eq 'O' -and [System.Windows.Input.Keyboard]::Modifiers -band [System.Windows.Input.ModifierKeys]::Control) {
        Open-Dialog
        $e.Handled = $true
    }
    elseif ($k -eq 'B' -and [System.Windows.Input.Keyboard]::Modifiers -band [System.Windows.Input.ModifierKeys]::Control) {
        $ui.MiSidebar.IsChecked = -not $ui.MiSidebar.IsChecked
        $ui.MiSidebar.RaiseEvent((New-Object System.Windows.RoutedEventArgs([System.Windows.Controls.MenuItem]::ClickEvent)))
        $e.Handled = $true
    }
    elseif ($k -eq 'K' -and [System.Windows.Input.Keyboard]::Modifiers -band [System.Windows.Input.ModifierKeys]::Control) {
        Compare-Dialog
        $e.Handled = $true
    }
    elseif ($k -eq 'L' -and [System.Windows.Input.Keyboard]::Modifiers -band [System.Windows.Input.ModifierKeys]::Control) {
        Boxes-Dialog
        $e.Handled = $true
    }
})

# ---------------- startup ----------------
$ui.MiRecent.Items.Clear()
Rebuild-RecentMenu (Load-Recent)

$window.Add_Loaded({
    $script:ready = $true
    if ($script:startPath -and (Test-Path -LiteralPath $script:startPath)) {
        Open-Path $script:startPath
    } else {
        $recent = Load-Recent
        if ($recent.Count -gt 0 -and (Test-Path -LiteralPath $recent[0])) {
            Open-Path $recent[0]
        } else {
            $default = Join-Path $env:USERPROFILE 'Pictures\Hinh soi nhieu mau-test TokenVector.Vision.jpg'
            if (Test-Path -LiteralPath $default) { Open-Path $default }
            else { Fit-Image }
        }
    }
    Write-Ready
})

$window.ShowDialog() | Out-Null
