--------------------------------------------------------------------------------
-- nugsCastBars
-- Copyright (c) 2026 nugs. All Rights Reserved.
-- Unauthorized copying, distribution, or modification is prohibited. See LICENSE.
--------------------------------------------------------------------------------
-- nugsCastBars  -  Options.lua
-- One settings window. Down the left: every bar with its own switch, then interrupts and
-- the general settings. Across the top, for a bar: how it looks, its colours, its text,
-- its position. On the right: samples of the bar being edited, in every state it can be
-- in, drawn by the code that draws the real ones.
--
-- The four tabs are the same for every bar, and moving to another bar stays on the tab
-- you were on, so the same setting on two bars is one click apart.
--
-- This file says WHAT the settings are. How a row, a switch or a slider looks and works
-- is nugsUI.lua's business, shared with the rest of the nugs addons.
--------------------------------------------------------------------------------
local ADDON_NAME, NCB = ...
local Kit = NCB.Kit

-- The family's own colours, for the few things drawn here by hand.
local C = {
    accent = { 0.35, 0.72, 1.00, 1.00 },
    text   = { 0.82, 0.82, 0.82 },
    faint  = { 0.50, 0.50, 0.50 },
    gold   = { 1.00, 0.84, 0.42 },
}

local WIDTH, HEIGHT, RAIL_W, SIDE_W = 1040, 650, 196, 324

local window
local currentKey = "player"   -- a key of NCB.UNITS, "gcd", "interrupts" or "general"

local function cfg()  return NCB.Config(currentKey) end
local function gcfg() return NCB.db.gcd end
local function isBoss()   return currentKey == "boss" end
local function isPlayer() return currentKey == "player" end
-- The bars that show somebody else's cast, and so the only ones where "can I kick this"
-- is a question worth colouring.
local function isEnemyBar()
    return currentKey == "target" or currentKey == "focus" or currentKey == "boss"
end

--------------------------------------------------------------------------------
-- Short ways to say "this setting of the bar", "of the global cooldown bar" and "this
-- general setting"
--------------------------------------------------------------------------------
local function Bar(key, row)
    row.get = function() return cfg()[key] end
    row.set = function(v) cfg()[key] = v end
    row.default = function() return NCB.BarDefault(currentKey, key) end
    return row
end

local function Gcd(key, row)
    row.get = function() return gcfg()[key] end
    row.set = function(v) gcfg()[key] = v end
    row.default = function() return NCB.defaults.gcd[key] end
    return row
end

-- `after` runs once the setting is stored.
local function General(key, row, after)
    row.get = function() return NCB.db[key] end
    row.set = function(v)
        NCB.db[key] = v
        if after then after() end
    end
    row.default = function() return NCB.defaults[key] end
    return row
end

-- A dropdown of textures or fonts, showing the one chosen.
local function Media(kind, row)
    row.text = function() return tostring(row.get()) end
    if kind == "font" then
        row.font = function() return NCB.FontPath(row.get()) end
    else
        row.texture = function() return NCB.TexturePath(row.get()) end
    end
    row.items = function()
        local out = {}
        for _, e in ipairs(kind == "font" and NCB.FontList() or NCB.TextureList()) do
            out[#out + 1] = {
                text = e.name, checked = (e.name == row.get()),
                texture = (kind ~= "font") and e.path or nil,
                font = (kind == "font") and e.path or nil,
                func = function() row.set(e.name); window:Changed() end,
            }
        end
        return out
    end
    return row
end

local function ToggleLock() NCB.Bars:ToggleLock(not NCB.db.locked) end
local function LockLabel() return NCB.db.locked and "Unlock bars" or "Lock bars" end
local function LockIcon() return NCB.db.locked and "lock" or "unlock" end

--------------------------------------------------------------------------------
-- A cast bar's four pages
--------------------------------------------------------------------------------
local function BuildBarLook()
    local page = window:Page({ key = "bar:look", label = "Bar", icon = "bars" })

    local card = page:Card()
    card:Switch(Bar("enabled", { label = "Show this bar" }))
    card:Switch({
        label = "Hide Blizzard's own bar", desc = "Bringing it back takes a /reload.",
        get = function() return cfg().hideBlizzard end,
        set = function(v)
            cfg().hideBlizzard = v
            if v then NCB.Bars:HideBlizzard() else NCB.Print("Blizzard's bar comes back after a /reload.") end
        end,
        default = function() return NCB.BarDefault(currentKey, "hideBlizzard") end,
    })

    card = page:Card("Size and shape")
    card:Slider(Bar("width", { label = "Width", min = 60, max = 600, step = 2 }))
    card:Slider(Bar("height", { label = "Height", min = 8, max = 64, step = 1 }))
    card:Slider(Bar("scale", { label = "Scale", min = 0.5, max = 2, step = 0.05, percent = true }))
    card:Dropdown(Media("texture", Bar("texture", { label = "Texture" })))
    card:Switch(Bar("showBorder", { label = "Border" }))
    card:Switch(Bar("showSpark", { label = "Spark", desc = "The bright line where the bar is filling." }))
    card:Switch(Bar("showLatency", { label = "Latency tail", show = isPlayer,
        desc = "Marks where your next cast can already start." }))

    -- One choice for two settings: whether there is an icon, and at which end.
    card = page:Card("Spell icon")
    local function hasIcon() return cfg().showIcon and cfg().iconSide ~= "NONE" end
    card:Segment({
        label = "Side", options = NCB.ICON_SIDES,
        get = function() return hasIcon() and cfg().iconSide or "NONE" end,
        set = function(v)
            cfg().showIcon = v ~= "NONE"
            if v ~= "NONE" then cfg().iconSide = v end
        end,
        default = function() return NCB.BarDefault(currentKey, "iconSide") end,
    })
    card:Slider(Bar("iconGap", { label = "Space to the bar", min = 0, max = 20, step = 1, show = hasIcon }))
    card:Switch(Bar("iconZoom", { label = "Trim the icon's edge", show = hasIcon,
        desc = "Cuts off the frame painted round every icon." }))

    card = page:Card("When a cast ends")
    card:Slider(Bar("holdTime", { label = "Stay for", min = 0, max = 2, step = 0.05, format = "%.2fs" }))
    card:Slider(Bar("fadeTime", { label = "Fade out over", min = 0.05, max = 2, step = 0.05, format = "%.2fs" }))
