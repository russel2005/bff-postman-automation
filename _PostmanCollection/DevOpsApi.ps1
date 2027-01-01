# @File: DevOpsApi.ps1
# @Author: Garvita Choudhary
# @CreatedOn: 2026-01-19
#
# Sets the shared configuration to query Azure DevOps and make operations.
# The configuration is need for all ps files.
#
# INFO:
# The script can use Secrets, in this case it need SecretManagement module installed:
# > Install-Module Microsoft.PowerShell.SecretManagement, Microsoft.PowerShell.SecretStore -Scope CurrentUser
# docs: https://devblogs.microsoft.com/powershell/secretmanagement-and-secretstore-are-generally-available/
#
# To use Secrets:
#   1) > Register-SecretVault -Name SecretStore -ModuleName Microsoft.PowerShell.SecretStore -DefaultVault
#   2) > Set-Secret -Name AZURE-SOURCE-PAT -Secret "[the Azure PAT Token]"
#

class RestClient {
    [string] hidden $url
    [AzureDevOpsClient] hidden $azureDevOpsClient

    RestClient([string]$urlTemplate, [AzureDevOpsClient] $azureDevOpsClient) {
        $this.azureDevOpsClient = $azureDevOpsClient;
        $this.url = $this.ComposeUrl($urlTemplate);
    }

    #prepares header for Rest API calls
    [hashtable] GetInitialHeaders() {
        $base64Auth = [System.Convert]::ToBase64String([System.Text.Encoding]::ASCII.GetBytes(":$($this.azureDevOpsClient.PAT)"))
        return @{
            "Authorization" = "Basic $($base64Auth)"
            "Content-Type"  = "application/json"
        }
    }

    [string] EncUrl([string]$uriSegment) {
        #return [System.Web.HttpUtility]::UrlEncode($uriSegment)
        return $uriSegment.Replace(" ", "%20")
    }

    [string] JsonValueNormalize([string]$src) {
        return $src.Replace("\", "\\");
    }

    [string] ComposeUrl([string]$src) {
        $src = $src.Replace("https://", "$($this.azureDevOpsClient.Protocol)://").
        Replace("{{instance}}", $this.azureDevOpsClient.Instance).
        Replace("{{organization}}", $this.EncUrl($this.azureDevOpsClient.Organization)).
        Replace("{{project-name}}", $this.EncUrl($this.azureDevOpsClient.ProjectName)).
        Replace("{{team}}", $this.EncUrl($this.azureDevOpsClient.Team)).
        Replace("{{api-version}}", $this.EncUrl($this.azureDevOpsClient.ApiVersion))

        return $src;
    }

    [void] SetPlaceholder([string] $plaeholder, [string] $withValue) {
        $this.url = $this.url.Replace(":$($plaeholder)", $withValue)
    }

    [string] GetCurrentUri() {
        return $this.url;
    }

    [PSObject] Get() {
        $patHeader = $this.GetInitialHeaders();        
        return  Invoke-RestMethod -Uri $this.url -Method Get -Headers $patHeader
    }

    [PSObject] GetWithResponseHeaders([ref] $responseHeaders) {
        $patHeader = $this.GetInitialHeaders();                
        $httpResponse = Invoke-WebRequest -Uri $this.url -Method Get -Headers $patHeader -UseBasicParsing
        $jsonObj = ConvertFrom-Json $([String]::new($httpResponse.Content));
        $responseHeaders.Value = $httpResponse.Headers;
        return $jsonObj;
    }

    [PSObject] Post([string] $payload) {
        $patHeader = $this.GetInitialHeaders();
        $result = Invoke-RestMethod -Uri $this.url -Method Post -Headers $patHeader -Body $payload;

        return $result
    }

    [PSObject] Patch([string] $payload) {
        $patHeader = $this.GetInitialHeaders();
        $patHeader["Content-Type"] = "application/json-patch+json";
        $result = Invoke-RestMethod -Uri $this.url -Method Patch -Headers $patHeader -Body $payload;

        return $result
    }

    # use PATCH verb but actually payload is specified as normal json
    [PSObject] PatchButPost([string] $payload) {
        $patHeader = $this.GetInitialHeaders();
        $patHeader["Content-Type"] = "application/json";
        $result = Invoke-RestMethod -Uri $this.url -Method Patch -Headers $patHeader -Body $payload;

        return $result
    }

    [PSObject] Delete() {
        $patHeader = $this.GetInitialHeaders();
        $result = Invoke-RestMethod -Uri $this.url -Method Delete -Headers $patHeader;

        return $result
    }

    [string] DownloadContent([string] $uri) {
        $patHeader = $this.GetInitialHeaders()

        $response = Invoke-RestMethod $uri -Method 'GET' -Headers $patHeader;
        #$response | ConvertTo-Json
        return $response;
    }
}

class TaskId {
    [int] $Id;
    [string] $Url;

    TaskId([string]$id, [string]$url) {
        $this.Id = $id;
        $this.Url = $url;
    }
}

class TaskDetail {
    [int] $Id
    [string] $AreaPath
    [string] $TeamProject
    [string] $IterationPath
    [string] $WorkItemType
    [string] $State
    [string] $AssignedTo #-> from uniqueName field
    [datetime] $CreatedDate
    [string] $CreatedBy #-> from uniqueName field
    [string] $Title
    [int] $Priority
    [string] $ValueArea
    [string] $Description
    [double] $Effort
    [string] $Tags
    [string] $Url
}

class SubTaskDetail : TaskDetail {
    [int] $ParentTaskId;

    SubTaskDetail([string]$parentTaskId) {
        $this.ParentTaskId = $parentTaskId;
    }
}

class Iteration {
    [string] $Id
    [string] $Name
    [string] $Path
    [datetime] $StartDate
    [datetime] $FinishDate
    [uri] $Url

    Iteration([string] $id, [string] $name, [string] $path, [datetime] $startDate, [datetime] $finishDate, [string] $url) {
        $this.Id = $id
        $this.Name = $name
        $this.Path = $path
        $this.StartDate = $startDate
        $this.FinishDate = $finishDate
        $this.Url = $url
    }
}

class IterationWorkItem {
    [string] $LinkType = $null
    [TaskId] $Source = $null
    [TaskId] $Target = $null

