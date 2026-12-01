# Parses a saved schools.by pupil diary page (HTML) into homework.json
# Usage: powershell -File .\bot\parse-diary.ps1 -Path "C:\path\diary.html" -Out ".\homework.json"

param(
  [Parameter(Mandatory = $true)][string]$Path,
  [string]$Out = ".\homework.json"
)

$html = [System.IO.File]::ReadAllText($Path, [System.Text.Encoding]::UTF8)

function Clean([string]$s) {
  if (-not $s) { return "" }
  $t = [System.Net.WebUtility]::HtmlDecode($s)
  $t = $t -replace '<[^>]+>', ' '
  $t = $t -replace '&nbsp;', ' '
  $t = $t -replace '\s+', ' '
  return $t.Trim()
}

$days = @()

$tableRx = [regex]'<table id="db_table_(\d{2})\.(\d{2})\.(\d{2})"[^>]*>([\s\S]*?)</table>'
$seen = @{}

foreach ($m in $tableRx.Matches($html)) {
  $d = $m.Groups[1].Value
  $mo = $m.Groups[2].Value
  $y = $m.Groups[3].Value
  $key = "$y$mo$d"
  if ($seen.ContainsKey($key)) { continue }
  $seen[$key] = $true

  $body = $m.Groups[4].Value

  # weekday from thead: <th class="lesson">Понедельник, 30</th>
  $weekday = ""
  $dayNum = ""
  $hm = [regex]::Match($body, '<th class="lesson">([^<]*)</th>')
  if ($hm.Success) {
    $hdr = (Clean $hm.Groups[1].Value) -replace ',\s*\d+$', ''
    $weekday = $hdr
    $dn = [regex]::Match((Clean $hm.Groups[1].Value), '(\d+)$')
    if ($dn.Success) { $dayNum = $dn.Groups[1].Value }
  }

  $lessons = @()
  foreach ($raw in [regex]::Split($body, '<tr')) {
    if ($raw -notmatch 'class="lesson') { continue }

    $n = ""
    $subject = ""
    $lm = [regex]::Match($raw, '<td class="lesson[^"]*">([\s\S]*?)</td>')
    if ($lm.Success) {
      $inner = $lm.Groups[1].Value
      $sm = [regex]::Match($inner, '<span>\s*(\d+)\.\s*([\s\S]*?)</span>')
      if ($sm.Success) {
        $n = $sm.Groups[1].Value
        $subject = Clean $sm.Groups[2].Value
      } else {
        $subject = Clean $inner
      }
    }

    $hw = ""
    $hm2 = [regex]::Match($raw, '<td class="ht">([\s\S]*?)</td>')
    if ($hm2.Success) {
      $parts = @()
      foreach ($t in [regex]::Matches($hm2.Groups[1].Value, '<div class="ht-text">([\s\S]*?)</div>')) {
        $v = Clean $t.Groups[1].Value
        if ($v) { $parts += $v }
      }
      $hw = ($parts -join " / ")
    }

    if (-not $subject) { continue }
    $lessons += [pscustomobject]@{ n = $n; subject = $subject; hw = $hw }
  }

  if ($lessons.Count -eq 0) { continue }

  $days += [pscustomobject]@{
    date    = "20$y-$mo-$d"
    weekday = $weekday
    day     = $dayNum
    lessons = $lessons
  }
}

$days = $days | Sort-Object date

$result = [pscustomobject]@{
  source  = "schools.by"
  updated = (Get-Date).ToString("yyyy-MM-ddTHH:mm:ss")
  days    = $days
}

$json = $result | ConvertTo-Json -Depth 8
$full = [System.IO.Path]::GetFullPath((Join-Path (Get-Location) $Out))
[System.IO.File]::WriteAllText($full, $json, (New-Object System.Text.UTF8Encoding($false)))

"OK days=$($days.Count) lessons=$(($days | ForEach-Object { $_.lessons.Count } | Measure-Object -Sum).Sum) -> $full"
