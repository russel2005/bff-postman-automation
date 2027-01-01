# Email Sender for Test Results

A PowerShell utility to send test results via email using Handlebars.Net for templating.

## Features

- Send test results via email with HTML formatting
- Support for multiple test suites and test cases
- Customizable HTML templates
- Duration formatting (ms/s)
- Error message display
- Summary statistics
- Responsive design
- Configurable recipients with conditional notifications

## Prerequisites

- PowerShell 5.1 or later
- .NET Framework 4.7.2 or later
- SMTP server access

## Installation

1. Clone the repository:
```powershell
git clone https://github.com/yourusername/EmailSender.git
cd EmailSender
```

2. Install required dependencies:
```powershell
.\Install-HandlebarsNet.ps1
```

This will download and install:
- Handlebars.Net 2.1.4
- Handlebars.Net.Helpers 2.5.0
- Required .NET dependencies

## Configuration

### Recipients Configuration

Create a `recipients.json` file to configure email recipients:

```json
{
    "recipients": [
        {
            "name": "Team Lead",
            "email": "team.lead@example.com",
            "alwaysNotify": true
        },
        {
            "name": "Developers",
            "email": "dev.team@example.com",
            "notifyOnFailure": true
        }
    ],
    "cc": [
        {
            "name": "Project Manager",
            "email": "pm@example.com",
            "alwaysNotify": true
        }
    ],
    "bcc": [
        {
            "name": "Test Results Archive",
            "email": "test-results-archive@example.com",
            "alwaysNotify": true
        }
    ]
}
```

Recipient options:
- `name`: Display name of the recipient
- `email`: Email address
- `alwaysNotify`: Send email for all test results
- `notifyOnFailure`: Send email only when tests fail

## Usage

### Basic Usage

```powershell
.\Send-TestResultsEmail.ps1 `
    -JsonDataPath "path/to/test-results.json" `
    -RecipientsPath "path/to/recipients.json" `
    -TemplateFilePath "path/to/template.html" `
    -SmtpServer "smtp.server.com" `
    -SmtpPort 587 `
    -FromAddress "sender@example.com"
```

### Optional Parameters

- `-Subject`: Email subject (default: "Test Results Report")
- `-SmtpCredentials`: PSCredential object for SMTP authentication
- `-UseSSL`: Enable SSL for SMTP connection
- `-OutputHtmlPath`: Path to save the generated HTML (default: "email_output.html")
- `-SkipEmailSend`: Skip sending email and only generate HTML

### JSON Data Format

The input JSON should follow this structure:

```json
{
    "project": "Project Name",
    "buildNumber": "Build 123",
    "buildUrl": "https://dev.azure.com/org/project/_build/results?buildId=",
    "generatedDate": "2024-03-21T10:00:00Z",
    "summary": {
        "total": 100,
        "passed": 80,
        "failed": 15,
        "notExecuted": 5
    },
    "testSuites": [
        {
            "name": "Test Suite 1",
            "testCases": [
                {
                    "testCaseTitle": "Test Case 1",
                    "outcome": "Passed",
                    "durationInMs": 120,
                    "errorMessage": null
                }
            ]
        }
    ]
}
```

### Templates

Two template versions are available:

1. `TestHistoryTemplate.html`: Basic template
2. `TestHistoryTemplateV2.html`: Modern template with responsive design

To use a specific template, specify it in the `-TemplateFilePath` parameter.

## Examples

### Complete Example with All Options

```powershell
# Create credentials object
$securePassword = ConvertTo-SecureString "YourPassword" -AsPlainText -Force
$credentials = New-Object System.Management.Automation.PSCredential ("username", $securePassword)

# Send email with all options
.\Send-TestResultsEmail.ps1 `
    -JsonDataPath "test-results.json" `
    -RecipientsPath "recipients.json" `
    -TemplateFilePath "TestHistoryTemplateV2.html" `
    -SmtpServer "smtp.office365.com" `
    -SmtpPort 587 `
    -FromAddress "sender@example.com" `
    -Subject "Test Results - Build 123" `
    -SmtpCredentials $credentials `
    -UseSSL `
    -OutputHtmlPath "report.html"
```

### Generate HTML Only

```powershell
.\Send-TestResultsEmail.ps1 `
    -JsonDataPath "test-results.json" `
    -RecipientsPath "recipients.json" `
    -TemplateFilePath "TestHistoryTemplateV2.html" `
    -SmtpServer "dummy" `
    -SmtpPort 25 `
    -FromAddress "dummy" `
    -SkipEmailSend `
    -OutputHtmlPath "report.html"
```

## Contributing

1. Fork the repository
2. Create a feature branch
3. Commit your changes
4. Push to the branch
5. Create a Pull Request

## License

This project is licensed under the MIT License - see the LICENSE file for details. 
