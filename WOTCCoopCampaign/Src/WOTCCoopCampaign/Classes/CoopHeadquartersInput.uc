//---------------------------------------------------------------------------------------
//  FILE:    CoopHeadquartersInput.uc
//  PURPOSE: The input class of the Avenger and the Geoscape (CoopHeadquartersController sets it as its InputClass). It
//           reads the keys of the co-op tag and panel before the screens do (XComInputBase.InputEvent calls
//           PreProcessCheckGameLogic first): H opens the chat, C and the pad's Back button open and close the panel, and
//           while the panel is open Up, Down, A, Enter, B and Escape work its rows (CoopPlayersPanel.KeyFor). A key it
//           takes acts on its release; its press and release both stop here, so no screen sees them. Over a screen of
//           the game's own (a text field takes letters) and while the chat's row takes keys, nothing changes.
//           The keys H and C reach this class through the bindings of XComInput.ini and the exec functions of the controller.
//---------------------------------------------------------------------------------------
class CoopHeadquartersInput extends XComHeadquartersInput within XComHeadquartersController;

simulated function bool PreProcessCheckGameLogic(int cmd, int ActionMask)
{
	local name Action;

	Action = class'CoopPlayersPanel'.static.KeyFor(cmd);
	if (Action == '')
	{
		return super.PreProcessCheckGameLogic(cmd, ActionMask);
	}
	if ((ActionMask & class'UIUtilities_Input'.const.FXS_ACTION_RELEASE) != 0)
	{
		class'CoopPlayersPanel'.static.DoKey(Action);
		if (Action == 'chat')
		{
			OpenChat();
		}
	}
	return false;
}

// TODO: the chat slice's CoopChat.KeyOpen() replaces this body once that slice is merged; it keeps the same rules (no
// co-op game, a hidden window or a typing row: no key).
function OpenChat()
{
	if (class'CoopRole'.static.CoopActive() && !class'CoopChat'.static.IsTyping())
	{
		class'CoopChat'.static.Open();
	}
}

// At the start of a map: this game uses this input class and holds the bindings of the co-op keys (the lab tests read
// the line).
static function LogInput(PlayerController Controller)
{
	local string InputName, HRuns, CRuns;
	local name KeyH, KeyC;

	InputName = Controller.PlayerInput != none ? string(Controller.PlayerInput.Class.Name) : "none";
	KeyH = 'H';
	KeyC = 'C';
	HRuns = Controller.PlayerInput != none ? Controller.PlayerInput.GetBind(KeyH) : "";
	CRuns = Controller.PlayerInput != none ? Controller.PlayerInput.GetBind(KeyC) : "";
	`log("input class:" @ InputName @ "bindings=" $ (Controller.PlayerInput != none ? Controller.PlayerInput.Bindings.Length : 0)
		@ "H runs:" @ (HRuns == "" ? "(nothing)" : HRuns) @ "C runs:" @ (CRuns == "" ? "(nothing)" : CRuns),, 'CoopHUD');
}
