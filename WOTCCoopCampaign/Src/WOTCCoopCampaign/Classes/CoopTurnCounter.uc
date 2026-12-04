//---------------------------------------------------------------------------------------
//  FILE:    CoopTurnCounter.uc
//  PURPOSE: Whose turn it is, kept on screen in a mission: the second counter of the game's mission HUD
//           (UISpecialMissionHUD.m_kTurnCounter2, right under the mission timer; the game never uses it). The box
//           of CoopTurnBannerPanel goes after a few seconds; this counter stays for the whole turn.
//             label  "YOUR TURN", "ANN'S TURN" or "SHARED TURN" (CoopTurnBanner.TurnText)
//             line   in a turn of one player: "Bob watches" under YOUR TURN, "You watch" under another's turn;
//                    in a shared turn: "to finish"
//             dial   in a shared turn, the players the turn still waits for (CoopSharedTurn.Waited); else the XCom turn number
//           The counter hides in the enemy turns. The shared turn's own status line (who acts, who is ready,
//           CoopSharedTurn.StatusText) stays in the wait box of CoopStatusLine and is not drawn here.
//           CoopTurnBanner.Show and CoopHUDScreen's timer call Apply. The widget takes no call before its
//           Flash side runs (bIsInited): Apply waits, and the timer applies the state once it does.
//           A plain Object; the state lives in CoopTurnBanner.
//---------------------------------------------------------------------------------------
class CoopTurnCounter extends Object config(CoopCampaign);

const SHARED_LINE = "to finish";
const SHARED_IDLE_LINE = "XCOM turn";
const WATCH_NAMES_MAX = 2;       // more watchers than this are counted, not named

var config string LastLogged;    // config only so the default may be written

// A name in the counter's text: its markup characters out, since the game's setters pass the text on as it is and
// Flash may read it as HTML.
static function string Clean(string Text)
{
	return Repl(Repl(Repl(Text, "<", ""), ">", ""), "&", "");
}

// The player is in the session: connected, or loading the mission or on the way back, who are watching all the same.
static function bool Present(int Slot)
{
	local int Mode;

	Mode = class'CoopRoster'.static.StateOf(Slot);
	return Mode == class'CoopRoster'.const.PS_CONNECTED || Mode == class'CoopRoster'.const.PS_LOADING
		|| Mode == class'CoopRoster'.const.PS_RECONNECTING;
}

// The short names of the players in the session but this machine's own.
static function array<string> Others()
{
	local array<string> Names;
	local int Slot, Me;

	Me = class'CoopRole'.static.LocalSlot();
	for (Slot = 0; Slot < class'CoopRoster'.const.MAX_PLAYERS; Slot++)
	{
		if (Slot != Me && Present(Slot))
		{
			Names.AddItem(Clean(class'CoopRoster'.static.ShortName(Slot)));
		}
	}
	return Names;
}

// The XCom player's turn count: the turn the XCom side is in (a shared turn has one XCom group; otherwise every
// player's group begins in the same turn).
static function int XComTurn()
{
	local XComGameState_Player Player;
	local int Turn;

	foreach `XCOMHISTORY.IterateByClassType(class'XComGameState_Player', Player)
	{
		if (Player.TeamFlag == eTeam_XCom)
		{
			Turn = Max(Turn, Player.PlayerTurnCount);
		}
	}
	return Turn;
}

// The line under the label for the turn of Slot; bShared: a shared XCom turn runs.
static function string LineText(int Slot, bool bShared)
{
	local array<string> Names;
	local string Joined;
	local int i;

	if (bShared)
	{
		return class'CoopSharedTurn'.default.bTurnActive ? SHARED_LINE : SHARED_IDLE_LINE;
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

// The dial: the players still to finish in a running shared turn, else the XCom turn.
static function int Dial(bool bShared)
{
	return (bShared && class'CoopSharedTurn'.default.bTurnActive) ? class'CoopSharedTurn'.static.StillToFinish() : XComTurn();
}

// The counter's three texts as the shot's log line shows them.
static function string Describe(string Label, string Line, int Dial)
{
	return Label $ " / " $ Line $ " / " $ Dial;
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

// The UI y under the counter, where the wait box goes in a mission. For now the fixed wait box top.
static function int BottomY(Actor AnyActor)
{
	return class'CoopWaitPanel'.const.STATUS_Y;
}

// Puts this machine's turn on the counter, or takes the counter down in an enemy turn.
static function Apply()
{
	local UISpecialMissionHUD_TurnCounter Counter;
	local int Slot, DialValue;
	local string Label, Line;
	local bool bShared;

	Counter = Widget();
	if (Counter == none)
	{
		return;
	}
	if (!Wanted())
	{
		Counter.Hide();
		return;
	}
	Slot = class'CoopTurnBanner'.default.ShownSlot;
	bShared = class'CoopTactical'.static.SharedTurns();
	Label = Clean(class'CoopTurnBanner'.static.TurnText(Slot));
	Line = LineText(Slot, bShared);
	DialValue = Dial(bShared);
	Counter.SetUIState((bShared || Slot == class'CoopRole'.static.LocalSlot()) ? eUIState_Good : eUIState_Normal);
	Counter.SetLabel(Label);
	Counter.SetSubLabel(Line);
	Counter.SetCounter(string(DialValue));
	Counter.Show();
	if (Describe(Label, Line, DialValue) != default.LastLogged)
	{
		default.LastLogged = Describe(Label, Line, DialValue);
		`log("turn counter:" @ default.LastLogged,, 'CoopBanner');
	}
}
