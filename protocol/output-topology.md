# Output Topology and Selection

## Scope

Protocol version 13 describes the host desktop after operating-system
authentication and lets the client select one capture output or a scaled span
of the complete desktop. Topology is not available through unauthenticated
discovery. The same topology snapshot must drive capture, presentation, cursor
placement, normalized mouse/touch input, and Wacom mapping for the lifetime of
a stream.

## Feature Negotiation

The host returns `schema_version: 13` and a numeric `feature_flags` field from
`GET /plank/topology`. Version 13 defines these bits:

- `0x1` — output topology publication
- `0x2` — stable selected-output launch
- `0x4` — unified absolute-input geometry
- `0x8` — aspect-preserving scaled desktop span
- `0x10` — topology-generation binding at launch and during streaming
- `0x20` — host-layout and virtual-output metadata
- `0x40` — composite-stream source rectangles for local presentation
- `0x80` — exact host-layout binding at launch
- `0x100` — independently selected modes for virtual outputs 1 and 2
- `0x200` — bounded host-layout activation while GDM owns the active seat
- `0x400` — temporary physical-display leases with exact disconnect restoration
- `0x800` — exact per-session capture-source selection and acknowledgement
- `0x1000` — exact per-session encoder-backend and encoding-mode selection
- `0x2000` — NvFBC 8-bit source expansion into HEVC 10-bit 4:4:4 direct NVENC
- `0x4000` — one fixed complete QUIC UDP payload ceiling for both endpoints
- `0x8000` — authenticated transfer of the one active PLANK session between clients
- `0x10000` — explicit GDM-to-user desktop handoff notice on the native control channel
- `0x20000` — authenticated desktop stage for reconnect progress
- `0x40000` — opaque media-worker instance identity for early replacement detection
- `0x400000` — single-person workstation: named `409` refusals and confirmed sign-out of an idle desktop owner (Linux Host)
- `0x800000` — bounded authenticated UTF-8 clipboard synchronization
- `0x1000000` — negotiated file clipboard control/content lanes
- `0x2000000` — NvFBC 8-bit source into direct NVENC 4:2:0 (`h264-8-420-nvenc`, `hevc-10-420-nvenc`), BT.709 limited range (Linux Host)
- `0x4000000` — notch-safe Apple laptop virtual modes (`3024x1890`); see the allowlist below (Linux Host)
- `0x8000000` — display arrangements: up to four desktop outputs of any size in client positions, with host-resolved physical/virtual backing; see "Display arrangement extension" (Linux Host)
- `0x10000000` — negotiated virtual primary connector order (Linux Host)
- `0x20000000` — owner-consented desktop collaboration with Host-enforced viewer/controller permissions; see [collaboration](collaboration.md) (Linux Host)
- `0x40000000` — optional [immersive mouse capture](immersive-mouse.md) with ordered pixel deltas and completion acknowledgement (X11 Linux Host)

### Expected desktop handoff status

With `0x10000`, Host-to-Client `PLD1` control type 7 has no payload. Its exact
wire vector is `50 4c 44 31 00 07 00 00`. The root supervisor issues a private
`PLANK-DESKTOP-HANDOFF-1` record only when replacing its greeter worker with a
confirmed active user desktop. The root-authenticated inherited channel lets
that worker announce the handoff before invoking its normal SIGTERM path;
the existing bounded supervisor shutdown remains the fallback. No credentials
or new network listener are introduced.

The notice is advisory: it cannot authorize a session, trigger a reconnect,
transfer ownership or substitute for fresh PAM and topology validation. A
Client accepts only a zero-length notice from the authenticated Host channel
advertising this feature. It is consumed by the next transport close within
five seconds, producing neutral `Opening your desktop...` text. Without the
notice, reconnect shows neutral `Waiting for workstation...`. If the
existing unreachable timeout expires, the configured automatic-recovery or
automatic-disconnect policy applies.
Success clears the notice and restores the normal status color. An abrupt X
failure can prevent delivery; it must fall back to ordinary reconnect, never
guess from the previous screen or suppress a real timeout.

With `0x20000`, a successful PAM HTTPS response additionally includes
`desktop_stage`: `greeter`, `user`, or `unknown`. It is never included in a
challenge or denied response, nor in public discovery. The worker reports a
concrete stage only when its supervisor-attested session ID, UID and class
match the currently active eligible local seat0 X11 session. A closing,
missing, replaced or unmatched session reports `unknown`.

Logout can destroy the desktop X server before its worker sends any final
packet. During reconnect, a successful reauthentication reporting `greeter`
therefore changes the Client status to neutral `Returning to the sign-in
screen...` while topology, launch and transport are restored. Until that
confirmation, neutral `Waiting for workstation...` status remains; neither a network outage
nor a lost X server is assumed to mean logout. A greeter-to-greeter recovery
may use the same wording. The notice is UI-only, carries no user/session
identity, grants no access, and does not change any PAM, desktop-ownership,
shutdown or launch checks. Status updates are applied on the Qt GUI thread.
The existing timeout always takes precedence, even if reauthentication finishes
late; completion clears the pending status. Stage reporting itself introduces
no Xlib fatal-handler work or fixed delay; the bounded replacement probe below
is separate from authenticated stage reporting.

