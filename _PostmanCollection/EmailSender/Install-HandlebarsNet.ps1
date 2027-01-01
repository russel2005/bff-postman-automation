# Script di installazione automatica per Handlebars.Net
# Compatibile con PowerShell 5.1 e .NET Standard 2.0

# Configurazione
$nugetFolder = ".\lib"  # Cambiato da packages a lib
$requiredPackages = @(
    @{
        Name = "Handlebars.Net"
        Version = "2.1.6"
    },
    @{
        Name = "Handlebars.Net.Helpers.Core"
        Version = "2.5.0"
    },
    @{
        Name = "Handlebars.Net.Helpers"
        Version = "2.5.0"
    },
    @{
        Name = "Stef.Validation"
        Version = "0.1.1"
    }

    Stef.Validation
)

# Funzione per verificare se un pacchetto è già installato
function Test-PackageInstalled {
    param (
        [string]$PackageName,
        [string]$Version
    )
    
    $packagePath = Join-Path $nugetFolder $PackageName
    if (Test-Path $packagePath) {
        $installedVersion = (Get-ChildItem $packagePath -Filter "*.nupkg" | Select-Object -First 1).Name -replace "$PackageName\.", "" -replace "\.nupkg", ""
        return $installedVersion -eq $Version
    }
    return $false
}

# Funzione per installare un pacchetto NuGet
function Install-NuGetPackage {
    param (
        [string]$PackageName,
        [string]$Version
    )
    
    $packagePath = Join-Path $nugetFolder $PackageName
    if (Test-Path $packagePath) {
        Write-Host "Package $PackageName already exists, skipping download..." -ForegroundColor Yellow
        return
    }

    Write-Host "Downloading $PackageName version $Version..." -ForegroundColor Cyan
    $url = "https://www.nuget.org/api/v2/package/$PackageName/$Version"
    $zipPath = Join-Path $nugetFolder "$PackageName.zip"
    
    try {
        Invoke-WebRequest -Uri $url -OutFile $zipPath
        Expand-Archive -Path $zipPath -DestinationPath $packagePath -Force
        Remove-Item -Path $zipPath -Force
        Write-Host "Successfully downloaded and extracted $PackageName" -ForegroundColor Green
    }
    catch {
        Write-Host ("Failed to download " + $PackageName + ": " + $_) -ForegroundColor Red
        throw
    }
}

# Funzione per caricare un assembly
function Load-Assembly {
    param (
        [string]$PackageName
    )
    
    # Gestione speciale per Handlebars.Net
    $dllName = if ($PackageName -eq "Handlebars.Net") { "Handlebars.dll" } else { "$PackageName.dll" }
    
    # Cerca il file DLL nella struttura delle cartelle di NuGet
    $assemblyPath = Get-ChildItem -Path $nugetFolder -Recurse -Filter $dllName | 
        Where-Object { $_.FullName -like "*\lib\netstandard2.0\*" } | 
        Select-Object -First 1

    if ($assemblyPath) {
        try {
            Write-Host "Loading $dllName from $($assemblyPath.FullName)..." -ForegroundColor Yellow
            Add-Type -Path $assemblyPath.FullName -ErrorAction Stop
            Write-Host "Successfully loaded $dllName" -ForegroundColor Green
        }
        catch {
            Write-Host "Failed to load $dllName" -ForegroundColor Red
            Write-Host "Error: $($_.Exception.Message)" -ForegroundColor Red
            if ($_.Exception.LoaderExceptions) {
                Write-Host "Loader Exceptions:" -ForegroundColor Red
                $_.Exception.LoaderExceptions | ForEach-Object {
                    Write-Host "  - $($_.Message)" -ForegroundColor Red
                }
            }
            Write-Host "Assembly Path: $($assemblyPath.FullName)" -ForegroundColor Yellow
            Write-Host "Assembly Exists: $(Test-Path $assemblyPath.FullName)" -ForegroundColor Yellow
            Write-Host "Assembly Version: $([System.Reflection.AssemblyName]::GetAssemblyName($assemblyPath.FullName).Version)" -ForegroundColor Yellow
            exit 1
        }
    }
    else {
        Write-Host "Could not find $dllName in the lib folder structure" -ForegroundColor Red
        Write-Host "Searching in: $nugetFolder" -ForegroundColor Yellow
        Get-ChildItem -Path $nugetFolder -Recurse | ForEach-Object { Write-Host $_.FullName }
        exit 1
    }
}

# Main script
Write-Host "Starting Handlebars.Net installation..." -ForegroundColor Cyan

# Crea cartella lib se non esiste
if (-not (Test-Path $nugetFolder)) {
    Write-Host "Creating lib directory..." -ForegroundColor Yellow
    New-Item -ItemType Directory -Force -Path $nugetFolder | Out-Null
}

# Installa i pacchetti necessari
foreach ($package in $requiredPackages) {
    if (-not (Test-PackageInstalled -PackageName $package.Name -Version $package.Version)) {
        Install-NuGetPackage -PackageName $package.Name -Version $package.Version
    }
    else {
        Write-Host "$($package.Name) version $($package.Version) is already installed" -ForegroundColor Green
    }
}

# Carica gli assembly
Write-Host "`nLoading assemblies..." -ForegroundColor Cyan
Load-Assembly -PackageName "Handlebars.Net"

# Verifica l'installazione
Write-Host "`nVerifying installation..." -ForegroundColor Cyan
try {
    $handlebarsContext = [HandlebarsDotNet.Handlebars]::Create()
    $testTemplate = $handlebarsContext.Compile("Hello {{name}}!")
    $result = $testTemplate.Invoke(@{ name = "World" })
    if ($result -eq "Hello World!") {
        Write-Host "Handlebars.Net installation verified successfully!" -ForegroundColor Green
    }
    else {
        Write-Host "Handlebars.Net installation verification failed" -ForegroundColor Red
        exit 1
    }
}
catch {
    Write-Host "Handlebars.Net installation verification failed" -ForegroundColor Red
    Write-Host "Error: $($_.Exception.Message)" -ForegroundColor Red
    if ($_.Exception.LoaderExceptions) {
        Write-Host "Loader Exceptions:" -ForegroundColor Red
        $_.Exception.LoaderExceptions | ForEach-Object {
            Write-Host "  - $($_.Message)" -ForegroundColor Red
        }
    }
    exit 1
}

Write-Host "`nInstallation completed successfully!" -ForegroundColor Green
Write-Host "You can now use Handlebars.Net in your PowerShell scripts." 
