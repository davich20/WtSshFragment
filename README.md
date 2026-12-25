# WtSshFragment

PowerShell-модуль и автономный веб-конструктор для управления SSH-профилями в **Windows Terminal** через JSON Fragments (`servers.json`).

Возможности:
- детерминированный GUID (UUID v5) — повторный вызов `Add-WtSshProfile` с тем же именем обновляет профиль без дублей;
- цветовые теги (`prod`, `vps`, `lab`, `home`) или произвольный HEX `#RRGGBB`;
- иконки: локальные `.png`/`.ico` или эмодзи (с учётом особенностей рендера в Windows Terminal);
- запуск `ssh` внутри PowerShell с `-NoExit`, чтобы вкладка не закрывалась при ошибке подключения;
- управление профилями и вкладками через `Add-WtSshProfile`, `Remove-WtSshProfile`, `Get-WtSshProfile`, `Open-WtSshTab`;
- веб-конструктор (`docs/index.html`) с предпросмотром вкладок, расчётом UUID v5 и экспортом в `servers.json` или PowerShell.

## Требования

- Windows Terminal
- Windows PowerShell 5.1 или PowerShell 7+ (`pwsh.exe`)
- OpenSSH Client (`ssh` в `PATH`)

## Установка

### Вариант 1: прямой импорт

```powershell
Import-Module .\WtSshFragment.psm1 -Force
```

### Вариант 2: автозагрузка через `PSModulePath`

Windows PowerShell 5.1:

```powershell
$modDir = Join-Path ([Environment]::GetFolderPath('MyDocuments')) 'WindowsPowerShell\Modules\WtSshFragment'
New-Item -ItemType Directory -Force -Path $modDir | Out-Null
Copy-Item .\WtSshFragment.psm1 (Join-Path $modDir 'WtSshFragment.psm1') -Force
```

PowerShell 7+:

```powershell
$modDir = Join-Path ([Environment]::GetFolderPath('MyDocuments')) 'PowerShell\Modules\WtSshFragment'
New-Item -ItemType Directory -Force -Path $modDir | Out-Null
Copy-Item .\WtSshFragment.psm1 (Join-Path $modDir 'WtSshFragment.psm1') -Force
```

## Варианты добавления профилей

### Вариант A: локальный PNG-флаг (рекомендуется для стран)

```powershell
Add-WtSshProfile `
    -Name "VPS-NL" `
    -HostName "203.0.113.10" `
    -User "root" `
    -Port 2222 `
    -TabColor "vps" `
    -Icon "$env:LOCALAPPDATA\Icons\nl.png"
```

### Вариант B: эмодзи в `-Icon` (не забудьте пробел после `-Icon`)

```powershell
Add-WtSshProfile `
    -Name "Red DB" `
    -HostName "10.0.0.5" `
    -User "root" `
    -Port 22 `
    -TabColor "prod" `
    -Icon "🗄️"
```

### Вариант C: флаг/эмодзи в `-Name` + цвет в HEX

```powershell
Add-WtSshProfile `
    -Name "🇳🇱 VPS-NL" `
    -HostName "203.0.113.10" `
    -User "root" `
    -Port 2222 `
    -TabColor "#1d4ed8"
```

### Вариант D: ключ, ProxyJump, команда, стартовый каталог и `pwsh`

```powershell
Add-WtSshProfile `
    -Name "Bastion-App" `
    -HostName "10.0.10.20" `
    -User "admin" `
    -Port 22 `
    -IdentityFile "$HOME\.ssh\id_ed25519" `
    -ProxyJump "jump@203.0.113.2:22" `
    -Command "htop" `
    -StartingDirectory "$HOME" `
    -TabColor "lab" `
    -PreferPwsh
```

### Вариант E: кастомный путь фрагмента (`-Vendor` / `-Package` / `-FilePath`)

```powershell
Add-WtSshProfile `
    -Name "Home-Media" `
    -HostName "192.168.1.50" `
    -User "user" `
    -TabColor "home" `
    -Vendor "MyOrg" `
    -Package "homelab"
```

## Цвета вкладок

| Тег | HEX | Типичный сценарий |
| --- | --- | --- |
| `prod` | `#dc2626` | Продакшн, БД, критичные узлы |
| `vps` | `#1d4ed8` | VPS / облачные серверы |
| `lab` | `#059669` | Тесты, стенды, лаборатория |
| `home` | `#d97706` | Домашний сервер, локальная сеть |

Также можно передать любой 6-значный HEX (`#RRGGBB` или `RRGGBB`).

## Просмотр, запуск и удаление

```powershell
# Список профилей
Get-WtSshProfile | Format-Table guid, name, tabColor, icon, commandline -AutoSize

# Открыть вкладку в текущем окне / в новом окне
Open-WtSshTab -Name "VPS-NL"
Open-WtSshTab -Name "VPS-NL" -NewWindow

# Удалить один профиль
Remove-WtSshProfile -Name "VPS-NL"

# Удалить весь фрагмент целиком
Remove-Item -LiteralPath (Join-Path $env:LOCALAPPDATA 'Microsoft\Windows Terminal\Fragments\DavichTools.ssh-servers') -Recurse -Force
```

## Веб-конструктор (`docs/index.html`)

- Локально: откройте `docs/index.html` в браузере (работает офлайн, без зависимостей).
- Онлайн: в настройках репозитория на GitHub включите **Pages** для ветки `main` и папки `/docs`.

## Конвертация SVG-флагов в PNG

Windows Terminal не рендерит `.svg` в поле `icon` напрямую — используйте `.png` или `.ico`.

### ImageMagick (`magick`)

```powershell
$src = "$env:USERPROFILE\Downloads\flag-icons-main\1x1"
$dst = Join-Path $env:LOCALAPPDATA 'Icons'
New-Item -ItemType Directory -Force -Path $dst | Out-Null

foreach ($code in 'nl', 'de', 'us', 'fi', 'kz', 'ru') {
    $svg = Join-Path $src "$code.svg"
    $png = Join-Path $dst "$code.png"
    if (Test-Path -LiteralPath $svg) {
        magick -background none -density 256 $svg -resize 128x128 $png
    }
}
```

### Inkscape (`inkscape`)

```powershell
inkscape nl.svg --export-type=png --export-width=128 --export-height=128 --export-filename=nl.png
```

## Диагностика и нюансы

- **Кодировка модуля:** для Windows PowerShell 5.1 сохраняйте `WtSshFragment.psm1` в **UTF-8 with BOM**.
- **Проверка синтаксиса:**
  ```powershell
  $errors = $null
  $null = [System.Management.Automation.Language.Parser]::ParseFile('.\WtSshFragment.psm1', [ref]$null, [ref]$errors)
  $errors
  ```
- **Эмодзи-флаги:** составные флаги (`🇳🇱`, `🇩🇪`) в ряде сборок Windows могут отображаться как коды стран (`NL`, `DE`).
- **Безопасность:** параметры подключения попадают в `commandline` внутри `servers.json` в открытом виде — используйте SSH-ключи, а не пароли.