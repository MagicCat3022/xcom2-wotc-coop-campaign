// @hackscreen closes the hacking screen only once the game's hack action takes input (UIHackingScreen.bWaitingForInput):
// a close before that is lost for good (X2Action_Hack sets HasFinishedUI = false after its opening animation and never
// times out), so the press waits while the screen takes no input, presses while it does, and ends when the screen is gone.
// Break: ClosePoll presses at once, or never ends: the hack hangs the shared turn; PressKind closes a hack that has not started.
class CoopTest_HackClosePress extends CoopScriptTest;

function Run()
{
	ExpectStr("no screen: press", string(class'CoopHackSteps'.static.PressKind(false, false)), "None");
	ExpectStr("not started: press", string(class'CoopHackSteps'.static.PressKind(true, false)), "Start");
	ExpectStr("started: press", string(class'CoopHackSteps'.static.PressKind(true, true)), "Close");
	ExpectStr("no input yet", string(class'CoopHackSteps'.static.ClosePoll(true, false)), "Wait");
	ExpectStr("takes input", string(class'CoopHackSteps'.static.ClosePoll(true, true)), "Press");
	ExpectStr("screen gone", string(class'CoopHackSteps'.static.ClosePoll(false, false)), "Closed");
	ExpectStr("screen gone, input flag left set", string(class'CoopHackSteps'.static.ClosePoll(false, true)), "Closed");
}
