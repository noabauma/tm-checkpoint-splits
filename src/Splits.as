/*
 * Checkpoint splits for Maniaplanet 4 (Trackmania 2 Canyon, Stadium, Valley, Lagoon).
 *
 * The TM2020 build copies its two texts out of the game's own script UI
 * (UIModule_Race_Checkpoint). Maniaplanet draws checkpoint times natively, so there is no
 * such UI to read and this file computes the values itself. Popup.as puts them on screen:
 *
 *   race time  CTrackManiaScriptPlayer.CurRace.Checkpoints[i], the engine's own time for the
 *              i-th waypoint of the run (ms since the start), so it is exact rather than a
 *              clock sampled once per frame.
 *   diff       that time minus the same split of a reference run, picked by "Compare against":
 *                ghost     a ghost loaded in solo (DataFileMgr.Ghosts; each carries its splits)
 *                PB        your fastest run ever on this map. It comes from the replay the game
 *                          saves of it (PbReplay.as) or from a run this plugin saw you finish
 *                local,    your run on the server's leaderboard or on Dedimania. Those lists hold
 *                dedi      times only (ServerRecords.as, Dedi.as); the splits are taken from the
 *                          known run of yours with exactly that time
 *                session   your best since the map was loaded, which is what the game itself
 *                          compares against on a server
 *              The reference is fixed at the first checkpoint of a run, so the finish compares
 *              against the previous best even when the game updates its best in that frame.
 *
 * Your runs with their splits are kept between sessions, as one small JSON file per map in the
 * plugin's PluginStorage folder.
 *
 * What the engine does, as logged on Canyon (2026-11-29):
 *   - CurRace.Time is the LIVE race clock: -1 before the start, then counting up. It is not a
 *     finish time (treating it as one made every frame look like a finish).
 *   - CurRace.Checkpoints lists every waypoint of the run, the finish line included, and is
 *     emptied on restart. This file mirrors that list.
 *   - RaceState turns Finished in the frame the finish line is crossed, and the clock then stays
 *     on that waypoint's time. Menus can report Finished too (seen with no run at all), so a
 *     finish also requires the clock to sit on the last waypoint.
 */
#if MP4

enum CompareAgainst
{
    Automatic,
    BestRunThisSession,
    PersonalBest,
    LocalRecord,
    DediRecord
}

namespace Splits
{
    [Setting name="Compare against" category="General" description="Automatic: on a server the faster of your local record and your Dedimania record; if you have neither, your best run since the map was loaded. In solo the loaded ghost, otherwise your personal best. PersonalBest: your fastest run ever on this map. LocalRecord / DediRecord: always that one. BestRunThisSession: your best since the map was loaded. If the checkpoint times of a record are not known, your personal best is used instead."]
    CompareAgainst compareAgainst = CompareAgainst::Automatic;

    [Setting name="Log checkpoint events" category="General" description="Write every checkpoint, finish and new personal best to the Openplanet log."]
    bool logEvents = true;

    class Run
    {
        int time = 0;     // finish time in ms
        array<int> cps;   // waypoint times in ms, the finish line last
    }

    class Reference
    {
        string kind;      // what the diff is against: "local", "dedi", "session", "PB" or "ghost"
        string name;      // whose ghost; for the log and the settings tab only
        Run@ run;

        string Label()
        {
            return kind + " " + FormatTime(run.time);
        }

        string FullLabel()
        {
            return Label() + (name != "" ? " (" + name + ")" : "");
        }
    }

    const uint MAX_RUNS = 40;

    bool inGame = false;

    bool mapLoaded = false;
    bool popupLogged = false;
    string mapUid = "";          // "" also for a map that was never saved
    string mapName = "";

    array<Run@> runs;            // your known runs on this map, fastest first; kept between sessions
    Run@ sessionBest = null;     // your best run since this map was loaded

    uint selectedGhostId = 0;    // MwId value of the ghost picked in the settings; 0 = fastest
    uint lastGhostCount = uint(-1);

