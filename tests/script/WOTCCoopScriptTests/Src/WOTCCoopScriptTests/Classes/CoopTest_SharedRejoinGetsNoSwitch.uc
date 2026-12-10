// Shared turns: the host watches a guest that came back and took the token before the host's wait for it ended. The
// wait's end sends that guest no "CoopSwitchTurn": the token is its hand-over. With the switch, the guest took a turn of
// its own when it gave the token back, and the host waited for a shared turn the guest no longer watched (run
// 20261210-022934-test_shared_start_guest_drops-_ue4t28v: A:1151 token granted to player 1, A:1161 switch sent again,
// B:592 taking over right after the token return).
// Break: CoopTacticalRuleset.OnDropWaitEnded sends the switch again in shared turns.
class CoopTest_SharedRejoinGetsNoSwitch extends CoopScriptTest;

function Run()
{
	local CoopTestNet Net;
	local WorldInfo WI;
	local CoopTestMissionGame Game;
	local CoopTacticalRuleset Rules;
	local XComGameState Frame;
	local XComGameState_CoopCampaign Coop;
	local bool bHandoff;

	Net = TestNet();
	SharedTurnHost(Ints(1));
	WI = class'WorldInfo'.static.GetWorldInfo();
	Game = WI.Spawn(class'CoopTestMissionGame');
	WI.Game = Game;
	Rules = WI.Spawn(class'CoopTacticalRuleset');
	Game.UseRules(Rules);
	Frame = NewFrame();
	Coop = XComGameState_CoopCampaign(Frame.CreateNewStateObject(class'XComGameState_CoopCampaign'));
	Coop.PlayerCount = 2;
	Coop.TurnMode = class'XComGameState_CoopCampaign'.const.TURNS_SHARED;
	Submit(Frame);
	Net.bServerConnection = true;

	// the host watches player 1's action with the token it just granted (no hand-over set-up: bHandoff off for the
	// state's start)
	bHandoff = class'CoopTactical'.default.bHandoff;
	class'CoopTactical'.default.bHandoff = false;
	Rules.WatchingSlot = 1;
	Rules.GotoState('PerformingReplay');
	class'CoopTactical'.default.bHandoff = bHandoff;
	Expect(Rules.IsInState('PerformingReplay'), "the host does not watch player 1");
	Expect(class'CoopDropWait'.static.GuestPlays(1), "player 1 does not play its soldiers");

	Rules.OnDropWaitEnded(1);
	ExpectInt("\"CoopSwitchTurn\" sent to the guest back in a shared turn", Net.Count("CoopSwitchTurn"), 0);
	Rules.WatchingSlot = -1;
	class'CoopLink'.default.bMissionRunning = false;
	class'CoopRole'.default.ConnectedSlots.Length = 0;
}
