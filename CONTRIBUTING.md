# Contributing

How WOTC Co-op Campaign works inside, how to build it, and how its tests run. The
[README](README.md) covers playing it.

The mod was built with the [Co-op Anything](https://github.com/cranebeaker/coop-anything)
playbook. Its write-up there (`games/xcom-2/`) holds the design, every test run and the
latest results.

Tested on: Steam, XCOM 2 buildid 8270065 (changelist 699444), War of the Chosen + all DLC,
Windows x64.

## How it works (each item has an automated test)

**Avenger and Geoscape**

- **Join:** the host sends its whole campaign history; the guest opens the Avenger from
  it through the load-game path (`CoopHeadquartersGame`).
- **Control of the Avenger** (`CoopSession` baton, `CoopEditGate`, `CoopGuestRights`,
  `CoopBatonPrompt`): the host has it from the start. A guest that asks (button, or by
  opening an edit screen) gets it when the holder answers Yes; the host can always take
  it back. A guest's screen of one of its own soldiers (Armory screens, customization, PCS)
  makes a soldier request (`CoopSession.REQUEST_SOLDIER`): the holder hands control over at
  once, unless it scans, has an edit screen open, launches, flies the Avenger or has a
  prompt up (`CoopSession.HolderBusy`). Then the holder's prompt names the soldier and the
  change, and the scan the hand-over stops. The scan pauses under the prompt, as under every
  dialog over the Geoscape (`XComStrategyMap.OnLoseFocus`). Keep control starts it again
  (`CoopGeoWatch.ResumeScan`). With control a guest may do everything the
  host can except launch missions. A Geoscape action of a guest without
  control (a flight, a scan, Make Contact, or a Launch when `bHostDecidesCampaign` is off)
  asks first and runs once the guest has control. The Barracks, the memorial and a
  soldier's overview are open to everyone. A guest's soldier screen of another player's
  soldier closes, also after its next or previous soldier button. With 3 or 4 players a
  guest asks the guest that has control, which gets the same prompt; a second request
  while that prompt is open gets "<holder> is answering <asker>'s request. Ask
  again."
- **Why control moved:** a scan that stops because control leaves gives both players a
  toast with the cause, for example "Your scan stopped: Bob has command for Sgt. Hicks's
  loadout" (`CoopGeoWatch.ScanStopped`). When the host's take waits for a guest's edit
  screen, the guest's toast says so, and the host's wait dialog says what the guest does.
- **Watching the host:** guests follow the Geoscape clock of the player with control
  (`CoopGeoWatch`) and see the squad the host is picking (`CoopSquadView`).
- **A guest's own Squad Select** (`CoopGuestSquadSelect`, `CoopGuestSlotItem`,
  `UIScreenListener_CoopGuestLoadout`, edits by `CoopSquadEdit`): the guests' squad panel has an
  Open Squad Select button (no auto-open: a screen over the Avenger takes the whole view and
  the guest may be in a room or the Armory). The screen is the game's, a subclass drawn from the
  history, which the host's batches keep current; it redraws only when the squad, an owner or an
  item of the squad changed (`OnBatch`). Every slot is a `CoopGuestSlotItem`: Edit, Remove,
  Promote and "Select unit" are off, other players' soldiers have no weapon or item buttons,
  and the owner labels are drawn by `UIScreenListener_CoopSquadAssign.ShowStrips` (a screen
  listener does not run for a subclass), without arrows. The loadout above it has no strip
  buttons (`UIScreenListener_CoopGuestLoadout`: the game's three buttons strip the whole squad).
  A loadout change shows at once (`CoopOptimism`, below). The host says in its squad
  view command what its Squad Select is (`CoopSquadView.KindOf`): a mod's class, or the game's
  with its slot list hidden (robojumper's), is *replaced*, and a guest then has the lend below.
- **Loadouts in the squad** (`CoopSquadEdit`): while the host picks the squad, a guest has
  its own Squad Select (`CoopGuestSquadSelect`) and changes its own soldiers there without
  control. Its loadout and promotion screens send each change to the host as an edit: an
  item into a slot, the Drop Item button, or an ability pick. The host applies the edits in
  the order they arrive, each as its own frame, and its batches bring them to every guest.
  The host sets the intro flags of an armor or item in that frame. An edit waits while the
  host's control is lent or its own squad change is pending. The host's history decides: an
  edit whose goal holds already ends with no change ("CoopSquadEditDone"); an edit it no longer
  allows (another player took the item first, the soldier is not the sender's, the host left
  Squad Select) is refused, and only the sender gets a notice that names the reason and the
  player who took the item. An edit from a guest that is no longer connected is ignored. A
  loadout or promotion screen the host has open on that soldier draws it again. Strip Gear
  and Reset Available Equipment never run from a guest.
- **Optimistic edits** (`CoopOptimism`, edit authority design v2 stage 1): the guest's click
  runs the game's own code, and its frame goes into the guest's history as the guest's own
  frame, so the change shows at once (`CoopStrategyRuleset` lets it in). The batch that applies
  an edit names it in its "CoopAlign" (player and sequence). At each "CoopAlign" the guest takes
  its own frames out (`ObliterateGameStatesFromHistory`), so the merge lands on the host's exact
  state and the fingerprints compare that state; after the merge it applies its unsettled edits
  again on top with the host's builder (`CoopSquadEdit.BuildEdit`). An edit that no longer
  applies there, or that the host refused, is undone: the screens draw the history again, the
  game's negative sound plays once, and the refusal brings the one notice. A click between a
  "CoopAlign" and its merge adds no frame; its change shows after the merge. The rollback lowers
  the frame guard (`CoopSession.LastHandledFrame`) and puts back the queued popups of the undone
  frames (`CoopQueuedPopups.RestoreOwn`). A baton grant waits until the host answered every own
  edit. The log names each step: "optimistic: ... shown", "rolled back N frames", "re-applied",
  "drawn N ms after the click", "settled N ms after the click", "undone on screen, negative sound".
- **Loadouts through control** (`CoopSquadLend`): every other edit of a soldier in the
  squad (weapon upgrades and customization, implants, appearance) needs control, and so
  does a guest whose Squad Select was replaced by the host's. A guest reaches the other edits
  through its own Armory; when the host's Squad Select is replaced, the guests' squad panel has
  a Loadout button for each of their own soldiers in the squad instead of Open Squad Select.
  The host's Squad Select lends control for the edit at once and waits under a dialog that
  names the change, with **Take control
  back**. The host asks for control back as soon as the guest has it; the guest's screen
  holds it until it closes, and Squad Select then draws the squad again from the history.
  **Take control back** closes the guest's screens. Another guest's request during the lend
  gets "busy" and names the host, whose request for control comes first; the host does not
  pass it on. A guest that gets control while the host picks the squad keeps its Geoscape
  clock paused (`CoopGeoWatch.SquadPicked`).
- **One editor at a time:** a machine without the baton cannot create game state objects
  (`CoopStrategyRuleset`), otherwise two machines would hand out the same ObjectID.
- **Out-of-sync copies heal** (`CoopResync`): a guest whose campaign fingerprint differs
  from the host's after a batch, or whose baton grant waits more than 15 s on a mismatch,
  asks the host for its campaign. The host sends its whole history as on a join, and every
  guest reloads the Avenger from it: the host's campaign wins. A toast tells the players.
  After two resyncs in a row that leave the copies apart, both sides stop (`resync gave
  up`), and the guest's game raises the game's dialog with Rejoin, which leaves the connection and joins again
  (`CoopResync.OfferRejoin`, `CoopMissionLoading.LEFT_REJOIN`). In a mission nothing happens; every guest gets the campaign whole after it.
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
  host, which relays frames to the other guests). A guest's turn frames go to the host as a
  partial history, which the host applies on the history it sent last; while the host announces
  or sends a whole history, the guest sends its whole history instead
  (`CoopTacticalNet.WholeInstead`). When the host's engine refuses a partial history it asks
  every connection for its whole history, and only the guest whose frames wait for the host's
  ack answers (`CoopTacticalNet.AnswerHistoryRequest`). The receiving engine puts a history
  together from every piece it holds with that history's index, and every whole history has
  index -2, so `CoopHistoryPacer` sends each whole history as a transfer and ends a batch before
  a second item of an index already in it. Lab test `test_relay_rejoin`.
- **Single-player rules put back** (`CoopRules`, `CoopToHitCalc_StandardAim`, `CoopToHitCalc_StasisLance`,
  `CoopEffect_Suppression`, `CoopEffect_SpawnShadowbindUnit`): an open connection makes
  the game treat a campaign mission as multiplayer in several places (flank crits,
  suppression, Shadowbind, pausing, the Skulljack and Skullmine hit chance, which is 0 in multiplayer).
  `CoopRules.SwapAimCalcs` puts the co-op aim calcs into the ability templates at start-up.
  Script test `SkulljackSinglePlayerChance`; lab test `test_shared_hack` reads a Skulljack's chance on an ADVENT trooper.
- **Soldiers who join mid-mission** (Avenger defense reinforcements, rescued soldiers)
  move into their owner's group at the next XCom turn.
- **A guest that enters a running mission** (a join, a rejoin, a join after the host loads a mid-mission save)
  sees it as a loaded save shows it: its load (`CoopTacticalRuleset`, `LoadTacticalGame`) puts
  every unit in its state at the newest frame, so units dead or bleeding out lie on the ground
  (they lie down while the loading screen is still up) and units that left are gone; deaths in
  later frames play as the guest watches. Test `test_deadbodies_rejoin`.
- **A civilian's yell shows on every machine** (`CoopNoiseAlert`): CHL's `DoNoiseAlert` (issue #510) binds the yell
  frame's visualization to the behavior tree node of the machine that ran the civilian. Another machine that receives
  the frame cannot run it, and its replay stopped the game at the frame ("Failed to find function
  BuildVisualizationForNoiseAlert"). After each history a machine reads in a mission, every yell frame shows through
  the mod's copy of that visualization (log `noise alert: after`). Script test `NoiseAlertVisualization`.
- **Game content covered by tests:** mind control of and by guests' soldiers (a soldier an alien controls joins the
  alien's group and acts in the aliens' turn: `test_mindcontrol_guest`), the Lost,
  Chosen kidnapping a guest's soldier, retaliation, a story mission, Avenger defense.

**What players see**

- **Co-op tag and panel** (`CoopPlayersPanel`, `CoopBatonPanel`, `CoopHeadquartersInput`; on `CoopHUDScreen`): one tag at
  the top right under the resource bar, "Co-op (2) · Command: Ann" (`CoopBatonPanel` words it), and the panel it
  opens: the tag, the key C and the pad's Back button (Avenger rooms only) toggle it. A row of the game's own list
  item for each player (the name in the player's colour, and at the right the connection state or
  what the player does: `CoopRoster`, `CoopActivity`; empty while the player looks around), then one row for each
  action that applies now (`CoopActionRow`: ask for or take control, follow, chat, and on the host the host
  address). Up, Down and Enter (A) work the rows, Escape (B) closes. The panel hides over the game's own screens,
  while Central's portrait shows and while the player follows another one (`CoopFollowBar`, a thin bar at the top
  edge: "Watching Ann", Stop following, the control button); the tag stands lower off the Avenger rooms and is not
  drawn in a mission.
- **Co-op screen** (`CoopLobbyScreen`, `CoopPauseHook`, `UIScreenListener_CoopPauseMenu`): the pause menu's "Co-op"
  item, before Exit, in missions and on the Avenger (offered to a co-op campaign's players and to the host on the
  Avenger: `CoopLobbyScreen.Offered`). `CoopPauseHook` adds the row to the menu's list, moves the menu's item indices
  past it, and stands between the list's click delegates and `UIPauseMenu.OnChildClicked`. Enter, Space and A reach
  the menu's own `OnChildClicked` before the list, so on the Co-op row the hook takes them first as the input's raw
  handler (`XComInputBase.RawInputListener`; the chat window's handler gets every other key and its place back when
  the menu goes). The screen is the game's
  framed panel: one `CoopListRow` per player (tag, name, and at the right the state and the soldiers they move), then
  the host's actions as `CoopActionRow`s (`BuildActions`, `RunAction`): Host co-op (`CoopMenu.HostAndShow`), the Steam
  row (`CoopMenu.SteamFromAvenger`), while hosting the hosting dialog, and in a mission Take over now and Start without
  Bob while a guest's wait runs (the wait box's buttons, which take only the mouse). A guest's lobby has no actions. The rows
  read `CoopRoster`, `CoopDropWait.WaitOf`, `CoopDropWait.GuestPlays`, `CoopActivity`, the turn banner's player,
  `CoopOwnership` and `CoopRole.ControllerOf`; the screen keeps no state of its own. A new co-op action is an entry
  in `BuildActions` and a case in `RunAction`. Harness steps `@pausepick Co-op` (a click), `@pausekey Enter Co-op`
  (the item selected and the key sent as the engine sends it), `@coopaction <host|steam|dialog>`; script test
  `CoopTest_LobbyRows`; lab test `test_firstmission_coop`; gallery states `pause-coop`, `coop-screen-*`.
- **Notices** (`CoopToastPanel`, `CoopRoster.Toast`): joins, leaves, reconnects, control, refusals and chat lines are
  the game's own notices (`PostNotice`): bottom left on the Avenger, bottom right in a mission, 10 seconds, a title
  (the player's name, the text before ": ", or "Co-op") and a sentence; a box at the top on the main menu and over a
  guest's own Squad Select (`ShowInBox`: the game's notices are off there, and bottom left they would cover the first
  squad card and the loadout's item list; the log says "toast in the top box"). Toasts wait in order while the notices
  have no room (two in a mission). The refusal of a click ("Ann moves this soldier", a refused loadout change) does not
  wait: `CoopToastPanel.ShowNow` removes the oldest notice early and posts it, takes the box over the guest's Squad
  Select, or puts it first in the queue while the notices are off. A banner that was on screen when a room screen
  switched the notices off is frozen there (they time out only while active); a chat line over the Armory removes it
  first (`CoopChat.RetireFrozen`). Script test `CoopTest_RefusalToastFirst`; lab tests `test_guest_squad_race` and
  `test_gallery[armory]` (`FROZEN_TOAST`).
- **Avenger feed** (`CoopAvengerFeed`): what the player with control does goes to the others as
  one line per action (one per soldier for a burst of loadout changes), shown as banners of the
  game's notices (`Pres.NotifyBanner`, the stack at the bottom left) once the notices' Flash side
  runs and they are active (a room screen over the grid deactivates them, and they never time a banner
  out then); until then the lines wait, at most three show at once. A session's end drops them
  (`CoopAvengerFeed.Reset`).
- **Armory owner row** (`CoopOwnerRow`, added by `UIScreenListener_CoopOwnerButton`): the last row of
  the menu list, a `UIMechaListItem` spinner, OWNER "< ANN >". Left and Right (arrows, D-pad, left stick)
  and a click on an arrow change the owner; Enter, Space and the pad's A cannot reach the row, because
  `UIArmory.OnUnrealCommand` handles them (`OnAccept`) before the list does. `PopulateData` clears the
  list on every focus and soldier change, so the row is added again at each focus; `CoopOwnerHook` wraps
  the list's click and selection delegates once for the row's description. The row grows the list by
  its own height, so nine rows show without a scrollbar.
- **Squad Select owner strips** (`CoopSlotOwner`, made by `UIScreenListener_CoopSquadAssign`): under each
  soldier's card, a child of the slot's `UISquadSelect_ListItem` (its `SlotIndex` is the squad index, so
  the order of the screen does not matter), the owner's name in capitals and in the player's colour.
  The host's is "< ANN >": a click on an arrow, Page Up and Page Down, or the pad's right stick
  (`CoopHeadquartersInput`; the slot list keeps the arrow keys) step to the previous or next player.
  On an empty slot the step is the change (`CoopHostActions.AssignSquadSlot`: whose soldier may fill the
  slot). On a slot with a soldier the strip shows the soldier's owner (`CoopSlotOwner.ShownOwner`: the
  soldier's, else the slot's), the step only previews ("< BOB GIVE >", "< BOB A: GIVE >" with a pad), and a click on GIVE in the
  middle of the strip asks the game's question (`CoopSlotGive`, `UIRaiseDialog`: "Give Rk. Karl
  Müller to Cat?", Give or Keep). Enter or the pad's A ask, Escape or B drop the preview
  (`CoopHeadquartersInput.PreviewKey`); the dialog's own A and B answer. Give hands the soldier and the slot
  over in one frame (`CoopHostActions.HandOverSlot`), so cycling through three or four players hands nobody
  over on the way; either answer ends that soldier's preview. The host's button under the last card (Launch,
  or Next Squad before the last squad of a mission of two) and the pad's X ask that question first for each
  strip that still previews a player, left to right, and each answer presses the button again
  (`CoopSlotOwner.PressLaunch`; `UIScreenListener_CoopSquadAssign.HookLaunch` takes the button's click, and
  `CoopHeadquartersInput` the X). robojumper's Squad Select hides the game's list: no strip shows there.
