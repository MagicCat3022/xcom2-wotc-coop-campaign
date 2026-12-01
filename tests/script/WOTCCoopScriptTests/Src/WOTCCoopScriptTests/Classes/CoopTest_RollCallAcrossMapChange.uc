// The host starts a roll call on a map that has run 500 s and loads another map before the roll call ends: the new
// map's clock (WorldInfo.RealTimeSeconds) starts from 0. The roll call still ends RollCallSeconds after it started, and
// player 1, which did not answer it, is gone. The test moves the roll call's end back by RollCallSeconds + 1 in place
// of waiting that long.
// Break: the roll call's end is a time on the map's clock (CoopRole.RollCall and CoopRole.Tick), so on the new map it
// comes only once that map has run about 500 s.
class CoopTest_RollCallAcrossMapChange extends CoopScriptTest;

function Run()
{
	local WorldInfo WI;
	local float MapSeconds;

	HostBeforeHellos();
	class'CoopLink'.default.bHostSteam = false;
	class'CoopRole'.default.RollCallSeconds = 5;
	Hello(11, 1);
	WI = class'WorldInfo'.static.GetWorldInfo();
	MapSeconds = WI.RealTimeSeconds;
	WI.RealTimeSeconds = 500;
	class'CoopRole'.static.RollCall();

	WI.RealTimeSeconds = 1;
	class'CoopRole'.default.RollUntil -= class'CoopRole'.default.RollCallSeconds + 1;
	class'CoopRole'.static.Tick();
	ExpectInt("guest slots connected", class'CoopRole'.default.ConnectedSlots.Length, 0);
	WI.RealTimeSeconds = MapSeconds;
}
