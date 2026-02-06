#Requires -Version 5.1
<#
.SYNOPSIS
    ClawFactory management script for Windows
.DESCRIPTION
    Manages ClawFactory instances - start, stop, restart containers
.EXAMPLE
    .\clawfactory.ps1 start
    .\clawfactory.ps1 -Instance bot1 stop
#>

[CmdletBinding()]
param(
    [Parameter(Position=0)]
    [string]$Command = "help",

    [Parameter(Position=1)]
    [string]$Arg1,

    [Alias("i")]
    [string]$Instance
)

$ErrorActionPreference = "Stop"
$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path

# Load default instance configuration
$ConfigFile = Join-Path $ScriptDir ".clawfactory.conf"
if (Test-Path $ConfigFile) {
    Get-Content $ConfigFile | ForEach-Object {
        if ($_ -match '^(\w+)="?([^"]*)"?$') {
            Set-Variable -Name $Matches[1] -Value $Matches[2] -Scope Script
        }
    }
}

# Override with -Instance parameter if provided
if ($Instance) {
    $script:INSTANCE_NAME = $Instance
}

if (-not $script:INSTANCE_NAME) {
    $script:INSTANCE_NAME = "akazaebi"
}

$env:INSTANCE_NAME = $script:INSTANCE_NAME
$env:COMPOSE_PROJECT_NAME = "clawfactory-$script:INSTANCE_NAME"

$ContainerPrefix = "clawfactory-$script:INSTANCE_NAME"

# Load tokens for URLs
$TokenFile = Join-Path $ScriptDir "secrets\tokens.env"
$GatewayToken = ""
$ControllerToken = ""

if (Test-Path $TokenFile) {
    $tokenContent = Get-Content $TokenFile
    $gwVar = "$($script:INSTANCE_NAME)_gateway_token"
    $ctrlVar = "$($script:INSTANCE_NAME)_controller_token"

    foreach ($line in $tokenContent) {
        if ($line -match "^$gwVar=(.*)$") {
            $GatewayToken = $Matches[1]
        }
        if ($line -match "^$ctrlVar=(.*)$") {
            $ControllerToken = $Matches[1]
        }
    }
}