    array<int> runSplits;        // mirror of CurRace.Checkpoints for the run in progress
    Reference@ runReference = null;
    bool runSynced = false;      // false until the first frame on a map has been taken over
    bool finishHandled = false;
    int lastShownTime = -1;
    int lastRaceState = -1;
    int lapStart = 0;            // when the current lap began; 0 = this is the first one
    int lapsDone = 0;

    CTrackManiaScriptPlayer@ GetScriptPlayer()
    {
        auto app = GetApp();
        if (app is null || app.RootMap is null) return null;
        auto playground = app.CurrentPlayground;
        if (playground is null || playground.GameTerminals.Length < 1) return null;
        auto terminal = playground.GameTerminals[0];
        if (terminal is null) return null;
        // ControlledPlayer, as in the TM2020 build: your own car, never one you are spectating.
        auto player = cast<CTrackManiaPlayer>(terminal.ControlledPlayer);
        if (player is null) return null;
        return player.ScriptAPI;
    }

    // Watching someone else. The game's HUD, its checkpoint times included, is about them then.
    bool IsSpectating()
    {
        auto playground = GetApp().CurrentPlayground;
        if (playground is null || playground.GameTerminals.Length < 1 || playground.GameTerminals[0] is null)
        {
            return false;
        }
        auto terminal = playground.GameTerminals[0];
        return terminal.GUIPlayer !is null && terminal.GUIPlayer !is terminal.ControlledPlayer;
    }

    bool IsDriving()
    {
        auto sp = GetScriptPlayer();
        return sp !is null && sp.RaceState == CTrackManiaScriptPlayer::ERaceState::Running;
    }

    void Update()
    {
        if (GetApp().CurrentPlayground is null)
        {
            // Between maps or in the menu. Forget the map, so that everything starts afresh even
            // if the same map comes next, e.g. on another server with its own records.
            mapLoaded = false;
            mapUid = "";
            inGame = false;
            return;
        }
        auto sp = GetScriptPlayer();
        if (sp is null || sp.CurRace is null)
        {
            inGame = false;
            return;
        }
        inGame = true;

        // The map cannot change during a run.
        if (!mapLoaded || sp.RaceState != CTrackManiaScriptPlayer::ERaceState::Running)
        {
            auto map = GetApp().RootMap;
            string uid = (map.MapInfo !is null) ? map.MapInfo.MapUid : map.EdChallengeId;
            if (!mapLoaded || uid != mapUid)
            {
                LoadMap(uid, string(map.MapName));
            }
        }

        int raceState = int(sp.RaceState);
        if (raceState != lastRaceState)
        {
            Log("race state " + RaceStateName(lastRaceState) + " -> " + RaceStateName(raceState) + Details(sp));
            lastRaceState = raceState;
        }

        auto race = sp.CurRace;
        bool isFinished = sp.RaceState == CTrackManiaScriptPlayer::ERaceState::Finished;

        // First frame on this map (the plugin may have been loaded mid-run), or a restart, which
        // empties the engine's list: take the list over as it is, without showing anything.
        if (!runSynced || race.Checkpoints.Length < runSplits.Length)
        {
            if (!runSynced)
            {
                // A run that was already over when we started watching is not a new finish.
                finishHandled = isFinished;
            }
            lastShownTime = -1;
            lapStart = 0;
            lapsDone = int(sp.CurrentNbLaps);
            Popup::Hide();
            @runReference = null;
            runSplits.Resize(0);
            for (uint i = 0; i < race.Checkpoints.Length; i++)
            {
                runSplits.InsertLast(race.Checkpoints[i]);
            }
            runSynced = true;
        }

        // Waypoints crossed since the previous frame (in practice at most one).
        bool crossed = false;
        while (runSplits.Length < race.Checkpoints.Length)
        {
            runSplits.InsertLast(race.Checkpoints[runSplits.Length]);
            crossed = true;
        }
        if (crossed)
        {
            // Pick the reference once per run, at a checkpoint and never at the finish line: in the
            // finish frame the game may already have stored this very run as your best.
            if (runReference is null && !isFinished)
            {
                LookAtGameBest(sp);
                @runReference = FindReference();
            }
            uint i = runSplits.Length - 1;
            ShowSplit(isFinished ? "finish" : "split " + (i + 1), i, runSplits[i], isFinished, sp);
        }
        int laps = int(sp.CurrentNbLaps);
        if (laps > lapsDone && runSplits.Length > 0)
        {
            lapStart = runSplits[runSplits.Length - 1];     // the waypoint that ended the lap
        }
        lapsDone = laps;

        // Finish: Finished, and the clock stopped on the last waypoint (the finish line).
        if (!isFinished)
        {
            finishHandled = false;
        }
        else if (!finishHandled && runSplits.Length > 0 && race.Time > 0
                 && race.Time == runSplits[runSplits.Length - 1])
        {
            finishHandled = true;
            OnFinish(race.Time, sp);
        }
    }