- **Undone edit** (`CoopOptimism.Rebase`, `AfterBatch`): a guest's loadout change that lost a race is undone on its
  screen with the game's negative sound, and the notice that names the player who took the item shows at once in the
  box at the top of its Squad Select. The lab's `@refuseedit` makes the host refuse the next edit.
- **Barracks tags** (`CoopBarracksTags`): each soldier's owner next to the name, other
  players' rows tinted in their colour.
- **Mission loading screen for guests** (`CoopMissionLoading`, `CoopLoadingScreen`):
  "LAUNCHING MISSION" with the mission's name and the steps, from the launch until the guest
  is in the mission, and the same on the way back to the Avenger. Its words name the host and
  what comes next; its bar moves only on real progress. It shows no clock, attempt count,
  data size or address: the log keeps them.
- **Panel style** (`CoopPanelStyle`): the hosting dialog, the join screen, the line-up's owner tabs, the loading screen
  and the mods screen (`CoopModsScreen`, which a refused join shows) draw the game's framed panel (`UIBGBox` with
  `MC_X2Background`, its `LibID` set before `InitBG`), a `UIX2PanelHeader`, shaded rows and the game's title and body
  fonts. A header's clip drops a text sent before it exists and keeps its own copy of it, so the header shows
  "undefined": pass the text when the header is made, and send later changes through `SetHeaderText`.
- **In missions** (`CoopPresence`, `CoopActionWatch`, `CoopTurnBanner`, `CoopPing`, `CoopPingMark`,
  `CoopWatchHUD`, `CoopTurnCounter`): a turn banner that goes after a few seconds, the turn on the
  mission HUD's second counter (the label, who watches (empty while a wait box runs: it says who is loading), and, in a shared turn only, who acts and the
  players still to finish in the dial; hidden while the aliens' turn bar is up; set only once the counter's Flash side
  runs), the wait box under it (`CoopWaitPanel`, docked by `CoopTurnCounter.BottomY`; at the left edge under the
  objectives while the selected soldier's flag or body stands in that spot, `CoopWaitPanel.UnitUnder`), the active player's cursor marker and selected soldier
  (in a shared turn every other player's, each with its own marks, through the whole turn: `CoopPresence.Plans`), a short
  feed of their actions, and map pings (Alt + left click) on every machine: a label with the player's name in the player's colour, a tile
  marker, an arrow while the tile is off screen and the game's waypoint sound. A player who
  watches another player's turn keeps the turn counter and the objectives; the soldier
  panel, its weapon and its perks stay hidden until the player's own turn. A guest that joins a
  running mission gets the banner of the turn in progress and its HUD without the intro fades.
- **Chat** (`CoopChat`, `CoopChatWindow`, `CoopChatKeys`): the game's multiplayer chat window
  (`UIMultiplayerChatManager`) shows the chat on the Avenger and in missions, for two to four
  players. A line goes out as `CoopChat`(slot, text) and each machine shows the roster's name
  for the slot in the player's colour, never the Steam name; the host forwards a guest's line
  to the other guests. Each machine has one window: the game builds one for a guest in a
  mission (a second one crashes the screen), and `CoopChat.GetWindow` spawns a `CoopChatWindow`
  only where there is none, for the host and the Avenger. It sits in the modal movie and not on
  the screen stack. The Chat buttons and the key H (`CoopChat` console command in
  `XComInput.ini`) open its input row; Enter sends and Escape closes. `CoopChatKeys` gives a
  guest's own window the same Enter handling. The input row types through the raw input
  handler, which does not depend on the stack; on the Avenger that follows from the SDK's
  script and has not been tried in a game. `CoopChat.GetWindow` makes a window only once the
  UI is ready for screens (one made earlier never shows). A window takes text and keys only
  after its Flash clip has loaded, so lines and an open request that come earlier wait in
  `CoopChat` and `CoopChat.Flush` hands them over (a new window does it in `OnInit`, the game's
  window in the once-a-second warm-up). Our window adds no raw input handler to the input's
  list. The lab steps `@chatsend` and `@chatclose` write into the row's field and send the key
  to the input's raw handler, as the engine does.
  The window shows over the Avenger's rooms, the Geoscape and a mission's HUD only
  (`CoopChat.ShowsOver`, read from the screen stack by `UIScreenListener_CoopChat` on every
  screen event and a 0.1 s timer); over any other screen it hides with its row closed first,
  and a line from another player that comes meanwhile also shows as the game's own banner notice
  (`CoopChat.PostNotices`: three at once on the Avenger, two in a mission): the sender is its
  title, the text under it, cut after 30 characters with "..." (the chat log keeps the whole
  line). `CoopChatBacking` is the game's framed see-through panel (`CoopPanelStyle.Frame`)
  behind the lines and the row, a screen of its own in the window's movie (the window's Flash
  clip draws bare text), sized to its content (`CoopChat.BackingRect`: 420 units wide with the
  row open, no empty band), for 8 s after the newest line: the clip shows its whole history and fades it then, and a
  new line brings the old ones back. With the row open it also draws the input field's frame and a
  muted prompt in it until something is typed. The clip is fitted to it (`CoopChat.StyleClip`):
  its own background hidden, its text field `tfInput` narrowed and recoloured, its toggle icons
  moved to the panel's top, and the field focused with Flash's `Selection.setFocus` so the
  caret blinks (the log line "chat input focus now:" names the path `Selection.getFocus`
  reports). `CoopChat.KeyOpen` is the key H's entry point on the Avenger. The Flash clip's
  coordinates are the 1920x1080 stage: the lines end at y 494, the field is at y 496 and 24 high.
- **Owner tags on unit flags** (`CoopUnitFlag`, `CoopFlagTag`, `UIScreenListener_CoopUnitFlag`):
  a tag with the owner's name in the player's colour next to each XCom unit's flag. No class replaces `UIUnitFlag`: a screen
  listener checks the flag manager's flags once a second, so a new flag or a new owner shows
  within a second.

**Connections and saves**

- **Joining** (`CoopJoinScreen`, `CoopGuestMemory`): JOIN CO-OP lists the last five hosts
  the player reached, newest first, with the host's name, address and date; a click joins.
  A join that never reached the host's campaign is not listed. A guest asks each host for
  the slot it had there, also after a restart of its game. A join starts only from a game
  that holds no connection to a host: in a campaign or a mission a guest's join to another
  host makes no attempt, and on the main menu a join replaces a join or a wait for a host
  that left (`CoopLink.GuestConnect`). A co-op Steam invite accepted away from the main menu
  in a co-op campaign, with a connection or during a reconnect is refused before it changes
  anything, with a dialog: "Cleo invited you. Exit to the main menu first to join their
  campaign." (`CoopSteamJoin.RefuseInvite`). Exit to Main Menu ends a join that the host has
  not answered (`UIScreenListener_CoopPauseMenu.OnExitAnswer`).
- **Hosting dialog** (`CoopHostScreen`, `CoopMenu.OpenHostScreen`): after the co-op screen's Host co-op, a dialog
  shows what guests enter on the same network, on Tailscale and over the internet, and "Waiting
  for players" until somebody joins; the co-op screen's "Address and mission turns" and the co-op panel's
  **Host address** open it again. The game reads one address of the PC. A `100.64.0.0/10` address goes on the
  Tailscale line. A private address ending in `.1` is the PC's side of a WSL, Hyper-V
  or VirtualBox network: the dialog does not offer it and asks for the Wi-Fi or Ethernet
  address from `ipconfig`. Another `172.16.0.0/12` or `169.254.0.0/16` address can
  belong to such an adapter, so its line also points to `ipconfig`. **Invite a Steam friend** moves the server to Steam while nobody is
  connected: one server runs at a time.
- **Co-op campaign box** (`CoopNewCampaign`, `CoopNewCampaignRow`, `UIScreenListener_CoopNewCampaign`): a ticked box on the new campaign screen makes the first mission host once, at its first unit actions (`CoopTacticalRuleset` → `CoopLink.HostFirstMission`; `CoopNewCampaign.HostOnAvenger` hosts on the first Avenger only when the request was not taken in a mission). The hosting dialog opens in the mission (`CoopLink.OpenHostDialog`). A guest who joins the running mission watches round 1. The next XCom turn waits for every guest on its way to the mission, a guest that joined it and still loads it included (`CoopTacticalRuleset.StartHoldKind`, Shared turns 9), and at its begin `CoopSquadSplit` gives the unowned soldiers to the players in turn, host first, and announces it (`CoopDropWait.NoteSquadSplit`). A Restart Mission of that first mission drops the co-op object (it is newer than the mission's start state), so the rebuilt mission becomes a co-op one again at its first unit actions and reopens the server it closed for the build (`CoopNewCampaign.HostAgainAfterRestart`). Every new campaign drops the co-op state of the game played before it: a pending reopen, waits, the players' names and states, waiting notices (`CoopLink.ForgetCampaign`, from `InstallNewCampaign`). Tests `test_firstmission_coop`, `test_firstmission_restart`, script tests `CoopTest_SquadSplit*`, `CoopTest_SplitTurnHoldsForJoiningGuest`, `CoopTest_NewCampaign*`.
- **Disconnects** (`CoopDropWait`): a guest that had loaded the mission and drops keeps its
  soldiers. Its group's turn waits for it, with no time limit, and every player sees who is
  missing and how long ago it dropped. The guest reconnects by itself, loads the running
  mission, and plays its turn again from the hand-over; moves made before the drop are lost.
  Only the host ends the wait: **Take over now** in the wait's box (or the same row on the
  pause menu's Co-op screen) gives it the guest's soldiers until the guest is back. Nothing
  hands them over on a timer. A
  toast about the guest's soldiers (the drop, Take over now, the end of a wait, the guest
  back in the mission) shows at once in place of the older toasts about that guest. While
  the mission waits for a guest, also at the mission's start, the wait's box says where it
  is, a toast says each time its connection closes ("<name> dropped"), and no toast says
  that it is rejoining. "<name> is back" shows once it watches the mission after a drop
  wait or after the host played its soldiers. A guest that never loaded the mission has the
  launch wait: its soldiers wait for it, with no time limit, until it watches the mission or
  the host presses **Start without Bob**. A guest that drops again while it loads stays in its
  wait, and its time away counts from the wait's start. While a wait runs, the host's turn
  flow stops at that guest: in `PerPlayer` its group's turn waits (`TurnPhase_CoopAwait`, or
  the turn it dropped in, which the host keeps watching); in a shared turn the guest counts as
  ready (`CoopSharedTurn.Waited`): its soldiers hold position, and the others may end the turn
  (logged as "player N is away: counted as ready"). The aliens' turn and the other players'
  turns run on. In both modes the first turn of a map waits for every guest on its way to the
  map (Shared turns, 9). A transfer to the next map and a restart keep
  every wait (`CoopDropWait.Reset` with `bKeepAway`, then `ResumeAway`): a guest away at the
  map change is still awaited on the new map, with its time away counted from its wait's
  start, and the guests connected at the build get the launch wait. The mission's end and a
  loaded save end every wait; a loaded save then waits for every soldier's owner.
- **The host leaves:** each guest's screen names the host, says how it left and how the
  guest gets back, and shows the time since the connection was lost (`CoopLeaving`,
  `CoopMissionLoading`). When the host picks **Exit to Main Menu**, the guest sees "<host>
  went to the main menu" and rejoins by itself once the host loads a save. When the host
  loads a save from the pause menu, it tells its guests and closes its server for the load
  (`CoopLink.HostCloseForLoad`): each guest sees "<host> is loading a save" and rejoins once
  the save has loaded, and the host sends the campaign or the mission once the guests of the
  load are back, or after `WaitForGuestsSeconds`. A load that does not start opens the server
  again. A load that keeps the server open (the quick load key) does the same once the save
  has loaded: the host tells its guests, closes the server and opens it again a second later
  (`CoopLink.HostLoadedKeptOpen`). A server opened on the map itself (the return's reopen,
  **Host co-op**) is no load's: it stays open at the Avenger's first HUD, also when its guests
  are back before a slow PC's HUD; the host tells the two apart by its count of map changes
  (`CoopLink.ServerFromEarlierMap`). When the host picks **Quit to Desktop**, the guest goes to
  the main menu with "<host> quit the game and ended the session". A host whose game closes
  the connection
  without a word (a crash) shows "<host> left", one that goes silent "Connection lost", and
  the guest reconnects by itself once the host loads the latest save. Only
  the first step of a guest's loading screen expects the connection to close (the host builds
  the mission or goes back to the Avenger); once the host has taken the guest back, a close
  shows the guest's screen for the host leaving, and the guest stays off the mission
  (`CoopMissionLoading.WaitsForConnection`). A close in the last seconds of the guest's load of
  the mission map gets the same screen, which stays up as the map shows
  (`CoopMissionLoading.MissionMapShown`). The guest keeps reconnecting with no time limit
  until it connects or the player presses **Stop waiting**. A guest whose first join loses the
  host after the host gave it a slot, before the campaign came, waits and rejoins the same way.
- **Frozen games** (`CoopHeartbeat`): each game sends the others a beat
  every 2 s. A guest silent for 25 s counts as dropped: the host closes its connection, and
  the drop wait starts about 30 s after the freeze. The host ignores a roll-call answer that
  comes from a slot whose connection it closed. A guest whose host is silent for 25 s
  shows "Connection lost" and reconnects. Each beat has a number, and the
  host's beat reports
  the last one it heard from each guest: a guest whose beats the host has not heard for 10 s
  while the host's beats arrive (`DeafSeconds`; its sends are lost on the way) leaves the
  connection, shows "Connection lost" and reconnects. Phases of either game, a
  block of the guest, a late host beat and the guest's own paced transfer restart that count.
  A guest that wakes from a block it did not announce,
  with its last beat 23 s old or more, leaves the connection and rejoins. A guest that has
  not heard its host for 23 s or more sends no changes, baton grants or turn frames until it
  hears the host again (`CoopHeartbeat.HostLive`): the host applies them before the mod sees
  them, also on a connection it closed. The host in turn ignores the commands of a guest slot
  that is not live (`CoopRole.LiveGuest`: connected, and its connection not closed by the
  heartbeat): baton requests and grants, resync requests, clock hand-overs, mission ends,
  transfers, load and watch notes, and the shared turn's commands. A game tells the
  others before it blocks: a story
  movie, a guest's map load or its apply of a history of 10 MB or more, the host's load of
  a save from the pause menu, and the host's send of a whole history to its guests. The
  others wait for it up to 240 s for a movie, 300 s for a load, 120 s for an apply and 120 s
  for a send (`SendingSeconds`). Each whole send waits 0.5 to 1.5 s for its beat. A host load that does not start (the player cancels the question,
  or the save fails to read) ends its announcement after about 1 s. Meanwhile the guests' status line says "<host> is
  loading.".
