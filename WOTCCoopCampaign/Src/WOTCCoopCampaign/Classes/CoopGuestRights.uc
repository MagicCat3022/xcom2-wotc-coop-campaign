//---------------------------------------------------------------------------------------
//  FILE:    CoopGuestRights.uc
//  PURPOSE: Target design: the host makes every campaign decision; guests manage only their
//           own soldiers. When a guest opens one of CoopEditGate's edit screens:
//             - a soldier screen (UIArmory and its sub-screens: loadout, promotion..., customization, the PCS screen)
//               for a soldier this guest owns: allowed (CoopEditGate still asks for the baton with a soldier request,
//               since equipping can create item objects);
//             - a soldier screen that shows another player's soldier, also after its next or previous soldier button
//               (OnReceiveFocus): closed;
//             - anything else: closed.
//           The Armory's soldier list (UIPersonnel_Armory) is allowed, to reach own soldiers.
//           A guest looks at a mission's screens without the baton (CoopEditGate.IsEditScreen); their Launch button
//           refuses the click (LockLaunch). Squad Select stays the host's; a guest changes its own soldiers in the squad
//           from the squad panel (CoopSquadLend).
//           On by default (bHostDecidesCampaign, XComCoopCampaign.ini); the prototype's own
//           baton tests, where the guest changes the campaign, need it off. Off, a guest launches missions too, with
//           the baton: its Launch click without the baton asks for it first (HoldLaunch).
//---------------------------------------------------------------------------------------
class CoopGuestRights extends UIScreenListener config(CoopCampaign);

var config bool bHostDecidesCampaign;

// A screen that changes one soldier: an Armory screen, a customization screen or the PCS screen.
static function bool IsSoldierScreen(UIScreen Screen)
{
	return UIArmory(Screen) != none || UICustomize(Screen) != none || UIInventory_Implants(Screen) != none;
}

// The soldier a soldier screen shows; none for other screens. The PCS screen fits the soldier of the Armory menu under
// it.
static function XComGameState_Unit SoldierOf(UIScreen Screen)
{
	local UIArmory_MainMenu MainMenu;

	if (UIArmory(Screen) != none)
	{
		return UIArmory(Screen).GetUnit();
	}
	if (UICustomize(Screen) != none)
	{
		return XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(UICustomize(Screen).UnitRef.ObjectID));
	}
	if (UIInventory_Implants(Screen) != none && Screen.Movie != none)
	{
		MainMenu = UIArmory_MainMenu(Screen.Movie.Pres.ScreenStack.GetScreen(class'UIArmory_MainMenu'));
		return MainMenu != none ? MainMenu.GetUnit() : none;
	}
	return none;
}

// Why a guest may not use this screen, or "" when it may.
static function string Refusal(UIScreen Screen)
{
	local XComGameState_Unit Unit;
	local int MySlot;

	if (!default.bHostDecidesCampaign || !class'CoopRole'.static.CoopActive() || class'CoopRole'.static.IsHost()
		|| !class'CoopEditGate'.static.IsEditScreen(Screen))
	{
		return "";
	}
	MySlot = class'CoopRole'.static.LocalSlot();
	// the Armory's soldier list is how a guest reaches its own soldiers; choosing one opens a UIArmory screen,
	// which is checked below (other personnel lists staff facilities or pick squads: host only)
	if (Screen.Class == class'UIPersonnel_Armory')
	{
		return "";
	}
	if (!IsSoldierScreen(Screen))
	{
		// with control a guest may do what the host does, except launch missions: the
		// mission build and the guests' way in are built around the host launching (CoopLink)
		if (Screen.IsA('UISquadSelect'))
		{
			return "only the host launches missions";
		}
		// a guest's own Squad Select (CoopGuestSquadSelect) shows the host's squad
		if (Screen.IsA('UIPersonnel_SquadSelect'))
		{
			return "only the host picks the squad";
		}
		return "";
	}
	Unit = SoldierOf(Screen);
	if (Unit == none || class'CoopOwnership'.static.OwnerOf(Unit) != MySlot)
	{
		return "soldier " $ ((Unit != none) ? string(Unit.ObjectID) : "?") $ " is not yours";
	}
	return "";
}

