//---------------------------------------------------------------------------------------
//  FILE:    CoopTurnCounter.uc
//  PURPOSE: Whose turn it is, kept on screen in a mission: the second counter of the game's mission HUD
//           (UISpecialMissionHUD.m_kTurnCounter2, right under the mission timer; the game never uses it). The box
//           of CoopTurnBannerPanel goes after a few seconds; this counter stays for the whole turn.
//             label  "YOUR TURN", "ANN'S TURN" or "SHARED TURN" (CoopTurnBanner.TurnText)
//             line   in a turn of one player: "Bob watches" under YOUR TURN (nothing while the only other player loads
//                    or has dropped: the wait box says it), "You watch" under another's turn;
//                    in a shared turn the token's state: "to finish", "Bob acts", "You act", "Bob acts, you're next"
//                    (CoopSharedTurn.CounterLine)
//             dial   only in a running shared turn: the players the turn still waits for (CoopSharedTurn.StillToFinish).
//                    In a turn of one player no number counts down: the dial shows none ("-" in the log) and its ring
//                    is hidden (ShowRing)
//           The counter hides in the enemy turns, and while the game's own bar of the enemies is up (a guest replays the
//           aliens' turn after the host began the next one). It is the one place of the shared turn's state: the wait
//           box of CoopStatusLine says only what the machine waits for, and docks under this counter (BottomY).
//           CoopTurnBanner.Show and CoopHUDScreen's timer call Apply. The widget takes no call before its
//           Flash side runs (bIsInited): Apply waits, and the timer applies the state once it does.
//           A plain Object; the state lives in CoopTurnBanner.
//---------------------------------------------------------------------------------------
class CoopTurnCounter extends Object config(CoopCampaign);

const SHARED_IDLE_LINE = "XCOM turn";
const START_Y = 75;              // UI y where the mission HUD's counters start (UISpecialMissionHUD)
const COUNTER1_Y = 75;           // the timer counter's and the turn counter's top and height when Flash gives no y
const COUNTER1_H = 100;
const COUNTER2_Y = 185;
const COUNTER2_H = 90;
const WATCH_NAMES_MAX = 2;       // more watchers than this are counted, not named

var config string LastLogged;    // config only so the default may be written

// A name in the counter's text: its markup characters out, since the game's setters pass the text on as it is and
// Flash may read it as HTML.
static function string Clean(string Text)
{
	return Repl(Repl(Repl(Text, "<", ""), ">", ""), "&", "");
}

// The player watches this machine's turn: connected and not awaited by a wait. One who loads the mission, has dropped or
// is awaited is not named, since the wait box says it (CoopDropWait).
static function bool Watches(int Slot)
{
	return class'CoopRoster'.static.StateOf(Slot) == class'CoopRoster'.const.PS_CONNECTED && !class'CoopDropWait'.static.IsAwaited(Slot);
}

// The short names of the players in the session but this machine's own.
static function array<string> Others()
{
	local array<string> Names;
	local int Slot, Me;

	Me = class'CoopRole'.static.LocalSlot();
	for (Slot = 0; Slot < class'CoopRoster'.const.MAX_PLAYERS; Slot++)
	{
		if (Slot != Me && Watches(Slot))
		{
			Names.AddItem(Clean(class'CoopRoster'.static.ShortName(Slot)));
		}
	}
	return Names;
}

// The line under the label for the turn of Slot; bShared: a shared XCom turn runs.
static function string LineText(int Slot, bool bShared)
{
	local array<string> Names;
	local string Joined;
	local int i;

	if (bShared)
	{
		return class'CoopSharedTurn'.default.bTurnActive
			? Clean(class'CoopSharedTurn'.static.CounterLine(class'CoopRole'.static.LocalSlot())) : SHARED_IDLE_LINE;
	}
	if (Slot != class'CoopRole'.static.LocalSlot())
	{
		return "You watch";
	}
	Names = Others();
	if (Names.Length == 0)
	{
		return " ";
	}
	if (Names.Length > WATCH_NAMES_MAX)
	{
		return Names.Length @ "players watch";
	}
	for (i = 0; i < Names.Length; i++)
	{
		Joined $= (i > 0 ? ", " : "") $ Names[i];
	}
	return Joined @ (Names.Length == 1 ? "watches" : "watch");
}

// The dial's text: the players still to finish in a running shared turn, else "" (no dial).
static function string Dial(bool bShared)
{
	if (bShared && class'CoopSharedTurn'.default.bTurnActive)
	{
		return string(class'CoopSharedTurn'.static.StillToFinish());
	}
	return "";
}

// The counter's three texts as the shot's log line shows them; "-" for no dial.
static function string Describe(string Label, string Line, string DialText)
{
	return Label $ " / " $ Line $ " / " $ (DialText == "" ? "-" : DialText);
}

// The counter's texts as last applied ("label / line / dial"), "" while the counter is down: the test bot's @waitcounter
// reads it, since the shared turn's state is on the counter and no longer in the wait box.
static function string Shown()
{
	return Wanted() ? default.LastLogged : "";
}

// Another player's turn on the counter, "ANN'S TURN (player 0)", else "": the test bot's @waitbanner reads it, since
// the box of another player's turn no longer stays up.
static function string OtherTurn()
{
	local int Slot;

	Slot = class'CoopTurnBanner'.default.ShownSlot;
	if (!Wanted() || Slot == class'CoopRole'.static.LocalSlot() || class'CoopTactical'.static.SharedTurns())
	{
		return "";
	}
	return class'CoopTurnBanner'.static.TurnText(Slot) @ "(player" @ Slot $ ")";
}

