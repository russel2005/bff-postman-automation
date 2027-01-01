# Get-DevOpsTestResults.ps1
#Requires -Version 5.1

param(
    [Parameter(Mandatory = $true)]
    [string]$Organization,

    [Parameter(Mandatory = $true)]
    [string]$Project,

    [Parameter(Mandatory = $true)]
    [string]$RunId,

    [Parameter(Mandatory = $true)]
    [string]$Pat,  # Personal Access Token

    [Parameter(Mandatory = $false)]
    [string]$OutputPath = "TestResultData.json"
)

# Function to get test results from Azure DevOps API
function Get-AzureDevOpsTestResults {
    param (
        [string]$Organization,
        [string]$Project,
        [string]$RunId,
        [string]$Pat
    )

    $base64AuthInfo = [Convert]::ToBase64String([Text.Encoding]::ASCII.GetBytes(":$Pat"))
    $headers = @{
        Authorization = "Basic $base64AuthInfo"
    }

    $apiVersion = "7.1"
    
    # Get test runs
    $testResults = @()
    $resultsUri = "https://dev.azure.com/$Organization/$Project/_apis/test/runs/$($RunId)/results?api-version=$apiVersion"
    $results = Invoke-RestMethod -Uri $resultsUri -Headers $headers -Method Get
    $testResults += $results.value

    return $testResults
}

# Function to process test results into template data
function Process-TestResults {
    param (
        [array]$TestResults,
        [string]$BuildId,
        [string]$Organization,
        [string]$Project
    )

    $summary = @{
        passed = @($TestResults | Where-Object { $_.outcome -eq "Passed" }).Count
        failed = @($TestResults | Where-Object { $_.outcome -eq "Failed" }).Count
        notExecuted = @($TestResults | Where-Object { $_.outcome -eq "NotExecuted" }).Count
    }
    $summary.total = $summary.passed + $summary.failed + $summary.notExecuted

    $testSuites = $TestResults | Group-Object -Property testSuite | ForEach-Object {
        @{
            name = $_.Name
            testCases = $_.Group | ForEach-Object {
                @{
                    testCaseTitle = $_.testCase.name
                    outcome = $_.outcome
                    durationInMs = $_.durationInMs
                    errorMessage = $_.errorMessage
                }
            }
        }
    }

    return @{
        project = $Project
        buildNumber = "$BuildId"
        buildUrl = "https://dev.azure.com/$Organization/$Project/_build/results?buildId=$BuildId"
        generatedDate = (Get-Date).ToUniversalTime().ToString("o")
        summary = $summary
        testSuites = $testSuites
    }
}

try {
    # Get test results from Azure DevOps
    $testResults = Get-AzureDevOpsTestResults $Organization $Project $RunId $Pat
    
    $BuildId = $testResults[0].build.id;

    # Process results into template data
    $data = Process-TestResults -TestResults $testResults -BuildId $BuildId -Organization $Organization -Project $Project

    # Save to JSON file
    $data | ConvertTo-Json -Depth 10 | Set-Content -Path $OutputPath -Encoding UTF8
    Write-Host "Test results saved to $OutputPath"
}
catch {
    Write-Error "An error occurred: $_"
    throw
} 
