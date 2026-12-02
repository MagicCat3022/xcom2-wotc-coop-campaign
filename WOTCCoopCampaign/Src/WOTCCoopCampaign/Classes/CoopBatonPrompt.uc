//---------------------------------------------------------------------------------------
//  FILE:    CoopBatonPrompt.uc
//  PURPOSE: The holder of the baton (control on the Avenger) is asked before a guest gets it: "Hand over control?
//           Ann asks for control of the Avenger. You can take it back at any time." (a guest holder: "You can ask for
//           it back later."). A guest's request for one of its own soldiers comes here only while the handover would
//           break the holder's work (CoopSession.HolderBusy), and says what the guest changes: "Bob asks for control of
//           the Avenger to change Sgt. Hicks's loadout." A scan the handover stops is named too: the clock and the scan
//           pause under the dialog, as under every screen over the Geoscape. Yes hands control over (once the holder's
//           own edit screens are closed) and the scan stays stopped. No tells the asker, and the scan goes on. The
//           host's take never comes here (CoopSession).
//           A request from another player while the prompt is up gets "CoopBatonBusy": that player asks again later.
//           The game's dialog puts its two buttons at its left and right edges and is as wide as its widest text or
//           the two buttons side by side (gfxDialogueBox, DialogueBox.realize): the buttons touch when the text is
//           narrower than they are together, so the text has a second sentence.
//---------------------------------------------------------------------------------------
class CoopBatonPrompt extends Object config(CoopCampaign);

var config bool bOpen;       // a prompt is up
var config int AskingSlot;
var config int AskingKind;   // the request's kind (CoopSession.REQUEST_ASK...), soldier and work (CoopActivity.WorkCode)
var config int AskingSoldier;
var config int AskingWork;

static function Ask(int FromSlot, optional int Kind, optional int SoldierID, optional int Work)
{
	local TDialogueBoxData Data;
	local CoopBatonPrompt Prompt;
	local bool bScanning;

	if (default.bOpen)
	{
		if (FromSlot != default.AskingSlot)
		{
			class'CoopSession'.static.AnswerRequest("CoopBatonBusy", FromSlot, default.AskingSlot);
			`log("baton prompt: already asking player" @ default.AskingSlot $ "; player" @ FromSlot @ "is told to ask again",, 'CoopCampaign');
		}
		return;
	}
	default.bOpen = true;
	default.AskingSlot = FromSlot;
	default.AskingKind = Kind;
	default.AskingSoldier = SoldierID;
	default.AskingWork = Work;
	bScanning = class'CoopGeoWatch'.static.Scanning();
	`log("baton prompt: player" @ FromSlot @ "asks for control" $ (Kind == class'CoopSession'.const.REQUEST_SOLDIER ? " for soldier " $ SoldierID : "")
		$ (bScanning ? " while this Geoscape scans" : ""),, 'CoopCampaign');
	if (`PRESBASE == none)
	{
		Answer(true);
		return;
	}
	Prompt = new class'CoopBatonPrompt';
	Data.eType = eDialog_Normal;
	Data.strTitle = "Hand over control?";
	Data.strText = Text(FromSlot, Kind, SoldierID, Work, bScanning);
	Data.strAccept = "Hand over control";
	Data.strCancel = "Keep control";
	Data.fnCallback = Prompt.OnAnswer;
	class'CoopGeoWatch'.static.NoteScanPause();
	`PRESBASE.UIRaiseDialog(Data);
	class'CoopHUDScreen'.static.PlayUISound("Play_MenuOpenSmall");
}

// The prompt's text: who asks, what for, and the scan that stops.
static function string Text(int FromSlot, int Kind, int SoldierID, int Work, bool bScanning)
{
	local string S;

	S = class'CoopRoster'.static.DisplayName(FromSlot) @ "asks for control of the Avenger";
	if (Kind == class'CoopSession'.const.REQUEST_SOLDIER)
	{
		S @= "to change" @ class'CoopActivity'.static.SoldierWork(SoldierID, Work);
	}
	S $= ".";
	if (bScanning)
	{
		S @= "Handing it over stops your scan.";
	}
	S @= (class'CoopRole'.static.IsHost() ? "You can take it back at any time." : "You can ask for it back later.");
	return S;
}

function OnAnswer(Name eAction)
{
	Answer(eAction == 'eUIAction_Accept');
}

// Also the test harness ("@batonanswer yes|no"). The dialog is gone before this runs (UIDialogueBox.OnAccept).
static function Answer(bool bYes)
{
	if (!default.bOpen)
	{
		return;
	}
	default.bOpen = false;
	`log("baton prompt answered:" @ (bYes ? "hand it over" : "keep it"),, 'CoopCampaign');
	if (!class'CoopSession'.default.bHasBaton)
	{
		class'CoopGeoWatch'.static.ResumeScan();    // control went while the prompt was up: the paused scan is forgotten
		return;
	}
	if (!bYes)
	{
		class'CoopSession'.static.AnswerRequest("CoopBatonDenied", default.AskingSlot);
		class'CoopGeoWatch'.static.ResumeScan();
		return;
	}
	if (class'CoopSession'.default.bGrantRequested && class'CoopSession'.default.RequestFromSlot != default.AskingSlot)
	{
		// a forced request came while the prompt was up and goes first
		class'CoopSession'.static.AnswerRequest("CoopBatonBusy", default.AskingSlot, class'CoopSession'.default.RequestFromSlot);
		return;
	}
	if (class'CoopEditGate'.static.IsEditing())
	{
		// granted when the last edit screen closes
		class'CoopSession'.static.DeferRequest(default.AskingSlot, default.AskingKind, default.AskingSoldier, default.AskingWork);
		return;
	}
	class'CoopSession'.static.GrantBaton(default.AskingSlot, default.AskingKind, default.AskingSoldier, default.AskingWork);
}

// The harness closes the dialog itself before answering.
static function CloseDialog()
{
	if (`PRESBASE != none && `PRESBASE.Get2DMovie() != none && `PRESBASE.Get2DMovie().DialogBox != none)
	{
		`PRESBASE.Get2DMovie().DialogBox.RemoveDialog();
	}
}
