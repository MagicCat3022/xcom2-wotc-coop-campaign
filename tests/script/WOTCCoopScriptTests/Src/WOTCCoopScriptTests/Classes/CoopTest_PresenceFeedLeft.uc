// The abilities of the other players wait in one queue, in the order they arrived, each with its player; when a player's
// connection closes its waiting entries go and the others stay.
// Break: PlayerLeft clears the whole queue, or removes an entry without its slot (the slots then name the wrong players).
class CoopTest_PresenceFeedLeft extends CoopScriptTest;

function Run()
{
	local CoopPresence Listener;
	local array<byte> Params;
	local string Entry;
	local int FromSlot;

	HostInMission();
	class'CoopPresence'.default.Feed.Length = 0;
	class'CoopPresence'.default.FeedSlots.Length = 0;
	Listener = new class'CoopPresence';
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(1, Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_String("Reload|Ilyushin|", Params);
	Listener.OnRemoteCommand("CoopFeed", Params);
	Params.Length = 0;
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(2, Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_String("Overwatch|Kim|", Params);
	Listener.OnRemoteCommand("CoopFeed", Params);
	ExpectInt("two entries wait", class'CoopPresence'.default.Feed.Length, 2);
	class'CoopPresence'.static.PlayerLeft(1);
	ExpectInt("the entry of the player who left is gone", class'CoopPresence'.default.Feed.Length, 1);
	Expect(class'CoopPresence'.static.TakeFeed(Entry, FromSlot), "the other entry stays");
	ExpectStr("its text", Entry, "Overwatch|Kim|");
	ExpectInt("its player", FromSlot, 2);
	Expect(!class'CoopPresence'.static.TakeFeed(Entry, FromSlot), "the queue is empty");
}
