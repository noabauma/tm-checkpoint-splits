/*
 * Your entry in the records lists a server shows on screen.
 *
 * A server's local records are kept by its controller software, in that server's own database.
 * The game never receives them as data, only as the widgets the controller draws. So this looks
 * through the texts of the server's widgets for a row with your nickname and a time, and tells
 * local records and Dedimania lists apart by the widget's title. The list has no checkpoint
 * times, but its time identifies the run: if the plugin knows a run of yours with exactly that
 * time, its splits are the splits of your local record.
 *
 * It looks only while you are not driving, a few seconds after a map loads and after each finish.
 */
#if MP4

namespace ServerRecords
{
    const uint MAX_CONTROLS = 8000;

    string mapUid = "";
    int localTime = 0;          // your time in the server's local records list, ms; 0 = not found
    int dediTime = 0;           // the same for a Dedimania list shown by the server
    string otherLists = "";     // your times in lists that are neither
    uint64 nextLook = 0;
    uint looks = 0;             // on this map
    uint looksLeft = 0;         // each goes through everything on the screen, which takes a moment
    const uint AFTER_FINISH = 2;

    // Every text on the server's widgets, in drawing order.
    class Texts
    {
        array<string> text;     // colour codes removed
        array<uint> frame;      // the frame it sits in
        array<uint> page;       // the widget it belongs to
        uint frames = 0;
        uint controls = 0;

        void Add(const string &in raw, uint inFrame, uint inPage)
        {
            string plain = Text::StripFormatCodes(raw).Trim();
            if (plain != "")
            {
                text.InsertLast(plain);
                frame.InsertLast(inFrame);
                page.InsertLast(inPage);
            }
        }
    }

    void Update()
    {
        if (Splits::mapUid != mapUid)
        {
            mapUid = Splits::mapUid;
            localTime = 0;
            dediTime = 0;
            otherLists = "";
            nextLook = Time::Now + 4000;
            looks = 0;
            looksLeft = 6;
        }
        if (looksLeft == 0 || mapUid == "" || Time::Now < nextLook || !ServerWidgets::OnServer() || Splits::IsDriving())
        {
            return;
        }
        looks++;
        looksLeft--;
        nextLook = Time::Now + 10000;
        Look();
        if (localTime > 0 && dediTime > 0 && looksLeft > AFTER_FINISH)
        {
            looksLeft = 0;
        }
    }

    // The server's widgets have been read and none of them shows a Dedimania time of yours.
    bool ShowsNoDedi()
    {
        return mapUid != "" && mapUid == Splits::mapUid && looks > 0 && dediTime == 0;
    }

    // The server updates its list shortly after a finish.
    void OnFinish()
    {
        nextLook = Time::Now + 1500;
        looksLeft = AFTER_FINISH;
    }

    void Look()
    {
        auto sp = Splits::GetScriptPlayer();
        if (sp is null || sp.User is null)
        {
            return;
        }
        string me = PbReplay::Simplified(string(sp.User.Name), false);
        string login = PbReplay::Simplified(sp.User.Login, false);
        string hint = LongestWord(string(sp.User.Name));
        string loginHint = LongestWord(sp.User.Login);

        Texts@ all = Collect();
        int local = 0;
        int dedi = 0;
        string others = "";
        for (uint i = 0; i < all.text.Length; i++)
        {
            string lower = all.text[i].ToLower();
            if (!lower.Contains(hint) && !lower.Contains(loginHint))
            {
                continue;       // the quick check that settles nearly all texts
            }
            string words = PbReplay::Simplified(lower, false);
            bool mine = me.Length >= 3 ? words.Contains(me) : (words != "" && words == me);
            if (!mine && (login == "" || words != login))
            {
                continue;
            }
            int time = TimeBeside(all, i);
            if (time <= 0)
            {
                continue;
            }
            string title = TitleOf(all, i);
            if (title.ToLower().Contains("local"))
            {
                local = time;
            }
            else if (title.ToLower().Contains("dedi"))
            {
                dedi = time;
            }
            else
            {
                others += (others == "" ? "" : ", ") + Splits::FormatTime(time) + " (list with \"" + title + "\")";
            }
        }

        if (local > 0 && local != localTime)
        {
            localTime = local;
            Splits::Log("the server's local records list shows your time " + Splits::FormatTime(local) + KnownNote(local));
            Splits::ResetReference();
        }
        if (dedi > 0 && dedi != dediTime)
        {
            dediTime = dedi;
            Splits::Log("the server's Dedimania list shows your time " + Splits::FormatTime(dedi) + KnownNote(dedi));
            Splits::ResetReference();
        }
        if (others != "" && others != otherLists)
        {
            otherLists = others;
            Splits::Log("your time in other lists the server shows: " + others);
        }
    }

    // The longest piece of a name without special characters, which PbReplay::Simplified removes.
    string LongestWord(const string &in name)
    {
        string plain = Text::StripFormatCodes(name).ToLower();
        string best = "";
        int from = 0;
        int n = plain.Length;
        for (int i = 0; i <= n; i++)
        {
            if (i < n && PbReplay::IsWordChar(plain[i]))
            {
                continue;
            }
            if (i - from > best.Length)
            {
                best = plain.SubStr(from, i - from);
            }
            from = i + 1;
        }
        return best;
    }

    string KnownNote(int time)
    {
        return Splits::RunWithTime(time) !is null
            ? "; that run's checkpoint times are known"
            : "; no run of yours with exactly that time is known here";
    }

