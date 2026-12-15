# Starts everything MediMatch needs on this computer: Docker, MongoDB, Ollama, the API and the website.
# Double-click start.bat, or run: powershell -ExecutionPolicy Bypass -File start.ps1
# Anything already running is left as it is, so running this twice is safe.

# Docker and Ollama print progress to stderr, which Windows PowerShell would treat as a failure.
# Every step checks its own result instead.
$ErrorActionPreference = 'Continue'
$Root = $PSScriptRoot
$Python = Join-Path $env:USERPROFILE 'anaconda3\envs\medi\python.exe'
$DockerDesktop = Join-Path $env:LOCALAPPDATA 'Programs\DockerDesktop\Docker Desktop.exe'
$OllamaApp = Join-Path $env:LOCALAPPDATA 'Programs\Ollama\ollama app.exe'

function Step($text) { Write-Host "`n> $text" -ForegroundColor Cyan }
function Ok($text) { Write-Host "  $text" -ForegroundColor Green }
function Fail($text) { Write-Host "  $text" -ForegroundColor Red; Read-Host 'Press Enter to close'; exit 1 }

function Wait-Until($what, $seconds, [scriptblock]$test) {
    for ($i = 0; $i -lt $seconds; $i += 2) {
        if (& $test) { return $true }
        Start-Sleep 2
    }
    Fail "$what did not start within $seconds seconds."
}

function Test-Port($port) {
    [bool](Get-NetTCPConnection -LocalPort $port -State Listen -ErrorAction SilentlyContinue)
}

function Test-Url($url) {
    try { Invoke-WebRequest $url -UseBasicParsing -TimeoutSec 3 | Out-Null; $true } catch { $false }
}

Write-Host 'MediMatch: starting everything' -ForegroundColor White
if (-not (Test-Path $Python)) { Fail "The medi Python was not found at $Python" }

Step 'Docker'
docker info *> $null
if ($LASTEXITCODE -ne 0) {
    if (-not (Test-Path $DockerDesktop)) { Fail 'Docker Desktop is not installed.' }
    Start-Process $DockerDesktop
    Wait-Until 'Docker' 180 { docker info *> $null; $LASTEXITCODE -eq 0 } | Out-Null
}
Ok 'Docker is running'

Step 'MongoDB (doctor search)'
Push-Location $Root
docker compose up -d mongo 2>&1 | Out-Null
Pop-Location
Wait-Until 'MongoDB' 90 { Test-Port 27018 } | Out-Null
Ok 'MongoDB is on port 27018'

Step 'Ollama (the AI models)'
if (-not (Test-Url 'http://localhost:11434/api/version')) {
    if (Test-Path $OllamaApp) { Start-Process $OllamaApp } else { Start-Process ollama -ArgumentList 'serve' -WindowStyle Hidden }
    Wait-Until 'Ollama' 60 { Test-Url 'http://localhost:11434/api/version' } | Out-Null
}
$models = (ollama list) -join "`n"
if ($models -notmatch 'bge-m3') {
    Write-Host '  Downloading the search model, once...'
    ollama pull hf.co/gpustack/bge-m3-GGUF:Q8_0
}
if ($models -notmatch '(?m)^medimatch') {
    Write-Host '  Building the assistant model, once...'
    ollama create medimatch -f (Join-Path $Root 'backend\models\Modelfile')
}
if ($models -notmatch 'qwen3-vl:4b-instruct') {
    Write-Host '  Downloading the model that reads prescriptions, about 3 GB'
    ollama pull qwen3-vl:4b-instruct-q4_K_M
}
Ok 'Ollama is ready'

Step 'Doctors in MongoDB'
$count = & $Python -c "from pymongo import MongoClient; print(MongoClient('mongodb://localhost:27018/?directConnection=true', serverSelectionTimeoutMS=5000)['medimatch']['doctors'].count_documents({}))" 2>$null
if ([int]"0$count" -eq 0) {
    Write-Host '  No doctors indexed yet. Indexing them now, which takes a few minutes, once...'
    Push-Location (Join-Path $Root 'backend')
    & $Python scripts\reindex_all.py
    Pop-Location
} else {
    Ok "$count doctors indexed"
}

Step 'Chamber plans for partner doctors'
Push-Location (Join-Path $Root 'backend')
& $Python scripts\make_partner_doctors.py --top-up 2>&1 | Select-Object -Last 1 | ForEach-Object { Write-Host "  $_" }
Pop-Location

Step 'API (port 8000)'
if (Test-Port 8000) {
    Ok 'Already running'
} else {
    $api = "Set-Location '$Root\backend'; `$host.UI.RawUI.WindowTitle = 'MediMatch API'; & '$Python' -m uvicorn app.main:app --host 0.0.0.0 --port 8000 --reload"
    Start-Process powershell -ArgumentList '-NoExit', '-Command', $api
    Wait-Until 'The API' 120 { Test-Url 'http://localhost:8000/health' } | Out-Null
    Ok 'Started in its own window'
}

