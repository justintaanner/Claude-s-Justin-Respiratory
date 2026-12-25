param([string]$Screenshot)   # -Screenshot folder: draw each page to a PNG and exit (used by the tests)
. (Join-Path $PSScriptRoot 'Engine.ps1')
Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase

[xml]$xaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
 Title="PC Tuner" Width="980" Height="700" MinWidth="760" MinHeight="480" WindowStartupLocation="CenterScreen"
 Background="#15181C" Foreground="#E8EAED" FontFamily="Segoe UI" FontSize="14">
 <Window.Resources>
  <Style TargetType="Button">
   <Setter Property="Foreground" Value="#E8EAED"/><Setter Property="Background" Value="#2B3138"/>
   <Setter Property="Padding" Value="14,7"/><Setter Property="Cursor" Value="Hand"/>
   <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="Button">
    <Border x:Name="b" Background="{TemplateBinding Background}" CornerRadius="5" Padding="{TemplateBinding Padding}" BorderThickness="1" BorderBrush="Transparent">
     <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/></Border>
    <ControlTemplate.Triggers>
     <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="b" Property="Opacity" Value="0.85"/></Trigger>
     <Trigger Property="IsKeyboardFocused" Value="True"><Setter TargetName="b" Property="BorderBrush" Value="#E8EAED"/></Trigger>
     <Trigger Property="IsEnabled" Value="False"><Setter TargetName="b" Property="Opacity" Value="0.45"/></Trigger>
    </ControlTemplate.Triggers></ControlTemplate></Setter.Value></Setter>
  </Style>
 </Window.Resources>
 <Grid>
  <Grid.ColumnDefinitions><ColumnDefinition Width="180"/><ColumnDefinition/></Grid.ColumnDefinitions>
  <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition/><RowDefinition Height="Auto"/></Grid.RowDefinitions>
  <StackPanel Margin="20,16,0,12">
   <TextBlock Text="PC Tuner" FontSize="20" FontWeight="SemiBold"/>
   <TextBlock Text="Search" FontSize="12" Foreground="#A9B1BA" Margin="0,10,0,3"/>
   <TextBox x:Name="Search" Background="#20252B" Foreground="#E8EAED" CaretBrush="#E8EAED" BorderBrush="#4A525B" Padding="6,5" AutomationProperties.Name="Search tweaks"/>
  </StackPanel>
  <StackPanel Grid.Column="1" Orientation="Horizontal" HorizontalAlignment="Right" Margin="0,14,20,10">
   <Button x:Name="Restore" Content="Create restore point"/>
   <Button x:Name="UndoAll" Content="Undo all" Margin="8,0"/>
   <Button x:Name="ApplyAll" Content="Apply all recommended" Background="#1F7A4D"/>
  </StackPanel>
  <ListBox x:Name="Nav" Grid.Row="1" Background="Transparent" BorderThickness="0" Foreground="#E8EAED" Margin="10,0">
   <ListBox.ItemContainerStyle><Style TargetType="ListBoxItem"><Setter Property="Foreground" Value="#E8EAED"/><Setter Property="Template"><Setter.Value>
    <ControlTemplate TargetType="ListBoxItem"><Border x:Name="b" Padding="10,8" CornerRadius="5" Background="Transparent"><ContentPresenter/></Border>
     <ControlTemplate.Triggers>
      <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="b" Property="Background" Value="#20252B"/></Trigger>
      <Trigger Property="IsSelected" Value="True"><Setter TargetName="b" Property="Background" Value="#2B3138"/></Trigger>
     </ControlTemplate.Triggers></ControlTemplate></Setter.Value></Setter></Style></ListBox.ItemContainerStyle>
  </ListBox>
  <ScrollViewer Grid.Row="1" Grid.Column="1" VerticalScrollBarVisibility="Auto"><StackPanel x:Name="Page" Margin="10,0,20,10"/></ScrollViewer>
  <TextBlock x:Name="Status" Grid.Row="2" Grid.ColumnSpan="2" Margin="20,10" Foreground="#A9B1BA" TextWrapping="Wrap" Text="Every change is saved first, so you can undo it."/>
 </Grid>
