# Assets Plan

## Asset Policy

Use primitive Godot meshes for the first playable tennis loop. Do not block gameplay work on asset cleanup, retargeting, or license review.

When imported assets are needed, prefer:

- `.glb`
- `.gltf`

Keep source downloads and licenses in:

```text
assets/source/
assets/imported/
assets/licenses/
```

## First Prototype Assets

Build directly in Godot:

- court as box or plane
- court lines as thin boxes
- net as box plus simple transparent material
- ball as sphere
- player as capsule
- AI as capsule
- racket as box or capsule

This is enough to test game feel.

## Imported Asset Slice - 2026-06-22

Kenney Sports Pack was verified on the official page and imported as the first CC0 visual asset source.

- Source archive: `assets/source/kenney/sports_pack/kenney_sports-pack.zip`
- Godot-ready subset: `godot/assets/kenney/sports_pack/`
- Imported subset: tennis balls, volleyballs, rackets, ready/checkered flags, and the packaged `License.txt`
- License note: `assets/licenses/kenney-sports-pack.md`

Quaternius Universal Base Characters and Universal Animation Library were verified on the official pages as CC0 and Godot/glTF compatible, but their files were not imported in this slice. The download path routes through the itch.io purchase/download flow and did not expose a direct file URL to automation. Required folders are prepared, and the immediate visual fallback is a reusable primitive low-poly avatar helper:

- `godot/assets/quaternius/universal_base_characters/PrimitiveAvatarFactory.gd`
- `assets/licenses/quaternius-universal-base-characters.md`
- `assets/licenses/quaternius-universal-animation-library.md`

User-provided character suit sheets were added on 2026-06-22 for context-aware character selection:

- Source sheets: `assets/source/user_character_suits/`
- Godot-ready full sheets and standing-pose derivatives: `godot/assets/character_suits/`
- Runtime catalog: `godot/scripts/Shared/CharacterSuitCatalog.gd`

## Recommended Asset Sources

### Kenney

Use first for prototyping assets, simple sports props, UI, and audio. Kenney assets are typically very easy to integrate and often use permissive terms.

Website: https://kenney.nl/assets

### Quaternius

Use for low-poly characters and animation packs after the core game works.

Website: https://quaternius.com/

### Poly Haven

Use for HDRIs, materials, and environmental polish.

Website: https://polyhaven.com/

### Mixamo

Use later for character animations if we decide to add animated avatars.

Website: https://www.mixamo.com/

### Sketchfab, CGTrader, BlenderKit

Use only after checking each model's exact license. These are useful for rackets, nets, courts, stadium props, and polished sports equipment, but licensing and file quality are inconsistent.

## Import Rules

- Prefer `.glb` for self-contained assets.
- Keep raw downloaded files in `assets/source/`.
- Commit license text or a license note in `assets/licenses/`.
- Rename imported files clearly.
- Avoid high-poly assets until performance is checked.
- Do not add assets with unclear commercial-use rights.

## Asset Priority

Only upgrade assets after gameplay works.

Order:

1. Better ball visibility
2. Better court material and contrast
3. Better racket proxy
4. Simple player/AI avatars
5. Audio feedback
6. Motion trails and impact effects
7. Menus and UI skin
8. Stadium/background props
9. Animation polish

## Visual Style Recommendation

Use a clean low-poly arcade style:

- readable silhouettes
- bright court contrast
- clear ball trail
- minimal background clutter
- simple characters
- strong feedback on hits

Avoid realistic visuals for the first version. Realistic assets raise expectations for animation, physics, lighting, and character motion.
