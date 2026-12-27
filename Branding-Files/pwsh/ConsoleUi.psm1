#Requires -Version 5.1

# Interactive console menus in the style of HyperV-Scripts/New-Vhdx.ps1: fastfetch-like
# header (logo + facts), arrow-key blades, flicker-free repaint. Colours are the standard
# ConsoleColors, the same family Write-Log uses. Every blade answers with a value, $null
# (Esc = cancel) or the back marker (Backspace = one blade back, see Test-MenuBack).

$script:palette = @{
    fg = "White"; muted = "DarkGray"; accent = "Cyan"
    success = "Green"; danger = "Red"; warn = "Yellow"
}
$script:menuBackId      = "__back__"
$script:vtEnabled       = $false
$script:maxVisibleRows  = 16
$script:ruleWidth       = 62
$script:defaultWidth    = 80
$script:labelWidth      = 8

$keyEnter     = 13
$keyEscape    = 27
$keyBackspace = 8
$keySpace     = 32
$keyUp        = 38
$keyDown      = 40

# The picture icon as truecolor pixel art (half blocks, 24 x 20 pixels). Stored
# Base64-encoded so this file stays pure ASCII; decoded at render time on ANSI-capable
# consoles.
$script:logoAnsiBase64 = @(
    "G1szODsyOzc3OzE4ODsyMzY7NDg7Mjs0MDsxNzU7MjMzbeKWgBtbMzg7MjszNTsxNzQ7MjMzOzQ4OzI7NDA7MTc1OzIzNG3iloAbWzM4OzI7NDI7MTc2OzIzMzs0ODsyOzQxOzE3NjsyMzNt4paAG1szODsyOzQwOzE3NTsyMzM7NDg7Mjs0MTsxNzY7MjM0beKWgBtbMzg7Mjs0MDsxNzU7MjMzOzQ4OzI7NDE7MTc2OzIzNG3iloAbWzM4OzI7NDA7MTc1OzIzMzs0ODsyOzQxOzE3NjsyMzRt4paAG1szODsyOzQwOzE3NTsyMzM7NDg7Mjs0MTsxNzY7MjM0beKWgBtbMzg7Mjs0MDsxNzU7MjMzOzQ4OzI7NDE7MTc2OzIzNG3iloAbWzM4OzI7NDA7MTc1OzIzMzs0ODsyOzQxOzE3NjsyMzRt4paAG1szODsyOzQwOzE3NTsyMzM7NDg7Mjs0MTsxNzY7MjM0beKWgBtbMzg7Mjs0MDsxNzU7MjMzOzQ4OzI7NDE7MTc2OzIzNG3iloAbWzM4OzI7NDA7MTc1OzIzMzs0ODsyOzQxOzE3NjsyMzRt4paAG1szODsyOzQwOzE3NTsyMzM7NDg7Mjs0MDsxNzY7MjM0beKWgBtbMzg7Mjs0MDsxNzU7MjMzOzQ4OzI7NDE7MTc1OzIzNG3iloAbWzM4OzI7NDE7MTc1OzIzMzs0ODsyOzQxOzE3NjsyMzRt4paAG1szODsyOzQxOzE3NTsyMzM7NDg7Mjs0MDsxNzY7MjMzbeKWgBtbMzg7Mjs0MTsxNzU7MjMzOzQ4OzI7NDA7MTc2OzIzM23iloAbWzM4OzI7NDA7MTc2OzIzMzs0ODsyOzQ0OzE3NjsyMzRt4paAG1szODsyOzQwOzE3NjsyMzM7NDg7Mjs0NjsxNzU7MjM0beKWgBtbMzg7Mjs0MDsxNzY7MjMzOzQ4OzI7NTA7MTc0OzIzNG3iloAbWzM4OzI7NDA7MTc1OzIzMzs0ODsyOzUwOzE3MzsyMzVt4paAG1szODsyOzQxOzE3NjsyMzM7NDg7Mjs1MTsxNzI7MjM1beKWgBtbMzg7MjszNTsxNzQ7MjMzOzQ4OzI7NTE7MTcyOzIzNW3iloAbWzM4OzI7Nzc7MTg4OzIzNTs0ODsyOzUwOzE3MjsyMzRt4paAG1swbQ==",
    "G1szODsyOzQ1OzE3NzsyMzM7NDg7Mjs0NDsxNzY7MjMzbeKWgBtbMzg7Mjs0MDsxNzU7MjM0OzQ4OzI7NDA7MTc1OzIzNG3iloAbWzM4OzI7NDE7MTc2OzIzMzs0ODsyOzQxOzE3NjsyMzNt4paAG1szODsyOzQxOzE3NjsyMzM7NDg7Mjs0MTsxNzY7MjM0beKWgBtbMzg7Mjs0MTsxNzY7MjMzOzQ4OzI7NDE7MTc2OzIzNG3iloAbWzM4OzI7NDE7MTc2OzIzMzs0ODsyOzQxOzE3NjsyMzRt4paAG1szODsyOzQxOzE3NjsyMzM7NDg7Mjs0MTsxNzY7MjM0beKWgBtbMzg7Mjs0MTsxNzY7MjMzOzQ4OzI7NDE7MTc2OzIzNG3iloAbWzM4OzI7NDE7MTc2OzIzMzs0ODsyOzQxOzE3NjsyMzRt4paAG1szODsyOzQxOzE3NjsyMzM7NDg7Mjs0MTsxNzY7MjM0beKWgBtbMzg7Mjs0MTsxNzY7MjMzOzQ4OzI7NDA7MTc1OzIzM23iloAbWzM4OzI7NDA7MTc1OzIzMzs0ODsyOzQxOzE3NTsyMzRt4paAG1szODsyOzQxOzE3NTsyMzQ7NDg7Mjs0MDsxNzY7MjMzbeKWgBtbMzg7Mjs0MDsxNzY7MjMzOzQ4OzI7NDE7MTc1OzIzNG3iloAbWzM4OzI7NDA7MTc1OzIzMzs0ODsyOzQ4OzE3MzsyMzVt4paAG1szODsyOzQzOzE3NDsyMzQ7NDg7Mjs1ODsxNzE7MjM1beKWgBtbMzg7Mjs1MDsxNzM7MjM1OzQ4OzI7NTk7MTY2OzIzNm3iloAbWzM4OzI7NDU7MTY2OzIzNjs0ODsyOzE0MTsxOTg7MjMwbeKWgBtbMzg7Mjs1MTsxNjU7MjM2OzQ4OzI7MTk5OzIyNjsyMjVt4paAG1szODsyOzU0OzE2NDsyMzc7NDg7MjsxNTg7MjAzOzIzMG3iloAbWzM4OzI7Njc7MTY4OzIzNjs0ODsyOzc5OzE2MzsyMzdt4paAG1szODsyOzY5OzE2ODsyMzY7NDg7Mjs4MzsxNjQ7MjM3beKWgBtbMzg7Mjs2ODsxNjg7MjM2OzQ4OzI7ODM7MTY0OzIzN23iloAbWzM4OzI7NzE7MTY5OzIzNTs0ODsyOzg1OzE2NTsyMzZt4paAG1swbQ==",
    "G1szODsyOzQ0OzE3NjsyMzM7NDg7Mjs0NDsxNzY7MjMzbeKWgBtbMzg7Mjs0MDsxNzU7MjM0OzQ4OzI7NDA7MTc1OzIzNG3iloAbWzM4OzI7NDE7MTc2OzIzMzs0ODsyOzQxOzE3NjsyMzNt4paAG1szODsyOzQxOzE3NjsyMzQ7NDg7Mjs0MDsxNzU7MjMzbeKWgBtbMzg7Mjs0MTsxNzY7MjM0OzQ4OzI7NDE7MTc2OzIzNG3iloAbWzM4OzI7NDE7MTc2OzIzNDs0ODsyOzQwOzE3NTsyMzNt4paAG1szODsyOzQwOzE3NTsyMzM7NDg7Mjs0MDsxNzQ7MjMybeKWgBtbMzg7Mjs0MTsxNzU7MjMzOzQ4OzI7NDA7MTc0OzIzMm3iloAbWzM4OzI7NDE7MTc2OzIzNDs0ODsyOzQwOzE3NTsyMzNt4paAG1szODsyOzQwOzE3NTsyMzM7NDg7Mjs0MTsxNzY7MjM0beKWgBtbMzg7Mjs0MTsxNzU7MjM0OzQ4OzI7NDA7MTc2OzIzM23iloAbWzM4OzI7NDA7MTc2OzIzMzs0ODsyOzQzOzE3NDsyMzRt4paAG1szODsyOzQzOzE3NDsyMzQ7NDg7Mjs1NDsxNzE7MjM1beKWgBtbMzg7Mjs1MjsxNzI7MjM1OzQ4OzI7NjY7MTY5OzIzNm3iloAbWzM4OzI7NjU7MTcwOzIzNjs0ODsyOzc3OzE2NzsyMzZt4paAG1szODsyOzYyOzE2MzsyMzc7NDg7Mjs3MjsxNTc7MjM4beKWgBtbMzg7MjsxMjU7MTg4OzIzMjs0ODsyOzE2MDsxOTg7MjMxbeKWgBtbMzg7MjsyNTU7MjUzOzIyMTs0ODsyOzI1NTsyNTU7MjIwbeKWgBtbMzg7MjsyNTU7MjUxOzIyMTs0ODsyOzI0NzsyNDM7MjIybeKWgBtbMzg7MjsyNTU7MjU1OzIyMDs0ODsyOzI1NTsyNTU7MjIwbeKWgBtbMzg7MjsxNTc7MTk0OzIzMjs0ODsyOzE4OTsyMDY7MjI5beKWgBtbMzg7Mjs4OTsxNTU7MjM5OzQ4OzI7MTAxOzE0OTsyNDBt4paAG1szODsyOzEwMDsxNjE7MjM4OzQ4OzI7MTE1OzE1ODsyMzlt4paAG1szODsyOzEwMDsxNjE7MjM3OzQ4OzI7MTE0OzE1ODsyMzht4paAG1swbQ==",
    "G1szODsyOzQ0OzE3NjsyMzM7NDg7Mjs0NDsxNzY7MjMzbeKWgBtbMzg7Mjs0MDsxNzU7MjM0OzQ4OzI7NDA7MTc1OzIzNG3iloAbWzM4OzI7NDE7MTc2OzIzMzs0ODsyOzQxOzE3NjsyMzRt4paAG1szODsyOzQxOzE3NjsyMzQ7NDg7Mjs0MDsxNzM7MjMybeKWgBtbMzg7Mjs0MDsxNzQ7MjMyOzQ4OzI7NDI7MTgyOzI0MG3iloAbWzM4OzI7NDE7MTc5OzIzNjs0ODsyOzM3OzE2MDsyMTlt4paAG1szODsyOzQyOzE4MzsyNDA7NDg7MjsyNjsxMDQ7MTY2beKWgBtbMzg7Mjs0MjsxODI7MjQwOzQ4OzI7Mjk7MTE4OzE4MG3iloAbWzM4OzI7NDE7MTc2OzIzNDs0ODsyOzQxOzE3NTsyMzRt4paAG1szODsyOzQwOzE3NTsyMzM7NDg7Mjs0MTsxNzc7MjM1beKWgBtbMzg7Mjs0MjsxNzU7MjM0OzQ4OzI7NDk7MTcxOzIzNG3iloAbWzM4OzI7NTM7MTcyOzIzNTs0ODsyOzY0OzE2OTsyMzZt4paAG1szODsyOzY2OzE2ODsyMzY7NDg7Mjs3NTsxNjY7MjM2beKWgBtbMzg7Mjs3NjsxNjY7MjM2OzQ4OzI7ODY7MTYzOzIzOG3iloAbWzM4OzI7ODc7MTYzOzIzNzs0ODsyOzk3OzE2MDsyMzht4paAG1szODsyOzk0OzE1OTsyMzg7NDg7MjsxMDg7MTU4OzIzOW3iloAbWzM4OzI7MTE0OzE2NDsyMzc7NDg7MjsxMTE7MTUzOzI0MG3iloAbWzM4OzI7MjI2OzIzMDsyMjU7NDg7MjsxMjM7MTU1OzIzOW3iloAbWzM4OzI7MjU1OzI1MjsyMjE7NDg7MjsxNTI7MTcyOzIzNm3iloAbWzM4OzI7MjM1OzIzNjsyMjQ7NDg7MjsxMzg7MTU2OzIzOW3iloAbWzM4OzI7MTQwOzE2NjsyMzg7NDg7MjsxMzE7MTQ4OzI0MW3iloAbWzM4OzI7MTIyOzE1MTsyNDA7NDg7MjsxMzg7MTUxOzI0MG3iloAbWzM4OzI7MTI2OzE1NDsyNDA7NDg7MjsxMzc7MTUwOzI0MW3iloAbWzM4OzI7MTI2OzE1NTsyMzk7NDg7MjsxMzg7MTUzOzI0MG3iloAbWzBt",
    "G1szODsyOzQ0OzE3NjsyMzM7NDg7Mjs0NDsxNzY7MjMzbeKWgBtbMzg7Mjs0MDsxNzU7MjM0OzQ4OzI7Mzk7MTczOzIzMm3iloAbWzM4OzI7NDA7MTczOzIzMTs0ODsyOzQyOzE4NDsyNDFt4paAG1szODsyOzQyOzE4MzsyNDA7NDg7MjszNTsxNDg7MjA3beKWgBtbMzg7MjszNjsxNTQ7MjEzOzQ4OzI7MTk7NzA7MTMzbeKWgBtbMzg7MjsxOTs3NDsxMzc7NDg7MjsxODs2NjsxMjlt4paAG1szODsyOzE3OzYyOzEyNjs0ODsyOzE5OzcxOzEzNG3iloAbWzM4OzI7MTc7NjA7MTI0OzQ4OzI7MTk7NzE7MTM0beKWgBtbMzg7MjsyNDs5OTsxNjE7NDg7MjsxNjs2MTsxMjRt4paAG1szODsyOzQ1OzE3NTsyMzU7NDg7MjsyNzs5NTsxNTlt4paAG1szODsyOzU5OzE3MjsyMzc7NDg7Mjs2NjsxNjk7MjM3beKWgBtbMzg7Mjs3MjsxNjU7MjM1OzQ4OzI7ODA7MTY3OzIzOW3iloAbWzM4OzI7ODQ7MTY0OzIzNzs0ODsyOzkxOzE2MDsyMzdt4paAG1szODsyOzk2OzE2MTsyMzg7NDg7MjsxMDQ7MTU4OzIzOW3iloAbWzM4OzI7MTA3OzE1NzsyMzk7NDg7MjsxMTY7MTU2OzI0MG3iloAbWzM4OzI7MTE2OzE1NTsyMzk7NDg7MjsxMjg7MTU1OzI0Mm3iloAbWzM4OzI7MTMwOzE1NzsyNDI7NDg7MjsxMTA7MTM3OzIyOG3iloAbWzM4OzI7MTM4OzE1NDsyNDM7NDg7MjsxMTE7MTMzOzIyNW3iloAbWzM4OzI7MTM0OzE0NjsyNDI7NDg7MjsxNDk7MTQ5OzI0MW3iloAbWzM4OzI7MTQyOzE0ODsyNDE7NDg7MjsxNTQ7MTQ4OzI0Mm3iloAbWzM4OzI7MTQ4OzE0OTsyNDE7NDg7MjsxNTQ7MTQ2OzI0MW3iloAbWzM4OzI7MTQ4OzE0ODsyNDE7NDg7MjsxNTg7MTQ2OzI0Mm3iloAbWzM4OzI7MTQ4OzE0ODsyNDE7NDg7MjsxNTc7MTQ1OzI0Mm3iloAbWzM4OzI7MTQ4OzE1MDsyNDA7NDg7MjsxNTc7MTQ4OzI0MW3iloAbWzBt",
    "G1szODsyOzQ0OzE3NDsyMzE7NDg7Mjs0NjsxODU7MjQxbeKWgBtbMzg7Mjs0MTsxODQ7MjQxOzQ4OzI7MzI7MTM1OzE5Nm3iloAbWzM4OzI7MzQ7MTQxOzIwMTs0ODsyOzE4OzY0OzEyN23iloAbWzM4OzI7MTg7Njc7MTI5OzQ4OzI7MTg7Njg7MTMwbeKWgBtbMzg7MjsxODs2NzsxMjk7NDg7MjsxOTs3MDsxMzJt4paAG1szODsyOzE5OzcwOzEzMjs0ODsyOzE5OzY4OzEzMW3iloAbWzM4OzI7MTg7Njg7MTMxOzQ4OzI7MTk7Njk7MTMxbeKWgBtbMzg7MjsxODs2ODsxMzE7NDg7MjsxOTs2OTsxMzFt4paAG1szODsyOzE5OzcxOzEzMzs0ODsyOzE4OzY4OzEzMW3iloAbWzM4OzI7MTU7NjE7MTI0OzQ4OzI7MjA7NzE7MTMzbeKWgBtbMzg7MjszMjs5MjsxNTc7NDg7MjsxNDs2MjsxMjRt4paAG1szODsyOzg1OzE2MzsyMzc7NDg7MjszNjs5MDsxNTZt4paAG1szODsyOzEwMTsxNjE7MjQwOzQ4OzI7MTA0OzE1ODsyMzht4paAG1szODsyOzExMTsxNTY7MjM4OzQ4OzI7MTIxOzE1ODsyNDNt4paAG1szODsyOzEyNjsxNTY7MjQyOzQ4OzI7ODY7MTIzOzIxNW3iloAbWzM4OzI7OTI7MTI2OzIxOTs0ODsyOzYxOzEwNTsyMDFt4paAG1szODsyOzYxOzEwNTsyMDE7NDg7Mjs2NzsxMDk7MjA0beKWgBtbMzg7Mjs1ODsxMDU7MjAwOzQ4OzI7Njg7MTEwOzIwNW3iloAbWzM4OzI7OTA7MTE5OzIxNDs0ODsyOzU5OzEwNjsyMDFt4paAG1szODsyOzE2MTsxNDQ7MjQzOzQ4OzI7OTE7MTE3OzIxM23iloAbWzM4OzI7MTY3OzE0NDsyNDQ7NDg7MjsxNzE7MTQxOzI0NG3iloAbWzM4OzI7MTY1OzE0MzsyNDM7NDg7MjsxNzY7MTQyOzI0NW3iloAbWzM4OzI7MTY2OzE0MzsyNDQ7NDg7MjsxNzI7MTQwOzI0NG3iloAbWzM4OzI7MTY2OzE0NTsyNDI7NDg7MjsxNzM7MTQzOzI0M23iloAbWzBt",
    "G1szODsyOzMzOzEyNjsxODQ7NDg7MjsyMTs2NTsxMjVt4paAG1szODsyOzE2OzYzOzEyNjs0ODsyOzE3OzY2OzEyOG3iloAbWzM4OzI7MTg7Njc7MTI5OzQ4OzI7MTg7Njg7MTI5beKWgBtbMzg7MjsxODs2OTsxMzA7NDg7MjsxODs2NzsxMjht4paAG1szODsyOzE4OzY4OzEyOTs0ODsyOzE4OzY3OzEyOG3iloAbWzM4OzI7MTg7Njg7MTMwOzQ4OzI7MTg7Njc7MTI4beKWgBtbMzg7MjsxODs2ODsxMzA7NDg7MjsxODs2NzsxMjht4paAG1szODsyOzE4OzY4OzEzMDs0ODsyOzE4OzY3OzEyOG3iloAbWzM4OzI7MTg7Njg7MTMwOzQ4OzI7MTg7Njc7MTI4beKWgBtbMzg7MjsxODs2ODsxMjk7NDg7MjsxODs2NzsxMjht4paAG1szODsyOzE5OzcwOzEzMjs0ODsyOzE4OzY3OzEyOG3iloAbWzM4OzI7MTE7NjE7MTIyOzQ4OzI7MTk7Njg7MTMwbeKWgBtbMzg7Mjs0MTs4OTsxNTU7NDg7MjsxMzs2MjsxMjJt4paAG1szODsyOzgxOzEyMzsyMTQ7NDg7MjsyNjs3MzsxNDNt4paAG1szODsyOzYyOzEwNjsyMDI7NDg7Mjs2NTsxMDg7MjAybeKWgBtbMzg7Mjs2NjsxMDk7MjAzOzQ4OzI7Njc7MTEwOzIwNm3iloAbWzM4OzI7NjY7MTA5OzIwNDs0ODsyOzY1OzEwODsyMDJt4paAG1szODsyOzY1OzEwODsyMDM7NDg7Mjs2NjsxMDk7MjA0beKWgBtbMzg7Mjs2ODsxMDk7MjA0OzQ4OzI7NjU7MTA4OzIwM23iloAbWzM4OzI7NTg7MTA2OzIwMTs0ODsyOzY4OzEwOTsyMDRt4paAG1szODsyOzkyOzExNjsyMTM7NDg7Mjs1ODsxMDY7MjAxbeKWgBtbMzg7MjsxNzg7MTM5OzI0NTs0ODsyOzkxOzExNTsyMTNt4paAG1szODsyOzE4MjsxNDA7MjQ3OzQ4OzI7MTgyOzEzODsyNDVt4paAG1szODsyOzE3NzsxNDE7MjQ0OzQ4OzI7MTg3OzE0MjsyNDZt4paAG1swbQ==",
    "G1szODsyOzIzOzcwOzEzMDs0ODsyOzIzOzY5OzEyOW3iloAbWzM4OzI7MTg7NjY7MTI5OzQ4OzI7MTk7NjU7MTI4beKWgBtbMzg7MjsxOTs2NzsxMjg7NDg7MjsyMDs2NjsxMjht4paAG1szODsyOzE5OzY3OzEyOTs0ODsyOzIwOzY2OzEyOG3iloAbWzM4OzI7MTk7Njc7MTI5OzQ4OzI7MjA7NjY7MTI4beKWgBtbMzg7MjsxOTs2NzsxMjk7NDg7MjsyMDs2NjsxMjht4paAG1szODsyOzE5OzY3OzEyOTs0ODsyOzIwOzY2OzEyOG3iloAbWzM4OzI7MTk7Njc7MTI5OzQ4OzI7MjA7NjY7MTI4beKWgBtbMzg7MjsxOTs2NzsxMjk7NDg7MjsyMDs2NjsxMjht4paAG1szODsyOzE5OzY3OzEyOTs0ODsyOzIwOzY2OzEyOG3iloAbWzM4OzI7MTk7Njc7MTI5OzQ4OzI7MjA7NjY7MTI4beKWgBtbMzg7MjsxODs2NzsxMjg7NDg7MjsyMDs2NjsxMjht4paAG1szODsyOzIwOzY4OzEzMDs0ODsyOzE5OzY2OzEyOG3iloAbWzM4OzI7MTY7NjQ7MTI0OzQ4OzI7MjE7Njc7MTI5beKWgBtbMzg7MjsyODs3NTsxNDM7NDg7MjsxNzs2MzsxMjNt4paAG1szODsyOzY0OzEwNzsyMDE7NDg7MjsyODs3MzsxNDJt4paAG1szODsyOzY3OzExMDsyMDY7NDg7Mjs2NDsxMDY7MjAwbeKWgBtbMzg7Mjs2NTsxMDg7MjAyOzQ4OzI7Njc7MTEwOzIwNm3iloAbWzM4OzI7NjY7MTA5OzIwNDs0ODsyOzY1OzEwODsyMDJt4paAG1szODsyOzY1OzEwODsyMDM7NDg7Mjs2NjsxMDk7MjA0beKWgBtbMzg7Mjs2ODsxMDk7MjA0OzQ4OzI7NjU7MTA4OzIwM23iloAbWzM4OzI7NTc7MTA2OzIwMDs0ODsyOzY4OzEwOTsyMDRt4paAG1szODsyOzkyOzExNTsyMTM7NDg7Mjs1OTsxMDY7MjAxbeKWgBtbMzg7MjsxODE7MTQwOzI0Mzs0ODsyOzg4OzExNjsyMTBt4paAG1swbQ==",
    "G1szODsyOzIzOzY4OzEyODs0ODsyOzI0OzY4OzEyN23iloAbWzM4OzI7MTk7NjU7MTI3OzQ4OzI7MTk7NjQ7MTI1beKWgBtbMzg7MjsyMDs2NjsxMjc7NDg7MjsyMDs2NTsxMjZt4paAG1szODsyOzIwOzY2OzEyNzs0ODsyOzE5OzY1OzEyNm3iloAbWzM4OzI7MjA7NjY7MTI3OzQ4OzI7MTk7NjU7MTI2beKWgBtbMzg7MjsyMDs2NjsxMjc7NDg7MjsxOTs2NTsxMjZt4paAG1szODsyOzIwOzY2OzEyNzs0ODsyOzE5OzY1OzEyNm3iloAbWzM4OzI7MjA7NjY7MTI3OzQ4OzI7MTk7NjU7MTI2beKWgBtbMzg7MjsyMDs2NjsxMjc7NDg7MjsxOTs2NTsxMjZt4paAG1szODsyOzIwOzY2OzEyNzs0ODsyOzE5OzY1OzEyNm3iloAbWzM4OzI7MjA7NjY7MTI3OzQ4OzI7MTk7NjU7MTI2beKWgBtbMzg7MjsyMDs2NjsxMjc7NDg7MjsxOTs2NTsxMjZt4paAG1szODsyOzIwOzY2OzEyNzs0ODsyOzE5OzY1OzEyNm3iloAbWzM4OzI7MTk7NjU7MTI3OzQ4OzI7MTk7NjU7MTI2beKWgBtbMzg7MjsyMDs2NjsxMjg7NDg7MjsxOTs2NTsxMjZt4paAG1szODsyOzE3OzYzOzEyMjs0ODsyOzIwOzY2OzEyN23iloAbWzM4OzI7Mjc7NzM7MTQwOzQ4OzI7MTc7NjI7MTIxbeKWgBtbMzg7Mjs2MzsxMDY7MjAwOzQ4OzI7Mjc7NzE7MTM4beKWgBtbMzg7Mjs2NzsxMTA7MjA2OzQ4OzI7NjM7MTA2OzE5OW3iloAbWzM4OzI7NjU7MTA4OzIwMjs0ODsyOzY3OzExMDsyMDdt4paAG1szODsyOzY2OzEwOTsyMDQ7NDg7Mjs2NTsxMDg7MjAybeKWgBtbMzg7Mjs2NTsxMDk7MjAzOzQ4OzI7NjY7MTA5OzIwNG3iloAbWzM4OzI7NjY7MTA4OzIwNDs0ODsyOzY1OzEwODsyMDRt4paAG1szODsyOzY1OzExMDsyMDI7NDg7Mjs3MDsxMTE7MjA0beKWgBtbMG0=",
    "G1szODsyOzIwOzY0OzEyNDs0ODsyOzYxOzk2OzE0Nm3iloAbWzM4OzI7MjA7NjQ7MTI1OzQ4OzI7MTU7NTk7MTIybeKWgBtbMzg7MjsyMDs2NDsxMjU7NDg7MjsyMjs2NTsxMjVt4paAG1szODsyOzIwOzY0OzEyNTs0ODsyOzIxOzY0OzEyNW3iloAbWzM4OzI7MjA7NjQ7MTI1OzQ4OzI7MjE7NjQ7MTI1beKWgBtbMzg7MjsyMDs2NDsxMjU7NDg7MjsyMTs2NDsxMjVt4paAG1szODsyOzIwOzY0OzEyNTs0ODsyOzIxOzY0OzEyNW3iloAbWzM4OzI7MjA7NjQ7MTI1OzQ4OzI7MjE7NjQ7MTI1beKWgBtbMzg7MjsyMDs2NDsxMjU7NDg7MjsyMTs2NDsxMjVt4paAG1szODsyOzIwOzY0OzEyNTs0ODsyOzIxOzY0OzEyNW3iloAbWzM4OzI7MjA7NjQ7MTI1OzQ4OzI7MjE7NjQ7MTI1beKWgBtbMzg7MjsyMDs2NDsxMjU7NDg7MjsyMTs2NDsxMjVt4paAG1szODsyOzIwOzY0OzEyNTs0ODsyOzIxOzY0OzEyNW3iloAbWzM4OzI7MjA7NjQ7MTI1OzQ4OzI7MjE7NjQ7MTI1beKWgBtbMzg7MjsyMDs2NDsxMjU7NDg7MjsyMTs2NDsxMjVt4paAG1szODsyOzIwOzY0OzEyNTs0ODsyOzIxOzY0OzEyNW3iloAbWzM4OzI7MjE7NjU7MTI3OzQ4OzI7MjE7NjM7MTI1beKWgBtbMzg7MjsxODs2MjsxMjE7NDg7MjsyMjs2NTsxMjZt4paAG1szODsyOzI3OzcxOzEzNzs0ODsyOzE4OzYxOzEyMG3iloAbWzM4OzI7NjI7MTA1OzE5Nzs0ODsyOzI4OzcwOzEzN23iloAbWzM4OzI7Njc7MTEwOzIwNjs0ODsyOzYyOzEwNTsxOTht4paAG1szODsyOzY1OzEwODsyMDM7NDg7Mjs2NzsxMTA7MjA1beKWgBtbMzg7Mjs2NTsxMDg7MjA0OzQ4OzI7NjE7MTA1OzIwMm3iloAbWzM4OzI7NjU7MTA4OzIwMjs0ODsyOzk4OzEzMzsyMTFt4paAG1swbQ=="
)
$script:logoAnsiWidth = 24

