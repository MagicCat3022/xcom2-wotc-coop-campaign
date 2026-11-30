//---------------------------------------------------------------------------------------
//  FILE:    CoopSaveWatch.uc
//  PURPOSE: Hears every save file the game writes (the online content interface's write-complete delegate) and
//           passes it to CoopSaveTags, which notes whether co-op was on. Its config is process state, never saved.
//---------------------------------------------------------------------------------------
class CoopSaveWatch extends Object config(CoopSaveWatch);

var config bool bWatching;    // the content interface calls a watcher; its delegate keeps that object alive

// Makes OnSaveWritten hear every save the game writes from now on in this process.
static function Watch()
{
	local OnlineContentInterface Content;
	local CoopSaveWatch Watcher;

	Content = class'GameEngine'.static.GetOnlineSubsystem().ContentInterface;
	if (Content == none || default.bWatching)
	{
		return;
	}
	default.bWatching = true;
	Watcher = new class'CoopSaveWatch';
	Content.AddWriteSaveGameDataComplete(`ONLINEEVENTMGR.LocalUserIndex, Watcher.OnSaveWritten);
}

function OnSaveWritten(bool bWasSuccessful, byte LocalUserNum, int DeviceId, string FriendlyName, string FileName,
	string SaveFileName)
{
	if (bWasSuccessful)
	{
		class'CoopSaveTags'.static.NoteWrittenSave(FileName);
	}
}
