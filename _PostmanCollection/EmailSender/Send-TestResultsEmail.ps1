# Send-TestResultsEmail.ps1
#Requires -Version 5.1

param(
    [Parameter(Mandatory = $true)]
    [string]$JsonDataPath,
    
    [Parameter(Mandatory = $true)]
    [string]$TemplateFilePath,
    
    [Parameter(Mandatory = $true)]
    [string]$RecipientsPath,
    
    [Parameter(Mandatory = $true)]
    [string]$SmtpServer,
    
    [Parameter(Mandatory = $true)]
    [int]$SmtpPort,
    
    [Parameter(Mandatory = $true)]
    [string]$FromAddress,
    
    [Parameter(Mandatory = $false)]
    [string]$Subject = "Test Results Report",
    
    [Parameter(Mandatory = $false)]
    [System.Management.Automation.PSCredential]$SmtpCredentials,
    
    [Parameter(Mandatory = $false)]
    [switch]$UseSSL,
    
    [Parameter(Mandatory = $false)]
    [string]$OutputHtmlPath = "email_output.html",

    [Parameter(Mandatory = $false)]
    [switch]$SkipEmailSend
)

# Load required libraries
$scriptPath = Split-Path -Parent $MyInvocation.MyCommand.Path
$libPath = Join-Path $scriptPath "lib"

# Function to load an assembly
function Load-Assembly {
    param (
        [string]$PackageName
    )
    
    # Special handling for Handlebars.Net
    $dllName = if ($PackageName -eq "Handlebars.Net") { "Handlebars.dll" } 
    elseif ($PackageName -eq "Handlebars.Net.Helpers.Core") { "HandlebarsDotNet.Helpers.Core.dll" }
    else { "$PackageName.dll" }
    
    # Search for DLL in NuGet folder structure
    $assemblyPath = Get-ChildItem -Path $libPath -Recurse -Filter $dllName | 
        Where-Object { $_.FullName -like "*`\lib\netstandard2.0\*" } | 
        Select-Object -First 1

    if ($assemblyPath) {
        try {
            Add-Type -Path $assemblyPath.FullName
            Write-Host "Successfully loaded $dllName from $($assemblyPath.FullName)" -ForegroundColor Green
        }
        catch {
            Write-Host "Failed to load $dllName" -ForegroundColor Red
            Write-Host $_.Exception.Message
            exit 1
        }
    }
    else {
        Write-Host "Could not find $dllName in the lib folder structure" -ForegroundColor Red
        exit 1
    }
}

# Load Handlebars.Net assembly
Load-Assembly -PackageName "Handlebars.Net"
Load-Assembly -PackageName "Handlebars.Net.Helpers.Core"
Load-Assembly -PackageName "Handlebars.Net.Helpers"
Load-Assembly -PackageName "Stef.Validation"

# Function to safely convert JSON with PS 5.1
function ConvertFrom-JsonSafely {
    param([string]$JsonString)
    
    Add-Type -AssemblyName System.Web.Extensions
    $jsonSerializer = New-Object System.Web.Script.Serialization.JavaScriptSerializer
    $jsonSerializer.MaxJsonLength = [int]::MaxValue
    
    # Deserialize the JSON
    $data = $jsonSerializer.DeserializeObject($JsonString)
    
    # Convert testCases from string to array if needed
    if ($data.testSuites -and $data.testSuites.testCases -is [string]) {
        $testCases = $jsonSerializer.DeserializeObject($data.testSuites.testCases)
        $data.testSuites.testCases = $testCases
    }
    
    return $data
}

# Function to process template with Handlebars
function Process-Template {
    param(
        [string]$templateContent,
        [object]$data
    )

    Write-Host "Compiling template..." -ForegroundColor Yellow        

    $handlebarsContext = [HandlebarsDotNet.Handlebars]::Create()
    [HandlebarsDotNet.Helpers.HandlebarsHelpers]::Register($handlebarsContext);

    $template = $handlebarsContext.Compile($templateContent)
    Write-Host "Template compiled successfully" -ForegroundColor Green

    Write-Host "Invoking template..." -ForegroundColor Yellow
    return $template.Invoke($data)
}

try {
    # Read JSON data with PS 5.1 compatible method
    $jsonContent = Get-Content -Path $JsonDataPath -Raw
    $data = ConvertFrom-JsonSafely -JsonString $jsonContent

    # Read recipients configuration
    $recipientsContent = Get-Content -Path $RecipientsPath -Raw
    $recipientsConfig = ConvertFrom-JsonSafely -JsonString $recipientsContent

    # Read HTML template
    $templateContent = Get-Content -Path $TemplateFilePath -Raw -Encoding UTF8

    # Process template with Handlebars
    $processedHtml = Process-Template -templateContent $templateContent -data $data

    # Save processed HTML to file
    $processedHtml | Out-File -FilePath $OutputHtmlPath -Encoding UTF8
    Write-Host "Processed HTML saved to $OutputHtmlPath"

    if ($SkipEmailSend) {
        Write-Host "Email sending skipped as requested."
        return
    }

    # Create mail message
    $mailMessage = New-Object System.Net.Mail.MailMessage
    $mailMessage.From = New-Object System.Net.Mail.MailAddress($FromAddress)
    
    # Add recipients based on configuration
    foreach ($recipient in $recipientsConfig.recipients) {
        if ($recipient.alwaysNotify -or ($recipient.notifyOnFailure -and $data.summary.failed -gt 0)) {
            $mailMessage.To.Add("$($recipient.name) <$($recipient.email)>")
        }
    }

    # Add CC recipients
    foreach ($cc in $recipientsConfig.cc) {
        if ($cc.alwaysNotify -or ($cc.notifyOnFailure -and $data.summary.failed -gt 0)) {
            $mailMessage.CC.Add("$($cc.name) <$($cc.email)>")
        }
    }

    # Add BCC recipients
    foreach ($bcc in $recipientsConfig.bcc) {
        if ($bcc.alwaysNotify -or ($bcc.notifyOnFailure -and $data.summary.failed -gt 0)) {
            $mailMessage.Bcc.Add("$($bcc.name) <$($bcc.email)>")
        }
    }

    $mailMessage.Subject = $Subject
    $mailMessage.IsBodyHtml = $true
    $mailMessage.Body = $processedHtml

    # Configure SMTP client
    $smtpClient = New-Object System.Net.Mail.SmtpClient($SmtpServer, $SmtpPort)
    $smtpClient.EnableSsl = $UseSSL

    if ($SmtpCredentials) {
        $smtpClient.Credentials = $SmtpCredentials
    }

    # Send email
    $smtpClient.Send($mailMessage)
    Write-Host "Email sent successfully!"
}
catch {
    Write-Error "An error occurred: $_"
    throw
}
finally {
    if ($mailMessage) { $mailMessage.Dispose() }
    if ($smtpClient) { $smtpClient.Dispose() }
} 
