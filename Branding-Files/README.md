# 🖼️ Branding-Files – Win32 Apps

A toolkit that puts company branding images into Intune as **two separate Win32 apps**, each copying one image to a protected folder on the OS drive:

| App | File on the device |
|-----|--------------------|
| **Branding-Wallpaper** | `%ProgramData%\Branding\Wallpaper.jpg` |
| **Branding-Lockscreen** | `%ProgramData%\Branding\Lockscreen.jpg` |

Separate apps mean separate assignments, separate updates and separate uninstalls.

```text
%ProgramData%\Branding\
```

Standard users can read the files but cannot change them, which makes the folder safe on shared PCs. Being Win32 apps, the images have **no size limit worth worrying about** and can be required during **Autopilot / ESP**, so they are in place before the first user signs in.

---

## 📦 What's Included

| File | Purpose |
|------|---------|
| **Start-BrandingFiles.ps1** | Console tool: choose the images, build the packages, create or update the apps in Intune |
| **templates/install.ps1** | Runs on the device: creates the folder, sets permissions, copies every image of the package |
| **templates/uninstall.ps1** | Runs on the device: removes the image of its app; the folder only once it is empty |
| **templates/detection.ps1** | Runs on the device: checks folder, folder permissions and the SHA256 of every image |
| **pwsh/** | Modules of the tool (menu, Graph, `.intunewin` packaging, upload) |
| **icon.png** | Logo of both apps in Intune / Company Portal |
| **images/** | Put your JPGs here: the file browser opens in this folder. Its content is not committed to git |

---

## 🚀 Deploy with the tool

Requirement: `Install-Module Microsoft.Graph.Authentication -Scope CurrentUser`. Runs on Windows PowerShell 5.1 and PowerShell 7; no `IntuneWinAppUtil.exe` needed.

```powershell
.\Start-BrandingFiles.ps1
```

1. **Wallpaper** / **Lock screen** – opens an arrow-key file browser in the **`images`** folder next to the tool (Enter opens a folder or selects a file, Backspace goes up a folder, up to the drive list). Only JPG files are listed and accepted. Either one is enough.
2. **Deploy to Intune** – signs in and, for each chosen image, builds a package and creates its app (`Branding-Wallpaper`, `Branding-Lockscreen`). An image you did not choose is left alone in Intune.
3. After every deployment the tool asks **Apply ... to all devices?** – *Yes* makes the apps just deployed required for All devices and replaces the assignments they have; *No* leaves assignments as they are.

On the device the images are always named `Wallpaper.jpg` and `Lockscreen.jpg`, whatever your files are called.

### 🔒 SHA256 is mandatory

The tool writes the SHA256 of the image into the detection script of its app. There is no way to deploy without it: a file with another hash, a missing file or a missing hash all count as **not installed**.

### 🔁 Change an image

Start the tool again, choose the new image, **Deploy to Intune**. The tool finds the app of that image by a tag in the app's notes and updates it in place – assignments stay unless you answer *Yes* to the all-devices question. Devices then report the old image as not installed and install the new one. **Check the apps in Intune** shows what the tenant currently holds for each image.

### 🤖 Without the menu

```powershell
.\Start-BrandingFiles.ps1 -WallpaperPath C:\Images\Wallpaper.jpg -LockscreenPath C:\Images\Lock.jpg
.\Start-BrandingFiles.ps1 -WallpaperPath C:\Images\Wallpaper.jpg -AssignAllDevices
```

| Parameter | Description |
|-----------|-------------|
| `-WallpaperPath` | JPG to deploy as `Wallpaper.jpg` (app `Branding-Wallpaper`) |
| `-LockscreenPath` | JPG to deploy as `Lockscreen.jpg` (app `Branding-Lockscreen`) |
| `-AssignAllDevices` | Also assign each deployed app as required to All devices. **Replaces** the assignments it has |
| `-TenantId` | Tenant to sign in to |
| `-UseDeviceCode` | Device code sign-in (no browser) |

### ⚙️ What the tool sets in Intune

| Setting | Value |
|---------|-------|
| Install command | `%WINDIR%\sysnative\WindowsPowerShell\v1.0\powershell.exe -ExecutionPolicy Bypass -File .\install.ps1` |
| Uninstall command | same with `.\uninstall.ps1` |
| Install behavior | System |
| Detection | Custom script: `detection.ps1` with the image hashes stamped in |
| Publisher | Name of the tenant |
| Graph permission | `DeviceManagementApps.ReadWrite.All` |

---

## 🖥️ Using the images on the device

The apps only **deliver** the files. Showing them is a separate step:

| Image | How to apply |
|-------|--------------|
| `C:\ProgramData\Branding\Wallpaper.jpg` | Platform script `Set-PersonalizationDefaults` with `$configWallpaper = "branding"` (user can change it later), or remediation `Set-Wallpaper` to enforce and lock it |
| `C:\ProgramData\Branding\Lockscreen.jpg` | Intune settings catalog → Personalization → **Lock Screen Image Url** = `C:\ProgramData\Branding\Lockscreen.jpg` (Enterprise / Education) |

---

## 🧱 Manual packaging (without the tool)

1. Copy `templates\install.ps1` and `templates\uninstall.ps1` into a folder, add a subfolder **`Branding`** with the image (one per app; with several the app logs as `Branding-Files`). Every file in `Branding\` is copied; subfolders are ignored.
2. In a copy of `templates\detection.ps1`, list each file with its SHA256 (`Get-FileHash .\Branding\* -Algorithm SHA256`):

   ```powershell
   $brandingFiles = @{
       "Wallpaper.jpg"  = "0A06A3A8185289DF7D88A8B93F75D151005C4218ECA750644837FCCE3B588317"
   }
   ```

3. Wrap the folder with `IntuneWinAppUtil.exe` (setup file `install.ps1`) and use the settings from the table above.

---

## 🎯 How It Works

**install.ps1**
- creates `%ProgramData%\Branding` and replaces its permissions (inheritance off)
- copies each file to a temporary name and renames it, so nobody reads a half-written image
- compares the SHA256 of each copy with the packaged file and logs it

**detection.ps1** reports "not installed" for any of:
- folder missing
- folder owner or permissions differ from the table below
- a configured file is missing, has a different SHA256, or has no SHA256 configured

**uninstall.ps1** removes only the image(s) of its own package. The folder is shared by both apps and is removed once it is empty.

### 🔐 Folder permissions

| Identity | Access |
|----------|--------|
| Administrators | Full control |
| SYSTEM | Full control |
| Users | Read & execute |

Owner is Administrators. Identities are set by SID, so this works on any Windows display language.

---

## 📝 Logging

```text
%ProgramData%\IntuneLogs\Applications\Branding-Wallpaper\<yyyyMMdd>-install.log
%ProgramData%\IntuneLogs\Applications\Branding-Wallpaper\<yyyyMMdd>-uninstall.log
%ProgramData%\IntuneLogs\Applications\Branding-Wallpaper\<yyyyMMdd>-detection.log
%ProgramData%\IntuneLogs\Applications\Branding-Lockscreen\...        same three
```

One file per day and kind; the newest **7** of each kind are kept (`$logFileRetention`).

The tool itself logs to `logs\<yyyyMMdd>.log` next to `Start-BrandingFiles.ps1`, newest 7 kept.

---

## ✅ Exit Codes

| Script | `0` | `1` |
|--------|-----|-----|
| **install.ps1** | Folder and all files in place and verified | Failure – see the install log |
| **uninstall.ps1** | Image removed or not present | Failure – see the uninstall log |
| **detection.ps1** | Installed | Not installed, or detection failed |

---

## 🔗 Related

- **Platform script** `Set-PersonalizationDefaults` (repo `Intune-Platform-Scripts`) – with `$configWallpaper = "branding"` it waits for `%ProgramData%\Branding\Wallpaper.jpg` and sets it as the user's desktop wallpaper.
- **Remediation** `Set-Wallpaper` (repo `Intune-Remediation-Scripts`) – enforces and locks a wallpaper path via `PersonalizationCSP`; it can point at a file from this app.
