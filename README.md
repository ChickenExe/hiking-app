# MOSS — walks made for noticing

A native iOS hiking-route app (SwiftUI, iOS 17+). Pick a trail, follow it on a
satellite map with live GPS, find the discoveries along the way, and keep a
journal of your walks. It's built offline-first, because hikers often lose signal.

## Run it

1. Open `Moss.xcodeproj` in **Xcode 16** or later.
2. Select the **Moss** target → *Signing & Capabilities* → choose your team (and
   change the bundle identifier `app.moss.hiking` if needed).
3. Run it on an iPhone, or on the Simulator.

No packages to install; the project has no third-party dependencies.

**Simulator:** walks run in *Simulate walk* mode automatically, moving you along the
trail at about 12 m/s so the whole flow (discoveries, progress, finish, summary) can
be checked in a few minutes. On a real phone you can turn simulation on or off from
the **⋯** menu during a walk.

**Camera:** where there's no camera (the Simulator), the camera button opens the photo
library instead.

## What's built (screens from the first mock)

| Screen | What works |
| --- | --- |
| **Explore** | Featured trail card with *Start walk*, "Near you" sorted by distance to each trailhead, *View all*, pull to refresh, a *Walk in progress* card for resuming. |
| **Walk** | Apple satellite map with the route, discoveries (reached ones are ticked), your walked track and a heading arrow. A live status pill shows "18 min · 1.2 km left", or *Head to the trailhead* / *Off route · 85 m from trail* / *Trail end reached*. The bottom panel shows the next discovery and its distance, a camera button and "3 of 5 discoveries". The **⋯** menu has pause/resume, show whole route, simulate and finish. Closing offers *Finish and save*, *Save for later* or *Discard*. |
| **Walk complete** | Distance, time and elevation gain; a grid of your discoveries (photos first, "+N more"); a highlight card (*New trail*, *Personal best* or *Trail logged*); share; *View in journal*; *Done*. |

Discovery/Journal/Profile tabs and trail detail are basic placeholders until their
screens are designed. Journal already lists finished walks, and Profile shows the
sync status.

### How the walk works

- **GPS**: Core Location at best accuracy with the `fitness` activity type. It keeps
  tracking in the background (blue status-bar pill) using *When In Use* permission only.
- **Track cleaning** (`Geo/TrackAccumulator.swift`): drops fixes less accurate than
  35 m, jumps faster than 7 m/s, and standing-still jitter under 4 m. Elevation gain
  uses a 3 m threshold so noise doesn't inflate it.
- **Route progress** (`Geo/RouteGeometry.swift`): projects your position onto the
  trail for distance remaining and off-route detection (over 50 m). On loop trails it
  stays near your last progress, so the start and finish don't get confused.
- **Time left**: uses the trail's expected pace, then switches to your own pace after
  250 m.
- **Discoveries**: reached automatically within about 30 m. A photo taken within 75 m
  of the next discovery also counts as found and is linked to it. There's no plant or
  species identification.
- **Crash safety**: the walk is saved to SwiftData as it happens (at least every 15 s),
  so a killed app can resume it from Explore.

## Offline-first data and sync

```
            ┌─────────────── device (source of truth) ───────────────┐
 bundled →  │ TrailStore: SeedTrails.json  →  cached catalog (JSON)   │
            │ SwiftData: WalkRecord, WalkPhoto · JPEGs on disk        │
            └──────────────┬──────────────────────────────────────────┘
                           │ SyncEngine: on launch, on foreground, after a walk,
                           │ and when connectivity returns (NWPathMonitor)
                           ▼
            Supabase: trails (pull) · walks, walk_photos (push) · walk-photos bucket
```

- Everything a walk needs (trails, GPS, recording, photos) works with no signal.
- Completed walks and photos are flagged `needsSync` / `needsUpload` and pushed when
  there's signal; failures are simply retried next time.
- The trail catalog is downloaded and cached, so new or edited trails show up without
  an app update. An empty server response never wipes the local catalog.
- **Map tiles** are the one exception: Apple's satellite imagery needs a connection,
  though recently viewed areas are cached by MapKit. The route, your position and
  discoveries still draw without signal. Downloadable offline map packs would mean
  switching to a provider such as Mapbox or MapLibre; that's worth deciding with the
  next batch of screens.

### Setting up Supabase (optional)

Without this, the app runs fully on the device ("On this device only" in Profile).

1. Create a Supabase project.
2. Run `supabase/schema.sql` then `supabase/seed.sql` in the SQL editor. They're
   idempotent, so re-running them is safe.
3. Enable **Authentication → Sign In / Providers → Allow anonymous sign-ins**. Until the
   account screens exist the app signs in anonymously, and Supabase can later link that
   user to an email or Apple account, keeping their walks.
4. Copy `supabase/Supabase.example.plist` to `Moss/Resources/Supabase.plist` (it's
   git-ignored) and fill in the project URL and anon key.

Row-level security limits every user to their own walks and photos, and trails are
read-only and public. The client (`Services/Sync/SupabaseClient.swift`) is a small
`URLSession` wrapper; it was tested against PostgREST with this schema.

## Trail content

The four sample trails in `Moss/Resources/SeedTrails.json` are **synthetic** routes
near Redwood Creek, generated by `tools/make_sample_trails.py`. They don't follow real
paths, so swap in real GPX-derived routes before testing on location. After editing
the JSON, run `python3 tools/seed_to_sql.py` to regenerate `supabase/seed.sql`.

**Photos:** trails and discoveries draw a generated forest placeholder until they have
an image. Add an image set named `trail-<trail id>` (e.g. `trail-fern-loop`) to
`Assets.xcassets`, set a waypoint's `imageName`, or set `image_url` on the server
(downloaded once and cached for offline use).

## Project layout

```
Moss/
  App/            MossApp, RootView (tabs), AppModel (app state, walk start/resume)
  DesignSystem/   colours, buttons, components, artwork/placeholders, formatting
  Geo/            RouteGeometry, TrackAccumulator (pure Swift, unit-testable)
  Models/         Trail/Waypoint (content), WalkRecord/WalkPhoto (SwiftData)
  Services/       LocationManager, WalkSimulator, TrailStore, PhotoStore, image cache
    Sync/         SupabaseClient, SyncEngine, remote row models, Keychain
  Features/
    Explore/      Explore home, trail list, trail detail
    Walk/         WalkSession (walk engine), map, discovery panel, camera
    Summary/      Walk complete
    Tabs/         Interim Discover / Journal / Profile
  Resources/      Assets, SeedTrails.json
Config/Info.plist   background location mode (other keys are build settings)
supabase/           schema.sql, seed.sql, Supabase.example.plist
tools/              sample trail + seed SQL generators
```
