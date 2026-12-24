// Apply local art after copying the source assets from the legacy project.
export function applyCityRuins(map) {
  for (const sprite of map.sprites) {
    if (sprite.buildingId && /^maps\/NEWCITY_01\/House_HK_[1-7]\.png$/.test(sprite.file)) {
      sprite.destroyedFile = sprite.file.slice(0, -4) + '-ruin.png';
    }
  }
}
