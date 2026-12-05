<h1 align="center">WOTC Co-op Campaign</h1>

<p align="center">
Play one XCOM 2: War of the Chosen campaign together with up to three friends. Everyone is on
the same Avenger, everyone commands their own soldiers, and each player takes their own turn in
missions.
</p>

<p align="center"><img src="docs/guide/img/watch-feed.png" width="880" alt="A mission seen by the host while Bob plays: the turn box BOB'S TURN, You watch, a box saying Bob has Rk. Sergey Ilyushin selected and that Bob used Reload, and Bob's chat line Moving up on the left at the left edge"></p>

Works with XCOM 2: War of the Chosen on Steam for Windows. Early testing: friends have played
it together, and automated tests play long campaigns, but expect rough edges.

The [player's guide](https://magiccat3022.github.io/xcom2-wotc-coop-campaign/guide/) walks through
every co-op screen in the order you meet it, with a screenshot of each.

**Contents:** [Install](#install) · [Start a co-op campaign](#start-a-co-op-campaign) ·
[Share the soldiers](#share-the-soldiers) · [Missions](#missions) ·
[Experimental: shared turns](#experimental-shared-turns) ·
[On the Avenger](#on-the-avenger) · [When someone drops or leaves](#when-someone-drops-or-leaves) ·
[Saves](#saves) · [Settings](#settings) · [Known limits](#known-limits) ·
[Contributing](#contributing)

## Install

Every player runs this in PowerShell with XCOM 2 closed:

```powershell
irm https://raw.githubusercontent.com/MagicCat3022/xcom2-wotc-coop-campaign/master/install.ps1 | iex
```

Or download `WOTCCoopCampaign-<version>.zip` from the
[latest release](https://github.com/MagicCat3022/xcom2-wotc-coop-campaign/releases), unzip it and
double-click `install.cmd`.

The installer finds War of the Chosen in your Steam libraries, puts the mod in the game's `Mods`
folder and turns it on. Your other mods stay as they are. Start XCOM 2 and check that **WOTC Co-op
Campaign** is ticked in the launcher.

Run it again to update. [Installer options](#installer-options) has the rest.

**Every player needs the same mods.** The host's game checks each friend's mod list when they
join, and tells both of you which mods differ:

<img src="docs/media/mods-differ.png" width="620" alt="The window MODS DO NOT MATCH, telling the player to install or turn off the listed mods, restart the game and join again, and listing the mod the host lacks in red">

## Start a co-op campaign

**The host** starts or loads a campaign and clicks **Host co-op** at the top right of the Avenger.
The hosting window shows the address your friends join at, and its **Copy** button puts it on
the clipboard.

**Each friend** clicks **JOIN CO-OP** on the main menu and enters the host's address. Hosts you
joined before are listed, so next time it is one click:

<img src="docs/media/join-recent.png" width="612" alt="The JOIN CO-OP box with a host joined before, its address and the date, then Enter an address and Cancel">

**One friend on Steam?** The host turns on the Steam overlay (Steam, **Settings**, **In Game**)
and clicks **Invite a Steam friend** in the hosting window instead, before anyone joins. Your
friend accepts the invite in Steam and joins with no address and no router setup.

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
  Escape (B) drops the preview.

<img src="docs/media/squad-select.png" width="340" alt="Squad Select with four soldiers and, under each card, a tab with its player's name between two arrows in the player's colour: ANN, ANN, BOB, BOB">

The soldier list tags each soldier with its player. Friends watch the squad as the host picks it:
their **SQUAD** panel on the Avenger lists the soldiers with their players and says who is
picking. **Open Squad Select** at the end of the panel opens a Squad Select of their own. A friend
changes the loadouts of their own soldiers there, without asking for control. Edit, Remove, Promote
and Launch stay off, and other players' soldiers are read-only. A change shows **CHANGE PENDING**
on the soldier's card until the host's game has it. When the host's game refuses a change, for
example because another player took the item first, the card reads **REFUSED** in yellow for a few
seconds and a notice names the reason.

<img src="docs/media/squad-view.png" width="880" alt="A friend's Avenger with the panel SQUAD and the line Ann is picking the squad, listing six soldiers with their players and the buttons Change Sq. Martin's loadout, Change Rk. Shaw's loadout and Change Rk. Thomas's loadout, and at the top right the co-op bar and the player list showing Ann picking the squad">

Some changes still need control of the Avenger: weapon upgrades, soldier appearance and implants.
A friend makes them through their own Armory, which asks the player with control. When another mod
replaces Squad Select (robojumper's, for one), the panel has a **Loadout** button for each of the
friend's soldiers instead of **Open Squad Select**. The button gives the friend control for that
one change. The host's Squad Select waits under a dialog that names the change, and its **Take
control back** button ends it.

## Missions

Everyone takes their own turn: the host first, then each friend, then the aliens. The game's own
turn bar names the player whose turn it starts, for a few seconds. The second turn counter, under
the mission timer, stays for the whole turn. It reads **YOUR TURN** with a line such as "Bob
watches", or **ANN'S TURN** with "You watch". It hides in the aliens' turn. A friend who is still
loading or has dropped is not named there: a **WAITING** box under the counter says it. You select
and move only your own soldiers; click a friend's soldier and a notice tells you whose it is.

While a friend plays, you watch their turn live, on the map and without a text box. A ring in their
colour marks the tile under their cursor, with their name over it. A second ring marks the soldier
they picked, a pulsing ring marks the unit they aim at, and a ribbon shows the path of a move they
plan. Each ability they use shows as a notice at the bottom right, for example "Reload" with the
soldier's name:

<img src="docs/media/turn-handover.gif" width="880" alt="The host's mission: Ann ends her turn and her soldier panel hides. The banner BOB'S TURN appears with the line Bob is planning a move with Rk. Emily Gibson, and that soldier's flag reads SELECTED BY BOB">

**Talk without voice chat.** Press **H** to open the chat window and type a message: up to 120
characters, Enter sends, Escape closes. **Alt + left click** on the map drops a ping everyone sees
and hears. An arrow points to it when it is off screen:

<img src="docs/media/ping-chat.gif" width="880" alt="The host's mission during Bob's turn: Bob's ping appears next to one of Ann's soldiers, a yellow marker on the tile with the label Ping: Bob, then Bob's chat line Bob: Moving up on the left shows at the left edge">

When the host launches a mission, friends see it load step by step and join by themselves:

<img src="docs/media/launch-loading.gif" width="880" alt="A friend's screen: the Avenger with the bar Control: Ann, then THE HOST IS LAUNCHING A MISSION with the mission name Operation Poisoned Jester and its steps, up to Loading the mission map, then the mission map during the host's turn: ANN'S TURN, the line Ann is planning a move with Rk. Igor Malakhov, and that soldier's flag reads SELECTED BY ANN">

On the way back, each friend's screen shows how the mission went. Back on the Avenger, each friend
gets a summary of the whole squad: each soldier's player, kills, wounds with the days to heal,
promotions, deaths and captures, and the rewards:

<img src="docs/guide/img/debrief.png" width="880" alt="A friend's Avenger with the MISSION SUMMARY dialog: Operation Spectral Stranger: Mission successful, then four soldiers with their players Ann and Bob, kills and status: ACTIVE, CAPTURED, LIGHTLY WOUNDED 5 Days with Promoted to Squaddie, and KIA. Below them the reward 150 Supplies, the line Waiting for Ann to finish reviewing the mission, and Close">

## Experimental: shared turns

Shared turns are experimental and off by default. In a shared turn, all players act in the same
XCOM turn, one action at a time, and the aliens move after it.

To turn them on, the host clicks **Host co-op** on the Avenger and then **Mission turns** before
launching a mission. The button switches between turns for each player and shared turns, and the
game remembers the choice. Friends change nothing: their loading screen names the mode. A mission
keeps the mode it was launched with, also when a save of it is loaded.

The turn bar reads **SHARED TURN** when the turn starts. After that, the turn counter under the
mission timer carries the whole state: **SHARED TURN**, a line, and a number. The number is how
many players the turn still waits for: those who have not pressed End Turn and have a soldier
that can act. The line says who acts and who is next: "to finish" while nobody acts, "You act",
"Ann acts", or "Ann acts, you're next" when your action waits. Confirm an action with one of your
own soldiers. If a friend is acting, your action waits and goes off when they finish, unless their
action changed the mission: then the game drops your action and a notice says "The mission
changed: confirm your action again". A waiting action cannot be cancelled. Press **End Turn** when
you are done; the aliens move when every player has pressed it. The counter hides while they move.

Bob's screen at the start of the turn:

<img src="docs/media/shared-start.gif" width="880" alt="Bob's mission at the start of a shared turn: the SHARED TURN banner under the squad's REVEALED marker, over the line Anyone may act. End Turn when you are done., with his four soldiers below">

Bob confirms a shot while Ann acts:

<img src="docs/media/shared-queued.gif" width="880" alt="Bob's mission in a shared turn: the lines read Ann is planning a move with Rk. Shen Chen and Ann acts. Bob confirms a shot, and the line reads Waiting for Ann to finish. Your action goes next. Once Ann is done, the camera moves to Bob's soldier, the shot goes off and the line reads You act. End Turn when you are done.">

Ann presses End Turn:

<img src="docs/media/shared-ready.gif" width="880" alt="Bob's mission in a shared turn: the lines read Ann is planning a move with Rk. Olga Petrova and Ann acts, then Anyone may act. End Turn when you are done. Ready: Ann., then You act. End Turn when you are done. Ready: Ann.">

Known limits:

- With two players, friends watch an action while it plays, and the next action can follow within about
  a second. With three or four players, expect a few seconds between actions, about 5 seconds after a
  move.
- A player who has the turn and does nothing gives it back after 15 seconds; the others wait until
  then.
- A waiting action is dropped, and you confirm it again, when an earlier action changed its soldier, its
  target or its path. Destroyed cover does not count, nor does a large unit standing on the path or a
  unit that walks into a grenade's area.
- The Templar's Ghost, a hacked robot and an alien under mind control belong to the player whose
  soldier made them. Units that join without an owner, such as the VIP, are the host's.
- When the Chosen arrive in the middle of a turn, the turn starts again, and every player presses
  End Turn again.
- A save made during a shared turn does not keep whose action is next.
- If a friend's game hangs on an animation while that friend has the turn, the others wait up to
  2 minutes; then the friend's game skips the animation and gives the turn back.
- Automated tests play shared turns in single missions, not yet in whole campaigns.

## On the Avenger

The host has control of the Avenger: research, building, the Geoscape and launching missions.
Friends look around freely, and a soldier's overview needs no control. A friend who opens a screen that changes one of
their own soldiers, such as the loadout, gets control at once. When the player with control scans the Geoscape or has a
screen open that changes the campaign, that player answers first, and the question names the soldier. The scan waits
while the question is open and goes on if that player keeps control. While that player answers one friend, another
friend's request gets no question: the friend is told to ask again in a moment. A scan stops when control moves on, and
a notice tells both players why.

**The co-op tag** sits at the top right under the resource bar. It reads "Co-op (2) · Control: Ann":
how many players are in the game and who has control. A host that nobody has joined reads
"Co-op (1) · Waiting for players". Click the tag, or press **C** (the Back button on a pad, in the
Avenger's rooms), to open the **CO-OP PLAYERS** panel under it. The panel has one row for each
player, with their tag (HOST, P2, and so on), their name, and at the right what they do: "In the
Armory", "Watching a cutscene", or nothing while they look around the Avenger. Under the players,
one row for each action that applies now: **ASK FOR CONTROL** (**TAKE CONTROL** on the host),
**FOLLOW ANN**, **CHAT**, and on the host **HOST ADDRESS**. Click a row, or move with Up and Down
and press Enter (A on a pad). Escape (B) closes the panel. The panel hides over the game's own
screens, while Central's portrait shows, and while you follow another player; the tag is not drawn
in missions.

<img src="docs/media/players.png" width="530" alt="The co-op bar: Control: Ann, Ask for control, Follow Ann, Players (2) and Chat, and under it the CO-OP PLAYERS list: HOST Ann connected, has control, Looking around the Avenger; P2 Bob (you) connected, Looking around the Avenger">

To build or research yourself, click **ASK FOR CONTROL**. The player with control gets the
question and answers it:

<img src="docs/media/ask-control.gif" width="880" alt="Bob clicks Ask for control in the bar beside Follow Ann, Players and Chat; the button then reads Asked... Ann gets the dialog Hand over control? with the buttons Keep control and Hand over control, and clicks Hand over control. Bob's bar reads Control: you, and his toast says You have control">

The host can always take control back. With three or four players, a friend asks whoever has
control at the moment.

**Notices.** What happens in the co-op shows as the game's own notices at the bottom left of the
Avenger (the bottom right in a mission). Each has a short title and a whole sentence, for example
"Ann: Kept control", "Co-op: Connected to Ann's game", or "Join refused: Cleo's co-op mod
differs". What the player with control does shows the same way, one notice for each action.

**Chat.** Press **H**, or click **CHAT** in the panel, to open the chat window at the left edge.
Type up to 120 characters; Enter sends and Escape closes the row. Every player sees "name: text" in
the sender's colour. Over the Armory, Squad Select and other menus the window hides, and a line
that arrives shows as a notice with the sender as its title.

**Follow** puts you on the same screens as the player with control, so you see the research list
or the soldier they are looking at. The **FOLLOW ANN** row is in the panel while a friend has
control and you look around the Avenger. While you follow, the tag and panel hide, and a thin
follow bar at the top edge takes their place. It reads "Watching Ann" and has **Stop following** and
the control button (**Ask for control** or **Take control**). H still opens the chat.

<img src="docs/guide/img/follow-research.png" width="880" alt="A friend following the host into the research list, with the follow bar over the list: Watching and the host's shortened name, Stop following, Ask for control and Chat">

## When someone drops or leaves

**A friend drops in a mission.** Their soldiers wait for them, and everyone sees who is missing.
Their game reconnects by itself and they play their turn again. The host can press **Take over
now** to play their soldiers until they are back:

<img src="docs/media/drop-wait.gif" width="880" alt="The host's mission during Bob's turn: Bob drops, a toast says Bob dropped, and the box Waiting for Bob to reconnect. You take over in 10:00 appears with the Take over now button. The host presses it and the banner changes to YOUR TURN">

Once you press it, you play their soldiers:

<img src="docs/media/drop-takeover.gif" width="880" alt="The host's mission after Take over now: the toast You play Bob's soldiers until they are back above the banner YOUR TURN, and the host moves one of Bob's soldiers">

**A friend leaves a mission** from the pause menu: the host plays their soldiers straight away.

**The host goes to the main menu or crashes.** Friends wait on this screen and rejoin by
themselves once the host loads the latest save. If the host quits the game, friends are told the
session ended.

<img src="docs/media/host-left.png" width="730" alt="THE HOST LEFT: Waiting for the host to load the latest save, reconnecting, Your game stops trying in 9:50, and a Stop waiting button">

Any screen that waits for the host offers **Stop waiting** after two minutes. A friend whose game
cannot load the mission map sees the reason and **Stop waiting** within seconds.

## Saves

Only the host saves, Ironman included. The host's game also saves by itself at the start of every
turn in missions, and on the Avenger after a friend's changes. Friends' Save and Load are greyed
out.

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
| `ReconnectSeconds` | 600 | How long a dropped friend's turn waits, and how long their game keeps trying |
| `WaitForGuestsSeconds` | 120 | How long the host waits for friends to load a mission |
| `AvengerAutosaveSeconds` | 60 | Shortest time between two Avenger autosaves for friends' changes; 0 turns them off |
| `bHostDecidesCampaign` | true | Friends need control for research, building and the Geoscape |
| `bGateJoinOnMods` | true | Refuse a friend whose mods differ |
| `bSteamInvites` | true | Show **Invite a Steam friend** in the hosting window |
| `TurnMode` | PerPlayer | `Shared` turns on [shared turns](#experimental-shared-turns) (experimental); the host's **Mission turns** button overrides it |

## Known limits

- Steam invites take one friend. A group of three or four joins by address. Steam invites have
  been tested with one Steam account so far.
- Only the host launches missions and saves.
- A game that freezes, or a network that drops, is noticed after about 30 seconds. A game that
  quits is noticed within seconds. A story movie or a map load is no freeze: the other players wait
  for it.
- A friend who joins in the middle of a mission can miss their first turn.
- If two players' games ever drift apart, every friend reloads the host's campaign. An open
  screen on their side closes.
- With three or four players, other players see a friend's Avenger changes when control passes
  on, not while that friend works.
- With a mod that replaces Squad Select (robojumper's, for one), a friend's squad panel has a
  **Loadout** button for each of their own soldiers and no Squad Select of their own. The button
  lends them control for that one change.
- A friend's own Squad Select cannot make weapon upgrades, appearance changes or implants. Those
  need control, through the friend's Armory.
- Quitting to the main menu can crash the game.
- A notice "Bob left the game" can show for a friend who did not leave.
- A friend who takes a free seat in the middle of a mission gets no join notice.
- When the PC's clock jumps for daylight saving time, every friend drops once and reconnects.
- **Restart Mission** works from the host's pause menu only; do not use it from a friend's.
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
| `-Uninstall` | Remove the mod and turn it off |
| `-Version v0.1.0` | Install that release instead of the newest |
| `-GameDir "<...>\XCOM 2\XCom2-WarOfTheChosen"` | Use this game folder when the installer can't find it |

The installer needs no administrator rights. It refuses to run while XCOM 2 or its launcher is
open.

</details>

## Contributing

How the mod works inside, how to build it, and how its tests run: [CONTRIBUTING.md](CONTRIBUTING.md).

## Credits and license

Strategy-layer prototype by EvilMask587; campaign and mission co-op built on it with the
[Co-op Anything](https://github.com/cranebeaker/coop-anything) playbook. [MIT](LICENSE).
