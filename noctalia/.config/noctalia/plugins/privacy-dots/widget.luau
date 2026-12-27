--!nonstrict

local CHECK_SCRIPT = "/home/cup/.config/noctalia/plugins/privacy-dots/check-privacy.sh"

-- Kanagawa Wave semantic privacy dot colors
local COLOR_CAMERA = "#98bb6c" -- Spring Green
local COLOR_MIC    = "#e6c384" -- Carp Yellow / Amber
local COLOR_SCREEN = "#e46876" -- Wave Red

local prevCam = false
local prevMic = false
local prevScreen = false
local initialized = false

local function peekBarBriefly()
    -- Drop the auto-hidden island down for 3s when a new privacy stream starts.
    noctalia.runAsync({
        "bash",
        "-c",
        "noctalia msg bar-auto-hide-set off default && sleep 3 && noctalia msg bar-auto-hide-set on default",
    })
end

local function renderDots(cam: boolean, mic: boolean, screen: boolean, tooltip: string)
    local newlyActivated = (cam and not prevCam) or (mic and not prevMic) or (screen and not prevScreen)
    if initialized and newlyActivated then
        peekBarBriefly()
    end
    prevCam = cam
    prevMic = mic
    prevScreen = screen
    initialized = true

    local dots = {}
    if cam then
        table.insert(dots, ui.box({ width = 8, height = 8, radius = 4, fill = COLOR_CAMERA }))
    end
    if mic then
        table.insert(dots, ui.box({ width = 8, height = 8, radius = 4, fill = COLOR_MIC }))
    end
    if screen then
        table.insert(dots, ui.box({ width = 8, height = 8, radius = 4, fill = COLOR_SCREEN }))
    end

    if #dots == 0 then
        barWidget.setVisible(false)
        return
    end

    barWidget.setVisible(true)
    barWidget.setTooltip(tooltip ~= "" and tooltip or "Privacy Active")
    barWidget.render(ui.row({ gap = 6, align = "center", padding = 2 }, dots))
end

function update()
    noctalia.setUpdateInterval(1500)
    noctalia.runAsync({ CHECK_SCRIPT }, function(result)
        if not result or result.exitCode ~= 0 or not result.stdout then
            barWidget.setVisible(false)
            return
        end

        local line = string.gsub(result.stdout, "[\r\n]+$", "")
        local camStr, micStr, screenStr, tooltip = string.match(line, "^(%d)|(%d)|(%d)|(.*)$")
        renderDots(camStr == "1", micStr == "1", screenStr == "1", tooltip or "")
    end)
end
