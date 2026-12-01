# WOTC Co-op Campaign

A shared campaign for up to four players in **XCOM 2: War of the Chosen**. Everyone is on
one Avenger. The host has control of the Avenger by default and gives soldiers to the
guests; guests manage their own soldiers and can ask the host for control. In missions each player moves their own soldiers in
turn: the host first, then each guest in slot order, then the aliens. Everyone else watches.

**Status: early testing (pre-release).** A full campaign loop has run in automated tests
with two to four copies of the game on one PC over direct IP. Between two PCs on a home
network (direct IP, one Steam account with the guest PC offline) joining, missions and
mission end work, and people have played it by hand. Steam invites have run on one Steam
account with two copies of the game; two Steam accounts and more than two PCs are
untested. Built with the [Co-op Anything](https://github.com/cranebeaker/coop-anything)
playbook. Its write-up there (`games/xcom-2/`) holds the design, every test run and the
latest results.

Tested on: Steam, XCOM 2 buildid 8270065 (changelist 699444), War of the Chosen + all DLC,
Windows x64.

## Install

Every player runs this in PowerShell (Start menu, type PowerShell) with XCOM 2 closed:

```powershell
irm https://raw.githubusercontent.com/MagicCat3022/xcom2-wotc-coop-campaign/master/install.ps1 | iex
```

It downloads the newest release, finds War of the Chosen in your Steam libraries, copies
the mod into `XCom2-WarOfTheChosen\XComGame\Mods\WOTCCoopCampaign` (replacing an older
version) and adds it to the game's active mods. It needs no administrator rights. Then
start XCOM 2 and check that **WOTC Co-op Campaign** is ticked in the launcher.

Without the command: download `WOTCCoopCampaign-<version>.zip` from
[Releases](https://github.com/MagicCat3022/xcom2-wotc-coop-campaign/releases), unzip it and
double-click `install.cmd`.

Options (pass them as
`& ([scriptblock]::Create((irm <the URL above>))) -Option value`, or after `install.cmd`):
`-GameDir "<...>\XCOM 2\XCom2-WarOfTheChosen"` when the game is outside Steam's libraries,
`-Version v0.1.0` for a given release, `-Uninstall` to remove the mod. The mod overrides
the game classes listed in `Config\XComEngine.ini`, so it conflicts with other mods that
override the same ones.

## How to play

The [player's guide](docs/guide/index.html) walks through every co-op screen in the order you meet it, with a
screenshot of each.

1. Every player installs the same mods. When a guest joins, the host's game compares both
   mod lists and refuses the join on a mismatch: the guest's dialog names the mods that
   differ, and the host's toast names the guest.
2. The host starts or loads a campaign and clicks **Host co-op** on the Avenger. That
   turns a single-player campaign into a co-op one, and the game hosts for direct IP. The
   hosting dialog shows the address guests join at and "Waiting for players" until
   somebody joins; **Copy same-network address** (**Copy Tailscale address** when the PC's
   address is a Tailscale one, **Copy address** when it may belong to a virtual adapter)
   puts the address on the clipboard. After the dialog closes,
   the **Host co-op** button reads **Host address** and opens the dialog again.
3. Each guest clicks **Join co-op** on the main menu and enters the host's address: its
   public IP address over the internet, its local address on the same network, its
   Tailscale address on a tailnet. The port is 7778 (UDP). For players over the internet,
   the host opens that port (see "Hosting over the internet" below) or the players use
   Tailscale (see "Joining without a port forward" below). Join co-op lists the last five
   hosts the player joined, with the host's name and the date; a click on one joins it.

   For one friend on Steam, the host clicks **Invite a Steam friend** in the hosting
   dialog before anybody joins. The game then hosts over Steam instead and opens Steam's
   invite window; the friend accepts the invite and joins, with no address and no port
   forward. Steam invites take one friend: a group of 3 or 4 hosts by address.
4. On the Armory soldier screen the host gives soldiers to players (**Owner** button). In
   squad select the host sets which player gets each slot. Both buttons offer every player
   who has joined the campaign.
5. Only the host saves (Ironman too). After loading, the host's game opens the server by
   itself, and guests that drop reconnect on their own.

Text chat works in missions (**Chat (H)**, or the H key) and on the Avenger (**Chat**). Map
pings (Alt + left click) work in missions. Owner tags next to the unit flags show whose
soldier is whose (HOST gold, P2 green, P3 pink, P4 orange). A banner names the player whose
turn it is.

### Hosting over the internet

Guests connect to the host directly, so the host's router must pass UDP port 7778 to the
host's PC. Once per host:

1. Find the PC's local address: run `ipconfig` and note the IPv4 address (for example
   `192.168.1.20`).
2. Open the router's admin page (usually `192.168.1.1` or `192.168.0.1`; the address and
   password are on the router's label) and find **Port forwarding** (also called virtual
   server or NAT).
3. Add a rule: protocol **UDP**, external port **7778**, internal port **7778**, internal
   address the PC's local address from step 1. Save.
4. The first time the host clicks **Host co-op**, Windows asks whether XCOM 2 may use the
   network: allow **Private** and **Public** networks.
5. Give the guests the host's public IP address (search "what is my IP" in a browser).

Another port works too: the host sets `CoopLink.DefaultPort` (see Settings) and forwards
that port, and guests enter the address as `IP:port`.

An open forward lets anyone on the internet send packets to the game's port, not only
your friends. Keep the rule on while you host and turn it off when you stop.

### Joining without a port forward: Tailscale

[Tailscale](https://tailscale.com) puts the players' PCs on one private network, a
tailnet. Guests reach the host's game through it, so the host's router needs no open
port, and only the players on the tailnet can reach the game.

1. Every player installs Tailscale and signs in.
2. The host invites the other players to its tailnet (Tailscale admin console, **Users**,
   **Invite users**), and each player accepts.
3. The host reads its Tailscale address: the Tailscale icon in the taskbar shows it, and
   `tailscale ip -4` prints it. It starts with `100.`.
4. The host clicks **Host co-op**. If Windows asks whether XCOM 2 may use the network,
   the host allows **Private** and **Public** networks.
5. Each guest clicks **Join co-op** and enters the host's Tailscale address and port, for
   example `100.101.102.103:7778`.

## What works (each item has an automated test)

**Avenger and Geoscape**

- **Join:** the host sends its whole campaign history; the guest opens the Avenger from
  it through the load-game path (`CoopHeadquartersGame`).
- **Control of the Avenger** (`CoopSession` baton, `CoopEditGate`, `CoopGuestRights`,
  `CoopBatonPrompt`): the host has it from the start. A guest that asks (button, or by
  opening an edit screen) gets it when the holder answers Yes; the host can always take
  it back. Guests edit their own soldiers without asking. With control a guest may do
  everything the host can except launch missions. A Geoscape action of a guest without
  control (a flight, a scan, Make Contact, or a Launch when `bHostDecidesCampaign` is off)
  asks first and runs once the guest has control. The Barracks, the memorial and a
  soldier's overview are open to everyone. With 3 or 4 players a guest asks the guest that
  has control, which gets the same prompt; a second request while that prompt is open gets
  "<holder> is answering <asker>'s request. Ask again in a moment."
- **Watching the host:** guests follow the Geoscape clock of the player with control
  (`CoopGeoWatch`) and see the squad the host is picking, with the mission name
  (`CoopSquadView`).
- **One editor at a time:** a machine without the baton cannot create game state objects
  (`CoopStrategyRuleset`), otherwise two machines would hand out the same ObjectID.
- **Out-of-sync copies heal** (`CoopResync`): a guest whose campaign fingerprint differs
  from the host's after a batch, or whose baton grant waits more than 15 s on a mismatch,
  asks the host for its campaign. The host sends its whole history as on a join, and every
  guest reloads the Avenger from it: the host's campaign wins. A toast tells the players.
  After two resyncs in a row that leave the copies apart, both sides stop (`resync gave
  up`). In a mission nothing happens; every guest gets the campaign whole after it.
- **Queued popups stay with their player** (`CoopQueuedPopups`): an alert the game holds
  back while its player is on another screen (a new soldier while research is open) shows
  only on that player's machine, which runs its button's action once. The other machine
  never shows it.
- **Soldier ownership** (`CoopOwnership`, `CoopHostActions`, `CoopSquadRules`): the host
  gives or takes back any soldier at any time; squad slots are assigned per mission.

**Missions**

- **Turns per player** (`CoopTactical`, `CoopTacticalRuleset`, `CoopTacticalController`):
  one XCom initiative group per player, a selection gate so you can only select your own
  soldiers, and handover between machines through the host (guests connect only to the
  host, which relays frames to the other guests).
- **Single-player rules put back** (`CoopRules`, `CoopToHitCalc_StandardAim`,
  `CoopEffect_Suppression`, `CoopEffect_SpawnShadowbindUnit`): an open connection makes
  the game treat a campaign mission as multiplayer in several places (flank crits,
  suppression, Shadowbind, pausing).
- **Soldiers who join mid-mission** (Avenger defense reinforcements, rescued soldiers)
  move into their owner's group at the next XCom turn.
- **Game content covered by tests:** mind control of and by guests' soldiers, the Lost,
  Chosen kidnapping a guest's soldier, retaliation, a story mission, Avenger defense.

**What players see**

- **Player panel** (`CoopHUDScreen`, `CoopRoster`): every player's Steam name in their
  colour, slot, connection state (connected, loading, reconnecting, left) and what they are
  doing on the Avenger (`CoopActivity`); toasts for joins, leaves and reconnects.
- **Barracks tags** (`CoopBarracksTags`): each soldier's owner next to the name, other
  players' rows tinted in their colour.
- **Mission loading screen for guests** (`CoopMissionLoading`, `CoopLoadingScreen`): "the
  host is launching <mission>" with the steps, from the launch until the guest is in the
  mission, and the same on the way back to the Avenger.
- **In missions** (`CoopPresence`, `CoopActionWatch`, `CoopTurnBanner`): a turn banner,
  the active player's cursor marker and selected soldier, a short feed of their actions,
  and map pings (Alt + left click) on every machine.

**Connections and saves**

- **Joining** (`CoopJoinScreen`, `CoopGuestMemory`): Join co-op lists the last five hosts
  the player reached, newest first, with the host's name, address and date; a click joins.
  A join that never reached the host's campaign is not listed. A guest asks each host for
  the slot it had there, also after a restart of its game.
- **Hosting dialog** (`CoopHostButton`, `CoopHostScreen`): after Host co-op, a dialog shows
  what guests enter on the same network, on Tailscale and over the internet, and "Waiting
  for players" until somebody joins; the button then reads **Host address** and opens it
  again. The game reads one address of the PC. A `100.64.0.0/10` address goes on the
  Tailscale line. A `172.16.0.0/12` or `169.254.0.0/16` address can belong to a WSL,
  Hyper-V or Docker adapter, so its line also points to the Wi-Fi or Ethernet address
  from `ipconfig`. **Invite a Steam friend** moves the server to Steam while nobody is
  connected: one server runs at a time.
- **Disconnects** (`CoopDropWait`): a guest that had loaded the mission and drops keeps its
  soldiers. Its group's turn waits for it, and every player sees who is missing and for how
  long. The guest reconnects by itself, loads the running mission, and plays its turn again
  from the hand-over; moves made before the drop are lost, and a toast says so. The host
  can press **Take over now**; after `ReconnectSeconds` the host takes over by itself. A
  guest that never loaded the mission has the launch wait only (`WaitForGuestsSeconds`),
  and then the host plays its soldiers until it is back. A guest that drops again while
  it loads keeps the rest of its wait: the deadline does not start again.
- **The host leaves:** when the host picks **Exit to Main Menu**, the guest sees "<host> went
  to the main menu" with a countdown and rejoins by itself once the host loads a save. When
  the host picks **Quit to Desktop**, the guest goes to the main menu with "<host> ended the
  session". A host crash shows "The host left" with a countdown, and the guest reconnects by
  itself once the host loads the latest save (`CoopLeaving`, `CoopMissionLoading`).
- **A guest leaves a mission** from the pause menu: the host plays its soldiers at once,
  with no wait, until it is back.
- **Stuck loading screens:** the launch and return screens show **Stop waiting** after 2
  minutes.
- **Mission report for guests** (`CoopMissionReport`): the guest's return screen shows the
  result (successful, failed, aborted) and one line per soldier of that guest with news:
  promoted, wounded, killed or captured. A guest never sees the game's after-action screen.
- **Status line** (`CoopStatusLine`): every wait shows what it waits for: guests loading
  or reconnecting, a large history on its way, a turn hand-over, a save before the next map.
- **Mission start and end:** the connection closes while a map loads and reopens when
  everyone is back (`CoopLink`).
- **Saves:** host only, mid-mission and Ironman included (`CoopAutosaveMgr`,
  `CoopSaveGate`). In a mission the host autosaves at the start of every XCom turn. On the
  Avenger it also autosaves once a guest's changes have merged, at most once a minute
  (`AvengerAutosaveSeconds`), so a host crash there loses little of the guests' work. The
  Load screen tags the saves of a co-op campaign "CO-OP · with" and the players who joined
  it (`CoopSaveTags`, `UIScreenListener_CoopLoadScreen`). The tag is on the screen only;
  the save files stay as the game writes them.
- **Crash fixes:** the game's PvP lost-connection handling is skipped in co-op missions,
  and a guest leaving the Avenger pauses the world for a second first. Without that, the
  game's sound callback could run after the map was gone (`CoopHeadquartersController`).

## Settings

`Config/XComCoopCampaign.ini`, main keys:

| Key | Default | What it does |
|---|---|---|
| `CoopLink.DefaultPort` | 7778 | Port the host listens on |
| `CoopLink.ReconnectSeconds` | 600 | How long a guest keeps trying to reconnect, and how long a dropped guest's turn waits for it |
| `CoopLink.WaitForGuestsSeconds` | 120 | How long the host waits for guests after a map load, and how long a guest's soldiers wait for it to load the mission |
| `CoopAutosaveMgr.AvengerAutosaveSeconds` | 60 | On the Avenger, the shortest time between two host autosaves for guests' changes; 0 turns them off |
| `CoopLink.bAutoHostOnLoad` | true | Loading a co-op save opens the server |
| `CoopTactical.bSplitXComGroupAtStart` | true | One initiative group per player |
| `CoopTacticalController.bGateSelection` | true | Players select only their own soldiers |
| `CoopGuestRights.bHostDecidesCampaign` | true | Guests manage only their soldiers |
| `CoopJoin.bGateJoinOnMods` | true | The host refuses a guest whose mod list differs |
| `CoopSteamJoin.bSteamInvites` | true | "Invite a Steam friend" in the hosting dialog, and a co-op Steam invite joins the host |
| `CoopEditGate.EditScreens` | list | Screens that need the baton |
| `CoopEditGate.EditAlerts` | list | Alerts that need the baton: a button flies the Avenger, pays or starts a UFO chase |

## Known issues

- Steam invites ran on one Steam account with two copies of the game
  (`tools/steam_probe.py`): the invite, the join, a mission and the return to the Avenger,
  a load on the Avenger and hosting again after a load from the main menu work. The invite
  click in Steam, the host's Steam lobby with a second account, and Steam between two PCs
  are untested. A Steam invite takes one friend (the game's Steam lobby holds two
  players); a group of 3 or 4 hosts by address.
- A guest whose game quits over Steam is noticed after about 50-65 s, or after 180 s with
  a large campaign.
- A guest goes through the main menu during a mission launch (covered by the loading
  screen); only the host launches missions.
- A guest that joins mid-mission can lose its first turn.
- A campaign keeps no record of which player slots have had a player. When the host hosts a
  campaign again on the Avenger (Host co-op, or a loaded save), a new player who joins before a
  returning player takes the lowest free slot, and with it the soldiers of the player who had
  that slot. The returning player then gets another slot. Let the returning players join first.
- A guest that asks for a slot another game still plays joins as a new player: that game
  answers the host's roll call (5 s), so the guest gets a free slot and counts, with no
  soldiers until the host gives it some. This also happens to a player whose old game
  still answers after a restart. An old game that hangs or crashed misses the roll call:
  the host closes its connection, and the restarted game gets its slot back. If the old
  game was loading a map, the host waits for its load and 5 s more, but stops waiting for
  the load 30 s after it started: the restarted game can wait up to about 35 s for its
  slot.
- A resync reloads the Avenger on every guest, also on guests still in sync: the engine
  sends a history to every connection. An edit screen open on such a guest closes.
- A player whose network drops or whose game freezes is noticed after 180 s. The mod raises
  the engine's connection timeout from 60 s (`Config/XComEngine.ini`), because the host's
  game blocks for 98 s while it plays the movie after the first mission. Over direct IP a
  game that quits is noticed within about 7 s, after the host's roll call. While another
  player loads a map, the roll call waits for that player's answer, at most about 35 s from
  the start of its load.
- Mods that replace `UIUnitFlag` conflict with the owner tags. Mods that replace
  `XComHeadquartersController` conflict with the guest's Avenger exit. Mods that replace
  `UIStrategyMapItem_Region`, `UIStrategyMapItem_POI`, `UIStrategyMapItem_BlackMarket`,
  `UIStrategyMapItem_ResourceCache`, `UIStrategyMapItem_ResistanceHQ`, `UIScanButton`,
  `UIStrategyMapItem3D`, `UIStrategyMapItemAnim3D` or `UIStrategyMap_MissionIcon` conflict
  with the Geoscape's baton checks.
- A guest's visualization that times out while it waits for its turn is finished by the
  mod so the turn can start. The cause (an AI reveal timing out on the guest) is unknown.
- Popups (research done, new missions) show only on the machine on the Geoscape, which is
  the host's (found in the strategy prototype, not rechecked since).
- With 3 or 4 players, the changes of a guest that has control reach the other guests when
  control passes on, not while that guest plays. After a long turn with control the
  forwarded changes can be large; past the engine's batch limit the next holder reloads
  the host's campaign (a resync).
- The campaign fingerprint that finds out-of-sync copies covers finished research, not
  research or other projects in progress.
- The guest's mission report reads XP before the mission's XP is added, so with the full
  XP system (`bUseFullXpSystem`, off by default) it can miss a promotion. It does not list a
  soldier that is mind-controlled when a mission is lost as captured.
- With 3 or 4 players, a slot claim while the slot's live player applies a large history
  or plays a story movie (no load in progress) can miss that player's roll call answer:
  the claimant then gets the slot, and the live player joins again as a new player.

## Build

Needs the XCOM 2 War of the Chosen SDK (Steam), PowerShell 7, Python with
[uv](https://docs.astral.sh/uv/), and **copies** of the game used only for tests (never build
into or test with the install you play):

```powershell
$env:XCOM2_SDK = "<SDK dir>"            # ...\XCOM 2 War of the Chosen SDK
$env:COOP_WORKSPACE = "<workspace>"     # holds the test copies of the game, locks and run logs
$env:SYSINTERNALS_HANDLE = "<handle64>" # Sysinternals handle64.exe (download it yourself)
tools\setup_lab.ps1 -Instances 4        # once: clean-reference copy plus test-install, -b, -c, -d
tools\preflight.ps1                     # checks the tools, the SDK and the test copies
tools\build_mod.ps1                     # package in .build\Mods\WOTCCoopCampaign
```

The build compiles inside the SDK, so `build_mod.ps1` holds `<workspace>\locks\sdk.lock`
and builds run one at a time. Script test runs and game starts hold the same lock (see the
mutex note under [Tests](#tests-several-game-copies-on-one-pc)).

Build scripts: [X2ModBuildCommon](https://github.com/X2CommunityCore/X2ModBuildCommon)
(MIT, in `.scripts/`). They need Windows PowerShell 5.1; `build_mod.ps1` starts them there.

## Tests: several game copies on one PC

```powershell
uv run pytest                       # the default suite, two scenarios at once (two pairs of copies)
uv run pytest -n 0                  # the default suite, one scenario at a time
uv run pytest -k facility           # one scenario
uv run pytest -m long               # the long runs, an hour or more each
uv run pytest -m reference          # the single-player runs that co-op tests compare against
uv run pytest -m guide -n 0         # the screenshots of the player's guide (docs/guide), two copies on normal graphics
uv run pytest tests/offline -n 0    # the offline checks: no game, a few seconds
```

- The default suite leaves out three marks: `long` (`test_soak40`, the late-game runs), `reference` (a single-player
  run of what a co-op test compares against, such as `test_interrupt[solo]`) and `guide` (`tests/test_guide.py`, the
  runs that take the player's guide's screenshots on the game's Medium graphics preset; each run writes its
  labelled shots to `<run>\guide\<label>.png`). `-m <mark>` runs only that mark. Two pytest-xdist workers run the
  scenarios; a worker with no tests left takes the waiting tests of a busy one (`--dist worksteal`), so a long run
  holds up no queue of short ones.
- The offline checks (`tests/offline`) run before a lab run. They lint every lab test's scenarios against
  the mod's sources: each `@` step has a harness branch (and no earlier branch takes it), each line a
  test waits for, expects or forbids is one the mod logs or a known engine line
  (`tests/offline/data/known_lines.log`), each copy whose fingerprint the runner compares has an
  `@histinfo` step, and no mission is played to its end on counted turns: a copy that ends a fixed
  number of turns and then waits for the mission's end, which another copy brings after its own
  turns, hangs when the game gives a copy one turn more or less (it passes over a group none of
  whose soldiers can act). Such a copy ends its further turns with `@passturns` before its wait;
  `@passturns` stops when the mission ends on that map or the copy leaves the map (the mission's
  end, or a transfer to the mission's next map). They also run the runner's and the tests' log
  readers on lines copied from real lab runs (`tests/offline/data`), and coopkit's file work on a
  copy laid out in a temporary folder.
  `uv run python -m tests.offline.scenario_lint` prints the lint findings of every lab test.
- The script tests (`tests/offline/test_script.py`, `coopkit/scriptunit.py`) run the mod's UnrealScript
  without a game, from `tests/script/WOTCCoopScriptTests`, a test project compiled with the mod's source
  that never ships. Each test builds campaign state in a history of its own and calls the mod's code: the
  fingerprint, the holder's sweep, the squad slot rules, relay acks, the history pacer. Most run in the
  project's commandlet, which the SDK's `XComGame.com` runs in about 9 s. A commandlet has no template
  managers, so the tests of code that looks a template up (a staff slot, a mission's squad size, a
  loaded soldier's `IsSoldier`) run in the template mode: the SDK editor starts unattended, its template
  validation runs the tests, and the runner ends the editor before its window opens (about 12 s). There
  the fixtures stored with the mod's fingerprint format load as histories, and every fingerprint part,
  the soldiers' included, must equal the one the game logged. The first run after a source change
  builds the project (about 20 s, under the SDK lock); a run loads only this checkout's build.
  `uv run python -m coopkit.scriptunit [--templates] [name ...]` runs them by hand.
- The tests (`tests/`) build the mod once per source state and run scenarios through
  `coopkit`. A scenario is a list of steps per copy: console commands and `@` commands of the
  test bot in the mod (`CoopHarness`, `CoopExperiments`, `CoopContentTests`), such as
  `@connect`, `@waitstrategy`, `@launch`, `@waitmyturn`, `@endturn`, `@useability`, `@save`.
  The bot does nothing when its step list is empty (normal play).
- The bot logs one `CoopTest: {json}` line per event (ready, step, wait, hist, cutscene, done). A run
  checks every copy's log: it finished, no wait timed out, no desync, crash or broken version
  chain, every expected line, and equal campaign fingerprints at the end. Logs of every run
  go to `<workspace>\runs\<time>-<test>-<id>`, also when a run fails at start.
- Tests skip cutscenes. Each copy's bot (`CoopCutsceneSkip`) stops a movie as soon as it starts, as a
  player's skip key does, and skips the matinees of mission actions (the drop-ship intro, Chosen reveals,
  ADVENT troop drops) with `CANCELMATINEE`, the command the Escape key runs. A matinee that is not skippable
  jumps to its end. A story movie blocks the game until it ends (the first mission's 98 s movie, the 73 s
  loss movie); in a test it plays without that wait (`CoopCutsceneNarrativeMgr`), and the story goes on as
  after the movie. The bot also stops the movies the game lets no player skip, such as the final
  mission's end movie, which plays while the Avenger loads.
  Each skip logs `cutscene skipped <name> after <s> s`. `Scenario(cutscenes=True)` keeps the cutscenes, for
  a test of what a cutscene does to the run: `test_missionend` (the guest's connection outlasts the
  host's 98 s movie) and `test_soak40` (a real campaign). In normal play nothing is
  skipped: only the harness file a test run writes sets `bSkipCutscenes`.
- A run stops at the first failure no later step can undo: a harness wait that timed out, a
  `DESYNC` line, a report of the heap check (below), an engine line that came before a hang
  every time (`coopkit.runner.HANG`: the time-out of `X2Action_PlayMatinee` or
  `X2Action_PlayNarrative`), or a copy whose game exited before its last step. The runner then
  stops the copies, keeps every log and frees the copies; the test fails with the copy's tag,
  the wait, the line or the report, and that copy's log. A hang line stops the run 8 to 10
  minutes before the wait behind it would time out.
- `Scenario(desync=("B",))` lets copy B's `DESYNC` lines pass, for a test that breaks a
  guest's campaign on purpose (`@breaksync`) and expects the resync to heal it
  (`@waitresync N`, `test_resync`). `Scenario(allow_hang=True)` lets a run go on past a hang
  line, for a test of what follows one.
- Copies meet at conditions, not fixed times: `@waitloaded N` (host: the N-th time a guest
  finished loading a map) and `@sendfp` / `@waitfp [seconds]` (the waiting copy goes on once
  its campaign fingerprint equals the sender's).
- Saved campaigns (fixtures) spare a test the hours of play a long campaign takes. A fixture
  is a host's save in `<workspace>\fixtures\<name>`, with `fixture.json` beside it (missions,
  history size, frames, fingerprint, commit, date). `test_soak4` and `test_soak40` keep
  `soak4` and `soak40` when they pass; a newer run replaces it. `soak16` stays as it is:
  `test_soak16` made it at commit 987f429, and the comment above `test_fixture_join` says how
  to make it again. `Scenario(fixtures={"A": name})` puts it in that copy's
  SaveData before the launch, and the host loads it with `@loadfile {fixture}`.
  `test_fixture_join[<name>]` loads one, a new guest joins, and both play one more mission;
  it is skipped when the fixture does not exist. By hand:

  ```powershell
  uv run python -m coopkit.fixtures list
  uv run python -m coopkit.fixtures install soak4 test-install-c   # then the step @loadfile save_Fixture soak4
  ```

- A save's ID is its position among the SaveData file names in name order, not a number of
  its own: `save_Save 103` comes before `save_Save 98`. `@loadfile <file>` loads a file by
  name; in a restart's steps `{saved}` names the save the first process made last.
  `@loadnewest` loads the Load screen's top entry, as a player does; that order has minutes
  only, so a save and an autosave made in the same minute come in either order.
- Test copies are hard-link clones of `clean-reference`; files under `Config` and `Mods` are
  copied, since the game and the runner rewrite them. All run with `-nohomedir`, so saves,
  config and logs stay inside the copies. `preflight.ps1` checks `clean-reference` against
  the manifest `setup_lab.ps1` wrote.
- The copies come in pairs: `test-install` + `-b` (host port 7778) and `-c` + `-d` (7878).
  A test leases a pair, or both for three or four copies, through lock files in
  `<workspace>\locks`, so several test processes can share the copies. `COOP_PAIR=0` or `1`
  keeps a one- or two-copy test on that pair.
- Leases go first come, first served. A waiting test puts a ticket in
  `<workspace>\locks\queue` and takes a pair only when no older ticket that could use that
  pair waits: a two-copy test behind a waiting four-copy test waits, even with a pair free.
  A waiting test logs whom it waits for (`lab: waiting for pair-0 behind <ticket>`). The
  ticket of a test process that ended counts no more. While `<workspace>\locks\HOLD` exists,
  no lease starts; the runs already going finish. A hold whose reason starts with `legacy:`
  stops only test processes from before the memory limits below.
- The lab protects the PC it shares with you. At most four copies, both pairs, run at once;
  `COOP_MAX_COPIES` raises or lowers that limit, and a test with more copies than the limit
  fails at once. A lease waits in the queue as long as the runs ahead of it take, which can
  be hours. A lease also waits until Windows has the commit memory for its copies, 10 GB each
  (`COOP_COPY_COMMIT_GB`), plus 8 GB left for your own programs (`COOP_SPARE_COMMIT_GB`).
  Four copies beside other large programs once used up the machine's commit and crashed it.

  ```powershell
  uv run python -m coopkit.lab status                             # leased pairs and runs, queue, hold
  uv run python -m coopkit.lab hold "Ann: rebuilding the copies"  # who and why
  uv run python -m coopkit.lab release                            # new leases start again
  ```

- XCOM 2 creates the mutex `UnrealEngine3_8` first; when it already exists, `XCom2.exe` exits
  with code 1 before it opens its log. The SDK's compiler (`XComGame.exe`: every build and
  script test run) creates the same mutex for its whole run. The runner starts a copy under
  `<workspace>\locks\sdk.lock`, only once no process holds the mutex, and closes the handle
  inside the copy right after start (same user, no admin), found with `handle64.exe`; then
  the next copy starts. A holder outside the lab's locks (a compile by hand, XCOM 2 from
  Steam) delays a start up to 5 minutes, and a build up to 10 minutes. Past that, or when a
  copy still exits at start, the run ends with a `LabFailure` that names the cause: the lock,
  or the processes that can hold the mutex. pytest reports a `LabFailure` as an error
  (`LAB FAILURE`), not as a failed test: the run says nothing about the mod.
- Copies stay out of the way: every audio session of a copy stays muted for its whole life,
  their windows sit in a 2x2 grid on the first monitor that is not the primary one
  (`COOP_MONITOR=<index>` picks another), and no console window opens. A copy takes the
  keyboard focus at start and at map loads;
  the runner gives it back to your window, unless the mouse cursor is on that copy (Alt+Tab
  into a copy with the cursor elsewhere gets undone too). To give it back, the runner first
  sends a key code no keyboard has, which Windows requires; it lands in the copy.
  `COOP_FOCUS_HANDBACK=0` turns the hand-back off: copies keep the focus they take, and the
  runner sends no key.
- A run with `normal_graphics` (the guide's screenshots) plays in a 1280x720 window;
  `COOP_NORMAL_SIZE=1920x1080` sets another size.
- A locked session stops the copies. While a run holds the lab, the runner keeps the PC
  awake: it asks Windows to keep the system and the display on, and taps F15 (a key no
  keyboard has) once you have been idle for `COOP_KEEP_AWAKE_SECONDS` (default 60), so the
  secure screen saver never starts. It stops when the run ends. `COOP_KEEP_AWAKE=0` turns
  it off; `uv run python -m coopkit.awake [minutes]` holds it by hand.
- Some crashes leave no game crash report. With Windows' `LocalDumps` setting on, Windows
  writes a minidump for them, and `tools/minidump_info.py` reads it without a debugger.
- Every lab run loads a double-free detector into every game process (the heap check):
  `tools/coophook`, a Rust DLL the runner builds with cargo, so lab runs need the Rust toolchain.
  It watches the game's allocator (tbbmalloc). At the first block freed twice it logs the native
  stack to `<run>\heap\<tag>\<pid>.log` and ends the game with exit code `E0C0DF01`, before the
  allocator gets the second free; the runner stops the run, and the test fails with the report.
  `RunResult.heap` holds the logs. One double free is the engine's own: at every exit after a
  network connection, `UObject::StaticExit` destroys each event manager that shares the class
  default's critical section, and each frees it. The hook logs it as `engine exit double free`
  and lets the exit go on; `RunResult.notes()` counts it, and it fails no test. Any other stack
  still ends the game. `Scenario(heap_check=False)` runs the game's allocator as it
  ships, without the check: `test_soak40` and `test_soak40_solo` do. `test_soak2_heap` also checks
  that the detector loaded in both copies.
- `COOP_DIAG_DUMPS=<folder>` attaches ProcDump (`COOP_PROCDUMP`, default
  `<workspace>\..\tools\sysinternals\procdump\procdump64.exe`) to each copy. It writes a full dump
  (about 6 GB) at the first access violation, and with the heap check at its first report. The host
  also raises an unhandled thread-naming exception (406D1388), which ProcDump dumps too and which can
  use up its two dumps. `tools/mdmem.py` reads memory from a full dump.

Last results: see the Co-op Anything write-up (`games/xcom-2/README.md`).

## Credits and license

Strategy-layer prototype by EvilMask587; campaign and mission co-op built on it. See
`LICENSE` (MIT).
