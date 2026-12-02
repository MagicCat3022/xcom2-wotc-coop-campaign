// In a shared turn the host gives the token in the order the requests came, whatever the players' slots.
// Break: CoopSharedTurn.PopNext takes the newest request (the queue's end), or TakeRequest sorts the queue by slot.
class CoopTest_SharedQueueInOrder extends CoopScriptTest;

function Run()
{
	SharedTurnHost(Ints(1, 2));
	class'CoopSharedTurn'.static.TakeRequest(2);
	class'CoopSharedTurn'.static.TakeRequest(0);
	class'CoopSharedTurn'.static.TakeRequest(1);
	ExpectInt("the first player to get the token", class'CoopSharedTurn'.static.PopNext(), 2);
	ExpectInt("the second player to get the token", class'CoopSharedTurn'.static.PopNext(), 0);
	ExpectInt("the third player to get the token", class'CoopSharedTurn'.static.PopNext(), 1);
	ExpectInt("the next player once nobody waits", class'CoopSharedTurn'.static.PopNext(), class'CoopSharedTurn'.const.NOBODY);
}