event OnInit(UIScreen Screen)
{
	local string Why;

	Why = Refusal(Screen);
	if (Why != "")
	{
		`log("guest closed" @ Screen.Class.Name $ ":" @ Why,, 'CoopRights');
		Screen.CloseScreen();
	}
	else if (UIMission(Screen) != none && class'CoopRole'.static.CoopActive() && !class'CoopRole'.static.IsHost())
	{
		if (default.bHostDecidesCampaign)
		{
			LockLaunch(UIMission(Screen));
		}
		else
		{
			HoldLaunch(UIMission(Screen));
		}
	}
}

// A soldier screen's next and previous soldier buttons (UIArmory.CycleToSoldier, UICustomize.CycleToSoldier) switch every
// soldier screen on the stack to the new soldier, and signal focus to each. A guest's edit screen that now shows another
// player's soldier closes after that loop.
event OnReceiveFocus(UIScreen Screen)
{
	local string Why;

	if (!IsSoldierScreen(Screen))
	{
		return;
	}
	Why = Refusal(Screen);
	if (Why != "")
	{
		`log("guest closed" @ Screen.Class.Name $ ":" @ Why,, 'CoopRights');
		Screen.SetTimer(0.01f, false, 'CloseScreen');
	}
}

// The Launch button starts the launch on this machine (UIMission.OnLaunchClicked flies the Avenger or the Skyranger
// and builds the squad's battle). It is ConfirmButton, and also Button1 except on the guerrilla ops screen, where
// Button1 to Button3 choose one of its missions. The Council and Retaliation screens call Button1's click on Enter
// without checking whether it is disabled, so the click itself decides.
function array<UIButton> LaunchButtons(UIMission Screen)
{
	local array<UIButton> Buttons;

	if (Screen.ConfirmButton != none)
	{
		Buttons.AddItem(Screen.ConfirmButton);
	}
	if (Screen.Button1 != none && UIMission_GOps(Screen) == none)
	{
		Buttons.AddItem(Screen.Button1);
	}
	return Buttons;
}

// Only the host launches missions.
function LockLaunch(UIMission Screen)
{
	local array<UIButton> Buttons;
	local UIButton Button;

	Buttons = LaunchButtons(Screen);
	foreach Buttons(Button)
	{
		Button.SetDisabled(true, "Only the host launches missions");
		Button.OnClickedDelegate = RefuseLaunch;
		Button.OnDisabledClickedDelegate = RefuseLaunch;
	}
	`log("guest locked Launch on" @ Screen.Class.Name,, 'CoopRights');
}

function RefuseLaunch(UIButton Button)
{
	`log("guest refused Launch on" @ (Button.Screen != none ? string(Button.Screen.Class.Name) : "?") $ ": only the host launches missions",, 'CoopRights');
	class'CoopRoster'.static.Toast("Only the host launches missions");
}

// The launch's flights run on the clock of the player who launches, and only the holder's clock runs (CoopGeoWatch):
// without the baton the click waits for it, then launches (CoopEditGate.HoldGeoAction 'Launch').
function HoldLaunch(UIMission Screen)
{
	local array<UIButton> Buttons;
	local UIButton Button;

	Buttons = LaunchButtons(Screen);
	foreach Buttons(Button)
	{
		Button.OnClickedDelegate = LaunchWithBaton;
	}
	`log("guest Launch on" @ Screen.Class.Name @ "waits for the baton",, 'CoopRights');
}

function LaunchWithBaton(UIButton Button)
{
	local UIMission Screen;

	Screen = UIMission(Button.Screen);
	if (class'CoopEditGate'.static.HoldGeoAction('Launch', Screen.MissionRef.ObjectID))
	{
		return;
	}
	Screen.OnLaunchClicked(Button);
}

defaultproperties
{
	ScreenClass = none;
}
