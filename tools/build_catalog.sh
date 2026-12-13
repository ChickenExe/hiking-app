#!/bin/sh
# Rebuilds the bundled trail catalog and supabase/seed.sql from live map data.
# Needs Xcode and a connection.   sh tools/build_catalog.sh
set -e
cd "$(dirname "$0")/.."
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
xcrun swiftc -parse-as-library -o "$out/build_catalog" \
  tools/build_catalog.swift \
  Moss/Services/Trails/TrailBuilder.swift Moss/Services/Trails/TrailFinder.swift \
  Moss/Geo/RouteGeometry.swift Moss/Models/Trail.swift \
  Moss/DesignSystem/Format.swift Moss/App/AppSettings.swift
"$out/build_catalog" Moss/Resources/SeedTrails.json
python3 tools/seed_to_sql.py
