#Requires -Version 5.1

<#
.SYNOPSIS
    Creates a partial, sparse clone of a Git repository.

.DESCRIPTION
    Wraps the Git partial-clone and sparse-checkout flow:

        git clone --no-checkout --filter=blob:none --sparse -b <branch> <repo> <destination>
        git -C <destination> sparse-checkout set <paths>
        git -C <destination> checkout <branch>

    Any missing input is prompted for. If a step fails after the clone starts,
    the partial clone is removed.

.PARAMETER Repository
    Git repository URL.

.PARAMETER Destination
    Local clone destination. Defaults to the repository name.

.PARAMETER Branch
    Branch to check out. Defaults to the remote's default branch.

.PARAMETER SparsePath
    One or more repository directories to include in the sparse checkout.

.EXAMPLE
    .\Invoke-SparseClone.ps1 -Repository git@github.com:user/repo.git `
        -Destination my-repo -Branch main -SparsePath path1, path2/path3

.EXAMPLE
    .\Invoke-SparseClone.ps1 -Repository git@github.com:user/repo.git -Verbose

    Prompts for the destination, branch, and paths, and shows each step.

.OUTPUTS
    PSCustomObject with Repository, Path, Branch, and SparsePath properties.
#>
[CmdletBinding(SupportsShouldProcess)]
[OutputType([pscustomobject])]
param(
    [Parameter()]
    [Alias('Repo', 'Url')]
    [string]$Repository,

    [Parameter()]
    [Alias('Dest')]
    [string]$Destination,

    [Parameter()]
    [string]$Branch,

    [Parameter()]
    [Alias('Path')]
    [string[]]$SparsePath
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function Invoke-Git {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string[]]$Arguments,

        [object]$InputObject
    )

    Write-Verbose "git $($Arguments -join ' ')"

    if ($PSBoundParameters.ContainsKey('InputObject')) {
        $InputObject | & git @Arguments
    }
    else {
        & git @Arguments
    }

    if ($LASTEXITCODE -ne 0) {
        throw "git $($Arguments[0]) failed with exit code $LASTEXITCODE."
    }
}

function Read-RequiredInput {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]$Prompt,

        [string]$Default
    )

    if (-not [Environment]::UserInteractive) {
        throw "$Prompt was not provided and the session is not interactive."
    }

    $suffix = if ($Default) { " [$Default]" } else { '' }
    $reply = Read-Host -Prompt "$Prompt$suffix"
    if ([string]::IsNullOrWhiteSpace($reply)) { $Default } else { $reply.Trim() }
}

function ConvertTo-SparseDirectory {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory, ValueFromPipeline)]
        [string]$Path
    )

    process {
        $normalized = ($Path.Trim() -replace '\\', '/') -replace '^(\./)+', '' -replace '/+$', ''
        if ($normalized) { $normalized }
    }
}

if (-not (Get-Command -Name git -CommandType Application -ErrorAction SilentlyContinue)) {
    throw 'Git is not installed or not on PATH.'
}

if (-not $Repository) {
    $Repository = Read-RequiredInput -Prompt 'Repository URL'
}
if (-not $Repository) { throw 'Repository URL is required.' }

if (-not $Destination) {
    $defaultName = ($Repository.TrimEnd('/', '\') -split '[/\\:]')[-1] -replace '\.git$', ''
    $Destination = Read-RequiredInput -Prompt 'Local clone destination' -Default $defaultName
}
if (-not $Destination) { throw 'Destination is required.' }

if (Test-Path -LiteralPath $Destination) {
    throw "Destination already exists: $Destination"
}

if (-not $Branch) {
    $Branch = Read-RequiredInput -Prompt 'Branch (blank for remote default)'
}

if (-not $SparsePath) {
    Write-Host 'Enter sparse checkout directories, one per line. Press ENTER on an empty line to finish.'
    $SparsePath = while ($true) {
        $entry = Read-RequiredInput -Prompt 'Path'
        if (-not $entry) { break }
        $entry
    }
}

$SparsePath = @($SparsePath | ConvertTo-SparseDirectory)
if ($SparsePath.Count -eq 0) {
    throw 'At least one sparse checkout path is required.'
}

$branchLabel = if ($Branch) { $Branch } else { '<remote default>' }
Write-Verbose "Repository:  $Repository"
Write-Verbose "Destination: $Destination"
Write-Verbose "Branch:      $branchLabel"
Write-Verbose "Paths:       $($SparsePath -join ', ')"

if (-not $PSCmdlet.ShouldProcess($Destination, "Sparse clone $Repository")) {
    return
}

$cloneStarted = $false
$succeeded = $false

try {
    Write-Verbose '[1/3] Cloning repository'
    $cloneArgs = @('clone', '--no-checkout', '--filter=blob:none', '--sparse')
    if ($Branch) { $cloneArgs += @('-b', $Branch) }
    $cloneArgs += @('--', $Repository, $Destination)

    $cloneStarted = $true
    Invoke-Git -Arguments $cloneArgs | Out-Host

    if (-not $Branch) {
        $Branch = (Invoke-Git -Arguments @('-C', $Destination, 'symbolic-ref', '--short', 'HEAD') |
            Select-Object -First 1).Trim()
    }

    Write-Verbose '[2/3] Configuring sparse checkout paths'
    Invoke-Git -Arguments @('-C', $Destination, 'sparse-checkout', 'set', '--cone', '--stdin') `
        -InputObject $SparsePath | Out-Host

    Write-Verbose "[3/3] Checking out branch: $Branch"
    Invoke-Git -Arguments @('-C', $Destination, 'checkout', $Branch) | Out-Host

    $succeeded = $true
}
finally {
    if ($cloneStarted -and -not $succeeded -and (Test-Path -LiteralPath $Destination)) {
        Write-Warning "Failed; removing partial clone: $Destination"
        Remove-Item -LiteralPath $Destination -Recurse -Force -ErrorAction SilentlyContinue
    }
}

[pscustomobject]@{
    Repository = $Repository
    Path       = (Resolve-Path -LiteralPath $Destination).Path
    Branch     = $Branch
    SparsePath = $SparsePath
}
