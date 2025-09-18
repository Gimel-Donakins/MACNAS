# NAS Access Manager - PowerShell Version
# Configuration - Update these values
$NAS_SERVER_IP = "your.nas.server.ip"
$API_ENDPOINT = "http://$NAS_SERVER_IP`:3000/api"
$API_KEY = "your_api_key_here"
$SHARE_NAME = "NAS"

# Function to make API calls with better error handling
function Invoke-NasApiCall {
    param(
        [string]$Endpoint,
        [string]$Method = "GET",
        [hashtable]$Body = @{}
    )
    
    try {
        $headers = @{
            "Content-Type" = "application/json"
        }
        
        if ($Method -eq "POST" -and $Body.Count -gt 0) {
            $jsonBody = $Body | ConvertTo-Json
            $response = Invoke-RestMethod -Uri $Endpoint -Method $Method -Headers $headers -Body $jsonBody -TimeoutSec 30
        } else {
            $response = Invoke-RestMethod -Uri $Endpoint -Method $Method -Headers $headers -TimeoutSec 30
        }
        
        return $response
    }
    catch {
        Write-Host "❌ API Error: $($_.Exception.Message)" -ForegroundColor Red
        if ($_.Exception.Response) {
            Write-Host "   Status Code: $($_.Exception.Response.StatusCode)" -ForegroundColor Red
        }
        return $null
    }
}

# Function to format time remaining
function Format-TimeRemaining {
    param([long]$Milliseconds)
    
    if ($Milliseconds -le 0) { return "Expired" }
    
    $timeSpan = [TimeSpan]::FromMilliseconds($Milliseconds)
    if ($timeSpan.TotalDays -ge 1) {
        return "$([math]::Floor($timeSpan.TotalDays))d $($timeSpan.Hours)h $($timeSpan.Minutes)m"
    } elseif ($timeSpan.TotalHours -ge 1) {
        return "$([math]::Floor($timeSpan.TotalHours))h $($timeSpan.Minutes)m"
    } else {
        return "$($timeSpan.Minutes)m $($timeSpan.Seconds)s"
    }
}

# Function to grant access
function Grant-Access {
    Write-Host "`n🔓 Requesting NAS access..." -ForegroundColor Yellow
    
    $body = @{ apiKey = $API_KEY }
    $response = Invoke-NasApiCall -Endpoint "$API_ENDPOINT/grant-access" -Method "POST" -Body $body
    
    if ($response -and $response.success) {
        Write-Host "✅ Access granted successfully!" -ForegroundColor Green
        Write-Host "   IP Address: $($response.ip)" -ForegroundColor Cyan
        Write-Host "   Expires: $($response.expiresAt)" -ForegroundColor Cyan
        Write-Host "   Duration: $($response.expiresIn)" -ForegroundColor Cyan
        Write-Host "`nYou can now access the NAS at \\$NAS_SERVER_IP\$SHARE_NAME" -ForegroundColor Green
    } elseif ($response) {
        Write-Host "❌ Access denied: $($response.message)" -ForegroundColor Red
    }
}

# Function to check access status
function Check-Status {
    Write-Host "`n📊 Checking access status..." -ForegroundColor Yellow
    
    $response = Invoke-NasApiCall -Endpoint "$API_ENDPOINT/status"
    
    if ($response -and $response.success) {
        Write-Host "   Your IP: $($response.ip)" -ForegroundColor Cyan
        
        if ($response.hasAccess) {
            Write-Host "✅ You currently have access" -ForegroundColor Green
            Write-Host "   Expires: $($response.expiresAt)" -ForegroundColor Cyan
            $remaining = Format-TimeRemaining -Milliseconds $response.timeRemaining
            Write-Host "   Time remaining: $remaining" -ForegroundColor Cyan
        } else {
            Write-Host "❌ You do not have access" -ForegroundColor Red
            Write-Host "   Run 'Grant Access' to get 14-hour access" -ForegroundColor Yellow
        }
    }
}

