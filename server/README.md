# Local transportation pilot API

Python standard library + SQLite; no external packages. Start with `python3 server/server.py`. Uses `server/runtime/transport.sqlite`; do not delete it unless you intentionally want to reset all pilot data. It also contains the persistent registered bus codes. Ignored from source control.

Endpoints: GET /health, GET /snapshot, GET /bus-qr?bus=ID; POST /events and POST /self-board. Mutations have an idempotency id, trip id, actor, kind and data. Runtime records are persistent. Reusing an id for another payload is rejected. Phase/boarding/location ordering and content are validated transactionally.

The server seeds sample assignments across fifteen days in Africa/Cairo, excluding Friday/Saturday. Morning/evening outbound and return are distinct trips. Admin and real authentication are intentionally absent; the app has a visual-only demo login. No real company assignment data is implied by seed entries.

Only listens on 127.0.0.1:8787, with CORS for localhost development origins. Not a production security boundary: no authenticated principal exists. Keep local. To move beyond the pilot, deploy behind HTTPS, replace sample identities/assignments and integrate the chosen Push provider. Do not treat actor strings as credentials.

The self-board endpoint uses the fixed pilot employee e01, not an employee id embedded in the QR or supplied by the client. It validates the bus against the assigned trip and requires a running trip, then writes attendance, boarding method and server timestamp in one transaction. Repeated scans return the original receipt without changing the count. This is not physical presence verification: a static code can be copied. Only a visual demo login was added; no authentication or admin API exists.
