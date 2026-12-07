// A map change drops what outlives the map: the network manager's kept contexts and the Armory hooks of the owner row's
// listener. The engine's own QueueContextForSending keeps each context it gets while bPauseGameStateSending is set, as
// XComGame.ini sets it, and nothing else removes one: in the live game of 2026-12-06 a kept shot's context held the hit
// alien's mesh, and the host's load of a mid-mission save stopped at "World ... not cleaned up by garbage collection".
// Break: CoopWorldCleanup.ForgetWorld leaves the network manager's ContextHistory or the listener's hooks as they are.
class CoopTest_WorldCleanupDropsKept extends CoopScriptTest;

function Run()
{
	local XComGameStateNetworkManager NetMgr;
	local XComGameStateContext_Ability Shot, Move;
	local ProjectileTouchEvent Touch;
	local UIScreenListener_CoopOwnerButton Owners;
	local int Hits;

	NetMgr = `XCOMNETMANAGER;
	NetMgr.bPauseGameStateSending = true;
	Shot = XComGameStateContext_Ability(class'XComGameStateContext_Ability'.static.CreateXComGameStateContext());
	Touch.TraceInfo.HitComponent = new class'StaticMeshComponent';    // the mesh the projectile touched
	Shot.InputContext.ProjectileEvents.AddItem(Touch);
	Move = XComGameStateContext_Ability(class'XComGameStateContext_Ability'.static.CreateXComGameStateContext());
	// what X2GameRuleset.SubmitGameStateContext does with a player's context while a connection is open
	NetMgr.QueueContextForSending(Shot, 10);
	NetMgr.QueueContextForSending(Move, 11);
	ExpectInt("contexts the network manager keeps", class'CoopWorldCleanup'.static.KeptContexts(NetMgr, Hits), 2);
	ExpectInt("kept contexts that hold a hit component", Hits, 1);
	Owners = UIScreenListener_CoopOwnerButton(class'CoopWorldCleanup'.static.DefaultObject(class'UIScreenListener_CoopOwnerButton'));
	Expect(Owners != none, "the owner row listener's default object is found");
	Owners.Hooks.AddItem(new class'CoopOwnerHook');

	class'CoopWorldCleanup'.static.ForgetWorld("TestMap");

	ExpectInt("contexts the network manager keeps after the map change", NetMgr.ContextHistory.Length, 0);
	ExpectInt("Armory hooks the owner row listener keeps after the map change", Owners.Hooks.Length, 0);
}