Reconnect status must not depend on decoded video frames. The Client pauses
decoding and empties its frame queue during reconnect, so video-overlay text
alone cannot reliably display these messages. On Wayland, progress and timeout
status use the Qt session scene, as on macOS. Progress does not block recovery.
With automatic recovery, the configured timeout reveals a status dialog with
Disconnect as its only action; recovery continues without a Keep Waiting
decision and hides the dialog when the stream returns. The optional automatic
disconnect policy ends the session at that timeout. Status rendering does not
require a new decoded video frame. Authentication and security failures remain
terminal rather than triggering endless login attempts.

### Early replacement detection

With `0x40000`, successful launch/resume and HTTPS `serverinfo` responses
include `PlankWorkerInstance`: a nonzero UUID generated once per media-worker
process. This is not the persistent workstation ID, a user/session identifier,
or an authorization token. It publishes no desktop stage through discovery.

After at least one video frame has arrived, one second without a received
video frame permits a credential-free HTTPS `serverinfo` probe. At most one
probe is outstanding, with a one-second request deadline and at least one
second between completed probes. Nothing polls HTTPS during normal video flow.
The Client compares the returned worker UUID with the one bound to its
successful launch and pins the HTTPS leaf certificate SHA-256 to the
certificate already used by that stream's QUIC endpoint. Profile-valid TLS
alone, a timeout, a malformed response, an unchanged UUID or a mismatched
certificate is not proof of replacement and must not tear down the stream.

A changed UUID with the pinned certificate, continuing video silence, and an
unchanged local connection baseline triggers the existing reconnect path
without waiting for QUIC idle expiry. Fresh PAM authentication, desktop-owner
checks, topology binding and native launch remain mandatory. New video cancels
the early waiting UI; takeover/disconnect disable recovery. The probe owns only
address and public identity snapshots, not credentials or pointers to session
state. Recovery work runs outside the GUI thread and posts status changes to
the Qt session scene. Normal QUIC timeouts, configured recovery/disconnect
policy and the safe fatal-X11 exit are unchanged.

The client sends `plankProtocolVersion=13`, `plankFeatureFlags`, `plankDisplayMode`,
`plankHostLayout`, `plankVirtualMode1`, and `plankVirtualMode2` on `/launch`. A client negotiating `0x10`
also sends the exact
`plankTopologyGeneration` returned by the topology endpoint. `single-output` also
requires `plankOutputId`; `scaled-span` captures the desktop bounds and omits it.
An output ID is opaque to the client. Linux/X11 IDs use the current
`x11:<connector>` form, for example `x11:DP-2`; enumeration indices are never
sent as stable IDs.

## Topology Document

### Bookmark discovery hint

Linux Host `serverinfo` includes `PlankDisplayPolicyVersion=1` and
`PlankDisplayPolicy=physical|virtual`, reporting the administrator's configured
`display.startup_layout`, not the active session layout. This is an optional,
versioned UI hint, separate from topology version 13. No output geometry,
desktop contents or user information is exposed. Missing, unknown-version or
invalid hints are treated as unknown, never as authorization.

Both Client bookmark dialogs omit Match Host when the hint is `virtual`.
An existing bookmark can use its last authenticated topology until fresh
discovery arrives, including offline editing. Changing the address discards
that old-address hint. Unknown Hosts retain manual configuration. Removing a
choice does not renumber stored layout values: match-client=0, physical=1,
single=2, dual-horizontal=3. macOS retains its separate match-client/fixed
choices. An invalid physical selection changes to Match Client in the editor;
only Save persists the change. Authenticated topology and Host launch checks
remain authoritative, and background discovery never rewrites bookmarks.

### Authenticated layout

The document contains a monotonically changing `generation`, the bounding
desktop rectangle, a `layout` object, and an `outputs` array. `layout.kind` is
`physical`, `single`, or `dual-horizontal`; `layout.virtual_modes` is empty for
a physical layout, contains one administrator-qualified mode for `single`, and
contains the independently ordered left/right modes for
`dual-horizontal`. `layout.startup_kind` reports the concrete boot topology:
`physical`, or `single` for the safe 1920x1080 baseline created by the
administrator's `virtual` policy. `layout.allowed_kinds` explicitly lists the
layouts a bookmark may request. A physical startup lists physical, single, and dual-horizontal; a
virtual startup lists single and dual-horizontal. The current layout can
therefore be virtual while its startup remains physical during a session
lease. The layout also publishes whether the current geometry is virtual and
its output count. Each connected output carries its
opaque `id`, user-facing `name`, desktop `x`/`y`, pixel `width`/`height`,
clockwise `rotation`, `refresh_millihz`, and `primary` state. Coordinates may be
negative. Unknown refresh is zero. Each output also carries `virtual` and a
`configured_mode` and a `source_rect` in composite-source coordinates. Version 13 currently makes the
source rectangle identical to the output rectangle relative to the desktop
origin; keeping it explicit avoids inferring monitor boundaries from a wide
encoded frame.