# Plain fallback for consoles without ANSI: a framed picture. Characters map to palette
# keys in Write-LogoLine: letters white, the rest cyan.
$script:logoLines = @(
    "  .--------------------.  ",
    "  |              ( )   |  ",
    "  |     /\             |  ",
    "  |    /  \      /\    |  ",
    "  |   /    \    /  \   |  ",
    "  |  /      \  /    \  |  ",
    "  | /        \/      \ |  ",
    "  '--------------------'  ",
    "         Branding         "
)
$script:logoWidth = 26

# ---------------------------[ Console capabilities ]---------------------------

function Enable-VirtualTerminal {
    # conhost on Windows renders ANSI only after ENABLE_VIRTUAL_TERMINAL_PROCESSING (0x4).
    if ($script:vtEnabled) { return }
    $script:vtEnabled = $true
    if ($env:OS -ne "Windows_NT") { return }

    try {
        $console = Add-Type -MemberDefinition @"
[DllImport("kernel32.dll", SetLastError=true)]
public static extern IntPtr GetStdHandle(int nStdHandle);
[DllImport("kernel32.dll", SetLastError=true)]
public static extern bool GetConsoleMode(IntPtr hConsoleHandle, out uint lpMode);
[DllImport("kernel32.dll", SetLastError=true)]
public static extern bool SetConsoleMode(IntPtr hConsoleHandle, uint dwMode);
"@ -Name IntuneWinGetVtConsole -Namespace IntuneWinGet -PassThru -ErrorAction Stop
        $outputHandle = $console::GetStdHandle(-11)
        $mode = [uint32]0
        if ($console::GetConsoleMode($outputHandle, [ref]$mode)) {
            [void]$console::SetConsoleMode($outputHandle, ($mode -bor 0x4))
        }
    }
    catch {
        # No VT on this host: Test-AnsiSupported decides, and Write-UiText still prints plain colours.
        $script:vtEnabled = $true
    }
}