- **Story movies** (`CoopSharedMovie`, `CoopNarrativeMgr`, `CoopMovieWaitScreen`): a story movie that blocks the game
  plays on every machine at one moment. When one machine's story starts it (a guest asks the host), the host calls
  each guest every second, and holds the movie until every guest answers that it is ready: not on its way between
  maps, its screens up, no other movie playing. A late start cannot join a movie mid-way: a Bink starts at a key frame,
  and most story movies have one, their first. After 120 s (`ReadySeconds`) the movie starts without the players not
  ready. The start command carries each guest's lead: the host starts 1 s plus the slowest round trip after it sends
  it, a guest that lead less half its own round trip after it comes. Each machine plays the movie as the game does,
  with the wait, so its game stops under it and the movie phase of the heartbeat covers it. A skip ends only the
  skipper's movie: that player waits on a black screen that says who still watches ("Ann is still watching the
  cutscene."), and every game goes on once the movie has ended on every machine. A player who leaves, or watches past
  the 240 s bound, stops counting. Back on the Avenger after a mission, the host's next story movie first waits up to
  20 s for the mission's guests to reconnect, and then for their campaign (`CoopNarrativeMgr.HoldForGuests`). The
  log tag is `CoopMovie`; each start logs `wall=`, the PC's time of day in ms, so two lab copies' starts compare.
- **A guest leaves a mission** from the pause menu: the host plays its soldiers at once,
  with no wait, until it is back.
- **Stuck loading screens:** the launch and return screens show **Stop waiting** after 2
  minutes. A guest whose game lacks the mission map (a DLC or mod map) sees why, with **Stop
  waiting**, about 3 s after its load starts (`CoopMissionLoading.CheckTrip`).
- **A guest's post-mission screens** (`CoopMissionReport`, `CoopMissionSummaryView`, `CoopDebrief`,
  `CoopAfterActionView`, `CoopLootRecoveredView`, `CoopRewardsRecapView`, `CoopLineupOwner`): a guest sees the
  game's own screens, read-only, with the host's data. The host sends the result and the numbers of its mission
  summary at the mission's end (the connection closes before the end frames reach the guest); the guest's mission
  summary on the mission map shows them, and its leave for the return trip waits for its Continue. Its return screen
  names the result (successful, failed, aborted). On the Avenger the guest gets the after-action line-up, the loot
  recovered and the rewards recap from the host's campaign (the strategy start the return made, and the newest
  frames that still hold the loot and the recap). Nothing on them writes: a card's promotion and memorial buttons and
  its bond icon are off, and the Continue of the last screen ends the sequence without a frame. Each line-up card, on
  the host's line-up too, has a tab with its soldier's player in the player's colour. A reload of the Avenger shows
  them again while the guest has not ended them. Until the host's post-mission screens end, the status line, once
  the guest's screens are over, says that the guest waits for the host. A test run continues a guest's screens a
  second after each shows (`CoopEndScreenSkip`) unless the scenario keeps them (`end_screens`; `@endscreen` then
  continues one, `@waitendscreens` waits until they are over).
- **Status line** (`CoopStatusLine`, in `CoopWaitPanel`'s framed WAITING box at the right edge: under the turn counter in a mission,
  or at the left edge under the objectives while the selected soldier stands there, and under the co-op tag elsewhere): every wait shows what it waits for: guests loading
  or reconnecting, a large history on its way, a turn hand-over, a save before the next map,
  the host's post-mission screens.
- **Mission start and end:** the connection closes while a map loads and reopens when
  everyone is back (`CoopLink`); one server runs at a time (`CoopLink.HostOpen` refuses a second). The host's
  **Restart Mission** on the pause menu closes it the same way: a mission built with a connection open has no aliens
  (`CoopLink.HostCloseForRestart`). A restart while the host watches a guest's turn leaves the replay first: the replay's
  history index would outlive the restart and break the rebuilt mission (`CoopTacticalRuleset.LeaveReplayForRestart`).
- **Saves:** host only, mid-mission and Ironman included (`CoopAutosaveMgr`,
  `CoopSaveGate`). In a mission the host autosaves at the start of every XCom turn. On the
  Avenger it also autosaves once a guest's changes have merged, at most once a minute
  (`AvengerAutosaveSeconds`), so a host crash there loses little of the guests' work. The
  Load screen tags the saves of a co-op campaign "CO-OP · with" and the players who joined
  it (`CoopSaveTags`, `UIScreenListener_CoopLoadScreen`). The tag is on the screen only;
  the save files stay as the game writes them.
- **Crash fixes:** the game's PvP lost-connection handling is skipped in co-op missions,
  and every map change the mod starts from a running Avenger pauses the world for a second
  first: a guest leaving for the main menu (`CoopLink.StartQuietLeave`), a guest opening the
  host's campaign again (a player joined, or a resync) or loading the host's mission
  (`CoopDeparture`), the credits' Back button at the campaign's end (`CoopCredits`), the host's
  mission launch (`CoopStrategy`), and the test bot's `@loadsaved` and `@mainmenu`. Without that,
  the game's sound callback could run after the map was gone and crash the game. The player never
  sees the paused Avenger: the pause runs under the launch's loading movie or black screen, under
  the co-op loading screen, or else under the game's loading movie, which `CoopDeparture` starts
  as the pause begins and which goes on through the map's load. The guest's leave logs
  `guest: leaving the Avenger for the main menu in <s> s, world paused=true`, every other one
  `leaving the Avenger: <what> waits for the world's pause under <cover>` and
  `leaving the Avenger: paused <s> s before <what>`.
  If the game is writing a checkpoint, `CoopDeparture` keeps the loading screen up and waits up to 60 seconds for
  the save. The save keeps the old world in memory until it finishes.
  At every map change the objects that outlive the map drop what they hold of it (`CoopWorldCleanup`): the network
  manager keeps each context of a player's input while a connection is open (a shot's context holds the mesh its
  projectile hit), and a screen listener is a class default object. A load with the connection open kept the old
  mission map, and the game stopped at "World ... not cleaned up by garbage collection!". The unload logs
  `world cleanup: map <map> unloads; dropped what outlives it so its world can be collected: ...`.
- **Guests' logs** (`CoopGuestLog`, `CoopGuestLogLink`, `Globals.uci`): a guest's game sends the
  mod's log lines to the host, which writes them into its own `Launch.log`, so a bug report needs
  only the host's log. The package's `Globals.uci` defines the `log` macro: every line goes to the
  game's log as before and into a copy in memory (the last 20,000 lines). A guest's game also keeps
  its last 3,000 lines on disk (`XComGame\Logs\CoopGuestLog\Part<n>.bin`, `BasicSaveObject`, at
  most one save a second: a save took 4.4 ms). It sends with no step by either player: at the end
  of every mission (`CoopMissionReturning`), when the guest opens the pause menu and when it accepts
  Exit to Main Menu or Quit to Desktop (`UIScreenListener_CoopPauseMenu`), at its next join after a
  connection close that was no mission build, at the first join after the native DLL reported a
  crash or an unclean exit (`CoopNative.AtMap`), and at the first join of a new game the lines its
  last game kept and never sent to that host (a crash or a quit). The host can also ask with **Get
  guests' logs** on the co-op screen (shown only with `CoopMenu.bShowDebugTools`; the harness's
  `@debugtools` sets it). The chunks go at a low rate (`CoopGuestLogLink`'s header: 360 characters
  each, 4 without an answer, 24 a second). A send waits (`CoopGuestLogLink.WaitReason`) while the
  guest has no slot or reconnects, while a mission loads, while either side sends a history
  (`CoopHistoryPacer.Active()`; the host's from `CoopStatusLine`'s progress), and from a join or a
  map change until the guest told the host its map loaded (`CoopRoster.GuestLoading(false)`): the
  post-mission return, when the host sends the campaign and the guest loads the Avenger, is the
  link's busiest moment. Each wait logs `guest: the log send (<kind>) waits: <why>` and its end
  `... goes on; it waited: <why>`. The host writes each chunk as base64 (0.26 ms a chunk), so no
  guest line reads as one of the host's own, and one line per complete log, `got its log (<kind>)`.
  A toast says when a log the host asked for is in; a log a guest sends by itself is only logged,
  since a toast then came with every mission. At the host's next start the native DLL decodes each
  guest's log into the kept folder of that game (`CoopLogs`, [Native layer](#native-layer));
  `uv run python tools/extract_guest_log.py Launch.log` does the same from any host log, as
  `guest-<player>-<session>.log`. Script can read no file, so the engine's own lines (a crash's
  call stack among them) are not sent, nor a crashed guest's lines of its last second or two.
  Script tests `CoopTest_GuestLogGate`, `CoopTest_GuestLogTriggers`, `CoopTest_GuestLogAfterDrop` and
  `CoopTest_GuestLogHostWrites`; lab tests `test_guestlog` and `test_kept_logs` (the folders a restart keeps after a
  mission end).

## Shared turns

`CoopTactical.TurnMode` decides how XCOM's turn runs in a mission. `Shared`, the default, gives the
players one XCOM turn together: each player acts with their own soldiers, one action at a time.
`PerPlayer` gives each player a turn of their own ("Turns per player" above; README "Turns one after
another"); the host still selects it. Everything below applies to `Shared` only. `PerPlayer` runs
the code paths it ran before, with four intended changes: a watching
machine skips the selections its replay makes while it shows frames (66e8c57, see 6), a
handed-over turn resumes at the initiative the switch names when its index gives another (d6e8a11),
a unit an ability makes an XCom unit takes its user's owner (`CoopOwnership.InheritOwners`, see 9),
and a guest's loading screen logs the turn mode the host sends (`mission loading: turn mode`).

**1. The setting.** The host decides; a guest's own value does not count. The Mission turns button in
the hosting dialog sets the mode and saves it in the host's `XComCoopHost.ini`
(`CoopHostSettings.TurnMode`); until the host clicks it, the host's `XComCoopCampaign.ini` decides
(`CoopTactical.TurnModeName`: any value but `PerPlayer` reads as `Shared`, the code's own default too).
A campaign started with the new-campaign screen's co-op box has no button click yet: its first mission,
which becomes a co-op one at its first unit actions, takes the same mode (`CoopMenu.StartCoop` logs
"turn mode of this mission").
As the mission starts, the host writes the mode into the mission's history
(`XComGameState_CoopCampaign.TurnMode`, in the frame that splits the XCom group in `PerPlayer`). It
writes it for every mission of a co-op campaign, also for one launched with no guest connected: a
guest may join that mission while it runs. Every guest reads the mode from the history it loads the
mission from, also a guest that rejoins, and a mid-mission save keeps it. A remote command would not
do: it can overtake the history, and a rejoining guest would miss it. Players see the mode at each
XCOM turn: the turn banner and the turn counter read "SHARED TURN" on every machine. The banner shows
when the shared turn begins, at the XCom group's entry (`CoopTurnBanner.SharedTurnBegins`), not at the
XCom player's entry about 8 s before it. The counter is the
one place of the shared turn's state: its dial is the players the turn waits for (`CoopSharedTurn.Waited`:
those who have not pressed End Turn and have a soldier that can act; a guest the host waits for counts as ready; the host
sends the count with `CoopTokenState`; in a turn of one player the dial shows no number), and its sub-label
says who acts and where this player's order stands: "Players not ready", "You are acting", "Ann is acting",
"You're next after Ann", "Your order waits" (others go before it), "You're next" (nobody holds the token yet),
and "Bob lost contact" as soon as the holder's connection closes (`CoopSharedTurn.LostContact`). After each
action the last action goes to the players (sync) and they watch it (show); these pass in about a second, so
the line before them stays (`CoopTurnCounter.SharedLine`), and only a wait that lasts 2 s
(`CoopTurnCounter.WAIT_SHOW_SECONDS`, as `CoopStatusLine.HANDOFF_SHOW_SECONDS`) names whom the turn waits for:
"Waiting for Bob" or "Waiting for players" (`CoopSharedTurn.WaitLine`). No toast repeats the line, and there
is no second box. The words live in one place, the `[CoopSharedTurn]` section of
`Localization\WOTCCoopCampaign.int`; `CoopSharedTurn.CounterLine` and `WaitLine` pick them.

**2. One XCom group, run by the host.** The host does not split the XCom group at the start. At each
XCOM turn start it moves soldiers that joined in another XCom group into the main one
(`CoopTactical.MergeXComGroups`). `CoopTactical.ControllerOfInitiative` names the host for every
initiative entry, so no turn is handed over: the host begins and ends the XCOM turn, runs every
turn rule and the aliens' turn. One group keeps the game's own turn order and action-point setup,
and one authority keeps one place that ends the turn.

**3. The action token** (`CoopSharedTurn`, held by the host).

- A player asks for the token by confirming an action of one of their own soldiers. A guest sends
  `CoopTokenRequest`; the host's own request is a call. The host queues requests in the order
  they reach it, one entry per player. The host handles remote commands one at a time, so of two
  requests sent at the same moment the first to arrive goes first. A player already in the queue
  keeps its place.
- A request ends when its player gets the token or presses End Turn, when its player cancels its
  kept action (`CoopTokenWithdraw`), and when the host's queue drops it: the queue drops a guest
  that does not watch the mission, and a new initiative empties it (`CoopTokenRefused` to each
  guest in it). Each change of the token, the queue or the ready marks goes to the guests
  as `CoopTokenState`, and so does the state when a guest starts to watch the mission
  (`CoopWatching`).
- The host grants the token once it is free (4) to the first player in the queue. A grant to a
  guest is a turn hand-over: the host sends the frames the guest lacks as a partial history, waits
  for the guest's `CoopHistoryAck`, sends its kismet state and `CoopTokenGrant`(slot, initiative,
  index, epoch), then watches that guest.
- The host's player also takes the free token with an action of its own when nobody waits for it,
  every guest has every frame and has shown the last action, and the host's loop waits at its
  decision point (`CoopSharedTurn.FreeForHost`).