Each bookmark also sends `plankCaptureSource=nvfbc` or
`plankCaptureSource=x11-native10`. The host echoes the accepted value as
`PlankCaptureSource`; the client fails the launch if it is absent or
different. The client also sends `plankEncoderBackend=software-cuda` or
`nvenc-direct` and an exact `plankEncodingMode`. The host echoes both values as
`PlankEncoderBackend` and `PlankEncodingMode`; a missing or
different acknowledgement fails the launch. `x11-native10` is experimental
and accepts only a 10-bit 4:4:4 identity profile. It never falls back to NvFBC
or accepts an 8-bit profile. Its x264 path converts a same-size packed RGB10
canvas directly to planar GBR10, or performs center-aligned bilinear scaling
and plane generation in that same CPU pass when the negotiated encode size is
different. See `protocol/encoding-profiles.md` for the exact allowed tuples.

Protocol version 13 has one data plane: native PlankTransport. The removed
`plankDataPlane` request and `PlankDataPlane` acknowledgement are not
accepted compatibility switches. Every successful launch returns a PlankTransport
port, canonical TLS certificate SHA-256 fingerprint, and canonical one-use
session token; missing or malformed native credentials fail the launch.
The client also resolves its active route and sends
`plankQuicUdpPayloadMtu=1200..65527`. The host applies that exact complete UDP
payload ceiling before it starts its Quinn listener, echoes it as
`PlankQuicUdpPayloadMtu`, and the client applies the same value before
its endpoint starts. Automatic mode uses the selected route interface MTU with
a conservative cap; the qualified ZeroTier route uses 1344 bytes. Manual mode
is an explicit complete-QUIC-UDP-payload override. A missing, invalid, or
mismatched value fails launch so RaptorQ never packetizes a frame against a
path size that can shrink underneath it.

Bookmarks persist `configured`, `physical`, `single`, or `dual-horizontal` as
their host-layout requirement. `configured` is resolved to the authenticated
topology's exact current layout before launch; it is not sent as a wildcard.
Virtual layouts persist one enumerated mode per requested output. The current
60 Hz allowlist is `1024x2160`, `1280x2160`, `1920x1080`, `1920x1200`,
`2560x1440`, `2560x1600`, `2560x2160`, `3024x1890`, `3440x1440`,
`3840x1600`, `3840x2160`, `4096x2160`, and `5120x2160`. `3024x1890` is the
fullscreen viewport of a 14-inch MacBook Pro in its default scaling: native
fullscreen places the window below the camera housing, so the 3024x1964 panel
size is never presented 1:1 and is not a mode. It requires feature `0x4000000`:
a client offers or requests it, and accepts it in a topology document, only
when the host advertises that bit; the host rejects it with 400 unless the
launch negotiated the bit. Every timing is an exact 60 Hz reduced-blanking
timing carried in each virtual output's 384-byte EDID (three base-block and
ten DisplayID timings), which is now full: a further mode means retiring one.
The host compares the requested
layout and both modes with the live topology before claiming the one-use PAM
launch state. A mismatch returns 425 and submits only the enumerated layout,
modes, and authenticated account UID to the root supervisor. Headless virtual
startup retains its bounded GDM transition. A physical-startup host instead
captures the exact NVIDIA MetaMode and applies a temporary logical layout over
the connected native scanouts without restarting the display manager. The
client retains credentials only in memory, waits for the new topology,
refreshes its generation, and continues launch. When login replaces GDM, the
supervisor takes a new snapshot from the authenticated user's X server and
carries the lease into it. The final stream release restores the exact saved
MetaMode; an abandoned launch restores after its bounded setup deadline.

The client persists the chosen output ID per host UUID. If it has no valid
mapping, it selects the primary output, then the first output as a final
fallback. It must re-fetch after hotplug or a rejected launch rather than
falling back to an enumeration index.

Generation fingerprints are independent of enumeration order and change when
output identity, geometry, rotation, refresh, or primary state changes. The
host rejects a stale launch with status 409 before consuming the PAM session;
the client re-fetches the topology and retries once with the same authenticated
token. During a bound stream the host polls for topology replacement at a
one-second maximum interval. A change ends the stream and runs normal input
cleanup so no pen contact, key, or virtual HID device survives against stale
geometry. Reconnection requires fresh OS authentication; seamless in-stream
topology acknowledgement is reserved for a later protocol feature.