function Test-AnsiSupported {
    if ($env:NO_COLOR) { return $false }
    try { if ($Host.UI.SupportsVirtualTerminal) { return $true } } catch { return $false }
    return [bool]($env:WT_SESSION -or $env:TERM_PROGRAM -or $env:TERM)
}

function Test-InteractiveConsole {
    # Arrow-key blades need RawUI.ReadKey on a real console: not ISE, no redirected input.
    try {
        if ($null -eq $Host.UI.RawUI) { return $false }
        if ($Host.Name -match "ISE") { return $false }
        return -not [Console]::IsInputRedirected
    }
    catch {
        return $false
    }
}

function Get-ConsoleWidth {
    try {
        $width = $Host.UI.RawUI.WindowSize.Width
        if ($width -gt 20) { return [int]$width }
    }
    catch {
        # No RawUI dimensions on this host.
        return $script:defaultWidth
    }
    return $script:defaultWidth
}

# ---------------------------[ Output ]---------------------------

function Write-UiText {
    # The one console write: takes a palette KEY, never a colour.
    param(
        [AllowEmptyString()][string]$Text = "",
        [string]$Key = "fg",
        [switch]$NoNewline
    )

    $color = [string]$script:palette[$Key]
    if (-not $color) { $color = $script:palette["fg"] }
    Write-Host $Text -NoNewline:$NoNewline -ForegroundColor $color
}

