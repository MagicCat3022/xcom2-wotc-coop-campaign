// An item in a line gets "a" or "an" by its first letter, and no article when it is armour or a plural
// (CoopAvengerFeed.ItemPhrase).
// Break: Article gives "a" before a vowel, or ItemPhrase puts an article before armour or a plural.
class CoopTest_FeedItemArticles extends CoopScriptTest;

function Run()
{
	ExpectStr("a consonant", class'CoopAvengerFeed'.static.ItemPhrase("Magnetic Rifle"), "a Magnetic Rifle");
	ExpectStr("a vowel", class'CoopAvengerFeed'.static.ItemPhrase("Arc Thrower"), "an Arc Thrower");
	ExpectStr("armour", class'CoopAvengerFeed'.static.ItemPhrase("Plated Armor"), "Plated Armor");
	ExpectStr("a plural", class'CoopAvengerFeed'.static.ItemPhrase("AP Rounds"), "AP Rounds");
}
