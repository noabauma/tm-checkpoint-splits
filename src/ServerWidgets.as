/*
 * Diagnostics: save what a server shows on screen, to find out where its records are.
 *
 * ServerRecords.as looks for your entry in the server's records list, but how a list looks
 * depends on the server's controller software. This saves the server's widgets as text files, so
 * that they can be inspected:
 *   - on a server, once about 20 s after a map loads and once just after your first finish there
 *     (at most MAX_AUTO times per plugin load, and never while you are driving), and
 *   - when the button in the Comparison settings tab is pressed.
 * Files: PluginStorage/CheckpointSplits/server_widgets/<time>_<map uid>/
 */
#if MP4

namespace ServerWidgets
{
    [Setting name="Save the server's widgets for debugging" category="General" description="On servers, saves what the server shows (records lists, checkpoint widgets) to the plugin's storage folder a few times, to find where the server's local records are."]
    bool autoSave = false;

    const uint MAX_AUTO = 6;
    const uint MAX_LINES = 8000;
    uint autoSaved = 0;

    string mapUid = "";
    uint64 mapLoadedAt = 0;
    bool savedAfterLoad = false;
    bool savedAfterFinish = false;
    uint64 finishedAt = 0;       // your first finish on this map; 0 = none, or saved already
    string lastFolder = "";

    bool OnServer()
    {
        auto app = GetApp();
        return app.PlaygroundScript is null && app.CurrentPlayground !is null;
    }

    void Update()
    {
        if (!autoSave || autoSaved >= MAX_AUTO || Splits::mapUid == "" || !OnServer())
        {
            return;
        }
        if (Splits::mapUid != mapUid)
        {
            mapUid = Splits::mapUid;
            mapLoadedAt = Time::Now;
            savedAfterLoad = false;
            savedAfterFinish = false;
            finishedAt = 0;
        }
        bool loadedLongAgo = !savedAfterLoad && Time::Now - mapLoadedAt > 20000;
        bool finishedJustNow = finishedAt != 0 && Time::Now - finishedAt > 1000;
        if ((!loadedLongAgo && !finishedJustNow) || Splits::IsDriving())
        {
            return;
        }
        autoSaved++;
        savedAfterLoad = true;
        if (finishedJustNow)
        {
            finishedAt = 0;
            savedAfterFinish = true;
        }
        Snapshot(finishedJustNow ? "just after your first finish on this map" : "some time after the map loaded");
    }

    // Called by Splits when you cross the finish line.
    void OnFinish()
    {
        if (!savedAfterFinish && finishedAt == 0)
        {
            finishedAt = Time::Now;
        }
    }

