// The hosting dialog says what the chosen mission turns mean in a line under the Mission turns button: "Each player ..."
// for per-player turns, "Shared (experimental): everyone acts in one turn" for shared turns, and the label of the button
// names the same mode.
// Break: CoopHostScreen.TurnsHelpText answers the other mode's text, or leaves the experimental mark out.
class CoopTest_HostTurnsHelp extends CoopScriptTest;

function Run()
{
	local string Saved;

	Saved = class'CoopHostSettings'.default.TurnMode;
	class'CoopHostSettings'.default.TurnMode = "PerPlayer";
	ExpectText("per-player turns", class'CoopHostScreen'.static.TurnsHelpText(), "Each player:");
	ExpectText("per-player turns, the button", class'CoopHostScreen'.static.TurnsLabel(), "each player");
	class'CoopHostSettings'.default.TurnMode = "Shared";
	ExpectText("shared turns", class'CoopHostScreen'.static.TurnsHelpText(), "Shared (experimental): everyone acts in one turn");
	ExpectText("shared turns, the button", class'CoopHostScreen'.static.TurnsLabel(), "shared (experimental)");
	class'CoopHostSettings'.default.TurnMode = Saved;
}
