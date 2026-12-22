--------------------------------------------------------------------------------
-- nugsCastBars
-- Copyright (c) 2026 nugs. All Rights Reserved.
-- Unauthorized copying, distribution, or modification is prohibited. See LICENSE.
--------------------------------------------------------------------------------
-- nugsCastBars  -  Options.lua
-- One movable settings window in the same flat dark skin as RaidReady and
-- nugsCooldownPulse: a tab per bar across the top, two columns of settings below,
-- and the same controls for every bar so nothing is buried on one tab only.
--
-- Widgets are hand-rolled rather than built on Blizzard templates, which get
-- renamed between expansions.
--------------------------------------------------------------------------------
local ADDON_NAME, NCB = ...

--------------------------------------------------------------------------------
-- Theme
--------------------------------------------------------------------------------
local C = {
    bg     = { 0.07, 0.07, 0.07, 0.96 },
    header = { 0.10, 0.10, 0.10, 1.00 },
    panel  = { 0.10, 0.10, 0.10, 0.90 },
    input  = { 0.14, 0.14, 0.14, 1.00 },
    btn    = { 0.16, 0.16, 0.16, 1.00 },
    btnHi  = { 0.24, 0.24, 0.24, 1.00 },
    accent = { 0.35, 0.72, 1.00, 1.00 },
    rowB   = { 1, 1, 1, 0.055 },
    text   = { 0.82, 0.82, 0.82 },
    faint  = { 0.50, 0.50, 0.50 },
    gold   = { 1.00, 0.84, 0.42 },
}

local ADDON_ICON = "Interface\\AddOns\\nugsCastBars\\icon"

-- The two columns have to fit inside the window minus the panel inset, the scroll
-- inset and the scroll indicator, or the right column runs off under the edge.
local WIDTH, HEIGHT = 812, 640
local CONTENT_W = WIDTH - 46
local COL_GAP   = 22
local COL_W     = math.floor((CONTENT_W - COL_GAP) / 2)
local ROW_H    = 22

local window, tabStrip, barPanel, generalPanel, barContent, generalContent
local gcdPanel, gcdScroll, gcdContent, gcdCol
local barWidgets, generalWidgets, gcdWidgets = {}, {}, {}
local BuildGCDPanel   -- defined below, called from BuildWindow
local sink = barWidgets            -- where newly built widgets register themselves
local currentKey = "player"
local RelayoutAll                  -- forward declaration

-- SetPropagateKeyboardInput is protected during combat, and a blocked call is not a
-- Lua error: pcall does not contain it, it raises ADDON_ACTION_BLOCKED and taints the
-- addon for the rest of the session. So it is never called inside a lockdown, and the
-- next key pressed after combat ends restores propagation on its own.
local function SafePropagate(frame, value)
    if InCombatLockdown() then return end
    frame:SetPropagateKeyboardInput(value)
end

local function cfg() return NCB.Config(currentKey) end
local function isBoss()   return currentKey == "boss"   end
local function isPlayer() return currentKey == "player" end
-- The bars that show somebody else's cast, and so are the only ones where "can I
-- kick this" is a question worth colouring.
local function isEnemyBar()
    return currentKey == "target" or currentKey == "focus" or currentKey == "boss"
end

--------------------------------------------------------------------------------
-- Widget helpers
--------------------------------------------------------------------------------
local function Backdrop(frame, color, borderAlpha)
    local bg = frame:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(unpack(color))
    frame.bgTex = bg
    if borderAlpha then
        for _, p in ipairs({ { "TOPLEFT", "TOPRIGHT" }, { "BOTTOMLEFT", "BOTTOMRIGHT" } }) do
            local t = frame:CreateTexture(nil, "BORDER")
            t:SetPoint(p[1]); t:SetPoint(p[2]); t:SetHeight(1)
            t:SetColorTexture(0, 0, 0, borderAlpha)
        end
        for _, p in ipairs({ { "TOPLEFT", "BOTTOMLEFT" }, { "TOPRIGHT", "BOTTOMRIGHT" } }) do
            local t = frame:CreateTexture(nil, "BORDER")
            t:SetPoint(p[1]); t:SetPoint(p[2]); t:SetWidth(1)
            t:SetColorTexture(0, 0, 0, borderAlpha)
        end
    end
    return bg
end

local function Panel(parent, color)
    local f = CreateFrame("Frame", nil, parent)
    Backdrop(f, color or C.panel, 1)
    return f
end

local function Label(parent, text, template, color)
    local fs = parent:CreateFontString(nil, "OVERLAY", template or "GameFontNormalSmall")
    fs:SetText(text)
    fs:SetJustifyH("LEFT")
    fs:SetTextColor(unpack(color or C.text))
    return fs
end

local function SectionHeader(parent, text)
    local fs = parent:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    fs:SetText(text)
    fs:SetJustifyH("LEFT")
    fs:SetTextColor(unpack(C.accent))
    return fs
end

-- One white triangle, pointed whichever way is asked for.
--
-- Our own art rather than Blizzard's: UI-SortArrow is a whole arrow with a tail, which
-- is not what a marker on a small button should look like, and stock texture paths are
-- the thing that gets renamed between expansions.
--
-- Rotated by texture coordinates rather than shipping four files. The eight-argument
-- form of SetTexCoord rotates the quad; the four-argument form can only flip it, which
-- is why left and right cannot be done by mirroring an up arrow.
--
-- The two horizontal entries look backwards and are not: rotating the COORDINATES
-- clockwise rotates the drawn IMAGE counter-clockwise. Trace the apex rather than
-- reasoning about the rotation - the reasoning is what got them swapped the first time.
local ARROW_TEX = "Interface\\AddOns\\nugsCastBars\\arrow"
local ARROW_COORDS = {
    up    = { 0, 0, 0, 1, 1, 0, 1, 1 },
    down  = { 1, 1, 1, 0, 0, 1, 0, 0 },
    left  = { 1, 0, 0, 0, 1, 1, 0, 1 },
    right = { 0, 1, 1, 1, 0, 0, 1, 0 },
}

local function Arrow(owner, facing, point, x)
    local a = owner:CreateTexture(nil, "OVERLAY")
    a:SetTexture(ARROW_TEX)
    a:SetTexCoord(unpack(ARROW_COORDS[facing]))
    a:SetVertexColor(1, 1, 1)
    a:SetSize(8, 8)
    a:SetPoint(point, x, 0)
    a:SetAlpha(0.8)
    return a
end

local function Button(parent, text, w, h, onClick)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(w, h)
    Backdrop(b, C.btn, 1)
    b.text = b:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    b.text:SetPoint("CENTER")
    b.text:SetText(text)
    b.text:SetTextColor(unpack(C.text))
    b:SetScript("OnEnter", function(self)
        if self:IsEnabled() then self.bgTex:SetColorTexture(unpack(C.btnHi)) end
    end)
    b:SetScript("OnLeave", function(self) self.bgTex:SetColorTexture(unpack(C.btn)) end)
    b:SetScript("OnClick", onClick)
    b.SetLabel = function(self, t) self.text:SetText(t) end
    -- Keeps its frame but drops to the faint colour and stops responding, so a
    -- control that is not in play right now says so instead of lying. Matches the
    -- helper of the same name in nugsCooldownPulse.
    b.SetGrey = function(self, grey)
        self.text:SetTextColor(unpack(grey and C.faint or C.text))
        if grey then self:Disable() else self:Enable() end
    end

    -- Marks this button as one that CYCLES: an arrow each side, because the next value
    -- is one click away and there is no list to open.
    --
    -- The pair is the point. A dropdown and a cycler are the same rectangle with the
    -- same text in it, and the only way to know which you were looking at was to click
    -- it. One chevron down means "a list appears"; arrows both sides mean "this steps".
    --
    -- Only ever put on a control that really behaves that way - one wearing the wrong
    -- marker is worse than one wearing none, because the marker becomes the thing
    -- misleading you.
    b.MarkAsCycle = function(self)
        if self.leftArrow then return self end
        self.leftArrow  = Arrow(self, "left",  "LEFT",   5)
        self.rightArrow = Arrow(self, "right", "RIGHT", -5)
        if self.text then
            self.text:ClearAllPoints()
            self.text:SetPoint("LEFT", 16, 0)
            self.text:SetPoint("RIGHT", -16, 0)
        end
        return self
    end

    b.MarkAsDropdown = function(self)
        if self.arrow then return self end
        self.arrow = Arrow(self, "down", "RIGHT", -6)
        if self.text then
            self.text:ClearAllPoints()
            self.text:SetPoint("LEFT", 6, 0)
            self.text:SetPoint("RIGHT", -18, 0)
            self.text:SetJustifyH("LEFT")
        end
        return self
    end
    return b
end

-- Deliberately built to match RaidReady's header so the suite reads as one thing:
-- a 30px bar with a storm-blue underline, the addon icon on the left, a gold title
-- with a blue tail, and a small flat close button.

local function HeaderBar(f, titleText, tailText)
    local header = CreateFrame("Frame", nil, f)
    Backdrop(header, C.header, 1)
    header:SetPoint("TOPLEFT", 1, -1)
    header:SetPoint("TOPRIGHT", -1, -1)
    header:SetHeight(30)
    header:EnableMouse(true)
    header:RegisterForDrag("LeftButton")

    -- Dragging, and the guarantee that a move ends: from the shared nugsMove.lua,
    -- which asserts that a frame nobody is holding is not moving rather than closing
    -- one more route by which a move could be left running. Read the note at the top
    -- of that file before changing anything here.
    NCB.InstallMove(f, { label = "the settings window", handle = header, body = true })

    local accent = header:CreateTexture(nil, "OVERLAY")
    accent:SetPoint("BOTTOMLEFT", 0, 0)
    accent:SetPoint("BOTTOMRIGHT", 0, 0)
    accent:SetHeight(3)
    accent:SetColorTexture(unpack(C.accent))

    local icon = header:CreateTexture(nil, "OVERLAY")
    icon:SetSize(18, 18)
    icon:SetPoint("LEFT", 10, 0)
    icon:SetTexture(ADDON_ICON)

    local title = header:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    title:SetPoint("LEFT", icon, "RIGHT", 8, 0)
    title:SetText(titleText .. (tailText and (" |cff8cd2ff" .. tailText .. "|r") or ""))
    title:SetTextColor(unpack(C.gold))

    local close = Button(header, "x", 22, 18, function() f:Hide() end)
    close:SetPoint("RIGHT", -6, 0)

    -- Shown only when nugsSuite is absent. _G.nugsSuite is the suite's own handle,
    -- so this also reads correctly when it is installed but switched off - a
    -- disabled suite is no more use than a missing one.
    --
    -- A note, never a warning, and never a dependency: this addon works perfectly
    -- well on its own and the suite is only worth having once you run more than one.
    if not _G.nugsSuite then
        local suite = header:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
        suite:SetPoint("RIGHT", close, "LEFT", -10, 0)
        suite:SetText("Part of the |cff8cd2ffnugs suite|r")
        suite:SetTextColor(unpack(C.faint))
    end

    return header
end