# Function to revoke access
function Revoke-Access {
    Write-Host "`n🔒 Revoking NAS access..." -ForegroundColor Yellow
    
    $body = @{ apiKey = $API_KEY }
    $response = Invoke-NasApiCall -Endpoint "$API_ENDPOINT/revoke-access" -Method "POST" -Body $body
    
    if ($response -and $response.success) {
        Write-Host "✅ Access revoked successfully" -ForegroundColor Green
        Write-Host "   IP Address: $($response.ip)" -ForegroundColor Cyan
    } elseif ($response) {
        Write-Host "❌ Error: $($response.message)" -ForegroundColor Red
    }
}

# Function to open NAS in File Explorer
function Open-Nas {
    Write-Host "`n📁 Opening NAS in File Explorer..." -ForegroundColor Yellow
    
    try {
        Start-Process "explorer.exe" -ArgumentList "\\$NAS_SERVER_IP"
        Write-Host "✅ File Explorer opened" -ForegroundColor Green
    }
    catch {
        Write-Host "❌ Failed to open File Explorer: $($_.Exception.Message)" -ForegroundColor Red
    }
}

# Function to map network drive
function Map-Drive {
    Write-Host "`n🗺️  Mapping NAS as network drive..." -ForegroundColor Yellow
    
    # Check if Z: is already in use
    if (Get-PSDrive -Name "Z" -ErrorAction SilentlyContinue) {
        Write-Host "⚠️  Drive Z: is already in use" -ForegroundColor Yellow
        $continue = Read-Host "Do you want to disconnect it first? (y/n)"
        if ($continue -eq "y" -or $continue -eq "Y") {
            try {
                Remove-PSDrive -Name "Z" -Force
                net use Z: /delete /y | Out-Null
                Write-Host "   Disconnected existing Z: drive" -ForegroundColor Green
            }
            catch {
                Write-Host "❌ Failed to disconnect Z: drive" -ForegroundColor Red
                return
            }
        } else {
            return
        }
    }
    
    try {
        $nasPath = "\\$NAS_SERVER_IP\$SHARE_NAME"
        net use Z: $nasPath /persistent:yes
        
        if ($LASTEXITCODE -eq 0) {
            Write-Host "✅ Drive Z: mapped successfully!" -ForegroundColor Green
            Write-Host "   Path: $nasPath" -ForegroundColor Cyan
            
            $open = Read-Host "Open drive Z: in File Explorer? (y/n)"
            if ($open -eq "y" -or $open -eq "Y") {
                Start-Process "explorer.exe" -ArgumentList "Z:\"
            }
        } else {
            Write-Host "❌ Failed to map drive. Make sure you have access first." -ForegroundColor Red
        }
    }
    catch {
        Write-Host "❌ Error mapping drive: $($_.Exception.Message)" -ForegroundColor Red
    }
}

# Main menu function
function Show-Menu {
    Clear-Host
    Write-Host "🏠 NAS Access Manager" -ForegroundColor Cyan
    Write-Host "=====================" -ForegroundColor Cyan
    Write-Host "Server: $NAS_SERVER_IP" -ForegroundColor Gray
    Write-Host ""
    Write-Host "1. 🔓 Grant Access (14 hours)" -ForegroundColor White
    Write-Host "2. 📊 Check Access Status" -ForegroundColor White  
    Write-Host "3. 🔒 Revoke Access" -ForegroundColor White
    Write-Host "4. 📁 Open NAS in File Explorer" -ForegroundColor White
    Write-Host "5. 🗺️  Map NAS as Network Drive (Z:)" -ForegroundColor White
    Write-Host "6. ❌ Exit" -ForegroundColor White
    Write-Host ""
}

# Main program loop
do {
    Show-Menu
    $choice = Read-Host "Enter your choice (1-6)"
    
    switch ($choice) {
        "1" { Grant-Access }
        "2" { Check-Status }
        "3" { Revoke-Access }
        "4" { Open-Nas }
        "5" { Map-Drive }
        "6" { 
            Write-Host "`n👋 Goodbye!" -ForegroundColor Cyan
            exit 
        }
        default { 
            Write-Host "`n❌ Invalid choice. Please enter 1-6." -ForegroundColor Red 
        }
    }
    
    if ($choice -ne "6") {
        Write-Host "`nPress any key to continue..." -ForegroundColor Gray
        $null = $Host.UI.RawUI.ReadKey("NoEcho,IncludeKeyDown")
    }
    
} while ($choice -ne "6")