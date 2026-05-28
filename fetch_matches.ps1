$apiKey = "RGAPI-b354c937-3830-4abf-9ed1-30fcc6e53b08"
$headers = @{ "X-Riot-Token" = $apiKey }
$baseDir = "C:\Users\carlos\Desktop\Scout\Scout GOD\data"
if (-not (Test-Path $baseDir)) { New-Item -ItemType Directory -Path $baseDir | Out-Null }

$players = @(
    @{ slug='kenai';   puuid='rcyJojdtgGDZM3pTurnX4xQZOxzP16QphEFfALQMDhCf0elWwiO9UW_Xxov21EdYklzX6u2E3hL9aw' },
    @{ slug='muzan';   puuid='pQ3s_Au7qK1eZlgRsLwejX1vyAlcY55LFTr8zbU4keL-NsXxgRM1Pw35olXJ26Qd4LkQ0Btb7Y6tog' },
    @{ slug='rossi';   puuid='-eQrGru-FIai_ABWr5nx50ns-jgmys4yMtwD5gPC9PkoBX1LT_8e9migJz1eQiBWqM1pHEe9rBmWmg' },
    @{ slug='zeyfrom'; puuid='VebT7cLMTpv2RUASx0c84_cfr0RJ5HvLcl3Xq-yq5M2jTpJNAg9gHTIt3PZbwJKil6euNmjIiLurqA' },
    @{ slug='kirby';   puuid='fEoOhwJFUf7m9fHRxFICAIAcpxUPyw2Qg_6TdG1Hap8MjA05oEVuaazKyEeFQZiYNeRifSy9rx4JTw' }
)

function Invoke-Riot($url) {
    $retries = 0
    while ($true) {
        try {
            return Invoke-RestMethod -Uri $url -Headers $headers -ErrorAction Stop
        } catch {
            $code = $null
            try { $code = $_.Exception.Response.StatusCode.value__ } catch {}
            if ($code -eq 429) {
                $wait = 30
                try { $hh = $_.Exception.Response.Headers["Retry-After"]; if ($hh) { $wait = [int]$hh + 1 } } catch {}
                Write-Host "[429] waiting $wait s..."
                Start-Sleep -Seconds $wait
                $retries++
            } elseif ($code -eq 404) {
                return $null
            } elseif ($retries -lt 3) {
                Write-Host "[ERR $code] retry in 5s: $url"
                Start-Sleep -Seconds 5
                $retries++
            } else {
                Write-Host "[FATAL] $url :: $($_.Exception.Message)"
                return $null
            }
        }
    }
}

foreach ($p in $players) {
    $slug = $p.slug; $puuid = $p.puuid
    Write-Host "===== $slug ====="
    $outFile = Join-Path $baseDir "matches_$slug.json"
    if (Test-Path $outFile) { Write-Host "Already exists - skipping $slug"; continue }

    $matchUrl = "https://americas.api.riotgames.com/lol/match/v5/matches/by-puuid/$puuid/ids?queue=420&start=0&count=100"
    $ids = Invoke-Riot $matchUrl
    Start-Sleep -Milliseconds 1300
    if (-not $ids) { Write-Host "No IDs for $slug"; continue }
    Write-Host ("  {0} match IDs" -f $ids.Count)

    $results = New-Object System.Collections.ArrayList
    $i = 0
    foreach ($id in $ids) {
        $i++
        $m = Invoke-Riot "https://americas.api.riotgames.com/lol/match/v5/matches/$id"
        Start-Sleep -Milliseconds 1300
        if (-not $m) { continue }

        $me = $m.info.participants | Where-Object { $_.puuid -eq $puuid } | Select-Object -First 1
        if (-not $me) { continue }
        $enemy = $m.info.participants | Where-Object { $_.puuid -ne $puuid -and $_.teamPosition -eq $me.teamPosition -and $me.teamPosition -ne "" } | Select-Object -First 1

        $primaryRune = $null; $secondaryStyle = $null; $primaryStyle = $null
        try {
            $primaryStyle = $me.perks.styles[0].style
            $primaryRune = $me.perks.styles[0].selections[0].perk
            $secondaryStyle = $me.perks.styles[1].style
        } catch {}

        $kp = $null; $dmgShare = $null
        try {
            if ($me.challenges -and $me.challenges.killParticipation) { $kp = [math]::Round($me.challenges.killParticipation * 100, 1) }
            if ($me.challenges -and $me.challenges.teamDamagePercentage) { $dmgShare = [math]::Round($me.challenges.teamDamagePercentage * 100, 1) }
        } catch {}

        $entry = [ordered]@{
            matchId = $id
            gameCreation = $m.info.gameCreation
            duration = [int]$m.info.gameDuration
            win = [bool]$me.win
            champion = $me.championName
            championId = [int]$me.championId
            position = $me.teamPosition
            lane = $me.lane
            k = [int]$me.kills; d = [int]$me.deaths; a = [int]$me.assists
            cs = [int]($me.totalMinionsKilled + $me.neutralMinionsKilled)
            gold = [int]$me.goldEarned
            dmg = [int]$me.totalDamageDealtToChampions
            dmgTaken = [int]$me.totalDamageTaken
            vs = [int]$me.visionScore
            wardsPlaced = [int]$me.wardsPlaced
            wardsKilled = [int]$me.wardsKilled
            controlWards = [int]$me.visionWardsBoughtInGame
            level = [int]$me.champLevel
            items = @([int]$me.item0,[int]$me.item1,[int]$me.item2,[int]$me.item3,[int]$me.item4,[int]$me.item5,[int]$me.item6)
            summs = @([int]$me.summoner1Id,[int]$me.summoner2Id)
            primaryStyle = $primaryStyle
            primaryRune = $primaryRune
            secondaryStyle = $secondaryStyle
            kp = $kp
            dmgShare = $dmgShare
            enemyChamp = if ($enemy) { $enemy.championName } else { $null }
            enemyK = if ($enemy) { [int]$enemy.kills } else { $null }
            enemyD = if ($enemy) { [int]$enemy.deaths } else { $null }
            enemyA = if ($enemy) { [int]$enemy.assists } else { $null }
            enemyCS = if ($enemy) { [int]($enemy.totalMinionsKilled + $enemy.neutralMinionsKilled) } else { $null }
            enemyGold = if ($enemy) { [int]$enemy.goldEarned } else { $null }
        }
        [void]$results.Add($entry)
        if ($i % 10 -eq 0) { Write-Host ("  {0} : {1}/{2}" -f $slug, $i, $ids.Count) }
    }

    $json = $results | ConvertTo-Json -Depth 4
    [System.IO.File]::WriteAllText($outFile, $json, [System.Text.Encoding]::UTF8)
    Write-Host ("  Wrote: {0} ({1} matches)" -f $outFile, $results.Count)
}

Write-Host "===== DONE ====="
