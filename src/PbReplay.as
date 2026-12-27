/*
 * Your personal best with its checkpoint times, read from the replays the game saves by itself.
 *
 * Whenever you beat your best on a map, online or solo, Maniaplanet writes
 *   Replays/Autosaves/AutoSave_PersonalBest_<map name>.Replay.Gbx
 * and solo runs also leave <profile>_<title>_<map name>.Replay.Gbx there. These files hold the
 * whole run, so your best is known with every split, also for runs from before this plugin was
 * installed. When it was driven on a server it is the very run behind your local or Dedimania
 * record.
 *
 * File layout (checked against 1300 replays from 2012 to 2026):
 *   header   an XML chunk (0x03093001) with the map's uid and the best time; not compressed
 *   body     LZO1X-compressed: the map, then the ghost. The ghost's chunk 0x0309200B lists
 *            (race time, 0) for every waypoint, the finish line last.
 *
 * Reading runs in a coroutine that does a small piece of work per frame, so it causes no
 * stutter. A run is decoded once and then kept in this plugin's own file for the map.
 */
#if MP4

namespace PbReplay
{
    const uint WORK_PER_FRAME = 6000;    // decompression steps (one step copies up to 8 bytes)
    const uint HEADER_BYTES = 16384;
    const uint REPLAY_CLASS = 0x03093000;
    const uint XML_CHUNK = 0x03093001;
    const uint MAP_CHUNK = 0x03093002;
    const uint GHOST_CLASS = 0x03092000;
    const uint SPLITS_CHUNK = 0x0309200B;
    const uint SKIPPABLE = 0x534B4950;   // "PIKS", precedes the size of a skippable chunk

    int generation = 0;     // goes up with every map, which tells an older loader to stop
    string status = "";     // for the settings tab
    string rawMapName = "";

    class Header
    {
        string path;
        string uid;
        int best = 0;
        bool packed = true;
        uint bodyAt = 0;    // where the (compressed) body starts in the file
        uint bodySize = 0;  // decompressed
        uint fileBytes = 0; // compressed
    }

    void Start(const string &in mapName)
    {
        generation++;
        rawMapName = mapName;
        status = "looking for the game's replay of your best run...";
        startnew(Load);
    }

    void Load()
    {
        int mine = generation;
        string uid = Splits::mapUid;
        uint64 startedAt = Time::Now;
        if (uid == "")
        {
            status = "this map has no id yet";
            return;
        }

        Header@ best = FindBestReplay(uid, mine);
        if (mine != generation)
        {
            return;
        }
        if (best is null)
        {
            status = "the game has saved no replay of you on this map";
            return;
        }
        string what = Splits::FormatTime(best.best) + " (" + FileOf(best.path) + ")";
        if (Splits::RunWithTime(best.best) !is null)
        {
            status = what;
            return;     // decoded on an earlier visit, or driven while the plugin was running
        }

        array<int> splits;
        string problem = ReadSplits(best, splits, mine);
        if (mine != generation)
        {
            return;
        }
        if (problem != "")
        {
            status = what + " could not be read: " + problem;
            Splits::Log("replay " + status);
            return;
        }
        status = what;
        Splits::Remember(best.best, splits);
        Splits::Log("your best run from the game's own replay: " + what + " with " + splits.Length
                    + " splits, ready after " + (Time::Now - startedAt) + " ms");
    }

    // ------------------------------------------------------------------ finding the file

    // The fastest replay of this map. File names only narrow the search down (they are the map's
    // name, and different maps share names); the uid in the header decides.
    Header@ FindBestReplay(const string &in uid, int mine)
    {
        string folder = IO::FromUserGameFolder("Replays/Autosaves");
        if (!IO::FolderExists(folder))
        {
            Splits::Log("the game's replay folder was not found at " + folder);
            return null;
        }
        string wanted = Simplified(rawMapName, true);
        array<string>@ paths = IO::IndexFolder(folder, false);
        Header@ best = null;
        uint opened = 0;
        for (uint i = 0; i < paths.Length; i++)
        {
            if (i % 50 == 49)
            {
                yield();
                if (mine != generation)
                {
                    return null;
                }
            }
            if (!paths[i].ToLower().EndsWith(".replay.gbx") || !Simplified(FileOf(paths[i]), false).Contains(wanted))
            {
                continue;
            }
            string path = paths[i];
            if (FileOf(path) == path)
            {
                path = folder + "/" + path;
            }
            Header@ h = ReadHeader(path);
            if (h !is null && h.uid == uid && h.best > 0 && (best is null || h.best < best.best))
            {
                @best = h;
            }
            if (++opened % 4 == 0)
            {
                yield();
                if (mine != generation)
                {
                    return null;
                }
            }
        }
        if (best is null)
        {
            Splits::Log("no replay of yours for this map among the " + paths.Length + " files in " + folder
                        + " (" + opened + " with a fitting name)");
        }
        return best;
    }

