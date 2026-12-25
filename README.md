# PC Tuner

A free, personal Windows 10/11 tuner for gaming: tweaks, app removal and a quick PC check.

## Use it
1. On GitHub, choose **Code > Download ZIP** and extract it.
2. Double-click `Start PC Tuner.bat` and accept the admin prompt.
3. Click **Create restore point**, then apply what you want.

Sign in to Windows with an administrator account. If the admin prompt makes you pick a different
account, per-user tweaks will apply to that account instead of yours.

## Undo
The app saves each original setting before changing it, in `%LOCALAPPDATA%\PCTuner\backup.json`.
**Undo** puts that exact value back. Removed apps are not covered; reinstall them from the Microsoft Store.

## Tweak labels
- **Recommended**: safe for most gaming PCs, and included in **Apply all recommended**.
- **Advanced**: depends on your hardware and can make things worse. Apply one at a time and measure.
- **Not on this PC**: your hardware or Windows version doesn't have that setting.

## Add a tweak
Add an entry to `tweaks.json`. The app picks it up and handles backup and undo.

## Left out on purpose
- Turning off Defender, Memory Integrity or CPU security fixes: the risk is real, and some anti-cheats need these on.
- Modified GPU drivers, and removing drivers in Safe Mode.
- Removing WSL, Hyper-V or OneDrive: too easy to lose something you use.
