//---------------------------------------------------------------------------------------
//  FILE:    CoopGuestLogPart.uc
//  PURPOSE: One file of a guest's kept log on disk (CoopGuestLog.SaveSegment, BasicSaveObject): up to SEG_LINES lines
//           of a session, where they start in its stream, and how much of the stream its host had at the save.
//---------------------------------------------------------------------------------------
class CoopGuestLogPart extends Object;

var string Session;       // CoopGuestLog.Session of the game that saved it
var string Host;          // the host it played with ("address:port")
var int SegNo;            // its lines are numbers SegNo * SEG_LINES on
var int StartOffset;      // the stream offset of its first line
var int AckedTo;          // the host had the stream before this offset
var array<string> Lines;
