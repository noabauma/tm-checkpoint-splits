/*
 * The checkpoint pop-up of the Maniaplanet build: your time, the difference, and in very small
 * print the time it is compared against. Its place and size are settings.
 *
 * The game's own pop-up has a fixed size, so it is taken off the screen and this one is drawn
 * instead. The game has two of them, and which one it uses depends on the game mode:
 *   - the engine's, part of the race interface. UI configs have a switch for it
 *     (OverlayHideCheckPointTime), which CleanHud.as sets along with the other HUD switches.
 *   - the page of the newer game modes, Lib_UI2:CheckpointTime. It also plays the checkpoint
 *     sounds, so it has to keep running: only the frame with its boxes is moved out of view.
 * The game gets its pop-up back while you spectate, when the overlay is switched off, and when
 * the plugin is unloaded.
 */
#if MP4

namespace Popup
{
    [Setting category="Pop-up" name="Height on the screen (%)" min=0 max=100 description="0 = bottom edge, 100 = top edge. The game's own checkpoint time sits at about 67."]
    int height = 33;

    [Setting category="Pop-up" name="Left to right (%)" min=0 max=100]
    int across = 50;

    [Setting category="Pop-up" name="Size (%)" min=20 max=200 description="100 = about the size of the game's own checkpoint time."]
    int size = 50;

    [Setting category="Pop-up" name="Show the time you are compared against (very small)"]
    bool showReference = true;

    [Setting category="Pop-up" name="Replace the game's own checkpoint time" description="Off: the game's own pop-up stays in its usual place and size, and this one adds only the difference."]
    bool replaceGamePopup = true;

    [Setting category="Pop-up" name="Show it even when the interface is hidden (numpad *)"]
    bool showWithoutInterface = true;

    // Sizes at 100 %, in the units of the game's own pages: the screen is 180 units high.
    const float BOX_WIDTH = 19;
    const float BOX_HEIGHT = 6;
    const float FONT = 5;
    const float LABEL_FONT = 3.2f;
    const float LABEL_FONT_MIN = 12;    // pixels; anything smaller is unreadable
    const uint64 SHOW_MS = 3000;

    const vec4 TEXT_COLOUR = vec4(1, 1, 1, 1);
    const vec4 TIME_COLOUR = vec4(0, 0, 0, .867);
    const vec4 LABEL_COLOUR = vec4(0, 0, 0, .55);
    const vec4 FASTER_COLOUR = vec4(0, .123, .822, .85);
    const vec4 SLOWER_COLOUR = vec4(.869, .117, .117, .85);
    const vec4 SAME_COLOUR = vec4(.5, .5, .5, .85);

    int font;
    string timeText;        // what was shown last
    string diffText;
    string referenceText;
    string lapText;
    uint64 hideAt = 0;
    uint64 previewUntil = 0;
    int lastSettings = -1;

    void Initialize()
    {
        font = nvg::LoadFont("Oswald-Regular.ttf");
    }

    void Show(const string &in time, const string &in diff, const string &in reference, const string &in lap)
    {
        timeText = time;
        diffText = diff;
        referenceText = reference;
        lapText = lap;
        hideAt = Time::Now + SHOW_MS;
    }

    // The game's own pop-up also goes away as soon as you restart.
    void Hide()
    {
        hideAt = 0;
    }

    void Render()
    {
        bool preview = SettingsJustChanged();
        if (!preview && Time::Now >= hideAt)
        {
            return;
        }
        bool interfaceVisible = UI::IsGameUIVisible();
        bool live = Splits::inGame && Time::Now < hideAt && (interfaceVisible || showWithoutInterface);
        if (!live && !preview)
        {
            return;
        }

        string time = timeText;
        string diff = diffText;
        string reference = referenceText;
        if (!live && diff == "")
        {
            time = "0:23.456";
            diff = "-0.123";
            reference = "vs PB 1:00.328";
        }
        if (!replaceGamePopup && interfaceVisible)
        {
            time = "";      // the game shows it
        }
        if (!showReference)
        {
            reference = "";
        }
        Draw(time, diff, lapText + (lapText != "" && reference != "" ? "   " : "") + reference);
    }

    // For a few seconds after the look was changed, so that you see the pop-up while you drag.
    bool SettingsJustChanged()
    {
        int settings = height + 101 * (across + 101 * (size + 201 * (showReference ? 1 : 0)));
        if (settings != lastSettings)
        {
            if (lastSettings >= 0)
            {
                previewUntil = Time::Now + SHOW_MS;
            }
            lastSettings = settings;
        }
        return Time::Now < previewUntil;
    }

    void Draw(const string &in time, const string &in diff, const string &in label)
    {
        float screenWidth = float(Display::GetWidth());
        float screenHeight = float(Display::GetHeight());
        if (screenWidth <= 0 || screenHeight <= 0)
        {
            return;     // the game window is minimised
        }
        float unit = Math::Min(screenHeight / 180, screenWidth / 320) * float(size) / 100;
        float labelFont = Math::Max(LABEL_FONT_MIN, LABEL_FONT * unit);

        // Whole pixels, or the edges of such small boxes look blurred.
        float boxHeight = Math::Round(BOX_HEIGHT * unit);
        float labelHeight = label != "" ? Math::Round(labelFont * 1.25f) : 0;
        int letters = Math::Max(8, Math::Max(time.Length, diff.Length));
        float boxWidth = Math::Round(BOX_WIDTH * unit * float(letters) / 8);
        float width = time != "" && diff != "" ? 2 * boxWidth : boxWidth;

        float left = Math::Round(screenWidth * float(across) / 100 - width / 2);
        float top = Math::Round(screenHeight * float(100 - height) / 100 - boxHeight / 2);
        left = Math::Clamp(left, 0.0f, screenWidth - width);
        top = Math::Clamp(top, 0.0f, screenHeight - boxHeight - labelHeight);

        nvg::FontFace(font);
        if (time != "")
        {
            Box(left, top, boxWidth, boxHeight, TIME_COLOUR, time, FONT * unit);
        }
        if (diff != "")
        {
            Box(left + width - boxWidth, top, boxWidth, boxHeight, DiffColour(diff), diff, FONT * unit);
        }
        if (label != "")
        {
            Box(left, top + boxHeight, width, labelHeight, LABEL_COLOUR, label, labelFont);
        }
    }