end

local function BuildBarColours()
    local page = window:Page({ key = "bar:colours", label = "Colours", icon = "drop" })

    local card = page:Card("Casts")
    card:Color(Bar("colorCast", { label = "Casting" }))
    card:Color(Bar("colorChannel", { label = "Channelling" }))
    card:Color(Bar("colorSuccess", { label = "Finished" }))
    card:Color(Bar("colorFailed", { label = "Interrupted or failed" }))

    card = page:Card("Interrupts")
    card:Color(Bar("colorUninterruptible", { label = "Cannot be interrupted" }))
    card:Switch(Bar("showShield", { label = "Shield icon as well" }))
    card:Switch(Bar("showInterruptReady", { label = "Show when your interrupt is ready", show = isEnemyBar }))
    card:Color(Bar("colorInterruptReady", { label = "Interrupt ready",
        show = function() return isEnemyBar() and cfg().showInterruptReady end }))
    card:Switch(Bar("showInterruptNotReady", { label = "Show when it is on cooldown", show = isEnemyBar }))
    card:Color(Bar("colorInterruptNotReady", { label = "Interrupt on cooldown",
        show = function() return isEnemyBar() and cfg().showInterruptNotReady end }))
    card:Note(function()
        if #NCB.Interrupts.spells == 0 then
            return "|cffffd56bNo interrupt was found for you|r, so the last two do nothing. "
                .. "You can name one under Interrupts, on the left."
        end
        return "These come before the casting and channelling colours, and only on a cast that can be interrupted."
    end, function() return isEnemyBar() and (cfg().showInterruptReady or cfg().showInterruptNotReady) end)

    card = page:Card("Bar and text")
    card:Color(Bar("colorText", { label = "Text" }))
    card:Color(Bar("colorBackground", { label = "Background", alpha = true }))
    card:Color(Bar("colorBorder", { label = "Border", alpha = true,
        grey = function() return not cfg().showBorder end }))
end

local function BuildBarText()
    local page = window:Page({ key = "bar:text", label = "Text", icon = "text" })

    local card = page:Card()
    card:Dropdown(Media("font", Bar("font", { label = "Font" })))
    card:Slider(Bar("fontSize", { label = "Size", min = 6, max = 28, step = 1 }))
    card:Segment(Bar("fontOutline", { label = "Outline", options = NCB.OUTLINES }))

    local function name() return cfg().showName end
    card = page:Card("Spell name")
    card:Switch(Bar("showName", { label = "Show the spell name" }))
    card:Segment(Bar("nameJustify", { label = "Align", options = NCB.JUSTIFY, show = name }))
    card:Slider(Bar("nameMaxChars", { label = "Longest name", desc = "In letters. 0 never shortens it.",
        min = 0, max = 40, step = 1, show = name }))

    local function timer() return cfg().showTime end
    card = page:Card("Timer")
    card:Switch(Bar("showTime", { label = "Show the timer" }))
    card:Segment(Bar("timeFormat", { label = "Counts", options = NCB.TIME_FORMATS, below = true, show = timer }))
    card:Slider(Bar("decimals", { label = "Decimals", min = 0, max = 2, step = 1, show = timer }))

    local function target() return cfg().showTarget end
    card = page:Card("Who it is aimed at")
    card:Switch(Bar("showTarget", { label = "Show the cast's target", desc = "As it was when the cast started." }))
    card:Segment(Bar("targetPos", { label = "Where", options = NCB.TARGET_POS, below = true, show = target }))
    card:Switch(Bar("targetClassColor", { label = "In their class colour", show = target }))
    card:Switch(Bar("warnOnYou", { label = "Red when it is you", show = target }))
end

local function BuildBarPlace()
    local page = window:Page({ key = "bar:place", label = "Position", icon = "move" })

    local card = page:Card("Placing")
    card:Button({
        label = "Drag it into place", desc = "This window steps aside until you lock them.",
        button = LockLabel, func = ToggleLock,
    })
    -- No default offered on these two: they count from whichever corner or edge the bar
    -- was last dropped by, so the default numbers would mean another spot.
    card:Slider({ label = "Left and right", min = -900, max = 900, step = 1,
        get = function() return cfg().x end, set = function(v) cfg().x = v end })
    card:Slider({ label = "Up and down", min = -600, max = 600, step = 1,
        get = function() return cfg().y end, set = function(v) cfg().y = v end })

    card = page:Card("Boss bars", isBoss)
    card:Segment(Bar("grow", { label = "Stack", options = NCB.GROWS }))
    card:Slider(Bar("spacing", { label = "Space between", min = 0, max = 40, step = 1 }))
    card:Note("Boss 1 is the bar you drag. The rest follow it.")
end

--------------------------------------------------------------------------------
-- The global cooldown bar's pages
-- Not one of NCB.UNITS, because the global cooldown is not a cast: no unit, no spell, no
-- target. What it shares with the bars is under the same four tabs.
--------------------------------------------------------------------------------
local function attached() return gcfg().anchor == "playerbar" end
local function free()     return gcfg().anchor ~= "playerbar" end

