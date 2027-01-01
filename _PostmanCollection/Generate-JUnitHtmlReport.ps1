<#
.SYNOPSIS
    Generates an Outlook-compatible HTML test results report from Newman JUnit XML files.
.DESCRIPTION
    Reads juReport_COM.xml, juReport_GOV.xml, juReport_BCBSM.xml, and juReport_GOV_MH.xml,
    parses all test suites and test cases, and produces a single HTML report
    grouped by Business Unit and Folder.    
    Output uses table-based layout with inline styles for Outlook email compatibility.
.PARAMETER ReportDir
    Directory containing juReport_COM.xml and juReport_GOV.xml.
.PARAMETER OutputHtmlPath
    Path for the generated HTML report file.
.PARAMETER Environment
    Environment name (DEV, QAR) shown in the report header.
.PARAMETER Target
    Target name (IVR, EC2, Lambda) shown in the report header.
.PARAMETER BuildId
    Azure DevOps Build ID shown in the report header.
.PARAMETER BuildUrl
    Full URL to the Azure DevOps build results page.
#>
param(
    [Parameter(Mandatory = $true)]
    [string]$ReportDir,

    [Parameter(Mandatory = $false)]
    [string]$OutputHtmlPath = "TestResultsReport.html",

    [Parameter(Mandatory = $false)]
    [string]$Environment = "",

    [Parameter(Mandatory = $false)]
    [string]$Target = "",

    [Parameter(Mandatory = $false)]
    [string]$BuildId = "",

    [Parameter(Mandatory = $false)]
    [string]$BuildUrl = ""
)

# ── Helper: parse a single JUnit XML file and return structured results ──
function Parse-JUnitFile {
    param([string]$FilePath, [string]$BusinessUnit)

    if (-not (Test-Path $FilePath)) {
        Write-Warning "File not found: $FilePath"
        return @()
    }

    $xml = New-Object System.Xml.XmlDocument
    $xml.Load($FilePath)
    $results = @()

    $suites = $xml.GetElementsByTagName("testsuite")

    foreach ($suite in $suites) {
        $suiteName = $suite.GetAttribute("name")
        $folder = $suiteName

        foreach ($tc in $suite.ChildNodes) {
            if ($tc.LocalName -ne "testcase") { continue }

            $tcName     = $tc.GetAttribute("name")
            $className  = $tc.GetAttribute("classname")
            $timeStr    = $tc.GetAttribute("time")
            $timeSec    = 0
            if ($timeStr) { [double]::TryParse($timeStr, [ref]$timeSec) | Out-Null }
            $durationMs = [math]::Round($timeSec * 1000)

            $outcome = "Passed"
            $failureMsg = ""
            $errorMsg = ""
            foreach ($child in $tc.ChildNodes) {
                if ($child.LocalName -eq "failure") {
                    $outcome = "Failed"
                    # Checks the "message" attribute first (Newman/JUnit default), then falls back to InnerText
                    $failureMsg = if ($child.HasAttribute("message")) { $child.GetAttribute("message") } else { $child.InnerText }
                }
                if ($child.LocalName -eq "error") {
                    $outcome = "Failed" # Normalizes Error to Failed so counts match
                    $failureMsg = if ($child.HasAttribute("message")) { $child.GetAttribute("message") } else { $child.InnerText }
                }
                if ($child.LocalName -eq "skipped") {
                    $outcome = "Skipped"
                }
            }

            $results += [PSCustomObject]@{
                BusinessUnit = $BusinessUnit
                SuiteName    = $suiteName
                Folder       = $folder
                TestCase     = $tcName
                ClassName    = $className
                Outcome      = $outcome
                DurationMs   = $durationMs
                FailureMsg   = $failureMsg
                ErrorMsg     = $errorMsg
            }
        }
    }
    return $results
}

# ── Parse all four files ──
$comFile   = Join-Path $ReportDir "juReport_COM.xml"
$govFile   = Join-Path $ReportDir "juReport_GOV.xml"
$bcbsmFile = Join-Path $ReportDir "juReport_BCBSM.xml"
$mhFile    = Join-Path $ReportDir "juReport_GOV_MH.xml"

$allResults = @()
$allResults += Parse-JUnitFile -FilePath $comFile   -BusinessUnit "COM"
$allResults += Parse-JUnitFile -FilePath $govFile   -BusinessUnit "GOV"
$allResults += Parse-JUnitFile -FilePath $bcbsmFile -BusinessUnit "BCBSM"
$allResults += Parse-JUnitFile -FilePath $mhFile    -BusinessUnit "GOV_MH"


if ($allResults.Count -eq 0) {
    Write-Warning "No test results found in either JUnit file."
    exit 1
}

