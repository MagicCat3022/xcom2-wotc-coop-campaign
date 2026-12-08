// The host keeps each guest's native status from its hello, one line per player name: a later hello of the same
// player replaces its line, and a guest whose hello has no status shows "none".
// Break: CoopJoin.HostOnHello drops the hello's fourth field, or CoopNative.NoteGuest adds a line at each hello of
// the same player.
class CoopTest_NativeHelloLogged extends CoopScriptTest;

function Run()
{
	local string Out, Line;

	HostBeforeHellos();
	class'CoopNative'.default.GuestNatives.Length = 0;
	Hello(41, 1, "Kitten", "version=0.3.0 exe=steam-8270065 safe=0 features=crash");
	Hello(42, 2, "Bob");
	Hello(43, 3, "Kitten", "version=0.3.1 exe=steam-8270065 safe=1 features=crash");
	foreach class'CoopNative'.default.GuestNatives(Line)
	{
		Out $= (Out == "" ? "" : " | ") $ Line;
	}
	ExpectStr("the host's list", Out,
		"Kitten: version=0.3.1 exe=steam-8270065 safe=1 features=crash | Bob: none");
}
