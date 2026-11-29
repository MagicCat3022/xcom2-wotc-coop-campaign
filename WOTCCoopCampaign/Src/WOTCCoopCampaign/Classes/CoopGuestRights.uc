//---------------------------------------------------------------------------------------
//  FILE:    CoopGuestRights.uc
//  PURPOSE: Target design: the host makes every campaign decision; guests manage only their
//           own soldiers. When a guest opens one of CoopEditGate's edit screens:
//             - a soldier screen (UIArmory and its sub-screens: loadout, promotion, customise...)
//               for a soldier this guest owns: allowed (CoopEditGate still takes the baton, since
//               equipping can create item objects);
//             - anything else: closed.
//           The Armory's soldier list (UIPersonnel_Armory) is allowed, to reach own soldiers.
//           A guest looks at a mission's screens without the baton (CoopEditGate.IsEditScreen); their Launch button
//           refuses the click (LockLaunch).
//           On by default (bHostDecidesCampaign, XComCoopCampaign.ini); the prototype's own
//           baton tests, where the guest changes the campaign, need it off. Off, a guest launches missions too, with
//           the baton: its Launch click without the baton asks for it first (HoldLaunch).
//---------------------------------------------------------------------------------------
class CoopGuestRights extends UIScreenListener config(CoopCampaign);

var config bool bHostDecidesCampaign;

// Why a guest may not use this screen, or "" when it may.
static function string Refusal(UIScreen Screen)
{
	local UIArmory Armory;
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
	Armory = UIArmory(Screen);
	if (Armory == none)
	{
		// with control a guest may do what the host does, except launch missions: the
		// mission build and the guests' way in are built around the host launching (CoopLink)
		if (Screen.IsA('UISquadSelect'))
		{
			return "only the host launches missions";
		}
		return "";
	}
	Unit = Armory.GetUnit();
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
