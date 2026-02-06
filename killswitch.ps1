#Requires -Version 5.1
#Requires -RunAsAdministrator
<#
.SYNOPSIS
    Emergency killswitch for ClawFactory
.DESCRIPTION
    Stops all containers and optionally blocks network traffic
.EXAMPLE
    .\killswitch.ps1 lock
    .\killswitch.ps1 restore
#>

[CmdletBinding()]
param(
    [Parameter(Position=0)]
    [ValidateSet("lock", "restore", "help")]
    [string]$Action = "help"
)

$ErrorActionPreference = "Stop"
$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$FirewallRuleName = "ClawFactory-Killswitch"

switch ($Action.ToLower()) {
    "lock" {
        Write-Host "🔒 KILL SWITCH ACTIVATED" -ForegroundColor Red
        Write-Host ""

        # Stop Docker stack
        Write-Host "Stopping containers..."
        Push-Location $ScriptDir
        try {
            docker compose down --timeout 5 2>$null
        } catch {
            Write-Warning "Failed to stop some containers: $_"
        }
        Pop-Location

        # Block outbound traffic using Windows Firewall
        Write-Host "Applying restrictive firewall..."
        try {
            # Create a blocking rule for Docker
            $ruleExists = Get-NetFirewallRule -DisplayName $FirewallRuleName -ErrorAction SilentlyContinue
            if ($ruleExists) {
                Remove-NetFirewallRule -DisplayName $FirewallRuleName
            }

            # Block all Docker network traffic (except localhost)
            New-NetFirewallRule -DisplayName $FirewallRuleName `
                -Description "Emergency killswitch - blocks ClawFactory network access" `
                -Direction Outbound `
                -Action Block `
                -RemoteAddress Any `
                -Program "*\docker*" `
                -Enabled True | Out-Null

            Write-Host "✓ Firewall rules applied" -ForegroundColor Green
        } catch {
            Write-Warning "Could not apply firewall rules (requires admin): $_"
        }

        Write-Host ""
        Write-Host "✓ System locked. All containers stopped." -ForegroundColor Green
        Write-Host "  Run '.\killswitch.ps1 restore' to restore."
    }

    "restore" {
        Write-Host "🔓 Restoring system..." -ForegroundColor Cyan

        # Remove firewall rules
        Write-Host "Restoring firewall rules..."
        try {
            $ruleExists = Get-NetFirewallRule -DisplayName $FirewallRuleName -ErrorAction SilentlyContinue
            if ($ruleExists) {
                Remove-NetFirewallRule -DisplayName $FirewallRuleName
                Write-Host "✓ Firewall rules removed" -ForegroundColor Green
            } else {
                Write-Host "  (No killswitch rules found)"
            }
        } catch {
            Write-Warning "Could not remove firewall rules: $_"
        }

        # Restart Docker stack
        Write-Host "Starting containers..."
        Push-Location $ScriptDir
        try {
            docker compose up -d
        } catch {
            Write-Error "Failed to start containers: $_"
        }
        Pop-Location

        Write-Host ""
        Write-Host "✓ System restored." -ForegroundColor Green
    }

    default {
        Write-Host "ClawFactory Kill Switch" -ForegroundColor Red
        Write-Host ""
        Write-Host "Usage: .\killswitch.ps1 [lock|restore]"
        Write-Host ""
        Write-Host "Commands:"
        Write-Host "  lock    - Stop everything, lock down network"
        Write-Host "  restore - Restore normal operation"
        Write-Host ""
        Write-Host "Note: Requires administrator privileges for firewall management"
    }
}
