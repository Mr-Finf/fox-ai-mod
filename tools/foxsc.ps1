# foxsc.ps1 - Bo lenh tien ich cho du an Fox AI mod.
# Nap bang dot-source:  . <repo>\tools\foxsc.ps1
# Yeu cau: Windows PowerShell 5.1. Go Foxhelp de xem danh sach lenh.

# ============================================================
# Ham noi bo
# ============================================================

function Get-FoxRoot {
    <# .SYNOPSIS
    Tra ve duong dan goc repo (thu muc cha cua tools\). #>
    (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).ProviderPath
}

function Get-FoxProp {
    <# .SYNOPSIS
    Doc mot khoa trong gradle.properties cua repo. #>
    param([string]$Name)
    $file = Join-Path (Get-FoxRoot) 'gradle.properties'
    if (Test-Path -LiteralPath $file) {
        $pattern = '^\s*' + [regex]::Escape($Name) + '\s*=\s*(.*?)\s*$'
        foreach ($line in Get-Content -LiteralPath $file -Encoding UTF8) {
            if ($line -match $pattern) { return $Matches[1] }
        }
    }
    return '(khong ro)'
}

function Get-FoxGradleVersion {
    <# .SYNOPSIS
    Doc phien ban Gradle tu gradle-wrapper.properties (khong khoi dong daemon). #>
    $file = Join-Path (Get-FoxRoot) 'gradle\wrapper\gradle-wrapper.properties'
    if (Test-Path -LiteralPath $file) {
        $text = Get-Content -LiteralPath $file -Raw
        if ($text -match 'gradle-([0-9][0-9A-Za-z.\-]*?)-(bin|all)\.zip') { return $Matches[1] }
    }
    return '(khong ro)'
}

function Get-FoxLoomVersion {
    <# .SYNOPSIS
    Doc phien ban Fabric Loom tu build.gradle, thay bien bang gia tri trong gradle.properties. #>
    $file = Join-Path (Get-FoxRoot) 'build.gradle'
    if (Test-Path -LiteralPath $file) {
        $text = Get-Content -LiteralPath $file -Raw
        if ($text -match 'fabric-loom[^''"]*[''"]\s+version\s+[''"]([^''"]+)[''"]') {
            $v = $Matches[1]
            if ($v -match '^\$\{?(\w+)\}?$') { return (Get-FoxProp $Matches[1]) }
            return $v
        }
    }
    return (Get-FoxProp 'loom_version')
}

function Get-FoxToolVersion {
    <# .SYNOPSIS
    Chay "<lenh> --version" va tra ve dong dau tien. #>
    param([string]$Command)
    if (-not (Get-Command $Command -CommandType Application -ErrorAction SilentlyContinue)) {
        return '(khong tim thay)'
    }
    try {
        $out = & $Command --version | Select-Object -First 1
        return "$out"
    } catch {
        return '(loi khi chay)'
    }
}

function Invoke-FoxGradle {
    <# .SYNOPSIS
    Chay gradlew.bat tai goc repo roi quay lai thu muc cu. #>
    param([string[]]$Tasks)
    $root = Get-FoxRoot
    Push-Location -LiteralPath $root
    try { & (Join-Path $root 'gradlew.bat') @Tasks }
    finally { Pop-Location }
}

