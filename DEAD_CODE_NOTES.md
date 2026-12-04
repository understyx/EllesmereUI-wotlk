# Dead code notes

Retail-only means gated by features absent from 3.3.5 and not supplied by compatibility shims; the `C_CooldownViewer`/`C_UnitAuras` shims and Skada `C_DamageMeter` adapter are excluded.

### Core

- `EllesmereUI_Kick.lua:EllesmereUI.USE_SECURE_UNIT_MENU_PROXY` (lines 68–74, 150–220): secure menu/target proxies work around Retail 12.0.7's click-binding gate; Wrath's build is below `120007`, making the flag false and all in-repo proxy calls unreachable. `delete` — `certain`.

### Blizzard skin

- `EllesmereUIBlizzardSkin/EllesmereUIBlizzardSkin.lua:_inspectFrame` and `EllesmereUIBlizzardSkin/EllesmereUIBlizzardSkin_InspectSheet.lua:inspectHook`: both wait for `INSPECT_READY`, which 3.3.5 never fires (it has `INSPECT_TALENT_READY`). The sheet's slot refresh after inspect data arrives therefore never runs. `rewrite` — `likely`.
- `C_PaperDollInfo.GetInspectItemLevel` reads in both files: not shimmed, so other players' item level never appears in the tooltip or on the sheet, and the tooltip's inspect request for it gets no result. `rewrite` — `certain`.

### Action bars

- `EllesmereUIActionBars/EllesmereUIActionBars.lua:SyncEditModeIconCounts` (line 9672): writes bar counts into Retail Edit Mode layouts. `C_EditMode` and `Enum.EditModeActionBarSetting` are not shimmed, so the function returns at its guard on 3.3.5. `delete` — `certain`.

### Cooldown Manager

- `EllesmereUICooldownManager/EllesmereUICooldownManager.lua:EnforceCooldownViewerEditModeSettings` (line 2854): changes Blizzard Cooldown Viewer Edit Mode settings; `C_EditMode` and the required Edit Mode enums are absent from 3.3.5 and `Compatibility/`, so the guard always returns. The separate `C_CooldownViewer` shim remains active. `delete` — `certain`.

- `EllesmereUICooldownManager/EllesmereUICooldownManager.lua` per-spell Threshold Text (`BuildFormatter` / `FormatterFor`, around line 5242): needs `C_StringUtil.CreateNumericRuleFormatter` and `Cooldown:SetCountdownFormatter`, neither of which exists on 3.3.5 or is shimmed, so the formatter is never attached and the "Threshold Seconds / Decimals / Color" options do nothing. `rewrite` (format in the `Compatibility/Frame.lua` countdown driver) — `certain`.

### Aura Buff Reminders

- `EllesmereUIAuraBuffReminders/EUI_AuraBuffReminders_Options.lua:GetAllTalents` (line 1625) and `EllesmereUIAuraBuffReminders/EllesmereUIABR_TalentReminders.lua:Collect` (line 230): class-tree enumeration and talent-source tagging require unshimmed `C_ClassTalents`/`C_Traits`; the Wrath talent UI has no tree config, so the add-reminder talent list is empty and saved-reminder migration cannot identify a tree node. `rewrite` — `certain`.

### Unit Frames

- `EllesmereUIUnitFrames/EllesmereUIUnitFrames.lua:frames._cbSuppressFrame` (line 11248) and `EllesmereUIUnitFrames/EllesmereUIUnitFrames_PlayerAuras.lua:auraPositionEvents` (line 526): the Edit Mode layout event and manager-close hooks have no 3.3.5 frame/event source; `C_EditMode` is absent and Compatibility does not synthesize these events. The separate world-entry refresh remains usable. `delete` — `certain`.
- `EllesmereUIUnitFrames/EllesmereUIUnitFrames_PlayerAuras.lua:SkinAuraButton` / `SkinAllButtons`: Retail aura-button skin (`BuffFrame.auraFrames`, `btn.Icon`, `btn.Duration`, `btn:UpdateDuration`). None exist on 3.3.5; the Wrath path is now `SkinWotlkAuraButton` (hooks `AuraButton_Update`). `delete` — `certain`.
- `EllesmereUIUnitFrames/EllesmereUIUnitFrames_PlayerAuras.lua` External Defensives (`EDF_*`): needs `C_UnitAuras.GetAuraDuration`, `GetAuraSlots`, `IsAuraFilteredOutByInstanceID` and the `EXTERNAL_DEFENSIVE` filter, none shimmed, so the frame never shows anything. `rewrite` — `certain`.
- Player Auras "Icon Size" (`playerAuras.iconSize`): no 3.3.5 consumer; the Wrath skin does not resize Blizzard's buff buttons. `rewrite` — `certain`.

### Raid Frames

- `EllesmereUIRaidFrames/EllesmereUIRaidFrames.lua:editModeWatcher` (line 1105): `EDIT_MODE_LAYOUTS_UPDATED` and `EditModeManagerFrame` hooks only handle Retail Edit Mode overlays; neither exists on 3.3.5 and Compatibility has no event producer. This uses raw `CreateFrame`, so its Retail event registration is not protected by the compatibility wrapper. The watcher’s world-entry refresh remains usable. `delete` — `likely`.

### Shared status bars

- `Enum.StatusBarInterpolation` paths in `EllesmereUIUnitFrames/EllesmereUIUnitFrames.lua` (line 3583), `EllesmereUIRaidFrames/EllesmereUIRaidFrames.lua` (line 2011), `EllesmereUIResourceBars/EllesmereUIResourceBars.lua` (line 1308), and `EllesmereUICooldownManager/EllesmereUICdmBuffBars.lua` (line 3628): `Compatibility/API.lua` creates `Enum` but does not provide this member; Wrath smooth-bar assignments stay nil or fall back to unsmoothed `SetValue`. `rewrite` — `certain`.

## Plain unused helpers

The supplied single-reference hint contains 68 local helper declarations with no second in-repo name reference, excluding `EllesmereUI_Profiles.lua`; these are ordinary unused helpers, not Retail-only findings. Examples: `GetEABOptUseShadow`, `PlayerHasInkyBlackness`, `GetCrestMaxValue`, `TravelResolveMythicId`, `MemReport`, `GetFlipBookAnim`.