# ── Compute summary stats ──
$totalTests  = [int]$allResults.Count
$passed      = [int]@($allResults | Where-Object { $_.Outcome -eq "Passed" }).Count
$failed      = [int]@($allResults | Where-Object { $_.Outcome -in @("Failed", "Error") }).Count
$skipped     = [int]@($allResults | Where-Object { $_.Outcome -eq "Skipped" }).Count

# COM
$comResults  = @($allResults | Where-Object { $_.BusinessUnit -eq "COM" })
$comTotal    = [int]$comResults.Count
$comPassed   = [int]@($comResults | Where-Object { $_.Outcome -eq "Passed" }).Count
$comFailed   = [int]@($comResults | Where-Object { $_.Outcome -in @("Failed", "Error") }).Count
$comSkipped  = [int]@($comResults | Where-Object { $_.Outcome -eq "Skipped" }).Count

# GOV
$govResults  = @($allResults | Where-Object { $_.BusinessUnit -eq "GOV" })
$govTotal    = [int]$govResults.Count
$govPassed   = [int]@($govResults | Where-Object { $_.Outcome -eq "Passed" }).Count
$govFailed   = [int]@($govResults | Where-Object { $_.Outcome -in @("Failed", "Error") }).Count
$govSkipped  = [int]@($govResults | Where-Object { $_.Outcome -eq "Skipped" }).Count

# BCBSM
$bcbsmResults = @($allResults | Where-Object { $_.BusinessUnit -eq "BCBSM" })
$bcbsmTotal   = [int]$bcbsmResults.Count
$bcbsmPassed  = [int]@($bcbsmResults | Where-Object { $_.Outcome -eq "Passed" }).Count
$bcbsmFailed  = [int]@($bcbsmResults | Where-Object { $_.Outcome -in @("Failed", "Error") }).Count
$bcbsmSkipped = [int]@($bcbsmResults | Where-Object { $_.Outcome -eq "Skipped" }).Count

# GOV_MH
$mhResults   = @($allResults | Where-Object { $_.BusinessUnit -eq "GOV_MH" })
$mhTotal     = [int]$mhResults.Count
$mhPassed    = [int]@($mhResults | Where-Object { $_.Outcome -eq "Passed" }).Count
$mhFailed    = [int]@($mhResults | Where-Object { $_.Outcome -in @("Failed", "Error") }).Count
$mhSkipped   = [int]@($mhResults | Where-Object { $_.Outcome -eq "Skipped" }).Count

$generatedOn = (Get-Date).ToString("yyyy-MM-dd HH:mm:ss")

# ── Outlook-safe color map ──
$colorBlue   = "#0078d4"
$colorGreen  = "#107c10"
$colorRed    = "#d13438"
$colorAmber  = "#c48c00"
$colorGray   = "#666666"
$colorLtGray = "#f5f5f5"
$colorBorder = "#cccccc"
$colorWhite  = "#ffffff"

