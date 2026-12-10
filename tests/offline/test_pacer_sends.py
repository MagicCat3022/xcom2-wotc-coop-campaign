"""Every history the mod sends goes through the pacer (P16C; skill://xcom2-modding 4.3).

The engine queues a history in pieces and loses a whole history of more than about 1,148 pieces queued at once, and a
second whole history in flight: it gives every whole history index -2 (CoopHistoryPacer's header). CoopHistoryPacer
releases the queue in batches, so each SendHistory or SendPartialHistory call is followed in the same function (or
the same state code) by CoopHistoryPacer.TakeOver(), before any other send. P16C (d0c787d): a small whole history
skipped the pacer and collided with the one ahead of it.
HANDS_OVER names a function that sends and leaves the TakeOver to its caller: each call of it is checked as a send.
ALLOWED names a send that needs no TakeOver, with the reason.
"""
from tests.offline import ucsource

SENDS = ("SendHistory", "SendPartialHistory")
HANDS_OVER = {
    "CoopTacticalNet.SendTurnFrames": "its callers log the queue first, then take over (its header says so)",
}
ALLOWED = {
    "CoopContentTests.SerializedHistoryBytes": "a test step that measures the history's size with no connection open; "
                                               "it empties the out queue itself",
}


def unpaced_sends(folders=ucsource.CLASS_FOLDERS) -> list[str]:
    senders = SENDS + tuple(name.split(".")[1] for name in HANDS_OVER)
    found = []
    for path in ucsource.source_files(folders):
        c = ucsource.code(path)
        takeovers = [i for i in c.calls("TakeOver") if c.qualifier(i) == "CoopHistoryPacer"]
        sends = sorted((i, sender) for sender in senders for i in c.calls(sender))
        for i, sender in sends:
            span = c.span_at(i)
            function = f"{c.cls}.{span.name if span else '?'}"
            if function in HANDS_OVER or function in ALLOWED:
                continue
            paced = next((j for j in takeovers if j > i and c.span_at(j) == span), None)
            later = next((k for k, _ in sends if k > i and c.span_at(k) == span), None)
            if paced is None or (later is not None and later < paced):
                found.append(f"{c.toks[i].where} {function}: {sender} with no CoopHistoryPacer.TakeOver() after it "
                             f"(before any other send) in the same function")
    return found


def test_every_history_send_is_followed_by_the_pacer():
    # P16C (d0c787d). break: remove the TakeOver call after the first SendHistory of CoopTacticalNet.WriteHistory
    # (the function's later sends still take over), or after a SendTurnFrames call of CoopTacticalRuleset
    assert unpaced_sends() == []
