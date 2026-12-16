# KERNYRA Transportation

Arabic RTL Flutter app with KERNYRA's light theme. Visual demo login for employee/driver; no real authentication and no admin dashboard. Includes Android/iOS projects; Android is built and tested locally. iOS needs a Mac/Xcode for native validation.

## Run the connected pilot

From the repository root:

```sh
python3 server/server.py
cd app
flutter pub get
flutter run --no-enable-impeller --enable-software-rendering
```

On this workstation the API is managed by `kernyra-api.service`. The emulator helper uses SwiftShader without Vulkan to work around a measured native emulator SIGSEGV:

```sh
./tools/start_android_emulator.sh
```

`API_BASE` can be passed with `--dart-define=API_BASE=https://your-server.example`. Android emulator defaults to `http://10.0.2.2:8787`; local web/iOS simulator defaults to `http://127.0.0.1:8787`. Android debug allows HTTP for local testing; release requires HTTPS. A physical device needs a reachable API, not the emulator-specific address.

## Implemented

- Separate employee/driver views, outbound/return trips, seven-day schedule, morning/evening assignments, completed-trip history.
- Per-trip attendance, absence, boarding and passenger absence, stop progression, start/end rules, trip summaries and post-trip ratings.
- Local persistent snapshot and ordered outbox; changes replay after reconnect/reopen with stable idempotency IDs. Rejected changes are removed and authoritative state is restored. Persistence errors are reported.
- Self-service QR boarding: a fixed opaque code is registered per bus and can be printed inside it. The employee scans it on a running assigned trip, without prior attendance confirmation or driver scanning. API verifies the registered bus and trip, records a server timestamp and marks boarding/attendance together transactionally. Repeat and concurrent scans count once. One active trip is allowed per bus. The driver sees the shared count/manifest and can handle manual exceptions. Requires a connection; no QR success is claimed offline.
- Printable bus QR sheet: `design/print/bus04-boarding.pdf`. It uses the local pilot database; keep that database to keep the printed code valid. Re-create via `tools/print_bus_code.py` (optional `qrcode==8.2` dependency). A copied static code can be scanned remotely; it is a self-report mechanism, not proof of physical presence.
- Full-screen bus map with pan/zoom, route fit, follow/recenter, freshness timestamp, visible offline/stale status, numbered stops and external map launch. A user-enabled demo animates only a local preview marker; it never uploads synthetic GPS or overwrites actual shared location.
- OpenStreetMap map, attribution, actual shared location marker and external directions. The line joins seed stops; it is not road routing. Approximate ETA is based on straight-line distance, not traffic, and only shown for a fresh accurate position.
- Driver location sharing only after starting a trip and granting permission. Android foreground location service; explicit stop and trip end stop acquisition and clear shared location. Old coordinates are not queued as live updates. Recovery after app termination requires explicit restart by driver.
- Delay/breakdown reports, employee complaints and ratings, pending/received report history. Received is not a claim that a dispatcher has acted on it.
- In-app notices from API polling, read state, opt-in local device notifications, approximate reminders five minutes before trips, proximity notification while polling is active.
- User-supplied driver/dispatcher telephone numbers open the dialer; no invented contact numbers.
- Location, camera and notification permission handling, persisted preferences and connection settings.

## Standalone sample-data APK

Build with `flutter build apk --release --target-platform android-arm64 --split-per-abi --dart-define=LOCAL_DEMO=true` for an on-device demo without an API. Includes twelve passengers, morning/evening trips for today and the next six days, three days of completed trips, notices and sample reports. Attendance, driver trip progression, demo QR boarding and reports persist locally in separate storage and are never sent to the pilot API. The interface labels this local demo. No shared live tracking or dispatcher delivery; map tiles still require Internet. Omitting the build flag keeps the connected pilot behavior.

## Deliberate pilot boundaries

SQLite API binds only to loopback and uses seeded company, employee, driver, routes and shifts. A visual demo login selects the role. Any nonempty account code/password opens the same seeded account for that role; neither value is transmitted or saved. Optional remember-me stores only the role locally. Logout clears it and stops driver location sharing. This is not authentication. Do not expose this unauthenticated pilot directly to the public Internet. The demo login does not authenticate API requests; no admin was added.

Remote Push when the employee app is closed is not configured: it needs a push provider's application credentials, platform setup and a deployed backend. Polling receives remote events while the app is open; scheduled local reminders can run without it. The pilot API is local, not hosted. Production routing/traffic services are not connected. GPS positions provided by an emulator are simulated. Map tiles need Internet and are not promised offline; trip data and queued edits are available offline.

The demo records a single seeded employee e01 and driver. Testing between physical phones requires deploying the API and provisioning real assignments and device identities when login scope is revisited. Camera and iOS behavior still need real-device checks; no App Store/Play Store publication was performed.

## Checks

```sh
cd server && python3 -m unittest -v
cd app && flutter analyze && flutter test && flutter build apk --debug
```

Tests cover persistence/outbox replay and rejection, small-screen employee complaint and attendance flow, ordered driver lifecycle, static bus code persistence, wrong-bus/inactive-trip rejection, concurrent scan deduplication and self-boarding receipt, location stop rules, reporting and role checks.