</Window>
'@
$window = [Windows.Markup.XamlReader]::Load((New-Object System.Xml.XmlNodeReader $xaml))
$ui = @{}; foreach ($n in 'Restore', 'UndoAll', 'ApplyAll', 'Nav', 'Page', 'Status', 'Search') { $ui[$n] = $window.FindName($n) }
$tweaks = @(Get-Tweaks)

function Say($Text) { $ui.Status.Text = $Text }

function Invoke-Safely([scriptblock]$Work) {
    $window.Cursor = 'Wait'
    try { & $Work } catch { Say "That didn't work: $($_.Exception.Message)" } finally { $window.Cursor = $null }
}

function Add-Row($Title, $Text, $Extra, $ButtonText, $Tag, $OnClick, $Color) {
    $border = New-Object Windows.Controls.Border -Property @{ Background = '#1D2126'; CornerRadius = '6'; Padding = '16,12'; Margin = '0,0,0,8' }
    $dock = New-Object Windows.Controls.DockPanel
    if ($ButtonText) {
        $b = New-Object Windows.Controls.Button -Property @{ Content = $ButtonText; Tag = $Tag; MinWidth = 90; VerticalAlignment = 'Center'; Margin = '16,0,0,0' }
        if ($Color) { $b.Background = $Color }
        if ($OnClick) { $b.Add_Click($OnClick) } else { $b.IsEnabled = $false }
        [Windows.Controls.DockPanel]::SetDock($b, 'Right')
        $null = $dock.Children.Add($b)
    }
    $stack = New-Object Windows.Controls.StackPanel
    $null = $stack.Children.Add((New-Object Windows.Controls.TextBlock -Property @{ Text = $Title; FontWeight = 'SemiBold'; TextWrapping = 'Wrap' }))
    if ($Text) { $null = $stack.Children.Add((New-Object Windows.Controls.TextBlock -Property @{ Text = $Text; TextWrapping = 'Wrap'; Foreground = '#C3C9D0'; Margin = '0,3,0,0' })) }
    if ($Extra) { $null = $stack.Children.Add((New-Object Windows.Controls.TextBlock -Property @{ Text = $Extra; TextWrapping = 'Wrap'; Foreground = '#7FC8A0'; FontSize = 12; Margin = '0,5,0,0' })) }
    $null = $dock.Children.Add($stack)
    $border.Child = $dock
    $null = $ui.Page.Children.Add($border)
}

$onApply = { param($s) $t = $s.Tag; Invoke-Safely { Enable-Tweak $t; Say "$($t.title): done.$(if ($t.restart -ne 'none') { " Takes effect after you $($t.restart)." })"; Show-Page } }
$onUndo = { param($s) $t = $s.Tag; Invoke-Safely { Undo-Tweak $t.id; Say "$($t.title): back to how it was."; Show-Page } }
$onRemove = {
    param($s) $a = $s.Tag
    if ([Windows.MessageBox]::Show("Remove $($a.title)? Undo doesn't cover apps, but you can usually reinstall it from the Microsoft Store.", 'PC Tuner', 'YesNo') -eq 'Yes') {
        Invoke-Safely { Remove-OptionalApp $a.package; Say "$($a.title) removed."; Show-Page }
    }
}

