# KERNYRA Transportation

[Flutter mobile app](app/README.md) and [local pilot API](server/README.md) for employee transportation. Arabic RTL, light brand theme, employee and driver views. Visual demo login; no real authentication or admin dashboard.

The current implementation is `app/` + `server/`. `design/` holds earlier design concepts; `brand-assets/` holds references from the brand guide. `mobile-ui/` is the earlier hosted preview checkout and does not represent the latest connected mobile pilot.

Android emulator workaround: `./tools/start_android_emulator.sh`. API: `python3 server/server.py`. On this workstation the API runs through the user service `kernyra-api.service`.
