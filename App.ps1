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
  <TextBlock Text="PC Tuner" FontSize="20" FontWeight="SemiBold" Margin="20,18,0,14"/>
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
$ui = @{}; foreach ($n in 'Restore', 'UndoAll', 'ApplyAll', 'Nav', 'Page', 'Status') { $ui[$n] = $window.FindName($n) }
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

function Show-Page {
    $ui.Page.Children.Clear()
    $page = $ui.Nav.SelectedItem
    if ($page -eq 'PC Check') {
        foreach ($r in Get-PCCheck) { Add-Row $r.name $r.value $r.note }
    } elseif ($page -eq 'Apps') {
        $apps = @(Get-OptionalApps)
        if (-not $apps) { Add-Row 'Nothing to remove' 'None of the optional apps on the list are installed.' }
        foreach ($a in $apps) { Add-Row $a.title $a.package '' 'Remove' $a $onRemove }
    } else {
        $backup = Get-Backup
        foreach ($t in $tweaks | Where-Object category -eq $page) {
            $extra = @(if ($t.recommended) { 'Recommended' }; if ($t.restart -ne 'none') { "Needs a $($t.restart)" }) -join '  |  '
            if (Test-Tweak $t) {
                if ($backup.ContainsKey($t.id)) { Add-Row $t.title $t.description $extra 'Undo' $t $onUndo }
                else { Add-Row $t.title $t.description $extra 'Already set' $t $null }
            } else { Add-Row $t.title $t.description $extra 'Apply' $t $onApply '#1F7A4D' }
        }
    }
}

function Invoke-Many($Items, [scriptblock]$Work, $Verb) {
    $failed = @(); $ok = 0
    foreach ($i in $Items) { try { & $Work $i; $ok++ } catch { $failed += "$($i.title) ($($_.Exception.Message))" } }
    Show-Page
    Say "$ok $Verb.$(if ($failed) { ' Failed: ' + ($failed -join '; ') } else { ' Restart your PC to finish.' })"
}

$ui.Nav.Add_SelectionChanged({ Invoke-Safely { Show-Page } })
$ui.ApplyAll.Add_Click({ Invoke-Safely {
    $todo = @($tweaks | Where-Object { $_.recommended -and -not (Test-Tweak $_) })
    if (-not $todo) { Say 'All recommended tweaks are already on.'; return }
    if ([Windows.MessageBox]::Show("Apply these?`n`n$(($todo | ForEach-Object title) -join "`n")", 'PC Tuner', 'YesNo') -eq 'Yes') { Invoke-Many $todo { param($t) Enable-Tweak $t } 'applied' }
} })
$ui.UndoAll.Add_Click({ Invoke-Safely {
    $saved = Get-Backup
    $todo = @($tweaks | Where-Object { $saved.ContainsKey($_.id) })
    if (-not $todo) { Say 'Nothing to undo.'; return }
    Invoke-Many $todo { param($t) Undo-Tweak $t.id } 'undone'
} })
$ui.Restore.Add_Click({ Invoke-Safely { New-RestorePoint; Say 'Restore point created.' } })

foreach ($c in @($tweaks | ForEach-Object category | Select-Object -Unique) + 'Apps', 'PC Check') { $null = $ui.Nav.Items.Add($c) }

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