    [string] ToString() {
        return "LinkType=$($this.LinkType), Source=$($this.Source.Id), Target=$($this.Target.Id)"
    }
}

class  TestSubResult {
    [int] $id;
    [string] $displayName;
    [string] $errorMessage;
    [string] $stackTrace;
    [string] $outcome;
}

enum TestResultState {
    NotStarted
    InProgress
    Completed
    Aborted
    Waiting
}

enum TestResultOutcome {
    Unspecified
    None
    Passed
    Failed
    Inconclusive
    Timeout
    Aborted
    Blocked
    NotExecuted
    Warning
    Error
    NotApplicable
    Paused
    InProgress
    NotImpacted
}

enum TestResultGroupType {
    none            #Leaf node of test result.
    dataDriven      #Hierarchy type of test result.
    generic         #Unknown hierarchy type.
    orderedTest     #Hierarchy type of test result.
    rerun           #Hierarchy type of test result.
}

enum TextFormat {
    HTML
    MARKDOWN
    SIMPLE
}

class AzureDevOpsClient {
    [string] $Protocol = "https";
    [string] hidden $ApiVersion = "6.0";
    [string] $Instance = "dev.azure.com";
    [string[]] $Aliases;
    [string] $Organization;
    [string] $PAT;
    [string] $ProjectName;
    [string] $Team;
    [string] $AreaPath;
    [string] $WIQLFilter; # optional: when specified, it will be used on the WIQL as AND expression
    [string] $DefaultTargetIterationPath;

    [void] SetPatFromSecret([string] $pat_keyname) {
        $this.Pat = Get-Secret -Name $pat_keyname -AsPlainText;
    }

    [AzureDevOpsClient] static Create($configurationFile) {
        $client = [AzureDevOpsClient]::new();
        $client.Protocol = $configurationFile.Protocol;
        $client.ApiVersion = $configurationFile.ApiVersion;
        $client.Instance = $configurationFile.Instance;
        $client.Organization = $configurationFile.Organization;
        $client.PAT = $configurationFile.PAT;
        $client.ProjectName = $configurationFile.ProjectName;
        $client.Team = $configurationFile.Team;
        $client.AreaPath = $configurationFile.AreaPath;
        $client.WIQLFilter = $configurationFile.WIQLFilter;
        $client.DefaultTargetIterationPath = $configurationFile.DefaultTargetIterationPath;

        if ($configurationFile.Aliases) {
            $client.Aliases = $configurationFile.Aliases;
        }
        else {
            $client.Aliases = @();
        }

        return $client;
    }

    #region Backlogs APIs

    # get the backlogs (task list)
    [TaskId[]] GetBacklogs() {
        $urlTemplate = "https://{{instance}}/{{organization}}/{{project-name}}/{{team}}/_apis/wit/wiql?api-version={{api-version}}";

        $result = [System.Collections.ArrayList]::new();

        $restClient = [RestClient]::new($urlTemplate, $this);

        $query = "
        SELECT [System.Id], [System.Title], [System.State]
        FROM WorkItems
        WHERE [System.TeamProject] = '$($restClient.JsonValueNormalize($this.ProjectName))'
            AND [Area Path] = '$($restClient.JsonValueNormalize($this.AreaPath))'
            AND System.State <> 'Removed'";

        if ($this.WIQLFilter) {
            $query += " AND $($this.WIQLFilter)";
        }

        $query += " ORDER BY [System.CreatedDate] ASC";
        $payload = @"
        {
            "query": "$query"
        }
"@;
        $httpResult = $restClient.Post($payload);

        if ($httpResult) {
            foreach ($item in $httpResult.workItems) {
                $result.Add([TaskId]::new($item.id, $item.url));
            }

        }
        else {
            Write-Warning "Error while getting backlogs from Wiql query"
        }

        return $result;
    }

    # get all backlogs with detail for each task
    [TaskDetail[]] GetBacklogsDetail() {
        $result = [System.Collections.ArrayList]::new();

        $backlogs = $this.GetBacklogs()
        foreach ($taskId in $backlogs) {
            $taskDetail = $this.GetTaskDetail($taskId.Id)

            $result.Add($taskDetail);
        }

        return $result;
    }

    #endregion


    #region Interactions APIs

    # get the Iteraction list
    [Iteration[]] GetIteractions() {

        $urlTemplate = "https://{{instance}}/{{organization}}/{{project-name}}/{{team}}/_apis/work/teamsettings/iterations?api-version={{api-version}}";

        $result = [System.Collections.ArrayList]::new();

        $restClient = [RestClient]::new($urlTemplate, $this);
        $httpResult = $restClient.Get();
        foreach ($item in $httpResult.value) {
            $iteration = [Iteration]::new(
                $item.id,
                $item.name,
                $item.path,
                $item.attributes.startDate,
                $item.attributes.finishDate,
                $item.url);

            $result.Add($iteration);
        }

        return $result;
    }

    # get a specific Interation by given Id
    [Iteration] GetIteraction([string] $iterationId) {

        $urlTemplate = "https://{{instance}}/{{organization}}/{{project-name}}/{{team}}/_apis/work/teamsettings/iterations/:iterationId?api-version={{api-version}}";

        $restClient = [RestClient]::new($urlTemplate, $this)
        $restClient.SetPlaceholder("iterationId", $iterationId)
        $httpResult = $restClient.Get();
        $item = $httpResult.value;

        return [Iteration]::new(
            $item.id,
            $item.name,
            $item.path,
            $item.attributes.startDate,
            $item.attributes.finishDate,
            $item.url);
    }

    # get List of WorkItems for a specific interaction
    [IterationWorkItem[]] GetIterationWorkItems([string] $iterationId) {
        $urlTemplate = "https://{{instance}}/{{organization}}/{{project-name}}/{{team}}/_apis/work/teamsettings/iterations/:iterationId/workitems";

        $result = [System.Collections.ArrayList]::new()
        $restClient = [RestClient]::new($urlTemplate, $this)
        $restClient.SetPlaceholder("iterationId", $iterationId)

        $httpResult = $restClient.Get()
        foreach ($item in $httpResult.workItemRelations) {
            $iterationWorkItem = [IterationWorkItem]::new()
            if ($item.rel) {
                $iterationWorkItem.LinkType = $item.rel
            }
            if ($item.source) {
                $iterationWorkItem.Source = [TaskId]::new($item.source.id, $item.source.url)
            }
            if ($item.target) {
                $iterationWorkItem.Target = [TaskId]::new($item.target.id, $item.target.url)
            }

            $result.Add($iterationWorkItem)
        }

        return $result;
    }

    # Create a new Iteraction
    # doc: https://learn.microsoft.com/en-us/rest/api/azure/devops/work/iterations/post-team-iteration?view=azure-devops-rest-6.0&tabs=HTTP
    [bool] CreateInteraction([Iteration] $iteration) {

        $urlTemplate = "https://{{instance}}/{{organization}}/{{project-name}}/{{team}}/_apis/work/teamsettings/iterations?api-version={{api-version}}";

        $restClient = [RestClient]::new($urlTemplate, $this)

        $payload = @{
            id         = $iteration.Id;
            name       = $iteration.Name;
            path       = $iteration.Path;
            attributes = @{
                startDate  = $iteration.StartDate;
                finishDate = $iteration.FinishDate;
            };
        }

        $payload = $payload | ConvertTo-Json -Depth 10;
        $httpResult = $restClient.Post($payload);

        if ($httpResult) {
            return $true
        }
        else {
            return $false
        }
    }

