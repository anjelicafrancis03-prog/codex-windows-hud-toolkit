[CmdletBinding()]
param(
    [Parameter(Mandatory = $true, Position = 0)]
    [ValidateSet("status-json", "list-json", "switch-json", "test-json", "call-json")]
    [string]$Command,

    [Parameter(Position = 1)]
    [string]$Profile = ""
)

$ErrorActionPreference = "Stop"

function Write-Json {
    param([object]$Value)
    $Value | ConvertTo-Json -Depth 10 -Compress
}

$profiles = @(
    [pscustomobject]@{
        name = "primary"
        model = "local"
        baseUrl = "local"
        openAIKey = ""
    },
    [pscustomobject]@{
        name = "remote-a"
        model = "example-model"
        baseUrl = "https://example.invalid/v1"
        openAIKey = "****1111"
    },
    [pscustomobject]@{
        name = "remote-b"
        model = "example-model"
        baseUrl = "https://example.invalid/v1"
        openAIKey = "****2222"
    }
)

switch ($Command) {
    "status-json" {
        Write-Json @{
            ok = $true
            data = @{
                effectiveProfile = "primary"
                model = "local"
                baseUrl = "local"
                openAIKey = ""
            }
        }
    }
    "list-json" {
        Write-Json @{
            ok = $true
            data = @{
                profiles = $profiles
            }
        }
    }
    "switch-json" {
        Write-Json @{
            ok = $true
            data = @{
                profile = $Profile
            }
        }
    }
    "test-json" {
        Write-Json @{
            ok = $true
            data = @{
                profile = $Profile
                message = "test passed"
            }
        }
    }
    "call-json" {
        Write-Json @{
            ok = $true
            data = @{
                profile = $Profile
                message = "call passed"
            }
        }
    }
}
