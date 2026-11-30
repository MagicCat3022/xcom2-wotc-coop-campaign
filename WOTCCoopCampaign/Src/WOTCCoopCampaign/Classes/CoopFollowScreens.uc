//---------------------------------------------------------------------------------------
//  FILE:    CoopFollowScreens.uc
//  PURPOSE: The screens follow mode mirrors, by family: facility rooms (CoopFollowRooms), the Armory
//           (CoopFollowArmory) and the list screens (CoopFollowLists). Each family reads the holder's screen into a
//           FollowEntry, and on the follower opens, selects, redraws and closes the screen for an entry without
//           writing to the history. A screen no family reads is not mirrored.
//---------------------------------------------------------------------------------------
class CoopFollowScreens extends Object;

// Holder: the entry for Screen; false when no family mirrors it.
static function bool Read(UIScreen Screen, out CoopFollow.FollowEntry Entry)
{
	return class'CoopFollowRooms'.static.Read(Screen, Entry) || class'CoopFollowArmory'.static.Read(Screen, Entry)
		|| class'CoopFollowLists'.static.Read(Screen, Entry);
}

static function bool Handles(name ScreenClass)
{
	return class'CoopFollowRooms'.static.Handles(ScreenClass) || class'CoopFollowArmory'.static.Handles(ScreenClass)
		|| class'CoopFollowLists'.static.Handles(ScreenClass);
}

// Follower: pushes the screen for Entry on top of the stack with Entry's selection; none when it cannot open now.
static function UIScreen Open(const out CoopFollow.FollowEntry Entry)
{
	if (class'CoopFollowRooms'.static.Handles(Entry.ScreenClass))
	{
		return class'CoopFollowRooms'.static.Open(Entry);
	}
	if (class'CoopFollowArmory'.static.Handles(Entry.ScreenClass))
	{
		return class'CoopFollowArmory'.static.Open(Entry);
	}
	if (class'CoopFollowLists'.static.Handles(Entry.ScreenClass))
	{
		return class'CoopFollowLists'.static.Open(Entry);
	}
	return none;
}

// Follower: Screen (opened for an entry of the same class) shows Entry; false when only a reopen can show it.
static function bool Select(UIScreen Screen, const out CoopFollow.FollowEntry Entry)
{
	if (class'CoopFollowRooms'.static.Handles(Entry.ScreenClass))
	{
		return class'CoopFollowRooms'.static.Select(Screen, Entry);
	}
	if (class'CoopFollowArmory'.static.Handles(Entry.ScreenClass))
	{
		return class'CoopFollowArmory'.static.Select(Screen, Entry);
	}
	if (class'CoopFollowLists'.static.Handles(Entry.ScreenClass))
	{
		return class'CoopFollowLists'.static.Select(Screen, Entry);
	}
	return false;
}

// Follower: a merge changed the objects Changed; Screen shows them again.
static function Redraw(UIScreen Screen, const out CoopFollow.FollowEntry Entry, const out array<int> Changed)
{
	if (class'CoopFollowRooms'.static.Handles(Entry.ScreenClass))
	{
		class'CoopFollowRooms'.static.Redraw(Screen, Entry, Changed);
	}
	else if (class'CoopFollowArmory'.static.Handles(Entry.ScreenClass))
	{
		class'CoopFollowArmory'.static.Redraw(Screen, Entry, Changed);
	}
	else if (class'CoopFollowLists'.static.Handles(Entry.ScreenClass))
	{
		class'CoopFollowLists'.static.Redraw(Screen, Entry, Changed);
	}
}

// Follower: removes Screen from the stack.
static function Close(UIScreen Screen)
{
	if (class'CoopFollowRooms'.static.Handles(Screen.Class.Name))
	{
		class'CoopFollowRooms'.static.Close(Screen);
	}
	else if (class'CoopFollowArmory'.static.Handles(Screen.Class.Name))
	{
		class'CoopFollowArmory'.static.Close(Screen);
	}
	else if (class'CoopFollowLists'.static.Handles(Screen.Class.Name))
	{
		class'CoopFollowLists'.static.Close(Screen);
	}
}

// Holder harness steps that open a mirrored screen or change its selection ("fopen <key>", "fselect <n>"...).
static function bool Drive(string Cmd)
{
	return class'CoopFollowRooms'.static.Drive(Cmd) || class'CoopFollowArmory'.static.Drive(Cmd)
		|| class'CoopFollowLists'.static.Drive(Cmd);
}
