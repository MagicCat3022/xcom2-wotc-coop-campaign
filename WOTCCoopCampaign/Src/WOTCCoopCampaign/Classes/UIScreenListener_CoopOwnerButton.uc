//---------------------------------------------------------------------------------------
//  FILE:    UIScreenListener_CoopOwnerButton.uc
//  PURPOSE: Armory soldier screen (UIArmory_MainMenu): an "Owner: P2 Sam" button for the host.
//           Each click gives the soldier to the next player slot of the campaign, then to
//           nobody, then to the host again (CoopHostActions.GiveSoldier, one ordinary frame).
//           Guests see who owns the soldier but cannot change it. Only once the campaign has
//           a co-op object. The button stands under the menu list's panel, at the left edge, clear of the soldier's
//           stat card and of the Control box. It takes the mouse only: UIArmory handles Enter, Space and the pad's
//           A itself (OnAccept) before any control the mod adds to the screen could.
//---------------------------------------------------------------------------------------
class UIScreenListener_CoopOwnerButton extends UIScreenListener;

const BUTTON_X = 190;    // the list panel's left edge and the panel's bottom, in UI px at 1920x1080
const BUTTON_Y = 745;

event OnInit(UIScreen Screen)
{
	local UIButton Button;

	if (!class'CoopRole'.static.CoopActive() || UIArmory(Screen) == none)
	{
		return;
	}
	Button = Screen.Spawn(class'UIButton', Screen);
	Button.InitButton('CoopOwnerButton', Label(UIArmory(Screen)), OnClicked);
	Button.AnchorTopLeft();
	Button.SetPosition(BUTTON_X, BUTTON_Y);
	if (!class'CoopRole'.static.IsHost())
	{
		Button.SetDisabled(true);
	}
}

event OnReceiveFocus(UIScreen Screen)
{
	local UIButton Button;

	Button = UIButton(Screen.GetChildByName('CoopOwnerButton', false));
	if (Button != none && UIArmory(Screen) != none)
	{
		Button.SetText(Label(UIArmory(Screen)));
	}
}

// The player in Slot for an HTML label (these buttons, Squad Select's Player button, the Barracks tag): the slot's tag
// and short name, "HOST Sam" or "P2 Sam" (players may share a name), or "nobody".
static function string SlotName(int Slot)
{
	if (Slot == class'CoopOwnership'.const.NO_OWNER)
	{
		return "nobody";
	}
	return class'CoopChat'.static.Escape(class'CoopUnitFlag'.static.OwnerLabel(Slot) @ class'CoopRoster'.static.ShortName(Slot));
}

static function string Label(UIArmory Armory)
{
	return "Owner:" @ SlotName(class'CoopOwnership'.static.OwnerOf(Armory.GetUnit()));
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

function OnClicked(UIButton Button)
{
	local UIArmory Armory;
	local XComGameState_CoopCampaign Coop;
	local XComGameState_Unit Unit;

	Armory = UIArmory(Button.Screen);
	Coop = class'XComGameState_CoopCampaign'.static.Get();
	Unit = (Armory != none) ? Armory.GetUnit() : none;
	if (Unit == none || Coop == none)
	{
		return;
	}
	if (class'CoopHostActions'.static.GiveSoldier(Unit.ObjectID, NextOwner(class'CoopOwnership'.static.OwnerOf(Unit), Coop.PlayerCount)))
	{
		Button.SetText(Label(Armory));
	}
}

defaultproperties
{
	ScreenClass = class'UIArmory_MainMenu';
}
