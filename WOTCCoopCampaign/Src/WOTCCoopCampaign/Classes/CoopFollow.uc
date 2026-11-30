//---------------------------------------------------------------------------------------
//  FILE:    CoopFollow.uc
//  PURPOSE: Follow mode on the Avenger: a player without control opens the screens the player with control has
//           open, read-only, and sees each selection as it changes. One FollowEntry describes one mirrored screen;
//           CoopFollowScreens reads, opens, selects, redraws and closes screens by entry.
//           A plain Object; the state lives in class defaults (they survive map changes).
//---------------------------------------------------------------------------------------
class CoopFollow extends Object config(CoopCampaign);

// One screen of the holder's stack, as the follower opens it.
struct FollowEntry
{
	var name ScreenClass;        // the exact class of the holder's screen
	var int ObjectID;            // what the screen is about: soldier, facility, room, weapon (0: none)
	var int SelectedID;          // the selected object: tech, project, unit, item, recruit (0: none)
	var name SelectedTemplate;   // the selected template: item, facility, upgrade, ability ('': none)
	var int Tab;                 // a tab, list or slot index (-1: none)
	var int Extra;               // a second index: promotion column, slot row (-1: none)
};

// An entry for ScreenClass with nothing selected.
static function FollowEntry NewEntry(name ScreenClass)
{
	local FollowEntry Entry;

	Entry.ScreenClass = ScreenClass;
	Entry.Tab = -1;
	Entry.Extra = -1;
	return Entry;
}

// The entry as the holder's "follow: sent" and the follower's "follow: shown" lines write it.
static function string EntryString(const out FollowEntry Entry)
{
	return Entry.ScreenClass $ "{obj=" $ Entry.ObjectID $ ",sel=" $ Entry.SelectedID $ ",tpl=" $ Entry.SelectedTemplate
		$ ",tab=" $ Entry.Tab $ ",x=" $ Entry.Extra $ "}";
}