# ── Helper: build HTML table rows for a set of results (Outlook-safe) ──
function Build-TestRows {
    param([array]$Tests)
    $rows = ""
    $index = 0
    foreach ($t in $Tests) {
        $index++

        $outcomeColor = switch ($t.Outcome) {
            "Passed"  { $colorGreen }
            "Failed"  { $colorRed }
            "Error"   { $colorRed }
            "Skipped" { $colorAmber }
            default   { $colorGray }
        }
        $rowBgColor = switch ($t.Outcome) {
            "Failed"  { "#fff5f5" }
            "Error"   { "#fff5f5" }
            "Skipped" { "#fffde7" }
            default   { $colorWhite }
        }
        $outcomeIcon = switch ($t.Outcome) {
            "Passed"  { "&#10004;" }
            "Failed"  { "&#10008;" }
            "Error"   { "&#10008;" }
            "Skipped" { "&#9679;" }
            default   { "" }
        }

        $safeName = [System.Net.WebUtility]::HtmlEncode($t.TestCase)
        $safeFailure = ""
        if ($t.FailureMsg) {
            $safeFailure = [System.Net.WebUtility]::HtmlEncode($t.FailureMsg)
            if ($safeFailure.Length -gt 300) { $safeFailure = $safeFailure.Substring(0, 300) + "..." }
        }

        $durationDisplay = if ($t.DurationMs -ge 1000) {
            "{0:N1}s" -f ($t.DurationMs / 1000)
        } else {
            "{0}ms" -f $t.DurationMs
        }

        $rows += @"
                <tr>
                    <td bgcolor="$rowBgColor" style="border-width:1px; border-style:solid; border-color:$colorBorder; padding:6px 8px; font-family:Segoe UI, Arial, sans-serif;" align="center" width="40">
                        <font face="Segoe UI, Arial, sans-serif" size="2" color="$colorGray">$index</font>
                    </td>
                    <td bgcolor="$rowBgColor" style="border-width:1px; border-style:solid; border-color:$colorBorder; padding:6px 8px; font-family:Segoe UI, Arial, sans-serif;">
                        <font face="Segoe UI, Arial, sans-serif" size="2" color="#333333">$safeName</font>
                    </td>
                    <td bgcolor="$rowBgColor" style="border-width:1px; border-style:solid; border-color:$colorBorder; padding:6px 8px; font-family:Segoe UI, Arial, sans-serif;" align="center" width="120">
                        <font face="Segoe UI, Arial, sans-serif" size="2" color="$outcomeColor"><b>$outcomeIcon $($t.Outcome)</b></font>
                    </td>
                    <td bgcolor="$rowBgColor" style="border-width:1px; border-style:solid; border-color:$colorBorder; padding:6px 8px; font-family:Segoe UI, Arial, sans-serif;" align="right" width="80">
                        <font face="Segoe UI, Arial, sans-serif" size="2" color="$colorGray">$durationDisplay</font>
                    </td>
                </tr>
"@

        if ($safeFailure) {
            $rows += @"
                <tr>
                    <td colspan="4" bgcolor="#fff0f0" style="border-width:1px; border-style:solid; border-color:$colorBorder; padding:4px 8px 4px 50px; font-family:Consolas, Courier New, monospace;">
                        <font face="Consolas, Courier New, monospace" size="1" color="$colorRed">$safeFailure</font>
                    </td>
                </tr>
"@
        }
    }
    return $rows
}