    string FileOf(const string &in path)
    {
        string p = path.Replace("\\", "/");
        return p.SubStr(p.LastIndexOf("/") + 1);
    }

    // a-z, 0-9, or part of a character outside ASCII
    bool IsWordChar(uint8 c)
    {
        return (c >= 97 && c <= 122) || (c >= 48 && c <= 57) || c >= 128;
    }

    // Letters and digits only, without colour codes: the game replaces what a file name cannot
    // hold, and drops everything after the first dot of a map's name.
    string Simplified(const string &in name, bool cutAtDot)
    {
        string plain = Text::StripFormatCodes(name).ToLower();
        string result = "";
        int from = 0;
        int n = plain.Length;
        for (int i = 0; i <= n; i++)
        {
            uint8 c = i < n ? plain[i] : uint8(0);
            if (IsWordChar(c))
            {
                continue;
            }
            if (i > from)
            {
                result += plain.SubStr(from, i - from);
            }
            from = i + 1;
            if (cutAtDot && c == 46)
            {
                break;
            }
        }
        return result;
    }

    Header@ ReadHeader(const string &in path)
    {
        IO::File file(path, IO::FileMode::Read);
        uint64 fileSize = file.Size();
        if (fileSize < 64)
        {
            file.Close();
            return null;
        }
        uint have = fileSize < HEADER_BYTES ? uint(fileSize) : HEADER_BYTES;
        MemoryBuffer@ b = file.Read(have);
        Header@ h = Header();
        h.path = path;

        b.Seek(0);
        if (b.ReadString(3) != "GBX")
        {
            file.Close();
            return null;
        }
        uint version = b.ReadUInt16();
        string format = b.ReadString(4);     // binary, uncompressed refs, body (U or C), with refs
        uint classId = b.ReadUInt32();
        uint userData = b.ReadUInt32();
        uint chunks = b.ReadUInt32();
        if (version < 6 || !format.StartsWith("BU") || classId != REPLAY_CLASS || chunks > 32)
        {
            file.Close();
            return null;
        }
        h.packed = format.SubStr(2, 1) == "C";
        uint at = 21 + 8 * chunks;
        string xml = "";
        for (uint i = 0; i < chunks; i++)
        {
            b.Seek(21 + 8 * i);
            uint id = b.ReadUInt32();
            uint size = b.ReadUInt32() & 0x7fffffff;
            if (id == XML_CHUNK && size > 4 && uint64(at) + size <= have)
            {
                b.Seek(at + 4);
                xml = b.ReadString(size - 4);
            }
            at += size;
        }
        h.uid = Between(xml, "<map uid=\"", "\"");
        h.best = Number(Between(xml, "<times best=\"", "\""));

        // Behind the header: node count, external references (never any here), then the body.
        uint64 body = 17 + uint64(userData) + 8;
        if (h.uid == "" || body + 8 >= fileSize)
        {
            file.Close();
            return null;
        }
        file.SetPos(body - 4);
        MemoryBuffer@ sizes = file.Read(12);
        file.Close();
        sizes.Seek(0);
        if (sizes.ReadUInt32() != 0)
        {
            return null;
        }
        if (h.packed)
        {
            h.bodySize = sizes.ReadUInt32();
            h.fileBytes = sizes.ReadUInt32();
            h.bodyAt = uint(body) + 8;
        }
        else
        {
            h.bodySize = uint(fileSize - body);
            h.fileBytes = h.bodySize;
            h.bodyAt = uint(body);
        }
        if (uint64(h.bodyAt) + h.fileBytes > fileSize || h.bodySize > 100000000)
        {
            return null;
        }
        return h;
    }