-- Checkbox: a small square that fills with the accent colour when on.
local function Check(parent, text, getter, setter, tooltip)
    local b = CreateFrame("Button", nil, parent)
    b:SetHeight(ROW_H)

    local box = CreateFrame("Frame", nil, b)
    box:SetSize(14, 14)
    box:SetPoint("LEFT", 0, 0)
    Backdrop(box, C.input, 1)

    local fill = box:CreateTexture(nil, "ARTWORK")
    fill:SetPoint("TOPLEFT", 3, -3)
    fill:SetPoint("BOTTOMRIGHT", -3, 3)
    fill:SetColorTexture(unpack(C.accent))

    local fs = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    fs:SetPoint("LEFT", box, "RIGHT", 6, 0)
    fs:SetPoint("RIGHT", b, "RIGHT", -4, 0)
    fs:SetJustifyH("LEFT")
    fs:SetText(text)
    fs:SetTextColor(unpack(C.text))

    b:SetScript("OnClick", function()
        setter(not getter())
        NCB.Bars:ApplyAll()
        NCB.RefreshOptions()
    end)
    b:SetScript("OnEnter", function(self)
        fs:SetTextColor(1, 1, 1)
        if tooltip then
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:AddLine(text)
            GameTooltip:AddLine(tooltip, 0.8, 0.8, 0.8, true)
            GameTooltip:Show()
        end
    end)
    b:SetScript("OnLeave", function()
        fs:SetTextColor(unpack(C.text))
        GameTooltip:Hide()
    end)

    b.Refresh = function() fill:SetShown(getter() and true or false) end
    sink[#sink + 1] = b
    return b
end

-- Slider: title on the left, live value on the right, bar underneath.
local sliderIndex = 0
local function Slider(parent, title, minV, maxV, step, getter, setter, fmt)
    sliderIndex = sliderIndex + 1
    local name = "nugsCastBarsSlider" .. sliderIndex

    local holder = CreateFrame("Frame", nil, parent)
    holder:SetHeight(40)

    local titleFS = Label(holder, title, "GameFontNormalSmall")
    titleFS:SetPoint("TOPLEFT", 0, 0)

    -- Typeable rather than a read-only label: dragging is for finding a value,
    -- typing is for repeating one you already know. Both drive the same setter.
    --
    -- Commits on Enter AND on losing focus, so clicking away is not a silent
    -- discard. Anything that is not a number puts the live value back rather than
    -- becoming zero, and the result is clamped to the slider's own range so a stray
    -- extra digit cannot push a setting somewhere the slider could never reach.
    local valueBox = CreateFrame("EditBox", nil, holder)
    valueBox:SetPoint("TOPRIGHT", 0, 2)
    valueBox:SetSize(56, 18)
    valueBox:SetAutoFocus(false)
    valueBox:SetFontObject("GameFontHighlightSmall")
    valueBox:SetJustifyH("RIGHT")
    valueBox:SetTextInsets(4, 4, 0, 0)
    valueBox:SetTextColor(unpack(C.accent))
    Backdrop(valueBox, C.input, 1)

    local valueFS = {
        SetText = function(_, text)
            if not valueBox:HasFocus() then
                valueBox:SetText(text)
                valueBox:SetCursorPosition(0)
            end
        end,
    }

    local function CommitTyped(text)
        -- The box shows its unit ("26 px"), so a number typed in front of one counts.
        local n = tonumber(text) or tonumber(text:match("^%s*(-?%d*%.?%d+)"))
        -- Do nothing when the text already matches the live value. Losing focus fires
        -- this too, so clicking straight onto the slider would otherwise re-apply
        -- whatever was in the box over the value you just clicked - which reads as
        -- the slider jumping out from under you.
        if text == string.format(fmt or "%.2f", getter() or 0) then n = nil end
        if n and math.abs(n - (getter() or 0)) < 1e-6 then n = nil end
        if n then
            if n < minV then n = minV elseif n > maxV then n = maxV end
            n = tonumber(string.format("%.4f", math.floor(n / step + 0.5) * step))
            setter(n)
            NCB.Bars:ApplyAll()
        end
        local v = getter()
        valueBox:SetText(string.format(fmt or "%.2f", v))
        valueBox:SetCursorPosition(0)
        if holder.Refresh then holder.Refresh() end
    end

    valueBox:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
    valueBox:SetScript("OnEscapePressed", function(self)
        self:SetText(string.format(fmt or "%.2f", getter()))
        self:ClearFocus()
    end)
    valueBox:SetScript("OnEditFocusLost", function(self) CommitTyped(self:GetText()) end)

    local sl
    local ok = pcall(function()
        sl = CreateFrame("Slider", name, holder, "OptionsSliderTemplate")
    end)
    if not ok or not sl then
        -- Template missing on this client: fall back to a bare slider we skin ourselves.
        sl = CreateFrame("Slider", name, holder)
        sl:SetOrientation("HORIZONTAL")
        local track = sl:CreateTexture(nil, "BACKGROUND")
        track:SetPoint("LEFT"); track:SetPoint("RIGHT")
        track:SetHeight(4)
        track:SetColorTexture(0.25, 0.25, 0.25, 1)
        sl:SetThumbTexture("Interface\\Buttons\\UI-SliderBar-Button-Horizontal")
    end
    sl:SetPoint("TOPLEFT", 2, -18)
    sl:SetPoint("TOPRIGHT", -2, -18)
    sl:SetHeight(16)
    sl:SetMinMaxValues(minV, maxV)
    sl:SetValueStep(step)
    if sl.SetObeyStepOnDrag then sl:SetObeyStepOnDrag(true) end

    -- The template ships Low/High/Text labels we do not want.
    for _, suffix in ipairs({ "Low", "High", "Text" }) do
        local fs = sl[suffix] or _G[name .. suffix]
        if fs and fs.SetText then fs:SetText("") end
    end

    local applying = false
    sl:SetScript("OnValueChanged", function(self, value)
        if applying then return end
        -- SetValueStep does not round for us on every path, and the leftover float
        -- noise would end up in saved variables.
        value = tonumber(string.format("%.4f", math.floor(value / step + 0.5) * step))
        setter(value)
        valueFS:SetText(string.format(fmt or "%.2f", value))
        NCB.Bars:ApplyAll()
    end)

    holder.Refresh = function()
        applying = true
        local v = getter()
        sl:SetValue(v)
        valueFS:SetText(string.format(fmt or "%.2f", v))
        applying = false
    end
    sink[#sink + 1] = holder
    return holder
end

-- Cycling choice button. A dropdown would be the obvious widget, but Blizzard has
-- renamed that one twice in two expansions, and with three or four options a
-- click-to-cycle button is fewer motions anyway.
local function Choice(parent, prefix, options, getter, setter)
    local holder = CreateFrame("Frame", nil, parent)
    holder:SetHeight(ROW_H)

    local function keyOf(o) return type(o) == "table" and o.key or o end
    local function labelOf(o) return type(o) == "table" and o.label or o end

    local btn
    btn = Button(holder, "", 100, ROW_H, function()
        local index = 1
        for i, o in ipairs(options) do
            if keyOf(o) == getter() then index = i break end
        end
        setter(keyOf(options[(index % #options) + 1]))
        NCB.Bars:ApplyAll()
        NCB.RefreshOptions()
    end)
    btn:MarkAsCycle()
    btn:SetPoint("LEFT", 0, 0)
    btn:SetPoint("RIGHT", 0, 0)

    holder.Refresh = function()
        local text = tostring(getter())
        for _, o in ipairs(options) do
            if keyOf(o) == getter() then text = labelOf(o) end
        end
        btn:SetLabel(prefix .. ": " .. text)
    end
    sink[#sink + 1] = holder
    return holder
end

-- Colour swatch. Opens the game's own picker, which knows how to be a colour
-- picker better than anything hand-rolled would.
local function ShowColorPicker(r, g, b, a, hasAlpha, apply)
    local function currentAlpha()
        if ColorPickerFrame.GetColorAlpha then
            local ok, v = pcall(ColorPickerFrame.GetColorAlpha, ColorPickerFrame)
            if ok and type(v) == "number" then return v end
        end
        if _G.OpacitySliderFrame then return 1 - _G.OpacitySliderFrame:GetValue() end
        return a or 1
    end
    local function onChange()
        local nr, ng, nb = ColorPickerFrame:GetColorRGB()
        apply(nr, ng, nb, hasAlpha and currentAlpha() or a)
    end

    local info = {
        r = r, g = g, b = b,
        hasOpacity = hasAlpha,
        opacity    = hasAlpha and (a or 1) or nil,
        swatchFunc = onChange,
        opacityFunc = onChange,
        cancelFunc = function() apply(r, g, b, a) end,
    }

    if ColorPickerFrame.SetupColorPickerAndShow then
        ColorPickerFrame:SetupColorPickerAndShow(info)
    else
        -- Pre-11.x shape, kept so the window is never dead on an older client.
        ColorPickerFrame.func        = info.swatchFunc
        ColorPickerFrame.opacityFunc = info.opacityFunc
        ColorPickerFrame.cancelFunc  = info.cancelFunc
        ColorPickerFrame.hasOpacity  = hasAlpha
        ColorPickerFrame.opacity     = hasAlpha and (1 - (a or 1)) or nil
        ColorPickerFrame:SetColorRGB(r, g, b)
        ColorPickerFrame:Hide()
        ColorPickerFrame:Show()
    end
end

local function Swatch(parent, text, getter, hasAlpha)
    local b = CreateFrame("Button", nil, parent)
    b:SetHeight(ROW_H)

    local well = CreateFrame("Frame", nil, b)
    well:SetSize(30, 14)
    well:SetPoint("LEFT", 0, 0)
    Backdrop(well, { 0, 0, 0, 1 }, 1)

    local fill = well:CreateTexture(nil, "ARTWORK")
    fill:SetPoint("TOPLEFT", 1, -1)
    fill:SetPoint("BOTTOMRIGHT", -1, 1)

    local fs = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    fs:SetPoint("LEFT", well, "RIGHT", 8, 0)
    fs:SetText(text)
    fs:SetTextColor(unpack(C.text))

    b:SetScript("OnClick", function()
        -- The colour this swatch stood for when it was clicked. The picker stays open
        -- while you change tabs, and asking again would recolour the other bar.
        local color = getter()
        ShowColorPicker(color[1], color[2], color[3], color[4] or 1, hasAlpha,
            function(r, g, b2, a)
                color[1], color[2], color[3] = r, g, b2
                if hasAlpha then color[4] = a end
                NCB.Bars:ApplyAll()
                NCB.RefreshOptions()
            end)
    end)
    b:SetScript("OnEnter", function() fs:SetTextColor(1, 1, 1) end)
    b:SetScript("OnLeave", function() fs:SetTextColor(unpack(C.text)) end)

    b.Refresh = function()
        local c = getter()
        fill:SetColorTexture(c[1], c[2], c[3], hasAlpha and (c[4] or 1) or 1)
    end
    sink[#sink + 1] = b
    return b
end

-- Single-line text field. It re-reads the saved value when the window refreshes,
-- but never while it has focus: overwriting what someone is halfway through typing
-- is maddening.
local function EditBox(parent, getter, setter, placeholder)
    local holder = CreateFrame("Frame", nil, parent)
    holder:SetHeight(24)

    local eb = CreateFrame("EditBox", nil, holder)
    eb:SetPoint("TOPLEFT", 0, 0)
    eb:SetPoint("TOPRIGHT", 0, 0)
    eb:SetHeight(22)
    eb:SetAutoFocus(false)
    eb:SetFontObject("GameFontHighlightSmall")
    eb:SetTextInsets(6, 6, 0, 0)
    Backdrop(eb, C.input, 1)

    local ghost = Label(eb, placeholder or "", "GameFontDisableSmall", C.faint)
    ghost:SetPoint("LEFT", 8, 0)

    -- ClearFocus fires OnEditFocusLost, which would re-enter commit; the guard
    -- stops the setter running twice for one edit.
    local committing = false
    local function commit(self)
        if committing then return end
        committing = true
        setter(self:GetText() or "")
        self:ClearFocus()
        committing = false
        NCB.RefreshOptions()
    end

    eb:SetScript("OnEnterPressed", commit)
    eb:SetScript("OnEditFocusLost", commit)
    eb:SetScript("OnEscapePressed", function(self)
        -- Put back first: losing focus saves whatever is in the box.
        self:SetText(getter() or "")
        self:ClearFocus()
        NCB.RefreshOptions()
    end)
    eb:SetScript("OnTextChanged", function(self)
        ghost:SetShown((self:GetText() or "") == "")
    end)

    holder.Refresh = function()
        if eb:HasFocus() then return end
        eb:SetText(getter() or "")
        ghost:SetShown((eb:GetText() or "") == "")
    end
    -- Exposed so a caller can read what is typed RIGHT NOW. The setter only fires on
    -- Enter or focus loss, and clicking a button does not reliably take focus off an
    -- edit box - so a Save button that read the setter's value could act on the
    -- previous name rather than the one on screen.
    holder.editBox = eb
    sink[#sink + 1] = holder
    return holder
end

-- Shared behaviour for every floating list and panel: closes when you click away
-- from it, closes on Escape, and never outlives the window it belongs to.
--
-- `closeOnOutside` is false for panels that hold typed input. Dismissing a form on a
-- stray click loses whatever was in it, which is worse than an extra click on Close.
--
-- There is no "clicked anywhere" event, so the outside click is caught by a full
-- screen button underneath the popup, shown and hidden with it. It swallows the click
-- that dismisses - first click closes, second one acts - which is how every dropdown
-- in the game behaves, Blizzard's included.
-- Listen for Escape, but never at the price of the keyboard. A frame that listens
-- without passing keys on swallows all of them, and passing them on cannot be switched
-- on in combat - so one first built mid-fight stays deaf until it is next opened.
local function ListenForKeys(frame)
    local function listen()
        if frame.nugsListening or InCombatLockdown() then return end
        frame.nugsListening = true
        frame:SetPropagateKeyboardInput(true)
        frame:EnableKeyboard(true)
    end
    frame:EnableKeyboard(false)
    frame:HookScript("OnShow", listen)
    listen()
end

local function AttachPopupBehaviour(popup, closeOnOutside)
    local catcher
    if closeOnOutside then
        catcher = CreateFrame("Button", nil, UIParent)
        catcher:SetAllPoints(UIParent)
        catcher:RegisterForClicks("AnyUp")
        catcher:Hide()
        catcher:SetScript("OnClick", function() popup:Hide() end)
    end

    -- Escape closes the list rather than the window behind it. Propagation is left on
    -- for every other key, so this never swallows movement or typing; it is turned off
    -- only for the Escape that is actually being handled, which is what stops the same
    -- press also reaching CloseSpecialWindows and shutting the window.
    ListenForKeys(popup)
    popup:SetScript("OnKeyDown", function(self, key)
        if key == "ESCAPE" and not InCombatLockdown() then
            SafePropagate(self, false)
            self:Hide()
        else
            SafePropagate(self, true)
        end
    end)

    -- The anchor is read back from the popup's own SetPoint rather than passed in, so
    -- this works for every caller without any of them having to remember to say who
    -- owns them. IsVisible is false when any ancestor is hidden, which is exactly the
    -- case being watched for.
    local function WatchOwner(self)
        if self.owner and not self.owner:IsVisible() then self:Hide() end
    end

    popup:HookScript("OnShow", function(self)
        local _, relativeTo = self:GetPoint(1)
        self.owner = relativeTo
        self:SetScript("OnUpdate", WatchOwner)
        if catcher then
            catcher:SetFrameStrata(self:GetFrameStrata())
            catcher:SetFrameLevel(110)
            self:SetFrameLevel(120)
            catcher:Show()
        end
    end)
    popup:HookScript("OnHide", function(self)
        self:SetScript("OnUpdate", nil)
        SafePropagate(self, true)
        if catcher then catcher:Hide() end
    end)
    -- Frames are born shown, so without this the first opening is not a change and
    -- nothing above runs for it.
    popup:Hide()
    return popup
end

local function ScrollArea(parent)
    local scroll = CreateFrame("ScrollFrame", nil, parent)
    local content = CreateFrame("Frame", nil, scroll)
    content:SetSize(1, 1)
    scroll:SetScrollChild(content)
    scroll.content = content

    -- Frames, not textures. The bar used to be two textures, and a texture cannot
    -- take mouse input - so it showed you where you were and gave you no way to act
    -- on it. On a long list that left the wheel as the only option.
    --
    -- BAR_W is the grab area and is wider than the 3px line you can see: a 3px
    -- target is not something anybody can reliably hit. It overlaps the right edge of
    -- the rows underneath, which is why it is hidden outright when everything fits -
    -- an invisible strip that eats row clicks would be worse than no bar at all.
    local BAR_W = 9

    local bar = CreateFrame("Frame", nil, scroll)
    bar:SetPoint("TOPRIGHT", 0, 0)
    bar:SetPoint("BOTTOMRIGHT", 0, 0)
    bar:SetWidth(BAR_W)
    bar:EnableMouse(true)

    local track = bar:CreateTexture(nil, "ARTWORK")
    track:SetPoint("TOPRIGHT", 0, 0)
    track:SetPoint("BOTTOMRIGHT", 0, 0)
    track:SetWidth(3)
    track:SetColorTexture(1, 1, 1, 0.05)

    local thumb = CreateFrame("Frame", nil, bar)
    thumb:SetWidth(BAR_W)
    thumb:EnableMouse(true)
    local thumbTex = thumb:CreateTexture(nil, "OVERLAY")
    thumbTex:SetPoint("TOPRIGHT", 0, 0)
    thumbTex:SetPoint("BOTTOMRIGHT", 0, 0)
    thumbTex:SetWidth(3)
    thumbTex:SetColorTexture(unpack(C.accent))

    local function MaxScroll()
        return math.max(0, (content:GetHeight() or 1) - (scroll:GetHeight() or 1))
    end

    local function ScrollTo(value)
        local maxScrol = MaxScroll()
        scroll:SetVerticalScroll(math.max(0, math.min(maxScrol, value)))
        scroll:UpdateBar()
    end

    function scroll:UpdateBar()
        local viewH    = self:GetHeight() or 1
        local totalH   = content:GetHeight() or 1
        local maxScrol = math.max(0, totalH - viewH)
        if self:GetVerticalScroll() > maxScrol then self:SetVerticalScroll(maxScrol) end
        if maxScrol <= 0 then
            bar:Hide()
            return
        end
        bar:Show()
        local frac   = math.min(1, viewH / totalH)
        local thumbH = math.max(20, viewH * frac)
        local travel = viewH - thumbH
        local pos    = (self:GetVerticalScroll() / maxScrol) * travel
        thumb:SetHeight(thumbH)
        thumb:ClearAllPoints()
        thumb:SetPoint("TOPRIGHT", bar, "TOPRIGHT", 0, -pos)
        -- Kept for the drag maths below, which needs the travel distance and cannot
        -- recompute it from a frame mid-drag without fighting its own SetPoint.
        self.thumbTravel = travel
    end

    -- Cursor position comes back in screen pixels at the *root* scale, so it has to
    -- be divided by the frame's effective scale before it can be compared with
    -- anything measured off the frame itself. Skipping that makes dragging track the
    -- cursor at the wrong speed on any UI scale other than 1.
    local function CursorY()
        local _, y = GetCursorPosition()
        return y / (thumb:GetEffectiveScale() or 1)
    end

    local function OnDrag(self)
        local travel = scroll.thumbTravel or 0
        if travel <= 0 then return end
        -- Cursor down is a decreasing y, and scrolling down is an increasing scroll
        -- value, hence grab minus now rather than the other way round.
        local delta = (self.grabY - CursorY()) * (MaxScroll() / travel)
        ScrollTo(self.grabScroll + delta)
    end

    thumb:SetScript("OnMouseDown", function(self)
        self.grabY      = CursorY()
        self.grabScroll = scroll:GetVerticalScroll()
        thumbTex:SetColorTexture(1, 1, 1, 0.9)
        self:SetScript("OnUpdate", OnDrag)
    end)
    -- OnHide as well as OnMouseUp: releasing the button outside the frame does not
    -- always deliver OnMouseUp, and an OnUpdate left running would drag the list
    -- around with the cursor forever.
    local function EndDrag(self)
        self:SetScript("OnUpdate", nil)
        thumbTex:SetColorTexture(unpack(C.accent))
    end
    thumb:SetScript("OnMouseUp", EndDrag)
    thumb:SetScript("OnHide", EndDrag)

    -- Clicking the track pages toward the click rather than jumping to it. A jump
    -- would be a guess at where in the list that pixel means; a page is the same
    -- thing the wheel does, only faster.
    bar:SetScript("OnMouseDown", function(self)
        local viewH = scroll:GetHeight() or 1
        local top   = thumb:GetTop()
        local bot   = thumb:GetBottom()
        local y     = CursorY()
        if top and bot and y <= top and y >= bot then return end   -- on the thumb
        ScrollTo(scroll:GetVerticalScroll() + ((top and y > top) and -viewH or viewH))
    end)

-- If the content frame is still sitting at zero when the scroll frame gets its
    -- real size, give it that size. A frame positioned by anchors measures 0 until a
    -- layout pass has run, so a caller that sized its content from scroll:GetWidth()
    -- on the very first call built every row zero-wide - which is the "the list is
    -- empty until I click a second time" bug, and it has now been found three times.
    --
    -- Only when it is zero: several callers set a deliberate width, and clobbering
    -- those would trade this bug for a layout one. Rows are anchored to the content's
    -- edges, so they take the corrected width with them.
    --
    -- The width of the *scroll frame* is checked too, and that is not belt and braces.
    -- This handler also fires during the first layout pass, while the scroll frame
    -- itself still measures 0. Without the check it copies that 0 onto the content, the
    -- content is then no longer "unset" - 0 is still <= 1 - and no further size change
    -- arrives to correct it. Rows anchored to the content's two top corners come out
    -- zero-wide, which still *draws*, because a FontString does not clip to its parent,
    -- but a zero-wide Button has no hit rectangle: a list you can read and cannot click.
    -- Every list here also sets an explicit content width at its call site, which is the
    -- primary mechanism; this stays a backstop for the next one that does not.
    scroll:SetScript("OnSizeChanged", function(self)
        local w = self:GetWidth() or 0
        if w > 1 and (self.content:GetWidth() or 0) <= 1 then
            self.content:SetWidth(w)
        end
        if self.UpdateBar then self:UpdateBar() end
    end)

    scroll:EnableMouseWheel(true)
    scroll:SetScript("OnMouseWheel", function(self, delta)
        local viewH    = self:GetHeight() or 1
        local maxScrol = math.max(0, (content:GetHeight() or 1) - viewH)
        local new = math.max(0, math.min(maxScrol, self:GetVerticalScroll() - delta * 34))
        self:SetVerticalScroll(new)
        self:UpdateBar()
    end)

    return scroll
end

-- Saved-profile picker.
--
-- Width comes from the popup's own SetSize, NOT from scroll:GetWidth(): the scroll is
-- sized by anchors, so on the first open - the frame having just been created, with no
-- layout pass yet - it measures 0, every row is built zero-wide, and the list looks
-- empty until you click again.
--
-- The fill is lifted off the window's near-black and edged in accent, so a floating
-- list reads as sitting on top rather than blending into the panel behind it.
local namePopup

local function ToggleNamePicker(parent, anchorTo, names, onPick)
    if namePopup and namePopup:IsShown() then
        namePopup:Hide()
        return
    end

    if not namePopup then
        namePopup = CreateFrame("Frame", nil, UIParent)
        namePopup:SetSize(200, 200)
        namePopup:SetFrameStrata("FULLSCREEN_DIALOG")
        namePopup:SetToplevel(true)
        namePopup:SetClampedToScreen(true)
        namePopup:EnableMouse(true)
        Backdrop(namePopup, { 0.13, 0.13, 0.15, 0.98 }, 1)
        for _, p in ipairs({ { "TOPLEFT", "TOPRIGHT", "h" }, { "BOTTOMLEFT", "BOTTOMRIGHT", "h" },
                             { "TOPLEFT", "BOTTOMLEFT", "v" }, { "TOPRIGHT", "BOTTOMRIGHT", "v" } }) do
            local edge = namePopup:CreateTexture(nil, "OVERLAY")
            edge:SetPoint(p[1]); edge:SetPoint(p[2])
            if p[3] == "h" then edge:SetHeight(1) else edge:SetWidth(1) end
            edge:SetColorTexture(0.35, 0.72, 1.00, 0.55)
        end
        namePopup.scroll = ScrollArea(namePopup)
        namePopup.scroll:SetPoint("TOPLEFT", 5, -5)
        namePopup.scroll:SetPoint("BOTTOMRIGHT", -5, 5)
        namePopup.rows = {}
        AttachPopupBehaviour(namePopup, true)
    end

    local content = namePopup.scroll.content
    content:SetWidth(namePopup:GetWidth() - 10)

    for index, name in ipairs(names) do
        local row = namePopup.rows[index]
        if not row then
            row = CreateFrame("Button", nil, content)
            row:SetHeight(22)
            row:SetPoint("TOPLEFT", 0, -(index - 1) * 22)
            row:SetPoint("TOPRIGHT", 0, -(index - 1) * 22)
            row.stripe = row:CreateTexture(nil, "BACKGROUND")
            row.stripe:SetAllPoints()
            row.stripe:SetColorTexture(1, 1, 1, 0)
            row.label = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            row.label:SetPoint("LEFT", 6, 0)
            row.label:SetPoint("RIGHT", -6, 0)
            row.label:SetJustifyH("LEFT")
            row:SetScript("OnEnter", function(self) self.stripe:SetColorTexture(unpack(C.rowB)) end)
            row:SetScript("OnLeave", function(self) self.stripe:SetColorTexture(1, 1, 1, 0) end)
            namePopup.rows[index] = row
        end
        row.label:SetText(name)
        row:SetScript("OnClick", function()
            onPick(name)
            namePopup:Hide()
        end)
        row:Show()
    end
    for index = #names + 1, #namePopup.rows do namePopup.rows[index]:Hide() end

    content:SetHeight(math.max(1, #names * 22))
    namePopup.scroll:SetVerticalScroll(0)
    if namePopup.scroll.UpdateBar then namePopup.scroll:UpdateBar() end

    namePopup:ClearAllPoints()
    local below = (anchorTo:GetBottom() or 0) - namePopup:GetHeight()
    if below < 20 then
        namePopup:SetPoint("BOTTOMLEFT", anchorTo, "TOPLEFT", 0, 2)
    else
        namePopup:SetPoint("TOPLEFT", anchorTo, "BOTTOMLEFT", 0, -2)
    end
    namePopup:Raise()
    namePopup:Show()
end

--------------------------------------------------------------------------------
-- Column layout
-- Widgets declare when they are relevant (`show`), and the column re-flows around
-- whatever is hidden. That is what lets one panel serve all five bars without
-- leaving dead controls on the tabs they do not apply to.
--------------------------------------------------------------------------------
local function NewColumn(parent, xOffset, width)
    local col = { parent = parent, x = xOffset, width = width, items = {} }

    function col:Add(region, height, show, indent)
        local isText = region.GetObjectType and region:GetObjectType() == "FontString"
        self.items[#self.items + 1] = {
            region = region, h = height, show = show,
            indent = indent or 0, stretch = not isText,
        }
        return region
    end

    -- The leading gap carries the section's own visibility, so a section that does
    -- not apply to this bar leaves no hole where it would have been.
    function col:Header(text, show)
        self:Gap(6, show)
        return self:Add(SectionHeader(self.parent, text), 22, show)
    end

    function col:Hint(text, show)
        local fs = Label(self.parent, text, "GameFontDisableSmall", C.faint)
        local _, lines = text:gsub("\n", "")
        return self:Add(fs, 14 + lines * 12, show)
    end

    function col:Gap(h, show)
        self.items[#self.items + 1] = { h = h, show = show }
    end

    function col:Layout()
        local y = 0
        for _, item in ipairs(self.items) do
            local visible = (not item.show) or item.show()
            if item.region then
                if visible then
                    item.region:Show()
                    item.region:ClearAllPoints()
                    item.region:SetPoint("TOPLEFT", self.parent, "TOPLEFT",
                        self.x + item.indent, -y)
                    if item.stretch then
                        item.region:SetPoint("TOPRIGHT", self.parent, "TOPLEFT",
                            self.x + self.width, -y)
                    else
                        item.region:SetWidth(self.width - item.indent)
                    end
                    y = y + item.h
                else
                    item.region:Hide()
                end
            elseif visible then
                y = y + item.h
            end
        end
        return y
    end

    return col
end

--------------------------------------------------------------------------------
-- Media picker
-- A popup list rather than a dropdown, and every entry previews itself: fonts are
-- drawn in their own font, bar textures as an actual filled bar. Picking a look
-- from a list of names alone is guesswork.
--------------------------------------------------------------------------------
--------------------------------------------------------------------------------
-- Add your own sound
--
-- Paste a path, press Test, hear it, name it. The name then appears in every cue
-- list from here on, and in the other nugs addons too.
--
-- Test is not decoration: the client returns nothing at all for a file it cannot
-- find, so a path can be checked before it is kept. Without that this panel would be
-- asking people to type an exact string and find out it was wrong by hearing silence
-- mid-pull.
--
-- The edit boxes are built here rather than through the EditBox helper above: that
-- one is bound to a getter and setter and refreshes from saved settings, and none of
-- these three boxes is a setting.
--
-- Declared above ToggleMediaPicker because the picker's last row opens it. A local
-- used above the statement that declares it binds to a nil global instead.
--------------------------------------------------------------------------------
local addSoundPopup

local function PlainBox(parent, onChanged)
    local eb = CreateFrame("EditBox", nil, parent)
    eb:SetHeight(22)
    eb:SetAutoFocus(false)
    eb:SetFontObject("GameFontHighlightSmall")
    eb:SetTextInsets(6, 6, 0, 0)
    Backdrop(eb, C.input, 1)
    eb:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    eb:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
    if onChanged then
        eb:SetScript("OnTextChanged", function(self, user) if user then onChanged() end end)
    end
    return eb
end

-- UIParent, not the frame that asked for it. A button that opens this can sit inside
-- a ScrollFrame, and a ScrollFrame clips its children - which would cut the panel off
-- at the pane edge instead of letting it overhang the window.
local function ToggleAddSound(anchorTo, onClose)
    if addSoundPopup and addSoundPopup:IsShown() then
        addSoundPopup:Hide()
        return
    end

    if not addSoundPopup then
        local f = CreateFrame("Frame", nil, UIParent)
        f:SetSize(360, 404)
        f:SetFrameStrata("FULLSCREEN_DIALOG")
        f:SetToplevel(true)
        f:SetClampedToScreen(true)
        f:EnableMouse(true)
        Backdrop(f, C.bg, 1)

        local title = Label(f, "Add your own sound", "GameFontNormal", C.accent)
        title:SetPoint("TOPLEFT", 10, -9)

        -- At the top, not tucked underneath. Everything anybody gets wrong about this
        -- is decided before they reach the box - which folder, whether the game was
        -- running when the file was copied in - so saying it afterwards is saying it
        -- too late.
        local how = Label(f,
            "|cffffd479 1.|r With the game closed, put your |cffffffff.ogg|r or "
            .. "|cffffffff.mp3|r inside any addon folder.\n"
            .. "|cffffd479 2.|r Start the game and paste the path to it below. It "
            .. "begins at |cffffffffInterface/AddOns/|r and includes every folder "
            .. "and the file extension:\n"
            .. "|cff8cd2ff      Interface/AddOns/EXBoss/Sound/testsplat.ogg|r\n"
            .. "|cffffd479 3.|r Press Test. If you hear it, name it and save it.",
            "GameFontDisableSmall", C.faint)
        how:SetPoint("TOPLEFT", 10, -32)
        how:SetPoint("TOPRIGHT", -10, -32)
        how:SetJustifyV("TOP")
        how:SetHeight(92)

        local pathLabel = Label(f, "File path", "GameFontHighlightSmall", C.faint)
        pathLabel:SetPoint("TOPLEFT", 10, -130)

        -- Verification is cleared on every edit. A tick left over from the previous
        -- path would be claiming something about a string nobody has tested.
        local pathBox = PlainBox(f, function() f.Reset() end)
        pathBox:SetPoint("TOPLEFT", 10, -146)
        pathBox:SetPoint("TOPRIGHT", -10, -146)

        local status = Label(f, "", "GameFontHighlightSmall", C.faint)
        status:SetPoint("TOPLEFT", 10, -198)
        status:SetPoint("TOPRIGHT", -10, -198)
        status:SetJustifyV("TOP")
        status:SetHeight(40)

        local nameLabel = Label(f, "Name it", "GameFontHighlightSmall", C.faint)
        nameLabel:SetPoint("TOPLEFT", 10, -242)

        local nameBox = PlainBox(f, nil)
        nameBox:SetPoint("TOPLEFT", 10, -258)
        nameBox:SetPoint("TOPRIGHT", -10, -258)

        local save
        local test = Button(f, "Test", 70, 22, function()
            local ok, why = NCB.VerifySound(pathBox:GetText())
            f.verified = ok and (pathBox:GetText():gsub("^%s+", ""):gsub("%s+$", "")) or nil
            status:SetText(ok and "Played. Give it a name and save it." or why)
            status:SetTextColor(unpack(ok and C.accent or C.gold))
            save:SetGrey(not ok)
            if ok and (nameBox:GetText() or "") == "" then
                -- Seeded from the filename, because that is what people were going to
                -- type anyway.
                nameBox:SetText(f.verified:match("([^/\\]+)%.%w+$") or "")
            end
        end)
        test:SetPoint("TOPLEFT", 10, -172)

        save = Button(f, "Save", 70, 22, function()
            if not f.verified then return end
            local ok, why = NCB.AddCustomSound(nameBox:GetText(), f.verified)
            if not ok then
                status:SetText(why)
                status:SetTextColor(unpack(C.gold))
                return
            end
            f.Reset()
            pathBox:SetText("")
            nameBox:SetText("")
            f.RefreshOwn()
            NCB.RefreshOptions()
            status:SetText("Saved. It is in the cue list now.")
            status:SetTextColor(unpack(C.accent))
        end)
        save:SetPoint("TOPLEFT", 10, -284)
        save:SetGrey(true)

        -- Closing goes back to the picker rather than to nothing, since the reason
        -- anybody is here is to pick the cue they just added. Saving deliberately
        -- does NOT: adding two sounds in a row is common and being thrown out to the
        -- list after each one would be worse than an extra click at the end.
        local close = Button(f, "Close", 70, 22, function()
            f:Hide()
            if f.onClose then f.onClose() end
        end)
        close:SetPoint("TOPRIGHT", -10, -284)

        local ownLabel = Label(f, "Your sounds", "GameFontHighlightSmall", C.faint)
        ownLabel:SetPoint("TOPLEFT", 10, -314)

        local scroll = ScrollArea(f)
        scroll:SetPoint("TOPLEFT", 10, -330)
        scroll:SetPoint("BOTTOMRIGHT", -10, 28)
        f.scroll = scroll
        f.rows = {}

        -- The one failure that looks exactly like a wrong path but is not, so it gets
        -- said on its own rather than as a clause inside step 1.
        local warn = Label(f,
            "A file copied in while the game was running needs a full restart - "
            .. "|cffffffff/reload|r is not enough.",
            "GameFontDisableSmall", C.faint)
        warn:SetPoint("BOTTOMLEFT", 10, 7)
        warn:SetPoint("BOTTOMRIGHT", -10, 7)

        function f.Reset()
            f.verified = nil
            save:SetGrey(true)
            status:SetText("")
        end

        -- Only this addon's own entries are listed, and only they get a remove
        -- button. Cues coming from a sibling nugs addon show in the picker but are
        -- that addon's to delete - removing them from here would be reaching into
        -- somebody else's saved variables.
        function f.RefreshOwn()
            local own = (NCB.db and NCB.db.customSounds) or {}
            local content = f.scroll.content
            content:SetWidth(f:GetWidth() - 20)

            for i, entry in ipairs(own) do
                local row = f.rows[i]
                if not row then
                    row = CreateFrame("Frame", nil, content)
                    row:SetHeight(22)
                    row:SetPoint("TOPLEFT", 0, -(i - 1) * 22)
                    row:SetPoint("TOPRIGHT", 0, -(i - 1) * 22)
                    row.label = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
                    row.label:SetPoint("LEFT", 4, 0)
                    row.label:SetJustifyH("LEFT")
                    row.play = Button(row, "Play", 46, 18, function()
                        if row.path then PlaySoundFile(row.path, "Master") end
                    end)
                    row.play:SetPoint("RIGHT", -30, 0)
                    row.remove = Button(row, "x", 22, 18, function()
                        if row.name then
                            NCB.RemoveCustomSound(row.name)
                            f.RefreshOwn()
                            NCB.RefreshOptions()
                        end
                    end)
                    row.remove:SetPoint("RIGHT", -2, 0)
                    f.rows[i] = row
                end
                row.name, row.path = entry.name, entry.path
                row.label:SetPoint("RIGHT", row.play, "LEFT", -6, 0)
                row.label:SetText(entry.name)
                row:Show()
            end
            for i = #own + 1, #f.rows do f.rows[i]:Hide() end

            content:SetHeight(math.max(1, #own * 22))
            f.scroll:UpdateBar()
        end

        AttachPopupBehaviour(f, false)

        addSoundPopup = f
    end

    addSoundPopup.onClose = onClose
    addSoundPopup.Reset()
    addSoundPopup.RefreshOwn()

    addSoundPopup:ClearAllPoints()
    local below = (anchorTo:GetBottom() or 0) - addSoundPopup:GetHeight()
    if below < 20 then
        addSoundPopup:SetPoint("BOTTOMLEFT", anchorTo, "TOPLEFT", 0, 2)
    else
        addSoundPopup:SetPoint("TOPLEFT", anchorTo, "BOTTOMLEFT", 0, -2)
    end
    addSoundPopup:Show()
end

local mediaPopup

local function ToggleMediaPicker(kind, anchorTo, current, onPick)
    if mediaPopup and mediaPopup:IsShown() and mediaPopup.kind == kind
       and mediaPopup.anchorTo == anchorTo then
        mediaPopup:Hide()
        return
    end

    if not mediaPopup then
        mediaPopup = CreateFrame("Frame", nil, UIParent)
        mediaPopup:SetSize(250, 300)
        mediaPopup:SetFrameStrata("FULLSCREEN_DIALOG")
        mediaPopup:EnableMouse(true)
        mediaPopup:SetClampedToScreen(true)
        Backdrop(mediaPopup, C.bg, 1)
        mediaPopup.scroll = ScrollArea(mediaPopup)
        mediaPopup.scroll:SetPoint("TOPLEFT", 5, -5)
        mediaPopup.scroll:SetPoint("BOTTOMRIGHT", -5, 5)
        mediaPopup.rows = {}
        AttachPopupBehaviour(mediaPopup, true)
    end

    mediaPopup.kind     = kind
    mediaPopup.anchorTo = anchorTo

    local entries = (kind == "font") and NCB.FontList()
                    or (kind == "sound") and NCB.SoundList()
                    or NCB.TextureList()
    if kind == "sound" then
        -- First, not last. With a LibSharedMedia pack loaded this list runs to
        -- dozens, and anything at the bottom of it is found by scrolling or not at
        -- all. NCB.SoundList already puts the player's own cues ahead of the stock
        -- ones for the same reason.
        --
        -- Only sounds get this: a font or a bar texture cannot be verified the way a
        -- sound can, since nothing equivalent to PlaySoundFile returning nothing for
        -- a missing file exists for them.
        table.insert(entries, 1, { addRow = true, name = "|cff59b8ff+ Add your own sound file...|r" })
    end
    local content = mediaPopup.scroll.content
    -- Width from the popup's own SetSize, NOT from scroll:GetWidth(). The scroll is
    -- positioned by anchors, so on the very first call - the frame having been created
    -- microseconds earlier with no layout pass yet - it measures 0, every row is built
    -- zero-wide, and the list looks empty until you click a second time. The same bug
    -- was fixed in the other pickers and this one was missed.
    content:SetWidth(mediaPopup:GetWidth() - 10)

    for index, entry in ipairs(entries) do
        local row = mediaPopup.rows[index]
        if not row then
            row = CreateFrame("Button", nil, content)
            row:SetHeight(24)
            row.stripe = row:CreateTexture(nil, "BACKGROUND")
            row.stripe:SetAllPoints()
            row.preview = CreateFrame("StatusBar", nil, row)
            row.preview:SetPoint("LEFT", 6, 0)
            row.preview:SetSize(70, 14)
            row.preview:SetMinMaxValues(0, 1)
            row.preview:SetValue(1)
            row.preview:SetStatusBarColor(unpack(C.accent))
            row.label = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            row.label:SetJustifyH("LEFT")
            row:SetScript("OnEnter", function(self) self.stripe:SetColorTexture(unpack(C.rowB)) end)
            row:SetScript("OnLeave", function(self)
                self.stripe:SetColorTexture(1, 1, 1, self.selected and 0.10 or 0)
            end)
            mediaPopup.rows[index] = row
        end

        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", 0, -(index - 1) * 24)
        row:SetPoint("TOPRIGHT", 0, -(index - 1) * 24)
        row.label:ClearAllPoints()
        row.label:SetText(entry.name)

        if kind == "font" then
            row.preview:Hide()
            row.label:SetPoint("LEFT", 8, 0)
            row.label:SetPoint("RIGHT", -6, 0)
            local ok, applied = pcall(row.label.SetFont, row.label, entry.path, 13, "")
            if not ok or applied == false then
                row.label:SetFontObject("GameFontHighlightSmall")
                row.label:SetText(entry.name .. " |cff888888(unavailable)|r")
            end
        elseif kind == "sound" then
            -- No preview strip to draw; a cue previews by being played, which
            -- happens on click below.
            row.preview:Hide()
            row.label:SetFontObject("GameFontHighlightSmall")
            row.label:SetPoint("LEFT", 8, 0)
            row.label:SetPoint("RIGHT", -6, 0)
        else
            row.preview:Show()
            row.preview:SetStatusBarTexture(entry.path)
            row.label:SetFontObject("GameFontHighlightSmall")
            row.label:SetPoint("LEFT", row.preview, "RIGHT", 8, 0)
            row.label:SetPoint("RIGHT", -6, 0)
        end

        row.selected = (not entry.addRow) and (entry.name == current)
        row.stripe:SetColorTexture(1, 1, 1, row.selected and 0.10 or 0)
        row:SetScript("OnClick", function()
            if entry.addRow then
                -- Anchored to the button that opened the picker, not to the row, so
                -- the panel does not land wherever the list happened to be scrolled.
                mediaPopup:Hide()
                ToggleAddSound(anchorTo, function()
                    ToggleMediaPicker(kind, anchorTo, current, onPick)
                end)
                return
            end
            onPick(entry.name)
            if kind == "sound" then NCB.PlayCue(entry.name) end
            mediaPopup:Hide()
        end)
        row:Show()
    end

    for index = #entries + 1, #mediaPopup.rows do mediaPopup.rows[index]:Hide() end

    content:SetHeight(math.max(1, #entries * 24))
    mediaPopup.scroll:SetVerticalScroll(0)
    mediaPopup.scroll:UpdateBar()

    mediaPopup:ClearAllPoints()
    -- Drop down if there is room, otherwise open upwards. Clamping alone would slide
    -- the list over the button that opened it, which hides the thing being changed.
    local below = (anchorTo:GetBottom() or 0) - mediaPopup:GetHeight()
    if below < 20 then
        mediaPopup:SetPoint("BOTTOMLEFT", anchorTo, "TOPLEFT", 0, 2)
    else
        mediaPopup:SetPoint("TOPLEFT", anchorTo, "BOTTOMLEFT", 0, -2)
    end
    mediaPopup:Show()
end

local function MediaButton(parent, kind, prefix, getter, setter)
    local holder = CreateFrame("Frame", nil, parent)
    holder:SetHeight(ROW_H)

    local btn
    btn = Button(holder, "", 100, ROW_H, function()
        ToggleMediaPicker(kind, btn, getter(), function(name)
            setter(name)
            NCB.Bars:ApplyAll()
            NCB.RefreshOptions()
        end)
    end)
    btn:MarkAsDropdown()
    btn:SetPoint("LEFT", 0, 0)
    btn:SetPoint("RIGHT", 0, 0)

    holder.Refresh = function() btn:SetLabel(prefix .. ": " .. tostring(getter())) end
    sink[#sink + 1] = holder
    return holder
end

--------------------------------------------------------------------------------
-- Tabs
--------------------------------------------------------------------------------
local tabs = {}

local function SelectTab(key)
    -- Finish what is being typed while it still belongs to the tab it was typed on.
    local focus = GetCurrentKeyBoardFocus and GetCurrentKeyBoardFocus()
    if focus then focus:ClearFocus() end
    currentKey = key
    for _, tab in ipairs(tabs) do
        local on = (tab.key == key)
        tab.underline:SetShown(on)
        tab.text:SetTextColor(unpack(on and C.gold or C.faint))
    end
    barPanel:SetShown(key ~= "general" and key ~= "gcd")
    generalPanel:SetShown(key == "general")
    gcdPanel:SetShown(key == "gcd")
    NCB.RefreshOptions()
end

local function BuildTabs(parent)
    local strip = CreateFrame("Frame", nil, parent)
    strip:SetHeight(26)

    local entries = { { key = "general", label = "General" } }
    for _, def in ipairs(NCB.UNITS) do
        entries[#entries + 1] = { key = def.key, label = def.label }
    end
    -- Last, and not one of NCB.UNITS: the global cooldown has no unit behind it.
    entries[#entries + 1] = { key = "gcd", label = "GCD" }

    local x = 0
    for _, entry in ipairs(entries) do
        local tab = CreateFrame("Button", nil, strip)
        tab.key = entry.key
        tab:SetHeight(24)

        tab.text = tab:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        tab.text:SetPoint("CENTER", 0, 1)
        tab.text:SetText(entry.label)

        local w = math.max(60, tab.text:GetStringWidth() + 26)
        tab:SetWidth(w)
        tab:SetPoint("LEFT", x, 0)

        tab.underline = tab:CreateTexture(nil, "OVERLAY")
        tab.underline:SetPoint("BOTTOMLEFT", 4, 0)
        tab.underline:SetPoint("BOTTOMRIGHT", -4, 0)
        tab.underline:SetHeight(2)
        tab.underline:SetColorTexture(unpack(C.accent))
        tab.underline:Hide()

        tab:SetScript("OnClick", function() SelectTab(entry.key) end)
        tab:SetScript("OnEnter", function(self)
            if self.key ~= currentKey then self.text:SetTextColor(1, 1, 1) end
        end)
        tab:SetScript("OnLeave", function(self)
            self.text:SetTextColor(unpack(self.key == currentKey and C.gold or C.faint))
        end)

        x = x + w + 2
        tabs[#tabs + 1] = tab
    end

    strip:SetWidth(x)
    return strip
end

--------------------------------------------------------------------------------
-- The per-bar panel
--------------------------------------------------------------------------------
local leftCol, rightCol

local function BuildBarPanel(content)
    sink = barWidgets
    leftCol  = NewColumn(content, 0, COL_W)
    rightCol = NewColumn(content, COL_W + COL_GAP, COL_W)

    local L, R = leftCol, rightCol

    ----------------------------------------------------------------- left column
    L:Header("Bar")
    L:Add(Check(content, "Enable this bar",
        function() return cfg().enabled end,
        function(v) cfg().enabled = v end), ROW_H)
    L:Add(MediaButton(content, "texture", "Texture",
        function() return cfg().texture end,
        function(v) cfg().texture = v end), 26)
    L:Add(Slider(content, "Width", 60, 600, 2,
        function() return cfg().width end,
        function(v) cfg().width = v end, "%d px"), 42)
    L:Add(Slider(content, "Height", 8, 64, 1,
        function() return cfg().height end,
        function(v) cfg().height = v end, "%d px"), 42)
    L:Add(Slider(content, "Scale", 0.5, 2.0, 0.05,
        function() return cfg().scale end,
        function(v) cfg().scale = v end, "%.2fx"), 42)
    L:Add(Check(content, "Draw a border",
        function() return cfg().showBorder end,
        function(v) cfg().showBorder = v end), ROW_H)
    L:Add(Check(content, "Show the spark",
        function() return cfg().showSpark end,
        function(v) cfg().showSpark = v end), ROW_H)
    L:Add(Check(content, "Show the latency tail",
        function() return cfg().showLatency end,
        function(v) cfg().showLatency = v end,
        "Marks the slice at the end of your cast that has already left your client. " ..
        "Starting the next cast inside it costs you nothing."), ROW_H, isPlayer)
    L:Add(Check(content, "Hide Blizzard's own bar",
        function() return cfg().hideBlizzard end,
        function(v)
            cfg().hideBlizzard = v
            if v then NCB.Bars:HideBlizzard() else NCB.Print("Blizzard's bar comes back after a /reload.") end
        end,
        "Switches off the stock cast bar for this unit. Turning it back on needs a /reload."), ROW_H)

    L:Header("Boss bars", isBoss)
    L:Add(Slider(content, "Gap between boss bars", 0, 40, 1,
        function() return cfg().spacing end,
        function(v) cfg().spacing = v end, "%d px"), 42, isBoss)
    L:Add(Choice(content, "Stack", NCB.GROWS,
        function() return cfg().grow end,
        function(v) cfg().grow = v end), 26, isBoss)
    L:Hint("Boss 1 is the bar you drag; the rest follow it.", isBoss)

    L:Header("Icon")
    L:Add(Check(content, "Show the spell icon",
        function() return cfg().showIcon end,
        function(v) cfg().showIcon = v end), ROW_H)
    local iconOn = function() return cfg().showIcon end
    L:Add(Choice(content, "Side", NCB.ICON_SIDES,
        function() return cfg().iconSide end,
        function(v) cfg().iconSide = v end), 26, iconOn)
    L:Add(Check(content, "Crop the icon border",
        function() return cfg().iconZoom end,
        function(v) cfg().iconZoom = v end), ROW_H, iconOn)
    L:Add(Slider(content, "Gap between icon and bar", 0, 20, 1,
        function() return cfg().iconGap end,
        function(v) cfg().iconGap = v end, "%d px"), 42, iconOn)

    L:Header("Position")
    local dragBtn = Button(content, "", 100, 22, function()
        NCB.Bars:ToggleLock(not NCB.db.locked)
    end)
    dragBtn.Refresh = function()
        dragBtn:SetLabel(NCB.db.locked and "Unlock bars for dragging" or "Lock bars in place")
    end
    barWidgets[#barWidgets + 1] = dragBtn
    L:Add(dragBtn, 26)
    L:Add(Slider(content, "Horizontal position", -900, 900, 1,
        function() return cfg().x end,
        function(v) cfg().x = v end, "%d"), 42)
    L:Add(Slider(content, "Vertical position", -600, 600, 1,
        function() return cfg().y end,
        function(v) cfg().y = v end, "%d"), 42)
    L:Hint("Offsets from the screen point the bar was last dropped on, so\n" ..
           "dragging it and nudging it here always agree.")

    ---------------------------------------------------------------- right column
    R:Header("Text")
    R:Add(MediaButton(content, "font", "Font",
        function() return cfg().font end,
        function(v) cfg().font = v end), 26)
    R:Add(Choice(content, "Outline", NCB.OUTLINES,
        function() return cfg().fontOutline end,
        function(v) cfg().fontOutline = v end), 26)
    R:Add(Slider(content, "Font size", 6, 28, 1,
        function() return cfg().fontSize end,
        function(v) cfg().fontSize = v end, "%d"), 42)

    R:Add(Check(content, "Show the spell name",
        function() return cfg().showName end,
        function(v) cfg().showName = v end), ROW_H)
    local nameOn = function() return cfg().showName end
    R:Add(Choice(content, "Align", NCB.JUSTIFY,
        function() return cfg().nameJustify end,
        function(v) cfg().nameJustify = v end), 26, nameOn)
    R:Add(Slider(content, "Trim long names to", 0, 40, 1,
        function() return cfg().nameMaxChars end,
        function(v) cfg().nameMaxChars = v end, "%d chars"), 42, nameOn)
    R:Hint("0 leaves every name in full.", nameOn)

    R:Add(Check(content, "Show the cast timer",
        function() return cfg().showTime end,
        function(v) cfg().showTime = v end), ROW_H)
    local timeOn = function() return cfg().showTime end
    R:Add(Choice(content, "Timer", NCB.TIME_FORMATS,
        function() return cfg().timeFormat end,
        function(v) cfg().timeFormat = v end), 26, timeOn)
    R:Add(Slider(content, "Decimal places", 0, 2, 1,
        function() return cfg().decimals end,
        function(v) cfg().decimals = v end, "%d"), 42, timeOn)

    R:Header("Cast target")
    R:Add(Check(content, "Show who the cast is aimed at",
        function() return cfg().showTarget end,
        function(v) cfg().showTarget = v end,
        "Read once, when the cast starts - which is the moment the spell locks " ..
        "onto its target."), ROW_H)
    local targetOn = function() return cfg().showTarget end
    R:Add(Choice(content, "Place it", NCB.TARGET_POS,
        function() return cfg().targetPos end,
        function(v) cfg().targetPos = v end), 26, targetOn)
    R:Add(Check(content, "Colour it by class",
        function() return cfg().targetClassColor end,
        function(v) cfg().targetClassColor = v end), ROW_H, targetOn)
    R:Add(Check(content, "Turn it red when the cast is on you",
        function() return cfg().warnOnYou end,
        function(v) cfg().warnOnYou = v end), ROW_H, targetOn)

    R:Header("Interrupts")
    R:Add(Check(content, "Shield icon when it cannot be interrupted",
        function() return cfg().showShield end,
        function(v) cfg().showShield = v end), ROW_H)
    R:Hint("The bar also takes the 'cannot interrupt' colour below.")

    R:Add(Check(content, "Colour when your interrupt is ready",
        function() return cfg().showInterruptReady end,
        function(v) cfg().showInterruptReady = v end,
        "Only ever applies to a cast that can actually be interrupted."),
        ROW_H, isEnemyBar)
    R:Add(Swatch(content, "Interrupt ready",
        function() return cfg().colorInterruptReady end), ROW_H,
        function() return isEnemyBar() and cfg().showInterruptReady end)

    R:Add(Check(content, "Colour when your interrupt is on cooldown",
        function() return cfg().showInterruptNotReady end,
        function(v) cfg().showInterruptNotReady = v end,
        "Only ever applies to a cast that can actually be interrupted."),
        ROW_H, isEnemyBar)
    R:Add(Swatch(content, "Interrupt on cooldown",
        function() return cfg().colorInterruptNotReady end), ROW_H,
        function() return isEnemyBar() and cfg().showInterruptNotReady end)

    R:Hint("These take |cffffd479priority|r over the casting and channelling colours\n" ..
           "on this bar. A cast that cannot be interrupted keeps its own colour\n" ..
           "either way - it is never claimed to be kickable.", isEnemyBar)
    R:Hint("Which spell counts as your interrupt is set on the General tab.", isEnemyBar)

    R:Header("Colours")
    R:Add(Swatch(content, "Casting",             function() return cfg().colorCast end), ROW_H)
    R:Add(Swatch(content, "Channelling",         function() return cfg().colorChannel end), ROW_H)
    R:Add(Swatch(content, "Cannot be interrupted", function() return cfg().colorUninterruptible end), ROW_H)
    R:Add(Swatch(content, "Finished",            function() return cfg().colorSuccess end), ROW_H)
    R:Add(Swatch(content, "Interrupted / failed", function() return cfg().colorFailed end), ROW_H)
    R:Add(Swatch(content, "Background",          function() return cfg().colorBackground end, true), ROW_H)
    R:Add(Swatch(content, "Border",              function() return cfg().colorBorder end, true), ROW_H)
    R:Add(Swatch(content, "Text",                function() return cfg().colorText end), ROW_H)

    R:Header("Finishing")
    R:Add(Slider(content, "Hold before fading", 0, 2, 0.05,
        function() return cfg().holdTime end,
        function(v) cfg().holdTime = v end, "%.2fs"), 42)
    R:Add(Slider(content, "Fade out over", 0.05, 2, 0.05,
        function() return cfg().fadeTime end,
        function(v) cfg().fadeTime = v end, "%.2fs"), 42)

    sink = generalWidgets
end

--------------------------------------------------------------------------------
-- The general panel
--------------------------------------------------------------------------------
--------------------------------------------------------------------------------
-- The GCD panel
-- Its own tab because the global cooldown is not a cast: no unit, no spell, no
-- target, and none of the settings that go with those. What it shares with the
-- bars is placement and looks, and those read the same here as everywhere else.
--------------------------------------------------------------------------------
BuildGCDPanel = function(content)
    sink = gcdWidgets
    gcdCol = NewColumn(content, 0, COL_W * 2 - 40)
    local G = gcdCol

    local function gcfg() return NCB.db.gcd end
    local attached = function() return gcfg().anchor == "playerbar" end
    local free     = function() return gcfg().anchor ~= "playerbar" end

    G:Header("Global cooldown bar")
    G:Hint("A slim bar showing the global cooldown, so you can see when the next\n" ..
           "ability can go out without watching an action bar.")
    G:Add(Check(content, "Show the global cooldown bar",
        function() return gcfg().enabled end,
        function(v) gcfg().enabled = v end), ROW_H)

    G:Add(Choice(content, "Behaviour", NCB.GCD_MODES,
        function() return gcfg().mode end,
        function(v) gcfg().mode = v end), 26)
    G:Hint("|cffffd479Always running|r is a metronome: the bar sweeps continuously at the\n" ..
           "length of your global and restarts the moment one is triggered, so between\n" ..
           "presses it keeps beating rather than sitting empty. Only a press that\n" ..
           "actually costs a global resets it.",
        function() return gcfg().mode == "loop" end)
    G:Hint("|cffffd479Only while running|r is the conventional behaviour: it shows the global\n" ..
           "and then goes quiet until the next one.",
        function() return gcfg().mode == "window" end)

    G:Add(Choice(content, "Show it", NCB.GCD_VISIBILITY,
        function() return gcfg().visibility end,
        function(v) gcfg().visibility = v end), 26)
    G:Hint("A metronome beating away while you stand in a city is noise; |cffffd479Only in\n" ..
           "combat|r is usually the one you want once the novelty wears off.",
        function() return gcfg().mode == "loop" and gcfg().visibility == "always" end)

    G:Header("Placement")
    G:Add(Choice(content, "Anchor", NCB.GCD_ANCHORS,
        function() return gcfg().anchor end,
        function(v) gcfg().anchor = v end), 26)
    G:Hint("Attached, it sits under the player cast bar and matches its width, so the\n" ..
           "two stay lined up wherever you move that bar.", attached)
    G:Add(Slider(content, "Gap below the player bar", 0, 30, 1,
        function() return gcfg().gap end,
        function(v) gcfg().gap = v end, "%d px"), 42, attached)
    G:Add(Slider(content, "Width", 60, 600, 2,
        function() return gcfg().width end,
        function(v) gcfg().width = v end, "%d px"), 42, free)
    G:Add(Slider(content, "Horizontal position", -900, 900, 1,
        function() return gcfg().x end,
        function(v) gcfg().x = v end, "%d"), 42, free)
    G:Add(Slider(content, "Vertical position", -600, 600, 1,
        function() return gcfg().y end,
        function(v) gcfg().y = v end, "%d"), 42, free)
    G:Hint("Free placement can also be dragged with |cffffd479/ncast unlock|r.", free)

    G:Header("Bar")
    G:Add(Slider(content, "Height", 2, 40, 1,
        function() return gcfg().height end,
        function(v) gcfg().height = v end, "%d px"), 42)
    G:Add(Slider(content, "Scale", 0.5, 2.0, 0.05,
        function() return gcfg().scale end,
        function(v) gcfg().scale = v end, "%.2fx"), 42, free)
    G:Hint("Scale follows the player cast bar while attached, so the two line up.",
        attached)
    G:Add(MediaButton(content, "texture", "Texture",
        function() return gcfg().texture end,
        function(v) gcfg().texture = v end), 26)
    G:Add(Choice(content, "Direction", NCB.GCD_DIRECTIONS,
        function() return gcfg().direction end,
        function(v) gcfg().direction = v end), 26)
    G:Add(Check(content, "Hide it while no global is running",
        function() return gcfg().hideWhenReady end,
        function(v) gcfg().hideWhenReady = v end,
        "Off leaves an empty bar sitting there, which some people prefer to " ..
        "something appearing and vanishing at the edge of vision."),
        ROW_H, function() return gcfg().mode == "window" end)
    G:Add(Check(content, "Draw a border",
        function() return gcfg().showBorder end,
        function(v) gcfg().showBorder = v end), ROW_H)
    G:Add(Check(content, "Show the spark",
        function() return gcfg().showSpark end,
        function(v) gcfg().showSpark = v end), ROW_H)
    G:Add(Check(content, "Show the latency tail",
        function() return gcfg().showLatency end,
        function(v) gcfg().showLatency = v end,
        "Marks the slice at the end of the sweep in which a keypress still reaches " ..
        "the server before the global expires."), ROW_H)
    G:Hint("Worth having here even if you leave it off the cast bars: \"when can I\n" ..
           "press the next one\" is the question this bar exists to answer, and that\n" ..
           "is not quite the same as \"when does the global end\".",
        function() return gcfg().showLatency end)

    G:Header("Timer")
    G:Add(Check(content, "Show the time remaining",
        function() return gcfg().showTime end,
        function(v) gcfg().showTime = v end), ROW_H)
    local timeOn = function() return gcfg().showTime end
    G:Add(MediaButton(content, "font", "Font",
        function() return gcfg().font end,
        function(v) gcfg().font = v end), 26, timeOn)
    G:Add(Choice(content, "Outline", NCB.OUTLINES,
        function() return gcfg().fontOutline end,
        function(v) gcfg().fontOutline = v end), 26, timeOn)
    G:Add(Slider(content, "Font size", 6, 24, 1,
        function() return gcfg().fontSize end,
        function(v) gcfg().fontSize = v end, "%d"), 42, timeOn)
    G:Add(Slider(content, "Decimal places", 0, 2, 1,
        function() return gcfg().decimals end,
        function(v) gcfg().decimals = v end, "%d"), 42, timeOn)
    G:Hint("A global is a second and a half at worst, so this is off by default -\n" ..
           "at that length the bar itself reads faster than a number does.", timeOn)

    G:Header("Colours")
    G:Add(Swatch(content, "Bar",        function() return gcfg().color end), ROW_H)
    G:Add(Swatch(content, "Latency tail", function() return gcfg().colorLatency end, true),
        ROW_H, function() return gcfg().showLatency end)
    G:Add(Swatch(content, "Background", function() return gcfg().colorBackground end, true), ROW_H)
    G:Add(Swatch(content, "Border",     function() return gcfg().colorBorder end, true), ROW_H)
    G:Add(Swatch(content, "Timer text", function() return gcfg().colorText end), ROW_H, timeOn)

    sink = barWidgets
end

local generalCol

local function BuildGeneralPanel(content)
    sink = generalWidgets
    generalCol = NewColumn(content, 0, COL_W * 2 - 40)
    local G = generalCol

    G:Header("nugsCastBars")
    G:Hint("Cast bars for you, your target, your focus, your pet and up to five\n" ..
           "bosses. Every bar is configured on its own tab, and every bar has the\n" ..
           "same controls - nothing is available on one unit only.")

    G:Header("Profile")
    G:Hint("Saved account-wide, so a profile made on one character can be loaded on\n" ..
           "any other. Nothing auto-saves: a change you make now simply stays until\n" ..
           "you Save it into a profile or Load a different one over it.")

    -- This file's EditBox is (parent, getter, setter, placeholder) and hands back a
    -- holder Frame, not the edit box - a different contract from the same-named
    -- helper in the other addons. Calling it the other way is what left this tab
    -- half-built, since the error stopped construction partway down the column.
    local typedName = ""
    local profileBox = EditBox(content,
        function() return typedName end,
        function(v) typedName = v or "" end,
        "profile name...")
    -- Name box and picker on one row: the column is wide, and a fourth button
    -- crammed next to Save/Load/Delete read as clutter rather than a way in.
    local nameRow = CreateFrame("Frame", nil, content)
    nameRow:SetHeight(24)
    profileBox:SetParent(nameRow)
    profileBox:ClearAllPoints()
    profileBox:SetPoint("LEFT", 0, 0)
    profileBox:SetWidth(220)
    local pPick = Button(nameRow, "Pick a saved profile...", 170, 22, function(self)
        local names = NCB.ProfileNames()
        if #names == 0 then NCB.Print("no profiles saved yet.") return end
        ToggleNamePicker(window, self, names, function(chosen)
            profileBox.editBox:SetText(chosen) profileBox.editBox:SetCursorPosition(0)
        end)
    end)
    pPick:SetPoint("LEFT", profileBox, "RIGHT", 8, 0)
    G:Add(nameRow, 28)

    -- Read straight off the edit box rather than trusting `typedName`: the setter
    -- only runs on Enter or focus loss, and clicking a button does not reliably take
    -- focus away, so the buttons must see what is on screen right now.
    local function CurrentName()
        return NCB.TrimName(profileBox.editBox:GetText())
    end

    local profileRow = CreateFrame("Frame", nil, content)
    profileRow:SetHeight(22)
    local pSave = Button(profileRow, "Save", 66, 22, function()
        local name = CurrentName()
        if name == "" then NCB.Print("give the profile a name first.") return end
        local existed = NCB.Profile.account.profiles[name] ~= nil
        if NCB.SaveProfile(name) then
            NCB.Print((existed and "profile updated: " or "profile saved: ") .. name)
            NCB.RefreshOptions()
        end
    end)
    pSave:SetPoint("LEFT", 0, 0)
    local pLoad = Button(profileRow, "Load", 66, 22, function()
        local name = CurrentName()
        if NCB.LoadProfile(name) then NCB.Print("profile loaded: " .. name)
        else NCB.Print("no profile called \"" .. name .. "\".") end
    end)
    pLoad:SetPoint("LEFT", pSave, "RIGHT", 5, 0)
    local pDelete = Button(profileRow, "Delete", 70, 22, function()
        local name = CurrentName()
        if NCB.DeleteProfile(name) then
            NCB.Print("profile deleted: " .. name)
            NCB.RefreshOptions()
        else NCB.Print("no profile called \"" .. name .. "\".") end
    end)
    pDelete:SetPoint("LEFT", pLoad, "RIGHT", 5, 0)
    G:Add(profileRow, 28)

    local savedList = Label(content, "", "GameFontDisableSmall", C.faint)
    savedList.Refresh = function()
        local names = NCB.ProfileNames()
        local active, matches = NCB.ProfileStatus()

        -- "modified" is the honest state after loading a profile and then changing
        -- anything, and saying so is what stops somebody assuming their change was
        -- written back into the profile. It was not; Save does that.
        local current
        if not active then
            current = "Loaded: |cff777777none|r"
        elseif matches then
            current = "Loaded: |cff8cd2ff" .. active .. "|r"
        else
            current = "Loaded: |cff8cd2ff" .. active .. "|r |cffd8a13f(modified)|r"
        end

        savedList:SetText(current .. "\n" .. (#names > 0
            and ("Saved: |cff8cd2ff" .. table.concat(names, "|r, |cff8cd2ff") .. "|r")
            or  "No profiles saved yet."))
    end
    generalWidgets[#generalWidgets + 1] = savedList
    G:Add(savedList, 34)

    G:Header("Master switches")
    G:Add(Check(content, "Cast bars enabled",
        function() return NCB.db.enabled end,
        function(v) NCB.db.enabled = v end), ROW_H)
    G:Add(Check(content, "Show the minimap button",
        function() return not NCB.db.minimapHidden end,
        function(v)
            NCB.db.minimapHidden = not v
            NCB.SetMinimapShown(v)
        end), ROW_H)

    G:Header("Hide the bars")
    G:Hint("Every bar, the GCD bar and the interrupt announcement go away while any of\n" ..
           "these is true, and come back as it ends. Unlocking or a test cast still shows them.")
    for _, opt in ipairs(NCB.HIDE_OPTIONS) do
        -- Check runs ApplyAll after the setter, which re-applies the hide.
        G:Add(Check(content, opt.label,
            function() return (NCB.db.hideWhen or {})[opt.key] end,
            function(v)
                NCB.db.hideWhen = NCB.db.hideWhen or {}
                NCB.db.hideWhen[opt.key] = v and true or false
                if NCB.RecheckHide then NCB.RecheckHide() end
            end, opt.tip), ROW_H)
    end

    G:Header("Your interrupt")
    G:Hint("Colouring a cast by whether you can kick it needs to know which spell\n" ..
           "your interrupt is. That is worked out from your class and spellbook, and\n" ..
           "only needs setting here if it got it wrong - |cffffd479/ncast diag|r prints what it found.")
    G:Add(EditBox(content,
        function() return NCB.db.interruptSpells end,
        function(v)
            NCB.db.interruptSpells = v
            NCB.Interrupts:Rebuild()
        end,
        "spell ids, comma separated - leave blank for automatic"), 28)
    local foundLabel = Label(content, "", "GameFontDisableSmall", C.faint)
    foundLabel.Refresh = function()
        local spells = NCB.Interrupts.spells
        if #spells == 0 then
            foundLabel:SetText("|cffff8080Nothing detected|r - interrupt colouring is inactive.")
            return
        end
        local names = {}
        for _, id in ipairs(spells) do names[#names + 1] = NCB.Interrupts:Name(id) end
        foundLabel:SetText("Using: |cff8cd2ff" .. table.concat(names, ", ") .. "|r" ..
            (NCB.Interrupts.fromOverride and "  (your override)" or ""))
    end
    generalWidgets[#generalWidgets + 1] = foundLabel
    G:Add(foundLabel, 18)
    G:Hint("Turn the colours on per bar, on the Target, Focus and Boss tabs.")

    G:Header("When you land one")
    G:Hint("Only your own interrupts count - your pet's included, which is what a\n" ..
           "warlock's Spell Lock needs.")
    G:Add(Choice(content, "Announce", NCB.ANNOUNCE,
        function() return NCB.db.interruptAnnounce end,
        function(v)
            NCB.db.interruptAnnounce = v
            NCB.Interrupts:UpdateWatcher()
        end), 26)
    G:Add(Check(content, "Play a sound",
        function() return NCB.db.interruptSound end,
        function(v)
            NCB.db.interruptSound = v
            NCB.Interrupts:UpdateWatcher()
        end), ROW_H)
    G:Add(MediaButton(content, "sound", "Cue",
        function() return NCB.db.interruptSoundName end,
        function(v)
            NCB.db.interruptSoundName = v
            NCB.db.interruptSound = true
            NCB.Interrupts:UpdateWatcher()
        end), 26, function() return NCB.db.interruptSound end)
    -- The name goes in the third slot, which is the shape a real interrupt takes in
    -- combat: a name that can be drawn but not joined to the sentence.
    G:Add(Button(content, "Test the announcement", 200, 22, function()
        NCB.Interrupts:Announce("Chaos Bolt", nil, "Rageclaw Shaman")
    end), 26)

    local onScreen = function()
        local mode = NCB.db.interruptAnnounce
        return mode == "screen" or mode == "both"
    end

    G:Hint("The message names your ability, what it stopped, and who was casting it.\n" ..
           "In combat the client hands a unit's name over in a form that can be drawn\n" ..
           "but not joined to other text, so it appears on a second line. Chat cannot\n" ..
           "carry it at all - that one is a limit of the game, not a setting.", onScreen)
    G:Hint("Drag it with |cffffd479/ncast unlock|r, same as the bars.", onScreen)

    G:Add(MediaButton(content, "font", "Message font",
        function() return NCB.db.announceFont end,
        function(v) NCB.db.announceFont = v end), 26, onScreen)
    G:Add(Choice(content, "Outline", NCB.OUTLINES,
        function() return NCB.db.announceOutline end,
        function(v) NCB.db.announceOutline = v end), 26, onScreen)
    G:Add(Slider(content, "Message size", 8, 48, 1,
        function() return NCB.db.announceFontSize end,
        function(v) NCB.db.announceFontSize = v end, "%d"), 42, onScreen)
    G:Add(Swatch(content, "Message colour",
        function() return NCB.db.announceColor end), ROW_H, onScreen)
    G:Add(Slider(content, "Hold before fading", 0, 5, 0.1,
        function() return NCB.db.announceHold end,
        function(v) NCB.db.announceHold = v end, "%.1fs"), 42, onScreen)
    G:Add(Slider(content, "Fade out over", 0.1, 3, 0.1,
        function() return NCB.db.announceFade end,
        function(v) NCB.db.announceFade = v end, "%.1fs"), 42, onScreen)

    G:Header("Placing the bars")
    local lockBtn = Button(content, "", 200, 22, function()
        NCB.Bars:ToggleLock(not NCB.db.locked)
    end)
    lockBtn.Refresh = function()
        lockBtn:SetLabel(NCB.db.locked and "Unlock bars for dragging" or "Lock bars in place")
    end
    generalWidgets[#generalWidgets + 1] = lockBtn
    G:Add(lockBtn, 26)
    G:Hint("While unlocked every enabled bar shows a demo cast so you can see\n" ..
           "exactly what you are lining up.")
    G:Add(Button(content, "Run a demo cast on every bar", 200, 22, function()
        NCB.Bars:TestAll()
    end), 26)

    G:Header("Make every bar match")
    G:Hint("Copies texture, font, icon, timer and colours from one bar to all the\n" ..
           "others. Sizes and positions are left alone.")
    for _, def in ipairs(NCB.UNITS) do
        local key, label = def.key, def.label
        G:Add(Button(content, "Use the " .. label .. " bar's look everywhere", 260, 22, function()
            NCB.CopyLook(key)
            NCB.Print("every bar now uses the " .. label .. " bar's look.")
            NCB.RefreshOptions()
        end), 26)
    end

    G:Header("Start over")
    G:Add(Button(content, "Reset every bar to defaults", 200, 22, function()
        for _, def in ipairs(NCB.UNITS) do NCB.ResetBar(def.key) end
        NCB.Print("every bar reset to defaults.")
        NCB.RefreshOptions()
    end), 26)

    G:Header("Commands")
    G:Hint("|cffffd479/ncast|r opens this window\n" ..
           "|cffffd479/ncast unlock|r and |cffffd479/ncast lock|r place the bars\n" ..
           "|cffffd479/ncast test|r runs a demo cast\n" ..
           "|cffffd479/ncast reset <bar|all>|r starts that bar over\n" ..
           "|cffffd479/ncast on|r and |cffffd479/ncast off|r are the master switch")
end

--------------------------------------------------------------------------------
-- Window
--------------------------------------------------------------------------------
local barScroll, generalScroll, unlockBtn

local function BuildWindow()
    local f = CreateFrame("Frame", "nugsCastBarsOptions", UIParent)
    f:SetSize(WIDTH, HEIGHT)
    f:SetPoint("CENTER")
    f:SetFrameStrata("DIALOG")
    f:SetMovable(true)
    f:EnableMouse(true)
    f:SetClampedToScreen(true)

    -- See the note above about the CENTER anchor: convert it to explicit, pixel
    -- aligned coordinates the first time the window is shown, so the first drag has
    -- no conversion left to do and nothing twitches.
    f:HookScript("OnShow", function(self)
        if self.__anchored then return end
        local left, bottom = self:GetLeft(), self:GetBottom()
        if not (left and bottom) then return end   -- not laid out yet; try again next show
        self.__anchored = true
        self:ClearAllPoints()
        self:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT",
                      math.floor(left + 0.5), math.floor(bottom + 0.5))
    end)
    Backdrop(f, C.bg, 1)
    tinsert(UISpecialFrames, "nugsCastBarsOptions")   -- Escape closes it
    window = f

    HeaderBar(f, "nugsCastBars", "v" .. NCB.version)

    tabStrip = BuildTabs(f)
    tabStrip:SetPoint("TOPLEFT", 10, -36)

    -- Two stacked panels, one visible at a time. Each owns its own scroll frame so
    -- switching tabs does not carry the other tab's scroll position with it.
    barPanel = Panel(f, { 0.05, 0.05, 0.05, 0.9 })
    barPanel:SetPoint("TOPLEFT", 10, -68)
    barPanel:SetPoint("BOTTOMRIGHT", -10, 44)
    barScroll = ScrollArea(barPanel)
    barScroll:SetPoint("TOPLEFT", 10, -10)
    barScroll:SetPoint("BOTTOMRIGHT", -10, 10)
    barContent = barScroll.content
    barContent:SetWidth(CONTENT_W)

    generalPanel = Panel(f, { 0.05, 0.05, 0.05, 0.9 })
    generalPanel:SetPoint("TOPLEFT", 10, -68)
    generalPanel:SetPoint("BOTTOMRIGHT", -10, 44)
    generalScroll = ScrollArea(generalPanel)
    generalScroll:SetPoint("TOPLEFT", 10, -10)
    generalScroll:SetPoint("BOTTOMRIGHT", -10, 10)
    generalContent = generalScroll.content
    generalContent:SetWidth(CONTENT_W)

    gcdPanel = Panel(f, { 0.05, 0.05, 0.05, 0.9 })
    gcdPanel:SetPoint("TOPLEFT", 10, -68)
    gcdPanel:SetPoint("BOTTOMRIGHT", -10, 44)
    gcdScroll = ScrollArea(gcdPanel)
    gcdScroll:SetPoint("TOPLEFT", 10, -10)
    gcdScroll:SetPoint("BOTTOMRIGHT", -10, 10)
    gcdContent = gcdScroll.content
    gcdContent:SetWidth(CONTENT_W)

    BuildBarPanel(barContent)
    BuildGeneralPanel(generalContent)
    BuildGCDPanel(gcdContent)

    -- Bottom bar ---------------------------------------------------------------
    unlockBtn = Button(f, "", 128, 22, function()
        NCB.Bars:ToggleLock(not NCB.db.locked)
    end)
    unlockBtn:SetPoint("BOTTOMLEFT", 10, 12)

    local testBtn = Button(f, "Demo cast", 92, 22, function()
        if currentKey == "general" or currentKey == "gcd" then
            NCB.Bars:TestAll()
        else
            NCB.Bars:TestOne(currentKey)
        end
    end)
    testBtn:SetPoint("LEFT", unlockBtn, "RIGHT", 6, 0)

    local resetBtn = Button(f, "Reset this bar", 110, 22, function()
        if currentKey == "general" or currentKey == "gcd" then return end
        NCB.ResetBar(currentKey)
        NCB.Print(currentKey .. " bar reset to defaults.")
        NCB.RefreshOptions()
    end)
    resetBtn:SetPoint("LEFT", testBtn, "RIGHT", 6, 0)

    local copyBtn = Button(f, "Copy this look to every bar", 176, 22, function()
        if currentKey == "general" or currentKey == "gcd" then return end
        NCB.CopyLook(currentKey)
        NCB.Print("every bar now uses the " .. currentKey .. " bar's look.")
        NCB.RefreshOptions()
    end)
    copyBtn:SetPoint("LEFT", resetBtn, "RIGHT", 6, 0)

    local hint = Label(f, "|cff8cd2ff/ncast|r for commands", "GameFontDisableSmall", C.faint)
    hint:SetPoint("BOTTOMRIGHT", -12, 18)
    hint:SetJustifyH("RIGHT")

    f.bottomButtons = { reset = resetBtn, copy = copyBtn }

    -- HookScript, NOT SetScript: this window already has an OnShow handler set
    -- further up (the guard that stops a drag left running when the window is
    -- hidden mid-move). SetScript would throw it away silently. Checked by
    -- dragcheck.js HOOKKILL.
    f:HookScript("OnShow", function() NCB.RefreshOptions() end)
    -- HookScript, NOT SetScript: this window already has an OnHide handler set
    -- further up (the guard that stops a drag left running when the window is
    -- hidden mid-move). SetScript would throw it away silently. Checked by
    -- dragcheck.js HOOKKILL.
    f:HookScript("OnHide", function()
        if mediaPopup then mediaPopup:Hide() end
    end)

    SelectTab("player")

    -- CreateFrame hands back a *shown* frame, so without this the first /ncast would
    -- toggle the brand new window straight back off.
    f:Hide()
end

--------------------------------------------------------------------------------
-- Refresh
--------------------------------------------------------------------------------
RelayoutAll = function()
    if currentKey == "general" then
        local h = generalCol:Layout()
        generalContent:SetHeight(h + 12)
        generalScroll:UpdateBar()
    elseif currentKey == "gcd" then
        local h = gcdCol:Layout()
        gcdContent:SetHeight(h + 12)
        gcdScroll:UpdateBar()
    else
        local h = math.max(leftCol:Layout(), rightCol:Layout())
        barContent:SetHeight(h + 12)
        barScroll:UpdateBar()
    end
end

function NCB.RefreshOptions()
    if not window or not NCB.db then return end

    local list = (currentKey == "general") and generalWidgets
                 or (currentKey == "gcd") and gcdWidgets
                 or barWidgets
    for _, w in ipairs(list) do
        if w.Refresh then w.Refresh() end
    end

    if unlockBtn then
        unlockBtn:SetLabel(NCB.db.locked and "Unlock bars" or "Lock bars")
    end
    if window.bottomButtons then
        -- Reset and copy-look act on a cast bar's config; neither tab has one.
        local usable = (currentKey ~= "general" and currentKey ~= "gcd")
        window.bottomButtons.reset:SetAlpha(usable and 1 or 0.35)
        window.bottomButtons.copy:SetAlpha(usable and 1 or 0.35)
    end

    RelayoutAll()
end

--------------------------------------------------------------------------------
-- Move bar
--
-- Placing things means dragging boxes that the settings window is usually sitting on
-- top of, so the window had to be shoved aside first and dragged back after. The
-- window gets out of the way on its own now: unlocking hides it and puts up a small
-- bar instead, and locking brings it back exactly where it was.
--
-- It is deliberately not a saved position. It moves if it is in the way, and starts
-- near the top of the screen next time; persisting it would mean a new saved
-- variable, and a setting nobody would ever go looking for.
--------------------------------------------------------------------------------
local moveBar

local function BuildMoveBar()
    local f = CreateFrame("Frame", "nugsCastBarsMoveBar", UIParent)
    f:SetSize(238, 78)
    f:SetPoint("TOP", UIParent, "TOP", 0, -60)
    f:SetFrameStrata("DIALOG")
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:EnableMouse(true)
    -- Dragging, from the shared nugsMove.lua. This bar is the likeliest frame in
    -- the addon to be hidden mid-move: the settings window hides it the instant it
    -- opens, and a frame hidden between StartMoving and StopMovingOrSizing is never
    -- given OnDragStop.
    NCB.InstallMove(f, { label = "the move bar" })
    Backdrop(f, C.bg, 1)

    -- Storm-blue edge, so a floating bar reads as sitting on top of the world rather
    -- than being part of it. nugsCooldownPulse gets the same from its PopupChrome
    -- helper; this file has no such helper, so it is drawn here.
    for _, p in ipairs({ { "TOPLEFT", "TOPRIGHT", "h" }, { "BOTTOMLEFT", "BOTTOMRIGHT", "h" },
                         { "TOPLEFT", "BOTTOMLEFT", "v" }, { "TOPRIGHT", "BOTTOMRIGHT", "v" } }) do
        local edge = f:CreateTexture(nil, "OVERLAY")
        edge:SetPoint(p[1]); edge:SetPoint(p[2])
        if p[3] == "h" then edge:SetHeight(1) else edge:SetWidth(1) end
        edge:SetColorTexture(0.35, 0.72, 1.00, 0.55)
    end

    local title = Label(f, "Placing your cast bars", "GameFontNormal", C.accent)
    title:SetPoint("TOPLEFT", 10, -9)

    local hint = Label(f, "Drag each bar to where you want it.", "GameFontDisableSmall", C.faint)
    hint:SetPoint("TOPLEFT", 10, -28)

    -- Lock is the way out of this state, so it is first and it is the wide one.
    local lockBtn = Button(f, "Lock bars", 110, 22, function()
        NCB.Bars:ToggleLock(true)
    end)
    lockBtn:SetPoint("BOTTOMLEFT", 10, 10)

    local extra0 = Button(f, "Demo cast", 92, 22, function()
        NCB.Bars:TestAll()
    end)
    extra0:SetPoint("LEFT", lockBtn, "RIGHT", 6, 0)

    -- Escape locks rather than just dismissing the bar. Hiding it while things were
    -- still unlocked would leave the state with nothing on screen to end it.
    ListenForKeys(f)
    f:SetScript("OnKeyDown", function(self, key)
        if key == "ESCAPE" and not InCombatLockdown() then
            SafePropagate(self, false)
            NCB.Bars:ToggleLock(true)
        else
            SafePropagate(self, true)
        end
    end)

    return f
end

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
        moveBar = moveBar or BuildMoveBar()
        SafePropagate(moveBar, true)
        moveBar:Show()
    else
        if moveBar then moveBar:Hide() end
        if windowWasOpen then
            windowWasOpen = false
            if window then window:Show() end
        end
    end
end

-- Builds the window once and hooks it once. Hooked here rather than inside
-- BuildWindow because moveBar is declared in this block: a closure written above its
-- declaration would bind to a nil global instead, silently, until somebody clicked.
--
-- The two hooks keep the pair consistent whichever one the player acts on. Opening
-- settings while unlocked should not leave two lock buttons on screen, and closing
-- settings while unlocked should put the bar back rather than leaving the state with
-- no way out of it.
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
-- The settings window closes and the anchor locks the moment a fight starts.
--
-- Not because anything here would be blocked: none of these windows touch a secure
-- frame, so nothing throws "action blocked" the way an addon driving action bars
-- does. The reason is that both states put FAKE data on screen - an unlocked anchor fills every bar with a preview cast - and
-- sample data during a real pull is worse than none, because it cannot be told apart
-- from the real thing.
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
        -- as a fight starts is precisely the wrong moment - it would read as a window
        -- popping open on every pull.
        windowWasOpen = false
        NCB.Bars:SetLocked(true)
        NCB.OnLockChanged(true)
        if NCB.RefreshOptions then NCB.RefreshOptions() end
    end
    if window and window:IsShown() then window:Hide() end
end)

function NCB.ToggleOptions()
    EnsureWindow()
    if window:IsShown() then
        window:Hide()
    else
        window:Show()
    end
end

--------------------------------------------------------------------------------
-- A stub in the Blizzard settings list so the addon is findable there; the real
-- controls live in our own window, which stays movable.
--------------------------------------------------------------------------------
function NCB.InitOptions()
    if not (Settings and Settings.RegisterCanvasLayoutCategory) then return end

    local panel = CreateFrame("Frame")
    panel.name = "nugsCastBars"

    local title = panel:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", 16, -16)
    title:SetText("nugsCastBars")

    local note = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    note:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -8)
    note:SetPoint("RIGHT", panel, "RIGHT", -16, 0)
    note:SetJustifyH("LEFT")
    note:SetText("Cast bars for you, your target, your focus, your pet and bosses." ..
        "\n\nAll settings live in the nugsCastBars window - open it with the button below or with |cffffd479/ncast|r.")

    local open = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
    open:SetSize(220, 24)
    open:SetPoint("TOPLEFT", note, "BOTTOMLEFT", 0, -16)
    open:SetText("Open nugsCastBars options")
    open:SetScript("OnClick", function()
        if SettingsPanel and SettingsPanel:IsShown() then HideUIPanel(SettingsPanel) end
        EnsureWindow()
        window:Show()
    end)

    local category = Settings.RegisterCanvasLayoutCategory(panel, "nugsCastBars")
    category.ID = "nugsCastBars"
    Settings.RegisterAddOnCategory(category)
end
