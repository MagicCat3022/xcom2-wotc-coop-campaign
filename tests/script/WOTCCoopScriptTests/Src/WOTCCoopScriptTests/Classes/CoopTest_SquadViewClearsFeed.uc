// The guest's squad view and the Avenger feed show together on the Avenger's map. The feed starts under the view's box
// however many loadout buttons it holds, so the box covers neither the Follow button nor the first feed row: a six-soldier
// squad whose guest owns three, four of them (the view's text ends at UI y 466 with six soldiers), and the shortest view.
// Break: CoopAvengerFeedPanel.TopFor ignores the squad box (the feed stays at FEED_Y), leaves out SQUAD_GAP, or
// CoopHUDScreen.SquadBoxBottom counts a button short.
class CoopTest_SquadViewClearsFeed extends CoopScriptTest;

function Run()
{
	ExpectClear("six soldiers, two buttons", 466, 2);
	ExpectClear("six soldiers, three buttons", 466, 3);
	ExpectClear("six soldiers, four buttons", 466, 4);
	ExpectClear("four soldiers, two buttons", 414, 2);
	ExpectInt("the feed without a squad view", class'CoopAvengerFeedPanel'.static.TopFor(0), class'CoopAvengerFeedPanel'.const.FEED_Y);
	ExpectInt("the feed under a short view", class'CoopAvengerFeedPanel'.static.TopFor(500), class'CoopAvengerFeedPanel'.const.FEED_Y);
	ExpectInt("the feed under a six-soldier view with three buttons", class'CoopAvengerFeedPanel'.static.TopFor(590), 602);
}

function ExpectClear(string What, int TextBottom, int Buttons)
{
	local int Box, Feed;

	Box = class'CoopHUDScreen'.static.SquadBoxBottom(TextBottom, Buttons);
	Feed = class'CoopAvengerFeedPanel'.static.TopFor(Box);
	Expect(Feed >= Box + class'CoopAvengerFeedPanel'.const.SQUAD_GAP, What $ ": the feed starts at" @ Feed @ "under a box that ends at" @ Box);
}