function Get-TruncatedText {
    param([string]$Text, [int]$MaxLength)
    if ($MaxLength -lt 4) { $MaxLength = 4 }
    if ($Text.Length -le $MaxLength) { return $Text }
    return $Text.Substring(0, $MaxLength - 3) + "..."
}

function Write-LogoLine {
    param([string]$Line)

    foreach ($character in $Line.ToCharArray()) {
        $paletteKey = "accent"
        if ($character -ceq "v") { $paletteKey = "warn" }
        elseif ([char]::IsLetter($character)) { $paletteKey = "fg" }
        Write-UiText -Text ([string]$character) -Key $paletteKey -NoNewline
    }
}

function Write-InfoRow {
    # "label: value", values in one column, truncated so nothing wraps into the logo.
    param([string]$Label, [string]$Value, [int]$ReservedWidth)

    $labelCells = [Math]::Max($script:labelWidth, $Label.Length)
    $available  = (Get-ConsoleWidth) - 1 - $ReservedWidth - $labelCells - 2
    Write-UiText -Text ("{0,-$($script:labelWidth)}: " -f $Label) -Key "accent" -NoNewline
    Write-UiText -Text (Get-TruncatedText -Text $Value -MaxLength $available) -Key "fg"
}

function Show-MenuHeader {
    # Logo left, facts right. $StatusLines: ordered dictionary label -> value.
    param(
        [string]$Toolkit,
        [string]$Title,
        [System.Collections.IDictionary]$StatusLines
    )

    Enable-VirtualTerminal
    Clear-Host
    Write-Host ""

    $infoRows = New-Object System.Collections.Generic.List[object]
    $infoRows.Add(@("", $Toolkit))
    $infoRows.Add(@("menu", $Title))
    $infoRows.Add(@("", ""))
    if ($StatusLines -and $StatusLines.Count -gt 0) {
        foreach ($statusLabel in $StatusLines.Keys) {
            $infoRows.Add(@(([string]$statusLabel).ToLowerInvariant(), [string]$StatusLines[$statusLabel]))
        }
        $infoRows.Add(@("", ""))
    }
    $infoRows.Add(@("host", [Environment]::MachineName))
    $infoRows.Add(@("user", [Environment]::UserName))
    $infoRows.Add(@("shell", "PS $($PSVersionTable.PSVersion)"))

    $isAnsiLogo = Test-AnsiSupported
    $logoWidth  = $script:logoWidth
    $logoLines  = $script:logoLines
    if ($isAnsiLogo) {
        $logoWidth = $script:logoAnsiWidth
        $logoLines = @($script:logoAnsiBase64 | ForEach-Object { [System.Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($_)) })
    }

    $reservedWidth = $logoWidth + 5   # 2 indent + logo + 3 gap
    $rowCount = [Math]::Max($logoLines.Count, $infoRows.Count)
    for ($row = 0; $row -lt $rowCount; $row++) {
        Write-Host "  " -NoNewline
        if ($row -ge $logoLines.Count) { Write-Host (" " * $logoWidth) -NoNewline }
        elseif ($isAnsiLogo) { Write-Host $logoLines[$row] -NoNewline }
        else { Write-LogoLine -Line $logoLines[$row].PadRight($logoWidth) }
        Write-Host "   " -NoNewline

        if ($row -ge $infoRows.Count) { Write-Host ""; continue }
        $label = $infoRows[$row][0]
        $value = $infoRows[$row][1]
        if (-not $label -and -not $value) { Write-Host ""; continue }
        if (-not $label) { Write-UiText -Text $value -Key "fg"; continue }
        Write-InfoRow -Label $label -Value $value -ReservedWidth $reservedWidth
    }

    Write-Host ""
    Write-UiText -Text ("  " + ("-" * $script:ruleWidth)) -Key "muted"
    Write-Host ""
}