    #endregion


    #region Tasks APIs

    # get all details of given Task
    [TaskDetail] GetTaskDetail([string]$taskId) {
        $urlTemplate = "https://{{instance}}/{{organization}}/{{project-name}}/_apis/wit/workitems/:workItemId?api-version={{api-version}}";

        $detail = $null;

        $restClient = [RestClient]::new($urlTemplate, $this)
        $restClient.SetPlaceholder("workItemId", $taskId)
        $httpResult = $restClient.Get();

        if (($httpResult -is [string]) -eq $false -and $httpResult -is [PSCustomObject]) {
            $detail = [TaskDetail]::new()
            $detail.Id = $httpResult.id;
            $detail.WorkItemType = $httpResult.fields.'System.WorkItemType';
            $detail.Title = $httpResult.fields.'System.Title';
            $detail.AssignedTo = $httpResult.fields.'System.AssignedTo'.uniqueName;
            $detail.State = $httpResult.fields.'System.State';
            $detail.Tags = $httpResult.fields.'System.Tags';

            $detail.AreaPath = $httpResult.fields.'System.AreaPath';
            $detail.TeamProject = $httpResult.fields.'System.TeamProject';
            $detail.IterationPath = $httpResult.fields.'System.IterationPath';
            $detail.CreatedDate = $httpResult.fields.'System.CreatedDate';
            $detail.CreatedBy = $httpResult.fields.'System.CreatedBy'.uniqueName;
            $detail.Priority = $httpResult.fields.'Microsoft.VSTS.Common.Priority';
            $detail.ValueArea = $httpResult.fields.'Microsoft.VSTS.Common.ValueArea';
            $detail.Effort = $httpResult.fields.'Microsoft.VSTS.Scheduling.Effort';
            $detail.Description = $httpResult.fields.'System.Description';
            $detail.Url = $httpResult.url;
        }

        # else {
        #     Write-Warning "Error while getting Task detail, Id: $taskId";
        # }

        return $detail
    }

    # Get Existing SubTask by Title
    # get the backlogs (task list)
    [TaskId] GetSubTaskByTitle([TaskId] $parent, [string] $title) {
        $urlTemplate = "https://{{instance}}/{{organization}}/{{project-name}}/{{team}}/_apis/wit/wiql?api-version={{api-version}}";

        $result = $null;

        $restClient = [RestClient]::new($urlTemplate, $this);

        $query = "
        SELECT [System.Id], [System.Title], [System.State]
        FROM WorkItems
        WHERE [System.TeamProject] = '$($restClient.JsonValueNormalize($this.ProjectName))'
            AND [System.Parent] = $($parent.Id)
            AND [System.Title] = '$title'
            AND System.State <> 'Removed'";

        $payload = @"
        {
            "query": "$query"
        }
"@;
        $httpResult = $restClient.Post($payload);

        if ($httpResult -and $httpResult.workItems.Length -gt 0) {
            $result = [TaskId]::new($httpResult.workItems[0].id, $httpResult.workItems[0].url)
        }

        return $result;
    }

    # Create a new Task
    # doc: https://learn.microsoft.com/en-us/rest/api/azure/devops/wit/work-items/create?view=azure-devops-rest-7.1&tabs=HTTP
    [TaskId] CreateTask([TaskId] $parent, [string] $title, [string] $description, [string] $tags, [string] $iteration) {
        return $this.CreateTask($parent, $title, $description, $this.AreaPath, $tags, $iteration);
    }

    # with area-path specification
    [TaskId] CreateTask([TaskId] $parent, [string] $title, [string] $description, [string] $area, [string] $tags, [string] $iteration) {
        # :type => $Product Backlog Item
        $urlTemplate = "https://{{instance}}/{{organization}}/{{project-name}}/_apis/wit/workitems/:type?api-version={{api-version}}";

        $restClient = [RestClient]::new($urlTemplate, $this)
        $restClient.SetPlaceholder("type", '$Task')

        $payload = @(
            @{
                op    = "add"
                path  = "/fields/System.Title"
                value = "$title"
            },
            @{
                op    = "add"
                path  = "/fields/System.AreaPath"
                value = "$($area)"
            },
            @{
                op    = "add"
                path  = "/fields/System.Description"
                value = "$description"
            },
            @{
                op    = "add";
                path  = "/relations/-";
                value = @{
                    rel = "System.LinkTypes.Hierarchy-Reverse";
                    url = "$($parent.Url)";
                }
            },
            @{
                op    = "add"
                path  = "/fields/System.Tags"
                value = "$tags"
            }
        )

        if ($iteration) {
            $payload = $payload +
            @{
                op    = "add"
                path  = "/fields/System.IterationPath"
                value = "$iteration"
            }
        }

        #$payload = $payload | ConvertTo-Json -Depth 10 -EscapeHandling EscapeNonAscii ---> -EscapeHandling from ps 6.1 version.
        $payload = $payload | ConvertTo-Json -Depth 10
        $httpResult = $restClient.Patch($payload)

        $taskId = $null;
        if ($httpResult) {
            $taskId = [TaskId]::new($httpResult.id, $httpResult.url)
            Write-Output "New PBI created successfully with ID: $taskId.Id"
        }
        else {
            Write-Output "Failed to create a new PBI."
        }

        return $taskId
    }

    # Create a new Pbi
    # doc: https://learn.microsoft.com/en-us/rest/api/azure/devops/wit/work-items/create?view=azure-devops-rest-7.1&tabs=HTTP
    [TaskId] CreatePbi([string] $title, [string] $description, [string] $tags, [string] $iteration) {
        return $this.CreatePbi($title, $description, $this.AreaPath, $tags, $iteration);
    }