# ── Helper: build a BU section (Outlook-safe tables) ──
function Build-BUSection {
    param([string]$BULabel, [array]$Results)

    if ($Results.Count -eq 0) {
        return @"
        <tr><td style="padding:10px 0px; font-family:Segoe UI, Arial, sans-serif;"><font face="Segoe UI, Arial, sans-serif" size="2" color="$colorGray"><i>No test results available for $BULabel.</i></font></td></tr>
"@
    }

    $buPassed = ($Results | Where-Object { $_.Outcome -eq "Passed" }).Count
    $buFailed = ($Results | Where-Object { $_.Outcome -eq "Failed" -or $_.Outcome -eq "Error" }).Count
    $buSkipped = ($Results | Where-Object { $_.Outcome -eq "Skipped" }).Count
    $buTotal = $Results.Count

    $sectionHtml = @"
        <!-- BU: $BULabel -->
        <tr>
            <td style="padding:20px 0px 0px 0px;">
                <table role="presentation" cellpadding="0" cellspacing="0" border="0" width="800" style="width:800px; mso-table-lspace:0pt; mso-table-rspace:0pt;">
                    <tr>
                        <td bgcolor="$colorBlue" style="padding:10px 12px; font-family:Segoe UI, Arial, sans-serif; border-width:1px; border-style:solid; border-color:$colorBlue;">
                            <font face="Segoe UI, Arial, sans-serif" size="3" color="$colorWhite"><b>$BULabel</b></font>
                        </td>
                    </tr>
                </table>
            </td>
        </tr>
        <tr>
            <td style="padding:8px 0px;">
                <table role="presentation" cellpadding="0" cellspacing="0" border="0" width="800" style="width:800px; mso-table-lspace:0pt; mso-table-rspace:0pt; border-collapse:collapse;">
                    <tr>
                        <td width="200" align="center" bgcolor="$colorLtGray" style="width:200px; border-width:1px; border-style:solid; border-color:$colorBorder; padding:8px 5px; font-family:Segoe UI, Arial, sans-serif;">
                            <font face="Segoe UI, Arial, sans-serif" size="2" color="#333333"><b>Total: $buTotal</b></font>
                        </td>
                        <td width="200" align="center" bgcolor="$colorLtGray" style="width:200px; border-width:1px; border-style:solid; border-color:$colorBorder; padding:8px 5px; font-family:Segoe UI, Arial, sans-serif;">
                            <font face="Segoe UI, Arial, sans-serif" size="2" color="$colorGreen"><b>Passed: $buPassed</b></font>
                        </td>
                        <td width="200" align="center" bgcolor="$colorLtGray" style="width:200px; border-width:1px; border-style:solid; border-color:$colorBorder; padding:8px 5px; font-family:Segoe UI, Arial, sans-serif;">
                            <font face="Segoe UI, Arial, sans-serif" size="2" color="$colorRed"><b>Failed: $buFailed</b></font>
                        </td>
                        <td width="200" align="center" bgcolor="$colorLtGray" style="width:200px; border-width:1px; border-style:solid; border-color:$colorBorder; padding:8px 5px; font-family:Segoe UI, Arial, sans-serif;">
                            <font face="Segoe UI, Arial, sans-serif" size="2" color="$colorAmber"><b>Skipped: $buSkipped</b></font>
                        </td>
                    </tr>
                </table>
            </td>
        </tr>
"@

    $groups = $Results | Group-Object -Property SuiteName

    foreach ($group in $groups) {
        $folderName = [System.Net.WebUtility]::HtmlEncode($group.Name)
        $folderPassed = ($group.Group | Where-Object { $_.Outcome -eq "Passed" }).Count
        $folderTotal = $group.Group.Count
        $folderBarColor = if (($group.Group | Where-Object { $_.Outcome -eq "Failed" -or $_.Outcome -eq "Error" }).Count -gt 0) { $colorRed } else { $colorGreen }

        $rows = Build-TestRows -Tests $group.Group

        $sectionHtml += @"
        <tr>
            <td style="padding:10px 0px 0px 0px;">
                <table role="presentation" cellpadding="0" cellspacing="0" border="0" width="800" style="width:800px; mso-table-lspace:0pt; mso-table-rspace:0pt; border-collapse:collapse;">
                    <!-- Folder Header -->
                    <tr>
                        <td colspan="4" bgcolor="$colorLtGray" style="border-left-width:4px; border-left-style:solid; border-left-color:$folderBarColor; border-top-width:1px; border-top-style:solid; border-top-color:$colorBorder; border-right-width:1px; border-right-style:solid; border-right-color:$colorBorder; border-bottom-width:1px; border-bottom-style:solid; border-bottom-color:$colorBorder; padding:8px 12px; font-family:Segoe UI, Arial, sans-serif;">
                            <font face="Segoe UI, Arial, sans-serif" size="2" color="#333333"><b>$folderName</b></font>
                            <font face="Segoe UI, Arial, sans-serif" size="2" color="$colorGray"> &nbsp;($folderPassed/$folderTotal passed)</font>
                        </td>
                    </tr>
                    <!-- Column Headers -->
                    <tr>
                        <td bgcolor="#e8eaf6" style="border-width:1px; border-style:solid; border-color:$colorBorder; padding:7px 8px; font-family:Segoe UI, Arial, sans-serif;" align="center" width="40">
                            <font face="Segoe UI, Arial, sans-serif" size="2" color="#1a237e"><b>#</b></font>
                        </td>
                        <td bgcolor="#e8eaf6" style="border-width:1px; border-style:solid; border-color:$colorBorder; padding:7px 8px; font-family:Segoe UI, Arial, sans-serif;">
                            <font face="Segoe UI, Arial, sans-serif" size="2" color="#1a237e"><b>Test Case</b></font>
                        </td>
                        <td bgcolor="#e8eaf6" style="border-width:1px; border-style:solid; border-color:$colorBorder; padding:7px 8px; font-family:Segoe UI, Arial, sans-serif;" align="center" width="120">
                            <font face="Segoe UI, Arial, sans-serif" size="2" color="#1a237e"><b>Outcome</b></font>
                        </td>
                        <td bgcolor="#e8eaf6" style="border-width:1px; border-style:solid; border-color:$colorBorder; padding:7px 8px; font-family:Segoe UI, Arial, sans-serif;" align="right" width="80">
                            <font face="Segoe UI, Arial, sans-serif" size="2" color="#1a237e"><b>Duration</b></font>
                        </td>
                    </tr>
                    <!-- Test Rows -->
$rows
                </table>
            </td>
        </tr>
"@
    }

    return $sectionHtml
}

# ── Build COM, GOV, and BCBSM sections ──
$comSection   = Build-BUSection -BULabel "Commercial (COM) - Membership + Provider" -Results $comResults
$govSection   = Build-BUSection -BULabel "Government (GOV) - Membership + Provider" -Results $govResults
$bcbsmSection = Build-BUSection -BULabel "BCBSM - Membership + Provider"            -Results $bcbsmResults
$mhSection    = Build-BUSection -BULabel "Masshealth (GOV_MH) - Membership + Provider"           -Results $mhResults

# ── Pass/fail overall ──
$overallStatus = if ($failed -gt 0) { "SOME FAILURES" } else { "ALL PASSED" }
$overallBgColor = if ($failed -gt 0) { "#fde7e9" } else { "#dff6dd" }
$overallFgColor = if ($failed -gt 0) { $colorRed } else { $colorGreen }

