// A name in the turn counter has no "<", ">" or "&": the game's counter passes its texts to Flash as they are, and a
// name such as "<b>Bob" must not change the text.
// Break: CoopTurnCounter.Clean leaves the markup characters in the name.
class CoopTest_TurnCounterMarkup extends CoopScriptTest;

function Run()
{
	class'CoopLink'.default.GuestHost = "";
	class'CoopRole'.default.LocalSlotOverride = 0;
	class'CoopRoster'.default.PlayerNames.Length = 0;
	class'CoopRoster'.default.PlayerNames.Length = class'CoopRoster'.const.MAX_PLAYERS;
	class'CoopRoster'.default.PlayerNames[1] = "<b>Bo&b>";
	class'CoopRoster'.default.PlayerStates.Length = 0;
	class'CoopRoster'.default.PlayerStates.Length = class'CoopRoster'.const.MAX_PLAYERS;
	class'CoopRoster'.default.PlayerStates[1] = class'CoopRoster'.const.PS_CONNECTED;
	ExpectStr("the line in the host's turn", class'CoopTurnCounter'.static.LineText(0, false), "bBob watches");
	class'CoopRoster'.default.PlayerStates.Length = 0;
	class'CoopRoster'.default.PlayerNames.Length = 0;
	class'CoopRole'.default.LocalSlotOverride = -1;
}
