//---------------------------------------------------------------------------------------
//  FILE:    CoopSharedMovieFixture.uc
//  PURPOSE: The shared story movie's tests (CoopSharedMovie): no movie under way, nothing played or queued, the ini's
//           bounds, and this game with its screens up and no movie (a script test has neither). The commands come in
//           through a listener as the network manager delivers them, with the parameters their senders write.
//---------------------------------------------------------------------------------------
class CoopSharedMovieFixture extends CoopScriptTest abstract;

const BINK = "CIN_Test";

var CoopSharedMovie Listener;

function MovieIdle()
{
	class'CoopSharedMovie'.static.MapUnloads();
	class'CoopSharedMovie'.default.Index = 0;
	class'CoopSharedMovie'.default.OverCount = 0;
	class'CoopSharedMovie'.default.Recent.Length = 0;
	class'CoopSharedMovie'.default.RecentAt.Length = 0;
	class'CoopSharedMovie'.default.LastAnswer = "";
	class'CoopSharedMovie'.default.ReadySeconds = 120;
	class'CoopSharedMovie'.default.AskSeconds = 400;
	class'CoopSharedMovie'.default.bTestNoUI = true;
	Listener = new class'CoopSharedMovie';
}

// This machine plays movie Index now; Watching still watch it, this machine included
function Playing(int Index, array<int> Watching)
{
	class'CoopSharedMovie'.default.Index = Index;
	class'CoopSharedMovie'.default.Bink = BINK;
	class'CoopSharedMovie'.default.Job = class'CoopSharedMovie'.const.JOB_PLAYING;
	class'CoopSharedMovie'.default.Watching = Watching;
	class'CoopSharedMovie'.default.StartedWall = class'CoopSharedMovie'.static.WallMs();
}

function Receive(string Command, array<byte> Params)
{
	Listener.OnRemoteCommand(Command, Params);
}

// A guest's "CoopMovieReady" to the call of movie 1 with the stamp 0; Why "" when it is ready
static function array<byte> ReadyParams(int Slot, string Why)
{
	local array<byte> Params;

	Params = IntParams(Ints(Slot, 1, 0));
	class'XComGameStateNetworkManager'.static.AddCommandParam_String(Why, Params);
	return Params;
}

// The host's "CoopMovieStart" of movie Index for the guests Slots, each with its lead
static function array<byte> StartParams(int Index, array<int> Slots, array<int> Leads)
{
	local array<byte> Params;
	local int i;

	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(Index, Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_String(BINK, Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_String("", Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(class'CoopSharedMovie'.const.FLAG_STOP_SOUND, Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(Slots.Length, Params);
	for (i = 0; i < Slots.Length; i++)
	{
		class'XComGameStateNetworkManager'.static.AddCommandParam_Int(Slots[i], Params);
		class'XComGameStateNetworkManager'.static.AddCommandParam_Int(Leads[i], Params);
	}
	return Params;
}

// The host's "CoopMovieWatching" of movie Index: the slots that still watch it ("0,2"; "" = over)
static function array<byte> WatchingParams(int Index, string Slots)
{
	local array<byte> Params;

	Params = IntParam(Index);
	class'XComGameStateNetworkManager'.static.AddCommandParam_String(Slots, Params);
	return Params;
}

// The list of who still watches in the last "CoopMovieWatching" sent; "none" when none was sent
static function string LastWatching(CoopTestNet Net)
{
	local array<byte> Params;

	if (Net.Count("CoopMovieWatching") == 0)
	{
		return "none";
	}
	Params = Net.LastParams("CoopMovieWatching");
	class'XComGameStateNetworkManager'.static.GetCommandParam_Int(Params);
	return class'XComGameStateNetworkManager'.static.GetCommandParam_String(Params);
}
