# TBT Game — hard rules (sticky; must survive long sessions)

- Commits only when RQD asks. Run `/skill:spry` on the diff first; sweep
  editor stragglers (`.import`, `.uid`) before committing.
- Never modify `../tbt-game-unity/` — reference only.
- Integer coordinates only. No 0.5 offsets, ever.
- Three-tier sprite system: modifiers COMPLETELY REPLACE floor properties.
  Never additive.
- Units equip 4 moves (Pokemon-style). No weapon inventory.
- 640x360 reference resolution, integer scaling only.
- No abbreviated variable names (`player_health`, not `plyr_hlth`).
- Full guidance lives in `CLAUDE.md` (auto-loaded) and `.claude/guide.md`.
