# MOSS — walks made for noticing

A native iOS hiking-route app (SwiftUI, iOS 17+). Pick a trail, follow it on a
satellite map with live GPS, find the discoveries along the way, and keep a
journal of your walks. It's built offline-first, because hikers often lose signal.

## Run it

1. Open `Moss.xcodeproj` in **Xcode 16** or later.
2. Select the **Moss** target → *Signing & Capabilities* → choose your team (and
   change the bundle identifier `com.developink.moss` if needed).
3. Run it on an iPhone, or on the Simulator.

No packages to install; the project has no third-party dependencies.

**Simulator:** walks run in *Simulate walk* mode automatically, moving you along the
trail at about 12 m/s so the whole flow (discoveries, progress, finish, summary) can
be checked in a few minutes. On a real phone you can turn simulation on or off from
the **⋯** menu during a walk.

**Camera:** where there's no camera (the Simulator), the camera button opens the photo
library instead.

## What's built

| Screen | What works |
| --- | --- |
| **Onboarding** | First launch only: welcome, how a walk works, location access, then a live search for trails nearby. |
| **Explore** | Featured trail card with *Start walk*, "Near you" sorted by distance to each trailhead, *View all*, pull to refresh, a *Walk in progress* card for resuming. |
| **Find trails** | Real trails anywhere in the US: move the map, type a place or use your location, then search the area. |
| **Walk** | Satellite or topographic map with the route, discoveries (reached ones are ticked), your walked track and a heading arrow. A live status pill shows "18 min · 1.2 km left", or *Head to the trailhead* / *Off route · 85 m from trail* / *Trail end reached*. The bottom panel shows the next discovery and its distance, a camera button and "3 of 5 discoveries". The **⋯** menu has pause/resume, show whole route, simulate and finish. Closing offers *Finish and save*, *Save for later* or *Discard*. |
| **Walk complete** | Distance, time and elevation gain; a grid of your discoveries (photos first, "+N more"); a highlight card (*New trail*, *Personal best* or *Trail logged*); share; *View in journal*; *Done*. |
| **Discover** | Today's pick (changes daily, favours trails you haven't walked), saved trails, *Short on time* and *Worth the climb* collections, and discoveries still to find. All of it is worked out on the phone from the catalog and your walks. |
| **Trail detail** | Route map (tap for full screen), offline map download, distance/time/elevation/level, your history on the trail, discoveries with the found ones ticked, directions to the trailhead, save with the heart. |
| **All walks** | Search by trail, region or discovery; filter by saved or difficulty. |
| **Journal** | Walks grouped by month with totals, and a collection of every discovery. A walk opens to its map with your track, stats and pace, notes, photos, discoveries, share and delete. |
| **Profile** | Name, lifetime totals, kilometers or miles, map style, weekly walk reminder (also the bell on Explore), location access, offline maps, sync status, delete all walks, data sources and privacy. |

### How the walk works

- **GPS**: Core Location at best accuracy with the `fitness` activity type. It keeps
  tracking in the background (blue status-bar pill) using *When In Use* permission only.
- **Track cleaning** (`Geo/TrackAccumulator.swift`): drops fixes less accurate than
  35 m, jumps faster than 7 m/s, and standing-still jitter under 4 m. Elevation gain
  uses a 3 m threshold so noise doesn't inflate it.
- **Route progress** (`Geo/RouteGeometry.swift`): projects your position onto the
  trail for distance remaining and off-route detection (over 50 m). On loop trails it
  stays near your last progress, so the start and finish don't get confused.
- **Either direction**: a one-way trail can be started from its far end; the route and
  discoveries turn around when you join it there.
- **Time left**: uses the trail's expected pace, then switches to your own pace after
  250 m.
- **Discoveries**: reached automatically within about 30 m. A photo is linked to the
  closest discovery within 75 m, which then also counts as found. There's no plant or
  species identification.
- **Crash safety**: the walk is saved to SwiftData as it happens (at least every 15 s),
  so a killed app can resume it from Explore. Time the walk spent saved for later
  isn't counted as walking.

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
- Deleting a walk on the phone also deletes it and its photos from the backend, once
  there's signal. Sync is a one-way backup: walks aren't downloaded to a new phone yet.
- The trail catalog is downloaded and cached, so new or edited trails show up without
  an app update. An empty server response never wipes the local catalog.
- **Maps**: *Download* on a trail keeps USGS topographic and satellite tiles along it
  (zoom 11–16, a few MB). Without signal the satellite view draws those instead of
  Apple's imagery, which can't be downloaded. See `Services/Maps`. USGS tiles are public
  domain and cover the United States only.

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

Trails are real, from the [USGS National Map](https://www.usgs.gov/programs/national-geospatial-program/national-map):
routes published by the park agencies, named places as discoveries, and 3DEP elevation.
It's public domain, needs no API key, and covers the United States only.

- `TrailFinder` fetches an area; `TrailBuilder` joins the mapped pieces into trails, drops
  duplicates mapped by two agencies, and works out climb, time (Naismith's rule) and
  level. Level is based on distance and climb only, not terrain or exposure.
- Only trails that are in the dataset can be found, and some local land managers' trails
  aren't. One-way trails start at their lower end and show one-way distance.
- `SeedTrails.json` holds 11 trails on Mount Tamalpais, for first launch without signal.
  To change them, edit the list in `tools/build_catalog.swift` and run
  `sh tools/build_catalog.sh`, which also regenerates `supabase/seed.sql`.

**Photos:** trails and discoveries draw a generated forest placeholder until they have
an image. Add an image set named `trail-<trail id>` (e.g. `trail-fern-loop`) to
`Assets.xcassets`, set a waypoint's `imageName`, or set `image_url` on the server
(downloaded once and cached for offline use).

## Project layout

```
Moss/
  App/            MossApp, RootView (tabs), AppModel (app state, walk start/resume),
                  AppSettings (units, name, saved trails, reminder)
  DesignSystem/   colours, buttons, components, artwork/placeholders, formatting
  Geo/            RouteGeometry, TrackAccumulator (pure Swift, unit-testable)
  Models/         Trail/Waypoint (content), WalkRecord/WalkPhoto (SwiftData)
  Services/       LocationManager, WalkSimulator, TrailStore, PhotoStore, image cache
    Trails/       finding and building real trails
    Maps/         USGS tiles, offline downloads
    Sync/         SupabaseClient, SyncEngine, remote row models, Keychain
  Features/
    Onboarding/   first launch
    Explore/      Explore home, trail list, trail detail, find trails
    Walk/         WalkSession (walk engine), map, discovery panel, camera
    Summary/      Walk complete
    Discover/     Discover tab and the picks behind it
    Journal/      Journal tab, walk detail
    Profile/      Profile tab, reminder sheet
  Resources/      Assets, SeedTrails.json
MossTests/          unit tests (Swift Testing): run with Cmd-U
Config/Info.plist   background location mode (other keys are build settings)
supabase/           schema.sql, seed.sql, Supabase.example.plist
tools/              trail catalog + seed SQL generators
```
