# PC Tuner

A free, personal Windows 10/11 tuner for gaming. It finds real problems, measures your games, and tells you which changes helped.

- **Fix my PC**: finds slow RAM, wrong refresh rates, throttling, hardware errors, bad cables, failing drives and more.
- **Benchmark**: records real frame times, says what is limiting the game, and compares before and after.
- **Tweaks, Apps, Cleanup**: Windows settings with undo, app removal and junk cleaning.

## Use it
1. On GitHub, choose **Code > Download ZIP** and extract it.
2. Double-click `Start PC Tuner.bat` and accept the admin prompt.
3. Open **Fix my PC** and scan. Then record 3 **Benchmark** runs before you change anything.
4. Click **Create restore point**, then change one thing at a time and benchmark again.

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
- Turning off Defender or CPU security fixes. Memory Integrity has an Advanced tweak with a warning, and is never applied for you.
- Changing BIOS settings, voltages or clocks for you: a wrong value can crash or damage a PC, so the app gives you the steps.
- Modified GPU drivers, and removing drivers in Safe Mode.
- Removing WSL, Hyper-V or OneDrive: too easy to lose something you use.

## Credits
Frame times come from [Intel PresentMon](https://github.com/GameTechDev/PresentMon). The app downloads it on your first recording and checks its checksum before each use.