function Write-BladeLegend {
    param([string[]]$Keys = @(), [switch]$AllowBack)

    $parts = @($Keys)
    if ($AllowBack) { $parts += "Backspace back" }
    $parts += "Esc cancel"
    Write-UiText -Text ("  " + ("-" * $script:ruleWidth)) -Key "muted"
    Write-UiText -Text ("  " + ($parts -join "   ")) -Key "muted"
    Write-Host ""
}

function Write-BladeHeading {
    param([string]$Heading, [string]$HeadingHint)

    if (-not $Heading) { return }
    Write-UiText -Text "  $Heading" -Key "fg"
    if ($HeadingHint) { Write-UiText -Text "  $HeadingHint" -Key "muted" }
    Write-Host ""
}

# ---------------------------[ Flicker-free repaint ]---------------------------
# Header and heading are drawn once; each keypress rewinds the cursor to the anchor
# below them, erases downwards (ESC[0J) and redraws only the rows. Any host that cannot
# place the cursor, or a buffer that scrolled, falls back to a full redraw.

function New-MenuFrame {
    return @{ Anchor = $null; WindowTop = $null }
}

function Restore-MenuFrame {
    # Returns $true when the rows can be redrawn in place under the existing header.
    param([hashtable]$Frame)

    if ($null -eq $Frame.Anchor -or -not (Test-AnsiSupported)) { return $false }
    try {
        if ($Host.UI.RawUI.WindowPosition.Y -ne $Frame.WindowTop) { return $false }
        $Host.UI.RawUI.CursorPosition = $Frame.Anchor
        Write-Host ("{0}[0J" -f [char]27) -NoNewline
        return $true
    }
    catch {
        return $false
    }
}

