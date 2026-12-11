//---------------------------------------------------------------------------------------
//  FILE:    CoopHeadquartersInput.uc
//  PURPOSE: The input class of the Avenger and the Geoscape (CoopHeadquartersController sets it as its InputClass). It
//           reads the keys of the co-op tag and panel before the screens do (XComInputBase.InputEvent calls
//           PreProcessCheckGameLogic first): H opens the chat, C and the pad's Back button open and close the panel, and
//           while the panel is open Up, Down, A, Enter, B and Escape work its rows (CoopPlayersPanel.KeyFor). A key it
//           takes acts on its release; its press and release both stop here, so no screen sees them. Over a screen of
//           the game's own (a text field takes letters) and while the chat's row takes keys, nothing changes.
//           In Squad Select the host's Page Up and Page Down and the pad's right stick, left and right, step the focused
//           slot to the previous or the next player (CoopSlotOwner): the slot list reads the arrow keys itself. A slot
//           with a soldier only previews the player; while it does, Enter and the pad's A ask to give the soldier
//           (CoopSlotGive) and Escape and the pad's B drop the preview. The pad's X, Squad Select's key of its Launch
//           button, asks first about each strip that still previews a player, as a click on Launch does
//           (CoopSlotOwner.LaunchKeyScreen, PressLaunch).
//           The keys H and C reach this class through the bindings of XComInput.ini and the exec functions of the controller.
//---------------------------------------------------------------------------------------
class CoopHeadquartersInput extends XComHeadquartersInput within XComHeadquartersController;

simulated function bool PreProcessCheckGameLogic(int cmd, int ActionMask)
{
	local name Action;
	local int Dir, Answer;
	local UISquadSelect Screen;

	Answer = PreviewKey(cmd);
	if (Answer != 0 && class'CoopSlotOwner'.static.PreviewFocused())
	{
		if ((ActionMask & class'UIUtilities_Input'.const.FXS_ACTION_RELEASE) != 0)
		{
			class'CoopSlotOwner'.static.AnswerFocused(Answer > 0);
		}
		return false;
	}
	Dir = SlotOwnerKey(cmd);
	if (Dir != 0 && class'CoopSlotOwner'.static.CanChangeFocused())
	{
		if ((ActionMask & class'UIUtilities_Input'.const.FXS_ACTION_RELEASE) != 0)
		{
			class'CoopSlotOwner'.static.ChangeFocused(Dir);
		}
		return false;
	}
	Screen = (cmd == class'UIUtilities_Input'.const.FXS_BUTTON_X) ? class'CoopSlotOwner'.static.LaunchKeyScreen() : none;
	if (Screen != none)
	{
		if ((ActionMask & class'UIUtilities_Input'.const.FXS_ACTION_RELEASE) != 0)
		{
			class'CoopSlotOwner'.static.PressLaunch(Screen);
		}
		return false;
	}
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
			class'CoopChat'.static.KeyOpen();
		}
	}
	return false;
}

// -1 for the key that gives a Squad Select slot to the previous player, 1 for the next player's, 0 for any other.
static function int SlotOwnerKey(int Cmd)
{
	switch (Cmd)
	{
	case class'UIUtilities_Input'.const.FXS_KEY_PAGEUP:
	case class'UIUtilities_Input'.const.FXS_VIRTUAL_RSTICK_LEFT:
		return -1;
	case class'UIUtilities_Input'.const.FXS_KEY_PAGEDN:
	case class'UIUtilities_Input'.const.FXS_VIRTUAL_RSTICK_RIGHT:
		return 1;
	}
	return 0;
}

// 1 for the keys that ask to give the previewed soldier (Enter, the pad's A), -1 for the ones that drop the preview
// (Escape, the pad's B), 0 for any other.
static function int PreviewKey(int Cmd)
{
	switch (Cmd)
	{
	case class'UIUtilities_Input'.const.FXS_KEY_ENTER:
	case class'UIUtilities_Input'.const.FXS_BUTTON_A:
		return 1;
	case class'UIUtilities_Input'.const.FXS_KEY_ESCAPE:
	case class'UIUtilities_Input'.const.FXS_BUTTON_B:
		return -1;
	}
	return 0;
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