# ── Build URL link ──
$buildLinkHtml = ""
if ($BuildUrl) {
    $safeBuildUrl = [System.Net.WebUtility]::HtmlEncode($BuildUrl)
    $buildLinkHtml = "<a href=`"$safeBuildUrl`" style=`"color:$colorBlue;`">View Build in Azure DevOps</a>"
}

# ── Assemble full Outlook-compatible HTML ──
$html = @"
<!DOCTYPE html PUBLIC "-//W3C//DTD XHTML 1.0 Transitional//EN" "http://www.w3.org/TR/xhtml1/DTD/xhtml1-transitional.dtd">
<html xmlns="http://www.w3.org/1999/xhtml" xmlns:v="urn:schemas-microsoft-com:vml" xmlns:o="urn:schemas-microsoft-com:office:office">
<head>
    <meta http-equiv="Content-Type" content="text/html; charset=UTF-8" />
    <!--[if gte mso 9]>
    <xml>
        <o:OfficeDocumentSettings>
            <o:AllowPNG/>
            <o:PixelsPerInch>96</o:PixelsPerInch>
        </o:OfficeDocumentSettings>
    </xml>
    <![endif]-->
    <!--[if mso]>
    <style type="text/css">
        body, table, td { font-family: Segoe UI, Arial, sans-serif !important; }
    </style>
    <![endif]-->
</head>
<body width="100%" style="margin:0; padding:0; -webkit-text-size-adjust:100%; -ms-text-size-adjust:100%; mso-line-height-rule:exactly; background-color:#ffffff;">

<!--[if mso]>
<table role="presentation" cellpadding="0" cellspacing="0" border="0" width="800" align="center" style="width:800px;"><tr><td>
<![endif]-->

