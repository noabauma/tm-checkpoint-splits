/*
 * Clean HUD for Maniaplanet 4: hide the race HUD (chrono, speedometer, ...) but keep the
 * checkpoint times popping up.
 *
 * Numpad * hides the whole interface, checkpoint times included. Maniaplanet's UI config also has
 * a separate switch for every HUD element (CGamePlaygroundUIConfig::OverlayHide*), the same ones a
 * game mode script sets through its UIManager. This file turns the ticked ones on, on every UI
 * config the playground has plus the client-side ManiaApp one, and re-applies them every frame in
 * case a mode script writes them back. Turning it off gives back exactly the switches it turned on.
 *
 * The switch for the game's checkpoint time (OverlayHideCheckPointTime) is not part of Clean HUD.
 * It is set here as well, but follows Popup.as, which draws its own pop-up in that one's place.
 */
#if MP4

namespace CleanHud
{
    [Setting category="Clean HUD" name="Hide the HUD but keep checkpoint times" description="Hides the HUD elements ticked below; checkpoint times still pop up. Before tmrl training, turn this off and also the overlay itself (Plugins menu, Checkpoint Split Overlay): the agent was trained on frames that show the game's own HUD."]
    bool enabled = true;

    [Setting category="Clean HUD" name="Hide the chrono (running race time)"]
    bool hideChrono = true;

    [Setting category="Clean HUD" name="Hide speed and distance"]
    bool hideSpeedAndDist = true;

    [Setting category="Clean HUD" name="Hide personal best and rank"]
    bool hidePbAndRank = true;

    [Setting category="Clean HUD" name="Hide position"]
    bool hidePosition = true;

    [Setting category="Clean HUD" name="Hide map info"]
    bool hideMapInfo = true;

    [Setting category="Clean HUD" name="Hide opponents info"]
    bool hideOpponentsInfo = true;

    [Setting category="Clean HUD" name="Hide checkpoint list"]
    bool hideCheckPointList = true;

    [Setting category="Clean HUD" name="Hide lap counter"]
    bool hideMultilapInfos = true;

    [Setting category="Clean HUD" name="Hide round scores"]
    bool hideRoundScores = true;

    [Setting category="Clean HUD" name="Hide time-limit countdown"]
    bool hideCountdown = true;

    [Setting category="Clean HUD" name="Hide 3-2-1-Go"]
    bool hide321Go = false;

    [Setting category="Clean HUD" name="Hide notices"]
    bool hideNotices = false;

    [Setting category="Clean HUD" name="Hide chat"]
    bool hideChat = false;

    const uint COUNT = 14;
    const uint CHECKPOINT_TIME = 13;
    array<string> NAMES = {
        "chrono", "speed and distance", "personal best and rank", "position", "map info",
        "opponents info", "checkpoint list", "lap counter", "round scores", "time-limit countdown",
        "3-2-1-Go", "notices", "chat", "the game's own checkpoint time"
    };

    bool restoring = false;

    bool Wants(uint b)
    {
        if (restoring)
        {
            return false;
        }
        if (b == CHECKPOINT_TIME)
        {
            return Popup::ReplacesGamePopup();
        }
        if (!enabled)
        {
            return false;
        }
        switch (b)
        {
            case 0: return hideChrono;
            case 1: return hideSpeedAndDist;
            case 2: return hidePbAndRank;
            case 3: return hidePosition;
            case 4: return hideMapInfo;
            case 5: return hideOpponentsInfo;
            case 6: return hideCheckPointList;
            case 7: return hideMultilapInfos;
            case 8: return hideRoundScores;
            case 9: return hideCountdown;
            case 10: return hide321Go;
            case 11: return hideNotices;
            case 12: return hideChat;
        }
        return false;
    }

    bool Get(CGamePlaygroundUIConfig@ ui, uint b)
    {
        switch (b)
        {
            case 0: return ui.OverlayHideChrono;
            case 1: return ui.OverlayHideSpeedAndDist;
            case 2: return ui.OverlayHidePersonnalBestAndRank;
            case 3: return ui.OverlayHidePosition;
            case 4: return ui.OverlayHideMapInfo;
            case 5: return ui.OverlayHideOpponentsInfo;
            case 6: return ui.OverlayHideCheckPointList;
            case 7: return ui.OverlayHideMultilapInfos;
            case 8: return ui.OverlayHideRoundScores;
            case 9: return ui.OverlayHideCountdown;
            case 10: return ui.OverlayHide321Go;
            case 11: return ui.OverlayHideNotices;
            case 12: return ui.OverlayHideChat;
            case CHECKPOINT_TIME: return ui.OverlayHideCheckPointTime;
        }
        return false;
    }