function Save-MenuAnchor {
    param([hashtable]$Frame)
    try { $Frame.Anchor = $Host.UI.RawUI.CursorPosition }
    catch { $Frame.Anchor = $null }
}

function Save-MenuWindowTop {
    # Measured once the frame is complete, so a frame taller than the window settles
    # after the first paint instead of forcing a full redraw on every key.
    param([hashtable]$Frame)
    try { $Frame.WindowTop = [int]$Host.UI.RawUI.WindowPosition.Y }
    catch { $Frame.WindowTop = $null }
}

function Get-VisibleWindowStart {
    param([int]$Index, [int]$ItemCount)

    if ($ItemCount -le $script:maxVisibleRows) { return 0 }
    $windowStart = $Index - [Math]::Floor($script:maxVisibleRows / 2)
    $windowStart = [Math]::Max(0, $windowStart)
    return [Math]::Min($windowStart, $ItemCount - $script:maxVisibleRows)
}

function Write-MenuRow {
    # One row: caret + label in fg when current, indented muted label otherwise,
    # optional muted detail after the label.
    param([string]$Label, [string]$Detail, [bool]$IsCurrent)

    if ($IsCurrent) { Write-UiText -Text "  > " -Key "accent" -NoNewline }
    else { Write-Host "    " -NoNewline }

    $labelKey = "muted"
    if ($IsCurrent) { $labelKey = "fg" }
    if (-not $Detail) {
        Write-UiText -Text $Label -Key $labelKey
        return
    }
    Write-UiText -Text $Label -Key $labelKey -NoNewline
    $detailRoom = (Get-ConsoleWidth) - 1 - 4 - $Label.Length - 3
    Write-UiText -Text ("   " + (Get-TruncatedText -Text $Detail -MaxLength $detailRoom)) -Key "muted"
}

function Get-NextSelectableIndex {
    # Steps from $Index in direction $Step, wrapping, over Separator rows. Bounded by the
    # row count so a list of separators only cannot spin.
    param([object[]]$Items, [int]$Index, [int]$Step)

    $candidate = $Index
    for ($hop = 0; $hop -lt $Items.Count; $hop++) {
        $candidate = Get-WrappedIndex -Index $candidate -Step $Step -ItemCount $Items.Count
        if (-not $Items[$candidate].Separator) { return $candidate }
    }
    return $Index
}

function Get-WrappedIndex {
    param([int]$Index, [int]$Step, [int]$ItemCount)
    return (($Index + $Step) % $ItemCount + $ItemCount) % $ItemCount
}

# ---------------------------[ Blades ]---------------------------

function Test-MenuBack {
    param($Value)
    return ($Value -is [string] -and $Value -eq $script:menuBackId)
}

function Read-BladeText {
    # Typed answer read key by key: Enter answers, Esc returns $null, Backspace on an
    # empty field returns the back marker (only after a pause, so a held key that
    # empties the field does not also step back).
    param([string]$Prompt, [switch]$AllowBack)

    Write-UiText -Text "  ${Prompt}: " -Key "fg" -NoNewline
    $buffer = New-Object System.Text.StringBuilder
    $sinceBackspace = $null
    $backspaceRepeatMs = 400

    while ($true) {
        $key = $Host.UI.RawUI.ReadKey("NoEcho,IncludeKeyDown")
        $virtualKey = [int]$key.VirtualKeyCode

        if ($virtualKey -eq $keyEnter)  { Write-Host ""; return $buffer.ToString() }
        if ($virtualKey -eq $keyEscape) { Write-Host ""; return $null }
        if ($virtualKey -eq $keyBackspace) {
            $isRepeat = ($null -ne $sinceBackspace -and $sinceBackspace.ElapsedMilliseconds -lt $backspaceRepeatMs)
            if ($buffer.Length -gt 0) {
                [void]$buffer.Remove($buffer.Length - 1, 1)
                Write-Host ("{0} {0}" -f [char]8) -NoNewline
            }
            elseif ($AllowBack -and -not $isRepeat) {
                Write-Host ""
                return $script:menuBackId
            }
            $sinceBackspace = [System.Diagnostics.Stopwatch]::StartNew()
            continue
        }
        if ([int]$key.Character -ge $keySpace) {
            [void]$buffer.Append($key.Character)
            Write-Host $key.Character -NoNewline
        }
    }
}

