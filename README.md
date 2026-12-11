<h1 align="center">WOTC Co-op Campaign</h1>

<p align="center">
Play one XCOM 2: War of the Chosen campaign together with up to three friends. Everyone is on
the same Avenger, everyone commands their own soldiers, and in missions everyone acts in the same
turn.
</p>

<p align="center"><img src="docs/media/shared-queued.gif" width="880" alt="Bob's mission in a shared turn: the turn counter reads SHARED TURN, Ann is acting, 2. Bob confirms a shot and the counter reads You're next after Ann; once Ann is done, the camera moves to Bob's soldier, the shot goes off and the counter reads You are acting"></p>

Works with XCOM 2: War of the Chosen on Steam for Windows. Early testing: friends have played
it together, and automated tests play long campaigns, but expect rough edges.

The [player's guide](https://magiccat3022.github.io/xcom2-wotc-coop-campaign/guide/) walks through
every co-op screen in the order you meet it, with a screenshot of each.

**Contents:** [Install](#install) · [Start a co-op campaign](#start-a-co-op-campaign) ·
[Share the soldiers](#share-the-soldiers) · [Missions](#missions) ·
[Turns one after another](#turns-one-after-another) ·
[On the Avenger](#on-the-avenger) · [When someone drops or leaves](#when-someone-drops-or-leaves) ·
[Saves](#saves) · [Settings](#settings) · [Logs and bug reports](#logs-and-bug-reports) ·
[Known limits](#known-limits) · [Contributing](#contributing)

## Install

Every player needs, before installing:

- XCOM 2: War of the Chosen from Steam, on Windows. The mod's native part knows only the Steam
  game's current `XCom2.exe`.
- The Community Highlander. Subscribe to
  [X2WOTCCommunityHighlander](https://steamcommunity.com/sharedfiles/filedetails/?id=1134256495) on the
  Steam Workshop and wait until Steam has downloaded it.
- With the Alien Hunters DLC, also subscribe to
  [[WOTC] Alien Hunters Community Highlander](https://steamcommunity.com/sharedfiles/filedetails/?id=2534737016).
  The Community Highlander needs it with Alien Hunters. Co-op works without it, and the installer and
  the main menu warn you. Leave it out without the DLC. The host's game compares it like any mod, so
  the players in one game all run it, or none does.
- Windows Smart App Control turned off. While it is on, Windows blocks the native part and XCOM 2
  does not start. Turn it off in Windows Security > App & browser control > Smart App Control
  settings. On most Windows builds you cannot turn it back on without reinstalling Windows.

Then every player runs this in PowerShell with XCOM 2 closed:

```powershell
irm https://raw.githubusercontent.com/MagicCat3022/xcom2-wotc-coop-campaign/master/install.ps1 | iex
```

Or download `WOTCCoopCampaign-<version>.zip` from the
[latest release](https://github.com/MagicCat3022/xcom2-wotc-coop-campaign/releases), unzip it and
double-click `install.cmd`.

The installer finds War of the Chosen in your Steam libraries, puts the mod in the game's `Mods`
folder and turns it on. Your other mods stay as they are. It also adds the mod's native part, which
co-op needs: `WOTCCoopNative.asi` and its settings file `WOTCCoopNative.ini` in the game's
`Binaries\Win64\scripts` folder, and [Ultimate ASI Loader](https://github.com/ThirteenAG/Ultimate-ASI-Loader)
as `Binaries\Win64\dinput8.dll`, which loads the native part when the game starts. When another mod
already brought Ultimate ASI Loader, under any of its file names, the installer uses that copy.

In Steam, choose **Play → Open Original Mod Launcher**. Select **War of the Chosen** and enable
**WOTC Co-op Campaign** and the Community Highlander. You can also use
[Alternative Mod Launcher](https://github.com/X2CommunityCore/xcom2-launcher). **Open New Mod Launcher**
can omit this local install and start the game without co-op. Check for **JOIN CO-OP** on the main menu.

The installer checks everything before it writes a file. It stops with a message and installs
nothing when:

- XCOM 2 or its launcher is running.
- The release files are damaged or incomplete.
- `XCom2.exe` is not the Steam version the native part knows, for example after a game update the
  mod does not support yet.
- Smart App Control is on. In evaluation mode the installer goes on and warns you.
- The mod is also installed from the Steam Workshop.
- The Community Highlander is not installed.
- `Binaries\Win64\dinput8.dll` is another program's file, not Ultimate ASI Loader.

When Alien Hunters is installed without its Community Highlander, the installer warns you and still
installs the mod.

In the game, co-op refuses to host or join, and says why, when the Community Highlander is missing
or older than 1.32.0, when the native part is missing, or when it does not know the game's
`XCom2.exe`. After the game crashes twice in a row, the native part starts in safe mode and co-op
stays off until the next start. When Alien Hunters runs without its Community Highlander, the main
menu warns you once per game start, and co-op still hosts and joins. The Community Highlander shows
its own message about it on the main menu too, until you have run the Alien Hunters Community
Highlander once.

Run the installer again to update. An update replaces `WOTCCoopNative.ini` with the release's and
keeps a changed one as `WOTCCoopNative.ini.bak`. [Installer options](#installer-options) has the
rest.

**Every player needs the same mods.** The host's game checks each friend's mod list when they
join, and tells both of you which mods differ:

<img src="docs/media/mods-differ.png" width="620" alt="The window MODS DO NOT MATCH, telling the player to install or turn off the listed mods, restart the game and join again, and listing the mod the host lacks in red">

## Start a co-op campaign

**The host** starts or loads a campaign, presses Escape on the Avenger, picks **Co-op** in the pause
menu, and clicks **HOST CO-OP**. The hosting window shows the address your friends join at, and its
**Copy** button puts it on the clipboard.

**To start a campaign as a co-op one**, tick **Co-op campaign** among the options at the bottom of the new
campaign screen. The game hosts by itself in the first mission, or the tutorial, and opens the hosting
window there. A friend who joins the running mission watches the first turn. The next turn starts once
their game shows the mission, and from it the soldiers are shared out between you, the host first, and a
notice says who plays whom. For a campaign you already have, host from the pause menu's **Co-op** item.

**Each friend** clicks **JOIN CO-OP** on the main menu and enters the host's address. Hosts you
joined before are listed, so next time it is one click:

<img src="docs/media/join-recent.png" width="612" alt="The JOIN CO-OP box with a host joined before, its address and the date, then Enter an address and Cancel">

**One friend on Steam?** The host turns on the Steam overlay (Steam, **Settings**, **In Game**)
and clicks **Invite a Steam friend** in the hosting window instead, before anyone joins. Your
friend accepts the invite in Steam and joins with no address and no router setup.

### The co-op screen

Press Escape (Start on a pad) and pick **Co-op** in the pause menu, on the Avenger or in a mission.
The screen lists each player: their tag, their name, what they are doing, and the soldiers they
move. A friend who dropped out of a mission shows how long the mission still waits for them.

The host also gets these actions:

- **HOST CO-OP** hosts the campaign and opens the hosting window.
- **INVITE A STEAM FRIEND** invites a friend through Steam, as in the hosting window.
- **ADDRESS AND MISSION TURNS** opens the hosting window again while you host.
- **GET GUESTS' LOGS** has each friend's game send the mod's log lines to the host now. It shows only
  with `bShowDebugTools=true` in the mod's `Config\XComCoopCampaign.ini`. A friend's game also sends
  them by itself, so a bug report needs no step from friends: see
  [Logs and bug reports](#logs-and-bug-reports).

Friends see the same list, with no actions.

### Playing over the internet without Steam

Friends on the same home network use the address the hosting window shows. Friends elsewhere
connect to the host's public address, so the host's router has to let the game through once:

1. Find your PC's address: run `ipconfig` and note the IPv4 address, such as `192.168.1.20`.
2. Open your router's settings page (often `192.168.1.1`; the router's label says) and find
   **Port forwarding**.
3. Add a rule: **UDP**, port **7778**, to your PC's address. Save.
4. The first time you host, Windows asks whether XCOM 2 may use the network: allow it.
5. Give your friends your public address (search "what is my IP").

The rule lets anyone on the internet reach the game's port, so turn it off when you stop hosting.

## Share the soldiers

The host gives each soldier to a player with the **OWNER** row at the end of the Armory soldier menu.
Press Left or Right, or click an arrow, to pick the player.
That player then edits the soldier, picks its gear and plays it in missions.

<img src="docs/media/armory-owner.png" width="290" alt="The end of the Armory soldier menu: Dismiss and the row OWNER, with the name ANN between two arrows, and the help text under the menu">

In Squad Select every soldier shows its player under the card, in the player's colour. The host
changes it with the arrows of the name: click one, press Page Up or Page Down on the selected
soldier, or use the right stick on a pad.

- On an empty slot, the arrows choose whose soldier may fill the slot.
- On a slot that holds a soldier, the arrows only preview the next player: the strip reads
  `< BOB GIVE >`. Click **GIVE**, or press Enter (A on a pad), and the game asks "Give Rk. Karl
  Müller to Bob?" with **Keep** and **Give**. **Give** hands over the soldier and the slot together.
  Escape (B) drops the preview. **Launch** (X on a pad) asks the same question first for each
  soldier whose strip still shows a preview, from left to right, then launches the mission.

<img src="docs/media/squad-select.png" width="880" alt="Squad Select with six soldiers and, under each card, a tab with its player's name between two arrows in the player's colour: BOB, ANN, ANN, ANN, BOB, BOB; the first card is selected and shows Edit and Remove">

The soldier list tags each soldier with its player. Friends watch the squad as the host picks it:
their **SQUAD** panel on the Avenger lists the soldiers with their players and says who is
picking. **Open Squad Select** at the end of the panel opens a Squad Select of their own. A friend
changes the loadouts of their own soldiers there, without asking for command. Edit, Remove, Promote
and Launch stay off, and other players' soldiers are read-only. A change shows at once, and the
host's game checks it. When another player took the same item first, the change is undone with
the game's error sound, and a notice names the player who took it.

<img src="docs/media/squad-view.png" width="880" alt="A friend's Avenger with the panel SQUAD and the line Ann is picking the squad, listing six soldiers with their players, then the line Your loadouts with the button Open Squad Select; at the top right the co-op tag reads Co-op (2) · Command: Ann">

Some changes still need command of the Avenger: weapon upgrades, soldier appearance and implants.
A friend makes them through their own Armory, which asks the player with command. When another mod
replaces Squad Select (robojumper's, for one), the panel has a **Loadout** button for each of the
friend's soldiers instead of **Open Squad Select**. The button gives the friend command for that
one change. The host's Squad Select waits under a dialog that names the change, and its **Take
command back** button ends it.

In a mission, the host changes who plays a soldier with **Assign soldiers** on the co-op screen
(Escape, then **Co-op**). Pick a soldier, then a player, and answer **Give**. The new player takes
the soldier at the start of the next XCOM turn. Until then the soldier's row reads "Ann now, Bob
next XCOM turn". The soldier keeps its new player after the mission.

## Missions

All players act in the same XCOM turn, one action at a time, and the aliens move after it. Confirm an
action with one of your own soldiers. You can select any soldier to look at it, and Tab cycles through
your own. An action with a friend's soldier plays the game's "no" sound, and a notice names the
friend who moves it.

The turn bar reads **SHARED TURN** when the turn begins. Then the turn counter under the mission
timer stays for the whole turn: **SHARED TURN**, a line, and a number. The number is how many
players the turn still waits for: those who have not pressed End Turn and have a soldier that can
act. A friend who dropped counts as ready, and their soldiers hold position until they are back. The
line says who acts and where your action stands: "Players not ready" while nobody acts, "You are
acting", "Ann is acting", or "You're next after Ann" when your action waits. When the turn waits more
than 2 seconds for a friend's game, the line says "Waiting for Bob". When the friend who acts drops,
it says "Bob lost contact" at once. The counter hides while the aliens move.

If a friend is acting, your action waits and goes off when they finish. While it waits it shows on
the map for both of you: the path of a move, or the target of an attack. Press **Esc**, or
right-click the soldier, to cancel it. If their action changed what yours needs, the game drops your
action with its error sound, and a notice says why in the game's words, for example "This ability is
not available for this target." or "The situation changed. Give the order again." End Turn also
cancels a waiting action. Press **End Turn** when you are done; the aliens move when every player
has pressed it. When a friend is still loading the mission or has dropped, a **WAITING** box under
the counter says so.

The first turn of a mission starts when every friend's game shows the mission map, and it starts on
every screen at once. Until then nobody can act, and the host's **WAITING** box names the friend who
is still loading, with a **Start without Bob** button. A friend whose game drops while it loads does
not hold the start: the turn starts, and their soldiers hold position until they are back.

Bob's screen at the start of the turn:

<img src="docs/media/shared-start.gif" width="880" alt="Bob's mission at the start of a shared turn: the turn bar SHARED TURN at the bottom and the game's SQUAD CONCEALED label at the top, then the turn counter at the top right reads SHARED TURN, Players not ready, 2">

Ann presses End Turn:

<img src="docs/media/shared-ready.gif" width="880" alt="Bob's mission in a shared turn: the turn counter reads SHARED TURN, Ann is acting, 2; when Ann presses End Turn it reads Players not ready, 1, and then You are acting, 1">

While a friend acts, you watch it live, on the map and without a text box. A ring in their colour
marks the tile under their cursor, with their name over it. A second ring marks the soldier they
picked, a pulsing ring marks the unit they aim at, and a ribbon shows the path of a move they plan.
Each ability they use shows as a notice at the bottom right, for example "Reload" with the soldier's
name.

**Talk without voice chat.** Press **H** to open the chat window and type a message: up to 120
characters, Enter sends, Escape closes. **Alt + left click** on the map drops a ping everyone sees
and hears. An arrow points to it when it is off screen:

<img src="docs/media/ping-chat.gif" width="880" alt="The host's mission during Bob's turn, with the turn bar BOB'S TURN at the bottom: Bob's ping appears next to one of Ann's soldiers, the game's dashed marker on the tile and a label with an exclamation mark and the name Bob in Bob's player colour, then Bob's chat line Bob: Moving up on the left shows at the left edge">

When the host launches a mission, friends see it load step by step and join by themselves:

<img src="docs/media/launch-loading.gif" width="880" alt="A friend's screen: the Avenger with the co-op tag Co-op (2) · Command: Ann and the notice You joined Ann's campaign, then the drop-ship briefing TRAVELING TO DROP POINT with the mission name Operation Glass Bell, its objectives and location Ruins of Tijuana, then the black map with the load animation and the mission map with the turn bar ANN'S TURN">

On the way back, each friend's screen shows how the mission went. Back on the Avenger, each friend
gets a summary of the whole squad: each soldier's player, kills, wounds with the days to heal,
promotions, deaths and captures, and the rewards:

<img src="docs/guide/img/debrief.png" width="880" alt="A friend's Avenger with the MISSION SUMMARY dialog: Operation Spectral Stranger: Mission successful, then four soldiers with their players Ann and Bob, kills and status: ACTIVE, CAPTURED, LIGHTLY WOUNDED 5 Days with Promoted to Squaddie, and KIA. Below them the reward 150 Supplies, the line Waiting for Ann to finish reviewing the mission, and Close">

Known limits of shared turns:

- With two players, friends watch an action while it plays, and the next action can follow within about
  a second. With three or four players, expect a few seconds between actions, about 5 seconds after a
  move.
- A player who has the turn and does nothing gives it back after 15 seconds; the others wait until
  then.
- A waiting action is dropped, and you confirm it again, when an earlier action changed its soldier, its
  target or its path. Destroyed cover does not count, nor does a large unit standing on the path or a
  unit that walks into a grenade's area.
- The Templar's Ghost, a hacked robot and an alien under mind command belong to the player whose
  soldier made them. Units that join without an owner, such as the VIP, are the host's.
- When the Chosen arrive in the middle of a turn, the turn starts again, and every player presses
  End Turn again.
- A save made during a shared turn does not keep whose action is next.
- If a friend's game hangs on an animation while that friend has the turn, the others wait up to
  2 minutes; then the friend's game skips the animation and gives the turn back.
- Automated tests play shared turns in single missions, not yet in whole campaigns.

## Turns one after another

The host can give each player a turn of their own instead. The host opens the hosting window (pause
menu, **Co-op**, then **HOST CO-OP** or **ADDRESS AND MISSION TURNS**) and sets **Mission turns**
before launching a mission. Its arrows switch between shared turns and turns for each player, and
the game remembers the choice. Friends change nothing: the turn bar shows the mode when the first turn starts. A
mission keeps the mode it was launched with, also when a save of it is loaded.

The first turn of a mission waits for every friend's game to show the mission map, as a shared turn's
does, with the same **WAITING** box and **Start without Bob** button.

Then everyone takes their own turn: the host first, then each friend, then the aliens. The game's
own turn bar names the player whose turn it starts, for a few seconds. The turn counter reads
**YOUR TURN** with a line such as "Bob watches", or **ANN'S TURN** with "You watch". You select and
move only your own soldiers; click a friend's soldier and a notice tells you whose it is. You watch
a friend's turn with the same rings and notices, and your soldier panel hides until your turn
starts:

<img src="docs/media/turn-handover.gif" width="880" alt="The host's mission: Ann's turn ends and her soldier panel hides. The turn bar BOB'S TURN appears, the turn counter at the top right reads BOB'S TURN, You watch, and a green ribbon shows the path of the move Bob plans">

## On the Avenger

The host has command of the Avenger: research, building, the Geoscape and launching missions.
Friends look around freely, and a soldier's overview needs no command. A friend who opens a screen that changes one of
their own soldiers, such as the loadout, gets command at once. When the player with command scans the Geoscape or has a
screen open that changes the campaign, that player answers first, and the question names the soldier. The scan waits
while the question is open and goes on if that player keeps command. While that player answers one friend, another
friend's request gets no question: the friend is told to ask again in a moment. A scan stops when command moves on, and
a notice tells both players why.

**The co-op tag** sits at the top right under the resource bar. It reads "Co-op (2) · Command: Ann":
how many players are in the game and who has command. A host that nobody has joined reads
"Co-op (1) · Waiting for players". Click the tag, or press **C** (the Back button on a pad, in the
Avenger's rooms), to open the **CO-OP PLAYERS** panel under it. The panel has one row for each
player, with their name in their colour, and at the right what they do: "In the
Armory", "Watching a cutscene", or nothing while they look around the Avenger. Under the players,
one row for each action that applies now: **ASK FOR COMMAND** (**TAKE COMMAND** on the host),
**FOLLOW ANN**, **CHAT**, and on the host **HOST ADDRESS**. Click a row, or move with Up and Down
and press Enter (A on a pad). Escape (B) closes the panel. The panel hides over the game's own
screens, while Central's portrait shows, and while you follow another player; the tag is not drawn
in missions.

<img src="docs/media/players.png" width="620" alt="The co-op tag Co-op (2) · Command: Ann, and under it the CO-OP PLAYERS panel: the rows Ann and Bob (you), then ASK FOR COMMAND, FOLLOW ANN and CHAT">

To build or research yourself, click **ASK FOR COMMAND**. The player with command gets the
question and answers it:

<img src="docs/media/ask-control.gif" width="880" alt="Bob asks for command. Ann's Avenger shows the dialog Hand over command? with the line Bob asks for command of the Avenger and the buttons Keep command and Hand over command; Ann clicks Hand over command. Bob's tag then reads Co-op (2) · Command: you and a notice says You have command">

The host can always take command back. With three or four players, a friend asks whoever has
command at the moment.

**Notices.** What happens in the co-op shows as the game's own notices at the bottom left of the
Avenger (the bottom right in a mission). Each has a short title and a whole sentence, for example
"Ann: Kept command", "Co-op: You joined Ann's campaign", or "Join refused: Cleo's co-op mod
differs". What the player with command does shows the same way, one notice for each action.

**Chat.** Press **H**, or click **CHAT** in the panel, to open the chat window at the left edge.
Type up to 120 characters; Enter sends and Escape closes the row. Every player sees "name: text" in
the sender's colour. Over the Armory, Squad Select and other menus the window hides, and a line
that arrives shows as a notice with the sender as its title.

**Follow** puts you on the same screens as the player with command, so you see the research list
or the soldier they are looking at. The **FOLLOW ANN** row is in the panel while a friend has
command and you look around the Avenger. While you follow, the tag and panel hide, and a thin
follow bar at the top edge takes their place. It reads "Watching Ann" and has **Stop following** and
the command button (**Ask for command** or **Take command**). H still opens the chat.

<img src="docs/guide/img/follow-research.png" width="880" alt="A friend following the host into the research list, with the follow bar at the top edge: Watching and the host's shortened name, Stop following and Ask for command">

## When someone drops or leaves

**A friend drops in a mission.** Their soldiers wait for them, with no time limit, and everyone sees
who is missing and for how long. Their game reconnects by itself and they play on; with turns one
after another, their turn starts again. In a shared turn their soldiers hold position and the friend
counts as ready, so the others can end the turn; the friend plays on with their soldiers once they
are back, in that turn or the next. Only the host can end the wait: **Take over now** plays their
soldiers until they are back:

<img src="docs/media/drop-wait.gif" width="880" alt="The host's mission during Bob's turn: the turn counter reads BOB'S TURN, You watch. Bob drops, and the WAITING box under the counter says Bob dropped 0:02 ago, their soldiers wait for them, with the Take over now button. The host presses it and the counter changes to YOUR TURN">

Once you press it, you play their soldiers:

<img src="docs/media/drop-takeover.gif" width="880" alt="The host's mission after Take over now: the turn counter reads YOUR TURN, a notice says Bob is away and you play for them, and the host moves one of Bob's soldiers">

**A friend leaves a mission** from the pause menu: the host plays their soldiers straight away.

**The host goes to the main menu or crashes.** Friends wait on this screen and rejoin by
themselves once the host loads the latest save; their game keeps trying until then, or until they
press **Stop waiting**. If the host quits the game, friends are told the session ended.

<img src="docs/media/host-left.png" width="730" alt="ANN LEFT: Ann left the campaign. The step Rejoining Ann, You rejoin when Ann is back in the campaign., and a Stop waiting button">

Any screen that waits for the host offers **Stop waiting** after two minutes. A friend whose game
cannot load the mission map sees the reason and **Stop waiting** within seconds.

## Saves

Only the host saves, Ironman included. The host's game also saves by itself at the start of every
turn in missions, and on the Avenger after a friend's changes. Friends' Save and Load are greyed
out, and so is Restart Mission: the host restarts a mission for everyone.

Co-op saves are tagged on the Load screen with the players who joined:

<img src="docs/media/load-screen.png" width="528" alt="The Load Game screen with saves tagged CO-OP, with Bob">

Loading a co-op save starts hosting again, and friends who dropped reconnect by themselves. When
you load an older save, let the friends who played before join first, so each gets their own
soldiers back.

## Settings

The settings are in `XComGame\Mods\WOTCCoopCampaign\Config\XComCoopCampaign.ini` inside the game
folder. Updating the mod replaces this file, so change them again after an update.

| Setting | Default | What it does |
| --- | --- | --- |
| `DefaultPort` | 7778 | The port the host uses. Friends then join at `address:port` |
| `WaitForGuestsSeconds` | 120 | How long the host waits for friends to load a mission before the friends already back get it; a friend's soldiers wait for them with no time limit |
| `AvengerAutosaveSeconds` | 60 | Shortest time between two Avenger autosaves for friends' changes; 0 turns them off |
| `bHostDecidesCampaign` | true | Friends need command for research, building and the Geoscape |
| `bGateJoinOnMods` | true | Refuse a friend whose mods differ |
| `bSteamInvites` | true | Show **Invite a Steam friend** in the hosting window and on the co-op screen |
| `TurnMode` | Shared | `PerPlayer` gives each player a turn of their own ([Turns one after another](#turns-one-after-another)); the host's **Mission turns** button overrides it |

## Logs and bug reports

The mod keeps the logs of your last 10 games of XCOM 2 that took part in co-op, in
`Documents\My Games\XCOM2 War of the Chosen\XComGame\CoopLogs`, one folder per game, named by the
time the game started. It copies them at the next start of XCOM 2, so it keeps a game that crashed
too. Each folder holds the game's `Launch.log`, the log of the mod's native part, the game's crash
records and the co-op settings files.

A friend's game sends the mod's log lines to the host's game: after each mission, when the friend
opens the pause menu or leaves, and when it joins again after a drop or a crash. It waits while a
campaign or a map loads. The host's folder for that game then holds each friend's log too, as
`guest-<player>-<session>.log`.

For a bug report, run this in PowerShell, with XCOM 2 open or closed. The host's zip has every
friend's log; a friend whose game crashed sends a zip too, since the crash records stay on their PC.

```powershell
irm https://raw.githubusercontent.com/MagicCat3022/xcom2-wotc-coop-campaign/master/tools/collect_logs.ps1 | iex
```

or `collect_logs.ps1` from the release zip. It writes `WOTCCoop-logs-<date>-<time>.zip` on the
Desktop with the kept logs, the logs of the game since its last start and the mod's settings. Send
that file with your report. It holds no passwords; it does hold your Windows version, your graphics
card, the mods you have on, and the names of the PC and the saves.

To keep no logs, set `KeepLogs=0` in `WOTCCoopNative.ini` in the game's `Binaries\Win64\scripts`
folder. An update of the mod sets it back to 1.

## Known limits

- Steam invites take one friend. A group of three or four joins by address. Steam invites have
  been tested with one Steam account so far.
- Only the host launches missions and saves.
- A game that freezes, or a network that drops, is noticed after about 30 seconds. A game that
  quits is noticed within seconds. A story movie or a map load is no freeze: the other players wait
  for it.
- A friend who joins in the middle of a mission can miss their first turn.
- A friend whose game closes while the host builds a mission holds the first turn for up to 2
  minutes, or until the host clicks **Start without**: the host cannot tell during the build.
- If two players' games ever drift apart, every friend reloads the host's campaign. An open
  screen on their side closes.
- With three or four players, other players see a friend's Avenger changes when command passes
  on, not while that friend works.
- With a mod that replaces Squad Select (robojumper's, for one), a friend's squad panel has a
  **Loadout** button for each of their own soldiers and no Squad Select of their own. The button
  lends them command for that one change.
- A friend's own Squad Select cannot make weapon upgrades, appearance changes or implants. Those
  need command, through the friend's Armory.
- Quitting to the main menu can crash the game.
- A notice "Bob left the campaign" can show for a friend who did not leave.
- A friend who takes a free seat in the middle of a mission gets no join notice.
- When the PC's clock jumps for daylight saving time, every friend drops once and reconnects.
- The base game's own chat on **J**, used by a friend, sends their Steam name, not their co-op name.
  Use **H**.
- Mods that replace the same parts of the game as this mod don't work with it: mission turns, aim
  and suppression, the Geoscape's map items and scan button, autosaves, and the
  Avenger's game setup. The full list is in `Config\XComEngine.ini` in the mod's folder.

## Reference

<details>
<summary><strong>Installer options</strong></summary>

<a id="installer-options"></a>

Pass options like this:

```powershell
& ([scriptblock]::Create((irm https://raw.githubusercontent.com/MagicCat3022/xcom2-wotc-coop-campaign/master/install.ps1))) -Uninstall
```

or after `install.cmd` in a command prompt.

| Option | Effect |
| --- | --- |
| `-Uninstall` | Remove the files the installer added and turn the mod off. Ultimate ASI Loader stays when another mod's plugin needs it |
| `-Version v0.3.0` | Install that release instead of the newest. A release before v0.3.0 has no native part and installs the mod alone |
| `-GameDir "<...>\XCOM 2\XCom2-WarOfTheChosen"` | Use this game folder when the installer can't find it |

The installer needs no administrator rights. It refuses to run while XCOM 2 or its launcher is
open.

</details>

## Contributing

How the mod works inside, how to build it, and how its tests run: [CONTRIBUTING.md](CONTRIBUTING.md).

## Credits and license

Strategy-layer prototype by EvilMask587; campaign and mission co-op built on it with the
[Co-op Anything](https://github.com/cranebeaker/coop-anything) playbook. [MIT](LICENSE).
The native part loads through [Ultimate ASI Loader](https://github.com/ThirteenAG/Ultimate-ASI-Loader)
by ThirteenAG (MIT).
