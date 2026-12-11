# LodOS wallpapers

The "Altair" set is drawn by `generate.py` (GPL-3.0-or-later, no third-party artwork): striated
ribbon surfaces in LodOS green and cyan with one bright star. Each size is rendered for its own
aspect ratio instead of being cropped from one image:

| Variant | Size | Used for |
|---|---|---|
| `portrait` | 1440×3200 | phones (20:9) |
| `tablet` | 2960×1848 | tablets (16:10) |
| `landscape` | 3840×2160 | rotated phones, external displays, PC |

Each variant comes in `dark` and `light`; both sets are bundled in
`android/app/src/main/assets/wallpapers/` (GNOME uses the light one when the colour scheme is light). At every start `GuestSessionService` copies the set into
`/usr/share/backgrounds/lodos/`, points `default.jpg` at the variant that matches the output's
aspect ratio (`Wallpapers.variantFor`) and lists them in GNOME Settings
(`/usr/share/gnome-background-properties/lodos-backgrounds.xml`).

Regenerate:

```
python3 artwork/wallpapers/generate.py --out build/wallpapers --preview
cp build/wallpapers/altair-{dark,light}-{portrait,tablet,landscape}.jpg android/app/src/main/assets/wallpapers/
```

Requires numpy, scipy and pillow.
