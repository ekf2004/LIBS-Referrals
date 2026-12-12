# LIBS Referral Map

A map of the chiropractors and physical therapists Long Island Brain & Spine works with. It shows how many patients each one has referred and when they last referred one, and ranks them by distance from a patient's ZIP code.

- **Page:** `index.html`, served by GitHub Pages
- **Data:** Supabase (`setup.sql`), reached only through passcode-checked functions
- **Map:** OpenStreetMap tiles via Leaflet. Provider street addresses are placed on the map with OpenStreetMap's Nominatim service.

## Privacy

- **No patient information is stored.** The patient ZIP/town search runs entirely in the browser, using `zips.js`.
- **Referral notes say "no patient names"**, so keep names and MRNs out of them.
- **The tables are locked.** Row-level security is on, with no direct access. The page can only call the `rm_*` functions, and each one checks the office passcode.

## Setup

1. **Supabase:** open SQL Editor → New query, paste `setup.sql`, type the office passcode on its last line, then Run.
2. **`config.js`:** put the Supabase project URL and the anon (or publishable) key here.
3. **GitHub:** Settings → Pages → Deploy from a branch → `main` / root.
4. **Each computer:** open the page, enter the passcode once, and bookmark it.

**Change the passcode:** edit the last line of `setup.sql` and run just that line in Supabase. Every computer will then ask for the new one.
