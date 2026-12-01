// The game of a script test with a ruleset (CoopScriptTest.HostRuleset): `GAMERULES is its CoopTestRuleset.
class CoopTestGame extends XComGameInfo;

simulated function class<X2GameRuleset> GetGameRulesetClass()
{
	return class'CoopTestRuleset';
}

defaultproperties
{
	GameReplicationInfoClass=class'Engine.GameReplicationInfo'
}
