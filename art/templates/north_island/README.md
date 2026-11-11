# North island map template (64×96)

Draw the north island as one full 64×96 image, sea included (like the home map).
Save it as `art/newIslandMap.png`, which replaces the placeholder.

- `north_placeholder_64x96.png`: the current placeholder, at the real grid size.
- `north_markers_64x96.png`: put it on a layer above your drawing (hide it before saving).

| Marker | Meaning |
|---|---|
| Dark side bands (columns 0–9, 55–63) | Cut off on iPhone screens (the map fills the screen height). Keep important things in columns 10–54 |
| Grey bands (rows 0–19, 84–95) | Covered by the top bar and the bottom nav |
| Red squares | Stage gates: SHORE (dock), GROVE, PLAZA |
| Orange box | Dock rocks (the shimenawa hangs here) |
| Blue box | Kobune moored at the dock |
| Purple box | Avatar standing on the dock after landing |
| Yellow ellipse | Port light (lit after landing; the rest of the island stays dark) |
| Light-blue line | Mist line: the boat comes in from below |

Everything can move to fit your drawing. Draw what you want, then tell Claude where things are, and the coordinates get re-tuned.
