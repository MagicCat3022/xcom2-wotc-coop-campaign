// Shared turns: the host ignores the commands of a slot that is not connected, as it counts it gone. A "CoopReady" or
// "CoopTokenRequest" of player 1 changes neither the ready players nor the queue. Player 2's "CoopReady" counts.
// Break: CoopSharedTurn.HostCommand acts on a command of a slot that is not live.
class CoopTest_SharedStaleCommandsIgnored extends CoopScriptTest;

function Run()
{
	local array<byte> Empty;

	SharedTurnHost(Ints(2));
	class'CoopSharedTurn'.static.HostCommand("CoopReady", 1, Empty, none);
	class'CoopSharedTurn'.static.HostCommand("CoopTokenRequest", 1, Empty, none);
	ExpectInt("ready players", class'CoopSharedTurn'.default.ReadySlots.Length, 0);
	ExpectInt("players in the token queue", class'CoopSharedTurn'.default.Queue.Length, 0);

	class'CoopSharedTurn'.static.HostCommand("CoopReady", 2, Empty, none);
	ExpectInts("ready players after player 2", class'CoopSharedTurn'.default.ReadySlots, Ints(2));
}