$onClean = {
    param($s) $c = $s.Tag
    if ($c.ask -and [Windows.MessageBox]::Show($c.ask, 'PC Tuner', 'YesNo') -ne 'Yes') { return }
    Invoke-Safely { $r = & $c.work; if ($c.ask) { Say "$($c.title): freed $([math]::Round($r / 1MB)) MB." } }
}
$cleanup = @(
    [pscustomobject]@{ title = 'Junk files'; text = 'Deletes temporary files and crash dumps older than 2 days, and the Windows update sharing cache.'; button = 'Clean'
        ask = "Permanently delete old temporary files and crash dumps? This can't be undone."; work = { Clear-Junk } }
    [pscustomobject]@{ title = 'Shader cache'; text = 'Clears saved shaders for Windows, NVIDIA and AMD. Only do this to fix a problem: games stutter on first launch while they rebuild.'; button = 'Clear'
        ask = 'Clear the shader cache? Close your games first. They will stutter for a while afterwards.'; work = { Clear-ShaderCache } }
    [pscustomobject]@{ title = 'Startup apps'; text = 'Turn off anything you do not need right after signing in.'; button = 'Open'; ask = ''; work = { Start-Process 'ms-settings:startupapps' } }
    [pscustomobject]@{ title = 'Monitor refresh rate'; text = 'Check that your monitor runs at its full speed.'; button = 'Open'; ask = ''; work = { Start-Process 'ms-settings:display-advanced' } }
    [pscustomobject]@{ title = 'Graphics card per game'; text = 'Set each game to High performance if your PC has two graphics chips.'; button = 'Open'; ask = ''; work = { Start-Process 'ms-settings:display-advancedgraphics' } }
)

function Add-Tweaks($List) {
    $backup = Get-Backup
    foreach ($t in $List) {
        $extra = @(if ($t.recommended) { 'Recommended' }; if ($t.advanced) { 'Advanced' }; if ($t.restart -ne 'none') { "Needs a $($t.restart)" }) -join '  |  '
        # A tweak that no longer applies can still be undone.
        switch (Get-TweakState $t) {
            'off' { Add-Row $t.title $t.description $extra 'Apply' $t $onApply '#1F7A4D' }
            default {
                if ($backup.ContainsKey($t.id)) { Add-Row $t.title $t.description $extra 'Undo' $t $onUndo }
                else { Add-Row $t.title $t.description $extra $(if ($_ -eq 'on') { 'Already set' } else { 'Not on this PC' }) $t $null }
            }
        }
    }
}

function Show-Page {
    $ui.Page.Children.Clear()
    $page = $ui.Nav.SelectedItem
    $find = $ui.Search.Text.Trim()
    if ($find) {
        $found = @($tweaks | Where-Object { "$($_.title) $($_.description) $($_.category)".IndexOf($find, [StringComparison]::OrdinalIgnoreCase) -ge 0 })
        if ($found) { Add-Tweaks $found } else { Add-Row 'No matches' 'Try a shorter word, such as mouse, power or ads.' }
    } elseif ($page -eq 'Cleanup') {
        foreach ($c in $cleanup) { Add-Row $c.title $c.text '' $c.button $c $onClean }
    } elseif ($page -eq 'PC Check') {
        foreach ($r in Get-PCCheck) { Add-Row $r.name $r.value $r.note }
    } elseif ($page -eq 'Apps') {
        $apps = @(Get-OptionalApps)
        if (-not $apps) { Add-Row 'Nothing to remove' 'None of the optional apps on the list are installed.' }
        foreach ($a in $apps) { Add-Row $a.title $a.package '' 'Remove' $a $onRemove }
    } else {
        Add-Tweaks @($tweaks | Where-Object category -eq $page)
    }
}

function Invoke-Many($Items, [scriptblock]$Work, $Verb) {
    $failed = @(); $ok = 0
    foreach ($i in $Items) { try { & $Work $i; $ok++ } catch { $failed += "$($i.title) ($($_.Exception.Message))" } }
    Show-Page
    Say "$ok $Verb.$(if ($failed) { ' Failed: ' + ($failed -join '; ') } else { ' Restart your PC to finish.' })"
}