    # with area-path specification
    [TaskId] CreatePbi([string] $title, [string] $description, [string] $area, [string] $tags, [string] $iteration) {

        # :type => $Product Backlog Item
        $urlTemplate = "https://{{instance}}/{{organization}}/{{project-name}}/_apis/wit/workitems/:type?api-version={{api-version}}";

        $restClient = [RestClient]::new($urlTemplate, $this)
        $restClient.SetPlaceholder("type", '$Product Backlog Item')

        $payload = @(
            @{
                op    = "add"
                path  = "/fields/System.Title"
                value = "$title"
            },
            @{
                op    = "add"
                path  = "/fields/System.AreaPath"
                value = "$($area)"
            },
            @{
                op    = "add"
                path  = "/fields/System.Description"
                value = "$description"
            },
            @{
                op    = "add"
                path  = "/fields/System.Tags"
                value = "$tags"
            }
            # @{
            #     op    = "add"
            #     path  = "/fields/DQ.Team"
            #     value = "$($this.Team)"
            # },
        )

        if ($iteration) {
            $payload = $payload +
            @{
                op    = "add"
                path  = "/fields/System.IterationPath"
                value = "$iteration"
            }
        }

        $payload = $payload | ConvertTo-Json -Depth 10
        $httpResult = $restClient.Patch($payload)

        $taskId = $null;
        if ($httpResult) {
            $taskId = [TaskId]::new($httpResult.id, $httpResult.url)
            #Write-Output "New PBI created successfully with ID: $taskId.Id"
        }
        else {
            Write-Warning "Failed to create a new PBI with title: $title"
        }

        return $taskId
    }

    # get all comments in a Task
    [PSCustomObject] Task_GetComments([TaskId] $taskId) {
        # https://learn.microsoft.com/en-us/rest/api/azure/devops/wit/comments/get-comments?view=azure-devops-rest-7.2&tabs=HTTP#commentlist
        $urlTemplate = "https://{{instance}}/{{organization}}/{{project-name}}/_apis/wit/workItems/:id/comments?api-version=7.1-preview.4";

        $restClient = [RestClient]::new($urlTemplate, $this);
        $restClient.SetPlaceholder("id", $taskId.Id);

        $httpResult = $restClient.Get();
        return $httpResult;
    }


    # delete a comment
    [bool] Update_Task_DeleteComment([TaskId] $taskId, [string] $commentId) {
        $urlTemplate = "https://{{instance}}/{{organization}}/{{project-name}}/_apis/wit/workItems/:id/comments/:commentId?api-version=7.2-preview.4";

        $restClient = [RestClient]::new($urlTemplate, $this);
        $restClient.SetPlaceholder("id", $taskId.Id);
        $restClient.SetPlaceholder("commentId", $commentId);

        $httpResult = $restClient.Delete();
        if ($httpResult.StatusCode -eq "200") {
            return $true;
        }

        return $false;
    }

    #add a comment in a Task
    [bool] Update_Task_AddComment([TaskId] $taskId, [string] $descriptionFile, [TextFormat] $texFormat, [bool] $automated) {

        # get content on the description parameter
        if ([string]::IsNullOrEmpty($descriptionFile) -or -not (Test-Path $descriptionFile)) {
            throw "$descriptionFile is Invalid descriptionFile parameter";
        }

        $format = "html";
        $description = $null;

        if ($texFormat -eq [TextFormat]::MARKDOWN) {
            $format = "markdown";
            $description = Get-Content $descriptionFile;
        }

        elseif ($texFormat -eq [TextFormat]::HTML) {
            $description = Get-Content $descriptionFile;
        }

        elseif ($texFormat -eq [TextFormat]::SIMPLE) {
            $description = $this.GetHtmlFromSimpleMakerFormat($descriptionFile)
        }

        if ($automated -eq $true) {
            $description = "<strike><b><i><u></u></i></b></strike>" + $description;
        }

        $urlTemplate = "https://{{instance}}/{{organization}}/{{project-name}}/_apis/wit/workItems/:id/comments?format=:format&api-version=7.1-preview.4";

        $restClient = [RestClient]::new($urlTemplate, $this);
        $restClient.SetPlaceholder("id", $taskId.Id);
        $restClient.SetPlaceholder("format", $format);

        $payload = @{ text = $description } | ConvertTo-Json -Depth 10;
        $httpResult = $restClient.Post($payload);

        if ($httpResult) {
            return $true;
        }
        else {
            Write-Warning "Failed to update TASK with description: $description"
            return $false;
        }
    }

    # update description for given task.
    [bool] UpdateTask_Description([TaskId] $taskId, [string] $description) {

        $urlTemplate = "https://{{instance}}/{{organization}}/{{project-name}}/_apis/wit/workitems/:id?api-version={{api-version}}";

        $restClient = [RestClient]::new($urlTemplate, $this)
        $restClient.SetPlaceholder("id", $taskId.Id)

        $payload = @(
            @{
                op    = "replace"
                path  = "/fields/System.Description"
                value = "$($description)"
            }
        )

        $payload = "[$($payload | ConvertTo-Json -Depth 10)]"
        $httpResult = $restClient.Patch($payload)

        if ($httpResult) {
            return $true;
        }
        else {
            Write-Warning "Failed to update TASK with description: $description"
            return $false;
        }
    }

    #endregion


    #region Test Plan and Test Suites

    # get TestPlan info
    [PSObject] GetTestPlan([string] $testPlanId) {        
        $urlTemplate = "https://{{instance}}/{{organization}}/{{project-name}}/_apis/testplan/plans/:planId?api-version={{api-version}}";

        $restClient = [RestClient]::new($urlTemplate, $this);
        $restClient.SetPlaceholder("planId", $testPlanId);

        return $restClient.Get();
    }

    # get the whole test suites tree from given Test Plan Id
    [PSObject] GetTestSuitesByTestPlanId([string] $testPlanId) {
        return $this.GetTestSuitesByTestPlanId($testPlanId, "1");
    }

    [PSObject] GetTestSuitesByTestPlanId([string] $testPlanId, [string] $continuationToken) {
        $urlTemplate = "https://{{instance}}/{{organization}}/{{project-name}}/_apis/testplan/Plans/:planId/suites?continuationToken=:continuationToken&api-version={{api-version}}";

        $restClient = [RestClient]::new($urlTemplate, $this);
        $restClient.SetPlaceholder("planId", $testPlanId);
        $restClient.SetPlaceholder("continuationToken", $continuationToken);
        
        $responseHeaders = @();
        $response = $restClient.GetWithResponseHeaders([ref] $responseHeaders);
        $continuationToken = $responseHeaders["x-ms-continuationtoken"];
        if(-not [String]::IsNullOrEmpty($continuationToken)){
             $response_tmp = $this.GetTestSuitesByTestPlanId($testPlanId, $responseHeaders["x-ms-continuationtoken"]);
             $response.value += $response_tmp.value;
        }
        
        return $response;
    }

