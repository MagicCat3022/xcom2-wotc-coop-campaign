// The host's ruleset in a script test (CoopScriptTest.HostRuleset): each frame the mod submits goes into the history at
// once, as the ruleset of a game on the Avenger adds it.
class CoopTestRuleset extends X2GameRuleset;

simulated event bool SubmitGameState(XComGameState NewState)
{
	`XCOMHISTORY.AddGameStateToHistory(NewState);
	return true;
}