function Show-Menu {
    # Single choice. $Items: objects with Id, Label and optional Detail. Returns the Id.
    # An item with Separator = $true is a section heading (its Label, accent) or, with an
    # empty Label, a blank line - drawn, never selectable.
    param(
        [string]$Toolkit,
        [string]$Title,
        [object[]]$Items,
        [System.Collections.IDictionary]$StatusLines,
        [string]$Heading,
        [string]$HeadingHint,
        [switch]$AllowBack
    )

    if (-not $Items -or $Items.Count -eq 0) { throw "Show-Menu requires at least one item." }

    $index = 0
    if ($Items[0].Separator) { $index = Get-NextSelectableIndex -Items $Items -Index 0 -Step 1 }
    $frame = New-MenuFrame
    while ($true) {
        if (-not (Restore-MenuFrame -Frame $frame)) {
            Show-MenuHeader -Toolkit $Toolkit -Title $Title -StatusLines $StatusLines
            Write-BladeHeading -Heading $Heading -HeadingHint $HeadingHint
            Save-MenuAnchor -Frame $frame
        }

        $windowStart = Get-VisibleWindowStart -Index $index -ItemCount $Items.Count
        $windowEnd   = [Math]::Min($windowStart + $script:maxVisibleRows, $Items.Count) - 1
        if ($windowStart -gt 0) { Write-UiText -Text "    ..." -Key "muted" }
        for ($row = $windowStart; $row -le $windowEnd; $row++) {
            if ($Items[$row].Separator) {
                if ($Items[$row].Label) { Write-UiText -Text "  $($Items[$row].Label)" -Key "accent" }
                else { Write-Host "" }
                continue
            }
            Write-MenuRow -Label $Items[$row].Label -Detail $Items[$row].Detail -IsCurrent ($row -eq $index)
        }
        if ($windowEnd -lt $Items.Count - 1) { Write-UiText -Text "    ..." -Key "muted" }

        Write-Host ""
        Write-BladeLegend -Keys @("Up/Down move", "Enter select") -AllowBack:$AllowBack
        Save-MenuWindowTop -Frame $frame

        $virtualKey = [int]$Host.UI.RawUI.ReadKey("NoEcho,IncludeKeyDown").VirtualKeyCode
        switch ($virtualKey) {
            $keyUp        { $index = Get-NextSelectableIndex -Items $Items -Index $index -Step (-1) }
            $keyDown      { $index = Get-NextSelectableIndex -Items $Items -Index $index -Step 1 }
            $keyEnter     { return $Items[$index].Id }
            $keyEscape    { return $null }
            $keyBackspace { if ($AllowBack) { return $script:menuBackId } }
        }
    }
}

function Show-MultiSelectMenu {
    # Checkbox list. $Items: objects with Id, Label, optional Detail and Selected.
    # Returns the selected Ids (possibly empty with -AllowEmpty), $null, or the back marker.
    param(
        [string]$Toolkit,
        [string]$Title,
        [object[]]$Items,
        [System.Collections.IDictionary]$StatusLines,
        [string]$Heading,
        [string]$HeadingHint,
        [switch]$AllowEmpty,
        [switch]$AllowBack
    )

    if (-not $Items -or $Items.Count -eq 0) { throw "Show-MultiSelectMenu requires at least one item." }

    $isChecked = @{}
    foreach ($item in $Items) { $isChecked[[string]$item.Id] = [bool]$item.Selected }

    $index = 0
    $frame = New-MenuFrame
    while ($true) {
        if (-not (Restore-MenuFrame -Frame $frame)) {
            Show-MenuHeader -Toolkit $Toolkit -Title $Title -StatusLines $StatusLines
            Write-BladeHeading -Heading $Heading -HeadingHint $HeadingHint
            Save-MenuAnchor -Frame $frame
        }

        $windowStart = Get-VisibleWindowStart -Index $index -ItemCount $Items.Count
        $windowEnd   = [Math]::Min($windowStart + $script:maxVisibleRows, $Items.Count) - 1
        if ($windowStart -gt 0) { Write-UiText -Text "    ..." -Key "muted" }
        for ($row = $windowStart; $row -le $windowEnd; $row++) {
            $mark = "[ ]"
            if ($isChecked[[string]$Items[$row].Id]) { $mark = "[x]" }
            Write-MenuRow -Label "$mark  $($Items[$row].Label)" -Detail $Items[$row].Detail -IsCurrent ($row -eq $index)
        }
        if ($windowEnd -lt $Items.Count - 1) { Write-UiText -Text "    ..." -Key "muted" }

        $checkedCount = @($isChecked.Values | Where-Object { $_ }).Count
        Write-Host ""
        Write-UiText -Text "  $checkedCount of $($Items.Count) selected" -Key "muted"
        Write-BladeLegend -Keys @("Up/Down move", "Space toggle", "Enter continue") -AllowBack:$AllowBack
        Save-MenuWindowTop -Frame $frame

        $virtualKey = [int]$Host.UI.RawUI.ReadKey("NoEcho,IncludeKeyDown").VirtualKeyCode
        switch ($virtualKey) {
            $keyUp    { $index = Get-WrappedIndex -Index $index -Step (-1) -ItemCount $Items.Count }
            $keyDown  { $index = Get-WrappedIndex -Index $index -Step 1 -ItemCount $Items.Count }
            $keySpace {
                $currentId = [string]$Items[$index].Id
                $isChecked[$currentId] = -not $isChecked[$currentId]
            }
            $keyEnter {
                $chosenIds = @($Items | Where-Object { $isChecked[[string]$_.Id] } | ForEach-Object { [string]$_.Id })
                if ($chosenIds.Count -gt 0 -or $AllowEmpty) {
                    # Comma: a bare empty array would unroll to $null, which reads as "cancelled".
                    return , $chosenIds
                }
            }
            $keyEscape    { return $null }
            $keyBackspace { if ($AllowBack) { return $script:menuBackId } }
        }
    }
}

# ---------------------------[ File picker ]---------------------------
# Arrow-key file browser in the style of HyperV-Scripts/Build-Vms.ps1: drives -> folders ->
# a file. Enter opens a folder or selects a file, Backspace climbs a folder.

$script:drivesPath = ":DRIVES"

