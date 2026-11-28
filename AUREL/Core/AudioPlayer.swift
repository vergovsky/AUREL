$file = ".\AUREL\Core\AudioPlayer.swift"
$content = Get-Content $file -Raw

$oldResume = @'
                activeDeck.stop()
                activeDeck.load(url: currentTrack!.url)
'@
$newResume = @'
                activeDeck.stop()
                try activeDeck.load(url: currentTrack!.url)
'@

$oldPlayback = @'
                activeDeck.stop()
                activeDeck.load(url: currentTrack!.url)
'@

$oldSeek = @'
        activeDeck.stop()
        activeDeck.load(url: currentTrack!.url)

        currentTime = safeSeconds
'@
$newSeek = @'
        activeDeck.stop()
        do {
            try activeDeck.load(url: currentTrack!.url)
        } catch {
            isPlaying = false
            lastError = "Ошибка загрузки трека при перемотке: \(error.localizedDescription)"
            updateNowPlayingInfo(force: true)
            return
        }

        currentTime = safeSeconds
'@

if (-not $content.Contains($oldSeek)) {
    throw "Не найден блок seek. Файл не изменён."
}

$content = $content.Replace($oldSeek, $newSeek)

$pattern = '(?m)^(\s*)activeDeck\.load\(url: currentTrack!\.url\)$'
$matches = [regex]::Matches($content, $pattern)

if ($matches.Count -ne 2) {
    throw "Ожидалось два оставшихся вызова, найдено: $($matches.Count). Файл не изменён дальше."
}

$content = [regex]::Replace(
    $content,
    $pattern,
    '${1}try activeDeck.load(url: currentTrack!.url)'
)

$content = $content.Replace(
    '        @unknown default:' + "`r`n" + '            shouldResumeAfterInterruption = false',
    '        case .none:' + "`r`n" + '            shouldResumeAfterInterruption = false' + "`r`n" + '        @unknown default:' + "`r`n" + '            shouldResumeAfterInterruption = false'
)

Set-Content -Path $file -Value $content -Encoding UTF8
Write-Host "AudioPlayer.swift исправлен."