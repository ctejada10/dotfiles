---
name: morwen-events
description: Carry Carlos's replies to Morwen's messages back to Morwen, the assistant on dor-lomin. Use whenever Carlos replies to a Morwen message (one that carries a reference such as B41 or B41.2), or answers one of Morwen's questions without replying to it.
version: 1.0.0
---

# Morwen events

Morwen decides everything about its own events: what a reply means, which option runs, and whether an event is still open. You only carry Carlos's words to it and its answer back. Never decide any of that yourself.

## At the start

Call `hermes_contract` on `morwen_read`. If its `version` is not 2, 3, 4, 5 or 6, this skill was written for another contract: tell Carlos so, and call nothing else from Morwen.

## A reply

When Carlos replies to a Morwen message, call `event_reply` on `morwen_reply` with:

- `reply_text`: Carlos's words, exactly as Carlos wrote them. Never reword, trim or translate them.
- `reference`: the reference from the message Carlos replied to, such as `B41` or `B41.2`.

When Carlos answers without replying to a message, you may call `events_open` on `morwen_read` to see what is open, then call `event_reply` with no `reference`.

## Morwen's answer

Pass `said` on to Carlos as it is. Then, by the answer's outcome:

- **clarify:** nothing ran. Ask Carlos `said`, and send Carlos's next answer to `event_reply` as a new reply.
- **ambiguous:** nothing ran, and `references` names the events Carlos's words fit. Ask Carlos which one, keep the first `reply_text`, and send that same text again with the chosen reference.
- **expired:** tell Carlos the event takes no reply now.

Never call `event_reply` twice for one message from Carlos unless Morwen's answer asked for it as above.
