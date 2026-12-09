# Co-op playtest: session script

Two players on two PCs over Steam: the **host** and the **friend**. One session takes 60 to 90 minutes. Each step
lists what to do, what you should see, and a time box. When a step runs past its time box, note what you saw and go
on to the next step.

## Before the session (10 min)

1. Both players install the same release candidate: unzip `WOTCCoopCampaign-<version>.zip` and double-click
   `install.cmd`. The installer says what it installed, or why it stopped. A player with the Alien Hunters DLC
   may get a warning that its Community Highlander is missing: subscribe to
   [[WOTC] Alien Hunters Community Highlander](https://steamcommunity.com/sharedfiles/filedetails/?id=2534737016)
   and tick it in the launcher, or note the warning and go on. The main menu repeats it once per game start.
2. Both open PowerShell in the unzipped folder and run:

   ```powershell
   powershell -NoProfile -ExecutionPolicy Bypass -File collect_logs.ps1 -Check
   ```

   Compare the output over chat. Both players need the same **Mod build id** and the same **Steam build**
   (8270065), a **Highlander** line that is not MISSING, and no **WARNING** line. **ActiveMods** lists
   `DLC2CommunityHighlander` for both players or for neither: otherwise the host refuses the join with "MODS DO
   NOT MATCH".
3. Both turn on the Steam overlay (Steam, **Settings**, **In Game**).
4. Both keep a clock with seconds in view, such as a phone, and a text file or paper for the marks.

## Marks

At the start of every step, both players write the step number and the time to the second, for example
`3 20:41:05`. Also write a mark, with a few words, whenever something looks wrong: `4 20:58:12 friend's soldier
froze`. The two games' logs each count time from their own start, so these marks are what lines them up.

## Steps

| # | Who | Do | Expected result | Time box |
|---|---|---|---|---|
| 1 | Host | Load a campaign on the Avenger. Escape, **Co-op**, **HOST CO-OP**, then **Invite a Steam friend**. | The friend gets the invite in Steam. | 5 min |
| 1 | Friend | With XCOM 2 on the main menu, accept the invite from the Steam overlay (Shift+Tab). | The game joins by itself. The host's notice says the friend joined; the co-op tag reads "Co-op (2)". | |
| 2 | Friend | Click **ASK FOR COMMAND** in the co-op panel. | The host gets "Hand over command?". | 5 min |
| 2 | Host | Click **Hand over command**. Then the host takes command back with **TAKE COMMAND**. Repeat once more. | The co-op tag names the player with command each time, on both screens. | |
| 3 | Host | Start a research project, open the Armory and change a soldier's gear, then open Squad Select and give one soldier to the friend. | The friend's game shows each change within a few seconds. | 10 min |
| 3 | Friend | In Squad Select (the **SQUAD** panel's **Open Squad Select**), change the loadout of one of your soldiers. | The host's Squad Select shows the change. | |
| 4 | Host | Launch a mission with at least one soldier for each player. | The friend sees the drop-ship briefing and loads the map by themselves. | 25 min |
| 4 | Both | Play the mission to its end in shared turns. Each player moves their own soldiers and presses End Turn. | The turn counter shows who acts; the aliens move after both pressed End Turn. | |
| 5 | Both | Click through the mission's end. | Both return to the Avenger. The friend sees the mission summary. | 5 min |
| 6 | Host | Save on the Avenger and name the save `Playtest 6`. Load that save. | After the load the friend rejoins by themselves and lands on the Avenger. | 5 min |
| 7 | Friend | Escape, **Quit to Desktop**. | The host's game notices the drop; the host writes a mark when the notice shows. | 10 min |
| 7 | Friend | Start the game again and accept a new invite from the host (**INVITE A STEAM FRIEND** in the co-op screen). | The friend is back on the Avenger with their soldiers. | |
| 8 | Host | Escape, **Exit to Main Menu**. Load `Playtest 6` from the main menu, host again and invite the friend. | While the host is away the friend sees that the host left. The friend joins the new session, by itself or from the invite, and lands on the Avenger. | 10 min |

If a game crashes, write a mark, start it again and carry on from the next step. Do not try a failed step again.

## After the session (5 min)

1. Both close XCOM 2.
2. Both run, in the unzipped folder:

   ```powershell
   powershell -NoProfile -ExecutionPolicy Bypass -File collect_logs.ps1 -Marks "1 20:31:05; 4 20:58:12 friend's soldier froze"
   ```

   with your own marks in `-Marks`, split by `;`, or without `-Marks` and send your marks beside the zip. It writes
   `WOTCCoop-logs-<date>-<time>.zip` on your Desktop, with the logs of your last 10 co-op games (`CoopLogs`; on the
   host each friend's log too), the game's logs since its last start, crash dumps of the last 24 hours, the mod's
   settings files and the `Playtest` saves.
3. Send the zip to the person who runs the playtest. It holds no passwords; it does hold your Windows version, your
   graphics card, the mods you have on, and the names of the PC and the saves.
