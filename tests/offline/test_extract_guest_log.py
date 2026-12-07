"""tools/extract_guest_log.py rebuilds a guest's log from the base64 chunk lines a host wrote into its Launch.log.

guestlog-A.log: the host's CoopGuestLog and toast lines of run 20261206-232722-test_guestlog, cut to chunks 1-3 of the
41 that B's game sent on request (offsets 0 to 1080) and all 28 chunks it sent from disk after a kill and a rejoin
(offsets 14652 to 24377). The Launch.log's own line ends (\\r\\r\\n) are kept.

Every test names its break: the change to the tool that turns it red.
"""
from tests.offline.test_log_replay import DATA
from tools import extract_guest_log

EXCERPT = DATA / "guestlog-A.log"


def _excerpt() -> str:
    return EXCERPT.read_bytes().decode("utf-8")


def test_rebuilds_the_guest_session_with_its_hole():
    # Break: rebuild joins the chunks in their order with no regard to their offsets (no hole), or CHUNK misses a player
    # name with spaces and a colon.
    (guest,) = extract_guest_log.rebuild([_excerpt()])
    assert (guest.player, guest.name, guest.session, guest.chunks) == (1, "Meowster's Kitten :3", "20261206-235054", 31)
    assert guest.gaps == [(1080, 14652 - 1080)]
    assert guest.text.startswith("--:--:--.--- CoopRules: aim calculations: 13 abilities now use the co-op version")
    assert "[... 13572 characters missing ...]\n23:51:21.863 CoopGuestLog: guest: sending this session's log" in guest.text
    # the last lines of the killed game, which only its second game sent
    assert "23:52:01.197 CoopContent: mark guestlog after the request\n" in guest.text
    assert guest.text.endswith("23:52:03.646 CoopHarness: event RemoteCommand cmd=CoopGeoTime bytes=34\n")


def test_a_chunk_sent_twice_counts_once():
    # A send that a closed connection stopped goes on from what the host answered, so the host can hold a chunk twice.
    # Break: rebuild appends a second copy of a chunk's text.
    lines = _excerpt().split("\n")
    again = next(line for line in lines if " chunk 5/28 at " in line)
    (once,) = extract_guest_log.rebuild([_excerpt()])
    (twice,) = extract_guest_log.rebuild(["\n".join(lines + [again])])
    assert twice.text == once.text
    assert twice.chunks == once.chunks + 1


def test_main_writes_one_file_per_session(tmp_path, capsys):
    # Break: main names the file after the player only, or writes the text with Windows line ends.
    assert extract_guest_log.main([str(EXCERPT), "--out", str(tmp_path)]) == 0
    written = tmp_path / "guest-1-20261206-235054.log"
    assert written.read_bytes() == extract_guest_log.rebuild([_excerpt()])[0].text.encode("utf-8")
    assert "player 1 (Meowster's Kitten :3) session 20261206-235054: 152 lines from 31 chunk(s), 1 gap(s): 13572 at 1080" \
        in capsys.readouterr().out
