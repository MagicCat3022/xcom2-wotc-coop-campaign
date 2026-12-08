// The guest's loading screen speaks as the game's own: its title names the host once the guest knows the host's name
// ("JOINING ANN'S CAMPAIGN", as the game's "Joining <PlayerName>"), its steps name the host, and a launch reads
// "LAUNCHING MISSION" with the host preparing it. While a large campaign arrives the status line says that it loads,
// with no data size: the screen's bar shows the share.
// Break: CoopMissionLoading.Title or StepText ignore the roster's host name, or CoopStatusLine.ProgressLine shows
// megabytes.
class CoopTest_LoadingNamesHost extends CoopScriptTest;

function Run()
{
	class'CoopTest_HostMenuKeepsReconnect'.static.GuestOnAvenger();
	class'CoopRoster'.default.PlayerNames.Length = 0;
	class'CoopMissionLoading'.default.bJoin = true;
	class'CoopMissionLoading'.default.bHostLeft = false;
	class'CoopMissionLoading'.default.bReturn = false;
	class'CoopMissionLoading'.default.TripFailure = "";
	class'CoopTactical'.default.bEnterMissionWatching = false;
	ExpectStr("the join's title before the host's name", class'CoopMissionLoading'.static.Title(), "JOINING A CAMPAIGN");
	ExpectStr("the join's first step before the host's name", class'CoopMissionLoading'.static.StepText(1), "Contacting the host");
	class'CoopRoster'.default.PlayerNames.AddItem("Ann");
	ExpectStr("the join's title", class'CoopMissionLoading'.static.Title(), "JOINING ANN'S CAMPAIGN");
	ExpectStr("the join's first step", class'CoopMissionLoading'.static.StepText(1), "Contacting Ann");
	ExpectStr("the join's hint", class'CoopMissionLoading'.static.Hint(), "You join Ann on the Avenger.");
	class'CoopMissionLoading'.default.bJoin = false;
	ExpectStr("the launch's title", class'CoopMissionLoading'.static.Title(), "LAUNCHING MISSION");
	ExpectStr("the launch's first step", class'CoopMissionLoading'.static.StepText(1), "Ann is preparing the mission");
	class'CoopMissionLoading'.default.bTestClock = true;
	class'CoopMissionLoading'.default.TestClock = 43200;
	class'CoopStatusLine'.static.NoteProgress(1024, 4096);
	ExpectStr("the status line while the campaign arrives", class'CoopStatusLine'.static.ProgressLine(), "Loading the campaign.");
	class'CoopStatusLine'.static.NoteProgress(0, 0);
	class'CoopMissionLoading'.default.bTestClock = false;
}
