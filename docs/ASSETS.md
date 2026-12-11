# Asset provenance

The game combines project-authored code and vector geometry with a separately developed, reference-based ending portrait. AI assistance was used during development; [CREDITS.md](../CREDITS.md) records the contributions and research references.

## Code, geometry, text, and sound

The renderer and gameplay are implemented in 6502 assembly. The line rasterizer was developed for this project, inspired by general techniques studied in Elite; it is not a copy of Elite's source.

Mission layouts, guards, pickups, doors, and effects are defined as coordinates and line segments in the mission sources and generators. The static line-tile library is generated from generic line patterns. The System Guide renders the item's geometric shape into precomputed rotation poses at build time.

The five-by-seven font uses project-authored glyph matrices reused from the creator's earlier Hangar project. The committed `mission*/assets/font.json` files are the source; the ending's additional `@` glyph is defined in `tools/build_reveal_assets.py`.

Story and interface text were developed for Cyber-Furry Hunter 3D. The startup, shutdown, and mission-result code excerpts are generated from the game's actual source. Sound effects are produced by the game's NES audio routines. No recorded samples or music are included.

## Chungus-6502 ending portrait

The character image began with a user-supplied Big Chungus cartoon reference. Image-generation edits produced the NES-style illustration and its cyborg features and belly marking. The approved artwork was then quantized into NES tiles and palettes. The scanning visor, victory text, and replay prompt are implemented by the project's asset tools and presentation code.

This portrait is reference-based artwork and is documented separately from the original renderer, gameplay, and vector geometry. Its provenance record does not establish a license for the supplied reference or associated character design.

The approved native assets are committed in [`presentation/reveal-source`](../presentation/reveal-source/):

| File | Purpose |
| --- | --- |
| `chr.bin` | NES background tile patterns |
| `nametable.bin` | Tile placement and palette attributes |
| `palette.bin` | NES palette values |
| `visor.json` | Approved visor animation states |
| `assets.json` | Conversion metadata |
| `provenance.json` | Asset hashes and provenance record |

`tools/build_reveal_assets.py` verifies these inputs, adds the text, and packages the animation. Rebuilding the game uses these committed assets and does not require the original reference image, an image-generation service, or assets from another repository.

## Scope

No third-party game ROMs, WAD files, reference screenshots, or external game-engine source are included. The release does not contain the earlier experimental music arrangement or a FamiStudio engine.

The [MIT license](../LICENSE) covers the project's original program code and build/test tools. This document records asset sources and production methods; it does not grant rights to third-party names, characters, or reference designs, including those associated with the ending portrait.