    // Dedimania is asked only when its times are needed.
    void AskDedimania()
    {
        if (inGame && (compareAgainst == CompareAgainst::DediRecord
            || (compareAgainst == CompareAgainst::Automatic && ServerRecords::ShowsNoDedi())))
        {
            Dedi::Need();
        }
    }

    // The reference run's time at the same point: waypoint i, or the finish line.
    bool ReferenceTime(uint i, bool finishLine, int &out refTime)
    {
        refTime = 0;
        if (runReference is null)
        {
            return false;
        }
        Run@ run = runReference.run;
        if (finishLine && (run.cps.Length == 0 || run.cps.Length == runSplits.Length))
        {
            refTime = run.time;
            return refTime > 0;
        }
        // (A finish after a different number of waypoints means another number of laps.)
        if (i < run.cps.Length)
        {
            refTime = run.cps[i];
            return true;
        }
        return false;
    }

    void ShowSplit(const string &in what, uint i, int time, bool finishLine, CTrackManiaScriptPlayer@ sp)
    {
        int refTime;
        bool hasRef = ReferenceTime(i, finishLine, refTime);
        string diff = hasRef ? FormatDiff(time - refTime) : "";
        Popup::Show(FormatTime(time), diff, hasRef ? "vs " + runReference.Label() : "",
                    lapStart > 0 ? "lap " + FormatTime(time - lapStart) : "");
        lastShownTime = time;
        Log(what + " " + FormatTime(time) + (hasRef ? " (" + diff + " vs " + runReference.FullLabel() + ")" : " (no reference split)") + Details(sp));
    }

    void OnFinish(int time, CTrackManiaScriptPlayer@ sp)
    {
        // The finish line is the run's last waypoint, so its split has normally been shown already.
        if (lastShownTime != time)
        {
            ShowSplit("finish", runSplits.Length - 1, time, true, sp);
        }

        if (sp.Score !is null && sp.Score.BestRace !is null)
        {
            Log("the game's best run for you here: " + sp.Score.BestRace.Time + " ms with "
                + sp.Score.BestRace.Checkpoints.Length + " splits");
        }

        Run@ pb = FastestRun();
        if (pb is null || time < pb.time)
        {
            Log("new personal best " + FormatTime(time) + (pb !is null ? " (was " + FormatTime(pb.time) + ")" : "")
                + " with " + runSplits.Length + " splits");
        }
        else
        {
            Log("finished in " + FormatTime(time) + ", personal best stays " + FormatTime(pb.time));
        }
        if (sessionBest is null || time < sessionBest.time)
        {
            @sessionBest = NewRun(time, runSplits);
            Log("best run since the map was loaded: " + FormatTime(time));
            Remember(time, runSplits);
        }
        if (!popupLogged)
        {
            popupLogged = true;
            Log("pop-up: " + Popup::GamePopupNote());
        }
        ServerRecords::OnFinish();
        ServerWidgets::OnFinish();
    }

    // ------------------------------------------------------------------ your runs

    Run@ NewRun(int time, const array<int> &in cps)
    {
        Run@ run = Run();
        run.time = time;
        run.cps = cps;
        return run;
    }