    string Between(const string &in text, const string &in before, const string &in after)
    {
        int a = text.IndexOf(before);
        if (a < 0)
        {
            return "";
        }
        string rest = text.SubStr(a + before.Length);
        int b = rest.IndexOf(after);
        return b < 0 ? "" : rest.SubStr(0, b);
    }

    int Number(const string &in text)
    {
        int value = 0;
        return Text::TryParseInt(text, value) ? value : 0;
    }

    // ------------------------------------------------------------------ reading the splits

    // Fills `splits`; returns what went wrong, or "".
    string ReadSplits(Header@ h, array<int>@ splits, int mine)
    {
        IO::File file(h.path, IO::FileMode::Read);
        file.SetPos(h.bodyAt);
        MemoryBuffer@ body = file.Read(h.fileBytes);
        file.Close();
        if (body.GetSize() < h.fileBytes)
        {
            return "the file is incomplete";
        }
        if (h.packed)
        {
            MemoryBuffer@ unpacked = MemoryBuffer();
            if (!Decompress(body, h.fileBytes, unpacked, h.bodySize, mine))
            {
                return "damaged data";
            }
            @body = unpacked;
        }
        uint size = h.bodySize;

        body.Seek(0);
        if (size < 64 || body.ReadUInt32() != MAP_CHUNK)
        {
            return "unknown layout";
        }
        uint64 at = 8 + uint64(body.ReadUInt32());      // behind the embedded map
        while (at + 48 < size)
        {
            // Older files have a small skippable chunk here.
            body.Seek(at + 4);
            if (body.ReadUInt32() != SKIPPABLE)
            {
                break;
            }
            at += 12 + uint64(body.ReadUInt32());
        }
        if (at + 36 < size)
        {
            // The car's movement comes next. Jump over it if it is where it always was.
            body.Seek(at + 16);
            if (body.ReadUInt32() == GHOST_CLASS)
            {
                body.Seek(at + 32);
                uint movement = body.ReadUInt32();
                if (at + 36 + movement < size)
                {
                    at += 36 + movement;
                }
            }
        }

        uint work = 0;
        for (; at + 16 <= size; at++)
        {
            if (++work > WORK_PER_FRAME * 3)
            {
                work = 0;
                yield();
                if (mine != generation)
                {
                    return "stopped";
                }
            }
            body.Seek(at);
            if (body.ReadUInt32() != SPLITS_CHUNK || body.ReadUInt32() != SKIPPABLE)
            {
                continue;
            }
            uint chunkSize = body.ReadUInt32();
            uint count = body.ReadUInt32();
            if (count == 0 || count > 10000 || chunkSize != 4 + 8 * count || at + 12 + chunkSize > size)
            {
                continue;
            }
            splits.Resize(0);
            bool rising = true;
            for (uint i = 0; i < count; i++)
            {
                int time = int(body.ReadUInt32());
                body.ReadUInt32();
                rising = rising && time > 0 && (i == 0 || time > splits[i - 1]);
                splits.InsertLast(time);
            }
            if (rising && splits[count - 1] == h.best)
            {
                return "";
            }
            return "its checkpoint list does not fit its time";
        }
        return "it has no checkpoint list";
    }