- A machine keeps the action its player confirmed without the token as the player confirmed it:
  the ability's context, with its path and waypoints, its target, its area and its hit roll. Once
  the token comes, it submits that context unchanged, but only when no frame arrived since the
  confirm, except the frames of kept actions that fired first. Two players who queue during one
  action (3-4 players) both go off: when a guest returns the token after a kept action
  (`CoopTokenRelease` names it), or the host's player ends one, the host sends the frames of that
  action as `CoopTokenKept`(slot, from, to) to every guest, and a machine moves its confirm mark
  past a range that starts at the mark (`CoopSharedTurn.PendingMark`). A queue's order means the
  first action was confirmed before the second, so its player knew it was coming. Any other frame
  (the holder's own action after the grant, an alien's reveal before the first range, a frame
  between ranges) drops the action with a notice (below); the
  player, who holds the token then, confirms again. Frames of kept actions that fired first still
  change the action: it is built on its soldier, its targets and its path, with the hit roll of the
  confirm, and the game's `Validate` checks only the ability and the primary target (an action that
  fails it builds nothing and says nothing). After such frames the action goes out only if none of
  them holds a state of its soldier, its primary target or its area's targets, or of a unit on a
  tile of its path, and `Validate` passes (`CoopSharedTurn.KeptCheck`, `KeptChange`); otherwise it
  is dropped as above. Destroyed cover is not a unit and does not count. The kept mark
  (`bFiredKept`) is set only when the gate lets the re-issued action through (`bFiring`).
- A kept action shows on the map of every machine where its player gave it (`CoopKeptOrder`,
  drawn by `CoopKeptOrderView` with the game's cursor meshes and ribbon in the player's colour):
  the path and its end for a move, the object aimed at and a ring under the soldier for an attack,
  the spot for a grenade, a ring for an ability with no target. The machine that keeps it sends
  `CoopKeptOrder`(slot, order) and `CoopKeptOrder`(slot, "-") once it ends; the host passes both on,
  ends the order of a guest whose connection closed, and sends the known orders to a guest that
  starts to watch. Every machine forgets them when the shared turn ends.
- The player cancels a kept action with Escape or the pad's B (after the game's own uses of the
  key: the shot HUD, waypoints, a right-button path) or a right-click on its soldier
  (`CoopTacticalInput`, `CoopSharedTurn.CancelKept`): the marks go with the menu's close sound, no
  notice shows, the request leaves the queue, and a token that comes or is held goes back at the
  next decision point (`bGiveBack`). Every other end of a kept action without its going out
  (`LoseKept`) plays the game's negative cue and shows one notice: why the soldier cannot use the
  ability now in the game's words ("Not enough action points."), else "This ability is not
  available for this target." for a changed target, else "The situation changed. Give the order
  again."; End Turn shows "Order cancelled: you pressed End Turn.", and the turn's end, a new
  initiative or the queue's loss "The turn was interrupted. Give the order again." A holder whose
  action was dropped keeps the token to confirm again, unless another player waits.
- The token comes back after one action. The holder has acted once the gate lets its player's
  action through (`bActed`); the frames the take-over adds do not count, and they go back with the
  action. The token also comes back when the holder starts no action within `TokenIdleSeconds` (15)
  of the grant, when the holder presses End Turn, and when none of the soldiers its player moves
  has an action left. The holder gives it back at its next decision point (4). An action its player
  confirms after acting asks for the token again once the holder has given it back.
- A player confirms an action once, as in single player, and nobody holds the token while only
  looking.

