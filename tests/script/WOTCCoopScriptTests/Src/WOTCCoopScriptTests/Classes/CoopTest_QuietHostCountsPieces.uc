// The host counts the history pieces of a guest its engine took in: each rise of the pieces waiting in InGameData adds
// to a running count, which does not fall when a whole history leaves InGameData.
// Break: the count is the pieces waiting now.
class CoopTest_QuietHostCountsPieces extends CoopScriptTest;

function Run()
{
	HostWithTwoGuests();
	class'CoopQuietLink'.static.PiecesWaiting(1, 30);
	class'CoopQuietLink'.static.PiecesWaiting(1, 80);
	class'CoopQuietLink'.static.PiecesWaiting(1, 0);
	class'CoopQuietLink'.static.PiecesWaiting(1, 20);
	class'CoopQuietLink'.static.PiecesWaiting(2, 0);
	ExpectInt("player 1's pieces", class'CoopQuietLink'.static.PiecesOf(1), 100);
	ExpectInt("player 2's pieces", class'CoopQuietLink'.static.PiecesOf(2), 0);
}
