//---------------------------------------------------------------------------------------
//  FILE:    CoopSquadPanel.uc
//  PURPOSE: The squad view, on CoopHUDScreen: a guest on the Avenger while the host picks the squad sees the mission
//           and the squad so far (CoopSquadView), over the screens the other panels show over. Each of the guest's own
//           soldiers in the squad has a button that opens its loadout (CoopSquadLend), except on the Geoscape and
//           while this player follows another one.
//---------------------------------------------------------------------------------------
class CoopSquadPanel extends UIPanel;

const SQUAD_BUTTON_GAP = 6;    // between the squad view's last line and its first loadout button (the line's descenders)
const SQUAD_BUTTON_STEP = 38;  // the height one loadout button takes in the squad view
const SQUAD_PAD = 10;          // under the squad view's last line, inside its box
const SQUAD_FIT_ROOM = 8;      // the least room for the fit check: the last line's descenders reach up to 5 under the
                               // text's height, and the box's border is 3 high

var UIBGBox BG;
var UIText Text;
var string Shown;
var array<UIButton> LoadoutButtons;    // the loadout buttons, by squad slot
var array<int> LoadoutUnits;           // the soldier of each

simulated function CoopSquadPanel InitSquad()
{
	InitPanel('CoopSquad');
	BG = Spawn(class'UIBGBox', self);
	BG.InitBG('CoopSquadBox', 40, 250, 560, 100, eUIState_Normal);
	Text = Spawn(class'UIText', self);
	Text.InitText('CoopSquadText', "");
	Text.SetPosition(54, 258);
	Text.SetWidth(532);
	BG.Hide();
	Text.Hide();
	return self;
}

// The mission and the squad so far, and the loadout buttons of the guest's own soldiers in it.
simulated function ShowSquadView()
{
	local array<string> Parts;
	local array<int> Own;
	local UIScreen Top;
	local UIButton Button;
	local string S, Key;
	local int i, Count;

	S = "";
	Count = 0;
	Top = class'CoopHUDScreen'.static.PanelScreen(Movie.Pres.ScreenStack);
	if (class'CoopRoster'.static.GuestSide() && Top != none)
	{
		S = class'CoopSquadView'.static.Current();
	}
	if (S != "" && !Top.IsA('UIStrategyMap') && !class'CoopFollow'.static.IsFollowing())
	{
		Own = class'CoopSquadLend'.static.OwnSquadSoldiers();
	}
	Key = S;
	for (i = 0; i < Own.Length; i++)
	{
		Key $= "#" $ Own[i];
	}
	if (Key == Shown)
	{
		return;
	}
	Shown = Key;
	for (i = 0; i < LoadoutButtons.Length; i++)
	{
		if (LoadoutButtons[i] != none)
		{
			LoadoutButtons[i].Hide();
		}
		LoadoutUnits[i] = 0;
	}
	if (S == "")
	{
		BG.Hide();
		Text.Hide();
		return;
	}
	ParseStringIntoArray(S, Parts, "|", false);
	S = "<font size='16' color='#9ACBCB'><b>" $ Caps(class'CoopRoster'.static.DisplayName(class'XComGameState_CoopCampaign'.const.SLOT_HOST))
		$ " IS PICKING THE SQUAD</b></font><br/><font size='20' color='#FFFFFF'><b>" $ Parts[0] $ "</b></font>";
	for (i = 1; i < Parts.Length; i++)
	{
		S $= "<br/><font size='18' color='#E0E0E0'>" $ Parts[i] $ "</font>";
	}
	for (i = 0; i < Own.Length; i++)
	{
		if (Own[i] <= 0)
		{
			continue;
		}
		Button = LoadoutButton(i);
		Button.SetText("Change" @ class'CoopActivity'.static.SoldierWork(Own[i], class'CoopActivity'.const.WORK_LOADOUT));
		Button.Show();
		LoadoutUnits[i] = Own[i];
		Count++;
	}
	Text.SetHTMLText(S, FitBox);
	FitBox();
	BG.Show();
	Text.Show();
	`log("squad view shown:" @ Repl(Key, "|", " / ") @ "loadout buttons=" $ Count,, 'CoopHUD');
}

// The loadout button of squad slot i (the harness clicks it by name: "@clickui CoopSquadLoadout3" for slot 3).
simulated function UIButton LoadoutButton(int i)
{
	if (i >= LoadoutButtons.Length)
	{
		LoadoutButtons.Length = i + 1;
		LoadoutUnits.Length = i + 1;
	}
	if (LoadoutButtons[i] == none)
	{
		LoadoutButtons[i] = Spawn(class'UIButton', self);
		LoadoutButtons[i].InitButton(name("CoopSquadLoadout" $ (i + 1)), "", OnLoadoutClicked);
	}
	return LoadoutButtons[i];
}

// A guest's loadout of its own soldier, as Squad Select's loadout button opens it on the host. Its screen asks for
// control (CoopEditGate), which the host in Squad Select lends (CoopSquadLend).
simulated function OnLoadoutClicked(UIButton Button)
{
	local StateObjectReference UnitRef;
	local int i;

	i = LoadoutButtons.Find(Button);
	if (i == INDEX_NONE || LoadoutUnits[i] <= 0 || `HQPRES == none)
	{
		return;
	}
	UnitRef.ObjectID = LoadoutUnits[i];
	`log("squad view: loadout of soldier" @ UnitRef.ObjectID @ "opened",, 'CoopHUD');
	`HQPRES.UIArmory_Loadout(UnitRef);
}

// The squad view's loadout buttons stand under its text's last line, and its box ends under the last button, however
// many lines the text has.
simulated function FitBox()
{
	local float Bottom;
	local int i, Count;

	Bottom = Text.Y + Text.Height;
	for (i = 0; i < LoadoutButtons.Length; i++)
	{
		if (LoadoutUnits[i] > 0)
		{
			LoadoutButtons[i].SetPosition(54, Bottom + Count * SQUAD_BUTTON_STEP + SQUAD_BUTTON_GAP);
			Count++;
		}
	}
	BG.SetHeight(BoxBottom(int(Bottom), Count) - BG.Y);
}

// The UI y where the squad view's box ends: its text ends at TextBottom, and each of Buttons loadout buttons takes a step.
static function int BoxBottom(int TextBottom, int Buttons)
{
	return TextBottom + Buttons * SQUAD_BUTTON_STEP + SQUAD_PAD;
}

// "fits" while the squad view's last line, its descenders too, ends above its box's border; else where each ends. For
// the shots (CoopContentTests.LogDrawnControls).
simulated function string FitText()
{
	if (!Text.TextSizeRealized)
	{
		return "the text has no size yet";
	}
	if (Text.Y + Text.Height + SQUAD_FIT_ROOM > BG.Y + BG.Height)
	{
		return "the text ends at" @ int(Text.Y + Text.Height) $ ", less than" @ SQUAD_FIT_ROOM
			@ "above the box's end at" @ int(BG.Y + BG.Height);
	}
	return "fits";
}