**4. Per-action sync.** An action and everything it sets off end where the game's unit-actions loop
waits for the next decision: `TurnPhase_UnitActions` waits for new states (its location "Available
Actions"), the visualizer is idle, no latent submission runs and the AI behaviour queue is empty.
Interrupts, reaction fire, overwatch shots, reveals and scamper, kismet and its cinematics all run
before that point, on the acting machine.

- A scamper that waits for the squad's concealment to break does not hold that point. An attack
  that keeps the squad's concealment, such as a Reaper's shot from Shadow, alerts its target's
  group, and the game queues the group's scamper until the concealment breaks; meanwhile the player
  acts. A machine drops that queue as it starts to watch, and the machine that takes the turn
  queues the scamper of each group that has yet to scamper (`bPendingScamper`) again, except a
  group that was already pending at the XCom turn's begin frame: the round's end cleared its
  scamper, as in a game without hand-overs.
  The frame that makes a group pending carries the reveal data the base game wrote in place into
  an older version of the group (`CoopTactical.CarryRevealData`): a group sighted for the first time
  while it is alerted would otherwise reach the host with no instigator and no concealment wait.
- A guest that holds the token sends the frames it has not streamed (below) to the host at that
  point, waits for the ack, sends its kismet state and `CoopTokenRelease`, and watches again
  (`TurnPhase_CoopLeaseReturn`).
- With 3-4 players the host relays the frames the guest streamed to the guests as it relays a
  turn's frames in `PerPlayer` (a whole history), once the guest has returned the token or dropped, not while it acts: the
  holder would re-read a history under its live ability (`CoopTacticalNet.RelayGuestFrames`,
  `ReleaseRelay`). It waits for their acks and takes the turn back as at a hand-over
  (`RequestPauseReplay`, `EndReplay`, `TurnPhase_UnitActions`) without beginning the initiative
  again.
- After the host's own action, the host sends the frames it has not streamed to every guest and
  waits for each guest's ack by slot (`SyncAckSlots`); a guest that leaves drops out of the wait.
  The host keeps the history length it sent, and frames added after the send go out in another
  send before the next grant.
- **Streaming.** The holder's frames go to the watchers while the holder acts, so the watchers
  replay an action as the holder plays it. A holder sends once the action's event chain is in the
  history (no latent submission builds or runs) and keeps one send in flight: the host's next send
  waits for every guest's ack (`CoopSharedTurn.HostStreamDue`, log `streamed frames up to`), a
  guest's next send waits for the host's ack (`GuestStreamDue`). A guest sends through
  `CoopTacticalNet.SendTurnFrames` and skips the tick when the host may count it as gone. An
  action sends one chain at a time: a hack's finalize or a scamper after a reveal is a later send. At
  the decision point the holder sends only the frames past its last streamed send, and the host
  starts the show wait with no send when every frame went out streamed (`every frame up to N went
  out streamed`). When a holder drops, the host keeps the chains it received, and the action's
  soldier stands as far as those chains go; a drop between two chains of one action leaves that
  action half done. The holder's kismet state travels with its release, so a drop loses it, and
  the streamed frames of a dropped holder stay without the kismet state they ran. The host grants the token
  again only after the relay of those frames was acknowledged (`CoopSharedTurn.GrantWaits`).
- Then the host sends `CoopShowQuery`(epoch). Each watching guest answers `CoopShown`(epoch) once
  its replay has reached the newest frame and its visualizer is idle. Until then it sends
  `CoopShowProgress`(slot, epoch, frame, hung) every 2 s: the frame its replay shows, and whether
  a visualization action it runs is past its time-out. A report counts as progress when the frame
  went up or no action is past its time-out. The token comes free when every watching guest has
  answered. The host stops waiting for a guest that showed no progress for `ShownWaitSeconds`
  (30), and for every guest after `ShownCapSeconds` (300), and logs whom it stopped waiting for
  and why. A completed wait logs its length. The first wait of an XCOM turn covers only the last
  alien action, as the host streams the aliens' turn (below). A guest that the host stopped waiting
  for acts again once its replay has reached the newest frame; its takeover finishes the actions
  past their time-out, as at a hand-over.
- **Streaming the aliens' turn.** The host streams the aliens' frames as it streams a holder's, so a
  guest shows the aliens' turn while it runs and not after it. `CoopSharedTurn.OnInitiativeBegun`
  sets `bAlienTurn` at the first initiative that is not the XCom group's, and clears it at the next
  XCOM turn's begin, which logs `the aliens' turn went out in N sends while it ran`. While
  `bAlienTurn` is set, `HostStep` sends the frames past the last send whenever
  `CoopSharedTurn.AlienStreamDue` says so (log `streamed the aliens' frames up to N to M guests`),
  on the same path as a holder's streamed send (`CoopTacticalNet.SendTurnFrames`, a partial history
  by `WriteHistory`). A send goes out when the XCOM turn is not running, no latent submission builds
  or runs (`SubmittingNow`: an alien action's chain is complete only then), no send of the
  turn is unacknowledged (`SyncAckSlots`), and `MaySync` holds. Otherwise the frames wait and the
  host logs the reason once per change (`the aliens' frames wait for ...`: the mission history's
  acknowledgement from players, a whole history held for a join, the relay of a guest's frames, a
  player who does not hold the mission yet). A guest that joins in the aliens' turn is
  handled as in any turn: its mission history goes first and the stream waits for its acknowledgement. The
  test step `@waitalien` waits on a guest for the aliens' turn's first frame.
- A holder whose visualization hangs never reaches a decision point to act or give the token
  back. After `LeaseLimitSeconds` (120) of a grant, the host sends `CoopTokenRecall`(slot, grant).
  The holder finishes the actions past their time-out (`CoopTacticalRuleset.FinishTimedOutActions`,
  below) and returns the token with its frames at the next decision point. The host finishes its
  own actions past their time-out after `LeaseLimitSeconds` of its own turn.
- Nothing reloads between watching and acting: a machine watches in `PerformingReplay` and acts in
  `TurnPhase_UnitActions`, as at a hand-over in `PerPlayer`. A grant is a hand-over that skips
  `BeginInitiativeTurn`; a release is a hand-over back. The receiver resumes at the initiative the
  command names; when the command's index gives another initiative in its turn order, it looks the
  initiative up by its ID.

**5. Determinism.** Every roll happens on the acting machine and reaches the others as a result in
the history. A watcher stays in the replay while it looks, and the game's ruleset refuses state
submissions during a replay (`AddNewStatesAllowed`). The places where a watcher, or a player
without the token, could still submit a state during a shared turn, and their gates:

- A confirmed ability (the HUD's confirm, a path click, a hotkey, a harness step):
  `CoopTacticalRuleset.SubmitGameStateContext`, `SubmitGameStateContexts` and
  `LatentSubmitGameStateContext` refuse an XCom unit's player-input ability at the start of an event
  chain unless this machine holds the token and the unit's player plays here. What the AI chooses
  for the unit its behaviour tree runs or queues (a panicked soldier) passes. The HUD rolls the hit
  as it builds the context, before the submission. A refused context of another player's soldier
  and its roll are discarded; a context kept for the token keeps its roll (3).
- A click on a tile: `CoopTacticalController.PerformPath` marks the soldier as moving only for a
  move the gate lets through. Only the end of a move's visualization clears that mark, so a kept or
  refused move that set it would lock the soldier's moves.
- The HUD's confirm of a shot: the HUD commits its targeting before the submission and leaves the
  shooter's targeting camera on the camera stack for the shot's visualization to remove. The gate
  removes that camera, and ends the shooter's aim, when it keeps or refuses the shot. A camera left
  there outranks the look-at cameras of later visualizations (a shot's, an alien reveal's), and
  the stack updates only its active camera, so those visualizations wait for good.
- End Turn: `CoopTacticalController.PerformEndTurn` marks the player ready and submits nothing.
- Selection, the ability bar, the target picker and the shot HUD only read state.
- Screens that write state as they open (hacking) open only after a confirmed ability. Saves stay
  the host's (`CoopSaveGate`).
- The visualization of received frames (narratives, tutorials, kismet cinematics) runs in the
  replay, where the ruleset refuses submissions.

**6. Look-only control.** `CoopTacticalController.Visualizer_SelectUnit` lets any player select any
XCOM soldier. A watcher whose replay has reached the newest frame, with an idle visualizer, gets the
active-unit input state: it opens the ability bar and the target picker and sees hit chances. That
input needs a selected soldier, and the watch's begin clears the selection (`CoopWatchHUD`), so the
watcher selects its last soldier again, or one of its player's (`CoopTacticalController.LookOnly`).
New frames take the input back until they are shown, and close the target picker unless they are a
plain move (below). The gate in 5
refuses a confirm by a non-owner, and by an owner without the token, whose request it queues. Hit
chances are current because each action reaches every machine before the next one starts.

A machine that takes the turn back from watching (the host after another player's action, a guest at
its grant) keeps the soldier it had selected. The game gives the active-unit input only with a new
selection, and the replay's end asks for it while the replay still refuses it, so at each decision
point the controller gives that soldier the input back when the watch left it off
(`CoopTacticalController.GiveInputBack`). Without it the player had no cursor, no path and no move
until they selected a soldier again or cancelled a targeting.

A player's open target picker stays open while another player makes plain moves, and closes for
anything else: a shot, a reveal, a break of the squad's concealment, a mission rule, an overwatch shot
or a world effect on the moving soldier. When frames arrive (`CoopTacticalRuleset.OnHistoryRead`, for a
partial history and for a whole one) every frame the replay has yet to show is judged before the replay
steps the first of them (`CoopSharedTurn.FramesArrived`). A plain frame is a `StandardMove` of an XCOM
soldier, interrupted or not, the game's change frames that count it (`Analytics Unit Moved`) and that
give an alerted enemy its knowledge of the soldier (`UpdateAlertData [...]`), and a kismet frame whose
sequence op builds no visualization (`CoopSharedTurn.FramePlain`). The game keeps a move's interrupted
frame whenever anything submits a frame at that tile (`X2GameRuleset.SubmitGameStateContext_Internal`):
an overwatch shot, a first sighting, and also an alerted enemy that sees the soldier there
(`XComGameState_Unit.OnUnitEnteredTile`), which shows nothing. Once the squad's concealment is broken
nearly every move in an enemy's sight is interrupted so, and one closed a picker (run
`20261209-003920-test_shared_picker-2o6y3xjz`, "frame 512: an interrupted move"). What interrupted a
move has frames of its own between the interrupted and the resumed one, and each is judged. A soldier's
sight of a unit or an object it had not seen fires the map's `SeqEvent_UnitSawObject` and its
`SeqCond_CompareUnit` with a frame each, and the replay shows nothing for them: one closed a picker in a
partner's 2-tile move (run `20261208-181340-test_shared_picker-pp7tc5s0`). An op that shows something
(an `X2KismetSeqOpVisualizer`: a narrative, a matinee, a voice) still closes it with its own frame, and
so does a frame whose op the machine does not hold. Each judgement logs the frames it read
(`picker frames N to M: ...`, with each move's interruption). The host's grant keeps an open picker as well
(`CoopTacticalRuleset.TurnPhase_CoopLeaseOut`, `CoopReplayMgr.SetInputState`: the replay's start would
give the input to watching), and the controller skips what would end it while the replay shows a plain
move: the visualization-idle re-selection (`CoopTacticalController.OnVisualizationIdle`) and the
visualizer's selection of the moving soldier. Any other frame closes the picker before the replay shows
it, and the log says which frame and why (`input: targeting closed ... are not a plain move (frame N:
...)`). A picker left open under a shot's or a reveal's visualization holds its targeting camera on the
camera stack, above the look-at cameras that visualization sends, which then never arrive (5). The
look-only input used to come on under the raised HUD, and the targeting closed only when the guest's
frames came, or never when the guest returned the token unused. A drop of the test harness is no plain
frame (the unit's addition): tests drop before they open a picker (`test_shared_picker`). A move that
sights an enemy group for the first time is no plain move either (the game's first sighting looks at
the group), nor one that breaks the squad's concealment or ends where the soldier sees a world
narrative (a voice line with a look at it), so the test's plain moves are quiet (`@clickmove SPEC N
quiet`, `CoopSharedSteps.QuietPath`): no tile of the path sees a group no soldier has seen or stands
within an enemy's detection distance, and no world narrative is in sight from its end. A soldier that
shot has no action points left for another targeting; `@refillap SPEC` gives a turn's action points
again, so Bob's last targeting in `test_shared_picker` does not depend on where his other soldiers stand.
A kept picker takes the player's own keys as a fresh one does: Escape and the right button close it
(`UITacticalHUD.OnUnrealCommand`), Enter confirms its shot. `test_shared_picker` sends them through the
game's input (`@inputkey`, which is `XComInputBase.InputEvent`), never a call of the HUD. A red screen
on top of the stack takes every key before the HUD sees it (`XComInputBase.InputEvent` gives it the key
first and `UIRedScreen` consumes input), so `@inputkey` closes every red screen right before its key.

The look-only input also sends the player's presence: cursor, selected soldier and planned path
(`CoopPresence.Plans`), so every player sees the others plan while the token is free or another
player holds it. While a machine shows new frames it repeats its last presence instead (`KeepLive`),
and its marks stay on the other screens. The token holder alone used to send it: the marks showed
only between a grant and its release.

A watcher takes no selection that its replay makes while it shows frames: the replay selects each
XCOM soldier whose move it shows (`X2Action_MoveBegin`). A selection marks every action of the
current and pending visualization blocks as interrupted by a new unit, and an alien reveal so
marked plays its matinee without the camera that advances it, so the reveal never ends.

**7. End of turn.** End Turn marks the player ready (`CoopReady`); a player who acts again is no
longer ready. A ready holder gives the token back at its next decision point, so nothing it set off
is still in flight when its frames go out. A player whose soldiers have no action left counts as
ready. Once the token is free and every connected player is ready, the host ends the XCOM turn with
the game's own end of turn. A guest whose drop or launch wait runs counts as not ready. The game's
loop ends the turn by itself once no XCOM soldier has an action left. The aliens' turn runs on the
host as in `PerPlayer`, and its frames stream to the guests while it runs (4).

**8. Drops.** When the holder's connection closes, the host takes the turn back at once, as when a
guest leaves in its turn in `PerPlayer`; that action is lost. The token comes free and the dropped
player leaves the queue. Its soldiers follow `CoopDropWait`: its wait holds the end of the turn (7),
the host can press Take over now, and then the host plays them (`CoopRole.ControllerOf`); no time limit ends the wait.
Once the host plays them, they stay the host's until their player watches the mission again: a
reconnect gets a launch wait, but the host keeps moving them while the guest loads
(`CoopDropWait.GuestPlays`). A rejoining guest loads the mission as a watcher through the existing
path, gets the token's state when it starts to watch, then asks for the token like any player.
A host's send that the pacer dropped with a closing connection (`TransferDropped`, kind `shared`)
goes out again as a whole history to every connected player, since a guest that dropped it holds a
history with a gap (`host: the shared turn's send was dropped with a closing connection`).

**9. Start, end, evac, timers and new units.** In both turn modes the first turn of a map the host
built (a launch, a transfer to the mission's next map) waits for every guest on its way to that map
(the user's decisions Q116 and Q167; `CoopTacticalRuleset.StartHoldKind`, `TurnPhase_CoopStartHold`):
the host's rules stop before the turn's phase begins, its input is off, and its WAITING box names
the guest that loads, with Start without them. A later XCom turn whose begin splits a squad nobody
owns (`CoopSquadSplit`: a campaign that became a co-op one inside a mission) waits the same way, so a
guest that joined the running mission and still loads it gets its soldiers at that turn, not one
turn later (Q167). A guest is on its way while its wait runs and it does not watch the mission yet,
and it is connected (it loads the map), or it has not come back since the map's build while
`CoopLink` still waits for the build's guests (`MissionSlots`, `WaitForGuestsSeconds`;
`CoopDropWait.OnItsWay`). A guest whose connection closes while it loads is away (Q124): the turn
begins, and its soldiers wait for it as in a drop (8). The hold has no timer of its own, and the
host's log says why each guest holds the turn and why it stops holding it (`start hold:`). The turn
begins in the frame the last guest watches, so its banner shows on every machine together
(`CoopTurnBanner` logs the first banner of a map with the time of the system clock). A guest that
watches before the first turn begins gets no banner of a turn in progress (`SendRunningTurn`). A
loaded game (a save, Restart Mission) resumes its turn without the hold: the base begins that turn
in its load path, and a turn saved after its begin must not begin again; with a squad nobody owns,
the next XCom turn holds for the split. A guest asks for the token once it watches the mission
(`CoopWatching`). An action that ends the mission on a guest ends it as a guest's turn ends it in
`PerPlayer` (`CoopGuestEndedMission`);
evac is an action; a transfer to the next map runs through `GuestTransfer`. Kismet counts mission
timers at the XCOM turn's start, on the host, and its state travels with every grant and release.
Units created
mid-mission (reinforcements, Avenger defence soldiers, a rescued VIP) join the single XCom group at
the next XCOM turn start. An owned soldier stays its owner's. A unit that an ability makes an XCom
unit (the Templar's Ghost, a hacked robot, a dominated or mind-controlled alien) goes to the owner
of the ability's user, in a frame of its own on the machine that ran the ability
(`CoopOwnership.InheritOwners`); this holds in `PerPlayer` too. A robot keeps its slot when a hack
ends, so the next hack overwrites the owner of a non-soldier; a soldier freed from mind control
keeps its owner. Any other unit without an owner (a VIP) is the host's. A mind-controlled soldier
is on the alien team.

**10. Risks, and what the first version leaves out.**

- Every action of a guest costs a round trip before and after it: partial history, ack, kismet,
  grant or release, the shown answers. With 3-4 players each guest action also costs a relay of
  its whole history to each other guest, so the cost grows with the number of players. Expect
  seconds between actions.
- An idle holder holds up the others for up to `TokenIdleSeconds`.
- A unit without an owner, such as the VIP, belongs to the host. A guest cannot act with it.
- No button asks for the token without an action.
- The look-only HUD on a watcher runs the game's targeting while the replay manager is in a replay,
  a combination the game never runs.
- The token, the queue and the ready marks live on the host only; a mid-turn save keeps none of
  them, and a loaded save starts the turn with the token free.
- The gate counts only context submissions as an event chain. A player-input ability that a
  listener submits inside a chain of raw `SubmitGameState` or `SubmitGameStates` calls counts as a
  new player action, and the gate refuses it on a machine without the token. No base-game case is
  known; a mod can hit it.
- A new initiative in the middle of the XCOM turn (a Chosen's activation, the Juggernaut sitrep, a
  second XCom group) begins the shared turn again: the ready marks clear, the banner shows again,
  and the players press End Turn again.
- A rejoining guest acknowledges histories only once it is on the mission map, so every grant
  waits until its load ends, and so does the stream of the aliens' frames: a guest that rejoins in the
  aliens' turn holds the stream until its mission history is acknowledged (the next XCOM turn begins
  with the frames that were held).
- The stream sends an alien action only once its chain is complete, so a guest shows an alien action
  after the host played it, by the length of the send and the guest's own replay. A turn of a few
  seconds with no alien action in it streams nothing.

## Settings

`Config/XComCoopCampaign.ini`, main keys:

| Key | Default | What it does |
|---|---|---|
| `CoopLink.DefaultPort` | 7778 | Port the host listens on |
| `CoopLink.WaitForGuestsSeconds` | 120 | How long the host waits for the guests that were connected before a mission's build, or before the return to the Avenger, before it sends the history to those back. A later guest gets the history when it comes; its soldiers wait for it with no time limit |
| `CoopHeartbeat.SilenceSeconds` | 25 | How long a game hears nothing from another game before it counts that game as gone |
| `CoopHeartbeat.DeafSeconds` | 10 | How long the host has not heard a guest's beat, while the host's beats reach the guest, before the guest leaves the connection and reconnects |
| `CoopAutosaveMgr.AvengerAutosaveSeconds` | 60 | On the Avenger, the shortest time between two host autosaves for guests' changes; 0 turns them off |
| `CoopLink.bAutoHostOnLoad` | true | Loading a co-op save opens the server |
| `CoopTactical.bSplitXComGroupAtStart` | true | One initiative group per player (`PerPlayer`) |
| `CoopTactical.TurnMode` | Shared | `Shared`: one XCOM turn for all players, one action at a time ("Shared turns"); `PerPlayer`: a turn for each player (host) |
| `CoopSharedTurn.TokenIdleSeconds` | 15 | A player who holds the token and starts no action in this time gives it back |
| `CoopSharedTurn.ShownWaitSeconds` | 30 | The host stops waiting for a guest whose replay showed no progress in this time |
| `CoopSharedTurn.ShownCapSeconds` | 300 | The longest the host waits for a guest to show an action before the next action starts |
| `CoopSharedTurn.LeaseLimitSeconds` | 120 | After this time of holding the token, a player's visualization actions past their time-out are finished, and a guest returns the token |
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
  players); a group of 3 or 4 hosts by address. The refusal of a co-op Steam invite in a
  co-op campaign (see Joining) is untested over Steam; whether Steam lets the player accept
  the same invite again from the main menu is unknown.
- Over Steam a guest whose game quits closes no connection: the host notices it when its
  beats stop, after about 30 s (`CoopHeartbeat`). This is untested over Steam.
- A guest goes through the main menu during a mission launch (covered by the loading
  screen); only the host launches missions.
- A guest that joins mid-mission can lose its first turn.
- Quitting to the main menu can crash the game (not fixed).
- A "<name> left the campaign" notice can show for a guest that did not leave.
- A guest that takes a free seat in the middle of a mission gets no join notice.
- **Restart Mission** is supported from the host's pause menu only (`CoopLink.HostCloseForRestart`); a guest's
  is not handled.
- The base game's own chat on the J key, used by a guest, sends the guest's Steam name, not the co-op name; the
  co-op chat is on H (`CoopChat`).
- A guest's own Squad Select cannot make weapon upgrades, appearance changes or implants: those edits need the
  baton, and the guest makes them in its own Armory. When another mod replaces the host's Squad Select
  (robojumper's), a guest has the Loadout buttons and no Squad Select of its own.
- A campaign keeps no record of which player slots have had a player. When the host hosts a
  campaign again on the Avenger (the co-op screen's Host co-op, or a loaded save), a new player who joins before a
  returning player takes the lowest free slot, and with it the soldiers of the player who had
  that slot. The returning player then gets another slot. Let the returning players join first.
- A guest that asks for a slot another game still plays joins as a new player: that game
  answers the host's roll call (5 s), so the guest gets a free slot and counts, with no
  soldiers until the host gives it some. This also happens to a player whose old game
  still answers after a restart. An old game that hangs or crashed misses the roll call:
  the host closes its connection, and the restarted game gets its slot back. If the old
  game said that it loads a map or plays a movie (`CoopHeartbeat`), it keeps its slot through
  every roll call and holds no one up. Only a restarted game that claims its slot waits for
  it, up to the phase's bound (300 s for a load) from its start, and 5 s more. If the old
  game's connection closed, the host does not wait.
- A resync reloads the Avenger on every guest, also on guests still in sync: the engine
  sends a history to every connection. An edit screen open on such a guest closes.
- A player whose network drops or whose game freezes is noticed after about 30 s
  (`CoopHeartbeat`). A game that blocks without telling the others first counts as frozen
  after 25 s; in the lab a save blocked it for 9 s (the host announces its whole-history
  sends, which blocked it for 13 s at 62 MB). A guest that wakes from such a block, with its last beat 23 s old or more, leaves
  the connection itself and rejoins: the host has closed it or closes it before the guest's
  next beat arrives. The engine's connection timeout is 360 s (`Config/XComEngine.ini`), above the
  longest story movie (212 s); the host's engine has closed a frozen guest's connection 18 to
  23 s after the freeze, before the heartbeat did (cause not known), and the host handles that
  close as any other. When the host's heartbeat drops a guest, the engine's own connection
  to it stays open until the engine closes it (23 s later in a live game): no script call
  closes one connection (`CoopRole.CloseConnection`). The heartbeat measures a game's own block with the PC's time of day: a
  clock that jumps by an hour (daylight saving) makes every guest drop the host once, or hides a
  freeze for an hour. Over direct IP a game that quits is noticed within about
  7 s, after the host's roll call.
- Mods that replace `UINarrativeMgr` conflict with the shared story movies. Mods
  that replace `XComHeadquartersController` conflict with the guest's Avenger exit. Mods that
  replace `UICredits` conflict with the pause before the credits' Back button leaves the
  Avenger. Mods that replace `XGStrategy` conflict with the pause before the host's mission
  launch leaves the Avenger. Mods that replace
  `UIStrategyMapItem_Region`, `UIStrategyMapItem_POI`, `UIStrategyMapItem_BlackMarket`,
  `UIStrategyMapItem_ResourceCache`, `UIStrategyMapItem_ResistanceHQ`, `UIScanButton`,
  `UIStrategyMapItem3D`, `UIStrategyMapItemAnim3D` or `UIStrategyMap_MissionIcon` conflict
  with the Geoscape's baton checks.
- A guest's visualization that times out while it waits for its turn is finished by the
  mod so the turn can start. The cause (an AI reveal timing out on the guest) is unknown.
  `CoopTacticalRuleset.FinishTimedOutActions` finishes each action past its time-out, as the game's
  `DebugClearHangs` does, and first takes the action's cameras off the camera stack through the
  release the game runs for a new unit selection (`HandleNewUnitSelection`); it logs each action
  it finishes. Without that release the camera of a finished action stayed on the stack, since
  only the action's own code removes it: the hidden-movement indicator's camera outranked the
  look-at cameras of later visualizations, and the host waited for good after a takeover. Four of
  the game's actions add a camera without that release (`X2Action_GetOverThere`,
  `X2Action_MoveVisibleTeleport`, `X2Action_ReanimateCorpse`, `X2Action_Reflex`): one of them
  finished this way can still leave its camera.
- With red screens off, as Steam starts the game (`-noRedScreens`), the engine ends a visualization action
  at its time-out (`X2Action.TimeoutSeconds`, 10 s for most actions) by itself and logs nothing; with red
  screens on it logs `detected a time out, which will likely result in a hang` and lets the action run on,
  which `FinishTimedOutActions` and the shared-turn recall act on. On a player's machine a stuck action
  so pauses play for its time-out and the turn goes on, but the engine's end leaves the action's cameras
  on the camera stack: a camera with no end of its own (the hidden-movement indicator's) outranks the
  camera of the next look, which waits out its own time-out (10.5 s). The mod listens to each action's end
  (`CoopTacticalRuleset.OnActionCompleted`, the game's `X2Action_Completed` event). For an action past its
  time-out that the mod did not finish, it logs `visualization action ended at its time-out: <class>
  <name> on frame <n> after <s> s state=<phase>` with the look's camera or the matinees it waits on,
  then the camera stack, and takes the action's cameras off (`HandleNewUnitSelection`). The line in a
  player's `Launch.log` (kept in `CoopLogs`; a guest's line also in the host's log) names each pause.
- Popups (research done, new missions) show only on the machine on the Geoscape, which is
  the host's (found in the strategy prototype, not rechecked since).
- With 3 or 4 players, the changes of a guest that has control reach the other guests when
  control passes on, not while that guest plays. After a long turn with control the
  forwarded changes can be large; past the engine's batch limit the next holder reloads
  the host's campaign (a resync).
- The campaign fingerprint that finds out-of-sync copies covers finished research, not
  research or other projects in progress.
- With 3 or 4 players, a slot claim while the slot's live player applies a history of less
  than about 10 MB (no load in progress) can miss that player's roll
  call answer: such an apply blocks its game for up to about 6 s, and the game does not
  announce it (`CoopHeartbeat`). The claimant then gets the slot, and the live player joins
  again as a new player.
- One slow guest sets the pace of the host's histories for every guest. The engine's `TickOutData`
  (XCom2.exe +0xe05fa0) sends each queued piece to every connection in the same frame and then removes it,
  and `SendData` never reads the piece's connection index, so script cannot send a batch to one guest only.
  With one guest at 60 ± 40 ms lag and 1 % loss, the host's histories to both guests took 1.6 to 2.2 s for
  622 to 697 pieces, against 0.2 to 0.4 s with one guest and no lag (runs
  `20261208-131717-test_shared_threeplayers-lbe33h4u` and `20261208-132311-test_shared_turn-qshqunwn`).

## Build

Needs the XCOM 2 War of the Chosen SDK (Steam), PowerShell 7, Python with
[uv](https://docs.astral.sh/uv/), and **copies** of the game used only for tests (never build
into or test with the install you play):

```powershell
git submodule update --init             # once: the Community Highlander's source (X2WOTCCommunityHighlander)
$env:XCOM2_SDK = "<SDK dir>"            # ...\XCOM 2 War of the Chosen SDK
$env:COOP_WORKSPACE = "<workspace>"     # holds the test copies of the game, locks and run logs
$env:SYSINTERNALS_HANDLE = "<handle64>" # Sysinternals handle64.exe (download it yourself)
tools\setup_lab.ps1 -Instances 4        # once: clean-reference copy plus test-install, -b, -c, -d
tools\preflight.ps1                     # checks the tools, the SDK and the test copies
tools\build_mod.ps1                     # package in .build\Mods\WOTCCoopCampaign
tools\build_mod.ps1 -Harness -OutDir .build\LabMods  # the lab harness in .build\LabMods\WOTCCoopLabHarness
```

The lab's test bot is a package of its own, `WOTCCoopLabHarness` (`WOTCCoopLabHarness/Src`): `CoopHarness`, the
classes of its `@` steps (`CoopContentTests`, `CoopExperiments`, the `*Steps` classes) and its probes. It compiles
against the mod's source, and only lab copies install it, beside the mod (`coopkit.game.prepare`). The release
(`make_release.ps1`) and ModBuddy build the mod alone, so a player's game has no bot. The mod never calls the harness;
the text forms and screen rects that both use live in the mod (`CoopFormat`, `CoopDrawn`).

The build compiles inside the SDK, so `build_mod.ps1` holds `<workspace>\locks\sdk.lock`
and builds run one at a time. Script test runs hold the same lock; game starts do not (see the
mutex note under [Tests](#tests-several-game-copies-on-one-pc)). The tests build through `coopkit.build`, which keeps
the six newest builds of the mod, of the lab harness and of the script tests in `<workspace>\builds`, by the hash of
their source: a checkout whose source another checkout of the PC built (a new worktree, a branch switch) copies that
build instead of compiling.

Each build writes a build id into the package. `tools/build_id.ps1` prints it: 8 hex digits of a
SHA-256 over the files in `WOTCCoopCampaign`, by path and content. The `.x2proj` stays out, because the
package does not ship it. Line endings do not count: a checkout with CRLF and one with LF give the same
id. Two builds of the same source get the same id; a change to any other file there gives a new one.
`.scripts/build.ps1` writes the id into the SDK's copies of `CoopBuildInfo.uc`, the one it compiles and
the one the package ships, for `build_mod.ps1` and ModBuddy alike. The repo's copy keeps `unstamped`, so
a build changes no tracked file. The game logs the id at start (`CoopModCheck: build <id>`). The mod
check refuses a partner whose id differs: the guest's dialog and the host's toast show both ids. Lab
runs build through `build_mod.ps1` too; `coopkit` builds the mod again when its source or a build script
changes, and the harness again when its source, the mod's source or a build script changes. The harness lies
outside `WOTCCoopCampaign`, so a harness change keeps the mod's build id; `coopkit` names the harness by an id of
its own, the same digest over the files in `WOTCCoopLabHarness`.

Build scripts: [X2ModBuildCommon](https://github.com/X2CommunityCore/X2ModBuildCommon)
(MIT, in `.scripts/`). They need Windows PowerShell 5.1; `build_mod.ps1` starts them there.

### Community Highlander

The mod needs the Community Highlander (CHL), Workshop item 1134256495. The submodule
`X2WOTCCommunityHighlander` pins the CHL tag the stable Workshop item runs (v1.32.0). Every build compiles
against its source: `.scripts/build.ps1` adds its `Src` with X2ModBuildCommon's `IncludeSrc` and writes
its version into it, as CHL's own build does. CHL's `XComGame`, `Core` and `Engine` replace the SDK's in
`Development\Src` for the build. The next build mirrors `SrcOrig` into `Src` again, so the SDK keeps no
CHL file; CHL's `Globals.uci` differs from the SDK's, so the first build after a switch compiles every
package again (about 2.5 minutes). The package does not ship CHL: players run the Workshop item.

In game, `CoopChl` reads the running CHL's version (`CHXComGameVersionTemplate`) and `CoopRequirements`
refuses to host or join without CHL or with a version older than the pin: the main menu shows the reason
once per game start, and again at **JOIN CO-OP** or **HOST CO-OP**. Without CHL the mod's package still
loads, with no import error in the log: the CHL classes it names read `none`, so the check runs. (Checked
by running the script tests on the vanilla game's script packages: all passed but the ten that need CHL or
a server, which the refusal keeps closed.) The mod check compares the CHL versions of host and guest; the
guest's dialog and the host's toast name both.
`XComGame.ini` lists the four mods that replace the same game classes (`CHModDependency`, a popup from
CHL at start) and runs the mod's DLC hooks last (`CHDLCRunOrder`).

CHL's Alien Hunters component, the mod `DLC2CommunityHighlander` (Workshop item 2534737016, "[WOTC] Alien
Hunters Community Highlander"), replaces the DLC's `DLC_2` script package. CHL needs it in a game with that
DLC: without it CHL logs `DLC_2 -- NOT LOADED - REQUIRED` and, until the player has run the component once,
raises its own dialog on the main menu. Co-op does not need it, so it is a warning, not a requirement:
`install.ps1` warns and installs, and `CoopChl.Dlc2Missing` makes CHL's own check once per game start
(`DLC_2` among `Helpers.GetInstalledDLCNames`, class `DLC_2.CHDLC2Version` not loaded), which the main menu
shows as a dialog when every requirement is met; hosting and joining go on. `CoopChl` logs what it found
("Alien Hunters runs with its Community Highlander" and the like). The mod check compares the component like
any mod.

A dialog raised while a mod screen is up stays on top of it: `UIDialogueBox` is pushed once and kept in
front (`UIScreenStack.ForceStackOrder` moves it to the top after every push, which takes the focus from the
new screen and hides it), and draws in the movie's highest depth. When the player closes the last dialog,
`Pop` gives the focus back to the screen below, and the screen shows again. So the mods-differ screen
(`CoopModsScreen`) comes back after CHL's dialog, and the mod's own dialogs queue behind CHL's in the
same box (`UIDialogueBox.AddDialog` keeps the shown one first). The main menu's dialog also waits until the
menu has the focus again.

The lab copies run the same builds as players: `coopkit.chl` downloads the pinned GitHub release assets,
which are the Workshop items' uploads, checks their SHA-256, unpacks them once into `<workspace>\chl\<tag>`
and installs CHL into each copy's `Mods` folder, and the Alien Hunters component into each copy with that
DLC; each run makes them active mods. To move the pin: check out the new tag in the submodule, set `TAG` and
both builds' SHA-256 in `coopkit/chl.py` and the `MIN_` constants in `CoopChl.uc`
(`tests/offline/test_chl.py` checks that the tag and the constants agree).

## Native layer

Co-op needs the mod's native DLL, `WOTCCoopNative.asi`: without it, or when it does not know the
game's `XCom2.exe` or runs in safe mode, the mod refuses to host or join and says why (`CoopNative.Problem`,
checked by `CoopRequirements`). The DLL never runs script; script asks it through the console.

**Build.** The crate is `tools/native` (Rust, `x86_64-pc-windows-msvc`):

```powershell
tools\build_native.ps1 -OutDir <dir>        # WOTCCoopNative.asi, .pdb and the default WOTCCoopNative.ini
tools\build_native.ps1 -OutDir <dir> -Lab   # the lab's build: the same DLL with the heap check and the net probe
```

The player build stops when the `.asi` names `CreateRemoteThread`, `WriteProcessMemory`, `VirtualAllocEx` or a
`COOPHOOK_` switch: those belong to the lab. `cargo test` in `tools/native` (and `cargo test --features lab`) runs
the unit tests: the exe pin and its byte checks (also against the lab's clean `XCom2.exe`, or the file `XCOM2_EXE`
names), the bridge's commands, the start marker, the ini, the log archive, and the link part's NAK wait, resend timer
and counts on a made-up channel and clock.
`tests/offline/test_native.py` runs them, checks the player build, and loads the DLL into a stand-in for
`XCom2.exe` (`tools/native/examples/host.rs`) through a normal exit and two crashes.

**Files.** `install.ps1` puts [Ultimate ASI Loader](https://github.com/ThirteenAG/Ultimate-ASI-Loader)
(UAL; release and SHA-256 in `tools/native_pins.json`) in `Binaries\Win64\dinput8.dll`, and the DLL and its ini in
`Binaries\Win64\scripts`. `XCom2.exe` imports `dinput8.dll`, so UAL loads with the game, loads every `.asi` in
`scripts` and calls its `InitializeASI`. The DLL starts once, before the engine runs; it touches no engine object
then. Its own files are in `<Logs>\WOTCCoopNative`, beside `Launch.log`. `<Logs>` is
`Documents\My Games\XCOM2 War of the Chosen\XComGame\Logs`, or `<game>\XComGame\Logs` with `-nohomedir` (the
lab):

| File | Holds |
| --- | --- |
| `WOTCCoopNative.log` | One line per start (version, exe pin, bridge, safe mode, unclean exits, features), each finding of the pin, each crash; moved to `WOTCCoopNative.old.log` past 1 MB |
| `start.txt` | The start marker and the events script has not read yet |
| `crash-<date>-<time>.dmp` | A minidump per crash; the newest 3 stay. The next start after a co-op game moves that game's dumps into `CoopLogs` |

**Kept logs** (`tools/native/src/archive.rs`). At its start, before the engine copies `Launch.log` to a backup, the
DLL reads the log the game before it left. When that game took part in a co-op session (a line of `COOP_LINES`:
the host's server opened, or a guest's slot), it keeps the game in `<XComGame>\CoopLogs\<yyyymmdd-hhmmss>`, named by
the time that game opened its log: `Launch.log`, `WOTCCoopNative.log`, `start.txt`, the co-op ini files, that game's
crash dumps and the engine's crash folders (moved), and on a host each guest's log decoded as
`guest-<player>-<session>.log`. The newest 10 folders stay. `tools/collect_logs.ps1` zips them for a bug report.
Every start logs `co-op logs:` lines in `WOTCCoopNative.log`: what it kept, or why it kept nothing (no `Launch.log`,
no co-op session, `KeepLogs=0`), and each file it could not find, copy or move.

`WOTCCoopNative.ini` (beside the `.asi`): `Enabled=0` turns every part off but the bridge, `CrashRecord=0` turns the
crash record off, `KeepLogs=0` the kept logs, and `DelayedNak=0`, `ResendTimer=0`, `NoAckBadPacket=0` and
`NetStat=0` each turn one part of the link off (see Link).

**Build pin.** At its start the DLL reads `XCom2.exe`'s PE header (TimeDateStamp, SizeOfImage, CheckSum) and picks
the row of `BUILDS` (`tools/native/src/pin.rs`) with that header; today one row, `steam-8270065` (Steam build
8270065, the same exe as `tools/native_pins.json`). Before it changes a pointer it checks the bytes there: the slot
must hold the game's function, and the function must start with the bytes the row names. The link's call, cave and
jumps must hold their bytes too. An exe with no row, or with other bytes at a site, is unknown: the DLL patches
nothing but the bridge, logs the header (`unknown exe: no row for timestamp ... size ...`) or the site, and reports
`exe=unknown`. A new game build needs a new row, its sites found again.

**Bridge.** Script calls `WorldInfo.ConsoleCommand("coopnative <command>", false)`. `AActor::ConsoleCommand` hands
each line to `UXComEngine::Exec` through slot 0 of the engine's `FExec` vtable (RVA `0x17dfb88`, holding `+0xb92120`)
and, with `bWriteToLog` false, returns what Exec wrote. The DLL swaps that one pointer: a line that starts with
`coopnative` gets the DLL's answer, every other line goes on to the game's Exec. Without the DLL the answer is "".

| Command | Answer |
| --- | --- |
| `status` | `coopnative 1 version=<x.y.z> exe=<row\|unknown> safe=<0\|1> features=<list>` |
| `events` | `coopnative events n=<count>`, then one event per line, oldest first; each comes once |
| `menu` | `coopnative ok`; the game is on the main menu, so the start marker reads clean |
| `play` | `coopnative ok`; the game is on another map, so the start marker reads running |
| `netstat` | `coopnative netstat on=<parts\|-> n=<channels> waiting=<n> readfail=<n>`, then one line per XCom channel (see Link) |

`CoopNative.AtMap` asks `status` once per map load (`UIScreenListener_CoopNative`), logs it as
`CoopNative: status ...`, sends `menu` or `play`, and logs each event as `CoopNative: native event: ...`. A guest
sends its status with its hello, and the host logs `CoopNative: player <name>: <status>`.

**Safe mode.** The DLL writes `state=running` into `start.txt` at its start, and `state=clean` at a normal exit
(`DLL_PROCESS_DETACH` at `ExitProcess`) and on `menu`. A start that finds `running` counts one unclean exit (a
crash, a kill, a hang ended by hand) and queues the event `unclean exits=<n>`. At two in a row the DLL starts in safe
mode: it patches nothing but the bridge, reports `safe=1`, and the mod refuses to host or join for that game. A clean
exit or the main menu sets the count back to 0, so the next start patches again. The lab deletes `start.txt` before
each game start, since its runs kill games on purpose.

**Crash record.** With `CrashRecord=1` the DLL sets an unhandled exception filter, chained to the one before it. At a
crash it writes `crash-<date>-<time>.dmp` through the game's own `dbghelp.dll`, and the log line
`crash: rva=<module>+0x<offset> code=0x<exception> thread=<id> exe=<row> dump=<path>`. The next start queues the
event `crash rva=... dump=<file>`, which the script logs at its first map. Read the dump with
`tools/minidump_info.py`, or open it in WinDbg with the game's `XCom2.exe` and `WOTCCoopNative.pdb` (from
`build_native.ps1`) on the symbol path.

**Link.** The engine's reliable channel for co-op data is `UFxsChannel`, the XCom channel: every remote command and
history piece goes through it. Over a link whose packets arrive out of order the engine alone moves histories at about
35 pieces (608 bytes each) a second. `UNetConnection::ReceivedPacket` counts each packet id in a gap of the acks as
lost (`+0x942f45`), and `UChannel::ReceivedNak` (`+0x942990`) sends each unacked bunch of that packet again under a
new packet id at once; the late ack of the first send then matches nothing. In the lab at 60 ± 40 ms lag and 1 % loss
on each copy, the engine sent 204 to 228 pieces a second again and delivered 35 to 37; at a fixed 60 ms lag it
delivered 148 to 157 a second, and with no lag 1,243 to 1,881 (runs `20261208-141204-test_shared_link_stream-m3pacv3c`
and `20261208-140705-test_shared_link_stream-aj94pz9v`). The engine's rates (`MaxClientRate`,
`MaxInternetClientRate`, `ConfiguredInternetSpeed`) do not limit this path: set to 1,000,000, the same links carried
33 to 48 and 150 to 180 pieces a second (runs `20261208-141424-test_shared_link_stream-y702ub2z` and
`20261208-140941-test_shared_link_stream-d818epe_`). On a pinned exe outside safe mode the DLL's link part
(`tools/native/src/link`) changes when this game sends again and what it acks; no byte on the wire changes:

| Switch | What it does |
| --- | --- |
| `DelayedNak` | The XCom channel's `ReceivedNak` slot (vtable RVA `0x166af30`) holds a NAK 100 ms. The channel's next tick after that calls the game's `ReceivedNak`, which sends only what is still unacked; a NAK whose bunches were acked meanwhile sends nothing (`saved`) |
| `ResendTimer` | After the channel's open the engine sent a bunch again only on a NAK. The wrapper of the channel's `Tick` slot (`0x166af38`) sends each of the first 8 unacked bunches again through `SendRawBunch` (`+0x948d60`) once it went 1 s without an ack, as the engine's own `Tick` does before the open |
| `NoAckBadPacket` | `ReceivedPacket` acked a packet whose read failed, so the partner freed bunches this game never read. Six jumps from a failed read (`+0x942edb` to `+0x943247`) go past the ack instead, and the partner sends those bunches again |
| `NetStat` | The call of `ReceivedPacket` in `ReceivedRawPacket` (`+0x94370a`, through 12 bytes of padding at `+0x943684`) counts packets whose read failed, and `coopnative netstat` answers the counts |

`WOTCCoopNative.log` names the parts that are on at the start (`link: delayednak, resendtimer, ...`) and each packet
whose read failed (the first 20, then every 100th). The `netstat` answer's channel lines are
`ch=<index> conn=<address> st=<state> open=<0|1> sent=<n> recv=<n> naks=<n> resent=<n> saved=<n> timed=<n>
readfail=<n> out=<n> unacked=<n> oldest=<ms> q=<n> in=<n> deafms=<ms> heard=<ms> rtt=<ms>`: reliable bunches this
game numbered and read in order since the channel's first tick, NAKs that held its bunches, bunches sent again (after
a NAK or by the timer), NAKs that sent nothing, bunches the timer sent, packets of its connection that failed their
read, bunches out and unacked (the window holds 127), the time since the partner last acked the head of the window,
messages queued behind the window, bunches received ahead of a missing one, the time the head waited past 1 s, the
time since the last packet from the partner, and the engine's round trip. Script logs the answer as
`CoopNative: netstat, <why>: ...` (`CoopNative.TickNetStat`, from the heartbeat's tick): while a partner is late or
a guest's beats go unheard, and while a channel holds data back, at most every 5 s, and at once when a packet failed
its read; and before a leave because a partner went quiet (`LogNetStat`). The lab's net probe chains in front of the
link part's slots and reads packets through it. `test_shared_link_stream` checks the rate at 60 ± 40 ms lag and 1 %
loss.

## Release

```powershell
tools\make_release.ps1 -Tag v0.3.0      # .build\release\WOTCCoopCampaign-v0.3.0.zip and WOTCCoopNative-v0.3.0.pdb
gh release create v0.3.0 .build\release\WOTCCoopCampaign-v0.3.0.zip .build\release\WOTCCoopNative-v0.3.0.pdb --prerelease
```

`make_release.ps1` builds the mod (`build_mod.ps1`) and the player build of the native DLL (`build_native.ps1`
without `-Lab`), so it needs the SDK, cargo and the network. It deletes `.build\release` first: keep release notes
elsewhere. The zip holds:

| Path in the zip | What it is |
| --- | --- |
| `WOTCCoopCampaign\` | The mod package |
| `Native\WOTCCoopNative.asi`, `Native\WOTCCoopNative.ini` | The player DLL and its default settings (`tools/native/WOTCCoopNative.ini`) |
| `Native\dinput8.dll` | Ultimate ASI Loader, from the download `ual` pins in `tools/native_pins.json`, checked against its SHA-256 |
| `Native\UltimateASILoader-LICENSE.txt` | UAL's licence (MIT), from its repo at the pinned tag |
| `Native\native_pins.json` | `tools/native_pins.json`: the SHA-256 of each `XCom2.exe` the DLL knows, and the UAL pin |
| `install.ps1`, `install.cmd`, `collect_logs.ps1` | The installer, and the script that zips a player's logs for a bug report (README "Logs and bug reports", `docs/playtest.md`) |
| `SHA256SUMS.txt` | A SHA-256 for every other file, in `sha256sum` format |

The DLL's `.pdb` stays out of the zip: attach it to the release, since WinDbg needs it to read a player's crash dump
(see [Native layer](#native-layer)). An exe row in `native_pins.json` and a row of `BUILDS` in
`tools/native/src/pin.rs` name the same game build: a new game build needs both.

Before a release: `uv run pytest --tier release --rerun` on the lab build, `--tier smoke` with `COOP_NATIVE=player` (the
DLL the zip ships), a session on two Steam accounts, and a playtest with a friend on the release candidate
(`docs/playtest.md`).

`install.ps1` installs the newest release, pre-releases included, from the zip asset whose name starts with
`WOTCCoopCampaign-`. The README's install command fetches `install.ps1` from `master`. Before it writes a file it
checks the files against `SHA256SUMS.txt`, `XCom2.exe` against `native_pins.json`, Smart App Control, a Workshop copy
of the mod, the Community Highlander and an existing UAL under any of its 19 DLL names, and stops on any problem with
"Nothing was installed." With Alien Hunters (`XComGame\DLC\DLC_2\DLC_2.XComDLC`) and no `DLC2CommunityHighlander` in
the Workshop or `Mods`, it installs and ends with a warning that names Workshop item 2534737016. It puts the DLL and
its ini in `Binaries\Win64\scripts` and UAL in `Binaries\Win64\dinput8.dll`
(only when no UAL is there), and lists each file it added in `<game>\WOTCCoopCampaign.install.json`; `-Uninstall`
removes only those, and keeps UAL when another program replaced it or another plugin needs it. A release without
`SHA256SUMS.txt` and `Native\` (before v0.3.0) installs the mod alone. `tests/offline/test_installer.py` runs it in
Windows PowerShell 5.1 on a fake Steam library, and `tests/offline/test_collect_logs.py` runs `collect_logs.ps1` on a
fake PC.

A release carries the build id of the source it was built from (see [Build](#build)). Two releases
built from different mod source get different ids, so their players cannot join each other; the mod
check shows both ids.

## Tests: several game copies on one PC

```powershell
uv run pytest                       # the default suite, two scenarios at once (two pairs of copies)
uv run pytest -n 0                  # the default suite, one scenario at a time
uv run pytest --tier smoke           # the smoke tier: 11 runs, for a feature branch
uv run pytest --tier integration     # the integration tier: the merged head after a batch of merges
uv run pytest --tier release --rerun # the release tier, once per release
uv run pytest --tier docs-only       # the docs-only tier: the guide shots and README clips of tiers.DOCS, when the guide or the clips change
uv run pytest -k facility           # one scenario
uv run pytest --rerun tests/test_mission.py  # run tests that already passed on this build with these steps too (COOP_RERUN=1 does the same)
uv run pytest -m long               # the long runs, an hour or more each
uv run pytest -m reference          # the single-player runs that co-op tests compare against
uv run pytest -m guide -n 0 tests/test_guide.py  # the screenshots of the player's guide (docs/guide), two copies on normal graphics
uv run pytest -m guide -n 0 tests/test_clips.py  # the README's GIFs (docs/media/*.gif); needs ffmpeg on PATH
uv run pytest -m gallery -n 2 tests/test_gallery.py::test_gallery  # the UI gallery: one image per state of the co-op screens, every group on both lab pairs (under 5 min); one group: "...::test_gallery[armory]" (modals, avenger, chat, armory, presence, debrief, shared)
uv run python tools/gallery_sheet.py <gallery folder> --out sheet.png  # the contact sheet (--before <folder>, --boxes, --group <group>, --state <state>)
uv run pytest tests/offline -n 4    # the offline checks, no game: about 30 s on a built checkout, 1 min while the lab runs games (-n 0: one test at a time, 1.5 to 4 min)
```

- Four tiers (`coopkit/tiers.py`; `--tier` replaces `-m`):
  - `smoke`: the tests that cover the mod's main paths: `test_join`, `test_joinrefused_dialog`, `test_baton_objects`, `test_edit_gate`,
    `test_mission`, `test_squad_lend`, `test_shared_turn`, `test_debrief`, `test_dropwait_rejoin`, `test_saveload` and
    `test_guest_control`. A feature branch runs the smoke tier, its own new or changed lab tests and the lab tests whose
    scenario drives a class the branch changed.
  - `integration`: the default suite without the long-content runs in `tiers.RELEASE_ONLY` (the late-game missions,
    the endings, the saved-campaign joins, `test_soak4`, the guest-clock runs) and without `tiers.NO_TIER`. The
    integrator runs it on the merged head after a batch of merges.
  - `release`: every lab test, including the guide, gallery, long and reference marks, except the docs-only runs,
    the runs covered in integration (`tiers.INTEGRATION_COVERED`), and the runs of `tiers.NO_TIER`: `test_soak40`,
    `test_soak40_solo`, `test_lategame_soak`, `test_fixture_join[soak4]`, `[soak16]`, `[soak40]`, and
    `test_lategame_size[64]`. `test_soak40` takes 95 minutes: run it by its node ID before a
    minor release. The others repeat checks of other runs; run one by its node ID when its subject changes.
  - `docs-only`: `test_clips_shared_turn`, `test_clips_mission`, `test_guide_cutscene`, `test_guide_avenger_hud`,
    `test_guide_drops` and `test_guide_follow`, for a change to the player's guide or the README's clips. The release
    tier keeps `test_guide_campaign` and `test_guide_hosting`, and `test_shared_turn` for the clip's checks. (The tier
    is not called `docs`: pytest would read that as the repo's `docs` folder to test and not know `--tier`.)
  `test_gallery_fixtures` (it makes the gallery's mission fixtures) runs in no tier and in no `-m gallery` run: add
  `--gallery-fixtures`, or name it by node id, when a fixture needs a refresh (a new fixture format).
- `COOP_STEP_PAUSE` (seconds, default 0.3) sets the pause before every step that a scenario spells `1|`; a step with any
  other delay keeps it. A step that needs a state the steps before it bring about waits for that state, not on the pause.
- The default suite leaves out three marks: `long` (`test_soak40`, the late-game runs), `reference` (a single-player
  run of what a co-op test compares against, such as `test_interrupt[solo]`) and `guide` (`tests/test_guide.py`, the
  runs that take the player's guide's screenshots on the game's Medium graphics preset; each run writes its
  labelled shots to `<run>\guide\<label>.png`; `tests/test_clips.py` films the README's GIFs with `@film` and writes
  each to `<run>\clips\<label>.gif`; its `test_clips_shared_turn` plays the scenario of `test_shared_turn` and also writes
  the guide's two shared-turn stills to `<run>\guide`). `-m <mark>` runs only that mark. Two pytest-xdist workers run the
  scenarios; a worker with no tests left takes the waiting tests of a busy one (`--dist worksteal`), so a long run
  holds up no queue of short ones.
- `gallery` (`tests/test_gallery.py`) is a fourth left-out mark: the UI gallery walks two copies through the co-op
  screens' states and writes one image and the boxes of its controls per state to `<workspace>\gallery\<branch>-<sha>`.
  The states are split into seven groups (`modals`, `avenger`, `chat`, `armory`, `presence`, `debrief`, `shared`), each a
  run of its own from the fastest fixture that reaches its screens, so a slice runs only the groups holding its states and
  the groups of one sha merge into one folder. A group waits for the event it needs (`@waitscreen`, `@waitdrawn`, `@waittag`,
  `@waitline`, `@waitsignal` between the copies) and not for a time; a fixed delay in it carries a comment saying why.
  `test_gallery_fixtures` plays the two mission saves its mission groups start from. `tests/ui_layout.py` checks the
  boxes (overlap, text in its box, contrast); `tools/gallery_sheet.py` draws the contact sheet.
- The offline checks (`tests/offline`) run before a lab run. With `-n 4` four workers share them, one test at a
  time, except that the script tests share one worker, as do the native tests (`tests/offline/conftest.py`). The
  slowest parts are the script tests (two engine runs, which wait for any SDK build of another checkout), the scans
  of the SDK's sources in `test_avenger_travel.py` and `test_listener_fields.py` (about 1 s with the files in the
  system's file cache, 20 to 30 s while the lab's games have pushed them out) and the lease waits of
  `test_lab_queue_locks.py` (about 30 s together). They lint every lab test's scenarios against
  the sources of the mod and of its lab harness: each `@` step has a harness branch (and no earlier branch takes it), each line a
  test waits for, expects or forbids is one the mod logs or a known engine line
  (`tests/offline/data/known_lines.log`), each turn counter text a test waits for (`@waitcounter`) or
  expects is one the counter can show with the test's player names (the labels, the localized counter
  lines of `CoopSharedTurn`), each copy whose fingerprint the runner compares has an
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
  without a game, from `tests/script/WOTCCoopScriptTests`, a test project compiled with the mod's and the lab harness's source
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
- The tests (`tests/`) build the mod and its lab harness once per source state and run scenarios through
  `coopkit`. A pytest session builds the mod, the lab harness and the native DLL once, at its first lab test, and copies
  them into `<workspace>\pins\<session>`; every run of the session loads that copy, so a merge, a checkout or a build in
  the checkout while the session runs changes nothing its later runs load. The pytest-xdist workers of a session share
  the one copy, and the folder goes when the session ends. The session's end lines start with `lab: pinned mod build
  <id>, lab harness <id>, native lab:<source hash>, DLL sha256 <hash>, made by process <pid> at <time>`. A test that
  passed on the same mod build stays skipped only while the lab harness's id is also the same. A failed build fails the
  first lab test with the compiler's error and stops the session. A scenario is a list of steps per copy: console
  commands and `@` commands of the test bot in the lab harness (`CoopHarness`, `CoopExperiments`, `CoopContentTests`),
  such as `@connect`, `@waitstrategy`, `@launch`, `@waitmyturn`, `@endturn`, `@useability`, `@save`. `coopkit` writes
  each copy's steps into `Mods\WOTCCoopLabHarness\Config\XComCoopHarness.ini`.
  After `@connect`, the next `@waitstrategy` or `@waittactical` waits until that host's join has come, and
  fails at once when the copy joins no host or another one (`CoopHarness.Switched`). After `@newcampaign`,
  `@waitstrategy` also waits until the debug campaign's start has made its frames (`CoopHarness.CheatStartRuns`):
  the base game makes them seconds after the Avenger's load, and a `@hostcoop` before them sent them out as the
  host's own work.
  A player's game has no bot: only lab copies install the harness. A step never runs the console's `set`
  command: after it, the game refuses to join a co-op game for the rest of its process ("Console commands
  were used which are disallowed in netplay").
- The bot logs one `CoopTest: {json}` line per event (ready, step, wait, hist, cutscene, done). A run
  checks every copy's log: it finished, no wait timed out, no desync, crash or broken version
  chain, no script warning ("Accessed None", ...) in a function of the mod or of its lab harness, every expected line, and
  equal campaign fingerprints at the end. Logs of every run
  go to `<workspace>\runs\<time>-<test>-<id>`, also when a run fails at start. Before the
  runner frees the copies, it moves the saves each copy made in the run into `<tag>-SaveData`
  in that folder, as the next run starts by deleting the copies' saves; a test reads a run's
  saves there (`coopkit.fixtures.store`). A failed test also writes `failure.txt` there: its
  error and pytest's failure text, which pytest prints only at the end of the session.
- Tests skip cutscenes. Each copy's bot (`CoopCutsceneSkip`) stops a movie as soon as it starts, as a
  player's skip key does, and skips the matinees of mission actions (the drop-ship intro, Chosen reveals,
  ADVENT troop drops) with `CANCELMATINEE`, the command the Escape key runs. A matinee that is not skippable
  jumps to its end. A story movie blocks the game until it ends (the first mission's 98 s movie, the 73 s
  loss movie); in a test it plays without that wait (`CoopCutsceneNarrativeMgr`), and the story goes on as
  after the movie. The bot also stops the movies the game lets no player skip, such as the final
  mission's end movie, which plays while the Avenger loads. A new campaign's first movie,
  `CIN_XP_PreIntro`, holds the game until its end (`XComEngine.WaitForMovie`), so the bot does not let it
  start: it runs the rest of `UIShellDifficulty.StartIntroMovie` in its place.
  Each skip logs `cutscene skipped <name> after <s> s`. `Scenario(cutscenes=True)` keeps the cutscenes, for
  a test of what a cutscene does to the run: `test_missionend` (the host's 98 s movie waits for the guest to
  reconnect, then plays on both machines at one moment; the guest skips it and waits) and `test_soak40` (a real campaign). In
  normal play nothing is skipped: only the harness file a test run writes sets `bSkipCutscenes`.
- Test copies play missions with the game's Zip Mode option on (faster unit animations, shorter action
  delays): the bot sets it on every map and logs `zip mode on`. `Scenario(normal_speed=True)` keeps the
  normal speed, for the guide's shots, the README's clips and the gallery (`PLAYER_VIEW`) and for the
  tests whose checks time animations or streams: `test_mission`, the shared-turn tests (`test_shared_turn`,
  `test_shared_link_stream`, `test_shared_alien_stream`, `test_shared_holder_drop`,
  `test_shared_threeplayers`). Only the harness file a test run writes sets `bZipMode`.
- Test copies keep the red screens: the bot closes each script-warning screen (`UIRedScreen`) before a step
  clicks or shoots, and the runner reads each red screen's text in the log (`Warning: Redscreen:`,
  `Error: Redscreen:`). A run with `Scenario(player_menu=True)` (the guide's shots, the README's clips,
  `test_player_menu`) starts as Steam starts the game, with `-review -noRedScreens`: the players' main menu,
  and a stuck visualization action ends at its time-out as on a player's machine ([Known issues](#known-issues)).
  `Scenario(red_screens=False)` turns the red screens off alone: `test_shared_show_stall_red_screens_off`
  (release tier) checks that the mod takes a stuck action's camera off the stack there, so the next look shows
  at once.
- A run stops at the first failure no later step can undo: a harness wait that timed out, a
  `DESYNC` line, a report of the heap check (below), a line that came before a hang
  every time (`coopkit.runner.HANG`: the time-out of `X2Action_PlayMatinee` or
  `X2Action_PlayNarrative`, from the engine with red screens on, or from the mod's
  `visualization action ended at its time-out:` with red screens off), or a copy whose game exited
  before its last step. The runner then stops the copies, keeps every log and frees the copies; the
  test fails with the copy's tag, the wait, the line or the report, and that copy's log. A hang line
  stops the run 8 to 10 minutes before the wait behind it would time out.
- `Scenario(desync=("B",))` lets copy B's `DESYNC` lines pass, for a test that breaks a
  guest's campaign on purpose (`@breaksync`) and expects the resync to heal it
  (`@waitresync N`, `test_resync`). `Scenario(allow_hang=True)` lets a run go on past a hang
  line, for a test of what follows one. `Scenario(allow_warnings=("Class:Function",))` lets the
  mod's script warnings of that function pass. The warnings of the mod's panels while a game
  exits pass after its last step (`coopkit.runner.EXIT_SCRIPT_WARNINGS`); the shipped game logs
  no script warning, so a lab run is the only place they show.
- A harness wait looks at its state on the tick after its step, then every 0.25 s (`@waitbanner` and `@waitwatching`
  ten times a second, the red-screen wait of `@shot` once a second), and times out after 180 s unless its step names
  seconds. `@waitprompt`, `@waitnobaton`, `@waitlinegone`, `@waitdialog`, `@waittoken` and `@chatsend` wait for 60 s:
  in every passing lab run of 1-3 December 2026 they were met within 30 s.
- Copies meet at conditions, not fixed times: `@waitloaded N` (host: the N-th time a guest
  finished loading a map), `@waitwatchers N` (host: N guests watch the mission; the turn whose
  begin splits a squad nobody owns waits for the guests on their way by itself),
  `@waitmaploaded` (this copy's co-op HUD is up on its map, so a
  guest has told its host "map loaded") and `@sendfp` / `@waitfp [seconds]` (the waiting copy
  goes on once its campaign fingerprint equals the sender's). `@waitstrategy` can be met while
  the game's loading movie still plays; a guest that leaves the Avenger soon after it, before
  its co-op HUD came, sends its host no "map loaded". `@waitguestlogs N` (host) waits for N whole
  guest logs (`CoopGuestLogLink.LogsIn`).
- A step's delay (`N|@step`, N seconds before the step) is a pause, not a wait. A step that needs a state waits for
  it with a harness wait and keeps a `1|` delay: `@waitscreen`, `@waitprompt`, `@waitgrantreq`, `@waittoast`,
  `@waitmaptop`, `@signal` / `@waitsignal` (the host's signal reaches every guest, a guest's only the host),
  `@waitsent` (this copy's campaign frames have gone out in batches the partner acknowledged, so the next frames go
  in a batch of their own). A delay of 5 s or more stays only where the delay itself is what the test checks (a
  lease limit, a time-out, two stalls in order, a kill some seconds into a turn) or where no step can see the state,
  and the step's literal carries a comment that says why, on its line or the line above: the scenario lint
  (`tests.offline.scenario_lint.pause_problems`) fails a step without one.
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
- A lab test that already passed on the same build id, with the same scenario and the same files under `coopkit/`
  and `tests/`, is skipped, and the skip reason names the run folder that passed. `--rerun` (or `COOP_RERUN=1`)
  runs it anyway. A test whose last run on this build and scenario failed prints that run's folder and runs
  again. The build id is the one the run's log names (`CoopModCheck: build`): a run whose log names none
  never makes a test skip. Every finished run is one line in `<workspace>\ledger.jsonl`; a run the lab could
  not carry out (`LAB FAILURE`) is not recorded.
- A pytest session that ran lab tests ends with one line per test, so a caller can wait for `^LAB ` alone:

  ```
  LAB PASSED|FAILED|SKIPPED <node id> <run folder, or - when the test made no run>
  ```

  A skipped test shows the run folder that passed.
- `uv run python -m coopkit.lab stats [--days N]` (default 3) reads the run folders and prints, per day: the pair-hours
  held, the pair-hours a pair stood idle while a run that could take it waited (runs of one or two copies; the
  player-menu runs of the guide and the clips count for pair 0 only), the wait for the launch lock, the runs that
  ended at a wait timeout with their lease-hours, and the repeat runs (same test, build id and steps as an earlier
  run) with their pair-hours.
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
  be hours. A lease also waits until Windows has the commit memory for its copies, 6.5 GB each
  (`COOP_COPY_COMMIT_GB`), plus 8 GB left for your own programs (`COOP_SPARE_COMMIT_GB`).
  Four copies beside other large programs once used up the machine's commit and crashed it.
  When no lab copy runs, nothing in the lab frees memory: a lease still short after a minute
  fails, and the error names the free and needed memory.

  ```powershell
  uv run python -m coopkit.lab status                             # leased pairs and runs, queue, hold
  uv run python -m coopkit.lab hold "Ann: rebuilding the copies"  # who and why
  uv run python -m coopkit.lab release                            # new leases start again
  ```

- XCOM 2 creates the mutex `UnrealEngine3_8` first; when it already exists, `XCom2.exe` exits
  with code 1 before it opens its log. The SDK's engine (`XComGame.exe`: every build and
  script test run) creates the same mutex. The lab closes the handle inside each process right
  after it starts (same user, no admin), found with `handle64.exe`: a copy in
  `coopkit.game.start`, the compiler in `tools\sdk_mutex.ps1`, the script test engine in
  `coopkit.scriptunit`. Each start holds `<workspace>\locks\mutex.lock` from the process start
  until the handle is closed (a few seconds), so the mutex exists only inside that lock. A copy
  also takes `launch.lock` (one game start at a time) and starts only once no process holds the
  mutex. A copy never waits for a build or script test run; they hold `sdk.lock` for the whole
  run and do not block a game start. A holder outside the lab's locks (a compile by hand, XCOM 2
  from Steam) delays a start up to 5 minutes. Past that, or when a copy still exits at start,
  the run ends with a `LabFailure` that names the cause: the lock, or the processes that can
  hold the mutex. pytest reports a `LabFailure` as an error (`LAB FAILURE`), not as a failed
  test: the run says nothing about the mod.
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
  writes a minidump for them into `%LOCALAPPDATA%\CrashDumps`, and `tools/minidump_info.py`
  reads it without a debugger: the fault's module and offset, GWorld, the D3D11 texture request
  behind a failed texture creation, and the cause when it is a known one: the race of a map
  change that leaves a running Avenger (`CoopDeparture`), or the engine's texture array race, a
  base-game crash that needs a texture LOD bias above 0, as the lab copies' low graphics set
  (`TextureLODBias=2`). When a copy's game exits with an access violation (exit code `0xC0000005`), the
  runner copies its dump into the run's folder as `<tag>-XCom2.exe.<pid>.dmp`, prints the
  fault, and lists it in the run's information lines (`RunResult.crashes`).
- Every lab run loads the lab's build of the native DLL into every game process (the heap check):
  `tools/native` with its `lab` feature, which each pytest session builds once with cargo (its pin, above), so lab runs
  need the Rust toolchain.
  The mod refuses to host or join without the DLL, so every copy runs it; `Native-<tag>.log` in the run's folder
  is its log. In a copy with Ultimate ASI Loader (`tools\setup_lab.ps1 -NativeLoader`) the game loads it at its
  start from `Binaries\Win64\scripts`, as a player's game does; otherwise the runner loads it into the game once it
  runs. The heap check watches the game's allocator (tbbmalloc). At the first block freed twice it logs the native
  stack to `<run>\heap\<tag>\<pid>.log` and ends the game with exit code `E0C0DF01`, before the
  allocator gets the second free; the runner stops the run, and the test fails with the report.
  `RunResult.heap` holds the logs. One double free is the engine's own: at every exit after a
  network connection, `UObject::StaticExit` destroys each event manager that shares the class
  default's critical section, and each frees it. The hook logs it as `engine exit double free`
  and lets the exit go on; `RunResult.notes()` counts it, and it fails no test. Any other stack
  still ends the game. `Scenario(heap_check=False)` runs the game's allocator as it
  ships, without the check: `test_soak40` and `test_soak40_solo` do. `test_soak4` also checks
  that the detector loaded in both copies.
- With Ultimate ASI Loader in a copy, a start of the DLL keeps the copy's last game when it took part in co-op, in that
  copy's own `XComGame\CoopLogs` (each copy runs with `-nohomedir`; [Native layer](#native-layer)). A run's first
  start begins with no `Launch.log` (`game.prepare`), so it keeps nothing. A `restart` or `rejoin` leaves the last
  game's `Launch.log` where it is for the next start's DLL (`game.keep_last_log`); `game.read_log` reads nothing from
  it until the new game's log, which starts with another open time, replaces it. The runner removes `start.txt` before
  each start, so a kept folder of the lab has none. The runner copies each folder of a game of the run into
  `CoopLogs-<tag>\<yyyymmdd-hhmmss>` in the run's folder (`game.kept_games`); `test_kept_logs` checks them.
- `COOP_NATIVE=player` in the runner's environment loads the DLL players get instead (no `lab` feature, the same
  cargo build as `tools\build_native.ps1` and the release zip), for a check of what ships: run the smoke tier that
  way before a release. That build has no heap check and no net probe, so the runner turns both off, and a scenario
  with `lost_handshake` refuses to run. The ledger keeps passes of the two builds apart.
- On request the lab's DLL also logs the link (the net probe, `tools/native/src/lab/net.rs`), to
  `<run>\heap\<tag>\<pid>.net`. A normal run does not: its DLL patches only the allocator. `COOP_NET_PROBE=1` in the
  runner's environment turns the probe on for every copy of every run of that session (add `--rerun`: the ledger skips
  a test that passed on the same build); use it to capture a link that stops one way (run
  20261207-225505-test_shared_grenade-prpciwxd: the host stopped reading the guest's commands while the guest still
  heard it; cause unknown). `Scenario(net_probe=True)` turns it on for one test, and a copy with a packet simulation
  or `lost_handshake` has it anyway. Every test in `tests/test_shared.py` has it (its `net_probe` fixture), so a
  shared turn that loses its link one way names the side that lost it. The probe logs the state of each XCom channel
  (the channel of every remote command and history piece) once a second while it waits on something, and every 10 s
  otherwise: reliable bunches out and unacked, the channel's own queue, bunches received ahead of a missing one,
  the connection's packet numbers, the
  round trip the engine measures (`rtt`, ms), and the history pieces the network manager holds in and out. A `link`
  line names the packet simulation the connection applies. A `packet cut` line names a packet the engine stopped
  reading early. At 24 bits read, the packet's 3-byte connection key was not the one this side expects, and the engine
  dropped it unread; `st=1` means the connection was marked closed, and the engine reads no more of the other side's
  data. Four lines name data the engine loses for good: `marked closed` (the channel's queue overflowed, or the server
  read a bunch that failed critically: the connection reads nothing more, and the host closes it on its next tick),
  `bunch read error` (with the bunch's first bytes), `data removed` (the receiver dropped a history piece out of order,
  with the piece and the one before it) and `tickout drop` (the sender removed a piece it did not send). A `closed`
  line is a close the engine made, which the other side hears of (a map change).
  `Scenario(packet_sim={tag: PacketSim(...)})` gives a copy the engine's own packet simulation (`PktLoss`, `PktLag`,
  `PktLagVariance`, `PktOrder`, `PktDup` on its command line), and
  `COOP_PACKET_SIM=lag=60,lag_variance=40,loss=1` in the runner's environment gives it to each copy of every run that
  sets none (add `--rerun`), to run any scenario over such a link (`test_shared_link`). `Scenario(lost_handshake=(tag,))`
  makes a copy lose the packet with its first answer to a guest's hello, after which the engine's handshake never ends
  (`test_join_lost_handshake`).
- `COOP_DIAG_DUMPS=<folder>` attaches ProcDump (`COOP_PROCDUMP`, default
  `<workspace>\..\tools\sysinternals\procdump\procdump64.exe`) to each copy. It writes a full dump
  (about 6 GB) at the first access violation, and with the heap check at its first report. The host
  also raises an unhandled thread-naming exception (406D1388), which ProcDump dumps too and which can
  use up its two dumps. `tools/mdmem.py` reads memory from a full dump.

Last results: see the Co-op Anything write-up (`games/xcom-2/README.md`).