    void Box(float x, float y, float width, float height, const vec4 &in colour, const string &in text, float fontSize)
    {
        nvg::BeginPath();
        nvg::Rect(x, y, width, height);
        nvg::FillColor(colour);
        nvg::Fill();
        nvg::ClosePath();
        nvg::FontSize(fontSize);
        nvg::TextAlign(nvg::Align::Center | nvg::Align::Middle);
        nvg::FillColor(TEXT_COLOUR);
        nvg::Text(x + width / 2, y + height / 2, text);
    }

    vec4 DiffColour(const string &in diff)
    {
        if (diff.StartsWith("+")) return SLOWER_COLOUR;
        if (diff.StartsWith("-")) return FASTER_COLOUR;
        return SAME_COLOUR;
    }

    // ------------------------------------------------------------------ the game's own pop-up

    const float OUT_OF_VIEW = 400;      // units above the centre; the screen ends at 90
    uint64 nextLook = 0;
    bool replacing = false;     // as of this frame, also for CleanHud.as

    bool ReplacesGamePopup()
    {
        return pluginEnabled && replaceGamePopup && Splits::inGame && !Splits::IsSpectating();
    }

    void Update()
    {
        bool replace = ReplacesGamePopup();
        if (replace == replacing && Time::Now < nextLook)
        {
            return;
        }
        replacing = replace;
        // The game makes new pages for every map, not during a run. Looking through them takes a moment.
        nextLook = Time::Now + (Splits::IsDriving() ? 5000 : 500);
        MoveGamePopup(replace);
    }

    void GiveBack()
    {
        MoveGamePopup(false);
        replacing = false;
    }

    void MoveGamePopup(bool away)
    {
        CGameManialinkControl@ boxes = GamePopupBoxes();
        if (boxes !is null && IsAway(boxes) != away)
        {
            // The game mode moves only the frame around this one, so this one belongs at 0, 0.
            boxes.RelativePosition_V3 = vec2(0, away ? OUT_OF_VIEW : 0.0f);
        }
    }

    bool IsAway(CGameManialinkControl@ boxes)
    {
        return boxes.RelativePosition_V3.y > OUT_OF_VIEW / 2;
    }

    // The frame that holds the boxes of the game mode's checkpoint page; null if there is none.
    CGameManialinkControl@ GamePopupBoxes()
    {
        array<CGameUILayer@>@ pages = GameModePages();
        for (uint i = 0; i < pages.Length; i++)
        {
            CGameManialinkControl@ boxes = pages[i].LocalPage.GetFirstChild("Frame_WayPoint");
            if (boxes !is null)
            {
                return boxes;
            }
        }
        return null;
    }

    // On a server they belong to the client-side app, in solo to the UI config.
    array<CGameUILayer@>@ GameModePages()
    {
        array<CGameUILayer@>@ pages = array<CGameUILayer@>();
        auto app = GetApp();
        auto network = app.Network;
        if (network !is null && network.ClientManiaAppPlayground !is null)
        {
            auto maniaApp = network.ClientManiaAppPlayground;
            for (uint i = 0; i < maniaApp.UILayers.Length; i++)
            {
                AddPage(maniaApp.UILayers[i], pages);
            }
        }
        auto playground = app.CurrentPlayground;
        if (playground !is null)
        {
            for (uint i = 0; i < playground.UIConfigs.Length; i++)
            {
                CGamePlaygroundUIConfig@ ui = playground.UIConfigs[i];
                for (uint k = 0; ui !is null && k < ui.UILayers.Length; k++)
                {
                    AddPage(ui.UILayers[k], pages);
                }
            }
        }
        return pages;
    }

    void AddPage(CGameUILayer@ layer, array<CGameUILayer@>@ pages)
    {
        if (layer !is null && layer.LocalPage !is null && layer.LocalPage.MainFrame !is null)
        {
            pages.InsertLast(layer);
        }
    }

    // For the log: what became of the game mode's page, or which pages it has instead.
    string GamePopupNote()
    {
        CGameManialinkControl@ boxes = GamePopupBoxes();
        if (boxes !is null)
        {
            return "the game mode's own checkpoint page is " + (IsAway(boxes) ? "out of view" : "on screen");
        }
        array<CGameUILayer@>@ pages = GameModePages();
        array<string> names;
        for (uint i = 0; i < pages.Length && i < 40; i++)
        {
            string page = pages[i].ManialinkPageUtf8;
            names.InsertLast(PbReplay::Between(page.SubStr(0, Math::Min(page.Length, 300)), "name=\"", "\""));
        }
        return "the game mode has no checkpoint page of its own, only: " + Text::Join(names, ", ");
    }
}

#endif