function Open-FoxFile {
    <# .SYNOPSIS
    Mo file bang VS Code, neu khong co thi dung Notepad. #>
    param([string]$Path)
    if (Get-Command code -ErrorAction SilentlyContinue) { & code $Path }
    else { Start-Process notepad.exe -ArgumentList "`"$Path`"" }
}

function Get-FoxTreeItems {
    <# .SYNOPSIS
    Liet ke de quy file va thu muc, KHONG di xuyen qua junction/symlink. #>
    param([string]$Path)
    $stack = New-Object System.Collections.Stack
    $stack.Push($Path)
    while ($stack.Count -gt 0) {
        $dir = $stack.Pop()
        foreach ($item in Get-ChildItem -LiteralPath $dir -Force -ErrorAction SilentlyContinue) {
            if ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) { continue }
            $item
            if ($item.PSIsContainer) { $stack.Push($item.FullName) }
        }
    }
}

function Format-FoxSize {
    <# .SYNOPSIS
    Doi so byte thanh chuoi MB/GB. #>
    param([double]$Bytes)
    if ($Bytes -ge 1GB) { return ('{0:N2} GB' -f ($Bytes / 1GB)) }
    return ('{0:N1} MB' -f ($Bytes / 1MB))
}

function Get-FoxJavaProcess {
    <# .SYNOPSIS
    Liet ke tien trinh java kem phan loai (Gradle daemon, java cua repo, ban dev Minecraft). #>
    # Gop dau / va \\ ve mot dau \ de so khop duong dan
    $root = (Get-FoxRoot) -replace '[\\/]+', '\'
    # Sau duong dan repo phai la dau phan cach, de khong nham voi thu muc ten gan giong
    $rootPattern = [regex]::Escape($root) + '(?=[\\\s";]|$)'
    $procs = Get-CimInstance Win32_Process -Filter "Name='java.exe' OR Name='javaw.exe'" -ErrorAction Stop
    foreach ($p in $procs) {
        $cmd = "$($p.CommandLine)"
        $path = $cmd -replace '[\\/]+', '\'
        $inRepo = $path -match $rootPattern
        $isIde = $cmd -match 'jdt|language server|lombok'
        $isDaemon = $cmd -match 'GradleDaemon'
        $group = $null
        if (-not $isIde) {
            if ($isDaemon) { $group = 'Gradle daemon' }
            elseif ($inRepo -or $cmd -match 'net\.fabricmc') { $group = 'Java cua repo / Fabric' }
        }
        New-Object PSObject -Property @{
            Id          = $p.ProcessId
            MemoryMB    = [math]::Round($p.WorkingSetSize / 1MB)
            Group       = $group
            IsDaemon    = $isDaemon
            IsMinecraft = ($inRepo -and -not $isIde -and -not $isDaemon -and
                $path -match 'devlaunchinjector|fabric\.dli|KnotClient|KnotServer|argFiles\\run')
            # Khong doc duoc dong lenh (thuong do thieu quyen)
            Unreadable  = -not $cmd
        }
    }
}

# ============================================================
# Window
# ============================================================

function Foxadmin {
    <# .SYNOPSIS
    Mo cua so PowerShell quyen Admin tai thu muc hien tai. #>
    $here = (Get-Location).ProviderPath.Replace("'", "''")
    $cmd = "Set-Location -LiteralPath '$here'"
    $encoded = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($cmd))
    try {
        Start-Process powershell.exe -Verb RunAs -ArgumentList '-NoExit', '-EncodedCommand', $encoded -ErrorAction Stop
    } catch {
        Write-Host "Khong mo duoc cua so Admin (co the ban da bam No o hop thoai UAC)." -ForegroundColor Yellow
    }
}

function Foxkill {
    <# .SYNOPSIS
    Tat Gradle daemon va java cua repo nay, chua lai Java language server. Dung -list de chi liet ke. #>
    param([switch]$list)
    $procs = @(Get-FoxJavaProcess | Where-Object { $_.Group })
    if ($procs.Count -eq 0) {
        Write-Host "Khong co Gradle daemon hay java cua repo nao de tat."
        return
    }
    foreach ($p in $procs) {
        Write-Host ("PID {0,-7} {1,6} MB  {2}" -f $p.Id, $p.MemoryMB, $p.Group)
        if (-not $list) {
            try {
                Stop-Process -Id $p.Id -Force -ErrorAction Stop
                Write-Host "  -> da tat" -ForegroundColor Green
            } catch {
                Write-Host "  -> khong tat duoc: $($_.Exception.Message)" -ForegroundColor Yellow
            }
        }
    }
    if ($list) { Write-Host "Tong: $($procs.Count) tien trinh (chi liet ke, khong tat)." }
}

function Foxexp {
    <# .SYNOPSIS
    Mo thu muc hien tai trong File Explorer. #>
    Start-Process explorer.exe -ArgumentList "`"$((Get-Location).ProviderPath)`""
}

function Foxsnip {
    <# .SYNOPSIS
    Mo Snip & Sketch. #>
    Start-Process 'ms-screensketch:'
}

function Foxaudio {
    <# .SYNOPSIS
    Mo bang Sound cua Windows. #>
    control.exe mmsys.cpl
}

function Foxtemp {
    <# .SYNOPSIS
    Don %TEMP% va cache Gradle cu. Dung -size de chi bao dung luong.
    .DESCRIPTION
    %TEMP%: chi xoa file khong thay doi trong 24 gio qua.
    Cache Gradle cu: thu muc cua phien ban Gradle khac phien ban du an VA khong dung hon 30 ngay. #>
    param([switch]$size)

    $tempDir = $env:TEMP
    $limit = (Get-Date).AddHours(-24)
    $items = @(Get-FoxTreeItems $tempDir)
    $files = @($items | Where-Object { -not $_.PSIsContainer })
    $oldFiles = @($files | Where-Object { $_.LastWriteTime -lt $limit -and $_.CreationTime -lt $limit })
    $totalBytes = [double]($files | Measure-Object Length -Sum).Sum
    $oldBytes = [double]($oldFiles | Measure-Object Length -Sum).Sum

    $gradleHome = $env:GRADLE_USER_HOME
    if (-not $gradleHome) { $gradleHome = Join-Path $env:USERPROFILE '.gradle' }
    $current = Get-FoxGradleVersion
    $gradleLimit = (Get-Date).AddDays(-30)
    $candidates = @()
    if ($current -ne '(khong ro)') {
        $candidates += Get-ChildItem -LiteralPath (Join-Path $gradleHome 'caches') -Directory -ErrorAction SilentlyContinue |
            Where-Object { $_.Name -match '^\d+\.\d+(\.\d+)?(-.+)?$' -and $_.Name -ne $current }
        $candidates += Get-ChildItem -LiteralPath (Join-Path $gradleHome 'wrapper\dists') -Directory -ErrorAction SilentlyContinue |
            Where-Object { $_.Name -match '^gradle-' -and $_.Name -notlike "gradle-$current-*" }
    }
    $oldGradle = @($candidates | Where-Object { $_.LastWriteTime -lt $gradleLimit })
    $gradleBytes = [double]0
    foreach ($d in $oldGradle) {
        $gradleBytes += [double](Get-FoxTreeItems $d.FullName | Where-Object { -not $_.PSIsContainer } |
            Measure-Object Length -Sum).Sum
    }

    Write-Host "TEMP ($tempDir)"
    Write-Host "  Tong dung luong : $(Format-FoxSize $totalBytes)"
    Write-Host "  Co the xoa      : $(Format-FoxSize $oldBytes) (file cu hon 24 gio)"
    Write-Host "Cache Gradle cu ($gradleHome)"
    Write-Host "  Co the xoa      : $(Format-FoxSize $gradleBytes) ($($oldGradle.Count) thu muc)"
    foreach ($d in $oldGradle) { Write-Host "    $($d.FullName)" }

    if ($size) { return }

    $freed = [double]0
    $skipped = 0
    foreach ($f in $oldFiles) {
        try {
            Remove-Item -LiteralPath $f.FullName -Force -ErrorAction Stop
            $freed += $f.Length
        } catch { $skipped++ }
    }
    # Don thu muc rong cu, tu sau nhat tro ra
    $dirs = $items | Where-Object { $_.PSIsContainer -and $_.CreationTime -lt $limit } |
        Sort-Object { $_.FullName.Length } -Descending
    foreach ($d in $dirs) {
        try { [IO.Directory]::Delete($d.FullName, $false) } catch { }
    }
    foreach ($d in $oldGradle) {
        # rmdir /s khong di xuyen qua junction
        cmd.exe /c rmdir /s /q "$($d.FullName)"
        if (Test-Path -LiteralPath $d.FullName) {
            Write-Host "Khong xoa het: $($d.FullName)" -ForegroundColor Yellow
        }
    }
    Write-Host "Da xoa $(Format-FoxSize $freed) trong TEMP, bo qua $skipped file dang bi khoa." -ForegroundColor Green
}

# ============================================================
# Claude
# ============================================================

function Get-FoxAgentFile {
    <# .SYNOPSIS
    Duong dan file ghi ten cac agent dang chay. #>
    Join-Path (Get-FoxRoot) '.gradle\fox-agents.json'
}

function Read-FoxAgents {
    <# .SYNOPSIS
    Doc fox-agents.json. Chua co file thi tra ve danh sach rong, file hong thi bao loi (throw). #>
    $file = Get-FoxAgentFile
    if (-not (Test-Path -LiteralPath $file)) { return }
    $data = Get-Content -LiteralPath $file -Raw -Encoding UTF8 -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop
    foreach ($record in $data) {
        if (-not $record.pid -or -not $record.name) { throw 'fox-agents.json sai dinh dang' }
        $record
    }
}

function Save-FoxAgents {
    <# .SYNOPSIS
    Ghi danh sach agent ra fox-agents.json (luon la mang). #>
    param([object[]]$Records)
    $file = Get-FoxAgentFile
    New-Item -ItemType Directory -Force -Path (Split-Path $file -Parent) -ErrorAction Stop | Out-Null
    $json = ConvertTo-Json -InputObject @($Records | Where-Object { $_ })
    [IO.File]::WriteAllText($file, $json, (New-Object System.Text.UTF8Encoding($false)))
}

function Add-FoxAgent {
    <# .SYNOPSIS
    Them ban ghi { pid, name, startedAt } vao fox-agents.json. #>
    param([System.Diagnostics.Process]$Process, [string]$Name)
    # File hong thi khong con gi de giu, ghi moi
    try { $records = @(Read-FoxAgents) } catch { $records = @() }
    $records = @($records | Where-Object { $_.pid -ne $Process.Id })
    $records += New-Object PSObject -Property ([ordered]@{
        pid       = $Process.Id
        name      = $Name
        startedAt = $Process.StartTime.ToString('o')
    })
    Save-FoxAgents $records
}

function Update-FoxAgents {
    <# .SYNOPSIS
    Xoa ban ghi cua tien trinh da tat, tra ve cac ban ghi con song. #>
    $records = @(Read-FoxAgents)
    $alive = @(foreach ($record in $records) {
        $p = Get-Process -Id $record.pid -ErrorAction SilentlyContinue
        if (-not $p) { continue }
        # Windows dung lai PID: gio bat dau lech thi la tien trinh khac
        $same = $true
        try {
            $started = [datetime]::Parse($record.startedAt, $null, [Globalization.DateTimeStyles]::RoundtripKind)
            if ($p.StartTime) { $same = [math]::Abs(($p.StartTime - $started).TotalSeconds) -lt 5 }
        } catch { }
        if ($same) { $record }
    })
    if ($alive.Count -ne $records.Count) {
        try { Save-FoxAgents $alive } catch { }
    }
    $alive
}

function Start-FoxClaude {
    <# .SYNOPSIS
    Chay claude tai goc repo. Neu co -Name thi ghi lai PID va ten. #>
    param([string[]]$Arguments, [string]$Name)
    $root = Get-FoxRoot
    if (-not $Name) {
        Push-Location -LiteralPath $root
        try { claude @Arguments } finally { Pop-Location }
        return
    }
    $exe = Get-Command claude -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if (-not $exe) {
        Write-Host "Khong tim thay claude trong PATH." -ForegroundColor Yellow
        return
    }
    # Tu tao tien trinh (chung cua so console) de biet dung PID cua claude
    $info = New-Object System.Diagnostics.ProcessStartInfo
    $info.FileName = $exe.Source
    $info.Arguments = (@($Arguments | Where-Object { $_ } | ForEach-Object {
        if ($_ -match '\s') { "`"$_`"" } else { $_ }
    }) -join ' ')
    $info.WorkingDirectory = $root
    $info.UseShellExecute = $false
    $process = [System.Diagnostics.Process]::Start($info)
    try { Add-FoxAgent -Process $process -Name $Name }
    catch { Write-Host "Khong ghi duoc ten agent: $($_.Exception.Message)" -ForegroundColor Yellow }
    $process.WaitForExit()
}

function Foxclaude {
    <# .SYNOPSIS
    Mo phien Claude Code tai goc repo. -name <ten> dat ten, -c tiep tuc phien gan nhat. #>
    param([switch]$c, [string]$name)
    if ($name -match '"|\\$') {
        Write-Host "Ten khong duoc chua dau nhay kep hoac ket thuc bang \" -ForegroundColor Yellow
        return
    }
    $arguments = @()
    if ($c) { $arguments += '-c' }
    # -n: ten hien thi cua Claude Code, duoc luu cung phien nen Foxses doc lai duoc
    if ($name) { $arguments += '-n', $name }
    Start-FoxClaude -Arguments $arguments -Name $name
}

function ConvertTo-FoxAscii {
    <# .SYNOPSIS
    Bo dau tieng Viet, gop khoang trang, cat ngan thanh mot dong ASCII. #>
    param([string]$Text, [int]$Max)
    $t = $Text.Normalize([Text.NormalizationForm]::FormD) -replace '\p{Mn}', ''
    $t = $t.Replace([string][char]0x0110, 'D').Replace([string][char]0x0111, 'd')
    $t = (($t -replace '\s+', ' ') -replace '[^\x20-\x7e]', '?').Trim()
    if ($t.Length -gt $Max) { $t = $t.Substring(0, $Max - 3) + '...' }
    return $t
}

function Get-FoxSessionDir {
    <# .SYNOPSIS
    Thu muc Claude Code luu phien cua repo nay (ten = duong dan, ky tu dac biet doi thanh -). #>
    $config = $env:CLAUDE_CONFIG_DIR
    if (-not $config) { $config = Join-Path $env:USERPROFILE '.claude' }
    Join-Path $config ('projects\' + ((Get-FoxRoot) -replace '[^A-Za-z0-9]', '-'))
}

function Read-FoxSession {
    <# .SYNOPSIS
    CHI DOC mot file phien .jsonl: id, thoi gian sua cuoi, so luot, prompt dau, ten. #>
    param([System.IO.FileInfo]$File)
    $turns = 0
    $first = ''
    $name = ''
    # Mo che do chi doc, cho phep Claude dang chay ghi tiep vao file
    $stream = New-Object IO.FileStream($File.FullName, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]'ReadWrite, Delete')
    $reader = New-Object IO.StreamReader($stream, [Text.Encoding]::UTF8)
    try {
        while ($null -ne ($line = $reader.ReadLine())) {
            # Loc tho truoc cho nhanh, chi phan tich JSON dong can thiet
            $isPrompt = $line.Contains('"kind":"human"')
            $isTitle = $line.Contains('"type":"custom-title"')
            if (-not ($isPrompt -or $isTitle)) { continue }
            try { $record = $line | ConvertFrom-Json } catch { continue }
            if ($record.type -eq 'custom-title') {
                $name = "$($record.customTitle)"   # ban ghi sau cung la ten hien tai
            } elseif ($record.type -eq 'user' -and $record.origin.kind -eq 'human' -and -not $record.isSidechain) {
                $turns++
                if (-not $first) {
                    $content = $record.message.content
                    if ($content -isnot [string]) {
                        $content = @($content | Where-Object { $_.type -eq 'text' } | ForEach-Object { $_.text }) -join ' '
                    }
                    # Bo cac the nhu <pasted_content ...>
                    $first = $content -replace '</?[a-z_\-]+( [^<>]*)?>', ' '
                }
            }
        }
    } finally { $reader.Dispose() }
    New-Object PSObject -Property @{
        Id = $File.BaseName; Modified = $File.LastWriteTime; Turns = $turns; Prompt = $first; Name = $name
    }
}

function Foxses {
    <# .SYNOPSIS
    Lich su phien Claude Code cua du an. "Foxses <so>" mo lai phien do, -all hien tat ca. #>
    param([int]$number, [switch]$all)
    $dir = Get-FoxSessionDir
    if (-not (Test-Path -LiteralPath $dir)) {
        Write-Host "Khong tim thay thu muc phien: $dir" -ForegroundColor Yellow
        return
    }
    $files = @(Get-ChildItem -LiteralPath $dir -File -Filter *.jsonl | Sort-Object LastWriteTime -Descending)
    if ($files.Count -eq 0) {
        Write-Host "Chua co phien nao trong $dir"
        return
    }

    if ($PSBoundParameters.ContainsKey('number')) {
        # Dung thu tu cua bang vua in (neu co), vi phien dang chay co the lam doi thu tu
        $ids = $script:FoxSessionIds
        if (-not $ids) { $ids = @($files | ForEach-Object { $_.BaseName }) }
        if ($number -lt 1 -or $number -gt @($ids).Count) {
            Write-Host "Khong co phien so $number (co $(@($ids).Count) phien)." -ForegroundColor Yellow
            return
        }
        $id = @($ids)[$number - 1]
        $file = $files | Where-Object { $_.BaseName -eq $id }
        if (-not $file) {
            Write-Host "Phien $id khong con. Go Foxses de xem lai danh sach." -ForegroundColor Yellow
            return
        }
        $name = (Read-FoxSession $file).Name
        # Ten co ky tu khong truyen duoc qua dong lenh thi chi bo qua viec ghi ten
        if ($name -match '"|\\$') { $name = '' }
        Write-Host "Mo lai: claude --resume $id"
        Start-FoxClaude -Arguments '--resume', $id -Name $name
        return
    }

    $script:FoxSessionIds = @($files | ForEach-Object { $_.BaseName })
    $shown = $files
    if (-not $all) { $shown = @($files | Select-Object -First 10) }
    Write-Host ("{0,3}  {1,-11}  {2,4}  {3}" -f '#', 'Sua cuoi', 'Luot', 'Prompt dau tien')
    $i = 0
    foreach ($file in $shown) {
        $i++
        try { $s = Read-FoxSession $file }
        catch {
            Write-Host ("{0,3}  (khong doc duoc {1})" -f $i, $file.Name) -ForegroundColor Yellow
            continue
        }
        $text = ConvertTo-FoxAscii $s.Prompt 60
        if (-not $text) { $text = '(khong co prompt)' }
        if ($s.Name) { $text = "[$(ConvertTo-FoxAscii $s.Name 24)] $text" }
        $time = $s.Modified.ToString('dd/MM HH:mm', [Globalization.CultureInfo]::InvariantCulture)
        Write-Host ("{0,3}  {1,-11}  {2,4}  {3}" -f $i, $time, $s.Turns, $text)
    }
    Write-Host ""
    if ($files.Count -gt @($shown).Count) { Write-Host "Con $($files.Count - @($shown).Count) phien cu hon. Go Foxses -all de xem het." }
    Write-Host "Mo lai: Foxses 1   (tuong duong: claude --resume $($files[0].BaseName))"
}

function Foxctx {
    <# .SYNOPSIS
    In goi boi canh du an de dan vao agent. Vi du: Foxctx | clip #>
    $root = Get-FoxRoot
    "=== BOI CANH DU AN: $(Split-Path $root -Leaf) (Minecraft Fabric mod) ==="
    ""
    "-- Phien ban --"
    "Minecraft     : $(Get-FoxProp 'minecraft_version')"
    "Fabric Loader : $(Get-FoxProp 'loader_version')"
    "Fabric API    : $(Get-FoxProp 'fabric_api_version')"
    "Fabric Loom   : $(Get-FoxLoomVersion)"
    "Gradle        : $(Get-FoxGradleVersion)"
    "JDK           : $(Get-FoxToolVersion 'java')"
    "Mod version   : $(Get-FoxProp 'version')"
    ""
    "-- Cay thu muc src --"
    $src = Join-Path $root 'src'
    if (Test-Path -LiteralPath $src) {
        # Gom file theo thu muc de cay gon
        Get-ChildItem -LiteralPath $src -Recurse -File |
            Group-Object DirectoryName | Sort-Object Name | ForEach-Object {
                $_.Name.Substring($root.Length + 1).Replace('\', '/') + '/'
                $_.Group | Sort-Object Name | ForEach-Object { "    $($_.Name)" }
            }
    } else {
        "(khong co thu muc src)"
    }

    $handover = Join-Path $root 'HANDOVER_AI.md'
    if (Test-Path -LiteralPath $handover) {
        ""
        "-- VIEC DANG MO --"
        $level = 0
        $found = $false
        foreach ($line in Get-Content -LiteralPath $handover -Encoding UTF8) {
            if ($line -match '^(#+)\s*(.*)$') {
                $depth = $Matches[1].Length
                # Bo dau tieng Viet truoc khi so khop tieu de
                $title = $Matches[2].Normalize([Text.NormalizationForm]::FormD) -replace '\p{Mn}', ''
                $title = $title.Replace([string][char]0x0110, 'D').Replace([string][char]0x0111, 'd')
                if ($title -match 'VIEC DANG MO') { $level = $depth; $found = $true; continue }
                if ($level -gt 0 -and $depth -le $level) { $level = 0 }
            }
            if ($level -gt 0) { $line }
        }
        if (-not $found) { "(HANDOVER_AI.md khong co muc VIEC DANG MO)" }
    }
}

function New-FoxClaudeMd {
    <# .SYNOPSIS
    Tao CLAUDE.md o goc repo voi khung mac dinh, neu file chua co. #>
    $path = Join-Path (Get-FoxRoot) 'CLAUDE.md'
    if (Test-Path -LiteralPath $path) { return $path }
    $lines = @(
        '# CLAUDE.md'
        ''
        '## Boi canh du an'
        ''
        'Mod Minecraft Fabric, mod id `foxai`, package `com.mrfinf.foxai`.'
        'Moi truong phat trien: Windows 10, Windows PowerShell 5.1.'
        ''
        '## Phien ban da dong bang'
        ''
        "- Minecraft: $(Get-FoxProp 'minecraft_version')"
        "- Fabric Loader: $(Get-FoxProp 'loader_version')"
        "- Fabric API: $(Get-FoxProp 'fabric_api_version')"
        "- Fabric Loom: $(Get-FoxLoomVersion)"
        "- Gradle: $(Get-FoxGradleVersion) (dung qua gradlew.bat)"
        '- JDK: Temurin 25'
        ''
        'Khong tu y nang hoac ha cac phien ban nay.'
        ''
        '## Quy uoc src/main va src/client'
        ''
        '- `src/main`: logic chung, chay ca server lan client. Khong import class client.'
        '- `src/client`: render, GUI, phim bam, mixin phia client.'
        '- Mixin chung khai bao trong `foxai.mixins.json`, mixin client trong `foxai.client.mixins.json`.'
        ''
        '## Lenh build va chay'
        ''
        '- Build: `.\gradlew.bat build` (hoac `Foxbuild`)'
        '- Chay client: `.\gradlew.bat runClient` (hoac `Foxrun`)'
        '- Sinh ma nguon Minecraft: `.\gradlew.bat genSources` (hoac `Foxsrc`)'
        '- Danh sach lenh tien ich: `Foxhelp` (dinh nghia trong `tools/foxsc.ps1`)'
        ''
        '## Dieu cam'
        ''
        '- Khong doi phien ban trong gradle.properties, build.gradle, gradle wrapper khi chua duoc yeu cau.'
        '- Khong commit, khong push khi chua duoc yeu cau.'
        '- Khong sua hay xoa du lieu trong run/ (world, config) khi chua duoc yeu cau.'
        '- Khong commit ma nguon Minecraft da decompile.'
    )
    $utf8 = New-Object System.Text.UTF8Encoding($false)
    [IO.File]::WriteAllLines($path, [string[]]$lines, $utf8)
    Write-Host "Da tao $path"
    return $path
}

function Foxmd {
    <# .SYNOPSIS
    Mo CLAUDE.md o goc repo, tao khung neu chua co. #>
    Open-FoxFile (New-FoxClaudeMd)
}

function Foxdoctor {
    <# .SYNOPSIS
    Chay "claude doctor". #>
    claude doctor
}

# ============================================================
# He thong
# ============================================================

function Foxver {
    <# .SYNOPSIS
    In phien ban cua du an va cac cong cu. #>
    $rows = @(
        @('Minecraft', (Get-FoxProp 'minecraft_version')),
        @('Fabric Loader', (Get-FoxProp 'loader_version')),
        @('Fabric API', (Get-FoxProp 'fabric_api_version')),
        @('Fabric Loom', (Get-FoxLoomVersion)),
        @('Gradle', (Get-FoxGradleVersion)),
        @('JDK', (Get-FoxToolVersion 'java')),
        @('Git', (Get-FoxToolVersion 'git')),
        @('Claude Code', (Get-FoxToolVersion 'claude'))
    )
    foreach ($r in $rows) { Write-Host ("{0,-14}: {1}" -f $r[0], $r[1]) }
}

function Foxenv {
    <# .SYNOPSIS
    Kiem tra JAVA_HOME, java trong PATH, RAM va o C. #>
    if (-not $env:JAVA_HOME) {
        Write-Host "[!!] JAVA_HOME : chua dat" -ForegroundColor Yellow
    } elseif (Test-Path -LiteralPath (Join-Path $env:JAVA_HOME 'bin\java.exe')) {
        Write-Host "[OK] JAVA_HOME : $env:JAVA_HOME" -ForegroundColor Green
    } else {
        Write-Host "[!!] JAVA_HOME : $env:JAVA_HOME (khong thay bin\java.exe)" -ForegroundColor Yellow
    }

    $java = Get-Command java -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($java) {
        Write-Host "[OK] java PATH : $($java.Source)" -ForegroundColor Green
        Write-Host "     phien ban : $(Get-FoxToolVersion 'java')"
    } else {
        Write-Host "[!!] java PATH : khong tim thay java" -ForegroundColor Yellow
    }

    $os = Get-CimInstance Win32_OperatingSystem
    # Gia tri tra ve tinh bang KB
    $total = $os.TotalVisibleMemorySize / 1MB
    $free = $os.FreePhysicalMemory / 1MB
    Write-Host ("     RAM       : {0:N1} GB, con trong {1:N1} GB" -f $total, $free)

    $disk = Get-CimInstance Win32_LogicalDisk -Filter "DeviceID='C:'"
    Write-Host ("     O C       : con trong {0:N1} GB / {1:N1} GB" -f ($disk.FreeSpace / 1GB), ($disk.Size / 1GB))
}

function Foxstat {
    <# .SYNOPSIS
    In 4 dong trang thai: git, claude, gradle, minecraft. #>
    $unknown = 'khong ro'
    $row = '{0,-11} {1}'

    $gitLine = $row -f 'git', $unknown
    try {
        $root = Get-FoxRoot
        $branch = git -C $root rev-parse --abbrev-ref HEAD 2>$null
        if ($LASTEXITCODE -eq 0) {
            $changes = @(git -C $root status --porcelain --untracked-files=all 2>$null)
            if ($LASTEXITCODE -eq 0) {
                $mark = ''
                if ($changes.Count -gt 0) { $mark = '*' }
                $gitLine = "$branch$mark | $($changes.Count) file chua commit"
            }
        }
    } catch { }

    $claude = $unknown
    # File ten hong thi bo qua phan ten, van hien PID
    $agents = @()
    try { $agents = @(Update-FoxAgents) } catch { }
    try {
        $all = @(Get-Process -ErrorAction Stop | Where-Object { $_.ProcessName -eq 'claude' })
        # Chi dem Claude Code, bo qua app Claude desktop (cung ten tien trinh)
        $found = @($all | Where-Object { "$($_.Path)" -like '*\.local\bin\claude.exe*' } | Sort-Object StartTime)
        if ($found.Count -eq 0) {
            # Co tien trinh khong doc duoc duong dan thi khong the ket luan
            if (@($all | Where-Object { -not $_.Path }).Count -eq 0) { $claude = 'khong chay' }
        } else {
            $details = foreach ($p in $found) {
                $time = $unknown
                try { if ($p.StartTime) { $time = $p.StartTime.ToString('HH:mm') } } catch { }
                $label = 'chua dat ten'
                $record = $agents | Where-Object { $_.pid -eq $p.Id } | Select-Object -Last 1
                if ($record) { $label = $record.name }
                "$label, PID $($p.Id) tu $time"
            }
            $claude = "$($found.Count) dang chay   ($($details -join ' | '))"
        }
    } catch { }

    $gradle = $unknown
    $minecraft = $unknown
    try {
        $java = @(Get-FoxJavaProcess)
        $hidden = @($java | Where-Object { $_.Unreadable }).Count
        $daemons = @($java | Where-Object { $_.IsDaemon }).Count
        # Neu co tien trinh khong doc duoc thi khong the ket luan la "khong co"
        if ($daemons -gt 0 -or $hidden -eq 0) { $gradle = "$daemons daemon" }
        if (@($java | Where-Object { $_.IsMinecraft }).Count -gt 0) { $minecraft = 'dang chay' }
        elseif ($hidden -eq 0) { $minecraft = 'khong chay' }
    } catch { }

    Write-Host $gitLine
    Write-Host ($row -f 'claude', $claude)
    Write-Host ($row -f 'gradle', $gradle)
    Write-Host ($row -f 'minecraft', $minecraft)
}

function Foxup {
    <# .SYNOPSIS
    Cap nhat VS Code, Blockbench, Git va Claude Code. Dung -check de chi xem. #>
    param([switch]$check)
    if (-not (Get-Command winget -ErrorAction SilentlyContinue)) {
        Write-Host "Khong tim thay winget." -ForegroundColor Yellow
    } else {
        foreach ($id in 'Microsoft.VisualStudioCode', 'JannisX11.Blockbench', 'Git.Git') {
            Write-Host "== $id ==" -ForegroundColor Cyan
            if ($check) { winget list --id $id --exact }
            else { winget upgrade --id $id --exact }
        }
    }
    Write-Host "== Claude Code ==" -ForegroundColor Cyan
    if ($check) {
        Write-Host "Ban dang dung: $(Get-FoxToolVersion 'claude')"
        Write-Host "(-check khong chay claude update)"
    } else {
        claude update
    }
}

function Foxset {
    <# .SYNOPSIS
    Mo file cau hinh: -profile | -vscode | -gradle. Khong tham so thi in duong dan. #>
    param(
        # Ten bien khac "profile" de khong che mat bien $PROFILE
        [Alias('profile')][switch]$OpenProfile,
        [switch]$vscode,
        [switch]$gradle
    )
    $paths = [ordered]@{
        profile = "$PROFILE"
        vscode  = (Join-Path $env:APPDATA 'Code\User\settings.json')
        gradle  = (Join-Path (Get-FoxRoot) 'gradle.properties')
    }
    if (-not ($OpenProfile -or $vscode -or $gradle)) {
        foreach ($k in $paths.Keys) { Write-Host ("-{0,-8} {1}" -f $k, $paths[$k]) }
        return
    }
    if ($OpenProfile) { Open-FoxFile $paths['profile'] }
    if ($vscode) { Open-FoxFile $paths['vscode'] }
    if ($gradle) { Open-FoxFile $paths['gradle'] }
}

function Foxdoc {
    <# .SYNOPSIS
    Mo README.md va HANDOVER_AI.md cua du an (neu co). #>
    $root = Get-FoxRoot
    foreach ($name in 'README.md', 'HANDOVER_AI.md') {
        $p = Join-Path $root $name
        if (Test-Path -LiteralPath $p) { Open-FoxFile $p }
        else { Write-Host "Khong co $name" }
    }
}

# ============================================================
# Build & chay
# ============================================================

function Foxbuild {
    <# .SYNOPSIS
    Chay gradlew.bat build. #>
    Invoke-FoxGradle 'build'
}

function Foxrun {
    <# .SYNOPSIS
    Chay gradlew.bat runClient. Dung -clean de xoa run\ truoc (co hoi xac nhan, mat world va config). #>
    param([switch]$clean)
    if ($clean) {
        $run = Join-Path (Get-FoxRoot) 'run'
        if (Test-Path -LiteralPath $run) {
            Write-Host "CANH BAO: se xoa $run" -ForegroundColor Red
            Write-Host "Ban se MAT TOAN BO world va config cua ban dev, khong khoi phuc duoc." -ForegroundColor Red
            $answer = Read-Host "Xoa run\? (y/N)"
            if ($answer -ne 'y') {
                Write-Host "Da huy, khong xoa gi. Go Foxrun (khong co -clean) de chay game."
                return
            }
            try { Remove-Item -LiteralPath $run -Recurse -Force -ErrorAction Stop }
            catch {
                Write-Host "Khong xoa duoc run\: $($_.Exception.Message)" -ForegroundColor Red
                return
            }
            Write-Host "Da xoa run\"
        }
    }
    Invoke-FoxGradle 'runClient'
}

function Foxclean {
    <# .SYNOPSIS
    Xoa build\ va .gradle\ trong repo, co hoi xac nhan. #>
    $root = Get-FoxRoot
    $targets = @('build', '.gradle' | ForEach-Object { Join-Path $root $_ } |
        Where-Object { Test-Path -LiteralPath $_ })
    if ($targets.Count -eq 0) {
        Write-Host "Khong co gi de xoa."
        return
    }
    Write-Host "Se xoa:"
    $targets | ForEach-Object { Write-Host "  $_" }
    $answer = Read-Host "Tiep tuc? (y/N)"
    if ($answer -ne 'y') {
        Write-Host "Da huy."
        return
    }
    foreach ($t in $targets) {
        try {
            Remove-Item -LiteralPath $t -Recurse -Force -ErrorAction Stop
            Write-Host "Da xoa $t" -ForegroundColor Green
        } catch {
            Write-Host "Khong xoa het $t (thu chay Foxkill roi lam lai): $($_.Exception.Message)" -ForegroundColor Yellow
        }
    }
}

# ============================================================
# Ma nguon Minecraft
# ============================================================

function Foxsrc {
    <# .SYNOPSIS
    Chay gradlew.bat genSources. #>
    Invoke-FoxGradle 'genSources'
}

function Foxfind {
    <# .SYNOPSIS
    Tim chuoi trong ma nguon Minecraft. Dung -c de chi tim ten class. #>
    param([string]$text, [switch]$c)
    if (-not $text) {
        Write-Host "Cach dung: Foxfind <chuoi>   hoac   Foxfind -c <ten class>"
        return
    }
    $src = Join-Path (Get-FoxRoot) '.gradle\mcsrc'
    if (-not (Test-Path -LiteralPath $src)) {
        Foxsrcjar
        if (-not (Test-Path -LiteralPath $src)) { return }
    }
    $files = Get-ChildItem -LiteralPath $src -Recurse -File -Filter *.java
    if ($c) {
        $hits = @($files | Where-Object { $_.BaseName.IndexOf($text, [StringComparison]::OrdinalIgnoreCase) -ge 0 })
        $hits | ForEach-Object { $_.FullName.Substring($src.Length + 1) }
        Write-Host "$($hits.Count) class khop."
    } else {
        $files | Select-String -SimpleMatch -Pattern $text | ForEach-Object {
            "{0}:{1}: {2}" -f $_.Path.Substring($src.Length + 1), $_.LineNumber, $_.Line.Trim()
        }
    }
}

function Start-FoxWikiServerLoop {
    <# .SYNOPSIS
    HTTP server tren 127.0.0.1, chi phuc vu FOX_WIKI.html. Chay trong tien trinh nen do "fw -serve" tao. #>
    param([int]$Port)
    $wiki = Join-Path (Get-FoxRoot) 'FOX_WIKI.html'
    $listener = New-Object System.Net.HttpListener
    # Chi loopback: khong can quyen Admin va may khac trong LAN khong ket noi duoc
    $listener.Prefixes.Add("http://127.0.0.1:$Port/")
    $listener.Start()
    while ($listener.IsListening) {
        $context = $listener.GetContext()
        try {
            $request = $context.Request
            $response = $context.Response
            # Chi nhan ten may cuc bo va ten tailnet, chan trang web la goi vao qua DNS rebinding
            $hostName = "$($request.UserHostName)" -replace ':\d+$', ''
            if ($hostName -notmatch '^(127\.0\.0\.1|localhost|.+\.ts\.net)$') {
                $response.StatusCode = 403
            } elseif ('GET', 'HEAD' -notcontains $request.HttpMethod) {
                $response.StatusCode = 405
            } else {
                # So khop nguyen chuoi, khong ghep duong dan tu URL vao o dia
                $path = ($request.RawUrl -split '[?#]')[0]
                if (('/', '/FOX_WIKI.html' -notcontains $path) -or
                    -not (Test-Path -LiteralPath $wiki -PathType Leaf)) {
                    $response.StatusCode = 404
                } else {
                    $bytes = [IO.File]::ReadAllBytes($wiki)
                    $response.ContentType = 'text/html; charset=utf-8'
                    $response.Headers.Add('Cache-Control', 'no-cache')
                    $response.ContentLength64 = $bytes.Length
                    if ($request.HttpMethod -eq 'GET') {
                        $response.OutputStream.Write($bytes, 0, $bytes.Length)
                    }
                }
            }
        } catch {
            try { $context.Response.StatusCode = 500 } catch { }
        } finally {
            # Trinh duyet ngat giua chung khong duoc lam sap server
            try { $context.Response.Close() } catch { }
        }
    }
}

function Get-FoxWikiServer {
    <# .SYNOPSIS
    Tim tien trinh server wiki cua repo nay dang chay. #>
    $script = Join-Path (Get-FoxRoot) 'tools\foxsc.ps1'
    $pattern = [regex]::Escape(". '$($script.Replace("'", "''"))'; Start-FoxWikiServerLoop -Port ") + '(\d+)'
    foreach ($p in Get-CimInstance Win32_Process -Filter "Name='powershell.exe'") {
        if ("$($p.CommandLine)" -match $pattern) {
            New-Object PSObject -Property @{ Id = $p.ProcessId; Port = [int]$Matches[1] }
        }
    }
}

function Start-FoxWikiServer {
    <# .SYNOPSIS
    Khoi dong server wiki chay nen. Tra ve cong dang phuc vu, hoac 0 neu that bai. #>
    param([int]$Port, [switch]$PortGiven)
    $running = @(Get-FoxWikiServer) | Select-Object -First 1
    if ($running) {
        if ($PortGiven -and $running.Port -ne $Port) {
            Write-Host "Server dang chay o cong $($running.Port). Go fw -stop truoc khi doi cong." -ForegroundColor Yellow
            return 0
        }
        Write-Host "Server dang chay: http://127.0.0.1:$($running.Port)/FOX_WIKI.html"
        return $running.Port
    }
    if (Get-NetTCPConnection -LocalPort $Port -State Listen -ErrorAction SilentlyContinue) {
        Write-Host "Cong $Port dang ban. Chon cong khac, vi du: fw -serve -port $($Port + 1)" -ForegroundColor Yellow
        return 0
    }
    $script = (Join-Path (Get-FoxRoot) 'tools\foxsc.ps1').Replace("'", "''")
    $command = ". '$script'; Start-FoxWikiServerLoop -Port $Port"
    $process = Start-Process powershell.exe -ArgumentList "-NoProfile -Command `"$command`"" `
        -WorkingDirectory $env:TEMP -WindowStyle Hidden -PassThru
    # Cho toi khi server that su nghe cong
    for ($i = 0; $i -lt 50 -and -not $process.HasExited; $i++) {
        if (Get-NetTCPConnection -LocalPort $Port -State Listen -ErrorAction SilentlyContinue) {
            Write-Host "Server dang chay: http://127.0.0.1:$Port/FOX_WIKI.html" -ForegroundColor Green
            return $Port
        }
        Start-Sleep -Milliseconds 200
    }
    if (-not $process.HasExited) { Stop-Process -Id $process.Id -Force -ErrorAction SilentlyContinue }
    Write-Host "Khong khoi dong duoc server o cong $Port. Thu cong khac bang -port." -ForegroundColor Red
    return 0
}

function Get-FoxTailscaleServe {
    <# .SYNOPSIS
    Doc cau hinh tailscale serve: Empty, Ours (chi proxy vao cac cong cho truoc) va Url. #>
    param([int[]]$Ports)
    $json = (tailscale serve status --json) -join "`n"
    if ($LASTEXITCODE -ne 0) { throw 'Khong doc duoc tailscale serve status' }
    $config = $json | ConvertFrom-Json
    $keys = @($config.PSObject.Properties | ForEach-Object { $_.Name })
    $targets = @()
    $url = $null
    if ($config.Web) {
        foreach ($site in $config.Web.PSObject.Properties) {
            foreach ($handler in $site.Value.Handlers.PSObject.Properties) {
                $targets += "$($handler.Value.Proxy)"
            }
            $url = 'https://' + ($site.Name -replace ':443$', '') + '/'
        }
    }
    $allowed = @($Ports | ForEach-Object { "http://127.0.0.1:$_" })
    $foreign = @($targets | Where-Object { $allowed -notcontains $_.TrimEnd('/') })
    $otherKeys = @($keys | Where-Object { 'TCP', 'Web' -notcontains $_ })
    $tcpCount = 0
    if ($config.TCP) { $tcpCount = @($config.TCP.PSObject.Properties).Count }
    New-Object PSObject -Property @{
        Empty = ($keys.Count -eq 0)
        Ours  = ($targets.Count -gt 0 -and $foreign.Count -eq 0 -and $otherKeys.Count -eq 0 -and $tcpCount -le 1)
        Url   = $url
    }
}

function Get-FoxSharedPortFile {
    <# .SYNOPSIS
    File ghi nho cong da chia se qua Tailscale, de fw -stop go dung ke ca sau khi khoi dong lai may. #>
    Join-Path $env:LOCALAPPDATA 'foxwiki-tailscale-port.txt'
}

function Start-FoxWikiTailscale {
    <# .SYNOPSIS
    Chia se server wiki trong tailnet bang tailscale serve. #>
    param([int]$Port, [switch]$PortGiven)
    $Port = Start-FoxWikiServer -Port $Port -PortGiven:$PortGiven
    if (-not $Port) { return }
    if (-not (Get-Command tailscale -ErrorAction SilentlyContinue)) {
        Write-Host "Khong tim thay tailscale trong PATH, chua chia se duoc." -ForegroundColor Yellow
        return
    }
    try {
        $state = Get-FoxTailscaleServe -Ports $Port
        if (-not $state.Empty -and -not $state.Ours) {
            Write-Host "tailscale serve dang co cau hinh khac, khong ghi de. Xem: tailscale serve status" -ForegroundColor Yellow
            return
        }
        Set-Content -LiteralPath (Get-FoxSharedPortFile) -Value $Port
        # Cu phap theo "tailscale serve --help" ban 1.102.4. --bg: chay nen
        tailscale serve --bg "http://127.0.0.1:$Port"
        if ($LASTEXITCODE -ne 0) {
            Write-Host "tailscale serve that bai (xem thong bao o tren)." -ForegroundColor Red
            return
        }
        $state = Get-FoxTailscaleServe -Ports $Port
    } catch {
        Write-Host "Loi khi goi tailscale: $($_.Exception.Message)" -ForegroundColor Red
        return
    }
    if ($state.Url) { Write-Host "URL tailnet: $($state.Url)" -ForegroundColor Green }
    else { Write-Host "Chua lay duoc URL, xem: tailscale serve status" -ForegroundColor Yellow }
    Write-Host "Dang chia se trong tailnet. Go fw -stop khi xong."
}

function Stop-FoxWiki {
    <# .SYNOPSIS
    Dung server wiki va go cau hinh tailscale serve cua no. #>
    $did = $false
    $servers = @(Get-FoxWikiServer)
    $ports = @(8099) + @($servers | ForEach-Object { $_.Port })
    $portFile = Get-FoxSharedPortFile
    if (Test-Path -LiteralPath $portFile) { $ports += [int](Get-Content -LiteralPath $portFile -TotalCount 1) }

    # Go chia se truoc, roi moi tat server
    if (Get-Command tailscale -ErrorAction SilentlyContinue) {
        try {
            $state = Get-FoxTailscaleServe -Ports $ports
            if ($state.Ours) {
                tailscale serve reset
                if ($LASTEXITCODE -ne 0) { throw 'tailscale serve reset that bai' }
                Write-Host "Da go chia se tailnet."
                Remove-Item -LiteralPath $portFile -ErrorAction SilentlyContinue
                $did = $true
            } elseif (-not $state.Empty -and (Test-Path -LiteralPath $portFile)) {
                # reset xoa TAT CA, nen khong tu chay khi co cau hinh khac
                Write-Host "tailscale serve co ca cau hinh khac, khong tu go. Xem: tailscale serve status" -ForegroundColor Yellow
                $did = $true
            }
        } catch {
            Write-Host "Khong go duoc tailscale serve: $($_.Exception.Message). Kiem tra: tailscale serve status" -ForegroundColor Yellow
            $did = $true
        }
    }
    foreach ($s in $servers) {
        try {
            Stop-Process -Id $s.Id -Force -ErrorAction Stop
            Write-Host "Da tat server cong $($s.Port) (PID $($s.Id))."
        } catch {
            Write-Host "Khong tat duoc PID $($s.Id): $($_.Exception.Message)" -ForegroundColor Yellow
        }
        $did = $true
    }
    if (-not $did) { Write-Host "Khong co gi dang chay." }
}

function Get-FoxWikiStatus {
    <# .SYNOPSIS
    Mot dong trang thai: dang chia se trong tailnet, chi chay server local, hay khong chay. #>
    param([int]$Port)
    $running = @(Get-FoxWikiServer) | Select-Object -First 1
    if ($running) { $Port = $running.Port }
    $listening = [bool](Get-NetTCPConnection -LocalAddress 127.0.0.1 -LocalPort $Port -State Listen -ErrorAction SilentlyContinue)
    $note = ''
    if (Get-Command tailscale -ErrorAction SilentlyContinue) {
        try {
            $ports = @($Port)
            $portFile = Get-FoxSharedPortFile
            if (Test-Path -LiteralPath $portFile) { $ports += [int](Get-Content -LiteralPath $portFile -TotalCount 1) }
            $share = Get-FoxTailscaleServe -Ports $ports
            if ($share.Ours) {
                # Chia se van con sau khi khoi dong lai may, du server da tat
                if (-not $listening) { $note = ' (server local KHONG chay, go fw -tailscale de bat lai)' }
                return "dang chia se trong tailnet: $($share.Url)$note"
            }
        } catch { $note = ' (khong kiem tra duoc tailscale)' }
    }
    if ($listening) { return "chi chay server local$note" }
    return "khong chay$note"
}

function Show-FoxWikiMenu {
    <# .SYNOPSIS
    In menu cac che do cua Foxwiki va trang thai hien tai. #>
    param([int]$Port)
    Write-Host "Foxwiki - chon che do:"
    Write-Host "  fw -serve        Bat server 127.0.0.1:8099 (chi may nay)"
    Write-Host "  fw -tailscale    Chia se trong tailnet"
    Write-Host "  fw -stop         Tat server va chia se"
    Write-Host "  fw -browser      Mo bang trinh duyet mac dinh"
    Write-Host "  fw -src          Mo ma nguon HTML trong VS Code de sua"
    $status = 'khong ro'
    try { $status = Get-FoxWikiStatus -Port $Port } catch { }
    Write-Host "Trang thai: $status"
}

function Foxwiki {
    <# .SYNOPSIS
    Menu wiki. -serve, -tailscale, -stop, -browser, -src, -port <so>. #>
    param([switch]$browser, [switch]$serve, [switch]$tailscale, [switch]$stop, [switch]$src, [int]$port = 8099)
    if ($stop) {
        Stop-FoxWiki
        return
    }
    if (-not ($browser -or $serve -or $tailscale -or $src)) {
        Show-FoxWikiMenu -Port $port
        return
    }
    $wiki = Join-Path (Get-FoxRoot) 'FOX_WIKI.html'
    if (-not (Test-Path -LiteralPath $wiki -PathType Leaf)) {
        Write-Host "Khong tim thay $wiki" -ForegroundColor Yellow
        return
    }
    $given = $PSBoundParameters.ContainsKey('port')
    if ($tailscale) {
        Start-FoxWikiTailscale -Port $port -PortGiven:$given
        return
    }
    if ($serve) {
        $null = Start-FoxWikiServer -Port $port -PortGiven:$given
        return
    }
    if ($browser) {
        Invoke-Item -LiteralPath $wiki
        return
    }
    # Dang file:///C:/... de dan vao trinh duyet
    Write-Host ([Uri]$wiki).AbsoluteUri
    if (-not (Get-Command code -ErrorAction SilentlyContinue)) {
        Write-Host "Khong tim thay lenh code (VS Code). Dung: fw -browser" -ForegroundColor Yellow
        return
    }
    code --reuse-window $wiki
    # CLI cua VS Code khong chay duoc lenh cua extension, nen nguoi dung tu bat preview
    Write-Host "Bat preview: bam nut Show Preview o goc tren ben phai editor,"
    Write-Host "hoac Ctrl+Shift+P > Live Preview: Show Preview (Internal Browser)"
}

# ============================================================
# Log
# ============================================================

function Foxlog {
    <# .SYNOPSIS
    Xem run\logs\latest.log. -f theo doi, -e chi ERROR/WARN, <chuoi> loc tu khoa, -crash mo crash report. #>
    param([string]$keyword, [switch]$f, [switch]$e, [switch]$crash)
    $root = Get-FoxRoot
    if ($crash) {
        $report = Get-ChildItem -LiteralPath (Join-Path $root 'run\crash-reports') -File -ErrorAction SilentlyContinue |
            Sort-Object LastWriteTime -Descending | Select-Object -First 1
        if ($report) { Open-FoxFile $report.FullName }
        else { Write-Host "Khong co crash report nao." }
        return
    }
    $log = Join-Path $root 'run\logs\latest.log'
    if (-not (Test-Path -LiteralPath $log)) {
        Write-Host "Chua co $log (chay Foxrun truoc)."
        return
    }
    $filter = {
        (-not $e -or $_ -cmatch 'ERROR|WARN') -and
        (-not $keyword -or $_.IndexOf($keyword, [StringComparison]::OrdinalIgnoreCase) -ge 0)
    }
    if ($f) {
        Write-Host "Dang theo doi log, nhan Ctrl+C de dung."
        Get-Content -LiteralPath $log -Encoding UTF8 -Tail 40 -Wait | Where-Object $filter
    } elseif ($e -or $keyword) {
        # Khi loc thi tim tren toan bo file
        Get-Content -LiteralPath $log -Encoding UTF8 | Where-Object $filter
    } else {
        Get-Content -LiteralPath $log -Encoding UTF8 -Tail 40
    }
}

# ============================================================
# Git
# ============================================================

function Foxgit {
    <# .SYNOPSIS
    Khong tham so: trang thai gon. Co chuoi: add + commit + push. -log: 10 commit gan nhat. #>
    param([string]$message, [switch]$log)
    $root = Get-FoxRoot
    if ($args.Count -gt 0) {
        Write-Host "Thong diep commit phai nam trong dau nhay: Foxgit `"noi dung commit`"" -ForegroundColor Yellow
        return
    }
    if ($log) {
        git -C $root log --oneline -n 10
        return
    }
    if ($PSBoundParameters.ContainsKey('message')) {
        if (-not $message.Trim()) {
            Write-Host "Thong diep commit dang rong." -ForegroundColor Yellow
            return
        }
        git -C $root add -A
        if ($LASTEXITCODE -ne 0) { return }
        # PowerShell 5.1 can escape dau nhay kep khi truyen cho chuong trinh ngoai
        git -C $root commit -m ($message -replace '"', '\"')
        if ($LASTEXITCODE -ne 0) { return }
        git -C $root push
        return
    }
    $branch = git -C $root rev-parse --abbrev-ref HEAD
    $changes = @(git -C $root status --porcelain --untracked-files=all)
    Write-Host "Nhanh      : $branch"
    Write-Host "So file doi: $($changes.Count)"
    $changes | ForEach-Object { Write-Host "  $_" }
}

# ============================================================
# Thu muc
# ============================================================

function Foxmc {
    <# .SYNOPSIS
    Mo thu muc run\ cua ban dev trong Explorer. #>
    $run = Join-Path (Get-FoxRoot) 'run'
    if (Test-Path -LiteralPath $run) { Start-Process explorer.exe -ArgumentList "`"$run`"" }
    else { Write-Host "Chua co thu muc run\ (chay Foxrun truoc)." }
}

function Foxcd {
    <# .SYNOPSIS
    Chuyen thu muc hien tai ve goc repo. #>
    Set-Location -LiteralPath (Get-FoxRoot)
}

# ============================================================
# Du phong
# ============================================================

function Foxsrcjar {
    <# .SYNOPSIS
    Giai nen sources jar cua Minecraft ra .gradle\mcsrc. #>
    $root = Get-FoxRoot
    $mc = Get-FoxProp 'minecraft_version'
    $maven = Join-Path $root '.gradle\loom-cache\minecraftMaven'
    $jars = @(Get-ChildItem -LiteralPath $maven -Recurse -File -Filter '*-sources.jar' -ErrorAction SilentlyContinue |
        Where-Object { $_.Name -like 'minecraft*' -and $_.Directory.Name -eq $mc })
    if ($jars.Count -eq 0) {
        Write-Host "Chua co sources jar cua Minecraft $mc. Chay Foxsrc (genSources) truoc." -ForegroundColor Yellow
        return
    }
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $dest = Join-Path $root '.gradle\mcsrc'
    # Giai nen vao thu muc tam, xong moi doi ten, de khong de lai ban do dang
    $work = "$dest.tmp"
    if (Test-Path -LiteralPath $work) { Remove-Item -LiteralPath $work -Recurse -Force }
    New-Item -ItemType Directory -Force -Path $work | Out-Null
    $prefix = [IO.Path]::GetFullPath($work) + '\'
    try {
        foreach ($jar in $jars) {
            Write-Host "Giai nen $($jar.Name) ..."
            $zip = [IO.Compression.ZipFile]::OpenRead($jar.FullName)
            try {
                foreach ($entry in $zip.Entries) {
                    if (-not $entry.Name.EndsWith('.java')) { continue }
                    $target = [IO.Path]::GetFullPath((Join-Path $work $entry.FullName))
                    if (-not $target.StartsWith($prefix, [StringComparison]::OrdinalIgnoreCase)) { continue }
                    [IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($target)) | Out-Null
                    [IO.Compression.ZipFileExtensions]::ExtractToFile($entry, $target, $true)
                }
            } finally { $zip.Dispose() }
        }
        if (Test-Path -LiteralPath $dest) { Remove-Item -LiteralPath $dest -Recurse -Force -ErrorAction Stop }
        Move-Item -LiteralPath $work -Destination $dest -ErrorAction Stop
        Write-Host "Xong: $dest" -ForegroundColor Green
    } catch {
        Write-Host "Giai nen that bai: $($_.Exception.Message)" -ForegroundColor Red
    }
}

function Foxtag {
    <# .SYNOPSIS
    Tao git tag v<version> theo phien ban mod trong gradle.properties (khong push). #>
    $version = Get-FoxProp 'version'
    if ($version -eq '(khong ro)') {
        Write-Host "Khong doc duoc version trong gradle.properties." -ForegroundColor Yellow
        return
    }
    $root = Get-FoxRoot
    $tag = "v$version"
    if (git -C $root tag --list $tag) {
        Write-Host "Tag $tag da ton tai." -ForegroundColor Yellow
        return
    }
    git -C $root tag $tag
    if ($LASTEXITCODE -eq 0) { Write-Host "Da tao tag $tag. Day len bang: git push origin $tag" }
}

function Foxbak {
    <# .SYNOPSIS
    Nen repo (bo build, run, .gradle) thanh zip co dau thoi gian, dat canh thu muc repo. #>
    $root = Get-FoxRoot
    Add-Type -AssemblyName System.IO.Compression
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
    $zipPath = Join-Path (Split-Path $root -Parent) "$(Split-Path $root -Leaf)_$stamp.zip"
    $skip = 'build', 'run', '.gradle'
    $files = Get-ChildItem -LiteralPath $root -Force |
        Where-Object { $skip -notcontains $_.Name } |
        ForEach-Object {
            if ($_.PSIsContainer) { Get-FoxTreeItems $_.FullName | Where-Object { -not $_.PSIsContainer } }
            else { $_ }
        }
    $zip = [IO.Compression.ZipFile]::Open($zipPath, [IO.Compression.ZipArchiveMode]::Create)
    try {
        foreach ($file in $files) {
            $name = $file.FullName.Substring($root.Length + 1).Replace('\', '/')
            try { [IO.Compression.ZipFileExtensions]::CreateEntryFromFile($zip, $file.FullName, $name) | Out-Null }
            catch { Write-Host "Bo qua (khong doc duoc): $name" -ForegroundColor Yellow }
        }
    } finally { $zip.Dispose() }
    Write-Host "Da tao $zipPath ($(Format-FoxSize (Get-Item -LiteralPath $zipPath).Length))" -ForegroundColor Green
}

# ============================================================
# Tro giup
# ============================================================

function Foxhelp {
    <# .SYNOPSIS
    In bang tro giup cac lenh Fox. "Foxhelp all" de xem ca nhom du phong. #>
    param([string]$mode)
    $all = $mode -eq 'all'

    # Moi dong: ten, chu tat, mo ta, ghi chu phu
    $groups = [ordered]@{
        'Window' = @(
            @('Foxadmin', 'fa', 'Mo PowerShell quyen Admin tai thu muc hien tai', ''),
            @('Foxkill', 'fk', 'Tat Gradle daemon va java cua repo dang treo', '-list: chi liet ke, khong tat'),
            @('Foxexp', 'fe', 'Mo thu muc hien tai trong File Explorer', ''),
            @('Foxsnip', '', 'Mo Snip & Sketch', ''),
            @('Foxaudio', '', 'Mo bang Sound cua Windows', ''),
            @('Foxtemp', '', 'Don %TEMP% va cache Gradle cu', '-size: chi bao dung luong, khong xoa')
        )
        'Claude' = @(
            @('Foxclaude', 'fcc', 'Mo Claude Code tai goc repo', '-name <ten>: dat ten, hien trong Foxstat | -c: tiep tuc phien gan nhat'),
            @('Foxses', 'fse', 'Lich su phien Claude Code cua du an', '<so>: mo lai phien do | -all: hien tat ca'),
            @('Foxctx', '', 'In boi canh du an de dan vao agent', 'Foxctx | clip: chep thang vao clipboard'),
            @('Foxmd', '', 'Mo CLAUDE.md (tao neu chua co)', ''),
            @('Foxdoctor', '', 'Chay claude doctor', '')
        )
        'He thong' = @(
            @('Foxver', 'fv', 'In phien ban MC, Fabric, Gradle, JDK, Git, Claude', ''),
            @('Foxenv', '', 'Kiem tra JAVA_HOME, java, RAM, o C', ''),
            @('Foxstat', '', 'Xem git, claude, gradle, minecraft dang chay', ''),
            @('Foxup', '', 'Cap nhat VS Code, Blockbench, Git, Claude', '-check: chi xem, khong cai'),
            @('Foxset', '', 'Mo file cau hinh', '-profile | -vscode | -gradle; khong tham so: in duong dan'),
            @('Foxdoc', '', 'Mo README.md va HANDOVER_AI.md', '')
        )
        'Build & chay' = @(
            @('Foxbuild', 'fb', 'Build mod (gradlew build)', ''),
            @('Foxrun', 'fr', 'Chay Minecraft dev (gradlew runClient)', '-clean: hoi xac nhan roi xoa run\, mat world va config'),
            @('Foxclean', '', 'Xoa build\ va .gradle\ (co hoi xac nhan)', '')
        )
        'Ma nguon Minecraft' = @(
            @('Foxsrc', 'fs', 'Sinh ma nguon MC (gradlew genSources)', ''),
            @('Foxfind', 'ff', 'Tim chuoi trong ma nguon MC', '-c: chi tim ten class'),
            @('Foxwiki', 'fw', 'Menu wiki va trang thai (khong mo gi)', '-serve: server 127.0.0.1:8099 | -tailscale: chia se trong tailnet | -stop: tat | -browser: trinh duyet | -src: sua ma nguon')
        )
        'Log' = @(
            , @('Foxlog', 'flg', 'In 40 dong cuoi latest.log', '-f: theo doi | -e: ERROR/WARN | <chuoi>: loc | -crash: crash report moi nhat')
        )
        'Git' = @(
            , @('Foxgit', 'fg', 'Xem trang thai git gon', '"noi dung": add -A + commit + push | -log: 10 commit gan nhat')
        )
        'Thu muc' = @(
            @('Foxmc', '', 'Mo thu muc run\ trong Explorer', ''),
            @('Foxcd', 'fcd', 'Chuyen ve goc repo', '')
        )
    }
    if ($all) {
        $groups['Du phong'] = @(
            @('Foxsrcjar', '', 'Giai nen sources jar cua MC ra .gradle\mcsrc', ''),
            @('Foxtag', '', 'Tao git tag theo phien ban mod', ''),
            @('Foxbak', '', 'Nen repo thanh zip co dau thoi gian', 'bo build\, run\, .gradle\')
        )
    }

    Write-Host ""
    Write-Host "Fox commands - repo: $(Get-FoxRoot)"
    foreach ($title in $groups.Keys) {
        Write-Host ""
        Write-Host "-- $title --" -ForegroundColor Cyan
        foreach ($row in $groups[$title]) {
            Write-Host ("{0,-11} {1,-5} {2}" -f $row[0], $row[1], $row[2])
            if ($row[3]) { Write-Host ((' ' * 20) + "($($row[3]))") -ForegroundColor DarkGray }
        }
    }
    Write-Host ""
    if (-not $all) { Write-Host "Bang thu gon. Go Foxhelp all de xem day du" }
}

# ============================================================
# Banner khi mo terminal
# ============================================================

function Test-FoxInteractiveArgs {
    <# .SYNOPSIS
    Xet tham so khoi dong cua powershell.exe: $true neu day la phien de nguoi dung go lenh. #>
    param([string[]]$CommandLine)
    $noExit = $false
    # Phan tu dau la duong dan chuong trinh
    for ($i = 1; $i -lt $CommandLine.Count; $i++) {
        $arg = $CommandLine[$i]
        if ($arg -notmatch '^[-/].') { return $noExit }   # tham so tran = lenh can chay
        $n = $arg.Substring(1).ToLower()
        # PowerShell cho phep viet tat ten tham so
        if ($n.Length -ge 4 -and 'noninteractive'.StartsWith($n)) { return $false }
        elseif ($n.Length -ge 3 -and 'noexit'.StartsWith($n)) { $noExit = $true }
        elseif ($n.Length -ge 3 -and ('nologo'.StartsWith($n) -or 'noprofile'.StartsWith($n))) { }
        elseif ($n -eq 'sta' -or $n -eq 'mta') { }
        elseif ($n -eq 'ep' -or ($n.Length -ge 2 -and 'executionpolicy'.StartsWith($n))) { $i++ }
        elseif ('windowstyle'.StartsWith($n)) { $i++ }
        else {
            # -Command, -File, -EncodedCommand...: chi la tuong tac neu co -NoExit
            # (vi du terminal cua VS Code). Phan con lai la noi dung lenh, khong xet.
            return $noExit
        }
    }
    return $true
}

function Show-FoxBanner {
    <# .SYNOPSIS
    In banner khi mo terminal. Im lang neu co FOX_NO_BANNER hoac phien khong tuong tac. #>
    try {
        if (Test-Path Env:\FOX_NO_BANNER) { return }
        if (-not [Environment]::UserInteractive) { return }
        if ([Console]::IsInputRedirected -or [Console]::IsOutputRedirected) { return }
        if (-not (Test-FoxInteractiveArgs ([Environment]::GetCommandLineArgs()))) { return }

        $root = (Get-FoxRoot).TrimEnd('\') + '\'
        $location = Get-Location
        $here = $location.ProviderPath.TrimEnd('\') + '\'
        if ($location.Provider.Name -eq 'FileSystem' -and
            $here.StartsWith($root, [StringComparison]::OrdinalIgnoreCase)) {
            Foxhelp
            Write-Host ""
            Foxstat
        } else {
            Write-Host "Fox commands san sang. Go Foxhelp de xem bang."
        }
    } catch { }   # banner khong duoc lam hong viec mo terminal
}

# ============================================================
# Alias
# ============================================================
$foxAliases = @{
    fa = 'Foxadmin'; fk = 'Foxkill';  fe = 'Foxexp';  fcc = 'Foxclaude'
    fv = 'Foxver';   fb = 'Foxbuild'; fr = 'Foxrun';  fs = 'Foxsrc'
    ff = 'Foxfind';  flg = 'Foxlog';  fg = 'Foxgit';  fcd = 'Foxcd'
    fw = 'Foxwiki';  fse = 'Foxses'
}
foreach ($name in $foxAliases.Keys) {
    Set-Alias -Name $name -Value $foxAliases[$name] -Scope Global -Option AllScope -Force
}
Remove-Variable foxAliases, name
