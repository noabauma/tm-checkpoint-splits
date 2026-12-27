/*
 * Your records on Dedimania, the record list most Trackmania 2 servers share.
 *
 * Its public GetChallengeInfo call returns a map's top 30 (login, time, rank), one list for Time
 * Attack and one for Rounds. It does not return checkpoint times: those are only given to
 * registered game servers. They are not needed, though: when your record's time is the time of a
 * run this plugin knows (PbReplay.as), that run is your record, with every split.
 *
 * The request holds the map's uid and nothing about you; your entry is picked out of the answer
 * here. It is sent at most once per map, and only when it is needed: on a server that does not
 * show your Dedimania time itself, when "Compare against" is set to DediRecord, or when the
 * Comparison settings tab is open. (Dedimania asks authors of published tools to tell them.)
 */
#if MP4

namespace Dedi
{
    const string URL = "http://dedimania.net:8082/Dedimania";
    const uint64 TIMEOUT_MS = 15000;

    string mapUid = "";     // the map these results belong to
    string status = "";     // for the settings tab
    bool answered = false;
    int timeAttack = 0;     // your record in ms; 0 = you are not in that top 30
    int timeAttackRank = 0;
    int rounds = 0;
    int roundsRank = 0;

    // Asks about the current map unless that has been done already.
    void Need()
    {
        if (Splits::mapUid == "" || Splits::mapUid == mapUid)
        {
            return;
        }
        mapUid = Splits::mapUid;
        status = "asking Dedimania...";
        answered = false;
        timeAttack = 0;
        rounds = 0;
        startnew(Ask);
    }

    // Your better record of the two lists, 0 = none (or no answer yet).
    int BestTime()
    {
        if (Splits::mapUid != mapUid)
        {
            return 0;
        }
        return rounds > 0 && (timeAttack <= 0 || rounds < timeAttack) ? rounds : timeAttack;
    }

    void Ask()
    {
        string uid = mapUid;
        string query = "<?xml version=\"1.0\" encoding=\"UTF-8\"?><methodCall><methodName>dedimania.GetChallengeInfo</methodName>"
            + "<params><param><value><string>" + uid + "</string></value></param></params></methodCall>";
        auto request = Net::HttpPost(URL, query, "text/xml");
        uint64 giveUpAt = Time::Now + TIMEOUT_MS;
        while (!request.Finished() && Time::Now < giveUpAt)
        {
            yield();
        }
        if (uid != mapUid)
        {
            return;     // another map was loaded meanwhile
        }
        if (!request.Finished())
        {
            request.Cancel();
            status = "Dedimania did not answer";
            Splits::Log(status);
            return;
        }
        string answer = request.String();
        if (request.ResponseCode() != 200 || !answer.Contains("<name>RecordsTA</name>"))
        {
            status = "Dedimania gave no usable answer (code " + request.ResponseCode() + ")";
            Splits::Log(status);
            return;
        }

        string login = GetLocalLogin();
        Find(answer, "RecordsTA", login, timeAttack, timeAttackRank);
        Find(answer, "RecordsRounds", login, rounds, roundsRank);
        answered = true;
        status = "Time Attack " + Describe(timeAttack, timeAttackRank) + ", Rounds " + Describe(rounds, roundsRank);
        Splits::Log("your Dedimania records: " + status);
        Splits::ResetReference();
    }

    string Describe(int time, int rank)
    {
        return time > 0 ? Splits::FormatTime(time) + " (#" + rank + ")" : "none in the top 30";
    }

    // Your entry in one of the two lists.
    void Find(const string &in answer, const string &in list, const string &in login, int &out time, int &out rank)
    {
        time = 0;
        rank = 0;
        int start = answer.IndexOf("<name>" + list + "</name>");
        if (start < 0 || login == "")
        {
            return;
        }
        string entries = answer.SubStr(start);
        int end = entries.IndexOf("</array>");
        if (end >= 0)
        {
            entries = entries.SubStr(0, end);
        }
        int mine = entries.IndexOf("<name>Login</name><value><string>" + login + "</string>");
        if (mine < 0)
        {
            return;
        }
        string entry = entries.SubStr(mine);
        end = entry.IndexOf("</struct>");
        if (end >= 0)
        {
            entry = entry.SubStr(0, end);
        }
        time = PbReplay::Number(PbReplay::Between(entry, "<name>Best</name><value><int>", "</int>"));
        rank = PbReplay::Number(PbReplay::Between(entry, "<name>Rank</name><value><int>", "</int>"));
    }
}

#endif
