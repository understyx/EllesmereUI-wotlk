# Dead code notes

Retail-only means gated by features absent from 3.3.5 and not supplied by compatibility shims; the `C_CooldownViewer`/`C_UnitAuras` shims and Skada `C_DamageMeter` adapter are excluded.

### Blizzard skin

- `EllesmereUIBlizzardSkin/EllesmereUIBlizzardSkin.lua:_inspectFrame` and `EllesmereUIBlizzardSkin/EllesmereUIBlizzardSkin_InspectSheet.lua:inspectHook`: both wait for `INSPECT_READY`, which 3.3.5 never fires (it has `INSPECT_TALENT_READY`). The sheet's slot refresh after inspect data arrives therefore never runs; slot labels are now kept current by a `InspectPaperDollItemSlotButton_Update` hook instead, so `inspectHook`/`RefreshSlotStyles` can likely go. `rewrite` — `likely`.
- `EllesmereUIBlizzardSkin/EllesmereUIBlizzardSkin_InspectSheet.lua:CalculateAverageItemLevel`: only uses `C_PaperDollInfo.GetInspectItemLevel`, which `Compatibility/API.lua` does not shim, so the inspect sheet's average item level is always hidden on 3.3.5. `rewrite` — `certain`.
- `C_PaperDollInfo.GetInspectItemLevel` reads in both files: not shimmed, so other players' item level never appears in the tooltip or on the sheet, and the tooltip's inspect request for it gets no result. `rewrite` — `certain`.

### Cooldown Manager