local function BuildGCDLook()
    local page = window:Page({ key = "gcd:look", label = "Bar", icon = "bars" })

    local card = page:Card()
    card:Switch(Gcd("enabled", { label = "Show this bar" }))
    card:Segment(Gcd("mode", { label = "Runs", options = NCB.GCD_MODES, below = true,
        desc = "All the time is a beat to press along to. It starts over on each press." }))
    card:Switch(Gcd("hideWhenReady", { label = "Hide in between", desc = "Off leaves an empty bar in its place.",
        show = function() return gcfg().mode == "window" end }))
    card:Segment(Gcd("visibility", { label = "When", options = NCB.GCD_VISIBILITY, below = true }))

    card = page:Card("Size and shape")
    card:Slider(Gcd("width", { label = "Width", min = 60, max = 600, step = 2, show = free }))
    card:Slider(Gcd("height", { label = "Height", min = 2, max = 40, step = 1 }))
    card:Slider(Gcd("scale", { label = "Scale", min = 0.5, max = 2, step = 0.05, percent = true, show = free }))
    card:Note("Width and scale follow the player bar while this one sits under it.", attached)
    card:Dropdown(Media("texture", Gcd("texture", { label = "Texture" })))
    card:Segment(Gcd("direction", { label = "As it runs out", options = NCB.GCD_DIRECTIONS }))
    card:Switch(Gcd("showBorder", { label = "Border" }))
    card:Switch(Gcd("showSpark", { label = "Spark", desc = "The bright line at the moving end." }))
    card:Switch(Gcd("showLatency", { label = "Latency tail",
        desc = "Marks where your next press already counts." }))
end

local function BuildGCDColours()
    local page = window:Page({ key = "gcd:colours", label = "Colours", icon = "drop" })
    local card = page:Card()
    card:Color(Gcd("color", { label = "Bar" }))
    card:Color(Gcd("colorBackground", { label = "Background", alpha = true }))
    card:Color(Gcd("colorBorder", { label = "Border", alpha = true,
        grey = function() return not gcfg().showBorder end }))
    card:Color(Gcd("colorLatency", { label = "Latency tail", alpha = true,
        grey = function() return not gcfg().showLatency end }))
    card:Color(Gcd("colorText", { label = "Timer",
        grey = function() return not gcfg().showTime end }))
end

local function BuildGCDText()
    local page = window:Page({ key = "gcd:text", label = "Text", icon = "text" })
    local function timer() return gcfg().showTime end
    local card = page:Card("Timer")
    card:Switch(Gcd("showTime", { label = "Show the time left",
        desc = "The bar itself is usually quicker to read." }))
    card:Dropdown(Media("font", Gcd("font", { label = "Font", show = timer })))
    card:Slider(Gcd("fontSize", { label = "Size", min = 6, max = 24, step = 1, show = timer }))
    card:Segment(Gcd("fontOutline", { label = "Outline", options = NCB.OUTLINES, show = timer }))
    card:Slider(Gcd("decimals", { label = "Decimals", min = 0, max = 2, step = 1, show = timer }))
end

local function BuildGCDPlace()
    local page = window:Page({ key = "gcd:place", label = "Position", icon = "move" })
    local card = page:Card("Placing")
    card:Segment(Gcd("anchor", { label = "Where", options = NCB.GCD_ANCHORS, below = true }))
    card:Note("It keeps the player bar's width and goes wherever that bar goes.", attached)
    card:Slider(Gcd("gap", { label = "Space below the player bar", min = 0, max = 30, step = 1, show = attached }))
    card:Button({
        label = "Drag it into place", desc = "This window steps aside until you lock them.", show = free,
        button = LockLabel, func = ToggleLock,
    })
    card:Slider({ label = "Left and right", min = -900, max = 900, step = 1, show = free,
        get = function() return gcfg().x end, set = function(v) gcfg().x = v end })
    card:Slider({ label = "Up and down", min = -600, max = 600, step = 1, show = free,
        get = function() return gcfg().y end, set = function(v) gcfg().y = v end })
end

--------------------------------------------------------------------------------
-- Add your own sound
--
-- Paste a path, press Test, hear it, name it. The name is in the list of sounds from
-- then on, and in the other nugs addons too.
--
-- Test is not decoration: the client returns nothing at all for a file it cannot find,
-- so a path can be checked before it is kept. Without that this would be asking people to
-- type an exact string and find out it was wrong by hearing silence mid-pull.
--------------------------------------------------------------------------------
local soundPopup
local OpenSoundList   -- the dropdown on the Interrupts page, opened again when done here