switch ($Command.ToLower()) {
    "start" {
        Push-Location $ScriptDir
        docker compose up -d
        Pop-Location

        Write-Host "✓ ClawFactory [$script:INSTANCE_NAME] started" -ForegroundColor Green
        if ($GatewayToken) {
            Write-Host "  Gateway:    http://localhost:18789/?token=$GatewayToken"
            Write-Host "  Controller: http://localhost:8080/controller?token=$ControllerToken"
        } else {
            Write-Host "  Gateway:    http://localhost:18789"
            Write-Host "  Controller: http://localhost:8080/controller"
        }
    }

    "stop" {
        Push-Location $ScriptDir
        docker compose down
        Pop-Location
        Write-Host "✓ ClawFactory [$script:INSTANCE_NAME] stopped" -ForegroundColor Green
    }

    "restart" {
        Push-Location $ScriptDir
        docker compose up -d --force-recreate
        Pop-Location
        Write-Host "✓ ClawFactory [$script:INSTANCE_NAME] restarted" -ForegroundColor Green
    }

    "rebuild" {
        Write-Host "Rebuilding ClawFactory [$script:INSTANCE_NAME]..." -ForegroundColor Cyan
        Push-Location $ScriptDir
        docker compose build --no-cache
        docker compose up -d --force-recreate
        Pop-Location

        Write-Host "✓ ClawFactory [$script:INSTANCE_NAME] rebuilt and restarted" -ForegroundColor Green
        if ($GatewayToken) {
            Write-Host "  Gateway:    http://localhost:18789/?token=$GatewayToken"
            Write-Host "  Controller: http://localhost:8080/controller?token=$ControllerToken"
        } else {
            Write-Host "  Gateway:    http://localhost:18789"
            Write-Host "  Controller: http://localhost:8080/controller"
        }
    }

    "status" {
        Push-Location $ScriptDir
        docker compose ps -a
        Pop-Location
    }

    "logs" {
        $container = if ($Arg1) { $Arg1 } else { "gateway" }
        docker logs -f "$ContainerPrefix-$container"
    }

    "shell" {
        $container = if ($Arg1) { $Arg1 } else { "gateway" }
        docker exec -it "$ContainerPrefix-$container" /bin/bash
    }

    "controller" {
        Write-Host "Controller UI for [$script:INSTANCE_NAME]:"
        if ($ControllerToken) {
            Write-Host "http://127.0.0.1:8080/controller?token=$ControllerToken"
        } else {
            Write-Host "http://127.0.0.1:8080/controller"
        }
    }

    "audit" {
        $auditData = Invoke-RestMethod -Uri "http://127.0.0.1:8080/audit" -Method Get
        $auditData.entries | Select-Object -Last 10 | ConvertTo-Json -Depth 10
    }

    "info" {
        Write-Host "Instance: $script:INSTANCE_NAME"
        Write-Host "Containers: $ContainerPrefix-{gateway,controller,proxy}"

        if (Test-Path $TokenFile) {
            $tokenContent = Get-Content $TokenFile
            $gwVar = "$($script:INSTANCE_NAME)_gateway_token"
            $ctrlVar = "$($script:INSTANCE_NAME)_controller_token"

            $gwToken = ""
            $ctrlToken = ""

            foreach ($line in $tokenContent) {
                if ($line -match "^$gwVar=(.*)$") { $gwToken = $Matches[1] }
                if ($line -match "^$ctrlVar=(.*)$") { $ctrlToken = $Matches[1] }
            }

            Write-Host ""
            Write-Host "Gateway token:    $(if ($gwToken) { $gwToken } else { '<not set>' })"
            Write-Host "Controller token: $(if ($ctrlToken) { $ctrlToken } else { '<not set>' })"
        }
    }

    "list" {
        Write-Host "Configured instances:"
        if (Test-Path $TokenFile) {
            $instances = Get-Content $TokenFile |
                Where-Object { $_ -match '_gateway_token=' } |
                ForEach-Object { ($_ -split '_gateway_token=')[0] } |
                Sort-Object -Unique
            $instances | ForEach-Object { Write-Host "  $_" }
        } elseif (Test-Path $ConfigFile) {
            Write-Host "  $script:INSTANCE_NAME"
        } else {
            Write-Host "  (none - run install.ps1 first)"
        }

        Write-Host ""
        Write-Host "Running containers:"
        $containers = docker ps --filter "name=clawfactory-" --format "table {{.Names}}`t{{.Status}}" 2>$null
        if ($containers) {
            $containers
        } else {
            Write-Host "  (none)"
        }
    }

    "snapshot" {
        $subcommand = if ($Arg1) { $Arg1 } else { "help" }

        switch ($subcommand.ToLower()) {
            "keygen" {
                $ControllerEnv = Join-Path $ScriptDir "secrets\$script:INSTANCE_NAME\controller.env"

                if (-not (Test-Path $ControllerEnv)) {
                    Write-Host "Error: Controller env file not found: $ControllerEnv" -ForegroundColor Red
                    exit 1
                }

                # Generate a random 32-byte hex key (64 hex characters)
                $bytes = [System.Array]::CreateInstance([byte], 32)
                $rng = [System.Security.Cryptography.RandomNumberGenerator]::Create()
                $rng.GetBytes($bytes)
                $SnapshotKey = [BitConverter]::ToString($bytes).Replace("-", "").ToLower()

                # Check if key already exists
                $envContent = Get-Content $ControllerEnv -Raw
                if ($envContent -match 'SNAPSHOT_ENCRYPTION_KEY=') {
                    Write-Host "Snapshot encryption key already exists in $ControllerEnv"
                    $existingKey = ($envContent -split "`n" | Where-Object { $_ -match 'SNAPSHOT_ENCRYPTION_KEY=' }) -replace 'SNAPSHOT_ENCRYPTION_KEY=', ''
                    Write-Host "Current key: $existingKey"
                } else {
                    # Add key to controller.env
                    Add-Content -Path $ControllerEnv -Value "`n# Snapshot encryption key`nSNAPSHOT_ENCRYPTION_KEY=$SnapshotKey"
                    Write-Host "✓ Generated snapshot encryption key: $SnapshotKey" -ForegroundColor Green
                    Write-Host "✓ Saved to: $ControllerEnv" -ForegroundColor Green
                    Write-Host ""
                    Write-Host "Restart the controller to apply:"
                    Write-Host "  .\clawfactory.ps1 restart"
                }
            }
            default {
                Write-Host "Usage: .\clawfactory.ps1 snapshot keygen"
                Write-Host ""
                Write-Host "Subcommands:"
                Write-Host "  keygen    Generate snapshot encryption key"
            }
        }
    }

    default {
        Write-Host "ClawFactory - Agent Runtime [$script:INSTANCE_NAME]" -ForegroundColor Cyan
        Write-Host ""
        Write-Host "Usage: .\clawfactory.ps1 [-Instance <name>] <command>"
        Write-Host ""
        Write-Host "Options:"
        Write-Host "  -Instance, -i <name>   Specify instance (default: from .clawfactory.conf)"
        Write-Host ""
        Write-Host "Commands:"
        Write-Host "  start             Start containers"
        Write-Host "  stop              Stop all containers"
        Write-Host "  restart           Restart all containers"
        Write-Host "  rebuild           Rebuild images and restart"
        Write-Host "  status            Show container status"
        Write-Host "  logs [service]    Follow logs (gateway/proxy/controller)"
        Write-Host "  shell [service]   Open shell in container"
        Write-Host "  controller        Show controller URL"
        Write-Host "  audit             Show recent audit log"
        Write-Host "  info              Show instance info and tokens"
        Write-Host "  list              List all instances and running containers"
        Write-Host "  snapshot keygen   Generate snapshot encryption key"
        Write-Host ""
        Write-Host "Examples:"
        Write-Host "  .\clawfactory.ps1 start                # Start default instance"
        Write-Host "  .\clawfactory.ps1 -i bot1 start        # Start 'bot1' instance"
        Write-Host "  .\clawfactory.ps1 -i bot1 stop         # Stop 'bot1' instance"
        Write-Host "  .\clawfactory.ps1 list                 # List all instances"
        Write-Host "  .\clawfactory.ps1 snapshot keygen      # Generate encryption key"
        Write-Host ""
        Write-Host "Local access:"
        if ($GatewayToken) {
            Write-Host "  Gateway:    http://localhost:18789/?token=`$GatewayToken"
            Write-Host "  Controller: http://localhost:8080/controller?token=`$ControllerToken"
            Write-Host ""
            Write-Host "Run '.\clawfactory.ps1 info' to see your tokens"
        } else {
            Write-Host "  Gateway:    http://localhost:18789"
            Write-Host "  Controller: http://localhost:8080/controller"
        }
    }
}
