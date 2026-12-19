# Staged source copy with MC 26.4 API compatibility patches.
# MC 26.4 removed net.minecraft.commands.SharedSuggestionProvider and added a
# 5th Slot constructor parameter (Slot.Section). The canonical sources in
# common/ keep working for 26.1-26.3; only builds for MC >= 26.4 compile the
# patched copy from this script.
param(
    [Parameter(Mandatory=$true)][string]$Root,
    [Parameter(Mandatory=$true)][string]$WorkDir,
    [string]$McVersion = "26.4"
)

$ErrorActionPreference = "Stop"
Set-StrictMode -Version Latest

$parts = [regex]::Match($McVersion, '^(\d+)\.(\d+)')
if (-not $parts.Success) { throw "Unsupported MC version for source compat: $McVersion" }
$needs264 = ([int]$parts.Groups[1].Value -gt 26) -or
            ([int]$parts.Groups[1].Value -eq 26 -and [int]$parts.Groups[2].Value -ge 4)

$staging = Join-Path $WorkDir "src-compat-$McVersion"
if (Test-Path -LiteralPath $staging) { Remove-Item -LiteralPath $staging -Recurse -Force }
New-Item -ItemType Directory -Force -Path $staging | Out-Null

$dirs = @("common", "fabric", "forge", "neoforge", "quilt")
foreach ($d in $dirs) {
    $src = Join-Path $Root $d
    if (-not (Test-Path $src)) { continue }
    Get-ChildItem -LiteralPath $src -Recurse -File -Filter "*.java" | ForEach-Object {
        $rel = $_.FullName.Substring($src.Length + 1)
        $dst = Join-Path (Join-Path $staging $d) $rel
        New-Item -ItemType Directory -Force -Path (Split-Path -Parent $dst) | Out-Null
        Copy-Item -LiteralPath $_.FullName -Destination $dst -Force
    }
}

if (-not $needs264) { return $staging }

function Convert-ForgeSubscribeEvents {
    param([string]$Text)
    $listeners = @()
    $pattern = '@SubscribeEvent\s*\r?\n\s*public void\s+\w+\(([\w.$]+)\s+event\)\s*\{'
    while ($true) {
        $m = [regex]::Match($Text, $pattern)
        if (-not $m.Success) { break }
        $start = $m.Index + $m.Length - 1
        $depth = 0
        $end = -1
        for ($i = $start; $i -lt $Text.Length; $i++) {
            if ($Text[$i] -eq '{') { $depth++ }
            elseif ($Text[$i] -eq '}') {
                $depth--
                if ($depth -eq 0) { $end = $i; break }
            }
        }
        if ($end -lt 0) { throw "Could not find end of @SubscribeEvent method" }
        $body = $Text.Substring($start + 1, $end - $start - 1)
        $listeners += ($m.Groups[1].Value + '.BUS.addListener(event -> {' + $body + '});')
        $removeEnd = $end + 1
        if ($removeEnd -lt $Text.Length -and $Text[$removeEnd] -eq "`r") { $removeEnd++ }
        if ($removeEnd -lt $Text.Length -and $Text[$removeEnd] -eq "`n") { $removeEnd++ }
        $Text = $Text.Substring(0, $m.Index) + $Text.Substring($removeEnd)
    }
    if ($listeners.Count -gt 0) {
        $Text = $Text.Replace('MinecraftForge.EVENT_BUS.register(this);', ($listeners -join "`r`n"))
    }
    return $Text
}

Write-Host "Source compat: patching staged sources for MC $McVersion"
$patched = 0
Get-ChildItem -LiteralPath $staging -Recurse -File -Filter "*.java" | ForEach-Object {
    $text = [System.IO.File]::ReadAllText($_.FullName)
    $orig = $text
    # Removed in 26.4: shared suggestion helper (brigadier-based replacement).
    $text = $text.Replace("net.minecraft.commands.SharedSuggestionProvider.suggest(", "com.teufel.statusmod.util.CompatSuggest.suggest(")
    $text = $text.Replace("import net.minecraft.commands.SharedSuggestionProvider;", "import com.teufel.statusmod.util.CompatSuggest;")
    $text = $text.Replace("SharedSuggestionProvider.suggest(", "CompatSuggest.suggest(")
    # 26.4 Slot requires a Slot.Section; CONTAINER is a safe neutral section.
    $text = [regex]::Replace($text, 'new Slot\(((?:\([^)]*\)|[^)])*)\)', 'new Slot($1, net.minecraft.world.inventory.Slot.Section.CONTAINER)')
    if ($_.FullName -match '[\\/]forge[\\/]') {
        $text = Convert-ForgeSubscribeEvents -Text $text
    }
    if ($text -ne $orig) {
        [System.IO.File]::WriteAllText($_.FullName, $text)
        $patched++
    }
}
Write-Host "Source compat: patched $patched files"

$compatDir = Join-Path $staging "common\src\main\java\com\teufel\statusmod\util"
New-Item -ItemType Directory -Force -Path $compatDir | Out-Null
$compatCode = @'
package com.teufel.statusmod.util;

import com.mojang.brigadier.suggestion.Suggestions;
import com.mojang.brigadier.suggestion.SuggestionsBuilder;

import java.util.concurrent.CompletableFuture;

/**
 * MC 26.4 compatibility: net.minecraft.commands.SharedSuggestionProvider was
 * removed. Brigadier's SuggestionsBuilder already filters by the remaining
 * input, so plain suggestions are equivalent.
 */
public final class CompatSuggest {
    private CompatSuggest() {}

    public static CompletableFuture<Suggestions> suggest(String[] values, SuggestionsBuilder builder) {
        for (String value : values) {
            builder.suggest(value);
        }
        return builder.buildFuture();
    }
}
'@
[System.IO.File]::WriteAllText((Join-Path $compatDir "CompatSuggest.java"), $compatCode)

return $staging