// A turn banner of this map's XCom turn is the latest one.
static function bool Wanted()
{
	return class'CoopRole'.static.CoopActive() && class'CoopSession'.static.InTactical() && class'CoopTurnBanner'.default.ShownSlot >= 0
		&& class'CoopTurnBanner'.default.ShownMap == class'WorldInfo'.static.GetWorldInfo().GetMapName();
}

// The game's second counter, once its Flash side runs; none before.
static function UISpecialMissionHUD_TurnCounter Widget()
{
	local XComPresentationLayer Pres;
	local UISpecialMissionHUD Special;

	Pres = XComPresentationLayer(class'CoopAvengerFeed'.static.LocalPres());
	Special = Pres != none ? Pres.GetSpecialMissionHUD() : none;
	if (Special == none || Special.m_kTurnCounter2 == none || !Special.m_kTurnCounter2.bIsInited)
	{
		return none;
	}
	return Special.m_kTurnCounter2;
}

// The Flash y of Part's clip in UI units: the clips' _y along its path, since the game moves the counters' container
// under the comm link's portrait. Fallback when Flash gives none.
static function int ClipTop(UIPanel Part, int Fallback)
{
	local array<string> Names;
	local string Prefix;
	local float Y;
	local int i;

	Names = SplitString(string(Part.MCPath), ".", true);
	for (i = 0; i < Names.Length; i++)
	{
		if (i == 0)
		{
			Prefix = Names[0];
		}
		else
		{
			Prefix = Prefix $ "." $ Names[i];
		}
		Y += Part.Movie.GetVariableNumber(Prefix $ "._y");
	}
	return (Y > 0 && Y < 600) ? int(Y) : Fallback;
}

// The bottom of one of the mission HUD's counters, 0 while it is hidden.
static function int PartBottom(UISpecialMissionHUD_TurnCounter Part, int Fallback, int Height)
{
	if (Part == none || !Part.bIsInited || !Part.bIsVisible)
	{
		return 0;
	}
	return ClipTop(Part, Fallback) + Height;
}

// The UI y under the counters that show (the mission timer's and this turn counter), where the wait box docks in a
// mission; START_Y while none shows. Read at each refresh: the comm link moves the counters down, and the turn counter
// sits higher while no mission timer runs.
static function int BottomY(Actor AnyActor)
{
	local XComPresentationLayer Pres;
	local UISpecialMissionHUD Special;

	Pres = XComPresentationLayer(class'CoopAvengerFeed'.static.LocalPres());
	Special = Pres != none ? Pres.GetSpecialMissionHUD() : none;
	if (Special == none)
	{
		return START_Y;
	}
	return Max(START_Y, Max(PartBottom(Special.m_kGenericTurnCounter, COUNTER1_Y, COUNTER1_H),
		PartBottom(Special.m_kTurnCounter2, COUNTER2_Y, COUNTER2_H)));
}

// The dial's ring (the three rings and the shadow of the counter's Flash clip, as CoopHarness's @flashprobe found them)
// is drawn only around a number; set after each text, for the widget's own animations may show it again.
static function ShowRing(UISpecialMissionHUD_TurnCounter Counter, bool bShow)
{
	local string Path;

	Path = string(Counter.MCPath);
	Counter.Movie.SetVariableBool(Path $ ".outerRing._visible", bShow);
	Counter.Movie.SetVariableBool(Path $ ".middleRing._visible", bShow);
	Counter.Movie.SetVariableBool(Path $ ".innerRing._visible", bShow);
	Counter.Movie.SetVariableBool(Path $ ".shadow._visible", bShow);
}

// Puts this machine's turn on the counter, or takes the counter down in an enemy turn: the banner of the turn says so
// (Wanted), and so does the game's own bar of the enemies, which a guest's replay of the aliens' turn can raise after the
// banner of the next turn came (CoopTurnBanner.EnemyBarUp). The text is forgotten while the counter is down, so it logs
// again and the dial is set by force when it comes back.
static function Apply()
{
	local UISpecialMissionHUD_TurnCounter Counter;
	local int Slot;
	local string Label, Line, DialText, Text;
	local bool bShared;

	Counter = Widget();
	if (Counter == none)
	{
		return;
	}
	if (!Wanted() || class'CoopTurnBanner'.static.EnemyBarUp())
	{
		Counter.Hide();
		default.LastLogged = "";
		return;
	}
	Slot = class'CoopTurnBanner'.default.ShownSlot;
	bShared = class'CoopTactical'.static.SharedTurns();
	Label = Clean(class'CoopTurnBanner'.static.TurnText(Slot));
	Line = LineText(Slot, bShared);
	DialText = Dial(bShared);
	Text = Describe(Label, Line, DialText);
	Counter.SetUIState((bShared || Slot == class'CoopRole'.static.LocalSlot()) ? eUIState_Good : eUIState_Normal);
	Counter.SetLabel(Label);
	Counter.SetSubLabel(Line);
	// a dial that starts empty is set by force: the widget skips a text equal to the one it holds (SetCounter)
	Counter.SetCounter(DialText, Text != default.LastLogged);
	ShowRing(Counter, DialText != "");
	Counter.Show();
	if (Text != default.LastLogged)
	{
		default.LastLogged = Text;
		`log("turn counter:" @ default.LastLogged,, 'CoopBanner');
	}
}
