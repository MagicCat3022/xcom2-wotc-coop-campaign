// Shared turns are the default: with no Mission turns choice saved and no TurnMode in the ini, the host runs shared
// turns, and its hosting dialog's spinner says so; a saved PerPlayer still gives per-player turns.
// Break: TurnModeName falls back to per-player turns when no mode is set, or ignores a saved PerPlayer.
class CoopTest_TurnModeDefault extends CoopScriptTest;

function Run()
{
	local string SavedChoice, SavedMode;

	SavedChoice = class'CoopHostSettings'.default.TurnMode;
	SavedMode = class'CoopTactical'.default.TurnMode;
	class'CoopHostSettings'.default.TurnMode = "";
	class'CoopTactical'.default.TurnMode = "";
	ExpectStr("the turn mode with none set", class'CoopTactical'.static.TurnModeName(), "Shared");
	ExpectInt("the mode a new mission gets with none set", class'CoopTactical'.static.ConfiguredTurnMode(),
		class'XComGameState_CoopCampaign'.const.TURNS_SHARED);
	ExpectStr("the spinner with none set", class'CoopHostScreen'.static.TurnsValue(), "Shared");
	class'CoopHostSettings'.default.TurnMode = "PerPlayer";
	ExpectStr("the turn mode with PerPlayer saved", class'CoopTactical'.static.TurnModeName(), "PerPlayer");
	class'CoopHostSettings'.default.TurnMode = SavedChoice;
	class'CoopTactical'.default.TurnMode = SavedMode;
}