    void Set(CGamePlaygroundUIConfig@ ui, uint b, bool hide)
    {
        switch (b)
        {
            case 0: ui.OverlayHideChrono = hide; break;
            case 1: ui.OverlayHideSpeedAndDist = hide; break;
            case 2: ui.OverlayHidePersonnalBestAndRank = hide; break;
            case 3: ui.OverlayHidePosition = hide; break;
            case 4: ui.OverlayHideMapInfo = hide; break;
            case 5: ui.OverlayHideOpponentsInfo = hide; break;
            case 6: ui.OverlayHideCheckPointList = hide; break;
            case 7: ui.OverlayHideMultilapInfos = hide; break;
            case 8: ui.OverlayHideRoundScores = hide; break;
            case 9: ui.OverlayHideCountdown = hide; break;
            case 10: ui.OverlayHide321Go = hide; break;
            case 11: ui.OverlayHideNotices = hide; break;
            case 12: ui.OverlayHideChat = hide; break;
            case CHECKPOINT_TIME: ui.OverlayHideCheckPointTime = hide; break;
        }
    }

    // Per UI config: the switches this plugin turned on (they were off before), as bit masks.
    array<uint> playgroundForced;   // indexed like CurrentPlayground.UIConfigs
    uint clientForced = 0;          // the client-side ManiaApp UI config
    uint lastConfigCount = uint(-1);
    bool reportedFight = false;

    void Update()
    {
        auto app = GetApp();
        auto playground = app.CurrentPlayground;
        if (playground is null)
        {
            // Between maps: the next playground comes with fresh UI configs.
            playgroundForced.Resize(0);
            lastConfigCount = uint(-1);
            reportedFight = false;
            return;
        }

        uint n = playground.UIConfigs.Length;
        while (playgroundForced.Length < n)
        {
            playgroundForced.InsertLast(0);
        }
        if (n != lastConfigCount)
        {
            lastConfigCount = n;
            Splits::Log("Clean HUD: the playground has " + n + " UI configs" + ClientUiNote(app, playground));
        }

        for (uint i = 0; i < n; i++)
        {
            CGamePlaygroundUIConfig@ ui = playground.UIConfigs[i];
            if (ui !is null)
            {
                playgroundForced[i] = Apply(ui, playgroundForced[i], "UI config " + i);
            }
        }

        CGamePlaygroundUIConfig@ clientUi = SeparateClientUi(app, playground);
        if (clientUi !is null)
        {
            clientForced = Apply(clientUi, clientForced, "the client-side UI config");
        }
    }

    // Puts the wanted switches on one config. Returns the updated mask of switches this plugin owns there.
    uint Apply(CGamePlaygroundUIConfig@ ui, uint forced, const string &in label)
    {
        uint turnedOn = 0;
        uint foughtBack = 0;
        for (uint b = 0; b < COUNT; b++)
        {
            uint bit = uint(1) << b;
            if (Wants(b))
            {
                if (!Get(ui, b))
                {
                    Set(ui, b, true);
                    if ((forced & bit) == 0)
                    {
                        turnedOn |= bit;
                    }
                    else
                    {
                        foughtBack |= bit;   // the game showed it again after we hid it
                    }
                    forced |= bit;
                }
            }
            else if ((forced & bit) != 0)
            {
                Set(ui, b, false);   // hand the element back to the game
                forced &= ~bit;
            }
        }
        if (turnedOn != 0)
        {
            Splits::Log("Clean HUD: hid " + Names(turnedOn) + " on " + label);
        }
        if (foughtBack != 0 && !reportedFight)
        {
            reportedFight = true;
            Splits::Log("Clean HUD: the game mode keeps showing " + Names(foughtBack) + " on " + label + " again; re-hiding it every frame");
        }
        return forced;
    }

    // Gives back everything this plugin hid (used when the plugin is disabled or unloaded).
    void RestoreAll()
    {
        restoring = true;
        Update();
        restoring = false;
    }

    // The client-side ManiaApp UI config, unless it is one of the playground's own configs.
    CGamePlaygroundUIConfig@ SeparateClientUi(CGameCtnApp@ app, CGamePlayground@ playground)
    {
        auto network = app.Network;
        if (network is null || network.ClientManiaAppPlayground is null)
        {
            return null;
        }
        CGamePlaygroundUIConfig@ ui = network.ClientManiaAppPlayground.ClientUI;
        if (ui is null)
        {
            return null;
        }
        for (uint i = 0; i < playground.UIConfigs.Length; i++)
        {
            if (playground.UIConfigs[i] is ui)
            {
                return null;
            }
        }
        return ui;
    }

    string ClientUiNote(CGameCtnApp@ app, CGamePlayground@ playground)
    {
        auto network = app.Network;
        if (network is null || network.ClientManiaAppPlayground is null
            || network.ClientManiaAppPlayground.ClientUI is null)
        {
            return ", no client-side UI config";
        }
        if (SeparateClientUi(app, playground) is null)
        {
            return ", the client-side UI config is one of them";
        }
        return ", plus a separate client-side UI config";
    }

    string Names(uint mask)
    {
        array<string> parts;
        for (uint b = 0; b < COUNT; b++)
        {
            if ((mask & (uint(1) << b)) != 0)
            {
                parts.InsertLast(NAMES[b]);
            }
        }
        return Text::Join(parts, ", ");
    }
}

#endif