    # get the Test Suite from given parent test suite Id, from given test plan tree.
    [PSObject] GetTestSuiteByParentSuiteId([PSObject] $testPlanTree, [string] $parentSuiteId = $null, [string] $name) {
        
        # when parent was't given the return the first test suite
        if(-not $parentSuiteId -and $testPlanTree.value.Count -gt 0) {
            $id = $testPlanTree.value.Item(0).id;
            return $this.GetTestSuiteByParentSuiteId($testPlanTree, $id, $name);
        }

        return $testPlanTree.value | Where-Object { $_.parentSuite.id -eq $parentSuiteId -and $_.name.Replace(' ', '') -eq $name.Replace(' ', '') } | Select-Object -First 1;
    }    

    [PSObject] GetTestSuiteByName([string] $testPlanId, [string] $name) {
        $testSuites = $this.GetTestSuitesByTestPlanId($testPlanId);
        foreach ($tsuite in $testSuites.value) {
            if ($tsuite.name.Replace(' ', '') -eq $name.Replace(' ', '')) {
                return $tsuite;
                break;
            }
        }

        return $null;
    }

    [PSObject] GetTestCases([string] $testPlanId, [string] $testSuiteId) {
        $urlTemplate = "https://{{instance}}/{{organization}}/{{project-name}}/_apis/testplan/Plans/:planId/Suites/:suiteId/TestCase?api-version={{api-version}}"

        $restClient = [RestClient]::new($urlTemplate, $this);
        $restClient.SetPlaceholder("planId", $testPlanId);
        $restClient.SetPlaceholder("suiteId", $testSuiteId);

        return $restClient.Get();
    }

    [TaskId] CreateTestCaseWorkItem([string] $title, [string] $description, [string] $area) {
        if ($null -eq $area) {
            $area = $this.AreaPath;
        }

        $urlTemplate = "https://{{instance}}/{{organization}}/{{project-name}}/_apis/wit/workitems/:type?api-version={{api-version}}";

        $restClient = [RestClient]::new($urlTemplate, $this)
        $restClient.SetPlaceholder("type", '$Test Case')

        $payload = @(
            @{
                op    = "add"
                path  = "/fields/System.Title"
                value = $title
            },
            @{
                op    = "add"
                path  = "/fields/System.AreaPath"
                value = "$($area)"
            },
            @{
                op    = "add"
                path  = "/fields/System.Description"
                value = $description
            },

            @{
                op    = "add"
                path  = "/fields/Microsoft.VSTS.TCM.AutomatedTestName"
                value = $title
            },
            @{
                op    = "add"
                path  = "/fields/Microsoft.VSTS.TCM.AutomatedTestStorage"
                value = $title
            },
            @{
                op    = "add"
                path  = "/fields/Microsoft.VSTS.TCM.AutomatedTestType"
                value = "Postman Test Case"
            },
            @{
                op    = "add"
                path  = "/fields/Microsoft.VSTS.TCM.AutomatedTestId"
                value = "$([guid]::NewGuid())"
            }
        )

        $payload = $payload | ConvertTo-Json -Depth 10
        $httpResult = $restClient.Patch($payload)

        $taskId = $null;
        if ($httpResult) {
            $taskId = [TaskId]::new($httpResult.id, $httpResult.url)
        }

        return $taskId
    }

    # Create a new Test Case in to specific TestSuite
    # return the TestCase id.
    [psobject] CreateTestCase([string] $testPlanId, [string] $testSuiteId, [string] $title, [string] $description, [string] $area) {

        [TaskId] $workItem = $this.CreateTestCaseWorkItem($title, $description, $area);

        if ($null -ne $workItem) {

            $urlTemplate = "https://{{instance}}/{{organization}}/{{project-name}}/_apis/testplan/Plans/:planId/Suites/:suiteId/TestCase?api-version={{api-version}}";

            $restClient = [RestClient]::new($urlTemplate, $this);
            $restClient.SetPlaceholder("planId", $testPlanId);
            $restClient.SetPlaceholder("suiteId", $testSuiteId);

            $payload = '[{
                "pointAssignments": [],
                "workItem": {
                    "id": ' + $workItem.Id + '
                }
            }]';

            return $restClient.Post($payload);
        }

