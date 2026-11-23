# 18: Load only the texture maps the shaders draw

State: open
Status: ready-for-agent
Category: enhancement
Created: 2026-11-23
Source: whole-project audit, decisions agreed with the owner on 2026-11-11

## What to build

Board, rider and sail materials fetch all five maps of their hero atlas but sample only `condition`, so most of the style texture pack is loaded and never drawn. Agreed: stop loading the unused maps; keep the assets and generator.

## Acceptance criteria

- [ ] Styling the scene loads only maps a shader samples, measured as the number of textures in `ModelTextureLibrary`'s cache before and after.
- [ ] The sail shader's unused texture uniforms and the assertions that only checked their names are removed.
- [ ] The look is unchanged in a rendered capture.
- [ ] `validate.sh` passes.

## Comments
