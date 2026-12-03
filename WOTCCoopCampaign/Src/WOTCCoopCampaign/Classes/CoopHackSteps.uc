//---------------------------------------------------------------------------------------
//  FILE:    CoopHackSteps.uc
//  PURPOSE: The harness's @hackscreen: a player's two presses on the hacking screen. The first starts the hack with
//           the selected reward; the second closes the screen after the result. X2Action_Hack takes the close only
//           once it is waiting for the UI (it sets HasFinishedUI = false after its opening animation, and a close
//           before that is lost for good: the action never times out), and a player can close the screen only
//           when UIHackingScreen.bWaitingForInput is set. So the closing press holds the harness's step list,
//           waits for bWaitingForInput, presses, and repeats the press once a second until the screen is gone or
//           CLOSE_SECONDS have passed (a wait timeout, which stops the run). Result lines use the 'CoopContent' tag.
//---------------------------------------------------------------------------------------
class CoopHackSteps extends Actor;

const CLOSE_SECONDS = 15;

var CoopHarness Harness;
var int Seconds;
var int Presses;
var bool bLoggedWaiting;

static function CoopHackSteps EnsureSpawned(Actor Spawner)
{
	local CoopHackSteps Steps;

	foreach Spawner.AllActors(class'CoopHackSteps', Steps)
	{
		return Steps;
	}
	return Spawner.Spawn(class'CoopHackSteps');
}

// What a press of @hackscreen does: 'None' (no hacking screen), 'Start' (the hack has not started) or 'Close'.
static function name PressKind(bool bOpen, bool bStarted)
{
	if (!bOpen)
	{
		return 'None';
	}
	return bStarted ? 'Close' : 'Start';
}

// What one poll of the closing press does: 'Closed' (the screen is gone), 'Press' (the screen takes input) or 'Wait'.
static function name ClosePoll(bool bOpen, bool bWaitingForInput)
{
	if (!bOpen)
	{
		return 'Closed';
	}
	return bWaitingForInput ? 'Press' : 'Wait';
}

static function UIHackingScreen FindScreen()
{
	local UIScreen Screen;

	foreach `SCREENSTACK.Screens(Screen)
	{
		if (UIHackingScreen(Screen) != none)
		{
			return UIHackingScreen(Screen);
		}
	}
	return none;
}

static function Press(Actor Spawner)
{
	local UIHackingScreen Hack;

	Hack = FindScreen();
	switch (PressKind(Hack != none, Hack != none && Hack.m_hackStarted))
	{
		case 'None':
			`log("hackscreen: not open",, 'CoopContent');
			break;
		case 'Start':
			`log("hackscreen: starting the hack, reward option=" $ Hack.SelectedHackRewardOption,, 'CoopContent');
			Hack.InitiateHack();
			break;
		case 'Close':
			EnsureSpawned(Spawner).StartClose();
			break;
	}
}

function StartClose()
{
	Harness = class'CoopHarness'.static.EnsureSpawned(self);
	Harness.WaitKind = 'HackClose';
	Seconds = 0;
	Presses = 0;
	bLoggedWaiting = false;
	SetTimer(1.0f, true, nameof(PollClose));
}

function PollClose()
{
	local UIHackingScreen Hack;
	local name Poll;
	local bool bClosed;

	Seconds++;
	Hack = FindScreen();
	Poll = ClosePoll(Hack != none, Hack != none && Hack.bWaitingForInput);
	if (Poll == 'Press')
	{
		Presses++;
		`log("hackscreen: hack done, closing (waiting for input=true, press " $ Presses $ ")",, 'CoopContent');
		Hack.HackEnded();
	}
	else if (Poll == 'Wait' && !bLoggedWaiting)
	{
		bLoggedWaiting = true;
		`log("hackscreen: hack done, the hack action is not taking input yet (waiting for input=false)",, 'CoopContent');
	}
	bClosed = Poll == 'Closed';
	if (bClosed || Seconds >= CLOSE_SECONDS)
	{
		ClearTimer(nameof(PollClose));
		if (bClosed)
		{
			`log("hackscreen: closed after " $ Seconds $ " s, " $ Presses $ " presses",, 'CoopContent');
		}
		else
		{
			`log("hackscreen: still open after " $ CLOSE_SECONDS $ " s, " $ Presses $ " presses",, 'CoopContent');
		}
		`log("wait HackClose " $ (bClosed ? "met" : "TIMEOUT"),, 'CoopHarness');
		Harness.TestEvent("wait", class'CoopHarness'.static.JStr("wait", "HackClose") $ "," $ class'CoopHarness'.static.JStr("result", bClosed ? "met" : "timeout"));
		Harness.WaitKind = '';
		Harness.ScheduleNext();
	}
}