function Get-FilePickerParent {
    # The folder above $Path, the drive list above a Windows drive root, $null at the very top.
    param([string]$Path)

    if ($Path -eq $script:drivesPath) { return $null }
    # GetDirectoryName answers $null for a root (C:\ and /), where Split-Path raises an error on Linux.
    $parent = [System.IO.Path]::GetDirectoryName($Path)
    if ($parent) { return $parent }
    if ($env:OS -eq "Windows_NT") { return $script:drivesPath }
    return $null
}

function Get-FilePickerEntry {
    # Rows of one folder: "..", its folders, then its files with one of $Extensions.
    # Kind is nav, folder, file or note (a row that cannot be opened).
    param([string]$CurrentPath, [string[]]$Extensions)

    if ($CurrentPath -eq $script:drivesPath) {
        Get-PSDrive -PSProvider FileSystem -ErrorAction SilentlyContinue |
            Where-Object { $_.Root -match '^[A-Za-z]:\\$' } |
            Sort-Object Name |
            ForEach-Object { [PSCustomObject]@{ Kind = "folder"; Label = $_.Root; Detail = [string]$_.Description; Path = $_.Root } }
        return
    }

    $parent = Get-FilePickerParent -Path $CurrentPath
    if ($null -ne $parent) {
        [PSCustomObject]@{ Kind = "nav"; Label = ".."; Detail = ""; Path = $parent }
    }

    try {
        $items = @(Get-ChildItem -LiteralPath $CurrentPath -ErrorAction Stop | Sort-Object Name)
    }
    catch {
        [PSCustomObject]@{ Kind = "note"; Label = "(cannot list this folder: $($_.Exception.Message))"; Detail = ""; Path = "" }
        return
    }

    foreach ($folder in ($items | Where-Object { $_.PSIsContainer })) {
        [PSCustomObject]@{ Kind = "folder"; Label = "[+] $($folder.Name)"; Detail = ""; Path = $folder.FullName }
    }
    $files = @($items | Where-Object { (-not $_.PSIsContainer) -and ($Extensions -contains $_.Extension.ToLowerInvariant()) })
    foreach ($file in $files) {
        [PSCustomObject]@{ Kind = "file"; Label = $file.Name; Detail = ("{0:N1} MB" -f ($file.Length / 1MB)); Path = $file.FullName }
    }
    if ($files.Count -eq 0) {
        [PSCustomObject]@{ Kind = "note"; Label = "(no $($Extensions -join ' / ') file in this folder)"; Detail = ""; Path = "" }
    }
}

function Write-FilePickerRow {
    # Folders in the warn colour, ".." in the accent, files plain; the current row white with a caret.
    param($Entry, [bool]$IsCurrent)

    $rowKey = "fg"
    if ($Entry.Kind -eq "folder") { $rowKey = "warn" }
    elseif ($Entry.Kind -eq "nav") { $rowKey = "accent" }
    elseif ($Entry.Kind -eq "note") { $rowKey = "muted" }

    if ($IsCurrent) {
        Write-UiText -Text "  > " -Key "accent" -NoNewline
        $rowKey = "fg"
    }
    else { Write-Host "    " -NoNewline }

    if (-not $Entry.Detail) {
        Write-UiText -Text $Entry.Label -Key $rowKey
        return
    }
    Write-UiText -Text $Entry.Label -Key $rowKey -NoNewline
    Write-UiText -Text "   $($Entry.Detail)" -Key "muted"
}

function Show-FilePicker {
    # Returns the full path of the chosen file, $null (Esc), or the back marker
    # (Backspace where there is no folder left to climb, with -AllowBack).
    param(
        [string]$Toolkit,
        [string]$Title,
        [string]$StartPath,
        [string[]]$Extensions,
        [string]$Heading,
        [switch]$AllowBack
    )

    $currentPath = $StartPath
    if (-not $currentPath -or -not (Test-Path -LiteralPath $currentPath -PathType Container)) { $currentPath = [Environment]::GetFolderPath("UserProfile") }

    $index = 0
    # The header shows the folder, so every folder gets its own frame; inside one folder
    # only the rows are repainted.
    $frame = New-MenuFrame
    while ($true) {
        $entries = @(Get-FilePickerEntry -CurrentPath $currentPath -Extensions $Extensions)
        $index   = [Math]::Max(0, [Math]::Min($index, $entries.Count - 1))
        $isAtTop = ($null -eq (Get-FilePickerParent -Path $currentPath))

        if (-not (Restore-MenuFrame -Frame $frame)) {
            $shownPath = $currentPath
            if ($currentPath -eq $script:drivesPath) { $shownPath = "This PC (drives)" }
            Show-MenuHeader -Toolkit $Toolkit -Title $Title -StatusLines ([ordered]@{ folder = $shownPath })
            Write-BladeHeading -Heading $Heading -HeadingHint $shownPath
            Save-MenuAnchor -Frame $frame
        }

        $windowStart = Get-VisibleWindowStart -Index $index -ItemCount $entries.Count
        $windowEnd   = [Math]::Min($windowStart + $script:maxVisibleRows, $entries.Count) - 1
        if ($windowStart -gt 0) { Write-UiText -Text "    ..." -Key "muted" }
        for ($row = $windowStart; $row -le $windowEnd; $row++) {
            Write-FilePickerRow -Entry $entries[$row] -IsCurrent ($row -eq $index)
        }
        if ($windowEnd -lt $entries.Count - 1) { Write-UiText -Text "    ..." -Key "muted" }

        Write-Host ""
        $legendKeys = @("Up/Down move", "Enter open/select")
        if (-not $isAtTop) { $legendKeys += "Backspace up a folder" }
        Write-BladeLegend -Keys $legendKeys -AllowBack:($AllowBack -and $isAtTop)
        Save-MenuWindowTop -Frame $frame

        $virtualKey = [int]$Host.UI.RawUI.ReadKey("NoEcho,IncludeKeyDown").VirtualKeyCode
        $nextPath   = $null
        if ($virtualKey -eq $keyUp)       { $index = Get-WrappedIndex -Index $index -Step (-1) -ItemCount $entries.Count }
        elseif ($virtualKey -eq $keyDown) { $index = Get-WrappedIndex -Index $index -Step 1 -ItemCount $entries.Count }
        elseif ($virtualKey -eq $keyEscape) { return $null }
        elseif ($virtualKey -eq $keyBackspace) {
            if (-not $isAtTop) { $nextPath = Get-FilePickerParent -Path $currentPath }
            elseif ($AllowBack) { return $script:menuBackId }
        }
        elseif ($virtualKey -eq $keyEnter -and $entries.Count -gt 0) {
            $chosen = $entries[$index]
            if ($chosen.Kind -eq "file") { return $chosen.Path }
            if ($chosen.Kind -eq "folder" -or $chosen.Kind -eq "nav") { $nextPath = $chosen.Path }
        }

        if ($null -ne $nextPath) {
            $currentPath = $nextPath
            $index = 0
            $frame = New-MenuFrame
        }
    }
}

Export-ModuleMember -Function Test-InteractiveConsole, Write-UiText, Show-MenuHeader, Read-BladeText, Show-Menu, Show-MultiSelectMenu, Show-FilePicker, Test-MenuBack