    // The time in the same row as text i: the nearest one, preferably from the same frame.
    int TimeBeside(Texts@ all, uint i)
    {
        int best = 0;
        int bestDistance = 100;
        for (int step = -5; step <= 5; step++)
        {
            int j = int(i) + step;
            if (j < 0 || j >= int(all.text.Length) || all.page[j] != all.page[i])
            {
                continue;
            }
            int time = ParseTime(all.text[j]);
            int distance = Math::Abs(step) + (all.frame[j] == all.frame[i] ? 0 : 10);
            if (time > 0 && distance <= bestDistance)
            {
                best = time;
                bestDistance = distance;
            }
        }
        return best;
    }

    // The closest text of the widget, first upwards and then downwards, that names a known kind of
    // list. If there is none, the widget's first text.
    string TitleOf(Texts@ all, uint i)
    {
        uint first = i;
        for (int j = int(i); j >= 0 && all.page[j] == all.page[i]; j--)
        {
            first = j;
            if (IsTitle(all.text[j]))
            {
                return all.text[j];
            }
        }
        for (uint j = i + 1; j < all.text.Length && all.page[j] == all.page[i]; j++)
        {
            if (IsTitle(all.text[j]))
            {
                return all.text[j];
            }
        }
        return all.text[first];
    }

    bool IsTitle(const string &in text)
    {
        string s = text.ToLower();
        return s.Contains("local") || s.Contains("dedi") || s.Contains("live") || s.Contains("ranking");
    }

    // "1:00.328" or "59.531" in ms; -1 if the text is not a time.
    int ParseTime(const string &in text)
    {
        int total = 0;
        int field = 0;
        int digits = 0;
        bool fraction = false;
        int n = text.Length;
        for (int i = 0; i < n; i++)
        {
            uint8 c = text[i];
            if (c >= 48 && c <= 57 && digits < 4)
            {
                field = field * 10 + (c - 48);
                digits++;
            }
            else if ((c == 58 || c == 46) && digits > 0 && !fraction)
            {
                fraction = c == 46;
                total = (total + field) * (fraction ? 1000 : 60);
                field = 0;
                digits = 0;
            }
            else
            {
                return -1;
            }
        }
        return fraction && digits == 3 ? total + field : -1;
    }

    // ------------------------------------------------------------------ the server's widgets

    Texts@ Collect()
    {
        Texts@ all = Texts();
        auto app = GetApp();
        auto playground = app.CurrentPlayground;
        if (playground !is null && playground.Interface !is null)
        {
            // Pages sent by the server's controller.
            if (playground.Interface.ManialinkPage !is null)
            {
                WalkControls(playground.Interface.ManialinkPage, 0, 0, all);
            }
            AddPage(playground.Interface.ManialinkScriptHandler, 100000, all);
            AddPage(playground.Interface.ManialinkScriptHandlerBasic, 200000, all);
        }
        auto network = app.Network;
        if (network !is null && network.UIConfigMgr_ServerPlugin !is null)
        {
            // Layers made by a script plugin on the server.
            auto layers = network.UIConfigMgr_ServerPlugin.UILayers;
            for (uint i = 0; i < layers.Length; i++)
            {
                if (layers[i] !is null && layers[i].LocalPage !is null && layers[i].LocalPage.MainFrame !is null)
                {
                    WalkManialink(layers[i].LocalPage.MainFrame, 0, 300000 + i, all);
                }
            }
        }
        return all;
    }

    void AddPage(CGameManialinkScriptHandler@ handler, uint page, Texts@ all)
    {
        if (handler !is null && handler.Page !is null && handler.Page.MainFrame !is null)
        {
            WalkManialink(handler.Page.MainFrame, 0, page, all);
        }
    }

    void WalkControls(CControlContainer@ box, int depth, uint page, Texts@ all)
    {
        uint frame = ++all.frames;
        for (uint i = 0; i < box.Childs.Length && all.controls < MAX_CONTROLS; i++)
        {
            CControlBase@ control = box.Childs[i];
            if (control is null)
            {
                continue;
            }
            all.controls++;
            uint childPage = depth == 0 ? i : page;     // each widget is one child of the root
            auto label = cast<CControlLabel>(control);
            if (label !is null)
            {
                all.Add(string(label.Label), frame, childPage);
                continue;
            }
            auto button = cast<CControlButton>(control);
            if (button !is null)
            {
                all.Add(string(button.Label), frame, childPage);
                continue;
            }
            auto inner = cast<CControlContainer>(control);
            if (inner !is null && depth < 20)
            {
                WalkControls(inner, depth + 1, childPage, all);
            }
        }
    }

    void WalkManialink(CGameManialinkFrame@ box, int depth, uint page, Texts@ all)
    {
        uint frame = ++all.frames;
        for (uint i = 0; i < box.Controls.Length && all.controls < MAX_CONTROLS; i++)
        {
            CGameManialinkControl@ control = box.Controls[i];
            if (control is null)
            {
                continue;
            }
            all.controls++;
            auto label = cast<CGameManialinkLabel>(control);
            if (label !is null)
            {
                all.Add(string(label.Value), frame, page);
                continue;
            }
            auto inner = cast<CGameManialinkFrame>(control);
            if (inner !is null && depth < 20)
            {
                WalkManialink(inner, depth + 1, page, all);
            }
        }
    }
}

#endif