    // Keeps a run for good, so that it can be compared against in later sessions too.
    void Remember(int time, const array<int> &in cps)
    {
        if (time > 0 && AddRun(NewRun(time, cps)))
        {
            SaveRuns();
        }
    }

    bool AddRun(Run@ run)
    {
        uint at = 0;
        while (at < runs.Length && runs[at].time < run.time)
        {
            at++;
        }
        if ((at < runs.Length && runs[at].time == run.time) || at >= MAX_RUNS)
        {
            return false;
        }
        runs.InsertAt(at, run);
        if (runs.Length > MAX_RUNS)
        {
            runs.RemoveLast();
        }
        return true;
    }

    Run@ FastestRun()
    {
        Run@ kept = runs.Length > 0 ? runs[0] : null;
        if (sessionBest !is null && (kept is null || sessionBest.time < kept.time))
        {
            return sessionBest;
        }
        return kept;
    }

    // The known run with exactly this finish time, e.g. the one behind a leaderboard entry.
    Run@ RunWithTime(int time)
    {
        if (time <= 0)
        {
            return null;
        }
        if (sessionBest !is null && sessionBest.time == time)
        {
            return sessionBest;
        }
        for (uint i = 0; i < runs.Length; i++)
        {
            if (runs[i].time == time)
            {
                return runs[i];
            }
        }
        return null;
    }

    // ------------------------------------------------------------------ reference runs

    Reference@ FindReference()
    {
        switch (compareAgainst)
        {
            case CompareAgainst::BestRunThisSession: return AgainstRun("session", sessionBest);
            case CompareAgainst::PersonalBest: return AgainstRun("PB", FastestRun());
            case CompareAgainst::LocalRecord: return AgainstRecord("local", ServerRecords::localTime);
            case CompareAgainst::DediRecord: return AgainstRecord("dedi", Faster(ServerRecords::dediTime, Dedi::BestTime()));
        }
        if (ServerWidgets::OnServer())
        {
            return AgainstServerRecords();
        }
        Reference@ ghost = FindGhost();
        return ghost !is null ? ghost : AgainstRun("PB", FastestRun());
    }

    // The faster of your local record and your Dedimania record. If you have neither, your best
    // run since the map was loaded, like the game itself; until there is one, your personal best.
    Reference@ AgainstServerRecords()
    {
        int local = ServerRecords::localTime;
        int dedi = ServerRecords::dediTime > 0 ? ServerRecords::dediTime : Dedi::BestTime();
        int record = Faster(local, dedi);
        if (record > 0)
        {
            return AgainstRecord(record == local ? "local" : "dedi", record);
        }
        return sessionBest !is null ? AgainstRun("session", sessionBest) : AgainstRun("PB", FastestRun());
    }

    // The faster of two times, where 0 means that there is none.
    int Faster(int a, int b)
    {
        return a > 0 && (b <= 0 || a <= b) ? a : b;
    }

    // A record is only a time. Your run with that time has the splits; if it is not known, your
    // personal best stands in, which is at least as fast.
    Reference@ AgainstRecord(const string &in kind, int time)
    {
        Run@ run = RunWithTime(time);
        return run !is null ? AgainstRun(kind, run) : AgainstRun("PB", FastestRun());
    }

    Reference@ AgainstRun(const string &in kind, Run@ run)
    {
        if (run is null)
        {
            return null;
        }
        Reference@ r = Reference();
        r.kind = kind;
        @r.run = run;
        return r;
    }

    // The game keeps your best run since the map was loaded in Score.BestRace. On a server that
    // also covers runs from before the plugin was loaded. Only called while you race: right after
    // a map change the score may still be the previous map's.
    void LookAtGameBest(CTrackManiaScriptPlayer@ sp)
    {
        if (sp.Score is null || sp.Score.BestRace is null)
        {
            return;
        }
        auto gameBest = sp.Score.BestRace;
        if (gameBest.Time > 0 && gameBest.Checkpoints.Length > 0
            && (sessionBest is null || gameBest.Time < sessionBest.time))
        {
            Run@ run = Run();
            run.time = gameBest.Time;
            for (uint i = 0; i < gameBest.Checkpoints.Length; i++)
            {
                run.cps.InsertLast(gameBest.Checkpoints[i]);
            }
            @sessionBest = run;
        }
    }

