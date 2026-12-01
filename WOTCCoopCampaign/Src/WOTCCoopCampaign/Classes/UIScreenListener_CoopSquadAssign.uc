//---------------------------------------------------------------------------------------
//  FILE:    UIScreenListener_CoopSquadAssign.uc
//  PURPOSE: Squad select (vanilla and robojumper's, both are UISquadSelect): the host assigns
//           squad slots to players for this mission. Under the mission's REWARDS, and under its SITREP list when
//           it has one: two buttons, "Slot N" picks the slot, "Player: HOST Ann" gives that slot to the next player of
//           the campaign (CoopHostActions.AssignSquadSlot, one ordinary frame), and one line with every slot's
//           player, "1 Ann", "2 Ann", "3 Bob"... between middle dots, the picked slot bold and underlined. Guests
//           see the assignment but cannot change it. Only once the campaign has a co-op object.
//---------------------------------------------------------------------------------------
class UIScreenListener_CoopSquadAssign extends UIScreenListener;

const LEFT_X = 20;
const BUTTONS_Y = 300;    // below the mission's REWARDS (UISquadSelectMissionInfo)
const SITREP_TOP = 64;    // the SITREP header and its rule, shown under REWARDS when the mission has sitreps
const SITREP_LINE = 30;   // each sitrep's line under the header
const LINE_W = 470;

var int SelectedSquadSlot;

event OnInit(UIScreen Screen)
{
	local UIButton SlotButton, OwnerButton;
	local UIText Line;
	local int Y;

	if (!class'CoopRole'.static.CoopActive() || UISquadSelect(Screen) == none)
	{
		return;
	}
	SelectedSquadSlot = 0;
	Y = ControlsY(UISquadSelect(Screen).m_kMissionInfo.SitRepText);
	SlotButton = Screen.Spawn(class'UIButton', Screen);
	SlotButton.InitButton('CoopAssignSlot', SlotLabel(), OnSlotClicked);
	SlotButton.AnchorTopLeft();
	SlotButton.SetPosition(LEFT_X, Y);
	OwnerButton = Screen.Spawn(class'UIButton', Screen);
	OwnerButton.InitButton('CoopAssignOwner', OwnerLabel(), OnOwnerClicked);
	OwnerButton.AnchorTopLeft();
	OwnerButton.SetPosition(LEFT_X + 120, Y);
	if (!class'CoopRole'.static.IsHost())
	{
		OwnerButton.SetDisabled(true);
	}
	Line = Screen.Spawn(class'UIText', Screen);
	Line.InitText('CoopAssignLine', "");
	Line.AnchorTopLeft();
	Line.SetPosition(LEFT_X, Y + 44);
	Line.SetWidth(LINE_W);
	Refresh(Screen);
	// a guest sees the host's changes, which arrive in merges
	Screen.SetTimer(1.0f, true, nameof(RefreshShown), self);
}

// The top of the buttons: under REWARDS, and under the mission's sitreps (UISquadSelect.UpdateSitRep: one line
// each, joined by "\n"; none when the text is empty).
static function int ControlsY(string SitRepText)
{
	if (SitRepText == "")
	{
		return BUTTONS_Y;
	}
	return BUTTONS_Y + SITREP_TOP + SITREP_LINE * (1 + Len(SitRepText) - Len(Repl(SitRepText, "\n", "")));
}

function int SquadSize()
{
	local XComGameState_CoopCampaign Coop;

	Coop = class'XComGameState_CoopCampaign'.static.Get();
	return Max(1, Max((Coop != none) ? Coop.SquadSlotOwner.Length : 0, `XCOMHQ.Squad.Length));
}

function string SlotLabel()
{
	return "Slot" @ (SelectedSquadSlot + 1);
}

function string OwnerLabel()
{
	local XComGameState_CoopCampaign Coop;

	Coop = class'XComGameState_CoopCampaign'.static.Get();
	return "Player:" @ class'UIScreenListener_CoopOwnerButton'.static.SlotName((Coop != none) ? Coop.OwnerOfSquadSlot(SelectedSquadSlot) : 0);
}

function Refresh(UIScreen Screen)
{
	local UIButton Button;
	local UIText Line;

	Button = UIButton(Screen.GetChildByName('CoopAssignSlot', false));
	if (Button != none)
	{
		Button.SetText(SlotLabel());
	}
	Button = UIButton(Screen.GetChildByName('CoopAssignOwner', false));
	if (Button != none)
	{
		Button.SetText(OwnerLabel());
	}
	Line = UIText(Screen.GetChildByName('CoopAssignLine', false));
	if (Line != none)
	{
		Line.SetHTMLText("<font size='20'>" $ SlotLine(SquadSize(), SelectedSquadSlot) $ "</font>");
	}
}

function RefreshShown()
{
	local UIScreen Screen;

	Screen = `SCREENSTACK.GetFirstInstanceOf(class'UISquadSelect');
	if (Screen != none)
	{
		Refresh(Screen);
	}
}

// Each of the first Size squad slots as "1 Ann", its player's name in the player's color, between middle dots
// (Chr(183)); the Selected slot bold and underlined (the game's font draws bold at this size much like regular).
static function string SlotLine(int Size, int Selected)
{
	local XComGameState_CoopCampaign Coop;
	local string Out, Entry;
	local int i, Owner;

	Coop = class'XComGameState_CoopCampaign'.static.Get();
	for (i = 0; i < Size; i++)
	{
		Owner = (Coop != none) ? Coop.OwnerOfSquadSlot(i) : 0;
		Entry = (i + 1) @ "<font color='#" $ class'CoopUnitFlag'.static.OwnerColor(Owner) $ "'>"
			$ Repl(Repl(class'CoopRoster'.static.ShortName(Owner), "&", "&amp;"), "<", "&lt;") $ "</font>";
		Out $= (i == 0 ? "" : " " $ Chr(183) $ " ") $ (i == Selected ? "<b><u>" $ Entry $ "</u></b>" : Entry);
	}
	return Out;
}

function OnSlotClicked(UIButton Button)
{
	SelectedSquadSlot = (SelectedSquadSlot + 1) % SquadSize();
	Refresh(Button.Screen);
}

function OnOwnerClicked(UIButton Button)
{
	local XComGameState_CoopCampaign Coop;
	local int Next;

	Coop = class'XComGameState_CoopCampaign'.static.Get();
	if (Coop == none)
	{
		return;
	}
	Next = (Coop.OwnerOfSquadSlot(SelectedSquadSlot) + 1) % Clamp(Coop.PlayerCount, 1, class'XComGameState_CoopCampaign'.const.MAX_PLAYERS);
	if (class'CoopHostActions'.static.AssignSquadSlot(SelectedSquadSlot, Next))
	{
		Refresh(Button.Screen);
	}
}

defaultproperties
{
	ScreenClass = class'UISquadSelect';
}