Step 'Website (port 5173)'
if (Test-Port 5173) {
    Ok 'Already running'
} else {
    $web = "Set-Location '$Root\web'; `$host.UI.RawUI.WindowTitle = 'MediMatch website'; npm run dev"
    Start-Process powershell -ArgumentList '-NoExit', '-Command', $web
    Wait-Until 'The website' 90 { Test-Port 5173 } | Out-Null
    Ok 'Started in its own window'
}

# The public site: the built website and the API under /api on one free ngrok address.
# It runs only when .env has NGROK_DOMAIN, such as NGROK_DOMAIN=example.ngrok-free.app
$Domain = (Get-Content (Join-Path $Root '.env') -ErrorAction SilentlyContinue |
    Where-Object { $_ -match '^\s*NGROK_DOMAIN\s*=' } |
    Select-Object -First 1) -replace '^\s*NGROK_DOMAIN\s*=\s*', '' -replace '^https?://', '' -replace '[\s/"'']', ''
$Ngrok = Join-Path $env:LOCALAPPDATA 'ngrok\ngrok.exe'
if (-not (Test-Path $Ngrok)) { $Ngrok = 'ngrok' }

if ($Domain) {
    Step "Public site (https://$Domain)"
    if (Test-Port 4173) {
        Ok 'Already running'
    } else {
        Write-Host '  Building the website for the public address...'
        Push-Location (Join-Path $Root 'web')
        $env:VITE_API_BASE_URL = '/api'
        npm run build 2>&1 | Select-Object -Last 1 | ForEach-Object { Write-Host "  $_" }
        Remove-Item Env:VITE_API_BASE_URL
        Pop-Location
        $site = "Set-Location '$Root\web'; `$host.UI.RawUI.WindowTitle = 'MediMatch public site'; npm run preview"
        Start-Process powershell -ArgumentList '-NoExit', '-Command', $site
        Wait-Until 'The public site' 60 { Test-Port 4173 } | Out-Null
        Ok 'Website built and served on port 4173'
    }
    $ngrokConfig = Join-Path $env:LOCALAPPDATA 'ngrok\ngrok.yml'
    if (-not (Select-String -Quiet -Path $ngrokConfig -Pattern 'authtoken' -ErrorAction SilentlyContinue)) {
        Fail "ngrok is not signed in. Copy your token from dashboard.ngrok.com and run: & '$Ngrok' config add-authtoken YOUR_TOKEN"
    }
    if (Get-Process ngrok -ErrorAction SilentlyContinue) {
        Ok 'ngrok is already running'
    } else {
        $tunnel = "`$host.UI.RawUI.WindowTitle = 'MediMatch ngrok'; & '$Ngrok' http 4173 --url=https://$Domain"
        Start-Process powershell -ArgumentList '-NoExit', '-Command', $tunnel
        Wait-Until 'ngrok' 30 { Test-Url "https://$Domain/api/health" } | Out-Null
        Ok 'Anyone can open it now'
    }
}

# The adapter with a router is the Wi-Fi or cable one, not a virtual one such as WSL's
$ip = (Get-NetIPConfiguration -ErrorAction SilentlyContinue |
    Where-Object { $_.IPv4DefaultGateway -and $_.NetAdapter.Status -eq 'Up' } |
    Select-Object -First 1).IPv4Address.IPAddress

Write-Host "`nMediMatch is running" -ForegroundColor Green
Write-Host '  Website     http://localhost:5173'
Write-Host '  API         http://localhost:8000'
if ($Domain) {
    Write-Host "  Public site https://$Domain  (anyone, anywhere)"
    Write-Host "  Phone app   https://$Domain/api"
    if (-not (Select-String -Quiet -Path (Join-Path $Root 'mobile\env.json') -Pattern ([regex]::Escape($Domain)) -ErrorAction SilentlyContinue)) {
        Write-Host "  mobile\env.json does not use https://$Domain/api yet. Update it and rebuild the APK." -ForegroundColor Yellow
    }
} elseif ($ip) {
    Write-Host "  Phone app   http://${ip}:8000  (the phone must be on the same Wi-Fi)"
    if (-not (Test-Path (Join-Path $Root 'mobile\env.json')) -or -not (Select-String -Quiet -Path (Join-Path $Root 'mobile\env.json') -Pattern $ip)) {
        Write-Host "  This computer's address is $ip, which is not in mobile\env.json. Update it and rebuild the APK." -ForegroundColor Yellow
    }
}
Write-Host "`nTo stop, close the MediMatch windows."
Start-Process 'http://localhost:5173'
Read-Host "`nPress Enter to close this window"