    // The ghost picked in the settings tab, else the fastest loaded one.
    Reference@ FindGhost()
    {
        array<CGameGhostScript@>@ ghosts = LoadedGhosts();
        if (ghosts.Length != lastGhostCount)
        {
            lastGhostCount = ghosts.Length;
            LogGhosts(ghosts);
        }

        CGameGhostScript@ pick = null;
        for (uint i = 0; i < ghosts.Length; i++)
        {
            if (selectedGhostId != 0 && ghosts[i].Id.Value == selectedGhostId)
            {
                @pick = ghosts[i];
                break;
            }
        }
        if (pick is null)
        {
            for (uint i = 0; i < ghosts.Length; i++)
            {
                if (pick is null || ghosts[i].Result.Time < pick.Result.Time)
                {
                    @pick = ghosts[i];
                }
            }
        }
        if (pick is null)
        {
            return null;
        }

        Reference@ r = Reference();
        r.kind = "ghost";
        r.name = GhostName(pick);
        @r.run = Run();
        r.run.time = pick.Result.Time;
        for (uint i = 0; i < pick.Result.Checkpoints.Length; i++)
        {
            r.run.cps.InsertLast(pick.Result.Checkpoints[i]);
        }
        return r;
    }

    // Finished ghosts the game has loaded: the solo game mode's, plus the client ManiaApp's.
    array<CGameGhostScript@>@ LoadedGhosts()
    {
        array<CGameGhostScript@>@ ghosts = array<CGameGhostScript@>();
        auto app = GetApp();
        if (app.PlaygroundScript !is null)
        {
            AddGhosts(app.PlaygroundScript.DataFileMgr, ghosts);
        }
        auto network = app.Network;
        if (network !is null && network.ClientManiaAppPlayground !is null)
        {
            AddGhosts(network.ClientManiaAppPlayground.DataFileMgr, ghosts);
        }
        return ghosts;
    }

    void AddGhosts(CGameDataFileManagerScript@ mgr, array<CGameGhostScript@>@ ghosts)
    {
        if (mgr is null)
        {
            return;
        }
        for (uint i = 0; i < mgr.Ghosts.Length; i++)
        {
            CGameGhostScript@ g = mgr.Ghosts[i];
            if (g is null || g.Result is null || g.Result.Time <= 0 || g.Result.Checkpoints.Length == 0)
            {
                continue;   // not a finished run with splits
            }
            if (ghosts.FindByRef(g) < 0)
            {
                ghosts.InsertLast(g);
            }
        }
    }

    string GhostName(CGameGhostScript@ g)
    {
        string name = Text::StripFormatCodes(string(g.Nickname));
        if (name.Length > 16)
        {
            name = name.SubStr(0, 16);
        }
        return name;
    }

    void LogGhosts(array<CGameGhostScript@>@ ghosts)
    {
        if (ghosts.Length == 0)
        {
            Log("no ghosts with splits loaded");
            return;
        }
        array<string> parts;
        for (uint i = 0; i < ghosts.Length; i++)
        {
            parts.InsertLast(GhostName(ghosts[i]) + " " + FormatTime(ghosts[i].Result.Time)
                             + " (" + ghosts[i].Result.Checkpoints.Length + " splits)");
        }
        Log("ghosts loaded: " + Text::Join(parts, ", "));
    }

    // Called when a setting changes: pick the reference again at the next checkpoint.
    void ResetReference()
    {
        @runReference = null;
    }

    // ------------------------------------------------------------------ storage

    string RunsPath()
    {
        return IO::FromStorageFolder(mapUid + ".json");
    }

