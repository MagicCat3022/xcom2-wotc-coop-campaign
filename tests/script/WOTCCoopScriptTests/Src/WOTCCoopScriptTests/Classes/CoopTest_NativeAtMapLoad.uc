// Each map load asks the native DLL once for its status, tells it the game is on another map than the main menu
// ("play") and takes its events; another screen of the same map asks nothing. A map whose ask gets no answer asks
// nothing more.
// Break: CoopNative.AtMap asks at every screen (no map count), or skips "play" (the DLL's start marker then reads
// clean for the rest of a game that visited the main menu once).
class CoopTest_NativeAtMapLoad extends CoopScriptTest;

function Run()
{
	class'CoopNative'.default.bTestAnswers = true;
	class'CoopNative'.default.TestAsked.Length = 0;
	class'CoopNative'.default.TestStatus = "coopnative 1 version=0.3.0 exe=steam-8270065 safe=0 features=crash";
	class'CoopNative'.default.TestEvents = "coopnative events n=1" $ Chr(10)
		$ "crash rva=XCom2.exe+0x1468 code=0xc0000005 exe=steam-8270065 dump=crash-20261208-171241.dmp";
	class'CoopLink'.default.MapLoads = 7;
	class'CoopNative'.default.AskedAt = 0;
	class'CoopNative'.static.AtMap();
	class'CoopNative'.static.AtMap();
	ExpectStr("the asks on one map", Asked(), "status play events");
	class'CoopLink'.default.MapLoads = 8;
	class'CoopNative'.default.TestStatus = "";
	class'CoopNative'.static.AtMap();
	ExpectStr("the asks on the next map, with no answer", Asked(), "status play events status");
	class'CoopNative'.default.bTestAnswers = false;
	class'CoopNative'.default.StatusLine = "";
}

static function string Asked()
{
	local string Out, Command;

	foreach class'CoopNative'.default.TestAsked(Command)
	{
		Out $= (Out == "" ? "" : " ") $ Command;
	}
	return Out;
}
