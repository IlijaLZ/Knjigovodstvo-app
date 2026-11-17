# Preuzima whisper.cpp (whisper-cli.exe) i model za glasovne komande na
# Windowsu u windows\whisper\. Build ih zatim kopira pored Kalkulino.exe.
#
#   powershell -ExecutionPolicy Bypass -File tool\preuzmi_whisper.ps1
#   powershell -ExecutionPolicy Bypass -File tool\preuzmi_whisper.ps1 -Model large-v3-turbo-q5_0
#
# Modeli (veći = tačniji i sporiji). Izmjereno na Intel i3-1115G4, komanda
# od 3 s: small-q5_1 ~3 s, large-v3-turbo-q5_0 ~9 s.
#   small-q5_1           ~190 MB  (podrazumijevano)
#   medium-q5_0          ~510 MB
#   large-v3-turbo-q5_0  ~550 MB  (tačniji; za jače računare)

param(
    [string]$Model = 'small-q5_1'
)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

$projekat = Split-Path -Parent $PSScriptRoot
$cilj = Join-Path $projekat 'windows\whisper'
New-Item -ItemType Directory -Force $cilj | Out-Null

# 1. whisper-cli.exe sa zvaničnog GitHub izdanja whisper.cpp
$cli = Join-Path $cilj 'whisper-cli.exe'
if (Test-Path $cli) {
    Write-Host "whisper-cli.exe već postoji."
} else {
    # Stabilna izdanja (v1.x) nemaju gotove pakete; oni su u automatskim
    # build izdanjima (bNNNN), pa se uzima najnovije koje ima Windows paket.
    $izdanja = Invoke-RestMethod 'https://api.github.com/repos/ggml-org/whisper.cpp/releases?per_page=20' `
        -Headers @{ 'User-Agent' = 'kalkulino-preuzimanje' }
    $izdanje = $null
    $paket = $null
    foreach ($i in $izdanja) {
        $paket = $i.assets | Where-Object { $_.name -eq 'whisper-bin-x64.zip' } | Select-Object -First 1
        if ($paket) { $izdanje = $i; break }
    }
    if (-not $paket) { throw 'Nijedno novije izdanje whisper.cpp nema whisper-bin-x64.zip.' }
    Write-Host "Preuzimam whisper.cpp $($izdanje.tag_name)..."
    $privremeno = Join-Path ([IO.Path]::GetTempPath()) ("whisper_" + [Guid]::NewGuid())
    New-Item -ItemType Directory -Force $privremeno | Out-Null
    try {
        $zip = Join-Path $privremeno 'whisper.zip'
        Invoke-WebRequest $paket.browser_download_url -OutFile $zip -UseBasicParsing
        Expand-Archive $zip -DestinationPath (Join-Path $privremeno 'x')
        $exe = Get-ChildItem (Join-Path $privremeno 'x') -Recurse -Filter 'whisper-cli.exe' | Select-Object -First 1
        if (-not $exe) { throw 'U arhivi nema whisper-cli.exe.' }
        # exe + .dll fajlovi iz istog foldera
        Get-ChildItem $exe.DirectoryName -File |
            Where-Object { $_.Name -eq 'whisper-cli.exe' -or $_.Extension -eq '.dll' } |
            Copy-Item -Destination $cilj
    } finally {
        Remove-Item -Recurse -Force $privremeno
    }
}

# 2. Model sa zvaničnog Hugging Face repozitorija whisper.cpp
$modelFajl = Join-Path $cilj "ggml-$Model.bin"
if (Test-Path $modelFajl) {
    Write-Host "Model ggml-$Model.bin već postoji."
} else {
    # Samo jedan model u folderu, da aplikacija ne uzme pogrešan.
    Get-ChildItem $cilj -Filter 'ggml-*.bin' | Remove-Item
    Write-Host "Preuzimam model ggml-$Model.bin (nekoliko stotina MB)..."
    $url = "https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-$Model.bin"
    Invoke-WebRequest $url -OutFile "$modelFajl.dio" -UseBasicParsing
    Move-Item "$modelFajl.dio" $modelFajl
}

Write-Host ""
Write-Host "Gotovo: $cilj"
Write-Host "Ponovo napravi aplikaciju (flutter run / flutter build windows) da se Whisper kopira pored Kalkulino.exe."