    void Snapshot(const string &in reason)
    {
        uint64 startedAt = Time::Now;
        auto app = GetApp();
        string folder = IO::FromStorageFolder("server_widgets/" + Time::FormatString("%Y%m%d-%H%M%S")
                                              + "_" + Splits::mapUid + "/");
        auto sp = Splits::GetScriptPlayer();
        string login = (sp !is null && sp.User !is null) ? sp.User.Login : "";

        array<string> summary;
        summary.InsertLast("reason: " + reason);
        summary.InsertLast("map: " + Splits::mapName + " (" + Splits::mapUid + ")");
        auto network = app.Network;
        if (network !is null)
        {
            auto serverInfo = cast<CGameCtnNetServerInfo>(network.ServerInfo);
            if (serverInfo !is null)
            {
                summary.InsertLast("server: " + Text::StripFormatCodes(string(serverInfo.ServerName)) + " (" + serverInfo.ServerLogin
                                   + "), mode " + string(serverInfo.ModeName));
            }
        }
        summary.InsertLast("solo game mode running here: " + (app.PlaygroundScript !is null ? "yes" : "no (server)"));
        if (sp !is null && sp.User !is null)
        {
            summary.InsertLast("you: " + Text::StripFormatCodes(string(sp.User.Name)) + " (" + login + ")");
        }
        summary.InsertLast("your splits this run: " + JoinInts(Splits::runSplits));
        for (uint i = 0; i < Splits::runs.Length && i < 5; i++)
        {
            summary.InsertLast("known run: " + Splits::runs[i].time + " ms, splits " + JoinInts(Splits::runs[i].cps));
        }
        summary.InsertLast("read from the server's lists: local " + ServerRecords::localTime + ", dedi " + ServerRecords::dediTime
                           + ", other " + ServerRecords::otherLists);

        auto playground = app.CurrentPlayground;
        CGamePlaygroundInterface@ screen = null;
        if (playground !is null)
        {
            @screen = playground.Interface;
        }
        auto raceScreen = cast<CTrackManiaRaceInterface>(screen);
        if (raceScreen !is null)
        {
            summary.InsertLast("the engine's own checkpoint texts: \"" + raceScreen.CheckPointInfo_TimeText0 + "\", \""
                               + raceScreen.CheckPointInfo_OffsetTimeText0 + "\"");
        }
        summary.InsertLast("");

        if (screen !is null)
        {
            if (screen.ManialinkPage !is null)
            {
                SaveTree(folder + "server_pages.txt", "pages sent by the server", screen.ManialinkPage, login, summary);
            }
            if (screen.InterfaceRoot !is null)
            {
                SaveTree(folder + "interface.txt", "the whole race interface", screen.InterfaceRoot, login, summary);
            }
            SavePage(folder, "script_handler", screen.ManialinkScriptHandler, login, summary);
            SavePage(folder, "script_handler_basic", screen.ManialinkScriptHandlerBasic, login, summary);
        }
        if (network !is null)
        {
            SaveLayers(folder, "serverplugin", network.UIConfigMgr_ServerPlugin, login, summary);
            SaveLayers(folder, "rules", network.UIConfigMgr_Rules, login, summary);
        }
        if (playground !is null)
        {
            for (uint i = 0; i < playground.UIConfigs.Length; i++)
            {
                CGamePlaygroundUIConfig@ ui = playground.UIConfigs[i];
                if (ui is null)
                {
                    continue;
                }
                string page = string(ui.ManialinkPage);
                if (page.Length > 0)
                {
                    Write(folder + "uiconfig" + i + "_page.xml", page);
                    summary.InsertLast(Describe("uiconfig" + i + "_page", page, login));
                }
                for (uint j = 0; j < ui.UILayers.Length; j++)
                {
                    SaveLayer(folder, "uiconfig" + i + "_layer" + j, ui.UILayers[j], login, summary);
                }
            }
        }
        if (network !is null && network.ClientManiaAppPlayground !is null)
        {
            auto maniaApp = network.ClientManiaAppPlayground;
            for (uint j = 0; j < maniaApp.UILayers.Length; j++)
            {
                SaveLayer(folder, "maniaapp_layer" + j, maniaApp.UILayers[j], login, summary);
            }
        }

        summary.InsertLast("collected in " + (Time::Now - startedAt) + " ms");
        Write(folder + "summary.txt", Text::Join(summary, "\n"));
        lastFolder = folder;
        Splits::Log("saved the server's widgets (" + reason + ") in " + (Time::Now - startedAt) + " ms to " + folder);
    }

    void SaveLayers(const string &in folder, const string &in name, CGamePlaygroundUIConfigMgrScript@ mgr, const string &in login, array<string>@ summary)
    {
        if (mgr is null)
        {
            return;
        }
        for (uint i = 0; i < mgr.UILayers.Length; i++)
        {
            SaveLayer(folder, name + "_layer" + i, mgr.UILayers[i], login, summary);
        }
    }

    void SaveLayer(const string &in folder, const string &in name, CGameUILayer@ layer, const string &in login, array<string>@ summary)
    {
        if (layer is null)
        {
            return;
        }
        string page = layer.ManialinkPageUtf8;
        string info = name + " (attach \"" + layer.AttachId + "\", type " + int(layer.Type) + (layer.IsVisible ? ", visible)" : ", hidden)");
        summary.InsertLast(Describe(info, page, login));
        if (page.Contains("name=\"Lib_UI2:"))
        {
            return;     // the game mode's own HUD, the same on every server
        }
        Write(folder + name + ".xml", page);
        if (layer.LocalPage !is null && layer.LocalPage.MainFrame !is null)
        {
            Write(folder + name + "_labels.txt", DumpControls(layer.LocalPage.MainFrame, 0));
        }
    }

