//---------------------------------------------------------------------------------------
//  FILE:    CoopDebriefScreen.uc
//  PURPOSE: The mission summary on a guest's Avenger after a mission (CoopDebrief has the data), in the game's framed
//           panel with a panel header (CoopPanelStyle): the mission's name and result, one row per soldier of the squad
//           (every other row shaded) (name, class and missions in grey; its player in the player's colour; the mission's
//           kills, "-" when the host's count lacks the soldier; status with the days to heal; promotion), the rewards, and
//           a line that says whether the host is still in its own mission summary (a short gap under the rewards, and the
//           box ends a short gap under Close). The promotion column shows only when a
//           soldier was promoted, and the panel is as wide as the columns it shows.
//           Close, Escape, Enter, right-click and the pad's A and B close it; the status line then carries the wait
//           (CoopDebrief.StatusLine). Pushed on the screen stack by CoopDebrief.Tick.
//---------------------------------------------------------------------------------------
class CoopDebriefScreen extends UIScreen;

const FULL_W = 1500;         // with the promotion column
const SHORT_W = 1260;        // without it: the status column's end and the inset
const HEAD_H = 176;          // header, mission line and column heads
const ROWS_H = 432;          // the rows' space at most: 6 rows of 72 px, more rows get less
const ROW_H = 72;
const REWARDS_Y = 20;        // the rewards' top under the rule
const REWARDS_H = 54;        // the heading and one line of them
const REWARD_LINE_H = 26;    // each more line (the good and the bad news)
const WAIT_GAP = 24;         // the wait line and Close stand this far under the rewards
const BUTTON_RISE = 4;       // Close's top is above the wait line's top by this much
const BUTTON_H = 30;
const BOX_GAP = 26;          // the box ends this far under Close
const CLOSE_W = 180;
const COL_SOLDIER = 40;
const COL_PLAYER = 600;
const COL_KILLS = 820;
const COL_STATUS = 960;
const COL_PROMOTION = 1230;

var int BoxX, BoxW, BoxY, RowH;
var UIText Footer;
var string FooterShown;

