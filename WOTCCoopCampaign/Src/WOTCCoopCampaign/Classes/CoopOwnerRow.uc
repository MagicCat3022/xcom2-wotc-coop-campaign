//---------------------------------------------------------------------------------------
//  FILE:    CoopOwnerRow.uc
//  PURPOSE: The owner row of the Armory's menu (UIArmory_MainMenu.List), the last row under Dismiss: the label OWNER
//           at the left and, at the right, the owner between the game's spinner arrows: "< ANN >".
//           The host changes who plays the soldier in a mission with Left and Right (the arrow keys, the pad's D-pad
//           and left stick: UIList hands a key the list does not use to the selected row, and the row's spinner
//           reads it) or with a click on an arrow. Left goes back and Right goes on through the host, each player,
//           nobody and the host again (CoopHostActions.GiveSoldier, one ordinary frame). A guest sees the owner and
//           cannot change it: the spinner is dimmed.
//           Enter and the pad's A never reach the row: UIArmory.OnUnrealCommand calls OnAccept first, which acts only
//           on the game's own rows.
//           The screen's PopulateData clears the list on every focus and soldier change, so the row is added again each
//           time (UIScreenListener_CoopOwnerButton); it is found by class, since other mods add rows too.
//           The list is as tall as the game's eight rows: Ensure makes it one row taller, so that it shows nine
//           without a scrollbar.
//---------------------------------------------------------------------------------------
class CoopOwnerRow extends CoopListRow;

const ROW_NAME = 'CoopOwnerRow';
const LABEL = "OWNER";
const SPINNER_VALUE_W = 150;   // the owner's name field between the arrows
const SPINNER_ARROWS_W = 80;   // the arrows' own width, with their gaps, around the value field

// The spinner's value for the owner Slot: "ANN", "NOBODY". The name is the short one, in Flash HTML.
static function string OwnerValue(int Slot)
{
	if (Slot == class'CoopOwnership'.const.NO_OWNER)
	{
		return "NOBODY";
	}
	return class'CoopChat'.static.Escape(Caps(class'CoopRoster'.static.ShortName(Slot)));
}

// The description box's text while the row is selected.
static function string Description(bool bHost)
{
	if (bHost)
	{
		return "Who plays this soldier in a mission.";
	}
	return "Who plays this soldier in a mission. Only the host can change it.";
}

// Host -> Player 2 -> ... -> last player -> nobody -> Host.
static function int NextOwner(int Current, int PlayerCount)
{
	if (Current == class'CoopOwnership'.const.NO_OWNER)
	{
		return class'XComGameState_CoopCampaign'.const.SLOT_HOST;
	}
	return (Current + 1 < PlayerCount) ? Current + 1 : class'CoopOwnership'.const.NO_OWNER;
}

// The way back: Host -> nobody -> last player -> ... -> Player 2 -> Host.
static function int PrevOwner(int Current, int PlayerCount)
{
	if (Current == class'CoopOwnership'.const.NO_OWNER)
	{
		return Max(PlayerCount, 1) - 1;
	}
	return (Current > class'XComGameState_CoopCampaign'.const.SLOT_HOST) ? Current - 1 : class'CoopOwnership'.const.NO_OWNER;
}

// The row of the Armory's list, or none.
static function CoopOwnerRow Find(UIList List)
{
	local CoopOwnerRow Row;
	local int i;

	for (i = 0; List != none && i < List.GetItemCount(); i++)
	{
		Row = CoopOwnerRow(List.GetItem(i));
		if (Row != none)
		{
			return Row;
		}
	}
	return none;
}

// Makes sure the Armory's list ends with the row: adds it when the list was rebuilt, then writes the soldier's owner.
static function CoopOwnerRow Ensure(UIArmory_MainMenu Armory)
{
	local CoopOwnerRow Row;

	if (Armory == none || Armory.List == none)
	{
		return none;
	}
	Row = Find(Armory.List);
	if (Row == none)
	{
		Row = Armory.Spawn(class'CoopOwnerRow', Armory.List.ItemContainer);
		Row.bAnimateOnInit = false;
		Row.InitListItem(ROW_NAME);
		Row.UpdateDataSpinner(class'UIUtilities_Text'.static.AddFontInfo(LABEL, Armory.bIsIn3D), "", Row.OnSpinnerChanged);
		Row.PlaceSpinner();
	}
	Row.Refresh();
	if (Armory.List.TotalItemSize > Armory.List.Height)
	{
		Armory.List.SetHeight(Armory.List.TotalItemSize);
	}
	return Row;
}

// The spinner sits at the row's right end, as wide as the owner's name needs; the label has the rest. Label and name
// are in the font of the game's own rows (UIListItemString.SetText).
simulated function PlaceSpinner()
{
	local int SpinnerW;

	SpinnerW = SPINNER_VALUE_W + SPINNER_ARROWS_W;
	Spinner.SetX(Width - SpinnerW);
	Spinner.SetValueWidth(SPINNER_VALUE_W, true);
	Desc.SetWidth(Width - SpinnerW);
}

// The owner of the Armory's soldier, in the spinner; dimmed for a guest.
simulated function Refresh()
{
	local UIArmory Armory;

	Armory = UIArmory(Screen);
	if (Armory == none || Armory.GetUnit() == none)
	{
		return;
	}
	Spinner.SetValue(class'UIUtilities_Text'.static.AddFontInfo(OwnerValue(class'CoopOwnership'.static.OwnerOf(Armory.GetUnit())), Armory.bIsIn3D));
	SetDisabled(!class'CoopRole'.static.IsHost());
}

simulated function OnSpinnerChanged(UIListItemSpinner SpinnerControl, int Direction)
{
	Change(Direction);
}

// Gives the soldier to the next (Dir 1) or the previous (Dir -1) owner.
simulated function Change(int Dir)
{
	local UIArmory Armory;
	local XComGameState_CoopCampaign Coop;
	local XComGameState_Unit Unit;
	local int From, To;

	Armory = UIArmory(Screen);
	Coop = class'XComGameState_CoopCampaign'.static.Get();
	Unit = (Armory != none) ? Armory.GetUnit() : none;
	if (Unit == none || Coop == none || !class'CoopRole'.static.IsHost())
	{
		return;
	}
	From = class'CoopOwnership'.static.OwnerOf(Unit);
	To = Dir > 0 ? NextOwner(From, Coop.PlayerCount) : PrevOwner(From, Coop.PlayerCount);
	if (class'CoopHostActions'.static.GiveSoldier(Unit.ObjectID, To))
	{
		`log("armory owner row: soldier" @ Unit.ObjectID @ "from player" @ From @ "to player" @ To,, 'CoopHost');
		Refresh();
	}
}