An accepted launch owns the workstation from HTTPS acceptance through queued
native setup, in-flight QUIC negotiation, and the running stream. A second
authenticated client receives status 409 with `PLANK workstation session is
active`; it must not poll or silently displace that owner. With explicit local
confirmation, a version-13 client retries the same launch or resume with
`plankTakeover=1`. The Host accepts that flag only with feature `0x8000`, only
after PAM authentication, and only when the authenticated account still owns
the active desktop. It first revokes the old input path, sends reliable
termination reason `0x80030024`, joins the old stream, and only then starts
replacement display and media state. The displaced client disables automatic
reconnect and reports that its session was transferred. No Host OS logout
occurs, so the user's desktop and applications remain running.

### Virtual connector order (optional `0x10000000`)

On a virtual-startup Host, a Client negotiating `0x10000000` may send
`plankPrimaryOutput=0` or `1` for a dual-horizontal layout. The index refers
to the requested left/right mode order. The Host places its first virtual
connector (`DP-0`, shown as PLK Display 1) on that side and marks it primary.
This lets applications that choose the first connector, including Flame,
open on the same screen as the Mac primary display. The Client only sends the
hint when its local displays map one-to-one to the requested horizontal virtual
outputs. Manual bookmarks omit it for mismatched display counts or ambiguous
layouts; they do not reject the connection or clamp an unrelated display index.
This hint does not change client presentation scaling. Omitting the index keeps
the earlier DP-0-left behavior. A single-output request accepts only `0`;
unnegotiated or out-of-range values are rejected.

GDM preparation and live XRandR transitions use the same assignment. The Host
reports virtual modes in desktop left/right order, regardless of connector
enumeration. Manual two-output bookmarks retain their selected mode sizes;
the optional index changes connector placement only. Host worker and supervisor
use private `SC-DISPLAY-4` messages and must be updated together. The
right-primary topology vector is `output-topology-v13-virtual-primary.json`.

## Launch and Input Rules

The host rejects an unsupported protocol version, unnegotiated feature bits,
an unknown output ID, or an output that disappears before launch. A successful
single-output launch resolves the opaque ID once and stores the capture name in
session state. A scaled-span launch captures the complete desktop rectangle
into the requested stream size without changing aspect ratio; unused pixels
are black. The video touch-port uses the same scale and offsets, so normalized
absolute devices share its geometry. Raw Wacom HID reports remain byte-for-byte
device data and are never scaled by this protocol; the host Wacom/Xorg stack
sees the same desktop topology and applies its normal physical-tablet mapping.

When several host outputs feed one client display, `scaled-span` is the default
PLANK mode. `single-output` remains available when native pixel detail
is more important than simultaneous visibility. `separate-displays` uses the
same one-decoder composite stream as `scaled-span`, but the client presents the
published source rectangles in synchronized local windows. Synchronized
per-output streams remain a future feature and must not be inferred from this
schema.

## Experimental fixed-capture preview extension

The `macos-host` work adds `FixedCaptureFeature = 0x80000` within schema 13.
This is a distinct fixed-capture description, **not** permission to relax the
existing Linux topology requirements. Its exact current feature mask is
`12091505` (`0xb88071`): fixed capture, Mac desktop preparation, Mac encoding-profile
selection (`0x200000`), output topology, topology generation,
layout metadata, composite source geometry, clipboard and explicit session
takeover (`0x8000`). All other bits are rejected
for this preview. It is deliberately excluded from the Client's Linux
`SupportedFeatureFlags` launch mask.

`tests/protocol/fixed-capture-v13.json` is the shared Host/Client fixture.
The four root fields are `schema_version`, `feature_flags`, `generation`
(canonical nonzero UUID), and `capture`. The latter contains exactly:

- `id`: a bounded opaque capture-display identifier, not a persistent machine ID;
- `width`/`height`: positive even video pixel dimensions, each at most 8192;
- `logical_bounds`: finite macOS desktop-coordinate `x`, `y`, `width`, `height`;
- `encoding_profile`: the exact experimental Apple tuple described below.

Pixel dimensions and desktop coordinates are intentionally separate. A
3840x2160 capture may cover 1920x1080 desktop points with a negative origin.
Do not assume a 1:1 or fixed 2:1 mapping. This report does not grant input, and
does not claim the capture display is physical, PLANK-owned, or newly created.
The Client represents its single video surface as `layoutKind="fixed"`, with
no virtual modes; Linux bookmark layout changes are not allowed for it.