local function BuildSoundPopup()
    local f = Kit.Popup({ title = "Your own sounds", subtitle = "Any .ogg or .mp3 file, once the game can find it.",
                          width = 460, height = 530, owner = window })
    local body = f.body

    -- At the top. What people get wrong - which folder, whether the game was running when
    -- the file was copied in - is decided before they reach the box.
    local how = Kit.Text(body,
        "|cff8cd2ff1.|r  Close the game and put the file inside any addon's folder. A file "
        .. "copied in while the game runs needs a full restart; /reload is not enough.\n"
        .. "|cff8cd2ff2.|r  Paste its path here, with every folder and the ending:\n"
        .. "      |cffe6ebf2Interface/AddOns/EXBoss/Sound/testsplat.ogg|r\n"
        .. "|cff8cd2ff3.|r  Press Test. If you hear it, name it and save it.", 11.5, Kit.C.sub)
    how:SetPoint("TOPLEFT")
    how:SetPoint("TOPRIGHT")
    how:SetSpacing(4)

    local pathBox, nameBox, save
    local status = Kit.Text(body, "", 11.5, Kit.C.sub)
    local function Say(text, color)
        status:SetText(text)
        status:SetTextColor(unpack(color or Kit.C.sub))
    end

    -- Cleared on every edit: a pass left over from the last path would be claiming
    -- something about a string nobody has tested.
    function f.Reset()
        f.verified = nil
        save:SetGrey(true)
        Say("")
    end

    pathBox = Kit.Field(body, { label = "File path", placeholder = "Interface/AddOns/...",
        maxLetters = 400, live = function() f.Reset() end })
    pathBox:SetPoint("TOPLEFT", 0, -106)
    pathBox:SetPoint("RIGHT", -88, 0)

    local test = Kit.Button(body, "Test", 80, 28, function()
        local path = pathBox:GetText() or ""
        local ok, why = NCB.VerifySound(path)
        f.verified = ok and NCB.TrimName(path) or nil
        Say(ok and "Played. Give it a name and save it." or why, ok and C.accent or C.gold)
        save:SetGrey(not ok)
        if ok and (nameBox:GetText() or "") == "" then
            -- From the file's name, which is what people were going to type anyway.
            nameBox:SetText(f.verified:match("([^/\\]+)%.%w+$") or "")
        end
    end, "primary")
    test:SetIcon("play", 11)
    test:SetPoint("LEFT", pathBox, "RIGHT", 8, 0)

    nameBox = Kit.Field(body, { label = "Name", placeholder = "Name it", maxLetters = 60 })
    nameBox:SetPoint("TOPLEFT", 0, -142)
    nameBox:SetPoint("RIGHT", -88, 0)

    save = Kit.Button(body, "Save", 80, 28, function()
        if not f.verified then return end
        local ok, why = NCB.AddCustomSound(nameBox:GetText(), f.verified)
        if not ok then Say(why, C.gold) return end
        f.Reset()
        pathBox:SetText("")
        nameBox:SetText("")
        f.RefreshOwn()
        NCB.RefreshOptions()
        Say("Saved. It is in the list of sounds now.", C.accent)
    end)
    save:SetPoint("LEFT", nameBox, "RIGHT", 8, 0)

    status:SetPoint("TOPLEFT", 1, -180)
    status:SetPoint("TOPRIGHT", 0, -180)
    status:SetJustifyV("TOP")
    status:SetHeight(34)
    status:SetSpacing(3)

    -- Only this addon's own. A sound from another nugs addon is in the list to pick, but
    -- it is that addon's to delete.
    local ownTitle = Kit.Text(body, "Saved here", 12, Kit.C.sub)
    ownTitle:SetPoint("TOPLEFT", 1, -222)
    local well = CreateFrame("Frame", nil, body)
    well:SetPoint("TOPLEFT", 0, -242)
    well:SetPoint("BOTTOMRIGHT", 0, 42)
    Kit.Panel(well, 8, Kit.C.card, Kit.C.cardRim)
    local none = Kit.Text(well, "Nothing yet.", 11.5, Kit.C.faint)
    none:SetPoint("CENTER")
    local scroll = Kit.Scroll(well, 424 - 26)
    scroll:SetPoint("TOPLEFT", 10, -6)
    scroll:SetPoint("BOTTOMRIGHT", -16, 6)

    local rows = {}
    local function OwnRow(i)
        local row = CreateFrame("Frame", nil, scroll.content)
        row:SetHeight(30)
        row:SetPoint("TOPLEFT", 0, -(i - 1) * 30)
        row:SetPoint("TOPRIGHT", 0, -(i - 1) * 30)
        local remove = Kit.Button(row, "", 28, 24, function()
            NCB.RemoveCustomSound(row.name)
            f.RefreshOwn()
            NCB.RefreshOptions()
        end, "danger")
        remove:SetIcon("trash", 12)
        remove:SetPoint("RIGHT")
        remove.tip = "Remove it from the list. The file stays."
        local play = Kit.Button(row, "", 28, 24, function() PlaySoundFile(row.path, "Master") end)
        play:SetIcon("play", 11)
        play:SetPoint("RIGHT", remove, "LEFT", -6, 0)
        play.tip = "Listen"
        row.text = Kit.Text(row, "", 12)
        row.text:SetPoint("LEFT", 4, 0)
        row.text:SetPoint("RIGHT", play, "LEFT", -8, 0)
        row.text:SetWordWrap(false)
        rows[i] = row
        return row
    end
    function f.RefreshOwn()
        local own = NCB.db.customSounds or {}
        for i, entry in ipairs(own) do
            local row = rows[i] or OwnRow(i)
            row.name, row.path = entry.name, entry.path
            row.text:SetText(entry.name)
            row:Show()
        end
        for i = #own + 1, #rows do rows[i]:Hide() end
        none:SetShown(#own == 0)
        scroll.content:SetHeight(math.max(1, #own * 30))
        scroll:UpdateBar()
    end

    -- Back to the list, since the reason anybody is here is to pick what they just added.
    -- Saving does not do it: adding two in a row is common.
    local done = Kit.Button(body, "Done", 80, 28, function()
        f:Hide()
        OpenSoundList()
    end)
    done:SetPoint("BOTTOMRIGHT")
    return f
end

local function OpenSounds()
    soundPopup = soundPopup or BuildSoundPopup()
    soundPopup.Reset()
    soundPopup.RefreshOwn()
    soundPopup:Show()
    soundPopup:Raise()
end

--------------------------------------------------------------------------------
-- Interrupts page
--------------------------------------------------------------------------------
local function OnScreen()
    local mode = NCB.db.interruptAnnounce
    return mode == "screen" or mode == "both"
end

local function SoundItems()
    -- The way to add one comes first: with a sound pack loaded the list runs to dozens,
    -- and whatever is at the bottom is not found.
    local out = {
        { text = "Add or remove your own...", func = OpenSounds },
        { divider = true },
    }
    for _, e in ipairs(NCB.SoundList()) do
        out[#out + 1] = {
            text = e.name, checked = (e.name == NCB.db.interruptSoundName),
            aside = { icon = "play", tip = "Listen", func = function() NCB.PlayCue(e.name) end },
            func = function()
                NCB.db.interruptSoundName = e.name
                NCB.PlayCue(e.name)
                window:Changed()
            end,
        }
    end
    return out
end

local function BuildInterruptsPage()
    local page = window:Page({ key = "interrupts", label = "Interrupts" })
    local function Watch() NCB.Interrupts:UpdateWatcher() end

    local card = page:Card("When you land one")
    card:Segment(General("interruptAnnounce", { label = "Announce it", options = NCB.ANNOUNCE, below = true }, Watch))
    card:Note("In a fight, chat cannot say who was casting. The message on screen can.",
        function() return NCB.db.interruptAnnounce == "chat" or NCB.db.interruptAnnounce == "both" end)
    card:Switch(General("interruptSound", { label = "Play a sound" }, Watch))
    local sound = card:Dropdown({
        label = "Sound", show = function() return NCB.db.interruptSound end,
        text = function() return NCB.db.interruptSoundName end, items = SoundItems,
    })
    OpenSoundList = function() Kit.Menu.Open(sound.control, SoundItems, nil, sound.control:GetWidth()) end
    card:Button({
        label = "Try it out", desc = "Your own interrupts count, and your pet's.",
        button = "Test", icon = "play",
        grey = function() return NCB.db.interruptAnnounce == "off" and not NCB.db.interruptSound end,
        -- The name goes in the third slot, which is the shape a real interrupt takes in
        -- combat: a name that can be drawn but not joined to the sentence.
        func = function() NCB.Interrupts:Announce("Chaos Bolt", nil, "Rageclaw Shaman") end,
    })

    card = page:Card("Message on screen", OnScreen)
    card:Dropdown(Media("font", General("announceFont", { label = "Font" })))
    card:Slider(General("announceFontSize", { label = "Size", min = 8, max = 48, step = 1 }))
    card:Segment(General("announceOutline", { label = "Outline", options = NCB.OUTLINES }))
    card:Color(General("announceColor", { label = "Colour" }))
    card:Slider(General("announceHold", { label = "Stay for", min = 0, max = 5, step = 0.1, format = "%.1fs" }))
    card:Slider(General("announceFade", { label = "Fade out over", min = 0.1, max = 3, step = 0.1, format = "%.1fs" }))
    card:Note("Unlock the bars to drag it into place.")

    card = page:Card("Your interrupt")
    card:Input(General("interruptSpells", {
        label = "Spell id", desc = "Found from your class. Fill this in only if it picked the wrong one.",
        placeholder = "Automatic",
        tip = { "Separate several with commas.", "/ncast diag prints what was found." },
        status = function()
            local spells = NCB.Interrupts.spells
            if #spells == 0 then return "Nothing found, so interrupt colours do nothing.", true end
            local names = {}
            for _, id in ipairs(spells) do names[#names + 1] = NCB.Interrupts:Name(id) end
            return "Using |cff8cd2ff" .. table.concat(names, ", ") .. "|r"
                .. (NCB.Interrupts.fromOverride and ", as you asked" or "")
        end,
    }, function() NCB.Interrupts:Rebuild() end))
    card:Note("Bars can change colour when it is ready: Target, Focus and Boss, under Colours.")
end

--------------------------------------------------------------------------------
-- General page
--------------------------------------------------------------------------------
local function BuildGeneralPage()
    local page = window:Page({ key = "general", label = "General" })

    local card = page:Card()
    card:Switch(General("enabled", { label = "Cast bars on", desc = "The main switch, for every bar at once." }))
    card:Switch({
        label = "Minimap button",
        get = function() return not NCB.db.minimapHidden end,
        set = function(v)
            NCB.db.minimapHidden = not v
            NCB.SetMinimapShown(v)
        end,
        default = function() return not NCB.defaults.minimapHidden end,
    })

    card = page:Card("Out of the way")
    for _, opt in ipairs(NCB.HIDE_OPTIONS) do
        card:Switch({
            label = opt.label, desc = opt.tip,
            get = function() return (NCB.db.hideWhen or {})[opt.key] end,
            set = function(v)
                NCB.db.hideWhen = NCB.db.hideWhen or {}
                NCB.db.hideWhen[opt.key] = v and true or false
                if NCB.RecheckHide then NCB.RecheckHide() end
            end,
            default = function() return NCB.defaults.hideWhen[opt.key] end,
        })
    end
    card:Note("Covers every bar and the interrupt message, except while unlocked.")

    -- Loading is always a deliberate act and nothing saves itself, so the name is picked
    -- or typed first, and what happens to it is a button.
    card = page:Card("Profiles")
    local typed, nameRow = "", nil
    -- What is in the box right now. The row's own `set` waits for Enter or a click away,
    -- and clicking a button does not reliably take the focus off an edit box.
    local function Name() return NCB.TrimName(nameRow and nameRow.box:GetText() or typed) end
    local function Known() return NCB.Profile.account.profiles[Name()] ~= nil end
    nameRow = card:Input({
        label = "Name", desc = "Shared by all your characters. Save again to keep later changes.",
        placeholder = "Type a name, or pick one below",
        get = function() return typed end, set = function(v) typed = v end,
        live = function(v) typed = v; window:Refresh() end,
        status = function()
            local active, matches = NCB.ProfileStatus()
            if not active then return "None loaded" end
            return "Loaded: |cff8cd2ff" .. active .. "|r" .. (matches and "" or "  |cffffd56b(changed since)|r")
        end,
    })
    card:Dropdown({
        label = "Saved profiles",
        grey = function() return #NCB.ProfileNames() == 0 end,
        text = function() return Known() and Name() or #NCB.ProfileNames() == 0 and "None yet" or "Pick one" end,
        items = function()
            local out = {}
            for _, name in ipairs(NCB.ProfileNames()) do
                out[#out + 1] = { text = name, checked = (name == Name()), func = function()
                    typed = name
                    nameRow.box:SetText(name)
                    window:Refresh()
                end }
            end
            return out
        end,
    })
    card:Buttons({
        { label = "Save", kind = "primary", grey = function() return Name() == "" end, func = function()
            local name, existed = Name(), Known()
            if NCB.SaveProfile(name) then
                NCB.Print((existed and "profile updated: " or "profile saved: ") .. name)
                NCB.RefreshOptions()
            end
        end, tip = "Keep the settings as they are now under this name." },
        { label = "Load", grey = function() return not Known() end, func = function()
            local name = Name()
            if NCB.LoadProfile(name) then NCB.Print("profile loaded: " .. name) end
        end, tip = "Replaces this character's settings." },
        { label = "Delete", kind = "danger", icon = "trash", grey = function() return not Known() end, func = function()
            local name = Name()
            if NCB.DeleteProfile(name) then
                NCB.Print("profile deleted: " .. name)
                NCB.RefreshOptions()
            end
        end },
    })

    card = page:Card("All bars at once")
    local copy
    copy = card:Button({
        label = "Make them match", desc = "Copies one bar's look to the others. Sizes and positions stay.",
        button = "Copy from...",
        func = function()
            local items = {}
            for _, def in ipairs(NCB.UNITS) do
                items[#items + 1] = { text = def.label, func = function()
                    NCB.CopyLook(def.key)
                    NCB.Print("every bar now uses the " .. def.label .. " bar's look.")
                    NCB.RefreshOptions()
                end }
            end
            Kit.Menu.Open(copy.control, items)
        end,
    })
    card:Button({
        label = "Start over", desc = "Every cast bar's look, size and position.",
        button = "Reset every bar", kind = "danger",
        func = function()
            for _, def in ipairs(NCB.UNITS) do NCB.ResetBar(def.key) end
            NCB.Print("every bar reset to defaults.")
            NCB.RefreshOptions()
        end,
    })

    card = page:Card("Chat commands")
    card:Note("|cff8cd2ff/ncast|r  opens this window\n"
        .. "|cff8cd2ff/ncast unlock|r  and  |cff8cd2fflock|r  place the bars\n"
        .. "|cff8cd2ff/ncast test|r  plays a demo cast\n"
        .. "|cff8cd2ff/ncast reset|r  and a bar's name, or all, starts it over\n"
        .. "|cff8cd2ff/ncast on|r  and  |cff8cd2ffoff|r  are the main switch\n"
        .. "|cff8cd2ff/ncast help|r  lists the rest")
end

--------------------------------------------------------------------------------
-- The samples on the right
--------------------------------------------------------------------------------
local PAD, ROOM = 15, SIDE_W - 30
local side = {}          -- title, hint, buttons
local samples = {}       -- { bar, label }, reused
local gcdSample, messageSample

-- The states a bar can be in, most telling first: whatever does not fit is left off.
-- Only the first one plays through its ending, which is what shows how long a bar stays
-- and fades. The others would turn into the finished colour under the wrong label.
local CASTING, CHANNEL = {}, { channel = true, loop = true }
local READY, NOT_READY = { ready = true, loop = true }, { ready = false, loop = true }
local LOCKED = { locked = true, loop = true }
local STOPPED, FINISHED = { finish = "interrupted" }, { finish = "success" }

local function StatesToShow()
    local list = { { "Casting", CASTING }, { "Channelling", CHANNEL } }
    if isEnemyBar() and cfg().showInterruptReady then list[#list + 1] = { "Your interrupt is ready", READY } end
    if isEnemyBar() and cfg().showInterruptNotReady then list[#list + 1] = { "Your interrupt is on cooldown", NOT_READY } end
    list[#list + 1] = { "Cannot be interrupted", LOCKED }
    list[#list + 1] = { "Interrupted", STOPPED }
    list[#list + 1] = { "Finished", FINISHED }
    for _, item in ipairs(list) do item[3] = currentKey end
    return list
end

local function EveryBar()
    local list = {}
    for i, def in ipairs(NCB.UNITS) do
        list[i] = { def.label .. (NCB.Config(def.key).enabled and "" or "  (off)"), CASTING, def.key }
    end
    return list
end

-- Draws them down the panel, at their real size unless they are too wide or too tall
-- for it. Returns the smallest share of the real size it had to use. The ones left over
-- from a longer list are put away.
local function DrawBars(list, bottom)
    local y, shrunk, full = 62, 1, false
    for i, item in ipairs(list) do
        local s = samples[i]
        if not s then
            s = { bar = NCB.Bars:CreateSample(window.side), label = Kit.Text(window.side, "", 10.5, Kit.C.sub) }
            samples[i] = s
        end
        local real = NCB.Config(item[3])
        NCB.Bars:DrawSample(s.bar, item[3], item[2])
        local left, right, below = NCB.Bars:SampleReach(s.bar)
        local scale = math.min(real.scale, ROOM / (real.width + left + right), 64 / real.height)
        local tall = (real.height + below) * scale
        full = full or y + 16 + tall > bottom
        s.bar:SetShown(not full)
        s.label:SetShown(not full)
        if not full then
            shrunk = math.min(shrunk, scale / real.scale)
            s.label:SetText(item[1])
            s.label:SetPoint("TOPLEFT", PAD, -y)
            s.bar:SetScale(scale)
            s.bar:ClearAllPoints()
            s.bar:SetPoint("TOPLEFT", window.side, "TOPLEFT", PAD / scale + left, -(y + 17) / scale)
            y = y + 17 + tall + 9
        end
    end
    for i = #list + 1, #samples do
        samples[i].bar:Hide()
        samples[i].label:Hide()
    end
    return shrunk
end

-- Attached, it is shown where it really is: under the player bar, at that bar's scale.
local UNDER_PLAYER = { { "Under the player bar", CASTING, "player" } }

local function DrawGCD()
    gcdSample = gcdSample or NCB.GCD:CreateSample(window.side)
    local width, scale = NCB.GCD:DrawSample(gcdSample)
    gcdSample:ClearAllPoints()
    if attached() then
        local shrunk = DrawBars(UNDER_PLAYER, HEIGHT)
        gcdSample:SetScale(samples[1].bar:GetScale())
        gcdSample:SetPoint("TOP", samples[1].bar, "BOTTOM", 0, -gcfg().gap)
        return shrunk
    end
    DrawBars({}, 0)
    local fit = math.min(scale, ROOM / (width + 2))
    gcdSample:SetScale(fit)
    gcdSample:SetPoint("TOPLEFT", window.side, "TOPLEFT", (PAD + 1) / fit, -74 / fit)
    return fit / scale
end

local function DrawMessage()
    DrawBars({}, 0)
    local wide
    messageSample, wide = NCB.Interrupts:DrawSample(window.side, messageSample)
    local fit = math.min(1, ROOM / math.max(wide, 1))
    messageSample:SetScale(fit)
    messageSample:ClearAllPoints()
    messageSample:SetPoint("TOP", window.side, "TOP", 0, -78 / fit)
    messageSample:SetAlpha(OnScreen() and 1 or 0.35)
    return fit
end

local function DrawSide()
    local def = NCB.UnitByKey(currentKey)
    local gcd, message = currentKey == "gcd", currentKey == "interrupts"
    if gcdSample then gcdSample:SetShown(gcd) end
    if messageSample then messageSample:SetShown(message) end
    for _, b in ipairs(side.buttons) do b:SetShown(def ~= nil) end

    local shrunk, off = 1, nil
    side.title:SetText("Live preview")
    if def then
        -- In numbers, not from the panel's own height, which reads 0 until it is laid out.
        shrunk = DrawBars(StatesToShow(), HEIGHT - window.viewTop - 18 - 88)
        if not cfg().enabled then off = "This bar is switched off." end
        side.demo:SetGrey(not (NCB.db.enabled and cfg().enabled and NCB.db.locked))
    elseif gcd then
        shrunk = DrawGCD()
        if not gcfg().enabled then off = "This bar is switched off." end
    elseif message then
        shrunk = DrawMessage()
        if not OnScreen() then off = "Not shown on screen now. It would look like this." end
    else
        side.title:SetText("Your bars")
        shrunk = DrawBars(EveryBar(), HEIGHT - 74 - 18 - 14)
    end
    if not (message or NCB.db.enabled) then 
        off = currentKey == "general" and "All cast bars are switched off." or "All cast bars are switched off, under General."
    end

    side.hint:SetTextColor(unpack(off and not message and C.gold or Kit.C.sub))
    side.hint:SetText(off or shrunk < 0.995 and ("Shown at " .. math.floor(shrunk * 100 + 0.5) .. "% to fit.")
        or "The same size as on screen.")
end

local function BuildSide()
    local panel = window.side
    side.title = Kit.Text(panel, "", 12.5)
    side.title:SetPoint("TOPLEFT", PAD, -14)
    side.hint = Kit.Text(panel, "", 11, Kit.C.sub)
    side.hint:SetPoint("TOPLEFT", side.title, "BOTTOMLEFT", 0, -5)

    local half = (ROOM - 8) / 2
    side.demo = Kit.Button(panel, "Demo cast", half, 28, function() NCB.Bars:TestOne(currentKey) end)
    side.demo:SetIcon("play", 11)
    side.demo:SetPoint("BOTTOMLEFT", PAD, PAD)
    side.demo.tip = "Plays one on the real bar. Move this window aside if it is in the way."
    local reset = Kit.Button(panel, "Reset this bar", half, 28, function()
        NCB.ResetBar(currentKey)
        NCB.Print(currentKey .. " bar reset to defaults.")
        NCB.RefreshOptions()
    end, "danger")
    reset:SetPoint("BOTTOMRIGHT", -PAD, PAD)
    reset.tip = "Its look, size and position."
    local copy = Kit.Button(panel, "Copy this look to every bar", ROOM, 28, function()
        NCB.CopyLook(currentKey)
        NCB.Print("every bar now uses the " .. currentKey .. " bar's look.")
        NCB.RefreshOptions()
    end)
    copy:SetIcon("copy", 12)
    copy:SetPoint("BOTTOMLEFT", PAD, PAD + 36)
    copy.tip = "Texture, icon, text and colours. Sizes and positions stay."
    side.buttons = { side.demo, reset, copy }
end

--------------------------------------------------------------------------------
-- The list down the left
--------------------------------------------------------------------------------
local GLYPHS = { player = "user", target = "target", focus = "eye", pet = "users", boss = "layers" }
local SUBTITLES = {
    player     = "Your own casts.",
    target     = "What your target is casting.",
    focus      = "What your focus is casting.",
    pet        = "What your pet is casting.",
    boss       = "Up to five bosses in a stack, all sharing these settings.",
    gcd        = "A slim bar that shows when your next ability can go out.",
    interrupts = "What happens when you stop a cast, and which spell does it.",
    general    = "Profiles, hiding, and what goes for every bar.",
}
local railRows = {}
local tab = "look"

local function HasTabs(key) return key == "gcd" or NCB.UnitByKey(key) ~= nil end
local function GroupOf(key) return NCB.UnitByKey(key) and "bar" or key end

-- The kit puts every page in one strip. A bar and the global cooldown each have four of
-- their own, and the other two pages have none, so only the group in view is laid out.
local function ArrangeTabs()
    local group, x = GroupOf(currentKey), 0
    for i, nav in ipairs(window.nav) do
        local mine = window.pages[i].key:match("^(%a+):") == group
        nav:SetShown(mine)
        if mine then
            nav.x = x
            nav:SetPoint("LEFT", x, 0)
            x = x + nav.w + 18
        end
    end
    window.strip:SetShown(HasTabs(currentKey))
    window.side:SetPoint("TOPRIGHT", -18, HasTabs(currentKey) and -window.viewTop or -74)
end

local function Select(key)
    -- Finish what is being typed while it still belongs to the bar it was typed on.
    local focus = GetCurrentKeyBoardFocus and GetCurrentKeyBoardFocus()
    if focus then focus:ClearFocus() end
    tab = window.at and window.at:match(":(%a+)$") or tab
    -- The marker slides between tabs of one group, and starts afresh in another.
    if GroupOf(key) ~= GroupOf(currentKey) then window._spot = nil end
    currentKey = key
    ArrangeTabs()
    window:Open(HasTabs(key) and GroupOf(key) .. ":" .. tab or key)
end

local function RefreshRail()
    for _, row in ipairs(railRows) do
        local settings = row.settings and row.settings()
        row:Set({
            title = row.name, glyph = row.glyphName, selected = row.key == currentKey,
            on = settings and settings.enabled,
            dim = settings and not (settings.enabled and NCB.db.enabled),
        })
    end
end

local function BuildRail()
    local body = window:RailBody()
    local y = 0
    local function Add(key, name, glyph, settings)
        local row = Kit.ListRow(body, { toggle = settings ~= nil, height = 34 })
        row.key, row.name, row.glyphName, row.settings, row.kitLabel = key, name, glyph, settings, name
        row:SetPoint("TOPLEFT", 0, -y)
        row:SetPoint("TOPRIGHT", 0, -y)
        row.onClick = function() Select(key) end
        row.onToggle = function(_, on)
            settings().enabled = on
            window:Changed()
        end
        railRows[#railRows + 1] = row
        y = y + 37
    end
    for _, def in ipairs(NCB.UNITS) do
        Add(def.key, def.label, GLYPHS[def.key], function() return NCB.Config(def.key) end)
    end
    Add("gcd", "GCD", "clock", gcfg)
    local line = body:CreateTexture(nil, "ARTWORK")
    line:SetPoint("TOPLEFT", 4, -(y + 6))
    line:SetPoint("TOPRIGHT", -4, -(y + 6))
    line:SetHeight(1)
    line:SetColorTexture(1, 1, 1, 0.07)
    y = y + 16
    Add("interrupts", "Interrupts", "bolt")
    Add("general", "General", "tune")
end

--------------------------------------------------------------------------------
-- Window
--------------------------------------------------------------------------------
local function BuildWindow()
    local demoAll
    window = Kit.Window({
        name = "nugsCastBarsOptions", title = "nugsCastBars", version = NCB.version,
        icon = "Interface\\AddOns\\nugsCastBars\\icon",
        width = WIDTH, height = HEIGHT, sideWidth = SIDE_W, railWidth = RAIL_W, tabs = true,
        heading = function()
            local def = NCB.UnitByKey(currentKey)
            local title = def and def.label .. (def.multi and " cast bars" or " cast bar")
                or currentKey == "gcd" and "Global cooldown bar"
                or currentKey == "interrupts" and "Interrupts" or "General"
            return title, SUBTITLES[currentKey]
        end,
        changed = function() NCB.Bars:ApplyAll() end,
        refreshed = function()
            RefreshRail()
            DrawSide()
            demoAll:SetGrey(not (NCB.db.enabled and NCB.db.locked))
        end,
    })

    BuildBarLook()
    BuildBarColours()
    BuildBarText()
    BuildBarPlace()
    BuildGCDLook()
    BuildGCDColours()
    BuildGCDText()
    BuildGCDPlace()
    BuildInterruptsPage()
    BuildGeneralPage()
    -- These two have no tabs above them, so they start where the tabs would be.
    for _, key in ipairs({ "interrupts", "general" }) do
        window.pages[key].frame:SetPoint("TOPLEFT", RAIL_W + 18, -74)
    end
    BuildSide()

    window:Signature("/ncast")
    demoAll = window:FootButton("Demo every bar", "play", function() NCB.Bars:TestAll() end)
    window:FootButton(LockLabel, LockIcon, ToggleLock)
    BuildRail()

    Select("player")
end

function NCB.RefreshOptions()
    if window and NCB.db then window:Refresh() end
end

--------------------------------------------------------------------------------
-- Move bar
--
-- The things being placed are usually under the settings window, so unlocking hides it and
-- puts up a small bar instead, and locking brings it back where it was.
--------------------------------------------------------------------------------
local moveBar

-- Whether the settings window was open when things were unlocked, so locking can put
-- it back only if it was there to begin with. Unlocking from the slash command with
-- nothing open should not conjure a window on lock.
local windowWasOpen = false

function NCB.OnLockChanged(locked)
    if not locked then
        if window and window:IsShown() then
            windowWasOpen = true
            window:Hide()
        end
        moveBar = moveBar or Kit.MoveBar({
            name = "nugsCastBarsMoveBar", title = "Placing your cast bars",
            hint = "Drag each bar to where you want it.",
            lock = "Lock bars", onLock = function() NCB.Bars:ToggleLock(true) end,
            buttons = { { label = "Demo cast", icon = "play", func = function() NCB.Bars:TestAll() end } },
        })
        moveBar:Show()
    else
        if moveBar then moveBar:Hide() end
        if windowWasOpen then
            windowWasOpen = false
            if window then window:Show() end
        end
    end
end

-- Builds the window once and hooks it once. The two hooks keep it and the move bar
-- consistent whichever one the player acts on: opening settings while unlocked should not
-- leave two lock buttons on screen, and closing them while unlocked should put the bar
-- back rather than leave no way out.
local function EnsureWindow()
    if window then return end
    BuildWindow()
    window:HookScript("OnShow", function()
        if moveBar then moveBar:Hide() end
    end)
    window:HookScript("OnHide", function()
        if not NCB.db.locked then NCB.OnLockChanged(false) end
    end)
end

--------------------------------------------------------------------------------
-- Combat
--
-- The settings window closes and the bars lock the moment a fight starts. Not because
-- anything here would be blocked: both states put FAKE casts on screen, and sample data
-- during a real pull cannot be told apart from the real thing.
--
-- Nothing reopens when combat drops. A window appearing by itself while you are
-- looting is worse than pressing a button.
--------------------------------------------------------------------------------
local combatWatch = CreateFrame("Frame")
combatWatch:RegisterEvent("PLAYER_REGEN_DISABLED")
combatWatch:SetScript("OnEvent", function()
    if NCB.db and not NCB.db.locked then
        -- SetLocked and OnLockChanged directly rather than ToggleLock: ToggleLock
        -- prints, and a line of chat on every pull is noise.
        --
        -- Clearing windowWasOpen FIRST is the part that matters. OnLockChanged puts
        -- the settings window back when it was open before the unlock, and doing that
        -- as a fight starts is precisely the wrong moment.
        windowWasOpen = false
        NCB.Bars:SetLocked(true)
        NCB.OnLockChanged(true)
    end
    if window and window:IsShown() then window:Hide() end
    Kit.Menu.Close()
end)

function NCB.ToggleOptions()
    EnsureWindow()
    if window:IsShown() then
        window:Hide()
    else
        window:Show()
        window:Raise()
    end
end

function NCB.InitOptions()
    Kit.GameSettings("nugsCastBars", "Cast bars for you, your target, your focus, your pet and bosses.", "/ncast",
        function()
            EnsureWindow()
            window:Show()
            window:Raise()
        end)
end
