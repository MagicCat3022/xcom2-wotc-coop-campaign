// The chat row takes keys and text only when the window's Flash clip has loaded and the row is open: the game's
// OpenChat sets m_bIsActive even when the clip is not there to show the row, and a key handler that goes by m_bIsActive
// alone would swallow every key.
// Break: CoopChat.RowOpen answers by the row's flag alone.
class CoopTest_ChatRowNeedsLoadedWindow extends CoopScriptTest;

function Run()
{
	Expect(class'CoopChat'.static.RowOpen(true, true), "a loaded window with its row open");
	Expect(!class'CoopChat'.static.RowOpen(false, true), "an open request before the clip loaded: no row");
	Expect(!class'CoopChat'.static.RowOpen(true, false), "a loaded window with its row closed");
	Expect(!class'CoopChat'.static.RowOpen(false, false), "no clip, no row");
}