        return $null;
    }

    [PSObject] GetTestConfigurations() {
        $urlTemplate = "https://{{instance}}/{{organization}}/{{project-name}}/_apis/testplan/configurations?api-version={{api-version}}";

        $restClient = [RestClient]::new($urlTemplate, $this);
        return $restClient.Get();
    }

    [PSObject] GetTestConfigurationByName([string] $name) {
        $urlTemplate = "https://{{instance}}/{{organization}}/{{project-name}}/_apis/testplan/configurations?api-version={{api-version}}";

        $restClient = [RestClient]::new($urlTemplate, $this);
        $all = $restClient.Get();

        foreach ($conf in $all.value) {
            if ($conf.name -eq $name) {
                return $conf;
            }
        }

        return $null;
    }

    # Get all TestPoints info from given TestPlan and TestSuite.
    [PSObject] GetTestPoints([string] $testPlanId, [string] $testSuiteId) {
        $urlTemplate = "https://{{instance}}/{{organization}}/{{project-name}}/_apis/test/Plans/:planId/Suites/:suiteId/points&api-version={{api-version}}";

        $restClient = [RestClient]::new($urlTemplate, $this);
        $restClient.SetPlaceholder("planId", $testPlanId);
        $restClient.SetPlaceholder("suiteId", $testSuiteId);

        return $restClient.Get();
    }

    # Get the TestPoint info from given TestCase.
    [PSObject] GetTestPointByTestCase([string] $testPlanId, [string] $testSuiteId, [int] $testCaseId) {
        $urlTemplate = "https://{{instance}}/{{organization}}/{{project-name}}/_apis/test/Plans/:planId/Suites/:suiteId/points?testCaseId=:testCaseId&api-version={{api-version}}";

        $restClient = [RestClient]::new($urlTemplate, $this);
        $restClient.SetPlaceholder("planId", $testPlanId);
        $restClient.SetPlaceholder("suiteId", $testSuiteId);
        $restClient.SetPlaceholder("testCaseId", $testCaseId);

        return $restClient.Get();
    }

    # this method will create a test run which acts as a container for all the test results.
    # return a Run Id.
    [PSObject] CreateTestRunInTestPlan([string] $testPlanId, [string] $testRunName, [System.Collections.ArrayList] $testPointIds, [psobject] $build, [datetime] $startDate) {
        $urlTemplate = "https://{{instance}}/{{organization}}/{{project-name}}/_apis/test/runs?api-version=7.1";
        $restClient = [RestClient]::new($urlTemplate, $this);

        $payload = @{
            automated      = $true
            name           = $testRunName
            build          = @{
                id  = $build.id
                url = $build.url
            }
            buildReference = @{
                id  = $build.id
                url = $build.url
            }
            plan           = @{
                id = $testPlanId
            }
            pointIds       = $testPointIds
            startDate      = $startDate.ToUniversalTime().ToString("yyyy-MM-ddTHH:mm:ss.ffZ")            
        }

        $payload = $payload | ConvertTo-Json -Depth 10

        return $restClient.Post($payload);
    }

    [PSObject] GetPassedTestResultItem([int] $id, [psobject] $testPoint, [psobject] $testCase, [psobject] $build, [datetime] $started, [datetime] $completed, [string] $comment) {

        return @{
            id            = $id
            outcome       = [TestResultOutcome]::Passed.ToString()
            testPoint     = @{
                id  = $testPoint.id
                url = $testPoint.url
            }
            startedDate   = $started.ToUniversalTime().ToString("yyyy-MM-ddTHH:mm:ss.ffZ")
            completedDate = $completed.ToUniversalTime().ToString("yyyy-MM-ddTHH:mm:ss.ffZ")
            state         = [TestResultState]::Completed.ToString()
        };
    }

    [PSObject] GetFailedTestResultItem([int] $id, [psobject] $testPoint, [psobject] $testCase, [psobject] $build, [datetime] $started, [datetime] $completed, [string] $comment, [string] $errorMessage, [string] $stackTrace = $null) {

        $stackTraceNode = $null;
        if ([string]::IsNullOrEmpty($stackTrace) -eq $false) {
            $stackTraceNode = $stackTrace;
        }

        return @{
            id            = $id
            outcome       = [TestResultOutcome]::Failed.ToString()
            testPoint     = @{
                id  = $testPoint.id
                url = $testPoint.url
            }
            startedDate   = $started.ToUniversalTime().ToString("yyyy-MM-ddTHH:mm:ss.ffZ")
            completedDate = $completed.ToUniversalTime().ToString("yyyy-MM-ddTHH:mm:ss.ffZ")
            errorMessage  = $errorMessage
            state         = [TestResultState]::Completed.ToString()
            resultGroupType = [TestResultGroupType]::none.ToString()
            stackTrace    = $stackTraceNode
        };
    }

    [PSObject] GetFailedTestResultItemWithSubResults([int] $id, [psobject] $testPoint, [psobject] $testCase, [psobject] $build, [datetime] $started, [datetime] $completed, [string] $comment, [TestSubResult[]] $subResults) {

        $generalErrorMessage = ($subResults | ForEach-Object { "$($_.displayName): $($_.errorMessage)" }) -join "`n------`n"
        $generalStackTraceNode = ($subResults | ForEach-Object { "$($_.displayName):`n $($_.stackTrace)" }) -join "`n------`n"

        # limit to 1000 chars
        $generalStackTraceNode = $generalStackTraceNode.Substring(0, [math]::Min(1000, $generalStackTraceNode.Length))

        return @{
            id              = $id
            outcome         = [TestResultOutcome]::Failed.ToString()
            startedDate     = $started.ToUniversalTime().ToString("yyyy-MM-ddTHH:mm:ss.ffZ")
            completedDate   = $completed.ToUniversalTime().ToString("yyyy-MM-ddTHH:mm:ss.ffZ")
            state           = [TestResultState]::Completed.ToString()
            resultGroupType = [TestResultGroupType]::orderedTest.ToString()
            subResults      = $subResults
            errorMessage    = $generalErrorMessage
            stackTrace      = $generalStackTraceNode
            testPoint       = @{
                id  = $testPoint.id
                url = $testPoint.url
            }
        };
    }

    [PSObject] AddTestResults([string] $runId, [System.Collections.ArrayList] $results) {

        $urlTemplate = "https://{{instance}}/{{organization}}/{{project-name}}/_apis/test/Runs/:runId/results?api-version=7.1";

        $payload = $results | ConvertTo-Json -Depth 10

        $restClient = [RestClient]::new($urlTemplate, $this);
        $restClient.SetPlaceholder("runId", $runId);

        return $restClient.Post($payload);
    }

    [PSObject] UpdateTestResults([string] $runId, [System.Collections.ArrayList] $results) {

        $urlTemplate = "https://{{instance}}/{{organization}}/{{project-name}}/_apis/test/Runs/:runId/results?api-version={{api-version}}";

        $payload = $results | ConvertTo-Json -Depth 10

        $restClient = [RestClient]::new($urlTemplate, $this);
        $restClient.SetPlaceholder("runId", $runId);

        return $restClient.PatchButPost($payload);
    }

    [PSObject] UpdateTestRun([string] $runId, [psobject] $build) {
        $urlTemplate = "https://{{instance}}/{{organization}}/{{project-name}}/_apis/test/runs/:runId?api-version={{api-version}}";

        $payload = @{
            state = [TestResultState]::Completed.ToString()
        }

        $payload = $payload | ConvertTo-Json -Depth 10

        $restClient = [RestClient]::new($urlTemplate, $this);
        $restClient.SetPlaceholder("runId", $runId);

        return $restClient.PatchButPost($payload);
    }

    [psobject] GetRun([string] $runId) {
        $urlTemplate = "https://{{instance}}/{{organization}}/{{project-name}}/_apis/test/runs/:runId?api-version=7.1"

        $restClient = [RestClient]::new($urlTemplate, $this);
        $restClient.SetPlaceholder("runId", $runId);

        return $restClient.Get();
    }

    #endregion


    #region Git APIs
    
    # return Commit Diff between two commit id.
    # use the "BASE" as farest commit and "TARGET""the recent one
    [PSObject] hidden _GetCommitDifferences([string] $repositoryId, [string] $baseCommitId, [string] $targetCommitId, [int] $count) {
        $urlTemplate = "https://{{instance}}/{{organization}}/{{project-name}}/_apis/git/repositories/:repositoryId/diffs/commits";
        $urlTemplate += "?baseVersion=:baseVersion";
        $urlTemplate += "&baseVersionOptions=previousChange&baseVersionType=commit";
        $urlTemplate += "&targetVersion=:targetVersion";
        $urlTemplate += "&targetVersionOptions=previousChange&targetVersionType=commit";
        $urlTemplate += "&diffCommonCommit=true";
        $urlTemplate += '&$top=:count';
        $urlTemplate += "&api-version={{api-version}}";

        $restClient = [RestClient]::new($urlTemplate, $this);
        $restClient.SetPlaceholder("repositoryId", $repositoryId);
        $restClient.SetPlaceholder("baseVersion", $baseCommitId);
        $restClient.SetPlaceholder("targetVersion", $targetCommitId);
        $restClient.SetPlaceholder("count", $count);

        return $restClient.Get();
    }

    [PSObject] GetCommitDifferences([string] $repositoryId, [string] $baseCommitId, [string] $targetCommitId) {
        $result = $this._GetCommitDifferences($repositoryId, $baseCommitId, $targetCommitId, 1);
        # allChangesIncluded
        if($result.allChangesIncluded -eq $null) {            
            $totalChanges = 0;
            # Sommare dinamicamente tutti i valori delle proprietà in changeCounts
            ($result.changeCounts.PSObject.Properties | ForEach-Object { $totalChanges += $_.Value });
            $result = $this._GetCommitDifferences($repositoryId, $baseCommitId, $targetCommitId, $totalChanges);
        }

        return $result;
    }

    # return filenames (with path) that were changed/added (like as --diff-filter=ACMRTD) 
    # from given commitDiff object (got from the GetBuildDefinitionInfo() method)
    [string[]] GetDiffFiles([psobject] $commitDiff) {
        $changeType = @(
            "add",
            "edit",
            "rename",
            "sourceRename",
            "targetRename"
        )
        $considerThese = $commitDiff.changes | Where-Object { $changeType -contains $_.changeType }
        $result = $considerThese | ForEach-Object { $_.item.path }
        return $result;
    }

    #endregion

    #region Build APIs

    # Get the Builds from Build definition
    [PSObject] GetBuildDefinitionInfo([string] $definitionId) {
        $urlTemplate = "https://{{instance}}/{{organization}}/{{project-name}}/_apis/build/Builds?definitionId=:definitionId&api-version=7.1";

        $restClient = [RestClient]::new($urlTemplate, $this);
        $restClient.SetPlaceholder("definitionId", $definitionId);

        return $restClient.Get();
    }

    # Get the latest build from Build definition
    [PSObject] GetLatestBuildInfo([string] $definitionId) {
        $urlTemplate = "https://{{instance}}/{{organization}}/{{project-name}}/_apis/build/latest/:definitionId?api-version=7.1-preview.1";

        $restClient = [RestClient]::new($urlTemplate, $this);
        $restClient.SetPlaceholder("definitionId", $definitionId);

        return $restClient.Get();
    }

    [PSObject] GetBuildInfo([string] $buildId) {
        $urlTemplate = "https://{{instance}}/{{organization}}/{{project-name}}/_apis/build/builds/:buildId?api-version={{api-version}}";

        $restClient = [RestClient]::new($urlTemplate, $this);
        $restClient.SetPlaceholder("buildId", $buildId);

        return $restClient.Get();
    }

    [PSObject] GetResultDetailsBybuildId([string] $buildId) {
        $urlTemplate = "https://{{instance}}/{{organization}}/{{project-name}}/_apis/test/ResultDetailsByBuild?buildId=:buildId";

        $restClient = [RestClient]::new($urlTemplate, $this);
        $restClient.SetPlaceholder("buildId", $buildId);

        return $restClient.Get();
    }

    [string] GetRunIdFromBuildId([string] $buildId) {

        $result = $this.GetResultDetailsBybuildId($buildId);

        return $result.resultsForGroup[0].results[0].testRun.id;
    }

    # return the latest ($top) successfully executed builds
    [psobject] GetLatestSuccessfullyBuilds($definitionId, $branchName, $limit) {
        $urlTemplate = 'https://{{instance}}/{{organization}}/{{project-name}}/_apis/build/builds?definitions=:definitionId&
        reasonFilter=all&statusFilter=completed&resultFilter=succeeded&properties=variables&$top=:limit&queryOrder=finishTimeDescending&
        branchName=:branchName&api-version={{api-version}}'

        $restClient = [RestClient]::new($urlTemplate, $this);
        $restClient.SetPlaceholder("definitionId", $definitionId);
        $restClient.SetPlaceholder("limit", $limit);
        $restClient.SetPlaceholder("branchName", $branchName);

        return $restClient.Get();
    }

    # Get the ReleaseNumber tagged in the given pipeline build
    [psobject] GetReleaseNumberByBuildTag([psobject] $buildObject) {
        $_ = $buildObject.tags | Where-Object { $_ -match "^ReleaseNumber=(.*)$" };
        if($Matches.count -gt 0) {
            return $Matches[1];
        }
        return $null;
    }

    # return (if any) the build having previous release number than given one
    # $buildList is supposed to be returned by the GetLastSuccessfullBuilds() call 
    [psobject] GetPreviousReleaseNumberByBuildTag([psobject] $buildList, $currentReleaseNumber)
    {
        $result = $buildList | Select-Object -Last 1;
        $thePreviousReleaseNumber = $null;

        # first of all filter out list with ReleaseNumber tag:
        $listWithTags = $buildList.value | Where-Object { $_.tags.count -gt 0 };
        if($listWithTags.count -gt 1) {
            foreach($build in $listWithTags) {
                # get the tag
                $taggedReleaseNumber = $this.GetReleaseNumberByBuildTag($build);
                if($null -ne $taggedReleaseNumber -and $taggedReleaseNumber -ne $currentReleaseNumber) {                    
                    # if($null -eq $thePreviousReleaseNumber) {
                    #     $thePreviousReleaseNumber = $taggedReleaseNumber;                        
                    # }
                    # elseif($taggedReleaseNumber -ne $thePreviousReleaseNumber){
                    #     break;
                    # }

                    $result = $build;
                    break;
                }
            }
        }
        
        return $result;
    }

    #endregion

    
    #region Release APIs
    [PSObject] GetReleaseInfo([string] $releaseId) {
        $urlTemplate = "https://vsrm.{{instance}}/{{organization}}/{{project-name}}/_apis/release/releases/:releaseId?api-version={{api-version}}";

        $restClient = [RestClient]::new($urlTemplate, $this);
        $restClient.SetPlaceholder("releaseId", $releaseId);

        return $restClient.Get();
    }

    #endregion

    #region SendEmail methods

    # Get all Teams in the Project
    [PSObject] GetAllTeams([string] $definitionId) {
        $urlTemplate = "https://{{instance}}/{{organization}}/_apis/projects/{{project-name}}/teams?api-version=7.1";
        $restClient = [RestClient]::new($urlTemplate, $this);

        return $restClient.Get();
    }

    # Get all Teams in the Project
    [PSObject] GetTeam([string] $nameOrId) {
        $urlTemplate = "https://{{instance}}/{{organization}}/_apis/projects/{{project-name}}/teams/:nameOrId?api-version=7.1";
        $restClient = [RestClient]::new($urlTemplate, $this);
        $restClient.SetPlaceholder("nameOrId", $nameOrId);

        return $restClient.Get();
    }

    # Get all Members in the Team
    [PSObject] GetTeamMembers([string] $teamId) {
        $urlTemplate = "https://{{instance}}/{{organization}}/_apis/projects/{{project-name}}/teams/:teamId/members?api-version=7.1";
        $restClient = [RestClient]::new($urlTemplate, $this);
        $restClient.SetPlaceholder("teamId", $teamId);

        return $restClient.Get();
    }

    [bool] SendEmail([psobject] $project, [string] $subject, [array] $recipientIdentities, [array] $workItemIds, [string] $bodyContent) {
        $urlTemplate = "https://{{instance}}/{{organization}}/{{project-name}}/_apis/wit/sendmail?api-version=7.2-preview.1";
        $restClient = [RestClient]::new($urlTemplate, $this);        

        # TEMPLATE
        # {
        #     "message": {
        #       "to": {      
        #         "tfIds": ["3d92e70e-b036-6296-95fc-967dbb75f549"] -> recipient user identity
        #       },
        #       "replyTo": {
        #         "tfIds": ["3d92e70e-b036-6296-95fc-967dbb75f549"] -> user identity
        #       },
        #       "subject": "Test Results Summary",
        #       "body": "Segue risultato dei Test: \r\nTest 1: OK\r\n Test 2: KO\r\n Test 3: In progress...",
        #     },  
        #     "ids": [16862] -> test suite ID
        #   }
        
        $bodyContent = $bodyContent | Out-String

        $payload = @{
            message   = @{
                to      = @{
                    tfIds = $recipientIdentities
                }
                replyTo = @{
                    tfIds = @(  )   # the sender will be the PAT associated user
                }
                cc      = @{ }
                subject = $subject
                body    = $bodyContent
            }
            projectId = $project.id
            ids       = $workItemIds
        } | ConvertTo-Json -Depth 10

        return $restClient.Post($payload)
    }
    
    #endregion

    #region Utility methods...

    # get the content of the remote resource guessing the right endpoint
    # and taking only the path url parameter from specified uri
    [string[]] DownloadMarkdown([uri] $uri) {

        if ($this.Aliases.Contains($uri.Host)) {

        }

        $absolutePath = $uri.AbsolutePath;
        $path = $uri.Query.Split("=")[1];
        if ($absolutePath.EndsWith("_versionControl")) {
            return $this.DownloadMarkdownFromVC($path);
        }
        elseif ($uri.Segments.Contains("git/") -or $uri.Segments.Contains("_git/")) {
            $repository = $uri.Segments[$uri.Segments.Length - 1];
            return $this.DownloadMarkdownFromGit($path, $repository);
        }
        else {
            return $this.DownloadContent($uri);
        }
    }

    # get the content of the remote resource using GIT endpoint
    [string[]] DownloadMarkdownFromGit([string] $path, [string] $repository) {
        $urlTemplate = "https://{{instance}}/{{organization}}/{{project-name}}/_apis/git/repositories/:repository/items?path=:path&api-version={{api-version}}";

        $restClient = [RestClient]::new($urlTemplate, $this);
        $restClient.SetPlaceholder("repository", $repository);
        $restClient.SetPlaceholder("path", $path);

        $currentUri = $restClient.GetCurrentUri();
        $content = $restClient.DownloadContent($currentUri);
        $content = $content.Split("`n");
        return $content;
    }

    # get the content of the remote resource using "Version Control" endpoint
    [string[]] DownloadMarkdownFromVC([string] $path) {
        $urlTemplate = "http://{{instance}}/{{organization}}/{{project-name}}/_apis/tfvc/items?path=:path&api-version={{api-version}}";

        $restClient = [RestClient]::new($urlTemplate, $this);
        $restClient.SetPlaceholder("path", $path);

        $content = $restClient.DownloadContent($restClient.GetCurrentUri());
        $content = $content.Split("`n");
        return $content;
    }

    # return true if given path can be handled by the object
    [bool] CanHandle([string] $path) {
        # it is a local file
        if (Test-Path $path) {
            return $true;
        }
        # when it is a Uri che for instance
        elseif ($path.StartsWith("$($this.Protocol)://$($this.Instance)")) {
            return $true;
        }
        elseif ($path.StartsWith($this.Protocol)) {
            $uri = [System.Uri]::new($path);
            if ($this.Aliases.Contains($uri.Host)) {
                return $true;
            }
        }

        return $false;
    }

    # return SubTasks generated from a Markdown File
    [SubTaskDetail[]] GetTasksFromMDFile([string] $mdFile, [TaskId] $pbiId, [string] $targetIterationPath) {

        $result = [System.Collections.ArrayList]::new();

        # if an MD file was specified
        if ($null -ne $mdFile) {

            $fileContent = $null;

            # if the MD path is a uri, then download it from remote source
            if ($mdFile.StartsWith("http")) {
                $fileContent = $this.DownloadMarkdown($mdFile);
            }
            else {
                $fileContent = Get-Content $mdFile;
            }

            $started = $false;
            $subtask = $null;

            foreach ($line in $fileContent) {
                $theLine = $line.Trim();

                if ($theLine.Length -and !$theLine.StartsWith("--")) {
                    if (!$started -and $theLine.StartsWith("## Done Definition")) {
                        $started = $true;
                    }
                    elseif ($started) {
                        # test if the line starts with ### and caputure the rest
                        if ($theLine -match "###(.*)") {
                            $subtask = [SubTaskDetail]::new($pbiId.Id);

                            $subtask.Title = $Matches.1;
                            $subtask.Title = $subtask.Title.Trim();
                            $subtask.IterationPath = $targetIterationPath;
                        }
                        else {
                            $conv = ($theLine | ConvertTo-Xml).GetElementsByTagName('Object').InnerText
                            $subtask.Description += $conv;

                            # return the object to caller (yield return)
                            # $subtask;
                            $result.Add($subtask);
                        }
                    }
                }
            }
        }

        return $result;
    }

    # convert simple marker format in to HTML
    [string] GetHtmlFromSimpleMakerFormat([string] $file) {

        $result = "";
        $lines = Get-Content $file;

        # when <UL> tag is started
        $ulStarted = $false;

        $i = 1 # line cursor
        # read the file line by line
        $lines | ForEach-Object {
            # get the current line
            $line = $_.Trim()

            $markerPos = $line.IndexOf("--");
            if ($markerPos -eq 0) {
                $line = "- <strike>$($line.Substring(2).Trim())</strike>";
            }

            $markerPos = $line.IndexOf("-");
            if ($markerPos -eq 0) {
                $ulStarted = $true;
                $line = "<li>$($line.Substring(1).Trim())</li>";
            }

            $result += $line
            $i++; # increment the line cursor
        }

        if ($ulStarted -eq $true) {
            $result = "<ul>$($result)</ul>"
        }
        return $result;
    }

    #endregion
}