`MacDesktopPreparationFeature = 0x100000` additionally requires authenticated
`POST /plank/display` before constructing a streaming session. The exact JSON
request is `{ "schema_version": 3, "width": 3840, "height": 2160, "scale": 1,
"encoding_mode": "hevc-10-444-videotoolbox" }`; numeric values
are integral, never booleans, and must identify a qualified bookmark mode.
The Client first fetches authenticated topology to pin the certificate, then
sends this request through a fresh TLS 1.3 connection pinned to that certificate.
There is no redirect, new port, unauthenticated mutation, or implicit takeover.
The Host returns the strict topology object above, describing actual pixels,
desktop bounds and the selected encoding profile after the change. Changing
the profile changes the topology generation even at unchanged dimensions.
The Client rejects mismatched dimensions or profile and
uses the returned geometry before video/window/input initialization. Preparing
a display does not consume the authentication bearer; stream launch still does.
An active stream rejects preparation with HTTP409 and
`{"state":"conflict","error":"session_active","session_id":"<UUID>"}`.
The opaque non-secret stream identity binds consent to this exact stream.
The peer-bound setup token remains valid without renewing its expiry. Cancel
does not change the active stream. After explicit confirmation the Client may
repeat the request with `takeover_session_id` equal to that identity. A stale
identity returns409/`session_changed`; a different account cannot take over,
including at LoginWindow. Both verified UID and account UUID must match.
The Host drains normal input/capture/encoder/QUIC teardown before changing
geometry. An approved setup has a 15-second reservation through launch, so a
displaced peer cannot race the replacement, including behind a shared NAT.
The displaced Client receives the existing terminal session-transfer notice;
automatic reconnect also treats an active-stream conflict as terminal and
never requests takeover. Interactive confirmation runs outside the GUI thread
and expires after two minutes; CLI connections never implicitly take over.
Authority loss rejects preparation (401), and
an unavailable/failed mode returns 503 without starting a differently sized stream.

The desktop agent owns one virtual display for its whole process lifetime and
changes only that display's mode between streams. It neither changes a physical
monitor's mode nor deletes/recreates an output on every disconnect. Agent exit
is the removal boundary. The sign-in agent owns a separate display under its
validated LoginWindow authority; both roles use the requested qualified mode.
This private Apple display API requires dedicated macOS 27 qualification.
Old fixed-capture-only feature masks are no longer accepted
by this matching development Client/Host pair.

The explicit tuple is ScreenCaptureKit (`screencapturekit`) → VideoToolbox
(`videotoolbox`), mode `hevc-10-420-videotoolbox`: HEVC Main10, 10-bit 4:2:0,
full range, BT.709 matrix and primaries, sRGB transfer, no RGB identity.
The additional mode `hevc-10-444-videotoolbox` selects HEVC RExt (`profile: rext`),
10-bit 4:4:4 with the same full-range BT.709/sRGB color contract. It requires
SCK xf44 capture and hardware VideoToolbox Main44410; the accepted 420 mode
continues to use xf20/Main10. Neither mode permits a precision/chroma fallback.
Launch schema 1 already contains `encoding_mode`; it must equal the prepared
topology profile. The reply repeats that exact capture/profile. Client decoder
qualification uses a genuine Apple YCbCr fixture for each mode, never Linux's
GBR-identity fixture. Old feature masks/display schema 1 are rejected by this
matching development pair. Linux schema/feature negotiation is unchanged.
No tuple substitution, NVENC naming, Linux 4:4:4 interpretation or HDR inference
is allowed. A ready media agent advertises Main10 and RExt10 4:4:4 codec bits
(`ServerCodecModeSupport=1049088`) and the complete Mac feature mask; an
unready/non-media endpoint advertises zero capability. Capability advertisement
does not replace the hardware-required encoder creation or exact-format Client
decode gate when activating media.

`GET /plank/topology` retains HTTPS and the current `Authorization: Bearer`
header. The Mac checks the address-bound token and live desktop owner before
reading its main display and again afterward. Missing/invalid authorization
returns 401 without querying geometry; unavailable geometry returns 503.
Cache-busting query identifiers never authorize access. Generation changes
when observed display identity, mode or bounds change. Consistent double reads
reject an observed reconfiguration during the snapshot. Continuous topology
monitoring and matching the actual ScreenCaptureKit frame are required before
media/input launch; this metadata-only check is not that lifecycle gate.

This topology extension does not independently grant input or media authority.
Those remain owned by the authenticated native launch/session lifecycle.
It describes one capture canvas, not multiple independently streamed displays.
The Linux schema-13 fixture and checks remain unchanged.

## Display arrangement extension (Linux Host, `0x8000000`)

`DisplayArrangementFeature = 0x8000000` lets a client ask for up to four desktop
outputs of any size, in its own positions, instead of choosing the `single` or
`dual-horizontal` layout with named modes. It stays inside schema and protocol
version 13. Both sides compare that version exactly, so a numeric bump would
disconnect every installed client. Everything below is additive. None of it is
published, accepted, or inferred unless the host advertises the bit and the
launch negotiates it.

### Capabilities

A host advertising the bit adds `display_capabilities` to the topology document:

```json
"display_capabilities": {
  "version": 1,
  "fingerprint": "<opaque, changes with the inventory below>",
  "max_outputs": 4,
  "virtual_heads": 3,
  "max_canvas": {"width": 8192, "height": 8192},
  "packed_capture": false,
  "output_limits": {"min_width": 640, "min_height": 480,
                    "max_width": 8192, "max_height": 8192, "max_pixels": 33177600},
  "refresh_millihz": [60000],
  "physical_outputs": [
    {"id": "x11:HDMI-0", "name": "HDMI-0", "display_name": "MEC-O-3-H",
     "edid_sha256": "<64 hex>", "preferred": "3840x2160",
     "modes": ["4096x2160", "3840x2160", "1920x1080", "1280x1024",
               "1280x720", "1024x768", "720x480", "640x480"]}
  ],
  "encoding_limits": {
    "hevc-10-444-nvenc": {"width": 8192, "height": 8192,
                          "qualified_width": 7680, "qualified_height": 4320}
  }
}
```

- `physical_outputs` lists the connected non-PLANK outputs and their progressive
  modes whose refresh rate is between 59.9 and 60.1 Hz and that meet
  `output_limits`. Modes are sorted by area, then width, both descending.
  A PLANK virtual connector, identified by EDID manufacturer `PLK`, is never
  physical.
- `virtual_heads` is the number of PLANK virtual connectors the boot-time X
  screen reserved. It is `0` under the `physical` startup policy, and up to 3
  under `hybrid`.
- `max_outputs` is at most 4. That is the GPU head budget, and never more than the
  physical outputs plus `virtual_heads`.
- `max_canvas` bounds the bounding box of the requested desktop.
  - With `packed_capture: false` it is also the largest encoding size, so the
    capture equals the desktop.
  - With `packed_capture: true` it is the boot-time X screen size. A desktop
    larger than the launch's encoding limit is captured in rows (see "Packed
    capture" below), and each output's `source_rect` then differs from its
    desktop rectangle.
- `encoding_limits` holds each encoding mode's NVENC (or software) maximum size,
  plus the size the host has qualified in real time.
  - The Linux Host lists the NVENC modes that passed its startup probe, with
    the probe's `WIDTH_MAX`/`HEIGHT_MAX`. A mode missing from the object has no
    published limit. A launch whose stream size exceeds its mode's limit fails
    with 400 before any authentication state is used (with
    `PlankDisplayArrangementError` `canvas_too_large` when the bit is negotiated).
- `output_limits` also reflect how far the host can scale through
  `ViewPortIn`. The Linux Host qualifies a 2:1 downscale per axis over its
  largest carrier or viewport mode, so a host whose largest carrier is
  5120x2160 publishes `max_height` 4320. The shared vectors use their own
  capability fixtures and are not host output.
- `max_canvas` is at most the boot-time X screen size, and also at most the
  largest encoder size when `packed_capture` is false.

A client may cache capabilities under their `fingerprint` to preview a layout
before it connects. The host is always the authority.

### Launch request

The launch sends `plankDisplayArrangement`. It cannot be combined with
`plankHostLayout`, `plankVirtualMode1`, or `plankVirtualMode2`:

```
arrangement := "1:" entry ("," entry){0,3}
entry       := W "x" H "+" X "+" Y ":" preference
preference  := "auto" | "physical" | "virtual"
```

- Numbers are decimal, with no sign and no leading zero.
- W, H, X and Y are even.
- The smallest X is 0, and the smallest Y is 0.
- Outputs never overlap. Gaps are allowed and stay black.
- Entry 0 is the primary output.
- The whole string is at most 160 bytes.

When `display_capabilities.virtual_monitor_size` is true, the client can send
`2:` with `@N` after the preference on one or more entries. `N` is the diagonal
in tenths of an inch, from 70 to 1000. An omitted suffix selects the automatic
size. The suffix is valid for `auto` and `virtual`. The host applies it only
to a virtual output. Without an override, clients send the version 1 request.

The Linux Host publishes physical dimensions for leased virtual outputs in
RandR 1.5 monitor objects. The defaults interpolate between 24 inches at a
short edge up to 1080 pixels, 27 at 1440, 32 at 2160 and 43 at 4320.
For wider aspect ratios, the corresponding 16:9 panel height stays constant.
On release the host removes its monitor objects and restores the original
layout. The pixel rectangles and capture size do not depend on these dimensions.

The host parses the request, serialises it again, and rejects it unless the two
strings are byte-identical. That canonical string is the only form carried
in the supervisor record and runtime state. Topology keeps the canonical
geometry in `layout.arrangement.request` using version 1. It also publishes
the exact version 2 request as `layout.arrangement.sized_request` when used.
Requesting the canonical arrangement that is already live is a no-op binding, the same as a matching
`plankHostLayout` today.

Error codes, returned in `PlankDisplayArrangementError` with status 400:

| Code | Meaning |
|---|---|
| `malformed` | not in the grammar |
| `not_canonical` | not in canonical form |
| `odd_value` | a value is odd |
| `origin_not_zero` | the smallest X or smallest Y is not 0 |
| `overlap` | two outputs overlap |
| `output_too_small` | an output is below `output_limits` |
| `output_too_large` | an output exceeds `output_limits` |
| `canvas_too_large` | the desktop bounding box exceeds `max_canvas`, or its packed capture does not fit the launch's encoding limit |
| `too_many_displays` | more than `max_outputs`, more than 4 entries, or no output left for an `auto` entry |
| `no_physical_output` | an entry prefers `physical`, and no physical output is free for it |
| `no_virtual_output` | an entry prefers `virtual`, and no virtual head is free for it |
| `not_negotiated` | the launch did not negotiate `0x8000000` |

Checks run in this order, and the first failure wins:

1. Length (`malformed`).
2. Grammar (`malformed`).
3. More than 4 entries (`too_many_displays`).
4. Canonical form (`not_canonical`).
5. Odd values (`odd_value`).
6. Origin (`origin_not_zero`).
7. Per-entry limits, in entry order (`output_too_small`, `output_too_large`).
8. Overlap (`overlap`).
9. Canvas (`canvas_too_large`): the bounding box against `max_canvas`. At launch the host also checks the packed capture against the encoding mode's limit.
10. More entries than `max_outputs` (`too_many_displays`).
11. The backing rule below.

### Backing rule

The host assigns a backing to each entry. A pure, deterministic function applies
these steps in order, and each step walks the entries in request order:

1. An entry whose preference is not `virtual` takes the lowest-index free
   physical output that has an exact W×H mode in `physical_outputs[].modes`.
   Backing: `physical`, driven at that mode with no scaling.
2. An entry still unassigned whose preference is not `physical` takes the next
   free virtual head. Backing: `virtual`. `ViewPortIn` is W×H in every case.
   The carrier timing comes from the virtual EDID pool:
   - the exact pool mode, if one exists;
   - otherwise the smallest-area pool mode that covers W×H;
   - otherwise the pool mode with the smallest `max(W/cw, H/ch)`. Ties go to the
     larger carrier area, then to pool order.
3. An entry still unassigned whose preference is not `virtual` takes the
   lowest-index free physical output, presented through `ViewPortIn` over that
   output's preferred mode. Backing: `physical-viewport`.
4. An entry still unassigned fails the request:
   - `no_physical_output` if its preference is `physical`;
   - `no_virtual_output` if its preference is `virtual`;
   - `too_many_displays` if it is `auto`.

Physical outputs left unassigned are switched off (`NULL`) for the lease, and
unused virtual heads stay hidden. On the fleet (`hybrid`, one HDMI dummy plug)
this gives:

- A 3840x2160 client monitor uses the plug's own timing.
- A monitor the plug cannot drive, such as a 3024x1890 MacBook viewport, a
  3440x1440 ultrawide, or a 5120x2880 5K display, turns the plug off and uses an
  exact virtual display.
- Mixed desks use both.

A physical-only host (`virtual_heads: 0`) keeps today's behaviour through
step 3. `tests/protocol/display-arrangement-v1.json` pins the grammar, the error
codes and this rule. Host and client both run it, and a byte-identical copy
lives in the host repository.

### Packed capture

A host with `packed_capture: true` captures the whole X screen and copies each
output's rectangle into one capture for the encoder. If the desktop bounding box
fits the launch's encoding limit (`encoding_limits[<mode>]`), the capture is the
desktop itself, unchanged. Otherwise the outputs are laid out in rows, in
request order:

- An output starts a new row when it does not fit the rest of the current row's
  width.
- Each row is as tall as its tallest output.
- Every output is placed top-left in its slot. Unused capture pixels are black.

An output wider than the limit, or rows taller than the limit, fail the launch
with `canvas_too_large`.

The topology publishes the result as `capture_size` and each output's
`capture_rect`. A packed capture depends on the encoding mode, so the Linux Host
publishes it for the mode of the latest launch that asked for this
arrangement, and folds it into the topology `generation`. A client that fetched
the topology before that launch therefore gets `409` ("topology changed") and
refreshes once, as for any other topology change. A packed launch streams at
exactly `capture_size` from the NvFBC capture source; anything else is refused
with `400`.

The X desktop keeps the requested positions, so windows, the pointer and
tablets behave as on the desk. Only the video is rearranged. The client
presents each output's `capture_rect` (capture coordinates) in its own window,
and sends pointer and touch positions in desktop coordinates, as described
below.

The `packing` cases in `tests/protocol/display-arrangement-v1.json` pin this
rule. A client uses the same rule to check a layout against its decoder before
it asks for it.

### Topology during an arrangement lease

