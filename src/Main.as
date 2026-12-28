bool pluginEnabled = true;

void Main()
{
#if TMNEXT
    GUI::Initialize();
#elif MP4
    Popup::Initialize();
#endif
}

#if MP4
uint64 nextRecordsUpdate = 0;
#endif

void Update(float dt)
{
#if TMNEXT
    CP::Update();
#elif MP4
    Splits::Update();
    Popup::Update();
    CleanHud::Update();
    // These wait for seconds, so they needn't run at every one of several hundred frames.
    if (Time::Now >= nextRecordsUpdate)
    {
        nextRecordsUpdate = Time::Now + 100;
        ServerRecords::Update();
        ServerWidgets::Update();
        Splits::AskDedimania();
    }
#endif
}

#if MP4
// Give the HUD back when the plugin is switched off or unloaded.
void OnDisabled()
{
    CleanHud::RestoreAll();
    Popup::GiveBack();
}

void OnDestroyed()
{
    CleanHud::RestoreAll();
    Popup::GiveBack();
}
#endif

void Render()
{
#if TMNEXT
    auto player = GetPlayer();
    if (player !is null)
    {
        auto scriptPlayer = cast<CSmScriptPlayer@>(player.ScriptAPI);
        if (scriptPlayer !is null && scriptPlayer.Post == CSmScriptPlayer::EPost::CarDriver)
        {
            if (pluginEnabled)
            {
                GUI::Render();
            }
        }
    }
#elif MP4
    if (pluginEnabled)
    {
        Popup::Render();
    }
#endif
}

void RenderMenu()
{
  if (UI::MenuItem("\\$f00" + Icons::ListOl + "\\$z Checkpoint Split Overlay", "", pluginEnabled))
  {
    pluginEnabled = !pluginEnabled;
  }
#if MP4
  if (UI::MenuItem("\\$f00" + Icons::ListOl + "\\$z Clean HUD (keep checkpoint times)", "", CleanHud::enabled))
  {
    CleanHud::enabled = !CleanHud::enabled;
  }
#endif
}

#if MP4
[SettingsTab name="Comparison"]
void RenderComparisonSettingsTab()
{
    Splits::RenderComparisonTab();
}

// e.g. "Compare against" was changed: pick the reference run again at the next checkpoint.
void OnSettingsChanged()
{
    Splits::ResetReference();
}
#endif

#if TMNEXT
CSmPlayer@ GetPlayer()
{
    auto app = cast<CTrackMania@>(GetApp());
    if(app is null)
    {
        return null;
    }

    auto playground = cast<CSmArenaClient@>(app.CurrentPlayground);
    if (playground is null)
    {
        return null;
    }

    if (playground.GameTerminals.Length < 1)
    {
        return null;
    }

    auto terminal = playground.GameTerminals[0];
    if (terminal is null)
    {
        return null;
    }

    return cast<CSmPlayer@>(terminal.ControlledPlayer);
}
#endif