- `EllesmereUICooldownManager/EllesmereUICooldownManager.lua` per-spell Threshold Text (`BuildFormatter` / `FormatterFor`, around line 5242): needs `C_StringUtil.CreateNumericRuleFormatter` and `Cooldown:SetCountdownFormatter`, neither of which exists on 3.3.5 or is shimmed, so the formatter is never attached and the "Threshold Seconds / Decimals / Color" options do nothing. `rewrite` (format in the `Compatibility/Frame.lua` countdown driver) — `certain`.
- `EllesmereUICooldownManager/EllesmereUICooldownManager.lua` proc-glow hooks (`InstallProcGlowHooks`, `ResolveBlizzChildSpellID`'s override fallback via `C_SpellBook.FindSpellOverrideByID`, no-op `ScanExistingProcGlows` / `OnProcGlowEvent`, around line 2517): `ActionButtonSpellAlertManager` does not exist on 3.3.5, so the hooks never install. The live proc-glow sources are `ns.SetCompatAdapterGlow` (Drain Soul `executeHealthPct`) and the per-spell Proc Aura engine (`EllesmereUICdmProcAura.lua`), both calling `ShowProcGlow` / `StopProcGlow` directly. `delete` the hook path — `certain`.
- `EllesmereUICooldownManager/EUI_CooldownManager_Options.lua` `isCustomInjected` greying (Proc Glow, Active State, glow rows, CD State, CD Ready sound; around lines 11799–12297): these sit in the `else` of `if isCustomInjected then`, so the condition is always false there. `delete` — `certain`.

### Aura Buff Reminders

- `EllesmereUIAuraBuffReminders/EUI_AuraBuffReminders_Options.lua:GetAllTalents` (line 1625) and `EllesmereUIAuraBuffReminders/EllesmereUIABR_TalentReminders.lua:Collect` (line 230): class-tree enumeration and talent-source tagging require unshimmed `C_ClassTalents`/`C_Traits`; the Wrath talent UI has no tree config, so the add-reminder talent list is empty and saved-reminder migration cannot identify a tree node. `rewrite` — `certain`.

### Unit Frames

- `EllesmereUIUnitFrames/EllesmereUIUnitFrames_PlayerAuras.lua` External Defensives (`EDF_*`): needs `C_UnitAuras.GetAuraDuration`, `GetAuraSlots`, `IsAuraFilteredOutByInstanceID` and the `EXTERNAL_DEFENSIVE` filter, none shimmed, so the frame never shows anything. `rewrite` — `certain`.
- Player Auras "Icon Size" (`playerAuras.iconSize`): no 3.3.5 consumer; the Wrath skin does not resize Blizzard's buff buttons. `rewrite` — `certain`.

### Nameplates

- `EllesmereUINameplates/EUI_Nameplates_Options.lua` Friendly Nameplate Settings cog: "Distance" (`friendlyPlateYOffset`), "Name Size" (`friendlyNameTextSize`) and "Show Health Percent" (`friendlyHideHealthText`) are saved but never read at runtime (Width/Height were wired 2026-12-05). `rewrite` (wire into `ApplyBarSize` / `UpdateHealthValues`) or `delete` the rows — `certain`.

### Shared status bars

- `Enum.StatusBarInterpolation` paths in `EllesmereUIUnitFrames/EllesmereUIUnitFrames.lua` (line 3583), `EllesmereUIRaidFrames/EllesmereUIRaidFrames.lua` (line 2011), `EllesmereUIResourceBars/EllesmereUIResourceBars.lua` (line 1308), and `EllesmereUICooldownManager/EllesmereUICdmBuffBars.lua` (line 3628): `Compatibility/API.lua` creates `Enum` but does not provide this member; Wrath smooth-bar assignments stay nil or fall back to unsmoothed `SetValue`. `rewrite` — `certain`.

## Removed (2026-12-05)

- Retail 12.0.7 secure unit-menu/target proxies (`USE_SECURE_UNIT_MENU_PROXY`, `GetSecureMenuProxy`, `GetSecureTargetProxy`) and their ClickCast branches; `AttachSecureUnitMenu` now always uses the Wrath `menu` action.
- `craftorders` / `reskinCraftOrders` window key.
- Action Bars `SyncEditModeIconCounts` / `EAB:SyncEditModeIcons`.
- CDM `EnforceCooldownViewerEditModeSettings` / `ns.ReapplyEditModePolicy`.
- Unit Frames castbar `EDIT_MODE_LAYOUTS_UPDATED` / `EditModeManagerFrame` hooks; Player Auras Retail `SkinAuraButton` / `SkinAllButtons`.
- Raid Frames `EDIT_MODE_LAYOUTS_UPDATED` registration and `EditModeManagerFrame` hooks.
- 68 unused local helpers, plus the helpers/constants they orphaned (`GetMeasure`, `GetActionButton`, `FindCooldown`, `GetCDMBarButton`, `ShowMinimapChild`, `crestMaxValues`, Inky Black / rune constants, chat `_rawCX`, …).
- Nameplate options `LiveApplyTimerPos` / `LiveApplyStackPos`: Retail bodies styled `af.cd.text` (Cooldown countdown text), which 3.3.5 aura slots lack, so live plates never updated. Both now call `ns.StyleAuraSlots`.
- CDM "temporary" memory profiler (`MemSnap` / `MemDelta`): its report function was unused, so it only cost `collectgarbage("count")` calls on the buff ticks.

## Still open

Many single-use `local X = …` constants/upvalues remain (e.g. `SEC_*` in CDM options, `PAGE_*` in Minimap options); they pre-date this cleanup and were not touched.
- Nameplate options "Show Friendly NPC Nameplates" setter still writes the Retail-only `nameplateShowFriendlyNPCs` / `nameplateShowFriendlyNpcs` CVars (no-ops on 3.3.5a; visibility is now handled by `PlateMethods:UpdateFriendlyNPCVisibility`). Safe to delete.
- `PlateMethods:UpdateFriendlyNPCVisibility` / `npcHidden` (Nameplates): friendly NPCs now go name-only when "Show Friendly NPC Nameplates" is off, so `hide` is always false. Delete the method, `ns.RefreshFriendlyNPCVisibility` and the `npcHidden` checks in `NT_Apply` unless a full-hide mode comes back.
- QoL "Hide Item Transforms" (`EllesmereUIQoL.lua`, ~3395-3450): reads `C_UnitAuras.GetBuffDataByIndex` and a Retail `UNIT_AURA` `updateInfo` payload; on 3.3.5a `UNIT_AURA` has no payload, so the handler returns before cancelling anything (only the `PLAYER_REGEN_ENABLED` sweep can run). The fishing outfit spells (131476 / 394009) are Retail-only. Rewrite against `UnitBuff` or delete.