simulated function InitScreen(XComPlayerController InitController, UIMovie InitMovie, optional name InitName)
{
	local UIPanel Fill;
	local UIButton CloseButton;
	local int i, Y, BoxH;

	super.InitScreen(InitController, InitMovie, InitName);
	BoxW = HasPromotion() ? FULL_W : SHORT_W;
	BoxX = (class'UIMovie'.default.UI_RES_X - BoxW) / 2;
	RowH = Min(ROW_H, ROWS_H / Max(1, class'CoopDebrief'.default.Soldiers.Length));
	BoxH = HEAD_H + RowH * class'CoopDebrief'.default.Soldiers.Length + WaitY() + BUTTON_H - BUTTON_RISE + BOX_GAP;
	BoxY = (class'UIMovie'.default.UI_RES_Y - BoxH) / 2;

	Fill = Spawn(class'UIPanel', self).InitPanel('CoopDebriefFill', class'UIUtilities_Controls'.const.MC_GenericPixel);
	Fill.SetPosition(0, 0);
	Fill.SetSize(class'UIMovie'.default.UI_RES_X, class'UIMovie'.default.UI_RES_Y);
	Fill.SetColor("000000");
	Fill.SetAlpha(70);
	class'CoopPanelStyle'.static.Frame(self, 'CoopDebriefBox', BoxX, BoxY, BoxW, BoxH);
	class'CoopPanelStyle'.static.Header(self, 'CoopDebriefTitle', "MISSION SUMMARY", "", BoxX + COL_SOLDIER, BoxY + 16, BoxW - 2 * COL_SOLDIER);
	AddText('CoopDebriefMission', COL_SOLDIER, 92, BoxW - 2 * COL_SOLDIER, Font(MissionLine(), 24, "FFFFFF", true));
	Y = 134;
	AddText('CoopDebriefHeadSoldier', COL_SOLDIER, Y, 520, Head("SOLDIER"));
	AddText('CoopDebriefHeadPlayer', COL_PLAYER, Y, 200, Head("PLAYER"));
	AddText('CoopDebriefHeadKills', COL_KILLS, Y, 120, Head("KILLS"));
	AddText('CoopDebriefHeadStatus', COL_STATUS, Y, 250, Head("STATUS"));
	if (HasPromotion())
	{
		AddText('CoopDebriefHeadPromotion', COL_PROMOTION, Y, 240, Head("PROMOTION"));
	}
	AddRule('CoopDebriefRuleTop', HEAD_H - 6);
	for (i = 0; i < class'CoopDebrief'.default.Soldiers.Length; i++)
	{
		AddRow(i, HEAD_H + i * RowH);
	}
	Y = HEAD_H + RowH * class'CoopDebrief'.default.Soldiers.Length;
	AddRule('CoopDebriefRuleBottom', Y + 4);
	AddText('CoopDebriefRewards', COL_SOLDIER, Y + REWARDS_Y, BoxW - 2 * COL_SOLDIER, RewardsText());
	Footer = AddText('CoopDebriefWait', COL_SOLDIER, Y + WaitY(), BoxW - CLOSE_W - 3 * COL_SOLDIER, "");

	CloseButton = Spawn(class'UIButton', self);
	CloseButton.SetResizeToText(false);
	CloseButton.InitButton('CoopDebriefClose', "Close", OnCloseClicked);
	CloseButton.SetWidth(CLOSE_W);
	CloseButton.SetPosition(BoxX + BoxW - CLOSE_W - COL_SOLDIER, BoxY + Y + WaitY() - BUTTON_RISE);

	Refresh();
	SetTimer(0.5f, true, nameof(Refresh));
	`log("debrief: summary up with" @ class'CoopDebrief'.default.Soldiers.Length @ "soldiers",, 'CoopDebrief');
}

// The wait line's top under the rule: a short gap under the rewards, which take a line more for the good and for the bad news.
static function int WaitY()
{
	local int Lines;

	Lines = (class'CoopDebrief'.default.GoodNews.Length > 0 ? 1 : 0) + (class'CoopDebrief'.default.BadNews.Length > 0 ? 1 : 0);
	return REWARDS_Y + REWARDS_H + Lines * REWARD_LINE_H + WAIT_GAP;
}

simulated function UIText AddText(name TextName, int X, int Y, int W, string Html)
{
	local UIText T;

	T = Spawn(class'UIText', self).InitText(TextName);
	T.SetPosition(BoxX + X, BoxY + Y);
	T.SetWidth(W);
	T.SetHTMLText(Html);
	return T;
}

// A thin line across the box
simulated function AddRule(name RuleName, int Y)
{
	local UIPanel Rule;

	Rule = Spawn(class'UIPanel', self).InitPanel(RuleName, class'UIUtilities_Controls'.const.MC_GenericPixel);
	Rule.SetPosition(BoxX + COL_SOLDIER, BoxY + Y);
	Rule.SetSize(BoxW - 2 * COL_SOLDIER, 2);
	Rule.SetColor("9ACBCB");
	Rule.SetAlpha(30);
}

// Soldier I's row at Y: a bar in its player's colour, then the cells
simulated function AddRow(int I, int Y)
{
	local CoopDebrief.CoopDebriefSoldier S;
	local UIPanel Bar;
	local string Color;

	S = class'CoopDebrief'.default.Soldiers[I];
	Color = class'CoopUnitFlag'.static.OwnerColor(S.Owner);
	if (I % 2 == 0)
	{
		class'CoopPanelStyle'.static.ShadeRow(self, name("CoopDebriefShade" $ I), BoxX + COL_SOLDIER - 24, BoxY + Y,
			BoxW - 2 * COL_SOLDIER + 48, RowH);
	}
	Bar = Spawn(class'UIPanel', self).InitPanel(name("CoopDebriefBar" $ I), class'UIUtilities_Controls'.const.MC_GenericPixel);
	Bar.SetPosition(BoxX + COL_SOLDIER - 16, BoxY + Y + 8);
	Bar.SetSize(5, RowH - 16);
	Bar.SetColor(Color);
	AddText(name("CoopDebriefSoldier" $ I), COL_SOLDIER, Y + 6, 540, Font(Escape(S.Name), 22, "FFFFFF", true)
		$ (RowH >= 56 ? "<br/>" $ Font(Escape(DetailText(S)), 16, "9A9A9A", false) : ""));
	AddText(name("CoopDebriefPlayer" $ I), COL_PLAYER, Y + 8, 200,
		Font(Escape(class'CoopRoster'.static.ShortName(S.Owner)), 20, Color, true));
	AddText(name("CoopDebriefKills" $ I), COL_KILLS, Y + 8, 120, Font(KillsText(S), 22,
		S.MissionKills > 0 ? "FFFFFF" : "9A9A9A", true));
	AddText(name("CoopDebriefStatus" $ I), COL_STATUS, Y + 8, 260, Font(Escape(S.Status), 20, StatusColor(S), true)
		$ (S.Days > 0 ? Font("  " $ S.Days @ class'UIUtilities_Text'.static.GetDaysString(S.Days), 18, "BFBFBF", false) : ""));
	if (HasPromotion())
	{
		AddText(name("CoopDebriefPromotion" $ I), COL_PROMOTION, Y + 8, 240,
			Font(Escape(S.Promotion), 20, class'UIUtilities_Colors'.const.PERK_HTML_COLOR, true));
	}
}

// The grey line under a soldier's name: the class and the missions, "Rookie, 1 mission" (the kills have their column).
static function string DetailText(CoopDebrief.CoopDebriefSoldier S)
{
	return S.ClassName $ (S.ClassName == "" ? "" : ", ") $ S.Missions @ (S.Missions == 1 ? "mission" : "missions");
}

// Whether a soldier of the squad was promoted: only then the summary has the promotion column.
static function bool HasPromotion()
{
	local CoopDebrief.CoopDebriefSoldier S;

	foreach class'CoopDebrief'.default.Soldiers(S)
	{
		if (S.Promotion != "")
		{
			return true;
		}
	}
	return false;
}

// The kills cell: the kills in the mission, "-" when they are not known (never the career kills)
static function string KillsText(CoopDebrief.CoopDebriefSoldier S)
{
	return S.MissionKills < 0 ? "-" : string(S.MissionKills);
}

static function string StatusColor(CoopDebrief.CoopDebriefSoldier S)
{
	if (S.Status == class'UIAfterAction_ListItem'.default.m_strActive)
	{
		return class'UIUtilities_Colors'.const.GOOD_HTML_COLOR;
	}
	if (S.Status == class'UIAfterAction_ListItem'.default.m_strKIA || S.Status == class'UIAfterAction_ListItem'.default.m_strMIA)
	{
		return class'UIUtilities_Colors'.const.BAD_HTML_COLOR;
	}
	return class'UIUtilities_Colors'.const.WARNING_HTML_COLOR;
}

// "Operation Iron Wolf: Mission successful", the result in green or red
static function string MissionLine()
{
	local string Result;

	Result = class'CoopMissionReport'.static.ResultText(class'CoopDebrief'.default.Result);
	Result = "<font color='#" $ (class'CoopDebrief'.default.Result == class'CoopMissionReport'.const.RESULT_SUCCESS
		? class'UIUtilities_Colors'.const.GOOD_HTML_COLOR : class'UIUtilities_Colors'.const.BAD_HTML_COLOR) $ "'>" $ Result $ "</font>";
	if (class'CoopDebrief'.default.MissionName == "")
	{
		return Result;
	}
	return Escape(class'CoopDebrief'.default.MissionName) $ ":" @ Result;
}

static function string RewardsText()
{
	local string S;

	S = Font("REWARDS", 16, "9A9A9A", true) $ "<br/>";
	if (class'CoopDebrief'.default.Rewards.Length + class'CoopDebrief'.default.GoodNews.Length
		+ class'CoopDebrief'.default.BadNews.Length == 0)
	{
		return S $ Font("None", 20, "BFBFBF", false);
	}
	S $= Font(Escape(class'CoopDebrief'.static.JoinList(class'CoopDebrief'.default.Rewards, ",  ")), 20, "FFFFFF", false);
	if (class'CoopDebrief'.default.GoodNews.Length > 0)
	{
		S $= "<br/>" $ Font(Escape(class'CoopDebrief'.static.JoinList(class'CoopDebrief'.default.GoodNews, ",  ")), 18,
			class'UIUtilities_Colors'.const.GOOD_HTML_COLOR, false);
	}
	if (class'CoopDebrief'.default.BadNews.Length > 0)
	{
		S $= "<br/>" $ Font(Escape(class'CoopDebrief'.static.JoinList(class'CoopDebrief'.default.BadNews, ",  ")), 18,
			class'UIUtilities_Colors'.const.BAD_HTML_COLOR, false);
	}
	return S;
}

static function string Head(string Text)
{
	return Font(Text, 16, "9A9A9A", true);
}

// Text in the game's body font, or its title font when bBold, at Size and in HexColor.
static function string Font(string Text, int Size, string HexColor, bool bBold)
{
	return class'CoopPanelStyle'.static.Styled(Text, Size, HexColor, bBold);
}

static function string Escape(string Text)
{
	return class'CoopChat'.static.Escape(Text);
}

// The footer: the host's wait (CoopDebrief.WaitText), or that it is back
simulated function Refresh()
{
	local string Text;

	Text = class'CoopDebrief'.static.WaitText();
	if (Text == "")
	{
		Text = class'CoopChat'.static.Escape(class'CoopRoster'.static.DisplayName(class'XComGameState_CoopCampaign'.const.SLOT_HOST))
			@ "is back on the Avenger.";
	}
	if (Text != FooterShown)
	{
		FooterShown = Text;
		Footer.SetHTMLText(Font(Text, 20, "9ACBCB", false));
	}
}

simulated function OnCloseClicked(UIButton Button)
{
	CloseSummary();
}

simulated function CloseSummary()
{
	`log("debrief: closed by the player",, 'CoopDebrief');
	class'CoopDebrief'.static.Closed();
	CloseScreen();
}

simulated function bool OnUnrealCommand(int cmd, int arg)
{
	if (CheckInputIsReleaseOrDirectionRepeat(cmd, arg)
		&& (cmd == class'UIUtilities_Input'.const.FXS_KEY_ESCAPE || cmd == class'UIUtilities_Input'.const.FXS_BUTTON_B
			|| cmd == class'UIUtilities_Input'.const.FXS_R_MOUSE_DOWN || cmd == class'UIUtilities_Input'.const.FXS_KEY_ENTER
			|| cmd == class'UIUtilities_Input'.const.FXS_BUTTON_A))
	{
		CloseSummary();
		return true;
	}
	return super.OnUnrealCommand(cmd, arg);
}

defaultproperties
{
	InputState = eInputState_Consume;
	bConsumeMouseEvents = true;
}
