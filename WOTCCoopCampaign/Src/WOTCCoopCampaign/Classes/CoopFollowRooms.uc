//---------------------------------------------------------------------------------------
//  FILE:    CoopFollowRooms.uc
//  PURPOSE: The facility rooms (UIFacility and its subclasses) for follow mode (CoopFollowScreens).
//---------------------------------------------------------------------------------------
class CoopFollowRooms extends Object;

static function bool Read(UIScreen Screen, out CoopFollow.FollowEntry Entry)
{
	return false;
}

static function bool Handles(name ScreenClass)
{
	return false;
}

static function UIScreen Open(const out CoopFollow.FollowEntry Entry)
{
	return none;
}

static function bool Select(UIScreen Screen, const out CoopFollow.FollowEntry Entry)
{
	return false;
}

static function Redraw(UIScreen Screen, const out CoopFollow.FollowEntry Entry, const out array<int> Changed)
{
}

static function Close(UIScreen Screen)
{
}

static function bool Drive(string Cmd)
{
	return false;
}