- `layout.startup_policy` reports `physical`, `virtual` or `hybrid`.
- `layout.startup_kind` stays `physical` for `hybrid`, so older clients keep
  parsing the document.
- `layout.arrangement` holds:
  - `request`: the live canonical string, or `""`;
  - `transition.state`: `idle`, `pending`, `applied` or `failed`;
  - `transition.reason`: a short code, or `""`.
- Each output adds:
  - `backing`: `physical`, `physical-viewport` or `virtual`;
  - `arrangement_index`: its entry number, or `-1` outside an arrangement.
- `capture_size` (top level): `{width, height}` of the encoded capture. It
  equals the desktop size unless the capture is packed, and is omitted when no
  arrangement lease is live. The name avoids the macOS fixed-capture `capture`
  object, which older clients use to detect that document type.
- Each output adds `capture_rect` `{x, y, width, height}`: its rectangle in the
  encoded capture, published with `capture_size`. It equals `source_rect`
  unless the capture is packed.
  - `source_rect` always keeps its schema-13 meaning, the output rectangle
    relative to the desktop origin. Older parsers require it to lie inside the
    desktop, which a packed position does not.
- A packed capture exists only during an arrangement lease, which only a
  client that negotiated `0x8000000` can request.

The legacy fields are kept valid for schema-13 parsers that do not know the bit:

- `layout.kind` is `physical`.
- `layout.virtual` is false, and `layout.virtual_modes` is empty.
- Every output reports `virtual: false` and an empty `configured_mode`.

`tests/protocol/output-topology-v13-arrangement.json` is a hybrid host
presenting a 14-inch MacBook viewport beside a 3840x2160 monitor. The 1.0.129
parser must accept it.

On a `hybrid` host, a legacy `single` or `dual-horizontal` request is served by
the same engine as the equivalent arrangement with preference `auto`.

### Status codes and input

- `425` means a transition is running. The client waits on the topology, as it
  does today.
- `409` with `PlankDisplayArrangementError` means the host cannot apply the
  arrangement, either now or ever. The same answer is used when a legacy
  `dual-horizontal` request reaches a physical host that has one output. The
  client stops waiting and reports the reason.
  - The code is a table code when the host can tell before trying (for example
    `output_too_large` when a `ViewPortIn` would exceed the host's qualified
    downscale), or the failed transition's reason: `verify_failed`,
    `visibility_failed`, `snapshot_failed`, `apply_failed`, `state_failed`,
    `busy`, `unavailable` or `no_inventory`.
  - A failed transition is reported for 30 seconds, also as
    `layout.arrangement.transition`; a later launch tries again.

A client presenting outputs in separate windows sends absolute pointer and touch
positions in desktop coordinates, with the desktop bounding box as the reference
size. Positions therefore stay correct when the capture is packed differently
from the desktop.

## Test Vector

`tests/protocol/display-arrangement-v1.json` pins the arrangement grammar,
check order, error codes and backing rule, including the Linux Host's
`head` and `carrier` fields. Its `grammar` cases are evaluated against the
`fleet-hybrid` capabilities. A number too large for a signed 32-bit value is
never canonical. `tests/protocol/output-topology-v13-arrangement.json` is the
topology during an arrangement lease. The Linux Host keeps byte-identical
copies of both under `tests/fixtures/protocol/`, checked by `tests/ci`.

`tests/protocol/output-topology-v13.json` represents a physical-startup host
temporarily presenting the Flame-style 3840x2160 primary plus 1280x2160
secondary virtual layout. Parsers must preserve order-independent
identity, geometry, virtual provenance, source rectangles, exact layout
binding, independent modes, allowed-layout capability, startup provenance, and
the primary fallback. `tests/protocol/output-topology-v13-notch-safe.json`
is the same physical-startup host presenting one `3024x1890` output with
feature `0x4000000`; without that bit the same document is invalid. The
version-1, version-2, version-4, version-7, and
version-8 and version-9 vectors remain historical
evidence only; PLANK has no deployed legacy clients requiring a
silent version fallback.

### Single-person workstation and desktop sign-out

With `0x400000` (Linux Host, bits `0x80000`-`0x200000` belong to the macOS
fixed-capture preview), `/launch` and `/resume` refuse a stream that another
account holds with `status_code` `409` and two elements:
`PlankDesktopOwner` (account name) and `PlankDesktopSignOut`: `connected`
when that account is streaming (greeter or desktop), or `available` when it
owns a desktop no stream is using. With `available`, the bearer token stays
valid; repeating the request with `plankSignOutDesktop=1` and
`plankSignOutOwner=<PlankDesktopOwner>` ends that desktop session and answers
`503` with `PlankDesktopSignOut` `started`, consuming the token. The Client
then reconnects from scratch and lands on the greeter. The Host's
`security.desktop_handoff` setting gates `available` and sign-out; the
`connected` refusal is unconditional. See the Host's
`docs/plank-desktop-handoff.md`.