    // LZO1X. False if the data is damaged, or if another map was loaded in the meantime.
    // Every buffer access is a call into Openplanet, so it moves 8 bytes at a time where it can.
    bool Decompress(MemoryBuffer@ src, uint srcSize, MemoryBuffer@ dst, uint dstSize, int mine)
    {
        dst.Resize(dstSize + 8);    // spare room: a copy may run up to 7 bytes past its end
        dst.Seek(0);
        src.Seek(0);
        if (srcSize < 3)
        {
            return false;
        }
        uint ip = 0;                // bytes read
        uint pos = 0;               // bytes written
        uint work = 0;
        uint state = 0;             // literals just before this point: 0 to 3, or 4 for a run

        uint first = src.ReadUInt8();
        if (first > 17)
        {
            uint count = first - 17;
            ip = 1;
            if (ip + count + 3 > srcSize || count > dstSize)
            {
                return false;
            }
            for (uint i = 0; i < count; i++)
            {
                dst.Write(src.ReadUInt8());
            }
            ip += count;
            pos = count;
            state = count >= 4 ? 4 : count;
        }
        else
        {
            src.Seek(0);
        }

        while (true)
        {
            if (++work > WORK_PER_FRAME)
            {
                work = 0;
                yield();
                if (mine != generation)
                {
                    return false;
                }
            }
            if (ip + 3 > srcSize)
            {
                return false;       // even the end marker takes 3 bytes
            }
            uint t = src.ReadUInt8();
            ip++;
            uint count;             // bytes to copy
            uint back;              // from how far back
            uint literals;          // 0 to 3 plain bytes that follow the copy

            if (t < 16 && state == 0)
            {
                // A run of plain bytes.
                count = t;
                if (count == 0)
                {
                    uint more = 0;
                    while (more == 0)
                    {
                        if (ip >= srcSize)
                        {
                            return false;
                        }
                        more = src.ReadUInt8();
                        ip++;
                        count += more == 0 ? 255 : 15 + more;
                    }
                }
                count += 3;
                if (count > srcSize - ip || count > dstSize - pos)
                {
                    return false;
                }
                ip += count;
                pos += count;
                while (count >= 8)
                {
                    dst.Write(src.ReadUInt64());
                    count -= 8;
                    if (++work > WORK_PER_FRAME)
                    {
                        work = 0;
                        yield();
                        if (mine != generation)
                        {
                            return false;
                        }
                    }
                }
                while (count > 0)
                {
                    dst.Write(src.ReadUInt8());
                    count--;
                }
                state = 4;
                continue;
            }

            if (t < 16)
            {
                back = (t >> 2) + (uint(src.ReadUInt8()) << 2) + 1;
                ip++;
                count = 2;
                if (state == 4)
                {
                    back += 2048;
                    count = 3;
                }
                literals = t & 3;
            }
            else if (t >= 64)
            {
                back = ((t >> 2) & 7) + (uint(src.ReadUInt8()) << 3) + 1;
                ip++;
                count = (t >> 5) + 1;
                literals = t & 3;
            }
            else
            {
                uint mask = t >= 32 ? 31 : 7;
                count = t & mask;
                if (count == 0)
                {
                    uint more = 0;
                    while (more == 0)
                    {
                        if (ip >= srcSize)
                        {
                            return false;
                        }
                        more = src.ReadUInt8();
                        ip++;
                        count += more == 0 ? 255 : mask + more;
                    }
                }
                count += 2;
                if (ip + 2 > srcSize)
                {
                    return false;
                }
                uint offset = src.ReadUInt16();
                ip += 2;
                literals = offset & 3;
                back = (offset >> 2) + 1;
                if (t < 32)
                {
                    back += (t & 8) << 11;
                    if (back == 1)
                    {
                        return pos == dstSize;      // the end marker
                    }
                    back += 16383;
                }
            }

            if (back > pos || count > dstSize - pos)
            {
                return false;
            }
            uint from = pos - back;
            uint end = pos + count;
            if (back < 8)
            {
                // The copy overlaps itself: a pattern of `back` bytes. Extend it byte by byte
                // until 8 bytes at a time are safe.
                uint reach = back;
                while (reach < 8)
                {
                    reach += back;
                }
                for (uint i = 0; i < reach - back && pos < end; i++)
                {
                    dst.Seek(from + i);
                    uint8 b = dst.ReadUInt8();
                    dst.Seek(pos);
                    dst.Write(b);
                    pos++;
                }
            }
            while (pos < end)
            {
                dst.Seek(from);
                uint64 eight = dst.ReadUInt64();
                dst.Seek(pos);
                dst.Write(eight);
                from += 8;
                pos += 8;
                work++;
            }
            pos = end;
            dst.Seek(pos);

            if (literals > 0)
            {
                if (ip + literals + 3 > srcSize || literals > dstSize - pos)
                {
                    return false;
                }
                for (uint i = 0; i < literals; i++)
                {
                    dst.Write(src.ReadUInt8());
                }
                ip += literals;
                pos += literals;
            }
            state = literals;
        }
        return false;
    }
}

#endif