<table role="presentation" cellpadding="0" cellspacing="0" border="0" width="800" align="center" style="width:800px; margin:0 auto; mso-table-lspace:0pt; mso-table-rspace:0pt;">

    <!-- HEADER -->
    <tr>
        <td bgcolor="#1a237e" style="padding:20px 15px; font-family:Segoe UI, Arial, sans-serif;">
            <font face="Segoe UI, Arial, sans-serif" size="5" color="$colorWhite"><b>PROD IVR BFF - SMOKE Test Results</b></font>
            <br />
            <font face="Segoe UI, Arial, sans-serif" size="2" color="#ccccdd">Commercial (COM), Government (GOV), BCBSM, and GOV_MH</font>
            <br /><br />
            <font face="Segoe UI, Arial, sans-serif" size="2" color="#aaaacc">Environment: <b>$Environment</b> &nbsp;|&nbsp; Target: <b>$Target</b> &nbsp;|&nbsp; Build: <b>$BuildId</b> &nbsp;|&nbsp; Generated: <b>$generatedOn</b></font>
        </td>
    </tr>

    <!-- OVERALL STATUS BAR -->
    <tr>
        <td bgcolor="$overallBgColor" style="padding:10px 15px; border-bottom-width:1px; border-bottom-style:solid; border-bottom-color:$colorBorder; font-family:Segoe UI, Arial, sans-serif;">
            <font face="Segoe UI, Arial, sans-serif" size="3" color="$overallFgColor"><b>$overallStatus</b></font>
            &nbsp;&nbsp;&nbsp;
            <font face="Segoe UI, Arial, sans-serif" size="2">$buildLinkHtml</font>
        </td>
    </tr>

    <!-- SPACER -->
    <tr><td height="10" style="font-size:1px; line-height:1px; mso-line-height-rule:exactly;">&nbsp;</td></tr>

    <!-- COM SUMMARY TABLE -->
    <tr>
        <td style="padding:4px 0px 0px 0px;">
            <table role="presentation" cellpadding="0" cellspacing="0" border="0" width="800" style="width:800px; mso-table-lspace:0pt; mso-table-rspace:0pt; border-collapse:collapse;">
                <tr>
                    <td colspan="4" bgcolor="#e3f2fd" style="border-width:1px; border-style:solid; border-color:$colorBorder; padding:6px 12px; font-family:Segoe UI, Arial, sans-serif;">
                        <font face="Segoe UI, Arial, sans-serif" size="2" color="#1a237e"><b>Commercial (COM) Summary</b></font>
                    </td>
                </tr>
                <tr>
                    <td width="200" align="center" bgcolor="$colorLtGray" style="width:200px; border-width:1px; border-style:solid; border-color:$colorBorder; padding:6px 4px; font-family:Segoe UI, Arial, sans-serif;"><font face="Segoe UI, Arial, sans-serif" size="1" color="$colorGray"><b>TOTAL</b></font></td>
                    <td width="200" align="center" bgcolor="$colorLtGray" style="width:200px; border-width:1px; border-style:solid; border-color:$colorBorder; padding:6px 4px; font-family:Segoe UI, Arial, sans-serif;"><font face="Segoe UI, Arial, sans-serif" size="1" color="$colorGray"><b>PASSED</b></font></td>
                    <td width="200" align="center" bgcolor="$colorLtGray" style="width:200px; border-width:1px; border-style:solid; border-color:$colorBorder; padding:6px 4px; font-family:Segoe UI, Arial, sans-serif;"><font face="Segoe UI, Arial, sans-serif" size="1" color="$colorGray"><b>FAILED</b></font></td>
                    <td width="200" align="center" bgcolor="$colorLtGray" style="width:200px; border-width:1px; border-style:solid; border-color:$colorBorder; padding:6px 4px; font-family:Segoe UI, Arial, sans-serif;"><font face="Segoe UI, Arial, sans-serif" size="1" color="$colorGray"><b>SKIPPED</b></font></td>
                </tr>
                <tr>
                    <td align="center" style="border-width:1px; border-style:solid; border-color:$colorBorder; padding:10px 4px; font-family:Segoe UI, Arial, sans-serif;"><font face="Segoe UI, Arial, sans-serif" size="4" color="#1a237e"><b>$comTotal</b></font></td>
                    <td align="center" style="border-width:1px; border-style:solid; border-color:$colorBorder; padding:10px 4px; font-family:Segoe UI, Arial, sans-serif;"><font face="Segoe UI, Arial, sans-serif" size="4" color="$colorGreen"><b>$comPassed</b></font></td>
                    <td align="center" style="border-width:1px; border-style:solid; border-color:$colorBorder; padding:10px 4px; font-family:Segoe UI, Arial, sans-serif;"><font face="Segoe UI, Arial, sans-serif" size="4" color="$colorRed"><b>$($comFailed)</b></font></td>
                    <td align="center" style="border-width:1px; border-style:solid; border-color:$colorBorder; padding:10px 4px; font-family:Segoe UI, Arial, sans-serif;"><font face="Segoe UI, Arial, sans-serif" size="4" color="$colorAmber"><b>$comSkipped</b></font></td>
                </tr>
            </table>
        </td>
    </tr>

    <!-- GOV SUMMARY TABLE -->
    <tr>
        <td style="padding:4px 0px 0px 0px;">
            <table role="presentation" cellpadding="0" cellspacing="0" border="0" width="800" style="width:800px; mso-table-lspace:0pt; mso-table-rspace:0pt; border-collapse:collapse;">
                <tr>
                    <td colspan="4" bgcolor="#e8f5e9" style="border-width:1px; border-style:solid; border-color:$colorBorder; padding:6px 12px; font-family:Segoe UI, Arial, sans-serif;">
                        <font face="Segoe UI, Arial, sans-serif" size="2" color="#1b5e20"><b>Government (GOV) Summary</b></font>
                    </td>
                </tr>
                <tr>
                    <td width="200" align="center" bgcolor="$colorLtGray" style="width:200px; border-width:1px; border-style:solid; border-color:$colorBorder; padding:6px 4px; font-family:Segoe UI, Arial, sans-serif;"><font face="Segoe UI, Arial, sans-serif" size="1" color="$colorGray"><b>TOTAL</b></font></td>
                    <td width="200" align="center" bgcolor="$colorLtGray" style="width:200px; border-width:1px; border-style:solid; border-color:$colorBorder; padding:6px 4px; font-family:Segoe UI, Arial, sans-serif;"><font face="Segoe UI, Arial, sans-serif" size="1" color="$colorGray"><b>PASSED</b></font></td>
                    <td width="200" align="center" bgcolor="$colorLtGray" style="width:200px; border-width:1px; border-style:solid; border-color:$colorBorder; padding:6px 4px; font-family:Segoe UI, Arial, sans-serif;"><font face="Segoe UI, Arial, sans-serif" size="1" color="$colorGray"><b>FAILED</b></font></td>
                    <td width="200" align="center" bgcolor="$colorLtGray" style="width:200px; border-width:1px; border-style:solid; border-color:$colorBorder; padding:6px 4px; font-family:Segoe UI, Arial, sans-serif;"><font face="Segoe UI, Arial, sans-serif" size="1" color="$colorGray"><b>SKIPPED</b></font></td>
                </tr>
                <tr>
                    <td align="center" style="border-width:1px; border-style:solid; border-color:$colorBorder; padding:10px 4px; font-family:Segoe UI, Arial, sans-serif;"><font face="Segoe UI, Arial, sans-serif" size="4" color="#1a237e"><b>$govTotal</b></font></td>
                    <td align="center" style="border-width:1px; border-style:solid; border-color:$colorBorder; padding:10px 4px; font-family:Segoe UI, Arial, sans-serif;"><font face="Segoe UI, Arial, sans-serif" size="4" color="$colorGreen"><b>$govPassed</b></font></td>
                    <td align="center" style="border-width:1px; border-style:solid; border-color:$colorBorder; padding:10px 4px; font-family:Segoe UI, Arial, sans-serif;"><font face="Segoe UI, Arial, sans-serif" size="4" color="$colorRed"><b>$($govFailed)</b></font></td>
                    <td align="center" style="border-width:1px; border-style:solid; border-color:$colorBorder; padding:10px 4px; font-family:Segoe UI, Arial, sans-serif;"><font face="Segoe UI, Arial, sans-serif" size="4" color="$colorAmber"><b>$govSkipped</b></font></td>
                </tr>
            </table>
        </td>
    </tr>

    <!-- BCBSM SUMMARY TABLE -->
    <tr>
        <td style="padding:4px 0px 0px 0px;">
            <table role="presentation" cellpadding="0" cellspacing="0" border="0" width="800" style="width:800px; mso-table-lspace:0pt; mso-table-rspace:0pt; border-collapse:collapse;">
                <tr>
                    <td colspan="4" bgcolor="#fff3e0" style="border-width:1px; border-style:solid; border-color:$colorBorder; padding:6px 12px; font-family:Segoe UI, Arial, sans-serif;">
                        <font face="Segoe UI, Arial, sans-serif" size="2" color="#e65100"><b>BCBSM Summary</b></font>
                    </td>
                </tr>
                <tr>
                    <td width="200" align="center" bgcolor="$colorLtGray" style="width:200px; border-width:1px; border-style:solid; border-color:$colorBorder; padding:6px 4px; font-family:Segoe UI, Arial, sans-serif;"><font face="Segoe UI, Arial, sans-serif" size="1" color="$colorGray"><b>TOTAL</b></font></td>
                    <td width="200" align="center" bgcolor="$colorLtGray" style="width:200px; border-width:1px; border-style:solid; border-color:$colorBorder; padding:6px 4px; font-family:Segoe UI, Arial, sans-serif;"><font face="Segoe UI, Arial, sans-serif" size="1" color="$colorGray"><b>PASSED</b></font></td>
                    <td width="200" align="center" bgcolor="$colorLtGray" style="width:200px; border-width:1px; border-style:solid; border-color:$colorBorder; padding:6px 4px; font-family:Segoe UI, Arial, sans-serif;"><font face="Segoe UI, Arial, sans-serif" size="1" color="$colorGray"><b>FAILED</b></font></td>
                    <td width="200" align="center" bgcolor="$colorLtGray" style="width:200px; border-width:1px; border-style:solid; border-color:$colorBorder; padding:6px 4px; font-family:Segoe UI, Arial, sans-serif;"><font face="Segoe UI, Arial, sans-serif" size="1" color="$colorGray"><b>SKIPPED</b></font></td>
                </tr>
                <tr>
                    <td align="center" style="border-width:1px; border-style:solid; border-color:$colorBorder; padding:10px 4px; font-family:Segoe UI, Arial, sans-serif;"><font face="Segoe UI, Arial, sans-serif" size="4" color="#1a237e"><b>$bcbsmTotal</b></font></td>
                    <td align="center" style="border-width:1px; border-style:solid; border-color:$colorBorder; padding:10px 4px; font-family:Segoe UI, Arial, sans-serif;"><font face="Segoe UI, Arial, sans-serif" size="4" color="$colorGreen"><b>$bcbsmPassed</b></font></td>
                    <td align="center" style="border-width:1px; border-style:solid; border-color:$colorBorder; padding:10px 4px; font-family:Segoe UI, Arial, sans-serif;"><font face="Segoe UI, Arial, sans-serif" size="4" color="$colorRed"><b>$($bcbsmFailed)</b></font></td>
                    <td align="center" style="border-width:1px; border-style:solid; border-color:$colorBorder; padding:10px 4px; font-family:Segoe UI, Arial, sans-serif;"><font face="Segoe UI, Arial, sans-serif" size="4" color="$colorAmber"><b>$bcbsmSkipped</b></font></td>
                </tr>
            </table>
        </td>
    </tr>

    <!-- GOV_MH SUMMARY TABLE -->
    <tr>
        <td style="padding:4px 0px 0px 0px;">
            <table role="presentation" cellpadding="0" cellspacing="0" border="0" width="800" style="width:800px; mso-table-lspace:0pt; mso-table-rspace:0pt; border-collapse:collapse;">
                <tr>
                    <td colspan="4" bgcolor="#f3e5f5" style="border-width:1px; border-style:solid; border-color:$colorBorder; padding:6px 12px; font-family:Segoe UI, Arial, sans-serif;">
                        <font face="Segoe UI, Arial, sans-serif" size="2" color="#4a148c"><b>MassHealth (GOV_MH) Summary</b></font>
                    </td>
                </tr>
                <tr>
                    <td width="200" align="center" bgcolor="$colorLtGray" style="width:200px; border-width:1px; border-style:solid; border-color:$colorBorder; padding:6px 4px; font-family:Segoe UI, Arial, sans-serif;"><font face="Segoe UI, Arial, sans-serif" size="1" color="$colorGray"><b>TOTAL</b></font></td>
                    <td width="200" align="center" bgcolor="$colorLtGray" style="width:200px; border-width:1px; border-style:solid; border-color:$colorBorder; padding:6px 4px; font-family:Segoe UI, Arial, sans-serif;"><font face="Segoe UI, Arial, sans-serif" size="1" color="$colorGray"><b>PASSED</b></font></td>
                    <td width="200" align="center" bgcolor="$colorLtGray" style="width:200px; border-width:1px; border-style:solid; border-color:$colorBorder; padding:6px 4px; font-family:Segoe UI, Arial, sans-serif;"><font face="Segoe UI, Arial, sans-serif" size="1" color="$colorGray"><b>FAILED</b></font></td>
                    <td width="200" align="center" bgcolor="$colorLtGray" style="width:200px; border-width:1px; border-style:solid; border-color:$colorBorder; padding:6px 4px; font-family:Segoe UI, Arial, sans-serif;"><font face="Segoe UI, Arial, sans-serif" size="1" color="$colorGray"><b>SKIPPED</b></font></td>
                </tr>
                <tr>
                    <td align="center" style="border-width:1px; border-style:solid; border-color:$colorBorder; padding:10px 4px; font-family:Segoe UI, Arial, sans-serif;"><font face="Segoe UI, Arial, sans-serif" size="4" color="#1a237e"><b>$mhTotal</b></font></td>
                    <td align="center" style="border-width:1px; border-style:solid; border-color:$colorBorder; padding:10px 4px; font-family:Segoe UI, Arial, sans-serif;"><font face="Segoe UI, Arial, sans-serif" size="4" color="$colorGreen"><b>$mhPassed</b></font></td>
                    <td align="center" style="border-width:1px; border-style:solid; border-color:$colorBorder; padding:10px 4px; font-family:Segoe UI, Arial, sans-serif;"><font face="Segoe UI, Arial, sans-serif" size="4" color="$colorRed"><b>$($mhFailed)</b></font></td>
                    <td align="center" style="border-width:1px; border-style:solid; border-color:$colorBorder; padding:10px 4px; font-family:Segoe UI, Arial, sans-serif;"><font face="Segoe UI, Arial, sans-serif" size="4" color="$colorAmber"><b>$mhSkipped</b></font></td>
                </tr>
            </table>
        </td>
    </tr>

    <!-- COM SECTION -->