$ui.Nav.Add_SelectionChanged({ if ($ui.Search.Text) { $ui.Search.Text = '' } else { Invoke-Safely { Show-Page } } })
# Wait for a pause in typing, since each refresh reads live settings.
$typing = New-Object Windows.Threading.DispatcherTimer -Property @{ Interval = [TimeSpan]::FromMilliseconds(250) }
$typing.Add_Tick({ $typing.Stop(); Invoke-Safely { Show-Page } })
$ui.Search.Add_TextChanged({ $typing.Stop(); if ($ui.Search.Text) { $typing.Start() } else { Invoke-Safely { Show-Page } } })
$ui.ApplyAll.Add_Click({ Invoke-Safely {
    $todo = @($tweaks | Where-Object { $_.recommended -and (Get-TweakState $_) -eq 'off' })
    if (-not $todo) { Say 'All recommended tweaks are already on.'; return }
    if ([Windows.MessageBox]::Show("Create a restore point, then apply these $($todo.Count)?`n`n$(($todo | ForEach-Object title) -join "`n")", 'PC Tuner', 'YesNo') -eq 'Yes') {
        try { New-RestorePoint } catch {
            if ([Windows.MessageBox]::Show("No restore point was made: $($_.Exception.Message)`n`nApply the tweaks anyway? You can still undo each one here.", 'PC Tuner', 'YesNo') -ne 'Yes') { return }
        }
        Invoke-Many $todo { param($t) Enable-Tweak $t } 'applied'
    }
} })
$ui.UndoAll.Add_Click({ Invoke-Safely {
    $saved = Get-Backup
    $todo = @($tweaks | Where-Object { $saved.ContainsKey($_.id) })
    if (-not $todo) { Say 'Nothing to undo.'; return }
    Invoke-Many $todo { param($t) Undo-Tweak $t.id } 'undone'
} })
$ui.Restore.Add_Click({ Invoke-Safely { New-RestorePoint; Say 'Restore point created.' } })

foreach ($c in @($tweaks | ForEach-Object category | Select-Object -Unique) + 'Apps', 'Cleanup', 'PC Check') { $null = $ui.Nav.Items.Add($c) }

if ($Screenshot) {
    $null = New-Item -ItemType Directory -Force $Screenshot
    $window.Show()
    foreach ($p in @($ui.Nav.Items)) {
        $ui.Nav.SelectedItem = $p
        $window.UpdateLayout()
        $window.Dispatcher.Invoke([Action] {}, 'ApplicationIdle')
        if ($ui.Status.Text -like "That didn't work*") { throw "$p page: $($ui.Status.Text)" }
        if ($ui.Page.Children.Count -eq 0) { throw "$p page is empty" }
        $bmp = New-Object Windows.Media.Imaging.RenderTargetBitmap ([int]$window.ActualWidth), ([int]$window.ActualHeight), 96, 96, ([Windows.Media.PixelFormats]::Pbgra32)
        $bmp.Render($window)
        $enc = New-Object Windows.Media.Imaging.PngBitmapEncoder
        $enc.Frames.Add([Windows.Media.Imaging.BitmapFrame]::Create($bmp))
        $file = [IO.File]::Create((Join-Path (Resolve-Path $Screenshot) "$p.png"))
        try { $enc.Save($file) } finally { $file.Close() }
    }
    $ui.Search.Text = 'mouse'; $typing.Stop(); Show-Page
    $hits = @($ui.Page.Children | ForEach-Object { $_.Child.Children[0].Tag.id })
    if ($hits -notcontains 'mouse-accel' -or $hits -contains 'hags') { throw "Search is wrong: $hits" }
    $ui.Search.Text = ''
    # Click a real Apply button, then the Undo button that replaces it.
    $ui.Nav.SelectedItem = 'Windows'
    $t = $tweaks | Where-Object id -eq 'menu-delay'
    foreach ($step in @('Apply', $true), @('Undo', $false)) {
        $btn = $ui.Page.Children | ForEach-Object { $_.Child.Children[0] } | Where-Object { $_.Tag.id -eq $t.id }
        if ($btn.Content -ne $step[0]) { throw "Expected $($step[0]) button, found $($btn.Content)" }
        $btn.RaiseEvent((New-Object Windows.RoutedEventArgs ([Windows.Controls.Primitives.ButtonBase]::ClickEvent)))
        if ((Test-Tweak $t) -ne $step[1]) { throw "$($step[0]) button failed: $($ui.Status.Text)" }
    }
    $window.Close()
} else {
    $ui.Nav.SelectedIndex = 0
    $null = $window.ShowDialog()
}