    void SavePage(const string &in folder, const string &in name, CGameManialinkScriptHandler@ handler, const string &in login, array<string>@ summary)
    {
        if (handler is null || handler.Page is null)
        {
            return;
        }
        string code = handler.Page.ScriptText;
        summary.InsertLast(Describe(name + " (url \"" + handler.Page.Url + "\")", code, login));
        Write(folder + name + "_script.txt", code);
        if (handler.Page.MainFrame !is null)
        {
            Write(folder + name + "_labels.txt", DumpControls(handler.Page.MainFrame, 0));
        }
    }

    void SaveTree(const string &in path, const string &in what, CControlContainer@ root, const string &in login, array<string>@ summary)
    {
        array<string> lines;
        DumpTree(root, 0, lines);
        string all = Text::Join(lines, "\n");
        Write(path, all);
        summary.InsertLast(Describe(what + " (" + lines.Length + " controls)", all, login));
    }

    // One summary line: size, telling words, and the start of the page.
    string Describe(const string &in name, const string &in page, const string &in login)
    {
        string lower = page.ToLower();
        array<string> hits;
        if (lower.Contains("record")) hits.InsertLast("record");
        if (lower.Contains("checkpoint")) hits.InsertLast("checkpoint");
        if (lower.Contains("local")) hits.InsertLast("local");
        if (lower.Contains("dedi")) hits.InsertLast("dedi");
        if (login != "" && page.Contains(login)) hits.InsertLast("your login");
        string head = page.Length > 160 ? page.SubStr(0, 160) : page;
        head = head.Replace("\r", " ").Replace("\n", " ");
        return name + ": " + page.Length + " chars"
               + (hits.Length > 0 ? ", mentions " + Text::Join(hits, "/") : "") + " | " + head;
    }

    // The interface's control tree, one line per control: class, id, visibility and text.
    void DumpTree(CControlContainer@ box, int depth, array<string>@ lines)
    {
        string indent = Text::Repeat("  ", depth);
        for (uint i = 0; i < box.Childs.Length && lines.Length < MAX_LINES; i++)
        {
            CControlBase@ control = box.Childs[i];
            if (control is null)
            {
                continue;
            }
            string line = indent + Reflection::TypeOf(control).Name;
            if (control.IdName != "")
            {
                line += " id=\"" + control.IdName + "\"";
            }
            if (control.IsHiddenExternal)
            {
                line += " (hidden)";
            }
            auto label = cast<CControlLabel>(control);
            auto button = cast<CControlButton>(control);
            if (label !is null)
            {
                line += " = \"" + string(label.Label) + "\"";
            }
            else if (button !is null)
            {
                line += " = \"" + string(button.Label) + "\"";
            }
            lines.InsertLast(line);
            auto inner = cast<CControlContainer>(control);
            if (inner !is null && depth < 20)
            {
                DumpTree(inner, depth + 1, lines);
            }
        }
    }

    // The same for a manialink page: ids, visibility and every label's current text.
    string DumpControls(CGameManialinkFrame@ frame, int depth)
    {
        string text = "";
        if (depth > 15)
        {
            return text;
        }
        string indent = Text::Repeat("  ", depth);
        for (uint i = 0; i < frame.Controls.Length; i++)
        {
            CGameManialinkControl@ control = frame.Controls[i];
            if (control is null)
            {
                continue;
            }
            auto label = cast<CGameManialinkLabel>(control);
            auto subFrame = cast<CGameManialinkFrame>(control);
            string line = indent + (subFrame !is null ? "frame" : (label !is null ? "label" : "control"));
            if (control.ControlId != "")
            {
                line += " id=\"" + control.ControlId + "\"";
            }
            if (!control.Visible)
            {
                line += " (hidden)";
            }
            if (label !is null)
            {
                line += " = \"" + string(label.Value) + "\"";
            }
            text += line + "\n";
            if (subFrame !is null)
            {
                text += DumpControls(subFrame, depth + 1);
            }
        }
        return text;
    }

    string JoinInts(const array<int> &in values)
    {
        array<string> parts;
        for (uint i = 0; i < values.Length; i++)
        {
            parts.InsertLast("" + values[i]);
        }
        return Text::Join(parts, ", ");
    }

    void Write(const string &in path, const string &in text)
    {
        string folder = path.SubStr(0, path.LastIndexOf("/") + 1);
        if (!IO::FolderExists(folder))
        {
            IO::CreateFolder(folder);
        }
        IO::File file;
        file.Open(path, IO::FileMode::Write);
        file.Write(text);
        file.Close();
    }
}

#endif