    void LoadMap(const string &in uid, const string &in rawName)
    {
        mapLoaded = true;
        mapUid = uid;
        mapName = Text::StripFormatCodes(rawName);
        runSplits.Resize(0);
        @runReference = null;
        runSynced = false;
        finishHandled = false;
        popupLogged = false;
        lastShownTime = -1;
        lastRaceState = -1;
        @sessionBest = null;
        selectedGhostId = 0;
        lastGhostCount = uint(-1);
        LoadRuns();
        Log("map \"" + mapName + "\" (" + mapUid + "), "
            + (runs.Length > 0 ? runs.Length + " saved run(s) of yours, the best " + FormatTime(runs[0].time)
                               : "no run of yours saved yet"));
        PbReplay::Start(rawName);
    }

    void LoadRuns()
    {
        runs.Resize(0);
        string path = RunsPath();
        if (mapUid == "" || !IO::FileExists(path))
        {
            return;
        }
        auto json = Json::FromFile(path);
        if (json.GetType() != Json::Type::Object)
        {
            return;
        }
        if (json.HasKey("runs"))
        {
            auto list = json["runs"];
            for (uint i = 0; i < list.Length; i++)
            {
                LoadRun(list[i]);
            }
        }
        else
        {
            LoadRun(json);      // up to plugin version 1.4.0 a file held one run
        }
    }

    void LoadRun(Json::Value@ json)
    {
        if (json.GetType() != Json::Type::Object || !json.HasKey("time") || !json.HasKey("cps"))
        {
            return;
        }
        Run@ run = Run();
        run.time = json["time"];
        auto cps = json["cps"];
        for (uint i = 0; i < cps.Length; i++)
        {
            int split = cps[i];
            run.cps.InsertLast(split);
        }
        if (run.time > 0 && run.cps.Length > 0)
        {
            AddRun(run);
        }
    }

    void SaveRuns()
    {
        if (mapUid == "")
        {
            return;     // e.g. an unsaved map in the editor: keep the runs for this session only
        }
        string folder = IO::FromStorageFolder("");
        if (!IO::FolderExists(folder))
        {
            IO::CreateFolder(folder);
        }
        auto json = Json::Object();
        json["version"] = 2;
        json["map"] = mapName;
        json["runs"] = Json::Array();
        for (uint i = 0; i < runs.Length; i++)
        {
            auto run = Json::Object();
            run["time"] = runs[i].time;
            run["cps"] = Json::Array();
            for (uint k = 0; k < runs[i].cps.Length; k++)
            {
                run["cps"].Add(runs[i].cps[k]);
            }
            json["runs"].Add(run);
        }
        Json::ToFile(RunsPath(), json, true);
    }

    // Deletes this plugin's own file for the map. The game's replays are never touched.
    void ForgetRuns()
    {
        string path = RunsPath();
        if (IO::FileExists(path))
        {
            IO::Delete(path);
        }
        runs.Resize(0);
        @sessionBest = null;
        @runReference = null;
        Log("forgot the saved runs for \"" + mapName + "\"");
        PbReplay::Start(PbReplay::rawMapName);
    }

    // ------------------------------------------------------------------ settings tab

