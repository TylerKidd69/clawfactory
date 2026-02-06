# Wrapper to run installer with pre-filled responses
Push-Location "C:\Users\Tyler\OneDrive\Documents\AI\clawfactory"

# Instance name
Write-Host "akazaebi"
"akazaebi" | Out-File -FilePath responses.txt

# Use saved config
Write-Host "Y"
"Y" | Out-File -FilePath responses.txt -Append

Get-Content responses.txt | .\install.ps1

Remove-Item responses.txt -ErrorAction SilentlyContinue
Pop-Location
