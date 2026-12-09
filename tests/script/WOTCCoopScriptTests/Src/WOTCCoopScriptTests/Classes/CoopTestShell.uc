// The main menu's game in a script test (CoopTest_JoinWhileConnected): CoopLink and CoopMissionLoading tell the main
// menu by an XComShell game. Its replication info is the engine's, as CoopTestGame's.
class CoopTestShell extends XComShell;

defaultproperties
{
	GameReplicationInfoClass=class'Engine.GameReplicationInfo'
}
