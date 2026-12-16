# Android emulator troubleshooting

On 2026-11-15, `kernyra-emulator.service` exited with `Result=signal`, `ExecMainCode=2`, `ExecMainStatus=11` (SIGSEGV). The event occurred at 18:32:12 Africa/Cairo. This proves a native emulator crash; the earlier session-cleanup hypothesis was not confirmed. No OOM event was found in the inspected kernel log. The precise native fault has not been symbolicated.

The previous configuration used `-gpu software`, which selected the ANGLE/SwiftShader path. The current workaround explicitly selects SwiftShader, disables Vulkan, avoids snapshots and starts the app with software rendering and Impeller disabled. This is a local development workaround, not a change to production app rendering settings.

```sh
./tools/start_android_emulator.sh
```

The helper uses a user systemd service, does not enable automatic restart, and does not delete or reset AVD data. It assumes the installed `sawn_pixel` AVD and Android SDK in `$ANDROID_SDK_ROOT` or `$HOME/Android/Sdk`.

Status and logs:

```sh
systemctl --user status kernyra-emulator-safe.service
journalctl --user -u kernyra-emulator-safe.service -n 50
```

Reference: https://developer.android.com/studio/run/emulator-troubleshooting