    void RenderComparisonTab()
    {
        auto sp = GetScriptPlayer();
        if (!mapLoaded || sp is null)
        {
            UI::Text("Load a map to see the runs the splits can be compared against.");
            return;
        }
        Dedi::Need();
        bool onServer = ServerWidgets::OnServer();
        UI::Text("Map: " + mapName);
        Reference@ upcoming = FindReference();
        UI::Text("The next run is compared against: " + (upcoming is null ? "nothing yet" : upcoming.FullLabel()));
        UI::TextDisabled("Change this with \"Compare against\" in the General tab.");

        UI::Separator();
        Run@ pb = FastestRun();
        UI::Text("Personal best: " + (pb is null ? "none yet" : FormatTime(pb.time) + "  (" + pb.cps.Length + " splits)"));
        UI::Text("Best run since the map was loaded: " + (sessionBest is null ? "none yet" : FormatTime(sessionBest.time)));
        UI::TextWrapped("The game's replay of your best run: " + PbReplay::status);

        UI::Separator();
        if (onServer)
        {
            UI::Text("Your local record here: " + ServerListNote(ServerRecords::localTime));
            UI::Text("Your time on the server's Dedimania list: " + ServerListNote(ServerRecords::dediTime));
        }
        UI::TextWrapped("Your Dedimania records: " + Dedi::status
            + (Dedi::BestTime() > 0 ? SplitsNote(Dedi::BestTime()) : ""));

        UI::Separator();
        UI::Text("Ghosts loaded (solo):");
        array<CGameGhostScript@>@ ghosts = LoadedGhosts();
        if (ghosts.Length == 0)
        {
            UI::TextDisabled("none. Load a ghost or replay to race against it.");
        }
        else
        {
            if (UI::RadioButton("The fastest one", selectedGhostId == 0))
            {
                selectedGhostId = 0;
                @runReference = null;
            }
            for (uint i = 0; i < ghosts.Length; i++)
            {
                auto g = ghosts[i];
                string text = GhostName(g) + "  " + FormatTime(g.Result.Time) + "##" + g.Id.Value;
                if (UI::RadioButton(text, selectedGhostId == g.Id.Value))
                {
                    selectedGhostId = g.Id.Value;
                    @runReference = null;
                }
            }
        }

        UI::Separator();
        if (runs.Length > 0 && UI::Button("Forget the " + runs.Length + " run(s) saved for this map"))
        {
            ForgetRuns();
        }
        UI::TextWrapped("Your runs are kept in " + IO::FromStorageFolder("") + ". The game's own replays are only read.");

        UI::Separator();
        UI::TextWrapped("Debugging: save what this server shows (records lists, checkpoint widgets) to files.");
        if (UI::Button("Save the server's widgets now"))
        {
            ServerWidgets::Snapshot("saved from the settings tab");
        }
        if (ServerWidgets::lastFolder != "")
        {
            UI::TextWrapped("Last saved to " + ServerWidgets::lastFolder);
        }
    }

    string ServerListNote(int time)
    {
        return time > 0 ? FormatTime(time) + SplitsNote(time) : "not found on the server's screen widgets";
    }

    string SplitsNote(int time)
    {
        return RunWithTime(time) !is null ? "  (checkpoint times known)" : "  (checkpoint times not known)";
    }

    // ------------------------------------------------------------------ formatting

    // 0:23.456 / 1:02.345, like the game's own clock.
    string FormatTime(int ms)
    {
        if (ms < 0) ms = 0;
        int minutes = ms / 60000;
        int seconds = (ms / 1000) % 60;
        return "" + minutes + ":" + Text::Format("%02d", seconds) + "." + Text::Format("%03d", ms % 1000);
    }

    // +0.123 / -1.234 / +1:02.345. The leading sign picks the box colour in Popup.as.
    string FormatDiff(int ms)
    {
        if (ms == 0) return "0.000";
        int a = Math::Abs(ms);
        string body = (a < 60000)
            ? "" + (a / 1000) + "." + Text::Format("%03d", a % 1000)
            : FormatTime(a);
        return (ms > 0 ? "+" : "-") + body;
    }

    string RaceStateName(int state)
    {
        if (state == 0) return "BeforeStart";
        if (state == 1) return "Running";
        if (state == 2) return "Finished";
        if (state == 3) return "Eliminated";
        return "(none)";
    }

    // Raw engine values, logged with each event so the detection can be checked on any map.
    string Details(CTrackManiaScriptPlayer@ sp)
    {
        string s = "  [CurRace.Time=" + sp.CurRace.Time
                 + " CurRace.Checkpoints=" + sp.CurRace.Checkpoints.Length
                 + " CurCheckpointRaceTime=" + sp.CurCheckpointRaceTime
                 + " laps=" + sp.CurrentNbLaps;
        if (sp.CurLap !is null)
        {
            s += " CurLap.Checkpoints=" + sp.CurLap.Checkpoints.Length;
        }
        return s + "]";
    }

    void Log(const string &in msg)
    {
        if (logEvents)
        {
            print("CheckpointSplits: " + msg);
        }
    }
}

#endif