$comSection

    <!-- GOV SECTION -->
$govSection

    <!-- BCBSM SECTION -->
$bcbsmSection

    <!-- GOV_MH SECTION -->
$mhSection

    <!-- SPACER -->
    <tr><td height="10" style="font-size:1px; line-height:1px; mso-line-height-rule:exactly;">&nbsp;</td></tr>

    <!-- FOOTER -->
    <tr>
        <td align="center" style="padding:12px 0px; border-top-width:1px; border-top-style:solid; border-top-color:$colorBorder; font-family:Segoe UI, Arial, sans-serif;">
            <font face="Segoe UI, Arial, sans-serif" size="1" color="#999999">BFF Contact Center IVR API &bull; Automated Test Report &bull; $generatedOn</font>
        </td>
    </tr>

</table>

<!--[if mso]>
</td></tr></table>
<![endif]-->

</body>
</html>
"@

# ── Write output ──
$utf8NoBom = New-Object System.Text.UTF8Encoding($false)
[System.IO.File]::WriteAllText($OutputHtmlPath, $html, $utf8NoBom)

Write-Host "HTML report generated: $OutputHtmlPath"
Write-Host "  Total: $totalTests | Passed: $passed | Failed: $failed | Skipped: $skipped"
Write-Host "  COM: $comTotal tests | GOV: $govTotal tests | BCBSM: $bcbsmTotal tests | GOV_MH: $mhTotal tests"
